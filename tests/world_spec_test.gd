extends Node
## World Painter I (armory chat 18, WorldSpec): a world is a seed plus a spec the generator reads, and it can be
## finite. Default spec = the old world square for square; every dial moves the land the way it says over a 200 × 200
## region sample; finite worlds have continents, climate bands, rim walls and (a planet) an east-west wrap with polar
## ice; a painted patch blends into the endless world; the start is temperate, dry and safe; artifact seats.
## Run: Godot --headless --path . res://tests/world_spec_test.tscn [-- <seed>]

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
	_spec_basics()
	_default_matches()
	_dials()
	_finite_worlds()
	_rim()
	_wrap()
	_patch()
	_starts()
	_seats()
	_saves()
	_in_play()
	print("world_spec_test: %d errors (%d ms)" % [errors, Time.get_ticks_msec() - t0])
	print("FAILS: %d" % errors)
	get_tree().quit(1 if errors > 0 else 0)

func _world(sd: int, spec := {}) -> Dictionary:
	var set := {"terrain": "forest", "seed": sd, "w": 40, "h": 30, "adventure": true, "include_monsters": false}
	if not spec.is_empty():
		set.world = spec
	return MapGenerator.generate(set).stream

func _home_r(st: Dictionary) -> Vector2i:
	return Adventure._region_of(Adventure._chunk_of(Adventure._home(st)))

func _endless(dials: Dictionary) -> Dictionary:
	return WorldSpec.make("endless", "isle", "", dials)

# ================================================================ the spec itself

func _spec_basics() -> void:
	print("== the spec")
	var d := WorldSpec.defaults()
	check(str(d.mode) == "endless" and d.dials.size() == WorldSpec.DIALS.size(), "defaults: endless, every dial (%d)" % d.dials.size())
	var c := WorldSpec.clean({"mode": "finite", "size": "planet", "dials": {"water": 7.0, "continents": 99, "underdark": 0, "bogus": 1}, "peoples": {"dwarf": 9, "nobody": 1}})
	check(str(c.edge) == "wrap" and float(c.dials.water) == 1.0 and int(c.dials.continents) == 8 and c.dials.underdark == false and not c.dials.has("bogus"),
		"clean: a planet wraps, dials held to their range, unknown dials dropped")
	check(float(c.peoples.get("dwarf", 0)) == 4.0 and not c.peoples.has("nobody"), "clean: peoples weights held to 0-4, unknown peoples dropped")
	check(WorldSpec.make("patch", "planet").edge == "ocean", "a painted patch can't wrap")
	var sizes := {}
	for s in ["isle", "kingdom", "continent", "planet"]:
		sizes[s] = WorldSpec.size_sq(WorldSpec.make("finite", s))
	check(sizes.isle == Vector2i(10560, 10560), "Isle: about 10 miles a side (%s squares)" % str(sizes.isle))
	check(absi(sizes.kingdom.x - 60 * 1056) <= 80 and absi(sizes.continent.x - 250 * 1056) <= 80, "Kingdom about 60 miles, Continent about 250")
	check(absi(sizes.planet.x - 1000 * 1056) <= 80 and sizes.planet.y * 2 == sizes.planet.x, "Planet about 1,000 miles around, half as far pole to pole")
	var cu := WorldSpec.make("finite", "custom", "", {}, [25, 8])
	check(WorldSpec.size_sq(cu) == Vector2i(26400, 8480) and str(cu.edge) == "ocean", "custom size in miles (25 × 8 → %s)" % str(WorldSpec.size_sq(cu)))
	var held := WorldSpec.size_sq(WorldSpec.make("finite", "custom", "", {}, [0, 99999]))
	var lim := WorldSpec.size_sq(WorldSpec.make("finite", "custom", "", {}, [WorldSpec.CUSTOM_MIN, WorldSpec.CUSTOM_MAX]))
	check(held == lim, "custom sizes are held to %d-%d miles" % [WorldSpec.CUSTOM_MIN, WorldSpec.CUSTOM_MAX])
	for size in WorldSpec.SIZE_ORDER:
		check(WorldSpec.SIZES.has(size), "preset %s listed" % size)

# ================================================================ default spec = the old world

