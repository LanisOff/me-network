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
		power(s, fails, "factorissimo", BX - 13, BY + 2)
		me_place(s, fails, "factorissimo", "me-network-controller", BX - 7, BY - 2)      -- tiles BX-8..BX-7, BY-3..BY-2
		me_drive(s, fails, "factorissimo", BX - 5.5, BY - 3.5, { [IRON] = 100 }, "1k")
		for dy = -2.5, 2.5 do me_place(s, fails, "factorissimo", "me-cable", BX - 5.5, BY + dy) end
		storage.factorissimo_scene = { building = building }
		return fails
	end

	function T.tick()
		local st = storage.factorissimo_test
		if st and st.done then return end
		if game.tick < CHECK then return end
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
			--- w1
			local o1 = outside("w1")
			expect(o1 and of(o1) == nil, "w1: a link with no cable inside")
			local i1 = inside("w1")
			if o1 and i1 then
				expect(same(o1, i1), "w1: the outside and the inside cable are not one network")
				expect(remote.call(NET, "count", i1, IRON) == 100, "w1: the inside cable does not see the 100 iron plates outside")
				local info = remote.call(FI, "info", o1)
				expect(info and info.linked == true, "w1: info of the outside cable: " .. serpent.line(info))
				i1.destroy{ raise_destroy = true }
				expect(of(o1) == nil, "w1: the link stays after the inside cable was removed")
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
		end
		me_report("FACTORISSIMO", "ME Cable through a Factorissimo factory port", problems,
			"w1 linked, removed, built again, rebuilt, cloned; w2 inside first; w3 underground; w4 another force")
	end

	function T.running(check)
		check(storage.factorissimo_test and storage.factorissimo_test.done, "ME Cable through a Factorissimo factory port")
	end
	return T
end
