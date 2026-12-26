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
const SHOP_OF := {"shop": "general", "smithy": "smith", "stable": "stable", "apothecary": "alchemist", "magic": "magic", "bazaar": "magic", "runesmith": "runesmith", "bowyer": "bowyer",
	"tinker": "tinker", "trophy": "trophy", "night_market": "night", "trader": "trader", "gunsmith": "gunsmith", "siege_works": "siege"}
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
	["ambush", "Ambushed on the road to a town"], ["wild", "In the wilds, by a gnome mine"],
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

## The world seed, mixed with the realm the stream is in (world generation 9, Realms): every realm below the
## surface is a world of its own, and every cache keyed on this keeps the realms apart.
static func _seed(st: Dictionary) -> int:
	WorldSpec.touch(st)   # armory chat 18: a world with another spec clears every world cache first
	var sd := int(st.get("set", {}).get("seed", 0))
	var sp = st.get("spec", null)
	if sp is Dictionary and sp.has("nseed"):
		sd = int(sp.nseed)   # (a finite world may draw its land from a seed of its own: WorldSpec.prepare)
	var realm := str(st.get("realm", ""))
	return sd if realm == "" else hash([sd, "realm", realm])

## Whether stream `st` is in a realm below the surface (Realms: the Underdark; the Feywild is not below).
static func _below(st: Dictionary) -> bool:
	return Realms.is_under(str(st.get("realm", "")))

## Whether stream `st` is in the Feywild (world generation 10, Feywild): the surface's lands at the same squares, but
## its own towns, roads, names, lairs and danger.
static func _fey(st: Dictionary) -> bool:
	return str(st.get("realm", "")) == "feywild"

## The seed the land itself is worked out from: the surface's in the Feywild (its biomes, waters, hills, woods and
## cave openings mirror the world above, square for square), the realm's own below.
static func _lseed(st: Dictionary) -> int:
	if _fey(st):
		WorldSpec.touch(st)
		var sp = st.get("spec", null)
		return int(sp.nseed) if sp is Dictionary and sp.has("nseed") else int(st.get("set", {}).get("seed", 0))
	return _seed(st)

## Armory chat 18 (WorldSpec): forget everything worked out for a world, when a world with another spec comes into
## use (the noise fields themselves depend only on the seed and are kept).
static func clear_world_caches() -> void:
	for c in [_town_cache, _biome_cache, _river_worlds, _survey_cache, _road_worlds, _form_worlds, _pocket_cache, _people_cache, _merchant_cache,
			Lairs._cache, Lairs._plans, Landmarks._cache, Landmarks._plans, Sites._cache, Feywild._cross_cache, Feywild._twi_cache,
			Realms._cross_cache, TownLayouts._plans]:
		c.clear()

static func _base(st: Dictionary) -> String:
	return str(st.get("set", {}).get("terrain", "forest"))

static func _chunk_of(wp: Vector2) -> Vector2i:
	return Vector2i(floori(wp.x / MapStream.CHUNK), floori(wp.y / MapStream.CHUNK))

static func _region_of(ck: Vector2i) -> Vector2i:
	return Vector2i(floori(float(ck.x) / REGION), floori(float(ck.y) / REGION))

## Which generation of the world builder made this map (state.stream.gen): a save keeps the world it was made
## with, so ground the party hasn't explored yet never changes under them. 1 = maps made before it was kept.
static func gen(st: Dictionary) -> int:
	return int(st.get("gen", 1))

## The land of region (rx, ry): from world generation 2, the biome at the region's middle (see "the land").
static func region_terrain(st: Dictionary, r: Vector2i) -> String:
	if _below(st):
		return "underdark"
	if gen(st) >= 2:
		var mid := Vector2(r * REGION * MapStream.CHUNK) + Vector2.ONE * (REGION * MapStream.CHUNK * 0.5)
		return biome_terrain(st, biome_at(st, mid))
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
	if _below(st) or _fey(st):
		return NO_TOWN   # the realms below (and the Feywild) have no first town
	var sd = st.get("start", null)
	if sd is Dictionary and sd.get("town", null) is Array and sd.town.size() >= 2:
		return Vector2i(int(sd.town[0]), int(sd.town[1]))
	var f = st.get("first", [40, 30])
	var fw: int = int(f[0]) if f is Array and f.size() >= 2 else 40
	return Vector2i(ceili(float(fw) / MapStream.CHUNK) + 1, floori(_home(st).y / MapStream.CHUNK))

## Whether chunk `ck` lies over the first map (generated whole, never by chunks).
static func _over_first(st: Dictionary, ck: Vector2i) -> bool:
	if _below(st) or _fey(st):
		return false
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
	var t := region_town(st, _region_of(ck))
	if t != NO_TOWN and ck.x - t.x in [0, 1] and ck.y - t.y in [0, 1]:
		return t
	return NO_TOWN

static var _town_cache := {}

## The town of region r: the chunk at its north-west corner, or NO_TOWN. One region in five (TOWN_CHANCE) has a
## town, never the region the party set out in nor the first town's. Up to world generation 2 it stands at the
## region's (1, 1) chunk; from generation 3 anywhere in the region where its 2 × 2 chunks are dry and clear
## (seeded, preferring ground with no lake), at least a chunk away from the first town.
static func region_town(st: Dictionary, r: Vector2i) -> Vector2i:
	var key := hash([_seed(st), st.get("home", null), st.get("first", null), st.get("start", null), gen(st), r])
	if _town_cache.has(key):
		return _town_cache[key]
	var out := _place_town(st, r)
	if _town_cache.size() > 16384:
		_town_cache.clear()
	_town_cache[key] = out
	return out

static func _place_town(st: Dictionary, r: Vector2i) -> Vector2i:
	if _below(st):
		# Armory chat 22: a city the DM stamped below (or a region kept free of them), and none where a painted lair stands.
		var rpin := LandPaint.town_pin(st, r)
		if not rpin.is_empty():
			return rpin.t
		if PlacePaint.blocks(st, r, "town"):
			return NO_TOWN
		return Realms.place_city(st, r)
	if _fey(st):
		# A surface elf town's moon-gate opens into an eladrin court on the very same ground (Feywild).
		var court := Feywild.court_under(st, r)
		if court != NO_TOWN:
			return court
	var t0 := first_town(st)
	if r == _region_of(_chunk_of(_home(st))) or r == _region_of(t0):
		return NO_TOWN
	if WorldSpec.quiet_region(st, r):
		return NO_TOWN   # armory chat 18: by a finite world's edge or a wrapped world's date line
	# Armory chat 20 (poll): a town the World Painter's paint came near stays where it stood.
	var pin := LandPaint.town_pin(st, r)
	if not pin.is_empty():
		return pin.t   # (armory chat 22: in the Feywild, a town the DM stamped there)
	if PlacePaint.blocks(st, r, "town"):
		return NO_TOWN   # armory chat 21: a painted lair, landmark or mine holds this region
	var rng := RandomNumberGenerator.new()
	rng.seed = town_roll_seed(st, r)
	if rng.randf() >= WorldSpec.town_chance(st, r):
		return NO_TOWN
	if gen(st) < 3:
		var corner := r * REGION + Vector2i(1, 1)
		return corner if _town_fits(st, corner, false) else NO_TOWN
	var spots: Array = []
	for dy in REGION - 1:
		for dx in REGION - 1:
			spots.append(r * REGION + Vector2i(dx, dy))
	StructureBuilder.shuffle(spots, rng)
	for strict in [true, false]:
		for c in spots:
			if _town_fits(st, c, true) and (not strict or _town_lakeless(st, c)):
				return c
	return NO_TOWN

## The seed of region r's town roll (and where in the region it stands). Armory chat 19: the World Painter's
## "reroll towns" mixes the spec's towns salt in.
static func town_roll_seed(st: Dictionary, r: Vector2i) -> int:
	var ts: int = WorldSpec.salt(st, "towns")
	return hash([_seed(st), r.x, r.y, "town"]) if ts == 0 else hash([_seed(st), r.x, r.y, "town", ts])

## Whether a town's 2 × 2 chunks fit at `corner`: off the first map and a start's set pieces, on dry land (a coast
## town is fine); `gen3`: also a chunk clear of the first town.
static func _town_fits(st: Dictionary, corner: Vector2i, gen3: bool) -> bool:
	for dx in 2:
		for dy in 2:
			if _over_first(st, corner + Vector2i(dx, dy)) or site_of(st, corner + Vector2i(dx, dy)) != "":
				return false
	for d in [Vector2i(0, 0), Vector2i(2, 0), Vector2i(0, 2), Vector2i(2, 2), Vector2i(1, 1)]:
		if sea_value(st, Vector2((corner + d) * MapStream.CHUNK)) < BEACH_TOP:
			return false
	if gen3 and Rect2i(first_town(st) - Vector2i.ONE, Vector2i(4, 4)).intersects(Rect2i(corner, Vector2i(2, 2))):
		return false
	return true

## Whether no lake lies under a town at `corner` (a 3 × 3 sample of the lake field).
static func _town_lakeless(st: Dictionary, corner: Vector2i) -> bool:
	var n: Array = _noises(_lseed(st))
	for sy in 3:
		for sx in 3:
			var p := Vector2(corner * MapStream.CHUNK) + Vector2(5.0 + sx * 15.0, 5.0 + sy * 15.0)
			if n[3].get_noise_2d(p.x, p.y) + WorldSpec.lake_add(st, p) > 0.4:
				return false
	return true

## Every town in the regions r0 .. r1 (inclusive), the first town among them if it is there.
static func towns_in(st: Dictionary, r0: Vector2i, r1: Vector2i) -> Array:
	var out: Array = []
	var t0 := first_town(st)
	var rt0 := _region_of(t0)
	if rt0.x >= r0.x and rt0.y >= r0.y and rt0.x <= r1.x and rt0.y <= r1.y:
		out.append(t0)
	for ry in range(r0.y, r1.y + 1):
		for rx in range(r0.x, r1.x + 1):
			var t := region_town(st, Vector2i(rx, ry))
			if t != NO_TOWN:
				out.append(t)
	return out

## What chunk `ck` is: its terrain id ("town" for a town chunk, "underdark" inside a wild start's caves). The
## set pieces built on open ground (a road, a camp, a cave mouth) are always on outdoor terrain.
static func chunk_terrain(st: Dictionary, ck: Vector2i) -> String:
	if town_of(st, ck) != NO_TOWN:
		return "town"
	if _below(st):
		return "underdark"
	var site := site_of(st, ck)
	if site == "underdark":
		return "underdark"
	var t := land_terrain(st, ck)
	if site != "" and str(terrain_info(t).get("layout", "")) != "outdoor":
		return "forest"
	if site == "":
		# The sea and its shores, over whatever land the region has.
		var wt := water_terrain(st, ck)
		if wt != "":
			return wt
	return t

## A terrain's settings (MapGenerator.TERRAINS, WATER_TERRAINS, LAND_TERRAINS or UNDERDARK).
static func terrain_info(terrain: String) -> Dictionary:
	if terrain == "underdark":
		return UNDERDARK
	if WATER_TERRAINS.has(terrain):
		return WATER_TERRAINS[terrain]
	if LAND_TERRAINS.has(terrain):
		return LAND_TERRAINS[terrain]
	return MapGenerator.TERRAINS.get(terrain, MapGenerator.TERRAINS.forest)

## The monster habitat of chunk `ck` (EncounterBuilder.HABITATS): its terrain's, or "lake" where lakes and rivers
## cover much of a land chunk, so what lives there can swim.
static func chunk_habitat(st: Dictionary, ck: Vector2i) -> String:
	var terrain := chunk_terrain(st, ck)
	if _below(st) and terrain != "town":
		return Realms.habitat(st)
	var hab := str(terrain_info(terrain).get("habitat", terrain))
	if _fey(st) and terrain != "town" and not WATER_TERRAINS.has(terrain):
		if site_of(st, ck) == "" and int(water_survey(st, ck).get("fresh", 0)) >= 9:
			return "lake"
		return "feywild"   # the Feywild's own creatures (EncounterBuilder.REALM_HABITATS)
	if terrain in ["town", "underdark"] or WATER_TERRAINS.has(terrain):
		return hab
	if site_of(st, ck) == "" and int(water_survey(st, ck).get("fresh", 0)) >= 9:
		return "lake"
	return hab

# ================================================================ the land: biomes, rivers and named regions

## From world generation 2 the land is worked out from three world noise fields (temperature, moisture and
## height) and a lookup table, chunk by chunk, so biomes curve and blend instead of filling square regions:
##   cold:  tundra (dry), taiga (snow under pines), frozen marsh (wet)       - all "arctic" land
##   mild:  badlands (dry), forest, swamp (wet)
##   high:  mountain, or mountain tarns where it is wet                       - "mountain" land
##   special patches: graveyard (a small rare blob in mild country) and caves (high ground, low cave noise)
## Around where the party set out the land stays the generator's terrain (pulled toward it within about 120
## squares). Where two biomes meet, a strip about BLEND squares each side mixes both looks (MapStream.chunk).
## Rivers spring in the hills and run downhill (strictly) to the sea, or end in a lake where the land cups.
## Each patch of one land has a name ("the Greywood", "Mirefen"): see region_name / name_at.
## Biome id -> {"terrain": the terrain it is built as, "set": slider changes, "walls": the theme its walls take
## (a pine wood in the snow), "word": what the log calls it}.
const BIOMES := {
	"forest": {"terrain": "forest", "word": "forest"},
	"badlands": {"terrain": "badlands", "word": "badlands"},
	"swamp": {"terrain": "swamp", "word": "swamp"},
	"tundra": {"terrain": "arctic", "word": "tundra"},
	"taiga": {"terrain": "arctic", "word": "snowy pine woods", "set": {"obstacles": 0.3, "cover": 0.25, "difficult": 0.3}, "walls": "forest"},
	"frozen_marsh": {"terrain": "arctic", "word": "frozen marsh", "set": {"water": 0.32, "obstacles": 0.06, "difficult": 0.45}},
	"mountain": {"terrain": "mountain", "word": "mountains"},
	"tarns": {"terrain": "mountain", "word": "mountain tarns", "set": {"water": 0.14}},
	"graveyard": {"terrain": "graveyard", "word": "barrow-land"},
	"cave": {"terrain": "cave", "word": "caves"},
}
## Land only Adventure maps have (not a map generator terrain): dry, rocky scrubland.
const LAND_TERRAINS := {
	"badlands": {"name": "Badlands", "layout": "outdoor", "theme": "badlands", "habitat": "badlands", "obstacles": 0.16, "difficult": 0.25,
		"water": 0.0, "pits": 0.1, "cover": 0.3, "rooms": 0, "river": false},
}
const GEN := 10             # the newest world generation (new adventures get it): 10 = the Feywild (Feywild: mirrored fey lands, fairy rings, moon-gates, seasonal courts, unicorn sanctuaries, hag markets); 9 = realms below the surface (Realms: the Upper and Lower Underdark, drow, deep gnome and duergar cities); 8 = Underdark pockets, landmarks (Landmarks), seasons on the ground; 7 = minor sites (Sites), encounters that fit the place, town priests; 2 = biomes and named lands, 3 = roads and towns anywhere in their region, 4 = woods, ridges, height, cave openings, shaped danger, 5 = towns built by peoples, 6 = six more peoples (halfling, gnome, orc, dragonborn, tiefling, lizardfolk)
const BLEND := 6            # squares each side of a biome border where both looks mix
const HOME_LAND := 90.0     # the generator's own terrain this close to where the party set out...
const HOME_FADE := 60.0     # ...fading out over this many squares more
const MOUNT_H := 0.34       # height above this is mountain
const CAVE_H := 0.22        # caves only on high ground...
const CAVE_N := -0.36       # ...where the cave field is below this
const COLD := -0.24         # temperature below this is arctic
const SWAMP_WARM := 0.18    # swamps need this much warmth above COLD (so snow never touches a swamp)
const MOIST_DRY := -0.2           # moisture below this is badlands
const MOIST_WET := 0.2            # and above this swamp (or frozen marsh, or tarns)
const GRAVE_N := 0.52        # the graveyard field above this (in mild, middling land) is a graveyard

static var _land_cache := {}
static var _biome_cache := {}

## The land's noise fields of world seed `wseed`: [temperature, moisture, height, graveyard, cave, home edge].
static func _land(wseed: int, gain := -1.0) -> Array:
	# (Armory chat 18: a world spec's ruggedness gives the height field another fractal gain, cached apart.)
	var ckey = wseed if gain < 0.0 else hash([wseed, gain])
	if _land_cache.has(ckey):
		return _land_cache[ckey]
	var mk := func(salt: String, freq: float, octaves: int) -> FastNoiseLite:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.seed = hash([wseed, salt, "land"]) & 0x7fffffff
		n.frequency = freq
		n.fractal_type = FastNoiseLite.FRACTAL_FBM if octaves > 1 else FastNoiseLite.FRACTAL_NONE
		n.fractal_octaves = maxi(1, octaves)
		return n
	var out := [mk.call("temp", 0.0032, 3), mk.call("moist", 0.004, 3), mk.call("height", 0.004, 4), mk.call("grave", 0.02, 1),
		mk.call("cave", 0.012, 2), mk.call("edge", 0.03, 1)]
	# Gentle hills, not a field of bumps: rivers can run a long way downhill.
	out[2].fractal_gain = 0.35 if gain < 0.0 else gain
	if _land_cache.size() > 16:
		_land_cache.clear()
	_land_cache[ckey] = out
	return out

## The height field at world point p (about -1 to 1): hills and mountains, falling toward the sea. Seeded,
## never stored. (Chat 3 of the world plan turns it into a height in 5 ft steps.)
static func height_value(st: Dictionary, p: Vector2) -> float:
	var n: Array = _land(_lseed(st))
	var sea := _sea_raw(st, p)
	var hn: float = n[2].get_noise_2d(p.x, p.y)
	if WorldSpec.on(st):
		# Armory chat 18: the spec's ruggedness (its own height noise, blended in over a patch) and mountains.
		var g: float = WorldSpec.gain(st)
		if g >= 0.0:
			hn = lerpf(hn, _land(_lseed(st), g)[2].get_noise_2d(p.x, p.y), WorldSpec.weight(st, p))
		hn += (WorldSpec.height_add(st, p) + LandPaint.height(st, p)) / 0.9   # (armory chat 20: raised and lowered land)
	return hn * 0.9 + clampf(sea - SEA_LEVEL, -0.4, 0.5) * 0.45

## The sea noise at world point p as the world spec shapes it (continents, edges, the water dial), without the
## dry ground kept around where the party set out (sea_value adds that).
static func _sea_raw(st: Dictionary, p: Vector2) -> float:
	var raw: float = _noises(_lseed(st))[0].get_noise_2d(p.x, p.y)
	return WorldSpec.sea(st, p, raw)

## The biome the generator's own terrain is (around where the party set out).
static func home_biome(st: Dictionary) -> String:
	var base := _base(st)
	if str(MapGenerator.TERRAINS.get(base, {}).get("layout", "")) == "town":
		return "forest"
	return "tundra" if base == "arctic" else base

## The terrain biome `b` is built as.
static func biome_terrain(st: Dictionary, b: String) -> String:
	if Realms.BIOMES.has(b):
		return "underdark"
	return str(BIOMES.get(b, {}).get("terrain", b))

## What the log calls biome `b`.
static func biome_word(b: String) -> String:
	if Realms.BIOMES.has(b):
		return Realms.biome_word(b)
	return str(BIOMES.get(b, {}).get("word", str(MapGenerator.TERRAINS.get(b, {}).get("name", b)).to_lower()))

## The biome at world point p (generation 2).
static func biome_at(st: Dictionary, p: Vector2) -> String:
	if _below(st):
		return Realms.biome_at(st, p)
	var n: Array = _land(_lseed(st))
	var dh := p.distance_to(_home(st))
	if dh < HOME_LAND + HOME_FADE:
		var pull := clampf((HOME_LAND + HOME_FADE - dh) / HOME_FADE, 0.0, 1.0)
		if pull >= 1.0 or n[5].get_noise_2d(p.x, p.y) * 0.5 + 0.5 < pull:
			return home_biome(st)
	var hv := height_value(st, p)
	var t: float = n[0].get_noise_2d(p.x, p.y)
	var m: float = n[1].get_noise_2d(p.x, p.y)
	var cv: float = n[4].get_noise_2d(p.x, p.y)
	var gv: float = n[3].get_noise_2d(p.x, p.y)
	var tadd := 0.0
	var co := Vector2.ZERO
	if WorldSpec.on(st):
		# Armory chat 19: a rerolled climate reads the temperature and moisture fields somewhere else.
		co = WorldSpec.coff(st)
		if co != Vector2.ZERO:
			var cw: float = WorldSpec.weight(st, p)
			t = lerpf(t, n[0].get_noise_2d(p.x + co.x, p.y + co.y), cw)
			m = lerpf(m, n[1].get_noise_2d(p.x + co.x, p.y + co.y), cw)
			co *= cw
		# Armory chat 18: the spec's climate (temperature, moisture, latitude), caves and barrow-lands; a wrapped
		# world's date-line sea is plain water, and its polar caps are ice.
		if WorldSpec.in_seam(st, p):
			return "forest"
		# Armory chat 20: a land the DM painted here.
		var pb := LandPaint.biome(st, p)
		if pb != "":
			return pb
		var cl: Array = WorldSpec.climate(st, p)
		if float(cl[4]) >= 0.5:
			return "tundra"
		tadd = float(cl[0])
		t += tadd
		m += float(cl[1])
		cv += float(cl[2])
		gv += float(cl[3])
	if hv > CAVE_H and cv < CAVE_N:
		return "cave"
	if hv > MOUNT_H:
		return "tarns" if m > MOIST_WET else "mountain"
	if t < COLD:
		return "tundra" if m < MOIST_DRY + 0.05 else ("frozen_marsh" if m > MOIST_WET else "taiga")
	if m < MOIST_DRY:
		return "badlands"
	if m > MOIST_WET:
		return "swamp" if t > COLD + SWAMP_WARM and _warm_around(n[0], p + co, tadd) else "forest"
	if gv > GRAVE_N:
		return "graveyard"
	return "forest"