func _default_matches() -> void:
	print("== a default spec gives the same world, square for square")
	var a := _world(seed_n)
	var hc := Adventure._chunk_of(Adventure._home(a))
	var picks: Array = []
	for dy in range(-4, 5):
		for dx in range(-4, 5):
			picks.append(hc + Vector2i(dx, dy))
	for i in 40:
		picks.append(hc + Vector2i((i * 37) % 81 - 40, (i * 53) % 61 - 30))
	var want := {}
	for ck in picks:
		want[ck] = _sig(MapStream.chunk(a, ck.x, ck.y))
	var hr := _home_r(a)
	var towns_a := Adventure.towns_in(a, hr - Vector2i(12, 12), hr + Vector2i(12, 12))
	var probe_a := _probe(a)
	var b := _world(seed_n, WorldSpec.defaults())
	check(Adventure.gen(a) == Adventure.GEN and Adventure.gen(b) == WorldSpec.GEN and WorldSpec.on(b) and not WorldSpec.on(a),
		"the spec world is generation %d, the plain one %d" % [Adventure.gen(b), Adventure.gen(a)])
	var same := 0
	var first_bad := ""
	for ck in picks:
		if _sig(MapStream.chunk(b, ck.x, ck.y)) == want[ck]:
			same += 1
		elif first_bad == "":
			first_bad = str(ck)
	check(same == picks.size(), "%d of %d chunks identical (cells, ground, props, objects, sites)%s" % [same, picks.size(), "" if first_bad == "" else " first differs at " + first_bad])
	check(Adventure.towns_in(b, hr - Vector2i(12, 12), hr + Vector2i(12, 12)) == towns_a, "the same %d towns in 25 × 25 regions" % towns_a.size())
	check(_probe(b) == probe_a, "the same biomes, sea, heights, woods, danger, rivers and peoples at 400 sample points")

func _sig(ch: Dictionary) -> String:
	return "%s|%s|%s|%s|%s|%s" % [hash(ch.cells), hash(ch.ground), str(ch.props).hash(), str(ch.objects).hash(), str(ch.get("sites", [])).hash(), str(ch.get("terrain", ""))]

func _probe(st: Dictionary) -> String:
	var out := PackedStringArray()
	var home := Adventure._home(st)
	for i in 400:
		var p := home + Vector2((i * 97) % 1601 - 800, (i * 61) % 1201 - 600) * 3.0
		out.append("%s %.6f %.6f %.4f %d" % [Adventure.biome_at(st, p), Adventure.sea_value(st, p), Adventure.height_value(st, p), Adventure.woods_at(st, p), Adventure.ring_danger(st, p)])
	var ck := Adventure._chunk_of(home) + Vector2i(30, 10)
	out.append(str(Adventure.rivers_near(st, ck).size()))
	for t in Adventure.towns_in(st, _home_r(st) - Vector2i(8, 8), _home_r(st) + Vector2i(8, 8)):
		out.append(Adventure.town_people(st, t))
		out.append(str(Adventure.town_links(st, t)))
	return "\n".join(out)

# ================================================================ dials

