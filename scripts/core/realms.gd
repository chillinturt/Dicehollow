class_name Realms
extends RefCounted
## Realms (Adventure world generation 9): layers of the world beside the surface, each its own map. The party
## goes from one to the next at fixed crossings, and the map is rebuilt round them on the other side
## (MapStream.relocate). Every realm lies square for square under the one above: go down a stair at world cell
## (x, y) and you come out at (x, y) below.
##
##   ""          the surface, as every earlier generation made it.
##   "underdark" the Upper Underdark: caves under the whole world, danger 3-5. Ways down from the surface in cave
##               country (and from the deepest chunk of every gnome mine: Underdark pockets and a wild start's
##               mine); deep stairs lead on down.
##   "deep"      the Lower Underdark: hotter, darker and deadlier, danger 6-8, reached only by deep stairs.
##
## A realm is a world of its own: Adventure._seed mixes the realm into the world seed, so its lands, names, cities,
## tunnels (the roads between its cities), lairs and wandering monsters all come out differently, and every cache
## keyed on the seed keeps realms apart. Adventure's lookups (terrain, biome, danger, names, towns) answer for the
## realm the stream is in (st.realm). The lands down here: winding tunnels, fungus forests, dark lakes, crystal
## caves and lava chasms; no daylight (the map is dark, but glowing fungus, crystals, lava and city lamps light
## their squares). Cities belong to the drow, the deep gnomes and the duergar (TownPeoples "realm").
##
## What the party has done in a realm (the world map's memory, shops, lairs, towns visited, monsters parked...)
## is per realm: the keys in OWN_KEYS are swapped in and out of st.realms when the party crosses (swap), so the
## rest of the code always works on the realm the party is in. Old saves are surface only (generation < GEN).
##
## Armory chat 22 (World Painter V): a world spec's realm dials (WorldSpec.RDIALS) move each realm's danger band, its
## glow, its cities and how much of it is lava, black water, crystal or fungus, and how many ways down and deep stairs
## open; its realm paint (LandPaint, PlacePaint on the layer) paints its lands, light and danger and places its cities
## and lairs. Every dial at its default leaves a realm exactly as before.

const GEN := 9
const CHUNK := 20
const FLOOR := EngineBase.FLOOR
const WALL := EngineBase.WALL
const DIFFICULT := EngineBase.DIFFICULT
const WATER := EngineBase.WATER
const PIT := EngineBase.PIT
const G_FUNGUS := 19   # MapGenerator.G_FUNGUS
const G_CRYSTAL := 29  # MapGenerator.G_CRYSTAL
const G_BASALT := 30   # MapGenerator.G_BASALT

## The realms beside the surface: name, danger band, the realms above and below, monster habitat, name family.
## "kind": "under" (a realm below: caves, no sun, Realms.chunk builds it) or "fey" (world generation 10, Feywild:
## the surface's own lands at the same squares, built by MapStream.chunk like the surface, with its own towns,
## roads, names and danger; reached across fey crossings, not stairs; "danger" is a band only for the log).
const INFO := {
	"underdark": {"name": "the Upper Underdark", "short": "Underdark", "danger": [3, 5], "above": "", "below": "deep", "habitat": "underdark_upper",
		"city": 0.16, "kind": "under"},
	"deep": {"name": "the Lower Underdark", "short": "Lower Underdark", "danger": [6, 8], "above": "underdark", "below": "", "habitat": "underdark_lower",
		"city": 0.09, "kind": "under"},
	"feywild": {"name": "the Feywild", "short": "Feywild", "danger": [2, 21], "above": "", "below": "", "habitat": "feywild", "kind": "fey", "gen": 10},
}
## Stream keys that belong to one realm (swapped on crossing; see swap).
const OWN_KEYS := ["atlas", "parked", "parked_veh", "spawned", "sites", "shops", "lairs", "minor", "landmarks", "pockets", "seen_town", "seen_region", "seen_road",
	"seen_danger", "seen_shut", "visited", "friends", "bouts", "crossings", "reveal"]
## The lands of the Underdark: what the log calls them, their floor, cave sliders and how much glows.
const BIOMES := {
	"tunnels": {"word": "winding tunnels", "ground": 0, "obstacles": 0.5, "difficult": 0.18, "water": 0.04, "pits": 0.05},
	"fungus": {"word": "fungus forest", "ground": G_FUNGUS, "obstacles": 0.4, "difficult": 0.22, "water": 0.05, "pits": 0.02},
	"dark_lake": {"word": "dark lake", "ground": 0, "obstacles": 0.36, "difficult": 0.1, "water": 0.1, "pits": 0.0},
	"crystal": {"word": "crystal caves", "ground": G_CRYSTAL, "obstacles": 0.48, "difficult": 0.15, "water": 0.02, "pits": 0.04},
	"lava": {"word": "lava chasm", "ground": MapGenerator.G_ASH, "obstacles": 0.42, "difficult": 0.2, "water": 0.0, "pits": 0.03},
}
const MAX_GLOW := 3         # glowing lights per chunk (fungus, crystal, lava)
const CITY_LIGHTS := 6      # lamps per city chunk
const DESCENT_CAVE := 0.7   # a surface region with cave country has a way down this often...
const DESCENT_HILLS := 0.08 # ...and one in the mountains otherwise
const DEEP_STAIRS := 0.22   # an Upper Underdark region with deep stairs down
const CROSS_ROUNDS := 100   # the long climb takes 10 minutes
const SEE_CROSSING := 10.0  # squares: close enough to make out a crossing

