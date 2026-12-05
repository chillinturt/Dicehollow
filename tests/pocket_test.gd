extends Node
## Underdark pockets (Adventure, world generation 8): how often a mountain region hides one and where they never
## are, the sealed caves and the gap in the rock, the gnome by each mouth and the delve into that pocket, the
## guarded hoard in the deepest chunk, lairs, sites, landmarks and roads keeping out, and the world map.
## Run: Godot --headless --path . res://tests/pocket_test.tscn [-- <seed>]

var errors := 0
var seed0 := 1
var found: Array = []   # [stream, pocket]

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
	_people()
	_hoard()
	_records()
	_old_worlds()
	print("pocket_test: %d failure(s)" % errors)
	get_tree().quit(1 if errors > 0 else 0)

func _stream(seed: int, terrain := "mountain") -> Dictionary:
	var m := MapGenerator.generate({"terrain": terrain, "seed": seed, "w": 40, "h": 30, "adventure": true, "include_monsters": false,
		"party": [{"level": 3}, {"level": 3}, {"level": 3}, {"level": 3}]})
	var st: Dictionary = m.stream
	st.psize = 4
	return st

# ================================================================ where pockets are

func _placement() -> void:
	print("== where pockets are")
	var R := 9
	var mountain := 0
	var with := 0
	var bad := {"terrain": 0, "town": 0, "home": 0, "first": 0, "first_map": 0, "inside": 0, "mouth": 0, "wet": 0, "lair": 0, "site": 0, "mark": 0, "size": 0}
	for i in 4:
		var seed := seed0 + i
		var st := _stream(seed, ["mountain", "forest", "mountain", "arctic"][i])
		if i == 0:
			check(Adventure.gen(st) >= Adventure.POCKET_GEN and Adventure.pockets_on(st), "a new adventure is world generation %d or later, with pockets" % Adventure.POCKET_GEN)
		var home_r := Adventure._region_of(Adventure._chunk_of(Adventure._home(st)))
		var first_r := Adventure._region_of(Adventure.first_town(st))
		for ry in range(-R, R + 1):
			for rx in range(-R, R + 1):
				var r := Vector2i(rx, ry)
				var pk := Adventure.pocket_in_region(st, r)
				if Adventure.region_terrain(st, r) == "mountain" and r != home_r and r != first_r and Adventure.region_town(st, r) == Adventure.NO_TOWN:
					mountain += 1
				if pk.is_empty():
					continue
				with += 1
				if found.size() < 6:
					found.append([st, pk])
				if Adventure.region_terrain(st, r) != "mountain":
					bad.terrain += 1
				if Adventure.region_town(st, r) != Adventure.NO_TOWN:
					bad.town += 1
				if r == home_r:
					bad.home += 1
				if r == first_r:
					bad.first += 1
				var c0 := Adventure._vec(pk.ck)
				var n := Adventure._vec(pk.n)
				if not n in [Vector2i(2, 2), Vector2i(3, 2)] or pk.rect != Rect2i(c0 * MapStream.CHUNK, n * MapStream.CHUNK):
					bad.size += 1
				for dy in n.y:
					for dx in range(-1, n.x):
						var ck := c0 + Vector2i(dx, dy)
						if Adventure._region_of(ck) != r:
							bad.inside += 1
						if Adventure._over_first(st, ck):
							bad.first_map += 1
						var want := "mouth" if dx == -1 and dy == 0 else ("underdark" if dx >= 0 else "")
						if want != "" and Adventure.site_of(st, ck) != want:
							bad.mouth += 1
						if dx >= 0 and Adventure.chunk_terrain(st, ck) != "underdark":
							bad.mouth += 1
						if not Lairs.at_chunk(st, ck).is_empty():
							bad.lair += 1
						if not Sites.at_chunk(st, ck).is_empty():
							bad.site += 1
						if not Landmarks.at_chunk(st, ck).is_empty():
							bad.mark += 1
				if Adventure.sea_value(st, Vector2(pk.rect.get_center())) < Adventure.BEACH_TOP:
					bad.wet += 1
				var m := Adventure._vec(pk.mouth)
				if m != Vector2i(pk.rect.position.x, pk.rect.position.y + 10):
					bad.mouth += 1
	var share := float(with) / maxf(1.0, float(mountain))
	print("     %d pockets in %d free mountain regions (%.0f%%); misplaced: %s" % [with, mountain, share * 100.0, str(bad)])
	check(with >= 3, "pockets turn up across four worlds (%d)" % with)
	check(share > 0.1 and share < 0.4, "about one free mountain region in five holds one (%.0f%%; chance %.0f%% less the spots that don't fit)" % [share * 100.0, Adventure.POCKET_CHANCE * 100.0])
	check(bad.terrain == 0, "only under mountains")
	check(bad.town == 0, "never in a region with a town")
	check(bad.home == 0 and bad.first == 0, "never in the region the party set out in nor the first town's")
	check(bad.first_map == 0, "never over the first map")
	check(bad.inside == 0, "the caves and their mouth chunk lie inside their region")
	check(bad.size == 0, "2 × 2 or 3 × 2 chunks, its rect matching")
	check(bad.mouth == 0, "its chunks are Underdark caves, with the mouth chunk to the west; the gap is on the west edge")
	check(bad.wet == 0, "on dry land")
	check(bad.lair == 0 and bad.site == 0 and bad.mark == 0, "no lair, minor site or landmark on a pocket or its mouth")
	# Seeded: the same world places the same pockets.
	if not found.is_empty():
		var st0: Dictionary = found[0][0]
		var pk0: Dictionary = found[0][1]
		Adventure._pocket_cache.clear()
		var again := Adventure.pocket_by_key(st0, str(pk0.key))
		check(not again.is_empty() and again.rect == pk0.rect and str(again.name) == str(pk0.name), "the same world places the same pocket (%s, %s)" % [str(pk0.name), str(pk0.key)])
		check(Adventure.pocket_at(st0, Adventure._vec(pk0.ck)).get("key", "") == pk0.key and Adventure.pockets_near(st0, Adventure._vec(pk0.ck), 1).any(func(p): return p.key == pk0.key),
			"pocket_at and pockets_near find it")
		check(Adventure.underdark_rect_at(st0, Adventure._vec(pk0.ck)) == pk0.rect, "underdark_rect_at gives its rect")
		check(_dry_covers(st0, pk0), "lakes and rivers keep off it (dry_rects)")

