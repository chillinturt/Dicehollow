extends Node
## World generation 3 on an Adventure map (Adventure "the roads"): towns anywhere in their region, a road network
## linking every town, bridges, fords, signposts and waystations, roads that run on across chunk seams and come
## back the same after regrowth, and older saves keeping the world they were made with.
## Run: Godot --headless --path . res://tests/road_test.tscn [-- <seed>]

var errors := 0
var seed_n := 21

const ROADISH := [MapGenerator.G_ROAD, MapGenerator.G_COBBLE, MapGenerator.G_FLAG, MapGenerator.G_PLANK, MapGenerator.G_DIRT]

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	var args := OS.get_cmdline_user_args()
	seed_n = int(args[0]) if args.size() > 0 else 21
	var st := _world(seed_n)
	_gen(st)
	_towns(st)
	_links(st)
	_reach(st)
	_ground(st)
	_posts(st)
	_ways(st)
	_seams(st)
	_old_saves(st)
	_starts()
	_misc(st)
	print("road_test: %d errors (%d ms)" % [errors, Time.get_ticks_msec() - t0])
	print("FAILS: %d" % errors)
	get_tree().quit(1 if errors > 0 else 0)

func _world(sd: int, terrain := "forest", start := "") -> Dictionary:
	var s := {"terrain": terrain, "seed": sd, "w": 40, "h": 30, "adventure": true, "include_monsters": false}
	if start != "":
		s.adventure_start = start
	var m := MapGenerator.generate(s)
	return m.stream

func _clear_caches() -> void:
	Adventure._road_worlds.clear()
	Adventure._town_cache.clear()
	Adventure._survey_cache.clear()
	Adventure._biome_cache.clear()
	Adventure._river_worlds.clear()
	Lairs._cache.clear()

func _home_region(st: Dictionary) -> Vector2i:
	return Adventure._region_of(Adventure._chunk_of(Adventure._home(st)))

# ================================================================ generation numbers

func _gen(st: Dictionary) -> void:
	print("== generation 3")
	check(Adventure.GEN >= 3 and Adventure.gen(st) == Adventure.GEN, "a new adventure is generation %d" % Adventure.gen(st))
	check(Adventure.roads_on(st), "a new adventure has roads")
	var old := st.duplicate(true)
	old.gen = 2
	check(Adventure.gen(MapStream.clean(old)) == 2, "a generation-2 save keeps its number")
	check(not Adventure.roads_on(old), "a generation-2 save has no roads")
	check(not Adventure.roads_on(MapStream.make({"terrain": "forest", "seed": 3})), "a plain endless map has no roads")

# ================================================================ towns anywhere in their region

func _towns(st: Dictionary) -> void:
	print("== towns in their regions")
	var hr := _home_region(st)
	var offs := {}
	var n := 0
	var bad_region := 0
	var bad_owner := 0
	var bad_dry := 0
	var near_first := 0
	var t0 := Adventure.first_town(st)
	var memo := {}
	for ry in range(hr.y - 15, hr.y + 16):
		for rx in range(hr.x - 15, hr.x + 16):
			var r := Vector2i(rx, ry)
			var t := Adventure.region_town(st, r)
			memo[r] = t
			if t == Adventure.NO_TOWN:
				continue
			n += 1
			offs[t - r * Adventure.REGION] = true
			if Adventure._region_of(t) != r or Adventure._region_of(t + Vector2i.ONE) != r:
				bad_region += 1
			for dx in 2:
				for dy in 2:
					if Adventure.town_of(st, t + Vector2i(dx, dy)) != t:
						bad_owner += 1
			if not Adventure._town_fits(st, t, true):
				bad_dry += 1
			if Rect2i(t0 - Vector2i.ONE, Vector2i(4, 4)).intersects(Rect2i(t, Vector2i(2, 2))):
				near_first += 1
	check(n > 100, "towns found in 31 × 31 regions: %d" % n)
	check(float(n) / (31 * 31) > 0.07 and float(n) / (31 * 31) < 0.22, "about one region in five has a town (%.2f)" % (float(n) / (31 * 31)))
	check(offs.size() >= 6, "towns stand in %d different spots of their regions, not always (1, 1)" % offs.size())
	check(bad_region == 0, "every town's 2 × 2 chunks lie inside its own region")
	check(bad_owner == 0, "town_of finds the town from each of its four chunks")
	check(bad_dry == 0, "every town is on dry, clear ground")
	check(near_first == 0, "no town stands within a chunk of the first town")
	check(memo.get(hr, Vector2i.ZERO) == Adventure.NO_TOWN, "no town in the region where the party set out")
	_clear_caches()
	var same := true
	for r in memo:
		if Adventure.region_town(st, r) != memo[r]:
			same = false
	check(same, "the same seed puts every town in the same place from a cold cache")
	# Chunks next to a town that aren't part of it.
	var any_t: Vector2i = Adventure.NO_TOWN
	for r in memo:
		if memo[r] != Adventure.NO_TOWN:
			any_t = memo[r]
			break
	check(Adventure.town_of(st, any_t + Vector2i(2, 0)) != any_t and Adventure.town_of(st, any_t + Vector2i(-1, 1)) != any_t, "the chunks beside a town are not in it")
	check(Adventure.chunk_terrain(st, any_t) == "town", "a town chunk is built as a town")
	var near := Adventure.towns_near(st, Adventure._town_centre(st, any_t))
	check(any_t in near, "towns_near finds a town wherever it stands in its region")

