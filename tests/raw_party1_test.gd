extends Node
## Combat RAW test plan, chat 2: the party's level-1 features, with exact numbers and limits (2014 PHB, TCoE for the
## artificer). Uses tests/helpers/party_fixture.gd and fixed dice.
## Run: Godot --headless --path . res://tests/raw_party1_test.tscn   (exit code 1 on failure)
##
## Known simplifications, not asserted here:
## - Martial Arts asks that the monk wields only monk weapons. The sheet's weapon list also holds what is carried
##   (the fixture's darts), so only armor, a shield and the weapon the Attack action was made with are checked.
## - Magical Tinkering asks for tools "in hand". Carrying thieves' tools or artisan's tools is enough.

const PF = preload("res://tests/helpers/party_fixture.gd")

var eng: CombatEngine
var fails := 0
var passes := 0

func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
		print("  ok   ", what)
	else:
		fails += 1
		print("  FAIL ", what)

func _ready() -> void:
	_martial_arts()
	_unarmored_defense()
	_lay_on_hands()
	_divine_sense()
	_blessing()
	_domain_spells()
	_sneak_attack()
	_expertise()
	_tinkering()
	_cantrips()
	PF.real_dice()
	print("raw_party1_test: %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

func dummy(mid: String, at: Vector2i, ac := 10, team := "enemy") -> Dictionary:
	var m := PF.add_mon(eng, mid, at, team)
	m.max_hp = 999
	m.hp = 999
	m.ac = ac
	return m

func hp_lost(t: Dictionary, f: Callable) -> int:
	var before: int = int(t.hp)
	f.call()
	return before - int(t.hp)

func action(c: Dictionary, aid: String) -> Dictionary:
	for a in eng.get_actions(c):
		if str(a.id) == aid:
			return a
	return {}

func usable(c: Dictionary, aid: String) -> bool:
	var a := action(c, aid)
	return not a.is_empty() and bool(a.enabled)

func attack_of(c: Dictionary, id: String) -> Dictionary:
	for a in eng.attacks_of(c):
		if str(a.id) == id:
			return a
	return {}

func eq(armor: String, shield: bool, weapons: Array) -> Dictionary:
	return {"equipment": {"armor": armor, "shield": shield, "weapons": weapons, "weapon_bonus": 0, "armor_bonus": 0}}

# ---------------------------------------------------------------- monk: Martial Arts (PHB p.78)

func _martial_arts() -> void:
	print("== Martial Arts (PHB 78)")
	eng = PF.engine()
	var weapons := ["shortsword", "club", "longsword", "dart"]
	var monk := PF.add_pc(eng, PF.sheet("monk", 1, {"monk": eq("", false, weapons)}), Vector2i(5, 5))
	var gob := dummy("goblin", Vector2i(6, 5))
	var dex: int = int(monk.mods.dex)
	check(dex == 3 and int(monk.mods.str) == 0, "fixture: monk with DEX +3, STR +0")
	var ua := attack_of(monk, "unarmed")
	check(str(ua.ability) == "dex" and int(ua.to_hit) == dex + 2, "PHB 78: an unarmed strike attacks with DEX (+5 to hit)")
	check(str(ua.damage[0].dice) == "1d4+3", "PHB 78: an unarmed strike deals 1d4 + DEX (got %s)" % str(ua.damage[0].dice))
	var club := attack_of(monk, "w_club")
	check(str(club.ability) == "dex" and int(club.to_hit) == 5, "PHB 78: a club is a monk weapon and attacks with DEX")
	check(str(club.die) == "1d4", "PHB 78: a club keeps d4 (its die equals the martial arts die)")
	var ss := attack_of(monk, "w_shortsword")
	check(str(ss.ability) == "dex" and str(ss.die) == "1d6", "PHB 78: a shortsword is a monk weapon and keeps its better d6")
	var ls := attack_of(monk, "w_longsword")
	check(str(ls.ability) == "str" and not ls.get("monk", false), "PHB 78: a longsword (martial, not a shortsword) is no monk weapon: STR")

	var strong := PF.add_pc(eng, PF.sheet("monk", 1, {"monk": {"base_scores": {"str": 15, "dex": 10, "con": 14, "int": 8, "wis": 15, "cha": 8}, "race": "human", "subrace": ""}}), Vector2i(2, 12))
	check(str(attack_of(strong, "unarmed").ability) == "str", "PHB 78: DEX is a choice: a monk with more STR keeps STR")
	for row in [[5, "1d6"], [11, "1d8"], [17, "1d10"]]:
		var m := CombatantFactory.from_character("x", PF.sheet("monk", int(row[0])), 1)
		var d := ""
		for a in m.attacks:
			if a.get("unarmed", false):
				d = str(a.die)
		check(d == str(row[1]), "PHB 78: the martial arts die at monk level %d is %s (got %s)" % [int(row[0]), row[1], d])

	print("== Martial Arts: the bonus-action strike")
	PF.fight(eng, monk)
	check(not usable(monk, "martial_arts"), "PHB 78: no bonus strike before the Attack action")
	check(not eng.execute(monk.id, "martial_arts", {"targets": [gob.id]}) and int(monk.turn.bonus) == 1, "PHB 78: trying anyway is refused and keeps the bonus action")
	check(eng.execute(monk.id, "atk:w_shortsword", {"targets": [gob.id]}), "the monk takes the Attack action with the shortsword")
	check(usable(monk, "martial_arts"), "PHB 78: after the Attack action with a monk weapon, the bonus strike is open")
	PF.all_dice(3)
	PF.d20([15])
	var dealt := hp_lost(gob, func(): eng.execute(monk.id, "martial_arts", {"targets": [gob.id]}))
	check(dealt == 6 and int(monk.turn.bonus) == 0, "PHB 78: the bonus strike is 1d4 (3) + DEX 3 and spends the bonus action (got %d)" % dealt)
	PF.real_dice()
	check(not usable(monk, "martial_arts"), "PHB 78: only one: the bonus action is gone")
	PF.give_turn(eng, monk)
	check(eng.execute(monk.id, "atk:unarmed", {"targets": [gob.id]}) and usable(monk, "martial_arts"), "PHB 78: the Attack action with an unarmed strike opens it too")
	PF.give_turn(eng, monk)
	check(eng.execute(monk.id, "atk:w_longsword", {"targets": [gob.id]}), "the monk takes the Attack action with a longsword")
	check(not usable(monk, "martial_arts"), "PHB 78: an Attack action with a weapon that isn't a monk weapon gives no bonus strike")
	PF.give_turn(eng, monk)
	check(eng.execute(monk.id, "dodge", {}) and not usable(monk, "martial_arts"), "PHB 78: nor does another action (Dodge)")
	PF.give_turn(eng, monk)
	monk.turn.action = 0
	PF.d20([10])
	eng._attack_with(monk, gob, ss, {"opportunity": true})
	check(not usable(monk, "martial_arts"), "PHB 78: nor does an attack that isn't the Attack action")
	PF.real_dice()

	print("== Martial Arts: not in armor, not with a shield")
	for row in [["leather armor", eq("leather", false, ["shortsword", "club"])], ["a shield", eq("", true, ["shortsword", "club"])]]:
		eng = PF.engine()
		var c := PF.add_pc(eng, PF.sheet("monk", 1, {"monk": row[1]}), Vector2i(5, 5))
		var g := dummy("goblin", Vector2i(6, 5))
		var u := attack_of(c, "unarmed")
		check(str(u.ability) == "str" and str(u.damage[0].dice) in ["1", "1+0"], "PHB 78: with %s an unarmed strike is 1 + STR (got %s, %s)" % [row[0], u.ability, str(u.damage[0].dice)])
		check(str(attack_of(c, "w_club").ability) == "str", "PHB 78: with %s a club attacks with STR" % row[0])
		check(str(attack_of(c, "w_shortsword").ability) == "dex", "PHB 147: with %s a shortsword may still use DEX (finesse)" % row[0])
		PF.fight(eng, c)
		eng.execute(c.id, "atk:w_shortsword", {"targets": [g.id]})
		check(not usable(c, "martial_arts"), "PHB 78: with %s there is no bonus-action strike" % row[0])

# ---------------------------------------------------------------- monk: Unarmored Defense (PHB p.78)

func _unarmored_defense() -> void:
	print("== Unarmored Defense (PHB 78)")
	var bare := CombatantFactory.from_character("x", PF.sheet("monk", 1), 1)
	var dex: int = int(bare.mods.dex)
	var wis: int = int(bare.mods.wis)
	check(dex == 3 and wis == 3 and int(bare.ac) == 16, "PHB 78: AC 10 + DEX 3 + WIS 3 = 16 (got %d)" % int(bare.ac))
	var lea := CombatantFactory.from_character("x", PF.sheet("monk", 1, {"monk": eq("leather", false, [])}), 1)
	check(int(lea.ac) == 11 + dex, "PHB 78: in leather armor no WIS: 11 + DEX (got %d)" % int(lea.ac))
	var sh := CombatantFactory.from_character("x", PF.sheet("monk", 1, {"monk": eq("", true, [])}), 1)
	check(int(sh.ac) == 10 + dex + 2, "PHB 78: with a shield no WIS: 10 + DEX + 2 (got %d)" % int(sh.ac))
	var up := CombatantFactory.from_character("x", PF.sheet("monk", 8), 1)
	check(int(up.ac) == 10 + int(up.mods.dex) + int(up.mods.wis), "PHB 78: it follows DEX and WIS as they grow (level 8)")

# ---------------------------------------------------------------- paladin: Lay on Hands (PHB p.84)

func _lay_on_hands() -> void:
	print("== Lay on Hands (PHB 84)")
	for lv in [1, 2, 5, 11, 20]:
		var p := CombatantFactory.from_character("x", PF.sheet("paladin", lv), 1)
		check(int(p.resources.lay_on_hands.max) == 5 * lv, "PHB 84: the pool at level %d is %d" % [lv, 5 * lv])
	eng = PF.engine()
	var pal := PF.add_pc(eng, PF.sheet("paladin", 3), Vector2i(5, 5))
	var ally := PF.add_pc(eng, PF.sheet("rogue", 3), Vector2i(6, 5))
	var far := PF.add_pc(eng, PF.sheet("monk", 3), Vector2i(12, 12))
	var foe := dummy("goblin", Vector2i(15, 2))
	PF.fight(eng, pal)
	var pool := func() -> int: return int(pal.resources.lay_on_hands.cur)
	ally.max_hp = 60
	ally.hp = 30
	check(eng.execute(pal.id, "lay_on_hands", {"targets": [ally.id], "opts": {"amount": 4}}), "Lay on Hands is used on an ally within reach")
	check(int(ally.hp) == 34 and pool.call() == 11, "PHB 84: 4 points heal 4 and leave 11 of 15")
	check(int(pal.turn.action) == 0, "PHB 84: it takes the action")
	PF.give_turn(eng, pal)
	check(eng.execute(pal.id, "lay_on_hands", {"targets": [ally.id], "opts": {"amount": 40}}), "asking for more than the pool")
	check(int(ally.hp) == 45 and pool.call() == 0, "PHB 84: never more than what is left in the pool (11)")
	PF.give_turn(eng, pal)
	check(not eng.execute(pal.id, "lay_on_hands", {"targets": [ally.id], "opts": {"amount": 1}}) and int(ally.hp) == 45, "PHB 84: an empty pool heals nothing")
	pal.resources.lay_on_hands.cur = 15
	PF.give_turn(eng, pal)
	ally.hp = 58
	check(eng.execute(pal.id, "lay_on_hands", {"targets": [ally.id], "opts": {"amount": 10}}) and int(ally.hp) == 60 and pool.call() == 13, "PHB 84: healing stops at the maximum and only those 2 points are spent")
	PF.give_turn(eng, pal)
	far.hp = 5
	check(not eng.execute(pal.id, "lay_on_hands", {"targets": [far.id]}) and pool.call() == 13 and int(pal.turn.action) == 1, "PHB 84: touch: a creature out of reach is refused, nothing spent")
	pal.hp = 10
	check(eng.execute(pal.id, "lay_on_hands", {"targets": [pal.id], "opts": {"amount": 3}}) and int(pal.hp) == 13, "PHB 84: the paladin can touch themself")

	print("== Lay on Hands: poison and disease")
	pal.resources.lay_on_hands.cur = 15
	PF.give_turn(eng, pal)
	eng.add_effect(ally, {"name": "Poisoned A", "cond": "poisoned", "src": foe.id, "rounds": 99, "tick_cid": "none"})
	eng.add_effect(ally, {"name": "Poisoned B", "cond": "poisoned", "src": pal.id, "rounds": 99, "tick_cid": "none"})
	ally.hp = 40
	check(eng.execute(pal.id, "lay_on_hands", {"targets": [ally.id], "opts": {"cure": true}}), "curing a poison")
	check(pool.call() == 10, "PHB 84: neutralizing one poison costs 5 points")
	check(int(ally.hp) == 40, "PHB 84: points spent on a cure don't also heal")
	check(ally.effects.filter(func(e): return e.get("cond", "") == "poisoned").size() == 1, "PHB 84: one poison per 5 points: the second poison is still there")
	eng.remove_effects_where(ally, func(e): return e.get("cond", "") == "poisoned")
	PF.give_turn(eng, pal)
	eng.add_effect(ally, {"name": "Sewer fever", "disease": true, "spell": "sewer_fever", "src": foe.id, "rounds": 9999, "tick_cid": "none"})
	eng.add_effect(ally, {"name": "Sight rot", "disease": true, "spell": "sight_rot", "src": foe.id, "rounds": 9999, "tick_cid": "none"})
	check(eng.execute(pal.id, "lay_on_hands", {"targets": [ally.id], "opts": {"cure": true}}) and pool.call() == 5, "PHB 84: curing a disease costs 5 points")
	check(ally.effects.filter(func(e): return e.get("disease", false)).size() == 1, "PHB 84: one disease per 5 points: the other is still there")
	PF.give_turn(eng, pal)
	pal.resources.lay_on_hands.cur = 4
	check(not eng.execute(pal.id, "lay_on_hands", {"targets": [ally.id], "opts": {"cure": true}}) and pool.call() == 4 and int(pal.turn.action) == 1, "PHB 84: with 4 points left there is no cure, and nothing is spent")
	pal.resources.lay_on_hands.cur = 15
	for kind in ["undead", "construct"]:
		var t := dummy("goblin", Vector2i(5, 6), 10, "party")
		t.type = kind
		t.hp = 10
		check(not eng.execute(pal.id, "lay_on_hands", {"targets": [t.id]}) and int(t.hp) == 10 and pool.call() == 15 and int(pal.turn.action) == 1, "PHB 84: no effect on a %s, nothing spent" % kind)
		eng.s.combatants.erase(t.id)

# ---------------------------------------------------------------- paladin: Divine Sense (PHB p.84)

func _divine_sense() -> void:
	print("== Divine Sense (PHB 84)")
	for row in [[8, 0], [10, 1], [12, 2], [16, 4], [18, 5]]:
		# Human: +1 to the base score.
		var ch: Dictionary = PF.sheet("paladin", 1, {"paladin": {"base_scores": {"str": 15, "dex": 8, "con": 14, "int": 8, "wis": 10, "cha": int(row[0]) - 1}}})
		var p := CombatantFactory.from_character("x", ch, 1)
		var got: int = int(p.resources.get("divine_sense", {}).get("max", 0))
		check(int(p.scores.cha) == int(row[0]) and got == int(row[1]), "PHB 84: 1 + CHA modifier uses: CHA %d gives %d (got %d)" % [int(row[0]), int(row[1]), got])
	eng = PF.engine()
	var pal := PF.add_pc(eng, PF.sheet("paladin", 1), Vector2i(5, 5))
	var zom := dummy("zombie", Vector2i(12, 5))       # 35 ft
	var far := dummy("zombie", Vector2i(19, 5))       # 70 ft
	var gob := dummy("goblin", Vector2i(7, 7))
	PF.fight(eng, pal)
	var before: int = int(pal.resources.divine_sense.cur)
	check(before == 4, "fixture: CHA 16, four uses")
	check(eng.execute(pal.id, "divine_sense", {}) and int(pal.turn.action) == 0 and int(pal.resources.divine_sense.cur) == 3, "PHB 84: an action and one use")
	var sensed := func(t: Dictionary) -> bool: return t.effects.any(func(e): return e.get("tag", "") == "divine_sensed")
	check(sensed.call(zom), "PHB 84: undead within 60 ft are sensed")
	check(not sensed.call(far), "PHB 84: undead at 70 ft are not")
	check(not sensed.call(gob), "PHB 84: a humanoid is not")
	pal.resources.divine_sense.cur = 0
	PF.give_turn(eng, pal)
	check(not usable(pal, "divine_sense"), "PHB 84: no uses left, no Divine Sense")
	eng.end_combat()
	eng.short_rest()
	check(int(pal.resources.divine_sense.cur) == 0, "PHB 84: a short rest gives none back")
	eng.long_rest()
	check(int(pal.resources.divine_sense.cur) == 4, "PHB 84: a long rest gives them all back")

# ---------------------------------------------------------------- cleric: Blessing of the Trickster (PHB p.63)

func _blessing() -> void:
	print("== Blessing of the Trickster (PHB 63)")
	eng = PF.engine()
	var cle := PF.add_pc(eng, PF.sheet("cleric", 1), Vector2i(5, 5))
	var rog := PF.add_pc(eng, PF.sheet("rogue", 1), Vector2i(6, 5))
	var monk := PF.add_pc(eng, PF.sheet("monk", 1), Vector2i(4, 5))
	var far := PF.add_pc(eng, PF.sheet("paladin", 1), Vector2i(12, 12))
	dummy("goblin", Vector2i(20, 14))
	PF.fight(eng, cle)
	var blessed := func(t: Dictionary) -> bool: return t.effects.any(func(e): return e.get("tag", "") == "trickster_blessing")
	check(not eng.execute(cle.id, "blessing_of_the_trickster", {"targets": [cle.id]}) and not blessed.call(cle) and int(cle.turn.action) == 1, "PHB 63: the cleric can't bless themself, and keeps the action")
	check(not eng.execute(cle.id, "blessing_of_the_trickster", {"targets": [far.id]}) and not blessed.call(far), "PHB 63: touch: not a creature out of reach")
	check(eng.execute(cle.id, "blessing_of_the_trickster", {"targets": [rog.id]}) and int(cle.turn.action) == 0, "PHB 63: it takes the action")
	check(blessed.call(rog) and eng.skill_adv(rog, "stealth"), "PHB 63: advantage on Stealth checks")
	check(not eng.skill_adv(rog, "perception") and not eng.skill_adv(rog, "acrobatics"), "PHB 63: and on no other check")
	PF.d20([3, 18])
	var r: Dictionary = eng.ability_check(rog, {"skill": "stealth"})
	check(Dice.rig_left(20) == 0, "PHB 63: a Stealth check by the blessed rogue rolls two d20s")
	PF.real_dice()
	PF.give_turn(eng, cle)
	check(eng.execute(cle.id, "blessing_of_the_trickster", {"targets": [monk.id]}), "PHB 63: blessing someone else")
	check(blessed.call(monk) and not blessed.call(rog), "PHB 63: using it again ends the earlier blessing")
	eng.end_combat()
	eng.pass_time(590)
	check(blessed.call(monk), "PHB 63: still there after 59 minutes")
	eng.pass_time(20)
	check(not blessed.call(monk), "PHB 63: gone after 1 hour")

# ---------------------------------------------------------------- cleric: domain spells (PHB p.58, 63)

func _domain_spells() -> void:
	print("== domain spells (PHB 58)")
	for row in [[1, ["charm_person", "disguise_self"]], [3, ["mirror_image", "pass_without_trace"]], [5, ["blink", "dispel_magic"]],
			[7, ["dimension_door", "polymorph"]], [9, ["dominate_person", "modify_memory"]]]:
		var ch: Dictionary = PF.sheet("cleric", int(row[0]))
		var info: Dictionary = {}
		for i in Rules.prepare_info(ch):
			if str(i["class"]) == "cleric":
				info = i
		for sid in row[1]:
			check(sid in info.always, "PHB 63: %s is always prepared at cleric level %d" % [sid, int(row[0])])
		var wis: int = int(Rules.derive(ch).mods.wis)
		check(int(info.limit) == maxi(1, wis + int(row[0])), "PHB 58: they don't count: still WIS + level = %d to prepare at level %d" % [maxi(1, wis + int(row[0])), int(row[0])])
	var c1: Dictionary = PF.sheet("cleric", 1)
	for i in Rules.prepare_info(c1):
		check(not "mirror_image" in i.always, "PHB 63: a 3rd-level domain spell is not there at level 1")
		check(not i.prepared.any(func(x): return x in i.always), "PHB 58: no domain spell takes a place among the prepared ones")
	eng = PF.engine()
	var cle := PF.add_pc(eng, c1, Vector2i(5, 5))
	dummy("goblin", Vector2i(7, 5))
	PF.fight(eng, cle)
	var ids: Array = eng.get_actions(cle).filter(func(a): return a.kind == "spell").map(func(a): return str(a.get("spell", "")))
	check("charm_person" in ids and "disguise_self" in ids, "PHB 63: both 1st-level domain spells can be cast in a fight without preparing them")

# ---------------------------------------------------------------- rogue: Sneak Attack (PHB p.96)

func _sneak_attack() -> void:
	print("== Sneak Attack (PHB 96)")
	eng = PF.engine()
	var rog := PF.add_pc(eng, PF.sheet("rogue", 1, {"rogue": eq("leather", false, ["rapier", "shortbow", "mace", "dagger", "javelin"])}), Vector2i(5, 5))
	var ally := PF.add_pc(eng, PF.sheet("paladin", 1), Vector2i(7, 6))
	var gob := dummy("goblin", Vector2i(6, 5))
	PF.fight(eng, rog)
	var rapier := attack_of(rog, "w_rapier")
	var sneaks := func(atk: Dictionary, adv: int) -> bool:
		rog.once_turn = {}
		var ctx := {}
		eng.weapon_damage(rog, gob, atk, {"adv": adv, "crit": false}, ctx)
		return ctx.get("sneak", false)
	check(sneaks.call(rapier, 0), "PHB 96: finesse weapon, an ally within 5 ft of the target, a straight roll")
	check(sneaks.call(rapier, 1), "PHB 96: finesse weapon, advantage and an ally")
	check(not sneaks.call(rapier, -1), "PHB 96: never with disadvantage, ally or not")
	ally.pos = Vector2i(15, 12)
	check(not sneaks.call(rapier, 0), "PHB 96: no advantage and no ally near the target: no Sneak Attack")
	check(sneaks.call(rapier, 1), "PHB 96: advantage alone is enough")
	ally.pos = Vector2i(8, 5)
	check(not sneaks.call(rapier, 0), "PHB 96: an ally 10 ft from the target is too far")
	ally.pos = Vector2i(7, 6)
	for cond in ["incapacitated", "stunned", "paralyzed"]:
		eng.add_effect(ally, {"name": cond, "cond": cond, "src": gob.id, "rounds": 99, "tick_cid": "none"})
		check(not sneaks.call(rapier, 0), "PHB 96: an ally who is %s doesn't count" % cond)
		eng.remove_effects_where(ally, func(e): return e.get("cond", "") == cond)
	ally.hp = 0
	check(not sneaks.call(rapier, 0), "PHB 96: an ally at 0 hit points doesn't count")
	ally.hp = int(ally.max_hp)
	eng.remove_effects_where(ally, func(e): return e.get("cond", "") in ["unconscious", "prone"])
	check(sneaks.call(attack_of(rog, "w_shortbow"), 0), "PHB 96: a ranged weapon works")
	check(sneaks.call(attack_of(rog, "w_dagger"), 0), "PHB 96: a dagger in melee works")
	check(sneaks.call(attack_of(rog, "wt_dagger"), 0), "PHB 96: a thrown dagger works (finesse)")
	check(not sneaks.call(attack_of(rog, "w_mace"), 1), "PHB 96: a mace doesn't, even with advantage (no finesse, not ranged)")
	check(not sneaks.call(attack_of(rog, "wt_javelin"), 1), "PHB 96: a thrown javelin doesn't (a melee weapon without finesse)")
	check(not sneaks.call(attack_of(rog, "unarmed"), 1), "PHB 96: an unarmed strike doesn't")

	print("== Sneak Attack: once per turn, not once per round")
	rog.once_turn = {}
	PF.give_turn(eng, rog)
	PF.all_dice(3)
	# Rapier 1d8 (3) + DEX 3 = 6; Sneak Attack 1d6 (3) makes 9.
	PF.d20([15])
	var first := hp_lost(gob, func(): eng._attack_with(rog, gob, rapier))
	PF.d20([15])
	var second := hp_lost(gob, func(): eng._attack_with(rog, gob, rapier))
	check(first == 9 and second == 6, "PHB 96: the first hit of the turn gets it (9), the second doesn't (6) (got %d, %d)" % [first, second])
	PF.give_turn(eng, gob)
	eng.s.turn_serial = int(eng.s.get("turn_serial", 0)) + 1
	PF.d20([15])
	var oa := hp_lost(gob, func(): eng._attack_with(rog, gob, rapier, {"opportunity": true}))
	check(oa == 9, "PHB 96: an opportunity attack on the enemy's turn gets it again (got %d)" % oa)
	PF.d20([15])
	var oa2 := hp_lost(gob, func(): eng._attack_with(rog, gob, rapier, {"opportunity": true}))
	check(oa2 == 6, "PHB 96: but only once in that turn too (got %d)" % oa2)
	rog.once_turn = {}
	PF.d20([2])
	gob.ac = 30
	eng._attack_with(rog, gob, rapier)
	gob.ac = 10
	PF.d20([15])
	var after_miss := hp_lost(gob, func(): eng._attack_with(rog, gob, rapier))
	check(after_miss == 9, "PHB 96: a miss doesn't use it up (got %d)" % after_miss)
	PF.real_dice()
	for row in [[1, 1], [2, 1], [3, 2], [5, 3], [11, 6], [19, 10], [20, 10]]:
		var c := CombatantFactory.from_character("x", PF.sheet("rogue", int(row[0])), 1)
		check(int(c.vals.sneak_dice) == int(row[1]), "PHB 96: %dd6 at rogue level %d" % [int(row[1]), int(row[0])])

# ---------------------------------------------------------------- rogue: Expertise (PHB p.96)

func _expertise() -> void:
	print("== Expertise (PHB 96)")
	for lv in [1, 5, 9, 13, 17]:
		var c := CombatantFactory.from_character("x", PF.sheet("rogue", lv), 1)
		var pb: int = 2 + (lv - 1) / 4
		eng = PF.engine()
		check(eng.skill_bonus(c, "stealth") == int(c.mods.dex) + 2 * pb, "PHB 96: Stealth with Expertise at level %d is DEX + %d" % [lv, 2 * pb])
		check(eng.skill_bonus(c, "sleight_of_hand") == int(c.mods.dex) + pb, "PHB 96: Sleight of Hand without it is DEX + %d" % pb)
	var six := CombatantFactory.from_character("x", PF.sheet("rogue", 6), 1)
	check(eng.skill_bonus(six, "deception") == int(six.mods.cha) + 6, "PHB 96: the second pair at level 6 is doubled too")

# ---------------------------------------------------------------- artificer: Magical Tinkering (TCoE p.11)

func _tinkering() -> void:
	print("== Magical Tinkering (TCoE 11)")
	var sh: Dictionary = PF.sheet("wizard", 1)
	sh.inventory = []
	var candle: Dictionary = Inventory.add(sh, "candle", 6)
	check(Inventory.tinker(sh, sh, str(candle.uid), "light") != "", "TCoE 11: not without thieves' tools or artisan's tools")
	Inventory.add(sh, "tinkers_tools", 1)
	check(Inventory.tinker(sh, sh, str(candle.uid), "light") == "", "TCoE 11: with tinker's tools a Tiny object takes the light property")
	var src: Array = Inventory.light_sources(sh)
	check(src.size() == 1 and int(src[0].get("bright", 0)) == 5 and int(src[0].ft) == 10, "TCoE 11: bright light in a 5-ft radius, dim light 5 ft more (got %s)" % str(src))
	var thieves: Dictionary = PF.sheet("wizard", 1)
	thieves.inventory = []
	var coin: Dictionary = Inventory.add(thieves, "candle", 1)
	Inventory.add(thieves, "thieves_tools", 1)
	check(Inventory.tinker(thieves, thieves, str(coin.uid), "sound") == "", "TCoE 11: thieves' tools do as well")
	var heavy: Dictionary = Inventory.add(sh, "crowbar", 1)
	check(Inventory.tinker(sh, sh, str(heavy.uid), "image") != "", "TCoE 11: not on an object that isn't Tiny (a crowbar)")
	var pot: Dictionary = Inventory.add(sh, "potion_healing", 1)
	check(Inventory.tinker(sh, sh, str(pot.uid), "image") != "", "TCoE 11: not on a magic item")
	var limit: int = maxi(1, int(Rules.derive(sh).mods.int))
	check(limit == 3, "fixture: INT 16, so three objects at once")
	for prop in ["sound", "message", "image"]:
		var plain: Array = Inventory.list(sh).filter(func(e): return str(e.id) == "candle" and str(e.get("tinker", "")) == "")
		check(Inventory.tinker(sh, sh, str(plain[0].uid), prop) == "", "TCoE 11: one property per object: %s on the next candle" % prop)
	var live: Array = Inventory.list(sh).filter(func(e): return str(e.get("tinker", "")) != "").map(func(e): return str(e.tinker))
	check(live.size() == 3, "TCoE 11: no more objects at once than the INT modifier (got %d)" % live.size())
	check(not "light" in live and "image" in live, "TCoE 11: the oldest property ends when one more is made")
	var img: Array = Inventory.list(sh).filter(func(e): return str(e.get("tinker", "")) == "image")
	check(Inventory.tinker(sh, sh, str(img[0].uid), "") == "" and not Inventory.list(sh).any(func(e): return str(e.get("tinker", "")) == "image"), "TCoE 11: the artificer can end a property early")
	var rog: Dictionary = PF.sheet("rogue", 1)
	rog.inventory = []
	var rc: Dictionary = Inventory.add(rog, "candle", 1)
	Inventory.add(rog, "thieves_tools", 1)
	check(Inventory.tinker(rog, rog, str(rc.uid), "light") != "", "TCoE 11: only an artificer")

# ---------------------------------------------------------------- cantrips scale with character level (PHB p.164)

func _cantrips() -> void:
	print("== cantrip damage goes by character level (PHB 164)")
	for row in [[1, 1], [4, 1], [5, 2], [10, 2], [11, 3], [16, 3], [17, 4], [20, 4]]:
		var lv := int(row[0])
		eng = PF.engine()
		var wiz := PF.add_pc(eng, PF.sheet("wizard", lv), Vector2i(5, 5))
		var gob := dummy("goblin", Vector2i(10, 5))
		PF.fight(eng, wiz)
		var aid := ""
		for a in eng.get_actions(wiz):
			if a.kind == "spell" and str(a.get("spell", "")) == "fire_bolt":
				aid = str(a.id)
		if aid == "":
			# The artificer's own list has no Fire Bolt here: give it for level 1, where there are no wizard levels.
			wiz.casting[0].spells.append("fire_bolt")
			for a in eng.get_actions(wiz):
				if a.kind == "spell" and str(a.get("spell", "")) == "fire_bolt":
					aid = str(a.id)
		PF.all_dice(4)
		PF.d20([15])
		var dealt := hp_lost(gob, func(): eng.execute(wiz.id, aid, {"targets": [gob.id]}))
		check(dealt == 4 * int(row[1]), "PHB 164: Fire Bolt at character level %d (Artificer 1 / Wizard %d) rolls %dd10 (got %d damage with every die a 4)" % [lv, lv - 1, int(row[1]), dealt])
		PF.real_dice()
