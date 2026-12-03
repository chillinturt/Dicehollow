class_name MapStream
extends RefCounted
## Endless maps: new ground is generated as the party comes within sight of a map edge, so a fight in a forest,
## a cave system or a town's streets can keep moving instead of hitting the end of the map.
##
## A generated map built with "endless" carries state.stream: the generator settings, and (ox, oy), the world
## position of local cell (0, 0). The world is cut into CHUNK × CHUNK squares; each chunk is generated from the
## seed and its own coordinates, so the same place always comes out the same. When a party creature can see a
## map edge (shadowcast to LOOK cells, walls block), the map grows by one chunk-wide strip on that side. Growing
## west or north moves everything already on the map (creatures, zones, items, objects, fog memory...), and an
## {"t": "map_shift", "d": Vector2i} event tells clients to move their camera with it.
## New ground that can't be walked to from where the party is gets a tunnel dug to it (or is filled in, if tiny).
## Past `max` cells on a side, the strip on the far side is dropped, if no living creature is in or near it;
## ground dropped this way comes back freshly generated if the party returns (fights and loot there are lost).
## What the party saw of it stays on the world map (see "the atlas").

const CHUNK := 20
const LOOK := 12
const LAYOUTS := ["outdoor", "cave", "town"]
const DEFAULT_MAX := 100
const MAX_LIMIT := 160

const FLOOR := EngineBase.FLOOR
const WALL := EngineBase.WALL
const DIFFICULT := EngineBase.DIFFICULT
const PIT := EngineBase.PIT

## Settings a stream keeps from the generator (what chunks need to look like the rest of the map, and the
## encounter settings wandering monsters are picked with).
const KEEP := ["terrain", "seed", "obstacles", "difficult", "water", "pits", "cover", "style", "interactables", "loot", "habitat",
	"party", "difficulty", "types", "match_habitat", "allow_custom", "composition", "strength", "max_monsters"]

static func supports(terrain: String) -> bool:
	return str(MapGenerator.TERRAINS.get(terrain, {}).get("layout", "")) in LAYOUTS

static func enabled(s: Dictionary) -> bool:
	var st = s.get("stream", {})
	return st is Dictionary and st.get("on", false)

## The record a generated endless map carries (map "stream", state.stream).
## "treasure": new ground may hold treasure (crates by the loot setting, and a guarded chest with each wandering
## group); off, new ground has none. "adv": Adventure mode (see Adventure), which always has treasure.
static func make(settings: Dictionary) -> Dictionary:
	var keep := {}
	for k in KEEP:
		if settings.has(k):
			keep[k] = settings[k]
	var adv := bool(settings.get("adventure", false))
	var out := {"on": true, "set": keep, "ox": 0, "oy": 0, "max": clampi(int(settings.get("endless_max", DEFAULT_MAX)), 40, MAX_LIMIT),
		"foes": clampf(float(settings.get("endless_foes", 0.0)), 0.0, 1.0), "spawned": [], "grown": 0,
		"treasure": adv or bool(settings.get("endless_loot", false))}
	if adv:
		out.adv = true
		out.rest = str(settings.get("adventure_rest", "safe")) if str(settings.get("adventure_rest", "safe")) in Adventure.RESTS else "safe"
		# An adventure needs something to fight.
		if out.foes <= 0.0:
			out.foes = 0.5
		out.sites = []
		out.shops = {}
	return out

## A stream record from a map file, checked.
static func clean(st) -> Dictionary:
	if not st is Dictionary or not st.get("on", false) or not st.get("set", null) is Dictionary:
		return {}
	var out := make(st.set)
	out.set = st.set.duplicate(true)
	out.ox = int(st.get("ox", 0))
	out.oy = int(st.get("oy", 0))
	out.max = clampi(int(st.get("max", DEFAULT_MAX)), 40, MAX_LIMIT)
	out.foes = clampf(float(st.get("foes", 0.0)), 0.0, 1.0)
	var sp: Array = []
	for k in st.get("spawned", []):
		sp.append(str(k))
	out.spawned = sp.slice(-400)
	out.grown = int(st.get("grown", 0))
	var parked: Array = []
	for e in st.get("parked", []):
		if e is Dictionary and e.get("c", null) is Dictionary and e.c.get("pos", null) is Vector2i and str(e.c.get("id", "")) != "" \
				and e.get("o", null) is Array and e.o.size() == 2:
			parked.append({"c": e.c.duplicate(true), "o": [int(e.o[0]), int(e.o[1])]})
	if not parked.is_empty():
		out.parked = parked.slice(-PARK_MAX)
	var atlas := atlas_clean(st.get("atlas", null))
	if not atlas.is_empty():
		out.atlas = atlas
	out.treasure = bool(st.get("treasure", false)) or bool(st.get("adv", false))
	if bool(st.get("adv", false)):
		out.adv = true
		out.rest = str(st.get("rest", "safe")) if str(st.get("rest", "safe")) in Adventure.RESTS else "safe"
		for k in ["home", "first"]:
			var v = st.get(k, null)
			if v is Array and v.size() >= 2:
				out[k] = [int(v[0]), int(v[1])]
		var sites: Array = []
		for site in st.get("sites", []):
			if site is Dictionary and site.get("rect", null) is Array and site.rect.size() == 4:
				sites.append({"key": str(site.get("key", "")), "kind": str(site.get("kind", "")), "shop": str(site.get("shop", "")),
					"name": str(site.get("name", "")), "town": str(site.get("town", "")), "rect": site.rect.map(func(x): return int(x))})
		out.sites = sites.slice(-200)
		out.shops = st.get("shops", {}).duplicate(true) if st.get("shops", null) is Dictionary else {}
		var sd := Adventure.clean_start(st.get("start", null))
		if not sd.is_empty():
			out.start = sd
		for k in ["seen_danger", "psize"]:
			if st.has(k):
				out[k] = int(st[k])
		out.seen_town = str(st.get("seen_town", ""))
	return out

# ================================================================ growing the map

## Server: grow the map wherever the party can see an edge. Returns {"shift": Vector2i (how far existing
## content moved), "rects": [Rect2i] (the new ground, in local cells), "foes": [{"mid", "pos"}] (wandering
## monsters for the caller to place)}, or {} when nothing changed.
## Ground is also made ahead of time, while it is still out of sight: whenever a party creature (or a cell in
## `toward`, such as where one is about to walk) is within ahead() cells of an edge. So the edge never comes
## into view mid-move and new ground doesn't pop in all at once; under fog nobody sees it being made.
static func update(eng: EngineBase, toward: Array = []) -> Dictionary:
	if not enabled(eng.s):
		return {}
	var st: Dictionary = eng.s.stream
	var out := {"shift": Vector2i.ZERO, "rects": [], "foes": []}
	var pts: Array = toward.duplicate()
	# One chunk per side per pass; a creature right at the edge can need two to get ahead() cells of room.
	for pass_i in 3:
		var sides := sides_in_view(eng) if pass_i == 0 else {}
		sides.merge(sides_near(eng, ahead(st), pts))
		if sides.is_empty():
			break
		var before: int = out.rects.size()
		var shift0: Vector2i = out.shift
		for side in ["west", "east", "north", "south"]:
			if sides.has(side):
				_grow(eng, st, side, out)
		if out.rects.size() == before:
			break
		# `toward` cells move with the map.
		var dd: Vector2i = out.shift - shift0
		for i in pts.size():
			pts[i] = pts[i] + dd
	if out.rects.is_empty():
		return {}
	stitch(eng, out.rects)
	return out

## How close (in cells) a party creature may come to an edge before ground is made past it: sight range
## plus one dash, but small enough that growing one side and trimming the other can't see-saw (see _trim).
const AHEAD := 12

static func ahead(st: Dictionary) -> int:
	return clampi(LOOK + AHEAD, 0, (int(st.get("max", DEFAULT_MAX)) - CHUNK) / 2 - 4)

## Map edges within `margin` cells of a party creature on the map, or of a cell in `extra`: {"west": true, ...}.
static func sides_near(eng: EngineBase, margin: int, extra: Array = []) -> Dictionary:
	var out := {}
	if margin <= 0:
		return out
	var w: int = eng.s.w
	var h: int = eng.s.h
	var cells: Array = []
	for c in eng.all_combatants():
		if c.get("team", "") == "party" and c.has("pos") and eng.alive(c) and not eng.in_rope(c):
			cells.append_array(eng.occupied_cells(c))
	for p in extra:
		if p is Vector2i:
			cells.append(p)
	for q in cells:
		if q.x < margin: out.west = true
		if q.y < margin: out.north = true
		if q.x >= w - margin: out.east = true
		if q.y >= h - margin: out.south = true
	return out

## Map edges a party creature can see, within LOOK cells: {"west": true, ...}.
static func sides_in_view(eng: EngineBase) -> Dictionary:
	var s: Dictionary = eng.s
	var w: int = s.w
	var h: int = s.h
	var out := {}
	var opaque: PackedByteArray = PackedByteArray()
	for c in eng.all_combatants():
		if c.get("team", "") != "party" or not Fog.can_look(eng, c) or eng.has_cond(c, "blinded"):
			continue
		var near := false
		for q in eng.occupied_cells(c):
			if q.x < LOOK or q.y < LOOK or q.x >= w - LOOK or q.y >= h - LOOK:
				near = true
		if not near:
			continue
		if opaque.is_empty():
			opaque = Fog.opacity(eng, false)
		var mask := PackedByteArray()
		mask.resize(w * h)
		for q in eng.occupied_cells(c):
			if eng.in_bounds(q):
				mask[q.y * w + q.x] = 1
				Fog._shadowcast(mask, opaque, w, h, q, LOOK)
		for x in w:
			if mask[x]: out.north = true
			if mask[(h - 1) * w + x]: out.south = true
		for y in h:
			if mask[y * w]: out.west = true
			if mask[y * w + w - 1]: out.east = true
	return out

static func _opposite(side: String) -> String:
	return {"west": "east", "east": "west", "north": "south", "south": "north"}[side]

