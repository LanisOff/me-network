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
---   * Undo (issue #830): the player's undo record holds the game's own "built-entity" actions for the two cables, which
---     the bridge replaced; the underground ends are made by this script and are in no record. So each of the two actions
---     gets a tag (TAG) with the underground end that stands in the cable's place: { { x, y, d = direction } }. The record
---     does not exist yet in the build event; it is there on the next tick (as measured for scripts/fork-me-undo.lua), so
---     the ends wait in `undo` and are tagged then. A drag adds to the player's newest undo item while it goes on, and a
---     build between the bridge and the next tick may have pushed a new item: the first UNDO_DEPTH items are searched.
---     on_undo_applied: the tagged ends go (a ghost is removed, a built end is marked for deconstruction, as the game's
---     undo does with what was built). on_redo_applied: the game has put the cable (as a ghost) back; the tagged ends
---     take its place again (an end that still waits for its deconstruction is kept instead).
--- What a drag is: on_pre_build says created_by_moving for the build that follows it in the same tick.
--- State: storage.fork_me_cabledrag (lazy): per player the last cable of the current drag (`players`: { last, ghost })
--- and the tick of a dragged pre-build (`moving`); `undo` (nil while nothing waits): a list of { p = player index, tick,
--- s = surface index, type, name, x, y, ends } of the undo actions that get their tag on the next tick.
--- (`ug` of 0.5.11 development builds is dropped.)
--------------------------------------------------------------------------------

local N = require("scripts.fork-me-network")

local M = {}

local CABLE = "me-cable"
local CABLE_ITEM = "fluix-cable"
local UNDERGROUND = "me-underground-cable"
--- the tag of an undo action: the underground ends this script made with it (see the header)
local TAG = "fork_me_cabledrag"
--- how many of the newest undo items are searched for an action that waits for its tag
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

--- the underground pair for the gap between `a` and `b` (two cables or two cable ghosts of one drag), or nil.
--- `inv`: where the underground cables come from and the cables go to (nil: only ghosts can be bridged).
function M.bridge(a, b, inv, spill_at)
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
	local ghost = ag
	if not ghost then
		if not (inv and inv.valid and inv.get_item_count(UNDERGROUND) >= 2) then return nil end
	end
	local quality = a.quality and a.quality.name
	a.destroy{ raise_destroy = true }
	b.destroy{ raise_destroy = true }
	local function make(pos, d)
		local spec = { position = pos, direction = d, force = force, raise_built = true }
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

--- The undo action of player `index` (of `type`, for the entity `name` at `pos` on the surface `surface_index`) gets the
--- underground ends `ends` ({ { x, y, d } }) as its tag on the next tick.
function M.note_undo(index, surface_index, type, name, pos, ends)
	local s = state()
	local q = s.undo
	if not q then
		q = {}
		s.undo = q
	end
	q[#q + 1] = { p = index, tick = game.tick, s = surface_index, type = type, name = name, x = pos.x, y = pos.y, ends = ends }
end

--- the waiting entries `list` of `player`: each one's ends onto its action in the newest undo items
local function tag_actions(player, list)
	local stack = player.undo_redo_stack
	local left = #list
	for item = 1, math.min(stack.get_undo_item_count(), UNDO_DEPTH) do
		for i, action in pairs(stack.get_undo_item(item)) do
			local t = action.target
			if t and t.position and action.surface_index then
				for _, e in ipairs(list) do
					if not e.done and e.type == action.type and e.s == action.surface_index and e.name == t.name
						and e.x == t.position.x and e.y == t.position.y then
						--- (an action may carry ends already: they stay)
						local ends = stack.get_undo_tag(item, i, TAG)
						if type(ends) ~= "table" then ends = {} end
						for _, x in ipairs(e.ends) do ends[#ends + 1] = x end
						stack.set_undo_tag(item, i, TAG, ends)
						e.done = true
						left = left - 1
					end
				end
			end
		end
		if left == 0 then return end
	end
end

--- on_tick: the undo actions of the ticks before get their tags (nothing while nothing waits)
function M.on_tick(tick)
	local s = storage.fork_me_cabledrag
	local q = s and s.undo
	if not q then return end
	local rest, per
	for _, e in ipairs(q) do
		if e.tick >= tick then
			rest = rest or {}
			rest[#rest + 1] = e
		else
			per = per or {}
			per[e.p] = per[e.p] or {}
			per[e.p][#per[e.p] + 1] = e
		end
	end
	s.undo = rest
	for index, list in pairs(per or {}) do
		local player = game.get_player(index)
		--- (the undo stack is the player's: a record this mod cannot read or write must not stop the game)
		if player and player.valid then pcall(tag_actions, player, list) end
	end
end

--- the underground ends (built or ghosts) at the place of the tagged end `e`
local function ends_at(surface, e)
	local out = {}
	for _, x in pairs(surface.find_entities_filtered{ position = { e.x, e.y } }) do
		if x.valid and name_of(x) == UNDERGROUND and x.direction == e.d then out[#out + 1] = x end
	end
	return out
end

--- the tagged ends of the undone or redone `actions`, each with its surface: fn(surface, end)
local function each_end(actions, fn)
	for _, action in pairs(actions or {}) do
		local ends = action.tags and action.tags[TAG]
		local surface = type(ends) == "table" and action.surface_index and game.get_surface(action.surface_index)
		if surface then
			for _, e in pairs(ends) do
				if type(e) == "table" and e.x and e.y and e.d then fn(surface, e) end
			end
		end
	end
end

--- Undo of `actions`: the underground ends made with them go. A ghost is removed; a built end is marked for
--- deconstruction for `force` (without a player: the mark must not become an undo record of its own).
function M.undo_applied(actions, force)
	each_end(actions, function(surface, e)
		for _, x in ipairs(ends_at(surface, e)) do
			if x.type == "entity-ghost" then
				x.destroy{ raise_destroy = true }
			elseif not x.to_be_deconstructed() then
				x.order_deconstruction(force)
			end
		end
	end)
end

--- Redo of `actions`: the underground ends made with them stand again. An end that still waits for its deconstruction is
--- kept; else the ghost of the cable the game has put there makes way for a ghost of the end.
function M.redo_applied(actions, force)
	each_end(actions, function(surface, e)
		local have = false
		for _, x in ipairs(ends_at(surface, e)) do
			if x.type ~= "entity-ghost" and x.to_be_deconstructed() then x.cancel_deconstruction(force) end
			have = true
		end
		for _, x in pairs(surface.find_entities_filtered{ position = { e.x, e.y }, type = "entity-ghost" }) do
			if x.valid and x.ghost_name == CABLE then x.destroy{ raise_destroy = true } end
		end
		if not have then
			surface.create_entity{ name = "entity-ghost", inner_name = UNDERGROUND, position = { e.x, e.y }, direction = e.d,
				force = force, raise_built = true }
		end
	end)
end

--- on_undo_applied / on_redo_applied
function M.on_undo_applied(event)
	local player = game.get_player(event.player_index)
	if player and player.valid then M.undo_applied(event.actions, player.force) end
end
function M.on_redo_applied(event)
	local player = game.get_player(event.player_index)
	if player and player.valid then M.redo_applied(event.actions, player.force) end
end

--- on_pre_build: remember whether the build of this tick is part of a drag
function M.on_pre_build(event)
	if not event.player_index then return end
	state().moving[event.player_index] = event.created_by_moving and game.tick or nil
end

--- on_built_entity of a player (after every module registered the entity: it may be replaced here)
function M.on_built(entity, event)
	if not (event and event.name == defines.events.on_built_entity and event.player_index) then return end
	if not (entity and entity.valid) then return end
	local s = state()
	local pi = event.player_index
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
		local exit, entry = M.bridge(rec.last, entity, inv, player and player.character and player.position)
		if exit then
			--- issue #830: the two cables' undo actions stand for the underground ends from now on
			for _, e in ipairs({ entry, exit }) do
				if e and e.valid then
					local p = e.position
					M.note_undo(pi, e.surface.index, "built-entity", CABLE, p, { { x = p.x, y = p.y, d = e.direction } })
				end
			end
			--- the run goes on behind the exit; the exit cannot be the next entrance
			s.players[pi] = nil
			return
		end
	end
	s.players[pi] = { last = entity, ghost = ghost }
end

N.drag_bridge = M.bridge                 -- (the runtime test calls it through the remote interface)

remote.add_interface("gregtorio-me-cabledrag", {
	--- tests (the harness has no player and so no undo stack): a dragged pre-build and a build of player `index`
	pre_build = function(index, moving) M.on_pre_build{ player_index = index, created_by_moving = moving } end,
	built = function(entity, index)
		M.on_built(entity, { name = defines.events.on_built_entity, player_index = index })
	end,
	--- tests: the undo actions that wait for their tag
	queued = function() return storage.fork_me_cabledrag and storage.fork_me_cabledrag.undo or {} end,
	--- tests: `actions` as undone / redone by a player of `force`
	undo = function(actions, force) M.undo_applied(actions, force) end,
	redo = function(actions, force) M.redo_applied(actions, force) end,
})

return M