func _dry_covers(st: Dictionary, pk: Dictionary) -> bool:
	var c := Vector2i(pk.rect.get_center())
	for rc in Adventure.dry_rects(st, Adventure._vec(pk.ck)):
		if rc is Rect2i and rc.has_point(c):
			return true
	return false

# ================================================================ the caves

func _ground() -> void:
	print("== the caves")
	check(not found.is_empty(), "a pocket to look at")
	if found.is_empty():
		return
	var C := MapStream.CHUNK
	var gaps := 0
	var leaks := 0
	var floors := 0
	for pair in found.slice(0, 3):
		var st: Dictionary = pair[0]
		var pk: Dictionary = pair[1]
		var c0 := Adventure._vec(pk.ck)
		var n := Adventure._vec(pk.n)
		var rect: Rect2i = pk.rect
		for dy in n.y:
			for dx in n.x:
				var ck := c0 + Vector2i(dx, dy)
				var ch := MapStream.chunk(st, ck.x, ck.y)
				if dx == 0 and dy == 0:
					check(str(ch.terrain) == "underdark", "%s chunk %s is cave ground" % [str(pk.name), str(Vector2i(dx, dy))])
				for y in C:
					for x in C:
						var wp := ck * C + Vector2i(x, y)
						var v: int = ch.cells[y * C + x]
						if v == EngineBase.FLOOR:
							floors += 1
						var edge := wp.x == rect.position.x or wp.y == rect.position.y or wp.x == rect.end.x - 1 or wp.y == rect.end.y - 1
						if edge and v != EngineBase.WALL:
							if wp.x == rect.position.x and wp.y >= rect.position.y + 9 and wp.y <= rect.position.y + 11:
								gaps += 1
							else:
								leaks += 1
		var mouth := MapStream.chunk(st, c0.x - 1, c0.y)
		var east_open := 0
		for y in range(9, 12):
			if mouth.cells[y * C + C - 1] == EngineBase.FLOOR:
				east_open += 1
		check(east_open == 3, "%s: the open ground before it leads up to the gap" % str(pk.name))
	check(leaks == 0, "the caves are sealed all round (%d openings off the gap)" % leaks)
	check(gaps == 3 * mini(3, found.size()), "but for a 3-square gap in the rock on the west side (%d)" % gaps)
	check(floors > 400, "with passages inside (%d floor squares)" % floors)

# ================================================================ the gnome and the delve

