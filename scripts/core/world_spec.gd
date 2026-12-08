class_name WorldSpec
extends RefCounted
## World Painter I (armory chat 18): a world is a seed plus a spec the generator reads, and it can be finite.
##
## The spec (state.stream.spec) is a saved dictionary of dials and a world shape:
##   "mode": "endless" (today's endless world with dials), "finite" (a bounded world: an isle, a kingdom, a continent,
##           a planet) or "patch" (a painted piece inside the endless world, blending into it at its edges);
##   "size": a SIZES preset ("custom" reads "miles" [w, h]); "edge": "ocean", "mountains" or "wrap" (east-west wrap
##           with polar ice caps north and south);
##   "dials": DIALS values (missing ones take their defaults); "peoples": {people id: weight multiplier};
##   "origin": [x, y], the world cell of the world's north-west corner (prepare() picks it so the party sets out on
##           temperate land: planet-local cell q is world cell origin + q); "seats": {artifact id: place} overrides.
## Nothing here is a full-size array: the generator still works square by square from noise; the spec only moves its
## fields (dials shift the noise values, so every threshold in Adventure keeps its meaning), and finite worlds add a
## low-frequency continent field and latitude (climate bands), rim walls past their edges, and a date-line ocean
## where a wrapped world meets itself.
## Wrapping: the seam band (SEAM squares each side of the date line) is open deep sea with nothing in it, the same
## seen from either side, so when the middle of the map crosses the line the map's world origin (stream.ox) jumps by
## the world's width and nothing on the map moves (wrap_shift, called from MapStream.update).
## A stream with a spec is world generation GEN (11); one without keeps the generation it was made with. A spec of
## all defaults in endless mode gives exactly the world the same seed gives without one.
## Every cache keyed on a world is cleared when a different spec comes into use (touch, called from Adventure._seed).

const GEN := 11
const MILE := 1056            # squares per mile (5 ft squares)
const REGION_SQ := 80         # squares per region side (Adventure.REGION × MapStream.CHUNK)
const MODES := ["endless", "finite", "patch"]
const EDGES := ["ocean", "mountains", "wrap"]
const SIZES := {
	"isle": {"name": "Isle", "miles": [10, 10], "edge": "ocean"},
	"kingdom": {"name": "Kingdom", "miles": [60, 60], "edge": "mountains"},
	"continent": {"name": "Continent", "miles": [250, 250], "edge": "ocean"},
	"planet": {"name": "Planet", "miles": [1000, 500], "edge": "wrap"},
	"custom": {"name": "Custom", "miles": [40, 40], "edge": "ocean"},
}
const SIZE_ORDER := ["isle", "kingdom", "continent", "planet", "custom"]
const CUSTOM_MIN := 2
const CUSTOM_MAX := 2000
## Dial id -> [default, low, high, label, what it does] (the planet view of chat 19 shows them as sliders).
const DIALS := {
	"water": [0.5, 0.0, 1.0, "Water", "how much of the world is sea"],
	"continents": [3, 1, 8, "Continents", "how many great lands a finite world has"],
	"continent_size": [0.5, 0.0, 1.0, "Continent size", "how big those lands are"],
	"mountains": [0.5, 0.0, 1.0, "Mountains", "how high the land rises"],
	"rugged": [0.5, 0.0, 1.0, "Ruggedness", "how broken the high ground is"],
	"heat": [0.5, 0.0, 1.0, "Temperature", "how warm the world is"],
	"spread": [0.5, 0.0, 1.0, "Pole to equator", "how much colder the far north and south are"],
	"moisture": [0.5, 0.0, 1.0, "Moisture", "swamps and wet woods against dry badlands"],
	"rivers": [0.5, 0.0, 1.0, "Rivers", "how many rivers spring in the hills"],
	"lakes": [0.5, 0.0, 1.0, "Lakes", "how many lakes lie in the land"],
	"forest": [0.5, 0.0, 1.0, "Forest cover", "how thick the trees grow"],
	"caves": [0.5, 0.0, 1.0, "Caves", "how often the high ground is honeycombed with caves"],
	"barrows": [0.5, 0.0, 1.0, "Barrow-lands", "how often the dead lie in graveyard country"],
	"danger": [0.5, 0.0, 1.0, "Danger", "how fast the land grows deadly away from home"],
	"towns": [0.5, 0.0, 1.0, "Towns", "how many regions hold a town"],
	"roads": [0.5, 0.0, 1.0, "Roads", "how many roads link the towns"],
	"underdark": [true, false, true, "Underdark", "ways down into the realms below"],
	"feywild": [true, false, true, "Feywild", "fairy rings and moon-gates into the Feywild"],
}
## Armory chat 22 (World Painter V): the layers a DM paints. The surface's dials are DIALS; each realm beside it
## has dials of its own (RDIALS) and paint of its own (spec.realm[layer] = {"dials": {id: value, only those moved
## from their defaults}, "paint": as spec.paint, its tiles and places in the realm's own terms}). Poll: no more
## planes in this plan, but a layer added here (and in Realms.INFO) is all a new one needs to be painted.
const LAYERS := [["", "Surface"], ["underdark", "Upper Underdark"], ["deep", "Lower Underdark"], ["feywild", "Feywild"]]
## Realm dial id -> [default, low, high, label, what it does]. Poll: danger bands are free (1-20) for each layer, with
## a warning when the Upper Underdark's band reaches the Lower's (PlacePaint.cross_flags).
const RDIALS := {
	"underdark": {
		"lo": [3, 1, 20, "Danger from", "the least danger in the Upper Underdark"],
		"hi": [5, 1, 20, "Danger to", "the most danger in the Upper Underdark"],
		"glow": [0.5, 0.0, 1.0, "Glow", "how much glowing fungus, crystal and lava lights the dark"],
		"cities": [0.5, 0.0, 1.0, "Cities", "how many regions hold a drow, duergar or deep gnome city"],
		"lava": [0.5, 0.0, 1.0, "Lava chasms", "how much of the dark is lava"],
		"lakes": [0.5, 0.0, 1.0, "Dark lakes", "how much lies under black water"],
		"crystal": [0.5, 0.0, 1.0, "Crystal caves", "how much glitters with crystal"],
		"fungus": [0.5, 0.0, 1.0, "Fungus forests", "how much is overgrown with giant mushrooms"],
		"ways": [0.5, 0.0, 1.0, "Ways down", "how often the surface's cave country has a way down"],
		"stairs": [0.5, 0.0, 1.0, "Deep stairs", "how many stairs lead on down to the Lower Underdark"],
	},
	"deep": {
		"lo": [6, 1, 20, "Danger from", "the least danger in the Lower Underdark"],
		"hi": [8, 1, 20, "Danger to", "the most danger in the Lower Underdark"],
		"glow": [0.5, 0.0, 1.0, "Glow", "how much glowing fungus, crystal and lava lights the dark"],
		"cities": [0.5, 0.0, 1.0, "Cities", "how many regions hold a city"],
		"lava": [0.5, 0.0, 1.0, "Lava chasms", "how much of the deep is lava"],
		"lakes": [0.5, 0.0, 1.0, "Dark lakes", "how much lies under black water"],
		"crystal": [0.5, 0.0, 1.0, "Crystal caves", "how much glitters with crystal"],
		"fungus": [0.5, 0.0, 1.0, "Fungus forests", "how much is overgrown with giant mushrooms"],
	},
	"feywild": {
		"up": [1, -2, 10, "Danger above the world's", "how much deadlier the Feywild is than the world at the same spot"],
		"twilight": [0.5, 0.0, 1.0, "Twilight", "how much of the Feywild lies in endless dusk"],
		"rings": [0.5, 0.0, 1.0, "Fairy rings", "how many fairy rings open in the world's wilds"],
		"unicorns": [0.5, 0.0, 1.0, "Unicorn glades", "how often a unicorn keeps a glade"],
		"hags": [0.5, 0.0, 1.0, "Hag markets", "how often a hag sets out her stall"],
		"spring": [0.5, 0.0, 1.0, "Court of Spring", "how many eladrin courts keep spring"],
		"summer": [0.5, 0.0, 1.0, "Court of Summer", "how many eladrin courts keep summer"],
		"autumn": [0.5, 0.0, 1.0, "Court of Autumn", "how many eladrin courts keep autumn"],
		"winter": [0.5, 0.0, 1.0, "Court of Winter", "how many eladrin courts keep winter"],
	},
}
const SEAM := 240             # squares each side of a wrapped world's date line that are open sea, nothing in it
## Layers the planet view can reroll on their own (armory chat 19): spec.salt[layer] mixes into their seeds.
const SALTS := ["climate", "rivers", "towns"]
const ANCHOR := Vector2i(5, 20)    # world cell the start spot is put at (home, by the first map's west side; the first town just east)

