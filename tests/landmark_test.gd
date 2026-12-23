extends Node
## Landmarks (Adventure, world generation 8; scripts/core/landmarks.gd): how often they stand and where they never
## do, what each kind is built like, the minor site beside each, roads, ridges and waters keeping off, making one
## out from about three regions away (the log, the world map), innkeepers' talk and saves.
## Run: Godot --headless --path . res://tests/landmark_test.tscn [-- <seed>]

var errors := 0
var seed0 := 1
var found := {}   # kind -> [stream, landmark]
var all: Array = []

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func _ready() -> void:
	for a in Array(OS.get_cmdline_user_args()):
		if str(a).is_valid_int():
			seed0 = int(a)
	_placement()
	_ground()
	_companions()
	_kept_off()
	_sighting()
	_old_worlds()
	Session.leave()
	print("landmark_test: %d failure(s)" % errors)
	get_tree().quit(1 if errors > 0 else 0)

func _stream(seed: int, terrain := "forest") -> Dictionary:
	var m := MapGenerator.generate({"terrain": terrain, "seed": seed, "w": 40, "h": 30, "adventure": true, "include_monsters": false,
		"party": [{"level": 3}, {"level": 3}, {"level": 3}, {"level": 3}]})
	var st: Dictionary = m.stream
	st.psize = 4
	return st

# ================================================================ where they stand

func _placement() -> void:
	print("== where landmarks stand")
	var cells := 0
	var bad := {"town": 0, "lair": 0, "pocket": 0, "home": 0, "first": 0, "first_map": 0, "wet": 0, "region": 0, "size": 0, "biome": 0}
	for i in 6:
		var seed := seed0 + i
		var st := _stream(seed, ["forest", "mountain", "swamp", "arctic", "graveyard", "forest"][i])
		if i == 0:
			check(Landmarks.on(st), "a new adventure is world generation %d or later, with landmarks" % Landmarks.GEN)
		var home_r := Adventure._region_of(Adventure._chunk_of(Adventure._home(st)))
		var first_r := Adventure._region_of(Adventure.first_town(st))
		for gy in range(-3, 4):
			for gx in range(-3, 4):
				cells += 1
				var l := Landmarks.in_cell(st, Vector2i(gx, gy))
				if l.is_empty():
					continue
				all.append([st, l])
				if not found.has(str(l.kind)):
					found[str(l.kind)] = [st, l]
				var r := Adventure._vec(l.region)
				var c0 := Adventure._vec(l.ck)
				if Landmarks.cell_of_region(r) != Vector2i(gx, gy) or Adventure._region_of(c0) != r or Adventure._region_of(c0 + Vector2i.ONE) != r:
					bad.region += 1
				if Adventure.region_town(st, r) != Adventure.NO_TOWN:
					bad.town += 1
				if not Lairs.in_region(st, r).is_empty():
					bad.lair += 1
				if not Adventure.pocket_in_region(st, r).is_empty():
					bad.pocket += 1
				if r == home_r:
					bad.home += 1
				if r == first_r:
					bad.first += 1
				if l.rect != Rect2i(c0 * MapStream.CHUNK, Vector2i(40, 40)) or int(l.height) <= 0:
					bad.size += 1
				if float(Landmarks.KINDS[str(l.kind)].w.get(str(l.biome), 0.0)) <= 0.0:
					bad.biome += 1
				for dy in 2:
					for dx in 2:
						var ck := c0 + Vector2i(dx, dy)
						if Adventure._over_first(st, ck):
							bad.first_map += 1
						if Landmarks.at_chunk(st, ck).get("key", "") != l.key:
							bad.region += 1
						if not Lairs.at_chunk(st, ck).is_empty():
							bad.lair += 1
				if Adventure.sea_value(st, Vector2(l.rect.get_center())) < Adventure.BEACH_TOP:
					bad.wet += 1
	var share := float(all.size()) / float(cells)
	print("     %d landmarks in %d cells of %d × %d regions (%.0f%%); kinds %s; misplaced %s" % [all.size(), cells, Landmarks.GRID, Landmarks.GRID, share * 100.0, str(found.keys()), str(bad)])
	check(share > 0.35 and share <= Landmarks.CHANCE + 0.02, "about one cell of %d × %d regions in two has one (%.0f%%)" % [Landmarks.GRID, Landmarks.GRID, share * 100.0])
	check(found.size() == Landmarks.KINDS.size(), "every kind turns up across six worlds (%s)" % ", ".join(found.keys()))
	check(bad.region == 0, "2 × 2 chunks inside one region of their cell")
	check(bad.size == 0, "a 40 × 40-square footprint, with a height")
	check(bad.biome == 0, "each kind only where its biome suits it")
	check(bad.town == 0 and bad.lair == 0 and bad.pocket == 0, "never in a region with a town, a lair or an Underdark pocket")
	check(bad.home == 0 and bad.first == 0 and bad.first_map == 0, "never where the party set out, the first town's region or over the first map")
	check(bad.wet == 0, "on dry land")
	if not all.is_empty():
		var st0: Dictionary = all[0][0]
		var l0: Dictionary = all[0][1]
		Landmarks._cache.clear()
		var again := Landmarks.by_key(st0, str(l0.key))
		check(str(again.get("name", "")) == str(l0.name) and again.rect == l0.rect and str(again.kind) == str(l0.kind), "the same world places the same landmark (%s)" % str(l0.name))

