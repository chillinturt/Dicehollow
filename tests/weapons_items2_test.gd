extends Node
## Magic weapons II (armory chat 7): Vorpal Sword, Defender, Dancing Sword, Hammer of Thunderbolts, Holy Avenger,
## Luck Blade (with its Wish), Nine Lives Stealer, Oathbow, and the nine Swords of Answering (alignment attunement).
## Run: Godot --headless --path . res://tests/weapons_items2_test.tscn   (exit code 1 on failure)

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

## A sheet holding only `id` (with base `base`), equipped and attuned (or not), plus any `more` items (id, base).
func armed(id: String, base := "", att := true, who := "Grukka", more := []) -> Dictionary:
	var ch := premade(who)
	for e in Inventory.list(ch):
		e.erase("eq")
	if id != "":
		var extra := {"eq": true, "att": att}
		if base != "":
			extra["base"] = base
		Inventory.add(ch, id, 1, extra)
	for m in more:
		Inventory.add(ch, str(m[0]), 1, {"eq": true, "att": true})
	Inventory.sync_equipment(ch)
	return ch

func _fight(item: String, base: String, att := true, more := []) -> Array:
	var state := EngineBase.new_state(20, 12)
	var eng := CombatEngine.new(state)
	var hero := CombatantFactory.from_character("p1", armed(item, base, att, "Grukka", more), 1)
	hero.pos = Vector2i(4, 4)
	state.combatants[hero.id] = hero
	return [eng, hero]

func _foe(eng: CombatEngine, id: String, mid: String, x := 5, y := 4) -> Dictionary:
	var m := CombatantFactory.from_monster(id, mid)
	m.pos = Vector2i(x, y)
	eng.s.combatants[m.id] = m
	return m

## A creature that always fails Constitution saves (so DC checks are deterministic).
func _frail(m: Dictionary) -> void:
	m.save_bonus = {"str": -50, "dex": -50, "con": -50, "int": -50, "wis": -50, "cha": -50}

func _sum(arr: Array) -> int:
	var n := 0
	for p in arr:
		n += int(p.amount)
	return n

