class_name Lighting
extends RefCounted
## Light and darkness (PHB p.183-185).
##
## state.light is the ambient light the DM sets for the map:
##   "bright"   - a lit room or an overcast day (the default: nothing is obscured)
##   "daylight" - direct sunlight: bright, and creatures with Sunlight Sensitivity suffer for it
##   "dim"      - twilight, moonlight, a gloomy cave mouth: lightly obscured
##   "dark"     - an unlit dungeon or a moonless night: heavily obscured
## Light sources add bright light out to one radius and dim light for as far again: torches, lanterns and
## candles carried by creatures, burning torches lying on the map, glowing magic weapons, and light spells
## (Light, Continual Flame, Dancing Lights, Daylight, Flaming Sphere). Walls stop light.
## Magical darkness (the Darkness spell: zones with obscure == "darkness") can't be lit at all; Daylight
## dispels it when cast, and Darkness dispels light spells of 2nd level or lower that it overlaps.
##
## Seeing (PHB p.183): a creature can't see anything in darkness (heavily obscured, so it is effectively
## blinded toward it: attacks against what it can't see have disadvantage, attacks from it have advantage,
## and spells that need "a creature you can see" can't target it). Dim light is lightly obscured:
## disadvantage on Wisdom (Perception) checks that rely on sight (-5 to passive Perception).
## Darkvision: within its range, darkness counts as dim light and dim light as bright (not magical darkness).
## Blindsight sees anything within its range; truesight sees in normal and magical darkness within its range;
## a warlock's Devil's Sight sees normally in any darkness out to 120 ft.

const DARK := 0
const DIM := 1
const BRIGHT := 2
const AMBIENTS := ["bright", "daylight", "dim", "dark"]
const LABELS := {"bright": "Bright light", "daylight": "Daylight (direct sunlight)", "dim": "Dim light", "dark": "Darkness"}

static var _cache := {}
static var _sense_re := {}   # compiled "<sense> <feet>" patterns (sense_ft)

static func ambient_name(s: Dictionary) -> String:
	var a := str(s.get("light", "bright"))
	return a if a in AMBIENTS else "bright"

## The ambient light level: DARK, DIM or BRIGHT.
static func ambient(s: Dictionary) -> int:
	match ambient_name(s):
		"dark": return DARK
		"dim": return DIM
	return BRIGHT

## Direct sunlight (Sunlight Sensitivity).
static func sunlit(s: Dictionary) -> bool:
	return ambient_name(s) == "daylight"

# ================================================================ senses

## The creature's senses text, with any granted by effects (the Darkvision spell: an effect's "senses").
static func senses_text(c: Dictionary) -> String:
	var t := str(c.get("senses", ""))
	for e in c.get("effects", []):
		if str(e.get("senses", "")) != "":
			t += ", " + str(e.senses)
	return t.to_lower()

## The best range in feet of `sense` (darkvision, blindsight, truesight...), 0 without it.
static func sense_ft(c: Dictionary, sense: String) -> int:
	var re: RegEx = _sense_re.get(sense, null)
	if re == null:
		re = RegEx.new()
		re.compile(sense + "\\s*(\\d+)")
		_sense_re[sense] = re
	var best := 0
	for m in re.search_all(senses_text(c)):
		best = maxi(best, int(m.get_string(1)))
	return best

static func _devils_sight(c: Dictionary) -> bool:
	return devils_sight(c)

## Sees normally in darkness, magical or not, out to 120 ft: the Devil's Sight invocation, or the Visage of the
## Astral Self (Astral Self monk 6th) while it lasts.
static func devils_sight(c: Dictionary) -> bool:
	if "devils_sight" in c.get("invocations", []):
		return true
	for e in c.get("effects", []):
		if e.get("tag", "") == "astral_visage":
			return true
	return false

# ================================================================ sources

