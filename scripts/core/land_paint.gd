class_name LandPaint
extends RefCounted
## World Painter III (armory chat 20): land brushes. The DM paints the land itself: biome, raise and lower, smooth,
## flatten, water (sea, lake or dry land), wetter or drier, warmer or colder, danger up or down, and "back to
## generated" (erase).
##
## Paint is sparse tiles in the world spec (spec.paint), so a whole planet costs only what was painted:
##   "t": {"L:x,y": tile}  tiles of level L (0..LEVELS-1) are TILE << L squares a side, keyed by their place in
##        planet-local cells (world cell - the spec's origin, the planet view's frame), so painted land stays with the
##        great lands when the start moves. A brush paints at the level its size calls for (a wide brush on the whole
##        planet paints big tiles; a small one at the Land zoom paints chunk-sized ones). Levels add up.
##        A tile: "h" height, "t" temperature, "m" moisture, "w" sea (+ sea, - dry land), "l" lake (+ lake, - none),
##        "d" danger levels, each an int in thousandths (exact through JSON); "b" a surface biome (the finest level
##        that has one wins).
##   "towns": {"rx,ry": [cx, cy, people, size, land]}  towns pinned when a stroke first came near them (poll: a
##        town stays where it stood, with a warning badge, when paint no longer suits it); "pk": the world they were
##        pinned in (seed, origin, land seed, town salt): another world ignores them.
##   "ok": ["cx,cy"...]  towns whose warning the DM waved away.
## The numeric fields are read bilinearly between tile middles, so painted ground slopes smoothly; a biome is read
## from the tile under a jittered point (organic edges), and Adventure.cell_biome's dither (BLEND, 6 squares) mixes
## the border strip as it does between any two lands. Nothing is painted below the surface (the realms below have
## lands of their own); the Feywild mirrors the painted surface as it mirrors the generated one.
## Rivers re-trace by themselves: they follow Adventure.height_value, which reads the paint, and every world cache
## is cleared when the spec (and so its stamp) changes.

const TILE := 20            # squares a side of a level-0 tile (a chunk)
const LEVELS := 8           # 20, 40, ... 2560 squares a side
const Q := 1000.0           # stored values are thousandths
const FIELDS := ["h", "t", "m", "w", "l", "d", "g"]   # "g" (armory chat 22): glow below, twilight in the Feywild
const LIMIT := {"h": 1.2, "t": 1.0, "m": 1.0, "w": 1.0, "l": 1.0, "d": 10.0, "g": 1.0}
## Tool id -> [button text, what it does]
const TOOLS := [
	["biome", "🌲 Land", "Paint a kind of land (forest, desert, swamp, snow, mountains…)"],
	["raise", "⛰ Raise", "Raise the ground: hills, then mountains"],
	["lower", "⬇ Lower", "Lower the ground: valleys and low country"],
	["smooth", "〰 Smooth", "Even out the ground under the brush"],
	["flatten", "▭ Flatten", "Bring the ground to the height where the stroke began"],
	["water", "🌊 Water", "Fill with sea or a lake, or make dry land"],
	["wetter", "💧 Wetter", "Wetter land: swamps and green woods"],
	["drier", "☀ Drier", "Drier land: badlands and desert"],
	["warmer", "🔥 Warmer", "Warmer land"],
	["colder", "❄ Colder", "Colder land: snow and frozen marsh"],
	["danger_up", "☠ Danger +", "Deadlier land"],
	["danger_down", "🕊 Danger −", "Safer land"],
	["erase", "⌫ Generated", "Back to generated: rub the paint out"],
]
## Additive tools: [field, change per stroke at full strength].
const STEP := {"raise": ["h", 0.2], "lower": ["h", -0.2], "wetter": ["m", 0.18], "drier": ["m", -0.18], "warmer": ["t", 0.14], "colder": ["t", -0.14],
	"danger_up": ["d", 1.0], "danger_down": ["d", -1.0], "glow_up": ["g", 0.5], "glow_down": ["g", -0.5], "dusk": ["g", 0.6], "dawn": ["g", -0.6]}
## Armory chat 22: the brushes of the realms below (their own lands, light and danger) and the Feywild's extra two.
const UNDER_TOOLS := [
	["biome", "🍄 Land", "Paint a land of the deep: winding tunnels, fungus forest, dark lake, crystal caves or lava chasm"],
	["glow_up", "✨ Glow", "More glowing fungus, crystal and lava light"],
	["glow_down", "🌑 Dark", "Less light: blacker caves"],
	["danger_up", "☠ Danger +", "Deadlier caves"],
	["danger_down", "🕊 Danger −", "Safer caves"],
	["erase", "⌫ Generated", "Back to generated: rub the paint out"],
]
const FEY_TOOLS := [
	["dusk", "🌙 Twilight", "Endless twilight: dim light all day, glowing flowers"],
	["dawn", "☀ Daylight", "Day and night as in the world"],
]
const WATER_MODES := [["sea", "Sea"], ["lake", "Lake"], ["land", "Dry land"]]
const PIN_REGIONS := 400    # a stroke works out every town of at most this many regions round it (more: only the towns the DM has seen)

static func biomes() -> Array:
	return Adventure.BIOMES.keys()

## The lands a Land brush paints on layer `layer` ("" the surface, a Realms.INFO id).
static func biomes_for(layer: String) -> Array:
	return Realms.BIOMES.keys() if Realms.is_under(layer) else biomes()

## The brushes of layer `layer`: the surface's own in the Feywild (it mirrors the world unless painted over), plus
## twilight and daylight; the realms below have their own lands, glow and danger.
static func tools_for(layer: String) -> Array:
	if Realms.is_under(layer):
		return UNDER_TOOLS
	if layer == "feywild":
		var out: Array = TOOLS.slice(0, TOOLS.size() - 1)
		out.append_array(FEY_TOOLS)
		out.append(TOOLS[-1])
		return out
	return TOOLS