static func on(st: Dictionary) -> bool:
	return bool(st.get("adv", false)) and Adventure.gen(st) >= GEN

## The realm stream `st` is in ("" = the surface).
static func realm_of(st: Dictionary) -> String:
	var r := str(st.get("realm", ""))
	return r if INFO.has(r) else ""

## Whether stream `st` is in a realm below the surface (the Underdark; not the Feywild).
static func underground(st: Dictionary) -> bool:
	return is_under(realm_of(st))

## Whether realm `realm` lies below the surface (built by Realms.chunk, no sun).
static func is_under(realm: String) -> bool:
	return str(INFO.get(realm, {}).get("kind", "")) == "under"

## Whether stream `st` is in the Feywild (world generation 10, Feywild).
static func fey(st: Dictionary) -> bool:
	return realm_of(st) == "feywild"

## "the Upper Underdark", or "the surface".
static func name_of(realm: String) -> String:
	return str(INFO[realm].name) if INFO.has(realm) else "the surface"

static func below(realm: String) -> String:
	return "underdark" if realm == "" else str(INFO.get(realm, {}).get("below", ""))

static func above(realm: String) -> String:
	return str(INFO.get(realm, {}).get("above", ""))

## The monster habitat of a realm's wilds (EncounterBuilder.REALM_HABITATS).
static func habitat(st: Dictionary) -> String:
	return str(INFO.get(realm_of(st), {}).get("habitat", "underdark"))

## A copy of stream `st` that answers for `realm` (shallow: only "realm" differs). For working out one realm's
## ground from another (the surface's ways down, seen from below).
static func view(st: Dictionary, realm: String) -> Dictionary:
	if realm_of(st) == realm:
		return st
	var v := st.duplicate(false)
	if realm == "":
		v.erase("realm")
	else:
		v.realm = realm
	return v

# ================================================================ per-realm records

static func _store_key(realm: String) -> String:
	return realm if realm != "" else "surface"

## Move stream `st` into realm `to`: the old realm's own records (OWN_KEYS) go into st.realms, the new realm's
## come out of it (fresh ones the first time).
static func swap(st: Dictionary, to: String) -> void:
	var cur := realm_of(st)
	if not INFO.has(to):
		to = ""
	if cur == to:
		return
	if not st.get("realms", null) is Dictionary:
		st.realms = {}
	var store := {}
	for k in OWN_KEYS:
		if st.has(k):
			store[k] = st[k]
			st.erase(k)
	st.realms[_store_key(cur)] = store
	var back = st.realms.get(_store_key(to), {})
	st.realms.erase(_store_key(to))
	if back is Dictionary:
		for k in back:
			st[k] = back[k]
	for k in ["sites", "spawned"]:
		if not st.get(k, null) is Array:
			st[k] = []
	if not st.get("shops", null) is Dictionary:
		st.shops = {}
	if to == "":
		st.erase("realm")
	else:
		st.realm = to
	if st.realms.is_empty():
		st.erase("realms")

## The other realms' records from a map file, checked (MapStream.clean): {store key: {own keys}}.
static func clean_store(v, cfg_set: Dictionary, gen: int) -> Dictionary:
	var out := {}
	if not v is Dictionary:
		return out
	for rk in v:
		if not (str(rk) == "surface" or INFO.has(str(rk))) or not v[rk] is Dictionary:
			continue
		var fake: Dictionary = (v[rk] as Dictionary).duplicate(false)
		fake.erase("realms")
		fake.erase("realm")
		fake.on = true
		fake.set = cfg_set
		fake.adv = true
		fake.gen = gen
		var c := MapStream.clean(fake)
		var keep := {}
		for k in OWN_KEYS:
			if c.has(k) and (v[rk] as Dictionary).has(k):
				keep[k] = c[k]
		out[str(rk)] = keep
	return out

## Crossings found ({key: true}), checked.
static func clean_found(v) -> Dictionary:
	var out := {}
	if v is Dictionary:
		for k in v:
			if str(k).length() < 40:
				out[str(k)] = true
	return out

# ================================================================ the lands below

static var _field_cache := {}

## The Underdark's noise fields for (realm-mixed) world seed `wseed`: [heat, wet, fungus, danger].
static func _fields(wseed: int) -> Array:
	if _field_cache.has(wseed):
		return _field_cache[wseed]
	var mk := func(salt: String, freq: float) -> FastNoiseLite:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.seed = hash([wseed, salt, "realm"]) & 0x7fffffff
		n.frequency = freq
		n.fractal_type = FastNoiseLite.FRACTAL_FBM
		n.fractal_octaves = 2
		return n
	var out := [mk.call("heat", 0.0075), mk.call("wet", 0.009), mk.call("fungus", 0.011), mk.call("danger", 0.004), mk.call("lava", 0.05)]
	if _field_cache.size() > 16:
		_field_cache.clear()
	_field_cache[wseed] = out
	return out