func _people() -> void:
	print("== the gnome by the mouth")
	if found.is_empty():
		return
	var st: Dictionary = found[0][0]
	var pk: Dictionary = found[0][1]
	var c0 := Adventure._vec(pk.ck)
	var mouth := MapStream.chunk(st, c0.x - 1, c0.y)
	var gn := {}
	for o in mouth.objects:
		if str(o.get("role", "")) == "gnome":
			gn = o
	check(not gn.is_empty() and str(gn.nid) == "p:" + str(pk.key), "a gnome stands by the mouth, its own for this pocket (%s)" % str(gn.get("nid", "")))
	check(str(gn.get("name", "")).ends_with(str(pk.clan)), "of the clan the pocket is named for (%s, %s)" % [str(gn.get("name", "")), str(pk.name)])
	if found.size() > 1:
		var pk2: Dictionary = found[1][1]
		var g2 := Quests.start_npc(found[1][0], "gnome", str(pk2.key))
		check(str(g2.nid) != str(gn.nid), "another pocket's gnome is someone else")
	var s := {"stream": st}
	var o := gn.duplicate()
	o.pos = Vector2i(15, 7)
	st.ox = (c0.x - 1) * MapStream.CHUNK
	st.oy = c0.y * MapStream.CHUNK
	var q := Quests.generate(s, o)
	check(str(q.get("kind", "")) == "delve", "the gnome has a delve to give: %s" % str(q.get("title", "")))
	if not q.is_empty():
		var wp := Vector2i(int(q.target.wpos[0]), int(q.target.wpos[1]))
		check(pk.rect.has_point(wp), "into this pocket's caves (%s in %s)" % [str(wp), str(pk.rect)])
		check(wp.x >= pk.rect.end.x - MapStream.CHUNK, "the first errand goes to the deepest chunk")
		check(not q.target.mids.is_empty() and int(q.reward.gp) > 0, "guarded, with a reward (%d gp)" % int(q.reward.gp))
	st.ox = 0
	st.oy = 0

# ================================================================ the hoard

func _hoard() -> void:
	print("== the hoard")
	if found.is_empty():
		return
	var groups := 0
	var chests := 0
	for pair in found:
		var st: Dictionary = pair[0]
		var pk: Dictionary = pair[1]
		var hc := Adventure.pocket_hoard_chunk(pk)
		var ch := MapStream.chunk(st, hc.x, hc.y)
		var g := MapStream.chunk_group(st, hc, ch)
		if not g.get("foes", []).is_empty() and g.foes.all(func(f): return str(f.group) == "pk" + str(pk.key)):
			groups += 1
		if g.has("chest"):
			chests += 1
	check(groups == found.size(), "the deepest chunk always holds a group of things from below, one band (%d of %d)" % [groups, found.size()])
	check(chests >= 1, "guarding a hoard (%d of %d chunks had room for the chest)" % [chests, found.size()])
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var low_items := 0
	var potions := 0
	var gp := 0
	for i in 200:
		var h := MapStream.pocket_hoard(rng, 3)
		gp += int(h.gp)
		if h.gear.any(func(e): return str(e.id) == "potion_healing"):
			potions += 1
		if h.gear.any(func(e): return str(Data.items.get(str(e.id), {}).get("rarity", "")) != "" and str(e.id) != "potion_healing"):
			low_items += 1
	print("     danger 3: %d gp on average, a magic item in %d of 200" % [gp / 200, low_items])
	check(potions == 200, "always a potion of healing")
	check(gp / 200 >= 15 * 3 + 30, "coin, more than a wandering group's chest")
	var hi := 0
	for i in 100:
		var h2 := MapStream.pocket_hoard(rng, 8)
		if h2.gear.size() >= 2:
			hi += 1
	check(hi >= 90, "from 5th level a sure magic item a tier below the danger's (%d of 100)" % hi)

# ================================================================ records and the world map

func _records() -> void:
	print("== records and the world map")
	if found.is_empty():
		return
	var st: Dictionary = found[0][0].duplicate()
	var pk: Dictionary = found[0][1]
	st.erase("pockets")
	check(Adventure.atlas_pockets(st).is_empty(), "an unseen pocket isn't on the world map")
	Adventure.pocket_record(st, str(pk.key)).seen = true
	var at: Array = Adventure.atlas_pockets(st)
	check(at.size() == 1 and str(at[0].kind) == "pocket" and int(at[0].x) == int(pk.mouth[0]), "once seen it is: %s" % str(at))
	var cleaned := Adventure.pockets_clean({str(pk.key): {"seen": true, "junk": 3}, "bad": 4})
	check(cleaned.size() == 1 and bool(cleaned[str(pk.key)].seen), "saved records are checked")
	var kept := MapStream.clean(st)
	check(kept.get("pockets", {}).has(str(pk.key)), "and kept through a save")

func _old_worlds() -> void:
	print("== older worlds")
	var st := _stream(seed0)
	st.gen = 7
	Adventure._pocket_cache.clear()
	var any := false
	for ry in range(-6, 7):
		for rx in range(-6, 7):
			if not Adventure.pocket_in_region(st, Vector2i(rx, ry)).is_empty():
				any = true
	check(not any and not Adventure.pockets_on(st), "a world made before generation 8 has no pockets, so its ground stays as it was")