## Every light on the map: [{"pos": Vector2i, "cells": [origin cells], "bright": ft, "ft": ft (bright + dim),
## "cone": bool, "dir": Vector2i, "spell": spell id or "", "level": spell level, "owner": creature id or "",
## "eid"/"zid": what to remove to dispel it}].
static func sources(eng: EngineBase) -> Array:
	var out: Array = []
	for c in eng.all_combatants():
		if not c.has("pos"):
			continue
		# (What it carries is looked at first: most creatures have no light, and whether they are alive and here
		# is asked only of those that do.)
		var srcs: Array = Inventory.light_sources(c)
		if srcs.is_empty() and not c.get("effects", []).any(func(e): return e.get("tag", "") == "manifest_mind"):
			continue
		if not eng.alive(c) or eng.rope_space(c) != "":
			continue
		var f = c.get("facing", [1, 0])
		var dir := Vector2i(int(f[0]), int(f[1])) if f is Array and f.size() == 2 and (int(f[0]) != 0 or int(f[1]) != 0) else Vector2i(1, 0)
		for src in srcs:
			out.append({"pos": c.pos, "cells": eng.occupied_cells(c), "ft": int(src.ft), "bright": int(src.get("bright", int(src.ft) / 2)),
				"cone": bool(src.get("cone", false)), "dir": dir, "spell": str(src.get("spell", "")), "level": int(src.get("level", 0)),
				"owner": c.id, "eid": str(src.get("eid", ""))})
		# Manifest Mind (Order of Scribes): the spectral mind sheds dim light in a 10-ft radius where it hovers.
		for e in c.get("effects", []):
			if e.get("tag", "") == "manifest_mind" and e.get("pos", null) is Vector2i:
				out.append({"pos": e.pos, "cells": [e.pos], "ft": 10, "bright": 0, "cone": false, "dir": Vector2i(1, 0), "spell": "", "level": 0, "owner": c.id})
	for z in eng.s.get("zones", []):
		var li = z.get("data", {}).get("light", null)
		if not li is Dictionary or not z.get("center", null) is Vector2i:
			continue
		var sp: Dictionary = Data.spell(str(z.get("spell", "")))
		out.append({"pos": z.center, "cells": [z.center], "ft": int(li.get("ft", 40)), "bright": int(li.get("bright", int(li.get("ft", 40)) / 2)),
			"cone": false, "dir": Vector2i(1, 0), "spell": str(z.get("spell", "")), "level": int(sp.get("level", 0)) + int(z.get("upl", 0)),
			"owner": "", "zid": str(z.get("zid", ""))})
	# A burning torch dropped on the floor (map objects) still burns: bright 20 ft, dim 20 ft more.
	for o in eng.s.get("objects", []):
		if str(o.get("k", "")) == "torch" and o.get("pos", null) is Vector2i and int(o.get("hp", 1)) > 0 and not o.get("out", false):
			out.append({"pos": o.pos, "cells": [o.pos], "ft": 40, "bright": 20, "cone": false, "dir": Vector2i(1, 0), "spell": "", "level": 0, "owner": ""})
		# A lamp, brazier or sconce fixed to its square (MapObjects "lamps"; also lights from a VTT file).
		elif MapObjects.lamp_lit(o) and o.get("pos", null) is Vector2i:
			out.append({"pos": o.pos, "cells": [o.pos], "ft": int(o.bright) + int(o.dim), "bright": int(o.bright), "cone": false, "dir": Vector2i(1, 0),
				"spell": "", "level": 0, "owner": ""})
	return out

# ================================================================ the light map

## Cells of magical darkness (a w*h byte mask).
static func magic_dark_mask(eng: EngineBase) -> PackedByteArray:
	var s: Dictionary = eng.s
	var w: int = s.w
	var out := PackedByteArray()
	out.resize(w * int(s.h))
	for z in s.get("zones", []):
		if str(z.get("data", {}).get("obscure", "")) == "darkness":
			for q in z.cells:
				if eng.in_bounds(q):
					out[q.y * w + q.x] = 1
	return out

## {"grid": light level of every cell (ambient + sources, magical darkness 0), "lit": light from sources alone,
## "magic": magical darkness mask}. Cached on everything that can change it.
static func maps(eng: EngineBase) -> Dictionary:
	# Inside a read-only spell (EngineBase.memo_open) only the acting creature's square can change: the map is
	# reused while the creatures that carry lights stand where they stood.
	if eng.memo_depth > 0:
		var sk := _scope_key(eng)
		var kept = eng.memo.get(sk)
		if kept != null:
			if EngineBase.memo_check:
				EngineBase.memo_verify("light map", kept, _maps(eng))
			return kept
		var made := _maps(eng)
		eng.memo[sk] = made
		return made
	return _maps(eng)

