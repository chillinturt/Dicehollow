class_name Adventure
extends RefCounted
## Adventure mode: an endless map (MapStream) set up to play like a computer RPG, with or without a DM.
##
## - The country changes as the party travels: the world is cut into regions of REGION × REGION chunks, and
##   each region has its own terrain (forest, mountains, swamp, snow, graveyard, caves). The region the party
##   starts in keeps the generator's terrain.
## - Seas with beaches and islands, lakes and rivers lie over the land (see "the waters"); sea creatures live
##   there, and are only ever placed in water.
## - Towns of 2 × 2 chunks stand here and there (one is always just past the first map), with shops the party
##   can walk into (a general store, a smithy, an apothecary, a curio shop) and an inn. No monsters spawn there.
## - Danger rises with distance from where the party set out: +1 per DANGER_STEP squares (300 ft). Wandering
##   groups and their treasure are built for that level, not for the party's.
## - Fights start themselves (BG3-style): when an enemy group can see a party creature (SIGHT squares, line of
##   sight, light, hiding and invisibility all count), or the party attacks one, combat begins for those who
##   know about it: that group (and any other enemy that sees the fight) and the party members who can see one
##   of them or are seen by one. Everyone else stays out, walking freely, and joins the moment they come into
##   sight of the fight or act. A walk stops the moment a party creature is spotted.
## - Victory counts only the creatures in the fight; XP is awarded at once. A full party wipe is game over.
## - Rests need no DM: anywhere with no enemy in sight, or (the "inn" rule) long rests only at an inn.
##
## Everything lives in state.stream: "adv", "home" (world cell the party set out from), "first" (the first
## map's size), "rest", "sites" (shops and inns that have come onto the map, world rects), "shops" (their
## stock, made the first time someone walks in), "seen_danger" / "seen_town" (for the log), "psize".

const SIGHT := 12            # how far (in squares) a wandering monster notices someone: 60 ft
const ALLY_HEAR := 6         # a party member this close (30 ft) to an ally in a fight hears it and joins, walls or not
const DANGER_STEP := 60      # squares per danger level: 300 ft
const REGION := 4            # chunks per region side (80 squares)
const TOWN_CHANCE := 0.2     # chance a region holds a town
const MAX_DANGER := 20
## Wild terrain a region may have, with weights.
const WILD := [["forest", 3.0], ["mountain", 1.5], ["swamp", 1.5], ["arctic", 1.0], ["graveyard", 1.0], ["cave", 1.0]]
## What stands in each of a town chunk's four blocks (NW, NE, SW, SE), by the chunk's place in the 2 × 2 town.
const TOWN_KINDS := {
	Vector2i(0, 0): ["shop", "inn", "house", "house"],
	Vector2i(1, 0): ["smithy", "house", "apothecary", "house"],
	Vector2i(0, 1): ["house", "chapel", "house", "magic"],
	Vector2i(1, 1): ["house", "house", "stable", "house"],
}
## Towns come in three sizes (town_size): what stands in each block, as TOWN_KINDS. A village has fewer shops
## (a smithy or an apothecary, a curio shop only sometimes; see town_blocks) and open yards; a city has everything
## a town has and a grand bazaar, which deals in rarer magic and far more scrolls.
const TOWN_LAYOUTS := {
	"village": {
		Vector2i(0, 0): ["shop", "inn", "yard", "house"],
		Vector2i(1, 0): ["smithy", "yard", "house", "yard"],
		Vector2i(0, 1): ["house", "chapel", "yard", "magic"],
		Vector2i(1, 1): ["yard", "house", "stable", "yard"],
	},
	"town": TOWN_KINDS,
	"city": {
		Vector2i(0, 0): ["shop", "inn", "house", "house"],
		Vector2i(1, 0): ["smithy", "house", "apothecary", "house"],
		Vector2i(0, 1): ["house", "chapel", "house", "magic"],
		Vector2i(1, 1): ["bazaar", "house", "stable", "house"],
	},
}
## Site kind -> Inventory.SHOPS kind (a grand bazaar is a magic shop with the shop record's "bazaar" flag).
const SHOP_OF := {"shop": "general", "smithy": "smith", "apothecary": "alchemist", "magic": "magic", "bazaar": "magic"}
const RESTS := ["safe", "inn"]

## Where an adventure begins (generator setting "adventure_start"). Every start but "classic" builds the first
## map from the same chunks as the ground that grows later, around a set piece with a clear first goal:
##   "town"   - in the square of the first town, by the bounty board.
##   "ambush" - on a road through the wilds, the party's cart wrecked and robbers closing in; their strongbox
##              lies nearby, and the road runs east to the first town.
##   "wild"   - beside a cave mouth into the Underdark (a walled cave system of COMPLEX chunks), where a gnome
##              has work inside; the first town lies to the west.
##   "camp"   - within sight of a goblin camp (a palisade, tents and a war band built as a deadly fight, with a
##              chief's hoard), the first town to the east.
##   "classic" - open country, a town just east of the first map (maps made before starts existed).
## state.stream.start = {"kind", "town": first town chunk, "site": the set piece's chunk (wild, camp), "boss"}.
const STARTS := [["random", "Random (town, ambush, wilds or goblin camp)"], ["town", "In a town, with work on offer"],
	["ambush", "Ambushed on the road to a town"], ["wild", "In the wilds, by a cave into the Underdark"],
	["camp", "Near a goblin camp (high risk, high reward)"], ["classic", "Open country, a town to the east"]]
const START_PICKS := ["town", "ambush", "wild", "camp"]
## The Underdark caves of a "wild" start: chunks across and down, from the site chunk.
const COMPLEX := Vector2i(3, 2)
## A goblin camp's palisade radius (squares), around the middle of its chunk.
const CAMP_R := 8
## The Underdark: cave layout, its own monsters (EncounterBuilder habitat "underdark").
const UNDERDARK := {"name": "Underdark", "layout": "cave", "theme": "cave", "habitat": "underdark", "obstacles": 0.5, "difficult": 0.2,
	"water": 0.08, "pits": 0.06, "cover": 0.1, "rooms": 0, "river": false}
## A goblin camp's war band, and the names its chief goes by.
const GOBLINOIDS := ["goblin", "hobgoblin", "bugbear", "worg", "wolf"]
const CHIEFS := ["Gnashfang", "Skrag", "Ruttik", "Grubnose", "Vexgut", "Snaggletooth", "Krull", "Bonechew", "Mawrot", "Splitlip"]
## Humanoids that don't lie in wait by a road.
const NOT_ROBBERS := ["guard", "knight", "acolyte", "priest", "noble", "spy", "gladiator", "veteran", "mage", "assassin", "cultist", "cult_fanatic",
	"lizardfolk", "kobold", "drow", "duergar", "berserker", "commoner", "merrow"]

static func on(s: Dictionary) -> bool:
	# (Pausing the map's growth leaves the rest of Adventure mode on.)
	var st = s.get("stream", {})
	return st is Dictionary and bool(st.get("adv", false))

# ================================================================ the world: regions, towns, danger

static func _home(st: Dictionary) -> Vector2:
	var h = st.get("home", [0, 0])
	return Vector2(float(h[0]), float(h[1])) if h is Array and h.size() >= 2 else Vector2.ZERO

static func _seed(st: Dictionary) -> int:
	return int(st.get("set", {}).get("seed", 0))

static func _base(st: Dictionary) -> String:
	return str(st.get("set", {}).get("terrain", "forest"))

static func _chunk_of(wp: Vector2) -> Vector2i:
	return Vector2i(floori(wp.x / MapStream.CHUNK), floori(wp.y / MapStream.CHUNK))