# ================================================================ the network

func _links(st: Dictionary) -> void:
	print("== which towns a road joins")
	var hr := _home_region(st)
	var towns := Adventure.towns_in(st, hr - Vector2i(10, 10), hr + Vector2i(10, 10))
	var few := 0
	var lopsided := 0
	var long := 0
	for t in towns:
		var l: Array = Adventure.town_links(st, t)
		if l.size() < 2:
			few += 1
		for o in l:
			if not Adventure.road_link(st, o, t):
				lopsided += 1
			var d: Vector2i = Adventure._region_of(o) - Adventure._region_of(t)
			if maxi(absi(d.x), absi(d.y)) > Adventure.LINK_REGIONS:
				long += 1
	check(few == 0, "every town joins at least its two nearest towns (%d towns)" % towns.size())
	check(lopsided == 0, "a road between two towns counts from both ends")
	check(long == 0, "no road reaches further than %d regions" % Adventure.LINK_REGIONS)
	check(Adventure.first_town(st) in towns, "the first town is part of the network")

func _reach(st: Dictionary) -> void:
	print("== every town reachable by road")
	var t_start := Time.get_ticks_msec()
	var hr := _home_region(st)
	var r0 := hr - Vector2i(10, 10)
	var r1 := hr + Vector2i(9, 9)
	var towns := Adventure.towns_in(st, r0, r1)
	var t0 := Adventure.first_town(st)
	var adj := {}
	var lost := 0
	var edges := {}
	for ry in range(r0.y, r1.y + 1):
		for rx in range(r0.x, r1.x + 1):
			for e in Adventure.roads_near_region(st, Vector2i(rx, ry)):
				edges[e.key] = e
	for k in edges:
		var e: Dictionary = edges[k]
		Adventure._edge_path(st, e)
		if (e.pts as PackedVector2Array).is_empty():
			lost += 1
			continue
		for pair in [[e.a, e.b], [e.b, e.a]]:
			if not adj.has(pair[0]):
				adj[pair[0]] = []
			adj[pair[0]].append(pair[1])
	check(lost == 0, "every road found its way (%d roads, %d without)" % [edges.size(), lost])
	var seen := {t0: true}
	var q: Array = [t0]
	while not q.is_empty():
		var t: Vector2i = q.pop_back()
		for o in adj.get(t, []):
			if not seen.has(o):
				seen[o] = true
				q.append(o)
	var cut: Array = towns.filter(func(t): return not seen.has(t))
	check(cut.is_empty(), "all %d towns in 20 × 20 regions are reachable by road from the first town (cut off: %s)" % [towns.size(), str(cut.slice(0, 5))])
	# A road's way: it starts at one town, ends at the other, and never takes a lair, the sea or a set piece.
	var bad_ends := 0
	var bad_chunks := 0
	var slant := 0
	for k in edges:
		var e: Dictionary = edges[k]
		if (e.pts as PackedVector2Array).is_empty():
			continue
		var nodes: Array = e.nodes
		if not Rect2i(e.a, Vector2i(2, 2)).has_point(nodes[0]) or not Rect2i(e.b, Vector2i(2, 2)).has_point(nodes[nodes.size() - 1]):
			bad_ends += 1
		for i in nodes.size():
			if Adventure.road_cost(st, nodes[i]) >= Adventure.ROAD_BLOCK:
				bad_chunks += 1
			if i > 0:
				var d: Vector2i = nodes[i] - nodes[i - 1]
				if d.x != 0 and d.y != 0 and (Adventure._road_straight(st, nodes[i]) or Adventure._road_straight(st, nodes[i - 1])):
					slant += 1
	check(bad_ends == 0, "every road runs from one of its towns to the other")
	check(bad_chunks == 0, "no road crosses a lair or a start's set piece")
	check(slant == 0, "roads come into towns square on, along the streets")
	print("     (network for 20 × 20 regions: %d ms)" % (Time.get_ticks_msec() - t_start))

