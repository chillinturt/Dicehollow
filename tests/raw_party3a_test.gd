extends Node
## Combat RAW test plan, chat 6: the party's monk and paladin at levels 2-3 (2014 PHB), with exact numbers.
## The Monastic Way and Sacred Oath are still undecided, so Open Hand and Devotion stand in (the fixture's defaults).
## Uses tests/helpers/party_fixture.gd and fixed dice.
## Run: Godot --headless --path . res://tests/raw_party3a_test.tscn   (exit code 1 on failure)
##
## Known simplifications, not asserted here:
## - The game has no jumping, so Step of the Wind's doubled jump distance has nothing to change.
## - Both Flurry strikes are aimed at the one creature picked; if the first drops it, the second isn't re-aimed.
## - Deflect Missiles is used automatically on the first ranged weapon hit, and doesn't check for a free hand.
## - Outside the after-a-hit question, Divine Smite on an opportunity attack is armed in advance with its toggle.
## - Sacred Weapon works with whichever weapon the paladin attacks with, not one weapon picked when it is used.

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
	_ki()
	_flurry()
	_patient_defense()
	_step_of_the_wind()
	_unarmored_movement()
	_deflect()
	_throw_back()
	_open_hand()
	_fighting_styles()
	_protection()
	_smite_dice()
	_smite_limits()
	_smite_after_the_hit()
	_divine_health()
	_sacred_weapon()
	_turn_the_unholy()
	PF.real_dice()
	print("raw_party3a_test: %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ---------------------------------------------------------------- helpers

func board() -> void:
	PF.real_dice()
	eng = PF.engine()

func pc(role: String, at: Vector2i, level := 3, opts := {}) -> Dictionary:
	return PF.add_pc(eng, PF.sheet(role, level, opts), at)

## A monster that can soak up anything, with no resistances in the way.
func dummy(at: Vector2i, mid := "orc") -> Dictionary:
	var m := PF.add_mon(eng, mid, at)
	m.max_hp = 500
	m.hp = 500
	m.ac = 10
	return m

func action(c: Dictionary, aid: String) -> Dictionary:
	for x in eng.get_actions(c):
		if str(x.id) == aid:
			return x
	return {}

func usable(c: Dictionary, aid: String) -> bool:
	var x := action(c, aid)
	return not x.is_empty() and bool(x.enabled)

func atk_of(c: Dictionary, weapon: String, thrown := false) -> Dictionary:
	for x in eng.attacks_of(c):
		if str(x.get("weapon", "")) == weapon and bool(x.get("thrown", false)) == thrown:
			return x
	return {}

func ki(c: Dictionary) -> int:
	return eng.res_left(c, "ki")

## Hit points `t` loses when `c` attacks with `atk`: attack d20 = d, other d20s = save, every other die = die.
func swing(c: Dictionary, t: Dictionary, atk: Dictionary, d := 15, save := 2, die := 3) -> int:
	var before: int = int(t.hp)
	PF.all_dice(die)
	PF.d20([d], save)
	eng._attack_with(c, t, atk)
	PF.real_dice()
	return before - int(t.hp)

func flurry(c: Dictionary, t: Dictionary, opts := {}, save := 2) -> bool:
	c.turn.attacked = true
	PF.all_dice(1)
	# Each strike hits on a 15; a strike that trips or pushes is followed by the target's save.
	var faces: Array = []
	for k in ["strike1", "strike2"]:
		faces.append(15)
		if str(opts.get(k, "prone")) in ["prone", "push"]:
			faces.append(save)
	PF.d20(faces, save)
	var ok: bool = eng.execute(c.id, "flurry_of_blows", {"targets": [t.id], "opts": opts})
	PF.real_dice()
	return ok

# ---------------------------------------------------------------- the monk

func _ki() -> void:
	print("== Ki (PHB 78)")
	for lv in [2, 3, 5]:
		board()
		var m := pc("monk", Vector2i(5, 5), lv)
		check(ki(m) == lv, "PHB 78: a level %d monk has %d ki points" % [lv, lv])
	board()
	var m1 := pc("monk", Vector2i(5, 5), 1)
	check(action(m1, "flurry_of_blows").is_empty() and action(m1, "patient_defense").is_empty() and action(m1, "step_of_the_wind").is_empty(), "PHB 78: no ki features at level 1")
	board()
	var m2 := pc("monk", Vector2i(5, 5))
	m2.resources.ki.cur = 0
	eng.short_rest()
	check(ki(m2) == 3, "PHB 78: a short rest gives all ki back")

func _flurry() -> void:
	print("== Flurry of Blows (PHB 78)")
	board()
	var m := pc("monk", Vector2i(5, 5))
	var t := dummy(Vector2i(6, 5))
	PF.fight(eng, m)
	check(not usable(m, "flurry_of_blows"), "PHB 78: not before the Attack action")
	var before: int = int(t.hp)
	check(flurry(m, t, {"strike1": "none", "strike2": "none"}), "after the Attack action it goes off")
	check(ki(m) == 2, "PHB 78: it costs 1 ki")
	check(int(m.turn.bonus) == 0, "PHB 78: it takes the bonus action")
	var per: int = 1 + int(m.mods.dex)
	check(before - int(t.hp) == 2 * per, "PHB 78: two unarmed strikes, each 1d4 + DEX (1s: %d)" % (2 * per))
	check(not usable(m, "martial_arts"), "PHB 78: no Martial Arts strike too, the bonus action is gone")
	PF.give_turn(eng, m)
	m.turn.attacked = true
	m.resources.ki.cur = 0
	check(not usable(m, "flurry_of_blows"), "PHB 78: nothing with 0 ki")

func _patient_defense() -> void:
	print("== Patient Defense (PHB 78)")
	board()
	var m := pc("monk", Vector2i(5, 5))
	var t := dummy(Vector2i(6, 5))
	PF.fight(eng, m)
	check(usable(m, "patient_defense"), "PHB 78: no Attack action needed first")
	check(eng.execute(m.id, "patient_defense", {}), "it goes off")
	check(ki(m) == 2, "PHB 78: it costs 1 ki")
	check(int(m.turn.bonus) == 0 and int(m.turn.action) == 1, "PHB 78: bonus action, the action is left")
	check(eng.has_tag(m, "dodge"), "PHB 78: the monk is Dodging")
	check(eng.attack_advantage(t, m, true) == -1, "PHB 192: attacks against it have disadvantage")

func _step_of_the_wind() -> void:
	print("== Step of the Wind (PHB 78)")
	board()
	var m := pc("monk", Vector2i(5, 5))
	dummy(Vector2i(15, 12))
	PF.fight(eng, m)
	var a := action(m, "step_of_the_wind")
	var ids: Array = a.get("choices", []).map(func(x): return str(x[0]))
	check("dash" in ids and "disengage" in ids, "PHB 78: the player picks Dash or Disengage")
	var left: int = int(m.turn.move)
	check(eng.execute(m.id, "step_of_the_wind", {"opts": {"mode": "dash"}}), "Dash goes off")
	check(ki(m) == 2 and int(m.turn.bonus) == 0 and int(m.turn.action) == 1, "PHB 78: 1 ki and the bonus action")
	check(int(m.turn.move) == left + eng.eff_speed(m), "PHB 192: Dash adds the monk's speed")
	check(not m.turn.get("disengaged", false), "PHB 78: Dash OR Disengage: a Dash doesn't disengage too")
	PF.give_turn(eng, m)
	left = int(m.turn.move)
	check(eng.execute(m.id, "step_of_the_wind", {"opts": {"mode": "disengage"}}), "Disengage goes off")
	check(bool(m.turn.get("disengaged", false)), "PHB 78: Disengage as a bonus action")
	check(int(m.turn.move) == left, "PHB 78: Dash OR Disengage: a Disengage gives no extra movement")

func _unarmored_movement() -> void:
	print("== Unarmored Movement (PHB 78)")
	board()
	check(eng.eff_speed(pc("monk", Vector2i(2, 2), 1)) == 35, "PHB 24, 78: a wood elf monk walks 35 ft at level 1")
	check(eng.eff_speed(pc("monk", Vector2i(4, 2), 2)) == 45, "PHB 78: +10 ft at level 2")
	check(eng.eff_speed(pc("monk", Vector2i(6, 2), 3)) == 45, "PHB 78: still +10 ft at level 3")
	var armored := {"monk": {"equipment": {"armor": "leather", "shield": false, "weapons": ["shortsword"], "weapon_bonus": 0, "armor_bonus": 0}}}
	check(eng.eff_speed(pc("monk", Vector2i(8, 2), 3, armored)) == 35, "PHB 78: none in armor")
	var shielded := {"monk": {"equipment": {"armor": "", "shield": true, "weapons": ["shortsword"], "weapon_bonus": 0, "armor_bonus": 0}}}
	check(eng.eff_speed(pc("monk", Vector2i(10, 2), 3, shielded)) == 35, "PHB 78: none with a shield")

func _deflect() -> void:
	print("== Deflect Missiles: the reduction (PHB 78)")
	var shot := [{"amount": 20, "type": "piercing"}]
	var opts := {"attack": true, "ranged_weapon": true}
	board()
	var m := pc("monk", Vector2i(5, 5))
	var g := dummy(Vector2i(10, 5))
	PF.fight(eng, g)
	m.max_hp = 100
	m.hp = 100
	m.toggles.auto_fix = {"deflect_return": "never"}
	var red: int = 4 + int(m.mods.dex) + 3
	PF.all_dice(4)
	eng.apply_damage(m, shot.duplicate(true), g, opts)
	check(100 - int(m.hp) == 20 - red, "PHB 78: 20 damage less 1d10 (4) + DEX + monk level")
	check(not eng.can_react(m), "PHB 78: it takes the reaction")
	m.hp = 100
	eng.apply_damage(m, shot.duplicate(true), g, opts)
	check(int(m.hp) == 80, "PHB 190: one reaction, so a second arrow lands in full")
	PF.give_turn(eng, m)
	PF.give_turn(eng, g)
	m.turn.reaction = true
	m.hp = 100
	eng.apply_damage(m, shot.duplicate(true), g, {"attack": true, "melee": true})
	check(int(m.hp) == 80 and eng.can_react(m), "PHB 78: nothing against a melee attack")
	m.hp = 100
	eng.apply_damage(m, shot.duplicate(true), g, {"attack": true})
	check(int(m.hp) == 80 and eng.can_react(m), "PHB 78: nothing against a ranged spell attack")
	m.hp = 100
	m.turn.reaction = true
	eng.add_effect(m, {"name": "Stunned", "cond": "stunned", "rounds": 9, "tick_cid": "none"})
	eng.apply_damage(m, shot.duplicate(true), g, opts)
	check(int(m.hp) == 80, "PHB 190: no reaction while stunned")
	# Order: the reduction comes first, then resistance halves what is left.
	board()
	m = pc("monk", Vector2i(5, 5))
	g = dummy(Vector2i(10, 5))
	PF.fight(eng, g)
	m.max_hp = 100
	m.hp = 100
	m.resist = ["piercing"]
	m.toggles.auto_fix = {"deflect_return": "never"}
	PF.all_dice(4)
	eng.apply_damage(m, shot.duplicate(true), g, opts)
	check(100 - int(m.hp) == (20 - red) / 2, "PHB 197: reduced first, halved by resistance after ((20 - %d) / 2 = %d)" % [red, (20 - red) / 2])
	board()
	m = pc("monk", Vector2i(5, 5))
	g = dummy(Vector2i(10, 5))
	PF.fight(eng, g)
	m.max_hp = 100
	m.hp = 100
	m.vulnerable = ["piercing"]
	m.toggles.auto_fix = {"deflect_return": "never"}
	PF.all_dice(4)
	eng.apply_damage(m, shot.duplicate(true), g, opts)
	check(100 - int(m.hp) == (20 - red) * 2, "PHB 197: reduced first, doubled by vulnerability after")
	# Two damage types on one hit: the reduction is shared out, never below 0.
	board()
	m = pc("monk", Vector2i(5, 5))
	g = dummy(Vector2i(10, 5))
	PF.fight(eng, g)
	m.max_hp = 100
	m.hp = 100
	m.toggles.auto_fix = {"deflect_return": "never"}
	PF.all_dice(4)
	eng.apply_damage(m, [{"amount": 6, "type": "piercing"}, {"amount": 10, "type": "fire"}], g, opts)
	check(100 - int(m.hp) == 16 - red, "PHB 78: the whole attack's damage is reduced once, across its damage types")
	PF.real_dice()

func _throw_back() -> void:
	print("== Deflect Missiles: throwing it back (PHB 78)")
	var setup := func(mode: Variant) -> Array:
		board()
		var m := pc("monk", Vector2i(5, 5))
		var g := dummy(Vector2i(9, 5), "goblin")
		PF.fight(eng, g)
		m.ac = 5
		m.toggles.auto_fix = {"deflect_return": mode}
		var bow := {}
		for x in eng.attacks_of(g):
			if not x.get("melee", true):
				bow = x.duplicate(true)
		return [m, g, bow]
	var r: Array = setup.call(true)
	var m: Dictionary = r[0]
	var g: Dictionary = r[1]
	var bow: Dictionary = r[2]
	check(not bow.is_empty(), "the goblin has a shortbow")
	var hp0: int = int(m.hp)
	PF.clear_log(eng)
	var lost: int = swing(g, m, bow, 15, 15, 3)
	check(lost == 0 and int(m.hp) == hp0, "PHB 78: 1d6 + 2 (5) less 1d10 + DEX + 3 comes to 0")
	check(ki(m) == 2, "PHB 78: throwing the arrow back costs 1 ki")
	var back: int = 3 + int(m.mods.dex)
	check(500 - int(g.hp) == back, "PHB 78: it comes back as a monk weapon: martial die or better, + DEX (%d)" % back)
	check(not eng.can_react(m), "PHB 78: catching and throwing are one reaction")
	check("throws" in PF.log_text(eng).to_lower(), "the log says it was thrown back")
	# Proficiency counts on the attack.
	r = setup.call(true)
	m = r[0]
	g = r[1]
	bow = r[2]
	g.ac = 8 + int(m.mods.dex) + int(m.prof)
	PF.all_dice(3)
	PF.d20([15, 8], 8)
	eng._attack_with(g, m, bow)
	check(int(g.hp) < 500, "PHB 78: made with proficiency: an 8 + DEX + PB hits AC %d" % int(g.ac))
	r = setup.call(true)
	m = r[0]
	g = r[1]
	bow = r[2]
	g.ac = 8 + int(m.mods.dex) + int(m.prof)
	PF.all_dice(3)
	PF.d20([15, 7], 7)
	eng._attack_with(g, m, bow)
	check(int(g.hp) == 500, "PHB 78: and a 7 misses it")
	check(ki(m) == 2, "PHB 78: the ki is spent on a miss too")
	# No ki, no throw.
	r = setup.call(true)
	m = r[0]
	g = r[1]
	bow = r[2]
	m.resources.ki.cur = 0
	swing(g, m, bow, 15, 15, 3)
	check(int(g.hp) == 500, "PHB 78: caught with 0 ki, nothing is thrown")
	# Declined.
	r = setup.call("never")
	m = r[0]
	g = r[1]
	bow = r[2]
	swing(g, m, bow, 15, 15, 3)
	check(int(g.hp) == 500 and ki(m) == 3, "PHB 78: the monk may keep the ki and not throw")
	# Not reduced to 0: nothing to catch.
	r = setup.call(true)
	m = r[0]
	g = r[1]
	bow = r[2]
	m.max_hp = 100
	m.hp = 100
	PF.all_dice(1)
	eng.apply_damage(m, [{"amount": 30, "type": "piercing"}], g, {"attack": true, "ranged_weapon": true, "atk": bow})
	eng.deflect_return(m, g, bow)
	check(int(g.hp) == 500 and ki(m) == 3, "PHB 78: damage left over means it wasn't caught")
	# Out of the throw's long range.
	r = setup.call(true)
	m = r[0]
	g = r[1]
	bow = r[2]
	g.pos = Vector2i(20, 5)
	swing(g, m, bow, 15, 15, 3)
	check(int(g.hp) == 500 and ki(m) == 3, "PHB 78: the throw reaches 60 ft at most, so from 75 ft it isn't offered")
	# A boulder is too big to catch.
	r = setup.call(true)
	m = r[0]
	g = r[1]
	bow = r[2]
	bow.name = "Rock"
	swing(g, m, bow, 15, 15, 3)
	check(int(g.hp) == 500 and ki(m) == 3, "PHB 78: a rock is too big to hold in one hand")

func _open_hand() -> void:
	print("== Open Hand Technique (PHB 79)")
	board()
	var m := pc("monk", Vector2i(5, 5))
	var t := dummy(Vector2i(6, 5))
	PF.fight(eng, m)
	var a := action(m, "flurry_of_blows")
	for key in ["choices", "choices2"]:
		var ids: Array = a.get(key, []).map(func(x): return str(x[0]))
		check("prone" in ids and "push" in ids and "no_reactions" in ids, "PHB 79: each Flurry strike offers prone, push and no reactions (%s)" % key)
	check(int(m.vals.ki_dc) == 8 + int(m.prof) + int(m.mods.wis), "PHB 78: ki save DC = 8 + PB + WIS")
	var dc: int = int(m.vals.ki_dc)
	t.save_bonus.dex = 0
	t.save_bonus.str = 0
	flurry(m, t, {"strike1": "prone", "strike2": "none"}, dc)
	check(not eng.has_cond(t, "prone"), "PHB 79: a DEX save equal to the DC keeps its feet")
	PF.give_turn(eng, m)
	flurry(m, t, {"strike1": "prone", "strike2": "none"}, dc - 1)
	check(eng.has_cond(t, "prone"), "PHB 79: a DEX save one short is knocked prone")
	board()
	m = pc("monk", Vector2i(5, 5))
	t = dummy(Vector2i(6, 5))
	PF.fight(eng, m)
	t.save_bonus.str = 0
	flurry(m, t, {"strike1": "push", "strike2": "none"}, 2)
	check(eng.dist(m, t) == 20, "PHB 79: a failed STR save is pushed 15 ft (now %d ft away)" % eng.dist(m, t))
	check(not eng.has_cond(t, "prone"), "PHB 79: a push doesn't also trip")
	board()
	m = pc("monk", Vector2i(5, 5))
	t = dummy(Vector2i(6, 5))
	PF.fight(eng, m)
	t.save_bonus.str = 0
	flurry(m, t, {"strike1": "push", "strike2": "none"}, dc)
	check(eng.dist(m, t) == 5, "PHB 79: a passed STR save isn't pushed")
	board()
	m = pc("monk", Vector2i(5, 5))
	t = dummy(Vector2i(6, 5))
	PF.fight(eng, m)
	t.turn.reaction = true
	PF.clear_log(eng)
	flurry(m, t, {"strike1": "no_reactions", "strike2": "none"}, 20)
	check(not eng.can_react(t), "PHB 79: it can't take reactions")
	check(not "save" in PF.log_text(eng).to_lower(), "PHB 79: with no saving throw")
	eng.end_turn()
	check(not eng.can_react(t), "PHB 79: still none after the monk's turn ends")
	PF.give_turn(eng, t)
	eng.end_turn()
	check(not eng.can_react(t), "PHB 79: still none through its own turn")
	PF.give_turn(eng, m)
	eng.end_turn()
	check(eng.can_react(t), "PHB 79: reactions come back at the end of the monk's next turn")
	board()
	m = pc("monk", Vector2i(5, 5))
	t = dummy(Vector2i(6, 5))
	PF.fight(eng, m)
	t.save_bonus.str = 0
	t.save_bonus.dex = 0
	flurry(m, t, {"strike1": "none", "strike2": "none"}, 2)
	check(not eng.has_cond(t, "prone") and eng.dist(m, t) == 5 and not eng.mod_any(t, "no_reactions"), "PHB 79: the monk \"can\": no effect is a choice")
	board()
	m = pc("monk", Vector2i(5, 5))
	t = dummy(Vector2i(6, 5))
	PF.fight(eng, m)
	t.save_bonus.dex = 0
	m.turn.monk_attack = true
	PF.all_dice(1)
	PF.d20([15], 2)
	eng.execute(m.id, "martial_arts", {"targets": [t.id]})
	PF.real_dice()
	check(int(t.hp) < 500 and not eng.has_cond(t, "prone"), "PHB 79: only Flurry hits carry it, not the Martial Arts strike")

# ---------------------------------------------------------------- the paladin

func _style(style: String, weapons: Array, shield: bool, armor := "chain_mail", level := 3) -> Dictionary:
	board()
	return pc("paladin", Vector2i(5, 5), level, {"paladin": {"fighting_styles": [style] if style != "" else [],
		"equipment": {"armor": armor, "shield": shield, "weapons": weapons, "weapon_bonus": 0, "armor_bonus": 0}}})

func _fighting_styles() -> void:
	print("== Fighting Style (PHB 84)")
	var p := _style("dueling", ["longsword"], true)
	var t := dummy(Vector2i(6, 5))
	PF.fight(eng, p)
	var str_mod: int = int(p.mods.str)
	check(swing(p, t, atk_of(p, "longsword")) == 3 + str_mod + 2, "PHB 84: Dueling: 1d8 (3) + STR + 2")
	p = _style("dueling", ["greatsword"], false)
	t = dummy(Vector2i(6, 5))
	PF.fight(eng, p)
	check(swing(p, t, atk_of(p, "greatsword")) == 6 + str_mod, "PHB 84: no Dueling with a two-handed weapon")
	p = _style("dueling", ["shortsword", "scimitar"], false)
	t = dummy(Vector2i(6, 5))
	PF.fight(eng, p)
	check(swing(p, t, atk_of(p, "shortsword")) == 3 + int(p.mods[str(atk_of(p, "shortsword").ability)]), "PHB 84: no Dueling with a weapon in each hand")
	var ac_no: int = int(eng.eff_ac(_style("", ["longsword"], true)))
	check(int(eng.eff_ac(_style("defense", ["longsword"], true))) == ac_no + 1, "PHB 84: Defense: +1 AC in armor")
	var bare: int = int(eng.eff_ac(_style("", ["longsword"], true, "")))
	check(int(eng.eff_ac(_style("defense", ["longsword"], true, ""))) == bare, "PHB 84: Defense: nothing out of armor")
	p = _style("great_weapon_fighting", ["greatsword"], false)
	t = dummy(Vector2i(6, 5))
	PF.fight(eng, p)
	PF.all_dice(5)
	Dice.rig(6, [2, 6, 1, 4])
	PF.d20([15], 2)
	var before: int = int(t.hp)
	eng._attack_with(p, t, atk_of(p, "greatsword"))
	PF.real_dice()
	check(before - int(t.hp) == 10 + str_mod, "PHB 84: Great Weapon Fighting rerolls a 2 and a 1 (to 6 and 4)")
	p = _style("great_weapon_fighting", ["greatsword"], false)
	t = dummy(Vector2i(6, 5))
	PF.fight(eng, p)
	PF.all_dice(5)
	Dice.rig(6, [1, 2, 3])
	PF.d20([15], 2)
	before = int(t.hp)
	eng._attack_with(p, t, atk_of(p, "greatsword"))
	PF.real_dice()
	check(before - int(t.hp) == 5 + str_mod, "PHB 84: the reroll must be kept, even another 2; a 3 is not rerolled")
	p = _style("great_weapon_fighting", ["longsword"], true)
	t = dummy(Vector2i(6, 5))
	PF.fight(eng, p)
	PF.all_dice(5)
	Dice.rig(8, [1])
	PF.d20([15], 2)
	before = int(t.hp)
	eng._attack_with(p, t, atk_of(p, "longsword"))
	PF.real_dice()
	check(before - int(t.hp) == 1 + str_mod, "PHB 84: no rerolls with a longsword held in one hand")
	p = _style("great_weapon_fighting", ["longsword"], false)
	t = dummy(Vector2i(6, 5))
	PF.fight(eng, p)
	PF.all_dice(5)
	Dice.rig(10, [1, 7])
	PF.d20([15], 2)
	before = int(t.hp)
	eng._attack_with(p, t, atk_of(p, "longsword"))
	PF.real_dice()
	check(before - int(t.hp) == 7 + str_mod, "PHB 84: a versatile weapon in two hands gets them")

func _protection() -> void:
	print("== Fighting Style: Protection (PHB 84)")
	var setup := func(shield: bool) -> Array:
		var p := _style("protection", ["longsword"], shield)
		var friend := pc("rogue", Vector2i(5, 6))
		var o := dummy(Vector2i(6, 6))
		PF.fight(eng, o)
		p.turn.reaction = true
		return [p, friend, o]
	var axe := {"name": "Axe", "melee": true, "to_hit": 5, "damage": [{"dice": "1d4", "type": "slashing"}], "reach": 5}
	var r: Array = setup.call(true)
	PF.d20([18, 2], 10)
	var res: Dictionary = eng.roll_attack(r[2], r[1], axe, {"melee": true})
	check(int(res.get("adv", 0)) == -1 and int(res.get("nat", 0)) == 2, "PHB 84: an attack on an ally within 5 ft has disadvantage")
	check(not eng.can_react(r[0]), "PHB 84: it takes the paladin's reaction")
	r = setup.call(true)
	PF.d20([18, 2], 10)
	res = eng.roll_attack(r[2], r[0], axe, {"melee": true})
	check(int(res.get("adv", 0)) == 0 and eng.can_react(r[0]), "PHB 84: not for an attack on the paladin")
	r = setup.call(false)
	PF.d20([18, 2], 10)
	res = eng.roll_attack(r[2], r[1], axe, {"melee": true})
	check(int(res.get("adv", 0)) == 0, "PHB 84: not without a shield")
	r = setup.call(true)
	r[1].pos = Vector2i(5, 7)
	r[2].pos = Vector2i(6, 7)
	PF.d20([18, 2], 10)
	res = eng.roll_attack(r[2], r[1], axe, {"melee": true})
	check(int(res.get("adv", 0)) == 0, "PHB 84: not for an ally 10 ft away")
	r = setup.call(true)
	eng.add_effect(r[2], {"name": "Invisible", "cond": "invisible", "rounds": 9, "tick_cid": "none"})
	eng.roll_attack(r[2], r[1], axe, {"melee": true})
	check(eng.can_react(r[0]), "PHB 84: not against an attacker the paladin can't see")
	PF.real_dice()

## Damage from one longsword hit with a smite armed at `slot` (every die a 3; the d20 is `d`).
func _smite(slot: int, type := "humanoid", d := 15) -> Array:
	board()
	var p := pc("paladin", Vector2i(5, 5), 17)
	var t := dummy(Vector2i(6, 5))
	t.type = type
	t.resist = []
	t.immune = []
	t.vulnerable = []
	PF.fight(eng, p)
	p.features.erase("improved_divine_smite")
	var free: int = eng.slots_free(p, slot)
	p.toggles.smite = slot
	var lost: int = swing(p, t, atk_of(p, "longsword"), d)
	return [lost, free - eng.slots_free(p, slot), int(p.mods.str) + 2]

func _smite_dice() -> void:
	print("== Divine Smite: dice (PHB 85)")
	var expect := {1: 2, 2: 3, 3: 4, 4: 5}
	for slot in expect:
		var r := _smite(slot)
		var n: int = expect[slot]
		check(r[0] == 3 + r[2] + 3 * n, "PHB 85: a level %d slot adds %dd8" % [slot, n])
		check(r[1] == 1, "PHB 85: and the level %d slot is spent" % slot)
	board()
	var p := pc("paladin", Vector2i(5, 5), 20)
	var t := dummy(Vector2i(6, 5))
	PF.fight(eng, p)
	p.features.erase("improved_divine_smite")
	p.slots_max = [4, 3, 3, 3, 2, 1, 0, 0, 0] if p.get("slots_max", null) is Array else p.get("slots_max")
	p.toggles.smite = 5
	var lost: int = swing(p, t, atk_of(p, "longsword"))
	check(lost == 3 + int(p.mods.str) + 2 + 15, "PHB 85: a level 5 slot stops at 5d8")
	var u := _smite(1, "undead")
	check(u[0] == 3 + u[2] + 9, "PHB 85: +1d8 against undead")
	var f := _smite(1, "fiend")
	check(f[0] == 3 + f[2] + 9, "PHB 85: +1d8 against a fiend")
	var u4 := _smite(4, "undead")
	check(u4[0] == 3 + u4[2] + 18, "PHB 85: 5d8 + 1d8: the undead die goes past the cap")
	var c := _smite(1, "humanoid", 20)
	check(c[0] == 6 + c[2] + 12, "PHB 85, 196: a critical doubles the smite dice (4d8) and the weapon die")
	var cu := _smite(1, "undead", 20)
	check(cu[0] == 6 + cu[2] + 18, "PHB 85, 196: a critical on undead: 6d8")

func _smite_limits() -> void:
	print("== Divine Smite: when (PHB 85)")
	board()
	var p := pc("paladin", Vector2i(5, 5))
	var t := dummy(Vector2i(6, 5))
	PF.fight(eng, p)
	check(eng.slots_free(p, 1) == 3, "PHB 84: three 1st-level slots at paladin 3")
	p.toggles.smite = 1
	swing(p, t, atk_of(p, "longsword"), 1)
	check(eng.slots_free(p, 1) == 3, "PHB 85: a miss spends no slot")
	t.pos = Vector2i(9, 5)
	p.toggles.smite = 1
	var jav := atk_of(p, "javelin", true)
	check(not jav.is_empty(), "the paladin can throw a javelin")
	check(swing(p, t, jav) > 0 and eng.slots_free(p, 1) == 3, "PHB 85: no smite on a ranged weapon hit")
	t.pos = Vector2i(6, 5)
	p.toggles.smite = 1
	var fist: Dictionary = eng._unarmed(p)
	check(swing(p, t, fist) > 0 and eng.slots_free(p, 1) == 3, "PHB 85: no smite on an unarmed strike (it needs a weapon)")
	check(not eng.hit_choices(p, fist).has("smite"), "PHB 85: and none is offered after one")
	p.toggles.smite = 0
	check(eng.hit_choices(p, atk_of(p, "longsword")).has("smite"), "PHB 85: offered after a melee weapon hit")
	check(not eng.hit_choices(p, jav).has("smite"), "PHB 85: not offered after a ranged weapon hit")
	check(not eng.hit_choices(p, {"melee": true, "spell_attack": true}).has("smite"), "PHB 85: not offered after a melee spell attack")
	board()
	var p1 := pc("paladin", Vector2i(5, 5), 1)
	check(not eng.hit_choices(p1, atk_of(p1, "longsword")).has("smite"), "PHB 85: no smite at level 1")
	board()
	var p11 := pc("paladin", Vector2i(5, 5), 11)
	var t11 := dummy(Vector2i(6, 5))
	PF.fight(eng, p11)
	check(swing(p11, t11, eng._unarmed(p11)) == 1 + int(p11.mods.str), "PHB 85: Improved Divine Smite needs a melee weapon too")

func _smite_after_the_hit() -> void:
	print("== Divine Smite: decided after the hit (PHB 85)")
	for take in [true, false]:
		board()
		var p := pc("paladin", Vector2i(5, 5))
		var t := dummy(Vector2i(6, 5))
		PF.fight(eng, p)
		eng.interactive = true
		var aid := ""
		for a in eng.get_actions(p):
			if str(a.get("kind", "")) == "weapon" and str(a.get("atk", {}).get("weapon", "")) == "longsword":
				aid = str(a.id)
				break
		PF.all_dice(3)
		PF.d20([20], 2)
		check(eng.execute(p.id, aid, {"targets": [t.id]}), "the paladin swings")
		var held: Dictionary = eng.s.get("pending_hit", {})
		check(not held.is_empty() and int(t.hp) == 500, "PHB 85: the hit waits for the player, no damage yet")
		check(bool(held.get("res", {}).get("crit", false)), "PHB 85: the player already knows it is a critical")
		check(eng.slots_free(p, 1) == 3, "PHB 85: no slot is spent yet")
		eng.resolve_hit(p.id, {"smite": 1} if take else {})
		var weapon: int = 6 + int(p.mods.str) + 2
		if take:
			check(500 - int(t.hp) == weapon + 12, "PHB 85: smiting now adds 4d8 to the critical")
			check(eng.slots_free(p, 1) == 2, "PHB 85: and spends the slot")
		else:
			check(500 - int(t.hp) == weapon, "PHB 85: declining deals the weapon damage alone")
			check(eng.slots_free(p, 1) == 3, "PHB 85: and keeps the slot")
		PF.real_dice()

func _divine_health() -> void:
	print("== Divine Health (PHB 85)")
	board()
	var p2 := pc("paladin", Vector2i(5, 5), 2)
	var p3 := pc("paladin", Vector2i(7, 5), 3)
	var sick := {"name": "Sewer Plague", "disease": true, "rounds": 99, "tick_cid": "none"}
	check(not eng.add_effect(p2, sick.duplicate()).is_empty(), "PHB 85: a level 2 paladin can catch a disease")
	check(eng.add_effect(p3, sick.duplicate()).is_empty(), "PHB 85: a level 3 paladin is immune to disease")
	check(not eng.add_effect(p3, {"name": "Poisoned", "cond": "poisoned", "rounds": 9, "tick_cid": "none"}).is_empty(), "PHB 85: it is no protection against poison")

func _sacred_weapon() -> void:
	print("== Channel Divinity: Sacred Weapon (PHB 86)")
	board()
	var p := pc("paladin", Vector2i(5, 5))
	var t := dummy(Vector2i(6, 5))
	PF.fight(eng, p)
	check(action(pc("paladin", Vector2i(2, 12), 2), "sacred_weapon").is_empty(), "PHB 85: no Channel Divinity at level 2")
	check(eng.res_left(p, "channel_divinity") == 1, "PHB 85: one use at level 3")
	var sword := atk_of(p, "longsword")
	var cha: int = int(p.mods.cha)
	t.ac = 12 + int(sword.to_hit) + cha
	check(swing(p, t, sword, 12) == 0, "without it, a 12 misses AC %d" % int(t.ac))
	check(eng.execute(p.id, "sacred_weapon", {}), "it goes off")
	check(int(p.turn.action) == 0, "PHB 86: it takes the action")
	check(eng.res_left(p, "channel_divinity") == 0, "PHB 86: it uses Channel Divinity")
	check(swing(p, t, sword, 12) > 0, "PHB 86: + CHA to the attack roll: the 12 now hits")
	check(swing(p, t, sword, 11) == 0, "PHB 86: exactly + CHA: an 11 still misses")
	t.ac = 12 + int(eng._unarmed(p).to_hit) + cha
	check(swing(p, t, eng._unarmed(p), 12) == 0, "PHB 86: nothing for an unarmed strike")
	var e := {}
	for x in p.effects:
		if x.get("tag", "") == "sacred_weapon":
			e = x
	check(int(e.get("rounds", 0)) == 10, "PHB 86: it lasts 1 minute")
	check(int(e.get("light_bright", 0)) == 20 and int(e.get("light_ft", 0)) == 40, "PHB 86: bright light 20 ft, dim 20 ft more")
	t.ac = 10
	t.mundane_resist = true
	check(swing(p, t, sword) == 3 + int(p.mods.str) + 2, "PHB 86: the weapon counts as magical")
	p.hp = 5
	eng.apply_damage(p, [{"amount": 5, "type": "fire"}], t)
	check(not eng.has_tag(p, "sacred_weapon"), "PHB 86: it ends when the paladin falls unconscious")
	board()
	var weak := pc("paladin", Vector2i(5, 5))
	var t2 := dummy(Vector2i(6, 5))
	PF.fight(eng, weak)
	weak.mods.cha = -1
	check(eng.execute(weak.id, "sacred_weapon", {}), "a CHA 8 paladin uses it")
	var sw2 := atk_of(weak, "longsword")
	t2.ac = 12 + int(sw2.to_hit) + 1
	check(swing(weak, t2, sw2, 12) > 0, "PHB 86: the bonus is at least +1")

func _turn_the_unholy() -> void:
	print("== Channel Divinity: Turn the Unholy (PHB 86)")
	board()
	var p := pc("paladin", Vector2i(2, 5))
	var z := dummy(Vector2i(8, 5), "zombie")
	var far := dummy(Vector2i(9, 8), "zombie")
	far.pos = Vector2i(9, 8)
	var sk := dummy(Vector2i(6, 7), "skeleton")
	var orc := dummy(Vector2i(4, 3))
	var imp := dummy(Vector2i(5, 9), "imp")
	PF.fight(eng, p)
	for o in [z, far, sk, orc, imp]:
		o.save_bonus.wis = 0
		o.tags.erase("magic_resistance")
	far.pos = Vector2i(9, 5)
	var dc: int = int(p.vals.cd_dc_cha)
	check(dc == 8 + int(p.prof) + int(p.mods.cha), "PHB 205: the save DC is 8 + PB + CHA")
	PF.d20([], dc - 1)
	check(eng.execute(p.id, "turn_the_unholy", {}), "it goes off")
	PF.real_dice()
	check(int(p.turn.action) == 0 and eng.res_left(p, "channel_divinity") == 0, "PHB 86: an action and the Channel Divinity use")
	check(eng.has_tag(z, "turned") and eng.has_tag(sk, "turned"), "PHB 86: undead within 30 ft that fail are turned")
	check(eng.has_tag(imp, "turned"), "PHB 86: so is a fiend")
	check(not eng.has_tag(orc, "turned"), "PHB 86: not a humanoid")
	check(not eng.has_tag(far, "turned"), "PHB 86: not an undead 35 ft away")
	check(not eng.can_react(z), "PHB 86: a turned creature can't take reactions")
	var rounds := 0
	for x in z.effects:
		if x.get("tag", "") == "turned":
			rounds = int(x.rounds)
	check(rounds == 10, "PHB 86: turned for 1 minute")
	eng.apply_damage(sk, [{"amount": 1, "type": "bludgeoning"}], p)
	check(not eng.has_tag(sk, "turned"), "PHB 86: or until it takes damage")
	board()
	p = pc("paladin", Vector2i(2, 5))
	z = dummy(Vector2i(6, 5), "skeleton")
	PF.fight(eng, p)
	z.save_bonus.wis = 0
	PF.d20([], int(p.vals.cd_dc_cha))
	eng.execute(p.id, "turn_the_unholy", {})
	PF.real_dice()
	check(not eng.has_tag(z, "turned"), "PHB 86: a save equal to the DC resists it")
