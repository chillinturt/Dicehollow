class_name Sites
extends RefCounted
## Minor sites: small set pieces between the towns and lairs of an Adventure map (world generation 7), each a
## reason to step off the road.
##
## - About one wild chunk in six holds one (CHANCE, then the fit checks): never a town or the chunks beside it, a
##   lair, a start's set piece, a roadside waystation, the first map or the region the party set out in; land
##   sites stand on dry open ground clear of ridges, the beach wreck on a beach.
## - Its kind follows the place: a wrecked caravan, a bandit toll or a pedlar where a road runs through the chunk,
##   a shipwreck on the coast, and by the land elsewhere (shrines in woods, mountains and the cold; standing
##   stones in woods, badlands and the cold; farmsteads in mild country; watchtowers, campsites, hermits and
##   monster dens anywhere).
## - Everything is worked out from the world seed and the chunk, like lairs: the same site stands in the same
##   place every time, and a client can find sites for rumours and the world map without the host. What changes
##   in play is kept in state.stream.minor ({"cx,cy": {"seen", "spawned", "marked", "state", ...}}).
## - Things to use at a site are map objects read through 💬 Talk (MapObjects kinds tower_stair, shrine,
##   standing_stone, toll_post: 1 × 1 each); their buttons send the "site_use" request (see use()).
##
## Loot is the DMG's individual treasure (p.136) for the monsters there, pooled in one box: a den's in full (a
## walled hollow, fought at close quarters), an open site's graded by how much of its guard can fight back at
## range (Lairs.reach_share), like an open lair's.

const CHUNK := 20
const SITE_GEN := 7
const CHANCE := 0.33           # rolled per wild chunk; about one in six ends up with a site (many spots don't fit)
const BEACH_KEEP := 0.25       # a beach nearly always fits, so only this share of the coast's rolls stand
const FOOT := Rect2i(2, 2, 16, 16)   # the part of the chunk a land site may build on (chunk-local)
const C := Vector2i(10, 10)
const SEE := 7                 # squares from a site's middle at which the party comes upon it
const TOLL_GP := 5             # a bandit toll: this many gp per danger level
const TOLL_HAIL := 10          # squares at which the bandits call out
const TOLL_CLOSE := 3          # squares from a bandit at which an unsettled toll turns into a fight
const TOLL_TALK_FT := 40       # how far off the party can answer the bandits
const PRAY_DC := 12
const STUDY_DC := 12
const TOWER_SIGHT := 30        # squares of fog a watchtower lifts
const TOWER_FAR := 80          # squares at which its top makes out towns, lairs and sites

const FLOOR := EngineBase.FLOOR
const WALL := EngineBase.WALL
const DIFFICULT := EngineBase.DIFFICULT
const WATER := EngineBase.WATER
const PIT := EngineBase.PIT

## Site kinds: name, whether the world map marks it once seen, its object kind (the thing to use), and whether its
## guard stands on open ground (loot graded by reach).
const KINDS := {
	"watchtower": {"name": "Ruined watchtower", "map": true, "obj": "tower_stair", "blurb": "a broken tower, its stair still standing. From the top you could see for miles."},
	"shrine": {"name": "Wayside shrine", "map": true, "obj": "shrine", "blurb": "an old shrine, its offerings fresh. Someone who knows the rites might learn what its god wants."},
	"stones": {"name": "Standing stones", "obj": "standing_stone", "blurb": "a ring of old stones, carved with signs. A scholar of the arcane could read where they point."},
	"farmstead": {"name": "Abandoned farmstead", "blurb": "a farmhouse and a barn, left in a hurry. Something may have moved in."},
	"caravan": {"name": "Wrecked caravan", "open": true, "blurb": "a wagon on its side, its strongbox still under the wreck. Tracks lead off to a camp."},
	"campsite": {"name": "Sheltered campsite", "blurb": "a fire ring out of the wind, hidden from the road. A safe place to rest."},
	"hermit": {"name": "Hermit's glade", "blurb": "a hermit's camp among the herbs."},
	"pedlar": {"name": "Pedlar's pitch", "blurb": "a pedlar's cart, open for trade."},
	"den": {"name": "Monster den", "blurb": "a hollow in the rock with one way in, and something living in it."},
	"beach_wreck": {"name": "Shipwreck", "open": true, "blurb": "a ship broken on the beach, a strongbox in the hold, and things in the water that have made it theirs."},
	"toll": {"name": "Bandit toll", "open": true, "obj": "toll_post", "blurb": "armed men by the road, and a post with a price painted on it."},
	# The Feywild's own (world generation 10, Feywild).
	"unicorn": {"name": "Unicorn's glade", "map": true, "obj": "unicorn", "open": true,
		"blurb": "a misty glade ringed by mighty oaks, alive with butterflies. Something white moves among the trees: a unicorn, and this is its domain."},
	"hag_market": {"name": "Hag's market", "map": true, "obj": "hag_stall",
		"blurb": "a crooked stall hung with bottles and bones, and an old woman who smiles too widely. She sells rare things, and not always for gold."},
}
## Robbers who work a road.
const BANDITS := ["bandit", "bandit_captain", "thug", "scout"]
## Those who would wreck a caravan and camp by the spoils.
const ROBBERS := ["bandit", "bandit_captain", "thug", "scout", "goblin", "hobgoblin", "bugbear", "orc", "gnoll"]
## What dens in a hollow of rock: beasts and monsters, not people.
const DEN_TYPES := ["beast", "monstrosity", "ooze", "aberration", "giant"]
## The dead that squat in an empty house.
const SQUATTERS_DEAD := ["ghoul", "ghast", "zombie", "skeleton", "shadow", "specter"]
const STONE_NAMES := ["Seven", "Leaning", "Whispering", "Grey", "Dancing", "Hollow", "Nine", "Sleeping"]
const HERBS := ["potion_healing", "antitoxin", "healers_kit", "herbalism_kit"]
## Who a shrine's god sets the faithful against, by the land it stands in.
const FOES_OF := {"graveyard": ["undead"], "swamp": ["undead", "aberration"], "mountain": ["giant", "monstrosity"], "arctic": ["giant", "undead"],
	"badlands": ["monstrosity", "fiend"], "forest": ["monstrosity", "undead"]}
const SERVANTS := ["a figure of morning light", "a white hind with eyes like lamps", "a voice like a struck bell", "an old traveller who casts no shadow",
	"a great grey owl that speaks", "a child crowned with leaves"]

static var _cache := {}

# ================================================================ where sites are

static func on(st: Dictionary) -> bool:
	return bool(st.get("adv", false)) and Adventure.gen(st) >= SITE_GEN and not Adventure._below(st)

static func _world_key(st: Dictionary) -> Array:
	return [Adventure._seed(st), st.get("home", null), st.get("first", null), st.get("start", null), Adventure.gen(st), Adventure._base(st), Adventure.pace(st)]

static func key_of(ck: Vector2i) -> String:
	return "%d,%d" % [ck.x, ck.y]

## Whether chunk ck is wild ground a site could stand in: no town there or beside it, no lair, no start's set
## piece, no roadside waystation, off the first map and out of the region the party set out in, and land whose
## look is open country (not a cave, not the open sea).
static func wild(st: Dictionary, ck: Vector2i) -> bool:
	if Adventure.site_of(st, ck) != "" or Adventure._over_first(st, ck):
		return false
	if Adventure._region_of(ck) == Adventure._region_of(Adventure._chunk_of(Adventure._home(st))):
		return false
	if WorldSpec.quiet_region(st, Adventure._region_of(ck)):
		return false
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if Adventure.town_of(st, ck + Vector2i(dx, dy)) != Adventure.NO_TOWN:
				return false
	if not Lairs.at_chunk(st, ck).is_empty() or not Landmarks.at_chunk(st, ck).is_empty():
		return false
	if str(Adventure.terrain_info(Adventure.land_terrain(st, ck)).get("layout", "")) != "outdoor":
		return false
	var terr := Adventure.chunk_terrain(st, ck)
	if terr in ["ocean", "islands", "underdark", "town"]:
		return false
	return Adventure.road_way(st, ck).is_empty()

## The site of chunk ck ({} when it has none): {"key" ("cx,cy"), "kind", "ck", "name", "danger", "land", "road"
## (a road runs through the chunk), "rect" (world cells), "at" (chunk cell: a beach wreck's sand), "deity" (a
## shrine's god), "seed"}.
static func at_chunk(st: Dictionary, ck: Vector2i) -> Dictionary:
	if not on(st):
		return {}
	var key := hash(_world_key(st) + [ck])
	if _cache.has(key):
		return _cache[key]
	var out := _place(st, ck)
	if _cache.size() > 16384:
		_cache.clear()
	_cache[key] = out
	return out

static func _place(st: Dictionary, ck: Vector2i) -> Dictionary:
	var sd := Adventure._seed(st)
	# Armory chat 21: a site the DM placed (World Painter) stands wherever wild ground lets it.
	var ps := PlacePaint.site(st, ck)
	if not ps.is_empty():
		return _painted(st, ck, ps)
	# World generation 8: beside every landmark, a site that suits it (Landmarks.companion_of), in the first of its
	# companion chunks that takes one.
	var forced := _companion_kind(st, ck)
	# (The roll is a hash of its own: the first draws of a fresh generator run alike for neighbouring chunks.)
	if forced == "" and float(absi(hash([sd, ck.x, ck.y, "minor site"])) % 100000) / 100000.0 >= CHANCE:
		return {}
	if not wild(st, ck):
		return {}
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([sd, ck.x, ck.y, "minor kind"])
	for i in 3:
		rng.randi()
	var base := ck * CHUNK
	var mid := Vector2(base) + Vector2(CHUNK, CHUNK) * 0.5
	var danger := Adventure.danger_world(st, mid)
	var land := Adventure.land_terrain(st, ck)
	var terr := Adventure.chunk_terrain(st, ck)
	var dry := Adventure.dry_rects(st, ck)
	var out := {"key": key_of(ck), "ck": ck, "danger": danger, "land": land, "road": false, "rect": Rect2i(base + FOOT.position, FOOT.size),
		"seed": hash([sd, ck.x, ck.y, "minor"])}
	var kind := ""
	if forced != "":
		kind = forced
		out.road = not road_point(st, ck).is_empty()
		out.landmark = true
	elif terr == "coast":
		# A beach wide enough for a hull, with the sea beside it.
		if float(absi(hash([sd, ck.x, ck.y, "beach"])) % 1000) / 1000.0 >= BEACH_KEEP:
			return {}
		var at := _beach_spot(st, ck, dry)
		if at.x < 0:
			return {}
		kind = "beach_wreck"
		out.at = at
		out.rect = Rect2i(base + at - Vector2i(5, 5), Vector2i(11, 11))
	else:
		if Adventure.WATER_TERRAINS.has(terr) or not _dry(st, ck, dry) or _ridged(st, ck):
			return {}
		var road := not road_point(st, ck).is_empty()
		out.road = road
		var w := {}
		if Adventure._fey(st):
			# World generation 10: the Feywild has unicorn glades and hag markets, and none of the world's tolls,
			# farms, watchtowers or shrines.
			w = {"hag_market": 1.4, "campsite": 1.4, "stones": 1.6, "hermit": 0.6, "den": 2.2 if danger <= 3 else 1.6,
				"unicorn": 1.2 if land in ["forest", "swamp"] else 0.25}
			if road:
				w = {"hag_market": 2.0, "campsite": 1.5, "stones": 0.6}
			if WorldSpec.on(st):
				# Armory chat 22: the world spec's Feywild dials for unicorn glades and hag markets (x1 at their defaults).
				w.hag_market = float(w.hag_market) * WorldSpec.rmult(st, "feywild", "hags")
				if w.has("unicorn"):
					w.unicorn = float(w.unicorn) * WorldSpec.rmult(st, "feywild", "unicorns")
		elif road:
			w = {"caravan": 3.0, "toll": 3.0 if danger >= 2 else 0.0, "pedlar": 2.0, "campsite": 1.0, "shrine": 1.0}
		else:
			w = {"watchtower": 2.0, "campsite": 2.0, "hermit": 1.2, "pedlar": 0.3, "den": 2.6 if danger <= 3 else 1.6}
			if land in ["forest", "mountain", "arctic"]:
				w.shrine = 2.0
			if land in ["forest", "badlands", "arctic"]:
				w.stones = 1.5
			if land in ["forest", "badlands"]:
				w.farmstead = 2.0
		var tot := 0.0
		for k in w:
			tot += float(w[k])
		var roll := rng.randf() * tot
		for k in w:
			roll -= float(w[k])
			if roll <= 0.0 and float(w[k]) > 0.0:
				kind = str(k)
				break
		if kind == "":
			kind = "campsite"
	out.kind = kind
	match kind:
		"watchtower": out.name = str(NameGen.pick(rng, ["The Old Watchtower", "The Lonely Tower", "The Broken Watchtower", "The Beacon Tower", "Crow's Watch"]))
		"shrine":
			var style := {"mountain": "dwarf", "arctic": "northfolk"}.get(land, "elf" if rng.randf() < 0.3 else "human") as String
			out.deity = NameGen.deity(rng, style)
			out.name = "Shrine of %s" % str(out.deity)
		"stones": out.name = "The %s Stones" % str(NameGen.pick(rng, STONE_NAMES))
		"farmstead": out.name = "The old %s farm" % str(NameGen.pick(rng, NameGen.LAST.human)).trim_prefix("the ").capitalize()
		"beach_wreck": out.name = "Wreck of the %s" % str(NameGen.pick(rng, Lairs.SHIPS))
		"unicorn", "hag_market": Feywild.name_site(out, rng)
		_: out.name = str(KINDS[kind].name)
	return out

