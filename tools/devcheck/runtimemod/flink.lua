--- Runtime test of the factory port link of the cable graph (scripts/fork-me-network.lua, M.set_flink): a graph edge between
--- two members that are no neighbours by place, as scripts/fork-me-factorissimo.lua sets it between the ME Cables on the two
--- sides of a Factorissimo factory's port. Without Factorissimo: a controller, a drive with 100 iron plates and the cable A,
--- and the lone cable B 38 tiles away. Linked they are one network (B counts the plates); the link survives the graph
--- rebuild; a link end marked for deconstruction is out and back when the mark goes; unlinked they are two networks; a
--- removed end takes the link with it and leaves the other end's network working.
--- Loaded by control.lua: require("flink")(H) returns { setup, tick, running }.

local NET = "gregtorio-me-network"
local FX, FY = 600, 300
local CHECK = 300
local IRON = "iron-plate"

return function(H)
	local me_place, me_report, power, me_drive = H.me_place, H.me_report, H.power, H.me_drive
	local T = {}

	function T.setup(s)
		local fails = {}
		power(s, fails, "flink", FX, FY + 4)
		me_place(s, fails, "flink", "me-network-controller", FX + 1, FY)           -- tiles FX..FX+1, FY-1..FY
		local a = me_place(s, fails, "flink", "me-cable", FX + 2.5, FY - 0.5)
		me_drive(s, fails, "flink", FX + 3.5, FY - 0.5, { [IRON] = 100 }, "1k")
		local b = me_place(s, fails, "flink", "me-cable", FX + 40.5, FY - 0.5)
		local c = me_place(s, fails, "flink", "me-cable", FX + 60.5, FY - 0.5)
		storage.flink_scene = { a = a, b = b, c = c }
		return fails
	end

	function T.tick()
		local st = storage.flink_test
		if st and st.done then return end
		if game.tick < CHECK then return end
		st = { done = true }
		storage.flink_test = st
		local problems = {}
		local function expect(ok, what) if not ok then problems[#problems + 1] = what end end
		local sc = storage.flink_scene
		local a, b = sc and sc.a, sc and sc.b
		if not (a and a.valid and b and b.valid) then
			expect(false, "the scene was not built")
		else
			local function same() return remote.call(NET, "same_network", a, b) end
			local function link(x, y) return remote.call(NET, "set_flink", x, y) end
			local function of(x) return remote.call(NET, "flink_of", x) end
			local na = remote.call(NET, "network", a)
			expect(na and na.ok, "the network of A does not work: " .. serpent.line(na))
			expect(not same(), "A and B are one network before the link")
			expect(link(a, b) == true, "set_flink(A, B) did not change the graph")
			expect(same(), "A and B are not one network after the link")
			expect(of(a) == b.unit_number and of(b) == a.unit_number, "flink_of does not name the partner")
			expect(remote.call(NET, "count", b, IRON) == 100, "B does not see the 100 iron plates of A's drive")
			expect(link(a, b) == false, "set_flink of the same pair changed the graph again")
			remote.call(NET, "rebuild", true)
			expect(same(), "the link is lost after the graph rebuild")
			a.order_deconstruction(a.force)
			expect(not same(), "a link end marked for deconstruction still carries the network")
			a.cancel_deconstruction(a.force)
			expect(same(), "the link is not back when the mark of its end goes")
			expect(link(a, nil) == true, "set_flink(A, nil) did not change the graph")
			expect(not same(), "A and B are one network after the link went")
			expect(of(a) == nil and of(b) == nil, "flink_of names a partner after the link went")
			--- the side the wall is on: B draws an arm north (the cable picture is 1 + N + 2E + 4S + 8W)
			expect(b.graphics_variation == 1, "B's picture without a link: " .. b.graphics_variation)
			remote.call(NET, "set_flink", a, b, nil, 1)
			expect(same(), "A and B are not one network after the second link")
			expect(b.graphics_variation == 2, "B draws no arm to the side of its link: " .. b.graphics_variation)
			--- a member may have several links (a tile that is a port of two factories): A with B and with C
			local c = sc.c
			expect(c and c.valid and link(a, c) == true, "set_flink(A, C) did not change the graph")
			expect(same() and remote.call(NET, "same_network", a, c), "A is not in one network with both B and C")
			expect(remote.call(NET, "count", c, IRON) == 100, "C does not see the 100 iron plates of A's drive")
			expect(remote.call(NET, "unset_flink", a, c) == true, "unset_flink(A, C) did not change the graph")
			expect(same() and not remote.call(NET, "same_network", a, c), "unlinking C took B's link or left C's")
			b.destroy{ raise_destroy = true }
			expect(of(a) == nil, "the link of a removed end stays with the other end")
			na = remote.call(NET, "network", a)
			expect(na and na.ok, "the network of A does not work after B was removed: " .. serpent.line(na))
		end
		me_report("FLINK", "ME factory port link", problems, "linked, rebuilt, marked and unmarked, unlinked, an end removed")
	end

	function T.running(check) check(storage.flink_test and storage.flink_test.done, "ME factory port link") end
	return T
end
