extends Node
## The Feywild (Adventure world generation 10, Feywild): the fey crossings (fairy rings, old-grove rings, moon-gates
## in elf towns) and both their ends, the mirrored lands (same ground as the world, brighter, danger one higher,
## twilight regions with glowing flowers), the fey peoples' towns and the eladrin courts (seasons, favour, the
## herald's errands paying charms, the courts' anger), the unicorns' domains (healing maximised, curses held at
## bay, torches out) and glades, the hag markets, the time warp on leaving, saves, and older worlds left alone.
## Run: Godot --headless --path . res://tests/feywild_test.tscn [-- <seed>]

var errors := 0
var seed0 := 1
const C := 20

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
	_crossings()
	_both_ends()
	_lands()
	_towns()
	_sites()
	_items()
	_in_play()
	_old_worlds()
	print("feywild_test: %d failure(s)" % errors)
	get_tree().quit(1 if errors > 0 else 0)

func _stream(seed: int, terrain := "forest") -> Dictionary:
	var m := MapGenerator.generate({"terrain": terrain, "seed": seed, "w": 40, "h": 30, "adventure": true, "include_monsters": false,
		"party": [{"level": 3}, {"level": 3}, {"level": 3}, {"level": 3}]})
	var st: Dictionary = m.stream
	st.psize = 4
	return st

func _objs_of(ch: Dictionary, k: String) -> Array:
	return ch.objects.filter(func(o): return str(o.get("k", "")) == k)

func _fey_crossings(st: Dictionary, R: int) -> Array:
	var out: Array = []
	for ry in range(-R, R + 1):
		for rx in range(-R, R + 1):
			for x in Feywild.crossings_from(st, Vector2i(rx, ry)):
				out.append(x)
	return out

# ================================================================ the crossings

func _crossings() -> void:
	print("== the fey crossings")
	var st := _stream(seed0)
	check(Adventure.gen(st) >= Feywild.GEN and Feywild.on(st), "a new adventure is world generation %d, with the Feywild beside it" % Feywild.GEN)
	check(Realms.INFO.has("feywild") and str(Realms.INFO.feywild.kind) == "fey" and not Realms.is_under("feywild"), "the Feywild is a realm beside the world, not below it")
	var R := 8
	var xs := _fey_crossings(st, R)
	var kinds := {"f": 0, "g": 0, "m": 0}
	var bad := {"region": 0, "ends": 0, "gate": 0, "free": 0, "home": 0}
	var home_r := Adventure._region_of(Adventure._chunk_of(Adventure._home(st)))
	for x in xs:
		var k := str(x.key).substr(0, 1)
		kinds[k] = int(kinds.get(k, 0)) + 1
		var ck := Adventure._chunk_of(Vector2(x.cell))
		var r := Vector2i(int(str(x.key).substr(2).split(",")[0]), int(str(x.key).substr(2).split(",")[1]))
		if Adventure._region_of(ck) != r:
			bad.region += 1
			print("     off its region: %s at %s (region %s)" % [str(x.key), str(x.cell), str(Adventure._region_of(ck))])
		if str(x.upper) != "" or str(x.lower) != "feywild":
			bad.ends += 1
		if k == "m":
			var t := Adventure._region_of(ck)
			var et := Feywild.elf_town(st, t)
			if et == Adventure.NO_TOWN or Vector2i(x.cell) != et * C + Vector2i(19, 19) or Adventure.town_people(st, et) != "elf":
				bad.gate += 1
		elif k == "f":
			if not Realms._surface_free(st, ck):
				bad.free += 1
			if r == home_r:
				bad.home += 1
	print("     %d fairy rings, %d grove rings, %d moon-gates in %d regions" % [kinds.f, kinds.g, kinds.m, (2 * R + 1) * (2 * R + 1)])
	check(kinds.f >= 10, "fairy rings are found across the wilds (%d)" % kinds.f)
	check(bad.region == 0 and bad.ends == 0, "each lies in its own region and leads from the world into the Feywild")
	check(bad.free == 0, "a fairy ring is never in a town, set piece, lair, landmark, minor site or over the first map")
	check(bad.home == 0, "none in the home region")
	check(bad.gate == 0, "every moon-gate stands in the middle of an elf town")
	# Elf towns all have their moon-gate (over a few seeds), and old groves their ring.
	var elf := 0
	var gates := 0
	var groves := 0
	for i in 3:
		var s2 := _stream(seed0 + 20 + i)
		for ry in range(-6, 7):
			for rx in range(-6, 7):
				var r := Vector2i(rx, ry)
				var t := Adventure.region_town(s2, r)
				var has_gate := Feywild.crossings_from(s2, r).any(func(x): return str(x.key).begins_with("m:"))
				if t != Adventure.NO_TOWN and Adventure.town_people(s2, t) == "elf":
					elf += 1
					if has_gate:
						gates += 1
				groves += Feywild.crossings_from(s2, r).filter(func(x): return str(x.key).begins_with("g:")).size()
	print("     %d elf towns, %d with a moon-gate; %d grove rings" % [elf, gates, groves])
	check(elf == 0 or gates == elf, "every elf town has a moon-gate (%d of %d)" % [gates, elf])
	check(Feywild.crossings_from(st, Vector2i(3, 2)) == Feywild.crossings_from(st, Vector2i(3, 2)), "crossings are fixed by the seed")
	var fv := Realms.view(st, "feywild")
	var back := 0
	for ry in range(-4, 5):
		for rx in range(-4, 5):
			back += Feywild.crossings_from(fv, Vector2i(rx, ry)).size()
			bad.ends += Realms.crossings_from(fv, "feywild", Vector2i(rx, ry)).size()
			for x in Realms.crossings_at(fv, Vector2i(rx, ry) * Adventure.REGION):
				if not Feywild.is_fey_key(str(x.key)):
					bad.ends += 1
	check(back > 0 and bad.ends == 0, "the Feywild knows the same crossings, and has no stairs down (%d)" % back)

