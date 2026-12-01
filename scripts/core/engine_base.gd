class_name EngineBase
extends RefCounted
## Battle state, geometry, effects and the core d20 machinery (attacks, saves, damage).
## The state is a plain Dictionary so it can be synced over the network unchanged.

const FLOOR := 0
const WALL := 1
const DIFFICULT := 2
const WATER := 3
const PIT := 4

var s: Dictionary
var events: Array = []

func _init(state: Dictionary = {}) -> void:
	s = state

static func new_state(w: int, h: int) -> Dictionary:
	var cells = PackedByteArray()
	cells.resize(w * h)
	cells.fill(FLOOR)
	# "clock" counts elapsed game time in rounds (6 seconds each); see revivable().
	return {"name": "Untitled", "w": w, "h": h, "cells": cells, "combatants": {}, "order": [], "turn": 0, "round": 0, "clock": 0,
		"in_combat": false, "zones": [], "items": [], "log": [], "next_id": 1, "spawns": [], "theme": "stone",
		"fog": {"mode": "off", "shared": true, "range": 0}, "fog_seen": {},
		# Map dressing (drawn only): per-cell ground material, furniture/props and place-name labels.
		"ground": PackedByteArray(), "props": [], "labels": [],
		# Things to break, pick up or open (MapObjects); "stream": endless-map bookkeeping (MapStream).
		"objects": [], "stream": {}}

# ================================================================ basics

func C(id: String) -> Dictionary:
	return s.combatants.get(id, {})

func all_combatants() -> Array:
	return s.combatants.values()

func alive(c: Dictionary) -> bool:
	return not c.is_empty() and not c.dead and not c.death.dead and not has_cond(c, "banished")

func conscious(c: Dictionary) -> bool:
	return alive(c) and (c.hp > 0 or beyond_death(c)) and not is_incapacitated(c)

## Rage Beyond Death (Zealot 14th): a raging zealot at 0 hit points keeps fighting; it still makes death saves,
## and dies when the rage ends if it is still at 0 hit points with three failures (see CombatEngine).
func beyond_death(c: Dictionary) -> bool:
	return c.get("kind", "") == "pc" and int(c.get("hp", 1)) <= 0 and c.get("features", {}).has("rage_beyond_death") \
		and not c.get("death", {}).get("dead", false) and has_tag(c, "rage")

func new_id(prefix: String) -> String:
	var n: int = s.next_id
	s.next_id = n + 1
	return "%s%d" % [prefix, n]

func log_line(text: String) -> void:
	s.log.append(text)
	if s.log.size() > 300:
		s.log = s.log.slice(s.log.size() - 300)
	events.append({"t": "log", "text": text})

func float_text(cid: String, text: String, color := "#ffffff") -> void:
	events.append({"t": "float", "cid": cid, "text": text, "color": color})

## sound: an Sfx name ("sword", "fire"...). Left empty, the client picks one from kind and color.
func fx(kind: String, from: Vector2i, to: Vector2i, color := "#ffffff", cells: Array = [], sound := "") -> void:
	var e = {"t": "fx", "kind": kind, "from": from, "to": to, "color": color, "cells": cells}
	if sound != "":
		e.sfx = sound
	events.append(e)

## A sound. cid (optional) names the creature it comes from, so the client can add a visual there.
func sfx(sound: String, cid := "") -> void:
	var e = {"t": "sfx", "name": sound}
	if cid != "":
		e.cid = cid
	events.append(e)

## A dice roll that clients may animate in their dice tray (each player chooses whether to see it).
## cid: who rolled; tid: who it was against ("" if no one). dice: [{"s": sides, "v": value, "off": true if dropped}].
## mod: the bonus added to the kept roll; total: the final result; result: "HIT", "MISS", "CRIT", "SUCCESS", "FAIL" or "".
## kind: "d20" (attacks, saves, checks: the client holds the next event briefly so the dice land first) or "damage".
func dice_event(cid: String, label: String, dice: Array, mod: int, total: int, result := "", tid := "", kind := "d20") -> void:
	if dice.is_empty():
		return
	events.append({"t": "dice", "cid": cid, "tid": tid, "label": label, "dice": dice, "mod": mod, "total": total,
		"result": result, "kind": kind})

## Dice-tray dice for a Dice.roll_d20 result: the roll it didn't keep (advantage / disadvantage) is marked "off".
static func d20_faces(rr: Dictionary) -> Array:
	var out: Array = []
	var kept_done := false
	for v in rr.get("rolls", [rr.get("roll", 0)]):
		var keep: bool = not kept_done and int(v) == int(rr.roll)
		if keep:
			kept_done = true
		out.append({"s": 20, "v": int(v), "off": not keep})
	return out

func nm(c: Dictionary) -> String:
	var col = "#8fd0ff" if c.get("team", "") == "party" else "#ff9c8f"
	return "[color=%s]%s[/color]" % [col, c.get("name", "?")]

## Enemies Abound: `a` regards every other creature as an enemy.
func hostile(a: Dictionary, b: Dictionary) -> bool:
	return a.team != b.team or (a.get("id", "") != b.get("id", "") and _sees_all_as_enemies(a))

func _sees_all_as_enemies(c: Dictionary) -> bool:
	for e in c.get("effects", []):
		if e.get("tag", "") == "enemies_abound":
			return true
	return false

func allies_of(c: Dictionary, include_self := true) -> Array:
	return all_combatants().filter(func(o): return alive(o) and o.team == c.team and (include_self or o.id != c.id))

func enemies_of(c: Dictionary) -> Array:
	var all_foes: bool = _sees_all_as_enemies(c)
	return all_combatants().filter(func(o): return alive(o) and (o.team != c.team or (all_foes and o.id != c.id)) and not o.get("hidden", false) and same_space(c, o))

## Sanctuary: `a` must pass a WIS save to target the warded `t` with an attack or a harmful spell.
## Returns true when `a` is turned away. (Attacking or harming an enemy ends the ward; see _break_sanctuary.)
func sanctuary_blocks(a: Dictionary, t: Dictionary) -> bool:
	if a.is_empty() or t.is_empty() or a.get("id", "") == t.get("id", ""):
		return false
	# A charmed creature can't attack its charmer or aim harmful magic at it; Calm Emotions leaves
	# a creature unwilling to harm the caster's side (no save in either case).
	if charm_blocks(a, t):
		log_line("  [color=#aaaaaa]%s can't bring itself to harm %s.[/color]" % [nm(a), nm(t)])
		return true
	if not hostile(a, t):
		return false
	# Among the Dead (Undying warlock 1st): an undead must pass a WIS save against the warlock's spell DC to target
	# them; after a success, or once the warlock harms it, it is immune for 24 hours (the rest of the fight).
	if t.get("features", {}).has("among_the_dead") and str(a.get("type", "")) == "undead" and not str(t.id) in a.get("atd_immune", []):
		log_line("  %s must overcome %s's deathly aura (Among the Dead)." % [nm(a), nm(t)])
		if saving_throw(a, "wis", int(caster_entry(t, "warlock").get("dc", 13)), t, {"magic": true}):
			a.atd_immune = a.get("atd_immune", []) + [str(t.id)]
		else:
			log_line("  [color=#aaaaaa]%s turns away from %s.[/color]" % [nm(a), nm(t)])
			float_text(t.id, "Among the Dead", "#b0e0c0")
			return true
	for e in t.effects:
		if e.get("tag", "") == "sanctuary":
			log_line("  %s must overcome %s's Sanctuary." % [nm(a), nm(t)])
			if saving_throw(a, "wis", int(e.get("dc", 13)), C(e.get("src", "")), {"spell": true}):
				return false
			log_line("  [color=#aaaaaa]%s can't bring itself to harm %s.[/color]" % [nm(a), nm(t)])
			float_text(t.id, "Sanctuary", "#f0e6a0")
			return true
	return false

## Charmed by `t` (or by an ally of `t`, for Calm Emotions' "pacified"): `a` won't harm `t`.
func charm_blocks(a: Dictionary, t: Dictionary) -> bool:
	for e in a.get("effects", []):
		if e.get("cond", "") == "charmed" and e.get("src", "") == t.get("id", "") and not e.get("no_charm_block", false):
			return true
		if e.get("tag", "") == "pacified":
			var src = C(e.get("src", ""))
			if not src.is_empty() and src.team == t.get("team", ""):
				return true
	return false

## Sanctuary: resolve who `a` actually targets when it aims at `t`. If the ward turns it away, it picks
## a new target within `reach` (unwarded, standing foes first; any new pick may be warded too and needs
## its own save). Returns {} if no target is left, so the attack or spell is lost.
func sanctuary_target(a: Dictionary, t: Dictionary, reach: int, exclude: Array = []) -> Dictionary:
	var tried: Array = exclude.duplicate()
	var cur: Dictionary = t
	while not cur.is_empty():
		if not sanctuary_blocks(a, cur):
			return cur
		tried.append(cur.id)
		cur = _sanctuary_new_target(a, reach, tried)
		if not cur.is_empty():
			log_line("  %s turns on %s instead." % [nm(a), nm(cur)])
	log_line("  [color=#aaaaaa]%s finds no other target.[/color]" % nm(a))
	return {}

func _sanctuary_new_target(a: Dictionary, reach: int, tried: Array) -> Dictionary:
	var best: Dictionary = {}
	if reach < 0:
		return best
	var best_k := INF
	for o in enemies_of(a):
		if o.id in tried or o.id == a.id or (reach > 0 and dist(a, o) > reach) or not los(a, o):
			continue
		var k := float(dist(a, o))
		if o.hp <= 0: k += 1000.0
		for e in o.effects:
			if e.get("tag", "") == "sanctuary":
				k += 500.0
		if k < best_k:
			best_k = k
			best = o
	return best

## The warded creature attacked or harmed an enemy: its Sanctuary ends.
func _break_sanctuary(a: Dictionary, t: Dictionary) -> void:
	if a.is_empty() or t.is_empty() or a.get("id", "") == t.get("id", "") or not hostile(a, t):
		return
	if a.get("features", {}).has("among_the_dead") and str(t.get("type", "")) == "undead" and not str(a.id) in t.get("atd_immune", []):
		t.atd_immune = t.get("atd_immune", []) + [str(a.id)]
	for e in a.effects.duplicate():
		if e.get("tag", "") == "sanctuary":
			a.effects.erase(e)
			log_line("  %s's Sanctuary ends." % nm(a))

# ================================================================ grid

func in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < s.w and p.y < s.h

func cell(p: Vector2i) -> int:
	if not in_bounds(p):
		return WALL
	return s.cells[p.y * s.w + p.x]

func set_cell(p: Vector2i, v: int) -> void:
	if in_bounds(p):
		s.cells[p.y * s.w + p.x] = v

func blocks_move(p: Vector2i) -> bool:
	var v = cell(p)
	return v == WALL or v == PIT

func blocks_sight(p: Vector2i) -> bool:
	return cell(p) == WALL

## A creature's swimming speed (a wild-shaped druid uses its beast form's).
func swim_speed(c: Dictionary) -> int:
	if c.is_empty():
		return 0
	var f: Dictionary = c.get("form", {})
	return int(f.get("swim", 0)) if not f.is_empty() else int(c.get("swim", 0))

## No land speed at all (a quipper, a sea horse): it can only move through water, and is only ever placed in it.
func water_only(c: Dictionary) -> bool:
	if c.is_empty():
		return false
	var f: Dictionary = c.get("form", {})
	return bool(f.get("water_only", false)) if not f.is_empty() else bool(c.get("water_only", false))

## Does `c` stand in water (any of its cells)?
func in_water(c: Dictionary) -> bool:
	if not c.has("pos"):
		return false
	for p in occupied_cells(c):
		if cell(p) == WATER:
			return true
	return false

func is_difficult(p: Vector2i, mover: Dictionary = {}) -> bool:
	var v = cell(p)
	# Land's Stride (Land druid 6th): nonmagical difficult terrain costs no extra movement.
	if v == DIFFICULT and mover.get("features", {}).has("lands_stride"):
		pass
	elif v == DIFFICULT or (v == WATER and swim_speed(mover) <= 0):  # a swimmer isn't slowed by water
		return true
	for z in s.zones:
		if z.data.get("difficult", false) and p in z.cells:
			return true
	# Auras that make the ground around their bearer hard going for others (Warding Wind,
	# Investiture of Ice); "enemies_only" spares the bearer's allies.
	for o in all_combatants():
		if not alive(o) or o.get("id", "") == mover.get("id", "") or in_rope(o):
			continue
		for e in o.effects:
			var a: Dictionary = e.get("aura", {})
			if a.is_empty() or not a.get("difficult", false):
				continue
			if a.get("enemies_only", false) and not mover.is_empty() and not hostile(o, mover):
				continue
			for q in occupied_cells(o):
				if cheb(q, p) * 5 <= int(a.get("radius", 10)):
					return true
	return false

## Zones on cell `p` whose data sets `key` (obscure, silence, reveal...).
func zone_flag_at(p: Vector2i, key: String) -> Dictionary:
	for z in s.zones:
		if z.data.get(key, false) and p in z.cells:
			return z
	return {}

## True when any cell `c` occupies lies in a zone with data `key`.
func in_zone_flag(c: Dictionary, key: String) -> bool:
	if c.is_empty() or not c.has("pos"):
		return false
	for p in occupied_cells(c):
		if not zone_flag_at(p, key).is_empty():
			return true
	return false

## Heavily obscured (Darkness, Fog Cloud, Sleet Storm...): `o` can't see `t` if either stands in such
## a zone, unless blindsight (or, for magical darkness, truesight / Devil's Sight) cuts through it.
func obscured_between(o: Dictionary, t: Dictionary) -> bool:
	if not in_zone_flag(o, "obscure") and not in_zone_flag(t, "obscure"):
		return false
	if _has_sense(o, "blindsight"):
		return false
	var dark: bool = false
	for c in [o, t]:
		for p in occupied_cells(c):
			var z = zone_flag_at(p, "obscure")
			if not z.is_empty() and str(z.data.obscure) == "darkness":
				dark = true
	if dark and (_has_sense(o, "truesight") or "devils_sight" in o.get("invocations", [])):
		return false
	return true

## The mount `c` is riding ({} if it isn't riding, or the mount has gone). The link is kept on both sides:
## rider.mount = the mount's id, mount.rider = the rider's id (see "companions & mounts" in CombatEngine).
func mount_of(c: Dictionary) -> Dictionary:
	var mid: String = str(c.get("mount", ""))
	if mid == "":
		return {}
	var m: Dictionary = s.combatants.get(mid, {})
	if m.is_empty() or str(m.get("rider", "")) != str(c.get("id", "")) or m.get("dead", false):
		return {}
	return m

## The creature riding `m` ({} if nobody is).
func rider_of(m: Dictionary) -> Dictionary:
	var rid: String = str(m.get("rider", ""))
	if rid == "":
		return {}
	var r: Dictionary = s.combatants.get(rid, {})
	if r.is_empty() or str(r.get("mount", "")) != str(m.get("id", "")) or r.get("dead", false):
		return {}
	return r

func occupied_cells(c: Dictionary, at = null) -> Array:
	var p: Vector2i = c.pos if at == null else at
	var sz: int = c.get("form", {}).get("sz", c.sz) if not c.get("form", {}).is_empty() else c.sz
	# A rider shares its mount's space (PHB p.198): reach, range and areas are measured from the whole of it.
	# The rider's `pos` is kept on the mount's.
	if c.has("mount"):
		var m: Dictionary = mount_of(c)
		if not m.is_empty():
			sz = maxi(sz, int(m.get("form", {}).get("sz", m.sz)) if not m.get("form", {}).is_empty() else int(m.sz))
	var out: Array = []
	for dx in sz:
		for dy in sz:
			out.append(p + Vector2i(dx, dy))
	return out

func creature_at(p: Vector2i, exclude := "") -> Dictionary:
	for c in all_combatants():
		# Creatures up in a Rope Trick space aren't on the map. A rider is in its mount's space: the mount is
		# the creature standing there.
		if c.id == exclude or not alive(c) or in_rope(c) or (c.has("mount") and not mount_of(c).is_empty()):
			continue
		if p in occupied_cells(c):
			return c
	return {}

func cheb(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))

## Distance in feet between two creatures (closest occupied cells, 5e diagonal = 5 ft).
func dist(a: Dictionary, b: Dictionary) -> int:
	var best = 9999
	for p in occupied_cells(a):
		for q in occupied_cells(b):
			best = mini(best, cheb(p, q))
	return best * 5

func dist_to_cell(a: Dictionary, p: Vector2i) -> int:
	var best = 9999
	for q in occupied_cells(a):
		best = mini(best, cheb(p, q))
	return best * 5

func center_of(c: Dictionary) -> Vector2:
	var sz = occupied_cells(c).size()
	var side = int(sqrt(sz))
	return Vector2(c.pos) + Vector2(side, side) * 0.5

## Line of sight between cell centres; walls block.
func los_cells(a: Vector2i, b: Vector2i) -> bool:
	var pa = Vector2(a) + Vector2(0.5, 0.5)
	var pb = Vector2(b) + Vector2(0.5, 0.5)
	var steps = int(ceil(pa.distance_to(pb) * 3.0))
	for i in range(1, steps):
		var p = pa.lerp(pb, float(i) / steps)
		var cp = Vector2i(floori(p.x), floori(p.y))
		if cp != a and cp != b and blocks_sight(cp):
			return false
	return true

func los(a: Dictionary, b: Dictionary) -> bool:
	if not same_space(a, b):
		return false
	for p in occupied_cells(a):
		for q in occupied_cells(b):
			if los_cells(p, q):
				return true
	return false

## Rope Trick: the id of the caster whose extradimensional space `c` is hiding in, or "" when
## it's out in the world. Nothing passes between the space and the outside: no attacks, no
## spells, no sight lines, no areas, zones or auras. Creatures do: the entrance stays open for
## the spell's duration (see s.ropes and enter_rope / exit_rope in CombatEngine).
func rope_space(c: Dictionary) -> String:
	for e in c.get("effects", []):
		if e.get("tag", "") == "rope_trick":
			return str(e.get("src", "rope"))
		# Other sealed-off spaces work the same way (Maze's demiplane, Otiluke's Resilient Sphere, Blink).
		if str(e.get("pocket", "")) != "":
			return str(e.pocket)
	return ""

func same_space(a: Dictionary, b: Dictionary) -> bool:
	return rope_space(a) == rope_space(b)

## True while `c` is up in a Rope Trick space. Its `pos` is then the rope's cell, but it isn't
## standing there: it takes up no room on the map.
func in_rope(c: Dictionary) -> bool:
	for e in c.get("effects", []):
		if e.get("tag", "") == "rope_trick":
			return true
	return false

## s.ropes holds the open Rope Tricks: {id, src (caster id), team, pos (cell the rope hangs over),
## rounds, name}. One per caster.
func ropes() -> Array:
	if not s.has("ropes"):
		s.ropes = []
	return s.ropes

func rope_of(src_id: String) -> Dictionary:
	for r in ropes():
		if str(r.get("src", "")) == src_id:
			return r
	return {}

## Everyone currently inside the Rope Trick space that `src_id` cast.
func rope_occupants(src_id: String) -> Array:
	return all_combatants().filter(func(o): return in_rope(o) and rope_space(o) == src_id)

# ================================================================ area shapes

func area_cells(origin_c: Dictionary, area: Dictionary, target_cell: Vector2i, from_self: bool) -> Array:
	var shape: String = area.get("shape", "sphere")
	var size_ft = int(area.get("size", 5))
	var out: Array = []
	var origin: Vector2 = center_of(origin_c)
	var tc = Vector2(target_cell) + Vector2(0.5, 0.5)
	match shape:
		"sphere", "cylinder":
			var r = size_ft / 5.0
			for x in range(target_cell.x - int(r) - 1, target_cell.x + int(r) + 2):
				for y in range(target_cell.y - int(r) - 1, target_cell.y + int(r) + 2):
					var p = Vector2i(x, y)
					if in_bounds(p) and (Vector2(p) + Vector2(0.5, 0.5)).distance_to(tc) <= r + 0.01:
						out.append(p)
		"cube", "square":
			var n = maxi(1, size_ft / 5)
			var x0: int
			var y0: int
			if from_self:
				var d = Vector2i(signi(target_cell.x - origin_c.pos.x), signi(target_cell.y - origin_c.pos.y))
				if d == Vector2i.ZERO:
					d = Vector2i(1, 0)
				var sz = int(sqrt(occupied_cells(origin_c).size()))
				x0 = origin_c.pos.x + sz if d.x > 0 else (origin_c.pos.x - n if d.x < 0 else origin_c.pos.x - (n - 1) / 2)
				y0 = origin_c.pos.y + sz if d.y > 0 else (origin_c.pos.y - n if d.y < 0 else origin_c.pos.y - (n - 1) / 2)
			else:
				x0 = target_cell.x - (n - 1) / 2
				y0 = target_cell.y - (n - 1) / 2
			for x in range(x0, x0 + n):
				for y in range(y0, y0 + n):
					if in_bounds(Vector2i(x, y)):
						out.append(Vector2i(x, y))
		"cone":
			var length = size_ft / 5.0
			var dir = (tc - origin).normalized()
			if dir == Vector2.ZERO:
				dir = Vector2.RIGHT
			var half_angle = atan(0.5) + 0.02
			for x in range(int(origin.x - length) - 1, int(origin.x + length) + 2):
				for y in range(int(origin.y - length) - 1, int(origin.y + length) + 2):
					var p = Vector2i(x, y)
					if not in_bounds(p) or p in occupied_cells(origin_c):
						continue
					var v = (Vector2(p) + Vector2(0.5, 0.5)) - origin
					if v.length() <= length + 0.35 and absf(v.angle_to(dir)) <= half_angle + (0.45 / maxf(v.length(), 0.5)):
						out.append(p)
		"line":
			var length2 = size_ft / 5.0
			var width = float(area.get("width", 5)) / 5.0
			var dir2 = (tc - origin).normalized()
			if dir2 == Vector2.ZERO:
				dir2 = Vector2.RIGHT
			var end = origin + dir2 * length2
			for x in range(int(minf(origin.x, end.x)) - 1, int(maxf(origin.x, end.x)) + 2):
				for y in range(int(minf(origin.y, end.y)) - 1, int(maxf(origin.y, end.y)) + 2):
					var p = Vector2i(x, y)
					if not in_bounds(p) or p in occupied_cells(origin_c):
						continue
					var cpt = Vector2(p) + Vector2(0.5, 0.5)
					var closest = Geometry2D.get_closest_point_to_segment(cpt, origin, end)
					if cpt.distance_to(closest) <= width * 0.5 + 0.08:
						out.append(p)
		"wall":
			# A wall centred on the chosen point, running across the caster's line of sight to it
			# (Wall of Fire, Blade Barrier, Tidal Wave). area.width is its thickness (default 5 ft).
			var half_len: float = size_ft / 10.0
			var thick: float = float(area.get("width", 5)) / 5.0
			var los_dir = (tc - origin).normalized()
			if los_dir == Vector2.ZERO:
				los_dir = Vector2.RIGHT
			var along = Vector2(-los_dir.y, los_dir.x)
			var a0 = tc - along * half_len
			var a1 = tc + along * half_len
			var reach_c: int = int(half_len + thick) + 2
			for x in range(target_cell.x - reach_c, target_cell.x + reach_c + 1):
				for y in range(target_cell.y - reach_c, target_cell.y + reach_c + 1):
					var p = Vector2i(x, y)
					if not in_bounds(p):
						continue
					var cpt = Vector2(p) + Vector2(0.5, 0.5)
					var closest = Geometry2D.get_closest_point_to_segment(cpt, a0, a1)
					if cpt.distance_to(closest) <= thick * 0.5 + 0.08:
						out.append(p)
		"emanation", "aura", "radius":
			var r2 = size_ft / 5
			var occ = occupied_cells(origin_c)
			for x in range(origin_c.pos.x - r2, origin_c.pos.x + r2 + int(sqrt(occ.size()))):
				for y in range(origin_c.pos.y - r2, origin_c.pos.y + r2 + int(sqrt(occ.size()))):
					var p = Vector2i(x, y)
					if in_bounds(p) and not p in occ:
						out.append(p)
	# Walls stop areas: drop cells without line of effect from the origin point.
	var src_cell = target_cell if (shape in ["sphere", "cylinder", "wall"] or (shape in ["cube", "square"] and not from_self)) else Vector2i(floori(origin.x), floori(origin.y))
	return out.filter(func(p): return not blocks_sight(p) and los_cells(src_cell, p))