# ================================================================ on the ground

## A stitched grid of chunks: {"cells": {Vector2i world: cell}, "ground": {...}, "objects": [...], "sites": [...]}.
func _paint(st: Dictionary, chunks: Array) -> Dictionary:
	var out := {"cells": {}, "ground": {}, "objects": [], "sites": [], "props": [], "chunks": {}}
	for ck in chunks:
		if out.chunks.has(ck):
			continue
		var ch := MapStream.chunk(st, ck.x, ck.y)
		out.chunks[ck] = ch
		var base: Vector2i = ck * MapStream.CHUNK
		for y in MapStream.CHUNK:
			for x in MapStream.CHUNK:
				out.cells[base + Vector2i(x, y)] = ch.cells[y * MapStream.CHUNK + x]
				out.ground[base + Vector2i(x, y)] = ch.ground[y * MapStream.CHUNK + x]
		for o in ch.objects:
			var oo: Dictionary = o.duplicate()
			oo.wx = base.x + int(o.x)
			oo.wy = base.y + int(o.y)
			out.objects.append(oo)
		for s in ch.sites:
			out.sites.append({"site": s, "ck": ck})
		for p in ch.props:
			out.props.append({"k": str(p.k), "at": base + Vector2i(int(p.x), int(p.y))})
	return out

## A road (outside a town, not too short) near home, with its chunks and their neighbours.
func _some_roads(st: Dictionary, n: int) -> Array:
	var hr := _home_region(st)
	var out: Array = []
	var seen := {}
	for rr in range(0, 6):
		for ry in range(hr.y - rr, hr.y + rr + 1):
			for rx in range(hr.x - rr, hr.x + rr + 1):
				for e in Adventure.roads_near_region(st, Vector2i(rx, ry)):
					if seen.has(e.key):
						continue
					seen[e.key] = true
					Adventure._edge_path(st, e)
					if (e.nodes as Array).size() >= 5 and (e.nodes as Array).size() <= 30:
						out.append(e)
					if out.size() >= n:
						return out
	return out

func _ring(nodes: Array) -> Array:
	var out: Array = []
	var seen := {}
	for c in nodes:
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var q: Vector2i = c + Vector2i(dx, dy)
				if not seen.has(q):
					seen[q] = true
					out.append(q)
	return out

