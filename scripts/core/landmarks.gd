class_name Landmarks
## Landmarks (Adventure world generation 8): a few huge features out in the wilds, seen from afar, to steer by.
##
## - The world is cut into cells of GRID × GRID regions; about CHANCE of them hold one landmark, so a few stand in
##   every 10 × 10 regions. Its kind follows the land at its middle (KINDS: a giant tree in the woods, a volcano
##   in the mountains...). It covers N × N chunks of a region with no town, lair or Underdark pocket in it (their
##   rolls are read, not placed, so nothing has to be moved), off the first map and the region the party set out
##   in, and on dry land. Roads go round it, ridges and minor sites keep off it, lakes and rivers stay out.
## - The party sees a landmark coming before they see its ground: within SPOT regions it goes on the world map
##   (and the log names it and where it lies). Its height carries that far.
## - Every landmark has something beside it worth the walk: a minor site (Sites) of a kind that suits it, forced in
##   the first of the chunks next to it that will take one (see companions; Sites._place asks).
## - A landmark records its footprint (squares) and height (feet), so a 3D view can raise it on the skyline. Its
##   ground is cells, ground codes and props, like everything else (docs/world_kinds.md lists them).
## Everything is worked out from the world seed (plan() is cached), so a network client finds the same landmarks.

const CHUNK := 20
const GRID := 5          # regions a side per landmark cell
const CHANCE := 0.75     # chance a cell holds a landmark (some spots don't fit)
const N := 2             # chunks a side
const SPOT := 3          # regions from which the party makes a landmark out
const GEN := 8
const KEEP := 255

const FLOOR := EngineBase.FLOOR
const WALL := EngineBase.WALL
const DIFFICULT := EngineBase.DIFFICULT
const WATER := EngineBase.WATER
const PIT := EngineBase.PIT

## Landmark kinds: name, height in feet (how high it rises above the land), what the minor site beside it may be,
## and weights by the biome at its middle (Adventure.BIOMES).
const KINDS := {
	"giant_tree": {"name": "Giant tree", "height": 180, "sites": ["shrine", "hermit", "campsite"],
		"w": {"forest": 3.0, "taiga": 2.0, "swamp": 1.2, "tundra": 0.3}},
	"broken_tower": {"name": "Broken wizard's tower", "height": 90, "sites": ["den", "stones", "watchtower"],
		"w": {"forest": 1.0, "badlands": 1.6, "graveyard": 1.8, "swamp": 1.0, "tundra": 1.0, "taiga": 0.8, "mountain": 0.6, "frozen_marsh": 0.6}},
	"volcano": {"name": "Smoking volcano", "height": 400, "sites": ["den", "campsite", "stones"],
		"w": {"mountain": 3.0, "badlands": 2.2, "tarns": 1.0, "tundra": 0.4}},
	"waterfall": {"name": "Great waterfall", "height": 220, "sites": ["campsite", "hermit", "shrine"],
		"w": {"tarns": 3.0, "mountain": 2.0, "forest": 1.0, "taiga": 1.0}},
	"colossus": {"name": "Fallen colossus", "height": 35, "sites": ["stones", "den", "shrine", "campsite"],
		"w": {"badlands": 2.0, "graveyard": 2.0, "forest": 1.0, "tundra": 1.0, "swamp": 0.6, "mountain": 0.5}},
}
const TREE_NAMES := ["the Elder Oak", "the Old Mother", "Grandfather Ash", "the World-Root", "the Thousand-Year Elm", "the Crownwood", "the Moonbough"]
const PEAKS := ["Mount Cinder", "the Smoking Crown", "Ember Peak", "the Ashen Throne", "Old Smoulder", "Mount Brimstone", "the Red Chimney"]
const FALLS := ["Thunderfall", "the Bridal Veil", "Silverdrop Falls", "the White Roar", "Mistfall", "Skyspill Falls", "the Long Plunge"]
const COLOSSI := ["the Fallen King", "the Sleeping Giant", "the Broken Queen", "the Lost Warden", "the Stone Titan", "the Forgotten God"]
const WIZARDS := ["Zarathen", "Mordwyn", "Elspeth the Grey", "Ithalor", "Vaskar", "Morgane", "Quillon", "Thessaly"]