## The site the DM placed in chunk ck (PlacePaint record ps): its kind, a shrine's god (or one of the land's), its name;
## {} where the ground won't take it (a town, a lair, a landmark, water: the warnings say so). "painted": the record's id.
static func _painted(st: Dictionary, ck: Vector2i, ps: Dictionary) -> Dictionary:
	if not wild(st, ck) or Adventure.WATER_TERRAINS.has(Adventure.chunk_terrain(st, ck)):
		return {}
	var sd := Adventure._seed(st)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([sd, ck.x, ck.y, "minor kind", str(ps.id)])
	var base := ck * CHUNK
	var land := Adventure.land_terrain(st, ck)
	var kind := str(ps.kind)
	if not KINDS.has(kind):
		kind = "campsite"
	var out := {"key": key_of(ck), "ck": ck, "danger": Adventure.danger_world(st, Vector2(base) + Vector2(CHUNK, CHUNK) * 0.5), "land": land,
		"road": not road_point(st, ck).is_empty(), "rect": Rect2i(base + FOOT.position, FOOT.size), "seed": hash([sd, ck.x, ck.y, "minor"]),
		"kind": kind, "painted": str(ps.id)}
	match kind:
		"watchtower": out.name = "The Old Watchtower"
		"shrine":
			if str(ps.get("deity", "")) != "":
				out.deity = str(ps.deity)
			else:
				out.deity = NameGen.deity(rng, {"mountain": "dwarf", "arctic": "northfolk"}.get(land, "human"))
			out.name = "Shrine of %s" % str(out.deity)
		"stones": out.name = "The %s Stones" % str(NameGen.pick(rng, STONE_NAMES))
		"farmstead": out.name = "The old %s farm" % str(NameGen.pick(rng, NameGen.LAST.human)).trim_prefix("the ").capitalize()
		"unicorn", "hag_market": Feywild.name_site(out, rng)   # (armory chat 22: placed in the Feywild)
		_: out.name = str(KINDS[kind].name)
	if str(ps.get("name", "")) != "":
		out.name = str(ps.name)
	return out

## The site kind a landmark wants in chunk ck ("" when ck is not the companion chunk that takes its site): one of
## the landmark's kinds (Landmarks.KINDS sites), seeded, when ck is the first of its companion chunks where a land
## site can stand.
static func _companion_kind(st: Dictionary, ck: Vector2i) -> String:
	var comp: Dictionary = Landmarks.companion_of(st, ck)
	if comp.is_empty() or not _companion_ok(st, ck):
		return ""
	for c in comp.before:
		if _companion_ok(st, c):
			return ""
	var kinds: Array = comp.kinds
	return str(kinds[absi(hash([Adventure._seed(st), ck.x, ck.y, "companion"])) % kinds.size()])

## Whether a land site could stand in chunk c (wild open country, dry and clear of ridges).
static func _companion_ok(st: Dictionary, c: Vector2i) -> bool:
	if not wild(st, c) or Adventure.WATER_TERRAINS.has(Adventure.chunk_terrain(st, c)):
		return false
	return _dry(st, c, Adventure.dry_rects(st, c)) and not _ridged(st, c)

## Whether the ground a land site builds on in chunk ck is dry (no sea, beach, lake or river under it).
static func _dry(st: Dictionary, ck: Vector2i, dry: Array) -> bool:
	var base := ck * CHUNK
	for y in range(FOOT.position.y, FOOT.end.y + 1, 2):
		for x in range(FOOT.position.x, FOOT.end.x + 1, 2):
			if Adventure.water_kind(st, base.x + mini(x, FOOT.end.x - 1), base.y + mini(y, FOOT.end.y - 1), dry) != Adventure.W_LAND:
				return false
	return true

## Whether a ridge's cliffs cross the ground a site would build on.
static func _ridged(st: Dictionary, ck: Vector2i) -> bool:
	if not Adventure.landforms_on(st):
		return false
	var m := Adventure.ridge_mask(st, ck)
	if m.size() != CHUNK * CHUNK:
		return false
	for y in range(FOOT.position.y, FOOT.end.y):
		for x in range(FOOT.position.x, FOOT.end.x):
			if m[y * CHUNK + x] != 0:
				return true
	return false

## A beach cell in coast chunk ck with sand all round it and the sea within five squares: (-1, -1) when none.
static func _beach_spot(st: Dictionary, ck: Vector2i, dry: Array) -> Vector2i:
	var base := ck * CHUNK
	var kinds := PackedByteArray()
	kinds.resize(CHUNK * CHUNK)
	for y in CHUNK:
		for x in CHUNK:
			kinds[y * CHUNK + x] = Adventure.water_kind(st, base.x + x, base.y + y, dry)
	var best := Vector2i(-1, -1)
	var bd := INF
	for y in range(5, CHUNK - 5):
		for x in range(5, CHUNK - 5):
			if kinds[y * CHUNK + x] != Adventure.W_SAND:
				continue
			var sand := 0
			var sea := false
			for dy in range(-4, 5):
				for dx in range(-4, 5):
					var k: int = kinds[(y + dy) * CHUNK + x + dx]
					if absi(dx) <= 2 and absi(dy) <= 1 and k == Adventure.W_SAND:
						sand += 1
					if k in [Adventure.W_SHALLOW, Adventure.W_SEA]:
						sea = true
			var d := Vector2(x - C.x, y - C.y).length()
			if sand >= 12 and sea and d < bd:
				bd = d
				best = Vector2i(x, y)
	return best

## Where a road runs through the middle of chunk ck: {"p" (world point on its line), "dir" (unit vector along
## it), "road"}, or {} when none does.
static func road_point(st: Dictionary, ck: Vector2i) -> Dictionary:
	if not Adventure.roads_on(st):
		return {}
	var base := Vector2(ck * CHUNK)
	var mid := base + Vector2(CHUNK, CHUNK) * 0.5
	var box := Rect2(base + Vector2(6, 6), Vector2(8, 8))
	var best := {}
	var bd := INF
	for e in Adventure.roads_near(st, ck):
		var pts: PackedVector2Array = e.pts
		for k in pts.size() - 1:
			var q := Geometry2D.get_closest_point_to_segment(mid, pts[k], pts[k + 1])
			var d := q.distance_to(mid)
			if box.has_point(q) and d < bd:
				bd = d
				best = {"p": q, "dir": (pts[k + 1] - pts[k]).normalized(), "road": e}
	return best

## Sites in chunks within `rad` chunks of world point wp, nearest first.
static func near(st: Dictionary, wp: Vector2, rad: int) -> Array:
	var c0 := Adventure._chunk_of(wp)
	var out: Array = []
	for cy in range(c0.y - rad, c0.y + rad + 1):
		for cx in range(c0.x - rad, c0.x + rad + 1):
			var s := at_chunk(st, Vector2i(cx, cy))
			if not s.is_empty():
				out.append(s)
	out.sort_custom(func(a, b): return center(a).distance_squared_to(wp) < center(b).distance_squared_to(wp))
	return out

static func by_key(st: Dictionary, key: String) -> Dictionary:
	var p := key.split(",")
	if p.size() != 2 or not p[0].is_valid_int() or not p[1].is_valid_int():
		return {}
	return at_chunk(st, Vector2i(int(p[0]), int(p[1])))

## The middle of site `site` (world point).
static func center(site: Dictionary) -> Vector2:
	return Vector2(Rect2i(site.rect).get_center()) + Vector2(0.5, 0.5)

## The site map object `o` belongs to (its nid is "m<cx>,<cy>:<what>"), or {}.
static func of_object(st: Dictionary, o: Dictionary) -> Dictionary:
	var nid := str(o.get("nid", ""))
	if not nid.begins_with("m") or not ":" in nid:
		return {}
	return by_key(st, nid.substr(1, nid.find(":") - 1))

static func nid_of(site: Dictionary, what: String) -> String:
	return "m%s:%s" % [str(site.key), what]

# ================================================================ what play changes

## The saved record of site `key` ({"seen", "spawned", "marked", "state", ...}), made when missing.
static func record(st: Dictionary, key: String) -> Dictionary:
	if not st.get("minor", null) is Dictionary:
		st.minor = {}
	if not st.minor.has(key):
		st.minor[key] = {"seen": false, "spawned": false}
	return st.minor[key]

static func rec_of(st: Dictionary, key: String) -> Dictionary:
	var m = st.get("minor", null)
	return m.get(key, {}) if m is Dictionary and m.get(key, null) is Dictionary else {}

