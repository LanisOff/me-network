--- Runtime test of me-network issue #830: undo (Ctrl+Z) of a cable drag takes the underground cables the drag made along.
--- The drag's bridge (scripts/fork-me-cabledrag.lua) replaces two dragged cables by an underground pair; the player's undo
--- record only knows the two cables. The module notes each end for the cable's "built-entity" undo action, tags the action a
--- tick later, and on_undo_applied / on_redo_applied act on the tagged ends.
--- The harness has no player and so no undo stack (the stack itself is measured in a client, see the pull request), so the
--- test covers both sides of it through the remote `gregtorio-me-cabledrag`: what waits for the record, and what undo and
--- redo do with actions that carry the tag. On a surface of its own ("me-dragundo-test"):
--- * ghosts dragged over a wall by player 1: a ghost pair, and two actions wait (built-entity, me-cable, each with the
---   end that stands there: place and direction);
--- * undo of those actions: both ghosts are gone; redo (the game has put the cable ghosts back): the ghost pair stands
---   again with its directions, no cable ghost is left;
--- * a built pair: undo marks both ends for deconstruction; redo while they still stand keeps them (no mark, and the
---   cable ghost of the redo is gone); undo, the ends removed, redo: a ghost pair;
--- * a drag without an obstacle: nothing waits; an action without the tag: undo leaves an underground cable alone; an end
---   that was turned since: left alone;
--- * on the next tick nothing waits (player 1 does not exist here: dropped, no error).
--- Loaded by control.lua: require("dragundo")(H) returns { setup, tick, running }.

local NET, CD = "gregtorio-me-network", "gregtorio-me-cabledrag"
local SURFACE = "me-dragundo-test"
local START = 177
local CABLE, UG = "me-cable", "me-underground-cable"
local TAG = "fork_me_cabledrag"
local TITLE = "Undo of a cable drag with underground cables (issue #830)"