## The land at world point p in the realm `st` is in: tunnels, fungus, dark_lake, crystal or lava. Armory chat 22: a
## land the DM painted there first; the realm's dials shift each land's threshold (none at their defaults).
static func biome_at(st: Dictionary, p: Vector2) -> String:
	var pb := LandPaint.biome(st, p)
	if pb != "":
		return pb
	var n := _fields(Adventure._seed(st))
	var me := realm_of(st)
	var deep := me == "deep"
	var lay := me if WorldSpec.RDIALS.has(me) else "underdark"
	var spec := WorldSpec.on(st)
	var lava_t := (0.2 if deep else 0.3) - (WorldSpec.rshift(st, lay, "lava") * 0.6 if spec else 0.0)
	if n[0].get_noise_2d(p.x, p.y) > lava_t:
		return "lava"
	var wet: float = n[1].get_noise_2d(p.x, p.y)
	if wet > 0.3 - (WorldSpec.rshift(st, lay, "lakes") * 0.6 if spec else 0.0):
		return "dark_lake"
	if wet < -0.28 + (WorldSpec.rshift(st, lay, "crystal") * 0.6 if spec else 0.0):
		return "crystal"
	if n[2].get_noise_2d(p.x, p.y) > (0.18 if deep else 0.02) - (WorldSpec.rshift(st, lay, "fungus") * 0.8 if spec else 0.0):
		return "fungus"
	return "tunnels"

static func chunk_biome(st: Dictionary, ck: Vector2i) -> String:
	return Adventure.chunk_biome(st, ck)   # (Adventure.biome_at answers for the realm; the 3 × 3 vote is cached)

static func biome_word(b: String) -> String:
	return str(BIOMES.get(b, BIOMES.tunnels).word)

## Danger at world point wp: the realm's band, in steps over a slow world field (the same however the party came),
## plus danger the DM painted on the realm (armory chat 22).
static func danger(st: Dictionary, wp: Vector2) -> int:
	var bd := band(st, realm_of(st) if is_under(realm_of(st)) else "underdark")
	var lo := int(bd[0])
	var hi := int(bd[1])
	var v: float = _fields(Adventure._seed(st))[3].get_noise_2d(wp.x, wp.y)
	var t := clampf((v * 1.6 + 1.0) * 0.5, 0.0, 0.999)
	return clampi(lo + int(t * (hi - lo + 1)) + LandPaint.layer_danger(st, wp), 1, Adventure.MAX_DANGER)

## The danger band [lo, hi] of realm `realm` below in stream st's world: INFO's, or the world spec's dials (armory chat
## 22; poll: free, 1-20; given the wrong way round, they are read the right way).
static func band(st: Dictionary, realm: String) -> Array:
	var b: Array = INFO.get(realm, INFO.underdark).danger
	if not WorldSpec.on(st) or not WorldSpec.RDIALS.has(realm) or not WorldSpec.RDIALS[realm].has("lo"):
		return [int(b[0]), int(b[1])]
	var lo := int(WorldSpec.rdial(st, realm, "lo"))
	var hi := int(WorldSpec.rdial(st, realm, "hi"))
	return [mini(lo, hi), maxi(lo, hi)]

## How many glowing lights a cave chunk ck of the realm st is in may have: MAX_GLOW at the glow dial's default, more or
## fewer with the dial and the glow the DM painted (armory chat 22).
static func glow_max(st: Dictionary, ck: Vector2i) -> int:
	if not WorldSpec.on(st):
		return MAX_GLOW
	var lay := realm_of(st) if WorldSpec.RDIALS.has(realm_of(st)) else "underdark"
	var g := WorldSpec.rmult(st, lay, "glow") + LandPaint.layer_glow(st, Vector2(ck * CHUNK) + Vector2.ONE * (CHUNK * 0.5)) * 1.5
	return clampi(roundi(MAX_GLOW * maxf(g, 0.0)), 0, MAX_GLOW * 3)

## What a tunnel between cities costs to dig through chunk c (Adventure._road_cost underground).
static func road_cost(st: Dictionary, c: Vector2i) -> float:
	if Adventure.town_of(st, c) != Adventure.NO_TOWN:
		return 0.6
	if crossing_chunk(st, c) or not Lairs.at_chunk(st, c).is_empty():
		return Adventure.ROAD_BLOCK
	match chunk_biome(st, c):
		"lava": return 4.0
		"dark_lake": return 2.5
		"crystal": return 1.4
		"fungus": return 1.2
	return 1.0

# ================================================================ cities

## The city of region r in a realm (its north-west chunk, or Adventure.NO_TOWN): a region in six or so (fewer in
## the Lower Underdark), on 2 × 2 chunks with no crossing and no lava or lake under it.
static func place_city(st: Dictionary, r: Vector2i) -> Vector2i:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("realmcity|%d|%d|%d" % [Adventure._seed(st), r.x, r.y])
	for i in 3:
		rng.randi()
	var cm := WorldSpec.rmult(st, realm_of(st) if WorldSpec.RDIALS.has(realm_of(st)) else "underdark", "cities") if WorldSpec.on(st) else 1.0
	if rng.randf() >= float(INFO.get(realm_of(st), INFO.underdark).city) * cm:
		return Adventure.NO_TOWN
	var R := Adventure.REGION
	var spots: Array = []
	for dy in R - 1:
		for dx in R - 1:
			spots.append(r * R + Vector2i(dx, dy))
	StructureBuilder.shuffle(spots, rng)
	for c in spots:
		var ok := true
		for d in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
			if crossing_chunk(st, c + d) or chunk_biome(st, c + d) in ["lava", "dark_lake"]:
				ok = false
				break
		if ok:
			return c
	return Adventure.NO_TOWN

# ================================================================ crossings

static var _cross_cache := {}

## Forget the crossings worked out so far (armory chat 26: a shaft the party dug opens a new one).
static func clear_cache() -> void:
	_cross_cache.clear()

static func _world_key(st: Dictionary) -> Array:
	WorldSpec.touch(st)   # (armory chat 21: a world with another spec, or other paint, works its crossings out again)
	return [int(st.get("set", {}).get("seed", 0)), st.get("home", null), st.get("first", null), st.get("start", null), Adventure.gen(st), Adventure._base(st),
		int(st.get("spec_stamp", 0)), st.get("shafts", {}).size()]