static var _seen := 0         # spec stamp the world caches were last filled for
static var _k_stamp := 0
static var _k := {}
const _NONE := {}

# ================================================================ making a spec

## A spec with every dial at its default: an endless world just like one with no spec at all.
static func defaults() -> Dictionary:
	var d := {}
	for id in DIALS:
		d[id] = DIALS[id][0]
	return {"v": 1, "mode": "endless", "size": "isle", "edge": "ocean", "dials": d, "peoples": {}}

## A spec of `mode` and size preset `size` (edge: the preset's own unless given; dials over the defaults).
static func make(mode: String, size := "isle", edge := "", dials := {}, miles := []) -> Dictionary:
	var sp := defaults()
	sp.mode = mode if mode in MODES else "endless"
	sp.size = size if SIZES.has(size) else "isle"
	sp.edge = edge if edge in EDGES else str(SIZES[sp.size].edge)
	if sp.mode == "patch" and sp.edge == "wrap":
		sp.edge = "ocean"   # a painted patch lies inside the endless world: it can't wrap
	if sp.size == "custom":
		var m: Array = miles if miles.size() >= 2 else SIZES.custom.miles
		sp.miles = [clampi(int(m[0]), CUSTOM_MIN, CUSTOM_MAX), clampi(int(m[1]), CUSTOM_MIN, CUSTOM_MAX)]
	for id in dials:
		if DIALS.has(id):
			sp.dials[id] = dials[id]
	return clean(sp)

## A clean copy of a saved spec ({} when it is not one).
static func clean(v) -> Dictionary:
	if not v is Dictionary:
		return {}
	var sp := defaults()
	sp.mode = str(v.get("mode", "endless")) if str(v.get("mode", "")) in MODES else "endless"
	sp.size = str(v.get("size", "isle")) if SIZES.has(str(v.get("size", ""))) else "isle"
	sp.edge = str(v.get("edge", "")) if str(v.get("edge", "")) in EDGES else str(SIZES[sp.size].edge)
	if sp.mode == "patch" and sp.edge == "wrap":
		sp.edge = "ocean"
	if sp.size == "custom":
		var m = v.get("miles", SIZES.custom.miles)
		if not m is Array or m.size() < 2:
			m = SIZES.custom.miles
		sp.miles = [clampi(int(m[0]), CUSTOM_MIN, CUSTOM_MAX), clampi(int(m[1]), CUSTOM_MIN, CUSTOM_MAX)]
	var dv = v.get("dials", {})
	if dv is Dictionary:
		for id in DIALS:
			if not dv.has(id):
				continue
			var row: Array = DIALS[id]
			if row[0] is bool:
				sp.dials[id] = bool(dv[id])
			elif row[0] is int:
				sp.dials[id] = clampi(int(dv[id]), int(row[1]), int(row[2]))
			else:
				sp.dials[id] = clampf(float(dv[id]), float(row[1]), float(row[2]))
	var pv = v.get("peoples", {})
	if pv is Dictionary:
		for id in pv:
			if TownPeoples.has(str(id)):
				sp.peoples[str(id)] = clampf(float(pv[id]), 0.0, 4.0)
	for key in ["origin", "start"]:
		var o = v.get(key, null)
		if o is Array and o.size() >= 2:
			sp[key] = [int(o[0]), int(o[1])]
	if v.has("nseed") and sp.mode == "finite":
		sp.nseed = int(v.nseed)
	var seats = v.get("seats", null)
	if seats is Dictionary:
		var sd := {}
		for art in seats:
			if Inventory.AF.SEATS.has(str(art)):
				sd[str(art)] = str(seats[art]).substr(0, 40)
		if not sd.is_empty():
			sp.seats = sd
	# Armory chat 19 (the planet view): rerolled layers ({"climate", "rivers", "towns"} -> salt; 0 = the seed's own)
	# and a start the painter fixed (prepare keeps the origin as it is).
	var sv = v.get("salt", null)
	if sv is Dictionary:
		var sd2 := {}
		for layer in SALTS:
			if int(sv.get(layer, 0)) != 0:
				sd2[layer] = int(sv[layer])
		if not sd2.is_empty():
			sp.salt = sd2
	if bool(v.get("fixed", false)) and sp.has("origin") and sp.mode in ["finite", "patch"]:
		sp.fixed = true
	# Armory chat 20 (land brushes): the painted tiles, pinned towns and waved-away warnings (LandPaint).
	var pt := LandPaint.clean(v.get("paint", null))
	if not pt.is_empty():
		sp.paint = pt
	# Armory chat 22: the realms' own dials and paint.
	var rl := clean_realms(v.get("realm", null))
	if not rl.is_empty():
		sp.realm = rl
	# Armory chat 23 (World Painter VI): square-level edits (DetailPaint); no part of the stamp, as the generator never
	# reads them (they are laid over what it makes).
	var dt := DetailPaint.clean(v.get("detail", null))
	if not dt.is_empty():
		sp.detail = dt
	return sp

## The realms' dials and paint, checked: {layer: {"dials": {moved dials}, "paint": {...}}}; dials at their defaults
## are left out, so a spec whose realm dials were moved back hashes as one that never moved them.
static func clean_realms(v) -> Dictionary:
	var out := {}
	if not v is Dictionary:
		return out
	for layer in RDIALS:
		var lv = v.get(layer, null)
		if not lv is Dictionary:
			continue
		var rec := {}
		var dv = lv.get("dials", null)
		if dv is Dictionary:
			var d := {}
			for id in RDIALS[layer]:
				if not dv.has(id):
					continue
				var row: Array = RDIALS[layer][id]
				var x = clampi(int(round(float(dv[id]))), int(row[1]), int(row[2])) if row[0] is int else clampf(float(dv[id]), float(row[1]), float(row[2]))
				if x != row[0]:
					d[id] = x
			if not d.is_empty():
				rec.dials = d
		var pt := LandPaint.clean(lv.get("paint", null), layer)
		if not pt.is_empty():
			rec.paint = pt
		if not rec.is_empty():
			out[layer] = rec
	return out