# ================================================================ what they are built like

func _ground() -> void:
	print("== what each kind is built like")
	var C := MapStream.CHUNK
	for kind in Landmarks.KINDS:
		if not found.has(kind):
			continue
		var st: Dictionary = found[kind][0]
		var l: Dictionary = found[kind][1]
		var c0 := Adventure._vec(l.ck)
		var counts := {}
		var props := 0
		var labelled := false
		var objs_on := 0
		for dy in 2:
			for dx in 2:
				var ch := MapStream.chunk(st, c0.x + dx, c0.y + dy)
				for i in ch.cells.size():
					counts[int(ch.cells[i])] = int(counts.get(int(ch.cells[i]), 0)) + 1
				for i in ch.ground.size():
					var gk := "g%d" % int(ch.ground[i])
					counts[gk] = int(counts.get(gk, 0)) + 1
				props += ch.props.size()
				if ch.labels.any(func(lb): return str(lb.get("text", lb.get("t", ""))).to_lower().contains(str(l.name).to_lower().trim_prefix("the "))):
					labelled = true
				objs_on += ch.objects.filter(func(o): return str(o.k) in ["gather_ore", "gather_wood", "gather_herb", "gather_clay"]).size()
		var wall := int(counts.get(EngineBase.WALL, 0))
		var water := int(counts.get(EngineBase.WATER, 0))
		var pit := int(counts.get(EngineBase.PIT, 0))
		var floor := int(counts.get(EngineBase.FLOOR, 0)) + int(counts.get(EngineBase.DIFFICULT, 0))
		print("     %s (%s): wall %d, water %d, pit/lava %d, floor %d, props %d" % [str(l.name), kind, wall, water, pit, floor, props])
		check(labelled, "%s: its name is written on the map" % str(l.name))
		check(floor > 400, "%s: there is ground to walk round it" % str(l.name))
		match kind:
			"giant_tree":
				check(wall >= 30, "the giant tree: a trunk of living wood (%d wall squares)" % wall)
			"broken_tower":
				check(wall >= 20, "the broken tower: walls standing (%d)" % wall)
			"volcano":
				check(int(counts.get("g%d" % MapGenerator.G_LAVA, 0)) > 0 and int(counts.get("g%d" % MapGenerator.G_ASH, 0)) > 20, "the volcano: lava in its crater, ash on its slopes")
			"waterfall":
				check(water >= 30, "the waterfall: a plunge pool and its stream (%d water squares)" % water)
			"colossus":
				check(wall >= 15, "the colossus: fallen stone limbs (%d)" % wall)
		check(objs_on == 0, "%s: no gathering nodes on it" % str(l.name))
		var plan := Landmarks.plan(st, l)
		check(int(plan.n) == 40 and plan.cells.size() == 1600, "%s: planned whole (40 × 40) and sliced per chunk" % str(l.name))

# ================================================================ the site beside it

func _companions() -> void:
	print("== the minor site beside it")
	var with := 0
	var right_kind := 0
	var tried := 0
	var two := 0
	for pair in all:
		var st: Dictionary = pair[0]
		var l: Dictionary = pair[1]
		tried += 1
		var sites_here: Array = []
		for c in l.companions:
			var s := Sites.at_chunk(st, Adventure._vec(c))
			if not s.is_empty() and bool(s.get("landmark", false)):
				sites_here.append(s)
		if sites_here.size() >= 1:
			with += 1
			if str(sites_here[0].kind) in Landmarks.KINDS[str(l.kind)].sites:
				right_kind += 1
		if sites_here.size() > 1:
			two += 1
	print("     %d of %d landmarks have their site" % [with, tried])
	check(with >= tried * 0.7, "most landmarks have a minor site beside them (%d of %d; one only where a side chunk takes it)" % [with, tried])
	check(right_kind == with, "of a kind that suits it (a shrine by the giant tree, a den in the broken tower's shadow...)")
	check(two == 0, "only one each")

# ================================================================ kept off

func _kept_off() -> void:
	print("== roads, ridges and waters keep off")
	var road_hits := 0
	var ridge_hits := 0
	var site_hits := 0
	var dry_ok := 0
	var C := MapStream.CHUNK
	for pair in all:
		var st: Dictionary = pair[0]
		var l: Dictionary = pair[1]
		var c0 := Adventure._vec(l.ck)
		for dy in 2:
			for dx in 2:
				var ck := c0 + Vector2i(dx, dy)
				if Adventure.road_cost(st, ck) < Adventure.ROAD_BLOCK:
					road_hits += 1
				var rm := Adventure.ridge_mask(st, ck)
				for v in rm:
					if v != 0:
						ridge_hits += 1
						break
				if not Sites.at_chunk(st, ck).is_empty():
					site_hits += 1
		if Adventure.dry_rects(st, c0).any(func(rc): return rc is Rect2i and rc.encloses(l.rect)):
			dry_ok += 1
	check(road_hits == 0, "roads go round them (%d landmark chunks a road may cross)" % road_hits)
	check(ridge_hits == 0, "no ridge cuts across one")
	check(site_hits == 0, "no minor site stands on one")
	check(dry_ok == all.size(), "lakes and rivers keep off (%d of %d)" % [dry_ok, all.size()])