static func tool_text(id: String) -> String:
	for t in TOOLS + UNDER_TOOLS + FEY_TOOLS:
		if t[0] == id:
			return t[1]
	return id

static func tile_size(level: int) -> int:
	return TILE << clampi(level, 0, LEVELS - 1)

## The level a brush of `radius` squares paints at, seen at `spp` squares a pixel: about eight tiles across its
## radius, never finer than a pixel.
static func level_for(radius: float, spp: float) -> int:
	var s := maxf(radius / 8.0, spp)
	return clampi(roundi(log(maxf(s / TILE, 1.0)) / log(2.0)), 0, LEVELS - 1)

# ================================================================ the stored form

static func _key(level: int, c: Vector2i) -> String:
	return "%d:%d,%d" % [level, c.x, c.y]

static func _unkey(k: String) -> Array:
	var a := k.split(":")
	if a.size() != 2:
		return []
	var b := a[1].split(",")
	if b.size() != 2 or not a[0].is_valid_int() or not b[0].is_valid_int() or not b[1].is_valid_int():
		return []
	var lv := int(a[0])
	if lv < 0 or lv >= LEVELS:
		return []
	return [lv, Vector2i(int(b[0]), int(b[1]))]

## A clean copy of saved paint ({} when there is none). `layer`: whose paint it is (armory chat 22: a realm's tiles
## hold its own lands; only the surface pins towns).
static func clean(v, layer := "") -> Dictionary:
	if not v is Dictionary:
		return {}
	var out := {}
	var tv = v.get("t", {})
	if tv is Dictionary:
		var tiles := {}
		var bs := biomes_for(layer)
		# (Sorted, so the same paint always hashes to the same world stamp, however it was laid out.)
		var tkeys: Array = tv.keys().map(func(x): return str(x))
		tkeys.sort()
		for k in tkeys:
			if _unkey(str(k)).is_empty() or not tv[k] is Dictionary:
				continue
			var t := _clean_tile(tv[k], bs)
			if not t.is_empty():
				tiles[str(k)] = t
		if not tiles.is_empty():
			out.t = tiles
	var pv = v.get("towns", {}) if layer == "" else {}
	if pv is Dictionary:
		var towns := {}
		var pkeys: Array = pv.keys().map(func(x): return str(x))
		pkeys.sort()
		for k in pkeys:
			var r = pv[k]
			if r is Array and r.size() >= 5 and str(k).split(",").size() == 2:
				towns[str(k)] = [int(r[0]), int(r[1]), str(r[2]), str(r[3]), str(r[4])]
		if not towns.is_empty():
			out.towns = towns
			out.pk = int(v.get("pk", 0))
	var ok = v.get("ok", [])
	if ok is Array and not ok.is_empty():
		var oks: Array = []
		for x in ok:
			if not str(x) in oks and oks.size() < 500:
				oks.append(str(x))
		oks.sort()
		out.ok = oks
	# Armory chat 21: placed things (PlacePaint), and the last place id handed out.
	var pl := PlacePaint.clean(v.get("places", null), layer)
	if not pl.is_empty():
		out.places = pl
		out.pn = maxi(int(v.get("pn", 0)), 0)
	return out

static func _clean_tile(t: Dictionary, bs: Array) -> Dictionary:
	var out := {}
	for f in FIELDS:
		if t.has(f):
			var lim := int(float(LIMIT[f]) * Q)
			var x := clampi(int(round(float(t[f]))), -lim, lim)
			if x != 0:
				out[f] = x
	if t.has("b") and str(t.b) in bs:
		out.b = str(t.b)
	return out

## Whether spec `sp` has any paint.
static func has_paint(sp: Dictionary) -> bool:
	return sp.get("paint", null) is Dictionary and not (sp.paint.get("t", {}) as Dictionary).is_empty()

static func tile_count(sp: Dictionary) -> int:
	return (sp.get("paint", {}).get("t", {}) as Dictionary).size() if sp.get("paint", null) is Dictionary else 0

## The key towns are pinned under: the world they were worked out in.
static func pin_key(sp: Dictionary, sd: int) -> int:
	return hash([sd, sp.get("origin", [0, 0]), int(sp.get("nseed", 0)), int(sp.get("salt", {}).get("towns", 0)), str(sp.get("mode", "")), str(sp.get("size", "")),
		sp.get("miles", [])])

# ================================================================ worked out once per spec (WorldSpec.k)