## Whether no cold (arctic) ground lies within about 40 squares of p: a swamp needs that, so snow and swamp
## never meet. `tadd`: what a world spec adds to the temperature there.
static func _warm_around(temp: FastNoiseLite, p: Vector2, tadd := 0.0) -> bool:
	for r in [20.0, 40.0]:
		for k in 8:
			var q: Vector2 = p + Vector2.RIGHT.rotated(TAU * (k + 0.5 * int(r > 30.0)) / 8.0) * float(r)
			if temp.get_noise_2d(q.x, q.y) + tadd < COLD + 0.04:
				return false
	return true

## The biome of world cell (wx, wy) as a chunk is painted: biome_at a point up to BLEND squares away (the same
## for the same cell, every time), so borders dither over a strip instead of making a hard line.
static func cell_biome(st: Dictionary, wx: int, wy: int) -> String:
	var hsh := absi(hash(Vector3i(wx, wy, _lseed(st))))
	var span := BLEND * 2 + 1
	return biome_at(st, Vector2(wx + 0.5 + float(hsh % span - BLEND), wy + 0.5 + float((hsh >> 8) % span - BLEND)))

## The biome of chunk `ck` (generation 2): whichever covers most of it (a 3 × 3 sample).
static func chunk_biome(st: Dictionary, ck: Vector2i) -> String:
	var key := hash([_seed(st), st.get("home", null), _base(st), ck])
	if _biome_cache.has(key):
		return _biome_cache[key]
	var votes := {}
	var first := ""
	for sy in 3:
		for sx in 3:
			var b := biome_at(st, Vector2(ck * MapStream.CHUNK) + Vector2(3.5 + sx * 6.5, 3.5 + sy * 6.5))
			if first == "":
				first = b
			votes[b] = int(votes.get(b, 0)) + 1
	var best := first
	for b in votes:
		if int(votes[b]) > int(votes[best]):
			best = b
	if _biome_cache.size() > 16384:
		_biome_cache.clear()
	_biome_cache[key] = best
	return best

## The land of chunk `ck`, sea and towns aside: its biome's terrain (generation 2), else its region's.
static func land_terrain(st: Dictionary, ck: Vector2i) -> String:
	if gen(st) >= 2:
		return biome_terrain(st, chunk_biome(st, ck))
	return region_terrain(st, _region_of(ck))

## The biomes whose ground shows in chunk `ck` once its border strips are mixed in: [chunk biome, others...]
## (generation 2; just the chunk's own when no border is near).
static func chunk_biomes(st: Dictionary, ck: Vector2i) -> Array:
	var own := chunk_biome(st, ck)
	var out: Array = [own]
	var o := Vector2(ck * MapStream.CHUNK)
	var c := float(MapStream.CHUNK)
	for sy in 4:
		for sx in 4:
			var b := biome_at(st, o + Vector2(-BLEND + sx * (c + 2 * BLEND) / 3.0, -BLEND + sy * (c + 2 * BLEND) / 3.0))
			if not b in out:
				out.append(b)
	return out

# ---------------------------------------------------------------- rivers that run downhill

const RIVER_CELL := 200      # squares a side of a cell that may hold a river's spring
const RIVER_SPRINGS := 4     # tries at a spring per cell
const RIVER_STEP := 6        # squares per step of a river's course
const RIVER_STEPS := 70      # the longest course, in steps
const SPRING_H := 0.26       # a spring needs high ground

static var _river_worlds := {}

## The rivers of a world, traced lazily: {"done": {cell: true}, "rivers": [{"pts": PackedVector2Array,
## "lake": bool (ends in a lake)}], "near": {"cx,cy": [river indexes]} (chunks each course passes by)}.
static func _river_world(st: Dictionary) -> Dictionary:
	var key := hash([_seed(st), st.get("home", null)])
	if not _river_worlds.has(key):
		if _river_worlds.size() > 8:
			_river_worlds.clear()
		_river_worlds[key] = {"done": {}, "rivers": [], "near": {}, "ready": {}}
	return _river_worlds[key]

## Trace every river whose spring lies within reach of chunk `ck`.
static func _trace_near(st: Dictionary, ck: Vector2i) -> Dictionary:
	var w := _river_world(st)
	if w.ready.has(ck):
		return w
	w.ready[ck] = true
	if not w.has("painted"):
		# Armory chat 21: the rivers the DM drew (World Painter), traced from their spring or along their path.
		w.painted = true
		for rec in PlacePaint.rivers(st):
			var pr := PlacePaint.river_course(st, rec)
			if (pr.pts as PackedVector2Array).size() >= 2:
				_river_add(w, pr)
	var reach := ceili(float(RIVER_STEP * RIVER_STEPS) / RIVER_CELL)
	var c0 := Vector2i(floori(float(ck.x * MapStream.CHUNK) / RIVER_CELL), floori(float(ck.y * MapStream.CHUNK) / RIVER_CELL))
	for dy in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var cell := c0 + Vector2i(dx, dy)
			if w.done.has(cell):
				continue
			w.done[cell] = true
			var rng := RandomNumberGenerator.new()
			rng.seed = hash([_lseed(st), cell.x, cell.y, "springs"]) if WorldSpec.salt(st, "rivers") == 0 \
					else hash([_lseed(st), cell.x, cell.y, "springs", WorldSpec.salt(st, "rivers")])   # armory chat 19: rerolled rivers
			for i in WorldSpec.springs(st, Vector2(cell * RIVER_CELL) + Vector2.ONE * (RIVER_CELL * 0.5)):
				var p := Vector2(cell * RIVER_CELL) + Vector2(rng.randf(), rng.randf()) * RIVER_CELL
				if height_value(st, p) < SPRING_H or p.distance_to(_home(st)) < HOME_DRY + 40.0:
					continue
				var r := _trace(st, p)
				if r.pts.size() < 6:
					continue
				_river_add(w, r)
	return w

## Add river r ({"pts", "lake"}) to river world w, listed by the chunks it passes near.
static func _river_add(w: Dictionary, r: Dictionary) -> void:
	var idx: int = w.rivers.size()
	w.rivers.append(r)
	var seen := {}
	for q in r.pts:
		var qc := Vector2i(floori(q.x / MapStream.CHUNK), floori(q.y / MapStream.CHUNK))
		for ny in range(-1, 2):
			for nx in range(-1, 2):
				var k := "%d,%d" % [qc.x + nx, qc.y + ny]
				if not seen.has(k):
					seen[k] = true
					if not w.near.has(k):
						w.near[k] = []
					w.near[k].append(idx)

## A river's course from spring p: always to lower ground, a step at a time, until it reaches the sea, cannot go
## lower (a lake forms) or grows too long.
static func _trace(st: Dictionary, p: Vector2) -> Dictionary:
	var pts := PackedVector2Array([p])
	var h := height_value(st, p)
	var dir := Vector2.ZERO
	var lake := false
	for i in RIVER_STEPS:
		if _sea_raw(st, p) < SEA_LEVEL:
			break
		var best := Vector2.ZERO
		var best_h := h
		var best_score := INF
		for k in 12:
			var d := Vector2.RIGHT.rotated(TAU * k / 12.0)
			var q := p + d * RIVER_STEP
			var qh := height_value(st, q)
			if qh >= h - 0.0005:
				continue
			var score := qh - 0.01 * d.dot(dir)
			if score < best_score:
				best_score = score
				best = q
				best_h = qh
		if best_score == INF:
			lake = true
			break
		dir = (best - p).normalized()
		p = best
		h = best_h
		pts.append(p)
	return {"pts": pts, "lake": lake and pts.size() >= 6}

## The rivers that pass near chunk `ck` (generation 2): [{"pts", "lake"}], for tests and pictures.
static func rivers_near(st: Dictionary, ck: Vector2i) -> Array:
	var w := _trace_near(st, ck)
	return w.near.get("%d,%d" % [ck.x, ck.y], []).map(func(i): return w.rivers[i])

## Whether a river (or the lake at its end) covers world point p, generation 2. A river is about 2 squares wide
## at its spring and widens downstream; a little bend noise keeps its banks from running straight.
static func _river2_at(st: Dictionary, n: Array, p: Vector2) -> int:
	var ck := Vector2i(floori(p.x / MapStream.CHUNK), floori(p.y / MapStream.CHUNK))
	var w := _trace_near(st, ck)
	var ids: Array = w.near.get("%d,%d" % [ck.x, ck.y], [])
	if ids.is_empty():
		return W_LAND
	var q := p + Vector2(n[5].get_noise_2d(p.x, p.y), n[5].get_noise_2d(p.x + 517.0, p.y - 311.0)) * 3.0
	for i in ids:
		var r: Dictionary = w.rivers[i]
		var pts: PackedVector2Array = r.pts
		var last := pts.size() - 1
		if bool(r.lake) and q.distance_to(pts[last]) < 4.0 + float(last % 4):
			return W_LAKE
		for j in last:
			var half := 1.0 + minf(j * 0.035, 1.3)
			var a := pts[j]
			var b := pts[j + 1]
			if absf(q.x - a.x) > RIVER_STEP + 4 or absf(q.y - a.y) > RIVER_STEP + 4:
				continue
			if q.distance_to(Geometry2D.get_closest_point_to_segment(q, a, b)) < half:
				return W_RIVER
	return W_LAND

# ---------------------------------------------------------------- named regions

## Each patch of land has a name. A name belongs to one land (by its terrain) within one cell of a coarse,
## jittered grid of NAME_CELL × NAME_CELL regions, so a big forest can hold two woods with their own names, and
## the open sea has names of its own.
const NAME_CELL := 3
const NAME_PARTS := {
	"forest": [["Grey", "Thorn", "Elder", "Raven", "Mist", "Oak", "Black", "Bramble", "Whisper", "Fox", "Briar", "Shade", "Ash", "Moss", "Hart", "Wolf"],
		["wood", "weald", "holt", "shaw", "wold", "grove", "tangle"], ["the %s", "the %s", "%s", "the %s Forest"]],
	"badlands": [["Ash", "Red", "Dust", "Bone", "Scorch", "Cinder", "Salt", "Bleak", "Rust", "Sun", "Vulture", "Thirst"],
		["waste", "reach", "flats", "barrens", "scar", "breaks"], ["the %s", "the %s"]],
	"swamp": [["Mire", "Fen", "Murk", "Bog", "Black", "Rot", "Reed", "Sedge", "Grey", "Leech", "Toad", "Sallow"],
		["fen", "mire", "marsh", "moss", "slough", "bog"], ["%s", "the %s", "the %s"]],
	"arctic": [["Cold", "Frost", "Rime", "White", "Ice", "Hoar", "Winter", "Snow", "Grim", "Wolf", "Pale"],
		["harrow", "reach", "fell", "waste", "moor", "mark"], ["%s", "the %s", "the %s"]],
	"mountain": [["Ash", "Storm", "Iron", "Grey", "Thunder", "Wolf", "Eagle", "Crag", "Dragon", "Hammer", "Giant", "Cloud"],
		["peaks", "crags", "spires", "teeth", "fells", "heights"], ["the %s", "the %s"]],
	"graveyard": [["Cold", "Hollow", "Raven", "Weeping", "Pale", "Crow", "Grim", "Mourn", "Ash", "Still"],
		["harrow", "barrow", "stone", "mere", "low", "field"], ["%s Barrows", "%s Graves", "the %s"]],
	"cave": [["Echo", "Deep", "Black", "Hollow", "Drip", "Gloom", "Worm", "Bat", "Under"],
		["delve", "hollow", "warren", "deeps", "maw", "holes"], ["the %s", "the %s"]],
	"sea": [["Grey", "Storm", "Salt", "Gull", "Whale", "Sapphire", "Wrack", "Shark", "Mist", "Weed"], [""],
		["the %s Sea", "%s Bay", "the %s Sound", "the %s Water"]],
	# The realms below (world generation 9, Realms).
	"underdark": [["Shadow", "Web", "Silent", "Ghost", "Glimmer", "Gloom", "Spider", "Ember", "Whisper", "Bone", "Drip", "Lichen", "Echo"],
		["deep", "reach", "vault", "maze", "dark", "hollows", "grotto", "depths", "warrens"], ["the %s", "the %s", "the %s Caverns"]],
	"deep": [["Black", "Fire", "Doom", "Worm", "Abyssal", "Night", "Ash", "Dread", "Sunless", "Blind", "Magma", "Cinder"],
		["deep", "pit", "abyss", "throat", "gulf", "rift", "underways", "chasm"], ["the %s", "the %s", "the %s Below"]],
	# The Feywild (world generation 10, Feywild).
	"feywild": [["Thistle", "Moon", "Gloam", "Briar", "Silver", "Dew", "Star", "Hollow", "Bramble", "Willow", "Glimmer", "Thorn", "Honey", "Dusk", "Fern"],
		["down", "glade", "dell", "wold", "bower", "shaw", "mere", "dingle", "weald", "tangle"], ["the %s", "%s", "the %s", "the Court-lands of %s"]],
}

## The name key of world point p: [land family, name cell], or [] where no name applies (generation 1, towns
## aside, the Underdark of a wild start).
static func _name_key(st: Dictionary, wp: Vector2) -> Array:
	if gen(st) < 2:
		return []
	var ck := _chunk_of(wp)
	if site_of(st, ck) == "underdark":
		return []
	var fam := land_terrain(st, ck)
	if _below(st):
		fam = str(st.realm)   # the realms below have names of their own
	elif water_terrain(st, ck) in ["ocean", "islands"]:
		fam = "sea"
	elif _fey(st):
		fam = "feywild"   # (its seas keep sea names)
	if not NAME_PARTS.has(fam):
		fam = "forest"
	# The nearest of the jittered name points around this region.
	var r := Vector2(wp) / float(REGION * MapStream.CHUNK)
	var b0 := Vector2i(floori(r.x / NAME_CELL), floori(r.y / NAME_CELL))
	var best := b0
	var bd := INF
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var b := b0 + Vector2i(dx, dy)
			var hsh := absi(hash([_seed(st), b.x, b.y, "namept"]))
			var pt := (Vector2(b) + Vector2(float(hsh % 1000) / 1000.0, float((hsh >> 10) % 1000) / 1000.0)) * NAME_CELL
			var d := pt.distance_squared_to(r)
			if d < bd:
				bd = d
				best = b
	return [fam, best]

static func _name_of_key(st: Dictionary, key: Array) -> String:
	if key.is_empty():
		return ""
	var own := PlacePaint.name_for(st, key)
	if own != "":
		return own   # armory chat 21: a name the DM gave the land
	var parts: Array = NAME_PARTS[key[0]]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([_seed(st), key[0], key[1].x, key[1].y, "regionname"])
	var stem: String = str(NameGen.pick(rng, parts[0])) + str(NameGen.pick(rng, parts[1]))
	return str(NameGen.pick(rng, parts[2])) % stem

## The name of the land at world point wp ("the Greywood", "Mirefen"), or "" (generation 1).
static func name_at(st: Dictionary, wp: Vector2) -> String:
	return _name_of_key(st, _name_key(st, wp))

## The name of region r, from the land at its middle.
static func region_name(st: Dictionary, r: Vector2i) -> String:
	return name_at(st, Vector2(r * REGION * MapStream.CHUNK) + Vector2.ONE * (REGION * MapStream.CHUNK * 0.5))

## A stable id for the named land at wp ("" where there is none), for the log and the world map.
static func name_id(st: Dictionary, wp: Vector2) -> String:
	var k := _name_key(st, wp)
	return "" if k.is_empty() else "%s:%d,%d" % [k[0], k[1].x, k[1].y]

## ", in the Greywood" for text that points somewhere (rumours, notices), or "".
static func in_region(st: Dictionary, wp: Vector2) -> String:
	var nm := name_at(st, wp)
	return (", in " + nm) if nm != "" else ""

## What to call the land at wp in the log: "forest", "snowy pine woods", "open sea"...
static func land_word(st: Dictionary, wp: Vector2) -> String:
	var ck := _chunk_of(wp)
	if _below(st):
		return Realms.biome_word(chunk_biome(st, ck))
	if _fey(st) and not water_terrain(st, ck) in ["ocean", "islands"]:
		return Feywild.land_word(chunk_biome(st, ck), Feywild.twilight_at(st, wp))
	if water_terrain(st, ck) in ["ocean", "islands"]:
		return "open sea" if water_terrain(st, ck) == "ocean" else "islands"
	return biome_word(chunk_biome(st, ck)) if gen(st) >= 2 else biome_word(region_terrain(st, _region_of(ck)))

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
	if _below(st):
		return 1.0   # no sea below the surface
	var v := _sea_raw(st, p)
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
	# World generation 8: Underdark pockets (and their mouths) and landmarks stand on dry ground.
	if pockets_on(st):
		for pk in pockets_near(st, ck, 1):
			var pr: Rect2i = pk.rect
			out.append(Rect2i(pr.position - Vector2i(MapStream.CHUNK, 0), pr.size + Vector2i(MapStream.CHUNK, 0)))
		out.append_array(Landmarks.dry_near(st, ck))
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var c := ck + Vector2i(dx, dy)
			var site := site_of(st, c)
			if town_of(st, c) != NO_TOWN or site in ["camp", "mouth"]:
				out.append(Rect2i(c * MapStream.CHUNK, Vector2i(MapStream.CHUNK, MapStream.CHUNK)))
	# Lairs on land (Lairs) stand on dry ground.
	out.append_array(Lairs.dry_near(st, ck))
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
	if _below(st):
		return W_LAND
	var n: Array = _noises(_lseed(st))
	var p := Vector2(wx + 0.5, wy + 0.5)
	if WorldSpec.in_seam(st, p):
		return W_SEA   # armory chat 18: a wrapped world's date-line sea, open water from shore to shore
	var dd := _dry_dist(p, dry)
	var v := sea_value(st, p)
	if v < SEA_LEVEL:
		if dd < DRY_MARGIN:
			return W_SAND
		# Armory chat 20: sea the DM painted is open water (no islets of the generator's in it).
		if WorldSpec.on(st) and LandPaint.water(st, p) > 0.5:
			return W_SHALLOW if v > SEA_LEVEL - 0.04 else W_SEA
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
		if dd >= DRY_MARGIN and (_river2_at(st, n, p) != W_LAND if gen(st) >= 2 else _river_at(n, p)):
			return W_RIVER
		return W_SAND
	if dd < DRY_MARGIN or p.distance_to(_home(st)) < HOME_DRY:
		return W_LAND
	var lv: float = n[3].get_noise_2d(p.x, p.y) + WorldSpec.lake_add(st, p)
	if v < BEACH_TOP + 0.1:
		lv -= 0.3   # no lakes right behind a beach
	if lv > 0.46:
		return W_LAKE
	if gen(st) >= 2:
		return _river2_at(st, n, p)
	if _river_at(n, p):
		return W_RIVER
	return W_LAND

## How much of chunk `ck` is water, from a 5 × 5 sample of its cells: {"sea" (shallow or deep), "sand",
## "isle", "fresh" (lake or river)}, each out of 25.
static func water_survey(st: Dictionary, ck: Vector2i) -> Dictionary:
	if _below(st):
		return {}
	var key := hash([_seed(st), st.get("home", null), st.get("first", null), st.get("start", null), ck, gen(st)])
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
	if _below(st):
		return ""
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

# ================================================================ the roads

## From world generation 3 a road network links the towns. Every town joins its two nearest towns (looking up to
## LINK_REGIONS regions about it), a third when one lies within LINK_THIRD squares (6 regions), and the nearest
## town that lies nearer the first town than it does (so the whole network joins up). Each road is
## routed by A* across the world's chunks: open forest and plains are cheap; mountains, swamps, caves and lakes
## cost more; the open sea costs a great deal, and lairs and a start's set pieces are kept out of. A road comes
## into a town (or the ambush road) square on, along its streets, and roads that go through the same chunk pass
## the same waypoint, so where they share a way they run as one. Everything is worked out from the world seed,
## lazily, a few regions about where it is wanted, so a network client gets the same roads without asking.
## On the ground (MapStream._roads) a road is 2 squares of packed earth (cobbles near cities, flagstones in dwarf
## country) with its verge cleared, a timber bridge over rivers, lakes and the sea and a ford through the shallows.
## Signposts stand where a road leaves a town and at junctions; about every WAY_EVERY squares of road stands a
## waystation: a roadside inn (an inn for the "long rests at an inn" rule) or a milestone shrine.
## Its kinds, for a 3D view: objects "signpost" and "waymark" (1 × 1, readable), prop "rail" (1 × 1, a bridge's
## railing over the water), ground MapGenerator.G_ROAD (packed earth) and G_PLANK on a bridge deck.
const LINK_REGIONS := 7
const LINK_THIRD := 480.0
const ROAD_MARGIN := 4        # chunks a road may stray outside the box around its two towns
const ROAD_BEND := 2.5        # squares a road wanders off its smoothed line
const ROAD_HALF := 1.0        # a road is 2 squares wide...
const ROAD_VERGE := 2.3       # ...with its verge cleared this far from the middle
const WAY_EVERY := 320.0      # squares of road per waystation (about 4 regions)
const WAY_GAP := 100.0        # no waystation this close to a town or to another one
const ROAD_BLOCK := 1.0e9
## What a chunk of each biome costs a road to cross (open forest = 1).
const ROAD_BIOME_COST := {"forest": 1.0, "badlands": 1.2, "tundra": 1.1, "taiga": 1.4, "graveyard": 1.5, "swamp": 2.6,
	"frozen_marsh": 2.6, "mountain": 3.0, "tarns": 3.4, "cave": 6.0}
const _D8 := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]

static var _road_worlds := {}

## Whether this map has roads (an Adventure map of world generation 3 or later).
static func roads_on(st: Dictionary) -> bool:
	return bool(st.get("adv", false)) and gen(st) >= 3

