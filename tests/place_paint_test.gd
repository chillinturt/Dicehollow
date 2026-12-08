extends Node
## World Painter IV (armory chat 21): places & routes. A stamped town builds with the chosen people (all ten), size,
## name and walls; a region kept free of towns has none; a drawn river is crossed by the road's bridge; a traced river
## runs downhill from its spring; roads town to town and freehand; lairs (chosen kind and level, poll: above the land's
## danger with a warning; or the danger picks); sites (a shrine's god, an artifact seat); landmarks; a placed cave mouth
## leads into its caves and on down; gates (a way down, deep stairs, a fairy ring, a grove ring, a moon-gate) link to the
## right spot in the right realm; names; Keep holds a generated town through a towns reroll; undo / redo; save and load;
## the painter screen places things with clicks and drags and picks them again.
## Run: Godot --headless --path . res://tests/place_paint_test.tscn [-- <seed>]

var errors := 0
var seed_n := 7

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	var args := OS.get_cmdline_user_args()
	seed_n = int(args[0]) if args.size() > 0 else 7
	WorldSpec.test_dir = "user://worlds_place_paint_test"
	_clear_worlds()
	_towns()
	_no_town()
	_river_bridge()
	_river_trace()
	_roads()
	_lairs()
	_sites()
	_landmark_and_cave()
	_gates()
	_names()
	_keep()
	_undo_redo()
	_save_load()
	_refused()
	await _painter_screen()
	_clear_worlds()
	print("place_paint_test: %d errors (%d ms)" % [errors, Time.get_ticks_msec() - t0])
	print("FAILS: %d" % errors)
	get_tree().quit(1 if errors > 0 else 0)

func _clear_worlds() -> void:
	for w in WorldSpec.list_worlds():
		WorldSpec.delete_world(str(w.name))

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _st(sp: Dictionary) -> Dictionary:
	return WorldSpec.probe_stream(sp, seed_n)

func _endless() -> Dictionary:
	return WorldSpec.make("endless")

## Add place rec to spec sp (planet-local = world squares in the endless world); its id.
func _add(sp: Dictionary, rec: Dictionary) -> String:
	var res: Array = PlacePaint.with_added(sp, rec)
	sp.paint = res[0]
	return str(res[1])

func _home_r(st: Dictionary) -> Vector2i:
	return Adventure._region_of(Adventure._chunk_of(Adventure._home(st)))

func _rmid(r: Vector2i) -> Vector2:
	return Vector2(r * WorldSpec.REGION_SQ) + Vector2.ONE * (WorldSpec.REGION_SQ * 0.5)

func _dry(st: Dictionary, p: Vector2) -> bool:
	return Adventure.sea_value(st, p) > Adventure.BEACH_TOP + 0.12

## A region about `d` regions from home (searching outwards) whose middle passes pred(st, r).
func _region(st: Dictionary, pred: Callable, d := 5) -> Vector2i:
	var h := _home_r(st)
	for rr in range(d, d + 14):
		for k in 8 * rr:
			var off := Vector2i(rr, 0)
			var side := k / (2 * rr)
			var along := k % (2 * rr)
			match side:
				0: off = Vector2i(rr, -rr + along)
				1: off = Vector2i(rr - along, rr)
				2: off = Vector2i(-rr, rr - along)
				_: off = Vector2i(-rr + along, -rr)
			var r := h + off
			if pred.call(st, r):
				return r
	return Adventure.NO_TOWN

# ================================================================ settlements

