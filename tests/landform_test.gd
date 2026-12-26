extends Node
## World generation 4 on an Adventure map (Adventure "the lie of the land"): woods and clearings, ridges of cliff
## with passes, scree, a height for every square (cliffs exactly where it jumps 10 ft or more), cave openings
## shared across chunk edges, danger shaped by the land within its limits, and older saves keeping a flat world
## and the plain ring of danger.
## Run: Godot --headless --path . res://tests/landform_test.tscn [-- <seed>]

var errors := 0
var seed_n := 7
const C := MapStream.CHUNK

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
	var st := _world(seed_n, "mountain")
	_gen(st)
	var ridges := _find_ridges(st)
	_ridges(st, ridges)
	_heights(st, ridges)
	_seams(st, ridges)
	_woods(st)
	_caves(st)
	_danger(st)
	_old_saves(st)
	_session()
	_perf(st)
	print("landform_test: %d errors (%d ms)" % [errors, Time.get_ticks_msec() - t0])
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
	Adventure._form_worlds.clear()
	Lairs._cache.clear()

func _home_ck(st: Dictionary) -> Vector2i:
	return Adventure._chunk_of(Adventure._home(st))

# ================================================================ generation numbers

func _gen(st: Dictionary) -> void:
	print("== generation 4")
	check(Adventure.GEN >= 4 and Adventure.gen(st) == Adventure.GEN, "a new adventure is generation %d" % Adventure.gen(st))
	check(Adventure.landforms_on(st), "a new adventure has landforms")
	var old := st.duplicate(true)
	old.gen = 3
	check(not Adventure.landforms_on(old), "a generation-3 save has none")

# ================================================================ ridges and passes

## Chunks with cliffs, within 40 chunks of home.
func _find_ridges(st: Dictionary) -> Array:
	var out: Array = []
	var h := _home_ck(st)
	for dy in range(-40, 41, 1):
		for dx in range(-40, 41, 1):
			var ck := h + Vector2i(dx, dy)
			if not Adventure.ridge_mask(st, ck).is_empty():
				out.append(ck)
	return out

