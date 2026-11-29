--- Runtime test of me-network issue #830: undo (Ctrl+Z) of a cable drag takes the underground cables the drag made along.
--- The undo itself is the game's: the drag's bridge (scripts/fork-me-cabledrag.lua) creates the underground ends for the
--- dragging player, and the game records them in his undo item. That, and that the whole drag stays one undo item, were
--- measured in a client (see the pull request); the harness has no player and so no undo stack.
--- What the harness can test is the part of the fix that changes when the pair is made: the game starts a new undo item
--- when a drag's newest entity is destroyed, so the two cables of a gap wait for the player's next build (or WAIT ticks).
--- Through the remote `gregtorio-me-cabledrag`, on a surface of its own ("me-dragundo-test"):
--- * ghosts dragged over a wall: after the second ghost both are still cable ghosts and the pair waits; with the drag's
---   next ghost the pair stands (entrance facing back, exit facing on) and that next ghost is a cable ghost;
--- * a drag that stops behind the wall: the pair waits, and stands WAIT ticks later;
--- * a build of something else by the player makes the waiting pair as well;
--- * one of the two ghosts removed while the pair waits: no pair, the other ghost stays, nothing waits;
--- * a drag without an obstacle: nothing waits.
--- Loaded by control.lua: require("dragundo")(H) returns { setup, tick, running }.

local CD = "gregtorio-me-cabledrag"
local SURFACE = "me-dragundo-test"
local START = 177
local CABLE, UG = "me-cable", "me-underground-cable"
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

	local W, E = defines.direction.west, defines.direction.east

	local function ghost(s, name, x, y)
		return s.create_entity{ name = "entity-ghost", inner_name = name, position = { x + 0.5, y + 0.5 }, force = "player",
			raise_built = true }
	end
	--- what stands on a tile of ME cable: "ghost:name", with the direction of an underground end
	local function at(s, x, y)
		local out = {}
		for _, e in pairs(s.find_entities_filtered{ position = { x + 0.5, y + 0.5 } }) do
			local g = e.type == "entity-ghost"
			local n = g and e.ghost_name or e.name
			if n == CABLE or n == UG then out[#out + 1] = (g and "ghost:" or "") .. n .. (n == UG and ("@" .. e.direction) or "") end
		end
		table.sort(out)
		return table.concat(out, ",")
	end
	--- player `index` drags a cable ghost onto the tile
	local function drag(s, index, x, y)
		local g = ghost(s, CABLE, x, y)
		remote.call(CD, "pre_build", index, true)
		remote.call(CD, "built", g, index)
		return g
	end
	local function waits(index) return remote.call(CD, "pending", index) end
	local PAIR_W, PAIR_E, GHOST = "ghost:" .. UG .. "@" .. W, "ghost:" .. UG .. "@" .. E, "ghost:" .. CABLE

	local function run(s)
		local problems = {}
		local function bad(text) problems[#problems + 1] = text end
		local function wall(x, y) s.create_entity{ name = "stone-wall", position = { x + 0.5, y + 0.5 }, force = "player" } end

		--- (each row its own player index: a build of the same player would make a waiting pair)
		--- row 0: the drag goes on behind the wall
		wall(3, 0)
		drag(s, 1, 2, 0)
		drag(s, 1, 4, 0)
		if at(s, 2, 0) ~= GHOST or at(s, 4, 0) ~= GHOST or not waits(1) then
			bad("the pair did not wait for the next build: " .. at(s, 2, 0) .. " / " .. at(s, 4, 0) .. ", waits " .. tostring(waits(1)))
		end
		drag(s, 1, 5, 0)
		if at(s, 2, 0) ~= PAIR_W or at(s, 4, 0) ~= PAIR_E or at(s, 5, 0) ~= GHOST or waits(1) then
			bad("the next ghost of the drag did not make the pair: " .. at(s, 2, 0) .. " / " .. at(s, 4, 0) .. " / " .. at(s, 5, 0))
		end
		--- row 3: the drag stops behind the wall (checked WAIT ticks later)
		wall(3, 3)
		drag(s, 2, 2, 3)
		drag(s, 2, 4, 3)
		if at(s, 2, 3) ~= GHOST or at(s, 4, 3) ~= GHOST or not waits(2) then
			bad("the pair of a drag that stops did not wait: " .. at(s, 2, 3) .. " / " .. at(s, 4, 3))
		end
		--- row 6: the player builds something else
		wall(3, 6)
		drag(s, 3, 2, 6)
		drag(s, 3, 4, 6)
		local chest = ghost(s, "wooden-chest", 8, 6)
		remote.call(CD, "pre_build", 3, false)
		remote.call(CD, "built", chest, 3)
		if at(s, 2, 6) ~= PAIR_W or at(s, 4, 6) ~= PAIR_E or waits(3) then
			bad("another build of the player did not make the waiting pair: " .. at(s, 2, 6) .. " / " .. at(s, 4, 6))
		end
		--- row 9: one of the two ghosts is removed while the pair waits
		wall(3, 9)
		local gone = drag(s, 4, 2, 9)
		drag(s, 4, 4, 9)
		gone.destroy{ raise_destroy = true }
		drag(s, 4, 5, 9)
		if at(s, 2, 9) ~= "" or at(s, 4, 9) ~= GHOST or waits(4) then
			bad("a pair whose ghost was removed: " .. at(s, 2, 9) .. " / " .. at(s, 4, 9) .. ", waits " .. tostring(waits(4)))
		end
		--- row 12: no obstacle
		drag(s, 5, 2, 12)
		drag(s, 5, 3, 12)
		if at(s, 2, 12) ~= GHOST or at(s, 3, 12) ~= GHOST or waits(5) then
			bad("a drag without an obstacle changed something: " .. at(s, 2, 12) .. " / " .. at(s, 3, 12))
		end
		return problems
	end

	function T.tick()
		local st = storage.dragundo830
		if not st or st.done or game.tick < START then return end
		local s = game.surfaces[SURFACE]
		if not st.problems then
			st.problems = run(s)
			st.at = game.tick
			return
		end
		if game.tick < st.at + remote.call(CD, "wait") + 2 then return end
		local problems = st.problems
		if at(s, 2, 3) ~= PAIR_W or at(s, 4, 3) ~= PAIR_E or waits(2) then
			problems[#problems + 1] = "the pair of a drag that stops was not made after the wait: " .. at(s, 2, 3) .. " / " .. at(s, 4, 3)
		end
		for _, x in pairs(s.find_entities()) do
			if x.valid and x.type ~= "character" then x.destroy{ raise_destroy = true } end
		end
		st.done = true
		me_report("DRAGUNDO", TITLE, problems,
			"the two cables of a dragged gap wait for the player's next build and become the pair then, or after the wait when"
				.. " the drag stops; a removed cable and a drag without an obstacle make no pair")
	end

	function T.running(check) check(storage.dragundo830 and storage.dragundo830.done, TITLE) end
	return T
end
