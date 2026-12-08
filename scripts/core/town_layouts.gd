class_name TownLayouts
extends RefCounted
## How the peoples build their towns (world generation 5; see Adventure "the peoples" and TownPeoples).
## Human towns keep the crossroads grid (MapStream._town_chunk), with a wall and gates round a city and docks on
## a coast. The other layouts are planned once for the whole 2 × 2-chunk town on a 40 × 40 generator, then each
## chunk copies its quarter (paint), the way lairs do:
##   "longhouses" (northfolk) - a log palisade with a gate at the middle of every outer chunk edge, dirt lanes in
##                              from the gates to a ring lane, long timber longhouses on the snow, a mead hall;
##   "hold" (dwarf)           - solid rock with a cliff face; tunnels in from the gates to a ring hall, carved
##                              halls off it, a dressed-stone building in each, torches on the walls;
##   "grove" (elf)            - no streets: living-wood halls among old trees, winding paths from every gate and
##                              door, giant trees with platforms reached by stairs.
## World generation 6 adds six more:
##   "burrows" (halfling)     - a farm village of turf-walled burrows behind a hedgerow, dirt lanes, vegetable
##                              gardens, a mill beside its millpond;
##   "warren" (gnome)         - domed brick workshops on a rocky hillside along one winding cobbled street, with
##                              chimneys, barrels and lamps; boulders between;
##   "stronghold" (orc)       - huts inside a log palisade hung with trophies, a war yard with dummies and weapon
##                              racks, and a fighting pit (where bouts are fought: TownRules);
##   "citadel" (dragonborn)   - a curtain wall of dressed stone with a tower at each corner, stone halls round a
##                              hall of the ancestors, banners in the clan's colour and braziers;
##   "enclave" (tiefling)     - patched-up buildings in the ruins of an old city: a broken outer wall, rubble,
##                              lamp-lit alleys, a night market;
##   "stilts" (lizardfolk)    - stilt huts on plank decks over the water, joined by plank causeways, a hatchery
##                              mound with eggs, the shaman's hut (which counts as an inn).
## World generation 9 adds the three peoples of the Underdark (Realms):
##   "spires" (drow)          - black stone halls inside a wall of black stone, basalt lanes lit by violet lamps,
##                              spider statues and webs in the courtyards, giant mushrooms and glowcaps between;
##   "forgehold" (duergar)    - a hold cut into the rock like the dwarves', its empty halls given over to forges:
##                              anvils round a channel of lava, braziers and torches;
##   "geode" (deep gnome)     - a hidden burrow: crystal-veined halls along one winding path over crystal-flecked
##                              stone, clusters of glowing crystal and glowcaps between.
## World generation 10 adds the four peoples of the Feywild (Feywild), all on bright fey meadow:
##   "court" (eladrin)        - white stone halls among old trees along winding flagstone walks, fountains and
##                              statues in the yards, lamps along the walks, and a moon-pool plaza at the middle
##                              where the court's moon-gate stands;
##   "revel" (satyr)          - timber huts round bonfire rings ringed with wine barrels, dirt paths, tents;
##   "hollow" (forest gnome)  - root-houses under thick trees and giant mushrooms, leaf-strewn paths, lamps;
##   "bower" (fairy)          - flower-domed houses in drifts of flowers and glowflowers round fountains.
## From world generation 10 the elves' grove keeps the same plaza clear for its moon-gate (_moon_plaza).
## Every layout keeps a way in at the middle of each outer chunk edge (where roads arrive), and every shop, inn
## or grove stands inside the chunk whose block list names it, so sites keep their "cx,cy,i" keys and the shops,
## inns, rumours and quests of the crossroads towns keep working. Townsfolk stand where the plan says (npcs).

const FLOOR := EngineBase.FLOOR
const WALL := EngineBase.WALL
const C := 20          # MapStream.CHUNK
const T := 40          # a town's side in squares
const SNOW := 22       # MapGenerator.G_BIOME + the "snow" theme
const ROCK := 27       # MapGenerator.G_BIOME + the "stone" theme
## What a site kind is built as (StructureBuilder kinds).
const BUILD_AS := {"inn": "house", "magic": "shop", "bazaar": "shop", "runesmith": "shop", "bowyer": "shop", "grove": "chapel",
	"tinker": "shop", "trophy": "shop", "night_market": "shop", "trader": "shop", "gunsmith": "shop", "siege_works": "shop", "ancestors": "temple", "shaman": "house", "mill": "house"}
## Site kinds that are places to visit besides inns and shops (someone there sells services; a shaman's hut counts
## as an inn).
const HALLS := ["grove", "ancestors", "shaman"]
## Every layout planned whole (all but the crossroads).
const PLANNED := ["longhouses", "hold", "grove", "burrows", "warren", "stronghold", "citadel", "enclave", "stilts", "spires", "forgehold", "geode",
	"court", "revel", "hollow", "bower"]
## The lots of the north-west chunk (town-local), mirrored for the others: the inner lot by the town's middle (big
## buildings go there), the band along the top, the band down the side, the corner. [rect, street sides].
const LOTS := [[Rect2i(9, 9, 10, 10), ["north", "west"]], [Rect2i(11, 1, 8, 6), ["south"]], [Rect2i(1, 11, 6, 8), ["east"]],
	[Rect2i(1, 1, 8, 6), ["east"]]]
const BIG := ["inn", "bazaar", "chapel", "grove", "ancestors", "shaman", "pit"]

static var _plans := {}

## Whether people `people`'s towns are planned whole (not the crossroads grid).
static func uses_plan(people: String) -> bool:
	return str(TownPeoples.info(people).get("layout", "crossroads")) in PLANNED

## The plan of town `t` (built once): {"g": a 40 × 40 MapGenerator, "sites": [{..., "rel", "i", "rect" town-local}],
## "npcs": {role: town-local cell}, "platforms": [{"rect", "height"}], "people", "layout"}. `s` is the town
## chunk generator's settings (sliders, seed...).
static func plan(st: Dictionary, t: Vector2i, s: Dictionary) -> Dictionary:
	var key := hash([Adventure._seed(st), Adventure.gen(st), t.x, t.y])
	if _plans.has(key):
		return _plans[key]
	var people := Adventure.town_people(st, t)
	var style := TownPeoples.style_of(people)
	var g := MapGenerator.new()
	g.s = s.duplicate(true)
	g.s.style = style
	g.w = T
	g.h = T
	g.cells = PackedByteArray()
	g.cells.resize(T * T)
	g.ground = PackedByteArray()
	g.ground.resize(T * T)
	g.rng.seed = hash([Adventure._seed(st), t.x, t.y, "townplan"])
	var layout := str(TownPeoples.info(people).get("layout", "crossroads"))
	var p := {"g": g, "sites": [], "npcs": {}, "platforms": [], "people": people, "layout": layout, "rects": [], "built": []}
	var town := Adventure.town_name(st, t)
	match layout:
		"longhouses": _steading(g, st, t, p, town)
		"hold": _hold(g, st, t, p, town)
		"burrows": _burrows(g, st, t, p, town)
		"warren": _warren(g, st, t, p, town)
		"stronghold": _stronghold(g, st, t, p, town)
		"citadel": _citadel(g, st, t, p, town)
		"enclave": _enclave(g, st, t, p, town)
		"stilts": _stilts(g, st, t, p, town)
		"spires": _spires(g, st, t, p, town)
		"forgehold": _forgehold(g, st, t, p, town)
		"geode": _geode(g, st, t, p, town)
		"court", "revel", "hollow", "bower": _fey_town(g, st, t, p, town, layout)
		_: _grove(g, st, t, p, town)
	_place_npcs(g, p)
	if _plans.size() > 16:
		_plans.clear()
	_plans[key] = p
	return p

