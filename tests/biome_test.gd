extends Node
## World generation 2 on an Adventure map (Adventure "the land"): noise biomes, blended borders, rivers that run
## downhill, named regions, and old saves (generation 1) keeping the world they were made with.
## Run: Godot --headless --path . res://tests/biome_test.tscn [-- <seed>]

var errors := 0
var seed_n := 21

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
	_biomes(st)
	_borders(st)
	_rivers(st)
	_names(st)
	_old_saves()
	_other_systems(st)
	_log()
	_speed()
	print("biome_test: %d errors (%d ms)" % [errors, Time.get_ticks_msec() - t0])
	print("FAILS: %d" % errors)
	get_tree().quit(1 if errors > 0 else 0)

func _world(sd: int, terrain := "forest") -> Dictionary:
	var m := MapGenerator.generate({"terrain": terrain, "seed": sd, "w": 40, "h": 30, "adventure": true, "include_monsters": false})
	return m.stream

func _home_chunk(st: Dictionary) -> Vector2i:
	return Adventure._chunk_of(Adventure._home(st))

# ================================================================ generation numbers

func _gen(st: Dictionary) -> void:
	print("== generation numbers")
	check(Adventure.gen(st) == Adventure.GEN and Adventure.GEN >= 2, "a new adventure is generation %d" % Adventure.gen(st))
	check(Adventure.gen({}) == 1, "a stream without a number is generation 1")
	var old := st.duplicate(true)
	old.erase("gen")
	check(Adventure.gen(MapStream.clean(old)) == 1, "a save from before generations loads as generation 1")
	var g2 := st.duplicate(true)
	g2.gen = 2
	check(Adventure.gen(MapStream.clean(g2)) == 2, "a generation-2 save keeps its number")
	var odd := st.duplicate(true)
	odd.gen = 99
	check(Adventure.gen(MapStream.clean(odd)) == Adventure.GEN, "a number from the future is held to the newest")
	check(Adventure.gen(MapStream.make({"terrain": "forest", "seed": 1})) == Adventure.GEN, "a plain endless map is made at the newest generation too")

# ================================================================ biomes