static var _cache := {}
static var _plans := {}

static func on(st: Dictionary) -> bool:
	return bool(st.get("adv", false)) and Adventure.gen(st) >= GEN and not Adventure._below(st) and not Adventure._fey(st)

static func _world_key(st: Dictionary) -> Array:
	return [Adventure._seed(st), st.get("home", null), st.get("first", null), st.get("start", null), Adventure.gen(st), Adventure._base(st), Adventure.pace(st)]

## The landmark cell holding region r.
static func cell_of_region(r: Vector2i) -> Vector2i:
	return Vector2i(floori(float(r.x) / GRID), floori(float(r.y) / GRID))

# ================================================================ where landmarks stand

## The landmark of cell `gc` ({} when it has none): {"key" ("gx,gy"), "kind", "name", "ck" ([x, y] north-west
## chunk), "n", "rect" (world cells), "region" ([x, y]), "height" (ft), "foot" ([w, h] squares), "companions"
## ([[cx, cy], ...]: chunks beside it, in the order a site is tried)}.
static func in_cell(st: Dictionary, gc: Vector2i) -> Dictionary:
	if not on(st):
		return {}
	var key := hash(_world_key(st) + [gc])
	if _cache.has(key):
		return _cache[key]
	var out := _place(st, gc)
	if _cache.size() > 4096:
		_cache.clear()
	_cache[key] = out
	return out

static func _place(st: Dictionary, gc: Vector2i) -> Dictionary:
	var sd := Adventure._seed(st)
	# Armory chat 21: a landmark the DM placed (World Painter) is this cell's one.
	var pl := PlacePaint.landmark_in_cell(st, gc)
	if not pl.is_empty():
		return _painted(st, gc, pl)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([sd, gc.x, gc.y, "landmark"])
	if rng.randf() >= CHANCE:
		return {}
	var R := Adventure.REGION
	# Calm wilds (pace 2): more lairs leave fewer free regions, so a cell looks harder for one (landmarks are set pieces too).
	for attempt in (14 if Adventure.pace(st) >= 2 else 6):
		var r := gc * GRID + Vector2i(rng.randi_range(0, GRID - 1), rng.randi_range(0, GRID - 1))
		var ck := r * R + Vector2i(rng.randi_range(0, R - N), rng.randi_range(0, R - N))
		if not _region_free(st, r) or not _spot_ok(st, ck):
			continue
		var rect := Rect2i(ck * CHUNK, Vector2i(N, N) * CHUNK)
		var biome := Adventure.biome_at(st, Vector2(rect.get_center()))
		var kind := ""
		var tot := 0.0
		for k in KINDS:
			tot += float(KINDS[k].w.get(biome, 0.0))
		if tot <= 0.0:
			continue
		var roll := rng.randf() * tot
		for k in KINDS:
			roll -= float(KINDS[k].w.get(biome, 0.0))
			if roll <= 0.0 and float(KINDS[k].w.get(biome, 0.0)) > 0.0:
				kind = str(k)
				break
		if kind == "":
			continue
		var out := {"key": "%d,%d" % [gc.x, gc.y], "kind": kind, "ck": [ck.x, ck.y], "n": N, "rect": rect, "region": [r.x, r.y],
			"height": int(KINDS[kind].height), "foot": [N * CHUNK, N * CHUNK], "biome": biome}
		out.name = _name(kind, rng)
		# The chunks beside it where its minor site may stand: one off the middle of each side, in a seeded order.
		var sides: Array = [ck + Vector2i(-1, rng.randi_range(0, N - 1)), ck + Vector2i(N, rng.randi_range(0, N - 1)),
			ck + Vector2i(rng.randi_range(0, N - 1), -1), ck + Vector2i(rng.randi_range(0, N - 1), N)]
		StructureBuilder.shuffle(sides, rng)
		out.companions = sides.map(func(c): return [c.x, c.y])
		return out
	return {}