## Copy chunk `rel` (0..1, 0..1) of town `t`'s plan into chunk generator `g`; returns the chunk's sites
## ({"i", "kind", "shop", "name", "town", "people", "rect" chunk-local}).
static func paint(g, st: Dictionary, t: Vector2i, rel: Vector2i) -> Array:
	var p := plan(st, t, g.s)
	var src = p.g
	var o := rel * C
	g.s.style = str(src.s.style)
	for y in C:
		for x in C:
			var i: int = (o.y + y) * T + o.x + x
			g.cells[y * C + x] = src.cells[i]
			g.ground[y * C + x] = src.ground[i]
	var area := Rect2i(o, Vector2i(C, C))
	for pr in src.props:
		if area.has_point(Vector2i(int(pr.x), int(pr.y))):
			var q: Dictionary = pr.duplicate()
			q.x = int(pr.x) - o.x
			q.y = int(pr.y) - o.y
			# A prop reaching into the next chunk is cut at the edge (that chunk draws its own part as cells).
			if q.has("w"):
				q.w = mini(int(q.w), C - int(q.x))
			if q.has("h"):
				q.h = mini(int(q.h), C - int(q.y))
			g.props.append(q)
	for l in src.labels:
		if area.has_point(Vector2i(floori(float(l.x)), floori(float(l.y)))):
			var q: Dictionary = l.duplicate()
			q.x = float(l.x) - o.x
			q.y = float(l.y) - o.y
			g.labels.append(q)
	for k in src.keep_clear:
		if area.has_point(k):
			g.keep_clear[k - o] = true
	var out: Array = []
	for site in p.sites:
		if site.rel == rel:
			var q: Dictionary = site.duplicate()
			q.rect = Rect2i(Rect2i(site.rect).position - o, Rect2i(site.rect).size)
			q.erase("rel")
			out.append(q)
	return out

## Where town `t`'s townsfolk stand in chunk `rel`: [[role, chunk-local cell], ...].
static func npc_spots(st: Dictionary, t: Vector2i, rel: Vector2i, s: Dictionary) -> Array:
	var p := plan(st, t, s)
	var out: Array = []
	for role in p.npcs:
		var c: Vector2i = p.npcs[role]
		if Rect2i(rel * C, Vector2i(C, C)).has_point(c):
			out.append([role, c - rel * C])
	return out

# ---------------------------------------------------------------- shared helpers

## Building `want` (a block kind, "<kind>@<people>" for a market-quarter shop) on `lot`, facing the street on
## `side`: flush against it (or anywhere in the lot with `jitter`). Built in its people's style (an elven bowyer
## in a human city is living wood). Returns {"rect", "made", "site"?} ({} when the lot is too small); "site" (a
## shop, inn or grove, when `as_site`) is {"kind", "shop", "name", "town", "rect", "people"?}. Takes the same
## random rolls as the crossroads towns always did, so old towns build the same.
static func site_building(g, want: String, lot: Rect2i, side: String, people: String, town: String, as_site := true, jitter := false, size_over := []) -> Dictionary:
	var kind := Adventure.block_kind_of(want)
	var own := Adventure.block_people_of(want)
	var pp := own if own != "" else people
	var style := TownPeoples.style_of(pp) if pp != "" else str(g.s.get("style", "human"))
	if not StructureBuilder.STYLE_MATS.has(style):
		style = "human"
	var mats: Dictionary = StructureBuilder.STYLE_MATS[style]
	var mead := kind == "inn" and pp != "" and TownPeoples.has_rule(pp, "mead_hall")
	var bkind: String = "tavern" if mead else str(BUILD_AS.get(kind, kind))
	var sz: Array = size_over if not size_over.is_empty() else StructureBuilder.SIZES.get(bkind, [5, 7, 5, 6])
	if kind == "bazaar":
		sz = [8, 12, 7, 10]   # a grand bazaar fills its block (along, depth: clipped to the block below)
	var horiz := side in ["north", "south"]
	var along := mini(g.rng.randi_range(int(sz[0]), int(sz[1])), (lot.size.x if horiz else lot.size.y) - 1)
	var depth := mini(g.rng.randi_range(int(sz[2]), int(sz[3])), (lot.size.y if horiz else lot.size.x) - 1)
	if along < 5 or depth < 5:
		return {}
	var bw := along if horiz else depth
	var bh := depth if horiz else along
	var bx := lot.position.x + (lot.size.x - bw) / 2
	var by := lot.position.y + (lot.size.y - bh) / 2
	if jitter:
		bx = g.rng.randi_range(lot.position.x, lot.end.x - bw)
		by = g.rng.randi_range(lot.position.y, lot.end.y - bh)
	else:
		# Flush against the street it faces, a step back from the other one.
		match side:
			"south": by = lot.end.y - bh
			"north": by = lot.position.y
			"east": bx = lot.end.x - bw
			"west": bx = lot.position.x
	var r := Rect2i(bx, by, bw, bh)
	var nl: int = g.labels.size()
	var made: Dictionary = StructureBuilder.building(g, r, side, bkind, style, mats)
	var out := {"rect": r, "made": made}
	if as_site and (kind == "inn" or Adventure.SHOP_OF.has(kind) or kind in HALLS):
		var nm := str(made.get("name", ""))
		if mead:
			nm = NameGen.place(g.rng, "mead_hall", style)
		elif kind == "inn":
			nm = str(TavernGenerator.make_info(g.rng, style).name)
		elif kind == "magic":
			nm = "%s's Curios" % NameGen.first_name(g.rng, NameGen.race_for(g.rng, style))
		elif kind == "bazaar":
			nm = "Grand Bazaar of %s" % town if town != "" else "Grand Bazaar"
		elif kind in ["runesmith", "bowyer", "grove", "tinker", "trophy", "trader", "night_market", "gunsmith", "siege_works", "ancestors", "shaman"]:
			nm = NameGen.place(g.rng, kind, style)
		elif kind == "shop" and own != "" and style == "northfolk":
			nm = NameGen.place(g.rng, "outfitter", style)
		if g.labels.size() > nl:
			g.labels[nl].text = nm
		else:
			g.label(nm, r.position.x + r.size.x / 2.0, float(r.end.y) - 0.5 if side == "north" else float(r.position.y) + 0.5, "shop", "")
		out.site = {"kind": kind, "shop": str(Adventure.SHOP_OF.get(kind, "")), "name": nm, "town": town, "rect": r}
		if pp != "":
			out.site.people = pp
	elif kind == "mill":
		var mn := NameGen.place(g.rng, "mill", style)
		if g.labels.size() > nl:
			g.labels[nl].text = mn
		else:
			g.label(mn, r.position.x + r.size.x / 2.0, float(r.position.y) + 0.5, "shop", "")
	return out

## Lot `r` of the north-west chunk, mirrored into chunk `rel`.
static func _lot(rel: Vector2i, r: Rect2i) -> Rect2i:
	var x := r.position.x if rel.x == 0 else T - r.end.x
	var y := r.position.y if rel.y == 0 else T - r.end.y
	return Rect2i(x, y, r.size.x, r.size.y)

static func _side(rel: Vector2i, side: String) -> String:
	if rel.x == 1:
		side = {"west": "east", "east": "west"}.get(side, side)
	if rel.y == 1:
		side = {"north": "south", "south": "north"}.get(side, side)
	return side

## The four lots of chunk `rel` matched to its block kinds: [[block index, kind, lot rect, side], ...], the big
## building (inn, bazaar, chapel or grove) in the inner lot.
static func _assign(g, st: Dictionary, t: Vector2i, rel: Vector2i) -> Array:
	var kinds: Array = Adventure.town_blocks(st, t, rel)
	var order: Array = range(kinds.size())
	var big := -1
	for i in kinds.size():
		if Adventure.block_kind_of(str(kinds[i])) in BIG:
			big = i
			break
	if big >= 0:
		order.erase(big)
		order.push_front(big)
	var out: Array = []
	for li in mini(order.size(), LOTS.size()):
		var lot: Array = LOTS[li]
		var sides: Array = lot[1]
		out.append([order[li], str(kinds[order[li]]), _lot(rel, lot[0]), _side(rel, str(sides[g.rng.randi() % sides.size()]))])
	return out