## The paint's worked-out form for WorldSpec._build: {} without paint, else {"lv": [level -> {Vector2i: packed
## values}], "bio": [level -> {Vector2i: biome}], "levels": [used], "rect": painted planet cells (grown), "ox", "oy",
## "W", "wrap", "jit", "towns": {region: pin}, "town_at": {corner: pin}, "ok": {corner: true}}.
static func build(sp: Dictionary, sd: int, ox: int, oy: int, W: float, wraps: bool) -> Dictionary:
	var pv = sp.get("paint", null)
	if not pv is Dictionary or pv.is_empty():
		return {}
	var lv: Array = []
	var bio: Array = []
	for i in LEVELS:
		lv.append({})
		bio.append({})
	var used := {}
	var rect := Rect2()
	var first := true
	var tiles: Dictionary = pv.get("t", {})
	for k in tiles:
		var u := _unkey(str(k))
		if u.is_empty():
			continue
		var L: int = u[0]
		var c: Vector2i = u[1]
		var t: Dictionary = tiles[k]
		var vals := PackedFloat32Array([0, 0, 0, 0, 0, 0, 0])
		var any := false
		for i in FIELDS.size():
			if t.has(FIELDS[i]):
				vals[i] = float(t[FIELDS[i]]) / Q
				any = true
		if any:
			lv[L][c] = vals
		if t.has("b"):
			bio[L][c] = str(t.b)
		used[L] = true
		var S := float(tile_size(L))
		var r := Rect2(Vector2(c) * S, Vector2(S, S)).grow(S)
		rect = r if first else rect.merge(r)
		first = false
	var levels: Array = used.keys()
	levels.sort()
	var jit := FastNoiseLite.new()
	jit.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	jit.seed = hash([sd, "paint jitter"]) & 0x7fffffff
	jit.frequency = 0.035
	jit.fractal_type = FastNoiseLite.FRACTAL_FBM
	jit.fractal_octaves = 2
	var towns := {}
	var town_at := {}
	if int(pv.get("pk", 0)) == pin_key(sp, sd):
		var tv: Dictionary = pv.get("towns", {})
		for k in tv:
			var ab := str(k).split(",")
			var rec: Array = tv[k]
			var pin := {"t": Vector2i(int(rec[0]), int(rec[1])), "people": str(rec[2]), "size": str(rec[3]), "land": str(rec[4])}
			towns[Vector2i(int(ab[0]), int(ab[1]))] = pin
			town_at[pin.t] = pin
	var ok := {}
	for x in pv.get("ok", []):
		var ab2 := str(x).split(",")
		if ab2.size() == 2:
			ok[Vector2i(int(ab2[0]), int(ab2[1]))] = true
	return {"lv": lv, "bio": bio, "levels": levels, "rect": rect, "ox": ox, "oy": oy, "W": W, "wrap": wraps, "jit": jit,
		"towns": towns, "town_at": town_at, "ok": ok, "has_tiles": not levels.is_empty(),
		"places": PlacePaint.build(pv.get("places", {}), ox, oy, W, wraps)}

## The paint that applies in stream st ({} when none, or below the surface).
static func _pd(st: Dictionary) -> Dictionary:
	var kk := WorldSpec.k(st)
	if kk.is_empty():
		return kk
	var pd: Dictionary = kk.get("paint", {})
	if pd.is_empty() or Realms.is_under(str(st.get("realm", ""))):
		return {}
	return pd

static func _q(pd: Dictionary, p: Vector2) -> Vector2:
	var q := Vector2(p.x - float(pd.ox), p.y - float(pd.oy))
	if pd.wrap:
		q.x = fposmod(q.x, float(pd.W))
	return q

# ================================================================ reading the paint (the generator calls these)

## The paint of the realm stream st is in ({} on the surface, or when that realm has none): armory chat 22.
static func _ld(st: Dictionary) -> Dictionary:
	var realm := str(st.get("realm", ""))
	if realm == "":
		return {}
	return WorldSpec.layer_paint(st, realm)

## Painted field `f` (FIELDS index) at world point p, summed over the levels, read between tile middles: the
## surface's paint (mirrored in the Feywild) plus the paint of the realm the stream is in (armory chat 22).
static func field(st: Dictionary, p: Vector2, f: int) -> float:
	return _field_in(_pd(st), p, f) + _field_in(_ld(st), p, f)

## The realm layer's own field `f` at world point p (none on the surface).
static func layer_field(st: Dictionary, p: Vector2, f: int) -> float:
	return _field_in(_ld(st), p, f)

static func _field_in(pd: Dictionary, p: Vector2, f: int) -> float:
	if pd.is_empty() or not pd.has_tiles:
		return 0.0
	var q := _q(pd, p)
	if not (pd.rect as Rect2).has_point(q):
		return 0.0
	var tot := 0.0
	for L in pd.levels:
		var tl: Dictionary = pd.lv[L]
		if tl.is_empty():
			continue
		var S := float(TILE << int(L))
		var u := q.x / S - 0.5
		var v := q.y / S - 0.5
		var x0 := floori(u)
		var y0 := floori(v)
		var fx := u - x0
		var fy := v - y0
		var a = tl.get(Vector2i(x0, y0))
		var b = tl.get(Vector2i(x0 + 1, y0))
		var c = tl.get(Vector2i(x0, y0 + 1))
		var d = tl.get(Vector2i(x0 + 1, y0 + 1))
		if a == null and b == null and c == null and d == null:
			continue
		var va: float = a[f] if a != null else 0.0
		var vb: float = b[f] if b != null else 0.0
		var vc: float = c[f] if c != null else 0.0
		var vd: float = d[f] if d != null else 0.0
		tot += lerpf(lerpf(va, vb, fx), lerpf(vc, vd, fx), fy)
	return tot

static func height(st: Dictionary, p: Vector2) -> float:
	return field(st, p, 0)

static func temp(st: Dictionary, p: Vector2) -> float:
	return field(st, p, 1)

static func moist(st: Dictionary, p: Vector2) -> float:
	return field(st, p, 2)

static func water(st: Dictionary, p: Vector2) -> float:
	return field(st, p, 3)

static func lake(st: Dictionary, p: Vector2) -> float:
	return field(st, p, 4)

## Danger levels painted on the surface at world point p (whole levels; the Feywild mirrors them).
static func danger(st: Dictionary, p: Vector2) -> int:
	return roundi(_field_in(_pd(st), p, 5))

## Danger levels painted on the realm layer the stream is in (armory chat 22).
static func layer_danger(st: Dictionary, p: Vector2) -> int:
	return roundi(_field_in(_ld(st), p, 5))

## Glow (below) or twilight (the Feywild) painted on the realm layer at world point p: -1 .. 1.
static func layer_glow(st: Dictionary, p: Vector2) -> float:
	return _field_in(_ld(st), p, 6)