## The landmark the DM placed in cell gc (PlacePaint record pl), centred on the click inside its region; {} where it can't
## stand (a town's region, the first map: the warnings say so). "painted": the record's id.
static func _painted(st: Dictionary, gc: Vector2i, pl: Dictionary) -> Dictionary:
	var R := Adventure.REGION
	var w: Vector2 = pl.w
	var r := Adventure._region_of(Adventure._chunk_of(w))
	if Adventure.region_town(st, r) != Adventure.NO_TOWN or r == Adventure._region_of(Adventure.first_town(st)):
		return {}
	var ck := Adventure._chunk_of(w) - Vector2i(N / 2, N / 2)
	ck.x = clampi(ck.x, r.x * R, r.x * R + R - N)
	ck.y = clampi(ck.y, r.y * R, r.y * R + R - N)
	for dy in N:
		for dx in N:
			var c := ck + Vector2i(dx, dy)
			if Adventure._over_first(st, c) or Adventure._start_site(st, c) != "":
				return {}
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([Adventure._seed(st), gc.x, gc.y, "landmark", str(pl.id)])
	var rect := Rect2i(ck * CHUNK, Vector2i(N, N) * CHUNK)
	var kind := str(pl.kind)
	var out := {"key": "%d,%d" % [gc.x, gc.y], "kind": kind, "ck": [ck.x, ck.y], "n": N, "rect": rect, "region": [r.x, r.y],
		"height": int(KINDS[kind].height), "foot": [N * CHUNK, N * CHUNK], "biome": Adventure.biome_at(st, Vector2(rect.get_center())), "painted": str(pl.id)}
	out.name = _name(kind, rng)
	if str(pl.get("name", "")) != "":
		out.name = str(pl.name)
	var sides: Array = [ck + Vector2i(-1, rng.randi_range(0, N - 1)), ck + Vector2i(N, rng.randi_range(0, N - 1)),
		ck + Vector2i(rng.randi_range(0, N - 1), -1), ck + Vector2i(rng.randi_range(0, N - 1), N)]
	StructureBuilder.shuffle(sides, rng)
	out.companions = sides.map(func(c): return [c.x, c.y])
	return out

static func _name(kind: String, rng: RandomNumberGenerator) -> String:
	match kind:
		"giant_tree": return str(NameGen.pick(rng, TREE_NAMES))
		"broken_tower": return "the Tower of %s" % str(NameGen.pick(rng, WIZARDS))
		"volcano": return str(NameGen.pick(rng, PEAKS))
		"waterfall": return str(NameGen.pick(rng, FALLS))
		_: return str(NameGen.pick(rng, COLOSSI))

## Whether region r may hold a landmark: not where the party set out or the first town's region, and no town, lair
## or Underdark pocket in it (their rolls, read the way they are made).
static func _region_free(st: Dictionary, r: Vector2i) -> bool:
	if r == Adventure._region_of(Adventure._chunk_of(Adventure._home(st))) or r == Adventure._region_of(Adventure.first_town(st)):
		return false
	if WorldSpec.quiet_region(st, r):
		return false
	if PlacePaint.blocks(st, r, "landmark"):
		return false   # (armory chat 21: a painted town, lair or mine holds it)
	if Adventure.region_town(st, r) != Adventure.NO_TOWN:
		return false
	var lrng := RandomNumberGenerator.new()
	lrng.seed = hash([Adventure._seed(st), r.x, r.y, "lair"])
	if lrng.randf() < Lairs.chance_of(st):
		return false
	return Adventure.pocket_in_region(st, r).is_empty()

## Whether a landmark's N × N chunks fit at ck: off the first map and a start's set pieces, on dry land.
static func _spot_ok(st: Dictionary, ck: Vector2i) -> bool:
	for dy in N:
		for dx in N:
			var c := ck + Vector2i(dx, dy)
			if Adventure._over_first(st, c) or Adventure._start_site(st, c) != "":
				return false
	if Rect2i(Adventure.first_town(st) - Vector2i(2, 2), Vector2i(6, 6)).intersects(Rect2i(ck, Vector2i(N, N))):
		return false
	var rect := Rect2i(ck * CHUNK, Vector2i(N, N) * CHUNK)
	for p in [Vector2(rect.position), Vector2(rect.end.x, rect.position.y), Vector2(rect.position.x, rect.end.y), Vector2(rect.end), Vector2(rect.get_center())]:
		if Adventure.sea_value(st, p) < Adventure.BEACH_TOP + 0.05:
			return false
	return true