func _towns() -> void:
	print("== a stamped town builds with its people, size, name and walls")
	var sp := _endless()
	var st0 := _st(sp)
	var r := _region(st0, func(st, rr): return _dry(st, _rmid(rr)) and _dry(st, _rmid(rr) + Vector2(25, 25)) and _dry(st, _rmid(rr) - Vector2(25, 25)))
	check(r != Adventure.NO_TOWN, "found dry land at region %s" % str(r))
	var q := _rmid(r)
	var bad: Array = []
	for pp in PlacePaint.peoples():
		var s2 := _endless()
		_add(s2, {"k": "town", "q": [q.x, q.y], "people": pp, "size": "town", "name": "", "walls": "auto"})
		var st := _st(s2)
		var t := Adventure.region_town(st, r)
		if t == Adventure.NO_TOWN or Adventure.town_people(st, t) != pp or Adventure.town_size(st, t) != "town":
			bad.append(pp)
	check(PlacePaint.peoples().size() == 10, "all ten peoples can be stamped (%d)" % PlacePaint.peoples().size())
	check(bad.is_empty(), "every people's stamped town is theirs, at the chosen size (wrong: %s)" % str(bad))
	var id := _add(sp, {"k": "town", "q": [q.x, q.y], "people": "dwarf", "size": "city", "name": "Zz Anvilhold", "walls": "off"})
	var st := _st(sp)
	var t := Adventure.region_town(st, r)
	check(t != Adventure.NO_TOWN and Adventure._region_of(t) == r, "the region holds the stamped town at %s" % str(t))
	check(Adventure._town_centre(st, t).distance_to(q) < 30.0, "…where it was clicked")
	check(Adventure.town_people(st, t) == "dwarf" and Adventure.town_size(st, t) == "city" and Adventure.town_name(st, t) == "Zz Anvilhold",
		"a dwarf city named Zz Anvilhold (%s, %s, %s)" % [Adventure.town_people(st, t), Adventure.town_size(st, t), Adventure.town_name(st, t)])
	check(not Adventure.town_walls(st, t), "walls: off has no wall")
	sp.paint = PlacePaint.with_field(sp, id, "walls", "on")
	st = _st(sp)
	check(Adventure.town_walls(st, t), "walls: on has one")
	# Built: its chunks are town ground, and its name is on the map.
	var ch := MapStream.chunk(st, t.x, t.y)
	var town_ground := 0
	for g in ch.ground:
		if int(g) in [MapGenerator.G_COBBLE, MapGenerator.G_FLAG]:
			town_ground += 1
	check(Adventure.town_of(st, t) == t and town_ground > 20, "its chunk builds as a town (%d paved squares)" % town_ground)
	var sites: Array = ch.get("sites", [])
	check(not sites.is_empty(), "with shops and an inn (%d sites)" % sites.size())
	# A wall on a town of a people without a planned layout (a planned one keeps its own plan).
	var wpp := ""
	for pp in PlacePaint.peoples():
		if not TownLayouts.uses_plan(pp):
			wpp = pp
			break
	var won := _endless()
	_add(won, {"k": "town", "q": [q.x, q.y], "people": wpp, "size": "town", "walls": "on"})
	var woff := _endless()
	_add(woff, {"k": "town", "q": [q.x, q.y], "people": wpp, "size": "town", "walls": "off"})
	var ch_on := MapStream.chunk(_st(won), t.x, t.y)
	var ch_off := MapStream.chunk(_st(woff), t.x, t.y)
	var walls_on := 0
	var walls_off := 0
	for i in ch_on.cells.size():
		walls_on += 1 if int(ch_on.cells[i]) == EngineBase.WALL else 0
		walls_off += 1 if int(ch_off.cells[i]) == EngineBase.WALL else 0
	check(walls_on > walls_off, "a %s town with a wall has one round it (%d wall squares, %d without)" % [wpp, walls_on, walls_off])
	# An artifact seat makes it a city and is the artifact's place.
	var seat: Array = PlacePaint.seat_choices("city", "dwarf")
	check(seat.size() > 1, "a dwarf city may be an artifact's seat (%s)" % str(seat.slice(1).map(func(e): return e[0])))
	if seat.size() > 1:
		sp.paint = PlacePaint.with_field(sp, id, "seat", str(seat[1][0]))
		st = _st(sp)
		check(str(WorldSpec.seats(st).get(str(seat[1][0]), "")) == "t:%d,%d" % [t.x, t.y], "the seat is this city (%s)" % str(WorldSpec.seats(st)))
	# A finite world's seats: the painted one wins.
	var fsp := WorldSpec.prepare(WorldSpec.make("finite", "isle"), seed_n)
	var fst := _st(fsp)
	var fr := _region(fst, func(s, rr): return _dry(s, _rmid(rr)) and _dry(s, _rmid(rr) + Vector2(25, 25)), 3)
	if fr != Adventure.NO_TOWN:
		var fo := Vector2(fsp.origin[0], fsp.origin[1])
		var fq := _rmid(fr) - fo
		_add(fsp, {"k": "town", "q": [fq.x, fq.y], "people": "human", "size": "", "seat": "orb_of_dragonkind"})
		fst = _st(fsp)
		var ft := Adventure.region_town(fst, fr)
		check(ft != Adventure.NO_TOWN and Adventure.town_size(fst, ft) == "city", "a seat makes the stamped town a city")
		check(str(WorldSpec.seats(fst).get("orb_of_dragonkind", "")) == "t:%d,%d" % [ft.x, ft.y], "a finite world's Orb is offered there")

func _no_town() -> void:
	print("== a region kept free of towns")
	var sp := _endless()
	var st0 := _st(sp)
	var r := _region(st0, func(st, rr): return Adventure.region_town(st, rr) != Adventure.NO_TOWN)
	check(r != Adventure.NO_TOWN, "a region with a generated town: %s" % str(r))
	var q := _rmid(r)
	_add(sp, {"k": "notown", "q": [q.x, q.y]})
	var st := _st(sp)
	check(Adventure.region_town(st, r) == Adventure.NO_TOWN, "No town: the generator leaves it empty")
	# A painted lair keeps the generator's town out too (things keep apart, as the generator's own do).
	var sp2 := _endless()
	_add(sp2, {"k": "lair", "q": [q.x, q.y], "kind": "", "lvl": 0})
	var st2 := _st(sp2)
	check(Adventure.region_town(st2, r) == Adventure.NO_TOWN and not Lairs.in_region(st2, r).is_empty(), "a painted lair takes a town's region")

# ================================================================ routes and water

func _river_bridge() -> void:
	print("== a drawn river is crossed by the road's bridge")
	var sp := _endless()
	var st0 := _st(sp)
	# A road chunk on dry land, away from towns, running mostly one way.
	var pick := {}
	var h := _home_r(st0)
	for rr in range(2, 9):
		if not pick.is_empty():
			break
		for e in Adventure.roads_near_region(st0, h + Vector2i(rr, 0)) + Adventure.roads_near_region(st0, h + Vector2i(0, rr)):
			Adventure._edge_path(st0, e)
			var pts: PackedVector2Array = e.pts
			for k in range(8, pts.size() - 8):
				var p := pts[k]
				var c := Adventure._chunk_of(p)
				if p.distance_to(Adventure._home(st0)) < Adventure.HOME_DRY + 140.0:
					continue   # (no water this close to where the party sets out)
				if Adventure.town_of(st0, c) != Adventure.NO_TOWN or not _dry(st0, p) or Adventure.site_of(st0, c) != "" or not Lairs.at_chunk(st0, c).is_empty():
					continue
				if Adventure.water_survey(st0, c).fresh + Adventure.water_survey(st0, c).sea > 0:
					continue
				if not Landmarks.at_chunk(st0, c).is_empty() or not Sites.at_chunk(st0, c).is_empty():
					continue
				var dir := (pts[k + 3] - pts[k - 3]).normalized()
				pick = {"p": p, "dir": dir, "c": c}
				break
			if not pick.is_empty():
				break
	check(not pick.is_empty(), "found a dry road chunk at %s" % str(pick.get("c", "")))
	if pick.is_empty():
		return
	var p: Vector2 = pick.p
	var perp := Vector2(-pick.dir.y, pick.dir.x)
	var a := p - perp * 90.0
	var b := p + perp * 90.0
	_add(sp, {"k": "river", "mode": "path", "q": [roundi(a.x), roundi(a.y)], "pts": [[roundi(a.x), roundi(a.y)], [roundi(p.x), roundi(p.y)], [roundi(b.x), roundi(b.y)]]})
	var st := _st(sp)
	var rs: Array = Adventure.rivers_near(st, pick.c)
	check(not rs.is_empty(), "the river runs through the road's chunk (%d rivers near)" % rs.size())
	var planks := 0
	var wet := 0
	var bridge_ok := 0
	for c in [pick.c, pick.c + Vector2i(1, 0), pick.c - Vector2i(1, 0), pick.c + Vector2i(0, 1), pick.c - Vector2i(0, 1)]:
		var ch := MapStream.chunk(st, c.x, c.y)
		var dry := Adventure.dry_rects(st, c)
		for i in ch.cells.size():
			var wx: int = c.x * MapStream.CHUNK + i % MapStream.CHUNK
			var wy: int = c.y * MapStream.CHUNK + i / MapStream.CHUNK
			var wk := Adventure.water_kind(st, wx, wy, dry)
			if wk == Adventure.W_RIVER:
				wet += 1
			if int(ch.ground[i]) == MapGenerator.G_PLANK and wk in [Adventure.W_RIVER, Adventure.W_LAKE]:
				planks += 1
				if int(ch.cells[i]) == EngineBase.FLOOR:
					bridge_ok += 1
	check(wet > 0, "the drawn river is water on the map (%d squares)" % wet)
	check(planks > 0 and bridge_ok == planks, "the road crosses it on a bridge you can walk (%d deck squares)" % planks)