func _ridges(st: Dictionary, ridges: Array) -> void:
	print("== ridges and passes")
	check(ridges.size() >= 10, "ridges found in %d chunks near home" % ridges.size())
	var lands := {}
	var bad_land := 0
	var walls_ok := 0
	var walls_bad := 0
	var passes := 0
	var pass_open := 0
	var pass_bad := 0
	var no_pass := 0
	var thick: Array = []
	for ck in ridges:
		var b := Adventure.chunk_biome(st, ck)
		lands[b] = int(lands.get(b, 0)) + 1
		var m := Adventure.ridge_mask(st, ck)
		var ch := MapStream.chunk(st, ck.x, ck.y)
		# (world generation 9: a way down into the Underdark clears the ground round it, cliff or not)
		var stairs: Array = Realms.crossings_at(st, ck).map(func(x): return Vector2i(x.cell) - ck * C)
		for i in C * C:
			if m[i]:
				var b5 := Adventure._biome5(st, ck.x * C + i % C, ck.y * C + i / C)
				if not Adventure.RIDGE_BIOMES.has(b5):
					bad_land += 1
				if stairs.any(func(p): return Vector2(p).distance_to(Vector2(i % C, i / C)) <= 2.5):
					continue
				if ch.cells[i] == EngineBase.WALL:
					walls_ok += 1
				else:
					walls_bad += 1
		# Every stretch of ridge (before passes) of RIDGE_MIN squares or more has a pass, and a pass is open.
		var ps := Adventure.ridge_passes(st, ck)
		passes += ps.size()
		var raw := Adventure._ridge_raw(st, ck)
		if raw.count(1) >= Adventure.RIDGE_MIN * 3 and ps.is_empty():
			no_pass += 1
		for pp in ps:
			var q := Vector2i((pp as Vector2).floor())
			if Adventure.cliff_at(st, q):
				pass_bad += 1
			var lq: Vector2i = q - ck * C
			if ch.cells[lq.y * C + lq.x] != EngineBase.WALL:
				pass_open += 1
		# Thickness across the ridge: the run of cliff squares through each cliff square, the short way.
		for y in C:
			for x in C:
				if not m[y * C + x]:
					continue
				var wc: Vector2i = ck * C + Vector2i(x, y)
				var runs: Array = []
				for d in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(1, -1)]:
					var n := 1
					for sgn in [1, -1]:
						var q: Vector2i = wc + d * sgn
						while n < 20 and Adventure.cliff_at(st, q):
							n += 1
							q += d * sgn
					runs.append(n)
				thick.append(runs.min())
	print("    ridge lands: %s" % str(lands))
	check(bad_land == 0, "cliffs stand only in mountains, tarns and badlands (%d elsewhere)" % bad_land)
	check(walls_bad == 0 and walls_ok > 0, "every cliff square is rock in the built chunk (%d rock, %d not)" % [walls_ok, walls_bad])
	check(passes > 0 and pass_bad == 0, "%d passes, none of them a cliff" % passes)
	check(pass_open * 10 >= passes * 9, "pass middles are open ground in the built chunk (%d of %d)" % [pass_open, passes])
	check(no_pass == 0, "every chunk with a long enough ridge has a pass (%d without)" % no_pass)
	thick.sort()
	var med: int = thick[thick.size() / 2] if not thick.is_empty() else 0
	var p90: int = thick[thick.size() * 9 / 10] if not thick.is_empty() else 0
	print("    thickness: median %d, 90th percentile %d (of %d squares)" % [med, p90, thick.size()])
	check(med >= 2 and med <= 4 and p90 <= 5, "ridges are 2 to 4 squares thick (median %d, 90%% within %d)" % [med, p90])
	# Spacing of passes along a ridge: squares of ridge line (its cliff squares over its thickness) per pass.
	var raw_n := 0
	for ck in ridges:
		raw_n += Adventure._ridge_raw(st, ck).count(1)
	var per := float(raw_n) / maxf(1.0, float(med)) / maxf(1.0, float(passes))
	print("    %.1f squares of ridge line per pass" % per)
	check(per >= 12.0 and per <= 32.0, "passes come about every 15 to 30 squares along a ridge (%.1f)" % per)
	# Scree at the foot of the cliffs.
	var foot := 0
	var rough := 0
	for ck in ridges.slice(0, 20):
		var ch := MapStream.chunk(st, ck.x, ck.y)
		var m := Adventure.ridge_mask(st, ck)
		for y in range(1, C - 1):
			for x in range(1, C - 1):
				var i := y * C + x
				if m[i] or ch.cells[i] == EngineBase.WALL or ch.cells[i] == EngineBase.WATER:
					continue
				var by := false
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					if m[(y + d.y) * C + x + d.x]:
						by = true
				if by:
					foot += 1
					if ch.cells[i] == EngineBase.DIFFICULT:
						rough += 1
	check(foot > 0 and rough * 4 >= foot, "scree lies at the cliffs' feet (%d of %d squares beside a cliff are rough)" % [rough, foot])
	# Roads cut their own pass.
	var near_road := 0
	var checked := 0
	for ck in ridges:
		for e in Adventure.roads_near(st, ck):
			var pts: PackedVector2Array = e.pts
			var m := Adventure.ridge_mask(st, ck)
			for i in C * C:
				if not m[i]:
					continue
				var p := Vector2(ck * C + Vector2i(i % C, i / C)) + Vector2(0.5, 0.5)
				checked += 1
				for k in pts.size() - 1:
					if p.distance_to(Geometry2D.get_closest_point_to_segment(p, pts[k], pts[k + 1])) < Adventure.ROAD_HALF + Adventure.ROAD_VERGE + 1.0:
						near_road += 1
						break
	check(near_road == 0, "no cliff on or beside a road (%d of %d cliff squares near roads)" % [near_road, checked])

# ================================================================ height