## The gates: the middle two squares of every outer chunk edge (town-local), where roads come in.
static func gate_cells() -> Array:
	var out: Array = []
	for m in [9, 10, 29, 30]:
		out.append_array([Vector2i(m, 0), Vector2i(m, T - 1), Vector2i(0, m), Vector2i(T - 1, m)])
	return out

## The lanes shared by the steading and the hold: in from every gate to a ring round the town's middle.
static func _lane_cells() -> Dictionary:
	var out := {}
	for i in range(7, 33):
		for k in [7, 8, 31, 32]:
			out[Vector2i(i, k)] = true
			out[Vector2i(k, i)] = true
	for m in [9, 10, 29, 30]:
		for d in range(0, 9):
			out[Vector2i(m, d)] = true
			out[Vector2i(m, T - 1 - d)] = true
			out[Vector2i(d, m)] = true
			out[Vector2i(T - 1 - d, m)] = true
	return out

## Build every chunk's buildings on its lots; records sites and building rects in plan `p`.
static func _buildings(g, st: Dictionary, t: Vector2i, p: Dictionary, town: String, jitter: bool, longhouses := false, hut := []) -> void:
	for rel in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
		for a in _assign(g, st, t, rel):
			var want: String = a[1]
			if want == "yard":
				p.yards.append(a[2])
				continue
			if want == "pit":
				# An orc fighting pit (world generation 6): an open square the layout dresses.
				p.pit = a[2]
				continue
			var sz: Array = []
			if longhouses and want == "house":
				sz = [8, 9, 5, 5]   # a longhouse: long and narrow
			elif not hut.is_empty() and want == "house":
				sz = hut            # the people's own size of house (orc huts, dragonborn towers...)
			var res := site_building(g, want, a[2], a[3], str(p.people), town, true, jitter, sz)
			if res.is_empty():
				p.yards.append(a[2])
				continue
			p.rects.append(res.rect)
			p.built.append([Adventure.block_kind_of(want), res.rect, rel])
			if res.has("site"):
				var site: Dictionary = res.site
				site.rel = rel
				site.i = a[0]
				p.sites.append(site)

static func _inside_building(p: Dictionary, c: Vector2i) -> bool:
	for r in p.rects:
		if Rect2i(r).has_point(c):
			return true
	return false

## A square outside every building and lane, on open floor.
static func _free(g, p: Dictionary, c: Vector2i, taken: Dictionary) -> bool:
	return g._in(c) and g.cells[c.y * T + c.x] == FLOOR and not g.keep_clear.has(c) and not taken.has(c) and not _inside_building(p, c) \
		and not _prop_at(g, c)

static func _prop_at(g, c: Vector2i) -> bool:
	for pr in g.props:
		if Rect2i(int(pr.x), int(pr.y), int(pr.get("w", 1)), int(pr.get("h", 1))).has_point(c):
			return true
	return false

## The townsfolk: the bounty board and the leader near the north-west chunk's corner of the ring, the
## innkeeper inside the inn, a merchant (north-east chunk), a farmer (south-east), a healer inside a grove.
static func _place_npcs(g, p: Dictionary) -> void:
	var taken := {}
	var near := func(target: Vector2i, chunk: Vector2i, inside: Rect2i) -> Vector2i:
		var best := Vector2i(-1, -1)
		var bd := 1 << 30
		var area := Rect2i(chunk * C, Vector2i(C, C)).grow(-1)
		for y in T:
			for x in T:
				var q := Vector2i(x, y)
				if not area.has_point(q):
					continue
				if inside.size.x > 0:
					if not inside.grow(-1).has_point(q) or g.cells[y * T + x] != FLOOR or _prop_at(g, q) or taken.has(q) or g.keep_clear.has(q):
						continue
				elif not _free(g, p, q, taken):
					continue
				var d := (q - target).length_squared()
				if d < bd:
					bd = d
					best = q
		return best
	var put := func(role: String, at: Vector2i) -> void:
		if at.x < 0:
			return
		p.npcs[role] = at
		taken[at] = true
		for dv in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
			taken[at + dv] = true
		if role == "board":
			g.cells[at.y * T + at.x] = WALL
	var b: Vector2i = near.call(Vector2i(10, 10), Vector2i(0, 0), Rect2i())
	put.call("board", b)
	put.call("leader", near.call(b + Vector2i(1, 1), Vector2i(0, 0), Rect2i()))
	for site in p.sites:
		if str(site.kind) in ["inn", "shaman"] and site.rel == Vector2i(0, 0) and not p.npcs.has("innkeeper"):
			put.call("innkeeper", near.call(Rect2i(site.rect).get_center(), Vector2i(0, 0), Rect2i(site.rect)))
		if str(site.kind) in ["grove", "ancestors"] and not p.npcs.has("healer"):
			put.call("healer", near.call(Rect2i(site.rect).get_center(), site.rel, Rect2i(site.rect)))
		# A gnome master tinker teaches tools in the town's own tinker's shop (world generation 6).
		if str(site.kind) == "tinker" and TownPeoples.has_rule(str(p.people), "tool_training") and str(site.get("people", p.people)) == str(p.people) and not p.npcs.has("trainer"):
			put.call("trainer", near.call(Rect2i(site.rect).get_center(), site.rel, Rect2i(site.rect)))
	# The pit boss stands at the edge of the fighting pit.
	if p.has("pit"):
		var pr: Rect2i = p.pit
		put.call("pitmaster", near.call(Vector2i(pr.get_center().x, pr.position.y - 1), Vector2i(pr.position.x / C, pr.position.y / C), Rect2i()))
	put.call("merchant", near.call(Vector2i(29, 10), Vector2i(1, 0), Rect2i()))
	put.call("farmer", near.call(Vector2i(30, 30), Vector2i(1, 1), Rect2i()))

# ---------------------------------------------------------------- the northfolk steading

static func _steading(g, st: Dictionary, t: Vector2i, p: Dictionary, town: String) -> void:
	p.yards = []
	g.cells.fill(FLOOR)
	g.ground.fill(SNOW)
	var lanes := _lane_cells()
	for c in lanes:
		g.gset(c, MapGenerator.G_DIRT)
		g.keep_clear[c] = true
	# The palisade: logs all round, a gate at the middle of every outer chunk edge.
	var gates := {}
	for c in gate_cells():
		gates[c] = true
	for i in T:
		for c in [Vector2i(i, 0), Vector2i(i, T - 1), Vector2i(0, i), Vector2i(T - 1, i)]:
			if not gates.has(c):
				g._put(c, WALL)
				g.gset(c, MapGenerator.G_DIRT)
	for m in [8, 11, 28, 31]:
		for c in [Vector2i(m, 0), Vector2i(m, T - 1), Vector2i(0, m), Vector2i(T - 1, m)]:
			g.prop("gatepost", c.x, c.y)
	_buildings(g, st, t, p, town, false, true)
	# Mead hall banners either side of its door; hide racks and hay by the longhouses; pines on the snow.
	for site in p.sites:
		if str(site.kind) == "inn":
			var r: Rect2i = site.rect
			g.prop("banner", r.position.x, r.position.y)
			g.prop("banner", r.end.x - 1, r.position.y)
	for y_ in p.yards:
		var yr: Rect2i = y_
		var c := yr.get_center()
		g._put(c, WALL)
		g.prop("firepit", c.x, c.y)
		for d in [Vector2i(-1, 1), Vector2i(1, 1)]:
			if g._at(c + d) == FLOOR:
				g.prop("bench", c.x + d.x, c.y + d.y)
	var taken := {}
	for i in 40:
		var c := Vector2i(g.rng.randi_range(1, T - 2), g.rng.randi_range(1, T - 2))
		if _free(g, p, c, taken) and not g._near(c, WALL, 1):
			taken[c] = true
			if i % 4 == 0:
				g.prop("hide_rack" if g.rng.randf() < 0.5 else "hay", c.x, c.y)
				g._put(c, EngineBase.DIFFICULT)
			else:
				g._put(c, WALL)
				g.prop("tree", c.x, c.y)

