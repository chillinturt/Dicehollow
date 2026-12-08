class_name Feywild
extends RefCounted
## The Feywild (Adventure world generation 10): a realm beside the surface rather than below it (Realms.INFO
## "feywild", kind "fey"). It lies square for square over the world: the same biomes, seas, lakes, rivers, hills,
## woods and cave openings (Adventure._lseed), but brighter and wilder (dress), with towns, roads, region names,
## lairs, minor sites and danger of its own. MapStream.chunk builds it like the surface; this file holds what is
## the Feywild's alone.
##
## - Crossings (crossings_from), both ends on one square: fairy rings in the wild ("f:rx,ry", about one surface
##   region in RING_CHANCE), a ring at the foot of every giant-tree landmark (the old groves, "g:rx,ry"), and a
##   moon-gate in the middle of every surface elf town ("m:rx,ry") that opens into an eladrin court standing on the
##   same ground (court_under). Found within Realms.SEE_CROSSING squares, shown on the 🌍 Map, 💬 to cross.
## - Danger: the surface's at the same spot, plus DANGER_UP (poll 5; Adventure.danger_world).
## - Light: day and night as above, but some regions lie in endless twilight (twilight_at; poll 7): daylight there
##   is dim, and glowing flowers light patches of it (dress).
## - Time (poll 1, DMG p.50): leaving after a day or more, each character makes a DC 10 Wisdom save; if any fails,
##   d20 on the time warp table: days become minutes, hours, nothing changes, or days become years (warp).
##   The table switch state.fey_warp (on by default) turns it off.
## - Courts (poll 4): every eladrin court belongs to a season, fixed by the seed (court_season). Its herald gives
##   court quests that pay a DMG supernatural charm of its season (Quests; one charm per court at a time), and
##   the court of the season now in the calendar is in high favour (its shops 10% cheaper, its quests pay gold too).
## - Unicorn domains (poll 8, Sites "unicorn"): a sanctuary with the Monster Manual's regional effects while its
##   unicorn lives (domain_at): nonmagical open flames go out, its natives hide with advantage, healing between good
##   creatures is maximised, and curses on good creatures are suppressed. Sometimes poachers or a hag's servants
##   are attacking it; drive them off for its blessing. Killing it angers the courts (ANGER_DAYS).
## - Hag markets (poll 2, Sites "hag_market"): a lone crooked stall whose three wares sell for gold or an odd price.
## - Armory chat 22 (World Painter V): the world spec's Feywild dials (WorldSpec.RDIALS.feywild) move its danger over
##   the world's (up), how much lies in twilight, how many fairy rings open, how often unicorns and hags keep their
##   glades and stalls, and which seasons the courts keep; the Feywild's own paint (LandPaint on the layer) paints its
##   lands over the mirror, twilight and daylight, and danger; a court seat the DM placed keeps its season (PlacePaint).

const GEN := 10
const CHUNK := 20
const DANGER_UP := 1
const RING_CHANCE := 0.3        # a surface region with a fairy ring in its wilds
const TWILIGHT := 0.22          # the twilight field above this: a region in endless twilight
const G_FEY := 31               # MapGenerator.G_FEY: fey meadow, bright grass and flowers (walls: a flowering thorn hedge)
const G_TWILIGHT := 32          # MapGenerator.G_TWILIGHT: dusky blue moss (walls: shadowed thorn)
const MAX_GLOW := 3             # glowing flowers per chunk in a twilight region
const DOMAIN := 12              # squares from a unicorn's glade: its domain
const ANGER_DAYS := 48          # the courts' anger at a slain unicorn: a fey year (four 12-day seasons)
const WARP_DC := 10
const CROSS_ROUNDS := 10        # a step through a ring: a minute
const FAVOUR_OFF := 10          # the favoured court's shops: % off
const SEASONS := ["spring", "summer", "autumn", "winter"]
## The four courts: their name, colours, the charm their quests pay (items_magic.json), and a line for the log.
const COURTS := {
	"spring": {"name": "the Court of Spring", "short": "Spring", "colour": "#9be37a", "charm": "charm_animal_conjuring",
		"blurb": "a court of blossom and birdsong, where everything is beginning"},
	"summer": {"name": "the Court of Summer", "short": "Summer", "colour": "#ffcc4d", "charm": "charm_heroism",
		"blurb": "a court of long golden days, feasting and bold deeds"},
	"autumn": {"name": "the Court of Autumn", "short": "Autumn", "colour": "#e0873a", "charm": "charm_restoration",
		"blurb": "a court of russet leaves and gentle melancholy, where wounds are mended before the cold"},
	"winter": {"name": "the Court of Winter", "short": "Winter", "colour": "#a8d8ff", "charm": "charm_darkvision",
		"blurb": "a court of frost and starlight, cold and courteous and very old"},
}
## The fey look of each surface biome, for the log.
const LANDS := {"forest": "wild fey forest", "taiga": "star-frosted pines", "tundra": "glittering snowfield", "frozen_marsh": "ice-bloom marsh",
	"swamp": "glowing fen", "badlands": "singing red badlands", "mountain": "crystal-crowned mountains", "tarns": "mirror tarns",
	"graveyard": "weeping barrows", "cave": "glimmering caves"}
## What stalks unicorns: poachers after its horn, or a hag's servants.
const POACHERS := ["poacher", "poacher_captain", "scout", "bandit", "thug"]
const HAG_KIN := ["green_hag", "night_hag", "redcap", "quickling", "twig_blight", "awakened_shrub", "awakened_tree"]
const UNICORN_NAMES := ["Silvermane", "Moonhoof", "Dawnstar", "Hollyhorn", "Whitethorn", "Starbright", "Dewmist", "Lirien"]
const HAG_NAMES := ["Granny Nettlewick", "Auntie Bramblecrone", "Old Mother Thistledown", "Grandmother Mossbone", "Widow Gloamwort", "Nanny Toadflax"]

static var _cross_cache := {}
static var _twi_cache := {}

static func on(st: Dictionary) -> bool:
	return bool(st.get("adv", false)) and Adventure.gen(st) >= GEN

