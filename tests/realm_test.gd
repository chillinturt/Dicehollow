extends Node
## The realms below the surface (Adventure world generation 9, Realms): where the ways down are and that both ends
## of every crossing stand where they should, the Underdark's lands, danger bands and darkness, its cities of drow,
## duergar and deep gnomes, the deep stairs on down to the Lower Underdark, crossing over in play (records swapped,
## the light, the world map), saves, the players' copy, and older worlds left as they were.
## Run: Godot --headless --path . res://tests/realm_test.tscn [-- <seed>]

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
	_placement()
	_both_ends()
	_lands()
	_cities()
	_records()
	_in_play()
	_old_worlds()
	print("realm_test: %d failure(s)" % errors)
	get_tree().quit(1 if errors > 0 else 0)

func _stream(seed: int, terrain := "mountain") -> Dictionary:
	var m := MapGenerator.generate({"terrain": terrain, "seed": seed, "w": 40, "h": 30, "adventure": true, "include_monsters": false,
		"party": [{"level": 3}, {"level": 3}, {"level": 3}, {"level": 3}]})
	var st: Dictionary = m.stream
	st.psize = 4
	return st

func _objs_of(ch: Dictionary, k: String) -> Array:
	return ch.objects.filter(func(o): return str(o.get("k", "")) == k)

# ================================================================ where the ways down are

func _placement() -> void:
	print("== where the ways down are")
	var st := _stream(seed0)
	check(Adventure.gen(st) >= Realms.GEN and Realms.on(st), "a new adventure is world generation %d, with realms below" % Realms.GEN)
	check(not Realms.underground(st) and Realms.realm_of(st) == "", "it starts on the surface")
	var R := 8
	var downs := 0
	var pockets := 0
	var cave_regions := 0
	var bad := {"biome": 0, "free": 0, "home": 0, "region": 0, "pocket": 0}
	var home_r := Adventure._region_of(Adventure._chunk_of(Adventure._home(st)))
	for ry in range(-R, R + 1):
		for rx in range(-R, R + 1):
			var r := Vector2i(rx, ry)
			var has_cave := false
			for dy in Adventure.REGION:
				for dx in Adventure.REGION:
					if Adventure.chunk_biome(st, r * Adventure.REGION + Vector2i(dx, dy)) == "cave":
						has_cave = true
			if has_cave:
				cave_regions += 1
			for x in Realms.crossings_from(st, "", r):
				var ck := Adventure._chunk_of(Vector2(x.cell))
				if Adventure._region_of(ck) != r:
					bad.region += 1
				if str(x.key).begins_with("d:"):
					downs += 1
					if not Adventure.chunk_biome(st, ck) in ["cave", "mountain", "tarns"]:
						bad.biome += 1
					if not Realms._surface_free(st, ck):
						bad.free += 1
					if r == home_r:
						bad.home += 1
				elif str(x.key).begins_with("w:"):
					bad.region += 1   # (no wild start in this stream)
				else:
					pockets += 1
					var pk := Adventure.pocket_in_region(st, r)
					if pk.is_empty() or ck != Adventure.pocket_hoard_chunk(pk):
						bad.pocket += 1
				if str(x.lower) != "underdark" or str(x.upper) != "":
					bad.region += 1
	print("     %d ways down, %d pocket ways, %d regions with cave country" % [downs, pockets, cave_regions])
	check(downs >= 3, "ways down are found across the land (%d in %d regions)" % [downs, (2 * R + 1) * (2 * R + 1)])
	check(bad.biome == 0, "every way down is in cave country or the mountains")
	check(bad.free == 0, "never in a town, set piece, lair, landmark, minor site or over the first map")
	check(bad.home == 0, "none in the home region")
	check(bad.region == 0, "each lies in its own region and leads to the Upper Underdark")
	check(bad.pocket == 0, "a pocket's deep way is in the pocket's hoard chunk")
	# Deep stairs from the Upper Underdark to the Lower.
	var stairs := 0
	var n := 0
	for ry in range(-R, R + 1):
		for rx in range(-R, R + 1):
			n += 1
			for x in Realms.crossings_from(st, "underdark", Vector2i(rx, ry)):
				stairs += 1
				if str(x.lower) != "deep" or not str(x.key).begins_with("s:"):
					bad.region += 1
	check(stairs > n / 12 and stairs < n / 2, "deep stairs lead on down from about one Upper Underdark region in five (%d of %d)" % [stairs, n])
	check(Realms.crossings_from(st, "deep", Vector2i.ZERO).is_empty(), "nothing leads below the Lower Underdark")
	check(Realms.crossings_from(st, "", Vector2i(3, 2)) == Realms.crossings_from(st, "", Vector2i(3, 2)), "crossings are fixed by the seed")