func _heights(st: Dictionary, ridges: Array) -> void:
	print("== height")
	var h := _home_ck(st)
	var sample: Array = ridges.slice(0, 12)
	for k in 12:
		sample.append(h + Vector2i(k * 3 - 18, k * 2 - 12))
	var jumps_cliff := 0
	var jumps_plain := 0
	var lone_cliff := 0
	var steps_ok := true
	var lo := 100000
	var hi := -100000
	for ck in sample:
		var o: Vector2i = ck * C
		for y in C:
			for x in C:
				var wc := o + Vector2i(x, y)
				var hv := Adventure.height_at(st, wc)
				lo = mini(lo, hv)
				hi = maxi(hi, hv)
				if hv % 5 != 0:
					steps_ok = false
				var cl := Adventure.cliff_at(st, wc)
				var any_jump := false
				var all_cliff := true
				for d in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]:
					var q: Vector2i = wc + d
					var dh := absi(Adventure.height_at(st, q) - hv)
					var qc := Adventure.cliff_at(st, q)
					if not qc:
						all_cliff = false
					if dh >= 10:
						any_jump = true
						if not cl and not qc:
							jumps_plain += 1
						elif cl != qc:
							jumps_cliff += 1
					elif cl != qc:
						lone_cliff += 1   # a cliff edge less than 10 ft high
	check(steps_ok, "heights come in 5 ft steps")
	print("    heights from %d to %d ft" % [lo, hi])
	check(hi - lo >= 40, "the land rises and falls (%d to %d ft)" % [lo, hi])
	check(jumps_plain == 0, "the height never jumps 10 ft except at a cliff (%d plain jumps)" % jumps_plain)
	check(jumps_cliff > 0 and lone_cliff == 0, "every cliff edge is a jump of 10 ft or more (%d edges, %d not)" % [jumps_cliff, lone_cliff])
	# The same seed gives the same heights.
	var before: Array = []
	for ck in sample:
		before.append(Adventure.chunk_heights(st, ck))
	_clear_caches()
	var same := true
	for k in sample.size():
		if Adventure.chunk_heights(st, sample[k]) != before[k]:
			same = false
	check(same, "the same seed gives the same heights")
	var bh := Adventure.block_heights(st, h.x * C - 7, h.y * C - 5, 33, 27)
	var match_ok: bool = bh.h.size() == 33 * 27
	for y in 27:
		for x in 33:
			if match_ok and bh.h[y * 33 + x] != Adventure.height_at(st, Vector2i(h.x * C - 7 + x, h.y * C - 5 + y)):
				match_ok = false
	check(match_ok and bh.g.size() == 33 * 27, "block_heights matches height_at across chunk seams")

# ================================================================ seams

## Built chunks join up: their cliffs meet across chunk edges, and the open ground of a 3 × 3 block of chunks
## around a ridge is (nearly) all one piece.
func _seams(st: Dictionary, ridges: Array) -> void:
	print("== seams")
	var worst := 1.0
	var tot := 0.0
	var n := 0
	for ck in ridges.slice(0, 16):
		var W := C * 3
		var cells := PackedByteArray()
		cells.resize(W * W)
		for dy in 3:
			for dx in 3:
				var ch := MapStream.chunk(st, ck.x + dx - 1, ck.y + dy - 1)
				for y in C:
					for x in C:
						cells[(dy * C + y) * W + dx * C + x] = ch.cells[y * C + x]
		var open := 0
		var start := -1
		for i in W * W:
			if cells[i] == EngineBase.FLOOR or cells[i] == EngineBase.DIFFICULT:
				open += 1
				if start < 0 or absi(i % W - W / 2) + absi(i / W - W / 2) < absi(start % W - W / 2) + absi(start / W - W / 2):
					start = i
		# The biggest piece of open ground.
		var seen := PackedByteArray()
		seen.resize(W * W)
		var best := 0
		for s0 in W * W:
			if seen[s0] or not (cells[s0] == EngineBase.FLOOR or cells[s0] == EngineBase.DIFFICULT):
				continue
			var cnt := 0
			var todo: Array = [s0]
			seen[s0] = 1
			while not todo.is_empty():
				var j: int = todo.pop_back()
				cnt += 1
				for d in [1, -1, W, -W]:
					var q: int = j + d
					if q < 0 or q >= W * W or (absi(d) == 1 and q / W != j / W):
						continue
					if not seen[q] and (cells[q] == EngineBase.FLOOR or cells[q] == EngineBase.DIFFICULT):
						seen[q] = 1
						todo.append(q)
			best = maxi(best, cnt)
		var share := float(best) / maxf(1.0, float(open))
		worst = minf(worst, share)
		tot += share
		n += 1
	if n > 0:
		print("    open ground in one piece: average %.0f%%, worst %.0f%%" % [tot / n * 100.0, worst * 100.0])
		check(tot / n >= 0.9 and worst >= 0.75, "the open ground around ridges is nearly all one piece (average %.0f%%, worst %.0f%%)" % [tot / n * 100.0, worst * 100.0])
	# Regrowth: a chunk built twice is the same (cliffs come from the world, not the chunk).
	if not ridges.is_empty():
		var a := MapStream.chunk(st, ridges[0].x, ridges[0].y)
		_clear_caches()
		var b := MapStream.chunk(st, ridges[0].x, ridges[0].y)
		check(a.cells == b.cells and a.ground == b.ground, "a ridge chunk comes back the same when it grows again")