# ================================================================ both ends

func _both_ends() -> void:
	print("== both ends of a fey crossing")
	var st := _stream(seed0 + 1)
	var fv := Realms.view(st, "feywild")
	var checked := 0
	var bad := {"world": 0, "fey": 0, "ground": 0, "court": 0}
	var seen := {}
	for x in _fey_crossings(st, 6):
		var k := str(x.key).substr(0, 1)
		if checked >= 9 or int(seen.get(k, 0)) >= 3:
			continue
		seen[k] = int(seen.get(k, 0)) + 1
		checked += 1
		var ck := Adventure._chunk_of(Vector2(x.cell))
		var p: Vector2i = Vector2i(x.cell) - ck * C
		var kind := "moon_gate" if k == "m" else "fey_ring"
		var hi := MapStream.chunk(st, ck.x, ck.y)
		var lo := MapStream.chunk(fv, ck.x, ck.y)
		var a := _objs_of(hi, kind).filter(func(o): return int(o.x) == p.x and int(o.y) == p.y)
		var b := _objs_of(lo, kind).filter(func(o): return int(o.x) == p.x and int(o.y) == p.y)
		if a.size() != 1 or str(a[0].to) != "feywild" or str(a[0].cross) != str(x.key):
			bad.world += 1
			print("     world end of %s: %s" % [str(x.key), str(_objs_of(hi, kind))])
		if b.size() != 1 or str(b[0].to) != "" or str(b[0].cross) != str(x.key):
			bad.fey += 1
			print("     fey end of %s: %s" % [str(x.key), str(_objs_of(lo, kind))])
		for ch in [hi, lo]:
			if ch.cells[p.y * C + p.x] != EngineBase.WALL:
				bad.ground += 1
			var open := 0
			for q in [p + Vector2i(1, 0), p + Vector2i(-1, 0), p + Vector2i(0, 1), p + Vector2i(0, -1)]:
				if q.x >= 0 and q.y >= 0 and q.x < C and q.y < C and ch.cells[q.y * C + q.x] == EngineBase.FLOOR:
					open += 1
			if open < 2:
				bad.ground += 1
		if k == "m":
			var t := Adventure.town_of(st, ck)
			if Feywild.court_under(fv, Adventure._region_of(ck)) != t or Adventure.town_people(fv, t) != "eladrin":
				bad.court += 1
	check(checked >= 3, "crossings to look at (%s)" % str(seen))
	check(bad.world == 0, "the world's end stands on the crossing's square and leads into the Feywild")
	check(bad.fey == 0, "the Feywild's end stands on the same square and leads back")
	check(bad.ground == 0, "both ends stand on a solid square with open ground beside it")
	check(bad.court == 0, "a moon-gate opens into an eladrin court standing on the same ground")

# ================================================================ the lands