# ================================================================ both ends

func _both_ends() -> void:
	print("== both ends of a crossing")
	var st := _stream(seed0)
	var checked := 0
	var bad := {"down": 0, "up": 0, "ground": 0, "same": 0}
	for ry in range(-6, 7):
		for rx in range(-6, 7):
			for x in Realms.crossings_from(st, "", Vector2i(rx, ry)) + Realms.crossings_from(Realms.view(st, "underdark"), "underdark", Vector2i(rx, ry)):
				if checked >= 8:
					continue
				checked += 1
				var ck := Adventure._chunk_of(Vector2(x.cell))
				var p: Vector2i = Vector2i(x.cell) - ck * C
				var top := Realms.view(st, str(x.upper))
				var bottom := Realms.view(st, str(x.lower))
				var hi := MapStream.chunk(top, ck.x, ck.y)
				var lo := MapStream.chunk(bottom, ck.x, ck.y)
				var d := _objs_of(hi, "descent").filter(func(o): return int(o.x) == p.x and int(o.y) == p.y)
				var u := _objs_of(lo, "ascent").filter(func(o): return int(o.x) == p.x and int(o.y) == p.y)
				if d.size() != 1 or str(d[0].cross) != str(x.key) or str(d[0].to) != str(x.lower):
					bad.down += 1
				if u.size() != 1 or str(u[0].cross) != str(x.key) or str(u[0].to) != str(x.upper):
					bad.up += 1
				for ch in [hi, lo]:
					if ch.cells[p.y * C + p.x] != EngineBase.WALL:
						bad.ground += 1
					for q in [p + Vector2i(1, 0), p + Vector2i(-1, 0), p + Vector2i(0, 1), p + Vector2i(0, -1)]:
						if q.x >= 0 and q.y >= 0 and q.x < C and q.y < C and ch.cells[q.y * C + q.x] != EngineBase.FLOOR:
							bad.ground += 1
				if not Realms.is_crossing(d[0] if d.size() > 0 else {}) or not bool(MapObjects.KINDS.descent.get("npc", false)):
					bad.same += 1
	check(checked >= 4, "crossings to look at (%d)" % checked)
	check(bad.down == 0, "a stair down stands in the upper realm's chunk, on the crossing's square, leading to the realm below")
	check(bad.up == 0, "the way back up stands on the very same square in the realm below")
	check(bad.ground == 0, "each stands on a solid square with open floor round it, at both ends")
	check(bad.same == 0, "they are crossings, used through 💬 like a signpost")

# ================================================================ the lands below