func _ground(st: Dictionary) -> void:
	print("== roads on the ground")
	var roads := _some_roads(st, 3)
	check(roads.size() >= 2, "found roads to walk (%d)" % roads.size())
	var t_start := Time.get_ticks_msec()
	var painted := 0
	for e in roads:
		var grid := _paint(st, _ring(e.nodes))
		painted += grid.chunks.size()
		# Walk the road from town a's streets to town b's on road-ish ground only.
		var start := Vector2i(-(1 << 20), 0)
		var goal := Rect2i(e.b * MapStream.CHUNK, Vector2i(40, 40))
		var a_rect := Rect2i(e.a * MapStream.CHUNK, Vector2i(40, 40))
		var first_out: Vector2i = (e.nodes as Array)[1] if (e.nodes as Array).size() > 1 else e.a
		# The street cell of town a's chunk nearest the road's first chunk outside it.
		var node0: Vector2i = (e.nodes as Array)[0]
		var target := Vector2(first_out * MapStream.CHUNK) + Vector2(10, 10)
		var bd := INF
		for y in range(a_rect.position.y, a_rect.end.y):
			for x in range(a_rect.position.x, a_rect.end.x):
				var q := Vector2i(x, y)
				if not Adventure._chunk_of(Vector2(q)) == node0:
					continue
				if int(grid.ground.get(q, -1)) in ROADISH and int(grid.cells.get(q, EngineBase.WALL)) != EngineBase.WALL and Vector2(q).distance_to(target) < bd:
					bd = Vector2(q).distance_to(target)
					start = q
		var reached := false
		var seen := {start: true}
		var qq: Array = [start]
		var i := 0
		while i < qq.size() and not reached:
			var c: Vector2i = qq[i]
			i += 1
			if goal.has_point(c):
				reached = true
				break
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var nb: Vector2i = c + d
				if seen.has(nb) or not grid.cells.has(nb):
					continue
				var cell := int(grid.cells[nb])
				if cell == EngineBase.WALL or cell == EngineBase.PIT or cell == EngineBase.WATER:
					continue
				# (In a town on the way any open ground will do: its lanes needn't all join up.)
				if not int(grid.ground[nb]) in ROADISH and Adventure.town_of(st, Adventure._chunk_of(Vector2(nb))) == Adventure.NO_TOWN:
					continue
				seen[nb] = true
				qq.append(nb)
		check(start.x > -(1 << 19) and reached, "the road %s → %s can be walked on its own ground from street to street (%d chunks)" % [Adventure.town_name(st, e.a), Adventure.town_name(st, e.b), (e.nodes as Array).size()])
		if not reached:
			var far_q := start
			var fd := INF
			var gcen := Vector2(goal.get_center())
			for sq in seen:
				if Vector2(sq).distance_to(gcen) < fd:
					fd = Vector2(sq).distance_to(gcen)
					far_q = sq
			print("     start %s, got %d squares, nearest to goal %s (chunk %s); nodes %s" % [start, seen.size(), far_q, Adventure._chunk_of(Vector2(far_q)), str(e.nodes)])
			for dy in range(-3, 4):
				var row := "     "
				for dx in range(-6, 7):
					var qq2: Vector2i = far_q + Vector2i(dx, dy)
					var cl := int(grid.cells.get(qq2, -1))
					var gg := int(grid.ground.get(qq2, -1))
					row += ("#" if cl == EngineBase.WALL else ("~" if cl == EngineBase.WATER else ("=" if gg in ROADISH else "."))) if cl >= 0 else "?"
				print(row)
		# Road cells are open ground.
		var bad := 0
		for q in grid.ground:
			if int(grid.ground[q]) == MapGenerator.G_ROAD and not int(grid.cells[q]) in [EngineBase.FLOOR, EngineBase.DIFFICULT]:
				bad += 1
		check(bad == 0, "every road square is open ground")
	var dt := Time.get_ticks_msec() - t_start
	print("     (%d chunks painted in %d ms: %.1f ms each)" % [painted, dt, float(dt) / maxi(1, painted)])
	check(float(dt) / maxi(1, painted) < 60.0, "a chunk with roads builds in under 60 ms on average")
	_bridges(st)

## Bridges and fords: search the roads near home for a road over a river, a lake or the sea.
func _bridges(st: Dictionary) -> void:
	var hr := _home_region(st)
	var found_bridge := 0
	var bridge_ok := 0
	var fords := 0
	var rails := 0
	var looked := 0
	var seen := {}
	for rr in range(0, 9):
		if found_bridge >= 3 and looked > 40:
			break
		for ry in range(hr.y - rr, hr.y + rr + 1):
			for rx in range(hr.x - rr, hr.x + rr + 1):
				if maxi(absi(rx - hr.x), absi(ry - hr.y)) != rr:
					continue
				for e in Adventure.roads_near_region(st, Vector2i(rx, ry)):
					if seen.has(e.key) or found_bridge >= 6:
						continue
					seen[e.key] = true
					Adventure._edge_path(st, e)
					for c in e.nodes:
						if Adventure.town_of(st, c) != Adventure.NO_TOWN or Adventure.water_survey(st, c).fresh + Adventure.water_survey(st, c).sea == 0:
							continue
						looked += 1
						var ch := MapStream.chunk(st, c.x, c.y)
						var dry := Adventure.dry_rects(st, c)
						for i in ch.cells.size():
							var wx: int = c.x * MapStream.CHUNK + i % MapStream.CHUNK
							var wy: int = c.y * MapStream.CHUNK + i / MapStream.CHUNK
							if int(ch.ground[i]) == MapGenerator.G_PLANK and Adventure.water_kind(st, wx, wy, dry) in [Adventure.W_RIVER, Adventure.W_LAKE, Adventure.W_SEA]:
								found_bridge += 1
								if int(ch.cells[i]) == EngineBase.FLOOR:
									bridge_ok += 1
							if int(ch.ground[i]) == MapGenerator.G_ROAD and int(ch.cells[i]) == EngineBase.DIFFICULT and Adventure.water_kind(st, wx, wy, dry) == Adventure.W_SHALLOW:
								fords += 1
						rails += ch.props.filter(func(p): return str(p.k) == "rail").size()
	check(found_bridge > 0, "roads cross water on bridges (%d deck squares in %d watery chunks)" % [found_bridge, looked])
	check(bridge_ok == found_bridge, "every bridge deck square is dry ground you can walk on")
	check(rails > 0 or found_bridge == 0, "bridges have railings over the water (%d)" % rails)
	print("     (fords: %d squares)" % fords)

