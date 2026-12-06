--------------------------------------------------------------------------------
--- ME CABLE THROUGH A FACTORY PORT OF FACTORISSIMO (the mod factorissimo-2-notnotmelon, Factorissimo 3; guide: docs/AE2.md
--- "Factorissimo")
---   * A factory building of Factorissimo has ports in its walls: a tile outside next to the building and a tile inside on
---     the factory floor, where its own connections (belts, pipes, circuit wires) pass. An ME Cable on the outside tile and
---     an ME Cable on the inside tile of one port are neighbours as if they stood side by side: a factory port link of the
---     graph (N.set_flink), so the networks on both sides are one network. Only the ME Cable, of one force on both sides;
---     the ME Underground Cable is a pipe to ground, which Factorissimo takes for a pipe of its own fluid connection.
---   * No link through a factory that Factorissimo does not run (`inactive`: a factory in a factory without its recursion
---     research, or on a surface it does not allow), as for its own connections.
---   * Factorissimo's list of connection kinds is closed to other mods, so this module looks for the ports itself, through the
---     remote interface `factorissimo` (always guarded: the mod active, the interface and the function there, pcall, the
---     answer checked): `find_surrounding_factory(surface, position)` for a cable on a factory floor,
---     `find_factories_by_area{ surface, area }` for a cable next to a building. A factory is a table { id, built, inactive,
---     force, building, outside_surface, inside_surface, outside_x/y, inside_x/y, layout = { connections = { [cid] =
---     { outside_x/y, inside_x/y } } } }; a port's tiles are the factory's position plus the connection's.
---   * Without Factorissimo nothing here runs.
--- State: storage.fork_me_factorissimo = { ports = { [key] = rec }, by_unit = { [unit] = key } }, key = factory id .. ":" ..
--- connection id, rec = { building, bx, by, outside, inside }: the factory building and where it stood, the cable entities on
--- the two tiles (either may be missing). The links are the network's state (storage.fork_me_net.flink).
--------------------------------------------------------------------------------

local N = require("scripts.fork-me-network")

local M = {}

local MOD, IFACE = "factorissimo-2-notnotmelon", "factorissimo"
local CABLE = "me-cable"

function M.active() return script.active_mods[MOD] ~= nil and remote.interfaces[IFACE] ~= nil end

--- a function of Factorissimo's remote interface, guarded; nil when it is not there or failed
local function call(fn, ...)
	local iface = script.active_mods[MOD] and remote.interfaces[IFACE]
	if not (iface and iface[fn]) then return nil end
	local ok, answer = pcall(remote.call, IFACE, fn, ...)
	if ok then return answer end
	return nil
end

local function state()
	local st = storage.fork_me_factorissimo
	if not st then
		st = { ports = {}, by_unit = {} }
		storage.fork_me_factorissimo = st
	end
	return st
end

--- is `f` a factory table with everything this module reads?
local function usable(f)
	return type(f) == "table" and f.id ~= nil and type(f.layout) == "table" and type(f.layout.connections) == "table"
		and type(f.outside_x) == "number" and type(f.outside_y) == "number"
		and type(f.inside_x) == "number" and type(f.inside_y) == "number"
		and f.outside_surface ~= nil and f.outside_surface.valid and f.inside_surface ~= nil and f.inside_surface.valid
		and f.building ~= nil and f.building.valid
end

--- the tile centre of the side `side` ("outside", "inside") of the connection `c` of the factory `f`
local function port_position(f, c, side)
	return f[side .. "_x"] + c[side .. "_x"], f[side .. "_y"] + c[side .. "_y"]
end

--- the connection id of `f` whose `side` tile is at `position` (nil: none)
local function port_at(f, side, position)
	for cid, c in pairs(f.layout.connections) do
		if type(c) == "table" and type(c[side .. "_x"]) == "number" and type(c[side .. "_y"]) == "number" then
			local x, y = port_position(f, c, side)
			if math.abs(x - position.x) < 0.4 and math.abs(y - position.y) < 0.4 then return cid end
		end
	end
	return nil
end