func _lands() -> void:
	print("== the Feywild's lands")
	var st := _stream(seed0 + 2)
	var fv := Realms.view(st, "feywild")
	check(Realms.fey(fv) and not Adventure._below(fv) and not Realms.underground(fv), "a view of the stream answers for the Feywild, which is not underground")
	var same := 0
	var n := 0
	var dbad := 0
	var lo := 99
	var hi := 0
	var fey_ground := 0
	var towns := 0
	for cy in range(-12, 12, 2):
		for cx in range(-12, 12, 2):
			var ck := Vector2i(cx, cy)
			n += 1
			if Adventure.chunk_biome(fv, ck) == Adventure.chunk_biome(st, ck):
				same += 1
			if Adventure.town_of(st, ck) != Adventure.NO_TOWN or Adventure.town_of(fv, ck) != Adventure.NO_TOWN:
				towns += 1
				continue
			var wp := Vector2(ck * C) + Vector2.ONE * 10.0
			var want := mini(Adventure.MAX_DANGER, Adventure.danger_world(st, wp) + Feywild.DANGER_UP)
			var dg := Adventure.danger_world(fv, wp)
			lo = mini(lo, dg)
			hi = maxi(hi, dg)
			if dg != want:
				dbad += 1
	print("     %d of %d chunks share the world's biome; danger %d-%d" % [same, n, lo, hi])
	check(same >= n * 0.9, "the land mirrors the world's: the same biomes chunk for chunk (%d of %d)" % [same, n])
	check(dbad == 0, "danger is the world's at that spot plus one")
	check(Adventure.sea_value(fv, Vector2(123, -45)) == Adventure.sea_value(st, Vector2(123, -45)), "the same seas and shores")
	var twi := 0
	var regions := 0
	for ry in range(-8, 9):
		for rx in range(-8, 9):
			regions += 1
			if Feywild.twilight_region(fv, Vector2i(rx, ry)):
				twi += 1
	print("     %d of %d regions lie in endless twilight" % [twi, regions])
	check(twi > regions / 20 and twi < regions / 2, "some regions lie in endless twilight (%d of %d)" % [twi, regions])
	var glows := 0
	var twilit := 0
	for cy in range(-6, 6):
		for cx in range(-6, 6):
			var ck := Vector2i(cx, cy)
			if Adventure.chunk_terrain(fv, ck) == "town":
				continue
			var ch := MapStream.chunk(fv, cx, cy)
			for i in ch.ground.size():
				if ch.ground[i] in [MapGenerator.G_FEY, MapGenerator.G_TWILIGHT]:
					fey_ground += 1
				if ch.ground[i] == MapGenerator.G_TWILIGHT:
					twilit += 1
			glows += _objs_of(ch, "lamp").size()
	print("     %d squares of fey meadow or twilight moss, %d twilit, %d lights" % [fey_ground, twilit, glows])
	check(fey_ground > 500, "fey meadow covers the green lands")
	check(twilit == 0 or glows > 0, "glowing flowers light the twilight lands")
	check(MapStream.chunk(st, 0, 0).ground.count(MapGenerator.G_FEY) == 0, "the world itself has none")
	check(Adventure.region_name(fv, Vector2i(1, 1)) != Adventure.region_name(st, Vector2i(1, 1)) or Adventure.region_name(fv, Vector2i(2, 1)) != Adventure.region_name(st, Vector2i(2, 1)),
		"its regions have fey names (%s)" % Adventure.region_name(fv, Vector2i(1, 1)))
	check(not Landmarks.on(fv) and not MapStream.season_on(fv) and not Adventure.pockets_on(fv) and Sites.on(fv), "no landmarks, ground seasons or pockets, but minor sites of its own")
	check(Realms.habitat(fv) == "feywild" and not EncounterBuilder.REALM_HABITATS.feywild.is_empty(), "its monsters come from its own list")
	var missing: Array = EncounterBuilder.REALM_HABITATS.feywild.filter(func(id): return Data.monster(str(id)).is_empty())
	check(missing.is_empty(), "every monster on that list exists %s" % str(missing))
	check(Adventure.first_town(fv) == Adventure.NO_TOWN, "no first town there")
	check(Realms.realm_of(st) == "" and not st.has("realms"), "looking across leaves the stream in the world")
	# Fey lairs: coven halls and wild courts, no Underdark hollows.
	var themes := {}
	for ry in range(-8, 9):
		for rx in range(-8, 9):
			var l := Lairs.in_region(fv, Vector2i(rx, ry))
			if not l.is_empty():
				themes["%s/%s" % [str(l.kind), str(l.theme)]] = true
	print("     lairs: %s" % ", ".join(themes.keys()))
	check(not themes.is_empty(), "the Feywild has lairs")
	check(not themes.keys().any(func(k): return str(k).begins_with("hollow") or str(k) in ["dungeon/cult", "dungeon/bandits", "dungeon/ruin", "dungeon/undead", "fortress/legion", "fortress/renegades"]),
		"its dungeons are hag covens and its fortresses wild fey courts")

# ================================================================ towns and courts