func _biomes(st: Dictionary) -> void:
	print("== noise biomes")
	var hc := _home_chunk(st)
	# The same seed gives the same land, from a cold cache too.
	var a := {}
	for cy in range(-30, 31, 3):
		for cx in range(-30, 31, 3):
			a[Vector2i(cx, cy)] = Adventure.chunk_biome(st, hc + Vector2i(cx, cy))
	Adventure._biome_cache.clear()
	Adventure._land_cache.clear()
	var st2 := _world(seed_n)
	var same := true
	for k in a:
		if Adventure.chunk_biome(st2, hc + k) != a[k]:
			same = false
	check(same, "the same seed gives the same biomes (%d chunks)" % a.size())
	var other := _world(seed_n + 1)
	var diff := 0
	for k in a:
		if Adventure.chunk_biome(other, _home_chunk(other) + k) != a[k]:
			diff += 1
	check(diff > a.size() / 4, "another seed gives other land (%d of %d chunks differ)" % [diff, a.size()])
	# Home keeps the generator's terrain.
	check(Adventure.chunk_biome(st, hc) == "forest" and Adventure.land_terrain(st, hc) == "forest", "where the party sets out keeps the map's terrain")
	var snowy := _world(seed_n, "arctic")
	check(Adventure.chunk_biome(snowy, _home_chunk(snowy)) == "tundra" and Adventure.land_terrain(snowy, _home_chunk(snowy)) == "arctic",
		"an arctic start keeps arctic land around it")
	var near_home := true
	for d in [Vector2i(2, 0), Vector2i(-2, 1), Vector2i(0, -2), Vector2i(1, 2)]:
		if Adventure.chunk_biome(st, hc + d) != "forest":
			near_home = false
	check(near_home, "the land within ~90 squares of the start is all the start's terrain")
	# Every land turns up, in sensible amounts, across a wide survey.
	var count := {}
	var tot := 0
	for cy in range(-150, 151, 3):
		for cx in range(-150, 151, 3):
			var b := Adventure.chunk_biome(st, hc + Vector2i(cx, cy))
			count[b] = int(count.get(b, 0)) + 1
			tot += 1
	var shares: PackedStringArray = []
	for b in count:
		shares.append("%s %d%%" % [b, int(round(100.0 * count[b] / tot))])
	print("     shares: ", ", ".join(shares))
	for b in Adventure.BIOMES:
		check(int(count.get(b, 0)) > 0, "%s turns up somewhere (%d)" % [b, int(count.get(b, 0))])
	var forest := int(count.get("forest", 0))
	var top := true
	for b in count:
		if b != "forest" and int(count[b]) > forest:
			top = false
	check(top, "forest is the commonest land")
	check(float(count.get("graveyard", 0)) / tot < 0.08, "graveyards are rare patches")
	# Terrains by chunk: arctic and swamp never touch.
	var land := {}
	for cy in range(-120, 121):
		for cx in range(-120, 121):
			land[Vector2i(cx, cy)] = Adventure.land_terrain(st, hc + Vector2i(cx, cy))
	var touch := 0
	for k in land:
		if land[k] != "arctic":
			continue
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				if land.get(k + Vector2i(dx, dy), "") == "swamp":
					touch += 1
	check(touch == 0, "snow never borders a swamp (%d touching chunks)" % touch)
	# Mountains sit on high ground, caves too.
	var bad := 0
	for k in land:
		if land[k] in ["mountain", "cave"]:
			var cmid := Vector2((hc + k) * MapStream.CHUNK) + Vector2(10, 10)
			if Adventure.height_value(st, cmid) < Adventure.CAVE_H - 0.2:
				bad += 1
	check(bad == 0, "mountains and caves stand on high ground (%d low)" % bad)
	# Regions keep their callers: region_terrain is the biome's terrain at the region's middle.
	var r := Vector2i(5, -3)
	var mid := Vector2(r * Adventure.REGION * MapStream.CHUNK) + Vector2.ONE * (Adventure.REGION * MapStream.CHUNK * 0.5)
	check(Adventure.region_terrain(st, r) == Adventure.biome_terrain(st, Adventure.biome_at(st, mid)), "region_terrain reads the biome at the region's middle")
	# Shapes are no longer square regions: some region holds more than one land.
	var mixed := 0
	var hr := Adventure._region_of(hc)
	for ry in range(-6, 7):
		for rx in range(-6, 7):
			var seen := {}
			for cy in Adventure.REGION:
				for cx in Adventure.REGION:
					seen[land.get((hr + Vector2i(rx, ry)) * Adventure.REGION + Vector2i(cx, cy) - hc, "")] = true
			if seen.size() > 1:
				mixed += 1
	check(mixed > 10, "biome borders cut across regions (%d of 169 regions hold two lands)" % mixed)

# ================================================================ borders