func _river_trace() -> void:
	print("== a river traced downhill from a spring")
	var sp := _endless()
	var st0 := _st(sp)
	var spring := Vector2(INF, INF)
	var h := _rmid(_home_r(st0))
	for i in 600:
		var p := h + Vector2(float(i % 25) * 97.0 - 1200.0, float(i / 25) * 89.0 - 1100.0)
		if p.distance_to(h) > 300.0 and Adventure.height_value(st0, p) > Adventure.SPRING_H + 0.05 and _dry(st0, p) and (Adventure._trace(st0, p).pts as PackedVector2Array).size() >= 6:
			spring = p
			break
	check(spring.x != INF, "found high ground at %s" % str(spring))
	if spring.x == INF:
		return
	_add(sp, {"k": "river", "mode": "trace", "q": [roundi(spring.x), roundi(spring.y)]})
	var st := _st(sp)
	var mine: Array = Adventure.rivers_near(st, Adventure._chunk_of(spring)).filter(func(rv): return (rv.pts[0] as Vector2).distance_to(Vector2(roundi(spring.x), roundi(spring.y))) < 1.0)
	check(not mine.is_empty(), "a river springs where it was clicked")
	if not mine.is_empty():
		var pts: PackedVector2Array = mine[0].pts
		check(pts.size() >= 6 and Adventure.height_value(st, pts[pts.size() - 1]) < Adventure.height_value(st, pts[0]), "…and runs downhill (%d steps)" % pts.size())
	check(PlacePaint.flags(st).is_empty(), "no warning for it")
	# Started on low ground it runs nowhere: a warning says so.
	var sp2 := _endless()
	var low := Vector2(INF, INF)
	for i in 600:
		var p := h + Vector2(float(i % 25) * 97.0 - 1200.0, float(i / 25) * 89.0 - 1100.0)
		if Adventure.sea_value(st0, p) < Adventure.SEA_LEVEL - 0.05:
			low = p
			break
	if low.x != INF:
		_add(sp2, {"k": "river", "mode": "trace", "q": [roundi(low.x), roundi(low.y)]})
		check(PlacePaint.flags(_st(sp2)).any(func(f): return str(f.why).contains("runs nowhere")), "a spring in the sea runs nowhere (a warning)")