# ---------------------------------------------------------------- the dwarven hold

static func _hold(g, st: Dictionary, t: Vector2i, p: Dictionary, town: String) -> void:
	p.yards = []
	g.cells.fill(WALL)
	g.ground.fill(ROCK)
	var lanes := _lane_cells()
	for c in lanes:
		g._put(c, FLOOR)
		g.gset(c, MapGenerator.G_FLAG)
		g.keep_clear[c] = true
	# Carved halls: every lot hollowed out, a building of dressed stone in it.
	for rel in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
		for lot in LOTS:
			var r := _lot(rel, lot[0])
			g._fill_rect(r, FLOOR)
			for y in range(r.position.y, r.end.y):
				for x in range(r.position.x, r.end.x):
					g.gset(Vector2i(x, y), MapGenerator.G_FLAG)
	_buildings(g, st, t, p, town, false)
	# Great gates in the cliff face: gateposts and banners beside every way in.
	for m in [8, 11, 28, 31]:
		for c in [Vector2i(m, 0), Vector2i(m, T - 1), Vector2i(0, m), Vector2i(T - 1, m)]:
			g.prop("gatepost", c.x, c.y)
	for c in [Vector2i(8, 1), Vector2i(31, 1), Vector2i(8, T - 2), Vector2i(31, T - 2)]:
		if g._at(c) == WALL:
			g.prop("banner", c.x, c.y)
	# Torches on the rock beside the lanes, and braziers in the empty halls.
	for c in lanes:
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var w: Vector2i = c + d
			if g._in(w) and g._at(w) == WALL and not lanes.has(w) and (w.x + w.y) % 7 == 0 and not _prop_at(g, w) and w.x > 0 and w.y > 0 and w.x < T - 1 and w.y < T - 1:
				g.prop("torch", w.x, w.y)
	for y_ in p.yards:
		var c: Vector2i = Rect2i(y_).get_center()
		g._put(c, WALL)
		g.prop("brazier", c.x, c.y)

# ---------------------------------------------------------------- the Underdark (world generation 9)

## A drow house-city: black stone halls inside a black wall, basalt lanes lit by violet lamps, spider statues and
## webs in the courtyards, giant mushrooms and glowcaps between.
static func _spires(g, st: Dictionary, t: Vector2i, p: Dictionary, town: String) -> void:
	p.yards = []
	g.cells.fill(FLOOR)
	g.ground.fill(MapGenerator.G_FUNGUS)
	var lanes := _lanes(g, MapGenerator.G_BASALT)
	_ring_wall(g, MapGenerator.G_BASALT)
	_buildings(g, st, t, p, town, false, false, [5, 7, 6, 8])
	var taken := {}
	for y_ in p.yards:
		var yr: Rect2i = Rect2i(y_).grow(-1)
		var c := yr.get_center()
		if _free(g, p, c, taken):
			_deco(g, c, "statue", WALL, taken)
		for i in 3:
			var q := Vector2i(g.rng.randi_range(yr.position.x, yr.end.x - 1), g.rng.randi_range(yr.position.y, yr.end.y - 1))
			if _open(g, p, q, taken):
				_deco(g, q, "web", EngineBase.DIFFICULT, taken)
	var k := 0
	for c in lanes:
		for d in N4:
			var q: Vector2i = c + d
			k += 1
			if k % 17 == 0 and _open(g, p, q, taken) and not lanes.has(q):
				_deco(g, q, "lamp", WALL, taken)
	for i in 70:
		var c := Vector2i(g.rng.randi_range(1, T - 2), g.rng.randi_range(1, T - 2))
		if not _open(g, p, c, taken) or lanes.has(c):
			continue
		var r: float = g.rng.randf()
		if r < 0.35:
			_deco(g, c, "giant_mushroom", WALL, taken)
		elif r < 0.75:
			_deco(g, c, "glowcap", -1, taken)
	_open_pockets(g, func(c: Vector2i) -> bool: return _prop_kind(g, c) in ["statue", "lamp", "giant_mushroom"] and c.x > 0 and c.y > 0 and c.x < T - 1 and c.y < T - 1)

## A duergar forgehold: the dwarves' hold cut into the rock (_hold), its empty halls given over to forges, anvils
## round a channel of lava.
static func _forgehold(g, st: Dictionary, t: Vector2i, p: Dictionary, town: String) -> void:
	_hold(g, st, t, p, town)
	var taken := {}
	for y_ in p.yards:
		var yr: Rect2i = Rect2i(y_).grow(-1)
		var c := yr.get_center()
		# (_hold put a brazier in the middle: the forge's lava channel runs beside it)
		for dx in [-1, 1]:
			var q := c + Vector2i(dx, 0)
			if yr.has_point(q) and g._at(q) == FLOOR:
				g._put(q, EngineBase.PIT)
				g.gset(q, MapGenerator.G_LAVA)
				taken[q] = true
		for q in [c + Vector2i(0, -2), c + Vector2i(0, 2), c + Vector2i(-2, 1), c + Vector2i(2, -1)]:
			if yr.has_point(q) and _free(g, p, q, taken):
				_deco(g, q, "anvil" if g.rng.randf() < 0.6 else "camp_forge", WALL, taken)
	_open_pockets(g, func(c: Vector2i) -> bool: return _prop_kind(g, c) in ["anvil", "camp_forge", "brazier"])

## A deep gnome burrow: crystal-veined halls along one winding path, clusters of glowing crystal and glowcaps.
static func _geode(g, st: Dictionary, t: Vector2i, p: Dictionary, town: String) -> void:
	p.yards = []
	g.cells.fill(FLOOR)
	g.ground.fill(MapGenerator.G_CRYSTAL)
	_buildings(g, st, t, p, town, true)
	var path := _wind(g, st, t, "geodepaths", 0.2)
	for c in path:
		g.gset(c, MapGenerator.G_FLAG)
		g.keep_clear[c] = true
	var taken := {}
	var k := 0
	for c in path:
		k += 1
		for d in N4:
			var q: Vector2i = c + d
			if path.has(q) or not _free(g, p, q, taken) or q.x < 1 or q.y < 1 or q.x > T - 2 or q.y > T - 2:
				continue
			if k % 11 == 0:
				_deco(g, q, "lamp", WALL, taken)
			break
	for y in range(1, T - 1):
		for x in range(1, T - 1):
			var c := Vector2i(x, y)
			if not _free(g, p, c, taken) or _next_to_path(g, c):
				continue
			var r: float = g.rng.randf()
			if r < 0.08:
				_deco(g, c, "crystal", WALL, taken)
			elif r < 0.13:
				_deco(g, c, "stalagmite", WALL, taken)
			elif r < 0.17:
				_deco(g, c, "glowcap", -1, taken)
	_open_pockets(g, func(c: Vector2i) -> bool: return _prop_kind(g, c) in ["crystal", "stalagmite", "lamp"])

# ---------------------------------------------------------------- the elven grove

