extends Node
## Spell scrolls sold by name: every shop that sells magic has its own list of named scrolls (shop.scrolls),
## Adventure towns each have their own list (and their own varied stock), the shopkeeper knows which nearby
## town sells a scroll, the DM sets or rolls a shop's scrolls, and slain spellcasters sometimes carry one.
## Run: Godot --headless --path . res://tests/scroll_shop_test.tscn

var errors := 0

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func premade(name_part: String) -> Dictionary:
	for p in CharacterStore.premades():
		if str(p.name).contains(name_part):
			return p.duplicate(true)
	return {}

func _ready() -> void:
	_lists()
	_buying()
	_fit()
	_dm()
	_adventure()
	_casters()
	_every_spell()
	_reading()
	_towns()
	print("\n%s: %d failure(s)" % ["PASS" if errors == 0 else "FAIL", errors])
	get_tree().quit(1 if errors > 0 else 0)

func _lists() -> void:
	print("== scroll lists")
	check(not Inventory.shop_stock("magic", "rare").any(func(id): return Data.item(id).has("scroll")), "a magic shop's stock has no blank scrolls")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var sc := Inventory.roll_scrolls(rng, "uncommon", 8)
	check(sc.size() == 8, "a rolled list has 8 different scrolls (%d)" % sc.size())
	check(sc.keys().all(func(s): return int(Data.spell(s).level) <= 3 and int(sc[s]) in [1, 2]), "uncommon: up to 3rd level, one or two of each")
	rng.seed = 6
	var common := Inventory.roll_scrolls(rng, "common", 6)
	check(common.keys().all(func(s): return int(Data.spell(s).level) <= 1), "common: cantrips and 1st level only")
	check(Inventory.scroll_id_for("healing_word") == "spell_scroll_1" and Inventory.scroll_id_for("fireball") == "spell_scroll_3", "a spell's scroll item is by its level")
	var order := Inventory.shop_scrolls({"scrolls": {"fireball": 1, "healing_word": 2, "fire_bolt": 1}})
	check(order.map(func(p): return p[0]) == ["fire_bolt", "healing_word", "fireball"], "shelf order: by level")
	var v := Inventory.vary_stock(Inventory.shop_stock("smith"), rng, "smith")
	check("dagger" in v.stock and v.stock.size() < Inventory.shop_stock("smith").size(), "a town smithy always has daggers, but not everything (%d of %d)" % [v.stock.size(), Inventory.shop_stock("smith").size()])
	var vm := Inventory.vary_stock(Inventory.shop_stock("magic", "rare"), rng, "magic")
	check(not vm.stock.is_empty() and vm.stock.all(func(id): return int(vm.qty.get(id, 0)) in [1, 2]), "a town magic shop has a few items, one or two of each")

func _buying() -> void:
	print("== buying a named scroll")
	var h := {"coins": {"gp": 1000}}
	var shop := {"stock": [], "scrolls": {"healing_word": 2, "fireball": 1}}
	check(Inventory.apply_op(h, {"op": "buy", "id": "spell_scroll_1", "qty": 1, "spell": "healing_word"}, {"shop": shop}) == "", "buy a scroll of Healing Word")
	var got: Array = Inventory.list(h).filter(func(e): return str(e.get("spell", "")) == "healing_word")
	check(got.size() == 1 and Inventory.display_name(got[0]) == "Scroll of Healing Word", "it is a Scroll of Healing Word")
	check(int(shop.scrolls.healing_word) == 1, "one left on the shelf")
	check(Inventory.apply_op(h, {"op": "buy", "id": "spell_scroll_1", "qty": 1, "spell": "magic_missile"}, {"shop": shop}) != "", "a spell the shop doesn't list can't be bought")
	check(Inventory.apply_op(h, {"op": "buy", "id": "spell_scroll_1", "qty": 1, "spell": "fireball"}, {"shop": shop}) != "", "nor a spell at the wrong scroll level")
	check(Inventory.apply_op(h, {"op": "buy", "id": "spell_scroll_1", "qty": 1}, {"shop": shop}) != "", "nor a blank scroll")
	Inventory.apply_op(h, {"op": "buy", "id": "spell_scroll_3", "qty": 1, "spell": "fireball"}, {"shop": shop})
	check(not shop.scrolls.has("fireball"), "the last Fireball scroll sold: off the list")
	var old := {"stock": ["spell_scroll_1"]}
	check(Inventory.apply_op(h, {"op": "buy", "id": "spell_scroll_1", "qty": 1, "spell": "shield"}, {"shop": old}) == "", "an old shop with blank scrolls still sells them")