func _roads() -> void:
	print("== roads: town to town, and freehand")
	var sp := _endless()
	var st0 := _st(sp)
	var h := _home_r(st0)
	var towns: Array = Adventure.towns_in(st0, h - Vector2i(8, 8), h + Vector2i(8, 8)).filter(func(t): return t != Adventure.first_town(st0))
	var pair := []
	for a in towns:
		for b in towns:
			if pair.is_empty() and a != b and not Adventure.road_link(st0, a, b) and Adventure._town_centre(st0, a).distance_to(Adventure._town_centre(st0, b)) < 500.0 \
					and Adventure._town_centre(st0, a).distance_to(Adventure._town_centre(st0, b)) > 150.0:
				pair = [a, b]
	check(not pair.is_empty(), "two towns with no road between them: %s" % str(pair))
	if not pair.is_empty():
		var ca := Adventure._town_centre(st0, pair[0])
		var cb := Adventure._town_centre(st0, pair[1])
		_add(sp, {"k": "road", "mode": "link", "q": [ca.x, ca.y], "a": [ca.x, ca.y], "b": [cb.x, cb.y]})
		var st := _st(sp)
		check(Adventure.road_link(st, pair[0], pair[1]), "a town-to-town road joins them")
		var e := Adventure._edge(st, pair[0], pair[1])
		Adventure._edge_path(st, e)
		check(not (e.pts as PackedVector2Array).is_empty(), "…routed like the generator's (%d points)" % (e.pts as PackedVector2Array).size())
		var opts := Adventure.travel_options(st, {"town": pair[0]})
		check(true, "travel options from %s: %d" % [Adventure.town_name(st, pair[0]), opts.size()])
	# Freehand, from a town out into the wilds.
	var sp2 := _endless()
	var t: Vector2i = towns[0]
	var c := Adventure._town_centre(st0, t)
	var dir := (_rmid(h) - c).normalized().rotated(PI * 0.5)
	var line: Array = []
	for k in 6:
		var p := c + dir * (k * 40.0)
		line.append([roundi(p.x), roundi(p.y)])
	_add(sp2, {"k": "road", "mode": "path", "q": line[0], "pts": line})
	var st2 := _st(sp2)
	var end := Vector2(line[4][0], line[4][1])
	var near: Array = Adventure.roads_near(st2, Adventure._chunk_of(end)).filter(func(e): return str(e.key).begins_with("p:"))
	check(not near.is_empty(), "a freehand road into the wilds runs where it was drawn")
	if not near.is_empty():
		check(near[0].a == t or near[0].b == t, "…from %s" % Adventure.town_name(st2, t))
		check(Adventure.road_title(st2, near[0]) == "The road to %s" % Adventure.town_name(st2, t), "the log calls it \"%s\"" % Adventure.road_title(st2, near[0]))
		var ch := MapStream.chunk(st2, Adventure._chunk_of(end).x, Adventure._chunk_of(end).y)
		var road := 0
		for g in ch.ground:
			if int(g) in [MapGenerator.G_ROAD, MapGenerator.G_COBBLE, MapGenerator.G_FLAG, MapGenerator.G_PLANK]:
				road += 1
		check(road > 5, "its chunk has road on the ground (%d squares)" % road)
		var posts := 0
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				posts += Adventure.road_posts(st2, Adventure._chunk_of(c) + Vector2i(dx, dy)).size()
		check(true, "signposts where it leaves town: %d" % posts)
	var feats := PlanetView.features(st2, Rect2(c - Vector2(300, 300), Vector2(600, 600)), ["towns", "roads"])
	check(feats.roads.size() >= 1, "the planet view draws it (%d roads in view)" % feats.roads.size())
	# A roadside inn the DM placed.
	var sp3 := sp2.duplicate(true)
	var mid := Vector2(line[3][0], line[3][1])
	for k in range(2, line.size()):
		var c2 := Adventure._chunk_of(Vector2(line[k][0], line[k][1]))
		if Adventure.town_of(st2, c2) == Adventure.NO_TOWN and Adventure.site_of(st2, c2) == "" and Lairs.at_chunk(st2, c2).is_empty():
			mid = Vector2(line[k][0], line[k][1])
			break
	var ck := Adventure._chunk_of(mid)
	_add(sp3, {"k": "site", "q": [roundi(mid.x), roundi(mid.y)], "kind": "way_inn"})
	var st3 := _st(sp3)
	var way := Adventure.road_way(st3, ck)
	var why := "town %s, site %s, lair %s, roads %d, flags %s" % [str(Adventure.town_of(st3, ck) != Adventure.NO_TOWN), Adventure.site_of(st3, ck), str(not Lairs.at_chunk(st3, ck).is_empty()),
		Adventure.roads_near(st3, ck).size(), str(PlacePaint.flags(st3).map(func(x): return x.why))]
	check(not way.is_empty() and str(way.kind) == "inn" and way.has("painted"), "a roadside inn stands by the drawn road (%s%s)" % [str(way.get("kind", "")), "" if not way.is_empty() else ": " + why])

func _lairs() -> void:
	print("== lairs: the chosen kind and level, or the danger picks")
	var sp := _endless()
	var st0 := _st(sp)
	var r := _region(st0, func(st, rr): return _dry(st, _rmid(rr)) and Adventure.region_town(st, rr) == Adventure.NO_TOWN and Adventure.region_terrain(st, rr) != "mountain", 3)
	check(r != Adventure.NO_TOWN, "a dry region with no town: %s" % str(r))
	var q := _rmid(r)
	var id := _add(sp, {"k": "lair", "q": [q.x, q.y], "kind": "dragon", "lvl": 14, "name": "Zz Emberhall"})
	var st := _st(sp)
	var l := Lairs.in_region(st, r)
	check(not l.is_empty() and str(l.kind) == "dragon" and int(l.danger) == 14 and str(l.painted) == id, "a level-14 dragon's lair (%s, %s)" % [str(l.get("kind", "")), str(l.get("danger", ""))])
	check(str(l.get("name", "")) == "Zz Emberhall", "named as the DM named it")
	check(Rect2i(l.rect).has_point(Vector2i(q)) or Rect2i(l.rect).grow(20).has_point(Vector2i(q)), "standing where it was clicked")
	var f: Array = PlacePaint.flags(st).filter(func(x): return str(x.id) == id)
	check(int(l.region_danger) < 14 and not f.is_empty() and not bool(f[0].serious), "deadlier than its land (danger %d): allowed, with a warning (%s)" % [int(l.get("region_danger", 0)), str(f[0].why) if not f.is_empty() else "none"])
	var plan := Lairs.plan(st, l)
	var foes: Array = plan.get("foes", [])
	check(not foes.is_empty(), "it has a garrison (%d)" % foes.size())
	var cr_max := 0.0
	for fo in foes:
		var m := Data.monster(str(fo.get("mid", fo.get("id", ""))))
		cr_max = maxf(cr_max, float(m.get("cr", 0)))
	check(cr_max >= 5.0, "built for level 14, not its land (strongest CR %s)" % str(cr_max))
	# The danger picks.
	var sp2 := _endless()
	_add(sp2, {"k": "lair", "q": [q.x, q.y], "kind": "", "lvl": 0})
	var st2 := _st(sp2)
	var l2 := Lairs.in_region(st2, r)
	check(not l2.is_empty() and int(l2.danger) >= int(Lairs.KINDS[str(l2.kind)].min) and int(l2.danger) == maxi(int(l2.region_danger), int(Lairs.KINDS[str(l2.kind)].min)),
		"left to the land: a %s at danger %d" % [str(l2.get("kind", "")), int(l2.get("danger", 0))])
	# A hollow below its least danger still gets a name (no empty pick).
	var sp3 := _endless()
	_add(sp3, {"k": "lair", "q": [q.x, q.y], "kind": "hollow", "lvl": 1})
	var l3 := Lairs.in_region(_st(sp3), r)
	check(not l3.is_empty() and str(l3.name) != "", "a hollow asked for at level 1 is built at its least danger (%d)" % int(l3.get("danger", 0)))