## The road network's caches for this world: links (town -> towns it joins), edges (key -> road), near (region ->
## roads that may pass through it), cost (chunk -> cost of crossing it).
static func _roads_of(st: Dictionary) -> Dictionary:
	var key := hash([_seed(st), st.get("home", null), st.get("first", null), st.get("start", null), gen(st), _base(st)])
	if not _road_worlds.has(key):
		if _road_worlds.size() > 4:
			_road_worlds.clear()
		_road_worlds[key] = {"links": {}, "edges": {}, "near": {}, "cost": {}}
	return _road_worlds[key]

static func _vless(a: Vector2i, b: Vector2i) -> bool:
	return a.x < b.x or (a.x == b.x and a.y < b.y)

## The towns town `t` builds a road to: its two nearest, a third when one is within LINK_THIRD squares, and the
## nearest that lies nearer the first town.
static func town_links(st: Dictionary, t: Vector2i) -> Array:
	var w := _roads_of(st)
	if w.links.has(t):
		return w.links[t]
	var c := _town_centre(st, t)
	var rt := _region_of(t)
	var cands: Array = towns_in(st, rt - Vector2i.ONE * LINK_REGIONS, rt + Vector2i.ONE * LINK_REGIONS).filter(func(o): return o != t)
	cands.sort_custom(func(a, b):
		var da := _town_centre(st, a).distance_squared_to(c)
		var db := _town_centre(st, b).distance_squared_to(c)
		return da < db or (da == db and _vless(a, b)))
	# (Armory chat 18: a world spec's road dial joins one, two or three nearest, and reaches further for one more.)
	var lk: Array = WorldSpec.links(st, c)
	var out: Array = cands.slice(0, int(lk[0]))
	if cands.size() > int(lk[0]) and _town_centre(st, cands[int(lk[0])]).distance_to(c) <= float(lk[1]):
		out.append(cands[int(lk[0])])
	# And the nearest town that lies nearer the first town than this one, so every road network joins up with
	# the one the party set out on.
	var t0c := _town_centre(st, first_town(st))
	var mine := c.distance_squared_to(t0c)
	for o in cands:
		if _town_centre(st, o).distance_squared_to(t0c) < mine:
			if not o in out:
				out.append(o)
			break
	# Armory chat 21: the roads the DM drew from town to town (World Painter).
	for o in PlacePaint.road_links(st, t):
		if not o in out:
			out.append(o)
	if w.links.size() > 8192:
		w.links.clear()
	w.links[t] = out
	return out

## Whether a road runs between towns a and b.
static func road_link(st: Dictionary, a: Vector2i, b: Vector2i) -> bool:
	return roads_on(st) and a != b and (b in town_links(st, a) or a in town_links(st, b))

## The road between towns a and b (its path not yet worked out): {"key", "a", "b" (a before b), "box" (chunks its
## route may use), "cbox" (chunks it may touch)}.
static func _edge(st: Dictionary, a: Vector2i, b: Vector2i) -> Dictionary:
	if _vless(b, a):
		var t := a
		a = b
		b = t
	var w := _roads_of(st)
	var k := "%d,%d>%d,%d" % [a.x, a.y, b.x, b.y]
	if w.edges.has(k):
		return w.edges[k]
	var lo := Vector2i(mini(a.x, b.x), mini(a.y, b.y))
	var hi := Vector2i(maxi(a.x, b.x), maxi(a.y, b.y)) + Vector2i(2, 2)
	var box := Rect2i(lo, hi - lo).grow(ROAD_MARGIN)
	var e := {"key": k, "a": a, "b": b, "box": box, "cbox": box.grow(1)}
	PlacePaint.preset_edge(st, e)   # armory chat 21: a road the DM drew freehand between these towns keeps its line
	if w.edges.size() > 4096:
		w.edges.clear()
	w.edges[k] = e
	return e

## The roads whose way may pass through region r (by key), their paths not yet worked out.
static func roads_near_region(st: Dictionary, r: Vector2i) -> Array:
	var w := _roads_of(st)
	if w.near.has(r):
		return w.near[r]
	var R := LINK_REGIONS + 2
	var area := Rect2i(r * REGION, Vector2i(REGION, REGION))
	var out: Array = []
	var seen := {}
	for a in towns_in(st, r - Vector2i.ONE * R, r + Vector2i.ONE * R):
		for b in town_links(st, a):
			var e := _edge(st, a, b)
			if seen.has(e.key) or not (e.cbox as Rect2i).intersects(area):
				continue
			seen[e.key] = true
			out.append(e)
	for e in PlacePaint.edges(st, w):
		# (Armory chat 21: painted roads, those out into the wilds too.)
		if not seen.has(e.key) and (e.cbox as Rect2i).intersects(area):
			seen[e.key] = true
			out.append(e)
	out.sort_custom(func(x, y): return str(x.key) < str(y.key))
	if w.near.size() > 4096:
		w.near.clear()
	w.near[r] = out
	return out

## The roads that pass near chunk ck, their ways worked out (see _edge_path), by key; [] without roads.
static func roads_near(st: Dictionary, ck: Vector2i) -> Array:
	if not roads_on(st):
		return []
	var out: Array = []
	for e in roads_near_region(st, _region_of(ck)):
		if (e.cbox as Rect2i).has_point(ck):
			_edge_path(st, e)
			if not (e.pts as PackedVector2Array).is_empty():
				out.append(e)
	return out

## What crossing chunk c costs a road (ROAD_BLOCK: never). One look at the chunk's middle, so a long route is
## quick to find.
static func road_cost(st: Dictionary, c: Vector2i) -> float:
	var w := _roads_of(st)
	if w.cost.has(c):
		return w.cost[c]
	var v := _road_cost(st, c)
	if w.cost.size() > 65536:
		w.cost.clear()
	w.cost[c] = v
	return v

static func _road_cost(st: Dictionary, c: Vector2i) -> float:
	if _below(st):
		return Realms.road_cost(st, c)   # tunnels between the cities below
	if town_of(st, c) != NO_TOWN:
		return 0.6
	var site := site_of(st, c)
	if site == "road":
		return 0.3
	if site != "":
		return ROAD_BLOCK
	if _first_whole(st) and _over_first(st, c):
		return ROAD_BLOCK
	if not Lairs.at_chunk(st, c).is_empty():
		return ROAD_BLOCK
	# World generation 8: roads go round a landmark.
	if not Landmarks.at_chunk(st, c).is_empty():
		return ROAD_BLOCK
	var mid := Vector2(c * MapStream.CHUNK) + Vector2.ONE * (MapStream.CHUNK * 0.5)
	var sv := sea_value(st, mid)
	if sv < SEA_LEVEL - 0.03:
		return 40.0
	var cost := float(ROAD_BIOME_COST.get(biome_at(st, mid), 1.5))
	if sv < BEACH_TOP + 0.02:
		cost = maxf(cost, 1.0) * 1.4
	elif _noises(_lseed(st))[3].get_noise_2d(mid.x, mid.y) + WorldSpec.lake_add(st, mid) > 0.42:
		cost += 5.0
	if WorldSpec.rim_at(st, Vector2i(mid)):
		return ROAD_BLOCK   # armory chat 18: past a finite world's edge
	return cost

## Whether the first map was generated whole (a classic start), not from chunks: roads keep off it.
static func _first_whole(st: Dictionary) -> bool:
	var f = st.get("first", [0, 0])
	return f is Array and f.size() >= 2 and int(f[0]) > 0 and int(f[1]) > 0

## Whether a road may cut the corner of chunk c on a slant (not a lair, a set piece or a town, whose ground the
## road would clip without being drawn there).
static func _corner_free(st: Dictionary, c: Vector2i) -> bool:
	return road_cost(st, c) < ROAD_BLOCK and not _road_straight(st, c)

## Whether a road must come into chunk c square on, not on the slant (a town's streets, the ambush road).
static func _road_straight(st: Dictionary, c: Vector2i) -> bool:
	return town_of(st, c) != NO_TOWN or site_of(st, c) == "road"

## Where a road through chunk c bends: its middle (`exact`: by a town, so the road runs on along the streets),
## else a seeded spot up to 4 squares off it, the same for every road through the chunk.
static func _waypoint(st: Dictionary, c: Vector2i, exact: bool) -> Vector2:
	var p := Vector2(c * MapStream.CHUNK) + Vector2.ONE * (MapStream.CHUNK * 0.5)
	if exact:
		return p
	var hsh := absi(hash([_seed(st), c.x, c.y, "waypt"]))
	return p + Vector2(float(hsh % 9 - 4), float((hsh >> 8) % 9 - 4))

## Work out road e's way (once): A* over chunks from town a to town b, then a line through each chunk's waypoint,
## smoothed. Sets e.nodes (chunks, from a's edge to b's), e.way (their waypoints), e.pts (the smoothed middle line,
## world squares), e.amp (how far the road may bend at each point: none by a town), e.cum (road length up to each
## point); e.pts stays empty when no way was found.
static func _edge_path(st: Dictionary, e: Dictionary) -> void:
	if e.has("pts"):
		return
	e.pts = PackedVector2Array()
	var box: Rect2i = e.box
	var bw := box.size.x
	var n := bw * box.size.y
	var gs := PackedFloat32Array()
	gs.resize(n)
	gs.fill(INF)
	var par := PackedInt32Array()
	par.resize(n)
	par.fill(-1)
	var shut := PackedByteArray()
	shut.resize(n)
	var a_rect := Rect2i(e.a, Vector2i(2, 2))
	var goal := Rect2i(e.b, Vector2i(2, 2))
	var gc := Vector2(e.b) + Vector2.ONE
	var heap: Array = []
	var seq := 0
	for dy in 2:
		for dx in 2:
			var c: Vector2i = e.a + Vector2i(dx, dy)
			var i0 := (c.y - box.position.y) * bw + c.x - box.position.x
			gs[i0] = 0.0
			_hpush(heap, [Vector2(c).distance_to(gc) * 0.6, seq, i0])
			seq += 1
	var found := -1
	while not heap.is_empty():
		var top: Array = _hpop(heap)
		var i: int = top[2]
		if shut[i]:
			continue
		shut[i] = 1
		var c := box.position + Vector2i(i % bw, i / bw)
		if goal.has_point(c):
			found = i
			break
		var ca := road_cost(st, c)
		var sa := _road_straight(st, c)
		for d in _D8:
			var nb: Vector2i = c + d
			if not box.has_point(nb):
				continue
			var j := (nb.y - box.position.y) * bw + nb.x - box.position.x
			if shut[j]:
				continue
			var cb := road_cost(st, nb)
			if cb >= ROAD_BLOCK:
				continue
			var diag: bool = d.x != 0 and d.y != 0
			if diag and (sa or _road_straight(st, nb) or not _corner_free(st, c + Vector2i(d.x, 0)) or not _corner_free(st, c + Vector2i(0, d.y))):
				continue
			var ng: float = gs[i] + (ca + cb) * 0.5 * (1.41421 if diag else 1.0)
			if ng < gs[j]:
				gs[j] = ng
				par[j] = i
				_hpush(heap, [ng + Vector2(nb).distance_to(gc) * 0.6, seq, j])
				seq += 1
	if found < 0:
		return
	var nodes: Array = []
	var cur := found
	while cur >= 0:
		nodes.append(box.position + Vector2i(cur % bw, cur / bw))
		cur = par[cur]
	nodes.reverse()
	# From the last of town a's chunks to the first of town b's.
	while nodes.size() > 2 and a_rect.has_point(nodes[1]):
		nodes.pop_front()
	while nodes.size() > 2 and goal.has_point(nodes[nodes.size() - 2]):
		nodes.pop_back()
	var way := PackedVector2Array()
	for k in nodes.size():
		var c: Vector2i = nodes[k]
		var exact := _road_straight(st, c) or (k > 0 and _road_straight(st, nodes[k - 1])) or (k + 1 < nodes.size() and _road_straight(st, nodes[k + 1]))
		way.append(_waypoint(st, c, exact))
	var pts := _chaikin(_chaikin(way))
	var straight: Array = []
	for c in nodes:
		if _road_straight(st, c):
			straight.append(Rect2(Vector2(c * MapStream.CHUNK), Vector2.ONE * MapStream.CHUNK))
	var amp := PackedFloat32Array()
	var cum := PackedFloat32Array()
	var run := 0.0
	for k in pts.size():
		var p := pts[k]
		var dmin := INF
		for r in straight:
			dmin = minf(dmin, _rect_dist(r, p))
		amp.append(clampf((dmin - 3.0) / 15.0, 0.0, 1.0) * ROAD_BEND)
		if k > 0:
			run += pts[k - 1].distance_to(p)
		cum.append(run)
	e.nodes = nodes
	e.way = way
	e.amp = amp
	e.cum = cum
	e.pts = pts

static func _rect_dist(r: Rect2, p: Vector2) -> float:
	return Vector2(maxf(maxf(r.position.x - p.x, p.x - r.end.x), 0.0), maxf(maxf(r.position.y - p.y, p.y - r.end.y), 0.0)).length()

## Chaikin's corner cutting, the end points kept.
static func _chaikin(p: PackedVector2Array) -> PackedVector2Array:
	if p.size() < 3:
		return p
	var out := PackedVector2Array([p[0]])
	for i in p.size() - 1:
		out.append(p[i].lerp(p[i + 1], 0.25))
		out.append(p[i].lerp(p[i + 1], 0.75))
	out.append(p[p.size() - 1])
	return out

static func _hless(a: Array, b: Array) -> bool:
	return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1])

static func _hpush(h: Array, x: Array) -> void:
	h.append(x)
	var i := h.size() - 1
	while i > 0:
		var p := (i - 1) / 2
		if not _hless(h[i], h[p]):
			break
		var t = h[i]
		h[i] = h[p]
		h[p] = t
		i = p

static func _hpop(h: Array) -> Array:
	var top: Array = h[0]
	var last = h.pop_back()
	if not h.is_empty():
		h[0] = last
		var i := 0
		while true:
			var l := i * 2 + 1
			if l >= h.size():
				break
			var m := l
			if l + 1 < h.size() and _hless(h[l + 1], h[l]):
				m = l + 1
			if not _hless(h[m], h[i]):
				break
			var t = h[i]
			h[i] = h[m]
			h[m] = t
			i = m
	return top

## The point road e reaches `s` squares along it, and which way it runs there: [point, unit direction].
static func _road_at(e: Dictionary, s: float) -> Array:
	var pts: PackedVector2Array = e.pts
	var cum: PackedFloat32Array = e.cum
	for k in range(1, pts.size()):
		if cum[k] >= s or k == pts.size() - 1:
			var seg := cum[k] - cum[k - 1]
			var t := clampf((s - cum[k - 1]) / seg, 0.0, 1.0) if seg > 0.0 else 0.0
			return [pts[k - 1].lerp(pts[k], t), (pts[k] - pts[k - 1]).normalized()]
	return [pts[0], Vector2.RIGHT]

## The point of road e's middle line nearest p: [index of the nearest point, its distance along the road].
static func _road_nearest(e: Dictionary, p: Vector2) -> Array:
	var pts: PackedVector2Array = e.pts
	var best := 0
	var bd := INF
	for k in pts.size():
		var d := pts[k].distance_squared_to(p)
		if d < bd:
			bd = d
			best = k
	return [best, float((e.cum as PackedFloat32Array)[best])]

## The towns road e reaches from `s` squares along it, going toward town b (`forward`) or town a: [[town chunk,
## squares of road to it]], nearest first. Towns the road passes through count.
static func _towns_ahead(st: Dictionary, e: Dictionary, s: float, forward: bool) -> Array:
	var out: Array = []
	var seen := {}
	var nodes: Array = e.nodes
	var order: Array = range(nodes.size()) if forward else range(nodes.size() - 1, -1, -1)
	for k in order:
		var t := town_of(st, nodes[k])
		if t == NO_TOWN or seen.has(t):
			continue
		seen[t] = true
		var at: float = _road_nearest(e, _town_centre(st, t))[1]
		var ahead := (at - s) if forward else (s - at)
		if ahead > 30.0:
			out.append([t, ahead])
	return out

## "The road from Thornby to Ashford"; a painted road with an end out in the wilds: "The road to Thornby", "A road
## through the wilds" (armory chat 21).
static func road_title(st: Dictionary, e: Dictionary) -> String:
	var ends: Array = [e.a, e.b].filter(func(t): return t != NO_TOWN)
	if ends.size() == 2:
		return "The road from %s to %s" % [town_name(st, e.a), town_name(st, e.b)]
	if ends.size() == 1:
		return "The road to %s" % town_name(st, ends[0])
	return "A road through the wilds"

## "2 miles", "1½ miles", "1,500 ft": a road distance (squares) as a signpost gives it.
static func road_distance_text(squares: float) -> String:
	var feet := squares * 5.0
	if feet < 5280.0:
		return "%s ft" % Inventory._thousands(maxi(50, int(round(feet / 50.0)) * 50))
	var half := int(round(feet / 2640.0))
	return "%d%s mile%s" % [half / 2, "½" if half % 2 == 1 else "", "" if half == 2 else "s"]

## One line of a signpost: "Thornby, 2 miles east". `from`: where the sign stands.
static func _sign_line(st: Dictionary, t: Vector2i, squares: float, from: Vector2) -> String:
	return "%s, %s %s" % [town_name(st, t), road_distance_text(squares), _compass(_town_centre(st, t) - from)]

## Merge [[town, squares]] lists into sign lines, each town once at its shortest distance, nearest first.
static func _sign_text(st: Dictionary, picks: Array, from: Vector2) -> PackedStringArray:
	var best := {}
	for pk in picks:
		if not best.has(pk[0]) or float(pk[1]) < float(best[pk[0]]):
			best[pk[0]] = float(pk[1])
	var ts: Array = best.keys()
	ts.sort_custom(func(a, b): return best[a] < best[b] or (best[a] == best[b] and _vless(a, b)))
	var out := PackedStringArray()
	for t in ts.slice(0, 6):
		out.append(_sign_line(st, t, best[t], from))
	return out

## Signposts that stand in chunk ck: [{"k": "signpost", "cands": [world cells, best first, all in ck], "lines":
## PackedStringArray, "at": world point of the road beside it}]. One where each road leaves a town (naming the
## towns down that road) and one at each junction (where roads through one chunk go three or more ways).
static func road_posts(st: Dictionary, ck: Vector2i) -> Array:
	var roads := roads_near(st, ck)
	if roads.is_empty():
		return []
	var by_cell := {}
	var order: Array = []
	var add := func(cands: Array, picks: Array, at: Vector2) -> void:
		cands = cands.filter(func(q): return _chunk_of(Vector2(q)) == ck)
		if cands.is_empty() or picks.is_empty():
			return
		var key: Vector2i = cands[0]
		if not by_cell.has(key):
			by_cell[key] = {"k": "signpost", "cands": cands, "picks": [], "at": at}
			order.append(key)
		by_cell[key].picks.append_array(picks)
	for e in roads:
		var pts: PackedVector2Array = e.pts
		var cum: PackedFloat32Array = e.cum
		# Where it leaves each of its towns.
		for end in 2:
			var town: Vector2i = e.a if end == 0 else e.b
			if town == NO_TOWN:
				continue   # (armory chat 21: a painted road's end out in the wilds)
			var trect := Rect2(Vector2(town * MapStream.CHUNK), Vector2.ONE * (2 * MapStream.CHUNK)).grow(2.0)
			var idx := -1
			var ks: Array = range(pts.size()) if end == 0 else range(pts.size() - 1, -1, -1)
			for k in ks:
				if not trect.has_point(pts[k]):
					idx = k
					break
			if idx < 0:
				continue
			var anchor: Vector2 = pts[idx]
			if _chunk_of(anchor).distance_squared_to(ck) > 2:
				continue
			var nxt := clampi(idx + (1 if end == 0 else -1), 0, pts.size() - 1)
			var dir := (pts[nxt] - anchor).normalized() if nxt != idx else Vector2.RIGHT
			add.call(_post_cands(anchor, dir), _towns_ahead(st, e, float(cum[idx]), end == 0), anchor)
	# A junction: roads through this chunk go three or more ways (the first road through it places the sign).
	if not _road_straight(st, ck):
		var ways := {}
		var picks: Array = []
		var first := {}
		var wp := Vector2.ZERO
		for o in roads:
			var on: Array = o.nodes
			var k1: int = on.find(ck)
			if k1 <= 0 or k1 >= on.size() - 1:
				continue
			if first.is_empty():
				first = o
				wp = (o.way as PackedVector2Array)[k1]
			ways[on[k1 - 1]] = true
			ways[on[k1 + 1]] = true
			var s: float = _road_nearest(o, wp)[1]
			picks.append_array(_towns_ahead(st, o, s, true))
			picks.append_array(_towns_ahead(st, o, s, false))
		if ways.size() >= 3:
			var fp: PackedVector2Array = first.pts
			var near_k: int = _road_nearest(first, wp)[0]
			add.call(_post_cands(wp, (fp[mini(near_k + 1, fp.size() - 1)] - fp[maxi(near_k - 1, 0)]).normalized()), picks, wp)
	var out: Array = []
	for key in order:
		var p: Dictionary = by_cell[key]
		p.lines = _sign_text(st, p.picks, Vector2(key))
		p.erase("picks")
		out.append(p)
	return out

## Cells beside the road at `at` (running along `dir`) where a post could stand, best first.
static func _post_cands(at: Vector2, dir: Vector2) -> Array:
	if dir == Vector2.ZERO:
		dir = Vector2.RIGHT
	var perp := Vector2(-dir.y, dir.x)
	var out: Array = []
	for off in [2.8, -2.8, 3.6, -3.6]:
		for along in [0.0, 1.5, -1.5, 3.0]:
			var q := Vector2i((at + perp * float(off) + dir * float(along)).floor())
			if not q in out:
				out.append(q)
	return out