func _dials() -> void:
	print("== every dial moves the land the way it says (200 × 200 regions)")
	var base := _world(seed_n)
	var r0 := _home_r(base) - Vector2i(100, 100)
	var cache := {}
	var sh := func(dials: Dictionary) -> Dictionary:
		var key := str(dials)
		if not cache.has(key):
			cache[key] = WorldSpec.shares(_world(seed_n, _endless(dials)), r0, 200)
		return cache[key]
	var lo: Dictionary
	var hi: Dictionary
	lo = sh.call({"water": 0.2})
	hi = sh.call({"water": 0.8})
	check(hi.sea > lo.sea + 0.1, "water: sea %d%% → %d%%" % [lo.sea * 100, hi.sea * 100])
	lo = sh.call({"mountains": 0.2})
	hi = sh.call({"mountains": 0.8})
	check(hi.mountain > lo.mountain + 0.03, "mountains: %.1f%% → %.1f%%" % [lo.mountain * 100, hi.mountain * 100])
	lo = sh.call({"heat": 0.2})
	hi = sh.call({"heat": 0.8})
	check(lo.arctic > hi.arctic + 0.05, "temperature: snow lands %d%% when cold, %d%% when warm" % [lo.arctic * 100, hi.arctic * 100])
	lo = sh.call({"moisture": 0.2})
	hi = sh.call({"moisture": 0.8})
	check(hi.swamp > lo.swamp and lo.badlands > hi.badlands + 0.03, "moisture: swamp %.1f%% → %.1f%%, badlands %.1f%% → %.1f%%" % [lo.swamp * 100, hi.swamp * 100, lo.badlands * 100, hi.badlands * 100])
	lo = sh.call({"caves": 0.1})
	hi = sh.call({"caves": 0.9})
	check(hi.cave > lo.cave, "caves: %.2f%% → %.2f%%" % [lo.cave * 100, hi.cave * 100])
	lo = sh.call({"barrows": 0.1})
	hi = sh.call({"barrows": 0.9})
	check(hi.graveyard > lo.graveyard, "barrow-lands: %.2f%% → %.2f%%" % [lo.graveyard * 100, hi.graveyard * 100])
	var d0: Dictionary = sh.call({})
	var dd: Dictionary = WorldSpec.shares(base, r0, 200)
	check(str(d0) == str(dd), "the default dials sample just like no spec (sea %d%%, forest %d%%)" % [dd.sea * 100, dd.forest * 100])
	# Ruggedness: the high ground is more broken (the height changes more from one spot to the next, 10 squares on).
	var rough := func(st: Dictionary) -> float:
		var s := 0.0
		var home := Adventure._home(st)
		for i in 3000:
			var p := home + Vector2((i * 131) % 4001 - 2000, (i * 71) % 4001 - 2000) * 2.0
			s += absf(Adventure.height_value(st, p) - Adventure.height_value(st, p + Vector2(10, 0)))
		return s / 3000.0
	var vlo: float = rough.call(_world(seed_n, _endless({"rugged": 0.0})))
	var vhi: float = rough.call(_world(seed_n, _endless({"rugged": 1.0})))
	check(vhi > vlo * 1.15, "ruggedness: height change over 10 squares %.4f → %.4f" % [vlo, vhi])
	# Lakes: lake squares at sample points.
	var lakes := func(st: Dictionary) -> int:
		var n := 0
		var home := Vector2i(Adventure._home(st))
		for i in 6000:
			var wc := home + Vector2i((i * 131) % 4001 - 2000, (i * 71) % 4001 - 2000) * 3
			if Adventure.water_kind(st, wc.x, wc.y, []) == Adventure.W_LAKE:
				n += 1
		return n
	var llo: int = lakes.call(_world(seed_n, _endless({"lakes": 0.1})))
	var lhi: int = lakes.call(_world(seed_n, _endless({"lakes": 0.9})))
	check(lhi > llo, "lakes: %d → %d lake squares in 6,000" % [llo, lhi])
	# Rivers: courses traced near a block of chunks.
	var rivers := func(st: Dictionary) -> int:
		var w := {}
		var hc := Adventure._chunk_of(Adventure._home(st))
		for dy in range(-30, 31, 10):
			for dx in range(-30, 31, 10):
				w = Adventure._trace_near(st, hc + Vector2i(dx, dy))
		return w.rivers.size()
	var rlo: int = rivers.call(_world(seed_n, _endless({"rivers": 0.0})))
	var rhi: int = rivers.call(_world(seed_n, _endless({"rivers": 1.0})))
	var rmid: int = rivers.call(_world(seed_n, _endless({})))
	check(rlo == 0 and rhi > rmid and rmid > 0, "rivers: %d with the dial at 0, %d at default, %d at full" % [rlo, rmid, rhi])
	# Forest cover: how thick the woods are, on average.
	var woods := func(st: Dictionary) -> float:
		var s := 0.0
		var home := Adventure._home(st)
		for i in 2000:
			s += Adventure.woods_at(st, home + Vector2((i * 131) % 2001 - 1000, (i * 71) % 2001 - 1000))
		return s / 2000.0
	var wlo: float = woods.call(_world(seed_n, _endless({"forest": 0.1})))
	var whi: float = woods.call(_world(seed_n, _endless({"forest": 0.9})))
	check(whi > wlo + 0.2, "forest cover: woods %.2f → %.2f" % [wlo, whi])
	# Danger: how deadly it is 450 squares out.
	var dg := func(st: Dictionary) -> int:
		return Adventure.ring_danger(st, Adventure._home(st) + Vector2(450, 0))
	var glo: int = dg.call(_world(seed_n, _endless({"danger": 0.0})))
	var gmid: int = dg.call(_world(seed_n, _endless({})))
	var ghi: int = dg.call(_world(seed_n, _endless({"danger": 1.0})))
	check(glo < gmid and gmid < ghi and gmid == dg.call(base), "danger 450 squares out: %d / %d / %d" % [glo, gmid, ghi])
	# Towns and roads over 40 × 40 regions.
	var towns := func(st: Dictionary) -> Array:
		var hr := _home_r(st)
		return Adventure.towns_in(st, hr - Vector2i(20, 20), hr + Vector2i(19, 19))
	var tlo: Array = towns.call(_world(seed_n, _endless({"towns": 0.15})))
	var thi: Array = towns.call(_world(seed_n, _endless({"towns": 0.85})))
	check(thi.size() > tlo.size() * 2, "towns: %d → %d in 40 × 40 regions" % [tlo.size(), thi.size()])
	var links := func(st: Dictionary) -> float:
		var hr := _home_r(st)
		var ts := Adventure.towns_in(st, hr - Vector2i(10, 10), hr + Vector2i(10, 10))
		var n := 0
		for t in ts:
			n += Adventure.town_links(st, t).size()
		return float(n) / maxf(1.0, ts.size())
	var klo: float = links.call(_world(seed_n, _endless({"roads": 0.1})))
	var khi: float = links.call(_world(seed_n, _endless({"roads": 0.9})))
	check(khi > klo + 0.8, "roads: %.2f → %.2f links a town" % [klo, khi])
	# Peoples.
	var peoples := func(st: Dictionary) -> Dictionary:
		var out := {}
		for t in towns.call(st):
			var pp := Adventure.town_people(st, t)
			out[pp] = int(out.get(pp, 0)) + 1
		return out
	var no_dwarves: Dictionary = peoples.call(_world(seed_n, WorldSpec.make("endless", "isle", "", {"towns": 0.85}).merged({"peoples": {"dwarf": 0.0}}, true)))
	var dwarfy: Dictionary = peoples.call(_world(seed_n, WorldSpec.make("endless", "isle", "", {"towns": 0.85}).merged({"peoples": {"dwarf": 4.0, "human": 0.0}}, true)))
	check(not no_dwarves.has("dwarf") and int(dwarfy.get("dwarf", 0)) > int(dwarfy.get("human", 0)), "peoples: no dwarf towns at 0 %s; dwarves outnumber men at 4 / 0 %s" % [str(no_dwarves), str(dwarfy)])
	# Realms on and off.
	var ways := func(st: Dictionary) -> Array:
		var hr := _home_r(st)
		var down := 0
		var fey := 0
		for ry in range(-12, 13):
			for rx in range(-12, 13):
				down += Realms.crossings_from(st, "", hr + Vector2i(rx, ry)).size()
				fey += Feywild.crossings_from(st, hr + Vector2i(rx, ry)).size()
		return [down, fey]
	var on: Array = ways.call(_world(seed_n, _endless({})))
	var off: Array = ways.call(_world(seed_n, _endless({"underdark": false, "feywild": false})))
	check(int(on[0]) > 0 and int(on[1]) > 0 and int(off[0]) == 0 and int(off[1]) == 0, "Underdark and Feywild: %d ways down and %d fey crossings on, %s off" % [on[0], on[1], str(off)])
	# Continents, their size, and the climate bands of a finite world.
	var c1 := _world(seed_n, WorldSpec.make("finite", "continent", "", {"continents": 1}))
	var c6 := _world(seed_n, WorldSpec.make("finite", "continent", "", {"continents": 6}))
	check(WorldSpec.k(c1).cont.size() == 1 and WorldSpec.k(c6).cont.size() == 6, "continents: as many great lands as the dial says")
	var land := func(st: Dictionary) -> float:
		var b := WorldSpec.bounds(st)
		var n := 0
		var l := 0
		for i in 4000:
			var p := Vector2(b.position) + Vector2(b.size) * Vector2(fposmod(i * 0.6180339, 1.0), fposmod(i * 0.7548776, 1.0))
			n += 1
			if Adventure._sea_raw(st, p) >= Adventure.SEA_LEVEL:
				l += 1
		return float(l) / n
	var small := _world(seed_n, WorldSpec.make("finite", "continent", "", {"continent_size": 0.1}))
	var big := _world(seed_n, WorldSpec.make("finite", "continent", "", {"continent_size": 0.9}))
	var ls: float = land.call(small)
	var lb: float = land.call(big)
	check(lb > ls + 0.1, "continent size: land %d%% → %d%%" % [ls * 100, lb * 100])
	var lm: float = land.call(c1)
	check(lm > 0.12 and lm < 0.75, "a finite world's land share is sensible (%d%%)" % [lm * 100])
	var cold_rows := func(st: Dictionary) -> float:
		var b := WorldSpec.bounds(st)
		var n := 0
		var cold := 0
		for i in 1500:
			var p := Vector2(b.position) + Vector2(b.size) * Vector2(fposmod(i * 0.6180339, 1.0), 0.12 + 0.06 * fposmod(i * 0.7548776, 1.0))
			if Adventure._sea_raw(st, p) < Adventure.SEA_LEVEL:
				continue
			n += 1
			if Adventure.biome_at(st, p) in ["tundra", "taiga", "frozen_marsh"]:
				cold += 1
		return float(cold) / maxf(1.0, n)
	var flat := _world(seed_n, WorldSpec.make("finite", "planet", "", {"spread": 0.0}))
	var steep := _world(seed_n, WorldSpec.make("finite", "planet", "", {"spread": 1.0}))
	var cf: float = cold_rows.call(flat)
	var cs: float = cold_rows.call(steep)
	check(cs > cf + 0.2, "pole to equator: snow in the far north %d%% → %d%%" % [cf * 100, cs * 100])