func _borders(st: Dictionary) -> void:
	print("== blended borders")
	var hc := _home_chunk(st)
	# A chunk where forest meets badlands (or any two outdoor lands with their own colours).
	var found := Vector2i(1 << 20, 0)
	var pair: Array = []
	for rad in range(5, 120):
		for cx in range(-rad, rad + 1, 2):
			for cy in [-rad, rad]:
				var ck := hc + Vector2i(cx, cy)
				var bs := Adventure.chunk_biomes(st, ck)
				if bs.size() < 2 or Adventure.water_terrain(st, ck) != "" or Adventure.chunk_terrain(st, ck) == "town" or not Lairs.at_chunk(st, ck).is_empty():
					continue
				var t0 := Adventure.biome_terrain(st, bs[0])
				var t1 := Adventure.biome_terrain(st, bs[1])
				var th0 := str(Adventure.terrain_info(t0).theme)
				var th1 := str(Adventure.terrain_info(t1).theme)
				if str(Adventure.terrain_info(t0).layout) == "outdoor" and str(Adventure.terrain_info(t1).layout) == "outdoor" and th0 != th1:
					found = ck
					pair = [bs[0], bs[1], th0, th1]
					break
			if found.x != 1 << 20:
				break
		if found.x != 1 << 20:
			break
	check(found.x != 1 << 20, "found a border chunk (%s: %s)" % [found, pair])
	if found.x == 1 << 20:
		return
	var ch := MapStream.chunk(st, found.x, found.y)
	var code := func(theme: String) -> int:
		return MapGenerator.G_NONE if theme == "forest" else MapGenerator.G_BIOME + MapGenerator.BIOME_THEMES.find(theme)
	var n0 := 0
	var n1 := 0
	for i in ch.ground.size():
		if ch.cells[i] == EngineBase.WATER:
			continue
		if ch.ground[i] == code.call(pair[2]):
			n0 += 1
		elif ch.ground[i] == code.call(pair[3]):
			n1 += 1
	check(n0 > 0 and n1 > 0, "a border chunk shows both lands' ground (%s %d, %s %d)" % [pair[0], n0, pair[1], n1])
	var again := MapStream.chunk(st, found.x, found.y)
	check(again.cells == ch.cells and again.ground == ch.ground, "a border chunk comes out the same every time")
	# A chunk well inside one land is one colour (but for water, beaches and its own walls).
	var inner := Vector2i(1 << 20, 0)
	for cy in range(-60, 61, 5):
		for cx in range(-60, 61, 5):
			var ck := hc + Vector2i(cx, cy)
			if Adventure.chunk_biomes(st, ck) == ["badlands"] and Adventure.water_terrain(st, ck) == "" and Lairs.at_chunk(st, ck).is_empty() \
					and Adventure.chunk_terrain(st, ck) == "badlands" and int(Adventure.water_survey(st, ck).fresh) == 0:
				inner = ck
	if inner.x != 1 << 20:
		var ci := MapStream.chunk(st, inner.x, inner.y)
		var others := 0
		for i in ci.ground.size():
			if ci.cells[i] != EngineBase.WATER and not ci.ground[i] in [code.call("badlands"), MapGenerator.G_SAND, MapGenerator.G_DEEP]:
				others += 1
		var odd := {}
		for i in ci.ground.size():
			if ci.cells[i] != EngineBase.WATER and not ci.ground[i] in [code.call("badlands"), MapGenerator.G_SAND, MapGenerator.G_DEEP]:
				odd[int(ci.ground[i])] = int(odd.get(int(ci.ground[i]), 0)) + 1
		check(others == 0, "deep in the badlands every square is badlands ground (%d others: %s; landmark %s, site %s)" % [others, str(odd), str(not Landmarks.at_chunk(st, inner).is_empty()), str(not Sites.at_chunk(st, inner).is_empty())])
	else:
		print("     (no inner badlands chunk on this seed)")
	# Taiga: pines (forest walls) on snow.
	var taiga := Vector2i(1 << 20, 0)
	for cy in range(-120, 121, 3):
		for cx in range(-120, 121, 3):
			var ck := hc + Vector2i(cx, cy)
			if taiga.x == 1 << 20 and Adventure.chunk_biomes(st, ck) == ["taiga"] and Adventure.water_terrain(st, ck) == "" and Lairs.at_chunk(st, ck).is_empty() \
					and Adventure.chunk_terrain(st, ck) == "arctic":
				taiga = ck
	if taiga.x != 1 << 20:
		var ct := MapStream.chunk(st, taiga.x, taiga.y)
		var pines := 0
		var snow := 0
		for i in ct.ground.size():
			if ct.cells[i] == EngineBase.WALL and ct.ground[i] == code.call("forest"):
				pines += 1
			elif ct.cells[i] == EngineBase.FLOOR and ct.ground[i] == code.call("snow"):
				snow += 1
		check(pines > 10 and snow > 50, "snowy pine woods: trees on snow (%d pines, %d snow)" % [pines, snow])
	else:
		check(false, "found a taiga chunk")
	# The new badlands land: its own sliders, its own monsters.
	var bl := Adventure.terrain_info("badlands")
	check(str(bl.layout) == "outdoor" and str(bl.theme) == "badlands" and str(bl.habitat) == "badlands", "badlands are open country with the badlands look")
	for mid in EncounterBuilder.HABITATS.badlands:
		if Data.monster(mid).is_empty():
			check(false, "badlands monster %s exists" % mid)
	var rng := RandomNumberGenerator.new()
	var picked := 0
	for sd in 30:
		rng.seed = sd
		picked += EncounterBuilder.build({"party": [{"name": "A", "level": 3, "classes": {"fighter": 3}}, {"name": "B", "level": 3, "classes": {"wizard": 3}}],
			"difficulty": 1, "habitat": "badlands"}, rng).get("picks", []).size()
	check(picked > 20, "encounters can be built for the badlands (%d monsters in 30)" % picked)