func _posts(st: Dictionary) -> void:
	print("== signposts")
	var roads := _some_roads(st, 4)
	var posts := 0
	var named := 0
	var unit_ok := 0
	for e in roads:
		var grid := _paint(st, _ring(e.nodes))
		for o in grid.objects:
			if str(o.k) != "signpost":
				continue
			posts += 1
			var g := str(o.get("greet", ""))
			if g.contains(Adventure.town_name(st, e.a)) or g.contains(Adventure.town_name(st, e.b)):
				named += 1
			if g.contains(" ft ") or g.contains(" mile"):
				unit_ok += 1
			check(int(grid.cells[Vector2i(int(o.wx), int(o.wy))]) == EngineBase.WALL, "a signpost stands on its own square (a post) at %d,%d" % [o.wx, o.wy])
	check(posts >= roads.size(), "signposts stand where roads leave their towns (%d posts on %d roads)" % [posts, roads.size()])
	check(named > 0, "signposts name the towns down the road")
	check(unit_ok == posts, "signposts give distances in feet or miles")
	check(MapObjects.KINDS.has("signpost") and MapObjects.KINDS.signpost.npc and MapObjects.KINDS.has("waymark"), "signposts and milestone shrines are readable object kinds")
	# A junction: somewhere three ways meet.
	var hr := _home_region(st)
	var junctions := 0
	var seen := {}
	for ry in range(hr.y - 6, hr.y + 7):
		for rx in range(hr.x - 6, hr.x + 7):
			for e in Adventure.roads_near_region(st, Vector2i(rx, ry)):
				if seen.has(e.key):
					continue
				seen[e.key] = true
				Adventure._edge_path(st, e)
				for c in e.nodes:
					if Adventure._road_straight(st, c):
						continue
					for p in Adventure.road_posts(st, c):
						if (p.lines as PackedStringArray).size() >= 2:
							junctions += 1
	check(junctions > 0, "junction signposts list more than one town (%d)" % junctions)
	# Distances as a sign gives them.
	check(Adventure.road_distance_text(100.0) == "500 ft", "100 squares reads 500 ft (%s)" % Adventure.road_distance_text(100.0))
	check(Adventure.road_distance_text(1056.0) == "1 mile", "a mile reads 1 mile (%s)" % Adventure.road_distance_text(1056.0))
	check(Adventure.road_distance_text(1584.0) == "1½ miles", "a mile and a half reads 1½ miles (%s)" % Adventure.road_distance_text(1584.0))
	check(Adventure.road_distance_text(2112.0) == "2 miles", "two miles read 2 miles (%s)" % Adventure.road_distance_text(2112.0))
	check(Adventure.road_distance_text(1000.0) == "5,000 ft", "just under a mile stays in feet (%s)" % Adventure.road_distance_text(1000.0))