# ================================================================ finite worlds

func _finite_worlds() -> void:
	print("== finite worlds: edges")
	var isle := _world(seed_n, WorldSpec.make("finite", "isle"))
	var b := WorldSpec.bounds(isle)
	check(WorldSpec.finite(isle) and b.size == Vector2i(10560, 10560), "an isle is bounded: %s" % str(b))
	check(b.has_point(Vector2i(Adventure._home(isle))), "the party sets out inside it")
	var near_edge := 0
	var sea_edge := 0
	for i in 200:
		var t := float(i) / 200.0
		for p in [Vector2(b.position.x + 30, b.position.y + b.size.y * t), Vector2(b.end.x - 30, b.position.y + b.size.y * t), Vector2(b.position.x + b.size.x * t, b.position.y + 30)]:
			near_edge += 1
			if Adventure.sea_value(isle, p) < Adventure.SEA_LEVEL:
				sea_edge += 1
	check(sea_edge == near_edge, "an ocean edge: the sea runs all along it (%d of %d)" % [sea_edge, near_edge])
	var king := _world(seed_n, WorldSpec.make("finite", "kingdom"))
	var kb := WorldSpec.bounds(king)
	var mtn := 0
	var tot := 0
	for i in 200:
		var t := float(i) / 200.0
		for p in [Vector2(kb.position.x + 40, kb.position.y + kb.size.y * t), Vector2(kb.position.x + kb.size.x * t, kb.end.y - 40)]:
			tot += 1
			if Adventure.biome_terrain(king, Adventure.biome_at(king, p)) == "mountain" or Adventure.biome_at(king, p) == "cave":
				mtn += 1
	check(mtn >= tot * 0.9, "a kingdom's edge is a wall of mountains (%d of %d)" % [mtn, tot])
	# Nothing stands by the edge: no town, lair or landmark within two regions of it.
	var bad := 0
	var r0 := Adventure._region_of(Adventure._chunk_of(Vector2(b.position)))
	for i in 132:
		for r in [r0 + Vector2i(i, 0), r0 + Vector2i(0, i), r0 + Vector2i(i, 1), r0 + Vector2i(1, i)]:
			if Adventure.region_town(isle, r) != Adventure.NO_TOWN or not Lairs.in_region(isle, r).is_empty():
				bad += 1
	check(bad == 0, "no town or lair by the edge")
	var planet := _world(seed_n, WorldSpec.make("finite", "planet"))
	var pb := WorldSpec.bounds(planet)
	check(WorldSpec.wraps(planet), "a planet wraps east to west")
	var ice := 0
	for i in 100:
		var p := Vector2(pb.position.x + pb.size.x * (i + 0.5) / 100.0, pb.position.y + 50)
		if Adventure.biome_at(planet, p) == "tundra" and Adventure.sea_value(planet, p) >= Adventure.SEA_LEVEL:
			ice += 1
	check(ice == 100, "its north edge is polar ice (%d of 100)" % ice)