## The landmark covering chunk ck, or {}.
static func at_chunk(st: Dictionary, ck: Vector2i) -> Dictionary:
	if not on(st):
		return {}
	var l := in_cell(st, cell_of_region(Adventure._region_of(ck)))
	if l.is_empty() or not Rect2i(Adventure._vec(l.ck), Vector2i(N, N)).has_point(ck):
		return {}
	return l

## Landmarks in the cells within `rad` cells of chunk ck's.
static func near(st: Dictionary, ck: Vector2i, rad := 1) -> Array:
	var out: Array = []
	if not on(st):
		return out
	var g0 := cell_of_region(Adventure._region_of(ck))
	for gy in range(g0.y - rad, g0.y + rad + 1):
		for gx in range(g0.x - rad, g0.x + rad + 1):
			var l := in_cell(st, Vector2i(gx, gy))
			if not l.is_empty():
				out.append(l)
	return out

## A landmark by its key ("gx,gy"), or {}.
static func by_key(st: Dictionary, key: String) -> Dictionary:
	var p := key.split(",")
	if p.size() != 2 or not p[0].is_valid_int() or not p[1].is_valid_int():
		return {}
	return in_cell(st, Vector2i(int(p[0]), int(p[1])))

## World rects of landmarks near chunk ck that the waters keep dry (a waterfall brings its own water).
static func dry_near(st: Dictionary, ck: Vector2i) -> Array:
	var out: Array = []
	for l in near(st, ck, 1):
		var rr: Rect2i = l.rect
		if rr.grow(CHUNK).has_point(ck * CHUNK):
			out.append(rr)
	return out

## The minor-site kinds the landmark beside chunk ck wants there ([] when ck is none of its companion chunks), and
## the companion chunks that come before ck (Sites places the site in the first one that takes it).
static func companion_of(st: Dictionary, ck: Vector2i) -> Dictionary:
	if not on(st):
		return {}
	for l in near(st, ck, 1):
		var cs: Array = l.companions
		for i in cs.size():
			if Adventure._vec(cs[i]) == ck:
				return {"landmark": l, "kinds": KINDS[str(l.kind)].sites, "before": cs.slice(0, i).map(func(c): return Adventure._vec(c))}
	return {}

# ================================================================ seen from afar

static func center(l: Dictionary) -> Vector2i:
	return Rect2i(l.rect).get_center()

## The saved record of the landmarks the party has made out ({key: true}).
static func spotted(st: Dictionary) -> Dictionary:
	if not st.get("landmarks", null) is Dictionary:
		st.landmarks = {}
	return st.landmarks

static func clean(v) -> Dictionary:
	var out := {}
	if v is Dictionary:
		for k in v:
			if str(k).split(",").size() == 2:
				out[str(k)] = true
	return out

## Server, after each request: landmarks that have come within SPOT regions of a party creature go on the world
## map, and the log says what and where. Returns the log lines.
static func tick(eng: EngineBase) -> Array:
	var s: Dictionary = eng.s
	var st: Dictionary = s.get("stream", {})
	var out: Array = []
	if not on(st):
		return out
	var party: Array = eng.all_combatants().filter(func(c): return str(c.get("team", "")) == "party" and c.has("pos") and str(c.get("kind", "")) == "pc")
	if party.is_empty():
		return out
	var known := spotted(st)
	var seen_cells := {}
	for c in party:
		var wp := Vector2(c.pos.x + int(st.ox), c.pos.y + int(st.oy))
		var r := Adventure._region_of(Adventure._chunk_of(wp))
		var g0 := cell_of_region(r)
		if seen_cells.has(g0):
			continue
		seen_cells[g0] = true
		for l in near(st, Adventure._chunk_of(wp), 1):
			if known.has(str(l.key)):
				continue
			var lr := Adventure._vec(l.region)
			if maxi(absi(lr.x - r.x), absi(lr.y - r.y)) > SPOT:
				continue
			known[str(l.key)] = true
			var to := Vector2(center(l)) - wp
			var miles := to.length() * 5.0 / 5280.0
			var far := ("about %d miles" % int(round(miles))) if miles >= 1.5 else ("about %d ft" % (int(round(to.length() * 5.0 / 50.0)) * 50))
			out.append("[color=#e6c98a]🗻 %s %s: %s, %s %s. It's on the 🌍 Map.[/color]" % [_sight_verb(str(l.kind)), str(l.name),
				str(KINDS[str(l.kind)].name).to_lower(), far, Quests.compass(to)])
	return out