return function(H)
	local me_report = H.me_report
	local T = {}

	function T.setup()
		local s = game.create_surface(SURFACE, { width = 64, height = 64, default_enable_all_autoplace_controls = false,
			autoplace_settings = { entity = { treat_missing_as_default = false, settings = {} },
				decorative = { treat_missing_as_default = false, settings = {} } } })
		s.always_day = true
		s.request_to_generate_chunks({ 0, 0 }, 1)
		s.force_generate_chunk_requests()
		local tiles = {}
		for x = -20, 19 do for y = -20, 19 do tiles[#tiles + 1] = { name = "refined-concrete", position = { x, y } } end end
		s.set_tiles(tiles)
		storage.dragundo830 = {}
		return {}
	end

	local function run(s)
		local problems = {}
		local function bad(text) problems[#problems + 1] = text end
		local W, E = defines.direction.west, defines.direction.east
		local function build(name, x, y, dir)
			return s.create_entity{ name = name, position = { x + 0.5, y + 0.5 }, direction = dir, force = "player", raise_built = true }
		end
		local function ghost(name, x, y, dir)
			return s.create_entity{ name = "entity-ghost", inner_name = name, position = { x + 0.5, y + 0.5 }, direction = dir,
				force = "player", raise_built = true }
		end
		--- what stands on a tile: "name" or "ghost:name", with ":marked" and the direction of an underground end
		local function at(x, y)
			local out = {}
			for _, e in pairs(s.find_entities_filtered{ position = { x + 0.5, y + 0.5 } }) do
				local g = e.type == "entity-ghost"
				local n = g and e.ghost_name or e.name
				if n == CABLE or n == UG then
					out[#out + 1] = (g and "ghost:" or "") .. n .. (n == UG and ("@" .. e.direction) or "")
						.. ((not g and e.to_be_deconstructed()) and ":marked" or "")
				end
			end
			table.sort(out)
			return table.concat(out, ",")
		end
		local function action(x, y, ends)
			return { type = "built-entity", surface_index = s.index, target = { name = CABLE, position = { x = x + 0.5, y = y + 0.5 } },
				tags = ends and { [TAG] = ends } or nil }
		end
		local function waiting() return remote.call(CD, "queued") end

		if #waiting() ~= 0 then bad("actions wait before the test: " .. #waiting()) end
		--- ghosts dragged over a wall
		build("stone-wall", 3, 0)
		local g1, g2 = ghost(CABLE, 2, 0), ghost(CABLE, 4, 0)
		remote.call(CD, "pre_build", 1, true)
		remote.call(CD, "built", g1, 1)
		remote.call(CD, "built", g2, 1)
		if at(2, 0) ~= "ghost:" .. UG .. "@" .. W or at(4, 0) ~= "ghost:" .. UG .. "@" .. E then
			bad("the dragged ghosts did not become a ghost pair: " .. at(2, 0) .. " / " .. at(4, 0))
			return problems
		end
		local q = waiting()
		local ok = #q == 2
		for i, want in ipairs({ { x = 2.5, d = W }, { x = 4.5, d = E } }) do
			local r = q[i]
			local e = r and r.ends and r.ends[1]
			ok = ok and r.p == 1 and r.type == "built-entity" and r.name == CABLE and r.s == s.index and r.tick == game.tick
				and r.x == want.x and r.y == 0.5 and #r.ends == 1 and e.x == want.x and e.y == 0.5 and e.d == want.d
		end
		if not ok then
			bad("the two cables' undo actions do not wait with their ends: " .. serpent.line(q))
			return problems
		end
		local actions = { action(2, 0, q[1].ends), action(4, 0, q[2].ends) }
		remote.call(CD, "undo", actions, "player")
		if at(2, 0) ~= "" or at(4, 0) ~= "" then bad("undo left a ghost of the pair: " .. at(2, 0) .. " / " .. at(4, 0)) end
		--- (redo: the game puts the cable ghosts back first)
		ghost(CABLE, 2, 0)
		ghost(CABLE, 4, 0)
		remote.call(CD, "redo", actions, "player")
		if at(2, 0) ~= "ghost:" .. UG .. "@" .. W or at(4, 0) ~= "ghost:" .. UG .. "@" .. E then
			bad("redo did not bring the ghost pair back: " .. at(2, 0) .. " / " .. at(4, 0))
		end

		--- a built pair (the cables bridged with underground cables from a chest)
		build("stone-wall", 3, 3)
		local c1, c2 = build(CABLE, 2, 3), build(CABLE, 4, 3)
		local chest = build("wooden-chest", 0, 4)
		chest.insert{ name = UG, count = 2 }
		local exit, entry = remote.call(NET, "drag_bridge", c1, c2, chest)
		if not (exit and entry) then
			bad("the built cables were not bridged")
			return problems
		end
		local built = { action(2, 3, { { x = 2.5, y = 3.5, d = W } }), action(4, 3, { { x = 4.5, y = 3.5, d = E } }) }
		remote.call(CD, "undo", built, "player")
		if at(2, 3) ~= UG .. "@" .. W .. ":marked" or at(4, 3) ~= UG .. "@" .. E .. ":marked" then
			bad("undo did not mark the built pair for deconstruction: " .. at(2, 3) .. " / " .. at(4, 3))
		end
		--- redo while the ends still stand: they are kept, a cable ghost the game put there goes
		ghost(CABLE, 2, 3)
		remote.call(CD, "redo", built, "player")
		if at(2, 3) ~= UG .. "@" .. W or at(4, 3) ~= UG .. "@" .. E then
			bad("redo did not keep the marked pair: " .. at(2, 3) .. " / " .. at(4, 3))
		end
		--- undo, the robots take the ends, redo: a ghost pair
		remote.call(CD, "undo", built, "player")
		for _, e in pairs(s.find_entities_filtered{ name = UG, area = { { 2, 3 }, { 5, 4 } } }) do e.destroy{ raise_destroy = true } end
		ghost(CABLE, 2, 3)
		ghost(CABLE, 4, 3)
		remote.call(CD, "redo", built, "player")
		if at(2, 3) ~= "ghost:" .. UG .. "@" .. W or at(4, 3) ~= "ghost:" .. UG .. "@" .. E then
			bad("redo after the removal did not give a ghost pair: " .. at(2, 3) .. " / " .. at(4, 3))
		end

		--- a drag without an obstacle: nothing more waits
		local n1, n2 = ghost(CABLE, 2, 6), ghost(CABLE, 3, 6)
		remote.call(CD, "pre_build", 1, true)
		remote.call(CD, "built", n1, 1)
		remote.call(CD, "built", n2, 1)
		if #waiting() ~= 2 or at(2, 6) ~= "ghost:" .. CABLE or at(3, 6) ~= "ghost:" .. CABLE then
			bad("a drag without an obstacle changed something: " .. #waiting() .. " wait, " .. at(2, 6) .. " / " .. at(3, 6))
		end
		--- an action without the tag, and an end that was turned since: left alone
		build(UG, 2, 9, W)
		remote.call(CD, "undo", { action(2, 9, nil) }, "player")
		remote.call(CD, "undo", { action(2, 9, { { x = 2.5, y = 9.5, d = E } }) }, "player")
		if at(2, 9) ~= UG .. "@" .. W then bad("undo touched an underground cable it did not make: " .. at(2, 9)) end
		return problems
	end

	function T.tick()
		local st = storage.dragundo830
		if not st or st.done or game.tick < START then return end
		local s = game.surfaces[SURFACE]
		if not st.problems then
			st.problems = run(s)
			return
		end
		local problems = st.problems
		local left = #remote.call(CD, "queued")
		if left ~= 0 then problems[#problems + 1] = "an action still waits a tick later (no such player: it is dropped): " .. left end
		for _, x in pairs(s.find_entities()) do
			if x.valid and x.type ~= "character" then x.destroy{ raise_destroy = true } end
		end
		st.done = true
		me_report("DRAGUNDO", TITLE, problems,
			"the two cables a drag bridged wait with their underground ends for their undo actions; undo of tagged actions"
				.. " removes a ghost pair and marks a built pair, redo brings the pair back; untagged actions change nothing")
	end

	function T.running(check) check(storage.dragundo830 and storage.dragundo830.done, TITLE) end
	return T
end
