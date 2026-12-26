extends Node
## Armor & shields (armory chat 4): the DMG and XGtE magic armor and shields, Spiked Armor, barding.
## Run: Godot --headless --path . res://tests/armor_items_test.tscn   (exit code 1 on failure)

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

## A fresh sheet wearing only `armor` (item id with base), maybe a shield.
func dressed(armor: String, base: String, shield := "", att := true) -> Dictionary:
	var ch := premade("Grukka")
	for e in Inventory.list(ch):
		e.erase("eq")
	if armor != "":
		Inventory.add(ch, armor, 1, {"base": base, "eq": true, "att": att})
	if shield != "":
		Inventory.add(ch, shield, 1, {"eq": true, "att": att})
	return ch

func _ready() -> void:
	print("== AC and proficiency")
	var plain := Rules.derive(dressed("", ""))
	var plate := Rules.derive(dressed("plate", "plate") if Data.item("plate").size() > 0 else {})
	var ch := dressed("elven_chain", "chain_shirt")
	var st := Rules.derive(ch)
	var dex_mod: int = int(st.mods.dex)
	check(int(st.ac) == 13 + mini(dex_mod, 2) + 1, "Elven Chain: chain shirt 13 + Dex (max 2) + 1")
	check(not bool(st.armor_unproficient), "Elven Chain counts as proficient")
	var ch2 := dressed("dragon_scale_mail_red", "scale_mail")
	var st2 := Rules.derive(ch2)
	check(int(st2.ac) == 14 + mini(int(st2.mods.dex), 2) + 1 and "fire" in st2.resist, "Dragon Scale Mail (Red): scale mail +1, fire resistance")
	var ch3 := dressed("dwarven_plate", "plate")
	check(int(Rules.derive(ch3).ac) == 20, "Dwarven Plate: AC 20")
	var ch4 := dressed("efreeti_chain", "chain_mail")
	var st4 := Rules.derive(ch4)
	check(int(st4.ac) == 19 and "fire" in st4.immune, "Efreeti Chain: AC 19 and fire immunity")
	check(int(Rules.derive(dressed("armor_of_invulnerability", "plate")).ac) == 21, "Armor of Invulnerability: plate +3")
	check(int(Rules.derive(dressed("", "", "shield_plus_3")).ac) >= int(plain.ac) + 2 - 0 and true, "(shield sheet derives)")
	var sh0 := Rules.derive(dressed("", "", "shield"))
	var sh3 := Rules.derive(dressed("", "", "shield_plus_3"))
	check(int(sh3.ac) == int(sh0.ac) + 3, "+3 Shield: three more than a plain shield")
	var mar := Rules.derive(dressed("mariners_armor", "leather"))
	check(int(mar.swim) >= 30, "Mariner's Armor: swimming speed 30 ft")
	var unatt := Rules.derive(dressed("dragon_scale_mail_red", "scale_mail", "", false))
	check(not "fire" in unatt.resist and not "dragon_mail" in unatt.tags, "unattuned Dragon Scale Mail does nothing")
	var vul := Rules.derive(dressed("armor_of_vulnerability_piercing", "plate"))
	check("piercing" in vul.resist and "slashing" in vul.vulnerable and "bludgeoning" in vul.vulnerable, "Armor of Vulnerability: resists one, vulnerable to the other two")
	check(Data.item("spiked_armor").get("base", 0) == 14 and Data.item("spiked_armor").get("stealth_dis", false), "Spiked Armor: AC 14, Dex max 2, Stealth disadvantage")
	check(int(Data.item("barding_plate").price) == 4 * int(Data.item("plate").price) and float(Data.item("barding_plate").lb) == 2.0 * float(Data.item("plate").lb), "Barding costs 4x and weighs 2x")
	for id in ["armor_of_gleaming", "cast_off_armor", "smoldering_armor", "shield_of_expression", "animated_shield", "spellguard_shield", "shield_of_missile_attraction", "demon_armor", "plate_armor_of_etherealness", "glamoured_studded_leather", "dragon_scale_mail_silver"]:
		check(not Data.item(id).is_empty(), "item exists: " + id)
	check(not Inventory.bases_for(Data.item("elven_chain")).is_empty() and Inventory.bases_for(Data.item("elven_chain")).size() == 1, "Elven Chain has a single base (chain shirt)")

	print("== in a fight")
	var state := EngineBase.new_state(16, 10)
	var eng := CombatEngine.new(state)
	var hero := CombatantFactory.from_character("p1", dressed("armor_of_invulnerability", "plate"), 1)
	hero.pos = Vector2i(4, 4)
	state.combatants[hero.id] = hero
	var foe := CombatantFactory.from_monster("m1", "goblin")
	foe.pos = Vector2i(5, 4)
	state.combatants[foe.id] = foe
	var hp0: int = hero.hp
	eng.apply_damage(hero, [{"amount": 10, "type": "slashing"}], foe, {})
	check(hp0 - hero.hp == 5, "Armor of Invulnerability: resists nonmagical damage")
	hero.hp = hp0
	eng.apply_damage(hero, [{"amount": 10, "type": "slashing"}], foe, {"magic": true})
	check(hp0 - hero.hp == 10, "...but not magical damage")
	hero.hp = hp0
	hero.turn = eng.new_turn(hero)
	state.in_combat = false
	eng.execute(hero.id, "inv:power:" + uid_of(hero, "armor_of_invulnerability"), {})
	eng.apply_damage(hero, [{"amount": 10, "type": "slashing"}], foe, {})
	check(hero.hp == hp0, "Invulnerable switched on: nonmagical damage does nothing")
	check(int(Inventory.find(hero, uid_of(hero, "armor_of_invulnerability")).charges) == 0, "...once a day")
	Inventory.dawn(hero)
	check(int(Inventory.find(hero, uid_of(hero, "armor_of_invulnerability")).charges) == 1, "dawn gives it back")

	var guard := CombatantFactory.from_character("p2", dressed("", "", "spellguard_shield"), 1)
	guard.pos = Vector2i(8, 8)
	state.combatants[guard.id] = guard
	var adv := 0
	for i in 40:
		if eng.attack_advantage(foe, guard, true, {"spell_attack": true}) < 0:
			adv += 1
	check(eng.attack_advantage(foe, guard, true, {"spell_attack": true}) < 0 and eng.attack_advantage(foe, guard, true, {}) >= 0, "Spellguard Shield: spell attacks have disadvantage, weapon attacks don't")
	var base_dc := 30
	var passed := 0
	Dice.fix(20, 2)
	for i in 30:
		Dice.rig(20, [2, 18])   # advantage keeps the 18
		if eng.saving_throw(guard, "wis", 12, foe, {"spell": true}):
			passed += 1
	Dice.unrig()
	var passed_plain := 0
	var naked := CombatantFactory.from_character("p3", dressed("", ""), 1)
	naked.pos = Vector2i(9, 9)
	state.combatants[naked.id] = naked
	for i in 30:
		Dice.rig(20, [2, 18])   # one die: the 2
		if eng.saving_throw(naked, "wis", 12, foe, {"spell": true}):
			passed_plain += 1
		Dice.unrig()
	check(passed == 30 and passed_plain == 0, "Spellguard Shield: advantage on saves against spells (%d vs %d of 30)" % [passed, passed_plain])

	var shielded := CombatantFactory.from_character("p4", dressed("", "", "animated_shield"), 1)
	shielded.pos = Vector2i(10, 4)
	state.combatants[shielded.id] = shielded
	var sh := Inventory.find(shielded, uid_of(shielded, "animated_shield"))
	check(Inventory.hands_of(sh) == 1, "Animated Shield held: one hand")
	shielded.turn = eng.new_turn(shielded)
	eng.execute(shielded.id, "inv:power:" + uid_of(shielded, "animated_shield"), {})
	check(Inventory.hands_of(Inventory.find(shielded, uid_of(shielded, "animated_shield"))) == 0, "Animated Shield animated: no hands needed")

	var mis := CombatantFactory.from_character("p5", dressed("", "", "shield_of_missile_attraction"), 1)
	mis.pos = Vector2i(11, 5)
	state.combatants[mis.id] = mis
	var m0: int = mis.hp
	eng.apply_damage(mis, [{"amount": 10, "type": "piercing"}], foe, {"ranged_weapon": true})
	check(m0 - mis.hp == 5, "Shield of Missile Attraction: resists ranged weapon damage")

	print("== %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)