func creatures_in_cells(cells: Array, exclude_id := "") -> Array:
	var out: Array = []
	for c in all_combatants():
		# Areas fill the world, not a Rope Trick space hanging above it.
		if c.id == exclude_id or not alive(c) or rope_space(c) != "":
			continue
		for p in occupied_cells(c):
			if p in cells:
				out.append(c)
				break
	return out

# ================================================================ effects

func effects_named(c: Dictionary, tag: String) -> Array:
	return c.effects.filter(func(e): return e.get("tag", "") == tag)

func has_tag(c: Dictionary, tag: String) -> bool:
	for e in c.effects:
		if e.get("tag", "") == tag:
			return true
	return false

func has_cond(c: Dictionary, cond: String) -> bool:
	if c.is_empty():
		return false
	if cond == "unconscious" and c.get("kind", "") == "pc" and c.hp <= 0 and not c.death.dead and not beyond_death(c):
		return true
	if cond == "prone" and has_cond(c, "unconscious") and c.hp <= 0:
		return true
	# Mindless Rage (Berserker 6th): no charm or fear while raging (effects already on it are suspended).
	if cond in ["charmed", "frightened"] and c.get("features", {}).has("mindless_rage") and has_tag(c, "rage"):
		return false
	# Faerie Fire, Branding Smite, Sickening Radiance: the creature can't benefit from being invisible.
	if cond == "invisible" and (mod_any(c, "no_invisible") or in_zone_flag(c, "reveal")):
		return false
	for e in c.effects:
		if e.get("cond", "") == cond:
			# Aura of Courage / Aura of Devotion: fear or charm already on a creature is suppressed while it
			# stands in the aura of a conscious paladin.
			if cond == "frightened" and _aura_of_courage(c):
				return false
			if cond == "charmed" and _aura_of_devotion(c):
				return false
			return true
	return false

func is_incapacitated(c: Dictionary) -> bool:
	if c.hp <= 0 and c.get("kind", "") == "pc" and not beyond_death(c):
		return true
	for e in c.effects:
		if e.get("cond", "") in ["incapacitated", "paralyzed", "stunned", "unconscious", "petrified", "banished"]:
			return true
	return false

func mod_sum(c: Dictionary, key: String) -> float:
	var t = 0.0
	for e in c.effects:
		var m: Dictionary = e.get("mods", {})
		if m.has(key) and (m[key] is int or m[key] is float):
			t += float(m[key])
	return t

func mod_any(c: Dictionary, key: String) -> bool:
	for e in c.effects:
		if e.get("mods", {}).get(key, false):
			return true
	return false

func mod_list(c: Dictionary, key: String) -> Array:
	var out: Array = []
	for e in c.effects:
		var m: Dictionary = e.get("mods", {})
		if m.has(key):
			out.append(m[key])
	# Purity of Spirit (Oath of Devotion 15th): always under the effects of Protection from Evil and Good.
	if key in PURITY_MODS and c.get("features", {}).has("purity_of_spirit"):
		out.append(PURITY_MODS[key])
	return out

const PFEG_TYPES := ["aberration", "celestial", "elemental", "fey", "fiend", "undead"]
const PURITY_MODS := {"grants_disadvantage_vs": PFEG_TYPES, "cond_immune_vs": {"types": PFEG_TYPES, "conds": ["charmed", "frightened"]}}

func add_effect(t: Dictionary, e: Dictionary) -> Dictionary:
	var cond: String = e.get("cond", "")
	if cond != "" and (cond in t.get("cond_immune", []) or _effect_cond_immune(t, cond)):
		log_line("%s is immune to being %s." % [nm(t), cond])
		return {}
	if cond == "frightened" and _aura_of_courage(t):
		log_line("%s is protected from fear by an Aura of Courage." % nm(t))
		return {}
	if cond == "frightened" and has_tag(t, "heroism"):
		return {}
	if cond == "charmed" and _aura_of_devotion(t):
		log_line("%s is protected from charm by an Aura of Devotion." % nm(t))
		return {}
	# Divine Health (paladin 3rd): immune to disease (Contagion).
	if e.get("disease", false) and (t.get("features", {}).has("divine_health") or t.get("disease_immune", false)):
		log_line("%s is immune to disease." % nm(t))
		return {}
	# Protection from Evil and Good: no charm or fear from the listed creature types.
	if cond != "":
		var from = C(str(e.get("src", "")))
		for v in mod_list(t, "cond_immune_vs"):
			if v is Dictionary and cond in v.get("conds", []) and str(from.get("type", "")) in v.get("types", []):
				log_line("%s is protected from being %s." % [nm(t), cond])
				return {}
	var exh_level: bool = float(e.get("mods", {}).get("exhaustion", 0)) > 0
	if exh_level and "exhaustion" in t.get("cond_immune", []):
		log_line("%s is immune to exhaustion." % nm(t))
		return {}
	# Knocked prone in the saddle, or a mount knocked prone under its rider (PHB p.198): see CombatEngine.
	if cond == "prone" and (t.has("mount") or t.has("rider")) and has_method("_mounted_prone") and not call("_mounted_prone", t):
		return {}
	if not e.has("eid"):
		e.eid = new_id("e")
	if not e.has("mods"):
		e.mods = {}
	# Same named effect from the same source refreshes instead of stacking. Exhaustion levels
	# are one effect each and do stack.
	if not exh_level:
		for old in t.effects.duplicate():
			if old.get("name", "") == e.get("name", "") and old.get("src", "") == e.get("src", "") and e.get("name", "") != "":
				t.effects.erase(old)
	t.effects.append(e)
	if exh_level:
		_apply_exhaustion(t)
	# An incapacitated creature loses concentration (stunned, paralysed, asleep, banished...).
	if cond in ["incapacitated", "paralyzed", "stunned", "unconscious", "petrified", "banished"] and not t.get("conc", {}).is_empty() \
			and not (e.get("src", "") == t.id and e.get("spell", "") == t.conc.get("spell", "")):
		log_line("  %s is incapacitated and loses concentration." % nm(t))
		end_concentration(t, true)
	if e.get("tag", "") == "dominated":
		refresh_teams()
	if cond == "prone":
		float_text(t.id, "Prone", "#e0c060")
	elif cond != "":
		float_text(t.id, cond.capitalize(), "#e0a0ff")
	return e

## Condition immunity granted by an effect (Freedom of Movement: "cond_immune": [...]).
func _effect_cond_immune(t: Dictionary, cond: String) -> bool:
	for v in mod_list(t, "cond_immune"):
		if v is Array and cond in v:
			return true
	return false

func remove_effect(t: Dictionary, eid: String) -> void:
	for e in t.effects.duplicate():
		if e.eid == eid:
			t.effects.erase(e)
			if e.get("form_effect", false):
				end_wild_shape(t)

func remove_effects_where(t: Dictionary, pred: Callable) -> void:
	for e in t.effects.duplicate():
		if pred.call(e):
			t.effects.erase(e)

func end_concentration(c: Dictionary, quiet := false) -> void:
	if c.conc.is_empty():
		return
	var sp: String = c.conc.get("spell", "")
	if not quiet:
		log_line("%s loses concentration on %s." % [nm(c), c.conc.get("name", sp)])
	var held: Dictionary = c.conc
	c.conc = {}
	_on_spell_end(c, sp, held)
	for o in all_combatants():
		for e in o.effects.duplicate():
			if e.get("conc", false) and e.get("src", "") == c.id and e.get("spell", "") == sp:
				o.effects.erase(e)
				if e.get("form_effect", false):
					end_wild_shape(o)
	s.zones = s.zones.filter(func(z): return not (z.get("conc", false) and z.src == c.id and z.spell == sp))
	_end_conc_summons(c, sp)
	refresh_teams()

## Hook for spells that do something when they end (Delayed Blast Fireball detonates). `held` is the
## caster's concentration record at the moment it ended ({} for spells without concentration).
func _on_spell_end(_c: Dictionary, _sp: String, _held: Dictionary) -> void:
	pass

## Dominated creatures fight for whoever dominates them: their team follows the "dominated" effect
## and goes back to their own side when it ends.
func refresh_teams() -> void:
	for o in all_combatants():
		var boss: String = ""
		for e in o.get("effects", []):
			if e.get("tag", "") == "dominated":
				var src = C(str(e.get("src", "")))
				if not src.is_empty() and alive(src):
					boss = src.get("base_team", src.team)
		if boss != "":
			if not o.has("base_team"):
				o.base_team = o.team
			if o.team != boss:
				o.team = boss
				log_line("  %s now fights for the other side." % nm(o))
		elif o.has("base_team"):
			if o.team != o.base_team:
				o.team = o.base_team
				log_line("  %s is no longer dominated." % nm(o))
			o.erase("base_team")

## Creatures a concentration spell keeps in being (Animate Objects) are gone when it ends.
func _end_conc_summons(c: Dictionary, sp: String) -> void:
	for o in all_combatants():
		if o.get("conc_summon", "") == c.id + ":" + sp and not o.dead:
			if o.get("vanishes", false) and has_method("_summon_expires"):
				call("_summon_expires", o)
				continue
			o.dead = true
			drop_held_stones(o)
			log_line("  %s falls lifeless." % nm(o))

# ---------------------------------------------------------------- items on the ground
# s.items holds loose objects lying on the map: {id, kind, pos, name, src, ...}. Magic stones are the
# only kind so far; one carried by a creature is a "magic_stone" effect on it instead (see Magic Stone).

func ground_items() -> Array:
	if not s.has("items"):
		s.items = []
	return s.items

## Magic stones lying in cell `p`.
func stones_at(p: Vector2i) -> Array:
	return ground_items().filter(func(it): return it.get("kind", "") == "magic_stone" and it.pos == p)

## Put one magic stone carried in effect `e` down in cell `p` (the effect loses a use).
func put_stone_down(holder: Dictionary, e: Dictionary, p: Vector2i) -> void:
	ground_items().append({"id": new_id("i"), "kind": "magic_stone", "name": "Magic Stone", "pos": p, "src": e.get("src", ""),
		"spell": e.get("spell", "magic_stone"), "attack": int(e.attack), "dice": str(e.dice), "rounds": int(e.get("rounds", 10))})
	e.uses = int(e.uses) - 1
	if int(e.uses) <= 0:
		holder.effects.erase(e)

## A creature that dies, falls unconscious or stops existing lets go of the stones it carries.
func drop_held_stones(o: Dictionary) -> void:
	for e in o.get("effects", []).duplicate():
		if e.get("tag", "") != "magic_stone":
			continue
		var n: int = int(e.uses)
		for i in n:
			put_stone_down(o, e, o.pos)
		log_line("  %s drops %d magic stone%s." % [nm(o), n, "" if n == 1 else "s"])

## Summons made by one casting of a timed, non-concentration spell (Tiny Servant) end together.
func _end_summon_group(group: String) -> void:
	for o in all_combatants():
		if o.get("summon_group", "") == group and not o.dead:
			# A summoned creature leaves (a Phantom Steed fades under its rider first): CombatEngine.
			if not o.get("servant", false) and has_method("_summon_expires"):
				call("_summon_expires", o)
				continue
			o.dead = true
			drop_held_stones(o)
			log_line("  %s goes still, an ordinary object again." % nm(o))

func start_concentration(c: Dictionary, spell_id: String, name: String) -> void:
	if not c.conc.is_empty():
		end_concentration(c)
	c.conc = {"spell": spell_id, "name": name}

## Tick effect durations at the start/end of `cid`'s turn.
func tick_effects(cid: String, when: String) -> void:
	for o in all_combatants():
		for e in o.effects.duplicate():
			if e.get("tick_cid", "") == cid and e.get("tick_on", "start") == when:
				e.rounds = int(e.get("rounds", 1)) - 1
				if e.rounds <= 0:
					o.effects.erase(e)
					if e.get("form_effect", false):
						end_wild_shape(o)
					if e.get("conc", false) and not e.get("outlived", false):
						var src = C(e.get("src", ""))
						if not src.is_empty() and src.conc.get("spell", "") == e.get("spell", ""):
							_end_conc_summons(src, str(e.get("spell", "")))
							var held: Dictionary = src.conc
							src.conc = {}
							_on_spell_end(src, str(e.get("spell", "")), held)
					if e.get("tag", "") == "dominated":
						refresh_teams()
					# Hurl Through Hell: the creature returns and takes the damage of its trip.
					var oed = e.get("on_end_damage", null)
					if oed is Dictionary and alive(o) and str(o.get("type", "")) != str(oed.get("not_type", "")):
						log_line("%s returns, screaming, from the lower planes." % nm(o))
						apply_damage(o, [{"amount": Dice.roll(str(oed.dice)).total, "type": str(oed.type)}], C(str(e.get("src", ""))), {"magic": true})
					if e.get("summon_group", "") != "":
						_end_summon_group(str(e.summon_group))
					if e.get("name", "") != "":
						log_line("%s: %s ends." % [nm(o), e.name])

func _aura_of_courage(t: Dictionary) -> bool:
	for p in allies_of(t):
		if p.features.has("aura_of_courage") and conscious(p) and dist(p, t) <= (30 if p.class_levels.get("paladin", 0) >= 18 else 10):
			return true
	return false

## Aura of Devotion (Oath of Devotion 7th level): the paladin and friendly creatures within 10 ft
## (30 ft at 18th) can't be charmed while the paladin is conscious.
func _aura_of_devotion(t: Dictionary) -> bool:
	for p in allies_of(t):
		if p.features.has("aura_of_devotion") and conscious(p) and dist(p, t) <= (30 if p.class_levels.get("paladin", 0) >= 18 else 10):
			return true
	return false

func end_wild_shape(c: Dictionary) -> void:
	if c.form.is_empty():
		return
	log_line("%s returns to their normal form." % nm(c))
	c.form = {}
	remove_effects_where(c, func(e): return e.get("tag", "") == "wild_shape")

# ================================================================ derived numbers

func eff_ac(c: Dictionary) -> int:
	var base: int = c.ac
	if not c.form.is_empty():
		base = c.form.ac
	for v in mod_list(c, "set_ac"):
		base = maxi(base, int(v) + (2 if c.get("has_shield", false) else 0))
	var ac: int = base + int(mod_sum(c, "ac")) + cover_bonus(c)
	# Durable Magic (War Magic 10th): +2 AC while concentrating on a spell.
	if c.get("features", {}).has("durable_magic") and not c.get("conc", {}).is_empty():
		ac += 2
	# Barkskin: AC can't be less than the floor, whatever armor is worn.
	for v in mod_list(c, "min_ac"):
		ac = maxi(ac, int(v))
	return ac

func eff_speed(c: Dictionary) -> int:
	var sp: int = c.speed if c.form.is_empty() else c.form.speed
	if not mod_any(c, "no_fly"):
		sp = maxi(sp, int(mod_sum(c, "fly")))  # the Fly spell's flying speed
		# A creature with wings moves at its flying speed (an owl walks 5 ft but flies 60).
		if c.form.is_empty():
			sp = maxi(sp, int(c.get("fly", 0)))
	# In the water a swimmer moves at its swimming speed (an octopus crawls 5 ft but swims 30).
	if swim_speed(c) > 0 and (water_only(c) or in_water(c)):
		sp = maxi(sp, swim_speed(c))
	sp += int(mod_sum(c, "speed"))
	# Carrying too much (Inventory.encumbrance: the variant rule's -10 / -20 ft; over capacity, 5 ft or none).
	var enc: Dictionary = Inventory.encumbrance_of(s, c) if c.form.is_empty() else {}
	sp += int(enc.get("speed", 0))
	if enc.has("max_speed"):
		sp = mini(sp, int(enc.max_speed))
	var mult = 1.0
	for v in mod_list(c, "speed_mult"):
		mult *= float(v)
	for a in _auras_affecting(c):
		if a.aura.has("speed_mult"):
			mult *= float(a.aura.speed_mult)
	sp = int(sp * mult)
	# Power Word Pain: no faster than 10 ft.
	for v in mod_list(c, "max_speed"):
		sp = mini(sp, int(v))
	# Exhaustion (Sickening Radiance): level 2 halves speed, level 5 drops it to 0.
	var exh: int = exhaustion(c)
	if exh >= 5:
		return 0
	if exh >= 2:
		sp = sp / 2
	for cond in ["grappled", "restrained", "paralyzed", "stunned", "unconscious", "petrified"]:
		if has_cond(c, cond):
			return 0
	# Aura of Conquest (Oath of Conquest 7th): a creature frightened of the paladin has speed 0 in its aura.
	for e in c.get("effects", []):
		if e.get("cond", "") != "frightened":
			continue
		var p := C(str(e.get("src", "")))
		if not p.is_empty() and p.get("features", {}).has("aura_of_conquest") and alive(p) and not is_incapacitated(p) \
				and p.has("pos") and dist(p, c) <= paladin_aura(p) and has_cond(c, "frightened"):
			return 0
	return maxi(0, sp)

## A creature's bonus with `skill`: its sheet value, plus proficiency while Knowledge of the Ages grants that skill
## and it isn't proficient already.
func skill_bonus(c: Dictionary, skill: String) -> int:
	var ab: String = str(Data.SKILLS.get(skill, "str"))
	var base: int = int(c.get("skills", {}).get(skill, Data.monster(str(c.get("monster_id", ""))).get("skills", {}).get(skill, ability_mod(c, ab))))
	for e in c.get("effects", []):
		if e.get("tag", "") == "knowledge_of_the_ages" and str(e.get("skill", "")) == skill and base - ability_mod(c, ab) < int(c.get("prof", 2)):
			base += int(c.get("prof", 2))
			break
	# Emissary of Peace (Oath of Redemption): +5 to Persuasion for 10 minutes.
	if skill == "persuasion" and has_tag(c, "emissary_of_peace"):
		base += 5
	if skill == "stealth" and pass_without_trace(c):
		base += 10
	# Hide in Plain Sight (ranger 10th): camouflaged and not moved since.
	if skill == "stealth" and has_tag(c, "camouflage"):
		base += 10
	return base

## Is `c` proficient in `skill`? A character's sheet says (Jack of All Trades and Remarkable Athlete's half
## proficiency don't count); a monster is proficient in the skills its stat block lists.
func skill_proficient(c: Dictionary, skill: String) -> bool:
	if c.get("skill_prof", null) is Array:
		return skill in c.skill_prof
	if c.get("kind", "") == "pc":
		# Creatures made before skill_prof was kept: a sheet bonus at least a full proficiency above the ability.
		return int(c.get("skills", {}).get(skill, 0)) - ability_mod(c, str(Data.SKILLS.get(skill, "str"))) >= int(c.get("prof", 2))
	return Data.monster(str(c.get("monster_id", ""))).get("skills", {}).has(skill)

## Passive score with `skill` (PHB p.175): 10 + the check bonus. Observant adds 5 to passive Perception and
## Investigation. Perception keeps the number worked out when the creature was made (magic items count there).
func passive_score(c: Dictionary, skill: String) -> int:
	var v: int
	if skill == "perception":
		v = int(c.get("passive", 10 + skill_bonus(c, "perception")))
	else:
		v = 10 + skill_bonus(c, skill)
		if skill == "investigation" and "observant" in c.get("feats", []):
			v += 5
	# Disadvantage on the check means -5 to the passive score (PHB p.175): exhaustion, poisoned, frightened.
	if exhaustion(c) >= 1 or has_cond(c, "poisoned") or has_cond(c, "frightened"):
		v -= 5
	return v

## Pass without Trace: `c` is the caster, or a creature on its side within 30 ft of it (+10 to Stealth checks).
func pass_without_trace(c: Dictionary) -> bool:
	for o in all_combatants():
		if not has_tag(o, "pass_without_trace") or not alive(o) or hostile(o, c):
			continue
		if o.id == c.get("id", "") or (o.has("pos") and c.has("pos") and same_space(o, c) and dist(o, c) <= 30):
			return true
	return false

# ---------------------------------------------------------------- Compelled Duel's endings
# The spell ends when its caster attacks another creature, casts a spell at a hostile creature other than the
# target, ends a turn more than 30 ft from the target, or when a creature friendly to the caster damages the
# target (PHB p.224).

## The creature `c` holds in a Compelled Duel ({} when it concentrates on none).
func duel_target(c: Dictionary) -> Dictionary:
	if c.is_empty() or not c.get("conc", null) is Dictionary or str(c.conc.get("spell", "")) != "compelled_duel":
		return {}
	for o in all_combatants():
		for e in o.effects:
			if str(e.get("spell", "")) == "compelled_duel" and str(e.get("src", "")) == c.id:
				return o
	return {}

func end_duel(c: Dictionary, why: String) -> void:
	if duel_target(c).is_empty():
		return
	log_line("  [color=#c8a0ff]%s's Compelled Duel ends: %s.[/color]" % [nm(c), why])
	end_concentration(c, true)

## `c` attacks `t`, or aims a spell at it: the duel ends if `t` is some other hostile creature.
func duel_turns_on(c: Dictionary, t: Dictionary, how: String) -> void:
	var d := duel_target(c)
	if not d.is_empty() and not t.is_empty() and t.get("id", "") != d.id and t.get("id", "") != c.id and hostile(c, t):
		end_duel(c, "%s %s another creature" % [str(c.name), how])

## Advantage from effects on checks with `skill` (Blessing of the Trickster: Stealth).
## Advantage on a plain ability check with `ab` (no skill): Living Legend on Charisma checks.
func check_adv(c: Dictionary, ab: String) -> bool:
	return ab == "cha" and has_tag(c, "living_legend")

## Peerless Athlete: Athletics and Acrobatics. Living Legend: every Charisma check.
## Mind Sharpener (artificer infusion): worn armor or robes let a creature that failed a concentration save use its
## reaction and a charge to succeed instead. True when it did.
func _mind_sharpener(t: Dictionary) -> bool:
	if not t.get("inventory", null) is Array or not can_react(t):
		return false
	for e in t.inventory:
		if str(e.get("infused", "")) == "mind_sharpener" and e.get("eq", false) and int(e.get("charges", 0)) > 0:
			e.charges = int(e.charges) - 1
			use_reaction(t)
			log_line("  %s's Mind Sharpener jolts them back to focus (%d charge%s left)." % [nm(t), int(e.charges), "" if int(e.charges) == 1 else "s"])
			return true
	return false

func skill_adv(c: Dictionary, skill: String) -> bool:
	if skill == "stealth" and has_tag(c, "trickster_blessing"):
		return true
	if skill in ["athletics", "acrobatics"] and has_tag(c, "peerless_athlete"):
		return true
	# Bladesong (Bladesinging 2nd): advantage on Dexterity (Acrobatics) checks.
	if skill == "acrobatics" and has_tag(c, "bladesong"):
		return true
	if skill == "perception" and has_tag(c, "surge_eye"):
		return true
	return str(Data.SKILLS.get(skill, "")) == "cha" and has_tag(c, "living_legend")

## An ability check that missed `dc` by `need`: Emboldening Bond's d4 if it helps (a player decides). Returns the bonus.
## `ctx` replaces the question's text (a called check keeps its DC from the player).
func check_helpers(c: Dictionary, total: int, dc: int, what: String, ctx := "") -> int:
	var need: int = dc - total
	if dc <= 0 or need <= 0 or not _bond_available(c):
		return 0
	if fix_use(c, "emboldening_bond", need <= 4, ctx if ctx != "" else "%s's %s check is %d against DC %d." % [c.name, what, total, dc]):
		_spend_bond(c)
		var b: int = Dice.d(4)
		log_line("  %s adds Emboldening Bond: +%d." % [nm(c), b])
		return b
	return 0

## Map themes that are underground or indoors (dungeon stone, caves, buildings, dwarven halls).
const COVERED_THEMES := ["stone", "cave", "tavern", "dwarfhold"]

## Stormborn (Tempest Domain 17th): a flying speed equal to the walking speed, but not underground or indoors.
func stormborn_flies(c: Dictionary) -> bool:
	return c.get("features", {}).has("stormborn") and c.get("form", {}).is_empty() and not str(s.get("theme", "")) in COVERED_THEMES

## Exhaustion level from effects (each carries mods.exhaustion = 1 per level).
func exhaustion(c: Dictionary) -> int:
	return int(mod_sum(c, "exhaustion"))