static func _grow(eng: EngineBase, st: Dictionary, side: String, out: Dictionary) -> void:
	var s: Dictionary = eng.s
	var horiz := side in ["west", "east"]
	var size_now: int = int(s.w) if horiz else int(s.h)
	var mx: int = int(st.get("max", DEFAULT_MAX))
	if size_now + CHUNK > mx:
		if not _trim(eng, st, _opposite(side), size_now + CHUNK - mx, out):
			return
	var w: int = s.w
	var h: int = s.h
	var d := Vector2i.ZERO
	var rect: Rect2i
	match side:
		"west":
			d = Vector2i(CHUNK, 0)
			rect = Rect2i(0, 0, CHUNK, h)
		"north":
			d = Vector2i(0, CHUNK)
			rect = Rect2i(0, 0, w, CHUNK)
		"east":
			rect = Rect2i(w, 0, CHUNK, h)
		_:
			rect = Rect2i(0, h, w, CHUNK)
	resize_shift(s, w + (CHUNK if horiz else 0), h + (0 if horiz else CHUNK), d)
	if d != Vector2i.ZERO:
		st.ox = int(st.ox) - d.x
		st.oy = int(st.oy) - d.y
		out.shift += d
		for i in out.rects.size():
			out.rects[i] = Rect2i(out.rects[i].position + d, out.rects[i].size)
		for f in out.foes:
			f.pos += d
	out.rects.append(rect)
	st.grown = int(st.get("grown", 0)) + 1
	_fill(eng, st, rect, out)
	_unpark(eng, st, rect, out)

## Drop `n` columns / rows on `side` to keep the map under its size limit. Refused (false) while a living
## creature stands in them, or a party creature is close enough to see the edge move.
static func _trim(eng: EngineBase, st: Dictionary, side: String, n: int, out: Dictionary) -> bool:
	var s: Dictionary = eng.s
	var w: int = s.w
	var h: int = s.h
	var strip: Rect2i
	match side:
		"west": strip = Rect2i(0, 0, n, h)
		"east": strip = Rect2i(w - n, 0, n, h)
		"north": strip = Rect2i(0, 0, w, n)
		_: strip = Rect2i(0, h - n, w, n)
	# Kept wider than the grow-ahead distance, so trimming a side never brings the party within ahead() of it.
	var guard := strip.grow(maxi(LOOK, ahead(st)) + 2)
	var bodies: Array = eng.all_combatants() + s.get("reserve", {}).values()
	var pinned := _quest_pinned(s)
	# Monsters left on the strip are stored off the map and come back with their ground (see _park / _unpark).
	var leave: Array = []
	for c in bodies:
		if not c.has("pos"):
			continue
		if not (eng.alive(c) and not c.get("dead", false)):
			continue
		var cells: Array = eng.occupied_cells(c)
		if c.get("team", "") == "party" and cells.any(func(q): return guard.has_point(q)):
			return false
		if cells.any(func(q): return strip.has_point(q)):
			if not _parkable(eng, c, pinned):
				return false
			if not c in leave:
				leave.append(c)
	for c in leave:
		if str(c.get("quest", "")) != "":
			# A quest's monsters already come back as a group when the party returns (Quests.creature_gone).
			if not out.has("remove"):
				out.remove = []
			out.remove.append(str(c.id))
		else:
			_park(eng, st, c)
	# What's left in the strip goes: corpses of monsters (the caller removes them), loose items, objects, zones.
	for c in eng.all_combatants():
		if c.get("kind", "") != "pc" and not eng.alive(c) and strip.has_point(c.pos):
			if not out.has("remove"):
				out.remove = []
			out.remove.append(str(c.id))
	# The world map keeps what the party saw of the dropped ground.
	atlas_record(eng, strip)
	var d := Vector2i.ZERO
	var nw := w
	var nh := h
	match side:
		"west":
			d = Vector2i(-n, 0)
			nw = w - n
		"east": nw = w - n
		"north":
			d = Vector2i(0, -n)
			nh = h - n
		_: nh = h - n
	resize_shift(s, nw, nh, d)
	if d != Vector2i.ZERO:
		st.ox = int(st.ox) - d.x
		st.oy = int(st.oy) - d.y
		out.shift += d
		for i in out.rects.size():
			out.rects[i] = Rect2i(out.rects[i].position + d, out.rects[i].size)
		for f in out.foes:
			f.pos += d
	return true

# ================================================================ monsters off the map

## How many monsters an endless map remembers off the map (the oldest are forgotten first).
const PARK_MAX := 200

## Creatures a quest names by id (a DM's "defeat these" quest): they never leave the map, or the quest
## would count them as defeated.
static func _quest_pinned(s: Dictionary) -> Dictionary:
	var out := {}
	for q in s.get("quests", []):
		if q is Dictionary and q.get("target", null) is Dictionary:
			for cid in q.target.get("cids", []):
				out[str(cid)] = true
	return out

## Whether creature c may leave the map with the ground it stands on: a monster that is out of any fight,
## not hidden by the DM, not part of a mount / rider pair, nobody's summons and not pinned by a quest.
static func _parkable(eng: EngineBase, c: Dictionary, pinned: Dictionary) -> bool:
	var s: Dictionary = eng.s
	if str(c.get("team", "")) == "party" or str(c.get("kind", "")) == "pc":
		return false
	if s.get("reserve", {}).has(c.id) or not s.combatants.has(c.id) or pinned.has(str(c.id)):
		return false
	if s.get("in_combat", false) and c.id in s.get("order", []):
		return false
	if c.has("mount") or c.has("rider") or str(c.get("summoner", "")) != "" or eng.in_rope(c):
		return false
	return true

## Take monster c off the map and remember it: "o" is the map origin at the time, so its cells can be
## put back in place however far the map has moved since.
static func _park(eng: EngineBase, st: Dictionary, c: Dictionary) -> void:
	if c.get("conc", {}) is Dictionary and not c.get("conc", {}).is_empty():
		eng.end_concentration(c, true)
	eng.s.combatants.erase(c.id)
	var idx: int = eng.s.get("order", []).find(c.id)
	if idx >= 0 and not eng.s.get("in_combat", false):
		eng.s.order.remove_at(idx)
	if not st.get("parked", null) is Array:
		st.parked = []
	st.parked.append({"c": c, "o": [int(st.ox), int(st.oy)]})
	if st.parked.size() > PARK_MAX:
		st.parked = st.parked.slice(-PARK_MAX)

## New ground in local rect r: remembered monsters that stood there come back (near their spot if it is
## taken). Their ids go in out.back.
static func _unpark(eng: EngineBase, st: Dictionary, r: Rect2i, out: Dictionary) -> void:
	var parked = st.get("parked", null)
	if not parked is Array or parked.is_empty():
		return
	var s: Dictionary = eng.s
	var keep: Array = []
	for e in parked:
		var c: Dictionary = e.c
		var d := Vector2i(int(e.o[0]) - int(st.ox), int(e.o[1]) - int(st.oy))
		var at: Vector2i = c.pos + d
		if not r.has_point(at):
			keep.append(e)
			continue
		var spot = _park_spot(eng, c, at, r)
		if spot == null:
			keep.append(e)
			continue
		shift_in_place(c, d)
		c.pos = spot
		if s.combatants.has(c.id):
			c.id = eng.new_id("m")
		s.combatants[c.id] = c
		if not out.has("back"):
			out.back = []
		out.back.append(str(c.id))
	st.parked = keep

## A free cell for c at `at` or close by, inside r: the cell itself, then rings up to 4 out.
static func _park_spot(eng: EngineBase, c: Dictionary, at: Vector2i, r: Rect2i):
	for rad in 5:
		for dy in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				if maxi(absi(dx), absi(dy)) != rad:
					continue
				var p := at + Vector2i(dx, dy)
				if not r.has_point(p):
					continue
				var ok := true
				for q in eng.occupied_cells(c, p):
					if not eng.in_bounds(q) or eng.blocks_move(q) or not eng.creature_at(q).is_empty() or not Quests.npc_at(eng.s, q).is_empty():
						ok = false
						break
				if ok and medium_ok(eng, c, p):
					return p
	return null

## Whether monster c may stand at p as far as water goes: a sea creature (EncounterBuilder.aquatic) only in water.
static func medium_ok(eng: EngineBase, c: Dictionary, p: Vector2i) -> bool:
	if str(c.get("kind", "monster")) != "monster" or not EncounterBuilder.aquatic(c):
		return true
	for q in eng.occupied_cells(c, p):
		if not eng.in_bounds(q) or eng.cell(q) != EngineBase.WATER:
			return false
	return true

## Change the map to nw × nh with everything on it moved by `d` (cells, ground, fog memory, props, labels, and
## every Vector2i anywhere in the state: creatures, zones, items, objects, ropes, start points...). Whatever ends
## up off the map is dropped where that is safe (props, labels, items, objects, start points).
static func resize_shift(s: Dictionary, nw: int, nh: int, d: Vector2i) -> void:
	var w: int = s.w
	var h: int = s.h
	s.cells = _remap(s.cells, w, h, nw, nh, d, FLOOR)
	var g: PackedByteArray = s.get("ground", PackedByteArray())
	if g.size() == w * h:
		s.ground = _remap(g, w, h, nw, nh, d, 0)
	var seen: Dictionary = s.get("fog_seen", {})
	for k in seen.keys():
		var m: PackedByteArray = seen[k]
		if m.size() == w * h:
			seen[k] = _remap(m, w, h, nw, nh, d, 0)
		else:
			seen.erase(k)
	# A background picture stays on its ground: one stretched over the old map is pinned there first, so the
	# new ground doesn't stretch it further.
	if str(s.get("bg", "")) != "" and BgAlign.clean_rect(s.get("bg_rect", [])).is_empty():
		s.bg_rect = [0.0, 0.0, float(w), float(h)]
	if d != Vector2i.ZERO and not BgAlign.clean_rect(s.get("bg_rect", [])).is_empty():
		s.bg_rect = [float(s.bg_rect[0]) + d.x, float(s.bg_rect[1]) + d.y, float(s.bg_rect[2]), float(s.bg_rect[3])]
	if d != Vector2i.ZERO:
		for key in s.keys():
			if key in ["cells", "ground", "fog_seen", "log", "stream", "bg_rect"]:
				continue
			if s[key] is Vector2i:
				s[key] = s[key] + d
			else:
				shift_in_place(s[key], d)
		for p in s.get("props", []):
			p.x = int(p.x) + d.x
			p.y = int(p.y) + d.y
		Drawings.shift(s, d)
		for l in s.get("labels", []):
			l.x = float(l.x) + d.x
			l.y = float(l.y) + d.y
	var inside := func(p: Vector2i) -> bool: return p.x >= 0 and p.y >= 0 and p.x < nw and p.y < nh
	s.props = s.get("props", []).filter(func(p): return inside.call(Vector2i(int(p.x), int(p.y))))
	s.labels = s.get("labels", []).filter(func(l): return float(l.x) >= 0 and float(l.y) >= 0 and float(l.x) <= nw and float(l.y) <= nh)
	s.items = s.get("items", []).filter(func(it): return not it.get("pos", null) is Vector2i or inside.call(it.pos))
	s.objects = s.get("objects", []).filter(func(o): return not o.get("pos", null) is Vector2i or inside.call(o.pos))
	s.spawns = s.get("spawns", []).filter(func(p): return not p is Vector2i or inside.call(p))
	for z in s.get("zones", []):
		if z.get("cells", null) is Array:
			z.cells = z.cells.filter(func(p): return not p is Vector2i or inside.call(p))
	s.w = nw
	s.h = nh

