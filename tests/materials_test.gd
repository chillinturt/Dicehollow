extends Node
## Raw materials for crafting (Crafting "raw materials", MapObjects "materials"): the material items, paying for
## crafting / Fabricate / the Artisan's Blessing with stock before coin, enemy camp kits, gathering nodes, chest
## lots, and where an Adventure map puts them.
## Run: Godot --headless --path . res://tests/materials_test.tscn   (exit code 1 on failure)

var fails := 0
var passes := 0

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
		print("  ok   ", what)
	else:
		fails += 1
		print("  FAIL ", what)

func _ready() -> void:
	_data()
	_paying()
	_session()
	_kits()
	_gathering()
	_loot()
	_adventure()
	print("MATERIALS DONE passed=%d failed=%d" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

func holder(gp: int, stock := {}) -> Dictionary:
	var h := {"coins": {"pp": 0, "gp": gp, "ep": 0, "sp": 0, "cp": 0}, "inventory": []}
	for mid in stock:
		Inventory.add(h, str(mid), int(stock[mid]))
	return h

func _data() -> void:
	print("== the materials")
	var mats := {}
	for t in Crafting.MATERIAL_OF:
		mats[str(Crafting.MATERIAL_OF[t])] = true
		check(not Data.item(str(t)).is_empty(), "%s is a tool" % t)
	for mid in mats:
		var d := Data.item(str(mid))
		check(not d.is_empty() and str(d.cat) == "material" and int(d.price) == Crafting.MAT_CP and Crafting.is_material(str(mid)), "%s: a material worth 1 gp a piece" % mid)
		check(Crafting.tool_for(str(mid)) == "", "%s can't itself be crafted" % mid)
	check(Crafting.material_for("plate") == "mat_iron" and Crafting.material_for("lock") == "mat_iron" and Crafting.material_for("longbow") == "mat_timber"
		and Crafting.material_for("spyglass") == "mat_glass" and Crafting.material_for("studded_leather") == "mat_hide" and Crafting.material_for("potion_healing") == "mat_herbs"
		and Crafting.material_for("alchemists_fire") == "mat_reagents" and Crafting.material_for("rations") == "", "each tool works its own material (none for food)")
	check(Inventory.sell_price({"id": "mat_iron"}, {}) == 50, "a shop pays half for iron stock")
	var h := holder(0, {"mat_iron": 40})
	check(Inventory.list(h).size() == 1 and Inventory.carried_lb(h) > 3.9 and Inventory.carried_lb(h) < 4.1, "40 gp of iron stock: one stack, 4 lb")

func _paying() -> void:
	print("== paying with stock")
	# Longsword: 7 gp 5 sp of materials.
	var h := holder(10, {"mat_iron": 100})
	var sp := Crafting.split_cost(h, "longsword", Crafting.materials_cp("longsword", 1))
	check(int(sp.stock) == 7 and int(sp.coins) == 50, "7 gp 5 sp: 7 iron stock and 5 sp")
	check(Crafting.split_text(sp) == "7 gp of iron stock and 5 sp", "described: %s" % Crafting.split_text(sp))
	var broke := holder(0, {"mat_iron": 100})
	sp = Crafting.split_cost(broke, "longsword", 750)
	check(int(sp.stock) == 8 and int(sp.coins) == 0, "no coins: an eighth piece covers the 5 sp")
	check(int(Crafting.split_cost(holder(10, {"mat_timber": 50}), "longsword", 750).stock) == 0, "timber doesn't pay for a sword")
	# Start a project with stock.
	var sh := {}
	var profs := ["smiths_tools"]
	Inventory.add(h, "smiths_tools", 1)
	check(Crafting.start_problem(sh, h, profs, "longsword", 1) == "", "a longsword project can start")
	var p := Crafting.start(sh, h, "longsword", 1)
	check(Crafting.stock(h, "mat_iron") == 93 and Inventory.wealth_cp(h.coins) == 950 and int(p.get("stock", 0)) == 7, "the project used 7 iron stock and 5 sp")
	# Not enough: the message says what you have.
	var poor := holder(0, {"mat_iron": 3})
	Inventory.add(poor, "smiths_tools", 1)
	var why := Crafting.start_problem({}, poor, profs, "plate", 1)
	check(why.contains("750 gp") and why.contains("3 gp of iron stock"), "too little: %s" % why)
	# Plate from stock alone: 750 pieces.
	var rich := holder(0, {"mat_iron": 800})
	Inventory.add(rich, "smiths_tools", 1)
	var psh := {}
	var pp := Crafting.start(psh, rich, "plate", 1)
	check(not pp.is_empty() and Crafting.stock(rich, "mat_iron") == 50, "plate armor's 750 gp of materials, all from stock")
	# Abandoning gives stock back, not coins (no turning iron into gold at full value).
	pp.done = 75000   # half done
	var back := Crafting.abandon_back(pp)
	check(int(back.stock) == 375 and int(back.coins) == 0, "half done: 375 iron stock comes back, no coins")
	Crafting.abandon(psh, rich, str(pp.pid))
	check(Crafting.stock(rich, "mat_iron") == 425 and Inventory.wealth_cp(rich.coins) == 0, "abandoned: the stock is back in the pack")
	# Stock in a container still counts, loose stock goes first.
	var bag := holder(0)
	var pack := Inventory.add(bag, "backpack", 1)
	var packed := Inventory.add(bag, "mat_iron", 20)
	packed["in"] = str(pack.uid)
	Inventory.add(bag, "mat_iron", 5)
	check(Crafting.stock(bag, "mat_iron") == 25, "stock in a backpack counts (25)")
	Crafting.pay_materials(bag, "dagger", 100)
	check(Crafting.stock(bag, "mat_iron") == 24 and Inventory.find(bag, str(packed.uid)).get("qty", 0) == 20, "loose stock is used before packed stock")
	# Fabricate and the Artisan's Blessing.
	var w := holder(5, {"mat_iron": 10})
	check(Crafting.fab_problem(w, ["smiths_tools"], "longsword", true, 4, false, false) == "", "Fabricate a longsword with 10 iron stock")
	check(Crafting.fabricate(w, "longsword", false) == "Longsword" and Crafting.stock(w, "mat_iron") == 3 and Inventory.wealth_cp(w.coins) == 450, "it takes 7 stock and 5 sp")
	var none := holder(0, {"mat_iron": 2})
	check(Crafting.fab_problem(none, ["smiths_tools"], "longsword", true, 4, false, false).contains("2 gp of iron stock"), "not enough stock or coin for Fabricate")
	check(Crafting.fabricate(holder(0), "rope_hempen", true) != "", "materials on hand (DM): free as before")
	var cl := holder(0, {"mat_iron": 20})
	cl.features = {"artisans_blessing": true}
	cl.resources = {"channel_divinity": {"cur": 1, "max": 1}}
	check(Crafting.artisan_problem(cl, "longsword", false) == "", "a Forge cleric can lay out iron stock instead of coins")
	check(Crafting.artisan_make(cl, "longsword") == "Longsword" and Crafting.stock(cl, "mat_iron") == 5, "15 gp of iron stock becomes a longsword")

func _session() -> void:
	print("== the game server")
	Session.start_offline("DM", 20, 12)
	var ch := Rules.new_character()
	ch.name = "Smith Wizard"
	ch.id = "materials_test_wizard"
	ch.classes = [{"id": "wizard", "level": 9, "subclass": ""}]
	ch.background = "guild_artisan"
	ch.spells = {"wizard": ["fabricate"]}
	var cid := Session.add_character(ch, 1, Vector2i(6, 3))
	var c: Dictionary = Session.engine.C(cid)
	check("smiths_tools" in c.get("tools", []), "a guild artisan wizard has smith's tools")
	c.coins = {"pp": 0, "gp": 200, "ep": 0, "sp": 0, "cp": 0}
	Inventory.add(c, "mat_iron", 600)
	Session.request({"type": "dm_fabricate_free", "on": false})
	Session.request({"type": "craft", "cid": cid, "op": "fabricate", "id": "plate"})
	check(Inventory.count(c, "plate") == 1 and Crafting.stock(c, "mat_iron") == 0 and Inventory.wealth_cp(c.coins) == 5000, "Fabricate plate: 600 gp of iron stock and 150 gp")
	check(Crafting.stock(Session.sheets[cid], "mat_iron") == 0 and Inventory.count(Session.sheets[cid], "plate") == 1, "the sheet agrees")
	check(str(Session.state.log).contains("600 gp of iron stock and 150 gp"), "the log says what paid for it")
	Inventory.add(c, "smiths_tools", 1)
	Inventory.add(c, "mat_iron", 10)
	Session.request({"type": "craft", "cid": cid, "op": "start", "id": "dagger", "qty": 1})
	check(Crafting.projects(Session.sheets[cid]).size() == 1 and Crafting.stock(c, "mat_iron") == 9, "a dagger project takes 1 iron stock")
	var pid := str(Crafting.projects(Session.sheets[cid])[0].pid)
	Session.request({"type": "craft", "cid": cid, "op": "abandon", "pid": pid})
	check(Crafting.projects(Session.sheets[cid]).is_empty() and Crafting.stock(c, "mat_iron") == 10, "abandoned at once: the iron comes back")

func _kits() -> void:
	print("== enemy camps")
	check(MapObjects.camp_kit(["goblin", "goblin", "hobgoblin"]) == "forge", "goblins with a hobgoblin: a forge")
	check(MapObjects.camp_kit(["gnoll", "gnoll"]) == "hides" and MapObjects.camp_kit(["cultist", "bandit"]) == "alchemy" and MapObjects.camp_kit(["bandit", "thug"]) == "supplies", "gnolls: hides; cultists: alchemy; bandits: supplies")
	check(MapObjects.camp_kit(["wolf", "skeleton"]) == "" and MapObjects.camp_kit([]) == "", "beasts and undead keep no kit")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var lo := 0
	var hi := 0
	for i in 50:
		lo += int(MapObjects.kit_loot(rng, "forge", 2).gear[0].qty)
		hi += int(MapObjects.kit_loot(rng, "forge", 8).gear[0].qty)
	check(lo / 50 >= 40 and lo / 50 <= 100, "a forge at danger 2: about 70 gp of iron (%d)" % (lo / 50))
	check(hi > lo * 3, "more at danger 8 (%d vs %d)" % [hi / 50, lo / 50])
	var al := MapObjects.kit_loot(rng, "alchemy", 1)
	check(al.gear.size() == 2 and str(al.gear[0].id) == "mat_reagents" and str(al.gear[1].id) == "mat_herbs", "an alchemist's bench: reagents and herbs")
	var su := MapObjects.kit_loot(rng, "supplies", 1)
	check(su.gear.size() == 2 and su.gear.all(func(g): return str(g.id) in MapObjects.SUPPLY_MATS) and str(su.gear[0].id) != str(su.gear[1].id), "bandits' crate: two kinds of goods")
	for kit in MapObjects.KITS:
		check(MapObjects.KINDS.has(str(MapObjects.KITS[kit].k)), "%s kit is a map object (%s)" % [kit, MapObjects.KITS[kit].k])

func _gathering() -> void:
	print("== gathering and camp objects")
	var st = EngineBase.new_state(16, 10)
	var eng = CombatEngine.new(st)
	var hero = CombatantFactory.from_character(eng.new_id("p"), CharacterStore.premades()[0], 1)
	hero.pos = Vector2i(3, 3)
	eng.s.combatants[hero.id] = hero
	for e in Inventory.list(hero).duplicate():
		if str(e.id) in ["pick_miners", "hammer", "sledgehammer"]:
			Inventory.take(hero, str(e.uid))
	var vein = MapObjects.place(eng, MapObjects.make("ore_vein", Vector2i(4, 3), EngineBase.FLOOR, {"loot": {"gear": [{"id": "mat_iron", "qty": 30}]}}))
	check(eng.cell(Vector2i(4, 3)) == EngineBase.DIFFICULT and MapObjects.is_container(vein), "an ore vein: difficult ground, something to take")
	eng.execute(hero.id, "obj_open", {"cell": Vector2i(4, 3)})
	check(Crafting.stock(hero, "mat_iron") == 0 and MapObjects.list(st).has(vein), "no pick or hammer: the vein can't be worked")
	Inventory.add(hero, "pick_miners", 1)
	hero.acted = {}
	eng.execute(hero.id, "obj_open", {"cell": Vector2i(4, 3)})
	check(Crafting.stock(hero, "mat_iron") == 30 and not MapObjects.list(st).has(vein) and eng.cell(Vector2i(4, 3)) == EngineBase.FLOOR, "with a miner's pick: 30 gp of iron stock, and the vein is worked out")
	check(str(st.log).contains("gathers from the ore vein"), "the log says so")
	# Smashing works too.
	var v2 = MapObjects.place(eng, MapObjects.make("ore_vein", Vector2i(3, 4), EngineBase.FLOOR, {"loot": {"gear": [{"id": "mat_iron", "qty": 12}]}}))
	MapObjects.destroy(eng, v2)
	check(MapObjects.list(st).any(func(o): return str(o.k) == "pile" and o.loot.get("gear", []).any(func(g): return str(g.id) == "mat_iron")), "a smashed vein spills its ore")
	# A camp forge stays put when emptied; herbs need no tool.
	var forge = MapObjects.place(eng, MapObjects.make("anvil", Vector2i(2, 3), EngineBase.FLOOR, {"loot": {"gear": [{"id": "mat_iron", "qty": 50}]}}))
	hero.acted = {}
	eng.execute(hero.id, "obj_open", {"cell": Vector2i(2, 3)})
	check(Crafting.stock(hero, "mat_iron") == 80 and MapObjects.list(st).has(forge) and not MapObjects.is_container(forge), "the camp forge: 50 gp of iron taken, the forge stays")
	var herbs = MapObjects.place(eng, MapObjects.make("herb_patch", Vector2i(3, 2), EngineBase.FLOOR, {"loot": {"gear": [{"id": "mat_herbs", "qty": 6}]}}))
	hero.acted = {}
	eng.execute(hero.id, "obj_open", {"cell": Vector2i(3, 2)})
	check(Crafting.stock(hero, "mat_herbs") == 6 and not MapObjects.list(st).has(herbs), "herbs are gathered by hand")
	# Drawn, and saved with the map.
	var props := MapObjects.as_props([forge, MapObjects.make("hide_rack", Vector2i(1, 1)), MapObjects.make("timber_pile", Vector2i(1, 2))])
	check(props.map(func(p): return str(p.k)) == ["camp_forge", "hide_rack", "timber_pile"], "each is drawn")
	var saved := MapObjects.to_map([MapObjects.make("clay_bank", Vector2i(5, 5), EngineBase.FLOOR, {"loot": {"gear": [{"id": "mat_clay", "qty": 9}]}})])
	var st2 = EngineBase.new_state(16, 10)
	var eng2 = CombatEngine.new(st2)
	MapObjects.load_into(eng2, JSON.parse_string(JSON.stringify(saved)))
	check(MapObjects.list(st2).size() == 1 and int(MapObjects.list(st2)[0].loot.gear[0].qty) == 9, "a clay bank and its clay survive a save")

func _loot() -> void:
	print("== chests and crates")
	var rng := RandomNumberGenerator.new()
	var with_mat := 0
	var kinds := {}
	for sd in 400:
		rng.seed = sd
		var l := MapObjects.roll_loot(rng, 3, true)
		for g in l.get("gear", []):
			if Crafting.is_material(str(g.id)):
				with_mat += 1
				kinds[str(g.id)] = true
	check(with_mat >= 80 and with_mat <= 160, "about 3 chests in 10 hold raw materials (%d of 400)" % with_mat)
	check(kinds.has("mat_glass") and kinds.has("mat_silver") and kinds.has("mat_paper"), "chests are where glass, silver and paper stock turn up")
	# The side roll leaves the rest of the treasure alone: same seed, same coins and items.
	rng.seed = 99
	var a := MapObjects.roll_loot(rng, 3, true)
	var after_a := rng.randi()
	rng.seed = 99
	var b := MapObjects.roll_loot(rng, 3, true)
	check(int(a.gp) == int(b.gp) and after_a == rng.randi(), "materials don't move the treasure roll on")

func _adventure() -> void:
	print("== an Adventure map")
	var m := MapGenerator.generate({"terrain": "forest", "seed": 21, "w": 40, "h": 30, "adventure": true, "adventure_start": "camp", "include_monsters": false, "light": "bright"})
	var st: Dictionary = m.stream
	var site := Vector2i(int(st.start.site[0]), int(st.start.site[1]))
	var ch := MapStream.chunk(st, site.x, site.y)
	var grp := MapStream.chunk_group(st, site, ch)
	var ks: Array = grp.get("kits", [])
	check(ks.size() == 2 and str(ks[0].k) == "anvil" and str(ks[1].k) == "hide_rack", "the goblin camp has a forge and a drying rack")
	var c := Vector2i(MapStream.CHUNK / 2, MapStream.CHUNK / 2)
	check(ks.all(func(k): return Vector2(k.pos - c).length() <= Adventure.CAMP_R - 1.5 and int(ch.cells[k.pos.y * MapStream.CHUNK + k.pos.x]) == EngineBase.FLOOR), "both inside the palisade, on open ground")
	check(ks.size() > 0 and str(ks[0].loot.gear[0].id) == "mat_iron" and int(ks[0].loot.gear[0].qty) >= 20, "the forge holds iron stock (%d gp)" % (int(ks[0].loot.gear[0].qty) if ks.size() > 0 else 0))
	check(MapStream.chunk_group(st, site, ch).kits == ks, "the same every time")
	var objs: Array = m.get("objects", [])
	var on_first: bool = not m.get("monsters", []).is_empty()
	if on_first:
		check(objs.any(func(o): return str(o.k) == "anvil") and objs.any(func(o): return str(o.k) == "hide_rack"), "on the first map with the camp")
	# Wandering groups of tool-users keep a kit; nodes grow in the wilds.
	var kits_seen := {}
	var nodes_seen := {}
	var chunks := 0
	for cy in range(-6, 7):
		for cx in range(-6, 7):
			var k := Vector2i(cx, cy)
			if Adventure.chunk_terrain(st, k) == "town" or Adventure.site_of(st, k) != "":
				continue
			var cc := MapStream.chunk(st, cx, cy)
			chunks += 1
			for o in cc.objects:
				if MapObjects.NODES.has(str(o.k)):
					nodes_seen[str(o.k)] = int(nodes_seen.get(str(o.k), 0)) + 1
			var g := MapStream.chunk_group(st, k, cc)
			for kt in g.get("kits", []):
				kits_seen[str(kt.k)] = int(kits_seen.get(str(kt.k), 0)) + 1
	var n_nodes := 0
	for v in nodes_seen.values():
		n_nodes += int(v)
	check(n_nodes >= chunks / 6 and n_nodes <= chunks * 3 / 4, "gathering nodes in about 4 wild chunks in 10 (%d of %d: %s)" % [n_nodes, chunks, str(nodes_seen)])
	# The calmer wilds (calm_wilds_test) keep groups rare near home: look further out for a kit.
	for cy in range(-24, 25, 2):
		for cx in range(-24, 25, 2):
			if not kits_seen.is_empty():
				break
			var k := Vector2i(cx, cy)
			if absi(cx) <= 6 and absi(cy) <= 6 or Adventure.chunk_terrain(st, k) == "town" or Adventure.site_of(st, k) != "":
				continue
			var g := MapStream.chunk_group(st, k, MapStream.chunk(st, cx, cy))
			for kt in g.get("kits", []):
				kits_seen[str(kt.k)] = int(kits_seen.get(str(kt.k), 0)) + 1
	check(not kits_seen.is_empty(), "some wandering groups keep a camp kit (%s)" % str(kits_seen))
