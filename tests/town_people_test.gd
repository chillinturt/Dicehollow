extends Node
## World generation 5 on an Adventure map (Adventure "the peoples", TownPeoples, TownLayouts): towns built by
## human, northfolk, dwarf and elf peoples, picked by biome; each people's buildings, layout, shop stock and
## prices, kinship, its own rule (mead hall, healers' grove, third bounty, dwarven trade); city market quarters;
## older saves keeping the towns they were made with. World generation 6 (worldgen chat 5): halfling, gnome, orc,
## dragonborn, tiefling and lizardfolk towns, their shops (tinker, trophy trader, night market, trader) and rules
## (pit bouts, tool training, clan wards, the shaman's hut, busy farms, outsiders' prices: TownRules).
## Run: Godot --headless --path . res://tests/town_people_test.tscn [-- <seed>]

var errors := 0
var seed_n := 3
const C := MapStream.CHUNK
const RELS := [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	var args := OS.get_cmdline_user_args()
	seed_n = int(args[0]) if args.size() > 0 else 3
	var st := _world(seed_n)
	_st_holder = st
	var towns := _survey(st)
	_gen(st)
	_picks(st, towns)
	_blocks(st, towns)
	_layouts(st, towns)
	_docks(st, towns)
	_shops(st, towns)
	_kin(st, towns)
	_rules(towns)
	_old_saves(st, towns)
	_peoples6(st, towns)
	_rules6(towns)
	print("town_people_test: %d errors (%d ms)" % [errors, Time.get_ticks_msec() - t0])
	print("FAILS: %d" % errors)
	get_tree().quit(1 if errors > 0 else 0)

func _world(sd: int, style := "human") -> Dictionary:
	var s := {"terrain": "forest", "seed": sd, "w": 40, "h": 30, "adventure": true, "include_monsters": false, "style": style}
	return MapGenerator.generate(s).stream

## Every town in 36 × 36 regions round the start: [[town, people], ...].
func _survey(st: Dictionary) -> Array:
	var out: Array = []
	for t in Adventure.towns_in(st, Vector2i(-18, -18), Vector2i(18, 18)):
		out.append([t, Adventure.town_people(st, t)])
	return out

func _of(towns: Array, people: String, size := "") -> Array:
	return towns.filter(func(e): return e[1] == people and (size == "" or Adventure.town_size(_st_holder, e[0]) == size)).map(func(e): return e[0])

var _st_holder: Dictionary
var _dock_count := 0

# ================================================================ generation 5

func _gen(st: Dictionary) -> void:
	print("== generation 5")
	_st_holder = st
	check(Adventure.GEN >= 5 and Adventure.gen(st) == Adventure.GEN, "a new adventure is generation %d" % Adventure.gen(st))
	check(Adventure.peoples_on(st), "a new adventure's towns have peoples")
	check(TownPeoples.ids_for(99) == ["human", "northfolk", "dwarf", "elf", "halfling", "gnome", "orc", "dragonborn", "tiefling", "lizardfolk"], "ten surface peoples in data/town_peoples.json (%s)" % str(TownPeoples.ids_for(99)))
	check(TownPeoples.ids_in("underdark") == ["drow", "duergar", "deep_gnome"], "and three in the Underdark (world generation 9; realm_test checks their towns)")
	check(TownPeoples.ids_for(5) == ["human", "northfolk", "dwarf", "elf"], "a generation-5 world knows the first four")
	check(TownPeoples.ids_for(Adventure.GEN).size() == 10, "a new world knows all ten")
	check(Adventure.town_people(st, Adventure.first_town(st)) == "human", "the first town keeps the Style setting (human)")
	var dw := _world(seed_n, "dwarf")
	check(Adventure.town_people(dw, Adventure.first_town(dw)) == "dwarf", "with Style dwarf the first town is a dwarf hold")
	check(Adventure.town_size(st, Adventure.first_town(st)) == "town", "the first town is still a town")

# ================================================================ who builds where

func _picks(st: Dictionary, towns: Array) -> void:
	print("== peoples follow the land")
	var counts := {}
	var by_biome := {}
	var off := 0
	for e in towns:
		counts[e[1]] = int(counts.get(e[1], 0)) + 1
		var b := Adventure.biome_at(st, Adventure._town_centre(st, e[0]))
		if TownPeoples.biome_weight(e[1], b) <= 0.0 and Adventure.town_size(st, e[0]) != "city":
			off += 1
		if Adventure.town_size(st, e[0]) == "city":
			continue   # (cities are human, northfolk or dwarf whatever the land)
		if not by_biome.has(b):
			by_biome[b] = {}
		by_biome[b][e[1]] = int(by_biome[b].get(e[1], 0)) + 1
	print("    towns: ", towns.size(), " ", counts)
	print("    by biome (towns and villages): ", by_biome)
	check(towns.size() > 100, "plenty of towns surveyed (%d)" % towns.size())
	for p in TownPeoples.ids_for(99):
		check(int(counts.get(p, 0)) >= 2, "%s towns exist (%d)" % [p, int(counts.get(p, 0))])
	var share := func(b: Array, p: String) -> float:
		var n := 0
		var k := 0
		for bb in b:
			for q in by_biome.get(bb, {}):
				n += int(by_biome[bb][q])
				if q == p:
					k += int(by_biome[bb][q])
		return float(k) / maxf(1.0, n)
	var arctic: float = share.call(["tundra", "taiga", "frozen_marsh"], "northfolk")
	var deep: float = share.call(["mountain", "tarns", "cave"], "dwarf")
	var woods: float = share.call(["forest"], "elf")
	var best_other := 0.0
	for q in ["human", "dwarf", "elf"]:
		best_other = maxf(best_other, share.call(["tundra", "taiga", "frozen_marsh"], q))
	var snow_n := 0
	for bb in ["tundra", "taiga", "frozen_marsh"]:
		for q in by_biome.get(bb, {}):
			snow_n += int(by_biome[bb][q])
	check(arctic > best_other or snow_n < 8, "northfolk build more towns in the snow than anyone (%.0f%% against %.0f%%, %d towns)" % [arctic * 100, best_other * 100, snow_n])
	check(deep > 0.35, "dwarves build most towns in the mountains and caves (%.0f%%)" % (deep * 100))
	check(woods > 0.2, "elves build many forest towns (%.0f%%)" % (woods * 100))
	check(float(off) / towns.size() < 0.2 and off > 0, "an off-biome town now and then (%d of %d)" % [off, towns.size()])
	var cities := towns.filter(func(e): return Adventure.town_size(st, e[0]) == "city")
	check(not cities.is_empty() and cities.all(func(e): return e[1] in ["human", "northfolk", "dwarf"]), "every city is human (or northfolk) or dwarf (%d cities)" % cities.size())
	# The same world picks the same peoples, caches or not.
	var before: Array = towns.slice(0, 40).map(func(e): return e[1])
	Adventure._people_cache.clear()
	var after: Array = towns.slice(0, 40).map(func(e): return Adventure.town_people(st, e[0]))
	check(before == after, "the same seed gives the same peoples")

# ================================================================ buildings

func _all_blocks(st: Dictionary, t: Vector2i) -> Array:
	var out: Array = []
	for rel in RELS:
		out.append_array(Adventure.town_blocks(st, t, rel))
	return out

func _blocks(st: Dictionary, towns: Array) -> void:
	print("== buildings by people")
	var dwarf := _of(towns, "dwarf")
	var elf := _of(towns, "elf")
	var north := _of(towns, "northfolk")
	var human := _of(towns, "human")
	check(dwarf.all(func(t): return not "magic" in _all_blocks(st, t) and not "stable" in _all_blocks(st, t)), "dwarf holds have no curio shop and no stable")
	check(dwarf.filter(func(t): return Adventure.town_size(st, t) != "village").all(func(t): return Adventure.town_has(st, t, "runesmith")), "every dwarf hold (not a village) has a runesmith")
	check(dwarf.all(func(t): return Adventure.town_has(st, t, "smithy")), "every dwarf hold has a smithy, villages too")
	check(elf.all(func(t): return not "smithy" in _all_blocks(st, t) and Adventure.town_has(st, t, "grove")), "elven groves: no smithy, always a healers' grove")
	check(elf.filter(func(t): return Adventure.town_size(st, t) != "village").all(func(t): return Adventure.town_has(st, t, "bowyer")), "every elven town (not a village) has a bowyer")
	var nc := north.filter(func(t): return Adventure.town_has(st, t, "magic")).size()
	check(north.size() < 3 or nc < north.size(), "curio shops are rare among the northfolk (%d of %d)" % [nc, north.size()])
	var hb := human.filter(func(t): return Adventure.town_size(st, t) == "town")
	check(hb.all(func(t): return Adventure.town_has(st, t, "magic") and Adventure.town_has(st, t, "smithy") and Adventure.town_has(st, t, "stable")), "human towns keep today's buildings")
	# Market quarters: one block per city chunk run by another people.
	var cities := towns.filter(func(e): return Adventure.town_size(st, e[0]) == "city").map(func(e): return e[0])
	var quarters_ok := true
	var seen := {}
	for t in cities:
		for rel in RELS:
			var q: Array = Adventure.town_blocks(st, t, rel).filter(func(b): return "@" in str(b))
			if q.size() != 1 or Adventure.block_people_of(str(q[0])) == Adventure.town_people(st, t):
				quarters_ok = false
			elif q.size() == 1:
				seen[q[0]] = true
	check(not cities.is_empty() and quarters_ok, "every city chunk has one market-quarter shop of another people (%s)" % str(seen.keys()))

# ================================================================ layouts

## The four chunks of town t, put together: {"cells", "ground", "sites" (town-local rects), "npcs" ([role, cell]), "props", "objects"}.
func _town(st: Dictionary, t: Vector2i) -> Dictionary:
	var cells := PackedByteArray()
	cells.resize(4 * C * C)
	var ground := PackedByteArray()
	ground.resize(4 * C * C)
	var sites: Array = []
	var npcs: Array = []
	var props: Array = []
	for rel in RELS:
		var ch := MapStream.chunk(st, t.x + rel.x, t.y + rel.y)
		for y in C:
			for x in C:
				cells[(rel.y * C + y) * 2 * C + rel.x * C + x] = ch.cells[y * C + x]
				ground[(rel.y * C + y) * 2 * C + rel.x * C + x] = ch.ground[y * C + x]
		for s in ch.sites:
			var q: Dictionary = s.duplicate()
			q.rect = Rect2i(Rect2i(s.rect).position + rel * C, Rect2i(s.rect).size)
			q.chunk_ok = Rect2i(0, 0, C, C).encloses(Rect2i(s.rect))
			sites.append(q)
		for o in ch.objects:
			if str(o.get("k", "")) in ["npc", "board"]:
				npcs.append([str(o.get("role", "")), Vector2i(int(o.x), int(o.y)) + rel * C])
		for p in ch.props:
			var np: Dictionary = p.duplicate()
			np.x = int(p.x) + rel.x * C
			np.y = int(p.y) + rel.y * C
			props.append(np)
	return {"cells": cells, "ground": ground, "sites": sites, "npcs": npcs, "props": props}

## Squares reachable from the town's gates (the middle of every outer chunk edge).
func _reach(tw: Dictionary) -> Dictionary:
	var W := 2 * C
	var seen := {}
	var q: Array = []
	for g in TownLayouts.gate_cells():
		if tw.cells[g.y * W + g.x] != EngineBase.WALL:
			seen[g] = true
			q.append(g)
	var k := 0
	while k < q.size():
		var c: Vector2i = q[k]
		k += 1
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nb: Vector2i = c + d
			if nb.x >= 0 and nb.y >= 0 and nb.x < W and nb.y < W and not seen.has(nb) and tw.cells[nb.y * W + nb.x] in [EngineBase.FLOOR, EngineBase.DIFFICULT]:
				seen[nb] = true
				q.append(nb)
	return seen

func _layouts(st: Dictionary, towns: Array) -> void:
	print("== layouts")
	var W := 2 * C
	var picks := {}
	for e in towns:
		var key: String = e[1] + ":" + Adventure.town_size(st, e[0])
		if not picks.has(key):
			picks[key] = e[0]
	for key in picks:
		var t: Vector2i = picks[key]
		var people: String = key.split(":")[0]
		var tw := _town(st, t)
		var seen := _reach(tw)
		var gates_open := TownLayouts.gate_cells().all(func(g): return tw.cells[g.y * W + g.x] != EngineBase.WALL)
		check(gates_open, "%s: a way in at the middle of every outer chunk edge" % key)
		var in_chunk: bool = tw.sites.all(func(s): return s.chunk_ok)
		check(in_chunk, "%s: every shop, inn and grove stands inside one chunk" % key)
		var unreached: Array = []
		for s in tw.sites:
			var r: Rect2i = s.rect
			var ok := false
			for y in range(r.position.y + 1, r.end.y - 1):
				for x in range(r.position.x + 1, r.end.x - 1):
					if seen.has(Vector2i(x, y)):
						ok = true
			if not ok:
				unreached.append(str(s.name))
		check(unreached.is_empty() and not tw.sites.is_empty(), "%s: every one of its %d sites can be walked into from the gates %s" % [key, tw.sites.size(), str(unreached)])
		var roles: Array = tw.npcs.map(func(n): return n[0])
		var want := ["board", "leader", "innkeeper", "merchant", "farmer"] + (["healer"] if people in ["elf", "dragonborn"] else []) \
			+ (["pitmaster"] if people == "orc" else []) + (["trainer"] if people == "gnome" else [])
		check(want.all(func(r): return r in roles), "%s: townsfolk %s" % [key, str(roles)])
		var lost: Array = []
		for n in tw.npcs:
			var ok := false
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
				if seen.has(n[1] + d):
					ok = true
			if not ok:
				lost.append(n[0])
		check(lost.is_empty(), "%s: everyone can be walked up to %s" % [key, str(lost)])
		check(tw.sites.all(func(s): return str(s.get("people", "")) != ""), "%s: every site knows its people" % key)
		var walls := 0
		for i in W * W:
			if tw.cells[i] == EngineBase.WALL:
				walls += 1
		var trees: int = tw.props.filter(func(p): return str(p.k) == "tree").size()
		match people:
			"northfolk":
				var pal := 0
				for i in W:
					if tw.cells[i] == EngineBase.WALL and tw.ground[i] == MapGenerator.G_DIRT:
						pal += 1
				check(pal >= 30, "%s: a log palisade along the north edge (%d)" % [key, pal])
				check(tw.ground.count(TownLayouts.SNOW) > 400, "%s: snow underfoot" % key)
				check(tw.sites.any(func(s): return str(s.kind) == "inn" and "Mead Hall" in str(s.name)), "%s: a mead hall" % key)
			"dwarf":
				check(float(walls) / (W * W) > 0.3, "%s: a hold cut into rock (%.0f%% rock)" % [key, 100.0 * walls / (W * W)])
				check(tw.props.any(func(p): return str(p.k) == "torch"), "%s: torches on the walls" % key)
			"elf":
				check(trees >= 40, "%s: old trees everywhere (%d)" % [key, trees])
				check(tw.props.any(func(p): return str(p.k) == "stairs"), "%s: a tree platform with stairs" % key)
				check(TownLayouts.plan(st, t, {}).platforms.size() >= 1, "%s: platforms recorded with a height" % key)
			"halfling":
				check(tw.props.filter(func(p): return str(p.k) == "plant").size() >= 10, "%s: vegetable gardens" % key)
				check(TownLayouts.plan(st, t, {}).has("pond") and tw.cells.count(EngineBase.WATER) >= 9, "%s: a millpond by the mill" % key)
				var hedge := 0
				for i in W:
					if tw.cells[i] == EngineBase.WALL and tw.ground[i] == MapGenerator.G_GRASS:
						hedge += 1
				check(hedge >= 30, "%s: a hedgerow along the north edge (%d)" % [key, hedge])
			"gnome":
				check(tw.ground.count(MapGenerator.G_COBBLE) >= 40, "%s: one winding cobbled street (%d squares)" % [key, tw.ground.count(MapGenerator.G_COBBLE)])
				check(tw.props.any(func(p): return str(p.k) == "pillar") and tw.props.any(func(p): return str(p.k) == "lamp"), "%s: chimneys and street lamps" % key)
				check(tw.sites.any(func(s): return str(s.kind) == "tinker"), "%s: a tinker's shop" % key)
			"orc":
				check(tw.props.any(func(p): return str(p.k) == "ring"), "%s: a fighting pit" % key)
				check(tw.props.filter(func(p): return str(p.k) == "trophy").size() >= 8, "%s: trophies on the palisade" % key)
				var pit: Rect2i = TownLayouts.plan(st, t, {}).get("pit", Rect2i())
				var sand := 0
				for y in range(pit.position.y, pit.end.y):
					for x in range(pit.position.x, pit.end.x):
						if tw.ground[y * W + x] == MapGenerator.G_SAND and tw.cells[y * W + x] == EngineBase.FLOOR:
							sand += 1
				check(pit.size.x >= 6 and sand == pit.size.x * pit.size.y, "%s: the pit is open sand (%d squares)" % [key, sand])
				check(seen.has(pit.get_center()), "%s: the pit can be walked into" % key)
			"dragonborn":
				var clan := Adventure.clan_colour(st, t)
				check(tw.props.filter(func(p): return str(p.k) == "banner" and str(p.get("color", "")) == str(clan.hex)).size() >= 4, "%s: banners in the clan's colour (%s)" % [key, str(clan.name)])
				check(tw.sites.any(func(s): return str(s.kind) == "ancestors"), "%s: a hall of the ancestors" % key)
				check(tw.cells[1 * W + 1] == EngineBase.WALL and tw.cells[(W - 2) * W + W - 2] == EngineBase.WALL, "%s: towers at the corners" % key)
			"tiefling":
				check(tw.props.filter(func(p): return str(p.k) == "rubble").size() >= 8, "%s: rubble of the old city" % key)
				check(tw.props.filter(func(p): return str(p.k) == "lamp").size() >= 4, "%s: lamp-lit alleys" % key)
				check(tw.sites.any(func(s): return str(s.kind) == "night_market"), "%s: a night market" % key)
			"lizardfolk":
				check(tw.cells.count(EngineBase.WATER) > 250, "%s: built over the water (%d water squares)" % [key, tw.cells.count(EngineBase.WATER)])
				check(tw.ground.count(MapGenerator.G_PLANK) > 300, "%s: plank causeways and decks" % key)
				check(tw.props.any(func(p): return str(p.k) == "eggs"), "%s: a hatchery" % key)
				check(tw.sites.any(func(s): return str(s.kind) == "shaman") and not tw.sites.any(func(s): return str(s.kind) == "inn"), "%s: the shaman's hut, no inn" % key)
			"human":
				if key.ends_with("city"):
					var wl := 0
					for i in W:
						if tw.cells[i] == EngineBase.WALL and tw.ground[i] == MapGenerator.G_COBBLE:
							wl += 1
					check(wl >= 30, "%s: a city wall along the north edge (%d)" % [key, wl])
					check(tw.props.filter(func(p): return str(p.k) == "gatepost").size() >= 16, "%s: gateposts at the gates" % key)
		# The same town builds the same way.
		TownLayouts._plans.clear()
		var again := _town(st, t)
		check(again.cells == tw.cells and again.ground == tw.ground, "%s: built again, exactly the same" % key)
	var found6 := 0
	for p6 in ["halfling", "gnome", "orc", "dragonborn", "tiefling", "lizardfolk"]:
		if picks.keys().any(func(k): return str(k).begins_with(p6 + ":")):
			found6 += 1
	check(found6 >= 5, "the newer peoples' towns were found to check (%d of 6)" % found6)
	for need in ["human:city", "northfolk:town", "dwarf:town", "elf:town", "dwarf:city"]:
		check(picks.has(need) or (need.ends_with(":town") and picks.has(need.replace(":town", ":village"))), "a %s (or village) was found to check" % need.replace(":", " "))

# ================================================================ shops

## The first block of `kind` in town t: the town's own people's first, then a market quarter's.
func _block_of(st: Dictionary, t: Vector2i, kind: String) -> Array:
	for own in [true, false]:
		for rel in RELS:
			var bl := Adventure.town_blocks(st, t, rel)
			for i in bl.size():
				if Adventure.block_kind_of(str(bl[i])) == kind and (Adventure.block_people_of(str(bl[i])) == "") == own:
					return [rel, i, str(bl[i])]
	return []

## Town t's shop of `kind` as it opens, for a party of `races`.
func _shop(st: Dictionary, t: Vector2i, kind: String, races := [], extra := {}) -> Dictionary:
	var b := _block_of(st, t, kind)
	if b.is_empty():
		return {}
	var ck: Vector2i = t + b[0]
	var site := {"key": "%d,%d,%d" % [ck.x, ck.y, b[1]], "kind": kind, "shop": str(Adventure.SHOP_OF.get(kind, "")), "name": "Test shop",
		"town": Adventure.town_name(st, t), "rect": [0, 0, 10, 10]}
	var bp := Adventure.block_people_of(str(b[2]))
	if Adventure.peoples_on(st):
		site.people = bp if bp != "" else Adventure.town_people(st, t)
	var st2: Dictionary = st.duplicate()
	st2.sites = [site]
	st2.shops = {}
	st2.ox = 0
	st2.oy = 0
	var combs := {}
	for i in races.size():
		combs["pc%d" % i] = {"id": "pc%d" % i, "kind": "pc", "team": "party", "race": races[i]}
	var s := {"stream": st2, "combatants": combs}
	s.merge(extra, true)
	return Adventure.shop_for(s, {"pos": Vector2i(5, 5)}, true)

func _shops(st: Dictionary, towns: Array) -> void:
	print("== shops")
	var dwarf := _of(towns, "dwarf")
	var elf := _of(towns, "elf")
	var north := _of(towns, "northfolk")
	var human := _of(towns, "human")
	# Dwarven smiths: every heavy armour, plate and splint 10% cheaper; raw materials bought at 75%.
	var sm: Dictionary = _shop(st, dwarf[0], "smithy")
	check(["ring_mail", "chain_mail", "splint", "plate"].all(func(i): return i in sm.get("stock", [])), "a dwarven smithy stocks every heavy armour")
	check(Inventory.shop_price({"id": "plate"}, sm) == 135000 and Inventory.shop_price({"id": "chain_mail"}, sm) == 7500, "plate costs 1,350 gp there (90%), chain mail full price")
	check(Inventory.buy_rate({"id": "mat_iron"}, sm) == 75 and Inventory.buy_rate({"id": "longsword"}, sm) == 50, "it pays 75% for raw iron, half for a sword")
	var hsm := _shop(st, human[0], "smithy")
	check(Inventory.buy_rate({"id": "mat_iron"}, hsm) == 50 and Inventory.shop_price({"id": "plate"}, hsm) == 150000, "a human smith pays half for iron and asks full price for plate")
	# Runesmiths: only weapons, armour, shields and rings; now and then a rarity above the town's best.
	var ok_kinds := true
	var above := 0
	var n_rs := 0
	for t in dwarf:
		var rs := _shop(st, t, "runesmith")
		if rs.is_empty():
			continue
		n_rs += 1
		var top := Inventory.RARITIES.find(str(rs.magic_max))
		for id in rs.stock:
			var d := Data.item(str(id))
			if not str(d.get("type", "")) in ["weapon", "armor", "shield", "ring", "ammunition"]:
				ok_kinds = false
			if Inventory.RARITIES.find(str(d.get("rarity", ""))) > top:
				above += 1
	check(n_rs > 0 and ok_kinds, "runesmiths sell only magic weapons, armour, shields and rings (%d shops)" % n_rs)
	# (rarity_up 25%: with a handful of shops some will have one; checked across more rolls below)
	var rng := RandomNumberGenerator.new()
	var up := 0
	var tot := 0
	for i in 200:
		rng.seed = i
		var v := Inventory.vary_stock(Inventory.shop_stock("runesmith", "rare"), rng, "runesmith", "uncommon", false, {"rarity_up": 0.25})
		for id in v.stock:
			tot += 1
			if str(Data.item(str(id)).get("rarity", "")) == "rare":
				up += 1
	check(up > 0 and float(up) / tot < 0.6, "a runesmith rolls one rarity higher now and then (%d of %d items)" % [up, tot])
	# Elven bowyers and curio shops; northfolk outfitters and smiths.
	var bw := {}
	for t in elf:
		if bw.is_empty():
			bw = _shop(st, t, "bowyer")
	check(not bw.is_empty() and ["shortbow", "longbow", "arrows"].all(func(i): return i in bw.stock), "an elven bowyer sells bows and arrows")
	check(not bw.is_empty() and bw.stock.all(func(i): return str(i) in ["shortbow", "longbow", "arrows", "quiver", "mithral_armor"] or str(Data.item(str(i)).get("type", "")) == "ammunition"), "and nothing but bows, arrows, magic ammunition and the odd mithral shirt")
	var mith := 0
	for i in 300:
		rng.seed = 1000 + i
		var v := Inventory.vary_stock(Inventory.shop_stock("bowyer", "rare"), rng, "bowyer", "rare", false, TownPeoples.shop_mods("elf", "bowyer"))
		if "mithral_armor" in v.stock:
			mith += 1
	check(mith > 20 and mith < 80, "mithral armour (the elven chain of this game) at about 15%% of bowyers (%d of 300)" % mith)
	var wond := func(mods: Dictionary) -> float:
		var w := 0
		var all_n := 0
		for i in 200:
			rng.seed = 2000 + i
			var v := Inventory.vary_stock(Inventory.shop_stock("magic", "rare"), rng, "magic", "rare", false, mods)
			for id in v.stock:
				all_n += 1
				if str(Data.item(str(id)).get("type", "")) in ["wondrous", "wand"]:
					w += 1
		return float(w) / maxf(1, all_n)
	var we: float = wond.call(TownPeoples.shop_mods("elf", "magic"))
	var wh: float = wond.call({})
	check(we > wh + 0.05, "elven curio shops lean to wondrous items and wands (%.0f%% against %.0f%%)" % [we * 100, wh * 100])
	var sc := func(bias: Dictionary) -> float:
		var hit := 0
		var all_n := 0
		for i in 120:
			rng.seed = 3000 + i
			var sl := Inventory.roll_scrolls(rng, "rare", 10, -1, false, bias)
			for sid in sl:
				var sp := Data.spell(str(sid))
				all_n += 1
				if "druid" in sp.get("classes", []) or "ranger" in sp.get("classes", []) or str(sp.get("school", "")) in ["enchantment", "divination"]:
					hit += 1
		return float(hit) / maxf(1, all_n)
	var se: float = sc.call(TownPeoples.info("elf").scroll_bias)
	var sh: float = sc.call({})
	check(se > sh + 0.08, "elven scroll lists lean to druid, ranger, enchantment and divination (%.0f%% against %.0f%%)" % [se * 100, sh * 100])
	if not north.is_empty():
		var gs := _shop(st, north[0], "shop")
		check(["blanket", "climbers_kit", "tent", "hunting_trap"].all(func(i): return i in gs.stock), "a northfolk general store always has cold-weather gear")
		var ns := {}
		for t in north:
			ns = _shop(st, t, "smithy")
			if not ns.is_empty():
				break
		check(not ns.is_empty() and ["handaxe", "battleaxe", "greataxe", "spear", "javelin"].all(func(i): return i in ns.stock), "a northfolk smith always has axes and spears")
	# Human shops open exactly as they did before peoples.
	var old: Dictionary = st.duplicate()
	old.gen = 4
	var same := true
	for t in human.slice(0, 6):
		for k in ["shop", "smithy", "magic"]:
			var a := _shop(st, t, k)
			var b := _shop(old, t, k)
			if a.get("stock", []) != b.get("stock", []) or a.get("scrolls", {}) != b.get("scrolls", {}):
				same = false
	check(same, "human towns' shops stock what they always did")
	# A market-quarter shop runs by its own people's rules.
	var q_ok := false
	for e in towns:
		if Adventure.town_size(st, e[0]) != "city":
			continue
		for rel in RELS:
			for b in Adventure.town_blocks(st, e[0], rel):
				if str(b) == "bowyer@elf":
					var qs := _shop(st, e[0], "bowyer")
					q_ok = str(qs.get("people", "")) == "elf" and "longbow" in qs.get("stock", [])
	check(q_ok or not towns.any(func(e): return _all_blocks(st, e[0]).has("bowyer@elf")), "an elven bowyer in a city's market quarter is elven")

# ================================================================ kinship

func _kin(st: Dictionary, towns: Array) -> void:
	print("== kinship")
	var dwarf := _of(towns, "dwarf")
	var plain := _shop(st, dwarf[0], "smithy", ["human"])
	var kin := _shop(st, dwarf[0], "smithy", ["human", "dwarf"])
	check(int(plain.get("adj", 0)) == 0 and int(kin.get("adj", 0)) == -10, "a dwarf in the party: 10% off in a dwarf hold")
	check(Inventory.shop_price({"id": "chain_mail"}, kin) == 6750 and Inventory.shop_price({"id": "chain_mail"}, plain) == 7500, "chain mail 67.5 gp for kin, 75 gp for others")
	var elf := _of(towns, "elf")
	if not elf.is_empty():
		var b := _block_of(st, elf[0], "shop")
		if not b.is_empty():
			check(int(_shop(st, elf[0], "shop", ["half_elf"]).get("adj", 0)) == -10, "half-elves count as kin of the elves")
	check(Adventure.race_of({"summary": "Hill Dwarf Fighter 3"}) == "dwarf", "an old character's race is read from its summary (dwarf)")
	check(Adventure.race_of({"summary": "Half-Elf Bard 2"}) == "half_elf", "and a half-elf is a half-elf")
	check(Adventure.race_of({"race": "elf", "summary": "Human Wizard 1"}) == "elf", "a character's own race comes first")
	# Outsiders pay more where a people has the rule, until the party finishes a quest there.
	var rules: Array = TownPeoples.info("dwarf").rules
	rules.append("outsiders")
	var st2: Dictionary = st.duplicate()
	st2.erase("friends")
	var out := _shop(st2, dwarf[0], "smithy", ["human"])
	check(int(out.get("adj", 0)) == 10, "outsiders pay 10% more where the people says so")
	Adventure.befriend(st2, dwarf[0])
	var after := _shop(st2, dwarf[0], "smithy", ["human"])
	check(int(after.get("adj", 0)) == 0, "until the party has done the town a service")
	rules.erase("outsiders")
	# Kin hear one more rumour.
	check(Lairs.rumour(st, dwarf[0], 3).count("\n\n") >= Lairs.rumour(st, dwarf[0], 2).count("\n\n"), "kin hear as many rumours or more")

# ================================================================ rules, through a game

func _rules(towns: Array) -> void:
	print("== rules")
	Session.start_offline("DM", 20, 12)
	Session.add_character(CharacterStore.premades()[0], 1)
	var m := MapGenerator.generate({"terrain": "forest", "seed": seed_n, "w": 60, "h": 40, "adventure": true, "include_monsters": false,
		"obstacles": 0.0, "cover": 0.0, "difficult": 0.0, "water": 0.0, "pits": 0.0, "interactables": 0.0, "light": "bright", "endless_max": 160})
	Session.request({"type": "dm_load_map", "map": m})
	Session.state.stream.on = false
	for c in Session.engine.all_combatants().duplicate():
		if c.kind == "monster":
			Session.state.combatants.erase(c.id)
	if Session.state.in_combat:
		Session.engine.end_combat()
	var st: Dictionary = Session.state.stream
	var pc: Dictionary = Session.engine.all_combatants().filter(func(c): return c.kind == "pc")[0]
	check(str(pc.get("race", "")) != "", "a character in the game carries its race (%s)" % str(pc.get("race", "")))
	# The mead hall: a long rest there takes off two levels of exhaustion.
	var wp: Vector2i = pc.pos + Vector2i(int(st.ox), int(st.oy))
	var keep_sites: Array = st.get("sites", []).duplicate()
	st.sites = [{"key": "zz,0,1", "kind": "inn", "shop": "", "name": "Test Mead Hall", "town": "", "people": "northfolk",
		"rect": [wp.x - 3, wp.y - 3, 7, 7]}]
	check(Adventure.at_mead_hall(Session.state, pc), "standing in a northfolk inn is resting in a mead hall")
	for i in 3:
		Session.engine.add_effect(pc, {"name": "Exhaustion", "src": pc.id, "rounds": 99999, "tick_cid": "none", "mods": {"exhaustion": 1}, "exhaustion": true})
	Session.request({"type": "adv_rest", "cid": pc.id, "long": true})
	check(Session.engine.exhaustion(pc) == 1, "a long rest in the mead hall takes off two levels of exhaustion (3 -> %d)" % Session.engine.exhaustion(pc))
	st.sites[0].people = "human"
	for i in 2:
		Session.engine.add_effect(pc, {"name": "Exhaustion", "src": pc.id, "rounds": 99999, "tick_cid": "none", "mods": {"exhaustion": 1}, "exhaustion": true})
	Session.request({"type": "adv_rest", "cid": pc.id, "long": true})
	check(Session.engine.exhaustion(pc) == 2, "in a human inn just the one (3 -> %d)" % Session.engine.exhaustion(pc))
	pc.effects = pc.effects.filter(func(e): return float(e.get("mods", {}).get("exhaustion", 0)) <= 0)
	st.sites = keep_sites
	# The healers' grove: Lesser Restoration for 40 gp, only when there's something to mend.
	var elf_t := Vector2i(999, 999)
	for t in Adventure.towns_in(st, Vector2i(-18, -18), Vector2i(18, 18)):
		if Adventure.town_people(st, t) == "elf":
			elf_t = t
			break
	check(elf_t.x != 999, "the game's world has an elven town")
	var healer := Quests.town_npc(st, elf_t, "healer")
	healer.k = "npc"
	check(str(healer.title) in ["Healer", "Grove-keeper"], "an elven healer (%s %s)" % [str(healer.title), str(healer.name)])
	check(Quests.services_of(Session.state, healer).size() == 2, "who offers Lesser Restoration and Remove Curse")
	check(Quests.service_problem(Session.engine, healer, pc, "lesser_restoration") != "", "nothing to mend: no service")
	pc.effects.append({"eid": "zzpois", "name": "Poisoned", "cond": "poisoned"})
	pc.coins = {"pp": 0, "gp": 100, "ep": 0, "sp": 0, "cp": 0}
	check(Quests.service_problem(Session.engine, healer, pc, "lesser_restoration") == "", "poisoned: the healer can help")
	check(Quests.do_service(Session.engine, healer, pc, "lesser_restoration") == "", "Lesser Restoration cast")
	check(not pc.effects.any(func(e): return str(e.get("cond", "")) == "poisoned"), "the poison is gone")
	check(Inventory.wealth_cp(Inventory.coins(pc)) == 6000, "for 40 gp (%d cp left)" % Inventory.wealth_cp(Inventory.coins(pc)))
	check(Quests.service_problem(Session.engine, healer, pc, "remove_curse") != "", "no curse: Remove Curse refused")
	pc.effects.append({"eid": "zzhex", "name": "Hex", "spell": "hex", "tag": "hex"})
	pc.coins = {"pp": 0, "gp": 50, "ep": 0, "sp": 0, "cp": 0}
	check("90 gp" in Quests.service_problem(Session.engine, healer, pc, "remove_curse"), "Remove Curse costs 90 gp")
	pc.coins.gp = 95
	check(Quests.do_service(Session.engine, healer, pc, "remove_curse") == "" and not pc.effects.any(func(e): return str(e.get("tag", "")) == "hex"), "and lifts the hex")
	var human_healer := Quests.town_npc(st, Adventure.first_town(st), "leader")
	check(Quests.services_of(Session.state, human_healer).is_empty(), "a human mayor sells no spells")
	# Through the session, from a player: walking up first.
	pc.effects.append({"eid": "zzpois2", "name": "Poisoned", "cond": "poisoned"})
	pc.coins.gp = 100
	healer.x = pc.pos.x + 1
	healer.y = pc.pos.y
	healer.id = "o_zz_healer"
	MapObjects.list(Session.state).append(healer)
	Session.request({"type": "npc_service", "cid": pc.id, "npc": str(healer.nid), "service": "lesser_restoration"})
	check(not pc.effects.any(func(e): return str(e.get("cond", "")) == "poisoned"), "asking through the game works (Session npc_service)")
	MapObjects.list(Session.state).erase(healer)
	# Third bounty in human towns; titles by people.
	var board_h := {"nid": "t%d,%d:board" % [Adventure.first_town(st).x, Adventure.first_town(st).y], "role": "board"}
	check(Quests.board_size(Session.state, board_h) == 3, "a human town's board posts three bounties")
	var dw := Vector2i(999, 999)
	var nf := Vector2i(999, 999)
	for t in Adventure.towns_in(st, Vector2i(-18, -18), Vector2i(18, 18)):
		var pp := Adventure.town_people(st, t)
		if pp == "dwarf" and dw.x == 999:
			dw = t
		if pp == "northfolk" and nf.x == 999:
			nf = t
	if dw.x != 999:
		check(Quests.board_size(Session.state, {"nid": "t%d,%d:board" % [dw.x, dw.y], "role": "board"}) == 2, "a dwarf hold's board posts two")
		check(str(Quests.town_npc(st, dw, "leader").title) in ["Thane", "Hold-lord", "Forge-thane"], "a dwarf hold is led by a thane (%s)" % str(Quests.town_npc(st, dw, "leader").title))
	if nf.x != 999:
		check(str(Quests.town_npc(st, nf, "innkeeper").title) == "Mead-hall keeper", "a northfolk steading's innkeeper keeps the mead hall")
		check(str(Quests.town_npc(st, nf, "leader").title) in ["Jarl", "Chieftain", "Hersir"], "and a jarl leads it")
	# Finishing a quest makes the town a friend.
	var q := {"id": "zzq", "giver": "t%d,%d:farmer" % [dw.x, dw.y], "status": "ready", "goal": "manual"}
	Quests.complete(Session.engine, q)
	check(Adventure.town_friend(st, dw), "a quest done for a town makes it a friend")

# ================================================================ older saves

func _old_saves(st: Dictionary, towns: Array) -> void:
	print("== older saves")
	var old: Dictionary = st.duplicate(true)
	old.gen = 4
	Adventure._people_cache.clear()
	check(not Adventure.peoples_on(old), "a generation-4 save has no peoples")
	var all_style := true
	var no_new := true
	for e in towns.slice(0, 60):
		if Adventure.town_people(old, e[0]) != "human":
			all_style = false
		for b in _all_blocks(old, e[0]):
			if str(b) in ["runesmith", "bowyer", "grove"] or "@" in str(b):
				no_new = false
	check(all_style, "its towns are all in the Style setting's look")
	check(no_new, "with the buildings they always had")
	var t: Vector2i = towns[0][0]
	var ch := MapStream.chunk(old, t.x, t.y)
	check(ch.sites.all(func(s): return not s.has("people")), "and its sites carry no people")
	# A generation-5 save keeps its four peoples: none of the newer ones, in towns or market quarters.
	var g5: Dictionary = st.duplicate(true)
	g5.gen = 5
	Adventure._people_cache.clear()
	var four := true
	var quarters := true
	for e in towns:
		if not Adventure.town_people(g5, e[0]) in ["human", "northfolk", "dwarf", "elf"]:
			four = false
		for b in _all_blocks(g5, e[0]):
			if Adventure.block_people_of(str(b)) not in ["", "human", "northfolk", "dwarf", "elf"]:
				quarters = false
	Adventure._people_cache.clear()
	check(four, "a generation-5 save's towns are human, northfolk, dwarf or elf")
	check(quarters, "and so are its market quarters")

# ================================================================ generation 6: six more peoples

func _peoples6(st: Dictionary, towns: Array) -> void:
	print("== six more peoples")
	var by := {}
	for p in ["halfling", "gnome", "orc", "dragonborn", "tiefling", "lizardfolk"]:
		by[p] = _of(towns, p)
		check(not by[p].is_empty(), "%s towns exist (%d)" % [p, by[p].size()])
	check(towns.filter(func(e): return Adventure.town_size(st, e[0]) == "city").all(func(e): return e[1] in ["human", "northfolk", "dwarf"]), "the newer peoples build no cities")
	# Swamps are lizardfolk country, badlands and graveyards orc and tiefling country.
	var swamp := towns.filter(func(e): return Adventure.town_size(st, e[0]) != "city" and Adventure.biome_at(st, Adventure._town_centre(st, e[0])) == "swamp")
	var lz := swamp.filter(func(e): return e[1] == "lizardfolk").size()
	var most := 0
	for p in TownPeoples.ids():
		if p != "lizardfolk":
			most = maxi(most, swamp.filter(func(e): return e[1] == p).size())
	check(swamp.size() < 4 or lz >= most, "lizardfolk build more swamp towns than anyone (%d of %d; the next people %d)" % [lz, swamp.size(), most])
	var rough := towns.filter(func(e): return Adventure.town_size(st, e[0]) != "city" and Adventure.biome_at(st, Adventure._town_centre(st, e[0])) in ["badlands", "graveyard"])
	var ot := rough.filter(func(e): return e[1] in ["orc", "tiefling"]).size()
	check(rough.size() < 4 or float(ot) / rough.size() > 0.3, "orcs and tieflings build many badland and graveyard towns (%d of %d)" % [ot, rough.size()])
	# Their buildings.
	var all_have := func(list: Array, kind: String) -> bool:
		return list.all(func(t): return Adventure.town_has(st, t, kind))
	check(all_have.call(by.halfling, "mill"), "every halfling village has a mill")
	check(all_have.call(by.gnome, "tinker"), "every gnome warren has a tinker's shop")
	check(all_have.call(by.orc, "pit") and by.orc.all(func(t): return not Adventure.town_has(st, t, "magic")), "every orc stronghold: a pit, no curio shop")
	check(all_have.call(by.orc.filter(func(t): return Adventure.town_size(st, t) != "village"), "trophy"), "a trophy trader in every orc town (not a village)")
	check(all_have.call(by.dragonborn, "ancestors"), "every dragonborn citadel has a hall of the ancestors")
	check(all_have.call(by.tiefling, "night_market"), "every tiefling enclave has a night market")
	check(by.lizardfolk.all(func(t): return Adventure.town_has(st, t, "shaman") and Adventure.town_has(st, t, "trader") \
		and not Adventure.town_has(st, t, "inn") and not Adventure.town_has(st, t, "smithy") and not Adventure.town_has(st, t, "magic") and not Adventure.town_has(st, t, "shop")),
		"lizardfolk: the shaman's hut and a trader; no inn, smithy, curio shop or general store")
	check(by.halfling.all(func(t): return Adventure.town_magic_max(st, t) in ["common", "uncommon"]), "halfling towns sell nothing above uncommon")
	# Market quarters of the newer peoples in human cities.
	var q6 := {}
	for e in towns:
		if Adventure.town_size(st, e[0]) == "city":
			for b in _all_blocks(st, e[0]):
				if Adventure.block_people_of(str(b)) in ["halfling", "gnome", "orc", "dragonborn", "tiefling", "lizardfolk"]:
					q6[str(b)] = true
	check(q6.size() >= 2, "the newer peoples run market-quarter shops in the cities (%s)" % str(q6.keys()))
	# Shops.
	if not by.halfling.is_empty():
		var hs := _shop(st, by.halfling[0], "shop")
		var hp := _shop(st, Adventure.first_town(st), "shop")
		check(Inventory.shop_price({"id": "rope_hempen"}, hs) == 80 and Inventory.shop_price({"id": "rope_hempen"}, hp) == 100, "halfling rope 80 cp, a human store's 100 cp")
		check(Inventory.shop_price({"id": "rations"}, hs) < Inventory.shop_price({"id": "rations"}, hp), "and rations cheaper too")
		check(Inventory.shop_price({"id": "lute"}, hs) == Inventory.shop_price({"id": "lute"}, hp), "but not a lute")
		var ha := _shop(st, by.halfling[0], "apothecary")
		if not ha.is_empty():
			var gq := int(ha.get("qty", {}).get("potion_greater_healing", 0))
			check("potion_greater_healing" in ha.stock and gq >= 2, "a halfling apothecary keeps potions of greater healing in hand (%d)" % gq)
	if not by.gnome.is_empty():
		var ts := _shop(st, by.gnome[0], "tinker")
		var st_ids: Array = ts.get("stock", [])
		check(st_ids.filter(func(i): return str(Data.item(i).get("cat", "")) == "tool").size() >= 8 and "alchemists_fire" in st_ids or "caltrops" in st_ids, "a gnome tinker sells tools and gadgets (%d goods)" % st_ids.size())
		check(st_ids.all(func(i): return str(Data.item(i).get("tool", "")) != "instrument"), "but no instruments")
	var orc_t: Array = by.orc.filter(func(t): return Adventure.town_has(st, t, "smithy") and Adventure.town_has(st, t, "trophy"))
	check(by.orc.size() < 3 or not orc_t.is_empty(), "an orc town with a smithy and a trophy trader was found to check")
	if not orc_t.is_empty():
		by.orc = orc_t
		var os := _shop(st, by.orc[0], "smithy", ["human"])
		var sids: Array = os.get("stock", [])
		check(["greataxe", "shield", "javelin", "spear"].all(func(i): return i in sids), "an orc smith always has greataxes, shields, javelins and spears")
		var martial: Array = Data.items.values().filter(func(d): return str(d.get("kind", "")) == "weapon" and str(d.get("category", "")) == "martial")
		var mh := martial.filter(func(d): return str(d.id) in sids).size()
		check(float(mh) / martial.size() > 0.7, "and most martial weapons (%d of %d)" % [mh, martial.size()])
		check(int(os.get("adj", 0)) == 10, "an outsider pays 10% more in an orc stronghold")
		check(int(_shop(st, by.orc[0], "smithy", ["half_orc"]).get("adj", 0)) == -10, "a half-orc is kin there: 10% off")
		var tr := _shop(st, by.orc[0], "trophy")
		var venom := {"id": "harvested_venom", "price": 20000, "venom": {"dc": 11}}
		check(Inventory.buy_rate(venom, tr) == 125 and Inventory.buy_rate({"id": "longsword"}, tr) == 50, "the trophy trader pays 125% for harvested venom, half for a sword")
	var dbm: Array = by.dragonborn.filter(func(t): return Adventure.town_has(st, t, "magic"))
	if not dbm.is_empty():
		check(dbm.all(func(t): return "potion_resistance" in _shop(st, t, "magic").get("stock", [])), "a dragonborn curio shop always has a potion of resistance (%d shops)" % dbm.size())
		# Their scrolls lean to evocation (counted over every dragonborn curio shop: one shop's 4 to 10 is too few).
		var evo := 0
		var all_sc := 0
		for t in dbm:
			var sc: Dictionary = _shop(st, t, "magic").get("scrolls", {})
			all_sc += sc.size()
			evo += sc.keys().filter(func(sid): return str(Data.spell(sid).get("school", "")) == "evocation").size()
		check(all_sc < 12 or float(evo) / all_sc >= 0.25, "and their scrolls lean to evocation (%d of %d)" % [evo, all_sc])
	if not by.tiefling.is_empty():
		var t: Vector2i = by.tiefling[0]
		var day := _shop(st, t, "night_market", [], {"clock": 0})
		check(day.is_empty(), "the night market is shut by day (08:00)")
		var night_clock := 12 * GameCalendar.HOUR + 1   # 20:00 on day 1 (the clock starts at 08:00)
		var ns := _shop(st, t, "night_market", [], {"clock": night_clock})
		check(not ns.is_empty() and int(ns.get("markup", 100)) == 125, "open at 20:00, at 125% prices")
		check(["serpent_venom", "wyvern_poison", "crawler_mucus"].all(func(i): return i in ns.get("stock", [])), "with the DMG's poisons")
		var mm := Adventure.town_magic_max(st, t)
		check(str(ns.get("magic_max", "")) == Inventory.RARITIES[mini(Inventory.RARITIES.find(mm) + 1, 4)], "and magic one rarity above the town's best (%s over %s)" % [str(ns.get("magic_max", "")), mm])
		var later := _shop(st, t, "night_market", [], {"clock": night_clock + 3 * GameCalendar.DAY})
		var next_night := _shop(st, t, "night_market", [], {"clock": night_clock + GameCalendar.DAY})
		check(int(later.get("period", -1)) == int(ns.get("period", -1)) + 1 and int(next_night.get("period", -1)) == int(ns.get("period", -1)), "new goods every 3 days, the same the next night")
		var ac := 0
		for sid in ["poison_basic", "serpent_venom", "wyvern_poison"]:
			for e in towns.slice(0, 40):
				if sid in _shop(st, e[0], "apothecary").get("stock", []) and sid != "poison_basic":
					ac += 1
		check(ac == 0, "no apothecary sells the DMG poisons")
		check(int(_shop(st, t, "shop", ["human"]).get("adj", 0)) == 10, "outsiders pay 10% more among the tieflings")
	if not by.lizardfolk.is_empty():
		var ls := _shop(st, by.lizardfolk[0], "trader")
		check("antitoxin" in ls.get("stock", []) or "net" in ls.get("stock", []), "a lizardfolk trader sells swamp gear")
		check(Inventory.buy_rate({"id": "mat_hide"}, ls) == 75 and Inventory.buy_rate({"id": "mat_herbs"}, ls) == 75 and Inventory.buy_rate({"id": "mat_iron"}, ls) == 50, "and pays 75% for hides and herbs")

func _rules6(towns: Array) -> void:
	print("== rules of the newer peoples")
	var st: Dictionary = Session.state.stream
	var pc: Dictionary = Session.engine.all_combatants().filter(func(c): return c.kind == "pc")[0]
	var find := func(people: String) -> Vector2i:
		for t in Adventure.towns_in(st, Vector2i(-18, -18), Vector2i(18, 18)):
			if Adventure.town_people(st, t) == people:
				return t
		return Vector2i(999, 999)
	var near := func(o: Dictionary) -> Dictionary:
		o.k = "npc"
		o.x = pc.pos.x + 1
		o.y = pc.pos.y
		o.id = "o_zz_" + str(o.role)
		MapObjects.list(Session.state).append(o)
		return o
	# The orc pit.
	var ot: Vector2i = find.call("orc")
	check(ot.x != 999, "the game's world has an orc stronghold")
	var opp1 := TownRules.pit_opponent(1)
	var opp5 := TownRules.pit_opponent(5)
	var opp20 := TownRules.pit_opponent(20)
	check(opp1.mid == "bandit" and opp5.mid == "orog" and opp20.mid == "gladiator" and float(opp20.hp_mult) > 1.0, "pit fighters fit the level (1: %s, 5: %s, 20: %s ×%.2f hp)" % [opp1.mid, opp5.mid, opp20.mid, float(opp20.hp_mult)])
	check(TownRules.stake_cap(1) == 10 and TownRules.stake_cap(7) == 70, "the stake is capped at 10 gp a level")
	var wp: Vector2i = pc.pos + Vector2i(int(st.ox), int(st.oy))
	var boss := Quests.town_npc(st, ot, "pitmaster")
	boss.pit = [wp.x + 2, wp.y - 4, 8, 8]
	near.call(boss)
	check(str(boss.title) in ["Pit boss", "Pitmaster"], "a pit boss runs it (%s)" % str(boss.title))
	pc.coins = {"pp": 0, "gp": 100, "ep": 0, "sp": 0, "cp": 0}
	var lvl := int(pc.get("level", 1))
	check(TownRules.bout_problem(Session.engine, boss, pc, TownRules.stake_cap(lvl) + 1) != "", "no stake over the cap")
	var xp0 := int(Session.sheets.get(pc.id, {}).get("xp", 0))
	Session.request({"type": "pit_bout", "cid": pc.id, "npc": str(boss.nid), "stake": 10})
	var b: Dictionary = Session.state.get("bout", {})
	check(not b.is_empty() and Session.state.in_combat and Session.state.order.size() == 2, "a bout starts: two in the fight")
	check(Inventory.wealth_cp(Inventory.coins(pc)) == 9000, "the stake is paid (10 gp)")
	var foe: Dictionary = Session.engine.C(str(b.get("foe", "")))
	check(not foe.is_empty() and foe.get("bout", false) and Session.engine.enemies_of(foe).size() == 1, "the pit fighter fights only the one who stepped in (%s)" % str(foe.get("name", "")))
	Session.engine.apply_damage(foe, [{"amount": 999, "type": "fire"}], pc, {})
	check(not foe.get("dead", false), "nobody dies in the pit, even to fire")
	Session._check_victory()
	check(Session.state.get("bout", {}).is_empty() and not Session.state.in_combat, "the bout is over")
	check(Inventory.wealth_cp(Inventory.coins(pc)) == 11000, "a win pays back double (110 gp now)")
	check(Session.engine.C(str(foe.id)).is_empty(), "the beaten fighter is carried out")
	check(int(Session.sheets.get(pc.id, {}).get("xp", 0)) == xp0, "no experience for a bout")
	check("tomorrow" in TownRules.bout_problem(Session.engine, boss, pc, 5), "one bout a day")
	# The next day: a loss.
	Session.engine.pass_time(GameCalendar.DAY)
	pc.hp = int(pc.max_hp)
	Session.request({"type": "pit_bout", "cid": pc.id, "npc": str(boss.nid), "stake": 5})
	b = Session.state.get("bout", {})
	foe = Session.engine.C(str(b.get("foe", "")))
	check(not b.is_empty(), "the next day, another bout")
	Session.engine.apply_damage(pc, [{"amount": int(pc.hp) + 5, "type": "slashing"}], foe, {"attack": true, "melee": true})
	check(not pc.get("dead", false) and int(pc.hp) <= 0, "the character drops, knocked out, not dying")
	Session._check_victory()
	check(int(pc.hp) == 1 and not Session.engine.has_cond(pc, "unconscious") and not Session.state.in_combat, "and comes round at 1 hit point")
	check(Inventory.wealth_cp(Inventory.coins(pc)) == 10500 and not Session.state.get("adv_over", false), "the stake is lost, and it's no game over")
	MapObjects.list(Session.state).erase(boss)
	pc.hp = int(pc.max_hp)
	# Gnome tool training.
	var gt: Vector2i = find.call("gnome")
	check(gt.x != 999, "the game's world has a gnome warren")
	var tinker := Quests.town_npc(st, gt, "trainer")
	near.call(tinker)
	var tool := "smiths_tools" if not "smiths_tools" in pc.get("tools", []) else "jewelers_tools"
	check(tool in TownRules.trainable(pc), "a master tinker can teach %s" % tool)
	GameCalendar.ensure(Session.state).events = false
	var day0 := GameCalendar.day(Session.state)
	pc.coins = {"pp": 0, "gp": 30, "ep": 0, "sp": 0, "cp": 0}
	Session.request({"type": "npc_train", "cid": pc.id, "npc": str(tinker.nid), "tool": tool})
	check(tool in pc.get("tools", []) and tool in Session.sheets[pc.id].get("tools", []), "ten days later the character knows %s (on the sheet too)" % tool)
	check(GameCalendar.day(Session.state) - day0 == 10, "ten days passed (%d)" % (GameCalendar.day(Session.state) - day0))
	check(Inventory.wealth_cp(Inventory.coins(pc)) == 500, "for 25 gp")
	check(not tool in TownRules.trainable(pc), "and it's no longer on offer")
	# A raid falling due cuts training short; the days done are kept.
	var tool2 := "masons_tools" if not "masons_tools" in pc.get("tools", []) else "potters_tools"
	pc.coins.gp = 30
	var cal: Dictionary = GameCalendar.ensure(Session.state)
	cal.events = true
	cal.next_raid = int(Session.state.clock) + 4 * GameCalendar.DAY + 100
	cal.next_boss = int(Session.state.clock) + 40 * GameCalendar.DAY
	cal.erase("raid")
	cal.erase("boss")
	var cut := GameCalendar.due_within(Session.state, 10 * GameCalendar.DAY)
	if cut >= 0:
		Session.request({"type": "npc_train", "cid": pc.id, "npc": str(tinker.nid), "tool": tool2})
		check(not tool2 in pc.get("tools", []) and TownRules.trained_days(pc, tool2) > 0 and TownRules.trained_days(pc, tool2) < 10, "a raid due cuts it short: %d days done, kept" % TownRules.trained_days(pc, tool2))
		check(TownRules.trained_days(Session.sheets[pc.id], tool2) == TownRules.trained_days(pc, tool2), "the days done are on the sheet")
	else:
		check(false, "a raid could be scheduled for the test")
	cal.events = false
	MapObjects.list(Session.state).erase(tinker)
	# The dragonborn ancestors' hall: a ward of the clan's element.
	var dt: Vector2i = find.call("dragonborn")
	if dt.x != 999:
		var keeper := Quests.town_npc(st, dt, "healer")
		keeper.k = "npc"
		var clan := Adventure.clan_colour(st, dt)
		var sv: Array = Quests.services_of(Session.state, keeper)
		check(sv.size() == 1, "a keeper of the ancestors sells one ward (%s clan)" % str(clan.name))
		pc.coins.gp = 100
		check(Quests.do_service(Session.engine, keeper, pc, str(sv[0].id)) == "", "cast: %s" % str(sv[0].name))
		var res: Array = Session.engine.mod_list(pc, "resist")
		var flat: Array = []
		for r in res:
			if r is Array:
				flat.append_array(r)
			else:
				flat.append(r)
		check(str(clan.dtype) in flat, "resistance to %s for the hour" % str(clan.dtype))
		check(Quests.service_problem(Session.engine, keeper, pc, str(sv[0].id)) != "", "and once is enough")
	else:
		check(false, "the game's world has a dragonborn citadel")
	# The lizardfolk shaman: the hut counts as an inn, and sells two services.
	var lt: Vector2i = find.call("lizardfolk")
	if lt.x != 999:
		var shaman := Quests.town_npc(st, lt, "innkeeper")
		check(str(shaman.title) == "Shaman" and Quests.services_of(Session.state, shaman).size() == 2, "a lizardfolk shaman keeps the hut and sells two services")
		var keep_sites: Array = st.get("sites", []).duplicate()
		wp = pc.pos + Vector2i(int(st.ox), int(st.oy))
		st.sites = [{"key": "zz,0,2", "kind": "shaman", "shop": "", "name": "Test hut", "town": "", "people": "lizardfolk", "rect": [wp.x - 3, wp.y - 3, 7, 7]}]
		check(Adventure.at_inn(Session.state, pc), "resting in the shaman's hut counts as resting at an inn")
		st.sites = keep_sites
		# (A green clan's keeper may already have warded them against poison above.)
		Session.engine.remove_effects_where(pc, func(e): return str(e.get("spell", "")) == "protection_from_poison")
		pc.effects.append({"eid": "zzpois3", "name": "Poisoned", "cond": "poisoned"})
		pc.coins.gp = 100
		check(Quests.do_service(Session.engine, shaman, pc, "protection_from_poison") == "" and not Session.engine.has_cond(pc, "poisoned"), "Protection from Poison ends the poison")
	# Halfling farmers have new work in half the time.
	var ht: Vector2i = find.call("halfling")
	if ht.x != 999:
		var q := {"id": "zzq2", "giver": "t%d,%d:farmer" % [ht.x, ht.y], "status": "ready", "goal": "manual"}
		var now := int(Session.state.get("clock", 0))
		Quests.complete(Session.engine, q)
		check(int(Session.state.quest_npc[str(q.giver)].next) - now == Quests.COOLDOWN / 2, "a halfling farmer has new trouble in half the time")

# ================================================================ docks

func _docks(st: Dictionary, towns: Array) -> void:
	print("== docks")
	var human := _of(towns, "human")
	var found := 0
	var ok := true
	var looked := 0
	for t in human:
		for rel in [Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(2, 0), Vector2i(2, 1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(0, 2), Vector2i(1, 2)]:
			var ck: Vector2i = t + rel
			if Adventure.town_of(st, ck) != Adventure.NO_TOWN or Adventure.chunk_terrain(st, ck) == "town":
				continue
			looked += 1
			var ch := MapStream.chunk(st, ck.x, ck.y)
			if ch.labels.any(func(l): return str(l.text) == "Docks"):
				found += 1
				# The pier starts at the town's edge, plank all the way.
				var planks := 0
				for i in C * C:
					if ch.ground[i] == MapGenerator.G_PLANK and ch.cells[i] == EngineBase.FLOOR:
						planks += 1
				if planks < 12:
					ok = false
		if found >= 3:
			break
	print("    docks found: ", found, " (", looked, " chunks beside human towns)")
	check(found >= 1, "human towns by open water have docks (%d found)" % found)
	check(ok, "every pier is a plank deck at least 2 x 6 squares")
	var dw := _of(towns, "dwarf")
	var none := true
	for t in dw.slice(0, 15):
		for rel in [Vector2i(-1, 0), Vector2i(2, 0), Vector2i(0, -1), Vector2i(0, 2)]:
			var ck: Vector2i = t + rel
			# (A chunk that also borders a harbour people's town may carry that town's pier.)
			var other := false
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var o := Adventure.town_of(st, ck + d)
				if o != Adventure.NO_TOWN and TownPeoples.has_rule(Adventure.town_people(st, o), "docks"):
					other = true
			if not other and Adventure.town_of(st, ck) == Adventure.NO_TOWN and MapStream.chunk(st, ck.x, ck.y).labels.any(func(l): return str(l.text) == "Docks"):
				none = false
	check(none, "dwarves build no docks")
	_dock_count = found