## Where road e's waystations would stand, before any give way to another road's: [[squares along, point,
## direction]]: one for about every WAY_EVERY squares of road (a road of 3 regions or more has one at its middle),
## evenly spaced, none within WAY_GAP of a town on it.
static func _ways_raw(st: Dictionary, e: Dictionary) -> Array:
	if e.has("ways"):
		return e.ways
	var out: Array = []
	var cum: PackedFloat32Array = e.cum
	var total := float(cum[cum.size() - 1]) if cum.size() > 0 else 0.0
	var towns: Array = []
	for c in e.nodes:
		var t := town_of(st, c)
		if t != NO_TOWN and not t in towns:
			towns.append(t)
	var k := int((total + 80.0) / WAY_EVERY)
	var way: PackedVector2Array = e.way
	for i in range(1, k + 1):
		var s := total * i / float(k + 1)
		var at := _road_at(e, s)
		# At the waypoint of the chunk it falls in, so there is room beside the road for an inn.
		var best := -1
		var bd := INF
		for j in way.size():
			if not _road_straight(st, e.nodes[j]) and way[j].distance_to(at[0]) < bd:
				bd = way[j].distance_to(at[0])
				best = j
		if best >= 0 and bd < MapStream.CHUNK:
			s = float(_road_nearest(e, way[best])[1])
			at = _road_at(e, s)
		var p: Vector2 = at[0]
		if towns.all(func(t): return _town_centre(st, t).distance_to(p) >= WAY_GAP):
			out.append([s, p, at[1]])
	e.ways = out
	return out

## The waystation in chunk ck, or {}: {"kind": "inn" or "shrine", "at": the road's middle beside it, "dir": which
## way the road runs, "road": the road, "s": squares along it}. A road's waystation gives way to one on a road
## that sorts before it within WAY_GAP squares, so roads that run together share them.
static func road_way(st: Dictionary, ck: Vector2i) -> Dictionary:
	if _below(st):
		return {}   # no roadside inns in the tunnels below
	if not roads_on(st) or town_of(st, ck) != NO_TOWN or site_of(st, ck) != "" or not Lairs.at_chunk(st, ck).is_empty():
		return {}
	if not PlacePaint.site(st, ck).is_empty():
		return {}   # (armory chat 21: a painted site has this chunk)
	var pw := PlacePaint.way(st, ck)
	if not pw.is_empty():
		# Armory chat 21: a roadside inn or milestone shrine the DM placed, beside the nearest road through the chunk.
		var best := {}
		var bd := INF
		var inner := Rect2(Vector2(ck * MapStream.CHUNK), Vector2.ONE * MapStream.CHUNK).grow(-3.0)
		for e in roads_near(st, ck):
			for q in (e.pts as PackedVector2Array):
				# (the road's own points inside the chunk, nearest the click, off its very edge)
				if not inner.has_point(q) or q.distance_to(Vector2(pw.w)) >= bd:
					continue
				var ns: Array = _road_nearest(e, q)
				var at: Array = _road_at(e, float(ns[1]))
				bd = q.distance_to(Vector2(pw.w))
				best = {"kind": "inn" if str(pw.kind) == "way_inn" else "shrine", "at": at[0], "dir": at[1], "road": e, "s": float(ns[1]), "painted": str(pw.id)}
		return best
	for e in roads_near(st, ck):
		for wr in _ways_raw(st, e):
			var p: Vector2 = wr[1]
			if _chunk_of(p) != ck or sea_value(st, p) < BEACH_TOP:
				continue
			var lost := false
			var rp := _region_of(_chunk_of(p))
			for dy in range(-2, 3):
				for dx in range(-2, 3):
					for o in roads_near_region(st, rp + Vector2i(dx, dy)):
						if lost or str(o.key) >= str(e.key):
							continue
						_edge_path(st, o)
						if (o.pts as PackedVector2Array).is_empty():
							continue
						for orr in _ways_raw(st, o):
							if (orr[1] as Vector2).distance_to(p) < WAY_GAP:
								lost = true
			if lost:
				continue
			var hsh := absi(hash([_seed(st), ck.x, ck.y, "waystation"]))
			return {"kind": "inn" if hsh % 2 == 0 else "shrine", "at": p, "dir": wr[2], "road": e, "s": float(wr[0])}
	return {}

## The road whose middle runs within `reach` squares of world point p, or {}.
static func road_at(st: Dictionary, p: Vector2, reach := 3.5) -> Dictionary:
	var best := {}
	var bd := reach
	for e in roads_near(st, _chunk_of(p)):
		var pts: PackedVector2Array = e.pts
		for k in pts.size() - 1:
			var d := p.distance_to(Geometry2D.get_closest_point_to_segment(p, pts[k], pts[k + 1]))
			if d < bd:
				bd = d
				best = e
	return best

# ================================================================ travelling by road (F11)

## From a town, or beside a signpost or milestone, the party can take the road to any town it has been to
## (st.visited, kept as the party enters towns). The way is the shortest run of roads between them (through other
## towns on the way), and the clock moves on by the walking time at the PHB's normal pace (3 miles an hour). Every
## TRAVEL_CHECK hours on the road there is a 1 in TRAVEL_DIE chance of trouble: the trip stops at that point of the
## road, with a band that fits the place right there and the fight starting. A trip is refused mid-fight, during a
## rest, and when a raid or season boss falls due before it would end (GameCalendar.due_within). Works on any map
## with roads (world generation 3 on); the Session request is "road_travel".
const TRAVEL_MPH := 3.0
const TRAVEL_CHECK := 4.0
const TRAVEL_DIE := 6
const TRAVEL_SIGN := 2          # squares from a signpost or milestone the party may set off from
const TRAVEL_MAX_TOWNS := 400   # towns the route search may look at

## Note that the party has been to town t (for road travel).
static func visit(st: Dictionary, t: Vector2i) -> void:
	var k := "%d,%d" % [t.x, t.y]
	if not st.get("visited", null) is Array:
		st.visited = []
	if not k in st.visited:
		st.visited.append(k)
		if st.visited.size() > 200:
			st.visited = st.visited.slice(-200)

static func visited(st: Dictionary) -> Array:
	var out: Array = []
	for k in st.get("visited", []):
		var p := str(k).split(",")
		if p.size() == 2:
			out.append(Vector2i(int(p[0]), int(p[1])))
	return out

## Where creature c may set off by road from: {"town": chunk} in a town, {"edge": road, "s": squares along it}
## beside a signpost or milestone; {"why": reason} when it can't.
static func travel_origin(s: Dictionary, c: Dictionary) -> Dictionary:
	var st: Dictionary = s.get("stream", {})
	if not on(s) or not roads_on(st):
		return {"why": "Roads only run on Adventure maps."}
	if c.is_empty() or not c.get("pos", null) is Vector2i:
		return {"why": "Pick someone on the map."}
	var wp := Vector2(c.pos.x + int(st.ox), c.pos.y + int(st.oy))
	var t := town_of(st, _chunk_of(wp))
	if t != NO_TOWN:
		return {"town": t}
	for o in MapObjects.list(s):
		if str(o.get("k", "")) in ["signpost", "waymark"] and o.get("pos", null) is Vector2i:
			var d: Vector2i = o.pos - c.pos
			if maxi(absi(d.x), absi(d.y)) <= TRAVEL_SIGN:
				var e := road_at(st, Vector2(o.pos.x + int(st.ox), o.pos.y + int(st.oy)), 6.0)
				if not e.is_empty():
					return {"edge": e, "s": float(_road_nearest(e, wp)[1])}
	return {"why": "Set off from a town, or from beside a signpost or milestone on a road."}

## The length of road e (squares).
static func _road_len(e: Dictionary) -> float:
	var cum: PackedFloat32Array = e.get("cum", PackedFloat32Array())
	return float(cum[cum.size() - 1]) if cum.size() > 0 else 0.0

## Every visited town the party can reach by road from `origin` (travel_origin), nearest first:
## [{"town", "key", "name", "dist" (squares), "hours", "legs": [{"e", "from_s", "to_s"}]}].
static func travel_options(st: Dictionary, origin: Dictionary) -> Array:
	var out: Array = []
	if not origin.has("town") and not origin.has("edge"):
		return out
	var goals := {}
	for t in visited(st):
		goals[t] = true
	# Dijkstra over towns; a start on a road begins at both its towns.
	var dist := {}
	var prev := {}   # town -> [previous town or null, road, from_s, to_s]
	var open: Array = []
	if origin.has("town"):
		dist[origin.town] = 0.0
		prev[origin.town] = [null, {}, 0.0, 0.0]
		open.append(origin.town)
	else:
		var e: Dictionary = origin.edge
		var sp: float = origin.s
		for end in [[e.a, sp, 0.0], [e.b, _road_len(e) - sp, _road_len(e)]]:
			var tt: Vector2i = end[0]
			if tt == NO_TOWN:
				continue   # (armory chat 21: a painted road's end out in the wilds)
			if not dist.has(tt) or float(end[1]) < float(dist[tt]):
				dist[tt] = float(end[1])
				prev[tt] = [null, e, sp, float(end[2])]
				open.append(tt)
	var done := {}
	var looked := 0
	while not open.is_empty() and looked < TRAVEL_MAX_TOWNS:
		var bi := 0
		for i in open.size():
			if float(dist[open[i]]) < float(dist[open[bi]]):
				bi = i
		var t: Vector2i = open[bi]
		open.remove_at(bi)
		if done.has(t):
			continue
		done[t] = true
		looked += 1
		var links: Array = town_links(st, t).duplicate()
		# Roads are two-way: towns that build their road to t count too.
		var rt := _region_of(t)
		for t2 in towns_in(st, rt - Vector2i.ONE * LINK_REGIONS, rt + Vector2i.ONE * LINK_REGIONS):
			if t2 != t and not t2 in links and t in town_links(st, t2):
				links.append(t2)
		for o in links:
			var e := _edge(st, t, o)
			_edge_path(st, e)
			if (e.pts as PackedVector2Array).is_empty():
				continue
			var nd := float(dist[t]) + _road_len(e)
			if not dist.has(o) or nd < float(dist[o]) - 0.01:
				dist[o] = nd
				var fwd: bool = e.a == t
				prev[o] = [t, e, 0.0 if fwd else _road_len(e), _road_len(e) if fwd else 0.0]
				open.append(o)
	for t in dist:
		if not goals.has(t) or (origin.has("town") and t == origin.town):
			continue
		var legs: Array = []
		var cur: Vector2i = t
		while prev.has(cur):
			var pv: Array = prev[cur]
			if not (pv[1] as Dictionary).is_empty():
				legs.push_front({"e": pv[1], "from_s": float(pv[2]), "to_s": float(pv[3])})
			if pv[0] == null:
				break
			cur = pv[0]
		var d := float(dist[t])
		out.append({"town": t, "key": "%d,%d" % [t.x, t.y], "name": town_name(st, t), "dist": d, "hours": travel_hours(d), "legs": legs})
	out.sort_custom(func(a, b): return float(a.dist) < float(b.dist))
	return out

## Hours to walk `squares` of road at the normal pace.
static func travel_hours(squares: float) -> float:
	return squares * 5.0 / 5280.0 / TRAVEL_MPH

## The world point `d` squares along a route's legs (travel_options), and the road there.
static func travel_point(route: Dictionary, d: float) -> Dictionary:
	var left := d
	var last := {}
	for leg in route.legs:
		var e: Dictionary = leg.e
		var a := float(leg.from_s)
		var b := float(leg.to_s)
		var span := absf(b - a)
		last = {"e": e, "s": b}
		if left <= span:
			last.s = a + (left if b >= a else -left)
			break
		left -= span
	if last.is_empty():
		return {}
	return {"at": _road_point(last.e, float(last.s)), "e": last.e}

## The point `s` squares along road e (world squares).
static func _road_point(e: Dictionary, sp: float) -> Vector2:
	var pts: PackedVector2Array = e.pts
	var cum: PackedFloat32Array = e.cum
	if pts.is_empty():
		return Vector2.ZERO
	for k in pts.size() - 1:
		if float(cum[k + 1]) >= sp:
			var f := clampf((sp - float(cum[k])) / maxf(0.001, float(cum[k + 1]) - float(cum[k])), 0.0, 1.0)
			return pts[k].lerp(pts[k + 1], f)
	return pts[pts.size() - 1]

## "12 miles, about 4 hours" for a route.
static func travel_text(route: Dictionary) -> String:
	var miles := float(route.dist) * 5.0 / 5280.0
	var hrs := float(route.hours)
	var mt := ("%.1f miles" % miles) if miles < 10.0 else ("%d miles" % int(round(miles)))
	var mins := int(round(hrs * 60.0 / 5.0)) * 5
	var ht := ("a few minutes" if mins < 5 else "about %d min" % mins) if hrs < 1.0 else (("about %d hours" % int(round(hrs))) if hrs < 24.0 else
		"about %d days %d hours" % [int(hrs / 24.0), int(round(fmod(hrs, 24.0)))])
	return "%s, %s on foot" % [mt, ht]

## When on the trip trouble comes (hours from setting out), or -1.0 for a quiet trip: a 1-in-TRAVEL_DIE roll for
## every TRAVEL_CHECK hours (the last, shorter stretch at its share of the chance).
static func travel_trouble(hours: float, rng: RandomNumberGenerator) -> float:
	var t := 0.0
	while t < hours:
		var span := minf(TRAVEL_CHECK, hours - t)
		if rng.randf() < (1.0 / TRAVEL_DIE) * span / TRAVEL_CHECK:
			return t + rng.randf() * span
		t += span
	return -1.0

# ================================================================ the lie of the land: woods, ridges, height, caves, danger

## From world generation 4 the shape of the land is worked out from world coordinates, so it runs across chunks:
## - Woods and clearings: a tree-density field (woods_at) thins the trees to meadows here and packs them into
##   groves there; each chunk's own scatter of pools, rough ground and lone trees is about half what it was.
##   In the badlands the dense patches are boulder fields.
## - Ridges: lines of cliff 2 to 4 squares thick (where a ridged noise field crosses zero), in mountains and
##   mountain tarns, and here and there in the badlands. Every stretch of ridge in a chunk has a pass (a gap
##   about 5 squares wide) near its middle, so passes come every 15 to 30 squares; a road cuts its own wide pass,
##   and rivers and the sea cut through. Scree (difficult ground) lies at the foot of the cliffs.
## - Height: height_at gives every square a height in 5 ft steps (HEIGHT_SCALE from the land's height field, plus
##   15 to 30 ft on a ridge). The plain ground never rises 10 ft from one square to the next, so cliffs (ridge
##   squares) stand exactly where the height jumps 10 ft or more. The 2D map shades slopes and draws cliff
##   edges from it; no rule reads it yet (a 3D view can build its terrain from it).
## - Caves: the openings between two cave chunks are seeded by the edge they share (cave_ports), so neighbours
##   still meet but the tunnels don't all run to the edges' midpoints.
## - Danger: the ring (+1 per DANGER_STEP from home, ring_danger) is shaped by the land (danger_mod): -1 on a
##   road, -1 within 2 chunks of a town (-2 of a city), +1 in mountains, swamps, barrow-lands and caves, +1 in a
##   region holding a lair, +1 in the deep wilds (more than 3 regions from any road); within 2 of the ring,
##   never below 1, and nothing raises it in the first ring around where the party set out. Lairs are placed
##   and graded by the ring alone, and town shops keep the ring's tiers.
## Kinds, for a 3D view: ridge squares are WALL cells (a cliff, the chunk's rock) with a height; scree is
## DIFFICULT ground at a cliff's foot. Nothing new is stored: it all comes from the seed.
const LANDFORM_GEN := 4
const HEIGHT_SCALE := 100.0   # feet per unit of the height field (about -100 to +100 ft)
const RIDGE_BIOMES := {"mountain": 1.0, "tarns": 1.0, "badlands": 0.35}   # how much of each land may carry ridges
const RIDGE_GRAD := 0.006     # the ridge field must change at least this fast per square (no blobs on flat ground)
const PASS_R := 2.6           # squares a pass opens around its middle
const ROAD_CLEAR := 6.5       # squares about a road's middle kept free of ridges (its pass)
const RIDGE_MIN := 12         # a stretch of ridge smaller than this (in squares) gets no pass of its own
const ROUGH_BIOMES := ["mountain", "tarns", "swamp", "graveyard", "cave"]
const DEEP_WILDS := 240.0     # squares (3 regions) from the nearest road to count as the deep wilds
const DANGER_SPAN := 2        # the land moves danger at most this far from the ring

static var _form_cache := {}
static var _form_worlds := {}

## Whether this map's land has the shapes above (an Adventure map of world generation 4 or later).
static func landforms_on(st: Dictionary) -> bool:
	return bool(st.get("adv", false)) and gen(st) >= LANDFORM_GEN and not _below(st)

## The landform noise fields of world seed `wseed`: [woods, ridge, rise, badlands ridge mask].
static func _forms(wseed: int) -> Array:
	if _form_cache.has(wseed):
		return _form_cache[wseed]
	var mk := func(salt: String, freq: float, octaves: int) -> FastNoiseLite:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.seed = hash([wseed, salt, "form"]) & 0x7fffffff
		n.frequency = freq
		n.fractal_type = FastNoiseLite.FRACTAL_FBM if octaves > 1 else FastNoiseLite.FRACTAL_NONE
		n.fractal_octaves = maxi(1, octaves)
		return n
	var out := [mk.call("woods", 0.022, 2), mk.call("ridge", 0.011, 2), mk.call("rise", 0.03, 1), mk.call("rmask", 0.006, 1)]
	out[1].fractal_gain = 0.3
	if _form_cache.size() > 16:
		_form_cache.clear()
	_form_cache[wseed] = out
	return out

## This world's landform caches.
static func _forms_of(st: Dictionary) -> Dictionary:
	var key := hash([_seed(st), st.get("home", null), st.get("first", null), st.get("start", null), gen(st), _base(st)])
	if not _form_worlds.has(key):
		if _form_worlds.size() > 4:
			_form_worlds.clear()
		_form_worlds[key] = {"raw": {}, "pass": {}, "mask": {}, "h": {}, "mod": {}, "deep": {}, "biome5": {}}
	return _form_worlds[key]

static func _trim_cache(d: Dictionary, n: int) -> void:
	if d.size() > n:
		d.clear()

## How thick the trees grow at world point p, 0 (a clearing) to 1 (a grove).
static func woods_at(st: Dictionary, p: Vector2) -> float:
	return clampf(0.5 + _forms(_lseed(st))[0].get_noise_2d(p.x, p.y) * 1.25 + WorldSpec.woods_add(st, p), 0.0, 1.0)

# ---------------------------------------------------------------- ridges and passes

## The biome of the 5 × 5-square block holding world cell (wx, wy), from its middle (the same in every chunk).
static func _biome5(st: Dictionary, wx: int, wy: int) -> String:
	var b := Vector2i(floori(wx / 5.0), floori(wy / 5.0))
	var c: Dictionary = _forms_of(st).biome5
	if c.has(b):
		return c[b]
	var v := biome_at(st, Vector2(b * 5) + Vector2(2.5, 2.5))
	_trim_cache(c, 65536)
	c[b] = v
	return v

## Whether ridges may stand anywhere in chunk ck: open country (no town, start set piece, lair, roadside inn or
## the first map), from world generation 4.
static func _ridge_chunk_ok(st: Dictionary, ck: Vector2i) -> bool:
	if not landforms_on(st):
		return false
	var kind := chunk_terrain(st, ck)
	if kind == "town" or kind == "underdark":
		return false
	# World generation 8: a landmark's ground is its own.
	if not Landmarks.at_chunk(st, ck).is_empty():
		return false
	var land := land_terrain(st, ck)
	if str(terrain_info(land).get("layout", "")) != "outdoor":
		return false
	if site_of(st, ck) != "" or _over_first(st, ck) or not Lairs.at_chunk(st, ck).is_empty():
		return false
	if Vector2(ck * MapStream.CHUNK + Vector2i.ONE * (MapStream.CHUNK / 2)).distance_to(_home(st)) < HOME_DRY:
		return false
	return road_way(st, ck).is_empty()

## Whether the ridge field alone puts a cliff at world cell (wx, wy) (passes, roads and water aside).
static func _ridge_raw_at(st: Dictionary, f: Array, wx: int, wy: int) -> bool:
	var share := float(RIDGE_BIOMES.get(_biome5(st, wx, wy), 0.0))
	if share <= 0.0:
		return false
	var p := Vector2(wx + 0.5, wy + 0.5)
	if share < 1.0 and f[3].get_noise_2d(p.x, p.y) * 0.5 + 0.5 > share:
		return false
	var rn: FastNoiseLite = f[1]
	var n := rn.get_noise_2d(p.x, p.y)
	if absf(n) > 0.08:
		return false   # nowhere near a ridge line
	var gx := (rn.get_noise_2d(p.x + 0.5, p.y) - rn.get_noise_2d(p.x - 0.5, p.y))
	var gy := (rn.get_noise_2d(p.x, p.y + 0.5) - rn.get_noise_2d(p.x, p.y - 0.5))
	var g := Vector2(gx, gy).length()
	if g < RIDGE_GRAD:
		return false
	# Distance to the line, against a half-thickness of 1.2 to 2.2 squares.
	return absf(n) / g < 1.2 + (f[2].get_noise_2d(p.x, p.y) * 0.5 + 0.5)

## The squares of chunk ck the ridge field makes cliffs, before passes are cut (CHUNK × CHUNK bytes; empty when
## none): no cliff over water, a beach or near a road.
static func _ridge_raw(st: Dictionary, ck: Vector2i) -> PackedByteArray:
	var w := _forms_of(st)
	if w.raw.has(ck):
		return w.raw[ck]
	var out := PackedByteArray()
	if _ridge_chunk_ok(st, ck):
		var f := _forms(_lseed(st))
		var C := MapStream.CHUNK
		var o := ck * C
		var dry := []
		var roads := []
		var any := false
		for y in C:
			for x in C:
				if not _ridge_raw_at(st, f, o.x + x, o.y + y):
					continue
				if not any:
					any = true
					out.resize(C * C)
					dry = dry_rects(st, ck)
					roads = roads_near(st, ck)
				if water_kind(st, o.x + x, o.y + y, dry) != W_LAND:
					continue
				var p := Vector2(o.x + x + 0.5, o.y + y + 0.5)
				var near_road := false
				for e in roads:
					var pts: PackedVector2Array = e.pts
					for k in pts.size() - 1:
						if p.distance_squared_to(Geometry2D.get_closest_point_to_segment(p, pts[k], pts[k + 1])) < ROAD_CLEAR * ROAD_CLEAR:
							near_road = true
							break
					if near_road:
						break
				if not near_road:
					out[y * C + x] = 1
		if any and out.count(1) == 0:
			out = PackedByteArray()
	_trim_cache(w.raw, 8192)
	w.raw[ck] = out
	return out