func _fit() -> void:
	print("== can I read it?")
	var c := {"class_levels": {"artificer": 3, "wizard": 2}, "features": {}}
	var hadar := Inventory.scroll_fit(c, "arms_of_hadar")
	check(not hadar.ok and str(hadar.text).contains("Warlock"), "an artificer/wizard can't read Arms of Hadar: it's a warlock spell")
	var mm := Inventory.scroll_fit(c, "magic_missile")
	check(mm.ok and mm.get("copy", false), "Magic Missile: usable, and a wizard can copy it")
	var cure := Inventory.scroll_fit(c, "cure_wounds")
	check(cure.ok and not cure.get("copy", false), "Cure Wounds: on the artificer list, not one to copy")
	c.features = {"magic_item_savant": true}
	check(Inventory.scroll_fit(c, "arms_of_hadar").ok, "Magic Item Savant (artificer 14th) reads any scroll")

func _dm() -> void:
	print("== the DM's shop")
	Session.start_offline("DM", 20, 12)
	Session.auto_monsters = false
	Session.request({"type": "dm_shop", "open": true, "kind": "magic", "magic_max": "uncommon"})
	var sh: Dictionary = Session.shop()
	check(sh.get("scrolls", {}).size() >= 6, "a new magic shop has its own scroll list (%d)" % sh.get("scrolls", {}).size())
	Session.request({"type": "dm_shop_scrolls", "op": "clear"})
	check(Session.shop().scrolls.is_empty(), "the DM clears it")
	Session.request({"type": "dm_shop_stock", "op": "add", "id": "spell_scroll_1", "spell": "healing_word", "qty": 3})
	Session.request({"type": "dm_shop_stock", "op": "add", "id": "spell_scroll_1", "spell": "magic_missile"})
	check(int(Session.shop().scrolls.get("healing_word", 0)) == 3 and int(Session.shop().scrolls.get("magic_missile", 0)) == 1, "the DM stocks 3 Healing Word and a Magic Missile")
	Session.request({"type": "dm_shop_stock", "op": "add", "id": "spell_scroll_2"})
	check(Session.shop().scrolls.keys().any(func(s): return int(Data.spell(s).level) == 2), "Random spell: a 2nd-level scroll picked for the shop")
	Session.request({"type": "dm_shop_stock", "op": "add", "id": "spell_scroll_1", "spell": "fireball"})
	check(not Session.shop().scrolls.has("fireball"), "a spell of the wrong level is refused")
	Session.request({"type": "dm_shop_stock", "op": "remove", "id": "spell_scroll_1", "spell": "magic_missile"})
	check(not Session.shop().scrolls.has("magic_missile") and Session.shop().scrolls.has("healing_word"), "the DM takes Magic Missile off")
	Session.request({"type": "dm_shop_scrolls", "op": "roll", "n": 5})
	check(Session.shop().scrolls.size() == 5, "rolls a new list of 5")
	Session.request({"type": "dm_shop", "open": true, "kind": "magic", "magic_max": "uncommon", "markup": 120})
	check(Session.shop().scrolls.size() == 5, "changing prices keeps the list")
	Session.request({"type": "dm_shop", "open": false})