## Saved site records, checked.
static func clean(v) -> Dictionary:
	var out := {}
	if not v is Dictionary:
		return out
	for k in v:
		var e = v[k]
		if not e is Dictionary:
			continue
		var r := {"seen": bool(e.get("seen", false)), "spawned": bool(e.get("spawned", false))}
		for b in ["marked", "hailed", "talked", "healed", "uncursed", "blessed", "grateful", "slain", "hunted"]:
			if bool(e.get(b, false)):
				r[b] = true
		if str(e.get("state", "")) != "":
			r.state = str(e.state).substr(0, 20)
		if e.get("bought", null) is Array:
			r.bought = (e.bought as Array).slice(0, 8).map(func(x): return int(x))
		if e.get("tried", null) is Dictionary:
			var tr := {}
			for cid in e.tried:
				tr[str(cid)] = int(e.tried[cid])
			r.tried = tr
		out[str(k)] = r
	if out.size() > 600:
		for k in out.keys().slice(0, out.size() - 600):
			out.erase(k)
	return out

# ================================================================ painting a site into its chunk

static func _put(g, p: Vector2i, v: int, gr := -1) -> void:
	if not g._in(p):
		return
	g._put(p, v)
	if gr >= 0:
		g.gset(p, gr)

## Take the chunk's own trees, rocks and names off rect r.
static func _strip(g, r: Rect2i) -> void:
	g.props = g.props.filter(func(pr): return not r.intersects(Rect2i(int(pr.x), int(pr.y), int(pr.get("w", 1)), int(pr.get("h", 1)))))
	g.labels = g.labels.filter(func(l): return not r.has_point(Vector2i(floori(float(l.x)), floori(float(l.y)))))

## Open ground within `rad` squares of c (ground `gr` when given), its clutter gone. Roads keep their own cells.
static func _glade(g, c: Vector2i, rad: float, gr := -1) -> void:
	var n := ceili(rad)
	_strip(g, Rect2i(c - Vector2i(n, n), Vector2i(n * 2 + 1, n * 2 + 1)))
	for y in range(c.y - n, c.y + n + 1):
		for x in range(c.x - n, c.x + n + 1):
			var p := Vector2i(x, y)
			if g._in(p) and Vector2(p - c).length() <= rad and not g.keep_clear.has(p):
				_put(g, p, FLOOR, gr)   # (a pond of the chunk's own is filled in; the world's waters never reach a site)

static func _road_ground(v: int) -> bool:
	return v in [MapGenerator.G_ROAD, MapGenerator.G_COBBLE, MapGenerator.G_FLAG, MapGenerator.G_PLANK]

## The chunk's road cells (after MapStream._roads), nearest the middle first.
static func _road_cells(g) -> Array:
	var out: Array = []
	for q in g.keep_clear:
		if g._in(q) and _road_ground(g.gat(q)) and g._at(q) in [FLOOR, DIFFICULT]:
			out.append(q)
	out.sort_custom(func(a, b):
		var da := Vector2(a - C).length_squared()
		var db := Vector2(b - C).length_squared()
		return da < db if da != db else (a.x < b.x if a.x != b.x else a.y < b.y))
	return out

## Open ground beside the road nearest the chunk's middle: {"road" (the road cell), "at" (the verge cell), "out"
## (step away from the road)}; the middle of the chunk when no road is found.
static func _verge(g, far := 2) -> Dictionary:
	var rc := _road_cells(g)
	for a in rc.slice(0, 40):
		for d in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
			var ok := true
			for k in range(1, far + 3):
				var q: Vector2i = a + d * k
				if not g._in(q) or q.x < 2 or q.y < 2 or q.x > CHUNK - 3 or q.y > CHUNK - 3 or g._at(q) == WATER or (k >= far and g.keep_clear.has(q)):
					ok = false
					break
			if not ok:
				continue
			var v: Vector2i = a + d * far
			while g.keep_clear.has(v) and g._in(v + d):
				v += d
			return {"road": a, "at": v, "out": d}
	return {"road": C + Vector2i(0, 2), "at": C, "out": Vector2i(0, -1)}

## A thing to use, as a map-file object read through 💬 Talk: its cell is solid.
static func _thing(g, site: Dictionary, k: String, p: Vector2i, greet: String, extra := {}) -> Dictionary:
	_put(g, p, WALL)
	g.keep_clear[p] = true
	var o := {"k": k, "x": p.x, "y": p.y, "under": FLOOR, "name": str(site.name), "greet": greet.substr(0, 590), "nid": nid_of(site, k), "role": k,
		"icon": "scroll", "color": "#8a6a3a"}
	o.merge(extra, true)
	return o

## Lay site `site` over chunk generator `g` (chunk ck, already built from its terrain, waters and roads). Returns
## {"objects" (map-file form), "npcs", "sites" (a camp to rest in, a pedlar's pitch), "keep" (cells nothing else
## may use), "quiet" (no wandering monsters here), "spots" (for group(): where its monsters and box go)}.
static func paint(g, st: Dictionary, site: Dictionary, ck: Vector2i) -> Dictionary:
	var out := {"objects": [], "npcs": [], "sites": [], "keep": {}, "quiet": false, "spots": {"kind": str(site.kind)}}
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(site.seed), "paint"])
	for i in 3:
		rng.randi()
	var home := Adventure._home(st) - center(site)
	var toward := (Vector2i(1 if home.x > 0 else -1, 0)) if absf(home.x) >= absf(home.y) else Vector2i(0, 1 if home.y > 0 else -1)
	# (Pace 3, new adventures: a site beside a road keeps off it; see _keep_road.)
	var road := {}
	if Adventure.pace(st) >= 3:
		for q in _road_cells(g):
			road[q] = g.gat(q)
	match str(site.kind):
		"watchtower": _watchtower(g, site, rng, toward, out)
		"shrine": _shrine(g, site, rng, out)
		"stones": _stones(g, site, rng, out)
		"farmstead": _farmstead(g, site, rng, out)
		"caravan": _caravan(g, site, rng, out)
		"campsite": _campsite(g, site, rng, out)
		"hermit": _hermit(g, st, site, rng, out)
		"pedlar": _pedlar(g, st, site, rng, out)
		"den": _den(g, site, rng, toward, out)
		"beach_wreck": _beach_wreck(g, site, rng, out)
		"toll": _toll(g, st, site, rng, out)
		"unicorn": Feywild.paint_unicorn(g, st, site, rng, out)
		"hag_market": Feywild.paint_hag(g, st, site, rng, out)
	if not road.is_empty():
		_keep_road(g, road, out)
	# Armory chat 26 (Digging): some quiet sites hide a buried cache (freshly turned earth, for sharp eyes and a shovel).
	if str(site.kind) in ["shrine", "stones", "watchtower", "hermit", "campsite", "beach_wreck", "farmstead"]:
		var bc: Dictionary = MapObjects.DIG.site_cache(g, [int(site.seed)], C, Adventure.danger_world(st, Vector2(ck * CHUNK + C)))
		if not bc.is_empty():
			out.objects.append(bc)
	for o in out.objects + out.npcs:
		out.keep[Vector2i(int(o.x), int(o.y))] = true
	for k in ["foes", "chest"]:
		if out.spots.get(k, null) is Vector2i:
			out.keep[out.spots[k]] = true
	return out

## A site is laid out round the middle of its chunk, where the road may run (a camp's tent, a shrine's stones): the
## road (`road`: cell -> its ground) goes on through. What stood on it goes, and a thing to use moves to the verge.
static func _keep_road(g, road: Dictionary, out: Dictionary) -> void:
	for o in out.objects:
		var p := Vector2i(int(o.x), int(o.y))
		if not road.has(p):
			continue
		var to := Vector2i(-1, -1)
		var bd := INF
		for y in range(p.y - 5, p.y + 6):
			for x in range(p.x - 5, p.x + 6):
				var q := Vector2i(x, y)
				var d := Vector2(q - p).length_squared()
				if d < bd and g._in(q) and not road.has(q) and g._at(q) == FLOOR and not g.keep_clear.has(q) \
						and not (out.objects + out.npcs).any(func(e): return int(e.x) == q.x and int(e.y) == q.y):
					bd = d
					to = q
		if to.x >= 0:
			o.x = to.x
			o.y = to.y
			_strip(g, Rect2i(to, Vector2i.ONE))
			_put(g, to, WALL)
			g.keep_clear[to] = true
	var kept: Array = []
	for pr in g.props:
		var r := Rect2i(int(pr.x), int(pr.y), int(pr.get("w", 1)), int(pr.get("h", 1)))
		var cells: Array = []
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				cells.append(Vector2i(x, y))
		if cells.any(func(q): return road.has(q) and g._at(q) in [WALL, EngineBase.PIT]):
			for q in cells:
				if g._at(q) == WALL:
					_put(g, q, FLOOR)
		else:
			kept.append(pr)
	g.props = kept
	for q in road:
		if g._at(q) in [WALL, EngineBase.PIT]:
			_put(g, q, FLOOR)
		g.gset(q, int(road[q]))

static func _watchtower(g, site: Dictionary, rng: RandomNumberGenerator, toward: Vector2i, out: Dictionary) -> void:
	_glade(g, C, 5.5)
	var r := Rect2i(C - Vector2i(2, 2), Vector2i(5, 5))
	var door := C + toward * 2
	var edge: Array = []
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var p := Vector2i(x, y)
			if x == r.position.x or y == r.position.y or x == r.end.x - 1 or y == r.end.y - 1:
				_put(g, p, WALL, MapGenerator.G_COBBLE)
				if p != door and (p - door).length() > 1.5:
					edge.append(p)
			else:
				_put(g, p, FLOOR, MapGenerator.G_FLAG)
	_put(g, door, FLOOR, MapGenerator.G_FLAG)
	g.keep_clear[door] = true
	g.keep_clear[door + toward] = true
	# Fallen stone: a gap in the wall on the far side, rubble about the foot of the tower.
	var gap: Vector2i = edge[rng.randi() % edge.size()]
	_put(g, gap, DIFFICULT, MapGenerator.G_FLAG)
	g.prop("rubble", gap.x, gap.y)
	for i in 4:
		var q := C + Vector2i(rng.randi_range(-4, 4), rng.randi_range(-4, 4))
		if not r.grow(1).has_point(q) and g._at(q) == FLOOR and not g.keep_clear.has(q):
			_put(g, q, DIFFICULT)
			g.prop("rubble", q.x, q.y)
	out.objects.append(_thing(g, site, "tower_stair", C,
		"A stair winds up inside the broken tower. Most of it still holds. From the top, on a clear day, you could see the lie of the land for a long way round."))
	g.label(str(site.name), C.x + 0.5, r.position.y - 0.5, "place", "")
	out.spots.foes = door + toward * 3
	out.spots.nest = rng.randf() < 0.35

static func _shrine(g, site: Dictionary, rng: RandomNumberGenerator, out: Dictionary) -> void:
	_glade(g, C, 3.6, MapGenerator.G_GRASS)
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			g.gset(C + Vector2i(dx, dy), MapGenerator.G_FLAG)
	for d in [Vector2i(-2, -1), Vector2i(2, -1)]:
		_put(g, C + d, WALL)
		g.prop("stone", C.x + d.x, C.y + d.y)
	for d in [Vector2i(-1, 1), Vector2i(1, 1)]:
		if rng.randf() < 0.8:
			g.prop("flowers", C.x + d.x, C.y + d.y)
	out.objects.append(_thing(g, site, "shrine", C,
		"A weathered shrine to %s. Someone still tends it: there are fresh flowers, a dish of coins, and candle stubs burned low. Those who know the rites can pray here, and may learn what the god asks of the faithful." % str(site.deity),
		{"icon": "sun", "color": "#d9d2c0"}))
	g.label(str(site.name), C.x + 0.5, C.y - 3.5, "shrine", "")

