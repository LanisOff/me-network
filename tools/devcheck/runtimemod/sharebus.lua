--- Runtime test of me-network issue #836 (docs/AE2.md "ME Import Bus / ME Export Bus"): export buses share a scarce item,
--- and a stack size mod does not let one machine take thousands (data.lua: zz-devcheck-share-part stacks to 5000, the
--- recipe zz-devcheck-share uses one per half a second in a machine of speed 0.75, 1.5 a second).
--- * Four machines with the recipe, one ME Export Bus each with the part as its filter. The network starts empty, and from
---   START on two parts come in every 30 ticks (4 a second, the four machines use 6): every machine gets parts and crafts
---   while the part is scarce, not only the bus built first.
--- * At FLOOD 600 parts come in at once: every machine is topped up to its level (what the recipe uses in 30 seconds at the
---   machine's speed: 45), never to a stack (5000), and none holds more than its level during the whole test.
--- * Nothing is lost or made: the network, the inputs and the crafts (finished and running) add up to what came in.
--- Loaded by control.lua: require("sharebus")(H) returns { setup, tick, running } like bulkexport.lua.

local NET, IO = "gregtorio-me-network", "gregtorio-me-io"
local BX, BY = -360, 20                 -- (inside the cleared test area, TEST_RADIUS of control.lua; clear of the other tests)
local START, FLOOD, CHECK = 100, 1000, 1400
local PART, RECIPE, MACHINE = "zz-devcheck-share-part", "zz-devcheck-share", "zz-devcheck-share-machine"
local TRICKLE, EVERY, BURST = 2, 30, 600
local LEVEL = 45                        -- (1 part per craft * 0.75 speed * 30 s / 0.5 s: the export bus's BUFFER_SECONDS)
local MIN_CRAFTS = 4                    -- (each machine while the part trickles in: 60 parts over 15 s, about 15 crafts each)

return function(H)
	local me_place, me_report, power = H.me_place, H.me_report, H.power
	local T = {}
	local SOUTH = { direction = defines.direction.south }
	local function mx(i) return BX + 12.5 + 4 * (i - 1) end

	function T.setup(s)
		local fails = {}
		local what = "shared export"
		power(s, fails, what, BX, BY)
		local ctrl = me_place(s, fails, what, "me-network-controller", BX + 7, BY)
		local drive = H.me_drive(s, fails, what, BX + 8.5, BY - 0.5, {})
		local members = { ctrl, drive }
		for i = 1, 4 do
			local m = me_place(s, fails, what, MACHINE, mx(i), BY + 4.5)
			if m then m.set_recipe(RECIPE) end
			members[#members + 1] = me_place(s, fails, what, "me-export-bus", mx(i), BY + 2.5, SOUTH)
		end
		H.me_connect(fails, what, members)
		return fails
	end

	function T.tick()
		local tick = game.tick
		local st = storage.share836
		if not st then
			if tick < START then return end
			local s = game.surfaces[1]
			st = { problems = {}, done = false, inserted = 0, machines = {}, buses = {}, max = {}, max2 = {}, crafts = {},
				ctrl = s.find_entity("me-network-controller", { BX + 7, BY }) }
			for i = 1, 4 do
				st.machines[i] = s.find_entity(MACHINE, { mx(i), BY + 4.5 })
				st.buses[i] = s.find_entity("me-export-bus", { mx(i), BY + 2.5 })
				st.max[i], st.max2[i] = 0, 0
			end
			storage.share836 = st
			for _, bus in pairs(st.buses) do
				if bus and bus.valid then remote.call(IO, "set_bus_filters", bus, { PART }) end
			end
		end
		if st.done then return end
		local problems = st.problems
		local function expect(ok, what) if not ok then problems[#problems + 1] = what end end
		local ok = st.ctrl and st.ctrl.valid
		for i = 1, 4 do ok = ok and st.machines[i] and st.machines[i].valid and st.buses[i] and st.buses[i].valid end
		if not ok then
			st.done = true
			problems[#problems + 1] = "the test network was not built"
			return me_report("SHARE", "ME Export Buses sharing a scarce item", problems, "no network")
		end
		local function held(m) return m.get_inventory(defines.inventory.crafter_input).get_item_count(PART) end
		local function crafts(m) return m.products_finished + (m.is_crafting() and 1 or 0) end
		if tick < FLOOD and tick % EVERY == 0 then
			st.inserted = st.inserted + remote.call(NET, "insert", st.ctrl, PART, TRICKLE)
		elseif tick == FLOOD then
			for i = 1, 4 do st.crafts[i] = st.machines[i].products_finished end
			st.inserted = st.inserted + remote.call(NET, "insert", st.ctrl, PART, BURST)
		end
		for i = 1, 4 do
			local h = held(st.machines[i])
			if h > st.max[i] then st.max[i] = h end
			if tick > FLOOD and h > st.max2[i] then st.max2[i] = h end
		end
		if tick < CHECK then return end
		st.done = true
		local total = remote.call(NET, "count", st.ctrl, PART)
		local notes = {}
		for i = 1, 4 do
			local m = st.machines[i]
			expect(st.crafts[i] and st.crafts[i] >= MIN_CRAFTS, "machine " .. i .. " crafted " .. tostring(st.crafts[i])
				.. " while the part trickled in, fewer than " .. MIN_CRAFTS .. " (the buses do not share it)")
			expect(st.max[i] <= LEVEL, "machine " .. i .. " held up to " .. st.max[i] .. " parts, more than its level (" .. LEVEL .. ")")
			expect(st.max2[i] >= LEVEL - 2, "machine " .. i .. " held at most " .. st.max2[i] .. " parts after the flood, not its level ("
				.. LEVEL .. ")")
			total = total + held(m) + crafts(m)
			notes[#notes + 1] = tostring(st.crafts[i]) .. "/" .. st.max[i]
		end
		expect(total == st.inserted, "parts: the network, the inputs and the crafts add up to " .. total .. ", not the " .. st.inserted
			.. " that came in")
		me_report("SHARE", "ME Export Buses sharing a scarce item", problems, "crafts while scarce / most held per machine: "
			.. table.concat(notes, ", ") .. " (level " .. LEVEL .. ", stack " .. prototypes.item[PART].stack_size .. ")")
	end

	function T.running(check) check(storage.share836 and storage.share836.done, "ME Export Buses sharing a scarce item") end
	return T
end
