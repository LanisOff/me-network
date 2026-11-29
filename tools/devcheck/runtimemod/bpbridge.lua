--- Runtime test of me-network issue #831: a blueprint placed with super-force over an ME cable line bridges the line with
--- underground cables. The game marks the cables under the blueprint for deconstruction; scripts/fork-me-cabledrag.lua
--- collects the cables a player's super-forced paste marks and, a tick later, turns the standing cable at each end of a
--- straight run into an underground end for the robots (the cable marked, a ghost of the end over it).
--- The harness has no player (no cursor, no super-forced build, no undo stack; those were checked in a client, see the
--- pull request: undo and redo of the paste are the game's own), so the paste is fed through the remote `gregtorio-me-cabledrag`: `paste` (player 1 places a blueprint
--- with super-force in this tick) and `marked` (a cable it marks). On a surface of its own ("me-bpbridge-test"), a row per
--- case, each a cable line from x = 0 to 14 between two drives with the cables 5 to 8 marked unless said otherwise:
--- * row 0, a straight line: the cables 4 and 9 are marked and carry ghosts of the ends (west / east); nothing else is
---   marked. Built (the marked cables removed, the ghosts
---   revived): the two ends pair and the drives are in one network again;
--- * row 3, a run of the reach's length (1 to 10 marked, 10 cables: the ends would be 11 apart): no change;
--- * row 6, a run at the reach (2 to 10 marked: the ends 10 apart): bridged;
--- * row 9, a line that turns under the blueprint (5 to 7 and two cables down from 7 marked): no change;
--- * row 14, a blueprint with an ME block on the line (the ghost of a drive on tile 6): no change;
--- * row 17, an ME block beside an end (a drive above cable 4): no change;
--- * row 20, the same marks by a player who placed no blueprint (a deconstruction planner): no change;
--- * row 26, a blueprint with a cable of its own on the line (5, 6 and 8, 9 marked, 7 stands between them): no change;
--- * row 23, a marked run handed to the mod directly (remote `bridge_marked`): one pair.
--- Loaded by control.lua: require("bpbridge")(H) returns { setup, tick, running }.

local NET, CD = "gregtorio-me-network", "gregtorio-me-cabledrag"
local SURFACE = "me-bpbridge-test"
local START = 179
local CABLE, UG, DRIVE = "me-cable", "me-underground-cable", "me-drive"
local TITLE = "Super-forced blueprint over an ME cable line (issue #831)"