## The crossings whose upper end lies in region r of realm `upper` ("" = the surface): [{"key", "cell" (world
## Vector2i), "upper", "lower", "name"}]. From the surface: a way down in cave country (DESCENT_CAVE; in the
## mountains DESCENT_HILLS), clear of towns, lairs, landmarks and sites, and one in the deepest chunk of the
## region's Underdark pocket or of a wild start's mine ("w:" key). From the Upper Underdark: deep stairs (DEEP_STAIRS).
static func crossings_from(st: Dictionary, upper: String, r: Vector2i) -> Array:
	if not on(st) or (upper != "" and not INFO.has(upper)) or below(upper) == "":
		return []
	# Armory chat 18: a world spec can shut the realms below away (no way down from the surface), and none opens by a
	# finite world's edge.
	if upper == "" and (not WorldSpec.underdark_on(st) or WorldSpec.quiet_region(st, r)):
		return []
	var key := hash(_world_key(st) + [upper, r])
	if _cross_cache.has(key):
		return _cross_cache[key]
	var sv := view(st, upper)
	var out: Array = []
	var R := Adventure.REGION
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("cross|%d|%s|%d|%d" % [int(st.get("set", {}).get("seed", 0)), upper, r.x, r.y])
	for i in 3:
		rng.randi()
	var low := below(upper)
	# Armory chat 22: the Underdark's dials for how many ways down and deep stairs open (1 at their defaults).
	var ways := WorldSpec.rmult(st, "underdark", "ways") if WorldSpec.on(st) else 1.0
	var stairs := WorldSpec.rmult(st, "underdark", "stairs") if WorldSpec.on(st) else 1.0
	if upper == "":
		var home_r := Adventure._region_of(Adventure._chunk_of(Adventure._home(sv)))
		var caves: Array = []
		var hills: Array = []
		if r != home_r:
			for dy in R:
				for dx in R:
					var ck := r * R + Vector2i(dx, dy)
					if not _surface_free(sv, ck):
						continue
					var b := Adventure.chunk_biome(sv, ck)
					if b == "cave":
						caves.append(ck)
					elif b in ["mountain", "tarns"]:
						hills.append(ck)
		var roll := rng.randf()
		var pick := Vector2i(1 << 29, 0)
		# Armory chat 21: a way down the DM placed (World Painter) is the region's one.
		var pg := PlacePaint.gate(sv, r, "down")
		if not pg.is_empty():
			out.append({"key": "d:%d,%d" % [r.x, r.y], "cell": PlacePaint.gate_cell(pg), "upper": "", "lower": low, "name": "A way down", "painted": str(pg.id)})
		elif not caves.is_empty() and roll < DESCENT_CAVE * ways:
			pick = caves[rng.randi() % caves.size()]
		elif caves.is_empty() and not hills.is_empty() and roll < DESCENT_HILLS * ways:
			pick = hills[rng.randi() % hills.size()]
		if pick.x != 1 << 29:
			out.append({"key": "d:%d,%d" % [r.x, r.y], "cell": pick * CHUNK + Vector2i(rng.randi_range(7, 12), rng.randi_range(7, 12)), "upper": "", "lower": low,
				"name": "A way down"})
		# An Underdark pocket's deepest chunk always has its own way on down.
		var pk := Adventure.pocket_in_region(sv, r)
		if not pk.is_empty():
			var hc := Adventure.pocket_hoard_chunk(pk)
			out.append({"key": "p:%d,%d" % [r.x, r.y], "cell": hc * CHUNK + Vector2i(13, 10), "upper": "", "lower": low, "name": "The mine's deep way"})
		# A wild start's gnome mine has one too, in its deepest chunk (by where the gnome's first errand leads).
		var wr := Adventure.underdark_rect(sv)
		if wr.size != Vector2i.ZERO:
			var wc := wr.end / CHUNK - Vector2i.ONE
			if Adventure._region_of(wc) == r:
				out.append({"key": "w:%d,%d" % [r.x, r.y], "cell": wc * CHUNK + Vector2i(13, 10), "upper": "", "lower": low, "name": "The mine's deep way"})
		# Armory chat 26 (Digging; poll): shafts the party dug down from the surface.
		out.append_array(MapObjects.DIG.shaft_crossings(st, r, low))
	else:
		var ps := PlacePaint.gate(sv, r, "stairs") if upper == "underdark" else {}
		if not ps.is_empty():
			# Armory chat 21: deep stairs the DM placed.
			rng.randf()
			out.append({"key": "s:%d,%d" % [r.x, r.y], "cell": PlacePaint.gate_cell(ps), "upper": upper, "lower": low, "name": "Deep stairs", "painted": str(ps.id)})
		elif rng.randf() < DEEP_STAIRS * stairs:
			var ck := r * R + Vector2i(rng.randi_range(0, R - 1), rng.randi_range(0, R - 1))
			out.append({"key": "s:%d,%d" % [r.x, r.y], "cell": ck * CHUNK + Vector2i(rng.randi_range(7, 12), rng.randi_range(7, 12)), "upper": upper, "lower": low,
				"name": "Deep stairs"})
	for x in out:
		x.band = band(st, str(x.lower))   # (armory chat 22: what the stair's greeting tells of the danger below)
	if _cross_cache.size() > 8192:
		_cross_cache.clear()
	_cross_cache[key] = out
	return out