static func _region_of(ck: Vector2i) -> Vector2i:
	return Vector2i(floori(float(ck.x) / REGION), floori(float(ck.y) / REGION))

## The terrain of region (rx, ry).
static func region_terrain(st: Dictionary, r: Vector2i) -> String:
	var base := _base(st)
	var wild_base: String = base if str(MapGenerator.TERRAINS.get(base, {}).get("layout", "")) != "town" else "forest"
	var home_r := _region_of(_chunk_of(_home(st)))
	if r == home_r:
		return wild_base
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([_seed(st), r.x, r.y, "biome"])
	# Next to the start, the land is more often like it.
	if maxi(absi(r.x - home_r.x), absi(r.y - home_r.y)) <= 1 and rng.randf() < 0.5:
		return wild_base
	var tot := 0.0
	for e in WILD:
		tot += float(e[1])
	var roll := rng.randf() * tot
	for e in WILD:
		roll -= float(e[1])
		if roll <= 0.0:
			return str(e[0])
	return wild_base

## The chunk holding the first town's north-west corner: where the start put it, or (classic) just east of the
## first map, level with the start.
static func first_town(st: Dictionary) -> Vector2i:
	var sd = st.get("start", null)
	if sd is Dictionary and sd.get("town", null) is Array and sd.town.size() >= 2:
		return Vector2i(int(sd.town[0]), int(sd.town[1]))
	var f = st.get("first", [40, 30])
	var fw: int = int(f[0]) if f is Array and f.size() >= 2 else 40
	return Vector2i(ceili(float(fw) / MapStream.CHUNK) + 1, floori(_home(st).y / MapStream.CHUNK))

## Whether chunk `ck` lies over the first map (generated whole, never by chunks).
static func _over_first(st: Dictionary, ck: Vector2i) -> bool:
	var f = st.get("first", [40, 30])
	if not f is Array or f.size() < 2:
		return false
	return Rect2i(ck * MapStream.CHUNK, Vector2i(MapStream.CHUNK, MapStream.CHUNK)).intersects(Rect2i(0, 0, int(f[0]), int(f[1])))

## The north-west chunk of the town chunk `ck` belongs to, or (BIG, BIG) when it isn't in a town.
const NO_TOWN := Vector2i(1 << 29, 1 << 29)

static func town_of(st: Dictionary, ck: Vector2i) -> Vector2i:
	var t0 := first_town(st)
	if ck.x - t0.x in [0, 1] and ck.y - t0.y in [0, 1]:
		return t0
	var r := _region_of(ck)
	var corner := r * REGION + Vector2i(1, 1)
	if not (ck.x - corner.x in [0, 1] and ck.y - corner.y in [0, 1]):
		return NO_TOWN
	if r == _region_of(_chunk_of(_home(st))) or r == _region_of(t0):
		return NO_TOWN
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([_seed(st), r.x, r.y, "town"])
	if rng.randf() >= TOWN_CHANCE:
		return NO_TOWN
	for dx in 2:
		for dy in 2:
			if _over_first(st, corner + Vector2i(dx, dy)) or site_of(st, corner + Vector2i(dx, dy)) != "":
				return NO_TOWN
	# Towns are built on dry land (a coast town is fine).
	for d in [Vector2i(0, 0), Vector2i(2, 0), Vector2i(0, 2), Vector2i(2, 2), Vector2i(1, 1)]:
		if sea_value(st, Vector2((corner + d) * MapStream.CHUNK)) < BEACH_TOP:
			return NO_TOWN
	return corner

## What chunk `ck` is: its terrain id ("town" for a town chunk, "underdark" inside a wild start's caves). The
## set pieces built on open ground (a road, a camp, a cave mouth) are always on outdoor terrain.
static func chunk_terrain(st: Dictionary, ck: Vector2i) -> String:
	if town_of(st, ck) != NO_TOWN:
		return "town"
	var site := site_of(st, ck)
	if site == "underdark":
		return "underdark"
	var t := region_terrain(st, _region_of(ck))
	if site != "" and str(MapGenerator.TERRAINS.get(t, {}).get("layout", "")) != "outdoor":
		return "forest"
	if site == "":
		# The sea and its shores, over whatever land the region has.
		var wt := water_terrain(st, ck)
		if wt != "":
			return wt
	return t

## A terrain's settings (MapGenerator.TERRAINS, WATER_TERRAINS or UNDERDARK).
static func terrain_info(terrain: String) -> Dictionary:
	if terrain == "underdark":
		return UNDERDARK
	if WATER_TERRAINS.has(terrain):
		return WATER_TERRAINS[terrain]
	return MapGenerator.TERRAINS.get(terrain, MapGenerator.TERRAINS.forest)

## The monster habitat of chunk `ck` (EncounterBuilder.HABITATS): its terrain's, or "lake" where lakes and rivers
## cover much of a land chunk, so what lives there can swim.
static func chunk_habitat(st: Dictionary, ck: Vector2i) -> String:
	var terrain := chunk_terrain(st, ck)
	var hab := str(terrain_info(terrain).get("habitat", terrain))
	if terrain in ["town", "underdark"] or WATER_TERRAINS.has(terrain):
		return hab
	if site_of(st, ck) == "" and int(water_survey(st, ck).get("fresh", 0)) >= 9:
		return "lake"
	return hab

# ================================================================ the waters: seas, beaches, islands, lakes, rivers

## Open water across the world of an Adventure map, laid over the regions' land: seas edged with beaches and
## shallows, archipelagos of small islands out at sea, lakes, and rivers that wind across the country and run
## down to the sea. All of it is worked out from the world seed and the world cell (noise fields), so it
## matches up from chunk to chunk however the map grows. The land around where the party set out stays dry
## (no sea within about 140 squares, no lake or river within 36), and so do towns, the set pieces of a start
## and the first map, with a strip of beach where the sea comes close. Water is ordinary water terrain: wading
## or swimming through it costs double for a creature without a swimming speed.
## Chunks that are mostly sea are "ocean" (or "islands", with land among the waves), chunks the shore runs
## through are "coast"; each has its own monsters (EncounterBuilder habitats "ocean", "coast", "lake").
const WATER_TERRAINS := {
	"ocean": {"name": "Open sea", "layout": "outdoor", "theme": "beach", "habitat": "ocean", "obstacles": 0.2, "difficult": 0.1, "water": 0.0, "pits": 0.0,
		"cover": 0.1, "rooms": 0, "river": false},
	"islands": {"name": "Islands", "layout": "outdoor", "theme": "beach", "habitat": "coast", "obstacles": 0.3, "difficult": 0.15, "water": 0.0, "pits": 0.0,
		"cover": 0.15, "rooms": 0, "river": false},
	"coast": {"name": "Coast", "layout": "outdoor", "theme": "beach", "habitat": "coast", "obstacles": 0.18, "difficult": 0.2, "water": 0.0, "pits": 0.0,
		"cover": 0.15, "rooms": 0, "river": false},
}
## What a world cell is (water_kind).
const W_LAND := 0
const W_SAND := 1       # beach (or an island's shore)
const W_SHALLOW := 2    # shallow sea by the shore
const W_SEA := 3        # deep sea
const W_LAKE := 4
const W_RIVER := 5
const W_ISLE := 6       # dry land of an island out at sea
const WET := [W_SHALLOW, W_SEA, W_LAKE, W_RIVER]
const SEA_LEVEL := -0.2   # sea noise below this is sea...
const BEACH_TOP := -0.15  # ...and up to this, beach
const DRY_MARGIN := 6.0   # squares of dry land kept around a town or a start's set piece
const HOME_DRY := 36.0    # no lake or river this close to where the party set out

