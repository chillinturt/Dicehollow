extends Node
## Combat RAW test plan, chat 14: levels 15 to 20 and the party's 8th- and 9th-level spells. Timeless Body, Slippery
## Mind, Purity of Spirit, Improved Duplicity, Soul of Deceit, Elusive, Empty Body, the paladin's 30-ft auras, Spell
## Mastery, Stroke of Luck, Perfect Self, Holy Nimbus, Divine Intervention Improvement, Signature Spells; Antimagic
## Field, Feeblemind, Maze, Mind Blank, Foresight, Mass Heal, Meteor Swarm, Power Word Kill, Time Stop, True
## Resurrection, Wish. 2014 PHB; XGtE p.46 for the Mastermind, TCoE p.78 for the Order of Scribes.
## Uses tests/helpers/party_fixture.gd and fixed dice.
## Run: Godot --headless --path . res://tests/raw_party20_test.tscn   (exit code 1 on failure)
##
## Levels: the wizard is Artificer 1 + wizard, so Spell Mastery (wizard 18th) comes at character level 19, its
## 8th-level spells at 16 and its 9th-level ones at 18, and Signature Spells (wizard 20th) never: a single-class
## 20th-level wizard is tested for it. The cleric's 8th-level spells come at 15, its 9th at 17.
##
## Known simplifications, not asserted here:
## - Antimagic Field: magic items' speed, senses, ability checks and hit point maximum aren't suppressed (AC, saves,
##   resistances, attacks and item actions are); the attack list still shows a magic weapon's bonus; Dispel Magic
##   can't reach the field (its caster is inside); an effect counts as magic when a spell or a magic item made it.
## - Wish: an object or a reroll is the DM's to describe; the Strength of 3 lasts its 2d4 days whatever the caster
##   does (resting doesn't shorten it); the strain's 1d10s per level are taken off hit points directly.
## - Time Stop: other creatures' effects still count down their rounds during the stopped turns.
## - Mass Heal: the 700 hit points go to the most hurt first (the player can't split them by hand).
## - Feeblemind: the creature still speaks and understands as before (languages aren't modelled).
## - Improved Duplicity: the one-tap menu puts the three extra duplicates beside the first.
## - Astral Projection (and Empty Body's 8-ki use of it) waits on the Astral Plane, sealed for now.