## A copy of `v` with every Vector2i in it (values and dictionary keys, at any depth) moved by `d`.
static func shift_value(v, d: Vector2i):
	if v is Vector2i:
		return v + d
	if v is Dictionary:
		var out := {}
		for k in v:
			out[k + d if k is Vector2i else k] = shift_value(v[k], d)
		return out
	if v is Array:
		var out2: Array = []
		out2.resize(v.size())
		for i in v.size():
			out2[i] = shift_value(v[i], d)
		return out2
	return v

## Shift every Vector2i in `v` in place (keeps the same Dictionary / Array objects, which the UI may hold).
static func shift_in_place(v, d: Vector2i) -> void:
	if v is Dictionary:
		# Cells used as keys move too.
		var vkeys: Array = v.keys().filter(func(k): return k is Vector2i)
		if not vkeys.is_empty():
			var moved := {}
			for k in vkeys:
				moved[k + d] = v[k]
				v.erase(k)
			v.merge(moved, true)
		for k in v.keys():
			var x = v[k]
			if x is Vector2i:
				v[k] = x + d
			else:
				shift_in_place(x, d)
	elif v is Array:
		for i in v.size():
			if v[i] is Vector2i:
				v[i] = v[i] + d
			else:
				shift_in_place(v[i], d)

static func _remap(src: PackedByteArray, w: int, h: int, nw: int, nh: int, d: Vector2i, fill: int) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(nw * nh)
	if fill != 0:
		out.fill(fill)
	for y in h:
		var ny := y + d.y
		if ny < 0 or ny >= nh:
			continue
		for x in w:
			var nx := x + d.x
			if nx >= 0 and nx < nw:
				out[ny * nw + nx] = src[y * w + x]
	return out

## Write generated ground into local rect `r`: terrain, ground materials, props, labels and objects of the
## chunks it covers (props, labels and objects whose anchor falls inside `r`), and maybe wandering monsters.
static func _fill(eng: EngineBase, st: Dictionary, r: Rect2i, out: Dictionary) -> void:
	var s: Dictionary = eng.s
	var w: int = s.w
	var h: int = s.h
	var ox: int = int(st.ox)
	var oy: int = int(st.oy)
	var cache := {}
	var g: PackedByteArray = s.get("ground", PackedByteArray())
	if g.size() != w * h:
		g = PackedByteArray()
		g.resize(w * h)
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var wx := x + ox
			var wy := y + oy
			var key := Vector2i(floori(float(wx) / CHUNK), floori(float(wy) / CHUNK))
			if not cache.has(key):
				cache[key] = chunk(st, key.x, key.y)
			var ch: Dictionary = cache[key]
			var li := (wy - key.y * CHUNK) * CHUNK + (wx - key.x * CHUNK)
			s.cells[y * w + x] = ch.cells[li]
			g[y * w + x] = ch.ground[li]
	s.ground = g
	var props: Array = s.get("props", [])
	var labels: Array = s.get("labels", [])
	for key in cache:
		var ch: Dictionary = cache[key]
		var base: Vector2i = key * CHUNK - Vector2i(ox, oy)
		for p in ch.props:
			var q := base + Vector2i(int(p.x), int(p.y))
			if r.has_point(q):
				var np: Dictionary = p.duplicate()
				np.x = q.x
				np.y = q.y
				props.append(np)
		for l in ch.labels:
			var lq := Vector2(base) + Vector2(float(l.x), float(l.y))
			if r.has_point(Vector2i(floori(lq.x), floori(lq.y))):
				var nl: Dictionary = l.duplicate()
				nl.x = lq.x
				nl.y = lq.y
				labels.append(nl)
		for o in ch.objects:
			var oq := base + Vector2i(int(o.x), int(o.y))
			if r.has_point(oq) and MapObjects.at(s, oq).is_empty():
				var obj := MapObjects.make(str(o.k), oq, int(o.get("under", FLOOR)))
				for k in ["loot", "locked", "dc", "item"]:
					if o.has(k):
						obj[k] = o[k]
				if MapObjects.kind(obj).get("npc", false):
					Quests.clean_npc_into(obj, o)
				# The chunk already gave the cell its terrain; place() would read it back as "under".
				obj.id = eng.new_id("o")
				MapObjects.list(s).append(obj)
		# Adventure towns: their shops and inns, once any of the building is on the map.
		for site in ch.get("sites", []):
			var sr: Rect2i = site.rect
			var skey := "%d,%d,%s" % [key.x, key.y, str(site.i)]
			if r.intersects(Rect2i(base + sr.position, sr.size)) and not st.get("sites", []).any(func(e): return str(e.get("key", "")) == skey):
				var wr := Rect2i(key * CHUNK + sr.position, sr.size)
				var sites: Array = st.get("sites", [])
				sites.append({"key": skey, "kind": str(site.kind), "shop": str(site.shop), "name": str(site.name), "town": str(site.town),
					"rect": [wr.position.x, wr.position.y, wr.size.x, wr.size.y]})
				st.sites = sites.slice(-200)
		# Wandering monsters: once per chunk, by chance, when the chunk is first fully inside the map (never in a
		# town). With treasure on, each group guards a chest. A goblin camp's war band is always there.
		var ck := "%d,%d" % [key.x, key.y]
		var whole := Rect2i(base, Vector2i(CHUNK, CHUNK))
		if not ck in st.spawned and Rect2i(0, 0, w, h).encloses(whole) and str(ch.get("terrain", "")) != "town":
			var grp := chunk_group(st, key, ch)
			if grp.get("rolled", false):
				st.spawned.append(ck)
				if st.spawned.size() > 400:
					st.spawned = st.spawned.slice(-400)
			for f in grp.get("foes", []):
				f.pos += base
				out.foes.append(f)
			if grp.has("chest"):
				var q: Vector2i = base + grp.chest.pos
				if MapObjects.at(s, q).is_empty() and s.cells[q.y * w + q.x] == FLOOR:
					var chest := MapObjects.make("chest", q, FLOOR, {"loot": grp.chest.loot})
					if grp.chest.get("locked", false):
						chest.locked = true
						chest.dc = int(grp.chest.dc)
					chest.id = eng.new_id("o")
					s.cells[q.y * w + q.x] = DIFFICULT
					MapObjects.list(s).append(chest)
			for kt in grp.get("kits", []):
				var kq: Vector2i = base + kt.pos
				if MapObjects.at(s, kq).is_empty() and s.cells[kq.y * w + kq.x] == FLOOR:
					var ko := MapObjects.make(str(kt.k), kq, FLOOR, {"loot": kt.loot})
					ko.id = eng.new_id("o")
					if MapObjects.cell_of(ko) >= 0:
						s.cells[kq.y * w + kq.x] = MapObjects.cell_of(ko)
					MapObjects.list(s).append(ko)
	s.props = props.slice(-6000)
	s.labels = labels.slice(-300)

## The monsters chunk `key` (its ground `ch`) holds when it first comes fully onto the map: {"rolled": whether
## the chunk had its turn (it never gets another), "foes": [{"mid", "pos" (chunk cell), "group", "name"?}],
## "chest": {"pos", "loot", "locked", "dc"}}. A wandering group by chance (more often in the Underdark), with a
## guarded chest when the stream has treasure; a goblin camp's war band and its chief's hoard always.
static func chunk_group(st: Dictionary, key: Vector2i, ch: Dictionary) -> Dictionary:
	var adv := bool(st.get("adv", false))
	var site := Adventure.site_of(st, key) if adv else ""
	var frng := RandomNumberGenerator.new()
	frng.seed = hash([int(st.get("set", {}).get("seed", 0)), key.x, key.y, "foes"])
	if site == "camp":
		return _camp_group(st, frng, ch, key)
	var chance := float(st.get("foes", 0.0))
	if site == "underdark":
		chance = maxf(chance, 0.6)
	if chance <= 0.0:
		return {}
	var out := {"rolled": true, "foes": []}
	if frng.randf() >= chance:
		return out
	var group := _foes(st, frng, ch, key)
	var tag := "w%d,%d" % [key.x, key.y]
	for f in group.foes:
		f.group = tag
		out.foes.append(f)
	if bool(st.get("treasure", false)) and group.has("chest"):
		var lvl := int(group.get("level", _level(st)))
		out.chest = {"pos": group.chest, "loot": MapObjects.roll_loot(frng, lvl, true)}
		if frng.randf() < 0.4:
			out.chest.locked = true
			out.chest.dc = [10, 12, 15, 15, 18][frng.randi() % 5]
	# Raw materials: a camp of tool-users keeps the kit of its trade (MapObjects.camp_kit), on its own side roll.
	if adv and bool(st.get("treasure", false)) and group.has("kit_pos"):
		var kit := MapObjects.camp_kit(group.foes.map(func(f): return str(f.mid)))
		if kit != "":
			out.kits = [{"pos": group.kit_pos, "k": str(MapObjects.KITS[kit].k),
				"loot": MapObjects.kit_loot(MapObjects.side_rng(frng, "kit"), kit, int(group.get("level", _level(st))))}]
	return out

