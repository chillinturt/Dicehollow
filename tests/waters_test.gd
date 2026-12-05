extends Node
## Seas, beaches, islands, lakes and rivers on an Adventure map (Adventure "the waters", MapStream._waters), and
## sea creatures kept in the water: EncounterBuilder.aquatic / habitats "ocean", "coast", "lake", the generator's
## placement (MapGenerator._fits), wandering groups (MapStream._foes) and MapStream.medium_ok.
## Run: Godot --headless --path . res://tests/waters_test.tscn

var errors := 0

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	_habitats()
	_generator()
	var st := _world()
	_chunks(st)
	_groups(st)
	_medium()
	print("waters_test: %d errors (%d ms)" % [errors, Time.get_ticks_msec() - t0])
	print("FAILS: %d" % errors)
	get_tree().quit(1 if errors > 0 else 0)

func _party(n: int, lvl: int) -> Array:
	var out: Array = []
	for i in n:
		out.append({"name": "P%d" % i, "level": lvl, "classes": {"fighter": lvl}})
	return out

# ================================================================ who lives where

func _habitats() -> void:
	print("== sea creatures belong in the water")
	for mid in ["quipper", "reef_shark", "hunter_shark", "giant_shark", "killer_whale", "swarm_of_quippers", "octopus", "giant_octopus", "merrow"]:
		var m := Data.monster(mid)
		check(not m.is_empty() and EncounterBuilder.aquatic(m), "%s is a sea creature" % mid)
		var hab := EncounterBuilder.habitats_of(m)
		check(not hab.is_empty() and hab.all(func(h): return h in ["ocean", "coast", "lake", "swamp"]), "%s lives only by water (%s)" % [mid, ", ".join(hab)])
	for mid in ["giant_crab", "sahuagin", "crocodile", "giant_frog", "lizardfolk", "wolf", "goblin"]:
		check(not EncounterBuilder.aquatic(Data.monster(mid)), "%s can walk on land" % mid)
	check(EncounterBuilder.habitats_of(Data.monster("sea_horse")).is_empty(), "a sea horse is never a wandering monster")
	for h in ["ocean", "coast", "lake"]:
		for mid in EncounterBuilder.HABITATS[h]:
			check(not Data.monster(mid).is_empty(), "%s monster %s exists" % [h, mid])
	# Land encounters never pick a fish.
	var rng := RandomNumberGenerator.new()
	var fish := 0
	for sd in 120:
		rng.seed = sd
		for terrain in ["forest", "mountain", "arctic", "cave", "graveyard"]:
			for p in EncounterBuilder.build({"party": _party(4, 1 + sd % 8), "difficulty": sd % 3, "habitat": terrain}, rng).get("picks", []):
				if EncounterBuilder.aquatic(Data.monster(str(p.mid))):
					fish += 1
	check(fish == 0, "600 land encounters pick no sea creature (%d)" % fish)
	# No water: no sea creatures, even for the sea. All water: only swimmers and fliers.
	var dry_sea := 0
	var walkers := 0
	var sea_n := 0
	for sd in 60:
		rng.seed = sd
		for p in EncounterBuilder.build({"party": _party(4, 2 + sd % 6), "difficulty": 1, "habitat": "ocean", "no_aquatic": true}, rng).get("picks", []):
			if EncounterBuilder.aquatic(Data.monster(str(p.mid))):
				dry_sea += 1
		for p in EncounterBuilder.build({"party": _party(4, 2 + sd % 6), "difficulty": 1, "habitat": "ocean", "no_land": true}, rng).get("picks", []):
			if not EncounterBuilder.wets_ok(Data.monster(str(p.mid))):
				walkers += 1
			if EncounterBuilder.aquatic(Data.monster(str(p.mid))):
				sea_n += 1
	check(dry_sea == 0, "no_aquatic: no sea creatures (%d)" % dry_sea)
	check(walkers == 0, "no_land: nothing that can't swim or fly (%d)" % walkers)
	check(sea_n > 30, "the open sea is full of sea creatures (%d picked)" % sea_n)