# ================================================================ rivers

func _rivers(st: Dictionary) -> void:
	print("== rivers run downhill")
	var hc := _home_chunk(st)
	var rivers := {}
	for cy in range(-60, 61, 6):
		for cx in range(-60, 61, 6):
			for r in Adventure.rivers_near(st, hc + Vector2i(cx, cy)):
				rivers[r] = true
	check(rivers.size() >= 6, "the world has rivers (%d found)" % rivers.size())
	var falls := 0
	var springs := 0
	var ends_sea := 0
	var ends_lake := 0
	var n: Array = Adventure._noises(Adventure._seed(st))
	for r in rivers:
		var pts: PackedVector2Array = r.pts
		var ok := true
		for i in range(1, pts.size()):
			if Adventure.height_value(st, pts[i]) >= Adventure.height_value(st, pts[i - 1]):
				ok = false
		if ok:
			falls += 1
		if Adventure.height_value(st, pts[0]) >= Adventure.SPRING_H:
			springs += 1
		if bool(r.lake):
			ends_lake += 1
		elif n[0].get_noise_2d(pts[-1].x, pts[-1].y) < Adventure.SEA_LEVEL:
			ends_sea += 1
	check(falls == rivers.size(), "every river falls all the way (%d of %d)" % [falls, rivers.size()])
	check(springs == rivers.size(), "every river springs from high ground (%d of %d)" % [springs, rivers.size()])
	check(ends_sea + ends_lake > rivers.size() / 2, "most rivers end in the sea (%d) or a lake (%d)" % [ends_sea, ends_lake])
	# Rivers are water on the ground, away from towns and the start.
	var wet := 0
	var tried := 0
	for r in rivers:
		var pts: PackedVector2Array = r.pts
		var q := pts[pts.size() / 2]
		var wc := Vector2i(q.floor())
		var ck := Adventure._chunk_of(q)
		if Adventure.chunk_terrain(st, ck) == "town" or q.distance_to(Adventure._home(st)) < 60.0 or Adventure.sea_value(st, q) < Adventure.BEACH_TOP + 0.1 \
				or Adventure._dry_dist(q, Adventure.dry_rects(st, ck)) < Adventure.DRY_MARGIN + 4.0:
			continue
		tried += 1
		# The banks wander a little: look within 3 squares.
		var hit := false
		for dy in range(-3, 4):
			for dx in range(-3, 4):
				if Adventure.water_kind(st, wc.x + dx, wc.y + dy, Adventure.dry_rects(st, ck)) in [Adventure.W_RIVER, Adventure.W_LAKE]:
					hit = true
		if hit:
			wet += 1
	check(tried > 0 and wet >= tried - 1, "a river's course is water on the map (%d of %d)" % [wet, tried])
	# No river cuts through where the party set out.
	var dry := true
	var home := Vector2i(Adventure._home(st))
	for dy in range(-20, 21, 2):
		for dx in range(-20, 21, 2):
			if Adventure.water_kind(st, home.x + dx, home.y + dy, Adventure.dry_rects(st, Adventure._chunk_of(Vector2(home + Vector2i(dx, dy))))) == Adventure.W_RIVER:
				dry = false
	check(dry, "no river runs through the start")

# ================================================================ names