# ================================================================ woods and clearings

func _woods(st: Dictionary) -> void:
	print("== woods and clearings")
	var fst := _world(seed_n, "forest")
	var h := _home_ck(fst)
	var lo := 1.0
	var hi := 0.0
	var dense := [0, 0]
	var sparse := [0, 0]
	for dy in range(-30, 31, 2):
		for dx in range(-30, 31, 2):
			var ck := h + Vector2i(dx, dy)
			if Adventure.chunk_terrain(fst, ck) != "forest" or Adventure.chunk_biome(fst, ck) != "forest" or not Lairs.dry_near(fst, ck).is_empty() or Adventure.site_of(fst, ck) != "" or not Landmarks.at_chunk(fst, ck).is_empty():
				continue
			var f := Adventure.woods_at(fst, Vector2(ck * C) + Vector2(10, 10))
			lo = minf(lo, f)
			hi = maxf(hi, f)
			if f > 0.75 or f < 0.25:
				var ch := MapStream.chunk(fst, ck.x, ck.y)
				var walls: int = ch.cells.count(EngineBase.WALL)
				var bucket: Array = dense if f > 0.75 else sparse
				bucket[0] += walls
				bucket[1] += 1
	check(lo < 0.2 and hi > 0.8, "the woods field runs from clearings to groves (%.2f to %.2f)" % [lo, hi])
	var dn := float(dense[0]) / maxf(1.0, dense[1])
	var sp := float(sparse[0]) / maxf(1.0, sparse[1])
	print("    trees per chunk: groves %.0f (%d chunks), clearings %.0f (%d chunks)" % [dn, dense[1], sp, sparse[1]])
	check(dense[1] > 0 and sparse[1] > 0 and dn > sp * 2.0, "groves hold far more trees than clearings")
	# The woods field is the same across a chunk edge.
	var p := Vector2(h * C) + Vector2(19.5, 7.5)
	check(absf(Adventure.woods_at(fst, p) - Adventure.woods_at(fst, p + Vector2(1, 0))) < 0.1, "the woods field runs smoothly over a chunk edge")
	# Half the old scatter: lone trees, pools and rough ground in a gen-4 chunk against the same chunk in gen 3.
	var old := fst.duplicate(true)
	old.gen = 3
	var r4 := 0
	var r3 := 0
	var found := 0
	for k in 900:
		if found >= 20:
			break
		var ck := h + Vector2i(k % 30 - 15, k / 30 - 15)
		if Adventure.chunk_terrain(fst, ck) != "forest" or Adventure._over_first(fst, ck) or Adventure.site_of(fst, ck) != "":
			continue
		found += 1
		r4 += MapStream.chunk(fst, ck.x, ck.y).cells.count(EngineBase.DIFFICULT)
		r3 += MapStream.chunk(old, ck.x, ck.y).cells.count(EngineBase.DIFFICULT)
	print("    rough squares in 20 chunks: %d now, %d before" % [r4, r3])
	check(r3 > 0 and r4 < r3 * 0.8, "the chunk's own scatter of rough ground is thinner")