## The value of realm dial `id` of `layer` in spec sp (its default when not moved).
static func rdial_of(sp: Dictionary, layer: String, id: String):
	var rv = sp.get("realm", {})
	var lv = rv.get(layer, {}) if rv is Dictionary else {}
	var dv = lv.get("dials", {}) if lv is Dictionary else {}
	return dv.get(id, RDIALS[layer][id][0]) if dv is Dictionary else RDIALS[layer][id][0]

## The value of realm dial `id` of `layer` in stream st's world (its default without a spec).
static func rdial(st: Dictionary, layer: String, id: String):
	var kk := k(st)
	if kk.is_empty():
		return RDIALS[layer][id][0]
	return kk.realm[layer].d[id]

## A 0.5-centred realm dial as a multiplier: 1 at its default, 0 at nothing, 2 at the most.
static func rmult(st: Dictionary, layer: String, id: String) -> float:
	return float(rdial(st, layer, id)) * 2.0

## A 0.5-centred realm dial as a shift: 0 at its default, -0.5 .. 0.5.
static func rshift(st: Dictionary, layer: String, id: String) -> float:
	return float(rdial(st, layer, id)) - 0.5

## The worked-out paint of realm `layer` in stream st's world ({} when none).
static func layer_paint(st: Dictionary, layer: String) -> Dictionary:
	if layer == "":
		return {}
	var kk := k(st)
	if kk.is_empty():
		return kk
	return kk.realm.get(layer, {}).get("paint", {})

## The world's size in squares [w, h] (finite and patch worlds), rounded to whole regions.
static func size_sq(sp: Dictionary) -> Vector2i:
	var m: Array = sp.get("miles", SIZES.get(str(sp.get("size", "isle")), SIZES.isle).miles) if str(sp.get("size", "")) == "custom" \
			else SIZES.get(str(sp.get("size", "isle")), SIZES.isle).miles
	return Vector2i(maxi(1, int(round(float(m[0]) * MILE / REGION_SQ))) * REGION_SQ, maxi(1, int(round(float(m[1]) * MILE / REGION_SQ))) * REGION_SQ)

## Put spec `sp` on stream `st` (a new adventure's, before its first map is painted): the start is picked (prepare),
## and the stream becomes world generation GEN.
static func apply(st: Dictionary, sp: Dictionary) -> void:
	var sd := int(st.get("set", {}).get("seed", 0))
	var spec := prepare(clean(sp), sd)
	st.spec = spec
	st.spec_stamp = stamp_of(spec, sd)
	st.gen = GEN

static func stamp_of(sp: Dictionary, sd: int) -> int:
	# (Keys in sorted order: a spec read back from a save hashes the same however its keys were laid out.)
	var keys: Array = sp.keys().map(func(x): return str(x))
	keys.sort()
	var parts: Array = []
	for key in keys:
		if key != "detail":   # (armory chat 23: square edits are laid over the world, they don't change it)
			parts.append([str(key), sp[key]])
	var h := hash([parts, sd, "world spec"])
	return h if h != 0 else 1

## Whether stream `st` has a spec.
static func on(st: Dictionary) -> bool:
	return int(st.get("spec_stamp", 0)) != 0 and st.get("spec", null) is Dictionary

## Whether stream `st` is a finite world (bounded, with rim walls past its edges).
static func finite(st: Dictionary) -> bool:
	return bool(k(st).get("finite", false))

static func wraps(st: Dictionary) -> bool:
	return bool(k(st).get("wrap", false))

## The world's bounds in world cells (finite and patch worlds), else an empty rect.
static func bounds(st: Dictionary) -> Rect2i:
	var kk := k(st)
	if not bool(kk.get("bounded", false)):
		return Rect2i()
	return Rect2i(Vector2i(kk.ox, kk.oy), Vector2i(kk.Wi, kk.Hi))

# ================================================================ caches

## Clear every world cache when a different spec comes into use (cheap when it hasn't).
static func touch(st: Dictionary) -> void:
	var s := int(st.get("spec_stamp", 0))
	if s != _seen:
		_seen = s
		Adventure.clear_world_caches()

## The spec's worked-out numbers ({} when the stream has none).
static func k(st: Dictionary) -> Dictionary:
	var s := int(st.get("spec_stamp", 0))
	if s == 0:
		return _NONE
	if s == _k_stamp:
		return _k
	var sp = st.get("spec", null)
	if not sp is Dictionary:
		return _NONE
	_k = _build(sp, int(st.get("set", {}).get("seed", 0)))
	_k_stamp = s
	return _k

static func _dial(sp: Dictionary, id: String):
	return sp.get("dials", {}).get(id, DIALS[id][0])