static var _noise_cache := {}
static var _survey_cache := {}

## The noise fields of world seed `wseed`: [sea, islands, archipelago, lakes, rivers, river bends].
static func _noises(wseed: int) -> Array:
	if _noise_cache.has(wseed):
		return _noise_cache[wseed]
	var mk := func(salt: String, freq: float, octaves: int) -> FastNoiseLite:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.seed = hash([wseed, salt, "waters"]) & 0x7fffffff
		n.frequency = freq
		n.fractal_type = FastNoiseLite.FRACTAL_FBM if octaves > 1 else FastNoiseLite.FRACTAL_NONE
		n.fractal_octaves = maxi(1, octaves)
		return n
	var out := [mk.call("sea", 0.0035, 4), mk.call("isle", 0.045, 2), mk.call("arch", 0.008, 1), mk.call("lake", 0.012, 2),
		mk.call("river", 0.0025, 1), mk.call("bend", 0.02, 1)]
	if _noise_cache.size() > 16:
		_noise_cache.clear()
	_noise_cache[wseed] = out
	return out

## The sea field at world point p (below SEA_LEVEL is sea), raised to dry land around where the party set out.
static func sea_value(st: Dictionary, p: Vector2) -> float:
	var n: Array = _noises(_seed(st))
	var v: float = n[0].get_noise_2d(p.x, p.y)
	var dh := p.distance_to(_home(st))
	return v + 0.8 * clampf((260.0 - dh) / 120.0, 0.0, 1.0)

## World rects (cells) that stay dry near chunk `ck`: towns, a start's set pieces (not the road, which fords
## any water it meets) and a classic first map.
static func dry_rects(st: Dictionary, ck: Vector2i) -> Array:
	var out: Array = []
	var f = st.get("first", [0, 0])
	if f is Array and f.size() >= 2 and int(f[0]) > 0 and int(f[1]) > 0:
		out.append(Rect2i(0, 0, int(f[0]), int(f[1])))
	var ur := underdark_rect(st)
	if ur.size != Vector2i.ZERO:
		out.append(ur)
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var c := ck + Vector2i(dx, dy)
			var site := site_of(st, c)
			if town_of(st, c) != NO_TOWN or site in ["camp", "mouth"]:
				out.append(Rect2i(c * MapStream.CHUNK, Vector2i(MapStream.CHUNK, MapStream.CHUNK)))
	return out

static func _dry_dist(p: Vector2, dry: Array) -> float:
	var best := INF
	for r in dry:
		var rr: Rect2i = r
		var dx := maxf(maxf(float(rr.position.x) - p.x, p.x - float(rr.end.x)), 0.0)
		var dy := maxf(maxf(float(rr.position.y) - p.y, p.y - float(rr.end.y)), 0.0)
		best = minf(best, Vector2(dx, dy).length())
	return best

## Whether a river runs through world point p.
static func _river_at(n: Array, p: Vector2) -> bool:
	var q := p + Vector2(n[5].get_noise_2d(p.x, p.y), n[5].get_noise_2d(p.x + 517.0, p.y - 311.0)) * 14.0
	return absf(n[4].get_noise_2d(q.x, q.y)) < 0.012

## What world cell (wx, wy) is: W_LAND, W_SAND, W_SHALLOW, W_SEA, W_LAKE, W_RIVER or W_ISLE. `dry` is
## dry_rects() for its chunk.
static func water_kind(st: Dictionary, wx: int, wy: int, dry: Array) -> int:
	var n: Array = _noises(_seed(st))
	var p := Vector2(wx + 0.5, wy + 0.5)
	var dd := _dry_dist(p, dry)
	var v := sea_value(st, p)
	if v < SEA_LEVEL:
		if dd < DRY_MARGIN:
			return W_SAND
		# Islands: a few here and there, many where the archipelago field is high.
		var arch := clampf(n[2].get_noise_2d(p.x, p.y) * 1.6 + 0.2, 0.0, 1.0)
		var t := lerpf(0.62, 0.1, arch)
		var iv: float = n[1].get_noise_2d(p.x, p.y)
		if iv > t + 0.1:
			return W_ISLE
		if iv > t:
			return W_SAND
		if iv > t - 0.08 or v > SEA_LEVEL - 0.04:
			return W_SHALLOW
		return W_SEA
	if v < BEACH_TOP:
		# A river runs on across the beach into the sea.
		if dd >= DRY_MARGIN and _river_at(n, p):
			return W_RIVER
		return W_SAND
	if dd < DRY_MARGIN or p.distance_to(_home(st)) < HOME_DRY:
		return W_LAND
	var lv: float = n[3].get_noise_2d(p.x, p.y)
	if v < BEACH_TOP + 0.1:
		lv -= 0.3   # no lakes right behind a beach
	if lv > 0.46:
		return W_LAKE
	if _river_at(n, p):
		return W_RIVER
	return W_LAND

## How much of chunk `ck` is water, from a 5 × 5 sample of its cells: {"sea" (shallow or deep), "sand",
## "isle", "fresh" (lake or river)}, each out of 25.
static func water_survey(st: Dictionary, ck: Vector2i) -> Dictionary:
	var key := hash([_seed(st), st.get("home", null), st.get("first", null), st.get("start", null), ck])
	if _survey_cache.has(key):
		return _survey_cache[key]
	var out := {"sea": 0, "sand": 0, "isle": 0, "fresh": 0}
	var dry := dry_rects(st, ck)
	for sy in 5:
		for sx in 5:
			var k := water_kind(st, ck.x * MapStream.CHUNK + 2 + sx * 4, ck.y * MapStream.CHUNK + 2 + sy * 4, dry)
			match k:
				W_SHALLOW, W_SEA: out.sea += 1
				W_SAND: out.sand += 1
				W_ISLE: out.isle += 1
				W_LAKE, W_RIVER: out.fresh += 1
	if _survey_cache.size() > 8192:
		_survey_cache.clear()
	_survey_cache[key] = out
	return out

## The sea terrain of chunk `ck` ("ocean", "islands", "coast"), or "" for dry land.
static func water_terrain(st: Dictionary, ck: Vector2i) -> String:
	var w := water_survey(st, ck)
	if int(w.sea) >= 15:
		return "islands" if int(w.isle) + int(w.sand) >= 3 else "ocean"
	if int(w.sea) >= 3 or int(w.sand) >= 5:
		return "coast"
	return ""

## Whether world cell wp is water (sea, lake or river).
static func wet_at(st: Dictionary, wp: Vector2i) -> bool:
	var ck := _chunk_of(Vector2(wp))
	return water_kind(st, wp.x, wp.y, dry_rects(st, ck)) in WET

# ================================================================ where the party sets out

static func start_kind(st: Dictionary) -> String:
	var sd = st.get("start", null)
	return str(sd.get("kind", "classic")) if sd is Dictionary else "classic"

static func _vec(v, fallback := Vector2i.ZERO) -> Vector2i:
	return Vector2i(int(v[0]), int(v[1])) if v is Array and v.size() >= 2 else fallback

## The set piece chunk `ck` belongs to: "road" (ambush), "underdark" / "mouth" (wild: the caves, and the open
## ground just west of their entrance), "camp", or "".
static func site_of(st: Dictionary, ck: Vector2i) -> String:
	var sd = st.get("start", null)
	if not sd is Dictionary:
		return ""
	match str(sd.get("kind", "")):
		"ambush":
			var t := _vec(sd.get("town", null))
			if ck.y == t.y and ck.x >= -2 and ck.x < t.x:
				return "road"
		"wild":
			var s0 := _vec(sd.get("site", null))
			if Rect2i(s0, COMPLEX).has_point(ck):
				return "underdark"
			if ck == s0 + Vector2i(-1, 0):
				return "mouth"
		"camp":
			if ck == _vec(sd.get("site", null), NO_TOWN):
				return "camp"
	return ""