## The biome painted at world point p ("" when none): the finest level with a biome there, read at a jittered point
## so a painted edge wanders instead of following the tiles.
static func biome(st: Dictionary, p: Vector2) -> String:
	var lb := _biome_in(_ld(st), p)   # (armory chat 22: a realm's own paint first: the Feywild painted over its mirror)
	if lb != "":
		return lb
	return _biome_in(_pd(st), p)

static func _biome_in(pd: Dictionary, p: Vector2) -> String:
	if pd.is_empty() or not pd.has_tiles:
		return ""
	var q := _q(pd, p)
	if not (pd.rect as Rect2).has_point(q):
		return ""
	var jit: FastNoiseLite = pd.jit
	for L in pd.levels:
		var bl: Dictionary = pd.bio[L]
		if bl.is_empty():
			continue
		var S := float(TILE << int(L))
		var sc := float(1 << int(L))
		var j := Vector2(jit.get_noise_2d(q.x / sc, q.y / sc), jit.get_noise_2d(q.x / sc + 517.0, q.y / sc - 311.0)) * S * 0.45
		var c := Vector2i(floori((q.x + j.x) / S), floori((q.y + j.y) / S))
		if bl.has(c):
			return bl[c]
	return ""

## The sea field at world point p with the paint worked in (`v`: the field before it).
static func sea(st: Dictionary, p: Vector2, v: float) -> float:
	var w := water(st, p)
	if w > 0.0:
		return lerpf(v, minf(v, Adventure.SEA_LEVEL - 0.3), clampf(w, 0.0, 1.0))
	if w < 0.0:
		return lerpf(v, maxf(v, Adventure.BEACH_TOP + 0.2), clampf(-w, 0.0, 1.0))
	return v

## What the paint adds to the lake field at world point p (a full lake brush lifts it far past a lake's line).
static func lake_add(st: Dictionary, p: Vector2) -> float:
	return lake(st, p) * 1.2

# ================================================================ towns kept where they stood (poll)

## Town `r` pinned in stream st: {"t", "people", "size", "land"}, or {}.
static func town_pin(st: Dictionary, r: Vector2i) -> Dictionary:
	if str(st.get("realm", "")) != "":
		return PlacePaint.town(st, r)   # (armory chat 22: a town the DM stamped in a realm)
	var stamped := PlacePaint.town(st, r)   # armory chat 21: a town the DM stamped (or a region kept free of towns)
	if not stamped.is_empty():
		return stamped
	var pd := _pd(st)
	if pd.is_empty():
		return {}
	return pd.towns.get(r, {})

## The pin of the town whose corner chunk is t, or {}.
static func town_pin_at(st: Dictionary, t: Vector2i) -> Dictionary:
	if str(st.get("realm", "")) != "":
		return PlacePaint.town_at(st, t)
	var stamped := PlacePaint.town_at(st, t)
	if not stamped.is_empty():
		return stamped
	var pd := _pd(st)
	if pd.is_empty():
		return {}
	return pd.town_at.get(t, {})

## Pin every town about world rect `area` of stream st (spec sp, seed sd) that isn't pinned yet: worked out as the
## world stands now (before a stroke changes it). Every region is looked at when the area is small; else only the
## towns in `known` (corner chunks, the ones the DM has seen).
static func pin_towns(sp: Dictionary, sd: int, st: Dictionary, area: Rect2, known: Array = []) -> int:
	var pv: Dictionary = sp.get("paint", {})
	var pk := pin_key(sp, sd)
	if int(pv.get("pk", 0)) != pk:
		pv.erase("towns")   # (pinned in another world: they no longer mean anything)
		pv.erase("ok")
	pv.pk = pk
	var towns: Dictionary = pv.get("towns", {})
	var R := float(WorldSpec.REGION_SQ)
	var big := area.grow(R)
	var r0 := Vector2i(floori(big.position.x / R), floori(big.position.y / R))
	var r1 := Vector2i(floori(big.end.x / R), floori(big.end.y / R))
	var cands: Array = []
	if (r1.x - r0.x + 1) * (r1.y - r0.y + 1) <= PIN_REGIONS:
		for ry in range(r0.y, r1.y + 1):
			for rx in range(r0.x, r1.x + 1):
				var rk := "%d,%d" % [rx, ry]
				if towns.has(rk):
					continue
				var t := Adventure.region_town(st, Vector2i(rx, ry))
				if t != Adventure.NO_TOWN:
					cands.append(t)
	for t in known:
		var tc: Vector2i = t
		if big.has_point(Vector2(tc * MapStream.CHUNK)) and not cands.has(tc):
			cands.append(tc)
	var n := 0
	for t in cands:
		if t == Adventure.first_town(st) or not PlacePaint.town_at(st, t).is_empty():
			continue   # (the first town never moves: it isn't placed by its region; a stamped town is the DM's already)
		var rr := Adventure._region_of(t)
		var rk2 := "%d,%d" % [rr.x, rr.y]
		if towns.has(rk2) or Adventure.region_town(st, rr) != t:
			continue
		towns[rk2] = [t.x, t.y, Adventure.town_people(st, t), Adventure.town_size(st, t), Adventure.land_terrain(st, t)]
		n += 1
	if not towns.is_empty():
		pv.towns = towns
	sp.paint = pv
	return n