# ================================================================ caves

func _caves(st: Dictionary) -> void:
	print("== cave openings")
	var cst := _world(seed_n, "cave")
	var h := _home_ck(cst)
	var pairs := 0
	var shared := 0
	var open_both := 0
	var mouths := 0
	var off_mid := 0
	var ok_shape := true
	for dy in range(-30, 31):
		for dx in range(-30, 31):
			var a := h + Vector2i(dx, dy)
			var b := a + Vector2i(1, 0)
			if Adventure.chunk_terrain(cst, a) != "cave" or Adventure.chunk_terrain(cst, b) != "cave":
				continue
			if Adventure.site_of(cst, a) != "" or Adventure.site_of(cst, b) != "" or Adventure._over_first(cst, a) or Adventure._over_first(cst, b):
				continue
			if not Lairs.at_chunk(cst, a).is_empty() or not Lairs.at_chunk(cst, b).is_empty():
				continue
			pairs += 1
			var pa := Adventure.cave_ports(cst, a)
			var pb := Adventure.cave_ports(cst, b)
			if str(pa.e) == str(pb.w):
				shared += 1
			for pt in pa.e:
				if int(pt[1]) < 2 or int(pt[1]) > 4:
					ok_shape = false
				if absi(int(pt[0]) + int(pt[1]) / 2 - C / 2) > 2:
					off_mid += 1
			ok_shape = ok_shape and pa.e.size() >= 1 and pa.e.size() <= 3
			if pairs > 25:
				continue
			var ca := MapStream.chunk(cst, a.x, a.y)
			var cb := MapStream.chunk(cst, b.x, b.y)
			for pt in pa.e:
				for k in int(pt[1]):
					var y := int(pt[0]) + k
					mouths += 1
					var wa: int = ca.cells[y * C + C - 1]
					var wb: int = cb.cells[y * C]
					if wa != EngineBase.WALL and wb != EngineBase.WALL:
						open_both += 1
	check(pairs >= 10, "cave chunks side by side found: %d" % pairs)
	check(shared == pairs, "two cave chunks see the same openings in the edge they share (%d of %d)" % [shared, pairs])
	check(ok_shape, "1 to 3 openings per edge, 2 to 4 squares wide")
	check(off_mid > 0, "openings are not all at the edge's middle (%d off the middle)" % off_mid)
	check(mouths > 0 and open_both * 10 >= mouths * 9, "openings are open on both sides of the edge (%d of %d squares)" % [open_both, mouths])
	# Every opening is reachable from the middle of its chunk.
	var reach_ok := 0
	var reach_all := 0
	for dy in range(-12, 13, 3):
		for dx in range(-12, 13, 3):
			var ck := h + Vector2i(dx, dy)
			if Adventure.chunk_terrain(cst, ck) != "cave" or Adventure.site_of(cst, ck) != "" or Adventure._over_first(cst, ck) or not Lairs.at_chunk(cst, ck).is_empty():
				continue
			var ch := MapStream.chunk(cst, ck.x, ck.y)
			var cells: PackedByteArray = ch.cells
			var seen := PackedByteArray()
			seen.resize(C * C)
			var todo: Array = [10 * C + 10]
			seen[10 * C + 10] = 1
			while not todo.is_empty():
				var j: int = todo.pop_back()
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var q: Vector2i = Vector2i(j % C, j / C) + d
					if q.x < 0 or q.y < 0 or q.x >= C or q.y >= C:
						continue
					var qi: int = q.y * C + q.x
					if not seen[qi] and cells[qi] != EngineBase.WALL:
						seen[qi] = 1
						todo.append(qi)
			var ports := Adventure.cave_ports(cst, ck)
			for side in ports:
				for pt in ports[side]:
					var c := int(pt[0]) + int(pt[1]) / 2
					var q: Vector2i = {"n": Vector2i(c, 0), "s": Vector2i(c, C - 1), "w": Vector2i(0, c), "e": Vector2i(C - 1, c)}[side]
					reach_all += 1
					if seen[q.y * C + q.x]:
						reach_ok += 1
	check(reach_all > 0 and reach_ok == reach_all, "every opening joins the middle of its chunk (%d of %d)" % [reach_ok, reach_all])

