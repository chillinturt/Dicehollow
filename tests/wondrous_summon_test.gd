extends Node
## Wondrous items III, summons and spellwork (armory chat 13): figurines, horns, bags, elementals, the efreeti bottle,
## the iron flask, candles, beans, crystal balls, the cubic gate, the deck of illusions, the horn of blasting, prayer
## beads, the robes, the mirror of life trapping, the amulet of the planes and the well of many worlds.
## Run: Godot --headless --path . res://tests/wondrous_summon_test.tscn   (exit code 1 on failure)

const WM := preload("res://scripts/core/wondrous_summons.gd")

var fails := 0
var passes := 0

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
		print("  ok   ", what)
	else:
		fails += 1
		print("  FAIL ", what)

func premade(name_part: String) -> Dictionary:
	for p in CharacterStore.premades():
		if str(p.name).contains(name_part):
			return p.duplicate(true)
	return {}

func uid_of(h: Dictionary, id: String) -> String:
	for e in Inventory.list(h):
		if str(e.id) == id:
			return str(e.uid)
	return ""

## A sheet holding the given items (worn and attuned where they can be).
func armed(ids: Array, who := "Brannoc") -> Dictionary:
	var ch := premade(who)
	for e in Inventory.list(ch):
		e.erase("eq")
		e.erase("att")
	for id in ids:
		Inventory.add(ch, str(id), 1, {"eq": true, "att": true})
	Inventory.sync_equipment(ch)
	return ch

func _fight(ids: Array, who := "Brannoc") -> Array:
	var state := EngineBase.new_state(40, 20)
	var eng := CombatEngine.new(state)
	var hero := CombatantFactory.from_character("p1", armed(ids, who), 1)
	hero.pos = Vector2i(4, 8)
	hero.armor_unproficient = false
	state.combatants[hero.id] = hero
	return [eng, hero]

func _foe(eng: CombatEngine, id: String, mid: String, x := 5, y := 8) -> Dictionary:
	var m := CombatantFactory.from_monster(id, mid)
	m.pos = Vector2i(x, y)
	eng.s.combatants[m.id] = m
	return m

func _wm(uid: String, kind: String) -> String:
	return "inv:wm:%s:%s" % [uid, kind]

func _act(eng: CombatEngine, c: Dictionary, aid: String) -> Dictionary:
	for a in eng.get_actions(c):
		if str(a.id) == aid:
			return a
	return {}

func _log_has(eng: CombatEngine, frag: String) -> bool:
	for l in eng.s.get("log", []):
		if str(l).contains(frag):
			return true
	return false

func _chg(h: Dictionary, uid: String) -> int:
	return int(Inventory.find(h, uid).get("charges", -1))

func _made(eng: CombatEngine, key: String, val: String) -> Array:
	return eng.all_combatants().filter(func(o): return str(o.get(key, "")) == val and not o.get("dead", false) and not o.get("gone", false))

func _objs(eng: CombatEngine, k: String) -> Array:
	return MapObjects.list(eng.s).filter(func(o): return str(o.get("k", "")) == k)