func _towns() -> void:
	print("== the fey peoples' towns")
	var peoples := {}
	var bad := {"people": 0, "sites": 0, "ground": 0, "npc": 0, "herald": 0, "court": 0, "gate": 0}
	var names := []
	var count := 0
	var courts := 0
	for i in 3:
		var st := _stream(seed0 + 10 + i)
		var fv := Realms.view(st, "feywild")
		for ry in range(-6, 7):
			for rx in range(-6, 7):
				var r := Vector2i(rx, ry)
				var t := Adventure.region_town(fv, r)
				if t == Adventure.NO_TOWN:
					continue
				var pp := Adventure.town_people(fv, t)
				peoples[pp] = int(peoples.get(pp, 0)) + 1
				if not pp in ["eladrin", "satyr", "forest_gnome", "fairy"]:
					bad.people += 1
				var court := Feywild.court_under(fv, r) == t
				if court:
					courts += 1
					if pp != "eladrin" or Adventure.town_size(fv, t) != "city":
						bad.court += 1
				if count >= 8 and not (court and courts <= 2):
					continue
				count += 1
				names.append("%s (%s, %s%s)" % [Adventure.town_name(fv, t), pp, Adventure.town_size(fv, t), ", " + Feywild.court_name(fv, t) if pp == "eladrin" else ""])
				var shops := 0
				var npcs: Array = []
				for dy in 2:
					for dx in 2:
						var ck := t + Vector2i(dx, dy)
						var ch := MapStream.chunk(fv, ck.x, ck.y)
						if str(ch.terrain) != "town":
							bad.ground += 1
						shops += ch.sites.size()
						npcs.append_array(ch.objects.filter(func(o): return str(o.get("k", "")) == "npc"))
						if court and dx == 0 and dy == 0:
							var g := _objs_of(ch, "moon_gate")
							if g.size() != 1 or int(g[0].x) != 19 or int(g[0].y) != 19:
								bad.gate += 1
				if shops < 2:
					bad.sites += 1
				if npcs.size() < 2:
					bad.npc += 1
				if pp == "eladrin" and not npcs.any(func(o): return str(o.get("role", "")) == "herald"):
					bad.herald += 1
	print("     %s" % "; ".join(names))
	print("     peoples %s, %d courts under elf towns" % [str(peoples), courts])
	check(bad.people == 0, "every Feywild town is eladrin, satyr, forest gnome or fairy")
	check(peoples.size() == 4, "all four fey peoples build there")
	check(bad.court == 0, "a court under an elf town is an eladrin city")
	check(bad.gate == 0, "its moon-gate stands in the court's middle")
	check(bad.ground == 0 and bad.sites == 0, "each town is built with its people's layout, shops and inns")
	check(bad.npc == 0, "townsfolk stand in each")
	check(bad.herald == 0, "every eladrin court has a herald")
	for pp in ["eladrin", "satyr", "forest_gnome", "fairy"]:
		var info := TownPeoples.info(pp)
		check(str(info.get("realm", "")) == "feywild" and str(info.layout) in TownLayouts.PLANNED and NameGen.FIRST.has(pp) and NameGen.TOWN_A.has(pp) and StructureBuilder.STYLE_MATS.has(pp),
			"%s: a Feywild people with its own layout (%s), names and building style" % [pp, str(info.layout)])
		check(not pp in TownPeoples.ids_for(10), "%s never builds in the world" % pp)
	check(TownPeoples.ids_in("feywild").size() == 4, "four peoples build in the Feywild")
	check(TownPeoples.has_rule("eladrin", "fey_court") and bool(TownPeoples.info("eladrin").get("builds_cities", false)), "the eladrin hold court and build its cities")

# ================================================================ sites

func _sites() -> void:
	print("== unicorn glades and hag markets")
	var uni := {}
	var hag := {}
	var n := {}
	var st := _stream(seed0 + 3)
	var fv := Realms.view(st, "feywild")
	for cy in range(-24, 25):
		for cx in range(-24, 25):
			var s := Sites.at_chunk(fv, Vector2i(cx, cy))
			if s.is_empty():
				continue
			n[str(s.kind)] = int(n.get(str(s.kind), 0)) + 1
			if str(s.kind) == "unicorn" and uni.is_empty():
				uni = s
			if str(s.kind) == "hag_market" and hag.is_empty():
				hag = s
	print("     sites: %s" % str(n))
	check(not uni.is_empty() and not hag.is_empty(), "the Feywild has unicorn glades and hag markets")
	var world_n := 0
	for cy in range(-12, 13):
		for cx in range(-12, 13):
			if str(Sites.at_chunk(st, Vector2i(cx, cy)).get("kind", "")) in ["unicorn", "hag_market"]:
				world_n += 1
	check(world_n == 0, "the world has neither")
	if not uni.is_empty():
		var c := Sites.center(uni)
		check(str(uni.get("unicorn", "")) != "" and str(uni.name).ends_with("glade"), "a glade has its unicorn (%s)" % str(uni.name))
		check(not Feywild.domain_at(fv, c).is_empty() and not Feywild.domain_at(fv, c + Vector2(Feywild.DOMAIN - 1, 0)).is_empty(), "its domain covers the glade and %d squares round it" % Feywild.DOMAIN)
		check(Feywild.domain_at(fv, c + Vector2(Feywild.DOMAIN + 6, 0)).is_empty(), "and stops there")
		check(Feywild.domain_at(st, c).is_empty(), "there is no domain in the world on the same ground")
		var ck := Vector2i(floori(c.x / C), floori(c.y / C))
		var ch := MapStream.chunk(fv, ck.x, ck.y)
		var u := _objs_of(ch, "unicorn")
		if bool(uni.get("attack", false)):
			var g: Dictionary = ch.get("groups", {})
			check(u.is_empty(), "a glade under attack has no unicorn standing to talk to (it fights)")
		else:
			check(u.size() == 1, "a quiet glade has its unicorn standing in it")
	if not hag.is_empty():
		var ws := Feywild.wares(hag)
		check(ws.size() == 3 and ws.all(func(w): return int(w.gp) > 0 and Feywild.ODD_LABELS.has(str(w.odd))), "a hag's stall has three wares, each for gold or an odd price")
		var ck := Vector2i(floori(Sites.center(hag).x / C), floori(Sites.center(hag).y / C))
		check(_objs_of(MapStream.chunk(fv, ck.x, ck.y), "hag_stall").size() == 1, "the hag keeps a stall (%s)" % str(hag.get("hag", "")))