static func _sight_verb(kind: String) -> String:
	return {"giant_tree": "Over the land rises", "broken_tower": "On the skyline stands", "volcano": "Smoke climbs from",
		"waterfall": "A distant roar, and a plume of spray:", "colossus": "Something huge lies in the distance:"}.get(kind, "In the distance:")

static func _cap(t: String) -> String:
	return t.substr(0, 1).to_upper() + t.substr(1)

## The landmarks the party has made out, for the world map: [{"name", "kind", "x", "y", "height", "foot"}].
static func atlas_landmarks(st: Dictionary) -> Array:
	var out: Array = []
	var known = st.get("landmarks", null)
	if not known is Dictionary:
		return out
	for k in known:
		var l := by_key(st, str(k))
		if l.is_empty():
			continue
		var c := center(l)
		out.append({"name": _cap(str(l.name)), "kind": str(l.kind), "x": c.x, "y": c.y, "height": int(l.height), "foot": l.foot})
	return out

## A landmark for the innkeeper's talk ("" when none is near town t).
static func rumour(st: Dictionary, t: Vector2i) -> String:
	if not on(st):
		return ""
	var tc := Vector2(t * CHUNK) + Vector2(CHUNK, CHUNK)
	var best := {}
	var bd := INF
	for l in near(st, t, 1):
		var d := Vector2(center(l)).distance_to(tc)
		if d < bd and d < GRID * Adventure.REGION * CHUNK * 1.2:
			bd = d
			best = l
	if best.is_empty():
		return ""
	return "Folk here steer by %s, %s: %s %s of town. %s" % [_cap(str(best.name)), str(KINDS[str(best.kind)].name).to_lower(),
		_miles(bd), Quests.compass(Vector2(center(best)) - tc),
		"They say there's something worth finding beside it."]

## "about N miles" for a distance in squares ("about a mile" under one and a half).
static func _miles(squares: float) -> String:
	var m := int(round(squares * 5.0 / 5280.0))
	return "about a mile" if m <= 1 else "about %d miles" % m

# ================================================================ the ground

## Landmark l's whole ground in landmark-local cells (0 .. N*CHUNK): {"n", "cells", "ground" (KEEP = the chunk's
## own), "props", "labels"}.
static func plan(st: Dictionary, l: Dictionary) -> Dictionary:
	var key := hash(_world_key(st) + [str(l.key), "plan"])
	if _plans.has(key):
		return _plans[key]
	var S := N * CHUNK
	var g := MapGenerator.new()
	g.s = {"style": "human"}
	g.w = S
	g.h = S
	g.cells = PackedByteArray()
	g.cells.resize(S * S)
	g.cells.fill(KEEP)
	g.ground = PackedByteArray()
	g.ground.resize(S * S)
	g.ground.fill(KEEP)
	g.rng.seed = hash([Adventure._seed(st), str(l.key), "landmarkplan"])
	var rng: RandomNumberGenerator = g.rng
	match str(l.kind):
		"giant_tree": _tree(g, rng)
		"broken_tower": _tower(g, rng)
		"volcano": _volcano(g, rng)
		"waterfall": _waterfall(g, rng)
		_: _colossus(g, rng)
	g.label(_cap(str(l.name)), S / 2.0, 2.5, "place", "")
	var p := {"n": S, "cells": g.cells, "ground": g.ground, "props": g.props, "labels": g.labels}
	if _plans.size() > 24:
		_plans.clear()
	_plans[key] = p
	return p