func _adventure() -> void:
	print("== Adventure towns")
	Session.start_offline("DM", 20, 12)
	Session.auto_monsters = false
	var m := MapGenerator.generate({"terrain": "forest", "seed": 3, "w": 40, "h": 30, "adventure": true, "include_monsters": false, "endless_max": 160})
	var g := premade("Grukka")
	g.id = "scroll_test_hero"
	var cid := Session.add_character(g, 1, Vector2i(3, 3))
	Session.request({"type": "dm_load_map", "map": m})
	var st: Dictionary = Session.state
	st.stream.on = false
	var t0 := Adventure.first_town(st.stream)
	check(Adventure.town_scrolls(st.stream, t0) == Adventure.town_scrolls(st.stream, t0) and not Adventure.town_scrolls(st.stream, t0).is_empty(), "a town's scroll list is the same every time")
	var towns := Adventure.towns_near(st.stream, Vector2(t0 * MapStream.CHUNK))
	check(towns.size() >= 2, "there are towns around (%d)" % towns.size())
	if towns.size() >= 2:
		check(Adventure.town_scrolls(st.stream, towns[0]) != Adventure.town_scrolls(st.stream, towns[1]), "two towns sell different scrolls")
	# The curio shop of the first town, put on the map by hand where the hero stands.
	var hero: Dictionary = Session.engine.C(cid)
	var p: Vector2i = hero.pos
	var wp := p + Vector2i(int(st.stream.ox), int(st.stream.oy))
	st.stream.sites = [{"key": "%d,%d,3" % [t0.x, t0.y + 1], "kind": "magic", "shop": "magic", "name": "Curios", "town": "T", "rect": [wp.x - 2, wp.y - 2, 5, 5]},
		{"key": "%d,%d,0" % [t0.x, t0.y], "kind": "shop", "shop": "general", "name": "Store", "town": "T", "rect": [wp.x + 38, wp.y - 2, 5, 5]}]
	var sh: Dictionary = Adventure.shop_for(st, hero, true)
	check(not sh.is_empty() and sh.scrolls == Adventure.town_scrolls(st.stream, t0), "the curio shop sells its town's scrolls")
	check(not sh.stock.any(func(id): return Data.item(id).has("scroll")), "and no blank scrolls")
	var sid: String = Inventory.shop_scrolls(sh)[0][0]
	Inventory.give_coins(hero, {"gp": 2000})
	var n0 := int(sh.scrolls[sid])
	# A wandering group that spotted the hero as the map grew on load would stop the shopping: end that fight.
	if Session.state.in_combat:
		Session.engine.end_combat()
	Session.request({"type": "inv", "cid": cid, "op": "buy", "id": Inventory.scroll_id_for(sid), "spell": sid})
	check(Inventory.list(hero).any(func(e): return str(e.get("spell", "")) == sid), "the hero buys a scroll of %s" % str(Data.spell(sid).name))
	check(int(Adventure.scrolls_in_town(st.stream, t0).get(sid, 0)) == n0 - 1, "the town's list now shows one fewer")
	# Asking the shopkeeper.
	if towns.size() >= 2:
		var far: Vector2i = towns[1]
		var want := ""
		for s in Adventure.town_scrolls(st.stream, far):
			if int(Adventure.scrolls_in_town(st.stream, towns[0]).get(s, 0)) <= 0:
				want = s
				break
		if want != "":
			var from := Vector2i(Vector2(towns[0] * MapStream.CHUNK)) - Vector2i(int(st.stream.ox), int(st.stream.oy))
			var said := Adventure.scroll_rumour(st, from, want)
			check(said.contains(Adventure.town_name(st.stream, far)) or said.contains("Try the curio shop"), "asked about %s, the shopkeeper names a town: %s" % [str(Data.spell(want).name), said])
			check(said.contains(" ft to the "), "with the distance and the way")
	var none := Adventure.scroll_rumour(st, p, "wish")
	check(none.contains("never for sale"), "no town sells Wish: %s" % none)
	check(ShopPanel.spell_named("healing w") == "healing_word" and ShopPanel.spell_named("Fireball") == "fireball", "the ask box finds a spell by name")
	# The general store varies by town but keeps the basics.
	hero = Session.engine.C(cid)
	hero.pos = p + Vector2i(40, 0)
	var gs: Dictionary = Adventure.shop_for(st, hero, true)
	check(not gs.is_empty() and "torch" in gs.stock and "rations" in gs.stock, "a town general store always has torches and rations (%s, %d items)" % [str(gs.get("kind", "")), gs.get("stock", []).size()])
	CharacterStore.delete_character("scroll_test_hero")