## The world rect of a wild start's Underdark caves (cells), or an empty rect.
static func underdark_rect(st: Dictionary) -> Rect2i:
	if start_kind(st) != "wild":
		return Rect2i()
	return Rect2i(_vec(st.start.get("site", null)) * MapStream.CHUNK, COMPLEX * MapStream.CHUNK)

## The world cell in the middle of a camp start's camp (or of any start's site chunk).
static func site_center(st: Dictionary) -> Vector2i:
	var sd = st.get("start", {})
	return _vec(sd.get("site", null) if sd is Dictionary else null) * MapStream.CHUNK + Vector2i(MapStream.CHUNK / 2, MapStream.CHUNK / 2)

## The goblin chief's name (the same every time for this world).
static func camp_chief(st: Dictionary) -> String:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([_seed(st), "chief"])
	return "Chief %s" % NameGen.pick(rng, CHIEFS)

## Where a new adventure of start `kind` ("random" picks one) sets out, for a first map of w × h:
## {"kind", "town" [cx, cy], "site" [cx, cy] (wild, camp), "home" [x, y] (world cell)}.
static func plan_start(kind: String, wseed: int, w: int, h: int) -> Dictionary:
	if kind == "random" or not kind in START_PICKS:
		var pr := RandomNumberGenerator.new()
		pr.seed = hash([wseed, "start"])
		kind = START_PICKS[pr.randi() % START_PICKS.size()]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([wseed, kind, "startplan"])
	var cw := ceili(float(w) / MapStream.CHUNK)
	var row := clampi(10, 1, h - 2)
	match kind:
		"town":
			# The crossroads of the town square (street rows and columns 9 and 10 of every town chunk).
			return {"kind": kind, "town": [0, 0], "home": [mini(10, w - 2), row]}
		"ambush":
			# On the road (town street rows 9-10, carried west to east), the town 3+ chunks on.
			return {"kind": kind, "town": [maxi(3, cw + 1), 0], "home": [clampi(w / 4, 3, 12), row]}
		"wild":
			# The cave mouth 10 squares east of the start; the town four chunks west.
			return {"kind": kind, "town": [-4, 0], "site": [1, 0], "home": [mini(10, w - 2), row]}
		_:
			# The camp 30-40 squares off in any direction but east, where the town lies.
			var home := Vector2i(w / 2, h / 2)
			var town := Vector2i(cw + 1, floori(float(home.y) / MapStream.CHUNK))
			var dirs: Array = [Vector2(-1, 0), Vector2(0, -1), Vector2(0, 1), Vector2(-0.7, -0.7), Vector2(-0.7, 0.7), Vector2(0.7, -0.7), Vector2(0.7, 0.7)]
			StructureBuilder.shuffle(dirs, rng)
			var site := Vector2i(-2, town.y)
			var keep_off := Rect2i(town - Vector2i(1, 1), Vector2i(4, 4))
			for d in dirs:
				var ck := _chunk_of(Vector2(home) + d * rng.randf_range(30.0, 38.0))
				if not keep_off.has_point(ck) and ck != _chunk_of(Vector2(home)):
					site = ck
					break
			return {"kind": "camp", "town": [town.x, town.y], "site": [site.x, site.y], "home": [home.x, home.y]}

## A clean copy of a saved start record ({} when there is none).
static func clean_start(sd) -> Dictionary:
	if not sd is Dictionary or not str(sd.get("kind", "")) in START_PICKS:
		return {}
	var out := {"kind": str(sd.kind)}
	for k in ["town", "site"]:
		if sd.get(k, null) is Array and sd[k].size() >= 2:
			out[k] = [int(sd[k][0]), int(sd[k][1])]
	if sd.has("boss"):
		out.boss = str(sd.boss).substr(0, 80)
	return out

## Turn generator output `out` (an Adventure map, settings `s`) into one that sets out from a set piece:
## the first map is made of chunks around the start, with start points at its home, and (ambush) robbers
## around the party and their strongbox nearby.
static func setup_start(out: Dictionary, s: Dictionary, kind: String) -> void:
	var w := int(out.w)
	var h := int(out.h)
	var st: Dictionary = out.stream
	var plan := plan_start(kind, int(s.get("seed", 0)), w, h)
	st.start = {"kind": plan.kind, "town": plan.town}
	if plan.has("site"):
		st.start.site = plan.site
	st.home = plan.home
	# Nothing here was generated whole: towns and quests may use all of it.
	st.first = [0, 0]
	var p := MapStream.paint_first(st, w, h)
	var cells: PackedByteArray = p.cells
	var home := _vec(plan.home)
	var taken := {}
	for o in p.objects:
		taken[Vector2i(int(o.x), int(o.y))] = true
	for m in p.monsters:
		taken[Vector2i(int(m.x), int(m.y))] = true
	home = _open_cell(cells, w, h, home, taken)
	st.home = [home.x, home.y]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(s.get("seed", 0)), plan.kind, "startsetup"])
	var monsters: Array = p.monsters
	if plan.kind == "ambush":
		_ambush(st, p, cells, w, h, home, taken, rng)
	elif plan.kind == "camp":
		st.start.boss = camp_chief(st)
	# Start points: the open cells nearest home.
	var want: int = clampi(int(s.get("spawn_count", 6)), 1, 12)
	var spawns: Array = []
	var seen := {home: true}
	var q: Array = [home]
	var i := 0
	while i < q.size() and spawns.size() < want:
		var c: Vector2i = q[i]
		i += 1
		if cells[c.y * w + c.x] == EngineBase.FLOOR and not taken.has(c):
			spawns.append([c.x, c.y])
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + d
			if n.x >= 0 and n.y >= 0 and n.x < w and n.y < h and not seen.has(n) and cells[n.y * w + n.x] in [EngineBase.FLOOR, EngineBase.DIFFICULT]:
				seen[n] = true
				q.append(n)
	out.cells = Array(cells)
	out.ground = Array(p.ground)
	out.props = p.props
	out.labels = p.labels
	out.objects = p.objects
	out.monsters = monsters
	out.spawns = spawns
	out.report.start = plan.kind
	out.report.placed = monsters.size()
	if str(s.get("name", "")) == "":
		var tn := town_name(st, first_town(st))
		out.name = {"town": tn, "ambush": "The road to %s" % tn, "wild": "The Underdark cave", "camp": "%s's camp" % camp_chief(st)}.get(plan.kind, tn)

## The open cell nearest `p` that nothing stands on.
static func _open_cell(cells: PackedByteArray, w: int, h: int, p: Vector2i, taken: Dictionary) -> Vector2i:
	for r in maxi(w, h):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var q := p + Vector2i(dx, dy)
				if q.x >= 0 and q.y >= 0 and q.x < w and q.y < h and cells[q.y * w + q.x] == EngineBase.FLOOR and not taken.has(q):
					return q
	return p

## Whether nothing solid stands between cells a and b (walls only).
static func _clear_line(cells: PackedByteArray, w: int, a: Vector2i, b: Vector2i) -> bool:
	var n := maxi(absi(b.x - a.x), absi(b.y - a.y))
	for k in range(1, n):
		var t := float(k) / n
		var q := Vector2i(roundi(lerpf(a.x, b.x, t)), roundi(lerpf(a.y, b.y, t)))
		if cells[q.y * w + q.x] == EngineBase.WALL:
			return false
	return true