static func _grove(g, st: Dictionary, t: Vector2i, p: Dictionary, town: String) -> void:
	p.yards = []
	g.cells.fill(FLOOR)
	g.ground.fill(MapGenerator.G_GRASS)
	_buildings(g, st, t, p, town, true)
	# Paths: winding, from every gate to the town's middle, then from every door to the nearest path.
	var noise := FastNoiseLite.new()
	noise.seed = hash([Adventure._seed(st), t.x, t.y, "grovepaths"])
	noise.frequency = 0.15
	var cost := PackedInt32Array()
	cost.resize(T * T)
	for y in T:
		for x in T:
			var c := Vector2i(x, y)
			if g._at(c) == WALL:
				cost[y * T + x] = -1
			else:
				cost[y * T + x] = 1 + int((noise.get_noise_2d(x, y) * 0.5 + 0.5) * 4.0) + (3 if g._near(c, WALL, 1) else 0)
	var path := {}
	var centre := Vector2i(19, 19) if cost[19 * T + 19] >= 0 else _nearest_open(cost, Vector2i(19, 19))
	var srch := _search([centre.y * T + centre.x], cost)
	for gc in gate_cells():
		_walk_back(srch.par, gc.y * T + gc.x, path)
	var doors: Array = []
	for k in g.keep_clear:
		doors.append(k)   # the doorsteps building() marked
	for d in doors:
		var di: int = d.y * T + d.x
		if path.has(d) or cost[di] < 0:
			continue
		var srcs: Array = []
		for c in path:
			srcs.append(c.y * T + c.x)
		var s2 := _search(srcs, cost)
		_walk_back(s2.par, di, path)
	for c in path:
		g.gset(c, MapGenerator.G_DIRT)
		g.keep_clear[c] = true
	# Giant trees with platforms round them, stairs up from the path.
	var taken := {}
	var placed := 0
	for tries in 60:
		if placed >= 3:
			break
		var c := Vector2i(g.rng.randi_range(3, T - 6), g.rng.randi_range(3, T - 6))
		var deck := Rect2i(c - Vector2i(1, 1), Vector2i(4, 4))
		var ok := true
		# The deck may cross a path (it is floor); the trunk never stands on one.
		for y in range(deck.position.y, deck.end.y):
			for x in range(deck.position.x, deck.end.x):
				var q := Vector2i(x, y)
				var trunk := Rect2i(c, Vector2i(2, 2)).has_point(q)
				if g._at(q) != FLOOR or _inside_building(p, q) or taken.has(q) or _prop_at(g, q) or (trunk and (g.keep_clear.has(q) or g._near(q, WALL, 1))):
					ok = false
		if not ok:
			continue
		for y in range(deck.position.y, deck.end.y):
			for x in range(deck.position.x, deck.end.x):
				g.gset(Vector2i(x, y), MapGenerator.G_LEAF)
				taken[Vector2i(x, y)] = true
		g._fill_rect(Rect2i(c, Vector2i(2, 2)), WALL)
		g.prop("tree", c.x, c.y, 2, 2)
		g.prop("stairs", deck.position.x, deck.end.y - 1)
		p.platforms.append({"rect": deck, "height": 10})
		placed += 1
	# Old trees everywhere else, thick where the woods are, never on a path or a doorstep.
	var woods := FastNoiseLite.new()
	woods.seed = hash([Adventure._seed(st), t.x, t.y, "grovewoods"])
	woods.frequency = 0.12
	for y in range(1, T - 1):
		for x in range(1, T - 1):
			var c := Vector2i(x, y)
			if not _free(g, p, c, taken) or g._near(c, WALL, 1) and g.rng.randf() < 0.85:
				continue
			var dens := 0.25 + 0.4 * (woods.get_noise_2d(x, y) * 0.5 + 0.5)
			if g.rng.randf() < dens and (not _next_to_path(g, c) or g.rng.randf() < 0.4):
				g._put(c, WALL)
				g.prop("tree", x, y)
			elif g.rng.randf() < 0.04:
				g.prop("flowers", x, y)
	# Nothing walled in: any open square the gates can't reach loses the trees round it.
	if Adventure.gen(st) >= Feywild.GEN:
		_moon_plaza(g, p, MapGenerator.G_LEAF)
	else:
		_open_pockets(g)

## The town's middle cleared for a moon-gate (Feywild: it stands on town-local square 19,19; the gate and a ring
## round it are never built on). The gate counts as a wall while the gates' reach is checked, so nothing is walled
## in by it. Ends the layout (it runs _open_pockets).
static func _moon_plaza(g, p: Dictionary, ground: int, removable := Callable()) -> void:
	var mid := Vector2i(19, 19)
	for dy in range(-3, 4):
		for dx in range(-3, 4):
			var q := mid + Vector2i(dx, dy)
			if Vector2(dx, dy).length() > 2.9 or _inside_building(p, q):
				continue
			g._put(q, FLOOR)
			g.gset(q, ground)
			g.keep_clear[q] = true
			g.props = g.props.filter(func(pr): return not Rect2i(int(pr.x), int(pr.y), int(pr.get("w", 1)), int(pr.get("h", 1))).has_point(q))
	p.platforms = p.platforms.filter(func(pl): return not Rect2i(pl.rect).grow(1).has_point(mid))
	g._put(mid, WALL)
	_open_pockets(g, removable)
	g._put(mid, FLOOR)

## A town of the Feywild's peoples (world generation 10): kind "court" (eladrin), "revel" (satyr), "hollow"
## (forest gnome) or "bower" (fairy). Bright fey meadow, the people's buildings on the usual lots, winding walks.
static func _fey_town(g, st: Dictionary, t: Vector2i, p: Dictionary, town: String, kind: String) -> void:
	p.yards = []
	g.cells.fill(FLOOR)
	g.ground.fill(MapGenerator.G_FEY)
	var hut: Array = {"court": [], "revel": [5, 6, 5, 6], "hollow": [5, 6, 5, 6], "bower": [5, 6, 5, 6]}[kind]
	_buildings(g, st, t, p, town, kind != "court", false, hut)
	var walk: int = {"court": MapGenerator.G_FLAG, "revel": MapGenerator.G_DIRT, "hollow": MapGenerator.G_LEAF, "bower": MapGenerator.G_BLOOM}[kind]
	var path := _wind(g, st, t, "fey" + kind, 0.15)
	for c in path:
		g.gset(c, walk)
		g.keep_clear[c] = true
	var taken := {}
	# The yards: fountains and statues at court, bonfire rings ringed with barrels at a revel, a giant mushroom in
	# a hollow, a dewpond fountain in a bower.
	for y_ in p.yards:
		var yr: Rect2i = Rect2i(y_).grow(-1)
		var c := yr.get_center()
		if not _free(g, p, c, taken):
			continue
		match kind:
			"court": _deco(g, c, "fountain" if g.rng.randf() < 0.5 else "statue", WALL, taken)
			"revel":
				_deco(g, c, "firepit", EngineBase.DIFFICULT, taken)
				for d in [Vector2i(2, 0), Vector2i(-2, 0), Vector2i(0, 2), Vector2i(0, -2)]:
					if yr.has_point(c + d) and _free(g, p, c + d, taken):
						_deco(g, c + d, "barrel" if g.rng.randf() < 0.6 else "bench", WALL, taken)
			"hollow": _deco(g, c, "giant_mushroom", WALL, taken)
			"bower": _deco(g, c, "fountain", WALL, taken)
	# Lamps along the walks (court and hollow; fairies have glowflowers, satyrs their fires).
	if kind in ["court", "hollow"]:
		var k := 0
		for c in path:
			k += 1
			if k % 13 != 0:
				continue
			for d in N4:
				var q: Vector2i = c + d
				if not path.has(q) and _open(g, p, q, taken):
					_deco(g, q, "lamp", WALL, taken)
					break
	var woods := FastNoiseLite.new()
	woods.seed = hash([Adventure._seed(st), t.x, t.y, "feywoods"])
	woods.frequency = 0.12
	var trees: float = {"court": 0.14, "revel": 0.07, "hollow": 0.3, "bower": 0.05}[kind]
	for y in range(1, T - 1):
		for x in range(1, T - 1):
			var c := Vector2i(x, y)
			if not _free(g, p, c, taken) or _next_to_path(g, c) or (g._near(c, WALL, 1) and g.rng.randf() < 0.8):
				continue
			var r: float = g.rng.randf()
			var dens := trees * (0.6 + 0.8 * (woods.get_noise_2d(x, y) * 0.5 + 0.5))
			if r < dens:
				_deco(g, c, "tree", WALL, taken)
			elif kind == "hollow" and r < dens + 0.05:
				_deco(g, c, "giant_mushroom" if g.rng.randf() < 0.4 else "mushroom", WALL if g.rng.randf() < 0.4 else -1, taken)
			elif kind == "bower" and r < dens + 0.16:
				_deco(g, c, "glowflower" if g.rng.randf() < 0.25 else "flowers", -1, taken)
			elif kind == "revel" and r < dens + 0.02:
				_deco(g, c, "tent", WALL, taken)
			elif r < dens + 0.05:
				_deco(g, c, "flowers", -1, taken)
	var removable := func(c: Vector2i) -> bool: return _prop_kind(g, c) in ["tree", "giant_mushroom", "mushroom", "lamp", "statue", "fountain", "barrel", "bench", "tent"] 		and c.x > 0 and c.y > 0 and c.x < T - 1 and c.y < T - 1
	if kind == "court":
		_moon_plaza(g, p, MapGenerator.G_FLAG, removable)
	else:
		_open_pockets(g, removable)

