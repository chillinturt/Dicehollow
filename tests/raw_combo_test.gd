extends Node
## Combat RAW test plan, chat 8: the party's features and spells used together. 2014 PHB; XGtE for Master of Tactics.
## Uses tests/helpers/party_fixture.gd and fixed dice.
## Run: Godot --headless --path . res://tests/raw_combo_test.tscn   (exit code 1 on failure)
##
## Invoke Duplicity gives advantage to the cleric's own attacks only, so it turns on Sneak Attack for a cleric with
## rogue levels and never for the party's rogue.
##
## Known simplifications, not asserted here:
## - Help is for the first attack of any ally, not one named ally.
## - Compelled Duel only checks movement on foot (the move action): a teleport away from the paladin isn't asked for a save.
## - A readied spell can only be a harmful one (the Ready menu doesn't offer Healing Word or Bless).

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
	_help_sneak()
	_help_and_disadvantage()
	_duplicity_sneak()
	_no_flanking()
	_bless_attacks()
	_same_spell_ac()
	_bless_saves()
	_guidance_stacks()
	_sanctuary_breaks()
	_sanctuary_holds()
	_duel_movement()
	_duel_with_the_party()
	_healing_word_up()
	_healing_word_limits()
	_smite_paralysed()
	_smite_sleeping()
	_ready_holds()
	_ready_breaks()
	PF.real_dice()
	print("raw_combo_test: %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ---------------------------------------------------------------- helpers

func board(w := 24, h := 16) -> void:
	PF.real_dice()
	eng = PF.engine(w, h)

func pc(role: String, at: Vector2i, level := 3, opts := {}) -> Dictionary:
	return PF.add_pc(eng, PF.sheet(role, level, opts), at)

## A humanoid that soaks up anything and makes its saves on a bare d20.
func dummy(at: Vector2i, mid := "orc", team := "enemy") -> Dictionary:
	var m := PF.add_mon(eng, mid, at, team)
	m.max_hp = 500
	m.hp = 500
	m.ac = 10
	m.save_bonus = {"str": 0, "dex": 0, "con": 0, "int": 0, "wis": 0, "cha": 0}
	m.tags.erase("magic_resistance")
	return m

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

## One attack with `weapon`, every damage die a 1 and the d20 at `d`. Returns the hit points `t` lost.
func swing(c: Dictionary, t: Dictionary, weapon: String, d := 15) -> int:
	PF.all_dice(1)
	PF.d20([], d)
	var before: int = int(t.hp)
	eng._attack_with(c, t, atk_of(c, weapon))
	PF.real_dice()
	return before - int(t.hp)

## One rapier hit by `c`, on a fresh turn serial so "once per turn" is free: did Sneak Attack go off?
func sneaks(c: Dictionary, t: Dictionary, weapon := "rapier") -> bool:
	c.once_turn = {}
	PF.clear_log(eng)
	swing(c, t, weapon)
	return PF.log_text(eng).contains("Sneak Attack")

func help(helper: Dictionary, t: Dictionary) -> bool:
	return eng.execute(helper.id, "b_help", {"targets": [t.id]})

# ---------------------------------------------------------------- Help + Sneak Attack

func _help_sneak() -> void:
	print("== Master of Tactics turns on an ally's Sneak Attack (XGtE 46, PHB 96, 192)")
	board()
	var mm := pc("rogue", Vector2i(2, 5))
	var th := pc("rogue", Vector2i(7, 6), 3, {"rogue_sub": "thief"})
	var t := dummy(Vector2i(8, 5))
	PF.fight(eng, mm)
	PF.give_turn(eng, th)
	check(eng.dist(mm, t) == 30, "fixture: the Mastermind is 30 ft from the orc")
	mm.pos = Vector2i(2, 5)
	th.pos = Vector2i(9, 5)
	check(not sneaks(th, t), "PHB 96: no advantage and no ally within 5 ft of the orc: no Sneak Attack")
	PF.give_turn(eng, mm)
	check(help(mm, t), "XGtE 46: the Mastermind Helps from 30 ft as a bonus action")
	PF.give_turn(eng, th)
	check(eng.attack_advantage(th, t, true, atk_of(th, "rapier")) == 1, "PHB 192: the ally's attack has advantage")
	check(sneaks(th, t), "PHB 96: the advantage alone turns on Sneak Attack")
	check(not sneaks(th, t), "PHB 192: Help is for the first attack only: the next one has no advantage and no Sneak Attack")
	# The same with a bow, far from everyone.
	board()
	mm = pc("rogue", Vector2i(2, 5))
	th = pc("rogue", Vector2i(2, 12), 3, {"rogue_sub": "thief"})
	t = dummy(Vector2i(8, 5))
	PF.fight(eng, mm)
	help(mm, t)
	PF.give_turn(eng, th)
	check(sneaks(th, t, "shortbow"), "PHB 96: a Help turns on Sneak Attack with a ranged weapon too")
	# The Mastermind gets nothing from its own Help.
	board()
	mm = pc("rogue", Vector2i(2, 5))
	t = dummy(Vector2i(8, 5))
	PF.fight(eng, mm)
	help(mm, t)
	check(not sneaks(mm, t, "shortbow"), "PHB 192: the Mastermind can't Help itself into a Sneak Attack")
	# Too far.
	board()
	mm = pc("rogue", Vector2i(2, 5))
	th = pc("rogue", Vector2i(2, 12), 3, {"rogue_sub": "thief"})
	t = dummy(Vector2i(9, 5))
	PF.fight(eng, mm)
	check(not help(mm, t) and int(mm.turn.bonus) == 1, "XGtE 46: not on a creature 35 ft away, and nothing is spent")
	PF.give_turn(eng, th)
	check(not sneaks(th, t, "shortbow"), "so the ally's shot has no Sneak Attack")
	# Once per turn: again on a later turn.
	board()
	mm = pc("rogue", Vector2i(2, 5))
	th = pc("rogue", Vector2i(2, 12), 3, {"rogue_sub": "thief"})
	t = dummy(Vector2i(8, 5))
	PF.fight(eng, mm)
	help(mm, t)
	PF.give_turn(eng, th)
	PF.clear_log(eng)
	swing(th, t, "shortbow")
	check(PF.log_text(eng).contains("Sneak Attack"), "PHB 96: Sneak Attack on this turn")
	PF.give_turn(eng, mm)
	help(mm, t)
	PF.clear_log(eng)
	swing(th, t, "shortbow")
	check(PF.log_text(eng).contains("Sneak Attack"), "PHB 96: and again with a new Help on another creature's turn (once per turn, not per round)")

func _help_and_disadvantage() -> void:
	print("== Help against disadvantage (PHB 96, 173)")
	board()
	var mm := pc("rogue", Vector2i(2, 5))
	var th := pc("rogue", Vector2i(2, 12), 3, {"rogue_sub": "thief"})
	var t := dummy(Vector2i(8, 5))
	PF.fight(eng, mm)
	help(mm, t)
	PF.give_turn(eng, th)
	cond(th, "poisoned", t)
	check(eng.attack_advantage(th, t, false, atk_of(th, "shortbow")) == 0, "PHB 173: Help and poisoned cancel out")
	check(not sneaks(th, t, "shortbow"), "PHB 96: cancelled advantage and no ally beside the orc: no Sneak Attack")
	board()
	mm = pc("rogue", Vector2i(2, 5))
	th = pc("rogue", Vector2i(2, 12), 3, {"rogue_sub": "thief"})
	t = dummy(Vector2i(8, 5))
	pc("paladin", Vector2i(9, 5))
	PF.fight(eng, mm)
	help(mm, t)
	PF.give_turn(eng, th)
	cond(th, "poisoned", t)
	check(sneaks(th, t, "shortbow"), "PHB 96: cancelled to a straight roll with the paladin beside the orc: Sneak Attack")
	check(not sneaks(th, t, "shortbow"), "PHB 96: with the Help used up, the poison is plain disadvantage: no Sneak Attack, ally or not")

# ---------------------------------------------------------------- Invoke Duplicity + Sneak Attack

func _duplicity_sneak() -> void:
	print("== Invoke Duplicity turns on Sneak Attack, for the cleric only (PHB 63, 96)")
	board()
	var multi := pc("cleric", Vector2i(5, 5), 2, {"cleric": {
		"classes": [{"id": "cleric", "level": 2, "subclass": "trickery"}, {"id": "rogue", "level": 1, "subclass": ""}],
		"equipment": {"armor": "leather", "shield": false, "weapons": ["rapier"], "weapon_bonus": 0, "armor_bonus": 0}}})
	var t := dummy(Vector2i(6, 5))
	PF.fight(eng, multi)
	check(int(multi.vals.get("sneak_dice", 0)) == 1, "fixture: a Trickery cleric 2 / rogue 1 has 1d6 Sneak Attack")
	check(not sneaks(multi, t), "PHB 96: alone with the orc, no Sneak Attack")
	check(eng.execute(multi.id, "invoke_duplicity", {"cell": Vector2i(7, 5)}), "PHB 63: the illusion goes up 5 ft from the orc")
	check(eng.attack_advantage(multi, t, true, atk_of(multi, "rapier")) == 1, "PHB 63: both within 5 ft of the orc: advantage")
	check(sneaks(multi, t), "PHB 63, 96: that advantage turns on Sneak Attack")
	board()
	var cle := pc("cleric", Vector2i(5, 5))
	var rog := pc("rogue", Vector2i(2, 12))
	t = dummy(Vector2i(6, 5))
	PF.fight(eng, cle)
	eng.execute(cle.id, "invoke_duplicity", {"cell": Vector2i(7, 5)})
	cle.pos = Vector2i(5, 8)
	PF.give_turn(eng, rog)
	check(eng.attack_advantage(rog, t, false, atk_of(rog, "shortbow")) == 0, "PHB 63: the illusion gives the party's rogue no advantage")
	check(not sneaks(rog, t, "shortbow"), "PHB 63, 96: and an illusion is no ally: beside the orc it doesn't turn on Sneak Attack")
	cle.pos = Vector2i(5, 5)
	check(sneaks(rog, t, "shortbow"), "PHB 96: the cleric itself beside the orc does")

# ---------------------------------------------------------------- flanking

func _no_flanking() -> void:
	print("== No flanking (the PHB has none; DMG 251 is optional)")
	board()
	var pal := pc("paladin", Vector2i(5, 5))
	var mk := pc("monk", Vector2i(7, 5))
	var t := dummy(Vector2i(6, 5))
	PF.fight(eng, pal)
	var sw := atk_of(pal, "longsword")
	check(eng.attack_advantage(pal, t, true, sw) == 0, "PHB 195: two allies on opposite sides give the paladin no advantage")
	check(eng.attack_advantage(mk, t, true, atk_of(mk, "shortsword")) == 0, "nor the monk")
	t.ac = 40
	check(swing(pal, t, "longsword", 19) == 0, "and no bonus to the roll: a 19 misses AC 40")
	t.ac = int(sw.to_hit) + 10
	PF.all_dice(1)
	PF.d20([9, 19], 9)
	var hp0: int = int(t.hp)
	eng._attack_with(pal, t, sw)
	PF.real_dice()
	check(int(t.hp) == hp0, "one d20 is rolled: a 9 misses, and the 19 behind it is never used")
	t.ac = int(sw.to_hit) + 11
	check(swing(pal, t, "longsword", 10) == 0, "no +2 from the position: a 10 misses AC to-hit + 11")

# ---------------------------------------------------------------- Bless and Guidance

func _bless_attacks() -> void:
	print("== Bless on attack rolls, with other bonuses (PHB 219, 205)")
	board()
	var cle := pc("cleric", Vector2i(5, 8))
	var cle2 := pc("cleric", Vector2i(5, 10))
	var pal := pc("paladin", Vector2i(5, 5))
	var t := dummy(Vector2i(6, 5))
	PF.fight(eng, cle)
	var base: int = int(atk_of(pal, "longsword").to_hit)
	# With every die a 4, Bless adds 4. The d20 is a 10.
	var hits := func(ac: int) -> bool:
		t.ac = ac
		t.hp = 500
		PF.all_dice(4)
		PF.d20([], 10)
		eng._attack_with(pal, t, atk_of(pal, "longsword"))
		PF.real_dice()
		return int(t.hp) < 500
	PF.give_turn(eng, pal)
	check(hits.call(10 + base) and not hits.call(11 + base), "fixture: a 10 on the d20 reaches exactly 10 + the attack bonus")
	PF.give_turn(eng, cle)
	check(cast(cle, "bless", [pal]), "the cleric blesses the paladin")
	PF.give_turn(eng, pal)
	check(hits.call(14 + base), "PHB 219: Bless adds 1d4 (a 4) on top of the proficiency and Strength")
	check(not hits.call(15 + base), "PHB 219: and no more than that")
	PF.give_turn(eng, cle2)
	check(cast(cle2, "bless", [pal]), "a second cleric blesses the same paladin")
	PF.give_turn(eng, pal)
	check(hits.call(14 + base) and not hits.call(15 + base), "PHB 205: the same spell cast twice doesn't combine: still one d4")
	eng.end_concentration(cle, true)
	eng.end_concentration(cle2, true)
	check(not hits.call(11 + base), "with both spells over, the d4 is gone")
	# Sacred Weapon (Devotion, the placeholder oath) is a different effect, so it adds up with Bless.
	PF.give_turn(eng, pal)
	var cha: int = maxi(1, int(pal.mods.cha))
	check(eng.execute(pal.id, "sacred_weapon", {}), "the paladin uses Sacred Weapon")
	check(hits.call(10 + base + cha) and not hits.call(11 + base + cha), "PHB 86: Sacred Weapon adds CHA to the attack")
	PF.give_turn(eng, cle)
	cle.slots_used = [0, 0, 0, 0, 0, 0, 0, 0, 0]
	cast(cle, "bless", [pal])
	PF.give_turn(eng, pal)
	check(hits.call(14 + base + cha), "PHB 205: Bless and Sacred Weapon stack: d20 + bonus + CHA + 1d4")
	check(not hits.call(15 + base + cha), "and nothing is counted twice")

func _same_spell_ac() -> void:
	print("== The same spell from two casters on AC (PHB 205)")
	board()
	var pal := pc("paladin", Vector2i(5, 5))
	var ac0: float = eng.mod_sum(pal, "ac")
	eng.add_effect(pal, {"name": "Shield of Faith", "spell": "shield_of_faith", "src": "a", "mods": {"ac": 2}})
	eng.add_effect(pal, {"name": "Shield of Faith", "spell": "shield_of_faith", "src": "b", "mods": {"ac": 2}})
	check(eng.mod_sum(pal, "ac") - ac0 == 2, "PHB 205: Shield of Faith from two casters is +2 AC, not +4")
	eng.add_effect(pal, {"name": "Haste", "spell": "haste", "src": "b", "mods": {"ac": 2}})
	check(eng.mod_sum(pal, "ac") - ac0 == 4, "PHB 205: a different spell stacks with it: +4")
	eng.remove_effects_where(pal, func(e): return str(e.get("src", "")) == "b" and str(e.get("spell", "")) == "shield_of_faith")
	check(eng.mod_sum(pal, "ac") - ac0 == 4, "PHB 205: when one casting ends, the other takes over")

func _bless_saves() -> void:
	print("== Bless on saving throws, with the save bonus (PHB 219)")
	board()
	var cle := pc("cleric", Vector2i(5, 8))
	var pal := pc("paladin", Vector2i(5, 5), 6)
	var mk := pc("monk", Vector2i(6, 5))
	var foe := dummy(Vector2i(20, 14))
	PF.fight(eng, cle)
	var saves := func(dc: int) -> bool:
		PF.all_dice(4)
		PF.d20([], 10)
		var ok: bool = eng.saving_throw(mk, "wis", dc, foe, {})
		PF.real_dice()
		return ok
	var aura: int = maxi(1, int(pal.mods.cha))
	var b: int = int(mk.save_bonus.wis)
	check(saves.call(10 + b + aura) and not saves.call(11 + b + aura), "PHB 85: beside a 6th-level paladin the monk's WIS save gets the Aura of Protection")
	cast(cle, "bless", [mk])
	check(saves.call(14 + b + aura), "PHB 205, 219: Bless stacks with the aura: d20 + save bonus + CHA + 1d4")
	check(not saves.call(15 + b + aura), "and nothing is counted twice")
	pal.pos = Vector2i(20, 2)
	check(saves.call(14 + b) and not saves.call(15 + b), "out of the aura, Bless alone is left")

func _guidance_stacks() -> void:
	print("== Guidance on ability checks, with other bonuses (PHB 248)")
	board()
	var cle := pc("cleric", Vector2i(5, 5))
	var cle2 := pc("cleric", Vector2i(7, 5))
	var rog := pc("rogue", Vector2i(6, 5))
	dummy(Vector2i(20, 14))
	PF.fight(eng, cle)
	var total := func(skill: String, faces: Array, o := {}) -> int:
		PF.all_dice(4)
		PF.d20(faces, 10)
		var opts := {"skill": skill}
		opts.merge(o, true)
		var r: Dictionary = eng.ability_check(rog, opts)
		PF.real_dice()
		return int(r.total)
	var base: int = total.call("stealth", [])
	check(base == 10 + eng.skill_bonus(rog, "stealth") and eng.skill_bonus(rog, "stealth") == int(rog.mods.dex) + 2 * int(rog.prof), "PHB 96: the rogue's Stealth is DEX + twice the proficiency bonus")
	check(cast(cle, "guidance", [rog]), "Guidance on the rogue")
	check(total.call("stealth", []) == base + 4, "PHB 248, 96: Guidance adds 1d4 on top of Expertise")
	check(total.call("stealth", []) == base, "PHB 248: and is used up by that one check")
	PF.give_turn(eng, cle)
	cast(cle, "guidance", [rog])
	PF.give_turn(eng, cle2)
	cast(cle2, "guidance", [rog])
	check(total.call("stealth", []) == base + 4, "PHB 205: Guidance from two clerics gives one d4 to a check")
	for e in rog.effects.duplicate():
		eng.remove_effect(rog, str(e.eid))
	PF.give_turn(eng, cle)
	cast(cle, "guidance", [rog])
	eng.add_effect(rog, {"name": "Bolstered", "src": cle2.id, "mods": {"check_dice": "1d4"}, "rounds": 10, "tick_cid": cle2.id})
	check(total.call("stealth", []) == base + 8, "PHB 205: Guidance stacks with a die from a different effect")
	for e in rog.effects.duplicate():
		eng.remove_effect(rog, str(e.eid))
	PF.give_turn(eng, cle)
	cast(cle, "guidance", [rog])
	eng.add_effect(rog, {"name": "Helped", "tag": "help_check", "src": cle2.id, "rounds": 2, "tick_cid": cle2.id})
	check(total.call("stealth", [3, 15]) == base + 5 + 4, "PHB 192, 248: Help and Guidance together: the higher of two d20s, plus 1d4")
	PF.give_turn(eng, cle)
	cast(cle, "guidance", [rog])
	eng.add_effect(rog, {"name": "Bless", "spell": "bless", "tag": "bless", "src": cle2.id, "rounds": 10, "tick_cid": cle2.id})
	check(total.call("stealth", []) == base + 4, "PHB 219: Bless adds nothing to an ability check, only Guidance does")

# ---------------------------------------------------------------- Sanctuary

func ward(o: Dictionary, by: Dictionary) -> void:
	eng.remove_effects_where(o, func(e): return e.get("tag", "") == "sanctuary")
	eng.add_effect(o, {"name": "Sanctuary", "tag": "sanctuary", "src": by.id, "spell": "sanctuary", "dc": 13, "rounds": 10, "tick_cid": by.id})

func _sanctuary_breaks() -> void:
	print("== Sanctuary ends when the warded creature attacks (PHB 272)")
	board()
	var cle := pc("cleric", Vector2i(5, 8))
	var mk := pc("monk", Vector2i(5, 5))
	var t := dummy(Vector2i(6, 5))
	PF.fight(eng, mk)
	ward(mk, cle)
	swing(mk, t, "shortsword")
	check(not eng.has_tag(mk, "sanctuary"), "PHB 272: a weapon attack that hits ends it")
	ward(mk, cle)
	swing(mk, t, "shortsword", 1)
	check(not eng.has_tag(mk, "sanctuary"), "PHB 272: a weapon attack that misses ends it too")
	ward(mk, cle)
	PF.give_turn(eng, mk)
	PF.all_dice(10)
	check(eng.execute(mk.id, "grapple", {"targets": [t.id]}), "the warded monk grapples")
	PF.real_dice()
	check(not eng.has_tag(mk, "sanctuary"), "PHB 195, 272: a grapple is a special melee attack: it ends Sanctuary")
	eng.remove_effects_where(t, func(_e): return true)
	ward(mk, cle)
	PF.give_turn(eng, mk)
	PF.all_dice(10)
	check(eng.execute(mk.id, "shove_prone", {"targets": [t.id]}), "the warded monk shoves")
	PF.real_dice()
	check(not eng.has_tag(mk, "sanctuary"), "PHB 195, 272: so is a shove")
	eng.remove_effects_where(t, func(_e): return true)
	ward(t, t)
	PF.give_turn(eng, mk)
	PF.all_dice(10)
	PF.d20([1], 10)
	PF.clear_log(eng)
	eng.execute(mk.id, "grapple", {"targets": [t.id]})
	PF.real_dice()
	check(PF.log_text(eng).contains("must overcome") and not eng.has_cond(t, "grappled"), "PHB 272: grappling a warded creature needs the WIS save; a failure loses the attack")
	# An opportunity attack, on someone else's turn.
	board()
	cle = pc("cleric", Vector2i(2, 12))
	var pal := pc("paladin", Vector2i(5, 5))
	t = dummy(Vector2i(6, 5))
	PF.fight(eng, t)
	ward(pal, cle)
	pal.turn = eng.new_turn(pal)
	pal.turn.reaction = true
	PF.all_dice(1)
	PF.d20([], 15)
	eng.move(t, Vector2i(9, 5))
	PF.real_dice()
	check(not eng.can_react(pal), "fixture: the orc walked away and drew the paladin's opportunity attack")
	check(not eng.has_tag(pal, "sanctuary"), "PHB 272: an opportunity attack ends it")
	# A spell attack.
	board()
	cle = pc("cleric", Vector2i(2, 5))
	t = dummy(Vector2i(8, 5))
	PF.fight(eng, cle)
	ward(cle, cle)
	PF.all_dice(1)
	PF.d20([], 15)
	check(cast(cle, "guiding_bolt", [t], {"slot": 1}), "the warded cleric casts Guiding Bolt")
	PF.real_dice()
	check(not eng.has_tag(cle, "sanctuary"), "PHB 272: a spell attack ends it")

func _sanctuary_holds() -> void:
	print("== What Sanctuary survives, and what it doesn't stop (PHB 272)")
	board()
	var mm := pc("rogue", Vector2i(2, 5))
	var cle := pc("cleric", Vector2i(2, 8))
	var down := pc("monk", Vector2i(4, 8))
	var t := dummy(Vector2i(6, 5))
	PF.fight(eng, mm)
	ward(mm, cle)
	check(help(mm, t) and eng.has_tag(mm, "sanctuary"), "PHB 272: Help is no attack and no spell: the warded Mastermind keeps Sanctuary")
	check(eng.execute(mm.id, "dodge", {}) and eng.has_tag(mm, "sanctuary"), "PHB 272: so is Dodge")
	PF.give_turn(eng, cle)
	ward(cle, cle)
	down.hp = 0
	PF.all_dice(2)
	check(cast(cle, "healing_word", [down]) and eng.has_tag(cle, "sanctuary"), "PHB 272: Healing Word on a fallen ally leaves it up")
	PF.give_turn(eng, cle)
	check(cast(cle, "bless", [mm]) and eng.has_tag(cle, "sanctuary"), "PHB 272: so does Bless")
	PF.real_dice()
	# Area spells go through it.
	board()
	cle = pc("cleric", Vector2i(2, 12))
	var wz := pc("wizard", Vector2i(5, 5), 3, {"wizard": {"spells": {"wizard": ["fire_bolt", "burning_hands"], "artificer": []}}})
	var warded := dummy(Vector2i(6, 5))
	PF.fight(eng, wz)
	ward(warded, warded)
	PF.all_dice(2)
	PF.d20([], 1)
	check(cast(wz, "burning_hands", [], {"cell": Vector2i(7, 5), "slot": 1}), "the wizard casts Burning Hands over a warded orc")
	PF.real_dice()
	check(int(warded.hp) == 494, "PHB 272: Sanctuary doesn't protect from an area spell (3d6 = 6) (%d)" % int(warded.hp))
	check(eng.has_tag(warded, "sanctuary"), "and being hit doesn't end it")

# ---------------------------------------------------------------- Compelled Duel

## A level 3 paladin at (2, 5) who holds an orc at (6, 5) in a Compelled Duel.
func duel() -> Array:
	board(40, 16)
	var pal := pc("paladin", Vector2i(2, 5), 3, {"paladin": {"spells": {"paladin": ["compelled_duel", "bless", "cure_wounds"]}}})
	var t := dummy(Vector2i(6, 5))
	PF.fight(eng, pal)
	PF.d20([], 1)
	cast(pal, "compelled_duel", [t])
	PF.real_dice()
	return [pal, t]

func _duel_movement() -> void:
	print("== Compelled Duel: walking away (PHB 224)")
	var r := duel()
	var pal: Dictionary = r[0]
	var t: Dictionary = r[1]
	t.speed = 60
	check(eng.duel_target(pal).get("id", "") == t.id, "fixture: the orc is held")
	pal.pos = Vector2i(2, 14)
	t.pos = Vector2i(6, 14)
	PF.give_turn(eng, t)
	t.turn.reaction = false
	pal.turn.reaction = false
	PF.clear_log(eng)
	PF.d20([], 20)
	eng.move(t, Vector2i(8, 14))
	check(t.pos == Vector2i(8, 14) and not PF.log_text(eng).contains("tries to get more than"), "PHB 224: up to 30 ft from the paladin there is no save")
	PF.d20([], 1)
	eng.move(t, Vector2i(11, 14))
	check(t.pos == Vector2i(8, 14), "PHB 224: a failed WIS save: it stops 30 ft from the paladin (%s)" % str(t.pos))
	check(PF.log_text(eng).contains("tries to get more than 30 ft away"), "the log says why")
	var spent: int = int(t.turn.get("moved", 0))
	check(spent == 10, "the step it never took costs no movement (%d ft)" % spent)
	PF.clear_log(eng)
	PF.d20([1], 20)
	eng.move(t, Vector2i(9, 14))
	check(t.pos == Vector2i(8, 14), "PHB 224: each attempt is a new save: it fails again on a 1")
	eng.move(t, Vector2i(9, 14))
	check(t.pos == Vector2i(9, 14), "PHB 224: a success on the next attempt: it goes")
	PF.clear_log(eng)
	PF.d20([], 1)
	eng.move(t, Vector2i(12, 14))
	check(t.pos == Vector2i(12, 14) and not PF.log_text(eng).contains("tries to get more than"), "PHB 224: after a success the spell doesn't restrict its movement for that turn")
	check(eng.duel_target(pal).get("id", "") == t.id, "PHB 224: getting away doesn't end the spell by itself")
	PF.give_turn(eng, t)
	eng.move(t, Vector2i(13, 14))
	check(t.pos == Vector2i(12, 14), "PHB 224: on its next turn it has to save again")
	eng.move(t, Vector2i(10, 14))
	check(t.pos == Vector2i(10, 14), "PHB 224: moving back toward the paladin needs no save, even from outside 30 ft")
	PF.give_turn(eng, t)
	t.pos = Vector2i(8, 14)
	eng.push_creature(t, Vector2(pal.pos), 10)
	check(t.pos.x == 10, "PHB 224: being pushed beyond 30 ft isn't moving willingly: no save")
	PF.real_dice()

func _duel_with_the_party() -> void:
	print("== Compelled Duel with the rest of the party (PHB 224)")
	var r := duel()
	var pal: Dictionary = r[0]
	var t: Dictionary = r[1]
	var mm := pc("rogue", Vector2i(2, 8))
	eng.s.order.append(mm.id)
	PF.give_turn(eng, mm)
	check(help(mm, t) and not eng.duel_target(pal).is_empty(), "PHB 224: an ally's Help against the target keeps the duel")
	var cle := pc("cleric", Vector2i(2, 10))
	eng.s.order.append(cle.id)
	PF.give_turn(eng, cle)
	check(cast(cle, "bless", [pal]) and not eng.duel_target(pal).is_empty(), "PHB 224: an ally's spell on the paladin keeps it")
	mm.pos = Vector2i(6, 6)
	t.ac = 40
	check(swing(mm, t, "rapier", 2) == 0 and not eng.duel_target(pal).is_empty(), "PHB 224: an ally's attack that misses deals no damage and keeps it")
	t.ac = 10
	check(swing(mm, t, "rapier") > 0 and eng.duel_target(pal).is_empty(), "PHB 224: an ally's hit ends it")
	r = duel()
	pal = r[0]
	t = r[1]
	pal.pos = Vector2i(5, 5)
	PF.give_turn(eng, pal)
	pal.toggles.smite = 1
	check(swing(pal, t, "longsword") > 0 and not eng.duel_target(pal).is_empty(), "PHB 224: the paladin's own smite on the target keeps it")
	PF.give_turn(eng, pal)
	pal.hp = 5
	pal.slots_used = [0, 0, 0, 0, 0, 0, 0, 0, 0]
	check(cast(pal, "cure_wounds", [pal]) and not eng.duel_target(pal).is_empty(), "PHB 224: a spell that targets no hostile creature and needs no concentration keeps it")
	PF.give_turn(eng, pal)
	pal.slots_used = [0, 0, 0, 0, 0, 0, 0, 0, 0]
	check(cast(pal, "bless", [pal]) and conc(pal) == "bless" and not t.effects.any(func(e): return str(e.get("spell", "")) == "compelled_duel"), "PHB 203: Bless takes the paladin's concentration, so the duel ends")
	r = duel()
	pal = r[0]
	t = r[1]
	pal.pos = Vector2i(12, 5)
	eng.end_turn()
	check(not eng.duel_target(pal).is_empty(), "PHB 224: ending the turn exactly 30 ft from the target keeps it")
	PF.give_turn(eng, pal)
	pal.pos = Vector2i(13, 5)
	eng.end_turn()
	check(eng.duel_target(pal).is_empty(), "PHB 224: ending the turn 35 ft away ends it")

# ---------------------------------------------------------------- Healing Word at 0 hit points

func _healing_word_up() -> void:
	print("== Healing Word brings an ally up from 0 hit points (PHB 250, 197)")
	board()
	var cle := pc("cleric", Vector2i(2, 5))
	var pal := pc("paladin", Vector2i(14, 5))
	var t := dummy(Vector2i(15, 5))
	PF.fight(eng, cle)
	eng.apply_damage(pal, [{"amount": int(pal.hp) + 3, "type": "slashing"}], t)
	check(int(pal.hp) == 0 and eng.has_cond(pal, "unconscious") and eng.has_cond(pal, "prone"), "PHB 197, 292: the paladin is down, unconscious and prone")
	pal.death.f = 2
	pal.death.s = 1
	check(eng.dist(cle, pal) == 60, "fixture: 60 ft away")
	PF.all_dice(3)
	check(cast(cle, "healing_word", [pal]), "PHB 250: Healing Word reaches 60 ft, as a bonus action")
	PF.real_dice()
	check(int(pal.hp) == 3 + int(cle.mods.wis), "PHB 250, 197: 1d4 + WIS from 0, whatever the overkill was (%d)" % int(pal.hp))
	check(not eng.has_cond(pal, "unconscious") and eng.conscious(pal), "PHB 197: any healing ends unconsciousness")
	check(int(pal.death.f) == 0 and int(pal.death.s) == 0 and not bool(pal.death.stable), "PHB 197: both death save counts go back to zero")
	check(eng.has_cond(pal, "prone"), "PHB 292: it is still prone")
	check(int(cle.turn.action) == 1 and int(cle.turn.bonus) == 0, "the cleric still has its action")
	PF.clear_log(eng)
	PF.give_turn(eng, pal)
	check(int(pal.death.f) == 0 and not PF.log_text(eng).to_lower().contains("death sav"), "PHB 197: its turn comes with no death save")
	check(int(pal.turn.action) == 1 and int(pal.turn.bonus) == 1, "it has a whole turn")
	eng.stand_up(pal)
	check(not eng.has_cond(pal, "prone") and eng.move_left(pal) == int(pal.speed) / 2, "PHB 190: standing up costs half its speed (%d ft left)" % eng.move_left(pal))
	PF.all_dice(1)
	PF.d20([15], 15)
	var hp0: int = int(t.hp)
	eng._attack_with(pal, t, atk_of(pal, "longsword"))
	check(int(t.hp) < hp0, "and it can attack at once")
	PF.real_dice()
	eng.apply_damage(pal, [{"amount": int(pal.hp), "type": "slashing"}], t)
	check(int(pal.hp) == 0 and int(pal.death.f) == 0, "PHB 197: dropped again, its death saves start fresh")
	eng.apply_damage(pal, [{"amount": 1, "type": "slashing"}], t)
	check(int(pal.death.f) == 1, "PHB 197: and damage at 0 is a failure again")
	# A stable creature.
	pal.death = {"s": 0, "f": 0, "stable": true, "dead": false}
	PF.give_turn(eng, cle)
	PF.all_dice(1)
	cast(cle, "healing_word", [pal])
	PF.real_dice()
	check(int(pal.hp) == 1 + int(cle.mods.wis) and not bool(pal.death.stable), "PHB 197: a stable ally comes up the same way")

func _healing_word_limits() -> void:
	print("== Healing Word: who it can't bring up (PHB 250)")
	board()
	var cle := pc("cleric", Vector2i(2, 5))
	var pal := pc("paladin", Vector2i(15, 5))
	dummy(Vector2i(20, 14))
	PF.fight(eng, cle)
	pal.hp = 0
	check(not cast(cle, "healing_word", [pal]) or int(pal.hp) == 0, "PHB 250: not at 65 ft")
	pal.pos = Vector2i(8, 5)
	for y in 16:
		eng.set_cell(Vector2i(5, y), EngineBase.WALL)
	PF.give_turn(eng, cle)
	cle.slots_used = [0, 0, 0, 0, 0, 0, 0, 0, 0]
	check(not cast(cle, "healing_word", [pal]) or int(pal.hp) == 0, "PHB 250: not a creature behind a wall, which the cleric can't see")
	for y in 16:
		eng.set_cell(Vector2i(5, y), EngineBase.FLOOR)
	PF.give_turn(eng, cle)
	cle.slots_used = [0, 0, 0, 0, 0, 0, 0, 0, 0]
	pal.death.dead = true
	pal.death.f = 3
	cast(cle, "healing_word", [pal])
	check(int(pal.hp) == 0 and bool(pal.death.dead), "PHB 250, 197: not a creature that has died")
	for mid in ["zombie", "animated_armor"]:
		board()
		cle = pc("cleric", Vector2i(2, 5))
		var m := dummy(Vector2i(5, 5), mid, "party")
		dummy(Vector2i(20, 14))
		PF.fight(eng, cle)
		m.hp = 10
		PF.all_dice(3)
		cast(cle, "healing_word", [m])
		PF.real_dice()
		check(int(m.hp) == 10, "PHB 250: no effect on %s (undead or construct)" % mid.replace("_", " "))

# ---------------------------------------------------------------- Divine Smite on an automatic critical

## One longsword hit by a paladin on `t`, smiting with a 1st-level slot; every damage die a 3. Returns the damage.
func smite_hit(pal: Dictionary, t: Dictionary) -> int:
	pal.toggles.smite = 1
	PF.all_dice(3)
	PF.d20([], 15)
	var before: int = int(t.hp)
	eng._attack_with(pal, t, atk_of(pal, "longsword"))
	PF.real_dice()
	return before - int(t.hp)

func _smite_paralysed() -> void:
	print("== Divine Smite on a paralysed target (PHB 85, 196, 291)")
	board()
	var pal := pc("paladin", Vector2i(5, 5), 5)
	var t := dummy(Vector2i(6, 5))
	PF.fight(eng, pal)
	pal.features.erase("improved_divine_smite")
	var normal: int = smite_hit(pal, t)
	var flat: int = normal - 9   # 1d8 weapon + 2d8 smite, all 3s
	check(int(pal.slots_used[0]) == 1, "fixture: an ordinary smite hit spends a slot")
	cond(t, "paralyzed", pal)
	pal.slots_used = [0, 0, 0, 0, 0, 0, 0, 0, 0]
	check(smite_hit(pal, t) == 18 + flat, "PHB 291, 196: a hit from 5 ft is a critical: the weapon die and the smite dice are doubled, the modifier isn't")
	check(smite_hit(pal, t) == 18 + flat, "PHB 291: it stays paralysed, so the second hit of Extra Attack is a critical too")
	# The player decides on the smite after seeing that it is a critical.
	pal.slots_used = [0, 0, 0, 0, 0, 0, 0, 0, 0]
	pal.toggles.smite = 0
	eng.interactive = true
	PF.all_dice(3)
	PF.d20([], 15)
	var before: int = int(t.hp)
	eng._attack_with(pal, t, atk_of(pal, "longsword"), {"ask_on_hit": true})
	var held: Dictionary = eng.s.get("pending_hit", {})
	check(not held.is_empty() and bool(held.res.crit) and held.choices.has("smite") and int(t.hp) == before, "PHB 85: the hit waits for the player, already known to be a critical, with no damage dealt yet")
	check(eng.resolve_hit(pal.id, {"smite": 1}) and before - int(t.hp) == 18 + flat, "PHB 85, 196: smiting then doubles the smite dice")
	eng.interactive = false
	PF.real_dice()
	# A miss is still a miss.
	t.ac = 40
	pal.slots_used = [0, 0, 0, 0, 0, 0, 0, 0, 0]
	check(smite_hit(pal, t) == 0 and int(pal.slots_used[0]) == 0, "PHB 291: paralysis doesn't turn a miss into a hit, and no slot is spent")
	t.ac = 10
	# From 10 ft it is no critical.
	pal.pos = Vector2i(4, 5)
	var reach_atk: Dictionary = atk_of(pal, "longsword").duplicate(true)
	reach_atk.reach = 10
	pal.toggles.smite = 1
	PF.all_dice(3)
	PF.d20([], 15)
	before = int(t.hp)
	eng._attack_with(pal, t, reach_atk)
	PF.real_dice()
	check(before - int(t.hp) == 9 + flat, "PHB 291: a hit from 10 ft is not a critical")
	# Held by the cleric's own Hold Person.
	board()
	var cle := pc("cleric", Vector2i(2, 9), 3, {"cleric": {"spells": {"cleric": ["sacred_flame", "hold_person"]}}})
	pal = pc("paladin", Vector2i(5, 5), 5)
	t = dummy(Vector2i(6, 5), "bandit")
	PF.fight(eng, cle)
	PF.d20([], 1)
	check(cast(cle, "hold_person", [t], {"slot": 2}) and eng.has_cond(t, "paralyzed"), "the cleric's Hold Person paralyses a bandit")
	PF.give_turn(eng, pal)
	pal.features.erase("improved_divine_smite")
	check(smite_hit(pal, t) == 18 + flat, "PHB 251, 291: the paladin's smite on the held bandit is a critical")

func _smite_sleeping() -> void:
	print("== Divine Smite on a sleeping target (PHB 196, 276, 292)")
	board()
	var wz := pc("wizard", Vector2i(12, 12), 3)
	var pal := pc("paladin", Vector2i(5, 5), 5)
	var t := dummy(Vector2i(6, 5))
	PF.fight(eng, wz)
	t.max_hp = 500
	t.hp = 10
	PF.all_dice(8)
	check(cast(wz, "sleep", [], {"cell": Vector2i(6, 5), "slot": 1}) and eng.has_cond(t, "unconscious"), "the wizard puts the orc to sleep")
	PF.real_dice()
	check(eng.has_cond(t, "prone"), "PHB 292: it falls prone")
	t.hp = 500
	PF.give_turn(eng, pal)
	pal.features.erase("improved_divine_smite")
	check(eng.attack_advantage(pal, t, true, atk_of(pal, "longsword")) == 1, "PHB 292: attacks against it have advantage")
	var sword: Dictionary = atk_of(pal, "longsword")
	var first: int = smite_hit(pal, t)
	check(not eng.has_cond(t, "unconscious"), "PHB 276: the damage wakes it")
	check(eng.has_cond(t, "prone"), "PHB 292: it wakes up prone")
	pal.slots_used = [0, 0, 0, 0, 0, 0, 0, 0, 0]
	var second: int = smite_hit(pal, t)
	check(first - second == 9 and second > 9, "PHB 292, 196: the first hit was a critical (weapon die and 2d8 doubled), the second, on a creature now awake, is not (%d, then %d)" % [first, second])
	check(eng.attack_advantage(pal, t, true, sword) == 1, "PHB 292: awake but still prone, it still gives advantage from 5 ft")

# ---------------------------------------------------------------- readied spells

## The party's wizard with its turn, and an orc 60 ft away. `ready_mm` readies Magic Missile.
func ready_board() -> Array:
	board(40, 16)
	var wz := pc("wizard", Vector2i(5, 5), 3)
	var t := dummy(Vector2i(34, 5))
	PF.fight(eng, wz)
	return [wz, t]

func ready_mm(wz: Dictionary, t: Dictionary) -> bool:
	return eng.execute(wz.id, "ready", {"targets": [wz.id], "opts": {"ready_with": "sp:magic_missile", "ready_when": "sees"}})

## The orc steps into Magic Missile's 120 ft.
func approach(t: Dictionary) -> void:
	var before: Dictionary = eng.readied_watch()
	t.pos = Vector2i(20, 5)
	eng.readied_check(before, t)

func _ready_holds() -> void:
	print("== A readied spell is held with concentration (PHB 193, 203)")
	var r := ready_board()
	var wz: Dictionary = r[0]
	var t: Dictionary = r[1]
	t.pos = Vector2i(35, 5)
	check(ready_mm(wz, t), "PHB 193: the wizard readies Magic Missile")
	check(int(wz.slots_used[0]) == 1, "PHB 193: the slot is spent when the spell is readied")
	check(int(wz.turn.action) == 0, "PHB 193: and so is the action")
	check(conc(wz) == "readied:magic_missile", "PHB 193: holding it takes concentration, even for a spell that needs none")
	check(int(t.hp) == 500, "nothing has happened to the orc yet")
	PF.all_dice(4)
	approach(t)
	PF.real_dice()
	check(int(t.hp) == 485, "PHB 193, 257: the orc comes into range and the three darts go off (15) (%d)" % (500 - int(t.hp)))
	check(not eng.can_react(wz), "PHB 193: releasing it took the reaction")
	check(conc(wz) == "", "the concentration ends with the release")
	check(int(wz.slots_used[0]) == 1, "no second slot")
	# A concentration spell already running is dropped.
	r = ready_board()
	wz = r[0]
	t = r[1]
	eng.start_concentration(wz, "detect_magic", "Detect Magic")
	check(ready_mm(wz, t) and conc(wz) == "readied:magic_missile", "PHB 193, 203: readying a spell ends the concentration spell already running")
	# Damage, and a good save.
	wz.max_hp = 500
	wz.hp = 500
	wz.save_bonus.con = 0
	PF.d20([], 10)
	eng.apply_damage(wz, [{"amount": 12, "type": "slashing"}], t)
	check(conc(wz) == "readied:magic_missile", "PHB 203: 12 damage and a CON save of 10 (DC 10): the spell is still held")
	PF.all_dice(4)
	approach(t)
	PF.real_dice()
	check(int(t.hp) == 485, "PHB 193: and it still goes off")

func _ready_breaks() -> void:
	print("== A readied spell that is lost (PHB 193, 203)")
	var r := ready_board()
	var wz: Dictionary = r[0]
	var t: Dictionary = r[1]
	ready_mm(wz, t)
	wz.max_hp = 500
	wz.hp = 500
	wz.save_bonus.con = 0
	PF.d20([], 9)
	eng.apply_damage(wz, [{"amount": 12, "type": "slashing"}], t)
	PF.real_dice()
	check(conc(wz) == "", "PHB 203: a CON save of 9 (DC 10) breaks the concentration")
	PF.all_dice(4)
	approach(t)
	PF.real_dice()
	check(int(t.hp) == 500, "PHB 193: the trigger comes and nothing happens: the spell is lost")
	check(int(wz.slots_used[0]) == 1, "PHB 193: and the slot with it")
	# Incapacitated while holding it.
	r = ready_board()
	wz = r[0]
	t = r[1]
	ready_mm(wz, t)
	cond(wz, "stunned", t)
	check(conc(wz) == "", "PHB 203: stunned, the wizard loses the held spell")
	eng.remove_effects_where(wz, func(e): return e.get("cond", "") == "stunned")
	PF.all_dice(4)
	approach(t)
	PF.real_dice()
	check(int(t.hp) == 500, "PHB 193: it doesn't come back when the stun ends")
	# Never triggered.
	r = ready_board()
	wz = r[0]
	t = r[1]
	ready_mm(wz, t)
	PF.give_turn(eng, wz)
	check(conc(wz) == "", "PHB 193: untriggered by the start of the wizard's next turn: it is gone")
	PF.all_dice(4)
	approach(t)
	PF.real_dice()
	check(int(t.hp) == 500 and int(wz.slots_used[0]) == 1, "PHB 193: no spell, and the slot stays spent")
	# The reaction already spent on something else.
	r = ready_board()
	wz = r[0]
	t = r[1]
	ready_mm(wz, t)
	eng.use_reaction(wz)
	PF.all_dice(4)
	approach(t)
	PF.real_dice()
	check(int(t.hp) == 500, "PHB 190, 193: with the reaction already used, the held spell can't be released")