func _ways(st: Dictionary) -> void:
	print("== waystations")
	var hr := _home_region(st)
	var inns: Array = []
	var shrines: Array = []
	var seen := {}
	var too_close := 0
	var all_ways: Array = []
	for rr in range(0, 9):
		if inns.size() >= 1 and shrines.size() >= 1 and rr > 4:
			break
		for ry in range(hr.y - rr, hr.y + rr + 1):
			for rx in range(hr.x - rr, hr.x + rr + 1):
				if maxi(absi(rx - hr.x), absi(ry - hr.y)) != rr:
					continue
				for e in Adventure.roads_near_region(st, Vector2i(rx, ry)):
					if seen.has(e.key):
						continue
					seen[e.key] = true
					Adventure._edge_path(st, e)
					for c in e.nodes:
						var w := Adventure.road_way(st, c)
						if w.is_empty():
							continue
						if all_ways.any(func(o): return o.ck == c):
							continue
						for o in all_ways:
							if (o.at as Vector2).distance_to(w.at) < Adventure.WAY_GAP - 1.0:
								too_close += 1
						all_ways.append({"ck": c, "at": w.at})
						if str(w.kind) == "inn":
							inns.append(c)
						else:
							shrines.append(c)
	check(not inns.is_empty(), "long roads have roadside inns (%d)" % inns.size())
	check(not shrines.is_empty(), "and milestone shrines (%d)" % shrines.size())
	check(too_close == 0, "no two waystations stand within %d squares" % int(Adventure.WAY_GAP))
	if not inns.is_empty():
		var built := 0
		var ck: Vector2i = inns[0]
		for c in inns:
			var chk := MapStream.chunk(st, c.x, c.y)
			if chk.sites.any(func(s): return str(s.kind) == "inn"):
				if built == 0:
					ck = c
				built += 1
			elif chk.objects.any(func(o): return str(o.k) == "waymark"):
				print("     (no room for an inn at %s: a milestone shrine instead)" % c)
		check(built * 2 >= inns.size(), "most roadside inns find room beside the road (%d of %d)" % [built, inns.size()])
		var ch := MapStream.chunk(st, ck.x, ck.y)
		var inn_sites: Array = ch.sites.filter(func(s): return str(s.kind) == "inn")
		check(inn_sites.size() == 1, "a roadside inn is an inn (site kind inn) for rests")
		check(ch.get("quiet", false), "no wandering monsters come with a roadside inn's chunk")
		check(MapStream.chunk_group(st, ck, ch).get("foes", []).is_empty(), "chunk_group puts no monsters by the inn")
		var keeper: Array = ch.objects.filter(func(o): return str(o.get("role", "")) == "waykeeper")
		check(keeper.size() == 1 and str(keeper[0].greet).contains("Down the road"), "an innkeeper inside tells the miles down the road")
		if inn_sites.size() == 1:
			var rr: Rect2i = inn_sites[0].rect
			var inside := false
			if keeper.size() == 1:
				inside = rr.grow(-1).has_point(Vector2i(int(keeper[0].x), int(keeper[0].y)))
			check(inside, "the innkeeper stands inside the inn")
			# The inn is reachable: flood from the road through the door (doors open) into the inn.
			var cells: PackedByteArray = ch.cells.duplicate()
			for o in ch.objects:
				if MapObjects.KINDS.get(str(o.k), {}).get("door", false):
					cells[int(o.y) * MapStream.CHUNK + int(o.x)] = EngineBase.FLOOR
			var start := -1
			for i in cells.size():
				if int(ch.ground[i]) in [MapGenerator.G_ROAD, MapGenerator.G_COBBLE, MapGenerator.G_FLAG] and cells[i] == EngineBase.FLOOR:
					start = i
					break
			var seen2 := {start: true}
			var q: Array = [start]
			var k := 0
			var got := false
			while k < q.size() and start >= 0:
				var cur: int = q[k]
				k += 1
				var cp := Vector2i(cur % MapStream.CHUNK, cur / MapStream.CHUNK)
				if rr.grow(-1).has_point(cp):
					got = true
					break
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var nb: Vector2i = cp + d
					if nb.x < 0 or nb.y < 0 or nb.x >= MapStream.CHUNK or nb.y >= MapStream.CHUNK:
						continue
					var ni := nb.y * MapStream.CHUNK + nb.x
					if seen2.has(ni) or cells[ni] in [EngineBase.WALL, EngineBase.PIT]:
						continue
					seen2[ni] = true
					q.append(ni)
			check(got, "the inn's door can be reached from the road")
	if not shrines.is_empty():
		var ck2: Vector2i = shrines[0]
		var ch2 := MapStream.chunk(st, ck2.x, ck2.y)
		var mk: Array = ch2.objects.filter(func(o): return str(o.k) == "waymark")
		check(mk.size() == 1 and (str(mk[0].greet).contains(" mile") or str(mk[0].greet).contains(" ft")), "a milestone shrine carries the miles")

# ================================================================ seams and regrowth