## Hit point maximum after exhaustion: level 4 halves it.
func eff_max_hp(c: Dictionary) -> int:
	var mx: int = int(c.max_hp)
	return mx / 2 if exhaustion(c) >= 4 else mx

## Consequences of a new exhaustion level: at 4 the HP maximum halves (current HP drops to fit),
## at 6 the creature dies.
func _apply_exhaustion(t: Dictionary) -> void:
	var lv: int = exhaustion(t)
	log_line("  %s now has %d level%s of exhaustion." % [nm(t), lv, "" if lv == 1 else "s"])
	if lv >= 6 and alive(t):
		if t.get("kind", "") == "pc":
			_kill(t, "exhaustion")
		else:
			t.hp = 0
			t.dead = true
			log_line("  [color=#ff5050]%s dies of exhaustion![/color]" % nm(t))
		return
	if int(t.hp) > eff_max_hp(t):
		t.hp = eff_max_hp(t)

## Remove one level of exhaustion (a long rest, Greater Restoration). Returns true if one was removed.
func remove_exhaustion_level(t: Dictionary) -> bool:
	for i in range(t.effects.size() - 1, -1, -1):
		var e: Dictionary = t.effects[i]
		if float(e.get("mods", {}).get("exhaustion", 0)) > 0:
			t.effects.remove_at(i)
			return true
	return false

func _auras_affecting(t: Dictionary) -> Array:
	var out: Array = []
	for o in all_combatants():
		if not alive(o) or not same_space(o, t):
			continue
		for e in o.effects:
			var a: Dictionary = e.get("aura", {})
			if a.is_empty():
				continue
			# Most auras work on others; a few also on their source (Twilight Sanctuary: "you or a creature").
			if o.id == t.id and not a.get("include_self", false):
				continue
			if a.get("enemies_only", false) and not hostile(o, t):
				continue
			if a.get("allies_only", false) and hostile(o, t):
				continue
			if dist(o, t) <= int(a.get("radius", 10)):
				out.append({"src": o, "aura": a, "effect": e})
	return out

func ability_mod(c: Dictionary, ab: String) -> int:
	if not c.form.is_empty() and ab in ["str", "dex", "con"]:
		return Rules.mod(int(c.form.scores.get(ab, 10)))
	return int(c.mods.get(ab, 0))

func caster_entry(c: Dictionary, class_id: String) -> Dictionary:
	for e in c.casting:
		if e["class"] == class_id:
			return e
	return c.casting[0] if c.casting.size() > 0 else {}

func best_spell_dc(c: Dictionary) -> int:
	var best = 10
	for e in c.casting:
		best = maxi(best, int(e.dc))
	return best

# ================================================================ advantage

## Net advantage for `a` attacking `t`: +1 advantage, -1 disadvantage, 0 straight.
func attack_advantage(a: Dictionary, t: Dictionary, melee: bool, atk: Dictionary = {}) -> int:
	var adv = false
	var dis = false
	var d = dist(a, t)
	if mod_any(a, "advantage_attack"): adv = true
	if mod_any(t, "grants_advantage"): adv = true
	# An unseen attacker has advantage, unless the target sees invisible things (blindsight, truesight).
	if (has_cond(a, "invisible") and not _sees_invisible(t)) or a.get("hidden", false): adv = true
	for cond in ["blinded", "paralyzed", "restrained", "stunned", "unconscious", "petrified"]:
		if has_cond(t, cond): adv = true
	if has_cond(t, "prone"):
		if d <= 5: adv = true
		else: dis = true
	if a.get("toggles", {}).get("reckless", false) and melee: adv = true
	if has_tag(t, "reckless_target"): adv = true
	if has_tag(a, "fighting_spirit"): adv = true
	# Blood Frenzy (quipper): advantage on melee attacks against a creature missing any hit points.
	if melee and a.tags.has("blood_frenzy") and int(t.get("hp", 0)) < int(t.get("max_hp", 0)):
		adv = true
	if a.tags.has("pack_tactics") or a.tags.has("pack_tactics_true"):
		for o in allies_of(a, false):
			if conscious(o) and dist(o, t) <= 5:
				adv = true
				break
	# Grovel, Cower, and Beg (kobold): allies have advantage against enemies within 10 ft that can see the kobold.
	for o in allies_of(a, false):
		if has_tag(o, "grovel") and conscious(o) and dist(o, t) <= 10 and hostile(o, t) and can_see(t, o):
			adv = true
			break
	if melee:
		for o in allies_of(a, false):
			if o.features.has("totem_spirit_wolf") and has_tag(o, "rage") and dist(o, t) <= 5:
				adv = true
	for e in t.effects:
		if e.get("tag", "") in ["vow_of_enmity", "true_strike", "helped", "distracted"] and e.get("src", "") in [a.id, "*"]:
			adv = true
		if e.get("tag", "") in ["helped", "distracted"] and e.get("for_team", "") == a.team:
			adv = true
		# Avenging Angel: attack rolls against a creature frightened by the aura of menace have advantage.
		if e.get("tag", "") == "angel_fear" and has_cond(t, "frightened"):
			adv = true
	if a.features.has("assassinate") and not t.get("acted", false) and s.round <= 1: adv = true
	# Invoke Duplicity (Trickery Domain): advantage when the cleric and its duplicate are both within 5 ft of a
	# target that can see the duplicate.
	if d <= 5 and not has_cond(t, "blinded"):
		for e in a.effects:
			if e.get("tag", "") == "duplicity" and e.get("dups", []).any(func(q): return q is Vector2i and dist_to_cell(t, q) <= 5):
				adv = true
	# Disadvantage.
	if mod_any(a, "disadvantage_attack"): dis = true
	if mod_any(t, "grants_disadvantage") or has_tag(t, "dodge"): dis = true
	# Protection from Evil and Good: only some creature types attack at disadvantage.
	for v in mod_list(t, "grants_disadvantage_vs"):
		if v is Array and str(a.get("type", "")) in v:
			dis = true
	for cond in ["blinded", "frightened", "poisoned", "prone", "restrained"]:
		if has_cond(a, cond): dis = true
	# Feral Senses (ranger 18th): not seeing the target imposes no disadvantage.
	var feral: bool = a.get("features", {}).has("feral_senses")
	if ((has_cond(t, "invisible") and not _sees_invisible(a)) or t.get("hidden", false)) and not feral: dis = true
	# Cloak of Displacement: attacks against the wearer have disadvantage, unless it was hurt since its last
	# turn began, or is incapacitated, restrained or unable to move.
	if t.get("tags", {}).has("displacement") and not t.get("displace_off", false) and not is_incapacitated(t) \
			and not has_cond(t, "restrained") and eff_speed(t) > 0:
		dis = true
	if not melee:
		if not a.get("feats", []).has("crossbow_expert"):
			for o in enemies_of(a):
				if conscious(o) and dist(o, a) <= 5:
					dis = true
					break
		var normal: int = atk.get("range", 0)
		if normal > 0 and d > normal and not a.get("feats", []).has("sharpshooter"): dis = true
	for e in a.effects:
		if e.get("tag", "") in ["ancestral_mark", "guardian_mark", "goaded"] and e.get("src", "") != t.id:
			dis = true
		# Compelled Duel: disadvantage against anyone but the caster.
		if e.get("mods", {}).get("dis_unless_src", false) and e.get("src", "") != t.id:
			dis = true
	# Investiture of Wind: ranged weapon attacks against the creature have disadvantage.
	if not melee and not atk.get("spell_attack", false) and mod_any(t, "grants_disadvantage_ranged"):
		dis = true
	# Exhaustion level 3+: disadvantage on attack rolls.
	if exhaustion(a) >= 3:
		dis = true
	# Armor worn without proficiency: disadvantage on attack rolls that use STR or DEX.
	# Heavily encumbered (variant rule): disadvantage on attack rolls that use STR, DEX or CON.
	if Inventory.encumbrance_of(s, a).get("dis", false) and str(atk.get("ability", "str")) in ["str", "dex", "con"]:
		dis = true
	if a.get("armor_unproficient", false) and not atk.get("spell_attack", false) and str(atk.get("ability", "str")) in ["str", "dex"]:
		dis = true
	# Heavy obscurement: an unseen target is attacked at disadvantage, an unseen attacker gains
	# advantage, so two creatures that can't see each other roll normally.
	if obscured_between(a, t) and not feral:
		dis = true
	if obscured_between(t, a):
		adv = true
	# Darkness is heavily obscured too (PHB p.183): a target the attacker can't see by the light there is
	# attacked at disadvantage, and an attacker the target can't see attacks with advantage. A torch-bearer
	# stands in its own light, so creatures in the dark see it while it can't see them.
	if Lighting.hidden_by_dark(self, a, t) and not feral:
		dis = true
	if Lighting.hidden_by_dark(self, t, a) and conscious(t):
		adv = true
	# Sunlight Sensitivity (drow, kobolds...): disadvantage on attack rolls in direct sunlight.
	if Lighting.sunlit(s) and a.get("tags", {}).has("sunlight_sensitivity"):
		dis = true
	# Entropic Ward's edge: advantage on the warlock's next attack against the creature that missed it.
	for e in a.effects:
		if e.get("tag", "") == "entropic_edge" and e.get("src", "") == t.get("id", ""):
			adv = true
		# Unwavering Mark (Cavalier 3rd): disadvantage attacking anyone but the cavalier while within 5 ft of it.
		if e.get("tag", "") == "unwavering_mark" and e.get("src", "") != t.get("id", ""):
			var cav := C(str(e.get("src", "")))
			if not cav.is_empty() and alive(cav) and not is_incapacitated(cav) and dist(cav, a) <= 5:
				dis = true
	# Totemic Attunement (Bear, 14th): while a bear barbarian rages, its enemies within 5 ft have disadvantage on
	# attacks against anyone else.
	for o in all_combatants():
		if o.id == t.get("id", "") or o.id == a.get("id", "") or not o.get("features", {}).has("totemic_attunement") or not o.features.has("totem_spirit_bear"):
			continue
		if alive(o) and hostile(o, a) and has_tag(o, "rage") and not is_incapacitated(o) and dist(o, a) <= 5:
			dis = true
	# Elusive (rogue 18th): no attack roll has advantage against the rogue unless it is incapacitated.
	if t.get("features", {}).has("elusive") and not is_incapacitated(t):
		adv = false
	if adv and not dis: return 1
	if dis and not adv: return -1
	return 0

func hit_chance(to_hit: int, ac: int, adv: int) -> float:
	var need = clampi(ac - to_hit, 2, 20)
	var p = (21.0 - need) / 20.0
	if adv > 0: p = 1.0 - (1.0 - p) * (1.0 - p)
	elif adv < 0: p = p * p
	return clampf(p, 0.05, 0.95)

func save_chance(c: Dictionary, ability: String, dc: int) -> float:
	var need = dc - int(c.save_bonus.get(ability, 0))
	return clampf((21.0 - need) / 20.0, 0.05, 0.95)

# ================================================================ helpers for reactions

func can_react(c: Dictionary) -> bool:
	# A surprised creature can't take reactions until its first turn has ended (PHB p.189).
	return conscious(c) and c.get("turn", {}).get("reaction", true) and not mod_any(c, "no_reactions") and not c.get("surprised", false)

## True while it is `c`'s own turn in combat.
func is_current(c: Dictionary) -> bool:
	return s.in_combat and not s.order.is_empty() and s.order[clampi(int(s.turn), 0, s.order.size() - 1)] == c.get("id", "")

## Reaction spells (Shield, Hellish Rebuke, ...). A creature that cast a bonus-action spell
## on its own turn can cast nothing but action cantrips for the rest of that turn.
func can_react_spell(c: Dictionary) -> bool:
	if not can_react(c):
		return false
	if mod_any(c, "no_spells") or in_zone_flag(c, "silence"):
		return false
	return not (is_current(c) and c.get("turn", {}).get("cast_bonus", false))

const SIZE_RANK := {"tiny": 0, "small": 1, "medium": 2, "large": 3, "huge": 4, "gargantuan": 5}

## Size category as a number (tiny 0 ... gargantuan 5).
func size_rank(c: Dictionary) -> int:
	if not c.get("form", {}).is_empty() and c.form.has("size"):
		return int(SIZE_RANK.get(str(c.form.size), 2))
	if c.has("size"):
		return int(SIZE_RANK.get(str(c.size), 2))
	var sz: int = int(c.get("sz", 1))
	return 2 if sz <= 1 else mini(5, sz + 1)

func _has_sense(c: Dictionary, sense: String) -> bool:
	return str(c.get("senses", "")).to_lower().contains(sense)

## Whether `o` perceives invisible creatures (blindsight or truesight; a blinded creature only by blindsight).
func _sees_invisible(o: Dictionary) -> bool:
	if has_cond(o, "blinded"):
		return _has_sense(o, "blindsight")
	# See Invisibility (the spell) works like truesight for this.
	return _has_sense(o, "blindsight") or _has_sense(o, "truesight") or mod_any(o, "see_invisible")

## Whether `o` can see `t` (blindness, invisibility, hiding; blindsight and truesight help).
func can_see(o: Dictionary, t: Dictionary) -> bool:
	if has_cond(o, "blinded") and not _has_sense(o, "blindsight"):
		return false
	if has_cond(t, "invisible") and not _sees_invisible(o):
		return false
	if obscured_between(o, t):
		return false
	# Darkness (or dim light beyond what darkvision reaches): see Lighting.
	if Lighting.hidden_by_dark(self, o, t):
		return false
	if t.get("hidden", false) and hostile(o, t):
		return false
	return true

## Outside a fight nobody counts rounds: every reaction is back by the next thing that happens (a second fall,
## a trap a minute later). The Session calls this before each request while no fight is on; in a fight a
## reaction returns at the start of the creature's turn.
func refresh_reactions() -> void:
	if s.get("in_combat", false):
		return
	for c in all_combatants():
		if c.get("turn", null) is Dictionary and c.turn.has("reaction"):
			c.turn.reaction = true

func use_reaction(c: Dictionary) -> void:
	if not c.has("turn") or c.turn.is_empty():
		c.turn = {"reaction": true}
	c.turn.reaction = false

func res_left(c: Dictionary, id: String) -> int:
	return int(c.resources.get(id, {}).get("cur", 0))

func spend_res(c: Dictionary, id: String, n := 1) -> bool:
	if res_left(c, id) < n:
		return false
	c.resources[id].cur = res_left(c, id) - n
	return true

func knows_spell(c: Dictionary, sid: String) -> bool:
	for e in c.casting:
		if sid in e.get("spells", []) or sid in e.get("at_will", []):
			return true
	return false

## True when `c` has a class that prepares its spells each day (cleric, druid, paladin, artificer, wizard) and
## has spells to prepare: its list can change after a long rest.
func prepares_spells(c: Dictionary) -> bool:
	for e in c.get("casting", []):
		var k = e.get("counts", {})
		if k is Dictionary and not k.is_empty() and str(k.get("prepare", "known")) != "known" and int(k.get("spells", 0)) > 0:
			return true
	return false

## Lowest available slot level >= lv (0 if none). Includes pact slots.
func lowest_slot(c: Dictionary, lv: int) -> int:
	for i in range(maxi(lv, 1) - 1, c.slots_max.size()):
		if int(c.slots_max[i]) - int(c.slots_used[i]) > 0:
			return i + 1
	if c.pact_max - c.pact_used > 0 and c.pact_level >= lv:
		return c.pact_level
	return 0

func spend_slot(c: Dictionary, lv: int) -> bool:
	if lv <= 0:
		return true
	if lv - 1 < c.slots_max.size() and int(c.slots_max[lv - 1]) - int(c.slots_used[lv - 1]) > 0:
		c.slots_used[lv - 1] = int(c.slots_used[lv - 1]) + 1
		return true
	if c.pact_level == lv and c.pact_max - c.pact_used > 0:
		c.pact_used += 1
		return true
	return false

func slots_free(c: Dictionary, lv: int) -> int:
	var n = 0
	if lv - 1 < c.slots_max.size() and lv >= 1:
		n += int(c.slots_max[lv - 1]) - int(c.slots_used[lv - 1])
	if c.pact_level == lv:
		n += c.pact_max - c.pact_used
	return n

# ================================================================ roll-fixing choices

## Abilities a player decides to use after seeing a roll. In 5e the choice is theirs, so a player's
## character asks first; a player can switch any of them to "automatic" (c.toggles.auto_fix[id]).
## Monsters, characters the AI plays and unconscious ones always use the automatic rules below, which
## only spend an ability when it turns the roll around.
const FIX_NAMES := {
	"lucky": "Lucky", "indomitable": "Indomitable", "bardic_inspiration": "Bardic Inspiration",
	"emboldening_bond": "Emboldening Bond", "flash_of_genius": "Flash of Genius", "guided_strike": "Guided Strike",
	"favored_by_the_gods": "Favored by the Gods", "precision": "Precision Attack",
	"war_gods_blessing": "War God's Blessing", "sentinel_at_deaths_door": "Sentinel at Death's Door",
	"protective_bond": "Protective Bond", "destructive_wrath": "Destructive Wrath",
	"relentless_avenger": "Relentless Avenger", "soul_of_vengeance": "Soul of Vengeance", "aura_of_the_guardian": "Aura of the Guardian",
	"rebuke_the_violent": "Rebuke the Violent", "glorious_defense": "Glorious Defense", "inspiring_smite": "Inspiring Smite",
	"living_legend": "Living Legend",
	"fanatical_focus": "Fanatical Focus", "diamond_soul": "Diamond Soul", "dark_ones_own_luck": "Dark One's Own Luck",
	"stroke_of_luck": "Stroke of Luck", "master_duelist": "Master Duelist", "bend_luck": "Bend Luck", "cosmic_omen": "Cosmic Omen",
	"portent": "Portent", "illusory_self": "Illusory Self", "entropic_ward": "Entropic Ward", "misty_escape": "Misty Escape",
	"song_of_defense": "Song of Defense", "spirit_shield": "Spirit Shield", "warding_maneuver": "Warding Maneuver",
	"protective_field": "Protective Field", "shadowy_dodge": "Shadowy Dodge", "spectral_defense": "Spectral Defense",
	"armor_of_hexes": "Armor of Hexes", "restore_balance": "Restore Balance", "projected_ward": "Projected Ward",
	"combat_inspiration": "Combat Inspiration", "retaliation": "Retaliation", "storms_fury": "Storm's Fury",
	"swarming_dispersal": "Swarming Dispersal", "favored_foe": "Favored Foe", "magical_inspiration": "Magical Inspiration",
	"shield": "Shield", "absorb_elements": "Absorb Elements", "silvery_barbs": "Silvery Barbs", "counterspell": "Counterspell",
	"feather_fall": "Feather Fall", "hellish_rebuke": "Hellish Rebuke", "temporal_shunt": "Temporal Shunt",
	"guidance": "Guidance",
}

## Reaction spells that ask first, and the lowest slot each needs. A character's own slot and reaction are
## theirs to spend, so these go through the same questions as Lucky.
const FIX_SPELLS := {"shield": 1, "absorb_elements": 1, "silvery_barbs": 1, "counterspell": 3, "feather_fall": 1,
	"hellish_rebuke": 1, "temporal_shunt": 5}

## When the newer roll-fixing abilities are ready: the feature `feat` (or resource `res`, `n` uses), the reaction
## (`react`), an effect tag (`tag`). Abilities with more to check are in fix_ready's match.
const FIX_RULES := {
	"fanatical_focus": {"feat": "fanatical_focus", "tag": "rage"}, "diamond_soul": {"feat": "diamond_soul", "res": "ki"},
	"dark_ones_own_luck": {"res": "dark_ones_own_luck"}, "stroke_of_luck": {"res": "stroke_of_luck"},
	"master_duelist": {"res": "master_duelist"}, "bend_luck": {"feat": "bend_luck", "res": "sorcery_points", "n": 2, "react": true},
	"cosmic_omen": {"res": "cosmic_omen", "react": true}, "portent": {"feat": "portent"},
	"illusory_self": {"res": "illusory_self", "react": true}, "entropic_ward": {"res": "entropic_ward", "react": true},
	"misty_escape": {"res": "misty_escape", "react": true}, "song_of_defense": {"feat": "song_of_defense", "tag": "bladesong", "react": true},
	"spirit_shield": {"feat": "spirit_shield", "tag": "rage", "react": true}, "warding_maneuver": {"res": "warding_maneuver", "react": true},
	"protective_field": {"feat": "psionic_power", "res": "psi_dice", "react": true}, "shadowy_dodge": {"feat": "shadowy_dodge", "react": true},
	"spectral_defense": {"feat": "spectral_defense", "react": true}, "armor_of_hexes": {"feat": "armor_of_hexes", "react": true},
	"restore_balance": {"res": "restore_balance", "react": true}, "projected_ward": {"feat": "projected_ward", "react": true},
	"combat_inspiration": {"tag": "bardic_inspiration"}, "retaliation": {"feat": "retaliation", "react": true},
	"storms_fury": {"feat": "storms_fury", "react": true}, "swarming_dispersal": {"res": "swarming_dispersal", "react": true},
	"favored_foe": {"feat": "favored_foe", "res": "favored_foe"},
}

## The Session turns this on while it resolves a request, so questions can be asked. Off (the default),
## every roll-fixing ability is automatic, which is what the AI, the tests and scripted fights want.
var fix_ask := false
## Answers already given to this request's questions, in the order they were asked. The Session rolls the
## request back when a question has no answer yet and runs it again with the answer added; the dice are
## the same each time, so the question comes back in the same place.
var fix_answers: Array = []
var fix_n := 0
## The first question that had no answer: {cid, key, title, detail, answers}. Once set, the rest of this
## run is a throwaway (every later question just gets "no").
var fix_wait: Dictionary = {}
## "Stop asking" given as an answer during this request: {"<cid>|<ability>": number of answers given by then}.
## From that answer on the ability counts as switched off, so the replay asks the same questions up to it and
## none about that ability after it. The Session then saves the setting.
var fix_mutes: Dictionary = {}

## A character's setting for one ask-first ability: "ask" (the default), "auto" (the game decides, as it does
## for monsters) or "never" (switched off: no question and no use). Kept in c.toggles.auto_fix[id] as
## false / true / "never".
static func fix_mode(c: Dictionary, id: String) -> String:
	var v = c.get("toggles", {}).get("auto_fix", {}).get(id, false)
	if v is String:
		return v if v in ["auto", "never"] else "ask"
	return "auto" if bool(v) else "ask"

## The value to keep in c.toggles.auto_fix for `mode`.
static func fix_mode_value(mode: String) -> Variant:
	if mode == "never":
		return "never"
	return mode == "auto"

## True when a player's character has `id` switched off.
func fix_never(c: Dictionary, id: String) -> bool:
	return c.get("kind", "") == "pc" and fix_mode(c, id) == "never"

## The ids of the roll-fixing abilities `c` can have (the setting menu lists them).
static func fix_owned(c: Dictionary) -> Array:
	var out: Array = []
	var res: Dictionary = c.get("resources", {})
	var feats: Dictionary = c.get("features", {})
	for sid in FIX_SPELLS:
		for e in c.get("casting", []):
			if sid in e.get("spells", []) or sid in e.get("at_will", []):
				out.append(sid)
				break
	if res.has("lucky"): out.append("lucky")
	if res.has("indomitable"): out.append("indomitable")
	if res.has("flash_of_genius"): out.append("flash_of_genius")
	if feats.has("guided_strike"): out.append("guided_strike")
	if res.has("favored_by_the_gods"): out.append("favored_by_the_gods")
	if "precision" in c.get("maneuvers", []): out.append("precision")
	if feats.has("war_gods_blessing"): out.append("war_gods_blessing")
	if res.has("sentinel_at_deaths_door"): out.append("sentinel_at_deaths_door")
	if feats.has("destructive_wrath"): out.append("destructive_wrath")
	for pid in ["relentless_avenger", "soul_of_vengeance", "aura_of_the_guardian", "rebuke_the_violent", "glorious_defense", "inspiring_smite", "living_legend"]:
		if feats.has(pid): out.append(pid)
	for fid in FIX_RULES:
		var fr: Dictionary = FIX_RULES[fid]
		if (fr.has("feat") and feats.has(fr.feat)) or (not fr.has("feat") and fr.has("res") and res.has(fr.res)):
			out.append(fid)
	# Anyone can be handed these by an ally.
	out.append("bardic_inspiration")
	out.append("magical_inspiration")
	out.append("emboldening_bond")
	out.append("protective_bond")
	out.append("guidance")
	return out