# ================================================================ seen from afar

func _sighting() -> void:
	print("== seen from afar")
	Session.start_offline("DM", 20, 12)
	for i in 2:
		Session.add_character(CharacterStore.premades()[i], 1)
	var m := MapGenerator.generate({"terrain": "forest", "seed": seed0 + 3, "w": 60, "h": 40, "adventure": true, "adventure_start": "classic", "include_monsters": false,
		"obstacles": 0.0, "cover": 0.0, "difficult": 0.0, "water": 0.0, "pits": 0.0, "interactables": 0.0, "light": "bright", "endless_max": 140})
	Session.request({"type": "dm_load_map", "map": m})
	var st: Dictionary = Session.state.stream
	var eng: CombatEngine = Session.engine
	var pcs: Array = eng.all_combatants().filter(func(c): return c.kind == "pc")
	var home := Adventure._home(st)
	var l := {}
	var bd := INF
	# The nearest one the party hasn't made out yet (one may already stand in sight of home).
	for g in Landmarks.near(st, Adventure._chunk_of(home), 2):
		if Landmarks.spotted(st).has(str(g.key)):
			continue
		var d := Vector2(Landmarks.center(g)).distance_to(home)
		if d < bd:
			bd = d
			l = g
	check(not l.is_empty(), "a landmark within two cells of home")
	if l.is_empty():
		return
	check(Landmarks.atlas_landmarks(st).is_empty() or Landmarks.spotted(st).has(str(l.key)) == false, "not on the world map before it is made out")
	var ox0 := int(st.ox)
	var oy0 := int(st.oy)
	var a: Dictionary = pcs[0]
	var lr := Adventure._vec(l.region)
	# Stand the party five regions off: too far to make it out.
	var far := Vector2i((lr.x - 5) * Adventure.REGION * MapStream.CHUNK + 40, lr.y * Adventure.REGION * MapStream.CHUNK + 40)
	st.ox = far.x - int(a.pos.x)
	st.oy = far.y - int(a.pos.y)
	for c in pcs:
		c.pos = a.pos
	var lines := Landmarks.tick(eng)
	check(not lines.any(func(t): return str(l.name).to_lower() in str(t).to_lower()), "five regions off, the party can't make it out")
	# Three regions off: there it is.
	var near := Vector2i((lr.x - 3) * Adventure.REGION * MapStream.CHUNK + 40, lr.y * Adventure.REGION * MapStream.CHUNK + 40)
	st.ox = near.x - int(a.pos.x)
	st.oy = near.y - int(a.pos.y)
	lines = Landmarks.tick(eng)
	var line := ""
	for t in lines:
		if str(l.name).to_lower().trim_prefix("the ") in str(t).to_lower():
			line = str(t)
	print("     ", line)
	check(line != "", "three regions off, the log says what it is and where")
	check(("miles" in line or " ft " in line) and "🌍 Map" in line, "how far, and that it is on the map")
	check(Landmarks.tick(eng).is_empty(), "only once")
	var at: Array = Landmarks.atlas_landmarks(st)
	check(at.any(func(e): return str(e.kind) == str(l.kind) and int(e.height) == int(l.height)), "the world map has it, with its kind and height")
	var view := Session.world_map_view()
	check(view.get("landmarks", []).size() >= 1, "Session.world_map_view sends landmarks to the 🌍 Map")
	var kept := MapStream.clean(st)
	check(kept.get("landmarks", {}).has(str(l.key)), "made-out landmarks are kept through a save")
	check(Landmarks.clean({"1,2": true, "junk": true, "3,-4": 1}).size() == 2, "saved records are checked")
	# Innkeepers' talk.
	var r := Adventure._vec(l.region)
	var told := ""
	for ry in range(r.y - 4, r.y + 5):
		for rx in range(r.x - 4, r.x + 5):
			var t := Adventure.region_town(st, Vector2i(rx, ry))
			if t != Adventure.NO_TOWN and told == "":
				told = Landmarks.rumour(st, t)
	print("     ", told)
	check(told.contains("mile"), "an innkeeper near one tells of it")
	st.ox = ox0
	st.oy = oy0

func _old_worlds() -> void:
	print("== older worlds")
	var st := _stream(seed0)
	st.gen = 7
	Landmarks._cache.clear()
	var any := false
	for gy in range(-3, 4):
		for gx in range(-3, 4):
			if not Landmarks.in_cell(st, Vector2i(gx, gy)).is_empty():
				any = true
	check(not any, "a world made before generation 8 has no landmarks")