## A goblin camp's war band: goblinoids (and their wolves) built as a deadly fight with a boss, the chief by the
## fire, two sentries at the gates, the rest about the tents; the chief's hoard (rich, with a magic item) locked
## in a chest beside the biggest tent.
static func _camp_group(st: Dictionary, rng: RandomNumberGenerator, ch: Dictionary, key: Vector2i) -> Dictionary:
	var out := {"rolled": true, "foes": []}
	var cfg := Adventure.foe_config(st, key, rng)
	cfg.difficulty = 3
	cfg.max_monsters = 9
	cfg.match_habitat = false
	var ex: Array = []
	for m in Data.monsters_sorted():
		if not str(m.id) in Adventure.GOBLINOIDS:
			ex.append(str(m.id))
	cfg.exclude = ex
	# A boss and minions; a small party gets a mixed band, and if nothing fits, a horde (or three goblins).
	var mids: Array = []
	var comps: Array = ["boss", "balanced", "horde"] if cfg.party.size() >= 3 else ["balanced", "horde"]
	for comp in comps:
		cfg.composition = comp
		for p in EncounterBuilder.build(cfg, rng).get("picks", []):
			for n in int(p.count):
				mids.append(str(p.mid))
		if not mids.is_empty():
			break
	if mids.is_empty():
		mids = ["goblin", "goblin", "goblin"]
	mids.sort_custom(func(a, b): return EncounterBuilder.monster_xp(Data.monster(a)) > EncounterBuilder.monster_xp(Data.monster(b)))
	var c := Vector2i(CHUNK / 2, CHUNK / 2)
	var gates: Array = ch.get("gates", [])
	var open: Array = []
	for i in ch.cells.size():
		var q := Vector2i(i % CHUNK, i / CHUNK)
		if ch.cells[i] == FLOOR and Vector2(q - c).length() <= Adventure.CAMP_R - 1.5 and maxi(absi(q.x - c.x), absi(q.y - c.y)) >= 2:
			open.append(q)
	StructureBuilder.shuffle(open, rng)
	var used := {}
	if ch.get("hoard", null) is Vector2i:
		used[ch.hoard] = true
	for i in mids.size():
		var at := Vector2i(-1, -1)
		if i == 0:
			# The chief, by the fire.
			for d in [Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1), Vector2i(2, 0), Vector2i(-2, 0)]:
				var q: Vector2i = c + d
				if ch.cells[q.y * CHUNK + q.x] == FLOOR and not used.has(q):
					at = q
					break
		elif i <= mini(2, gates.size()) and not used.has(gates[i - 1]):
			at = gates[i - 1]
		if at.x < 0:
			for q in open:
				if not used.has(q):
					at = q
					break
		if at.x < 0:
			break
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				used[at + Vector2i(dx, dy)] = true
		var f := {"mid": mids[i], "pos": at, "group": "camp"}
		if i == 0:
			f.name = Adventure.camp_chief(st)
		out.foes.append(f)
	var hoard := MapObjects.roll_loot(rng, int(cfg.get("level", 1)), true)
	hoard.gp = int(hoard.get("gp", 0)) * 3 + 40
	var gear: Array = hoard.get("gear", [])
	gear.append_array(Adventure.magic_item(rng, "uncommon"))
	if rng.randf() < 0.3:
		gear.append_array(Adventure.magic_item(rng, "uncommon"))
	hoard.gear = gear
	if ch.get("hoard", null) is Vector2i:
		out.chest = {"pos": ch.hoard, "loot": hoard, "locked": true, "dc": 13}
	# The war band's forge (hobgoblins are smiths) and its drying rack of hides, among the tents.
	var lvl := int(cfg.get("level", 1))
	var krng := MapObjects.side_rng(rng, "kit")
	out.kits = []
	for kit in ["forge", "hides"]:
		for q in open:
			var d := Vector2(q - c).length()
			if used.has(q) or d < 3.0 or d > Adventure.CAMP_R - 2.0 or out.kits.any(func(k): return Vector2(k.pos - q).length() < 3.0):
				continue
			out.kits.append({"pos": q, "k": str(MapObjects.KITS[kit].k), "loot": MapObjects.kit_loot(krng, kit, lvl)})
			used[q] = true
			break
	return out

## The first map of an Adventure that sets out from a set piece (Adventure.setup_start): the w × h cells at
## world (0, 0), made of chunks like the ground that grows later, so it all fits together. Returns the map's
## {"cells", "ground" (PackedByteArray), "props", "labels", "objects" (map-file form), "monsters" (map-file
## form)}; st.sites gets the shops and inns on it, and st.spawned its chunks. Only a goblin camp brings its
## monsters here: the rest of the first map is quiet (the start sets its own fight, if any).
static func paint_first(st: Dictionary, w: int, h: int) -> Dictionary:
	var cells := PackedByteArray()
	cells.resize(w * h)
	var ground := PackedByteArray()
	ground.resize(w * h)
	var out := {"cells": cells, "ground": ground, "props": [], "labels": [], "objects": [], "monsters": []}
	var taken := {}
	if not st.get("spawned", null) is Array:
		st.spawned = []
	var inside := func(q: Vector2i) -> bool: return q.x >= 0 and q.y >= 0 and q.x < w and q.y < h
	for cy in range(0, ceili(float(h) / CHUNK)):
		for cx in range(0, ceili(float(w) / CHUNK)):
			var key := Vector2i(cx, cy)
			var ch := chunk(st, cx, cy)
			var base := key * CHUNK
			for y in CHUNK:
				for x in CHUNK:
					var q := base + Vector2i(x, y)
					if q.x < w and q.y < h:
						cells[q.y * w + q.x] = ch.cells[y * CHUNK + x]
						ground[q.y * w + q.x] = ch.ground[y * CHUNK + x]
			for p in ch.props:
				var pq := base + Vector2i(int(p.x), int(p.y))
				if inside.call(pq):
					var np: Dictionary = p.duplicate()
					np.x = pq.x
					np.y = pq.y
					out.props.append(np)
			for l in ch.labels:
				var lq := Vector2(base) + Vector2(float(l.x), float(l.y))
				if inside.call(Vector2i(floori(lq.x), floori(lq.y))):
					var nl: Dictionary = l.duplicate()
					nl.x = lq.x
					nl.y = lq.y
					out.labels.append(nl)
			for o in ch.objects:
				var oq := base + Vector2i(int(o.x), int(o.y))
				if inside.call(oq) and not taken.has(oq):
					var no: Dictionary = o.duplicate(true)
					no.x = oq.x
					no.y = oq.y
					out.objects.append(no)
					taken[oq] = true
			for site in ch.get("sites", []):
				var sr: Rect2i = site.rect
				var wr := Rect2i(base + sr.position, sr.size)
				if wr.intersects(Rect2i(0, 0, w, h)):
					var sites: Array = st.get("sites", [])
					sites.append({"key": "%d,%d,%s" % [cx, cy, str(site.i)], "kind": str(site.kind), "shop": str(site.shop), "name": str(site.name),
						"town": str(site.town), "rect": [wr.position.x, wr.position.y, wr.size.x, wr.size.y]})
					st.sites = sites
			# Monsters: a camp now if it is all on the map (otherwise when it comes fully into view); no wandering
			# groups on the first map.
			var site_k := Adventure.site_of(st, key)
			if site_k == "camp" and not Rect2i(0, 0, w, h).encloses(Rect2i(base, Vector2i(CHUNK, CHUNK))):
				continue
			st.spawned.append("%d,%d" % [cx, cy])
			if site_k != "camp":
				continue
			var grp := chunk_group(st, key, ch)
			for f in grp.get("foes", []):
				var fq: Vector2i = base + f.pos
				var m := {"mid": str(f.mid), "x": fq.x, "y": fq.y, "team": "enemy", "group": str(f.get("group", ""))}
				if f.has("name"):
					m.name = str(f.name)
				out.monsters.append(m)
			if grp.has("chest"):
				var hq: Vector2i = base + grp.chest.pos
				cells[hq.y * w + hq.x] = DIFFICULT
				out.objects = out.objects.filter(func(o): return Vector2i(int(o.x), int(o.y)) != hq)
				out.objects.append({"k": "chest", "x": hq.x, "y": hq.y, "loot": grp.chest.loot, "locked": bool(grp.chest.get("locked", false)), "dc": int(grp.chest.get("dc", 15))})
			for kt in grp.get("kits", []):
				var kq: Vector2i = base + kt.pos
				if not inside.call(kq) or cells[kq.y * w + kq.x] != FLOOR:
					continue
				var kcell := int(MapObjects.KINDS[str(kt.k)].get("cell", -1))
				if kcell >= 0:
					cells[kq.y * w + kq.x] = kcell
				out.objects = out.objects.filter(func(o): return Vector2i(int(o.x), int(o.y)) != kq)
				out.objects.append({"k": str(kt.k), "x": kq.x, "y": kq.y, "under": FLOOR, "loot": kt.loot})
	return out

## Average level of the party the stream was made for (1 when unknown).
static func _level(st: Dictionary) -> int:
	var party: Array = st.get("set", {}).get("party", [])
	if party.is_empty():
		return 1
	var tot := 0
	for p in party:
		tot += int(p.get("level", 1)) if p is Dictionary else 1
	return maxi(1, tot / party.size())

## A group of wandering monsters for chunk `ck`: {"foes": [{"mid", "pos"}], "chest": chunk cell of the treasure
## they guard (against a wall where possible, a few squares from them), "level"}. Land creatures stand on open
## ground, sea creatures (EncounterBuilder.aquatic) in the water, swimmers on either; a chunk without water
## enough gets no sea creatures, and one that is all water nothing that can't swim or fly. A mixed group gathers
## by the shore.
## An easy group for the party on a plain endless map; on an Adventure map, an easy, medium or hard one for the
## chunk's danger level (Adventure.foe_config).
static func _foes(st: Dictionary, rng: RandomNumberGenerator, ch: Dictionary, ck: Vector2i) -> Dictionary:
	var res := {"foes": []}
	var cfg: Dictionary
	if bool(st.get("adv", false)):
		cfg = Adventure.foe_config(st, ck, rng)
		res.level = int(cfg.level)
	else:
		cfg = st.set.duplicate(true)
		if cfg.get("party", []).is_empty():
			return res
		cfg.difficulty = "easy"
		cfg.max_monsters = mini(int(cfg.get("max_monsters", 6)), 4)
		res.level = _level(st)
	var open: Array = []
	var wet: Array = []
	for i in ch.cells.size():
		if ch.cells[i] == FLOOR:
			open.append(Vector2i(i % CHUNK, i / CHUNK))
		elif ch.cells[i] == EngineBase.WATER:
			wet.append(Vector2i(i % CHUNK, i / CHUNK))
	if wet.size() < EncounterBuilder.WATER_NEEDED:
		cfg.no_aquatic = true
	if open.size() < 6:
		cfg.no_land = true
	if open.is_empty() and wet.is_empty():
		return res
	var enc: Dictionary = EncounterBuilder.build(cfg, rng)
	var mids: Array = []
	for p in enc.get("picks", []):
		for n in int(p.count):
			mids.append(str(p.mid))
	var n_sea := mids.filter(func(mid): return EncounterBuilder.aquatic(Data.monster(mid))).size()
	# Where the group gathers: in the water (all sea creatures), by the shore (some), or on open ground.
	var cands: Array = open
	if n_sea > 0 and n_sea == mids.size():
		cands = wet
	elif n_sea > 0:
		var wet_set := {}
		for q in wet:
			wet_set[q] = true
		cands = open.filter(func(q):
			for dy in range(-3, 4):
				for dx in range(-3, 4):
					if wet_set.has(q + Vector2i(dx, dy)):
						return true
			return false)
		if cands.is_empty():
			cands = open
	if cands.is_empty():
		cands = wet if open.is_empty() else open
	if cands.is_empty():
		return res
	var anchor: Vector2i = cands[rng.randi() % cands.size()]
	var by_near := func(a, b): return Vector2(a).distance_squared_to(Vector2(anchor)) < Vector2(b).distance_squared_to(Vector2(anchor))
	open.sort_custom(by_near)
	wet.sort_custom(by_near)
	var both: Array = open + wet
	both.sort_custom(by_near)
	var used := {}
	var spaced := {}   # a square between group members, as far as there's room
	for mid in mids:
		var m: Dictionary = Data.monster(mid)
		var sz: int = CombatantFactory.SIZE_CELLS.get(str(m.get("size", "medium")), 1)
		var sea := EncounterBuilder.aquatic(m)
		var swims := int(m.get("swim", 0)) > 0
		var media: Array = [EngineBase.WATER] if sea else ([FLOOR, DIFFICULT, EngineBase.WATER] if swims else [FLOOR, DIFFICULT])
		var pool: Array = wet if sea else (both if swims else open)
		var at := Vector2i(-1, -1)
		for pass_i in 2:
			for q in pool:
				if used.has(q) or (pass_i == 0 and spaced.has(q)):
					continue
				var fits := true
				for dx in sz:
					for dy in sz:
						var c: Vector2i = q + Vector2i(dx, dy)
						if c.x >= CHUNK or c.y >= CHUNK or used.has(c) or not int(ch.cells[c.y * CHUNK + c.x]) in media:
							fits = false
				if fits:
					at = q
					break
			if at.x >= 0:
				break
		if at.x < 0:
			continue
		res.foes.append({"mid": mid, "pos": at})
		for dx in sz:
			for dy in sz:
				used[at + Vector2i(dx, dy)] = true
		for dx in range(-1, sz + 1):
			for dy in range(-1, sz + 1):
				spaced[at + Vector2i(dx, dy)] = true
	if res.foes.is_empty():
		return res
	# The chest: 2-4 squares from the group's middle, against a wall if there is one.
	var best := Vector2i(-1, -1)
	var bs := INF
	for q in open:
		var d := maxi(absi(q.x - anchor.x), absi(q.y - anchor.y))
		if d < 2 or d > 4 or used.has(q) or q.x <= 0 or q.y <= 0 or q.x >= CHUNK - 1 or q.y >= CHUNK - 1:
			continue
		var walled := false
		for dv in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if ch.cells[(q.y + dv.y) * CHUNK + q.x + dv.x] == WALL:
				walled = true
		var sc := absf(d - 3.0) + (0.0 if walled else 1.5) + rng.randf()
		if sc < bs:
			bs = sc
			best = q
	if best.x >= 0:
		res.chest = best
	# Where the camp keeps its kit (a forge, a drying rack...: see chunk_group): a little way off, apart from the chest.
	var kbest := Vector2i(-1, -1)
	var ks := INF
	for q in open:
		var d := maxi(absi(q.x - anchor.x), absi(q.y - anchor.y))
		if d < 2 or d > 5 or used.has(q) or q.x <= 0 or q.y <= 0 or q.x >= CHUNK - 1 or q.y >= CHUNK - 1:
			continue
		if best.x >= 0 and maxi(absi(q.x - best.x), absi(q.y - best.y)) < 2:
			continue
		var sc := absf(d - 3.5) + float((q.x * 7 + q.y * 13) % 5) * 0.1
		if sc < ks:
			ks = sc
			kbest = q
	if kbest.x >= 0:
		res.kit_pos = kbest
	return res