## How much deadlier the Feywild is than the world at the same spot: DANGER_UP, or the world spec's dial.
static func up(st: Dictionary) -> int:
	return int(WorldSpec.rdial(st, "feywild", "up")) if WorldSpec.on(st) else DANGER_UP

static func is_fey_key(k: String) -> bool:
	return k.begins_with("f:") or k.begins_with("g:") or k.begins_with("m:")

# ================================================================ crossings

## The fey crossings of region r (the same at both ends): [{"key", "cell" (world), "upper": "", "lower": "feywild",
## "name", "kind": "ring" | "gate"}]. Worked out on the surface's ground, and kept clear of the Feywild's towns,
## lairs and sites too.
static func crossings_from(st: Dictionary, r: Vector2i) -> Array:
	if not on(st):
		return []
	# Armory chat 18: a world spec can shut the Feywild away; no crossing by a finite world's edge either.
	if not WorldSpec.feywild_on(st) or WorldSpec.quiet_region(st, r):
		return []
	var key := hash(Realms._world_key(st) + ["fey", r])
	if _cross_cache.has(key):
		return _cross_cache[key]
	var out: Array = []
	var sv := Realms.view(st, "")
	var fv := Realms.view(st, "feywild")
	var R := Adventure.REGION
	# A moon-gate in a surface elf town's middle.
	var et := elf_town(sv, r)
	if et != Adventure.NO_TOWN:
		out.append({"key": "m:%d,%d" % [r.x, r.y], "cell": et * CHUNK + Vector2i(19, 19), "upper": "", "lower": "feywild", "name": "Moon-gate", "kind": "gate"})
	# A ring at the foot of an old grove (a giant-tree landmark).
	var lm: Dictionary = Landmarks.in_cell(sv, Landmarks.cell_of_region(r))
	if not lm.is_empty() and str(lm.kind) == "giant_tree" and Adventure._vec(lm.region) == r:
		# Just outside the grove, on whichever side keeps it in its own region (south first).
		var rect: Rect2i = lm.rect
		var mid := rect.get_center()
		for cell in [Vector2i(mid.x, rect.end.y + 3), Vector2i(mid.x, rect.position.y - 4), Vector2i(rect.end.x + 3, mid.y), Vector2i(rect.position.x - 4, mid.y)]:
			var gck := Adventure._chunk_of(Vector2(cell))
			if Adventure._region_of(gck) != r:
				continue
			if _fey_free(fv, gck) and Adventure.town_of(sv, gck) == Adventure.NO_TOWN and Lairs.at_chunk(sv, gck).is_empty():
				out.append({"key": "g:%d,%d" % [r.x, r.y], "cell": cell, "upper": "", "lower": "feywild", "name": "The old grove's ring", "kind": "ring"})
				break
			if not lm.has("painted"):
				break   # (armory chat 21: a grove the DM placed tries every side for its ring)
	# A fairy ring out in the wilds.
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("feyring|%d|%d|%d" % [int(st.get("set", {}).get("seed", 0)), r.x, r.y])
	for i in 3:
		rng.randi()
	var home_r := Adventure._region_of(Adventure._chunk_of(Adventure._home(sv)))
	# Armory chat 21: a fairy ring the DM placed (World Painter) is the region's one.
	var pr := PlacePaint.gate(sv, r, "ring")
	if not pr.is_empty():
		out.append({"key": "f:%d,%d" % [r.x, r.y], "cell": PlacePaint.gate_cell(pr), "upper": "", "lower": "feywild", "name": "A fairy ring", "kind": "ring",
			"painted": str(pr.id)})
	elif r != home_r and rng.randf() < RING_CHANCE * (WorldSpec.rmult(st, "feywild", "rings") if WorldSpec.on(st) else 1.0):
		var downs: Dictionary = {}
		for x in Realms.crossings_from(sv, "", r):
			downs[Adventure._chunk_of(Vector2(x.cell))] = true
		var spots: Array = []
		for dy in R:
			for dx in R:
				var ck := r * R + Vector2i(dx, dy)
				if downs.has(ck) or not Realms._surface_free(sv, ck) or not _fey_free(fv, ck) or Sites._road_through(sv, ck):
					continue
				if Adventure.chunk_biome(sv, ck) in ["cave", "mountain"] or Adventure.WATER_TERRAINS.has(Adventure.chunk_terrain(sv, ck)):
					continue
				var w := Adventure.water_survey(sv, ck)
				if int(w.get("fresh", 0)) > 2 or int(w.get("sea", 0)) > 0 or int(w.get("sand", 0)) > 0:
					continue
				spots.append(ck)
		if not spots.is_empty():
			var pick: Vector2i = spots[rng.randi() % spots.size()]
			out.append({"key": "f:%d,%d" % [r.x, r.y], "cell": pick * CHUNK + Vector2i(rng.randi_range(7, 12), rng.randi_range(7, 12)), "upper": "", "lower": "feywild",
				"name": "A fairy ring", "kind": "ring"})
	if _cross_cache.size() > 8192:
		_cross_cache.clear()
	_cross_cache[key] = out
	return out

## Whether Feywild chunk ck (stream fv, in the Feywild) is clear for a crossing: no town, lair or minor site.
static func _fey_free(fv: Dictionary, ck: Vector2i) -> bool:
	if Adventure.town_of(fv, ck) != Adventure.NO_TOWN or not Lairs.at_chunk(fv, ck).is_empty():
		return false
	return Sites.at_chunk(fv, ck).is_empty()

## The surface elf town of region r (the first town too, when it is elven), or NO_TOWN. `sv` answers for the surface.
static func elf_town(sv: Dictionary, r: Vector2i) -> Vector2i:
	if not Adventure.peoples_on(sv):
		return Adventure.NO_TOWN
	var t := Adventure.region_town(sv, r)
	if t != Adventure.NO_TOWN and Adventure.town_people(sv, t) == "elf":
		return t
	var t0 := Adventure.first_town(sv)
	if Adventure._region_of(t0) == r and Adventure.town_people(sv, t0) == "elf":
		return t0
	return Adventure.NO_TOWN

## The eladrin court standing over a surface elf town in region r (its moon-gate's other end), or NO_TOWN.
static func court_under(st: Dictionary, r: Vector2i) -> Vector2i:
	if not on(st):
		return Adventure.NO_TOWN
	return elf_town(Realms.view(st, ""), r)

