extends Node
## Combat RAW test plan, chat 4: concentration, the bonus-action spell rule, reactions, rituals, and the party's
## cantrips and 1st-level spells with exact numbers (2014 PHB, XGtE for Absorb Elements and Toll the Dead).
## Uses tests/helpers/party_fixture.gd and fixed dice.
## Run: Godot --headless --path . res://tests/raw_spells1_test.tscn   (exit code 1 on failure)
##
## Known simplifications, not asserted here:
## - Command doesn't check that the target understands the caster's language.
## - Disguise Self has no combat effect: the slot is spent and the DM resolves it.
## - Charm Person ends on damage from the caster's side. A harmful act without damage doesn't end it.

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
	_conc_one()
	_conc_damage()
	_conc_ends()
	_bonus_rule()
	_shield()
	_rituals()
	_fire_bolt()
	_toll()
	_sacred_flame()
	_guidance()
	_magic_missile()
	_mage_armor()
	_sleep()
	_burning_hands()
	_thunderwave()
	_absorb()
	_familiar()
	_bless()
	_healing()
	_guiding_bolt()
	_inflict()
	_command()
	_sanctuary()
	_charm()
	_disguise()
	_shield_of_faith()
	_divine_favor()
	_duel()
	_heroism()
	_searing()
	PF.real_dice()
	print("raw_spells1_test: %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ---------------------------------------------------------------- helpers

func dummy(at: Vector2i, team := "enemy", mid := "goblin") -> Dictionary:
	var m := PF.add_mon(eng, mid, at, team)
	m.max_hp = 999
	m.hp = 999
	m.ac = 10
	m.save_bonus = {"str": 0, "dex": 0, "con": 0, "int": 0, "wis": 0, "cha": 0}
	return m

## A party member with `spells` added to their first casting entry that has slots to spend on them.
func pc(role: String, level: int, at: Vector2i, spells: Array = [], opts := {}) -> Dictionary:
	var c := PF.add_pc(eng, PF.sheet(role, level, opts), at)
	for sid in spells:
		var known := false
		for e in c.casting:
			if sid in e.get("spells", []) or sid in e.get("at_will", []):
				known = true
		if not known:
			for e in c.casting:
				if str(e["class"]) in ["artificer", "wizard", "cleric", "paladin"]:
					e.spells.append(sid)
					break
	return c

func cast(c: Dictionary, sid: String, targets: Array = [], extra := {}) -> bool:
	var p := {"targets": targets.map(func(t): return t.id)}
	p.merge(extra, true)
	return eng.execute(c.id, "sp:" + sid, p)

func action(c: Dictionary, aid: String) -> Dictionary:
	for a in eng.get_actions(c):
		if str(a.id) == aid:
			return a
	return {}

func usable(c: Dictionary, aid: String) -> bool:
	var a := action(c, aid)
	return not a.is_empty() and bool(a.enabled)

func lost(t: Dictionary, f: Callable) -> int:
	var before: int = int(t.hp)
	f.call()
	return before - int(t.hp)

func has_fx(t: Dictionary, spell: String) -> bool:
	return t.effects.any(func(e): return str(e.get("spell", "")) == spell)

func conc(c: Dictionary) -> String:
	return str(c.conc.get("spell", ""))

func hurt(t: Dictionary, amount: int, src: Dictionary = {}, type := "force") -> void:
	eng.apply_damage(t, [{"amount": amount, "type": type}], src)

# ---------------------------------------------------------------- concentration (PHB p.203)

func _conc_one() -> void:
	print("== Concentration: one spell at a time (PHB 203)")
	eng = PF.engine()
	var cle := pc("cleric", 3, Vector2i(5, 5), ["shield_of_faith"])
	var ally := pc("rogue", 3, Vector2i(6, 5))
	dummy(Vector2i(20, 14))
	PF.fight(eng, cle)
	check(cast(cle, "bless", [ally]) and conc(cle) == "bless", "PHB 203: Bless starts concentration")
	check(has_fx(ally, "bless"), "the ally is blessed")
	PF.give_turn(eng, cle)
	check(cast(cle, "shield_of_faith", [ally]), "a second concentration spell is cast")
	check(conc(cle) == "shield_of_faith", "PHB 203: the new spell is the one concentrated on")
	check(not has_fx(ally, "bless"), "PHB 203: the first spell ended with its effects")
	check(has_fx(ally, "shield_of_faith"), "PHB 203: the second is up")
	PF.give_turn(eng, cle)
	check(cast(cle, "cure_wounds", [ally]) and conc(cle) == "shield_of_faith", "PHB 203: a spell without concentration leaves it alone")

func _conc_damage() -> void:
	print("== Concentration: damage (PHB 203)")
	eng = PF.engine()
	var cle := pc("cleric", 3, Vector2i(5, 5))
	var ally := pc("rogue", 3, Vector2i(6, 5))
	var foe := dummy(Vector2i(20, 14))
	PF.fight(eng, cle)
	cle.max_hp = 500
	cle.hp = 500
	cle.save_bonus.con = 0
	cast(cle, "bless", [ally])
	eng.remove_effects_where(cle, func(e): return str(e.get("spell", "")) == "bless")
	for row in [[1, 10], [19, 10], [21, 10], [22, 11], [31, 15], [40, 20]]:
		cle.conc = {"spell": "bless", "name": "Bless"}
		PF.d20([], int(row[1]))
		hurt(cle, int(row[0]), foe)
		check(conc(cle) == "bless", "PHB 203: %d damage, a save of %d keeps it" % [row[0], row[1]])
		PF.d20([], int(row[1]) - 1)
		hurt(cle, int(row[0]), foe)
		check(conc(cle) == "", "PHB 203: %d damage, a save of %d loses it (DC %d)" % [row[0], int(row[1]) - 1, row[1]])
	cle.conc = {"spell": "bless", "name": "Bless"}
	PF.clear_log(eng)
	PF.d20([], 15)
	hurt(cle, 6, foe)
	hurt(cle, 6, foe)
	check(PF.log_text(eng).count("must maintain concentration") == 2, "PHB 203: two sources of damage ask for two saves")
	PF.clear_log(eng)
	eng.apply_damage(cle, [{"amount": 14, "type": "fire"}, {"amount": 14, "type": "cold"}], foe)
	check(PF.log_text(eng).count("must maintain concentration (DC 14)") == 1, "PHB 203: one source with two damage types is one save, on the total (DC 14)")
	PF.clear_log(eng)
	cle.temp_hp = 40
	hurt(cle, 30, foe)
	check(PF.log_text(eng).contains("(DC 15)"), "PHB 203: damage taken by temporary hit points still asks for the save")
	cle.temp_hp = 0
	PF.clear_log(eng)
	cle.resist = ["cold"]
	hurt(cle, 50, foe, "cold")
	check(PF.log_text(eng).contains("(DC 12)"), "PHB 203: the DC uses the damage actually taken (50 cold, resisted: 25, DC 12)")
	cle.resist = []
	cle.immune = ["poison"]
	PF.clear_log(eng)
	hurt(cle, 20, foe, "poison")
	check(not PF.log_text(eng).contains("concentration"), "PHB 203: no damage taken, no save")
	PF.real_dice()

func _conc_ends() -> void:
	print("== Concentration: incapacitated or killed (PHB 203)")
	eng = PF.engine()
	var cle := pc("cleric", 3, Vector2i(5, 5))
	var ally := pc("rogue", 3, Vector2i(6, 5))
	var foe := dummy(Vector2i(20, 14))
	PF.fight(eng, cle)
	for cond in ["incapacitated", "paralyzed", "stunned", "unconscious", "petrified"]:
		PF.give_turn(eng, cle)
		cle.slots_used = [0, 0, 0, 0, 0, 0, 0, 0, 0]
		check(cast(cle, "bless", [ally]) and has_fx(ally, "bless"), "Bless is up")
		var e: Dictionary = eng.add_effect(cle, {"name": "Test " + cond, "cond": cond, "src": foe.id, "rounds": 9, "tick_cid": "none"})
		check(conc(cle) == "" and not has_fx(ally, "bless"), "PHB 203: %s ends concentration and the spell" % cond)
		cle.effects = []
	PF.give_turn(eng, cle)
	cle.slots_used = [0, 0, 0, 0, 0, 0, 0, 0, 0]
	cast(cle, "bless", [ally])
	eng.add_effect(cle, {"name": "Poisoned", "cond": "poisoned", "src": foe.id, "rounds": 9, "tick_cid": "none"})
	check(conc(cle) == "bless", "PHB 203: a condition that doesn't incapacitate leaves it")
	PF.d20([], 20)
	hurt(cle, int(cle.hp), foe)
	check(int(cle.hp) <= 0 and conc(cle) == "" and not has_fx(ally, "bless"), "PHB 203: dropping to 0 hit points ends it, whatever the die says")
	cle.hp = 10
	cle.effects = []
	cle.death = {"s": 0, "f": 0, "stable": false, "dead": false}
	PF.give_turn(eng, cle)
	cle.slots_used = [0, 0, 0, 0, 0, 0, 0, 0, 0]
	cast(cle, "bless", [ally])
	hurt(cle, 999, foe)
	check(bool(cle.death.dead) and conc(cle) == "" and not has_fx(ally, "bless"), "PHB 203: death ends it")
	PF.real_dice()

# ---------------------------------------------------------------- bonus-action spells (PHB p.202)

func _bonus_rule() -> void:
	print("== Bonus-action spells (PHB 202)")
	eng = PF.engine()
	var cle := pc("cleric", 3, Vector2i(5, 5))
	var ally := pc("rogue", 3, Vector2i(6, 5))
	var foe := dummy(Vector2i(8, 5))
	PF.fight(eng, cle)
	ally.hp = 5
	check(cast(cle, "healing_word", [ally]) and int(cle.turn.bonus) == 0 and int(cle.turn.action) == 1, "PHB 202: Healing Word takes the bonus action only")
	check(not usable(cle, "sp:guiding_bolt"), "PHB 202: after Healing Word, no 1st-level action spell (Guiding Bolt)")
	check(not usable(cle, "sp:cure_wounds"), "PHB 202: after Healing Word, no Cure Wounds")
	var slots: int = eng.slots_free(cle, 1)
	check(not cast(cle, "cure_wounds", [ally]) and eng.slots_free(cle, 1) == slots and int(cle.turn.action) == 1, "PHB 202: trying anyway spends neither the slot nor the action")
	check(usable(cle, "sp:sacred_flame"), "PHB 202: after Healing Word, an action cantrip is allowed")
	check(cast(cle, "sacred_flame", [foe]) and int(cle.turn.action) == 0, "PHB 202: Healing Word + Sacred Flame in one turn")

	PF.give_turn(eng, cle)
	check(cast(cle, "sacred_flame", [foe]), "a cantrip first")
	check(usable(cle, "sp:healing_word") and cast(cle, "healing_word", [ally]), "PHB 202: an action cantrip, then Healing Word")

	PF.give_turn(eng, cle)
	check(cast(cle, "cure_wounds", [ally]), "a leveled action spell first")
	check(not usable(cle, "sp:healing_word"), "PHB 202: after a 1st-level action spell, no Healing Word")

	PF.give_turn(eng, cle)
	check(usable(cle, "sp:healing_word") and usable(cle, "sp:cure_wounds"), "PHB 202: a new turn clears it")
	check(eng.execute(cle.id, "dodge", {}) and usable(cle, "sp:healing_word"), "PHB 202: an action that isn't a spell doesn't block Healing Word")

func _shield() -> void:
	print("== Shield (PHB 275)")
	eng = PF.engine()
	var wiz := pc("wizard", 3, Vector2i(5, 5))
	var gob := dummy(Vector2i(6, 5))
	PF.fight(eng, gob)
	wiz.turn = eng.new_turn(wiz)
	wiz.turn.reaction = true
	var ac: int = eng.eff_ac(wiz)
	var atk := {"id": "t", "name": "Test blade", "melee": true, "to_hit": 5, "reach": 5, "damage": [{"dice": "1d6", "type": "slashing"}]}
	PF.all_dice(3)
	PF.d20([ac - 5 + 1])
	var slots: int = eng.slots_free(wiz, 1)
	var dmg := lost(wiz, func(): eng._attack_with(gob, wiz, atk, {}))
	check(dmg == 0, "PHB 275: Shield turns the triggering hit into a miss")
	check(eng.slots_free(wiz, 1) == slots - 1, "PHB 275: it costs a 1st-level slot")
	check(not bool(wiz.turn.reaction), "PHB 275: it costs the reaction")
	check(eng.eff_ac(wiz) == ac + 5, "PHB 275: +5 AC")
	PF.d20([ac - 5 + 2])
	check(lost(wiz, func(): eng._attack_with(gob, wiz, atk, {})) == 0, "PHB 275: the +5 holds against later attacks")
	var mm := {"id": "magic_missile", "level": 1}
	PF.clear_log(eng)
	check(lost(wiz, func(): eng._sp_magic_missile(gob, mm, {"darts": 3}, [wiz], {"upl": 0, "slot": 1})) == 0, "PHB 275: Shield blocks Magic Missile")
	eng.tick_effects(gob.id, "start")
	eng.tick_effects(gob.id, "end")
	check(eng.eff_ac(wiz) == ac + 5, "PHB 275: it lasts through other creatures' turns")
	PF.give_turn(eng, wiz)
	check(eng.eff_ac(wiz) == ac, "PHB 275: it ends at the start of the caster's next turn")

	eng = PF.engine()
	wiz = pc("wizard", 3, Vector2i(5, 5))
	gob = dummy(Vector2i(8, 5))
	PF.fight(eng, gob)
	wiz.turn = eng.new_turn(wiz)
	wiz.turn.reaction = true
	PF.all_dice(3)
	check(lost(wiz, func(): eng._sp_magic_missile(gob, mm, {"darts": 3}, [wiz], {"upl": 0, "slot": 1})) == 0 and not bool(wiz.turn.reaction), "PHB 275: being targeted by Magic Missile is a trigger of its own")
	PF.real_dice()

func _rituals() -> void:
	print("== Rituals (PHB 201)")
	eng = PF.engine()
	var wiz := pc("wizard", 5, Vector2i(5, 5), [], {"wizard": {"spellbook": ["shield", "detect_magic", "magic_missile", "sleep"], "spells": {"wizard": ["shield"], "artificer": []}}})
	var a := action(wiz, "rit:detect_magic")
	check(not a.is_empty() and bool(a.enabled), "PHB 114: a wizard casts a ritual from the spellbook without preparing it")
	var sp: Dictionary = Data.spell("detect_magic")
	check(eng.action_cast_seconds(a, sp) == eng.cast_seconds(sp) + 600, "PHB 201: a ritual takes 10 minutes longer")
	var before: Array = wiz.slots_used.duplicate()
	check(eng.execute(wiz.id, "rit:detect_magic", {}), "the ritual is cast")
	check(wiz.slots_used == before, "PHB 201: a ritual uses no slot")
	check(conc(wiz) == "detect_magic", "PHB 201: a concentration ritual is concentrated on")
	check(action(wiz, "rit:shield").is_empty(), "PHB 201: only spells with the ritual tag")
	var foe := dummy(Vector2i(8, 5))
	PF.fight(eng, wiz)
	check(not usable(wiz, "rit:detect_magic") or str(action(wiz, "rit:detect_magic").get("cost", "")) == "long", "PHB 201: a ritual is too slow for a fight (not castable as one action)")
	PF.give_turn(eng, wiz)
	check(not eng.execute(wiz.id, "rit:detect_magic", {}) or int(wiz.turn.action) == 1, "PHB 201: trying it in a fight doesn't resolve as an action")
	eng.s.combatants.erase(foe.id)

# ---------------------------------------------------------------- cantrips

func _fire_bolt() -> void:
	print("== Fire Bolt (PHB 242)")
	for row in [[1, 1], [4, 1], [5, 2], [11, 3], [17, 4]]:
		eng = PF.engine()
		var wiz := pc("wizard", int(row[0]), Vector2i(5, 5), ["fire_bolt"])
		var t := dummy(Vector2i(10, 5))
		PF.fight(eng, wiz)
		PF.all_dice(4)
		PF.d20([15])
		var d := lost(t, func(): cast(wiz, "fire_bolt", [t]))
		check(d == 4 * int(row[1]), "PHB 242: Fire Bolt at character level %d deals %dd10 (got %d)" % [row[0], row[1], d])
	eng = PF.engine()
	var w := pc("wizard", 1, Vector2i(5, 5), ["fire_bolt"])
	var g := dummy(Vector2i(10, 5))
	PF.fight(eng, w)
	PF.all_dice(4)
	PF.d20([20])
	check(lost(g, func(): cast(w, "fire_bolt", [g])) == 8, "PHB 196: a critical Fire Bolt rolls 2d10")
	PF.give_turn(eng, w)
	g.ac = 40
	PF.d20([10])
	check(lost(g, func(): cast(w, "fire_bolt", [g])) == 0, "PHB 242: a miss deals nothing")
	PF.real_dice()

func _toll() -> void:
	print("== Toll the Dead (XGtE 169)")
	eng = PF.engine()
	var cle := pc("cleric", 3, Vector2i(5, 5))
	var t := dummy(Vector2i(10, 5))
	PF.fight(eng, cle)
	Dice.unrig()
	Dice.fix(8, 8)
	Dice.fix(12, 12)
	Dice.fix(20, 1)
	check(lost(t, func(): cast(cle, "toll_the_dead", [t])) == 8, "XGtE 169: 1d8 against a creature at full hit points")
	PF.give_turn(eng, cle)
	check(lost(t, func(): cast(cle, "toll_the_dead", [t])) == 12, "XGtE 169: 1d12 against a creature missing hit points")
	PF.give_turn(eng, cle)
	Dice.fix(20, 20)
	check(lost(t, func(): cast(cle, "toll_the_dead", [t])) == 0, "XGtE 169: a successful WIS save takes nothing")
	PF.real_dice()

func _sacred_flame() -> void:
	print("== Sacred Flame (PHB 272)")
	eng = PF.engine()
	var cle := pc("cleric", 3, Vector2i(5, 5))
	var t := dummy(Vector2i(10, 5))
	PF.fight(eng, cle)
	PF.all_dice(6)
	PF.d20([], 1)
	check(lost(t, func(): cast(cle, "sacred_flame", [t])) == 6, "PHB 272: a failed DEX save takes 1d8")
	PF.give_turn(eng, cle)
	PF.d20([], 20)
	check(lost(t, func(): cast(cle, "sacred_flame", [t])) == 0, "PHB 272: a successful save takes nothing")
	var dc: int = int(action(cle, "sp:sacred_flame").dc)
	PF.give_turn(eng, cle)
	t.cover = 5
	check(eng.cover_bonus(t) == 5, "fixture: the target has three-quarters cover")
	PF.d20([], dc - 1)
	check(lost(t, func(): cast(cle, "sacred_flame", [t])) == 6, "PHB 272: the target gains no benefit from cover on this save")
	PF.real_dice()

func _guidance() -> void:
	print("== Guidance (PHB 248)")
	eng = PF.engine()
	var cle := pc("cleric", 3, Vector2i(5, 5))
	var ally := pc("rogue", 3, Vector2i(6, 5))
	dummy(Vector2i(20, 14))
	PF.fight(eng, cle)
	check(cast(cle, "guidance", [ally]) and conc(cle) == "guidance" and eng.has_tag(ally, "guidance"), "PHB 248: Guidance on an ally in touch, with concentration")
	PF.all_dice(4)
	check(eng.guidance_bonus(ally) == 4, "PHB 248: +1d4 to one ability check")
	check(not eng.has_tag(ally, "guidance") and conc(cle) == "", "PHB 248: the spell ends once the die is used")
	check(eng.guidance_bonus(ally) == 0, "PHB 248: the next check gets nothing")
	PF.give_turn(eng, cle)
	cast(cle, "guidance", [ally])
	var s0: int = int(ally.save_bonus.wis)
	PF.d20([], 10)
	check(eng.saving_throw(ally, "wis", 10 + s0 + 1, {}) == false, "PHB 248: Guidance doesn't touch saving throws")
	PF.real_dice()

# ---------------------------------------------------------------- wizard spells

func _magic_missile() -> void:
	print("== Magic Missile (PHB 257)")
	eng = PF.engine()
	var wiz := pc("wizard", 5, Vector2i(5, 5))
	var a := dummy(Vector2i(10, 5))
	var b := dummy(Vector2i(10, 7))
	PF.fight(eng, wiz)
	PF.all_dice(3)
	PF.d20([], 1)
	check(lost(a, func(): cast(wiz, "magic_missile", [a], {"slot": 1})) == 12, "PHB 257: three darts of 1d4+1, no attack roll (a d20 of 1 doesn't matter)")
	PF.give_turn(eng, wiz)
	check(lost(a, func(): cast(wiz, "magic_missile", [a], {"slot": 2})) == 16, "PHB 257: a 2nd-level slot adds a dart")
	PF.give_turn(eng, wiz)
	var b0: int = int(b.hp)
	check(lost(a, func(): cast(wiz, "magic_missile", [a, a, b], {"slot": 1})) == 8 and b0 - int(b.hp) == 4, "PHB 257: the darts can be split between creatures")
	PF.give_turn(eng, wiz)
	a.conc = {"spell": "bless", "name": "Bless"}
	PF.d20([], 20)
	PF.clear_log(eng)
	cast(wiz, "magic_missile", [a], {"slot": 1})
	check(PF.log_text(eng).count("must maintain concentration") == 3, "PHB 203: each dart is its own source of damage: three saves")
	PF.real_dice()

func _mage_armor() -> void:
	print("== Mage Armor (PHB 256)")
	eng = PF.engine()
	var wiz := pc("wizard", 3, Vector2i(5, 5), ["mage_armor"])
	var bare := pc("rogue", 3, Vector2i(6, 5), [], {"rogue": {"equipment": {"armor": "", "shield": false, "weapons": ["rapier"], "weapon_bonus": 0, "armor_bonus": 0}}})
	var shielded := pc("rogue", 3, Vector2i(5, 6), [], {"rogue": {"equipment": {"armor": "", "shield": true, "weapons": ["rapier"], "weapon_bonus": 0, "armor_bonus": 0}}})
	var mail := pc("paladin", 3, Vector2i(4, 5))
	dummy(Vector2i(20, 14))
	PF.fight(eng, wiz)
	var dex: int = int(bare.mods.dex)
	check(cast(wiz, "mage_armor", [bare]) and eng.eff_ac(bare) == 13 + dex, "PHB 256: base AC 13 + DEX")
	check(conc(wiz) == "", "PHB 256: no concentration")
	PF.give_turn(eng, wiz)
	check(cast(wiz, "mage_armor", [shielded]) and eng.eff_ac(shielded) == 15 + int(shielded.mods.dex), "PHB 256: a shield still adds +2")
	PF.give_turn(eng, wiz)
	wiz.slots_used = [0, 0, 0, 0, 0, 0, 0, 0, 0]
	var mac: int = eng.eff_ac(mail)
	cast(wiz, "mage_armor", [mail])
	check(eng.eff_ac(mail) == mac and not has_fx(mail, "mage_armor"), "PHB 256: nothing on a creature wearing armor")
	bare.armored = true
	bare.ac = 11 + dex
	check(eng.eff_ac(bare) == 11 + dex, "PHB 256: the spell ends if the target dons armor")

func _sleep() -> void:
	print("== Sleep (PHB 276)")
	eng = PF.engine()
	var wiz := pc("wizard", 3, Vector2i(2, 2), ["sleep"])
	var a := dummy(Vector2i(12, 8))
	var b := dummy(Vector2i(13, 8))
	var c := dummy(Vector2i(12, 9))
	var z := dummy(Vector2i(13, 9), "enemy", "zombie")
	var far := dummy(Vector2i(22, 2))
	PF.fight(eng, wiz)
	a.hp = 7
	b.hp = 9
	c.hp = 20
	z.hp = 3
	far.hp = 1
	PF.all_dice(4)
	check(cast(wiz, "sleep", [], {"cell": Vector2i(12, 8), "slot": 1}), "Sleep is cast")
	check(eng.has_cond(a, "unconscious"), "PHB 276: 5d8 (20): the lowest hit points first (7)")
	check(eng.has_cond(b, "unconscious"), "PHB 276: then the next (9, 16 of 20 used)")
	check(not eng.has_cond(c, "unconscious"), "PHB 276: a creature with more hit points than what is left stays awake (20 > 4)")
	check(not eng.has_cond(z, "unconscious"), "PHB 276: undead are unaffected")
	check(not eng.has_cond(far, "unconscious"), "PHB 276: nothing outside the 20-ft radius")
	PF.give_turn(eng, wiz)
	cast(wiz, "sleep", [], {"cell": Vector2i(12, 8), "slot": 2})
	check(eng.has_cond(c, "unconscious"), "PHB 276: a 2nd-level slot is 7d8 (28): 20 hit points fit, and sleepers cost nothing")
	hurt(a, 1, wiz)
	check(not eng.has_cond(a, "unconscious"), "PHB 276: damage wakes the sleeper")

	print("== Sleep: shaking awake")
	var helper := dummy(Vector2i(14, 8))
	eng.s.order.append(helper.id)
	PF.give_turn(eng, helper)
	check(usable(helper, "wake"), "PHB 276: a creature beside a sleeper can use an action to wake it")
	check(eng.execute(helper.id, "wake", {"targets": [b.id]}), "the sleeper is shaken")
	check(not eng.has_cond(b, "unconscious") and int(helper.turn.action) == 0, "PHB 276: it wakes, and the action is spent")
	var lone := dummy(Vector2i(2, 14))
	PF.give_turn(eng, lone)
	check(action(lone, "wake").is_empty(), "no Wake action with no sleeper in reach")
	PF.give_turn(eng, helper)
	b.effects = []
	eng.add_effect(b, {"name": "Down", "cond": "unconscious", "src": wiz.id, "rounds": 9, "tick_cid": "none"})
	c.effects = []
	check(not eng.execute(helper.id, "wake", {"targets": [b.id]}) and eng.has_cond(b, "unconscious"), "PHB 276: shaking doesn't end unconsciousness from another cause")

	print("== Sleep: elves")
	eng = PF.engine()
	wiz = pc("wizard", 3, Vector2i(2, 2), ["sleep"])
	var elf := pc("monk", 3, Vector2i(12, 8))
	PF.fight(eng, wiz)
	elf.hp = 5
	PF.all_dice(8)
	cast(wiz, "sleep", [], {"cell": Vector2i(12, 8), "slot": 1})
	check(not eng.has_cond(elf, "unconscious"), "PHB 23: Fey Ancestry: magic can't put an elf to sleep")
	PF.real_dice()

func _burning_hands() -> void:
	print("== Burning Hands (PHB 220)")
	for row in [[1, 1, 12], [1, 20, 6], [2, 1, 16], [2, 20, 8]]:
		eng = PF.engine()
		var wiz := pc("wizard", 3, Vector2i(5, 5), ["burning_hands"])
		var t := dummy(Vector2i(7, 5))
		var far := dummy(Vector2i(12, 5))
		PF.fight(eng, wiz)
		PF.all_dice(4)
		PF.d20([], int(row[1]))
		var d := lost(t, func(): cast(wiz, "burning_hands", [], {"cell": Vector2i(7, 5), "slot": int(row[0])}))
		check(d == int(row[2]), "PHB 220: slot %d, %s: %d fire (got %d)" % [row[0], "failed save" if int(row[1]) == 1 else "half on a save", row[2], d])
		check(int(far.hp) == 999, "PHB 220: nothing beyond the 15-ft cone")
	PF.real_dice()

func _thunderwave() -> void:
	print("== Thunderwave (PHB 282)")
	for row in [[1, 1, 8], [1, 20, 4], [2, 1, 12], [2, 20, 6]]:
		eng = PF.engine()
		var wiz := pc("wizard", 3, Vector2i(5, 5), ["thunderwave"])
		var t := dummy(Vector2i(6, 5))
		PF.fight(eng, wiz)
		PF.all_dice(4)
		PF.d20([], int(row[1]))
		var d := lost(t, func(): cast(wiz, "thunderwave", [], {"cell": Vector2i(6, 5), "slot": int(row[0])}))
		check(d == int(row[2]), "PHB 282: slot %d, %s: %d thunder (got %d)" % [row[0], "failed save" if int(row[1]) == 1 else "half on a save", row[2], d])
		if int(row[1]) == 1:
			check(t.pos == Vector2i(8, 5), "PHB 282: a failed save is pushed 10 ft")
		else:
			check(t.pos == Vector2i(6, 5), "PHB 282: a successful save isn't pushed")
	PF.real_dice()

func _absorb() -> void:
	print("== Absorb Elements (XGtE 150)")
	eng = PF.engine()
	var wiz := pc("wizard", 3, Vector2i(5, 5), ["absorb_elements"], {"wizard": {"spells": {"wizard": ["absorb_elements"], "artificer": []}}})
	var gob := dummy(Vector2i(6, 5))
	PF.fight(eng, gob)
	wiz.max_hp = 200
	wiz.hp = 200
	wiz.turn = eng.new_turn(wiz)
	wiz.turn.reaction = true
	var slots: int = eng.slots_free(wiz, 1)
	PF.all_dice(4)
	check(lost(wiz, func(): hurt(wiz, 20, gob, "fire")) == 10, "XGtE 150: resistance to the triggering damage itself (20 fire: 10)")
	check(eng.slots_free(wiz, 1) == slots - 1 and not bool(wiz.turn.reaction), "XGtE 150: a slot and the reaction")
	check(lost(wiz, func(): hurt(wiz, 9, gob, "fire")) == 4, "XGtE 150: resistance lasts for later damage of that type")
	check(lost(wiz, func(): hurt(wiz, 9, gob, "cold")) == 9, "XGtE 150: and only that type")
	eng.tick_effects(gob.id, "end")
	PF.give_turn(eng, wiz)
	check(lost(wiz, func(): hurt(wiz, 9, {}, "fire")) == 9, "XGtE 150: the resistance ends at the start of the caster's next turn")
	var atk := {"id": "t", "name": "Test blade", "melee": true, "to_hit": 9, "reach": 5, "damage": [{"dice": "1d6", "type": "slashing"}]}
	PF.d20([], 15)
	check(lost(gob, func(): eng._attack_with(wiz, gob, atk, {})) == 8, "XGtE 150: the first melee hit on that turn adds 1d6 fire")
	check(lost(gob, func(): eng._attack_with(wiz, gob, atk, {})) == 4, "XGtE 150: only the first one")

	eng = PF.engine()
	wiz = pc("wizard", 3, Vector2i(5, 5), ["absorb_elements"], {"wizard": {"spells": {"wizard": ["absorb_elements"], "artificer": []}}})
	gob = dummy(Vector2i(6, 5))
	PF.fight(eng, gob)
	wiz.max_hp = 200
	wiz.hp = 200
	wiz.turn = eng.new_turn(wiz)
	wiz.turn.reaction = true
	PF.all_dice(4)
	hurt(wiz, 20, gob, "fire")
	PF.give_turn(eng, wiz)
	eng.tick_effects(wiz.id, "end")
	PF.give_turn(eng, wiz)
	PF.d20([], 15)
	check(lost(gob, func(): eng._attack_with(wiz, gob, atk, {})) == 4, "XGtE 150: with no melee hit on that turn, the charge is gone by the turn after")
	PF.real_dice()

func _familiar() -> void:
	print("== Find Familiar (PHB 240)")
	eng = PF.engine()
	var wiz := pc("wizard", 3, Vector2i(5, 5), ["find_familiar"])
	Inventory.ensure(wiz)
	wiz.coins = {"gp": 30}
	check(cast(wiz, "find_familiar", [], {"cell": Vector2i(6, 5), "opts": {"form": "owl"}}), "Find Familiar is cast outside a fight")
	var fams := func() -> Array: return eng.all_combatants().filter(func(o): return o.id != wiz.id and str(o.get("summoner", "")) == str(wiz.id) and not o.dead)
	check(fams.call().size() == 1, "PHB 240: a familiar appears")
	check(Inventory.wealth_cp(wiz.coins) == 2000, "PHB 240: 10 gp of materials are used up")
	cast(wiz, "find_familiar", [], {"cell": Vector2i(4, 5), "opts": {"form": "cat"}})
	check(fams.call().size() == 1, "PHB 240: never more than one familiar")
	wiz.coins = {"gp": 5}
	check(not cast(wiz, "find_familiar", [], {"cell": Vector2i(6, 6), "opts": {"form": "rat"}}), "PHB 240: without 10 gp it can't be cast")

# ---------------------------------------------------------------- cleric spells

func _bless() -> void:
	print("== Bless (PHB 219)")
	eng = PF.engine()
	var cle := pc("cleric", 3, Vector2i(5, 5))
	var a := pc("rogue", 3, Vector2i(6, 5))
	var b := pc("monk", 3, Vector2i(5, 6))
	var c := pc("paladin", 3, Vector2i(4, 5))
	var d := pc("wizard", 3, Vector2i(4, 4))
	var foe := dummy(Vector2i(20, 14))
	PF.fight(eng, cle)
	cast(cle, "bless", [a, b, c, d], {"slot": 1})
	check([a, b, c, d].filter(func(o): return has_fx(o, "bless")).size() == 3, "PHB 219: three creatures with a 1st-level slot")
	PF.give_turn(eng, cle)
	cast(cle, "bless", [a, b, c, d], {"slot": 2})
	check([a, b, c, d].filter(func(o): return has_fx(o, "bless")).size() == 4, "PHB 219: four with a 2nd-level slot")
	Dice.unrig()
	Dice.fix(4, 3)
	Dice.fix(20, 10)
	var sb: int = int(a.save_bonus.wis)
	check(eng.saving_throw(a, "wis", 13 + sb, {}), "PHB 219: +1d4 (3) on a saving throw")
	check(not eng.saving_throw(a, "wis", 14 + sb, {}), "PHB 219: exactly the die, no more")
	foe.pos = Vector2i(7, 5)
	foe.ac = 13 + 5
	var atk := {"id": "t", "name": "Test blade", "melee": true, "to_hit": 5, "reach": 5, "damage": [{"dice": "1d6", "type": "slashing"}]}
	check(lost(foe, func(): eng._attack_with(a, foe, atk, {})) > 0, "PHB 219: +1d4 (3) on an attack roll: 10 + 5 + 3 hits AC 18")
	foe.ac = 19
	check(lost(foe, func(): eng._attack_with(a, foe, atk, {})) == 0, "PHB 219: and misses AC 19")

	print("== Bless on a death save")
	a.hp = 0
	a.death = {"s": 0, "f": 0, "stable": false, "dead": false}
	Dice.fix(20, 7)
	eng._death_save(a)
	check(int(a.death.s) == 1 and int(a.death.f) == 0, "PHB 197: a death save is a saving throw: 7 + Bless 3 = a success")
	Dice.fix(20, 6)
	eng._death_save(a)
	check(int(a.death.s) == 1 and int(a.death.f) == 1, "PHB 197: 6 + 3 = 9 is a failure")
	Dice.fix(20, 1)
	eng._death_save(a)
	check(bool(a.death.dead), "PHB 197: a natural 1 is still two failures, whatever the bonus")
	b.hp = 0
	b.death = {"s": 0, "f": 0, "stable": false, "dead": false}
	eng.remove_effects_where(b, func(e): return str(e.get("spell", "")) == "bless")
	Dice.fix(20, 7)
	eng._death_save(b)
	check(int(b.death.f) == 1, "PHB 197: without Bless, a 7 fails")
	PF.real_dice()

func _healing() -> void:
	print("== Cure Wounds and Healing Word (PHB 230, 250)")
	for row in [["cure_wounds", 1, 8], ["cure_wounds", 2, 13], ["healing_word", 1, 4], ["healing_word", 2, 6]]:
		eng = PF.engine()
		var cle := pc("cleric", 3, Vector2i(5, 5))
		var a := pc("rogue", 3, Vector2i(6, 5))
		dummy(Vector2i(20, 14))
		PF.fight(eng, cle)
		var mod: int = int(cle.mods.wis)
		a.max_hp = 100
		a.hp = 10
		Dice.unrig()
		Dice.fix(8, 5)
		Dice.fix(4, 2)
		var base: int = int(row[2])
		cast(cle, str(row[0]), [a], {"slot": int(row[1])})
		var want: int = (5 * int(row[1]) if row[0] == "cure_wounds" else 2 * int(row[1])) + mod
		check(int(a.hp) - 10 == want, "PHB: %s with slot %d heals %d (%s + WIS %d), got %d" % [row[0], row[1], want, ("%dd8" if row[0] == "cure_wounds" else "%dd4") % int(row[1]), mod, int(a.hp) - 10])
	for sid in ["cure_wounds", "healing_word"]:
		for kind in ["undead", "construct"]:
			eng = PF.engine()
			var cle := pc("cleric", 3, Vector2i(5, 5))
			var t := dummy(Vector2i(6, 5), "party")
			t.type = kind
			t.hp = 10
			dummy(Vector2i(20, 14))
			PF.fight(eng, cle)
			cast(cle, sid, [t])
			check(int(t.hp) == 10, "PHB: %s has no effect on a %s" % [sid, kind])
	PF.real_dice()

func _guiding_bolt() -> void:
	print("== Guiding Bolt (PHB 248)")
	eng = PF.engine()
	var cle := pc("cleric", 3, Vector2i(5, 5))
	var ally := pc("rogue", 3, Vector2i(9, 6))
	var t := dummy(Vector2i(10, 5))
	PF.fight(eng, cle)
	PF.all_dice(3)
	PF.d20([15])
	check(lost(t, func(): cast(cle, "guiding_bolt", [t], {"slot": 1})) == 12, "PHB 248: a hit deals 4d6 radiant")
	check(has_fx(t, "guiding_bolt"), "PHB 248: the target is lit up")
	var atk := {"id": "t", "name": "Test blade", "melee": true, "to_hit": 5, "reach": 5, "damage": [{"dice": "1d6", "type": "slashing"}]}
	PF.d20([2, 15], 2)
	check(lost(t, func(): eng._attack_with(ally, t, atk, {})) > 0, "PHB 248: the next attack roll against it has advantage (2 and 15: a hit)")
	check(not has_fx(t, "guiding_bolt"), "PHB 248: that attack uses it up")
	PF.give_turn(eng, cle)
	PF.d20([15])
	check(lost(t, func(): cast(cle, "guiding_bolt", [t], {"slot": 2})) == 15, "PHB 248: a 2nd-level slot deals 5d6")
	eng.tick_effects(cle.id, "end")
	eng.tick_effects(t.id, "start")
	eng.tick_effects(t.id, "end")
	PF.give_turn(eng, cle)
	check(has_fx(t, "guiding_bolt"), "PHB 248: unused, it is still there on the caster's next turn")
	eng.tick_effects(cle.id, "end")
	check(not has_fx(t, "guiding_bolt"), "PHB 248: and gone at the end of that turn")
	PF.real_dice()

func _inflict() -> void:
	print("== Inflict Wounds (PHB 253)")
	for row in [[1, 15, 9], [2, 15, 12], [1, 20, 18]]:
		eng = PF.engine()
		var cle := pc("cleric", 3, Vector2i(5, 5))
		var t := dummy(Vector2i(6, 5))
		PF.fight(eng, cle)
		PF.all_dice(3)
		PF.d20([int(row[1])])
		var d := lost(t, func(): cast(cle, "inflict_wounds", [t], {"slot": int(row[0])}))
		check(d == int(row[2]), "PHB 253: slot %d, d20 %d: %d necrotic (got %d)" % [row[0], row[1], row[2], d])
	PF.real_dice()

func _command() -> void:
	print("== Command (PHB 223)")
	eng = PF.engine()
	var cle := pc("cleric", 3, Vector2i(5, 5))
	var a := dummy(Vector2i(10, 5))
	var b := dummy(Vector2i(10, 7))
	var z := dummy(Vector2i(10, 9), "enemy", "zombie")
	PF.fight(eng, cle)
	PF.d20([], 1)
	cast(cle, "command", [a, b], {"slot": 1, "opts": {"command": "halt"}})
	check(has_fx(a, "command") and not has_fx(b, "command"), "PHB 223: one creature with a 1st-level slot")
	PF.give_turn(eng, cle)
	cast(cle, "command", [a, b], {"slot": 2, "opts": {"command": "halt"}})
	check(has_fx(a, "command") and has_fx(b, "command"), "PHB 223: two with a 2nd-level slot")
	PF.give_turn(eng, cle)
	cle.slots_used = [0, 0, 0, 0, 0, 0, 0, 0, 0]
	cast(cle, "command", [z], {"slot": 1, "opts": {"command": "halt"}})
	check(not has_fx(z, "command"), "PHB 223: no effect on undead, even on a failed save")
	PF.give_turn(eng, cle)
	a.effects = []
	PF.d20([], 20)
	cast(cle, "command", [a], {"slot": 1, "opts": {"command": "halt"}})
	check(not has_fx(a, "command"), "PHB 223: a successful WIS save: no effect")
	PF.real_dice()

func _sanctuary() -> void:
	print("== Sanctuary (PHB 272)")
	eng = PF.engine()
	var cle := pc("cleric", 3, Vector2i(5, 5), ["sanctuary"])
	var ward := pc("wizard", 3, Vector2i(6, 5), ["sanctuary", "sleep", "burning_hands"])
	var gob := dummy(Vector2i(7, 5))
	PF.fight(eng, cle)
	check(cast(cle, "sanctuary", [ward]) and eng.has_tag(ward, "sanctuary") and int(cle.turn.bonus) == 0, "PHB 272: a bonus action wards a creature")
	check(conc(cle) == "", "PHB 272: no concentration")
	var atk := {"id": "t", "name": "Test blade", "melee": true, "to_hit": 30, "reach": 5, "damage": [{"dice": "1d6", "type": "slashing"}]}
	ward.turn = eng.new_turn(ward)
	ward.turn.reaction = false
	PF.all_dice(3)
	PF.d20([], 1)
	check(lost(ward, func(): eng._attack_with(gob, ward, atk, {})) == 0, "PHB 272: an attacker that fails the WIS save doesn't hit the warded creature")
	PF.d20([20], 15)
	check(lost(ward, func(): eng._attack_with(gob, ward, atk, {})) > 0, "PHB 272: an attacker that saves attacks as normal")
	var reward := func() -> void:
		ward.effects = []
		eng.add_effect(ward, {"name": "Sanctuary", "tag": "sanctuary", "src": cle.id, "spell": "sanctuary", "rounds": 10, "tick_cid": cle.id})
	reward.call()
	PF.give_turn(eng, ward)
	PF.d20([], 15)
	eng._attack_with(ward, gob, atk, {})
	check(not eng.has_tag(ward, "sanctuary"), "PHB 272: it ends when the warded creature attacks")
	reward.call()
	PF.give_turn(eng, ward)
	cast(ward, "cure_wounds", [cle])
	check(eng.has_tag(ward, "sanctuary"), "PHB 272: a spell on an ally leaves it up")
	reward.call()
	PF.give_turn(eng, ward)
	ward.slots_used = [0, 0, 0, 0, 0, 0, 0, 0, 0]
	cast(ward, "magic_missile", [gob], {"slot": 1})
	check(not eng.has_tag(ward, "sanctuary"), "PHB 272: it ends when the warded creature casts a damaging spell at an enemy")
	reward.call()
	PF.give_turn(eng, ward)
	ward.slots_used = [0, 0, 0, 0, 0, 0, 0, 0, 0]
	gob.hp = 8
	PF.all_dice(8)
	cast(ward, "sleep", [], {"cell": Vector2i(11, 5), "slot": 1})
	check(eng.has_cond(gob, "unconscious"), "fixture: Sleep caught the goblin")
	check(not eng.has_tag(ward, "sanctuary"), "PHB 272: it ends when the warded creature casts a spell that affects an enemy, damage or not")
	PF.real_dice()

func _charm() -> void:
	print("== Charm Person (PHB 221)")
	eng = PF.engine()
	var cle := pc("cleric", 3, Vector2i(5, 5))
	var ally := pc("rogue", 3, Vector2i(4, 5))
	var a := dummy(Vector2i(8, 5))
	var b := dummy(Vector2i(8, 7))
	var third := dummy(Vector2i(20, 14), "third")
	var wolf := dummy(Vector2i(8, 9), "enemy", "wolf")
	PF.fight(eng, cle)
	PF.d20([2, 19], 2)
	cast(cle, "charm_person", [a], {"slot": 1})
	check(not eng.has_cond(a, "charmed"), "PHB 221: a creature you or your companions are fighting saves with advantage (2 and 19)")
	PF.give_turn(eng, cle)
	cle.slots_used = [0, 0, 0, 0, 0, 0, 0, 0, 0]
	PF.d20([], 1)
	cast(cle, "charm_person", [a, b], {"slot": 2})
	check(eng.has_cond(a, "charmed") and eng.has_cond(b, "charmed"), "PHB 221: two humanoids with a 2nd-level slot")
	PF.give_turn(eng, cle)
	cle.slots_used = [0, 0, 0, 0, 0, 0, 0, 0, 0]
	cast(cle, "charm_person", [wolf], {"slot": 1})
	check(not eng.has_cond(wolf, "charmed"), "PHB 221: a beast is no target")
	hurt(a, 3, third)
	check(eng.has_cond(a, "charmed"), "PHB 221: damage from someone else doesn't end it")
	hurt(a, 3, ally)
	check(not eng.has_cond(a, "charmed"), "PHB 221: it ends when a companion of the caster harms the target")
	hurt(b, 3, cle)
	check(not eng.has_cond(b, "charmed"), "PHB 221: and when the caster does")
	eng = PF.engine()
	cle = pc("cleric", 3, Vector2i(5, 5))
	var calm := dummy(Vector2i(8, 5), "party")
	PF.d20([2, 19], 2)
	cast(cle, "charm_person", [calm], {"slot": 1})
	check(eng.has_cond(calm, "charmed"), "PHB 221: out of a fight there is no advantage (the 2 counts)")
	PF.real_dice()

func _disguise() -> void:
	print("== Disguise Self (PHB 233)")
	eng = PF.engine()
	var cle := pc("cleric", 3, Vector2i(5, 5))
	dummy(Vector2i(20, 14))
	PF.fight(eng, cle)
	var slots: int = eng.slots_free(cle, 1)
	check(cast(cle, "disguise_self", [], {"slot": 1}), "PHB 63: Disguise Self is a Trickery domain spell, castable unprepared")
	check(eng.slots_free(cle, 1) == slots - 1 and int(cle.turn.action) == 0, "PHB 233: an action and a slot")
	check(conc(cle) == "", "PHB 233: no concentration")

# ---------------------------------------------------------------- paladin spells

func _shield_of_faith() -> void:
	print("== Shield of Faith (PHB 275)")
	eng = PF.engine()
	var pal := pc("paladin", 5, Vector2i(5, 5), ["shield_of_faith"])
	var ally := pc("rogue", 5, Vector2i(6, 5))
	dummy(Vector2i(20, 14))
	PF.fight(eng, pal)
	var ac: int = eng.eff_ac(ally)
	check(cast(pal, "shield_of_faith", [ally]) and int(pal.turn.bonus) == 0, "PHB 275: a bonus action")
	check(eng.eff_ac(ally) == ac + 2, "PHB 275: +2 AC")
	check(conc(pal) == "shield_of_faith", "PHB 275: concentration")
	eng.end_concentration(pal)
	check(eng.eff_ac(ally) == ac, "PHB 275: the +2 goes with the concentration")

func _divine_favor() -> void:
	print("== Divine Favor (PHB 234)")
	eng = PF.engine()
	var pal := pc("paladin", 5, Vector2i(5, 5), ["divine_favor"])
	var t := dummy(Vector2i(6, 5))
	PF.fight(eng, pal)
	check(cast(pal, "divine_favor") and int(pal.turn.bonus) == 0 and conc(pal) == "divine_favor", "PHB 234: a bonus action, with concentration")
	var atk := {"id": "t", "name": "Test blade", "melee": true, "to_hit": 9, "reach": 5, "damage": [{"dice": "1d8", "type": "slashing"}]}
	Dice.unrig()
	Dice.fix(8, 5)
	Dice.fix(4, 3)
	Dice.fix(20, 15)
	check(lost(t, func(): eng._attack_with(pal, t, atk, {})) == 8, "PHB 234: a weapon hit deals 1d4 (3) radiant more")
	check(lost(t, func(): eng._attack_with(pal, t, atk, {})) == 8, "PHB 234: every weapon hit, not just the first")
	Dice.fix(20, 20)
	check(lost(t, func(): eng._attack_with(pal, t, atk, {})) == 16, "PHB 196: on a critical the 1d4 doubles too")
	eng.end_concentration(pal)
	Dice.fix(20, 15)
	check(lost(t, func(): eng._attack_with(pal, t, atk, {})) == 5, "PHB 234: nothing once concentration ends")
	PF.real_dice()

func _duel() -> void:
	print("== Compelled Duel (PHB 224)")
	eng = PF.engine()
	var pal := pc("paladin", 5, Vector2i(5, 5), ["compelled_duel"])
	var ally := pc("rogue", 5, Vector2i(9, 5))
	var t := dummy(Vector2i(8, 5))
	PF.fight(eng, pal)
	PF.d20([], 20)
	check(cast(pal, "compelled_duel", [t]) and int(pal.turn.bonus) == 0, "PHB 224: a bonus action")
	check(not has_fx(t, "compelled_duel"), "PHB 224: a successful WIS save: no duel")
	PF.give_turn(eng, pal)
	pal.slots_used = [0, 0, 0, 0, 0, 0, 0, 0, 0]
	PF.d20([], 1)
	cast(pal, "compelled_duel", [t])
	check(has_fx(t, "compelled_duel") and conc(pal) == "compelled_duel", "PHB 224: a failed save: held, with concentration")
	var atk := {"id": "t", "name": "Test blade", "melee": true, "to_hit": 5, "reach": 5, "damage": [{"dice": "1d6", "type": "slashing"}]}
	ally.ac = 15
	PF.d20([15, 2], 2)
	check(lost(ally, func(): eng._attack_with(t, ally, atk, {})) == 0, "PHB 224: disadvantage on attacks against anyone but the paladin (15 and 2)")
	pal.ac = 15
	PF.d20([15, 2], 2)
	check(lost(pal, func(): eng._attack_with(t, pal, atk, {})) > 0, "PHB 224: no disadvantage against the paladin")
	hurt(t, 3, ally)
	check(conc(pal) != "compelled_duel" and not has_fx(t, "compelled_duel"), "PHB 224: it ends when an ally of the paladin damages the target")
	PF.real_dice()

func _heroism() -> void:
	print("== Heroism (PHB 250)")
	eng = PF.engine()
	var pal := pc("paladin", 5, Vector2i(5, 5), ["heroism"])
	var a := pc("rogue", 5, Vector2i(6, 5))
	var b := pc("monk", 5, Vector2i(5, 6))
	var foe := dummy(Vector2i(20, 14))
	PF.fight(eng, pal)
	var mod: int = int(pal.mods.cha)
	a.temp_hp = 0
	check(cast(pal, "heroism", [a, b], {"slot": 1}) and conc(pal) == "heroism", "PHB 250: Heroism, with concentration")
	check(has_fx(a, "heroism") and not has_fx(b, "heroism"), "PHB 250: one creature with a 1st-level slot")
	check(int(a.temp_hp) == 0, "PHB 250: no temporary hit points on the cast: they come at the start of the target's turns")
	PF.give_turn(eng, a)
	check(int(a.temp_hp) == mod, "PHB 250: at the start of its turn: temporary hit points = the caster's CHA modifier")
	a.temp_hp = 0
	PF.give_turn(eng, a)
	check(int(a.temp_hp) == mod, "PHB 250: and again on the next one")
	eng.add_effect(a, {"name": "Scared", "cond": "frightened", "src": foe.id, "rounds": 9, "tick_cid": "none"})
	check(not eng.has_cond(a, "frightened"), "PHB 250: immune to being frightened")
	eng.end_concentration(pal)
	a.temp_hp = 0
	PF.give_turn(eng, a)
	check(int(a.temp_hp) == 0, "PHB 250: nothing once the spell ends")
	PF.give_turn(eng, pal)
	cast(pal, "heroism", [a, b], {"slot": 2})
	check(has_fx(a, "heroism") and has_fx(b, "heroism"), "PHB 250: two creatures with a 2nd-level slot")

func _searing() -> void:
	print("== Searing Smite (PHB 274)")
	var atk := {"id": "t", "name": "Test blade", "melee": true, "to_hit": 9, "reach": 5, "damage": [{"dice": "1d8", "type": "slashing"}]}
	var bow := {"id": "b", "name": "Test bow", "melee": false, "to_hit": 9, "range": 80, "damage": [{"dice": "1d8", "type": "piercing"}]}
	for row in [[1, 3], [2, 6]]:
		eng = PF.engine()
		var pal := pc("paladin", 5, Vector2i(5, 5), ["searing_smite"])
		var t := dummy(Vector2i(6, 5))
		PF.fight(eng, pal)
		Dice.unrig()
		Dice.fix(8, 5)
		Dice.fix(6, 3)
		Dice.fix(20, 15)
		check(cast(pal, "searing_smite", [], {"slot": int(row[0])}) and int(pal.turn.bonus) == 0, "PHB 274: a bonus action")
		check(lost(t, func(): eng._attack_with(pal, t, bow, {})) == 5, "PHB 274: a ranged weapon hit doesn't carry it")
		check(lost(t, func(): eng._attack_with(pal, t, atk, {})) == 5 + int(row[1]), "PHB 274: slot %d: the first melee hit adds %dd6 fire" % [row[0], row[0]])
		check(lost(t, func(): eng._attack_with(pal, t, atk, {})) == 5, "PHB 274: only the first hit")
		check(conc(pal) == "searing_smite" and has_fx(t, "searing_smite"), "PHB 274: the target burns, and concentration holds the flames")
		Dice.fix(20, 1)
		check(lost(t, func(): PF.give_turn(eng, t)) == 3, "PHB 274: at the start of its turn a failed CON save takes 1d6 (also with a 2nd-level slot)")
		check(has_fx(t, "searing_smite"), "PHB 274: and it keeps burning")
		Dice.fix(20, 20)
		check(lost(t, func(): PF.give_turn(eng, t)) == 0, "PHB 274: a successful save takes nothing")
		check(not has_fx(t, "searing_smite") and conc(pal) == "", "PHB 274: and ends the spell")
	PF.real_dice()