static func _build(sp: Dictionary, sd: int) -> Dictionary:
	var out := {}
	var mode := str(sp.get("mode", "endless"))
	out.mode = mode
	out.bounded = mode in ["finite", "patch"]
	out.finite = mode == "finite"
	out.edge = str(sp.get("edge", "ocean"))
	out.wrap = out.finite and out.edge == "wrap"
	var dw := float(_dial(sp, "water")) - 0.5
	out.sea_shift = dw * 0.9
	out.mtn = (float(_dial(sp, "mountains")) - 0.5) * 0.45
	out.gain = 0.35 + (float(_dial(sp, "rugged")) - 0.5) * 0.7
	out.heat = (float(_dial(sp, "heat")) - 0.5) * 0.8
	out.spread = float(_dial(sp, "spread")) * 2.0
	out.moist = (float(_dial(sp, "moisture")) - 0.5) * 0.8
	out.springs = int(round(float(_dial(sp, "rivers")) * 8.0))
	out.lakes = (float(_dial(sp, "lakes")) - 0.5) * 0.6
	out.woods = (float(_dial(sp, "forest")) - 0.5) * 0.9
	out.caves = -(float(_dial(sp, "caves")) - 0.5) * 0.5
	out.graves = (float(_dial(sp, "barrows")) - 0.5) * 0.5
	out.danger_step = float(Adventure.DANGER_STEP) * pow(2.0, -(float(_dial(sp, "danger")) - 0.5) * 2.0)
	out.town_chance = 0.4 * float(_dial(sp, "towns"))
	var rd := float(_dial(sp, "roads"))
	out.link_n = 1 if rd < 0.25 else (3 if rd >= 0.75 else 2)
	out.link_third = Adventure.LINK_THIRD * rd * 2.0
	out.underdark = bool(_dial(sp, "underdark"))
	out.feywild = bool(_dial(sp, "feywild"))
	out.peoples = sp.get("peoples", {})
	out.seats = sp.get("seats", {})
	out.salt = sp.get("salt", {})
	var cs := int(out.salt.get("climate", 0))
	out.coff = Vector2.ZERO
	if cs != 0:
		# A rerolled climate: the temperature and moisture fields read from far away (the same noise, other weather).
		var hc := hash([sd, "climate", cs])
		out.coff = Vector2(float((hc & 0xffff) - 32768) * 7.0, float(((hc >> 16) & 0xffff) - 32768) * 7.0)
	out.macro = false
	out.lat = false
	# Armory chat 20: the land brushes' paint, in planet-local cells (the origin's frame; the endless world's is 0, 0).
	var po = sp.get("origin", [0, 0]) if out.bounded else [0, 0]
	out.paint = LandPaint.build(sp, sd, int(po[0]), int(po[1]), float(size_sq(sp).x) if out.wrap else 0.0, out.wrap)
	# Armory chat 22: each realm's dials (resolved) and paint, in the same planet-local frame.
	out.realm = {}
	for layer in RDIALS:
		var d := {}
		for id in RDIALS[layer]:
			d[id] = rdial_of(sp, layer, id)
		var lv = sp.get("realm", {}).get(layer, {}) if sp.get("realm", null) is Dictionary else {}
		var lp = lv.get("paint", null) if lv is Dictionary else null
		out.realm[layer] = {"d": d, "paint": LandPaint.build({"paint": lp}, sd, int(po[0]), int(po[1]), float(size_sq(sp).x) if out.wrap else 0.0, out.wrap)
			if lp is Dictionary else {}}
	if not out.bounded:
		return out
	var wh := size_sq(sp)
	out.Wi = wh.x
	out.Hi = wh.y
	out.W = float(wh.x)
	out.H = float(wh.y)
	var o = sp.get("origin", [0, 0])
	out.ox = int(o[0])
	out.oy = int(o[1])
	out.E = clampf(minf(out.W, out.H) * 0.04, 160.0, 4000.0)      # how wide an edge fades into ocean or mountains
	out.CAP = clampf(out.H * 0.03, 240.0, 8000.0)                 # a wrapped world's polar ice caps
	out.fade = clampf(minf(out.W, out.H) * 0.05, 80.0, 400.0)     # a patch's blend into the endless world
	out.macro = true
	out.lat = true
	out.lat_amp = out.spread * clampf(out.H / (500.0 * MILE), 0.0, 1.0)
	# The great lands: centres seeded, kept off the edges (and the date line), apart from each other.
	var n := int(_dial(sp, "continents"))
	var share := 0.15 + float(_dial(sp, "continent_size")) * 0.5
	var r := sqrt(share * out.W * out.H / (float(n) * PI))
	r = minf(r, minf(out.W, out.H) * 0.42)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([sd, "continents", n])
	for i in 3:
		rng.randi()
	var cont: Array = []
	var margin: float = out.E + r * 0.55
	if out.wrap:
		margin = maxf(margin, SEAM + out.E + r * 0.6)
	for i in n:
		var best := Vector3.ZERO
		var best_d := -1.0
		for tries in 24:
			var ri := r * rng.randf_range(0.75, 1.2)
			var mx := minf(margin, out.W * 0.45)
			var my := minf(out.E + ri * 0.55, out.H * 0.45)
			var c := Vector3(rng.randf_range(mx, out.W - mx), rng.randf_range(my, out.H - my), ri)
			var dmin := INF
			for e in cont:
				dmin = minf(dmin, Vector2(c.x, c.y).distance_to(Vector2(e.x, e.y)) / maxf(1.0, (c.z + e.z) * 0.5))
			if dmin > best_d:
				best_d = dmin
				best = c
			if dmin >= 1.6:
				break
		cont.append(best)
	out.cont = cont
	out.r = r
	var mk := func(salt: String, freq: float, oct: int) -> FastNoiseLite:
		var nz := FastNoiseLite.new()
		nz.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		nz.seed = hash([sd, salt, "worldspec"]) & 0x7fffffff
		nz.frequency = freq
		nz.fractal_type = FastNoiseLite.FRACTAL_FBM if oct > 1 else FastNoiseLite.FRACTAL_NONE
		nz.fractal_octaves = maxi(1, oct)
		return nz
	out.warp = mk.call("warp", 1.0 / maxf(r * 0.9, 200.0), 2)
	out.detail = mk.call("detail", 1.0 / maxf(r * 0.22, 120.0), 3)
	out.warp_amp = r * 0.35
	return out

# ================================================================ the fields

## Planet-local cell of world point p (x taken round a wrapped world).
static func _q(kk: Dictionary, p: Vector2) -> Vector2:
	var q := Vector2(p.x - kk.ox, p.y - kk.oy)
	if kk.wrap:
		q.x = fposmod(q.x, kk.W)
	return q

## How much of the spec's rule holds at world point p: 1 in endless and finite worlds, in a patch 1 inside it fading
## to 0 over `fade` squares outside.
static func _w(kk: Dictionary, p: Vector2) -> float:
	if str(kk.mode) != "patch":
		return 1.0
	var q := Vector2(p.x - kk.ox, p.y - kk.oy)
	var dx := maxf(maxf(-q.x, q.x - kk.W), 0.0)
	var dy := maxf(maxf(-q.y, q.y - kk.H), 0.0)
	return clampf(1.0 - Vector2(dx, dy).length() / float(kk.fade), 0.0, 1.0)

static func weight(st: Dictionary, p: Vector2) -> float:
	var kk := k(st)
	return 0.0 if kk.is_empty() else _w(kk, p)

## Squares from the date line of a wrapped world (INF elsewhere).
static func _seam_d(kk: Dictionary, q: Vector2) -> float:
	if not kk.wrap:
		return INF
	return minf(q.x, kk.W - q.x)

## Squares from the nearest edge (wrapped worlds: north and south only), negative outside.
static func _edge_d(kk: Dictionary, q: Vector2) -> float:
	var dy := minf(q.y, kk.H - q.y)
	if kk.wrap:
		return dy
	return minf(minf(q.x, kk.W - q.x), dy)

## Whether world point p lies in a wrapped world's date-line sea.
static func in_seam(st: Dictionary, p: Vector2) -> bool:
	var kk := k(st)
	if kk.is_empty() or not kk.wrap:
		return false
	return _seam_d(kk, _q(kk, p)) < SEAM

## Whether world point p lies in a wrapped world's polar ice.
static func _polar(kk: Dictionary, q: Vector2) -> bool:
	return kk.wrap and minf(q.y, kk.H - q.y) < kk.CAP

## The continent field at planet-local q: about 1 deep in a great land, 0 at its coast, below 0 out at sea; the
## edges (ocean or mountains), the date line and the polar caps worked in.
static func _macro(kk: Dictionary, q: Vector2) -> float:
	var wq := q + Vector2(kk.warp.get_noise_2d(q.x, q.y), kk.warp.get_noise_2d(q.x + 9137.0, q.y - 4211.0)) * float(kk.warp_amp)
	var best := -3.0
	for c in kk.cont:
		var dx := absf(wq.x - c.x)
		if kk.wrap:
			dx = minf(dx, kk.W - dx)
		best = maxf(best, 1.0 - Vector2(dx, wq.y - c.y).length() / c.z)
	var v: float = best * 0.9 + kk.detail.get_noise_2d(q.x, q.y) * 0.25
	var ed := _edge_d(kk, q)
	var fade := clampf(1.0 - ed / float(kk.E), 0.0, 1.0)
	if kk.wrap:
		var sd := _seam_d(kk, q)
		v -= clampf(1.0 - (sd - SEAM) / float(kk.E), 0.0, 1.0) * 1.6
		if _polar(kk, q):
			v = maxf(v, 0.7)   # the ice caps are land
		else:
			# The land rises toward the ice (only there: armory chat 19 found a max with 0 here, which left a planet
			# no open ocean at all).
			var lift := clampf(1.0 - (ed - kk.CAP) / float(kk.E), 0.0, 1.0)
			if lift > 0.0:
				v = maxf(v, lift * 0.5)
	elif str(kk.edge) == "mountains":
		if fade > 0.0:
			v = maxf(v, fade * 0.8)
	else:
		v -= fade * 1.6
	return v

## The sea field at world point p, from the raw sea noise `raw` (no home dryness): below Adventure.SEA_LEVEL is sea.
static func sea(st: Dictionary, p: Vector2, raw: float) -> float:
	var kk := k(st)
	if kk.is_empty():
		return raw
	var w := _w(kk, p)
	if w <= 0.0:
		return LandPaint.sea(st, p, raw)
	var v := raw
	if kk.macro:
		v = raw * 0.3 + _macro(kk, _q(kk, p)) - 0.2
	v -= kk.sea_shift
	return LandPaint.sea(st, p, v if w >= 1.0 else lerpf(raw, v, w))