const PF = preload("res://tests/helpers/party_fixture.gd")
const RR = preload("res://scripts/core/rings_rods.gd")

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
	_timeless_body()
	_slippery_mind()
	_purity_of_spirit()
	_improved_duplicity()
	_soul_of_deceit()
	_elusive()
	_empty_body()
	_aura_30()
	_spell_mastery()
	_stroke_of_luck()
	_perfect_self()
	_holy_nimbus()
	_divine_intervention_20()
	_signature_spells()
	_antimagic_field()
	_feeblemind()
	_maze()
	_mind_blank()
	_foresight()
	_mass_heal()
	_meteor_swarm()
	_power_word_kill()
	_time_stop()
	_true_resurrection()
	_wish()
	PF.real_dice()
	print("raw_party20_test: %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ---------------------------------------------------------------- helpers

func board(w := 24, h := 16) -> void:
	PF.real_dice()
	eng = PF.engine(w, h)

func pc(role: String, at: Vector2i, level := 20, opts := {}) -> Dictionary:
	return PF.add_pc(eng, PF.sheet(role, level, opts), at)

## The wizard with exactly these leveled spells in its book and prepared (cantrips as the fixture picks them).
func wiz(at: Vector2i, level: int, prepared: Array, more := {}) -> Dictionary:
	var base: Dictionary = PF.sheet("wizard", level)
	var cantrips: Array = base.spells.get("wizard", []).filter(func(x): return int(Data.spell(x).get("level", 0)) == 0)
	var o := {"spellbook": prepared.duplicate(), "spells": {"wizard": cantrips + prepared, "artificer": base.spells.get("artificer", [])}}
	o.merge(more, true)
	var w := pc("wizard", at, level, {"wizard": o})
	no_reaction_spells(w)
	return w

## The cleric or paladin with exactly these leveled spells prepared (cantrips as the fixture picks them).
func caster(role: String, at: Vector2i, level: int, prepared: Array, more := {}) -> Dictionary:
	var base: Dictionary = PF.sheet(role, level)
	var cantrips: Array = base.spells.get(role, []).filter(func(x): return int(Data.spell(x).get("level", 0)) == 0)
	var o := {"spells": {role: cantrips + prepared}}
	o.merge(more, true)
	var c := pc(role, at, level, {role: o})
	no_reaction_spells(c)
	return c

## A creature that soaks up anything and makes its saves on a bare d20.
func dummy(at: Vector2i, mid := "orc", team := "enemy") -> Dictionary:
	var m := PF.add_mon(eng, mid, at, team)
	m.max_hp = 500
	m.hp = 500
	m.ac = 10
	m.save_bonus = {"str": 0, "dex": 0, "con": 0, "int": 0, "wis": 0, "cha": 0}
	m.tags.erase("magic_resistance")
	m.resist = []
	m.immune = []
	return m

func action(c: Dictionary, aid: String) -> Dictionary:
	for x in eng.get_actions(c):
		if str(x.id) == aid:
			return x
	return {}

## The item action that uses inventory entry `e`.
func item_action(c: Dictionary, e: Dictionary) -> Dictionary:
	for x in eng.get_actions(c):
		if str(x.id).begins_with("inv:") and (str(x.id).contains(str(e.get("uid", "?"))) or str(x.get("uid", "")) == str(e.get("uid", "?"))):
			return x
	return {}

func cast(c: Dictionary, sid: String, targets: Array = [], extra := {}) -> bool:
	var p := {"targets": targets.map(func(t): return t.id)}
	p.merge(extra, true)
	return eng.execute(c.id, "sp:" + sid, p)

func conc(c: Dictionary) -> String:
	return str(c.conc.get("spell", ""))

func cond(o: Dictionary, what: String, src: Dictionary, rounds := 9, more := {}) -> Dictionary:
	var e := {"name": what.capitalize(), "cond": what, "src": src.id, "rounds": rounds, "tick_cid": "none"}
	e.merge(more, true)
	return eng.add_effect(o, e)

## The first effect on `o` with this tag or made by this spell, or {}.
func eff(o: Dictionary, key: String) -> Dictionary:
	for e in o.get("effects", []):
		if str(e.get("tag", "")) == key or str(e.get("spell", "")) == key:
			return e
	return {}

func has_eff(o: Dictionary, key: String) -> bool:
	return not eff(o, key).is_empty()

func attack_id(c: Dictionary, want: Callable) -> String:
	for x in eng.attacks_of(c):
		if want.call(x):
			return "atk:" + str(x.id)
	return ""

func melee_id(c: Dictionary) -> String:
	return attack_id(c, func(x): return not bool(x.get("thrown", false)) and not bool(x.get("ranged", false)) and not bool(x.get("unarmed", false)))

func no_reaction_spells(c: Dictionary) -> void:
	c.toggles["auto_fix"] = {"shield": "never", "absorb_elements": "never", "silvery_barbs": "never", "counterspell": "never"}

func log_has(txt: String) -> bool:
	return PF.log_text(eng).contains(txt)

## Every spell slot back (a 20th-level caster has one of 8th level and one of 9th).
func refill(c: Dictionary) -> void:
	for i in c.slots_used.size():
		c.slots_used[i] = 0

func dups_of(c: Dictionary) -> Array:
	return eff(c, "duplicity").get("dups", [])

## Damage one melee weapon attack by `c` deals `t` with every die on 1 and the d20 on 10.
func hit_for(c: Dictionary, t: Dictionary, aid: String) -> int:
	PF.give_turn(eng, c)
	PF.all_dice(1)
	PF.d20([], 10)
	var h0: int = int(t.hp)
	eng.execute(c.id, aid, {"targets": [t.id]})
	PF.real_dice()
	return h0 - int(t.hp)

# ---------------------------------------------------------------- 15th level

func _timeless_body() -> void:
	print("== Timeless Body (PHB 79)")
	board()
	var m15 := pc("monk", Vector2i(4, 4), 15)
	var m14 := pc("monk", Vector2i(8, 4), 14)
	check(m15.features.has("timeless_body") and not m14.features.has("timeless_body"), "PHB 79: monk 15th: Timeless Body")
	check(not GameCalendar.FOOD.needs(eng, m15), "PHB 79: it needs no food or water")
	check(GameCalendar.FOOD.needs(eng, m14), "PHB 79: a 14th-level monk still eats and drinks")

func _slippery_mind() -> void:
	print("== Slippery Mind (PHB 96)")
	board()
	var r15 := pc("rogue", Vector2i(4, 4), 15)
	var r14 := pc("rogue", Vector2i(8, 4), 14)
	check(int(r15.save_bonus.wis) == int(r15.mods.wis) + 5, "PHB 96: rogue 15th: proficiency in Wisdom saving throws (+5)")
	check(int(r14.save_bonus.wis) == int(r14.mods.wis), "PHB 96: not before")

func _purity_of_spirit() -> void:
	print("== Purity of Spirit (PHB 86)")
	board()
	var p := pc("paladin", Vector2i(4, 4), 15)
	var p14 := pc("paladin", Vector2i(4, 10), 14)
	var imp := dummy(Vector2i(5, 4), "imp")
	var imp2 := dummy(Vector2i(5, 10), "imp")
	var orc := dummy(Vector2i(3, 4))
	check(p.features.has("purity_of_spirit") and not p14.features.has("purity_of_spirit"), "PHB 86: Oath of Devotion 15th: Purity of Spirit")
	check(eng.attack_advantage(imp, p, true) == -1 and eng.attack_advantage(imp2, p14, true) == 0, "PHB 86/270: always under Protection from Evil and Good: a fiend attacks it at disadvantage")
	check(eng.attack_advantage(orc, p, true) == 0, "PHB 270: a humanoid attacks normally")
	# Its own auras keep charm and fear off while it is conscious: knocked out, Purity of Spirit still does.
	for x in [p, p14]:
		x.hp = 0
		cond(x, "unconscious", orc, 99)
	cond(p, "charmed", imp, 10)
	cond(p14, "charmed", imp2, 10)
	check(not eng.has_cond(p, "charmed") and eng.has_cond(p14, "charmed"), "PHB 86/270: a fiend can't charm it (unconscious, its auras out)")
	cond(p, "frightened", imp, 10)
	check(not eng.has_cond(p, "frightened"), "PHB 270: nor frighten it")
	cond(p, "charmed", orc, 10)
	check(eng.has_cond(p, "charmed"), "PHB 270: a humanoid still can")

# ---------------------------------------------------------------- 17th level

func _improved_duplicity() -> void:
	print("== Improved Duplicity (PHB 63)")
	board()
	var cl := pc("cleric", Vector2i(4, 4), 17)
	var c16 := pc("cleric", Vector2i(4, 12), 16)
	var foe := dummy(Vector2i(5, 4))
	var foe2 := dummy(Vector2i(5, 12))
	check(cl.features.has("improved_duplicity") and not c16.features.has("improved_duplicity"), "PHB 63: Trickery Domain 17th: Improved Duplicity")
	PF.fight(eng, cl)
	check(not eng.execute(cl.id, "invoke_duplicity", {"cell": Vector2i(8, 8), "opts": {"cells": [Vector2i(20, 4)]}}), "PHB 62-63: each duplicate in a space within 30 ft (one 80 ft off: refused)")
	check(not eng.execute(cl.id, "invoke_duplicity", {"cell": Vector2i(8, 8), "opts": {"cells": [Vector2i(8, 8)]}}), "PHB 62-63: each in a space of its own")
	check(eng.execute(cl.id, "invoke_duplicity", {"cell": Vector2i(8, 8), "opts": {"cells": [Vector2i(6, 4), Vector2i(9, 9), Vector2i(2, 2)]}}), "PHB 63: Invoke Duplicity makes four duplicates")
	var dups: Array = dups_of(cl)
	check(dups.size() == 4 and Vector2i(8, 8) in dups and Vector2i(6, 4) in dups and Vector2i(2, 2) in dups, "PHB 63: up to four, in the spaces chosen")
	check(conc(cl) == "invoke_duplicity", "PHB 62: concentration, as before")
	check(eng.attack_advantage(cl, foe, true) == 1, "PHB 62-63: advantage when the cleric and any one duplicate are within 5 ft of the target")
	check(not eng.execute(cl.id, "move_duplicity", {"cell": Vector2i(8, 8), "opts": {"dups": [null, null, Vector2i(9, 2), null]}}), "PHB 62: a duplicate moves up to 30 ft (35 ft: refused)")
	check(eng.execute(cl.id, "move_duplicity", {"cell": Vector2i(8, 8), "opts": {"dups": [Vector2i(8, 5), null, Vector2i(9, 4), null]}}), "PHB 62-63: one bonus action moves any of them, each up to 30 ft")
	dups = dups_of(cl)
	check(dups[0] == Vector2i(8, 5) and dups[1] == Vector2i(6, 4) and dups[2] == Vector2i(9, 4) and dups[3] == Vector2i(2, 2), "PHB 63: the ones not moved stay put")
	PF.give_turn(eng, c16)
	eng.execute(c16.id, "invoke_duplicity", {"cell": Vector2i(8, 12), "opts": {"cells": [Vector2i(6, 12), Vector2i(9, 13)]}})
	check(dups_of(c16).size() == 1 and eng.attack_advantage(c16, foe2, true) == 0, "PHB 62: at 16th level one duplicate (the extra spaces ignored)")

func _soul_of_deceit() -> void:
	print("== Soul of Deceit (XGtE 46)")
	board()
	var rg := pc("rogue", Vector2i(4, 4), 17)
	var r16 := pc("rogue", Vector2i(4, 8), 16)
	var kc := pc("cleric", Vector2i(8, 6), 17, {"cleric": {"classes": [{"id": "cleric", "level": 17, "subclass": "knowledge"}]}})
	kc.team = "enemy"
	check(rg.features.has("soul_of_deceit") and not r16.features.has("soul_of_deceit"), "XGtE 46: Mastermind 17th: Soul of Deceit")
	PF.fight(eng, kc)
	PF.clear_log(eng)
	PF.d20([], 1)
	eng.execute(kc.id, "read_thoughts", {"targets": [rg.id]})
	check(log_has("mind is closed (Soul of Deceit)") and not has_eff(rg, "read_thoughts"), "XGtE 46: its thoughts can't be read by telepathy (Read Thoughts: no save even needed)")
	PF.give_turn(eng, kc)
	eng.execute(kc.id, "read_thoughts", {"targets": [r16.id]})
	check(has_eff(r16, "read_thoughts"), "XGtE 46: a 16th-level Mastermind's can (a failed save)")
	PF.real_dice()
	PF.clear_log(eng)
	RR.ward(eng, kc, Data.spell("detect_thoughts"), {}, 2, [])
	check(log_has("mind stays closed (Soul of Deceit)"), "XGtE 46: Detect Thoughts reads only what it allows (and magic can't show it lying)")

# ---------------------------------------------------------------- 18th level

func _elusive() -> void:
	print("== Elusive (PHB 96)")
	board()
	var rg := pc("rogue", Vector2i(4, 4), 18)
	var r17 := pc("rogue", Vector2i(4, 10), 17)
	var foe := dummy(Vector2i(5, 4))
	var foe2 := dummy(Vector2i(5, 10))
	check(rg.features.has("elusive") and not r17.features.has("elusive"), "PHB 96: rogue 18th: Elusive")
	cond(rg, "prone", foe, 9)
	cond(r17, "prone", foe2, 9)
	check(eng.attack_advantage(foe, rg, true) == 0 and eng.attack_advantage(foe2, r17, true) == 1, "PHB 96: no attack roll has advantage against it (prone, attacked from 5 ft)")
	cond(foe, "blinded", foe, 9)
	check(eng.attack_advantage(foe, rg, true) == -1, "PHB 96: the advantage gone, a disadvantage (a blinded attacker) stands alone")
	foe.effects = foe.effects.filter(func(e): return str(e.get("cond", "")) != "blinded")
	PF.fight(eng, foe)
	PF.all_dice(1)
	PF.d20([3, 19], 3)
	var h0: int = int(rg.hp)
	eng.execute(foe.id, melee_id(foe), {"targets": [rg.id]})
	PF.real_dice()
	check(int(rg.hp) == h0, "PHB 96: in play the attacker rolls one d20 (3), not the better of two (19): a miss")
	cond(rg, "stunned", foe, 9)
	check(eng.attack_advantage(foe, rg, true) == 1, "PHB 96: unless it is incapacitated (stunned)")

func _empty_body() -> void:
	print("== Empty Body (PHB 79)")
	board()
	var mk := pc("monk", Vector2i(4, 4), 18)
	var m17 := pc("monk", Vector2i(4, 10), 17)
	var foe := dummy(Vector2i(12, 4))
	PF.fight(eng, mk)
	var eb := action(mk, "empty_body")
	check(not eb.is_empty() and action(m17, "empty_body").is_empty(), "PHB 79: monk 18th: Empty Body")
	check(str(eb.get("desc", "")).contains("Astral Projection") and str(eb.get("desc", "")).contains("sealed"), "PHB 79 (ruling): its 8-ki Astral Projection waits on the Astral Plane, sealed for now")
	var ki0: int = eng.res_left(mk, "ki")
	check(eng.execute(mk.id, "empty_body", {}), "PHB 79: an action")
	check(eng.res_left(mk, "ki") == ki0 - 4, "PHB 79: 4 ki points")
	check(eng.has_cond(mk, "invisible") and int(eff(mk, "empty_body").get("rounds", 0)) == 10, "PHB 79: invisible for 1 minute")
	var h0: int = int(mk.hp)
	eng.apply_damage(mk, [{"amount": 20, "type": "fire"}], foe, {})
	check(h0 - int(mk.hp) == 10, "PHB 79: resistance to all damage (20 fire: 10)")
	h0 = int(mk.hp)
	eng.apply_damage(mk, [{"amount": 20, "type": "necrotic"}], foe, {})
	check(h0 - int(mk.hp) == 10, "PHB 79: necrotic too")
	h0 = int(mk.hp)
	eng.apply_damage(mk, [{"amount": 20, "type": "force"}], foe, {})
	check(h0 - int(mk.hp) == 20, "PHB 79: but force")
	check(eng._spell_problem_14(mk, {"spell": "astral_projection"}, {}).contains("sealed for now"), "PHB 215 (ruling): Astral Projection itself is refused before anything is spent")

func _aura_30() -> void:
	print("== Aura improvements (PHB 85)")
	board()
	var p := pc("paladin", Vector2i(4, 4), 18)
	var near := pc("rogue", Vector2i(9, 4), 18)
	var far := pc("monk", Vector2i(11, 4), 18)
	var foe := dummy(Vector2i(20, 12))
	var bonus: int = maxi(1, int(p.mods.cha))
	check(eng._aura_of_protection(near) == bonus and eng._aura_of_protection(far) == 0, "PHB 85: paladin 18th: Aura of Protection reaches 30 ft (25 ft: +%d; 35 ft: nothing)" % bonus)
	cond(near, "frightened", foe, 10)
	cond(far, "frightened", foe, 10)
	check(not eng.has_cond(near, "frightened") and eng.has_cond(far, "frightened"), "PHB 85: so does Aura of Courage")
	cond(near, "charmed", foe, 10)
	check(not eng.has_cond(near, "charmed"), "PHB 86: and the Oath of Devotion's Aura of Devotion")
	board()
	pc("paladin", Vector2i(4, 4), 17)
	var ally := pc("rogue", Vector2i(7, 4), 17)
	check(eng._aura_of_protection(ally) == 0, "PHB 85: at 17th level the auras reach 10 ft (15 ft: nothing)")

func _spell_mastery() -> void:
	print("== Spell Mastery (PHB 118)")
	board()
	var w := wiz(Vector2i(4, 4), 19, ["magic_missile", "shield", "misty_step", "mirror_image", "fireball"], {"choices": {"mastery_1": "magic_missile", "mastery_2": "misty_step"}})
	var w18 := wiz(Vector2i(4, 10), 18, ["magic_missile", "misty_step"])
	var foe := dummy(Vector2i(14, 4))
	check(w.features.has("spell_mastery") and not w18.features.has("spell_mastery"), "PHB 118: wizard 18th (character 19 for the Artificer 1 / wizard): Spell Mastery")
	PF.fight(eng, w)
	var s1: int = eng.slots_free(w, 1)
	check(cast(w, "magic_missile", [foe], {"slot": 1}) and eng.slots_free(w, 1) == s1, "PHB 118: the 1st-level pick (Magic Missile) at 1st level: no slot")
	PF.give_turn(eng, w)
	check(cast(w, "magic_missile", [foe], {"slot": 1}) and eng.slots_free(w, 1) == s1, "PHB 118: as often as it likes")
	PF.give_turn(eng, w)
	var s2: int = eng.slots_free(w, 2)
	check(cast(w, "magic_missile", [foe], {"slot": 2}) and eng.slots_free(w, 2) == s2 - 1, "PHB 118: cast at a higher level it spends that slot")
	PF.give_turn(eng, w)
	check(cast(w, "misty_step", [w], {"slot": 2, "cell": Vector2i(6, 6)}) and eng.slots_free(w, 2) == s2 - 1 and w.pos == Vector2i(6, 6), "PHB 118: the 2nd-level pick (Misty Step) too")
	PF.give_turn(eng, w)
	check(cast(w, "mirror_image", [w], {"slot": 2}) and eng.slots_free(w, 2) == s2 - 2, "PHB 118: another spell spends its slot (Mirror Image)")
	PF.give_turn(eng, w18)
	var t1: int = eng.slots_free(w18, 1)
	check(cast(w18, "magic_missile", [foe], {"slot": 1}) and eng.slots_free(w18, 1) == t1 - 1, "PHB 118: a 17th-level wizard spends the slot")

# ---------------------------------------------------------------- 20th level

func _stroke_of_luck() -> void:
	print("== Stroke of Luck (PHB 96)")
	board()
	var rg := pc("rogue", Vector2i(4, 4), 20)
	var r19 := pc("rogue", Vector2i(4, 10), 19)
	check(eng.res_left(rg, "stroke_of_luck") == 1 and not r19.resources.has("stroke_of_luck"), "PHB 96: rogue 20th: Stroke of Luck, once per short or long rest")
	var t := dummy(Vector2i(5, 4))
	t.ac = 40
	PF.fight(eng, rg)
	PF.all_dice(1)
	PF.d20([], 2)
	var h0: int = int(t.hp)
	eng.execute(rg.id, melee_id(rg), {"targets": [t.id]})
	check(int(t.hp) < h0, "PHB 96: a missed attack (2 against AC 40) becomes a hit")
	check(eng.res_left(rg, "stroke_of_luck") == 0, "PHB 96: the use is spent")
	PF.d20([], 3)
	check(not eng.ability_check(rg, {"skill": "athletics", "dc": 15, "log": false}).ok, "PHB 96: spent: a failed check stays failed")
	eng.short_rest()
	check(eng.res_left(rg, "stroke_of_luck") == 1, "PHB 96: a short rest brings it back")
	PF.d20([], 3)
	var r: Dictionary = eng.ability_check(rg, {"skill": "athletics", "dc": 25, "log": false})
	check(not r.ok and eng.res_left(rg, "stroke_of_luck") == 1, "PHB 96: kept when even a 20 would fail (Athletics 20 - 1 = 19 against DC 25)")
	PF.d20([], 3)
	r = eng.ability_check(rg, {"skill": "athletics", "dc": 15, "log": false})
	check(r.ok and int(r.roll) == 20 and eng.res_left(rg, "stroke_of_luck") == 0, "PHB 96: a failed ability check: the d20 counts as a 20")
	PF.real_dice()

func _perfect_self() -> void:
	print("== Perfect Self (PHB 79)")
	board()
	var mk := pc("monk", Vector2i(4, 4), 20)
	var m19 := pc("monk", Vector2i(4, 10), 19)
	var mk1 := pc("monk", Vector2i(10, 4), 20)
	dummy(Vector2i(16, 4))
	mk.resources["ki"].cur = 0
	m19.resources["ki"].cur = 0
	mk1.resources["ki"].cur = 1
	PF.fight(eng, mk)
	check(eng.res_left(mk, "ki") == 4, "PHB 79: monk 20th: no ki left when initiative is rolled: it regains 4")
	check(eng.res_left(m19, "ki") == 0, "PHB 79: a 19th-level monk doesn't")
	check(eng.res_left(mk1, "ki") == 1, "PHB 79: only with none left (1 stays 1)")

func _holy_nimbus() -> void:
	print("== Holy Nimbus (PHB 86)")
	board()
	var p := pc("paladin", Vector2i(4, 4), 20)
	var near := dummy(Vector2i(10, 4))
	var far := dummy(Vector2i(12, 4))
	var und := dummy(Vector2i(4, 13), "skeleton")
	check(eng.res_left(p, "holy_nimbus") == 1, "PHB 86: Oath of Devotion 20th: Holy Nimbus, once per long rest")
	PF.fight(eng, p)
	check(eng.execute(p.id, "holy_nimbus", {}), "PHB 86: an action")
	check(eng.has_tag(p, "holy_nimbus") and int(eff(p, "holy_nimbus").get("rounds", 0)) == 10 and eng.res_left(p, "holy_nimbus") == 0, "PHB 86: 1 minute of sunlight")
	var h0: int = int(near.hp)
	var h1: int = int(far.hp)
	PF.give_turn(eng, near)
	PF.give_turn(eng, far)
	check(h0 - int(near.hp) == 10, "PHB 86: an enemy starting its turn in the bright light (30 ft) takes 10 radiant")
	check(int(far.hp) == h1, "PHB 86: 40 ft off: nothing")
	var b: int = int(p.save_bonus.wis) + maxi(1, int(p.mods.cha))
	PF.d20([3, 17], 3)
	check(eng.saving_throw(p, "wis", b + 10, und, {"spell": true}), "PHB 86: advantage on saves against spells cast by undead (3 and 17: 17)")
	PF.d20([3, 17], 3)
	check(not eng.saving_throw(p, "wis", b + 10, near, {"spell": true}), "PHB 86: not against an orc's")
	PF.real_dice()

func _divine_intervention_20() -> void:
	print("== Divine Intervention Improvement (PHB 59)")
	board()
	var cl := pc("cleric", Vector2i(4, 4), 20)
	var c19 := pc("cleric", Vector2i(4, 10), 19)
	dummy(Vector2i(16, 4))
	PF.fight(eng, cl)
	check(str(action(cl, "divine_intervention").get("desc", "")).contains("no roll needed"), "PHB 59: cleric 20th: the call needs no roll")
	Dice.fix(100, 100)
	PF.clear_log(eng)
	check(eng.execute(cl.id, "divine_intervention", {}) and log_has("deity answers the call") and log_has("automatic at 20th level"), "PHB 59: the deity intervenes (a d100 would have shown 100)")
	check(int(cl.get("di_until", 0)) == int(eng.s.get("clock", 0)) + 7 * 14400, "PHB 59: then not for 7 days")
	PF.give_turn(eng, cl)
	check(not eng.execute(cl.id, "divine_intervention", {}), "PHB 59: a second call within the week: refused")
	PF.give_turn(eng, c19)
	PF.clear_log(eng)
	Dice.fix(100, 100)
	eng.execute(c19.id, "divine_intervention", {})
	check(log_has("no answer comes (d100: 100, needed 19 or lower)"), "PHB 59: a 19th-level cleric still rolls (100 fails)")
	PF.real_dice()

func _signature_spells() -> void:
	print("== Signature Spells (PHB 118)")
	board()
	var pw := pc("wizard", Vector2i(4, 14), 20)
	check(pw.features.has("spell_mastery") and not pw.features.has("signature_spells"), "Plan: the party wizard (Artificer 1 / wizard 19) never gets Signature Spells, so a single-class wizard 20 is tested")
	var w20 := {"classes": [{"id": "wizard", "level": 20, "subclass": "scribes"}], "choices": {"signature_1": "fireball", "signature_2": "haste"},
		"equipment": {"armor": "", "shield": false, "weapons": ["dagger"], "weapon_bonus": 0, "armor_bonus": 0}}
	var w := wiz(Vector2i(4, 4), 20, ["magic_missile", "fireball", "haste", "counterspell"], w20)
	check(w.features.has("signature_spells") and eng.res_left(w, "signature_1") == 1 and eng.res_left(w, "signature_2") == 1, "PHB 118: wizard 20th: two 3rd-level Signature Spells")
	var more := w20.duplicate(true)
	more.spellbook = ["magic_missile", "fireball", "haste"]
	var w2 := wiz(Vector2i(4, 8), 20, ["magic_missile"], more)
	dummy(Vector2i(16, 4))
	PF.fight(eng, w)
	check(not action(w2, "sp:haste").is_empty() and not action(w2, "sp:fireball").is_empty(), "PHB 118: always prepared, without counting against the prepared spells")
	var s3: int = eng.slots_free(w, 3)
	check(cast(w, "fireball", [], {"cell": Vector2i(16, 4), "slot": 3}) and eng.slots_free(w, 3) == s3 and eng.res_left(w, "signature_1") == 0, "PHB 118: Fireball at 3rd level once without a slot")
	PF.give_turn(eng, w)
	check(cast(w, "fireball", [], {"cell": Vector2i(16, 4), "slot": 3}) and eng.slots_free(w, 3) == s3 - 1, "PHB 118: again before a rest, a slot")
	PF.give_turn(eng, w)
	check(cast(w, "haste", [w], {"slot": 3}) and eng.slots_free(w, 3) == s3 - 1 and eng.res_left(w, "signature_2") == 0, "PHB 118: the other one (Haste) once free too")
	eng.short_rest()
	check(eng.res_left(w, "signature_1") == 1 and eng.res_left(w, "signature_2") == 1, "PHB 118: a short or long rest brings them back")

# ---------------------------------------------------------------- 8th-level spells

func _antimagic_field() -> void:
	print("== Antimagic Field (PHB 213)")
	board(30, 16)
	var cl := caster("cleric", Vector2i(10, 8), 20, ["antimagic_field", "cure_wounds"])
	var w := wiz(Vector2i(6, 8), 20, ["magic_missile", "fireball", "misty_step", "haste"])
	var ps := PF.sheet("paladin", 20)
	Inventory.add(ps, "weapon_plus_1", 1, {"base": "longsword", "eq": true, "att": true})
	Inventory.add(ps, "armor_plus_1", 1, {"base": "chain_mail", "eq": true})
	Inventory.add(ps, "shield", 1, {"eq": true})
	Inventory.add(ps, "ring_of_protection", 1, {"eq": true, "att": true})
	var pot: Dictionary = Inventory.add(ps, "potion_healing", 1)
	var p := PF.add_pc(eng, ps, Vector2i(11, 8))
	var foe := dummy(Vector2i(10, 9))
	var foe2 := dummy(Vector2i(17, 8))
	var sword := attack_id(p, func(x): return str(x.get("name", "")).to_lower().contains("longsword") and not bool(x.get("thrown", false)))
	var to_hit: int = 0
	for x in eng.attacks_of(p):
		if "atk:" + str(x.id) == sword:
			to_hit = int(x.get("to_hit", 0))
	PF.fight(eng, w)
	check(cast(w, "haste", [p]), "setup: Haste on the paladin")
	var base_ac: int = int(p.get("amf_base", {}).get("ac", 0))
	var ac0: int = eng.eff_ac(p)
	check(ac0 == base_ac + 4, "setup: +1 chain mail, a ring of protection and Haste: AC %d over a mundane %d" % [ac0, base_ac])
	PF.give_turn(eng, cl)
	check(cast(cl, "antimagic_field", [cl]), "PHB 213: Antimagic Field: a 10-ft sphere round the caster")
	check(conc(cl) == "antimagic_field" and eng.amf_on(), "PHB 213: concentration, up to 1 hour")
	check(eng.in_antimagic(p) and eng.in_antimagic(foe) and not eng.in_antimagic(foe2) and not eng.in_antimagic(w), "PHB 213: the creatures within 10 ft are inside")
	check(eng.eff_ac(p) == base_ac, "PHB 213: the party's own magic is suppressed too: +1 armor, ring and Haste add nothing (AC %d)" % base_ac)
	var b: int = int(p.save_bonus.str) + eng._aura_of_protection(p)
	PF.d20([], 10)
	check(not eng.saving_throw(p, "str", 10 + b, foe, {}), "PHB 213: the ring's +1 to saving throws is gone")
	var cw := action(cl, "sp:cure_wounds")
	check(not cw.is_empty() and not cw.enabled and str(cw.get("reason", "")).contains("antimagic"), "PHB 213: no spell can be cast inside, not even by its caster")
	var pa := item_action(p, pot)
	check(not pa.is_empty() and not pa.enabled, "PHB 213: a magic item can't be used inside (a potion of healing)")
	foe.ac = 10 + to_hit
	PF.give_turn(eng, p)
	PF.all_dice(1)
	PF.d20([], 10)
	var h0: int = int(foe.hp)
	eng.execute(p.id, sword, {"targets": [foe.id]})
	PF.real_dice()
	check(int(foe.hp) == h0, "PHB 213: the +1 longsword is an ordinary one inside (10 + %d misses AC %d)" % [to_hit, int(foe.ac)])
	foe.ac = 1
	var dmg_in: int = hit_for(p, foe, sword)
	PF.give_turn(eng, w)
	PF.clear_log(eng)
	h0 = int(foe.hp)
	cast(w, "magic_missile", [foe])
	check(int(foe.hp) == h0 and log_has("can't reach"), "PHB 213: a spell aimed at a creature inside has no effect on it (Magic Missile)")
	PF.give_turn(eng, w)
	PF.all_dice(1)
	PF.d20([], 2)
	var hp_p: int = int(p.hp)
	h0 = int(foe.hp)
	var h2: int = int(foe2.hp)
	cast(w, "fireball", [], {"cell": Vector2i(14, 9)})
	PF.real_dice()
	check(int(foe.hp) == h0 and int(p.hp) == hp_p, "PHB 213: an area spell doesn't reach into the sphere")
	check(h2 - int(foe2.hp) == 8, "PHB 213: outside it burns as usual (8d6, all 1s: 8)")
	PF.give_turn(eng, w)
	PF.clear_log(eng)
	var wp: Vector2i = w.pos
	cast(w, "misty_step", [w], {"cell": Vector2i(8, 8)})
	check(w.pos == wp and log_has("teleport fails"), "PHB 213: teleporting into the sphere fails")
	var fam := PF.add_mon(eng, "owl", Vector2i(24, 14), "party")
	fam.kind = "summon"
	fam.familiar = true
	fam.pos = Vector2i(12, 10)
	eng._after_move_14(fam)
	check(eng.has_cond(fam, "banished"), "PHB 213: a creature summoned by magic winks out inside it (a familiar)")
	cl.pos = Vector2i(16, 9)
	eng._after_move_14(cl)
	check(eng.in_antimagic(foe2) and not eng.in_antimagic(p), "PHB 213: the sphere moves with the caster")
	check(not eng.has_cond(fam, "banished"), "PHB 213: the familiar comes back once the sphere has passed")
	check(eng.eff_ac(p) == ac0, "PHB 213: suppressed, not ended: outside, the items and Haste work again")
	eng.end_concentration(cl)
	check(not eng.amf_on() and not eng.in_antimagic(foe2), "PHB 213: the field ends with concentration")
	var dmg_out: int = hit_for(p, foe, sword)
	check(dmg_out == dmg_in + 1, "PHB 213: and the longsword's +1 to damage is back (%d inside, %d now)" % [dmg_in, dmg_out])

func _feeblemind() -> void:
	print("== Feeblemind (PHB 239)")
	board()
	var w := wiz(Vector2i(4, 4), 20, ["feeblemind"])
	var foe := dummy(Vector2i(10, 4))
	var foe2 := dummy(Vector2i(10, 8))
	PF.fight(eng, w)
	PF.all_dice(1)
	PF.d20([2], 2)
	var h0: int = int(foe.hp)
	check(cast(w, "feeblemind", [foe]), "PHB 239: Feeblemind, 150 ft")
	check(h0 - int(foe.hp) == 4, "PHB 239: 4d6 psychic damage (all 1s: 4)")
	check(has_eff(foe, "feeblemind"), "PHB 239: a failed INT save: its mind is shattered")
	PF.give_turn(eng, w)
	PF.all_dice(1)
	PF.d20([20], 20)
	h0 = int(foe2.hp)
	cast(w, "feeblemind", [foe2])
	check(h0 - int(foe2.hp) == 4 and not has_eff(foe2, "feeblemind"), "PHB 239: a successful save: the damage, nothing more")
	PF.real_dice()
	# On a character: the party wizard.
	board()
	var ew := wiz(Vector2i(10, 4), 20, ["feeblemind"])
	ew.team = "enemy"
	var v := wiz(Vector2i(4, 4), 20, ["magic_missile"])
	var pot: Dictionary = Inventory.add(v, "potion_healing", 1)
	var cl := caster("cleric", Vector2i(5, 5), 20, ["greater_restoration", "heal"])
	cl.coins = {"gp": 1000}
	PF.fight(eng, ew)
	PF.all_dice(1)
	PF.d20([2], 2)
	cast(ew, "feeblemind", [v])
	PF.real_dice()
	check(has_eff(v, "feeblemind"), "PHB 239: an enemy's Feeblemind takes the party wizard")
	var mm := action(v, "sp:magic_missile")
	check(not mm.is_empty() and not mm.enabled, "PHB 239: it can't cast spells")
	var pa := item_action(v, pot)
	check(not pa.is_empty() and not pa.enabled, "PHB 239: nor activate magic items (a potion of healing)")
	PF.d20([], 10)
	check(int(eng.ability_check(v, {"ability": "int", "log": false}).total) == 5, "PHB 239: Intelligence 1: an INT check is d20 - 5")
	check(int(eng.ability_check(v, {"ability": "cha", "log": false}).total) == 5, "PHB 239: Charisma 1: a CHA check too")
	check(not eng.saving_throw(v, "cha", 6, ew, {}), "PHB 239: CHA saves at -5 (10 - 5 fails DC 6)")
	check(eng.saving_throw(v, "int", 11, ew, {}) and not eng.saving_throw(v, "int", 12, ew, {}), "PHB 239: INT saves at -5, plus the proficiency (+6): 11")
	PF.real_dice()
	PF.give_turn(eng, cl)
	check(cast(cl, "greater_restoration", [v], {"opts": {"what": "ability"}}) and not has_eff(v, "feeblemind"), "PHB 239: Greater Restoration ends it")
	PF.give_turn(eng, v)
	check(action(v, "sp:magic_missile").get("enabled", false), "PHB 239: the spells come back")
	PF.give_turn(eng, ew)
	PF.all_dice(1)
	PF.d20([2], 2)
	cast(ew, "feeblemind", [v])
	PF.real_dice()
	PF.give_turn(eng, cl)
	check(has_eff(v, "feeblemind") and cast(cl, "heal", [v]) and not has_eff(v, "feeblemind"), "PHB 239: so does Heal")
	# Every 30 days a new save; only a success ends it.
	board()
	var ew2 := wiz(Vector2i(10, 4), 20, ["feeblemind"])
	ew2.team = "enemy"
	var v2 := wiz(Vector2i(4, 4), 20, ["magic_missile"])
	PF.all_dice(1)
	PF.d20([2], 2)
	cast(ew2, "feeblemind", [v2])
	check(int(eff(v2, "feeblemind").get("rounds", 0)) == 432000, "PHB 239: it lasts until the save at the end of 30 days")
	PF.d20([], 2)
	eng.pass_time(432000)
	check(has_eff(v2, "feeblemind"), "PHB 239: 30 days on, the save fails: it goes on")
	PF.d20([], 20)
	eng.pass_time(432000)
	check(not has_eff(v2, "feeblemind"), "PHB 239: the next month a success ends it")
	PF.real_dice()

func _maze() -> void:
	print("== Maze (PHB 260)")
	board()
	var w := wiz(Vector2i(4, 4), 20, ["maze"])
	var orc := dummy(Vector2i(10, 4))
	var mage := dummy(Vector2i(10, 8), "mage")
	for i in mage.get("slots_used", []).size():
		mage.slots_used[i] = int(mage.slots_max[i])   # no Counterspell
	var mino := dummy(Vector2i(10, 12), "minotaur")
	var ally := pc("rogue", Vector2i(20, 14), 20)
	PF.fight(eng, w)
	check(cast(w, "maze", [orc]), "PHB 260: Maze: no attack roll, no save")
	check(conc(w) == "maze" and eng.in_maze(orc) and int(eff(orc, "maze").get("rounds", 0)) == 100, "PHB 260: the target is banished to the labyrinth (concentration, 10 minutes)")
	check(eng.creature_at(Vector2i(10, 4)).is_empty(), "PHB 260: its space stands empty")
	PF.give_turn(eng, orc)
	PF.d20([], 20)
	eng.execute(orc.id, "escape", {})
	PF.real_dice()
	check(eng.in_maze(orc), "PHB 260: escaping takes its action and a DC 20 Intelligence check (20 - 2 = 18: still lost)")
	ally.pos = Vector2i(10, 4)
	eng.end_concentration(w)
	check(not eng.in_maze(orc) and orc.pos != Vector2i(10, 4) and eng.dist_to_cell(orc, Vector2i(10, 4)) <= 5, "PHB 260: when the spell ends it reappears in the space it left, or the nearest unoccupied one")
	PF.give_turn(eng, w)
	refill(w)
	cast(w, "maze", [mage])
	var lost: bool = eng.in_maze(mage)
	PF.give_turn(eng, mage)
	PF.d20([], 17)
	eng.execute(mage.id, "escape", {})
	PF.real_dice()
	check(lost and not eng.in_maze(mage) and mage.pos == Vector2i(10, 8), "PHB 260: a 20 (17 + 3) finds the way out, back where it vanished")
	check(conc(w) == "", "PHB 260: escaping ends the spell")
	PF.give_turn(eng, w)
	refill(w)
	cast(w, "maze", [mino])
	lost = eng.in_maze(mino)
	PF.give_turn(eng, mino)
	PF.d20([], 1)
	eng.execute(mino.id, "escape", {})
	PF.real_dice()
	check(lost and not eng.in_maze(mino), "PHB 260: a minotaur isn't fazed: out at once, whatever the roll")

func _mind_blank() -> void:
	print("== Mind Blank (PHB 259)")
	board()
	var w := wiz(Vector2i(4, 4), 20, ["mind_blank"])
	var ally := pc("rogue", Vector2i(5, 4), 20)
	var ew := wiz(Vector2i(12, 4), 20, ["mind_spike"])
	ew.team = "enemy"
	var kc := pc("cleric", Vector2i(12, 8), 17, {"cleric": {"classes": [{"id": "cleric", "level": 17, "subclass": "knowledge"}]}})
	kc.team = "enemy"
	PF.fight(eng, w)
	check(cast(w, "mind_blank", [ally]), "PHB 259: Mind Blank, touch")
	check(int(eff(ally, "mind_blank").get("rounds", 0)) == 14400, "PHB 259: 24 hours")
	var h0: int = int(ally.hp)
	eng.apply_damage(ally, [{"amount": 20, "type": "psychic"}], ew, {})
	check(int(ally.hp) == h0, "PHB 259: immune to psychic damage")
	cond(ally, "charmed", ew, 10)
	check(not eng.has_cond(ally, "charmed"), "PHB 259: immune to the charmed condition")
	PF.give_turn(eng, ew)
	PF.clear_log(eng)
	cast(ew, "mind_spike", [ally])
	check(log_has("Mind Blank turns divination aside") and not has_eff(ally, "mind_spike") and int(ally.hp) == h0, "PHB 259: immune to divination spells (Mind Spike)")
	PF.give_turn(eng, kc)
	PF.clear_log(eng)
	eng.execute(kc.id, "read_thoughts", {"targets": [ally.id]})
	check(log_has("mind is closed (Mind Blank)") and not has_eff(ally, "read_thoughts"), "PHB 259: nothing can read its thoughts (Read Thoughts)")
	PF.clear_log(eng)
	RR.ward(eng, ew, Data.spell("detect_thoughts"), {}, 2, [])
	check(log_has("Mind Blank hides their thoughts"), "PHB 259: nor sense its emotions (Detect Thoughts)")

# ---------------------------------------------------------------- 9th-level spells

func _foresight() -> void:
	print("== Foresight (PHB 244)")
	board()
	var w := wiz(Vector2i(4, 4), 20, ["foresight"])
	var ally := pc("rogue", Vector2i(5, 4), 20)
	var foe := dummy(Vector2i(6, 4))
	check(cast(w, "foresight", [ally]), "PHB 244: Foresight (a minute to cast: out of a fight)")
	check(int(eff(ally, "foresight").get("rounds", 0)) == 4800, "PHB 244: 8 hours")
	check(eng.attack_advantage(ally, foe, true) == 1, "PHB 244: advantage on attack rolls")
	check(eng.attack_advantage(foe, ally, true) == -1, "PHB 244: attack rolls against it have disadvantage")
	PF.d20([3, 17], 3)
	check(int(eng.ability_check(ally, {"ability": "str", "log": false}).roll) == 17, "PHB 244: advantage on ability checks")
	PF.d20([3, 17], 3)
	check(eng.saving_throw(ally, "str", 15, foe, {}), "PHB 244: and on saving throws")
	PF.real_dice()
	refill(w)
	PF.fight(eng, w)
	var fa := action(w, "sp:foresight")
	check(not fa.is_empty() and not fa.enabled and str(fa.get("reason", "")).contains("too long"), "PHB 202: a 1-minute casting can't be done in a fight")
	board()
	w = wiz(Vector2i(4, 4), 20, ["foresight"])
	ally = pc("rogue", Vector2i(5, 4), 20)
	dummy(Vector2i(12, 4))
	cast(w, "foresight", [ally])
	PF.clear_log(eng)
	eng.start_combat([ally.id, w.id])
	check(not ally.get("was_surprised", false) and w.get("was_surprised", false) and log_has("can't be surprised (Foresight)"), "PHB 244: it can't be surprised")

func _mass_heal() -> void:
	print("== Mass Heal (PHB 258)")
	board(30, 20)
	var cl := caster("cleric", Vector2i(10, 10), 20, ["mass_heal"])
	var hurt: Array = []
	for i in 12:
		var a := dummy(Vector2i(4 + i, 6), "orc", "party")
		a.hp = 400
		hurt.append(a)
	var und := dummy(Vector2i(4, 8), "skeleton", "party")
	und.hp = 100
	var con := dummy(Vector2i(5, 8), "animated_armor", "party")
	con.hp = 100
	cond(hurt[0], "blinded", cl, 99)
	cond(hurt[1], "deafened", cl, 99)
	eng.add_effect(hurt[2], {"name": "Sewer Plague", "disease": true, "src": "env", "rounds": 99999, "tick_cid": "none"})
	PF.fight(eng, cl)
	var before: int = 0
	for a in hurt:
		before += int(a.hp)
	check(cast(cl, "mass_heal", hurt + [und, con]), "PHB 258: Mass Heal: any number of creatures within 60 ft (14 here)")
	var after: int = 0
	for a in hurt:
		after += int(a.hp)
	check(after - before == 700, "PHB 258: 700 hit points shared among them (twelve down 100 each)")
	check(int(und.hp) == 100 and int(con.hp) == 100, "PHB 258: no effect on undead or constructs")
	check(not eng.has_cond(hurt[0], "blinded") and not eng.has_cond(hurt[1], "deafened") and not hurt[2].effects.any(func(e): return e.get("disease", false)), "PHB 258: blindness, deafness and diseases are cured")

func _meteor_swarm() -> void:
	print("== Meteor Swarm (PHB 259)")
	board(90, 30)
	var w := wiz(Vector2i(2, 15), 20, ["meteor_swarm"])
	var p1 := Vector2i(20, 6)
	var p2 := Vector2i(30, 6)
	var p3 := Vector2i(50, 22)
	var p4 := Vector2i(75, 10)
	var a := dummy(p1)
	var both := dummy(Vector2i(25, 6))
	var quick := dummy(p3)
	quick.save_bonus.dex = 40
	var d4 := dummy(Vector2i(80, 10))
	var away := dummy(Vector2i(50, 2))
	var ally := pc("paladin", Vector2i(21, 8), 20)
	PF.fight(eng, w)
	var hp0 := {}
	for o in [a, both, quick, d4, away, ally]:
		hp0[o.id] = int(o.hp)
	PF.all_dice(1)
	PF.d20([], 2)
	check(cast(w, "meteor_swarm", [], {"cell": p1, "opts": {"cells": [p2, p3, p4]}}), "PHB 259: Meteor Swarm: four points within a mile")
	PF.real_dice()
	var lost := func(o: Dictionary) -> int: return int(hp0[o.id]) - int(o.hp)
	check(lost.call(a) == 40, "PHB 259: 20d6 fire + 20d6 bludgeoning on a failed DEX save (all 1s: 40)")
	check(lost.call(both) == 40, "PHB 259: a creature in two of the spheres is hit once")
	check(lost.call(quick) == 20, "PHB 259: half on a success")
	check(lost.call(d4) == 40, "PHB 259: the fourth point's sphere too (25 ft from it)")
	check(lost.call(away) == 0, "PHB 259: nothing beyond 40 ft of every point")
	check(lost.call(ally) == 40, "PHB 259: friend or foe alike (the paladin in the blast)")

func _power_word_kill() -> void:
	print("== Power Word Kill (PHB 266)")
	board()
	var w := wiz(Vector2i(4, 4), 20, ["power_word_kill"])
	var a := dummy(Vector2i(10, 2))
	a.hp = 100
	var b := dummy(Vector2i(10, 4))
	b.hp = 101
	var c := dummy(Vector2i(10, 6))
	c.hp = 90
	c.temp_hp = 50
	var z := dummy(Vector2i(10, 8), "zombie")
	z.hp = 60
	var d := dummy(Vector2i(10, 10))
	d.hp = 50
	eng.add_effect(d, {"name": "Death Ward", "spell": "death_ward", "mods": {"death_ward": true}, "src": d.id, "rounds": 4800, "tick_cid": "none"})
	var ew := wiz(Vector2i(16, 4), 20, ["power_word_kill"])
	ew.team = "enemy"
	var v := pc("monk", Vector2i(16, 8), 20)
	v.hp = 80
	var mb := pc("rogue", Vector2i(16, 10), 20)
	mb.hp = 90
	eng.add_effect(mb, {"name": "Mind Blank", "tag": "mind_blank", "spell": "mind_blank", "mods": {"immune": ["psychic"], "cond_immune": ["charmed"]}, "src": mb.id, "rounds": 14400, "tick_cid": "none"})
	PF.fight(eng, w)
	check(cast(w, "power_word_kill", [a]) and not eng.alive(a), "PHB 266: a creature with 100 hit points or fewer dies")
	PF.give_turn(eng, w)
	refill(w)
	check(cast(w, "power_word_kill", [b]) and eng.alive(b) and int(b.hp) == 101, "PHB 266: 101 hit points: no effect")
	PF.give_turn(eng, w)
	refill(w)
	cast(w, "power_word_kill", [c])
	check(not eng.alive(c), "PHB 266: temporary hit points don't count (90 + 50 temporary: dead)")
	PF.give_turn(eng, w)
	refill(w)
	cast(w, "power_word_kill", [z])
	check(not eng.alive(z), "PHB 266, MM 316: no damage dealt, so Undead Fortitude can't save a zombie")
	PF.give_turn(eng, w)
	refill(w)
	cast(w, "power_word_kill", [d])
	check(eng.alive(d) and int(d.hp) == 50 and not has_eff(d, "death_ward"), "PHB 230: Death Ward turns it aside, and is spent")
	PF.give_turn(eng, ew)
	cast(ew, "power_word_kill", [v])
	check(bool(v.death.get("dead", false)), "PHB 266: a character dies outright (no death saving throws)")
	PF.give_turn(eng, ew)
	refill(ew)
	cast(ew, "power_word_kill", [mb])
	check(bool(mb.death.get("dead", false)), "PHB 259/266: Mind Blank is no shield (an enchantment, not a divination)")

func _time_stop() -> void:
	print("== Time Stop (PHB 298)")
	board(40, 16)
	var w := wiz(Vector2i(4, 4), 20, ["time_stop", "magic_missile", "mirror_image"])
	var foe := dummy(Vector2i(5, 4))
	var foe2 := dummy(Vector2i(20, 10))
	PF.fight(eng, w)
	PF.all_dice(2)
	check(cast(w, "time_stop", [w]), "PHB 298: Time Stop: an action")
	PF.real_dice()
	check(eng.s.has("time_stop") and int(eng.s.time_stop.get("left", 0)) == 3, "PHB 298: 1d4 + 1 turns in a row (a 2: three)")
	check(not eng.can_react(foe), "PHB 298: no time passes for anyone else: no reactions")
	PF.all_dice(3)
	PF.d20([], 10)
	eng.end_turn()
	check(eng.current().get("id", "") == w.id and log_has("Time Stop, 2 more after this"), "PHB 298: the caster's turns follow at once")
	var h0: int = int(w.hp)
	eng.move(w, Vector2i(9, 4))
	check(w.pos == Vector2i(9, 4) and int(w.hp) == h0, "PHB 298: walking away from a foe draws no opportunity attack")
	check(cast(w, "mirror_image", [w]) and eng.s.has("time_stop"), "PHB 298: a spell on itself doesn't end it (Mirror Image)")
	eng.end_turn()
	check(eng.current().get("id", "") == w.id and log_has("Time Stop, 1 more after this"), "PHB 298: the second turn")
	PF.all_dice(1)
	h0 = int(foe2.hp)
	cast(w, "magic_missile", [foe2])
	check(not eng.s.has("time_stop") and log_has("Time Stop ends"), "PHB 298: an action that affects another creature ends it (Magic Missile)")
	check(int(foe2.hp) < h0 and not str(eng.s.get("extra_turns", [])).contains(str(w.id)), "PHB 298: the missiles land; the turns left are lost")
	eng.end_turn()
	PF.real_dice()
	check(eng.current().get("id", "") != w.id, "PHB 298: then the order goes on")
	# The 1,000-ft leash.
	board(220, 6)
	var w2 := wiz(Vector2i(2, 2), 20, ["time_stop"])
	dummy(Vector2i(2, 4))
	PF.fight(eng, w2)
	PF.all_dice(3)
	cast(w2, "time_stop", [w2])
	eng.end_turn()
	PF.real_dice()
	eng.teleport(w2, Vector2i(150, 2))
	check(eng.s.has("time_stop"), "PHB 298: 740 ft from where it was cast: time still stands")
	eng.teleport(w2, Vector2i(205, 2))
	check(not eng.s.has("time_stop"), "PHB 298: more than 1,000 ft away (1,015): it ends")

func _true_resurrection() -> void:
	print("== True Resurrection (PHB 284)")
	board()
	var cl := caster("cleric", Vector2i(4, 4), 20, ["true_resurrection"])
	var rog := pc("rogue", Vector2i(5, 4), 20)
	var mk := pc("monk", Vector2i(12, 8), 20)
	var old := pc("paladin", Vector2i(3, 4), 20)
	cl.coins = {"gp": 60000}
	var now: int = int(eng.s.get("clock", 0))
	old.hp = 0
	old.death = {"s": 0, "f": 3, "stable": false, "dead": true, "died_at": now - 201 * 365 * 14400}
	var gp0: int = Inventory.wealth_cp(cl.coins)
	check(not cast(cl, "true_resurrection", [old]) and old.death.dead and Inventory.wealth_cp(cl.coins) == gp0, "PHB 284: not a creature dead more than 200 years (nothing spent)")
	rog.hp = 0
	rog.death = {"s": 0, "f": 3, "stable": false, "dead": true, "died_at": now - 150 * 365 * 14400}
	eng.add_effect(rog, {"name": "Poisoned", "cond": "poisoned", "src": "env", "rounds": 99999, "tick_cid": "none"})
	eng.add_effect(rog, {"name": "Mummy Rot", "disease": true, "src": "env", "rounds": 99999, "tick_cid": "none"})
	check(cast(cl, "true_resurrection", [rog]) and not rog.death.dead and int(rog.hp) == eng.eff_max_hp(rog), "PHB 284: dead 150 years: back to life with all its hit points")
	check(Inventory.wealth_cp(cl.coins) == gp0 - 2500000, "PHB 284: 25,000 gp of diamonds, consumed")
	check(not eng.has_cond(rog, "poisoned") and not rog.effects.any(func(e): return e.get("disease", false)), "PHB 284: poisons and diseases are gone")
	mk.hp = 0
	mk.death = {"s": 0, "f": 3, "stable": false, "dead": true, "died_at": now}
	mk.body_gone = true
	refill(cl)
	check(cast(cl, "true_resurrection", [mk], {"opts": {"cell": Vector2i(5, 5)}}) and not mk.death.dead and mk.pos == Vector2i(5, 5), "PHB 284: no body left (disintegrated): a new one forms in a space within 10 ft")
	# An hour's casting: not in a fight.
	board()
	cl = caster("cleric", Vector2i(4, 4), 20, ["true_resurrection"])
	rog = pc("rogue", Vector2i(5, 4), 20)
	dummy(Vector2i(20, 4))
	cl.coins = {"gp": 60000}
	PF.fight(eng, cl)
	rog.hp = 0
	rog.death = {"s": 0, "f": 3, "stable": false, "dead": true, "died_at": int(eng.s.get("clock", 0))}
	check(not cast(cl, "true_resurrection", [rog]) and rog.death.dead, "PHB 284: casting time 1 hour: not in combat")

func _wish() -> void:
	print("== Wish (PHB 288)")
	board()
	var w := wiz(Vector2i(4, 4), 20, ["wish", "magic_missile"])
	var ally := pc("rogue", Vector2i(5, 4), 20)
	var foe := dummy(Vector2i(12, 4))
	w.coins = {}
	PF.fight(eng, w)
	ally.hp = 40
	var s9: int = eng.slots_free(w, 9)
	var s6: int = eng.slots_free(w, 6)
	check(not eng.execute(w.id, "sp:wish", {"targets": [w.id], "opts": {"spell": "meteor_swarm"}}) and eng.slots_free(w, 9) == s9, "PHB 288: a spell of 8th level or lower only (Meteor Swarm: refused, nothing spent)")
	check(eng.execute(w.id, "sp:wish", {"targets": [w.id], "opts": {"spell": "heal"}}) and eng.slots_free(w, 9) == s9 - 1, "PHB 288: Wish duplicates a spell (the 9th-level slot spent)")
	var wa := action(w, "wish:heal")
	check(not wa.is_empty() and wa.get("enabled", false), "PHB 288: any spell, even one off its list (Heal, a cleric spell)")
	var h0: int = int(ally.hp)
	check(eng.execute(w.id, "wish:heal", {"targets": [ally.id]}) and int(ally.hp) == h0 + 70, "PHB 288: the spell simply takes effect (Heal: 70 hit points)")
	check(eng.slots_free(w, 6) == s6, "PHB 288: no slot for the spell itself")
	check(not w.get("wish_stress", false) and not w.get("wish_stress_pending", false), "PHB 288: duplicating a spell brings no stress")
	PF.give_turn(eng, w)
	check(action(w, "wish:heal").is_empty(), "the wished-for spell is cast that turn or not at all")
	eng.long_rest()
	PF.give_turn(eng, w)
	check(eng.execute(w.id, "sp:wish", {"targets": [w.id], "opts": {"spell": "forcecage"}}) and eng.execute(w.id, "wish:forcecage", {"cell": foe.pos, "opts": {"mode": "box"}}), "PHB 288: no components however costly (Forcecage's 1,500 gp of ruby dust; the wizard carries none)")
	check(eng.s.zones.any(func(z): return str(z.get("spell", "")) == "forcecage"), "PHB 288: the cage stands")
	# Its other uses, and the stress.
	board()
	w = wiz(Vector2i(4, 4), 20, ["wish", "magic_missile"])
	ally = pc("rogue", Vector2i(5, 4), 20)
	var mk := pc("monk", Vector2i(6, 4), 20)
	var ew := wiz(Vector2i(16, 4), 20, ["fireball", "mind_spike"])
	ew.team = "enemy"
	PF.fight(eng, w)
	ally.hp = 10
	cond(ally, "charmed", ew, 99)
	eng.add_effect(ally, {"name": "Curse", "curse": true, "src": ew.id, "rounds": 99999, "tick_cid": "none"})
	mk.hp = 20
	PF.all_dice(1)
	Dice.fix(100, 34)
	check(eng.execute(w.id, "sp:wish:heal", {"targets": [ally.id, mk.id]}), "PHB 288: Wish: heal up to twenty creatures it can see")
	check(int(ally.hp) == eng.eff_max_hp(ally) and int(mk.hp) == eng.eff_max_hp(mk), "PHB 288: they regain all their hit points")
	check(not eng.has_cond(ally, "charmed") and not ally.effects.any(func(e): return e.get("curse", false)), "PHB 288: and everything Greater Restoration ends, ends (a charm and a curse)")
	check(eng.ability_mod(w, "str") == -4 and int(eff(w, "wish_weak").get("rounds", 0)) == 2 * 14400, "PHB 289: the stress: Strength 3 for 2d4 days (all 1s: 2)")
	check(not w.get("no_wish", false), "PHB 289: 34 on the d100: the power stays")
	var hp_w: int = int(w.hp)
	PF.give_turn(eng, w)
	w.resist = (w.get("resist", []) as Array) + ["necrotic"]
	cast(w, "magic_missile", [ew], {"slot": 3})
	check(hp_w - int(w.hp) == 3 and log_has("strain of Wish"), "PHB 289: each spell after it: 1d10 necrotic per spell level, which nothing reduces (3rd level, all 1s, resistant: 3)")
	eng.long_rest()
	PF.give_turn(eng, w)
	hp_w = int(w.hp)
	cast(w, "magic_missile", [ew], {"slot": 1})
	check(int(w.hp) == hp_w and not w.get("wish_stress", false), "PHB 289: a long rest ends the strain")
	check(eng.ability_mod(w, "str") == -4, "PHB 289: the Strength of 3 keeps its days")
	PF.give_turn(eng, w)
	Dice.fix(100, 34)
	check(eng.execute(w.id, "sp:wish:resist", {"targets": [ally.id], "opts": {"dtype": "fire"}}), "PHB 288: Wish: resistance for up to ten creatures")
	check("fire" in ally.resist and "fire" in ally.get("legend", {}).get("wish_resist", []), "PHB 288: to one damage type, for good (kept on the sheet)")
	var again := PF.add_pc(eng, PF.sheet("rogue", 20, {"rogue": {"legend": {"wish_resist": ["fire"]}}}), Vector2i(14, 12))
	check("fire" in again.resist, "PHB 288: a character rebuilt from the sheet keeps it")
	eng.long_rest()
	PF.give_turn(eng, w)
	Dice.fix(100, 34)
	check(eng.execute(w.id, "sp:wish:immunity", {"targets": [ally.id], "opts": {"spell": "mind_spike"}}), "PHB 288: Wish: immunity to one spell for up to ten creatures")
	check(int(eff(ally, "wish_immunity").get("rounds", 0)) == 4800, "PHB 288: for 8 hours")
	PF.give_turn(eng, ew)
	PF.clear_log(eng)
	h0 = int(ally.hp)
	cast(ew, "mind_spike", [ally])
	check(int(ally.hp) == h0 and log_has("immune to Mind Spike (Wish)"), "PHB 288: the spell can't touch it")
	eng.long_rest()
	PF.give_turn(eng, w)
	Dice.fix(100, 33)
	eng.execute(w.id, "sp:wish:other", {"targets": [w.id]})
	check(w.get("no_wish", false) and w.get("legend", {}).get("no_wish", false), "PHB 289: 33 or less on the d100: never again (kept on the sheet)")
	eng.long_rest()
	PF.give_turn(eng, w)
	var wsh := action(w, "sp:wish")
	check(not wsh.is_empty() and not wsh.enabled and str(wsh.get("reason", "")).contains("never"), "PHB 289: Wish can't be cast any more")
	PF.real_dice()