static func _stones(g, site: Dictionary, rng: RandomNumberGenerator, out: Dictionary) -> void:
	_glade(g, C, 5.2, MapGenerator.G_GRASS)
	var a0 := rng.randf() * TAU
	for i in 8:
		var p := C + Vector2i(roundi(cos(a0 + TAU * i / 8.0) * 3.6), roundi(sin(a0 + TAU * i / 8.0) * 3.6))
		_put(g, p, WALL)
		g.prop("stone", p.x, p.y)
	out.objects.append(_thing(g, site, "standing_stone", C,
		"The tallest stone stands in the middle of the ring, cut all over with spirals and lines. Some of the lines are a map, of a sort: whoever raised these stones marked the places of power around them.",
		{"icon": "eye", "color": "#5f6b73"}))
	g.label(str(site.name), C.x + 0.5, C.y - 5.0, "place", "")

static func _farmstead(g, site: Dictionary, rng: RandomNumberGenerator, out: Dictionary) -> void:
	var yard := Rect2i(3, 3, 15, 14)
	_strip(g, yard)
	for y in range(yard.position.y, yard.end.y):
		for x in range(yard.position.x, yard.end.x):
			_put(g, Vector2i(x, y), FLOOR)
	var style := str(g.s.get("style", "human"))
	if not StructureBuilder.STYLE_MATS.has(style):
		style = "human"
	var mats: Dictionary = StructureBuilder.STYLE_MATS[style]
	var house := Rect2i(4, 4, 7, 6)
	var barn := Rect2i(12, 4, 6, 5)
	StructureBuilder.building(g, house, "south", "house", style, mats)
	StructureBuilder.building(g, barn, "south", "stable", style, mats)
	# The buildings name nothing: this is one place.
	g.labels = g.labels.filter(func(l): return not yard.has_point(Vector2i(floori(float(l.x)), floori(float(l.y)))))
	# A well in the yard, a trough by the barn, an overgrown plot.
	_put(g, Vector2i(10, 13), WALL)
	g.prop("well", 10, 13)
	_put(g, Vector2i(14, 11), DIFFICULT)
	g.prop("trough", 14, 11)
	_put(g, Vector2i(16, 11), DIFFICULT)
	g.prop("hay", 16, 11)
	for y in range(12, 16):
		for x in range(4, 9):
			g.gset(Vector2i(x, y), MapGenerator.G_DIRT)
			if rng.randf() < 0.3:
				g.prop("plant", x, y)
	g.label(str(site.name), 10.5, 3.5, "place", "")
	# The box under the bed: the open floor inside the house furthest from the door.
	var cov := {}
	for pr in g.props:
		for dx in int(pr.get("w", 1)):
			for dy in int(pr.get("h", 1)):
				cov[Vector2i(int(pr.x) + dx, int(pr.y) + dy)] = true
	var best := Vector2i(-1, -1)
	for y in range(house.position.y + 1, house.end.y - 1):
		for x in range(house.position.x + 1, house.end.x - 1):
			var q := Vector2i(x, y)
			if g._at(q) == FLOOR and not cov.has(q) and not g.keep_clear.has(q) and (best.x < 0 or q.y < best.y):
				best = q
	if best.x >= 0:
		out.spots.chest = best
	out.spots.foes = Vector2i(9, 12)
	out.spots.squat = rng.randf() < 0.55

static func _caravan(g, site: Dictionary, rng: RandomNumberGenerator, out: Dictionary) -> void:
	var v := _verge(g, 1)
	var at: Vector2i = v.at
	var d: Vector2i = v.out
	_glade(g, at, 1.5)
	_put(g, at, DIFFICULT)
	g.prop("cart", at.x, at.y)
	var side := Vector2i(d.y, d.x)
	for q in [at + side, at - side * 2]:
		if g._in(q) and g._at(q) == FLOOR and not g.keep_clear.has(q):
			_put(g, q, DIFFICULT)
			g.prop(["crate", "barrel"][rng.randi() % 2], q.x, q.y)
	if g._at(at - side) == FLOOR and not g.keep_clear.has(at - side):
		g.prop("bones", at.x - side.x, at.y - side.y)
	out.spots.chest = at + d
	# The robbers' camp: off the road, at the end of a trail of trampled ground.
	var far := 7
	var camp: Vector2i = at + d * far
	while far > 4 and (not g._in(camp) or camp.x < 3 or camp.y < 3 or camp.x > CHUNK - 4 or camp.y > CHUNK - 4):
		far -= 1
		camp = at + d * far
	_glade(g, camp, 2.6, MapGenerator.G_DIRT)
	for k in range(2, far):
		var q: Vector2i = at + d * k
		if g._at(q) != WATER and not g.keep_clear.has(q):
			_put(g, q, FLOOR, MapGenerator.G_DIRT)
	_put(g, camp, DIFFICULT)
	g.prop("fire", camp.x, camp.y)
	for dd in [Vector2i(-1, -1), Vector2i(1, 1)]:
		g.prop("bedroll", camp.x + dd.x, camp.y + dd.y)
	g.label(str(site.name), at.x + 0.5, at.y - 1.0, "place", "")
	out.spots.foes = camp + Vector2i(1, 0)
	out.spots.camp = camp

static func _campsite(g, site: Dictionary, rng: RandomNumberGenerator, out: Dictionary) -> void:
	_glade(g, C, 4.3, MapGenerator.G_DIRT)
	# Rocks on the weather side, the open side toward the fire.
	var a0 := rng.randf() * TAU
	for i in 9:
		var a := a0 + (TAU * 0.55) * i / 8.0
		var p := C + Vector2i(roundi(cos(a) * 5.0), roundi(sin(a) * 5.0))
		if g._in(p) and not g.keep_clear.has(p) and g._at(p) != WATER:
			_put(g, p, WALL)
			g.props = g.props.filter(func(pr): return Vector2i(int(pr.x), int(pr.y)) != p)
			g.prop("stone", p.x, p.y)
	_put(g, C, DIFFICULT)
	g.prop("fire", C.x, C.y)
	for d in [Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1)]:
		g.prop("bedroll", C.x + d.x, C.y + d.y)
	var tp := C + Vector2i(-3, -2)
	for dx in 2:
		for dy in 2:
			_put(g, tp + Vector2i(dx, dy), WALL)
	g.prop("tent", tp.x, tp.y, 2, 2)
	g.label(str(site.name), C.x + 0.5, C.y - 4.5, "place", "")
	out.sites.append({"i": "m", "kind": "camp", "shop": "", "name": str(site.name), "town": "", "rect": Rect2i(C - Vector2i(5, 5), Vector2i(11, 11))})
	out.quiet = true

static func _hermit(g, st: Dictionary, site: Dictionary, rng: RandomNumberGenerator, out: Dictionary) -> void:
	_glade(g, C, 4.3, MapGenerator.G_GRASS)
	var tp := C + Vector2i(-3, -3)
	for dx in 2:
		for dy in 2:
			_put(g, tp + Vector2i(dx, dy), WALL)
	g.prop("tent", tp.x, tp.y, 2, 2)
	_put(g, C + Vector2i(2, 0), DIFFICULT)
	g.prop("cauldron", C.x + 2, C.y)
	for d in [Vector2i(-2, 2), Vector2i(0, 3), Vector2i(2, 2), Vector2i(3, -2)]:
		g.prop("plant" if rng.randf() < 0.6 else "mushroom", C.x + d.x, C.y + d.y)
	var who := NameGen.person(rng, "human")
	var nm := "%s's herbs" % str(who.first)
	out.npcs.append({"k": "npc", "x": C.x, "y": C.y, "name": str(who.name), "title": "Hermit", "role": "hermit", "nid": nid_of(site, "hermit"),
		"icon": "leaf", "color": "#6b8e23",
		"greet": "Hm? Visitors. Mind the seedlings. If you've come for herbs, look and choose: I take coin, though I've little use for it.",
		"story": "I left the towns a long time ago, and I don't miss them. The wood gives me what I need, and I sell what it gives me to spare: poultices, antidotes, a draught or two. Lately the beasts have been wrong, though. Hungry, and bold, and too many. If you've a mind to help, ask."})
	out.sites.append({"i": "m", "kind": "pitch", "shop": "herbalist", "name": nm, "town": "", "rect": Rect2i(C - Vector2i(3, 3), Vector2i(7, 7))})
	g.label(nm.substr(0, 1).to_upper() + nm.substr(1), C.x + 0.5, C.y - 4.5, "shop", "")
	out.quiet = true

static func _pedlar(g, st: Dictionary, site: Dictionary, rng: RandomNumberGenerator, out: Dictionary) -> void:
	var v := _verge(g, 3) if bool(site.road) else {"at": C, "out": Vector2i(0, -1)}
	var at: Vector2i = v.at
	_glade(g, at, 2.6)
	var d: Vector2i = v.out
	var side := Vector2i(d.y, d.x)
	if g._in(at + side) and not g.keep_clear.has(at + side):
		_put(g, at + side, DIFFICULT)
		g.prop("cart", at.x + side.x, at.y + side.y)
	if g._in(at - side) and not g.keep_clear.has(at - side):
		_put(g, at - side, DIFFICULT)
		g.prop("stall", at.x - side.x, at.y - side.y)
	_put(g, at, FLOOR)
	var who := NameGen.person(rng, "human")
	var nm := "%s's cart" % str(who.first)
	out.npcs.append({"k": "npc", "x": at.x, "y": at.y, "name": str(who.name), "title": "Pedlar", "role": "pedlar", "nid": nid_of(site, "pedlar"),
		"icon": "coin", "color": "#4682b4",
		"greet": "Travellers! Rope, rations, lamp oil, a little of everything and nothing dear. Step up to the cart and see.",
		"story": "I walk the country between the towns with whatever I can carry. Folk out here can't get to a market, so the market comes to them. I don't carry much, and I don't pay much, but I'm here, and the shops aren't."})
	out.sites.append({"i": "m", "kind": "pitch", "shop": "pedlar", "name": nm, "town": "", "rect": Rect2i(at - Vector2i(3, 3), Vector2i(7, 7)).intersection(Rect2i(0, 0, CHUNK, CHUNK))})
	g.label(nm.substr(0, 1).to_upper() + nm.substr(1), at.x + 0.5, at.y - 2.5, "shop", "")
	out.quiet = true

static func _den(g, site: Dictionary, rng: RandomNumberGenerator, toward: Vector2i, out: Dictionary) -> void:
	_strip(g, Rect2i(C - Vector2i(6, 6), Vector2i(13, 13)))
	for y in range(C.y - 6, C.y + 7):
		for x in range(C.x - 6, C.x + 7):
			var p := Vector2i(x, y)
			var e := Vector2(p - C).length() + sin(float(x) * 1.7 + float(int(site.seed) % 7)) * 0.35 + cos(float(y) * 1.3) * 0.35
			if e <= 3.3:
				_put(g, p, FLOOR, MapGenerator.G_DIRT)
			elif e <= 5.3:
				_put(g, p, WALL, MapGenerator.G_NONE)
			elif g._at(p) != WATER:
				_put(g, p, FLOOR)
	# The one way in, on the side toward home.
	for k in range(2, 8):
		var q: Vector2i = C + toward * k
		_put(g, q, FLOOR, MapGenerator.G_DIRT)
		g.keep_clear[q] = true
	for d in [Vector2i(1, -1), Vector2i(-1, 1)]:
		g.prop("bones", C.x + d.x, C.y + d.y)
	g.label(str(site.name), C.x + 0.5, C.y - 6.0, "place", "")
	out.spots.foes = C
	out.spots.chest = C - toward * 2
	out.spots.reach = 3

