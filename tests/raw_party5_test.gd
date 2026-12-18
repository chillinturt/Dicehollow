extends Node
## Combat RAW test plan, chat 9: levels 4 and 5. The feats this party is most likely to take, Extra Attack with
## Martial Arts and Flurry of Blows, Stunning Strike, Uncanny Dodge, Destroy Undead, and the party's 2nd- to
## 4th-level spells. 2014 PHB; TCoE p.79 for Fey Touched and Skill Expert; the Sage Advice Compendium (SAC) where
## the PHB leaves a gap.
## Uses tests/helpers/party_fixture.gd and fixed dice.
## Run: Godot --headless --path . res://tests/raw_party5_test.tscn   (exit code 1 on failure)
##
## The wizard is Artificer 1 + wizard: at character level 5 (wizard 4) it has 3rd-level slots but no 3rd-level wizard
## spells, so its 3rd-level spells are tested at character level 6 and Dimension Door at 8.
## A feat replaces the ability score increase at the class's 4th level (the fixture's ASI rows).
##
## Known simplifications, not asserted here:
## - Loading isn't enforced for anyone, so Crossbow Expert's "ignore loading" changes nothing (nobody in the party
##   fires a crossbow with Extra Attack).
## - Hands aren't tracked: every caster can do the somatic components with weapons or a shield in hand, which is
##   War Caster's second benefit for everyone.
## - Spirit Guardians spares the caster's allies (enemies_only) instead of letting the cleric name creatures.
## - Spiritual Weapon is placed next to the creature it first attacks. Its later strikes check the 20 ft move from
##   where it last struck, but the target must also be within 60 ft of the cleric, and cover and sight are judged
##   from the cleric, not the weapon.
## - Dispel Magic targets a creature only (not an object or an area of magic).
## - A monk the game plays uses Stunning Strike only when it is armed (a player is asked after each hit).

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
	_alert()
	_lucky()
	_mobile()
	_sentinel()
	_polearm_master()
	_sharpshooter()
	_crossbow_expert()
	_war_caster()
	_resilient()
	_fey_touched()
	_skill_expert()
	_extra_attack()
	_flurry()
	_stunning_strike()
	_uncanny_dodge()
	_destroy_undead()
	_spiritual_weapon()
	_hold_person()
	_misty_step()
	_mirror_image()
	_invisibility()
	_aid()
	_find_steed()
	_branding_smite()
	_fireball()
	_counterspell()
	_haste()
	_hypnotic_pattern()
	_spirit_guardians()
	_revivify()
	_dispel_magic()
	_blink()
	_dimension_door()
	PF.real_dice()
	print("raw_party5_test: %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ---------------------------------------------------------------- helpers

const CLASS_OF := {"wizard": "wizard", "monk": "monk", "paladin": "paladin", "cleric": "cleric", "rogue": "rogue"}
const GLAIVE := {"armor": "chain_mail", "shield": false, "weapons": ["glaive", "javelin"], "weapon_bonus": 0, "armor_bonus": 0}
const HAND_XBOW := {"armor": "leather", "shield": false, "weapons": ["rapier", "hand_crossbow"], "weapon_bonus": 0, "armor_bonus": 0}

func board(w := 24, h := 16) -> void:
	PF.real_dice()
	eng = PF.engine(w, h)

func pc(role: String, at: Vector2i, level := 5, opts := {}) -> Dictionary:
	return PF.add_pc(eng, PF.sheet(role, level, opts), at)

## Sheet opts: `role` takes feat `f` at its class's 4th level instead of the ability score increase.
func took(role: String, f: String, more := {}) -> Dictionary:
	var o := {"asi": [{"class": CLASS_OF[role], "level": 4, "type": "feat", "feat": f}]}
	o.merge(more, true)
	return {role: o}

## The wizard with exactly these leveled spells in its book and prepared (cantrips as the fixture picks them).
func wiz(at: Vector2i, level: int, prepared: Array, more := {}) -> Dictionary:
	var base: Dictionary = PF.sheet("wizard", level)
	var cantrips: Array = base.spells.get("wizard", []).filter(func(x): return int(Data.spell(x).get("level", 0)) == 0)
	var o := {"spellbook": prepared.duplicate(), "spells": {"wizard": cantrips + prepared, "artificer": base.spells.get("artificer", [])}}
	o.merge(more, true)
	return pc("wizard", at, level, {"wizard": o})

## The cleric or paladin with exactly these leveled spells prepared (cantrips as the fixture picks them).
func caster(role: String, at: Vector2i, level: int, prepared: Array, more := {}) -> Dictionary:
	var base: Dictionary = PF.sheet(role, level)
	var cantrips: Array = base.spells.get(role, []).filter(func(x): return int(Data.spell(x).get("level", 0)) == 0)
	var o := {"spells": {role: cantrips + prepared}}
	o.merge(more, true)
	return pc(role, at, level, {role: o})

## A humanoid that soaks up anything and makes its saves on a bare d20.
func dummy(at: Vector2i, mid := "orc", team := "enemy") -> Dictionary:
	var m := PF.add_mon(eng, mid, at, team)
	m.max_hp = 500
	m.hp = 500
	m.ac = 10
	m.save_bonus = {"str": 0, "dex": 0, "con": 0, "int": 0, "wis": 0, "cha": 0}
	m.tags.erase("magic_resistance")
	return m

## A creature added after the fight began takes its place in the order.
func join(o: Dictionary) -> void:
	if not o.id in eng.s.order:
		eng.s.order.append(o.id)

func action(c: Dictionary, aid: String) -> Dictionary:
	for x in eng.get_actions(c):
		if str(x.id) == aid:
			return x
	return {}

func atk_of(c: Dictionary, weapon: String) -> Dictionary:
	for x in eng.attacks_of(c):
		if str(x.get("weapon", "")) == weapon and not bool(x.get("thrown", false)):
			return x
	return {}

func cast(c: Dictionary, sid: String, targets: Array = [], extra := {}) -> bool:
	var p := {"targets": targets.map(func(t): return t.id)}
	p.merge(extra, true)
	return eng.execute(c.id, "sp:" + sid, p)

func conc(c: Dictionary) -> String:
	return str(c.conc.get("spell", ""))

func cond(o: Dictionary, what: String, src: Dictionary) -> void:
	eng.add_effect(o, {"name": what.capitalize(), "cond": what, "src": src.id, "rounds": 9, "tick_cid": "none"})

func weapon_attack(c: Dictionary, t: Dictionary, weapon: String) -> bool:
	return eng.execute(c.id, "atk:w_" + weapon, {"targets": [t.id]})

## Attack rolls `c` made since the log was cleared.
func rolls_by(c: Dictionary) -> int:
	var n := 0
	for l in eng.s.get("log", []):
		var t := str(l)
		if t.contains(" → ") and t.contains(" vs AC ") and t.split(" → ")[0].contains(str(c.name)):
			n += 1
	return n

## The wizard never casts Shield, Absorb Elements or Silvery Barbs on its own in these checks.
func no_reaction_spells(c: Dictionary) -> void:
	c.toggles["auto_fix"] = {"shield": "never", "absorb_elements": "never", "silvery_barbs": "never", "counterspell": "never"}

func slots_left(c: Dictionary, lv: int) -> int:
	return eng.slots_free(c, lv)

# ---------------------------------------------------------------- feats

func _alert() -> void:
	print("== Alert (PHB 165)")
	board()
	var plain := pc("rogue", Vector2i(2, 2))
	var al := pc("rogue", Vector2i(2, 6), 5, took("rogue", "alert"))
	var gob := PF.add_mon(eng, "goblin", Vector2i(12, 4))
	check(int(al.init_bonus) == int(al.mods.dex) + 5, "PHB 165: +5 to initiative (DEX %+d)" % int(al.mods.dex))
	PF.all_dice(20)
	var sc: Dictionary = eng.surprise_check([gob.id])
	PF.real_dice()
	check(plain.id in sc.surprised, "PHB 189: the goblin's Stealth beats a rogue's passive Perception: that rogue is surprised")
	check(not al.id in sc.surprised, "PHB 165: you can't be surprised while you are conscious")
	eng.start_combat([plain.id, al.id])
	check(plain.get("was_surprised", false) and not al.get("was_surprised", false), "PHB 165: the DM can't mark an Alert rogue surprised either")
	# Unseen attackers.
	board()
	plain = pc("rogue", Vector2i(2, 2))
	al = pc("rogue", Vector2i(2, 6), 5, took("rogue", "alert"))
	var orc := dummy(Vector2i(3, 4))
	PF.fight(eng, orc)
	var axe: Dictionary = eng.attacks_of(orc)[0]
	cond(orc, "invisible", orc)
	check(eng.attack_advantage(orc, plain, true, axe) == 1, "PHB 194: an attacker its target can't see has advantage")
	check(eng.attack_advantage(orc, al, true, axe) == 0, "PHB 165: other creatures don't gain advantage from being unseen by you")
	check(eng.attack_advantage(al, orc, true, atk_of(al, "rapier")) == -1, "PHB 194: Alert doesn't show the orc: the rogue's own attacks on it have disadvantage")
	orc.effects.clear()
	orc.hidden = true
	check(eng.attack_advantage(orc, al, true, axe) == 0, "PHB 165: nor from hiding")
	orc.hidden = false
	eng.s.light = "dark"
	check(eng.attack_advantage(orc, plain, true, axe) == 1, "PHB 183: in darkness the orc (darkvision) attacks a human who can't see it with advantage")
	check(eng.attack_advantage(orc, al, true, axe) == 0, "PHB 165: but not the Alert human")

func _lucky() -> void:
	print("== Lucky (PHB 167; SAC for disadvantage)")
	board()
	var w := pc("wizard", Vector2i(2, 2))
	no_reaction_spells(w)
	var orc := dummy(Vector2i(3, 2))
	orc.ac = 15
	PF.fight(eng, w)
	check(eng.res_left(w, "lucky") == 3, "PHB 167: three luck points")
	var dagger := atk_of(w, "dagger")
	check(int(dagger.to_hit) == 5, "fixture: the wizard's dagger is +5 to hit")
	PF.d20([4, 17])
	var r: Dictionary = eng.roll_attack(w, orc, dagger, {"melee": true})
	check(r.hit and eng.res_left(w, "lucky") == 2, "PHB 167: a missed attack (4 + 5 against AC 15) rolls another d20 (17) and uses it")
	PF.d20([1, 17])
	r = eng.roll_attack(w, orc, dagger, {"melee": true})
	check(r.hit and eng.res_left(w, "lucky") == 1, "PHB 167: a natural 1 can be rolled again too")
	PF.d20([18])
	r = eng.roll_attack(w, orc, dagger, {"melee": true})
	check(r.hit and eng.res_left(w, "lucky") == 1, "PHB 167: a hit spends nothing")
	PF.d20([5, 16])
	check(eng.saving_throw(w, "wis", 15, orc, {}) and eng.res_left(w, "lucky") == 0, "PHB 167: a failed save (5 + 0 against DC 15) rolls again (16)")
	PF.d20([5, 16])
	check(not eng.saving_throw(w, "wis", 15, orc, {}), "PHB 167: with no luck points left, the failure stands")
	w.resources.lucky.cur = 3
	PF.d20([5, 18])
	var ck: Dictionary = eng.ability_check(w, {"ability": "str", "dc": 15, "log": false})
	check(ck.ok and eng.res_left(w, "lucky") == 2, "PHB 167: a failed ability check (5 - 1 against DC 15) rolls again (18 - 1)")
	PF.d20([18, 3, 5])
	r = eng.roll_attack(w, orc, dagger, {"melee": true, "adv": -1})
	check(r.hit and eng.res_left(w, "lucky") == 1, "SAC: with disadvantage (18 and 3) Lucky rolls a third d20 (5) and the wizard may use any of the three")
	# Attacked: the wizard rolls a d20 and picks which roll the attack uses.
	w.resources.lucky.cur = 3
	PF.give_turn(eng, orc)
	var axe: Dictionary = eng.attacks_of(orc)[0]
	check(eng.eff_ac(w) == 18, "fixture: the wizard's AC is 18 (scale mail, DEX +2, shield)")
	PF.d20([15, 2])
	r = eng.roll_attack(orc, w, axe, {"melee": true})
	check(not r.hit and eng.res_left(w, "lucky") == 2, "PHB 167: attacked (15 + 5 against AC 18), the wizard rolls a d20 (2) and the attack uses it")
	PF.d20([20, 2])
	r = eng.roll_attack(orc, w, axe, {"melee": true})
	check(not r.hit and eng.res_left(w, "lucky") == 1, "PHB 167: even a natural 20 can be swapped for the wizard's roll")
	eng.long_rest()
	check(eng.res_left(w, "lucky") == 3, "PHB 167: the luck points come back on a long rest")
	PF.real_dice()

func _mobile() -> void:
	print("== Mobile (PHB 168)")
	board()
	var plain := pc("monk", Vector2i(2, 2))
	var mo := pc("monk", Vector2i(2, 8), 5, took("monk", "mobile"))
	check(eng.eff_speed(mo) == eng.eff_speed(plain) + 10, "PHB 168: speed +10 ft (%d)" % eng.eff_speed(mo))
	# Difficult terrain, with and without the Dash action.
	for who in ["mobile", "plain"]:
		board(40, 12)
		var m := pc("monk", Vector2i(2, 5), 5, took("monk", "mobile") if who == "mobile" else {})
		dummy(Vector2i(38, 11))
		PF.fight(eng, m)
		for x in range(3, 40):
			for y in 12:
				eng.set_cell(Vector2i(x, y), EngineBase.DIFFICULT)
		var before: int = eng.move_left(m)
		eng.move(m, Vector2i(6, 5))
		var cost1: int = before - eng.move_left(m)
		eng.execute(m.id, "dash", {"targets": [m.id]})
		before = eng.move_left(m)
		eng.move(m, Vector2i(10, 5))
		var cost2: int = before - eng.move_left(m)
		if who == "mobile":
			check(cost1 == 40, "PHB 190: 20 ft of difficult terrain costs 40 ft of movement")
			check(cost2 == 20, "PHB 168: after the Dash action, difficult terrain costs no extra movement that turn")
		else:
			check(cost2 == 40, "PHB 190: without Mobile, Dashing doesn't make difficult terrain any cheaper")
	# A melee attack, hit or miss, and no opportunity attack from that creature this turn.
	for who in ["mobile", "plain"]:
		board()
		var m := pc("monk", Vector2i(5, 5), 5, took("monk", "mobile") if who == "mobile" else {})
		var orc := dummy(Vector2i(6, 5))
		PF.fight(eng, m)
		PF.all_dice(1)
		eng._attack_with(m, orc, atk_of(m, "shortsword"))
		eng.move(m, Vector2i(2, 5))
		PF.real_dice()
		if who == "mobile":
			check(eng.can_react(orc), "PHB 168: having made a melee attack on the orc (a miss), the monk leaves its reach without an opportunity attack")
		else:
			check(not eng.can_react(orc), "PHB 195: without Mobile, the orc spends its reaction on an opportunity attack")

func _sentinel() -> void:
	print("== Sentinel (PHB 169-170)")
	board()
	var pal := pc("paladin", Vector2i(5, 5), 5, took("paladin", "sentinel"))
	var orc := dummy(Vector2i(6, 5))
	PF.fight(eng, orc)
	PF.all_dice(1)
	PF.d20([], 15)
	eng.move(orc, Vector2i(9, 5))
	PF.real_dice()
	check(orc.pos == Vector2i(6, 5) and eng.move_left(orc) == 0, "PHB 169: an opportunity attack hit drops the orc's speed to 0 for the turn")
	board()
	pal = pc("paladin", Vector2i(5, 5), 5, took("paladin", "sentinel"))
	orc = dummy(Vector2i(6, 5))
	PF.fight(eng, orc)
	orc.turn.disengaged = true
	PF.all_dice(1)
	PF.d20([], 2)
	eng.move(orc, Vector2i(9, 5))
	PF.real_dice()
	check(not eng.can_react(pal), "PHB 169: a creature that Disengages still provokes an opportunity attack from you")
	# An attack on someone else.
	board()
	pal = pc("paladin", Vector2i(5, 5), 5, took("paladin", "sentinel"))
	var cle := pc("cleric", Vector2i(7, 5))
	orc = dummy(Vector2i(6, 5))
	PF.fight(eng, orc)
	var hp0: int = int(orc.hp)
	PF.all_dice(1)
	PF.d20([], 2)
	eng._attack_with(orc, cle, eng.attacks_of(orc)[0])
	PF.d20([], 15)
	PF.real_dice()
	check(not eng.can_react(pal) and PF.log_text(eng).contains("Sentinel"), "PHB 170: a creature within 5 ft attacks someone else: the paladin's reaction makes a melee weapon attack against it")
	check(hp0 > int(orc.hp) or PF.log_text(eng).contains("Sentinel"), "PHB 170: (the reaction attack is rolled)")
	board()
	pal = pc("paladin", Vector2i(5, 5), 5, took("paladin", "sentinel"))
	orc = dummy(Vector2i(6, 5))
	PF.fight(eng, orc)
	PF.all_dice(1)
	eng._attack_with(orc, pal, eng.attacks_of(orc)[0])
	PF.real_dice()
	check(eng.can_react(pal), "PHB 170: an attack on the paladin itself draws no Sentinel attack")
	board()
	pal = pc("paladin", Vector2i(5, 5), 5, took("paladin", "sentinel"))
	var pal2 := pc("paladin", Vector2i(7, 5), 5, took("paladin", "sentinel"))
	orc = dummy(Vector2i(6, 5))
	PF.fight(eng, orc)
	PF.all_dice(1)
	eng._attack_with(orc, pal2, eng.attacks_of(orc)[0])
	PF.real_dice()
	check(eng.can_react(pal), "PHB 170: not when the target has the Sentinel feat too")
	board()
	pal = pc("paladin", Vector2i(5, 5), 5, took("paladin", "sentinel"))
	cle = pc("cleric", Vector2i(12, 5))
	orc = dummy(Vector2i(7, 5))
	PF.fight(eng, orc)
	PF.all_dice(1)
	eng._attack_with(orc, cle, eng.attacks_of(orc)[1])
	PF.real_dice()
	check(eng.can_react(pal), "PHB 170: not when the attacker is more than 5 ft from the paladin")

func _polearm_master() -> void:
	print("== Polearm Master (PHB 168; the spear from the 2018 errata)")
	board()
	var pal := pc("paladin", Vector2i(5, 5), 5, took("paladin", "polearm_master", {"equipment": GLAIVE}))
	var orc := dummy(Vector2i(6, 5))
	PF.fight(eng, pal)
	check(not action(pal, "polearm_master").get("enabled", true), "PHB 168: the haft attack needs the Attack action first")
	PF.all_dice(1)
	PF.d20([], 15)
	weapon_attack(pal, orc, "glaive")
	var butt := action(pal, "polearm_master")
	check(butt.get("enabled", false) and str(butt.get("cost", "")) == "bonus", "PHB 168: after attacking with the glaive, a bonus action attack with the other end")
	var dmg: Dictionary = butt.get("atk", {}).get("damage", [{}])[0]
	check(str(dmg.get("dice", "")) == "1d4+%d" % int(pal.mods.str) and str(dmg.get("type", "")) == "bludgeoning", "PHB 168: d4 bludgeoning, with the same ability modifier (%s)" % str(dmg.get("dice", "")))
	var hp0: int = int(orc.hp)
	check(eng.execute(pal.id, "polearm_master", {"targets": [orc.id]}) and hp0 - int(orc.hp) == 1 + int(pal.mods.str), "PHB 168: the haft hits for 1 + STR")
	board()
	pal = pc("paladin", Vector2i(5, 5), 5, took("paladin", "polearm_master", {"equipment": {"armor": "chain_mail", "shield": false, "weapons": ["longsword", "glaive"], "weapon_bonus": 0, "armor_bonus": 0}}))
	orc = dummy(Vector2i(6, 5))
	PF.fight(eng, pal)
	check(weapon_attack(pal, orc, "longsword") and action(pal, "polearm_master").has("enabled") and not action(pal, "polearm_master").enabled,
		"PHB 168: only after attacking with a glaive, halberd, quarterstaff or spear: not after a longsword")
	PF.real_dice()
	# Entering the reach.
	board()
	pal = pc("paladin", Vector2i(5, 5), 5, took("paladin", "polearm_master", {"equipment": GLAIVE}))
	orc = dummy(Vector2i(9, 5))
	PF.fight(eng, orc)
	hp0 = int(orc.hp)
	PF.all_dice(1)
	PF.d20([], 15)
	eng.move(orc, Vector2i(6, 5))
	PF.real_dice()
	check(not eng.can_react(pal) and int(orc.hp) < hp0, "PHB 168: an orc entering the glaive's 10-ft reach provokes an opportunity attack")
	check(orc.pos == Vector2i(6, 5), "PHB 168: (it goes on moving after the attack)")
	board()
	pal = pc("paladin", Vector2i(5, 5), 5, took("paladin", "polearm_master"))
	orc = dummy(Vector2i(9, 5))
	PF.fight(eng, orc)
	eng.move(orc, Vector2i(6, 5))
	check(eng.can_react(pal), "PHB 168: with a longsword in hand, entering the paladin's reach provokes nothing")
	board()
	pal = pc("paladin", Vector2i(5, 5), 5, took("paladin", "sentinel", {"equipment": GLAIVE}))
	orc = dummy(Vector2i(9, 5))
	PF.fight(eng, orc)
	eng.move(orc, Vector2i(6, 5))
	check(eng.can_react(pal), "PHB 168: a glaive without the feat: nothing either")

func _sharpshooter() -> void:
	print("== Sharpshooter (PHB 170)")
	board(40, 12)
	var plain := pc("rogue", Vector2i(2, 5))
	var ss := pc("rogue", Vector2i(2, 7), 5, took("rogue", "sharpshooter"))
	var orc := dummy(Vector2i(24, 6))
	PF.fight(eng, ss)
	check(eng.dist(ss, orc) == 110, "fixture: the orc is 110 ft away, past the shortbow's 80 ft")
	check(eng.attack_advantage(plain, orc, false, atk_of(plain, "shortbow")) == -1, "PHB 147: past its normal range a shortbow attacks at disadvantage")
	check(eng.attack_advantage(ss, orc, false, atk_of(ss, "shortbow")) == 0, "PHB 170: long range doesn't impose disadvantage")
	# Cover.
	board()
	plain = pc("rogue", Vector2i(3, 5))
	ss = pc("rogue", Vector2i(3, 5), 5, took("rogue", "sharpshooter"))
	plain.pos = Vector2i(3, 7)
	ss.pos = Vector2i(3, 5)
	orc = dummy(Vector2i(8, 5))
	PF.fight(eng, ss)
	orc.cover = 2
	PF.d20([10])
	var r: Dictionary = eng.roll_attack(plain, orc, atk_of(plain, "shortbow"), {"melee": false})
	check(int(r.ac) == 12, "PHB 196: half cover: +2 AC (12)")
	PF.d20([10])
	r = eng.roll_attack(ss, orc, atk_of(ss, "shortbow"), {"melee": false})
	check(int(r.ac) == 10, "PHB 170: Sharpshooter ignores half cover")
	orc.cover = 5
	PF.d20([10])
	r = eng.roll_attack(ss, orc, atk_of(ss, "shortbow"), {"melee": false})
	check(int(r.ac) == 10, "PHB 170: and three-quarters cover")
	orc.cover = 0
	eng.set_cell(Vector2i(6, 5), EngineBase.WALL)
	check(eng.wall_cover(ss, orc) == 2, "DMG 251: a pillar between them gives half cover")
	PF.d20([10])
	r = eng.roll_attack(ss, orc, atk_of(ss, "shortbow"), {"melee": false})
	check(int(r.ac) == 10, "PHB 170: the pillar's half cover is ignored too")
	eng.set_cell(Vector2i(6, 5), EngineBase.FLOOR)
	# -5 / +10.
	ss.toggles.sharpshooter = true
	check(eng.power_attack_on(ss, atk_of(ss, "shortbow"), false), "PHB 170: -5 to hit, +10 damage with a ranged weapon you are proficient with")
	var thrown: Dictionary = {}
	for x in eng.attacks_of(ss):
		if str(x.get("weapon", "")) == "dagger" and bool(x.get("thrown", false)):
			thrown = x
	check(not thrown.is_empty() and not eng.power_attack_on(ss, thrown, false), "PHB 170: not with a thrown dagger, a melee weapon (SAC: the third benefit needs a ranged weapon)")
	PF.all_dice(1)
	PF.d20([], 18)
	var hp0: int = int(orc.hp)
	eng._attack_with(ss, orc, atk_of(ss, "shortbow"))
	PF.real_dice()
	check(hp0 - int(orc.hp) >= 11 + int(ss.mods.dex), "PHB 170: the +10 lands on the shortbow hit")

func _crossbow_expert() -> void:
	print("== Crossbow Expert (PHB 165)")
	board()
	var plain := pc("rogue", Vector2i(5, 7), 5, {"rogue": {"equipment": HAND_XBOW}})
	var rog := pc("rogue", Vector2i(5, 5), 5, took("rogue", "crossbow_expert", {"equipment": HAND_XBOW}))
	Inventory.add(rog, "crossbow_bolts", 20)
	Inventory.add(plain, "crossbow_bolts", 20)
	var orc := dummy(Vector2i(6, 6))
	PF.fight(eng, rog)
	check(eng.attack_advantage(plain, orc, false, atk_of(plain, "hand_crossbow")) == -1, "PHB 195: a ranged attack with a hostile creature within 5 ft has disadvantage")
	check(eng.attack_advantage(rog, orc, false, atk_of(rog, "hand_crossbow")) == 0, "PHB 165: Crossbow Expert: being within 5 ft of a hostile creature doesn't")
	check(not action(rog, "cbe_bonus").get("enabled", false), "PHB 165: the bonus hand crossbow attack needs the Attack action first")
	PF.all_dice(1)
	PF.d20([], 15)
	weapon_attack(rog, orc, "rapier")
	var cb := action(rog, "cbe_bonus")
	check(cb.get("enabled", false) and str(cb.get("cost", "")) == "bonus", "PHB 165: after attacking with a one-handed weapon (rapier), a bonus action attack with the hand crossbow")
	var hp0: int = int(orc.hp)
	check(eng.execute(rog.id, "cbe_bonus", {"targets": [orc.id]}) and int(orc.hp) < hp0 and int(rog.turn.bonus) == 0, "PHB 165: the hand crossbow shot hits, and the bonus action is spent")
	check(Inventory.count(rog, "crossbow_bolts") == 19, "PHB 146: the shot uses a bolt (19 left)")
	check(not action(plain, "cbe_bonus").get("enabled", false), "PHB 165: no such attack without the feat")
	board()
	rog = pc("rogue", Vector2i(5, 5), 5, took("rogue", "crossbow_expert", {"equipment": {"armor": "leather", "shield": false, "weapons": ["light_crossbow", "hand_crossbow"], "weapon_bonus": 0, "armor_bonus": 0}}))
	orc = dummy(Vector2i(9, 5))
	PF.fight(eng, rog)
	weapon_attack(rog, orc, "light_crossbow")
	PF.real_dice()
	check(not action(rog, "cbe_bonus").get("enabled", false), "PHB 165: not after attacking with a two-handed light crossbow")

func _war_caster() -> void:
	print("== War Caster (PHB 170)")
	board()
	var w := pc("wizard", Vector2i(5, 5), 5, took("wizard", "war_caster"))
	no_reaction_spells(w)
	var orc := dummy(Vector2i(6, 5))
	PF.fight(eng, w)
	eng.start_concentration(w, "hold_person", "Hold Person")
	PF.all_dice(1)
	PF.d20([3, 15])
	eng.apply_damage(w, [{"amount": 4, "type": "slashing"}], orc, {"attack": true})
	check(conc(w) == "hold_person" and eng.res_left(w, "lucky") == 3, "PHB 170: advantage on the CON save to keep concentration (3 and 15)")
	# The orc walks away: a cantrip at it instead of the opportunity attack.
	PF.give_turn(eng, orc)
	PF.clear_log(eng)
	var hp0: int = int(orc.hp)
	PF.all_dice(1)
	PF.d20([], 15)
	eng.move(orc, Vector2i(9, 5))
	PF.real_dice()
	check(not eng.can_react(w) and PF.log_text(eng).contains("Fire Bolt"), "PHB 170: leaving the wizard's reach, the orc draws a spell (Fire Bolt) instead of an opportunity attack")
	check(hp0 - int(orc.hp) == 2, "PHB 170: the cantrip's damage (2d10 fire, every die a 1)")
	check(orc.pos == Vector2i(9, 5), "PHB 170: (the orc goes on)")
	board()
	var plain := pc("wizard", Vector2i(5, 5))
	no_reaction_spells(plain)
	orc = dummy(Vector2i(6, 5))
	PF.fight(eng, orc)
	PF.clear_log(eng)
	PF.all_dice(1)
	PF.d20([], 15)
	eng.move(orc, Vector2i(9, 5))
	PF.real_dice()
	check(not eng.can_react(plain) and not PF.log_text(eng).contains("Fire Bolt"), "PHB 195: without the feat the wizard's reaction is a dagger opportunity attack")

func _resilient() -> void:
	print("== Resilient (Constitution) (PHB 168)")
	board()
	var plain := pc("monk", Vector2i(2, 2))
	var rs := pc("monk", Vector2i(2, 4), 5, took("monk", "resilient_con"))
	check(int(rs.scores.con) == int(plain.scores.con) + 1, "PHB 168: CON +1 (%d)" % int(rs.scores.con))
	check(int(rs.save_bonus.con) == int(rs.mods.con) + int(rs.prof), "PHB 168: proficiency in CON saves (%+d)" % int(rs.save_bonus.con))
	check(int(plain.save_bonus.con) == int(plain.mods.con), "PHB 78: a monk's own saves are STR and DEX")

func _fey_touched() -> void:
	print("== Fey Touched (TCoE 79)")
	board()
	var more := {"feat_choices": {"fey_touched": "cha"}, "feat_spells": {"fey_touched": {"spells": ["command"]}}}
	var plain := pc("paladin", Vector2i(2, 2))
	var pal := pc("paladin", Vector2i(5, 5), 5, took("paladin", "fey_touched", more))
	var orc := dummy(Vector2i(6, 5))
	check(int(pal.scores.cha) == int(plain.scores.cha) + 1, "TCoE 79: +1 to the chosen ability (CHA %d)" % int(pal.scores.cha))
	var entry: Dictionary = {}
	for e in pal.casting:
		if str(e.get("class", "")) == "feat_fey_touched":
			entry = e
	check("misty_step" in entry.get("spells", []) and "command" in entry.get("spells", []), "TCoE 79: Misty Step and a 1st-level divination or enchantment spell (Command)")
	check(int(entry.get("dc", 0)) == 8 + int(pal.prof) + int(pal.mods.cha), "TCoE 79: the spells use the ability the feat raised (DC %d)" % int(entry.get("dc", 0)))
	PF.fight(eng, pal)
	var s2: int = slots_left(pal, 2)
	check(eng.execute(pal.id, "sp:misty_step", {"cell": Vector2i(8, 5)}) and slots_left(pal, 2) == s2 and pal.pos == Vector2i(8, 5), "TCoE 79: Misty Step once without a slot")
	PF.give_turn(eng, pal)
	var ms := action(pal, "sp:misty_step")
	check(ms.get("enabled", false) and 2 in ms.get("slots", []), "TCoE 79: then with a spell slot of the right level")
	check(eng.execute(pal.id, "sp:misty_step", {"cell": Vector2i(5, 5), "slot": 2}) and slots_left(pal, 2) == s2 - 1, "TCoE 79: the second casting spends a 2nd-level slot")
	eng.long_rest()
	check(eng.res_left(pal, "innate_misty_step") == 1, "TCoE 79: the free casting comes back on a long rest")

func _skill_expert() -> void:
	print("== Skill Expert (TCoE 79)")
	var plain: Dictionary = PF.sheet("rogue", 5)
	var ch: Dictionary = PF.sheet("rogue", 5, took("rogue", "skill_expert", {"feat_choices": {"skill_expert": "str"}}))
	ch.skills = ch.skills + ["athletics"]
	ch.expertise = ch.expertise + ["athletics"]
	check(Progression.expertise_limit(ch) == Progression.expertise_limit(plain) + 1, "TCoE 79: one more skill with expertise")
	check(Progression.skill_pools(ch).any(func(p): return str(p.source) == "Skill Expert" and int(p.count) == 1 and "*" in p.list), "TCoE 79: proficiency in one skill of your choice")
	var st: Dictionary = Rules.derive(ch)
	var st0: Dictionary = Rules.derive(plain)
	check(int(st.scores.str) == int(st0.scores.str) + 1, "TCoE 79: +1 to the chosen ability (STR %d)" % int(st.scores.str))
	var strm: int = (int(st.scores.str) - 10) / 2 if int(st.scores.str) >= 10 else -((11 - int(st.scores.str)) / 2)
	check(int(st.skills.athletics) == strm + 2 * int(st.prof), "TCoE 79: expertise doubles the proficiency bonus (Athletics %+d)" % int(st.skills.athletics))

# ---------------------------------------------------------------- class features

func _extra_attack() -> void:
	print("== Extra Attack (PHB 79 monk, PHB 85 paladin) with Martial Arts and Flurry of Blows (PHB 78)")
	board()
	var pal := pc("paladin", Vector2i(5, 5))
	pal.toggles["auto_fix"] = {}
	var orc := dummy(Vector2i(6, 5))
	PF.fight(eng, pal)
	PF.all_dice(1)
	PF.d20([], 15)
	check(weapon_attack(pal, orc, "longsword"), "PHB 192: the Attack action's first attack")
	check(weapon_attack(pal, orc, "longsword"), "PHB 85: Extra Attack: a second attack in the same action")
	check(not weapon_attack(pal, orc, "longsword"), "PHB 85: not a third")
	board()
	var monk := pc("monk", Vector2i(5, 5))
	orc = dummy(Vector2i(6, 5))
	PF.fight(eng, monk)
	PF.clear_log(eng)
	PF.all_dice(1)
	PF.d20([], 15)
	weapon_attack(monk, orc, "shortsword")
	check(action(monk, "flurry_of_blows").get("enabled", false), "PHB 78: Flurry of Blows opens once the Attack action is taken")
	weapon_attack(monk, orc, "shortsword")
	check(eng.execute(monk.id, "martial_arts", {"targets": [orc.id]}), "PHB 78: Martial Arts: a bonus unarmed strike after the Attack action")
	check(rolls_by(monk) == 3, "PHB 79: two attacks and the Martial Arts strike: three attack rolls (%d)" % rolls_by(monk))
	check(not action(monk, "flurry_of_blows").get("enabled", false), "PHB 78: the bonus action is spent: no Flurry of Blows as well")
	board()
	monk = pc("monk", Vector2i(5, 5))
	orc = dummy(Vector2i(6, 5))
	PF.fight(eng, monk)
	PF.clear_log(eng)
	PF.all_dice(1)
	PF.d20([], 15)
	weapon_attack(monk, orc, "shortsword")
	weapon_attack(monk, orc, "shortsword")
	check(eng.execute(monk.id, "flurry_of_blows", {"targets": [orc.id]}) and eng.res_left(monk, "ki") == 4, "PHB 78: Flurry of Blows for 1 ki after the Attack action")
	check(rolls_by(monk) == 4, "PHB 78-79: two attacks and two Flurry strikes: four attack rolls (%d)" % rolls_by(monk))
	PF.real_dice()

func _flurry() -> void:
	print("== Flurry of Blows: each strike picks its own target (PHB 78)")
	board()
	var monk := pc("monk", Vector2i(5, 5))
	var a := dummy(Vector2i(6, 5))
	a.hp = 1
	var b := dummy(Vector2i(6, 6))
	PF.fight(eng, monk)
	PF.all_dice(1)
	PF.d20([], 15)
	weapon_attack(monk, b, "shortsword")
	weapon_attack(monk, b, "shortsword")
	var hb: int = int(b.hp)
	eng.execute(monk.id, "flurry_of_blows", {"targets": [a.id, b.id]})
	check(int(a.hp) <= 0 and hb - int(b.hp) == 1 + int(monk.mods.dex), "PHB 78: the first strike drops one orc, the second hits the other")
	board()
	monk = pc("monk", Vector2i(5, 5))
	a = dummy(Vector2i(6, 5))
	a.hp = 1
	b = dummy(Vector2i(6, 6))
	PF.fight(eng, monk)
	PF.all_dice(1)
	PF.d20([], 15)
	weapon_attack(monk, b, "shortsword")
	weapon_attack(monk, b, "shortsword")
	hb = int(b.hp)
	eng.execute(monk.id, "flurry_of_blows", {"targets": [a.id]})
	PF.real_dice()
	check(hb - int(b.hp) == 1 + int(monk.mods.dex), "PHB 78: if the first strike drops its target, the second goes to another creature in reach")

func _stunning_strike() -> void:
	print("== Stunning Strike (PHB 79)")
	board()
	var monk := pc("monk", Vector2i(5, 5))
	var orc := dummy(Vector2i(6, 5))
	PF.fight(eng, monk)
	check(int(monk.vals.ki_dc) == 8 + int(monk.prof) + int(monk.mods.wis), "PHB 76: ki save DC 8 + proficiency + WIS (%d)" % int(monk.vals.ki_dc))
	monk.toggles.stunning = true
	PF.all_dice(1)
	PF.d20([15, 2])
	eng._attack_with(monk, orc, atk_of(monk, "shortsword"))
	check(eng.has_cond(orc, "stunned") and eng.res_left(monk, "ki") == 4, "PHB 79: a melee weapon hit, 1 ki, a failed CON save: stunned")
	eng.end_turn()
	check(eng.has_cond(orc, "stunned"), "PHB 79: still stunned when the monk's turn ends")
	PF.give_turn(eng, orc)
	eng.end_turn()
	check(eng.has_cond(orc, "stunned"), "PHB 79: and through the orc's own turn")
	PF.give_turn(eng, monk)
	eng.end_turn()
	check(not eng.has_cond(orc, "stunned"), "PHB 79: it ends at the end of the monk's next turn")
	# Once per hit; every hit can try.
	board()
	monk = pc("monk", Vector2i(5, 5))
	orc = dummy(Vector2i(6, 5))
	PF.fight(eng, monk)
	monk.toggles.stunning = true
	PF.d20([15, 19, 15, 2])
	eng._attack_with(monk, orc, atk_of(monk, "shortsword"))
	check(not eng.has_cond(orc, "stunned") and eng.res_left(monk, "ki") == 4, "PHB 79: the orc makes its save: 1 ki spent, once for that hit")
	monk.toggles.stunning = true
	eng._attack_with(monk, orc, atk_of(monk, "shortsword"))
	check(eng.has_cond(orc, "stunned") and eng.res_left(monk, "ki") == 3, "PHB 79: the next hit can try again")
	PF.real_dice()
	# Not with a ranged attack.
	board()
	monk = pc("monk", Vector2i(5, 5))
	orc = dummy(Vector2i(9, 5))
	PF.fight(eng, monk)
	monk.toggles.stunning = true
	PF.all_dice(1)
	PF.d20([15, 2])
	var dart: Dictionary = atk_of(monk, "dart")
	eng._attack_with(monk, orc, dart)
	check(not eng.has_cond(orc, "stunned") and eng.res_left(monk, "ki") == 5, "PHB 79: a dart (a ranged weapon attack) can't carry it")
	# An opportunity attack on the orc's turn: stunned until the end of the monk's next turn, not one turn more.
	board()
	monk = pc("monk", Vector2i(5, 5))
	orc = dummy(Vector2i(6, 5))
	PF.fight(eng, orc)
	monk.toggles.stunning = true
	PF.d20([15, 2])
	eng.move(orc, Vector2i(9, 5))
	check(eng.has_cond(orc, "stunned"), "PHB 79: an opportunity attack hit can stun too")
	eng.end_turn()
	PF.give_turn(eng, monk)
	eng.end_turn()
	check(not eng.has_cond(orc, "stunned"), "PHB 79: stunned on the orc's turn, it ends at the end of the monk's next turn")
	# A player is asked after a hit that wasn't held for choices (here a Flurry strike).
	board()
	monk = pc("monk", Vector2i(5, 5))
	orc = dummy(Vector2i(6, 5))
	PF.fight(eng, monk)
	eng.fix_ask = true
	eng.fix_answers = [1]
	eng.fix_n = 0
	eng.fix_wait = {}
	PF.d20([15, 2])
	eng._attack_with(monk, orc, eng._unarmed(monk), {"flurry": true, "open_hand": "none"})
	eng.fix_ask = false
	check(eng.has_cond(orc, "stunned") and eng.res_left(monk, "ki") == 4, "PHB 79: on a strike the player didn't arm it for, the game asks, and a yes spends the ki")
	PF.real_dice()

func _uncanny_dodge() -> void:
	print("== Uncanny Dodge (PHB 96)")
	board()
	var rog := pc("rogue", Vector2i(5, 5))
	var orc := dummy(Vector2i(6, 5))
	PF.fight(eng, orc)
	var hp0: int = int(rog.hp)
	PF.all_dice(6)
	PF.d20([], 18)
	eng._attack_with(orc, rog, eng.attacks_of(orc)[0])
	check(hp0 - int(rog.hp) == 4 and not eng.can_react(rog), "PHB 96: an attacker the rogue can see hits (6 + 3 = 9): the reaction halves it (4)")
	hp0 = int(rog.hp)
	eng._attack_with(orc, rog, eng.attacks_of(orc)[0])
	check(hp0 - int(rog.hp) == 9, "PHB 96: one reaction: the next hit that round is whole")
	board()
	rog = pc("rogue", Vector2i(5, 5))
	orc = dummy(Vector2i(6, 5))
	PF.fight(eng, orc)
	cond(orc, "invisible", orc)
	hp0 = int(rog.hp)
	PF.all_dice(6)
	PF.d20([], 18)
	eng._attack_with(orc, rog, eng.attacks_of(orc)[0])
	PF.real_dice()
	check(hp0 - int(rog.hp) == 9 and eng.can_react(rog), "PHB 96: not against an attacker the rogue can't see")

func _destroy_undead() -> void:
	print("== Destroy Undead (PHB 59)")
	board()
	var cle := pc("cleric", Vector2i(5, 5))
	var sh := PF.add_mon(eng, "shadow", Vector2i(7, 5))
	var sk := PF.add_mon(eng, "skeleton", Vector2i(5, 8))
	var gh := PF.add_mon(eng, "ghoul", Vector2i(9, 5))
	PF.fight(eng, cle)
	PF.all_dice(2)
	eng.execute(cle.id, "turn_undead", {"targets": [cle.id]})
	PF.real_dice()
	check(not eng.alive(sh), "PHB 59: at 5th level a CR 1/2 undead (shadow) that fails its save is destroyed")
	check(not eng.alive(sk), "PHB 59: and a CR 1/4 one (skeleton)")
	check(eng.alive(gh) and eng.has_tag(gh, "turned"), "PHB 59: a CR 1 ghoul is only turned")

# ---------------------------------------------------------------- spells

func _spiritual_weapon() -> void:
	print("== Spiritual Weapon (PHB 278)")
	board()
	var cle := caster("cleric", Vector2i(2, 5), 5, ["spiritual_weapon", "bless"])
	var orc := dummy(Vector2i(12, 5))
	var far := dummy(Vector2i(12, 12))
	PF.fight(eng, cle)
	PF.all_dice(1)
	PF.d20([], 15)
	var hp0: int = int(orc.hp)
	check(cast(cle, "spiritual_weapon", [orc]), "PHB 278: a bonus action, a creature 50 ft away (range 60 ft)")
	check(hp0 - int(orc.hp) == 1 + int(cle.mods.wis), "PHB 278: a melee spell attack: 1d8 + WIS force")
	check(int(cle.turn.bonus) == 0 and int(cle.turn.action) == 1 and cle.conc.is_empty(), "PHB 278: the action is still free, and no concentration")
	check(cast(cle, "sacred_flame", [orc]), "PHB 202: a cantrip with the action after a bonus-action spell")
	PF.give_turn(eng, cle)
	check(cast(cle, "bless", [cle]) and eng.has_tag(cle, "spiritual_weapon") or cle.effects.any(func(e): return str(e.get("tag", "")) == "spiritual_weapon"), "PHB 278: concentrating on Bless doesn't end the weapon")
	check(not eng.execute(cle.id, "spiritual_weapon_attack", {"targets": [far.id]}), "PHB 278: the weapon moves 20 ft: a creature 35 ft from it is out of its reach")
	hp0 = int(orc.hp)
	check(eng.execute(cle.id, "spiritual_weapon_attack", {"targets": [orc.id]}) and hp0 - int(orc.hp) == 1 + int(cle.mods.wis), "PHB 278: a bonus action on a later turn: it attacks again")
	board()
	cle = caster("cleric", Vector2i(2, 5), 7, ["spiritual_weapon"])
	orc = dummy(Vector2i(6, 5))
	PF.fight(eng, cle)
	PF.all_dice(1)
	PF.d20([], 15)
	hp0 = int(orc.hp)
	cast(cle, "spiritual_weapon", [orc], {"slot": 3})
	check(hp0 - int(orc.hp) == 1 + int(cle.mods.wis), "PHB 278: a 3rd-level slot adds nothing")
	PF.give_turn(eng, cle)
	cast(cle, "spiritual_weapon", [orc], {"slot": 4})
	hp0 = int(orc.hp)
	PF.give_turn(eng, cle)
	eng.execute(cle.id, "spiritual_weapon_attack", {"targets": [orc.id]})
	PF.real_dice()
	check(hp0 - int(orc.hp) == 2 + int(cle.mods.wis), "PHB 278: a 4th-level slot: 2d8 (+1d8 for every two slot levels above 2nd)")

func _hold_person() -> void:
	print("== Hold Person (PHB 251)")
	board()
	var cle := caster("cleric", Vector2i(2, 5), 5, ["hold_person"])
	var orc := dummy(Vector2i(10, 5))
	var wolf := PF.add_mon(eng, "wolf", Vector2i(8, 9))
	PF.fight(eng, cle)
	PF.d20([], 2)
	cast(cle, "hold_person", [wolf])
	check(not eng.has_cond(wolf, "paralyzed"), "PHB 251: a wolf isn't a humanoid")
	PF.give_turn(eng, cle)
	cast(cle, "hold_person", [orc])
	check(eng.has_cond(orc, "paralyzed") and conc(cle) == "hold_person", "PHB 251: a failed WIS save: paralyzed, with concentration")
	PF.give_turn(eng, orc)
	PF.d20([], 2)
	eng.end_turn()
	check(eng.has_cond(orc, "paralyzed"), "PHB 251: a failed save at the end of its turn: still held")
	PF.give_turn(eng, orc)
	PF.d20([], 19)
	eng.end_turn()
	check(not eng.has_cond(orc, "paralyzed"), "PHB 251: a success at the end of its turn ends the spell on it")
	board()
	cle = caster("cleric", Vector2i(2, 5), 5, ["hold_person"])
	var a := dummy(Vector2i(10, 3))
	var b := dummy(Vector2i(10, 9))
	var c3 := dummy(Vector2i(10, 15))
	PF.fight(eng, cle)
	PF.d20([], 2)
	cast(cle, "hold_person", [a, b, c3], {"slot": 3})
	PF.real_dice()
	check(eng.has_cond(a, "paralyzed") and eng.has_cond(b, "paralyzed"), "PHB 251: a 3rd-level slot holds two humanoids")
	check(not eng.has_cond(c3, "paralyzed"), "PHB 251: no third, and the targets must be within 30 ft of each other")
	board()
	cle = caster("cleric", Vector2i(2, 5), 5, ["hold_person"])
	a = dummy(Vector2i(10, 1))
	b = dummy(Vector2i(10, 9))
	PF.fight(eng, cle)
	PF.d20([], 2)
	cast(cle, "hold_person", [a, b], {"slot": 3})
	PF.real_dice()
	check(eng.has_cond(a, "paralyzed") != eng.has_cond(b, "paralyzed"), "PHB 251: two orcs 40 ft apart can't both be targeted")

func _misty_step() -> void:
	print("== Misty Step (PHB 260)")
	board()
	var w := wiz(Vector2i(5, 5), 5, ["misty_step"])
	var orc := dummy(Vector2i(6, 5))
	var orc2 := dummy(Vector2i(12, 7))
	PF.fight(eng, w)
	var s2: int = slots_left(w, 2)
	check(eng.execute(w.id, "sp:misty_step", {"cell": Vector2i(11, 5)}) and w.pos == Vector2i(11, 5), "PHB 260: teleport 30 ft to an unoccupied space you can see")
	check(int(w.turn.bonus) == 0 and int(w.turn.action) == 1 and slots_left(w, 2) == s2 - 1, "PHB 260: a bonus action and a 2nd-level slot")
	check(eng.can_react(orc), "PHB 195: teleporting provokes no opportunity attack")
	PF.give_turn(eng, w)
	s2 = slots_left(w, 2)
	check(not eng.execute(w.id, "sp:misty_step", {"cell": Vector2i(18, 5)}) and slots_left(w, 2) == s2, "PHB 260: 35 ft is too far (nothing spent)")
	check(not eng.execute(w.id, "sp:misty_step", {"cell": orc2.pos}) and w.pos == Vector2i(11, 5) and slots_left(w, 2) == s2, "PHB 260: not into a space a creature fills (nothing spent)")

func _mirror_image() -> void:
	print("== Mirror Image (PHB 260)")
	board()
	var w := wiz(Vector2i(5, 5), 5, ["mirror_image"])
	no_reaction_spells(w)
	var orc := dummy(Vector2i(6, 5))
	PF.fight(eng, w)
	check(cast(w, "mirror_image") and w.conc.is_empty(), "PHB 260: three duplicates, no concentration")
	var mi: Dictionary = {}
	for e in w.effects:
		if str(e.get("tag", "")) == "mirror_image":
			mi = e
	check(int(mi.get("images", 0)) == 3, "PHB 260: three images")
	PF.give_turn(eng, orc)
	w.resources.lucky.cur = 0
	var axe: Dictionary = eng.attacks_of(orc)[0]
	var dup_ac: int = 10 + int(w.mods.dex)
	var hp0: int = int(w.hp)
	PF.all_dice(1)
	PF.d20([6, 8])
	eng._attack_with(orc, w, axe)
	check(int(mi.images) == 2 and int(w.hp) == hp0, "PHB 260: three images: a d20 of 6+ (6) turns the attack on a duplicate; 8 + 5 hits its AC %d and destroys it" % dup_ac)
	PF.d20([8, 20])
	eng._attack_with(orc, w, axe)
	check(int(mi.images) == 1 and int(w.hp) == hp0, "PHB 260: two images: 8+ (8); even a natural 20 only destroys a duplicate")
	PF.d20([11, 3])
	eng._attack_with(orc, w, axe)
	check(int(mi.images) == 1 and int(w.hp) == hp0, "PHB 260: one image: 11+ (11); a miss (3 + 5) leaves the duplicate")
	PF.d20([10, 20])
	eng._attack_with(orc, w, axe)
	check(int(mi.images) == 1 and int(w.hp) < hp0, "PHB 260: one image: 10 isn't enough, the attack goes at the wizard")
	PF.d20([11, 15])
	eng._attack_with(orc, w, axe)
	check(not w.effects.any(func(e): return str(e.get("tag", "")) == "mirror_image"), "PHB 260: the last duplicate destroyed ends the spell")
	board()
	w = wiz(Vector2i(5, 5), 5, ["mirror_image"])
	no_reaction_spells(w)
	orc = dummy(Vector2i(6, 5))
	PF.fight(eng, w)
	cast(w, "mirror_image")
	PF.give_turn(eng, orc)
	w.resources.lucky.cur = 0
	cond(orc, "blinded", orc)
	hp0 = int(w.hp)
	PF.d20([20, 20, 20])
	eng._attack_with(orc, w, eng.attacks_of(orc)[0])
	PF.real_dice()
	check(int(w.hp) < hp0 and int(mi2(w).get("images", 0)) == 3, "PHB 260: a blinded attacker isn't fooled by the duplicates (no image roll: its attack, at disadvantage, rolls 20 and 20)")

func mi2(w: Dictionary) -> Dictionary:
	for e in w.effects:
		if str(e.get("tag", "")) == "mirror_image":
			return e
	return {}

func _invisibility() -> void:
	print("== Invisibility (PHB 254)")
	board()
	var w := wiz(Vector2i(5, 5), 5, ["invisibility"])
	var rog := pc("rogue", Vector2i(5, 6))
	var mk := pc("monk", Vector2i(5, 4))
	var orc := dummy(Vector2i(9, 5))
	PF.fight(eng, w)
	check(cast(w, "invisibility", [rog]) and eng.has_cond(rog, "invisible") and conc(w) == "invisibility", "PHB 254: a creature you touch is invisible, with concentration")
	check(eng.attack_advantage(orc, rog, false, eng.attacks_of(orc)[1]) == -1, "PHB 291: attacks against it have disadvantage")
	PF.give_turn(eng, rog)
	PF.all_dice(1)
	PF.d20([], 15)
	eng._attack_with(rog, orc, atk_of(rog, "shortbow"))
	check(not eng.has_cond(rog, "invisible"), "PHB 254: it ends when the target attacks")
	board()
	w = wiz(Vector2i(5, 5), 5, ["invisibility"])
	rog = pc("rogue", Vector2i(5, 6))
	mk = pc("monk", Vector2i(5, 4))
	orc = dummy(Vector2i(9, 5))
	PF.fight(eng, w)
	cast(w, "invisibility", [rog, mk], {"slot": 3})
	check(eng.has_cond(rog, "invisible") and eng.has_cond(mk, "invisible"), "PHB 254: a 3rd-level slot: one more creature")
	cast(w, "fire_bolt", [orc])
	check(eng.has_cond(rog, "invisible"), "PHB 254: the caster casting another spell doesn't end it on others")
	PF.give_turn(eng, w)
	w.pos = Vector2i(5, 5)
	board()
	w = wiz(Vector2i(5, 5), 5, ["invisibility"])
	orc = dummy(Vector2i(9, 5))
	PF.fight(eng, w)
	cast(w, "invisibility", [w])
	PF.give_turn(eng, w)
	cast(w, "fire_bolt", [orc])
	PF.real_dice()
	check(not eng.has_cond(w, "invisible"), "PHB 254: it ends when the target casts a spell")

func _aid() -> void:
	print("== Aid (PHB 211)")
	board()
	var pal := caster("paladin", Vector2i(5, 5), 5, ["aid"])
	var cle := pc("cleric", Vector2i(5, 6))
	var rog := pc("rogue", Vector2i(5, 7))
	var mk := pc("monk", Vector2i(5, 8))
	dummy(Vector2i(20, 5))
	PF.fight(eng, pal)
	var mx := [int(pal.max_hp), int(cle.max_hp), int(rog.max_hp)]
	cle.hp = int(cle.max_hp) - 7
	check(cast(pal, "aid", [pal, cle, rog]), "PHB 211: up to three creatures within 30 ft")
	check(int(pal.max_hp) == mx[0] + 5 and int(cle.max_hp) == mx[1] + 5 and int(rog.max_hp) == mx[2] + 5, "PHB 211: hit point maximum +5")
	check(int(cle.hp) == int(mx[1]) - 2, "PHB 211: current hit points +5 too")
	PF.give_turn(eng, pal)
	cast(pal, "aid", [cle])
	check(int(cle.max_hp) == mx[1] + 5, "PHB 205: a second Aid doesn't stack")
	board()
	pal = caster("paladin", Vector2i(5, 5), 9, ["aid"])
	mk = pc("monk", Vector2i(5, 6))
	dummy(Vector2i(20, 5))
	PF.fight(eng, pal)
	var m0: int = int(mk.max_hp)
	mk.hp = 0
	cast(pal, "aid", [mk], {"slot": 3})
	check(int(mk.max_hp) == m0 + 10 and int(mk.hp) == 10 and eng.conscious(mk), "PHB 211: a 3rd-level slot gives +10; a creature at 0 hit points comes up to 10")

func _find_steed() -> void:
	print("== Find Steed (PHB 240)")
	board()
	var pal := caster("paladin", Vector2i(5, 5), 5, ["find_steed"])
	var orc := dummy(Vector2i(20, 5))
	PF.fight(eng, pal)
	var fs := action(pal, "sp:find_steed")
	check(not fs.is_empty() and not fs.get("enabled", true), "PHB 240: a casting time of 10 minutes: not in a fight")
	board()
	pal = caster("paladin", Vector2i(5, 5), 5, ["find_steed", "shield_of_faith"])
	check(cast(pal, "find_steed", [], {"cell": Vector2i(6, 5), "opts": {"form": "warhorse", "spirit": "fey"}}), "PHB 240: out of a fight, the steed is called")
	var steed: Dictionary = {}
	for o in eng.all_combatants():
		if o.get("steed", false) and str(o.get("summoner", "")) == str(pal.id):
			steed = o
	check(not steed.is_empty() and str(steed.get("monster_id", "")) == "warhorse", "PHB 240: a warhorse")
	check(str(steed.get("type", "")) == "fey", "PHB 240: its type is the one picked: celestial, fey or fiend (fey)")
	check(int(steed.get("scores", {}).get("int", 0)) >= 6, "PHB 240: Intelligence at least 6")

func _branding_smite() -> void:
	print("== Branding Smite (PHB 219)")
	board()
	var pal := caster("paladin", Vector2i(5, 5), 5, ["branding_smite"])
	var orc := dummy(Vector2i(6, 5))
	PF.fight(eng, pal)
	check(cast(pal, "branding_smite") and int(pal.turn.bonus) == 0 and conc(pal) == "branding_smite", "PHB 219: a bonus action, with concentration")
	cond(orc, "invisible", orc)
	PF.all_dice(1)
	PF.d20([], 18)
	var hp0: int = int(orc.hp)
	eng._attack_with(pal, orc, atk_of(pal, "longsword"))
	check(hp0 - int(orc.hp) == 1 + int(pal.mods.str) + 2 + 2, "PHB 219: the next weapon hit deals 2d6 radiant more (dueling +2)")
	check(conc(pal) == "branding_smite", "PHB 219: the spell goes on after the hit")
	check(not eng.has_cond(orc, "invisible"), "PHB 219: the target becomes visible and can't become invisible while the spell lasts")
	var lit := Lighting.sources(eng).any(func(s): return str(s.get("owner", "")) == str(orc.id) and int(s.ft) == 5 and int(s.get("bright", 0)) == 0)
	check(lit, "PHB 219: it sheds dim light in a 5-ft radius")
	hp0 = int(orc.hp)
	eng._attack_with(pal, orc, atk_of(pal, "longsword"))
	check(hp0 - int(orc.hp) == 1 + int(pal.mods.str) + 2, "PHB 219: only the next hit gets the radiant damage")
	eng.end_concentration(pal)
	check(eng.has_cond(orc, "invisible"), "PHB 219: when the spell ends it can be invisible again")
	PF.real_dice()

func _fireball() -> void:
	print("== Fireball (PHB 241)")
	board(40, 16)
	var w := wiz(Vector2i(2, 5), 6, ["fireball"])
	var a := dummy(Vector2i(20, 5))
	var b := dummy(Vector2i(23, 5))
	var c := dummy(Vector2i(26, 5))
	PF.fight(eng, w)
	var ha: int = int(a.hp)
	var hb: int = int(b.hp)
	var hc: int = int(c.hp)
	PF.all_dice(1)
	PF.d20([2, 19, 2])
	check(cast(w, "fireball", [], {"cell": Vector2i(21, 5)}), "PHB 241: a point within 150 ft")
	check(ha - int(a.hp) == 8, "PHB 241: a failed DEX save: 8d6 fire (8)")
	check(hb - int(b.hp) == 4, "PHB 241: a success: half (4)")
	check(hc == int(c.hp), "PHB 241: 25 ft from the point: outside the 20-ft sphere")
	board(40, 16)
	w = wiz(Vector2i(2, 5), 8, ["fireball"])
	a = dummy(Vector2i(20, 5))
	PF.fight(eng, w)
	ha = int(a.hp)
	PF.all_dice(1)
	PF.d20([], 2)
	cast(w, "fireball", [], {"cell": Vector2i(21, 5), "slot": 4})
	PF.real_dice()
	check(ha - int(a.hp) == 9, "PHB 241: a 4th-level slot (character level 8): 9d6")

func _counterspell() -> void:
	print("== Counterspell (PHB 228)")
	board()
	var w := wiz(Vector2i(5, 5), 6, ["counterspell"])
	var pal := pc("paladin", Vector2i(5, 7))
	var mage := PF.add_mon(eng, "mage", Vector2i(12, 5))
	PF.fight(eng, mage)
	mage.toggles["auto_fix"] = {"counterspell": "never"}
	eng.use_reaction(mage)
	var s3: int = slots_left(w, 3)
	var hp0: int = int(pal.hp)
	eng.execute(mage.id, "sp:magic_missile", {"targets": [pal.id]})
	check(int(pal.hp) == hp0 and slots_left(w, 3) == s3 - 1 and not eng.can_react(w), "PHB 228: a 1st-level spell (Magic Missile) is countered with a 3rd-level slot and the reaction")
	board()
	w = wiz(Vector2i(5, 5), 6, ["counterspell"])
	pal = pc("paladin", Vector2i(5, 7))
	mage = PF.add_mon(eng, "mage", Vector2i(12, 5))
	PF.fight(eng, mage)
	eng.use_reaction(mage)
	hp0 = int(pal.hp)
	PF.all_dice(1)
	PF.d20([], 18)
	eng.fix_ask = true
	eng.fix_answers = [3]
	eng.fix_n = 0
	eng.fix_wait = {}
	mage.toggles["auto_fix"] = {"counterspell": "never"}
	eng.execute(mage.id, "sp:fire_bolt", {"targets": [pal.id]})
	eng.fix_ask = false
	check(int(pal.hp) == hp0 and not eng.can_react(w), "PHB 228: a cantrip can be countered too (the player chose to)")
	board()
	w = wiz(Vector2i(5, 5), 6, ["counterspell"])
	pal = pc("paladin", Vector2i(5, 7))
	mage = PF.add_mon(eng, "mage", Vector2i(12, 5))
	PF.fight(eng, mage)
	hp0 = int(pal.hp)
	PF.all_dice(1)
	PF.d20([], 18)
	eng.execute(mage.id, "sp:fire_bolt", {"targets": [pal.id]})
	check(int(pal.hp) < hp0 and eng.can_react(w), "PHB 228: a wizard the game plays doesn't spend a 3rd-level slot on a cantrip")
	# The mage answers the wizard's Counterspell with its own.
	board()
	w = wiz(Vector2i(5, 5), 6, ["counterspell"])
	pal = pc("paladin", Vector2i(5, 7))
	mage = PF.add_mon(eng, "mage", Vector2i(12, 5))
	PF.fight(eng, mage)
	hp0 = int(pal.hp)
	eng.execute(mage.id, "sp:magic_missile", {"targets": [pal.id]})
	PF.real_dice()
	check(not eng.can_react(w) and not eng.can_react(mage) and int(pal.hp) < hp0, "PHB 228: Counterspell is a spell: the mage counters the wizard's Counterspell, and Magic Missile goes through")
	# A higher-level spell needs a check with a lower slot.
	board()
	w = wiz(Vector2i(5, 5), 6, ["counterspell"])
	pal = pc("paladin", Vector2i(5, 7))
	mage = PF.add_mon(eng, "mage", Vector2i(12, 5))
	PF.fight(eng, mage)
	eng.use_reaction(mage)
	PF.d20([], 5)
	eng.execute(mage.id, "sp:greater_invisibility", {"targets": [mage.id]})
	PF.real_dice()
	check(eng.has_cond(mage, "invisible") and not eng.can_react(w), "PHB 228: a 4th-level spell against a 3rd-level Counterspell: a failed check (5 + 4 against DC 14) lets it through")

func _haste() -> void:
	print("== Haste (PHB 250)")
	board()
	var w := wiz(Vector2i(5, 5), 6, ["haste"])
	var pal := pc("paladin", Vector2i(5, 7))
	var orc := dummy(Vector2i(6, 7))
	PF.fight(eng, w)
	var ac0: int = eng.eff_ac(pal)
	var sp0: int = eng.eff_speed(pal)
	check(cast(w, "haste", [pal]) and conc(w) == "haste", "PHB 250: a willing creature within 30 ft, with concentration")
	check(eng.eff_ac(pal) == ac0 + 2 and eng.eff_speed(pal) == sp0 * 2, "PHB 250: +2 AC and double speed")
	PF.d20([5, 15])
	check(eng.saving_throw(pal, "dex", 14, orc, {}), "PHB 250: advantage on DEX saves (5 and 15, DEX -1, against DC 14)")
	PF.give_turn(eng, pal)
	PF.all_dice(1)
	PF.d20([], 15)
	weapon_attack(pal, orc, "longsword")
	weapon_attack(pal, orc, "longsword")
	check(weapon_attack(pal, orc, "longsword"), "PHB 250: the extra action: one weapon attack")
	check(not weapon_attack(pal, orc, "longsword"), "PHB 250: only one")
	PF.real_dice()
	# Lethargy.
	PF.give_turn(eng, w)
	eng.end_concentration(w)
	PF.give_turn(eng, pal)
	check(eng.move_left(pal) == 0 and int(pal.turn.action) <= 0 and int(pal.turn.get("haste_action", 0)) == 0, "PHB 250: when the spell ends, the paladin can't move or take actions until after its next turn")
	check(not action(pal, "atk:w_longsword").get("enabled", false), "PHB 250: (no attack)")
	eng.end_turn()
	PF.give_turn(eng, pal)
	check(eng.move_left(pal) > 0 and int(pal.turn.action) == 1, "PHB 250: after that turn it acts normally again")

func _hypnotic_pattern() -> void:
	print("== Hypnotic Pattern (PHB 252)")
	board(30, 16)
	var w := wiz(Vector2i(2, 5), 6, ["hypnotic_pattern"])
	var a := dummy(Vector2i(14, 5))
	var b := dummy(Vector2i(15, 6))
	var bl := dummy(Vector2i(14, 7))
	PF.fight(eng, w)
	cond(bl, "blinded", bl)
	PF.d20([], 2)
	check(cast(w, "hypnotic_pattern", [], {"cell": Vector2i(15, 6)}) and conc(w) == "hypnotic_pattern", "PHB 252: a 30-ft cube within 120 ft, with concentration")
	check(eng.has_cond(a, "charmed") and eng.is_incapacitated(a) and eng.eff_speed(a) == 0, "PHB 252: a failed WIS save: charmed, incapacitated and speed 0")
	check(not eng.has_cond(bl, "charmed"), "PHB 252: a creature that can't see the pattern isn't affected")
	PF.all_dice(1)
	eng.apply_damage(a, [{"amount": 3, "type": "fire"}], w, {"spell": true})
	check(not eng.has_cond(a, "charmed"), "PHB 252: damage ends it")
	var orc2 := dummy(Vector2i(16, 6))
	join(orc2)
	PF.give_turn(eng, orc2)
	check(eng.execute(orc2.id, "wake", {"targets": [b.id]}) and not eng.has_cond(b, "charmed"), "PHB 252: or someone's action shaking it out of the stupor")
	PF.real_dice()

func _spirit_guardians() -> void:
	print("== Spirit Guardians (PHB 278)")
	board()
	var cle := caster("cleric", Vector2i(5, 5), 5, ["spirit_guardians"])
	var orc := dummy(Vector2i(7, 5))
	var far := dummy(Vector2i(11, 5))
	PF.fight(eng, cle)
	check(cast(cle, "spirit_guardians") and conc(cle) == "spirit_guardians", "PHB 278: a 15-ft aura, with concentration")
	check(eng.eff_speed(orc) == 15, "PHB 278: an enemy in the area moves at half speed")
	PF.all_dice(1)
	PF.d20([], 2)
	var hp0: int = int(orc.hp)
	PF.give_turn(eng, orc)
	check(hp0 - int(orc.hp) == 3 and PF.log_text(eng).contains("radiant"), "PHB 278: starting its turn there, a failed WIS save: 3d8 radiant (3)")
	PF.d20([], 19)
	hp0 = int(far.hp)
	PF.give_turn(eng, far)
	eng.move(far, Vector2i(8, 5))
	check(hp0 - int(far.hp) == 1, "PHB 278: entering the area on its turn, a success: half (1)")
	hp0 = int(far.hp)
	eng.teleport(far, Vector2i(9, 5))
	eng.teleport(far, Vector2i(8, 5))
	check(hp0 == int(far.hp), "PHB 278: only the first time it enters on a turn")
	board()
	cle = caster("cleric", Vector2i(5, 5), 7, ["spirit_guardians"], {"alignment": "ne"})
	orc = dummy(Vector2i(7, 5))
	PF.fight(eng, cle)
	cast(cle, "spirit_guardians", [], {"slot": 4})
	PF.all_dice(1)
	PF.d20([], 2)
	PF.clear_log(eng)
	hp0 = int(orc.hp)
	PF.give_turn(eng, orc)
	PF.real_dice()
	check(hp0 - int(orc.hp) == 4, "PHB 278: a 4th-level slot: 4d8")
	check(PF.log_text(eng).contains("necrotic"), "PHB 278: an evil caster's spirits deal necrotic damage")

func _revivify() -> void:
	print("== Revivify (PHB 272)")
	board()
	var cle := caster("cleric", Vector2i(5, 5), 5, ["revivify"])
	var rog := pc("rogue", Vector2i(5, 6))
	dummy(Vector2i(20, 5))
	PF.fight(eng, cle)
	cle.coins = {"gp": 1000}
	rog.hp = 0
	rog.death = {"s": 0, "f": 3, "stable": false, "dead": true, "died_at": int(eng.s.get("clock", 0))}
	var gp0: int = Inventory.wealth_cp(cle.coins)
	check(cast(cle, "revivify", [rog]), "PHB 272: a creature that died within the last minute")
	check(int(rog.hp) == 1 and not rog.death.dead and eng.conscious(rog), "PHB 272: it returns to life with 1 hit point")
	check(Inventory.wealth_cp(cle.coins) == gp0 - 30000, "PHB 272: 300 gp of diamonds are used up")
	board()
	cle = caster("cleric", Vector2i(5, 5), 5, ["revivify"])
	rog = pc("rogue", Vector2i(5, 6))
	dummy(Vector2i(20, 5))
	PF.fight(eng, cle)
	cle.coins = {"gp": 1000}
	rog.hp = 0
	rog.death = {"s": 0, "f": 3, "stable": false, "dead": true, "died_at": int(eng.s.get("clock", 0)) - 11}
	check(not cast(cle, "revivify", [rog]), "PHB 272: not after more than a minute")

func _dispel_magic() -> void:
	print("== Dispel Magic (PHB 234)")
	board()
	var cle := caster("cleric", Vector2i(4, 6), 5, ["dispel_magic", "bless"])
	var pal := pc("paladin", Vector2i(5, 6))
	var mage := PF.add_mon(eng, "mage", Vector2i(20, 6))
	PF.fight(eng, cle)
	eng.use_reaction(mage)
	eng.start_concentration(mage, "hold_person", "Hold Person")
	eng.add_effect(pal, {"name": "Held", "cond": "paralyzed", "src": mage.id, "spell": "hold_person", "conc": true, "rounds": 10, "tick_cid": mage.id})
	eng.add_effect(pal, {"name": "Blessed", "src": cle.id, "spell": "bless", "conc": true, "mods": {"attack_dice": "1d4"}, "rounds": 10, "tick_cid": cle.id})
	cast(cle, "dispel_magic", [pal])
	check(not eng.has_cond(pal, "paralyzed") and mage.conc.is_empty(), "PHB 234: any spell of 3rd level or lower on the target ends (Hold Person)")
	check(not pal.effects.any(func(e): return str(e.get("name", "")) == "Blessed"), "PHB 234: every one of them: the cleric's own Bless too")
	board()
	cle = caster("cleric", Vector2i(4, 6), 5, ["dispel_magic"])
	mage = PF.add_mon(eng, "mage", Vector2i(6, 6))
	PF.fight(eng, cle)
	eng.use_reaction(mage)
	eng.start_concentration(mage, "greater_invisibility", "Greater Invisibility")
	eng.add_effect(mage, {"name": "Greater Invisibility", "cond": "invisible", "src": mage.id, "spell": "greater_invisibility", "conc": true, "rounds": 10, "tick_cid": mage.id})
	PF.d20([5])
	check(cast(cle, "dispel_magic", [mage]) and slots_left(cle, 3) == 1, "PHB 234: Dispel Magic names a creature within range, not one you can see: cast at the invisible mage")
	check(eng.has_cond(mage, "invisible"), "PHB 234: a 4th-level spell needs a check, DC 14: 5 + 4 fails")
	PF.give_turn(eng, cle)
	PF.d20([10])
	cast(cle, "dispel_magic", [mage])
	PF.real_dice()
	check(not mage.effects.any(func(e): return str(e.get("spell", "")) == "greater_invisibility"), "PHB 234: 10 + 4 succeeds")

func _blink() -> void:
	print("== Blink (PHB 219)")
	board()
	var w := wiz(Vector2i(5, 5), 6, ["blink"])
	no_reaction_spells(w)
	var orc := dummy(Vector2i(6, 5))
	PF.fight(eng, w)
	check(cast(w, "blink") and w.conc.is_empty(), "PHB 219: 1 minute, no concentration")
	PF.d20([11])
	eng.end_turn()
	check(not eng.same_space(orc, w), "PHB 219: an 11 at the end of the wizard's turn: it is on the Ethereal Plane")
	PF.give_turn(eng, orc)
	check(not eng.execute(orc.id, "atk:" + str(eng.attacks_of(orc)[0].id), {"targets": [w.id]}), "PHB 219: creatures that aren't there can't attack it")
	PF.give_turn(eng, w)
	check(eng.same_space(orc, w), "PHB 219: it returns at the start of its next turn")
	PF.d20([10])
	eng.end_turn()
	PF.real_dice()
	check(eng.same_space(orc, w), "PHB 219: a 10 keeps it here")

func _dimension_door() -> void:
	print("== Dimension Door (PHB 233)")
	board(40, 16)
	var w := wiz(Vector2i(5, 5), 8, ["dimension_door"])
	var rog := pc("rogue", Vector2i(5, 6))
	var mk := pc("monk", Vector2i(12, 12))
	var orc := dummy(Vector2i(6, 5))
	PF.fight(eng, w)
	check(cast(w, "dimension_door", [], {"cell": Vector2i(30, 5), "targets": [rog.id]}) and w.pos == Vector2i(30, 5), "PHB 233: teleport to a spot up to 500 ft away")
	check(rog.pos != Vector2i(5, 6) and eng.dist(rog, w) <= 5, "PHB 233: one willing creature within 5 ft comes along, next to the wizard")
	check(eng.can_react(orc), "PHB 195: no opportunity attacks")
	board(40, 16)
	w = wiz(Vector2i(5, 5), 8, ["dimension_door"])
	var horse := dummy(Vector2i(3, 5), "warhorse", "party")
	PF.fight(eng, w)
	check(cast(w, "dimension_door", [], {"cell": Vector2i(30, 5), "targets": [horse.id]}) and w.pos == Vector2i(30, 5) and horse.pos == Vector2i(3, 5),
		"PHB 233: a willing creature larger than the wizard (a Large warhorse) can't come along")
	board(40, 16)
	w = wiz(Vector2i(5, 5), 8, ["dimension_door"])
	for y in 16:
		eng.set_cell(Vector2i(10, y), EngineBase.WALL)
	PF.fight(eng, w)
	check(cast(w, "dimension_door", [], {"cell": Vector2i(20, 5)}) and w.pos == Vector2i(20, 5),
		"PHB 233: a spot the wizard can't see, beyond a wall, named by distance and direction")
	board(40, 16)
	w = wiz(Vector2i(5, 5), 8, ["dimension_door"])
	orc = dummy(Vector2i(30, 5))
	PF.fight(eng, w)
	var hp0: int = int(w.hp)
	PF.all_dice(1)
	cast(w, "dimension_door", [], {"cell": Vector2i(30, 5)})
	PF.real_dice()
	check(w.pos == Vector2i(5, 5) and hp0 - int(w.hp) == 4, "PHB 233: a destination a creature fills: 4d6 force (4) and the spell fails")