## Does `c` have this ability ready to use right now?
func fix_ready(c: Dictionary, id: String) -> bool:
	match id:
		"lucky", "indomitable", "flash_of_genius", "favored_by_the_gods":
			return res_left(c, id) > 0
		"guided_strike":
			return c.features.has("guided_strike") and res_left(c, "channel_divinity") > 0
		"war_gods_blessing":
			return c.features.has("war_gods_blessing") and res_left(c, "channel_divinity") > 0 and can_react(c)
		"destructive_wrath":
			return c.features.has("destructive_wrath") and res_left(c, "channel_divinity") > 0
		"sentinel_at_deaths_door":
			return res_left(c, "sentinel_at_deaths_door") > 0 and can_react(c)
		"protective_bond":
			return has_tag(c, "bonded") and _bond_src(c).features.has("protective_bond") and can_react(c)
		"precision":
			return "precision" in c.get("maneuvers", []) and res_left(c, "superiority") > 0
		"bardic_inspiration":
			return has_tag(c, "bardic_inspiration")
		"guidance":
			return has_tag(c, "guidance")
		"emboldening_bond":
			return _bond_available(c)
		"relentless_avenger", "soul_of_vengeance", "aura_of_the_guardian":
			return c.features.has(id) and can_react(c)
		"rebuke_the_violent":
			return c.features.has(id) and can_react(c) and res_left(c, "channel_divinity") > 0
		"glorious_defense":
			return c.features.has(id) and can_react(c) and res_left(c, "glorious_defense") > 0
		"inspiring_smite":
			return c.features.has(id) and res_left(c, "channel_divinity") > 0
		"living_legend":
			return has_tag(c, "living_legend")
		"fanatical_focus":
			return c.features.has(id) and has_tag(c, "rage") and not c.get("ff_used", false)
		"projected_ward":
			return c.features.has(id) and can_react(c) and int(c.get("ward", 0)) > 0
		"combat_inspiration":
			return c.effects.any(func(e): return e.get("tag", "") == "bardic_inspiration" and e.get("valor", false))
		"song_of_defense":
			return c.features.has(id) and has_tag(c, "bladesong") and can_react(c) and lowest_slot(c, 1) > 0
		"portent":
			return c.features.has(id) and not c.get("portent", []).is_empty()
	if FIX_SPELLS.has(id):
		return knows_spell(c, id) and can_react_spell(c) and c.get("form", {}).is_empty() and (lowest_slot(c, int(FIX_SPELLS[id])) > 0 or (id == "hellish_rebuke" and res_left(c, "innate_hellish_rebuke") > 0))
	var fr: Dictionary = FIX_RULES.get(id, {})
	if fr.is_empty():
		return false
	if fr.has("feat") and not c.get("features", {}).has(fr.feat):
		return false
	if fr.has("res") and res_left(c, fr.res) < int(fr.get("n", 1)):
		return false
	if fr.has("tag") and not has_tag(c, fr.tag):
		return false
	if fr.get("react", false) and not can_react(c):
		return false
	return true

## True when `c` is a player's character who gets asked before `id` is used.
func fix_manual(c: Dictionary, id: String) -> bool:
	return fix_ask and c.get("kind", "") == "pc" and not c.get("ai", false) and conscious(c) and fix_mode(c, id) == "ask"

## Is there any player's character who might be asked something? (The Session only keeps a snapshot to
## roll back to when this is true.)
func fix_any_manual() -> bool:
	for c in all_combatants():
		if c.get("kind", "") != "pc" or c.get("ai", false) or not conscious(c):
			continue
		for id in FIX_NAMES:
			if fix_mode(c, id) == "ask" and fix_ready(c, id):
				return true
	return false

## Should `c` use `id` now? For an automatic user that is `auto_rule` (the old behaviour: use it when it
## turns the roll around). For a player's character it is their answer, asked with `detail` as context.
## A character with the ability switched off never uses it.
func fix_use(c: Dictionary, id: String, auto_rule: bool, detail: String) -> bool:
	if fix_never(c, id):
		return false
	if not fix_manual(c, id):
		return auto_rule
	if _fix_muted(c, id):
		return false
	if fix_n < fix_answers.size():
		fix_n += 1
		var a = fix_answers[fix_n - 1]
		return a != 0 if (a is int or a is float) else bool(a)
	if fix_wait.is_empty():
		fix_wait = {"cid": c.id, "key": id, "answers": fix_answers.duplicate(),
			"title": "%s: use %s?" % [c.name, FIX_NAMES[id]], "detail": detail}
	return false

## Like fix_use for a choice among several ways to use `id` (Counterspell: which slot). `options` is
## [[label, value], ...] with whole numbers above 0; the answer is one of those values, or 0 for "no". An
## automatic user gets `auto_value`.
func fix_pick(c: Dictionary, id: String, options: Array, auto_value: int, detail: String) -> int:
	if fix_never(c, id) or options.is_empty():
		return 0
	if not fix_manual(c, id):
		return auto_value
	if _fix_muted(c, id):
		return 0
	if fix_n < fix_answers.size():
		fix_n += 1
		var a = fix_answers[fix_n - 1]
		var v: int = int(a) if (a is int or a is float) else (int(options[0][1]) if bool(a) else 0)
		return v if options.any(func(o): return int(o[1]) == v) else 0
	if fix_wait.is_empty():
		fix_wait = {"cid": c.id, "key": id, "answers": fix_answers.duplicate(),
			"title": "%s: use %s?" % [c.name, FIX_NAMES[id]], "detail": detail, "options": options.duplicate(true)}
	return 0

func _fix_muted(c: Dictionary, id: String) -> bool:
	var mk := "%s|%s" % [str(c.id), id]
	return fix_mutes.has(mk) and fix_n >= int(fix_mutes[mk])

## The result of using a roll-fixing ability: an automatic user always stops there (as before); a player's
## character stops only if the roll now succeeds and otherwise may try another ability.
## Returns {} to carry on.
func _fix_result(c: Dictionary, id: String, ok: bool, notes: PackedStringArray, out: Dictionary) -> Dictionary:
	if ok or not fix_manual(c, id):
		out.note = ", ".join(notes)
		return out
	return {}

# ================================================================ saving throws

## The ability `t` picks to save with when it gets the choice (Nature's Wrath: STR or DEX): the higher bonus,
## counting the disadvantage a restrained creature has on DEX saves as -5.
func best_save(t: Dictionary, abilities: Array) -> String:
	var best: String = str(abilities[0])
	var bv := -999
	for ab in abilities:
		var v: int = int(t.get("save_bonus", {}).get(ab, ability_mod(t, ab)))
		if ab == "dex" and has_cond(t, "restrained"):
			v -= 5
		if v > bv:
			bv = v
			best = str(ab)
	return best

## Returns true on success. src may be {} for environmental effects.
func saving_throw(t: Dictionary, ability: String, dc: int, src: Dictionary, opts := {}) -> bool:
	var spell: bool = opts.get("spell", false)
	var magic: bool = spell or opts.get("magic", false)
	if ability in ["str", "dex"]:
		for cond in ["paralyzed", "stunned", "unconscious", "petrified"]:
			if has_cond(t, cond):
				log_line("  %s automatically fails the %s save (%s)." % [nm(t), ability.to_upper(), cond])
				return _legendary_or_fail(t)
	var adv = false
	var dis = false
	if t.tags.has("magic_resistance") and magic: adv = true
	if t.tags.has("gnome_cunning") and magic and ability in ["int", "wis", "cha"]: adv = true
	if ability == "dex" and t.features.has("danger_sense") and not has_cond(t, "blinded"): adv = true
	if ability == "str" and has_tag(t, "rage"): adv = true
	if ability == "dex" and has_tag(t, "dodge"): adv = true
	if ability == "dex" and has_cond(t, "restrained"): dis = true
	var cc: String = opts.get("cond", "")
	if cc == "charmed" and t.tags.has("fey_ancestry"): adv = true
	if cc == "frightened" and t.tags.has("brave"): adv = true
	# Among the Dead (Undying warlock 1st): advantage on saves against disease.
	if opts.get("disease", false) and t.get("features", {}).has("among_the_dead"): adv = true
	# Steel Will (Hunter 7th), Psychic Defenses (Aberrant Mind 6th): advantage against fear (and charm).
	if cc == "frightened" and str(t.get("choices", {}).get("defensive_tactics", "")) == "steel_will" and t.get("features", {}).has("defensive_tactics"): adv = true
	if cc in ["charmed", "frightened"] and t.get("features", {}).has("psychic_defenses"): adv = true
	# Spell Resistance (Abjuration 14th): advantage on saves against spells.
	if spell and t.get("features", {}).has("spell_resistance"): adv = true
	# Countercharm (bard 6th): advantage on saves against being frightened or charmed.
	if cc in ["charmed", "frightened"] and has_tag(t, "countercharm"): adv = true
	if (cc == "poisoned" or opts.get("dmg_type", "") == "poison") and t.tags.has("dwarven_resilience"): adv = true
	if opts.get("concentration", false) and (t.get("feats", []).has("war_caster") or "eldritch_mind" in t.get("invocations", [])): adv = true
	if opts.get("heightened", false) or opts.get("dis", false): dis = true
	# The roll box's advantage / disadvantage switch (Session._group_roll).
	if int(opts.get("adv", 0)) > 0: adv = true
	if int(opts.get("adv", 0)) < 0: dis = true
	# Holy Nimbus (Oath of Devotion 20th): advantage on saves against spells cast by fiends and undead.
	if spell and has_tag(t, "holy_nimbus") and str(src.get("type", "")) in ["fiend", "undead"]: adv = true
	# Elder Champion (Oath of the Ancients 20th): enemies within 10 ft save at disadvantage against the paladin's
	# spells and Channel Divinity options.
	if not src.is_empty() and src.has("pos") and has_tag(src, "elder_champion") and hostile(src, t) and dist(src, t) <= 10 \
			and (opts.get("cd", false) or (spell and str(src.get("casting_class", "")) == "paladin")):
		dis = true
	# Armor or a shield worn without proficiency: disadvantage on STR and DEX saves.
	if ability in ["str", "dex"] and t.get("armor_unproficient", false): dis = true
	if ability in ["str", "dex", "con"] and Inventory.encumbrance_of(s, t).get("dis", false): dis = true
	# Antitoxin: advantage on saves against poison.
	if (cc == "poisoned" or opts.get("dmg_type", "") == "poison") and mod_any(t, "poison_save_adv"): adv = true
	# Effects granting advantage on some saves (Beacon of Hope: WIS; Circle of Power: against spells).
	for v in mod_list(t, "save_adv"):
		if v is Array and ability in v:
			adv = true
	if spell and mod_any(t, "save_adv_spell"): adv = true
	# Disadvantage on some saves (Power Word Pain, Reduce, Blinding Sickness); exhaustion 3+ on all.
	for v in mod_list(t, "save_dis"):
		if v is Array and ability in v:
			dis = true
	if exhaustion(t) >= 3: dis = true
	# Wild Magic Surge: the next spell the sorcerer casts that calls for a save is resisted at disadvantage.
	if spell and not src.is_empty() and src.has("effects") and has_tag(src, "surge_save_dis"): dis = true
	# Corona of Light: enemies of the cleric in its bright light save at disadvantage against spells dealing fire or radiant.
	if spell and str(opts.get("dmg_type", "")) in ["fire", "radiant"] and _in_corona(t):
		dis = true
	# Silvery Barbs' gift: advantage on the next roll.
	for e in t.effects:
		if e.get("one_roll", false):
			adv = true
	remove_effects_where(t, func(e): return e.get("one_roll", false))
	if spend_inspiration(t, "%s save" % ability.to_upper()):
		adv = true
	var a = 1 if adv and not dis else (-1 if dis and not adv else 0)
	var bonus = int(t.save_bonus.get(ability, 0))
	if not t.form.is_empty() and ability in ["str", "dex", "con"]:
		bonus = ability_mod(t, ability)
	bonus += _aura_of_protection(t)
	# Durable Magic (War Magic 10th): +2 to saves while concentrating on a spell.
	if t.get("features", {}).has("durable_magic") and not t.get("conc", {}).is_empty():
		bonus += 2
	# Cover (the DM's half or three-quarters, Twilight Shroud): +2 or +5 to DEX saves.
	# Walls between the effect's point of origin and the creature (opts.cover_from, a point in squares) count too.
	if ability == "dex":
		bonus += cover_bonus(t)
		if opts.get("cover_from", null) is Vector2:
			bonus += maxi(0, wall_cover_from(opts.cover_from, t) - cover_bonus(t))
		elif opts.get("cover_by", null) is Dictionary:
			bonus += maxi(0, wall_cover(opts.cover_by, t) - cover_bonus(t))
	if opts.get("concentration", false) and has_tag(t, "bladesong"):
		bonus += maxi(1, int(t.mods.int))
	# The roll box's flat modifier (a DM ruling: +2 for a good idea, -2 for a slippery ledge).
	bonus += int(opts.get("mod", 0))
	var extra = ""
	for dexp in mod_list(t, "save_dice"):
		var r: int = Dice.roll(str(dexp)).total
		bonus += r
		extra += " +%d" % r
	for dexp in mod_list(t, "save_penalty_dice"):
		var r: int = Dice.roll(str(dexp)).total
		bonus -= r
		extra += " -%d" % r
	# One-shot save modifiers (Resistance cantrip, Mind Sliver).
	remove_effects_where(t, func(e): return e.get("one_save", false))
	var rr = Dice.roll_d20(a, t.tags.has("halfling_lucky"))
	# Portent (Divination 2nd): a diviner who can see the creature swaps the d20 for a foretelling roll.
	var pv: int = _portent_roll(t, ability, dc, bonus, src)
	if pv > 0:
		rr = {"roll": pv, "rolls": [pv]}
	# Starry Form, Dragon (Stars 2nd): a d20 of 9 or lower counts as 10 on a save to keep concentration.
	if opts.get("concentration", false) and has_tag(t, "starry_dragon") and int(rr.roll) < 10:
		rr = {"roll": 10, "rolls": [10]}
	var total: int = int(rr.roll) + bonus
	var ok = total >= dc
	var how = " (adv)" if a > 0 else (" (dis)" if a < 0 else "")
	var line = "  %s %s save: %d%s = %d vs DC %d" % [nm(t), ability.to_upper(), rr.roll, how, total, dc]
	if not ok:
		var res = _save_helpers(t, ability, dc, total, a, bonus)
		ok = res.ok
		total = res.total
		if res.note != "":
			line += " → " + res.note + " = %d" % total
	elif _silvery_barbs(t, src, 60, not src.is_empty() and hostile(src, t) and spell,
			"%s passed a %s save: %d against DC %d." % [t.name, ability.to_upper(), total, dc]):
		var r3 = Dice.roll_d20(a)
		var low: int = mini(int(r3.roll) + bonus, total)
		line += " → Silvery Barbs forces a reroll: %d" % low
		total = low
		ok = total >= dc
	elif not src.is_empty() and hostile(src, t):
		# Chronurgist allies of the caster can force an enemy to reroll a successful save.
		for p in allies_of(src):
			if p.features.has("chronal_shift") and can_react(p) and res_left(p, "chronal_shift") > 0 and dist(p, t) <= 30 and opts.get("spell", false):
				spend_res(p, "chronal_shift")
				use_reaction(p)
				var r2 = Dice.roll_d20(a)
				total = int(r2.roll) + bonus
				ok = total >= dc
				line += " → %s's Chronal Shift forces a reroll: %d" % [nm(p), total]
				break
		# Cosmic Omen (Stars 6th), woe: a druid within 30 ft of the creature subtracts a d6 from its save.
		if ok:
			for p in allies_of(src):
				if res_left(p, "cosmic_omen") <= 0 or not can_react(p) or _omen(p) != "woe" or dist(p, t) > 30 or not can_see(p, t):
					continue
				if fix_use(p, "cosmic_omen", total - dc < 3, "%s made a %s save: %d against DC %d. Cosmic Omen (woe): subtract a d6?" % [t.name, ability.to_upper(), total, dc]):
					spend_res(p, "cosmic_omen")
					use_reaction(p)
					var wd: int = Dice.d(6)
					total -= wd
					ok = total >= dc
					line += " → %s's Cosmic Omen -%d = %d" % [nm(p), wd, total]
				break
	line += "  [color=%s]%s[/color]" % ["#7fdc7f" if ok else "#ff7f7f", "SUCCESS" if ok else "FAIL"]
	dice_event(t.id, "%s save · DC %d" % [ability.to_upper(), dc], d20_faces(rr), bonus, total, "SUCCESS" if ok else "FAIL", str(src.get("id", "")))
	log_line(line)
	if not ok:
		return _legendary_or_fail(t)
	return true

## Silvery Barbs (reaction, 60 ft): a creature hostile to `roller` that knows the spell spends a slot
## and its reaction to make `roller` reroll a success and keep the lower roll, then gives an ally
## (the creature `roller` was acting against, if it's on the caster's side) advantage on its next
## attack roll or save. Returns true when the reroll is forced.
## The spell answers any success by a creature the caster can see: a player is asked each time (`what` says
## what just happened), until they switch the question off; an automatic caster uses it when `auto_ok`.
func _silvery_barbs(roller: Dictionary, against: Dictionary, rng: int, auto_ok := true, what := "") -> bool:
	for p in all_combatants():
		if not alive(p) or not hostile(p, roller) or not fix_ready(p, "silvery_barbs"):
			continue
		if dist(p, roller) > rng or not can_see(p, roller):
			continue
		if not fix_use(p, "silvery_barbs", auto_ok, (what + " " if what != "" else "") + "Cast Silvery Barbs? It rerolls and must use the lower roll, and an ally gets advantage on its next roll."):
			continue
		spend_slot(p, lowest_slot(p, 1))
		use_reaction(p)
		log_line("  %s casts [b]Silvery Barbs[/b] on %s!" % [nm(p), nm(roller)])
		var friend: Dictionary = against if not against.is_empty() and not hostile(p, against) and alive(against) else p
		add_effect(friend, {"name": "Silvery Barbs", "src": p.id, "spell": "silvery_barbs", "one_roll": true, "mods": {"advantage_attack": true}, "rounds": 10, "tick_cid": p.id})
		return true
	return false

## Temporal Shunt (reaction, 120 ft): when `actor` attacks or casts against the shunter's side, it makes
## a WIS save or vanishes until the end of the shunter's next turn, wasting the attack or spell.
## Only worth a slot for a leveled spell or an attack on a badly hurt ally. Returns true if it vanished.
func temporal_shunt(actor: Dictionary, victim: Dictionary, spell_level: int) -> bool:
	var worth: bool = spell_level > 0 or (not victim.is_empty() and victim.hp <= victim.max_hp / 2)
	for p in all_combatants():
		if not alive(p) or not hostile(p, actor) or not fix_ready(p, "temporal_shunt"):
			continue
		if dist(p, actor) > 120 or not can_see(p, actor):
			continue
		var doing: String = "%s is casting a spell." % actor.name if spell_level > 0 else "%s is attacking %s." % [actor.name, victim.get("name", "someone")]
		if not fix_use(p, "temporal_shunt", worth, doing + " Cast Temporal Shunt (5th-level slot)? On a failed WIS save it vanishes and the effort is wasted."):
			continue
		spend_slot(p, lowest_slot(p, 5))
		use_reaction(p)
		log_line("  %s casts [b]Temporal Shunt[/b] at %s!" % [nm(p), nm(actor)])
		var dc: int = best_spell_dc(p)
		if saving_throw(actor, "wis", dc, p, {"spell": true}):
			return false
		add_effect(actor, {"name": "Shunted", "cond": "banished", "src": p.id, "spell": "temporal_shunt", "rounds": 1, "tick_cid": p.id, "tick_on": "end"})
		log_line("  %s blinks out of time; its effort is wasted." % nm(actor))
		return true
	return false

func _legendary_or_fail(t: Dictionary) -> bool:
	if int(t.get("legendary_res", 0)) > 0:
		t.legendary_res = int(t.legendary_res) - 1
		log_line("  %s uses Legendary Resistance to succeed instead! (%d left)" % [nm(t), t.legendary_res])
		float_text(t.id, "Legendary Resistance", "#ffd166")
		return true
	return false

## Corona of Light (Light Domain 17th): `t` stands in the bright light (60 ft) of a hostile cleric's corona.
func _in_corona(t: Dictionary) -> bool:
	for o in all_combatants():
		if alive(o) and o.id != t.id and has_tag(o, "corona_of_light") and hostile(o, t) and dist(o, t) <= 60 and los(o, t):
			return true
	return false

## Cover the DM (or the creature's player) set by hand: 0, 2 (half) or 5 (three-quarters), kept on the creature
## as "cover" until it moves (CombatEngine.move) or the cover is cleared.
const COVER_NAMES := {0: "no cover", 2: "half cover", 5: "three-quarters cover"}

func manual_cover(t: Dictionary) -> int:
	var v: int = int(t.get("cover", 0))
	return v if v in [2, 5] else 0

## The cover bonus to AC and DEX saves: the better of the hand-set cover and Half cover from an aura (covers
## don't add up: only the best one counts, PHB p.196).
func cover_bonus(t: Dictionary) -> int:
	return maxi(manual_cover(t), half_cover_bonus(t))

# ---------------------------------------------------------------- cover from walls
# DMG p.251: the attacker picks a corner of one of its squares and traces lines to the four corners of one square
# the target is in. One or two lines cut by a wall (a closed door, a solid object: anything that blocks sight) give
# half cover (+2), three or four three-quarters cover (+5). The attacker gets the best corner and square. Total
# cover is no line of sight at all, which targeting already refuses. Creatures in the way don't count (the user's
# call). The DM's "Automatic cover" switch (state.auto_cover, default on) turns it off.

func auto_cover_on() -> bool:
	return bool(s.get("auto_cover", true))

## Cover the walls give `t` against an attack from `a`: 0, 2 (half) or 5 (three-quarters).
func wall_cover(a: Dictionary, t: Dictionary) -> int:
	if not auto_cover_on() or a.is_empty() or not a.has("pos") or not t.has("pos") or a.get("id", "") == t.get("id", "") or not same_space(a, t):
		return 0
	var corners := {}
	for p in occupied_cells(a):
		for d in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
			corners[p + d] = true
	var best := 4
	for k in corners:
		best = mini(best, _blocked_lines(Vector2(k), t, a))
		if best == 0:
			break
	return _cover_value(best)

## Cover the walls give `t` against an effect spreading from point `p` (in squares: a Fireball's centre).
func wall_cover_from(p: Vector2, t: Dictionary) -> int:
	if not auto_cover_on() or not t.has("pos"):
		return 0
	return _cover_value(_blocked_lines(p, t, {}))

func _cover_value(blocked: int) -> int:
	return 0 if blocked <= 0 else (2 if blocked <= 2 else 5)

## The fewest of the four lines from point `p` to the corners of one of t's squares that a wall cuts.
func _blocked_lines(p: Vector2, t: Dictionary, a: Dictionary) -> int:
	var tc: Array = occupied_cells(t)
	var skip := {}
	for q in tc:
		skip[q] = true
	if not a.is_empty():
		for q in occupied_cells(a):
			skip[q] = true
	var lo := Vector2i(floori(p.x), floori(p.y))
	var hi := lo
	for q in tc:
		lo = Vector2i(mini(lo.x, q.x), mini(lo.y, q.y))
		hi = Vector2i(maxi(hi.x, q.x), maxi(hi.y, q.y))
	var walls: Array = []
	for x in range(lo.x - 1, hi.x + 2):
		for y in range(lo.y - 1, hi.y + 2):
			var w := Vector2i(x, y)
			if not skip.has(w) and in_bounds(w) and blocks_sight(w):
				walls.append(w)
	if walls.is_empty():
		return 0
	var best := 4
	for q in tc:
		var n := 0
		for d in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)]:
			var e: Vector2 = Vector2(q) + d
			for w in walls:
				if _seg_hits_cell(p, e, w):
					n += 1
					break
		best = mini(best, n)
		if best == 0:
			break
	return best