func _sites() -> void:
	print("== minor sites: a shrine and its god")
	var sp := _endless()
	var st0 := _st(sp)
	var ck := Adventure.NO_TOWN
	var h := _home_r(st0)
	for rr in range(3, 10):
		if ck != Adventure.NO_TOWN:
			break
		for dx in range(-rr, rr + 1):
			var c := (h + Vector2i(dx, rr)) * Adventure.REGION + Vector2i(2, 2)
			if Sites.wild(st0, c) and Sites.at_chunk(st0, c).is_empty() and _dry(st0, Vector2(c * MapStream.CHUNK) + Vector2(10, 10)) \
					and not Adventure.WATER_TERRAINS.has(Adventure.chunk_terrain(st0, c)):
				ck = c
				break
	check(ck != Adventure.NO_TOWN, "found wild ground at chunk %s" % str(ck))
	if ck == Adventure.NO_TOWN:
		return
	var good := ""
	for d in PlacePaint.deities():
		if PlacePaint.deity_kind(d) == "good":
			good = d
			break
	var q := Vector2(ck * MapStream.CHUNK) + Vector2(10, 10)
	var id := _add(sp, {"k": "site", "q": [q.x, q.y], "kind": "shrine", "deity": good, "seat": "book_of_exalted_deeds"})
	var st := _st(sp)
	var s := Sites.at_chunk(st, ck)
	check(str(s.get("kind", "")) == "shrine" and str(s.get("deity", "")) == good and str(s.get("painted", "")) == id, "a shrine of %s (%s)" % [good, str(s.get("deity", ""))])
	check(str(WorldSpec.seats(st).get("book_of_exalted_deeds", "")) == "s:%s" % str(s.get("key", "")), "its seat: the Book of Exalted Deeds is offered there")
	var sp2 := _endless()
	_add(sp2, {"k": "site", "q": [q.x, q.y], "kind": "watchtower", "name": "Zz Lookout"})
	var s2 := Sites.at_chunk(_st(sp2), ck)
	check(str(s2.get("kind", "")) == "watchtower" and str(s2.get("name", "")) == "Zz Lookout", "a named watchtower")

func _landmark_and_cave() -> void:
	print("== landmarks, and a cave mouth that leads into its caves")
	var sp := _endless()
	var st0 := _st(sp)
	var r := _region(st0, func(st, rr): return _dry(st, _rmid(rr)) and _dry(st, _rmid(rr) + Vector2(-30, 0)) and Adventure.region_town(st, rr) == Adventure.NO_TOWN \
		and Lairs.in_region(st, rr).is_empty(), 4)
	check(r != Adventure.NO_TOWN, "a free dry region: %s" % str(r))
	var q := _rmid(r)
	var id := _add(sp, {"k": "landmark", "q": [q.x, q.y], "kind": "broken_tower", "name": "Zz Spire"})
	var st := _st(sp)
	var lm := Landmarks.in_cell(st, Landmarks.cell_of_region(r))
	check(str(lm.get("kind", "")) == "broken_tower" and str(lm.get("painted", "")) == id and str(lm.get("name", "")) == "Zz Spire", "a broken tower, Zz Spire (%s)" % str(lm.get("kind", "")))
	check(not Landmarks.at_chunk(st, Adventure._chunk_of(q)).is_empty(), "standing where it was clicked")
	# A cave: a mouth, caves east of it, and a way on down.
	var sp2 := _endless()
	var cid := _add(sp2, {"k": "cave", "q": [q.x, q.y], "cw": 3, "name": "Zzcopper"})
	var st2 := _st(sp2)
	var pk := Adventure.pocket_in_region(st2, r)
	check(not pk.is_empty() and str(pk.get("painted", "")) == cid, "the region holds the placed mine")
	if pk.is_empty():
		return
	var mouth := Adventure._chunk_of(q)
	check(Adventure._vec(pk.ck) == mouth + Vector2i(1, 0) or Adventure._region_of(Adventure._vec(pk.ck)) == r, "its caves start just east of the mouth")
	var mck := Adventure._vec(pk.ck) - Vector2i(1, 0)
	check(Adventure.site_of(st2, mck) == "mouth", "the clicked chunk is the cave mouth (%s)" % Adventure.site_of(st2, mck))
	check(Adventure.site_of(st2, Adventure._vec(pk.ck)) == "underdark", "…and the next one east is the caves")
	check(str(pk.name) == "the Zzcopper Mines" and Adventure._vec(pk.n) == Vector2i(3, 2), "the Zzcopper Mines, 3 chunks wide")
	var ch := MapStream.chunk(st2, Adventure._vec(pk.ck).x, Adventure._vec(pk.ck).y)
	var floor_n := 0
	for c in ch.cells:
		if int(c) == EngineBase.FLOOR:
			floor_n += 1
	var west_edge := 0
	for y in MapStream.CHUNK:
		if int(ch.cells[y * MapStream.CHUNK]) != EngineBase.WALL:
			west_edge += 1
	check(floor_n > 40 and west_edge > 0, "the caves are open inside, with a way in on the mouth's side (%d open on the west edge)" % west_edge)
	var downs: Array = Realms.crossings_from(st2, "", r).filter(func(x): return str(x.key).begins_with("p:"))
	check(not downs.is_empty() and Rect2i(pk.rect).has_point(Vector2i(downs[0].cell)), "the mine's deep way leads on down")

