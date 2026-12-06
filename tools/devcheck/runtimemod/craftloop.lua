--- Runtime test of me-network issue #839: the crafting tab's loop hint. A network with a terminal, a CPU and a pattern
--- provider whose two processing patterns make a cycle (A from B, B from A), neither A nor B in storage. A stand-in player
--- opens the terminal, selects the Crafting tab, picks A and chooses a CPU in the drop-down:
---   * no step raises an error (the hint handed the plan's set of loop keys to item_list, which concatenated `true`);
---   * the plan line says something is missing and names the loop: the names of the plan's loop keys, without amounts, one
---     nested string per entry.
--- Loaded by control.lua: require("craftloop")(H) returns { setup, tick, running }.

local AC, TERM, GUI = "gregtorio-me-autocraft", "gregtorio-me-terminal", "gregtorio-me-gui"
local BX, BY = 250, 330               -- (inside the cleared test area, TEST_RADIUS of control.lua; clear of the other tests)
local START = 150
local A, B = "pipe", "iron-chest"     -- (the cycle: A from B, B from A; vanilla items, in Gregtorio too)

return function(H)
	local me_place, me_report, power = H.me_place, H.me_report, H.power
	local T = {}
	local function line(t) return serpent.line(t, { comment = false }) end

	function T.setup(s)
		local fails = {}
		local what = "crafting tab loop hint"
		power(s, fails, what, BX, BY)
		local ctrl = me_place(s, fails, what, "me-network-controller", BX + 7, BY)
		local drive = H.me_drive(s, fails, what, BX + 8.5, BY - 0.5, { stone = 10 })
		local term = me_place(s, fails, what, "me-terminal", BX + 10.5, BY - 0.5)
		H.cable_row(s, fails, BX + 11, BX + 15, BY - 1)
		me_place(s, fails, what, "me-256k-crafting-storage", BX + 12.5, BY - 1.5)
		local p = me_place(s, fails, what, "me-pattern-provider", BX + 13.5, BY + 0.5)
		me_place(s, fails, what, "iron-chest", BX + 13.5, BY + 1.5)
		H.me_connect(fails, what, { ctrl, drive, term })
		if p then
			give_patterns(p, {
				{ kind = "processing", inputs = { { key = B, amount = 1 } }, outputs = { { key = A, amount = 1 } } },
				{ kind = "processing", inputs = { { key = A, amount = 1 } }, outputs = { { key = B, amount = 1 } } },
			}, fails)
		end
		return fails
	end

	function T.tick()
		if game.tick < START or (storage.craftloop839 and storage.craftloop839.done) then return end
		local st = { problems = {}, done = true }
		storage.craftloop839 = st
		local problems = st.problems
		local function expect(ok, msg) if not ok then problems[#problems + 1] = msg end end
		local s = game.surfaces[1]
		local term = s.find_entity("me-terminal", { BX + 10.5, BY - 0.5 })
		if not term then
			expect(false, "entities missing")
		else
			local preview = remote.call(TERM, "craft_preview", term, A, 1)
			expect(preview.reason == "missing" and preview.loops and next(preview.loops) ~= nil,
				"the plan of " .. A .. " is missing with a loop: " .. line({ reason = preview.reason, loops = preview.loops,
				missing = preview.missing }))
			local inv = game.create_inventory(10)
			remote.call(GUI, "stand_in", "craftloop839", { main = inv, index = 9839, gui = true })
			local function step(what, ...)
				local ok, res = pcall(remote.call, GUI, ...)
				expect(ok, what .. ": " .. tostring(res))
				return ok and res
			end
			local opened = step("the terminal's window", "stand_in_open_entity", "craftloop839", term)
			expect(opened, "the terminal's window opens")
			expect(step("the Crafting tab", "stand_in_select_tab", "craftloop839", "fork_me_tabs", 2), "the Crafting tab is selected")
			local keys = {}
			local picked = false
			for _, key in ipairs({ A, A .. "/normal" }) do
				if not picked then picked = step("the pick of " .. A, "stand_in_slot_click", "craftloop839", "term_pick", "key", key) end
			end
			if not picked then
				for _, b in ipairs(step("the crafting grid", "stand_in_numbers", "craftloop839", "fork_me_craft_grid") or {}) do
					keys[#keys + 1] = b.sprite
				end
			end
			expect(picked, A .. " is in the crafting grid: " .. line(keys))
			expect(step("the CPU choice", "stand_in_choose", "craftloop839", "term_cpu", 1), "the CPU drop-down is there")
			local caption = step("the plan line", "stand_in_caption", "craftloop839", "fork_me_plan")
			local loop = type(caption) == "table" and caption[3]
			expect(type(caption) == "table" and caption[1] == "" and type(caption[2]) == "table"
				and caption[2][1] == "fork-me-gui.plan-missing" and type(loop) == "table" and loop[1] == "fork-me-craft.plan-loop",
				"the plan line says what is missing and names the loop: " .. line(caption))
			--- the loop hint's list: one entry per loop key, its name only ("", separator, localised name), no amount
			local list = type(loop) == "table" and loop[2]
			local n = preview.loops and table_size(preview.loops) or 0
			expect(type(list) == "table" and list[1] == "" and #list == n + 1, "one entry per loop key (" .. n .. "): " .. line(list))
			for i = 2, type(list) == "table" and #list or 1 do
				local e = list[i]
				expect(type(e) == "table" and e[1] == "" and e[2] == (i > 2 and ", " or "") and type(e[3]) == "table" and e[4] == nil,
					"entry " .. (i - 1) .. " is a name without an amount: " .. line(e))
			end
			if opened then step("closing the window", "stand_in_close_window", "craftloop839", false) end
			remote.call(GUI, "stand_in_forget", "craftloop839")
			inv.destroy()
		end
		me_report("CRAFTLOOP", "Crafting tab: the loop hint of a plan", problems,
			"two patterns in a cycle, nothing in storage: the Crafting tab, the pick and the CPU choice without an error, the plan "
			.. "line names the loop by name")
	end

	function T.running(check) check(storage.craftloop839 and storage.craftloop839.done, "Crafting tab: the loop hint of a plan") end

	return T
end
