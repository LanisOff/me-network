--------------------------------------------------------------------------------
--- FORK AE2: THE WINDOWS OF THE ME BLOCKS (issue #68, step R3; docs/AE2.md, docs/ME-REWORK.md "GUIs (R3)")
--- One window per block, in the style of scripts/fork-me-gui.lua, opened by a click on the block (the vanilla
--- window of lamps, combinators, tanks and containers is replaced; blocks without one open on the open key):
---   * ME Drive: the ten cell slots with fill bars, the drive's priority; click a slot to put a cell in or take
---     it out, right click a cell for its cell window.
---   * Storage cell (from the drive window or the terminal's cells tab): contents, bytes and types, the
---     partition (the items or fluids the cell is restricted to; a blacklist with an Inverter Card), "Clear" and "From
---     contents", the cell's upgrade cards (shown only: they go in and out in the ME Cell Workbench, issue #17).
---   * ME Cell Workbench (issue #17): the cell slot and its card slots, the cell's partition, "From contents", "Clear"
---     and the copy mode; issue #28: the player's inventory beside it (shift + click: a cell into the cell slot, a card
---     into a card slot).
---   * ME Controller: network state, members, drives, cells, bytes and types, power.
---   * ME Pattern Provider (issue #80): the 9 pattern slots (click with an encoded pattern in hand to put it in,
---     click a pattern to take it out), the status of each pattern (usable by how many machines, or why not), the
---     machines and chests next to it, the priority.
---   * ME Crafting CPU (issue #6: a multiblock of crafting blocks): its blocks, bytes, co-processors, its job.
---   * ME Level Maintainer: item or fluid, amount, batch, status (issue #639: the circuit options and the conditions are in the
---     circuit and logistic network panel right of the window).
---   * ME Circuit Interface: 20 filters, output on/off, status.
---   * ME Interface: 9 config rows (an item or a fluid and its amount), the four fluid sides (import, off or a fluid
---     row; what each side's tank holds), the container's content, "Open inventory"; its priority (issue #17).
---   * ME Import/Export Bus: 9 filters (items and fluids), status, the entity it faces and what of it the bus uses.
---   * ME Storage Bus: mode (read and write, read only, write only), priority, 18 filters (items and fluids; 9 more per
---     Capacity Card), what it shows (items, or the fluid, amount and temperature of a tank's segment), status, the
---     entity it faces; issue #17: its 5 card slots (issue #28: the player's inventory beside them, shift + click puts a
---     card in), the cards it waits for, "filter on extract", "From contents" and "Clear", and a red warning with an Overflow Destruction Card.
--- (issue #3: the windows of the ME Fluid Interface and the ME Fluid Storage Bus are gone with those blocks)
--- Every window shows plain data from a `*_data` function and changes things through functions of the
--- block's module (or the small `set_*` helpers here); the runtime test calls the same functions
--- (remote interface "gregtorio-me-gui"). Nothing is kept in storage: what a window shows lives in its tags.
--------------------------------------------------------------------------------

local N = require("scripts.fork-me-network")
local G = require("scripts.fork-me-gui")
local autocraft = require("scripts.fork-me-autocraft")
local patterns = require("scripts.fork-me-patterns")
local circuit = require("scripts.fork-me-circuit")
local io = require("scripts.fork-me-io")
local sbus = require("scripts.fork-me-storagebus")
local bench = require("scripts.fork-me-workbench")
local ioport = require("scripts.fork-me-ioport")          -- (issue #386)
local lif = require("scripts.fork-me-logistic-interface")   -- (issue #531)
local qbridge = require("scripts.fork-me-qbridge")        -- (issue #385)
qbridge.p2p = require("scripts.fork-me-p2p")              -- (issue #629; a field: the main chunk is near Lua's 200 locals)
local picker = require("scripts.fork-me-picker")
local Names = require("scripts.fork-me-names")
local terminal = require("scripts.fork-me-terminal")
local Conn = require("scripts.fork-me-connector")         -- (issue #412)

local M = {}

G.kind_of = N.kind_of

local refresh_side               -- (issue #639: the circuit and logistic network panel right of a block's window)

local WIDTH = 400

--- the entity of the player's open window, and the frame
local function window_entity(player)
	local frame = G.window_of(player)
	if not frame then return nil end
	return G.entity_of(player, frame), frame
end

--- rebuild the child `name` of `frame` when `sig` changed since the last build
local function rebuild(frame, name, sig, build)
	local box = G.find(frame, name)
	if not box then return end
	if box.tags.sig == sig then return end
	box.clear()
	box.tags = { sig = sig }
	build(box)
end

--- Issue #28: the slots of a block's inventory; since issue #543 the game's inventory element where the window shows the
--- whole inventory, slot buttons for a part of one (G.block_slots)
local block_slots = G.block_slots

local function caption_of(entity)
	return entity.localised_name
end

--- Issue #28, shift + click in the window of a block without slots of its own: the stack is stored in the block's
--- network (as the terminal stores it; the block needs a working network). Returns the reason when nothing was stored.
function M.store_shift(entity, stack)
	local net = N.network_of(entity)
	if not net then return "no-network" end
	local n, why = N.insert_stack(net, stack)
	if not n then return why end
	return nil
end

--- control + click there: every stack of that item and quality in the inventory is stored
function M.store_all(entity, stack, inv)
	local net = N.network_of(entity)
	if not net then return "no-network" end
	local name, q = stack.name, stack.quality.name
	local stored, why = 0, nil
	for i = 1, #inv do
		local s = inv[i]
		if s.valid_for_read and s.name == name and s.quality.name == q then
			local n, w = N.insert_stack(net, s)
			if n then stored = stored + n
			else
				why = why or w
				if not N.refuses_stack(w) then break end                -- (a used stack stays, the next one may go in)
			end
		end
	end
	if stored == 0 then return why or "no-storage" end
	return nil
end

--- the window definition's fields of a block whose shift + click stores into the network
local function storing(def)
	def.shift, def.control, def.message, def.hint = M.store_shift, M.store_all, G.net_message, { "fork-me-gui.store-help" }
	return def
end

--- a cell shift-clicked into a drive (the drive window, and a cell window of that drive): into its first free slot
local function cell_into_drive(drive, stack)
	local _, why = N.insert_cell(drive, stack)
	return why
end

local function flying(player, why)
	if why then player.create_local_flying_text{ text = { "fork-me-net.error-" .. why }, create_at_cursor = true } end
end

--- an item or fluid key from a choose-elem value (item-with-quality, fluid name or SignalID)
local function key_of_elem(elem_type, value)
	if value == nil then return nil end
	if elem_type == "fluid" then return prototypes.fluid[value] and ("fluid/" .. value) or nil end
	if elem_type == "item-with-quality" then
		return prototypes.item[value.name] and N.key_of(value.name, value.quality or "normal") or nil
	end
	return prototypes.item[value] and value or nil
end
M.key_of_elem = key_of_elem

--- Issue #70: the picker (scripts/fork-me-picker.lua) for a key slot button: `act` names the callback of the choice,
--- `data` (plain data: the block's unit number, the slot's index) comes back with it, `key` is what the slot holds (the
--- picker opens on it), `with_quality` false for a place that takes no quality (buses, the circuit interface's filters;
--- issue #352: the maintainer's target and the pattern editor's rows take one)
local function key_picker(player, act, data, key, with_quality)
	M.pick(player, { callback = act, data = data, kinds = { item = true, fluid = true }, preset = picker.preset_of(key),
		quality = with_quality and true or false })
end

--- Issue #677: a key slot's choice from the cursor and its left click; issue #754: they live in the picker's module (the
--- pattern terminals use them too), with a ghost in the cursor and the held fluid
M.cursor_choice = picker.cursor_choice
M.pick = picker.pick

local function right_click(event) return event.button == defines.mouse_button_type.right end

--- a choice the picker made that the slot cannot take (another kind, an unknown name): the picker is closed already
local function refused_choice(player)
	player.create_local_flying_text{ text = { "fork-me-gui.choice-refused" }, create_at_cursor = true }
end

--------------------------------------------------------------------------------
--- ME Drive
--------------------------------------------------------------------------------

function M.drive_data(drive)
	if not (drive and drive.valid and N.CELL_KINDS[N.kind_of(drive.name)]) then return nil end      -- (issue #229: an ME Chest too)
	local net = N.network_of(drive)
	return { priority = N.get_priority(drive), cells = N.drive_info(drive), slots = N.slots_of(drive),
		online = net and N.usable(net) or false }
end

local function cell_line(c)
	return { "fork-me-net.drive-slot-short", G.fmt(c.bytes), G.fmt(c.bytes_total), c.types, c.types_total }
end

--- issue #147: the tooltip of a cell slot, what the cell's own tooltip says and what it holds, then the click hints
function M.drive_cell_tooltip(drive, slot)
	local tip = N.drive_cell_tooltip(drive, slot)
	return tip and { "", tip, "\n", { "fork-me-gui.drive-slot-tooltip" } } or { "fork-me-net.drive-slot-empty" }
end

local function build_drive_cells(box, drive)
	local data = M.drive_data(drive)
	local t = box.add{ type = "table", column_count = 2 }
	t.style.horizontal_spacing = 16
	for slot = 1, data.slots do
		local c = data.cells[slot]
		local row = G.row(t)
		if c then
			row.add{ type = "sprite-button", sprite = "item/" .. c.name, style = #c.partition > 0 and "yellow_slot_button" or "slot_button",
				tooltip = M.drive_cell_tooltip(drive, slot),
				tags = G.act("drive_slot", { slot = slot }) }
			local col = row.add{ type = "flow", direction = "vertical" }
			local bar = col.add{ type = "progressbar", value = c.bytes_total > 0 and c.bytes / c.bytes_total or 1 }
			bar.style.width = 120
			col.add{ type = "label", caption = cell_line(c) }
		else
			row.add{ type = "sprite-button", style = "slot_button", tooltip = { "fork-me-net.drive-slot-empty" },
				tags = G.act("drive_slot", { slot = slot }) }
			local col = row.add{ type = "flow", direction = "vertical" }
			col.add{ type = "label", caption = { "fork-me-net.drive-slot-empty" } }.style.width = 120
		end
	end
end

local function drive_sig(drive)
	local data = M.drive_data(drive)
	local sig = { tostring(data.online) }
	for slot = 1, data.slots do
		sig[#sig + 1] = data.cells[slot] and N.drive_cell_sig(drive, slot) or "-"   -- issue #147: what the tooltip shows
	end
	return table.concat(sig, ",")
end

local function open_drive(player, drive, opts)
	local via = opts and opts.via
	local _, content = G.open_window(player, "drive", caption_of(drive), { unit = drive.unit_number, via = via })
	G.label(content, { "fork-me-gui.drive-help" }, WIDTH)
	local row = G.row(content)
	row.add{ type = "label", caption = { "fork-me-gui.priority" }, tooltip = { "fork-me-gui.priority-tooltip" } }
	G.number_field(row, N.get_priority(drive), G.act("drive_priority"), 70, true).tooltip = { "fork-me-gui.priority-tooltip" }
	local status = content.add{ type = "label", name = "fork_me_drive_status" }
	content.add{ type = "flow", name = "fork_me_drive_cells", direction = "vertical" }
	G.back_button(content, via)
	M.refresh_drive(player, G.window_of(player))
end

function M.refresh_drive(player, frame)
	local drive = G.entity_of(player, frame)
	if not drive then return false end
	local data = M.drive_data(drive)
	G.find(frame, "fork_me_drive_status").caption = data.online and { "fork-me-net.drive-online" } or { "fork-me-net.status-no-network" }
	rebuild(frame, "fork_me_drive_cells", drive_sig(drive), function(box) build_drive_cells(box, drive) end)
	return true
end

G.window("drive", { open = open_drive, refresh = M.refresh_drive, entities = { "drive" }, shift = cell_into_drive,
	message = G.net_message })

G.on("drive_priority", function(event, player, el)
	if event.name ~= defines.events.on_gui_text_changed and event.name ~= defines.events.on_gui_confirmed then return end
	local drive = window_entity(player)
	if drive then N.set_priority(drive, tonumber(el.text) or 0) end
end)

G.on("drive_slot", function(event, player, el)
	if event.name ~= defines.events.on_gui_click then return end
	local drive, frame = window_entity(player)
	if not drive then return end
	local slot = el.tags.slot
	if event.button == defines.mouse_button_type.right then
		if N.drive_info(drive)[slot] then G.open("cell", player, drive, { slot = slot, via = frame.tags.via }) end
		return
	end
	local cursor, inv, remote = G.hand(player)      -- (remote view, issue #177: the cell goes straight into the character's inventory)
	local why, out = N.drive_click(cursor, inv, drive, slot, event.shift or remote)
	flying(player, why)
	if remote and out then G.moved_text(player) end
	G.refresh_one(player)
end)

--------------------------------------------------------------------------------
--- storage cell (in a drive slot)
--------------------------------------------------------------------------------

function M.cell_data(drive, slot)
	local info = drive and drive.valid and N.drive_info(drive)[slot]
	if not info then return nil end
	local contents = {}
	for key, n in pairs(info.items) do contents[#contents + 1] = { key = key, count = n } end
	table.sort(contents, function(a, b)
		if a.count ~= b.count then return a.count > b.count end
		return a.key < b.key
	end)
	info.contents = contents
	return info
end

--- the partition button `index` of the cell window: `key` (nil: remove it) replaces the key at that place
--- of the sorted partition list
function M.set_partition_slot(drive, slot, index, key)
	local list = N.get_partition(drive, slot)
	local out, seen = {}, {}
	local n = math.max(#list, index)
	for i = 1, n do
		local k
		if i == index then k = key else k = list[i] end
		if k and not seen[k] then
			seen[k] = true
			out[#out + 1] = k
		end
	end
	return N.set_partition(drive, slot, out)
end

--- issue #161: key buttons with the mod's picker (an item with its quality, or a fluid with an optional temperature), as
--- in the ME Cell Workbench; before, the game's own chooser, which has no temperature
local function build_partition(box, drive, slot)
	local c = M.cell_data(drive, slot)
	local t = box.add{ type = "table", column_count = 10, style = "filter_slot_table" }
	local count = math.min(c.types_total, #c.partition + 1)
	for i = 1, count do
		G.key_button(t, c.partition[i], G.act("cell_part", { index = i }), { "fork-me-gui.key-slot-tooltip" })
	end
end

local function open_cell(player, drive, opts)
	local slot = opts.slot
	local c = M.cell_data(drive, slot)
	if not c then return end
	local proto = prototypes.item[c.name]
	local _, content = G.open_window(player, "cell", proto and proto.localised_name or c.name,
		{ unit = drive.unit_number, slot = slot, via = opts.via })
	local head = G.row(content)
	head.add{ type = "sprite", sprite = "item/" .. c.name }
	local col = head.add{ type = "flow", direction = "vertical" }
	local bar = col.add{ type = "progressbar", name = "fork_me_cell_bar" }
	bar.style.width = 300
	col.add{ type = "label", name = "fork_me_cell_fill" }
	G.heading(content, { "fork-me-gui.cell-contents" })
	local grid = G.grid(content, 10, "fork_me_cell_items")
	grid.parent.style.minimal_width = 40 * 10 + 12
	content.add{ type = "line" }
	G.heading(content, { "fork-me-gui.partition" })
	G.label(content, { c.fluid and "fork-me-gui.partition-help-fluid" or "fork-me-gui.partition-help" }, WIDTH)
	G.label(content, "", WIDTH, nil, "fork_me_cell_mode")
	content.add{ type = "flow", name = "fork_me_cell_part", direction = "vertical" }
	local cards = G.row(content)                       -- issue #17: the cell's cards, shown only
	cards.add{ type = "label", caption = { "fork-me-gui.cards" }, tooltip = { "fork-me-gui.cell-cards-tooltip" } }
	cards.add{ type = "flow", name = "fork_me_cell_cards", direction = "horizontal" }
	local buttons = G.row(content)
	buttons.add{ type = "button", caption = { "fork-me-gui.partition-clear" }, tags = G.act("cell_part_clear") }
	buttons.add{ type = "button", caption = { "fork-me-gui.partition-contents" }, tooltip = { "fork-me-gui.partition-contents-tooltip" },
		tags = G.act("cell_part_contents") }
	G.back_button(buttons, opts.via)
	M.refresh_cell(player, G.window_of(player))
end

function M.refresh_cell(player, frame)
	local drive = G.entity_of(player, frame)
	local slot = frame.tags.slot
	local c = drive and M.cell_data(drive, slot)
	if not c then return false end
	G.find(frame, "fork_me_cell_bar").value = c.bytes_total > 0 and c.bytes / c.bytes_total or 1
	G.find(frame, "fork_me_cell_fill").caption = { "fork-me-gui.cell-fill", G.fmt(c.bytes), G.fmt(c.bytes_total), c.types, c.types_total }
	local sig = {}
	for _, e in ipairs(c.contents) do sig[#sig + 1] = e.key .. "=" .. e.count end
	rebuild(frame, "fork_me_cell_items", table.concat(sig, ","), function(grid)
		for _, e in ipairs(c.contents) do G.slot(grid, e.key, e.count) end
	end)
	rebuild(frame, "fork_me_cell_part", c.name .. ":" .. table.concat(c.partition, ","), function(box)
		build_partition(box, drive, slot)
	end)
	G.find(frame, "fork_me_cell_mode").caption = M.cell_mode_caption(c)
	rebuild(frame, "fork_me_cell_cards", table.concat(c.cards or {}, ","), function(box)
		if #(c.cards or {}) == 0 then box.add{ type = "label", caption = { "fork-me-gui.cards-none" } } end
		for _, name in ipairs(c.cards or {}) do
			box.add{ type = "sprite", sprite = "item/" .. name, elem_tooltip = { type = "item", name = name } }
		end
	end)
	return true
end

--- what the cards make of a cell's partition (a blacklist, every quality, equal shares, destroys): one line. The
--- sentences are N.cell_mode_text's, which the item tooltip of the cell (issue #64) puts on lines of their own.
function M.cell_mode_caption(c)
	local parts = { "" }
	for _, kind in ipairs({ "inverted", "fuzzy", "equal", "void", "sticky", "gfilter" }) do
		local text = N.cell_mode_text(kind, c)
		if text then
			if #parts > 1 then parts[#parts + 1] = " " end
			parts[#parts + 1] = text
		end
	end
	return #parts > 1 and parts or ""
end

G.window("cell", { open = open_cell, refresh = M.refresh_cell, shift = cell_into_drive, message = G.net_message })

G.on("cell_part", function(event, player, el)
	if event.name ~= defines.events.on_gui_click then return end
	local drive, frame = window_entity(player)
	if not drive then return end
	local slot, index = frame.tags.slot, el.tags.index
	local c = M.cell_data(drive, slot)
	if not c then return end
	local key = c.partition[index]
	if right_click(event) then
		if key then M.set_partition_slot(drive, slot, index, nil) G.refresh_one(player) end
		return
	end
	M.pick(player, { callback = "cell_part", data = { unit = drive.unit_number, slot = slot, index = index },
		kinds = { item = not c.fluid, fluid = c.fluid == true }, preset = picker.preset_of(key),
		title = { "fork-me-picker.title-" .. (c.fluid and "fluid" or "item") } })
end)

--- the picker's choice goes into the partition button it was opened for (the window and the cell are checked again)
picker.on_confirm("cell_part", function(player, data, choice)
	local drive, frame = window_entity(player)
	if not (drive and drive.unit_number == data.unit and frame.tags.slot == data.slot) then return end
	local c = M.cell_data(drive, data.slot)
	local key = c and choice.kind == (c.fluid and "fluid" or "item") and picker.key_of(choice, true)
	if key then M.set_partition_slot(drive, data.slot, data.index, key) else refused_choice(player) end
	G.refresh_one(player)
end)

G.on("cell_part_clear", function(event, player)
	local drive, frame = window_entity(player)
	if drive then N.set_partition(drive, frame.tags.slot, {}) G.refresh_one(player) end
end)

G.on("cell_part_contents", function(event, player)
	local drive, frame = window_entity(player)
	if drive then N.partition_from_contents(drive, frame.tags.slot) G.refresh_one(player) end
end)

--------------------------------------------------------------------------------
--- ME Cell Workbench (issue #17, part 3)
--------------------------------------------------------------------------------

function M.workbench_data(entity) return bench.info(entity) end

--- the workbench is no node of the ME graph: its window finds it through the workbench's own records
G.entity_lookup(bench.by_unit)

--- issue #28: the window has the player's inventory on its left; issue #579: the cell slot and the card slots are the
--- workbench's two inventories, each the game's inventory element (the window's slot 1 the cell, 2 and up its cards)
local function open_workbench(player, entity)
	if not bench.inventories(entity) then return end  -- (a workbench without a record yet gets one: the lookup needs it)
	local _, content = G.open_window(player, "workbench", caption_of(entity), { unit = entity.unit_number }, true)
	G.label(content, { "fork-me-gui.workbench-help" }, WIDTH)
	local row = G.row(content)
	row.add{ type = "flow", name = "fork_me_wb_cell", direction = "horizontal" }
	local col = row.add{ type = "flow", direction = "vertical" }
	G.label(col, "", 300, nil, "fork_me_wb_fill")
	G.label(col, "", 300, nil, "fork_me_wb_mode")
	G.heading(content, { "fork-me-gui.partition" })
	content.add{ type = "flow", name = "fork_me_wb_part", direction = "vertical" }
	local buttons = G.row(content)
	buttons.add{ type = "button", caption = { "fork-me-gui.partition-clear" }, tags = G.act("wb_clear") }
	buttons.add{ type = "button", name = "fork_me_wb_contents", caption = { "fork-me-gui.partition-contents" },
		tooltip = { "fork-me-gui.partition-contents-tooltip" }, tags = G.act("wb_contents") }
	buttons.add{ type = "button", name = "fork_me_wb_disassemble", caption = { "fork-me-gui.workbench-disassemble" },
		tags = G.act("wb_disassemble") }                                         -- (issue #387)
	row = G.row(content)
	row.add{ type = "label", caption = { "fork-me-gui.cards" }, tooltip = { "fork-me-gui.workbench-cards-tooltip" } }
	row.add{ type = "flow", name = "fork_me_wb_cards", direction = "horizontal" }
	M.gfilter_row(content, "fork_me_wb_gtext", "wb_gtext")
	content.add{ type = "checkbox", name = "fork_me_wb_keep", state = false, caption = { "fork-me-gui.workbench-keep" },
		tooltip = { "fork-me-gui.workbench-keep-tooltip" }, tags = G.act("wb_keep") }
	M.refresh_workbench(player, G.window_of(player))
end

--- issues #69, #82, #94: the buttons of the workbench's partition, from `workbench_data`: its filled slots (without a
--- cell the items, then the fluids; with a cell its partition) and the free one at the end. A button opens the mod's picker
--- (scripts/fork-me-picker.lua), which chooses an item with its quality or a fluid and nothing else.
--- Returns { { index, key (nil: free), kind ("item" or "fluid"; nil: free), free } }
function M.workbench_slots(d)
	local list = d.cell and d.cell.partition or d.config
	local out = {}
	for i, key in ipairs(list) do out[i] = { index = i, key = key, kind = N.is_fluid_key(key) and "fluid" or "item" } end
	out[#out + 1] = { index = #list + 1, free = true }
	return out
end

--- what the picker of slot `index` (a position in the list; the list's length + 1 is the free slot) offers: { item =
--- bool, fluid = bool }. The kind a slot has can always be chosen again; a kind that is new to the slot needs room (63
--- items, 18 fluids without a cell; with a cell its own kind and its types).
function M.workbench_kinds(d, index)
	local c = d.cell
	local list = c and c.partition or d.config
	local key = list[index]
	if c then
		local out = { item = false, fluid = false }
		out[c.fluid and "fluid" or "item"] = key ~= nil or #list < c.types_total
		if c.view then out.fluid = out.item end                       -- (issue #440: a view cell lists both)
		return out
	end
	local fluid_key = key ~= nil and N.is_fluid_key(key)
	return {
		item = (key ~= nil and not fluid_key) or d.config_items < d.limits.items,
		fluid = fluid_key or #d.config - d.config_items < d.limits.fluids,
	}
end

--- the picker's choice goes into slot `index`: `kind` "item" (name, quality: normal when nil) or "fluid" (name, and
--- `temperature`: issue #159, nil for every temperature). Refused
--- (false, nothing changes) for another kind, an unknown name or quality, a quality without the quality mod, a kind the
--- slot may not take (workbench_kinds), a slot beyond the free one. Returns true when the list was set.
function M.workbench_set(entity, index, kind, name, quality, temperature)
	local d = M.workbench_data(entity)
	if not d or type(index) ~= "number" or index < 1 or type(name) ~= "string" then return false end
	local list = d.cell and d.cell.partition or d.config
	if index > #list + 1 then return false end
	local kinds = M.workbench_kinds(d, index)
	if kind ~= "item" and kind ~= "fluid" or not kinds[kind] then return false end
	local key
	if kind == "fluid" then
		if not prototypes.fluid[name] then return false end
		key = N.fluid_filter_key(name, tonumber(temperature))
	else
		if not prototypes.item[name] then return false end
		quality = quality or "normal"
		if not prototypes.quality[quality] or (quality ~= "normal" and not script.feature_flags.quality) then return false end
		key = N.key_of(name, quality)
	end
	return bench.set_partition_slot(entity, index, key)
end

--- slot `index` is emptied (right click). Returns true when it was filled.
function M.workbench_clear_slot(entity, index)
	local d = M.workbench_data(entity)
	local list = d and (d.cell and d.cell.partition or d.config)
	if not (list and type(index) == "number" and list[index]) then return false end
	return bench.set_partition_slot(entity, index, nil)
end

function M.refresh_workbench(player, frame)
	local entity = G.entity_of(player, frame)
	local d = entity and M.workbench_data(entity)
	if not d then return false end
	local c = d.cell
	G.find(frame, "fork_me_wb_fill").caption = c and c.view and { "fork-me-gui.view-cell-fill", #c.partition, c.types_total }   -- (#440)
		or c and { "fork-me-gui.cell-fill", G.fmt(c.bytes), G.fmt(c.bytes_total), c.types, c.types_total }
		or { "fork-me-gui.workbench-no-cell" }
	G.find(frame, "fork_me_wb_mode").caption = c and M.cell_mode_caption(c) or ""
	local part = c and c.partition or d.config
	rebuild(frame, "fork_me_wb_part", (c and c.name or "-") .. ":" .. table.concat(part, ","), function(box)
		local t = box.add{ type = "table", column_count = 10, style = "filter_slot_table" }
		for _, slot in ipairs(M.workbench_slots(d)) do
			local tags = G.act("wb_slot", { index = slot.index })
			if slot.free then
				local kinds = M.workbench_kinds(d, slot.index)
				local room = kinds.item or kinds.fluid
				G.key_button(t, nil, tags, { room and "fork-me-gui.workbench-slot-free" or "fork-me-gui.workbench-slot-full" }).enabled = room
			else
				G.key_button(t, slot.key, tags, { "fork-me-gui.workbench-slot-tooltip" })
			end
		end
		--- issue #37: no cell: the workbench's own partition, for the next cell without one
		if not c then G.label(box, { "fork-me-gui.workbench-kept" }, WIDTH) end
	end)
	local contents = G.find(frame, "fork_me_wb_contents")
	if contents then contents.enabled = c ~= nil end
	local dis = G.find(frame, "fork_me_wb_disassemble")
	if dis then
		local why = c and c.disassemble or "no-cell"
		dis.enabled = why == true
		dis.tooltip = { "fork-me-gui.workbench-disassemble-" .. (why == true and "tooltip" or why) }
	end
	local cinv, kinv = bench.inventories(entity)
	block_slots(frame, "fork_me_wb_cell", cinv, 1, 1, function(_, st)
		return { st.valid_for_read and "fork-me-gui.workbench-cell-tooltip" or "fork-me-gui.workbench-cell-empty" }
	end)
	block_slots(frame, "fork_me_wb_cards", kinv, 1, kinv and #kinv or 0, function(_, st)   -- (the window's slots 2 and up)
		return { st.valid_for_read and "fork-me-gui.card-slot-tooltip" or (c and "fork-me-gui.card-slot-empty" or "fork-me-gui.workbench-card-no-cell") }
	end, 1)
	G.find(frame, "fork_me_wb_keep").state = d.keep
	M.gfilter_refresh(frame, "fork_me_wb_gtext", c and c.gfilter, c and c.gtext)
	return true
end

--- issue #28: shift + click in the inventory pane, and a click on the cell slot (slot 1) or a card slot (2 to 5)
--------------------------------------------------------------------------------
--- issue #386: the ME IO Port (scripts/fork-me-ioport.lua): its input and output cell slot, its mode, what it does, its speed
--- and its card slots (the window's slots 1 and 2 are the cells, 3 to 6 the cards)
--------------------------------------------------------------------------------

local function open_io_port(player, entity)
	if not ioport.cells(entity) then return end
	local _, content = G.open_window(player, "io-port", caption_of(entity), { unit = entity.unit_number }, true)
	G.label(content, { "fork-me-gui.io-port-help" }, WIDTH)
	local row = G.row(content)
	--- issue #550: input and output cell are one element of the two slots (the rule per slot is the click's, ioport.cell_click)
	row.add{ type = "label", caption = { "fork-me-gui.io-port-cells" }, tooltip = { "fork-me-gui.io-port-cells-tooltip" } }
	row.add{ type = "flow", name = "fork_me_iop_cells", direction = "horizontal" }
	row = G.row(content)
	row.add{ type = "label", caption = { "fork-me-gui.io-port-mode" } }
	row.add{ type = "drop-down", name = "fork_me_iop_mode", selected_index = 1, tags = G.act("iop_mode"),
		items = { { "fork-me-gui.io-port-mode-empty" }, { "fork-me-gui.io-port-mode-fill" } } }
	G.label(content, "", WIDTH, nil, "fork_me_iop_status")
	G.label(content, "", WIDTH, nil, "fork_me_iop_speed")
	row = G.row(content)
	row.add{ type = "label", caption = { "fork-me-gui.cards" }, tooltip = { "fork-me-gui.io-port-cards-tooltip" } }
	row.add{ type = "flow", name = "fork_me_iop_cards", direction = "horizontal" }
	M.refresh_io_port(player, G.window_of(player))
end

function M.refresh_io_port(player, frame)
	local entity = G.entity_of(player, frame)
	local d = entity and ioport.info(entity)
	if not d then return false end
	local inv = ioport.cells(entity)
	block_slots(frame, "fork_me_iop_cells", inv, 1, #inv, function() return { "fork-me-gui.io-port-cells-tooltip" } end)
	local cinv = ioport.card_inventory(entity)
	block_slots(frame, "fork_me_iop_cards", cinv, 1, #cinv, function(_, st)
		return { st.valid_for_read and "fork-me-gui.card-slot-tooltip" or "fork-me-gui.card-slot-empty" }
	end, 2)
	G.find(frame, "fork_me_iop_mode").selected_index = d.mode == "fill" and 2 or 1
	G.find(frame, "fork_me_iop_status").caption = { "fork-me-gui.io-port-status-" .. d.status }
	G.find(frame, "fork_me_iop_speed").caption = { "fork-me-gui.io-port-speed", G.fmt(d.items), G.fmt(d.fluid), G.fmt(d.accel) }
	return true
end

--------------------------------------------------------------------------------
--- issue #385: the ME Quantum Bridge, and issue #384 the ME Wireless Link (scripts/fork-me-qbridge.lua): the frequency, the
--- link and its power (the link: the distance and its range). A shift + click of the inventory stores the stack in the
--- network, as the windows of the other blocks without slots do.
--------------------------------------------------------------------------------

--- the window's content (the tests build it into a stand-in, qbridge_view below)
local function qbridge_content(content, entity)
	G.label(content, { entity.name == qbridge.LINK and "fork-me-gui.wlink-help" or "fork-me-gui.qbridge-help" }, WIDTH)
	local row = G.row(content)
	row.add{ type = "label", caption = { "fork-me-gui.qbridge-frequency" }, tooltip = { "fork-me-gui.qbridge-frequency-tooltip" } }
	local f = row.add{ type = "textfield", name = "fork_me_qb_freq", numeric = true, allow_decimal = false, allow_negative = false,
		lose_focus_on_confirm = true, tooltip = { "fork-me-gui.qbridge-frequency-tooltip" }, tags = G.act("qb_freq") }
	f.style.width = 120
	G.label(content, "", WIDTH, nil, "fork_me_qb_status")
	G.label(content, "", WIDTH, nil, "fork_me_qb_power")
	if entity.name == qbridge.LINK then
		G.label(content, "", WIDTH, nil, "fork_me_qb_range")                   -- (issue #384)
		G.label(content, "", WIDTH, nil, "fork_me_qb_group")                   -- (issue #559: the links of its frequency)
	end
end

local function open_qbridge(player, entity)
	if not qbridge.info(entity) then return end
	local _, content = G.open_window(player, "quantum-bridge", caption_of(entity), { unit = entity.unit_number }, true)
	qbridge_content(content, entity)
	M.refresh_qbridge(player, G.window_of(player), true)
end

--- Issue #511: the field is written only when the stored frequency differs from the one written last (its tag `shown`:
--- another player, a settings paste, a blueprint), so what the player types stays until Enter. The game cannot tell
--- whether a field has the focus.
function M.refresh_qbridge(player, frame, first)
	local entity = G.entity_of(player, frame)
	local d = entity and qbridge.info(entity)
	if not d then return false end
	local f = G.find(frame, "fork_me_qb_freq")
	if f and (first or f.tags.shown ~= d.freq) then
		f.text = d.freq > 0 and tostring(d.freq) or ""
		f.tags = G.act("qb_freq", { shown = d.freq })
	end
	local p = d.partner
	local prefix = d.kind == "link" and "fork-me-gui.wlink-status-" or "fork-me-gui.qbridge-status-"   -- (issue #559: a group)
	local caption = { prefix .. d.status }
	if d.status == "linked" and p then
		caption = { prefix .. "linked", p.place or p.surface, string.format("%.0f", p.x), string.format("%.0f", p.y) }
	elseif d.status == "other-surface" and p then
		caption = { prefix .. "other-surface", p.place or p.surface }
	end
	G.find(frame, "fork_me_qb_status").caption = caption
	G.find(frame, "fork_me_qb_power").caption = { "fork-me-gui.qbridge-power", G.fmt_power(d.watts),
		string.format("%.0f", 100 * (d.buffer > 0 and d.energy / d.buffer or 0)) }
	local r = G.find(frame, "fork_me_qb_range")
	if r then
		r.caption = d.distance and { "fork-me-gui.wlink-range", string.format("%.0f", d.distance), tostring(d.range) }
			or { "fork-me-gui.wlink-range-none", tostring(d.range) }
	end
	local g = G.find(frame, "fork_me_qb_group")
	if g then g.caption = (d.group or 0) > 1 and { "fork-me-gui.wlink-group", d.group, d.edges or 0 } or "" end
	return true
end

G.window("quantum-bridge", { open = open_qbridge, refresh = M.refresh_qbridge, entities = { qbridge.NAME, qbridge.LINK },
	shift = M.store_shift, control = M.store_all, message = G.net_message, hint = { "fork-me-gui.store-help" } })

--- the frequency: set when the field is confirmed (Enter; a number, empty: 0, none). Not on every change, which would
--- link the bridge to each number on the way (typing 12 to 1 first); the game has no event for leaving a field.
G.on("qb_freq", function(event, player, el)
	if event.name ~= defines.events.on_gui_confirmed then return end
	local entity = window_entity(player)
	if not entity then return end
	if not qbridge.set_frequency(entity, el.text == "" and 0 or tonumber(el.text)) then
		player.create_local_flying_text{ text = { "fork-me-gui.qbridge-frequency-refused" }, create_at_cursor = true }
	end
	el.tags = G.act("qb_freq")         -- the refresh writes the stored frequency back (a refused one, 007 as 7)
	G.refresh_one(player)
end)

--------------------------------------------------------------------------------
--- issue #629: the ME P2P Tunnels (scripts/fork-me-p2p.lua): the frequency (set on Enter), input or output, a new frequency,
--- unbind, and where the input is or how many outputs carry. Settings paste and the ME Memory Card bind them as well.
--------------------------------------------------------------------------------

--- the window's content (the tests build it into a stand-in, p2p_view below)
function M.p2p_content(content)
	G.label(content, { "fork-me-gui.p2p-help" }, WIDTH)
	local row = G.row(content)
	row.add{ type = "label", caption = { "fork-me-gui.qbridge-frequency" }, tooltip = { "fork-me-gui.p2p-frequency-tooltip" } }
	local f = row.add{ type = "textfield", name = "fork_me_p2p_freq", numeric = true, allow_decimal = false, allow_negative = false,
		lose_focus_on_confirm = true, tooltip = { "fork-me-gui.p2p-frequency-tooltip" }, tags = G.act("p2p_freq") }
	f.style.width = 120
	row.add{ type = "switch", name = "fork_me_p2p_role", left_label_caption = { "fork-me-gui.p2p-input" },
		right_label_caption = { "fork-me-gui.p2p-output" }, tooltip = { "fork-me-gui.p2p-role-tooltip" }, tags = G.act("p2p_role") }
	local buttons = G.row(content)
	buttons.add{ type = "button", caption = { "fork-me-gui.p2p-new" }, tooltip = { "fork-me-gui.p2p-new-tooltip" }, tags = G.act("p2p_new") }
	buttons.add{ type = "button", caption = { "fork-me-gui.p2p-unbind" }, tags = G.act("p2p_unbind") }
	G.label(content, "", WIDTH, nil, "fork_me_p2p_status")
	G.label(content, "", WIDTH, nil, "fork_me_p2p_carry")          -- (issue #633: what it carries on its own)
end

local function open_p2p(player, entity)
	if not qbridge.p2p.info(entity) then return end
	local _, content = G.open_window(player, "p2p-tunnel", caption_of(entity), { unit = entity.unit_number }, true)
	M.p2p_content(content)
	M.refresh_p2p(player, G.window_of(player), true)
end

--- (the field as the bridge's, issue #511: written only when the stored frequency changed since it was written last)
function M.refresh_p2p(player, frame, first)
	local entity = G.entity_of(player, frame)
	local d = entity and qbridge.p2p.info(entity)
	if not d then return false end
	local f = G.find(frame, "fork_me_p2p_freq")
	if f and (first or f.tags.shown ~= d.freq) then
		f.text = d.freq > 0 and tostring(d.freq) or ""
		f.tags = G.act("p2p_freq", { shown = d.freq })
	end
	local role = G.find(frame, "fork_me_p2p_role")
	if role then role.switch_state = d.output and "right" or "left" end
	local at = d.input and { "", d.input.place or d.input.surface, " ", string.format("%.0f", d.input.x), ", ", string.format("%.0f", d.input.y) }
	local caption = { "fork-me-gui.p2p-status-" .. d.status }
	if d.status == "input" then caption = { "fork-me-gui.p2p-status-input", d.outputs or 0, d.bound or 0 }
	elseif at then caption = { "fork-me-gui.p2p-status-" .. d.status, at } end
	G.find(frame, "fork_me_p2p_status").caption = caption
	local carry = G.find(frame, "fork_me_p2p_carry")
	if carry then
		carry.caption = (not d.output and d.holds) and { "fork-me-gui.p2p-carry",
			d.kind == "fluid" and string.format("%.0f", d.holds) or G.fmt(d.holds),
			{ "fork-me-gui.p2p-carry-" .. (d.carry or "empty") } } or ""
	end
	return true
end

G.window("p2p-tunnel", { open = open_p2p, refresh = M.refresh_p2p, entities = qbridge.p2p.NAMES,
	shift = M.store_shift, control = M.store_all, message = G.net_message, hint = { "fork-me-gui.store-help" } })

--- the frequency: set when the field is confirmed (Enter; empty: 0, unbound), in the role the switch shows
G.on("p2p_freq", function(event, player, el)
	if event.name ~= defines.events.on_gui_confirmed then return end
	local entity = window_entity(player)
	if not entity then return end
	local d = qbridge.p2p.info(entity)
	if not qbridge.p2p.set(entity, el.text == "" and 0 or tonumber(el.text), d and d.output) then
		player.create_local_flying_text{ text = { "fork-me-gui.qbridge-frequency-refused" }, create_at_cursor = true }
	end
	el.tags = G.act("p2p_freq")
	G.refresh_one(player)
end)

G.on("p2p_role", function(event, player, el)
	if event.name ~= defines.events.on_gui_switch_state_changed then return end
	local entity = window_entity(player)
	local d = entity and qbridge.p2p.info(entity)
	if not d then return end
	if d.freq == 0 then qbridge.p2p.make_input(entity) end           -- (an unbound tunnel: a new frequency first)
	qbridge.p2p.set(entity, qbridge.p2p.info(entity).freq, el.switch_state == "right")
	G.refresh_one(player)
end)

G.on("p2p_new", function(event, player)
	if event.name ~= defines.events.on_gui_click then return end
	local entity = window_entity(player)
	if entity then qbridge.p2p.make_input(entity, true) G.refresh_one(player) end
end)

G.on("p2p_unbind", function(event, player)
	if event.name ~= defines.events.on_gui_click then return end
	local entity = window_entity(player)
	if entity then qbridge.p2p.unbind(entity) G.refresh_one(player) end
end)

G.window("io-port", { open = open_io_port, refresh = M.refresh_io_port, entities = { ioport.NAME },
	shift = function(entity, stack) return ioport.shift_in(entity, stack) end,
	click = function(entity, slot, cursor, inv, shift)
		if slot <= 2 then return ioport.cell_click(entity, slot, cursor, inv, shift) end
		return ioport.cards.card_click(entity, slot - 2, cursor, inv, shift)
	end })

G.on("iop_mode", function(event, player, el)
	if event.name ~= defines.events.on_gui_selection_state_changed then return end
	local entity = window_entity(player)
	if entity then ioport.set_mode(entity, el.selected_index == 2 and "fill" or "empty") G.refresh_one(player) end
end)

--------------------------------------------------------------------------------
--- issue #531: the ME Logistic Interface (scripts/fork-me-logistic-interface.lua): three tabs, "Offer" (rows the network
--- keeps stocked for the robots, what its provider holds), "Request" (rows "keep this many in the network", what each asks
--- for now; a row whose item an interface of the same logistic network offers is red and not applied, what lies in the
--- requester) and "Accept" (the switch, the filter item, what lies in the storage chest); above them the status, the
--- logistic network, the card slots (the ME Interface's cards) and the Crafting Card's state.
--------------------------------------------------------------------------------

local LIF_TABS = { "offer", "request", "accept" }

--- the window's content (the tests build it into a stand-in, lif_view below)
local function lif_content(content)
	G.label(content, { "fork-me-gui.logistic-interface-help" }, WIDTH)
	G.label(content, "", WIDTH, nil, "fork_me_lif_status")
	G.label(content, "", WIDTH, nil, "fork_me_lif_net")
	--- issue #537: the mode and what the automatic mode does
	content.add{ type = "checkbox", name = "fork_me_lif_mode", state = true, caption = { "fork-me-gui.logistic-interface-mode" },
		tooltip = { "fork-me-gui.logistic-interface-mode-tooltip" }, tags = G.act("lif_mode") }
	G.label(content, "", WIDTH, nil, "fork_me_lif_mode_line")
	local row = G.row(content)
	row.add{ type = "label", caption = { "fork-me-gui.cards" }, tooltip = { "fork-me-gui.logistic-interface-cards-tooltip" } }
	row.add{ type = "flow", name = "fork_me_lif_cards", direction = "horizontal" }
	G.label(content, "", WIDTH, nil, "fork_me_lif_want")
	G.label(content, "", WIDTH, nil, "fork_me_lif_craft")
	local tabs = content.add{ type = "tabbed-pane", name = "fork_me_lif_tabs", tags = G.act("lif_tab") }
	local flows = {}
	for _, name in ipairs(LIF_TABS) do
		local tab = tabs.add{ type = "tab", caption = { "fork-me-gui.logistic-interface-tab-" .. name } }
		local flow = tabs.add{ type = "flow", name = "fork_me_lif_tab_" .. name, direction = "vertical" }
		flow.style.vertical_spacing = 6
		tabs.add_tab(tab, flow)
		G.label(flow, { "fork-me-gui.logistic-interface-" .. name .. "-help" }, WIDTH)
		flows[name] = flow
	end
	for _, name in ipairs({ "offer", "request" }) do
		local flow = flows[name]
		local scroll = flow.add{ type = "scroll-pane", horizontal_scroll_policy = "never" }
		scroll.style.maximal_height = 300
		scroll.add{ type = "flow", name = "fork_me_lif_rows_" .. name, direction = "vertical" }
	end
	--- issue #532: the automatic requests for what the failed crafting starts lack (under the request rows)
	flows.request.add{ type = "checkbox", name = "fork_me_lif_auto", state = true, caption = { "fork-me-gui.logistic-interface-auto" },
		tooltip = { "fork-me-gui.logistic-interface-auto-tooltip" }, tags = G.act("lif_auto") }
	G.label(flows.request, "", WIDTH, nil, "fork_me_lif_auto_line")
	G.grid(flows.request, 9, "fork_me_lif_auto_list")
	--- issue #537: the automatic offer, read only (under the offer rows)
	G.heading(flows.offer, { "fork-me-gui.logistic-interface-auto-offer" })
	G.grid(flows.offer, 9, "fork_me_lif_auto_offer")
	local accept = flows.accept
	accept.add{ type = "checkbox", name = "fork_me_lif_accept", state = true, caption = { "fork-me-gui.logistic-interface-accept" },
		tooltip = { "fork-me-gui.logistic-interface-accept-tooltip" }, tags = G.act("lif_accept") }
	row = G.row(accept)
	row.add{ type = "label", caption = { "fork-me-gui.logistic-interface-filter" },
		tooltip = { "fork-me-gui.logistic-interface-filter-tooltip" } }
	row.add{ type = "flow", name = "fork_me_lif_filter", direction = "horizontal" }
	for _, t in ipairs({ { "offer", "stock" }, { "request", "held" }, { "accept", "trash" } }) do
		local flow = flows[t[1]]
		G.heading(flow, { "fork-me-gui.logistic-interface-" .. t[2] })
		G.grid(flow, 9, "fork_me_lif_" .. t[2])
	end
end

local function open_logistic_interface(player, entity)
	if not lif.info(entity) then return end
	local _, content = G.open_window(player, "logistic-interface", caption_of(entity), { unit = entity.unit_number })
	lif_content(content)
	M.refresh_logistic_interface(player, G.window_of(player))
end

function M.refresh_logistic_interface(player, frame)
	local entity = G.entity_of(player, frame)
	local d = entity and lif.info(entity)
	if not d then return false end
	local cinv = lif.card_inventory(entity)
	block_slots(frame, "fork_me_lif_cards", cinv, 1, #cinv, function(_, st)
		return { st.valid_for_read and "fork-me-gui.card-slot-tooltip" or "fork-me-gui.card-slot-empty" }
	end)
	local want = {}
	for _, name in ipairs(d.want or {}) do want[#want + 1] = "[item=" .. name .. "]" end
	G.find(frame, "fork_me_lif_want").caption = #want > 0 and { "fork-me-gui.cards-wanted", table.concat(want, " ") } or ""
	G.find(frame, "fork_me_lif_craft").caption = d.craft and { "fork-me-gui.craft-card-" .. d.craft, autocraft.MAX_TEXT } or ""
	G.find(frame, "fork_me_lif_status").caption = { "fork-me-gui.logistic-interface-status-" .. d.status }
	G.find(frame, "fork_me_lif_net").caption = { "", d.lid and { "fork-me-gui.logistic-interface-network", tostring(d.lid) }
		or { "fork-me-gui.logistic-interface-no-network" }, d.ncollide > 0 and { "", "  ",
		{ "fork-me-gui.logistic-interface-collisions", tostring(d.ncollide) } } or "" }
	for _, tab in ipairs({ "offer", "request" }) do
		local rows = d[tab]
		local sig = {}
		for i = 1, d.rows do
			local r = rows[i]
			sig[i] = (r and r.key or "-") .. ((tab == "request" and d.collide[i]) and "!" or "")
		end
		rebuild(frame, "fork_me_lif_rows_" .. tab, table.concat(sig, ","), function(box)
			local t = box.add{ type = "table", column_count = tab == "request" and 9 or 6 }
			for i = 1, d.rows do
				local r = rows[i]
				local red = tab == "request" and d.collide[i]
				local b = G.key_button(t, r and r.key or nil, G.act("lif_row", { tab = tab, index = i }),
					red and { "fork-me-gui.logistic-interface-collide-tooltip" } or { "fork-me-gui.key-slot-tooltip" })
				if red then b.style = "red_slot_button" end
				local f = G.number_field(t, r and r.amount or 0, G.act("lif_amount", { tab = tab, index = i }), 70)
				f.enabled = r ~= nil
				if tab == "request" then G.label(t, "", 60, nil, "fork_me_lif_asked_" .. i) end
			end
		end)
	end
	for i = 1, d.rows do
		local l = G.find(frame, "fork_me_lif_asked_" .. i)
		local r = d.request[i]
		if l then
			l.caption = r and (d.collide[i] and "-" or { "fork-me-gui.logistic-interface-asked", G.fmt(r.asked) }) or ""
			l.tooltip = r and { "fork-me-gui.logistic-interface-asked-tooltip" } or nil
		end
	end
	G.find(frame, "fork_me_lif_accept").state = d.accept
	--- issue #537: the mode, its counts, the automatic offer; in Automatic mode the block asks whatever the switch says
	local auto_mode = d.mode == "auto"
	G.find(frame, "fork_me_lif_mode").state = auto_mode
	G.find(frame, "fork_me_lif_mode_line").caption = not auto_mode and { "fork-me-gui.logistic-interface-mode-manual" }
		or { "", { "fork-me-gui.logistic-interface-mode-line", tostring(#d.auto_offer), tostring(d.auto_offered) },
			d.auto_leads and { "", " ", { "fork-me-gui.logistic-interface-mode-leads" } } or "",
			d.auto_unknown > 0 and { "", " ", { "fork-me-gui.logistic-interface-mode-unknown", tostring(d.auto_unknown) } } or "",
			d.auto_nofit > 0 and { "", " ", { "fork-me-gui.logistic-interface-mode-nofit", tostring(d.auto_nofit) } } or "",
			d.auto_waits > 0 and { "", " ", { "fork-me-gui.logistic-interface-mode-waits", tostring(d.auto_waits) } } or "",
			d.auto_build > 0 and { "", " ", { "fork-me-gui.logistic-interface-mode-build", G.fmt(d.auto_build) } } or "" }
	local osig = {}
	for _, o in ipairs(d.auto_offer) do osig[#osig + 1] = o.key .. "=" .. o.amount end
	rebuild(frame, "fork_me_lif_auto_offer", table.concat(osig, ","), function(grid)
		for _, o in ipairs(d.auto_offer) do G.slot(grid, o.key, o.amount) end
	end)
	local box = G.find(frame, "fork_me_lif_auto")
	box.state = d.auto or auto_mode
	box.enabled = not auto_mode
	box.tooltip = auto_mode and { "fork-me-gui.logistic-interface-auto-tooltip-auto" } or { "fork-me-gui.logistic-interface-auto-tooltip" }
	G.find(frame, "fork_me_lif_auto_line").caption = not (d.auto or auto_mode) and ""
		or not d.auto_asks and { "fork-me-gui.logistic-interface-auto-other" }
		or { "", { "fork-me-gui.logistic-interface-auto-asks", tostring(#d.auto_list) },
			d.auto_skipped > 0 and { "", " ", { "fork-me-gui.logistic-interface-auto-skipped", tostring(d.auto_skipped) } } or "" }
	local asig = {}
	for _, a in ipairs(d.auto_list) do asig[#asig + 1] = a.key .. "=" .. a.asked end
	rebuild(frame, "fork_me_lif_auto_list", table.concat(asig, ","), function(grid)
		for _, a in ipairs(d.auto_list) do G.slot(grid, a.key, a.asked) end
	end)
	rebuild(frame, "fork_me_lif_filter", d.filter or "-", function(box)
		G.key_button(box, d.filter, G.act("lif_filter"), { "fork-me-gui.key-slot-tooltip" })
	end)
	for _, name in ipairs({ "stock", "held", "trash" }) do
		local list = d[name]
		local sig = {}
		for _, c in ipairs(list) do sig[#sig + 1] = c.key .. "=" .. c.count end
		rebuild(frame, "fork_me_lif_" .. name, table.concat(sig, ","), function(grid)
			for _, c in ipairs(list) do G.slot(grid, c.key, c.count) end
		end)
	end
	return true
end

--- the picker for a row or the filter: items only, with their quality
local function item_picker(player, act, data, key)
	M.pick(player, { callback = act, data = data, kinds = { item = true }, preset = picker.preset_of(key), quality = true })
end

local lif_window = storing({ open = open_logistic_interface, refresh = M.refresh_logistic_interface, entities = { lif.NAME } })
local lif_store = lif_window.shift
--- shift + click: a card into the card slots, anything else is stored in the network
lif_window.shift = function(entity, stack, inv)
	if stack.valid_for_read and N.card_kind(stack.name) then return lif.cards.shift_in(entity, stack) end
	return lif_store(entity, stack, inv)
end
lif_window.click = function(entity, slot, cursor, inv, shift) return lif.cards.card_click(entity, slot, cursor, inv, shift) end
local lif_message = lif_window.message
lif_window.message = function(why)
	if why == "not-here" or why == "limit" or why == "full" then return { "fork-me-gui.refused-" .. why } end
	return lif_message(why)
end
G.window("logistic-interface", lif_window)

G.on("lif_tab", function(event, player)
	if event.name == defines.events.on_gui_selected_tab_changed then G.refresh_one(player) end
end)

G.on("lif_row", function(event, player, el)
	if event.name ~= defines.events.on_gui_click then return end
	local entity = window_entity(player)
	if not entity then return end
	local tab, index = el.tags.tab, el.tags.index
	local d = lif.info(entity)
	local r = d and d[tab] and d[tab][index]
	if right_click(event) then
		if r then lif.set_row(entity, tab, index, nil) G.refresh_one(player) end
		return
	end
	item_picker(player, "lif_row", { unit = entity.unit_number, tab = tab, index = index }, r and r.key)
end)

picker.on_confirm("lif_row", function(player, data, choice)
	local entity = window_entity(player)
	if not (entity and entity.unit_number == data.unit) then return end
	local key = picker.key_of(choice, true)
	if not (key and lif.set_row(entity, data.tab, data.index, key)) then refused_choice(player) end
	G.refresh_one(player)
end)

G.on("lif_amount", function(event, player, el)
	if event.name ~= defines.events.on_gui_text_changed and event.name ~= defines.events.on_gui_confirmed then return end
	local entity = window_entity(player)
	if entity then lif.set_amount(entity, el.tags.tab, el.tags.index, tonumber(el.text) or 0) end
end)

G.on("lif_accept", function(event, player, el)
	if event.name ~= defines.events.on_gui_checked_state_changed then return end
	local entity = window_entity(player)
	if entity then lif.set_accept(entity, el.state) G.refresh_one(player) end
end)

G.on("lif_auto", function(event, player, el)
	if event.name ~= defines.events.on_gui_checked_state_changed then return end
	local entity = window_entity(player)
	if entity then lif.set_auto(entity, el.state) G.refresh_one(player) end
end)

G.on("lif_mode", function(event, player, el)                        -- (issue #537)
	if event.name ~= defines.events.on_gui_checked_state_changed then return end
	local entity = window_entity(player)
	if entity then lif.set_mode(entity, el.state and "auto" or "manual") G.refresh_one(player) end
end)

G.on("lif_filter", function(event, player)
	if event.name ~= defines.events.on_gui_click then return end
	local entity = window_entity(player)
	if not entity then return end
	local d = lif.info(entity)
	if right_click(event) then
		if d and d.filter then lif.set_filter(entity, nil) G.refresh_one(player) end
		return
	end
	item_picker(player, "lif_filter", { unit = entity.unit_number }, d and d.filter)
end)

picker.on_confirm("lif_filter", function(player, data, choice)
	local entity = window_entity(player)
	if not (entity and entity.unit_number == data.unit) then return end
	local key = picker.key_of(choice, true)
	if not (key and lif.set_filter(entity, key)) then refused_choice(player) end
	G.refresh_one(player)
end)

G.window("workbench", { open = open_workbench, refresh = M.refresh_workbench, entities = { bench.NAME },
	shift = function(entity, stack, inv) return bench.shift_in(entity, stack, inv) end,
	click = function(entity, slot, cursor, inv, shift)
		if slot == 1 then return bench.cell_click(entity, cursor, inv, shift) end
		return bench.card_click(entity, slot - 1, cursor, inv, shift)
	end })

--- issue #94: a click on a partition slot opens the picker (a filled slot's element and quality are chosen in it), a right
--- click empties a filled slot
G.on("wb_slot", function(event, player, el)
	if event.name ~= defines.events.on_gui_click then return end
	local entity, frame = window_entity(player)
	if not entity then return end
	local d = M.workbench_data(entity)
	if not d then return end
	local index = el.tags.index
	local list = d.cell and d.cell.partition or d.config
	local key = list[index]
	if event.button == defines.mouse_button_type.right then
		if key and M.workbench_clear_slot(entity, index) then
			local box = G.find(frame, "fork_me_wb_part")
			if box then box.tags = {} end
			G.refresh_one(player)
		end
		return
	end
	local kinds = M.workbench_kinds(d, index)
	if not (kinds.item or kinds.fluid) then return end
	local preset = picker.preset_of(key)
	M.pick(player, { callback = "wb_slot", data = { unit = entity.unit_number, index = index }, kinds = kinds,
		preset = preset, title = { "fork-me-picker.title-" .. (kinds.item and kinds.fluid and "both" or kinds.item and "item" or "fluid") } })
end)

--- issue #94: the picker's green check: the choice goes into the slot it was opened for (the window and its workbench
--- are checked again: a cell may have come or gone meanwhile). The list is drawn anew whatever happened, so a key that
--- is in the list already or that no cell takes leaves no stale button.
picker.on_confirm("wb_slot", function(player, data, choice)
	local entity, frame = window_entity(player)
	if not (entity and entity.unit_number == data.unit) then return end
	if not M.workbench_set(entity, data.index, choice.kind, choice.name, choice.quality, choice.temperature) then
		player.create_local_flying_text{ text = { "fork-me-gui.workbench-set-refused" }, create_at_cursor = true }
	end
	local box = frame and G.find(frame, "fork_me_wb_part")
	if box then box.tags = {} end
	G.refresh_one(player)
end)

G.on("wb_clear", function(event, player)
	if event.name ~= defines.events.on_gui_click then return end
	local entity = window_entity(player)
	if entity then bench.clear(entity) G.refresh_one(player) end
end)

--- issue #387: the empty cell taken apart, its parts into the player's inventory
G.on("wb_disassemble", function(event, player)
	if event.name ~= defines.events.on_gui_click then return end
	local entity = window_entity(player)
	if not entity then return end
	local ok, why = bench.disassemble(entity, player)
	if not ok then
		player.create_local_flying_text{ text = { "fork-me-gui.workbench-disassemble-" .. tostring(why) }, create_at_cursor = true }
	end
	G.refresh_one(player)
end)

G.on("wb_contents", function(event, player)
	if event.name ~= defines.events.on_gui_click then return end
	local entity = window_entity(player)
	if entity then bench.from_contents(entity) G.refresh_one(player) end
end)

--- issue #354: the Group Filter Card's text field (a row of the workbench and the storage bus window): written as typed,
--- enabled while the card is in
function M.gfilter_row(parent, name, act)
	local row = G.row(parent)
	row.add{ type = "label", caption = { "fork-me-gui.gfilter" }, tooltip = { "fork-me-gui.gfilter-tooltip" } }
	local field = row.add{ type = "textfield", name = name, text = "", tags = G.act(act), tooltip = { "fork-me-gui.gfilter-tooltip" } }
	field.style.width = 300
	return field
end

--- the field shows the stored text (only set when it differs: the player may be typing) and is enabled with the card
function M.gfilter_refresh(frame, name, enabled, text)
	local field = G.find(frame, name)
	if not field then return end
	text = text or ""
	if field.text ~= text then field.text = text end
	field.enabled = enabled == true
end

G.on("wb_gtext", function(event, player, el)
	if event.name ~= defines.events.on_gui_text_changed and event.name ~= defines.events.on_gui_confirmed then return end
	local entity = window_entity(player)
	if entity then bench.set_gtext(entity, el.text) end
	if event.name == defines.events.on_gui_confirmed then G.refresh_one(player) end
end)

G.on("wb_keep", function(event, player, el)
	if event.name ~= defines.events.on_gui_checked_state_changed then return end
	local entity = window_entity(player)
	if entity then bench.set_keep(entity, el.state) G.refresh_one(player) end
end)

--------------------------------------------------------------------------------
--- ME Controller
--------------------------------------------------------------------------------

function M.controller_data(entity)
	if not (entity and entity.valid) then return nil end
	local net = N.network_of(entity)
	if not net then return { status = "no-network" } end
	local st = N.stats(net)
	st.energy = entity.energy
	local cap = entity.electric_buffer_size                -- (issue #556: set with the draw, not the prototype's)
	st.supply = cap and cap > 0 and math.min(1, st.energy / cap) or nil    -- (issue #149: the buffer stays full while the network delivers)
	return st
end

local function open_controller(player, entity)
	local _, content = G.open_window(player, "controller", caption_of(entity), { unit = entity.unit_number })
	G.label(content, "", WIDTH, nil, "fork_me_ctrl_status")
	G.label(content, "", WIDTH, nil, "fork_me_ctrl_stats")
	G.label(content, "", WIDTH, nil, "fork_me_ctrl_power")
	M.refresh_controller(player, G.window_of(player))
end

--- Issue #149: the power breakdown under the total: one line per kind (blocks, power in all, power of one), biggest first,
--- and a line when the controller's buffer is not full (its network delivers less than it asks for). A LocalisedString
--- takes 20 parts at most, so the lines go in groups.
function M.power_text(d)
	if not d.power_rows then return "" end
	local parts, group = { "" }, { "" }
	for _, row in ipairs(d.power_rows) do
		local name = row.entity and { "entity-name." .. row.key } or { "fork-me-gui.power-kind-" .. row.key }
		group[#group + 1] = { "fork-me-gui.power-row", name, row.n, G.fmt_power(row.w), G.fmt_power(row.per) }
		if #group == 19 then parts[#parts + 1] = group group = { "" } end
	end
	parts[#parts + 1] = group
	if d.supply and d.supply < 0.99 then
		parts[#parts + 1] = { "fork-me-gui.power-supply", math.floor(d.supply * 100) }
	end
	return { "", { "fork-me-gui.power-heading" }, parts }
end

function M.refresh_controller(player, frame)
	local entity = G.entity_of(player, frame)
	if not entity then return false end
	local d = M.controller_data(entity)
	G.find(frame, "fork_me_ctrl_status").caption = { "fork-me-net.status-" .. d.status }
	local stats = G.find(frame, "fork_me_ctrl_stats")
	if d.members then
		local f = G.fmt
		stats.caption = { "fork-me-gui.controller-stats", d.members, d.drives, d.cells, d.fluid_cells, f(d.bytes), f(d.bytes_total),
			d.types, d.types_total, f(d.fbytes), f(d.fbytes_total), d.ftypes, d.ftypes_total, G.fmt_power(d.power) }
	else
		stats.caption = ""
	end
	G.find(frame, "fork_me_ctrl_power").caption = M.power_text(d)
	return true
end

G.window("controller", storing({ open = open_controller, refresh = M.refresh_controller, entities = { "controller" } }))

--------------------------------------------------------------------------------
--- ME Pattern Provider (issue #80: 9 slots for encoded patterns)
--------------------------------------------------------------------------------

function M.provider_data(entity) return autocraft.provider_info(entity) end

--- the sprite of a pattern slot: the recipe of a crafting pattern, else the first output
local function pattern_sprite(d)
	if d.kind == "crafting" and d.recipe and prototypes.recipe[d.recipe] then return "recipe/" .. d.recipe end
	local first = type(d.outputs) == "table" and d.outputs[1]
	local key = type(first) == "table" and first.key
	if type(key) == "string" then
		if key:sub(1, 6) == "fluid/" then
			local name = N.fluid_name(key)
			if prototypes.fluid[name] then return "fluid/" .. name end
		elseif prototypes.item[(N.parse_key(key))] then
			return "item/" .. N.parse_key(key)                  -- (issue #352: a key with a quality)
		end
	end
	return "item/" .. patterns.ENCODED
end
M.pattern_sprite = pattern_sprite

--- Issue #544: the number on a pattern's slot: the amount of its first output (nil: none known)
local function pattern_number(d)
	local def = patterns.normalize(d)
	local first = def and type(def.outputs) == "table" and def.outputs[1]
	local amount = type(first) == "table" and first.amount
	return type(amount) == "number" and amount > 0 and amount or nil
end
M.pattern_number = pattern_number

--- the status line of a slot (LocalisedString)
local function slot_status(d)
	if d.pending then return { "fork-me-pattern.status-pending" } end
	if d.ok then return { "fork-me-pattern.status-ok", d.machines } end
	return { "fork-me-pattern.status-" .. (d.reason or "invalid") }
end
M.slot_status = slot_status

--- the tooltip of a slot: the pattern's inputs and outputs, then what a click does
local function slot_tooltip(d)
	local def = patterns.normalize(d)
	local text = def and patterns.description(def) or { "fork-me-pattern.status-invalid" }
	return { "", text, "\n\n", { d.pending and "fork-me-gui.provider-pending-tooltip" or "fork-me-gui.provider-slot-tooltip" } }
end
M.slot_tooltip = slot_tooltip

local function build_provider_slots(box, entity)
	local info = M.provider_data(entity)
	local t = box.add{ type = "table", column_count = 3 }
	t.style.horizontal_spacing = 8
	t.style.vertical_spacing = 2
	for slot = 1, info.slot_count do
		local d = info.slots[slot]
		local tags = G.act("prov_slot", { slot = slot })
		if d then
			t.add{ type = "sprite-button", sprite = pattern_sprite(d), tooltip = slot_tooltip(d), tags = tags, number = pattern_number(d),
				style = d.pending and "yellow_slot_button" or d.ok and "slot_button" or "red_slot_button" }
		else
			t.add{ type = "sprite-button", style = "slot_button", tooltip = { "fork-me-gui.provider-empty-tooltip" }, tags = tags }
		end
		local name
		if not d then name = { "fork-me-gui.provider-slot-empty" }
		elseif d.kind == "crafting" and d.recipe and prototypes.recipe[d.recipe] then
			name = { "fork-me-pattern.name-crafting", prototypes.recipe[d.recipe].localised_name }
		else
			local first = type(d.outputs) == "table" and d.outputs[1]
			local desc = first and type(first.key) == "string" and autocraft.describe(first.key)
			name = { "fork-me-pattern.name-processing", desc and desc.localised_name or "?" }
		end
		local l = t.add{ type = "label", caption = name }
		l.style.width = 170
		G.label(t, d and slot_status(d) or "", 200)
	end
end

local function build_provider_machines(box, entity)
	local info = M.provider_data(entity)
	if #info.machines == 0 then
		G.label(box, { "fork-me-gui.provider-no-machine" }, WIDTH)
		return
	end
	for _, m in ipairs(info.machines) do
		local row = G.row(box)
		row.add{ type = "sprite", sprite = "entity/" .. m.name }
		local proto = prototypes.entity[m.name]
		local parts = { "", proto and proto.localised_name or m.name }
		if m.recipe and prototypes.recipe[m.recipe] then
			parts[#parts + 1] = { "fork-me-gui.provider-machine-recipe", "[recipe=" .. m.recipe .. "]", prototypes.recipe[m.recipe].localised_name }
		end
		if m.busy then parts[#parts + 1] = { "fork-me-gui.provider-machine-busy", m.busy } end
		G.label(row, parts, WIDTH - 40)
	end
end

local function provider_sig(entity)
	local info = M.provider_data(entity)
	local sig = { tostring(info.network) }
	for slot = 1, info.slot_count do
		local d = info.slots[slot]
		sig[#sig + 1] = d and (tostring(d.id or d.recipe) .. ":" .. tostring(d.ok) .. ":" .. tostring(d.reason) .. ":"
			.. tostring(d.machines) .. ":" .. tostring(d.pending)) or "-"
	end
	local machines = {}
	for _, m in ipairs(info.machines) do machines[#machines + 1] = m.unit .. ":" .. tostring(m.recipe) .. ":" .. tostring(m.busy) end
	return table.concat(sig, ","), table.concat(machines, ",")
end

--- `opts.via`: the unit number of the ME Interface Terminal the window was opened from (issue #336: its reach counts, and a
--- Back button leads to it)
--- Issue #335: the blocking modes in the order of the provider window's drop-down, and the index of a mode
local BLOCKING_MODES = { "off", "blocking", "smart" }
function M.blocking_index(mode)
	for i, m in ipairs(BLOCKING_MODES) do if m == (mode or "off") then return i end end
	return 1
end
--- Issue #429: the lock modes in the order of the drop-down (AE2-Unofficial's LockCraftingMode: none, until the result, while
--- low, while high, until a pulse), and the index of a mode
local LOCK_MODES = { "off", "result", "low", "high", "pulse" }
function M.lock_index(mode)
	for i, m in ipairs(LOCK_MODES) do if m == (mode or "off") then return i end end
	return 1
end
--- Issue #639: the window's drop-down has off, until the result, and "by the circuit network" (any of the circuit modes, which
--- the circuit panel's drop-down chooses: CIRCUIT_LOCKS); its index of a mode
local CIRCUIT_LOCKS = { "low", "high", "pulse" }
function M.window_lock_index(mode)
	if mode == "result" then return 2 end
	for _, m in ipairs(CIRCUIT_LOCKS) do if m == mode then return 3 end end
	return 1
end

local function open_provider(player, entity, opts)
	local via = opts and opts.via
	local _, content = G.open_window(player, "provider", autocraft.get_label(entity) or caption_of(entity),
		{ unit = entity.unit_number, via = via })
	G.back_button(content, via)
	G.label(content, { "fork-me-gui.provider-help" }, WIDTH)
	local row = G.row(content)
	row.add{ type = "label", caption = { "fork-me-gui.priority" }, tooltip = { "fork-me-gui.provider-priority-tooltip" } }
	G.number_field(row, autocraft.get_priority(entity), G.act("prov_priority"), 70, true).tooltip = { "fork-me-gui.provider-priority-tooltip" }
	--- issue #335: the blocking mode (it acts on the chests next to the provider only)
	row = G.row(content)
	row.add{ type = "label", caption = { "fork-me-gui.provider-blocking" }, tooltip = { "fork-me-gui.provider-blocking-tooltip" } }
	row.add{ type = "drop-down", name = "fork_me_prov_blocking", tags = G.act("prov_blocking"),
		tooltip = { "fork-me-gui.provider-blocking-tooltip" },
		items = { { "fork-me-gui.provider-blocking-off" }, { "fork-me-gui.provider-blocking-blocking" }, { "fork-me-gui.provider-blocking-smart" } },
		selected_index = M.blocking_index(autocraft.get_blocking(entity)) }
	--- issue #346: the lock until the result is back, what a locked provider still waits for, and Unlock; issue #429: the lock by
	--- the circuit condition of its connector (the modes of a drop-down)
	row = G.row(content)
	row.add{ type = "label", caption = { "fork-me-gui.provider-lock" }, tooltip = { "fork-me-gui.provider-lock-tooltip" } }
	row.add{ type = "drop-down", name = "fork_me_prov_lock", tags = G.act("prov_lock"), tooltip = { "fork-me-gui.provider-lock-tooltip" },
		items = { { "fork-me-gui.provider-lock-off" }, { "fork-me-gui.provider-lock-result" }, { "fork-me-gui.provider-lock-circuit" } },
		selected_index = M.window_lock_index(autocraft.get_lock(entity)) }
	row = G.row(content, "fork_me_prov_locked_row")
	G.label(row, "", WIDTH - 90, nil, "fork_me_prov_locked")
	row.add{ type = "button", name = "fork_me_prov_unlock", caption = { "fork-me-gui.provider-unlock" },
		tooltip = { "fork-me-gui.provider-unlock-tooltip" }, tags = G.act("prov_unlock") }
	--- issue #156: the card slots (only the Pattern Capacity Card fits), then the patterns: "n of m", a list that scrolls
	row = G.row(content)
	row.add{ type = "label", caption = { "fork-me-gui.cards" }, tooltip = { "fork-me-gui.provider-cards-tooltip" } }
	row.add{ type = "flow", name = "fork_me_prov_cards", direction = "horizontal" }
	G.label(content, "", WIDTH, nil, "fork_me_prov_want")
	G.label(content, "", WIDTH, "caption_label", "fork_me_provider_count")
	G.label(content, "", WIDTH, nil, "fork_me_provider_pending")          -- (issue #558: how many patterns wait)
	G.row(content).add{ type = "button", caption = { "fork-me-gui.provider-return" },     -- (issue #585)
		tooltip = { "fork-me-gui.provider-return-tooltip" }, tags = G.act("prov_return") }
	local scroll = content.add{ type = "scroll-pane", name = "fork_me_provider_scroll", horizontal_scroll_policy = "never" }
	scroll.style.maximal_height = 380
	scroll.add{ type = "flow", name = "fork_me_provider_slots", direction = "vertical" }
	content.add{ type = "line" }
	G.heading(content, { "fork-me-gui.provider-machines" })
	content.add{ type = "flow", name = "fork_me_provider_machines", direction = "vertical" }
	G.label(content, "", WIDTH, nil, "fork_me_provider_status")
	M.refresh_provider(player, G.window_of(player))
end

function M.refresh_provider(player, frame)
	local entity = G.entity_of(player, frame)
	if not entity then return false end
	local slots_sig, machines_sig = provider_sig(entity)
	local pinfo = M.provider_data(entity)
	block_slots(frame, "fork_me_prov_cards", autocraft.provider_inventory(entity), 1, pinfo.card_slots, function(_, st)
		return { st.valid_for_read and "fork-me-gui.card-slot-tooltip" or "fork-me-gui.card-slot-empty" }
	end)
	local want = {}
	for _, name in ipairs(pinfo.want or {}) do want[#want + 1] = "[item=" .. name .. "]" end
	G.find(frame, "fork_me_prov_want").caption = #want > 0 and { "fork-me-gui.cards-wanted", table.concat(want, " ") } or ""
	G.find(frame, "fork_me_provider_count").caption = { "fork-me-gui.provider-count", pinfo.filled, pinfo.slot_count }
	local pend = G.find(frame, "fork_me_provider_pending")
	if pend then pend.caption = pinfo.pending > 0 and { "fork-me-gui.provider-pending", pinfo.pending } or "" end
	local dd = G.find(frame, "fork_me_prov_blocking")          -- (issue #335: set elsewhere, by a paste or another player)
	local index = M.blocking_index(pinfo.blocking)
	if dd and dd.selected_index ~= index then dd.selected_index = index end
	local lock = G.find(frame, "fork_me_prov_lock")            -- (issues #346, #429)
	local li = M.window_lock_index(pinfo.lock)
	if lock and lock.selected_index ~= li then lock.selected_index = li end
	local locked_row = G.find(frame, "fork_me_prov_locked_row")
	if locked_row then
		locked_row.visible = pinfo.locked ~= nil or pinfo.clocked == true
		G.find(frame, "fork_me_prov_locked").caption = pinfo.locked and M.locked_text(pinfo.locked)
			or pinfo.clocked and M.circuit_locked_text(entity, pinfo.lock) or ""   -- (issue #651: the condition that locks it)
	end
	rebuild(frame, "fork_me_provider_slots", slots_sig, function(box) build_provider_slots(box, entity) end)
	rebuild(frame, "fork_me_provider_machines", machines_sig, function(box) build_provider_machines(box, entity) end)
	refresh_side(frame, entity)                                -- (issue #639)
	local info = M.provider_data(entity)
	G.find(frame, "fork_me_provider_status").caption = info.network and "" or { "fork-me-net.status-no-network" }
	return true
end

--- the reasons of a refused card are the windows' own (fork-me-gui.refused-*), the others the network module's
local PROVIDER_CARD_REASONS = { ["not-here"] = true, limit = true, full = true, ["patterns-above"] = true }
G.window("provider", { open = open_provider, refresh = M.refresh_provider, entities = { "provider" },
	shift = function(entity, stack)                    -- an encoded pattern into the first free slot, a card into a card slot (issue #156)
		if stack.valid_for_read and N.card_kind(stack.name) then return autocraft.provider_shift_in(entity, stack) end
		local _, why = autocraft.insert_pattern(entity, stack)
		return why
	end,
	click = function(entity, slot, cursor, inv, shift) return autocraft.provider_card_click(entity, slot, cursor, inv, shift) end,
	message = function(why)
		if PROVIDER_CARD_REASONS[why] then return { "fork-me-gui.refused-" .. why } end
		return G.net_message(why)
	end })

G.on("prov_slot", function(event, player, el)
	if event.name ~= defines.events.on_gui_click then return end
	local entity = window_entity(player)
	if not entity then return end
	local cursor, inv, remote = G.hand(player)
	local why, out = autocraft.provider_click(cursor, inv, entity, el.tags.slot, event.shift or remote)
	flying(player, why)
	if remote and out then G.moved_text(player) end
	G.refresh_one(player)
end)

--- Issue #651: the status of a block switched off by its conditions ("circuit-off", the visits' word for both) as the one that
--- does it: "circuit-off", "logistic-off" or "no-logistic-network" (fork-me-connector.lua M.off_cause); any other status as it is
function M.cond_status(entity, status)
	if status ~= "circuit-off" then return status end
	local cause = Conn.off_cause(entity)
	if cause == "logistic" then return "logistic-off" end
	if cause == "no-logistic-network" then return cause end
	return status
end

--- Issue #651: the line of a provider locked by its conditions (lock mode `mode`: "low", "high", "pulse"), naming the conditions
--- that lock it: "low" the one that does not hold (fork-me-connector.lua M.off_cause), "high" and "pulse" those switched on
function M.circuit_locked_text(entity, mode)
	local suffix = ""
	if mode == "low" then
		local cause = Conn.off_cause(entity)
		if cause == "logistic" or cause == "no-logistic-network" then suffix = "-" .. cause end
	else
		local cl, ll = Conn.levels(entity)
		if ll ~= nil then suffix = cl ~= nil and "-both" or "-logistic" end
	end
	return { "fork-me-gui.provider-locked-" .. mode .. suffix }
end

--- Issue #346: what a locked provider still waits for: "Locked until these are back: 12 [item=pipe]"
function M.locked_text(locked)
	local keys = {}
	for key in pairs(locked) do keys[#keys + 1] = key end
	table.sort(keys)
	local parts = {}
	for _, key in ipairs(keys) do
		local icon = key:sub(1, 6) == "fluid/" and ("[fluid=" .. key:sub(7) .. "]") or ("[item=" .. key .. "]")
		parts[#parts + 1] = G.fmt(locked[key]) .. " " .. icon
	end
	return { "fork-me-gui.provider-locked", table.concat(parts, ", ") }
end

G.on("prov_lock", function(event, player, el)
	if event.name ~= defines.events.on_gui_selection_state_changed then return end
	local entity = window_entity(player)
	if not entity then return end
	local i = el.selected_index
	if i == 3 then                                       -- (issue #639: by the circuit; a circuit mode set stays, else "low")
		if M.window_lock_index(autocraft.get_lock(entity)) ~= 3 then autocraft.set_lock(entity, "low") end
	else
		autocraft.set_lock(entity, i == 2 and "result" or nil)
	end
	G.refresh_one(player)
end)

--- issue #639: the circuit panel's lock mode: none (a circuit mode set goes off; "until the result" stays), or a circuit mode
G.on("prov_clock", function(event, player, el)
	if event.name ~= defines.events.on_gui_selection_state_changed then return end
	local entity = window_entity(player)
	if not entity then return end
	local mode = CIRCUIT_LOCKS[el.selected_index - 1]
	if mode then autocraft.set_lock(entity, mode)
	elseif M.window_lock_index(autocraft.get_lock(entity)) == 3 then autocraft.set_lock(entity, nil) end
	G.refresh_one(player)
end)

G.on("prov_unlock", function(event, player)
	if event.name ~= defines.events.on_gui_click then return end
	local entity = window_entity(player)
	if entity then autocraft.unlock(entity) end
	G.refresh_one(player)
end)

--- Issue #585: "Return all patterns": the provider's patterns go into its network (what does not fit stays)
G.on("prov_return", function(event, player)
	if event.name ~= defines.events.on_gui_click then return end
	local entity = window_entity(player)
	if not entity then return end
	local moved, left = autocraft.return_patterns(entity)
	local text
	if not moved then text = G.net_message(left)
	elseif left > 0 then text = { "fork-me-gui.provider-returned-full", moved, left }
	else text = { "fork-me-gui.provider-returned", moved } end
	player.create_local_flying_text{ text = text, create_at_cursor = true }
	G.refresh_one(player)
end)

G.on("prov_blocking", function(event, player, el)
	if event.name ~= defines.events.on_gui_selection_state_changed then return end
	local entity = window_entity(player)
	if entity then autocraft.set_blocking(entity, BLOCKING_MODES[el.selected_index]) end
	G.refresh_one(player)
end)

G.on("prov_priority", function(event, player, el)
	if event.name ~= defines.events.on_gui_text_changed and event.name ~= defines.events.on_gui_confirmed then return end
	local entity = window_entity(player)
	if entity then autocraft.set_priority(entity, tonumber(el.text) or 0) end
end)

--------------------------------------------------------------------------------
--- a crafting block (issue #6): the window of its Crafting CPU (any block of it)
--------------------------------------------------------------------------------

function M.crafting_cpu_data(entity) return autocraft.group_info(entity) end

--- the window's title (issue #151): the Crafting CPU's name, the same whichever block of it was clicked; a group that is no
--- CPU is "Crafting blocks"
function M.crafting_cpu_title(d)
	if d and d.status == "ok" then return { "fork-me-gui.ccpu-title", d.id } end
	return { "fork-me-gui.ccpu-title-none" }
end

--- the value labels of the facts table, by name
local CCPU_FACTS = { "size", "storage", "coprocessors", "monitors" }

--- Issue #350: the CPU modes in the order of the window's drop-down, and the index of a mode
M.CCPU_MODES = { "all", "player", "automation" }
function M.ccpu_mode_index(mode)
	for i, m in ipairs(M.CCPU_MODES) do if m == (mode or "all") then return i end end
	return 1
end

local function open_crafting_cpu(player, entity)
	local d = M.crafting_cpu_data(entity)
	local _, content = G.open_window(player, "crafting-cpu", M.crafting_cpu_title(d), { unit = entity.unit_number })
	G.label(content, "", WIDTH, nil, "fork_me_ccpu_status").tooltip = { "fork-me-gui.ccpu-help" }
	local why = G.label(content, "", WIDTH, nil, "fork_me_ccpu_why")
	why.visible = false
	local facts = content.add{ type = "table", name = "fork_me_ccpu_facts", column_count = 2 }
	facts.style.horizontally_stretchable = true
	facts.style.column_alignments[2] = "right"
	for _, key in ipairs(CCPU_FACTS) do
		facts.add{ type = "label", caption = { "fork-me-gui.ccpu-" .. key } }
		local v = facts.add{ type = "label", name = "fork_me_ccpu_" .. key }
		v.style.horizontally_stretchable = true
		v.style.horizontal_align = "right"
	end
	--- issue #350 (AE2-Unofficial's CraftingAllow): which requests the CPU takes
	local row = G.row(content)
	row.add{ type = "label", caption = { "fork-me-gui.ccpu-mode" }, tooltip = { "fork-me-gui.ccpu-mode-tooltip" } }
	row.add{ type = "drop-down", name = "fork_me_ccpu_mode", tags = G.act("ccpu_mode"), tooltip = { "fork-me-gui.ccpu-mode-tooltip" },
		items = { { "fork-me-gui.ccpu-mode-all" }, { "fork-me-gui.ccpu-mode-player" }, { "fork-me-gui.ccpu-mode-automation" } },
		selected_index = M.ccpu_mode_index(d and d.mode) }
	local bar = content.add{ type = "progressbar", name = "fork_me_ccpu_bar", value = 0 }
	bar.style.horizontally_stretchable = true
	content.add{ type = "flow", name = "fork_me_ccpu_parts", direction = "horizontal" }
	G.heading(content, { "fork-me-gui.ccpu-job" })
	content.add{ type = "table", name = "fork_me_ccpu_job", column_count = 5 }
	M.refresh_crafting_cpu(player, G.window_of(player))
end

function M.refresh_crafting_cpu(player, frame)
	local entity = G.entity_of(player, frame)
	if not entity then return false end
	local d = M.crafting_cpu_data(entity)
	if not d then return false end
	--- the title follows the group (a block added or removed can change its number or make it a CPU)
	local title = G.find(frame, "fork_me_title")                 -- (issue #639: the title bar is in the frame's window part)
	if title and title.type == "label" then title.caption = M.crafting_cpu_title(d) end
	local status, why
	if d.status == "not-rectangle" then
		status, why = "not-cpu", { "fork-me-gui.ccpu-not-rectangle", d.blocks, d.width, d.height }
	elseif d.status == "no-storage" then
		status, why = "not-cpu", { "fork-me-gui.ccpu-no-storage" }
	elseif not d.network then
		status, why = "no-network", { "fork-me-net.status-no-network" }
	elseif not d.working then
		status, why = "no-network", { "fork-me-gui.ccpu-not-working" }
	else
		status = d.job and "working" or "idle"
	end
	G.find(frame, "fork_me_ccpu_status").caption = { "fork-me-gui.ccpu-status-" .. status }
	local wl = G.find(frame, "fork_me_ccpu_why")
	wl.visible = why ~= nil
	wl.caption = why or ""
	G.find(frame, "fork_me_ccpu_size").caption = { "fork-me-gui.ccpu-size-value", d.width, d.height, d.blocks }
	G.find(frame, "fork_me_ccpu_storage").caption = { "fork-me-gui.ccpu-storage-value", G.fmt(d.used), G.fmt(d.bytes) }
	G.find(frame, "fork_me_ccpu_coprocessors").caption = { "fork-me-gui.ccpu-coprocessors-value", d.coprocessors, d.speed }
	G.find(frame, "fork_me_ccpu_monitors").caption = tostring(d.monitors)
	local mode = G.find(frame, "fork_me_ccpu_mode")
	if mode then
		mode.enabled = d.status == "ok"
		local i = M.ccpu_mode_index(d.mode)
		if mode.selected_index ~= i then mode.selected_index = i end
	end
	--- the blocks of the CPU by type as icons with their counts (rebuilt only when the counts change)
	local pf = G.find(frame, "fork_me_ccpu_parts")
	local psig = {}
	for _, part in ipairs(d.parts or {}) do psig[#psig + 1] = part.name .. "=" .. part.count end
	psig = table.concat(psig, ",")
	if pf.tags.sig ~= psig then
		pf.tags = { sig = psig }
		pf.clear()
		for _, part in ipairs(d.parts or {}) do
			local b = pf.add{ type = "sprite-button", style = "slot_button", sprite = "item/" .. part.name, number = part.count,
				tooltip = { "entity-name." .. part.name }, ignored_by_interaction = true }
			b.tags = {}
		end
	end
	G.find(frame, "fork_me_ccpu_bar").value = d.bytes > 0 and math.min(1, d.used / d.bytes) or 0
	local jobs = {}
	local j = d.job
	if j then
		jobs[1] = { id = j.id, item = j.item, amount = j.amount, status = j.closing and (j.closing == "done" and "delivering" or "cancelling") or j.status,
			wait = j.wait, done = j.done, total = j.total, bytes = j.bytes,
			active = not j.closing and (j.status == "queued" or j.status == "running") }
	end
	local t = G.find(frame, "fork_me_ccpu_job")
	local sig = j and (j.id .. ":" .. tostring(jobs[1].status) .. ":" .. tostring(j.wait) .. ":" .. j.done) or "none"
	if t.tags.sig ~= sig then
		t.tags = { sig = sig }
		terminal.job_rows(t, jobs)
		if not j then t.add{ type = "label", caption = { "fork-me-gui.ccpu-idle" } } end
	end
	return true
end

G.window("crafting-cpu", storing({ open = open_crafting_cpu, refresh = M.refresh_crafting_cpu, entities = { "crafting" } }))

G.on("ccpu_mode", function(event, player, el)
	if event.name ~= defines.events.on_gui_selection_state_changed then return end
	local entity = G.entity_of(player, G.window_of(player))
	if entity then autocraft.set_cpu_mode(entity, M.CCPU_MODES[el.selected_index]) end
	G.refresh_one(player)
end)

--------------------------------------------------------------------------------
--- ME Level Maintainer
--------------------------------------------------------------------------------

function M.maintainer_data(entity)
	if not (entity and entity.valid and N.kind_of(entity.name) == "maintainer") then return nil end
	if not circuit.get_maintainer(entity) then circuit.set_maintainer(entity) end
	local d = circuit.get_maintainer(entity)
	d.condition = circuit.get_condition(entity)
	return d
end

--- the target button of row `row` (issue #351; default 1): a key (an item or a fluid), nil clears it
function M.set_maintainer_target(entity, key, row)
	return circuit.set_maintainer(entity, key or false, nil, nil, row or 1)
end

local MAINT_ROWS = 5                    -- (issue #351: the rows of fork-me-circuit.lua's MAX_ROWS)

local function open_maintainer(player, entity)
	local d = M.maintainer_data(entity)
	local _, content = G.open_window(player, "maintainer", caption_of(entity), { unit = entity.unit_number })
	G.label(content, { "fork-me-circuit.maintainer-help" }, WIDTH)
	--- issue #351: the rows (GTNH's level maintainer: 5 slots), each a resource, the amount to keep, a batch (at most this
	--- much per job, 0 the whole difference), the amount from the circuit, and its stock and status
	local t = content.add{ type = "table", name = "fork_me_maint_rows", column_count = 4 }
	for _, h in ipairs({ "row-resource", "maintainer-keep", "row-batch", "row-status" }) do
		t.add{ type = "label", caption = { "fork-me-circuit." .. h }, style = "caption_label",
			tooltip = { "fork-me-circuit." .. h .. "-tooltip" } }
	end
	for i = 1, MAINT_ROWS do
		local r = d.rows and d.rows[i] or {}
		t.add{ type = "flow", name = "fork_me_maint_target_" .. i }
		G.number_field(t, r.amount or 0, G.act("maint_amount", { row = i }), 90)
		G.number_field(t, r.batch or 0, G.act("maint_batch", { row = i }), 70)
		t.add{ type = "label", name = "fork_me_maint_row_" .. i }
	end
	--- (issue #639: the amounts from the circuit, "craft what the circuit asks" and the conditions are in the panel)
	content.add{ type = "line" }
	G.label(content, "", WIDTH, nil, "fork_me_maint_status")
	M.refresh_maintainer(player, G.window_of(player))
end

function M.refresh_maintainer(player, frame)
	local entity = G.entity_of(player, frame)
	if not entity then return false end
	local d = M.maintainer_data(entity)
	for i = 1, MAINT_ROWS do
		local r = d.rows and d.rows[i] or {}
		rebuild(frame, "fork_me_maint_target_" .. i, r.key or "-", function(box)
			G.key_button(box, r.key, G.act("maint_target", { row = i }), { "fork-me-circuit.maintainer-target-tooltip" }).style.size = 40
		end)
		--- issue #544: the row's button shows the stock and, above it, the amount to keep (a fluid filter of one temperature
		--- keeps its degrees as the number)
		local box = G.find(frame, "fork_me_maint_target_" .. i)
		local b = box and box.children[1]
		if b and r.key and not (r.key:sub(1, 6) == "fluid/" and r.key:find("@%-?%d+$")) then
			local stock, keep = math.floor(r.stock or 0), r.target or r.amount
			if b.number ~= stock then b.number = stock end
			if b.secondary_number ~= keep then b.secondary_number = keep end
		end
		local rl = G.find(frame, "fork_me_maint_row_" .. i)
		if rl then
			rl.caption = r.key and { "", G.fmt(r.stock or 0), " / ", G.fmt(r.target or r.amount or 0), "  ", circuit.row_status(r) } or ""
		end
	end
	refresh_side(frame, entity)                                -- (issue #639: first, it holds the line below)
	local stock = G.find(frame, "fork_me_maint_stock")          -- (issue #639: in the circuit panel, while it is there)
	if not stock then
	elseif d.circuit_all then
		--- the rows of the signals: their resources and stock
		local parts = { "" }
		for i, r in ipairs(d.crows or {}) do
			if i > 8 then parts[#parts + 1] = " ..." break end
			local desc = autocraft.describe(r.key)
			parts[#parts + 1] = { "", i > 1 and ", " or "", desc and desc.localised_name or r.key, " ", G.fmt(r.stock or 0), "/",
				G.fmt(r.target or 0) }
		end
		stock.caption = #parts > 1 and { "fork-me-circuit.maintainer-circuit-rows", parts } or ""
	else
		stock.caption = ""
	end
	G.find(frame, "fork_me_maint_status").caption = circuit.maintainer_status(entity)
	return true
end

G.window("maintainer", storing({ open = open_maintainer, refresh = M.refresh_maintainer, entities = { "maintainer" } }))

G.on("maint_target", function(event, player, el)
	if event.name ~= defines.events.on_gui_click then return end
	local entity = window_entity(player)
	if not entity then return end
	local row = el.tags.row or 1
	if right_click(event) then
		M.set_maintainer_target(entity, nil, row)
		G.refresh_one(player)
		return
	end
	local r = (M.maintainer_data(entity).rows or {})[row] or {}
	key_picker(player, "maint_target", { unit = entity.unit_number, row = row }, r.key, true)   -- (issue #352: with its quality)
end)

--- issue #70: the target is an item or a fluid; issue #352: an item with its quality
picker.on_confirm("maint_target", function(player, data, choice)
	local entity = window_entity(player)
	if not (entity and entity.unit_number == data.unit) then return end
	local key = picker.key_of(choice, true)
	if key then M.set_maintainer_target(entity, key, data.row) else refused_choice(player) end
	G.refresh_one(player)
end)

G.on("maint_amount", function(event, player, el)
	if event.name ~= defines.events.on_gui_text_changed and event.name ~= defines.events.on_gui_confirmed then return end
	local entity = window_entity(player)
	if entity then circuit.set_maintainer(entity, nil, tonumber(el.text) or 0, nil, el.tags.row or 1) end
end)

--- issue #351: a row's batch
G.on("maint_batch", function(event, player, el)
	if event.name ~= defines.events.on_gui_text_changed and event.name ~= defines.events.on_gui_confirmed then return end
	local entity = window_entity(player)
	if entity then circuit.set_maintainer(entity, nil, nil, nil, el.tags.row or 1, tonumber(el.text) or 0) end
end)

G.on("maint_circuit", function(event, player, el)
	if event.name ~= defines.events.on_gui_checked_state_changed then return end
	local entity = window_entity(player)
	if entity then circuit.set_maintainer(entity, nil, nil, el.state, el.tags.row or 1) G.refresh_one(player) end
end)

--- issue #639: the maintainer's logistic condition (the lamp's own)
local function set_maint_logistic(player, field, value)
	local entity = window_entity(player)
	if not entity then return end
	local l = circuit.get_logistic(entity)
	if not l then return end
	if field == "on" then circuit.set_logistic(entity, value)
	else
		local c = l.cond
		c[field] = value
		if field == "second_signal" then c.constant = not value and (c.constant or 0) or nil end
		circuit.set_logistic(entity, nil, c)
	end
	G.refresh_one(player)
end
G.on("maint_lcond_on", function(event, player, el)
	if event.name ~= defines.events.on_gui_checked_state_changed then return end
	set_maint_logistic(player, "on", el.state)
end)
G.on("maint_lcond_signal", function(event, player, el)
	if event.name ~= defines.events.on_gui_elem_changed then return end
	set_maint_logistic(player, el.tags.which == "second" and "second_signal" or "first_signal", el.elem_value or nil)
end)
G.on("maint_lcond_cmp", function(event, player, el)
	if event.name ~= defines.events.on_gui_selection_state_changed then return end
	set_maint_logistic(player, "comparator", circuit.COMPARATORS[el.selected_index])
end)
G.on("maint_lcond_const", function(event, player, el)
	if event.name ~= defines.events.on_gui_text_changed and event.name ~= defines.events.on_gui_confirmed then return end
	local entity = window_entity(player)
	local l = entity and circuit.get_logistic(entity)
	if not l then return end
	l.cond.constant = math.floor(tonumber(el.text) or 0)
	circuit.set_logistic(entity, nil, l.cond)                 -- (no refresh: the field keeps its focus)
end)

--- issue #351: craft what the circuit asks
G.on("maint_circuit_all", function(event, player, el)
	if event.name ~= defines.events.on_gui_checked_state_changed then return end
	local entity = window_entity(player)
	if entity then circuit.set_circuit_all(entity, el.state) G.refresh_one(player) end
end)

G.on("maint_cond_on", function(event, player, el)
	if event.name ~= defines.events.on_gui_checked_state_changed then return end
	local entity = window_entity(player)
	if entity then circuit.set_condition(entity, el.state) G.refresh_one(player) end
end)

G.on("maint_cond_signal", function(event, player, el)
	if event.name ~= defines.events.on_gui_elem_changed then return end
	local entity = window_entity(player)
	if entity then circuit.set_condition(entity, nil, el.elem_value or false) end
end)

G.on("maint_cond_cmp", function(event, player, el)
	if event.name ~= defines.events.on_gui_selection_state_changed then return end
	local entity = window_entity(player)
	if entity then circuit.set_condition(entity, nil, nil, circuit.COMPARATORS[el.selected_index]) end
end)

G.on("maint_cond_const", function(event, player, el)
	if event.name ~= defines.events.on_gui_text_changed and event.name ~= defines.events.on_gui_confirmed then return end
	local entity = window_entity(player)
	if entity then circuit.set_condition(entity, nil, nil, nil, tonumber(el.text) or 0) end
end)

--------------------------------------------------------------------------------
--- ME Circuit Interface
--------------------------------------------------------------------------------

local CIRCUIT_FILTERS = 20

function M.circuit_data(entity)
	if not (entity and entity.valid and N.kind_of(entity.name) == "circuit") then return nil end
	if not circuit.get_circuit(entity) then circuit.set_circuit_filters(entity, {}) end
	local d = circuit.get_circuit(entity)
	d.enabled = circuit.get_circuit_enabled(entity)
	return d
end

--- the filter button `index`: `key` (nil: remove) replaces that filter; the list stays packed
function M.set_circuit_filter(entity, index, key)
	local d = M.circuit_data(entity)
	if not d then return false end
	local out = {}
	for i = 1, math.max(#d.filters, index) do
		local k
		if i == index then k = key else k = d.filters[i] end
		if k then out[#out + 1] = k end
	end
	return circuit.set_circuit_filters(entity, out)
end

local function open_circuit(player, entity)
	local d = M.circuit_data(entity)
	local _, content = G.open_window(player, "circuit", caption_of(entity), { unit = entity.unit_number })
	G.label(content, { "fork-me-circuit.circuit-help" }, WIDTH)
	content.add{ type = "switch", switch_state = d.enabled and "right" or "left", left_label_caption = { "fork-me-gui.off" },
		right_label_caption = { "fork-me-gui.on" }, tags = G.act("circ_on") }
	--- issue #809: the output mode, the network's contents (left) or what its failed crafting starts lack (right)
	content.add{ type = "switch", name = "fork_me_circ_mode", switch_state = d.mode == "missing" and "right" or "left",
		left_label_caption = { "fork-me-circuit.circuit-mode-contents" },
		left_label_tooltip = { "fork-me-circuit.circuit-mode-contents-tooltip" },
		right_label_caption = { "fork-me-circuit.circuit-mode-missing" },
		right_label_tooltip = { "fork-me-circuit.circuit-mode-missing-tooltip" }, tags = G.act("circ_mode") }
	content.add{ type = "flow", name = "fork_me_circ_filters", direction = "vertical" }
	G.label(content, "", WIDTH, nil, "fork_me_circ_status")
	M.refresh_circuit(player, G.window_of(player))
end

function M.refresh_circuit(player, frame)
	local entity = G.entity_of(player, frame)
	if not entity then return false end
	local d = M.circuit_data(entity)
	rebuild(frame, "fork_me_circ_filters", table.concat(d.filters, ","), function(box)
		local t = box.add{ type = "table", column_count = 10, style = "filter_slot_table" }
		for i = 1, math.min(CIRCUIT_FILTERS, #d.filters + 1) do
			G.key_button(t, d.filters[i], G.act("circ_filter", { index = i }), { "fork-me-gui.key-slot-tooltip" })
		end
	end)
	local mode = G.find(frame, "fork_me_circ_mode")            -- (issue #809: a paste may have changed it)
	local side = d.mode == "missing" and "right" or "left"
	if mode and mode.switch_state ~= side then mode.switch_state = side end
	local status = G.find(frame, "fork_me_circ_status")
	if not d.network then status.caption = { "fork-me-circuit.circuit-no-network" }
	elseif d.mode == "missing" then
		status.caption = d.signals > 0 and { "fork-me-circuit.circuit-missing", d.signals } or { "fork-me-circuit.circuit-missing-none" }
	elseif #d.filters == 0 then status.caption = { "fork-me-circuit.circuit-all", d.signals }
	else status.caption = { "fork-me-circuit.circuit-filtered", d.signals } end
	return true
end

G.window("circuit", storing({ open = open_circuit, refresh = M.refresh_circuit, entities = { "circuit" } }))

G.on("circ_filter", function(event, player, el)
	if event.name ~= defines.events.on_gui_click then return end
	local entity = window_entity(player)
	if not entity then return end
	local index = el.tags.index
	local key = M.circuit_data(entity).filters[index]
	if right_click(event) then
		if key then M.set_circuit_filter(entity, index, nil) G.refresh_one(player) end
		return
	end
	key_picker(player, "circ_filter", { unit = entity.unit_number, index = index }, key, false)
end)

picker.on_confirm("circ_filter", function(player, data, choice)
	local entity = window_entity(player)
	if not (entity and entity.unit_number == data.unit) then return end
	local key = picker.key_of(choice, false)
	if key then M.set_circuit_filter(entity, data.index, key) else refused_choice(player) end
	G.refresh_one(player)
end)

G.on("circ_on", function(event, player, el)
	if event.name ~= defines.events.on_gui_switch_state_changed then return end
	local entity = window_entity(player)
	if entity then circuit.set_circuit_enabled(entity, el.switch_state == "right") end
end)

--- issue #809: the output mode
G.on("circ_mode", function(event, player, el)
	if event.name ~= defines.events.on_gui_switch_state_changed then return end
	local entity = window_entity(player)
	if not entity then return end
	circuit.set_circuit_mode(entity, el.switch_state == "right" and "missing" or "contents")
	G.refresh_one(player)
end)

--------------------------------------------------------------------------------
--- ME Interface (issue #3: config rows with items or fluids, the four fluid sides)
--------------------------------------------------------------------------------

local SIDE_NAMES = { "north", "east", "south", "west" }

function M.interface_data(entity) return io.get_interface(entity) end

--- a config row: the item button (`elem`: { name, quality } or nil) and its amount (nil: keep it / one stack)
function M.set_interface_item(entity, i, elem, amount)
	if elem then return io.set_interface_slot(entity, i, elem.name, elem.quality or "normal", amount) end
	return io.set_interface_slot(entity, i, nil)
end

--- a config row from the picker's choice (issue #70: { kind = "item" or "fluid", name, quality }; anything else is
--- refused, nothing changes). Returns what io.set_interface_key returns, or false.
function M.set_interface_choice(entity, i, choice, amount)
	local key = picker.key_of(choice, true)
	if not key then return false end
	return io.set_interface_key(entity, i, key, amount)
end

--- issue #161: a status line with the hint that the block imports a fluid the network holds at many temperatures
--- (`fmix` = { fluid, number }, nil: the status alone)
function M.mix_status(status, fmix)
	if not fmix then return status end
	return { "", status, "\n", { "fork-me-gui.fluid-mixed", "[fluid=" .. fmix[1] .. "]", tostring(fmix[2]) } }
end

local function open_interface(player, entity, opts)
	local via = opts and opts.via                   -- (issue #336: opened from an ME Interface Terminal)
	local _, content = G.open_window(player, "interface", caption_of(entity), { unit = entity.unit_number, via = via })
	G.back_button(content, via)
	G.label(content, { "fork-me-gui.interface-help" }, WIDTH)
	local row = G.row(content)                        -- issue #17: the interface's priority
	row.add{ type = "label", caption = { "fork-me-gui.priority" }, tooltip = { "fork-me-gui.interface-priority-tooltip" } }
	G.number_field(row, io.get_interface_priority(entity), G.act("if_priority"), 70, true).tooltip = { "fork-me-gui.interface-priority-tooltip" }
	--- issue #196: the card slots (only the Interface Capacity Card fits), the rows in a list that scrolls when cards add rows
	row = G.row(content)
	row.add{ type = "label", caption = { "fork-me-gui.cards" }, tooltip = { "fork-me-gui.interface-cards-tooltip" } }
	row.add{ type = "flow", name = "fork_me_if_cards", direction = "horizontal" }
	G.label(content, "", WIDTH, nil, "fork_me_if_want")
	G.label(content, "", WIDTH, nil, "fork_me_if_kept")
	G.label(content, "", WIDTH, nil, "fork_me_if_craft")      -- issue #411: the Crafting Card
	--- (issue #639: the rows from the circuit and the conditions are in the circuit and logistic network panel)
	local scroll = content.add{ type = "scroll-pane", name = "fork_me_if_scroll", horizontal_scroll_policy = "never" }
	scroll.style.maximal_height = 300
	scroll.add{ type = "flow", name = "fork_me_if_config", direction = "vertical" }
	content.add{ type = "button", caption = { "fork-me-gui.interface-clear" }, tooltip = { "fork-me-gui.interface-clear-tooltip" },
		tags = G.act("if_clear") }                          -- (issue #678)
	G.heading(content, { "fork-me-gui.interface-sides" })
	content.add{ type = "flow", name = "fork_me_if_sides", direction = "vertical" }
	G.heading(content, { "fork-me-gui.interface-contents" })
	local grid = G.grid(content, 9, "fork_me_if_items")
	grid.parent.style.minimal_width = 40 * 9 + 12
	G.heading(content, { "fork-me-gui.interface-fluids" })        -- issue #311: the fluids its sides hold
	content.add{ type = "flow", name = "fork_me_if_fluids", direction = "vertical" }
	G.label(content, "", WIDTH, nil, "fork_me_if_status")
	content.add{ type = "button", caption = { "fork-me-gui.interface-inventory" }, tags = G.act("if_inventory") }
	M.refresh_interface(player, G.window_of(player))
end

local function config_sig(config, slots)
	local out = {}
	for i = 1, slots do
		local c = config[i]
		out[i] = c and io.row_key(c) or "-"            -- not the amounts: their fields keep the focus
	end
	return table.concat(out, ",")
end

--- the values of a side's drop-down: "import", "off", then the fluid rows; and the selected index
local function side_choices(d, side)
	local values, items = { "import", "off" }, { { "fork-me-gui.interface-side-import" }, { "fork-me-gui.interface-side-off" } }
	local selected = d.sides[side] == "off" and 2 or 1
	for i = 1, d.slots do
		local c = d.config[i]
		if c and c.type == "fluid" then
			values[#values + 1] = i
			items[#items + 1] = { "fork-me-gui.interface-side-row", i, "[fluid=" .. c.name .. "]", (G.fluid_label(io.row_key(c))) }
			if d.sides[side] == i then selected = #values end
		end
	end
	return values, items, selected
end

--- Issue #311: the sides that hold fluid, in side order (a fluid in two sides is two entries: each side has a tank of
--- its own): { side, key (with its temperature when not the default), name, amount (issue #626: what its tank and pipes
--- hold together, the amount a fluid row counts), fill (0..1 of the side's volume, the most a row keeps), tank (what its
--- tank holds of it; nil when the pipes hold none, or nothing is connected) }
function M.interface_fluid_entries(d)
	local out = {}
	for s = 1, io.SIDES do
		local f = d.fluids[s]
		if f and f.name and prototypes.fluid[f.name] then
			local pipes = f.connected and f.segment and f.segment > f.amount + 1
			local amount = pipes and f.segment or f.amount
			out[#out + 1] = { side = s, key = N.fluid_key(f.name, f.temperature), name = f.name, amount = amount,
				fill = d.volume > 0 and math.min(1, amount / d.volume) or 0, tank = pipes and f.amount or nil }
		end
	end
	return out
end

local function percent(fill) return tostring(math.floor(fill * 100)) end

--- the fluid section of the interface window: built anew when a side starts or stops holding a fluid or holds another
--- one (or the same at another temperature), the amounts set in place (G.slot_amount) at every refresh
local function refresh_interface_fluids(frame, d)
	local box = G.find(frame, "fork_me_if_fluids")
	if not box then return end
	local entries = M.interface_fluid_entries(d)
	local sig = {}
	for i, e in ipairs(entries) do sig[i] = e.side .. "=" .. e.key end
	rebuild(frame, "fork_me_if_fluids", table.concat(sig, ","), function(flow)
		if #entries == 0 then
			G.label(flow, { "fork-me-gui.interface-fluids-none" }, WIDTH)
			return
		end
		local t = flow.add{ type = "table", column_count = 4 }
		t.style.horizontal_spacing = 8
		for _, e in ipairs(entries) do
			t.add{ type = "label", caption = { "fork-me-gui.interface-side-" .. SIDE_NAMES[e.side] } }
			local b = G.slot(t, e.key, e.amount)
			b.name = "fork_me_if_fluid_" .. e.side
			b.elem_tooltip = { type = "fluid", name = e.name }            -- the game's fluid tooltip
			t.add{ type = "progressbar", name = "fork_me_if_fbar_" .. e.side }.style.width = 90
			G.label(t, "", 220, nil, "fork_me_if_ftext_" .. e.side)
		end
	end)
	for _, e in ipairs(entries) do
		local s = e.side
		local b = G.find(box, "fork_me_if_fluid_" .. s)
		if b then
			local tank = e.tank and { "fork-me-gui.interface-fluid-tank", G.fmt(e.tank) } or ""
			G.slot_amount(b, e.key, e.amount, { "", "\n", { "fork-me-gui.interface-fluid-tooltip",
				{ "fork-me-gui.interface-side-" .. SIDE_NAMES[s] }, G.fmt(d.volume) }, e.tank and "\n" or "", tank })
			G.find(box, "fork_me_if_fbar_" .. s).value = e.fill
			G.find(box, "fork_me_if_ftext_" .. s).caption = { "", { "fork-me-gui.interface-fluid-fill", (G.fluid_label(e.key)),
				G.fmt(e.amount), G.fmt(d.volume), percent(e.fill) }, e.tank and "\n" or "", tank }
		end
	end
end

function M.refresh_interface(player, frame)
	local entity = G.entity_of(player, frame)
	if not entity then return false end
	local d = M.interface_data(entity)
	local have = {}
	for _, c in ipairs(d.contents) do have[c.key] = c.count end
	block_slots(frame, "fork_me_if_cards", io.interface_inventory(entity), 1, d.card_slots, function(_, st)
		return { st.valid_for_read and "fork-me-gui.card-slot-tooltip" or "fork-me-gui.card-slot-empty" }
	end)
	local want = {}
	for _, name in ipairs(d.want or {}) do want[#want + 1] = "[item=" .. name .. "]" end
	G.find(frame, "fork_me_if_want").caption = #want > 0 and { "fork-me-gui.cards-wanted", table.concat(want, " ") } or ""
	G.find(frame, "fork_me_if_kept").caption = d.kept and { "fork-me-gui.interface-rows-kept" } or ""
	G.find(frame, "fork_me_if_craft").caption = d.craft and { "fork-me-gui.craft-card-" .. d.craft, autocraft.MAX_TEXT } or ""
	refresh_side(frame, entity)                                -- (issue #639: the rows from the circuit too)
	rebuild(frame, "fork_me_if_config", config_sig(d.config, d.slots), function(box)
		local t = box.add{ type = "table", column_count = 6 }
		for i = 1, d.slots do
			local c = d.config[i]
			G.key_button(t, c and io.row_key(c) or nil, G.act("if_item", { index = i }), { "fork-me-gui.key-slot-tooltip" })
			local f = G.number_field(t, c and c.amount or 0, G.act("if_amount", { index = i }), 70)
			f.enabled = c ~= nil
			f.tooltip = c and c.type == "fluid" and { "fork-me-gui.interface-fluid-amount", G.fmt(d.volume) } or nil
		end
	end)
	local side_sig = { config_sig(d.config, d.slots) }
	for s = 1, io.SIDES do side_sig[#side_sig + 1] = tostring(d.sides[s] or "import") end
	rebuild(frame, "fork_me_if_sides", table.concat(side_sig, ","), function(box)
		local t = box.add{ type = "table", column_count = 3 }
		for s = 1, io.SIDES do
			t.add{ type = "label", caption = { "fork-me-gui.interface-side-" .. SIDE_NAMES[s] } }
			local values, items, selected = side_choices(d, s)
			t.add{ type = "drop-down", items = items, selected_index = selected,
				tags = G.act("if_side", { side = s, values = values }) }.style.width = 200
			t.add{ type = "label", name = "fork_me_if_side_" .. s, caption = "" }
		end
	end)
	for s = 1, io.SIDES do
		local f = d.fluids[s]
		local label = G.find(frame, "fork_me_if_side_" .. s)
		if label then
			--- issue #311: short (the fluid's icon and how full the side is: issue #626, its tank and pipes, as a row counts
			--- them), the amounts are in the fluid section below
			local proto = f.name and prototypes.fluid[f.name]
			local held = f.connected and math.max(f.amount, f.segment or 0) or f.amount
			local holds = proto and { "fork-me-gui.interface-side-holds", f.name, percent(math.min(1, held / d.volume)) }
				or { "fork-me-gui.interface-side-empty" }
			label.caption = { "", holds, f.connected and "" or { "fork-me-gui.interface-side-unconnected" } }
			label.tooltip = f.status and { "fork-me-gui.interface-side-status-" .. f.status } or nil
		end
	end
	refresh_interface_fluids(frame, d)
	local sig = {}
	for _, c in ipairs(d.contents) do sig[#sig + 1] = c.key .. "=" .. c.count end
	rebuild(frame, "fork_me_if_items", table.concat(sig, ","), function(grid)
		for _, c in ipairs(d.contents) do G.slot(grid, c.key, c.count) end
	end)
	G.find(frame, "fork_me_if_status").caption = M.mix_status({ "fork-me-net.bus-" .. M.cond_status(entity, d.status or "ok") }, d.fmix)
	return true
end

local interface_window = storing({ open = open_interface, refresh = M.refresh_interface, entities = { "interface" } })
local store_into_network = interface_window.shift
--- shift + click: a card into the card slots (issue #196), anything else is stored in the network as before
interface_window.shift = function(entity, stack, inv)
	if stack.valid_for_read and N.card_kind(stack.name) then return io.interface_shift_in(entity, stack) end
	return store_into_network(entity, stack, inv)
end
interface_window.click = function(entity, slot, cursor, inv, shift) return io.interface_card_click(entity, slot, cursor, inv, shift) end
--- the reasons of a refused card are the windows' own (fork-me-gui.refused-*; the network module has no text for them)
local store_message = interface_window.message
interface_window.message = function(why)
	if why == "not-here" or why == "limit" or why == "full" then return { "fork-me-gui.refused-" .. why } end
	return store_message(why)
end
G.window("interface", interface_window)

--- Issue #322: the fluids of an ME Interface's sides in its tooltip in the world (the container shows its items only):
--- its custom status, "[fluid] amount/volume" per side that holds fluid (with the temperature when it is not the
--- fluid's default), nil when none does. Written when a player starts to point at the interface and at the windows'
--- refresh (once a second) while one does, so an interface nobody points at costs nothing.
function M.interface_hover_status(entity)
	local d = io.get_interface(entity)
	if not d then return nil end
	local parts = { "" }
	for _, e in ipairs(M.interface_fluid_entries(d)) do
		local _, _, deg = G.fluid_label(e.key)
		parts[#parts + 1] = (#parts > 1 and "   " or "") .. "[fluid=" .. e.name .. "] " .. G.fmt(e.amount) .. "/" .. G.fmt(d.volume)
			.. (deg and (" (" .. deg .. " °C)") or "")
	end
	if #parts == 1 then return nil end
	return { diode = defines.entity_status_diode.green, label = { "fork-me-gui.interface-hover-fluids", parts } }
end

local function hover(player)
	local e = player.selected
	if not (e and e.valid) then return end
	Conn.on_hover(e)                                           -- (issue #628: an interface's contents stay off its wires)
	if N.kind_of(e.name) == "interface" then e.custom_status = M.interface_hover_status(e) end
end
G.player_hooks[#G.player_hooks + 1] = hover
script.on_event(defines.events.on_selected_entity_changed, function(event)
	local player = game.get_player(event.player_index)
	if not player then return end
	hover(player)
	if N.highlight then N.highlight.on_selected(player) end      -- (issue #699: the network highlighted)
end)

G.on("if_item", function(event, player, el)
	if event.name ~= defines.events.on_gui_click then return end
	local entity = window_entity(player)
	if not entity then return end
	local index = el.tags.index
	local c = io.get_interface_config(entity)[index]
	local key = c and io.row_key(c)
	if right_click(event) then
		if key then io.set_interface_key(entity, index, nil) G.refresh_one(player) end
		return
	end
	key_picker(player, "if_item", { unit = entity.unit_number, index = index }, key, true)
end)

picker.on_confirm("if_item", function(player, data, choice)
	local entity = window_entity(player)
	if not (entity and entity.unit_number == data.unit) then return end
	--- (issue #677: a row set from the cursor that held something keeps its amount; the picker's choice gets the new row's)
	local old = choice.cursor and io.get_interface_config(entity)[data.index]
	if not M.set_interface_choice(entity, data.index, choice, old and old.amount or nil) then refused_choice(player) end
	G.refresh_one(player)
end)

--- Issue #678: "Clear": every config row emptied (the amounts and the keys, also the rows beyond the cards' rows), the
--- sides tied to a row import again, a side that is off stays off. False when `entity` is no interface.
function M.clear_interface(entity)
	if not io.get_interface_config(entity) then return false end
	local sides = {}
	for d, v in pairs(io.get_interface_sides(entity) or {}) do
		if v == "off" then sides[d] = "off" end
	end
	return io.set_interface_config(entity, {}, sides)
end

G.on("if_clear", function(event, player)
	if event.name ~= defines.events.on_gui_click then return end
	local entity = window_entity(player)
	if entity and M.clear_interface(entity) then G.refresh_one(player) end
end)

G.on("if_amount", function(event, player, el)
	if event.name ~= defines.events.on_gui_text_changed and event.name ~= defines.events.on_gui_confirmed then return end
	local entity = window_entity(player)
	if not entity then return end
	local c = io.get_interface_config(entity)[el.tags.index]
	if c then io.set_interface_key(entity, el.tags.index, io.row_key(c), tonumber(el.text) or 0) end
end)

G.on("if_priority", function(event, player, el)
	if event.name ~= defines.events.on_gui_text_changed and event.name ~= defines.events.on_gui_confirmed then return end
	local entity = window_entity(player)
	if entity then io.set_interface_priority(entity, tonumber(el.text) or 0) end
end)

G.on("if_side", function(event, player, el)
	if event.name ~= defines.events.on_gui_selection_state_changed then return end
	local entity = window_entity(player)
	if not entity then return end
	io.set_interface_side(entity, el.tags.side, el.tags.values[el.selected_index])
	G.refresh_one(player)
end)

G.on("if_inventory", function(event, player)
	local entity = window_entity(player)
	if entity then G.open_vanilla(player, entity) end
end)

--------------------------------------------------------------------------------
--- issue #639: the circuit and logistic network panel right of a block's window (G.side_of), as the game's own panel of an
--- inserter or a lamp: the ME Import, Export and Storage Bus, the ME Interface, the pattern provider (their conditions in
--- scripts/fork-me-connector.lua) and the ME Level Maintainer (its lamp's own). Until #639 (since #412, #628) these were rows
--- in the windows.
--------------------------------------------------------------------------------

local RED, GREEN = defines.wire_connector_id.circuit_red, defines.wire_connector_id.circuit_green
local MAINTAINER = "me-level-maintainer"
local SIDE_WIDTH = 300
local CMP = Conn.COMPARATORS             -- (the maintainer's, circuit.COMPARATORS, are the same in the same order)

--- does the block have the panel at all?
local function has_side(entity)
	return entity.name == MAINTAINER or Conn.HOSTS[entity.name] ~= nil
end

--- What the panel of `entity` shows: { kind ("bus", "export", "interface", "provider", "maintainer"), red, green (the circuit
--- networks), net (the logistic network covering the block), cc, cond, lc, lcond (the conditions), cl, ll (their levels),
--- wired, logistic (the two sections: while the block has a wire; while a logistic network covers it or it is connected to
--- one, so that a block left off outside every network, as the game's inserter is, can be switched back) }
function M.side_state(entity)
	local d = { red = entity.get_circuit_network(RED), green = entity.get_circuit_network(GREEN), net = Conn.find_network(entity) }
	if entity.name == MAINTAINER then
		d.kind = "maintainer"
		local c = circuit.get_condition(entity)
		d.cc, d.cond = c.enabled == true, { first_signal = c.signal, comparator = c.comparator, constant = c.constant }
		local l = circuit.get_logistic(entity)
		d.lc, d.lcond = l.enabled == true, l.cond
		d.cl, d.ll = circuit.levels(entity)
	else
		d.kind = entity.name == "me-export-bus" and "export" or entity.name == "me-network-interface" and "interface"
			or entity.name == "me-pattern-provider" and "provider" or entity.name == "me-import-bus" and "import" or "bus"
		d.cc, d.cond = Conn.condition(entity)
		d.lc, d.lcond = Conn.logistic(entity)
		d.cl, d.ll = Conn.levels(entity)
	end
	d.cond, d.lcond = d.cond or {}, d.lcond or {}
	d.wired = d.red ~= nil or d.green ~= nil
	local ghost = G.ghost_of(entity)
	if ghost then                    -- (issue #659: a ghost's window; its stand-in has no wires and stands nowhere)
		local ok, connectors = pcall(function() return ghost.get_wire_connectors(false) end)
		for id, c in pairs(ok and connectors or {}) do
			if (id == defines.wire_connector_id.circuit_red or id == defines.wire_connector_id.circuit_green)
				and c.connection_count > 0 then d.wired = true end
		end
		d.net = Conn.find_network(ghost)
	end
	d.logistic = d.net ~= nil or d.lc == true
	return d
end

local function signal_sig(sig)
	return sig and ((sig.type or "item") .. "/" .. sig.name .. "/" .. (sig.quality or "")) or "-"
end
local function condition_sig(c)
	return signal_sig(c.first_signal) .. (c.comparator or "") .. signal_sig(c.second_signal)
end

--- a condition's row (first signal, comparator, a second signal or the number) and its state line, named `prefix`_first,
--- _cmp, _second, _const, _state; the actions `act`_signal (tag `which`), _cmp, _const
local function condition_row(box, prefix, act, c, second, default_cmp)
	local row = G.row(box)
	local first = row.add{ type = "choose-elem-button", name = prefix .. "_first", elem_type = "signal", signal = c.first_signal,
		style = "slot_button", tooltip = { "fork-me-gui.circuit-condition-first" }, tags = G.act(act .. "_signal", { which = "first" }) }
	first.style.size = 40
	local index = default_cmp
	for i, v in ipairs(CMP) do if v == c.comparator then index = i end end
	row.add{ type = "drop-down", name = prefix .. "_cmp", items = CMP, selected_index = index, tags = G.act(act .. "_cmp") }.style.width = 60
	if second then
		local b = row.add{ type = "choose-elem-button", name = prefix .. "_second", elem_type = "signal", signal = c.second_signal,
			style = "slot_button", tooltip = { "fork-me-gui.circuit-condition-second" }, tags = G.act(act .. "_signal", { which = "second" }) }
		b.style.size = 40
	end
	local field = G.number_field(row, c.constant or 0, G.act(act .. "_const"), 90, true)
	field.name = prefix .. "_const"
	field.tooltip = { "fork-me-gui.circuit-condition-constant" }
	G.label(box, "", SIDE_WIDTH, nil, prefix .. "_state")
end

--- a section of the panel: a frame with the game's caption, its content in a padded inner frame
local function section(side, name, caption)
	local f = side.add{ type = "frame", name = name, direction = "vertical", caption = caption }
	local inner = f.add{ type = "frame", style = "inside_shallow_frame_with_padding", direction = "vertical" }
	local box = inner.add{ type = "flow", direction = "vertical" }
	box.style.vertical_spacing = 6
	return box
end

--- the circuit network section's modes of each block (moved from the windows): the export bus's pulse mode (#412), the
--- export and import bus's filters from the circuit (#780), the interface's rows from the circuit (#412), the provider's circuit lock (#429), the maintainer's amounts from the circuit and
--- "craft what the circuit asks" (#351)
local function build_modes(box, entity, d)
	if d.kind == "export" or d.kind == "import" then
		if d.kind == "export" then
			box.add{ type = "checkbox", name = "fork_me_bus_pulse", state = false, caption = { "fork-me-gui.bus-pulse" },
				tooltip = { "fork-me-gui.bus-pulse-tooltip" }, tags = G.act("bus_pulse") }
		end
		--- issue #780: vanilla's "Set filters" (the game's own caption), with the filters the wires name
		box.add{ type = "checkbox", name = "fork_me_bus_circuit", state = false, caption = { "gui-control-behavior-modes.set-filters" },
			tooltip = { "fork-me-gui.bus-circuit-tooltip" }, tags = G.act("bus_circuit") }
		G.label(box, "", SIDE_WIDTH, nil, "fork_me_bus_circuit_filters")
	elseif d.kind == "interface" then
		box.add{ type = "checkbox", name = "fork_me_if_circuit", state = false, caption = { "fork-me-gui.interface-circuit" },
			tooltip = { "fork-me-gui.interface-circuit-tooltip" }, tags = G.act("if_circuit") }
		G.label(box, "", SIDE_WIDTH, nil, "fork_me_if_circuit_rows")
	elseif d.kind == "provider" then
		local row = G.row(box)
		row.add{ type = "label", caption = { "fork-me-gui.provider-lock" }, tooltip = { "fork-me-gui.provider-circuit-lock-tooltip" } }
		row.add{ type = "drop-down", name = "fork_me_prov_clock", tags = G.act("prov_clock"),
			tooltip = { "fork-me-gui.provider-circuit-lock-tooltip" },
			items = { { "gui-control-behavior-modes.none" }, { "fork-me-gui.provider-lock-low" }, { "fork-me-gui.provider-lock-high" },
				{ "fork-me-gui.provider-lock-pulse" } } }
	elseif d.kind == "maintainer" then
		local m = M.maintainer_data(entity)
		local t = box.add{ type = "table", name = "fork_me_maint_circuit_rows", column_count = 2 }
		for i = 1, MAINT_ROWS do
			local r = m.rows and m.rows[i] or {}
			local desc = r.key and autocraft.describe(r.key)
			t.add{ type = "label", caption = { "fork-me-gui.side-row", i, desc and desc.localised_name or r.key or "-" } }
			t.add{ type = "checkbox", name = "fork_me_maint_circuit_" .. i, state = r.circuit or false,
				caption = { "fork-me-circuit.maintainer-circuit" }, tooltip = { "fork-me-circuit.maintainer-circuit-tooltip" },
				tags = G.act("maint_circuit", { row = i }) }
		end
		box.add{ type = "checkbox", name = "fork_me_maint_all", state = m.circuit_all or false,
			caption = { "fork-me-circuit.maintainer-circuit-all" }, tooltip = { "fork-me-circuit.maintainer-circuit-all-tooltip" },
			tags = G.act("maint_circuit_all") }
		G.label(box, "", SIDE_WIDTH, nil, "fork_me_maint_stock")
	end
end

local function build_side(side, entity, d)
	side.clear()
	local m = d.kind == "maintainer"
	if d.wired then
		local box = section(side, "fork_me_side_circuit", { "gui-control-behavior.circuit-connection" })
		G.label(box, "", SIDE_WIDTH, nil, "fork_me_side_wires")
		box.add{ type = "checkbox", name = "fork_me_cond_on", state = d.cc, caption = { "gui-control-behavior-modes.enable-if" },
			tooltip = { "gui-control-behavior-modes.enable-if-description" }, tags = G.act(m and "maint_cond_on" or "cond_on") }
		condition_row(box, "fork_me_cond", m and "maint_cond" or "cond", d.cond, not m, m and 1 or 2)
		local before = #box.children
		build_modes(box, entity, d)
		if #box.children > before then box.add{ type = "line", index = before + 1 } end
	end
	if d.logistic then
		local box = section(side, "fork_me_side_logistic", { "gui-control-behavior.logistic-connection" })
		G.label(box, "", SIDE_WIDTH, nil, "fork_me_side_lnet")
		box.add{ type = "checkbox", name = "fork_me_lcond_on", state = d.lc, caption = { "gui-control-behavior.connect" },
			tooltip = { "fork-me-gui.logistic-condition-tooltip" }, tags = G.act(m and "maint_lcond_on" or "lcond_on") }
		condition_row(box, "fork_me_lcond", m and "maint_lcond" or "lcond", d.lcond, true, 2)
	end
end

--- issue #780: a filter key as rich text (an item with its quality, a fluid)
local function key_tag(key)
	if N.is_fluid_key(key) then return "[fluid=" .. (N.split_fluid_key(key)) .. "]" end
	local name, q = N.parse_key(key)
	return "[item=" .. name .. ((q and q ~= "normal") and (",quality=" .. q) or "") .. "]"
end

--- the state line of a condition: `on` (switched on), `level` (true, false, nil), `none` (why it does nothing)
local function state_line(frame, name, on, level, off_key, none_key)
	local line = G.find(frame, name)
	if not line then return end
	line.caption = not on and { off_key } or level == nil and { none_key } or level and { "fork-me-gui.circuit-condition-holds" }
		or { "fork-me-gui.circuit-condition-not" }
end

local function set_state(frame, name, state)
	local el = G.find(frame, name)
	if el and el.state ~= state then el.state = state end
end

--- Issue #639: the panel of the window's block: built anew when what it shows changes (a wire, a logistic network, the
--- sections' modes, a signal or comparator: another player's change, a paste), its values set at every refresh. Hidden while
--- neither section is there, as the game's.
refresh_side = function(frame, entity)
	local side = G.side_of(frame)
	if not side then return end
	if not has_side(entity) then
		side.visible = false
		return
	end
	local d = M.side_state(entity)
	local extra = ""
	if d.kind == "maintainer" then
		local keys = {}
		for i = 1, MAINT_ROWS do
			local r = (M.maintainer_data(entity).rows or {})[i]
			keys[i] = r and r.key or "-"
		end
		extra = table.concat(keys, ",")
	end
	local sig = table.concat({ d.kind, tostring(d.wired), tostring(d.logistic), condition_sig(d.cond), condition_sig(d.lcond), extra }, "|")
	if (side.tags or {}).sig ~= sig then
		build_side(side, entity, d)
		side.tags = { sig = sig }
	end
	local shown = d.wired or d.logistic
	if side.visible ~= shown then side.visible = shown end
	if not shown then return end
	--- the circuit section
	local wires = G.find(side, "fork_me_side_wires")
	if wires then
		wires.caption = { "", { "gui-control-behavior.connected-to-network" }, " ",
			d.red and { "gui-control-behavior.red-network-id", d.red.network_id } or "", d.red and d.green and " " or "",
			d.green and { "gui-control-behavior.green-network-id", d.green.network_id } or "" }
	end
	set_state(side, "fork_me_cond_on", d.cc)
	local const = G.find(side, "fork_me_cond_const")
	if const then const.visible = d.cond.second_signal == nil end
	state_line(side, "fork_me_cond_state", d.cc, d.cl, d.kind == "maintainer" and "fork-me-gui.maintainer-condition-off"
		or "fork-me-gui.circuit-condition-off", "fork-me-gui.circuit-condition-no-wire")
	if d.kind == "export" or d.kind == "import" then
		local b = M.bus_data(entity) or {}
		set_state(side, "fork_me_bus_pulse", b.pulse or false)
		set_state(side, "fork_me_bus_circuit", b.circuit or false)
		--- issue #780: the filters the wires name, as many as apply; how many signals are beyond them
		local line = G.find(side, "fork_me_bus_circuit_filters")
		if line then
			local shown = {}
			for n = 1, math.min(#(b.cfilters or {}), b.max or 0) do shown[#shown + 1] = key_tag(b.cfilters[n]) end
			--- (nothing while the mode is on without a wire of its own: a ghost's stand-in, the bus's own filters apply)
			line.caption = not (b.circuit and b.cfilters) and "" or #shown == 0 and { "fork-me-gui.bus-circuit-none" }
				or b.cmore and { "", { "fork-me-gui.bus-circuit-filters", table.concat(shown, " ") }, " ", { "fork-me-gui.bus-circuit-more", b.cmore } }
				or { "fork-me-gui.bus-circuit-filters", table.concat(shown, " ") }
		end
	elseif d.kind == "interface" and G.find(side, "fork_me_if_circuit") then
		local i = M.interface_data(entity)
		set_state(side, "fork_me_if_circuit", i.circuit or false)
		local rows = {}
		for n = 1, i.slots do
			local c = i.circuit_rows and i.circuit_rows[n]
			if c then rows[#rows + 1] = (c.type == "fluid" and "[fluid=" .. c.name .. "]" or "[item=" .. c.name .. "]") .. G.fmt(c.amount) end
		end
		G.find(side, "fork_me_if_circuit_rows").caption = i.circuit
			and (#rows > 0 and { "fork-me-gui.interface-circuit-rows", table.concat(rows, " ") } or { "fork-me-gui.interface-circuit-none" })
			or ""
	elseif d.kind == "provider" then
		local dd = G.find(side, "fork_me_prov_clock")
		if dd then
			local lock, index = autocraft.get_lock(entity), 1
			for n, mode in ipairs(CIRCUIT_LOCKS) do if mode == lock then index = n + 1 end end
			if dd.selected_index ~= index then dd.selected_index = index end
		end
	elseif d.kind == "maintainer" then
		local m = M.maintainer_data(entity)
		for n = 1, MAINT_ROWS do set_state(side, "fork_me_maint_circuit_" .. n, ((m.rows or {})[n] or {}).circuit or false) end
		set_state(side, "fork_me_maint_all", m.circuit_all or false)
	end
	--- the logistic section
	local lnet = G.find(side, "fork_me_side_lnet")
	if lnet then lnet.caption = d.net and "" or { "gui-control-behavior.no-network-in-range" } end
	set_state(side, "fork_me_lcond_on", d.lc)
	local lconst = G.find(side, "fork_me_lcond_const")
	if lconst then lconst.visible = d.lcond.second_signal == nil end
	local lline = G.find(side, "fork_me_lcond_state")
	if lline then
		lline.caption = not d.lc and { "fork-me-gui.logistic-condition-off" } or not d.net and { "fork-me-gui.logistic-condition-no-network" }
			or d.ll and { "fork-me-gui.circuit-condition-holds" } or { "fork-me-gui.circuit-condition-not" }
	end
end

--- one field of a condition of the player's window's block changed: `which` "circuit" or "logistic"
local function set_condition(player, which, field, value)
	local entity, frame = window_entity(player)
	if not (entity and Conn.HOSTS[entity.name]) then return end
	local get, put = Conn.condition, Conn.set_condition
	if which == "logistic" then get, put = Conn.logistic, Conn.set_logistic end
	local on, c = get(entity)
	c = c or { comparator = "<", constant = 0 }
	if field == "on" then on = value else c[field] = value end
	if field == "second_signal" then c.constant = not value and (c.constant or 0) or nil end
	put(entity, on, c)
	if field ~= "constant" then refresh_side(frame, entity) end     -- (the number keeps its focus)
end

for prefix, which in pairs({ cond = "circuit", lcond = "logistic" }) do
	G.on(prefix .. "_on", function(event, player, el)
		if event.name ~= defines.events.on_gui_checked_state_changed then return end
		set_condition(player, which, "on", el.state)
	end)
	G.on(prefix .. "_signal", function(event, player, el)
		if event.name ~= defines.events.on_gui_elem_changed then return end
		set_condition(player, which, el.tags.which == "second" and "second_signal" or "first_signal", el.elem_value or nil)
	end)
	G.on(prefix .. "_cmp", function(event, player, el)
		if event.name ~= defines.events.on_gui_selection_state_changed then return end
		set_condition(player, which, "comparator", CMP[el.selected_index])
	end)
	G.on(prefix .. "_const", function(event, player, el)
		if event.name ~= defines.events.on_gui_text_changed and event.name ~= defines.events.on_gui_confirmed then return end
		set_condition(player, which, "constant", math.floor(tonumber(el.text) or 0))
	end)
end

--------------------------------------------------------------------------------
--- buses (issue #3: items and fluids mixed in the filters)
--------------------------------------------------------------------------------

function M.bus_data(entity) return io.bus_info(entity) end

local function open_bus(player, entity)
	local d = M.bus_data(entity)
	local _, content = G.open_window(player, "bus", caption_of(entity), { unit = entity.unit_number })
	G.label(content, { "fork-me-net." .. d.kind .. "-help" }, WIDTH)
	content.add{ type = "flow", name = "fork_me_bus_filters", direction = "vertical" }
	local row = G.row(content)                       -- issue #110: the Acceleration Card slots
	row.add{ type = "label", caption = { "fork-me-gui.cards" }, tooltip = { "fork-me-gui.bus-cards-tooltip" } }
	row.add{ type = "flow", name = "fork_me_bus_cards", direction = "horizontal" }
	M.gfilter_row(content, "fork_me_bus_gtext", "bus_gtext")    -- issue #363: the Group Filter Card's text
	G.label(content, "", WIDTH, nil, "fork_me_bus_mode")      -- issue #413: the Fuzzy and Inverter Card, kept filters
	G.label(content, "", WIDTH, nil, "fork_me_bus_craft")     -- issue #411: the Crafting Card
	--- issue #639: the export bus's pulse mode and the conditions are in the circuit and logistic network panel
	if d.kind == "export-bus" then
		--- issue #426: craft only (shown while the bus has its Crafting Card; a card mode, not a circuit one)
		content.add{ type = "checkbox", name = "fork_me_bus_conly", state = d.conly or false, caption = { "fork-me-gui.bus-craft-only" },
			tooltip = { "fork-me-gui.bus-craft-only-tooltip" }, tags = G.act("bus_conly"), visible = d.craft ~= nil }
	end
	G.label(content, "", WIDTH, nil, "fork_me_bus_want")
	G.label(content, "", WIDTH, nil, "fork_me_bus_speed")
	G.label(content, "", WIDTH, nil, "fork_me_bus_target")
	G.label(content, "", WIDTH, nil, "fork_me_bus_status")
	M.refresh_bus(player, G.window_of(player))
end

function M.refresh_bus(player, frame)
	local entity = G.entity_of(player, frame)
	if not entity then return false end
	local d = M.bus_data(entity)
	--- (issue #413: 9 filters a row, 9 to 27 with Capacity Cards)
	--- issue #780: while the filters come from the circuit (and a wire is there), the slots show what the wires name and take
	--- no click; the bus's own filters are kept and shown again without the mode or the wire
	local shown = d.cfilters or d.filters
	rebuild(frame, "fork_me_bus_filters", d.max .. ":" .. tostring(d.fuzzy) .. ":" .. tostring(d.cfilters ~= nil) .. ":"
		.. table.concat(shown, ","), function(box)
		local t = box.add{ type = "table", column_count = 9, style = "filter_slot_table" }
		for i = 1, d.max do
			--- issue #291: what a filter without a quality takes (the import bus every quality, the export bus normal); issue #413:
			--- with a Fuzzy Card every filter takes every quality of its item
			local key = shown[i]
			local tip = { d.cfilters and "fork-me-gui.bus-circuit-slot" or "fork-me-gui.key-slot-tooltip" }
			if key and d.fuzzy and not N.is_fluid_key(key) and prototypes.item[(N.parse_key(key))] then
				tip = { "", { "fork-me-gui.bus-filter-fuzzy" }, "\n", tip }
			elseif key and script.feature_flags.quality and prototypes.item[key] ~= nil then
				tip = { "", { "fork-me-gui.bus-filter-" .. (d.import and "any" or "normal") .. "-quality" }, "\n", tip }
			end
			G.key_button(t, key, G.act("bus_filter", { index = i }), tip)
		end
	end)
	block_slots(frame, "fork_me_bus_cards", io.bus_inventory(entity), 1, d.slots, function(_, st)
		return { st.valid_for_read and "fork-me-gui.card-slot-tooltip" or "fork-me-gui.card-slot-empty" }
	end)
	local want = {}
	for _, name in ipairs(d.want or {}) do want[#want + 1] = "[item=" .. name .. "]" end
	G.find(frame, "fork_me_bus_want").caption = #want > 0 and { "fork-me-gui.cards-wanted", table.concat(want, " ") } or ""
	--- issue #413: what the Inverter and Fuzzy Card do, and filters kept beyond the Capacity Cards' room
	local mode = { "" }
	local lines = { d.inverted and "bus-blacklist", d.fuzzy and "bus-fuzzy", d.kept and "bus-filters-kept" }
	for i = 1, 3 do
		local on = lines[i]
		if on then
			if #mode > 1 then mode[#mode + 1] = " " end
			mode[#mode + 1] = { "fork-me-gui." .. on }
		end
	end
	G.find(frame, "fork_me_bus_mode").caption = mode
	G.find(frame, "fork_me_bus_craft").caption = d.craft and { "fork-me-gui.craft-card-" .. d.craft, autocraft.MAX_TEXT } or ""
	local pulse = G.find(frame, "fork_me_bus_pulse")
	if pulse then pulse.state = d.pulse or false end
	local conly = G.find(frame, "fork_me_bus_conly")              -- (issue #426)
	if conly then conly.state, conly.visible = d.conly or false, d.craft ~= nil end
	G.find(frame, "fork_me_bus_speed").caption = d.items and { "fork-me-gui.bus-speed", d.accel, G.fmt(d.rate) } or ""
	M.gfilter_refresh(frame, "fork_me_bus_gtext", d.gfilter, d.gtext)
	local target = d.target and prototypes.entity[d.target]
	local what = d.items and d.fluids and "both" or d.fluids and "fluids" or "items"
	G.find(frame, "fork_me_bus_target").caption = target
		and { "fork-me-gui.bus-target-" .. what, target.localised_name } or ""
	local status = { "fork-me-net.bus-" .. M.cond_status(entity, d.status or "ok") }   -- (issue #651)
	if d.tstat then                                       -- issue #159: the temperatures the network has and the target takes
		status = { "fork-me-net.bus-temperature-detail", "[fluid=" .. d.tstat[1] .. "]", d.tstat[2], d.tstat[3] }
	end
	G.find(frame, "fork_me_bus_status").caption = M.mix_status(status, d.fmix)
	refresh_side(frame, entity)                                -- (issue #639)
	return true
end

local bus_window = storing({ open = open_bus, refresh = M.refresh_bus, entities = { "import-bus", "export-bus" } })
--- issue #110: a bus's window also has its card slots: shift + click of a card in the pane puts it in (anything else is stored in
--- the network as before), a click on a slot moves a card, a reason of the card slots is shown as such
local store_shift, store_all = bus_window.shift, bus_window.control
bus_window.shift = function(entity, stack, inv)
	if N.card_kind(stack.name) then return io.bus_shift_in(entity, stack) end
	return store_shift(entity, stack, inv)
end
bus_window.control = function(entity, stack, inv)
	if N.card_kind(stack.name) then return io.bus_shift_in(entity, stack) end
	return store_all(entity, stack, inv)
end
bus_window.click = function(entity, slot, cursor, inv, shift) return io.bus_card_click(entity, slot, cursor, inv, shift) end
bus_window.hint = { "fork-me-gui.bus-pane-hint" }
local net_message = bus_window.message
bus_window.message = function(why)
	if why == "not-here" or why == "limit" or why == "full" or why == "no-bus" or why == "inventory-full" then
		return { "fork-me-gui.refused-" .. why }
	end
	return net_message(why)
end
G.window("bus", bus_window)

G.on("bus_filter", function(event, player, el)
	if event.name ~= defines.events.on_gui_click then return end
	local entity = window_entity(player)
	if not entity then return end
	local index = el.tags.index
	local d = M.bus_data(entity)
	if d.cfilters then return end                               -- (issue #780: the circuit sets them)
	local key = d.filters[index]
	if right_click(event) then
		if key then io.set_bus_filter(entity, index, nil) G.refresh_one(player) end
		return
	end
	key_picker(player, "bus_filter", { unit = entity.unit_number, index = index }, key, true)
end)

--- issue #412: the export bus's pulse mode, the interface's rows from the circuit
G.on("bus_pulse", function(event, player, el)
	if event.name ~= defines.events.on_gui_checked_state_changed then return end
	local entity = window_entity(player)
	if entity then io.set_bus_pulse(entity, el.state) G.refresh_one(player) end
end)
--- issue #780: the filters of an export or import bus from the circuit
G.on("bus_circuit", function(event, player, el)
	if event.name ~= defines.events.on_gui_checked_state_changed then return end
	local entity = window_entity(player)
	if entity then io.set_bus_circuit(entity, el.state) G.refresh_one(player) end
end)
--- issue #426: the export bus's craft only
G.on("bus_conly", function(event, player, el)
	if event.name ~= defines.events.on_gui_checked_state_changed then return end
	local entity = window_entity(player)
	if entity then io.set_bus_craft_only(entity, el.state) G.refresh_one(player) end
end)
G.on("if_circuit", function(event, player, el)
	if event.name ~= defines.events.on_gui_checked_state_changed then return end
	local entity = window_entity(player)
	if entity then io.set_interface_circuit(entity, el.state) G.refresh_one(player) end
end)

--- issue #70: a bus filter is an item or a fluid; issue #291: an item with its quality (normal: the plain name)
picker.on_confirm("bus_filter", function(player, data, choice)
	local entity = window_entity(player)
	if not (entity and entity.unit_number == data.unit) then return end
	local key = picker.key_of(choice, true)
	if key then io.set_bus_filter(entity, data.index, key) else refused_choice(player) end
	G.refresh_one(player)
end)

--------------------------------------------------------------------------------
--- ME Storage Bus (issue #3: a chest's items or a tank's fluid segment; filters of both)
--------------------------------------------------------------------------------

local SBUS_MODES = { "readwrite", "read", "write" }
--- issue #506: the ME Logistic Storage Bus's modes (the storage chests, also the provider chests, read only)
local LSBUS_MODES = { "readwrite", "providers", "read" }

function M.storage_bus_data(entity) return sbus.info(entity) end

local function open_storage_bus(player, entity)
	local d = M.storage_bus_data(entity)
	if not d then return end
	--- issue #28: the player's inventory on the left, the card slots in the window
	local _, content = G.open_window(player, "storage-bus", caption_of(entity), { unit = entity.unit_number }, true)
	local lp = d.logistic and "logistic-" or ""                  -- (issue #506: the logistic bus's own texts)
	G.label(content, { "fork-me-net." .. lp .. "storage-bus-help" }, WIDTH)
	local row = G.row(content)
	row.add{ type = "label", caption = { "fork-me-gui.storage-bus-mode" } }
	local items, index = {}, 1
	for i, mode in ipairs(d.logistic and LSBUS_MODES or SBUS_MODES) do
		items[i] = { "fork-me-gui." .. lp .. "storage-bus-mode-" .. mode }
		if mode == d.mode then index = i end
	end
	row.add{ type = "drop-down", items = items, selected_index = index, tags = G.act("sbus_mode") }
	--- issue #155: the filter mode (an Inverter Card makes the blacklist and fixes the drop-down), and what the Fuzzy Card does
	row = G.row(content)
	row.add{ type = "label", caption = { "fork-me-gui.storage-bus-filtermode" }, tooltip = { "fork-me-gui.storage-bus-filtermode-tooltip" } }
	row.add{ type = "drop-down", name = "fork_me_sbus_filtermode", items = {}, tags = G.act("sbus_filtermode"),
		tooltip = { "fork-me-gui.storage-bus-filtermode-tooltip" } }
	G.label(content, "", WIDTH, nil, "fork_me_sbus_fuzzy")
	M.gfilter_row(content, "fork_me_sbus_gtext", "sbus_gtext")
	row = G.row(content)
	row.add{ type = "label", caption = { "fork-me-gui.priority" }, tooltip = { "fork-me-gui.storage-bus-priority-tooltip" } }
	G.number_field(row, d.priority, G.act("sbus_priority"), 70, true).tooltip = { "fork-me-gui.storage-bus-priority-tooltip" }
	--- issue #17: the cards, the extract setting, the void warning
	row = G.row(content)
	row.add{ type = "label", caption = { "fork-me-gui.cards" }, tooltip = { "fork-me-gui.storage-bus-cards-tooltip" } }
	row.add{ type = "flow", name = "fork_me_sbus_cards", direction = "horizontal" }
	G.label(content, "", WIDTH, nil, "fork_me_sbus_want")
	local void = G.label(content, "", WIDTH, nil, "fork_me_sbus_void")
	void.style.font_color = { 1, 0.25, 0.2 }
	void.style.font = "default-bold"
	content.add{ type = "checkbox", name = "fork_me_sbus_extract", state = d.extract, caption = { "fork-me-gui.storage-bus-extract" },
		tooltip = { "fork-me-gui.storage-bus-extract-tooltip" }, tags = G.act("sbus_extract") }
	content.add{ type = "label", name = "fork_me_sbus_filters_caption", caption = { "fork-me-gui.storage-bus-filters" },
		tooltip = { "fork-me-gui.storage-bus-filters-tooltip" } }
	content.add{ type = "flow", name = "fork_me_sbus_filters", direction = "vertical" }
	local buttons = G.row(content)
	buttons.add{ type = "button", caption = { "fork-me-gui.partition-contents" }, tooltip = { "fork-me-gui.storage-bus-contents-tooltip" },
		tags = G.act("sbus_contents") }
	buttons.add{ type = "button", caption = { "fork-me-gui.partition-clear" }, tags = G.act("sbus_clear") }
	G.label(content, "", WIDTH, nil, "fork_me_sbus_holds")
	G.label(content, "", WIDTH, nil, "fork_me_sbus_target")
	G.label(content, "", WIDTH, nil, "fork_me_sbus_status")
	M.refresh_storage_bus(player, G.window_of(player))
end

function M.refresh_storage_bus(player, frame)
	local entity = G.entity_of(player, frame)
	local d = entity and M.storage_bus_data(entity)
	if not d then return false end
	rebuild(frame, "fork_me_sbus_filters", d.max .. ":" .. table.concat(d.filters, ","), function(box)
		local t = box.add{ type = "table", column_count = 9, style = "filter_slot_table" }
		for i = 1, d.max do G.key_button(t, d.filters[i], G.act("sbus_filter", { index = i }), { "fork-me-gui.key-slot-tooltip" }) end
	end)
	block_slots(frame, "fork_me_sbus_cards", sbus.inventory(entity), 1, d.slots, function(_, st)
		return { st.valid_for_read and "fork-me-gui.card-slot-tooltip" or "fork-me-gui.card-slot-empty" }
	end)
	local want = {}
	for _, name in ipairs(d.want or {}) do want[#want + 1] = "[item=" .. name .. "]" end
	G.find(frame, "fork_me_sbus_want").caption = #want > 0 and { "fork-me-gui.cards-wanted", table.concat(want, " ") } or ""
	G.find(frame, "fork_me_sbus_void").caption = d.void and { "fork-me-gui.storage-bus-void", G.fmt(d.voided) } or ""
	G.find(frame, "fork_me_sbus_extract").state = d.extract
	--- the filter mode drop-down: whitelist / blacklist; with an Inverter Card the second entry says so and it cannot be changed
	local fm = G.find(frame, "fork_me_sbus_filtermode")
	local carded = d.inverted and true or false
	if fm.tags.carded ~= carded then
		fm.items = { { "fork-me-gui.storage-bus-filtermode-whitelist" },
			{ "fork-me-gui.storage-bus-filtermode-blacklist" .. (carded and "-card" or "") } }
		fm.tags = { fork_me_act = "sbus_filtermode", carded = carded }
	end
	fm.selected_index = (carded or d.blacklist) and 2 or 1
	fm.enabled = not carded
	M.gfilter_refresh(frame, "fork_me_sbus_gtext", d.gfilter, d.gtext)
	G.find(frame, "fork_me_sbus_fuzzy").caption = d.side == "fluid" and ""
		or { d.fuzzy and "fork-me-gui.storage-bus-fuzzy-on" or "fork-me-gui.storage-bus-fuzzy-off" }
	G.find(frame, "fork_me_sbus_filters_caption").caption = { "fork-me-gui.storage-bus-filters" .. ((d.inverted or d.blacklist) and "-blacklist" or ""),
		d.max, d.fuzzy and { "fork-me-gui.storage-bus-fuzzy" } or "" }
	local holds
	if d.side == "fluid" then
		local fluid = d.fluid and prototypes.fluid[d.fluid]
		holds = fluid and { "fork-me-gui.fluid-storage-bus-holds", G.fmt(d.amount), fluid.localised_name,
			string.format("%.0f", d.temperature or fluid.default_temperature) } or { "fork-me-gui.fluid-storage-bus-empty" }
	else
		holds = { "fork-me-gui.storage-bus-holds", G.fmt(d.items), d.types }
	end
	G.find(frame, "fork_me_sbus_holds").caption = holds
	local target = d.target and prototypes.entity[d.target]
	G.find(frame, "fork_me_sbus_target").caption = target and { "fork-me-gui.bus-target", target.localised_name }
		or (d.network and { "fork-me-gui.logistic-storage-bus-network", tostring(d.network) }) or ""
	G.find(frame, "fork_me_sbus_status").caption = { "fork-me-net." .. (d.side == "fluid" and "fluid-" or d.logistic and "logistic-" or "")
		.. "storage-bus-" .. M.cond_status(entity, d.status or "ok") }       -- (issue #651)
	refresh_side(frame, entity)                                -- (issue #639; the logistic storage bus has none)
	return true
end

--- issue #28: shift + click in the inventory pane puts cards in, a click on a card slot puts in or takes out
G.window("storage-bus", { open = open_storage_bus, refresh = M.refresh_storage_bus, entities = { "storage-bus" },
	shift = function(entity, stack) return sbus.shift_in(entity, stack) end,
	click = function(entity, slot, cursor, inv, shift) return sbus.card_click(entity, slot, cursor, inv, shift) end })

G.on("sbus_mode", function(event, player, el)
	if event.name ~= defines.events.on_gui_selection_state_changed then return end
	local entity = window_entity(player)
	if not entity then return end
	local modes = (M.storage_bus_data(entity) or {}).logistic and LSBUS_MODES or SBUS_MODES
	sbus.set_mode(entity, modes[el.selected_index] or "readwrite")
	G.refresh_one(player)
end)

G.on("sbus_filtermode", function(event, player, el)
	if event.name ~= defines.events.on_gui_selection_state_changed then return end
	local entity = window_entity(player)
	if entity then sbus.set_settings(entity, { blacklist = el.selected_index == 2 }) G.refresh_one(player) end
end)

G.on("sbus_priority", function(event, player, el)
	if event.name ~= defines.events.on_gui_text_changed and event.name ~= defines.events.on_gui_confirmed then return end
	local entity = window_entity(player)
	if entity then sbus.set_priority(entity, tonumber(el.text) or 0) end
end)

G.on("sbus_filter", function(event, player, el)
	if event.name ~= defines.events.on_gui_click then return end
	local entity = window_entity(player)
	if not entity then return end
	local index = el.tags.index
	local key = M.storage_bus_data(entity).filters[index]
	if right_click(event) then
		if key then sbus.set_filter(entity, index, nil) G.refresh_one(player) end
		return
	end
	key_picker(player, "sbus_filter", { unit = entity.unit_number, index = index }, key, true)
end)

picker.on_confirm("sbus_filter", function(player, data, choice)
	local entity = window_entity(player)
	if not (entity and entity.unit_number == data.unit) then return end
	local key = picker.key_of(choice, true)
	if key then sbus.set_filter(entity, data.index, key) else refused_choice(player) end
	G.refresh_one(player)
end)

G.on("bus_gtext", function(event, player, el)
	if event.name ~= defines.events.on_gui_text_changed and event.name ~= defines.events.on_gui_confirmed then return end
	local entity = window_entity(player)
	if entity then io.set_bus_gtext(entity, el.text) end
	if event.name == defines.events.on_gui_confirmed then G.refresh_one(player) end
end)

G.on("sbus_gtext", function(event, player, el)
	if event.name ~= defines.events.on_gui_text_changed and event.name ~= defines.events.on_gui_confirmed then return end
	local entity = window_entity(player)
	if entity then sbus.set_settings(entity, { gtext = el.text }) end
	if event.name == defines.events.on_gui_confirmed then G.refresh_one(player) end
end)

G.on("sbus_extract", function(event, player, el)
	if event.name ~= defines.events.on_gui_checked_state_changed then return end
	local entity = window_entity(player)
	if entity then sbus.set_settings(entity, { extract = el.state }) G.refresh_one(player) end
end)

G.on("sbus_contents", function(event, player)
	if event.name ~= defines.events.on_gui_click then return end
	local entity = window_entity(player)
	if entity then sbus.filters_from_contents(entity) G.refresh_one(player) end
end)

G.on("sbus_clear", function(event, player)
	if event.name ~= defines.events.on_gui_click then return end
	local entity = window_entity(player)
	if entity then sbus.clear_filters(entity) G.refresh_one(player) end
end)

--------------------------------------------------------------------------------
--- remote interface (the runtime test: the data and set functions of every window)
--------------------------------------------------------------------------------

local stand_ins = {}            -- name -> a table standing for a LuaPlayer (the tests, stand_in below)
local stand_in_frames = {}      -- name -> a table standing for a window's frame (issue #311, interface_fluid_view below)

--- Issue #311 (tests): a table standing for a LuaGuiElement, as much of one as the window code that builds and updates
--- a section uses (add, clear, children, name, tags, style and the fields it sets). Issue #545: every field of the `add`
--- table is kept, a child is found by its name (element.<name>) and can be destroyed, so that G.open_window and
--- G.close_window run on a stand-in of player.gui.screen.
local function stand_in_element(def)
	local el = {}
	for k, v in pairs(def) do el[k] = v end
	el.tags, el.style, el.style_name, el.children, el.valid = def.tags or {}, {}, def.style, {}, true
	el.add = function(d)
		local c = stand_in_element(d)
		--- (issue #602: at its index, as the game puts it)
		if d.index and d.index <= #el.children then table.insert(el.children, d.index, c) else el.children[#el.children + 1] = c end
		c.parent = el
		return c
	end
	el.clear = function() el.children = {} end
	el.destroy = function()
		el.valid = false
		local p = el.parent
		for i, c in ipairs(p and p.children or {}) do
			if c == el then table.remove(p.children, i) break end
		end
	end
	el.add_tab = function() end                         -- (issue #531: a tabbed pane's; its children are what was added)
	return setmetatable(el, { __index = function(t, k)
		for _, c in ipairs(rawget(t, "children")) do
			if c.name == k then return c end
		end
	end })
end
M.stand_in_element = stand_in_element                 -- (issue #336: the ME Interface Terminal's page in its test)
remote.add_interface("gregtorio-me-gui", {
	fmt = function(n) return G.fmt(n) end,
	--- issue #469 (tests): the height a part of a window may take on a screen of `height` pixels at UI scale `scale`
	fit_height = function(height, scale, reserve, max, min)
		return G.fit_height({ display_resolution = { width = 1920, height = height }, display_scale = scale }, reserve, max, min)
	end,
	--- issue #542 (tests): a hand-over buffer of a 0.5.10 save for the player `index` (the script inventory `inv` is handed
	--- over to the GUI module, as the old version kept it), and whether any is kept
	legacy_buffer = function(index, inv)
		storage.fork_me_gui_buffer = storage.fork_me_gui_buffer or {}
		storage.fork_me_gui_buffer[index] = { inv = inv, opened_tick = 0 }
	end,
	has_legacy_buffer = function(index)
		local s = storage.fork_me_gui_buffer
		return s ~= nil and (index == nil or s[index] ~= nil)
	end,
	--- issue #542 (tests): the handling flags of the pane's inventory element (in remote view or not), and what a mod update
	--- does to the windows
	pane_flags = function(remote) return G.pane_flags(remote) end,
	close_all = function() G.close_all() end,
	--- true when the entity opens an ME window (click or open key)
	has_window = function(entity) return G.has_window(entity) end,
	drive_data = function(drive) return M.drive_data(drive) end,
	--- issue #147 (tests): the tooltip of a cell slot of the drive window and the window's rebuild signature
	drive_cell_tooltip = function(drive, slot) return M.drive_cell_tooltip(drive, slot) end,
	drive_sig = function(drive) return drive_sig(drive) end,
	cell_data = function(drive, slot) return M.cell_data(drive, slot) end,
	--- issue #75: what a slot of a window gives a stack (the tooltip next to the item's own, the signature piece)
	stack_tooltip = function(stack, base) return G.stack_tooltip(stack, base) end,
	stack_ident = function(stack) return G.stack_ident(stack) end,
	--- issue #79: the description in the key of an item with tags kept in the network
	key_description = function(key) return G.key_description(key) end,
	cell_mode_caption = function(c) return M.cell_mode_caption(c) end,
	set_partition_slot = function(drive, slot, index, key) return M.set_partition_slot(drive, slot, index, key) end,
	controller_data = function(entity) return M.controller_data(entity) end,
	controller_power_text = function(entity) return M.power_text(M.controller_data(entity)) end,    -- (issue #149)
	provider_data = function(entity) return M.provider_data(entity) end,
	--- issue #335: the provider window's drop-down index of a blocking mode
	blocking_index = function(mode) return M.blocking_index(mode) end,
	--- issue #346: the line of a locked provider in its window
	locked_text = function(locked) return M.locked_text(locked) end,
	crafting_cpu_data = function(entity) return M.crafting_cpu_data(entity) end,
	crafting_cpu_title = function(entity) return M.crafting_cpu_title(M.crafting_cpu_data(entity)) end,    -- (issue #151)
	maintainer_data = function(entity) return M.maintainer_data(entity) end,
	set_maintainer_target = function(entity, signal) return M.set_maintainer_target(entity, signal) end,
	circuit_data = function(entity) return M.circuit_data(entity) end,
	set_circuit_filter = function(entity, index, key) return M.set_circuit_filter(entity, index, key) end,
	interface_data = function(entity) return M.interface_data(entity) end,
	set_interface_item = function(entity, i, elem, amount) return M.set_interface_item(entity, i, elem, amount) end,
	bus_data = function(entity) return M.bus_data(entity) end,
	storage_bus_data = function(entity) return M.storage_bus_data(entity) end,
	workbench_data = function(entity) return M.workbench_data(entity) end,
	--- issues #69, #82, #94: the workbench's partition buttons, what the picker of a slot offers, what a choice does, the
	--- right click, and the picker's lists (the groups, the entries of the allowed kinds by a search text, the qualities)
	workbench_slots = function(entity) local d = M.workbench_data(entity) return d and M.workbench_slots(d) end,
	workbench_kinds = function(entity, index) local d = M.workbench_data(entity) return d and M.workbench_kinds(d, index) end,
	workbench_set = function(entity, index, kind, name, quality) return M.workbench_set(entity, index, kind, name, quality) end,
	workbench_clear_slot = function(entity, index) return M.workbench_clear_slot(entity, index) end,
	picker_groups = function(kinds) return picker.group_names(kinds) end,
	picker_entries = function(kinds, filter, group, index) return picker.entries(kinds, filter, group, index) end,
	--- issue #800: the group a picker opens on (the preset's, the remembered one when listed, the first), what is
	--- remembered for a player (`group` given: remember it first; `forget`: clear it first), and the grid's item buttons
	--- with the quality they show, in a stand-in of the picker's frame with `tags`, after a click on quality `chosen`
	picker_initial_group = function(kinds, preset, last) return picker.initial_group(kinds, preset, last) end,
	picker_remembered = function(index, group, forget)
		if group then picker.remember(index, group) end
		if forget then picker.forget_player(index) end
		return picker.remembered(index)
	end,
	picker_grid_view = function(tags, chosen)
		local frame = stand_in_element{ type = "frame", tags = tags }
		frame.add{ type = "scroll-pane", name = "fork_me_pk_body" }
		return picker.grid_view(frame, chosen)
	end,
	--- issue #295: a player's translated names as if they had arrived (the harness has no player), and what they hold
	names_set = function(index, names) Names.set_names(index, names) end,
	names_of = function(index) return Names.names_of(index) end,
	names_version = function(index) return Names.version(index) end,
	names_pending = function(index, pending) Names.set_pending(index, pending) end,
	names_translated = function(event) Names.on_translated(event) end,
	workbench_qualities = function() return picker.qualities() end,
	--- issue #291: how many quality buttons the picker puts in a row (`n` qualities, with or without the temperature field)
	picker_quality_columns = function(n, temperature) return picker.quality_columns(n, temperature) end,
	--- issue #380: the picker's quality row built into a stand-in of its frame for `n` qualities (the game's, then made-up
	--- names: the harness cannot add quality prototypes), then a click on `chosen` (picker.quality_view)
	picker_quality_view = function(n, temperature, chosen)
		local names = picker.qualities()
		for i = #names + 1, n do names[i] = "zz-devcheck-quality-" .. i end
		while #names > n do names[#names] = nil end
		local frame = stand_in_element{ type = "frame", tags = { quality = "normal", kind = "item" } }
		local bottom = frame.add{ type = "flow", name = "bottom" }
		return picker.quality_view(frame, bottom, names, temperature, chosen)
	end,
	--- issue #803: one step of the quality keys: the pure step, and the step in a stand-in of the picker's frame with `tags`
	--- and a quality row of `n` qualities (as picker_quality_view makes them; `n` 0: no row). Returns { to = the step's
	--- answer, quality = the frame's afterwards, toggled (names), scrolled = the quality scrolled to (a row in a pane) }.
	--- Issue #812: `cursor_empty` false is a key pressed with something in the cursor (nil: an empty cursor).
	picker_cycle_quality = function(qualities, current, delta) return picker.cycle_quality(qualities, current, delta) end,
	picker_cycle_view = function(n, tags, delta, temperature, cursor_empty)
		local names = picker.qualities()
		for i = #names + 1, n do names[i] = "zz-devcheck-quality-" .. i end
		while #names > n do names[#names] = nil end
		local frame = stand_in_element{ type = "frame", tags = tags }
		local bottom = frame.add{ type = "flow", name = "bottom" }
		local out = { toggled = {} }
		local row
		if n > 0 then
			local pane
			row, pane = picker.add_quality_row(bottom, names, temperature)
			if pane then pane.scroll_to_element = function(b) out.scrolled = b.tags.quality end end
		end
		out.to = picker.step_quality(frame, delta, cursor_empty)
		out.quality = frame.tags.quality
		for _, b in ipairs(row and row.children or {}) do
			if b.toggled then out.toggled[#out.toggled + 1] = b.tags.quality end
		end
		return out
	end,
	key_of_elem = function(elem_type, value) return key_of_elem(elem_type, value) end,
	--- issue #70: the key of the picker's choice (`with_quality`: an item keeps its quality), a row from a choice
	key_of_choice = function(choice, with_quality) return picker.key_of(choice, with_quality) end,
	set_interface_choice = function(entity, i, choice, amount) return M.set_interface_choice(entity, i, choice, amount) end,
	clear_interface = function(entity) return M.clear_interface(entity) end,       -- (issue #678: the window's "Clear")
	--- issue #28, since #542 the actions of the inventory element (on_gui_inventory_action): `mode` "shift" (stack_transfer),
	--- "control" (inventory_transfer), "shift-right" (stack_split), "control-right" (inventory_split) or "remote" (a plain
	--- click in remote view) on slot `slot` of an inventory standing for the player's, in `entity`'s window (or the window
	--- named `window`); returns the reason of a refusal. (`cursor` is unused: the game moves stacks to and from the hand.)
	inventory_click = function(cursor, inventory, slot, mode, entity, window)
		local A = defines.inventory_actions
		local action = ({ shift = A.stack_transfer, control = A.inventory_transfer, ["shift-right"] = A.stack_split,
			["control-right"] = A.inventory_split, remote = A.cursor_transfer })[mode]
		return G.inventory_action(inventory, slot, action, window and G.def_named(window) or G.def_of(entity), entity, mode == "remote")
	end,
	--- Issues #176 and #177: the harness has no player and a remote call cannot carry functions, so a table standing for a
	--- LuaPlayer is made here from plain data: `spec` = { remote = in remote view, main = the main inventory (not in remote
	--- view), character = the character's main inventory (nil: no character), index = a number, gui = true: a stand-in of
	--- player.gui (issue #545: the window functions run on it) }; kept under `name`. Its sounds are recorded.
	stand_in = function(name, spec)
		local texts, sounds = {}, {}
		local sp = { object_name = "LuaPlayer", valid = true, index = spec.index or 9001, texts = texts, sounds = sounds,
			controller_type = spec.remote and defines.controllers.remote or defines.controllers.character,
			get_main_inventory = function() return not spec.remote and spec.main or nil end,
			create_local_flying_text = function(a) texts[#texts + 1] = a.text end,
			play_sound = function(a) sounds[#sounds + 1] = a.path end,
			can_reach_entity = function() return true end, force = game.forces.player, surface = spec.surface or game.surfaces[1],
			position = { x = 0, y = 0 }, cursor_stack = spec.cursor,           -- (issue #677: `cursor`, a LuaItemStack)
			cursor_ghost = spec.ghost }                                         -- (issue #754: `ghost` = { name, quality })
		--- (issue #751: a screen, `screen` = { height, scale }; without one the parts that fit themselves take their largest size)
		if spec.screen then
			sp.display_resolution = { width = 1920, height = spec.screen.height }
			sp.display_scale = spec.screen.scale or 1
		end
		if spec.gui then sp.gui = { screen = stand_in_element{ type = "empty-widget" }, relative = {} } end
		--- (issue #768: the game's pipette, recorded: { name, quality, allow_ghost }; it leaves a ghost in the cursor)
		sp.pipetted = {}
		sp.pipette = function(id, quality, allow_ghost)
			local name = type(id) == "string" and id or id.name
			sp.pipetted[#sp.pipetted + 1] = { name = name, quality = quality, allow_ghost = allow_ghost }
			sp.cursor_ghost = { name = name, quality = quality }
			return true
		end
		if spec.character then
			sp.character = { valid = true, surface = game.surfaces[1], position = { x = 0, y = 0 },
				get_inventory = function() return spec.character end }
		end
		stand_ins[name] = sp
		return true
	end,
	stand_in_inventory = function(name) return G.player_inventory(stand_ins[name]) end,
	stand_in_hand = function(name) return G.hand(stand_ins[name]) end,
	stand_in_hub = function(name) return G.platform_hub(stand_ins[name]) end,           -- (issue #749)
	stand_in_drop_buffer = function(name) return G.drop_buffer(stand_ins[name]) end,    -- (issue #542)
	parked_count = function(player) return G.parked_count(player) end,                  -- (a real player's, issue #542)
	stand_in_give_back = function(name, stack, entity) G.give_back(stand_ins[name], stack, entity) end,
	stand_in_parked = function(name) return G.parked_count(stand_ins[name]) end,
	stand_in_return_parked = function(name) return G.return_parked(stand_ins[name]) end,
	stand_in_texts = function(name) return stand_ins[name].texts end,
	--- Issue #545: the window `window` (a registered name) of the unit `unit` opened for a stand-in with `gui` (G.open_window, as the
	--- windows' open functions call it), what it built: { open, opened = it is the opened GUI, and the pane's inventory element
	--- (issue #542): inventory_bound, cursor_transfer, slots_per_row }; closing it (`sound`: for good), the sounds it got
	stand_in_open_window = function(name, window, unit)
		local sp = stand_ins[name]
		local frame = G.open_window(sp, window, "devcheck", { unit = unit })
		local el = G.find(frame, "fork_me_inv")
		local title, help = G.find(frame, "fork_me_pane_title"), G.find(frame, "fork_me_remote_help")
		return { open = sp.gui.screen.fork_me_window == frame, opened = sp.opened == frame,
			pane_title = title and title.caption and title.caption[1], pane_help = help and help.caption and help.caption[1],   -- (issue #749)
			pane_hint = title and type(title.tooltip) == "table" and title.tooltip[1] or nil,                          -- (issue #835)
			inventory_bound = el ~= nil and el.inventory == G.player_inventory(sp),
			cursor_transfer = el and el.handle_cursor_transfer, slots_per_row = el and el.slots_per_row }
	end,
	stand_in_close_window = function(name, sound) G.close_window(stand_ins[name], sound) end,
	--- Issue #543: `entity`'s window opened for a stand-in with `gui` (the open key's path, G.open_entity) and refreshed once;
	--- its block inventory elements: { { box = the flow's name, inventory, offset, size, cursor_transfer } }, and its slot
	--- buttons (block_slot) by flow name
	--- issue #753 (tests): the elements of the stand-in's window whose name starts with `prefix`, by name: { enabled, caption,
	--- tags, tooltip }
	stand_in_named = function(name, prefix)
		local frame = G.window_of(stand_ins[name])
		local out = {}
		local queue, i = { frame }, 1
		while queue[i] do
			for _, c in pairs(queue[i].children) do
				if type(c.name) == "string" and c.name:sub(1, #prefix) == prefix then
					out[c.name] = { enabled = c.enabled ~= false, caption = c.caption, tags = c.tags, tooltip = c.tooltip }
				end
				queue[#queue + 1] = c
			end
			i = i + 1
		end
		return out
	end,
	--- issue #751 (tests): the largest height of the scroll pane around the element `element` of the stand-in's window
	stand_in_scroll_height = function(name, element)
		local frame = G.window_of(stand_ins[name])
		local el = frame and G.find(frame, element)
		return el and el.parent and el.parent.style.maximal_height or nil
	end,
	stand_in_open_entity = function(name, entity)
		local sp = stand_ins[name]
		G.open_entity(sp, entity)
		local frame = G.window_of(sp)
		if not frame then return nil end
		G.refresh_one(sp)
		local out = { elements = {}, buttons = {} }
		local queue, i = { frame }, 1
		while queue[i] do
			for _, c in pairs(queue[i].children) do
				local tags = c.tags or {}
				if c.type == "inventory" and tags.fork_me_act == "block_inventory" then
					out.elements[#out.elements + 1] = { box = c.parent.name, inventory = c.inventory, offset = tags.offset,
						size = c.slots_per_row, cursor_transfer = c.handle_cursor_transfer, empty = c.empty_slot_info }
				elseif tags.fork_me_act == "block_slot" then
					out.buttons[c.parent.name] = (out.buttons[c.parent.name] or 0) + 1
				end
				queue[#queue + 1] = c
			end
			i = i + 1
		end
		return out
	end,
	--- Issue #544: in the stand-in's open window, select tab `index` of the tabbed pane `tabs` and refresh (only the shown tab of
	--- the terminal is refreshed); and the buttons below the element `element`: { { sprite, number, secondary_number, enabled
	--- (issue #602) } }
	stand_in_select_tab = function(name, tabs, index)
		local sp = stand_ins[name]
		local frame = G.window_of(sp)
		local t = frame and G.find(frame, tabs)
		if not t then return false end
		t.selected_tab_index = index
		G.refresh_one(sp)
		return true
	end,
	stand_in_numbers = function(name, element)
		local frame = G.window_of(stand_ins[name])
		local root = frame and G.find(frame, element)
		local out = {}
		local queue, i = { root }, 1
		while root and queue[i] do
			for _, c in pairs(queue[i].children) do
				if c.type == "sprite-button" then
					out[#out + 1] = { sprite = c.sprite, number = c.number, secondary_number = c.secondary_number, enabled = c.enabled }
				end
				queue[#queue + 1] = c
			end
			i = i + 1
		end
		return out
	end,
	--- Issue #543: an action on slot `slot` of a block's inventory element (`binv`, the window's slots offset by `offset`) of
	--- `entity`'s window: `mode` "click", "right", "shift", "control" or "remote" (a click in remote view), with `cursor` and the
	--- player's `inventory`; returns the reason of a refusal and "out"
	block_action = function(entity, binv, slot, mode, cursor, inventory, offset)
		local A = defines.inventory_actions
		local action = ({ click = A.cursor_transfer, right = A.cursor_split, shift = A.stack_transfer, control = A.inventory_transfer,
			remote = A.cursor_transfer })[mode]
		return G.block_action(G.def_of(entity), entity, binv, slot, action, mode ~= "remote" and cursor or nil, inventory,
			mode == "remote", offset)
	end,
	--- Issue #585: a left click on the element of the stand-in's open window whose action is `act` (and whose tags.what is `what`
	--- when given, false: any), through the action's handler; then the captions of the labels in the window's element `element` (nil: none)
	--- and the captions of its buttons. Returns false when there is no such element.
	stand_in_act = function(name, act, what, element)
		local sp = stand_ins[name]
		local frame = G.window_of(sp)
		local function each(root, fn)
			local queue, i = { root }, 1
			while root and queue[i] do
				for _, c in pairs(queue[i].children) do
					if fn(c) then return c end
					queue[#queue + 1] = c
				end
				i = i + 1
			end
		end
		local el = act and each(frame, function(c)
			local tags = c.tags or {}
			return tags.fork_me_act == act and (not what or tags.what == what)
		end)
		if act and not (el and G.run_action({ name = defines.events.on_gui_click, element = el,
			button = defines.mouse_button_type.left }, sp, el)) then return false end
		frame = G.window_of(sp)
		local labels, buttons = {}, {}
		each(frame and element and G.find(frame, element), function(c)
			if c.type == "label" then labels[#labels + 1] = c.caption end
			if c.type == "button" then buttons[#buttons + 1] = c.caption end
		end)
		return { labels = labels, buttons = buttons }
	end,
	--- Issue #677: a click (`button` "left" or "right") on the slot of the stand-in's open window whose action is `act` and whose
	--- tags.<field> is `value` (nil: the first such slot), through the action's handler (with the stand-in's cursor). False
	--- when there is no such slot. And the choice a slot of `spec` gets from the stand-in's cursor (nil: the picker opens).
	stand_in_slot_click = function(name, act, field, value, button)
		local sp = stand_ins[name]
		local frame = G.window_of(sp)
		local queue, i, el = { frame }, 1, nil
		while frame and queue[i] and not el do
			for _, c in pairs(queue[i].children) do
				local tags = c.tags or {}
				if tags.fork_me_act == act and (field == nil or tags[field] == value) then el = c break end
				queue[#queue + 1] = c
			end
			i = i + 1
		end
		if not el then return false end
		local b = button == "right" and defines.mouse_button_type.right or defines.mouse_button_type.left
		return G.run_action({ name = defines.events.on_gui_click, element = el, button = b }, sp, el)
	end,
	--- Issue #839 (tests): item `index` chosen in the drop-down of the stand-in's open window whose action is `act`, through the
	--- action's handler (the crafting tab's CPU choice); false when there is no such drop-down
	stand_in_choose = function(name, act, index)
		local sp = stand_ins[name]
		local frame = G.window_of(sp)
		local queue, i, el = { frame }, 1, nil
		while frame and queue[i] and not el do
			for _, c in pairs(queue[i].children) do
				if c.type == "drop-down" and (c.tags or {}).fork_me_act == act then el = c break end
				queue[#queue + 1] = c
			end
			i = i + 1
		end
		if not el then return false end
		el.selected_index = index
		return G.run_action({ name = defines.events.on_gui_selection_state_changed, element = el }, sp, el)
	end,
	stand_in_cursor_choice = function(name, spec) return M.cursor_choice(stand_ins[name], spec) end,
	--- Issue #754 (tests): what G.slot (or, `config`, G.key_button) makes for `key` with `tags`: its hover flag and tags; the
	--- fluid slot under the mouse of player `index`; the pipette key, the held fluid and whether the title bar of the
	--- stand-in's window shows it
	slot_view = function(key, tags, config)
		local box = stand_in_element{ type = "flow" }
		local b = config and G.key_button(box, key, tags, "hint") or G.slot(box, key, 1, tags)
		return { raise_hover_events = b.raise_hover_events, tags = b.tags, sprite = b.sprite }
	end,
	held_hover = function(index, key) G.hover_fluid(index, key) end,
	stand_in_pipette = function(name) return G.pipette(stand_ins[name]) end,
	stand_in_held = function(name) return G.held_fluid(stand_ins[name]) end,
	stand_in_pipetted = function(name) return stand_ins[name].pipetted end,               -- (issue #768)
	stand_in_held_shown = function(name)
		local frame = G.window_of(stand_ins[name])
		local label = frame and G.find(frame, "fork_me_held")
		return label ~= nil and type(label.caption) == "table" and label.caption[1] == "fork-me-gui.held-title"
	end,
	--- Issue #639: the circuit and logistic network panel of the stand-in's open window after a refresh: { visible, circuit,
	--- logistic (its sections are there), names = { [element name] = true }, captions = { [label name] = caption }, states =
	--- { [checkbox name] = state } }; `act` (optional): first a check box of the panel with that action is set to `state` through
	--- its handler, as a click does. Nil when no window is open.
	stand_in_side = function(name, act, state)
		local sp = stand_ins[name]
		local frame = G.window_of(sp)
		if not frame then return nil end
		G.refresh_one(sp)
		frame = G.window_of(sp)
		local side = frame and G.side_of(frame)
		if not side then return nil end
		local function each(fn)
			local queue, i = { side }, 1
			while queue[i] do
				for _, c in pairs(queue[i].children) do
					local r = fn(c)
					if r then return r end
					queue[#queue + 1] = c
				end
				i = i + 1
			end
		end
		if act then
			local el = each(function(c) return (c.tags or {}).fork_me_act == act and c.type == "checkbox" and c or nil end)
			if not el then return { missing = act } end
			el.state = state
			G.run_action({ name = defines.events.on_gui_checked_state_changed, element = el }, sp, el)
			G.refresh_one(sp)
			side = G.side_of(G.window_of(sp))
		end
		local out = { visible = side.visible == true, names = {}, captions = {}, states = {} }
		each(function(c)
			if c.name then
				out.names[c.name] = true
				if c.type == "label" then out.captions[c.name] = c.caption end
				if c.type == "checkbox" then out.states[c.name] = c.state end
			end
		end)
		out.circuit, out.logistic = out.names.fork_me_side_circuit == true, out.names.fork_me_side_logistic == true
		return out
	end,
	--- Issue #809 (tests): the switch of the stand-in's open window whose action is `act` set to `state` ("left", "right")
	--- through its handler, as a click does; then its state after a refresh. False when there is no such switch.
	stand_in_switch = function(name, act, state)
		local sp = stand_ins[name]
		local function find()
			local frame = G.window_of(sp)
			local queue, i = { frame }, 1
			while frame and queue[i] do
				for _, c in pairs(queue[i].children) do
					if c.type == "switch" and (c.tags or {}).fork_me_act == act then return c end
					queue[#queue + 1] = c
				end
				i = i + 1
			end
		end
		local el = find()
		if not el then return false end
		if state then
			el.switch_state = state
			G.run_action({ name = defines.events.on_gui_switch_state_changed, element = el }, sp, el)
		end
		G.refresh_one(sp)
		el = find()
		return el and el.switch_state or false
	end,
	--- Issue #651: the caption of the element `element` of the stand-in's open window after a refresh (nil: no such element)
	stand_in_caption = function(name, element)
		local sp = stand_ins[name]
		if not G.window_of(sp) then return nil end
		G.refresh_one(sp)
		local frame = G.window_of(sp)
		local el = frame and G.find(frame, element)
		return el and el.caption or nil
	end,
	stand_in_sounds = function(name) return stand_ins[name].sounds end,
	stand_in_forget = function(name) stand_ins[name] = nil stand_in_frames[name] = nil end,
	--- Issue #311: the fluid entries of an interface's window, and its fluid section built into a stand-in frame kept
	--- under `name` (like an open window between its refreshes; the harness has no player): { rebuilt = built anew by
	--- this call, none = the "no side holds fluid" line, rows = { { side, sprite, number, tooltip, elem_tooltip, value,
	--- caption } } }
	interface_fluid_entries = function(entity) return M.interface_fluid_entries(M.interface_data(entity)) end,
	--- issue #322: what a player pointing at the interface writes into its custom status (the tooltip in the world), and
	--- what the entity then holds
	interface_hover = function(entity)
		entity.custom_status = M.interface_hover_status(entity)
		return entity.custom_status
	end,
	interface_fluid_view = function(name, entity)
		local frame = stand_in_frames[name]
		if not frame then
			frame = stand_in_element{ type = "frame" }
			frame.add{ type = "flow", name = "fork_me_if_fluids" }
			stand_in_frames[name] = frame
		end
		local box = frame.children[1]
		local before = box.children[1]
		refresh_interface_fluids(frame, M.interface_data(entity))
		local first = box.children[1]
		local out = { rebuilt = first ~= before, rows = {} }
		if first and first.type == "label" then
			out.none = first.caption
		elseif first then
			local c = first.children
			for i = 1, #c, 4 do
				local side, button, bar, text = c[i], c[i + 1], c[i + 2], c[i + 3]
				out.rows[#out.rows + 1] = { side = side.caption, sprite = button.sprite, number = button.number,
					tooltip = button.tooltip, elem_tooltip = button.elem_tooltip, value = bar.value, caption = text.caption }
			end
		end
		return out
	end,
	--- Issue #511: the window of a quantum bridge or a wireless link built into a stand-in frame kept under `name` (like an
	--- open window between its refreshes; the harness has no player), `text` typed into its frequency field (nil:
	--- nothing), then refreshed as every 60 ticks: { ok = still open, text = the field's text, shown = its tag }
	qbridge_view = function(name, entity, text)
		local frame = stand_in_frames[name]
		local first = not frame
		if first then
			frame = stand_in_element{ type = "frame", tags = { unit = entity.unit_number } }
			qbridge_content(frame, entity)
			stand_in_frames[name] = frame
		end
		local f = G.find(frame, "fork_me_qb_freq")
		if text then f.text = text end
		local ok = M.refresh_qbridge({ valid = true, can_reach_entity = function() return true end }, frame, first)
		return { ok = ok, text = f.text, shown = f.tags.shown }
	end,
	--- Issue #629: the window of an ME P2P tunnel built into a stand-in frame and refreshed: { ok, text (the field), role (the
	--- switch's state), status (the status line's caption) }
	p2p_view = function(entity)
		local frame = stand_in_element{ type = "frame", tags = { unit = entity.unit_number } }
		M.p2p_content(frame)
		local ok = M.refresh_p2p({ valid = true, can_reach_entity = function() return true end }, frame, true)
		return { ok = ok, text = G.find(frame, "fork_me_p2p_freq").text, role = G.find(frame, "fork_me_p2p_role").switch_state,
			status = G.find(frame, "fork_me_p2p_status").caption, carry = G.find(frame, "fork_me_p2p_carry").caption }
	end,
	--- Issue #531: the ME Logistic Interface's window built into a stand-in frame and refreshed: { ok, status, net, rows (the
	--- request tab's row buttons: { key, red }), asked (the request rows' "asks" captions), accept }
	lif_view = function(entity)
		local frame = stand_in_element{ type = "frame", tags = { unit = entity.unit_number } }
		lif_content(frame)
		local ok = M.refresh_logistic_interface({ valid = true, can_reach_entity = function() return true end }, frame)
		local out = { ok = ok, rows = {}, asked = {} }
		local box = G.find(frame, "fork_me_lif_rows_request")
		local t = box and box.children[1]
		for _, c in ipairs(t and t.children or {}) do
			if c.type == "sprite-button" then out.rows[#out.rows + 1] = { sprite = c.sprite, red = c.style == "red_slot_button" } end
		end
		local i = 1
		while G.find(frame, "fork_me_lif_asked_" .. i) do
			out.asked[i] = G.find(frame, "fork_me_lif_asked_" .. i).caption
			i = i + 1
		end
		out.status = G.find(frame, "fork_me_lif_status").caption
		out.net = G.find(frame, "fork_me_lif_net").caption
		out.accept = G.find(frame, "fork_me_lif_accept").state
		out.auto, out.auto_line = G.find(frame, "fork_me_lif_auto").state, G.find(frame, "fork_me_lif_auto_line").caption   -- (issue #532)
		out.auto_list = #G.find(frame, "fork_me_lif_auto_list").children
		out.mode, out.mode_line = G.find(frame, "fork_me_lif_mode").state, G.find(frame, "fork_me_lif_mode_line").caption   -- (issue #537)
		out.auto_offer = #G.find(frame, "fork_me_lif_auto_offer").children
		out.auto_enabled = G.find(frame, "fork_me_lif_auto").enabled
		return out
	end,
	--- Issue #514: the ME Terminal's row above the tabs (the search, the quality filter) built into a stand-in for a player
	--- whose terminal state has the quality filter `quality` (nil: any): { { type, name, items, selected_index } per element }
	terminal_top_view = function(quality)
		local frame = stand_in_element{ type = "frame" }
		local top = terminal.build_top(frame, { filter = "", quality = quality })
		local out = {}
		for i, c in ipairs(top.children) do
			out[i] = { type = c.type, name = c.name, items = c.items, selected_index = c.selected_index }
		end
		return out
	end,
	--- issue #804: one step of the quality keys in the quality drop-down of a row built for the filter `quality`, with an
	--- empty cursor or not: { to = the step's answer, selected_index = the drop-down's afterwards, name = its quality (nil:
	--- "Any quality") }; nil without a drop-down (a game with one quality)
	terminal_quality_step = function(quality, delta, cursor_empty)
		local frame = stand_in_element{ type = "frame" }
		local top = terminal.build_top(frame, { filter = "", quality = quality })
		for _, c in ipairs(top.children) do
			if c.name == "fork_me_quality" then
				local to = terminal.step_quality_filter(c, delta, cursor_empty)
				return { to = to, selected_index = c.selected_index, name = c.tags.names[c.selected_index - 1] }
			end
		end
		return nil
	end,
	forget_player = function(index) G.forget_player(index) end,      -- (issue #179: what on_player_removed does)
	--- every registered window: { [name] = { pane = true, shift = has a shift + click target, control, message } }
	windows = function() return G.window_list() end,
	--- a click on slot `slot` of the block in `entity`'s window (its cards, its cell); returns the reason of a refusal
	block_click = function(entity, slot, cursor, inventory, shift)
		return G.block_click(G.def_of(entity), entity, slot, cursor, inventory, shift)
	end,
})

return M