## Drop the pins of towns no paint reaches any more (back to generated round them: they are what the generator
## makes again) and the waved-away warnings that went with them.
static func unpin_clear(sp: Dictionary) -> void:
	var pv: Dictionary = sp.get("paint", {})
	var towns: Dictionary = pv.get("towns", {})
	if towns.is_empty():
		return
	var o := Vector2(sp.get("origin", [0, 0])[0], sp.get("origin", [0, 0])[1]) if sp.get("origin", null) is Array else Vector2.ZERO
	var rects: Array = []
	for k in pv.get("t", {}):
		var u := _unkey(str(k))
		var S := float(tile_size(u[0]))
		rects.append(Rect2(Vector2(u[1]) * S, Vector2(S, S)).grow(S + WorldSpec.REGION_SQ * 2.0))
	for k in towns.keys():
		var rec: Array = towns[k]
		var q := Vector2(rec[0], rec[1]) * MapStream.CHUNK + Vector2.ONE * MapStream.CHUNK - o
		if not rects.any(func(r): return (r as Rect2).has_point(q)):
			towns.erase(k)
			if pv.has("ok"):
				pv.ok.erase("%d,%d" % [int(rec[0]), int(rec[1])])
	if towns.is_empty():
		pv.erase("towns")
		pv.erase("pk")
	if pv.get("ok", []).is_empty():
		pv.erase("ok")

# ================================================================ warnings: towns and roads paint no longer suits

## What paint has done to the towns it pinned and their roads: [{"kind": "town"/"road", "t": corner, "b": other
## town (roads), "name", "why", "serious", "at": world point}], serious ones first.
static func flags(st: Dictionary) -> Array:
	var out: Array = []
	var pd := _pd(st)
	if pd.is_empty() or (pd.towns as Dictionary).is_empty():
		return out
	var C := MapStream.CHUNK
	var seen_roads := {}
	var pins: Array = pd.towns.values()
	pins.sort_custom(func(a, b): return Adventure._vless(a.t, b.t))
	for pin in pins:
		var t: Vector2i = pin.t
		if Adventure.region_town(st, Adventure._region_of(t)) != t:
			continue
		var nm := Adventure.town_name(st, t)
		var mid := Vector2(t * C) + Vector2.ONE * C
		var waved: bool = pd.ok.has(t)
		var why := ""
		var serious := false
		# (Only what the paint did: a town the generator put by the sea is no news.)
		for d in [Vector2i(0, 0), Vector2i(2, 0), Vector2i(0, 2), Vector2i(2, 2), Vector2i(1, 1)]:
			var sp0 := Vector2((t + d) * C)
			if water(st, sp0) > 0.05 and Adventure.sea_value(st, sp0) < Adventure.BEACH_TOP:
				why = "The sea now covers the ground under %s." % nm
				serious = true
				break
		if why == "":
			var n: Array = Adventure._noises(Adventure._lseed(st))
			if lake(st, mid) > 0.05 and n[3].get_noise_2d(mid.x, mid.y) + WorldSpec.lake_add(st, mid) > 0.46:
				why = "A lake now lies under %s." % nm
				serious = true
		if why == "":
			var now := Adventure.land_terrain(st, t)
			var was := str(pin.land)
			if now != was:
				if now in ["mountain", "cave"] and not was in ["mountain", "cave"]:
					why = "%s now stands in the mountains." % nm
					serious = true
				else:
					why = "The land round %s is now %s (it was %s)." % [nm, _land_word(now), _land_word(was)]
		if why != "" and not waved:
			out.append({"kind": "town", "t": t, "name": nm, "why": why, "serious": serious, "at": mid})
		# Its roads.
		if Adventure.roads_on(st):
			for b in Adventure.town_links(st, t):
				var e := Adventure._edge(st, t, b)
				if seen_roads.has(e.key):
					continue
				seen_roads[e.key] = true
				var bm0 := Vector2(b * C) + Vector2.ONE * C
				if not _wet_band(st, mid, bm0):
					continue   # (no painted water anywhere the road could run: nothing to route again)
				var bn := Adventure.town_name(st, b)
				Adventure._edge_path(st, e)
				var rwhy := ""
				if (e.pts as PackedVector2Array).is_empty():
					rwhy = "No road can get from %s to %s now." % [nm, bn]
				else:
					for c in e.nodes:
						var cm := Vector2(c * C) + Vector2.ONE * (C * 0.5)
						if Adventure.road_cost(st, c) >= 40.0 and water(st, cm) > 0.05:
							rwhy = "The road from %s to %s now crosses open water." % [nm, bn]
							break
				if rwhy != "" and not waved:
					var bm := Vector2(b * C) + Vector2.ONE * C
					out.append({"kind": "road", "t": t, "b": b, "name": "%s – %s" % [nm, bn], "why": rwhy, "serious": true, "at": (mid + bm) * 0.5})
	out.sort_custom(func(a, b): return bool(a.serious) and not bool(b.serious))
	return out

## Whether painted water lies anywhere in the band a road from a to b may wander through (its line, and up to about
## four chunks either side).
static func _wet_band(st: Dictionary, a: Vector2, b: Vector2) -> bool:
	var n := maxi(2, ceili(a.distance_to(b) / 40.0))
	var side := (b - a).normalized().orthogonal()
	for i in n + 1:
		var p := a.lerp(b, float(i) / n)
		for off in [0.0, -40.0, 40.0, -80.0, 80.0]:
			if water(st, p + side * off) > 0.05:
				return true
	return false

static func _land_word(terrain: String) -> String:
	return str(MapGenerator.TERRAINS.get(terrain, Adventure.LAND_TERRAINS.get(terrain, {})).get("name", terrain)).to_lower()

## Wave away the warning of town t (it stays; the badge goes).
static func wave(sp: Dictionary, t: Vector2i) -> void:
	var pv: Dictionary = sp.get("paint", {})
	var ok: Array = pv.get("ok", [])
	var k := "%d,%d" % [t.x, t.y]
	if not k in ok:
		ok.append(k)
		ok.sort()
	pv.ok = ok
	sp.paint = pv

# ================================================================ strokes