# ================================================================ a generated map

func _generator() -> void:
	print("== the map generator puts sea creatures in the water")
	var placed := 0
	var bad := 0
	for sd in 30:
		var m := MapGenerator.generate({"terrain": "swamp", "habitat": "lake", "seed": sd, "w": 30, "h": 20, "water": 0.8, "party": _party(4, 3), "difficulty": 2})
		for mon in m.monsters:
			var md := Data.monster(str(mon.mid))
			if not EncounterBuilder.aquatic(md):
				continue
			placed += 1
			var sz: int = CombatantFactory.SIZE_CELLS.get(str(md.size), 1)
			for dx in sz:
				for dy in sz:
					if int(m.cells[(int(mon.y) + dy) * m.w + int(mon.x) + dx]) != EngineBase.WATER:
						bad += 1
	check(placed > 0, "lake maps with water get sea creatures (%d)" % placed)
	check(bad == 0, "every one of them is in the water (%d cells on land)" % bad)
	var fish := 0
	for sd in 30:
		var m := MapGenerator.generate({"terrain": "forest", "habitat": "lake", "seed": sd, "w": 30, "h": 20, "water": 0.0, "party": _party(4, 3), "difficulty": 2})
		for mon in m.monsters:
			if EncounterBuilder.aquatic(Data.monster(str(mon.mid))):
				fish += 1
	check(fish == 0, "a dry map gets no sea creatures even with the lake habitat (%d)" % fish)

# ================================================================ the world's waters

func _world() -> Dictionary:
	print("== seas, beaches, islands, lakes and rivers")
	var st: Dictionary = {}
	var found := {}
	var sd := 0
	for try_seed in [21, 5, 8, 13, 34, 55]:
		var m := MapGenerator.generate({"terrain": "forest", "seed": try_seed, "w": 40, "h": 30, "adventure": true, "include_monsters": false})
		st = m.stream
		found = {}
		for cy in range(-36, 37, 2):
			for cx in range(-36, 37, 2):
				var ck := Vector2i(cx, cy)
				found[Adventure.chunk_terrain(st, ck)] = true
				if Adventure.chunk_habitat(st, ck) == "lake":
					found["lake"] = true
		sd = try_seed
		if found.has("ocean") and found.has("islands") and found.has("coast") and found.has("lake"):
			break
	print("  (world seed %d: %s)" % [sd, ", ".join(found.keys())])
	for k in ["ocean", "islands", "coast", "lake"]:
		check(found.has(k), "the world has %s chunks" % k)
	# Rivers: a band of water cells, narrow, somewhere.
	var home := Vector2(float(st.home[0]), float(st.home[1]))
	var rivers := 0
	var kinds := {}
	var near_wet := 0
	var near_sea := 0
	for y in range(-600, 601, 3):
		for x in range(-600, 601, 3):
			var wp := Vector2i(x, y)
			var k := Adventure.water_kind(st, x, y, Adventure.dry_rects(st, Adventure._chunk_of(Vector2(wp))))
			kinds[k] = int(kinds.get(k, 0)) + 1
			if k == Adventure.W_RIVER:
				rivers += 1
			var d := Vector2(wp).distance_to(home)
			if d < Adventure.HOME_DRY - 1 and k in Adventure.WET:
				near_wet += 1
			if d < 140 and k in [Adventure.W_SEA, Adventure.W_SHALLOW]:
				near_sea += 1
	check(rivers > 30, "rivers wind across the land (%d samples)" % rivers)
	for k in [Adventure.W_SAND, Adventure.W_SHALLOW, Adventure.W_SEA, Adventure.W_LAKE, Adventure.W_ISLE]:
		check(int(kinds.get(k, 0)) > 0, "there is water kind %d (%d samples)" % [k, int(kinds.get(k, 0))])
	var land_share := float(int(kinds.get(Adventure.W_LAND, 0))) / float(kinds.values().reduce(func(a, b): return a + b, 0))
	check(land_share > 0.4 and land_share < 0.95, "most of the world is still land (%d%%)" % int(land_share * 100))
	check(near_wet == 0, "no water right where the party sets out (%d)" % near_wet)
	check(near_sea == 0, "no sea within 140 squares of the start (%d)" % near_sea)
	# Towns stand on dry land, and none of their chunks get water.
	var towns := 0
	var wet_town := 0
	for rx in range(-9, 10):
		for ry in range(-9, 10):
			var t := Adventure.region_town(st, Vector2i(rx, ry))
			if t == Adventure.NO_TOWN:
				continue
			towns += 1
			# (Lizardfolk build on stilts over water and halflings dig a millpond: world generation 6.)
			var wet_people := Adventure.town_people(st, t) in ["lizardfolk", "halfling"]
			for d in [Vector2i(0, 0), Vector2i(1, 1)]:
				var ch := MapStream.chunk(st, t.x + d.x, t.y + d.y)
				check(ch.terrain == "town", "town chunk %s is a town" % str(t + d))
				for v in ch.cells:
					if v == EngineBase.WATER and not wet_people:
						wet_town += 1
	check(towns >= 3, "towns still stand here and there (%d)" % towns)
	check(wet_town == 0, "no water in a town (%d cells)" % wet_town)
	# The first town too.
	var t1 := Adventure.first_town(st)
	check(Adventure.chunk_terrain(st, t1) == "town", "the first town is still there")
	return st