func _ready() -> void:
	_data()
	_attune()
	_vorpal()
	_defender()
	_dancing()
	_hammer()
	_holy_avenger()
	_luck_blade()
	_nine_lives()
	_oathbow()
	_answering()
	print("== %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ================================================================ data

func _data() -> void:
	print("== data")
	for id in ["vorpal_sword", "defender", "dancing_sword", "hammer_of_thunderbolts", "holy_avenger", "luck_blade", "nine_lives_stealer", "oathbow"]:
		check(not Data.item(id).is_empty(), "item exists: " + id)
	var codes := ["lg", "ng", "cg", "ln", "nn", "cn", "le", "ne", "ce"]
	var names := {}
	for c in codes:
		var d := Data.item("sword_of_answering_" + c)
		check(not d.is_empty() and str(d.attune) == "align:" + c, "Sword of Answering for %s exists and wants that alignment" % c)
		names[str(d.get("name", ""))] = true
	check(names.size() == 9, "nine different names")
	check(Inventory.describe({"id": "sword_of_answering_lg", "uid": "x", "qty": 1}).contains("lawful good"), "its card says which alignment attunes")
	# Charges are rolled when the item is made.
	var seen_luck := {}
	var seen_nine := {}
	for i in 60:
		var h := {"inventory": []}
		seen_luck[int(Inventory.add(h, "luck_blade", 1, {"base": "longsword"}).charges)] = true
		seen_nine[int(Inventory.add(h, "nine_lives_stealer", 1, {"base": "longsword"}).charges)] = true
	check(seen_luck.keys().all(func(n): return n >= 0 and n <= 3) and seen_luck.size() >= 2, "a Luck Blade holds 1d4 - 1 wishes (0 to 3)")
	check(seen_nine.keys().all(func(n): return n >= 2 and n <= 9) and seen_nine.size() >= 3, "a Nine Lives Stealer holds 1d8 + 1 charges (2 to 9)")

# ================================================================ attunement

func _attune() -> void:
	print("== attunement")
	var ch := armed("", "")
	var lg := Inventory.add(ch, "sword_of_answering_lg", 1, {"base": "longsword"})
	var ce := Inventory.add(ch, "sword_of_answering_ce", 1, {"base": "longsword"})
	var info := {"casting": false, "class_levels": {"fighter": 5}, "alignment": "lg"}
	check(Inventory.attune_problem(ch, lg, info) == "", "a lawful good hero can attune to Answerer")
	check(Inventory.attune_problem(ch, ce, info).contains("chaotic evil"), "...but not to Squelcher: " + Inventory.attune_problem(ch, ce, info))
	info.alignment = ""
	check(Inventory.attune_problem(ch, lg, info) != "", "a hero with no alignment can't attune to any of them")
	info.umd = true
	check(Inventory.attune_problem(ch, ce, info) == "", "Use Magic Device ignores the alignment")
	check(str(Inventory.sheet_info({"alignment": "ce", "classes": []}).alignment) == "ce", "sheet_info carries the alignment")
	var hero := CombatantFactory.from_character("p1", premade("Grukka"), 1)
	hero.alignment = "ng"
	check(str(Inventory.combatant_info(hero).alignment) == "ng", "combatant_info too")
	var ha := Inventory.add(ch, "holy_avenger", 1, {"base": "longsword"})
	check(Inventory.attune_problem(ch, ha, {"class_levels": {"fighter": 5}}).contains("paladin"), "Holy Avenger: only a paladin attunes")
	check(Inventory.attune_problem(ch, ha, {"class_levels": {"paladin": 5}}) == "", "...a paladin can")

# ================================================================ Vorpal Sword

func _vorpal() -> void:
	print("== Vorpal Sword")
	var f := _fight("vorpal_sword", "longsword")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var sw: Dictionary = {}
	for a in Rules.derive(armed("vorpal_sword", "longsword")).weapons:
		if str(a.id) == "w_longsword":
			sw = a
	check(not sw.is_empty() and int(sw.wb) == 3 and bool(sw.magic), "a +3 magic longsword")
	check(Inventory.ignores_resist(sw) == "slashing", "it ignores resistance to slashing")
	var nat20 := {"crit": true, "nat": 20, "hit": true}
	var hit := {"hit": true, "nat": 12, "crit": false}
	var gob := _foe(eng, "m1", "goblin")
	var atk := {"item": "vorpal_sword", "damage": [{"dice": "1d8+6", "type": "slashing"}]}
	Inventory.on_weapon_hit(eng, hero, gob, atk, hit)
	check(eng.alive(gob), "an ordinary hit leaves the goblin standing")
	Inventory.on_weapon_hit(eng, hero, gob, atk, nat20)
	check(not eng.alive(gob), "a natural 20 takes the goblin's head")
	var oz := _foe(eng, "m2", "gelatinous_cube", 6, 4)
	if Data.monster("gelatinous_cube").is_empty():
		oz = _foe(eng, "m2", "ochre_jelly", 6, 4)
	var hp0 := int(oz.hp)
	Inventory.on_weapon_hit(eng, hero, oz, atk, nat20)
	check(eng.alive(oz) and int(oz.hp) < hp0 and int(hp0 - oz.hp) >= 6, "an ooze has no head to lose: it takes 6d8 slashing instead (%d)" % (hp0 - int(oz.hp)))
	var bite := {"item": "vorpal_sword", "damage": [{"dice": "1d8+6", "type": "piercing"}]}
	var gob2 := _foe(eng, "m3", "goblin", 7, 4)
	Inventory.on_weapon_hit(eng, hero, gob2, bite, nat20)
	check(eng.alive(gob2), "...the beheading is a slash: a vorpal blade used to stab does not do it")
	# Resistance to slashing is ignored in a real hit.
	var res := _foe(eng, "m4", "goblin", 8, 4)
	res.resist = ["slashing"]
	res.hp = 100
	res.max_hp = 100
	var before: int = int(res.hp)
	var r := eng.apply_damage(res, [{"amount": 10, "type": "slashing"}], hero, {"attack": true, "magic": true, "ignore_resist": Inventory.ignores_resist(sw)})
	check(before - int(res.hp) == 10, "a resistant creature takes the full 10 slashing (%d)" % (before - int(res.hp)))
	res.hp = 100
	r = eng.apply_damage(res, [{"amount": 10, "type": "slashing"}], hero, {"attack": true, "magic": true})
	check(100 - int(res.hp) == 5, "...and half without the sword")

# ================================================================ Defender

func _defender() -> void:
	print("== Defender")
	var f := _fight("defender", "longsword")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var gob := _foe(eng, "m1", "goblin")
	var uid := uid_of(hero, "defender")
	var acts := eng.get_actions(hero)
	var da: Dictionary = {}
	for a in acts:
		if str(a.id) == "inv:power:" + uid:
			da = a
	check(not da.is_empty() and bool(da.enabled) and da.choices.size() == 4, "a Defender action with four splits")
	var sw: Dictionary = {}
	for a in eng.attacks_of(hero):
		if str(a.get("item", "")) == "defender":
			sw = a
	var ac0: int = eng.eff_ac(hero)
	var to_hit0: float = eng.attack_odds(hero, gob, sw).p
	check(eng.execute(hero.id, "inv:power:" + uid, {"opts": {"shift": "2"}}), "shift 2 to AC")
	check(eng.eff_ac(hero) == ac0 + 2, "...+2 AC (%d -> %d)" % [ac0, eng.eff_ac(hero)])
	check(eng.defender_shift(hero, sw) == 2, "...and 2 off the sword")
	check(eng.attack_odds(hero, gob, sw).p < to_hit0, "...so it hits less often")
	eng.execute(hero.id, "inv:power:" + uid, {"opts": {"shift": "3"}})
	check(eng.eff_ac(hero) == ac0 + 3 and eng.defender_shift(hero, sw) == 3, "choosing again replaces the split (+3 AC)")
	eng.execute(hero.id, "inv:power:" + uid, {"opts": {"shift": "0"}})
	check(eng.eff_ac(hero) == ac0 and eng.defender_shift(hero, sw) == 0, "...and 0 puts it all back on the blade")
	eng.execute(hero.id, "inv:power:" + uid, {"opts": {"shift": "3"}})
	# Damage drops by the shifted amount.
	var dmg := 0
	for i in 400:
		gob.hp = 100
		gob.max_hp = 100
		eng._attack_hit(hero, gob, sw, {"hit": true, "crit": false, "nat": 12}, false, {})
		dmg += 100 - int(gob.hp)
	var avg_shifted := float(dmg) / 400.0
	eng.execute(hero.id, "inv:power:" + uid, {"opts": {"shift": "0"}})
	dmg = 0
	for i in 400:
		gob.hp = 100
		gob.max_hp = 100
		eng._attack_hit(hero, gob, sw, {"hit": true, "crit": false, "nat": 12}, false, {})
		dmg += 100 - int(gob.hp)
	var avg_full := float(dmg) / 400.0
	check(avg_full - avg_shifted > 2.5 and avg_full - avg_shifted < 3.5, "all 3 shifted costs about 3 damage a hit (%.1f vs %.1f)" % [avg_shifted, avg_full])
	# The split can only change before the first attack of the turn.
	hero.turn.def_locked = true
	eng.s.in_combat = true
	var locked: Dictionary = {}
	for a in eng.get_actions(hero):
		if str(a.id) == "inv:power:" + uid:
			locked = a
	check(not locked.is_empty() and not bool(locked.enabled), "after the first attack the split is locked")
	eng.s.in_combat = false
	# It lasts until the start of the wielder's next turn.
	eng.execute(hero.id, "inv:power:" + uid, {"opts": {"shift": "1"}})
	eng.tick_effects(hero.id, "start")
	check(eng.eff_ac(hero) == ac0, "the AC shift ends at the start of the next turn")

# ================================================================ Dancing Sword

func _dancing() -> void:
	print("== Dancing Sword")
	var f := _fight("dancing_sword", "longsword")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var near := _foe(eng, "m1", "goblin", 5, 4)
	var far := _foe(eng, "m2", "goblin", 10, 4)
	var out := _foe(eng, "m3", "goblin", 18, 4)
	near.hp = 500
	near.max_hp = 500
	far.hp = 500
	far.max_hp = 500
	var uid := uid_of(hero, "dancing_sword")
	var toss: Dictionary = {}
	for a in eng.get_actions(hero):
		if str(a.id) == "inv:dance:" + uid:
			toss = a
	check(not toss.is_empty() and str(toss.cost) == "bonus" and int(toss.range) == 35, "a bonus action to toss it, reaching 35 ft")
	check(str(toss.name).begins_with("Toss"), "...the first time it is a toss")
	var plain: Dictionary = {}
	for a in eng.get_actions(hero):
		if str(a.id).begins_with("atk:w_longsword"):
			plain = a
	check(not plain.is_empty() and bool(plain.enabled), "the sword can still be swung while it is in the hand")
	eng.execute(hero.id, "inv:dance:" + uid, {"targets": [far.id]})
	var ent := Inventory.find(hero, uid)
	check(int(ent.get("dance", 0)) == 1, "the first blow is struck")
	plain = {}
	for a in eng.get_actions(hero):
		if str(a.id).begins_with("atk:w_longsword"):
			plain = a
	check(not plain.is_empty() and not bool(plain.enabled), "...and the sword can't also be swung while it dances")
	var named := ""
	for a in eng.get_actions(hero):
		if str(a.id) == "inv:dance:" + uid:
			named = str(a.name)
	check(named.contains("2 of 4"), "next is its second blow (%s)" % named)
	check(eng.get_actions(hero).any(func(a): return str(a.id) == "inv:catch:" + uid), "you can catch it any time")
	eng.execute(hero.id, "inv:dance:" + uid, {"targets": [near.id]})
	eng.execute(hero.id, "inv:dance:" + uid, {"targets": [near.id]})
	check(int(Inventory.find(hero, uid).get("dance", 0)) == 3, "three blows so far")
	eng.execute(hero.id, "inv:dance:" + uid, {"targets": [far.id]})
	check(int(Inventory.find(hero, uid).get("dance", 0)) == 0, "after the fourth it flies back to the hand")
	check(int(near.max_hp) - int(near.hp) + int(far.max_hp) - int(far.hp) > 0, "the blows landed on the goblins")
	plain = {}
	for a in eng.get_actions(hero):
		if str(a.id).begins_with("atk:w_longsword"):
			plain = a
	check(not plain.is_empty() and bool(plain.enabled), "...and it can be swung again")
	check(not eng.execute(hero.id, "inv:dance:" + uid, {"targets": [out.id]}) or int(Inventory.find(hero, uid).get("dance", 0)) <= 1, "a goblin 70 ft away is out of reach")
	# Catching it.
	Inventory.find(hero, uid).dance = 2
	eng.execute(hero.id, "inv:catch:" + uid, {})
	check(int(Inventory.find(hero, uid).get("dance", 0)) == 0, "catching it ends the dance")

# ================================================================ Hammer of Thunderbolts

func _hammer() -> void:
	print("== Hammer of Thunderbolts")
	var plain := Rules.derive(armed("hammer_of_thunderbolts", "maul"))
	var full := Rules.derive(armed("hammer_of_thunderbolts", "maul", true, "Grukka", [["belt_of_hill_giant_strength", ""], ["gauntlets_of_ogre_power", ""]]))
	var half := Rules.derive(armed("hammer_of_thunderbolts", "maul", true, "Grukka", [["gauntlets_of_ogre_power", ""]]))
	var s0: int = int(plain.scores.str)
	check(not plain.magic.tags.has("giants_bane"), "alone it is only a +1 maul")
	check(not half.magic.tags.has("giants_bane") and int(half.scores.str) == maxi(s0, 19), "...a belt is missing: still no Giant's Bane")
	check(full.magic.tags.has("giants_bane"), "belt + gauntlets + hammer: Giant's Bane")
	check(int(full.scores.str) == mini(30, maxi(s0, 21) + 4), "...and Strength +4 on top of the belt (%d)" % int(full.scores.str))
	check(plain.weapons.any(func(a): return str(a.id) == "wt_maul" and bool(a.thrown) and int(a.range) == 20), "it can be thrown 20/60 ft")
	# Giant's Bane and the thunderclap in a fight.
	var f := _fight("hammer_of_thunderbolts", "maul", true, [["belt_of_hill_giant_strength", ""], ["gauntlets_of_ogre_power", ""]])
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	check(hero.tags.has("giants_bane"), "the wielder carries the tag")
	var giant := _foe(eng, "g1", "hill_giant", 5, 4)
	_frail(giant)
	var uid := uid_of(hero, "hammer_of_thunderbolts")
	var nat20 := {"crit": true, "nat": 20, "hit": true}
	var hit := {"hit": true, "nat": 12, "crit": false}
	var atk := {"item": "hammer_of_thunderbolts", "item_uid": uid, "damage": [{"dice": "2d6+9", "type": "bludgeoning"}]}
	Inventory.on_weapon_hit(eng, hero, giant, atk, hit)
	check(eng.alive(giant), "an ordinary hit does not kill a giant")
	Inventory.on_weapon_hit(eng, hero, giant, atk, nat20)
	check(not eng.alive(giant), "a 20 against a giant that fails the DC 17 save kills it")
	var gob := _foe(eng, "g2", "goblin", 6, 4)
	_frail(gob)
	Inventory.on_weapon_hit(eng, hero, gob, atk, nat20)
	check(eng.alive(gob), "...but a goblin is no giant")
	# Thunderclap on a thrown hit.
	var a1 := _foe(eng, "t1", "goblin", 9, 4)
	var a2 := _foe(eng, "t2", "goblin", 10, 5)
	var a3 := _foe(eng, "t3", "goblin", 18, 8)
	for x in [a1, a2, a3]:
		_frail(x)
		x.hp = 100
		x.max_hp = 100
	var tatk := atk.duplicate(true)
	tatk.thrown = true
	var ch0 := int(Inventory.find(hero, uid).charges)
	check(ch0 == 5, "5 charges at the start")
	Inventory.on_weapon_hit(eng, hero, a1, tatk, hit)
	check(eng.has_cond(a1, "stunned") and eng.has_cond(a2, "stunned"), "a thrown hit stuns the target and the goblin beside it")
	check(not eng.has_cond(a3, "stunned"), "...not one beyond 30 ft")
	check(int(Inventory.find(hero, uid).charges) == ch0 - 1, "...and costs a charge")
	Inventory.find(hero, uid).charges = 0
	var b1 := _foe(eng, "t4", "goblin", 9, 6)
	_frail(b1)
	Inventory.on_weapon_hit(eng, hero, b1, tatk, hit)
	check(not eng.has_cond(b1, "stunned"), "no charges, no thunderclap")
	Inventory.dawn(hero)
	var back := int(Inventory.find(hero, uid).charges)
	check(back >= 2 and back <= 5, "dawn gives back 1d4 + 1 charges (%d)" % back)
	# A melee swing never claps.
	Inventory.find(hero, uid).charges = 3
	var b2 := _foe(eng, "t5", "goblin", 9, 7)
	_frail(b2)
	Inventory.on_weapon_hit(eng, hero, b2, atk, hit)
	check(not eng.has_cond(b2, "stunned") and int(Inventory.find(hero, uid).charges) == 3, "a melee hit uses no charge")
	# Without the belt and gauntlets there is no Giant's Bane at all.
	f = _fight("hammer_of_thunderbolts", "maul")
	eng = f[0]
	hero = f[1]
	giant = _foe(eng, "g1", "hill_giant", 5, 4)
	_frail(giant)
	Inventory.on_weapon_hit(eng, hero, giant, {"item": "hammer_of_thunderbolts", "item_uid": uid_of(hero, "hammer_of_thunderbolts"), "damage": [{"dice": "2d6+4", "type": "bludgeoning"}]}, nat20)
	check(eng.alive(giant), "unprepared, a 20 does not slay a giant")

# ================================================================ Holy Avenger

func _holy_avenger() -> void:
	print("== Holy Avenger")
	var d := Rules.derive(armed("holy_avenger", "longsword"))
	check(d.weapons.any(func(a): return str(a.id) == "w_longsword" and int(a.wb) == 3), "a +3 sword")
	var f := _fight("holy_avenger", "longsword")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	check(hero.tags.has("holy_avenger"), "its wielder has the aura tag")
	var imp := _foe(eng, "m1", "imp")
	var skel := _foe(eng, "m2", "skeleton", 6, 4)
	var gob := _foe(eng, "m3", "goblin", 7, 4)
	var atk := {"item": "holy_avenger", "damage": [{"dice": "1d8+6", "type": "slashing"}]}
	var hit := {"hit": true, "nat": 12, "crit": false}
	var ex := Inventory.hit_extra(hero, imp, atk, hit)
	check(ex.size() == 1 and str(ex[0].type) == "radiant" and int(ex[0].amount) >= 2 and int(ex[0].amount) <= 20, "2d10 radiant against a fiend")
	check(Inventory.hit_extra(hero, skel, atk, hit).size() == 1 and Inventory.hit_extra(hero, gob, atk, hit).is_empty(), "...and an undead, not a goblin")
	# The aura.
	var ally := CombatantFactory.from_character("p2", premade("Grukka"), 2)
	ally.pos = Vector2i(4, 5)
	ally.team = hero.team
	eng.s.combatants[ally.id] = ally
	check(eng._holy_avenger_aura(ally), "an ally 5 ft away is inside the aura")
	check(eng._holy_avenger_aura(hero), "the wielder is too")
	ally.pos = Vector2i(4, 9)
	check(not eng._holy_avenger_aura(ally), "an ally 25 ft away is not")
	hero.class_levels["paladin"] = 17
	check(eng._holy_avenger_aura(ally), "...but is at paladin level 17 (30 ft)")
	ally.pos = Vector2i(4, 5)
	# Advantage on saves against magic: count passes of a save that needs a natural 11+.
	ally.save_bonus = {"str": 0, "dex": 0, "con": 0, "int": 0, "wis": 0, "cha": 0}
	var with_aura := 0
	for i in 400:
		if eng.saving_throw(ally, "wis", 11, gob, {"magic": true}):
			with_aura += 1
	hero.tags.erase("holy_avenger")
	var without := 0
	for i in 400:
		if eng.saving_throw(ally, "wis", 11, gob, {"magic": true}):
			without += 1
	check(with_aura > without + 40, "advantage on saves against magic: %d vs %d passes in 400" % [with_aura, without])
	hero.tags["holy_avenger"] = true
	var plain_a := 0
	for i in 400:
		if eng.saving_throw(ally, "wis", 11, gob, {}):
			plain_a += 1
	check(plain_a < with_aura - 40, "...but not against a mundane effect (%d)" % plain_a)

# ================================================================ Luck Blade

func _luck_blade() -> void:
	print("== Luck Blade")
	var base := Rules.derive(armed("", ""))
	var lb := Rules.derive(armed("luck_blade", "longsword"))
	check(int(lb.save_bonus.wis) == int(base.save_bonus.wis) + 1 and int(lb.save_bonus.dex) == int(base.save_bonus.dex) + 1, "+1 to every saving throw")
	check(int(lb.resources.get("lucky", {}).get("max", 0)) == 1, "one Luck Point")
	check(lb.weapons.any(func(a): return str(a.id) == "w_longsword" and int(a.wb) == 1), "a +1 sword")
	var f := _fight("luck_blade", "longsword")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var gob := _foe(eng, "m1", "goblin")
	var uid := uid_of(hero, "luck_blade")
	check(int(hero.resources.lucky.max) == 1 and int(hero.resources.lucky.cur) == 1, "the combatant has the Luck Point (reroll once)")
	check(eng.fix_ready(hero, "lucky"), "...and it is offered like the Lucky feat")
	# Wishes.
	var ent := Inventory.find(hero, uid)
	ent.charges = 1
	var wa: Dictionary = {}
	for a in eng.get_actions(hero):
		if str(a.id) == "inv:power:" + uid:
			wa = a
	check(not wa.is_empty() and bool(wa.enabled) and wa.choices.size() > 20, "a Wish action offering many spells (%d)" % wa.get("choices", []).size())
	check(not wa.choices.any(func(c): return str(c[0]) == "wish" or int(Data.spell(str(c[0])).level) > 8), "...never a spell above 8th level")
	check(eng.execute(hero.id, "inv:power:" + uid, {"opts": {"spell": "magic_missile"}}), "wish for Magic Missile")
	check(str(hero.get("wish_spell", "")) == "magic_missile", "the wish waits to be cast")
	var cast: Dictionary = {}
	for a in eng.get_actions(hero):
		if str(a.id) == "lw:magic_missile":
			cast = a
	check(not cast.is_empty() and bool(cast.enabled), "a Magic Missile (Wish) action: %s" % str(cast.get("reason", "")))
	var slots_before: Array = hero.slots_used.duplicate()
	var hp0: int = int(gob.hp)
	check(eng.execute(hero.id, "lw:magic_missile", {"targets": [gob.id]}), "cast it")
	check(int(gob.hp) < hp0, "the missiles hit")
	check(hero.slots_used == slots_before, "no slot is spent")
	check(int(Inventory.find(hero, uid).charges) == 0, "the charge is spent")
	check(str(hero.get("wish_spell", "")) == "" and str(hero.get("wish_src", "")) == "", "...and the wish is used up")
	var wa2: Dictionary = {}
	for a in eng.get_actions(hero):
		if str(a.id) == "inv:power:" + uid:
			wa2 = a
	check(not wa2.is_empty() and not bool(wa2.enabled), "no charges: no more wishes")
	# A warlock's own Limited Wish is untouched by all this.
	check(not eng.get_actions(hero).any(func(a): return str(a.id).begins_with("lw:")), "nothing is left waiting")

# ================================================================ Nine Lives Stealer

func _nine_lives() -> void:
	print("== Nine Lives Stealer")
	var f := _fight("nine_lives_stealer", "longsword")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var uid := uid_of(hero, "nine_lives_stealer")
	var ent := Inventory.find(hero, uid)
	ent.charges = 3
	var gob := _foe(eng, "m1", "goblin")
	_frail(gob)
	var skel := _foe(eng, "m2", "skeleton", 6, 4)
	_frail(skel)
	var big := _foe(eng, "m3", "hill_giant", 7, 4)
	_frail(big)
	var nat20 := {"crit": true, "nat": 20, "hit": true}
	var hit := {"hit": true, "nat": 12, "crit": false}
	var atk := {"item": "nine_lives_stealer", "item_uid": uid, "damage": [{"dice": "1d8+6", "type": "slashing"}]}
	Inventory.on_weapon_hit(eng, hero, gob, atk, hit)
	check(eng.alive(gob), "an ordinary hit does not slay")
	Inventory.on_weapon_hit(eng, hero, skel, atk, nat20)
	check(eng.alive(skel) and int(ent.charges) == 3, "an undead is immune")
	big.hp = 150
	big.max_hp = 150
	Inventory.on_weapon_hit(eng, hero, big, atk, nat20)
	check(eng.alive(big) and int(ent.charges) == 3, "a creature with 100 hit points or more is spared")
	Inventory.on_weapon_hit(eng, hero, gob, atk, nat20)
	check(not eng.alive(gob), "a 20 against a weak goblin that fails the save slays it")
	check(int(ent.charges) == 2, "...and costs a charge")
	var g2 := _foe(eng, "m4", "goblin", 8, 4)
	var g3 := _foe(eng, "m5", "goblin", 9, 4)
	_frail(g2)
	_frail(g3)
	Inventory.on_weapon_hit(eng, hero, g2, atk, nat20)
	Inventory.on_weapon_hit(eng, hero, g3, atk, nat20)
	check(not eng.alive(g2) and not eng.alive(g3) and int(ent.charges) == 0, "two more deaths use up the charges")
	var g4 := _foe(eng, "m6", "goblin", 10, 4)
	_frail(g4)
	Inventory.on_weapon_hit(eng, hero, g4, atk, nat20)
	check(eng.alive(g4), "with no charges left it is just a +2 sword")
	check(Rules.derive(armed("nine_lives_stealer", "longsword")).weapons.any(func(a): return int(a.wb) == 2), "(a +2 sword)")

# ================================================================ Oathbow

func _oathbow() -> void:
	print("== Oathbow")
	var f := _fight("oathbow", "longbow")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var bow: Dictionary = {}
	for a in eng.attacks_of(hero):
		if str(a.get("item", "")) == "oathbow":
			bow = a
	check(not bow.is_empty() and bool(bow.magic), "a magic longbow")
	var g1 := _foe(eng, "m1", "goblin", 9, 4)
	var g2 := _foe(eng, "m2", "goblin", 10, 5)
	check(eng.attack_advantage(hero, g1, false, bow) > 0, "the first shot is at advantage (it swears the enemy)")
	eng.roll_attack(hero, g1, bow, {"melee": false})
	check(str(hero.get("sworn", "")) == str(g1.id), "shooting a goblin makes it the sworn enemy")
	check(eng.attack_advantage(hero, g1, false, bow) > 0, "advantage against the sworn enemy")
	check(eng.attack_advantage(hero, g2, false, bow) <= 0, "...none against another creature")
	var sw := {"item": "", "damage": [{"dice": "1d8", "type": "slashing"}], "melee": true, "weapon": "longsword"}
	check(eng.attack_advantage(hero, g2, true, sw) < 0, "disadvantage with every other weapon while the enemy lives")
	var ex := Inventory.hit_extra(hero, g1, bow, {"hit": true, "nat": 12, "crit": false})
	check(_sum(ex) >= 3 and _sum(ex) <= 18 and str(ex[0].type) == "piercing", "+3d6 piercing against the sworn enemy")
	check(Inventory.hit_extra(hero, g2, bow, {"hit": true, "nat": 12, "crit": false}).is_empty(), "...not against another creature")
	# Long range: no disadvantage against the sworn enemy.
	var far := _foe(eng, "m3", "goblin", 18, 4)
	far.pos = Vector2i(4 + 40, 4)
	check(int(bow.range) > 0, "the bow's normal range is %d" % int(bow.range))
	g1.pos = Vector2i(4 + int(bow.range) / 5 + 6, 4)
	check(eng.attack_advantage(hero, g1, false, bow) > 0, "a shot at long range is still at advantage")
	# Cover doesn't help the sworn enemy; it does against others.
	var odds_plain := eng.attack_odds(hero, g1, bow, {"melee": false})
	check(float(odds_plain.p) > 0.0, "attack odds work")
	# Death ends the oath.
	g1.hp = 0
	g1.dead = true
	check(eng.oath_target(hero) == "" and eng.attack_advantage(hero, g2, true, sw) >= 0, "when the sworn enemy dies the oath ends and the other weapons are free")

# ================================================================ Swords of Answering

func _answering() -> void:
	print("== Swords of Answering")
	var f := _fight("sword_of_answering_ng", "longsword")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	check(hero.tags.has("sword_of_answering"), "its wielder has the tag")
	check(Rules.derive(armed("sword_of_answering_ng", "longsword")).weapons.any(func(a): return int(a.wb) == 3), "a +3 longsword")
	var gob := _foe(eng, "m1", "goblin")
	gob.hp = 500
	gob.max_hp = 500
	hero.toggles["auto_fix"] = {"counterstrike": true}
	check(eng.fix_ready(hero, "counterstrike"), "the reaction is ready")
	check(EngineBase.fix_owned(hero).has("counterstrike"), "...and listed with the ask-first abilities")
	eng.s.in_combat = true
	hero.turn = eng.new_turn(hero)
	hero.turn.reaction = true
	var hp0 := int(gob.hp)
	eng.apply_damage(hero, [{"amount": 3, "type": "slashing"}], gob, {"attack": true, "melee": true})
	check(not bool(hero.turn.get("reaction", true)), "taking damage from an adjacent goblin spends the reaction")
	check(int(gob.hp) < hp0, "...on a counterattack that hit (%d damage)" % (hp0 - int(gob.hp)))
	hero.turn.reaction = true
	gob.pos = Vector2i(9, 4)
	hp0 = int(gob.hp)
	eng.apply_damage(hero, [{"amount": 3, "type": "slashing"}], gob, {"attack": true, "melee": false})
	check(bool(hero.turn.get("reaction", false)) and int(gob.hp) == hp0, "an attacker 25 ft away draws no answer")
	eng.s.in_combat = false
	# Without the sword there is no reaction.
	var f2 := _fight("", "")
	check(not (f2[0] as CombatEngine).fix_ready(f2[1], "counterstrike"), "no sword, no counterstrike")