## Whether surface chunk ck may hold a way down: no town, set piece, lair, landmark or minor site, not over the
## first map.
static func _surface_free(sv: Dictionary, ck: Vector2i) -> bool:
	if Adventure.town_of(sv, ck) != Adventure.NO_TOWN or Adventure.site_of(sv, ck) != "" or Adventure._over_first(sv, ck):
		return false
	if not Lairs.at_chunk(sv, ck).is_empty() or not Landmarks.at_chunk(sv, ck).is_empty() or not Sites.at_chunk(sv, ck).is_empty():
		return false
	return true

## The crossings in chunk ck of the realm `st` is in, both ends: ways down from here and ways up from here.
## Each as crossings_from gives it, plus "here": "upper" or "lower" (which end this is).
static func crossings_at(st: Dictionary, ck: Vector2i) -> Array:
	if not on(st):
		return []
	var me := realm_of(st)
	var r := Adventure._region_of(ck)
	var out: Array = []
	# World generation 10: the fey crossings between the surface and the Feywild (Feywild), both ends on one square.
	if me == "" or me == "feywild":
		for x in Feywild.crossings_from(st, r):
			if Adventure._chunk_of(Vector2(x.cell)) == ck:
				var qf: Dictionary = x.duplicate()
				qf.here = "upper" if me == "" else "lower"
				out.append(qf)
		if me == "feywild":
			return out
	if below(me) != "":
		for x in crossings_from(st, me, r):
			if Adventure._chunk_of(Vector2(x.cell)) == ck:
				var q: Dictionary = x.duplicate()
				q.here = "upper"
				out.append(q)
	if me != "":
		for x in crossings_from(st, above(me), r):
			if Adventure._chunk_of(Vector2(x.cell)) == ck:
				var q: Dictionary = x.duplicate()
				q.here = "lower"
				out.append(q)
	return out

## Whether chunk ck of a realm below the surface holds a crossing (towns and lairs keep off it).
static func crossing_chunk(st: Dictionary, ck: Vector2i) -> bool:
	return not crossings_at(st, ck).is_empty()

## The crossings near world point wp (within `rad` regions) in the stream's realm.
static func crossings_near(st: Dictionary, wp: Vector2, rad := 1) -> Array:
	var out: Array = []
	var r0 := Adventure._region_of(Adventure._chunk_of(wp))
	var me := realm_of(st)
	for dy in range(-rad, rad + 1):
		for dx in range(-rad, rad + 1):
			var r := r0 + Vector2i(dx, dy)
			if me == "" or me == "feywild":
				for x in Feywild.crossings_from(st, r):
					var qf: Dictionary = x.duplicate()
					qf.here = "upper" if me == "" else "lower"
					out.append(qf)
				if me == "feywild":
					continue
			if below(me) != "":
				for x in crossings_from(st, me, r):
					var q: Dictionary = x.duplicate()
					q.here = "upper"
					out.append(q)
			if me != "":
				for x in crossings_from(st, above(me), r):
					var q2: Dictionary = x.duplicate()
					q2.here = "lower"
					out.append(q2)
	return out

## The map-file object for crossing x at chunk cell p: a stair down or up, read like a signpost.
static func crossing_object(x: Dictionary, p: Vector2i) -> Dictionary:
	if Feywild.is_fey_key(str(x.key)):
		return Feywild.crossing_object(x, p)
	var down := str(x.here) == "upper"
	var to := str(x.lower) if down else str(x.upper)
	var k := "descent" if down else "ascent"
	var greet := ""
	if down:
		var bd: Array = x.get("band", INFO[to].danger)
		greet = "Worn steps spiral down into the dark, cold air breathing up from below. %s lies beneath: danger %d to %d down there, and no daylight." % [
			name_of(to).substr(0, 1).to_upper() + name_of(to).substr(1), int(bd[0]), int(bd[1])]
	else:
		greet = "A stair climbs into the rock overhead. It comes out in %s." % name_of(to)
	if str(x.key).begins_with("h:"):
		greet = "A shaft you dug, %d ft straight down, with a rope and climbing pegs. %s lies below." % [MapObjects.DIG.SHAFT_FT, name_of(to).substr(0, 1).to_upper() + name_of(to).substr(1)] if down \
			else "A rope hangs down a dug shaft from the surface, far overhead."
	return {"k": k, "x": p.x, "y": p.y, "under": FLOOR, "name": ("Way down" if str(x.key).substr(0, 2) in ["d:", "p:", "w:", "h:"] else "Deep stairs") if down else "Way up",
		"greet": greet, "nid": "x%s:%s" % [str(x.key), k], "role": k, "cross": str(x.key), "to": to, "icon": "scroll", "color": "#6a5a8a"}

static func is_crossing(o: Dictionary) -> bool:
	return str(o.get("k", "")) in ["descent", "ascent", "fey_ring", "moon_gate", "planar_gate"] and str(o.get("cross", "")) != ""