# ================================================================ connecting new ground

## Make the new ground in `rects` reachable on foot from where the party stands: every pocket of open ground
## there that the party can't walk to gets the shortest tunnel dug to it (through as few walls as possible,
## preferring new ground); pockets under 8 cells are filled in instead.
static func stitch(eng: EngineBase, rects: Array) -> void:
	var s: Dictionary = eng.s
	var w: int = s.w
	var h: int = s.h
	var n := w * h
	var starts: Array = []
	for c in eng.all_combatants():
		if c.get("team", "") == "party" and eng.alive(c) and not eng.in_rope(c):
			for q in eng.occupied_cells(c):
				if eng.in_bounds(q) and not eng.blocks_move(q):
					starts.append(q)
	if starts.is_empty():
		for p in s.get("spawns", []):
			if p is Vector2i and eng.in_bounds(p) and not eng.blocks_move(p):
				starts.append(p)
	if starts.is_empty():
		return
	var is_new := PackedByteArray()
	is_new.resize(n)
	for r in rects:
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				if x >= 0 and y >= 0 and x < w and y < h:
					is_new[y * w + x] = 1
	var main := _flood(s, starts)
	# Pockets in the new ground the party can't reach.
	var seen := PackedByteArray()
	seen.resize(n)
	var pockets: Array = []
	for i in n:
		if is_new[i] and not main[i] and not seen[i] and _open(s.cells[i]):
			var reg: Array = []
			var q: Array = [i]
			seen[i] = 1
			var k := 0
			while k < q.size():
				var cur: int = q[k]
				k += 1
				reg.append(cur)
				for nb in _nbrs(cur, w, h):
					if not seen[nb] and not main[nb] and _open(s.cells[nb]):
						seen[nb] = 1
						q.append(nb)
			pockets.append(reg)
	if pockets.is_empty():
		return
	# Cheapest dig from the party's ground to every cell: walls cost 1 to dig in new ground, 4 in old.
	var dist := PackedInt32Array()
	dist.resize(n)
	dist.fill(1 << 30)
	var parent := PackedInt32Array()
	parent.resize(n)
	parent.fill(-1)
	var buckets: Array = [[]]
	for i in n:
		if main[i]:
			dist[i] = 0
			buckets[0].append(i)
	var b := 0
	while b < buckets.size():
		var bucket: Array = buckets[b]
		var j := 0
		while j < bucket.size():
			var cur: int = bucket[j]
			j += 1
			if dist[cur] != b:
				continue
			for nb in _nbrs(cur, w, h):
				var step := 0 if _open(s.cells[nb]) else (1 if is_new[nb] else 4)
				var nd := b + step
				if nd < dist[nb]:
					dist[nb] = nd
					parent[nb] = cur
					while buckets.size() <= nd:
						buckets.append([])
					buckets[nd].append(nb)
		b += 1
	# Big pockets first: their tunnels may run through tiny pockets, which must then stay open.
	pockets.sort_custom(func(x, y): return x.size() > y.size())
	for reg in pockets:
		if reg.size() < 8:
			for i in reg:
				if is_new[i] and not main[i]:
					s.cells[i] = WALL
			continue
		var best: int = reg[0]
		for i in reg:
			if dist[i] < dist[best]:
				best = i
		var cur: int = best
		var guard := 0
		while cur >= 0 and not main[cur] and guard < n:
			guard += 1
			if not _open(s.cells[cur]):
				_dig(eng, Vector2i(cur % w, cur / w))
			main[cur] = 1
			cur = parent[cur]
		for i in reg:
			main[i] = 1

static func _open(v: int) -> bool:
	return v != WALL and v != PIT

static func _nbrs(i: int, w: int, h: int) -> Array:
	var x := i % w
	var y := i / w
	var out: Array = []
	if x > 0: out.append(i - 1)
	if x < w - 1: out.append(i + 1)
	if y > 0: out.append(i - w)
	if y < h - 1: out.append(i + w)
	return out

static func _flood(s: Dictionary, starts: Array) -> PackedByteArray:
	var w: int = s.w
	var h: int = s.h
	var out := PackedByteArray()
	out.resize(w * h)
	var q: Array = []
	for p in starts:
		var i: int = p.y * w + p.x
		if not out[i]:
			out[i] = 1
			q.append(i)
	var k := 0
	while k < q.size():
		var cur: int = q[k]
		k += 1
		for nb in _nbrs(cur, w, h):
			if not out[nb] and _open(s.cells[nb]):
				out[nb] = 1
				q.append(nb)
	return out

## Open a wall or pit cell for a tunnel: floor, and whatever stood there (a prop, an object) goes.
static func _dig(eng: EngineBase, p: Vector2i) -> void:
	var s: Dictionary = eng.s
	for o in MapObjects.at(s, p):
		MapObjects.list(s).erase(o)
	eng.set_cell(p, FLOOR)
	var g: PackedByteArray = s.get("ground", PackedByteArray())
	if g.size() == int(s.w) * int(s.h) and g[p.y * int(s.w) + p.x] in [MapGenerator.G_PLANK, MapGenerator.G_COBBLE, MapGenerator.G_FLAG, MapGenerator.G_LEAF]:
		g[p.y * int(s.w) + p.x] = MapGenerator.G_DIRT
		s.ground = g
	s.props = s.get("props", []).filter(func(pr): return not Rect2i(int(pr.x), int(pr.y), int(pr.get("w", 1)), int(pr.get("h", 1))).has_point(p))

# ================================================================ chunks