func _lands() -> void:
	print("== the lands below")
	var st := _stream(seed0 + 1)
	for realm in ["underdark", "deep"]:
		var v := Realms.view(st, realm)
		check(Adventure._below(v) and Realms.realm_of(v) == realm, "%s: a view of the stream answers for it" % Realms.name_of(realm))
		var biomes := {}
		var lo := 99
		var hi := 0
		var bad_size := 0
		var links := 0
		var pairs := 0
		var glows := 0
		var water := 0
		var lava := 0
		var terrains := {}
		for cy in range(-12, 12, 2):
			for cx in range(-12, 12, 2):
				var ck := Vector2i(cx, cy)
				biomes[Realms.chunk_biome(v, ck)] = true
				var dg := Adventure.danger_world(v, Vector2(ck * C) + Vector2.ONE * 10.0)
				lo = mini(lo, dg)
				hi = maxi(hi, dg)
				terrains[Adventure.chunk_terrain(v, ck)] = true
		for cy in range(-4, 4):
			for cx in range(-4, 4):
				var a := MapStream.chunk(v, cx, cy)
				var b := MapStream.chunk(v, cx + 1, cy)
				if a.cells.size() != C * C or a.ground.size() != C * C:
					bad_size += 1
				pairs += 1
				for y in C:
					if a.cells[y * C + C - 1] != EngineBase.WALL and b.cells[y * C] != EngineBase.WALL:
						links += 1
						break
				glows += _objs_of(a, "lamp").size()
				for i in a.cells.size():
					if a.cells[i] == EngineBase.WATER:
						water += 1
					if a.ground[i] == MapGenerator.G_LAVA:
						lava += 1
		var band: Array = Realms.INFO[realm].danger
		print("     %s: lands %s, danger %d-%d, %d glowing lights in 64 chunks" % [realm, ", ".join(biomes.keys()), lo, hi, glows])
		check(biomes.size() >= 4 and biomes.keys().all(func(b): return Realms.BIOMES.has(b)), "%s has its own lands (%s)" % [realm, ", ".join(biomes.keys())])
		check(lo >= int(band[0]) and hi <= int(band[1]) and hi > lo, "%s's danger stays within %d-%d and varies" % [realm, int(band[0]), int(band[1])])
		check(terrains.keys().all(func(t): return t in ["underdark", "town"]) and terrains.has("underdark"), "its terrain is the Underdark (or a city)")
		check(bad_size == 0, "every chunk is a full 20 × 20")
		check(links >= pairs * 0.7, "neighbouring chunks join through their cave openings (%d of %d)" % [links, pairs])
		check(glows > 0, "something glows in the dark down here")
		if realm == "underdark":
			check(water > 0, "dark lakes hold water")
		check(Adventure.region_name(v, Vector2i(1, 1)) != Adventure.region_name(st, Vector2i(1, 1)) or Adventure.region_name(v, Vector2i(2, 1)) != Adventure.region_name(st, Vector2i(2, 1)),
			"regions below have their own names (%s)" % Adventure.region_name(v, Vector2i(1, 1)))
		check(not Landmarks.on(v) and not Sites.on(v) and not MapStream.season_on(v) and not Adventure.pockets_on(v), "no landmarks, minor sites, seasons or pockets below")
		check(Realms.habitat(v) == Realms.INFO[realm].habitat and not EncounterBuilder.REALM_HABITATS[Realms.habitat(v)].is_empty(), "its monsters come from its own list")
		check(Adventure.first_town(v) == Adventure.NO_TOWN, "no first town below")
	# The surface is unchanged by all this.
	check(Realms.realm_of(st) == "" and not st.has("realms"), "looking below leaves the stream on the surface")

# ================================================================ cities

func _cities() -> void:
	print("== the cities below")
	var peoples := {}
	var deep_peoples := {}
	var bad := {"people": 0, "sites": 0, "crossing": 0, "ground": 0, "npc": 0}
	var names := []
	var count := 0
	for i in 3:
		var st := _stream(seed0 + 10 + i)
		for realm in ["underdark", "deep"]:
			var v := Realms.view(st, realm)
			for ry in range(-5, 6):
				for rx in range(-5, 6):
					var t := Adventure.region_town(v, Vector2i(rx, ry))
					if t == Adventure.NO_TOWN:
						continue
					var pp := Adventure.town_people(v, t)
					if realm == "underdark":
						peoples[pp] = int(peoples.get(pp, 0)) + 1
					else:
						deep_peoples[pp] = true
					if not pp in ["drow", "duergar", "deep_gnome"]:
						bad.people += 1
					if count >= 6:
						continue
					count += 1
					names.append("%s (%s, %s)" % [Adventure.town_name(v, t), pp, Adventure.town_size(v, t)])
					var shops := 0
					var npcs := 0
					for dy in 2:
						for dx in 2:
							var ck := t + Vector2i(dx, dy)
							if Realms.crossing_chunk(v, ck):
								bad.crossing += 1
							var ch := MapStream.chunk(v, ck.x, ck.y)
							if str(ch.terrain) != "town":
								bad.ground += 1
							shops += ch.sites.size()
							npcs += ch.objects.filter(func(o): return str(o.get("k", "")) == "npc").size()
					if shops < 2:
						bad.sites += 1
					if npcs < 2:
						bad.npc += 1
	print("     %s" % "; ".join(names))
	print("     upper peoples %s, lower %s" % [str(peoples), str(deep_peoples.keys())])
	check(bad.people == 0, "every city below is drow, duergar or deep gnome")
	check(peoples.size() == 3, "all three peoples build in the Upper Underdark")
	check(not deep_peoples.is_empty(), "the Lower Underdark has cities too")
	check(bad.ground == 0 and bad.sites == 0, "each city is built with its people's layout, shops and inns")
	check(bad.npc == 0, "townsfolk stand in each")
	check(bad.crossing == 0, "no city stands on a crossing")
	for pp in ["drow", "duergar", "deep_gnome"]:
		var info := TownPeoples.info(pp)
		check(str(info.get("realm", "")) == "underdark" and str(info.layout) in TownLayouts.PLANNED and not (info.get("rules", []) as Array).is_empty(),
			"%s: an Underdark people with its own layout (%s) and rules (%s)" % [pp, str(info.layout), ", ".join(info.rules)])
		check(not pp in TownPeoples.ids_for(9), "%s never builds on the surface" % pp)
		check(NameGen.FIRST.has(pp) and NameGen.TOWN_A.has(pp), "%s has names of its own" % pp)
	check(TownPeoples.ids_in("deep") == TownPeoples.ids_in("underdark") and TownPeoples.ids_in("deep").size() == 3, "the same three build in both realms")
	var gem := {"id": "gem_10", "qty": 1}
	var gnome_shop := {"buy_mod": TownPeoples.shop_mods("deep_gnome", "general").get("buy", {})}
	check(Inventory.buy_rate(gem, gnome_shop) == 110 and Inventory.buy_rate(gem, {}) == 100, "deep gnomes pay 110% for gems (others 100%)")
	var venom := {"id": "harvested_venom", "qty": 1}
	check(Inventory.buy_rate(venom, {"buy_mod": TownPeoples.shop_mods("drow", "alchemist").get("buy", {})}) == 150, "drow pay 150% for harvested venom")
	check(TownPeoples.shop_mods("duergar", "smith").get("buy", {}).get("material", 0) == 75, "duergar forges take raw materials at 75%")