## Clear the ground round each crossing in chunk generator g (chunk ck) and return their objects. The stair
## stands on a solid square (like a signpost) with open floor all round it.
static func paint_crossings(g, crossings: Array, ck: Vector2i) -> Array:
	var out: Array = []
	for x in crossings:
		var p: Vector2i = Vector2i(x.cell) - ck * CHUNK
		if str(x.get("kind", "")) == "gate":
			# A moon-gate stands in a town's middle (TownLayouts keeps the square open): nothing round it moves.
			g._put(p, WALL)
			g.props = g.props.filter(func(pr): return Vector2i(int(pr.x), int(pr.y)) != p)
			out.append(crossing_object(x, p))
			continue
		var fey_ring := str(x.get("kind", "")) == "ring"
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				var q := p + Vector2i(dx, dy)
				if g._in(q) and Vector2(dx, dy).length() <= 2.3:
					g._put(q, FLOOR)
					g.keep_clear[q] = true
		g.props = g.props.filter(func(pr): return Vector2(int(pr.x), int(pr.y)).distance_to(Vector2(p)) > 2.9)
		g._put(p, WALL)
		if fey_ring:
			Feywild.ring_props(g, p)
		out.append(crossing_object(x, p))   # (drawn as a stair, a fairy ring or a moon-gate: MapObjects.DRAWN)
	return out

# ================================================================ a chunk below

## Cave openings on chunk ck's edges in a realm (shared with the chunk across each edge).
static func ports(st: Dictionary, ck: Vector2i) -> Dictionary:
	return {"n": Adventure._edge_ports(st, "h", ck.x, ck.y), "s": Adventure._edge_ports(st, "h", ck.x, ck.y + 1),
		"w": Adventure._edge_ports(st, "v", ck.x, ck.y), "e": Adventure._edge_ports(st, "v", ck.x + 1, ck.y)}

## The ground of chunk (cx, cy) in the realm the stream is in: what MapStream.chunk returns. A city's quarter
## (TownLayouts), or caves dressed by their land, with the tunnels between cities, crossings, a lair, clutter, ore,
## and lights.
static func chunk(st: Dictionary, cx: int, cy: int) -> Dictionary:
	var cfg: Dictionary = st.get("set", {})
	var base_terrain := str(cfg.get("terrain", "forest"))
	var ck := Vector2i(cx, cy)
	var realm := realm_of(st)
	var deep := realm == "deep"
	var sd := Adventure._seed(st)
	var town := Adventure.town_of(st, ck)
	var city := town != Adventure.NO_TOWN
	var biome := chunk_biome(st, ck)
	var g = MapStream._chunk_gen(cfg, base_terrain, "underdark", "", hash([sd, cx, cy, "realmchunk"]))
	var bi: Dictionary = BIOMES[biome]
	for k in ["obstacles", "difficult", "water", "pits"]:
		g.s[k] = bi[k]
	var sites: Array = []
	var crossings := crossings_at(st, ck)
	var lair: Dictionary = {} if city or not crossings.is_empty() else Lairs.at_chunk(st, ck)
	var glow: Array = []
	if city:
		sites = TownLayouts.paint(g, st, town, ck - town)
	else:
		MapStream._cave_chunk(g, ports(st, ck))
		glow = _dress(g, st, ck, biome, deep)
	var road := {}
	if not city and lair.is_empty():
		road = MapStream._roads(g, st, ck, true)
		sites.append_array(road.get("sites", []))
	var lair_paint: Dictionary = Lairs.paint(g, st, lair, ck) if not lair.is_empty() else {}
	var cross_objs := paint_crossings(g, crossings, ck)
	var level := Adventure.danger_world(st, Vector2(ck * CHUNK) + Vector2.ONE * (CHUNK * 0.5))
	var loot := str(cfg.get("loot", "normal")) if bool(st.get("treasure", false)) else "none"
	var npcs: Array = Quests.town_npcs(st, ck, g, sites) if city else []
	npcs.append_array(road.get("npcs", []))
	var objs: Array = MapObjects.scatter(g, float(cfg.get("interactables", 0.0)), level, "town" if city else "cave", loot, false)
	objs.append_array(road.get("objects", []))
	# Clutter stays off the ground round a stair.
	var clear := {}
	for o in cross_objs:
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				clear[Vector2i(int(o.x) + dx, int(o.y) + dy)] = true
	objs = objs.filter(func(o): return not clear.has(Vector2i(int(o.x), int(o.y))))
	if not lair_paint.is_empty():
		var lkeep: Dictionary = lair_paint.keep
		var lobj := {}
		for o in lair_paint.objects:
			lobj[Vector2i(int(o.x), int(o.y))] = true
		objs = objs.filter(func(o): return not lkeep.has(Vector2i(int(o.x), int(o.y))) and not lobj.has(Vector2i(int(o.x), int(o.y))))
		objs.append_array(lair_paint.objects)
	objs.append_array(cross_objs)
	# Raw materials: an ore vein in the rock, away from cities, lairs and crossings.
	if not city and lair.is_empty() and crossings.is_empty() and not road.get("quiet", false):
		var nrng := RandomNumberGenerator.new()
		nrng.seed = hash([sd, cx, cy, "nodes"])
		var nk := MapObjects.pick_node(nrng, "underdark")
		if nk != "":
			var nq := MapStream._node_spot(g, nrng, nk, objs)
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
	objs.append_array(MapObjects.doors_from_props(g))
	# Light in the dark: what glows in the caves, and a city's lamps.
	objs.append_array(_lights(g, glow, city, objs))
	# The land's own floor where the chunk has no material of its own (the deep's black basalt under all).
	var base_g: int = int(bi.ground)
	if base_g == 0:
		base_g = G_BASALT if deep else MapGenerator.G_BIOME + MapGenerator.BIOME_THEMES.find("cave")
	if not city:
		for i in g.ground.size():
			if g.ground[i] == MapGenerator.G_NONE:
				g.ground[i] = base_g
	var res := {"cells": g.cells, "ground": g.ground, "props": g.props, "labels": g.labels, "objects": objs, "terrain": "town" if city else "underdark",
		"sites": sites, "realm": realm}
	if not crossings.is_empty():
		res.quiet = true   # nothing waits at the foot of a stair
	return res