## One stroke of a brush (press, drag, lift): it remembers what each tile it touched held before, for undo.
class Stroke:
	extends RefCounted
	var tool := ""
	var level := 0
	var radius := 100.0     # squares
	var soft := 0.5         # 0 hard edge .. 1 soft all the way in
	var strength := 1.0
	var opt := ""           # biome (Land) or water mode (Water)
	var layer := ""         # armory chat 22: the layer painted ("" the surface): only the surface pins towns
	var target := INF       # Flatten: the height where the stroke began
	var applied := {}       # tile key -> how much of the stroke it has had (additive tools: once per stroke)
	var old := {}           # tile key -> its tile before (null: there was none)
	var old_towns := {}
	var old_ok: Array = []
	var dabs := 0
	var last := Vector2(INF, INF)

## Start a stroke of `tool` on spec sp: opts {"radius" squares, "soft", "strength", "biome", "water", "level"}.
static func begin(sp: Dictionary, tool: String, opts := {}) -> Stroke:
	var s := Stroke.new()
	s.tool = tool
	s.radius = maxf(float(opts.get("radius", 120.0)), 5.0)
	s.soft = clampf(float(opts.get("soft", 0.5)), 0.0, 1.0)
	s.strength = clampf(float(opts.get("strength", 1.0)), 0.05, 1.0)
	s.level = clampi(int(opts.get("level", level_for(s.radius, 1.0))), 0, LEVELS - 1)
	s.opt = str(opts.get("biome", "forest")) if tool == "biome" else (str(opts.get("water", "sea")) if tool == "water" else "")
	s.layer = str(opts.get("layer", ""))
	var pv: Dictionary = sp.get("paint", {})
	s.old_towns = (pv.get("towns", {}) as Dictionary).duplicate(true)
	s.old_ok = (pv.get("ok", []) as Array).duplicate()
	return s

## How much of a stroke reaches d squares from its middle (1 inside, falling to 0 at the rim; soft = how far in
## the fall begins).
static func falloff(d: float, radius: float, soft: float) -> float:
	if d >= radius:
		return 0.0
	var inner := radius * (1.0 - soft)
	if d <= inner:
		return 1.0
	var x := (d - inner) / maxf(radius - inner, 0.001)
	return 1.0 - x * x * (3.0 - 2.0 * x)

static func _hash01(k: String) -> float:
	return float(absi(hash([k, "paint dither"])) % 10007) / 10007.0

## One dab of stroke s at planet-local cell q (the view's frame) on spec sp. `st`: a stream of the spec as it stands
## (WorldSpec.probe_stream), for Smooth and Flatten, which read the ground, and for pinning towns; `sd` its seed;
## `known`: town corner chunks the DM has seen. Returns how many tiles changed.
static func dab(s: Stroke, sp: Dictionary, sd: int, st: Dictionary, q: Vector2, known: Array = []) -> int:
	var pv: Dictionary = sp.get("paint", {})
	sp.paint = pv
	var tiles: Dictionary = pv.get("t", {})
	var o := Vector2(sp.get("origin", [0, 0])[0], sp.get("origin", [0, 0])[1]) if sp.get("origin", null) is Array else Vector2.ZERO
	# Towns about the dab, as they stand before it (poll: they stay put).
	if s.tool != "erase" and s.layer == "":
		pin_towns(sp, sd, st, Rect2(q + o - Vector2.ONE * s.radius, Vector2.ONE * s.radius * 2.0), known)
		pv = sp.paint
	s.dabs += 1
	s.last = q
	var changed := 0
	if s.tool == "erase":
		for k in tiles.keys():
			var u := _unkey(str(k))
			var TS := float(tile_size(u[0]))
			var f := falloff((Vector2(u[1]) * TS + Vector2.ONE * TS * 0.5).distance_to(q), s.radius + TS * 0.5, s.soft)
			if f <= 0.0:
				continue
			var cut := f * s.strength
			_remember(s, tiles, str(k))
			var t: Dictionary = tiles[k]
			if cut >= 0.5:
				t.erase("b")
			for fl in FIELDS:
				if t.has(fl):
					var nv := int(round(float(t[fl]) * (1.0 - cut)))
					if absi(nv) < 5 or cut >= 0.97:
						t.erase(fl)
					else:
						t[fl] = nv
			if t.is_empty():
				tiles.erase(k)
			changed += 1
		pv.t = tiles
		if tiles.is_empty():
			pv.erase("t")
		unpin_clear(sp)
		if pv.is_empty():
			sp.erase("paint")
		return changed
	var L := s.level
	var S := float(tile_size(L))
	var c0 := Vector2i(floori((q.x - s.radius) / S), floori((q.y - s.radius) / S))
	var c1 := Vector2i(floori((q.x + s.radius) / S), floori((q.y + s.radius) / S))
	var smooth_target := {}
	if s.tool in ["smooth", "flatten"]:
		if s.tool == "flatten" and s.target == INF:
			s.target = Adventure.height_value(st, q + o)
		for cy in range(c0.y, c1.y + 1):
			for cx in range(c0.x, c1.x + 1):
				var mid := Vector2(cx, cy) * S + Vector2.ONE * S * 0.5
				if mid.distance_to(q) >= s.radius:
					continue
				var here := Adventure.height_value(st, mid + o)
				var want := s.target
				if s.tool == "smooth":
					# The mean of the ground round it, out to a quarter of the brush (bumps go, a steady slope stays).
					var sum := here
					var kd := maxf(S, s.radius * 0.25)
					for d in [Vector2(kd, 0), Vector2(-kd, 0), Vector2(0, kd), Vector2(0, -kd), Vector2(kd, kd) * 0.7, Vector2(-kd, kd) * 0.7, Vector2(kd, -kd) * 0.7, Vector2(-kd, -kd) * 0.7]:
						sum += Adventure.height_value(st, mid + o + d)
					want = sum / 9.0
				smooth_target[Vector2i(cx, cy)] = want - here
	for cy in range(c0.y, c1.y + 1):
		for cx in range(c0.x, c1.x + 1):
			var c := Vector2i(cx, cy)
			var mid := Vector2(c) * S + Vector2.ONE * S * 0.5
			var f := falloff(mid.distance_to(q), s.radius, s.soft)
			if f <= 0.0:
				continue
			var k := _key(L, c)
			var amt := f * s.strength
			match s.tool:
				"biome":
					if f < _hash01(k) * 0.98 + 0.01:
						continue   # (a soft rim dithers tile by tile)
					if str(tiles.get(k, {}).get("b", "")) == s.opt:
						continue
					_remember(s, tiles, k)
					_tile(tiles, k).b = s.opt
				"water":
					_remember(s, tiles, k)
					var t := _tile(tiles, k)
					match s.opt:
						"sea":
							_toward(t, "w", 1.0, amt)
							_toward(t, "l", 0.0, amt)
						"lake":
							_toward(t, "l", 1.0, amt)
							if float(t.get("w", 0)) > 0.0:
								_toward(t, "w", -0.3, amt)
						_:
							_toward(t, "w", -1.0, amt)
							_toward(t, "l", -1.0, amt)
				"smooth", "flatten":
					if not smooth_target.has(c):
						continue
					# (Read from the ground as it was when the stroke began, so once per tile per stroke, too.)
					var had2 := float(s.applied.get(k, 0.0))
					if amt <= had2:
						continue
					s.applied[k] = amt
					_remember(s, tiles, k)
					var t2 := _tile(tiles, k)
					var dv: float = float(smooth_target[c]) * (amt - had2) * (0.7 if s.tool == "smooth" else 0.9)
					_set_field(t2, "h", float(t2.get("h", 0)) / Q + dv)
				_:
					if not STEP.has(s.tool):
						continue
					# Additive: a stroke gives each tile its share once, however many dabs pass over it.
					var had := float(s.applied.get(k, 0.0))
					if amt <= had:
						continue
					s.applied[k] = amt
					_remember(s, tiles, k)
					var t3 := _tile(tiles, k)
					var fl: String = STEP[s.tool][0]
					_set_field(t3, fl, float(t3.get(fl, 0)) / Q + float(STEP[s.tool][1]) * (amt - had))
			if tiles.has(k) and (tiles[k] as Dictionary).is_empty():
				tiles.erase(k)
			changed += 1
	pv.t = tiles
	if tiles.is_empty():
		pv.erase("t")
	if pv.is_empty():
		sp.erase("paint")
	return changed