static func _cell(g, q: Vector2i, v: int, gr := -1) -> void:
	if not g._in(q):
		return
	g._put(q, v)
	if gr >= 0:
		g.gset(q, gr)

static func _disc(g, c: Vector2, r0: float, r1: float, v: int, gr := -1) -> void:
	for y in g.h:
		for x in g.w:
			var d := Vector2(x + 0.5, y + 0.5).distance_to(c)
			if d >= r0 and d < r1:
				_cell(g, Vector2i(x, y), v, gr)

## A tree older than the kingdoms: a trunk of living wood seven squares across, roots snaking out over the
## clearing it shades, mushrooms and fallen boughs among them, and a hollow at its foot.
static func _tree(g, rng: RandomNumberGenerator) -> void:
	var c := Vector2(20, 21)
	_disc(g, c, 0.0, 15.0, FLOOR, MapGenerator.G_GRASS)
	_disc(g, c, 0.0, 3.8, WALL, MapGenerator.G_LEAF)
	# The hollow: a way into the trunk's heart from the south.
	for q in [Vector2i(20, 23), Vector2i(20, 24), Vector2i(19, 22), Vector2i(20, 22), Vector2i(21, 22), Vector2i(20, 21)]:
		_cell(g, q, FLOOR, MapGenerator.G_LEAF)
	g.prop("mushroom", 19, 21)
	g.prop("mushroom", 21, 21)
	# Roots: rough ground in eight winding arms.
	for i in 8:
		var ang := TAU * i / 8.0 + rng.randf_range(-0.2, 0.2)
		var p := c + Vector2(cos(ang), sin(ang)) * 3.5
		for step in 10:
			ang += rng.randf_range(-0.35, 0.35)
			p += Vector2(cos(ang), sin(ang))
			var q := Vector2i(p.floor())
			if g._in(q) and g._at(q) != WALL:
				_cell(g, q, DIFFICULT, MapGenerator.G_GRASS)
	for i in 14:
		var ang := rng.randf() * TAU
		var q := Vector2i((c + Vector2(cos(ang), sin(ang)) * rng.randf_range(5.0, 13.0)).floor())
		if g._in(q) and g._at(q) == FLOOR:
			g.prop("mushroom" if i % 3 else "branch", q.x, q.y)
	for i in 6:
		var ang := rng.randf() * TAU
		var q := Vector2i((c + Vector2(cos(ang), sin(ang)) * rng.randf_range(6.0, 12.0)).floor())
		if g._in(q) and g._at(q) == FLOOR:
			g.prop("flowers", q.x, q.y)

## A wizard's tower that something broke: a ring of dressed stone with its east side fallen into a field of
## rubble, flagstones and a stair inside, a brazier still burning with no one to feed it, rune circles on the floor.
static func _tower(g, rng: RandomNumberGenerator) -> void:
	var c := Vector2(20, 20)
	_disc(g, c, 0.0, 13.0, FLOOR, -1)
	_disc(g, c, 5.0, 7.0, WALL, MapGenerator.G_FLAG)
	_disc(g, c, 0.0, 5.0, FLOOR, MapGenerator.G_FLAG)
	# The fallen side: the wall broken open, rubble thrown far across the ground.
	for y in g.h:
		for x in g.w:
			var q := Vector2i(x, y)
			var v := Vector2(x + 0.5, y + 0.5) - c
			if v.x > 2.0 and absf(v.y) < v.x * 0.9 and v.length() < 15.0:
				if g._at(q) == WALL or (v.length() > 7.0 and rng.randf() < 0.45):
					_cell(g, q, DIFFICULT, MapGenerator.G_FLAG if v.length() < 7.0 else -1)
					if rng.randf() < 0.5:
						g.prop("rubble", x, y)
	# The door on the west side, the stair, the brazier and the runes.
	_cell(g, Vector2i(14, 20), FLOOR, MapGenerator.G_FLAG)
	_cell(g, Vector2i(13, 20), FLOOR, MapGenerator.G_FLAG)
	g.prop("stairs", 18, 18)
	g.prop("brazier", 21, 21)
	g.prop("ring", 19, 21)
	g.prop("ring", 22, 18)
	for i in 6:
		var ang := rng.randf() * TAU
		var q := Vector2i((c + Vector2(cos(ang), sin(ang)) * rng.randf_range(8.0, 12.0)).floor())
		if g._in(q) and g._at(q) == FLOOR:
			g.prop("stone" if i % 2 else "pillar", q.x, q.y)
			_cell(g, q, WALL)