## Does the segment p-e pass through the inside of square w? (A line that only grazes a wall's edge or corner
## doesn't count, so two walls touching at a corner leave a gap a line can pass.)
static func _seg_hits_cell(p: Vector2, e: Vector2, w: Vector2i) -> bool:
	const EPS := 0.02
	var t0 := 0.0
	var t1 := 1.0
	var d := e - p
	for i in 2:
		var pp: float = p.x if i == 0 else p.y
		var dd: float = d.x if i == 0 else d.y
		var lo: float = (w.x if i == 0 else w.y) + EPS
		var hi: float = (w.x if i == 0 else w.y) + 1.0 - EPS
		if absf(dd) < 0.000001:
			if pp <= lo or pp >= hi:
				return false
			continue
		var ta: float = (lo - pp) / dd
		var tb: float = (hi - pp) / dd
		if ta > tb:
			var sw := ta
			ta = tb
			tb = sw
		t0 = maxf(t0, ta)
		t1 = minf(t1, tb)
		if t0 >= t1:
			return false
	return true

## Inspiration (PHB p.125, 2014): a character with it who ticked "use it on my next roll" (toggle use_insp) gets
## advantage on that d20 roll, an attack, a save or a check, and the inspiration is spent. Returns true if spent.
func spend_inspiration(c: Dictionary, what: String) -> bool:
	if not c.get("inspiration", false) or not c.get("toggles", {}).get("use_insp", false):
		return false
	c.inspiration = false
	c.toggles.erase("use_insp")
	log_line("  [color=#ffd166]%s spends Inspiration: advantage on the %s.[/color]" % [nm(c), what])
	float_text(c.id, "Inspired!", "#ffd166")
	return true

## Half cover's +2 (AC and DEX saves) from an aura: Twilight Shroud inside a Twilight Sanctuary.
func half_cover_bonus(t: Dictionary) -> int:
	for a in _auras_affecting(t):
		if a.aura.get("half_cover", false) and not is_incapacitated(a.src):
			return 2
	# Fortified Position (Artillerist 15th): the artificer and its allies within 10 ft of its Eldritch Cannon.
	if t.has("pos"):
		for o in all_combatants():
			if str(o.get("cannon", "")) == "" or not alive(o) or not o.has("pos"):
				continue
			var art := C(str(o.get("summoner", "")))
			if not art.is_empty() and art.get("features", {}).has("fortified_position") and not hostile(art, t) and dist(o, t) <= 10:
				return 2
	return 0

func _aura_of_protection(t: Dictionary) -> int:
	var best = 0
	for p in allies_of(t):
		if p.features.has("aura_of_protection") and conscious(p):
			var r = 30 if p.class_levels.get("paladin", 0) >= 18 else 10
			if p.id == t.id or dist(p, t) <= r:
				best = maxi(best, maxi(1, int(p.mods.cha)))
	return best

func _save_helpers(t: Dictionary, ability: String, dc: int, total: int, adv: int, bonus: int) -> Dictionary:
	var need = dc - total
	var notes: PackedStringArray = []
	var ctx := "%s failed a %s save: %d against DC %d." % [t.name, ability.to_upper(), total, dc]
	if res_left(t, "indomitable") > 0 and fix_use(t, "indomitable", true, ctx):
		spend_res(t, "indomitable")
		var r = Dice.roll_d20(adv)
		var nt: int = int(r.roll) + bonus
		notes.append("Indomitable reroll")
		var out = _fix_result(t, "indomitable", nt >= dc, notes, {"ok": nt >= dc, "total": nt})
		if not out.is_empty():
			return out
		total = nt
		need = dc - total
		ctx = "%s rerolled the save and got %d against DC %d." % [t.name, total, dc]
	# Living Legend (Oath of Glory 20th): the paladin's reaction rerolls a failed save; the new roll stands.
	if has_tag(t, "living_legend") and can_react(t) and fix_use(t, "living_legend", true, ctx + " Use your reaction (Living Legend) to reroll it?"):
		use_reaction(t)
		var rl = Dice.roll_d20(adv)
		var ntl: int = int(rl.roll) + bonus
		notes.append("Living Legend reroll")
		var outl = _fix_result(t, "living_legend", ntl >= dc, notes, {"ok": ntl >= dc, "total": ntl})
		if not outl.is_empty():
			return outl
		total = ntl
		need = dc - total
		ctx = "%s rerolled the save and got %d against DC %d." % [t.name, total, dc]
	# Diamond Soul (monk 14th): 1 ki to reroll a failed save. Fanatical Focus (Zealot 6th): once per rage.
	for rid in ["fanatical_focus", "diamond_soul"]:
		if fix_ready(t, rid) and fix_use(t, rid, true, ctx + " Reroll it (%s)?" % FIX_NAMES[rid]):
			if rid == "diamond_soul":
				spend_res(t, "ki")
			else:
				t.ff_used = true
			var rd = Dice.roll_d20(adv)
			var ntd: int = int(rd.roll) + bonus
			notes.append("%s reroll" % FIX_NAMES[rid])
			var outd = _fix_result(t, rid, ntd >= dc, notes, {"ok": ntd >= dc, "total": ntd})
			if not outd.is_empty():
				return outd
			total = ntd
			need = dc - total
			ctx = "%s rerolled the save and got %d against DC %d." % [t.name, total, dc]
	# Dark One's Own Luck (Fiend 6th): add a d10, once per short rest.
	if res_left(t, "dark_ones_own_luck") > 0 and fix_use(t, "dark_ones_own_luck", need <= 6, ctx + " Add a d10 (Dark One's Own Luck)?"):
		spend_res(t, "dark_ones_own_luck")
		var dl: int = Dice.d(10)
		notes.append("Dark One's Own Luck +%d" % dl)
		var outl2 = _fix_result(t, "dark_ones_own_luck", total + dl >= dc, notes, {"ok": total + dl >= dc, "total": total + dl})
		if not outl2.is_empty():
			return outl2
		total += dl
		need = dc - total
		ctx = "%s's save is now %d against DC %d." % [t.name, total, dc]
	if res_left(t, "lucky") > 0 and fix_use(t, "lucky", true, ctx):
		spend_res(t, "lucky")
		var r2 = Dice.roll_d20(0)
		var nt2: int = maxi(int(r2.roll) + bonus, total)
		notes.append("Lucky")
		var out2 = _fix_result(t, "lucky", nt2 >= dc, notes, {"ok": nt2 >= dc, "total": nt2})
		if not out2.is_empty():
			return out2
		total = nt2
		need = dc - total
		ctx = "%s's save is now %d against DC %d." % [t.name, total, dc]
	for e in t.effects:
		if e.get("tag", "") == "bardic_inspiration":
			# An automatic user peeks at the die and only spends it when it is enough; a player decides first.
			var manual := fix_manual(t, "bardic_inspiration")
			var bi: int = 0 if manual else Dice.roll(e.die).total
			if fix_use(t, "bardic_inspiration", bi >= need, ctx):
				if manual:
					bi = Dice.roll(e.die).total
				remove_effect(t, e.eid)
				notes.append("Bardic Inspiration +%d" % bi)
				var out3 = _fix_result(t, "bardic_inspiration", total + bi >= dc, notes, {"ok": true, "total": total + bi})
				if not out3.is_empty():
					return out3
				total += bi
				need = dc - total
				ctx = "%s's save is now %d against DC %d." % [t.name, total, dc]
				break
	if _bond_available(t) and fix_use(t, "emboldening_bond", need <= 4, ctx):
		var b: int = Dice.d(4)
		_spend_bond(t)
		if b >= need or fix_manual(t, "emboldening_bond"):
			notes.append("Emboldening Bond +%d" % b)
			var out4 = _fix_result(t, "emboldening_bond", total + b >= dc, notes, {"ok": true, "total": total + b})
			if not out4.is_empty():
				return out4
			total += b
			need = dc - total
			ctx = "%s's save is now %d against DC %d." % [t.name, total, dc]
	# Protection of the Talisman: the wearer adds a d4 to a failed save (used when it could help).
	if need > 0:
		var td: int = talisman_d4(t, need, true)
		if td > 0:
			notes.append("Talisman +%d" % td)
			total += td
			need = dc - total
			if need <= 0:
				return {"ok": true, "total": total, "note": ", ".join(notes)}
			ctx = "%s's save is now %d against DC %d." % [t.name, total, dc]
	if res_left(t, "favored_by_the_gods") > 0 and fix_use(t, "favored_by_the_gods", need <= 8, ctx):
		spend_res(t, "favored_by_the_gods")
		var fg: int = Dice.roll("2d4").total
		notes.append("Favored by the Gods +%d" % fg)
		var out5 = _fix_result(t, "favored_by_the_gods", total + fg >= dc, notes, {"ok": total + fg >= dc, "total": total + fg})
		if not out5.is_empty():
			return out5
		total += fg
		need = dc - total
		ctx = "%s's save is now %d against DC %d." % [t.name, total, dc]
	for p in allies_of(t):
		if p.features.has("flash_of_genius") and can_react(p) and res_left(p, "flash_of_genius") > 0 and dist(p, t) <= 30:
			var add: int = maxi(1, int(p.mods.int))
			if fix_use(p, "flash_of_genius", add >= need, "%s (adds +%d)" % [ctx, add]):
				spend_res(p, "flash_of_genius")
				use_reaction(p)
				notes.append("%s's Flash of Genius +%d" % [p.name, add])
				var out6 = _fix_result(p, "flash_of_genius", total + add >= dc, notes, {"ok": total + add >= dc, "total": total + add})
				if not out6.is_empty():
					return out6
				total += add
				need = dc - total
				break
	# Bend Luck (Wild Magic 6th): a sorcerer's reaction and 2 sorcery points add a d4. Cosmic Omen (Stars 6th),
	# weal: a druid's reaction adds a d6. Both reach creatures within 30 ft the helper can see.
	for p in allies_of(t):
		if need <= 0:
			break
		if dist(p, t) > 30 or (p.id != t.id and not can_see(p, t)):
			continue
		for hid in ["bend_luck", "cosmic_omen"]:
			if need <= 0 or not fix_ready(p, hid) or (hid == "cosmic_omen" and _omen(p) != "weal"):
				continue
			var hd: int = 4 if hid == "bend_luck" else 6
			if fix_use(p, hid, need <= hd / 2, "%s (adds 1d%d)" % [ctx, hd]):
				if hid == "bend_luck":
					spend_res(p, "sorcery_points", 2)
				else:
					spend_res(p, "cosmic_omen")
				use_reaction(p)
				var hv: int = Dice.d(hd)
				notes.append("%s's %s +%d" % [p.name, FIX_NAMES[hid], hv])
				var outh = _fix_result(p, hid, total + hv >= dc, notes, {"ok": total + hv >= dc, "total": total + hv})
				if not outh.is_empty():
					return outh
				total += hv
				need = dc - total
	if t.features.has("arcane_deflection") and can_react(t) and need <= 4:
		use_reaction(t)
		return {"ok": true, "total": total + 4, "note": "Arcane Deflection +4"}
	for p in allies_of(t):
		if p.features.has("chronal_shift") and can_react(p) and res_left(p, "chronal_shift") > 0 and dist(p, t) <= 30:
			spend_res(p, "chronal_shift")
			use_reaction(p)
			var r3 = Dice.roll_d20(adv)
			var nt3: int = int(r3.roll) + bonus
			return {"ok": nt3 >= dc, "total": nt3, "note": "%s's Chronal Shift reroll" % p.name}
	return {"ok": false, "total": total, "note": ", ".join(notes)}

## Portent (Divination 2nd; three dice with Greater Portent at 14th): a diviner who can see `t` replaces its d20
## with one of the rolls foretold at the last long rest. On an enemy saving against the diviner's side it uses a
## die low enough to fail; on itself or an ally, one high enough to succeed when the save is a real risk.
## Returns the d20 to use, or 0.
func _portent_roll(t: Dictionary, ability: String, dc: int, bonus: int, src: Dictionary) -> int:
	for p in all_combatants():
		if not p.get("features", {}).has("portent") or p.get("portent", []).is_empty() or not alive(p) or is_incapacitated(p):
			continue
		if p.id != t.id and not can_see(p, t):
			continue
		var dice: Array = p.portent
		var pick := -1
		var auto := false
		if hostile(p, t):
			# Only against an effect from the diviner's side.
			if src.is_empty() or hostile(p, src):
				continue
			for i in dice.size():
				if int(dice[i]) + bonus < dc and (pick < 0 or int(dice[i]) > int(dice[pick])):
					pick = i
			auto = dc - bonus <= 12   # it would likely have succeeded
		else:
			for i in dice.size():
				if int(dice[i]) + bonus >= dc and (pick < 0 or int(dice[i]) < int(dice[pick])):
					pick = i
			auto = dc - bonus >= 9
		if pick < 0:
			continue
		if fix_use(p, "portent", auto, "%s is about to make a %s save (DC %d, %+d). Use your Portent roll of %d?" % [t.name, ability.to_upper(), dc, bonus, int(dice[pick])]):
			var v: int = int(dice[pick])
			dice.remove_at(pick)
			log_line("  %s's Portent: the d20 is a %d." % [nm(p), v])
			return v
	return 0

## A Stars druid's Cosmic Omen for the day: "weal" (even) or "woe" (odd), rolled once per long rest.
func _omen(p: Dictionary) -> String:
	if not p.has("omen"):
		p.omen = "weal" if Dice.d20() % 2 == 0 else "woe"
	return str(p.omen)

## Rolled after a long rest (and the first time a diviner fights): the Portent dice.
func roll_portent(c: Dictionary) -> void:
	if not c.get("features", {}).has("portent"):
		return
	var dice: Array = []
	for i in (3 if c.features.has("greater_portent") else 2):
		dice.append(Dice.d20())
	c.portent = dice
	log_line("%s foresees the day: Portent rolls %s." % [nm(c), str(dice)])

func spend_res_if(c: Dictionary, id: String) -> bool:
	return spend_res(c, id) if res_left(c, id) > 0 else false

## Emboldening Bond: the d4 can be added once per turn (anyone's turn) while another creature of the same
## bond is within 30 ft (60 ft with Expansive Bond).
func _bond_available(t: Dictionary) -> bool:
	if not has_tag(t, "bonded") or int(t.get("bond_serial", -1)) == _turn_key():
		return false
	return not bond_partners(t).is_empty()

## The serial of the turn being played (out of combat: -2, so the d4 is always ready between fights).
func _turn_key() -> int:
	return int(s.get("turn_serial", 0)) if s.get("in_combat", false) else -2

## Note that `t` added its bond d4 this turn.
func _spend_bond(t: Dictionary) -> void:
	t.bond_serial = _turn_key()

## The cleric whose Emboldening Bond `t` carries ({} if none).
func _bond_src(t: Dictionary) -> Dictionary:
	for e in t.effects:
		if e.get("tag", "") == "bonded":
			return C(str(e.get("src", "")))
	return {}

## How far a bond reaches: 30 ft, 60 ft with Expansive Bond (Peace Domain 17th).
func bond_range(t: Dictionary) -> int:
	var src := _bond_src(t)
	return 60 if not src.is_empty() and src.features.has("expansive_bond") else 30

## The other living creatures of `t`'s bond within its range.
func bond_partners(t: Dictionary) -> Array:
	var src := _bond_src(t)
	if src.is_empty():
		return []
	var rng := bond_range(t)
	var out: Array = []
	for o in all_combatants():
		if o.id == t.id or not alive(o) or (o.get("kind", "") == "pc" and o.hp <= 0 and o.death.dead):
			continue
		for e in o.effects:
			if e.get("tag", "") == "bonded" and str(e.get("src", "")) == str(src.id) and dist(o, t) <= rng:
				out.append(o)
				break
	return out

# ================================================================ attack rolls

## Resolve the d20 part of an attack. atk needs to_hit; opts: melee, spell, adv (extra), bonus.
## If Sanctuary makes the attacker switch targets, the result carries the new one as "target" (callers
## should resolve damage against res.get("target", t)).
func roll_attack(a: Dictionary, t: Dictionary, atk: Dictionary, opts := {}) -> Dictionary:
	var melee: bool = opts.get("melee", atk.get("melee", true))
	var reach: int = int(atk.get("reach", 5)) if melee else int(atk.get("long_range", atk.get("range", 0)))
	if opts.get("fixed_target", false):
		reach = -1  # reactions aimed at one creature (opportunity attack, Riposte) can't switch
	var aimed: Dictionary = sanctuary_target(a, t, reach)
	if aimed.is_empty():
		return {"hit": false, "crit": false, "nat": 0, "total": 0, "ac": eff_ac(t), "adv": 0, "sanctuary": true, "target": t}
	t = aimed
	_break_sanctuary(a, t)
	duel_turns_on(a, t, "attacked")
	if hostile(a, t) and not opts.get("fixed_target", false) and temporal_shunt(a, t, 0):
		return {"hit": false, "crit": false, "nat": 0, "total": 0, "ac": eff_ac(t), "adv": 0, "target": t}
	var res := _roll_attack_at(a, t, atk, melee, opts)
	res.target = t
	return res

func _roll_attack_at(a: Dictionary, t: Dictionary, atk: Dictionary, melee: bool, opts: Dictionary) -> Dictionary:
	# Attacking a hostile creature keeps a rage going (see CombatEngine.end_turn).
	if hostile(a, t):
		a.rage_kept = true
	var adv = attack_advantage(a, t, melee, atk) + int(opts.get("adv", 0))
	# Inspiration: advantage, which any disadvantage cancels out (PHB p.173).
	if spend_inspiration(a, "attack"):
		adv = 1 if adv >= 0 else 0
	# Pre-roll defensive reactions that impose disadvantage.
	if adv >= 0 and hostile(a, t):
		var flare := _warding_flare_by(a, t)
		if not flare.is_empty():
			spend_res(flare, "warding_flare")
			use_reaction(flare)
			adv -= 1
			if flare.id == t.id:
				log_line("  %s flares with divine light (Warding Flare)." % nm(t))
			else:
				log_line("  %s flares with divine light to shield %s (Improved Flare)." % [nm(flare), nm(t)])
		else:
			for p in allies_of(t, false):
				if "protection" in p.get("styles", []) and p.get("has_shield", false) and can_react(p) and dist(p, t) <= 5:
					use_reaction(p)
					adv -= 1
					log_line("  %s interposes their shield (Protection)." % nm(p))
					break
	# Pre-roll reactions of the target: Entropic Ward (Great Old One 6th, once per short rest; a miss gives the
	# warlock advantage on its next attack against the attacker), Shadowy Dodge (Gloom Stalker 15th, an attacker
	# without advantage). Restore Balance (Clockwork Soul): a sorcerer within 60 ft cancels the attacker's advantage.
	var ew := false
	if hostile(a, t) and conscious(t) and can_see(t, a):
		if adv >= 0 and fix_ready(t, "entropic_ward") and fix_use(t, "entropic_ward", true, "%s attacks %s. Use Entropic Ward (disadvantage on the roll)?" % [a.name, t.name]):
			spend_res(t, "entropic_ward")
			use_reaction(t)
			adv -= 1
			ew = true
			log_line("  %s twists fate with an Entropic Ward." % nm(t))
		elif adv == 0 and fix_ready(t, "shadowy_dodge") and fix_use(t, "shadowy_dodge", true, "%s attacks %s. Use Shadowy Dodge (disadvantage on the roll)?" % [a.name, t.name]):
			use_reaction(t)
			adv -= 1
			log_line("  %s slips into the shadows (Shadowy Dodge)." % nm(t))
	if adv > 0 and hostile(a, t):
		for p in allies_of(t):
			if fix_ready(p, "restore_balance") and dist(p, t) <= 60 and can_see(p, t) \
					and fix_use(p, "restore_balance", true, "%s attacks %s with advantage. Use Restore Balance to cancel it?" % [a.name, t.name]):
				spend_res(p, "restore_balance")
				use_reaction(p)
				adv = 0
				log_line("  %s restores the balance: no advantage." % nm(p))
				break
	adv = clampi(adv, -1, 1)
	var rr = Dice.roll_d20(adv, a.tags.has("halfling_lucky"))
	var nat: int = rr.roll
	var bonus: int = int(atk.get("to_hit", 0)) + int(opts.get("bonus", 0))
	var extra = ""
	for dexp in mod_list(a, "attack_dice"):
		var r: int = Dice.roll(str(dexp)).total
		bonus += r
		extra += " +%d" % r
	for dexp in mod_list(a, "attack_penalty_dice"):
		var r: int = Dice.roll(str(dexp)).total
		bonus -= r
		extra += " -%d" % r
	var weapon_atk: bool = is_weapon_attack(atk) and not opts.get("spell", false)
	# Sacred Weapon: + CHA to attack rolls with the weapon (not unarmed strikes or spell attacks).
	if has_tag(a, "sacred_weapon") and weapon_atk:
		bonus += maxi(1, int(a.mods.cha))
	var ac = eff_ac(t)
	# Walls, closed doors and solid objects in the way (DMG p.251): half or three-quarters cover. eff_ac already
	# counts the DM's hand-set cover and Twilight Shroud; only the best cover counts.
	var cov_txt := ""
	var wc: int = 0 if opts.get("ignore_cover", false) else wall_cover(a, t)
	if wc > cover_bonus(t):
		ac += wc - cover_bonus(t)
		cov_txt = " (%s cover)" % ("half" if wc == 2 else "three-quarters")
	# Multiattack Defense (Hunter 7th): +4 AC against a creature's later attacks this turn once it has hit.
	var mad_key := "%s:%d" % [str(a.get("id", "")), int(s.get("turn_serial", 0))]
	if str(t.get("mad", "")) == mad_key:
		ac += 4
	# Arrow-Catching Shield: +2 AC against ranged attacks.
	if not melee and t.get("tags", {}).has("arrow_catching"):
		ac += 2
	var crit_range: int = int(a.get("vals", {}).get("crit_range", 20)) if not opts.get("spell", false) else 20
	for e in t.effects:
		if e.get("tag", "") == "hexblade_curse" and e.get("src", "") == a.id:
			crit_range = mini(crit_range, 19)
	# Invincible Conqueror (Oath of Conquest 20th): melee weapon attacks score a critical hit on 19 or 20.
	if has_tag(a, "invincible_conqueror") and melee and weapon_atk:
		crit_range = mini(crit_range, 19)
	var total = nat + bonus
	var crit = nat >= crit_range
	var hit = nat != 1 and (crit or total >= ac)
	var note = ""
	var how = " (adv %s)" % str(rr.rolls) if adv > 0 else (" (dis %s)" % str(rr.rolls) if adv < 0 else "")
	# Attacker helpers when missing.
	if not hit and nat != 1:
		var need = ac - total
		var fix = _attack_miss_helpers(a, t, need, adv, bonus)
		if fix.hit:
			hit = true
			total = fix.total
			note = fix.note
			if fix.get("crit", false):
				crit = true
		elif str(fix.get("note", "")) != "":
			# A player's character tried to fix the roll and it still missed.
			total = int(fix.total)
			note = str(fix.note)
	# Unerring Accuracy (Kensei 17th): once on each of its turns, reroll a missed weapon attack.
	# Master Duelist (Swashbuckler 17th): once per short rest, reroll a miss with advantage.
	# Stroke of Luck (rogue 20th): once per short rest, turn a miss into a hit.
	if not hit and hostile(a, t):
		var once_t: Dictionary = a.get("turn", {}).get("once", {}) if a.get("turn", {}) is Dictionary else {}
		var rerolls: Array = []
		if a.get("features", {}).has("unerring_accuracy") and is_current(a) and weapon_atk and not once_t.get("unerring", false):
			rerolls.append(["unerring", 0, "Unerring Accuracy"])
		if fix_ready(a, "master_duelist") and fix_use(a, "master_duelist", true, "%s missed %s: %d against AC %d. Reroll with advantage (Master Duelist)?" % [a.name, t.name, total, ac]):
			rerolls.append(["master_duelist", 1, "Master Duelist"])
		for rrw in rerolls:
			if hit:
				break
			if rrw[0] == "unerring":
				if not a.turn.has("once"):
					a.turn.once = {}
				a.turn.once.unerring = true
			else:
				spend_res(a, "master_duelist")
			var rx = Dice.roll_d20(int(rrw[1]))
			nat = int(rx.roll)
			total = nat + bonus
			crit = nat >= crit_range
			hit = nat != 1 and (crit or total >= ac)
			note = (note + "; " if note != "" else "") + "%s reroll: %d" % [rrw[2], total]
		if not hit and fix_ready(a, "stroke_of_luck") and fix_use(a, "stroke_of_luck", true, "%s missed %s: %d against AC %d. Turn the miss into a hit (Stroke of Luck)?" % [a.name, t.name, total, ac]):
			spend_res(a, "stroke_of_luck")
			hit = true
			note = (note + "; " if note != "" else "") + "Stroke of Luck turns the miss into a hit"
	# Defender helpers when hit.
	var counter: String = ""
	# A monster's Parry reaction (stat block "reactions": kind "parry"): +N AC against one melee attack that
	# would hit, if it can see the attacker and wields a melee weapon. Used only when it turns the hit aside.
	if hit and not crit and hostile(a, t) and bool(atk.get("melee", true)) and not atk.get("spell_attack", false):
		var pr: int = parry_bonus(t, a)
		if pr > 0 and total < ac + pr:
			use_reaction(t)
			hit = false
			note = (note + "; " if note != "" else "") + "%s parries (+%d AC)" % [t.name, pr]
			log_line("  %s parries the blow! (+%d AC)" % [nm(t), pr])
	if hit and not crit and hostile(a, t):
		var fx2 = _attack_hit_defense(a, t, total, ac, adv, bonus)
		if not fx2.hit:
			hit = false
			note = fx2.note
			# Glorious Defense: the paladin who turned the blow aside may strike back.
			counter = str(fx2.get("counter", ""))
		elif fx2.note != "":
			note = fx2.note
		total = fx2.total
		ac = fx2.ac
	# Silvery Barbs answers a critical hit too: the attacker rerolls the d20 and uses the lower roll.
	elif hit and crit and hostile(a, t) and _silvery_barbs(a, t, 60, true, "%s scores a critical hit on %s." % [a.name, t.name]):
		var rcb: int = int(Dice.roll_d20(0).roll)
		if rcb < nat:
			nat = rcb
			total = nat + bonus
			crit = nat >= crit_range
			hit = nat != 1 and (crit or total >= ac)
		note = (note + "; " if note != "" else "") + "Silvery Barbs reroll: %d" % rcb
	# Living Legend (Oath of Glory 20th): once on each of its turns, a weapon attack the paladin misses hits instead.
	if not hit and weapon_atk and has_tag(a, "living_legend") and is_current(a) and a.get("turn", {}) is Dictionary \
			and not a.turn.get("once", {}).get("living_legend", false) \
			and fix_use(a, "living_legend", true, "%s missed %s: %d against AC %d. Use Living Legend to hit instead (once a turn)?" % [a.name, t.name, total, ac]):
		if not a.turn.has("once"):
			a.turn.once = {}
		a.turn.once.living_legend = true
		hit = true
		counter = ""
		note = (note + "; " if note != "" else "") + "Living Legend turns the miss into a hit"
	# Any hit on a paralysed or unconscious creature from within 5 ft is a critical (melee or ranged).
	if hit and dist(a, t) <= 5 and (has_cond(t, "paralyzed") or has_cond(t, "unconscious")):
		crit = true
	# Adamantine armor: a critical hit against the wearer becomes a normal hit.
	if crit and hit and t.get("tags", {}).has("adamantine"):
		crit = false
		note = (note + "; " if note != "" else "") + "adamantine armor turns the critical hit"
	# Fungal Body (Spores 10th): critical hits against the druid count as normal hits.
	if crit and hit and t.get("features", {}).has("fungal_body"):
		crit = false
		note = (note + "; " if note != "" else "") + "Fungal Body turns the critical hit"
	# Multiattack Defense: remember who hit, for this turn.
	if hit and t.get("features", {}).has("defensive_tactics") and str(t.get("choices", {}).get("defensive_tactics", "multiattack_defense")) == "multiattack_defense":
		t.mad = mad_key
	# Entropic Ward: the attack missed, so the warlock's next attack against the attacker has advantage.
	if ew and not hit:
		add_effect(t, {"name": "Entropic Ward", "tag": "entropic_edge", "src": a.id, "rounds": 2, "tick_cid": t.id, "tick_on": "end", "one_own_attack": true})
	# Sentinel at Death's Door (Grave Domain): a reaction turns a crit on the cleric or a creature it can see
	# within 30 ft into a normal hit.
	if crit and hit:
		for p in [t] + allies_of(t, false):
			if res_left(p, "sentinel_at_deaths_door") <= 0 or not can_react(p):
				continue
			if p.id != t.id and (dist(p, t) > 30 or not can_see(p, t)):
				continue
			if fix_use(p, "sentinel_at_deaths_door", true, "%s scores a critical hit on %s. Turn it into a normal hit?" % [a.name, t.name]):
				spend_res(p, "sentinel_at_deaths_door")
				use_reaction(p)
				crit = false
				note = (note + "; " if note != "" else "") + "%s's Sentinel at Death's Door turns the critical hit" % p.name
			break
	var res_txt = "[color=#ffd166]CRIT![/color]" if crit and hit else ("[color=#7fdc7f]HIT[/color]" if hit else "[color=#aaaaaa]MISS[/color]")
	dice_event(a.id, "%s · AC %d" % [str(atk.get("name", "Attack")), ac], d20_faces(rr), bonus, total,
		"CRIT" if crit and hit else ("HIT" if hit else "MISS"), t.id)
	log_line("  %s → %s: %d%s%s = %d vs AC %d%s %s%s" % [nm(a), nm(t), nat, how, (" " + Rules.fmt_mod(int(atk.get("to_hit", 0))) if extra == "" else " " + Rules.fmt_mod(int(atk.get("to_hit", 0))) + extra), total, ac, cov_txt, res_txt, (" (" + note + ")") if note != "" else ""])
	if not hit:
		float_text(t.id, "Miss", "#bbbbbb")
	# Breaking invisibility / hiding.
	if a.get("hidden", false):
		a.hidden = false
	remove_effects_where(a, func(e): return e.get("cond", "") == "invisible" and e.get("breaks", false))
	remove_effects_where(t, func(e): return e.get("tag", "") in ["true_strike", "helped", "distracted"] and (e.get("src", "") == a.id or e.get("for_team", "") == a.team))
	# "The next attack roll against the target" effects (Guiding Bolt) are spent by any attack.
	remove_effects_where(t, func(e): return e.get("one_attack", false))
	# The attacker's own one-roll effects: Frostbite's disadvantage, Silvery Barbs' advantage.
	remove_effects_where(a, func(e): return e.get("one_own_attack", false) or e.get("one_roll", false))
	return {"hit": hit, "crit": crit and hit, "nat": nat, "total": total, "ac": ac, "adv": adv, "counter": counter}