func _names(st: Dictionary) -> void:
	print("== named regions")
	var hc := _home_chunk(st)
	var nm := Adventure.name_at(st, Adventure._home(st))
	check(nm != "", "the start's land has a name (%s)" % nm)
	check(Adventure.name_at(st, Adventure._home(st)) == nm, "the same place keeps its name")
	var names := {}
	var fams := {}
	for cy in range(-80, 81, 4):
		for cx in range(-80, 81, 4):
			var wp := Vector2((hc + Vector2i(cx, cy)) * MapStream.CHUNK) + Vector2(10, 10)
			var id := Adventure.name_id(st, wp)
			if id == "":
				continue
			var n2 := Adventure.name_at(st, wp)
			names[n2] = true
			fams[id.split(":")[0]] = true
	check(names.size() >= 15, "many named lands across the world (%d)" % names.size())
	check(fams.size() >= 5, "names for many kinds of land (%s)" % ", ".join(fams.keys()))
	var r := Vector2i(3, 2)
	check(Adventure.region_name(st, r) == Adventure.name_at(st, Vector2(r * 80) + Vector2(40, 40)), "region_name names the land at a region's middle")
	print("     some names: ", ", ".join(names.keys().slice(0, 12)))
	# Words for the log.
	check(Adventure.biome_word("taiga") == "snowy pine woods" and Adventure.biome_word("badlands") == "badlands", "the log has a word for each biome")
	# Rumours give the region's name.
	var tag := Adventure.in_region(st, Vector2(400, 200))
	check(tag.begins_with(", in ") and tag.length() > 6, "rumours can say where (%s)" % tag)
	var word := Quests._terrain_word(st, Vector2i(400, 200))
	check(word == Adventure.name_at(st, Vector2(400, 200)), "notices use the land's name (%s)" % word)
	# The world map labels the named lands the party has seen.
	var st2 := st.duplicate(true)
	st2.atlas = {}
	var b := PackedByteArray()
	b.resize(MapStream.CHUNK * MapStream.CHUNK)
	b.fill(1)
	for cy in range(-3, 4):
		for cx in range(-3, 4):
			st2.atlas[MapStream.atlas_key(hc.x + cx * 3, hc.y + cy * 3)] = b
	var regs := MapStream.atlas_regions(st2)
	check(not regs.is_empty() and regs.all(func(g): return str(g.name) != "" and g.has("x") and g.has("y")), "the world map gets labels for seen lands (%d)" % regs.size())
	var homes := regs.filter(func(g): return str(g.name) == nm)
	check(not homes.is_empty(), "the start's land is labelled on the world map")

# ================================================================ old saves

## Generation 1's region terrain, verbatim from before world generation 2.
func _old_region_terrain(st: Dictionary, r: Vector2i) -> String:
	var base := Adventure._base(st)
	var wild_base: String = base if str(MapGenerator.TERRAINS.get(base, {}).get("layout", "")) != "town" else "forest"
	var home_r := Adventure._region_of(Adventure._chunk_of(Adventure._home(st)))
	if r == home_r:
		return wild_base
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([Adventure._seed(st), r.x, r.y, "biome"])
	if maxi(absi(r.x - home_r.x), absi(r.y - home_r.y)) <= 1 and rng.randf() < 0.5:
		return wild_base
	var tot := 0.0
	for e in Adventure.WILD:
		tot += float(e[1])
	var roll := rng.randf() * tot
	for e in Adventure.WILD:
		roll -= float(e[1])
		if roll <= 0.0:
			return str(e[0])
	return wild_base