## A cone of black rock that still smokes: ash and cinders over its slopes, a rim of jagged rock, and in the
## crater a lake of molten rock nobody walks into. A cleft in the rim lets the brave look down.
static func _volcano(g, rng: RandomNumberGenerator) -> void:
	var c := Vector2(20, 20)
	_disc(g, c, 0.0, 19.5, FLOOR, MapGenerator.G_ASH)
	_disc(g, c, 9.0, 16.0, DIFFICULT, MapGenerator.G_ASH)
	_disc(g, c, 6.0, 9.0, WALL, MapGenerator.G_ASH)
	_disc(g, c, 0.0, 6.0, PIT, MapGenerator.G_LAVA)
	# The cleft: open ground through the rim to the crater's lip, on a seeded side.
	var ang := rng.randf() * TAU
	for i in 18:
		var p := c + Vector2(cos(ang), sin(ang)) * (6.0 + i * 0.6)
		for q in [Vector2i(p.floor()), Vector2i(p.floor()) + Vector2i(1, 0), Vector2i(p.floor()) + Vector2i(0, 1)]:
			if g._in(q) and Vector2(q).distance_to(c) >= 6.5 and g._at(q) in [WALL, DIFFICULT]:
				_cell(g, q, FLOOR, MapGenerator.G_ASH)
	for i in 12:
		var a2 := rng.randf() * TAU
		var q := Vector2i((c + Vector2(cos(a2), sin(a2)) * rng.randf_range(10.0, 18.0)).floor())
		if g._in(q) and g._at(q) in [FLOOR, DIFFICULT]:
			g.prop("stone", q.x, q.y)
			_cell(g, q, WALL, MapGenerator.G_ASH)
	for i in 8:
		var a3 := TAU * i / 8.0
		var q := Vector2i((c + Vector2(cos(a3), sin(a3)) * 5.5).floor())
		if g._in(q) and g._at(q) == PIT:
			g.prop("fire", q.x, q.y)

## Water pouring off a cliff into a deep plunge pool, spray hanging over it, a stream running out south. The cliff
## spans the landmark; a ledge path climbs round its west end.
static func _waterfall(g, rng: RandomNumberGenerator) -> void:
	for y in range(3, 11):
		for x in g.w:
			var top := 3 + int(round(sin(x * 0.4 + rng.randf() * 0.2) * 1.2))
			if y >= top:
				_cell(g, Vector2i(x, y), WALL, -1)
	# The fall itself: water down the cliff face.
	for y in range(3, 12):
		for x in range(17, 23):
			_cell(g, Vector2i(x, y), WATER, MapGenerator.G_NONE)
	var c := Vector2(20, 18)
	_disc(g, c, 0.0, 8.0, WATER, MapGenerator.G_NONE)
	_disc(g, c, 0.0, 4.5, WATER, MapGenerator.G_DEEP)
	_disc(g, c, 8.0, 10.0, FLOOR, MapGenerator.G_SAND)
	for y in range(25, g.h):
		var mx := 20 + int(round(sin(y * 0.3) * 2.0))
		for x in range(mx - 1, mx + 2):
			_cell(g, Vector2i(x, y), WATER, MapGenerator.G_NONE)
	# A ledge path up round the west end of the cliff.
	for y in range(2, 12):
		_cell(g, Vector2i(2, y), FLOOR, -1)
		_cell(g, Vector2i(3, y), DIFFICULT, -1)
	for i in 10:
		var ang := rng.randf() * TAU
		var q := Vector2i((c + Vector2(cos(ang), sin(ang)) * rng.randf_range(8.5, 9.8)).floor())
		if g._in(q) and g._at(q) == FLOOR:
			g.prop("stone", q.x, q.y)
			_cell(g, q, WALL)
	for x in range(16, 24, 2):
		g.prop("spray", x, 12)