## An ambush on the road: the party's wrecked cart beside them, robbers (a medium fight of forest humanoids)
## in the trees on both sides, and the robbers' strongbox hidden a little way off: rich, and maybe magic.
static func _ambush(st: Dictionary, p: Dictionary, cells: PackedByteArray, w: int, h: int, home: Vector2i, taken: Dictionary, rng: RandomNumberGenerator) -> void:
	var road := func(q: Vector2i) -> bool: return q.y in [9, 10]
	# The cart, on its side across the road just behind the party.
	for dx in [-3, -4, 2, 3]:
		var cp := Vector2i(home.x + dx, 9)
		if cp.x >= 0 and cp.x + 1 < w and not taken.has(cp) and not taken.has(cp + Vector2i(1, 0)):
			for k in 2:
				cells[cp.y * w + cp.x + k] = EngineBase.DIFFICULT
				taken[cp + Vector2i(k, 0)] = true
			p.props.append({"k": "cart", "x": cp.x, "y": cp.y, "w": 2})
			break
	var cfg := foe_config(st, _chunk_of(Vector2(home)), rng)
	cfg.types = ["humanoid"]
	cfg.habitat = "forest"
	cfg.match_habitat = true
	cfg.exclude = NOT_ROBBERS
	cfg.difficulty = 1
	cfg.composition = "auto"
	cfg.max_monsters = 6
	var enc := EncounterBuilder.build(cfg, rng)
	var picks: Array = enc.get("picks", []).duplicate(true)
	picks.sort_custom(func(a, b): return EncounterBuilder.monster_xp(Data.monster(str(a.mid))) > EncounterBuilder.monster_xp(Data.monster(str(b.mid))))
	# Places 4-8 squares off, off the road, with a clear line to the party; beside a tree is best.
	var spots: Array = []
	for y in h:
		for x in w:
			var q := Vector2i(x, y)
			var d := maxi(absi(q.x - home.x), absi(q.y - home.y))
			if d < 4 or d > 8 or road.call(q) or cells[y * w + x] != EngineBase.FLOOR or taken.has(q) or not _clear_line(cells, w, q, home):
				continue
			var cover := 0
			for dv in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var n: Vector2i = q + dv
				if n.x >= 0 and n.y >= 0 and n.x < w and n.y < h and cells[n.y * w + n.x] == EngineBase.WALL:
					cover = 1
			spots.append([q, cover * 2.0 + rng.randf()])
	spots.sort_custom(func(a, b): return a[1] > b[1])
	var north: Array = spots.filter(func(e): return e[0].y < 9).map(func(e): return e[0])
	var south: Array = spots.filter(func(e): return e[0].y > 10).map(func(e): return e[0])
	var lead := ""
	var n_placed := 0
	for pk in picks:
		for k in int(pk.count):
			var side: Array = north if (n_placed % 2 == 0 and not north.is_empty()) or south.is_empty() else south
			if side.is_empty():
				break
			var at: Vector2i = side.pop_front()
			# Keep them a square apart.
			for other in [north, south]:
				for j in range(other.size() - 1, -1, -1):
					if maxi(absi(other[j].x - at.x), absi(other[j].y - at.y)) <= 1:
						other.remove_at(j)
			var m := {"mid": str(pk.mid), "x": at.x, "y": at.y, "team": "enemy", "group": "ambush"}
			if lead == "":
				var mon: Dictionary = Data.monster(str(pk.mid))
				lead = "%s %s" % [NameGen.first_name(rng, "human") if str(mon.get("type", "")) == "humanoid" and str(pk.mid) in ["bandit", "bandit_captain", "thug", "scout"] else str(mon.get("name", "Raider")), NameGen.pick(rng, Quests.EPITHETS)]
				m.name = lead
			p.monsters.append(m)
			taken[at] = true
			n_placed += 1
	st.start.boss = lead
	# The strongbox: 9-13 squares off the road, against a tree.
	var best := Vector2i(-1, -1)
	var bs := -INF
	for y in h:
		for x in w:
			var q := Vector2i(x, y)
			var d := maxi(absi(q.x - home.x), absi(q.y - home.y))
			if d < 9 or d > 13 or absi(q.y - 9) < 4 or cells[y * w + x] != EngineBase.FLOOR or taken.has(q):
				continue
			var sc := rng.randf()
			for dv in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var n: Vector2i = q + dv
				if n.x >= 0 and n.y >= 0 and n.x < w and n.y < h and cells[n.y * w + n.x] == EngineBase.WALL:
					sc += 1.0
			if sc > bs:
				bs = sc
				best = q
	if best.x < 0:
		best = _open_cell(cells, w, h, home + Vector2i(0, 6), taken)
	var lvl := danger_world(st, Vector2(home))
	var loot := MapObjects.roll_loot(rng, lvl, true)
	loot.gp = int(loot.get("gp", 0)) * 2 + 25
	if rng.randf() < 0.5:
		var gear: Array = loot.get("gear", [])
		gear.append_array(magic_item(rng, "uncommon"))
		loot.gear = gear
	cells[best.y * w + best.x] = EngineBase.DIFFICULT
	p.objects.append({"k": "chest", "x": best.x, "y": best.y, "loot": loot, "locked": true, "dc": 12})
	taken[best] = true

## One magic item of `rarity` (not a healing potion), as a loot / reward entry, or [] when there are none.
static func magic_item(rng: RandomNumberGenerator, rarity: String) -> Array:
	var pool: Array = Data.items.values().filter(func(d): return Inventory.is_magic(d) and str(d.get("rarity", "")) == rarity and not str(d.id).ends_with("_healing"))
	pool.sort_custom(func(a, b): return str(a.id) < str(b.id))
	if pool.is_empty():
		return []
	return [Inventory.make_magic(rng, str(pool[rng.randi() % pool.size()].id))]

static func town_name(st: Dictionary, t: Vector2i) -> String:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([_seed(st), t.x, t.y, "townname"])
	return NameGen.town_name(rng, str(st.get("set", {}).get("style", "human")))

## Danger level at world cell `wp`: 1 where the party set out, +1 every DANGER_STEP squares.
static func danger_world(st: Dictionary, wp: Vector2) -> int:
	return clampi(1 + int(wp.distance_to(_home(st)) / DANGER_STEP), 1, MAX_DANGER)

## Danger level at a cell of the map.
static func danger_at(s: Dictionary, p: Vector2i) -> int:
	var st: Dictionary = s.stream
	return danger_world(st, Vector2(p.x + int(st.ox), p.y + int(st.oy)) + Vector2(0.5, 0.5))

## Distance in feet from where the party set out.
static func feet_from_home(s: Dictionary, p: Vector2i) -> int:
	var st: Dictionary = s.stream
	return int(Vector2(p.x + int(st.ox), p.y + int(st.oy)).distance_to(_home(st))) * 5

## Encounter settings for a wandering group in chunk `ck`: the generator's, with a party of the stream's size
## at the chunk's danger level, the chunk's own habitat, and an easy, medium or hard fight.
static func foe_config(st: Dictionary, ck: Vector2i, rng: RandomNumberGenerator) -> Dictionary:
	var cfg: Dictionary = st.get("set", {}).duplicate(true)
	var lvl := danger_world(st, Vector2(ck * MapStream.CHUNK) + Vector2(MapStream.CHUNK, MapStream.CHUNK) * 0.5)
	var src: Array = cfg.get("party", [])
	var n := maxi(1, int(st.get("psize", src.size() if not src.is_empty() else 4)))
	var party: Array = []
	for i in n:
		var p: Dictionary = (src[i % src.size()] as Dictionary).duplicate(true) if not src.is_empty() and src[i % src.size()] is Dictionary else {}
		p.level = lvl
		party.append(p)
	cfg.party = party
	cfg.habitat = chunk_habitat(st, ck)
	var r := rng.randf()
	cfg.difficulty = 0 if r < 0.35 else (1 if r < 0.85 else 2)
	cfg.max_monsters = mini(int(cfg.get("max_monsters", 6)), 6)
	cfg.level = lvl
	return cfg

