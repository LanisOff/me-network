--- Runtime test of the ME Cable through a factory port of Factorissimo (scripts/fork-me-factorissimo.lua): an ME Cable on the
--- outside tile of a port of a factory building and an ME Cable on its inside tile are one network. Without Factorissimo
--- (`devcheck.py runtime --with-mod factorissimo-2-notnotmelon`) the test reports itself skipped.
--- A factory-1 on Nauvis; west of it a controller, a drive with 100 iron plates and cables down the column next to its four
--- west ports (w1 to w4), so every outside port cable is in the controller's network.
--- * w1: the outside cable, then the inside one: one network at once, the inside cable counts the plates; the inside cable
---   removed: two networks; built again: one; still one after the graph rebuild; a clone of the outside cable has no link.
--- * w2: the inside cable first, then the outside one: one network.
--- * w3: an ME Underground Cable on the inside tile: no link.
--- * w4: the inside cable of another force: no link.
--- Then, over the next ticks (the module's slow step runs every 60 ticks):
--- * the building dies (biters): the links of its ports go at once; the saved factory is built again at its place (a revive
---   with the factory's id, as Factorissimo unpacks a factory item): w1 and w2 are linked again 70 ticks later;
--- * a factory-1 inside the factory, without the recursion research, is not run by Factorissimo (`inactive`): the cables on
---   its port n1 are not linked; after the research they are, 70 ticks later;
--- * old saves: with every port forgotten (`forget`) the map scan of on_configuration_changed (`rescan`) links them again;
--- * Factorissimo taken out of the save (`cleanup_as_if_removed`): no link and no record is left.
--- Loaded by control.lua like krastorio2.lua.

local NET, FI, FAC = "gregtorio-me-network", "me-network-factorissimo", "factorissimo"
local BX, BY = 700, 300
local CHECK = 320
local IRON = "iron-plate"
local FIELDS = { "id", "built", "force", "building", "outside_surface", "inside_surface", "outside_x", "outside_y", "inside_x",
	"inside_y", "layout" }

local function active() return script.active_mods["factorissimo-2-notnotmelon"] ~= nil end

return function(H)
	local me_place, me_report, power, me_drive = H.me_place, H.me_report, H.power, H.me_drive
	local T = {}

	function T.setup(s)
		local fails = {}
		if not active() then return fails end
		local building = me_place(s, fails, "factorissimo", "factory-1", BX, BY)
		--- a second factory a tile east of it: the outside tiles of the first one's east ports are those of its west ports
		local second = me_place(s, fails, "factorissimo", "factory-1", BX + 9, BY)
		power(s, fails, "factorissimo", BX - 13, BY + 2)
		me_place(s, fails, "factorissimo", "me-network-controller", BX - 7, BY - 2)      -- tiles BX-8..BX-7, BY-3..BY-2
		me_drive(s, fails, "factorissimo", BX - 5.5, BY - 3.5, { [IRON] = 100 }, "1k")
		for dy = -2.5, 2.5 do me_place(s, fails, "factorissimo", "me-cable", BX - 5.5, BY + dy) end
		storage.factorissimo_scene = { building = building, second = second }
		return fails
	end

	function T.tick()
		local st = storage.factorissimo_test
		if st and st.done then return end
		if game.tick < CHECK then return end
		if st then return T.later(st) end
		st = { done = true }
		storage.factorissimo_test = st
		if not active() then
			me_report("FACTORISSIMO", "ME Cable through a Factorissimo factory port", {}, "skipped: no Factorissimo")
			return
		end
		local problems = {}
		local function expect(ok, what) if not ok then problems[#problems + 1] = what end end
		local building = storage.factorissimo_scene and storage.factorissimo_scene.building
		local f = building and building.valid and remote.call(FAC, "get_factory_by_building", building)
		local missing = {}
		for _, k in ipairs(FIELDS) do if not (f and f[k] ~= nil) then missing[#missing + 1] = k end end
		for _, cid in ipairs({ "w1", "w2", "w3", "w4" }) do
			local c = f and f.layout and f.layout.connections and f.layout.connections[cid]
			if not (c and c.outside_x and c.outside_y and c.inside_x and c.inside_y) then missing[#missing + 1] = "layout.connections." .. cid end
		end
		if #missing > 0 then
			expect(false, "the factory of Factorissimo lacks: " .. table.concat(missing, ", "))
		else
			local out_s, in_s = f.outside_surface, f.inside_surface
			local function same(a, b) return remote.call(NET, "same_network", a, b) end
			local function of(x) return remote.call(NET, "flink_of", x) end
			local function outside(cid, extra)
				local c = f.layout.connections[cid]
				return me_place(out_s, problems, cid .. " outside", "me-cable", f.outside_x + c.outside_x, f.outside_y + c.outside_y, extra)
			end
			local function inside(cid, extra, name)
				local c = f.layout.connections[cid]
				return me_place(in_s, problems, cid .. " inside", name or "me-cable", f.inside_x + c.inside_x, f.inside_y + c.inside_y, extra)
			end
			--- a connection of Factorissimo's own on n1 (a belt into the factory): the factory table it hands out then holds it
			local cn = f.layout.connections.n1
			me_place(out_s, problems, "n1 belt outside", "transport-belt", f.outside_x + cn.outside_x, f.outside_y + cn.outside_y,
				{ direction = defines.direction.south })
			me_place(in_s, problems, "n1 belt inside", "transport-belt", f.inside_x + cn.inside_x, f.inside_y + cn.inside_y,
				{ direction = defines.direction.south })
			local ok_f, f_now = pcall(remote.call, FAC, "get_factory_by_building", building)
			expect(ok_f and f_now and f_now.connections and f_now.connections.n1 ~= nil,
				"no belt connection of Factorissimo on n1: " .. tostring(ok_f and "none" or f_now))
			--- w1
			local o1 = outside("w1")
			expect(o1 and of(o1) == nil, "w1: a link with no cable inside")
			--- the cable's picture is 1 + N + 2E + 4S + 8W: the outside cable has the column's cable west of it
			expect(o1 and o1.graphics_variation == 9, "w1: the outside cable's picture before the link: " .. tostring(o1 and o1.graphics_variation))
			local i1 = inside("w1")
			if o1 and i1 then
				expect(same(o1, i1), "w1: the outside and the inside cable are not one network")
				expect(remote.call(NET, "count", i1, IRON) == 100, "w1: the inside cable does not see the 100 iron plates outside")
				local info = remote.call(FI, "info", o1)
				expect(info and info.linked == true, "w1: info of the outside cable: " .. serpent.line(info))
				--- a linked cable draws an arm to the wall: the outside one east to the building, the inside one west into the wall
				expect(o1.graphics_variation == 11, "w1: the outside cable has no arm to the building: " .. o1.graphics_variation)
				expect(i1.graphics_variation == 9, "w1: the inside cable has no arm into the wall: " .. i1.graphics_variation)
				i1.destroy{ raise_destroy = true }
				expect(of(o1) == nil, "w1: the link stays after the inside cable was removed")
				expect(o1.graphics_variation == 9, "w1: the outside cable keeps its arm without the link: " .. o1.graphics_variation)
				i1 = inside("w1")
				expect(i1 and same(o1, i1), "w1: no link after the inside cable was built again")
				remote.call(NET, "rebuild", true)
				expect(i1 and same(o1, i1), "w1: the link is lost after the graph rebuild")
				local clone = o1.clone{ position = { BX - 20.5, BY - 10.5 } }
				expect(clone and of(clone) == nil, "w1: the clone of the outside cable has a link")
				expect(i1 and of(o1) == i1.unit_number, "w1: the outside cable lost its link to its clone")
			end
			--- w2: the inside cable first
			local i2 = inside("w2")
			local o2 = outside("w2")
			expect(o2 and i2 and same(o2, i2), "w2: no link when the inside cable was built first")
			--- w3: an underground cable is no port cable
			local o3 = outside("w3")
			local i3 = inside("w3", nil, "me-underground-cable")
			expect(o3 and i3 and of(o3) == nil and not same(o3, i3), "w3: an underground cable inside is linked")
			--- w4: another force
			if not game.forces["me-fx"] then game.create_force("me-fx") end
			local o4 = outside("w4")
			local i4 = inside("w4", { force = "me-fx" })
			expect(o4 and i4 and of(o4) == nil and not same(o4, i4), "w4: a cable of another force inside is linked")
			--- one cable on a tile that is a port of two factories (e1 of the first, w1 of the second): linked into both
			local second = storage.factorissimo_scene.second
			local f2 = second and second.valid and remote.call(FAC, "get_factory_by_building", second)
			local x = outside("e1")
			local ia = inside("e1")
			local c2 = f2 and f2.layout.connections.w1
			local ib = c2 and me_place(f2.inside_surface, problems, "second w1 inside", "me-cable", f2.inside_x + c2.inside_x, f2.inside_y + c2.inside_y)
			expect(x and ia and ib and same(x, ia) and same(x, ib), "the cable between two factories is not linked into both")
			expect(x and x.graphics_variation == 11, "the cable between two factories has no arm to each: " .. tostring(x and x.graphics_variation))
			remote.call(FI, "step")
			remote.call(FI, "step")
			expect(x and ia and ib and same(x, ia) and same(x, ib), "the cable between two factories lost a link in the slow step")
			--- from here on no port is looked at in turn: only what the building, the research and the scan queue
			remote.call(FI, "budget", 0)
			--- the building dies: the links go at once
			if o1 and i1 and o2 and i2 and same(o1, i1) and same(o2, i2) then
				building.die()
				expect(not building.valid, "the factory building did not die")
				expect(of(o1) == nil and of(o2) == nil, "the links stay after the factory building died")
				expect(not same(o1, i1), "one network through a factory building that died")
				--- the saved factory at its place again
				local again = out_s.create_entity{ name = "factory-1", position = { BX, BY }, force = "player" }
				script.raise_script_revive{ entity = again, tags = { id = f.id } }
				st.done, st.phase, st.at = false, "placed", game.tick + 70
				st.problems, st.o1, st.i1, st.o2, st.i2, st.again, st.fid = problems, o1, i1, o2, i2, again, f.id
				st.o3, st.x, st.ia, st.ib = o3, x, ia, ib
				return
			end
		end
		me_report("FACTORISSIMO", "ME Cable through a Factorissimo factory port", problems, "stopped at the first part")
	end

	--- the parts that wait for the module's slow step
	function T.later(st)
		if game.tick < st.at then return end
		local problems = st.problems
		local function expect(ok, what) if not ok then problems[#problems + 1] = what end end
		local function same(a, b) return a and b and a.valid and b.valid and remote.call(NET, "same_network", a, b) end
		local function of(x) return remote.call(NET, "flink_of", x) end
		local function finish(note)
			st.done = true
			me_report("FACTORISSIMO", "ME Cable through a Factorissimo factory port", problems, note)
		end
		if st.phase == "placed" then
			local f = st.again and st.again.valid and remote.call(FAC, "get_factory_by_building", st.again)
			if not (f and f.id == st.fid and f.built) then
				expect(false, "the saved factory was not built again: " .. serpent.line(f and { id = f.id, built = f.built }))
				return finish("stopped at the factory built again")
			end
			expect(same(st.o1, st.i1) and same(st.o2, st.i2), "no links 70 ticks after the factory was built again")
			expect(same(st.x, st.ia) and same(st.x, st.ib), "the cable between two factories: no links after one of them was built again")
			expect(remote.call(FI, "info", st.o3) ~= nil, "the port of a cable with no cable inside was forgotten")
			--- a factory in the factory, not run without the recursion research
			local force = game.forces.player
			expect(not force.technologies["factory-recursion-t2"].researched, "the recursion research is done before the test")
			local in_s = f.inside_surface
			local inner = me_place(in_s, problems, "inner factory", "factory-1", f.inside_x, f.inside_y)
			local g = inner and inner.valid and remote.call(FAC, "get_factory_by_building", inner)
			if not (g and g.layout and g.layout.connections and g.layout.connections.n1) then
				expect(false, "no factory in the factory")
				return finish("stopped at the factory in the factory")
			end
			expect(g.inactive == true, "the factory in the factory runs without the recursion research")
			local c = g.layout.connections.n1
			local no = me_place(g.outside_surface, problems, "inner n1 outside", "me-cable", g.outside_x + c.outside_x, g.outside_y + c.outside_y)
			local ni = me_place(g.inside_surface, problems, "inner n1 inside", "me-cable", g.inside_x + c.inside_x, g.inside_y + c.inside_y)
			expect(no and ni and of(no) == nil and not same(no, ni), "a link through a factory that Factorissimo does not run")
			force.technologies["factory-recursion-t1"].researched = true
			force.technologies["factory-recursion-t2"].researched = true
			st.no, st.ni, st.inner = no, ni, inner
			st.phase, st.at = "researched", game.tick + 70
			return
		end
		if st.phase == "researched" then
			local g = st.inner and st.inner.valid and remote.call(FAC, "get_factory_by_building", st.inner)
			expect(g and not g.inactive, "the factory in the factory does not run after the recursion research")
			expect(same(st.no, st.ni), "no link 70 ticks after the factory in the factory began to run")
			--- an old save: nothing known, the scan of on_configuration_changed finds the ports
			remote.call(FI, "forget")
			expect(of(st.o1) == nil and of(st.o2) == nil and of(st.no) == nil, "forget left a link")
			remote.call(FI, "rescan")
			expect(same(st.o1, st.i1) and same(st.o2, st.i2) and same(st.no, st.ni), "the scan of an old save did not link the ports")
			--- Factorissimo taken out of the save
			remote.call(FI, "cleanup_as_if_removed")
			expect(of(st.o1) == nil and of(st.o2) == nil and of(st.no) == nil, "a link is left after Factorissimo was removed")
			expect(remote.call(FI, "info", st.o1) == nil, "a port record is left after Factorissimo was removed")
			expect(not same(st.o1, st.i1), "one network through a factory after Factorissimo was removed")
			--- back for the rest of the run: the links are there over the save and load of the harness (tick 500)
			remote.call(FI, "rescan")
			remote.call(FI, "budget", nil)
			st.phase, st.at = "kept", 720
			return
		end
		if st.phase == "kept" then
			expect(same(st.o1, st.i1) and same(st.x, st.ia) and same(st.x, st.ib) and same(st.no, st.ni), "the links are not there at tick 720")
			return finish("w1 linked, removed, built again, rebuilt, cloned; w2 inside first; w3 underground; w4 another force; "
				.. "the building died and was built again; a factory in a factory before and after the recursion research; "
				.. "the scan of an old save; Factorissimo removed")
		end
	end

	function T.running(check)
		check(storage.factorissimo_test and storage.factorissimo_test.done, "ME Cable through a Factorissimo factory port")
	end
	return T
end