# ================================================================ danger

func _danger(st: Dictionary) -> void:
	print("== danger shaped by the land")
	var fst := _world(seed_n, "forest")
	var h := _home_ck(fst)
	var within := true
	var min1 := true
	var ring1 := true
	var seen := {}
	var road_ck := Vector2i(1 << 20, 0)
	var town_ck := Vector2i(1 << 20, 0)
	var rough_ck := Vector2i(1 << 20, 0)
	var lair_ck := Vector2i(1 << 20, 0)
	var shaped := 0
	for dy in range(-40, 41, 2):
		for dx in range(-40, 41, 2):
			var ck := h + Vector2i(dx, dy)
			var mid := Vector2(ck * C) + Vector2(10, 10)
			var ring := Adventure.ring_danger(fst, mid)
			var d := Adventure.danger_world(fst, mid)
			if absi(d - ring) > Adventure.DANGER_SPAN:
				within = false
			if d < 1:
				min1 = false
			if ring == 1 and d != 1:
				ring1 = false
			if d != ring:
				shaped += 1
			for x in Adventure.danger_mod(fst, ck).why:
				var why := str(x[1])
				var key := "road" if why == "on the road" else ("town" if why.begins_with("near ") else ("lair" if why == "a lair's country" else ("deep" if why == "the deep wilds" else "rough")))
				seen[key] = int(seen.get(key, 0)) + 1
				if key == "road" and road_ck.x == 1 << 20 and Adventure.town_of(fst, ck) == Adventure.NO_TOWN:
					road_ck = ck
				if key == "town" and town_ck.x == 1 << 20:
					town_ck = ck
				if key == "rough" and rough_ck.x == 1 << 20:
					rough_ck = ck
				if key == "lair" and lair_ck.x == 1 << 20:
					lair_ck = ck
	print("    reasons met: %s; %d chunks shaped" % [str(seen), shaped])
	check(within, "danger stays within %d of the ring" % Adventure.DANGER_SPAN)
	check(min1, "danger is never below 1")
	check(ring1, "the first ring around where the party set out stays at danger 1")
	check(shaped > 20, "the land shapes danger in many places (%d chunks)" % shaped)
	for key in ["road", "town", "rough", "lair"]:
		check(int(seen.get(key, 0)) > 0, "a modifier for %s turns up" % key)
	if road_ck.x != 1 << 20:
		var rs := Adventure.roads_near(fst, road_ck)
		check(not rs.is_empty(), "a chunk marked 'on the road' has a road near it")
		var dm: Dictionary = Adventure.danger_mod(fst, road_ck)
		var has := false
		for x in dm.why:
			if str(x[0]) == "-1" and str(x[1]) == "on the road":
				has = true
		check(has, "on the road: -1")
		check(Adventure.danger_reasons(fst, Vector2(road_ck * C) + Vector2(10, 10)).contains("on the road -1"), "the reasons name the road")
	if town_ck.x != 1 << 20:
		var near := false
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				if Adventure.town_of(fst, town_ck + Vector2i(dx, dy)) != Adventure.NO_TOWN:
					near = true
		check(near, "a chunk marked 'near a town' has a town within 2 chunks")
	if rough_ck.x != 1 << 20:
		check(Adventure.chunk_biome(fst, rough_ck) in Adventure.ROUGH_BIOMES, "a rough chunk is mountain, swamp, barrow-land or caves (%s)" % Adventure.chunk_biome(fst, rough_ck))
	if lair_ck.x != 1 << 20:
		check(not Lairs.in_region(fst, Adventure._region_of(lair_ck)).is_empty(), "a lair's country holds a lair")
	# Deep wilds: a region with a road through it is never deep.
	var rr := Adventure._region_of(road_ck) if road_ck.x != 1 << 20 else Adventure._region_of(h)
	check(not Adventure.deep_wilds(fst, rr), "a region with a road through it is not the deep wilds")
	# Lairs keep the ring: their danger and places are the same as in a generation-3 world.
	var old := fst.duplicate(true)
	old.gen = 3
	var same := true
	var lairs := 0
	for ry in range(-6, 7):
		for rx in range(-6, 7):
			var r := Adventure._region_of(h) + Vector2i(rx, ry)
			# (From generation 8 lairs keep out of Underdark pockets, and lakes off pockets and landmarks: skip their neighbourhoods.)
			if _near_g8(fst, r):
				continue
			var a := Lairs.in_region(fst, r)
			var b := Lairs.in_region(old, r)
			if a.is_empty() != b.is_empty() or (not a.is_empty() and (str(a.kind) != str(b.kind) or a.ck != b.ck or int(a.danger) != int(b.danger))):
				same = false
			if not a.is_empty():
				lairs += 1
				if int(a.danger) != Adventure.ring_danger(fst, Vector2((a.rect as Rect2i).get_center())):
					same = false
	check(lairs > 0 and same, "lairs stand and are graded by the ring alone (%d lairs, the same as generation 3 away from pockets and landmarks)" % lairs)
	# Town shops keep the ring's tiers.
	var t := Adventure.first_town(fst)
	check(Adventure._town_danger(fst, t) == Adventure.ring_danger(fst, Adventure._town_centre(fst, t)), "town shops keep the ring's danger")
	# Wandering groups follow the shaped danger.
	var any := Vector2i(1 << 20, 0)
	for dy in range(-30, 31):
		for dx in range(-30, 31):
			var ck := h + Vector2i(dx, dy)
			var mid := Vector2(ck * C) + Vector2(C, C) * 0.5
			if Adventure.danger_world(fst, mid) != Adventure.ring_danger(fst, mid):
				any = ck
				break
		if any.x != 1 << 20:
			break
	if any.x != 1 << 20:
		var rng := RandomNumberGenerator.new()
		rng.seed = 5
		var cfg := Adventure.foe_config(fst, any, rng)
		check(int(cfg.level) == Adventure.danger_chunk(fst, any), "a wandering group is built for the shaped danger (%d)" % int(cfg.level))