# ================================================================ shops and inns

## The site (a shop or an inn on the map) whose inside holds local cell `p`, or {}.
static func site_at(s: Dictionary, p: Vector2i) -> Dictionary:
	if not on(s):
		return {}
	var st: Dictionary = s.stream
	var wp := p + Vector2i(int(st.ox), int(st.oy))
	for site in st.get("sites", []):
		var r = site.get("rect", [])
		if r is Array and r.size() == 4 and Rect2i(int(r[0]), int(r[1]), int(r[2]), int(r[3])).grow(-1).has_point(wp):
			return site
	return {}

## The shop creature `c` is standing in ({} when none). Its stock is made the first time someone walks in
## (server). Every town's shops are its own: what they carry is worked out from the world seed and the town
## (some goods missing, rarer magic in towns further out, magic gear and potions under the counter of smithies and
## apothecaries in dangerous towns), and its curio shop and grand bazaar have their own lists of named scrolls
## (town_scrolls), so a player can learn where a scroll is sold before ever getting there.
static func shop_for(s: Dictionary, c: Dictionary, make := false) -> Dictionary:
	if c.is_empty() or not c.get("pos", null) is Vector2i:
		return {}
	var site := site_at(s, c.pos)
	if site.is_empty() or str(site.get("shop", "")) == "":
		return {}
	var shops: Dictionary = s.stream.get("shops", {})
	var key := str(site.key)
	if not shops.has(key):
		if not make:
			return {}
		var st: Dictionary = s.stream
		var kind := str(site.shop)
		var bazaar := str(site.get("kind", "")) == "bazaar"
		var t := _site_town(st, site)
		var mm := town_magic_max(st, t, bazaar)
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([_seed(st), t.x, t.y, kind, "stock"] + (["bazaar"] if bazaar else []))
		var v: Dictionary = Inventory.vary_stock(Inventory.shop_stock(kind, mm), rng, kind, mm, bazaar)
		for pair in Inventory.town_extras(kind, mm, rng):
			if not pair[0] in v.stock:
				v.stock.append(pair[0])
			v.qty[pair[0]] = int(v.qty.get(pair[0], 0)) + int(pair[1])
		var sh := {"open": true, "kind": kind, "name": str(site.name), "markup": 100, "buyback": 50, "magic_buyback": 25,
			"magic_max": mm, "stock": v.stock, "qty": v.qty, "town": str(site.get("town", "")), "tc": [t.x, t.y]}
		if bazaar:
			sh.bazaar = true
		if kind == "magic":
			sh.scrolls = town_scrolls(st, t, bazaar)
		shops[key] = sh
		s.stream.shops = shops
	elif make and str(shops[key].get("kind", "")) == "magic" and not shops[key].has("scrolls"):
		# A curio shop from before scrolls were sold by name: give it its town's list.
		var t := _site_town(s.stream, site)
		shops[key].tc = [t.x, t.y]
		shops[key].scrolls = town_scrolls(s.stream, t)
		for i in 10:
			shops[key].stock.erase("spell_scroll_%d" % i)
	return shops[key]

## The town chunk (north-west corner) site `site` stands in, from its key "cx,cy,i".
static func _site_town(st: Dictionary, site: Dictionary) -> Vector2i:
	var parts := str(site.get("key", "")).split(",")
	if parts.size() >= 2:
		var t := town_of(st, Vector2i(int(parts[0]), int(parts[1])))
		if t != NO_TOWN:
			return t
		return Vector2i(int(parts[0]), int(parts[1]))
	return first_town(st)

## How big town `t` is: "village", "town" or "city" (the same every time for a world). The first town is a town;
## further out cities grow likelier (10% plus 2.5% a danger level, at most 40%) and villages rarer.
static func town_size(st: Dictionary, t: Vector2i) -> String:
	if t == first_town(st):
		return "town"
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([_seed(st), t.x, t.y, "size"])
	var d := _town_danger(st, t)
	var city := clampf(0.1 + 0.025 * d, 0.1, 0.4)
	var village := clampf(0.4 - 0.02 * d, 0.1, 0.4)
	var r := rng.randf()
	return "city" if r < city else ("village" if r < city + village else "town")

## What stands in each block (NW, NE, SW, SE) of town chunk `rel` (0..1, 0..1 from the town's corner) of town
## `t`: TOWN_LAYOUTS for its size; a village has a smithy (3 in 5) or an apothecary, and a curio shop half the time.
static func town_blocks(st: Dictionary, t: Vector2i, rel: Vector2i) -> Array:
	var size := town_size(st, t)
	var out: Array = (TOWN_LAYOUTS[size].get(rel, []) as Array).duplicate()
	if size == "village":
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([_seed(st), t.x, t.y, "village"])
		var smith := "smithy" if rng.randf() < 0.6 else "apothecary"
		var curio := rng.randf() < 0.5
		for i in out.size():
			if out[i] == "smithy":
				out[i] = smith
			elif out[i] == "magic" and not curio:
				out[i] = "house"
	return out

## Whether town `t` has a building of kind `kind` ("magic", "bazaar", "smithy"...).
static func town_has(st: Dictionary, t: Vector2i, kind: String) -> bool:
	for rel in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
		if kind in town_blocks(st, t, rel):
			return true
	return false

## The rarest magic town `t` sells: uncommon near the start, rare from danger 5, very rare from danger 10; a
## village one step lower, a grand bazaar (`bazaar`) one step higher (legendary at danger 10 and beyond).
static func town_magic_max(st: Dictionary, t: Vector2i, bazaar := false) -> String:
	var d := _town_danger(st, t)
	var i := 1 if d < 5 else (2 if d < 10 else 3)
	if bazaar:
		i += 1
	elif town_size(st, t) == "village":
		i -= 1
	return Inventory.RARITIES[clampi(i, 0, Inventory.RARITIES.size() - 1)]

## The highest scroll level town `t`'s curio shop (or grand bazaar) sells: Inventory.SCROLL_TOP for its magic,
## and 7th level at a very-rare grand bazaar or a curio shop from danger 15 on. 9th-level scrolls are never sold.
static func town_scroll_top(st: Dictionary, t: Vector2i, bazaar := false) -> int:
	var mm := town_magic_max(st, t, bazaar)
	var top := int(Inventory.SCROLL_TOP.get(mm, 3))
	if mm == "very_rare" and (bazaar or _town_danger(st, t) >= 15):
		top = 7
	return mini(top, 8)

static func _town_danger(st: Dictionary, t: Vector2i) -> int:
	return danger_world(st, _town_centre(st, t))

static func _town_centre(st: Dictionary, t: Vector2i) -> Vector2:
	return Vector2(t * MapStream.CHUNK) + Vector2(MapStream.CHUNK, MapStream.CHUNK)