## What the spec adds to the height field at world point p (mountains dial, a wall of mountains at the edge).
static func height_add(st: Dictionary, p: Vector2) -> float:
	var kk := k(st)
	if kk.is_empty():
		return 0.0
	var w := _w(kk, p)
	var add: float = kk.mtn
	if kk.bounded and not kk.wrap and str(kk.edge) == "mountains":
		var q := _q(kk, p)
		add += clampf(1.0 - _edge_d(kk, q) / float(kk.E), 0.0, 1.0) * 0.75
	return add * w

## Climate at world point p: [temperature add, moisture add, cave field add, graveyard field add, polar (1/0)].
static func climate(st: Dictionary, p: Vector2) -> Array:
	var kk := k(st)
	if kk.is_empty():
		return [0.0, 0.0, 0.0, 0.0, 0.0]
	var w := _w(kk, p)
	var t: float = kk.heat
	var polar := 0.0
	if kk.lat:
		var q := _q(kk, p)
		var lat := clampf(q.y / kk.H, 0.0, 1.0)
		t += float(kk.lat_amp) * (0.3 - 1.4 * absf(lat - 0.5))
		if _polar(kk, q):
			polar = 1.0
	# (Armory chat 20: painted warmth and wetness count in full wherever they were painted.)
	return [t * w + LandPaint.temp(st, p), float(kk.moist) * w + LandPaint.moist(st, p), float(kk.caves) * w, float(kk.graves) * w, polar * w]

static func lake_add(st: Dictionary, p: Vector2) -> float:
	var kk := k(st)
	return 0.0 if kk.is_empty() else float(kk.lakes) * _w(kk, p) + LandPaint.lake_add(st, p)

static func woods_add(st: Dictionary, p: Vector2) -> float:
	var kk := k(st)
	return 0.0 if kk.is_empty() else float(kk.woods) * _w(kk, p)

## The salt of rerolled layer `layer` ("climate", "rivers", "towns"): 0 when it is the seed's own.
static func salt(st: Dictionary, layer: String) -> int:
	var kk := k(st)
	return 0 if kk.is_empty() else int(kk.get("salt", {}).get(layer, 0))

## Where a rerolled climate reads its temperature and moisture fields from: an offset in squares (zero normally).
static func coff(st: Dictionary) -> Vector2:
	var kk := k(st)
	return Vector2.ZERO if kk.is_empty() else kk.get("coff", Vector2.ZERO)

## The temperature at world point p: the land's noise (moved by a rerolled climate) plus the spec's climate add.
static func temperature(st: Dictionary, p: Vector2) -> float:
	var n: FastNoiseLite = Adventure._land(Adventure._lseed(st))[0]
	var t: float = n.get_noise_2d(p.x, p.y)
	var kk := k(st)
	if kk.is_empty():
		return t
	var co: Vector2 = kk.get("coff", Vector2.ZERO)
	if co != Vector2.ZERO:
		t = lerpf(t, n.get_noise_2d(p.x + co.x, p.y + co.y), _w(kk, p))
	return t + float(climate(st, p)[0])

## The moisture at world point p, as temperature().
static func moisture(st: Dictionary, p: Vector2) -> float:
	var n: FastNoiseLite = Adventure._land(Adventure._lseed(st))[1]
	var m: float = n.get_noise_2d(p.x, p.y)
	var kk := k(st)
	if kk.is_empty():
		return m
	var co: Vector2 = kk.get("coff", Vector2.ZERO)
	if co != Vector2.ZERO:
		m = lerpf(m, n.get_noise_2d(p.x + co.x, p.y + co.y), _w(kk, p))
	return m + float(climate(st, p)[1])

## The height noise's fractal gain the spec asks for (ruggedness), or -1 for the default.
static func gain(st: Dictionary) -> float:
	var kk := k(st)
	if kk.is_empty() or is_equal_approx(float(kk.gain), 0.35):
		return -1.0
	return float(kk.gain)

## Squares per danger level at world point p.
static func danger_step(st: Dictionary, p: Vector2) -> float:
	var kk := k(st)
	if kk.is_empty():
		return float(Adventure.DANGER_STEP)
	return lerpf(float(Adventure.DANGER_STEP), float(kk.danger_step), _w(kk, p))

## The chance a region holds a town, region r.
static func town_chance(st: Dictionary, r: Vector2i) -> float:
	var kk := k(st)
	if kk.is_empty():
		return Adventure.TOWN_CHANCE
	return float(kk.town_chance) if _w(kk, _rmid(r)) >= 0.5 else Adventure.TOWN_CHANCE

## Tries at a river's spring per river cell, for the cell around world point p.
static func springs(st: Dictionary, p: Vector2) -> int:
	var kk := k(st)
	if kk.is_empty():
		return Adventure.RIVER_SPRINGS
	return int(kk.springs) if _w(kk, p) >= 0.5 else Adventure.RIVER_SPRINGS

## How a town at world point p links up: [nearest towns joined, how far off a further one still is].
static func links(st: Dictionary, p: Vector2) -> Array:
	var kk := k(st)
	if kk.is_empty() or _w(kk, p) < 0.5:
		return [2, Adventure.LINK_THIRD]
	return [int(kk.link_n), float(kk.link_third)]

## The weight multiplier for people `id` building a town at world point p.
static func people_mult(st: Dictionary, id: String, p: Vector2) -> float:
	var kk := k(st)
	if kk.is_empty() or not kk.peoples.has(id) or _w(kk, p) < 0.5:
		return 1.0
	return float(kk.peoples[id])

## Whether ways down into the Underdark / into the Feywild open in this world.
static func underdark_on(st: Dictionary) -> bool:
	var kk := k(st)
	return kk.is_empty() or bool(kk.underdark)

static func feywild_on(st: Dictionary) -> bool:
	var kk := k(st)
	return kk.is_empty() or bool(kk.feywild)

static func _rmid(r: Vector2i) -> Vector2:
	return Vector2(r * REGION_SQ) + Vector2.ONE * (REGION_SQ * 0.5)

# ================================================================ edges, the rim and wrapping

## Whether region r must stay empty (no town, lair, landmark, site, pocket or crossing): near a finite world's edge,
## past it, or by a wrapped world's date line.
static func quiet_region(st: Dictionary, r: Vector2i) -> bool:
	var kk := k(st)
	if kk.is_empty() or not kk.finite:
		return false
	var rect := Rect2(Vector2(r * REGION_SQ), Vector2.ONE * REGION_SQ)
	for p in [rect.position, rect.position + Vector2(REGION_SQ, 0), rect.position + Vector2(0, REGION_SQ), rect.end, rect.get_center()]:
		var q := _q(kk, p)
		if q.y < 0.0 or q.y > kk.H or (not kk.wrap and (q.x < 0.0 or q.x > kk.W)):
			return true
		if _edge_d(kk, q) < REGION_SQ * 2.0 or _seam_d(kk, q) < SEAM + REGION_SQ:
			return true
	return false

## Whether world cell wc lies past a finite world's edge (a rim wall; a wrapped world has none east or west).
static func rim_at(st: Dictionary, wc: Vector2i) -> bool:
	var kk := k(st)
	if kk.is_empty() or not kk.finite:
		return false
	return _rim(kk, wc)

