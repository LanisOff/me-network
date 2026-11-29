--- Runtime test of issue #824: an ME Storage Bus and an ME Import Bus take an item out of a chest from its last slot first,
--- as an inserter does (N.remove_last): the last stack of the item is emptied before the one before it is touched, so a chest
--- has at most one partly used stack of an item and it is the last one.
--- * Storage bus, plain items: four stacks of iron in scattered slots; three takes go out of the last stack only, the fourth
---   empties it and goes on in the one before.
--- * The slot hint: items put into the partly used stack keep it; a new stack behind it is taken first; a hint that passes
---   its check with a stack behind it (made by hand) still ends with everything taken.
--- * A chest filled from the front (six full stacks in the first slots): only the sixth goes down.
--- * Storage bus, whole stacks (transport belts can be damaged, issue #84): the damaged stack in between stays, the stack
---   before it gives once the last one is empty.
--- * Storage bus, a tool with durability (issue #76): a used stack as the last one stays, the whole one before it gives.
--- * Import bus, by count (copper plates) and stack by stack (transport belts, the middle stack damaged: it goes in its
---   turn, a cell keeps a damaged item as one): the last stack first.
--- Loaded by control.lua: require("lastslot")(H) returns { setup, tick, running }.

local NET, IO, SB = "gregtorio-me-network", "gregtorio-me-io", "gregtorio-me-storagebus"
local BX, BY = 600, -600
local START = 150
local SOUTH = { direction = defines.direction.south }
local IRON_SLOTS = { 1, 4, 9, 20 }
local BELT_SLOTS = { 2, 6, 10 }
local COPPER_SLOTS = { 1, 10, 30 }
local WHAT = "buses take from the last slot"

return function(H)
	local me_place, me_report, power = H.me_place, H.me_report, H.power
	local T = {}

	function T.setup(s)
		local fails = {}
		power(s, fails, WHAT, BX, BY)
		local ctrl = me_place(s, fails, WHAT, "me-network-controller", BX + 7, BY)
		local drive = H.me_drive(s, fails, WHAT, BX + 8.5, BY - 0.5, {}, "16k")
		H.cable_row(s, fails, BX + 9, BX + 18, BY - 1)
		for _, x in ipairs({ 10.5, 12.5, 16.5 }) do
			me_place(s, fails, WHAT, "me-storage-bus", BX + x, BY + 0.5, SOUTH)
			me_place(s, fails, WHAT, "steel-chest", BX + x, BY + 1.5)
		end
		me_place(s, fails, WHAT, "me-import-bus", BX + 14.5, BY + 0.5, SOUTH)
		me_place(s, fails, WHAT, "steel-chest", BX + 14.5, BY + 1.5)
		H.me_connect(fails, WHAT, { ctrl, drive })
		return fails
	end

	function T.tick()
		local st = storage.lastslot
		if game.tick < START or (st and (st.done or game.tick < st.next)) then return end
		if not st then
			st = { problems = {}, next = game.tick + 5 }
			storage.lastslot = st
			return
		end
		local problems = st.problems
		local function expect(ok, text) if not ok then problems[#problems + 1] = text end end
		local s = game.surfaces[1]
		local function find(name, x, y) return s.find_entity(name, { BX + x, BY + y }) end
		local ctrl = find("me-network-controller", 7, 0)
		local b1, b2, b3, ib = find("me-storage-bus", 10.5, 0.5), find("me-storage-bus", 12.5, 0.5),
			find("me-storage-bus", 16.5, 0.5), find("me-import-bus", 14.5, 0.5)
		local c1, c2, c3, ci = find("steel-chest", 10.5, 1.5), find("steel-chest", 12.5, 1.5), find("steel-chest", 16.5, 1.5),
			find("steel-chest", 14.5, 1.5)
		if not (ctrl and b1 and b2 and b3 and ib and c1 and c2 and c3 and ci) then
			st.done = true
			return me_report("LASTSLOT", WHAT, { "entities missing" })
		end
		local CHEST = defines.inventory.chest
		local inv1, inv2, inv3, invi = c1.get_inventory(CHEST), c2.get_inventory(CHEST), c3.get_inventory(CHEST), ci.get_inventory(CHEST)
		local function counts(inv, slots)
			local out = {}
			for i, slot in ipairs(slots) do out[i] = inv[slot].valid_for_read and inv[slot].count or 0 end
			return out
		end
		local function line(t) return table.concat(t, "/") end
		local function fill(inv, slots, name, n)
			inv.clear()
			for _, slot in ipairs(slots) do inv[slot].set_stack{ name = name, count = n } end
		end
		local function extract(name, n) return remote.call(NET, "extract", ctrl, name, n) end
		--- the stacks of `slots` after removals from the last slot first: full ones, at most one partly used one, empty ones
		local function last_first(c, full)
			local seen = false                                  -- (a stack below `full` was seen: all after it are empty)
			for _, n in ipairs(c) do
				if seen and n ~= 0 then return false end
				if n ~= full then seen = true end
			end
			return true
		end

		--- storage bus, plain items (full stacks: the game's insertion fills the first stack with room). F: a full stack (100
		--- in the base game, 64 with Gregtorio)
		local F = prototypes.item["iron-plate"].stack_size
		local function want(c, ...)
			local w = { ... }
			for i, n in ipairs(w) do if c[i] ~= n then return false, line(w) end end
			return true, line(w)
		end
		local function check(c, text, ...)
			local ok, w = want(c, ...)
			expect(ok, text .. ": the stacks are " .. line(c) .. ", not " .. w)
		end
		remote.call(SB, "set_settings", b1, { filters = { "iron-plate" }, priority = 10 })
		fill(inv1, IRON_SLOTS, "iron-plate", F)
		remote.call(SB, "visit", b1)
		local got = extract("iron-plate", 20)
		expect(got == 20, "storage bus: took " .. got .. " of 20")
		check(counts(inv1, IRON_SLOTS), "storage bus, a take of 20", F, F, F, F - 20)
		extract("iron-plate", 10)
		extract("iron-plate", 10)
		check(counts(inv1, IRON_SLOTS), "two more takes of 10", F, F, F, F - 40)
		got = extract("iron-plate", F - 30)
		expect(got == F - 30, "over the end of the last stack: took " .. got .. " of " .. (F - 30))
		check(counts(inv1, IRON_SLOTS), "a take over the end of the last stack", F, F, F - 10, 0)

		--- the slot hint: what the game inserts goes into the partly used stack, and the next take is from it again
		inv1.insert{ name = "iron-plate", count = 5 }
		check(counts(inv1, IRON_SLOTS), "inserted 5 (the game's insertion changed?)", F, F, F - 5, 0)
		extract("iron-plate", 15)
		check(counts(inv1, IRON_SLOTS), "after an insertion", F, F, F - 20, 0)
		--- a new stack behind the hint is the last one now
		inv1[30].set_stack{ name = "iron-plate", count = 5 }
		extract("iron-plate", 3)
		check(counts(inv1, { 1, 4, 9, 30 }), "a new stack behind", F, F, F - 20, 2)
		extract("iron-plate", 10)
		check(counts(inv1, { 1, 4, 9, 30 }), "over the end of the new stack", F, F, F - 28, 0)
		--- a hint that passes its check with a stack behind it (5 moved by hand from slot 1 to slot 40: the count outside the
		--- hint's stack is the same): a take of all but 2 still gets everything, the slots behind the hint included
		inv1[1].count = F - 5
		inv1[40].set_stack{ name = "iron-plate", count = 5 }
		local total = 3 * F - 28
		got = extract("iron-plate", total - 2)
		local rest = inv1[40].valid_for_read and inv1[40].count or 0
		expect(got == total - 2 and inv1.get_item_count("iron-plate") == 2 and rest == 2, "a stack behind a hint that held: took " .. got
			.. " of " .. total .. ", " .. inv1.get_item_count("iron-plate") .. " left, " .. rest .. " of them in slot 40 (want all but 2, in slot 40)")

		--- a chest filled from the front: only the last of the six stacks goes down
		local SIX = { 1, 2, 3, 4, 5, 6 }
		fill(inv1, SIX, "iron-plate", F)
		remote.call(SB, "visit", b1)
		for _ = 1, 3 do extract("iron-plate", 10) end
		check(counts(inv1, SIX), "six stacks from the front, three takes of 10", F, F, F, F, F, F - 30)
		got = extract("iron-plate", 6 * F - 30)                -- (all of it: one removal by count)
		expect(got == 6 * F - 30 and inv1.is_empty(), "taking all: got " .. got .. " of " .. (6 * F - 30))

		--- storage bus, whole stacks: the damaged stack in between stays
		remote.call(SB, "set_settings", b2, { filters = { "transport-belt" }, priority = 10 })
		fill(inv2, BELT_SLOTS, "transport-belt", 50)
		inv2[BELT_SLOTS[2]].health = 0.5
		remote.call(SB, "visit", b2)
		local gb = extract("transport-belt", 20)
		local cb = counts(inv2, BELT_SLOTS)
		expect(gb == 20 and line(cb) == "50/50/30", "whole stacks: took " .. gb .. ", the stacks are " .. line(cb) .. ", not 50/50/30")
		gb = extract("transport-belt", 40)
		cb = counts(inv2, BELT_SLOTS)
		expect(gb == 40 and line(cb) == "40/50/0" and inv2[BELT_SLOTS[2]].health < 1,
			"whole stacks, over the damaged one: took " .. gb .. ", the stacks are " .. line(cb) .. ", not 40/50/0")
		gb = extract("transport-belt", 100)
		cb = counts(inv2, BELT_SLOTS)
		expect(gb == 40 and line(cb) == "0/50/0", "whole stacks, the rest: took " .. gb .. ", the stacks are " .. line(cb) .. ", not 0/50/0")

		--- storage bus, a tool: the used stack (the last one) stays, the whole one before it gives
		local PACK = "zz-devcheck-tool-1"                      -- (a tool with durability, data.lua; issue #487)
		remote.call(SB, "set_settings", b3, { filters = { PACK }, priority = 10 })
		inv3.clear()
		inv3[3].set_stack{ name = PACK, count = 50 }
		inv3[7].set_stack{ name = PACK, count = 50, durability = 0.5 }
		remote.call(SB, "visit", b3)
		local gp = extract(PACK, 20)
		local cp = counts(inv3, { 3, 7 })
		expect(gp == 20 and line(cp) == "30/50", "tools: took " .. gp .. ", the stacks are " .. line(cp) .. ", not 30/50 (the used stack stays)")

		--- import bus, by count: one visit
		remote.call(IO, "set_bus_filters", ib, { "copper-plate" })
		fill(invi, COPPER_SLOTS, "copper-plate", 50)
		local m = remote.call(IO, "step", ib)
		local ccu = counts(invi, COPPER_SLOTS)
		expect(m > 0 and m < 150 and ccu[1] + ccu[2] + ccu[3] == 150 - m and last_first(ccu, 50),
			"import bus: moved " .. tostring(m) .. ", the stacks are " .. line(ccu) .. " (want the last one to go down first)")

		--- import bus, stack by stack: transport belts, the middle stack damaged. It goes in its turn (a cell keeps a damaged
		--- item as one, issue #102), after the last stack and before the first
		remote.call(IO, "set_bus_filters", ib, { "transport-belt" })
		fill(invi, BELT_SLOTS, "transport-belt", 50)
		invi[BELT_SLOTS[2]].health = 0.5
		local mb = remote.call(IO, "step", ib)
		cb = counts(invi, BELT_SLOTS)
		expect(mb > 0 and mb < 150 and cb[1] + cb[2] + cb[3] == 150 - mb and last_first(cb, 50),
			"import bus, belts: moved " .. tostring(mb) .. ", the stacks are " .. line(cb) .. " (want the last one to go down first)")
		invi.clear()

		st.done = true
		return me_report("LASTSLOT", WHAT, problems,
			"storage bus (plain items, whole stacks, tools) and import bus (by count, stack by stack) empty the last stack first; the storage bus leaves damaged and used stacks; the slot hint is checked")
	end

	function T.running(check) check(storage.lastslot and storage.lastslot.done, WHAT) end

	return T
end