## Warding Flare (Light Domain): a cleric who can see attacker `a` within 30 ft flares to give its attack on
## `t` disadvantage: on an attack against itself, or (Improved Flare, 6th) against another creature. Creatures
## immune to blindness ignore it. Spent on an ally only when that ally is badly hurt or concentrating.
## Returns the cleric who flares, or {}.
func _warding_flare_by(a: Dictionary, t: Dictionary) -> Dictionary:
	if "blinded" in a.get("cond_immune", []) or _effect_cond_immune(a, "blinded"):
		return {}
	for p in [t] + allies_of(t, false):
		if not p.features.has("warding_flare") or not can_react(p) or res_left(p, "warding_flare") <= 0:
			continue
		if p.id != t.id and not p.features.has("improved_flare"):
			continue
		if dist(p, a) > 30 or not can_see(p, a):
			continue
		if p.id != t.id:
			if not can_see(p, t):
				continue
			var worth: bool = int(t.hp) <= int(t.max_hp) / 2 or not t.get("conc", {}).is_empty()
			if not worth:
				continue
		return p
	return {}

func _attack_miss_helpers(a: Dictionary, t: Dictionary, need: int, adv: int, bonus: int) -> Dictionary:
	var ac: int = eff_ac(t)
	var total: int = ac - need
	var notes: PackedStringArray = []
	var ctx := "%s missed %s: %d against AC %d." % [a.name, t.name, total, ac]
	if "precision" in a.get("maneuvers", []) and res_left(a, "superiority") > 0 \
			and fix_use(a, "precision", need <= int(a.vals.get("superiority_die", 8)) and need <= 5, ctx):
		spend_res(a, "superiority")
		var r: int = Dice.d(int(a.vals.superiority_die))
		notes.append("Precision Attack +%d" % r)
		total += r
		need = ac - total
		if need <= 0:
			return {"hit": true, "total": total, "note": ", ".join(notes)}
		ctx = "%s's attack is now %d against AC %d." % [a.name, total, ac]
	if a.features.has("guided_strike") and res_left(a, "channel_divinity") > 0 \
			and fix_use(a, "guided_strike", need <= 10 and need >= 3, ctx):
		spend_res(a, "channel_divinity")
		notes.append("Guided Strike +10")
		total += 10
		need = ac - total
		if need <= 0:
			return {"hit": true, "total": maxi(total, ac), "note": ", ".join(notes)}
		ctx = "%s's attack is now %d against AC %d." % [a.name, total, ac]
	# War God's Blessing (War Domain 6th): a war cleric within 30 ft spends its reaction and Channel Divinity
	# to give the attack +10.
	for p in allies_of(a, false):
		if not p.features.has("war_gods_blessing") or not can_react(p) or res_left(p, "channel_divinity") <= 0 or dist(p, a) > 30:
			continue
		if fix_use(p, "war_gods_blessing", need <= 10 and need >= 3, "%s (+10 from War God's Blessing)" % ctx):
			spend_res(p, "channel_divinity")
			use_reaction(p)
			notes.append("%s's War God's Blessing +10" % p.name)
			total += 10
			need = ac - total
			if need <= 0:
				return {"hit": true, "total": maxi(total, ac), "note": ", ".join(notes)}
			ctx = "%s's attack is now %d against AC %d." % [a.name, total, ac]
		break
	if res_left(a, "lucky") > 0 and fix_use(a, "lucky", true, ctx):
		spend_res(a, "lucky")
		var r2 = Dice.roll_d20(0)
		var rr: int = int(r2.roll)
		var tot: int = rr + bonus
		notes.append("Lucky reroll")
		# A natural 1 misses and a natural 20 hits, whatever the totals.
		if rr != 1 and (rr >= 20 or tot >= ac):
			return {"hit": true, "total": tot, "note": ", ".join(notes), "crit": rr >= int(a.vals.get("crit_range", 20))}
		if not fix_manual(a, "lucky"):
			return {"hit": false}
		if rr != 1:
			total = maxi(total, tot)
			need = ac - total
		ctx = "%s's reroll was %d: still a miss against AC %d." % [a.name, tot, ac]
	for e in a.effects:
		if e.get("tag", "") == "bardic_inspiration":
			# An automatic user peeks at the die and only spends it when it is enough; a player decides first.
			var manual := fix_manual(a, "bardic_inspiration")
			var bi: int = 0 if manual else Dice.roll(e.die).total
			if fix_use(a, "bardic_inspiration", bi >= need, ctx):
				if manual:
					bi = Dice.roll(e.die).total
				remove_effect(a, e.eid)
				notes.append("Bardic Inspiration +%d" % bi)
				total += bi
				need = ac - total
				if need <= 0:
					return {"hit": true, "total": total, "note": ", ".join(notes)}
				ctx = "%s's attack is now %d against AC %d." % [a.name, total, ac]
				break
	if _bond_available(a) and fix_use(a, "emboldening_bond", need <= 4, ctx):
		_spend_bond(a)
		var b: int = Dice.d(4)
		if b >= need or fix_manual(a, "emboldening_bond"):
			notes.append("Emboldening Bond +%d" % b)
			total += b
			need = ac - total
			if need <= 0:
				return {"hit": true, "total": maxi(total, ac), "note": ", ".join(notes)}
			ctx = "%s's attack is now %d against AC %d." % [a.name, total, ac]
	if res_left(a, "favored_by_the_gods") > 0 and fix_use(a, "favored_by_the_gods", need <= 8 and need >= 2, ctx):
		spend_res(a, "favored_by_the_gods")
		var fg: int = Dice.roll("2d4").total
		notes.append("Favored by the Gods +%d" % fg)
		if fg >= need:
			return {"hit": true, "total": maxi(total + fg, ac), "note": ", ".join(notes)}
	return {"hit": false, "total": total, "note": ", ".join(notes)}

func _attack_hit_defense(a: Dictionary, t: Dictionary, total: int, ac: int, adv: int, bonus: int) -> Dictionary:
	var margin = total - ac
	# Shield spell.
	if margin < 5 and fix_ready(t, "shield") and fix_use(t, "shield", true,
			"%s hits %s: %d against AC %d. Cast Shield? +5 AC until your next turn turns this hit into a miss." % [a.name, t.name, total, ac]):
		var lv = lowest_slot(t, 1)
		spend_slot(t, lv)
		use_reaction(t)
		add_effect(t, {"name": "Shield", "tag": "shield", "src": t.id, "mods": {"ac": 5}, "rounds": 1, "tick_cid": t.id, "tick_on": "start"})
		log_line("  %s casts [b]Shield[/b]! (+5 AC)" % nm(t))
		return {"hit": false, "total": total, "ac": ac + 5, "note": "blocked by Shield"}
	# Cutting Words.
	for p in allies_of(t):
		if p.features.has("cutting_words") and can_react(p) and res_left(p, "bardic_inspiration") > 0 and dist(p, a) <= 60:
			var die = int(p.vals.get("bardic_die", 6))
			if margin < die / 2 + 1:
				spend_res(p, "bardic_inspiration")
				use_reaction(p)
				var r: int = Dice.d(die)
				if total - r < ac:
					return {"hit": false, "total": total - r, "ac": ac, "note": "%s's Cutting Words -%d" % [p.name, r]}
				total -= r
				margin = total - ac
				break
	# Chronal Shift: force the attacker to reroll.
	for p in allies_of(t):
		if p.features.has("chronal_shift") and can_react(p) and res_left(p, "chronal_shift") > 0 and dist(p, a) <= 30:
			spend_res(p, "chronal_shift")
			use_reaction(p)
			var r2 = Dice.roll_d20(adv)
			var nt: int = int(r2.roll) + bonus
			if int(r2.roll) == 1 or nt < ac:
				return {"hit": false, "total": nt, "ac": ac, "note": "%s's Chronal Shift reroll: %d" % [p.name, nt]}
			return {"hit": true, "total": nt, "ac": ac, "note": "Chronal Shift reroll still hits"}
	if t.features.has("arcane_deflection") and can_react(t) and margin < 2:
		use_reaction(t)
		return {"hit": false, "total": total, "ac": ac + 2, "note": "Arcane Deflection +2 AC"}
	# Glorious Defense (Oath of Glory 15th): the paladin (or one within 10 ft that can see the target) adds its CHA
	# modifier to the target's AC against this attack; if it then misses, the paladin can strike the attacker.
	for p in allies_of(t):
		if not p.get("features", {}).has("glorious_defense") or not can_react(p) or res_left(p, "glorious_defense") <= 0:
			continue
		if p.id != t.id and (dist(p, t) > 10 or not can_see(p, t)):
			continue
		var gb: int = maxi(1, int(p.mods.cha))
		if fix_use(p, "glorious_defense", margin < gb, "%s hits %s: %d against AC %d. Glorious Defense: +%d AC against it (%s)?" % [a.name, t.name, total, ac, gb,
				"that turns it into a miss" if margin < gb else "it would still hit"]):
			spend_res(p, "glorious_defense")
			use_reaction(p)
			if margin < gb:
				return {"hit": false, "total": total, "ac": ac + gb, "note": "%s's Glorious Defense +%d AC" % [p.name, gb], "counter": p.id}
			ac += gb
			margin = total - ac
		break
	if _silvery_barbs(a, t, 60, true, "%s hits %s: %d against AC %d." % [a.name, t.name, total, ac]):
		var rb = Dice.roll_d20(0)
		var nb: int = mini(int(rb.roll) + bonus, total)
		if int(rb.roll) == 1 or nb < ac:
			return {"hit": false, "total": nb, "ac": ac, "note": "Silvery Barbs reroll: %d" % nb}
		total = nb
	if res_left(t, "lucky") > 0 and fix_use(t, "lucky", margin < 6, "%s hits %s: %d against AC %d. Lucky makes the attacker reroll and you take the lower roll." % [a.name, t.name, total, ac]):
		spend_res(t, "lucky")
		var r3 = Dice.roll_d20(0)
		var nt3: int = mini(int(r3.roll) + bonus, total)
		if nt3 < ac:
			return {"hit": false, "total": nt3, "ac": ac, "note": "%s's Lucky" % t.name}
	var hit_ctx := "%s hits %s: %d against AC %d." % [a.name, t.name, total, ac]
	# Armor of Hexes (Hexblade 10th): the target of the warlock's curse hits it; on a d6 roll of 4+ the attack misses.
	if fix_ready(t, "armor_of_hexes") and a.effects.any(func(e): return e.get("tag", "") == "hexblade_curse" and e.get("src", "") == t.id) \
			and fix_use(t, "armor_of_hexes", true, hit_ctx + " Use Armor of Hexes (a d6 of 4+ makes it miss)?"):
		use_reaction(t)
		var hx: int = Dice.d(6)
		if hx >= 4:
			return {"hit": false, "total": total, "ac": ac, "note": "%s's Armor of Hexes (%d)" % [t.name, hx]}
		log_line("  %s's Armor of Hexes fails (%d)." % [nm(t), hx])
	# Warding Maneuver (Cavalier 7th): a cavalier within 5 ft adds 1d8 to the target's AC; if it still hits, the
	# target resists the attack's damage. Combat Inspiration (Valor 3rd): a Bardic Inspiration die added to AC.
	for p in allies_of(t):
		if not fix_ready(p, "warding_maneuver") or dist(p, t) > 5 or not can_see(p, t):
			continue
		var wm_manual := fix_manual(p, "warding_maneuver")
		var wm: int = 0 if wm_manual else Dice.d(8)
		if fix_use(p, "warding_maneuver", wm > margin or margin < 8, hit_ctx + " Warding Maneuver: +1d8 AC (resistance if it still hits)?"):
			if wm_manual:
				wm = Dice.d(8)
			spend_res(p, "warding_maneuver")
			use_reaction(p)
			if total < ac + wm:
				return {"hit": false, "total": total, "ac": ac + wm, "note": "%s's Warding Maneuver +%d AC" % [p.name, wm]}
			ac += wm
			margin = total - ac
			t.ward_resist = true
			log_line("  %s's Warding Maneuver (+%d AC) isn't enough; %s will resist the damage." % [nm(p), wm, nm(t)])
		break
	for e in t.effects:
		if e.get("tag", "") == "bardic_inspiration" and e.get("valor", false):
			var ci_manual := fix_manual(t, "combat_inspiration")
			var ci: int = 0 if ci_manual else Dice.roll(str(e.die)).total
			if fix_use(t, "combat_inspiration", ci > margin, hit_ctx + " Add your Bardic Inspiration die to your AC (Combat Inspiration)?"):
				if ci_manual:
					ci = Dice.roll(str(e.die)).total
				remove_effect(t, e.eid)
				use_reaction(t)
				if total < ac + ci:
					return {"hit": false, "total": total, "ac": ac + ci, "note": "Combat Inspiration +%d AC" % ci}
				ac += ci
				margin = total - ac
			break
	# Illusory Self (Illusion 10th): an illusory duplicate takes the attack, which misses (once per short rest).
	if fix_ready(t, "illusory_self") and fix_use(t, "illusory_self", t.hp <= t.max_hp / 2, hit_ctx + " Use Illusory Self to make it miss?"):
		spend_res(t, "illusory_self")
		use_reaction(t)
		return {"hit": false, "total": total, "ac": ac, "note": "%s's Illusory Self takes the blow" % t.name}
	# Mirror Image.
	for e in t.effects:
		if e.get("tag", "") == "mirror_image" and int(e.get("images", 0)) > 0:
			var need = 6 if e.images >= 3 else (8 if e.images == 2 else 11)
			if Dice.d20() >= need:
				if total >= 10 + int(t.mods.dex):
					e.images = int(e.images) - 1
					log_line("  The attack strikes an illusory duplicate! (%d left)" % e.images)
				return {"hit": false, "total": total, "ac": ac, "note": "Mirror Image"}
	return {"hit": true, "total": total, "ac": ac, "note": ""}

# ================================================================ damage