func _casters() -> void:
	print("== spellcasters' scrolls")
	var found := 0
	var ok := true
	for i in 40:
		var mage := CombatantFactory.from_monster("m%d" % i, "mage")
		var sc := Inventory.caster_scroll(mage)
		if sc.is_empty():
			continue
		found += 1
		ok = ok and str(sc.spell) in mage.casting[0].spells and Inventory.scroll_id_for(str(sc.spell)) == str(sc.id)
		if found == 1:
			check(Inventory.caster_scroll(mage) == sc, "searching twice finds the same")
	check(found > 3 and found < 30, "some mages carry a scroll (%d of 40)" % found)
	check(ok, "always one of the mage's own spells")
	check(Inventory.caster_scroll(CombatantFactory.from_monster("g1", "goblin")).is_empty(), "a goblin carries none")

# ================================================================ every spell on a scroll

func _every_spell() -> void:
	print("== every spell can be a scroll")
	var total := 0
	var pooled := 0
	var missing: Array = []
	for L in 10:
		pooled += Inventory.scroll_spell_pool(L).size()
		check(not Data.item("spell_scroll_%d" % L).is_empty(), "there is a scroll item for level %d" % L)
	for sp in Data.spells.values():
		total += 1
		if not Inventory.is_scroll_spell(sp) or Data.item(Inventory.scroll_id_for(str(sp.id))).is_empty():
			missing.append(str(sp.id))
	check(missing.is_empty() and pooled == total, "all %d spells fit on a scroll of their own level (%d pooled; missing %s)" % [total, pooled, str(missing.slice(0, 5))])
	check(Inventory.scroll_id_for("wish") == "spell_scroll_9" and Inventory.scroll_id_for("chain_lightning") == "spell_scroll_6", "Wish goes on a 9th-level scroll, Chain Lightning on a 6th")
	check(int(Data.item("spell_scroll_9").scroll.dc) == 19 and int(Data.item("spell_scroll_9").scroll.attack) == 11 and str(Data.item("spell_scroll_9").rarity) == "legendary", "a 9th-level scroll: DC 19, +11, legendary (DMG)")
	# Which levels a shop can sell: up to 8th at a legendary grand bazaar; 9th never.
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var seen := {}
	for i in 30:
		for s in Inventory.roll_scrolls(rng, "legendary", 20, -1, true):
			seen[int(Data.spell(s).level)] = true
	check(seen.has(8) and seen.has(7) and seen.has(6) and not seen.has(9), "a legendary bazaar's shelves reach 8th level, never 9th (%s)" % str(seen.keys()))
	# 9th-level scrolls come from hoards: a high-tier chest now and then holds one.
	var nines := 0
	var nine_ok := true
	var top_rare := {}
	for i in 4000:
		for e in Inventory.roll_magic(rng, 2, true):
			if str(e.id) == "spell_scroll_9":
				nines += 1
				nine_ok = nine_ok and int(Data.spell(str(e.spell)).get("level", 0)) == 9
			top_rare[str(Data.item(str(e.id)).rarity)] = true
	check(nines > 0 and nine_ok and top_rare.has("legendary"), "hoards at 11th level and beyond sometimes hold a 9th-level scroll of a 9th-level spell (%d in 4000 chests)" % nines)
	var low := {}
	for i in 2000:
		for e in Inventory.roll_magic(rng, 0, true):
			low[str(Data.item(str(e.id)).rarity)] = true
	check(not low.has("legendary") and not low.has("very_rare"), "low-level chests never hold one")
	# A lich (8th- and 9th-level spells) sometimes carries one of its own.
	if not Data.monster("lich").is_empty():
		var lich_lv := 0
		for i in 60:
			var l := CombatantFactory.from_monster("lich%d" % i, "lich")
			var sc := Inventory.caster_scroll(l)
			if not sc.is_empty():
				lich_lv = maxi(lich_lv, int(Data.spell(str(sc.spell)).level))
		check(lich_lv >= 6, "a slain lich can carry a scroll of a high-level spell (best: %d)" % lich_lv)