## What the light map depends on that may change inside a read-only spell: the squares and facing of the
## creatures that carry a light (worked out once per spell; nothing else changes in one).
static func _scope_key(eng: EngineBase) -> Array:
	var owners = eng.memo.get("light_owners")
	if owners == null:
		var seen := {}
		for l in sources(eng):
			if str(l.owner) != "":
				seen[str(l.owner)] = true
		owners = seen.keys()
		eng.memo["light_owners"] = owners
	var k: Array = ["light"]
	for id in owners:
		var c: Dictionary = eng.C(id)
		k.append(c.get("pos"))
		k.append(c.get("facing"))
	return k

static func _maps(eng: EngineBase) -> Dictionary:
	var s: Dictionary = eng.s
	var w: int = s.w
	var h: int = s.h
	var ls := sources(eng)
	var key := "%s|%d|%d|%d|%d|%s" % [ambient_name(s), w, h, hash(s.cells), Fog._zone_hash(s), str(ls)]
	if _cache.has(key):
		return _cache[key]
	var n := w * h
	var magic := magic_dark_mask(eng)
	var lit := PackedByteArray()
	lit.resize(n)
	if not ls.is_empty():
		var opaque := Fog.opacity(eng, true)
		for l in ls:
			for band in [[int(l.ft) / 5, DIM], [int(l.bright) / 5, BRIGHT]]:
				var r: int = band[0]
				if r <= 0 and band[1] == BRIGHT:
					continue
				var m := PackedByteArray()
				m.resize(n)
				for q in l.cells:
					if eng.in_bounds(q):
						m[q.y * w + q.x] = 1
						if r > 0:
							Fog._shadowcast(m, opaque, w, h, q, r)
				if l.cone:
					_cone_clip(m, w, l.pos, l.dir)
				for i in n:
					if m[i] and lit[i] < band[1]:
						lit[i] = band[1]
	var grid := PackedByteArray()
	grid.resize(n)
	grid.fill(ambient(s))
	for i in n:
		if magic[i]:
			grid[i] = DARK
			lit[i] = DARK
		elif lit[i] > grid[i]:
			grid[i] = lit[i]
	var out := {"grid": grid, "lit": lit, "magic": magic}
	if _cache.size() > 256:
		_cache.clear()
	_cache[key] = out
	return out

## A bullseye lantern lights only a cone in front of it (as wide as it is long, PHB p.153).
static func _cone_clip(m: PackedByteArray, w: int, pos: Vector2i, dir_i: Vector2i) -> void:
	var o: Vector2 = Vector2(pos) + Vector2(0.5, 0.5)
	var dir := Vector2(dir_i).normalized()
	var half := atan(0.5) + 0.05
	for i in m.size():
		if not m[i]:
			continue
		var v := Vector2(i % w, i / w) + Vector2(0.5, 0.5) - o
		if v.length() > 0.75 and absf(v.angle_to(dir)) > half + 0.45 / maxf(v.length(), 0.5):
			m[i] = 0

## Whether `c` carries a light that shines one way (a bullseye lantern), so which way it faces matters.
static func has_beam(c: Dictionary) -> bool:
	return Inventory.light_sources(c).any(func(src): return bool(src.get("cone", false)))

## The cells `c`'s beams would light if it turned toward cell `toward` (the aiming preview), walls respected.
static func beam_cells(eng: EngineBase, c: Dictionary, toward: Vector2i) -> Array:
	var out: Array = []
	if not c.has("pos") or toward == c.pos:
		return out
	var s: Dictionary = eng.s
	var w: int = s.w
	var h: int = s.h
	var f: Array = CombatEngine.aim_vector(toward - c.pos)
	var dir := Vector2i(int(f[0]), int(f[1]))
	var m := PackedByteArray()
	m.resize(w * h)
	var opaque := Fog.opacity(eng, true)
	for src in Inventory.light_sources(c):
		if not bool(src.get("cone", false)):
			continue
		var one := PackedByteArray()
		one.resize(w * h)
		for q in eng.occupied_cells(c):
			if eng.in_bounds(q):
				one[q.y * w + q.x] = 1
				Fog._shadowcast(one, opaque, w, h, q, int(src.ft) / 5)
		_cone_clip(one, w, c.pos, dir)
		for i in one.size():
			if one[i]:
				m[i] = 1
	for i in m.size():
		if m[i]:
			out.append(Vector2i(i % w, i / w))
	return out