# ================================================================ records

func _records() -> void:
	print("== each realm keeps its own records")
	var st := _stream(seed0 + 2)
	st.seen_town = "surface town"
	st.lairs = {"1,1": {"cleared": true}}
	st.crossings = {"d:1,1": true}
	st.visited = ["0,0"]
	Realms.swap(st, "underdark")
	check(Realms.realm_of(st) == "underdark" and not st.has("seen_town") and not st.has("lairs") and not st.has("crossings"), "going down puts the surface's records away")
	check(st.realms.surface.seen_town == "surface town" and st.realms.surface.lairs.has("1,1"), "...into st.realms")
	check(not st.has("visited") and st.realms.surface.visited == ["0,0"], "even the chunks walked are the realm's own (visited)")
	st.seen_town = "underdark town"
	Realms.mark_found(st, "d:1,1")
	Realms.swap(st, "deep")
	check(st.realms.underdark.seen_town == "underdark town" and st.realms.has("surface"), "going further down keeps both")
	var saved := MapStream.clean(st)
	check(str(saved.get("realm", "")) == "deep" and saved.get("realms", {}).has("surface") and saved.realms.has("underdark"), "a save keeps the realm and the others' records")
	check(saved.realms.surface.get("crossings", {}).has("d:1,1"), "...including the crossings each realm has found")
	Realms.swap(st, "")
	check(Realms.realm_of(st) == "" and not st.has("realm") and st.seen_town == "surface town" and st.lairs.has("1,1"), "coming back up brings the surface's records back")
	check(st.realms.has("underdark") and st.realms.has("deep"), "and puts the realms' away")
	var st2 := _stream(seed0 + 2)
	st2.realm = "nowhere"
	check(Realms.realm_of(st2) == "", "an unknown realm reads as the surface")
	check(not MapStream.clean(st2).has("realm"), "and is not saved")

# ================================================================ in play

func _log_has(t: String) -> bool:
	return Session.state.log.any(func(x): return t in str(x))