## The map-file object for fey crossing x at chunk cell p: a fairy ring or a moon-gate, read like a signpost.
static func crossing_object(x: Dictionary, p: Vector2i) -> Dictionary:
	var into := str(x.here) == "upper"
	var gate := str(x.get("kind", "")) == "gate"
	var k := "moon_gate" if gate else "fey_ring"
	var greet := ""
	if gate:
		greet = "A ring of pale stone stands in the town's heart, and within it the air shimmers like moonlight on water. Through it you glimpse a court of the Feywild, standing just where this town stands." if into \
			else "The moon-gate's silver ring hums softly. Through it lies the mortal town that shares this ground."
	elif into:
		greet = "A ring of pale mushrooms, perfectly round. The grass inside is greener than it should be, and you hear faint music that stops when you listen for it. Step in, and you will be in the Feywild."
	else:
		greet = "A fairy ring like the one you came through. Step in, and you will be back in the world."
	var nm := str(x.name) if into else ("The moon-gate home" if gate else "Ring back to the world")
	return {"k": k, "x": p.x, "y": p.y, "under": EngineBase.FLOOR, "name": nm, "greet": greet, "nid": "x%s:%s" % [str(x.key), k], "role": k,
		"cross": str(x.key), "to": "feywild" if into else "", "icon": "scroll", "color": "#c48ad8"}

## Mushrooms in a ring round crossing square p of chunk generator g.
static func ring_props(g, p: Vector2i) -> void:
	for i in 10:
		var a := TAU * i / 10.0
		var q := p + Vector2i(roundi(cos(a) * 2.0), roundi(sin(a) * 2.0))
		if g._in(q) and g._at(q) == EngineBase.FLOOR:
			g.prop("mushroom", q.x, q.y)
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var q := p + Vector2i(dx, dy)
			if g._in(q) and Vector2(dx, dy).length() <= 2.3 and not Sites._road_ground(g.gat(q)) and g.gat(q) != MapGenerator.G_DIRT:
				g.gset(q, G_FEY)

static func cross_label(o: Dictionary) -> String:
	if str(o.get("to", "")) == "feywild":
		return "Step through into the Feywild"
	return "Step back into the world"

static func _up_words(n: int) -> String:
	if n == 0:
		return "Danger is the same as the world's at the same spot."
	var words := ["", "one", "two", "three", "four", "five"]
	var w: String = words[absi(n)] if absi(n) < words.size() else str(absi(n))
	return "Danger is %s %s than the world's at the same spot." % [w, "higher" if n > 0 else "lower"]

static func cross_tip(eng: EngineBase, o: Dictionary) -> String:
	if str(o.get("to", "")) == "feywild":
		var warp := " Time runs strangely there: coming back after a day or more, each of you makes a DC %d Wisdom save, and if anyone fails, more (or less) time may have passed in the world." % WARP_DC \
			if warp_on(eng.s) else ""
		return "The whole party crosses into the Feywild: the same lands, brighter and wilder, with fey towns and courts of their own. %s%s" % [_up_words(up(eng.s.get("stream", {}))), warp]
	return "The whole party steps back into the world, onto the same ground."

## The log line for a fey crossing just come within sight of.
static func found_line(x: Dictionary) -> String:
	var into := str(x.here) == "upper"
	if str(x.get("kind", "")) == "gate":
		return "[color=#d8b8ff]🌙 A moon-gate stands in the heart of the town: through it lies an eladrin court of the Feywild. Walk up and press 💬 to cross.[/color]" if into \
			else "[color=#d8b8ff]🌙 The court's moon-gate leads back to the mortal town on this ground.[/color]"
	if into:
		return "[color=#d8b8ff]🍄 %s: a ring of pale mushrooms, and faint music. Walk up and press 💬 to step into the Feywild.[/color]" % str(x.name)
	return "[color=#d8b8ff]🍄 A fairy ring here leads back to the world.[/color]"

## The 🌍 Map's mark for fey crossing `k` found (both realms show it).
static func atlas_crossing(st: Dictionary, k: String) -> Array:
	var parts := k.split(":")
	if parts.size() != 2:
		return []
	var rr := parts[1].split(",")
	if rr.size() != 2:
		return []
	var me := Realms.realm_of(st)
	for x in crossings_from(st, Vector2i(int(rr[0]), int(rr[1]))):
		if str(x.key) == k:
			var gate := str(x.get("kind", "")) == "gate"
			return [{"name": ("🌙 " if gate else "🍄 ") + ("Feywild" if me == "" else "The world"), "kind": "crossing", "x": int(x.cell.x), "y": int(x.cell.y), "done": false,
				"down": me == "", "fey": true}]
	return []

# ================================================================ the land

## What to call Feywild land of biome b (twilight: in an endless dusk).
static func land_word(b: String, twilight := false) -> String:
	var w := str(LANDS.get(b, "wild fey country"))
	return ("twilit " + w) if twilight else w

## Whether region r of the Feywild lies in endless twilight (seeded; about a quarter of the regions). Armory chat 22:
## the twilight dial moves how many; twilight or daylight the DM painted on the Feywild decides it.
static func twilight_region(st: Dictionary, r: Vector2i) -> bool:
	var tshift := 0.0
	if WorldSpec.on(st):
		var pg := LandPaint.layer_glow(Realms.view(st, "feywild"), Vector2(r * Adventure.REGION * CHUNK) + Vector2.ONE * (Adventure.REGION * CHUNK * 0.5))
		if pg >= 0.3:
			return true
		if pg <= -0.3:
			return false
		tshift = WorldSpec.rshift(st, "feywild", "twilight") * 1.2
	var sd := int(st.get("set", {}).get("seed", 0))
	if not _twi_cache.has(sd):
		if _twi_cache.size() > 8:
			_twi_cache.clear()
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.seed = hash([sd, "fey twilight"]) & 0x7fffffff
		n.frequency = 0.35
		_twi_cache[sd] = n
	return (_twi_cache[sd] as FastNoiseLite).get_noise_2d(r.x + 0.5, r.y + 0.5) > TWILIGHT - tshift