## The ground of chunk (cx, cy): {"cells", "ground" (CHUNK × CHUNK bytes), "props", "labels", "objects" (map-file
## form, chunk-local cells), "terrain", "sites" (Adventure shops and inns: {"i", "kind", "shop", "name", "town",
## "rect" (chunk-local Rect2i)})}. The same seed and chunk always give the same result.
## On an Adventure map the chunk's terrain is its region's (Adventure.chunk_terrain), with that terrain's own
## sliders and colours, and towns have a fixed set of shops; new ground holds no chests (a guarded one comes with
## a wandering group, see _fill), and crates hold loot only when the stream has treasure on.
static func chunk(st: Dictionary, cx: int, cy: int) -> Dictionary:
	var cfg: Dictionary = st.get("set", {})
	var base_terrain := str(cfg.get("terrain", "forest"))
	var adv := bool(st.get("adv", false))
	var kind := Adventure.chunk_terrain(st, Vector2i(cx, cy)) if adv else base_terrain
	# The look it is built with: the sea's shores and islands are the region's land, with a beach along the water.
	var terrain := kind
	if Adventure.WATER_TERRAINS.has(kind):
		terrain = Adventure.region_terrain(st, Adventure._region_of(Vector2i(cx, cy)))
		if not str(Adventure.terrain_info(terrain).get("layout", "")) in ["outdoor", "cave"]:
			terrain = "forest"
	var t: Dictionary = Adventure.terrain_info(terrain)
	var site := Adventure.site_of(st, Vector2i(cx, cy)) if adv else ""
	var g := MapGenerator.new()
	var own := terrain == "underdark" or Adventure.WATER_TERRAINS.has(terrain)
	g.s = MapGenerator.defaults_for("cave" if terrain == "underdark" else ("forest" if own else terrain))
	if terrain == base_terrain:
		g.s.merge(cfg, true)
	else:
		# Another terrain: its own look and sliders; the rest (seed, objects, loot, style...) from the map.
		for k in cfg:
			if not k in ["terrain", "obstacles", "difficult", "water", "pits", "cover", "habitat"]:
				g.s[k] = cfg[k]
		g.s.terrain = terrain
		if own:
			# The Underdark and the sea's terrains aren't generator terrains: their sliders are their own.
			g.s.terrain = "cave" if terrain == "underdark" else "forest"
			for k in ["obstacles", "difficult", "water", "pits", "cover"]:
				g.s[k] = t[k]
	g.w = CHUNK
	g.h = CHUNK
	g.rng.seed = hash([int(cfg.get("seed", 0)), cx, cy, base_terrain, "chunk"])
	g.cells = PackedByteArray()
	g.cells.resize(CHUNK * CHUNK)
	g.ground = PackedByteArray()
	g.ground.resize(CHUNK * CHUNK)
	var sites: Array = []
	match str(t.layout):
		"cave": _cave_chunk(g)
		"town":
			if adv:
				var town := Adventure.town_of(st, Vector2i(cx, cy))
				sites = _town_chunk(g, Adventure.town_blocks(st, town, Vector2i(cx, cy) - town), Adventure.town_name(st, town))
			else:
				_town_chunk(g)
		_: _outdoor_chunk(g)
	# The sea, its beaches and islands, lakes and rivers (not in towns, nor on a start's set piece but the road,
	# which fords whatever it crosses).
	if adv and str(t.layout) in ["outdoor", "cave"] and terrain != "underdark" and site in ["", "road"]:
		var region := Adventure.region_terrain(st, Adventure._region_of(Vector2i(cx, cy)))
		_waters(g, st, Vector2i(cx, cy), str(t.layout) == "cave", region == "arctic")
	# An Adventure start's set piece.
	var extra := {}
	match site:
		"road": _road_chunk(g)
		"underdark": _seal_underdark(g, Adventure.underdark_rect(st), Vector2i(cx, cy) * CHUNK)
		"mouth": _mouth_chunk(g)
		"camp":
			extra = _camp_chunk(g)
			g.label("Goblin camp", CHUNK / 2.0, 1.5, "place", "")
	var level := _level(st)
	if adv:
		level = Adventure.danger_world(st, Vector2(cx * CHUNK + CHUNK / 2, cy * CHUNK + CHUNK / 2))
	var loot := str(cfg.get("loot", "normal")) if bool(st.get("treasure", false)) else "none"
	# Adventure towns: the people who live there (a leader by the bounty board, an innkeeper, a farmer, a merchant).
	var npcs: Array = Quests.town_npcs(st, Vector2i(cx, cy), g, sites) if adv and str(t.layout) == "town" else []
	if site == "mouth":
		# A gnome by the cave mouth, with work down in the Underdark.
		var gn := Quests.start_npc(st, "gnome")
		gn.k = "npc"
		gn.x = 15
		gn.y = 7
		npcs.append(gn)
	var objs: Array = MapObjects.scatter(g, float(cfg.get("interactables", 0.0)), level, str(t.layout), loot, false)
	if site == "camp":
		# Plunder in the tents' shadow: crates and barrels with loot, not over the gates or the hoard.
		var keep := {}
		for q in extra.get("gates", []):
			keep[q] = true
		if extra.get("hoard", null) is Vector2i:
			keep[extra.hoard] = true
		objs = objs.filter(func(o): return not keep.has(Vector2i(int(o.x), int(o.y))))
	# Raw materials to gather in the wilds (MapObjects.pick_node): an ore vein in the rock, felled timber, herbs,
	# clay by the water. On their own seed, so the rest of the chunk is what it always was.
	if adv and str(t.layout) != "town" and site != "camp":
		var nrng := RandomNumberGenerator.new()
		nrng.seed = hash([int(cfg.get("seed", 0)), cx, cy, "nodes"])
		var nk := MapObjects.pick_node(nrng, Adventure.chunk_habitat(st, Vector2i(cx, cy)))
		if nk != "":
			var nq := _node_spot(g, nrng, nk, objs)
			if nq.x >= 0:
				var ncell := int(MapObjects.KINDS[nk].get("cell", -1))
				if ncell >= 0:
					g._put(nq, ncell)
				objs.append({"k": nk, "x": nq.x, "y": nq.y, "under": FLOOR, "loot": MapObjects.node_loot(nrng, nk, level)})
	if not npcs.is_empty():
		var spots := {}
		for n in npcs:
			spots[Vector2i(int(n.x), int(n.y))] = true
		objs = objs.filter(func(o): return not spots.has(Vector2i(int(o.x), int(o.y))))
		for n in npcs:
			if str(n.k) == "npc":
				g.cells[int(n.y) * CHUNK + int(n.x)] = FLOOR
		objs = npcs + objs
	objs.append_array(MapObjects.doors_from_props(g))   # building doorways: real doors, closed
	# Another terrain's colours: its floor and walls where the chunk has no material of its own.
	if adv and str(t.layout) != "town":
		var theme := str(t.theme)
		var base_theme := str(MapGenerator.TERRAINS.get(base_terrain, {}).get("theme", ""))
		var bi := MapGenerator.BIOME_THEMES.find(theme)
		if theme != base_theme and bi >= 0:
			for i in g.ground.size():
				if g.ground[i] == MapGenerator.G_NONE:
					g.ground[i] = MapGenerator.G_BIOME + bi
	var res := {"cells": g.cells, "ground": g.ground, "props": g.props, "labels": g.labels, "objects": objs, "terrain": kind, "sites": sites}
	res.merge(extra)
	return res

## Where a gathering node of kind `k` goes in chunk generator `g` (objects `objs` already placed), or (-1, -1):
## open ground clear of props and paths, an ore vein against rock, clay beside water.
static func _node_spot(g, rng: RandomNumberGenerator, k: String, objs: Array) -> Vector2i:
	var taken := {}
	for o in objs:
		taken[Vector2i(int(o.x), int(o.y))] = true
	for p in g.props:
		for dx in int(p.get("w", 1)):
			for dy in int(p.get("h", 1)):
				taken[Vector2i(int(p.x) + dx, int(p.y) + dy)] = true
	var fallback := Vector2i(-1, -1)
	for tries in 120:
		var q := Vector2i(rng.randi_range(2, CHUNK - 3), rng.randi_range(2, CHUNK - 3))
		if g._at(q) != FLOOR or taken.has(q) or g.keep_clear.has(q):
			continue
		match k:
			"clay_bank":
				if g._near(q, EngineBase.WATER, 1):
					return q
			"ore_vein":
				if g._near(q, WALL, 1):
					return q
				if fallback.x < 0:
					fallback = q
			_:
				return q
	return fallback

## Lay the world's waters (Adventure.water_kind) over chunk `ck`: sea (deep water darker than the shallows),
## lakes and rivers become water; beaches are cleared to sand, with a palm here and there. In caves (`cave`)
## lakes and rivers fill only the open passages, while the sea cuts through. `snowy`: an arctic shore, snow
## rather than sand.
static func _waters(g, st: Dictionary, ck: Vector2i, cave: bool, snowy: bool) -> void:
	var dry := Adventure.dry_rects(st, ck)
	var base := ck * CHUNK
	var gone := {}
	var sand: Array = []
	var any := false
	for y in CHUNK:
		for x in CHUNK:
			var p := Vector2i(x, y)
			var k := Adventure.water_kind(st, base.x + x, base.y + y, dry)
			var v: int = g._at(p)
			match k:
				Adventure.W_SAND:
					if v == EngineBase.WATER or v == PIT or (v == WALL and not cave):
						g._put(p, FLOOR)
						gone[p] = true
					if g._at(p) != WALL:
						if not snowy:
							g.gset(p, MapGenerator.G_SAND)
						sand.append(p)
					any = true
				Adventure.W_SHALLOW, Adventure.W_SEA:
					g._put(p, EngineBase.WATER)
					g.gset(p, MapGenerator.G_DEEP if k == Adventure.W_SEA else MapGenerator.G_NONE)
					gone[p] = true
					any = true
				Adventure.W_LAKE, Adventure.W_RIVER:
					if cave and v == WALL:
						continue
					g._put(p, EngineBase.WATER)
					g.gset(p, MapGenerator.G_NONE)
					gone[p] = true
					any = true
	if not any:
		return
	g.props = g.props.filter(func(pr):
		for dx in int(pr.get("w", 1)):
			for dy in int(pr.get("h", 1)):
				if gone.has(Vector2i(int(pr.x) + dx, int(pr.y) + dy)):
					return false
		return true)
	# Palms on the beach, back from the water's edge.
	if snowy or cave:
		return
	for p in sand:
		if g.rng.randf() < 0.035 and g._at(p) == FLOOR and not g._near(p, EngineBase.WATER, 1) and not g._near(p, WALL, 1):
			g._put(p, WALL)
			g.prop("palm", p.x, p.y)

## A road through the wilds (an ambush start): two rows of packed dirt along the chunk's middle, where a town's
## streets run, so it leads straight into the first town; the verges either side cleared.
static func _road_chunk(g) -> void:
	var r0 := CHUNK / 2 - 1
	for x in CHUNK:
		for k in range(-1, 3):
			var p := Vector2i(x, r0 + k)
			if k in [0, 1] or g._at(p) in [WALL, PIT, EngineBase.WATER]:
				g._put(p, FLOOR)
			if k in [0, 1]:
				g.gset(p, MapGenerator.G_DIRT)
				g.keep_clear[p] = true
	g.props = g.props.filter(func(p): return int(p.y) + int(p.get("h", 1)) <= r0 - 1 or int(p.y) > r0 + 2)

## The rock around a wild start's Underdark caves (world rect `r`; this chunk's world corner `base`): two
## squares of solid wall along every side, but for the cave mouth: a 3-square gap in the middle of the west
## side of the first chunk, with a short tunnel in so it meets the cave's own passages.
static func _seal_underdark(g, r: Rect2i, base: Vector2i) -> void:
	for y in CHUNK:
		for x in CHUNK:
			var wp := base + Vector2i(x, y)
			var mouth := wp.x < r.position.x + 5 and wp.y >= r.position.y + 9 and wp.y <= r.position.y + 11
			if mouth:
				g._put(Vector2i(x, y), FLOOR)
				g.keep_clear[Vector2i(x, y)] = true
			elif wp.x < r.position.x + 2 or wp.y < r.position.y + 2 or wp.x >= r.end.x - 2 or wp.y >= r.end.y - 2:
				g._put(Vector2i(x, y), WALL)
	g.props = g.props.filter(func(p): return not g.keep_clear.has(Vector2i(int(p.x), int(p.y))))

## Open ground before the cave mouth (the chunk west of the caves): a clear way to the gap in the rock on the
## east edge, with boulders either side of it.
static func _mouth_chunk(g) -> void:
	for x in range(8, CHUNK):
		for y in range(8, 13):
			var p := Vector2i(x, y)
			g._put(p, FLOOR)
			if y >= 9 and y <= 11:
				g.keep_clear[p] = true
	for p in [Vector2i(15, 7), Vector2i(15, 8), Vector2i(16, 8)]:
		g._put(p, FLOOR)
	for p in [Vector2i(18, 6), Vector2i(19, 6), Vector2i(19, 7), Vector2i(18, 13), Vector2i(19, 13), Vector2i(19, 14)]:
		g._put(p, WALL)
		g.prop("stone", p.x, p.y)
	g.props = g.props.filter(func(p): return str(p.k) == "stone" or not Rect2i(8, 7, CHUNK - 8, 7).has_point(Vector2i(int(p.x), int(p.y))))
	g.label("Cave to the Underdark", 15.0, 12.5, "place", "")