func _in_play() -> void:
	print("== in play")
	Session.start_offline("DM", 20, 12)
	for i in 2:
		Session.add_character(CharacterStore.premades()[i], 1)
	var m := MapGenerator.generate({"terrain": "mountain", "seed": seed0 + 3, "w": 60, "h": 40, "adventure": true, "adventure_start": "classic", "include_monsters": false,
		"obstacles": 0.0, "cover": 0.0, "difficult": 0.0, "water": 0.0, "pits": 0.0, "interactables": 0.0, "light": "bright", "endless_max": 140})
	Session.request({"type": "dm_load_map", "map": m})
	var st: Dictionary = Session.state.stream
	var eng: CombatEngine = Session.engine
	var pcs: Array = eng.all_combatants().filter(func(c): return c.kind == "pc")
	var a: Dictionary = pcs[0]
	var home := Adventure._home(st)
	# The nearest way down.
	var best := {}
	for x in Realms.crossings_near(st, home, 4):
		if str(x.here) == "upper" and (best.is_empty() or Vector2(x.cell).distance_to(home) < Vector2(best.cell).distance_to(home)):
			best = x
	check(not best.is_empty(), "a way down within four regions of home")
	if best.is_empty():
		return
	print("     %s at %s, %d squares from home" % [str(best.name), str(best.cell), int(Vector2(best.cell).distance_to(home))])
	var cell: Vector2i = best.cell
	var res := MapStream.relocate(eng, cell + Vector2i(0, 2))
	Session._stream_apply(res, eng.events, true)
	var off := Vector2i(int(st.ox), int(st.oy))
	for c in pcs:
		eng.C(c.id).pos = Vector2i(-99, -99)
	var spots := [cell + Vector2i(0, 1), cell + Vector2i(1, 1), cell + Vector2i(-1, 1)]
	for i in pcs.size():
		pcs[i].pos = spots[i] - off
	Session.state.log.clear()
	Session._adventure_tick([])
	check(Realms.found(st, str(best.key)) and _log_has("lead down into"), "coming near, the party finds it (announced)")
	check(Session.world_map_view().get("minor", []).any(func(e): return str(e.get("kind", "")) == "crossing" and bool(e.get("down", false))), "the world map marks it once found")
	var o := Quests.npc_by_nid(Session.state, "x%s:descent" % str(best.key))
	check(not o.is_empty() and Realms.is_crossing(o), "the stair stands on the map")
	if o.is_empty():
		for ob in MapObjects.list(Session.state):
			if str(ob.k) in ["descent", "ascent"] or Vector2i(ob.pos).distance_to(cell - off) < 3:
				print("     near: ", ob.k, " ", ob.pos, " ", ob.get("nid"))
		print("     party at ", eng.C(a.id).pos, " stair local ", cell - off, " off ", off, " / ", Vector2i(int(st.ox), int(st.oy)))
		return
	# (the pocket's guards, if it is a pocket's deep way, are dealt with)
	if Session.state.in_combat:
		eng.end_combat()
	for c in eng.all_combatants().duplicate():
		if c.kind == "monster":
			Session._remove_creature(c)
	var acts := Sites.actions(eng, a, o)
	check(acts.size() == 1 and str(acts[0].id) == "cross" and str(acts[0].why) == "", "standing by it, %s can: %s" % [str(a.name), str(acts[0].label) if acts.size() > 0 else "-"])
	Session.state.in_combat = true
	check(Realms.cross_problem(eng, a, o) != "", "not in the middle of a fight")
	Session.state.in_combat = false
	var surface_atlas: int = st.get("atlas", {}).size()
	var light_before := str(Session.state.get("light", "bright"))
	Session.request({"type": "site_use", "cid": a.id, "npc": str(o.nid), "act": "cross"})
	check(Realms.realm_of(st) == "underdark", "taking the stair takes the party into the Upper Underdark")
	check(str(Session.state.light) == "dark", "it is dark down there")
	check(_log_has("long stair"), "the log says so")
	check(st.get("realms", {}).has("surface"), "the surface's records are put away")
	var here: Vector2i = eng.C(a.id).pos + Vector2i(int(st.ox), int(st.oy))
	check(here.distance_to(cell) <= 6.0, "the party stands by the foot of the stair, on the same spot below (%s)" % str(here))
	var up := Quests.npc_by_nid(Session.state, "x%s:ascent" % str(best.key))
	check(not up.is_empty() and str(up.to) == "", "the way back up stands beside them")
	var stray := 0
	for ob in Session.state.get("objects", []):
		if str(ob.get("k", "")) == "descent":
			stray += 1
	check(stray == 0, "no surface stair is left on the map")
	var dg := Adventure.danger_world(st, Vector2(here))
	check(dg >= 3 and dg <= 5, "danger here is the Upper Underdark's (%d)" % dg)
	var wm := Session.world_map_view()
	check(str(wm.get("realm", "")) == "the Upper Underdark" and not wm.has("home"), "the world map shows the realm the party is in, without the surface's start")
	check(wm.get("minor", []).any(func(e): return str(e.get("kind", "")) == "crossing" and not bool(e.get("down", true))), "and the way back up on it")
	var ps: Dictionary = Session._player_state()
	check(ps.get("stream", {}) is Dictionary and not ps.stream.has("realms"), "players' copy of the state leaves the other realms' records with the host")
	var saved := MapStream.clean(st)
	check(str(saved.get("realm", "")) == "underdark" and saved.get("realms", {}).has("surface") and saved.has("surface_light"), "a save made below keeps where the party is and the light above")
	# What glows down here keeps its own light on ground put on the map (it used to turn into 20/20 ft lanterns).
	var glow_at := func() -> Array:
		return Session.state.get("objects", []).filter(func(ob): return str(ob.get("k", "")) == "lamp" and str(ob.get("name", "")) != "City lamp")
	var glowing: Array = glow_at.call()
	for step in range(1, 9):
		if not glowing.is_empty():
			break
		MapStream.relocate(eng, here + Vector2i(60 * step, 0))
		glowing = glow_at.call()
	print("     %d glowing things on the map" % glowing.size())
	check(not glowing.is_empty(), "something glows on the map down here")
	check(glowing.all(func(ob): return bool(ob.get("on_picture", false)) and str(ob.get("name", "")) != ""), "each is part of the picture, with its name (%s)" % (str(glowing[0].get("name", "?")) if not glowing.is_empty() else "-"))
	check(glowing.all(func(ob): return int(ob.bright) <= 10 and int(ob.dim) <= 20 and int(ob.bright) < int(ob.dim)), "and gives its own small light, 5 ft bright and 15 ft dim (lava 10 and 20), not a lantern's 20 and 20")
	var lit: Array = Lighting.sources(eng).filter(func(src): return not glowing.is_empty() and src.pos == glowing[0].pos)
	check(lit.size() == 1 and int(lit[0].ft) == int(glowing[0].bright) + int(glowing[0].dim), "the light rules use it")
	if eng.C(a.id).pos + Vector2i(int(st.ox), int(st.oy)) != here:
		MapStream.relocate(eng, here)
		up = Quests.npc_by_nid(Session.state, "x%s:ascent" % str(best.key))
	# Back up.
	Session.request({"type": "site_use", "cid": a.id, "npc": str(up.nid), "act": "cross"})
	check(Realms.realm_of(st) == "" and not st.has("realm"), "climbing back up returns the party to the surface")
	check(st.get("atlas", {}).size() >= surface_atlas, "with the surface's atlas back")
	check(str(Session.state.light) == light_before, "and the light it had (%s)" % str(Session.state.light))
	check(Session.world_map_view().has("home"), "the surface map shows the start again")
	check(Realms.found(st, str(best.key)), "the way down is still marked found")