## parts: [{"amount": int, "type": String}]. Returns the HP actually lost.
func apply_damage(t: Dictionary, parts: Array, src: Dictionary, opts := {}) -> int:
	if not alive(t):
		return 0
	var magic: bool = opts.get("magic", false) or opts.get("spell", false)
	var total = 0
	var breakdown: PackedStringArray = []
	var resist: Array = t.resist.duplicate()
	for r in mod_list(t, "resist"):
		if r is Array:
			resist.append_array(r)
		else:
			resist.append(r)
	var raging = has_tag(t, "rage")
	if raging:
		resist.append_array(["bludgeoning", "piercing", "slashing"])
		if t.features.has("totem_spirit_bear"):
			resist.append_array(["acid", "cold", "fire", "force", "lightning", "necrotic", "poison", "radiant", "thunder"])
	var immune: Array = t.immune.duplicate()
	for r in mod_list(t, "immune"):
		if r is Array:
			immune.append_array(r)
		else:
			immune.append(r)
	# Silence: nothing inside can take thunder damage.
	if in_zone_flag(t, "silence"):
		immune.append("thunder")
	var vulnerable: Array = t.vulnerable.duplicate()
	for r in mod_list(t, "vulnerable"):
		if r is Array:
			vulnerable.append_array(r)
		else:
			vulnerable.append(r)
	# Path to the Grave (Grave Domain): the next attack from the cleric or an ally that hits the cursed creature
	# deals damage it is vulnerable to (so resistance and vulnerability cancel out, PHB p.197).
	if opts.get("attack", false) and not src.is_empty():
		for e in t.effects:
			if e.get("tag", "") == "path_to_grave":
				var curser := C(str(e.get("src", "")))
				if curser.is_empty() or not hostile(curser, src):
					vulnerable = Data.DAMAGE_TYPES.duplicate()
					remove_effect(t, e.eid)
					log_line("  Path to the Grave: %s is vulnerable to this attack!" % nm(t))
				break
	# Avatar of Battle; Saint of Forge and Fire in heavy armor: resistance to nonmagical bludgeoning,
	# piercing and slashing.
	var mundane_bps_res: bool = t.get("features", {}).has("avatar_of_battle") \
		or (t.get("features", {}).has("saint_of_forge_and_fire") and t.get("heavy_armor", false))
	# Protective Bond with Expansive Bond: the protector resists the damage it took over.
	if opts.get("resist_all", false):
		resist.append_array(Data.DAMAGE_TYPES)
	# Aura of Warding (Oath of the Ancients 7th): resistance to damage from spells.
	if opts.get("spell", false) and _aura_of_warding(t):
		resist.append_array(Data.DAMAGE_TYPES)
	# Emissary of Redemption (Oath of Redemption 20th): resistance to all damage other creatures deal, unless the
	# paladin has turned on that creature.
	var redeem: bool = _redemption_shields(t, src)
	if redeem:
		resist.append_array(Data.DAMAGE_TYPES)
	# The paladin harming a creature (other than by Emissary of Redemption's own radiance) gives up the protection.
	if not src.is_empty() and src.id != t.id and not opts.get("redemption", false):
		redemption_broken(src, t)
	var ignore_res: String = opts.get("ignore_resist", "")
	parts = parts.duplicate(true)
	# Protective Bond (Peace Domain 6th): another creature of the bond teleports in and takes it all instead.
	var raw_total := 0
	for p in parts:
		raw_total += maxi(0, int(p.amount))
	if raw_total > 0 and not opts.get("bond", false) and not opts.get("protected", false):
		var guard: Dictionary = _protective_bond_guard(t, src, raw_total)
		if not guard.is_empty():
			use_reaction(guard)
			var spot: Vector2i = guard.pos
			if has_method("_free_cell_near") and dist(guard, t) > 5:
				spot = call("_free_cell_near", t.pos)
			if spot != guard.pos and has_method("teleport"):
				call("teleport", guard, spot)
			var wide: bool = _bond_src(guard).features.has("expansive_bond")
			log_line("  %s teleports beside %s and takes the blow (Protective Bond%s)." % [nm(guard), nm(t), ", with resistance" if wide else ""])
			var gopts: Dictionary = opts.duplicate()
			gopts.protected = true
			if wide:
				gopts.resist_all = true
			return apply_damage(guard, parts, src, gopts)
	# Absorb Elements: resist the triggering elemental damage and charge the next melee hit with it.
	var absorbed: String = _absorb_elements(t, parts, src)
	if absorbed != "":
		resist.append(absorbed)
	# Elemental Bane: the chosen type ignores resistance and, once a turn, deals 2d6 extra.
	for e in t.effects:
		var eb = e.get("mods", {}).get("elemental_bane", null)
		if not eb is Dictionary:
			continue
		var bt: String = str(eb.get("type", "fire"))
		resist.erase(bt)
		while bt in resist:
			resist.erase(bt)
		var key := "%s:%d" % [bt, int(s.get("turn_serial", 0))]
		if _has_type(parts, bt) and e.get("bane_turn", "") != key:
			e.bane_turn = key
			parts.append({"amount": Dice.roll(str(eb.get("dice", "2d6"))).total, "type": bt})
			log_line("  Elemental Bane flares (+%s %s)." % [str(eb.get("dice", "2d6")), bt])
	for p in parts:
		var amt: int = maxi(0, int(p.amount))
		var typ: String = p.type
		var bps = typ in ["bludgeoning", "piercing", "slashing"]
		var mundane_only: bool = t.get("mundane_resist", false) and bps
		# "Nonmagical attacks that aren't silvered": a silvered weapon gets through too (Inventory: silvered weapons).
		var gets_past: bool = magic or (opts.get("silver", false) and t.get("mundane_silver", false))
		# Flat reductions (Heavy Armor Master) come before resistance and vulnerability (PHB p.197).
		if bps and not magic and t.get("heavy_armor", false) and t.get("feats", []).has("heavy_armor_master"):
			amt = maxi(0, amt - 3)
		if typ in immune and not (mundane_only and gets_past):
			amt = 0
		elif typ in resist and typ != ignore_res and not (mundane_only and gets_past and typ in t.resist):
			amt = amt / 2
		elif mundane_bps_res and bps and not magic:
			amt = amt / 2
		if typ in vulnerable:
			amt *= 2
		total += amt
		breakdown.append("%d %s" % [amt, typ])
	# Damage-reducing reactions against attacks.
	if opts.get("attack", false) and total > 0 and conscious(t):
		if opts.get("ranged_weapon", false) and t.features.has("deflect_missiles") and can_react(t):
			var red: int = Dice.d(10) + int(t.mods.dex) + t.class_levels.get("monk", 0)
			use_reaction(t)
			total = maxi(0, total - red)
			log_line("  %s deflects the missile (-%d)." % [nm(t), red])
		elif opts.get("ranged_weapon", false) and t.get("tags", {}).has("missile_snaring") and can_react(t):
			# Gloves of Missile Snaring: 1d10 + Dexterity modifier off a ranged weapon hit.
			var red3: int = maxi(0, Dice.d(10) + int(t.mods.dex))
			use_reaction(t)
			total = maxi(0, total - red3)
			log_line("  %s snatches at the missile with the gloves (-%d)." % [nm(t), red3])
		elif t.features.has("uncanny_dodge") and can_react(t) and (total >= 8 or total >= t.hp):
			use_reaction(t)
			total = total / 2
			log_line("  %s uses Uncanny Dodge (half damage)." % nm(t))
		elif t.tags.has("stones_endurance") and can_react(t) and res_left(t, "stones_endurance") > 0 and total >= 8:
			spend_res(t, "stones_endurance")
			use_reaction(t)
			var red2: int = Dice.d(12) + int(t.mods.con)
			total = maxi(0, total - red2)
			log_line("  %s uses Stone's Endurance (-%d)." % [nm(t), red2])
		else:
			for p in allies_of(t, false):
				if "interception" in p.get("styles", []) and can_react(p) and dist(p, t) <= 5:
					use_reaction(p)
					var red3: int = Dice.d(10) + int(p.prof)
					total = maxi(0, total - red3)
					log_line("  %s intercepts the blow (-%d)." % [nm(p), red3])
					break
	if total > 0 and conscious(t) and not opts.get("bond", false):
		total = _damage_shields(t, src, total, opts)
	# Scornful Rebuke (Oath of Conquest 15th): whoever hits the paladin with an attack takes psychic damage.
	if opts.get("attack", false) and t.get("features", {}).has("scornful_rebuke") and not src.is_empty() and src.id != t.id \
			and alive(src) and conscious(t) and not is_incapacitated(t):
		log_line("  %s's scorn lashes %s (Scornful Rebuke)." % [nm(t), nm(src)])
		apply_damage(src, [{"amount": maxi(1, int(t.mods.cha)), "type": "psychic"}], t, {"magic": true})
	# Aura of the Guardian (Oath of Redemption 7th): a paladin nearby takes the damage instead, unreduced.
	if total > 0 and not opts.get("bond", false) and not opts.get("protected", false):
		var guard: Dictionary = _guardian_for(t, src, total)
		if not guard.is_empty():
			use_reaction(guard)
			log_line("  %s takes the blow meant for %s (Aura of the Guardian)." % [nm(guard), nm(t)])
			return apply_damage(guard, [{"amount": total, "type": "guardian"}], src, {"bond": true, "protected": true, "guardian": true})
	if total <= 0:
		log_line("  %s takes no damage." % nm(t))
		float_text(t.id, "0", "#bbbbbb")
		return 0
	var dealt = total
	# Arcane Ward.
	if int(t.get("ward", 0)) > 0:
		var absorb = mini(int(t.ward), total)
		t.ward = int(t.ward) - absorb
		total -= absorb
		log_line("  Arcane Ward absorbs %d." % absorb)
	if t.temp_hp > 0 and total > 0:
		var tabs = mini(int(t.temp_hp), total)
		t.temp_hp -= tabs
		total -= tabs
	# Wild Shape absorbs into the beast form.
	if not t.form.is_empty() and total > 0:
		var fh: int = t.form.hp
		if total < fh:
			t.form.hp = fh - total
			total = 0
		else:
			total -= fh
			end_wild_shape(t)
	# Taking damage keeps a rage going.
	t.rage_kept = true
	# Cloak of Displacement: the illusion falters after the wearer is hurt, until its next turn.
	if total > 0 and t.get("tags", {}).has("displacement"):
		t.displace_off = true
	var was_up: bool = t.hp > 0
	t.hp -= total
	# Harm can't drop a creature below 1 hit point.
	if opts.has("min_hp") and was_up and t.hp < int(opts.min_hp):
		t.hp = int(opts.min_hp)
	log_line("  %s takes [color=#ff8a7a]%d[/color] damage (%s)." % [nm(t), dealt, ", ".join(breakdown)])
	float_text(t.id, "-%d" % dealt, "#ff6b5b" if not opts.get("crit", false) else "#ffd166")
	# Damage ends some effects.
	remove_effects_where(t, func(e): return e.get("end_on_damage", false))
	# Phantom Steed: "the spell ends if the steed takes any damage" (it fades over the next minute).
	if t.get("phantom", false) and t.hp > 0 and has_method("_summon_expires"):
		log_line("  The blow unravels the Phantom Steed's magic.")
		call("_summon_expires", t)
	_break_sanctuary(src, t)
	# Enemies Abound: each time the target takes damage it repeats the save.
	for e in t.effects.duplicate():
		var sod = e.get("save_on_damage", null)
		if sod is Dictionary and e in t.effects and t.hp > 0:
			# Hideous Laughter: damage gives the new save advantage.
			var sod_opts := {"spell": true}
			if e.get("save_on_damage_adv", false):
				t.effects.append({"eid": "tmp_adv", "mods": {"save_adv": [str(sod.ability)]}, "name": ""})
			var shook: bool = saving_throw(t, str(sod.ability), int(sod.dc), C(e.get("src", "")), sod_opts)
			remove_effects_where(t, func(x): return x.get("eid", "") == "tmp_adv")
			if shook:
				t.effects.erase(e)
				log_line("  %s shakes off %s." % [nm(t), e.get("name", "the effect")])
				if e.get("tag", "") == "dominated":
					refresh_teams()
	# Armor of Agathys.
	if opts.get("melee", false) and not src.is_empty():
		for e in t.effects:
			if e.get("tag", "") == "armor_of_agathys" and t.temp_hp > 0:
				log_line("  Frost lashes out from %s's Armor of Agathys!" % nm(t))
				apply_damage(src, [{"amount": int(e.value), "type": "cold"}], t, {"spell": true})
		# Fire Shield: a melee hit from within 5 ft burns (or chills) the attacker.
		for e in t.effects.duplicate():
			var rt = e.get("retaliate", null)
			if rt is Dictionary and alive(src) and src.id != t.id and dist(src, t) <= 5:
				log_line("  %s's %s lashes back at %s!" % [nm(t), e.get("name", "shield"), nm(src)])
				apply_damage(src, [{"amount": Dice.roll(str(rt.get("dice", "2d8"))).total, "type": str(rt.get("type", "fire"))}], t, {"spell": true})
	# Warding Bond: the caster takes the same damage as the warded creature.
	if not opts.get("bond", false):
		for e in t.effects.duplicate():
			if e.get("tag", "") == "warding_bond":
				var cst = C(str(e.get("src", "")))
				if not cst.is_empty() and alive(cst) and cst.id != t.id and cst.hp > 0:
					log_line("  The Warding Bond passes the pain to %s." % nm(cst))
					apply_damage(cst, [{"amount": dealt, "type": "bond"}], {}, {"bond": true})
	if t.hp <= 0:
		var zopts: Dictionary = opts
		if not opts.get("radiant", false) and _has_type(parts, "radiant"):
			zopts = opts.duplicate()
			zopts.radiant = true
		_on_zero(t, src, total, zopts, was_up)
		# A rider that drops leaves the saddle; a mount that drops takes its rider down with it.
		if (t.has("mount") or t.has("rider")) and t.hp <= 0 and has_method("_mount_casualty"):
			call("_mount_casualty", t)
	elif not t.conc.is_empty() and dealt > 0:
		var dc = maxi(10, dealt / 2)
		log_line("  %s must maintain concentration (DC %d)." % [nm(t), dc])
		if not saving_throw(t, "con", dc, {}, {"concentration": true}) and not _mind_sharpener(t):
			end_concentration(t)
	# Thunderbolt Strike (Tempest Domain 6th): lightning damage pushes a Large or smaller foe up to 10 ft away.
	if not src.is_empty() and src.get("features", {}).has("thunderbolt_strike") and _has_type(parts, "lightning") and not "lightning" in immune \
			and alive(t) and hostile(src, t) and size_rank(t) <= 3 and src.has("pos") and has_method("push_creature"):
		log_line("  The thunderbolt hurls %s back." % nm(t))
		call("push_creature", t, center_of(src), 10)
	# Emissary of Redemption: a creature that hits the paladin with an attack takes radiant damage equal to half
	# the damage the paladin took.
	if opts.get("attack", false) and redeem and alive(src) and dealt / 2 > 0:
		log_line("  Radiance answers %s's blow (Emissary of Redemption)." % nm(src))
		apply_damage(src, [{"amount": dealt / 2, "type": "radiant"}], t, {"magic": true, "redemption": true})
	# Rebuke the Violent (Oath of Redemption 3rd).
	if opts.get("attack", false) and not src.is_empty() and src.id != t.id and alive(src):
		_rebuke_the_violent(t, src, dealt)
	# Compelled Duel ends when a creature friendly to its caster damages the target.
	if dealt > 0 and not src.is_empty() and src.get("id", "") != t.id:
		for e in t.effects.duplicate():
			if str(e.get("spell", "")) != "compelled_duel":
				continue
			var dueler: Dictionary = C(str(e.get("src", "")))
			if not dueler.is_empty() and dueler.id != src.get("id", "") and not hostile(src, dueler):
				end_duel(dueler, "%s damaged %s" % [str(src.get("name", "an ally")), str(t.name)])
	# Hellish Rebuke & Wrath of the Storm.
	if not src.is_empty() and src.id != t.id and conscious(t) and hostile(src, t) and alive(src):
		_damage_reactions(t, src, opts)
	# Swarming Dispersal: the swarm reforms up to 30 ft away.
	if t.get("disperse_now", false):
		t.erase("disperse_now")
		if alive(t) and has_method("_escape_to_safety"):
			call("_escape_to_safety", t, 30)
	return dealt

## Reactions that shrink damage `t` is about to take (`total`, after resistances). Returns what is left.
##   Warding Maneuver that didn't stop the hit: resistance (half). Spectral Defense (Horizon Walker 15th): the
##   ranger resists an attack's damage. Swarming Dispersal (Swarmkeeper 11th): resistance, then teleports 30 ft.
##   Song of Defense (Bladesinging 10th): a slot of level L absorbs 5 x L. Spirit Shield (Ancestral Guardian 6th):
##   a raging barbarian within 30 ft absorbs 2d6-4d6 (Vengeful Ancestors, 14th: the attacker takes that as force).
##   Protective Field (Psi Warrior 3rd): a Psionic Energy die + INT. Projected Ward (Abjuration 6th): the
##   abjurer's Arcane Ward soaks it up.
func _damage_shields(t: Dictionary, src: Dictionary, total: int, opts: Dictionary) -> int:
	var ctx := "%s is about to take %d damage." % [t.name, total]
	var att: bool = opts.get("attack", false)
	if att and t.get("ward_resist", false):
		t.erase("ward_resist")
		total = total / 2
		log_line("  %s resists the blow (Warding Maneuver)." % nm(t))
	if att and fix_ready(t, "spectral_defense") and fix_use(t, "spectral_defense", total >= 8, ctx + " Use Spectral Defense (resistance)?"):
		use_reaction(t)
		total = total / 2
		log_line("  %s shifts partly into the Ethereal (Spectral Defense)." % nm(t))
	elif fix_ready(t, "swarming_dispersal") and not src.is_empty() and src.id != t.id \
			and fix_use(t, "swarming_dispersal", total >= 8, ctx + " Use Swarming Dispersal (resistance, then teleport 30 ft)?"):
		spend_res(t, "swarming_dispersal")
		use_reaction(t)
		total = total / 2
		log_line("  %s dissolves into the swarm (Swarming Dispersal)." % nm(t))
		t.disperse_now = true   # the teleport happens after the damage (CombatEngine)
	if total > 0 and fix_ready(t, "song_of_defense"):
		var lv := 0
		for L in range(1, 10):
			if slots_free(t, L) > 0:
				lv = L
				if 5 * L >= total:
					break
		if lv > 0 and fix_use(t, "song_of_defense", total >= 10 or total >= t.hp, ctx + " Spend a level %d slot on Song of Defense (-%d)?" % [lv, 5 * lv]):
			spend_slot(t, lv)
			use_reaction(t)
			log_line("  %s's blade turns the harm (Song of Defense, -%d)." % [nm(t), 5 * lv])
			total = maxi(0, total - 5 * lv)
	if total <= 0:
		return 0
	for p in allies_of(t, false):
		if total <= 0:
			break
		if dist(p, t) > 30 or not can_see(p, t):
			continue
		if fix_ready(p, "spirit_shield") and not src.is_empty() and src.id != p.id \
				and fix_use(p, "spirit_shield", total >= 6, "%s Spirit Shield: reduce it by %dd6?" % [ctx, int(p.vals.get("spirit_shield", 2))]):
			use_reaction(p)
			var red: int = mini(total, Dice.roll("%dd6" % int(p.vals.get("spirit_shield", 2))).total)
			total -= red
			log_line("  %s's guardian spirits shield %s (-%d)." % [nm(p), nm(t), red])
			if p.features.has("vengeful_ancestors") and alive(src) and red > 0:
				log_line("  The ancestors take vengeance on %s." % nm(src))
				apply_damage(src, [{"amount": red, "type": "force"}], p, {"magic": true})
			continue
		if fix_ready(p, "projected_ward") and fix_use(p, "projected_ward", total >= 5, "%s Projected Ward: let your Arcane Ward (%d) take it?" % [ctx, int(p.ward)]):
			use_reaction(p)
			var soak: int = mini(int(p.ward), total)
			p.ward = int(p.ward) - soak
			total -= soak
			log_line("  %s's Arcane Ward shields %s (-%d)." % [nm(p), nm(t), soak])
	for p in allies_of(t):
		if total <= 0 or dist(p, t) > 30 or not fix_ready(p, "protective_field") or (p.id != t.id and not can_see(p, t)):
			continue
		var pf_bonus: int = maxi(1, int(p.mods.int))
		if fix_use(p, "protective_field", total >= 6, "%s Protective Field: spend a Psionic Energy die to reduce it by 1d%d+%d?" % [ctx, int(p.vals.get("psi_die", 6)), pf_bonus]):
			spend_res(p, "psi_dice")
			use_reaction(p)
			var pr: int = Dice.d(int(p.vals.get("psi_die", 6))) + pf_bonus
			total = maxi(0, total - pr)
			log_line("  %s's psionic field shields %s (-%d)." % [nm(p), nm(t), pr])
		break
	return total

## A weapon attack: not a spell attack and not an unarmed strike (a monster's claws and bites count).
func is_weapon_attack(atk: Dictionary) -> bool:
	return not atk.get("spell_attack", false) and not atk.get("unarmed", false)

## Aura of Warding (Oath of the Ancients 7th): a conscious paladin's aura (10 ft, 30 ft at 18th level) gives it
## and friendly creatures resistance to damage from spells.
func _aura_of_warding(t: Dictionary) -> bool:
	for p in allies_of(t):
		if p.get("features", {}).has("aura_of_warding") and conscious(p) and (p.id == t.id or dist(p, t) <= paladin_aura(p)):
			return true
	return false

## A paladin's aura radius: 10 ft, 30 ft from 18th level.
func paladin_aura(p: Dictionary) -> int:
	return 30 if int(p.get("class_levels", {}).get("paladin", 0)) >= 18 else 10

## Emissary of Redemption: does `t` resist damage from `src`? Not from itself, and not from a creature `t`
## attacked, cast a spell on or damaged since its last long rest (c.redeem_off).
func _redemption_shields(t: Dictionary, src: Dictionary) -> bool:
	return t.get("features", {}).has("emissary_of_redemption") and not src.is_empty() and src.get("id", "") != t.id \
		and not str(src.get("id", "")) in t.get("redeem_off", [])

## Emissary of Redemption: paladin `p` turned on `o` (attacked it, cast a spell on it, damaged it), so neither
## benefit works against `o` until `p`'s next long rest.
func redemption_broken(p: Dictionary, o: Dictionary) -> void:
	if not p.get("features", {}).has("emissary_of_redemption") or o.is_empty() or o.get("id", "") == p.get("id", ""):
		return
	if not p.has("redeem_off"):
		p.redeem_off = []
	if not o.id in p.redeem_off:
		p.redeem_off.append(o.id)
		log_line("  %s's Emissary of Redemption no longer shields them from %s." % [nm(p), nm(o)])

## Aura of the Guardian (Oath of Redemption 7th): which paladin (other than `t`) within its aura of `t` uses its
## reaction to take `amount` damage instead, or {}. Automatic users step in to keep `t` standing (or concentrating)
## when they would survive it; a player is asked whenever the blow matters.
func _guardian_for(t: Dictionary, src: Dictionary, amount: int) -> Dictionary:
	if not alive(t):
		return {}
	var drops: bool = int(t.hp) > 0 and amount >= int(t.hp) + int(t.temp_hp)
	var conc: bool = not t.get("conc", {}).is_empty()
	if not (drops or conc or amount >= 10):
		return {}
	for p in allies_of(t, false):
		if not p.get("features", {}).has("aura_of_the_guardian") or p.id == str(src.get("id", "")) or not can_react(p) \
				or is_incapacitated(p) or p.hp <= 0 or dist(p, t) > paladin_aura(p):
			continue
		var survives: bool = int(p.hp) + int(p.temp_hp) > amount
		var auto_rule: bool = survives and (drops or (conc and p.get("conc", {}).is_empty()))
		if fix_use(p, "aura_of_the_guardian", auto_rule, "%s is about to take %d damage%s. Take it yourself instead (it can't be reduced)?" % [t.name, amount, " (it would drop them)" if drops else ""]):
			return p
	return {}

## Rebuke the Violent (Oath of Redemption 3rd, Channel Divinity): when `src` deals damage with an attack to a
## creature other than the paladin, a paladin within 30 ft of `src` can use its reaction: `src` makes a WIS save
## and takes radiant damage equal to the damage it dealt (half on a success).
func _rebuke_the_violent(t: Dictionary, src: Dictionary, dealt: int) -> void:
	if dealt <= 0:
		return
	for p in allies_of(t, false):
		if not p.get("features", {}).has("rebuke_the_violent") or res_left(p, "channel_divinity") <= 0 or not can_react(p) \
				or p.id == src.id or not hostile(p, src) or not p.has("pos") or dist(p, src) > 30:
			continue
		if not fix_use(p, "rebuke_the_violent", dealt >= 8, "%s dealt %d damage to %s. Rebuke the Violent (Channel Divinity): WIS save, %d radiant damage (half on a success)?" % [src.name, dealt, t.name, dealt]):
			continue
		spend_res(p, "channel_divinity")
		use_reaction(p)
		log_line("%s rebukes %s's violence!" % [nm(p), nm(src)])
		var ok: bool = saving_throw(src, "wis", int(p.vals.get("cd_dc_cha", 10)), p, {"magic": true, "cd": true})
		apply_damage(src, [{"amount": dealt / 2 if ok else dealt, "type": "radiant"}], p, {"magic": true})
		return

## Protective Bond: who of `t`'s bond (within 30 ft, 60 with Expansive Bond) will use its reaction to take
## `raw` damage for it, or {}. Automatic users step in when the blow would drop `t` (or break its
## concentration) and they can take it; a player is asked whenever the hit matters.
func _protective_bond_guard(t: Dictionary, src: Dictionary, raw: int) -> Dictionary:
	if not has_tag(t, "bonded") or not alive(t):
		return {}
	var bsrc := _bond_src(t)
	if bsrc.is_empty() or not bsrc.features.has("protective_bond"):
		return {}
	var wide: bool = bsrc.features.has("expansive_bond")
	var drops: bool = raw >= maxi(0, int(t.hp)) + int(t.temp_hp)
	var conc: bool = not t.get("conc", {}).is_empty()
	var matters: bool = drops or conc or raw >= 10
	if not matters:
		return {}
	for p in bond_partners(t):
		if p.id == str(src.get("id", "")) or not can_react(p) or is_incapacitated(p) or p.hp <= 0:
			continue
		var takes: int = raw / 2 if wide else raw
		var survives: bool = int(p.hp) + int(p.temp_hp) > takes
		var auto_rule: bool = survives and (drops or (conc and p.get("conc", {}).is_empty()))
		if fix_use(p, "protective_bond", auto_rule, "%s is about to take %d damage%s. Teleport beside them and take it instead%s?" % [t.name, raw,
				" (it would drop them)" if drops else "", " (with resistance)" if wide else ""]):
			return p
	return {}

func _has_type(parts: Array, typ: String) -> bool:
	for p in parts:
		if p.type == typ:
			return true
	return false

const ABSORB_TYPES := ["acid", "cold", "fire", "lightning", "thunder"]

## Absorb Elements (reaction): when `t` takes acid, cold, fire, lightning or thunder damage it can cast
## the spell to resist that type until the start of its next turn, and its next melee hit deals an extra
## 1d6 of it per slot level. A player is asked whenever such damage comes in, whatever its source; an automatic
## caster uses it (like Shield) when an enemy's hit is worth a slot.
## Returns the absorbed type, or "".
func _absorb_elements(t: Dictionary, parts: Array, src: Dictionary = {}) -> String:
	if not fix_ready(t, "absorb_elements"):
		return ""
	var best: String = ""
	var best_amt: int = 0
	for p in parts:
		if p.type in ABSORB_TYPES and int(p.amount) > best_amt:
			best = p.type
			best_amt = int(p.amount)
	if best == "" or best in t.resist or best in t.immune:
		return ""
	var worth: bool = best_amt >= 6 and not src.is_empty() and hostile(src, t)
	if not fix_use(t, "absorb_elements", worth, "%s is about to take %d %s damage%s. Cast Absorb Elements? You take half, and your next melee hit deals 1d6 more %s." % [
			t.name, best_amt, best, (" from %s" % src.name) if src.has("name") else "", best]):
		return ""
	var lv: int = lowest_slot(t, 1)
	spend_slot(t, lv)
	use_reaction(t)
	log_line("  %s casts [b]Absorb Elements[/b], drinking in the %s!" % [nm(t), best])
	add_effect(t, {"name": "Absorb Elements", "src": t.id, "spell": "absorb_elements", "mods": {"resist": [best]}, "rounds": 1, "tick_cid": t.id, "tick_on": "start"})
	add_effect(t, {"name": "Absorbed %s" % best.capitalize(), "src": t.id, "spell": "absorb_elements", "one_hit": true, "melee_only": true,
		"mods": {"extra_damage": {"dice": "%dd6" % lv, "type": best}}, "rounds": 2, "tick_cid": t.id, "tick_on": "end"})
	return best