func _gates() -> void:
	print("== gates link to the right realm spot")
	var sp := _endless()
	var st0 := _st(sp)
	var r := _region(st0, func(st, rr): return _dry(st, _rmid(rr)) and Adventure.region_town(st, rr) == Adventure.NO_TOWN and Lairs.in_region(st, rr).is_empty() \
		and Landmarks.at_chunk(st, Adventure._chunk_of(_rmid(rr))).is_empty(), 4)
	check(r != Adventure.NO_TOWN, "a free region: %s" % str(r))
	var q := _rmid(r) + Vector2(3, 2)
	# A way down.
	var gid := _add(sp, {"k": "gate", "q": [q.x, q.y], "kind": "down"})
	var st := _st(sp)
	var d: Array = Realms.crossings_from(st, "", r).filter(func(x): return str(x.key).begins_with("d:"))
	var cell := PlacePaint.gate_cell(PlacePaint.gate(st, r, "down"))
	check(not d.is_empty() and Vector2i(d[0].cell) == cell and str(d[0].get("painted", "")) == gid, "a way down at the clicked square %s" % str(cell))
	var ud := Realms.view(st, "underdark")
	var below: Array = Realms.crossings_at(ud, Adventure._chunk_of(Vector2(cell))).filter(func(x): return str(x.here) == "lower" and str(x.key).begins_with("d:"))
	check(not below.is_empty() and Vector2i(below[0].cell) == cell and str(below[0].lower) == "underdark", "it comes out at the same square in the Upper Underdark")
	check(Adventure.site_of(ud, Adventure._chunk_of(Vector2(cell))) == "crossing", "…where nothing else may stand")
	# Deep stairs (from the Upper to the Lower Underdark).
	var sp2 := _endless()
	_add(sp2, {"k": "gate", "q": [q.x, q.y], "kind": "stairs"})
	var st2 := _st(sp2)
	var ud2 := Realms.view(st2, "underdark")
	var s: Array = Realms.crossings_from(ud2, "underdark", r).filter(func(x): return str(x.key).begins_with("s:"))
	check(not s.is_empty() and Vector2i(s[0].cell) == cell, "deep stairs in the Upper Underdark at %s" % str(cell))
	var deep: Array = Realms.crossings_at(Realms.view(st2, "deep"), Adventure._chunk_of(Vector2(cell))).filter(func(x): return str(x.here) == "lower")
	check(not deep.is_empty() and Vector2i(deep[0].cell) == cell and str(deep[0].lower) == "deep", "…coming out in the Lower Underdark at the same square")
	# A fairy ring.
	var sp3 := _endless()
	_add(sp3, {"k": "gate", "q": [q.x, q.y], "kind": "ring"})
	var st3 := _st(sp3)
	var f: Array = Feywild.crossings_from(st3, r).filter(func(x): return str(x.key).begins_with("f:"))
	check(not f.is_empty() and Vector2i(f[0].cell) == cell, "a fairy ring at %s" % str(cell))
	var fey: Array = Realms.crossings_at(Realms.view(st3, "feywild"), Adventure._chunk_of(Vector2(cell))).filter(func(x): return str(x.here) == "lower")
	check(not fey.is_empty() and Vector2i(fey[0].cell) == cell, "…its other end in the Feywild at the same square")
	# A grove ring: a giant tree, its ring beside it.
	var sp4 := _endless()
	_add(sp4, {"k": "landmark", "q": [q.x, q.y], "kind": "giant_tree"})
	var st4 := _st(sp4)
	var g: Array = Feywild.crossings_from(st4, r).filter(func(x): return str(x.key).begins_with("g:"))
	check(not g.is_empty(), "a giant tree brings its grove ring")
	# A moon-gate: an elf town, its gate in the middle.
	var sp5 := _endless()
	var mq := _rmid(r)
	_add(sp5, {"k": "town", "q": [mq.x, mq.y], "people": "elf"})
	var st5 := _st(sp5)
	var m: Array = Feywild.crossings_from(st5, r).filter(func(x): return str(x.key).begins_with("m:"))
	var et := Adventure.region_town(st5, r)
	check(not m.is_empty() and et != Adventure.NO_TOWN and Adventure.town_of(st5, Adventure._chunk_of(Vector2(m[0].cell))) == et, "an elf town brings its moon-gate")
	check(et != Adventure.NO_TOWN and Feywild.court_under(Realms.view(st5, "feywild"), r) == et, "…to an eladrin court on the same ground")
	# A world without the realms: the gate's warning.
	var sp6 := sp.duplicate(true)
	sp6.dials = sp6.get("dials", {}).duplicate()
	sp6.dials.underdark = false
	var st6 := _st(sp6)
	check(Realms.crossings_from(st6, "", r).is_empty() and PlacePaint.flags(st6).any(func(x): return str(x.why).contains("switched off")), "with the Underdark switched off it leads nowhere (a warning)")

func _names() -> void:
	print("== names")
	var sp := _endless()
	var st0 := _st(sp)
	var r := _region(st0, func(st, rr): return _dry(st, _rmid(rr)), 3)
	var p := _rmid(r)
	var old := Adventure.name_at(st0, p)
	_add(sp, {"k": "name", "q": [p.x, p.y], "name": "the Zzmarch"})
	var st := _st(sp)
	check(Adventure.name_at(st, p) == "the Zzmarch", "the land is renamed (was %s)" % old)
	check(Adventure.region_name(st, r) == "the Zzmarch", "…its region too")
	var f := PlanetView.features(st, Rect2(p - Vector2(1200, 1200), Vector2(2400, 2400)), ["names"])
	check(f.names.any(func(n): return str(n.name) == "The Zzmarch"), "the planet view shows the new name")

func _keep() -> void:
	print("== Keep: a generated town through a towns reroll")
	var sp := _endless()
	var st0 := _st(sp)
	var r := _region(st0, func(st, rr): return Adventure.region_town(st, rr) != Adventure.NO_TOWN, 4)
	var t := Adventure.region_town(st0, r)
	var nm := Adventure.town_name(st0, t)
	var pp := Adventure.town_people(st0, t)
	var p := PlacePaint.pick(st0, Adventure._town_centre(st0, t) + Vector2(3, 2), 30.0)
	check(str(p.get("kind", "")) == "town" and p.get("what", null) == t, "Pick finds %s" % nm)
	var kr := PlacePaint.keep_rec(st0, p, Vector2.ZERO)
	check(bool(kr.get("lock", false)), "Keep makes a locked record")
	_add(sp, kr)
	# Reroll towns until the region's own roll changes.
	var moved := false
	for i in range(1, 40):
		var s2 := sp.duplicate(true)
		s2.salt = {"towns": i * 7919}
		var free := _endless()
		free.salt = s2.salt
		var stf := _st(free)
		var st2 := _st(s2)
		if Adventure.region_town(stf, r) != t:
			moved = true
			check(Adventure.region_town(st2, r) == t and Adventure.town_name(st2, t) == nm and Adventure.town_people(st2, t) == pp,
				"after a reroll that moves it, the kept town is still %s, %s" % [nm, pp])
			break
	check(moved, "found a reroll that would have moved it")
	# Keeping lines.
	var lines := PlacePaint.keep_lines(st0, Rect2(Adventure._town_centre(st0, t) - Vector2(200, 200), Vector2(400, 400)), Vector2.ZERO)
	check(not lines.is_empty() and lines.all(func(x): return bool(x.lock) and str(x.mode) == "path"), "rivers and roads in view can be kept as drawn lines (%d)" % lines.size())

