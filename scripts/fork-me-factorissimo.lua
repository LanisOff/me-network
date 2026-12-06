--------------------------------------------------------------------------------
--- ME CABLE THROUGH A FACTORY PORT OF FACTORISSIMO (the mod factorissimo-2-notnotmelon, Factorissimo 3; guide: docs/AE2.md
--- "Factorissimo")
---   * A factory building of Factorissimo has ports in its walls: a tile outside next to the building and a tile inside on
---     the factory floor, where its own connections (belts, pipes, circuit wires) pass. An ME Cable on the outside tile and
---     an ME Cable on the inside tile of one port are neighbours as if they stood side by side: a factory port link of the
---     graph (N.set_flink), so the networks on both sides are one network. Only the ME Cable, of one force on both sides;
---     the ME Underground Cable is a pipe to ground, which Factorissimo takes for a pipe of its own fluid connection.
---     A tile may be a port of several factories (the tile between two buildings a tile apart, the inside tile of a factory
---     next to a factory in it): its cable is linked through each of them.
---   * No link through a factory that Factorissimo does not run (`inactive`: a factory in a factory without its recursion
---     research, or on a surface it does not allow), as for its own connections.
---   * Factorissimo's list of connection kinds is closed to other mods, so this module looks for the ports itself, through the
---     remote interface `factorissimo` (always guarded: the mod active, the interface and the function there, pcall, the
---     answer checked): `find_surrounding_factory(surface, position)` for a cable on a factory floor,
---     `find_factories_by_area{ surface, area }` for a cable next to a building. A factory is a table { id, built, inactive,
---     force, building, outside_surface, inside_surface, outside_x/y, inside_x/y, layout = { connections = { [cid] =
---     { outside_x/y, inside_x/y, direction_in, direction_out } } } }; a port's tiles are the factory's position plus the
---     connection's.
---   * When a port is looked at (M.check, which also looks for the cables on its two tiles): a built (or cloned) ME Cable at
---     once; a removed cable needs nothing (the graph drops the links of a removed member); a factory building that is mined
---     or dies takes the links of its ports at once (M.on_removed). Everything else in the network's slow step (every 60
---     ticks, N.slow_hooks; M.slow), each with a budget: a factory building that was built (a factory picked up and put down
---     again keeps the cables on its floor: its ports are scanned, `dirty`); the ports in `queue`, QUEUE_CHECKS per step (the
---     ports of a removed building, since Factorissimo builds a building anew when a script destroyed it; every port after
---     Factorissimo's recursion research or a map setting changed, which decide the factories it runs); a port whose building
---     or cable is gone; and SLOW_CHECKS ports per step in turn. Never a walk over the factories of the map.
---   * An old save: on_configuration_changed looks once at the ME Cables on Factorissimo's factory floors (`scanned`), so
---     cables that stood on both tiles of a port before this module are linked. Factorissimo taken out of a save: every link
---     and record goes (its floors stay as surfaces, with the cables on them).
---   * Without Factorissimo nothing here runs.
--- State: storage.fork_me_factorissimo = { ports = { [key] = rec }, by_unit = { [unit] = { [key] = true } },
--- dirty = { { surface, x, y } }, queue = { [key] = true }, all, cursor, scanned, budget }, key = factory id .. ":" ..
--- connection id, rec = { building, outside, inside, units = { outside, inside }, linked = { unit, unit } }: the factory
--- building while the factory runs, the cable entities on the two tiles (either may be missing) and their unit numbers, the
--- two units this port linked. The links are the network's state (storage.fork_me_net.flink).
--------------------------------------------------------------------------------

local N = require("scripts.fork-me-network")

local M = {}

local MOD, IFACE = "factorissimo-2-notnotmelon", "factorissimo"
local CABLE = "me-cable"
local BUILDING_TYPE = "storage-tank"                    -- (Factorissimo's factory buildings)
local SLOW_CHECKS = 8                                   -- ports looked at in turn per slow step
local QUEUE_CHECKS = 16                                 -- queued ports looked at per slow step
local SIDES = { "outside", "inside" }
--- a direction as the bit of the cable picture (scripts/fork-me-network.lua, update_cable)
local SIDE_BIT = { [defines.direction.north] = 1, [defines.direction.east] = 2, [defines.direction.south] = 4,
	[defines.direction.west] = 8 }
--- Factorissimo's technologies that decide which factories in factories it runs
local RECURSION = { ["factory-recursion-t1"] = true, ["factory-recursion-t2"] = true }

function M.active() return script.active_mods[MOD] ~= nil and remote.interfaces[IFACE] ~= nil end

--- a function of Factorissimo's remote interface, guarded; nil when it is not there or failed
local function call(fn, ...)
	local iface = script.active_mods[MOD] and remote.interfaces[IFACE]
	if not (iface and iface[fn]) then return nil end
	local ok, answer = pcall(remote.call, IFACE, fn, ...)
	if ok then return answer end
	return nil
end

--- `scanned`: a state made by the first event of a game needs no scan of an old save
local function state(scanned)
	local st = storage.fork_me_factorissimo
	if not st then
		st = { ports = {}, by_unit = {}, dirty = {}, queue = {}, scanned = scanned ~= false }
		storage.fork_me_factorissimo = st
	end
	return st
end

--- is `f` a factory table with everything this module reads? (its building is missing while it is picked up)
local function usable(f)
	return type(f) == "table" and f.id ~= nil and type(f.layout) == "table" and type(f.layout.connections) == "table"
		and type(f.outside_x) == "number" and type(f.outside_y) == "number"
		and type(f.inside_x) == "number" and type(f.inside_y) == "number"
		and f.outside_surface ~= nil and f.outside_surface.valid and f.inside_surface ~= nil and f.inside_surface.valid
end

--- does the factory stand (its building built) and does Factorissimo run it?
local function runs(f)
	return f.built == true and not f.inactive and f.building ~= nil and f.building.valid
end

--- the tile centre of the side `side` ("outside", "inside") of the connection `c` of the factory `f` (nil: `c` has none)
local function port_position(f, c, side)
	local x, y = type(c) == "table" and c[side .. "_x"], type(c) == "table" and c[side .. "_y"]
	if type(x) ~= "number" or type(y) ~= "number" then return nil end
	return f[side .. "_x"] + x, f[side .. "_y"] + y
end

--- does `entity` stand on the `side` tile of the connection `cid` of `f`?
local function on_port(f, cid, side, entity)
	local x, y = port_position(f, f.layout.connections[cid], side)
	local p = entity.position
	return x ~= nil and entity.surface == f[side .. "_surface"] and math.abs(x - p.x) < 0.4 and math.abs(y - p.y) < 0.4
end

--- the ports whose tile the entity stands on: { { f, cid, side } }, the port of the floor it stands on first, then those of
--- the buildings next to it in the order of their factory ids. The inside tile of a factory that is picked up is still its
--- port (the floor stays); an outside tile is found through the building.
local function find_ports(entity)
	local ports = {}
	local surface, position = entity.surface, entity.position
	if call("is_factorissimo_surface", surface) then
		local f = call("find_surrounding_factory", surface, position)
		if usable(f) and f.inside_surface == surface then
			for cid in pairs(f.layout.connections) do
				if on_port(f, cid, "inside", entity) then ports[#ports + 1] = { f, cid, "inside" } end
			end
		end
	end
	local list = call("find_factories_by_area", { surface = surface,
		area = { { position.x - 1, position.y - 1 }, { position.x + 1, position.y + 1 } } })
	local outside = {}
	for _, f in pairs(type(list) == "table" and list or {}) do
		if usable(f) and f.built == true and f.outside_surface == surface then
			for cid in pairs(f.layout.connections) do
				if on_port(f, cid, "outside", entity) then outside[#outside + 1] = { f, cid, "outside" } end
			end
		end
	end
	table.sort(outside, function(p, q) return tostring(p[1].id) .. ":" .. p[2] < tostring(q[1].id) .. ":" .. q[2] end)
	for _, port in ipairs(outside) do ports[#ports + 1] = port end
	return ports
end

--- the ME Cable on the `side` tile of the connection `cid` of `f` (nil: none)
local function cable_at(f, cid, side)
	local x, y = port_position(f, f.layout.connections[cid], side)
	if not x then return nil end
	return f[side .. "_surface"].find_entities_filtered{ position = { x, y }, name = CABLE, limit = 1 }[1]
end

--- the cable (nil: none) on the `side` tile of the record
local function set_side(st, key, rec, side, entity)
	local old = rec.units[side]
	local set = old and st.by_unit[old]
	if set then
		set[key] = nil
		if next(set) == nil then st.by_unit[old] = nil end
	end
	rec[side] = entity
	rec.units[side] = entity and entity.unit_number or nil
	if entity then
		local unit = entity.unit_number
		st.by_unit[unit] = st.by_unit[unit] or {}
		st.by_unit[unit][key] = true
	end
end

local function record(st, key)
	local rec = st.ports[key]
	if not rec then
		rec = { units = {} }
		st.ports[key] = rec
	end
	return rec
end

--- the link this port made goes
local function unlink(rec)
	if not rec.linked then return end
	N.unset_flink(rec.linked[1], rec.linked[2])
	rec.linked = nil
end

local function forget(st, key)
	local rec = st.ports[key]
	if not rec then return end
	unlink(rec)
	for _, side in ipairs(SIDES) do set_side(st, key, rec, side, nil) end
	st.ports[key] = nil
	st.queue[key] = nil
end

local function keys_of(set)
	local keys = {}
	for key in pairs(set) do keys[#keys + 1] = key end
	table.sort(keys)
	return keys
end

--- The port record `key` against the factory `f` (nil: Factorissimo is asked for the factory of the port's cables): the
--- cables on its two tiles are looked for, and linked when both are there, have one force, and the factory is built and
--- runs; else the link this port made goes. A record without a cable, or of a factory that is gone, is forgotten. Returns
--- true when the port is linked.
function M.check(key, f)
	local st = state()
	local rec = st.ports[key]
	if not rec then return false end
	for _, side in ipairs(SIDES) do
		if rec[side] and not rec[side].valid then set_side(st, key, rec, side, nil) end
	end
	local cid = key:match(":(.*)$")
	if not f then
		for _, side in ipairs({ "inside", "outside" }) do   -- (the inside cable first: it finds a factory that is picked up too)
			local e = rec[side]
			for _, port in ipairs(e and find_ports(e) or {}) do
				if tostring(port[1].id) .. ":" .. port[2] == key then f = port[1] end
			end
			if f then break end
		end
	end
	if not (usable(f) and f.layout.connections[cid]) then   -- no such port (any more), or no cable that finds it
		forget(st, key)
		return false
	end
	--- the cables on the two tiles as they stand now (a factory that is picked up has no outside tile)
	for _, side in ipairs(SIDES) do
		local e = rec[side]
		local there = side == "inside" or f.built == true
		if not there then
			if e then set_side(st, key, rec, side, nil) end
		elseif not (e and on_port(f, cid, side, e)) then
			set_side(st, key, rec, side, cable_at(f, cid, side))
		end
	end
	local a, b = rec.outside, rec.inside
	if not (a or b) then
		forget(st, key)
		return false
	end
	rec.building = runs(f) and f.building or nil
	local ok = a ~= nil and b ~= nil and runs(f) and a.force == b.force
	if ok then
		local au, bu = a.unit_number, b.unit_number
		if rec.linked and (rec.linked[1] ~= au or rec.linked[2] ~= bu) then unlink(rec) end
		--- the arm of each cable's picture: the outside one towards the building, the inside one into the wall
		local c = f.layout.connections[cid]
		N.set_flink(a, b, SIDE_BIT[c.direction_in], SIDE_BIT[c.direction_out])
		rec.linked = { au, bu }
	else
		unlink(rec)
	end
	return ok
end

--- every port of the factory `f` with an ME Cable on one of its tiles gets its record and is checked
local function scan(st, f)
	for _, cid in ipairs(keys_of(f.layout.connections)) do
		if cable_at(f, cid, "inside") or (f.built == true and cable_at(f, cid, "outside")) then
			local key = tostring(f.id) .. ":" .. cid
			record(st, key)
			M.check(key, f)
		end
	end
end

--- An ME Cable was built (or cloned): every port whose tile it stands on gets its record and is checked. After the graph
--- registered the cable. A factory building was built: its ports are scanned in the next slow step (Factorissimo makes or
--- unpacks the factory in its own handler of the same event).
function M.on_built(entity)
	if not (entity and entity.valid) then return end
	if entity.type == BUILDING_TYPE then
		if M.active() and call("has_layout", entity.name) then
			local st = state()
			st.dirty[#st.dirty + 1] = { surface = entity.surface.index, x = entity.position.x, y = entity.position.y }
		end
		return
	end
	if not (entity.name == CABLE and M.active()) then return end
	local ports = find_ports(entity)
	if not ports[1] then return end
	local st = state()
	for _, port in ipairs(ports) do
		local f, cid, side = port[1], port[2], port[3]
		local key = tostring(f.id) .. ":" .. cid
		set_side(st, key, record(st, key), side, entity)
		M.check(key, f)
	end
end

--- A factory building is mined, died or was destroyed: the links of its ports go at once. Factorissimo may keep the factory
--- (it builds the building anew when a script destroyed it), so these ports are asked again in the slow step.
function M.on_removed(entity)
	local st = storage.fork_me_factorissimo
	if not (st and entity and entity.valid and entity.type == BUILDING_TYPE and next(st.ports)) then return end
	for _, key in ipairs(keys_of(st.ports)) do
		local rec = st.ports[key]
		if rec.building == entity then
			unlink(rec)
			rec.building = nil
			st.queue[key] = true
		end
	end
end

--- every port is asked anew, QUEUE_CHECKS per slow step: which factories Factorissimo runs may have changed
local function recheck_all()
	local st = storage.fork_me_factorissimo
	if st and next(st.ports) then st.all = true end
end

function M.on_research(event)
	if event.research and RECURSION[event.research.name] then recheck_all() end
end

function M.on_setting_changed(event)
	if event.setting_type == "runtime-global" then recheck_all() end
end

--- the slow step (every 60 ticks): see the head of the file
function M.slow()
	local st = storage.fork_me_factorissimo
	if not (st and M.active()) then return end
	if st.dirty[1] then
		local dirty = st.dirty
		st.dirty = {}
		for _, d in ipairs(dirty) do
			local surface = game.get_surface(d.surface)
			local list = surface and call("find_factories_by_area", { surface = surface,
				area = { { d.x - 1, d.y - 1 }, { d.x + 1, d.y + 1 } } })
			for _, f in pairs(type(list) == "table" and list or {}) do
				if usable(f) and f.built == true then scan(st, f) end
			end
		end
	end
	if not next(st.ports) then
		st.all = nil
		return
	end
	if st.all then
		st.all = nil
		for key in pairs(st.ports) do st.queue[key] = true end
	end
	--- what needs no question: a cable or a building that is gone
	for key, rec in pairs(st.ports) do
		if (rec.outside and not rec.outside.valid) or (rec.inside and not rec.inside.valid)
			or (rec.building and not rec.building.valid) then
			st.queue[key] = true
		end
	end
	if next(st.queue) then
		local keys = keys_of(st.queue)
		for i = 1, math.min(#keys, QUEUE_CHECKS) do
			st.queue[keys[i]] = nil
			M.check(keys[i])
		end
	end
	--- SLOW_CHECKS ports in turn, in the order of their keys, after the one of the last step
	local budget = st.budget or SLOW_CHECKS
	if budget < 1 then return end
	local keys = keys_of(st.ports)
	local from = 1
	if st.cursor then
		from = #keys + 1
		for i, key in ipairs(keys) do
			if key > st.cursor then
				from = i
				break
			end
		end
		if from > #keys then from = 1 end
	end
	local last
	for i = from, math.min(#keys, from + budget - 1) do
		last = keys[i]
		M.check(last)
	end
	st.cursor = last
end
N.slow_hooks[#N.slow_hooks + 1] = M.slow

--- the ME Cables on Factorissimo's factory floors, each as if it was built now (the cable on the outside tile of a port is
--- found from the inside one)
function M.rescan()
	if not M.active() then return end
	for _, surface in pairs(game.surfaces) do
		if call("is_factorissimo_surface", surface) then
			for _, e in pairs(surface.find_entities_filtered{ name = CABLE }) do M.on_built(e) end
		end
	end
end

--- every link and every record goes
function M.forget()
	local st = storage.fork_me_factorissimo
	if not st then return end
	for _, key in ipairs(keys_of(st.ports)) do forget(st, key) end
	st.dirty, st.queue, st.all, st.cursor = {}, {}, nil, nil
end

--- Factorissimo is no longer in the save: its factory floors stay as surfaces, with the ME Cables on them
function M.cleanup()
	M.forget()
	storage.fork_me_factorissimo = nil
end

function M.on_configuration_changed()
	if not M.active() then
		M.cleanup()
		return
	end
	local st = state(false)
	if not st.scanned then
		st.scanned = true
		M.rescan()
	end
end

remote.add_interface("me-network-factorissimo", {
	--- the port of the ME Cable `entity`: { key, linked } (nil: it stands on no port; the first key of several)
	info = function(entity)
		local st = storage.fork_me_factorissimo
		local set = st and entity and entity.valid and st.by_unit[entity.unit_number]
		local key = set and keys_of(set)[1]
		if not (key and st.ports[key]) then return nil end
		return { key = key, linked = N.flink_of(entity) ~= nil }
	end,
	--- the slow step now (tests: without waiting for the next one)
	step = function() M.slow() end,
	--- tests: the ports looked at in turn per slow step (nil: the default), so a test sees what the queues alone do
	budget = function(n) state().budget = n end,
	--- tests: every link and record forgotten (a save from before this module), and the scan of on_configuration_changed
	forget = function() M.forget() end,
	rescan = function() M.rescan() end,
	--- tests: what on_configuration_changed does when Factorissimo was taken out of the save
	cleanup_as_if_removed = function() M.cleanup() end,
})

return M