## A goblin camp in the middle of the chunk: a ring of cleared, trampled ground inside a log palisade with two
## gates, tents around a fire, bedrolls, a banner and the plunder. Returns {"gates": [cells just inside each
## gate, for sentries], "hoard": the cell for the chief's chest, beside the biggest tent}.
static func _camp_chunk(g) -> Dictionary:
	var c := Vector2i(CHUNK / 2, CHUNK / 2)
	var rad := float(Adventure.CAMP_R)
	var rng: RandomNumberGenerator = g.rng
	var dirs: Array = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	StructureBuilder.shuffle(dirs, rng)
	var gate_dirs: Array = dirs.slice(0, 2)
	var gates: Array = []
	g.props = g.props.filter(func(p): return Vector2(Vector2i(int(p.x), int(p.y)) - c).length() > rad + 1.5)
	for y in CHUNK:
		for x in CHUNK:
			var p := Vector2i(x, y)
			var d := Vector2(p - c).length()
			if d > rad + 1.5:
				continue
			g._put(p, FLOOR)
			if d < rad - 0.5:
				g.gset(p, MapGenerator.G_DIRT)
			elif d <= rad + 0.5:
				# The palisade, but for the gates (3 squares wide).
				var gap := false
				for gd in gate_dirs:
					var v: Vector2i = p - c
					if (gd.x != 0 and signi(v.x) == gd.x and absi(v.y) <= 1) or (gd.y != 0 and signi(v.y) == gd.y and absi(v.x) <= 1):
						gap = true
				if gap:
					g.gset(p, MapGenerator.G_DIRT)
					g.keep_clear[p] = true
				else:
					g._put(p, WALL)
					g.gset(p, MapGenerator.G_DIRT)
	for gd in gate_dirs:
		var inner: Vector2i = c + gd * (int(rad) - 2)
		gates.append(inner)
		g.keep_clear[inner] = true
		for side in [-2, 2]:
			var post: Vector2i = c + gd * int(rad) + Vector2i(gd.y, gd.x) * side
			if g._in(post):
				g._put(post, WALL)
				g.prop("gatepost", post.x, post.y)
	g._put(c, DIFFICULT)
	g.prop("fire", c.x, c.y)
	# Tents in a ring, the first (the chief's) the biggest.
	var a0 := rng.randf() * TAU
	var hoard := Vector2i(-1, -1)
	for i in 5:
		var ang := a0 + TAU * i / 5.0
		var tp := c + Vector2i(roundi(cos(ang) * 4.6), roundi(sin(ang) * 4.6)) - Vector2i(1, 1)
		var sz := 3 if i == 0 else 2
		var ok := true
		for a in sz:
			for b in sz:
				var q := tp + Vector2i(a, b)
				if not g._in(q) or g._at(q) != FLOOR or g.keep_clear.has(q) or maxi(absi(q.x - c.x), absi(q.y - c.y)) < 2:
					ok = false
		if not ok:
			continue
		for a in sz:
			for b in sz:
				g._put(tp + Vector2i(a, b), WALL)
		g.prop("tent", tp.x, tp.y, sz, sz)
		if i == 0:
			# The hoard, on the fire side of the chief's tent.
			var mid := Vector2(tp) + Vector2(sz, sz) * 0.5
			var toward := (Vector2(c) - mid).normalized()
			var q := Vector2i((mid + toward * (sz * 0.5 + 0.8)).floor())
			if g._in(q) and g._at(q) == FLOOR and q != c:
				hoard = q
	for d in [Vector2i(-1, -2), Vector2i(2, -1), Vector2i(-2, 1), Vector2i(1, 2)]:
		var q: Vector2i = c + d
		if g._at(q) == FLOOR and q != hoard and rng.randf() < 0.75:
			g.prop("bedroll", q.x, q.y)
	var bq := c + Vector2i(0, -2)
	if g._at(bq) == FLOOR and bq != hoard:
		g._put(bq, WALL)
		g.prop("banner", bq.x, bq.y)
	if hoard.x < 0:
		for d in [Vector2i(3, 0), Vector2i(-3, 0), Vector2i(0, 3), Vector2i(0, -3)]:
			if g._at(c + d) == FLOOR:
				hoard = c + d
				break
	if hoard.x >= 0:
		g.keep_clear[hoard] = true
	return {"gates": gates, "hoard": hoard}

## Open country: clumps of trees or boulders, pools, rough ground, pits and cover, as the terrain's sliders say.
static func _outdoor_chunk(g) -> void:
	g.cells.fill(FLOOR)
	for i in g._density(float(g.s.obstacles), 0.06):
		var c: Vector2i = g._random_cell_of([FLOOR])
		if c.x >= 0:
			g._blob(c, g.rng.randf_range(0.6, 2.2), WALL, [FLOOR])
	g._overlays([FLOOR])

## Caves: smoothed random rock (open at the chunk's edges), with a winding tunnel from the middle of the chunk
## to the middle of each edge so neighbouring chunks meet.
static func _cave_chunk(g) -> void:
	var w: int = g.w
	var h: int = g.h
	var fill := lerpf(0.4, 0.55, float(g.s.obstacles))
	for y in h:
		for x in w:
			g.cells[y * w + x] = WALL if g.rng.randf() < fill else FLOOR
	for it in 4:
		var nxt: PackedByteArray = g.cells.duplicate()
		for y in h:
			for x in w:
				var n := 0
				for dy in range(-1, 2):
					for dx in range(-1, 2):
						if dx == 0 and dy == 0:
							continue
						var q := Vector2i(x + dx, y + dy)
						# Beyond the chunk counts as half rock, so edges neither seal nor gape.
						if not g._in(q):
							n += 1 if (x + y + it) % 2 == 0 else 0
						elif g.cells[q.y * w + q.x] == WALL:
							n += 1
				nxt[y * w + x] = WALL if n >= 5 else (FLOOR if n <= 3 else g.cells[y * w + x])
		g.cells = nxt
	var mid := Vector2i(w / 2, h / 2)
	for target in [Vector2i(w / 2, 0), Vector2i(w / 2, h - 1), Vector2i(0, h / 2), Vector2i(w - 1, h / 2)]:
		var p: Vector2i = mid
		var guard := 0
		while p != target and guard < 200:
			guard += 1
			for dy in 2:
				for dx in 2:
					if g._in(p + Vector2i(dx, dy)):
						g._put(p + Vector2i(dx, dy), FLOOR)
			var dv: Vector2i = target - p
			if g.rng.randf() < 0.3:
				p += Vector2i(0, signi(dv.y)) if absi(dv.x) > absi(dv.y) else Vector2i(signi(dv.x), 0)
				p += Vector2i(g.rng.randi_range(-1, 1), 0) if dv.x == 0 else Vector2i(0, g.rng.randi_range(-1, 1))
			else:
				p += Vector2i(signi(dv.x), 0) if absi(dv.x) >= absi(dv.y) else Vector2i(0, signi(dv.y))
			p = Vector2i(clampi(p.x, 0, w - 1), clampi(p.y, 0, h - 1))
		g._put(target, FLOOR)
	g._overlays([FLOOR])

## Town streets: a crossroads through the middle of every chunk (so streets run on from chunk to chunk), with a
## building or an open yard in each of the four blocks between them.
## `fixed` (Adventure towns): what stands in each block (NW, NE, SW, SE; see Adventure.TOWN_KINDS), and the shops
## and inn among them are returned as sites of town `town` ({"i", "kind", "shop", "name", "town", "rect"}).
static func _town_chunk(g, fixed: Array = [], town := "") -> Array:
	var sites: Array = []
	var style := str(g.s.get("style", "human"))
	if not StructureBuilder.STYLE_MATS.has(style):
		style = "human"
	var mats: Dictionary = StructureBuilder.STYLE_MATS[style]
	var w: int = g.w
	var h: int = g.h
	g.cells.fill(FLOOR)
	var lot_mat: int = MapGenerator.G_FLAG if style == "dwarf" else MapGenerator.G_GRASS
	g.ground.fill(lot_mat)
	var r0 := w / 2 - 1   # street rows / columns r0 and r0 + 1
	for i in w:
		for k in 2:
			g.gset(Vector2i(i, r0 + k), int(mats.street))
			g.gset(Vector2i(r0 + k, i), int(mats.street))
			g.keep_clear[Vector2i(i, r0 + k)] = true
			g.keep_clear[Vector2i(r0 + k, i)] = true
	# Four blocks: [rect, the side facing the crossroads].
	var q := r0   # block size along each axis
	var blocks: Array = [[Rect2i(0, 0, q, q), ["south", "east"]], [Rect2i(r0 + 2, 0, w - r0 - 2, q), ["south", "west"]],
		[Rect2i(0, r0 + 2, q, h - r0 - 2), ["north", "east"]], [Rect2i(r0 + 2, r0 + 2, w - r0 - 2, h - r0 - 2), ["north", "west"]]]
	var built := float(g.s.get("obstacles", 0.6))
	for bi in blocks.size():
		var bl: Array = blocks[bi]
		var r: Rect2i = bl[0]
		var side: String = bl[1][g.rng.randi() % 2]
		var want := str(fixed[bi]) if bi < fixed.size() else ""
		if want == "yard" or (want == "" and g.rng.randf() > 0.25 + built * 0.7):
			_yard(g, r)
			continue
		var kinds := ["house", "house", "house", "shop", "smithy", "apothecary", "stable"]
		if r.size.x >= 9 and r.size.y >= 9 and g.rng.randf() < 0.15:
			kinds = ["chapel"]
		var kind: String = kinds[g.rng.randi() % kinds.size()]
		if want != "":
			# An inn is a house with beds to let; a curio shop is built like any shop.
			kind = {"inn": "house", "magic": "shop", "bazaar": "shop"}.get(want, want)
		var sz: Array = StructureBuilder.SIZES.get(kind, [5, 7, 5, 6])
		if want == "bazaar":
			sz = [8, 12, 7, 10]   # a grand bazaar fills its block (along, depth: clipped to the block below)
		var along := mini(g.rng.randi_range(int(sz[0]), int(sz[1])), (r.size.x if side in ["north", "south"] else r.size.y) - 1)
		var depth := mini(g.rng.randi_range(int(sz[2]), int(sz[3])), (r.size.y if side in ["north", "south"] else r.size.x) - 1)
		if along < 5 or depth < 5:
			_yard(g, r)
			continue
		var bw := along if side in ["north", "south"] else depth
		var bh := depth if side in ["north", "south"] else along
		# Flush against the street it faces, a step back from the other one.
		var bx := r.position.x + (r.size.x - bw) / 2
		var by := r.position.y + (r.size.y - bh) / 2
		match side:
			"south": by = r.end.y - bh
			"north": by = r.position.y
			"east": bx = r.end.x - bw
			"west": bx = r.position.x
		var nl: int = g.labels.size()
		var made: Dictionary = StructureBuilder.building(g, Rect2i(bx, by, bw, bh), side, kind, style, mats)
		if want == "inn" or Adventure.SHOP_OF.has(want):
			var nm := str(made.get("name", ""))
			if want == "inn":
				nm = str(TavernGenerator.make_info(g.rng, style).name)
			elif want == "magic":
				nm = "%s's Curios" % NameGen.first_name(g.rng, NameGen.race_for(g.rng, style))
			elif want == "bazaar":
				nm = "Grand Bazaar of %s" % town if town != "" else "Grand Bazaar"
			if g.labels.size() > nl:
				g.labels[nl].text = nm
			else:
				var rr := Rect2i(bx, by, bw, bh)
				g.label(nm, rr.position.x + rr.size.x / 2.0, float(rr.end.y) - 0.5 if side == "north" else float(rr.position.y) + 0.5, "shop", "")
			sites.append({"i": bi, "kind": want, "shop": str(Adventure.SHOP_OF.get(want, "")), "name": nm, "town": town, "rect": Rect2i(bx, by, bw, bh)})
	# Trees and a few rough patches between the buildings.
	for i in g._density(float(g.s.get("cover", 0.3)), 0.03):
		var c: Vector2i = g._random_cell_of([FLOOR])
		if c.x >= 0 and not g.keep_clear.has(c) and not g._near(c, WALL, 1) and g.gat(c) == lot_mat:
			g._put(c, WALL)
			g.prop("tree", c.x, c.y)
	var keep_d := float(g.s.get("difficult", 0.25))
	g.s.difficult = keep_d * 0.4
	g.s.cover = 0.0
	var keep_pits := float(g.s.get("pits", 0.0))
	g.s.pits = 0.0
	g._overlays([FLOOR])
	g.s.pits = keep_pits
	for k in g.keep_clear:
		if g._in(k) and g._at(k) == DIFFICULT:
			g._put(k, FLOOR)
	return sites

