--------------------------------------------------------------------------------
--- FORK AE2: ME TERMINAL (runtime; issue #68: the hub of the ME network, scripts/fork-me-network.lua)
---   * Status line: network state, bytes and types used of the item cells and of the fluid cells, drives and
---     cells, the controller's power draw. A search field above the tabs filters the Storage and Crafting tabs, and so
---     does the quality filter next to it (issue #514: a comparator and a quality; only in a game with qualities).
---   * Storage tab: sort (amount, name, quality, mod or tier, issue #602: scripts/fork-me-sortkeys.lua) with its direction,
---     kind (all, items, fluids), one grid with the items and then the fluids. A row whose amount reaches 0 while the window
---     is open stays in its place, greyed, with 0 (issue #602). Left click on an item: a stack into the cursor (with
---     something in the cursor: that is stored instead); right click: one item into the cursor; shift click: a stack into
---     the inventory. Fluids are shown with their amounts; they cannot be taken by hand. Issue #28: the window shows the player's inventory on
---     its left (scripts/fork-me-gui.lua, the pane): shift + click there stores the stack in the network, control +
---     click every stack of that item (store_stack, store_inventory_item); it replaces the terminal's own grid of
---     the player's inventory.
---   * Crafting tab (scripts/fork-me-autocraft.lua): every item or fluid a pattern can make, in the storage
---     grid's style. A click picks it: amount field, the plan preview (what is taken from storage, what is
---     missing, as slot buttons) and the Craft button.
---   * Jobs tab: the crafting jobs of the network with progress and a cancel button.
---   * Cells tab: the drives of the network (higher priority first) with their cells; a click on a drive opens
---     the drive window, a click on a cell its cell window (scripts/fork-me-windows.lua; "Back" returns here).
---   * Every window is refreshed once per second while it is open (scripts/fork-me-gui.lua, refresh_all); the
---     same step runs the slow step of the network module (drive lights, sweep for vanished members).
---   * Every GUI event of the mod is registered here and routed by scripts/fork-me-gui.lua (dispatch): the
---     elements carry their action in their tags. The open key and on_gui_opened open the ME windows.
--- Every button calls a function of this module that the runtime test calls directly (take, store_cursor,
--- store_inventory_item, withdraw, store_stack, entries, craft_preview, start_craft, cancel_job, cells). The Patterns tab is
--- gone (issue #130): encoding patterns is the ME Pattern Terminal's job (scripts/fork-me-patternterm.lua).
--- State: storage.fork_me_terminal[player_index] = { entity, filter, quality, pick, amount, shown, zero... } (the open
--- window's; issue #514: quality = { cmp = ">", "<", "=", ">=", "<=" or "!=" (issue #520: <, > and != added), name = a
--- quality or nil }, nil or no name: any quality; issue #602: zero = { key -> its index } of the rows kept at 0). Issue #602:
--- storage.fork_me_term_prefs[player_index] = { sort, kind, desc = { [sort] = true / false } }, the player's preference
--- that every terminal window uses (the ME Terminal, the wireless terminal, the ME Chest), kept across opening other blocks.
--------------------------------------------------------------------------------

local N = require("scripts.fork-me-network")
local G = require("scripts.fork-me-gui")
local autocraft = require("scripts.fork-me-autocraft")
local Sched = require("scripts.fork-me-schedule")
local Names = require("scripts.fork-me-names")
local Conn = require("scripts.fork-me-connector")
local IO = require("scripts.fork-me-io")
local VC = require("scripts.fork-me-viewcells")        -- (issue #440)
local picker = require("scripts.fork-me-picker")        -- (issue #514: the visible qualities)
local circuit = require("scripts.fork-me-circuit")      -- (issue #520: the game's comparators)
local SK = require("scripts.fork-me-sortkeys")          -- (issue #602: the sort by mod and by tier)
local Ghost = require("scripts.fork-me-ghostwin")      -- (issue #659: the window of a ghost)

local M = {}

local MAX_BUTTONS = 400
local MAX_CRAFT_BUTTONS = 200
local COLUMNS = 10
local REFRESH_TICKS = 60
local WIDTH = 40 * COLUMNS + 12
local KINDS = { all = "items", items = "fluids", fluids = "all" }     -- the kind button cycles
--- the sort button cycles (issue #514: quality; issue #602: mod and tier)
local SORTS = { count = "name", name = "quality", quality = "mod", mod = "tier", tier = "count" }
--- issue #602: the direction of each sort until the player turns it (more first, A to Z, higher quality first, A to Z, lower
--- tier first)
local DESC = { count = true, name = false, quality = true, mod = false, tier = false }
--- issue #514: the quality filter's comparators; issue #520: the game's six, in the order of its drop-downs
local CMPS = circuit.COMPARATORS
local CMP_CAPTIONS = { [">"] = ">", ["<"] = "<", ["="] = "=", [">="] = "≥", ["<="] = "≤", ["!="] = "≠" }

local function state()
	storage.fork_me_terminal = storage.fork_me_terminal or {}
	return storage.fork_me_terminal
end

--- Issue #602: the player's sort and kind (made from the open window's state of an older save, if there is one)
local function prefs(index)
	local all = storage.fork_me_term_prefs
	if not all then
		all = {}
		storage.fork_me_term_prefs = all
	end
	local p = all[index]
	if not p then
		local st = state()[index]
		p = { sort = st and SORTS[st.sort or ""] and st.sort or "count", kind = st and KINDS[st.kind or ""] and st.kind or "all",
			desc = {} }
		all[index] = p
	end
	return p
end
M.prefs = prefs

--- issue #602: whether the player's sort runs from more to less (higher to lower, Z to A)
local function desc_of(p)
	local d = p.desc[p.sort]
	if d == nil then d = DESC[p.sort] end
	return d
end

--- nil when the terminal can be used, otherwise the reason as a locale key of [fork-me-net] (status-...)
local function problem(entity)
	if not (entity and entity.valid) then return "no-network" end
	local view = N.chest_view(entity)                -- (issue #229: an ME Chest's own terminal works on its cell only)
	if view then
		local ok, why = N.usable(view)
		return not ok and why or nil
	end
	--- (issue #128: the terminal has no power of its own; it works when its network does)
	local net = N.network_of(entity)
	if not net then return "no-network" end
	local ok, why = N.usable(net)
	if not ok then return why end
	return nil
end

--- the working network of a terminal, or nil and the reason
local function network(entity)
	local why = problem(entity)
	if why then return nil, why end
	return N.chest_view(entity) or N.network_of(entity)
end
M.network = network

local function status_line(net)
	local st = N.stats(net)
	local f = G.fmt
	return { "fork-me-net.terminal-status", f(st.bytes), f(st.bytes_total), st.types, st.types_total,
		st.drives, st.cells, f(st.power / 1000), f(st.fbytes), f(st.fbytes_total),
		st.ftypes, st.ftypes_total, st.fluid_cells }
end

--------------------------------------------------------------------------------
--- data of the tabs (also the remote interface: the runtime test calls the same code)
--------------------------------------------------------------------------------

--- Issue #514: the level of a quality (LuaQualityPrototype.level); 0 (normal's) for a quality the game does not know
local function level_of(quality)
	local p = quality and prototypes.quality[quality]
	return p and p.level or 0
end

--- Issue #50, lever 8: what an entry reads of its key alone, once per key (per load: prototypes do not change while the
--- game runs): a fluid's name, an item's name, quality and whether it has data (N.parse_key), and whether the prototype
--- exists (an entry of a removed prototype is not shown). Issue #514: `level`, its quality's level (a fluid: normal's).
local key_info, key_info_n = {}, 0
local function info_of(key)
	local i = key_info[key]
	if not i then
		if key_info_n >= 50000 then key_info, key_info_n = {}, 0 end   -- (keys with data can be many)
		if N.is_fluid_key(key) then
			local name = N.fluid_name(key)                  -- (issue #159: one entry per temperature, "fluid/<name>@<degrees>")
			i = { fluid = true, name = name, level = level_of("normal"), ok = prototypes.fluid[name] ~= nil }
		else
			local name, quality, json = N.parse_key(key)
			i = { name = name, quality = quality, level = level_of(quality), special = json ~= nil, ok = prototypes.item[name] ~= nil }
		end
		key_info[key] = i
		key_info_n = key_info_n + 1
	end
	return i
end

--- Issue #514: the quality filter `q` ({ cmp, name }, the player's state) as its comparator, the chosen quality's level and
--- its part of a kept list's id; nil for any quality (no filter, no quality chosen, one the game does not know)
local function quality_test(q)
	local p = type(q) == "table" and q.name and prototypes.quality[q.name]
	if not p then return nil end
	local cmp = CMP_CAPTIONS[q.cmp] and q.cmp or "="
	return cmp, p.level, "|q" .. cmp .. q.name
end

--- issue #514: whether a key of quality level `level` passes the quality filter (quality_test)
local function quality_passes(level, cmp, ql)
	if cmp == "=" then return level == ql end
	if cmp == ">=" then return level >= ql end
	if cmp == "<=" then return level <= ql end
	if cmp == ">" then return level > ql end
	if cmp == "<" then return level < ql end
	if cmp == "!=" then return level ~= ql end
	return false                                                -- (issue #520: quality_test passes no other one)
end

--- issue #50, lever 8: { kept, resorted, sorted } lists since the load (tests, the benchmark)
local list_stats = { kept = 0, resorted = 0, sorted = 0 }

--- `list` sorted by `order` (a strict total order: the result is the one table.sort gives). The list mostly comes in the
--- order of the last refresh, where an insertion sort moves only what changed; when that takes too long, table.sort.
local function sort_list(list, order)
	local n = #list
	local moves, limit = 0, 4 * n + 64
	for i = 2, n do
		local e = list[i]
		local j = i - 1
		while j >= 1 and order(e, list[j]) do
			list[j + 1] = list[j]
			j = j - 1
			moves = moves + 1
		end
		list[j + 1] = e
		if moves > limit then
			table.sort(list, order)
			list_stats.sorted = list_stats.sorted + 1
			return
		end
	end
end

--- the entries of `current` (key -> entry) in the order of `prev` (the last sorted entries) where they were there, the
--- others after them, then sorted (without `prev`: table.sort)
local function resorted(prev, current, order)
	local list, n = {}, 0
	if not prev then                                  -- (a first list: no order to start from)
		for _, e in pairs(current) do
			n = n + 1
			list[n] = e
		end
		table.sort(list, order)
		return list
	end
	for _, e in ipairs(prev) do
		local now = current[e.key]
		if now then
			n = n + 1
			list[n] = now
			current[e.key] = false
		end
	end
	for _, e in pairs(current) do
		if e then
			n = n + 1
			list[n] = e
		end
	end
	sort_list(list, order)
	return list
end

--- Issue #50, lever 8: the last entries per network (weak: a network that is gone takes them along), search, sort and
--- kind, with the network's contents version (net.cver: every change of an amount counts it up) and whether it was
--- usable. Derived from the state only, outside storage: a peer without them makes the same list.
local lists = setmetatable({}, { __mode = "k" })
local KEEP_LISTS = 16

--- The entries of the storage grid: the items, then the fluids (key "fluid/<name>", fluid = true), each filtered
--- by the search and sorted by amount, name or quality (issue #514: higher quality first, then name, then amount; the
--- qualities of one name by their level in every sort, normal first, never by the key's text). `kind`: "all" (default),
--- "items" or "fluids". Issue #50, lever 8: the
--- same table as the last call while the network's contents did not change (do not change it). `fresh` (tests, the
--- benchmark): made from nothing, as at a first refresh, and not kept. Issue #295: `index` is the player whose
--- translated names the search matches too (a kept list of a search is the player's, of the version of their names).
--- Issue #440: `view`, the filter of the window's view cells (scripts/fork-me-viewcells.lua) and `vsig` its signature: only the
--- keys it allows (a kept list is the one of those cells). Issue #514: `quality`, the quality filter ({ cmp = ">", "<", "=",
--- ">=", "<=" or "!=" (issue #520), name }; a fluid counts as normal quality; nil or no name: any quality, with the id of
--- the lists from before it). Issue #602: `sort` "mod" (the mod that made the prototype, then name) and "tier" (the tier of
--- scripts/fork-me-sortkeys.lua, then name; what has none comes last in both directions), and `desc` the direction of the
--- sort's first key (nil: the sort's own, DESC; more, higher, Z first when true): the ties keep their order.
function M.entries(net, filter, sort, kind, fresh, index, view, vsig, quality, desc)
	local lower
	filter, lower = Names.search(filter)
	local names = filter ~= "" and Names.names_of(index) or nil
	local usable = N.usable(net) and true or false
	local per = lists[net]
	if not per then
		per = { n = 0, of = {} }
		lists[net] = per
	end
	if not SORTS[sort] then sort = "count" end
	if desc == nil then desc = DESC[sort] end
	local rev = (desc and true or false) ~= DESC[sort]            -- (issue #602: turned against the sort's own direction)
	local id = tostring(sort) .. "|" .. tostring(kind) .. "|" .. filter
	if rev then id = id .. "|r" end
	if names then id = id .. "|" .. index .. "@" .. Names.version(index) end
	if view then id = id .. "|v" .. vsig end                       -- (issue #440)
	local qcmp, qlevel, qid = quality_test(quality)
	if qcmp then id = id .. qid end                                -- (issue #514)
	local last = not fresh and per.of[id] or nil
	if last and last.cver == net.cver and last.usable == usable then
		list_stats.kept = list_stats.kept + 1
		return last.list
	end
	if last then list_stats.resorted = list_stats.resorted + 1 end
	if not last and not fresh then
		if per.n >= KEEP_LISTS then per.n, per.of = 0, {} end
		per.n = per.n + 1
	end
	local items, liquids = {}, {}
	if usable then
		for key, count in pairs(net.items) do
			local i = info_of(key)
			if i.ok and Names.matches(names, i.fluid and "fluid" or "item", i.name, filter, lower)
				and (not view or VC.allows(view, key))                -- (issue #440: the view cells)
				and (not qcmp or quality_passes(i.level, qcmp, qlevel)) then   -- (issue #514)
				local e
				if i.fluid then
					if kind ~= "items" then
						e = { key = key, name = i.name, count = count, fluid = true, level = i.level }
						liquids[key] = e
					end
				elseif kind ~= "fluids" then
					e = { key = key, name = i.name, quality = i.quality, count = count, special = i.special, level = i.level }
					items[key] = e
				end
				if e and sort == "mod" then e.mod = SK.mod_of(i.fluid, i.name)              -- (issue #602)
				elseif e and sort == "tier" then e.tier = SK.tier_of(i.fluid, i.name) or false end
			end
		end
	end
	--- (a strict total order: the key decides only between keys of one name and quality, items with data or fluids of
	--- other temperatures. Issue #602: `rev` turns the first key only.)
	local function order(a, b)
		if sort == "quality" then                                 -- (issue #514: higher quality, name, amount)
			if a.level ~= b.level then return (a.level > b.level) ~= rev end
			if a.name ~= b.name then return a.name < b.name end
			if a.count ~= b.count then return a.count > b.count end
		else
			if sort == "count" and a.count ~= b.count then return (a.count > b.count) ~= rev end
			if sort == "mod" and a.mod ~= b.mod then return (a.mod < b.mod) ~= rev end
			if sort == "tier" and a.tier ~= b.tier then
				if not a.tier or not b.tier then return b.tier == false end   -- (no tier: last in both directions)
				return (a.tier < b.tier) ~= rev
			end
			if a.name ~= b.name then return (a.name < b.name) ~= (rev and sort == "name") end
			if a.level ~= b.level then return a.level < b.level end   -- (issue #514: not by the key's text)
		end
		return a.key < b.key
	end
	items = resorted(last and last.items, items, order)
	liquids = resorted(last and last.liquids, liquids, order)
	local list = {}
	for i, e in ipairs(items) do list[i] = e end
	for _, f in ipairs(liquids) do list[#list + 1] = f end
	if not fresh then per.of[id] = { cver = net.cver, usable = usable, items = items, liquids = liquids, list = list } end
	return list
end

--- The crafting tab's preview for `amount` of `key`: { ok, reason, runs, steps, reserve = { key -> n },
--- missing = { key -> n }, loops, cpus, free, bytes, cpu_list }. reason: "no-network", "bad-amount", "no-cpu",
--- "missing", "no-pattern", "cpu-too-small" (no CPU is big enough), "no-free-cpu" (those that are, are busy) or nil
--- when it can start. Issue #6: `bytes` is the crafting storage the job needs, `cpu_list` the CPUs of the network in
--- the order a job takes them (autocraft.cpu_list: fits, free). Issue #350: a CPU whose mode takes only automation's
--- requests is no CPU for the player ("cpu-not-allowed" when only such CPUs are free and big enough).
function M.craft_preview(terminal, key, amount)
	local net, why = network(terminal)
	if not net then return { ok = false, reason = "no-network", why = why } end
	local total, free = autocraft.cpu_summary(net)
	local out = { ok = false, cpus = total, free = free, reserve = {}, missing = {}, loops = {}, runs = 0, steps = 0 }
	amount = math.floor(tonumber(amount) or 0)
	--- (issue #750: the limit of an order shows in the plan line with its number, before the Craft button is pressed)
	if amount > (autocraft.is_fluid(key) and autocraft.MAX_FLUID_AMOUNT or autocraft.MAX_AMOUNT) then
		out.reason = "too-many"
		return out
	end
	local plan = amount >= 1 and autocraft.plan(net, key, amount) or nil
	if not plan then out.reason = "bad-amount" return out end
	out.reserve, out.missing, out.loops = plan.reserve or {}, plan.missing or {}, plan.loops or {}
	out.runs, out.steps = plan.runs or 0, #(plan.steps or {})
	out.bytes, out.cpu_list = plan.bytes, plan.bytes and autocraft.cpu_list(net, plan.bytes, nil, key) or {}
	local fits, free, barred, biggest = false, false, false, 0
	for _, c in ipairs(out.cpu_list) do
		if c.fits then fits = true end
		if c.fits and c.free and c.allowed then free = true end
		if c.merge then free, fits, out.merge = true, true, true end           -- (issue #418: it joins that CPU's job)
		if c.fits and c.free and not c.allowed then barred = true end
		if c.bytes and c.bytes > biggest then biggest = c.bytes end
	end
	out.biggest = biggest
	if plan.no_pattern then out.reason = "no-pattern"
	elseif not plan.ok then out.reason = "missing"
	elseif total == 0 then out.reason = "no-cpu"
	elseif not fits then out.reason = "cpu-too-small"
	elseif not free then out.reason = barred and "cpu-not-allowed" or "no-free-cpu"
	else out.ok = true end
	return out
end

--- the Craft button: returns the job id, or nil and a reason (a locale key suffix of [fork-me-craft] error-...).
--- Issue #350: `cpu`, the id of the CPU chosen in the tab's drop-down (nil: automatic)
function M.start_craft(terminal, key, amount, cpu)
	local id, why, plan = autocraft.start(terminal, key, amount, nil, cpu)
	return id, why, plan
end

function M.cancel_job(id) return autocraft.cancel(id) end

function M.jobs(terminal)
	local net = network(terminal)
	return net and autocraft.jobs(net) or {}
end

--- the cells tab: the drives of the network with their cells (N.drives_of; issue #50, lever 8: light, without each cell's
--- items and cards, which the tab does not show)
function M.cells(terminal)
	local net = network(terminal)
	return net and N.drives_of(net, true) or {}
end

--------------------------------------------------------------------------------
--- the storage tab's functions
--------------------------------------------------------------------------------

--- Move up to `count` items `name` of `quality` from the network at `terminal` into `target` (anything with
--- insert: LuaPlayer, LuaEntity, LuaInventory). Plain items first, then items with tags of that name.
--- Returns the number moved.
function M.withdraw(terminal, target, name, quality, count)
	local net = network(terminal)
	if not net then return 0 end
	local moved = N.extract_to(net, target, N.key_of(name, quality), count)
	if moved < count then
		for _, c in pairs(N.contents(net)) do
			if moved >= count then break end
			if c.special and c.name == name and c.quality == (quality or "normal") then
				moved = moved + N.extract_to(net, target, c.key, count - moved)
			end
		end
	end
	return moved
end

--- Store a LuaItemStack in the network at `terminal`.
--- Returns the number of items stored, or nil and a locale key of [fork-me-net] (status-... or the reason).
function M.store_stack(terminal, stack)
	local net, why = network(terminal)
	if not net then return nil, why end
	if not (stack and stack.valid_for_read) then return 0 end
	return N.insert_stack(net, stack)
end

--- A click on an item of the grid, for a player's `cursor` (LuaItemStack) and main inventory `inv`. `mode`:
--- "stack" (a stack into the cursor), "one" (one item into the cursor), "inventory" (a stack into the
--- inventory), "all" (issue #676: as much as fits into the inventory) or "half" (half of what the network holds,
--- rounded up, capped by what fits). With something in the cursor, "stack" stores the cursor. Returns the number of
--- items moved (stored: negative), or nil and a reason.
function M.take_to(cursor, inv, terminal, key, mode)
	local net, why = network(terminal)
	if not net then return nil, why end
	if N.is_fluid_key(key) then return nil, "fluid-by-hand" end
	local name = N.parse_key(key)
	local proto = prototypes.item[name]
	if not proto then return nil, "cannot-store" end
	if mode == "stack" and cursor and cursor.valid_for_read then
		local n, w = M.store_stack(terminal, cursor)
		return n and -n or nil, w
	end
	if mode == "inventory" or mode == "inventory-one" then      -- ("inventory-one": remote view's right click, issue #177)
		if not inv then return nil, "no-inventory" end
		local n = N.extract_to(net, inv, key, mode == "inventory" and proto.stack_size or 1)
		if n == 0 then return nil, "inventory-full" end
		return n
	end
	if mode == "all" or mode == "half" then                     -- (issue #676: control + click, control + right click)
		if not inv then return nil, "no-inventory" end
		local have = N.count_key(net, key)
		if have <= 0 then return 0 end
		local n = N.extract_to(net, inv, key, mode == "all" and have or math.ceil(have / 2))   -- (the inventory caps it)
		if n == 0 then return nil, "inventory-full" end
		return n
	end
	if not cursor then return nil, "inventory-full" end
	if mode == "one" and cursor.valid_for_read then
		--- one more of the same item into the cursor
		local bad, ckey = N.storable(cursor)
		if bad or ckey ~= key or cursor.count >= proto.stack_size then return 0 end
		if key:find("#", 1, true) then
			--- issue #485: the engine ignores a raised count on a stack with tags, a label or damage (2.1.23); one of the key
			--- comes out on its own (with its label) and is moved onto the cursor, which merges the same stack
			local tmp = game.create_inventory(1)
			local got = N.extract_to(net, tmp[1], key, 1)
			if got > 0 and not cursor.transfer_stack(tmp[1]) then got = 0 end
			if tmp[1].valid_for_read then N.insert_stack(net, tmp[1]) end
			tmp.destroy()
			return got
		end
		local got = N.extract_key(net, key, 1)
		if got > 0 then cursor.count = cursor.count + got end
		return got
	end
	if cursor.valid_for_read then return 0 end
	return N.extract_to(net, cursor, key, mode == "one" and 1 or proto.stack_size)
end

--- Remote view (issue #177): the hand holds nothing, so "stack" and "one" go into the character's inventory
--- (or nil and "no-inventory"); the third value tells the window to say where the items went.
function M.take(player, terminal, key, mode)
	local cursor, inv, remote = G.hand(player)
	if remote and mode ~= "all" and mode ~= "half" then mode = mode == "one" and "inventory-one" or "inventory" end
	local n, why = M.take_to(cursor, inv, terminal, key, mode)
	return n, why, remote and n and n > 0
end

--- Store what the player holds in the cursor. Returns the count, or nil and a reason.
function M.store_cursor(player, terminal)
	if G.in_remote_view(player) then return nil, "no-hand" end   -- (issue #177: the hand holds nothing in remote view)
	return M.store_stack(terminal, player.cursor_stack)
end

--- Store items `name` of `quality` from the inventory `inv`: all of them, or one stack (`all` false).
--- Stacks with own data (tags) are stored stack by stack. A stack the network refuses (a used one: issue #76) stays and
--- the others go on; the reason of the first refusal is the answer when nothing was stored. Returns the count stored, or
--- nil and a reason.
function M.store_inventory_item(inv, terminal, name, quality, all)
	local net, why = network(terminal)
	if not net then return nil, why end
	if not inv then return 0 end
	local total, reason = 0, nil
	for i = 1, #inv do
		local stack = inv[i]
		if stack.valid_for_read and stack.name == name and stack.quality.name == (quality or "normal") then
			local n, w = N.insert_stack(net, stack)
			if n then total = total + n
			else
				reason = reason or w
				if not N.refuses_stack(w) then break end                  -- (no room, no power: the next stack fares no better)
			end
			if not all then break end
		end
	end
	if total == 0 and reason then return nil, reason end
	return total
end

local function report(player, why)
	if why and why ~= "empty" then
		player.create_local_flying_text{ text = { "fork-me-net.error-" .. why }, create_at_cursor = true }
	end
end

--------------------------------------------------------------------------------
--- the window
--------------------------------------------------------------------------------

local TABS = { "storage", "crafting", "jobs", "cells" }
local CHEST_TABS = { "storage" }                  -- issue #229: an ME Chest's terminal has its cell's grid only

local function scroll_table(parent, name, columns, height)
	local scroll = parent.add{ type = "scroll-pane", horizontal_scroll_policy = "never" }
	scroll.style.maximal_height = height
	scroll.style.minimal_width = WIDTH
	return scroll.add{ type = "table", name = name, column_count = columns, style = "filter_slot_table" }
end

local function build_storage(tab)
	local row = G.row(tab)
	row.add{ type = "button", name = "fork_me_sort", caption = { "fork-me-net.sort-count" },
		tooltip = { "fork-me-net.sort-tooltip" }, tags = G.act("term_sort") }
	local dir = row.add{ type = "button", name = "fork_me_sort_dir", caption = "▼", tooltip = { "fork-me-net.sort-desc" },
		tags = G.act("term_sort_dir") }                                  -- (issue #602: the direction)
	dir.style.width = 32
	row.add{ type = "button", name = "fork_me_kind", caption = { "fork-me-gui.kind-all" },
		tooltip = { "fork-me-gui.kind-tooltip" }, tags = G.act("term_kind") }
	row.add{ type = "button", caption = { "fork-me-terminal.store-hand" }, tags = G.act("term_store") }
	G.label(tab, { "fork-me-net.terminal-help" }, WIDTH)
	tab.add{ type = "flow", name = "fork_me_view", direction = "horizontal" }   -- (issue #440: the view cell slots)
	G.label(tab, "", WIDTH, nil, "fork_me_status").visible = false
	scroll_table(tab, "fork_me_grid", COLUMNS, 9 * 40 + 8)
end

--- issue #602: the sort, direction and kind buttons of the window `frame` show the player's preference `p`
function M.sort_captions(frame, p)
	G.find(frame, "fork_me_sort").caption = { "fork-me-net.sort-" .. p.sort }
	local dir = G.find(frame, "fork_me_sort_dir")
	if dir then
		local desc = desc_of(p)
		dir.caption = desc and "▼" or "▲"
		dir.tooltip = { "fork-me-net.sort-" .. (desc and "desc" or "asc") }
	end
	G.find(frame, "fork_me_kind").caption = { "fork-me-gui.kind-" .. p.kind }
end

--- Issue #751: the rows of the Crafting tab's grid of craftable items, by the player's screen: CRAFT_ROWS_MAX where the
--- window fits with them (a 1080p screen at 100 % and 125 % UI scale), fewer on a smaller screen (720 GUI pixels: 6), never
--- fewer than the 4 it had. CRAFT_RESERVE is what the window has besides the grid: its title bar, the network line, the
--- search row, the tab headers, the tab's info line, the pick row, the plan's lines and three rows of the plan's grid.
--- (issue #770, measured in a client at 150 % UI scale: the window is 461 pixels high besides the grid with a plan of one
--- row of slots and its CPU line, so 500 leaves room for a second row)
local CRAFT_ROWS_MIN, CRAFT_ROWS_MAX, CRAFT_RESERVE = 4, 8, 500
function M.craft_rows(player)
	return math.floor(G.fit_height(player, CRAFT_RESERVE, CRAFT_ROWS_MAX * 40, CRAFT_ROWS_MIN * 40) / 40)
end

local function build_crafting(tab, player)
	G.label(tab, "", WIDTH, nil, "fork_me_craft_info")
	scroll_table(tab, "fork_me_craft_grid", COLUMNS, M.craft_rows(player) * 40 + 8)
	tab.add{ type = "line" }
	local pick = G.row(tab, "fork_me_pick_row")
	pick.add{ type = "sprite-button", name = "fork_me_pick", style = "slot_button" }
	pick.add{ type = "label", name = "fork_me_pick_name", caption = { "fork-me-gui.craft-pick" } }
	pick.add{ type = "empty-widget" }.style.horizontally_stretchable = true
	pick.add{ type = "label", caption = { "fork-me-gui.amount" } }
	G.number_field(pick, 1, G.act("term_amount"), 110, false, "fork_me_amount")    -- (issue #771: ten digits, the limit of #750)
	--- issue #350 (AE2-Unofficial's CPU choice in the confirm screen): automatic, or one of the CPUs that can take it now
	local cpu_pick = pick.add{ type = "drop-down", name = "fork_me_cpu_pick", items = { { "fork-me-craft.cpu-auto" } }, selected_index = 1,
		tooltip = { "fork-me-craft.cpu-pick-tooltip" }, tags = G.act("term_cpu", { ids = {} }) }
	--- (issue #770: the drop-down grew to its longest entry, a CPU's name with its size and co-processors, and at 150 % UI
	--- scale pushed the Craft button off a 1080p screen; the list that opens still shows the entries in full)
	cpu_pick.style.maximal_width = 200
	pick.add{ type = "button", name = "fork_me_craft", caption = { "fork-me-craft.craft" }, style = "confirm_button",
		tags = G.act("term_craft") }
	G.label(tab, "", WIDTH, nil, "fork_me_plan")
	G.label(tab, "", WIDTH, nil, "fork_me_plan_cpus").visible = false
	local plan = tab.add{ type = "table", name = "fork_me_plan_grid", column_count = COLUMNS, style = "filter_slot_table" }
	plan.visible = false
end

local function build_jobs(tab)
	G.label(tab, "", WIDTH, nil, "fork_me_jobs_info")
	local scroll = tab.add{ type = "scroll-pane", horizontal_scroll_policy = "never" }
	scroll.style.maximal_height = 9 * 40
	scroll.style.minimal_width = WIDTH
	scroll.add{ type = "table", name = "fork_me_jobs", column_count = 5 }
end

local function build_cells(tab)
	G.label(tab, { "fork-me-gui.cells-help" }, WIDTH)
	local scroll = tab.add{ type = "scroll-pane", horizontal_scroll_policy = "never" }
	scroll.style.maximal_height = 9 * 40
	scroll.style.minimal_width = WIDTH
	scroll.add{ type = "table", name = "fork_me_cells", column_count = 2 }
end

--- Issue #514: the quality filter (it filters the Storage and the Crafting tab, as the search next to it does): a
--- comparator (issue #520: the game's >, <, =, ≥, ≤ and ≠) and a quality, "Any quality" or one of the game's visible
--- qualities with its icon (a drop-down: 2.1 has a choose-elem-button of qualities but no filter to leave out hidden
--- ones such as quality-unknown). Only when the game has more than one visible quality (not without the quality mod).
--- Returns whether it was added.
local function add_quality_filter(parent, st)
	local names = picker.qualities()
	if #names < 2 then return false end
	local q = type(st.quality) == "table" and st.quality or {}
	local cmps, cmp_index = {}
	local want = CMP_CAPTIONS[q.cmp] and q.cmp or "="                -- (issue #520: "=" is no longer the first)
	for i, c in ipairs(CMPS) do
		cmps[i] = CMP_CAPTIONS[c]
		if c == want then cmp_index = i end
	end
	local cmp = parent.add{ type = "drop-down", name = "fork_me_qcmp", items = cmps, selected_index = cmp_index,
		tooltip = { "fork-me-terminal.quality-cmp-tooltip" }, tags = G.act("term_qcmp") }
	cmp.style.width = 52
	local items, sel = { { "fork-me-terminal.quality-any" } }, 1
	for i, name in ipairs(names) do
		items[i + 1] = { "", "[quality=" .. name .. "] ", prototypes.quality[name].localised_name }
		if name == q.name then sel = i + 1 end
	end
	local dd = parent.add{ type = "drop-down", name = "fork_me_quality", items = items, selected_index = sel,
		tooltip = { "fork-me-terminal.quality-tooltip" }, tags = G.act("term_quality", { names = names }) }
	dd.style.width = 140
	return true
end

--- the row above the tabs: the search field and (issue #514) the quality filter
function M.build_top(content, st)
	local top = G.row(content)
	top.add{ type = "label", caption = { "fork-me-terminal.search" } }
	local search = top.add{ type = "textfield", name = "fork_me_search", text = st.filter or "", tags = G.act("term_search") }
	search.style.width = 200
	if add_quality_filter(top, st) then search.style.width = 150 end
	return top
end

--- Issue #229: the top of an ME Chest's window: its cell slot with the cell's fill, the priority, the input slot, the power
local function build_chest(content, entity)
	local row = G.row(content)
	row.add{ type = "label", caption = { "fork-me-terminal.chest-cell" } }
	row.add{ type = "sprite-button", name = "fork_me_chest_cell", style = "slot_button", tags = G.act("chest_cell") }
	row.add{ type = "label", name = "fork_me_chest_cell_line" }
	row.add{ type = "empty-widget" }.style.horizontally_stretchable = true
	row.add{ type = "label", caption = { "fork-me-gui.priority" }, tooltip = { "fork-me-gui.priority-tooltip" } }
	G.number_field(row, N.get_priority(entity), G.act("chest_priority"), 70, true).tooltip = { "fork-me-gui.priority-tooltip" }
	local input = G.row(content)
	input.add{ type = "label", caption = { "fork-me-terminal.chest-input" } }
	input.add{ type = "sprite-button", name = "fork_me_chest_input", style = "slot_button", tags = G.act("chest_input") }
	input.add{ type = "label", name = "fork_me_chest_power" }
	content.add{ type = "line" }
end

local function refresh_chest(st, frame, entity)
	local info = N.chest_info(entity)
	local cell_button = G.find(frame, "fork_me_chest_cell")
	if not (info and cell_button) then return end
	local c = info.cell
	local sig = c and N.drive_cell_sig(entity, 1) or "-"
	if st.chest_sig ~= sig then                       -- (the tooltip is set again only when it changes: an open one stays)
		st.chest_sig = sig
		cell_button.sprite = c and ("item/" .. c.name) or ""
		local tip = c and N.drive_cell_tooltip(entity, 1)
		cell_button.tooltip = tip and { "", tip, "\n", { "fork-me-terminal.chest-cell-tooltip" } }
			or { "fork-me-terminal.chest-cell-tooltip" }
	end
	G.find(frame, "fork_me_chest_cell_line").caption = c and { "fork-me-terminal.chest-cell-line", G.fmt(c.bytes),
		G.fmt(c.bytes_total), c.types, c.types_total } or { "fork-me-terminal.chest-cell-empty" }
	G.find(frame, "fork_me_chest_power").caption = info.network and { "fork-me-terminal.chest-power-network" }
		or info.own and { "fork-me-terminal.chest-power-own", G.fmt(info.energy / 1000), G.fmt(info.buffer / 1000) }
		or { "fork-me-terminal.chest-power-none" }
	local b = G.find(frame, "fork_me_chest_input")
	local i, f = info.input, info.fluid
	b.sprite = i and ("item/" .. i.name) or f and ("fluid/" .. f.name) or ""
	b.number = i and i.count or f and math.floor(f.amount) or nil
	local fp = f and prototypes.fluid[f.name]
	b.tooltip = i and { "fork-me-terminal.chest-input-waiting" }
		or f and { "fork-me-terminal.chest-input-fluid", G.fmt(f.amount), fp and fp.localised_name or f.name }
		or { "fork-me-terminal.chest-input-empty" }
end

--- `entity`: the terminal, or (issue #206) the access point a wireless terminal reaches the network through, or (issue
--- #229) an ME Chest
local function open(player, entity)
	if not (entity and entity.valid and (entity.name == "me-terminal" or N.kind_of(entity.name) == "access-point"
		or N.kind_of(entity.name) == "chest")) then return end
	local chest = N.kind_of(entity.name) == "chest"
	local _, content = G.open_window(player, "terminal", chest and { "entity-name.me-chest" } or { "fork-me-terminal.title" },
		{ unit = entity.unit_number })
	Names.ensure(player)                                          -- (issue #295: the names for the search)
	local p = prefs(player.index)                                  -- (issue #602: before a new state replaces the old one)
	local st = state()[player.index]
	if not (st and st.entity == entity) then
		st = { entity = entity, filter = "", amount = 1, tab = 1 }
		state()[player.index] = st
	end
	st.sort, st.kind = nil, nil                                    -- (issue #602: the player's, prefs; an older save's state)
	st.shown, st.craft_shown, st.jobs_shown, st.cells_shown, st.plan_shown, st.zero = nil, nil, nil, nil, nil, nil
	st.chest, st.chest_sig = chest or nil, nil
	if chest then build_chest(content, entity) end
	G.label(content, "", WIDTH, nil, "fork_me_net_line")
	if G.wireless_mode_button then G.wireless_mode_button(content, entity, "pattern") end   -- (issue #210: a wireless window)
	M.build_top(content, st)
	local tabs = content.add{ type = "tabbed-pane", name = "fork_me_tabs", tags = G.act("term_tab") }
	for _, name in ipairs(chest and CHEST_TABS or TABS) do
		local tab = tabs.add{ type = "tab", caption = { "fork-me-gui.tab-" .. name } }
		local flow = tabs.add{ type = "flow", name = "fork_me_tab_" .. name, direction = "vertical" }
		flow.style.vertical_spacing = 6
		tabs.add_tab(tab, flow)
	end
	build_storage(tabs.fork_me_tab_storage)
	if not chest then
		build_crafting(tabs.fork_me_tab_crafting, player)
		build_jobs(tabs.fork_me_tab_jobs)
		build_cells(tabs.fork_me_tab_cells)
	end
	tabs.selected_tab_index = chest and 1 or st.tab or 1
	M.sort_captions(content, p)
	if not chest then G.find(content, "fork_me_amount").text = tostring(st.amount or 1) end
	M.refresh(player)
end
M.open = open

local GRID_HINT = { "fork-me-net.grid-slot-hint" }     -- (issue #676: the clicks of an item slot, below its tooltip)

--- a slot button of the storage grid for entry `c` (at `index`, nil: at the end); issue #602: a row kept at 0 is greyed and
--- does nothing
function M.grid_slot(grid, c, index)
	if c.zero then
		local b = G.slot(grid, c.key, 0, nil, nil, nil, index)
		b.enabled = false
		return b
	end
	return G.slot(grid, c.key, c.count, G.act("term_take", { key = c.key }), c.special and "yellow_slot_button" or nil,
		c.key:sub(1, 6) ~= "fluid/" and GRID_HINT or nil, index)
end

local function refresh_storage(player, st, frame, net)
	local status, grid = G.find(frame, "fork_me_status"), G.find(frame, "fork_me_grid")
	--- issue #440: the view cells (none in the ME Chest's window)
	local view, vsig
	local vbox = G.find(frame, "fork_me_view")
	if vbox and st.entity and st.entity.valid and not st.chest then
		VC.draw(vbox, st.entity, player)
		view, vsig = VC.filter(VC.inventory(st.entity, player))
	elseif vbox then
		vbox.visible = false
	end
	local p = prefs(player.index)                                  -- (issue #602: the player's sort and kind)
	local sort, kind, desc = p.sort, p.kind, desc_of(p)
	local items = M.entries(net, st.filter, sort, kind, nil, player.index, view, vsig, st.quality, desc)
	local total = #items
	--- Issue #602: a row that this window showed and whose amount reached 0 in the network stays in its place, greyed, with 0
	--- (st.zero: key -> its place), until the window closes or what the list shows changes (sort, direction, kind, search,
	--- quality filter, view cells); it comes back as a row of its own when the network has the key again.
	local _, _, qid = quality_test(st.quality)
	local lid = sort .. "|" .. kind .. "|" .. tostring(desc) .. "|" .. st.filter .. "|" .. (qid or "") .. "|" .. (vsig or "")
	local shown = st.shown
	local zero = st.zero
	if type(shown) == "table" and shown.lid == lid then
		for i = 1, shown.n do
			local key = shown.keys[i]
			if shown.counts[i] > 0 and not net.items[key] then
				zero = zero or {}
				zero[key] = i
			end
		end
		for key in pairs(zero or {}) do
			if net.items[key] then zero[key] = nil end
		end
		if zero and not next(zero) then zero = nil end
	else
		zero = nil
	end
	st.zero = zero
	if zero then
		local places = {}
		for key, i in pairs(zero) do places[#places + 1] = { i, key } end
		table.sort(places, function(a, b) return a[1] < b[1] or (a[1] == b[1] and a[2] < b[2]) end)
		local list = {}
		for i, e in ipairs(items) do list[i] = e end                -- (a copy: the kept list stays as it is)
		for _, pl in ipairs(places) do
			local i = info_of(pl[2])
			table.insert(list, math.min(pl[1], #list + 1), { key = pl[2], name = i.name, count = 0, zero = true })
		end
		items = list
	end
	local n = math.min(#items, MAX_BUTTONS)
	--- issue #544: the second number of a slot (Factorio 2.1's secondary_number, above the stored amount): what the network's
	--- jobs are crafting of that key
	local crafting = autocraft.crafting_amounts(net)
	--- What the grid shows is kept in storage (every peer sets the same buttons) and compared entry by entry. Issue #50,
	--- lever 8: unchanged since the last refresh: nothing is set (open tooltips stay); a button whose entry has another
	--- amount gets the new number, one whose entry is another key (or turned into a row at 0 or back, issue #602) is made
	--- again in its place. A new list (issue #602: `lid`) or number of buttons (or a window of an older version, which kept a
	--- signature string) builds the grid anew.
	if type(shown) == "table" and shown.lid == lid and shown.n == n
		and (shown.total > MAX_BUTTONS) == (#items > MAX_BUTTONS) then
		local keys, counts = shown.keys, shown.counts
		local crafts = shown.crafts or {}
		shown.crafts = crafts
		local first
		for i = 1, n do
			local key = items[i].key
			if keys[i] ~= key or counts[i] ~= items[i].count or crafts[i] ~= crafting[key] then first = i break end
		end
		local children = first and grid.children
		if not first or #children == n then              -- (else the grid is not what was kept: built anew below)
			for i = first or n + 1, n do
				local c = items[i]
				local button = children[i]
				if keys[i] ~= c.key or (counts[i] == 0) ~= (c.count == 0) then
					button.destroy()
					button = M.grid_slot(grid, c, i)
					keys[i], counts[i], crafts[i] = c.key, c.count, nil
				elseif counts[i] ~= c.count then
					G.slot_amount(button, c.key, c.count)
					counts[i] = c.count
				end
				if crafts[i] ~= crafting[c.key] then
					button.secondary_number = crafting[c.key]
					crafts[i] = crafting[c.key]
				end
			end
			if total > MAX_BUTTONS and shown.real ~= total then
				status.caption = { "fork-me-terminal.too-many", MAX_BUTTONS, total }
			end
			shown.total, shown.real = #items, total
			return
		end
	end
	local keys, counts, crafts = {}, {}, {}
	for i = 1, n do keys[i], counts[i], crafts[i] = items[i].key, items[i].count, crafting[items[i].key] end
	st.shown = { lid = lid, n = n, keys = keys, counts = counts, crafts = crafts, total = #items, real = total }
	grid.clear()
	status.visible = false
	if #items == 0 then
		status.caption = { "fork-me-terminal.empty" }
		status.visible = true
	elseif total > MAX_BUTTONS then
		status.caption = { "fork-me-terminal.too-many", MAX_BUTTONS, total }
		status.visible = true
	end
	for i = 1, n do
		local button = M.grid_slot(grid, items[i])
		if crafts[i] then button.secondary_number = crafts[i] end
	end
end

local function refresh_crafting(st, frame, net, index)
	local total, free, _, slots = autocraft.cpu_summary(net)
	local keys, ignored = autocraft.craftable(net)
	G.find(frame, "fork_me_craft_info").caption = { "fork-me-craft.info", total, free, #keys, ignored.total or 0,
		autocraft.ignored_list(ignored), slots }
	local filter, lower = Names.search(st.filter)
	local names = filter ~= "" and Names.names_of(index) or nil      -- (issue #295: the names the player sees)
	local qcmp, qlevel = quality_test(st.quality)                  -- (issue #514)
	local crafting = autocraft.crafting_amounts(net)               -- (issue #544: the second number, what jobs craft of it)
	local shown, sig = {}, {}
	for _, key in pairs(keys) do
		local fluid = key:sub(1, 6) == "fluid/"
		local name = fluid and key:sub(7) or N.parse_key(key)
		if (filter == "" or key:find(filter, 1, true) or Names.matches(names, fluid and "fluid" or "item", name, filter, lower))
			and (not qcmp or quality_passes(info_of(key).level, qcmp, qlevel)) and #shown < MAX_CRAFT_BUTTONS then
			local d = autocraft.describe(key)
			if d then
				local count = d.fluid and N.count_key(net, key) or N.count(net, d.name, d.quality)   -- (issue #352: its quality)
				shown[#shown + 1] = { key = key, craft = key, count = count, crafting = crafting[key] }
				sig[#sig + 1] = key .. "=" .. count .. "+" .. (crafting[key] or 0)
			end
		end
	end
	sig = table.concat(sig, ",") .. "|" .. tostring(st.pick)
	if st.craft_shown ~= sig then
		st.craft_shown = sig
		local grid = G.find(frame, "fork_me_craft_grid")
		grid.clear()
		for _, c in ipairs(shown) do
			local button = G.slot(grid, c.key, c.count, G.act("term_pick", { key = c.craft }),
				c.craft == st.pick and "yellow_slot_button" or nil)
			if c.crafting then button.secondary_number = c.crafting end
		end
	end
	--- the picked resource: the plan preview
	local pick, name = G.find(frame, "fork_me_pick"), G.find(frame, "fork_me_pick_name")
	local plan_label, plan_grid, button = G.find(frame, "fork_me_plan"), G.find(frame, "fork_me_plan_grid"), G.find(frame, "fork_me_craft")
	local d = st.pick and autocraft.describe(st.pick)
	if not d then
		pick.sprite = ""
		name.caption = { "fork-me-gui.craft-pick" }
		plan_label.caption = ""
		plan_grid.visible = false
		G.find(frame, "fork_me_plan_cpus").visible = false
		button.enabled = false
		return
	end
	pick.sprite = d.sprite
	name.caption = d.localised_name
	local p = M.craft_preview(st.entity, st.pick, st.amount)
	button.enabled = p.ok
	--- issue #418 (AE2-Unofficial's "Merge"): the request joins a running job, automatically or on the CPU chosen
	local merges = false
	for _, c in ipairs(p.cpu_list or {}) do
		if c.merge and (st.cpu == nil or st.cpu == c.id) then merges = true end
	end
	if st.cpu and merges then
		for _, c in ipairs(p.cpu_list or {}) do if c.id == st.cpu and not c.merge then merges = false end end
	end
	button.caption = { merges and "fork-me-craft.merge" or "fork-me-craft.craft" }
	M.cpu_pick(G.find(frame, "fork_me_cpu_pick"), st, p)
	local psig = { tostring(p.ok), tostring(p.reason), p.runs, p.steps, tostring(p.bytes) }
	for _, c in ipairs(p.cpu_list or {}) do
		psig[#psig + 1] = c.kind .. c.id .. tostring(c.free) .. tostring(c.fits) .. tostring(c.allowed) .. (c.bytes or "")
			.. tostring(c.merge)
	end
	for k, n in pairs(p.reserve) do psig[#psig + 1] = "r" .. k .. "=" .. n end
	for k, n in pairs(p.missing) do psig[#psig + 1] = "m" .. k .. "=" .. n end
	psig = table.concat(psig, ",")
	if st.plan_shown == psig then return end
	st.plan_shown = psig
	if p.reason == "bad-amount" then plan_label.caption = { "fork-me-craft.bad-amount" }
	elseif p.reason == "too-many" then plan_label.caption = { "fork-me-craft.error-too-many", autocraft.MAX_TEXT }
	elseif p.reason == "no-cpu" then plan_label.caption = { "fork-me-craft.no-cpu" }
	elseif p.reason == "no-pattern" then plan_label.caption = { "fork-me-craft.error-no-pattern" }
	elseif p.reason == "cpu-too-small" or p.reason == "no-free-cpu" or p.reason == "cpu-not-allowed" then
		plan_label.caption = { "fork-me-craft.error-" .. p.reason, G.fmt(p.bytes), G.fmt(p.biggest or 0) }
	elseif p.reason == "missing" then
		local text = { "", { "fork-me-gui.plan-missing" } }
		if next(p.loops) then text[#text + 1] = { "fork-me-craft.plan-loop", autocraft.name_list(p.loops, 4) } end
		plan_label.caption = text
	elseif p.merge then plan_label.caption = { "", { "fork-me-gui.plan-ok", p.runs, p.steps }, " ",
		{ "fork-me-craft.plan-merge" } }                           -- (issue #418)
	else plan_label.caption = { "fork-me-gui.plan-ok", p.runs, p.steps } end
	M.plan_cpus(G.find(frame, "fork_me_plan_cpus"), p)
	plan_grid.clear()
	local function add(list, style, tip)
		local keys = {}
		for k in pairs(list) do keys[#keys + 1] = k end
		table.sort(keys)
		for _, k in ipairs(keys) do
			G.slot(plan_grid, k, list[k], nil, style, tip)
		end
	end
	add(p.missing, "red_slot_button", { "fork-me-gui.missing-tooltip" })
	add(p.reserve, nil, { "fork-me-gui.uses-tooltip" })
	plan_grid.visible = #plan_grid.children > 0
end

--- Issue #350: the CPU drop-down of the crafting tab: "Automatic" and the CPUs that can take the job now (big enough,
--- free, their mode takes a player's request); a chosen CPU that can no longer take it goes back to automatic
function M.cpu_pick(dd, st, p)
	if not dd then return end
	local ids, items = {}, { { "fork-me-craft.cpu-auto" } }
	if p.ok then
		for _, c in ipairs(p.cpu_list or {}) do
			if (c.fits and c.free and c.allowed) or c.merge then
				ids[#ids + 1] = c.id
				--- (issue #418: a busy CPU whose job crafts the item: the request joins its job)
				items[#items + 1] = c.merge and { "fork-me-craft.cpu-merge", M.cpu_name(c) } or M.cpu_name(c)
			end
		end
	end
	local sel = 1
	for i, id in ipairs(ids) do if id == st.cpu then sel = i + 1 end end
	if sel == 1 then st.cpu = nil end
	local sig = table.concat(ids, ",")
	if dd.tags.sig ~= sig then
		dd.items = items
		local tags = dd.tags
		tags.ids, tags.sig = ids, sig
		dd.tags = tags
	end
	if dd.selected_index ~= sel then dd.selected_index = sel end
	dd.enabled = #ids > 0
end

--- the name of a CPU of autocraft.cpu_list: "Crafting CPU 3 (2x3, 5k, 2 co-processors)"
function M.cpu_name(c)
	return { "fork-me-craft.cpu-name", c.id, c.width, c.height, G.fmt(c.bytes), c.coprocessors }
end

--- Issue #6: the line under the plan: the bytes the job needs and the CPUs of the network (free ones that fit, busy
--- ones that fit, those that are too small)
function M.plan_cpus(label, p)
	if not (p.bytes and p.reason ~= "missing" and p.reason ~= "no-pattern" and p.reason ~= "bad-amount" and p.cpu_list and #p.cpu_list > 0) then
		label.visible = false
		return
	end
	local groups = { free = { "" }, busy = { "" }, small = { "" } }
	local n = { free = 0, busy = 0, small = 0 }
	for _, c in ipairs(p.cpu_list) do
		local which = not c.fits and "small" or c.free and "free" or "busy"
		n[which] = n[which] + 1
		if n[which] <= 4 then
			local list = groups[which]
			if n[which] > 1 then list[#list + 1] = ", " end
			list[#list + 1] = M.cpu_name(c)
		elseif n[which] == 5 then
			groups[which][#groups[which] + 1] = ", ..."
		end
	end
	local text = { "", { "fork-me-craft.plan-bytes", G.fmt(p.bytes) } }
	for _, which in ipairs({ "free", "busy", "small" }) do
		if n[which] > 0 then text[#text + 1] = { "fork-me-craft.plan-cpus-" .. which, groups[which] } end
	end
	label.caption = text
	label.visible = true
end

local function status_text(j)
	if j.status == "running" then
		return j.wait and { "fork-me-craft.wait-" .. j.wait } or { "fork-me-craft.status-running" }
	elseif j.status == "failed" then
		return { "fork-me-craft.status-failed", j.reason or "" }
	elseif j.status == "queued" and j.wait == "cpu-bytes" and j.bytes then
		return { "fork-me-craft.status-queued-bytes", G.fmt(j.bytes) }
	end
	return { "fork-me-craft.status-" .. j.status }
end
M.status_text = status_text

--- a job list (terminal jobs tab, CPU window): icon, amount and name, progress, status, cancel
function M.job_rows(t, jobs)
	t.clear()
	for _, j in ipairs(jobs) do
		local d = autocraft.describe(j.item)
		local button = G.slot(t, j.item, j.amount)
		--- issue #544: the second number is what is done of the amount (its share of the runs)
		if j.total > 0 and j.done > 0 then button.secondary_number = math.floor(j.amount * math.min(j.done, j.total) / j.total) end
		local name = t.add{ type = "label", caption = { "", G.fmt(j.amount), " ", d and d.localised_name or j.item } }
		name.style.minimal_width = 140
		local bar = t.add{ type = "progressbar", value = j.total > 0 and j.done / j.total or 0,
			tooltip = { "fork-me-gui.progress", j.done, j.total } }
		bar.style.width = 90
		local status = G.label(t, status_text(j), 160)
		status.style.minimal_width = 160
		if j.active then
			t.add{ type = "button", caption = { "fork-me-craft.cancel" }, style = "red_button", tags = G.act("job_cancel", { id = j.id }) }
		else
			t.add{ type = "empty-widget" }
		end
	end
end

local function refresh_jobs(st, frame, net)
	local jobs = autocraft.jobs(net)
	local total, free = autocraft.cpu_summary(net)
	G.find(frame, "fork_me_jobs_info").caption = #jobs == 0 and { "fork-me-gui.no-jobs", total, free }
		or { "fork-me-gui.jobs-info", #jobs, total, free }
	local sig = {}
	for i, j in ipairs(jobs) do sig[i] = j.id .. ":" .. j.status .. ":" .. tostring(j.wait) .. ":" .. j.done .. "/" .. j.total end
	sig = table.concat(sig, ",")
	if st.jobs_shown == sig then return end
	st.jobs_shown = sig
	M.job_rows(G.find(frame, "fork_me_jobs"), jobs)
end

local function refresh_cells(st, frame, net)
	local drives = N.drives_of(net, true)
	local sig = {}
	for _, d in ipairs(drives) do
		sig[#sig + 1] = d.unit .. "p" .. d.priority
		for slot = 1, 10 do
			local c = d.cells[slot]
			sig[#sig + 1] = c and N.drive_cell_sig(d.entity, slot) or "-"   -- issue #147: what the tooltip shows
		end
	end
	sig = table.concat(sig, ",")
	if st.cells_shown == sig then return end
	st.cells_shown = sig
	local t = G.find(frame, "fork_me_cells")
	t.clear()
	if #drives == 0 then
		t.add{ type = "label", caption = { "fork-me-gui.cells-none" } }
		t.add{ type = "empty-widget" }
		return
	end
	for _, d in ipairs(drives) do
		local head = t.add{ type = "flow", direction = "vertical" }
		head.add{ type = "sprite-button", sprite = "item/me-drive", style = "slot_button",
			tooltip = { "fork-me-gui.open-drive" }, tags = G.act("term_drive", { drive = d.unit }) }
		head.add{ type = "label", caption = { "fork-me-gui.priority-short", d.priority } }
		local row = t.add{ type = "table", column_count = COLUMNS, style = "filter_slot_table" }
		for slot = 1, 10 do
			local c = d.cells[slot]
			if c then
				local pct = c.bytes_total > 0 and math.floor(100 * c.bytes / c.bytes_total) or 0
				row.add{ type = "sprite-button", sprite = "item/" .. c.name, number = pct,
					style = #c.partition > 0 and "yellow_slot_button" or "slot_button", tooltip = N.drive_cell_tooltip(d.entity, slot),
					tags = G.act("term_cell", { drive = d.unit, slot = slot }) }
			else
				row.add{ type = "sprite-button", style = "slot_button", enabled = false }
			end
		end
	end
end

function M.refresh(player, frame)
	frame = frame or G.window_of(player)
	local st = state()[player.index]
	if not (frame and st) then return false end
	local entity = st.entity
	if not (entity and entity.valid and G.reachable(player, entity)) then return false end    -- (issue #206: or wireless)
	local net_line, tabs = G.find(frame, "fork_me_net_line"), G.find(frame, "fork_me_tabs")
	if not (net_line and tabs) then return false end                    -- built by an older version
	if st.chest then refresh_chest(st, frame, entity) end
	local net, why = network(entity)
	if not net then
		net_line.caption = { "fork-me-net.status-" .. why }
		G.find(frame, "fork_me_grid").clear()
		st.shown, st.craft_shown, st.jobs_shown, st.cells_shown, st.plan_shown = nil, nil, nil, nil, nil
		return true
	end
	if st.chest then
		net_line.caption = { "fork-me-net.status-ok" }
		refresh_storage(player, st, frame, net)
		return true
	end
	net_line.caption = status_line(net)
	local tab = TABS[tabs.selected_tab_index or 1]
	st.tab = tabs.selected_tab_index
	if tab == "storage" then refresh_storage(player, st, frame, net)
	elseif tab == "crafting" then refresh_crafting(st, frame, net, player.index)
	elseif tab == "jobs" then refresh_jobs(st, frame, net)
	else refresh_cells(st, frame, net) end
	return true
end

--- issue #28: shift + click in the inventory pane stores the stack, control + click every stack of that item
G.window("terminal", { open = open, refresh = function(player, frame) return M.refresh(player, frame) end,
	entities = { "me-terminal", "chest" },
	--- issue #835: an ME Chest's pane names its cell slot
	hint = function(entity)
		if entity and entity.valid and N.kind_of(entity.name) == "chest" then return { "fork-me-terminal.chest-store-help" } end
		return { "fork-me-gui.store-help" }
	end,
	shift = function(entity, stack, inv)
		--- issue #835: a storage cell into an ME Chest's empty cell slot, as AE2's ME Chest does (the slot's own click needs the
		--- hand, which remote view and a space platform do not have); with the slot taken it is stored like any stack
		if N.kind_of(entity.name) == "chest" and N.cell_spec(stack.name) then
			local info = N.chest_info(entity)
			if info and not info.cell then
				local _, why = N.insert_cell(entity, stack, 1)
				return why
			end
		end
		if stack.name == VC.NAME and VC.inventory(entity, inv and inv.valid and inv.player_owner or nil) then   -- (issue #440)
			return VC.shift_in(entity, stack, inv)
		end
		local n, why = M.store_stack(entity, stack)
		if not n then return why end
		if n == 0 then return "no-storage" end
		return nil
	end,
	control = function(entity, stack, inv)
		local n, why = M.store_inventory_item(inv, entity, stack.name, stack.quality.name, true)
		if not n then return why end
		if n == 0 then return "no-storage" end
		return nil
	end,
	--- issue #440: the view cell slots
	click = function(entity, slot, cursor, inv, shift) return VC.click(entity, slot, cursor, inv, shift) end,
	message = function(why)
		if why == "not-here" or why == "full" or why == "inventory-full" then return { "fork-me-gui.refused-" .. why } end
		return G.net_message(why)
	end })

--------------------------------------------------------------------------------
--- actions
--------------------------------------------------------------------------------

local function st_of(player) return state()[player.index] end

--- issue #602: the rows kept at 0 are the open window's only
G.close_hooks[#G.close_hooks + 1] = function(player)
	local st = state()[player.index]
	if st then st.zero = nil end
end

--- issue #295: a player's names arrived: an open window searches by them
Names.on_done[#Names.on_done + 1] = function(player)
	if G.window_of(player) then G.refresh_one(player) end
end

G.on("term_search", function(event, player, el)
	if event.name ~= defines.events.on_gui_text_changed then return end
	local st = st_of(player)
	if not st then return end
	st.filter = el.text
	M.refresh(player)
end)

G.on("term_tab", function(event, player)
	if event.name ~= defines.events.on_gui_selected_tab_changed then return end
	M.refresh(player)
end)

G.on("term_sort", function(event, player, el)
	local st = st_of(player)
	if not st then return end
	local p = prefs(player.index)                                  -- (issue #602: the player's, for every terminal window)
	p.sort = SORTS[p.sort] or "count"
	if p.sort == "quality" and #picker.qualities() < 2 then p.sort = SORTS.quality end   -- (issue #514: a game without qualities)
	M.sort_captions(G.window_of(player) or el.parent, p)
	M.refresh(player)
end)

--- issue #602: the direction of the player's sort
G.on("term_sort_dir", function(event, player, el)
	local st = st_of(player)
	if not st then return end
	local p = prefs(player.index)
	p.desc[p.sort] = not desc_of(p)
	M.sort_captions(G.window_of(player) or el.parent, p)
	M.refresh(player)
end)

--- issue #514: the quality filter's comparator or quality (nil: the other one as it was); "=" and any quality is no filter
--- (nil, as before it)
local function set_quality(player, cmp, name)
	local st = st_of(player)
	if not st then return end
	local q = type(st.quality) == "table" and st.quality or {}
	if cmp then name = q.name else cmp = q.cmp or "=" end
	st.quality = (cmp ~= "=" or name) and { cmp = cmp, name = name } or nil
	M.refresh(player)
end

G.on("term_qcmp", function(event, player, el)
	if event.name ~= defines.events.on_gui_selection_state_changed then return end
	set_quality(player, CMPS[el.selected_index] or "=")
end)

G.on("term_quality", function(event, player, el)
	if event.name ~= defines.events.on_gui_selection_state_changed then return end
	set_quality(player, nil, el.tags.names and el.tags.names[el.selected_index - 1])
end)

--- Issue #804: one step of the game's "Increase quality" / "Decrease quality" key in the quality drop-down `dd` of the
--- window (entry 1 is "Any quality", then the qualities, lowest first): up for a positive `delta`, down for a negative
--- one; it stops at both ends, as the picker's row does (picker.cycle_quality). Only with an empty cursor
--- (`cursor_empty`): the keys are not taken from the game, which changes the quality of what the cursor holds, and
--- one notch must not change that and the filter. Returns the new index (the drop-down shows it), nil when nothing
--- changed.
function M.step_quality_filter(dd, delta, cursor_empty)
	if not (cursor_empty and dd) then return nil end
	local n = #(dd.tags.names or {}) + 1
	local step = delta > 0 and 1 or delta < 0 and -1 or 0
	local at = dd.selected_index or 1
	local to = math.max(1, math.min(n, at + step))
	if to == at then return nil end
	dd.selected_index = to                                        -- (set by a script: no selection event)
	return to
end

--- the quality keys with no picker shown (scripts/fork-me-picker.lua has the events): the open terminal window's filter
picker.on_quality_key = function(player, delta)
	if not st_of(player) then return end
	local window = G.window_of(player)
	local dd = window and window.valid and G.find(window, "fork_me_quality")
	if not (dd and dd.valid) then return end
	local to = M.step_quality_filter(dd, delta, player.is_cursor_empty())
	if to then set_quality(player, nil, dd.tags.names and dd.tags.names[to - 1]) end
end

G.on("term_kind", function(event, player, el)
	local st = st_of(player)
	if not st then return end
	local p = prefs(player.index)                                  -- (issue #602: the player's, for every terminal window)
	p.kind = KINDS[p.kind] or "all"
	el.caption = { "fork-me-gui.kind-" .. p.kind }
	M.refresh(player)
end)

G.on("term_store", function(event, player)
	local st = st_of(player)
	if not st then return end
	local _, why = M.store_cursor(player, st.entity)
	report(player, why)
	M.refresh(player)
end)

--- Issue #67: what the network takes out of a chest behind a storage bus may come back within a few ticks (the bus reads
--- the chest again REREAD ticks after the take, scripts/fork-me-storagebus.lua), but the window is refreshed every 60 ticks.
--- So a take schedules one more refresh of the taker's window FOLLOW_TICKS later; a second take in the meantime changes
--- nothing (at most one per player in that time). The table is state (saved): every peer refreshes the same tick.
local FOLLOW_TICKS = 10

local function follow_up(player)
	local f = storage.fork_me_follow
	if not f then
		f = {}
		storage.fork_me_follow = f
	end
	if not f[player.index] then f[player.index] = game.tick + FOLLOW_TICKS end
end

--- every tick (control.lua): the refreshes that are due; one comparison while none is pending
function M.on_tick(tick)
	local f = storage.fork_me_follow
	if not f or next(f) == nil then return end
	for index, due in pairs(f) do
		if due <= tick then
			f[index] = nil
			local player = game.get_player(index)
			if player and player.connected then G.refresh_one(player) end
		end
	end
end

G.on("term_take", function(event, player, el)
	local st = st_of(player)
	if not (st and event.name == defines.events.on_gui_click) then return end
	local right = event.button == defines.mouse_button_type.right
	local mode = event.control and (right and "half" or "all") or event.shift and "inventory" or right and "one" or "stack"
	local n, why, moved = M.take(player, st.entity, el.tags.key, mode)
	report(player, why)
	if (mode == "all" or mode == "half") and n and n > 0 then           -- (issue #676: the flying text names the count)
		player.create_local_flying_text{ text = { "fork-me-gui.moved-count", G.fmt(n) }, create_at_cursor = true }
	elseif moved then G.moved_text(player) end
	M.refresh(player)
	follow_up(player)
end)

--- issue #229: the ME Chest's cell slot (as a drive's slot), its priority and its input slot
G.on("chest_cell", function(event, player)
	if event.name ~= defines.events.on_gui_click then return end
	local st = st_of(player)
	local e = st and st.entity
	if not (e and e.valid) then return end
	local cursor, inv, remote = G.hand(player)
	local why, out = N.drive_click(cursor, inv, e, 1, event.shift or remote)
	report(player, why)
	if remote and out then G.moved_text(player) end
	M.refresh(player)
end)

G.on("chest_priority", function(event, player, el)
	if event.name ~= defines.events.on_gui_text_changed and event.name ~= defines.events.on_gui_confirmed then return end
	local st = st_of(player)
	if st and st.entity and st.entity.valid then N.set_priority(st.entity, tonumber(el.text) or 0) end
end)

G.on("chest_input", function(event, player)
	if event.name ~= defines.events.on_gui_click then return end
	local st = st_of(player)
	local e = st and st.entity
	if not (e and e.valid) then return end
	local cursor, inv, remote = G.hand(player)
	local to_hand = not (event.shift or remote) and cursor and not cursor.valid_for_read
	local target = to_hand and cursor or inv
	if not target then report(player, "no-inventory") return end
	local info = N.chest_info(e)
	if info and info.input and not N.chest_take_input(e, target) then report(player, "inventory-full") end
	M.refresh(player)
end)

G.on("term_pick", function(event, player, el)
	local st = st_of(player)
	if not st then return end
	st.pick = el.tags.key
	M.refresh(player)
end)

G.on("term_amount", function(event, player, el)
	local st = st_of(player)
	if not st then return end
	st.amount = math.max(0, math.floor(tonumber(el.text) or 0))
	M.refresh(player)
end)

G.on("term_craft", function(event, player)
	local st = st_of(player)
	if not (st and st.pick) then return end
	local d = autocraft.describe(st.pick)
	if not d then return end
	local id, why, plan = M.start_craft(st.entity, st.pick, st.amount, st.cpu)
	if id then
		player.print({ d.fluid and "fork-me-craft.started-fluid" or "fork-me-craft.started", st.amount, d.localised_name })
		st.jobs_shown = nil
	elseif why == "missing" then
		player.print({ "fork-me-craft.plan-missing", autocraft.item_list(plan.missing, 8) })
	elseif why == "cpu-too-small" or why == "no-free-cpu" or why == "cpu-not-allowed" then
		player.print({ "fork-me-craft.error-" .. why, G.fmt(plan.bytes), G.fmt(plan.biggest or 0) })
	else
		player.print({ "fork-me-craft.error-" .. why, autocraft.MAX_TEXT })     -- (issue #750: "too-many" names the limit)
	end
	M.refresh(player)
end)

--- issue #350: the CPU drop-down of the crafting tab
G.on("term_cpu", function(event, player, el)
	if event.name ~= defines.events.on_gui_selection_state_changed then return end
	local st = st_of(player)
	if not st then return end
	st.cpu = el.tags.ids and el.tags.ids[el.selected_index - 1] or nil
	M.refresh(player)
end)

--- also the CPU window's cancel button
G.on("job_cancel", function(event, player, el)
	M.cancel_job(el.tags.id)
	local st = st_of(player)
	if st then st.jobs_shown = nil end
	G.refresh_one(player)
end)

G.on("term_drive", function(event, player, el)
	local st = st_of(player)
	local drive = G.entity_by_unit(el.tags.drive)
	if st and st.entity and st.entity.valid and drive and drive.valid then G.open("drive", player, drive, { via = st.entity.unit_number }) end
end)

G.on("term_cell", function(event, player, el)
	local st = st_of(player)
	local drive = G.entity_by_unit(el.tags.drive)
	if st and st.entity and st.entity.valid and drive and drive.valid then G.open("cell", player, drive, { slot = el.tags.slot, via = st.entity.unit_number }) end
end)

remote.add_interface("gregtorio-me-terminal", {
	--- issue #751 (tests): the rows of the Crafting tab's grid on a screen of `height` pixels at UI scale `scale`
	craft_rows = function(height, scale)
		return M.craft_rows({ display_resolution = { width = 1920, height = height }, display_scale = scale })
	end,
	--- the lookup of the ME windows (their entity by unit number)
	entity_by_unit = function(unit) return G.entity_by_unit(unit) end,
	withdraw = function(terminal, target, name, quality, count) return M.withdraw(terminal, target, name, quality or "normal", count) end,
	store_stack = function(terminal, stack) return M.store_stack(terminal, stack) end,
	--- what the grid buttons do, for a cursor stack and a main inventory: mode "stack", "one", "inventory", "all" or "half"
	take = function(cursor, inventory, terminal, key, mode) return M.take_to(cursor, inventory, terminal, key, mode) end,
	--- the "Store item in hand" button and a click on the grid with something in the cursor
	store_cursor = function(cursor, terminal) return M.store_stack(terminal, cursor) end,
	--- a click on an item of the inventory row
	store_inventory_item = function(inventory, terminal, name, quality, all)
		return M.store_inventory_item(inventory, terminal, name, quality, all)
	end,
	--- the grid's entries for a search text, a sort ("count", "name" or, issue #514, "quality") and a kind ("all", "items",
	--- "fluids"). `fresh` (tests, the benchmark): made from nothing, as at a first refresh, and not kept
	--- (issue #440: `views`, the view cells of the window of `terminal` count, as the window's list; `player` for a wireless one)
	--- Issue #514: `quality`, the quality filter { cmp = ">", "<", "=", ">=", "<=" or "!=" (issue #520), name = a quality }
	--- (nil: any quality); the last argument, so the calls from before it stay as they were. Issue #602: the sorts "mod" and
	--- "tier", and `desc` the direction (nil: the sort's own)
	entries = function(terminal, filter, sort, kind, fresh, index, views, player, quality, desc)
		local net = network(terminal)
		local view, vsig
		if views then view, vsig = VC.filter(VC.inventory(terminal, player)) end
		return net and M.entries(net, filter, sort, kind, fresh, index, view, vsig, quality, desc) or {}
	end,
	--- issue #602: the player's sort preference { sort, kind, desc = the direction now }
	prefs = function(index)
		local p = prefs(index)
		return { sort = p.sort, kind = p.kind, desc = desc_of(p) }
	end,
	--- issue #602: the tier and the mod of an item or fluid (scripts/fork-me-sortkeys.lua)
	sort_keys = function(fluid, name) return { tier = SK.tier_of(fluid, name), mod = SK.mod_of(fluid, name) } end,
	rebuild_tiers = function() SK.rebuild() end,
	--- issue #50, lever 8: { kept, resorted, sorted } since the load: lists given back unchanged, made from the last one, sorted
	--- with table.sort after too many moves
	entries_stats = function() return { kept = list_stats.kept, resorted = list_stats.resorted, sorted = list_stats.sorted } end,
	--- nil when the terminal works, else the reason
	problem = function(terminal) return problem(terminal) end,
	--- the crafting tab: preview and the Craft button; the jobs tab; the cells tab
	craft_preview = function(terminal, key, amount) return M.craft_preview(terminal, key, amount) end,
	start_craft = function(terminal, key, amount, cpu) return M.start_craft(terminal, key, amount, cpu) end,
	cancel_job = function(id) return M.cancel_job(id) end,
	jobs = function(terminal) return M.jobs(terminal) end,
	cells = function(terminal)
		local out = {}
		for _, d in ipairs(M.cells(terminal)) do out[#out + 1] = { unit = d.unit, priority = d.priority, cells = d.cells } end
		return out
	end,
	--- whether a click on an ME block opens its window for a cursor stack and the cursor's other flags
	--- (fork-me-gui.lua cursor_flags: blueprint, record, ghost, wire, damaged); returns the answer and the reason
	click_opens = function(stack, flags) return G.click_opens(stack, flags) end,
	--- open the terminal window for a player (the GUI is built and refreshed: catches errors in the window code)
	open = function(player, terminal) open(player, terminal) return G.window_of(player) ~= nil end,
	--- the tabs of the terminal window, in order (issue #130: four, the Patterns tab is the ME Pattern Terminal now)
	tabs = function() return { table.unpack(TABS) } end,
	--- select a tab of the open terminal and refresh it; false when it has no such tab
	show_tab = function(player, index)
		local frame = G.window_of(player)
		local tabs = frame and G.find(frame, "fork_me_tabs")
		if not tabs or index < 1 or index > #TABS then return false end
		tabs.selected_tab_index = index
		return M.refresh(player)
	end,
	--- pick a craftable resource and an amount as the crafting tab does
	pick = function(player, key, amount)
		local st = st_of(player)
		if not st then return false end
		st.pick, st.amount = key, amount or st.amount
		return M.refresh(player)
	end,
})

--------------------------------------------------------------------------------
--- events (every GUI event of the mod goes through here)
--------------------------------------------------------------------------------

--- Every open ME window is closed: a window built by an older version may lack elements the current refresh
--- expects (the player simply opens it again).
function M.on_configuration_changed()
	state()
	for index in pairs(storage.fork_me_terminal) do
		if not game.get_player(index) then storage.fork_me_terminal[index] = nil end
	end
	for index in pairs(storage.fork_me_term_prefs or {}) do                     -- (issue #602)
		if not game.get_player(index) then storage.fork_me_term_prefs[index] = nil end
	end
	G.close_all()
	Ghost.on_configuration_changed()                        -- (issue #659: the stand-ins of the ghosts' windows)
	storage.fork_me_gui_bypass = nil
	SK.rebuild()                                            -- (issue #602: the prototypes can have changed)
end

--- on_init of the mod (control.lua, after the hand-over of an older Gregtorio Continued's state, if any)
function M.on_init()
	state()
	N.rebuild()
	SK.rebuild()                                            -- (issue #602: the tiers to sort by)
end

--- the "open GUI" key (linked to the game's own): a cell in the cursor goes into a drive, an encoded pattern into a
--- pattern provider, else the entity's ME window opens (blocks without a vanilla window: drive, buses, provider,
--- controller). Nothing happens with a tool in the cursor (blueprint, planner, copy-paste, wire, ghost, an item
--- being built): the game uses the tool, as it does on a chest (G.click_opens).
script.on_event("fork-me-terminal-open", function(event)
	local player = game.get_player(event.player_index)
	if not (player and player.selected) then return end
	local e = player.selected
	G.clear_bypass(player)
	if not G.click_opens(player.cursor_stack, G.cursor_flags(player, e)) then return end
	for _, hook in ipairs(G.open_key_hooks) do                          -- (issue #207: a wireless terminal is linked)
		if hook(player, e) then return end
	end
	if N.quick_insert(player, e) then return end
	if autocraft.quick_insert(player, e) then return end
	G.open_entity(player, e)
end)

--- entities with a vanilla window (terminal, CPU and maintainer lamps, combinator, tank, container): the ME
--- window replaces it
script.on_event(defines.events.on_gui_opened, function(event)
	if event.gui_type == defines.gui_type.entity and event.entity and event.entity.valid then
		G.open_entity(game.get_player(event.player_index), event.entity)
	end
end)

script.on_event(defines.events.on_gui_closed, function(event)
	G.on_closed(event)
	Conn.on_gui_closed(event)                                -- (issue #412: a circuit connector's lamp window)
	IO.fluid_entity_changed(event.entity)                    -- (issue #420: a machine's recipe may give it a fluid box)
	local player = game.get_player(event.player_index)
	if player then Ghost.settle(player) end                  -- (issue #659: a ghost's window closed)
end)

--- issue #542: shift + click and control + click in the inventory element of an ME window (the game draws its slots and
--- moves stacks between them and the hand itself)
script.on_event(defines.events.on_gui_inventory_action, function(event)
	G.on_inventory_action(event)
end)

--- issue #754: the fluid slot under the mouse (the slots G.slot makes for a fluid raise these), and the pipette key;
--- issue #768: an item slot the same way (its item and quality are its elem_tooltip's)
script.on_event({ defines.events.on_gui_hover, defines.events.on_gui_leave }, function(event)
	local el = event.element
	if not (el and el.valid) then return end
	local key = el.tags and el.tags.fork_me_fluid
	if not key then
		local tip = el.type == "sprite-button" and el.elem_tooltip or nil
		if tip and (tip.type == "item" or tip.type == "item-with-quality") and tip.name then
			local q = tip.quality
			key = (q and q ~= "normal") and (tip.name .. "@" .. q) or tip.name
		end
	end
	if not key then return end
	G.hover_fluid(event.player_index, event.name == defines.events.on_gui_hover and key or nil, el)
end)

script.on_event("fork-me-pipette", function(event)
	local player = game.get_player(event.player_index)
	if player then G.pipette(player) end
end)

script.on_event(defines.events.on_player_left_game, function(event)
	local player = game.get_player(event.player_index)
	G.on_left(player)
	if player then Ghost.settle(player) end                  -- (issue #659)
	if N.highlight then N.highlight.clear(event.player_index) end   -- (issue #699)
end)

script.on_event({ defines.events.on_gui_click, defines.events.on_gui_text_changed, defines.events.on_gui_elem_changed,
	defines.events.on_gui_confirmed, defines.events.on_gui_checked_state_changed,
	defines.events.on_gui_switch_state_changed, defines.events.on_gui_selection_state_changed,
	defines.events.on_gui_selected_tab_changed, defines.events.on_gui_value_changed }, function(event)
	if G.dispatch(event) then
		local player = game.get_player(event.player_index)
		if player then Ghost.settle(player) end              -- (issue #659: the settings of a ghost's window into its tags)
	end
end)

local function refresh()
	N.slow_step()
	G.refresh_all()
end
script.on_nth_tick(REFRESH_TICKS, function() Sched.metered(refresh) end)

script.on_event(defines.events.on_player_removed, function(event)
	state()[event.player_index] = nil
	if storage.fork_me_pterm_ui then storage.fork_me_pterm_ui[event.player_index] = nil end      -- (the ME Pattern Terminal's editor)
	if storage.fork_me_iterm_ui then storage.fork_me_iterm_ui[event.player_index] = nil end      -- (issue #336: the Interface Terminal's)
	G.forget_player(event.player_index)                                                          -- (issue #179: parked items, buffer)
	G.forget_held(event.player_index)                                                            -- (issue #754: the held fluid)
	local w = storage.fork_me_wireless                                                           -- (the wireless link and mode)
	if w and w.players then w.players[event.player_index] = nil end
	Names.forget(event.player_index)                                                             -- (issue #295: the names)
	VC.forget_player(event.player_index)                                                         -- (issue #440: wireless view cells)
	if N.highlight then N.highlight.clear(event.player_index) end                                -- (issue #699: the highlight)
	picker.forget_player(event.player_index)                                                     -- (issue #800: the picker's last group)
end)

return M