## Reading scrolls the engine couldn't before: a spell it narrates, a 6th-level spell, and reaction spells.
func _reading() -> void:
	print("== reading any scroll")
	var st = EngineBase.new_state(30, 12)
	var eng = CombatEngine.new(st)
	var wiz := CombatantFactory.from_character("p1", premade("Tamsin"), 1)
	wiz.pos = Vector2i(3, 3)
	wiz.max_hp = 200
	wiz.hp = 200
	st.combatants[wiz.id] = wiz
	var gob := CombatantFactory.from_monster("m1", "goblin")
	gob.pos = Vector2i(4, 3)
	st.combatants[gob.id] = gob
	# Detect Magic isn't run in fights by the game: read out of a fight, it is cast (narrated) and used up.
	Inventory.add(wiz, "spell_scroll_1", 1, {"spell": "detect_magic"})
	wiz.turn = eng.new_turn(wiz)
	var dm: Dictionary = eng.find_action(wiz, "inv:cast:" + uid_of(wiz, "detect_magic"))
	check(not dm.is_empty() and dm.enabled, "a scroll of Detect Magic can be read (%s)" % str(dm.get("reason", "")))
	if not dm.is_empty():
		eng.execute(wiz.id, dm.id, {})
	check(uid_of(wiz, "detect_magic") == "", "and it crumbles")
	# A 6th-level scroll: cast at 6th level (above the reader's own level it needs a DC 16 check).
	Inventory.add(wiz, "spell_scroll_6", 1, {"spell": "chain_lightning"})
	var cl: Dictionary = eng.find_action(wiz, "inv:cast:" + uid_of(wiz, "chain_lightning"))
	check(not cl.is_empty() and cl.enabled and cl.slots == [6], "a wizard can read a scroll of Chain Lightning, cast at 6th level")
	# Shield from a scroll, with no slots left.
	var w2 := CombatantFactory.from_character("p2", premade("Tamsin"), 1)
	w2.pos = Vector2i(6, 6)
	w2.max_hp = 200
	w2.hp = 200
	st.combatants[w2.id] = w2
	for e in w2.casting:
		e.spells.erase("shield")
	for i in w2.slots_used.size():
		w2.slots_used[i] = int(w2.slots_max[i])
	w2.toggles = {"auto_fix": {"shield": "auto", "counterspell": "auto"}}
	check(not knows_any(w2, "shield"), "no Shield on the list and no slots")
	for e in Inventory.list(w2).duplicate():
		if str(e.get("spell", "")) == "shield":
			Inventory.take(w2, str(e.uid), int(e.get("qty", 1)))
	check(not eng.fix_ready(w2, "shield"), "(and no scroll of it either)")
	Inventory.add(w2, "spell_scroll_1", 1, {"spell": "shield"})
	check(eng.fix_ready(w2, "shield") and "shield" in EngineBase.fix_owned(w2), "with a scroll of Shield, it's ready (and listed in the settings)")
	var r: Dictionary = eng._attack_hit_defense(gob, w2, int(w2.ac) + 1, int(w2.ac), 0, 0)
	check(not r.get("hit", true) and uid_of(w2, "shield") == "" and eng.has_tag(w2, "shield"), "a hit is turned by Shield read from the scroll, and the scroll is gone")
	# A fighter can't read it.
	var ftr := CombatantFactory.from_character("p3", premade("Grukka"), 1)
	ftr.pos = Vector2i(8, 8)
	st.combatants[ftr.id] = ftr
	Inventory.add(ftr, "spell_scroll_1", 1, {"spell": "shield"})
	check(not eng.fix_ready(ftr, "shield"), "a fighter's scroll of Shield doesn't help")
	# Counterspell from a scroll, by a caster who can cast 3rd-level spells.
	var w5 = Rules.new_character()
	w5.merge({"name": "Zed", "race": "human", "background": "sage", "base_scores": {"str": 8, "dex": 14, "con": 14, "int": 16, "wis": 12, "cha": 10},
		"classes": [{"id": "wizard", "level": 5, "subclass": "evocation"}], "spells": {"wizard": ["fire_bolt", "magic_missile"]}, "spellbook": ["magic_missile"],
		"equipment": {"armor": "", "shield": false, "weapons": ["quarterstaff"]}}, true)
	var cw := CombatantFactory.from_character("p4", w5, 1)
	cw.pos = Vector2i(10, 3)
	st.combatants[cw.id] = cw
	var top := Inventory._max_castable(cw)
	Inventory.add(cw, "spell_scroll_3", 1, {"spell": "counterspell"})
	for e in cw.casting:
		e.spells.erase("counterspell")
	cw.toggles = {"auto_fix": {"counterspell": "auto"}}
	if top >= 3:
		check(eng.fix_ready(cw, "counterspell"), "a scroll of Counterspell is ready")
		var mage := CombatantFactory.from_monster("m2", "mage")
		mage.pos = Vector2i(14, 3)
		# (The mage's reaction is already spent, so it can't counter the scroll's Counterspell back: PHB p.228.)
		mage.turn["reaction"] = false
		st.combatants[mage.id] = mage
		var got: bool = eng._try_counterspell(mage, Data.spell("magic_missile"), 1)
		check(got and uid_of(cw, "counterspell") == "", "it counters a 1st-level spell and is used up")
	else:
		check(not eng.fix_ready(cw, "counterspell"), "a scroll above what the reader can cast isn't read as a reaction (casts up to %d)" % top)