func _rim() -> void:
	print("== the rim: finite edges block")
	var isle := _world(seed_n, WorldSpec.make("finite", "isle"))
	var b := WorldSpec.bounds(isle)
	var C := MapStream.CHUNK
	var out_ck := Adventure._chunk_of(Vector2(b.position)) - Vector2i(2, 0)
	var ch := MapStream.chunk(isle, out_ck.x, out_ck.y)
	check(Array(ch.cells).all(func(x): return x == EngineBase.WALL) and ch.objects.is_empty() and bool(ch.get("quiet", false)), "a chunk past the edge is solid rim, empty and quiet")
	check(MapStream.chunk_group(isle, out_ck, ch).get("foes", []).is_empty(), "nothing wanders there")
	# A chunk the edge runs through (the world's origin isn't on a chunk line, so pick one it crosses).
	var part := Vector2i.ZERO
	var found := false
	for dx in range(-2, 3):
		var ck := Adventure._chunk_of(Vector2(b.position.x, b.position.y + 4000)) + Vector2i(dx, 0)
		if WorldSpec.rim_kind(isle, ck) == 1:
			part = ck
			found = true
			break
	if not found:
		print("     (the world's edge lies on a chunk line for this seed: no part chunk to check)")
	else:
		var pc := MapStream.chunk(isle, part.x, part.y)
		var ok := true
		for y in C:
			for x in C:
				var wc := part * C + Vector2i(x, y)
				if WorldSpec.rim_at(isle, wc) and pc.cells[y * C + x] != EngineBase.WALL:
					ok = false
		check(ok, "every square past the edge in it is wall")
		check(pc.objects.all(func(o): return not WorldSpec.rim_at(isle, part * C + Vector2i(int(o.x), int(o.y)))), "nothing stands past the edge")
	var inside := Adventure._chunk_of(Adventure._home(isle))
	check(WorldSpec.rim_kind(isle, inside) == 0, "inside the world, no rim")
	var planet := _world(seed_n, WorldSpec.make("finite", "planet"))
	var pb := WorldSpec.bounds(planet)
	check(WorldSpec.rim_at(planet, Vector2i(pb.position.x + 500, pb.position.y - 1)) and WorldSpec.rim_at(planet, Vector2i(pb.position.x + 500, pb.end.y)),
		"a planet's rim stands past the poles")
	check(not WorldSpec.rim_at(planet, Vector2i(pb.position.x - 50, pb.position.y + 5000)) and not WorldSpec.rim_at(planet, Vector2i(pb.end.x + 50, pb.position.y + 5000)),
		"but not east or west: it wraps")
	check(not WorldSpec.rim_at(_world(seed_n), Vector2i(-99999, 5)), "the endless world has no rim")