## Town `t`'s list of scrolls as its curio shop (or, `bazaar`, its grand bazaar) opens, {spell id: how many}
## (the same every time for a world; {} when the town has no such shop). A curio shop lists 6 to 10 spells (a
## village's 4 to 7), a grand bazaar 14 to 20, leaning to the highest levels it sells.
static func town_scrolls(st: Dictionary, t: Vector2i, bazaar := false) -> Dictionary:
	if not town_has(st, t, "bazaar" if bazaar else "magic"):
		return {}
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([_seed(st), t.x, t.y, "bazaar_scrolls" if bazaar else "scrolls"])
	var n := rng.randi_range(14, 20) if bazaar else (rng.randi_range(4, 7) if town_size(st, t) == "village" else rng.randi_range(6, 10))
	return Inventory.roll_scrolls(rng, town_magic_max(st, t, bazaar), n, town_scroll_top(st, t, bazaar), bazaar)

## How far (in regions) a shopkeeper's knowledge of other towns reaches.
const RUMOUR_REGIONS := 5

## Towns within RUMOUR_REGIONS regions of world cell `wp`: [town chunk, ...], nearest first.
static func towns_near(st: Dictionary, wp: Vector2) -> Array:
	var out: Array = []
	var t0 := first_town(st)
	out.append(t0)
	var r0 := _region_of(_chunk_of(wp))
	for dx in range(-RUMOUR_REGIONS, RUMOUR_REGIONS + 1):
		for dy in range(-RUMOUR_REGIONS, RUMOUR_REGIONS + 1):
			var corner := (r0 + Vector2i(dx, dy)) * REGION + Vector2i(1, 1)
			if corner != t0 and town_of(st, corner) == corner:
				out.append(corner)
	out.sort_custom(func(a, b): return _town_centre(st, a).distance_to(wp) < _town_centre(st, b).distance_to(wp))
	return out

## Town `t`'s curio shop (or grand bazaar) scrolls as they are now: its shelves if someone has been in, else its
## opening list.
static func shop_scrolls_in_town(st: Dictionary, t: Vector2i, bazaar := false) -> Dictionary:
	for sh in st.get("shops", {}).values():
		if sh is Dictionary and str(sh.get("kind", "")) == "magic" and bool(sh.get("bazaar", false)) == bazaar and sh.get("tc", null) is Array \
				and sh.tc.size() >= 2 and Vector2i(int(sh.tc[0]), int(sh.tc[1])) == t:
			return sh.get("scrolls", {})
	return town_scrolls(st, t, bazaar)

## Every scroll town `t` sells now, curio shop and grand bazaar together: {spell id: how many}.
static func scrolls_in_town(st: Dictionary, t: Vector2i) -> Dictionary:
	var out: Dictionary = shop_scrolls_in_town(st, t).duplicate()
	var bz := shop_scrolls_in_town(st, t, true)
	for sid in bz:
		out[sid] = int(out.get(sid, 0)) + int(bz[sid])
	return out

## What a shopkeeper at cell `p` says when asked where to buy a scroll of `sid`: the nearest town whose curio
## shop or grand bazaar sells one, how far and which way, or that nobody has heard of one.
static func scroll_rumour(s: Dictionary, p: Vector2i, sid: String) -> String:
	var sp := Data.spell(sid)
	if sp.is_empty() or not on(s):
		return "Nobody here knows that spell."
	var nm := str(sp.get("name", sid))
	var lv := int(sp.get("level", 0))
	if lv >= 9:
		return "\"A scroll of %s? Magic that strong is never for sale. You'd have to find one.\"" % nm
	if not Inventory.is_scroll_spell(sp):
		return "\"Scrolls of %s? Nobody around here sells those.\"" % nm
	var st: Dictionary = s.stream
	var wp := Vector2(p.x + int(st.ox), p.y + int(st.oy))
	var here := town_of(st, _chunk_of(wp))
	for t in towns_near(st, wp):
		var shop_nm := ""
		if int(shop_scrolls_in_town(st, t).get(sid, 0)) > 0:
			shop_nm = "curio shop"
		elif int(shop_scrolls_in_town(st, t, true).get(sid, 0)) > 0:
			shop_nm = "grand bazaar"
		if shop_nm == "":
			continue
		var tn := town_name(st, t)
		if t == here:
			return "\"A scroll of %s? The %s here in %s has one.\"" % [nm, shop_nm, tn]
		var d := _town_centre(st, t) - wp
		var feet := int(round(d.length() * 5.0 / 50.0)) * 50
		return "\"A scroll of %s? Try the %s in %s, about %s ft to the %s.\"" % [nm, shop_nm, tn, Inventory._thousands(feet), _compass(d)]
	if lv >= 6:
		return "\"A scroll of %s? Only the grand bazaars of the far cities deal in magic like that, and none near here has one. Look in old hoards, or in the packs of the casters who know it.\"" % nm
	return "\"A scroll of %s? Nobody sells one for miles around. Look in old chests, or in the packs of the casters who know it.\"" % nm

## "north-east" and the like for a direction on the map (y grows southwards).
static func _compass(d: Vector2) -> String:
	var names := ["east", "south-east", "south", "south-west", "west", "north-west", "north", "north-east"]
	var a := fposmod(atan2(d.y, d.x), TAU)
	return names[int(round(a / (TAU / 8.0))) % 8]

static func at_inn(s: Dictionary, c: Dictionary) -> bool:
	return c.get("pos", null) is Vector2i and str(site_at(s, c.pos).get("kind", "")) == "inn"

# ================================================================ who sees whom, and fights that start themselves

static func in_fight(s: Dictionary, c: Dictionary) -> bool:
	return s.get("in_combat", false) and str(c.get("id", "")) in s.get("order", [])

static func _awake(eng: EngineBase, c: Dictionary) -> bool:
	return c.has("pos") and eng.alive(c) and int(c.get("hp", 0)) > 0 and not eng.is_incapacitated(c) and not eng.in_rope(c)

## Whether `o` notices `t`: awake, within SIGHT squares, a clear line and able to see it (light, hiding...).
static func notices(eng: EngineBase, o: Dictionary, t: Dictionary) -> bool:
	if not _awake(eng, o) or not t.has("pos") or not eng.alive(t) or eng.in_rope(t):
		return false
	var d: Vector2i = o.pos - t.pos
	if maxi(absi(d.x), absi(d.y)) > SIGHT + 1:
		return false
	return eng.los(o, t) and eng.can_see(o, t)

static func _party(eng: EngineBase) -> Array:
	return eng.all_combatants().filter(func(c): return str(c.get("team", "")) == "party" and c.has("pos") and eng.alive(c) and not c.get("dead", false))

static func _foes(eng: EngineBase) -> Array:
	return eng.all_combatants().filter(func(c): return str(c.get("team", "")) == "enemy" and c.has("pos") and eng.alive(c) and int(c.get("hp", 0)) > 0)

## Enemies outside the fight that would spot party creature `c` where it stands (for stopping a walk).
static func spotters(eng: EngineBase, c: Dictionary) -> Array:
	if not on(eng.s) or str(c.get("team", "")) != "party" or in_fight(eng.s, c):
		return []
	return _foes(eng).filter(func(o): return notices(eng, o, c))

## Whether party creature `p` (outside a fight) is near enough to ally `a` (in it) to come to its aid: within
## SIGHT squares with a clear line between them, or within ALLY_HEAR squares (it hears the fight through walls).
static func near_ally(eng: EngineBase, p: Dictionary, a: Dictionary) -> bool:
	if p.id == a.id or not p.has("pos") or not a.has("pos") or not eng.same_space(p, a) or eng.in_rope(p) or eng.in_rope(a):
		return false
	var d: Vector2i = p.pos - a.pos
	var dist := maxi(absi(d.x), absi(d.y))
	return dist <= ALLY_HEAR or (dist <= SIGHT and eng.los(p, a))