## The middles of the passes through chunk ck's ridges (world points): one for each stretch of ridge in the chunk
## (8-connected, at least RIDGE_MIN squares), two for a long one, near the middle of its length.
static func ridge_passes(st: Dictionary, ck: Vector2i) -> Array:
	var w := _forms_of(st)
	if w.pass.has(ck):
		return w.pass[ck]
	var out: Array = []
	var raw := _ridge_raw(st, ck)
	if not raw.is_empty():
		var C := MapStream.CHUNK
		var seen := PackedByteArray()
		seen.resize(C * C)
		for i in C * C:
			if raw[i] == 0 or seen[i]:
				continue
			var comp: Array = []
			var todo: Array = [i]
			seen[i] = 1
			while not todo.is_empty():
				var j: int = todo.pop_back()
				comp.append(Vector2i(j % C, j / C))
				for dy in range(-1, 2):
					for dx in range(-1, 2):
						var q := Vector2i(j % C + dx, j / C + dy)
						if q.x < 0 or q.y < 0 or q.x >= C or q.y >= C:
							continue
						var qi := q.y * C + q.x
						if raw[qi] and not seen[qi]:
							seen[qi] = 1
							todo.append(qi)
			if comp.size() < RIDGE_MIN:
				continue
			# Along the stretch's longer side, from one end to the other.
			var lo := Vector2i(C, C)
			var hi := Vector2i(-1, -1)
			for q in comp:
				lo = Vector2i(mini(lo.x, q.x), mini(lo.y, q.y))
				hi = Vector2i(maxi(hi.x, q.x), maxi(hi.y, q.y))
			var along_x := hi.x - lo.x >= hi.y - lo.y
			comp.sort_custom(func(a, b):
				return (a.x < b.x or (a.x == b.x and a.y < b.y)) if along_x else (a.y < b.y or (a.y == b.y and a.x < b.x)))
			var picks: Array = [0.5] if comp.size() <= 60 else [0.25, 0.75]
			for fr in picks:
				var q: Vector2i = comp[clampi(int(comp.size() * fr), 0, comp.size() - 1)]
				out.append(Vector2(ck * C + q) + Vector2(0.5, 0.5))
	_trim_cache(w.pass, 8192)
	w.pass[ck] = out
	return out

## The cliff squares of chunk ck (CHUNK × CHUNK bytes, 1 = cliff; empty when it has none): the ridge field's,
## less every pass (its own and its neighbours').
static func ridge_mask(st: Dictionary, ck: Vector2i) -> PackedByteArray:
	var w := _forms_of(st)
	if w.mask.has(ck):
		return w.mask[ck]
	var raw := _ridge_raw(st, ck)
	var out := PackedByteArray()
	if not raw.is_empty():
		out = raw.duplicate()
		var C := MapStream.CHUNK
		var o := Vector2(ck * C)
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				for pp in ridge_passes(st, ck + Vector2i(dx, dy)):
					var c: Vector2 = pp - o
					for y in range(maxi(0, floori(c.y - PASS_R - 1)), mini(C, ceili(c.y + PASS_R + 1))):
						for x in range(maxi(0, floori(c.x - PASS_R - 1)), mini(C, ceili(c.x + PASS_R + 1))):
							if Vector2(x + 0.5, y + 0.5).distance_to(c) <= PASS_R:
								out[y * C + x] = 0
		if out.count(1) == 0:
			out = PackedByteArray()
	_trim_cache(w.mask, 8192)
	w.mask[ck] = out
	return out

## The squares of chunk ck kept open about its passes (CHUNK × CHUNK bytes; empty when there are none): a pass
## and a square more each side, so trees don't choke it.
static func pass_clear(st: Dictionary, ck: Vector2i) -> PackedByteArray:
	var out := PackedByteArray()
	var C := MapStream.CHUNK
	var o := Vector2(ck * C)
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			for pp in ridge_passes(st, ck + Vector2i(dx, dy)):
				var c: Vector2 = pp - o
				var r := PASS_R + 1.5
				for y in range(maxi(0, floori(c.y - r - 1)), mini(C, ceili(c.y + r + 1))):
					for x in range(maxi(0, floori(c.x - r - 1)), mini(C, ceili(c.x + r + 1))):
						if Vector2(x + 0.5, y + 0.5).distance_to(c) <= r:
							if out.is_empty():
								out.resize(C * C)
							out[y * C + x] = 1
	return out

## Whether world cell wc is a cliff (a ridge square).
static func cliff_at(st: Dictionary, wc: Vector2i) -> bool:
	var ck := _chunk_of(Vector2(wc))
	var m := ridge_mask(st, ck)
	return not m.is_empty() and m[(wc.y - ck.y * MapStream.CHUNK) * MapStream.CHUNK + wc.x - ck.x * MapStream.CHUNK] == 1

# ---------------------------------------------------------------- height

## The height of the plain ground at world point p in feet, before it is rounded to 5 ft (smooth: the 2D map
## shades slopes from it). 0 before world generation 4.
static func ground_height(st: Dictionary, p: Vector2) -> float:
	if not landforms_on(st):
		return 0.0
	return height_value(st, p) * HEIGHT_SCALE

## The height of world cell wc in feet, in 5 ft steps (0 on maps without landforms): the plain ground, plus 15
## to 30 ft on a cliff. Seeded, never stored.
static func height_at(st: Dictionary, wc: Vector2i) -> int:
	if not landforms_on(st):
		return 0
	var ck := _chunk_of(Vector2(wc))
	var hs := chunk_heights(st, ck)
	return hs[(wc.y - ck.y * MapStream.CHUNK) * MapStream.CHUNK + wc.x - ck.x * MapStream.CHUNK]

## The heights of chunk ck's squares (CHUNK × CHUNK, row by row; see height_at).
static func chunk_heights(st: Dictionary, ck: Vector2i) -> PackedInt32Array:
	var w := _forms_of(st)
	if w.h.has(ck):
		return w.h[ck]
	var C := MapStream.CHUNK
	var out := PackedInt32Array()
	out.resize(C * C)
	if landforms_on(st):
		var m := ridge_mask(st, ck)
		var f := _forms(_lseed(st))
		for y in C:
			for x in C:
				var p := Vector2(ck.x * C + x + 0.5, ck.y * C + y + 0.5)
				var v := int(round(height_value(st, p) * HEIGHT_SCALE / 5.0)) * 5
				if not m.is_empty() and m[y * C + x]:
					v += 15 + 5 * clampi(int((f[2].get_noise_2d(p.x * 0.25 + 91.0, p.y * 0.25 - 37.0) * 0.5 + 0.5) * 4.0), 0, 3)
				out[y * C + x] = v
	_trim_cache(w.h, 8192)
	w.h[ck] = out
	return out

## Heights of a w × h block of world cells from (ox, oy): {"h": PackedInt32Array (height_at), "g": PackedFloat32Array
## (ground_height, smooth)}, row by row. Empty arrays on maps without landforms.
static func block_heights(st: Dictionary, ox: int, oy: int, w: int, h: int) -> Dictionary:
	var hs := PackedInt32Array()
	var gs := PackedFloat32Array()
	if not landforms_on(st) or w <= 0 or h <= 0:
		return {"h": hs, "g": gs}
	hs.resize(w * h)
	gs.resize(w * h)
	var C := MapStream.CHUNK
	for cy in range(floori(float(oy) / C), floori(float(oy + h - 1) / C) + 1):
		for cx in range(floori(float(ox) / C), floori(float(ox + w - 1) / C) + 1):
			var ch := chunk_heights(st, Vector2i(cx, cy))
			for y in range(maxi(oy, cy * C), mini(oy + h, cy * C + C)):
				for x in range(maxi(ox, cx * C), mini(ox + w, cx * C + C)):
					hs[(y - oy) * w + x - ox] = ch[(y - cy * C) * C + x - cx * C]
	for y in h:
		for x in w:
			gs[y * w + x] = ground_height(st, Vector2(ox + x + 0.5, oy + y + 0.5))
	return {"h": hs, "g": gs}

# ---------------------------------------------------------------- cave openings

## The openings of cave chunk ck on each edge: {"n", "s", "w", "e"} -> [[offset along the edge, width]...]. Two
## chunks that share an edge see the same openings in it (seeded by the edge), 1 to 3 of them, 2 to 4 squares
## wide. Empty before world generation 4 (tunnels run to the edges' midpoints).
static func cave_ports(st: Dictionary, ck: Vector2i) -> Dictionary:
	if not landforms_on(st):
		return {}
	return {"n": _edge_ports(st, "h", ck.x, ck.y), "s": _edge_ports(st, "h", ck.x, ck.y + 1),
		"w": _edge_ports(st, "v", ck.x, ck.y), "e": _edge_ports(st, "v", ck.x + 1, ck.y)}

