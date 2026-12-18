extends Node
## Cursed, sentient and artifacts (armory chat 14): random curses (DM switch) and the attunement lock, sentient items
## and their conflicts, the Bag of Devouring, the talismans, the Sphere of Annihilation, the Deck of Many Things, the
## artifacts (random properties, grafts, alignment, the Books) and the artifact questlines of Adventure mode.
## Run: Godot --headless --path . res://tests/cursed_test.tscn   (exit code 1 on failure)

const CS := preload("res://scripts/core/cursed_sentient.gd")
const AF := preload("res://scripts/core/artifacts.gd")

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

func armed(ids: Array, align := "ln", who := "Brannoc") -> Dictionary:
	var ch := premade(who)
	ch.alignment = align
	for e in Inventory.list(ch):
		e.erase("eq")
		e.erase("att")
	for id in ids:
		Inventory.add(ch, str(id), 1, {"eq": true, "att": true})
	Inventory.sync_equipment(ch)
	return ch

func _fight(ids: Array, align := "ln", who := "Brannoc") -> Array:
	var state := EngineBase.new_state(40, 20)
	var eng := CombatEngine.new(state)
	var hero := CombatantFactory.from_character("p1", armed(ids, align, who), 1)
	hero.pos = Vector2i(4, 8)
	hero.armor_unproficient = false
	state.combatants[hero.id] = hero
	return [eng, hero]

func _foe(eng: CombatEngine, id: String, mid: String, x := 5, y := 8) -> Dictionary:
	var m := CombatantFactory.from_monster(id, mid)
	m.pos = Vector2i(x, y)
	eng.s.combatants[m.id] = m
	return m

func _act(eng: CombatEngine, c: Dictionary, aid: String) -> Dictionary:
	for a in eng.get_actions(c):
		if str(a.id) == aid:
			return a
	return {}

func _act_like(eng: CombatEngine, c: Dictionary, frag: String) -> Dictionary:
	for a in eng.get_actions(c):
		if str(a.id).contains(frag):
			return a
	return {}

func _log_has(eng: CombatEngine, frag: String) -> bool:
	for l in eng.s.get("log", []):
		if str(l).contains(frag):
			return true
	return false

func _af(uid: String, kind: String) -> String:
	return "inv:af:%s:%s" % [uid, kind]