--- the factory, connection id and side of the port whose tile the entity stands on (nil: on none)
local function find_port(entity)
	local surface, position = entity.surface, entity.position
	if call("is_factorissimo_surface", surface) then
		local f = call("find_surrounding_factory", surface, position)
		if usable(f) and f.inside_surface == surface then
			local cid = port_at(f, "inside", position)
			if cid then return f, cid, "inside" end
		end
	end
	local list = call("find_factories_by_area", { surface = surface,
		area = { { position.x - 1, position.y - 1 }, { position.x + 1, position.y + 1 } } })
	if type(list) == "table" then
		for _, f in pairs(list) do
			if usable(f) and f.outside_surface == surface then
				local cid = port_at(f, "outside", position)
				if cid then return f, cid, "outside" end
			end
		end
	end
	return nil
end

--- the ME Cable on the `side` tile of the connection `cid` of `f` (nil: none)
local function cable_at(f, cid, side)
	local c = f.layout.connections[cid]
	local x, y = port_position(f, c, side)
	local found = f[side .. "_surface"].find_entities_filtered{ position = { x, y }, name = CABLE, limit = 1 }
	return found[1]
end

local function forget_side(st, rec, side)
	local e = rec[side]
	rec[side] = nil
	if e and e.valid and st.by_unit[e.unit_number] then st.by_unit[e.unit_number] = nil end
end

--- The port record `key` against the factory `f` (nil: Factorissimo is asked for the factory of the record's building): the
--- two cables are linked when both stand on their tiles, have one force, and the factory is built and runs; else their link
--- goes. A record without a cable is forgotten. Returns true when the port is linked.
function M.check(key, f)
	local st = state()
	local rec = st.ports[key]
	if not rec then return false end
	for _, side in ipairs({ "outside", "inside" }) do
		if rec[side] and not rec[side].valid then rec[side] = nil end
	end
	local a, b = rec.outside, rec.inside
	if not f and rec.building.valid then f = call("get_factory_by_building", rec.building) end
	local ok = a ~= nil and b ~= nil and usable(f) and f.building == rec.building
		and f.built == true and not f.inactive and a.force == b.force
	if ok then
		local cid = key:match(":(.*)$")
		ok = f.layout.connections[cid] ~= nil and port_at(f, "outside", a.position) == cid and a.surface == f.outside_surface
			and port_at(f, "inside", b.position) == cid and b.surface == f.inside_surface
	end
	if ok then
		N.set_flink(a, b)
	else
		if a and b and N.flink_of(a) == b.unit_number then N.set_flink(a, nil) end
		if not (a or b) then
			st.ports[key] = nil
		elseif not (usable(f) and f.building == rec.building) then        -- the building is gone: nothing to wait for
			forget_side(st, rec, "outside")
			forget_side(st, rec, "inside")
			st.ports[key] = nil
		end
	end
	return ok
end

--- An ME Cable was built (or cloned): when it stands on a port's tile, the port's record gets it and the cable on the other
--- tile, and the port is checked. After the graph registered the cable.
function M.on_built(entity)
	if not (entity and entity.valid and entity.name == CABLE and M.active()) then return end
	local f, cid, side = find_port(entity)
	if not f then return end
	local st = state()
	local key = f.id .. ":" .. cid
	local rec = st.ports[key]
	if not rec or rec.building ~= f.building then
		rec = { building = f.building, bx = f.building.position.x, by = f.building.position.y }
		st.ports[key] = rec
	end
	rec[side] = entity
	st.by_unit[entity.unit_number] = key
	local other = side == "outside" and "inside" or "outside"
	if not (rec[other] and rec[other].valid) then
		rec[other] = cable_at(f, cid, other)
		if rec[other] then st.by_unit[rec[other].unit_number] = key end
	end
	M.check(key, f)
end

remote.add_interface("me-network-factorissimo", {
	--- the port of the ME Cable `entity`: { key, linked } (nil: it stands on no port)
	info = function(entity)
		local st = storage.fork_me_factorissimo
		local key = st and entity and entity.valid and st.by_unit[entity.unit_number]
		if not (key and st.ports[key]) then return nil end
		return { key = key, linked = N.flink_of(entity) ~= nil }
	end,
})

return M