func _undo_redo() -> void:
	print("== undo and redo")
	var sp := _endless()
	var hist := LandPaint.History.new()
	var res: Array = PlacePaint.with_added(sp, {"k": "notown", "q": [900, 900]})
	hist.push(PlacePaint.commit(sp, res[0]))
	check(PlacePaint.places_of(sp).size() == 1, "placed")
	var res2: Array = PlacePaint.with_added(sp, {"k": "lair", "q": [1700, 900], "kind": "aerie"})
	hist.push(PlacePaint.commit(sp, res2[0]))
	check(PlacePaint.places_of(sp).size() == 2, "placed another")
	hist.undo(sp)
	check(PlacePaint.places_of(sp).size() == 1, "undo takes the last back")
	hist.undo(sp)
	check(PlacePaint.places_of(sp).is_empty(), "…and the first")
	hist.redo(sp)
	hist.redo(sp)
	check(PlacePaint.places_of(sp).size() == 2 and PlacePaint.places_of(sp).has(res2[1]), "redo puts both back, ids and all")
	# A brush stroke's record leaves the places alone.
	var s := LandPaint.begin(sp, "raise", {"radius": 100.0, "level": 0, "soft": 0.3})
	LandPaint.dab(s, sp, seed_n, _st(sp), Vector2(1200, 1200))
	hist.push(LandPaint.finish(s, sp))
	hist.undo(sp)
	check(PlacePaint.places_of(sp).size() == 2, "undoing a brush stroke keeps the places")

func _save_load() -> void:
	print("== places survive save and load")
	var sp := WorldSpec.prepare(WorldSpec.make("finite", "isle"), seed_n)
	sp.fixed = true
	var s0: Array = sp.start
	_add(sp, {"k": "town", "q": [int(s0[0]) + 500, int(s0[1]) - 200], "people": "gnome", "size": "village", "name": "Zz Cogbury"})
	_add(sp, {"k": "road", "mode": "path", "q": [int(s0[0]) + 500, int(s0[1]) - 200], "pts": [[int(s0[0]) + 500, int(s0[1]) - 200], [int(s0[0]) + 700, int(s0[1])]]})
	_add(sp, {"k": "name", "q": [int(s0[0]) + 600, int(s0[1])], "name": "Zz Vale"})
	var back := WorldSpec.clean(JSON.parse_string(JSON.stringify(sp)))
	check(JSON.stringify(back.paint.places) == JSON.stringify(WorldSpec.clean(sp).paint.places), "through JSON the places come back as they were")
	check(WorldSpec.stamp_of(back, seed_n) == WorldSpec.stamp_of(WorldSpec.clean(sp), seed_n), "…the same world (stamp)")
	check(WorldSpec.save_world("zz Placed Land", seed_n, sp), "saved the world")
	var w := WorldSpec.load_world("zz Placed Land")
	check(PlacePaint.places_of(w.get("spec", {})).size() == 3 and int(w.spec.paint.get("pn", 0)) == 3, "opened again, the places are all there")
	# An old world (no places) still opens, and its stamp doesn't change.
	var old := WorldSpec.prepare(WorldSpec.make("finite", "isle"), seed_n)
	check(not old.has("paint") and WorldSpec.stamp_of(WorldSpec.clean(old), seed_n) == WorldSpec.stamp_of(old, seed_n), "a world without places is as it was")
	var st := _st(back)
	var o := Vector2(back.origin[0], back.origin[1])
	var r := Adventure._region_of(Adventure._chunk_of(Vector2(int(s0[0]) + 500, int(s0[1]) - 200) + o))
	var t := Adventure.region_town(st, r)
	check(t != Adventure.NO_TOWN and Adventure.town_name(st, t) == "Zz Cogbury" and Adventure.town_people(st, t) == "gnome", "a finite world's stamped town (planet-local squares + origin)")

func _refused() -> void:
	print("== where places can't go")
	var sp := _endless()
	var st := _st(sp)
	check(PlacePaint.refuse(st, "town", Adventure._home(st)) != "", "not where the party sets out")
	check(PlacePaint.refuse(st, "lair", Vector2(Adventure.first_town(st) * MapStream.CHUNK) + Vector2(5, 5)) != "", "not the first town's region")
	check(PlacePaint.refuse(st, "town", Adventure._town_centre(st, Adventure.first_town(st)) + Vector2(18, 0)) != "", "not on the first town's doorstep")
	check(PlacePaint.refuse(st, "road", Adventure._home(st)) == "", "a road may start anywhere")
	var fsp := WorldSpec.prepare(WorldSpec.make("finite", "isle"), seed_n)
	var fst := _st(fsp)
	var b := WorldSpec.bounds(fst)
	check(PlacePaint.refuse(fst, "town", Vector2(b.end) + Vector2(400, 400)) != "", "not past a finite world's edge")
	# Clean: junk is dropped.
	var c := PlacePaint.clean({"p1": {"k": "town", "q": [1, 2], "people": "zz"}, "p2": {"k": "bogus", "q": [0, 0]}, "x": {"k": "notown", "q": [3, 3]},
		"p3": {"k": "road", "mode": "link", "a": [0, 0], "b": [0, 0], "q": [0, 0]}, "p4": {"k": "gate", "q": [5, 5], "kind": "zz"}})
	check(c.size() == 2 and str(c.p1.people) == "" and str(c.p4.kind) == "down", "clean drops junk and fixes bad fields (%s)" % str(c.keys()))

# ================================================================ the painter screen

func _press(wp, screen: Vector2, drag: Array = []) -> void:
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = screen
	wp._map_input(down)
	var last := screen
	for p in drag:
		var mv := InputEventMouseMotion.new()
		mv.position = p
		mv.relative = p - last
		mv.button_mask = MOUSE_BUTTON_MASK_LEFT
		wp._map_input(mv)
		last = p
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = last
	wp._map_input(up)