static func _beach_wreck(g, site: Dictionary, rng: RandomNumberGenerator, out: Dictionary) -> void:
	var at: Vector2i = site.at
	var horiz := rng.randf() < 0.5
	_strip(g, Rect2i(at - Vector2i(5, 5), Vector2i(11, 11)))
	for y in range(at.y - 5, at.y + 6):
		for x in range(at.x - 5, at.x + 6):
			var q := Vector2i(x, y)
			if not g._in(q):
				continue
			var v := Vector2(q - at)
			v = Vector2(v.x / 4.4, v.y / 1.9) if horiz else Vector2(v.x / 1.9, v.y / 4.4)
			var e := v.length()
			if e <= 1.0:
				_put(g, q, FLOOR, MapGenerator.G_PLANK)
			elif e <= 1.45 and g._at(q) != WATER and (x + y) % 2 == 0:
				_put(g, q, DIFFICULT, MapGenerator.G_PLANK)
				g.prop("rubble", q.x, q.y)
	g.label(str(site.name), at.x + 0.5, at.y - 3.0, "place", "")
	out.spots.chest = at
	out.spots.foes = at
	out.spots.wet = true

static func _toll(g, st: Dictionary, site: Dictionary, rng: RandomNumberGenerator, out: Dictionary) -> void:
	var v := _verge(g, 1)
	var at: Vector2i = v.at
	var d: Vector2i = v.out
	_glade(g, at + d * 2, 3.2)
	var gp := toll_gp(site)
	out.objects.append(_thing(g, site, "toll_post", at,
		"A post by the road, a board nailed to it: TOLL. %d GOLD. PAY THE MAN. Rough-looking men and women lounge about it with their hands near their weapons. One of them steps into the road." % gp,
		{"talk_ft": TOLL_TALK_FT, "icon": "sword", "color": "#b03a2e"}))
	var side := Vector2i(d.y, d.x)
	for q in [at + side, at - side]:
		if g._in(q) and g._at(q) == FLOOR and not g.keep_clear.has(q):
			_put(g, q, DIFFICULT)
			g.prop(["barrel", "crate"][rng.randi() % 2], q.x, q.y)
	var camp: Vector2i = at + d * 4
	if g._in(camp) and not g.keep_clear.has(camp):
		_put(g, camp, DIFFICULT)
		g.prop("fire", camp.x, camp.y)
	g.label(str(site.name), at.x + 0.5, at.y - 1.0, "place", "")
	out.spots.foes = at + d * 2
	out.spots.post = at

# ================================================================ its monsters and its box

## The DMG's individual treasure (p.136) for `n` creatures of challenge about `lvl`, pooled: {"gp", "sp", "cp"}
## (electrum and platinum counted in gold).
static func individual_treasure(rng: RandomNumberGenerator, lvl: int, n: int) -> Dictionary:
	var cp := 0
	var d := func(k: int) -> int:
		var t := 0
		for i in k:
			t += rng.randi_range(1, 6)
		return t
	for i in clampi(n, 1, 8):
		var r := rng.randi_range(1, 100)
		if lvl <= 4:
			if r <= 30: cp += d.call(5)
			elif r <= 60: cp += d.call(4) * 10
			elif r <= 70: cp += d.call(3) * 50
			elif r <= 95: cp += d.call(3) * 100
			else: cp += d.call(1) * 1000
		elif lvl <= 10:
			if r <= 30: cp += d.call(4) * 100 + d.call(1) * 10 * 50
			elif r <= 60: cp += d.call(6) * 10 * 10 + d.call(2) * 10 * 100
			elif r <= 70: cp += d.call(3) * 10 * 50 + d.call(2) * 10 * 100
			elif r <= 95: cp += d.call(4) * 10 * 100
			else: cp += d.call(2) * 10 * 100 + d.call(3) * 1000
		elif lvl <= 16:
			if r <= 20: cp += d.call(4) * 100 * 10 + d.call(1) * 100 * 100
			elif r <= 35: cp += d.call(1) * 100 * 50 + d.call(1) * 100 * 100
			elif r <= 75: cp += d.call(2) * 100 * 100 + d.call(1) * 10 * 1000
			else: cp += d.call(2) * 100 * 100 + d.call(2) * 10 * 1000
		else:
			if r <= 15: cp += d.call(2) * 1000 * 50 + d.call(8) * 100 * 100
			elif r <= 55: cp += d.call(1) * 1000 * 100 + d.call(1) * 100 * 1000
			else: cp += d.call(1) * 1000 * 100 + d.call(2) * 100 * 1000
	return {"gp": cp / 100, "sp": (cp % 100) / 10, "cp": cp % 10}

## `loot` with its coins scaled by `f` (an open site's grade).
static func _graded(loot: Dictionary, f: float) -> Dictionary:
	var out := loot.duplicate(true)
	for k in ["gp", "sp", "cp"]:
		if out.has(k):
			out[k] = int(round(float(out[k]) * f))
	return out

## Site `site`'s monsters and treasure (chunk-local cells), for MapStream.chunk_group: once ever
## (state.stream.minor), built for the party as it is when the chunk first comes onto the map. `ch` is the
## chunk's ground (MapStream.chunk), whose "minor" holds the site's spots.
static func group(st: Dictionary, site: Dictionary, key: Vector2i, ch: Dictionary) -> Dictionary:
	var out := {"rolled": true, "foes": [], "chests": []}
	var rec := record(st, str(site.key))
	if bool(rec.spawned):
		return out
	rec.spawned = true
	var m: Dictionary = ch.get("minor", {})
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(site.seed), "foes"])
	for i in 3:
		rng.randi()
	var cfg := Adventure.foe_config(st, key, rng)
	cfg.erase("only")
	cfg.no_aquatic = true
	var lvl := int(cfg.level)
	var kind := str(site.kind)
	var tag := "m%s" % str(site.key)
	var mids: Array = []
	var extra := {}
	var water := false
	match kind:
		"watchtower":
			if not m.get("nest", false):
				return out
			cfg.difficulty = 0 if rng.randf() < 0.5 else 1
			mids = _build(cfg, rng)
		"farmstead":
			if m.get("squat", false):
				cfg.difficulty = 1
				cfg.match_habitat = false
				cfg.only = SQUATTERS_DEAD if lvl >= 4 else BANDITS
				mids = _build(cfg, rng)
		"caravan":
			cfg.difficulty = 1
			cfg.match_habitat = false
			cfg.only = ROBBERS
			mids = _build(cfg, rng)
		"den":
			cfg.difficulty = 1
			cfg.max_monsters = 2
			cfg.composition = "solo" if rng.randf() < 0.5 else "balanced"
			cfg.types = DEN_TYPES + (["undead"] if str(site.land) in ["graveyard", "swamp"] else [])
			cfg.exclude = cfg.get("exclude", []) + Quests.TAME   # no dens of horses and goats
			mids = _build(cfg, rng)
			if mids.is_empty():
				cfg.erase("types")
				mids = _build(cfg, rng)
		"beach_wreck":
			cfg.difficulty = 1
			cfg.habitat = "coast"
			# (Sea creatures only where there is sea enough to hold them; else what swims and walks.)
			cfg.no_aquatic = (ch.cells as PackedByteArray).count(WATER) < EncounterBuilder.WATER_NEEDED
			cfg.only = sea_guards()
			mids = _build(cfg, rng)
			water = true
		"toll":
			cfg.difficulty = 1
			cfg.match_habitat = false
			cfg.only = BANDITS
			cfg.composition = "boss" if (cfg.party as Array).size() >= 3 else "balanced"
			mids = _build(cfg, rng)
			if mids.is_empty():
				mids = ["bandit", "bandit", "bandit"]
			extra = {"toll": str(site.key)}
		"unicorn":
			# World generation 10: the unicorn's attackers, and the unicorn itself fighting beside the party.
			if not bool(site.get("attack", false)):
				return out
			cfg.difficulty = 1
			cfg.match_habitat = false
			cfg.only = Feywild.POACHERS if str(site.get("foes", "")) == "poachers" else Feywild.HAG_KIN
			cfg.exclude = cfg.get("exclude", []) + ["unicorn"]
			mids = _build(cfg, rng)
			if mids.is_empty():
				mids = ["poacher", "poacher"] if str(site.get("foes", "")) == "poachers" else ["twig_blight", "twig_blight", "twig_blight"]
		_:
			return out
	var anchor: Vector2i = m.get("foes", C) if m.get("foes", null) is Vector2i else C
	var taken := {}
	if m.get("chest", null) is Vector2i:
		taken[m.chest] = true
	out.foes = _stand(ch, mids, anchor, tag, taken, water, int(m.get("reach", 7)))
	for f in out.foes:
		f.merge(extra)
		f.site = str(site.key)
	if kind == "unicorn":
		var ut := {C: true}
		for f in out.foes:
			ut[f.pos] = true
		var u := _stand(ch, ["unicorn"], C, tag + "u", ut, false, 6)
		if not u.is_empty():
			u[0].ally = true
			u[0].unicorn = str(site.key)
			u[0].name = str(site.get("unicorn", "The unicorn"))
			out.foes.append(u[0])
	if kind == "toll" and not out.foes.is_empty():
		out.foes[0].name = "%s the Toll-taker" % NameGen.first_name(rng, "human")
		out.foes[0].toll_boss = true
	# The box: what the site's keepers carry between them (a wreck's and a caravan's hold the takings too).
	if m.get("chest", null) is Vector2i and (kind == "farmstead" or not out.foes.is_empty()):
		var n := maxi(1, out.foes.size())
		var loot := individual_treasure(rng, lvl, n * (2 if kind in ["caravan", "beach_wreck"] else 1))
		if bool(KINDS[kind].get("open", false)):
			loot = _graded(loot, maxf(0.25, Lairs.reach_share(mids, water)))
		if kind == "farmstead":
			# What a farm leaves behind: food, rope, lamp oil.
			var gear: Array = []
			for id in ["rations", "rope_hempen", "oil", "torch"]:
				if rng.randf() < 0.6 and not Data.item(id).is_empty():
					gear.append({"id": id, "qty": rng.randi_range(1, 3) * Inventory.bundle_of(Data.item(id)) if id in ["rations", "oil", "torch"] else 1})
			if not gear.is_empty():
				loot.gear = gear
		var chest := {"pos": m.chest, "loot": loot}
		if kind in ["caravan", "beach_wreck"]:
			chest.locked = true
			chest.dc = 13
		out.chests.append(chest)
	return out

## Sea creatures (and those at home in the shallows) that would make a wreck theirs.
static func sea_guards() -> Array:
	var out: Array = []
	for mm in Data.monsters_sorted():
		if int(mm.get("swim", 0)) > 0 and (EncounterBuilder.habitats_of(mm).has("coast") or EncounterBuilder.habitats_of(mm).has("ocean")):
			out.append(str(mm.id))
	return out