# ================================================================ wrapping

func _wrap() -> void:
	print("== wrapping east to west")
	var sp := WorldSpec.make("finite", "custom", "wrap", {}, [8, 5])
	var st := _world(seed_n, sp)
	var b := WorldSpec.bounds(st)
	var kk := WorldSpec.k(st)
	check(kk.wrap and b.size.x == 8480, "a custom world 8 miles around wraps (%s)" % str(b))
	var y := b.position.y + b.size.y / 2
	var C := MapStream.CHUNK
	# The date line: open sea on both sides, nothing in it.
	var all_sea := true
	for dx in [-200, -60, -1, 0, 1, 60, 200]:
		var wc := Vector2i(b.end.x + dx, y)
		if Adventure.water_kind(st, wc.x, wc.y, []) != Adventure.W_SEA:
			all_sea = false
	check(all_sea, "the date line is open sea from 200 squares west of it to 200 east")
	var east_ck := Vector2i(floori(float(b.end.x + 10) / C), floori(float(y) / C))
	var west_ck := east_ck - Vector2i(b.size.x / C, 0)
	var e := MapStream.chunk(st, east_ck.x, east_ck.y)
	var w := MapStream.chunk(st, west_ck.x, west_ck.y)
	var water := func(ch: Dictionary) -> bool: return Array(ch.cells).all(func(x): return x == EngineBase.WATER)
	check(water.call(e) and water.call(w) and e.ground == w.ground, "past the line and at its twin west of it: the same open water")
	check(Adventure.chunk_terrain(st, east_ck) == "ocean" and Lairs.at_chunk(st, east_ck).is_empty() and Sites.at_chunk(st, east_ck).is_empty(), "no lair or site out there")
	# The map's origin jumps by the world's width once the middle of the map crosses the line.
	st.ox = b.end.x - 30
	check(WorldSpec.wrap_shift(st, 40) == 0, "the middle of the map short of the line: no jump")
	st.ox = b.end.x - 10
	var d := WorldSpec.wrap_shift(st, 40)
	check(d == -b.size.x and int(st.ox) == b.end.x - 10 - b.size.x, "crossing east: the map's world origin jumps west by the world's width")
	check(WorldSpec.wrap_shift(st, 40) == 0, "and stays put after")
	st.ox = b.position.x - 30
	check(WorldSpec.wrap_shift(st, 40) == b.size.x, "crossing west: it jumps east")
	check(WorldSpec.canonical(st, Vector2i(b.end.x + 5, y)) == Vector2i(b.position.x + 5, y), "a cell past the line is its twin inside")
	check(WorldSpec.quiet_region(st, Adventure._region_of(east_ck)) and not WorldSpec.quiet_region(st, _home_r(st)), "the date line's regions stay empty; home's don't")

func _patch() -> void:
	print("== a painted patch")
	var plain := _world(seed_n)
	var sp := WorldSpec.make("patch", "isle", "", {"water": 0.85, "heat": 0.1})
	var st := _world(seed_n, sp)
	var b := WorldSpec.bounds(st)
	check(b.has_point(Vector2i(Adventure._home(st))), "the party sets out inside the patch")
	check(WorldSpec.weight(st, Vector2(b.get_center())) == 1.0 and WorldSpec.weight(st, Vector2(b.end) + Vector2(5000, 5000)) == 0.0, "the patch's rule holds inside it and not far outside")
	var w_edge := WorldSpec.weight(st, Vector2(b.end.x + 40, b.get_center().y))
	check(w_edge > 0.0 and w_edge < 1.0, "it fades out past its edge (%.2f, 40 squares out)" % w_edge)
	var far: Array = []
	for i in 200:
		far.append(Vector2(b.end) + Vector2(1000 + i * 37, 1000 + (i * 53) % 900))
	var mine := far.map(func(p): return "%s %.6f" % [Adventure.biome_at(st, p), Adventure.sea_value(st, p)])
	var theirs := far.map(func(p): return "%s %.6f" % [Adventure.biome_at(plain, p), Adventure.sea_value(plain, p)])
	check(mine == theirs, "far outside, the endless world as it always was")
	check(not WorldSpec.rim_at(st, Vector2i(b.end) + Vector2i(10, 10)) and WorldSpec.rim_kind(st, Adventure._chunk_of(Vector2(b.end)) + Vector2i(2, 2)) == 0,
		"no rim: the party can walk off the patch into generated land")
	var inside := WorldSpec.shares(st, Adventure._region_of(Adventure._chunk_of(Vector2(b.position))) + Vector2i(8, 8), 100, 2)
	var plain_in := WorldSpec.shares(plain, Adventure._region_of(Adventure._chunk_of(Vector2(b.position))) + Vector2i(8, 8), 100, 2)
	var snow_in: float = inside.arctic / maxf(0.01, 1.0 - inside.sea)
	var snow_plain: float = plain_in.arctic / maxf(0.01, 1.0 - plain_in.sea)
	check(inside.sea > plain_in.sea + 0.1 and snow_in > snow_plain, "inside, its own dials: sea %d%% (plain %d%%), snow on %d%% of the land (plain %d%%)" % [inside.sea * 100, plain_in.sea * 100, snow_in * 100, snow_plain * 100])