static func _rim(kk: Dictionary, wc: Vector2i) -> bool:
	var y := wc.y - int(kk.oy)
	if y < 0 or y >= int(kk.Hi):
		return true
	if kk.wrap:
		return false
	var x := wc.x - int(kk.ox)
	return x < 0 or x >= int(kk.Wi)

## 0: chunk ck is inside the world; 1: the rim runs through it; 2: it lies wholly past the edge.
static func rim_kind(st: Dictionary, ck: Vector2i) -> int:
	var kk := k(st)
	if kk.is_empty() or not kk.finite:
		return 0
	var C := MapStream.CHUNK
	var n := 0
	for c in [Vector2i(0, 0), Vector2i(C - 1, 0), Vector2i(0, C - 1), Vector2i(C - 1, C - 1)]:
		if _rim(kk, ck * C + c):
			n += 1
	return 0 if n == 0 else (2 if n == 4 else 1)

## The ground a rim wall stands on: the sea's, the mountains' or the ice's look.
static func _rim_ground(kk: Dictionary, _wc: Vector2i) -> int:
	if kk.wrap:
		return MapGenerator.G_BIOME + maxi(0, MapGenerator.BIOME_THEMES.find("snow"))   # the polar ice
	if str(kk.edge) == "ocean":
		return MapGenerator.G_DEEP
	return MapGenerator.G_BIOME + maxi(0, MapGenerator.BIOME_THEMES.find("stone"))

## A chunk wholly past the world's edge: solid rim, nothing on it, nothing wanders there.
static func rim_chunk(st: Dictionary, cx: int, cy: int) -> Dictionary:
	var kk := k(st)
	var C := MapStream.CHUNK
	var cells := PackedByteArray()
	cells.resize(C * C)
	cells.fill(EngineBase.WALL)
	var ground := PackedByteArray()
	ground.resize(C * C)
	ground.fill(_rim_ground(kk, Vector2i(cx, cy) * C))
	return {"cells": cells, "ground": ground, "props": [], "labels": [], "objects": [], "terrain": "mountain", "sites": [], "quiet": true, "rim": true}

## Chunk `res` (cx, cy) with the squares past the edge turned to rim wall and everything on them taken away.
static func rim_cut(st: Dictionary, res: Dictionary, cx: int, cy: int) -> Dictionary:
	var kk := k(st)
	var C := MapStream.CHUNK
	var o := Vector2i(cx, cy) * C
	var cells: PackedByteArray = res.cells
	var ground: PackedByteArray = res.ground
	var out_cells := {}
	for y in C:
		for x in C:
			if _rim(kk, o + Vector2i(x, y)):
				cells[y * C + x] = EngineBase.WALL
				ground[y * C + x] = _rim_ground(kk, o + Vector2i(x, y))
				out_cells[Vector2i(x, y)] = true
	res.cells = cells
	res.ground = ground
	var inside := func(e) -> bool: return not out_cells.has(Vector2i(int(e.x), int(e.y)))
	res.props = res.get("props", []).filter(inside)
	res.objects = res.get("objects", []).filter(inside)
	res.labels = res.get("labels", []).filter(func(l): return not out_cells.has(Vector2i(clampi(floori(float(l.x)), 0, C - 1), clampi(floori(float(l.y)), 0, C - 1))))
	res.sites = res.get("sites", []).filter(func(s0):
		var sr: Rect2i = s0.rect
		for yy in range(sr.position.y, sr.end.y):
			for xx in range(sr.position.x, sr.end.x):
				if out_cells.has(Vector2i(xx, yy)):
					return false
		return true)
	res.quiet = true
	return res

## A wrapped world: when the middle of the map has crossed the date line, the map's world origin jumps by the
## world's width (the date-line sea is the same from both sides, so nothing on the map moves). Returns the change
## to stream.ox (0 when none).
static func wrap_shift(st: Dictionary, map_w: int) -> int:
	var d := wrap_due(st, map_w)
	if d != 0:
		st.ox = int(st.get("ox", 0)) + d
	return d

## The jump wrap_shift would make now (0 when the middle of the map is still inside the world).
static func wrap_due(st: Dictionary, map_w: int) -> int:
	var kk := k(st)
	if kk.is_empty() or not kk.wrap:
		return 0
	var cx := int(st.get("ox", 0)) + map_w / 2 - int(kk.ox)
	if cx >= int(kk.Wi):
		return -int(kk.Wi)
	if cx < 0:
		return int(kk.Wi)
	return 0

## The same planet cell in the canonical frame (x inside the world), for comparing places across the date line.
static func canonical(st: Dictionary, wc: Vector2i) -> Vector2i:
	var kk := k(st)
	if kk.is_empty() or not kk.wrap:
		return wc
	return Vector2i(int(kk.ox) + posmod(wc.x - int(kk.ox), int(kk.Wi)), wc.y)

# ================================================================ where the party sets out

## Pick where a finite world's (or patch's) party sets out: temperate, dry, well inland, low ground; the spec's
## origin is set so that spot lies at ANCHOR, beside the first map (the first town just past it, by the usual rules).
static func prepare(sp: Dictionary, sd: int) -> Dictionary:
	if not str(sp.get("mode", "endless")) in ["finite", "patch"]:
		sp.erase("origin")
		sp.erase("start")
		sp.erase("fixed")
		return sp
	if bool(sp.get("fixed", false)) and sp.get("origin", null) is Array:
		return sp   # armory chat 19: the World Painter showed (or the DM moved) this start: keep it
	var probe: Dictionary = sp.duplicate(true)
	probe.origin = [0, 0]
	probe.erase("nseed")
	var best := Vector2.ZERO
	var best_score := -INF
	var best_ns := -1
	# The land near where the party sets out (world cells about ANCHOR) is the seed's noise there, wherever in the
	# world that is; so a finite world may draw its land from another seed of its own (spec.nseed, tried in turn)
	# until it finds a spot whose great land, latitude and local climate all fit.
	# (A painted patch keeps the endless world's own land, which runs on past its edges: no seed of its own.)
	# (Within one land seed the ground about home hardly changes from spot to spot, only the great land and climate
	# do; so many seeds with a few spots each beat few seeds with many.)
	var finite_mode := str(sp.get("mode", "")) == "finite"
	for attempt in (32 if finite_mode else 1):
		var ns := sd if attempt == 0 else (hash([sd, "world land", attempt]) & 0x7fffffff)
		if attempt > 0:
			probe.nseed = ns
		var st := {"set": {"seed": sd, "terrain": "forest"}, "adv": true, "gen": GEN, "home": [1 << 27, 1 << 27], "first": [0, 0],
			"spec": probe, "spec_stamp": stamp_of(probe, sd)}
		var kk := k(st)
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([sd, "world start", attempt])
		for i in 3:
			rng.randi()
		var W: float = kk.W
		var H: float = kk.H
		var mx := minf(W * 0.45, float(kk.E) + REGION_SQ * 3.0)
		var my := minf(H * 0.45, float(kk.E) + REGION_SQ * 3.0)
		if kk.wrap:
			mx = minf(W * 0.45, SEAM + float(kk.E) + REGION_SQ * 4.0)
			my = minf(H * 0.45, float(kk.CAP) + float(kk.E) + REGION_SQ * 2.0)
		var done := false
		for i in (100 if finite_mode else 400):
			var q := Vector2(rng.randf_range(mx, W - mx), rng.randf_range(my, H - my))
			if i % 4 != 3 and not kk.cont.is_empty():
				# Mostly well inside one of the great lands.
				var c: Vector3 = kk.cont[rng.randi() % kk.cont.size()]
				q = Vector2(c.x, c.y) + Vector2.RIGHT.rotated(rng.randf() * TAU) * c.z * sqrt(rng.randf()) * 0.6
				q = Vector2(clampf(q.x, mx, W - mx), clampf(q.y, my, H - my))
			if kk.lat and kk.lat_amp > 0.3:
				q.y = H * 0.5 + (q.y - H * 0.5) * 0.6   # keep to the temperate middle of a big world
			# Try it where it would be: the planet spot q at world cell ANCHOR.
			kk.ox = ANCHOR.x - roundi(q.x)
			kk.oy = ANCHOR.y - roundi(q.y)
			Adventure.clear_world_caches()   # (the world caches are keyed by stamp and square, and the squares just moved)
			var sc := _start_score(st, Vector2(ANCHOR))
			if sc > best_score:
				best_score = sc
				best = q
				best_ns = attempt
			if sc >= 10.0:
				done = true
				break
		if done:
			break
	_k_stamp = 0   # (the probe's numbers were moved about: never reuse them)
	Adventure.clear_world_caches()
	if best_ns > 0:
		sp.nseed = hash([sd, "world land", best_ns]) & 0x7fffffff
	else:
		sp.erase("nseed")
	var spot := Vector2i(best.round())
	sp.origin = [ANCHOR.x - spot.x, ANCHOR.y - spot.y]
	sp.start = [spot.x, spot.y]
	return sp

