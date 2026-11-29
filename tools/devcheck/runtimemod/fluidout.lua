--- Runtime test of me-network issue #827: a crafting job whose machine fills its fluid output. A recipe shaped like
--- sulfuric acid (100 water and an iron plate into 50 crude oil, runtimemod's data-final-fixes, a quarter of a second) as
--- a crafting pattern at a chemical plant with three productivity modules 3; the network has water in a fluid drive, iron
--- plates and one Crafting CPU. The plant's output box holds four crafts' products (200), and that is what the hand-overs
--- plan with; the bonus products of the productivity come on top, so near the end of the job the plant stands at a full
--- output with a craft it cannot finish while every run has been handed out. Nothing collected its output then and the
--- job waited forever; a machine at a full output is now emptied at the job's next step (M.unblock).
--- Checked: the plant stood at a full output at least once (else the test shows nothing), the job ends, the water and the
--- plates used are exact, the oil is the runs' and the bonus (a multiple of 50 above RUNS x 50), nothing is left in the
--- plant.
--- Without the recipe (another mod took the vanilla machine, module, items, fluids or category): nothing to check.
--- Loaded by control.lua: require("fluidout")(H) returns { setup, tick, running }.

local NET, AC = "gregtorio-me-network", "gregtorio-me-autocraft"
local BX, BY = 960, -140
local START, TIMEOUT = 150, 1100
local RECIPE, PLANT, MODULE = "zz-devcheck-827-acid", "chemical-plant", "productivity-module-3"
local RUNS, OUT, WATER_PER = 20, 50, 100
local WATER = RUNS * WATER_PER + 500

return function(H)
	local me_place, me_report, power = H.me_place, H.me_report, H.power
	local T = {}

	local function usable() return prototypes.recipe[RECIPE] and prototypes.entity[PLANT] and prototypes.item[MODULE] and true end

	function T.setup(s)
		local fails = {}
		local what = "fluidout"
		if not usable() then return fails end
		local tiles = {}
		for x = BX - 4, BX + 20 do
			for y = BY - 8, BY + 12 do tiles[#tiles + 1] = { name = "grass-1", position = { x, y } } end
		end
		s.set_tiles(tiles)
		power(s, fails, what, BX, BY)
		me_place(s, fails, what, "substation", BX + 10, BY + 9)
		local ctrl = me_place(s, fails, what, "me-network-controller", BX + 7, BY)
		local drive = me_drive(s, fails, what, BX + 8.5, BY - 0.5, { ["iron-plate"] = RUNS })
		local tank = me_drive(s, fails, what, BX + 8.5, BY + 3.5, {}, "64k", true)
		if tank then
			local got = remote.call(NET, "store_fluid_in_drive", tank, "water", WATER)
			if got ~= WATER then fails[#fails + 1] = what .. ": only " .. tostring(got) .. " water went into the drive" end
		end
		local cpu = place_cpu(s, fails, what, BX + 11, BY)
		local p = me_place(s, fails, what, "me-pattern-provider", BX + 14.5, BY + 5.5)
		local m = me_place(s, fails, what, PLANT, BX + 14.5, BY + 7.5)
		if m then
			m.force.recipes[RECIPE].enabled = true
			local mods = m.get_module_inventory()
			for i = 1, #mods do mods[i].set_stack{ name = MODULE, count = 1 } end
		end
		if p then give_patterns(p, { { kind = "crafting", recipe = RECIPE } }, fails) end
		me_connect(fails, what, { ctrl, drive, tank, cpu, p })
		storage.fluidout827_scene = { ctrl = ctrl, m = m, p = p }
		return fails
	end

	function T.tick()
		local tick = game.tick
		local st = storage.fluidout827
		if tick < START or (st and st.done) then return end
		if not st then
			st = { problems = {}, phase = "start" }
			storage.fluidout827 = st
		end
		local problems = st.problems
		local function expect(ok, msg) if not ok then problems[#problems + 1] = msg end end
		local function finish(note)
			st.done = true
			me_report("FLUIDOUT", "a job on a machine with a full fluid output (issue #827)", problems, note or "")
		end
		if not usable() then return finish("nothing to check: no chemical plant with the test's recipe and productivity modules") end
		local sc = storage.fluidout827_scene
		if not (sc and sc.ctrl and sc.ctrl.valid and sc.m and sc.m.valid and sc.p and sc.p.valid) then
			expect(false, "entities missing")
			return finish()
		end
		local function count(name) return remote.call(NET, "count", sc.ctrl, name) end
		local function fluid(name) return remote.call(NET, "fluid_count", sc.ctrl, name) end
		local function held()
			local out = {}
			for name, n in pairs(sc.m.get_fluid_contents()) do out[#out + 1] = name .. " " .. n end
			return table.concat(out, ", ")
		end

		if st.phase == "start" then
			local id, why = remote.call(AC, "start", sc.ctrl, "fluid/crude-oil", RUNS * OUT)
			expect(id ~= nil, "the job did not start: " .. tostring(why))
			if not id then return finish() end
			st.job, st.at, st.phase, st.max_out, st.full = id, tick, "run", 0, 0
			return
		end
		for i = 1, sc.m.fluids_count do
			local f = sc.m.get_fluid(i)
			if f and f.name == "crude-oil" then st.max_out = math.max(st.max_out, f.amount) end
		end
		if sc.m.status == defines.entity_status.full_output then st.full = st.full + 1 end
		local j = remote.call(AC, "job", st.job) or {}
		if j.status ~= "done" then
			if j.status == "failed" or j.status == "cancelled" or tick > st.at + TIMEOUT then
				expect(false, "the job did not end: " .. serpent.line({ j.status, j.reason, j.done, j.total, j.wait, j.problem }, { comment = false })
					.. "; the network has " .. fluid("crude-oil") .. " crude oil, the machine holds " .. held()
					.. " (" .. tostring(sc.m.crafting_progress) .. " progress, " .. sc.m.products_finished .. " crafts, at a full output in "
					.. st.full .. " checks)")
				finish()
			end
			return
		end
		local oil = fluid("crude-oil")
		expect(st.full > 0, "the plant never stood at a full output: the test shows nothing (at most " .. st.max_out .. " in its box)")
		expect(oil > RUNS * OUT and math.abs(oil / OUT - math.floor(oil / OUT + 0.5)) < 0.001 and oil <= RUNS * OUT * 1.3 + 0.01,
			"after the job: " .. oil .. " crude oil, expected a multiple of " .. OUT .. " above " .. RUNS * OUT .. " (the bonus) and at most "
			.. RUNS * OUT * 1.3)
		expect(count("iron-plate") == 0, "iron plates left: " .. count("iron-plate"))
		expect(math.abs(fluid("water") - (WATER - RUNS * WATER_PER)) < 0.01, "water after the job: " .. fluid("water") .. ", expected "
			.. (WATER - RUNS * WATER_PER))
		expect(held() == "", "fluid left in the machine: " .. held())
		return finish(string.format("%d runs with productivity ended after %d ticks with %d crude oil (%d and the bonus); the plant "
			.. "stood at a full output (%d in its box) in %d checks and was emptied", RUNS, tick - st.at, oil, RUNS * OUT, st.max_out, st.full))
	end

	function T.running(check) check(storage.fluidout827 and storage.fluidout827.done, "a job on a machine with a full fluid output") end

	return T
end