func _damage_reactions(t: Dictionary, src: Dictionary, opts: Dictionary) -> void:
	var near: bool = src.has("pos") and dist(t, src) <= 5
	# Retaliation (Berserker 14th): a creature within 5 ft that damages the barbarian draws a melee weapon attack.
	if near and fix_ready(t, "retaliation") and has_method("_retaliate") \
			and fix_use(t, "retaliation", true, "%s damaged %s. Strike back (Retaliation)?" % [src.name, t.name]):
		use_reaction(t)
		call("_retaliate", t, src)
		return
	# Storm's Fury (Storm Sorcery 14th): hit by a melee attack, the sorcerer deals lightning damage equal to its
	# sorcerer level, and the attacker makes a STR save or is pushed up to 20 ft away.
	if near and opts.get("melee", false) and fix_ready(t, "storms_fury") \
			and fix_use(t, "storms_fury", true, "%s hit %s in melee. Answer with Storm's Fury?" % [src.name, t.name]):
		use_reaction(t)
		log_line("%s lashes out with Storm's Fury!" % nm(t))
		apply_damage(src, [{"amount": int(t.class_levels.get("sorcerer", 14)), "type": "lightning"}], t, {"magic": true})
		if alive(src) and not saving_throw(src, "str", best_spell_dc(t), t, {"magic": true}) and has_method("push_creature"):
			call("push_creature", src, center_of(t), 20)
		return
	# Sun Shield (Sun Soul 17th): a creature that hits the monk with a melee attack takes 5 + WIS radiant damage.
	if near and opts.get("melee", false) and t.get("features", {}).has("sun_shield") and can_react(t):
		use_reaction(t)
		log_line("%s's radiance sears %s (Sun Shield)." % [nm(t), nm(src)])
		apply_damage(src, [{"amount": 5 + maxi(0, int(t.mods.wis)), "type": "radiant"}], t, {"magic": true})
		return
	# Misty Escape (Archfey 6th): after taking damage, turn invisible and teleport up to 60 ft (once per short rest).
	if fix_ready(t, "misty_escape") and has_method("_escape_to_safety") \
			and fix_use(t, "misty_escape", t.hp <= t.max_hp / 2, "%s took damage. Vanish and teleport 60 ft (Misty Escape)?" % t.name):
		spend_res(t, "misty_escape")
		use_reaction(t)
		call("_escape_to_safety", t, 60)
		add_effect(t, {"name": "Misty Escape", "cond": "invisible", "src": t.id, "breaks": true, "rounds": 2, "tick_cid": t.id, "tick_on": "start"})
		log_line("%s vanishes in a swirl of mist (Misty Escape)." % nm(t))
		return
	# Wrath of the Storm: a creature within 5 ft that the cleric can see hits it with an attack (melee or ranged).
	if t.features.has("wrath_of_the_storm") and opts.get("attack", false) and can_react(t) and res_left(t, "wrath_of_the_storm") > 0 \
			and dist(t, src) <= 5 and can_see(t, src):
		spend_res(t, "wrath_of_the_storm")
		use_reaction(t)
		# Lightning or thunder, the cleric's choice: whichever the attacker resists less.
		var typ := "lightning"
		var worst := func(k: String) -> int:
			if k in src.get("immune", []) or k in mod_list(src, "immune"): return 2
			if k in src.get("resist", []) or k in mod_list(src, "resist"): return 1
			return 0
		if int(worst.call("thunder")) < int(worst.call("lightning")):
			typ = "thunder"
		log_line("%s unleashes the Wrath of the Storm (%s)!" % [nm(t), typ])
		var ok = saving_throw(src, "dex", int(t.vals.cd_dc_wis), t, {"magic": true})
		var dmg: int = roll_storm(t, "2d8", typ, false)
		apply_damage(src, [{"amount": dmg / 2 if ok else dmg, "type": typ}], t, {"magic": true})
		return
	if fix_ready(t, "hellish_rebuke") and dist(t, src) <= 60 and can_see(t, src) \
			and fix_use(t, "hellish_rebuke", true, "%s damaged %s. Cast Hellish Rebuke? 2d10 fire, DEX save for half." % [src.name, t.name]):
		# A tiefling's racial casting (once per long rest, as a 2nd-level spell, Charisma) goes first: it costs no slot.
		var e = caster_entry(t, "warlock")
		var lv: int = lowest_slot(t, 1)
		if res_left(t, "innate_hellish_rebuke") > 0:
			spend_res(t, "innate_hellish_rebuke")
			e = caster_entry(t, "race")
			lv = int(e.get("innate_slot", {}).get("hellish_rebuke", 2))
		else:
			spend_slot(t, lv)
		use_reaction(t)
		log_line("%s casts [b]Hellish Rebuke[/b] at %s!" % [nm(t), nm(src)])
		fx("bolt", t.pos, src.pos, "#ff6a2a")
		var ok2 = saving_throw(src, "dex", int(e.get("dc", 13)), t, {"spell": true})
		var dmg2: int = Dice.roll("%dd10" % (lv + 1)).total
		apply_damage(src, [{"amount": dmg2 / 2 if ok2 else dmg2, "type": "fire"}], t, {"spell": true})

## Roll `expr` of damage type `typ`. Destructive Wrath (Tempest Domain 2nd): for lightning or thunder the
## cleric can spend Channel Divinity to deal the maximum instead of rolling. Automatic users do it for a big
## roll (9+ more than average); a player is asked when it would add 6 or more.
func roll_storm(c: Dictionary, expr: String, typ: String, crit: bool) -> int:
	if typ in ["lightning", "thunder"] and destructive_wrath_ok(c, expr, crit):
		var mx: int = Dice.roll(expr, {"crit": crit, "max": true}).total
		log_line("  %s calls on Destructive Wrath: %d %s damage." % [nm(c), mx, typ])
		return mx
	return Dice.roll(expr, {"crit": crit}).total

## Whether `c` spends Channel Divinity on Destructive Wrath for a roll of `expr` (asks a player first).
func destructive_wrath_ok(c: Dictionary, expr: String, crit: bool) -> bool:
	if not c.get("features", {}).has("destructive_wrath") or res_left(c, "channel_divinity") <= 0:
		return false
	var mx: int = Dice.roll(expr, {"crit": crit, "max": true}).total
	var gain: float = mx - Dice.average(Dice.scale_dice(expr, 2) if crit else expr)
	if gain < 6.0:
		return false
	if not fix_use(c, "destructive_wrath", gain >= 9.0, "%s is about to roll %s%s lightning/thunder damage. Deal the maximum (%d) instead?" % [c.name, expr, " (critical)" if crit else "", mx]):
		return false
	spend_res(c, "channel_divinity")
	return true

## Destroy a creature outright (Destroy Undead): no damage roll, and nothing like Undead Fortitude,
## Death Ward or Relentless Endurance keeps it standing.
func destroy_creature(t: Dictionary, src: Dictionary) -> void:
	if not alive(t):
		return
	t.hp = 0
	_on_zero(t, src, 0, {"destroy": true}, true)
	if (t.has("mount") or t.has("rider")) and has_method("_mount_casualty"):
		call("_mount_casualty", t)

func _on_zero(t: Dictionary, src: Dictionary, overflow: int, opts: Dictionary, was_up: bool) -> void:
	if opts.get("destroy", false):
		if t.kind == "pc":
			_kill(t, "destroyed")
			return
	# Abilities that keep a creature standing.
	for e in (t.effects if not opts.get("destroy", false) else []):
		if was_up and e.get("mods", {}).get("death_ward", false):
			t.effects.erase(e)
			t.hp = 1
			log_line("  %s is saved by Death Ward and drops to 1 HP instead!" % nm(t))
			float_text(t.id, "Death Ward", "#ffd166")
			return
	var can_cling: bool = not opts.get("destroy", false)
	if can_cling and was_up and t.tags.has("relentless_endurance") and res_left(t, "relentless_endurance") > 0 and t.hp > -t.max_hp:
		spend_res(t, "relentless_endurance")
		t.hp = 1
		log_line("  %s refuses to fall! (Relentless Endurance)" % nm(t))
		float_text(t.id, "Relentless!", "#ffd166")
		return
	# Undying Sentinel (Oath of the Ancients 15th): once per long rest, drop to 1 HP instead (not if killed outright).
	if can_cling and was_up and t.get("features", {}).has("undying_sentinel") and res_left(t, "undying_sentinel") > 0 and t.hp > -t.max_hp:
		spend_res(t, "undying_sentinel")
		t.hp = 1
		log_line("  %s will not fall! (Undying Sentinel)" % nm(t))
		float_text(t.id, "Undying!", "#ffd166")
		return
	# Gift of the Protectors (Pact of the Tome invocation): an ally named in the Book of Shadows drops to 1 HP instead.
	if can_cling and was_up and t.get("kind", "") == "pc" and t.hp > -t.max_hp and protectors_gift(t):
		float_text(t.id, "Protected!", "#c8a0ff")
		return
	if can_cling and t.features.has("relentless_rage") and has_tag(t, "rage"):
		var dc = 10 + 5 * int(t.get("rr_uses", 0))
		t.rr_uses = int(t.get("rr_uses", 0)) + 1
		if saving_throw(t, "con", dc, {}, {}):
			t.hp = 1
			log_line("  %s keeps fighting through sheer rage!" % nm(t))
			return
	# Strength of the Grave (Shadow Magic 1st): once per long rest, a CHA save (DC 5 + the damage) to drop to 1 HP
	# instead, unless the damage was radiant or a critical hit.
	if can_cling and was_up and res_left(t, "strength_of_the_grave") > 0 and not opts.get("crit", false) and not opts.get("radiant", false):
		spend_res(t, "strength_of_the_grave")
		if saving_throw(t, "cha", 5 + overflow, {}, {}):
			t.hp = 1
			log_line("  %s clings to life (Strength of the Grave)!" % nm(t))
			float_text(t.id, "Grave!", "#b48cff")
			return
	# Rage Beyond Death (Zealot 14th): a raging zealot drops to 0 HP but keeps fighting.
	if can_cling and was_up and t.kind == "pc" and t.features.has("rage_beyond_death") and has_tag(t, "rage") and -t.hp < t.max_hp:
		t.hp = 0
		t.death = {"s": 0, "f": 0, "stable": false, "dead": false}
		t.beyond = true
		log_line("  [color=#ffd166]%s is at 0 HP but rages on (Rage Beyond Death)![/color]" % nm(t))
		float_text(t.id, "Beyond Death!", "#ffd166")
		return
	# Undead Fortitude: not against radiant damage (from a spell or a weapon) or a critical hit.
	if can_cling and t.tags.has("undead_fortitude") and not opts.get("crit", false) and not opts.get("radiant", false):
		if saving_throw(t, "con", 5 + overflow, {}, {}):
			t.hp = 1
			log_line("  %s staggers but rises again (Undead Fortitude)!" % nm(t))
			return
	# Knocking a creature out (PHB p.198): an attacker set to "Knock out" who drops it with a melee attack leaves it
	# unconscious and stable at 0 hit points instead of dying. Nothing to knock out in a familiar or a steed.
	if was_up and can_cling and opts.get("attack", false) and opts.get("melee", false) and not src.is_empty() \
			and src.get("toggles", {}).get("knockout", false) and not t.get("vanishes", false):
		_knock_out(t, src)
		_on_kill(src, t, opts)
		return
	end_concentration(t, true)
	# Vow of Enmity lasts until its target drops to 0 hit points.
	remove_effects_where(t, func(e): return e.get("tag", "") == "vow_of_enmity")
	if t.kind == "pc":
		if not was_up:
			# Damage while already down: death save failures.
			if -t.hp >= t.max_hp:
				_kill(t, "massive damage")
				return
			t.death.f += 2 if opts.get("crit", false) else 1
			# Taking damage ends stability: the creature is dying again.
			t.death.stable = false
			t.hp = 0
			log_line("  %s suffers a death save failure (%d/3)." % [nm(t), t.death.f])
			if t.death.f >= 3:
				_kill(t, "death saves")
			return
		if -t.hp >= t.max_hp:
			_kill(t, "massive damage")
			return
		t.hp = 0
		t.death = {"s": 0, "f": 0, "stable": false, "dead": false}
		t.form = {}
		# Sacred Weapon ends when the paladin falls unconscious.
		remove_effects_where(t, func(e): return e.get("tag", "") in ["rage", "bladesong", "wild_shape", "sacred_weapon"])
		log_line("  [color=#ff5050]%s falls unconscious![/color]" % nm(t))
		# Falling unconscious knocks a creature prone, and it is still prone when it comes round.
		add_effect(t, {"name": "Prone", "cond": "prone", "src": t.id, "rounds": 9999, "tick_cid": "none"})
		drop_held_stones(t)
		float_text(t.id, "Down!", "#ff5050")
	else:
		t.hp = 0
		t.dead = true
		# Ranger's Companion: a new beast only after the ranger's next long rest.
		if t.get("beast_companion", false):
			var rgr: Dictionary = C(str(t.get("summoner", "")))
			if not rgr.is_empty():
				rgr.companion_lost = true
		if t.get("vanishes", false):
			# A familiar or conjured steed has no body to leave: it is gone (and taken off the map: `gone`).
			t.gone = true
			log_line("  [color=#c8a0ff]%s vanishes.[/color]" % nm(t))
			float_text(t.id, "Vanishes", "#c8a0ff")
		else:
			log_line("  [color=#ff5050]%s is slain![/color]" % nm(t))
			float_text(t.id, "Slain", "#ff5050")
		drop_held_stones(t)
		end_concentration(t, true)
		for o in all_combatants():
			if o.get("summoner", "") == t.id:
				drop_held_stones(o)
				o.dead = true
		_keeper_of_souls(t)
	if not src.is_empty():
		_on_kill(src, t, opts)

## Knocked out at 0 hit points: unconscious and stable. A character makes no death saves; a monster or NPC lies
## there (its turns are skipped) until healed, which wakes it ("until_healed").
## Is `c` a monster lying knocked out (see _knock_out)? A rest wakes it (CombatEngine.begin_short_rest / long_rest).
func knocked_out(c: Dictionary) -> bool:
	return c.get("effects", []).any(func(e): return e.get("tag", "") == "knocked_out")

func _knock_out(t: Dictionary, src: Dictionary) -> void:
	t.hp = 0
	end_concentration(t, true)
	remove_effects_where(t, func(e): return e.get("tag", "") == "vow_of_enmity")
	if t.kind == "pc":
		t.death = {"s": 0, "f": 0, "stable": true, "dead": false}
		t.form = {}
		remove_effects_where(t, func(e): return e.get("tag", "") in ["rage", "bladesong", "wild_shape", "sacred_weapon"])
	else:
		add_effect(t, {"name": "Knocked out", "cond": "unconscious", "tag": "knocked_out", "src": src.id, "rounds": 99999, "tick_cid": "none", "until_healed": true})
	add_effect(t, {"name": "Prone", "cond": "prone", "src": t.id, "rounds": 9999, "tick_cid": "none"})
	drop_held_stones(t)
	log_line("  [color=#ffb347]%s knocks %s out: unconscious, but stable.[/color]" % [nm(src), nm(t)])
	float_text(t.id, "Knocked out", "#ffb347")

## Keeper of Souls (Grave Domain 17th): once a round, when an enemy the cleric can see dies within 60 ft, the
## cleric or a creature of its choice within 60 ft (the most hurt ally) regains HP equal to the dead creature's
## number of Hit Dice. Not from constructs or undead, and not while the cleric is incapacitated.
func _keeper_of_souls(t: Dictionary) -> void:
	if str(t.get("type", "")) in ["construct", "undead"]:
		return
	for p in all_combatants():
		if not p.get("features", {}).has("keeper_of_souls") or not conscious(p) or is_incapacitated(p) or not hostile(p, t):
			continue
		if int(p.get("keeper_round", -1)) == int(s.get("round", 0)) and s.get("in_combat", false):
			continue
		if dist(p, t) > 60 or not can_see(p, t):
			continue
		var hd: int = hit_dice_count(t)
		var best: Dictionary = {}
		for o in allies_of(p):
			if alive(o) and not o.death.get("dead", false) and dist(p, o) <= 60 and int(o.hp) < eff_max_hp(o) \
					and (best.is_empty() or float(maxi(0, o.hp)) / maxi(1, o.max_hp) < float(maxi(0, best.hp)) / maxi(1, best.max_hp)):
				best = o
		if best.is_empty() or hd <= 0:
			continue
		p.keeper_round = int(s.get("round", 0))
		log_line("  %s draws the departing life of %s into %s (Keeper of Souls)." % [nm(p), nm(t), nm(best)])
		heal_creature(best, hd, p, "Keeper of Souls")

## A creature's number of Hit Dice: a monster's from its stat block, a character's level.
func hit_dice_count(t: Dictionary) -> int:
	if str(t.get("monster_id", "")) != "":
		var expr := str(Data.monster(str(t.monster_id)).get("hit_dice", ""))
		var n := 0
		for term in Dice.parse(expr):
			if term.has("n"):
				n += absi(int(term.n))
		if n > 0:
			return n
	return maxi(1, int(t.get("level", 1)))

func _kill(t: Dictionary, why: String) -> void:
	# Rage Beyond Death: failed death saves don't kill a raging zealot until its rage ends.
	if beyond_death(t) and why.contains("death saves"):
		t.death.f = 3
		log_line("  %s should be dead, but the rage holds death back!" % nm(t))
		return
	# Wild Magic Surge (second life): back at once, as if by Reincarnate.
	if has_tag(t, "surge_reincarnate"):
		remove_effects_where(t, func(e): return e.get("tag", "") == "surge_reincarnate")
		t.hp = eff_max_hp(t)
		t.death = {"s": 0, "f": 0, "stable": false, "dead": false}
		log_line("[color=#c8a0ff]%s dies, and wild magic weaves them a new body (Reincarnate)![/color]" % nm(t))
		return
	t.hp = 0
	t.death.dead = true
	t.death.died_at = int(s.get("clock", 0))
	log_line("  [color=#ff3030]%s has died (%s).[/color]" % [nm(t), why])
	float_text(t.id, "Dead", "#ff3030")

func _on_kill(src: Dictionary, t: Dictionary, opts: Dictionary) -> void:
	if not hostile(src, t):
		return
	if src.features.has("dark_ones_blessing"):
		var thp: int = maxi(1, int(src.mods.cha) + src.class_levels.get("warlock", 0))
		if thp > src.temp_hp:
			src.temp_hp = thp
			log_line("  %s gains %d temp HP (Dark One's Blessing)." % [nm(src), thp])
	if src.features.has("grim_harvest") and opts.get("spell_level", 0) > 0:
		var lvl: int = opts.spell_level
		var heal: int = lvl * (3 if opts.get("school", "") == "necromancy" else 2)
		heal_creature(src, heal, src, "Grim Harvest")
	for e in t.effects:
		if e.get("tag", "") == "hexblade_curse" and e.get("src", "") == src.id:
			heal_creature(src, maxi(1, src.class_levels.get("warlock", 0) + int(src.mods.cha)), src, "Hexblade's Curse")
	if src.get("turn", {}).size() > 0:
		src.turn["killed"] = true

## Revivify: a creature that died within the last minute (10 rounds of game time).
func revivable(t: Dictionary) -> bool:
	if t.is_empty() or t.get("dead", false) or not t.death.get("dead", false):
		return false
	return int(s.get("clock", 0)) - int(t.death.get("died_at", s.get("clock", 0))) <= 10

func heal_creature(t: Dictionary, amount: int, src: Dictionary, why := "") -> int:
	if t.death.dead or t.dead:
		return 0
	if mod_any(t, "no_heal"):
		log_line("  %s can't regain hit points right now." % nm(t))
		return 0
	var before: int = t.hp
	t.hp = mini(eff_max_hp(t), maxi(t.hp, 0) + amount)
	var gained: int = t.hp - maxi(before, 0)
	if before <= 0 and t.hp > 0:
		t.death = {"s": 0, "f": 0, "stable": false, "dead": false}
		log_line("  %s regains consciousness!" % nm(t))
	# Effects that last until the creature regains a hit point (a caltrop in the foot).
	if gained > 0:
		remove_effects_where(t, func(e): return e.get("until_healed", false))
	log_line("  %s regains [color=#7fdc7f]%d[/color] HP%s." % [nm(t), gained, (" (" + why + ")") if why != "" else ""])
	float_text(t.id, "+%d" % gained, "#7fdc7f")
	return gained

func grant_temp_hp(t: Dictionary, amount: int, why := "") -> void:
	if amount > t.temp_hp:
		t.temp_hp = amount
		log_line("  %s gains %d temporary HP%s." % [nm(t), amount, (" (" + why + ")") if why != "" else ""])
		float_text(t.id, "+%d temp" % amount, "#8fd0ff")

# ---------------------------------------------------------------- pact boons: talisman, Gift of the Protectors
# (the rest is in CombatEngine "pact boons")

## The warlock whose talisman `t` wears ({} if none).
func talisman_of(t: Dictionary) -> Dictionary:
	for w in all_combatants():
		if str(w.get("pact_boon", "")) == "talisman" and str(w.get("talisman_on", w.id)) == str(t.get("id", "")) and alive(w):
			return w
	return {}

## The talisman on a failed ability check (or, with Protection of the Talisman, a failed save): add a d4 when it
## could turn the roll around (need: what the roll is short by). Returns the d4 added, 0 if none was used.
func talisman_d4(t: Dictionary, need: int, save := false) -> int:
	if need <= 0 or need > 4:
		return 0
	var w: Dictionary = talisman_of(t)
	var rid := "talisman_protection" if save else "talisman"
	if w.is_empty() or res_left(w, rid) <= 0:
		return 0
	spend_res(w, rid)
	var d: int = Dice.d(4)
	log_line("  %s's talisman adds %d (%s)." % [nm(t), d, "Protection of the Talisman" if save else "Pact of the Talisman"])
	return d

## Gift of the Protectors: a creature (an ally of the warlock: their names are in its Book of Shadows) dropping to
## 0 hit points without being killed outright drops to 1 instead, once per long rest. Returns true if it saved them.
func protectors_gift(t: Dictionary) -> bool:
	for w in all_combatants():
		if not "gift_of_the_protectors" in w.get("invocations", []) or res_left(w, "gift_of_the_protectors") <= 0 or hostile(w, t) or not alive(w):
			continue
		spend_res(w, "gift_of_the_protectors")
		t.hp = 1
		log_line("[color=#c8a0ff]%s's name in %s's Book of Shadows holds: %s drops to 1 hit point instead (Gift of the Protectors).[/color]" % [nm(t), nm(w), nm(t)])
		return true
	return false


# ---------------------------------------------------------------- monster reactions: Parry
# (Legendary actions and the other reactions are in CombatEngine "legendary actions and monster reactions".)

## The AC a creature's Parry reaction would add against attacker `a` now (0 if it has none or can't use it): it
## needs its reaction, to see the attacker, and a melee weapon attack of its own. Stat blocks say
## {"kind": "parry", "ac": N}; older ones name it "Parry" with "Adds N to AC" in the text.
func parry_bonus(t: Dictionary, a: Dictionary) -> int:
	if not can_react(t) or int(t.get("hp", 0)) <= 0:
		return 0
	var n := 0
	for r in t.get("reactions_desc", []):
		if not r is Dictionary:
			continue
		if str(r.get("kind", "")) == "parry":
			n = maxi(n, int(r.get("ac", 2)))
		elif str(r.get("name", "")).to_lower() == "parry":
			var m := RegEx.create_from_string("[Aa]dds ([0-9]+) to (its )?AC").search(str(r.get("desc", "")))
			if m != null:
				n = maxi(n, int(m.get_string(1)))
	if n <= 0 or not can_see(t, a):
		return 0
	if not t.get("attacks", []).any(func(x): return x.get("melee", false)):
		return 0
	return n