return function(H)
	local me_report = H.me_report
	local T = {}

	function T.setup()
		local s = game.create_surface(SURFACE, { width = 96, height = 96, default_enable_all_autoplace_controls = false,
			autoplace_settings = { entity = { treat_missing_as_default = false, settings = {} },
				decorative = { treat_missing_as_default = false, settings = {} } } })
		s.always_day = true
		s.request_to_generate_chunks({ 0, 0 }, 2)
		s.force_generate_chunk_requests()
		local tiles = {}
		for x = -30, 29 do for y = -30, 29 do tiles[#tiles + 1] = { name = "refined-concrete", position = { x, y } } end end
		s.set_tiles(tiles)
		storage.bpbridge831 = {}
		return {}
	end

	local W, E = defines.direction.west, defines.direction.east
	local function build(s, name, x, y, dir)
		return s.create_entity{ name = name, position = { x + 0.5, y + 0.5 }, direction = dir, force = "player", raise_built = true }
	end
	--- what stands on a tile of ME cable kind: "name" or "ghost:name", with the direction of an underground end and ":marked"
	local function at(s, x, y)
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
	local MARKED = CABLE .. ":marked"
	local function entry_at(s, x, y) return at(s, x, y) == "ghost:" .. UG .. "@" .. W .. "," .. MARKED end
	local function exit_at(s, x, y) return at(s, x, y) == "ghost:" .. UG .. "@" .. E .. "," .. MARKED end

	--- `e` is marked for deconstruction, by the paste of player `index` (nil: by nobody the mod hears of)
	local function mark(e, index)
		e.order_deconstruction("player")
		if index then remote.call(CD, "marked", e, index) end
	end

	--- a line of cables from 0 to 14 in row `y` between two drives; the cables `from`..`to` are marked as by the paste of
	--- player 1 (`paste` false: marked, and the mod is not told)
	local function line(s, y, from, to, paste)
		local d1, d2 = build(s, DRIVE, -1, y), build(s, DRIVE, 15, y)
		local c = {}
		for x = 0, 14 do c[x] = build(s, CABLE, x, y) end
		if paste ~= false then remote.call(CD, "paste", 1) end
		for x = from, to do mark(c[x], paste ~= false and 1 or nil) end
		return { d1 = d1, d2 = d2, c = c }
	end

	local function arrange(s, st)
		st.r0 = line(s, 0, 5, 8)
		st.r3 = line(s, 3, 1, 10)
		st.r6 = line(s, 6, 2, 10)
		st.r9 = line(s, 9, 5, 7)
		--- (the line of row 9 turns at tile 7: two cables go down from it, both under the blueprint; 8 to 14 are not part
		--- of the line any more)
		for x = 8, 14 do st.r9.c[x].destroy{ raise_destroy = true } end
		for dy = 1, 2 do mark(build(s, CABLE, 7, 9 + dy), 1) end
		build(s, CABLE, 7, 12)
		st.r14 = line(s, 14, 5, 8)
		s.create_entity{ name = "entity-ghost", inner_name = DRIVE, position = { 6.5, 14.5 }, force = "player", raise_built = true }
		st.r17 = line(s, 17, 5, 8)
		build(s, DRIVE, 4, 16)
		--- (marked by player 2, who placed no blueprint)
		st.r20 = line(s, 20, 5, 8, false)
		for x = 5, 8 do remote.call(CD, "marked", st.r20.c[x], 2) end
		st.r26 = line(s, 26, 5, 6)
		for x = 8, 9 do mark(st.r26.c[x], 1) end
		--- (bridged in the check, through the remote)
		st.r23 = line(s, 23, 5, 8, false)
	end

	local function check(s, st)
		local problems = {}
		local function bad(text) problems[#problems + 1] = text end
		local function same(a, b) return remote.call(NET, "same_network", a, b) end
		--- a row as it was arranged: the cables `from`..`to` marked, every other one standing
		local function untouched(y, from, to, label)
			for x = 0, 14 do
				local want = (x >= from and x <= to) and MARKED or CABLE
				local got = at(s, x, y)
				if got ~= want and not (got == "" and y == 9 and x >= 8) then
					bad(label .. ": tile " .. x .. " is " .. (got == "" and "empty" or got) .. " (expected " .. want .. ")")
					return
				end
			end
		end

		--- row 0: bridged
		if not (entry_at(s, 4, 0) and exit_at(s, 9, 0)) then
			bad("a straight line was not bridged: " .. at(s, 4, 0) .. " / " .. at(s, 9, 0))
			return problems
		end
		for _, x in ipairs({ 0, 3, 10, 14 }) do
			if at(s, x, 0) ~= CABLE then bad("the straight line's cable " .. x .. " did not stay: " .. at(s, x, 0)) end
		end
		--- (the robots: the marked cables go, the ghosts are built)
		for x = 4, 9 do
			local c = s.find_entity(CABLE, { x + 0.5, 0.5 })
			if c then c.destroy{ raise_destroy = true } end
		end
		for _, g in pairs(s.find_entities_filtered{ type = "entity-ghost", area = { { 0, 0 }, { 15, 1 } } }) do
			g.revive{ raise_revive = true }
		end
		local entry, exit = s.find_entity(UG, { 4.5, 0.5 }), s.find_entity(UG, { 9.5, 0.5 })
		if not (entry and exit and remote.call(NET, "underground_partner", entry) == exit.unit_number
			and same(st.r0.d1, st.r0.d2)) then
			bad("the built ends do not carry the network under the blueprint")
		end

		untouched(3, 1, 10, "a run of the reach's length")
		if not (entry_at(s, 1, 6) and exit_at(s, 11, 6)) then
			bad("a run at the reach was not bridged: " .. at(s, 1, 6) .. " / " .. at(s, 11, 6))
		end
		untouched(9, 5, 7, "a line that turns under the blueprint")
		if at(s, 7, 12) ~= CABLE then bad("the cable behind the turn did not stay: " .. at(s, 7, 12)) end
		untouched(14, 5, 8, "a blueprint with an ME block on the line")
		untouched(17, 5, 8, "an ME block beside an end")
		untouched(20, 5, 8, "marks without a super-forced paste")
		for x = 0, 14 do
			local want = (x == 5 or x == 6 or x == 8 or x == 9) and MARKED or CABLE
			if at(s, x, 26) ~= want then
				bad("a blueprint with a cable of its own on the line: tile " .. x .. " is " .. at(s, x, 26))
				break
			end
		end

		--- row 23: a marked run handed to the mod directly
		untouched(23, 5, 8, "a line the mod was not told of")
		local cables = {}
		for x = 5, 8 do cables[#cables + 1] = st.r23.c[x] end
		local made = remote.call(CD, "bridge_marked", cables, 1)
		if made ~= 1 or not (entry_at(s, 4, 23) and exit_at(s, 9, 23)) then
			bad("the marked run gave " .. tostring(made) .. " pairs: " .. at(s, 4, 23) .. " / " .. at(s, 9, 23))
		end
		return problems
	end

	function T.tick()
		local st = storage.bpbridge831
		if not st or st.done or game.tick < START then return end
		local s = game.surfaces[SURFACE]
		if not st.arranged then
			st.arranged = game.tick
			arrange(s, st)
			return
		end
		--- (the mod bridges on the tick after the paste, in its own on_tick: one more tick whatever the order of the mods)
		if game.tick < st.arranged + 2 then return end
		local problems = check(s, st)
		for _, x in pairs(s.find_entities()) do
			if x.valid and x.type ~= "character" then x.destroy{ raise_destroy = true } end
		end
		st.done = true
		st.r0, st.r3, st.r6, st.r9, st.r14, st.r17, st.r20, st.r23, st.r26 = nil, nil, nil, nil, nil, nil, nil, nil, nil
		me_report("BPBRIDGE", TITLE, problems,
			"a straight run of cables marked by a super-forced paste gets an underground ghost pair over its two standing end"
				.. " cables and connects once built; too long, turning, with an ME block on the line or beside an end, or"
				.. " without the paste: unchanged")
	end

	function T.running(check) check(storage.bpbridge831 and storage.bpbridge831.done, TITLE) end
	return T
end