static func twilight_at(st: Dictionary, wp: Vector2) -> bool:
	return Realms.fey(st) and twilight_region(st, Adventure._region_of(Adventure._chunk_of(wp)))

## Dress Feywild chunk g (chunk ck, of biome b, its outdoor ground already built): the meadows' own bright grass (or a
## twilight region's dusky moss) under it, flowers, brambles thick in the woods, and glowing flowers in the twilight.
## Returns lamp objects (map-file form) for the glowing flowers.
static func dress(g, st: Dictionary, ck: Vector2i, b: String, keep: Dictionary) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(st.get("set", {}).get("seed", 0)), ck.x, ck.y, "feydress"])
	for i in 3:
		rng.randi()
	var twi := twilight_region(st, Adventure._region_of(ck))
	var green := not b in ["tundra", "taiga", "frozen_marsh", "badlands", "mountain", "tarns", "cave"]
	var out: Array = []
	var used := {}
	for y in CHUNK:
		for x in CHUNK:
			var c := Vector2i(x, y)
			var i := y * CHUNK + x
			var v: int = g.cells[i]
			if green and g.ground[i] == MapGenerator.G_NONE:
				g.ground[i] = G_TWILIGHT if twi else G_FEY
			# (flowers on any natural ground, the badlands' and mountains' too; not on roads, paths or water)
			var gr: int = g.ground[i]
			if v != EngineBase.FLOOR or keep.has(c) or g.keep_clear.has(c) or not (gr in [MapGenerator.G_NONE, G_FEY, G_TWILIGHT] or (gr >= MapGenerator.G_BIOME and gr < MapGenerator.G_BIOME + 9)):
				continue
			var roll := rng.randf()
			if roll < 0.06:
				g.prop("flowers", x, y)
			elif roll < 0.1 and green:
				g._put(c, EngineBase.DIFFICULT)   # brambles and briars: the Feywild grows over everything
				g.prop("bush", x, y)
			elif twi and roll < 0.13 and out.size() < MAX_GLOW and not used.has(c):
				g.prop("glowflower", x, y)
				used[c] = true
				out.append({"k": "lamp", "x": x, "y": y, "under": EngineBase.FLOOR, "bright": 5, "dim": 15, "on_picture": true, "name": "Glowing flowers"})
	return out

# ================================================================ light and time

## The table switch for the DMG time warp (on unless the DM turned it off).
static func warp_on(s: Dictionary) -> bool:
	return bool(s.get("fey_warp", true))

## The light `want` (what the hour gives) where the party is: dim instead of daylight in a twilight region.
static func adjust_light(eng: EngineBase, want: String) -> String:
	var s: Dictionary = eng.s
	var st = s.get("stream", null)
	if not st is Dictionary or not Realms.fey(st) or not want in ["bright", "daylight"]:
		return want
	var c := Vector2i(int(s.get("w", 0)) / 2, int(s.get("h", 0)) / 2)
	var tot := Vector2.ZERO
	var n := 0
	for pc in eng.all_combatants():
		if str(pc.get("team", "")) == "party" and str(pc.get("kind", "")) == "pc" and pc.get("pos", null) is Vector2i:
			tot += Vector2(pc.pos)
			n += 1
	if n > 0:
		c = Vector2i((tot / n).round())
	return "dim" if twilight_at(st, Vector2(c.x + int(st.get("ox", 0)), c.y + int(st.get("oy", 0)))) else want

## Note the party's arrival in the Feywild (for the time warp).
static func entered(s: Dictionary) -> void:
	var st: Dictionary = s.stream
	st.fey_in = int(s.get("clock", 0))

## The DMG's Feywild time warp as the party leaves (after `spent` rounds there): saves, the table, and the world's
## clock set to the warped time. Returns log lines.
static func warp(eng: EngineBase, pcs: Array, spent: int, roll := -1) -> Array:
	var s: Dictionary = eng.s
	var out: Array = []
	var days := spent / GameCalendar.DAY
	if days < 1 or not warp_on(s) or pcs.is_empty():
		return out
	var failed: Array = []
	for c in pcs:
		if not eng.saving_throw(c, "wis", WARP_DC, {}, {"label": "Feywild time warp"}):
			failed.append(eng.nm(c))
	if failed.is_empty():
		out.append("[color=#d8b8ff]⏳ The Feywild's pull on time slides off every one of you: the days you spent there were days in the world too.[/color]")
		return out
	var d := roll if roll >= 1 else Dice.d(20)
	var start := int(s.get("clock", 0)) - spent
	var now := int(s.get("clock", 0))
	var what := ""
	if d <= 13:
		now = start + maxi(10, int(spent / float(GameCalendar.DAY) * 10.0))   # a day there, a minute here
		what = "Days became minutes: hardly any time has passed in the world since you left."
	elif d <= 17:
		now = start + maxi(600, int(spent / float(GameCalendar.DAY) * 600.0))   # a day there, an hour here
		what = "Days became hours: the world has barely moved on since you left."
	elif d <= 19:
		what = "No change: the days you spent there were days in the world too."
	else:
		now = start + int(spent / float(GameCalendar.DAY) * 365.0) * GameCalendar.DAY   # a day there, a year here
		what = "Days became years: %d years have passed in the world since you left!" % days
	s.clock = maxi(0, now)
	out.append("[color=#d8b8ff][b]⏳ Feywild time warp[/b] (%s failed the save; d20 = %d). %s[/color]" % [", ".join(failed), d, what])
	return out

# ================================================================ courts

## The season court `t` belongs to ("spring", "summer", "autumn" or "winter"), fixed by the seed.
static func court_season(st: Dictionary, t: Vector2i) -> String:
	var h := absi(hash([Adventure._seed(st), t.x, t.y, "court season"]))
	if not WorldSpec.on(st):
		return SEASONS[h % 4]
	# Armory chat 22: a court seat the DM placed keeps the season it was given; the courts dials weight the rest.
	var seat := PlacePaint.town_at(Realms.view(st, ""), t)
	if str(seat.get("court", "")) in SEASONS:
		return str(seat.court)
	var ws: Array = SEASONS.map(func(x): return float(WorldSpec.rdial(st, "feywild", x)))
	if ws.all(func(x): return is_equal_approx(x, 0.5)):
		return SEASONS[h % 4]
	var tot := 0.0
	for x in ws:
		tot += x
	if tot <= 0.0:
		return SEASONS[h % 4]
	var roll := float(h % 100003) / 100003.0 * tot
	for i in 4:
		roll -= ws[i]
		if roll < 0.0 and ws[i] > 0.0:
			return SEASONS[i]
	for i in range(3, -1, -1):
		if ws[i] > 0.0:
			return SEASONS[i]
	return SEASONS[h % 4]