# ================================================================ where the party sets out

func _starts() -> void:
	print("== the start: temperate, dry, low danger, inside the world")
	var cases := [["isle", 0], ["kingdom", 0], ["continent", 0], ["planet", 0], ["isle", 1], ["planet", 2], ["continent", 3], ["patch", 4]]
	for cs in cases:
		var sd: int = seed_n * 31 + int(cs[1])
		var sp := WorldSpec.make("patch", "kingdom") if str(cs[0]) == "patch" else WorldSpec.make("finite", str(cs[0]))
		var st := _world(sd, sp)
		var b := WorldSpec.bounds(st)
		var t0 := Adventure.first_town(st)
		var tc := Adventure._town_centre(st, t0)
		var why := PackedStringArray()
		if not b.has_point(Vector2i(tc)):
			why.append("town outside")
		if Adventure.chunk_terrain(st, t0) != "town":
			why.append("no town there")
		if Adventure.ring_danger(st, tc) > 2:
			why.append("danger %d" % Adventure.ring_danger(st, tc))
		if WorldSpec.quiet_region(st, Adventure._region_of(t0)):
			why.append("by the edge")
		# Temperate and dry around it, the home pull aside: the land as the spec makes it, 400-600 squares out.
		var start: Array = st.spec.start
		var probe := {"set": st.set, "adv": true, "gen": WorldSpec.GEN, "home": [1 << 27, 1 << 27], "first": [0, 0], "spec": st.spec, "spec_stamp": st.spec_stamp}
		var cl: Array = WorldSpec.climate(probe, tc)
		var tv: float = Adventure._land(Adventure._lseed(probe))[0].get_noise_2d(tc.x, tc.y) + float(cl[0])
		# (A painted patch keeps the endless world's own land about home, as the seed made it.)
		if str(cs[0]) != "patch" and (float(cl[4]) > 0.0 or tv < Adventure.COLD):
			why.append("cold (%.2f)" % tv)
		if str(cs[0]) != "patch" and Adventure.biome_terrain(probe, Adventure.biome_at(probe, tc)) in ["mountain", "arctic", "cave"]:
			why.append("on %s at %s, home %s" % [Adventure.biome_at(probe, tc), str(tc), str(Adventure._home(st))])
		if Adventure.sea_value(probe, tc) < Adventure.BEACH_TOP + 0.1:
			why.append("by the sea")
		var bm := Adventure.biome_at(probe, Vector2(Adventure._home(st)))
		check(why.is_empty(), "%s (seed %d): first town %s, %s land, danger %d, start %s%s" % [cs[0], sd, str(t0), bm, Adventure.ring_danger(st, tc), str(start),
			"" if why.is_empty() else " — " + ", ".join(why)])

# ================================================================ artifact seats

func _seats() -> void:
	print("== artifact seats in a finite world")
	var st := {}
	var seats := {}
	for i in 6:
		st = _world(seed_n * 7 + i, WorldSpec.make("finite", "kingdom", "", {"towns": 0.8}))
		seats = WorldSpec.seats(st)
		if seats.has("orb_of_dragonkind") and seats.has("hand_of_vecna"):
			break
	check(seats.has("orb_of_dragonkind") and seats.has("hand_of_vecna"), "the greatest human city and a wizard's tower are seats: %s" % str(seats))
	check(st.get("seats", {}) == seats, "kept on the stream")
	if seats.has("hand_of_vecna"):
		check(seats.hand_of_vecna == seats.eye_of_vecna and seats.eye_of_vecna == seats.sword_of_kas, "the tower holds the Hand, the Eye and the Sword of Kas")
	var s := {"stream": st, "combatants": {"p": {"kind": "pc", "team": "party", "level": 20}}}
	if seats.has("orb_of_dragonkind"):
		var where: String = seats.orb_of_dragonkind
		check(Inventory.AF.offer_for(s, "city", {"people": "human", "where": where}) == "orb_of_dragonkind", "its leader offers the Orb")
		check(Inventory.AF.offer_for(s, "city", {"people": "human", "where": "t:99999,99999"}) == "", "another human city's leader doesn't")
		st.artifacts = {"orb_of_dragonkind": "given"}
		check(Inventory.AF.offer_for(s, "city", {"people": "human", "where": where}) == "", "once given, never again in this world")
		st.erase("artifacts")
	# The endless world keeps the old rule: any fitting place.
	var plain := {"stream": _world(seed_n), "combatants": s.combatants}
	check(Inventory.AF.offer_for(plain, "city", {"people": "human", "where": "t:5,5"}) == "orb_of_dragonkind", "the endless world: any great human city's leader")
	# A painted seat comes first.
	var sp := WorldSpec.make("finite", "kingdom", "", {"towns": 0.8})
	sp.seats = {"orb_of_dragonkind": "t:1,2"}
	var st2 := _world(seed_n * 7, sp)
	check(str(WorldSpec.seats(st2).get("orb_of_dragonkind", "")) == "t:1,2", "a seat the DM paints overrides the world's pick")