## How good world point a (in probe stream st) is to set out from; 10+ is good enough.
static func _start_score(st: Dictionary, a: Vector2) -> float:
	var score := 0.0
	# Dry, well inland and temperate: the start, its first town east of it, and the ground around.
	for d in [Vector2(0, 0), Vector2(60, 0), Vector2(100, 20), Vector2(-60, 40), Vector2(120, -40), Vector2(0, 120), Vector2(200, 0), Vector2(-160, -80)]:
		var v := Adventure.sea_value(st, a + d)
		if v < Adventure.BEACH_TOP + 0.1:
			return -100.0 + score
		var cl: Array = climate(st, a + d)
		if temperature(st, a + d) < Adventure.COLD + 0.1 or float(cl[4]) > 0.0:
			# Snow at the start or its first town rules the spot out; further off it only counts against it, so a
			# world with no perfect spot still settles on the mildest one.
			if d.x <= 100.0 and d.y >= 0.0 and d.y <= 20.0:
				return -60.0 + score
			score -= 12.0
		score += clampf(v + 0.2, 0.0, 0.6)
	var q := a
	# Temperate, low ground: forest is best, badlands will do; not snow, mountains or caves.
	var b := Adventure.biome_at(st, q)
	var c: Array = climate(st, q)
	match b:
		"forest": score += 6.0
		"badlands", "graveyard": score += 3.0
		"swamp": score += 1.5
		_: score -= 4.0
	if float(c[4]) > 0.0:
		score -= 50.0
	# The first town (just east) and the land round it: no mountains, caves or snow there either.
	# (The first town stands a few chunks east of the start: test the whole strip it may fall in.)
	# Home and the likeliest town squares weigh most; the rest of the strip a little (a third of most lands is
	# mountain, snow or cave, so a strip with none at all is rare).
	var spots: Array = [[Vector2(0, 0), 8.0], [Vector2(15, -6), 6.0], [Vector2(15, 6), 6.0], [Vector2(30, 0), 6.0],
		[Vector2(60, 0), 8.0], [Vector2(80, 0), 8.0], [Vector2(70, 10), 6.0], [Vector2(-40, 0), 1.0], [Vector2(0, 60), 1.0]]
	for x in range(40, 181, 20):
		for y in [-10, 15, 40]:
			spots.append([Vector2(x, y), 1.0])
	for sp in spots:
		if Adventure.biome_terrain(st, Adventure.biome_at(st, q + sp[0])) in ["mountain", "cave", "arctic"]:
			score -= float(sp[1])
	var t: float = temperature(st, q)
	if t > Adventure.COLD + 0.15:
		score += 2.0
	if Adventure.height_value(st, q) < Adventure.MOUNT_H - 0.1:
		score += 1.5
	return score

# ================================================================ artifact seats (armory chat 14 rule)

## How far about home (in regions) a finite world looks for its artifact seats.
const SEAT_REACH := 14
const SEAT_CELLS := 3   # landmark cells (5 × 5 regions each) about home

## The places a finite world's artifact questlines are offered from: {artifact id: place}, place "t:cx,cy" (a city's
## leader), "l:gx,gy" (a broken wizard's tower), "s:cx,cy" (a shrine by a landmark). Worked out once and kept in
## stream.seats; the spec's own "seats" (painted, World Painter chats 20-22) come first. {} for other worlds.
static func seats(st: Dictionary) -> Dictionary:
	if Adventure._below(st) or Adventure._fey(st):
		return {}
	if not finite(st):
		return PlacePaint.seats(st)   # (armory chat 21: only the seats the DM painted)
	if st.get("seats", null) is Dictionary and int(st.get("seats_stamp", int(st.get("spec_stamp", 0)))) == int(st.get("spec_stamp", 0)):
		return st.seats
	var out := {}
	var home_r := Adventure._region_of(Adventure._chunk_of(Adventure._home(st)))
	# Cities: the greatest human (or northfolk) city and the greatest dwarf city.
	var best := {"human": [null, -1.0], "dwarf": [null, -1.0]}
	for t in Adventure.towns_in(st, home_r - Vector2i.ONE * SEAT_REACH, home_r + Vector2i.ONE * SEAT_REACH):
		if Adventure.town_size(st, t) != "city":
			continue
		var pp := Adventure.town_people(st, t)
		var fam := "dwarf" if pp == "dwarf" else ("human" if pp in ["human", "northfolk"] else "")
		if fam == "":
			continue
		var score := float(absi(hash([Adventure._seed(st), t, "seat"])) % 1000) / 1000.0
		if score > float(best[fam][1]):
			best[fam] = [t, score]
	if best.human[0] != null:
		out.orb_of_dragonkind = "t:%d,%d" % [best.human[0].x, best.human[0].y]
	if best.dwarf[0] != null:
		out.axe_of_the_dwarvish_lords = "t:%d,%d" % [best.dwarf[0].x, best.dwarf[0].y]
	# A broken wizard's tower; a shrine by a landmark whose god is good, and one whose god is evil.
	var tower := ""
	var good := ""
	var evil := ""
	var g0 := Landmarks.cell_of_region(home_r)
	var cells: Array = []
	for gy in range(-SEAT_CELLS, SEAT_CELLS + 1):
		for gx in range(-SEAT_CELLS, SEAT_CELLS + 1):
			cells.append(g0 + Vector2i(gx, gy))
	cells.sort_custom(func(a, b): return a.distance_squared_to(g0) > b.distance_squared_to(g0) or (a.distance_squared_to(g0) == b.distance_squared_to(g0) and Adventure._vless(a, b)))
	for gc in cells:
		var l := Landmarks.in_cell(st, gc)
		if l.is_empty():
			continue
		if str(l.kind) == "broken_tower" and tower == "":
			tower = "l:%s" % str(l.key)
		for cc in l.get("companions", []):
			var site := Sites.at_chunk(st, Adventure._vec(cc))
			if site.is_empty() or str(site.get("kind", "")) != "shrine":
				continue
			var kind: String = Inventory.AF._kind_of(str(NameGen.DEITY_ALIGN.get(str(site.get("deity", "")), "")))
			if kind == "good" and good == "":
				good = "s:%s" % str(site.key)
			elif kind == "evil" and evil == "":
				evil = "s:%s" % str(site.key)
	if tower != "":
		for art in ["hand_of_vecna", "eye_of_vecna", "sword_of_kas"]:
			out[art] = tower
	if good != "":
		out.book_of_exalted_deeds = good
	if evil != "":
		out.book_of_vile_darkness = evil
		out.wand_of_orcus = evil
	# Armory chat 21: places painted as an artifact's seat, then the spec's own.
	var painted := PlacePaint.seats(st)
	for art in painted:
		out[art] = painted[art]
	var own: Dictionary = k(st).get("seats", {})
	for art in own:
		out[art] = own[art]
	st.seats = out
	st.seats_stamp = int(st.get("spec_stamp", 0))
	return out