static func _tile(tiles: Dictionary, k: String) -> Dictionary:
	if not tiles.has(k):
		tiles[k] = {}
	return tiles[k]

static func _remember(s: Stroke, tiles: Dictionary, k: String) -> void:
	if not s.old.has(k):
		s.old[k] = (tiles[k] as Dictionary).duplicate() if tiles.has(k) else null

static func _set_field(t: Dictionary, f: String, v: float) -> void:
	var lim := float(LIMIT[f])
	var x := int(round(clampf(v, -lim, lim) * Q))
	if x == 0:
		t.erase(f)
	else:
		t[f] = x

static func _toward(t: Dictionary, f: String, goal: float, amt: float) -> void:
	var cur := float(t.get(f, 0)) / Q
	_set_field(t, f, lerpf(cur, goal, clampf(amt, 0.0, 1.0)))

## Dabs from the stroke's last dab to q, spaced a third of the brush apart (a fast drag leaves no gaps).
static func drag(s: Stroke, sp: Dictionary, sd: int, st: Dictionary, q: Vector2, known: Array = []) -> int:
	if s.last.x == INF:
		return dab(s, sp, sd, st, q, known)
	var gap := maxf(s.radius * 0.3, 2.0)
	var dist := s.last.distance_to(q)
	if dist < gap:
		return 0
	var n := 0
	var steps := ceili(dist / gap)
	var from := s.last
	for i in range(1, steps + 1):
		n += dab(s, sp, sd, st, from.lerp(q, float(i) / steps), known)
	return n

## The stroke's undo record: {"old": {key: tile or null}, "new": {...}, "towns": [before, after], "ok": [before,
## after]}; {} when it changed nothing.
static func finish(s: Stroke, sp: Dictionary) -> Dictionary:
	var pv: Dictionary = sp.get("paint", {})
	var tiles: Dictionary = pv.get("t", {})
	var nw := {}
	var changed := false
	for k in s.old:
		nw[k] = (tiles[k] as Dictionary).duplicate() if tiles.has(k) else null
		if (nw[k] == null) != (s.old[k] == null) or (nw[k] != null and nw[k] != s.old[k]):
			changed = true
	var towns_now: Dictionary = (pv.get("towns", {}) as Dictionary).duplicate(true)
	var ok_now: Array = (pv.get("ok", []) as Array).duplicate()
	if not changed and towns_now == s.old_towns and ok_now == s.old_ok:
		return {}
	var rec := {"tool": s.tool, "old": s.old.duplicate(true), "new": nw, "towns": [s.old_towns.duplicate(true), towns_now], "ok": [s.old_ok.duplicate(), ok_now],
		"pk": [int(pv.get("pk", 0)), int(pv.get("pk", 0))]}
	if s.layer != "":
		rec.layer = s.layer
	return rec