static func court_name(st: Dictionary, t: Vector2i) -> String:
	return str(COURTS[court_season(st, t)].name)

## Whether court `t` is in high favour now (its season is the calendar's).
static func favoured(s: Dictionary, t: Vector2i) -> bool:
	var st = s.get("stream", null)
	if not st is Dictionary or GameCalendar.cal_of(s).is_empty():
		return false
	return SEASONS[GameCalendar.season(s)] == court_season(st, t)

## Whether the courts are still angry at the party for a slain unicorn.
static func courts_angry(s: Dictionary) -> bool:
	var st = s.get("stream", null)
	return st is Dictionary and int(st.get("fey_anger", -1)) > int(s.get("clock", 0))

## The charm item id a court's quests pay.
static func court_charm(st: Dictionary, t: Vector2i) -> String:
	return str(COURTS[court_season(st, t)].charm)

## The town-entry line for court t: its season, whether it is in high favour, and the courts' anger.
static func court_line(s: Dictionary, t: Vector2i) -> String:
	var st: Dictionary = s.stream
	if courts_angry(s):
		return "[color=#ff9c8f]This is %s, and it knows what you did to the unicorn: its shops ask double, and its herald has no work for you until the anger passes.[/color]" % court_name(st, t)
	var line := "This is %s. Its herald sets tasks for a %s." % [court_name(st, t), Inventory.display_name({"id": court_charm(st, t)})]
	if favoured(s, t):
		line += " It is the court's own season, and it is in high favour: %d%% off in its shops, and its herald pays gold besides." % FAVOUR_OFF
	return line

## The key an item from court t carries ("court": "court:x,y").
static func court_key(t: Vector2i) -> String:
	return "court:%d,%d" % [t.x, t.y]

## Whether someone in the party already carries a charm from court `court_key` with power left.
static func holds_charm(s: Dictionary, court_key: String) -> bool:
	if not s.get("combatants", null) is Dictionary:
		return false
	for c in s.combatants.values():
		if str(c.get("team", "")) != "party" or not c.get("inventory", null) is Array:
			continue
		for e in c.inventory:
			if str(e.get("court", "")) == court_key and int(e.get("charges", 1)) > 0:
				return true
	return false

# ================================================================ unicorn domains

## The unicorn domain (a Sites "unicorn" site, its unicorn alive) covering world point wp, or {}.
static func domain_at(st: Dictionary, wp: Vector2) -> Dictionary:
	if not Realms.fey(st) or not on(st):
		return {}
	for site in Sites.near(st, wp, 1):
		if str(site.kind) != "unicorn" or bool(Sites.rec_of(st, str(site.key)).get("slain", false)):
			continue
		if Sites.center(site).distance_to(wp) <= DOMAIN:
			return site
	return {}

## The domains on the map now: [[local centre, radius in squares]] (for the light map).
static func domains_local(s: Dictionary) -> Array:
	var st = s.get("stream", null)
	if not st is Dictionary or not Realms.fey(st):
		return []
	var out: Array = []
	var mid := Vector2(int(s.get("w", 0)) * 0.5 + int(st.get("ox", 0)), int(s.get("h", 0)) * 0.5 + int(st.get("oy", 0)))
	var rad := int(maxf(float(s.get("w", 0)), float(s.get("h", 0))) / float(Adventure.REGION * CHUNK)) + 1
	for site in Sites.near(st, mid, rad):
		if str(site.kind) == "unicorn" and not bool(Sites.rec_of(st, str(site.key)).get("slain", false)):
			var cw := Sites.center(site)
			out.append([Vector2i(int(cw.x) - int(st.get("ox", 0)), int(cw.y) - int(st.get("oy", 0))), DOMAIN])
	return out

static func in_domains(doms: Array, p: Vector2i) -> bool:
	for d in doms:
		if Vector2(p).distance_to(Vector2(d[0])) <= float(d[1]):
			return true
	return false

## Whether creature c counts as good (a sheet with no alignment written counts as good: heroes, by default).
static func is_good(c: Dictionary) -> bool:
	return Rules.is_good(c) or (Rules.alignment_of(c) == "" and str(c.get("kind", "")) == "pc")

static func is_evil(c: Dictionary) -> bool:
	return Rules.is_evil(c)

static func alignment_of(c: Dictionary) -> String:
	return Rules.alignment_of(c)

## Regional effect 3: healing from good creature c to good creature t inside a unicorn's domain is maximised.
static func max_heal(eng: EngineBase, c: Dictionary, t: Dictionary) -> bool:
	var st = eng.s.get("stream", null)
	if not st is Dictionary or not Realms.fey(st) or c.is_empty() or t.is_empty():
		return false
	if not (is_good(c) and is_good(t)) or not t.get("pos", null) is Vector2i:
		return false
	return not domain_at(st, Vector2(t.pos.x + int(st.ox), t.pos.y + int(st.oy)) + Vector2(0.5, 0.5)).is_empty()