## Whether place `where` may offer artifact `art`: anywhere fitting when the world gives it no seat.
static func seat_ok(st: Dictionary, art: String, where: String) -> bool:
	var s := seats(st)
	return not s.has(art) or str(s[art]) == where

# ================================================================ shares, for tests and the planet view

## What share of an n × n block of regions (from region r0) each kind of land takes, sampled at region middles:
## {"sea", "mountain", "arctic", "swamp", "badlands", "forest", "cave", "graveyard", "regions"}.
static func shares(st: Dictionary, r0: Vector2i, n: int, step := 1) -> Dictionary:
	var out := {"sea": 0.0, "mountain": 0.0, "arctic": 0.0, "swamp": 0.0, "badlands": 0.0, "forest": 0.0, "cave": 0.0, "graveyard": 0.0}
	var tot := 0
	for ry in range(0, n, step):
		for rx in range(0, n, step):
			var p := _rmid(r0 + Vector2i(rx, ry))
			tot += 1
			if Adventure.sea_value(st, p) < Adventure.SEA_LEVEL:
				out.sea += 1.0
				continue
			var b := Adventure.biome_at(st, p)
			var t := Adventure.biome_terrain(st, b)
			if b in ["tundra", "taiga", "frozen_marsh"]:
				out.arctic += 1.0
			elif t == "mountain":
				out.mountain += 1.0
			elif out.has(b):
				out[b] += 1.0
	for key in out:
		out[key] = out[key] / maxf(1.0, float(tot))
	out.regions = tot
	return out

# ================================================================ the planet view's start marker (armory chat 19)

## Put a finite world's (or patch's) start at planet-local cell q (the DM moved the marker): the origin moves so q
## lies at ANCHOR, and the spec is fixed so prepare keeps it. Returns {"ok", "why", "spec", "warn"}: refused (ok
## false, with why) at sea, on the polar ice, past or next to an edge; warn says what is poor about a spot it takes.
static func move_start(sp: Dictionary, sd: int, q: Vector2i) -> Dictionary:
	var out := sp.duplicate(true)
	if not str(out.get("mode", "")) in ["finite", "patch"]:
		return {"ok": false, "why": "Only a finite world or a painted patch has a start to move.", "spec": sp}
	var wh := size_sq(out)
	var margin := REGION_SQ * 3
	if q.x < margin or q.y < margin or q.x > wh.x - margin or q.y > wh.y - margin:
		return {"ok": false, "why": "Too close to the edge of the world.", "spec": sp}
	out.origin = [ANCHOR.x - q.x, ANCHOR.y - q.y]
	out.start = [q.x, q.y]
	out.fixed = true
	var st := probe_stream(out, sd, true)
	if in_seam(st, Vector2(ANCHOR)):
		return {"ok": false, "why": "That is the open sea where the world meets itself.", "spec": sp}
	var cl: Array = climate(st, Vector2(ANCHOR))
	if float(cl[4]) > 0.0:
		return {"ok": false, "why": "That is the polar ice.", "spec": sp}
	var score := _start_score(st, Vector2(ANCHOR))
	if score <= -90.0:
		return {"ok": false, "why": "That is open sea: the party needs dry land to set out from.", "spec": sp}
	var warn := ""
	if score < -40.0:
		warn = "Snow lies at the start or on the way to the first town."
	elif score < 0.0:
		warn = "Rough country: mountains, caves or snow lie close by."
	return {"ok": true, "why": "", "spec": out, "warn": warn}

## A stream for looking at a spec without an adventure: the world of seed `sd` and spec `sp`, the party setting out
## at ANCHOR (as a real adventure's would). The spec is used as given (prepare it first for a finite world).
## `far_home`: no dry ground kept about the start (to judge the land itself there, as prepare does).
static func probe_stream(sp: Dictionary, sd: int, far_home := false) -> Dictionary:
	var spec := clean(sp)
	var home: Array = [1 << 27, 1 << 27] if far_home else [ANCHOR.x, ANCHOR.y]
	return {"set": {"seed": sd, "terrain": "forest"}, "adv": true, "gen": GEN, "home": home, "first": [40, 30],
		"spec": spec, "spec_stamp": stamp_of(spec, sd), "ox": 0, "oy": 0}

# ================================================================ saved worlds (armory chat 19)

## Worlds the World Painter saved: user://worlds/<name>.json = {"name", "seed", "spec", "saved"} (a test run keeps
## its own folder, so the player's worlds are never touched).
static var test_dir := ""

static func worlds_dir() -> String:
	if test_dir != "":
		return test_dir
	if Array(OS.get_cmdline_args()).any(func(a): return str(a).begins_with("res://tests/")):
		return "user://worlds_test_run"
	return "user://worlds"

static func list_worlds() -> Array:
	var out: Array = []
	var d := DirAccess.open(worlds_dir())
	if d == null:
		return out
	for f in d.get_files():
		if f.ends_with(".json"):
			var w := load_world(f.trim_suffix(".json"))
			if not w.is_empty():
				out.append(w)
	out.sort_custom(func(a, b): return int(a.get("saved", 0)) > int(b.get("saved", 0)))
	return out

static func load_world(nm: String) -> Dictionary:
	var path := "%s/%s.json" % [worlds_dir(), nm]
	if nm.validate_filename() == "" or not FileAccess.file_exists(path):
		return {}
	var v = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not v is Dictionary or not v.get("spec", null) is Dictionary:
		return {}
	var spec := clean(v.spec)
	if spec.is_empty():
		return {}
	return {"name": str(v.get("name", nm)), "seed": int(v.get("seed", 0)), "spec": spec, "saved": int(v.get("saved", 0))}

## Save world `nm` (seed and spec); false when the name can't be a file name or the write failed.
static func save_world(nm: String, sd: int, sp: Dictionary) -> bool:
	nm = nm.strip_edges()
	if nm == "" or nm.validate_filename() != nm:
		return false
	DirAccess.make_dir_recursive_absolute(worlds_dir())
	var f := FileAccess.open("%s/%s.json" % [worlds_dir(), nm], FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify({"name": nm, "seed": sd, "spec": clean(sp), "saved": int(Time.get_unix_time_from_system())}, "  "))
	f.close()
	return true

static func delete_world(nm: String) -> void:
	if nm.validate_filename() != "":
		DirAccess.remove_absolute("%s/%s.json" % [worlds_dir(), nm])

## The generator settings an adventure in saved world `w` needs on top of its own: its seed and its spec.
static func world_settings(w: Dictionary) -> Dictionary:
	if w.is_empty():
		return {}
	return {"seed": int(w.get("seed", 0)), "world": clean(w.get("spec", {}))}