# ================================================================ towns: sizes, grand bazaars, better shops further out

func _towns() -> void:
	print("== town sizes and grand bazaars")
	Session.start_offline("DM", 20, 12)
	Session.auto_monsters = false
	var m := MapGenerator.generate({"terrain": "forest", "seed": 7, "w": 40, "h": 30, "adventure": true, "include_monsters": false, "endless_max": 160})
	Session.request({"type": "dm_load_map", "map": m})
	var st: Dictionary = Session.state.stream
	st.on = false
	var t0 := Adventure.first_town(st)
	check(Adventure.town_size(st, t0) == "town" and Adventure.town_magic_max(st, t0) == "uncommon", "the first town is a plain town selling up to uncommon magic")
	var by := {"village": [], "town": [], "city": []}
	for rx in range(-14, 15):
		for ry in range(-14, 15):
			var corner := Adventure.region_town(st, Vector2i(rx, ry))
			if corner != Adventure.NO_TOWN:
				by[Adventure.town_size(st, corner)].append(corner)
	check(not by.village.is_empty() and not by.city.is_empty() and not by.town.is_empty(), "a world has villages, towns and cities (%d / %d / %d)" % [by.village.size(), by.town.size(), by.city.size()])
	for c in by.city:
		check(Adventure.town_has(st, c, "bazaar") and Adventure.town_has(st, c, "magic") and Adventure.town_has(st, c, "inn"), "every city has a grand bazaar, a curio shop and an inn")
		break
	# (A lizardfolk village's shaman's hut is its inn and its trader its store: world generation 6.)
	check(not by.village.any(func(v): return Adventure.town_has(st, v, "bazaar")) and by.village.all(func(v): return (Adventure.town_has(st, v, "inn") or Adventure.town_has(st, v, "shaman")) \
		and (Adventure.town_has(st, v, "shop") or Adventure.town_has(st, v, "trader"))), "villages have no bazaar, but always an inn and a general store")
	check(by.village.any(func(v): return not Adventure.town_has(st, v, "magic")) or by.village.size() < 3, "some villages have no curio shop")
	check(by.village.all(func(v): return Adventure.town_scrolls(st, v, true).is_empty()) and by.town.all(func(v): return Adventure.town_scrolls(st, v, true).is_empty()), "only cities list bazaar scrolls")
	# Magic tiers by danger: further out, rarer magic and higher scrolls.
	var tiers := {}
	for c in by.city.slice(0, 6):
		var d := Adventure._town_danger(st, c)
		var mm := Adventure.town_magic_max(st, c)
		var bm := Adventure.town_magic_max(st, c, true)
		tiers[mm] = true
		# Armory chat 17: a city's grand bazaar sells up to rare; its curio shop uncommon, rare from danger 5.
		check(bm == "rare", "a city's grand bazaar deals in rare magic at most (danger %d: %s vs %s)" % [d, bm, mm])
		var cap0 := TownPeoples.max_rarity(Adventure.town_people(st, c)) if Adventure.peoples_on(st) else ""
		var want := "uncommon" if d < 5 else "rare"
		if cap0 != "" and Inventory.RARITIES.find(cap0) < Inventory.RARITIES.find(want):
			want = cap0
		check(mm == want, "magic by danger %d: %s" % [d, mm])
		var cur := Adventure.town_scrolls(st, c)
		var baz := Adventure.town_scrolls(st, c, true)
		check(baz.size() >= 14 and baz.size() > cur.size(), "the bazaar lists far more scrolls (%d vs %d)" % [baz.size(), cur.size()])
		var ctop := 0
		var btop := 0
		for s in cur:
			ctop = maxi(ctop, int(Data.spell(s).level))
		for s in baz:
			btop = maxi(btop, int(Data.spell(s).level))
		check(btop >= ctop and btop <= Adventure.town_scroll_top(st, c, true) and ctop <= Adventure.town_scroll_top(st, c) and btop < 9, "and higher ones, within what each may sell (bazaar up to %d of %d, curio up to %d of %d)" % [btop, Adventure.town_scroll_top(st, c, true), ctop, Adventure.town_scroll_top(st, c)])
	print("  (city tiers seen: %s)" % str(tiers.keys()))
	for v in by.village:
		var d := Adventure._town_danger(st, v)
		var expect := "common" if d < 5 else "uncommon"
		# (A people may cap it lower: halflings sell nothing above uncommon.)
		var cap := TownPeoples.max_rarity(Adventure.town_people(st, v))
		if cap != "" and Inventory.RARITIES.find(cap) < Inventory.RARITIES.find(expect):
			expect = cap
		check(Adventure.town_magic_max(st, v) == expect, "a village sells a rarity lower than a town (danger %d: %s)" % [d, Adventure.town_magic_max(st, v)])
		break
	# A city chunk builds the bazaar where the plan says.
	if not by.city.is_empty():
		var c: Vector2i = by.city[0]
		var ch := MapStream.chunk(st, c.x + 1, c.y + 1)
		var bz: Array = ch.get("sites", []).filter(func(s): return str(s.kind) == "bazaar")
		check(bz.size() == 1 and str(bz[0].name).begins_with("Grand Bazaar") and str(bz[0].shop) == "magic", "the city's chunk has a Grand Bazaar (%s)" % (str(bz[0].name) if not bz.is_empty() else "none"))
	if not by.village.is_empty():
		var v: Vector2i = by.village[0]
		var n := 0
		for rel in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
			n += MapStream.chunk(st, v.x + rel.x, v.y + rel.y).get("sites", []).size()
		check(n >= 3 and n <= 4, "a village has only a few shops and an inn (%d)" % n)
	# Stock: a grand bazaar has more and better magic than a curio shop of the same tier.
	var rng := RandomNumberGenerator.new()
	var cur_n := 0
	var baz_n := 0
	var baz_top_ok := true
	for i in 20:
		rng.seed = 100 + i
		var vc := Inventory.vary_stock(Inventory.shop_stock("magic", "rare"), rng, "magic", "rare")
		var vb := Inventory.vary_stock(Inventory.shop_stock("magic", "very_rare"), rng, "magic", "very_rare", true)
		cur_n += vc.stock.size()
		baz_n += vb.stock.size()
		baz_top_ok = baz_top_ok and vb.stock.filter(func(id): return str(Data.item(id).rarity) == "very_rare").size() >= 3
	check(baz_n > cur_n * 1.3, "a grand bazaar's shelves hold far more (%d vs %d over 20 shops)" % [baz_n, cur_n])
	check(baz_top_ok, "and always at least three of its rarest kind")
	rng.seed = 3
	var hi := Inventory.vary_stock(Inventory.shop_stock("magic", "very_rare"), rng, "magic", "very_rare")
	var commons: int = hi.stock.filter(func(id): return str(Data.item(id).rarity) == "common").size()
	var rares: int = hi.stock.filter(func(id): return str(Data.item(id).rarity) in ["rare", "very_rare"]).size()
	check(rares > commons, "a far-out curio shop leans to rare things (%d rare+, %d common)" % [rares, commons])
	# Smithies and apothecaries in dangerous towns keep magic under the counter.
	check(Inventory.town_extras("smith", "uncommon", rng).is_empty(), "a smithy near the start has no magic gear")
	var sx := Inventory.town_extras("smith", "rare", rng)
	check(sx.size() >= 2 and sx.all(func(p): return Inventory.is_magic(Data.item(p[0])) and str(Data.item(p[0]).rarity) in ["common", "uncommon"]), "a smithy in a rare town has a few magic weapons or armour a rarity lower (%s)" % str(sx.map(func(p): return p[0])))
	var ax := Inventory.town_extras("alchemist", "very_rare", rng)
	check(ax.any(func(p): return p[0] == "potion_superior_healing") and ax.any(func(p): return p[0] == "potion_supreme_healing"), "an apothecary far out sells superior and supreme healing")
	# The shopkeeper points to a bazaar for a scroll only it sells.
	if not by.city.is_empty():
		var c: Vector2i = by.city[0]
		var want := ""
		for s in Adventure.town_scrolls(st, c, true):
			if int(Adventure.shop_scrolls_in_town(st, c).get(s, 0)) <= 0:
				want = s
				break
		if want != "":
			var from := Vector2i(Vector2(c * MapStream.CHUNK)) - Vector2i(int(st.ox), int(st.oy))
			var said := Adventure.scroll_rumour(Session.state, from, want)
			check(said.contains("grand bazaar") or said.contains("curio shop"), "asked about %s near a city: %s" % [str(Data.spell(want).name), said])
	var nine := Adventure.scroll_rumour(Session.state, Vector2i(3, 3), "wish")
	check(nine.contains("never for sale"), "9th-level scrolls are never for sale")

func uid_of(h: Dictionary, what: String) -> String:
	for e in Inventory.list(h):
		if str(e.get("spell", "")) == what:
			return str(e.uid)
	return ""

func knows_any(c: Dictionary, sid: String) -> bool:
	return c.casting.any(func(e): return sid in e.get("spells", []))