func _find(st: Dictionary, f: Callable, lim := 40) -> Vector2i:
	for r in range(0, lim):
		for cy in range(-r, r + 1):
			for cx in range(-r, r + 1):
				if maxi(absi(cx), absi(cy)) == r and f.call(Vector2i(cx, cy)):
					return Vector2i(cx, cy)
	return Vector2i(9999, 9999)

func _chunks(st: Dictionary) -> void:
	print("== water in the chunks")
	var oc := _find(st, func(ck): return Adventure.chunk_terrain(st, ck) == "ocean")
	if oc.x != 9999:
		var ch := MapStream.chunk(st, oc.x, oc.y)
		var wet := 0
		var deep := 0
		for i in ch.cells.size():
			if ch.cells[i] == EngineBase.WATER:
				wet += 1
				if ch.ground[i] == MapGenerator.G_DEEP:
					deep += 1
		check(ch.terrain == "ocean" and wet > 200, "an ocean chunk is mostly water (%d cells)" % wet)
		check(deep > 50, "much of it deep (%d cells)" % deep)
		check(ch.props.all(func(p): return ch.cells[int(p.y) * MapStream.CHUNK + int(p.x)] != EngineBase.WATER), "nothing stands on the waves")
		check(MapStream.chunk(st, oc.x, oc.y).cells == ch.cells, "the same sea every time")
		# It matches the world's waters, cell for cell, so neighbouring chunks meet.
		var dry := Adventure.dry_rects(st, oc)
		var off := 0
		for y in MapStream.CHUNK:
			for x in MapStream.CHUNK:
				var k := Adventure.water_kind(st, oc.x * MapStream.CHUNK + x, oc.y * MapStream.CHUNK + y, dry)
				if k in [Adventure.W_SEA, Adventure.W_SHALLOW] and ch.cells[y * MapStream.CHUNK + x] != EngineBase.WATER:
					off += 1
		check(off == 0, "every sea cell of the world is water in the chunk (%d off)" % off)
	var co := _find(st, func(ck): return Adventure.chunk_terrain(st, ck) == "coast" and int(Adventure.water_survey(st, ck).sand) >= 5)
	if co.x != 9999:
		var ch := MapStream.chunk(st, co.x, co.y)
		var sand := 0
		var palms: int = ch.props.filter(func(p): return str(p.k) == "palm").size()
		for i in ch.cells.size():
			if ch.ground[i] == MapGenerator.G_SAND and ch.cells[i] != EngineBase.WALL:
				sand += 1
		check(sand > 20, "a coast chunk has a beach (%d sand cells, %d palms)" % [sand, palms])
	var lk := _find(st, func(ck): return Adventure.chunk_habitat(st, ck) == "lake")
	if lk.x != 9999:
		var ch := MapStream.chunk(st, lk.x, lk.y)
		check(Array(ch.cells).count(EngineBase.WATER) > 60, "a lake chunk holds water (%d cells)" % Array(ch.cells).count(EngineBase.WATER))