func _old_saves() -> void:
	print("== a generation-1 save keeps its world")
	var st := _world(33)
	var old := st.duplicate(true)
	old.erase("gen")
	old = MapStream.clean(old)
	var same := true
	for ry in range(-8, 9):
		for rx in range(-8, 9):
			if Adventure.region_terrain(old, Vector2i(rx, ry)) != _old_region_terrain(old, Vector2i(rx, ry)):
				same = false
	check(same, "generation 1: square regions by the old hash, as before")
	var uniform := true
	var hc := _home_chunk(old)
	for ry in range(-3, 4):
		for rx in range(-3, 4):
			var r := Adventure._region_of(hc) + Vector2i(rx, ry)
			var t := Adventure.region_terrain(old, r)
			for c in [Vector2i(0, 0), Vector2i(3, 3), Vector2i(0, 3), Vector2i(3, 0)]:
				if Adventure.land_terrain(old, r * 4 + c) != t:
					uniform = false
	check(uniform, "generation 1: every chunk of a region has the region's land")
	# The old rivers: the river noise's contour lines.
	var n: Array = Adventure._noises(Adventure._seed(old))
	var agree := true
	var rivers := 0
	for wy in range(400, 800, 3):
		for wx in range(-300, 300, 3):
			var ck := Adventure._chunk_of(Vector2(wx, wy))
			var dry := Adventure.dry_rects(old, ck)
			var p := Vector2(wx + 0.5, wy + 0.5)
			var k := Adventure.water_kind(old, wx, wy, dry)
			if Adventure.sea_value(old, p) < Adventure.BEACH_TOP + 0.1 or Adventure._dry_dist(p, dry) < Adventure.DRY_MARGIN or n[3].get_noise_2d(p.x, p.y) > 0.46:
				continue
			var want := Adventure.W_RIVER if Adventure._river_at(n, p) else Adventure.W_LAND
			if k != want:
				agree = false
			if k == Adventure.W_RIVER:
				rivers += 1
	check(agree and rivers > 0, "generation 1: rivers are the old winding lines (%d river squares sampled)" % rivers)
	# No blending, no names.
	var plain := true
	for i in 12:
		var ck := hc + Vector2i(i * 3 - 18, (i % 4) * 5 - 8)
		if not Lairs.at_chunk(old, ck).is_empty() or Adventure.chunk_terrain(old, ck) == "town":
			continue
		var ch := MapStream.chunk(old, ck.x, ck.y)
		var codes := {}
		for j in ch.ground.size():
			if ch.cells[j] in [EngineBase.FLOOR, EngineBase.DIFFICULT] and (ch.ground[j] == MapGenerator.G_NONE or ch.ground[j] >= MapGenerator.G_BIOME):
				codes[ch.ground[j]] = true
		if codes.size() > 1:
			plain = false
			print("     mixed gen-1 chunk ", ck, " ", codes.keys(), " ", Adventure.land_terrain(old, ck), " lair ", not Lairs.at_chunk(old, ck).is_empty())
	check(plain, "generation 1: chunks aren't blended")
	check(Adventure.name_at(old, Vector2(300, 300)) == "" and MapStream.atlas_regions(old).is_empty(), "generation 1: no region names")
	check(Quests._terrain_word(old, Vector2i(300, 300)).begins_with("the "), "generation 1: notices say \"the woods\" and the like")

# ================================================================ lairs, habitats, raids

func _other_systems(st: Dictionary) -> void:
	print("== the other systems follow the land")
	var hc := _home_chunk(st)
	# Habitats come from the chunk's biome.
	var ok := true
	for cy in range(-40, 41, 7):
		for cx in range(-40, 41, 7):
			var ck := hc + Vector2i(cx, cy)
			var t := Adventure.chunk_terrain(st, ck)
			if t in ["town", "ocean", "islands", "coast", "underdark"] or Adventure.chunk_habitat(st, ck) == "lake":
				continue
			if Adventure.chunk_habitat(st, ck) != str(Adventure.terrain_info(Adventure.land_terrain(st, ck)).get("habitat", Adventure.land_terrain(st, ck))):
				ok = false
	check(ok, "a chunk's monsters come from its biome")
	# Lairs pick kinds that suit the land they stand in, badlands included.
	var kinds := {}
	for ry in range(-14, 15):
		for rx in range(-14, 15):
			var l := Lairs.in_region(st, Vector2i(rx, ry))
			if not l.is_empty():
				kinds[str(l.terrain) + ":" + str(l.kind)] = true
	var bad := kinds.keys().filter(func(k): return str(k).split(":")[1] != "wreck" and float(Lairs.KINDS[str(k).split(":")[1]].w.get(str(k).split(":")[0], 0.0)) <= 0.0)
	check(bad.is_empty() and kinds.size() > 5, "lairs suit their land (%d kinds; misfits %s)" % [kinds.size(), bad])
	check(not GameCalendar.raid_options("badlands", [{"name": "A", "level": 5, "classes": {"fighter": 5}}] ).is_empty(), "raiders roam the badlands too")
	check(MapObjects.NODES_IN.has("badlands"), "the badlands have gathering nodes")