static func _next_to_path(g, c: Vector2i) -> bool:
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if g.keep_clear.has(c + d):
			return true
	return false

static func _nearest_open(cost: PackedInt32Array, c: Vector2i) -> Vector2i:
	for r in range(1, 20):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var q := c + Vector2i(dx, dy)
				if q.x >= 0 and q.y >= 0 and q.x < T and q.y < T and cost[q.y * T + q.x] >= 0:
					return q
	return c

## Cheapest ways from `sources` (cell indices) over `cost` (-1 = no way), by bucketed Dijkstra:
## {"dist", "par"} (par[i] = the cell it came from; a source is its own).
static func _search(sources: Array, cost: PackedInt32Array) -> Dictionary:
	var n := T * T
	var dist := PackedInt32Array()
	dist.resize(n)
	dist.fill(1 << 30)
	var par := PackedInt32Array()
	par.resize(n)
	par.fill(-1)
	var buckets := {0: []}
	var queued := 0
	for s in sources:
		dist[s] = 0
		par[s] = s
		buckets[0].append(s)
		queued += 1
	var d := 0
	while queued > 0:
		if not buckets.has(d):
			d += 1
			continue
		var arr: Array = buckets[d]
		buckets.erase(d)
		queued -= arr.size()
		for i in arr:
			if dist[i] != d:
				continue
			var x: int = i % T
			var y: int = i / T
			for nb in [i - 1 if x > 0 else -1, i + 1 if x < T - 1 else -1, i - T if y > 0 else -1, i + T if y < T - 1 else -1]:
				if nb < 0 or cost[nb] < 0:
					continue
				var nd: int = d + cost[nb]
				if nd < dist[nb]:
					dist[nb] = nd
					par[nb] = i
					if not buckets.has(nd):
						buckets[nd] = []
					buckets[nd].append(nb)
					queued += 1
		d += 1
	return {"dist": dist, "par": par}

## Mark the way from cell index `i` back to a source (or to a square already on the path) as path.
static func _walk_back(par: PackedInt32Array, i: int, path: Dictionary) -> void:
	if par[i] < 0:
		return
	var guard := 0
	while guard < T * T:
		guard += 1
		var c := Vector2i(i % T, i / T)
		if path.has(c):
			return
		path[c] = true
		if par[i] == i:
			return
		i = par[i]

## Clear the trees round any open square the gates can't reach (`removable`: which walls may go, a tree by default;
## its props go with it).
static func _open_pockets(g, removable := Callable()) -> void:
	if not removable.is_valid():
		removable = func(c: Vector2i) -> bool: return _is_tree(g, c)
	for pass_ in 4:
		var seen := {}
		var q: Array = []
		for gc in gate_cells():
			if g._at(gc) != WALL:
				seen[gc] = true
				q.append(gc)
		var k := 0
		while k < q.size():
			var c: Vector2i = q[k]
			k += 1
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var nb: Vector2i = c + d
				if g._in(nb) and not seen.has(nb) and g._at(nb) != WALL:
					seen[nb] = true
					q.append(nb)
		var cut := false
		for y in T:
			for x in T:
				var c := Vector2i(x, y)
				if g._at(c) != WALL and not seen.has(c):
					for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
						var nb: Vector2i = c + d
						if g._in(nb) and g._at(nb) == WALL and removable.call(nb):
							g._put(nb, FLOOR)
							g.props = g.props.filter(func(pr): return not (int(pr.get("w", 1)) == 1 and int(pr.x) == nb.x and int(pr.y) == nb.y))
							cut = true
		if not cut:
			return

static func _is_tree(g, c: Vector2i) -> bool:
	for pr in g.props:
		if str(pr.k) == "tree" and int(pr.x) == c.x and int(pr.y) == c.y and int(pr.get("w", 1)) == 1:
			return true
	return false

# ================================================================ world generation 6: six more peoples

const BADLANDS := 25   # MapGenerator.G_BIOME + the "badlands" theme
const RUINS := 24      # + the "ruins" theme
const SWAMP := 23      # + the "swamp" theme
const N4 := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

## The lanes in from every gate to the ring (_lane_cells), floored with `mat` and kept clear.
static func _lanes(g, mat: int) -> Dictionary:
	var lanes := _lane_cells()
	for c in lanes:
		g._put(c, FLOOR)
		g.gset(c, mat)
		g.keep_clear[c] = true
	return lanes

## A wall all round the town (ground `mat` under it), open at the gates, gateposts beside each gate. `broken`
## (0..1): that share of it has fallen to rubble (difficult ground).
static func _ring_wall(g, mat: int, broken := 0.0, posts := true) -> void:
	var gates := {}
	for c in gate_cells():
		gates[c] = true
	var done := {}
	for i in T:
		for c in [Vector2i(i, 0), Vector2i(i, T - 1), Vector2i(0, i), Vector2i(T - 1, i)]:
			if gates.has(c) or done.has(c):
				continue
			done[c] = true
			g.gset(c, mat)
			if broken > 0.0 and g.rng.randf() < broken:
				g._put(c, EngineBase.DIFFICULT)
				g.prop("rubble", c.x, c.y)
			else:
				g._put(c, WALL)
	if posts:
		for m in [8, 11, 28, 31]:
			for c in [Vector2i(m, 0), Vector2i(m, T - 1), Vector2i(0, m), Vector2i(T - 1, m)]:
				g.prop("gatepost", c.x, c.y)

## A square of open floor, free of buildings, props, lanes and doorsteps, and not beside a wall.
static func _open(g, p: Dictionary, c: Vector2i, taken: Dictionary) -> bool:
	return c.x > 0 and c.y > 0 and c.x < T - 1 and c.y < T - 1 and _free(g, p, c, taken) and not g._near(c, WALL, 1)

## Put prop `k` on square c (an obstacle when `cell` is WALL, rough ground when DIFFICULT, else only drawn).
static func _deco(g, c: Vector2i, k: String, cell := -1, taken := {}) -> void:
	if cell >= 0:
		g._put(c, cell)
	g.prop(k, c.x, c.y)
	taken[c] = true

## Winding paths like the elves' (_grove): from every gate to the town's middle, then from every door to the
## nearest path, over a seeded noise so they wander. Returns the path squares.
static func _wind(g, st: Dictionary, t: Vector2i, salt: String, freq: float) -> Dictionary:
	var noise := FastNoiseLite.new()
	noise.seed = hash([Adventure._seed(st), t.x, t.y, salt])
	noise.frequency = freq
	var cost := PackedInt32Array()
	cost.resize(T * T)
	for y in T:
		for x in T:
			var c := Vector2i(x, y)
			if g._at(c) == WALL:
				cost[y * T + x] = -1
			else:
				cost[y * T + x] = 1 + int((noise.get_noise_2d(x, y) * 0.5 + 0.5) * 4.0) + (3 if g._near(c, WALL, 1) else 0)
	var path := {}
	var centre := Vector2i(19, 19) if cost[19 * T + 19] >= 0 else _nearest_open(cost, Vector2i(19, 19))
	var srch := _search([centre.y * T + centre.x], cost)
	for gc in gate_cells():
		_walk_back(srch.par, gc.y * T + gc.x, path)
	var doors: Array = g.keep_clear.keys()
	for d in doors:
		var di: int = d.y * T + d.x
		if path.has(d) or cost[di] < 0:
			continue
		var srcs: Array = []
		for c in path:
			srcs.append(c.y * T + c.x)
		_walk_back(_search(srcs, cost).par, di, path)
	return path