## A statue as tall as a castle tower, fallen long ago: its head, chest and arms lie in pieces across the land,
## half sunk in the ground, with rubble all about. Its broken hand still points somewhere.
static func _colossus(g, rng: RandomNumberGenerator) -> void:
	var flip := rng.randf() < 0.5
	var body := func(x: int, y: int) -> Vector2i: return Vector2i(39 - x, y) if flip else Vector2i(x, y)
	var rects := [Rect2i(5, 15, 7, 7), Rect2i(13, 14, 12, 9), Rect2i(26, 15, 5, 3), Rect2i(26, 19, 5, 3), Rect2i(31, 15, 5, 3), Rect2i(14, 10, 3, 4),
		Rect2i(19, 24, 3, 6)]
	for rr in rects:
		for y in range(rr.position.y, rr.end.y):
			for x in range(rr.position.x, rr.end.x):
				_cell(g, body.call(x, y), WALL, MapGenerator.G_FLAG)
	# The head is round: knock its corners off; a face looks up out of it.
	for q in [Vector2i(5, 15), Vector2i(11, 15), Vector2i(5, 21), Vector2i(11, 21)]:
		_cell(g, body.call(q.x, q.y), DIFFICULT, -1)
	var face: Vector2i = body.call(8, 18)
	g.prop("statue", face.x, face.y)
	# Rubble and broken stone all about it.
	for i in 70:
		var q := Vector2i(rng.randi_range(2, 37), rng.randi_range(8, 31))
		if g._in(q) and g._at(q) != WALL and Vector2(q).distance_to(Vector2(20, 19)) < 19.0:
			_cell(g, q, DIFFICULT, -1)
			if rng.randf() < 0.5:
				g.prop("rubble", q.x, q.y)
	for i in 5:
		var q := Vector2i(rng.randi_range(4, 35), rng.randi_range(6, 33))
		if g._in(q) and g._at(q) != WALL:
			_cell(g, q, WALL, MapGenerator.G_FLAG)
			g.prop("pillar", q.x, q.y)

## Paint the part of landmark l that lies in chunk ck over generator g. Returns {"changed": {cell: true}} (cells
## the landmark set, which clutter keeps off).
static func paint(g, st: Dictionary, l: Dictionary, ck: Vector2i) -> Dictionary:
	var p := plan(st, l)
	var S: int = p.n
	var off: Vector2i = (ck - Adventure._vec(l.ck)) * CHUNK
	var changed := {}
	for y in CHUNK:
		for x in CHUNK:
			var li := (off.y + y) * S + off.x + x
			var v: int = p.cells[li]
			if v == KEEP:
				continue
			g.cells[y * CHUNK + x] = v
			changed[Vector2i(x, y)] = true
			var gv: int = p.ground[li]
			if gv != KEEP:
				g.ground[y * CHUNK + x] = gv
	g.props = g.props.filter(func(pr):
		for dx in int(pr.get("w", 1)):
			for dy in int(pr.get("h", 1)):
				if changed.has(Vector2i(int(pr.x) + dx, int(pr.y) + dy)):
					return false
		return true)
	var r := Rect2i(off, Vector2i(CHUNK, CHUNK))
	for pr in p.props:
		var q := Vector2i(int(pr.x), int(pr.y))
		if r.has_point(q):
			var np: Dictionary = pr.duplicate()
			np.x = q.x - off.x
			np.y = q.y - off.y
			g.props.append(np)
	for lb in p.labels:
		if r.has_point(Vector2i(floori(float(lb.x)), floori(float(lb.y)))):
			var nl: Dictionary = lb.duplicate()
			nl.x = float(lb.x) - off.x
			nl.y = float(lb.y) - off.y
			g.labels.append(nl)
	for q in changed:
		g.keep_clear[q] = true
	return {"changed": changed}