# ================================================================ wandering groups

func _groups(st: Dictionary) -> void:
	print("== wandering groups keep to their element")
	st.foes = 1.0
	var sea_foes := 0
	var land_foes := 0
	var bad := 0
	var fish_ashore := 0
	var n_ch := 0
	for cy in range(-30, 31):
		for cx in range(-30, 31):
			var ck := Vector2i(cx, cy)
			var t := Adventure.chunk_terrain(st, ck)
			var hab := Adventure.chunk_habitat(st, ck)
			if not t in ["ocean", "islands", "coast"] and hab != "lake" and (cx + cy) % 9 != 0:
				continue
			if t == "town":
				continue
			n_ch += 1
			var ch := MapStream.chunk(st, cx, cy)
			var grp := MapStream.chunk_group(st, ck, ch)
			var water_n := Array(ch.cells).count(EngineBase.WATER)
			for f in grp.get("foes", []):
				var md := Data.monster(str(f.mid))
				var sz: int = CombatantFactory.SIZE_CELLS.get(str(md.size), 1)
				var sea := EncounterBuilder.aquatic(md)
				if sea:
					sea_foes += 1
					if water_n < EncounterBuilder.WATER_NEEDED:
						fish_ashore += 1
				else:
					land_foes += 1
				for dx in sz:
					for dy in sz:
						var q: Vector2i = f.pos + Vector2i(dx, dy)
						# A lair's group can stand across the seam, on the next chunk's ground.
						var nb := Vector2i(floori(float(q.x) / MapStream.CHUNK), floori(float(q.y) / MapStream.CHUNK))
						var src: PackedByteArray = ch.cells if nb == Vector2i.ZERO else MapStream.chunk(st, cx + nb.x, cy + nb.y).cells
						var lq: Vector2i = q - nb * MapStream.CHUNK
						var v: int = src[lq.y * MapStream.CHUNK + lq.x]
						if sea and v != EngineBase.WATER:
							bad += 1
						elif not sea and v == EngineBase.WATER and not EncounterBuilder.wets_ok(md):
							bad += 1
						elif v == EngineBase.WALL or v == EngineBase.PIT:
							bad += 1
	print("  (%d chunks: %d sea creatures, %d others)" % [n_ch, sea_foes, land_foes])
	check(sea_foes >= 10, "the waters have sea creatures (%d)" % sea_foes)
	check(land_foes >= 10, "the land still has its monsters (%d)" % land_foes)
	check(bad == 0, "nobody stands where they can't: sea creatures in water, walkers on land (%d cells wrong)" % bad)
	check(fish_ashore == 0, "no sea creature in a chunk without water (%d)" % fish_ashore)

# ================================================================ placing a creature

func _medium() -> void:
	print("== a sea creature only in the water")
	Session.start_offline("DM", 12, 8)
	var eng: EngineBase = Session.engine
	for x in range(6, 12):
		for y in 8:
			eng.set_cell(Vector2i(x, y), EngineBase.WATER)
	var fish := CombatantFactory.from_monster("f", "reef_shark")
	var wolf := CombatantFactory.from_monster("w", "wolf")
	var whale := CombatantFactory.from_monster("k", "killer_whale")
	check(not MapStream.medium_ok(eng, fish, Vector2i(2, 2)), "a shark can't be put on land")
	check(MapStream.medium_ok(eng, fish, Vector2i(8, 2)), "a shark can be put in the water")
	check(MapStream.medium_ok(eng, wolf, Vector2i(2, 2)), "a wolf can be put on land")
	check(not MapStream.medium_ok(eng, whale, Vector2i(4, 2)), "a whale half on the beach won't do")
	check(MapStream.medium_ok(eng, whale, Vector2i(7, 2)), "a whale fully in the water will")
