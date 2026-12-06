--------------------------------------------------------------------------------
--- FORK AE2: AUTOCRAFTING (runtime, see prototypes/autocrafting.lua)
---
--- Patterns (issue #80, docs/AE2.md "Patterns", docs/ME-REWORK.md "Encoded patterns"): an ME Pattern Provider
---   holds up to 9 encoded patterns (scripts/fork-me-patterns.lua) in its slots; each one is a pattern of the ME
---   network the provider is connected to (scripts/fork-me-network.lua). The machines on the four tiles around
---   the provider do the work:
---   * a crafting pattern names a recipe: an assembling machine next to the provider that can make it is set to
---     that recipe for the hand-over (set_recipe; one machine serves many patterns, one at a time). A machine is
---     only switched when it is idle; what is left in it goes into the network first.
---   * a processing pattern has free inputs and outputs: the inputs are pushed into a machine next to the
---     provider (furnace, assembling machine with its own recipe) or into a chest next to it (the start of a
---     line). Outputs are taken from the machine's output, and outputs that come back into the network through
---     an import bus, an interface or the terminal are taken by the job that waits for them (arrivals, see
---     N.on_arrival), as in AE2.
---   Recipes with fluids work when the machine's fluid boxes are not connected to pipes (the network fills and
---   drains them). Patterns the network cannot use are counted per reason (see pattern_problem).
---   Several patterns for one output: by provider priority (higher first), then the provider built first, then the
---   slot; the planner takes the first one that needs nothing missing.
--- CPU (issue #6, docs/ME-REWORK.md "Crafting CPUs as multiblocks"): a group of touching crafting blocks (1x1) that
---   is a solid rectangle with at least one crafting storage is a Crafting CPU. It runs one job, which must fit its
---   bytes (plan.bytes, AE2's rule); its co-processors make it hand more work to the machines per step (speed). The
---   groups are kept up to date on build and removal (add_block / remove_block), never scanned. The single-entity CPUs
---   of issue #38 are gone since issue #145 (a job of an older save that ran on one is queued with what it holds).
---   A job whose CPU changes or goes pauses ("queued") with everything it holds and takes the next CPU that fits.
--- Planning: recursive over the patterns, storage first, loops recognised, missing raw
---   materials reported before anything is started (M.plan). Items and fluids are both
---   "resources", keyed by the item name or "fluid/<name>" (fluid storage: fork-me-fluids.lua).
--- Job: at start the resources taken from storage are removed from the network into the job's own
---   pool (storage.fork_ae2.jobs[id].pool). Each step the CPU hands batches of ingredients
---   to idle pattern machines (machine.insert, fluid boxes set by index), waits until the machine
---   is idle again, moves the products into the pool; the requested item goes on from there as it
---   comes, up to the job's amount (issue #602, M.hand_out), and at the end everything left in the pool
---   (the rest of the result, by-products) is stored in the network. Cancel and failure give the pool
---   back the same way.
--- Work (issue #5: spread over the ticks, M.on_tick from control.lua): each tick the setting "crafting jobs per
---   tick" jobs are stepped, round robin, each at most once per STEP_TICKS ticks; a step makes STEP_OPS machine
---   interactions times the speed of the job's CPU (its co-processors) per STEP_TICKS since the job's last step (up to
---   MAX_CATCH_UP steps' worth, so a job that waits for its turn catches up). One provider is rescanned every
---   PROVIDER_SCAN_TICKS ticks, CPUs are assigned every STEP_TICKS ticks, and the tick hooks run every tick (level
---   maintainers and circuit interfaces, scripts/fork-me-circuit.lua, on their own queues).
--- State: storage.fork_ae2 only (entities, counts, plain data). GUI state lives in the GUI.
--------------------------------------------------------------------------------

local fluids = require("scripts.fork-me-fluids")
local N = require("scripts.fork-me-network")
local G = require("scripts.fork-me-gui")
local CS = require("scripts.fork-me-cardslots")
local P = require("scripts.fork-me-patterns")
local Sched = require("scripts.fork-me-schedule")

local M = {}
M.T = require("scripts.fork-me-targets")    -- issue #487: a machine's fluid boxes (M.T.boxes; a field: no main-chunk local)

--- functions(s, tick) run every tick (fork-me-circuit.lua); registered at load time, nothing is stored
M.step_hooks = {}
--- functions(bp, mapping) run when a blueprint is set up, after the providers are tagged
M.blueprint_hooks = {}

local STEP_TICKS = 20           -- a job is stepped at most this often
local STEP_OPS = 6              -- machine hand-overs / collections per job and step (base CPU)
local MAX_CATCH_UP = 3          -- steps' worth of operations a late job may make at once
local MAX_BATCH = 16            -- crafts handed to one machine at once
local PROVIDER_SCAN_TICKS = 2   -- one provider rescan this often (8 per 20 ticks before issue #5)
local STALL_STEPS = 900         -- steps without progress (5 minutes) until a job fails
local KEEP_FINISHED_TICKS = 5 * 60 * 60
local MAX_FINISHED = 12
local MAX_PLAN_NODES = 3000
local MAX_DEPTH = 40
--- The most one order may ask for (issue #750; 100 000 items and 10 000 000 fluid units before). Nothing in the planner
--- or in a job depends on the amount: the plan is arithmetic over the patterns (its cost follows their number, not the
--- runs), a batch for a machine is at most a stack, and a merged job (issue #418) could pass the old limit already. What
--- limits a job is its Crafting CPU's bytes ("cpu-too-small"), as in AE2. The cap that remains is the largest 32 bit
--- number: a circuit signal carries no more (the circuit interface's orders), and the bytes of a job of that size with
--- any real ingredient ratio stay below 2^53, where a Lua number still counts exactly (the Singularity CPU's size).
local MAX_AMOUNT = 2147483647       -- items per order
local MAX_FLUID_AMOUNT = 2147483647 -- fluid units per order
M.MAX_AMOUNT, M.MAX_FLUID_AMOUNT = MAX_AMOUNT, MAX_FLUID_AMOUNT
M.MAX_TEXT = "2,147,483,647"        -- the limit as the messages name it
--- (issue #352: every quality is planned and crafted; an item key carries its quality, "name@rare", normal the plain name)
local FLUID_MARGIN = 0.01       -- extra fluid reserved per job and fluid (fixed point rounding)
local FLUID_EPS = 1e-6
local FIXED = 16777216          -- fluid amounts are fixed point with 24 fractional bits
local SLOTS = 9                 -- pattern slots of a provider without cards (AE2)
local MAX_SLOTS = 36            -- with three Pattern Capacity Cards (issue #156: 9 more each)
local PATTERN_VERSION = 1       -- storage.fork_ae2.pattern_version: providers hold encoded patterns (issue #80; every
                                -- save of 0.5.0 and later has it, issue #146)
M.SLOTS, M.MAX_SLOTS = SLOTS, MAX_SLOTS

--- the pattern slots of a provider (issue #156): 9 and 9 more per Pattern Capacity Card (`p.nslots`, made from its cards by
--- on_cards; nil: 9, a provider of before)
local function slots_of(p) return p.nslots or SLOTS end
local cards                                   -- the provider's card slots (scripts/fork-me-cardslots.lua), made below

local PROVIDER = "me-pattern-provider"
local NEIGHBORS = { { 0, -1 }, { 1, 0 }, { 0, 1 }, { -1, 0 } }
local TARGET_TYPES = { "assembling-machine", "furnace", "container", "logistic-container" }
local BP_TAG = "fork_me_provider"            -- blueprint tag: { priority, patterns = { ["slot"] = pattern } }
local OLD_TAG = "fork_ae2_recipe"            -- blueprint tag of 0.4.1 and older: the furnace recipe choice

--- issue #6: the crafting blocks (name -> { bytes, coprocessors, monitor, power }) and the byte rule's numbers
local blocks_cache, fluid_per_byte, max_coprocessors
local function block_specs()
	if not blocks_cache then
		local md = prototypes.mod_data["fork-me-autocraft"]
		local d = md and md.data or {}
		blocks_cache = d.blocks or {}
		fluid_per_byte = d.fluid_units_per_byte or 10
		max_coprocessors = d.max_coprocessors or 16
	end
	return blocks_cache
end

local function block_spec(name)
	return block_specs()[name]
end

local function cpu_names()
	local names = {}
	for name in pairs(block_specs()) do names[#names + 1] = name end
	table.sort(names)
	return names
end

--------------------------------------------------------------------------------
--- resource keys: item name ("name@quality" for another quality than normal: issue #352), or the storage key of a fluid
--- ("fluid/<name>", "fluid/<name>@<degrees>": issue #159)
--------------------------------------------------------------------------------

local FLUID_PREFIX = "fluid/"

--- Issue #159: a fluid ingredient without a temperature takes the fluid at any temperature in its range (none: every
--- temperature); its key is the default one when the default is in the range, else the range's end next to it. A
--- fluid ingredient with a temperature, and every fluid product, is the key of that temperature (none: the default).
local function key_of(ing)
	if ing.type == "fluid" then
		local t = ing.temperature
		if t == nil and (ing.minimum_temperature or ing.maximum_temperature) then
			local d = N.fluid_range(ing.name) or 15
			if ing.minimum_temperature and d < ing.minimum_temperature then t = ing.minimum_temperature
			elseif ing.maximum_temperature and d > ing.maximum_temperature then t = ing.maximum_temperature end
		end
		return N.fluid_key(ing.name, t)
	end
	return N.key_of(ing.name, ing.quality or "normal")   -- (issue #352: a pattern's items carry its quality)
end

--- Issue #159: may a fluid ingredient take other temperatures than its key's? true and the range (nil: open) for a fluid
--- ingredient without an exact temperature; nil for items, exact temperatures and products
local function ing_flex(ing)
	if ing.type ~= "fluid" or ing.temperature ~= nil then return nil end
	return true, ing.minimum_temperature, ing.maximum_temperature
end

--- does the storage key `key` of fluid `name` fit a flexible input (lo, hi)?
local function flex_fits(key, name, lo, hi)
	if not (N.is_fluid_key(key) and N.fluid_name(key) == name) then return false end
	local t = N.fluid_temperature(key)
	return (not lo or t >= lo - 1e-6) and (not hi or t <= hi + 1e-6)
end

--- can a fluid ingredient be had at all? (its range must meet the fluid's [default, max]: the engine clamps temperatures)
local function fluid_reachable(ing)
	local d, m = N.fluid_range(ing.name)
	if not d then return false end
	local lo, hi = ing.minimum_temperature, ing.maximum_temperature
	if ing.temperature then lo, hi = ing.temperature, ing.temperature end
	return math.max(lo or d, d) <= math.min(hi or m, m) + 1e-6
end

local function is_fluid(key)
	return key:sub(1, #FLUID_PREFIX) == FLUID_PREFIX
end

local function fluid_name(key)
	return N.fluid_name(key)
end

--- the prototype behind a key (LuaItemPrototype or LuaFluidPrototype), nil if none
local function proto_of(key)
	if is_fluid(key) then return prototypes.fluid[fluid_name(key)] end
	local name, q = N.parse_key(key)
	return prototypes.quality[q] and prototypes.item[name] or nil
end

M.key_of, M.is_fluid, M.fluid_name = key_of, is_fluid, fluid_name

--- the smallest fixed point amount that is not below `amount` (what a machine consumes per craft)
local function fixed_up(amount)
	return math.ceil(amount * FIXED) / FIXED
end

--------------------------------------------------------------------------------
--- state
--------------------------------------------------------------------------------

local function state()
	local s = storage.fork_ae2
	if not s then
		s = {
			providers = {},      -- unit_number -> provider record (see new_provider)
			plist = {},          -- unit numbers of providers (round robin for rescans)
			pcursor = 1,
			cpus = {},           -- unit_number -> { entity, jobs = { [job id] = true } } (older saves: job = id)
			jobs = {},           -- id -> job
			active = {},         -- ids of jobs that are not finished
			finished = {},       -- ids of finished jobs (oldest first)
			next_job = 1,
			jcursor = 1,
			busy = {},           -- machine unit_number -> job id
			patterns = {},       -- network id -> { items, defs, targets, ignored } (see rebuild_patterns)
			dirty = true,
			pattern_version = PATTERN_VERSION,
		}
		storage.fork_ae2 = s
	end
	return s
end

--- the level maintainers and circuit interfaces keep their records in the same table (fork-me-circuit.lua)
M.state = state

local function shallow_map(t) local c = {} for k, v in pairs(t) do c[k] = v end return c end
local function shallow(list) return { table.unpack(list) } end

local function remove_value(list, value)
	for i = #list, 1, -1 do
		if list[i] == value then table.remove(list, i) end
	end
end

--- the working ME network of an entity (nil when it is no member or the network is off)
local function network_of(entity)
	return N.active_of(entity)
end

--- store into the network without offering it to waiting jobs (a job's own pool, a machine emptied)
local function store_item(net, name, quality, count)
	N.no_arrival = true
	local n = N.insert(net, name, quality, count)
	N.no_arrival = false
	return n
end

local function store_fluid(net, key, amount)
	N.no_arrival = true
	local n = fluids.insert_key(net, key, amount)
	N.no_arrival = false
	return n
end

local function spill(entity, def)
	local inv = game.create_inventory(1)
	inv[1].set_stack(def)
	entity.surface.spill_item_stack{ position = entity.position, stack = inv[1], allow_belts = false }
	inv.destroy()
end

--- Issue #480: can a stack of this item carry data that a count does not see (an item with tags or a label: a turret of
--- Quality Turrets Reworked with its kills, a storage cell)? Its plain key stands for the stacks without data only
--- (N.plain_stack), so what autocrafting takes out of an inventory by name takes those only (N.count_whole, N.remove_whole),
--- never a stack with tags. Per name, per load (never saved).
local data_items = {}
local function with_data(name)
	local v = data_items[name]
	if v == nil then
		local p = prototypes.item[name]
		local class = p and N.item_class(p.type)
		v = class == "tags" or class == "label"
		data_items[name] = v
	end
	return v
end

--------------------------------------------------------------------------------
--- machines
--------------------------------------------------------------------------------

--- Issue #115: a machine's input and output inventory once per load (`get_inventory` makes a new object at every call; a
--- job step asks for them at every lease); weak keys, an object that turned invalid is made anew, nothing saved
local machine_invs = setmetatable({}, { __mode = "k" })
local function invs_of(machine)
	local c = machine_invs[machine]
	if not c then
		c = {}
		machine_invs[machine] = c
	end
	return c
end

local function input_inventory(machine)
	local c = invs_of(machine)
	local inv = c.inp
	if inv and inv.valid then return inv end
	local d = defines.inventory
	if machine.type == "container" or machine.type == "logistic-container" then inv = machine.get_inventory(d.chest)
	else inv = machine.get_inventory(machine.type == "furnace" and d.furnace_source or d.crafter_input) end
	c.inp = inv
	return inv
end

local function output_inventory(machine)
	local d = defines.inventory
	if machine.type == "container" or machine.type == "logistic-container" then return nil end
	local c = invs_of(machine)
	local inv = c.out
	if inv and inv.valid then return inv end
	inv = machine.get_inventory(machine.type == "furnace" and d.furnace_result or d.crafter_output)
	c.out = inv
	return inv
end

local function is_machine(entity)
	return entity.type == "assembling-machine" or entity.type == "furnace"
end

local function has_fluid(ingredients, products)
	for _, i in pairs(ingredients) do if i.type == "fluid" then return true end end
	for _, p in pairs(products or {}) do if p.type == "fluid" then return true end end
	return false
end

local function connected(fb, index)
	return #fb.get_connections(index) > 0
end

--- Issue #164: the pipe connections of a machine prototype's fluid boxes, per box index: { { direction, positions } }
--- (the normal ones; `positions`: the connection's tile relative to the machine for each of its four directions, as
--- the prototype gives them). Per prototype name and load: a prototype read makes new tables.
local pipe_conn_cache = {}
local function box_connections(entity)
	local name = entity.name
	local c = pipe_conn_cache[name]
	if not c then
		c = {}
		for i, b in ipairs(entity.prototype.fluidbox_prototypes or {}) do
			local list = {}
			for _, pc in pairs(b.pipe_connections or {}) do
				if (pc.connection_type or "normal") == "normal" and pc.positions then
					list[#list + 1] = { direction = pc.direction or 0, positions = pc.positions }
				end
			end
			c[i] = list
		end
		pipe_conn_cache[name] = c
	end
	return c
end

local DIR_VECTOR = { [0] = { 0, -1 }, [4] = { 1, 0 }, [8] = { 0, 1 }, [12] = { -1, 0 } }

--- Issue #164: is box `index` of `entity` connected to a pipe while the machine has switched its boxes off (a machine
--- without a fluid recipe, `fluid_boxes_off_when_no_fluid_recipe`: the entity then has no boxes to ask)? For each pipe
--- connection of the box's prototype, turned with the machine (and mirrored), the entity on the tile it points at is
--- asked whether one of its own pipe connections points back at the connection's tile: what the engine would join
--- once the box is on.
local function prototype_piped(entity, index)
	local conns = box_connections(entity)[index]
	if not (conns and conns[1]) then return false end
	local edir = entity.direction or 0
	local mirror = entity.mirroring
	local px, py = entity.position.x, entity.position.y
	local surface = entity.surface
	for _, c in ipairs(conns) do
		local pos = c.positions[math.floor(edir / 4) + 1] or c.positions[1]
		local dx, dy = pos.x or pos[1], pos.y or pos[2]
		local dir = (c.direction + edir) % 16
		if mirror then
			dx = -dx
			if dir == 4 then dir = 12 elseif dir == 12 then dir = 4 end
		end
		local v = DIR_VECTOR[dir]
		if v then
			local sx, sy = px + dx, py + dy                       -- the tile of the connection, in the machine
			for _, o in pairs(surface.find_entities_filtered{ position = { sx + v[1], sy + v[2] } }) do
				if o ~= entity and o.valid then
					local ok, n = pcall(function() return o.fluids_count end)
					if ok and n and n > 0 then
						for j = 1, n do
							for _, oc in pairs(o.get_fluid_box_pipe_connections(j)) do
								local t = oc.target_position
								if t and math.abs(t.x - sx) < 0.5 and math.abs(t.y - sy) < 0.5 then return true end
							end
						end
					end
				end
			end
		end
	end
	return false
end

local EMPTY_MAP = { inputs = {}, outputs = {} }

--- an item's stack size, nil when there is no such item (per load, issue #59 lever 3: a prototype read makes a new object)
local stack_size_cache = {}
local function stack_size_of(name)
	local n = stack_size_cache[name]
	if n == nil then
		local proto = prototypes.item[name]
		n = proto and proto.stack_size or false
		stack_size_cache[name] = n
	end
	return n or nil
end

--- The fluid boxes a machine uses for `ingredients` and `products`: which box takes which fluid ingredient and
--- which boxes hold the fluid products. Returns the map, or nil and the reason why the machine cannot be used:
--- "fluid-box" (no usable box, box too small, furnace, two-way box), "fluid-temperature" (a box wants a
--- temperature no fluid can have: issue #159, the network keeps every temperature), "fluid-pipes" (a used box is connected to a pipe: the network
--- could not keep the fluid apart). The box filters are those of the recipe the machine has set: call it after
--- set_recipe. `outputs_optional`: a processing pattern does not need output boxes (its outputs may come back
--- elsewhere).
local function fluid_map(machine, ingredients, products, outputs_optional)
	local fluid_in, fluid_out = has_fluid(ingredients), has_fluid({}, products)
	if not fluid_in and not fluid_out then return EMPTY_MAP end
	if machine.type ~= "assembling-machine" then
		if fluid_in or not outputs_optional then return nil, "fluid-box" end
		return EMPTY_MAP                               -- a processing output that comes back elsewhere
	end
	local fb = M.T.boxes_of(machine)
	local in_boxes, out_boxes = {}, {}
	for i = 1, #fb do
		local p = fb.get_prototype(i)
		if p and p.production_type == nil and p[1] then p = p[1] end   -- merged prototypes: the first one
		local kind = p and p.production_type
		if kind == "input" then
			in_boxes[#in_boxes + 1] = i
		elseif kind == "output" then
			out_boxes[#out_boxes + 1] = i
		elseif kind == "input-output" then
			return nil, "fluid-box"
		end
	end
	local inputs, used = {}, {}
	for _, ing in pairs(ingredients) do
		if ing.type == "fluid" then
			local index
			for _, i in pairs(in_boxes) do            -- the box the recipe assigned to this fluid
				if not used[i] then
					local f = fb.get_filter(i)
					if f and f.name == ing.name then index = i break end
				end
			end
			if not index then
				for _, i in pairs(in_boxes) do        -- no filter: the boxes are used in recipe order
					if not used[i] and not fb.get_filter(i) then index = i break end
				end
			end
			if not index then return nil, "fluid-box" end
			used[index] = true
			if not fluid_reachable(ing) then return nil, "fluid-temperature" end
			local capacity = fb.get_capacity(index)
			if capacity < fixed_up(ing.amount) then return nil, "fluid-box" end
			if connected(fb, index) then return nil, "fluid-pipes" end
			--- issue #159: `flex` (with `lo`, `hi`): any temperature of the fluid in that range may go in
			local flex, lo, hi = ing_flex(ing)
			inputs[#inputs + 1] = { key = key_of(ing), name = ing.name, amount = fixed_up(ing.amount), index = index, capacity = capacity,
				flex = flex, lo = lo, hi = hi }
		end
	end
	local outputs, n_out, max_out = {}, 0, 0
	for _, p in pairs(products) do
		if p.type == "fluid" then
			n_out = n_out + 1
			max_out = math.max(max_out, p.amount or p.amount_max or 0)
		end
	end
	if n_out > #out_boxes and not outputs_optional then return nil, "fluid-box" end
	for _, i in pairs(out_boxes) do
		if connected(fb, i) then
			if not outputs_optional then return nil, "fluid-pipes" end
		else
			local capacity = fb.get_capacity(i)
			if n_out > 0 and capacity < max_out and not outputs_optional then return nil, "fluid-box" end
			outputs[#outputs + 1] = { index = i, capacity = capacity }
		end
	end
	return { inputs = inputs, outputs = outputs, max_out = outputs_optional and 0 or max_out }
end

--- What a crafting pattern needs from a machine whose recipe is not set yet: enough unconnected fluid boxes
--- of the right kind (the exact map is made after set_recipe; not their size, issue #821). The boxes are read from the machine's
--- prototype: a machine without a fluid recipe may have its boxes switched off (fluid_boxes_off_when_no_fluid_recipe),
--- then the entity has none and pipes are checked only after the switch. nil when it fits, else the reason. `machine` is a
--- scan's view of the machine (machine_view).
local function fluid_boxes_fit(machine, ingredients, products)
	if not has_fluid(ingredients, products) then return nil end
	if machine.type ~= "assembling-machine" then return "fluid-box" end
	local fb = M.T.boxes_of(machine)
	local boxes = machine.facts.boxes
	local live = #fb == #boxes                     -- the entity's boxes are the prototype's, by index
	--- issue #164: with the boxes switched off, a pipe is found from the prototype's connections (once per box and scan)
	local entity = rawget(machine, "entity") or machine
	local piped_memo = {}
	local function piped(i)
		local x = piped_memo[i]
		if x == nil then
			x = prototype_piped(entity, i)
			piped_memo[i] = x
		end
		return x
	end
	local ins, outs = {}, {}
	for i, p in ipairs(boxes) do
		local kind = p.production_type
		if kind == "input" then ins[#ins + 1] = i
		elseif kind == "output" then outs[#outs + 1] = i
		elseif kind == "input-output" then return "fluid-box" end
	end
	--- Issue #821: the size of a box is not asked here. The engine sizes a crafting machine's boxes by the recipe once it
	--- is set, whatever the prototype's volume is (measured in Factorio 2.1.25, the table is in the issue): an input box
	--- holds the recipe's amount x max(4, ceil(crafts per tick) + 1), an output box max(the prototype's volume, the amount
	--- x max(3, ceil(crafts per tick))). So a recipe always fits its boxes: 5000 of a fluid gives a box of 20 000 where the
	--- prototype says 1000, and 4 of one a box of 16. Until then the prototype's volume was compared (or the size the box
	--- has for the recipe set at the moment), and a pattern with more fluid than that was refused until somebody set the
	--- recipe in the machine by hand: Gregtorio's flotation froths (1800 pine oil), its assembly line recipes. fluid_map
	--- reads the real capacity after the switch.
	local function fit(list, entries)
		local n = 0
		for _, e in pairs(entries) do if e.type == "fluid" then n = n + 1 end end
		if n == 0 then return nil end
		local free, pipes = 0, false
		for _, i in pairs(list) do
			if live and connected(fb, i) then pipes = true
			elseif not live and piped(i) then pipes = true                  -- (issue #164: the boxes are off)
			else free = free + 1 end
		end
		if free >= n then return nil end
		return pipes and "fluid-pipes" or "fluid-box"
	end
	for _, e in pairs(ingredients) do
		if e.type == "fluid" and not fluid_reachable(e) then return "fluid-temperature" end
	end
	return fit(ins, ingredients) or fit(outs, products)
end

--- Issue #815: what an input slot of a machine takes. Measured in Factorio 2.1.25 (the issue has the table): a script's
--- insert into a crafting machine's input is not held to the item's stack size but to the engine's overload rule, the one
--- its inserters follow: a slot takes max(stack size, the recipe's amount of the item x multiplier) (and 4 more, which nothing
--- here counts on), the multiplier being the recipe's `overload_multiplier` when it sets one, else
--- min(100, ceil(1.166 x the machine's crafting speed / the recipe's time) + 1). So one craft always fits, two do unless the
--- recipe says otherwise, and a fast machine takes more. Only an item that does not stack at all (LuaItemPrototype.stackable: an armor with a grid, not an item with a stack size of 1) never goes
--- above one. M.recipe_slots: per recipe name (per load; prototypes do not change while the game runs) its own multiplier
--- (false: the engine's rule by speed) and its amount of each item ingredient; nil for a recipe that is not there.
M.RECIPE_SLOTS = {}
function M.recipe_slots(recipe)
	local f = M.RECIPE_SLOTS[recipe]
	if f == nil then
		local proto = prototypes.recipe[recipe]
		if proto then
			local amounts = {}
			for _, i in pairs(proto.ingredients) do
				if i.type == "item" then amounts[i.name] = (amounts[i.name] or 0) + i.amount end
			end
			local own = proto.overload_multiplier
			f = { mult = own and own > 0 and own or false, amounts = amounts }
		else
			f = false
		end
		M.RECIPE_SLOTS[recipe] = f
	end
	return f or nil
end

--- The multiplier of the rule above for a machine that makes `r` crafts per tick (M.crafts_per_tick; nil: not known) of the
--- recipe with the facts `f`: never more than the engine's (rounded down a hair before the ceil), 2 when the speed is not
--- known (what every speed gives at least).
function M.slot_mult(f, r)
	if f.mult then return f.mult end
	if not r then return 2 end
	return math.min(100, math.ceil(1.166 * 60 * r - 1e-4) + 1)
end

--- "stack" when an item ingredient does not fit into a machine's input slot at any crafting speed (issue #815; until then:
--- as soon as it was more than a stack, which kept every recipe with such an ingredient out, the nuclear reactor's 500 of
--- each): an item that is not there, more than one of an item that does not stack, or, for a pattern whose amounts are not
--- its recipe's (a processing pattern), more than a stack and more than the crafts of `recipe` that always fit. Without a
--- recipe the stack is all that is known.
local function stack_problem(ingredients, recipe)
	local f = recipe and M.recipe_slots(recipe) or nil
	for _, i in pairs(ingredients) do
		if i.type == "item" then
			local proto = prototypes.item[i.name]
			if not proto then return "stack" end
			if i.amount > proto.stack_size then
				if not proto.stackable then return "stack" end
				local a = f and f.amounts[i.name]
				if not a or i.amount > a * (f.mult or 2) then return "stack" end
			end
		end
	end
	return nil
end

--- The ingredients and products of a pattern, made once per pattern definition (issue #43): a crafting pattern reads them
--- from the recipe prototype, which makes a new table of tables at every access (7 µs and garbage); nothing that uses them
--- changes them. Per load and weak: nothing is saved. The scan (issue #50, lever 6), the job steps and the planner use them.
local ing_cache = setmetatable({}, { __mode = "k" })
local prod_cache = setmetatable({}, { __mode = "k" })
local function def_ingredients(def)
	local l = ing_cache[def]
	if not l then
		l = P.ingredients(def)
		ing_cache[def] = l
	end
	return l
end
local function def_products(def)
	local l = prod_cache[def]
	if not l then
		l = P.products(def)
		prod_cache[def] = l
	end
	return l
end

--- Issue #50, lever 6: what target_for reads of a pattern alone, once per pattern definition (weak, per load; prototypes
--- do not change while the game runs): its recipe's category (crafting), stack_problem, the number of item ingredients and
--- whether an ingredient is a fluid.
local facts_cache = setmetatable({}, { __mode = "k" })
local function def_facts(def)
	local f = facts_cache[def]
	if not f then
		local ingredients = def_ingredients(def)
		local items, fluid_in = 0, false
		for _, i in pairs(ingredients) do
			if i.type == "item" then items = items + 1 elseif i.type == "fluid" then fluid_in = true end
		end
		--- issue #158: a processing pattern that names the recipe it was encoded from (P.normalize keeps only an existing
		--- one) switches an assembling machine to it, as a crafting pattern does: its category too
		local recipe = def.recipe and prototypes.recipe[def.recipe]
		--- (issue #815: `stack` by the recipe the pattern names; a processing pattern without one is asked again at a
		--- machine that has a recipe set, target_for)
		f = { stack = stack_problem(ingredients, recipe and def.recipe or nil), items = items, fluid_in = fluid_in,
			categories = recipe and recipe.categories or nil, switch = def.kind == "processing" and recipe ~= nil or nil }
		facts_cache[def] = f
	end
	return f
end

--- per machine prototype name (per load): its crafting categories and fixed recipe (entity.prototype makes a new object
--- and crafting_categories a new table at every access)
local machine_cache = {}
local function machine_facts(entity)
	local name = entity.name
	local m = machine_cache[name]
	if not m then
		local proto = entity.prototype
		local fixed = proto.fixed_recipe                     -- (issue #487: a LuaRecipePrototype since Factorio 2.1)
		m = { categories = proto.crafting_categories or {}, fixed = fixed and fixed.name or nil, boxes = proto.fluidbox_prototypes }
		machine_cache[name] = m
	end
	return m
end

--- Issue #50, lever 6: a scan's view of a machine next to a provider. The scan asks the same machine about each pattern slot
--- of the provider and nothing changes during a scan, so the view reads each value once and is dropped with the scan: the
--- type and unit number, and when first asked (__index) the set recipe's name (false: none), the input slots (false: no
--- input inventory), the force's recipes, the prototype's facts, and `fluidbox`, which stands in for the entity's in
--- fluid_map and fluid_boxes_fit (the same calls, each read once per index).
local function fluidbox_view(fb)
	local n = #fb
	local NONE = {}                                    -- (a read that gave nil)
	local function memo(read)
		local got = {}
		return function(i)
			local x = got[i]
			if x == nil then
				x = read(i)
				if x == nil then x = NONE end
				got[i] = x
			end
			if x == NONE then return nil end
			return x
		end
	end
	return setmetatable({
		get_prototype = memo(function(i) return fb.get_prototype(i) end),
		get_filter = memo(function(i) return fb.get_filter(i) end),
		get_capacity = memo(function(i) return fb.get_capacity(i) end),
		get_connections = memo(function(i) return fb.get_connections(i) end),
	}, { __len = function() return n end })
end

local VIEW = {
	__index = function(v, k)
		local e = rawget(v, "entity")
		local x
		if k == "recipe" then
			local r = e.get_recipe()
			x = r and r.name or false
		elseif k == "input_slots" then
			local inp = input_inventory(e)
			x = inp and #inp or false
		elseif k == "recipes" then x = e.force.recipes
		elseif k == "facts" then x = machine_facts(e)
		elseif k == "fluidbox" then x = fluidbox_view(M.T.boxes(e))
		else return nil end
		rawset(v, k, x)
		return x
	end,
}
local function machine_view(entity)
	--- (issue #629: `via`, false for a neighbour; a machine reached through ME P2P tunnels only: { item, fluid }, the kinds)
	return setmetatable({ entity = entity, type = entity.type, unit = entity.unit_number, via = false }, VIEW)
end

--- Can an assembling machine (view `v`) be switched to the recipe of pattern `def`? nil when it can, else the reason
--- ("category", "fixed-recipe", "not-researched", "stack", the fluid reasons). `outputs_optional`: a processing pattern
--- (its outputs may come back elsewhere).
local function switch_problem(v, def, facts, outputs_optional)
	local machine = v.facts
	if not N.makes(machine.categories, facts.categories) then return "category" end
	local fixed = machine.fixed
	if fixed and fixed ~= "" and fixed ~= def.recipe then return "fixed-recipe" end
	local r = v.recipes[def.recipe]
	if not (r and r.enabled) then return "not-researched" end
	if facts.stack then return facts.stack end
	local ingredients, products = def_ingredients(def), def_products(def)
	if v.recipe == def.recipe then
		local _, reason = fluid_map(v, ingredients, products, outputs_optional)
		return reason
	end
	return fluid_boxes_fit(v, ingredients, outputs_optional and {} or products)
end

--- Can the machine of view `v` (next to a provider) do pattern `def`? Returns a target entry { entity, unit, mode } or nil
--- and the reason: crafting patterns need an assembling machine that can make the recipe ("category",
--- "not-researched", "fixed-recipe", "stack", the fluid reasons; a furnace: "furnace"), processing patterns a
--- machine ("no-recipe": an assembling machine without a recipe; "stack", fluid reasons) or a chest (items only).
--- Issue #158: a processing pattern that names its recipe takes an assembling machine as a crafting pattern does (any
--- recipe set or none: the job step switches an idle one, `recipe` in the entry); a furnace keeps choosing by its input.
--- Chests are no target of crafting patterns (nil, nil: not counted).
local function target_for(v, def)
	local etype = v.type
	local facts = def_facts(def)
	if facts.switch and etype == "assembling-machine" then
		local why = switch_problem(v, def, facts, true)
		if why then return nil, why end
		return { entity = v.entity, unit = v.unit, mode = "push", recipe = def.recipe, quality = def.quality }
	end
	if def.kind == "crafting" then
		if etype == "furnace" then return nil, "furnace" end
		if etype ~= "assembling-machine" then return nil, nil end
		local machine = v.facts
		if not N.makes(machine.categories, facts.categories) then return nil, "category" end
		local fixed = machine.fixed
		if fixed and fixed ~= "" and fixed ~= def.recipe then return nil, "fixed-recipe" end
		local r = v.recipes[def.recipe]
		if not (r and r.enabled) then return nil, "not-researched" end
		if facts.stack then return nil, facts.stack end
		local ingredients, products = def_ingredients(def), def_products(def)
		if v.recipe == def.recipe then
			local _, reason = fluid_map(v, ingredients, products)
			if reason then return nil, reason end
		else
			local why = fluid_boxes_fit(v, ingredients, products)
			if why then return nil, why end
		end
		return { entity = v.entity, unit = v.unit, mode = "craft" }
	end
	if etype == "container" or etype == "logistic-container" then
		if facts.fluid_in then return nil, "fluid-box" end
		return { entity = v.entity, unit = v.unit, mode = "chest" }
	end
	if etype == "assembling-machine" and not v.recipe then return nil, "no-recipe" end
	if facts.stack then
		--- (issue #815: more than a stack of an ingredient of a pattern without a recipe of its own: the slot's size follows
		--- the recipe the machine has set; a furnace has none before it is fed, so there a stack is the limit)
		local set = v.recipe
		if not set or stack_problem(def_ingredients(def), set) then return nil, facts.stack end
	end
	local slots = v.input_slots
	if slots and facts.items > slots then return nil, "stack" end  -- more input items than input slots (a furnace)
	local _, reason = fluid_map(v, def_ingredients(def), def_products(def), true)
	if reason then return nil, reason end
	return { entity = v.entity, unit = v.unit, mode = "push" }
end

--------------------------------------------------------------------------------
--- providers: pattern slots, scan, patterns of the networks
--------------------------------------------------------------------------------

--- The machines and chests on the four tiles around a provider (each once, in the order of NEIGHBORS)
local function neighbors_of(entity)
	local out, seen = {}, {}
	for _, d in pairs(NEIGHBORS) do
		for _, m in pairs(entity.surface.find_entities_filtered{
			position = { entity.position.x + d[1], entity.position.y + d[2] }, type = TARGET_TYPES, force = entity.force,
		}) do
			if not seen[m.unit_number] and not M.T.PARTS[m.name] then   -- (issue #633: never a tunnel's hidden chest)
				seen[m.unit_number] = true
				out[#out + 1] = m
			end
		end
	end
	return out
end

local function new_provider(entity)
	return { entity = entity, unit = entity.unit_number, surface = entity.surface.index,
		position = { x = entity.position.x, y = entity.position.y }, force = entity.force.name,
		slots = {},          -- [slot] = pattern as stored in the item (raw: kept exactly, validated by the scan)
		pending = nil,       -- [slot] = pattern from a blueprint, filled by fill_pending (issue #558)
		priority = 0,
		patterns = {},       -- [slot] = { id, def, targets = { {entity, unit, mode} }, why = first reason of a machine that cannot } (scan)
		status = {},         -- [slot] = { ok, reason, machines } (scan)
		net = nil,           -- network id of the last scan
		scanned_priority = nil }   -- priority of the last scan (before issue #50: `sig`, a signature string of the scan)
		--- (issue #336, set later: `label`, the name given in the ME Interface Terminal; `near`, the entity names around it at the
		--- last scan with a network; issue #335: `blocking` ("blocking", "smart" or nil) and `last_pid`, the pattern it pushed
		--- last into a chest while in smart blocking; issue #346: `lock` ("result" or nil) and `locked`, what it waits for)
end

--- Issue #558: the encoded patterns a network holds, by pattern id (P.id_of of P.normalize): { [id] = { keys } }. Derived and
--- kept per network (weak) until a key is new to it (net.kgen); a key in the list may be gone since (its count is looked at).
M.net_pattern_cache = setmetatable({}, { __mode = "k" })
M.ENCODED_PREFIX = P.ENCODED .. "@normal#"
function M.network_patterns(net)
	local c = M.net_pattern_cache[net]
	if c and c.kgen == net.kgen then return c.ids end
	local ids, prefix = {}, M.ENCODED_PREFIX
	for key in pairs(net.items) do
		if key:sub(1, #prefix) == prefix then
			local data = helpers.json_to_table(key:sub(#prefix + 1))
			local raw = type(data) == "table" and type(data.tags) == "table" and data.tags[P.TAG]
			local def = type(raw) == "table" and P.normalize(raw)
			if def then
				local id = P.id_of(def)
				ids[id] = ids[id] or {}
				table.insert(ids[id], key)
			end
		end
	end
	for _, keys in pairs(ids) do table.sort(keys) end                    -- (every peer takes the same key first)
	M.net_pattern_cache[net] = { kgen = net.kgen, ids = ids }
	return ids
end

--- Issue #558: the encoded patterns of an inventory by pattern id: { [id] = { slot indices } }
function M.inventory_patterns(inv)
	local ids = {}
	for i = 1, #inv do
		local st = inv[i]
		if st.valid_for_read and st.name == P.ENCODED then
			local raw = P.read(st)
			local def = raw and P.normalize(raw)
			if def then
				local id = P.id_of(def)
				ids[id] = ids[id] or {}
				table.insert(ids[id], i)
			end
		end
	end
	return ids
end

--- Issue #558: one encoded pattern of `id` out of `inv` (its slots `list`, from M.inventory_patterns): its pattern as the item
--- holds it, or nil
function M.take_inventory_pattern(inv, list, id)
	while list and #list > 0 do
		local st = inv[list[#list]]
		local raw = st.valid_for_read and st.name == P.ENCODED and P.read(st)
		local def = raw and P.normalize(raw)
		if def and P.id_of(def) == id then
			if st.count > 1 then st.count = st.count - 1 else st.clear() table.remove(list) end
			return raw
		end
		table.remove(list)
	end
	return nil
end

--- Patterns from a blueprint (or an ME Memory Card, issue #561) waiting in their slots, never made out of nothing. Issue #558: each
--- slot is filled from the first source that has one, in the maintainer's order: an encoded pattern of the same pattern in `inv`
--- (the main inventory of the player who built or pasted it; nil for robots and scripts), an encoded one in the network (taken
--- out of it), a blank pattern of `inv` (encoded into the slot), a blank of the network. Encoded patterns first, so nothing is
--- encoded twice. The network's sources need it to work. Returns the number of slots filled.
local function fill_pending(p, net, inv)
	if not p.pending then return 0 end
	if not (net and N.usable(net)) then net = nil end
	if inv and not inv.valid then inv = nil end
	if not (net or inv) then return 0 end
	local filled = 0
	local inv_ids, net_ids
	for slot, def in pairs(p.pending) do
		if p.slots[slot] then
			p.pending[slot] = nil                      -- a pattern was put into the slot by hand
		elseif slot <= slots_of(p) then                -- (a slot a card has not given yet waits)
			local id = P.id_of(def)
			local raw
			if inv and inv.get_item_count(P.ENCODED) > 0 then
				inv_ids = inv_ids or M.inventory_patterns(inv)
				raw = M.take_inventory_pattern(inv, inv_ids[id], id)
			end
			if not raw and net then
				net_ids = net_ids or M.network_patterns(net)
				for _, key in ipairs(net_ids[id] or {}) do
					if (net.items[key] or 0) > 0 and N.extract_key(net, key, 1) == 1 then
						raw = def
						break
					end
				end
			end
			if not raw and inv and inv.remove{ name = P.BLANK, quality = "normal", count = 1 } == 1 then raw = def end
			if not raw and net and N.extract(net, P.BLANK, "normal", 1) == 1 then raw = def end
			if raw then
				p.slots[slot] = raw
				p.pending[slot] = nil
				filled = filled + 1
			end
		end
	end
	if next(p.pending) == nil then p.pending = nil end
	return filled
end
M.fill_pending = fill_pending

--- Issue #558: the provider shows on the map how many patterns wait (a yellow custom status), written when the number changes.
--- Issue #590: and how many of the cards a blueprint, a paste or a clone asked for (p.wcards).
function M.pending_status(p)
	local n = p.pending and table_size(p.pending) or 0
	local c = cards.waiting(p)
	if (p.wstatus or 0) == n and (p.wcards or 0) == c then return end
	local e = p.entity
	if not (e and e.valid) then return end
	local label = c > 0 and (n > 0 and { "fork-me-pattern.status-waiting-cards-patterns", c, n } or { "fork-me-pattern.status-waiting-cards", c })
		or n > 0 and { "fork-me-pattern.status-waiting", n } or nil
	e.custom_status = label and { diode = defines.entity_status_diode.yellow, label = label } or nil
	p.wstatus, p.wcards = n > 0 and n or nil, c > 0 and c or nil
end

--- Issue #558: a build or paste left `p` waiting: tell `player` once (flying text at the block when the player built it by hand;
--- else a chat line with the place, at most once per 10 s per player). Issue #590: the cards it waits for too.
function M.tell_waiting(p, player, by_hand)
	if not ((p.pending or p.want) and player and player.valid and player.connected) then return end
	local e = p.entity
	if not (e and e.valid) then return end
	local n, c = p.pending and table_size(p.pending) or 0, cards.waiting(p)
	if n == 0 and c == 0 then return end
	if by_hand then
		local text = c > 0 and { "fork-me-pattern.waiting-cards-text", c } or { "fork-me-pattern.waiting-text", n }
		if c > 0 and n > 0 then text = { "", text, "\n", { "fork-me-pattern.waiting-text", n } } end
		player.create_local_flying_text{ text = text, position = e.position, surface = e.surface }
		return
	end
	local s = state()
	s.told = s.told or {}
	local last = s.told[player.index]
	if last and game.tick < last + 600 then return end
	s.told[player.index] = game.tick
	local gps = N.place.gps(e.position, e.surface)            -- (issue #713: with the zone's name)
	if c > 0 then player.print({ "fork-me-pattern.waiting-cards-message", c, gps }) end
	if n > 0 then player.print({ "fork-me-pattern.waiting-message", n, gps }) end
end

--- Issue #50, lever 6: the clean pattern of a slot (P.normalize) or the reason it has none, and the pattern's id, once per
--- slot content (weak, per load). A slot's pattern is replaced, never changed in place, and normalize reads only the
--- prototypes and the aliases of the replaced items, which do not change while the game runs. The scan hands out the same
--- definition every time, so the caches per definition (target_for, the planner, the job steps) keep it as well.
local norm_cache = setmetatable({}, { __mode = "k" })
local function normalized(raw)
	if type(raw) ~= "table" then return P.normalize(raw) end
	local c = norm_cache[raw]
	if not c then
		local def, why = P.normalize(raw)
		c = { def = def, why = why, id = def and P.id_of(def) }
		norm_cache[raw] = c
	end
	return c.def, c.why, c.id
end

--- whether a scanned slot is what the last scan found: the same pattern id, the same first reason of a machine that cannot
--- (`why`, kept even when another machine can) and the same machines in the same order
local function same_scan(old, id, why, targets)
	if not (old and old.id == id and old.why == why) then return false end
	local was = old.targets
	if not was or #was ~= #targets then return false end
	for i, t in ipairs(targets) do
		if was[i].unit ~= t.unit then return false end
	end
	return true
end

--- The functions of later issues live in this one table: the main chunk is at Lua's limit of 200 locals (add new helpers here).
local EXT = {}

--- Issue #629: the ME P2P tunnels (scripts/fork-me-p2p.lua). An input tunnel that faces a provider adds the machines and
--- chests its frequency's outputs face to the provider's views (after its neighbours, each machine once), with the kinds of
--- the tunnels that reach it (`via`); a neighbour that a tunnel reaches too stays a neighbour. `p.far`: how many machines it
--- reaches through tunnels only (nil: none), its weight in the round robin rescan (EXT.rescan_debt).
EXT.P2P = require("scripts.fork-me-p2p")
function EXT.tunnel_views(p, e, net, around)
	local far = EXT.P2P.targets(e, net, TARGET_TYPES)
	if not far then p.far = nil return end
	local at = {}
	for _, v in ipairs(around) do at[v.unit] = v end
	local n = 0
	local force, recipes = e.force_index, nil                  -- (the force's recipes read once for all of them)
	for _, t in ipairs(far) do
		local unit = t.entity.unit_number
		local v = at[unit]
		if not v then
			v = machine_view(t.entity)
			v.via = {}
			if t.entity.force_index == force then
				recipes = recipes or e.force.recipes
				v.recipes = recipes
			end
			around[#around + 1] = v
			at[unit] = v
			n = n + 1
		end
		if v.via then v.via[t.kind] = true end
	end
	p.far = n > 0 and n or nil
end

--- may a machine reached through tunnels only (view `v`) get pattern `def`? nil, or why not: item ingredients need an item
--- tunnel ("tunnel-items"), fluid ingredients a fluid tunnel ("tunnel-fluids"). Asked only of a machine that takes `def`
--- otherwise (target_for), so the reason names the tunnel a machine that could craft it lacks (issue #650).
function EXT.tunnel_problem(v, def)
	local facts = def_facts(def)
	if facts.items > 0 and not v.via.item then return "tunnel-items" end
	if facts.fluid_in and not v.via.fluid then return "tunnel-fluids" end
	return nil
end

--- the rescan slots a provider takes after its own: one more per started 4 machines it reaches through tunnels, so a
--- provider that reaches 64 machines is rescanned as often per machine as 16 providers with 4 neighbours each
function EXT.rescan_debt(p)
	return p.far and math.ceil(p.far / 4) or 0
end

--- Issue #336: the entity names of the machines and chests next to a provider (`around`: their views), kept in its record for the
--- ME Interface Terminal's filter by machine; written only when they changed (a provider is rescanned every few seconds), so a
--- rescan that finds the same neighbours makes no table
function EXT.note_near(p, around)
	local near = p.near
	local same = near ~= nil and #near == #around
	if same then
		for i, v in ipairs(around) do
			if near[i] ~= v.entity.name then same = false break end
		end
	end
	if same then return end
	near = {}
	for i, v in ipairs(around) do near[i] = v.entity.name end
	p.near = near
end

--- Issue #335: the blocking mode of a provider (AE2-Unofficial's Blocking and Smart Blocking, read in
--- src/main/java/appeng/helpers/DualityInterface.java and written anew: no code of it is ported). It acts on the chests next to
--- the provider only: a machine gets work only when it is idle and leased by no job, which blocks it already.
---   "blocking": nothing is pushed into a chest while it holds any item (AE2: the target's `containsItems()`);
---   "smart": the same, but the pattern this provider pushed last may push again into a chest that is not empty (AE2:
---   `lastInputHash`, one per provider: `p.last_pid`);
---   nil: off (a chest is filled as long as it has room).
--- The check runs in the job step's hand-over (find_pusher), the visit that pushes anyway: no task of its own. The chest's
--- target entry names its provider (`prov`, set by the scan); a chest next to two providers with one pattern is listed once,
--- under the first of them in the pattern order (priority), and follows that provider's mode.
EXT.BLOCKING = { blocking = true, smart = true }

--- Issue #346: the lock "until the result is back" (AE2-Unofficial's LockCraftingMode.LOCK_UNTIL_RESULT, read in
--- DualityInterface.java and written anew). After a hand-over into one of its chests a provider with `p.lock = "result"`
--- pushes nothing more into its chests until the main product of what it handed over (the pattern's first output row
--- times the runs; AE2: "the primary pattern result") has come into the provider's network, from anywhere: every item or
--- fluid the network's insert functions offer to `N.on_arrival`, whether a job takes it or it is stored (AE2: a storage
--- interceptor of the network). Machines are not locked: a machine gets work only when it is idle and its products are
--- collected. State: `p.locked` = { [key] = amount still to come } while locked (fluids by name, any temperature),
--- `s.locked` = { [unit] = true } of the locked providers, nil when none, so an arrival costs one nil check then.
function EXT.lock_key(key)
	if key:sub(1, #FLUID_PREFIX) == FLUID_PREFIX then return FLUID_PREFIX .. N.fluid_name(key) end
	return key
end

--- Issue #429: the lock by the provider's circuit connector (issue #412's, scripts/fork-me-connector.lua), AE2-Unofficial's
--- LockCraftingMode of the Lock Crafting Card (DualityInterface.getCraftingLockedReason, read and written anew) without the card
--- (the maintainer's choice): "low" locks while the condition does not hold (AE2: no redstone signal), "high" while it holds,
--- "pulse" after a hand-over until the condition rises (AE2: a redstone pulse); a condition that does nothing (off, no wire)
--- locks nothing. Unlike the lock of #346 they lock every hand-over of the provider, into its chests and its machines (AE2's
--- interface pushes nothing at all while locked). State: `p.clevel`, the condition's level, set by the connector's checks
--- (N.off_setters.provider); `p.plock` while a pulse lock waits for its rise (the rise itself: the connector's edge).
EXT.conn = require("scripts.fork-me-connector")
EXT.LOCKS = { result = true, low = true, high = true, pulse = true }
EXT.CIRCUIT_LOCKS = { low = true, high = true, pulse = true }
N.off_setters = N.off_setters or {}
N.off_setters.provider = function(unit, _, level)
	local s = storage.fork_ae2
	local p = s and s.providers and s.providers[unit]
	if p then p.clevel = level end
end

--- is provider `p` locked by its circuit condition now? A rise of the condition releases a pulse lock (taken; `peek`: only
--- looked at, the window's line)
function EXT.circuit_locked(p, peek)
	local mode = p.lock
	if mode == "low" then return p.clevel == false end
	if mode == "high" then return p.clevel == true end
	if mode == "pulse" and p.plock then
		if peek then return not EXT.conn.has_pulse(p.unit) end
		if EXT.conn.take_pulse(p.unit) then
			p.plock = nil
			return false
		end
		return true
	end
	return false
end

--- may provider unit `prov` (a target's) hand over now? (issue #429: its circuit lock)
function EXT.open(s, prov)
	local p = prov and s.providers[prov]
	return not (p and p.lock and EXT.CIRCUIT_LOCKS[p.lock] and EXT.circuit_locked(p))
end

--- a hand-over into a machine or a chest of target entry `t`: a pulse lock waits for the next rise (an older rise is taken
--- first: AE2 locks at the push and unlocks at a pulse after it)
function EXT.handed(s, t)
	local p = t and t.prov and s.providers[t.prov]
	if p and p.lock == "pulse" then
		EXT.conn.take_pulse(p.unit)
		p.plock = true
	end
end

function EXT.unlock(s, p)
	if not p then return end
	p.plock = nil                                    -- (issue #429)
	p.locked = nil
	if s.locked then
		s.locked[p.unit] = nil
		if next(s.locked) == nil then s.locked = nil end
	end
end

--- `count` of `key` came into network `net`: the locks waiting for it count it
function EXT.arrived(s, net, key, count)
	local k = EXT.lock_key(key)
	for unit in pairs(s.locked) do
		local p = s.providers[unit]
		if not (p and p.locked) then
			s.locked[unit] = nil
		elseif p.locked[k] and N.network_of_unit(unit) == net then
			local left = p.locked[k] - count
			if left <= FLUID_EPS then p.locked[k] = nil else p.locked[k] = left end
			if next(p.locked) == nil then p.locked = nil s.locked[unit] = nil end
		end
	end
	if next(s.locked) == nil then s.locked = nil end
end

--- may pattern `pid` be pushed into the chest of target entry `t` now? true, or false and why ("locked", "blocking")
function EXT.chest_open(s, t, pid)
	local p = t.prov and s.providers[t.prov]
	if not p then return true end
	if p.locked then return false, "locked" end
	if p.lock and EXT.CIRCUIT_LOCKS[p.lock] and EXT.circuit_locked(p) then return false, "locked" end   -- (issue #429)
	local mode = p.blocking
	if not mode then return true end
	if mode == "smart" and p.last_pid == pid then return true end
	local inv = input_inventory(t.entity)
	if inv ~= nil and N.bound(inv).is_empty() then return true end
	return false, "blocking"
end

--- `runs` of pattern `pid` (`def`) were pushed into the chest of target entry `t`: smart blocking remembers the pattern, the
--- lock waits for its main product
function EXT.pushed(s, t, pid, def, runs)
	local p = t.prov and s.providers[t.prov]
	if not p then return end
	if p.blocking == "smart" then p.last_pid = pid end
	if p.lock == "pulse" then EXT.handed(s, t) end         -- (issue #429)
	local out = p.lock == "result" and def.outputs and def.outputs[1]
	if out and out.key and (out.amount or 0) > 0 then
		p.locked = { [EXT.lock_key(out.key)] = out.amount * runs }
		s.locked = s.locked or {}
		s.locked[p.unit] = true
	end
end

--- Scan a provider: the pattern in each slot, the machines next to it that can do it. The network's patterns are made
--- again (dirty) when the scan found something else than the last one: the network, the priority, a slot's pattern, its
--- reason or its machines. Issue #50, lever 6: compared with the last scan's records instead of a signature string
--- (p.sig, dropped); what the comparison sees is what the signature held.
local function scan_provider(p)
	local e = p.entity
	local net = N.network_of(e)                  -- patterns are kept while the network is off, jobs wait
	if p.pending then fill_pending(p, N.active_of(e)) end
	if p.pending or p.wstatus or p.want or p.wcards then M.pending_status(p) end   -- (issues #558, #590)
	local net_id, priority = net and net.id or nil, p.priority or 0
	local old_patterns, old_status = p.patterns or {}, p.status or {}
	local same = p.net == net_id and p.scanned_priority == priority
	local patterns, status = {}, {}
	local around = {}
	if net then
		for i, m in ipairs(neighbors_of(e)) do around[i] = machine_view(m) end
		EXT.tunnel_views(p, e, net, around)         -- (issue #629: the machines its input tunnels reach)
		EXT.note_near(p, around)
	else
		p.far = nil
	end
	for slot = 1, slots_of(p) do
		local raw = p.slots[slot]
		if raw then
			local def, why, id = normalized(raw)
			if not def then
				status[slot] = { ok = false, reason = why }
				if same then
					local was = old_status[slot]
					same = old_patterns[slot] == nil and was ~= nil and was.reason == why
				end
			elseif not net then
				status[slot] = { ok = false, reason = "no-network" }
				if same then
					local was = old_status[slot]
					same = old_patterns[slot] == nil and was ~= nil and was.reason == "no-network"
				end
			else
				local targets, reason, treason = {}, nil, nil
				for _, v in ipairs(around) do
					local t, r = target_for(v, def)
					--- issue #629: a machine reached through tunnels only needs the tunnels of the pattern's ingredients. Issue
					--- #650: asked only of a machine that takes the pattern otherwise, and its reason is named before any other
					--- (an assembler that cannot craft the recipe at all said "fluid tunnel" for the chemical plant that can)
					if t and v.via then
						r = EXT.tunnel_problem(v, def)
						if r then t, treason = nil, treason or r end
					end
					if t then t.prov = p.unit end          -- (issue #335: a chest's blocking mode; #429: every target's circuit lock)
					if t then targets[#targets + 1] = t else reason = reason or r end
				end
				reason = treason or reason
				patterns[slot] = { id = id, def = def, targets = targets, why = reason }
				local ok = #targets > 0
				status[slot] = { ok = ok, reason = not ok and (reason or "no-machine") or nil, machines = #targets }
				same = same and same_scan(old_patterns[slot], id, reason, targets)
			end
		elseif same then
			same = old_status[slot] == nil
		end
	end
	p.patterns, p.status, p.net = patterns, status, net_id
	p.scanned_priority, p.sig = priority, nil
	if not same then state().dirty = true end
end

--- a provider whose entity is gone without an event: its patterns are dropped on the ground where it stood
local function vanish_provider(s, p)
	local surface = game.get_surface(p.surface or 0)
	local n = 0
	if cards then cards.detach(p) end             -- (issue #156: its Pattern Capacity Cards are spilled where it stood)
	for slot = 1, MAX_SLOTS do
		local raw = p.slots and p.slots[slot]
		if raw and surface then
			local def = P.normalize(raw)
			local inv = game.create_inventory(1)
			inv[1].set_stack(def and P.stack_def(def) or { name = P.ENCODED, count = 1, tags = { [P.TAG] = raw } })
			surface.spill_item_stack{ position = p.position, stack = inv[1], allow_belts = false }
			inv.destroy()
			n = n + 1
		end
	end
	if n > 0 and surface then
		local force = game.forces[p.force or "player"]
		if force then
			force.print({ "fork-me-pattern.provider-vanished", n, N.place.gps(p.position, surface) })
		end
	end
	p.slots = {}
end

local function drop_provider(s, unit)
	local p = s.providers[unit]
	if p and not (p.entity and p.entity.valid) then vanish_provider(s, p) end
	if p then EXT.unlock(s, p) end                   -- (issue #346)
	s.providers[unit] = nil
	remove_value(s.plist, unit)
	s.dirty = true
end

--- providers in the order of their patterns: priority descending, then the one built first
local function provider_order(s)
	local list = {}
	for _, unit in pairs(s.plist) do
		local p = s.providers[unit]
		if p then list[#list + 1] = p end
	end
	table.sort(list, function(a, b)
		local pa, pb = a.priority or 0, b.priority or 0
		if pa ~= pb then return pa > pb end
		return a.unit < b.unit
	end)
	return list
end

--- The patterns of each network: items[key] = { pattern id, ... } (preferred first), defs[id] = pattern,
--- targets[id] = { target entries } (each machine once), ignored = { total, [reason] } (pattern slots the network
--- cannot use).
local function rebuild_patterns(s)
	local patterns = {}
	for _, p in ipairs(provider_order(s)) do
		if p.net and p.entity.valid then
			local net = patterns[p.net]
			if not net then
				net = { items = {}, defs = {}, targets = {}, ignored = { total = 0 }, seen = {}, prov = {} }
				patterns[p.net] = net
			end
			for slot = 1, slots_of(p) do
				local st = p.status[slot]
				local pat = p.patterns[slot]
				if st and not st.ok then
					net.ignored.total = net.ignored.total + 1
					net.ignored[st.reason] = (net.ignored[st.reason] or 0) + 1
				elseif pat then
					local id = pat.id
					net.prov[id] = net.prov[id] or {}
					if net.prov[id][#net.prov[id]] ~= p.unit then net.prov[id][#net.prov[id] + 1] = p.unit end
					if not net.defs[id] then
						net.defs[id] = pat.def
						net.targets[id] = {}
						net.seen[id] = {}
						for _, product in pairs(P.products(pat.def)) do
							local key = key_of(product)
							local list = net.items[key] or {}
							net.items[key] = list
							local known = false
							for _, r in pairs(list) do if r == id then known = true end end
							if not known then list[#list + 1] = id end
						end
					end
					for _, t in ipairs(pat.targets) do
						if t.entity.valid and not net.seen[id][t.unit] then
							net.seen[id][t.unit] = true
							table.insert(net.targets[id], t)
						end
					end
				end
			end
		end
	end
	for _, net in pairs(patterns) do net.seen = nil end
	s.patterns = patterns
	s.dirty = false
end

--- rescan every provider (before starting a job: patterns must be current)
local function refresh_providers(s)
	for _, unit in pairs(shallow(s.plist)) do
		local p = s.providers[unit]
		if p and p.entity.valid then scan_provider(p) else drop_provider(s, unit) end
	end
end

--- the patterns of every network; a change of the ME graph (networks joined or split) rescans the providers
local function ensure_patterns(s)
	if s.graph_dirty then
		s.graph_dirty = nil
		s.await = nil
		refresh_providers(s)
	end
	if s.dirty then rebuild_patterns(s) end
	return s.patterns
end
N.change_hooks[#N.change_hooks + 1] = function()
	local s = storage.fork_ae2
	if s then s.graph_dirty, s.await = true, nil end
end
--- issue #629: a tunnel bound, turned or removed: the providers' targets as after a change of the graph
EXT.P2P.change_hooks[#EXT.P2P.change_hooks + 1] = function()
	local s = storage.fork_ae2
	if s then s.graph_dirty, s.await = true, nil end
end

--- bounded slice of the round robin rescan: `count` providers
local function maintenance(s, count)
	local n = #s.plist
	if n == 0 then return end
	for _ = 1, math.min(count, n) do
		if s.pcursor > #s.plist then s.pcursor = 1 end
		local unit = s.plist[s.pcursor]
		local p = s.providers[unit]
		if s.pdebt then                                          -- (issue #629: the slots of a provider that reaches far)
			s.pdebt = s.pdebt > 1 and s.pdebt - 1 or nil
		elseif p and p.entity.valid then
			if p.want then cards.fill_cards(p) end                  -- issue #156: the cards a blueprint, a paste or a clone asked for
			scan_provider(p)
			local debt = EXT.rescan_debt(p)
			if debt > 0 then s.pdebt = debt end
			s.pcursor = s.pcursor + 1
		else
			drop_provider(s, unit)
		end
		if #s.plist == 0 then return end
	end
end

--------------------------------------------------------------------------------
--- planning
--------------------------------------------------------------------------------

--- What the plan finds of `key` in storage (issue #50: read when the plan first asks, not the whole stock per plan): the
--- plain items (not with data; issue #352: in every quality) and the fluids of a usable network, as stock_of of 0.3.0 had them.
--- Issue #480: an item with tags (a storage cell, a turret of Quality Turrets Reworked) by its plain key too, which counts its
--- stacks without data only (N.storable, issue #479; the paths that take it out of an inventory take those only,
--- N.remove_whole); a key with data (a cell that holds items, an encoded pattern, a turret with kills) never.
local storable = {}                               -- key -> true when the plan may take it from storage (per load)
local function base_count(net, key)
	local ok = storable[key]
	if ok == nil then
		ok = is_fluid(key) or (not key:find("#", 1, true) and prototypes.item[(N.parse_key(key))] ~= nil)
		storable[key] = ok
	end
	return ok and net.items[key] or 0
end

--- expected units of `key` per run of a pattern (its products), and whether that amount is certain
local function product_yield(products, key)
	local total, exact = 0, true
	for _, p in pairs(products) do
		if key_of(p) == key then
			local amount = p.amount or ((p.amount_min + p.amount_max) / 2)
			local probability = N.chance(p)
			total = total + amount * probability
			if p.amount == nil or probability ~= 1 then exact = false end
		end
	end
	return total, exact
end

--- Issue #50: what a plan node reads of a pattern, made once per pattern definition (weak, per load): the yield of a key
--- (product_yield) and the ingredients as { key, amount } in the order of def_ingredients
local yield_cache = setmetatable({}, { __mode = "k" })
local inputs_cache = setmetatable({}, { __mode = "k" })
local function def_yield(def, key)
	local per = yield_cache[def]
	if not per then
		per = {}
		yield_cache[def] = per
	end
	local y = per[key]
	if not y then
		local total, exact = product_yield(def_products(def), key)
		y = { total, exact }
		per[key] = y
	end
	return y[1], y[2]
end
local function def_inputs(def)
	local l = inputs_cache[def]
	if not l then
		l = {}
		for _, ing in pairs(def_ingredients(def)) do
			--- issue #159: a fluid ingredient without a temperature also takes the other temperatures in its range
			local flex, lo, hi = ing_flex(ing)
			l[#l + 1] = { key_of(ing), ing.amount, flex and { ing.name, lo, hi } or nil }
		end
		inputs_cache[def] = l
	end
	return l
end

local function copy_map(t)
	local c = {}
	for k, v in pairs(t) do c[k] = v end
	return c
end

--- Issue #50: the alternatives of a key are tried on the same tables, undone to where they started, instead of on a copy of
--- the whole state each (the stock of a GregTech network is thousands of keys, copied twice per alternative). While an
--- alternative is tried (`ctx.alt` > 0) every write is journaled as (table, key, value before); `undo` writes them back in
--- the reverse order. The state after an undo is the state the copy of 0.3.0 held.
local function jset(ctx, t, k, v)
	if ctx.alt > 0 then
		local log, n = ctx.log, ctx.logn
		log[n + 1], log[n + 2], log[n + 3] = t, k, t[k]
		ctx.logn = n + 3
	end
	t[k] = v
end

local function undo(ctx, mark)
	local log = ctx.log
	for i = ctx.logn - 2, mark + 1, -3 do
		log[i][log[i + 1]] = log[i + 2]
		log[i], log[i + 1], log[i + 2] = nil, nil, nil
	end
	ctx.logn = mark
end

local function add_missing(ctx, key, count)
	jset(ctx, ctx.missing, key, (ctx.missing[key] or 0) + count)
	jset(ctx, ctx, "missing_n", ctx.missing_n + count)
end

local need

--- make `count` of `key` with one pattern: its ingredients are needed `runs` times
local function apply_pattern(ctx, pid, key, count, path, depth)
	local def = ctx.patterns.defs[pid]
	local yield, exact = def_yield(def, key)
	if yield <= 0 then add_missing(ctx, key, count) return end
	local runs = math.ceil(count / yield - 1e-9)
	local inputs = def_inputs(def)
	for i = 1, #inputs do
		local ing = inputs[i]
		need(ctx, ing[1], ing[2] * runs, path, depth + 1, false, ing[3])
	end
	local step = ctx.steps[pid]
	if not step then
		step = { pid = pid, runs = 0, keys = {} }
		jset(ctx, ctx.steps, pid, step)
		jset(ctx, ctx.order, #ctx.order + 1, pid)    -- ingredients were planned first: dependencies come first
	end
	jset(ctx, step, "runs", step.runs + runs)
	if not step.keys[key] then jset(ctx, step.keys, key, true) end   -- issue #171: what the plan wants of it
	if exact then                                    -- surplus of a certain yield can be used by later demand
		local over = runs * yield - count
		if not is_fluid(key) then over = math.floor(over + 1e-9) end
		if over > 1e-9 then jset(ctx, ctx.surplus, key, (ctx.surplus[key] or 0) + over) end
	end
end

--- Issue #159: take up to `count` of another storage key `key` from the stock (as need does for its own key); returns
--- what is still needed
local function take_stock(ctx, key, count)
	local stock = ctx.stock
	local have = stock[key]
	if have == nil then
		have = base_count(ctx.net, key)
		stock[key] = have
		ctx.base[key] = have
	end
	jset(ctx, ctx.demand, key, (ctx.demand[key] or 0) + count)
	if have <= 0 then return count end
	local t = have < count and have or count
	jset(ctx, stock, key, have - t)
	jset(ctx, ctx.reserve, key, (ctx.reserve[key] or 0) + t)
	return count - t
end

--- `count` of `key` are needed: take from storage, else craft through a pattern. `flex` (issue #159): { fluid name, lo,
--- hi } of a fluid ingredient without a temperature: after its own key the network's other temperatures of the fluid
--- in that range are taken (the default first, then from the coldest), before anything is crafted.
function need(ctx, key, count, path, depth, top, flex)
	ctx.nodes = ctx.nodes + 1
	if ctx.nodes > MAX_PLAN_NODES or depth > MAX_DEPTH then
		ctx.too_complex = true
		add_missing(ctx, key, count)
		return
	end
	if not top then
		--- the surplus of earlier steps first, then the stock (jset written out, the hot path of a plan; the
		--- first read of a key takes its stock from the network and keeps what was read in `ctx.base`)
		local logging = ctx.alt > 0
		local log, n = ctx.log, ctx.logn
		local surplus = ctx.surplus
		local sur = surplus[key]
		if sur and sur > 0 then
			local t = sur < count and sur or count
			if logging then
				log[n + 1], log[n + 2], log[n + 3] = surplus, key, sur
				n = n + 3
			end
			surplus[key] = sur - t
			count = count - t
		end
		if count <= 1e-9 then
			ctx.logn = n
			return
		end
		local stock = ctx.stock
		local have = stock[key]
		if have == nil then
			have = ctx.usable and base_count(ctx.net, key) or 0
			stock[key] = have
			ctx.base[key] = have
		end
		local demand = ctx.demand
		demand[key] = (demand[key] or 0) + count             -- (all asked of the stock, every alternative: kept plans)
		if have > 0 then
			local t = have < count and have or count
			local reserve = ctx.reserve
			local r = reserve[key]
			if logging then
				log[n + 1], log[n + 2], log[n + 3] = stock, key, have
				log[n + 4], log[n + 5], log[n + 6] = reserve, key, r
				n = n + 6
			end
			stock[key] = have - t
			reserve[key] = (r or 0) + t
			count = count - t
		end
		ctx.logn = n
		if count <= 1e-9 then return end
		if flex and ctx.usable then
			local list = N.fluid_keys(ctx.net, flex[1])
			--- (a kept plan is made anew when the fluid gets a temperature it did not have: kept_valid)
			if not ctx.fkeys[flex[1]] then ctx.fkeys[flex[1]] = #list end
			for _, k in ipairs(list) do
				if k ~= key and flex_fits(k, flex[1], flex[2], flex[3]) then
					count = take_stock(ctx, k, count)
					if count <= 1e-9 then return end
				end
			end
		end
	end
	local pids = ctx.patterns.items[key]
	if not pids then add_missing(ctx, key, count) return end
	if path[key] then
		jset(ctx, ctx.loops, key, true)
		add_missing(ctx, key, count)
		return
	end
	path[key] = true
	if #pids == 1 then
		apply_pattern(ctx, pids[1], key, count, path, depth)
	else
		--- several patterns (in pattern order: provider priority, provider, slot): the first one that needs
		--- nothing that is missing; each tried from the state before the first (undone)
		local mark, missing0 = ctx.logn, ctx.missing_n
		ctx.alt = ctx.alt + 1
		local chosen
		for i, pid in ipairs(pids) do
			undo(ctx, mark)
			apply_pattern(ctx, pid, key, count, path, depth)
			if ctx.missing_n == missing0 then chosen = i break end
		end
		if not chosen then
			undo(ctx, mark)
			apply_pattern(ctx, pids[1], key, count, path, depth)
		end
		ctx.alt = ctx.alt - 1
	end
	path[key] = nil
end

local NO_PATTERNS = { items = {}, defs = {}, targets = {}, ignored = { total = 0 } }

--- issue #6: crafting storage bytes of `amount` of `key`: 1 per item, 1 per fluid_units_per_byte fluid units (rounded up)
local function key_bytes(key, amount)
	if is_fluid(key) then
		block_specs()
		return math.ceil(amount / fluid_per_byte - 1e-9)
	end
	return math.ceil(amount - 1e-9)
end

--- The bytes a job needs (AE2's rule per plan step, docs/ME-REWORK.md "The bytes a job needs"): the amount ordered,
--- per step its runs and the ingredients of all its runs, 8 per step and per resource taken from storage (`reserved`:
--- their number; unknown for a job of an older save, counted as 0). `steps`: { def, runs }.
local function plan_bytes(key, amount, steps, reserved)
	local bytes = key_bytes(key, amount) + 8 * (#steps + (reserved or 0))
	for _, st in ipairs(steps) do
		bytes = bytes + st.runs
		for _, ing in pairs(def_ingredients(st.def)) do
			bytes = bytes + key_bytes(key_of(ing), ing.amount * st.runs)
		end
	end
	return bytes
end

--- Issue #50: kept plans. A plan is a pure function of the network's patterns (the table `ensure_patterns` builds anew at
--- every change: its identity says whether they changed) and of the stock it read. A kept plan holds what each key read from
--- storage was (`base`) and how much was asked of it in all (`demand`, every alternative tried counted): it is the plan the
--- network would make now when the patterns are the same table and every key it read holds the same amount, or held and
--- holds at least all that was asked of it (then every take was whole, before and now). Anything else (a stock below what
--- was asked, a pattern added or removed, a provider or machine built or removed, the network joined, split or without
--- power) makes a new plan. Kept per network id, key and amount, outside `storage`: a peer that has none makes the same
--- plan fresh, so every peer acts alike. The crafting CPUs are not part of a plan (the preview reads them every time).
local KEEP_PER_NETWORK = 16
local kept_plans = {}                              -- network id -> { [key .. "|" .. amount] = { patterns, base, demand, plan } }
local kept_stats = { hits = 0, misses = 0 }

local function kept_valid(entry, net, patterns)
	if entry.patterns ~= patterns then return false end
	local usable = N.usable(net) and true or false
	local demand = entry.demand
	for key, was in pairs(entry.base) do
		local now = usable and base_count(net, key) or 0
		if now ~= was then
			local d = demand[key] or 0
			if was < d or now < d then return false end
		end
	end
	--- issue #159: a fluid ingredient of every temperature looked at the network's temperatures of its fluid; one that is
	--- new since then (the list only grows) was never read
	for name, n in pairs(entry.fkeys or {}) do
		if #N.fluid_keys(net, name) ~= n then return false end
	end
	return true
end

--- a copy of a plan's tables a caller may change (M.start sets `biggest`, a maintainer keeps `missing`)
local function plan_copy(p)
	local c = copy_map(p)
	c.missing, c.loops, c.reserve = copy_map(p.missing), copy_map(p.loops), copy_map(p.reserve)
	c.steps = { table.unpack(p.steps) }
	return c
end

--- Plan `amount` of `key` for the network `net`.
--- Returns { ok, missing = {key -> count}, loops = {key -> true}, steps = { {pid, def, runs} },
--- reserve = {key -> count taken from storage}, runs, too_complex }. `fresh_only`: never a kept plan (tests).
local function make_plan(s, net, key, amount, fresh_only)
	local patterns = ensure_patterns(s)[net.id] or NO_PATTERNS
	if not patterns.items[key] then
		return { ok = false, missing = { [key] = amount }, loops = {}, steps = {}, reserve = {}, runs = 0, no_pattern = true }
	end
	local per = kept_plans[net.id]
	local id = key .. "|" .. amount
	local entry = per and per[id]
	if entry and not fresh_only and kept_valid(entry, net, patterns) then
		kept_stats.hits = kept_stats.hits + 1
		return plan_copy(entry.plan)
	end
	kept_stats.misses = kept_stats.misses + 1
	local ctx = {
		patterns = patterns, net = net, usable = N.usable(net) and true or false, stock = {}, base = {}, demand = {},
		surplus = {}, reserve = {}, missing = {}, loops = {}, steps = {}, order = {}, missing_n = 0, nodes = 0,
		alt = 0, log = {}, logn = 0, fkeys = {},
	}
	need(ctx, key, amount, {}, 0, true)
	local steps, runs = {}, 0
	for _, pid in ipairs(ctx.order) do
		local step = ctx.steps[pid]
		steps[#steps + 1] = { pid = pid, def = patterns.defs[pid], runs = step.runs, keys = copy_map(step.keys) }
		runs = runs + step.runs
	end
	local reserve, reserved = {}, 0
	for k, v in pairs(ctx.reserve) do if v > 0 then reserve[k] = v reserved = reserved + 1 end end
	local plan = { ok = ctx.missing_n == 0, missing = ctx.missing, loops = ctx.loops, steps = steps,
		reserve = reserve, runs = runs, too_complex = ctx.too_complex, bytes = plan_bytes(key, amount, steps, reserved),
		nodes = ctx.nodes }
	if not fresh_only then
		if not per or table_size(per) >= KEEP_PER_NETWORK then
			per = {}
			kept_plans[net.id] = per
		end
		per[id] = { patterns = patterns, base = ctx.base, demand = ctx.demand, fkeys = ctx.fkeys, plan = plan }
		return plan_copy(plan)
	end
	return plan
end

--------------------------------------------------------------------------------
--- multiblock CPUs (issue #6): groups of touching crafting blocks, kept up to date on build and removal like the
--- network graph (no scan while nothing changes). All blocks are 1x1 and cannot overlap, so a group is a solid
--- rectangle exactly when its block count fills its bounding box.
---   s.cblocks[unit] = { entity, x, y, surface, group }    every crafting block, by its tile
---   s.cgrid["surface:x:y"] = unit                         the tile index: neighbours are four lookups
---   s.groups[id] = { id, blocks = { unit = true }, n, x1, y1, x2, y2, bytes, coprocessors, monitors = { unit = true },
---                    status, job, anchor, surface }       status "ok", "not-rectangle" or "no-storage"
--------------------------------------------------------------------------------

--- functions(group) run when a group's blocks, status or job changed (the crafting monitors)
M.group_hooks = {}

local SIDES = { { 0, -1 }, { 1, 0 }, { 0, 1 }, { -1, 0 } }

local function cstate(s)
	if not s.groups then s.cblocks, s.cgrid, s.groups, s.next_group = {}, {}, {}, 1 end
	return s
end

local function grid_key(surface, x, y) return surface .. ":" .. x .. ":" .. y end

--- the units of the crafting blocks on the four tiles next to block `b` (in `group` only, when given)
local function block_neighbours(s, b, group)
	local out = {}
	for _, d in ipairs(SIDES) do
		local u = s.cgrid[grid_key(b.surface, b.x + d[1], b.y + d[2])]
		local o = u and s.cblocks[u]
		if o and (not group or o.group == group) then out[#out + 1] = u end
	end
	return out
end

--- the group's sums and box from its blocks (after a removal)
local function recount_group(s, g)
	g.n, g.bytes, g.coprocessors, g.monitors, g.anchor = 0, 0, 0, {}, nil
	g.x1, g.y1, g.x2, g.y2 = nil, nil, nil, nil
	local units = {}
	for unit in pairs(g.blocks) do units[#units + 1] = unit end
	table.sort(units)
	for _, unit in ipairs(units) do
		local b = s.cblocks[unit]
		local spec = b.entity.valid and block_spec(b.entity.name) or { bytes = 0, coprocessors = 0 }
		g.n = g.n + 1
		g.bytes = g.bytes + spec.bytes
		g.coprocessors = g.coprocessors + spec.coprocessors
		if spec.monitor then g.monitors[unit] = true end
		if not g.anchor and b.entity.valid then g.anchor = b.entity end
		g.x1, g.y1 = math.min(g.x1 or b.x, b.x), math.min(g.y1 or b.y, b.y)
		g.x2, g.y2 = math.max(g.x2 or b.x, b.x), math.max(g.y2 or b.y, b.y)
	end
end

local function add_to_group(g, unit, b)
	local spec = block_spec(b.entity.name)
	g.blocks[unit] = true
	b.group = g.id
	g.n = g.n + 1
	g.bytes = g.bytes + spec.bytes
	g.coprocessors = g.coprocessors + spec.coprocessors
	if spec.monitor then g.monitors[unit] = true end
	if not (g.anchor and g.anchor.valid) then g.anchor = b.entity end
	g.x1, g.y1 = math.min(g.x1 or b.x, b.x), math.min(g.y1 or b.y, b.y)
	g.x2, g.y2 = math.max(g.x2 or b.x, b.x), math.max(g.y2 or b.y, b.y)
end

local function new_group(s, surface)
	local id = s.next_group
	s.next_group = id + 1
	local g = { id = id, blocks = {}, n = 0, bytes = 0, coprocessors = 0, monitors = {}, surface = surface }
	s.groups[id] = g
	return g
end

--- the bytes a job needs (jobs of older saves: from their steps)
local function job_bytes(job)
	if not job.bytes then job.bytes = plan_bytes(job.item, job.amount, job.steps) end
	return job.bytes
end

--- a job whose CPU group changed or went: it pauses with everything it holds and takes the next CPU that fits
--- (a closing job needs no CPU and simply goes on)
local function pause_group_job(s, g)
	local job = g.job and s.jobs[g.job]
	g.job = nil
	if not (job and job.group == g.id) then return end
	job.group = nil
	if job.status == "running" and not job.closing then
		job.status = "queued"
		job.wait = nil
	end
end

--- Issue #152: the picture of a crafting block, variation 1 + mask + 16 * state: the mask has a bit for each side (N 1, E 2,
--- S 4, W 8, as SIDES) that touches a block of the same group (no frame there: the CPU reads as one slab), the state is 0
--- for a group that is no CPU, 1 for a CPU, 2 for a CPU that runs a job. Nothing runs on a tick: a block that is built or
--- removed paints itself and its neighbours, a change of the group's state (status or job) paints the whole group.
local SIDE_BITS = { 1, 2, 4, 8 }

local function group_state(g)
	if g.status ~= "ok" then return 0 end
	return g.job and 2 or 1
end

local function paint_block(s, b, state)
	if not b.entity.valid then return end
	local mask = 0
	for i, d in ipairs(SIDES) do
		local u = s.cgrid[grid_key(b.surface, b.x + d[1], b.y + d[2])]
		local o = u and s.cblocks[u]
		if o and o.group == b.group then mask = mask + SIDE_BITS[i] end
	end
	local v = 1 + mask + 16 * state
	if b.entity.graphics_variation ~= v then b.entity.graphics_variation = v end
end

--- paint the whole group when its state is not the one it was painted in (`force`: whatever it was)
local function repaint_group(s, g, force)
	local state = group_state(g)
	if g.pstate == state and not force then return end
	g.pstate = state
	for unit in pairs(g.blocks) do
		local b = s.cblocks[unit]
		if b then paint_block(s, b, state) end
	end
end

local function group_changed(g)
	local s = storage.fork_ae2
	if s and s.groups and s.groups[g.id] == g and g.n > 0 then repaint_group(s, g) end    -- (a job started or ended: issue #152)
	for _, hook in pairs(M.group_hooks) do hook(g) end
end

--- status, pictures and the job of a group whose blocks changed
local function settle_group(s, g)
	local rect = g.n == (g.x2 - g.x1 + 1) * (g.y2 - g.y1 + 1)
	g.status = not rect and "not-rectangle" or g.bytes <= 0 and "no-storage" or "ok"
	repaint_group(s, g)
	local job = g.job and s.jobs[g.job]
	if job and not (g.status == "ok" and g.bytes >= job_bytes(job)) then pause_group_job(s, g) end
	group_changed(g)
end

--- a crafting block was built (or cloned): it joins the groups next to it (merged into the largest)
local function add_block(s, entity)
	cstate(s)
	local unit = entity.unit_number
	if s.cblocks[unit] then return end
	local b = { entity = entity, x = math.floor(entity.position.x), y = math.floor(entity.position.y), surface = entity.surface.index }
	s.cblocks[unit] = b
	s.cgrid[grid_key(b.surface, b.x, b.y)] = unit
	local ids, seen = {}, {}
	for _, u in ipairs(block_neighbours(s, b)) do
		local id = s.cblocks[u].group
		if not seen[id] then seen[id] = true ids[#ids + 1] = id end
	end
	table.sort(ids, function(a, c)
		if s.groups[a].n ~= s.groups[c].n then return s.groups[a].n > s.groups[c].n end
		return a < c
	end)
	local g = ids[1] and s.groups[ids[1]] or new_group(s, b.surface)
	--- merged groups: the job with the lowest id stays (if it still fits), the others pause
	local jobs = {}
	if g.job then jobs[#jobs + 1] = g.job end
	for i = 2, #ids do
		local other = s.groups[ids[i]]
		if other.job then jobs[#jobs + 1] = other.job end
		pause_group_job(s, other)
		g.pstate = nil                                  -- (issue #152: the blocks of the other group are painted again)
		for u in pairs(other.blocks) do add_to_group(g, u, s.cblocks[u]) end
		s.groups[other.id] = nil
		group_changed(other)
	end
	table.sort(jobs)
	if jobs[1] and jobs[1] ~= g.job then
		pause_group_job(s, g)
		local job = s.jobs[jobs[1]]
		if job and job.status == "queued" and not job.closing then
			g.job, job.group, job.status = job.id, g.id, "running"
		end
	end
	add_to_group(g, unit, b)
	settle_group(s, g)
	local state = group_state(g)                         -- (settle_group paints the whole group when its state changed)
	paint_block(s, b, state)
	for _, u in ipairs(block_neighbours(s, b, g.id)) do paint_block(s, s.cblocks[u], state) end
end

--- a crafting block was removed (mined, destroyed, or vanished without an event): it leaves its group, which may split
local function remove_block(s, unit)
	local b = s.cblocks and s.cblocks[unit]
	if not b then return end
	s.cblocks[unit] = nil
	local k = grid_key(b.surface, b.x, b.y)
	if s.cgrid[k] == unit then s.cgrid[k] = nil end
	local g = s.groups[b.group]
	if not g then return end
	g.blocks[unit] = nil
	if s.monitors and s.monitors[unit] then
		for _, obj in pairs(s.monitors[unit]) do if type(obj) ~= "number" and obj.valid then obj.destroy() end end
		s.monitors[unit] = nil
	end
	if next(g.blocks) == nil then
		pause_group_job(s, g)
		s.groups[g.id] = nil
		g.n = 0
		group_changed(g)
		return
	end
	local starts = block_neighbours(s, b, g.id)
	local parts
	if #starts <= 1 then
		parts = { g.blocks }
	else
		--- one breadth first search over the group's blocks finds its parts
		parts = {}
		local seen = {}
		table.sort(starts)
		for _, start in ipairs(starts) do
			if not seen[start] then
				local part, queue, i = {}, { start }, 1
				seen[start] = true
				while queue[i] do
					local u = queue[i]
					i = i + 1
					part[u] = true
					for _, v in ipairs(block_neighbours(s, s.cblocks[u], g.id)) do
						if not seen[v] then seen[v] = true queue[#queue + 1] = v end
					end
				end
				parts[#parts + 1] = part
			end
		end
	end
	if #parts > 1 then
		local function size(p) local n = 0 for _ in pairs(p) do n = n + 1 end return n end
		local sizes = {}
		for i, p in ipairs(parts) do sizes[i] = { p = p, n = size(p), first = i } end
		table.sort(sizes, function(a, c) if a.n ~= c.n then return a.n > c.n end return a.first < c.first end)
		g.blocks = sizes[1].p                              -- the largest part keeps the group (and its job, if it fits)
		for i = 2, #sizes do
			local part = new_group(s, g.surface)
			part.mode = g.mode                              -- (issue #350: the parts keep the CPU's mode)
			part.blocks = sizes[i].p
			for u in pairs(part.blocks) do s.cblocks[u].group = part.id end
			recount_group(s, part)
			settle_group(s, part)
		end
	end
	recount_group(s, g)
	settle_group(s, g)
	for _, u in ipairs(block_neighbours(s, b)) do        -- (issue #152: the sides that touched the removed block have a frame now)
		local nb = s.cblocks[u]
		local ng = nb and s.groups[nb.group]
		if ng then paint_block(s, nb, group_state(ng)) end
	end
end

--- the working network of a group (that of its blocks), nil when it has none or it does not work
local function group_network(g)
	if not (g.anchor and g.anchor.valid) then return nil end
	return N.active_of(g.anchor)
end

--- the network of a group, working or not
local function group_network_any(g)
	return g.anchor and g.anchor.valid and N.network_of(g.anchor) or nil
end

--- speed of a group: 1 + its co-processors (at most max_coprocessors count; issue #415: practically no cap)
local function group_speed(g)
	block_specs()
	return 1 + math.min(g.coprocessors, max_coprocessors)
end

--- the multiblock CPUs of a network (groups that are CPUs), smallest storage first, then the fastest, then the oldest
local function groups_in(s, net)
	local list = {}
	for _, g in pairs(cstate(s).groups) do
		if g.status == "ok" then
			local n = group_network_any(g)
			if n and n.id == net.id then list[#list + 1] = g end
		end
	end
	table.sort(list, function(a, b)
		if a.bytes ~= b.bytes then return a.bytes < b.bytes end
		if a.coprocessors ~= b.coprocessors then return a.coprocessors > b.coprocessors end
		return a.id < b.id
	end)
	return list
end

--- The CPU a job of `bytes` gets now in `net`: a free multiblock CPU that is big enough (issue #145: the legacy CPUs are
--- gone). Returns the group (and its kind), or nil and why: "no-cpu" (none at all), "cpu-too-small" (no CPU of the
--- network is big enough; also the biggest one's bytes), "no-free-cpu".
--- Issue #350: `owner` (a level maintainer's unit, nil for a player) must be allowed by the CPU's mode (M.cpu_allows);
--- `want` is the id of the CPU the player chose in the terminal (nil: the first that fits); "cpu-not-allowed": the CPUs
--- that are free and big enough take only the other kind of requests, "cpu-gone": the chosen CPU is no CPU any more.
local function pick_cpu(s, net, bytes, owner, want)
	local biggest, any, barred = 0, false, false
	for _, g in ipairs(groups_in(s, net)) do
		if not want or g.id == want then
			any = true
			if g.bytes > biggest then biggest = g.bytes end
			if g.bytes >= bytes and not g.job and group_network(g) then
				if M.cpu_allows(g, owner) then return g, "group" end
				barred = true
			end
		end
	end
	if not any then return nil, want and "cpu-gone" or "no-cpu" end
	if biggest < bytes then return nil, "cpu-too-small", biggest end
	if barred then return nil, "cpu-not-allowed", biggest end
	return nil, "no-free-cpu", biggest
end

--- Issue #350, AE2-Unofficial's CraftingAllow (appeng/api/config/CraftingAllow.java; CraftingGridCache.java:654-707):
--- a CPU's mode, nil (every request), "player" (only players' requests) or "automation" (only those of level maintainers
--- and the circuit interface: a job with an owner). A setting of the whole CPU, kept in its group (storage).
function M.cpu_allows(g, owner)
	if g.mode == "player" then return owner == nil end
	if g.mode == "automation" then return owner ~= nil end
	return true
end

--- The CPUs of a network for the plan preview (issue #6), in the order a job takes them: { kind = "group", id, bytes,
--- coprocessors, speed, width, height, free, fits, mode, allowed } (`bytes`: the job's; fits = big enough, free = can take
--- a job now, allowed = its mode takes a request of `owner`, issue #350; nil: a player's)
function M.cpu_list(net, bytes, owner, key)
	local s = state()
	local out = {}
	for _, g in ipairs(groups_in(s, net)) do
		--- issue #418: `key` given (a player's request), a CPU whose player job crafts it and has room merges the request
		local merge = key ~= nil and owner == nil and M.merge_into(s, g, key, bytes) ~= nil or nil
		out[#out + 1] = { kind = "group", id = g.id, bytes = g.bytes, coprocessors = g.coprocessors, speed = group_speed(g),
			width = g.x2 - g.x1 + 1, height = g.y2 - g.y1 + 1, free = not g.job and group_network(g) ~= nil,
			fits = g.bytes >= (bytes or 0), mode = g.mode, allowed = M.cpu_allows(g, owner), merge = merge }
	end
	return out
end

--- Issue #418: AE2-Unofficial's job merging (me/cluster/implementations/CraftingCPUCluster.java submitJob and mergeJob;
--- me/cache/CraftingGridCache.java submitJob): a player's request for an item that a player's job crafts already on a CPU
--- that has room for both plans' bytes joins that job (the maintainer's choice A: only a player into a player's job; a
--- request of automation, a level maintainer, a Crafting Card, the circuit interface, never merges and is never merged into).
--- Returns the job of group `g` that a request of `bytes` for `key` would join, or nil.
function M.merge_into(s, g, key, bytes)
	local id = g.job
	local job = id and s.jobs[id]
	if not (job and job.item == key and job.owner == nil and not job.closing) then return nil end
	if not (job.status == "queued" or job.status == "running") then return nil end
	if not (group_network(g) and M.cpu_allows(g, nil)) then return nil end
	if g.bytes < job_bytes(job) + (bytes or 0) then return nil end
	return job
end

local function give_group(g, job)
	g.job, job.group, job.cpu, job.status = job.id, g.id, nil, "running"
	if g.anchor and g.anchor.valid then job.pos = { x = g.anchor.position.x, y = g.anchor.position.y } end
	group_changed(g)
end

--------------------------------------------------------------------------------
--- jobs
--------------------------------------------------------------------------------

--- the working network of a job: that of its CPU, else of the entity it was started at, else of the ME member at
--- its position (jobs of older saves), else of the nearest ME member within 2 tiles of it (issue #332: the position of a
--- removed legacy CPU, whose job's entity a conversion of issue #68 replaced; the cables to the CPU are next to it)
local function job_network(job)
	local s = state()
	local g = job.group and s.groups and s.groups[job.group]
	if g and group_network_any(g) then return group_network(g) end
	if job.anchor and job.anchor.valid and N.network_of(job.anchor) then return N.active_of(job.anchor) end
	local surface = game.get_surface(job.surface)
	if not (surface and job.pos) then return nil end
	for _, e in pairs(surface.find_entities_filtered{ position = job.pos, name = N.node_names() }) do
		if N.network_of(e) then
			job.anchor = e
			return N.active_of(e)
		end
	end
	local best, best_d
	for _, e in pairs(surface.find_entities_filtered{ position = job.pos, radius = 2, name = N.node_names() }) do
		if N.network_of(e) then
			local dx, dy = e.position.x - job.pos.x, e.position.y - job.pos.y
			if not best or dx * dx + dy * dy < best_d then best, best_d = e, dx * dx + dy * dy end
		end
	end
	if best then
		job.anchor = best
		return N.active_of(best)
	end
	return nil
end

local function pool_add(job, key, count)
	local now = (job.pool[key] or 0) + count
	if now > -FLUID_EPS and now < FLUID_EPS then now = 0 end     -- fixed point remainders of fluids
	job.pool[key] = now
end

--- the ingredients and products of a job step (its pattern; a crafting pattern reads its recipe): def_ingredients above
local function step_ingredients(step) return def_ingredients(step.def) end
local function step_products(step) return def_products(step.def) end

--- whether a job step waits for its output `key`. Issue #171: only for the outputs the plan wants of the step (its
--- `keys`); another output of the pattern (a byproduct, which may come at a chance) never holds the job, as GT New
--- Horizons' AE2 ends a job by its requested output (CraftingCPUCluster: finalOutput). A step of a job started before
--- (no `keys`) waits for every output.
local function waits_for(step, key)
	return step.keys == nil or step.keys[key] == true
end

--- runs of a processing step whose wanted outputs are all back (received)
local function processing_done(step)
	local done
	for _, r in ipairs(step.def.outputs) do
		if waits_for(step, r.key) then
			local n = math.floor(((step.received[r.key] or 0) + FLUID_EPS) / r.amount)
			done = done and math.min(done, n) or n
		end
	end
	return math.min(done or 0, step.issued)
end

local monitor_progress                                  -- (the crafting monitors, below: they follow the job's progress, issue #140)

--- the job's total of finished runs (crafting steps count crafts, processing steps the outputs that came back)
local function update_done(job)
	local total = 0
	for _, step in ipairs(job.steps) do
		if step.kind == "processing" then step.done = processing_done(step) end
		total = total + step.done
	end
	job.done_runs = total
	monitor_progress(job)
end

--- Outputs of processing steps that came back (from the machine or as arrivals): credited to the steps that wait
--- for `key` (`first`: this step first), at most what their issued runs make. Returns the amount credited.
local function credit(job, key, amount, first)
	local left = amount
	local function give(step)
		if step.kind ~= "processing" or left <= 0 then return end
		local per = P.output_of(step.def, key)
		if per <= 0 then return end
		local open = step.issued * per - (step.received[key] or 0)
		if not is_fluid(key) then open = math.floor(open + 1e-9) end
		local n = math.min(left, open)
		if n > 0 then
			step.received[key] = (step.received[key] or 0) + n
			left = left - n
		end
	end
	if first then give(job.steps[first]) end
	for i, step in ipairs(job.steps) do
		if i ~= first then give(step) end
	end
	if amount - left > 0 then update_done(job) end
	return amount - left
end

--- Issue #159: the pool keys a fluid input may take (its own key first, then the others of its fluid in its range, in
--- key order) and what they hold together. `name`, `flex`, `lo`, `hi` as in a fluid map input.
local function pool_keys(job, key, name, flex, lo, hi)
	local out = { key }
	local total = job.pool[key] or 0
	if flex then
		local others
		for k, n in pairs(job.pool) do
			if k ~= key and n > 0 and flex_fits(k, name, lo, hi) then
				others = others or {}
				others[#others + 1] = k
			end
		end
		if others then
			table.sort(others)
			for _, k in ipairs(others) do
				out[#out + 1] = k
				total = total + job.pool[k]
			end
		end
	end
	return out, total
end

--- what the pool holds for an ingredient (a fluid without a temperature: every temperature in its range)
local function ing_pool(job, ing)
	local key = key_of(ing)
	if ing.type ~= "fluid" then return job.pool[key] or 0 end
	local total = job.pool[key] or 0
	local flex, lo, hi = ing_flex(ing)
	if flex then
		for k, n in pairs(job.pool) do
			if k ~= key and n > 0 and flex_fits(k, ing.name, lo, hi) then total = total + n end
		end
	end
	return total
end

--- Issue #602: the job's requested item goes on as it reaches the pool, up to the job's amount, as AE2-U's crafting CPU passes
--- on its final output (CraftingCPUCluster.injectItems; finalOutput.splitOutputToIngredient keeps what later steps still use as
--- an ingredient): to the block that asked for it first (a Crafting Card's block: N.deliverers of its waker, AE2-U's
--- injectCraftedItems, issue #426), the rest into the network; what fits nowhere stays in the pool. `job.sent` counts what went
--- on. Intermediates and byproducts stay in the pool until the job closes.
function M.hand_out(job, net)
	local key = job.item
	local n = math.min(job.pool[key] or 0, job.amount - (job.sent or 0))
	if n <= FLUID_EPS then return end
	for _, step in ipairs(job.steps) do                    -- (what the runs not handed out yet still take of it)
		if step.issued < step.runs then
			for _, ing in pairs(step_ingredients(step)) do
				if key_of(ing) == key then n = n - (step.runs - step.issued) * ing.amount end
			end
		end
	end
	if n <= FLUID_EPS then return end
	local moved = 0
	local deliver = job.owner and N.deliverers[job.waker or ""]
	if deliver then moved = math.min(n, deliver(job.owner, key, n) or 0) end
	if n - moved > FLUID_EPS then
		if is_fluid(key) then
			moved = moved + store_fluid(net, key, n - moved)
		else
			local name, q = N.parse_key(key)
			moved = moved + store_item(net, name, q, n - moved)
		end
	end
	if moved > 0 then
		pool_add(job, key, -moved)
		job.sent = (job.sent or 0) + moved
	end
end

--- move everything from the pool into the network; what does not fit stays in the pool (a job that is done hands out its
--- product first: M.hand_out)
local function flush_pool(job, net)
	if job.closing == "done" then M.hand_out(job, net) end
	for key, count in pairs(shallow_map(job.pool)) do
		local inserted = 0
		if count > 0 then
			if is_fluid(key) then
				inserted = store_fluid(net, key, count)
			else
				local name, q = N.parse_key(key)
				inserted = store_item(net, name, q, count)
			end
		end
		if inserted >= count - FLUID_EPS then job.pool[key] = nil else job.pool[key] = count - inserted end
	end
	return next(job.pool) == nil
end

--- Everything a machine holds of a lease: products into the pool (items and fluid output boxes). For a
--- processing lease (`step` given) the outputs of its pattern are credited to the step.
local function collect_output(job, net, machine, map, step)
	local function got(key, n)
		pool_add(job, key, n)
		if step then credit(job, key, n, step) end
	end
	local out = output_inventory(machine)
	if out then
		for _, c in pairs(N.bound(out).get_contents()) do
			local removed
			if with_data(c.name) then removed = N.remove_whole(out, c.name, c.quality, c.count)   -- (issue #480)
			else removed = out.remove{ name = c.name, count = c.count, quality = c.quality } end
			if removed > 0 then got(N.key_of(c.name, c.quality), removed) end   -- (issue #352: every quality is a key)
		end
	end
	if map and #map.outputs > 0 then
		local fb = M.T.boxes(machine)
		for _, o in pairs(map.outputs) do
			local f = o.index <= #fb and fb[o.index] or nil     -- a changed recipe may have fewer boxes
			if f and f.amount > 0 then
				got(N.fluid_key(f.name, f.temperature), f.amount)   -- (issue #159: at its temperature)
				fb[o.index] = nil
			end
		end
	end
end

local QI = {}                                         -- (an item spec for the engine, reused: issue #115)

--- unused inputs back into the pool (items and fluid input boxes); returns { key -> amount taken back }
local function take_back_input(job, machine, ingredients, map)
	local back = {}
	local inp = input_inventory(machine)
	if inp then
		for _, ing in pairs(ingredients) do
			local key = ing.type == "item" and N.item_exists(ing.name) and key_of(ing)   -- (issue #503: a removed item is gone)
			if key and not back[key] then
				local removed
				if with_data(ing.name) then                     -- (issue #480: the stacks without tags only)
					local q = ing.quality or "normal"
					local held = N.count_whole(inp, ing.name, q)
					removed = held > 0 and N.remove_whole(inp, ing.name, q, held) or 0
				else
					QI.name, QI.quality, QI.count = ing.name, ing.quality or "normal", nil
					local held = N.bound(inp).get_item_count(QI)
					QI.count = held
					removed = held > 0 and N.bound(inp).remove(QI) or 0
				end
				if removed > 0 then pool_add(job, key, removed) back[key] = removed end
			end
		end
	end
	if map and #map.inputs > 0 then
		local fb = M.T.boxes(machine)
		for _, i in pairs(map.inputs) do
			local f = i.index <= #fb and fb[i.index] or nil
			if f and f.amount > 0 then
				pool_add(job, N.fluid_key(f.name, f.temperature), f.amount)   -- (issue #159: at its temperature)
				back[i.key] = (back[i.key] or 0) + f.amount                   -- (counted for the input's key)
				fb[i.index] = nil
			end
		end
	end
	return back
end

--- nothing in progress and nothing left to craft with (fluid remainders below one craft count as empty)
local function machine_idle(machine, ingredients, map)
	if machine.crafting_progress > 0 then return false end
	local inp = input_inventory(machine)
	if not inp then return false end
	for _, ing in pairs(ingredients) do
		if ing.type == "item" and N.item_exists(ing.name) and N.bound(inp).get_item_count(ing.name) > 0 then return false end
	end
	if map and #map.inputs > 0 then
		local fb = M.T.boxes(machine)
		for _, i in pairs(map.inputs) do
			local f = i.index <= #fb and fb[i.index] or nil
			if f and f.amount >= i.amount then return false end
		end
	end
	return true
end

local function release_lease(s, job, lease)
	s.busy[lease.unit] = nil
	remove_value(job.leases, lease)
end

local function release_cpu(s, job)
	job.cpu = nil                                          -- (a legacy CPU of an older save, issue #145)
	local g = job.group and s.groups and s.groups[job.group]
	job.group = nil
	if g and g.job == job.id then
		g.job = nil
		group_changed(g)
	end
end

--- The job is over one way or the other; keep it visible for a while
local function finish(s, job, status, reason)
	job.status = status
	job.reason = reason or job.reason
	job.closing = nil
	job.tick_end = game.tick
	release_cpu(s, job)
	remove_value(s.active, job.id)
	s.finished[#s.finished + 1] = job.id
	s.await = nil
	--- its level maintainer checks again (issue #411: a bus or an interface with a Crafting Card names its own waker, "io")
	local waker = job.owner and N.wakers[job.waker or "maint"]
	if waker then waker(job.owner) end
end

--- Cancel or fail: stop handing out work, take unused inputs back, keep waiting for machines that
--- are still crafting so their products can be collected, then give the pool back to the network.
--- (What a processing job pushed into a chest is in the line: it cannot be taken back; outputs that come back
--- later go into storage.)
local function begin_closing(s, job, final_status, reason)
	if job.closing or job.status == "done" or job.status == "failed" or job.status == "cancelled" then return end
	job.closing = final_status
	job.reason = reason
	job.closing_steps = 0
	for _, lease in pairs(job.leases) do
		local step = job.steps[lease.step]
		if step and lease.machine.valid then take_back_input(job, lease.machine, step_ingredients(step), lease.fluid) end
	end
	if job.status == "queued" then job.status = "running" end
	s.await = nil
end

--- Queued jobs (paused: their CPU changed or went; or queued in an older save; or running on a legacy CPU of a save
--- from before issue #145) take a free multiblock CPU of their network with enough bytes (the smallest first).
local function assign_cpus(s)
	for _, id in pairs(s.active) do
		local job = s.jobs[id]
		if job and job.status == "queued" and not job.closing then
			local net = job_network(job)
			if net then
				local bytes = job_bytes(job)
				local given = false
				for _, g in ipairs(groups_in(s, net)) do
					if not g.job and g.bytes >= bytes and M.cpu_allows(g, job.owner) then
						give_group(g, job)
						given = true
						break
					end
				end
				job.wait = not given and "cpu-bytes" or nil
			end
		end
	end
end

--- One lease per machine: hand `batch` runs of ingredients to it. A crafting lease counts crafts
--- (products_finished), a processing lease remembers what it gave (to see what the machine used). False when it did not
--- start, and when an item did not fit, the runs of it that did (issue #815).
local function start_lease(s, job, step_index, machine, batch, map)
	local step = job.steps[step_index]
	local ingredients = step_ingredients(step)
	local inp = input_inventory(machine)
	if not inp then return false end
	for _, ing in pairs(ingredients) do               -- never hand out more than the pool holds
		if ing.type == "item" and not N.item_exists(ing.name) then return false end   -- (issue #503: an item no longer there)
		local per = ing.type == "fluid" and fixed_up(ing.amount) or ing.amount
		if ing_pool(job, ing) + FLUID_EPS < per * batch then return false end
	end
	local given = {}
	local function undo()
		for _, g in pairs(given) do
			if g.fluid then
				M.T.set_fluid(machine, g.index, nil)
			elseif g.got > 0 then
				if with_data(g.name) then N.remove_whole(inp, g.name, g.quality, g.got)    -- (issue #480)
				else inp.remove{ name = g.name, count = g.got, quality = g.quality } end
			end
			pool_add(job, g.key, g.got)
		end
	end
	for _, ing in pairs(ingredients) do
		if ing.type == "item" then
			local count = ing.amount * batch
			local key, q = key_of(ing), ing.quality or "normal"
			local inserted = inp.insert{ name = ing.name, count = count, quality = q }
			pool_add(job, key, -inserted)
			given[#given + 1] = { key = key, name = ing.name, quality = q, got = inserted }
			if inserted < count then undo() return false, math.floor(inserted / ing.amount) end   -- (the runs that fit: issue #815)
		end
	end
	local fb = M.T.boxes(machine)
	for _, i in pairs(map.inputs) do
		local leftover = fb[i.index]                        -- less than one craft: back into the pool first
		if leftover and leftover.amount > 0 then
			pool_add(job, N.fluid_key(leftover.name, leftover.temperature), leftover.amount)
			fb[i.index] = nil
		end
		local need_amount = i.amount * batch
		--- issue #159: from the input's own key first, then the other temperatures it takes; the box gets their mean
		--- temperature (all in the recipe's range)
		local keys, have = pool_keys(job, i.key, i.name, i.flex, i.lo, i.hi)
		local give = math.min(i.capacity, need_amount + math.max(0, math.min(FLUID_MARGIN, have - need_amount)))
		local parts, left, heat = {}, give, 0
		for _, k in ipairs(keys) do
			local n = math.min(left, job.pool[k] or 0)
			if n > 0 then
				parts[#parts + 1] = { k, n }
				heat = heat + n * N.fluid_temperature(k)
				left = left - n
			end
			if left <= 0 then break end
		end
		local amount = give - math.max(0, left)
		fb[i.index] = amount > 0 and { name = i.name, amount = amount, temperature = heat / amount } or nil
		local now = fb[i.index]
		local got = (now and now.name == i.name) and now.amount or 0
		local rest = got
		for _, part in ipairs(parts) do
			local n = math.min(rest, part[2])
			if n > 0 then
				pool_add(job, part[1], -n)
				given[#given + 1] = { key = part[1], lkey = i.key, fluid = true, index = i.index, got = n }
				rest = rest - n
			end
		end
		if got + FLUID_EPS < need_amount then undo() return false end
	end
	step.issued = step.issued + batch
	local lease = { machine = machine, unit = machine.unit_number, step = step_index, pid = step.pid, kind = step.kind,
		recipe = step.recipe, quality = step.quality, runs = batch, fluid = map }
	if step.kind == "crafting" then
		lease.finished0 = machine.products_finished
	else
		lease.given = {}
		for _, g in pairs(given) do
			local k = g.lkey or g.key                          -- (a fluid counts for its input's key: issue #159)
			lease.given[k] = (lease.given[k] or 0) + g.got
		end
		s.await = nil
	end
	job.leases[#job.leases + 1] = lease
	s.busy[machine.unit_number] = job.id
	return true
end

--- A processing pattern into a chest (the start of a line): every input of `batch` runs must fit; nothing is
--- taken back later, the outputs come back into the network.
local function push_chest(s, job, step_index, chest, batch)
	local step = job.steps[step_index]
	local inv = input_inventory(chest)
	if not inv then return false end
	local put = {}
	local function undo()
		for key, n in pairs(put) do
			local name, q = N.parse_key(key)
			if with_data(name) then N.remove_whole(inv, name, q, n)    -- (issue #480: never a stack with tags of the chest)
			else inv.remove{ name = name, count = n, quality = q } end
			pool_add(job, key, n)
		end
	end
	for _, ing in pairs(step_ingredients(step)) do
		if ing.type ~= "item" or not N.item_exists(ing.name) then undo() return false end   -- (issue #503)
		local count = ing.amount * batch
		local key = key_of(ing)
		if (job.pool[key] or 0) < count then undo() return false end
		local n = inv.insert{ name = ing.name, count = count, quality = ing.quality or "normal" }
		if n > 0 then
			pool_add(job, key, -n)
			put[key] = (put[key] or 0) + n
		end
		if n < count then undo() return false end
	end
	step.issued = step.issued + batch
	s.await = nil
	return true
end

--- the machine was given work of another job or pattern that failed there: not used again by this job for it
local function rejected(job, unit, pid)
	return job.rejected ~= nil and job.rejected[unit .. "|" .. pid] == true
end

local function reject(job, unit, pid)
	job.rejected = job.rejected or {}
	job.rejected[unit .. "|" .. pid] = true
end

--- Switch an idle machine to `recipe` (crafting patterns). What is left in it goes into the network first (items
--- of its input and output, its fluid boxes); when the network cannot take it all, the machine is not switched
--- (it is tried again later). Returns true when the machine has the recipe now (issue #352: in `quality`, nil for normal).
local function switch_recipe(net, machine, recipe, quality)
	if machine.crafting_progress > 0 then return false end
	local inp, out = input_inventory(machine), output_inventory(machine)
	local items, kept = {}, nil
	for _, inv in pairs({ inp, out }) do
		if inv then
			for _, c in pairs(inv.get_contents()) do
				local q, n, data = c.quality or "normal", c.count, with_data(c.name)
				if data then
					--- issue #480: by count only the stacks without tags; the ones with tags go in one by one (below)
					local whole = N.count_whole(inv, c.name, q)
					if whole < n then
						kept = kept or {}
						kept[#kept + 1] = { inv = inv, name = c.name, quality = q }
					end
					n = whole
				end
				if n > 0 then items[#items + 1] = { inv = inv, name = c.name, quality = q, count = n, data = data } end
			end
		end
	end
	local fb = M.T.boxes(machine)
	local held = {}
	for i = 1, #fb do
		local f = fb[i]
		if f and f.amount > 0 then held[#held + 1] = { index = i, name = f.name, amount = f.amount } end
	end
	N.no_arrival = true
	local fits = true
	for _, it in pairs(items) do
		if N.can_insert(net, it.name, it.quality, it.count) < it.count then fits = false end
	end
	for _, f in pairs(held) do
		if N.can_insert_fluid(net, f.name, f.amount) < f.amount - FLUID_EPS then fits = false end
	end
	if not fits then N.no_arrival = false return false end
	--- issue #480: a stack with tags (a player put a turret with kills into the machine) goes in with them (N.insert_stack keys it
	--- by its data); one the network does not take keeps the machine as it is (set_recipe would hand it back without its tags)
	for _, k in pairs(kept or {}) do
		for i = 1, #k.inv do
			local stack = k.inv[i]
			if stack.valid_for_read and stack.name == k.name and stack.quality.name == k.quality and not N.plain_stack(stack, stack.prototype) then
				N.insert_stack(net, stack)
				if stack.valid_for_read then N.no_arrival = false return false end
			end
		end
	end
	for _, it in pairs(items) do
		local removed = it.data and N.remove_whole(it.inv, it.name, it.quality, it.count)
			or it.inv.remove{ name = it.name, quality = it.quality, count = it.count }
		local stored = removed > 0 and N.insert(net, it.name, it.quality, removed) or 0
		if stored < removed then spill(machine, { name = it.name, quality = it.quality, count = removed - stored }) end
	end
	for _, f in pairs(held) do
		N.insert_fluid(net, f.name, f.amount)
		fb[f.index] = nil
	end
	local ok, returned = pcall(machine.set_recipe, recipe, quality or "normal")
	for _, it in pairs(ok and returned or {}) do              -- nothing should be left: never lose it anyway
		local stored = N.insert(net, it.name, it.quality or "normal", it.count)
		if stored < it.count then spill(machine, { name = it.name, quality = it.quality, count = it.count - stored }) end
	end
	N.no_arrival = false
	return ok and M.has_recipe(machine, recipe, quality)
end

--- issue #352: does the machine have `recipe` in `quality` (nil: normal)?
function M.has_recipe(machine, recipe, quality)
	local r, q = N.bound(machine).get_recipe()
	return r ~= nil and r.name == recipe and (q and q.name or "normal") == (quality or "normal")
end

--- A machine for a crafting step: one that has the recipe and is idle, else an idle one that is switched to it.
--- Returns the machine and its fluid map, or nil.
local function find_crafter(s, net, job, step, targets)
	if not prototypes.recipe[step.recipe] then return nil end
	--- issue #59, lever 3: the step's ingredient and product lists (a read of the recipe prototype makes new tables every
	--- time), the busy test before the engine's, and the second pass only over the machines the first one found free with
	--- another recipe (in their order: nothing the first pass does changes them)
	local ingredients, products = step_ingredients(step), step_products(step)
	local busy, others, locked = s.busy, nil, nil
	for _, t in pairs(targets) do
		local e = t.entity
		if t.mode == "craft" and not busy[t.unit] and e.valid and not e.disabled_by_script and not rejected(job, t.unit, step.pid) then
			if not EXT.open(s, t.prov) then locked = true                -- (issue #429: its provider's circuit lock)
			elseif M.has_recipe(e, step.recipe, step.quality) then
				local map, why = fluid_map(e, ingredients, products)
				if not map then reject(job, t.unit, step.pid) job.problem = why
				elseif machine_idle(e, ingredients, map) then return e, map, t end
			else
				others = others or {}
				others[#others + 1] = t
			end
		end
	end
	if not others then return nil, nil, locked and "locked" end
	for _, t in ipairs(others) do
		local e = t.entity
		if e.crafting_progress == 0 and switch_recipe(net, e, step.recipe, step.quality) then
			local map, why = fluid_map(e, ingredients, products)
			if map then return e, map, t end
			reject(job, t.unit, step.pid)
			job.problem = why
		end
	end
	return nil, nil, locked and "locked"
end

--- A target for a processing step: an idle machine ("push") or a chest ("chest"). Returns the entity, its mode and
--- the fluid map. Issue #158: a target with a `recipe` (a processing pattern that names its recipe, at an assembling
--- machine) is used when it has that recipe and is idle; else, after the other targets, an idle one is switched to it
--- (switch_recipe: what is left in it goes into the network first), as find_crafter does for crafting steps.
--- Issue #335: a chest of a provider in blocking mode (or locked, issue #346) that may not be pushed into now is passed by; the
--- fourth value is the chest's target entry (a chest found) or, when such a chest was passed by and nothing else was found,
--- why ("blocking" or "locked").
local function find_pusher(s, net, job, step, targets)
	local ingredients, products = step_ingredients(step), step_products(step)
	local others, blocked
	for _, t in pairs(targets) do
		local e = t.entity
		if e.valid and not s.busy[t.unit] and not rejected(job, t.unit, step.pid) then
			if t.mode == "chest" then
				local open, why = EXT.chest_open(s, t, step.pid)
				if open then return e, "chest", EMPTY_MAP, t end
				blocked = blocked or why
			elseif t.mode == "push" and not e.disabled_by_script then
				if not EXT.open(s, t.prov) then blocked = blocked or "locked"    -- (issue #429: its provider's circuit lock)
				elseif t.recipe and not M.has_recipe(e, t.recipe, t.quality) then
					others = others or {}
					others[#others + 1] = t
				else
					local map, why = fluid_map(e, ingredients, products, true)
					if not map then reject(job, t.unit, step.pid) job.problem = why
					elseif machine_idle(e, ingredients, map) then return e, "push", map, t end
				end
			end
		end
	end
	if not (others and net) then return nil, nil, nil, blocked end
	for _, t in ipairs(others) do
		local e = t.entity
		if e.crafting_progress == 0 and switch_recipe(net, e, t.recipe, t.quality) then
			local map, why = fluid_map(e, ingredients, products, true)
			if map then return e, "push", map, t end
			reject(job, t.unit, step.pid)
			job.problem = why
		end
	end
	return nil, nil, nil, blocked
end

--- crafts per hand-over that fit into the machine's fluid boxes
local function fluid_batch_limit(map, batch)
	for _, i in pairs(map.inputs) do
		batch = math.min(batch, math.floor(i.capacity / i.amount + 1e-9))
	end
	if map.max_out and map.max_out > 0 then
		for _, o in pairs(map.outputs) do
			batch = math.min(batch, math.floor(o.capacity / map.max_out + 1e-9))
		end
	end
	return batch
end

--- job status text key for the GUI while the job is running
local function set_wait(job, wait)
	job.wait = wait
end

--- Issue #557: the crafts a machine gets at one hand-over: MAX_BATCH, or more when it crafts that many in less than
--- BATCH_STEPS steps of a job (its crafting speed with modules, quality and Acceleration Cards, LuaEntity.crafting_speed, and
--- the recipe's time): a fast machine finished 16 crafts long before the job's next step collected them and handed out more,
--- and idled. The pool, the stack of each input and of the output limit it further (the hand-over). A recipe it does not know
--- yet (a processing pattern's machine without one): MAX_BATCH. (Fields: the main chunk is at Lua's limit of 200 locals.)
M.BATCH_STEPS = 2
M.recipe_time = {}                      -- recipe name -> its time in seconds (a pure function of the prototypes, per load)
--- (Issue #815: the second value is the name of the recipe the machine works with, also when its speed is not known.)
function M.crafts_per_tick(machine, step)
	local recipe = step.kind == "crafting" and step.def and step.def.recipe or nil
	if not recipe then
		local ok, r = pcall(machine.get_recipe)
		recipe = ok and r and r.name or nil
	end
	local t = recipe and M.recipe_time[recipe]
	if recipe and not t then
		local proto = prototypes.recipe[recipe]
		t = proto and proto.energy or 0
		M.recipe_time[recipe] = t
	end
	if not t or t <= 0 then return nil, recipe end
	local ok, speed = pcall(function() return machine.crafting_speed end)
	if not ok or not speed or speed <= 0 then return nil, recipe end
	return speed / (t * 60), recipe
end

--- (the second and third value, issue #815: the machine's crafts per tick and its recipe's name, for M.slot_runs)
function M.machine_batch(machine, step)
	local r, recipe = M.crafts_per_tick(machine, step)
	if not r then return MAX_BATCH, nil, recipe end
	return math.max(MAX_BATCH, math.ceil(r * M.BATCH_STEPS * STEP_TICKS)), r, recipe
end

--- Issue #815: the runs of a step whose item ingredients fit into the input slots of its machine, at most `batch`: per
--- ingredient the slot's size by the rule at M.recipe_slots (`r`, `recipe`: of M.machine_batch) less what the slot holds
--- (`inp`: the input inventory of a machine that still works, the top-up; nil for an empty one). An item that is not
--- there: 0. Until then a slot was one stack: no run at all of a recipe with more than a stack of an ingredient, and one
--- of a recipe with more than half a stack.
function M.slot_runs(batch, ingredients, r, recipe, inp)
	local f = recipe and M.recipe_slots(recipe) or nil
	local mult = f and M.slot_mult(f, r)
	for _, ing in pairs(ingredients) do
		if ing.type == "item" then
			local size = stack_size_of(ing.name)
			if not size then return 0 end
			local a = f and f.amounts[ing.name]
			if a and a * mult > size then size = a * mult end
			if inp then size = size - inp.get_item_count{ name = ing.name, quality = ing.quality or "normal" } end
			batch = math.min(batch, math.floor(size / ing.amount))
		end
	end
	return batch
end

--- Issue #815: the crafts a machine makes before the output slot of an item product must be emptied. Measured (the issue
--- has the table): a craft is always delivered whole, also above a stack (300 of an item that stacks to 100 lie in the
--- slot as 300), and the next one is delivered only when the slot is empty or holds a stack at most with it; until then
--- the machine holds the finished craft and its ingredients. So max(1, floor(stack / amount)), whatever the speed. (The
--- top-up and the early step took floor(stack / amount) alone: 0 for a product above a stack, so an early step on the
--- tick after the hand-over.)
function M.out_runs(batch, products)
	for _, pr in pairs(products) do
		if pr.type == "item" then
			local per = pr.amount or pr.amount_max
			local size = stack_size_of(pr.name)
			if size and per and per > 0 then batch = math.min(batch, math.max(1, math.floor(size / per))) end
		end
	end
	return batch
end

--- Issue #557: a machine that has `runs` to do runs out of work or fills its output slot (one stack of the product) before the
--- job's next regular step: the job is stepped earlier, at three quarters of that time (`job.early`, a tick, in storage like
--- `job.stepped`), so its machine is topped up and emptied in time. (A machine that makes more than a stack of its product in
--- a step, Gregtorio's molecular assembler on a fast recipe, idled for the rest of the step.)
function M.note_early(job, machine, step, runs)
	local r = M.crafts_per_tick(machine, step)
	if not r or runs <= 0 then return end
	--- (issue #815: a product above a stack gave 0 crafts here, so a time of 0: the job was stepped again on the tick after
	--- each hand-over, for nothing)
	local cap = M.out_runs(runs, step_products(step))
	local t = cap / r
	if t >= STEP_TICKS then return end
	local at = game.tick + math.max(1, math.floor(t * 0.75))
	if not job.early or at < job.early then job.early = at end
end

--- machine interactions a job may use in this step: STEP_OPS times the speed of its CPU (its co-processors), at most the map
--- setting "crafting operations per step" (issue #415: the accelerators of AE2-Unofficial reach 4096 co-processors; a step only
--- spends what it hands over, so the cap matters for a job with that many machines free at once)
local function job_ops(s, job)
	local g = job.group and s.groups and s.groups[job.group]
	if g then return math.min(STEP_OPS * group_speed(g), Sched.setting("job_ops")) end
	return STEP_OPS
end

--- A lease whose machine is idle again: products into the pool, unused inputs back. A crafting lease counts the
--- crafts the machine made (fewer than handed over: the rest is handed out again); a processing lease counts the
--- runs whose inputs the machine used (none: the machine does not take this pattern, it is not used again).
local function close_lease(s, job, net, lease)
	local m = lease.machine
	local step = job.steps[lease.step]
	if lease.kind == "crafting" then
		collect_output(job, net, m, lease.fluid)
		take_back_input(job, m, step_ingredients(step), lease.fluid)
		local runs = lease.runs
		if lease.finished0 then
			local crafted = m.products_finished - lease.finished0
			if crafted >= 0 and crafted < runs then
				step.issued = step.issued - (runs - crafted)
				runs = crafted
			end
		end
		step.done = step.done + runs
		update_done(job)
	else
		collect_output(job, net, m, lease.fluid, lease.step)
		local back = take_back_input(job, m, step_ingredients(step), lease.fluid)
		local used = lease.runs
		for _, ing in pairs(step_ingredients(step)) do
			local key = key_of(ing)
			local per = ing.type == "fluid" and fixed_up(ing.amount) or ing.amount
			local given = lease.given and lease.given[key] or per * lease.runs
			local left = back[key] or 0
			--- issue #270: a lease closes when the machine is idle, that is with less than one run of a fluid left; that
			--- rest is the pattern's surplus over what the machine's recipe takes (a pattern of 0.123457 or of 15 for a
			--- recipe of 0.1234564 or 14.4) or the margin, not a run it did not use. Counted as one, the last run was
			--- handed out again and the machine rejected for the pattern: the job waited for a machine forever. (The
			--- rest still went back into the pool above.)
			if ing.type == "fluid" and left < per - FLUID_EPS then left = 0 end
			used = math.min(used, math.floor((given - left) / per + 1e-6))
		end
		used = math.max(0, used)
		if used < lease.runs then step.issued = step.issued - (lease.runs - used) end
		if used == 0 then reject(job, lease.unit, lease.pid) end
		update_done(job)
	end
	release_lease(s, job, lease)
end

--- the job's position (its CPU's), a new table only when it moved (issue #59, lever 3)
local function set_pos(job, entity)
	local p, old = entity.position, job.pos
	if not (old and old.x == p.x and old.y == p.y) then job.pos = { x = p.x, y = p.y } end
end

--- Issue #827: a leased machine that stands at a full output (its status) gets its products collected. The hand-overs
--- plan the output by the runs a machine holds (M.out_runs, the fluid boxes in M.top_up), but a machine can make more than
--- its runs' products: with productivity the bonus products come on top (a chemical plant with productivity modules had
--- 200 sulfuric acid in a box of 200 and one craft left that could not finish), and so can anything else that fills the
--- output. Such a machine is never idle, so its lease never closed, and M.top_up collects only when it adds runs: with
--- every run handed out the job waited forever. Collected as M.top_up does (a processing lease's products are credited to
--- its step); the runs are counted when the lease closes. Called by the job's step for a lease that M.top_up left alone:
--- one status read per such lease and step. Returns true when it collected.
function M.unblock(job, net, lease)
	local m = lease.machine
	if m.status ~= defines.entity_status.full_output then return false end
	collect_output(job, net, m, lease.fluid, lease.kind ~= "crafting" and lease.step or nil)
	return true
end

--- Issue #557: top up a lease whose machine still works: when less than half a hand-over (M.machine_batch) is left of it, more
--- runs go in (the products made so far are collected first, so the output slot has room), as far as the pool, the input
--- slots and the output slot allow, and what it made so far counts as done. A fast machine then never waits for the job's
--- next step. Issue #752: also for a crafting pattern with fluid ingredients (the fluid boxes are refilled by their index,
--- as the hand-over fills them: a box holds a few crafts' worth, so such a machine ran dry between two steps) and for a
--- processing pattern in a machine (more runs into one that still works; what it made so far is collected and credited
--- to the step as at the end of the lease, and the lease remembers all it gave). Those two keep to the provider's lock
--- (issue #429: a provider with a lock mode hands over once per unlock) and need the provider the lease came from
--- (`lease.prov`, set at the hand-over). Not for ingredients with data (their hand-over has more to it), and never into a
--- chest (the blocking modes of issue #335 are its rule). Costs no operation of its own: it is the visit of the lease that
--- the job's step makes anyway. Returns true when it topped up.
function M.top_up(job, net, lease, step, s)
	if step.issued >= step.runs then return false end
	if lease.release then return false end              -- (issue #769: its machine goes to a step that waits for one)
	local m = lease.machine
	local map = lease.fluid
	local fluid_in = map ~= nil and map.inputs ~= nil and #map.inputs > 0
	local processing = lease.kind ~= "crafting"
	if not processing and not lease.finished0 then return false end
	if fluid_in or processing then
		local p = lease.prov and s and s.providers[lease.prov]
		if not p or p.lock then return false end
	end
	local inp = input_inventory(m)
	if not inp then return false end
	local ingredients = step_ingredients(step)
	local fb = fluid_in and M.T.boxes(m) or nil
	local want, rate, recipe = M.machine_batch(m, step)
	if fluid_in then want = fluid_batch_limit(map, want) end
	--- the runs the machine still has: a crafting lease counts its crafts, a processing lease what lies in the machine
	local left
	if processing then
		left = math.huge
		for _, ing in pairs(ingredients) do
			if ing.type == "item" then
				if with_data(ing.name) or not N.item_exists(ing.name) then return false end
				left = math.min(left, math.floor(inp.get_item_count{ name = ing.name, quality = ing.quality or "normal" } / ing.amount))
			end
		end
		for _, i in pairs(fluid_in and map.inputs or EMPTY_MAP.inputs) do
			local f = i.index <= #fb and fb[i.index] or nil
			left = math.min(left, math.floor((f and f.name == i.name and f.amount or 0) / i.amount + 1e-9))
		end
		if left == math.huge then return false end
	else
		left = lease.runs - (m.products_finished - lease.finished0)
	end
	if left * 2 > want then
		M.note_early(job, m, step, left)
		return false
	end
	local add = math.min(want - left, step.runs - step.issued)
	for _, ing in pairs(ingredients) do
		if ing.type == "item" then
			if with_data(ing.name) or not N.item_exists(ing.name) then return false end
			add = math.min(add, math.floor(ing_pool(job, ing) / ing.amount + 1e-9))
		elseif not fluid_in then
			return false                                   -- (a fluid ingredient without a box of the machine)
		end
	end
	for _, i in pairs(fluid_in and map.inputs or EMPTY_MAP.inputs) do
		local f = i.index <= #fb and fb[i.index] or nil
		if f and f.amount > 0 and f.name ~= i.name then return false end
		local _, have = pool_keys(job, i.key, i.name, i.flex, i.lo, i.hi)
		add = math.min(add, math.floor((i.capacity - (f and f.amount or 0)) / i.amount + 1e-9), math.floor(have / i.amount + 1e-9))
	end
	if add > 0 then add = M.slot_runs(add, ingredients, rate, recipe, inp) end   -- (issue #815: what the input slots still take)
	--- (the item products of what it holds then must fit the output slots: issue #815, M.out_runs. A processing lease
	--- counts its runs by what lies in the input, so the craft the machine is working on comes on top: without it a
	--- machine got a second run of a product that fills the slot once, held the second craft for a slot nobody emptied
	--- any more once every run was handed out, and the job never ended.)
	local held = math.max(0, left)
	if processing and add > 0 and m.crafting_progress > 0 then held = held + 1 end
	add = math.min(add, M.out_runs(math.huge, step_products(step)) - held)
	if map and map.max_out and map.max_out > 0 then          -- (the fluid products of what it holds then must fit their boxes)
		for _, o in pairs(map.outputs) do
			add = math.min(add, math.floor(o.capacity / map.max_out + 1e-9) - held)
		end
	end
	if add <= 0 then return false end
	collect_output(job, net, m, map, processing and lease.step or nil)
	if not processing then
		local crafted = m.products_finished - lease.finished0      -- (what it made so far counts now: the job's progress)
		if crafted > 0 then
			step.done = step.done + crafted
			lease.runs = lease.runs - crafted
			lease.finished0 = lease.finished0 + crafted
			update_done(job)
		end
	end
	--- the hand-over; `given`: { key, got, name, quality } of an item, { key, got, index, lkey } of a fluid
	local given = {}
	local function undo()
		for _, g in ipairs(given) do
			if g.index then
				local f = fb[g.index]
				local rest = f and f.amount - g.got or 0
				fb[g.index] = rest > FLUID_EPS and { name = f.name, amount = rest, temperature = f.temperature } or nil
			elseif g.got > 0 then
				inp.remove{ name = g.name, count = g.got, quality = g.quality }
			end
			pool_add(job, g.key, g.got)
			if processing then
				local k = g.lkey or g.key
				lease.given[k] = (lease.given[k] or 0) - g.got
			end
		end
	end
	local function note(g)
		given[#given + 1] = g
		if processing then
			lease.given = lease.given or {}
			local k = g.lkey or g.key
			lease.given[k] = (lease.given[k] or 0) + g.got
		end
	end
	for _, ing in pairs(ingredients) do
		if ing.type == "item" then
			local key, q = key_of(ing), ing.quality or "normal"
			local n = ing.amount * add
			local got = inp.insert{ name = ing.name, count = n, quality = q }
			pool_add(job, key, -got)
			note({ key = key, got = got, name = ing.name, quality = q })
			if got < n then undo() return false end
		end
	end
	for _, i in pairs(fluid_in and map.inputs or EMPTY_MAP.inputs) do
		local f = i.index <= #fb and fb[i.index] or nil
		local cur = f and f.amount or 0
		local need_amount = i.amount * add
		--- issue #159: from the input's own key first, then the other temperatures it takes; the box gets the mean
		--- temperature of what it holds and what comes
		local keys = pool_keys(job, i.key, i.name, i.flex, i.lo, i.hi)
		local parts, rest, heat = {}, need_amount, cur * (f and f.temperature or 0)
		for _, k in ipairs(keys) do
			local n = math.min(rest, job.pool[k] or 0)
			if n > 0 then
				parts[#parts + 1] = { k, n }
				heat = heat + n * N.fluid_temperature(k)
				rest = rest - n
			end
			if rest <= FLUID_EPS then break end
		end
		local amount = need_amount - math.max(0, rest)
		if amount > 0 then fb[i.index] = { name = i.name, amount = cur + amount, temperature = heat / (cur + amount) } end
		local now = fb[i.index]
		local got = math.max(0, ((now and now.name == i.name) and now.amount or 0) - cur)
		local share = got
		for _, part in ipairs(parts) do
			local n = math.min(share, part[2])
			if n > 0 then
				pool_add(job, part[1], -n)
				note({ key = part[1], got = n, index = i.index, lkey = i.key })
				share = share - n
			end
		end
		if got + FLUID_EPS < need_amount then undo() return false end
	end
	lease.runs = lease.runs + add
	step.issued = step.issued + add
	job.fed = (job.fed or 0) + 1                         -- (the top-ups of this job: its window and the tests)
	if processing and s then s.await = nil end
	M.note_early(job, m, step, processing and left + add or lease.runs)
	return true
end

--- `work.ops`: machine interactions left for this job in this step (counted down)
local function job_step(s, job, work)
	if job.status == "queued" and not job.closing then return end
	local net = job_network(job)
	if not net then set_wait(job, "no-network") return end
	local group = job.group and s.groups and s.groups[job.group]
	if group and not job.closing then
		if not (group.job == job.id and group.status == "ok") then     -- (settle_group pauses it; never seen)
			release_cpu(s, job)
			job.status = "queued"
			set_wait(job, nil)
			return
		end
		if group.anchor and group.anchor.valid then set_pos(job, group.anchor) end
	elseif not job.closing then                             -- no CPU (it was removed): pause until another one is free
		release_cpu(s, job)
		job.status = "queued"
		set_wait(job, nil)
		return
	end

	local progress = false

	--- Issue #769: a step that found no machine at the last visit (`job.starve`, its index) while another step holds two
	--- or more machines more than it, among them one it could use: one such lease is not topped up any more
	--- (`lease.release`), runs out and ends, and the passes below start at the waiting step, which takes the machine and
	--- keeps it by its own top-ups. So steps that share machines end up with shares that differ by one at most, and every
	--- machine stays topped up. (M.SHARE: scratch tables outside `storage`, read only within this call.)
	local first_step = 1
	local starve = not job.closing and job.starve and job.steps[job.starve]
	if starve and starve.issued < starve.runs then
		first_step = job.starve
		M.SHARE = M.SHARE or { stamp = 0, n = {}, at = {}, unit = {} }
		local sh = M.SHARE
		sh.stamp = sh.stamp + 1
		local stamp = sh.stamp
		for _, l in ipairs(job.leases) do
			if sh.at[l.step] ~= stamp then sh.at[l.step], sh.n[l.step] = stamp, 0 end
			sh.n[l.step] = sh.n[l.step] + 1
		end
		local mine = sh.at[job.starve] == stamp and sh.n[job.starve] or 0
		local list = (ensure_patterns(s)[net.id] or NO_PATTERNS).targets[starve.pid]
		for _, tg in pairs(list or {}) do sh.unit[tg.unit] = stamp end
		local best, best_n
		for _, l in ipairs(job.leases) do
			if l.release then
				best = nil                                -- (one is ending already: wait for it)
				break
			end
			local n = sh.n[l.step]
			if l.step ~= job.starve and n >= mine + 2 and sh.unit[l.unit] == stamp and (not best_n or n > best_n) then
				best, best_n = l, n
			end
		end
		if best then best.release = true end
	end
	job.starve = nil

	--- 1) collect finished machines
	for _, real in pairs(shallow(job.leases)) do
		if work.ops > 0 then
			local m = real.machine
			if not m.valid then
				release_lease(s, job, real)
				if not job.closing then
					begin_closing(s, job, "failed", { "fork-me-craft.reason-machine-lost" })
				end
			else
				local step = job.steps[real.step]
				local recipe_changed = real.kind == "crafting" and not M.has_recipe(m, real.recipe, real.quality)
				if recipe_changed and not job.closing then
					take_back_input(job, m, step_ingredients(step), real.fluid)
					collect_output(job, net, m, real.fluid)
					release_lease(s, job, real)
					begin_closing(s, job, "failed", { "fork-me-craft.reason-recipe-changed" })
					progress = true
				elseif recipe_changed or machine_idle(m, step_ingredients(step), real.fluid) then
					close_lease(s, job, net, real)
					progress = true
				elseif not job.closing and M.top_up(job, net, real, step, s) then   -- (issues #557, #752: still working, nearly done)
					progress = true
				elseif M.unblock(job, net, real) then                 -- (issue #827: it stands at a full output)
					progress = true
				end
				work.ops = work.ops - 1
			end
		end
	end

	if not job.closing then M.hand_out(job, net) end        -- (issue #602: the product goes on as it comes)

	--- 2) closing: give everything back
	if job.closing then
		job.closing_steps = job.closing_steps + 1
		local empty = flush_pool(job, net)
		if #job.leases > 0 and job.closing_steps > STALL_STEPS then
			for _, lease in pairs(shallow(job.leases)) do          -- machine never finished: leave the rest in it
				release_lease(s, job, lease)
			end
		end
		if #job.leases == 0 and empty then
			finish(s, job, job.closing, job.reason)
		else
			set_wait(job, "delivering")
		end
		return
	end

	--- 3) hand out work. Issue #769: in passes over the plan's steps, one hand-over per step and pass, as long as a pass
	--- handed something out and operations are left. Before, each step took every machine it could before the next step
	--- was looked at: steps that share machines (iron and copper cast in the same foundries, cable and circuits made by the
	--- same assemblers) then ran one after the other, and the end product came only when everything before it was handed
	--- out. A step that could not hand out once is not asked again in this visit (the search for a machine is the cost).
	local waiting
	local targets_of = (ensure_patterns(s)[net.id] or NO_PATTERNS).targets
	--- (no closure and no table per visit: a job is stepped every 20 ticks. M.CLOSED notes the steps that could not hand
	--- out in this visit by a stamp of the visit, kept outside `storage`: it is only compared within one call.)
	M.CLOSED = M.CLOSED or { stamp = 0 }
	local closed = M.CLOSED
	closed.stamp = closed.stamp + 1
	local stamp, any = closed.stamp, true
	local steps_n = #job.steps
	local starve_held
	while any and work.ops > 0 do
		any = false
		for k = 0, steps_n - 1 do
			local i = (first_step - 1 + k) % steps_n + 1       -- (issue #769: the step that waited for a machine first)
			local step = job.steps[i]
			if work.ops <= 0 then break end
			if step.issued < step.runs and closed[i] ~= stamp then
				--- one hand-over of step `i`; it leaves the block early when it has nothing to hand out or no machine (the
				--- reason into `waiting`)
				local handed = false
				repeat
					local ingredients, products = step_ingredients(step), step_products(step)
					local targets = targets_of[step.pid] or {}
					local batch = step.runs - step.issued                     -- (issue #557: the machine's share follows below)
					--- only what the pool holds (issue #815: what the target's slots take follows below, when the target is
					--- known; one stack per item ingredient, as it was here, left no run of a pattern with more than that)
					for _, ing in pairs(ingredients) do
						local per = ing.type == "fluid" and fixed_up(ing.amount) or ing.amount
						batch = math.min(batch, math.floor(ing_pool(job, ing) / per + 1e-9))
						if ing.type == "item" and not stack_size_of(ing.name) then batch = 0 end   -- (an item no longer there)
					end
					if batch <= 0 then waiting = waiting or "ingredients" break end
					local machine, mode, map, chest
					if step.kind == "crafting" then
						machine, map, chest = find_crafter(s, net, job, step, targets)   -- (issue #429: its target entry, or "locked")
						mode = "craft"
					else
						machine, mode, map, chest = find_pusher(s, net, job, step, targets)
					end
					if not machine then
						--- (no machine at all, not a lock or a blocking chest: the step may get one of another step's. Of the
						--- steps that wait, the one with the fewest machines is noted: the first one in plan order usually
						--- has its share already and only wants more.)
						if not chest then
							local held = 0
							for _, l in ipairs(job.leases) do if l.step == i then held = held + 1 end end
							if not starve_held or held < starve_held then job.starve, starve_held = i, held end
						end
						waiting = waiting or chest or "machine"
						break
					end
					if mode == "chest" then
						--- a chest: a stack per item ingredient, and one run of a pattern with more than that (issue #815)
						batch = math.min(batch, MAX_BATCH)
						for _, ing in pairs(ingredients) do
							if ing.type == "item" then
								batch = math.min(batch, math.max(1, math.floor(stack_size_of(ing.name) / ing.amount)))
							end
						end
					else
						local share, rate, recipe = M.machine_batch(machine, step)                             -- (issue #557)
						batch = M.slot_runs(math.min(batch, share), ingredients, rate, recipe)                 -- (issue #815)
						batch = M.out_runs(batch, products)             -- the products must fit into the output slots
						batch = fluid_batch_limit(map, batch)
						if batch <= 0 then waiting = waiting or "machine" break end
					end
					local ok
					if mode == "chest" then                        -- a full chest (the line is backed up): one run, else wait
						local runs = batch
						ok = push_chest(s, job, i, machine, batch)
						if not ok and batch > 1 then
							runs = 1
							ok = push_chest(s, job, i, machine, 1)
						end
						if ok then EXT.pushed(s, chest, step.pid, step.def, runs) end   -- (issues #335, #346: smart blocking, the lock)
					else
						collect_output(job, net, machine, map)
						local fit
						ok, fit = start_lease(s, job, i, machine, batch, map)
						--- (issue #815: the machine took less of an item than M.slot_runs says, a rule of the engine that is
						--- not known here: the runs that did fit, instead of no machine for the step)
						if not ok and fit and fit >= 1 and fit < batch then
							batch = fit
							ok = start_lease(s, job, i, machine, batch, map)
						end
						--- (issue #752: the lease names the provider it came from, for the top-up's look at its lock; every kind of step
						--- is stepped early when its machine runs out before the next step)
						if ok then job.leases[#job.leases].prov = chest and chest.prov or nil end
						if ok then M.note_early(job, machine, step, batch) end                              -- (issue #557)
						if not ok and step.kind == "processing" then reject(job, machine.unit_number, step.pid) end
						if ok then EXT.handed(s, chest) end              -- (issue #429: a pulse lock after a hand-over into a machine)
					end
					if not ok then waiting = waiting or "machine" break end
					work.ops = work.ops - 1
					progress = true
					handed = true
				until true
				if handed then any = true else closed[i] = stamp end
			end
		end
	end
	if not waiting then
		for _, step in ipairs(job.steps) do
			if step.issued < step.runs then waiting = "machine" break end
		end
	end

	--- 4) done?
	if job.done_runs >= job.total_runs and #job.leases == 0 then
		--- issue #710: the product came by chance and less of it than asked for: more runs, while the network has the
		--- ingredients
		if M.chance_top_up(job, net) then
			set_wait(job, nil)
			return
		end
		job.closing = "done"
		job.closing_steps = 0
		set_wait(job, nil)
		s.await = nil
		if flush_pool(job, net) then finish(s, job, "done") end
		return
	end

	--- 5) stalled: nothing arrives and nothing can be started. A shortfall (probabilistic products,
	---    fluid rounding) is topped up from network storage; otherwise the job fails after STALL_STEPS.
	if not waiting and #job.leases == 0 then
		for _, step in ipairs(job.steps) do
			if step.kind == "processing" and step.done < step.issued then waiting = "outputs" break end
		end
	end
	if progress then
		job.idle = 0
		set_wait(job, nil)
	else
		set_wait(job, waiting or (#job.leases > 0 and "crafting" or nil))
		if #job.leases == 0 and waiting == "ingredients" then
			for _, step in pairs(job.steps) do
				if step.issued < step.runs then
					for _, ing in pairs(step_ingredients(step)) do
						local key = key_of(ing)
						if ing.type == "fluid" then
							local short = fixed_up(ing.amount) - ing_pool(job, ing)
							if short > 0 then
								--- its own key first, then (issue #159) the other temperatures it takes
								local want = short + FLUID_MARGIN
								local flex, lo, hi = ing_flex(ing)
								local got = fluids.remove_key(net, key, want)
								if got > 0 then pool_add(job, key, got) job.idle = 0 end
								if flex and got < want then
									for _, k in ipairs(N.fluid_keys(net, ing.name)) do
										if k ~= key and flex_fits(k, ing.name, lo, hi) then
											local n = fluids.remove_key(net, k, want - got)
											if n > 0 then pool_add(job, k, n) job.idle = 0 got = got + n end
											if got >= want then break end
										end
									end
								end
							end
						else
							local short = ing.amount - (job.pool[key] or 0)
							if short > 0 then
								local got = N.extract(net, ing.name, ing.quality or "normal", short)
								if got > 0 then pool_add(job, key, got) job.idle = 0 end
							end
						end
					end
					break
				end
			end
		end
		job.idle = job.idle + 1
		if job.idle > STALL_STEPS then
			begin_closing(s, job, "failed", { "fork-me-craft.reason-stalled", job.wait and { "fork-me-craft.wait-" .. job.wait } or "" })
		end
	end
end

local function prune_finished(s)
	while #s.finished > 0 do
		local job = s.jobs[s.finished[1]]
		if not job or #s.finished > MAX_FINISHED or game.tick - (job.tick_end or 0) > KEEP_FINISHED_TICKS then
			if job then s.jobs[job.id] = nil end
			table.remove(s.finished, 1)
		else
			break
		end
	end
end

--- the jobs of this tick: round robin from s.jcursor, each at most once per STEP_TICKS, at most `budget` of them;
--- a step gets its CPU's operations for every STEP_TICKS since the job's last step (MAX_CATCH_UP at most)
local function step_jobs(s, tick, budget)
	local n = #s.active
	if n == 0 then return end
	local done = 0
	for _ = 1, n do
		if done >= budget or #s.active == 0 then break end
		if s.jcursor > #s.active then s.jcursor = 1 end
		local id = s.active[s.jcursor]
		s.jcursor = s.jcursor + 1
		local job = s.jobs[id]
		if job and (job.status == "queued" or job.status == "running") then
			local since = tick - (job.stepped or (tick - STEP_TICKS))
			if since >= STEP_TICKS or (job.early and tick >= job.early) then     -- (issue #557: a machine runs out sooner)
				if job.stepped then Sched.sample("jobs", since, 1) end
				job.stepped = tick
				job.early = nil
				done = done + 1
				local scale = math.max(1, math.min(math.floor(since / STEP_TICKS), MAX_CATCH_UP))
				job_step(s, job, { ops = job_ops(s, job) * scale })
			end
		end
	end
end

--- every tick (control.lua): CPUs and pruning every STEP_TICKS, the due jobs, a provider rescan every
--- PROVIDER_SCAN_TICKS, then the tick hooks (maintainers and circuit interfaces)
function M.on_tick(tick)
	local s = storage.fork_ae2
	if not s then return end
	if tick % STEP_TICKS == 0 then
		if #s.active > 0 then assign_cpus(s) end
		prune_finished(s)
	end
	--- issue #38: the steps per tick follow the running jobs (each stepped every STEP_TICKS), between the settings
	if #s.active > 0 then step_jobs(s, tick, Sched.load_budget(#s.active, STEP_TICKS, Sched.setting("jobs"), Sched.setting("jobs_max"))) end
	if tick % PROVIDER_SCAN_TICKS == 0 then maintenance(s, 1) end
	for _, hook in pairs(M.step_hooks) do hook(s, tick) end
end

--------------------------------------------------------------------------------
--- arrivals: outputs of processing patterns that come back into the network (N.on_arrival)
--------------------------------------------------------------------------------

--- net id -> key -> { job ids } of running jobs with processing steps that wait for outputs (rebuilt when a job
--- hands out processing work, closes or ends, or the graph changes: s.await = nil)
local function await_index(s)
	if s.await then return s.await end
	local idx = {}
	for _, id in ipairs(s.active) do
		local job = s.jobs[id]
		if job and not job.closing and job.status == "running" then
			local net
			for _, step in ipairs(job.steps) do
				if step.kind == "processing" and step.issued > 0 then
					net = net or job_network(job)
					if net then
						local keys = idx[net.id] or {}
						idx[net.id] = keys
						for _, r in ipairs(step.def.outputs) do
							if waits_for(step, r.key) then
								local ids = keys[r.key] or {}
								keys[r.key] = ids
								if ids[#ids] ~= id then ids[#ids + 1] = id end
							end
						end
					end
				end
			end
		end
	end
	s.await = idx
	return idx
end

--- what the jobs of `net` still wait for of `key`
local function awaiting(net, key)
	local s = storage.fork_ae2
	if not s then return 0 end
	local keys = await_index(s)[net.id]
	local ids = keys and keys[key]
	if not ids then return 0 end
	local n = 0
	for _, id in ipairs(ids) do
		local job = s.jobs[id]
		for _, step in ipairs(job and job.steps or {}) do
			if step.kind == "processing" and waits_for(step, key) then
				local per = P.output_of(step.def, key)
				if per > 0 then n = n + math.max(0, step.issued * per - (step.received[key] or 0)) end
			end
		end
	end
	return n
end

local function on_arrival(net, key, count)
	local s = storage.fork_ae2
	if not s then return 0 end
	if s.locked then EXT.arrived(s, net, key, count) end       -- (issue #346: the locks see every arrival)
	local keys = await_index(s)[net.id]
	local ids = keys and keys[key]
	if not ids then return 0 end
	local left = count
	for _, id in ipairs(ids) do
		local job = s.jobs[id]
		if job and not job.closing and job.status == "running" then
			local got = credit(job, key, left)
			if got > 0 then
				pool_add(job, key, got)
				job.idle = 0
				left = left - got
			end
		end
		if left <= FLUID_EPS then break end
	end
	return count - left
end
N.on_arrival = on_arrival
N.awaiting = awaiting

--------------------------------------------------------------------------------
--- public interface
--------------------------------------------------------------------------------

--- Resources the network can craft: { key, ... } (items by name, fluids as "fluid/<name>"), and the
--- table of patterns the network cannot use: { total = n, [reason] = n }
function M.craftable(net)
	local s = state()
	local p = ensure_patterns(s)[net.id]
	if not p then return {}, { total = 0 } end
	local keys = {}
	for key in pairs(p.items) do
		if proto_of(key) then keys[#keys + 1] = key end
	end
	table.sort(keys)
	return keys, p.ignored
end

--- Sprite path, localised name and kind of a resource key (nil when the prototype is gone)
function M.describe(key)
	local proto = proto_of(key)
	if not proto then return nil end
	if is_fluid(key) then
		local _, deg = N.split_fluid_key(key)
		return { key = key, name = fluid_name(key), fluid = true, sprite = "fluid/" .. fluid_name(key), localised_name = fluids.key_name(key),
			temperature = deg }
	end
	local name, q = N.parse_key(key)                           -- (issue #352: with its quality)
	local qp = q ~= "normal" and prototypes.quality[q] or nil
	return { key = key, name = name, quality = q, fluid = false, sprite = "item/" .. name,
		localised_name = qp and { "", proto.localised_name, " (", qp.localised_name, ")" } or proto.localised_name }
end

--- Crafting CPUs of the network: CPUs, free job slots, powered CPUs, job slots (a multiblock CPU has one; it is
--- powered when its network works)
function M.cpu_summary(net)
	local s = state()
	local total, free, powered, slots = 0, 0, 0, 0
	for _, g in ipairs(groups_in(s, net)) do
		total, slots = total + 1, slots + 1
		if not g.job then free = free + 1 end
		if group_network(g) then powered = powered + 1 end
	end
	return total, free, powered, slots
end

--- true when a powered CPU of the network has a free job slot (a new job would run at once)
function M.free_slot(net)
	local s = state()
	for _, g in ipairs(groups_in(s, net)) do
		if not g.job and group_network(g) then return true end
	end
	return false
end

--- issue #411: is job `id` still under way (queued, running or handing its products over)? (no copy of the job, as M.job makes)
function M.job_running(id)
	local job = id and state().jobs[id]
	return job ~= nil and (job.status == "queued" or job.status == "running")
end

--- the id of an active job of the network that crafts `key`, nil if there is none
function M.active_job_for(net, key)
	local s = state()
	for _, id in pairs(s.active) do
		local job = s.jobs[id]
		if job and job.item == key and not job.closing then
			local jn = job_network(job)
			if jn and jn.id == net.id then return id end
		end
	end
	return nil
end

--- `fresh` rescans all pattern providers first (user actions); the GUI preview uses the cache
--- that the round robin rescan keeps current.
function M.plan(net, key, amount, fresh, fresh_only)
	local s = state()
	if not (proto_of(key) and amount and amount >= 1) then return nil end
	if fresh then refresh_providers(s) end
	return make_plan(s, net, key, math.floor(amount), fresh_only)
end

--- issue #50: { hits, misses } of the kept plans since the load (tests, the benchmark)
function M.kept_plan_stats() return { hits = kept_stats.hits, misses = kept_stats.misses } end

--- Issue #5: before a job starts, the providers of its plan's patterns are scanned (not every provider of the map:
--- 200 of them cost 18 ms); true when a pattern changed (then the plan is made again).
local function rescan_plan(s, net, plan)
	local pats = s.patterns[net.id]
	if not (pats and pats.prov) then return false end
	local units, seen = {}, {}
	for _, st in ipairs(plan.steps or {}) do
		for _, unit in ipairs(pats.prov[st.pid] or {}) do
			if not seen[unit] then
				seen[unit] = true
				units[#units + 1] = unit
			end
		end
	end
	table.sort(units)
	local dirty = s.dirty
	for _, unit in ipairs(units) do
		local p = s.providers[unit]
		if p and p.entity.valid then scan_provider(p) else drop_provider(s, unit) end
	end
	return s.dirty and not dirty
end

--- the job step of a planned step
local function job_step_of(st)
	local step = { pid = st.pid, def = st.def, kind = st.def.kind, recipe = st.def.recipe, quality = st.def.quality, runs = st.runs,
		issued = 0, done = 0 }
	if step.kind == "processing" then
		step.received = {}
		step.keys = st.keys and copy_map(st.keys) or nil       -- issue #171: the outputs the job waits for
	end
	return step
end

--------------------------------------------------------------------------------
--- Issue #532: what the failed starts lacked
--------------------------------------------------------------------------------
--- A job never waits for an ingredient the network lacks: M.start refuses its plan ("missing", plan.missing: the raw part of
--- what it would craft). Who asked tries again later: a level maintainer's row, a Crafting Card (ME Interface, export bus,
--- ME Logistic Interface). They note here what their last start lacked (the maintainer's choice of 2026-10-26, option A of
--- the issue): `storage.fork_ae2.wmissing[owner] = { unit, keys = { key -> { n = missing, have = the network's count
--- then } }, upto }`, kept until `upto` (the owner's next try and one more) unless it notes again: a start that succeeds, a
--- row that is stocked, or an owner that stops trying drops it. The ME Logistic Interface asks the robots for it
--- (M.waiting_needs).
M.missing_hooks = {}                         -- functions(net): what the failed starts of `net` lack changed
--- (per load, never saved; one table: this file is at Lua's limit of 200 locals) ver: a change of the notes, the lookups
--- below are made again; cache: network id -> { ver, gver, upto, totals = { key -> { sum, base } } }; none: no needs
M.wmiss = { ver = 0, cache = {}, none = {} }

--- `owner` (a string naming the block and its row or key), the member `unit` of network `net`: its last start lacked
--- `missing` ({ key -> count }; nil or empty: nothing, the note goes), noted until tick `upto`
function M.note_missing(owner, unit, net, missing, upto)
	local s = state()
	local all = s.wmissing
	if not (missing and next(missing)) then
		if all and all[owner] then
			all[owner] = nil
			M.wmiss.ver = M.wmiss.ver + 1
			if net then for _, h in ipairs(M.missing_hooks) do h(net) end end
		end
		return
	end
	if not all then
		all = {}
		s.wmissing = all
	end
	local now = game.tick
	for o, m in pairs(all) do                                       -- (notes that ran out go)
		if m.upto < now then all[o] = nil end
	end
	local keys = {}
	for key, n in pairs(missing) do
		if n > 0 then keys[key] = { n = n, have = N.count_key(net, key) } end
	end
	all[owner] = { unit = unit, keys = keys, upto = upto }
	M.wmiss.ver = M.wmiss.ver + 1
	for _, h in ipairs(M.missing_hooks) do h(net) end
end

--- what the failed starts of network `net` lack: { key -> { sum = what they lacked together, base = the lowest count the
--- network had when one was noted } } (the need now: sum + base - the network's count). Made again only when a note, the
--- graph or a note's time changed (outside storage, from storage only).
function M.waiting_needs(net)
	local all = storage.fork_ae2 and storage.fork_ae2.wmissing
	local W = M.wmiss
	if not (net and all and next(all)) then return W.none end
	local now, gver = game.tick, N.version()
	local c = W.cache[net.id]
	if not (c and c.ver == W.ver and c.gver == gver and now <= c.upto) then
		local totals, upto = {}, math.huge
		for _, m in pairs(all) do
			if m.upto >= now and N.network_of_unit(m.unit) == net then
				if m.upto < upto then upto = m.upto end
				for key, v in pairs(m.keys) do
					local t = totals[key]
					if not t then
						t = { sum = 0, base = v.have }
						totals[key] = t
					end
					t.sum = t.sum + v.n
					if v.have < t.base then t.base = v.have end
				end
			end
		end
		c = { ver = W.ver, gver = gver, upto = upto, totals = totals }
		W.cache[net.id] = c
	end
	return c.totals
end

--- Start a job for `amount` of `key` in the network of `entity` (a network member such as the
--- terminal). `owner`: unit number of the level maintainer that asked for it (nil for a player).
--- Returns the job id, or nil, a reason key and the plan. Issue #6: the job needs a CPU now (a free multiblock CPU
--- with plan.bytes): else "cpu-too-small" (plan.biggest: the biggest CPU's bytes) or "no-free-cpu". Issue #350: `want`,
--- the CPU the player chose (nil: the first that fits and takes the request), and the CPU's mode (pick_cpu). Issue #411:
--- `waker`, the name of the N.wakers function that the job's end calls with `owner` (nil: the level maintainer's).
function M.start(entity, key, amount, owner, want, waker)
	local s = state()
	local net = network_of(entity)
	if not net then return nil, "no-network" end
	amount = math.floor(tonumber(amount) or 0)
	if amount < 1 then return nil, "bad-amount" end
	if amount > (is_fluid(key) and MAX_FLUID_AMOUNT or MAX_AMOUNT) then return nil, "too-many" end
	if not proto_of(key) then return nil, "no-pattern" end
	if #groups_in(s, net) == 0 then return nil, "no-cpu" end
	local plan = make_plan(s, net, key, amount)
	if rescan_plan(s, net, plan) then plan = make_plan(s, net, key, amount) end
	if plan.no_pattern then return nil, "no-pattern", plan end
	if not plan.ok then return nil, "missing", plan end
	--- issue #418: a player's request joins a player's job for the item that has room (AE2-U's automatic choice puts the busy
	--- CPU that can merge first; a chosen CPU merges when its job crafts the item)
	if owner == nil then
		for _, g in ipairs(groups_in(s, net)) do
			if not want or g.id == want then
				local job = M.merge_into(s, g, key, plan.bytes)
				if job then return M.merge(s, net, job, amount, plan) end
			end
		end
	end
	local cpu, kind, biggest = pick_cpu(s, net, plan.bytes, owner, want)
	if not cpu then
		plan.biggest = biggest
		return nil, kind, plan
	end

	local pool, taken = {}, {}
	local function undo()
		for _, k in pairs(taken) do
			if is_fluid(k) then store_fluid(net, k, pool[k]) else
				local name, q = N.parse_key(k)
				store_item(net, name, q, pool[k])
			end
		end
	end
	for k, count in pairs(plan.reserve) do
		local removed
		if is_fluid(k) then
			removed = fluids.remove_key(net, k, count + FLUID_MARGIN)   -- a little extra covers fixed point rounding
		else
			local name, q = N.parse_key(k)
			removed = N.extract(net, name, q, count)
		end
		if removed > 0 then pool[k] = removed taken[#taken + 1] = k end
		if removed + FLUID_EPS < count then                     -- storage changed under us: undo
			undo()
			return nil, "stock-changed", plan
		end
	end
	local steps, total = {}, 0
	for _, st in pairs(plan.steps) do
		steps[#steps + 1] = job_step_of(st)
		total = total + st.runs
	end
	local id = s.next_job
	s.next_job = id + 1
	s.jobs[id] = {
		id = id, item = key, amount = amount, status = "queued", steps = steps, pool = pool, leases = {},
		total_runs = total, done_runs = 0, idle = 0, tick = game.tick,
		surface = entity.surface.index, force = entity.force.index,
		pos = { x = entity.position.x, y = entity.position.y }, owner = owner, anchor = entity, bytes = plan.bytes,
		waker = waker,
	}
	s.active[#s.active + 1] = id
	local job = s.jobs[id]
	give_group(cpu, job)
	return id, nil, plan
end

--- Issue #710: a requested product that a recipe gives by chance (Space Exploration's core fragment processing: a product at
--- 30 %; any recipe with a probability or a range). The plan counts the product at its expected yield (product_yield:
--- amount x probability, a range at its mean) and runs the pattern ceil(amount / yield) times; every other product of the
--- runs goes into the network as it always did. Chance may give less than the plan expected. When all runs are done and the
--- job has made less of its item than asked for, it adds the runs the shortfall needs at the expected yield (again) and
--- takes their ingredients from the network's stock, as the start did, and goes on; so a job is done when the requested
--- amount is there (more than asked for goes into the network with the rest). It ends with what it has, as before this
--- issue, when the stock lacks an ingredient of those runs (nothing is crafted for a top-up: the plan is not made again),
--- or after TOP_UPS rounds (a product at a tiny chance must not keep a CPU for ever; the level maintainer or the Crafting
--- Card that asked starts the next job). Only the step that makes the job's item is topped up: an intermediate that came
--- short is taken from the network's stock, or stalls the job, as before (step 5 of job_step).
M.TOP_UPS = 8
function M.chance_top_up(job, net)
	local key = job.item
	if job.closing or not key or (job.topups or 0) >= M.TOP_UPS then return false end
	local short = job.amount - (job.sent or 0) - (job.pool[key] or 0)
	if short <= FLUID_EPS then return false end
	for i = #job.steps, 1, -1 do                           -- (the item's own step is the last one that makes it)
		local step = job.steps[i]
		local yield, exact = def_yield(step.def, key)
		if yield > 0 then
			if exact then return false end
			local runs = math.ceil(short / yield - 1e-9)
			local inputs = def_inputs(step.def)
			local take = {}
			for j = 1, #inputs do
				local k = inputs[j][1]
				local lack = inputs[j][2] * runs - (job.pool[k] or 0)
				if lack > FLUID_EPS then
					if is_fluid(k) then lack = lack + FLUID_MARGIN end
					if base_count(net, k) < lack then return false end
					take[#take + 1] = { k, lack }
				end
			end
			for _, t in ipairs(take) do
				local got
				if is_fluid(t[1]) then
					got = fluids.remove_key(net, t[1], t[2])
				else
					local name, q = N.parse_key(t[1])
					got = N.extract(net, name, q, t[2])
				end
				if got > 0 then pool_add(job, t[1], got) end
			end
			step.runs = step.runs + runs
			job.total_runs = job.total_runs + runs
			job.topups = (job.topups or 0) + 1
			return true
		end
	end
	return false
end

--- Issue #418: the plan of `amount` more joins `job`: its ingredients are taken out of the network into the job's pool, each
--- step adds its runs to the job's step of the same pattern (or comes after the job's steps), the job's amount, runs and
--- bytes grow. Returns the job's id, nil and the plan (as M.start does), and true (merged).
function M.merge(s, net, job, amount, plan)
	local pool, taken = job.pool, {}
	for k, count in pairs(plan.reserve) do
		local removed
		if is_fluid(k) then removed = fluids.remove_key(net, k, count + FLUID_MARGIN)
		else
			local name, q = N.parse_key(k)
			removed = N.extract(net, name, q, count)
		end
		if removed > 0 then taken[k] = removed end
		if removed + FLUID_EPS < count then                     -- storage changed under us: give back what was taken
			for tk, n in pairs(taken) do
				if is_fluid(tk) then store_fluid(net, tk, n) else
					local name, q = N.parse_key(tk)
					store_item(net, name, q, n)
				end
			end
			return nil, "stock-changed", plan
		end
	end
	for k, n in pairs(taken) do pool[k] = (pool[k] or 0) + n end
	local runs = 0
	for _, st in pairs(plan.steps) do
		local found
		for _, step in ipairs(job.steps) do
			if step.pid == st.pid and step.kind == st.def.kind and step.recipe == st.def.recipe and step.quality == st.def.quality then
				found = step
				break
			end
		end
		if found then
			found.runs = found.runs + st.runs
			if st.keys then
				found.keys = found.keys or {}
				for k in pairs(st.keys) do found.keys[k] = true end
			end
		else
			job.steps[#job.steps + 1] = job_step_of(st)
		end
		runs = runs + st.runs
	end
	job.amount = job.amount + amount
	job.total_runs = job.total_runs + runs
	job.bytes = job_bytes(job) + (plan.bytes or 0)
	job.merged = (job.merged or 0) + 1
	s.await = nil
	return job.id, nil, plan, true
end

function M.cancel(id)
	local s = state()
	local job = s.jobs[id]
	if not job then return false end
	if job.status == "queued" and not job.closing then
		--- never ran: nothing is in a machine, give the pool back at the next step
		job.closing = "cancelled"
		job.reason = { "fork-me-craft.reason-cancelled" }
		job.closing_steps = 0
		job.status = "running"
		s.await = nil
		return true
	end
	begin_closing(s, job, "cancelled", { "fork-me-craft.reason-cancelled" })
	return true
end

--- Jobs of the network (newest first) as plain data for the GUI and tests; `item` is the resource key
function M.jobs(net)
	local s = state()
	local out = {}
	local function add(id)
		local job = s.jobs[id]
		if job then
			local jn = job_network(job)
			if jn and jn.id == net.id then
				local status = job.status
				if job.closing then status = job.closing == "done" and "delivering" or "cancelling" end
				out[#out + 1] = {
					id = job.id, item = job.item, amount = job.amount, status = status, wait = job.wait,
					reason = job.reason, done = job.done_runs, total = job.total_runs,
					active = job.status == "queued" or job.status == "running", owner = job.owner,
					bytes = job_bytes(job), group = job.group,
				}
			end
		end
	end
	for _, id in pairs(s.active) do add(id) end
	for _, id in pairs(s.finished) do add(id) end
	table.sort(out, function(a, b) return a.id > b.id end)
	return out
end

--- Issue #544: what the network's active jobs (queued or running, not closing) are crafting, by resource key: { [key] =
--- amount still to come: less what was handed out, issue #602 } (the terminal's second number on a slot)
function M.crafting_amounts(net)
	local s = state()
	local out = {}
	for _, id in pairs(s.active) do
		local job = s.jobs[id]
		if job and not job.closing and (job.status == "queued" or job.status == "running") then
			local jn = job_network(job)
			if jn and jn.id == net.id then out[job.item] = (out[job.item] or 0) + job.amount - (job.sent or 0) end   -- (issue #602)
		end
	end
	return out
end

--- The crafting CPUs of a network and how many of them have a job (the in-game diagnostic, issue #38)
function M.cpu_report(net)
	local s = state()
	local cpus, busy = 0, 0
	for _, g in ipairs(groups_in(s, net)) do
		cpus = cpus + 1
		if g.job then busy = busy + 1 end
	end
	return { cpus = cpus, busy = busy }
end

function M.job(id)
	local s = state()
	local job = s.jobs[id]
	if not job then return nil end
	local steps = {}
	for i, st in ipairs(job.steps) do
		steps[i] = { pid = st.pid, kind = st.kind, recipe = st.recipe, runs = st.runs, issued = st.issued, done = st.done,
			received = st.received, keys = st.keys }
	end
	return { id = job.id, item = job.item, amount = job.amount, status = job.status, closing = job.closing,
		wait = job.wait, done = job.done_runs, total = job.total_runs, pool = job.pool, sent = job.sent or 0,
		leases = #job.leases, owner = job.owner, ops = job_ops(s, job), group = job.group, bytes = job_bytes(job),
		steps = steps, reason = job.reason, problem = job.problem, topups = job.topups or 0, fed = job.fed or 0,
		stepped = job.stepped }                             -- (the tick of its last step: the tests count them, issue #815)
end

--- LocalisedString "12x A, 3x B, 100 C (fluid)" for a { key -> count } table (at most `limit` entries)
function M.item_list(counts, limit)
	local keys = {}
	for key in pairs(counts) do keys[#keys + 1] = key end
	table.sort(keys)
	local out = { "" }
	for i, key in ipairs(keys) do
		if i > (limit or 6) then out[#out + 1] = ", ..." break end
		local proto = proto_of(key)
		local sep = i > 1 and ", " or ""
		if is_fluid(key) then                            -- one nested string per entry: at most limit + 1 parameters
			out[#out + 1] = { "", sep .. fluids.format(counts[key]) .. " ", proto and fluids.key_name(key) or fluid_name(key) }
		else
			out[#out + 1] = { "", sep .. counts[key] .. "x ", proto and proto.localised_name or key }
		end
	end
	return out
end

--- Issue #839: LocalisedString "A, B, C" of the names in a { key -> true } set (the plan's loops), no amounts, at most `limit`
--- entries; one nested string per entry, as item_list (a LocalisedString takes at most 20 parameters)
function M.name_list(set, limit)
	local keys = {}
	for key in pairs(set) do keys[#keys + 1] = key end
	table.sort(keys)
	local out = { "" }
	for i, key in ipairs(keys) do
		if i > (limit or 6) then out[#out + 1] = ", ..." break end
		local proto = proto_of(key)
		local sep = i > 1 and ", " or ""
		if is_fluid(key) then
			out[#out + 1] = { "", sep, proto and fluids.key_name(key) or fluid_name(key) }
		else
			out[#out + 1] = { "", sep, proto and proto.localised_name or key }
		end
	end
	return out
end

--- LocalisedString with the reasons of the ignored table, "" when nothing is ignored
function M.ignored_list(ignored)
	local out = { "" }
	local reasons = {}
	for reason, n in pairs(ignored or {}) do
		if reason ~= "total" and n > 0 then reasons[#reasons + 1] = reason end
	end
	table.sort(reasons)
	for i, reason in ipairs(reasons) do
		if i > 1 then out[#out + 1] = ", " end
		out[#out + 1] = { "fork-me-craft.ignored-" .. reason, ignored[reason] }
	end
	return out
end

--------------------------------------------------------------------------------
--- the pattern provider: slots, window data, settings, blueprints, removal
--------------------------------------------------------------------------------

local function register(s, entity)
	if entity.name == PROVIDER then
		local unit = entity.unit_number
		if not s.providers[unit] then
			s.providers[unit] = new_provider(entity)
			s.plist[#s.plist + 1] = unit
		end
		scan_provider(s.providers[unit])
		s.dirty = true
	elseif block_spec(entity.name) then
		add_block(s, entity)
	end
end

--- the provider's record (registered on demand), nil for anything else
local function provider_record(entity)
	if not (entity and entity.valid and entity.name == PROVIDER) then return nil end
	local s = state()
	if not s.providers[entity.unit_number] then register(s, entity) end
	return s.providers[entity.unit_number]
end

--- the item stack definition of the pattern in a slot (a broken one keeps its raw tags)
local function slot_stack(raw)
	local def = P.normalize(raw)
	if def then return P.stack_def(def) end
	return { name = P.ENCODED, count = 1, tags = { [P.TAG] = raw } }
end

local function changed(p)
	scan_provider(p)
	state().dirty = true
end

--- Issue #156: the card slots of a provider (scripts/fork-me-cardslots.lua): only the Pattern Capacity Card fits, 3 of them,
--- each gives 9 more pattern slots. Taking a card out is refused (`can_remove`) while a pattern sits in a slot the card
--- gives. A provider that loses a card another way (a settings paste that wants fewer, a script) puts the patterns above
--- its new size on the ground next to it and tells the force: a pattern is never lost.
local function resize_provider(p)
	local rules = N.card_rules().provider
	local size = rules.patterns + rules.per_capacity * (cards.counts(p).pattern_capacity or 0)
	p.nslots = size ~= SLOTS and size or nil
	local n = 0
	for slot = size + 1, MAX_SLOTS do
		local raw = p.slots[slot]
		if raw then
			if p.entity.valid then spill(p.entity, slot_stack(raw)) end
			p.slots[slot] = nil
			n = n + 1
		end
	end
	if n > 0 and p.entity.valid then
		p.entity.force.print({ "fork-me-pattern.provider-shrunk", n, N.place.gps(p.position, p.entity.surface) })
	end
	changed(p)
end

cards = CS.new{
	rules = function() return N.card_rules().provider end,
	title = function(rec) return rec.entity and rec.entity.valid and rec.entity.localised_name or { "entity-name." .. PROVIDER } end,
	rec_of = function(entity) return provider_record(entity) end,
	on_cards = function(rec) resize_provider(rec) end,
	can_remove = function(rec, stack)
		if N.card_kind(stack.name) ~= "pattern_capacity" then return nil end
		local rules = N.card_rules().provider
		local size = rules.patterns + rules.per_capacity * ((cards.counts(rec).pattern_capacity or 1) - 1)
		for slot = size + 1, MAX_SLOTS do
			if rec.slots[slot] then return "patterns-above" end
		end
		return nil
	end,
}

--- the window's functions for the card slots (issue #156): the inventory the window shows, a click on a card slot, shift + click
--- of a card in the player's inventory
function M.provider_inventory(entity)
	local p = provider_record(entity)
	return p and cards.inv_of(p) or nil
end
function M.provider_card_click(entity, slot, cursor, inventory, shift) return cards.card_click(entity, slot, cursor, inventory, shift) end
function M.provider_shift_in(entity, stack) return cards.shift_in(entity, stack) end
function M.provider_sync(entity, back)
	local p = provider_record(entity)
	return p ~= nil and cards.sync(p, back)
end

--- Put the encoded pattern in `stack` into `slot` of a provider (the first free one when nil). The stack is
--- emptied. Returns the slot, or nil and a reason ("no-provider", "not-a-pattern", "provider-full",
--- "pattern-slot-taken").
function M.insert_pattern(provider, stack, slot)
	local p = provider_record(provider)
	if not p then return nil, "no-provider" end
	if not P.is_encoded(stack) then return nil, "not-a-pattern" end
	if slot == nil then
		for i = 1, slots_of(p) do
			if not p.slots[i] then slot = i break end
		end
		if not slot then return nil, "provider-full" end
	end
	if slot < 1 or slot > slots_of(p) then return nil, "pattern-slot-taken" end
	if p.slots[slot] then return nil, "pattern-slot-taken" end
	p.slots[slot] = P.read(stack) or {}
	if p.pending then p.pending[slot] = nil end
	stack.clear()
	changed(p)
	return slot
end

--- Take the pattern out of `slot` into `target` (an empty LuaItemStack, or anything with insert: LuaInventory,
--- LuaPlayer). Returns true when it was moved.
function M.take_pattern(provider, slot, target)
	local p = provider_record(provider)
	local raw = p and p.slots[slot]
	if not raw then return false end
	local def = slot_stack(raw)
	if target.object_name == "LuaItemStack" then
		if target.valid_for_read or not target.set_stack(def) then return false end
	elseif target.insert(def) < 1 then
		return false
	end
	p.slots[slot] = nil
	changed(p)
	return true
end

--- A click on a pattern slot of the provider window: with an encoded pattern in the cursor it goes into the slot
--- (a pattern there is swapped into the cursor); with an empty cursor the pattern goes into the cursor (shift:
--- into the inventory); an empty slot waiting for a blueprint pattern forgets it. Returns a reason on failure.
function M.provider_click(cursor, inventory, provider, slot, shift)
	local p = provider_record(provider)
	if not p then return "no-provider" end
	if cursor and cursor.valid_for_read then
		if not P.is_encoded(cursor) then return "not-a-pattern" end
		if p.slots[slot] then                         -- swap: the pattern in the slot goes into the cursor
			local held = game.create_inventory(1)
			held[1].transfer_stack(cursor)
			M.take_pattern(provider, slot, cursor)
			M.insert_pattern(provider, held[1], slot)
			if held[1].valid_for_read then cursor.transfer_stack(held[1]) end
			held.destroy()
			return nil
		end
		local _, why = M.insert_pattern(provider, cursor, slot)
		return why
	end
	if not p.slots[slot] then
		if p.pending and p.pending[slot] then
			p.pending[slot] = nil
			if next(p.pending) == nil then p.pending = nil end
			M.pending_status(p)                                 -- (issue #558)
		end
		return nil
	end
	if shift then
		if not inventory then return "no-inventory" end          -- (remote view without a character: the pattern stays)
		if not M.take_pattern(provider, slot, inventory) then return "inventory-full" end
		return nil, "out"
	elseif cursor then
		if not M.take_pattern(provider, slot, cursor) then return "inventory-full" end
	end
	return nil
end

--- the open key on a provider with an encoded pattern in the cursor: into the first free slot (true when it did
--- something; else the provider window opens)
function M.quick_insert(player, entity)
	if not (entity and entity.valid and entity.name == PROVIDER) then return false end
	local cursor = player.cursor_stack
	if not P.is_encoded(cursor) then return false end
	if not player.can_reach_entity(entity) then return true end
	local _, why = M.insert_pattern(entity, cursor)
	if why then player.create_local_flying_text{ text = { "fork-me-net.error-" .. why }, create_at_cursor = true } end
	return true
end

function M.get_priority(entity)
	local p = provider_record(entity)
	return p and p.priority or 0
end

function M.set_priority(entity, priority)
	local p = provider_record(entity)
	if not p then return false end
	p.priority = math.max(-1000, math.min(1000, math.floor(tonumber(priority) or 0)))
	changed(p)
	return true
end

--- Issue #335: the blocking mode of a provider for the chests next to it: "blocking", "smart" (smart blocking) or nil (off);
--- kept by blueprints, settings paste and clones like the priority
function M.get_blocking(entity)
	local p = provider_record(entity)
	return p and p.blocking or nil
end

function M.set_blocking(entity, mode)
	local p = provider_record(entity)
	if not p then return false end
	p.blocking = EXT.BLOCKING[mode] and mode or nil
	if p.blocking ~= "smart" then p.last_pid = nil end
	changed(p)                                      -- (the chests' target entries name the provider from this scan on)
	return true
end

--- Issue #346: the lock of a provider ("result": until the result is back, nil: off; issue #429: "low", "high", "pulse" by its
--- circuit condition), kept by blueprints, settings paste and clones; a change of it releases a lock in effect (as AE2's
--- setting does), and so does `M.unlock` (the window's button)
function M.get_lock(entity)
	local p = provider_record(entity)
	return p and p.lock or nil
end

function M.set_lock(entity, mode)
	local p = provider_record(entity)
	if not p then return false end
	local new = EXT.LOCKS[mode] and mode or nil                 -- (issue #429: "low", "high", "pulse" too)
	if new ~= p.lock then EXT.unlock(state(), p) end
	p.lock = new
	--- issue #429: a circuit lock needs the connector (its level, its rises); the connector's pulse mode watches the rises
	if EXT.CIRCUIT_LOCKS[new] then EXT.conn.ensure(entity) end
	EXT.conn.set_mode(entity.unit_number, new == "pulse", false)
	return true
end

function M.unlock(entity)
	local p = provider_record(entity)
	if not p then return false end
	EXT.unlock(state(), p)
	return true
end

--- Issue #336: a provider's name, given in the ME Interface Terminal (nil: none). It is kept by blueprints and clones, not by a
--- settings paste (two providers with one name would be no help). At most MAX_LABEL characters; an empty one clears it.
EXT.MAX_LABEL = 60
function EXT.clean_label(text)
	if type(text) ~= "string" then return nil end
	text = (text:gsub("^%s+", ""):gsub("%s+$", ""))
	if text == "" then return nil end
	return text:sub(1, EXT.MAX_LABEL)
end

function M.get_label(entity)
	local p = provider_record(entity)
	return p and p.label or nil
end

function M.set_label(entity, text)
	local p = provider_record(entity)
	if not p then return false end
	p.label = EXT.clean_label(text)
	return true
end

--- Issue #336, the ME Interface Terminal's list: the records of the providers that are members of network `net` (by the graph,
--- not by their last scan), in the order they were built. Read only; no engine call but `valid`.
function M.provider_records(net)
	local s = state()
	local out = {}
	for _, unit in ipairs(s.plist) do
		local p = s.providers[unit]
		if p and N.network_of_unit(unit) == net and p.entity.valid then out[#out + 1] = p end
	end
	return out
end

--- the number of pattern slots of a provider record (9 to 36), and how many hold a pattern
function M.record_size(p)
	local n = 0
	local size = slots_of(p)
	for slot = 1, size do if p.slots[slot] then n = n + 1 end end
	return size, n
end

--- slot `slot` of a provider record as the windows show it, from the last scan: { kind, recipe, inputs, outputs, id, ok, reason,
--- machines }, { pending = true, kind, recipe, inputs, outputs } (a blueprint's pattern waiting for a blank), or nil (empty)
function M.record_slot(p, slot)
	local raw = p.slots[slot]
	if raw then
		local def, _, id = normalized(raw)
		local st = p.status[slot]
		return { kind = raw.kind, recipe = raw.recipe, inputs = def and def.inputs or raw.inputs,
			outputs = def and def.outputs or raw.outputs, id = id, ok = st and st.ok or false,
			reason = st and st.reason or nil, machines = st and st.machines or 0 }
	end
	local def = p.pending and p.pending[slot]
	if def then return { pending = true, kind = def.kind, recipe = def.recipe, inputs = def.inputs, outputs = def.outputs } end
	return nil
end

--- calls fn(key) for the key of every output of every pattern of a provider record (and of the patterns waiting for a blank),
--- without a table: the search of the ME Interface Terminal. Stops at the first call that returns true and returns true then.
function M.any_output(p, fn)
	for slot = 1, slots_of(p) do
		local raw = p.slots[slot]
		local def = raw and normalized(raw) or (p.pending and p.pending[slot])
		local outputs = def and def.outputs or (type(raw) == "table" and raw.outputs)
		if type(outputs) == "table" then
			for _, o in ipairs(outputs) do
				if type(o) == "table" and type(o.key) == "string" and fn(o.key) then return true end
			end
		end
	end
	return false
end

--- The pattern provider window's data: the slots (pattern, kind, recipe, inputs, outputs, status), the patterns
--- waiting for a blank (blueprint), the machines and chests next to it, the priority.
function M.provider_info(entity)
	local p = provider_record(entity)
	if not p then return nil end
	scan_provider(p)
	local slots = {}
	for slot = 1, slots_of(p) do
		local raw = p.slots[slot]
		local st = p.status[slot]
		if raw then
			local def = P.normalize(raw)
			slots[slot] = { kind = raw.kind, recipe = raw.recipe, inputs = def and def.inputs or raw.inputs,
				outputs = def and def.outputs or raw.outputs, id = def and P.id_of(def) or nil,
				ok = st and st.ok or false, reason = st and st.reason or nil, machines = st and st.machines or 0 }
		elseif p.pending and p.pending[slot] then
			local def = p.pending[slot]
			slots[slot] = { pending = true, kind = def.kind, recipe = def.recipe, inputs = def.inputs, outputs = def.outputs }
		end
	end
	local machines = {}
	local s = state()
	for _, m in ipairs(neighbors_of(entity)) do
		local r = is_machine(m) and m.get_recipe() or nil
		machines[#machines + 1] = { name = m.name, unit = m.unit_number, type = m.type, recipe = r and r.name or nil,
			busy = s.busy[m.unit_number] }
	end
	local filled = 0
	for slot = 1, slots_of(p) do if p.slots[slot] then filled = filled + 1 end end
	local out = { slots = slots, slot_count = slots_of(p), filled = filled, machines = machines, priority = p.priority or 0,
		pending = p.pending and table_size(p.pending) or 0,                         -- (issue #558)
		blocking = p.blocking,                                                      -- (issue #335)
		lock = p.lock, locked = p.locked and shallow_map(p.locked) or nil,          -- (issue #346)
		--- issue #429: locked by its circuit condition now (looked at, not taken)
		clocked = p.lock and EXT.CIRCUIT_LOCKS[p.lock] and EXT.circuit_locked(p, true) or nil,
		network = p.net ~= nil, card_slots = N.card_rules().provider.slots }
	out.want = p.want and cards.missing_cards(p, p.want) or nil
	return out
end

--- settings paste (shift right click, shift left click): the priority, the blocking mode, the lock, the cards and (issue #585)
--- the patterns. The source's patterns go into the destination's empty slots through the blueprint's path (M.apply_settings:
--- waiting in their slots, filled by fill_pending from the pasting player's inventory first: an encoded copy of the inventory,
--- of the network, a blank of the inventory, of the network); what finds none waits. A slot that holds a pattern keeps it.
--- `inv`: an inventory standing for the player's (the runtime test).
function M.on_entity_settings_pasted(event, inv)
	local src, dst = event.source, event.destination
	if not (src and src.valid and dst and dst.valid and src.name == PROVIDER and dst.name == PROVIDER) then return end
	M.set_blocking(dst, M.get_blocking(src))         -- (issue #335)
	M.set_lock(dst, M.get_lock(src))                 -- (issue #346)
	local player = event.player_index and game.get_player(event.player_index) or nil
	local from = provider_record(src)                -- issue #156: the Pattern Capacity Cards it has are wanted (from the player, then the network)
	inv = inv or player and player.get_main_inventory() or nil
	if from then
		cards.want_cards(dst, from.want and { table.unpack(from.want) } or cards.card_list(from) or {}, player, inv)
	end
	local settings = M.provider_settings(src)
	M.apply_settings(dst, { priority = settings.priority, patterns = settings.patterns }, nil, inv)
	local p = provider_record(dst)
	if p and (p.pending or p.want) and player then M.tell_waiting(p, player, true) end
end

--- Issue #585: "Return all patterns" of the provider window: every pattern of the provider goes into its network as an encoded
--- pattern, and the slots waiting for one forget it, so a provider is emptied in one click (AE2-Unofficial's interface terminal
--- moves an interface's patterns into the player's inventory instead: space + click, ContainerInterfaceTerminal MOVE_REGION).
--- A pattern the network has no room for stays in its slot. Returns the number moved and the number left, or nil and a reason.
function M.return_patterns(entity)
	local p = provider_record(entity)
	if not p then return nil, "no-provider" end
	local net = N.network_of(entity)
	local ok, why = N.usable(net)
	if not ok then return nil, why end
	p.pending = nil
	local moved, left = 0, 0
	local tmp = game.create_inventory(1)
	for slot = 1, MAX_SLOTS do
		local raw = p.slots[slot]
		if raw then
			tmp[1].set_stack(slot_stack(raw))
			if N.insert_stack(net, tmp[1]) then
				p.slots[slot] = nil
				moved = moved + 1
			else
				tmp[1].clear()                           -- (it stays in the slot)
				left = left + 1
			end
		end
	end
	tmp.destroy()
	changed(p)
	return moved, left
end

--- Issue #585: the encoded patterns stored in network `net` that no pattern provider of it holds or waits for (a broken one,
--- "Broken pattern: clear it", always): { { key, count } } sorted by key, and their total
function M.unused_network_patterns(net)
	local held = {}
	for _, p in ipairs(M.provider_records(net)) do
		for _, raw in pairs(p.slots) do
			local def = P.normalize(raw)
			if def then held[P.id_of(def)] = true end
		end
		for _, def in pairs(p.pending or {}) do held[P.id_of(def)] = true end
	end
	local out, total, prefix = {}, 0, M.ENCODED_PREFIX
	for key, count in pairs(net.items) do
		local def
		if count > 0 and key:sub(1, #prefix) == prefix then
			local data = helpers.json_to_table(key:sub(#prefix + 1))
			local raw = type(data) == "table" and type(data.tags) == "table" and data.tags[P.TAG]
			def = type(raw) == "table" and P.normalize(raw) or nil
		end
		if count > 0 and (key == P.ENCODED or key:sub(1, #prefix) == prefix) and not (def and held[P.id_of(def)]) then
			out[#out + 1] = { key = key, count = count }
			total = total + count
		end
	end
	table.sort(out, function(a, b) return a.key < b.key end)
	return out, total
end

--- Issue #585: "Clear unused network patterns" of the ME Pattern Terminal: each unused encoded pattern of `net` becomes a blank
--- pattern in it, through the storage engine (taken out, a blank put in: nothing is made or lost). When the network has no room
--- for a blank, that pattern goes back and the rest stay as they are; one that cannot go back either (a storage bus that only
--- reads) goes to `back` (G.give_back: the player, else the ground at `entity`). Returns the number cleared and the number
--- left (0 unless the network was full).
function M.clear_network_patterns(net, back, entity)
	if not (net and N.usable(net)) then return 0, 0 end
	local list = M.unused_network_patterns(net)
	local cleared, full = 0, false
	local tmp = game.create_inventory(1)
	for _, u in ipairs(list) do
		for _ = 1, u.count do
			if N.extract_to(net, tmp[1], u.key, 1) ~= 1 then break end      -- (gone since: a storage bus's chest)
			if store_item(net, P.BLANK, "normal", 1) == 1 then          -- (never offered to a job that waits for blanks)
				tmp[1].clear()
				cleared = cleared + 1
			else
				N.insert_stack(net, tmp[1])
				if tmp[1].valid_for_read then G.give_back(back, tmp[1], entity) end
				full = true
				break
			end
		end
		if full then break end
	end
	tmp.destroy()
	if not full then return cleared, 0 end
	local _, left = M.unused_network_patterns(net)
	return cleared, left
end

--- The blueprint settings of a provider: { priority, patterns = { ["slot"] = pattern } } (its patterns and those
--- still waiting for a blank). A provider built from it encodes them from blank patterns of its network.
function M.provider_settings(entity)
	local p = provider_record(entity)
	if not p then return nil end
	local patterns = {}
	for slot = 1, MAX_SLOTS do
		local def = p.slots[slot] and P.normalize(p.slots[slot]) or (p.pending and p.pending[slot])
		if def then patterns[tostring(slot)] = def end
	end
	return { priority = p.priority or 0, patterns = patterns,
		cards = p.want and { table.unpack(p.want) } or cards.card_list(p),        -- (issue #156)
		label = p.label,                                                           -- (issue #336)
		blocking = p.blocking,                                                     -- (issue #335)
		lock = p.lock }                                                            -- (issue #346)
end

--- Apply blueprint settings to a provider: the priority, and the patterns as "pending" (filled by fill_pending: an encoded
--- pattern or a blank of `inv`, the inventory of the player who built or pasted it, or of the network). Old blueprint tags
--- (`fork_ae2_recipe`, 0.4.1 and older: the furnace recipe choice) give a processing pattern of that recipe.
function M.apply_settings(entity, settings, old_recipe, inv)
	local p = provider_record(entity)
	if not p then return false end
	if type(settings) == "table" then
		p.priority = math.max(-1000, math.min(1000, math.floor(tonumber(settings.priority) or 0)))
		if settings.label ~= nil then p.label = EXT.clean_label(settings.label) end   -- (issue #336)
		if settings.blocking ~= nil then                                             -- (issue #335)
			p.blocking = EXT.BLOCKING[settings.blocking] and settings.blocking or nil
		end
		if settings.lock ~= nil then M.set_lock(entity, settings.lock) end   -- (issues #346, #429)
		for key, raw in pairs(type(settings.patterns) == "table" and settings.patterns or {}) do
			local slot = tonumber(key)
			local def = P.normalize(raw)
			if def and slot and slot >= 1 and slot <= MAX_SLOTS and not p.slots[slot] then
				p.pending = p.pending or {}
				p.pending[slot] = def
			end
		end
	end
	if type(old_recipe) == "string" and prototypes.recipe[old_recipe] then
		local inputs, outputs = P.recipe_rows(old_recipe)
		local def = P.processing(inputs, outputs, old_recipe)
		if def then
			for slot = 1, slots_of(p) do
				if not p.slots[slot] and not (p.pending and p.pending[slot]) then
					p.pending = p.pending or {}
					p.pending[slot] = def
					break
				end
			end
		end
	end
	if p.pending and inv then fill_pending(p, N.active_of(entity), inv) end   -- (issue #558: the inventory first)
	changed(p)
	return true
end

--- A blueprint with providers carries their settings as entity tag; the fluid interfaces (fluids module)
--- and the blueprint hooks (level maintainers, circuit interfaces, drives, buses) tag theirs. `bp` is the blueprint
--- (item stack or record), `mapping` blueprint entity index -> source entity.
function M.tag_blueprint(bp, mapping)
	if not (bp and bp.valid and mapping) then return end
	for index, entity in pairs(mapping) do
		if entity.valid and entity.name == PROVIDER then
			local settings = M.provider_settings(entity)
			if settings and (settings.priority ~= 0 or next(settings.patterns) or settings.cards or settings.label or settings.blocking or settings.lock) then
				bp.set_blueprint_entity_tag(index, BP_TAG, settings)
			end
		end
	end
	for _, hook in pairs(M.blueprint_hooks) do hook(bp, mapping) end
end

local function blueprint_usable(bp)
	if not (bp and bp.valid) then return false end
	if bp.object_name == "LuaRecord" then return true end
	return bp.valid_for_read and bp.is_blueprint
end

function M.on_player_setup_blueprint(event)
	local player = game.get_player(event.player_index)
	local bp = event.record or event.stack
	if not blueprint_usable(bp) and player then bp = player.blueprint_to_setup end
	if not blueprint_usable(bp) and player then bp = player.cursor_stack end
	if not blueprint_usable(bp) then return end
	--- the mapping can be stale when another mod changed the blueprint: never break blueprinting
	pcall(function() M.tag_blueprint(bp, event.mapping.get()) end)
end

--- `tags`: the blueprint tags of a built ghost; `source`: the original of a cloned entity (its priority is copied,
--- its patterns are items and stay with it); `player`: who built it by hand or pasted over it (issue #558: its patterns are
--- filled from that player's inventory first, `inv` instead for a test; robots build for the ghost's last user, who is told)
function M.on_built(entity, tags, source, player, inv)
	if not (entity and entity.valid and (entity.name == PROVIDER or block_spec(entity.name))) then return end
	register(state(), entity)
	if entity.name ~= PROVIDER then return end
	if type(tags) == "table" and (tags[BP_TAG] or tags[OLD_TAG]) then
		if player and not player.valid then player = nil end
		inv = inv or player and player.get_main_inventory() or nil
		--- issue #156: the cards never from nothing; issue #590: first, from the builder's inventory, then the network (the
		--- order of the patterns, #558), so the patterns of the slots a card gives are filled by the same build
		local list = type(tags[BP_TAG]) == "table" and tags[BP_TAG].cards
		if type(list) == "table" and #list > 0 then cards.want_cards(entity, list, player, inv) end
		M.apply_settings(entity, tags[BP_TAG], tags[OLD_TAG], inv)
		local p = provider_record(entity)
		if p and (p.pending or p.want) then M.tell_waiting(p, player or entity.last_user, player ~= nil) end
	elseif source and source.valid and source.name == PROVIDER then
		M.set_priority(entity, M.get_priority(source))
		local from = provider_record(source)
		if from and from.label then M.set_label(entity, from.label) end            -- (issue #336)
		M.set_blocking(entity, M.get_blocking(source))                              -- (issue #335)
		M.set_lock(entity, M.get_lock(source))                                      -- (issue #346)
		local list = from and (from.want and { table.unpack(from.want) } or cards.card_list(from))
		if list then cards.want_cards(entity, list, nil) end
	end
end

--- A provider is mined (its patterns go into `buffer`), destroyed or removed by a script (`buffer` nil: they are
--- dropped on the ground). Patterns waiting for a blank are forgotten (they were never items).
function M.on_removed(entity, buffer)
	if entity and entity.valid and block_spec(entity.name) then          -- a crafting block leaves its CPU (issue #6)
		local s = storage.fork_ae2
		if s then remove_block(s, entity.unit_number) end
		return
	end
	if not (entity and entity.valid and entity.name == PROVIDER) then return end
	local s = storage.fork_ae2
	local p = s and s.providers[entity.unit_number]
	if not p then return end
	for slot = 1, MAX_SLOTS do
		local raw = p.slots[slot]
		if raw then
			local def = slot_stack(raw)
			local got = buffer and buffer.valid and buffer.insert(def) or 0
			if got < 1 then spill(entity, def) end
			p.slots[slot] = nil
		end
	end
	if buffer and buffer.valid then cards.give_cards(p, buffer) else cards.spill_cards(p) end   -- issue #156
	cards.detach(p)
	EXT.unlock(s, p)                                 -- (issue #346)
	s.providers[entity.unit_number] = nil
	remove_value(s.plist, entity.unit_number)
	s.dirty = true
end

--- A pattern machine mined while a job uses it: the fluid in its boxes would vanish with the
--- entity (items are collected by the game), so it goes back into the job's pool first. The job
--- then fails at its next step ("a pattern machine was removed") and returns the pool.
function M.on_mined(entity)
	local s = storage.fork_ae2
	if not (s and entity and entity.valid and entity.unit_number) then return end
	local id = s.busy[entity.unit_number]
	local job = id and s.jobs[id]
	if not job then return end
	for _, lease in pairs(job.leases) do
		if lease.unit == entity.unit_number then
			local step = job.steps[lease.step]
			collect_output(job, job_network(job), entity, lease.fluid)
			if step then take_back_input(job, entity, step_ingredients(step), lease.fluid) end
			return
		end
	end
end
fluids.mined_hooks[#fluids.mined_hooks + 1] = M.on_mined

--- The crafting monitors (issue #6): each monitor of a CPU that runs a job shows the job's item or fluid and the amount it
--- still has to make (two render objects, kept in s.monitors[unit]; issue #140: the amount counts down as the job's steps
--- finish runs, before it showed the amount asked for); redrawn when its CPU's blocks, status or job change, the text set
--- when the job's finished runs change.
local function amount_text(n)
	if n >= 1e6 then return string.format("%.1fM", n / 1e6) end
	if n >= 1e4 then return string.format("%.0fk", n / 1e3) end
	return tostring(math.floor(n))
end

local function clear_monitor(s, unit)
	local r = s.monitors and s.monitors[unit]
	if not r then return end
	for _, obj in pairs(r) do
		if type(obj) ~= "number" and obj.valid then obj.destroy() end
	end
	s.monitors[unit] = nil
end

--- Issue #140: what a job still has to make of its item or fluid, for the crafting monitors: the amount asked for less what its
--- steps have made so far (every finished run of a step makes what its pattern's outputs say of the item), never below 0
local function remaining_of(job)
	local made = 0
	for _, step in ipairs(job.steps) do
		if step.done > 0 then made = made + step.done * P.output_of(step.def, job.item) end
	end
	local left = job.amount - made
	if not is_fluid(job.item) then left = math.ceil(left - 1e-9) end
	return left > 0 and left or 0
end

--- the monitors of the job's CPU count down as the job makes its item (called whenever the job's finished runs change)
function monitor_progress(job)
	local s = storage.fork_ae2
	local g = job.group and s and s.groups and s.groups[job.group]
	if not (g and next(g.monitors)) then return end
	local left
	for unit in pairs(g.monitors) do
		local shown = s.monitors and s.monitors[unit]
		if shown and shown.job == job.id and shown.text.valid then
			left = left or remaining_of(job)
			if shown.left ~= left then
				shown.left = left
				shown.text.text = amount_text(left)
			end
		end
	end
end

--- issue #220: in the 3D style a crafting block's face gives up 10 of its 64 px to the depth strip on an east or south side that
--- no other block of the CPU touches (tools/gen_ae2_sprites.py hd_block_connected): the centre of the face, in tiles
local function face_centre(e)
	local mask = (e.graphics_variation - 1) % 16
	local d = 5 / 64
	return { bit32.band(mask, 2) == 0 and -d or 0, bit32.band(mask, 4) == 0 and -d or 0 }
end

local function draw_monitors(g)
	local s = storage.fork_ae2
	if not (s and s.cblocks) then return end
	s.monitors = s.monitors or {}
	local live = s.groups[g.id] == g and g.n > 0
	local job = live and g.status == "ok" and g.job and s.jobs[g.job]
	local sprite = job and (is_fluid(job.item) and ("fluid/" .. fluid_name(job.item)) or ("item/" .. (N.parse_key(job.item))))
	if sprite and not helpers.is_valid_sprite_path(sprite) then sprite = nil end
	for unit in pairs(g.monitors) do
		local b = s.cblocks[unit]
		local e = b and b.entity
		local shown = s.monitors[unit]
		if not (live and job and sprite and e and e.valid) then
			clear_monitor(s, unit)
		elseif not (shown and shown.job == job.id) then
			clear_monitor(s, unit)
			local c = face_centre(e)
			s.monitors[unit] = {
				icon = rendering.draw_sprite{ sprite = sprite, target = { entity = e, offset = { c[1], c[2] - 0.1 } }, surface = e.surface,
					x_scale = 0.55, y_scale = 0.55, render_layer = "higher-object-under" },
				text = rendering.draw_text{ text = amount_text(remaining_of(job)), target = { entity = e, offset = { c[1], c[2] + 0.12 } },
					surface = e.surface, color = { 0.6, 0.95, 1 }, scale = 0.6, alignment = "center", render_layer = "higher-object-under" },
				job = job.id, left = remaining_of(job),
			}
		end
	end
end
M.group_hooks[#M.group_hooks + 1] = draw_monitors

--- a crafting block that vanished without an event (found by the network's sweep)
N.vanish_hooks[#N.vanish_hooks + 1] = function(unit)
	local s = storage.fork_ae2
	if s then remove_block(s, unit) end
end

--- The window data of a crafting block (issue #6): its group's size, status, bytes, co-processors, speed, monitors,
--- network and job. nil for anything else.
function M.group_info(entity)
	if not (entity and entity.valid and block_spec(entity.name)) then return nil end
	local s = cstate(state())
	if not s.cblocks[entity.unit_number] then add_block(s, entity) end
	local g = s.groups[s.cblocks[entity.unit_number].group]
	local monitors = 0
	for _ in pairs(g.monitors) do monitors = monitors + 1 end
	--- issue #151: the blocks by type, { name, count }, in the order of their names (read when a window refreshes, once a second)
	local by, parts = {}, {}
	for unit in pairs(g.blocks) do
		local b = s.cblocks[unit]
		if b and b.entity.valid then by[b.entity.name] = (by[b.entity.name] or 0) + 1 end
	end
	for name, n in pairs(by) do parts[#parts + 1] = { name = name, count = n } end
	table.sort(parts, function(a, b) return a.name < b.name end)
	local job = g.job and M.job(g.job)
	return { id = g.id, status = g.status, blocks = g.n, width = g.x2 - g.x1 + 1, height = g.y2 - g.y1 + 1,
		bytes = g.bytes, used = job and job.bytes or 0, coprocessors = g.coprocessors, speed = group_speed(g),
		monitors = monitors, parts = parts, network = group_network_any(g) ~= nil, working = group_network(g) ~= nil, job = job,
		mode = g.mode }
end

--- Issue #350: set the mode of the Crafting CPU of a crafting block: "all" (or nil), "player" or "automation"
function M.set_cpu_mode(entity, mode)
	if not (entity and entity.valid and block_spec(entity.name)) then return false end
	local s = cstate(state())
	if not s.cblocks[entity.unit_number] then add_block(s, entity) end
	local g = s.groups[s.cblocks[entity.unit_number].group]
	if not g then return false end
	g.mode = (mode == "player" or mode == "automation") and mode or nil
	s.await = nil                                         -- (a queued job may take the CPU now)
	return true
end

--- Issue #503: the jobs' keys of items that no longer exist, before on_configuration_changed (control.lua): a replaced item's
--- under its replacement (the pool's counts added up), a removed one's dropped from the pool, from what the steps received and
--- from what the machines were given (the engine dropped those items). A processing step whose pattern names a replaced item
--- names its replacement (its id too, so it finds the providers again, whose patterns N.alias reads the same way); one that
--- names a removed item keeps it, so it no longer normalizes and the job fails in on_configuration_changed, which takes back
--- what the machines hold (the removed item no more: take_back_input) and returns the pool.
function M.clean_removed_items()
	local s = state()
	local quiet = function() end
	local function counts(map, note)
		if type(map) ~= "table" then return map end
		return (N.live_contents(map, nil, note or quiet)) or map
	end
	local function rows(list)
		if type(list) ~= "table" then return list end
		local out, changed = {}, false
		for i, r in ipairs(list) do
			local k = type(r) == "table" and N.live_key(r.key)
			if k and k ~= r.key then
				out[i], changed = { key = k, amount = r.amount }, true
			else
				out[i] = r                                    -- (a removed item stays: the pattern no longer normalizes)
			end
		end
		return changed and out or list
	end
	for _, job in pairs(s.jobs or {}) do
		job.item = N.live_key(job.item) or job.item
		job.pool = counts(job.pool, N.note_removed_item)
		for _, step in pairs(job.steps or {}) do
			step.received = counts(step.received)
			if type(step.keys) == "table" then step.keys = N.live_set(step.keys) or {} end
			local def = step.def
			if type(def) == "table" and def.kind == "processing" then
				local inputs, outputs = rows(def.inputs), rows(def.outputs)
				if inputs ~= def.inputs or outputs ~= def.outputs then
					local mapped = { inputs = inputs, outputs = outputs }
					for k, v in pairs(def) do if mapped[k] == nil then mapped[k] = v end end
					local norm = P.normalize(mapped)                  -- (two rows that became one key are merged)
					local old = step.pid
					step.def = norm or mapped
					if norm then
						step.pid = P.id_of(norm)
						for _, lease in pairs(job.leases or {}) do
							if lease.pid == old then lease.pid = step.pid end
						end
					end
				end
			end
		end
		for _, lease in pairs(job.leases or {}) do lease.given = counts(lease.given) end
	end
	for unit, locked in pairs(s.locked or {}) do s.locked[unit] = counts(locked) end
end

--- Rebuild the registries from the world, drop stale references, and repair the job books.
--- Jobs and their pools are kept; provider slots, blueprint patterns and priorities are kept by unit number.
--- Issue #628 (scripts/fork-me-wired.lua, before on_configuration_changed): block `old` (a unit) was replaced by entity `new` at
--- its place. A provider's record moves to the new unit (the rebuild below keeps it by unit number); the jobs a bus's Crafting
--- Card started (`owner`, `anchor`) and what their starts lacked (`wmissing`, keyed "c<unit>:<key>") follow the bus.
function M.rekey(old, new)
	local s = storage.fork_ae2
	if not s then return end
	local u = new.unit_number
	local p = s.providers and s.providers[old]
	if p then
		s.providers[old], s.providers[u] = nil, p
		p.entity, p.unit = new, u
		for i, unit in ipairs(s.plist or {}) do if unit == old then s.plist[i] = u end end
		if s.locked and s.locked[old] then s.locked[old], s.locked[u] = nil, s.locked[old] end
		s.dirty = true
	end
	for _, job in pairs(s.jobs or {}) do
		if job.owner == old and job.waker == "io" then
			job.owner = u
			if not (job.anchor and job.anchor.valid) or job.anchor.unit_number == old then job.anchor = new end
		end
	end
	local prefix = "c" .. old .. ":"
	for owner, w in pairs(shallow_map(s.wmissing or {})) do
		if owner:sub(1, #prefix) == prefix then
			s.wmissing[owner] = nil
			s.wmissing["c" .. u .. ":" .. owner:sub(#prefix + 1)] = w
			if w.unit == old then w.unit = u end
		end
	end
end

function M.on_configuration_changed()
	local s = state()
	s.pattern_version = PATTERN_VERSION
	local kept = {}
	for unit, p in pairs(s.providers) do kept[unit] = p end
	s.providers, s.plist, s.pcursor, s.patterns, s.dirty, s.await = {}, {}, 1, {}, true, nil
	s.cpus = nil                                          -- issue #145: the legacy CPUs are gone
	local modes = {}                                      -- issue #350: the CPUs' modes, by block, for the new groups
	for _, g in pairs(s.groups or {}) do
		if g.mode then for u in pairs(g.blocks) do modes[u] = g.mode end end
	end
	s.cblocks, s.cgrid, s.groups = {}, {}, {}             -- issue #6: the groups are built again from the blocks
	s.next_group = s.next_group or 1
	local names = cpu_names()
	names[#names + 1] = PROVIDER
	local all = {}
	for _, surface in pairs(game.surfaces) do
		for _, e in pairs(surface.find_entities_filtered{ name = names }) do all[#all + 1] = e end
	end
	table.sort(all, function(a, b) return a.unit_number < b.unit_number end)
	for _, e in ipairs(all) do
		if e.name == PROVIDER and kept[e.unit_number] then
			local k = kept[e.unit_number]
			s.providers[e.unit_number] = new_provider(e)
			s.plist[#s.plist + 1] = e.unit_number
			local p = s.providers[e.unit_number]
			p.slots, p.pending, p.priority = k.slots or {}, k.pending, k.priority or 0
			p.inv, p.cards, p.want, p.where, p.nslots = k.inv, k.cards, k.want, k.where, k.nslots   -- issue #156
			--- issue #628: the blocking mode, the locks and the label were lost at every update before
			p.blocking, p.lock, p.locked, p.plock, p.clevel, p.label = k.blocking, k.lock, k.locked, k.plock, k.clevel, k.label
			kept[e.unit_number] = nil
		end
		register(s, e)
	end
	for _, g in pairs(s.groups) do
		for u in pairs(g.blocks) do
			if modes[u] then g.mode = modes[u] break end
		end
	end
	--- providers whose entity is gone without an event: their patterns are dropped where they stood
	for _, k in pairs(kept) do
		if k.slots and next(k.slots) then vanish_provider(s, k) end
	end
	refresh_providers(s)
	ensure_patterns(s)
	s.busy = {}
	for _, id in pairs(shallow(s.active)) do
		local job = s.jobs[id]
		if not job then
			remove_value(s.active, id)
		else
			--- every running job is queued and takes the next CPU that fits (multiblock groups are built again, they lose
			--- their jobs); issue #145: a job of an older save that ran on a legacy CPU (the engine removed the CPU with its
			--- prototype) is queued so too, with its pool and its machines' work: nothing is lost
			job.cpu, job.group = nil, nil
			if job.status == "running" and not job.closing then job.status = "queued" end
			for _, lease in pairs(shallow(job.leases)) do
				local step = job.steps[lease.step]
				if lease.machine.valid and step and step.def then
					s.busy[lease.unit] = job.id
					if lease.fluid == nil then lease.fluid = { inputs = {}, outputs = {} } end   -- leases from before fluid support
				else
					remove_value(job.leases, lease)
					if not job.closing then begin_closing(s, job, "failed", { "fork-me-craft.reason-machine-lost" }) end
				end
			end
			for _, step in pairs(job.steps) do
				if not (step.def and P.normalize(step.def)) then
					begin_closing(s, job, "failed", { "fork-me-craft.reason-recipe-gone" })
					break
				end
			end
			for key in pairs(shallow_map(job.pool)) do
				if not proto_of(key) then job.pool[key] = nil end
			end
		end
	end
end

--- Other mods and the devcheck runtime test use the same code paths. Resource keys are item names
--- or "fluid/<fluid name>".
--- The pattern provider `source` was moved to `destination` (scripts/fork-me-move.lua): its encoded patterns (and those a
--- blueprint still waits for) go into the same slots, then its cards, so the source has nothing to spill. The patterns
--- first: a provider that loses its Pattern Capacity Cards puts the patterns above its size on the ground.
---
--- Issue #704: a crafting job that runs while its blocks are moved goes with them. The blocks of a move leave and arrive one
--- by one, so the job is carried in a book of the tick, `storage.fork_ae2.carry = { tick, jobs = { [job id] = a moved
--- crafting block }, machines = { [old unit] = { source, clone, products_finished of the clone less the source's } } }`:
---   * a crafting block that moves hands its group's mode to the clone's group and takes the group's job off the old group
---     (so the group that is taken apart block by block pauses nothing); M.after_move puts the job on the clone's group;
---   * the jobs started at the moved block (`job.anchor`, with `surface` and `pos`), the jobs it asked for (`job.owner`: a level
---     maintainer, a Crafting Card's block, an ME Logistic Interface) and what its starts lacked (`s.wmissing`, keyed
---     "m<unit>:<key>" / "c<unit>:<key>") follow it to the clone (M.carry_links; looked up through an index made once per
---     tick, so a move of N blocks is not N walks over the jobs);
---   * a pattern machine a job works with is no block of this mod and its removal raises no event here: M.on_machine_cloned
---     notes its clone, and M.after_move hands the lease to the clone when the source is gone (a clone whose source stays
---     is a copy: the lease stays with the source).
--- M.after_move runs at the start of the next on_tick (control.lua), before any job is stepped or a CPU is given away, and
--- costs one field read while nothing moved.
function M.on_moved(source, destination)
	local s = storage.fork_ae2
	if not s then return end
	local unit, new = source.unit_number, destination.unit_number
	local ca, cb = s.cblocks and s.cblocks[unit], s.cblocks and s.cblocks[new]
	if ca and cb then
		local g, ng = s.groups[ca.group], s.groups[cb.group]
		if g and ng and g ~= ng then
			if g.mode then ng.mode = g.mode end
			local job = g.job and s.jobs[g.job]
			if job and job.group == g.id then
				g.job, job.group = nil, nil
				M.carry_book(s).jobs[job.id] = destination
			end
		end
	end
	if #s.active > 0 or (s.wmissing and next(s.wmissing)) then M.carry_links(s, unit, destination) end
	local a, b = s.providers[unit], s.providers[new]
	if not (a and b) or a == b then return end
	b.slots, a.slots = a.slots, {}
	b.pending, a.pending = a.pending, nil
	b.nslots = a.nslots
	cards.move_cards(source, destination)
	if s.locked and s.locked[unit] then                          -- (issue #346: a lock in effect stays in effect)
		b.locked, a.locked = a.locked, nil
		s.locked[unit], s.locked[new] = nil, true
	end
	changed(b)
end

--- the book of this tick's move (a book of an earlier tick is settled first)
function M.carry_book(s)
	local c = s.carry
	if c and c.tick ~= game.tick then
		M.after_move()
		c = nil
	end
	if not c then
		c = { tick = game.tick, jobs = {}, machines = {} }
		s.carry = c
	end
	return c
end

--- the block `unit` moved to `destination`: the jobs started at it, the jobs it owns and its notes of missing ingredients
function M.carry_links(s, unit, destination)
	local c = M.carry_book(s)
	if not c.anchors then
		local anchors, owners, notes = {}, {}, {}
		local function add(index, key, value)
			local list = index[key]
			if not list then
				list = {}
				index[key] = list
			end
			list[#list + 1] = value
		end
		for _, id in pairs(s.active) do
			local job = s.jobs[id]
			if job then
				local e = job.anchor
				if e and e.valid and e.unit_number then add(anchors, e.unit_number, job) end
				if job.owner then add(owners, job.owner, job) end
			end
		end
		for key, w in pairs(s.wmissing or {}) do
			if w.unit then add(notes, w.unit, key) end
		end
		c.anchors, c.owners, c.notes = anchors, owners, notes
	end
	local new = destination.unit_number
	for _, job in ipairs(c.anchors[unit] or {}) do
		job.anchor = destination
		job.surface = destination.surface.index
		job.pos = { x = destination.position.x, y = destination.position.y }
	end
	for _, job in ipairs(c.owners[unit] or {}) do job.owner = new end
	local keys = c.notes[unit]
	if keys then
		for _, key in ipairs(keys) do
			local w = s.wmissing[key]
			if w then
				local kind, rest = key:match("^(%a)" .. unit .. "(:.*)$")
				s.wmissing[key] = nil
				w.unit = new
				s.wmissing[kind and (kind .. new .. rest) or key] = w
			end
		end
		M.wmiss.ver = M.wmiss.ver + 1
	end
end

--- on_entity_cloned of any entity: a pattern machine that a job works with now is noted with its clone
function M.on_machine_cloned(source, destination)
	local s = storage.fork_ae2
	if not (s and s.busy and source and source.valid and destination and destination.valid) then return end
	local unit = source.unit_number
	if not (unit and s.busy[unit] and destination.unit_number) then return end
	local crafts = source.type == "assembling-machine" or source.type == "furnace"
	M.carry_book(s).machines[unit] = { source, destination,
		crafts and (destination.products_finished - source.products_finished) or 0 }
end

--- the start of a tick (control.lua): what a move of the tick before left open
function M.after_move()
	local s = storage.fork_ae2
	local c = s and s.carry
	if not c then return end
	s.carry = nil
	for old, m in pairs(c.machines) do
		local source, destination = m[1], m[2]
		local id = s.busy[old]
		local job = id and s.jobs[id]
		if job and not source.valid and destination.valid then
			local new = destination.unit_number
			for _, lease in pairs(job.leases) do
				if lease.unit == old then
					lease.machine, lease.unit = destination, new
					if lease.finished0 then lease.finished0 = lease.finished0 + m[3] end
				end
			end
			s.busy[old], s.busy[new] = nil, id
		end
	end
	for id, block in pairs(c.jobs) do
		local job = s.jobs[id]
		if job and not job.group and (job.status == "running" or job.status == "queued") then
			local b = block.valid and s.cblocks[block.unit_number]
			local g = b and s.groups[b.group]
			if g and g.status == "ok" and not g.job and g.bytes >= job_bytes(job) then
				g.job, job.group = id, g.id
				local e = g.anchor
				if e and e.valid then
					job.surface = e.surface.index
					set_pos(job, e)
					if not (job.anchor and job.anchor.valid) then job.anchor = e end
				end
				group_changed(g)
			elseif job.status == "running" and not job.closing then
				--- (the CPU did not arrive whole: the job pauses with what it holds and takes the next CPU that fits)
				job.status, job.wait = "queued", nil
			end
		end
	end
	s.await = nil
end

remote.add_interface("gregtorio-me-autocraft", {
	--- { ok, missing = {key -> count}, runs, steps, loops, reserve, pids, bytes } or nil
	plan = function(entity, key, amount, fresh_only)
		local net = network_of(entity)
		local p = net and M.plan(net, key, amount, true, fresh_only)
		if not p then return nil end
		local pids, runs_of = {}, {}
		for i, st in ipairs(p.steps) do pids[i], runs_of[i] = st.pid, st.runs end
		return { ok = p.ok, missing = p.missing, runs = p.runs, steps = #p.steps, loops = p.loops,
			reserve = p.reserve, no_pattern = p.no_pattern, pids = pids, step_runs = runs_of, bytes = p.bytes,
			too_complex = p.too_complex, nodes = p.nodes }
	end,
	--- issue #50, lever 6 (tests): the machines of each pattern of the network of `entity` as its patterns are now (made
	--- anew only when a scan found a change): { [pattern id] = { unit numbers } }
	pattern_targets = function(entity)
		local net = network_of(entity)
		local p = net and ensure_patterns(state())[net.id]
		local out = {}
		for id, list in pairs(p and p.targets or {}) do
			local units = {}
			for _, t in ipairs(list) do units[#units + 1] = t.unit end
			out[id] = units
		end
		return out
	end,
	--- issue #50: the kept plans' { hits, misses } since the load
	kept_plan_stats = function() return M.kept_plan_stats() end,
	--- (issue #350: `owner`, a unit number for a request of automation, and `want`, the CPU chosen)
	start = function(entity, key, amount, owner, want)
		local id, why, p = M.start(entity, key, amount, owner, want)
		return id, why, p and p.missing, p and p.bytes, p and p.biggest
	end,
	--- issue #350: the mode of the CPU of a crafting block ("all", "player", "automation")
	set_cpu_mode = function(block, mode) return M.set_cpu_mode(block, mode) end,
	cancel = function(id) return M.cancel(id) end,
	--- (tests, issue #704) the notes of what failed starts lacked: { [owner key] = the unit of the block that noted it }
	missing_notes = function()
		local out = {}
		for key, w in pairs(storage.fork_ae2 and storage.fork_ae2.wmissing or {}) do out[key] = w.unit end
		return out
	end,
	--- issue #6: the CPU (group) of a crafting block: { id, status, blocks, width, height, bytes, used, coprocessors,
	--- speed, monitors, network, working, job }
	group_info = function(block) return M.group_info(block) end,
	--- the CPUs of the network of `entity` for a job of `bytes` (the plan preview)
	cpu_list = function(entity, bytes, owner, key)
		local net = N.network_of(entity)
		return net and M.cpu_list(net, bytes, owner, key) or {}
	end,
	--- the render objects of a crafting monitor: { icon = sprite path, text } or nil
	monitor = function(block)
		local s = storage.fork_ae2
		local r = block and block.valid and s and s.monitors and s.monitors[block.unit_number]
		if not (r and r.icon.valid and r.text.valid) then return nil end
		return { sprite = r.icon.sprite, text = r.text.text, job = r.job }
	end,
	job = function(id) return M.job(id) end,
	craftable = function(entity)
		local net = network_of(entity)
		if not net then return {} end
		return (M.craftable(net))
	end,
	--- { total = n, [reason] = n } of the patterns the network cannot use
	ignored = function(entity)
		local net = network_of(entity)
		if not net then return { total = 0 } end
		local _, ignored = M.craftable(net)
		return ignored
	end,
	--- CPUs, free job slots, powered CPUs, job slots
	cpus = function(entity)
		local net = network_of(entity)
		if not net then return 0, 0, 0, 0 end
		return M.cpu_summary(net)
	end,
	--- the jobs of the network (newest first): { id, item, amount, status, wait, done, total, active, owner }
	jobs = function(entity)
		local net = network_of(entity)
		return net and M.jobs(net) or {}
	end,
	--- the pattern provider (issue #80): slots, the window's slot click, priority, blueprint settings
	provider_info = function(provider) return M.provider_info(provider) end,
	insert_pattern = function(provider, stack, slot) return M.insert_pattern(provider, stack, slot) end,
	take_pattern = function(provider, slot, target) return M.take_pattern(provider, slot, target) end,
	provider_click = function(cursor, inventory, provider, slot, shift) return M.provider_click(cursor, inventory, provider, slot, shift) end,
	--- issue #156: the card slots of a provider (the window's functions and the tests')
	provider_inventory = function(provider) local p = provider_record(provider) return p and cards.inv_of(p) or nil end,
	provider_card_click = function(provider, slot, cursor, inventory, shift) return cards.card_click(provider, slot, cursor, inventory, shift) end,
	provider_shift_in = function(provider, stack) return cards.shift_in(provider, stack) end,
	provider_want_cards = function(provider, want, player_index)
		return cards.want_cards(provider, want, player_index and game.get_player(player_index) or nil)
	end,
	provider_sync = function(provider, back) local p = provider_record(provider) return p ~= nil and cards.sync(p, back) end,
	get_priority = function(provider) return M.get_priority(provider) end,
	set_priority = function(provider, priority) return M.set_priority(provider, priority) end,
	--- issue #335: the blocking mode ("blocking", "smart", nil) and the pattern smart blocking remembers
	get_blocking = function(provider) return M.get_blocking(provider) end,
	set_blocking = function(provider, mode) return M.set_blocking(provider, mode) end,
	last_pid = function(provider) local p = provider_record(provider) return p and p.last_pid or nil end,
	--- issue #346: the lock ("result" or nil), what a locked provider still waits for, the window's Unlock, the locked units
	get_lock = function(provider) return M.get_lock(provider) end,
	set_lock = function(provider, mode) return M.set_lock(provider, mode) end,
	unlock = function(provider) return M.unlock(provider) end,
	locked = function(provider) local p = provider_record(provider) return p and p.locked or nil end,
	locked_units = function() local s = storage.fork_ae2 return s and s.locked or nil end,
	--- issue #336: the provider's name (the ME Interface Terminal), and the names of the machines and chests next to it (last scan)
	get_label = function(provider) return M.get_label(provider) end,
	set_label = function(provider, text) return M.set_label(provider, text) end,
	provider_near = function(provider) local p = provider_record(provider) return p and p.near or nil end,
	provider_settings = function(provider) return M.provider_settings(provider) end,
	--- (issue #585: `inv` an inventory standing for the pasting player's)
	paste = function(source, destination, inv) M.on_entity_settings_pasted({ source = source, destination = destination }, inv) end,
	--- issue #585: the provider window's "Return all patterns"; the ME Pattern Terminal's "Clear unused network patterns" (its
	--- count, and the clear: `back` an inventory for a pattern that can go nowhere)
	return_patterns = function(provider) return M.return_patterns(provider) end,
	unused_network_patterns = function(entity)
		local net = network_of(entity)
		if not net then return 0 end
		local _, total = M.unused_network_patterns(net)
		return total
	end,
	clear_network_patterns = function(entity, back)
		local net = network_of(entity)
		if not net then return 0, 0 end
		return M.clear_network_patterns(net, back, entity)
	end,
	tag_blueprint = function(bp, mapping) M.tag_blueprint(bp, mapping) end,
	--- the provider removal of the build events (mined: `buffer`, destroyed: nil)
	on_removed = function(provider, buffer) M.on_removed(provider, buffer) end,
	--- (issue #156: a blueprint's tag, a clone; issue #558: `inv` the inventory of the player who built it)
	built = function(entity, tags, source, inv) M.on_built(entity, tags, source, nil, inv) end,
	--- issue #558: fill a provider's waiting patterns from `inv` (or nil) and its network; its custom status
	fill_pending = function(provider, inv)
		local p = provider_record(provider)
		if not p then return nil end
		local n = fill_pending(p, N.active_of(provider), inv)
		changed(p)
		return n
	end,
	custom_status = function(entity) return entity.custom_status end,
	--- what the jobs of the network of `entity` still wait for of `key` (processing outputs)
	awaiting = function(entity, key)
		local net = network_of(entity)
		return net and awaiting(net, key) or 0
	end,
})

return M