static func grid(eng: EngineBase) -> PackedByteArray:
	return maps(eng).grid

## The light grid as `viewers` perceive it, for shading the map on their screen: within darkvision darkness
## counts as dim and dim as bright (not magical darkness); blindsight, truesight and Devil's Sight (120 ft)
## see everything in range as bright, as seen_level does. Blinded or downed creatures add nothing.
static func view_grid(eng: EngineBase, viewers: Array) -> PackedByteArray:
	var base: PackedByteArray = grid(eng)
	var out := base.duplicate()
	var magic: PackedByteArray = maps(eng).magic
	var w: int = int(eng.s.w)
	var h: int = int(eng.s.h)
	for o in viewers:
		if not o.has("pos") or not Fog.can_look(eng, o) or eng.has_cond(o, "blinded"):
			continue
		var dv := sense_ft(o, "darkvision") / 5
		var clear := maxi(sense_ft(o, "blindsight"), sense_ft(o, "truesight")) / 5   # bright, even magic dark
		var ds := 24 if _devils_sight(o) else 0
		var reach := maxi(dv, maxi(clear, ds))
		if reach <= 0:
			continue
		var cells: Array = eng.occupied_cells(o)
		var lo: Vector2i = cells[0]
		var hi: Vector2i = cells[0]
		for q in cells:
			lo = Vector2i(mini(lo.x, q.x), mini(lo.y, q.y))
			hi = Vector2i(maxi(hi.x, q.x), maxi(hi.y, q.y))
		for y in range(maxi(0, lo.y - reach), mini(h, hi.y + reach + 1)):
			var dy: int = maxi(0, maxi(lo.y - y, y - hi.y))
			for x in range(maxi(0, lo.x - reach), mini(w, hi.x + reach + 1)):
				var d: int = maxi(dy, maxi(0, maxi(lo.x - x, x - hi.x)))   # grid distance in squares
				var i := y * w + x
				if out[i] == BRIGHT:
					continue
				var lv: int = base[i]
				if d <= clear or d <= ds:
					lv = BRIGHT
				elif magic[i] == 1:
					continue
				elif d <= dv:
					lv = mini(BRIGHT, lv + 1)
				out[i] = maxi(out[i], lv)
	return out

## The light level on cell p.
static func level_at(eng: EngineBase, p: Vector2i) -> int:
	if not eng.in_bounds(p):
		return ambient(eng.s)
	return grid(eng)[p.y * int(eng.s.w) + p.x]

static func is_magic_dark(eng: EngineBase, p: Vector2i) -> bool:
	return eng.in_bounds(p) and maps(eng).magic[p.y * int(eng.s.w) + p.x] == 1

## Whether the whole map is plainly lit (no light rules to apply): skips the work in the common case.
static func all_bright(eng: EngineBase) -> bool:
	if ambient(eng.s) != BRIGHT:
		return false
	for z in eng.s.get("zones", []):
		if str(z.get("data", {}).get("obscure", "")) == "darkness":
			return false
	return true

# ================================================================ what a creature sees

## How well `o` sees cell p: DARK (can't see it), DIM (lightly obscured) or BRIGHT, after its senses.
static func seen_level(eng: EngineBase, o: Dictionary, p: Vector2i) -> int:
	if all_bright(eng) or not o.has("pos"):
		return BRIGHT
	return _seen_level(eng, {}, o, p)

## seen_level once the plainly-lit case is ruled out. `m`: the light map (maps) if already fetched, else {} (it is
## fetched only if needed, once).
static func _seen_level(eng: EngineBase, m: Dictionary, o: Dictionary, p: Vector2i) -> int:
	var d: int = eng.dist_to_cell(o, p)
	if sense_ft(o, "blindsight") >= d:
		return BRIGHT
	var true_ft := sense_ft(o, "truesight")
	if m.is_empty():
		m = maps(eng)
	var inside: bool = eng.in_bounds(p)
	var i: int = p.y * int(eng.s.w) + p.x
	if inside and m.magic[i] == 1:
		return BRIGHT if true_ft >= d or (_devils_sight(o) and d <= 120) else DARK
	var lv: int = m.grid[i] if inside else ambient(eng.s)
	if lv == BRIGHT or true_ft >= d or (_devils_sight(o) and d <= 120):
		return BRIGHT
	if sense_ft(o, "darkvision") >= d:
		lv += 1
	return lv