## Dress cave chunk g (chunk ck) as its land: giant mushrooms and glowcaps in a fungus forest, water filling the
## open middle of a dark lake, crystal clusters, a lava channel with ash beside it. Returns the squares that glow:
## [[cell, bright ft, dim ft, name]].
static func _dress(g, st: Dictionary, ck: Vector2i, biome: String, deep: bool) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([Adventure._seed(st), ck.x, ck.y, "realmdress"])
	for i in 3:
		rng.randi()
	var glow: Array = []
	var gmax := glow_max(st, ck)   # (armory chat 22: the glow dial and painted glow)
	var base := ck * CHUNK
	var near_wall := func(c: Vector2i, rad: int) -> bool:
		for dy in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				var q := c + Vector2i(dx, dy)
				if g._in(q) and g._at(q) == WALL:
					return true
		return false
	match biome:
		"fungus":
			for y in range(1, CHUNK - 1):
				for x in range(1, CHUNK - 1):
					var c := Vector2i(x, y)
					if g._at(c) != FLOOR or near_wall.call(c, 1):
						continue
					var roll := rng.randf()
					if roll < 0.09:
						g._put(c, WALL)
						g.prop("giant_mushroom", x, y)
					elif roll < 0.15:
						g.prop("glowcap", x, y)
						if glow.size() < gmax and rng.randf() < 0.5:
							glow.append([c, 5, 15, "Glowing fungus"])
		"dark_lake":
			var n: FastNoiseLite = _fields(Adventure._seed(st))[1]
			for y in CHUNK:
				for x in CHUNK:
					var c := Vector2i(x, y)
					if g._at(c) != FLOOR or near_wall.call(c, 1):
						continue
					var v := n.get_noise_2d(base.x + x + 0.5, base.y + y + 0.5)
					if v > 0.32:
						g._put(c, WATER)
						if v > 0.42 and not near_wall.call(c, 3):
							g.gset(c, MapGenerator.G_DEEP)
		"crystal":
			for y in range(1, CHUNK - 1):
				for x in range(1, CHUNK - 1):
					var c := Vector2i(x, y)
					if g._at(c) != FLOOR or not near_wall.call(c, 1) or g.keep_clear.has(c):
						continue
					if rng.randf() < 0.12:
						g._put(c, WALL)
						g.prop("crystal", x, y)
						if glow.size() < gmax and rng.randf() < 0.45:
							glow.append([c, 5, 15, "Glowing crystal"])
		"lava":
			var lv: FastNoiseLite = _fields(Adventure._seed(st))[4]
			var lava: Array = []
			for y in CHUNK:
				for x in CHUNK:
					var c := Vector2i(x, y)
					if g._at(c) == WALL:
						continue
					var v := absf(lv.get_noise_2d(base.x + x + 0.5, base.y + y + 0.5))
					if v < (0.06 if deep else 0.045):
						g._put(c, PIT)
						g.gset(c, MapGenerator.G_LAVA)
						lava.append(c)
			for c in lava:
				for dy in range(-2, 3):
					for dx in range(-2, 3):
						var q: Vector2i = c + Vector2i(dx, dy)
						if g._in(q) and g._at(q) != PIT and g.ground[q.y * CHUNK + q.x] == MapGenerator.G_NONE:
							g.gset(q, MapGenerator.G_ASH)
			StructureBuilder.shuffle(lava, rng)
			for c in lava:
				if glow.size() >= gmax - 1:
					break
				# The light stands beside the lava, on the floor (a pit square can't hold it).
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var q: Vector2i = c + d
					if g._in(q) and g._at(q) == FLOOR:
						glow.append([q, 10, 20, "Lava glow"])
						break
		_:
			# Winding tunnels: stalagmites here and there.
			for y in range(1, CHUNK - 1):
				for x in range(1, CHUNK - 1):
					var c := Vector2i(x, y)
					if g._at(c) == FLOOR and not near_wall.call(c, 1) and rng.randf() < 0.035:
						g._put(c, WALL)
						g.prop("stalagmite", x, y)
	return glow

## Lamp objects (map-file form, part of the picture: only their light shows) for chunk g: the glowing squares of
## its land, or a city's lamps, torches and braziers (CITY_LIGHTS at most, each on the open square beside it).
static func _lights(g, glow: Array, city: bool, objs: Array) -> Array:
	var out: Array = []
	var used := {}
	for o in objs:
		used[Vector2i(int(o.x), int(o.y))] = true
	for e in glow:
		var c: Vector2i = e[0]
		if used.has(c):
			continue
		used[c] = true
		out.append({"k": "lamp", "x": c.x, "y": c.y, "under": FLOOR, "bright": int(e[1]), "dim": int(e[2]), "on_picture": true, "name": str(e[3])})
	if city:
		for pr in g.props:
			if out.size() >= CITY_LIGHTS:
				break
			if not str(pr.k) in ["lamp", "torch", "brazier", "lantern"]:
				continue
			var p := Vector2i(int(pr.x), int(pr.y))
			var spot := p if g._in(p) and g._at(p) == FLOOR else Vector2i(-1, -1)
			if spot.x < 0:
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var q: Vector2i = p + d
					if g._in(q) and g._at(q) == FLOOR and not used.has(q):
						spot = q
						break
			if spot.x < 0 or used.has(spot):
				continue
			used[spot] = true
			out.append({"k": "lamp", "x": spot.x, "y": spot.y, "under": FLOOR, "bright": 20, "dim": 20, "on_picture": true, "name": "City lamp"})
	return out