# ---------------------------------------------------------------- the halfling burrows

static func _burrows(g, st: Dictionary, t: Vector2i, p: Dictionary, town: String) -> void:
	p.yards = []
	g.cells.fill(FLOOR)
	g.ground.fill(MapGenerator.G_GRASS)
	_lanes(g, MapGenerator.G_DIRT)
	# A hedgerow all round (a hedge is a wall on grass), open at the gates.
	_ring_wall(g, MapGenerator.G_GRASS, 0.0, false)
	_buildings(g, st, t, p, town, false)
	var taken := {}
	# The millpond beside the mill.
	for b in p.built:
		if str(b[0]) == "mill":
			_pond(g, p, b[1], taken)
	# Vegetable gardens: rows of crops in the yards and on the spare ground of every lot.
	var plots: Array = p.yards.duplicate()
	for rel in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
		for lot in LOTS:
			plots.append(_lot(rel, lot[0]))
	for pl in plots:
		var r: Rect2i = pl
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				var c := Vector2i(x, y)
				if not _open(g, p, c, taken) or g.ground[y * T + x] != MapGenerator.G_GRASS:
					continue
				if g.rng.randf() < 0.7:
					g.gset(c, MapGenerator.G_DIRT)
					if y % 2 == 0:
						_deco(g, c, "plant", EngineBase.DIFFICULT, taken)
	# Fruit trees, flowers, hay and a well on the green.
	for i in 90:
		var c := Vector2i(g.rng.randi_range(1, T - 2), g.rng.randi_range(1, T - 2))
		if not _open(g, p, c, taken):
			continue
		var r: float = g.rng.randf()
		if r < 0.4:
			_deco(g, c, "tree", WALL, taken)
		elif r < 0.8:
			_deco(g, c, "flowers", -1, taken)
		elif r < 0.95:
			_deco(g, c, "hay", EngineBase.DIFFICULT, taken)
		elif not p.has("well"):
			_deco(g, c, "well", WALL, taken)
			p.well = c
	_open_pockets(g)

## A millpond of up to 3 × 3 squares of water against one side of the mill (rect r).
static func _pond(g, p: Dictionary, r: Rect2i, taken: Dictionary) -> void:
	for side in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var at := r.get_center() + Vector2i(side.x * (r.size.x / 2 + 2), side.y * (r.size.y / 2 + 2))
		var pond := Rect2i(at - Vector2i(1, 1), Vector2i(3, 3))
		var ok := true
		for y in range(pond.position.y, pond.end.y):
			for x in range(pond.position.x, pond.end.x):
				var c := Vector2i(x, y)
				if not g._in(c) or c.x < 2 or c.y < 2 or c.x > T - 3 or c.y > T - 3 or not _free(g, p, c, taken) or _next_to_path(g, c):
					ok = false
		if not ok:
			continue
		for y in range(pond.position.y, pond.end.y):
			for x in range(pond.position.x, pond.end.x):
				g._put(Vector2i(x, y), EngineBase.WATER)
				taken[Vector2i(x, y)] = true
		p.pond = pond
		return

# ---------------------------------------------------------------- the gnome warren

static func _warren(g, st: Dictionary, t: Vector2i, p: Dictionary, town: String) -> void:
	p.yards = []
	g.cells.fill(FLOOR)
	g.ground.fill(ROCK)
	_buildings(g, st, t, p, town, true)
	# A chimney at a back corner of every domed workshop.
	for b in p.built:
		var r: Rect2i = b[1]
		g.prop("pillar", r.end.x - 1, r.position.y)
	# One winding cobbled street from every gate to the middle and every door.
	var path := _wind(g, st, t, "warrenpaths", 0.18)
	for c in path:
		g.gset(c, MapGenerator.G_COBBLE)
		g.keep_clear[c] = true
	var taken := {}
	# Lamps, barrels, crates and kettles along the street.
	var k := 0
	for c in path:
		k += 1
		for d in N4:
			var q: Vector2i = c + d
			if path.has(q) or not _free(g, p, q, taken) or q.x < 1 or q.y < 1 or q.x > T - 2 or q.y > T - 2:
				continue
			if k % 9 == 0:
				_deco(g, q, "lamp", WALL, taken)
			elif k % 9 == 4 and g.rng.randf() < 0.5:
				_deco(g, q, ["barrel", "crate", "cauldron"][g.rng.randi() % 3], WALL, taken)
			break
	# Boulders and mushrooms on the hillside between the workshops.
	for y in range(1, T - 1):
		for x in range(1, T - 1):
			var c := Vector2i(x, y)
			if not _free(g, p, c, taken) or _next_to_path(g, c):
				continue
			var r: float = g.rng.randf()
			if r < 0.13:
				_deco(g, c, "stone", WALL, taken)
			elif r < 0.16:
				_deco(g, c, "mushroom", -1, taken)
	_open_pockets(g, func(c: Vector2i) -> bool: return _prop_kind(g, c) in ["stone", "barrel", "crate", "cauldron", "lamp"])

## The kind of the one-square prop on c ("" when none).
static func _prop_kind(g, c: Vector2i) -> String:
	for pr in g.props:
		if int(pr.x) == c.x and int(pr.y) == c.y and int(pr.get("w", 1)) == 1:
			return str(pr.k)
	return ""

# ---------------------------------------------------------------- the orc stronghold

static func _stronghold(g, st: Dictionary, t: Vector2i, p: Dictionary, town: String) -> void:
	p.yards = []
	g.cells.fill(FLOOR)
	g.ground.fill(BADLANDS)
	_lanes(g, MapGenerator.G_DIRT)
	_ring_wall(g, MapGenerator.G_DIRT)
	# Trophies on the palisade: skulls on poles every few logs.
	for i in range(3, T - 3, 5):
		for c in [Vector2i(i, 0), Vector2i(i, T - 1), Vector2i(0, i), Vector2i(T - 1, i)]:
			if g._at(c) == WALL and not _prop_at(g, c):
				g.prop("trophy", c.x, c.y)
	_buildings(g, st, t, p, town, false, false, [5, 6, 5, 5])
	var taken := {}
	# The fighting pit: a sand floor inside a ring of posts, benches round it.
	if p.has("pit"):
		var pr: Rect2i = Rect2i(p.pit).grow(-1)
		p.pit = pr
		for y in range(pr.position.y, pr.end.y):
			for x in range(pr.position.x, pr.end.x):
				g._put(Vector2i(x, y), FLOOR)
				g.gset(Vector2i(x, y), MapGenerator.G_SAND)
				g.keep_clear[Vector2i(x, y)] = true
		g.prop("ring", pr.position.x, pr.position.y, pr.size.x, pr.size.y)
		g.label(NameGen.place(g.rng, "pit", "orc"), pr.position.x + pr.size.x / 2.0, float(pr.position.y) + 0.5, "shop", "")
		var edge := pr.grow(1)
		for x in range(edge.position.x, edge.end.x):
			for y in [edge.position.y, edge.end.y - 1]:
				var c := Vector2i(x, y)
				if (x + y) % 3 == 0 and _free(g, p, c, taken) and not _next_to_path(g, c):
					_deco(g, c, "bench", -1, taken)
	# The war yard: training dummies, weapon racks and a firepit in the yards.
	for y_ in p.yards:
		var yr: Rect2i = Rect2i(y_).grow(-1)
		var c := yr.get_center()
		if _free(g, p, c, taken):
			_deco(g, c, "firepit", WALL, taken)
		for i in 4:
			var q := Vector2i(g.rng.randi_range(yr.position.x, yr.end.x - 1), g.rng.randi_range(yr.position.y, yr.end.y - 1))
			if _open(g, p, q, taken):
				_deco(g, q, "dummy" if i < 3 else "rack", WALL, taken)
	# Bones, firepits, trophy poles and scrubby hay about the huts.
	for i in 60:
		var c := Vector2i(g.rng.randi_range(1, T - 2), g.rng.randi_range(1, T - 2))
		if not _open(g, p, c, taken):
			continue
		var r: float = g.rng.randf()
		if r < 0.3:
			_deco(g, c, "bones", -1, taken)
		elif r < 0.45:
			_deco(g, c, "trophy", WALL, taken)
		elif r < 0.55:
			_deco(g, c, "firepit", WALL, taken)
		elif r < 0.75:
			_deco(g, c, "hay", EngineBase.DIFFICULT, taken)
	_open_pockets(g, func(c: Vector2i) -> bool: return _prop_kind(g, c) in ["trophy", "firepit", "dummy", "rack"] and c.x > 0 and c.y > 0 and c.x < T - 1 and c.y < T - 1)