## Host, after every request: the domains' regional effects. Curses on good creatures inside are put away
## (suppressed) and come back when they leave, torches carried in go out, and a unicorn fighting beside the party
## that has beaten off its attackers turns back into the creature you can talk to. Returns log lines.
static func tick(eng: EngineBase) -> Array:
	var out: Array = []
	var s: Dictionary = eng.s
	var st = s.get("stream", null)
	if not st is Dictionary or not on(st):
		return out
	var fey := Realms.fey(st)
	for c in eng.all_combatants():
		if not eng.alive(c) or not c.get("pos", null) is Vector2i:
			continue
		var inside := fey and not domain_at(st, Vector2(c.pos.x + int(st.ox), c.pos.y + int(st.oy)) + Vector2(0.5, 0.5)).is_empty()
		# Regional effect 4: curses suppressed (kept aside on the creature, back when it leaves).
		if inside and is_good(c):
			var cursed: Array = (c.get("effects", []) as Array).filter(func(e): return _is_curse(e))
			if not cursed.is_empty():
				var kept: Array = c.get("fey_curses", [])
				kept.append_array(cursed)
				c.fey_curses = kept
				c.effects = (c.effects as Array).filter(func(e): return not _is_curse(e))
				out.append("[color=#e8f4ff]🦄 The unicorn's domain holds the curse on %s at bay (%s).[/color]" % [eng.nm(c), ", ".join(cursed.map(func(e): return str(e.get("name", "a curse"))))])
		elif c.get("fey_curses", null) is Array and not (c.fey_curses as Array).is_empty():
			var back: Array = c.fey_curses
			c.erase("fey_curses")
			for e in back:
				(c.effects as Array).append(e)
			out.append("[color=#c9a0ff]%s steps out of the unicorn's domain, and the curse settles on them again.[/color]" % eng.nm(c))
		# Regional effect 1: torches and candles carried in go out (closed lanterns are unaffected).
		if inside:
			var doused := false
			for e in c.get("effects", []):
				if e.has("light_uid") and str(e.get("light_id", "")) in ["torch", "candle"] and int(e.get("light_ft", 0)) > 0:
					e.light_ft = 0
					doused = true
			if doused:
				out.append("[color=#e8f4ff]🦄 %s's flame gutters and goes out: open fire will not burn in the unicorn's domain.[/color]" % eng.nm(c))
	# Regional effect 1 again: campfires, braziers and other open flames on the map go out (closed lanterns and
	# magical lights, like the glowing flowers, are unaffected).
	if fey:
		var doused_fires := 0
		for o in MapObjects.list(s):
			if not MapObjects.lamp_lit(o) or not o.get("pos", null) is Vector2i:
				continue
			var nm := str(o.get("name", "")).to_lower()
			if "glow" in nm or "lantern" in nm or "crystal" in nm or "moon" in nm:
				continue
			if not domain_at(st, Vector2(o.pos.x + int(st.ox), o.pos.y + int(st.oy)) + Vector2(0.5, 0.5)).is_empty():
				o.out = true
				doused_fires += 1
		if doused_fires > 0:
			out.append("[color=#e8f4ff]🦄 The fire%s here gutter%s and die: open flame will not burn in the unicorn's domain.[/color]" % ["s" if doused_fires > 1 else "", "" if doused_fires > 1 else "s"])
	# A unicorn whose attackers are gone (or dead itself).
	for c in eng.all_combatants():
		var key := str(c.get("unicorn", ""))
		if key == "":
			continue
		var rec := Sites.record(st, key)
		if not eng.alive(c) or int(c.get("hp", 0)) <= 0 or c.get("dead", false):
			if not bool(rec.get("slain", false)):
				rec.slain = true
				out.append("[color=#ff9c8f]🦄 The unicorn falls. Its domain fades: the flowers close, and the glade is only a glade.[/color]")
				if bool(c.get("hunted", false)) or str(c.get("team", "")) == "enemy":
					st.fey_anger = int(s.get("clock", 0)) + ANGER_DAYS * GameCalendar.DAY
					out.append("[color=#ff9c8f][b]The courts of the Feywild will hear of this.[/b] No court will give you work or charms for a fey year, and their shops charge double.[/color]")
			continue
		if str(c.get("team", "")) == "party" and not s.get("in_combat", false) and Sites.cleared(eng, key):
			rec.grateful = true
			rec.state = "saved"
			out.append("[color=#e8f4ff][b]🦄 The unicorn bows its head to you.[/b] Its attackers are gone, and it waits by its glade: talk to it (💬).[/color]")
			c.unicorn_done = true
	return out

static func _is_curse(e: Dictionary) -> bool:
	return str(e.get("spell", "")) in CombatEngine.CURSE_SPELLS or str(e.get("tag", "")) in CombatEngine.CURSE_TAGS or e.get("curse", false)

# ================================================================ Feywild sites: unicorn glades and hag markets

## Name a fey site (Sites._place): a unicorn's glade (its unicorn's name, and whether it is under attack and by
## whom), or a hag's market (the hag).
static func name_site(out: Dictionary, rng: RandomNumberGenerator) -> void:
	if str(out.kind) == "unicorn":
		out.unicorn = str(NameGen.pick(rng, UNICORN_NAMES))
		out.name = "%s's glade" % str(out.unicorn)
		out.attack = rng.randf() < 0.35
		out.foes = "poachers" if rng.randf() < 0.55 else "hag"
	else:
		out.hag = str(NameGen.pick(rng, HAG_NAMES))
		out.name = "%s's market" % str(out.hag)

## A unicorn's glade: fey meadow ringed by great oaks, flowers and two old pillars, the unicorn in the middle (when
## nothing is attacking it: then it comes as a creature fighting beside the party, Sites.group).
static func paint_unicorn(g, st: Dictionary, site: Dictionary, rng: RandomNumberGenerator, out: Dictionary) -> void:
	var c := Sites.C
	Sites._glade(g, c, 6.6, G_FEY)
	for i in 16:
		if i % 5 == 2:
			continue   # gaps in the ring of oaks
		var a := TAU * i / 16.0
		var p := c + Vector2i(roundi(cos(a) * 7.5), roundi(sin(a) * 7.5))
		if g._in(p) and not g.keep_clear.has(p) and g._at(p) != EngineBase.WATER:
			Sites._put(g, p, EngineBase.WALL)
			g.props = g.props.filter(func(pr): return Vector2i(int(pr.x), int(pr.y)) != p)
			g.prop("tree", p.x, p.y)
	for d in [Vector2i(-4, -2), Vector2i(3, 4)]:
		var q: Vector2i = c + d
		Sites._put(g, q, EngineBase.WALL)
		g.prop("pillar", q.x, q.y)
	for y in range(c.y - 6, c.y + 7):
		for x in range(c.x - 6, c.x + 7):
			var q := Vector2i(x, y)
			if g._in(q) and g._at(q) == EngineBase.FLOOR and q != c and Vector2(q - c).length() < 6.0 and rng.randf() < 0.22:
				g.prop("flowers", x, y)
	if not bool(site.get("attack", false)):
		out.objects.append(Sites._thing(g, site, "unicorn", c, "A unicorn, white as new snow, lifts its head and regards you with eyes like deep pools. It does not run. In its glade, the air smells of rain and blossom.",
			{"name": str(site.get("unicorn", "The unicorn")), "icon": "horse", "color": "#f4f4ff"}))
		out.quiet = true
	else:
		out.spots.foes = c + Vector2i(4, 3)
		out.spots.reach = 6
	g.label(str(site.name), c.x + 0.5, c.y - 8.0, "place", "")