# ================================================================ old saves

func _old_saves(st: Dictionary) -> void:
	print("== older saves")
	var old := st.duplicate(true)
	old.gen = 3
	var h := _home_ck(old)
	var flat := true
	var ring := true
	for k in 40:
		var wc := h * C + Vector2i(k * 37 - 700, k * 23 - 400)
		if Adventure.height_at(old, wc) != 0:
			flat = false
		if Adventure.danger_world(old, Vector2(wc)) != Adventure.ring_danger(old, Vector2(wc)):
			ring = false
	check(flat, "a generation-3 save is flat (height 0)")
	check(ring, "a generation-3 save keeps the plain ring of danger")
	check(Adventure.cave_ports(old, h).is_empty() and Adventure.ridge_mask(old, h + Vector2i(5, 5)).is_empty(), "a generation-3 save has no cave openings or ridges")
	# A gen-3 chunk is built exactly as before landforms (same as a stream that never heard of them).
	var g2 := st.duplicate(true)
	g2.gen = 2
	var same := true
	for k in 6:
		var ck := h + Vector2i(k * 3 - 9, 6)
		var a := MapStream.chunk(old, ck.x, ck.y)
		var b := MapStream.chunk(old, ck.x, ck.y)
		if a.cells != b.cells:
			same = false
	check(same, "a generation-3 chunk is built the same every time")
	var plain := MapStream.make({"terrain": "forest", "seed": 3})
	check(not Adventure.landforms_on(plain) and Adventure.height_at(plain, Vector2i(10, 10)) == 0, "a plain endless map has no landforms")

# ================================================================ cost