static func _edge_ports(st: Dictionary, dir: String, ex: int, ey: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([_lseed(st), dir, ex, ey, "port"])
	var C := MapStream.CHUNK
	var out: Array = []
	var want := rng.randi_range(1, 3)
	for tries in 12:
		if out.size() >= want:
			break
		var wd := rng.randi_range(2, 4)
		var at := rng.randi_range(2, C - 2 - wd)
		var clash := false
		for o in out:
			if at < int(o[0]) + int(o[1]) + 2 and int(o[0]) < at + wd + 2:
				clash = true
		if not clash:
			out.append([at, wd])
	out.sort_custom(func(a, b): return int(a[0]) < int(b[0]))
	return out

# ---------------------------------------------------------------- danger shaped by the land

## Danger level at world point wp from distance alone: 1 where the party set out, +1 every DANGER_STEP squares.
## Lairs are placed and graded by it, and town shops keep its tiers.
static func ring_danger(st: Dictionary, wp: Vector2) -> int:
	if _below(st):
		return Realms.danger(st, wp)   # each realm below has its own band
	if _fey(st):
		return clampi(ring_danger(Realms.view(st, ""), wp) + Feywild.up(st) + LandPaint.layer_danger(st, wp), 1, MAX_DANGER)   # (poll: the surface's + 1; armory chat 22: a dial)
	# Pace 2 (new adventures): the first ring runs CALM_HOME squares further out, room to find your feet.
	var d := wp.distance_to(_home(st))
	if pace(st) >= 2:
		d = maxf(0.0, d - CALM_HOME)
	return clampi(1 + int(d / WorldSpec.danger_step(st, wp)), 1, MAX_DANGER)

## How the land moves danger in chunk ck: {"mod": the sum, "why": [[change, reason]...]} (world generation 4).
static func danger_mod(st: Dictionary, ck: Vector2i) -> Dictionary:
	var w := _forms_of(st)
	if w.mod.has(ck):
		return w.mod[ck]
	var why: Array = []
	if landforms_on(st):
		var C := MapStream.CHUNK
		# Near a town (or in it).
		var near := 0
		var tname := ""
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				var t := town_of(st, ck + Vector2i(dx, dy))
				if t != NO_TOWN:
					var v := -2 if town_size(st, t) == "city" else -1
					if v < near:
						near = v
						tname = town_name(st, t)
		if near < 0:
			why.append([near, "near %s" % tname])
		# On a road.
		if roads_on(st) and town_of(st, ck) == NO_TOWN:
			var mid := Vector2(ck * C) + Vector2.ONE * (C * 0.5)
			var area := Rect2(Vector2(ck * C), Vector2(C, C)).grow(1.0)
			for e in roads_near(st, ck):
				var pts: PackedVector2Array = e.pts
				var hit := false
				for k in pts.size() - 1:
					if area.has_point(Geometry2D.get_closest_point_to_segment(mid, pts[k], pts[k + 1])):
						hit = true
						break
				if hit:
					why.append([-1, "on the road"])
					break
		# Rough land.
		var b := chunk_biome(st, ck)
		if b in ROUGH_BIOMES and chunk_terrain(st, ck) != "town":
			why.append([1, biome_word(b)])
		# A lair's country.
		var r := _region_of(ck)
		if not Lairs.in_region(st, r).is_empty():
			why.append([1, "a lair's country"])
		# Far from any road.
		if roads_on(st) and deep_wilds(st, r):
			why.append([1, "the deep wilds"])
	var tot := 0
	for x in why:
		tot += int(x[0])
	var out := {"mod": tot, "why": why}
	_trim_cache(w.mod, 16384)
	w.mod[ck] = out
	return out

## Whether region r lies more than DEEP_WILDS squares from any road (world generation 4).
static func deep_wilds(st: Dictionary, r: Vector2i) -> bool:
	var w := _forms_of(st)
	if w.deep.has(r):
		return w.deep[r]
	var mid := Vector2(r * REGION * MapStream.CHUNK) + Vector2.ONE * (REGION * MapStream.CHUNK * 0.5)
	var deep := true
	var seen := {}
	# Nearest regions first: most of the time a road runs through the region itself.
	var order: Array = []
	for dy in range(-3, 4):
		for dx in range(-3, 4):
			order.append(Vector2i(dx, dy))
	order.sort_custom(func(a, b): return a.length_squared() < b.length_squared() or (a.length_squared() == b.length_squared() and _vless(a, b)))
	for d in order:
		if not deep:
			break
		for e in roads_near_region(st, r + d):
			if seen.has(e.key):
				continue
			seen[e.key] = true
			if not (e.cbox as Rect2i).grow(1).intersects(Rect2i(_chunk_of(mid) - Vector2i.ONE * 12, Vector2i.ONE * 25)):
				continue
			_edge_path(st, e)
			var pts: PackedVector2Array = e.pts
			for k in pts.size() - 1:
				if mid.distance_to(Geometry2D.get_closest_point_to_segment(mid, pts[k], pts[k + 1])) <= DEEP_WILDS:
					deep = false
					break
			if not deep:
				break
	_trim_cache(w.deep, 4096)
	w.deep[r] = deep
	return deep

## The danger the land adds at world point wp, after the limits ([change, reasons]).
static func _danger_shape(st: Dictionary, wp: Vector2) -> Array:
	var ring := ring_danger(st, wp)
	var dm := danger_mod(st, _chunk_of(wp))
	var m := clampi(int(dm.mod), -DANGER_SPAN, DANGER_SPAN)
	if ring <= 1:
		m = mini(m, 0)   # the first ring around where the party set out never gets harder
	return [clampi(ring + m, 1, MAX_DANGER) - ring, dm.why]

## The reasons the land gives for the danger at world point wp ("on the road, mountains"); "" when none.
static func danger_reasons(st: Dictionary, wp: Vector2) -> String:
	if not landforms_on(st):
		return ""
	var sh := _danger_shape(st, wp)
	var parts: Array = []
	for x in sh[1]:
		parts.append("%s %+d" % [str(x[1]), int(x[0])])
	return ", ".join(parts)

## The danger of chunk ck at its middle (the 🌍 Map's danger tint).
static func danger_chunk(st: Dictionary, ck: Vector2i) -> int:
	return danger_world(st, Vector2(ck * MapStream.CHUNK) + Vector2.ONE * (MapStream.CHUNK * 0.5))

# ================================================================ where the party sets out

static func start_kind(st: Dictionary) -> String:
	var sd = st.get("start", null)
	return str(sd.get("kind", "classic")) if sd is Dictionary else "classic"

static func _vec(v, fallback := Vector2i.ZERO) -> Vector2i:
	return Vector2i(int(v[0]), int(v[1])) if v is Array and v.size() >= 2 else fallback

## The set piece chunk `ck` belongs to: "road" (ambush), "underdark" / "mouth" (wild: the caves, and the open
## ground just west of their entrance), "camp", or "".
static func site_of(st: Dictionary, ck: Vector2i) -> String:
	if _fey(st):
		return ""   # no start, no Underdark pockets in the Feywild
	if _below(st):
		# Below the surface the only set pieces are the stairs between realms (towns and lairs keep off them).
		return "crossing" if Realms.crossing_chunk(st, ck) else ""
	var own := _start_site(st, ck)
	if own != "" or not pockets_on(st):
		return own
	# World generation 8: an Underdark pocket under the mountains, and the open ground before its mouth.
	var pk := pocket_at(st, ck)
	if pk.is_empty():
		return ""
	return "mouth" if ck == _vec(pk.ck) + Vector2i(-1, 0) else "underdark"

## The set piece of the adventure's start that chunk `ck` belongs to (see site_of).
static func _start_site(st: Dictionary, ck: Vector2i) -> String:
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
		Opening.KIND:
			return Opening.site(ck)
	return ""

## The world rect of a wild start's Underdark caves (cells), or an empty rect.
static func underdark_rect(st: Dictionary) -> Rect2i:
	if start_kind(st) != "wild":
		return Rect2i()
	return Rect2i(_vec(st.start.get("site", null)) * MapStream.CHUNK, COMPLEX * MapStream.CHUNK)

## The world rect of the Underdark caves chunk `ck` lies in: a wild start's, or (world generation 8) a pocket's;
## an empty rect elsewhere.
static func underdark_rect_at(st: Dictionary, ck: Vector2i) -> Rect2i:
	var r := underdark_rect(st)
	if r.size != Vector2i.ZERO and r.has_point(ck * MapStream.CHUNK):
		return r
	var pk := pocket_at(st, ck)
	return pk.rect if not pk.is_empty() else Rect2i()

# ================================================================ Underdark pockets (world generation 8)

## About one mountain region in five (POCKET_CHANCE, less the spots that don't fit) hides a cave mouth into a
## pocket of the Underdark: 2 × 2 or 3 × 2 chunks of walled caves (the wild start's caves, made reusable), with
## the open ground before its mouth in the chunk to the west and a gnome there who has work inside. Close
## quarters for melee builds between lairs: wandering groups of things from below, and in the deepest chunk a
## guarded hoard, graded like an enclosed lair's a tier lower (MapStream.chunk_group). Never in a region with a
## town (its roll is read, not placed, so towns and pockets never meet), the region the party set out in, the
## first town's, or over the first map; lairs, roads and minor sites keep out (they see it through site_of).
## Kinds for a 3D view: the pocket is cave ground (walls, floor) under the mountain; the mouth is a gap in the rock.
const POCKET_CHANCE := 0.3
const POCKET_GEN := 8

static var _pocket_cache := {}

static func pockets_on(st: Dictionary) -> bool:
	return bool(st.get("adv", false)) and gen(st) >= POCKET_GEN and not _below(st) and not _fey(st)

## The pocket of region r ({} when it has none): {"key" ("rx,ry"), "ck" (north-west chunk of the caves, as
## [x, y]), "n" ([w, h] chunks), "rect" (world cells), "mouth" (world cell of the gap in the rock), "name"}.
static func pocket_in_region(st: Dictionary, r: Vector2i) -> Dictionary:
	if not pockets_on(st):
		return {}
	var key := hash([_seed(st), st.get("home", null), st.get("first", null), st.get("start", null), gen(st), _base(st), r, "pocket"])
	if _pocket_cache.has(key):
		return _pocket_cache[key]
	var out := _place_pocket(st, r)
	if _pocket_cache.size() > 8192:
		_pocket_cache.clear()
	_pocket_cache[key] = out
	return out

static func _place_pocket(st: Dictionary, r: Vector2i) -> Dictionary:
	if r == _region_of(_chunk_of(_home(st))) or r == _region_of(first_town(st)):
		return {}
	if WorldSpec.quiet_region(st, r):
		return {}
	# Armory chat 21: a mine the DM placed (World Painter); none of the generator's where another painted thing stands.
	var pc := PlacePaint.in_region(st, "cave", r)
	if not pc.is_empty():
		return _painted_pocket(st, r, pc)
	if PlacePaint.blocks(st, r, "cave"):
		return {}
	if float(absi(hash([_seed(st), r.x, r.y, "pocket roll"])) % 100000) / 100000.0 >= POCKET_CHANCE:
		return {}
	if region_terrain(st, r) != "mountain":
		return {}
	# A town's region keeps its town: read its roll (as _place_town does) rather than place it.
	var trng := RandomNumberGenerator.new()
	trng.seed = town_roll_seed(st, r)
	if trng.randf() < WorldSpec.town_chance(st, r):
		return {}
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([_seed(st), r.x, r.y, "pocket"])
	var n := Vector2i(3, 2) if rng.randf() < 0.5 else Vector2i(2, 2)
	# The mouth chunk (west of the caves) is inside the region too.
	for attempt in 5:
		var ck := r * REGION + Vector2i(1 + rng.randi_range(0, REGION - 1 - n.x), rng.randi_range(0, REGION - n.y))
		if _pocket_fits(st, ck, n):
			var rect := Rect2i(ck * MapStream.CHUNK, n * MapStream.CHUNK)
			var nrng := RandomNumberGenerator.new()
			nrng.seed = hash([_seed(st), r.x, r.y, "pocket name"])
			var clan: String = NameGen.pick(nrng, ["Glitterdeep", "Stonewhistle", "Copperlode", "Deepdelver", "Gemflicker", "Quartzkettle", "Mosslamp", "Tinkerdeep"])
			return {"key": "%d,%d" % [r.x, r.y], "ck": [ck.x, ck.y], "n": [n.x, n.y], "rect": rect, "clan": clan,
				"mouth": [rect.position.x, rect.position.y + 10], "name": "the %s Mines" % clan}
	return {}

## The mine the DM placed in region r (PlacePaint record pc): its mouth in the chunk clicked, the caves east of it
## (pc.cw chunks wide, 2 deep), kept inside the region; {} where a town stands or over the first map (the warnings say
## so). (It reads the towns' pins, not their placing: a town's placing looks at the mines.) "painted": the record's id.
static func _painted_pocket(st: Dictionary, r: Vector2i, pc: Dictionary) -> Dictionary:
	var n := Vector2i(clampi(int(pc.get("cw", 2)), 2, 3), 2)
	var mouth := _chunk_of(Vector2(pc.w))
	mouth.x = clampi(mouth.x, r.x * REGION, r.x * REGION + REGION - 1 - n.x)
	mouth.y = clampi(mouth.y, r.y * REGION, r.y * REGION + REGION - n.y)
	var ck := mouth + Vector2i(1, 0)
	var pin := LandPaint.town_pin(st, r)
	if not pin.is_empty() and pin.t != NO_TOWN:
		return {}
	for dy in n.y:
		for dx in range(-1, n.x):
			var c := ck + Vector2i(dx, dy)
			if _over_first(st, c) or _start_site(st, c) != "":
				return {}
	var rect := Rect2i(ck * MapStream.CHUNK, n * MapStream.CHUNK)
	var clan := str(pc.get("name", ""))
	if clan == "":
		var nrng := RandomNumberGenerator.new()
		nrng.seed = hash([_seed(st), r.x, r.y, "pocket name"])
		clan = NameGen.pick(nrng, ["Glitterdeep", "Stonewhistle", "Copperlode", "Deepdelver", "Gemflicker", "Quartzkettle", "Mosslamp", "Tinkerdeep"])
	return {"key": "%d,%d" % [r.x, r.y], "ck": [ck.x, ck.y], "n": [n.x, n.y], "rect": rect, "clan": clan,
		"mouth": [rect.position.x, rect.position.y + 10], "name": "the %s Mines" % clan, "painted": str(pc.id)}

## Whether a pocket of n chunks at ck (and its mouth chunk west of it) fits: off the first map and a start's set
## pieces, clear of the first town, on dry land.
static func _pocket_fits(st: Dictionary, ck: Vector2i, n: Vector2i) -> bool:
	for dy in n.y:
		for dx in range(-1, n.x):
			var c := ck + Vector2i(dx, dy)
			if _over_first(st, c) or _start_site(st, c) != "":
				return false
	if Rect2i(first_town(st) - Vector2i(2, 2), Vector2i(6, 6)).intersects(Rect2i(ck - Vector2i(1, 0), n + Vector2i(1, 0))):
		return false
	var rect := Rect2i((ck - Vector2i(1, 0)) * MapStream.CHUNK, (n + Vector2i(1, 0)) * MapStream.CHUNK)
	for p in [Vector2(rect.position), Vector2(rect.end.x, rect.position.y), Vector2(rect.position.x, rect.end.y), Vector2(rect.end), Vector2(rect.get_center())]:
		if sea_value(st, p) < BEACH_TOP + 0.04:
			return false
	return true

## The pocket whose caves or mouth chunk `ck` is in, or {}.
static func pocket_at(st: Dictionary, ck: Vector2i) -> Dictionary:
	if not pockets_on(st):
		return {}
	var pk := pocket_in_region(st, _region_of(ck))
	if pk.is_empty():
		return {}
	var c0 := _vec(pk.ck)
	var n := _vec(pk.n)
	return pk if Rect2i(c0 - Vector2i(1, 0), n + Vector2i(1, 0)).has_point(ck) else {}

## Pockets in regions within `rad` regions of chunk ck.
static func pockets_near(st: Dictionary, ck: Vector2i, rad: int) -> Array:
	var out: Array = []
	if not pockets_on(st):
		return out
	var r0 := _region_of(ck)
	for ry in range(r0.y - rad, r0.y + rad + 1):
		for rx in range(r0.x - rad, r0.x + rad + 1):
			var pk := pocket_in_region(st, Vector2i(rx, ry))
			if not pk.is_empty():
				out.append(pk)
	return out

## A pocket by its key ("rx,ry"), or {}.
static func pocket_by_key(st: Dictionary, key: String) -> Dictionary:
	var p := key.split(",")
	if p.size() != 2 or not p[0].is_valid_int() or not p[1].is_valid_int():
		return {}
	return pocket_in_region(st, Vector2i(int(p[0]), int(p[1])))

## The chunk of a pocket's hoard: the deepest (east end, lower row) of its caves.
static func pocket_hoard_chunk(pk: Dictionary) -> Vector2i:
	return _vec(pk.ck) + _vec(pk.n) - Vector2i.ONE

## The saved record of pocket `key` ({"seen", "looted"}), made when missing.
static func pocket_record(st: Dictionary, key: String) -> Dictionary:
	if not st.get("pockets", null) is Dictionary:
		st.pockets = {}
	if not st.pockets.has(key):
		st.pockets[key] = {"seen": false}
	return st.pockets[key]

## Saved pocket records, checked.
static func pockets_clean(v) -> Dictionary:
	var out := {}
	if v is Dictionary:
		for k in v:
			if v[k] is Dictionary:
				out[str(k)] = {"seen": bool(v[k].get("seen", false))}
	return out

## Server, after each request: a pocket's mouth the party comes within sight of goes on the world map (and the log).
static func pocket_tick(eng: EngineBase) -> Array:
	var s: Dictionary = eng.s
	var st: Dictionary = s.stream
	var out: Array = []
	if not pockets_on(st):
		return out
	for c in _party(eng):
		var wp := Vector2(c.pos.x + int(st.ox), c.pos.y + int(st.oy))
		for pk in pockets_near(st, _chunk_of(wp), 0):
			var rec := pocket_record(st, str(pk.key))
			if bool(rec.seen):
				continue
			var m := _vec(pk.mouth)
			if wp.distance_to(Vector2(m)) <= 14.0:
				rec.seen = true
				out.append("[color=#c9b8ff]🕳 A cave mouth gapes in the mountainside: %s, a gnome mine dug down toward the Underdark. Someone small is waving from beside it.[/color]" % str(pk.name))
	return out

## Pockets the party has found, for the world map: [{"name", "kind": "pocket", "x", "y", "done"}].
static func atlas_pockets(st: Dictionary) -> Array:
	var out: Array = []
	var recs = st.get("pockets", null)
	if not recs is Dictionary:
		return out
	for k in recs:
		if not bool(recs[k].get("seen", false)):
			continue
		var pk := pocket_by_key(st, str(k))
		if pk.is_empty():
			continue
		var m := _vec(pk.mouth)
		out.append({"name": "Cave: " + str(pk.name).trim_prefix("the "), "kind": "pocket", "x": m.x, "y": m.y, "done": false})
	return out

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
	if kind == Opening.KIND:
		return Opening.plan()   # polish chat 4: a first adventure's opening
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
	if not sd is Dictionary or not (str(sd.get("kind", "")) in START_PICKS or str(sd.get("kind", "")) == Opening.KIND):
		return {}
	var out := {"kind": str(sd.kind)}
	if out.kind == Opening.KIND and str(sd.get("step", "")) in Opening.STEPS:
		out.step = str(sd.step)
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
		out.name = {"town": tn, Opening.KIND: "The road to %s" % tn, "ambush": "The road to %s" % tn, "wild": "The %s Mines" % Quests.start_npc(st, "gnome").clan, "camp": "%s's camp" % camp_chief(st)}.get(plan.kind, tn)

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
	var pool: Array = Data.items.values().filter(func(d): return Inventory.lootable(d) and str(d.get("rarity", "")) == rarity and not str(d.id).ends_with("_healing"))
	pool.sort_custom(func(a, b): return str(a.id) < str(b.id))
	if pool.is_empty():
		return []
	return [Inventory.make_magic(rng, str(pool[rng.randi() % pool.size()].id))]

static func town_name(st: Dictionary, t: Vector2i) -> String:
	if _fey(st) and Feywild.court_under(st, _region_of(t)) == t:
		# Armory chat 22: a court seat the DM placed may carry the court's own name.
		var seat := PlacePaint.town_at(Realms.view(st, ""), t)
		if str(seat.get("cname", "")) != "":
			return str(seat.cname)
	var stamped := PlacePaint.town_at(st, t)
	if not stamped.is_empty() and str(stamped.name) != "":
		return str(stamped.name)   # armory chat 21: the name the DM gave it
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([_seed(st), t.x, t.y, "townname"])
	return NameGen.town_name(rng, town_style(st, t))

# ================================================================ the peoples (species towns)

## From world generation 5 every town belongs to a people (TownPeoples, data/town_peoples.json): human,
## northfolk, dwarf or elf, and from world generation 6 halfling, gnome, orc, dragonborn, tiefling or lizardfolk
## too (their own rules: TownRules). The people decides the town's layout (TownLayouts), what it is built from, who lives
## there, which buildings stand in it (TownPeoples.block_kind: a dwarf hold has a runesmith instead of a curio
## shop, an elven grove a bowyer instead of a smithy), what its shops stock and charge, and one rule of its own.
## The biome at the town's middle weights the pick, and about 1 town in 8 is built by any people at all. The
## first town keeps the generator's Style setting. Cities are human (northfolk too) or dwarf (TownPeoples "city_peoples"), and
## each city chunk has a market quarter: one block run by another people, its shop following that people's
## rules (block "<kind>@<people>"). A party with a character of the town's people (kin) gets 10% off in its
## shops and one more rumour from the innkeeper; a people with the "outsiders" rule charges 10% more until the
## party has finished a quest in that town (st.friends).
static func peoples_on(st: Dictionary) -> bool:
	return bool(st.get("adv", false)) and gen(st) >= 5

static var _people_cache := {}

## The people who built town `t` (a TownPeoples id). Before world generation 5: the generator's Style.
static func town_people(st: Dictionary, t: Vector2i) -> String:
	var style := str(st.get("set", {}).get("style", "human"))
	if not TownPeoples.has(style):
		style = "human"
	if not peoples_on(st) or t == NO_TOWN or t == first_town(st):
		return style
	if _fey(st) and Feywild.court_under(st, _region_of(t)) == t:
		return "eladrin"   # a moon-gate's court
	var pin := LandPaint.town_pin_at(st, t)
	if not pin.is_empty() and str(pin.people) != "":
		return str(pin.people)   # (armory chat 20: kept as it was before the paint; chat 21: a stamped town's people, "" = the generator's pick)
	var key := hash([_seed(st), gen(st), t.x, t.y, style])
	if _people_cache.has(key):
		return _people_cache[key]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([_seed(st), t.x, t.y, "people"])
	# World generation 6: the old seeds run low where towns stand (town sites are picked off a like hash), which
	# favoured the first people in the list; a generation-6 world draws from seeds of its own.
	var g6 := gen(st) >= 6
	if g6:
		rng.seed = hash("people6|%d|%d|%d" % [_seed(st), t.x, t.y])
		for i in 3:
			rng.randi()   # (the first draws after a seed track the seed)
	# World generation 6 adds six more peoples (TownPeoples "since"); a generation-5 world keeps its four. The
	# realms below have peoples of their own (TownPeoples "realm"), who build every kind of town there.
	var pool: Array = TownPeoples.data().get("city_peoples", ["human"]) if town_size(st, t) == "city" else TownPeoples.ids_for(gen(st))
	if _below(st) or _fey(st):
		pool = TownPeoples.ids_in(str(st.realm))
		if _fey(st) and town_size(st, t) == "city":
			pool = pool.filter(func(id): return bool(TownPeoples.info(str(id)).get("builds_cities", false)))
		if pool.is_empty():
			pool = ["eladrin"] if _fey(st) else ["dwarf"]
	var tc := _town_centre(st, t)
	var b := biome_at(st, tc)
	var weights: Array = []
	var total := 0.0
	# Armory chat 18: a world spec's peoples mix weights each people (0 = none of theirs in this world).
	var spec: bool = WorldSpec.on(st)
	if spec:
		var keep: Array = pool.filter(func(id): return WorldSpec.people_mult(st, str(id), tc) > 0.0)
		if not keep.is_empty():
			pool = keep
	for id in pool:
		var w := TownPeoples.biome_weight(str(id), b)
		if spec:
			w *= WorldSpec.people_mult(st, str(id), tc)
		weights.append(w)
		total += w
	var out := "human"
	if rng.randf() < float(TownPeoples.data().get("off_biome", 0.125)) or total <= 0.0:
		out = str(pool[rng.randi() % pool.size()])
	else:
		# Its own seed: a second draw from a freshly seeded generator runs low far too often.
		var pr := RandomNumberGenerator.new()
		pr.seed = hash("pick6|%d|%d|%d" % [_seed(st), t.x, t.y]) if g6 else hash([_seed(st), t.x, t.y, "people_pick"])
		if g6:
			for i in 3:
				pr.randi()
		var roll := pr.randf() * total
		for i in pool.size():
			roll -= float(weights[i])
			if roll <= 0.0:
				out = str(pool[i])
				break
	if _people_cache.size() > 4000:
		_people_cache.clear()
	_people_cache[key] = out
	return out

## The building and naming style of town `t` (StructureBuilder.STYLE_MATS / NameGen).
static func town_style(st: Dictionary, t: Vector2i) -> String:
	return TownPeoples.style_of(town_people(st, t))

## A block entry "<kind>@<people>" (a market-quarter shop): its kind, and its people ("" for the town's own).
static func block_kind_of(b: String) -> String:
	var i := b.find("@")
	return b if i < 0 else b.substr(0, i)

static func block_people_of(b: String) -> String:
	var i := b.find("@")
	return "" if i < 0 else b.substr(i + 1)

## The people a site (shop, inn) belongs to: its own (a market-quarter shop), else its town's.
static func site_people(st: Dictionary, site: Dictionary) -> String:
	var p := str(site.get("people", ""))
	return p if p != "" else town_people(st, _site_town(st, site))

## Whether any character of the party counts as kin in people `people`'s towns.
static func party_kin(s: Dictionary, people: String) -> bool:
	for c in s.get("combatants", {}).values():
		if c is Dictionary and str(c.get("kind", "")) == "pc" and str(c.get("team", "party")) == "party" \
				and (TownPeoples.is_kin(people, race_of(c)) or TownPeoples.is_kin(people, str(c.get("subrace", "")))):
			return true
	return false

## The races.json id of a character: its "race" (characters made since world generation 5 carry it), else read
## from its summary ("Hill Dwarf Fighter 3").
static func race_of(c: Dictionary) -> String:
	if str(c.get("race", "")) != "":
		return str(c.race)
	var summ := str(c.get("summary", "")).to_lower()
	var best := ""
	var best_n := 0
	for r in Data.races.values():
		var nm := str(r.get("name", "")).to_lower()
		if nm == "" or nm.length() <= best_n:
			continue
		if (" " + nm + " ") in (" " + summ + " "):
			best = str(r.id)
			best_n = nm.length()
	return best

## Whether the party has finished a quest given in town `t` (the "outsiders" markup no longer applies there).
static func town_friend(st: Dictionary, t: Vector2i) -> bool:
	return st.get("friends", {}) is Dictionary and bool(st.get("friends", {}).get("%d,%d" % [t.x, t.y], false))

static func befriend(st: Dictionary, t: Vector2i) -> void:
	if t == NO_TOWN:
		return
	if not st.get("friends", null) is Dictionary:
		st.friends = {}
	st.friends["%d,%d" % [t.x, t.y]] = true

## The percent a shop of people `people` in town `t` adds to its prices for this party: -10 for kin, +10 for
## outsiders where the people has the "outsiders" rule and the party has done no quest there yet, else 0. An
## eladrin court of the Feywild (world generation 10, "fey_court"): 10% less while its season's court is in high
## favour, and double prices while the courts are angry at the party for a slain unicorn.
static func shop_adj(s: Dictionary, t: Vector2i, people: String) -> int:
	var st: Dictionary = s.get("stream", {})
	if not peoples_on(st):
		return 0
	var adj := 0
	if party_kin(s, people):
		adj = -TownPeoples.kin_discount()
	elif TownPeoples.has_rule(people, "outsiders") and not town_friend(st, t):
		adj = TownPeoples.outsider_markup()
	if TownPeoples.has_rule(people, "fey_court") and Feywild.on(st):
		if Feywild.courts_angry(s):
			return 100
		if Feywild.favoured(s, t):
			adj -= Feywild.FAVOUR_OFF
	# Armory chat 3: a people run by evil (drow, duergar) is kinder to an evil party, harder on a good one.
	adj += party_lean_adj(s, TownPeoples.lean(people))
	return adj

## Armory chat 3: the price change in percent a place run by one side of good and evil (`lean` "e" or "g") makes
## for the party as it is now: -Rules.ALIGN_PRICE when more of its characters are on that side than against it,
## +Rules.ALIGN_PRICE the other way round, 0 when even (or `lean` is "").
static func party_lean_adj(s: Dictionary, lean: String) -> int:
	if lean == "":
		return 0
	var score := 0
	for c in s.get("combatants", {}).values():
		if c is Dictionary and str(c.get("kind", "")) == "pc" and str(c.get("team", "party")) == "party":
			score += Rules.lean_favour(str(c.get("alignment", "")), lean)
	return -Rules.ALIGN_PRICE * signi(score)

## The deity whose temple (or grove, or hall) serves town `t` (armory chat 3): seeded per town, of the town's
## people. Its alignment sets the price of the town's healing services for each character (Rules.align_price).
static func town_deity(st: Dictionary, t: Vector2i) -> String:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([_seed(st), t.x, t.y, "deity"])
	for i in 3:
		rng.randi()
	var people := town_people(st, t) if peoples_on(st) else ""
	var style := TownPeoples.style_of(people) if people != "" else str(st.get("set", {}).get("style", "human"))
	return NameGen.deity(rng, style)

## A dragonborn clan's colour (world generation 6): its dragon, the damage type it sets and its banners' colour,
## seeded per town. Its curio shop always has a potion of resistance, and its ancestors' hall sells protection
## from that element (Protection from Poison for a green clan: Protection from Energy has no poison).
const CLANS := [["black", "acid", "#2a2a33"], ["blue", "lightning", "#2f5fb0"], ["brass", "fire", "#b8923a"], ["bronze", "lightning", "#9a6a30"],
	["copper", "acid", "#b0643a"], ["gold", "fire", "#d4af37"], ["green", "poison", "#2f7a3a"], ["red", "fire", "#a52a2a"],
	["silver", "cold", "#b8c0c8"], ["white", "cold", "#e8ecf0"]]

static func clan_colour(st: Dictionary, t: Vector2i) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([_seed(st), t.x, t.y, "clan"])
	for i in 3:
		rng.randi()   # (the first draws after a seed track the seed, and so which people hold the town)
	var c: Array = CLANS[rng.randi() % CLANS.size()]
	return {"name": str(c[0]), "dtype": str(c[1]), "hex": str(c[2])}

## Whether creature `c` rests in a northfolk mead hall (a long rest there removes one more level of exhaustion).
static func at_mead_hall(s: Dictionary, c: Dictionary) -> bool:
	if not on(s) or not peoples_on(s.stream) or not c.get("pos", null) is Vector2i:
		return false
	var site := site_at(s, c.pos)
	return str(site.get("kind", "")) == "inn" and TownPeoples.has_rule(site_people(s.stream, site), "mead_hall")

## Danger level at world cell `wp`: 1 where the party set out, +1 every DANGER_STEP squares (ring_danger); from
## world generation 4 shaped by the land as well (see "the lie of the land").
static func danger_world(st: Dictionary, wp: Vector2) -> int:
	if _fey(st):
		# World generation 10: the Feywild is the surface's danger at the same spot, one more (poll 5).
		return clampi(danger_world(Realms.view(st, ""), wp) + Feywild.up(st) + LandPaint.layer_danger(st, wp), 1, MAX_DANGER)   # (armory chat 22: the up dial, painted danger)
	var ring := ring_danger(st, wp)
	# Armory chat 20: danger the DM painted up or down.
	var pd := LandPaint.danger(st, wp)
	if not landforms_on(st):
		return clampi(ring + pd, 1, MAX_DANGER)
	return clampi(ring + int(_danger_shape(st, wp)[0]) + pd, 1, MAX_DANGER)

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
	# A tiefling night market (world generation 6) trades from dusk to the small hours only, and has new goods
	# every few days.
	if str(site.shop) == "night" and not night_open(s):
		return {}
	var shops: Dictionary = s.stream.get("shops", {})
	var key := str(site.key)
	if make and shops.has(key) and str(site.shop) == "night" and int(shops[key].get("period", -1)) != night_period(s):
		shops.erase(key)
	if not shops.has(key):
		if not make:
			return {}
		var st: Dictionary = s.stream
		var kind := str(site.shop)
		# A pedlar's cart or a hermit's herbs out in the wilds (Sites): a handful of plain goods, poor prices.
		if kind in ["pedlar", "herbalist"]:
			shops[key] = pitch_shop(st, site)
			s.stream.shops = shops
			return shops[key]
		var bazaar := str(site.get("kind", "")) == "bazaar"
		var t := _site_town(st, site)
		var mm := town_magic_max(st, t, bazaar)
		# A night market deals one rarity above the town's best (at +25%: its people's "markup").
		if kind == "night":
			mm = Inventory.RARITIES[mini(Inventory.RARITIES.find(mm) + 1, Inventory.RARITIES.find("rare"))]
		# World generation 5: the shop's people (its town's, or its own in a market quarter) shapes its stock.
		var people := site_people(st, site) if peoples_on(st) else ""
		var mods: Dictionary = TownPeoples.shop_mods(people, kind) if people != "" else {}
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([_seed(st), t.x, t.y, kind, "stock"] + (["bazaar"] if bazaar else []) + ([key] if str(site.get("people", "")) != "" and str(site.people) != town_people(st, t) else [])
			+ ([night_period(s)] if kind == "night" else []))
		var top_mm := mm
		if float(mods.get("rarity_up", 0.0)) > 0.0:
			top_mm = Inventory.RARITIES[mini(Inventory.RARITIES.find(mm) + 1, Inventory.RARITIES.find("rare"))]
		var v: Dictionary = Inventory.vary_stock(Inventory.shop_stock(kind, top_mm), rng, kind, mm, bazaar, mods)
		for pair in Inventory.town_extras(kind, mm, rng, mods):
			if not pair[0] in v.stock:
				v.stock.append(pair[0])
			v.qty[pair[0]] = int(v.qty.get(pair[0], 0)) + int(pair[1])
		# A people's goods always in hand (a halfling apothecary's potions of greater healing): [[id, min, max]].
		for m in mods.get("more", []):
			if m is Array and m.size() >= 3 and not Data.item(str(m[0])).is_empty():
				if not str(m[0]) in v.stock:
					v.stock.append(str(m[0]))
				v.qty[str(m[0])] = maxi(int(v.qty.get(str(m[0]), 0)), rng.randi_range(int(m[1]), int(m[2])))   # at least that many
		var sh := {"open": true, "kind": kind, "name": str(site.name), "markup": 100, "buyback": 50, "magic_buyback": 25,
			"magic_max": mm, "stock": v.stock, "qty": v.qty, "town": str(site.get("town", "")), "tc": [t.x, t.y]}
		# Armory chat 19: maps of the land round the town (none in the Feywild's courts, whose land won't hold still).
		if kind in ["general", "trader"] and Inventory.maps_on and not _fey(st):
			var tsz := town_size(st, t) if t != NO_TOWN else "village"
			for mp in [["map_local", 3, "village"], ["map_region", 1, "town"], ["map_land", 1, "city"]]:
				if ["village", "town", "city"].find(tsz) >= ["village", "town", "city"].find(str(mp[2])):
					if not str(mp[0]) in sh.stock:
						sh.stock.append(str(mp[0]))
					sh.qty[str(mp[0])] = int(mp[1])
			sh.map_at = [t.x * MapStream.CHUNK + MapStream.CHUNK, t.y * MapStream.CHUNK + MapStream.CHUNK]
		if bazaar:
			sh.bazaar = true
		if mods.has("markup"):
			sh.markup = int(mods.markup)   # a night market's +25%
		if kind == "night":
			sh.period = night_period(s)
			sh.hours = "%02d:00 to %02d:00" % [NIGHT_OPENS, NIGHT_CLOSES]
		if kind == "magic":
			sh.scrolls = town_scrolls(st, t, bazaar, people)
		if people != "":
			sh.people = people
			if mods.get("price", null) is Dictionary and not mods.price.is_empty():
				sh.price_mod = mods.price.duplicate()
			if mods.get("buy", null) is Dictionary and not mods.buy.is_empty():
				sh.buy_mod = mods.buy.duplicate()
		shops[key] = sh
		s.stream.shops = shops
	elif make and str(shops[key].get("kind", "")) == "magic" and not shops[key].has("scrolls"):
		# A curio shop from before scrolls were sold by name: give it its town's list.
		var t := _site_town(s.stream, site)
		shops[key].tc = [t.x, t.y]
		shops[key].scrolls = town_scrolls(s.stream, t)
		for i in 10:
			shops[key].stock.erase("spell_scroll_%d" % i)
	# Armory chat 17: the season's travelling merchant of very rare wares, when this bazaar's city has them.
	if make and bool(shops[key].get("bazaar", false)):
		season_stock(s, shops[key], _site_town(s.stream, site))
	# Kin pay less, outsiders more (world generation 5): worked out for the party as it is now.
	if str(shops[key].get("people", "")) != "":
		var adj := shop_adj(s, _site_town(s.stream, site), str(shops[key].people))
		if adj != int(shops[key].get("adj", 0)):
			if adj == 0:
				shops[key].erase("adj")
			else:
				shops[key].adj = adj
	return shops[key]

## Armory chat 17 (poll): each season one city with a grand bazaar in every wide stretch of country (a block of
## MERCHANT_BLOCK x MERCHANT_BLOCK regions, about what a shopkeeper's rumours cover) hosts a travelling merchant who
## sells a few very rare magic items at full price. The only place very rare magic is ever sold.
const MERCHANT_BLOCK := 11
static var _merchant_cache := {}

## The season number since the world began (0 = the first Spring).
static func season_no(s: Dictionary) -> int:
	return int((GameCalendar.day(s) - 1) / GameCalendar.season_days(s))

## The city that hosts season `n`'s travelling merchant in town `t`'s stretch of country (NO_TOWN if it has no
## city with a grand bazaar).
static func season_merchant(st: Dictionary, n: int, t: Vector2i) -> Vector2i:
	var rg := _region_of(t)
	var b := Vector2i(floori(float(rg.x) / MERCHANT_BLOCK), floori(float(rg.y) / MERCHANT_BLOCK))
	var ck := hash([_seed(st), b, n, _below(st), _fey(st)])
	if _merchant_cache.has(ck):
		return _merchant_cache[ck]
	var cities: Array = towns_in(st, b * MERCHANT_BLOCK, b * MERCHANT_BLOCK + Vector2i(MERCHANT_BLOCK - 1, MERCHANT_BLOCK - 1)).filter(
		func(c): return town_size(st, c) == "city" and town_has(st, c, "bazaar"))
	cities.sort_custom(func(a, c): return a.x < c.x or (a.x == c.x and a.y < c.y))
	var out := NO_TOWN
	if not cities.is_empty():
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([_seed(st), b, n, "merchant"])
		out = cities[rng.randi() % cities.size()]
	if _merchant_cache.size() > 256:
		_merchant_cache.clear()
	_merchant_cache[ck] = out
	return out

## The very rare items the season's travelling merchant brings (3 to 5, one of each; never scrolls or legendary).
static func merchant_wares(st: Dictionary, n: int, t: Vector2i) -> Array:
	var pool: Array = []
	for d in Data.items.values():
		if str(d.get("rarity", "")) == "very_rare" and Inventory.lootable(d) and not d.has("scroll") and int(d.get("price", 0)) > 0:
			pool.append(str(d.id))
	pool.sort()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([_seed(st), t.x, t.y, n, "wares"])
	var out: Array = []
	for i in rng.randi_range(3, 5):
		if pool.is_empty():
			break
		out.append(pool.pop_at(rng.randi() % pool.size()))
	return out

## Puts this season's travelling merchant's wares in bazaar `sh` of town `t` (or takes last season's away).
static func season_stock(s: Dictionary, sh: Dictionary, t: Vector2i) -> void:
	var n := season_no(s)
	if int(sh.get("vr_season", -1)) == n:
		return
	for id in sh.get("vr_items", []):
		sh.stock.erase(id)
		sh.qty.erase(id)
	sh.erase("vr_items")
	sh.erase("merchant")
	sh.vr_season = n
	if season_merchant(s.stream, n, t) != t:
		return
	var wares := merchant_wares(s.stream, n, t)
	for id in wares:
		if not id in sh.stock:
			sh.stock.append(id)
		sh.qty[id] = 1
	sh.vr_items = wares
	sh.merchant = true

## The stock of a pedlar's cart or a hermit's herbs (a site of kind "pitch"): a few common goods picked for the
## world seed and the place, a few of each, bought back at 40%.
static func pitch_shop(st: Dictionary, site: Dictionary) -> Dictionary:
	var kind := str(site.shop)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([_seed(st), str(site.get("key", "")), kind, "pitch"])
	for i in 3:
		rng.randi()
	var stock: Array = []
	var qty := {}
	if kind == "herbalist":
		for id in Sites.HERBS:
			if not Data.item(id).is_empty():
				stock.append(id)
				qty[id] = rng.randi_range(2, 4) if id == "potion_healing" else rng.randi_range(1, 2)
	else:
		var all: Array = Inventory.shop_stock("general", "common").filter(func(id): return int(Data.item(str(id)).get("price", 0)) <= 2500 and not Inventory.is_magic(Data.item(str(id))))
		all.sort()
		StructureBuilder.shuffle(all, rng)
		for id in all.slice(0, 10):
			stock.append(id)
			qty[id] = rng.randi_range(1, 4)
		for id in ["rations", "torch", "rope_hempen"]:
			if not Data.item(id).is_empty() and not id in stock:
				stock.append(id)
				qty[id] = rng.randi_range(2, 6)
	return {"open": true, "kind": kind, "name": str(site.name), "markup": 100, "buyback": 40, "magic_buyback": 25, "magic_max": "common",
		"stock": stock, "qty": qty, "town": ""}

## A night market's hours (world generation 6, tiefling towns): 20:00 to 05:00, and new goods every 3 days.
const NIGHT_OPENS := 20
const NIGHT_CLOSES := 5
const NIGHT_RESTOCK := 3

static func night_open(s: Dictionary) -> bool:
	var h := GameCalendar.hour(s)
	return h >= NIGHT_OPENS or h < NIGHT_CLOSES

## Which stock a night market has out now: it changes every NIGHT_RESTOCK days, counted from the evening it opens
## (so one night's trade never changes at midnight).
static func night_period(s: Dictionary) -> int:
	var t := GameCalendar.abs_time(s) - NIGHT_OPENS * GameCalendar.HOUR
	return int(floor(float(t) / (GameCalendar.DAY * NIGHT_RESTOCK)))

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
## Whether town t has a town wall: a city of a people who wall their cities (TownPeoples rule "walls"), unless the DM
## stamped it with a wall or without one (armory chat 21; a people with a planned layout keeps its own plan).
static func town_walls(st: Dictionary, t: Vector2i) -> bool:
	var stamped := PlacePaint.town_at(st, t)
	var wl := str(stamped.get("walls", "auto")) if not stamped.is_empty() else "auto"
	if wl == "on":
		return true
	if wl == "off":
		return false
	return town_size(st, t) == "city" and TownPeoples.has_rule(town_people(st, t), "walls")

static func town_size(st: Dictionary, t: Vector2i) -> String:
	if t == first_town(st):
		return "town"
	var pin := LandPaint.town_pin_at(st, t)
	if not pin.is_empty() and str(pin.size) != "":
		return str(pin.size)   # (armory chat 20: kept as it was before the paint; chat 21: a stamped town's size, "" = the generator's pick)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([_seed(st), t.x, t.y, "size"])
	if _fey(st):
		# The Feywild: a moon-gate's court is a city; elsewhere hamlets and glades, and now and then a court.
		if Feywild.court_under(st, _region_of(t)) == t:
			return "city"
		var rf := rng.randf()
		return "city" if rf < 0.22 else ("village" if rf < 0.62 else "town")
	if _below(st):
		# Few and far between below, and the ones there are mostly grown big.
		var rb := rng.randf()
		return "city" if rb < 0.45 else ("village" if rb < 0.6 else "town")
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
	if not peoples_on(st):
		return out
	# World generation 5: the town's people changes some buildings (TownPeoples.block_kind), the same way for
	# every chunk of the town.
	var people := town_people(st, t)
	for i in out.size():
		var rr := RandomNumberGenerator.new()
		rr.seed = hash([_seed(st), t.x, t.y, str(out[i]), "blockroll"])
		out[i] = TownPeoples.block_kind(people, str(out[i]), size == "village", rr.randf())
	# A city's market quarter: in each chunk one house is a shop run by another people.
	if size == "city":
		var houses: Array = []
		for i in out.size():
			if out[i] == "house":
				houses.append(i)
		var others: Array = TownPeoples.ids_for(gen(st)).filter(func(id): return id != people and str(TownPeoples.info(id).get("quarter", "")) != "")
		if not houses.is_empty() and not others.is_empty():
			var qr := RandomNumberGenerator.new()
			qr.seed = hash([_seed(st), t.x, t.y, rel.x, rel.y, "quarter"])
			var hi: int = houses[qr.randi() % houses.size()]
			var who: String = others[qr.randi() % others.size()]
			out[hi] = "%s@%s" % [str(TownPeoples.info(who).quarter), who]
	# Armory chat 6: with firearms on (a DM switch), a town now and then has a gunsmith in place of a house; cities more often.
	if Inventory.firearms_on and size in ["town", "city"]:
		var gr := RandomNumberGenerator.new()
		gr.seed = hash([_seed(st), t.x, t.y, rel.x, rel.y, "gunsmith"])
		if gr.randf() < (0.12 if size == "city" else 0.04):
			for i in out.size():
				if out[i] == "house":
					out[i] = "gunsmith"
					break
	# Armory chat 29: a siege works in place of a house, in some city chunks and now and then in a dwarf or duergar town
	# (the forts of the world).
	var fort := people in ["dwarf", "duergar"]
	if size == "city" or (fort and size == "town"):
		var sr := RandomNumberGenerator.new()
		sr.seed = hash([_seed(st), t.x, t.y, rel.x, rel.y, "siege_works"])
		if sr.randf() < (0.15 if size == "city" else 0.08):
			for i in out.size():
				if out[i] == "house":
					out[i] = "siege_works"
					break
	return out

## Whether town `t` has a building of kind `kind` ("magic", "bazaar", "smithy"...).
static func town_has(st: Dictionary, t: Vector2i, kind: String) -> bool:
	for rel in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
		for b in town_blocks(st, t, rel):
			if block_kind_of(str(b)) == kind:
				return true
	return false

## The rarest magic town `t` sells (armory chat 17): common and uncommon in villages and towns (a village near
## the start only common), rare in a city's curio shop from danger 5 and always in its grand bazaar (`bazaar`).
## Very rare magic is only at the season's travelling merchant (season_merchant); legendary is never sold.
static func town_magic_max(st: Dictionary, t: Vector2i, bazaar := false) -> String:
	var d := _town_danger(st, t)
	var size := town_size(st, t)
	var i := 1
	if bazaar or (size == "city" and d >= 5):
		i = 2
	elif size == "village" and d < 5:
		i = 0
	# World generation 6: a people may cap it (halflings sell nothing above uncommon).
	if not bazaar and peoples_on(st):
		var cap := TownPeoples.max_rarity(town_people(st, t))
		if cap != "":
			i = mini(i, Inventory.RARITIES.find(cap))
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
	return ring_danger(st, _town_centre(st, t))

static func _town_centre(st: Dictionary, t: Vector2i) -> Vector2:
	return Vector2(t * MapStream.CHUNK) + Vector2(MapStream.CHUNK, MapStream.CHUNK)

## Town `t`'s list of scrolls as its curio shop (or, `bazaar`, its grand bazaar) opens, {spell id: how many}
## (the same every time for a world; {} when the town has no such shop). A curio shop lists 6 to 10 spells (a
## village's 4 to 7), a grand bazaar 14 to 20, leaning to the highest levels it sells.
static func town_scrolls(st: Dictionary, t: Vector2i, bazaar := false, people := "") -> Dictionary:
	if not town_has(st, t, "bazaar" if bazaar else "magic"):
		return {}
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([_seed(st), t.x, t.y, "bazaar_scrolls" if bazaar else "scrolls"])
	var n := rng.randi_range(14, 20) if bazaar else (rng.randi_range(4, 7) if town_size(st, t) == "village" else rng.randi_range(6, 10))
	# World generation 5: a people's curio shop leans to its own magic (elves: druid, ranger, enchantment and
	# divination). A curio shop in a market quarter has its own people; otherwise the town's.
	if bazaar:
		people = ""
	elif people == "" and peoples_on(st):
		people = _curio_people(st, t)
	var bias: Dictionary = TownPeoples.info(people).get("scroll_bias", {}) if people != "" and peoples_on(st) else {}
	# World generation 6: the first draws after a seed track the seed, and so which people hold the town, which
	# smothered a people's lean; a leaning shop's draws start further on. (Human shelves stay as they were.)
	if gen(st) >= 6 and not bias.is_empty():
		for i in 3:
			rng.randi()
	return Inventory.roll_scrolls(rng, town_magic_max(st, t, bazaar), n, town_scroll_top(st, t, bazaar), bazaar, bias)

## The people running town `t`'s curio shop: a market quarter's, else the town's.
static func _curio_people(st: Dictionary, t: Vector2i) -> String:
	for rel in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
		for b in town_blocks(st, t, rel):
			if block_kind_of(str(b)) == "magic" and block_people_of(str(b)) != "":
				return block_people_of(str(b))
	return town_people(st, t)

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
			var t := region_town(st, r0 + Vector2i(dx, dy))
			if t != NO_TOWN and t != t0:
				out.append(t)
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
	# Armory chat 17: shops stop at rare magic, so scrolls above 5th level are never sold (hoards and the casters who know them).
	if lv > int(Inventory.SCROLL_TOP.get("rare", 5)):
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
		return "\"A scroll of %s? Try the %s in %s, about %s ft to the %s%s.\"" % [nm, shop_nm, tn, Inventory._thousands(feet), _compass(d), in_region(st, wp + d)]
	if lv >= 6:
		return "\"A scroll of %s? Only the grand bazaars of the far cities deal in magic like that, and none near here has one. Look in old hoards, or in the packs of the casters who know it.\"" % nm
	return "\"A scroll of %s? Nobody sells one for miles around. Look in old chests, or in the packs of the casters who know it.\"" % nm

## "north-east" and the like for a direction on the map (y grows southwards).
static func _compass(d: Vector2) -> String:
	var names := ["east", "south-east", "south", "south-west", "west", "north-west", "north", "north-east"]
	var a := fposmod(atan2(d.y, d.x), TAU)
	return names[int(round(a / (TAU / 8.0))) % 8]

## Whether creature `c` stands in an inn (a lizardfolk shaman's hut counts: world generation 6).
static func at_inn(s: Dictionary, c: Dictionary) -> bool:
	return c.get("pos", null) is Vector2i and str(site_at(s, c.pos).get("kind", "")) in ["inn", "shaman"]

# ================================================================ who sees whom, and fights that start themselves

## A controlled mount has no place of its own in the order: it is in the fight when its rider is (and so can't
## walk about freely, or join with a second turn, while the rider fights).
static func in_fight(s: Dictionary, c: Dictionary) -> bool:
	if not s.get("in_combat", false):
		return false
	var id := str(c.get("id", ""))
	if str(c.get("rider", "")) != "" and str(c.get("mount_mode", "controlled")) == "controlled":
		var r: Dictionary = s.combatants.get(str(c.rider), {})
		if str(r.get("mount", "")) == id and not r.get("dead", false):
			id = str(r.id)
	return id in s.get("order", [])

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
	# (Bandits at a toll who are still talking, c.parley, are nobody's enemy yet: see Sites.)
	return eng.all_combatants().filter(func(c): return str(c.get("team", "")) == "enemy" and c.has("pos") and eng.alive(c) and int(c.get("hp", 0)) > 0 and not c.get("parley", false))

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
	# A monster's hit points as of the last look: losing some means someone attacked it. So does being shot at
	# or made to save by a party creature, hit or miss (EngineBase.adv_struck).
	var hurt := {}
	var strikers := {}   # the party creatures who did it
	for o in foes:
		var by := str(o.get("adv_struck", ""))
		if int(o.hp) < int(o.get("adv_hp", o.hp)) or by != "":
			hurt[o.id] = true
		if by != "":
			strikers[by] = true
		o.adv_hp = int(o.hp)
		o.erase("adv_struck")
	if s.get("in_combat", false):
		if not s.get("fight_only", false):
			return {}
		# An orc pit bout (TownRules) is one against one: nobody else joins it.
		if not s.get("bout", {}).is_empty():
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
	# When one of the party attacked them, the whole party is in it, however far off or spread out. Otherwise the
	# party members who can see one of them or are seen by one; a fallen one close by is in it too.
	var near := false
	for p in party:
		var joins: bool = strikers.has(p.id) or (not strikers.is_empty() and not eng.in_rope(p))
		for o in foe_list:
			if joins:
				break
			var d: Vector2i = o.pos - p.pos
			if notices(eng, p, o) or notices(eng, o, p) or (int(p.hp) <= 0 and maxi(absi(d.x), absi(d.y)) <= SIGHT):
				joins = true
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
	# (Armory chat 27: a shelter the party built, a roof or a lean-to, counts too.)
	# (Armory chat 28: so does the party's own stronghold, staffed and undamaged.)
	if long and str(s.stream.get("rest", "safe")) == "inn" and not party.any(func(p): return at_inn(s, p)) and not Sites.at_camp(s) and not MapObjects.BLD.party_sheltered(eng) \
			and MapObjects.HOLD.party_home(eng).is_empty():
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
			visit(st, t)   # road travel can bring the party back here
			var names: Array = []
			for site in st.get("sites", []):
				if str(site.get("town", "")) == town_name(st, t) and not str(site.name) in names:
					names.append(str(site.name))
			var size := town_size(st, t)
			var head: String = {"village": "🏘 The village of %s.", "city": "🏙 The city of %s, with a grand bazaar.", "town": "🏘 %s."}.get(size, "🏘 %s.") % town_name(st, t)
			if peoples_on(st):
				# World generation 5: who built it, and whether the party has kin here.
				var people := town_people(st, t)
				var blurb := str(TownPeoples.info(people).get("blurb", ""))
				if blurb != "":
					head += " " + blurb.substr(0, 1).to_upper() + blurb.substr(1) + "."
				if party_kin(s, people):
					head += " Kin of yours live here: %d%% off in its shops." % TownPeoples.kin_discount()
				elif TownPeoples.has_rule(people, "outsiders") and not town_friend(st, t):
					head += " Outsiders pay %d%% more here until they've done the town a service." % TownPeoples.outsider_markup()
				# World generation 10: an eladrin court's season, its favour, and the courts' anger.
				if TownPeoples.has_rule(people, "fey_court") and Feywild.on(st):
					head += " " + Feywild.court_line(s, t)
				# World generation 6: what the newer peoples' towns offer.
				if town_has(st, t, "night_market"):
					head += " Its night market trades from %02d:00 to %02d:00." % [NIGHT_OPENS, NIGHT_CLOSES]
				if TownPeoples.has_rule(people, "fighting_pit"):
					head += " Fighters bet on bouts in its pit."
				if TownPeoples.has_rule(people, "tool_training"):
					head += " Its master tinker teaches tools."
				if TownPeoples.has_rule(people, "poison_trade"):
					head += " Its apothecary deals in poisons, and pays well for venom."
				if TownPeoples.has_rule(people, "gem_trade"):
					head += " Its traders pay over the odds for gems and art."
				if TownPeoples.has_rule(people, "forge_tithe"):
					head += " Its forges work iron cheaply for those who carry the ore."
				if TownPeoples.has_rule(people, "shaman_hut"):
					head += " There is no inn: travellers rest in the shaman's hut."
				if TownPeoples.has_rule(people, "clan_colour"):
					var clan := clan_colour(st, t)
					head += " Its banners are %s: a %s clan." % [str(clan.name), str(clan.name)]
			if size == "city" and season_merchant(st, season_no(s), t) == t:
				head += " A travelling merchant with very rare wares has a stall in the grand bazaar this season."
			var under := assault_state(st, t) == "on"
			if under:
				var band := GameCalendar.raid_theme(str(assault_rec(st, t).get("band", "")))
				out.append("[color=#ff9c8f][b]🔥 %s is under attack![/b] %s are in the streets and the roofs are burning. The watch is fighting: help them drive the raiders out.[/color]" % [
					town_name(st, t), str(band.get("name", "Raiders"))])
			out.append("[color=#ffd166][b]%s[/b] %s%s[/color]" % [head, "The town watch keeps these streets and the roads round them." if not under else "Its shops and inn stay open for those brave enough.",
				(" Here: %s. Walk inside a shop to trade; rest at the inn." % ", ".join(names)) if not names.is_empty() else ""])
	# A night market walked into by day: shut until evening.
	var shut := ""
	for p in party:
		var site := site_at(s, p.pos)
		if str(site.get("shop", "")) == "night" and not night_open(s):
			shut = str(site.get("key", ""))
	if shut != str(st.get("seen_shut", "")):
		st.seen_shut = shut
		if shut != "":
			out.append("[color=#a59cb5]🌙 The night market's stalls are shuttered. It opens at %02d:00 and trades until %02d:00.[/color]" % [NIGHT_OPENS, NIGHT_CLOSES])
	var dl := danger_world(st, wp)
	# Generation 2: the named land the party walks into, every time they cross into another.
	var rid := name_id(st, wp) if tkey == "" else str(st.get("seen_region", ""))
	if rid != "" and rid != str(st.get("seen_region", "")):
		st.seen_region = rid
		var nm := name_at(st, wp)
		out.append("[color=#9fd3a8]🧭 You enter %s (%s, danger %d).[/color]" % [nm.substr(0, 1).to_upper() + nm.substr(1), land_word(st, wp), dl])
	# Generation 3: the road the party sets foot on, once per road: the towns it joins and how far they are.
	if tkey == "" and roads_on(st):
		var gr: PackedByteArray = s.get("ground", PackedByteArray())
		var li: int = lead.pos.y * int(s.w) + lead.pos.x
		if gr.size() == int(s.w) * int(s.h) and gr[li] in [MapGenerator.G_ROAD, MapGenerator.G_COBBLE, MapGenerator.G_FLAG, MapGenerator.G_PLANK]:
			var e := road_at(st, wp)
			if not e.is_empty() and str(e.key) != str(st.get("seen_road", "")):
				st.seen_road = str(e.key)
				var sp: float = _road_nearest(e, wp)[1]
				var lines := _sign_text(st, _towns_ahead(st, e, sp, true) + _towns_ahead(st, e, sp, false), wp)
				out.append("[color=#d9c08a]🛣 %s%s.[/color]" % [road_title(st, e), (": " + "; ".join(lines)) if not lines.is_empty() else ""])
	var was := int(st.get("seen_danger", 1))
	if dl != was and _fey(st):
		# The Feywild: the world above's danger at this spot, one more.
		st.seen_danger = dl
		out.append("[color=%s]%s Danger level %d in the Feywild (one more than the world above here). Monsters here are built for level-%d adventurers.[/color]" % [
			"#ff9c8f" if dl > was else "#a59cb5", "⚠" if dl > was else "", dl, dl])
	elif dl != was and _below(st):
		# The realms below: danger by depth, the same however the party came.
		st.seen_danger = dl
		out.append("[color=%s]%s Danger level %d in %s.[/color]" % ["#ff9c8f" if dl > was else "#a59cb5", "⚠" if dl > was else "", dl, Realms.name_of(str(st.realm))])
	elif dl != was and landforms_on(st):
		# Generation 4: the land shapes danger, so say why.
		st.seen_danger = dl
		var why := danger_reasons(st, wp)
		if dl > was:
			out.append("[color=#ff9c8f]⚠ Danger level %d (%d ft from where you set out%s). Monsters here are built for level-%d adventurers.[/color]" % [dl, int(wp.distance_to(_home(st))) * 5, (": " + why) if why != "" else "", dl])
		else:
			out.append("[color=#a59cb5]Danger level %d: safer ground%s.[/color]" % [dl, (" (" + why + ")") if why != "" else ", nearer to where you set out"])
	elif dl != was:
		st.seen_danger = dl
		if dl > was:
			out.append("[color=#ff9c8f]⚠ Danger level %d: about %d ft from where you set out. Monsters here are built for level-%d adventurers.[/color]" % [dl, int(wp.distance_to(_home(st))) * 5, dl])
		else:
			out.append("[color=#a59cb5]Danger level %d: safer ground, nearer to where you set out.[/color]" % dl)
	return out

# ================================================================ calmer wilds, the town watch, towns under attack

## Pacing of the wilds (state.stream.pace; maps made before it was kept are pace 1). Pace 2, new adventures: the
## first danger ring runs CALM_HOME squares further out, and lairs a low-level party can take on (goblin camps,
## spider nests, barrows) stand nearer home (Lairs). On every map: wandering groups are spaced out, one to a
## 3 × 3 block of chunks at most and never beside a lair, so two of them never pile into one fight;
## half as many walk calm ground; none start within a town's watch (wild_chance).
## Pace 3: small sites (camps, shrines) beside a road no longer stand on it (Sites._keep_road).
const PACE := 3
const CALM_HOME := 90.0      # pace 2: squares the first danger ring reaches further (danger 1 out to 750 ft, not 300)
const WILD_SPREAD := 1.6     # how much likelier a group is in a chunk that may hold one (most may not)
const WILD_MAX := 0.85
const CALM_DANGER := 2       # at or below this danger, half as many wandering groups
const WATCH_R := 30          # squares round a town's streets that its watch keeps (150 ft; a city's 40 more)
const WATCH := {"village": 2, "town": 3, "city": 4}   # guards who turn out to a fight in reach (two more in an assault)
const ASSAULT_CHANCE := 0.18
## Raiding bands (GameCalendar.RAIDS) that attack towns.
const ASSAULT_BANDS := ["goblins", "orcs", "gnolls", "bandits", "lizards", "kobolds", "giants", "cult", "skies"]
## The town chunks (from its north-west one) the attackers hold; every chunk of the town burns.
const ASSAULT_CHUNKS := [Vector2i(1, 0), Vector2i(0, 1)]

static func pace(st: Dictionary) -> int:
	return int(st.get("pace", 1))

## The towns whose watch might reach world point wp: the first town's, and those of wp's region and the ones round it.
static func _towns_round(st: Dictionary, wp: Vector2) -> Array:
	var out: Array = []
	var t0 := first_town(st)
	if t0 != NO_TOWN:
		out.append(t0)
	var r0 := _region_of(_chunk_of(wp))
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var t := region_town(st, r0 + Vector2i(dx, dy))
			if t != NO_TOWN and not t in out:
				out.append(t)
	return out

## The ground town t's watch keeps (world cells): its streets and WATCH_R squares round them (more round a city).
static func watch_rect(st: Dictionary, t: Vector2i) -> Rect2:
	var C := MapStream.CHUNK
	return Rect2(Vector2(t * C), Vector2(2 * C, 2 * C)).grow(float(WATCH_R + (10 if town_size(st, t) == "city" else 0)))

## The town whose watch keeps world point wp (NO_TOWN when none does).
static func watch_town(st: Dictionary, wp: Vector2) -> Vector2i:
	if not bool(st.get("adv", false)):
		return NO_TOWN
	for t in _towns_round(st, wp):
		if watch_rect(st, t).has_point(wp):
			return t
	return NO_TOWN

## Whether any of chunk ck lies in a town's watch.
static func watched_chunk(st: Dictionary, ck: Vector2i) -> bool:
	var C := MapStream.CHUNK
	var r := Rect2(Vector2(ck * C), Vector2(C, C))
	for t in _towns_round(st, r.get_center()):
		if watch_rect(st, t).intersects(r):
			return true
	return false

## Chunk ck's seeded draw for wandering groups (0..1): of each 3 × 3 block round a chunk, only the one with the
## highest draw may hold a group.
static func _wild_draw(st: Dictionary, ck: Vector2i) -> float:
	return float(absi(hash([_seed(st), ck.x, ck.y, "wild draw"])) % 100003) / 100003.0

## The chance that wild chunk ck holds a wandering group, from the stream's own chance `base` (state.stream.foes, or
## more in the realms below): 0 in a town's watch, beside a lair, or where a neighbour draws higher;
## halved on calm ground (danger CALM_DANGER or less) on the surface.
static func wild_chance(st: Dictionary, ck: Vector2i, base: float) -> float:
	if base <= 0.0:
		return 0.0
	if not _below(st) and watched_chunk(st, ck):
		return 0.0
	var mine := _wild_draw(st, ck)
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if dx == 0 and dy == 0:
				continue
			var n := ck + Vector2i(dx, dy)
			var d := _wild_draw(st, n)
			if d > mine or (d == mine and _vless(ck, n)):
				return 0.0
			if not Lairs.at_chunk(st, n).is_empty():
				return 0.0
	var c := minf(WILD_MAX, base * (2.0 if _below(st) else WILD_SPREAD))
	if not _below(st) and danger_chunk(st, ck) <= CALM_DANGER:
		c *= 0.5
	return c

## Who stands in town t's watch, by its people and its danger: [the one in charge, the rest].
static func watch_mids(st: Dictionary, t: Vector2i) -> Array:
	var lvl := danger_world(st, _town_centre(st, t))
	match town_people(st, t) if peoples_on(st) else "":
		"drow":
			return ["drow_elite_warrior" if lvl >= 5 else "drow", "drow"]
		"duergar":
			return ["duergar", "duergar"]
		"deep_gnome":
			return ["deep_gnome", "deep_gnome"]
	if lvl >= 9:
		return ["knight", "veteran"]
	if lvl >= 4:
		return ["veteran", "guard"]
	return ["guard", "guard"]

## Server, in a fight: a town's watch turns out when a party member in the fight stands within its reach. A few
## guards (WATCH by the town's size, two more while it is under attack) come running in from the streets and fight
## beside the party (AI, team "party", c.town_guard = the town's key). Once a fight; they go back to their posts
## when it ends (watch_after_fight), and any who fell are replaced: the town is never the worse for a fight.
## Returns the new guards' ids.
static func watch_turn_out(eng: CombatEngine) -> Array:
	var s: Dictionary = eng.s
	var ids: Array = []
	if not on(s) or not s.get("in_combat", false) or not (s.get("bout", {}) as Dictionary).is_empty():
		return ids
	var st: Dictionary = s.stream
	if not s.get("watch_fight", null) is Dictionary:
		s.watch_fight = {}
	for p in _party(eng):
		if str(p.get("kind", "")) != "pc" or not in_fight(s, p):
			continue
		var wp := Vector2(p.pos + Vector2i(int(st.ox), int(st.oy))) + Vector2(0.5, 0.5)
		var t := watch_town(st, wp)
		if t == NO_TOWN:
			continue
		var key := "%d,%d" % [t.x, t.y]
		if s.watch_fight.has(key):
			continue
		s.watch_fight[key] = true
		var got := _muster_watch(eng, t, p)
		if got.is_empty():
			continue
		ids.append_array(got)
		eng.log_line("[color=#ffd166]🛡 The watch of %s turns out: %d %s run in to fight beside you.[/color]" % [town_name(st, t), got.size(), "guard" if got.size() == 1 else "guards"])
	return ids

static func _muster_watch(eng: CombatEngine, t: Vector2i, p: Dictionary) -> Array:
	var st: Dictionary = eng.s.stream
	var key := "%d,%d" % [t.x, t.y]
	var n := int(WATCH.get(town_size(st, t), 3)) + (2 if assault_state(st, t) == "on" else 0)
	var mids := watch_mids(st, t)
	var o := Vector2i(int(st.ox), int(st.oy))
	# They come from the streets: a little way from the party member, towards the middle of town.
	var dir := (_town_centre(st, t) - Vector2(o)) - Vector2(p.pos)
	dir = dir.normalized() if dir.length() > 0.5 else Vector2.RIGHT
	var anchor: Vector2i = p.pos + Vector2i((dir * 5.0).round())
	var tn := town_name(st, t)
	var ids: Array = []
	for i in n:
		var gd: Dictionary = CombatantFactory.from_monster(eng.new_id("m"), str(mids[0] if i == 0 else mids[1]))
		if gd.is_empty():
			continue
		var spot: Vector2i = eng._free_spot_near(anchor + Vector2i(i % 3 - 1, i / 3), int(gd.get("sz", 1)), false)
		if spot.x < 0 or eng.cell(spot) == EngineBase.WATER:
			continue
		gd.pos = spot
		gd.team = "party"
		gd.ai = true
		gd.town_guard = key
		gd.name = ("Sergeant of the %s watch" % tn) if i == 0 else ("%s guard %d" % [tn, i])
		eng.s.combatants[gd.id] = gd
		ids.append(str(gd.id))
	return ids

## Server, out of a fight: the watch goes back to its posts (its guards leave the map; those who fell are replaced).
static func watch_after_fight(eng: EngineBase) -> Array:
	var lines: Array = []
	var s: Dictionary = eng.s
	if s.get("in_combat", false) or not on(s):
		return lines
	s.erase("watch_fight")
	var fell := {}
	var back := {}
	for c in eng.all_combatants().duplicate():
		var k := str(c.get("town_guard", ""))
		if k == "":
			continue
		back[k] = true
		if not eng.alive(c) or int(c.get("hp", 0)) <= 0 or c.get("dead", false):
			fell[k] = int(fell.get(k, 0)) + 1
		s.combatants.erase(c.id)
		s.order.erase(c.id)
	for k in back:
		var p: PackedStringArray = str(k).split(",")
		var tn := town_name(s.stream, Vector2i(int(p[0]), int(p[1])))
		lines.append("[color=#a59cb5]🛡 The watch of %s goes back to its posts%s.[/color]" % [tn,
			(": %d fell, and others take their places" % int(fell[k])) if fell.has(k) else ""])
	return lines

## Whether town t is found under attack the first time the party comes near it: some towns (ASSAULT_CHANCE) past
## the first danger ring, on the surface, never the first town.
static func assault_planned(st: Dictionary, t: Vector2i) -> bool:
	if t == NO_TOWN or not bool(st.get("adv", false)) or t == first_town(st) or _below(st) or _fey(st):
		return false
	if ring_danger(st, _town_centre(st, t)) < 2:
		return false
	return float(absi(hash([_seed(st), t.x, t.y, "assault"])) % 10007) / 10007.0 < ASSAULT_CHANCE

## Town t's assault record ({} when it was never attacked): {"s": "on" / "won", "band" (GameCalendar.RAIDS id),
## "seen" (town chunks, "x,y" from its north-west one, that have come onto the map), "groups" (attacking bands
## that have come), "quest" (the defence quest's id, once the watch captain has called for help)}.
static func assault_rec(st: Dictionary, t: Vector2i) -> Dictionary:
	if _below(st) or _fey(st):
		return {}   # (only towns on the surface are attacked)
	var a = st.get("assaults", null)
	var r = a.get("%d,%d" % [t.x, t.y], null) if a is Dictionary else null
	return r if r is Dictionary else {}

static func assault_state(st: Dictionary, t: Vector2i) -> String:
	return str(assault_rec(st, t).get("s", ""))

## The band that attacks town t: one that fits the land round it and the town's danger.
static func _assault_band(st: Dictionary, t: Vector2i) -> String:
	var lvl := danger_world(st, _town_centre(st, t))
	var party: Array = []
	for i in maxi(1, int(st.get("psize", 4))):
		party.append({"level": lvl})
	var opts: Array = GameCalendar.raid_options(chunk_habitat(st, t + Vector2i(-1, 0)), party).filter(func(r): return str(r.id) in ASSAULT_BANDS)
	if opts.is_empty():
		return "bandits"
	return str(opts[absi(hash([_seed(st), t.x, t.y, "band"])) % opts.size()].id)

## Town chunk ck coming onto the map: if its town is (now found) under attack, what that chunk holds:
## {"foes": [{"mid", "pos", "group", "assault"}] (chunk cells; in ASSAULT_CHUNKS only), "fires": [chunk cells]}.
## Only the first time each chunk comes; nothing once the town is saved.
static func assault_group(st: Dictionary, ck: Vector2i, ch: Dictionary) -> Dictionary:
	var out := {"foes": [], "fires": []}
	var t := town_of(st, ck)
	if t == NO_TOWN:
		return out
	var tkey := "%d,%d" % [t.x, t.y]
	var rec := assault_rec(st, t)
	if rec.is_empty():
		if tkey in st.get("visited", []) or not assault_planned(st, t):
			return out
		if not st.get("assaults", null) is Dictionary:
			st.assaults = {}
		rec = {"s": "on", "band": _assault_band(st, t), "seen": [], "groups": 0}
		st.assaults[tkey] = rec
		out.begun = true
	if str(rec.get("s", "")) != "on":
		return out
	var rel := ck - t
	var rk := "%d,%d" % [rel.x, rel.y]
	if not rec.get("seen", null) is Array:
		rec.seen = []
	if rk in rec.seen:
		return out
	rec.seen.append(rk)
	var C := MapStream.CHUNK
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([_seed(st), ck.x, ck.y, "assault"])
	# Fires: against the walls of houses, in the open, a few squares apart; not inside a shop or the inn.
	var cells: PackedByteArray = ch.cells
	var spots: Array = []
	for y in range(1, C - 1):
		for x in range(1, C - 1):
			if cells[y * C + x] != EngineBase.FLOOR:
				continue
			var q := Vector2i(x, y)
			if ch.get("sites", []).any(func(si): return (si.rect as Rect2i).has_point(q)):
				continue
			for dv in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if cells[(y + dv.y) * C + x + dv.x] == EngineBase.WALL:
					spots.append(q)
					break
	StructureBuilder.shuffle(spots, rng)
	for q in spots:
		if out.fires.size() >= 3:
			break
		if out.fires.all(func(f): return maxi(absi(f.x - q.x), absi(f.y - q.y)) >= 4):
			out.fires.append(q)
	if rel in ASSAULT_CHUNKS:
		var theme := GameCalendar.raid_theme(str(rec.get("band", "bandits")))
		var lvl := danger_world(st, _town_centre(st, t))
		var party: Array = []
		for i in maxi(1, int(st.get("psize", 4))):
			party.append({"level": lvl})
		var ex: Array = []
		for m in Data.monsters_sorted():
			if not str(m.id) in theme.get("mids", []):
				ex.append(str(m.id))
		var cfg := {"party": party, "difficulty": 1, "habitat": "town", "allow_custom": false, "max_monsters": 6, "composition": "auto",
			"no_aquatic": true, "exclude": ex, "match_habitat": false}
		var mids: Array = []
		for pk in EncounterBuilder.build(cfg, rng).get("picks", []):
			for n in int(pk.count):
				mids.append(str(pk.mid))
		if mids.is_empty():
			mids = ["bandit", "bandit", "bandit"]
		mids.sort_custom(func(a, b): return EncounterBuilder.monster_xp(Data.monster(a)) > EncounterBuilder.monster_xp(Data.monster(b)))
		for f in Sites._stand(ch, mids, Vector2i(C / 2, C / 2), "as%d,%d" % [ck.x, ck.y], {}, false, 9):
			f.assault = tkey
			out.foes.append(f)
		rec.groups = int(rec.get("groups", 0)) + 1
	return out

## Server, after every request: towns under attack. The watch captain calls for help as the party comes near (the
## defence quest, Quests.defend_quest, given at once), and when the last attacker is gone the town is saved: the
## fires go out, the town counts the party as friends, and nothing of the attack is left.
static func assault_tick(eng: EngineBase) -> Array:
	var lines: Array = []
	var s: Dictionary = eng.s
	if not on(s) or not s.stream.get("assaults", null) is Dictionary or _below(s.stream) or _fey(s.stream):
		return lines
	var st: Dictionary = s.stream
	var pcs := _party(eng).filter(func(c): return str(c.get("kind", "")) == "pc")
	for tkey in st.assaults:
		var rec = st.assaults[tkey]
		if not rec is Dictionary or str(rec.get("s", "")) != "on":
			continue
		var p: PackedStringArray = str(tkey).split(",")
		var t := Vector2i(int(p[0]), int(p[1]))
		# The captain's call, once, when a party member comes within the watch's reach.
		if str(rec.get("quest", "")) == "" and pcs.any(func(c): return watch_rect(st, t).has_point(Vector2(c.pos + Vector2i(int(st.ox), int(st.oy))))):
			var q := Quests.defend_quest(s, t)
			if not q.is_empty():
				rec.quest = str(q.id)
				Quests.list(s).append(q)
				lines.append("[color=#ff9c8f][b]📯 %s[/b] %s[/color]" % [str(q.giver_name), str(q.get("shout", ""))])
				lines.append("[color=#ffd166]📜 New quest: [b]%s[/b]. %s[/color]" % [str(q.title), str(q.goal)])
				eng.events.append({"t": "cal_alert", "text": "🔥 %s is under attack!" % town_name(st, t), "kind": "arrive"})
		if int(rec.get("groups", 0)) < ASSAULT_CHUNKS.size():
			continue
		var left := false
		for c in eng.all_combatants():
			if str(c.get("assault", "")) == str(tkey) and eng.alive(c) and int(c.get("hp", 0)) > 0 and not c.get("dead", false):
				left = true
				break
		for e in st.get("parked", []):
			if e is Dictionary and str(e.get("c", {}).get("assault", "")) == str(tkey):
				left = true
		if left:
			continue
		rec.s = "won"
		befriend(st, t)
		s.props = s.get("props", []).filter(func(pr): return str(pr.get("assault", "")) != str(tkey))
		# A defence never taken up is off the board: the town is safe now.
		Quests.list(s).assign(Quests.list(s).filter(func(q): return not (str(q.get("status", "")) == "offered" and str(q.get("target", {}).get("assault", "")) == str(tkey))))
		var band := GameCalendar.raid_theme(str(rec.get("band", "")))
		lines.append("[color=#ffd166][b]🛡 %s is saved![/b] The last of the %s are beaten. The townsfolk come out to put out the fires, and the town will remember who stood with them.[/color]" % [
			town_name(st, t), str(band.get("name", "raiders")).to_lower()])
	return lines