# ================================================================ older worlds

func _old_worlds() -> void:
	print("== older worlds")
	var st9 := _stream(seed0 + 4)
	var st8 := _stream(seed0 + 4)
	st8.gen = 8
	check(not Realms.on(st8), "a generation-8 world has no realms below")
	var same := 0
	var diff := 0
	var descents := 0
	for ry in range(-3, 4):
		for rx in range(-3, 4):
			if not Realms.crossings_from(st8, "", Vector2i(rx, ry)).is_empty():
				descents += 1
	for cy in range(-6, 6, 3):
		for cx in range(-6, 6, 3):
			var a := MapStream.chunk(st8, cx, cy)
			descents += _objs_of(a, "descent").size()
			if Realms.crossing_chunk(st9, Vector2i(cx, cy)):
				continue
			var b := MapStream.chunk(st9, cx, cy)
			if a.cells == b.cells and a.ground == b.ground:
				same += 1
			else:
				diff += 1
	check(descents == 0, "and no ways down on its map")
	check(diff == 0 and same > 0, "the surface of a generation-9 world is built just as generation 8 built it, away from the ways down (%d chunks match)" % same)
	var old := {"set": {"seed": 5}, "adv": true, "gen": 8, "realm": "underdark"}
	check(Realms.realm_of(old) == "underdark" and not Realms.on(old), "a stray realm on an old world turns nothing on")
