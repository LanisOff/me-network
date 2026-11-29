--------------------------------------------------------------------------------
--- ME NETWORK: DRAGGING ME CABLE UNDER AN OBSTACLE (like the game's belt dragging)
---   * A player who drags ME Cable (the fluix cable item) across an obstacle gets a pair of ME Underground Cables under
---     it, as the game does for belts: the last cable before the obstacle becomes the entrance (its cable side back to
---     the run, like an underground pipe), the first cable after it the exit (its cable side along the drag), and the run
---     goes on above ground behind the exit. The two
---     underground cables come from the player's main inventory, the two cables go back to it (what does not fit is
---     spilled at the player). Dragging ghosts (shift, or without cable in the inventory) makes ghosts of the pair.
---   * The game builds a dragged entity on every free tile under the cursor and nothing on a blocked one, so a drag over an
---     obstacle is two cables of one drag on one line with a gap between them. A gap is bridged when it is at most the
---     underground cable's reach, at least one of its tiles is blocked for a cable, and none of its tiles holds an ME
---     block (a cable crossed on the way joins the run anyway; an underground end there would take the pairing).
---   * Without two underground cables in the inventory (or for an obstacle wider than the reach) nothing changes, as with
---     belts.
---   * Dragging the ME Underground Cable itself is the game's own underground pipe drag (pairs at the full reach): the
---     underground cable is a pipe-to-ground with the vanilla underground pipe's connections (prototypes/network.lua).
---   * Undo (issue #830): the two cables the bridge replaces are gone, and the game drops their "built-entity" actions
---     from the player's undo item (measured in a client, 2.1: an action whose entity no longer exists has no target, is
---     not undone and is not in on_undo_applied; a tag on it is lost). So the underground ends are created for the
---     player (`player` of create_entity): the game records a "built-entity" action for each end in the player's undo
---     item, and its own undo and redo handle them like everything else the player built (a ghost is removed, a built
---     end is marked for deconstruction; redo brings it back).
---   * One undo item for the whole drag: the game keeps adding a drag's builds to one undo item as long as the entity
---     the drag built last still exists; when that one is destroyed, the next build starts a new item (measured in a
---     client, 2.1: destroying an older entity of the drag does not do that). The exit cable is the drag's newest build
---     when the gap is seen, so the bridge is not made then: the two cables wait (`pending`) and are replaced at the
---     player's next build, when another entity is the newest. A drag that stops at the exit has no next build: the
---     bridge is made WAIT ticks after the gap was seen (a drag that goes on after that long gets a second undo item).
---     Outside a build of the player the game would put the ends into an undo item of their own, so they are added to
---     the item that holds the builds of the two cables (looked up by place in the newest UNDO_DEPTH items while the two
---     still exist).
---   * A blueprint placed with super-force over a cable line (issue #831): the game marks the cables under the blueprint
---     for deconstruction and the line is cut. The cables a player's super-forced paste marks are collected in the tick of
---     the paste (on_pre_build says super-forced, on_marked_for_deconstruction brings each cable, both measured in a
---     client) and looked at on the next tick, when the paste is whole: a straight run of marked cables with a standing
---     ME Cable at each end is bridged like a drag, the two standing cables becoming the entrance and the exit. Rules as
---     for the drag: the ends at most the reach apart, no ME block or its ghost on a tile of the run (a block or cable
---     of the blueprint there carries the line itself; a cable of the blueprint over a standing cable is not marked and
---     stands between two marked runs: an end cable with marked cables on both sides is no end). And no ME block beside an end: an underground end connects only
---     on the side it faces, the block would lose the network. A run that turns under the blueprint has no standing
---     cable at one end and is left as it is, as belts are.
---   * The ends there are built cables, and the robots do the work: the cable is marked for deconstruction and a ghost of
---     the underground cable is put over it. (Measured, 2.1: an upgrade order from the cable to the underground cable is
---     refused; a ghost over a cable that is not marked is never built; one over a marked cable is built once the cable
---     is gone.)
---   * Undo of such a paste is the game's own as well: the paste's undo item holds a "removed-entity" action for every
---     cable it marked; the mark of each end cable and the ghost over it are made for the player and added to that item
---     (`player` and `undo_index` of order_deconstruction and create_entity). Undo then cancels the two marks and removes
---     the two ghosts with the rest of the paste, redo makes them again (measured in a client).
--- What a drag is: on_pre_build says created_by_moving for the build that follows it in the same tick.
--- State: storage.fork_me_cabledrag (lazy): per player the last cable of the current drag (`players`: { last, ghost })
--- and the tick of a dragged pre-build (`moving`); `pending` (nil while nothing waits): per player { a, b, tick }, the
--- two cables of a gap that become the pair; `paste` (nil while nothing waits): per player { tick, cables } of the
--- cables a super-forced paste marked in that tick. (`ug` of 0.5.11 development builds is dropped.)
--------------------------------------------------------------------------------

local N = require("scripts.fork-me-network")

local M = {}

local CABLE = "me-cable"
local CABLE_ITEM = "fluix-cable"
local UNDERGROUND = "me-underground-cable"
--- how many ticks the two cables of a gap wait for the player's next build before they become the pair anyway
local WAIT = 30
--- how many of the player's newest undo items are searched for the builds of the two cables
local UNDO_DEPTH = 4

local VEC_DIR = {
	[1] = { [0] = defines.direction.east },
	[-1] = { [0] = defines.direction.west },
	[0] = { [1] = defines.direction.south, [-1] = defines.direction.north },
}
local OPPOSITE = {
	[defines.direction.north] = defines.direction.south, [defines.direction.south] = defines.direction.north,
	[defines.direction.east] = defines.direction.west, [defines.direction.west] = defines.direction.east,
}

local reach_cache
local function reach()
	if not reach_cache then
		local md = prototypes.mod_data["fork-me-network"]
		reach_cache = md and md.data.underground_reach or 10
	end
	return reach_cache
end

--- an ME block (a member of the graph) by name
local function is_me(name) return N.kind_of(name) ~= nil end

local function state()
	local s = storage.fork_me_cabledrag
	if not s then
		s = { players = {}, moving = {} }
		storage.fork_me_cabledrag = s
	end
	s.ug = nil
	return s
end

local function name_of(e)
	if e.type == "entity-ghost" then return e.ghost_name, true end
	return e.name, false
end

--- does a tile of the gap hold an ME block (or its ghost)?
local function holds_me(surface, pos, force)
	for _, e in pairs(surface.find_entities_filtered{ position = pos, force = force }) do
		local n = name_of(e)
		if is_me(n) then return true end
	end
	return false
end

--- Is the gap between `a` and `b` (two cables or two cable ghosts of one drag) one to bridge? Returns the direction of
--- the run and whether the two are ghosts, or nil. `inv`: where the underground cables come from (nil: only ghosts).
local function gap(a, b, inv)
	local an, ag = name_of(a)
	local bn, bg = name_of(b)
	if an ~= CABLE or bn ~= CABLE or ag ~= bg or a.surface ~= b.surface or a.force ~= b.force then return nil end
	local pa, pb = a.position, b.position
	local dx, dy = pb.x - pa.x, pb.y - pa.y
	if dx ~= 0 and dy ~= 0 then return nil end
	local dist = math.abs(dx + dy)
	if dist < 2 or dist > reach() then return nil end
	local vx, vy = dx / dist, dy / dist
	local dir = VEC_DIR[vx][vy]
	local surface, force = a.surface, a.force
	local blocked = false
	for i = 1, dist - 1 do
		local pos = { pa.x + vx * i, pa.y + vy * i }
		if holds_me(surface, pos, force) then return nil end
		if not blocked and not surface.can_place_entity{ name = CABLE, position = pos, force = force } then blocked = true end
	end
	if not blocked then return nil end
	if not ag then
		if not (inv and inv.valid and inv.get_item_count(UNDERGROUND) >= 2) then return nil end
	end
	return dir, ag
end

--- the underground pair for the gap between `a` and `b` (two cables or two cable ghosts of one drag), or nil.
--- `inv`: where the underground cables come from and the cables go to (nil: only ghosts can be bridged).
--- `player`: the dragging player, whose undo stack gets the two ends (nil: a test without a player), in its item
--- `undo_index` (nil: where the game puts them).
function M.bridge(a, b, inv, spill_at, player, undo_index)
	local dir, ghost = gap(a, b, inv)
	if not dir then return nil end
	local pa, pb = a.position, b.position
	local surface, force = a.surface, a.force
	local quality = a.quality and a.quality.name
	a.destroy{ raise_destroy = true }
	b.destroy{ raise_destroy = true }
	local function make(pos, d)
		local spec = { position = pos, direction = d, force = force, player = player, undo_index = undo_index, raise_built = true }
		if ghost then
			spec.name, spec.inner_name = "entity-ghost", UNDERGROUND
		else
			spec.name = UNDERGROUND
		end
		return surface.create_entity(spec)
	end
	--- an underground cable's cable side faces its direction (like an underground pipe): the entrance's back to the run
	local entry = make(pa, OPPOSITE[dir])
	local exit = make(pb, dir)
	if not ghost then
		inv.remove{ name = UNDERGROUND, count = (entry and 1 or 0) + (exit and 1 or 0) }
		local back = { name = CABLE_ITEM, count = 2, quality = quality }
		local n = inv.insert(back)
		if n < 2 then
			back.count = 2 - n
			surface.spill_item_stack{ position = spill_at or pb, stack = back, force = force, allow_belts = false }
		end
	end
	return exit, entry
end

--- the index of the undo item of `player` that holds the build of the cable `a` or `b`, or nil
local function undo_item_of(player, a, b)
	local stack = player.undo_redo_stack
	local s, pa, pb = a.surface.index, a.position, b.position
	for item = 1, math.min(stack.get_undo_item_count(), UNDO_DEPTH) do
		for _, action in pairs(stack.get_undo_item(item)) do
			local t = action.target
			local p = action.type == "built-entity" and action.surface_index == s and t and t.position
			if p and ((p.x == pa.x and p.y == pa.y) or (p.x == pb.x and p.y == pb.y)) then return item end
		end
	end
	return nil
end

--- the pair of player `pi` that waits is made now (nothing when one of its two cables is gone or the gap is none any more)
local function flush(s, pi)
	local w = s.pending and s.pending[pi]
	if not w then return end
	s.pending[pi] = nil
	if not next(s.pending) then s.pending = nil end
	if not (w.a.valid and w.b.valid) then return end
	local player = game.get_player(pi)
	local inv = player and player.get_main_inventory()
	--- (the undo stack is the player's: a record this mod cannot read must not stop the game)
	local ok, item = pcall(undo_item_of, player, w.a, w.b)
	return M.bridge(w.a, w.b, inv, player and player.character and player.position, player, ok and item or nil)
end

--- issue #831: player `index` places a blueprint with super-force in this tick
function M.note_paste(index)
	local s = state()
	s.paste = s.paste or {}
	local r = s.paste[index]
	if not (r and r.tick == game.tick) then s.paste[index] = { tick = game.tick, cables = {} } end
end

--- on_marked_for_deconstruction of an ME block: a cable that the super-forced paste of player `index` marks is collected
function M.on_marked(entity, index)
	local s = storage.fork_me_cabledrag
	local r = index and s and s.paste and s.paste[index]
	if r and r.tick == game.tick and entity.name == CABLE then r.cables[#r.cables + 1] = entity end
end

--- a tile's ME blocks and their ghosts for `force`, the blocks that wait for their deconstruction left out: is there one?
local function holds_standing_me(surface, x, y, force)
	for _, e in pairs(surface.find_entities_filtered{ position = { x, y }, force = force }) do
		local n, ghost = name_of(e)
		if is_me(n) and (ghost or not e.to_be_deconstructed()) then return true end
	end
	return false
end

--- the built ME Cable of `force` on a tile that does not wait for its deconstruction, or nil
local function standing_cable(surface, x, y, force)
	local e = surface.find_entity(CABLE, { x, y })
	if e and e.valid and e.force == force and not e.to_be_deconstructed() then return e end
	return nil
end

--- The built cable `cable` becomes an underground end facing `d`, by the robots: marked for deconstruction, with a ghost
--- of the end over it; both for `player` in his undo item `undo_index` (nil: in no undo item). Returns the ghost (nil:
--- nothing changed).
local function replace_by_end(cable, d, player, undo_index)
	local surface, force, pos, quality = cable.surface, cable.force, cable.position, cable.quality
	if not undo_index then player = nil end
	if not cable.order_deconstruction(force, player, undo_index) then return nil end
	local ghost = surface.create_entity{ name = "entity-ghost", inner_name = UNDERGROUND, position = pos, direction = d,
		force = force, quality = quality, player = player, undo_index = undo_index, raise_built = true }
	if not ghost then cable.cancel_deconstruction(force) end
	return ghost
end

--- the index of the undo item of `player` that holds the mark ("removed-entity") of a cable at `x`, `y`, or nil
local function paste_item_of(player, surface_index, x, y)
	local stack = player.undo_redo_stack
	for item = 1, math.min(stack.get_undo_item_count(), UNDO_DEPTH) do
		for _, action in pairs(stack.get_undo_item(item)) do
			local t = action.target
			local p = action.type == "removed-entity" and action.surface_index == surface_index and t and t.name == CABLE
				and t.position
			if p and p.x == x and p.y == y then return item end
		end
	end
	return nil
end

--- The cables `cables` were marked by one super-forced paste of player `index`: every straight run of them between two
--- standing cables gets an underground pair (see the header). Returns the number of pairs.
function M.bridge_marked(cables, index)
	local marked, list = {}, {}
	for _, e in ipairs(cables) do
		if e.valid and e.to_be_deconstructed() then
			local p = e.position
			local key = e.surface.index .. "|" .. p.x .. "|" .. p.y
			if not marked[key] then
				marked[key] = true
				list[#list + 1] = { e = e, s = e.surface.index, x = p.x, y = p.y }
			end
		end
	end
	local function is_marked(s, x, y) return marked[s .. "|" .. x .. "|" .. y] end
	local player = index and game.get_player(index)
	local max, pairs_made = reach(), 0
	for _, axis in ipairs({ { 1, 0 }, { 0, 1 } }) do
		local vx, vy = axis[1], axis[2]
		for _, c in ipairs(list) do
			--- (a run is looked at once, from its first cable)
			if c.e.valid and not is_marked(c.s, c.x - vx, c.y - vy) then
				local n = 1
				while n < max and is_marked(c.s, c.x + vx * n, c.y + vy * n) do n = n + 1 end
				local surface, force = c.e.surface, c.e.force
				local ax, ay = c.x - vx, c.y - vy
				local bx, by = c.x + vx * n, c.y + vy * n
				--- (the ends are n + 1 tiles apart: a run of the reach's length or more is too long)
				local a = n < max and standing_cable(surface, ax, ay, force) or nil
				local b = a and standing_cable(surface, bx, by, force)
				--- (an end cable that has a marked cable behind it as well stands between two runs: it cannot be the end of both)
				local ok = b ~= nil and not is_marked(c.s, ax - vx, ay - vy) and not is_marked(c.s, bx + vx, by + vy)
				for i = 0, n - 1 do
					ok = ok and not holds_standing_me(surface, c.x + vx * i, c.y + vy * i, force)
				end
				--- (the tiles beside the two ends, across the run)
				for _, e in ipairs(ok and { { ax, ay }, { bx, by } } or {}) do
					ok = ok and not holds_standing_me(surface, e[1] + vy, e[2] + vx, force)
						and not holds_standing_me(surface, e[1] - vy, e[2] - vx, force)
				end
				if ok then
					local dir = VEC_DIR[vx][vy]
					--- (the undo stack is the player's: a record this mod cannot read must not stop the game)
					local found, item
					if player and player.valid then found, item = pcall(paste_item_of, player, c.s, c.x, c.y) end
					item = found and item or nil
					local entry = replace_by_end(a, OPPOSITE[dir], player, item)
					local exit = entry and replace_by_end(b, dir, player, item)
					if entry and not exit then
						entry.destroy{ raise_destroy = true }
						a.cancel_deconstruction(force)
					elseif exit then
						pairs_made = pairs_made + 1
					end
				end
			end
		end
	end
	return pairs_made
end

--- on_tick: the super-forced pastes of the tick before are bridged, and a pair of a drag that has waited WAIT ticks for a
--- next build is made (nothing while nothing waits)
function M.on_tick(tick)
	local s = storage.fork_me_cabledrag
	if not s then return end
	local pastes = s.paste
	if pastes then
		s.paste = nil
		for index, r in pairs(pastes) do
			if r.tick < tick then
				M.bridge_marked(r.cables, index)
			else
				s.paste = s.paste or {}
				s.paste[index] = r
			end
		end
	end
	local pending = s.pending
	if not pending then return end
	for pi, w in pairs(pending) do
		if tick - w.tick >= WAIT then flush(s, pi) end
	end
end

--- on_pre_build: remember whether the build of this tick is part of a drag
function M.on_pre_build(event)
	if not event.player_index then return end
	state().moving[event.player_index] = event.created_by_moving and game.tick or nil
	--- issue #831: a blueprint placed with super-force; the cables it marks in this tick are bridged on the next
	if event.build_mode == defines.build_mode.superforced then
		local player = game.get_player(event.player_index)
		if player and player.valid and player.is_cursor_blueprint() then M.note_paste(event.player_index) end
	end
end

--- on_built_entity of a player (after every module registered the entity: it may be replaced here)
function M.on_built(entity, event)
	if not (event and event.name == defines.events.on_built_entity and event.player_index) then return end
	if not (entity and entity.valid) then return end
	local s = state()
	local pi = event.player_index
	--- this build is the player's newest now: a pair that waited for that is made
	flush(s, pi)
	local n, ghost = name_of(entity)
	if n ~= CABLE then
		s.players[pi] = nil
		return
	end
	local moving = s.moving[pi] == game.tick
	local rec = s.players[pi]
	if moving and rec and rec.last and rec.last.valid and rec.ghost == ghost then
		local player = game.get_player(pi)
		local inv = player and player.get_main_inventory()
		if gap(rec.last, entity, inv) then
			--- (see the header: the pair is made at the next build, or after WAIT ticks)
			s.pending = s.pending or {}
			s.pending[pi] = { a = rec.last, b = entity, tick = game.tick }
			--- the run goes on behind the exit; the exit cannot be the next entrance
			s.players[pi] = nil
			return
		end
	end
	s.players[pi] = { last = entity, ghost = ghost }
end

N.drag_bridge = M.bridge                 -- (the runtime test calls it through the remote interface)

remote.add_interface("gregtorio-me-cabledrag", {
	--- tests (the harness has no player): a dragged pre-build and a build of player `index`
	pre_build = function(index, moving) M.on_pre_build{ player_index = index, created_by_moving = moving } end,
	built = function(entity, index)
		M.on_built(entity, { name = defines.events.on_built_entity, player_index = index })
	end,
	--- tests: does a pair of player `index` wait, and how long a pair waits at most
	pending = function(index)
		local s = storage.fork_me_cabledrag
		return s and s.pending and s.pending[index] ~= nil or false
	end,
	wait = function() return WAIT end,
	--- tests (issue #831): a super-forced blueprint of player `index` in this tick, and a cable it marks
	paste = function(index) M.note_paste(index) end,
	marked = function(entity, index) M.on_marked(entity, index) end,
	--- tests: the marked `cables` as one paste of player `index`, bridged now; returns the number of pairs
	bridge_marked = function(cables, index) return M.bridge_marked(cables, index) end,
})

return M