func _seams(st: Dictionary) -> void:
	print("== seams and regrowth")
	var roads := _some_roads(st, 2)
	if roads.is_empty():
		check(false, "a road to test seams on")
		return
	var e: Dictionary = roads[0]
	var chunks: Array = _ring(e.nodes)
	var first := _paint(st, chunks)
	# At every seam between two chunks on the road, a road square on one side runs on across it (or only brushes the
	# seam on its way past): no road is cut off at a chunk's edge.
	var ends := 0
	var joined := 0
	for q in first.ground:
		if int(first.ground[q]) != MapGenerator.G_ROAD:
			continue
		var lx: int = posmod(q.x, MapStream.CHUNK)
		var ly: int = posmod(q.y, MapStream.CHUNK)
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var at_edge: bool = (d.x == 1 and lx == MapStream.CHUNK - 1) or (d.x == -1 and lx == 0) or (d.y == 1 and ly == MapStream.CHUNK - 1) or (d.y == -1 and ly == 0)
			if not at_edge or not first.ground.has(q + d):
				continue
			ends += 1
			if _runs_on(first.ground, q, d):
				joined += 1
			elif ends - joined <= 4:
				var nb: Vector2i = q + d
				var nck := Adventure._chunk_of(Vector2(nb))
				print("     road cut at %s -> %s: chunk %s terrain %s lair %s town %s site %s ground %s cell %s" % [q, nb, nck, Adventure.chunk_terrain(st, nck),
					not Lairs.at_chunk(st, nck).is_empty(), Adventure.town_of(st, nck) != Adventure.NO_TOWN, Adventure.site_of(st, nck), first.ground.get(nb, -1), first.cells.get(nb, -1)])
	check(ends > 0 and joined == ends, "roads run on across chunk seams (%d of %d edge squares)" % [joined, ends])
	# Regrowth (and a network client): the same ground from cold caches.
	_clear_caches()
	var again := _paint(st, chunks)
	var diff := 0
	for q in first.ground:
		if int(first.ground[q]) != int(again.ground.get(q, -1)) or int(first.cells[q]) != int(again.cells.get(q, -1)):
			diff += 1
	check(diff == 0, "ground grown again comes back the same, roads and all (%d squares differ)" % diff)
	var objs_a: Array = first.objects.map(func(o): return "%s@%d,%d" % [o.k, o.wx, o.wy])
	var objs_b: Array = again.objects.map(func(o): return "%s@%d,%d" % [o.k, o.wx, o.wy])
	objs_a.sort()
	objs_b.sort()
	check(objs_a == objs_b, "signposts and waystations come back in the same places")
	# Computed from another place first (another chunk's order): the same road.
	_clear_caches()
	var far: Vector2i = (e.nodes as Array)[(e.nodes as Array).size() - 1] + Vector2i(30, 30)
	Adventure.roads_near(st, far)
	var e2 := {}
	for o in Adventure.roads_near(st, (e.nodes as Array)[1]):
		if o.key == e.key:
			e2 = o
	check(not e2.is_empty() and e2.nodes == e.nodes, "a road takes the same way whichever ground was worked out first")

## Whether the road at q, a square at its chunk's edge with the next chunk toward d, isn't cut off there: followed
## for a few squares, it reaches the next chunk, or it goes past (it leaves the window in two places or more: a road
## at a slant touches a seam with its corner squares and turns away again).
func _runs_on(ground: Dictionary, q: Vector2i, d: Vector2i) -> bool:
	const R := 5
	var seen := {q: true}
	var todo: Array = [q]
	var rim: Array = []
	while not todo.is_empty():
		var p: Vector2i = todo.pop_back()
		if (p - q).x * d.x + (p - q).y * d.y >= 1:
			return true
		if maxi(absi(p.x - q.x), absi(p.y - q.y)) == R:
			rim.append(p)
			continue
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var n := p + Vector2i(dx, dy)
				if seen.has(n):
					continue
				seen[n] = true
				if not ground.has(n):
					rim.append(n)   # past the painted ground
				elif int(ground[n]) in ROADISH:
					todo.append(n)
	var ways := 0
	while not rim.is_empty():
		ways += 1
		var grp: Array = [rim.pop_back()]
		while not grp.is_empty():
			var p: Vector2i = grp.pop_back()
			for o in rim.duplicate():
				if maxi(absi(o.x - p.x), absi(o.y - p.y)) <= 1:
					rim.erase(o)
					grp.append(o)
	return ways >= 2

# ================================================================ old saves