## Put one side of an undo record (`which` "old" or "new") back into spec sp.
static func put(rec: Dictionary, sp: Dictionary, which: String) -> void:
	var side := 0 if which == "old" else 1
	var pv: Dictionary = sp.get("paint", {})
	var tiles: Dictionary = pv.get("t", {})
	var src: Dictionary = rec[which]
	for k in src:
		if src[k] == null:
			tiles.erase(k)
		else:
			tiles[k] = (src[k] as Dictionary).duplicate()
	pv.t = tiles
	if tiles.is_empty():
		pv.erase("t")
	var towns: Dictionary = rec.towns[side]
	if towns.is_empty():
		pv.erase("towns")
		pv.erase("pk")
	else:
		pv.towns = towns.duplicate(true)
		pv.pk = int(rec.get("pk", [0, 0])[side])
	var ok: Array = rec.ok[side]
	if ok.is_empty():
		pv.erase("ok")
	else:
		pv.ok = ok.duplicate()
	if rec.has("places"):
		# (Armory chat 21: the placed things; a brush stroke's record leaves them alone.)
		var pl: Dictionary = rec.places[side]
		if pl.is_empty():
			pv.erase("places")
			pv.erase("pn")
		else:
			pv.places = pl.duplicate(true)
			pv.pn = int(rec.get("pn", [0, 0])[side])
	if pv.is_empty():
		sp.erase("paint")
	else:
		sp.paint = pv

## Put one side of an undo record back into spec sp, on the layer it was made on (rec.layer; armory chat 22).
static func put_in(rec: Dictionary, sp: Dictionary, which: String) -> void:
	if str(rec.get("tool", "")) == "detail":
		DetailPaint.put(rec, sp, which)   # (armory chat 23: square-level edits)
		return
	var lay := str(rec.get("layer", ""))
	var h := layer_sp(sp, lay)
	put(rec, h, which)
	layer_back(sp, lay, h)

## A stand-in spec for painting realm layer `layer` of spec sp ({"paint": the layer's paint, "origin"}): strokes, undo
## records and PlacePaint's edits work on it as on the surface's spec; layer_back puts what it holds back into sp.
## The surface ("") is sp itself.
static func layer_sp(sp: Dictionary, layer: String) -> Dictionary:
	if layer == "":
		return sp
	var h := {"layer": layer}
	if sp.has("origin"):
		h.origin = sp.origin
	var rv = sp.get("realm", null)
	var lv = rv.get(layer, null) if rv is Dictionary else null
	if lv is Dictionary and lv.get("paint", null) is Dictionary:
		h.paint = lv.paint
	return h

static func layer_back(sp: Dictionary, layer: String, h: Dictionary) -> void:
	if layer == "":
		return
	var rv: Dictionary = sp.get("realm", {}) if sp.get("realm", null) is Dictionary else {}
	var lv: Dictionary = rv.get(layer, {}) if rv.get(layer, null) is Dictionary else {}
	if h.get("paint", null) is Dictionary and not (h.paint as Dictionary).is_empty():
		lv.paint = h.paint
	else:
		lv.erase("paint")
	if lv.is_empty():
		rv.erase(layer)
	else:
		rv[layer] = lv
	if rv.is_empty():
		sp.erase("realm")
	else:
		sp.realm = rv

## Undo and redo for every stroke (and every other change to the paint: a waved-away warning, clearing it all).
class History:
	extends RefCounted
	const MAX := 200
	var done: Array = []
	var undone: Array = []

	func push(rec: Dictionary) -> void:
		if rec.is_empty():
			return
		done.append(rec)
		if done.size() > MAX:
			done.pop_front()
		undone.clear()

	func can_undo() -> bool:
		return not done.is_empty()

	func can_redo() -> bool:
		return not undone.is_empty()

	func undo(sp: Dictionary) -> bool:
		if done.is_empty():
			return false
		var rec: Dictionary = done.pop_back()
		LandPaint.put_in(rec, sp, "old")
		undone.append(rec)
		return true

	func redo(sp: Dictionary) -> bool:
		if undone.is_empty():
			return false
		var rec: Dictionary = undone.pop_back()
		LandPaint.put_in(rec, sp, "new")
		done.append(rec)
		return true

	func clear() -> void:
		done.clear()
		undone.clear()

## An undo record that turns the paint of spec sp into `after` (a whole-paint change: clear all, wave a warning).
static func whole(sp: Dictionary, after: Dictionary) -> Dictionary:
	var before: Dictionary = (sp.get("paint", {}) as Dictionary).duplicate(true)
	var bt: Dictionary = before.get("t", {})
	var at: Dictionary = after.get("t", {})
	var old := {}
	var nw := {}
	for k in bt:
		old[k] = bt[k]
		nw[k] = at.get(k, null)
	for k in at:
		if not old.has(k):
			old[k] = null
			nw[k] = at[k]
	return {"tool": "whole", "old": old, "new": nw, "towns": [before.get("towns", {}), after.get("towns", {}).duplicate(true)],
		"ok": [before.get("ok", []), after.get("ok", []).duplicate()], "pk": [int(before.get("pk", 0)), int(after.get("pk", 0))],
		"places": [before.get("places", {}), after.get("places", {}).duplicate(true)], "pn": [int(before.get("pn", 0)), int(after.get("pn", 0))]}

## The painted tiles inside planet-local rect `area`, for drawing: [[Rect2 planet cells, tile]] (at most `cap`).
static func tiles_in(sp: Dictionary, area: Rect2, cap := 4000) -> Array:
	var out: Array = []
	var tiles: Dictionary = sp.get("paint", {}).get("t", {}) if sp.get("paint", null) is Dictionary else {}
	for k in tiles:
		var u := _unkey(str(k))
		var S := float(tile_size(u[0]))
		var r := Rect2(Vector2(u[1]) * S, Vector2(S, S))
		if r.intersects(area):
			out.append([r, tiles[k]])
			if out.size() >= cap:
				break
	return out