# ================================================================ saves

func _saves() -> void:
	print("== saves")
	var st := _world(seed_n, WorldSpec.make("finite", "planet", "", {"water": 0.6}))
	WorldSpec.seats(st)
	var back := MapStream.clean(JSON.parse_string(JSON.stringify(st)))
	check(back.get("spec", {}).get("mode", "") == "finite" and Adventure.gen(back) == WorldSpec.GEN and int(back.spec_stamp) == int(st.spec_stamp),
		"a finite world comes back from a save with its spec, generation and stamp")
	if int(back.get("spec_stamp", 0)) != int(st.spec_stamp):
		print("     before: ", st.spec, " ", st.set.get("seed"))
		print("     after:  ", back.get("spec"), " ", back.set.get("seed"))
	check(back.get("seats", {}) == st.get("seats", {}), "and its artifact seats")
	check(WorldSpec.bounds(back) == WorldSpec.bounds(st), "the same bounds")
	var plain := _world(seed_n)
	var pb := MapStream.clean(plain.duplicate(true))
	check(not pb.has("spec") and Adventure.gen(pb) == Adventure.GEN, "a world without a spec stays as it was")
	var odd := plain.duplicate(true)
	odd.gen = 11
	check(Adventure.gen(MapStream.clean(odd)) == Adventure.GEN, "generation 11 needs a spec")

# ================================================================ in play

func _in_play() -> void:
	print("== in play: walking into the rim")
	Session.start_offline("DM", 20, 12)
	for i in 2:
		Session.add_character(CharacterStore.premades()[i], 1)
	var m := MapGenerator.generate({"terrain": "forest", "seed": seed_n, "w": 60, "h": 40, "adventure": true, "adventure_start": "classic", "include_monsters": false,
		"obstacles": 0.0, "cover": 0.0, "difficult": 0.0, "water": 0.0, "pits": 0.0, "interactables": 0.0, "light": "bright", "endless_max": 140,
		"world": WorldSpec.make("finite", "kingdom")})
	Session.request({"type": "dm_load_map", "map": m})
	var st: Dictionary = Session.state.stream
	var eng: CombatEngine = Session.engine
	check(WorldSpec.finite(st) and Adventure.gen(st) == WorldSpec.GEN, "a kingdom adventure loads")
	var b := WorldSpec.bounds(st)
	var pcs: Array = eng.all_combatants().filter(func(c): return c.kind == "pc")
	var to := Vector2i(b.position.x + 12, b.position.y + b.size.y / 2)
	var res := MapStream.relocate(eng, to)
	Session._stream_apply(res, eng.events, true)
	if Session.state.in_combat:
		eng.end_combat()
	var off := Vector2i(int(st.ox), int(st.oy))
	var edge_local := b.position.x - off.x
	check(edge_local > 0, "the map shows the rim west of the party (edge at local x %d)" % edge_local)
	var walls := 0
	var tot := 0
	for yy in range(0, int(Session.state.h)):
		for xx in range(0, maxi(0, edge_local)):
			tot += 1
			if eng.blocks_move(Vector2i(xx, yy)):
				walls += 1
	check(tot > 0 and walls == tot, "every square past the edge blocks (%d of %d)" % [walls, tot])
	var a: Dictionary = pcs[0]
	var reach: Dictionary = eng.reachable(a, 600)
	var past := 0
	for q in reach:
		if q is Vector2i and q.x < edge_local:
			past += 1
	check(past == 0, "%s can't walk past it (%d squares in reach, none beyond)" % [str(a.name), reach.size()])
	# The map can grow toward the rim and keep it.
	a.pos = Vector2i(maxi(edge_local + 2, 2), int(a.pos.y))
	Session._stream_update(eng.events)
	var off2 := Vector2i(int(Session.state.stream.ox), int(Session.state.stream.oy))
	var edge2 := b.position.x - off2.x
	var ok := true
	for yy in range(0, int(Session.state.h), 3):
		for xx in range(0, maxi(0, edge2)):
			if not eng.blocks_move(Vector2i(xx, yy)):
				ok = false
	check(ok, "after the map grows toward it, still solid")
