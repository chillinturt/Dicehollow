class_name Follow
## Marching order: a creature can follow another one ("follow": {"cid": leader id, "gap": feet}). Whenever the
## leader walks outside combat, its followers walk after it along its trail and stop `gap` feet behind, and their
## own followers do the same behind them, so a party can set up a column (front, middle, rear) and move it by
## walking the leader. In a fight nobody follows, except party members still outside an Adventure fight.

const GAPS := [5, 10, 15, 20, 30]
const MAX_DEPTH := 12   # longest chain that moves with one walk
const TRIES := 6        # cells along the trail a follower tries before giving up on this walk

## The creature `c` follows, or {} (gone, or not following).
static func leader_of(eng: EngineBase, c: Dictionary) -> Dictionary:
	var f = c.get("follow", null)
	if not f is Dictionary:
		return {}
	return eng.C(str(f.get("cid", "")))

static func gap_of(c: Dictionary) -> int:
	var f = c.get("follow", null)
	return int(f.get("gap", 10)) if f is Dictionary else 0

## The creatures following `c` directly, nearest first (so the closest falls in first and the rest queue behind).
static func followers_of(eng: EngineBase, c: Dictionary) -> Array:
	var out: Array = eng.all_combatants().filter(func(o): return o.id != c.id and str(o.get("follow", {}).get("cid", "")) == str(c.id) and o.has("pos"))
	if c.has("pos"):
		out.sort_custom(func(a, b): return eng.cheb(a.pos, c.pos) < eng.cheb(b.pos, c.pos) or (eng.cheb(a.pos, c.pos) == eng.cheb(b.pos, c.pos) and str(a.id) < str(b.id)))
	return out

## Whether `c` following `leader` would make a loop (the leader already follows `c`, directly or down the line).
static func makes_loop(eng: EngineBase, c: Dictionary, leader: Dictionary) -> bool:
	var at: Dictionary = leader
	for i in 64:
		if at.is_empty():
			return false
		if str(at.id) == str(c.id):
			return true
		at = leader_of(eng, at)
	return true

## Why `c` can't follow `leader`, or "" when it can.
static func problem(eng: EngineBase, c: Dictionary, leader: Dictionary) -> String:
	if c.is_empty() or leader.is_empty():
		return "Nobody to follow."
	if str(c.id) == str(leader.id):
		return "A creature can't follow itself."
	if str(c.get("team", "")) != str(leader.get("team", "")):
		return "%s can only follow its own side." % str(c.name)
	if makes_loop(eng, c, leader):
		return "%s already follows %s (down the line), so that would go round in a circle." % [str(leader.name), str(c.name)]
	return ""

## Set (gap > 0) or clear (leader {} ) what `c` follows. Returns "" or why not.
static func set_follow(eng: EngineBase, c: Dictionary, leader: Dictionary, gap: int) -> String:
	if leader.is_empty():
		if c.has("follow"):
			var was: Dictionary = leader_of(eng, c)
			c.erase("follow")
			eng.log_line("[color=#a59cb5]%s stops following%s.[/color]" % [str(c.name), (" " + str(was.name)) if not was.is_empty() else ""])
		return ""
	var why := problem(eng, c, leader)
	if why != "":
		return why
	gap = clampi(gap - gap % 5, 5, 60)
	c.erase("stay")
	c.follow = {"cid": str(leader.id), "gap": gap}
	eng.log_line("[color=#a59cb5]%s follows %s, %d ft behind.[/color]" % [str(c.name), str(leader.name), gap])
	return ""

## Who can fall in behind `lead` in a column: its side's creatures on the map, nearest first (a rider rather than
## the mount carrying it: moving the rider moves the mount).
static func column_candidates(eng: EngineBase, lead: Dictionary) -> Array:
	var rest: Array = eng.all_combatants().filter(func(o): return o.id != lead.id and o.has("pos") and eng.alive(o) \
		and str(o.get("team", "")) == str(lead.get("team", "")) and not o.get("dead", false) \
		and not (o.has("rider") and not eng.rider_of(o).is_empty()))
	rest.sort_custom(func(a, b): return eng.cheb(a.pos, lead.pos) < eng.cheb(b.pos, lead.pos) or (eng.cheb(a.pos, lead.pos) == eng.cheb(b.pos, lead.pos) and str(a.id) < str(b.id)))
	return rest

## Line the party up behind `lead`: everyone else on its side follows the one before them, in `order`
## (creature ids, front to back) or else nearest first. Earlier follow links of those creatures are replaced.
static func form_column(eng: EngineBase, lead: Dictionary, gap: int, order: Array = []) -> Array:
	var ids: Array = order.duplicate()
	if ids.is_empty():
		for o in column_candidates(eng, lead):
			ids.append(str(o.id))
	lead.erase("follow")
	var prev: Dictionary = lead
	var line: Array = []
	for id in ids:
		var o: Dictionary = eng.C(str(id))
		if o.is_empty() or o.id == lead.id:
			continue
		o.erase("follow")
		o.erase("stay")
		if problem(eng, o, prev) != "":
			continue
		o.follow = {"cid": str(prev.id), "gap": clampi(gap - gap % 5, 5, 60)}
		line.append(str(o.name))
		prev = o
	if not line.is_empty():
		eng.log_line("[color=#a59cb5]Marching order: %s, then %s (%d ft apart).[/color]" % [str(lead.name), ", ".join(line), gap])
	return line