## An open yard: a well, a cart or a few crates, the rest grass.
static func _yard(g, r: Rect2i) -> void:
	var c := r.get_center()
	match g.rng.randi() % 4:
		0:
			g._put(c, WALL)
			g.prop("well", c.x, c.y)
		1:
			g._fill_rect(Rect2i(c.x - 1, c.y, 2, 1), DIFFICULT)
			g.prop("cart", c.x - 1, c.y, 2, 1)
		2:
			for d in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1)]:
				g._put(c + d, DIFFICULT)
				g.prop("crate" if g.rng.randf() < 0.6 else "barrel", c.x + d.x, c.y + d.y)
		_:
			pass

# ================================================================ the atlas (world map)

## The map only keeps `max` cells a side, so ground the party walked away from is dropped (see _trim). The atlas
## remembers what the party has seen of it, for the world map (WorldMapPanel): st.atlas = {"cx,cy": bytes},
## one byte per cell of a CHUNK × CHUNK world chunk, 0 = never seen, otherwise atlas_code(terrain, ground).
## The host keeps it; players get a copy when they open the world map (Session.request_world_map).
const ATLAS_MAX := 4000

static func atlas_code(kind: int, ground: int) -> int:
	return 1 + clampi(kind, 0, 4) * 40 + clampi(ground, 0, 39)

## [terrain kind, ground code] of an atlas byte (code > 0).
static func atlas_decode(code: int) -> Array:
	return [(code - 1) / 40, (code - 1) % 40]

static func atlas_key(cx: int, cy: int) -> String:
	return "%d,%d" % [cx, cy]

## What the party has seen of the map now: a w × h mask, or an empty array when fog is off (everything).
static func party_known(eng: EngineBase) -> PackedByteArray:
	var s: Dictionary = eng.s
	if not Fog.enabled(s):
		return PackedByteArray()
	var n: int = int(s.w) * int(s.h)
	var known := PackedByteArray()
	known.resize(n)
	var seen: Dictionary = s.get("fog_seen", {})
	for k in Fog.memory_keys(eng, 0):
		var m = seen.get(k, null)
		if m is PackedByteArray and m.size() == n:
			known = Fog._or_into(known, m)
	return known

## Write the known cells of local rect r (the whole map when r is empty) into `chunks` ({"cx,cy": bytes}), with
## the map's origin at world (ox, oy). Cells not known keep what the chunk had. Used by the host (st.atlas) and
## by the world map window (the map on screen now, drawn over the atlas).
static func paint_chunks(chunks: Dictionary, s: Dictionary, known: PackedByteArray, ox: int, oy: int, r := Rect2i()) -> void:
	var w: int = int(s.get("w", 0))
	var h: int = int(s.get("h", 0))
	var cells: PackedByteArray = s.get("cells", PackedByteArray())
	if w <= 0 or h <= 0 or cells.size() != w * h:
		return
	var ground: PackedByteArray = s.get("ground", PackedByteArray())
	var has_ground := ground.size() == w * h
	var all := known.size() != w * h
	var area := Rect2i(0, 0, w, h) if r.size == Vector2i.ZERO else r.intersection(Rect2i(0, 0, w, h))
	if area.size.x <= 0 or area.size.y <= 0:
		return
	var c0 := Vector2i(floori(float(area.position.x + ox) / CHUNK), floori(float(area.position.y + oy) / CHUNK))
	var c1 := Vector2i(floori(float(area.end.x - 1 + ox) / CHUNK), floori(float(area.end.y - 1 + oy) / CHUNK))
	for cy in range(c0.y, c1.y + 1):
		for cx in range(c0.x, c1.x + 1):
			# This chunk's cells, in local coordinates, clipped to the area.
			var cr := Rect2i(cx * CHUNK - ox, cy * CHUNK - oy, CHUNK, CHUNK).intersection(area)
			if cr.size.x <= 0 or cr.size.y <= 0:
				continue
			var key := atlas_key(cx, cy)
			var bytes: PackedByteArray = chunks.get(key, PackedByteArray())
			var fresh := bytes.size() != CHUNK * CHUNK
			if fresh:
				bytes = PackedByteArray()
				bytes.resize(CHUNK * CHUNK)
			var any := false
			for y in range(cr.position.y, cr.end.y):
				var row: int = y * w
				var brow: int = (y + oy - cy * CHUNK) * CHUNK - cx * CHUNK + ox
				for x in range(cr.position.x, cr.end.x):
					var i: int = row + x
					if all or known[i]:
						bytes[brow + x] = atlas_code(cells[i], ground[i] if has_ground else 0)
						any = true
			if any or not fresh:
				chunks[key] = bytes

## Host: remember what the party knows of local rect r (the whole map when empty) in the atlas.
static func atlas_record(eng: EngineBase, r := Rect2i()) -> void:
	if not enabled(eng.s):
		return
	var st: Dictionary = eng.s.stream
	if not st.get("atlas", null) is Dictionary:
		st.atlas = {}
	paint_chunks(st.atlas, eng.s, party_known(eng), int(st.ox), int(st.oy), r)
	if st.atlas.size() > ATLAS_MAX:
		# Forget the chunks farthest from where the party is now.
		var mid := Vector2(int(st.ox) + int(eng.s.w) / 2.0, int(st.oy) + int(eng.s.h) / 2.0) / CHUNK
		var keys: Array = st.atlas.keys()
		var dist := func(k: String) -> float:
			var p := k.split(",")
			return Vector2(int(p[0]), int(p[1])).distance_squared_to(mid)
		keys.sort_custom(func(a, b): return dist.call(a) < dist.call(b))
		for k in keys.slice(ATLAS_MAX):
			st.atlas.erase(k)

## An atlas from a saved map, checked (bytes may come back from a JSON map file as arrays of numbers).
static func atlas_clean(a) -> Dictionary:
	var out := {}
	if not a is Dictionary:
		return out
	for k in a:
		var p := str(k).split(",")
		if p.size() != 2 or not p[0].is_valid_int() or not p[1].is_valid_int():
			continue
		var v = a[k]
		var bytes := PackedByteArray()
		if v is PackedByteArray:
			bytes = v.duplicate()
		elif v is Array:
			bytes = PackedByteArray(v)
		elif v is String:
			# JSON.stringify writes a PackedByteArray as the text "[0, 1, ...]".
			var arr = JSON.parse_string(v)
			if arr is Array:
				bytes = PackedByteArray(arr)
		if bytes.size() == CHUNK * CHUNK:
			out[atlas_key(int(p[0]), int(p[1]))] = bytes
	return out

## Towns the party has seen on an Adventure map: [{"name", "x", "y"}] (world cell at the middle of the town's
## shops and inns), for the world map.
static func atlas_towns(st: Dictionary) -> Array:
	var rects := {}
	for site in st.get("sites", []):
		var t := str(site.get("town", ""))
		var r = site.get("rect", [])
		if t == "" or not r is Array or r.size() != 4:
			continue
		var rr := Rect2i(int(r[0]), int(r[1]), int(r[2]), int(r[3]))
		rects[t] = rects[t].merge(rr) if rects.has(t) else rr
	var atlas: Dictionary = st.get("atlas", {}) if st.get("atlas", null) is Dictionary else {}
	var out: Array = []
	for t in rects:
		var rr: Rect2i = rects[t]
		if _atlas_knows(atlas, rr):
			var c := rr.get_center()
			out.append({"name": t, "x": c.x, "y": c.y})
	return out

## Whether the atlas has any seen cell in world rect r.
static func _atlas_knows(atlas: Dictionary, r: Rect2i) -> bool:
	for cy in range(floori(float(r.position.y) / CHUNK), floori(float(r.end.y - 1) / CHUNK) + 1):
		for cx in range(floori(float(r.position.x) / CHUNK), floori(float(r.end.x - 1) / CHUNK) + 1):
			var b = atlas.get(atlas_key(cx, cy), null)
			if not b is PackedByteArray:
				continue
			var cr := Rect2i(cx * CHUNK, cy * CHUNK, CHUNK, CHUNK).intersection(r)
			for y in range(cr.position.y, cr.end.y):
				for x in range(cr.position.x, cr.end.x):
					if b[(y - cy * CHUNK) * CHUNK + x - cx * CHUNK]:
						return true
	return false