func _old_saves(st: Dictionary) -> void:
	print("== older saves keep their world")
	var old := st.duplicate(true)
	old.gen = 2
	var hr := _home_region(old)
	var corner_only := true
	var any := 0
	for ry in range(hr.y - 8, hr.y + 9):
		for rx in range(hr.x - 8, hr.x + 9):
			var t := Adventure.region_town(old, Vector2i(rx, ry))
			if t != Adventure.NO_TOWN:
				any += 1
				if t != Vector2i(rx, ry) * Adventure.REGION + Vector2i(1, 1):
					corner_only = false
	check(any > 0 and corner_only, "a generation-2 save keeps its towns at their regions' (1, 1) chunks (%d towns)" % any)
	check(Adventure.roads_near(old, Adventure._chunk_of(Adventure._home(old)) + Vector2i(5, 0)).is_empty(), "a generation-2 save has no roads near home")
	var road_sq := 0
	for cy in range(-3, 4):
		for cx in range(-3, 6):
			var ch := MapStream.chunk(old, cx, cy)
			for gc in ch.ground:
				if int(gc) == MapGenerator.G_ROAD:
					road_sq += 1
	check(road_sq == 0, "no road squares on a generation-2 map")
	var g1 := st.duplicate(true)
	g1.erase("gen")
	var c1 := MapStream.clean(g1)
	check(Adventure.gen(c1) == 1 and not Adventure.roads_on(c1), "a generation-1 save has no roads either")

func _starts() -> void:
	print("== starts")
	for start in ["town", "ambush", "wild", "camp", "classic"]:
		var st := _world(seed_n + 7, "forest", start)
		var t0 := Adventure.first_town(st)
		var links: Array = Adventure.town_links(st, t0)
		var ok := 0
		for o in links:
			var e := Adventure._edge(st, t0, o)
			Adventure._edge_path(st, e)
			if not (e.pts as PackedVector2Array).is_empty():
				ok += 1
		check(links.size() >= 2 and ok == links.size(), "%s start: the first town has roads to %d towns" % [start, ok])
		# Nothing paints over the start's set piece.
		var sd = st.get("start", {})
		if start == "wild":
			var ur := Adventure.underdark_rect(st)
			var on_caves := 0
			for cy in range(ur.position.y / 20, ur.end.y / 20):
				for cx in range(ur.position.x / 20, ur.end.x / 20):
					var ch := MapStream.chunk(st, cx, cy)
					for gc in ch.ground:
						if int(gc) == MapGenerator.G_ROAD:
							on_caves += 1
			check(on_caves == 0, "wild start: no road into the Underdark caves")
		if start == "ambush":
			# A road from the first town that heads west joins the ambush road rather than running beside it.
			var beside := 0
			var ty := int(sd.town[1])
			for e in Adventure.roads_near(st, Vector2i(1, ty)):
				var nodes: Array = e.nodes
				for i in range(1, nodes.size()):
					var a: Vector2i = nodes[i - 1]
					var b: Vector2i = nodes[i]
					if a.y == b.y and absi(a.y - ty) == 1 and Adventure.site_of(st, Vector2i(a.x, ty)) == "road" and Adventure.site_of(st, Vector2i(b.x, ty)) == "road":
						beside += 1
			check(beside <= 2, "ambush start: roads join the old road instead of running alongside it (%d chunks beside)" % beside)

func _misc(st: Dictionary) -> void:
	print("== the world map and the log")
	var road_col := WorldMapPanel.code_color(MapStream.atlas_code(EngineBase.FLOOR, MapGenerator.G_ROAD), "stone")
	var plain := WorldMapPanel.code_color(MapStream.atlas_code(EngineBase.FLOOR, MapGenerator.G_BIOME), "stone")
	check(road_col != plain, "the world map draws roads in their own colour")
	check(MapDecor.FLOORS.has(MapGenerator.G_ROAD), "the battle map has a road floor")
	var roads := _some_roads(st, 1)
	if not roads.is_empty():
		var e: Dictionary = roads[0]
		var p: Vector2 = (e.pts as PackedVector2Array)[(e.pts as PackedVector2Array).size() / 2]
		check(Adventure.road_at(st, p).get("key", "") == e.key, "road_at finds the road under a point on it")
		check(Adventure.road_at(st, p + Vector2(40, 40)).is_empty() or Adventure.road_at(st, p + Vector2(40, 40)).key != "", "road_at finds nothing (or another road) away from it")
		check(Adventure.road_link(st, e.a, e.b), "road_link knows the two towns are joined")