# ================================================================ the log

func _log() -> void:
	print("== the log names the land you enter")
	Session.start_offline("DM", 20, 12)
	Session.add_character(CharacterStore.premades()[0], 1)
	var m := MapGenerator.generate({"terrain": "forest", "seed": 21, "w": 40, "h": 30, "adventure": true, "include_monsters": false,
		"obstacles": 0.0, "cover": 0.0, "difficult": 0.0, "water": 0.0, "pits": 0.0, "interactables": 0.0, "light": "bright"})
	Session.request({"type": "dm_load_map", "map": m})
	Session.state.stream.on = false
	if Session.state.in_combat:
		Session.engine.end_combat()
	var st: Dictionary = Session.state.stream
	var pc: Dictionary = Session.engine.all_combatants().filter(func(c): return c.kind == "pc")[0]
	var ox0 := int(st.ox)
	var oy0 := int(st.oy)
	var at := func(wp: Vector2i) -> Array:
		st.ox = wp.x - pc.pos.x
		st.oy = wp.y - pc.pos.y
		return Adventure.notes(Session.engine)
	var home := Vector2i(Adventure._home(st))
	at.call(home)
	var start_id := str(st.get("seen_region", ""))
	check(start_id != "", "the land at the start is noted")
	# Walk out until the name changes.
	var lines: Array = []
	var crossed := Vector2i.ZERO
	for step in range(1, 200):
		var wp := home + Vector2i(step * 10, 0)
		lines = at.call(wp)
		if Adventure.name_id(st, Vector2(wp)) != start_id and Adventure.name_id(st, Vector2(wp)) != "":
			crossed = wp
			break
	var entered := lines.filter(func(l): return str(l).contains("You enter"))
	check(crossed != Vector2i.ZERO and entered.size() == 1, "crossing into another land logs it (%s)" % (entered[0] if not entered.is_empty() else "nothing"))
	if not entered.is_empty():
		var nm := Adventure.name_at(st, Vector2(crossed))
		check(str(entered[0]).to_lower().contains(nm.to_lower()) and str(entered[0]).contains("danger %d" % Adventure.danger_world(st, Vector2(crossed))),
			"the line names the land and its danger")
	check(at.call(crossed).filter(func(l): return str(l).contains("You enter")).is_empty(), "standing still logs nothing more")
	at.call(home)
	var back: Array = at.call(crossed)
	check(back.filter(func(l): return str(l).contains("You enter")).size() == 1, "and it's logged every time you go back in")
	var copy := st.duplicate(true)
	copy.on = true
	var saved := MapStream.clean(copy)
	check(str(saved.get("seen_region", "")) == str(st.seen_region), "the last land entered is saved with the map")
	st.ox = ox0
	st.oy = oy0

# ================================================================ speed

## Building Adventure chunks: generation 2 (biomes, blending, traced rivers) against generation 1 on the same world,
## caches cold, then warm. Printed; the check only catches something badly slow.
func _speed() -> void:
	print("== how long a chunk takes")
	var st := _world(seed_n + 7)
	var old := st.duplicate(true)
	old.erase("gen")
	old = MapStream.clean(old)
	var hc := _home_chunk(st)
	var times := {}
	for pass_i in 2:
		for which in [old, st]:
			Adventure._biome_cache.clear()
			Adventure._survey_cache.clear()
			Adventure._river_worlds.clear()
			var t0 := Time.get_ticks_usec()
			var n := 0
			for cy in range(-12, 13, 3):
				for cx in range(14, 30):
					MapStream.chunk(which, hc.x + cx, hc.y + cy)
					n += 1
			var ms := (Time.get_ticks_usec() - t0) / 1000.0 / n
			times["new" if which == st else "old"] = ms
	# (The new world is today's generation, not 2: the check compares it with generation 1.)
	print("     per chunk: generation 1 %.2f ms, generation %d %.2f ms" % [times.old, Adventure.gen(st), times.new])
	check(times.new < times.old * 2.5 + 2.0, "today's chunks are not much slower to build than generation 1's (%.2f vs %.2f ms)" % [times.new, times.old])