## Whether follower `f` walks after its leader right now.
static func moves_now(eng: CombatEngine, f: Dictionary, leader: Dictionary) -> bool:
	if not f.has("pos") or not eng.alive(f) or int(f.get("hp", 0)) <= 0 or f.get("dead", false) or eng.is_incapacitated(f) or eng.in_rope(f):
		return false
	# Carried by a mount that someone else steers: the mount's business.
	if f.has("mount") and not eng.mount_of(f).is_empty() and eng.steers(f).is_empty():
		return false
	if not eng.s.get("in_combat", false):
		return true
	# A fight on an Adventure map: party members still outside it walk freely, and keep following one another.
	var s: Dictionary = eng.s
	return s.get("fight_only", false) and Adventure.on(s) and not Adventure.in_fight(s, f) and not Adventure.in_fight(s, leader)

## The cells `c` (or the mount carrying it) walked in the move events from index `from` on.
static func walked_since(eng: EngineBase, c: Dictionary, from: int) -> Array:
	var ids: Array = [str(c.id)]
	if c.has("mount") and not eng.mount_of(c).is_empty():
		ids.append(str(eng.mount_of(c).id))
	var out: Array = []
	for i in range(from, eng.events.size()):
		var e: Dictionary = eng.events[i]
		if str(e.get("t", "")) == "move" and str(e.get("cid", "")) in ids:
			var p: Array = e.get("path", [])
			if p.is_empty():
				continue
			if out.is_empty():
				out = p.duplicate()
			else:
				out.append_array(p.slice(1))
	return out

## `leader` has just walked the cells `walked` (its old cell first): its followers walk after it, then theirs.
static func after_move(eng: CombatEngine, leader: Dictionary, walked: Array, depth := 0, moved: Dictionary = {}) -> void:
	if walked.size() < 2 or depth >= MAX_DEPTH:
		return
	moved[str(leader.id)] = true
	for f in followers_of(eng, leader):
		if moved.has(str(f.id)) or not moves_now(eng, f, leader):
			continue
		var from: int = eng.events.size()
		if _catch_up(eng, f, leader, walked):
			moved[str(f.id)] = true
			after_move(eng, f, walked_since(eng, f, from), depth + 1, moved)

# ---------------------------------------------------------------- the party keeps together (default)
# With state.party_follow on (the default on Adventure maps), the party needs no column: whoever a player walks
# outside a fight leads, and the rest of the party that player controls comes along behind, nearest first, each a
# square further back. Creatures in a column set up by hand keep to it; a creature told to stay ("stay": true)
# stays where it is until it is walked or follows someone again.

## Whether the whole party tags along behind whoever walks (state.party_follow; unset = on in Adventure mode).
static func party_on(s: Dictionary) -> bool:
	return bool(s.get("party_follow", Adventure.on(s)))

## Who tags along behind `mover`: its side's creatures that `can` (Callable(o) -> bool, "this player controls
## it") accepts, on the map and able to walk, not in a hand-made column, not staying put; nearest first.
static func tagalongs(eng: EngineBase, mover: Dictionary, can: Callable) -> Array:
	if str(mover.get("team", "")) != "party" or not party_on(eng.s):
		return []
	var out: Array = column_candidates(eng, mover).filter(func(o): return not o.get("stay", false) \
		and not o.has("follow") and followers_of(eng, o).is_empty() and can.call(o))
	return out

## `mover` has just walked `walked` (its old cell first): its column follows (after_move), then the rest of the
## party tags along on the same trail, the k-th one (k from 1) about k squares behind.
static func after_party_move(eng: CombatEngine, mover: Dictionary, walked: Array, can: Callable) -> void:
	if walked.size() < 2:
		return
	var moved := {}
	after_move(eng, mover, walked, 0, moved)
	var k := 0
	for o in tagalongs(eng, mover, can):
		if moved.has(str(o.id)) or not moves_now(eng, o, mover):
			continue
		k += 1
		_catch_up(eng, o, mover, walked, 5 * k)

## Tell `c` to stay where it is (on) or to come along with the party again (off).
static func set_stay(eng: EngineBase, c: Dictionary, on: bool) -> void:
	if on == bool(c.get("stay", false)):
		return
	if on:
		c.stay = true
		c.erase("follow")
		eng.log_line("[color=#a59cb5]%s %s.[/color]" % [str(c.name), "stays put while the others walk on" if str(c.get("kind", "")) == "pc" \
			else "waits here: go as far as you like, it will be here when you come back"])
	else:
		c.erase("stay")
		eng.log_line("[color=#a59cb5]%s comes along with the party again.[/color]" % str(c.name))

## Walk follower `f` to the spot `gap` feet back along the trail: its own way to where the leader set off from,
## then the leader's path. Already that close: it stays put. Returns whether it moved.
static func _catch_up(eng: CombatEngine, f: Dictionary, leader: Dictionary, walked: Array, gap := -1) -> bool:
	var back: int = maxi(1, (gap_of(f) if gap < 0 else gap) / 5)
	var lead_pos: Vector2i = walked[-1]
	if eng.cheb(f.pos, lead_pos) <= back:
		return false
	var trail: Array = [f.pos]
	var start: Vector2i = walked[0]
	if f.pos != start and eng.cheb(f.pos, start) > 1:
		var reach = eng.reachable(f, 9999, start)
		var way: Array = eng.path_to(f, start, reach)
		if not way.is_empty():
			way.pop_back()
			trail.append_array(way)
	var steps: Array = walked if f.pos != start else walked.slice(1)
	for q in steps:
		if trail[-1] != q:
			trail.append(q)
	var tries := 0
	var i: int = trail.size() - 1 - back
	while i >= 1 and tries < TRIES:
		var q: Vector2i = trail[i]
		i -= 1
		if q == f.pos:
			break
		if not eng.creature_at(q, str(f.id)).is_empty():
			continue
		tries += 1
		if eng.move(f, q, true):
			return true
	return false