static func _build(cfg: Dictionary, rng: RandomNumberGenerator) -> Array:
	var mids: Array = []
	for p in EncounterBuilder.build(cfg, rng).get("picks", []):
		for n in int(p.count):
			mids.append(str(p.mid))
	mids.sort_custom(func(a, b):
		var xa := EncounterBuilder.monster_xp(Data.monster(a))
		var xb := EncounterBuilder.monster_xp(Data.monster(b))
		return xa > xb if xa != xb else a < b)
	return mids

## Stand monsters `mids` as near `anchor` as they fit in chunk ground `ch`, a square apart where there's room:
## on open floor, or in the water (`water`) for a wreck's guard. Returns [{"mid", "pos", "group"}].
static func _stand(ch: Dictionary, mids: Array, anchor: Vector2i, tag: String, taken: Dictionary, water: bool, reach: int) -> Array:
	var out: Array = []
	var cells: PackedByteArray = ch.cells
	var blocked := taken.duplicate()
	for o in ch.get("objects", []):
		blocked[Vector2i(int(o.x), int(o.y))] = true
	var cands: Array = []
	for y in CHUNK:
		for x in CHUNK:
			var q := Vector2i(x, y)
			var v: int = cells[y * CHUNK + x]
			if (v == WATER if water else v == FLOOR) and not blocked.has(q) and maxi(absi(x - anchor.x), absi(y - anchor.y)) <= (9 if water else reach):
				cands.append(q)
	cands.sort_custom(func(a, b):
		var da := Vector2(a - anchor).length_squared()
		var db := Vector2(b - anchor).length_squared()
		return da < db if da != db else (a.x < b.x if a.x != b.x else a.y < b.y))
	var used := {}
	var spaced := {}
	for mid in mids:
		var mm: Dictionary = Data.monster(mid)
		var sz: int = CombatantFactory.SIZE_CELLS.get(str(mm.get("size", "medium")), 1)
		var at := Vector2i(-1, -1)
		for pass_i in 2:
			for q in cands:
				if used.has(q) or (pass_i == 0 and spaced.has(q)):
					continue
				var fits := true
				for dx in sz:
					for dy in sz:
						var c: Vector2i = q + Vector2i(dx, dy)
						if c.x >= CHUNK or c.y >= CHUNK or used.has(c) or blocked.has(c) or (cells[c.y * CHUNK + c.x] != (WATER if water else FLOOR)):
							fits = false
				if fits:
					at = q
					break
			if at.x >= 0:
				break
		if at.x < 0:
			continue
		out.append({"mid": mid, "pos": at, "group": tag})
		for dx in sz:
			for dy in sz:
				used[at + Vector2i(dx, dy)] = true
		for dx in range(-1, sz + 1):
			for dy in range(-1, sz + 1):
				spaced[at + Vector2i(dx, dy)] = true
	return out

# ================================================================ in play

static func _pcs(eng: EngineBase) -> Array:
	return eng.all_combatants().filter(func(c): return str(c.get("team", "")) == "party" and c.get("pos", null) is Vector2i and str(c.get("kind", "")) == "pc" \
		and eng.alive(c) and not c.get("dead", false))

static func _world(st: Dictionary, p: Vector2i) -> Vector2:
	return Vector2(p.x + int(st.ox), p.y + int(st.oy)) + Vector2(0.5, 0.5)

## The living monsters of site `key` on the map.
static func keepers(eng: EngineBase, key: String) -> Array:
	return eng.all_combatants().filter(func(c): return str(c.get("site", "")) == key and str(c.get("team", "")) == "enemy" and eng.alive(c) \
		and int(c.get("hp", 0)) > 0 and not c.get("dead", false))

## Whether site `key`'s monsters have come and are all gone (those parked off the map still count as there).
static func cleared(eng: EngineBase, key: String) -> bool:
	var st: Dictionary = eng.s.get("stream", {})
	if not bool(rec_of(st, key).get("spawned", false)):
		return false
	for e in st.get("parked", []):
		if e is Dictionary and str(e.get("c", {}).get("site", "")) == key:
			return false
	return keepers(eng, key).is_empty()

## Host, after every request: sites the party comes upon (announced once), and the bandits of a toll: they call
## out when the party comes near, and stop asking when someone walks up to them unpaid or draws blood.
static func tick(eng: EngineBase) -> Array:
	var out: Array = []
	var s: Dictionary = eng.s
	if not Adventure.on(s) or not on(s.stream):
		return out
	var st: Dictionary = s.stream
	var pcs := _pcs(eng)
	if pcs.is_empty():
		return out
	for c in pcs:
		var wp := _world(st, c.pos)
		for site in near(st, wp, 1):
			var k := str(site.key)
			var rec := rec_of(st, k)
			if center(site).distance_to(wp) <= SEE and not bool(rec.get("seen", false)):
				rec = record(st, k)
				rec.seen = true
				out.append("[color=#ffd166]%s You come upon [b]%s[/b]: %s[/color]" % [_icon(site), str(site.name), str(KINDS[str(site.kind)].blurb)])
	# Every toll whose bandits are on the map.
	var tolls := {}
	for b in eng.all_combatants():
		if str(b.get("toll", "")) != "":
			tolls[str(b.toll)] = true
	for k in tolls:
		var site := by_key(st, str(k))
		if not site.is_empty():
			out.append_array(_toll_tick(eng, site, pcs))
	return out

static func _icon(site: Dictionary) -> String:
	return {"watchtower": "🗼", "shrine": "⛩", "stones": "🗿", "farmstead": "🏚", "caravan": "🛒", "campsite": "🏕", "hermit": "🌿", "pedlar": "🧺",
		"den": "🕳", "beach_wreck": "⚓", "toll": "🚧", "unicorn": "🦄", "hag_market": "🧙"}.get(str(site.kind), "📍")

## A toll's price for the party: TOLL_GP gold per danger level.
static func toll_gp(site: Dictionary) -> int:
	return TOLL_GP * maxi(1, int(site.danger))

## How a toll stands: "" (not met yet), "open" (the bandits want paying), "passed" (paid or talked round) or
## "fight" (it came to blows).
static func toll_state(st: Dictionary, site: Dictionary) -> String:
	var rec := rec_of(st, str(site.key))
	if str(rec.get("state", "")) != "":
		return str(rec.state)
	return "open" if bool(rec.get("hailed", false)) else ""

static func _toll_tick(eng: EngineBase, site: Dictionary, pcs: Array) -> Array:
	var out: Array = []
	var st: Dictionary = eng.s.stream
	var key := str(site.key)
	var rec := rec_of(st, key)
	if rec.is_empty() or not bool(rec.get("spawned", false)) or str(rec.get("state", "")) == "fight":
		return out
	var band: Array = eng.all_combatants().filter(func(c): return str(c.get("toll", "")) == key)
	if band.is_empty():
		return out
	var passed := str(rec.get("state", "")) == "passed"
	# Blood drawn: no more talk, whatever was agreed.
	if band.any(func(b): return int(b.get("hp", 0)) < int(b.get("max_hp", b.get("hp", 0))) or b.get("dead", false) or not eng.alive(b)):
		_toll_fight(eng, site, "")
		out.append("[color=#ff9c8f]🚧 Steel is out: the toll is a fight now.[/color]")
		return out
	if passed:
		return out
	var live: Array = band.filter(func(b): return b.get("pos", null) is Vector2i)
	var nearest := 1 << 20
	for b in live:
		for c in pcs:
			var d: Vector2i = b.pos - c.pos
			if eng.los(b, c):
				nearest = mini(nearest, maxi(absi(d.x), absi(d.y)))
	if nearest <= TOLL_CLOSE:
		_toll_fight(eng, site, "")
		out.append("[color=#ff9c8f]🚧 \"That's close enough, and you've not paid.\" The bandits go for their weapons.[/color]")
	elif nearest <= TOLL_HAIL and not bool(rec.get("hailed", false)):
		rec.hailed = true
		var boss: Dictionary = {}
		for b in live:
			if b.get("toll_boss", false):
				boss = b
		out.append("[color=#ffd166]🚧 [b]\"Hold there!\"[/b] %s steps into the road. \"This road has a toll: [b]%d gp[/b] for the lot of you, and you walk on with all your fingers.\" Answer from where you stand (💬 the toll post, within %d ft): pay, talk them round, or fight. Come within %d ft of them unpaid and they'll stop asking.[/color]" % [
			str(boss.get("name", "A bandit")), toll_gp(site), TOLL_TALK_FT, TOLL_CLOSE * 5])
	return out

## The bandits of toll `site` turn on the party.
static func _toll_fight(eng: EngineBase, site: Dictionary, line: String) -> void:
	var rec := record(eng.s.stream, str(site.key))
	rec.state = "fight"
	for b in eng.all_combatants():
		if str(b.get("toll", "")) == str(site.key):
			b.erase("parley")
	if line != "":
		eng.log_line(line)

## Whether a party character stands in a sheltered campsite (rests there are safe from raids, and count as an
## inn's under the "inn" rest rule).
static func at_camp(s: Dictionary) -> bool:
	if not Adventure.on(s):
		return false
	for c in s.get("combatants", {}).values():
		if str(c.get("kind", "")) == "pc" and str(c.get("team", "")) == "party" and c.get("pos", null) is Vector2i \
				and str(Adventure.site_at(s, c.pos).get("kind", "")) == "camp":
			return true
	return false

# ---------------------------------------------------------------- using a site (the "site_use" request)