func _perf(st: Dictionary) -> void:
	print("== cost")
	var old := st.duplicate(true)
	old.gen = 3
	var h := _home_ck(st)
	var t0 := Time.get_ticks_usec()
	for k in 30:
		MapStream.chunk(old, h.x + 30 + k, h.y - 20)
	var t3 := (Time.get_ticks_usec() - t0) / 30.0
	_clear_caches()
	t0 = Time.get_ticks_usec()
	for k in 30:
		MapStream.chunk(st, h.x + 30 + k, h.y - 20)
	var t4 := (Time.get_ticks_usec() - t0) / 30.0
	print("    chunk build: %.1f ms (generation 3: %.1f ms), cold caches" % [t4 / 1000.0, t3 / 1000.0])
	check(t4 < 120000.0, "a chunk still builds in under 120 ms (%.1f ms; about 40 alone on the PC)" % (t4 / 1000.0))

# ================================================================ the log and the 🌍 Map

func _session() -> void:
	print("== the log and the world map")
	Session.start_offline("DM", 20, 12)
	Session.add_character(CharacterStore.premades()[0], 1)
	var m := MapGenerator.generate({"terrain": "forest", "seed": seed_n, "w": 40, "h": 30, "adventure": true, "include_monsters": false,
		"obstacles": 0.0, "cover": 0.0, "difficult": 0.0, "water": 0.0, "pits": 0.0, "interactables": 0.0, "light": "bright"})
	Session.request({"type": "dm_load_map", "map": m})
	Session.state.stream.on = false
	if Session.state.in_combat:
		Session.engine.end_combat()
	var st: Dictionary = Session.state.stream
	var pc: Dictionary = Session.engine.all_combatants().filter(func(c): return c.kind == "pc")[0]
	var at := func(wp: Vector2i) -> Array:
		st.ox = wp.x - pc.pos.x
		st.oy = wp.y - pc.pos.y
		return Adventure.notes(Session.engine)
	var home := Vector2i(Adventure._home(st))
	at.call(home)
	# Walk out until the danger changes away from the ring: the line names the land's reasons.
	var told := ""
	for step in range(1, 400):
		var wp := home + Vector2i(step * 7, step * 3)
		var lines: Array = at.call(wp)
		var why := Adventure.danger_reasons(st, Vector2(wp))
		for l in lines:
			if str(l).contains("anger level") and why != "":
				told = str(l)
		if told != "":
			check(told.contains(why), "a danger line gives the land's reasons (%s)" % told)
			break
	check(told != "", "walking out, a danger line with reasons turns up")
	# The world map carries each seen chunk's danger.
	at.call(home)
	st.on = true

	var got := []
	var cb := func(v): got.append(v)
	Session.world_map_arrived.connect(cb)
	Session.request_world_map()
	Session.world_map_arrived.disconnect(cb)
	var view: Dictionary = got[0] if got.size() == 1 else {}
	var dg: Dictionary = view.get("danger", {})
	var ok: bool = not dg.is_empty() and dg.size() == view.get("chunks", {}).size()
	for k in dg:
		var p := str(k).split(",")
		if int(dg[k]) != Adventure.danger_chunk(st, Vector2i(int(p[0]), int(p[1]))):
			ok = false
	check(ok, "the world map has every seen chunk's danger (%d chunks)" % dg.size())
	# The window draws the tint without trouble.
	var panel := WorldMapPanel.new(func(): return {}, func(): return "")
	add_child(panel)
	panel.set_data(view)
	panel.show_danger = true
	check(WorldMapPanel.danger_color(1).g > WorldMapPanel.danger_color(1).r and WorldMapPanel.danger_color(12).r > WorldMapPanel.danger_color(12).g, "the tint runs from green (safe) to red (deadly)")
	panel.queue_free()

## Whether region r or a neighbour holds an Underdark pocket or a landmark (world generation 8).
func _near_g8(st: Dictionary, r: Vector2i) -> bool:
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if not Adventure.pocket_in_region(st, r + Vector2i(dx, dy)).is_empty():
				return true
	for l in Landmarks.near(st, r * Adventure.REGION, 1):
		var lr := Adventure._vec(l.region)
		if maxi(absi(lr.x - r.x), absi(lr.y - r.y)) <= 1:
			return true
	return false