# ================================================================ crossing over

## What a party creature can do at crossing object o: go down (or up). [{"id", "label", "why", "tip"}].
static func actions(eng: EngineBase, c: Dictionary, o: Dictionary) -> Array:
	if not is_crossing(o):
		return []
	var st: Dictionary = eng.s.get("stream", {})
	var to := str(o.get("to", ""))
	var down := str(o.k) == "descent"
	var why := cross_problem(eng, c, o)
	var tip := ""
	if str(o.k) == "planar_gate":
		# Armory chat 13: a portal from a Cubic Gate, a Candle of Invocation or a Well of Many Worlds.
		var where: String = name_of(to) if to != "" else "the world's surface"
		return [{"id": "cross", "label": "Step through the portal to %s" % where, "why": why,
			"tip": "The whole party steps through into %s.%s" % [where, "" if on(st) else " (The DM sets the scene on the other side.)"]}]
	if str(o.k) in ["fey_ring", "moon_gate"]:
		if not on(st):
			why = "This world has no realms beside it."
		return [{"id": "cross", "label": Feywild.cross_label(o), "why": why, "tip": Feywild.cross_tip(eng, o)}]
	if down:
		var tb: Array = band(st, to) if INFO.has(to) else [0, 0]
		tip = "The whole party goes down into %s (danger %d-%d). It is dark down there: bring light or darkvision. The climb takes 10 minutes." % [
			name_of(to), int(tb[0]), int(tb[1])] if INFO.has(to) else ""
	else:
		tip = "The whole party climbs back up to %s. The climb takes 10 minutes." % name_of(to)
	if not on(st):
		why = "This world has no realms below."
	return [{"id": "cross", "label": ("Go down into %s" if down else "Climb up to %s") % name_of(to), "why": why, "tip": tip}]

## Why character c can't take the party across at o now ("" when it can).
static func cross_problem(eng: EngineBase, c: Dictionary, o: Dictionary) -> String:
	if c.is_empty():
		return "Pick one of your characters first."
	var s: Dictionary = eng.s
	if s.get("in_combat", false):
		return "Not in the middle of a fight."
	if not eng.resting().is_empty():
		return "Finish the rest first (🌙 Restcasting)."
	if s.get("adv_over", false):
		return "The adventure is over."
	if not is_crossing(o) or (str(o.get("to", "")) != "" and not INFO.has(str(o.to))):
		return "That leads nowhere."
	if str(o.get("to", "")) == "feywild" and Adventure.gen(s.get("stream", {})) < int(INFO.feywild.gen):
		return "This world has no Feywild."
	return ""

## Log lines for crossings the party has just come within sight of (marked found for the world map).
static func tick(eng: EngineBase) -> Array:
	var s: Dictionary = eng.s
	var st: Dictionary = s.stream
	var out: Array = []
	if not on(st):
		return out
	for c in Adventure._party(eng):
		var wp := Vector2(c.pos.x + int(st.ox), c.pos.y + int(st.oy))
		for x in crossings_near(st, wp, 0):
			var k := str(x.key)
			if found(st, k):
				continue
			if wp.distance_to(Vector2(x.cell)) <= SEE_CROSSING:
				mark_found(st, k)
				var down := str(x.here) == "upper"
				if Feywild.is_fey_key(k):
					out.append(Feywild.found_line(x))
				elif down:
					var xb: Array = x.get("band", INFO[str(x.lower)].danger)
					out.append("[color=#c9b8ff]🕳 %s: steps cut into the rock lead down into %s (danger %d-%d). Walk up and press 💬 to go down.[/color]" % [
						str(x.name), name_of(str(x.lower)), int(xb[0]), int(xb[1])])
				else:
					out.append("[color=#c9b8ff]🪜 A stair climbs into the rock here: the way back up to %s.[/color]" % name_of(str(x.upper)))
	return out

static func found(st: Dictionary, key: String) -> bool:
	return st.get("crossings", {}) is Dictionary and bool(st.get("crossings", {}).get(key, false))

static func mark_found(st: Dictionary, key: String) -> void:
	if not st.get("crossings", null) is Dictionary:
		st.crossings = {}
	st.crossings[key] = true

## Crossings found in the stream's realm, for the world map: [{"name", "kind": "crossing", "x", "y", "done", "down"}].
static func atlas_crossings(st: Dictionary) -> Array:
	var out: Array = []
	var recs = st.get("crossings", null)
	if not recs is Dictionary:
		return out
	var me := realm_of(st)
	for k in recs:
		var parts := str(k).split(":")
		if parts.size() != 2:
			continue
		var rr := parts[1].split(",")
		if rr.size() != 2:
			continue
		var r := Vector2i(int(rr[0]), int(rr[1]))
		if Feywild.is_fey_key(str(k)):
			if me == "" or me == "feywild":
				out.append_array(Feywild.atlas_crossing(st, str(k)))
			continue
		var upper := "" if parts[0] in ["d", "p", "w"] else "underdark"
		if me == "feywild" or (upper != me and above(me) != upper):
			continue
		for x in crossings_from(st, upper, r):
			if str(x.key) != str(k):
				continue
			var down := upper == me
			out.append({"name": ("⬇ %s" % name_of(str(x.lower)).trim_prefix("the ")) if down else ("⬆ %s" % name_of(str(x.upper)).trim_prefix("the ").capitalize()),
				"kind": "crossing", "x": int(x.cell.x), "y": int(x.cell.y), "done": false, "down": down})
	return out