## What creature `c` can do at site object `o`: [{"id", "label", "tip", "why" ("" when it can)}].
static func actions(eng: EngineBase, c: Dictionary, o: Dictionary) -> Array:
	var s: Dictionary = eng.s
	if not Adventure.on(s):
		return []
	# Armory chat 28: a stronghold's steward (or its foreman while it goes up).
	if str(o.get("k", "")) == "hold_steward":
		return MapObjects.HOLD.actions(eng, c, o)
	# A stair between realms (Realms): go down, or climb back up.
	if Realms.is_crossing(o):
		return Realms.actions(eng, c, o)
	var st: Dictionary = s.stream
	var site := of_object(st, o)
	if site.is_empty():
		return []
	var out: Array = []
	var who := str(c.get("name", "Someone"))
	var base := "" if not c.is_empty() else "Pick one of your characters first."
	if base == "" and s.get("in_combat", false):
		base = "Not in the middle of a fight."
	var rec := rec_of(st, str(site.key))
	match str(o.get("k", "")):
		"unicorn", "hag_stall":
			out.append_array(Feywild.site_actions(eng, c, o, site, base))
		"tower_stair":
			out.append({"id": "climb", "label": "Climb to the top", "why": base,
				"tip": "%s climbs the stair and looks out: the fog lifts for %d ft around the tower, and towns, lairs and sites within %s ft are marked on the 🌍 Map." % [who, TOWER_SIGHT * 5, Inventory._thousands(TOWER_FAR * 5)]})
		"shrine":
			var why := base
			var state := str(rec.get("state", ""))
			if why == "" and state == "called":
				why = "%s has already called on the faithful here: see 🧭 Quests." % str(site.deity).capitalize()
			elif why == "" and state == "done":
				why = "%s's work here is done. The shrine is at peace." % str(site.deity).capitalize()
			elif why == "" and int(rec.get("tried", {}).get(str(c.get("id", "")), -1)) == GameCalendar.day(s):
				why = "%s has already prayed here today." % who
			out.append({"id": "pray", "label": "Pray (Religion)", "why": why,
				"tip": "A Religion check. %d or more: you learn the shrine's order needs help, and which priest to see. %d or more: %s speaks to %s directly." % [PRAY_DC, vision_dc(int(c.get("level", 1))), str(site.deity), who] + pray_adv_text(c, site)})
			# Armory chat 14: a god of good or evil has a charge for heroes of legend: a questline for an artifact.
			var art_id := Inventory.AF.shrine_offer(s, site)
			if art_id != "":
				out.append({"id": "seek", "label": "Seek %s's charge" % str(site.deity).capitalize(), "why": base,
					"tip": "Kneel and listen. %s has a task for heroes of legend: the %s." % [str(site.deity).capitalize(), str(Data.item(art_id).get("name", art_id))]})
		"standing_stone":
			var why2 := base
			if why2 == "" and int(rec.get("tried", {}).get(str(c.get("id", "")), -1)) == GameCalendar.day(s):
				why2 = "%s has already studied the stones today." % who
			out.append({"id": "study", "label": "Study the carvings (Arcana)", "why": why2,
				"tip": "A DC %d Arcana check: the stones point to a lair or a site nearby you haven't found, which goes on the 🌍 Map." % STUDY_DC})
		"toll_post":
			var ts := toll_state(st, site)
			if ts == "passed":
				out.append({"id": "", "label": "The bandits have let you pass", "why": "The toll is settled. They'll leave you be unless you start something.", "tip": ""})
			elif ts == "fight" or keepers(eng, str(site.key)).is_empty():
				out.append({"id": "", "label": "Nobody is taking tolls here now", "why": "The bandits are dead, gone, or busy trying to kill you.", "tip": ""})
			else:
				var gp := toll_gp(site)
				var poor := Inventory.wealth_cp(Inventory.coins(c)) < gp * 100 if not c.is_empty() else true
				out.append({"id": "pay", "label": "Pay the toll (%d gp)" % gp, "why": base if base != "" else ("%s doesn't carry %d gp." % [who, gp] if poor else ""),
					"tip": "%s pays for the whole party, and the bandits stand aside." % who})
				var tried := bool(rec.get("talked", false))
				for pair in [["talk_persuasion", "Talk them round (Persuasion)", "persuasion"], ["talk_intimidation", "Stare them down (Intimidation)", "intimidation"]]:
					out.append({"id": pair[0], "label": pair[1], "why": base if base != "" else ("They've heard enough talk. Pay, or fight." if tried else ""),
						"tip": "A contest: %s's %s against the bandit leader's Insight. Win, and they wave you through for nothing. Lose, and it's pay or fight. One try." % [who, str(pair[2]).capitalize()]})
				out.append({"id": "fight", "label": "Refuse (fight)", "why": base, "tip": "Tell them where to put their toll. They attack."})
	return out

## Server: creature `c` does `act` at site object `o` (see actions()). Returns "" when something happened, else
## why not.
static func use(eng: EngineBase, c: Dictionary, o: Dictionary, act: String) -> String:
	if str(o.get("k", "")) == "hold_steward":
		return MapObjects.HOLD.use(eng, c, o, act)
	var hit := {}
	for a in actions(eng, c, o):
		if str(a.id) == act and act != "":
			hit = a
	if hit.is_empty():
		return "That can't be done here."
	if str(hit.why) != "":
		return str(hit.why)
	var st: Dictionary = eng.s.stream
	var site := of_object(st, o)
	match act:
		"climb": _climb(eng, c, o, site)
		"pray":
			var res: Dictionary = eng.call("ability_check", c, {"skill": "religion", "dc": PRAY_DC, "label": "Religion (%s)" % str(site.name), "adv": pray_adv(c, site)})
			pray_result(eng, c, o, int(res.total))
		"seek":
			Inventory.AF.shrine_seek(eng, c, site)
		"study":
			var res2: Dictionary = eng.call("ability_check", c, {"skill": "arcana", "dc": STUDY_DC, "label": "Arcana (%s)" % str(site.name)})
			study_result(eng, c, o, bool(res2.ok))
		"pay":
			Inventory.pay(c, toll_gp(site) * 100)
			c.gear_dirty = true
			record(st, str(site.key)).state = "passed"
			eng.log_line("[color=#ffd166]🚧 %s counts out %d gp. The bandits weigh the purse, grin, and stand aside. \"Pleasure. Mind how you go.\"[/color]" % [eng.nm(c), toll_gp(site)])
		"talk_persuasion", "talk_intimidation":
			var boss := toll_boss(eng, site)
			var theirs: Dictionary = eng.call("ability_check", boss, {"skill": "insight", "log": false, "dice": false, "hidden": true}) if not boss.is_empty() else {"total": 10}
			var sk := act.trim_prefix("talk_")
			var mine: Dictionary = eng.call("ability_check", c, {"skill": sk, "vs": int(theirs.total), "label": "%s (the toll)" % sk.capitalize(), "against": boss})
			talk_result(eng, c, site, int(mine.total) > int(theirs.total), int(theirs.total))
		"fight":
			_toll_fight(eng, site, "[color=#ff9c8f]🚧 %s tells the bandits what they can do with their toll. They take it badly.[/color]" % eng.nm(c))
		_:
			return Feywild.site_use(eng, c, o, site, act)
	return ""

## The leader of toll `site`'s bandits (the strongest still standing), or {}.
static func toll_boss(eng: EngineBase, site: Dictionary) -> Dictionary:
	var best := {}
	for b in keepers(eng, str(site.key)):
		if b.get("toll_boss", false):
			return b
		if best.is_empty():
			best = b
	return best

## How a try at talking the bandits round ended (`won`: the talker beat the leader's Insight of `theirs`).
static func talk_result(eng: EngineBase, c: Dictionary, site: Dictionary, won: bool, theirs: int) -> void:
	var rec := record(eng.s.stream, str(site.key))
	rec.talked = true
	if won:
		rec.state = "passed"
		eng.log_line("[color=#7fdc7f]🚧 %s talks the bandits round (their leader's Insight: %d). \"...Fine. Go on, then. Before I change my mind.\" They stand aside.[/color]" % [eng.nm(c), theirs])
	else:
		eng.log_line("[color=#ff9c8f]🚧 The bandits' leader isn't having it (Insight %d). \"Nice try. %d gold, or we take it off your bodies.\"[/color]" % [theirs, toll_gp(site)])

## A watchtower climbed: the fog lifts around it, and what its top can make out goes on the world map.
static func _climb(eng: EngineBase, c: Dictionary, o: Dictionary, site: Dictionary) -> void:
	var s: Dictionary = eng.s
	var st: Dictionary = s.stream
	var at: Vector2i = o.pos
	var cells: Array = []
	for y in range(maxi(0, at.y - TOWER_SIGHT), mini(int(s.h), at.y + TOWER_SIGHT + 1)):
		for x in range(maxi(0, at.x - TOWER_SIGHT), mini(int(s.w), at.x + TOWER_SIGHT + 1)):
			if Vector2(x - at.x, y - at.y).length() <= TOWER_SIGHT:
				cells.append(Vector2i(x, y))
	Fog.paint(s, cells, true)
	var rec := record(st, str(site.key))
	rec.seen = true
	rec.state = "climbed"
	var wp := _world(st, at)
	var found: PackedStringArray = []
	for l in Lairs.near(st, wp, 1):
		var lc := Vector2(Rect2i(l.rect).get_center())
		if lc.distance_to(wp) <= TOWER_FAR and not bool(Lairs.record(st, str(l.key)).seen):
			Lairs.record(st, str(l.key)).seen = true
			found.append("%s (%s)" % [str(l.name), Quests.compass(lc - wp)])
	for other in near(st, wp, TOWER_FAR / CHUNK):
		if str(other.key) == str(site.key) or center(other).distance_to(wp) > TOWER_FAR:
			continue
		var orec := record(st, str(other.key))
		if not bool(orec.get("marked", false)) and not bool(orec.seen):
			orec.marked = true
			found.append("%s (%s)" % [str(other.name).substr(0, 1).to_lower() + str(other.name).substr(1) if str(other.name).begins_with("The ") else str(other.name), Quests.compass(center(other) - wp)])
	for t in Adventure.towns_near(st, wp).slice(0, 3):
		var tc := Adventure._town_centre(st, t)
		if tc.distance_to(wp) <= TOWER_FAR * 2:
			found.append("the roofs of %s (%s)" % [Adventure.town_name(st, t), Quests.compass(tc - wp)])
	eng.log_line("[color=#ffd166]🗼 %s climbs the watchtower and looks out over %s. The land for %d ft around is plain to see.%s[/color]" % [eng.nm(c),
		Adventure.name_at(st, wp) if Adventure.name_at(st, wp) != "" else "the country",
		TOWER_SIGHT * 5, (" From the top: %s. Marked on the 🌍 Map." % ", ".join(found)) if not found.is_empty() else " Nothing else of note shows above the trees."])

## The Religion total a character of `level` needs for a shrine's god to speak to them directly: hard for the
## young, easier for those the gods have reason to know.
## Armory chat 3: a shrine's god listens best to its own. 1 (advantage on the prayer's Religion check) for one of its
## clerics or paladins, -1 (disadvantage) for a character whose alignment is opposed to the god's, else 0.
static func pray_adv(c: Dictionary, site: Dictionary) -> int:
	var deity := str(site.get("deity", ""))
	if deity == "":
		return 0
	if str(c.get("deity", "")) == deity:
		return 1
	return -1 if Rules.align_favour(str(c.get("alignment", "")), Rules.deity_alignment(deity)) < 0 else 0

## The words for pray_adv on the Pray button's tip ("" for none).
static func pray_adv_text(c: Dictionary, site: Dictionary) -> String:
	match pray_adv(c, site):
		1: return " %s follows %s: advantage." % [str(c.get("name", "You")), str(site.deity)]
		-1: return " %s (%s) is opposed to %s's ways (%s): disadvantage." % [str(c.get("name", "You")), Rules.alignment_name(str(c.get("alignment", ""))).to_lower(),
			str(site.deity), Rules.alignment_name(Rules.deity_alignment(str(site.deity))).to_lower()]
	return ""

static func vision_dc(level: int) -> int:
	return 20 if level <= 4 else (18 if level <= 10 else (16 if level <= 16 else 15))

## A prayer at shrine `o` whose Religion check came to `total`: nothing, the shrine's order pointed out (see a
## priest), or a revelation (the work starts at once). See Quests "divine callings".
static func pray_result(eng: EngineBase, c: Dictionary, o: Dictionary, total: int) -> String:
	var s: Dictionary = eng.s
	var st: Dictionary = s.stream
	var site := of_object(st, o)
	var rec := record(st, str(site.key))
	if not rec.get("tried", null) is Dictionary:
		rec.tried = {}
	rec.tried[str(c.get("id", ""))] = GameCalendar.day(s)
	var deity := str(site.deity)
	if total >= vision_dc(int(c.get("level", 1))):
		var q := Quests.deity_begin(eng, c, site, o, true)
		if not q.is_empty():
			rec.state = "called"
			return "vision"
	if total >= PRAY_DC:
		var q2 := Quests.deity_begin(eng, c, site, o, false)
		if not q2.is_empty():
			rec.state = "called"
			return "priest"
		eng.log_line("[color=#a59cb5]⛩ %s reads the offerings: %s's faithful are content, for now.[/color]" % [eng.nm(c), deity])
		return "quiet"
	eng.log_line("[color=#a59cb5]⛩ %s prays at the shrine. The candles gutter; nothing answers. (Each character can try once a day.)[/color]" % eng.nm(c))
	return "silent"