## A hag's market: a crooked hut, a stall hung with bottles, a cauldron, and the hag behind her counter.
static func paint_hag(g, st: Dictionary, site: Dictionary, rng: RandomNumberGenerator, out: Dictionary) -> void:
	var c := Sites.C
	Sites._glade(g, c, 4.5, MapGenerator.G_DIRT)
	var tp := c + Vector2i(-3, -3)
	for dx in 2:
		for dy in 2:
			Sites._put(g, tp + Vector2i(dx, dy), EngineBase.WALL)
	g.prop("tent", tp.x, tp.y, 2, 2)
	for e in [[Vector2i(2, 0), "stall"], [Vector2i(-1, 2), "cauldron"], [Vector2i(2, -2), "barrel"]]:
		var q: Vector2i = c + e[0]
		if g._in(q) and not g.keep_clear.has(q):
			Sites._put(g, q, EngineBase.DIFFICULT)
			g.prop(str(e[1]), q.x, q.y)
	out.objects.append(Sites._thing(g, site, "hag_stall", c, "\"Come closer, dearies, come closer. Granny has such lovely things, and such reasonable prices. Gold, if you're dull. Or something sweeter, if you're clever.\"",
		{"name": str(site.get("hag", "The hag")), "icon": "coin", "color": "#5a7a3a"}))
	g.label(str(site.name), c.x + 0.5, c.y - 5.0, "shop", "")
	out.quiet = true

## The three wares of hag market `site` (the same every time for a world): [{"item" (an inventory entry), "gp",
## "odd": "years" | "voice" | "secret"}].
static func wares(site: Dictionary) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(site.get("seed", 0)), "hag wares"])
	for i in 3:
		rng.randi()
	var d := int(site.get("danger", 1))
	var tiers: Array = ["uncommon", "uncommon", "potion"] if d <= 4 else (["uncommon", "rare", "potion"] if d <= 10 else ["rare", "rare", "very_rare"])
	var out: Array = []
	var odds := ["years", "voice", "secret"]
	StructureBuilder.shuffle(odds, rng)
	for i in tiers.size():
		var entry := {}
		if tiers[i] == "potion":
			entry = {"id": "potion_greater_healing" if d <= 6 else "potion_superior_healing", "qty": 1}
		else:
			var got := Adventure.magic_item(rng, str(tiers[i]))
			if got.is_empty():
				continue
			entry = got[0]
		var price := int(Data.item(str(entry.id)).get("price", 5000))
		out.append({"item": entry, "gp": maxi(10, int(round(price / 100.0 * 1.25 / 5.0)) * 5), "odd": odds[i % odds.size()]})
	return out

## Armory chat 3: a hag's market is evil-run; her gold price for `c` is 10% lower for an evil buyer, 10% higher for
## a good one (Rules.lean_favour).
static func ware_gp(w: Dictionary, c: Dictionary) -> int:
	var f := Rules.lean_favour(str(c.get("alignment", "")), "e")
	return maxi(1, int(round(float(w.gp) * (100 - Rules.ALIGN_PRICE * f) / 100.0)))

const ODD_LABELS := {"years": "a year of your life", "voice": "your voice", "secret": "a secret"}
const ODD_TIPS := {"years": "You age a year in a breath, and the weariness stays: a level of exhaustion for a day.",
	"voice": "Your voice goes into her jar for a day: no spells with verbal components until it comes back.",
	"secret": "Tell her a secret worth having: a DC 15 Charisma (Deception) check passes off a small one as a great one. Fail, and she takes a year of your life instead (a level of exhaustion for a day)."}

## What creature c can do at a unicorn or a hag's stall (Sites.actions).
static func site_actions(eng: EngineBase, c: Dictionary, o: Dictionary, site: Dictionary, base: String) -> Array:
	var st: Dictionary = eng.s.stream
	var rec := Sites.rec_of(st, str(site.key))
	var out: Array = []
	var who := str(c.get("name", "Someone"))
	if str(o.k) == "unicorn":
		if bool(rec.get("slain", false)):
			return out
		var wicked := ""
		for p in Sites._pcs(eng):
			if is_evil(p):
				wicked = "The unicorn backs away from %s: it will not help the wicked." % eng.nm(p)
		var help := base if base != "" else wicked
		out.append({"id": "heal", "label": "Ask for its healing touch", "why": help if help != "" else ("It has already healed you." if bool(rec.get("healed", false)) else ""),
			"tip": "Each of your characters in its domain regains 2d8 + 2 hit points (the most possible for the good: its domain maximises good healing) and is cured of disease and poison. Once."})
		out.append({"id": "uncurse", "label": "Ask it to lift a curse", "why": help if help != "" else ("It has already lifted a curse for you." if bool(rec.get("uncursed", false)) else ""),
			"tip": "Every curse on %s ends, as Remove Curse. Once." % who})
		if bool(rec.get("grateful", false)) and not bool(rec.get("blessed", false)):
			out.append({"id": "bless", "label": "Accept its blessing", "why": help,
				"tip": "For driving off its attackers: a Charm of Restoration for %s (6 charges; an action and 2 charges for lesser restoration, 4 for greater restoration)." % who})
		out.append({"id": "hunt", "label": "Hunt the unicorn", "why": base,
			"tip": "Attack it, for its horn. If it dies its domain ends, and the courts of the Feywild will turn you away for a fey year."})
	else:
		var bought: Array = rec.get("bought", [])
		var ws := wares(site)
		for i in ws.size():
			if i in bought:
				continue
			var w: Dictionary = ws[i]
			var nm := Inventory.display_name(w.item)
			var wgp := ware_gp(w, c)
			var poor := c.is_empty() or Inventory.wealth_cp(Inventory.coins(c)) < wgp * 100
			out.append({"id": "gp_%d" % i, "label": "Buy %s for %d gp" % [nm, wgp], "why": base if base != "" else ("%s doesn't carry %d gp." % [who, wgp] if poor else ""),
				"tip": str(Data.item(str(w.item.id)).get("desc", nm)).substr(0, 300)})
			out.append({"id": "odd_%d" % i, "label": "Buy %s for %s" % [nm, str(ODD_LABELS[str(w.odd)])], "why": base, "tip": str(ODD_TIPS[str(w.odd)])})
		if out.is_empty():
			out.append({"id": "", "label": "She has nothing left to sell you", "why": "\"Sold out, dearies. Come back in a hundred years.\"", "tip": ""})
	return out