## Groups of enemies: the same "group" tag (a wandering group), or standing within 5 squares of each other.
static func groups(eng: EngineBase, foes: Array) -> Array:
	var n := foes.size()
	var parent: Array = range(n)
	var find := func(i: int) -> int:
		while parent[i] != i:
			parent[i] = parent[parent[i]]
			i = parent[i]
		return i
	for i in n:
		for j in range(i + 1, n):
			var a: Dictionary = foes[i]
			var b: Dictionary = foes[j]
			var same: bool = str(a.get("group", "")) != "" and str(a.get("group", "")) == str(b.get("group", ""))
			var d: Vector2i = a.pos - b.pos
			if same or maxi(absi(d.x), absi(d.y)) <= 5:
				var ri: int = find.call(i)
				var rj: int = find.call(j)
				if ri != rj:
					parent[ri] = rj
	var by := {}
	for i in n:
		var r: int = find.call(i)
		if not by.has(r):
			by[r] = []
		by[r].append(foes[i])
	return by.values()

## After each request (server): who should start a fight or join the one under way.
## Out of combat: {"start": [cids], "surprised": [cids], "spot": [[spotter name, seen name]]} or {}.
## In a fight that started itself: {"join": [cids]} or {}.
static func tick(eng: EngineBase) -> Dictionary:
	var s: Dictionary = eng.s
	if not on(s):
		return {}
	var party := _party(eng)
	var foes := _foes(eng)
	# A monster's hit points as of the last look: losing some means someone attacked it.
	var hurt := {}
	for o in foes:
		if int(o.hp) < int(o.get("adv_hp", o.hp)):
			hurt[o.id] = true
		o.adv_hp = int(o.hp)
	if s.get("in_combat", false):
		if not s.get("fight_only", false):
			return {}
		# Another group joins when one of it sees any party creature (a fight is loud, and whoever it sees is an
		# enemy), is hurt, or has a groupmate fighting already. A party creature outside the fight joins when
		# it sees, or is seen by, an enemy in the fight (or one joining it now).
		var join: Array = []
		var foe_in: Array = foes.filter(func(o): return in_fight(s, o))
		for g in groups(eng, foes):
			var outside: Array = g.filter(func(o): return not in_fight(s, o))
			if outside.is_empty():
				continue
			var aware: bool = outside.size() < g.size()
			for o in outside:
				if aware or hurt.has(o.id) or party.any(func(p): return notices(eng, o, p)):
					aware = true
					break
			if aware:
				for o in outside:
					join.append(o.id)
					foe_in.append(o)
		# A party creature near an ally in the fight comes to its aid too.
		var ally_in: Array = party.filter(func(p): return in_fight(s, p))
		for p in party:
			if in_fight(s, p):
				continue
			if foe_in.any(func(o): return notices(eng, p, o) or notices(eng, o, p)) \
					or ally_in.any(func(a): return near_ally(eng, p, a)):
				join.append(p.id)
		return {"join": join} if not join.is_empty() else {}
	var start: Array = []
	var surprised: Array = []
	var spot: Array = []
	for g in groups(eng, foes):
		var seen := false
		var attacked := false
		for o in g:
			if hurt.has(o.id):
				attacked = true
			for p in party:
				if notices(eng, o, p):
					if not seen:
						spot.append([str(o.name), str(p.name)])
					seen = true
		if not seen and not attacked:
			continue
		for o in g:
			start.append(o.id)
			# Attacked out of nowhere: caught unaware (PHB p.189).
			if attacked and not seen:
				surprised.append(o.id)
	if start.is_empty():
		return {}
	# Other enemies who see someone in the fight come too.
	var in_set := {}
	for id in start:
		in_set[id] = true
	var foe_list: Array = start.map(func(id): return eng.C(id))
	# The party members who can see one of them or are seen by one; a fallen one close by is in it too.
	var near := false
	for p in party:
		var joins := false
		for o in foe_list:
			var d: Vector2i = o.pos - p.pos
			if notices(eng, p, o) or notices(eng, o, p) or (int(p.hp) <= 0 and maxi(absi(d.x), absi(d.y)) <= SIGHT):
				joins = true
				break
		if joins:
			start.append(p.id)
			near = true
	# Attacked from out of sight: whoever is nearest is the one in the fight.
	if not near and not party.is_empty():
		var best: Dictionary = {}
		var bd := 1 << 30
		for p in party:
			for o in foe_list:
				var d: Vector2i = o.pos - p.pos
				if maxi(absi(d.x), absi(d.y)) < bd and int(p.hp) > 0:
					bd = maxi(absi(d.x), absi(d.y))
					best = p
		if not best.is_empty():
			start.append(best.id)
	# Party members near one already in it come to their aid.
	var allies_in: Array = party.filter(func(p): return p.id in start)
	for p in party:
		if not p.id in start and allies_in.any(func(a): return near_ally(eng, p, a)):
			start.append(p.id)
	return {"start": start, "surprised": surprised, "spot": spot}

## Why the party can't rest here ("" when it can). `long`: a long rest.
static func rest_problem(eng: EngineBase, long: bool) -> String:
	var s: Dictionary = eng.s
	if s.get("in_combat", false):
		return "Not in the middle of a fight."
	var party := _party(eng)
	for o in _foes(eng):
		for p in party:
			var d: Vector2i = o.pos - p.pos
			if maxi(absi(d.x), absi(d.y)) <= SIGHT + 4 and eng.los(o, p):
				return "Not with enemies nearby (%s)." % str(o.name)
	if long and str(s.stream.get("rest", "safe")) == "inn" and not party.any(func(p): return at_inn(s, p)):
		return "Long rests are taken at an inn on this map: find a town."
	return ""

## Log lines for where the party is now (entering a town, a new danger level), at most once each.
static func notes(eng: EngineBase) -> Array:
	var s: Dictionary = eng.s
	var st: Dictionary = s.stream
	var out: Array = []
	var party := _party(eng).filter(func(c): return c.kind == "pc")
	if party.is_empty():
		return out
	var lead: Dictionary = party[0]
	var wp := Vector2(lead.pos.x + int(st.ox), lead.pos.y + int(st.oy))
	var ck := _chunk_of(wp)
	var t := town_of(st, ck)
	var tkey := "" if t == NO_TOWN else "%d,%d" % [t.x, t.y]
	if tkey != str(st.get("seen_town", "")):
		st.seen_town = tkey
		if tkey != "":
			var names: Array = []
			for site in st.get("sites", []):
				if str(site.get("town", "")) == town_name(st, t) and not str(site.name) in names:
					names.append(str(site.name))
			var size := town_size(st, t)
			var head: String = {"village": "🏘 The village of %s.", "city": "🏙 The city of %s, with a grand bazaar.", "town": "🏘 %s."}.get(size, "🏘 %s.") % town_name(st, t)
			out.append("[color=#ffd166][b]%s[/b] No monsters walk these streets.%s[/color]" % [head,
				(" Here: %s. Walk inside a shop to trade; rest at the inn." % ", ".join(names)) if not names.is_empty() else ""])
	var dl := danger_world(st, wp)
	var was := int(st.get("seen_danger", 1))
	if dl != was:
		st.seen_danger = dl
		if dl > was:
			out.append("[color=#ff9c8f]⚠ Danger level %d: about %d ft from where you set out. Monsters here are built for level-%d adventurers.[/color]" % [dl, int(wp.distance_to(_home(st))) * 5, dl])
		else:
			out.append("[color=#a59cb5]Danger level %d: safer ground, nearer to where you set out.[/color]" % dl)
	return out