## Standing stones studied (`ok`: the Arcana check passed): the nearest lair or site the party hasn't found goes
## on the world map.
static func study_result(eng: EngineBase, c: Dictionary, o: Dictionary, ok: bool) -> String:
	var s: Dictionary = eng.s
	var st: Dictionary = s.stream
	var site := of_object(st, o)
	var rec := record(st, str(site.key))
	if not rec.get("tried", null) is Dictionary:
		rec.tried = {}
	rec.tried[str(c.get("id", ""))] = GameCalendar.day(s)
	if not ok:
		eng.log_line("[color=#a59cb5]🗿 %s traces the carvings, but they stay lines in stone. (Each character can try once a day.)[/color]" % eng.nm(c))
		return ""
	var wp := center(site)
	var best := ""
	var bd := INF
	var mark := Callable()
	for l in Lairs.open_near(st, wp, 2):
		var lc := Vector2(Rect2i(l.rect).get_center())
		if not bool(st.get("lairs", {}).get(str(l.key), {}).get("seen", false)) and lc.distance_to(wp) < bd:
			bd = lc.distance_to(wp)
			var lk := str(l.key)
			best = "%s, about %s ft %s%s: %s" % [str(l.name), Inventory._thousands(int(round(bd * 5.0 / 50.0)) * 50), Quests.compass(lc - wp), Adventure.in_region(st, lc), Lairs.blurb(st, l)]
			mark = func(): Lairs.record(st, lk).seen = true
	for other in near(st, wp, 10):
		var orec := rec_of(st, str(other.key))
		if str(other.key) == str(site.key) or bool(orec.get("seen", false)) or bool(orec.get("marked", false)) or str(other.kind) in ["pedlar", "toll", "caravan"]:
			continue
		var d := center(other).distance_to(wp)
		if d < bd:
			bd = d
			var ok2 := str(other.key)
			best = "%s, about %s ft %s: %s" % [str(other.name), Inventory._thousands(int(round(d * 5.0 / 50.0)) * 50), Quests.compass(center(other) - wp), str(KINDS[str(other.kind)].blurb)]
			mark = func(): record(st, ok2).marked = true
		break
	if best == "":
		eng.log_line("[color=#a59cb5]🗿 %s reads the stones: they mark nothing near here that you don't already know.[/color]" % eng.nm(c))
		return ""
	mark.call()
	rec.state = "read"
	eng.log_line("[color=#ffd166]🗿 %s reads the stones. One line runs true: [b]%s[/b] It is marked on the 🌍 Map.[/color]" % [eng.nm(c), best])
	return best

# ================================================================ rumours, the world map

## What a site's name reads like in the middle of a sentence.
static func _a(site: Dictionary) -> String:
	var nm := str(site.name)
	if nm.begins_with("The "):
		return "the " + nm.substr(4)
	if str(site.kind) in ["shrine", "beach_wreck"]:
		return "the " + nm.substr(0, 1).to_lower() + nm.substr(1)
	return "a " + nm.to_lower()

## What the innkeeper of town `t` has heard about sites nearby the party hasn't found (BBCode-free text), or "".
static func rumour(st: Dictionary, t: Vector2i, n := 1) -> String:
	if not on(st):
		return ""
	var c := Quests._town_center(t)
	var lines: PackedStringArray = []
	for site in near(st, c, 9):
		var rec := rec_of(st, str(site.key))
		if bool(rec.get("seen", false)) or str(site.kind) in ["pedlar", "hermit"]:
			continue
		var d := center(site) - c
		var where := "about %s ft %s of here" % [Inventory._thousands(int(round(d.length() * 5.0 / 50.0)) * 50), Quests.compass(d)]
		match str(site.kind):
			"toll": lines.append("\"Mind the road: there's talk of bandits taking a toll %s. %d gold, they say, or your teeth.\"" % [where, toll_gp(site)])
			"campsite": lines.append("\"If you're caught out at night, the drovers swear by a sheltered camp %s. Nothing's ever found them there.\"" % where)
			_: lines.append("\"There's %s %s%s. %s\"" % [_a(site), where, Adventure.in_region(st, center(site)), str(KINDS[str(site.kind)].blurb).substr(0, 1).to_upper() + str(KINDS[str(site.kind)].blurb).substr(1)])
		if lines.size() >= n:
			break
	return "\n\n".join(lines)

## Sites for the world map: shrines and watchtowers the party has come upon, and any site something has pointed
## out (standing stones, a watchtower's view): [{"name", "kind", "x", "y", "done"}].
static func atlas_sites(st: Dictionary) -> Array:
	var out: Array = []
	var recs = st.get("minor", null)
	if not recs is Dictionary:
		return out
	for key in recs:
		var rec: Dictionary = recs[key]
		var site := by_key(st, str(key))
		if site.is_empty():
			continue
		if not bool(rec.get("marked", false)) and not (bool(rec.get("seen", false)) and bool(KINDS[str(site.kind)].get("map", false))):
			continue
		var c := Rect2i(site.rect).get_center()
		out.append({"name": str(site.name), "kind": str(site.kind), "x": c.x, "y": c.y, "done": str(rec.get("state", "")) in ["done", "climbed", "read"]})
	return out

# ================================================================ encounters that fit the place, road wardens

const GNOLLS_ORCS := ["gnoll", "gnoll_pack_lord", "giant_hyena", "orc", "orog"]

## How the place shapes the wandering group of chunk ck (world generation 7): {"p" (the chance the group is of the
## place), "only" (monster ids) or "types", "why"}; {} where nothing special lives. Bandits work the roads,
## mostly at night; beasts gather at water and in clearings; the dead walk near graveyards; gnolls and orcs hold
## the badlands.
static func foe_fit(st: Dictionary, ck: Vector2i, night: bool) -> Dictionary:
	if not on(st):
		return {}
	if not road_point(st, ck).is_empty() or _road_through(st, ck):
		return {"p": 0.7 if night else 0.3, "only": BANDITS, "why": "the road"}
	var b := Adventure.chunk_biome(st, ck)
	if b == "graveyard":
		return {"p": 0.7, "types": ["undead"], "why": "a graveyard"}
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if Adventure.chunk_biome(st, ck + d) == "graveyard":
			return {"p": 0.45, "types": ["undead"], "why": "near a graveyard"}
	if b == "badlands":
		return {"p": 0.5, "only": GNOLLS_ORCS, "why": "the badlands"}
	if Adventure.chunk_habitat(st, ck) == "lake":
		return {"p": 0.55, "types": ["beast"], "why": "the water"}
	if b == "forest" and Adventure.landforms_on(st) and Adventure.woods_at(st, Vector2(ck * CHUNK) + Vector2(CHUNK, CHUNK) * 0.5) < 0.22:
		return {"p": 0.45, "types": ["beast"], "why": "a clearing"}
	return {}

## Whether a road crosses chunk ck anywhere (not only through its middle).
static func _road_through(st: Dictionary, ck: Vector2i) -> bool:
	if not Adventure.roads_on(st):
		return false
	var area := Rect2(Vector2(ck * CHUNK), Vector2(CHUNK, CHUNK))
	for e in Adventure.roads_near(st, ck):
		var pts: PackedVector2Array = e.pts
		for k in pts.size() - 1:
			if area.has_point(Geometry2D.get_closest_point_to_segment(area.get_center(), pts[k], pts[k + 1])):
				return true
	return false

## Encounter settings `cfg` for chunk ck, shaped by the place (see foe_fit) on a roll of its own.
static func fit_config(st: Dictionary, ck: Vector2i, cfg: Dictionary) -> void:
	var fit := foe_fit(st, ck, bool(st.get("night", false)))
	if fit.is_empty():
		return
	if float(absi(hash([Adventure._seed(st), ck.x, ck.y, bool(st.get("night", false)), "fit"])) % 10000) / 10000.0 >= float(fit.p):
		return
	if fit.has("only"):
		cfg.only = fit.only
		cfg.match_habitat = false
	elif fit.has("types") and (cfg.get("types", []) as Array).is_empty():
		cfg.types = fit.types
		cfg.match_habitat = false
	cfg.fit = str(fit.why)

## How much likelier (or less likely) a wandering group is in chunk ck for the hour: roads are worked at night
## and quiet by day.
static func chance_mult(st: Dictionary, ck: Vector2i) -> float:
	if not on(st) or not _road_through(st, ck):
		return 1.0
	return 1.4 if bool(st.get("night", false)) else 0.7

## The road warden who stands by the road in chunk ck, a town's guard a little way out of it (never hostile): a
## map-file NPC without its cell ({} when none stands here). One road chunk in two, within two chunks of a town.
static func road_guard(st: Dictionary, ck: Vector2i) -> Dictionary:
	if not on(st) or Adventure.town_of(st, ck) != Adventure.NO_TOWN or Adventure.site_of(st, ck) != "" or Adventure._over_first(st, ck):
		return {}
	if absi(hash([Adventure._seed(st), ck.x, ck.y, "warden"])) % 2 != 0 or road_point(st, ck).is_empty():
		return {}
	if not at_chunk(st, ck).is_empty() or not Lairs.at_chunk(st, ck).is_empty() or not Adventure.road_way(st, ck).is_empty():
		return {}
	var town := Adventure.NO_TOWN
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var t := Adventure.town_of(st, ck + Vector2i(dx, dy))
			if t != Adventure.NO_TOWN:
				town = t
	if town == Adventure.NO_TOWN:
		return {}
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([Adventure._seed(st), ck.x, ck.y, "warden npc"])
	for i in 3:
		rng.randi()
	var tname := Adventure.town_name(st, town)
	var who := NameGen.person(rng, Adventure.town_style(st, town) if Adventure.peoples_on(st) else "human")
	var c := Quests._town_center(town)
	var warn := ""
	for site in near(st, c, 8):
		if str(site.kind) == "toll":
			var d := center(site) - c
			warn = " And if you're taking the road %s: there's word of a toll being taken out past the milestones. Not one of ours." % Quests.compass(d)
			break
	return {"k": "npc", "name": str(who.name), "title": "Road warden", "role": "warden", "town": tname, "nid": "g%d,%d:warden" % [ck.x, ck.y], "icon": "helm", "color": "#5f6b73",
		"greet": str(NameGen.pick(rng, ["Road's clear as far as %s. Past our patrols, you're on your own.", "Evening. %s is just up the road: gates are open, keep your blades sheathed.",
			"You'll be safe enough between here and %s. We walk this stretch day and night."])) % tname,
		"story": "The watch of %s keeps the road this far out, and no further. Monsters don't come near the town while we're on it, and neither do robbers, mostly.%s" % [tname, warn]}
