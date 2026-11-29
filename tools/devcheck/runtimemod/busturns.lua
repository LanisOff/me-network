--- Runtime test of issue #823: ME Storage Buses that are alike for a key (the same priority, all with a filter for it or
--- all without) take turns when the network takes the key out, so their chests go down together instead of one after
--- the other (extract_key's run of external cells, net.xturn[key]). Priorities and the rest of the order stay.
--- * Four buses without a filter at priority 0 on chests of 400 iron plates each (A), one with a filter at priority 0
---   (P, partitioned: after the others), one at priority -5 with 100 (L: lower priority first), a drive cell with 50
---   (cells after the buses of their priority).
--- * 30 and 70: all from L, the others untouched.
--- * Eight times 10: every A chest gave 20. Three more: the chests stay within one extraction of each other.
--- * 25 from a bus whose chest holds less than asked for goes on to the next one (the rest of the walk).
--- * The rest of the A chests in one go: P and the cell untouched; then P in turns with nobody, then the cell.
--- * The turn is dropped when the key leaves the network (net.xturn).
--- * Fluids: two buses on a tank of 10 000 water each, four times 1000: both tanks at 8000.
--- Loaded by control.lua: require("busturns")(H) returns { setup, tick, running }.

local NET, SB, FSB = "gregtorio-me-network", "gregtorio-me-storagebus", "gregtorio-me-fluid-storagebus"
local BX, BY = 600, -560
local START = 150
local SOUTH = { direction = defines.direction.south }
local A_X = { 10.5, 12.5, 14.5, 16.5 }
local P_X, L_X = 18.5, 20.5
local TANK_X = { 24.5, 29.5 }

return function(H)
	local me_place, me_report, power = H.me_place, H.me_report, H.power
	local T = {}

	function T.setup(s)
		local fails = {}
		local what = "storage buses take turns"
		power(s, fails, what, BX, BY)
		local ctrl = me_place(s, fails, what, "me-network-controller", BX + 7, BY)
		local drive = H.me_drive(s, fails, what, BX + 8.5, BY - 0.5, { ["iron-plate"] = 50 }, "16k")
		H.cable_row(s, fails, BX + 9, BX + 30, BY - 1)
		for _, x in ipairs{ A_X[1], A_X[2], A_X[3], A_X[4], P_X, L_X } do
			me_place(s, fails, what, "me-storage-bus", BX + x, BY + 0.5, SOUTH)
			me_place(s, fails, what, "steel-chest", BX + x, BY + 1.5)
		end
		for _, x in ipairs(TANK_X) do
			me_place(s, fails, what, "me-storage-bus", BX + x, BY + 0.5, SOUTH)
			me_place(s, fails, what, "storage-tank", BX + x, BY + 2.5)
		end
		H.me_connect(fails, what, { ctrl, drive })
		return fails
	end

	function T.tick()
		local st = storage.busturns
		if game.tick < START or (st and st.done) then return end
		st = { done = true }
		storage.busturns = st
		local problems = {}
		local function expect(ok, text) if not ok then problems[#problems + 1] = text end end
		local s = game.surfaces[1]
		local function find(name, x, y) return s.find_entity(name, { BX + x, BY + y }) end
		local ctrl = find("me-network-controller", 7, 0)
		local buses, chests, ok = {}, {}, ctrl ~= nil
		for i, x in ipairs{ A_X[1], A_X[2], A_X[3], A_X[4], P_X, L_X } do
			buses[i], chests[i] = find("me-storage-bus", x, 0.5), find("steel-chest", x, 1.5)
			ok = ok and buses[i] and chests[i] and true
		end
		local fbuses, tanks = {}, {}
		for i, x in ipairs(TANK_X) do
			fbuses[i], tanks[i] = find("me-storage-bus", x, 0.5), find("storage-tank", x, 2.5)
			ok = ok and fbuses[i] and tanks[i] and true
		end
		if not ok then return me_report("BUSTURNS", "storage buses take turns", { "entities missing" }) end

		local P, L = 5, 6
		local function have(i) return chests[i].get_item_count("iron-plate") end
		local function line()
			local t = {}
			for i = 1, 6 do t[i] = have(i) end
			return table.concat(t, "/")
		end
		local function extract(n) return remote.call(NET, "extract", ctrl, "iron-plate", n) end
		local function total() return remote.call(NET, "count", ctrl, "iron-plate") end

		remote.call(SB, "set_settings", buses[P], { filters = { "iron-plate" } })
		remote.call(SB, "set_settings", buses[L], { priority = -5 })
		for i = 1, 6 do
			chests[i].get_inventory(defines.inventory.chest).insert{ name = "iron-plate", count = i == L and 100 or 400 }
			remote.call(SB, "visit", buses[i])
		end
		expect(total() == 2150, "the network counts " .. tostring(total()) .. " iron plates, not 2150")

		--- the lower priority first
		local got = extract(30) + extract(70)
		expect(got == 100 and line() == "400/400/400/400/400/0", "lower priority first: took " .. got .. ", the chests are " .. line()
			.. ", not 400/400/400/400/400/0")

		--- the four alike buses take turns
		for _ = 1, 8 do extract(10) end
		expect(line() == "380/380/380/380/400/0", "eight times 10: the chests are " .. line() .. ", not 380/380/380/380/400/0")
		for _ = 1, 3 do extract(10) end
		local lo, hi, sum = math.huge, 0, 0
		for i = 1, 4 do
			local n = have(i)
			lo, hi, sum = math.min(lo, n), math.max(hi, n), sum + n
		end
		expect(hi - lo <= 10 and sum == 1490 and have(P) == 400, "three more: the chests are " .. line()
			.. " (want the first four within 10 of each other, 1490 together)")

		--- a chest with less than asked for: the next bus gives the rest
		local low
		for i = 1, 4 do if have(i) == lo then low = i break end end
		chests[low].get_inventory(defines.inventory.chest).remove{ name = "iron-plate", count = lo - 5 }
		local before = sum - (lo - 5)
		got = 0
		for _ = 1, 4 do got = got + extract(25) end          -- (every bus has its turn once: the short one among them)
		local after = 0
		for i = 1, 4 do after = after + have(i) end
		expect(got == 100 and before - after == 100 and have(low) == 0 and have(P) == 400,
			"a short chest: took " .. got .. ", the chests are " .. line() .. " (want 100 taken, the short one empty, the fifth untouched)")

		--- the rest of the alike buses; the partitioned one and the cell come after them
		got = extract(after)
		expect(got == after and line() == "0/0/0/0/400/0" and total() == 450,
			"the rest: took " .. got .. " of " .. after .. ", the chests are " .. line() .. ", the network counts " .. tostring(total())
			.. " (want the fifth chest and the cell untouched: 450)")
		got = extract(20) + extract(20)
		expect(got == 40 and have(P) == 360 and total() == 410, "the bus with a filter before the cell: took " .. got
			.. ", its chest holds " .. have(P) .. ", the network counts " .. tostring(total()) .. " (want 360 and 410)")
		got = extract(370)
		expect(got == 370 and have(P) == 0 and total() == 40, "the cell last: took " .. got .. ", the network counts "
			.. tostring(total()) .. " (want 40 left, in the cell)")

		--- the turn goes with the key
		local turns = remote.call(NET, "extract_turn", ctrl, "iron-plate")
		expect(turns ~= nil, "no turn kept for iron plates after the turns")
		extract(40)
		expect(total() == 0 and remote.call(NET, "extract_turn", ctrl, "iron-plate") == nil,
			"the key left the network: the network counts " .. tostring(total()) .. ", its turn is "
			.. tostring(remote.call(NET, "extract_turn", ctrl, "iron-plate")))

		--- fluids: the same walk
		for i = 1, 2 do
			tanks[i].insert_fluid{ name = "water", amount = 10000 }
			remote.call(FSB, "visit", fbuses[i])
		end
		local fgot = 0
		for _ = 1, 4 do fgot = fgot + remote.call(NET, "extract_fluid", ctrl, "water", 1000) end
		local f1, f2 = tanks[1].get_fluid_count("water"), tanks[2].get_fluid_count("water")
		expect(math.abs(fgot - 4000) < 1 and math.abs(f1 - 8000) < 1 and math.abs(f2 - 8000) < 1,
			"fluids: took " .. fgot .. ", the tanks hold " .. f1 .. " and " .. f2 .. ", not 8000 each")

		return me_report("BUSTURNS", "storage buses take turns", problems,
			"alike storage buses give in turns (items and fluids), lower priority first, a bus with a filter and the cells after them, the turn leaves with the key")
	end

	function T.running(check) check(storage.busturns and storage.busturns.done, "storage buses take turns") end

	return T
end