func _ready() -> void:
	_data()
	_figurines()
	_horn_and_bag()
	_elementals()
	_efreeti()
	_iron_flask()
	_candles()
	_archmagi()
	_beans()
	_crystal_ball()
	_planes()
	_illusions()
	_blasting()
	_beads()
	_robes()
	_mirror()
	print("== %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ================================================================ data

const ITEMS := ["figurine_bronze_griffon", "figurine_ebony_fly", "figurine_golden_lions", "figurine_ivory_goat_traveling", "figurine_ivory_goat_travail",
	"figurine_ivory_goat_terror", "figurine_marble_elephant", "figurine_obsidian_steed", "figurine_onyx_dog", "figurine_serpentine_owl", "figurine_silver_raven",
	"horn_of_valhalla_silver", "horn_of_valhalla_brass", "horn_of_valhalla_bronze", "horn_of_valhalla_iron", "bag_of_tricks_gray", "bag_of_tricks_rust",
	"bag_of_tricks_tan", "bowl_of_commanding_water_elementals", "brazier_of_commanding_fire_elementals", "censer_of_controlling_air_elementals",
	"stone_of_controlling_earth_elementals", "elemental_gem_blue_sapphire", "elemental_gem_yellow_diamond", "elemental_gem_red_corundum",
	"elemental_gem_emerald", "efreeti_bottle", "iron_flask", "candle_of_invocation_lg", "candle_of_invocation_ng", "candle_of_invocation_cg",
	"candle_of_invocation_ln", "candle_of_invocation_n", "candle_of_invocation_cn", "candle_of_invocation_le", "candle_of_invocation_ne",
	"candle_of_invocation_ce", "bag_of_beans", "crystal_ball", "crystal_ball_of_mind_reading", "crystal_ball_of_telepathy", "crystal_ball_of_true_seeing",
	"cubic_gate", "deck_of_illusions", "horn_of_blasting", "necklace_of_prayer_beads", "robe_of_scintillating_colors", "robe_of_stars",
	"robe_of_useful_items", "robe_of_the_archmagi_white", "robe_of_the_archmagi_gray", "robe_of_the_archmagi_black", "mirror_of_life_trapping",
	"amulet_of_the_planes", "well_of_many_worlds"]

func _data() -> void:
	print("== data")
	var missing := 0
	for id in ITEMS:
		if Data.item(id).is_empty():
			missing += 1
			print("    missing ", id)
	check(missing == 0, "all %d items exist" % ITEMS.size())
	var bad := 0
	for id in ITEMS:
		var d := Data.item(id)
		if str(d.get("desc", "")) == "" or not str(d.get("rarity", "")) in Inventory.RARITIES:
			bad += 1
			print("    bad desc/rarity ", id)
		var fx: Dictionary = d.get("effects", {})
		for cs in fx.get("casts", []):
			if Data.spell(str(cs.spell)).is_empty():
				bad += 1
		var sl := str(d.get("slot", ""))
		if sl != "" and not Inventory.SLOT_MAX.has(sl):
			bad += 1
			print("    bad slot ", sl, " on ", id)
		var mid := str(fx.get("fig", {}).get("mid", fx.get("elem", {}).get("mid", "")))
		if mid != "" and Data.monster(mid).is_empty():
			bad += 1
			print("    missing monster ", mid, " for ", id)
		for m in fx.get("tricks", []):
			if Data.monster(str(m)).is_empty():
				bad += 1
				print("    missing bag beast ", m)
	check(bad == 0, "descriptions, rarities, slots and every creature they call are sound")
	for m in ["efreeti", "mummy_lord", "pink_toad", "shrieker", "nightmare", "giant_fly", "ivory_goat_terror"]:
		check(not Data.monster(m).is_empty(), "the bestiary has %s" % m)
	for b in WM.BEADS.values():
		for sl in b[1]:
			check(not Data.spell(str(sl[0])).is_empty(), "prayer bead spell %s exists" % sl[0])
	check("mummy_lord" in EncounterBuilder.NOT_WILD and "pink_toad" in EncounterBuilder.NOT_WILD, "bean creatures never wander in as encounters")

# ================================================================ figurines

func _figurines() -> void:
	print("== figurines of wondrous power")
	var r := _fight(["figurine_bronze_griffon"])
	var eng: CombatEngine = r[0]
	var hero: Dictionary = r[1]
	var uid := uid_of(hero, "figurine_bronze_griffon")
	var a := _act(eng, hero, _wm(uid, "figurine"))
	check(not a.is_empty() and a.get("enabled", true), "the griffon figurine can be thrown")
	check(eng.execute(hero.id, _wm(uid, "figurine"), {"cell": Vector2i(8, 8)}), "thrown, it becomes a griffon")
	var gr: Array = _made(eng, "fig_uid", uid)
	check(gr.size() == 1 and str(gr[0].get("monster_id", "")) == "griffon", "a griffon is on the map")
	var g: Dictionary = gr[0] if not gr.is_empty() else {}
	check(str(g.get("team", "")) == str(hero.team) and int(g.get("owner", 0)) == int(hero.owner) and str(g.get("summoner", "")) == str(hero.id), "it is friendly and answers to its owner")
	check(not g.get("ai", false), "it obeys orders (its owner plays it)")
	# It obeys: told to attack a foe, it does.
	var gob := _foe(eng, "gob", "goblin", 9, 9)
	eng.start_combat()
	var atk := ""
	for x in eng.get_actions(g):
		if str(x.get("kind", "")) == "attack" or str(x.get("cat", "")) == "attack":
			atk = str(x.id)
			break
	check(atk != "", "the griffon has attacks to be ordered to make")
	var hp0 := int(gob.hp)
	var tries := 0
	while atk != "" and int(gob.hp) == hp0 and tries < 6 and eng.alive(gob):
		eng.s.turn = (eng.s.order as Array).find(g.id)
		g.turn = eng.new_turn(g)
		eng.execute(g.id, atk, {"targets": [gob.id]})
		tries += 1
	var aa := _act(eng, g, atk)
	check(int(gob.hp) < hp0 or not eng.alive(gob), "ordered to attack the goblin, it does (%s %s)" % [aa.get("enabled", "?"), aa.get("reason", "")])
	check(not _act(eng, hero, _wm(uid, "figurine")).get("enabled", true), "the figurine can't be thrown again while the griffon is out")
	# Turning it back into a figurine.
	eng.end_combat() if eng.has_method("end_combat") else null
	eng.s.in_combat = false
	g.pos = Vector2i(5, 8)
	check(eng.execute(hero.id, _wm(uid, "figurine_back"), {}), "touched and told the word, it shrinks back")
	check(_made(eng, "fig_uid", uid).is_empty(), "the griffon is gone from the map")
	var a2 := _act(eng, hero, _wm(uid, "figurine"))
	check(not a2.get("enabled", true) and str(a2.get("reason", "")).contains("Not for another"), "then it waits 5 days: %s" % a2.get("reason", ""))
	# Golden lions: a pair, each with its own week.
	r = _fight(["figurine_golden_lions"])
	eng = r[0]
	hero = r[1]
	uid = uid_of(hero, "figurine_golden_lions")
	check(eng.execute(hero.id, _wm(uid, "figurine"), {"cell": Vector2i(8, 8)}) and eng.execute(hero.id, _wm(uid, "figurine"), {"cell": Vector2i(8, 10)}), "both golden lions can be thrown")
	check(_made(eng, "fig_uid", uid).size() == 2, "two lions on the map")
	# The ebony fly can't attack; the onyx dog sees the invisible.
	r = _fight(["figurine_ebony_fly", "figurine_onyx_dog"])
	eng = r[0]
	hero = r[1]
	eng.execute(hero.id, _wm(uid_of(hero, "figurine_ebony_fly"), "figurine"), {"cell": Vector2i(8, 8)})
	eng.execute(hero.id, _wm(uid_of(hero, "figurine_onyx_dog"), "figurine"), {"cell": Vector2i(8, 10)})
	var fly: Array = _made(eng, "fig_uid", uid_of(hero, "figurine_ebony_fly"))
	var dog: Array = _made(eng, "fig_uid", uid_of(hero, "figurine_onyx_dog"))
	check(not fly.is_empty() and fly[0].get("no_attack", false), "the giant fly carries but doesn't fight")
	check(not dog.is_empty() and WM.sees_invisible(dog[0]), "the onyx dog sees invisible things")
	# Goat of terror: its horns become weapons.
	r = _fight(["figurine_ivory_goat_terror"])
	eng = r[0]
	hero = r[1]
	uid = uid_of(hero, "figurine_ivory_goat_terror")
	eng.execute(hero.id, _wm(uid, "figurine"), {"cell": Vector2i(5, 8)})
	check(eng.execute(hero.id, _wm(uid, "goat_horn"), {}) and uid_of(hero, "weapon_plus_1") != "", "a horn twisted from the goat of terror becomes a +1 lance")
	# Goat of traveling: 24 charges, one an hour.
	r = _fight(["figurine_ivory_goat_traveling"])
	eng = r[0]
	hero = r[1]
	uid = uid_of(hero, "figurine_ivory_goat_traveling")
	check(_chg(hero, uid) == 24, "the goat of traveling has 24 charges")
	eng.execute(hero.id, _wm(uid, "figurine"), {"cell": Vector2i(5, 8)})
	eng.pass_time(WM.HOUR * 2 + 10)
	var goat: Array = _made(eng, "fig_uid", uid)
	if not goat.is_empty():
		goat[0].pos = Vector2i(5, 8)
		eng.execute(hero.id, _wm(uid, "figurine_back"), {})
	check(_chg(hero, uid) == 21, "three hours (or parts of one) as a goat spend 3 charges: %d left" % _chg(hero, uid))

# ================================================================ horn of valhalla, bag of tricks

func _horn_and_bag() -> void:
	print("== horn of valhalla, bag of tricks")
	var r := _fight(["horn_of_valhalla_silver", "bag_of_tricks_gray"])
	var eng: CombatEngine = r[0]
	var hero: Dictionary = r[1]
	var uid := uid_of(hero, "horn_of_valhalla_silver")
	check(eng.execute(hero.id, _wm(uid, "valhalla"), {}), "the silver horn is blown")
	var ein: Array = eng.all_combatants().filter(func(o): return str(o.get("name", "")).begins_with("Einherjar"))
	check(ein.size() >= 2 and ein.size() <= 8, "2d4 einherjar answer: %d" % ein.size())
	check(ein.all(func(o): return str(o.team) == str(hero.team)), "they fight for whoever blew the horn")
	check(not _act(eng, hero, _wm(uid, "valhalla")).get("enabled", true), "the horn can't be blown again for 7 days")
	# Iron horn, blown by someone without martial weapons: the warriors turn on them.
	var r2 := _fight(["horn_of_valhalla_iron"], "Quill")
	var eng2: CombatEngine = r2[0]
	var q: Dictionary = r2[1]
	eng2.execute(q.id, _wm(uid_of(q, "horn_of_valhalla_iron"), "valhalla"), {})
	var ein2: Array = eng2.all_combatants().filter(func(o): return str(o.get("name", "")).begins_with("Einherjar"))
	check(not ein2.is_empty() and ein2.all(func(o): return str(o.team) == "enemy"), "an iron horn blown by someone without martial weapons: the einherjar attack")
	# Bag of tricks.
	var bu := uid_of(hero, "bag_of_tricks_gray")
	check(eng.execute(hero.id, _wm(bu, "tricks"), {"cell": Vector2i(7, 8)}), "a fuzzy ball is thrown from the bag")
	var pet: Array = _made(eng, "tricks_uid", bu)
	check(pet.size() == 1 and str(pet[0].team) == str(hero.team), "it becomes a friendly beast: %s" % (pet[0].name if not pet.is_empty() else "none"))
	check(_chg(hero, bu) == 2, "two balls left today")
	check(not _act(eng, hero, _wm(bu, "tricks_order")).is_empty(), "the beast can be given orders with a bonus action")

# ================================================================ elementals

func _elementals() -> void:
	print("== commanding elementals")
	var r := _fight(["brazier_of_commanding_fire_elementals", "elemental_gem_emerald"])
	var eng: CombatEngine = r[0]
	var hero: Dictionary = r[1]
	var uid := uid_of(hero, "brazier_of_commanding_fire_elementals")
	check(eng.execute(hero.id, _wm(uid, "elemental"), {"cell": Vector2i(8, 8)}), "the brazier calls a fire elemental")
	var el: Array = eng.all_combatants().filter(func(o): return str(o.get("monster_id", "")) == "fire_elemental")
	check(el.size() == 1 and str(el[0].team) == str(hero.team), "it serves its summoner")
	check(str(hero.get("conc", {}).get("spell", "")) == "conjure_elemental", "while they concentrate")
	check(not _act(eng, hero, _wm(uid, "elemental")).get("enabled", true), "the brazier works once a day")
	eng.end_concentration(hero)
	check(not el.is_empty() and str(el[0].team) == "enemy" and eng.alive(el[0]), "concentration broken: the elemental breaks free and turns on them")
	# A gem breaks.
	var gu := uid_of(hero, "elemental_gem_emerald")
	eng.execute(hero.id, _wm(gu, "elemental"), {"cell": Vector2i(8, 12)})
	check(Inventory.find(hero, gu).is_empty(), "an elemental gem is used up")
	check(eng.all_combatants().any(func(o): return str(o.get("monster_id", "")) == "water_elemental"), "the emerald frees a water elemental")

# ================================================================ efreeti bottle

func _efreeti() -> void:
	print("== efreeti bottle")
	var r := _fight(["efreeti_bottle"])
	var eng: CombatEngine = r[0]
	var hero: Dictionary = r[1]
	var uid := uid_of(hero, "efreeti_bottle")
	var e := Inventory.find(hero, uid)
	e.ef_mode = "serve"
	check(eng.execute(hero.id, _wm(uid, "efreeti"), {"cell": Vector2i(8, 8)}), "the stopper is pulled")
	var ef: Array = _made(eng, "ef_uid", uid)
	check(ef.size() == 1 and str(ef[0].team) == str(hero.team), "the efreeti serves for an hour")
	# Wishes.
	var r2 := _fight(["efreeti_bottle"])
	var eng2: CombatEngine = r2[0]
	var h2: Dictionary = r2[1]
	var u2 := uid_of(h2, "efreeti_bottle")
	Inventory.find(h2, u2).ef_mode = "wish"
	Inventory.find(h2, u2).erase("ef_n")
	eng2.execute(h2.id, _wm(u2, "efreeti"), {"cell": Vector2i(8, 8)})
	var e2 := Inventory.find(h2, u2)
	check(int(e2.get("wishes", 0)) == 3, "a grateful efreeti grants three wishes")
	check(eng2.execute(h2.id, _wm(u2, "efreeti_wish"), {"opts": {"spell": "fireball"}}) and str(h2.get("wish_spell", "")) == "fireball", "a wish copies a spell")
	Inventory.spend_wish(eng2, h2)
	check(int(Inventory.find(h2, u2).get("wishes", 0)) == 2, "casting it spends a wish")

# ================================================================ iron flask

func _iron_flask() -> void:
	print("== iron flask")
	var r := _fight(["iron_flask"])
	var eng: CombatEngine = r[0]
	var hero: Dictionary = r[1]
	var uid := uid_of(hero, "iron_flask")
	var gob := _foe(eng, "gob", "goblin", 8, 8)
	eng.execute(hero.id, _wm(uid, "flask_trap"), {"targets": [gob.id]})
	check(not Inventory.find(hero, uid).get("held", null) is Dictionary and eng.alive(gob), "a goblin belongs to this plane: the flask can't take it")
	var trapped := false
	for i in 25:
		var imp := _foe(eng, "imp%d" % i, "imp", 10, 8)
		hero.turn = eng.new_turn(hero)
		eng.execute(hero.id, _wm(uid, "flask_trap"), {"targets": [imp.id]})
		if Inventory.find(hero, uid).get("held", null) is Dictionary:
			trapped = eng.C(imp.id).is_empty() or eng.C(imp.id).get("gone", false) or eng.C(imp.id).get("dead", false)
			break
		eng.s.combatants.erase(imp.id)
	check(trapped, "the Iron Flask traps a fiend (an imp)")
	var held = Inventory.find(hero, uid).get("held", {})
	check(held is Dictionary and str(held.get("mid", "")) == "imp", "the flask holds the imp")
	check(not _act(eng, hero, _wm(uid, "flask_free")).is_empty(), "it can be let out again")
	hero.turn = eng.new_turn(hero)
	check(eng.execute(hero.id, _wm(uid, "flask_free"), {"cell": Vector2i(6, 8)}), "unstoppered")
	var out := eng.all_combatants().filter(func(o): return str(o.get("monster_id", "")) == "imp" and o.has("flask_until"))
	check(out.size() == 1 and str(out[0].team) == str(hero.team), "the imp obeys for an hour")
	eng.pass_time(WM.HOUR + 5)
	check(out.size() == 1 and str(out[0].team) == "enemy", "its hour up, the evil imp turns on the party")

# ================================================================ candles of invocation

func _candles() -> void:
	print("== candles of invocation")
	var r := _fight(["candle_of_invocation_lg"])
	var eng: CombatEngine = r[0]
	var hero: Dictionary = r[1]
	check(str(hero.get("alignment", "")) == "lg", "Brannoc is lawful good")
	var uid := uid_of(hero, "candle_of_invocation_lg")
	var foe := _foe(eng, "orc", "orc", 6, 8)
	foe.alignment = "ce"
	check(not WM.candle_adv(eng, hero), "no advantage before the candle is lit")
	check(eng.execute(hero.id, _wm(uid, "candle"), {}), "the candle is lit")
	check(WM.candle_adv(eng, hero), "a lawful good creature in its light has advantage")
	check(eng.attack_advantage(hero, foe, true) > 0, "...on attack rolls")
	var ck: Dictionary = eng.ability_check(hero, {"ability": "str", "dc": 10, "label": "Test"})
	check(bool(ck.get("adv", false)), "...on ability checks")
	check(not WM.candle_adv(eng, foe), "a chaotic evil orc next to it gets nothing")
	var ally := CombatantFactory.from_character("p2", premade("Tamsin"), 1)
	ally.pos = Vector2i(5, 9)
	eng.s.combatants[ally.id] = ally
	check(not WM.candle_adv(eng, ally), "a lawful neutral ally doesn't match a lawful good candle")
	ally.alignment = "lg"
	ally.pos = Vector2i(30, 9)
	check(not WM.candle_adv(eng, ally), "out of the 30-foot light, no advantage")
	# A cleric of its alignment casts 1st-level spells with no slot.
	var free := false
	for a in eng.get_actions(hero):
		if str(a.get("free_res", "")) == "candle":
			free = true
	check(free, "the cleric's 1st-level spells cost no slot in its light")
	# Snuffed: the time left is kept.
	eng.pass_time(WM.HOUR)
	check(eng.execute(hero.id, _wm(uid, "candle"), {}) and not WM.candle_adv(eng, hero), "snuffed, the advantage goes")
	check(int(Inventory.find(hero, uid).get("burn", 0)) <= WM.CANDLE_ROUNDS - WM.HOUR, "an hour of its 4 hours is gone")
	eng.execute(hero.id, _wm(uid, "candle"), {})
	eng.pass_time(WM.CANDLE_ROUNDS)
	check(Inventory.find(hero, uid).is_empty(), "burnt down, the candle is gone")
	# A candle's gate.
	var r2 := _fight(["candle_of_invocation_lg"])
	var e2: CombatEngine = r2[0]
	var h2: Dictionary = r2[1]
	check(not e2.execute(h2.id, _wm(uid_of(h2, "candle_of_invocation_lg"), "candle_gate"), {"opts": {"plane": "hells"}, "cell": Vector2i(7, 8)}), "a gate to a sealed plane won't open")
	check(e2.execute(h2.id, _wm(uid_of(h2, "candle_of_invocation_lg"), "candle_gate"), {"opts": {"plane": "feywild"}, "cell": Vector2i(7, 8)}), "the candle opens a gate to the Feywild")
	check(_objs(e2, "planar_gate").size() == 1 and uid_of(h2, "candle_of_invocation_lg") == "", "a portal stands there and the candle is used up")

# ================================================================ robe of the archmagi

func _archmagi() -> void:
	print("== robe of the archmagi")
	var wiz := premade("Tamsin")
	var white := Inventory.add({"inventory": []}, "robe_of_the_archmagi_white", 1)
	var gray := Inventory.add({"inventory": []}, "robe_of_the_archmagi_gray", 1)
	var black := Inventory.add({"inventory": []}, "robe_of_the_archmagi_black", 1)
	var info := Inventory.sheet_info(wiz)
	check(str(Rules.alignment_code(info.get("alignment", ""))) == "ln", "Tamsin is lawful neutral")
	var why := Inventory.attune_problem({"inventory": []}, white, info)
	check(why.contains("good"), "the white robe refuses a lawful neutral wizard: %s" % why)
	check(Inventory.attune_problem({"inventory": []}, black, info) != "", "so does the black")
	check(Inventory.attune_problem({"inventory": []}, gray, info) == "", "the gray robe takes her")
	check(Inventory.attune_problem({"inventory": []}, gray, Inventory.sheet_info(premade("Grukka"))) != "", "a fighter can't attune to any of them")
	check(Inventory.attune_problem({"inventory": []}, white, Inventory.sheet_info(premade("Quill"))) == "", "a neutral good wizard wears the white")
	# Worn and attuned: AC 15 + Dex, +2 spell DC and attack, advantage on saves against magic.
	var base := Rules.derive(wiz)
	var w2 := armed(["robe_of_the_archmagi_gray"], "Tamsin")
	w2.equipment = {"armor": "", "shield": false, "weapons": ["dagger"]}
	for e in Inventory.list(w2):
		if Data.item(str(e.id)).get("kind", "") == "armor":
			e.erase("eq")
	Inventory.sync_equipment(w2)
	var st := Rules.derive(w2)
	check(int(st.ac) == 15 + int(st.mods.dex) and str(st.get("ac_note", "")).contains("Archmagi"), "unarmored AC 15 + Dex: %d (%s)" % [int(st.ac), st.get("ac_note", "")])
	var dc0 := 0
	var dc1 := 0
	for ce in base.get("casting", []):
		if str(ce.get("class", "")) == "wizard":
			dc0 = int(ce.dc)
	for ce in st.get("casting", []):
		if str(ce.get("class", "")) == "wizard":
			dc1 = int(ce.dc)
	check(dc1 == dc0 + 2 and dc0 > 0, "spell save DC rises by 2: %d -> %d" % [dc0, dc1])
	check(st.tags.has("magic_resistance"), "advantage on saves against magic")

# ================================================================ bag of beans

func _beans() -> void:
	print("== bag of beans")
	var r := _fight(["bag_of_beans"])
	var eng: CombatEngine = r[0]
	var hero: Dictionary = r[1]
	var uid := uid_of(hero, "bag_of_beans")
	var n0 := _chg(hero, uid)
	check(n0 >= 3 and n0 <= 12, "the bag holds 3d4 beans: %d" % n0)
	# Adventure-style: rolled at once.
	eng.dm_choose = false
	var clock0 := int(eng.s.get("clock", 0))
	Dice.rig(100, [30])   # the statue: a random result could start a fight and upset the plantings below
	check(eng.execute(hero.id, _wm(uid, "bean_plant"), {"cell": Vector2i(5, 9)}), "a bean is planted and watered")
	check(_log_has(eng, "The bean sprouts"), "a minute later it sprouts (rolled)")
	check(int(eng.s.clock) >= clock0 + WM.MINUTE, "a minute passes")
	check(_chg(hero, uid) == n0 - 1, "one bean fewer")
	# Every result works.
	for row in WM.BEANS:
		var rr := _fight([])
		var e2: CombatEngine = rr[0]
		var h2: Dictionary = rr[1]
		WM.resolve_bean(e2, str(h2.id), Vector2i(20, 10), str(row[1]))
		check(_log_has(e2, "The bean sprouts"), "bean result '%s' plays out" % row[1])
	# A few results in detail.
	var r3 := _fight([])
	var e3: CombatEngine = r3[0]
	WM.resolve_bean(e3, "p1", Vector2i(20, 10), "pyramid")
	check(e3.all_combatants().any(func(o): return str(o.get("monster_id", "")) == "mummy_lord"), "the pyramid holds a mummy lord")
	check(e3.cell(Vector2i(14, 10)) == EngineBase.WALL, "its walls rise")
	WM.resolve_bean(e3, "p1", Vector2i(5, 3), "toads")
	var toads := e3.all_combatants().filter(func(o): return o.get("pink_toad", false))
	check(toads.size() >= 9 and toads.size() <= 12, "1d4 + 8 pink toads: %d" % toads.size())
	var hz: Dictionary = r3[1]
	toads[0].pos = Vector2i(5, 8)   # one hops over to Brannoc
	var ta := _act(e3, hz, "inv:wm:-:toad")
	if not ta.is_empty():
		seed(2)   # which monster the toad turns into comes from the global dice
		check(e3.execute(hz.id, "inv:wm:-:toad", {"targets": [toads[0].id]}) and e3.all_combatants().any(func(o): return o.get("pink_puff", false)), "a touched toad turns into a monster")
	else:
		check(false, "touching a toad is offered next to one (%s by %s)" % [hz.pos, toads[0].pos])
	# DM-run game: the DM chooses.
	eng.dm_choose = true
	hero.turn = eng.new_turn(hero)
	Inventory.find(hero, uid).charges = 12   # a bag of 3 or 4 beans would run out below
	check(eng.execute(hero.id, _wm(uid, "bean_plant"), {"cell": Vector2i(4, 9)}), "planted in a DM's game")
	var wait: Array = eng.s.get("bean_wait", [])
	check(wait.size() == 1, "the DM is asked what grows")
	check(not _act(eng, hero, _wm(uid, "bean_plant")).get("enabled", true), "no more planting until the DM answers")
	check(WM.dm_bean(eng, str(wait[0].id), 3), "the DM picks the statue")
	check(MapObjects.list(eng.s).any(func(o): return str(o.get("name", "")).begins_with("Statue of")), "a jeering statue of the planter rises")
	eng.execute(hero.id, _wm(uid, "bean_plant"), {"cell": Vector2i(3, 9)})
	Dice.rig(100, [30])
	check(WM.dm_bean(eng, str(eng.s.bean_wait[0].id), -1) and eng.s.bean_wait.is_empty(), "or rolls for it")
	# In a fight, it comes up 10 rounds later.
	eng.dm_choose = false
	_foe(eng, "gob", "goblin", 30, 18)
	eng.start_combat()
	var lines0: int = eng.s.log.size()
	eng.s.turn = (eng.s.order as Array).find(hero.id)
	hero.turn = eng.new_turn(hero)
	hero.turn = eng.new_turn(hero)
	eng.execute(hero.id, _wm(uid, "bean_plant"), {"cell": Vector2i(3, 7)})
	check(not eng.s.get("bean_due", []).is_empty(), "planted in a fight, it stirs and waits a minute")
	eng.s.clock = int(eng.s.clock) + WM.MINUTE
	WM.tick(eng)
	check(eng.s.get("bean_due", []).is_empty() and eng.s.log.slice(lines0).any(func(l): return str(l).contains("The bean sprouts")), "10 rounds later, it sprouts")
	# Dumped out: the beans explode.
	var r4 := _fight(["bag_of_beans"])
	var e4: CombatEngine = r4[0]
	var h4: Dictionary = r4[1]
	var hp0 := int(h4.hp)
	check(e4.execute(h4.id, _wm(uid_of(h4, "bag_of_beans"), "bean_dump"), {}) and int(h4.hp) < hp0 and uid_of(h4, "bag_of_beans") == "", "dumped out, the beans burst into flame and the bag is gone")

# ================================================================ crystal ball

func _crystal_ball() -> void:
	print("== crystal balls")
	var r := _fight(["crystal_ball_of_telepathy"])
	var eng: CombatEngine = r[0]
	var hero: Dictionary = r[1]
	eng.s.fog = {"mode": "hard", "shared": false, "range": 0}
	for y in 20:
		eng.set_cell(Vector2i(15, y), EngineBase.WALL)
	var ally := CombatantFactory.from_character("p2", premade("Tamsin"), 1)
	ally.pos = Vector2i(30, 8)
	eng.s.combatants[ally.id] = ally
	var gob := _foe(eng, "gob", "goblin", 31, 9)
	var uid := uid_of(hero, "crystal_ball_of_telepathy")
	var v0 := Fog.vision(eng, hero)
	check(v0[8 * 40 + 31] == 0, "the far side of the wall is out of Brannoc's sight")
	var a := _act(eng, hero, _wm(uid, "scry"))
	check(not a.is_empty() and (a.get("choices", []) as Array).any(func(ch): return str(ch[0]) == str(ally.id)), "the ball offers people to scry")
	check(eng.execute(hero.id, _wm(uid, "scry"), {"opts": {"target": str(ally.id)}}), "Brannoc scries Tamsin (willing)")
	var views := WM.scry_views(eng, hero)
	check(views.size() == 1 and views[0][0] == ally.pos, "an invisible sensor follows her")
	check(str(hero.conc.get("spell", "")) == "scrying", "the scrying is held by concentration")
	var view := Fog.view_for(eng, 1)
	check(Fog.cell_visible(view, eng, Vector2i(31, 9)), "the scryer sees through the sensor: the fog lifts round it")
	check(Fog.sees(view, eng, gob), "...and the goblin beside her is seen")
	ally.pos = Vector2i(30, 15)
	check(WM.scry_views(eng, hero)[0][0] == Vector2i(30, 15), "the sensor moves with her")
	check(WM.sensors(eng.s).size() == 1, "the map knows where the sensor is (drawn for the DM and the scryer)")
	check(not WM.sees_invisible(gob), "an ordinary goblin can't see the sensor")
	# Telepathy ball: suggestion through the sensor, once a day.
	ally.pos = Vector2i(30, 8)
	var sg := _act(eng, hero, _wm(uid, "scry_suggest"))
	check(not sg.is_empty() and sg.get("enabled", true), "the ball of telepathy can whisper a suggestion")
	eng.execute(hero.id, _wm(uid, "scry_suggest"), {"opts": {"target": str(gob.id)}})
	check(not _act(eng, hero, _wm(uid, "scry_suggest")).get("enabled", true), "once a day")
	check(eng.execute(hero.id, _wm(uid, "scry_end"), {}) and WM.scry_views(eng, hero).is_empty(), "letting the scrying go removes the sensor")
	# Not in a fight.
	eng.start_combat()
	check(not _act(eng, hero, _wm(uid, "scry")).get("enabled", true), "scrying takes 10 minutes: not in a fight")

# ================================================================ planes

func _planes() -> void:
	print("== cubic gate, amulet of the planes, well of many worlds")
	var r := _fight(["cubic_gate", "amulet_of_the_planes", "well_of_many_worlds"])
	var eng: CombatEngine = r[0]
	var hero: Dictionary = r[1]
	var cu := uid_of(hero, "cubic_gate")
	check(not eng.execute(hero.id, _wm(cu, "cube_gate"), {"opts": {"plane": "fire"}, "cell": Vector2i(7, 8)}) and _chg(hero, cu) == 3, "the Elemental Plane of Fire is sealed: no charge spent")
	check(eng.execute(hero.id, _wm(cu, "cube_gate"), {"opts": {"plane": "underdark"}, "cell": Vector2i(7, 8)}) and _chg(hero, cu) == 2, "a gate to the Underdark opens for a charge")
	var gates := _objs(eng, "planar_gate")
	check(gates.size() == 1 and str(gates[0].to) == "underdark" and Realms.is_crossing(gates[0]), "the portal is a crossing the party can step through")
	check(not Realms.actions(eng, hero, gates[0]).is_empty(), "walking up to it offers to step through")
	eng.pass_time(WM.MINUTE + 1)
	check(_objs(eng, "planar_gate").is_empty(), "a minute later it closes")
	check(eng.execute(hero.id, _wm(cu, "cube_shift"), {"opts": {"plane": "feywild"}}) and eng.s.get("plane_trip", {}).get("to", "") == "feywild", "plane shift sends the party to the Feywild (Session moves them)")
	eng.s.erase("plane_trip")
	var foe := _foe(eng, "gob", "goblin", 5, 8)
	var sent := false
	for i in 10:
		if _chg(hero, cu) <= 0:
			Inventory.find(hero, cu).charges = 3
		hero.turn = eng.new_turn(hero)
		eng.execute(hero.id, _wm(cu, "cube_banish"), {"opts": {"plane": "shadowfell"}, "targets": [foe.id]})
		if eng.C(foe.id).is_empty() or eng.C(foe.id).get("gone", false):
			sent = true
			break
	check(sent, "a creature touched with the cube can be sent away")
	# Amulet.
	var au := uid_of(hero, "amulet_of_the_planes")
	check(not eng.execute(hero.id, _wm(au, "planes"), {"opts": {"plane": "abyss"}}), "the Abyss is sealed")
	hero.turn = eng.new_turn(hero)
	eng.execute(hero.id, _wm(au, "planes"), {"opts": {"plane": "underdark"}})
	check(eng.s.get("plane_trip", null) is Dictionary, "the amulet carries the party off (wherever the check sends them)")
	eng.s.erase("plane_trip")
	# Well.
	var wu := uid_of(hero, "well_of_many_worlds")
	check(eng.execute(hero.id, _wm(wu, "well"), {"cell": Vector2i(4, 9)}), "the well is unfolded")
	var wg := _objs(eng, "planar_gate").filter(func(o): return str(o.get("well_cid", "")) == str(hero.id))
	check(wg.size() == 1 and str(wg[0].to) in ["feywild", "underdark"] and uid_of(hero, "well_of_many_worlds") == "", "a portal to another realm opens; the cloth is on the ground")
	WM.gate_used(eng, wg[0])
	var back := Inventory.find(hero, uid_of(hero, "well_of_many_worlds"))
	check(not back.is_empty() and int(back.get("wcool", 0)) > int(eng.s.clock), "stepped through, it comes back folded, resting 1d8 hours")
	var r2 := _fight(["well_of_many_worlds"])
	r2[0].execute(r2[1].id, _wm(uid_of(r2[1], "well_of_many_worlds"), "well"), {"cell": Vector2i(4, 9)})
	check(r2[0].execute(r2[1].id, "inv:wm:-:well_fold", {}) and uid_of(r2[1], "well_of_many_worlds") != "" and _objs(r2[0], "planar_gate").is_empty(), "or folded up again by hand")

# ================================================================ deck of illusions

func _illusions() -> void:
	print("== deck of illusions")
	var r := _fight(["deck_of_illusions"])
	var eng: CombatEngine = r[0]
	var hero: Dictionary = r[1]
	var uid := uid_of(hero, "deck_of_illusions")
	check((Inventory.find(hero, uid).get("cards", []) as Array).size() == 34, "a full deck holds 34 cards")
	check(eng.execute(hero.id, _wm(uid, "illusion_card"), {"cell": Vector2i(10, 8)}), "a card is drawn and thrown")
	check((Inventory.find(hero, uid).get("cards", []) as Array).size() == 33, "it is used up")
	var ill := eng.all_combatants().filter(func(o): return o.get("illusion", false))
	check(not ill.is_empty() and ill.all(func(o): return o.get("no_attack", false)), "the illusion appears and can do no harm")
	var one: Dictionary = ill[0]
	eng.apply_damage(one, [{"amount": 3, "type": "slashing"}], hero, {})
	check(one.get("gone", false) or eng.C(one.id).is_empty(), "struck, it is shown up for an illusion and fades")
	check(not _act(eng, hero, _wm(uid, "illusion_card")).is_empty(), "the deck can still be used")
	var found := {}
	WM.init_entry(found, Data.item("deck_of_illusions"), RandomNumberGenerator.new())
	check((found.get("cards", []) as Array).size() <= 34, "a deck found in a hoard may be missing cards: %d" % (found.get("cards", []) as Array).size())

# ================================================================ horn of blasting

func _blasting() -> void:
	print("== horn of blasting")
	var r := _fight(["horn_of_blasting"])
	var eng: CombatEngine = r[0]
	var hero: Dictionary = r[1]
	var o1 := _foe(eng, "o1", "ogre", 7, 8)
	var hp0 := int(o1.hp)
	check(eng.execute(hero.id, _wm(uid_of(hero, "horn_of_blasting"), "blast"), {"cell": Vector2i(9, 8)}), "the horn is blown")
	check(int(o1.hp) < hp0, "the ogre in the cone takes thunder damage (%d -> %d)" % [hp0, int(o1.hp)])

# ================================================================ prayer beads

func _beads() -> void:
	print("== necklace of prayer beads")
	var r := _fight(["necklace_of_prayer_beads"])
	var eng: CombatEngine = r[0]
	var hero: Dictionary = r[1]
	var uid := uid_of(hero, "necklace_of_prayer_beads")
	var e := Inventory.find(hero, uid)
	check((e.get("beads", []) as Array).size() >= 3 and (e.get("beads", []) as Array).size() <= 6, "1d4 + 2 beads: %d" % (e.get("beads", []) as Array).size())
	e.beads = [{"k": "blessing", "used": false}, {"k": "curing", "used": false}, {"k": "wind_walking", "used": false}]
	var bless := _act(eng, hero, "inv:cast:%s:bless" % uid)
	check(not bless.is_empty() and bless.get("enabled", false) and str(bless.get("cost", "")) == "bonus", "the bead of blessing casts bless as a bonus action")
	check(Inventory.attune_problem({"inventory": []}, Inventory.add({"inventory": []}, "necklace_of_prayer_beads", 1), Inventory.sheet_info(premade("Quill"))) != "", "only a cleric, druid or paladin can attune to it")
	eng.execute(hero.id, "inv:cast:%s:bless" % uid, {"targets": [hero.id], "slot": 1})
	check(e.beads[0].used, "casting it spends the bead until dawn")
	check(not _act(eng, hero, "inv:cast:%s:bless" % uid).get("enabled", true), "the spent bead can't be used again")
	var ww := _act(eng, hero, _wm(uid, "bead_n:wind_walking"))
	check(not ww.is_empty(), "a bead with no automated spell (wind walk) is still offered")
	WM.dawn(e)
	check(not e.beads[0].used, "at dawn the bead is ready again")

# ================================================================ robes

func _robes() -> void:
	print("== robes")
	var r := _fight(["robe_of_scintillating_colors"])
	var eng: CombatEngine = r[0]
	var hero: Dictionary = r[1]
	var uid := uid_of(hero, "robe_of_scintillating_colors")
	var foe := _foe(eng, "gob", "goblin", 6, 8)
	check(eng.execute(hero.id, _wm(uid, "scintillate"), {}), "the robe shimmers")
	check(_chg(hero, uid) == 2 and eng.attack_advantage(foe, hero, true) < 0, "attacks against the wearer have disadvantage")
	# Robe of useful items.
	var r2 := _fight(["robe_of_useful_items"])
	var e2: CombatEngine = r2[0]
	var h2: Dictionary = r2[1]
	var ru := uid_of(h2, "robe_of_useful_items")
	var p: Dictionary = Inventory.find(h2, ru).get("patches", {})
	check(int(p.get("dagger", 0)) == 2 and int(p.get("rope", 0)) == 2, "every robe has two each of the six basic patches")
	var total := 0
	for k in p:
		total += int(p[k])
	check(total >= 16 and total <= 28, "plus 4d4 others: %d patches" % total)
	check(e2.execute(h2.id, _wm(ru, "patch"), {"opts": {"patch": "dagger"}}) and int(Inventory.find(h2, ru).patches.dagger) == 1, "a dagger patch comes off as a dagger")
	Inventory.find(h2, ru).patches["pit"] = 1
	h2.turn = e2.new_turn(h2)
	check(e2.execute(h2.id, _wm(ru, "patch_place"), {"opts": {"patch": "pit"}, "cell": Vector2i(6, 8)}) and e2.cell(Vector2i(6, 8)) == EngineBase.PIT, "a pit patch opens a pit")
	Inventory.find(h2, ru).patches["mastiffs"] = 1
	h2.turn = e2.new_turn(h2)
	e2.execute(h2.id, _wm(ru, "patch_place"), {"opts": {"patch": "mastiffs"}, "cell": Vector2i(6, 10)})
	check(e2.all_combatants().filter(func(o): return str(o.get("monster_id", "")) == "mastiff").size() == 2, "two mastiffs bound up")
	# Robe of stars: magic missile at 5th level.
	var r3 := _fight(["robe_of_stars"])
	var star := false
	for a in r3[0].get_actions(r3[1]):
		if str(a.id).begins_with("inv:cast:%s" % uid_of(r3[1], "robe_of_stars")):
			star = true
	check(star, "the robe of stars throws its stars as magic missile")

# ================================================================ mirror of life trapping

func _mirror() -> void:
	print("== mirror of life trapping")
	var r := _fight(["mirror_of_life_trapping"])
	var eng: CombatEngine = r[0]
	var hero: Dictionary = r[1]
	check(eng.execute(hero.id, _wm(uid_of(hero, "mirror_of_life_trapping"), "mirror_hang"), {"cell": Vector2i(4, 9)}), "the mirror is hung")
	var m: Dictionary = _objs(eng, "life_mirror")[0] if not _objs(eng, "life_mirror").is_empty() else {}
	check(not m.is_empty() and uid_of(hero, "mirror_of_life_trapping") == "", "it hangs on the map")
	check(eng.execute(hero.id, "inv:wm:-:mirror_switch", {}) and m.get("on", false), "its command word wakes it")
	var caught := 0
	for i in 12:
		var g := _foe(eng, "g%d" % i, "goblin", 8 + i % 4, 6 + i / 4)
		WM.watch(eng)
	caught = (m.get("cells", []) as Array).size()
	check(caught > 0, "goblins who see their reflection are drawn in: %d trapped" % caught)
	check(not hero.get("dead", false) and eng.alive(hero), "the mirror's owner isn't taken")
	var a := _act(eng, hero, "inv:wm:-:mirror_free")
	check(not a.is_empty() and (a.get("choices", []) as Array).size() == caught, "each prisoner can be named and freed")
	m.on = false
	eng.execute(hero.id, "inv:wm:-:mirror_free", {"opts": {"cell": "0"}})
	check((m.get("cells", []) as Array).size() == caught - 1, "one steps out")
	MapObjects.damage(eng, m, [{"amount": 6, "type": "bludgeoning"}])
	check(_objs(eng, "life_mirror").is_empty(), "6 bludgeoning (doubled: vulnerable) breaks it")
	check(_log_has(eng, "shatters"), "and the rest spill out")