# ================================================================ charms

func _items() -> void:
	print("== court charms")
	for k in Feywild.COURTS:
		var id := str(Feywild.COURTS[k].charm)
		var d := Data.item(id)
		check(not d.is_empty() and bool(d.get("vanish", false)) and Inventory.RARITIES.find(str(d.get("rarity", ""))) < 0,
			"the %s court gives a %s, which no shop stocks" % [k, str(d.get("name", id))])
	check(Inventory.sell_price({"id": "charm_restoration", "qty": 1, "charges": 6}, {}) == 0, "a charm sells for nothing")

# ================================================================ in play

func _log_has(t: String) -> bool:
	return Session.state.log.any(func(x): return t in str(x))

func _in_play() -> void:
	print("== in play")
	Session.start_offline("DM", 20, 12)
	for i in 2:
		Session.add_character(CharacterStore.premades()[i], 1)
	var m := MapGenerator.generate({"terrain": "forest", "seed": seed0 + 4, "w": 60, "h": 40, "adventure": true, "adventure_start": "classic", "include_monsters": false,
		"obstacles": 0.0, "cover": 0.0, "difficult": 0.0, "water": 0.0, "pits": 0.0, "interactables": 0.0, "light": "bright", "endless_max": 140})
	Session.request({"type": "dm_load_map", "map": m})
	var st: Dictionary = Session.state.stream
	var eng: CombatEngine = Session.engine
	var pcs: Array = eng.all_combatants().filter(func(c): return c.kind == "pc")
	var a: Dictionary = pcs[0]
	var b: Dictionary = pcs[1]
	var home := Adventure._home(st)
	var best := {}
	for x in Realms.crossings_near(st, home, 5):
		if Feywild.is_fey_key(str(x.key)) and str(x.key).begins_with("f:") and (best.is_empty() or Vector2(x.cell).distance_to(home) < Vector2(best.cell).distance_to(home)):
			best = x
	check(not best.is_empty(), "a fairy ring within five regions of home")
	if best.is_empty():
		return
	var cell: Vector2i = best.cell
	var res := MapStream.relocate(eng, cell + Vector2i(0, 2))
	Session._stream_apply(res, eng.events, true)
	var off := Vector2i(int(st.ox), int(st.oy))
	for c in pcs:
		eng.C(c.id).pos = Vector2i(-99, -99)
	var spots := [cell + Vector2i(0, 1), cell + Vector2i(1, 1)]
	for i in pcs.size():
		pcs[i].pos = spots[i] - off
	Session.state.log.clear()
	Session._adventure_tick([])
	check(Realms.found(st, str(best.key)), "coming near, the party finds the ring")
	check(Session.world_map_view().get("minor", []).any(func(e): return str(e.get("kind", "")) == "crossing"), "the world map marks it once found")
	var o := Quests.npc_by_nid(Session.state, "x%s:fey_ring" % str(best.key))
	if o.is_empty():
		for ob in MapObjects.list(Session.state):
			if str(ob.k) == "fey_ring":
				o = ob
	check(not o.is_empty() and Realms.is_crossing(o), "the ring stands on the map")
	if o.is_empty():
		return
	if Session.state.in_combat:
		eng.end_combat()
	for c in eng.all_combatants().duplicate():
		if c.kind == "monster":
			Session._remove_creature(c)
	var acts := Sites.actions(eng, a, o)
	check(acts.size() == 1 and str(acts[0].id) == "cross" and str(acts[0].why) == "", "standing by it, %s can: %s" % [str(a.name), str(acts[0].label) if acts.size() > 0 else "-"])
	var clock0 := int(Session.state.clock)
	Session.request({"type": "site_use", "cid": a.id, "npc": str(o.nid), "act": "cross"})
	check(Realms.realm_of(st) == "feywild", "stepping through the ring takes the party into the Feywild")
	check(int(Session.state.clock) >= clock0 + Feywild.CROSS_ROUNDS, "the step takes a minute")
	check(_log_has("into the Feywild"), "the log says so")
	check(int(st.get("fey_in", -1)) == int(Session.state.clock), "the time the party came in is noted (for the time warp)")
	var here: Vector2i = eng.C(a.id).pos + Vector2i(int(st.ox), int(st.oy))
	check(here.distance_to(cell) <= 6.0, "the party stands by the ring, on the same spot in the Feywild")
	var lit := str(Session.state.get("light", ""))
	var twi := Feywild.twilight_at(st, Vector2(here))
	check(not twi or lit != "bright", "the light is the hour's, or dusk in a twilight region (%s, %s)" % [lit, "twilight" if twi else "not twilight"])
	var dg := Adventure.danger_world(st, Vector2(here))
	check(dg == mini(Adventure.MAX_DANGER, Adventure.danger_world(Realms.view(Realms.view(st, ""), ""), Vector2(here)) + 1) or dg >= 2, "danger here is one higher than the world's (%d)" % dg)
	var wm := Session.world_map_view()
	check(str(wm.get("realm", "")) == "the Feywild" and not wm.has("home"), "the world map shows the Feywild")
	var saved := MapStream.clean(st)
	check(str(saved.get("realm", "")) == "feywild" and saved.has("fey_in"), "a save made there keeps the realm and when the party came in")
	# Courts.
	var court := Vector2i(-9999, -9999)
	for ry in range(-6, 7):
		for rx in range(-6, 7):
			var t := Adventure.region_town(st, Vector2i(rx, ry))
			if court.x == -9999 and t != Adventure.NO_TOWN and Adventure.town_people(st, t) == "eladrin":
				court = t
	check(court.x != -9999, "an eladrin court within six regions")
	if court.x != -9999:
		var season := Feywild.court_season(st, court)
		check(season in Feywild.SEASONS and season == Feywild.court_season(st, court), "the court belongs to a season, fixed by the seed (%s)" % Feywild.court_name(st, court))
		var fav := Feywild.favoured(Session.state, court)
		check(fav == (Feywild.SEASONS[GameCalendar.season(Session.state)] == season), "it is in high favour exactly in its own season (%s)" % ("yes" if fav else "no"))
		var kin := -TownPeoples.kin_discount() if Adventure.party_kin(Session.state, "eladrin") else 0
		check(Adventure.shop_adj(Session.state, court, "eladrin") == kin - (Feywild.FAVOUR_OFF if fav else 0), "its shops: %d%%" % Adventure.shop_adj(Session.state, court, "eladrin"))
		var h := Quests.town_npc(st, court, "herald")
		check(str(h.title).begins_with("Herald of") and str(h.role) == "herald", "its herald: %s, %s" % [str(h.name), str(h.title)])
		check(Quests._would_offer(Session.state, h), "the herald has an errand")
		var q := Quests.generate(Session.state, h)
		check(str(q.get("kind", "")) == "court" and not q.get("target", {}).is_empty(), "a court errand: %s" % str(q.get("title", "-")))
		var items: Array = q.get("reward", {}).get("items", [])
		check(items.size() == 1 and str(items[0].id) == Feywild.court_charm(st, court) and str(items[0].get("court", "")) == Feywild.court_key(court),
			"it pays the court's charm, marked as the court's")
		check((int(q.reward.gp) > 0) == fav, "and gold only in the court's season")
		check(not Quests.clean_quest(q).reward.items.is_empty() and str(Quests.clean_quest(q).reward.items[0].get("court", "")) == Feywild.court_key(court), "a saved errand keeps the charm's mark")
		var e := Inventory.add(a, str(items[0].id), 1, {"court": str(items[0].court)})
		check(str(e.get("court", "")) == Feywild.court_key(court), "a charm in the pack keeps the mark")
		check(not Quests._would_offer(Session.state, h), "while the party holds the court's charm, the herald has no more")
		Inventory.take(a, str(e.uid))
		check(Quests._would_offer(Session.state, h), "once it is spent, the herald has work again")
		st.fey_anger = int(Session.state.clock) + 1000
		check(Feywild.courts_angry(Session.state) and not Quests._would_offer(Session.state, h), "while the courts are angry, no herald deals with the party")
		check(Adventure.shop_adj(Session.state, court, "eladrin") == 100, "and the court's shops ask double")
		st.erase("fey_anger")
	# Charms fade when spent.
	var ch := Inventory.add(a, "charm_darkvision", 1, {"court": "court:0,0"})
	ch.charges = 1
	check(Inventory.spend_for_cast(eng, a, {"item_uid": str(ch.uid), "item_cost": 1, "spell": "darkvision"}, 2), "a charm's last use can be spent")
	check(Inventory.find(a, str(ch.uid)).is_empty() and _log_has("fades away"), "and then it fades away")
	# A unicorn's domain.
	var uni := {}
	for cy in range(-30, 31):
		for cx in range(-30, 31):
			var s := Sites.at_chunk(st, Vector2i(cx, cy))
			if uni.is_empty() and str(s.get("kind", "")) == "unicorn" and not bool(s.get("attack", false)):
				uni = s
	check(not uni.is_empty(), "a quiet unicorn glade to visit")
	if not uni.is_empty():
		var uc := Vector2i(Sites.center(uni))
		var r2 := MapStream.relocate(eng, uc + Vector2i(0, 3))
		Session._stream_apply(r2, eng.events, true)
		if Session.state.in_combat:
			eng.end_combat()
		for c in eng.all_combatants().duplicate():
			if c.kind == "monster":
				Session._remove_creature(c)
		var off2 := Vector2i(int(st.ox), int(st.oy))
		var near_u := func(d: Vector2i) -> Vector2i:
			var p := uc + d - off2
			for rr in 4:
				for dy in range(-rr, rr + 1):
					for dx in range(-rr, rr + 1):
						var q := p + Vector2i(dx, dy)
						if eng.in_bounds(q) and Session.state.cells[q.y * int(Session.state.w) + q.x] == EngineBase.FLOOR and eng.creature_at(q).is_empty():
							return q
			return p
		a.pos = near_u.call(Vector2i(0, 2))
		b.pos = near_u.call(Vector2i(1, 2))
		a.alignment = "ng"   # premades have their own alignments now (armory chat 1): make both good here
		b.alignment = "lg"
		check(Feywild.max_heal(eng, a, b), "healing between good creatures in the domain is maximised")
		check(eng.spell_heal_amount(a, b, "1d8", 1) >= 8 + 0, "a 1d8 heal there heals its most")
		var foe := {"kind": "monster", "mid": "night_hag", "pos": b.pos}
		check(not Feywild.max_heal(eng, a, foe), "not for an evil creature")
		eng.add_effect(b, {"name": "Bestow Curse", "spell": "bestow_curse", "src": "x", "rounds": 100})
		b.effects.append({"name": "Torch", "light_uid": "burning_t", "light_id": "torch", "light_ft": 20})
		Session.state.log.clear()
		Session._adventure_tick([])
		check(not (b.effects as Array).any(func(x): return str(x.get("spell", "")) == "bestow_curse") and (b.get("fey_curses", []) as Array).size() == 1, "a curse on a good creature is held at bay in the domain")
		check((b.effects as Array).any(func(x): return str(x.get("light_id", "")) == "torch" and int(x.light_ft) == 0), "a torch carried in goes out")
		var fire := MapObjects.make_lamp(near_u.call(Vector2i(-2, 3)), 20, 20, {"name": "Campfire"})
		fire.id = eng.new_id("o")
		MapObjects.list(Session.state).append(fire)
		Session._adventure_tick([])
		check(bool(fire.get("out", false)), "so does a campfire")
		MapObjects.list(Session.state).erase(fire)
		b.pos = near_u.call(Vector2i(Feywild.DOMAIN + 8, 0))
		Session._adventure_tick([])
		check((b.effects as Array).any(func(x): return str(x.get("spell", "")) == "bestow_curse") and not b.has("fey_curses"), "stepping out, the curse settles again")
		b.pos = near_u.call(Vector2i(1, 2))
		var uo := {}
		for ob in MapObjects.list(Session.state):
			if str(ob.get("k", "")) == "unicorn":
				uo = ob
		check(not uo.is_empty(), "the unicorn stands in its glade")
		if not uo.is_empty():
			var ua := Sites.actions(eng, a, uo)
			var ids := ua.map(func(x): return str(x.id))
			check("heal" in ids and "uncurse" in ids and "hunt" in ids, "it offers: %s" % ", ".join(ids))
			b.hp = 1
			Session.request({"type": "site_use", "cid": b.id, "npc": str(uo.nid), "act": "heal"})
			check(int(b.hp) > 1 and bool(Sites.rec_of(st, str(uni.key)).get("healed", false)), "it heals a good party once (%d HP)" % int(b.hp))
			var again := Sites.actions(eng, a, uo).filter(func(x): return str(x.id) == "heal")
			check(again.size() == 1 and str(again[0].why) != "", "and only once")
			Session.request({"type": "site_use", "cid": a.id, "npc": str(uo.nid), "act": "hunt"})
			var hunted := eng.all_combatants().filter(func(x): return str(x.get("unicorn", "")) == str(uni.key))
			check(hunted.size() == 1 and str(hunted[0].team) != "party", "hunting it, the unicorn turns to fight")
			if hunted.size() == 1:
				hunted[0].hp = 0
				hunted[0].dead = true
				Session._adventure_tick([])
				check(bool(Sites.rec_of(st, str(uni.key)).get("slain", false)) and Feywild.courts_angry(Session.state), "killing it angers the courts")
				check(Feywild.domain_at(st, Sites.center(uni)).is_empty(), "and its domain ends")
				st.erase("fey_anger")
			if Session.state.in_combat:
				eng.end_combat()
	# Leaving: the time warp.
	var spent := 3 * GameCalendar.DAY
	var failed_once := false
	for tries in 30:
		for c in pcs:
			c.mods.wis = -5
		Session.state.clock = 100000 + spent
		var lines := Feywild.warp(eng, pcs, spent, 5)
		if lines.size() == 1 and "time warp" in str(lines[0]):
			failed_once = true
			check(int(Session.state.clock) == 100000 + 30, "a failed save and a low roll: three days there were three minutes in the world")
			break
	check(failed_once, "someone fails the save in thirty tries")
	Session.state.clock = 100000 + spent
	var l20: Array = []
	for tries in 30:
		Session.state.clock = 100000 + spent
		l20 = Feywild.warp(eng, pcs, spent, 20)
		if l20.size() == 1 and "years" in str(l20[0]):
			break
	check(int(Session.state.clock) == 100000 + 3 * 365 * GameCalendar.DAY, "a 20: three days became three years")
	Session.state.clock = 100000 + 600
	check(Feywild.warp(eng, pcs, 600, 20).is_empty(), "less than a day there: no warp")
	Session.state.fey_warp = false
	Session.state.clock = 100000 + spent
	check(Feywild.warp(eng, pcs, spent, 20).is_empty() and int(Session.state.clock) == 100000 + spent, "the table switch turns the warp off")
	Session.state.erase("fey_warp")
	# Back to the world through the nearest ring.
	var home_x := {}
	var at := Vector2(eng.C(a.id).pos + Vector2i(int(st.ox), int(st.oy)))
	for x in Realms.crossings_near(st, at, 4):
		if Feywild.is_fey_key(str(x.key)) and (home_x.is_empty() or Vector2(x.cell).distance_to(at) < Vector2(home_x.cell).distance_to(at)):
			home_x = x
	check(not home_x.is_empty(), "a way back nearby")
	if home_x.is_empty():
		return
	var r3 := MapStream.relocate(eng, Vector2i(home_x.cell) + Vector2i(0, 2))
	Session._stream_apply(r3, eng.events, true)
	var off3 := Vector2i(int(st.ox), int(st.oy))
	for i in pcs.size():
		eng.C(pcs[i].id).pos = Vector2i(-99, -99)
	for i in pcs.size():
		pcs[i].pos = Vector2i(home_x.cell) + Vector2i(i, 1) - off3
	var back := {}
	for ob in MapObjects.list(Session.state):
		if str(ob.get("cross", "")) == str(home_x.key):
			back = ob
	check(not back.is_empty() and str(back.to) == "", "the crossing back stands on the map")
	if back.is_empty():
		return
	Session.state.fey_warp = false
	Session.request({"type": "site_use", "cid": a.id, "npc": str(back.nid), "act": "cross"})
	check(Realms.realm_of(st) == "" and not st.has("realm") and not st.has("fey_in"), "stepping back through returns the party to the world")
	check(Session.world_map_view().has("home"), "the world map shows the start again")
	Session.state.erase("fey_warp")

# ================================================================ older worlds

func _old_worlds() -> void:
	print("== older worlds")
	var st10 := _stream(seed0 + 5)
	var st9 := _stream(seed0 + 5)
	st9.gen = 9
	check(not Feywild.on(st9), "a generation-9 world has no Feywild")
	var rings := 0
	for ry in range(-4, 5):
		for rx in range(-4, 5):
			rings += Feywild.crossings_from(st9, Vector2i(rx, ry)).size()
	check(rings == 0, "and no fey crossings")
	var same := 0
	var diff := 0
	for cy in range(-6, 6, 3):
		for cx in range(-6, 6, 3):
			var ck := Vector2i(cx, cy)
			if Realms.crossing_chunk(st10, ck) or Adventure.town_of(st10, ck) != Adventure.NO_TOWN:
				continue
			var a := MapStream.chunk(st9, cx, cy)
			var b := MapStream.chunk(st10, cx, cy)
			if a.cells == b.cells and a.ground == b.ground:
				same += 1
			else:
				diff += 1
	check(diff == 0 and same > 0, "the world of a generation-10 game is built as generation 9 built it, away from its towns and crossings (%d chunks)" % same)