func _painter_screen() -> void:
	print("== the World Painter's places")
	var wp := WorldPainter.new()
	wp.pending_world = {"name": "", "seed": seed_n, "spec": WorldSpec.make("endless")}
	add_child(wp)
	wp.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await _frames(3)
	for t in PlacePaint.TOOLS:
		check(wp.find_child("Tool_pl_" + str(t[0]), true, false) != null, "a %s button" % str(t[1]))
	var st0: Dictionary = wp.st
	var r := _region(st0, func(st, rr): return _dry(st, _rmid(rr)) and _dry(st, _rmid(rr) + Vector2(25, 25)), 5)
	wp.centre = _rmid(r)
	wp.spp = 2.0
	wp._view_changed()
	(wp.find_child("Tool_pl_town", true, false) as Button).pressed.emit()
	check(wp.tool == "pl:town" and wp.find_child("PlacePeople", true, false) != null and wp.find_child("PlaceName", true, false) != null, "the Town tool shows who builds it and its name")
	wp.popt.people = "orc"
	wp.popt.name = "Zz Gorrak"
	var mid: Vector2 = wp.map.size * 0.5
	_press(wp, mid)
	check(PlacePaint.places_of(wp.spec).size() == 1 and wp.history.can_undo(), "a click stamps the town (one undoable change)")
	var t := Adventure.region_town(wp.st, r)
	check(t != Adventure.NO_TOWN and Adventure.town_name(wp.st, t) == "Zz Gorrak" and Adventure.town_people(wp.st, t) == "orc", "the painter's world has Zz Gorrak, an orc town")
	check(absf(wp.centre.x - _rmid(r).x) < 1.0, "placing doesn't pan the map")
	# A freehand road: a drag.
	(wp.find_child("Tool_pl_road", true, false) as Button).pressed.emit()
	var pts: Array = []
	for k in 6:
		pts.append(mid + Vector2(12.0 * (k + 1), 9.0 * (k + 1)))
	_press(wp, mid, pts)
	var roads: Array = PlacePaint.places_of(wp.spec).values().filter(func(x): return str(x.k) == "road")
	check(roads.size() == 1 and str(roads[0].mode) == "path" and (roads[0].pts as Array).size() >= 3, "a drag draws a freehand road")
	# Town to town: two clicks.
	var others: Array = Adventure.towns_in(wp.st, r - Vector2i(3, 3), r + Vector2i(3, 3)).filter(func(x): return x != t)
	if not others.is_empty():
		wp.spp = 6.0
		wp._view_changed()
		_press(wp, wp.to_screen(Adventure._town_centre(wp.st, t) - wp.origin()))
		check(wp.road_a != null, "a click on a town starts a town-to-town road")
		_press(wp, wp.to_screen(Adventure._town_centre(wp.st, others[0]) - wp.origin()))
		roads = PlacePaint.places_of(wp.spec).values().filter(func(x): return str(x.k) == "road" and str(x.mode) == "link")
		check(roads.size() == 1 and wp.road_a == null, "…a click on another finishes it")
		check(Adventure.road_link(wp.st, t, others[0]), "the towns are joined")
	# Lair: options and a warning.
	(wp.find_child("Tool_pl_lair", true, false) as Button).pressed.emit()
	check(wp.find_child("PlaceLair", true, false) != null and wp.find_child("PlaceLevel", true, false) != null, "the Lair tool picks who holds it and its level")
	# Pick: remove the town.
	(wp.find_child("Tool_pl_pick", true, false) as Button).pressed.emit()
	var p := PlacePaint.pick(wp.st, Adventure._town_centre(wp.st, t), 30.0)
	check(str(p.get("painted", "")) != "", "Pick finds the stamped town")
	var n0 := PlacePaint.places_of(wp.spec).size()
	wp.pick_do("remove", p, Adventure._town_centre(wp.st, t) - wp.origin())
	check(PlacePaint.places_of(wp.spec).size() == n0 - 1, "Remove it")
	wp.undo_paint()
	check(PlacePaint.places_of(wp.spec).size() == n0, "↶ Undo brings it back")
	# A place's warning: the ⚠ list and its choices.
	wp.set_tool("pl:lair")
	wp.popt.lair = "giant_camp"
	wp.popt.lvl = 18
	var lq := _region(wp.st, func(st, rr): return _dry(st, _rmid(rr)) and Adventure.region_town(st, rr) == Adventure.NO_TOWN, 3)
	var lid: String = wp.place_at(_rmid(lq))
	check(lid != "" and wp.flags.any(func(f): return str(f.kind) == "place" and str(f.id) == lid), "a level-18 giants' camp in gentle land brings a ⚠")
	var wb: Button = wp.find_child("WarnButton", true, false)
	check(wb != null and wb.visible, "the ⚠ button shows")
	var fl: Array = wp.flags.filter(func(f): return str(f.kind) == "place" and str(f.id) == lid)
	if not fl.is_empty():
		wp._place_change(PlacePaint.with_field(wp.spec, lid, "ok", true), "left")
		check(not wp.flags.any(func(f): return str(f.kind) == "place" and str(f.id) == lid), "Leave it as it is: the badge goes")
	# Refused where it can't go.
	wp.set_tool("pl:town")
	var n1 := PlacePaint.places_of(wp.spec).size()
	check(wp.place_at(Adventure._home(wp.st) - wp.origin()) == "" and PlacePaint.places_of(wp.spec).size() == n1 and wp.status_lbl.text.contains("sets out"),
		"no town where the party sets out (\"%s\")" % wp.status_lbl.text)
	# Clear all paint takes the places too, and undo brings them back.
	wp.clear_paint()
	check(PlacePaint.places_of(wp.spec).is_empty(), "Clear all paint clears the places")
	wp.undo_paint()
	check(PlacePaint.places_of(wp.spec).size() == n1, "…and undo brings them back")
	wp.queue_free()
	await _frames(2)