## The best light `o` sees creature t in (any cell it fills).
static func creature_level(eng: EngineBase, o: Dictionary, t: Dictionary) -> int:
	if all_bright(eng) or not t.has("pos") or not o.has("pos"):
		return BRIGHT
	var m: Dictionary = maps(eng)
	var best := DARK
	for q in eng.occupied_cells(t):
		best = maxi(best, _seen_level(eng, m, o, q))
		if best == BRIGHT:
			break
	return best

## True when darkness hides t from o (heavily obscured to o's eyes).
static func hidden_by_dark(eng: EngineBase, o: Dictionary, t: Dictionary) -> bool:
	return o.id != t.id and creature_level(eng, o, t) == DARK

## Why o can't see t in the light, for the UI ("" when it can).
static func dark_reason(eng: EngineBase, o: Dictionary, t: Dictionary) -> String:
	if not hidden_by_dark(eng, o, t):
		return ""
	for q in eng.occupied_cells(t):
		if is_magic_dark(eng, q):
			return "magical darkness"
	return "darkness" if sense_ft(o, "darkvision") <= 0 else "darkness beyond darkvision"

## Passive Perception `o` brings against something on t's cells: -5 in dim light (lightly obscured).
static func passive_vs(eng: EngineBase, o: Dictionary, t: Dictionary) -> int:
	var pp := eng.passive_score(o, "perception")   # -5 when poisoned, frightened or exhausted
	if creature_level(eng, o, t) == DIM:
		pp -= 5
	if sunlit(eng.s) and o.get("tags", {}).has("sunlight_sensitivity"):
		pp -= 5
	return pp

# ================================================================ dispelling

## Darkness dispels light from spells of 2nd level or lower whose light overlaps its area (PHB p.230).
static func darkness_dispels(eng: EngineBase, cells: Array) -> Array:
	var gone: Array = []
	if cells.is_empty():
		return gone
	for l in sources(eng):
		if str(l.spell) == "" or int(l.level) > 2:
			continue
		var touches := false
		for q in cells:
			if eng.cheb(l.pos, q) * 5 <= int(l.ft):
				touches = true
				break
		if not touches:
			continue
		if str(l.get("zid", "")) != "":
			for z in eng.s.zones:
				if str(z.get("zid", "")) == str(l.zid) and z.get("conc", false):
					var caster: Dictionary = eng.C(str(z.get("src", "")))
					if not caster.is_empty() and str(caster.get("conc", {}).get("spell", "")) == str(l.spell):
						eng.end_concentration(caster, true)
			eng.s.zones = eng.s.zones.filter(func(z): return str(z.get("zid", "")) != str(l.zid))
		elif str(l.get("eid", "")) != "":
			var c: Dictionary = eng.C(str(l.owner))
			if not c.is_empty():
				c.effects = c.effects.filter(func(e): return str(e.get("eid", "")) != str(l.eid))
		gone.append(str(Data.spell(str(l.spell)).get("name", l.spell)))
	return gone

## Daylight dispels magical darkness of 3rd level or lower that its 60-ft sphere overlaps (PHB p.230). Darkness that
## isn't a spell (a black dragon's lair) stays.
static func daylight_dispels(eng: EngineBase, center: Vector2i, radius_ft: int) -> int:
	var n := 0
	var keep: Array = []
	for z in eng.s.get("zones", []):
		if str(z.get("data", {}).get("obscure", "")) == "darkness" and str(z.get("spell", "")) != "" and int(Data.spell(str(z.get("spell", ""))).get("level", 2)) + int(z.get("upl", 0)) <= 3:
			var hit := false
			for q in z.cells:
				if eng.cheb(center, q) * 5 <= radius_ft:
					hit = true
					break
			if hit:
				n += 1
				continue
		keep.append(z)
	eng.s.zones = keep
	return n