# ---------------------------------------------------------------- the dragonborn citadel

static func _citadel(g, st: Dictionary, t: Vector2i, p: Dictionary, town: String) -> void:
	p.yards = []
	g.cells.fill(FLOOR)
	g.ground.fill(ROCK)
	_lanes(g, MapGenerator.G_FLAG)
	_ring_wall(g, MapGenerator.G_FLAG)
	# A tower at every corner of the curtain wall.
	for o in [Vector2i(0, 0), Vector2i(T - 4, 0), Vector2i(0, T - 4), Vector2i(T - 4, T - 4)]:
		for y in 4:
			for x in 4:
				g._put(o + Vector2i(x, y), WALL)
				g.gset(o + Vector2i(x, y), MapGenerator.G_FLAG)
	_buildings(g, st, t, p, town, false, false, [6, 7, 6, 7])
	var clan := Adventure.clan_colour(st, t)
	p.clan = clan
	var banner := func(c: Vector2i) -> void:
		g.prop("banner", c.x, c.y)
		g.props[g.props.size() - 1].color = str(clan.hex)
	# The clan's banners: either side of the ancestors' hall and on the corner towers.
	for site in p.sites:
		if str(site.kind) == "ancestors":
			var r: Rect2i = site.rect
			banner.call(r.position)
			banner.call(Vector2i(r.end.x - 1, r.position.y))
			banner.call(Vector2i(r.position.x, r.end.y - 1))
			banner.call(r.end - Vector2i(1, 1))
	for c in [Vector2i(3, 3), Vector2i(T - 4, 3), Vector2i(3, T - 4), Vector2i(T - 4, T - 4)]:
		banner.call(c)
	var taken := {}
	# Statues of the ancestors and braziers in the courtyards.
	for y_ in p.yards:
		var c := Rect2i(y_).get_center()
		if _free(g, p, c, taken):
			_deco(g, c, "statue", WALL, taken)
	var k := 0
	var lanes := _lane_cells()
	for c in lanes:
		for d in N4:
			var q: Vector2i = c + d
			k += 1
			if k % 23 == 0 and _open(g, p, q, taken) and not lanes.has(q):
				_deco(g, q, "brazier" if g.rng.randf() < 0.6 else "statue", WALL, taken)
	_open_pockets(g, func(c: Vector2i) -> bool: return _prop_kind(g, c) in ["statue", "brazier"])

# ---------------------------------------------------------------- the tiefling enclave

static func _enclave(g, st: Dictionary, t: Vector2i, p: Dictionary, town: String) -> void:
	p.yards = []
	g.cells.fill(FLOOR)
	g.ground.fill(RUINS)
	var lanes := _lanes(g, MapGenerator.G_COBBLE)
	# The old city's wall, a third of it fallen.
	_ring_wall(g, MapGenerator.G_COBBLE, 0.3, false)
	_buildings(g, st, t, p, town, false)
	var taken := {}
	# Stalls before the night market's door.
	for site in p.sites:
		if str(site.kind) == "night_market":
			var r: Rect2i = Rect2i(site.rect).grow(2)
			var n := 0
			for y in range(r.position.y, r.end.y):
				for x in range(r.position.x, r.end.x):
					var c := Vector2i(x, y)
					if n < 3 and _open(g, p, c, taken) and not _next_to_path(g, c):
						_deco(g, c, "stall", EngineBase.DIFFICULT, taken)
						n += 1
	# Lamps along the alleys.
	var k := 0
	for c in lanes:
		for d in N4:
			var q: Vector2i = c + d
			if lanes.has(q):
				continue
			k += 1
			if k % 7 == 0 and _open(g, p, q, taken):
				_deco(g, q, "lamp", WALL, taken)
	# What is left of the old city: broken wall stubs, rubble, urns and the odd dead tree.
	var stubs := {}
	for i in 26:
		var c := Vector2i(g.rng.randi_range(2, T - 3), g.rng.randi_range(2, T - 3))
		var d: Vector2i = N4[g.rng.randi() % 4]
		var ln: int = g.rng.randi_range(2, 4)
		var ok := true
		for j in ln:
			var q: Vector2i = c + d * j
			if not _open(g, p, q, taken) or _next_to_path(g, q):
				ok = false
		if not ok:
			continue
		for j in ln:
			var q: Vector2i = c + d * j
			g._put(q, WALL)
			g.gset(q, MapGenerator.G_COBBLE)
			stubs[q] = true
			taken[q] = true
	for i in 70:
		var c := Vector2i(g.rng.randi_range(1, T - 2), g.rng.randi_range(1, T - 2))
		if not _free(g, p, c, taken):
			continue
		var r: float = g.rng.randf()
		if r < 0.55:
			_deco(g, c, "rubble", EngineBase.DIFFICULT, taken)
		elif r < 0.7:
			_deco(g, c, "urn", -1, taken)
		elif r < 0.8 and not g._near(c, WALL, 1):
			_deco(g, c, "tree", WALL, taken)
	_open_pockets(g, func(c: Vector2i) -> bool: return stubs.has(c) or _prop_kind(g, c) in ["tree", "lamp"])

# ---------------------------------------------------------------- the lizardfolk stilt village

static func _stilts(g, st: Dictionary, t: Vector2i, p: Dictionary, town: String) -> void:
	p.yards = []
	g.cells.fill(EngineBase.WATER)
	g.ground.fill(SWAMP)
	# Plank causeways in from the gates, and a plank deck on stilts under every lot.
	_lanes(g, MapGenerator.G_PLANK)
	for rel in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
		for lot in LOTS:
			var r := _lot(rel, lot[0])
			g._fill_rect(r, FLOOR)
			for y in range(r.position.y, r.end.y):
				for x in range(r.position.x, r.end.x):
					g.gset(Vector2i(x, y), MapGenerator.G_PLANK)
	_buildings(g, st, t, p, town, false, false, [5, 6, 5, 5])
	var taken := {}
	# The hatchery: a mud mound of eggs on the decks nearest the south-east chunk's middle.
	var spots: Array = []
	for y in range(1, T - 1):
		for x in range(1, T - 1):
			var c := Vector2i(x, y)
			if _free(g, p, c, taken) and not _next_to_path(g, c):
				spots.append(c)
	spots.sort_custom(func(a, b): return (a - Vector2i(30, 30)).length_squared() < (b - Vector2i(30, 30)).length_squared())
	for c in spots.slice(0, 5):
		g.gset(c, MapGenerator.G_DIRT)
		_deco(g, c, "eggs", EngineBase.DIFFICULT, taken)
		p.hatchery = c
	# A shrine by the shaman's hut, and reeds in the water.
	for site in p.sites:
		if str(site.kind) == "shaman":
			var r: Rect2i = Rect2i(site.rect).grow(1)
			for c in [r.position, Vector2i(r.end.x - 1, r.position.y), Vector2i(r.position.x, r.end.y - 1), r.end - Vector2i(1, 1)]:
				if _free(g, p, c, taken):
					_deco(g, c, "shrine", WALL, taken)
					break
	for i in 120:
		var c := Vector2i(g.rng.randi_range(1, T - 2), g.rng.randi_range(1, T - 2))
		if g._at(c) == EngineBase.WATER and not taken.has(c):
			_deco(g, c, "plant", -1, taken)