## Creature c does `act` at a unicorn or hag's stall (Sites.use). Returns "" when something happened.
static func site_use(eng: EngineBase, c: Dictionary, o: Dictionary, site: Dictionary, act: String) -> String:
	var s: Dictionary = eng.s
	var st: Dictionary = s.stream
	var key := str(site.key)
	var rec := Sites.record(st, key)
	match act:
		"heal":
			rec.healed = true
			eng.log_line("[color=#e8f4ff]🦄 The unicorn touches its horn to each of you in turn, and light runs through you like spring water.[/color]")
			for p in Sites._pcs(eng):
				if Sites.center(site).distance_to(Sites._world(st, p.pos)) > DOMAIN:
					continue
				var amt: int = 18 if is_good(p) else int(Dice.roll("2d8+2", {}).total)
				eng.heal_creature(p, amt, {}, "Healing Touch")
				eng.remove_effects_where(p, func(e): return e.get("disease", false) or str(e.get("cond", "")) == "poisoned")
			return ""
		"uncurse":
			rec.uncursed = true
			var ended: Array = (c.get("effects", []) as Array).filter(func(e): return _is_curse(e)).map(func(e): return str(e.get("name", "a curse")))
			for e in c.get("fey_curses", []):
				ended.append(str(e.get("name", "a curse")))
			c.erase("fey_curses")
			if EngineBase.lycanthrope(c):
				ended.append("%s lycanthropy" % str(c.lycanthropy.get("name", "")))
				eng.cure_lycanthropy(c)
			eng.remove_effects_where(c, func(e): return _is_curse(e))
			eng.log_line("[color=#e8f4ff]🦄 The unicorn lowers its horn to %s's brow. %s[/color]" % [eng.nm(c),
				("The curse lifts: " + ", ".join(ended) + ".") if not ended.is_empty() else "There was no curse to lift, but the touch is like sunlight all the same."])
			return ""
		"bless":
			rec.blessed = true
			Inventory.add(c, "charm_restoration", 1, {"court": "unicorn:" + key})
			c.gear_dirty = true
			eng.log_line("[color=#e8f4ff][b]🦄 The unicorn breathes on %s, and something bright settles in their chest: a Charm of Restoration.[/b][/color]" % eng.nm(c))
			return ""
		"hunt":
			rec.hunted = true
			s.fey_spawn = (s.get("fey_spawn", []) as Array) + [{"mid": "unicorn", "pos": o.pos, "unicorn": key, "name": str(site.get("unicorn", "The unicorn")), "obj": str(o.get("id", ""))}]
			eng.log_line("[color=#ff9c8f]🦄 %s raises a weapon against the unicorn. Its eyes go cold, and it lowers its horn.[/color]" % eng.nm(c))
			return ""
	if act.begins_with("gp_") or act.begins_with("odd_"):
		var i := int(act.split("_")[1])
		var ws := wares(site)
		if i < 0 or i >= ws.size():
			return "She has no such thing."
		var w: Dictionary = ws[i]
		var nm := Inventory.display_name(w.item)
		if act.begins_with("gp_"):
			Inventory.pay(c, ware_gp(w, c) * 100)
			eng.log_line("[color=#b8d88a]🧙 %s pays %s %d gp for %s. \"Pleasure, dearie. Such a dull pleasure.\"[/color]" % [eng.nm(c), str(site.get("hag", "the hag")), ware_gp(w, c), nm])
		else:
			var odd := str(w.odd)
			if odd == "secret":
				var res: Dictionary = eng.call("ability_check", c, {"skill": "deception", "dc": 15, "label": "Deception (a secret for the hag)"})
				if bool(res.get("ok", false)):
					eng.log_line("[color=#b8d88a]🧙 %s whispers a secret. The hag's eyes gleam: she believes it was worth the price.[/color]" % eng.nm(c))
				else:
					odd = "years"
					eng.log_line("[color=#ff9c8f]🧙 The hag sniffs at %s's secret. \"Small, dearie. Small. I'll take something else instead.\"[/color]" % eng.nm(c))
			if odd == "years":
				eng.add_effect(c, {"name": "A year sold to a hag", "mods": {"exhaustion": 1}, "rounds": GameCalendar.DAY})
				eng.log_line("[color=#c9a0ff]🧙 The hag draws a year out of %s like a thread. Grey shows at their temples; they feel it in their bones (a level of exhaustion for a day).[/color]" % eng.nm(c))
			elif odd == "voice":
				eng.add_effect(c, {"name": "Voice in a hag's jar", "tag": "surge_mute", "rounds": GameCalendar.DAY})
				eng.log_line("[color=#c9a0ff]🧙 The hag holds out a little jar, and %s's voice goes into it. It will come back in a day (no spells with verbal components until then).[/color]" % eng.nm(c))
		var extra: Dictionary = (w.item as Dictionary).duplicate(true)
		extra.erase("id")
		extra.erase("qty")
		Inventory.add(c, str(w.item.id), int(w.item.get("qty", 1)), extra)
		c.gear_dirty = true
		var bought: Array = rec.get("bought", [])
		bought.append(i)
		rec.bought = bought
		return ""
	return "That can't be done here."

## Host: creatures the Feywild's sites asked for since the last request (a hunted unicorn), taken off the list.
static func take_spawns(s: Dictionary) -> Array:
	var out: Array = s.get("fey_spawn", [])
	s.erase("fey_spawn")
	return out