func _ready() -> void:
	_data()
	_random_curses()
	_lock()
	_sentient()
	_bag()
	_talismans()
	_sphere()
	_deck()
	_hand_and_eye()
	_kas_and_orcus()
	_books()
	_quests()
	print("== %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ================================================================ data

const ITEMS := ["bag_of_devouring", "talisman_of_pure_good", "talisman_of_ultimate_evil", "talisman_of_the_sphere", "sphere_of_annihilation",
	"deck_of_many_things", "hand_of_vecna", "eye_of_vecna", "wand_of_orcus", "sword_of_kas", "axe_of_the_dwarvish_lords", "orb_of_dragonkind",
	"book_of_exalted_deeds", "book_of_vile_darkness", "moon_wishes"]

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
		var fx: Dictionary = d.get("effects", {})
		for cs in fx.get("casts", []) + fx.get("daily", []):
			if Data.spell(str(cs.spell)).is_empty():
				bad += 1
				print("    missing spell ", cs.spell, " on ", id)
	check(bad == 0, "every spell the items cast exists")
	for m in ["avatar_of_death", "bone_devil", "death_knight", "knight", "mummy_lord", "adult_red_dragon", "adult_blue_dragon", "zombie", "skeleton"]:
		check(not Data.monster(m).is_empty(), "the bestiary has %s" % m)
	for id in AF.SEATS:
		check(not Data.monster(str(AF.SEATS[id].boss)).is_empty() and AF.is_artifact(Data.item(id)), "%s is an artifact with a guardian" % id)
	var loot := 0
	var shop := 0
	for id in ITEMS:
		var d := Data.item(id)
		if AF.is_artifact(d) and Inventory.lootable(d):
			loot += 1
		if AF.is_artifact(d) and str(d.get("rarity", "")) in Inventory.RARITIES:
			shop += 1
	check(loot == 0, "no artifact is random loot")
	check(shop == 0, "no artifact can be stocked (its rarity isn't a shop rarity)")
	check(Inventory.lootable(Data.item("bag_of_devouring")) and Data.item("bag_of_devouring").get("cursed", false), "a Bag of Devouring can turn up as loot, and it is cursed")

# ================================================================ random curses

func _random_curses() -> void:
	print("== random curses (DM switch)")
	var rng := RandomNumberGenerator.new()
	rng.seed = 14
	CS.random_curses_on = false
	var n_off := 0
	for i in 400:
		if Inventory.make_magic(rng, "cloak_of_protection").has("curse"):
			n_off += 1
	check(n_off == 0, "switch off: no found item is randomly cursed")
	CS.random_curses_on = true
	var n_on := 0
	var n_potion := 0
	for i in 1000:
		if Inventory.make_magic(rng, "cloak_of_protection").has("curse"):
			n_on += 1
		if Inventory.make_magic(rng, "potion_of_healing").has("curse"):
			n_potion += 1
	check(n_on >= 25 and n_on <= 80, "switch on: about 1 in 20 found items that need attunement is cursed (%d of 1000)" % n_on)
	check(n_potion == 0, "items that need no attunement are never randomly cursed")
	var e := Inventory.make_magic(rng, "cloak_of_protection", false)
	check(not e.has("curse"), "rewards and bought items (not found) are never randomly cursed")
	CS.random_curses_on = false
	# A curse is hidden, even from Identify, until it wakes on attunement.
	var r := _fight([])
	var eng: CombatEngine = r[0]
	var hero: Dictionary = r[1]
	var cloak := Inventory.add(hero, "cloak_of_protection", 1, {"eq": true})
	CS.curse_entry(cloak)
	cloak.curse = {"k": "doom"}
	check(not Inventory.describe(cloak).contains("Cursed"), "the curse doesn't show on the item's card")
	check(Inventory.describe(cloak, true).contains("Cursed"), "the DM sees it")
	var save0 := int(Inventory.magic_mods(hero).saves)
	check(Inventory.apply_op(hero, {"op": "attune", "uid": str(cloak.uid)}, {"info": Inventory.combatant_info(hero)}) == "", "the cloak can be queued for attunement")
	Inventory.rest_attunements(eng)
	check(cloak.get("att", false) and cloak.get("curse_seen", false), "attuned over a rest, the curse wakes")
	check(_log_has(eng, "A curse wakes in it"), "the log tells the curse")
	check(int(Inventory.magic_mods(hero).saves) == save0 + 1 - 2, "doom: the cloak's +1 and the curse's −2 to saves (%d)" % int(Inventory.magic_mods(hero).saves))
	check(Inventory.describe(cloak).contains("Cursed"), "once woken, the curse shows on the card")

# ================================================================ the attunement lock

func _lock() -> void:
	print("== cursed items won't be parted with")
	var r := _fight(["berserker_axe"])
	var eng: CombatEngine = r[0]
	var hero: Dictionary = r[1]
	var uid := uid_of(hero, "berserker_axe")
	var e := Inventory.find(hero, uid)
	check(e.get("att", false), "the axe is attuned")
	check(Inventory.apply_op(hero, {"op": "drop", "uid": uid}, {}) != "", "it can't be dropped")
	check(Inventory.apply_op(hero, {"op": "attune", "uid": uid, "on": false}, {}) != "", "its attunement can't be ended at will")
	check(Inventory.apply_op(hero, {"op": "sell", "uid": uid}, {}) != "", "it can't be sold")
	check(Inventory.apply_op(hero, {"op": "drop", "uid": uid}, {"free": true}) == "", "the DM can still take it away")
	var r2 := _fight(["demon_armor"])
	var h2: Dictionary = r2[1]
	Inventory.add(h2, "berserker_axe", 1, {"eq": true, "att": true, "base": "battleaxe"})
	var arm := uid_of(h2, "demon_armor")
	check(Inventory.apply_op(h2, {"op": "equip", "uid": arm, "on": false}, {}) != "", "cursed armor can't come off")
	check(Inventory.apply_op(h2, {"op": "equip", "uid": uid_of(h2, "berserker_axe"), "on": false}, {}) == "", "a cursed weapon can still be put away (it stays at hand)")
	var names := Inventory.break_curses(h2)
	check(names.size() == 2 and Inventory.apply_op(h2, {"op": "drop", "uid": arm}, {}) == "", "Remove Curse ends the attunements, and the lock with them")
	# The axe drinks its wielder's pain.
	Inventory.add(hero, "berserker_axe", 1, {"eq": true, "att": true, "base": "battleaxe"})
	var gob := _foe(eng, "g1", "goblin")
	hero.hp = int(hero.max_hp)
	var tries := 0
	while CS._fx_of(hero, "berserk").is_empty() and tries < 40:
		eng.apply_damage(hero, [{"amount": 1, "type": "slashing"}], gob, {})
		hero.hp = int(hero.max_hp)
		tries += 1
	check(not CS._fx_of(hero, "berserk").is_empty(), "hurt by a foe, the axe's wielder can go berserk (DC 15 Wisdom)")

# ================================================================ sentient items

func _sentient() -> void:
	print("== sentient items")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var sv := CS.roll_sentient(rng)
	check(int(sv.int) >= 3 and int(sv.int) <= 18 and str(sv.align) in Rules.ALIGNMENTS and CS.PURPOSES.has(str(sv.purpose)), "rolled on the DMG's tables: mind, alignment, purpose")
	var r := _fight([], "lg")
	var eng: CombatEngine = r[0]
	var hero: Dictionary = r[1]
	var sword := Inventory.add(hero, "weapon_plus_1", 1, {"base": "longsword"})
	CS.awaken(sword, true, rng)
	sword.sentient.align = "ce"
	sword.sentient.cha = 20
	check(CS.describe(sword).contains("Sentient"), "an awakened item tells its mind on its card")
	sword.eq = true
	sword.att = true
	var outcomes := 0
	for i in 8:
		sword.erase("att_by")
		sword.erase("sulk")
		eng.remove_effects_where(hero, func(x): return str(x.get("tag", "")) == "item_charm")
		var n_log := (eng.s.get("log", []) as Array).size()
		CS.sync_attune(eng, hero)
		if (eng.s.get("log", []) as Array).slice(n_log).any(func(l): return str(l).contains("are at odds")):
			outcomes += 1
	check(outcomes == 8, "a chaotic evil blade bonded to a lawful good hero clashes with them every time")
	check(_log_has(eng, "holds firm") or _log_has(eng, "sulks") or _log_has(eng, "is charmed by"), "the hero holds firm, or the blade sulks, or it charms them")
	check(_log_has(eng, "Charisma"), "the clash is a contest of Charisma")
	# A sulking item lends nothing.
	var staff := Inventory.add(hero, "wand_of_magic_missiles")
	staff.sulk = true
	staff.sentient = {"int": 12, "wis": 12, "cha": 12, "align": "ce", "comm": "speech", "senses": "hear30", "purpose": "glory"}
	staff.eq = true
	var acts: Array = eng.get_actions(hero).filter(func(a): return str(a.id).contains(":%s:" % str(staff.uid)) or str(a.id).ends_with(":" + str(staff.uid)))
	if acts.is_empty():
		for a in eng.get_actions(hero):
			print("    action ", a.id, " ", a.get("enabled", true))
	check(not acts.is_empty() and acts.all(func(a): return not a.get("enabled", true)), "a sulking item refuses its powers until dawn")
	Inventory.dawn(hero)
	check(not staff.get("sulk", false), "at dawn it comes round")

# ================================================================ Bag of Devouring

func _bag() -> void:
	print("== Bag of Devouring")
	var r := _fight([])
	var eng: CombatEngine = r[0]
	var hero: Dictionary = r[1]
	var bag := Inventory.add(hero, "bag_of_devouring")
	var food := Inventory.add(hero, "rations", 2)
	check(Inventory.apply_op(hero, {"op": "move", "uid": str(food.uid), "into": str(bag.uid)}, {}) == "" and uid_of(hero, "rations") == "", "food put inside is devoured")
	check(hero.has("bag_ate"), "the server is told, for the log")
	var rope := Inventory.add(hero, "crowbar")
	Inventory.apply_op(hero, {"op": "move", "uid": str(rope.uid), "into": str(bag.uid)}, {})
	check(str(Inventory.find(hero, str(rope.uid)).get("in", "")) == str(bag.uid), "an iron crowbar stays inside")
	Inventory.dawn(hero)
	check(uid_of(hero, "crowbar") == "", "at dawn the bag spits what it holds out to another plane")
	# Pulled in, and pulled out by a friend.
	var friend := CombatantFactory.from_character("p2", armed([], "ng", "Tamsin"), 1)
	friend.pos = Vector2i(5, 8)
	eng.s.combatants[friend.id] = friend
	eng.start_combat()
	CS.pull_in(eng, hero, bag)
	check(hero.get("in_bag", null) is Dictionary and eng.has_cond(hero, "restrained") and eng.has_cond(hero, "blinded"), "a creature pulled in is restrained and blind inside")
	var acts: Array = eng.get_actions(friend).filter(func(a): return str(a.id) == "inv:af:-:bag_pull")
	check(not acts.is_empty(), "a friend at hand can reach in after them")
	var got := false
	for i in 30:
		if not hero.get("in_bag", null) is Dictionary:
			break
		friend.str_tmp = 1
		CS.pull_out(eng, friend, hero)
	got = not hero.get("in_bag", null) is Dictionary
	check(got or friend.get("in_bag", null) is Dictionary or friend.get("body_gone", false), "the friend pulls them out, or is taken too")
	# Starting a turn inside: devoured.
	var r3 := _fight([])
	var e3: CombatEngine = r3[0]
	var h3: Dictionary = r3[1]
	var b3 := Inventory.add(h3, "bag_of_devouring")
	CS._bag_fx(e3, h3, str(b3.uid))
	h3.in_bag = {"holder": h3.id, "uid": str(b3.uid)}
	check(CS.bag_turn(e3, h3) and h3.get("body_gone", false) and not e3.revivable(h3), "a creature that starts its turn inside is devoured, beyond Revivify")

# ================================================================ talismans

func _talismans() -> void:
	print("== talismans")
	var r := _fight([], "nn")
	var eng: CombatEngine = r[0]
	var hero: Dictionary = r[1]
	hero.hp = 200
	hero.max_hp = 200
	var tal := Inventory.add(hero, "talisman_of_pure_good")
	AF.touch_check(eng)
	check(int(hero.hp) < 200, "a neutral hand that takes up the Talisman of Pure Good is burned (%d left)" % int(hero.hp))
	var hp1 := int(hero.hp)
	AF.touch_check(eng)
	check(int(hero.hp) == hp1, "only once for the touch")
	AF.end_turn(eng, hero)
	check(int(hero.hp) < hp1, "and again each turn it ends carrying it")
	var r2 := _fight(["talisman_of_pure_good"], "lg", "Tamsin")
	var e2: CombatEngine = r2[0]
	var good: Dictionary = r2[1]
	var hp2 := int(good.hp)
	AF.touch_check(e2)
	AF.end_turn(e2, good)
	check(int(good.hp) == hp2, "a good creature carries it unharmed")
	# The fissure.
	var uid := uid_of(good, "talisman_of_pure_good")
	var evil := _foe(e2, "o1", "orc", 10, 8)
	evil.alignment = "ce"
	var neutral := _foe(e2, "b1", "wolf", 12, 8)
	neutral.alignment = "u"
	e2.start_combat()
	e2.s.turn = (e2.s.order as Array).find(good.id)
	good.turn = e2.new_turn(good)
	var a := _act(e2, good, _af(uid, "fissure"))
	check(not a.is_empty() and a.get("enabled", true), "the Flaming Fissure can be called (%s)" % str(a.get("name", "")))
	check(e2.execute(good.id, _af(uid, "fissure"), {"targets": [evil.id]}), "it opens under an evil orc")
	check(int(Inventory.find(good, uid).get("charges", 0)) == 6, "a charge is spent")
	check(_log_has(e2, "fissure"), "the log tells it")
	check(evil.get("body_gone", false) or _log_has(e2, "leaps clear"), "the orc is swallowed, or leaps clear")
	good.turn = e2.new_turn(good)
	e2.execute(good.id, _af(uid, "fissure"), {"targets": [neutral.id]})
	check(not neutral.get("body_gone", false) and _log_has(e2, "doesn't judge them its foe"), "the talisman spares one that isn't evil")
	# Holy symbol: +2 to a cleric's spell attacks.
	var cl := armed(["talisman_of_pure_good"], "lg", "Tamsin")
	check(true, "(cleric check below)")
	var clr := premade("Elowen") if not premade("Elowen").is_empty() else {}
	for p in CharacterStore.premades():
		if int(Rules.class_level(p, "cleric")) > 0:
			clr = p.duplicate(true)
	if not clr.is_empty():
		clr.alignment = "ng"
		var base := int(Inventory.magic_mods(clr).spell_attack)
		Inventory.add(clr, "talisman_of_pure_good", 1, {"eq": true, "att": true})
		check(int(Inventory.magic_mods(clr).spell_attack) == base + 2, "a good cleric gets +2 to spell attacks with it")
	cl.clear()

# ================================================================ the Sphere

func _sphere() -> void:
	print("== Sphere of Annihilation")
	var r := _fight(["sphere_of_annihilation", "talisman_of_the_sphere"])
	var eng: CombatEngine = r[0]
	var hero: Dictionary = r[1]
	var uid := uid_of(hero, "sphere_of_annihilation")
	check(eng.execute(hero.id, _af(uid, "set_sphere"), {"cell": Vector2i(5, 8)}), "the sphere is set loose beside its bearer")
	var spheres: Array = MapObjects.list(eng.s).filter(func(o): return str(o.get("k", "")) == "sphere")
	check(spheres.size() == 1 and uid_of(hero, "sphere_of_annihilation") == "", "it hangs on the map, out of the pack")
	check(MapObjects.DRAWN.has("sphere"), "it is drawn")
	var ctl := _act(eng, hero, "inv:af:-:sphere")
	check(not ctl.is_empty() and ctl.get("enabled", true), "within 60 feet someone can try to steer it (DC 25 Arcana)")
	var gob := _foe(eng, "g1", "goblin", 9, 8)
	gob.hp = 100
	gob.max_hp = 100
	var o: Dictionary = spheres[0]
	AF.move_sphere(eng, o, Vector2i(12, 8), 40)
	check(Vector2i(o.pos) == Vector2i(12, 8), "moved, it goes where it is steered")
	check(int(gob.hp) < 100 or _log_has(eng, "twists away"), "a creature in its path is touched (4d10 force) or dodges (DC 13 Dexterity)")
	var lift := 0
	o.ctrl = hero.id
	for a in eng.get_actions(hero):
		if str(a.id) == "inv:af:-:sphere_lift":
			lift += 1
	check(lift == 1, "in control with the Talisman of the Sphere, it can be levitated with no check")

# ================================================================ the Deck of Many Things

func _deck() -> void:
	print("== Deck of Many Things")
	var r := _fight(["deck_of_many_things"], "lg")
	var eng: CombatEngine = r[0]
	var hero: Dictionary = r[1]
	var uid := uid_of(hero, "deck_of_many_things")
	var deck := Inventory.find(hero, uid)
	check((deck.get("cards", []) as Array).size() == 22, "the deck holds 22 cards")
	var a := _act(eng, hero, _af(uid, "deck"))
	check(not a.is_empty() and (a.get("choices", []) as Array).size() == 4 and str(a.get("choice_title", "")).contains("declare"), "the player declares how many cards (a warning to confirm)")
	# Solo (no DM to warn): the draw happens at once.
	eng.dm_choose = false
	AF.deck_draw(eng, hero, deck, 1, ["balance"])
	check(str(hero.alignment) == "ce", "Balance: lawful good becomes chaotic evil")
	check(not _act(eng, hero, _af(uid, "deck")).get("enabled", true), "each creature draws once")
	var gems := Inventory.count(hero, "gem_1000")
	AF.card(eng, hero, deck, "gem")
	check(Inventory.count(hero, "gem_1000") == gems + 50, "Gem: fifty 1,000 gp gems")
	AF.card(eng, hero, deck, "euryale")
	check(int(CS.save_mods(eng, hero, {}, "dex", {}).get("bonus", 0)) == -2, "Euryale: −2 to saving throws")
	AF.card(eng, hero, deck, "fates")
	check(not AF.legend(hero).get("euryale", false), "the Fates lift Euryale's curse")
	AF.card(eng, hero, deck, "fates")
	hero.hp = 5
	check(AF.fates_save(eng, hero, 50) and int(AF.legend(hero).get("fates", 0)) == 0, "the Fates unmake one blow that would drop them")
	var sh := armed([], "lg")
	sh.legend = {"scores": {"str": 2}}
	var before := int(Rules.final_scores(armed([], "lg")).str)
	check(int(Rules.final_scores(sh).str) == mini(24, before + 2), "Star: +2 to a score, past 20 but not 24")
	sh.legend = {"throne": true}
	var st := Rules.derive(sh)
	check(int(st.skills.persuasion) >= int(st.mods.cha) + 2 * int(st.prof), "Throne: Persuasion with double proficiency")
	AF.card(eng, hero, deck, "donjon")
	check(eng.has_cond(hero, "banished") or not CS._fx_of(hero, "donjon").is_empty(), "Donjon: entombed out of the world")
	var rebuilt := CombatantFactory.from_character("p9", {"name": "x", "legend": {"donjon": true}, "race": "human", "classes": [{"id": "fighter", "level": 1}]}, 1)
	check(not CS._fx_of(rebuilt, "donjon").is_empty(), "Donjon holds after a reload (from the sheet)")
	var r2 := _fight(["deck_of_many_things"], "ng")
	var e2: CombatEngine = r2[0]
	var h2: Dictionary = r2[1]
	var d2 := Inventory.find(h2, uid_of(h2, "deck_of_many_things"))
	var before_items := Inventory.list(h2).size()
	Inventory.add(h2, "cloak_of_protection", 1, {"eq": true, "att": true})
	AF.card(e2, h2, d2, "talons")
	check(uid_of(h2, "cloak_of_protection") == "" and uid_of(h2, "deck_of_many_things") != "", "Talons: magic items crumble (the deck in hand is spared)")
	check(Inventory.list(h2).size() <= before_items, "nothing else is lost")
	AF.card(e2, h2, d2, "knight")
	check(e2.all_combatants().any(func(o): return str(o.get("monster_id", "")) == "knight" and o.get("owned", false) and str(o.team) == str(h2.team)), "Knight: a knight pledges to serve")
	AF.card(e2, h2, d2, "moon")
	var mw := Inventory.find(h2, uid_of(h2, "moon_wishes"))
	check(not mw.is_empty() and int(mw.charges) >= 1 and int(mw.charges) <= 3, "Moon: 1d3 wishes")
	var wa := _act(e2, h2, _af(str(mw.get("uid", "")), "wish"))
	check(not wa.is_empty() and not (wa.get("choices", []) as Array).is_empty(), "a wish copies a spell")
	AF.card(e2, h2, d2, "jester")
	check(int(h2.get("xp_gain", 0)) == 10000 and not "jester" in d2.cards, "Jester: 10,000 XP, and it leaves the deck")
	var r3 := _fight(["deck_of_many_things"], "ng")
	var e3: CombatEngine = r3[0]
	var h3: Dictionary = r3[1]
	var d3 := Inventory.find(h3, uid_of(h3, "deck_of_many_things"))
	AF.card(e3, h3, d3, "skull")
	var av: Array = e3.all_combatants().filter(func(o): return str(o.get("avatar_of", "")) == str(h3.id))
	check(av.size() == 1 and int(av[0].max_hp) == int(h3.max_hp) / 2 and e3.s.in_combat, "Skull: an avatar of death with half the drawer's hit points comes to fight")
	AF.card(e3, h3, d3, "flames")
	check(not (e3.s.get("devil_hunt", []) as Array).is_empty(), "Flames: a devil starts hunting")
	AF.card(e3, h3, d3, "comet")
	var gob := _foe(e3, "g9", "goblin", 6, 8)
	gob.team = "enemy"
	AF.on_zero(e3, gob, h3)
	check(int(h3.get("xp_level", 0)) == 1, "Comet: defeating the next foe is worth a level")
	# The DM is warned first in a game the DM runs.
	var r4 := _fight(["deck_of_many_things"], "ng")
	var e4: CombatEngine = r4[0]
	var h4: Dictionary = r4[1]
	e4.dm_choose = true
	var u4 := uid_of(h4, "deck_of_many_things")
	check(e4.execute(h4.id, _af(u4, "deck"), {"opts": {"n": "2"}}), "declaring a draw is allowed")
	check((e4.s.get("deck_wait", []) as Array).size() == 1 and _log_has(e4, "The DM is warned"), "the DM is warned before anything is drawn")
	var wid := str(e4.s.deck_wait[0].id)
	check(AF.dm_deck(e4, wid, false) and (e4.s.deck_wait as Array).is_empty() and not str(h4.id) in Inventory.find(h4, u4).get("drawn_by", []), "the DM can stop it")
	e4.execute(h4.id, _af(u4, "deck"), {"opts": {"n": "1"}})
	AF.dm_deck(e4, str(e4.s.deck_wait[0].id), true)
	check(str(h4.id) in Inventory.find(h4, u4).get("drawn_by", []) and _log_has(e4, "draws from the Deck"), "or let the cards fall")

# ================================================================ the Hand and Eye of Vecna

func _hand_and_eye() -> void:
	print("== the Hand and Eye of Vecna")
	var r := _fight([], "ng")
	var eng: CombatEngine = r[0]
	var hero: Dictionary = r[1]
	var hand := Inventory.add_entry(hero, Inventory.make_magic(RandomNumberGenerator.new(), "hand_of_vecna", false))
	check((hand.get("art", {}).get("props", []) as Array).size() == 5, "the Hand rolls its random properties (1 minor + 2 major good, 1 minor + 1 major bad)")
	hand.att = true
	hand.eq = true
	CS.sync_attune(eng, hero)
	check(_log_has(eng, "gives up their left hand"), "attuning grafts it in place of the bearer's hand")
	check(str(hero.alignment) == "ne", "it turns its bearer neutral evil")
	check(CS.lock_reason(hand) != "" and Inventory.apply_op(hero, {"op": "drop", "uid": str(hand.uid)}, {}) != "", "it can't be removed while they live")
	check(int(Inventory.magic_mods(hero).set_score.get("str", 0)) == 20, "Strength 20")
	check(_log_has(eng, "powers wake"), "its properties show themselves")
	check(Inventory.describe(hand).contains("Its properties"), "and stay on its card")
	var atk := {"melee": true, "kind": "melee", "name": "Unarmed Strike"}
	var extra := CS.hit_dice(hero, {}, atk, {"hit": true})
	check(extra.any(func(p): return str(p.get("type", "")) == "cold"), "its melee blows deal 2d8 cold")
	var eye := Inventory.add_entry(hero, Inventory.make_magic(RandomNumberGenerator.new(), "eye_of_vecna", false))
	eye.att = true
	eye.eq = true
	CS.sync_attune(eng, hero)
	check(eye.get("both_vecna", false) and "poison" in Inventory.magic_mods(hero).immune, "Hand and Eye together: immune to poison")
	check(eng._has_sense(CombatantFactory.from_character("p7", armed(["eye_of_vecna"], "ne"), 1), "truesight"), "the Eye gives truesight")
	var casts := 0
	for a in eng.get_actions(hero):
		if str(a.id).contains(":%s:" % str(hand.uid)) or str(a.id).contains(":%s:" % str(eye.uid)):
			casts += 1
	check(casts >= 6, "their spells are on the bar (%d)" % casts)
	check(Inventory.apply_op(hero, {"op": "attune", "uid": str(hand.uid), "on": false}, {}) != "", "ending the Hand's attunement is refused")

# ================================================================ Kas, Orcus, the Axe, the Orb

func _kas_and_orcus() -> void:
	print("== the Sword of Kas, the Wand of Orcus, the Axe, the Orb")
	var r := _fight([], "ce")
	var eng: CombatEngine = r[0]
	var hero: Dictionary = r[1]
	var kas := Inventory.add_entry(hero, Inventory.make_magic(RandomNumberGenerator.new(), "sword_of_kas", false))
	kas.eq = true
	kas.att = true
	# A random major property can be a once-a-dawn casting of one of the sword's own spells: count the sword's alone.
	if kas.get("art", null) is Dictionary:
		kas.art.props = kas.art.get("props", []).filter(func(p): return str(p.get("spell", "")) == "")
	check(CS.crit_from({"item": "sword_of_kas", "item_uid": str(kas.uid)}) == 19, "Kas scores a critical hit on 19-20")
	check(CS.describe(kas).contains("Sentient"), "Kas is sentient")
	var daily := 0
	for a in eng.get_actions(hero):
		if str(a.get("af_daily", "")) in ["call_lightning", "divine_word", "finger_of_death"] and a.get("enabled", true):
			daily += 1
	check(daily == 3, "its three spells, once each dawn, ready to cast (%d)" % daily)
	eng.start_combat()
	var gob := _foe(eng, "g1", "goblin")
	eng.end_combat()
	check(_log_has(eng, "tasted no blood"), "drawn in a fight and unfed, Kas turns on its wielder")
	# The wand tests whoever attunes.
	var r2 := _fight([], "ce")
	var e2: CombatEngine = r2[0]
	var h2: Dictionary = r2[1]
	h2.hp = 500
	h2.max_hp = 500
	var wand := Inventory.add_entry(h2, Inventory.make_magic(RandomNumberGenerator.new(), "wand_of_orcus", false))
	wand.att = true
	CS.sync_attune(e2, h2)
	check(_log_has(e2, "death looks back"), "attuning to the Wand of Orcus makes a DC 17 Constitution save")
	check(int(h2.hp) < 500 or h2.get("body_gone", false), "it takes 10d6 necrotic, or the bearer dies and rises")
	if wand.get("att", false):
		wand.eq = true
		var ca := _act(e2, h2, _af(str(wand.uid), "call_undead"))
		check(not ca.is_empty() and e2.execute(h2.id, ca.id, {"cell": Vector2i(8, 8)}), "it calls up the dead")
		check(e2.all_combatants().filter(func(o): return str(o.get("summoner", "")) == str(h2.id)).size() > 0, "skeletons and zombies serve")
	# The axe's curse on a non-dwarf.
	var r3 := _fight([], "ln")
	var e3: CombatEngine = r3[0]
	var h3: Dictionary = r3[1]
	h3.race = "human"
	var axe := Inventory.add_entry(h3, Inventory.make_magic(RandomNumberGenerator.new(), "axe_of_the_dwarvish_lords", false))
	axe.att = true
	axe.eq = true
	CS.sync_attune(e3, h3)
	check(_log_has(e3, "axe's curse settles"), "the Axe's curse settles on a non-dwarf")
	check(int(Inventory.magic_mods(h3).darkvision) >= 60, "it gives darkvision")
	var orb := Inventory.add_entry(h3, Inventory.make_magic(RandomNumberGenerator.new(), "orb_of_dragonkind", false))
	orb.att = true
	check(not _act(e3, h3, _af(str(orb.uid), "control_dragons")).is_empty(), "the Orb can try to master dragons")

# ================================================================ the Books

func _books() -> void:
	print("== the Books")
	var r := _fight([], "lg")
	var eng: CombatEngine = r[0]
	var hero: Dictionary = r[1]
	var book := Inventory.add_entry(hero, Inventory.make_magic(RandomNumberGenerator.new(), "book_of_exalted_deeds", false))
	check(Inventory.attune_problem(hero, book, Inventory.combatant_info(hero)).contains("80 hours"), "it can't be attuned over a rest: it must be studied")
	var wis0 := int(Rules.derive(armed([], "lg")).scores.wis) if Rules.derive(armed([], "lg")).has("scores") else 0
	var aid := _af(str(book.uid), "read_book")
	for i in 10:
		eng.execute(hero.id, aid, {})
	check(book.get("att", false) and str(book.get("book_ab", "")) == "wis", "80 hours over ten days: attuned, Wisdom +2")
	check(int(Inventory.magic_mods(hero).get("add24", {}).get("wis", 0)) == 2, "the +2 is in the item's bonuses (24 at most)")
	check(int(eng.s.get("clock", 0)) >= 80 * 600, "the calendar moved on 80 hours")
	check(wis0 >= 0, "(Wisdom read)")
	var halo := _act(eng, hero, _af(str(book.uid), "halo"))
	check(not halo.is_empty() and eng.execute(hero.id, halo.id, {}) and not CS._fx_of(hero, "exalted_halo").is_empty(), "the reader can call up a halo")
	var r2 := _fight([], "ne")
	var e2: CombatEngine = r2[0]
	var h2: Dictionary = r2[1]
	h2.hp = 300
	h2.max_hp = 300
	var b2 := Inventory.add_entry(h2, Inventory.make_magic(RandomNumberGenerator.new(), "book_of_exalted_deeds", false))
	e2.execute(h2.id, _af(str(b2.uid), "read_book"), {})
	check(int(h2.hp) < 300 and not b2.get("att", false), "an evil reader burns (24d6 radiant)")
	var r3 := _fight([], "lg")
	var e3: CombatEngine = r3[0]
	var h3: Dictionary = r3[1]
	var vile := Inventory.add_entry(h3, Inventory.make_magic(RandomNumberGenerator.new(), "book_of_vile_darkness", false))
	var turned := false
	for i in 20:
		h3.alignment = "lg"
		e3.execute(h3.id, _af(str(vile.uid), "read_book"), {})
		if str(h3.alignment) == "ne":
			turned = true
			break
	check(turned, "a good reader of the Book of Vile Darkness can be turned neutral evil (DC 16 Charisma)")

# ================================================================ Adventure questlines

func _quests() -> void:
	print("== artifact questlines (Adventure)")
	Session.start_offline("DM", 20, 12)
	for i in 2:
		Session.add_character(CharacterStore.premades()[i], 1)
	var m := MapGenerator.generate({"terrain": "forest", "seed": 3, "w": 70, "h": 50, "adventure": true, "include_monsters": false,
		"obstacles": 0.0, "cover": 0.0, "difficult": 0.0, "water": 0.0, "pits": 0.0, "interactables": 0.0, "light": "bright", "endless_max": 160})
	Session.request({"type": "dm_load_map", "map": m})
	Session.state.stream.on = false
	var s: Dictionary = Session.state
	var shade := {"role": "sage", "nid": "a:tower:test", "pos": Vector2i(10, 10), "name": "The shade of Zarathen"}
	check(AF.npc_offer(s, shade) == "", "a low-level party is offered no artifact")
	for c in Session.engine.all_combatants():
		if str(c.get("kind", "")) == "pc":
			c.level = 17
	check(AF.npc_offer(s, shade) == "hand_of_vecna", "a 17th-level party is: the tower's shade offers the Hand of Vecna")
	check(Quests._would_offer(s, shade), "the shade has work for them")
	var q := Quests.generate(s, shade)
	check(q.get("art_chain", null) is Dictionary and str(q.art_chain.art) == "hand_of_vecna" and str(q.target.kind) == "fetch", "step 1 of 3: a trail to find")
	q.status = "active"
	Quests.list(s).append(q)
	check(not Quests._would_offer(s, shade), "one artifact questline at a time from the shade")
	check(AF.npc_offer(s, {"role": "sage", "nid": "a:tower:other"}) == "eye_of_vecna", "another tower would offer the next one")
	AF.advance(Session.engine, q)
	var q2: Dictionary = Quests.list(s).back()
	check(int(q2.art_chain.step) == 2 and str(q2.target.kind) == "kill", "step 2: break those who bar the way")
	AF.advance(Session.engine, q2)
	var q3: Dictionary = Quests.list(s).back()
	check(int(q3.art_chain.step) == 3 and str(q3.target.boss_mid) == "mummy_lord", "step 3: the keeper (a mummy lord)")
	var reward: Array = q3.reward.get("items", [])
	check(reward.size() == 1 and str(reward[0].id) == "hand_of_vecna" and not Inventory.unknown(reward[0]), "the reward is the artifact, known")
	AF.advance(Session.engine, q3)
	check(s.stream.get("artifacts", {}).has("hand_of_vecna"), "once given, it is gone from this world's offers")
	check(AF.npc_offer(s, {"role": "sage", "nid": "a:tower:x"}) != "hand_of_vecna", "never offered twice")
	check(AF.offer_for(s, "city", {"people": "dwarf"}) == "axe_of_the_dwarvish_lords" and AF.offer_for(s, "city", {"people": "human"}) == "orb_of_dragonkind", "great cities: the Axe for a dwarf hold, the Orb for a human city")
	var evil_god := ""
	var good_god := ""
	for g in NameGen.DEITY_ALIGN:
		var mo := Rules.moral_axis(Rules.alignment_code(str(NameGen.DEITY_ALIGN[g])))
		if mo == "e" and evil_god == "":
			evil_god = str(g)
		if mo == "g" and good_god == "":
			good_god = str(g)
	check(AF.shrine_offer(s, {"deity": good_god}) == "book_of_exalted_deeds", "a good god's shrine: the Book of Exalted Deeds")
	check(AF.shrine_offer(s, {"deity": evil_god}) in ["book_of_vile_darkness", "wand_of_orcus"], "an evil god's shrine: the Book of Vile Darkness or the Wand of Orcus")
	Session.state.erase("quests")
	Session.leave()
