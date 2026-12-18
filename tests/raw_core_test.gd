extends Node
## Combat RAW test plan, chat 1: the core combat rules of the 2014 PHB with fixed dice, and the party fixture
## (tests/helpers/party_fixture.gd) every later raw_*_test uses.
## Run: Godot --headless --path . res://tests/raw_core_test.tscn   (exit code 1 on failure; -- probe lists action ids)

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
	if Array(OS.get_cmdline_user_args()).has("probe"):
		_probe()
	_fixture()
	_attack_rolls()
	_criticals()
	_damage_order()
	_zero_hp()
	_turn_structure()
	_opportunity_attacks()
	_ranged_and_cover()
	PF.real_dice()
	print("raw_core_test: %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

## A target that soaks anything: lots of hit points, AC `ac`.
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

func act_ids(c: Dictionary) -> Array:
	return eng.get_actions(c).map(func(a): return str(a.id))

func _probe() -> void:
	eng = PF.engine()
	var pal := PF.add_pc(eng, PF.sheet("paladin", 2), Vector2i(5, 5))
	dummy("goblin", Vector2i(6, 5))
	PF.fight(eng, pal)
	print("PROBE paladin actions: ", act_ids(pal))
	print("PROBE best_melee: ", eng.best_melee(pal))

# ---------------------------------------------------------------- the fixture

func _fixture() -> void:
	print("== the party fixture builds legal sheets at every level")
	for role in PF.ROLES:
		var bad: PackedStringArray = []
		for lv in range(1, 21):
			var ch: Dictionary = PF.sheet(role, lv)
			if Rules.total_level(ch) != lv:
				bad.append("L%d total level %d" % [lv, Rules.total_level(ch)])
			var sb := Rules.spellbook_problem(ch)
			if sb != "":
				bad.append("L%d %s" % [lv, sb])
			var lists := {}
			for i in Rules.prepare_info(ch):
				lists[i["class"]] = i.prepared
			if not lists.is_empty():
				var pp := Rules.prepare_problem(ch, lists)
				if pp != "":
					bad.append("L%d %s" % [lv, pp])
			var c := CombatantFactory.from_character("x", ch, 1)
			if int(c.max_hp) <= 0 or int(c.level) != lv:
				bad.append("L%d combatant level %d hp %d" % [lv, int(c.level), int(c.max_hp)])
		check(bad.is_empty(), "%s: a legal sheet at levels 1-20 %s" % [role, "" if bad.is_empty() else str(bad)])
	var w1 := CombatantFactory.from_character("w", PF.sheet("wizard", 1), 1)
	var w2 := CombatantFactory.from_character("w", PF.sheet("wizard", 2), 1)
	# Artificer first (the user's answer): d8 at level 1, then the wizard's d6 average (4) + CON for level 2.
	check(int(w1.max_hp) == 8 + int(w1.mods.con), "PHB 163: the wizard's 1st level is Artificer: 8 + CON hit points (%d)" % int(w1.max_hp))
	check(int(w2.max_hp) == int(w1.max_hp) + 4 + int(w2.mods.con), "PHB 163: a wizard level adds 4 + CON (%d)" % int(w2.max_hp))
	check(int(w1.save_bonus.con) == int(w1.mods.con) + int(w1.prof) and int(w1.save_bonus.int) == int(w1.mods.int) + int(w1.prof)
		and int(w1.save_bonus.wis) == int(w1.mods.wis), "PHB 163: Artificer first gives CON and INT saves, not WIS")
	check(Rules.subclass_of(PF.sheet("monk", 3, {"way": "shadow"}), "monk") == "shadow" and Rules.subclass_of(PF.sheet("paladin", 3, {"oath": "vengeance"}), "paladin") == "vengeance",
		"fixture: the Monastic Way and the Sacred Oath are settings (still open questions)")
	check(Rules.subclass_of(PF.sheet("cleric", 1), "cleric") == "trickery" and Rules.subclass_of(PF.sheet("wizard", 3), "wizard") == "scribes",
		"fixture: Trickery cleric and Order of Scribes wizard")

# ---------------------------------------------------------------- attack rolls (PHB p.173, 194)

func _attack_rolls() -> void:
	print("== attack rolls")
	eng = PF.engine()
	var pal := PF.add_pc(eng, PF.sheet("paladin", 1), Vector2i(5, 5))
	var gob := dummy("goblin", Vector2i(6, 5), 99)
	PF.fight(eng, pal)
	var atk: Dictionary = eng.best_melee(pal)
	PF.d20([20])
	var r := eng.roll_attack(pal, gob, atk)
	check(r.hit and r.crit, "PHB 194: a natural 20 hits AC 99 and is a critical hit")
	gob.ac = -50
	PF.d20([1])
	r = eng.roll_attack(pal, gob, atk)
	check(not r.hit and not r.crit, "PHB 194: a natural 1 misses AC -50")
	gob.ac = 10
	PF.d20([19])
	r = eng.roll_attack(pal, gob, atk)
	check(r.hit and not r.crit, "PHB 194: a 19 is a plain hit, not a critical (no Improved Critical)")

	print("== advantage and disadvantage cancel (PHB 173)")
	# Two sources of advantage (target prone within 5 ft, target restrained) and one of disadvantage (poisoned).
	eng.add_effect(gob, {"name": "Prone", "cond": "prone", "src": pal.id, "rounds": 99, "tick_cid": "none"})
	eng.add_effect(gob, {"name": "Restrained", "cond": "restrained", "src": pal.id, "rounds": 99, "tick_cid": "none"})
	check(eng.attack_advantage(pal, gob, true, atk) == 1, "two sources of advantage: advantage")
	eng.add_effect(pal, {"name": "Poisoned", "cond": "poisoned", "src": gob.id, "rounds": 99, "tick_cid": "none"})
	check(eng.attack_advantage(pal, gob, true, atk) == 0, "two advantages and one disadvantage: a straight roll")
	PF.d20([3, 18])
	r = eng.roll_attack(pal, gob, atk)
	check(int(r.nat) == 3 and int(r.adv) == 0 and Dice.rig_left(20) == 1, "the straight roll uses one d20 (3), not the better of two")
	pal.inspiration = true
	pal.toggles["use_insp"] = true
	PF.d20([3, 18])
	r = eng.roll_attack(pal, gob, atk)
	check(int(r.nat) == 3 and int(r.adv) == 0, "PHB 125: Inspiration's advantage on a roll that already has both stays straight")
	PF.d20([3, 18])
	r = eng.roll_attack(pal, gob, atk, {"adv": 1})
	check(int(r.nat) == 3 and int(r.adv) == 0, "PHB 173: one more source of advantage still can't outweigh a disadvantage")
	eng.remove_effects_where(gob, func(e): return e.get("cond", "") in ["prone", "restrained"])
	PF.d20([3, 18])
	r = eng.roll_attack(pal, gob, atk)
	check(int(r.nat) == 3 and int(r.adv) == -1, "poisoned alone: disadvantage keeps the lower d20 (3 of 3, 18)")
	eng.remove_effects_where(pal, func(e): return e.get("cond", "") == "poisoned")
	PF.d20([3, 18])
	r = eng.roll_attack(pal, gob, atk, {"adv": 1})
	check(int(r.nat) == 18 and int(r.adv) == 1, "advantage alone keeps the higher d20 (18)")

# ---------------------------------------------------------------- critical hits (PHB p.196)

func _criticals() -> void:
	print("== critical hits double the dice, not the modifiers (PHB 196)")
	eng = PF.engine()
	var pal := PF.add_pc(eng, PF.sheet("paladin", 2), Vector2i(5, 5))
	var gob := dummy("goblin", Vector2i(6, 5), 10)
	PF.fight(eng, pal)
	var atk: Dictionary = eng.best_melee(pal)
	PF.all_dice(5)
	# Longsword 1d8 + STR 3 + Dueling 2: 5 + 5 = 10; a critical rolls the d8 twice: 15.
	PF.d20([15])
	var plain := hp_lost(gob, func(): eng._attack_with(pal, gob, atk))
	PF.give_turn(eng, pal)
	PF.d20([20])
	var crit := hp_lost(gob, func(): eng._attack_with(pal, gob, atk))
	check(plain == 10 and crit == 15, "longsword 1d8+3+2 (Dueling): 10 on a hit, 15 on a critical (got %d, %d)" % [plain, crit])
	PF.give_turn(eng, pal)
	pal.toggles["smite"] = 1
	PF.d20([15])
	var smite := hp_lost(gob, func(): eng._attack_with(pal, gob, atk))
	PF.give_turn(eng, pal)
	pal.toggles["smite"] = 1
	PF.d20([20])
	var smite_crit := hp_lost(gob, func(): eng._attack_with(pal, gob, atk))
	check(smite == 20 and smite_crit == 35, "PHB 85, 196: Divine Smite's 2d8 double on a critical too: 20 hit, 35 critical (got %d, %d)" % [smite, smite_crit])

	var rogue := PF.add_pc(eng, PF.sheet("rogue", 1), Vector2i(7, 4))
	var monk := PF.add_pc(eng, PF.sheet("monk", 1), Vector2i(7, 6))   # an ally beside the goblin
	eng.s.order.append(rogue.id)
	eng.s.order.append(monk.id)
	pal.pos = Vector2i(5, 9)
	var ra: Dictionary = eng.best_melee(rogue)
	PF.give_turn(eng, rogue)
	PF.d20([15])
	var sa := hp_lost(gob, func(): eng._attack_with(rogue, gob, ra))
	PF.give_turn(eng, rogue)
	PF.d20([20])
	var sa_crit := hp_lost(gob, func(): eng._attack_with(rogue, gob, ra))
	# Rapier 1d8 + DEX 3 and Sneak Attack 1d6: 5 + 3 + 5 = 13; critical: 10 + 3 + 10 = 23.
	check(sa == 13 and sa_crit == 23, "PHB 96, 196: Sneak Attack's dice double on a critical: 13 hit, 23 critical (got %d, %d)" % [sa, sa_crit])
	PF.real_dice()

# ---------------------------------------------------------------- damage order (PHB p.197-198)

func _damage_order() -> void:
	print("== resistance, vulnerability and temporary hit points")
	eng = PF.engine()
	var ham := PF.sheet("paladin", 4, {"paladin": {"asi": [{"class": "paladin", "level": 4, "type": "feat", "feat": "heavy_armor_master"}]}})
	var pal := PF.add_pc(eng, ham, Vector2i(5, 5))
	var gob := dummy("goblin", Vector2i(6, 5))
	pal.max_hp = 200
	pal.hp = 200
	check(pal.get("feats", []).has("heavy_armor_master") and pal.get("heavy_armor", false), "fixture: a paladin in chain mail with Heavy Armor Master")
	pal.resist = ["slashing"]
	var d := hp_lost(pal, func(): eng.apply_damage(pal, [{"amount": 13, "type": "slashing"}], gob, {"attack": true, "melee": true}))
	check(d == 5, "PHB 197: Heavy Armor Master's -3 comes before resistance: 13 -> 10 -> 5 (got %d)" % d)
	pal.resist = ["fire"]
	eng.add_effect(pal, {"name": "Fire ward", "mods": {"resist": ["fire"]}, "src": pal.id, "rounds": 99, "tick_cid": "none"})
	d = hp_lost(pal, func(): eng.apply_damage(pal, [{"amount": 11, "type": "fire"}], gob, {}))
	check(d == 5, "PHB 197: two sources of fire resistance halve once: 11 -> 5 (got %d)" % d)
	eng.remove_effects_where(pal, func(e): return e.get("name", "") == "Fire ward")
	pal.resist = ["slashing"]
	d = hp_lost(pal, func(): eng.apply_damage(pal, [{"amount": 7, "type": "slashing"}, {"amount": 3, "type": "slashing"}], gob, {"attack": true, "magic": true}))
	check(d == 5, "PHB 197: resistance halves all the slashing of one hit together: 7 + 3 -> 5, not 3 + 1 (got %d)" % d)
	pal.resist = ["fire"]
	pal.vulnerable = ["fire"]
	d = hp_lost(pal, func(): eng.apply_damage(pal, [{"amount": 9, "type": "fire"}], gob, {}))
	check(d == 8, "PHB 197: resistance and vulnerability on the same damage: 9 -> 4 -> 8 (got %d)" % d)
	pal.resist = []
	pal.vulnerable = []
	pal.immune = ["poison"]
	d = hp_lost(pal, func(): eng.apply_damage(pal, [{"amount": 9, "type": "poison"}, {"amount": 4, "type": "fire"}], gob, {}))
	check(d == 4, "PHB 197: immunity takes only its own type away: 9 poison + 4 fire -> 4 (got %d)" % d)
	pal.immune = []
	eng.grant_temp_hp(pal, 5)
	eng.grant_temp_hp(pal, 3)
	check(int(pal.temp_hp) == 5, "PHB 198: temporary hit points don't add up: 5 then 3 keeps 5")
	eng.grant_temp_hp(pal, 8)
	check(int(pal.temp_hp) == 8, "PHB 198: the new amount may replace the old one if it is higher: 8")
	pal.hp = 50
	eng.apply_damage(pal, [{"amount": 10, "type": "fire"}], gob, {})
	check(int(pal.temp_hp) == 0 and int(pal.hp) == 48, "PHB 198: temporary hit points go first: 10 damage -> 8 temp + 2 real")
	eng.heal_creature(pal, 1000, pal)
	check(int(pal.hp) == int(pal.max_hp) and int(pal.temp_hp) == 0, "PHB 198: healing restores real hit points only, up to the maximum")

# ---------------------------------------------------------------- dropping to 0 (PHB p.197-198)

func _zero_hp() -> void:
	print("== dropping to 0 hit points, death saves, stabilizing")
	eng = PF.engine()
	var wiz := PF.add_pc(eng, PF.sheet("wizard", 1), Vector2i(5, 5))
	var cle := PF.add_pc(eng, PF.sheet("cleric", 1), Vector2i(6, 6))
	var gob := dummy("goblin", Vector2i(8, 8))
	PF.fight(eng, cle)
	var mx: int = int(wiz.max_hp)
	wiz.hp = 5
	eng.apply_damage(wiz, [{"amount": 5 + mx - 1, "type": "slashing"}], gob, {})
	check(eng.alive(wiz) and int(wiz.hp) == 0 and not wiz.death.dead and eng.has_cond(wiz, "prone"),
		"PHB 197: 5 HP, %d damage leaves %d over (< max %d): unconscious, prone, dying" % [5 + mx - 1, mx - 1, mx])
	check(eng.has_cond(wiz, "unconscious") and eng.dying(wiz), "PHB 197: at 0 hit points the character is unconscious and makes death saves")
	wiz.hp = 5
	wiz.death = {"s": 0, "f": 0, "stable": false, "dead": false}
	eng.remove_effects_where(wiz, func(e): return e.get("cond", "") == "prone")
	eng.apply_damage(wiz, [{"amount": 5 + mx, "type": "slashing"}], gob, {})
	check(wiz.death.dead, "PHB 197: damage left over equal to the HP maximum (%d) kills outright" % mx)

	var down := func() -> void:
		wiz.dead = false
		wiz.hp = 0
		wiz.death = {"s": 0, "f": 0, "stable": false, "dead": false}
	down.call()
	PF.d20([10])
	eng._death_save(wiz)
	check(int(wiz.death.s) == 1 and int(wiz.death.f) == 0, "PHB 197: a death save of 10 is a success")
	PF.d20([9])
	eng._death_save(wiz)
	check(int(wiz.death.s) == 1 and int(wiz.death.f) == 1, "PHB 197: a 9 is a failure")
	down.call()
	PF.d20([1])
	eng._death_save(wiz)
	check(int(wiz.death.f) == 2, "PHB 197: a natural 1 counts as two failures")
	down.call()
	PF.d20([20])
	eng._death_save(wiz)
	check(int(wiz.hp) == 1 and not eng.has_cond(wiz, "unconscious"), "PHB 197: a natural 20 brings the character back with 1 hit point")
	down.call()
	PF.d20([12, 15, 18])
	eng._death_save(wiz)
	eng._death_save(wiz)
	eng._death_save(wiz)
	check(wiz.death.stable and int(wiz.death.s) == 0 and int(wiz.death.f) == 0 and int(wiz.hp) == 0, "PHB 197: three successes make it stable (tallies reset)")
	down.call()
	PF.d20([2, 3, 4])
	eng._death_save(wiz)
	eng._death_save(wiz)
	check(not wiz.death.dead, "two failures: still alive")
	eng._death_save(wiz)
	check(wiz.death.dead, "PHB 197: the third failure kills")

	down.call()
	eng.apply_damage(wiz, [{"amount": 2, "type": "slashing"}], gob, {})
	check(int(wiz.death.f) == 1 and int(wiz.hp) == 0, "PHB 197: damage at 0 hit points is one death save failure")
	eng.apply_damage(wiz, [{"amount": 2, "type": "slashing"}], gob, {"crit": true})
	check(int(wiz.death.f) == 3 and wiz.death.dead, "PHB 197: a critical hit at 0 is two failures (3 in all: dead)")
	down.call()
	eng.apply_damage(wiz, [{"amount": mx, "type": "slashing"}], gob, {})
	check(wiz.death.dead, "PHB 197: damage at 0 equal to the HP maximum kills outright")
	down.call()
	eng.make_stable(wiz)
	eng.apply_damage(wiz, [{"amount": 1, "type": "fire"}], gob, {})
	check(not wiz.death.stable and int(wiz.death.f) == 1, "PHB 197: a stable creature that takes damage is dying again (one failure)")
	down.call()
	eng.heal_creature(wiz, 4, cle)
	check(int(wiz.hp) == 4 and not eng.dying(wiz), "PHB 197: healing a creature at 0 starts from 0 and ends the dying")

	print("== stabilizing")
	down.call()
	PF.give_turn(eng, cle)
	var b: int = eng.skill_bonus(cle, "medicine")
	PF.d20([9 - b])
	check(not eng.stabilize_check(cle, wiz), "PHB 197: Medicine %d vs DC 10 fails" % (9))
	PF.d20([10 - b])
	check(eng.stabilize_check(cle, wiz) and wiz.death.stable, "PHB 197: Medicine 10 vs DC 10 stabilizes")
	down.call()
	eng.end_combat()
	Dice.rig(4, [3])
	eng.make_stable(wiz)
	eng.pass_time(2 * 600)
	check(int(wiz.hp) == 0, "PHB 197: a stable creature rolled 1d4 = 3 hours: still at 0 after 2 hours")
	eng.pass_time(600)
	check(int(wiz.hp) == 1 and not eng.has_cond(wiz, "unconscious"), "PHB 197: after 3 hours it regains 1 hit point")
	var orc := PF.add_mon(eng, "orc", Vector2i(10, 10))
	eng.apply_damage(orc, [{"amount": 999, "type": "slashing"}], wiz, {})
	check(orc.get("dead", false) and int(orc.hp) == 0, "DMG 273 / MM 7: a monster at 0 hit points dies (no death saves)")
	PF.real_dice()

# ---------------------------------------------------------------- the turn (PHB p.189-190)

func _turn_structure() -> void:
	print("== a turn: one action, one bonus action, one reaction, movement")
	eng = PF.engine()
	var monk := PF.add_pc(eng, PF.sheet("monk", 1), Vector2i(2, 5))
	var gob := dummy("goblin", Vector2i(10, 5))
	PF.fight(eng, monk)
	var t: Dictionary = monk.turn
	check(int(t.action) == 1 and int(t.bonus) == 1 and t.reaction == true and not t.get("obj_used", false), "PHB 189: a turn starts with an action, a bonus action, a reaction and a free object interaction")
	var sp: int = eng.eff_speed(monk)
	check(sp == 35, "wood elf monk: speed 35 ft")
	check(eng.move(monk, Vector2i(4, 5)) and int(monk.turn.moved) == 10, "PHB 190: move 10 ft")
	check(eng.move(monk, Vector2i(9, 5)) and int(monk.turn.moved) == 35, "PHB 190: then 25 ft more (movement can be split): 35 ft in all")
	check(not eng.move(monk, Vector2i(8, 6)) or monk.pos == Vector2i(9, 5), "no movement is left after 35 ft")
	gob.pos = Vector2i(10, 5)
	check(eng.execute(monk.id, "atk:w_shortsword", {"targets": [gob.id]}) and int(monk.turn.action) == 0, "PHB 192: the Attack action spends the turn's action")
	check(not eng.execute(monk.id, "atk:w_shortsword", {"targets": [gob.id]}), "no second attack at level 1 (no Extra Attack)")
	check(not eng.execute(monk.id, "dash", {}), "PHB 189: and no Dash: one action a turn")
	PF.give_turn(eng, monk)
	monk.pos = Vector2i(2, 5)
	eng.set_cell(Vector2i(3, 5), EngineBase.DIFFICULT)
	eng.move(monk, Vector2i(3, 5))
	check(int(monk.turn.moved) == 10, "PHB 190: a square of difficult terrain costs 10 ft (got %d)" % int(monk.turn.moved))
	eng.set_cell(Vector2i(3, 5), EngineBase.FLOOR)
	PF.give_turn(eng, monk)
	eng.add_effect(monk, {"name": "Prone", "cond": "prone", "src": monk.id, "rounds": 9999, "tick_cid": "none"})
	check(eng.stand_cost(monk) == sp / 2, "PHB 190-191: standing up costs half the speed (%d ft)" % (sp / 2))
	eng.stand_up(monk)
	check(not eng.has_cond(monk, "prone") and int(monk.turn.moved) == sp / 2, "standing spends %d ft of movement" % (sp / 2))
	PF.give_turn(eng, monk)
	monk.speed = 30
	eng.add_effect(monk, {"name": "Prone", "cond": "prone", "src": monk.id, "rounds": 9999, "tick_cid": "none"})
	monk.turn.moved = 20
	check(not eng.can_stand(monk), "PHB 191: with less than half its speed left it can't stand up")
	monk.speed = 35
	eng.remove_effects_where(monk, func(e): return e.get("cond", "") == "prone")
	PF.give_turn(eng, monk)
	check(eng.can_react(monk), "a reaction is ready at the start of the turn")
	eng.use_reaction(monk)
	check(not eng.can_react(monk), "PHB 190: one reaction; once used, no other until it comes back")
	PF.give_turn(eng, gob)
	check(not eng.can_react(monk), "the reaction doesn't come back on another creature's turn")
	PF.give_turn(eng, monk)
	check(eng.can_react(monk), "PHB 190: it comes back at the start of the creature's own turn")

	print("== one free object interaction a turn (PHB 190)")
	monk.pos = Vector2i(2, 5)
	var door := MapObjects.place(eng, MapObjects.make("door", Vector2i(3, 5)))
	eng.ground_items().append({"kind": "magic_stone", "pos": Vector2i(2, 6), "src": "nobody", "attack": 5, "dice": "1d6+3"})
	var cost_of := func(aid: String) -> String:
		for a in eng.get_actions(monk):
			if str(a.id) == aid:
				return str(a.cost)
		return "(none)"
	check(cost_of.call("obj_door") == "free" and cost_of.call("magic_stone_pickup") == "free", "a fresh turn: opening a door or picking up a stone is free")
	check(eng.execute(monk.id, "obj_door", {"cell": Vector2i(3, 5)}) and door.get("open", false) and int(monk.turn.action) == 1, "opening the door uses the free interaction, not the action")
	check(cost_of.call("magic_stone_pickup") == "action", "PHB 190: after the door, picking up a stone takes the Use an Object action")
	PF.give_turn(eng, monk)
	check(eng.execute(monk.id, "magic_stone_pickup", {"cell": Vector2i(2, 6)}) and int(monk.turn.action) == 1, "next turn: the stone is the free interaction")
	check(cost_of.call("obj_door") == "action", "PHB 190: and then closing the door takes the action")

# ---------------------------------------------------------------- opportunity attacks (PHB p.195)

func _opportunity_attacks() -> void:
	print("== opportunity attacks")
	eng = PF.engine()
	var pal := PF.add_pc(eng, PF.sheet("paladin", 1), Vector2i(5, 5))
	var gob := dummy("goblin", Vector2i(6, 5))
	PF.fight(eng, pal)
	var oa := func() -> bool:
		return not gob.turn.get("reaction", true)
	PF.give_turn(eng, gob)
	PF.give_turn(eng, pal)
	gob.turn.reaction = true
	eng.move(pal, Vector2i(6, 6))
	eng.move(pal, Vector2i(7, 6))
	check(not oa.call(), "PHB 195: moving around within the foe's reach provokes nothing")
	eng.move(pal, Vector2i(9, 6))
	check(oa.call(), "PHB 195: leaving its reach provokes an opportunity attack")
	PF.give_turn(eng, pal)
	gob.turn.reaction = true
	pal.pos = Vector2i(5, 5)
	pal.turn.disengaged = true
	eng.move(pal, Vector2i(2, 5))
	check(not oa.call(), "PHB 192: after Disengage, leaving its reach provokes nothing")
	PF.give_turn(eng, pal)
	gob.turn.reaction = true
	pal.pos = Vector2i(5, 5)
	eng.teleport(pal, Vector2i(2, 2))
	check(not oa.call(), "PHB 195: teleporting away provokes nothing")
	pal.pos = Vector2i(5, 5)
	eng.push_creature(pal, Vector2(gob.pos), 15)
	check(not oa.call() and eng.dist(pal, gob) > 5, "PHB 195: being moved away by force provokes nothing")

# ---------------------------------------------------------------- ranged attacks and cover (PHB p.195-196)

func _ranged_and_cover() -> void:
	print("== ranged attacks in melee and at long range")
	eng = PF.engine(40, 16)
	var rog := PF.add_pc(eng, PF.sheet("rogue", 1), Vector2i(5, 5))
	var gob := dummy("goblin", Vector2i(6, 5))
	var far := dummy("goblin", Vector2i(20, 5))
	PF.fight(eng, rog)
	var bow: Dictionary = eng._best_ranged_weapon(rog)
	check(int(bow.get("range", 0)) == 80, "rogue: a shortbow, 80 ft normal range")
	check(eng.attack_advantage(rog, far, false, bow) == -1, "PHB 195: a ranged attack with a hostile creature within 5 ft has disadvantage")
	eng.add_effect(gob, {"name": "Stunned", "cond": "stunned", "src": rog.id, "rounds": 99, "tick_cid": "none"})
	check(eng.attack_advantage(rog, far, false, bow) == 0, "PHB 195: not if that creature is incapacitated (stunned)")
	eng.remove_effects_where(gob, func(e): return e.get("cond", "") == "stunned")
	eng.add_effect(gob, {"name": "Blinded", "cond": "blinded", "src": rog.id, "rounds": 99, "tick_cid": "none"})
	check(eng.attack_advantage(rog, far, false, bow) == 0, "PHB 195: nor if it can't see the attacker (blinded)")
	eng.remove_effects_where(gob, func(e): return e.get("cond", "") == "blinded")
	gob.pos = Vector2i(5, 12)
	check(eng.attack_advantage(rog, far, false, bow) == 0, "75 ft away, no foe beside: a straight roll")
	far.pos = Vector2i(5 + 17, 5)   # 85 ft: past 80
	check(eng.attack_advantage(rog, far, false, bow) == -1, "PHB 195: beyond normal range (85 of 80/320 ft): disadvantage")

	print("== cover: +2 half, +5 three-quarters, to AC and DEX saves (PHB 196)")
	var ac0: int = eng.eff_ac(far)
	far.cover = 2
	check(eng.eff_ac(far) == ac0 + 2, "PHB 196: half cover: +2 AC")
	far.cover = 5
	check(eng.eff_ac(far) == ac0 + 5, "PHB 196: three-quarters cover: +5 AC")
	var dexb: int = int(far.get("save_bonus", {}).get("dex", far.mods.get("dex", 0)))
	far.cover = 0
	PF.d20([10])
	check(not eng.saving_throw(far, "dex", 11 + dexb, rog), "no cover: DEX save of 10 + %d misses DC %d" % [dexb, 11 + dexb])
	far.cover = 2
	PF.d20([10])
	check(eng.saving_throw(far, "dex", 11 + dexb, rog), "PHB 196: half cover adds 2 to the DEX save: it makes DC %d" % (11 + dexb))
	far.cover = 2
	PF.d20([10])
	var wisb: int = int(far.get("save_bonus", {}).get("wis", far.mods.get("wis", 0)))
	check(not eng.saving_throw(far, "wis", 11 + wisb, rog), "PHB 196: cover adds nothing to a WIS save")
	far.cover = 0
	PF.real_dice()
