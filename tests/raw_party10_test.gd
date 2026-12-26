extends Node
## Combat RAW test plan, chat 11: levels 6 to 10 and the party's 4th- and 5th-level spells. Paladin auras, monk and
## rogue Evasion, Stillness of Mind, Purity of Body, the Trickery cleric's Cloak of Shadows, Divine Strike, Destroy
## Undead at 8th and Divine Intervention, the Scribe's Manifest Mind and One with the Word, and the spells. 2014 PHB;
## TCoE p.77-78 for the Order of Scribes.
## Uses tests/helpers/party_fixture.gd and fixed dice.
## Run: Godot --headless --path . res://tests/raw_party10_test.tscn   (exit code 1 on failure)
##
## Levels: the wizard is Artificer 1 + wizard, so its 4th-level spells come at character level 8, its 5th-level ones
## at 10, Manifest Mind at 7 and One with the Word (Scribes 14th) at 15. The paladin's 5th-level spells (Destructive
## Wave, Banishing Smite, Circle of Power) need paladin 17. Mislead is a wizard spell here (the Trickery domain's
## spells are Dimension Door and Polymorph at 7th, Dominate Person and Modify Memory at 9th). Dimension Door was
## tested in chat 9 (raw_party5_test).
##
## Known simplifications, not asserted here:
## - Destructive Wave hits the caster's foes only (enemies_only), not creatures it names one by one.
## - Wall of Fire's ring is 20 ft across, its squares at the ring's edge; its opaque wall blocks the fog-of-war view
##   but attacks through it don't check sight. Its burning side is the far side unless the caster picks the near one.
## - Wall of Force: a straight 100-ft line of squares or a dome 10 ft in radius (the ten panels can't be bent), and
##   it stands as high as anything flies. Those in its squares are pushed aside: foes past a straight wall, friends to
##   the caster's side; a dome shuts foes in and friends out (the other way round when the caster stands inside).
## - Mislead: the double doesn't draw attacks by itself and the caster's senses don't switch to it (the table
##   plays that).
## - Polymorph's menu lists beasts of CR 1 and up (plus a cat and a frog); a foe that fails becomes a cat unless the
##   caster picks something else, a friend the strongest land beast it can be.
## - Banishment and Banishing Smite: celestials, fiends and elementals are never native to the game's worlds, fey
##   only in the Feywild.
## - Raise Dead's hour of casting passes no game time.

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
	_aura_of_protection()
	_aura_of_devotion_courage()
	_evasion()
	_stillness_purity()
	_cloak_of_shadows()
	_divine_strike()
	_destroy_undead_8()
	_divine_intervention()
	_manifest_mind()
	_one_with_the_word()
	_polymorph()
	_banishment()
	_greater_invisibility()
	_death_ward()
	_wall_of_fire()
	_wall_of_force()
	_hold_monster()
	_animate_objects()
	_mislead()
	_greater_restoration()
	_raise_dead()
	_destructive_wave()
	_banishing_smite()
	_circle_of_power()
	PF.real_dice()
	print("raw_party10_test: %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ---------------------------------------------------------------- helpers

func board(w := 24, h := 16) -> void:
	PF.real_dice()
	eng = PF.engine(w, h)

func pc(role: String, at: Vector2i, level := 10, opts := {}) -> Dictionary:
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
	return pc(role, at, level, {role: o})

## A creature that soaks up anything and makes its saves on a bare d20.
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

func action_named(c: Dictionary, nm: String) -> Dictionary:
	for x in eng.get_actions(c):
		if str(x.name) == nm:
			return x
	return {}

func cast(c: Dictionary, sid: String, targets: Array = [], extra := {}) -> bool:
	var p := {"targets": targets.map(func(t): return t.id)}
	p.merge(extra, true)
	return eng.execute(c.id, "sp:" + sid, p)

func conc(c: Dictionary) -> String:
	return str(c.conc.get("spell", ""))

func cond(o: Dictionary, what: String, src: Dictionary, rounds := 9) -> void:
	eng.add_effect(o, {"name": what.capitalize(), "cond": what, "src": src.id, "rounds": rounds, "tick_cid": "none"})

func first_attack(c: Dictionary) -> String:
	for x in eng.attacks_of(c):
		if not bool(x.get("thrown", false)) and not bool(x.get("ranged", false)):
			return "atk:" + str(x.id)
	return "atk:" + str(eng.attacks_of(c)[0].id)

func no_reaction_spells(c: Dictionary) -> void:
	c.toggles["auto_fix"] = {"shield": "never", "absorb_elements": "never", "silvery_barbs": "never", "counterspell": "never"}

func refill(c: Dictionary) -> void:
	for i in c.slots_used.size():
		c.slots_used[i] = 0

func has_eff(o: Dictionary, pred: Callable) -> bool:
	return o.get("effects", []).any(pred)

func zone_of(spell: String) -> Array:
	return eng.s.zones.filter(func(z): return str(z.get("spell", "")) == spell)

# ---------------------------------------------------------------- paladin auras

func _aura_of_protection() -> void:
	print("== Aura of Protection (PHB 85)")
	board()
	var pal := pc("paladin", Vector2i(5, 5), 6)
	var rog := pc("rogue", Vector2i(7, 5), 6)
	var far := pc("monk", Vector2i(9, 5), 6)
	var orc := dummy(Vector2i(6, 6))
	PF.fight(eng, pal)
	var cha: int = maxi(1, int(pal.mods.cha))
	check(eng._aura_of_protection(pal) == cha, "PHB 85: 6th level: the paladin adds its CHA modifier (%+d) to its own saves" % cha)
	check(eng._aura_of_protection(rog) == cha, "PHB 85: and so does a friendly creature within 10 ft")
	check(eng._aura_of_protection(far) == 0, "PHB 85: not one 20 ft away")
	check(eng._aura_of_protection(orc) == 0, "PHB 85: not a hostile creature")
	var dc: int = 10 + int(rog.save_bonus.wis) + cha
	PF.d20([10, 10])
	check(eng.saving_throw(rog, "wis", dc, orc), "PHB 85: a save that needs the bonus succeeds with it")
	rog.pos = Vector2i(9, 7)
	check(not eng.saving_throw(rog, "wis", dc, orc), "PHB 85: and fails out of the aura")
	rog.pos = Vector2i(7, 5)
	var keep: int = int(pal.mods.cha)
	pal.mods.cha = -1
	check(eng._aura_of_protection(rog) == 1, "PHB 85: a minimum bonus of +1")
	pal.mods.cha = keep
	cond(pal, "stunned", orc)
	check(eng._aura_of_protection(rog) == cha, "PHB 85: 'while you are conscious': a stunned paladin is conscious, the aura holds")
	pal.effects.clear()
	cond(pal, "unconscious", orc)
	check(eng._aura_of_protection(rog) == 0 and eng._aura_of_protection(pal) == 0, "PHB 85: an unconscious paladin's aura is gone")
	pal.effects.clear()
	var pal2 := pc("paladin", Vector2i(7, 6), 6)
	pal2.mods.cha = 1
	check(eng._aura_of_protection(rog) == cha, "PHB 85, DMG 252: two auras don't stack: the best one counts (%+d, not %+d)" % [cha, cha + 1])
	# Death saves are saving throws.
	rog.hp = 0
	rog.death = {"s": 0, "f": 0, "stable": false, "dead": false}
	PF.d20([10 - cha])
	eng._death_save(rog)
	PF.real_dice()
	check(int(rog.death.s) == 1 and int(rog.death.f) == 0, "PHB 197: a death save of %d + %d counts as 10: a success" % [10 - cha, cha])

func _aura_of_devotion_courage() -> void:
	print("== Aura of Devotion and Aura of Courage (PHB 86, 85)")
	board()
	var pal := pc("paladin", Vector2i(5, 5), 10)
	var rog := pc("rogue", Vector2i(9, 5), 10)
	var orc := dummy(Vector2i(14, 5))
	PF.fight(eng, pal)
	cond(rog, "charmed", orc)
	cond(rog, "frightened", orc)
	check(eng.has_cond(rog, "charmed") and eng.has_cond(rog, "frightened"), "20 ft from the paladin: charmed and frightened")
	rog.pos = Vector2i(7, 5)
	check(not eng.has_cond(rog, "charmed"), "PHB 86: Aura of Devotion (Oath 7th): within 10 ft a friend can't be charmed (the charm is held off)")
	check(not eng.has_cond(rog, "frightened"), "PHB 85: Aura of Courage (10th): nor frightened")
	cond(pal, "frightened", orc)
	check(not eng.has_cond(pal, "frightened"), "PHB 85: the paladin itself too")
	pal.effects.clear()
	cond(pal, "paralyzed", orc)
	check(not eng.has_cond(rog, "charmed"), "PHB 86: a paralyzed paladin is still conscious")
	pal.effects.clear()
	pal.hp = 0
	check(eng.has_cond(rog, "charmed") and eng.has_cond(rog, "frightened"), "PHB 85: a paladin at 0 HP: both come back")
	pal.hp = int(pal.max_hp)
	var pal7 := pc("paladin", Vector2i(5, 12), 7)
	var mk := pc("monk", Vector2i(7, 12), 7)
	cond(mk, "charmed", orc)
	cond(mk, "frightened", orc)
	check(not eng.has_cond(mk, "charmed") and eng.has_cond(mk, "frightened"), "PHB 86, 85: at 7th the Devotion aura, no Courage yet")
	eng.remove_effects_where(pal7, func(e): return true)

# ---------------------------------------------------------------- monk and rogue

func _evasion() -> void:
	print("== Evasion (PHB 79, 96)")
	board(40, 16)
	var w := wiz(Vector2i(2, 5), 8, ["fireball"])
	var mk := pc("monk", Vector2i(20, 5), 7)
	var rg := pc("rogue", Vector2i(21, 5), 7)
	var orc := dummy(Vector2i(22, 5))
	PF.fight(eng, w)
	var hm: int = int(mk.hp)
	var hr: int = int(rg.hp)
	var ho: int = int(orc.hp)
	PF.all_dice(1)
	PF.d20([], 20)
	cast(w, "fireball", [], {"cell": Vector2i(21, 5)})
	check(hm == int(mk.hp), "PHB 79: monk 7th: a successful DEX save for half: no damage")
	check(hr == int(rg.hp), "PHB 96: rogue 7th: the same")
	check(ho - int(orc.hp) == 4, "PHB 241: an orc that saves takes half (4)")
	PF.give_turn(eng, w)
	w.slots_used[2] = 0
	hm = int(mk.hp)
	hr = int(rg.hp)
	PF.d20([], 1)
	cast(w, "fireball", [], {"cell": Vector2i(21, 5)})
	check(hm - int(mk.hp) == 4 and hr - int(rg.hp) == 4, "PHB 79, 96: a failed save: half (4 of 8)")
	# A monster's breath is no spell: Evasion still works.
	board()
	mk = pc("monk", Vector2i(6, 5), 7)
	var hh := PF.add_mon(eng, "hell_hound", Vector2i(5, 5))
	PF.fight(eng, hh)
	var br: Dictionary = action_named(hh, "Fire Breath")
	hm = int(mk.hp)
	PF.all_dice(1)
	PF.d20([], 20)
	eng.execute(hh.id, str(br.get("id", "")), {"targets": [mk.id], "cell": mk.pos})
	check(not br.is_empty() and hm == int(mk.hp), "PHB 79: a hell hound's Fire Breath, saved: no damage")
	PF.give_turn(eng, hh)
	hh.recharge["Fire Breath"] = true
	br = action_named(hh, "Fire Breath")
	hm = int(mk.hp)
	PF.d20([], 1)
	eng.execute(hh.id, str(br.get("id", "")), {"targets": [mk.id], "cell": mk.pos})
	PF.real_dice()
	check(hm - int(mk.hp) == 3, "PHB 79: failed: half of 6 (3)")

func _stillness_purity() -> void:
	print("== Stillness of Mind, Purity of Body (PHB 79)")
	board()
	var mk := pc("monk", Vector2i(5, 5), 10)
	var orc := dummy(Vector2i(10, 5))
	PF.fight(eng, mk)
	eng.add_effect(mk, {"name": "Scared", "cond": "frightened", "src": orc.id, "rounds": 3, "tick_cid": orc.id})
	eng.add_effect(mk, {"name": "Beguiled", "cond": "charmed", "src": orc.id, "rounds": 9, "tick_cid": orc.id})
	check(eng.execute(mk.id, "stillness_of_mind", {"targets": [mk.id]}), "PHB 79: 7th: Stillness of Mind, an action")
	check(int(mk.turn.action) == 0, "PHB 79: it takes the action")
	check(not eng.has_cond(mk, "charmed") and eng.has_cond(mk, "frightened"), "PHB 79: it ends ONE effect charming or frightening the monk (the longer, the charm)")
	PF.give_turn(eng, mk)
	eng.execute(mk.id, "stillness_of_mind", {"targets": [mk.id]})
	check(not eng.has_cond(mk, "frightened"), "PHB 79: next turn, the other")
	cond(mk, "poisoned", orc)
	check(not eng.has_cond(mk, "poisoned"), "PHB 79: 10th: Purity of Body: immune to the poisoned condition")
	var hp0: int = int(mk.hp)
	eng.apply_damage(mk, [{"amount": 12, "type": "poison"}], orc, {})
	check(int(mk.hp) == hp0, "PHB 79: and to poison damage")
	var st: Dictionary = Rules.derive(PF.sheet("monk", 10))
	check(st.get("disease_immune", false), "PHB 79: and to disease")
	check(not Rules.derive(PF.sheet("monk", 9)).get("disease_immune", false), "PHB 79: not before 10th")

# ---------------------------------------------------------------- cleric

func _cloak_of_shadows() -> void:
	print("== Cloak of Shadows (PHB 63)")
	board()
	var cle := pc("cleric", Vector2i(5, 5), 6)
	var orc := dummy(Vector2i(6, 5))
	PF.fight(eng, cle)
	var cd0: int = eng.res_left(cle, "channel_divinity")
	check(eng.execute(cle.id, "cloak_of_shadows", {"targets": [cle.id]}) and eng.has_cond(cle, "invisible"), "PHB 63: 6th: an action and Channel Divinity: invisible")
	check(eng.res_left(cle, "channel_divinity") == cd0 - 1, "PHB 63: one use of Channel Divinity")
	eng.end_turn()
	PF.give_turn(eng, orc)
	check(eng.has_cond(cle, "invisible"), "PHB 63: through the others' turns")
	PF.give_turn(eng, cle)
	check(eng.has_cond(cle, "invisible"), "PHB 63: and its own next turn")
	eng.end_turn()
	check(not eng.has_cond(cle, "invisible"), "PHB 63: until the end of its next turn")
	board()
	cle = pc("cleric", Vector2i(5, 5), 6)
	orc = dummy(Vector2i(6, 5))
	PF.fight(eng, cle)
	eng.execute(cle.id, "cloak_of_shadows", {"targets": [cle.id]})
	PF.give_turn(eng, cle)
	PF.d20([15])
	eng.execute(cle.id, first_attack(cle), {"targets": [orc.id]})
	check(not eng.has_cond(cle, "invisible"), "PHB 63: it ends when the cleric attacks")
	board()
	cle = pc("cleric", Vector2i(5, 5), 6)
	orc = dummy(Vector2i(6, 5))
	PF.fight(eng, cle)
	eng.execute(cle.id, "cloak_of_shadows", {"targets": [cle.id]})
	PF.give_turn(eng, cle)
	PF.d20([], 2)
	cast(cle, "sacred_flame", [orc])
	PF.real_dice()
	check(not eng.has_cond(cle, "invisible"), "PHB 63: or casts a spell")

func _divine_strike() -> void:
	print("== Divine Strike (PHB 63)")
	for lv in [8, 14]:
		board()
		var cle := pc("cleric", Vector2i(5, 5), lv)
		var orc := dummy(Vector2i(6, 5))
		PF.fight(eng, cle)
		var aid := first_attack(cle)
		PF.all_dice(1)
		PF.d20([], 15)
		var hp0: int = int(orc.hp)
		eng.execute(cle.id, aid, {"targets": [orc.id]})
		var first: int = hp0 - int(orc.hp)
		cle.turn.action = 1
		cle.turn.attacks = 0
		hp0 = int(orc.hp)
		eng.execute(cle.id, aid, {"targets": [orc.id]})
		var second: int = hp0 - int(orc.hp)
		PF.give_turn(eng, cle)
		hp0 = int(orc.hp)
		eng.execute(cle.id, aid, {"targets": [orc.id]})
		var third: int = hp0 - int(orc.hp)
		PF.real_dice()
		var n: int = 1 if lv < 14 else 2
		check(first - second == n, "PHB 63: cleric %d: %dd8 poison (Trickery) on the first weapon hit of the turn (%d vs %d)" % [lv, n, first, second])
		check(third == first, "PHB 63: once on each of its turns: again on the next")
	board()
	var c7 := pc("cleric", Vector2i(5, 5), 7)
	check(not c7.features.has("divine_strike_poison"), "PHB 63: not before 8th")

func _destroy_undead_8() -> void:
	print("== Destroy Undead at 8th (PHB 59)")
	board()
	var cle := pc("cleric", Vector2i(5, 5), 8)
	var gh := PF.add_mon(eng, "ghoul", Vector2i(7, 5))
	var ga := PF.add_mon(eng, "ghast", Vector2i(5, 8))
	PF.fight(eng, cle)
	PF.all_dice(2)
	eng.execute(cle.id, "turn_undead", {"targets": [cle.id]})
	PF.real_dice()
	check(not eng.alive(gh), "PHB 59: 8th level: a CR 1 undead (ghoul) that fails is destroyed")
	check(eng.alive(ga) and eng.has_tag(ga, "turned"), "PHB 59: a CR 2 ghast is only turned")

func _divine_intervention() -> void:
	print("== Divine Intervention (PHB 59)")
	board()
	var cle := pc("cleric", Vector2i(5, 5), 10)
	dummy(Vector2i(12, 5))
	PF.fight(eng, cle)
	check(not action(cle, "divine_intervention").is_empty(), "PHB 59: 10th level: Divine Intervention")
	check(not pc("cleric", Vector2i(5, 9), 9).features.has("divine_intervention"), "PHB 59: not at 9th")
	PF.all_dice(11)
	eng.execute(cle.id, "divine_intervention", {"targets": [cle.id]})
	check("no answer" in PF.log_text(eng), "PHB 59: d100 11 is more than the cleric's level (10): no answer")
	PF.give_turn(eng, cle)
	check(not action(cle, "divine_intervention").get("enabled", true), "PHB 59: a failure: not again until a long rest")
	eng.long_rest()
	eng.start_combat()
	PF.give_turn(eng, cle)
	check(action(cle, "divine_intervention").get("enabled", false), "PHB 59: after the long rest it can be tried again")
	PF.all_dice(10)
	PF.clear_log(eng)
	eng.execute(cle.id, "divine_intervention", {"targets": [cle.id]})
	check("deity answers" in PF.log_text(eng), "PHB 59: 10 or lower: the deity intervenes")
	eng.long_rest()
	eng.start_combat()
	PF.give_turn(eng, cle)
	var a := action(cle, "divine_intervention")
	check(not a.get("enabled", true), "PHB 59: a success: not for 7 days, a long rest isn't enough (%s)" % str(a.get("reason", "")))
	eng.s.clock = int(eng.s.get("clock", 0)) + 7 * 14400
	check(action(cle, "divine_intervention").get("enabled", false), "PHB 59: after 7 days it can be tried again")
	PF.real_dice()

# ---------------------------------------------------------------- wizard (Scribes)

func _manifest_mind() -> void:
	print("== Manifest Mind (TCoE 77)")
	board(40, 16)
	var w := wiz(Vector2i(2, 8), 7, ["shield"])
	var orc := dummy(Vector2i(30, 8))
	PF.fight(eng, w)
	check(w.features.has("manifest_mind") and not pc("wizard", Vector2i(30, 2), 6).features.has("manifest_mind"), "TCoE 77: Scribes 6th (character 7): Manifest Mind; not at character 6")
	check(not eng.execute(w.id, "manifest_mind", {"cell": Vector2i(15, 8)}), "TCoE 77: an unoccupied space within 60 ft (65 ft is too far)")
	check(eng.execute(w.id, "manifest_mind", {"cell": Vector2i(14, 8)}) and int(w.turn.bonus) == 0, "TCoE 77: a bonus action, 60 ft away")
	var lit: Array = Lighting.sources(eng).filter(func(l): return l.pos == Vector2i(14, 8))
	check(lit.size() == 1 and int(lit[0].ft) == 10 and int(lit[0].bright) == 0, "TCoE 77: the mind sheds dim light in a 10-ft radius")
	check(int(w.resources.mind_cast.max) == int(w.prof), "TCoE 77: casts through it: proficiency bonus (%d) a day" % int(w.prof))
	var hp0: int = int(orc.hp)
	PF.all_dice(1)
	PF.d20([], 15)
	check(cast(w, "fire_bolt", [orc], {"slot": 0}) and int(orc.hp) < hp0, "TCoE 77: a wizard spell cast as if from the mind's space (140 ft from the wizard, 80 from the mind)")
	check(eng.res_left(w, "mind_cast") == int(w.prof) - 1, "TCoE 77: one use spent")
	PF.give_turn(eng, w)
	check(not eng.execute(w.id, "move_mind", {"cell": Vector2i(21, 8)}), "TCoE 77: it hovers up to 30 ft (35 is too far)")
	check(eng.execute(w.id, "move_mind", {"cell": Vector2i(20, 8)}) and int(w.turn.bonus) == 0, "TCoE 77: a bonus action moves it 30 ft")
	w.pos = Vector2i(2, 2)
	board(80, 16)
	w = wiz(Vector2i(2, 8), 7, ["shield"])
	dummy(Vector2i(70, 2))
	PF.fight(eng, w)
	eng.execute(w.id, "manifest_mind", {"cell": Vector2i(12, 8)})
	w.pos = Vector2i(73, 8)
	check(eng.manifest_mind_of(w).is_empty() and not has_eff(w, func(e): return e.get("tag", "") == "manifest_mind"), "TCoE 77: more than 300 ft from the wizard, it stops manifesting")
	PF.give_turn(eng, w)
	var used: int = int(w.slots_used[0])
	check(eng.execute(w.id, "manifest_mind", {"cell": Vector2i(70, 8)}) and int(w.slots_used[0]) == used + 1, "TCoE 77: conjured again before a long rest: a spell slot")
	PF.real_dice()

func _one_with_the_word() -> void:
	print("== One with the Word (TCoE 78)")
	board()
	var w := wiz(Vector2i(2, 8), 15, ["shield", "fireball", "polymorph", "wall_of_force"])
	var orc := dummy(Vector2i(3, 8))
	PF.fight(eng, w)
	check(w.features.has("one_with_the_word") and not pc("wizard", Vector2i(20, 14), 14).features.has("one_with_the_word"), "TCoE 78: Scribes 14th (character 15): One with the Word; not at character 14")
	check(eng.skill_adv(w, "arcana"), "TCoE 78: advantage on Intelligence (Arcana) checks")
	eng.execute(w.id, "manifest_mind", {"cell": Vector2i(8, 8)})
	var hp0: int = int(w.hp)
	Dice.fix(6, 2)   # 3d6 = 6 levels: the book holds enough to pay (it has 13)
	var dealt: int = eng.apply_damage(w, [{"amount": int(w.hp) + 5, "type": "slashing"}], orc, {"attack": true})
	Dice.unrig()
	check(dealt == 0 and int(w.hp) == hp0, "TCoE 78: a reaction when it takes damage with the mind out: the mind takes all of it")
	check(eng.manifest_mind_of(w).is_empty() and not eng.can_react(w) and eng.res_left(w, "one_with_the_word") == 0, "TCoE 78: the mind is dismissed; the reaction and the use (once a long rest) are spent")
	check(not w.get("word_lost", {}).is_empty(), "TCoE 78: spells vanish from the spellbook (3d6 levels' worth)")
	board()
	w = wiz(Vector2i(2, 8), 15, ["shield"])
	orc = dummy(Vector2i(3, 8))
	PF.fight(eng, w)
	hp0 = int(w.hp)
	check(eng.apply_damage(w, [{"amount": 5, "type": "slashing"}], orc, {"attack": true}) == 5, "TCoE 78: with no mind manifested, nothing to give up")

# ---------------------------------------------------------------- 4th-level spells

func _polymorph() -> void:
	print("== Polymorph (PHB 266)")
	board()
	var w := wiz(Vector2i(2, 5), 8, ["polymorph"])
	var orc := dummy(Vector2i(8, 5))
	PF.fight(eng, w)
	PF.d20([], 2)
	check(cast(w, "polymorph", [orc]) and not orc.form.is_empty() and conc(w) == "polymorph", "PHB 266: a failed WIS save: the orc becomes a beast, with concentration")
	check(str(orc.form.get("name", "")).to_lower() == "cat", "PHB 266: (a cat, picked for a foe: %s)" % str(orc.form.get("name", "")))
	var hp_form: int = int(orc.form.get("hp", 0))
	var hp0: int = int(orc.hp)
	eng.apply_damage(orc, [{"amount": hp_form + 8, "type": "slashing"}], w, {})
	check(orc.form.is_empty() and hp0 - int(orc.hp) == 8, "PHB 266: the form drops to 0 HP: it reverts, and the excess (8) carries over")
	check(conc(w) == "", "PHB 266: and the spell (and the wizard's concentration) ends")
	# A shapechanger is unaffected.
	board()
	w = wiz(Vector2i(2, 5), 8, ["polymorph"])
	var dop := PF.add_mon(eng, "doppelganger", Vector2i(8, 5))
	PF.fight(eng, w)
	PF.d20([], 2)
	cast(w, "polymorph", [dop])
	check(dop.form.is_empty() and conc(w) == "", "PHB 266: no effect on a shapechanger")
	# A friend: no save; the form is any beast up to its level.
	board()
	w = wiz(Vector2i(2, 5), 8, ["polymorph"])
	var r8 := pc("rogue", Vector2i(3, 5), 8)
	var r6 := pc("rogue", Vector2i(3, 7), 6)
	dummy(Vector2i(20, 5))
	PF.fight(eng, w)
	PF.d20([], 20)
	cast(w, "polymorph", [r8], {"opts": {"form": "giant_ape"}})
	check(str(r8.form.get("name", "")) == "Giant Ape", "PHB 266: a willing rogue of level 8 can become a giant ape (CR 7)")
	check(int(r8.hp) > 0 and int(r8.form.get("hp", 0)) == 157, "PHB 266: it takes the beast's hit points (157)")
	PF.give_turn(eng, w)
	refill(w)
	eng.end_concentration(w)
	cast(w, "polymorph", [r6], {"opts": {"form": "giant_ape"}})
	check(not r6.form.is_empty() and str(r6.form.get("name", "")) != "Giant Ape", "PHB 266: a level-6 rogue can't (CR 7 > 6): it becomes %s instead" % str(r6.form.get("name", "")))
	check(float(Data.monster(str(r6.form.get("monster_id", ""))).get("cr", 99)) <= 6.0, "PHB 266: (a beast of CR 6 or lower)")
	board()
	w = wiz(Vector2i(2, 5), 8, ["polymorph"])
	var cle := pc("cleric", Vector2i(3, 5), 8)
	dummy(Vector2i(20, 5))
	PF.fight(eng, w)
	PF.give_turn(eng, cle)
	var spells_before: int = eng.get_actions(cle).filter(func(x): return str(x.get("kind", "")) == "spell" and x.get("enabled", false)).size()
	PF.give_turn(eng, w)
	cast(w, "polymorph", [cle], {"opts": {"form": "brown_bear"}})
	PF.give_turn(eng, cle)
	check(spells_before > 0 and str(cle.form.get("name", "")) == "Brown Bear" and not eng.get_actions(cle).any(func(x): return str(x.get("kind", "")) == "spell" and x.get("enabled", false)), "PHB 266: a cleric turned into a brown bear can't cast spells")
	PF.real_dice()

func _banishment() -> void:
	print("== Banishment (PHB 217)")
	board()
	var w := wiz(Vector2i(2, 5), 8, ["banishment"])
	var hh := PF.add_mon(eng, "hell_hound", Vector2i(8, 5))
	hh.save_bonus = {"str": 0, "dex": 0, "con": 0, "int": 0, "wis": 0, "cha": 0}
	PF.fight(eng, w)
	PF.d20([], 2)
	check(cast(w, "banishment", [hh]) and not eng.alive(hh) and conc(w) == "banishment", "PHB 217: a failed CHA save: the hell hound (a fiend) is banished, with concentration")
	for i in 10:
		PF.give_turn(eng, w)
	check(conc(w) == "" and not eng.alive(hh) and not has_eff(hh, func(e): return e.get("cond", "") == "banished"), "PHB 217: a full minute of concentration: a creature from another plane doesn't come back")
	board()
	w = wiz(Vector2i(2, 5), 8, ["banishment"])
	var orc := dummy(Vector2i(8, 5))
	var rog := pc("rogue", Vector2i(3, 9), 8)
	PF.fight(eng, w)
	PF.d20([], 2)
	cast(w, "banishment", [orc])
	check(not eng.alive(orc) and has_eff(orc, func(e): return e.get("cond", "") == "banished"), "PHB 217: an orc (native here) goes to a harmless demiplane")
	check(not eng.execute(rog.id, first_attack(rog), {"targets": [orc.id]}), "PHB 217: it can't be attacked while it is away")
	eng.end_concentration(w)
	check(eng.alive(orc) and orc.pos == Vector2i(8, 5), "PHB 217: the spell ends early: it returns to the space it left")
	PF.give_turn(eng, w)
	refill(w)
	PF.d20([], 2)
	cast(w, "banishment", [orc])
	rog.pos = Vector2i(8, 5)
	eng.end_concentration(w)
	check(eng.alive(orc) and orc.pos != Vector2i(8, 5) and eng.cheb(orc.pos, Vector2i(8, 5)) == 1, "PHB 217: that space taken: the nearest unoccupied one")
	PF.real_dice()

func _greater_invisibility() -> void:
	print("== Greater Invisibility (PHB 246)")
	board()
	var w := wiz(Vector2i(2, 5), 8, ["greater_invisibility"])
	var rog := pc("rogue", Vector2i(3, 5), 8)
	var orc := dummy(Vector2i(4, 5))
	PF.fight(eng, w)
	check(cast(w, "greater_invisibility", [rog]) and eng.has_cond(rog, "invisible") and conc(w) == "greater_invisibility", "PHB 246: touch: invisible, concentration")
	PF.give_turn(eng, rog)
	PF.d20([15])
	eng.execute(rog.id, first_attack(rog), {"targets": [orc.id]})
	check(eng.has_cond(rog, "invisible"), "PHB 246: attacking doesn't end it")
	check(eng.attack_advantage(orc, rog, true, eng.attacks_of(orc)[0]) == -1, "PHB 194: attacks against it have disadvantage")
	PF.real_dice()

func _death_ward() -> void:
	print("== Death Ward (PHB 230)")
	board()
	var cle := caster("cleric", Vector2i(2, 5), 7, ["death_ward"])
	var rog := pc("rogue", Vector2i(3, 5), 7)
	var orc := dummy(Vector2i(6, 5))
	PF.fight(eng, cle)
	check(cast(cle, "death_ward", [rog]) and cle.conc.is_empty(), "PHB 230: touch, 8 hours, no concentration")
	eng.apply_damage(rog, [{"amount": int(rog.max_hp) * 3, "type": "slashing"}], orc, {})
	check(int(rog.hp) == 1 and not rog.death.dead, "PHB 230: damage that would drop it to 0 (even massive damage): 1 hit point instead")
	check(not has_eff(rog, func(e): return e.get("mods", {}).get("death_ward", false)), "PHB 230: and the spell ends")
	eng.apply_damage(rog, [{"amount": 5, "type": "slashing"}], orc, {})
	check(int(rog.hp) == 0, "PHB 230: the next blow drops it")
	PF.give_turn(eng, cle)
	refill(cle)
	var r2 := pc("rogue", Vector2i(2, 6), 7)
	cast(cle, "death_ward", [r2])
	eng.destroy_creature(r2, orc)
	check(eng.alive(r2) and int(r2.hp) > 0 and not r2.death.dead, "PHB 230: an effect that would kill it outright without damage is negated")
	check(not has_eff(r2, func(e): return e.get("mods", {}).get("death_ward", false)), "PHB 230: and the spell ends")

func _wall_of_fire() -> void:
	print("== Wall of Fire (PHB 285)")
	board()
	var w := wiz(Vector2i(2, 8), 8, ["wall_of_fire"])
	var inw := dummy(Vector2i(12, 8))
	var hot := dummy(Vector2i(14, 8))
	var cool := dummy(Vector2i(10, 8))
	var past := dummy(Vector2i(16, 8))
	PF.fight(eng, w)
	var h_in: int = int(inw.hp)
	var h_hot: int = int(hot.hp)
	PF.all_dice(1)
	PF.d20([], 2)
	check(cast(w, "wall_of_fire", [], {"cell": Vector2i(12, 8)}) and conc(w) == "wall_of_fire", "PHB 285: a point within 120 ft, concentration")
	check(h_in - int(inw.hp) == 5 and h_hot == int(hot.hp), "PHB 285: a creature in the wall's area when it appears: DEX save, 5d8 fire (5); none past it")
	var walls: Array = zone_of("wall_of_fire")
	var main: Array = walls.filter(func(z): return not "hot" in str(z.name))
	check(not main.is_empty() and main[0].cells.size() >= 12, "PHB 285: a wall up to 60 ft long (%d squares)" % (main[0].cells.size() if not main.is_empty() else 0))
	check(Fog.opacity(eng, true)[8 * int(eng.s.w) + 12] == 1, "PHB 285: the wall is opaque")
	for o in [hot, cool, past, inw]:
		var hp0: int = int(o.hp)
		PF.give_turn(eng, o)
		eng.end_turn()
		o.ended = hp0 - int(o.hp)
	check(int(hot.ended) == 5, "PHB 285: a creature that ends its turn within 10 ft of the burning (far) side: 5d8 fire, no save")
	check(int(cool.ended) == 0, "PHB 285: the other side doesn't burn")
	check(int(past.ended) == 0, "PHB 285: nor 20 ft past the wall")
	check(int(inw.ended) == 5, "PHB 285: ending its turn inside the wall: 5d8 (once, not twice)")
	PF.give_turn(eng, cool)
	var hc: int = int(cool.hp)
	eng.teleport(cool, Vector2i(12, 10))
	check(hc - int(cool.hp) == 5, "PHB 285: entering the wall: 5d8")
	# The near side, and a ring.
	board()
	w = wiz(Vector2i(2, 8), 8, ["wall_of_fire"])
	hot = dummy(Vector2i(14, 8))
	cool = dummy(Vector2i(10, 8))
	PF.fight(eng, w)
	PF.all_dice(1)
	cast(w, "wall_of_fire", [], {"cell": Vector2i(12, 8), "opts": {"side": "near"}})
	for o in [hot, cool]:
		var hp1: int = int(o.hp)
		PF.give_turn(eng, o)
		eng.end_turn()
		o.ended = hp1 - int(o.hp)
	check(int(cool.ended) == 5 and int(hot.ended) == 0, "PHB 285: the caster picks the side: the near one burns")
	board()
	w = wiz(Vector2i(2, 8), 8, ["wall_of_fire"])
	var trapped := dummy(Vector2i(12, 8))
	var outside := dummy(Vector2i(16, 8))
	PF.fight(eng, w)
	PF.all_dice(1)
	cast(w, "wall_of_fire", [], {"cell": Vector2i(12, 8), "opts": {"side": "ring_in"}})
	var ring: Array = zone_of("wall_of_fire").filter(func(z): return not "hot" in str(z.name))
	check(not ring.is_empty() and ring[0].cells.size() == 16 and not Vector2i(12, 8) in ring[0].cells, "PHB 285: or a ring 20 ft across")
	for o in [trapped, outside]:
		var hp2: int = int(o.hp)
		PF.give_turn(eng, o)
		eng.end_turn()
		o.ended = hp2 - int(o.hp)
	check(int(trapped.ended) == 5 and int(outside.ended) == 0, "PHB 285: burning inside: the creature in the ring takes 5d8")
	PF.real_dice()

func _hold_monster() -> void:
	print("== Hold Monster (PHB 251)")
	board()
	var w := wiz(Vector2i(2, 5), 10, ["hold_monster"])
	var ogre := dummy(Vector2i(8, 5), "ogre")
	var zom := dummy(Vector2i(8, 9), "zombie")
	PF.fight(eng, w)
	PF.d20([], 2)
	cast(w, "hold_monster", [zom])
	check(not eng.has_cond(zom, "paralyzed"), "PHB 251: no effect on undead")
	PF.give_turn(eng, w)
	refill(w)
	cast(w, "hold_monster", [ogre])
	check(eng.has_cond(ogre, "paralyzed") and conc(w) == "hold_monster", "PHB 251: any creature (an ogre): a failed WIS save: paralyzed")
	PF.give_turn(eng, ogre)
	PF.d20([], 20)
	eng.end_turn()
	check(not eng.has_cond(ogre, "paralyzed"), "PHB 251: a new save at the end of each of its turns")
	board()
	w = wiz(Vector2i(2, 5), 12, ["hold_monster"])
	var o1 := dummy(Vector2i(8, 5), "ogre")
	var o2 := dummy(Vector2i(8, 9), "ogre")
	PF.fight(eng, w)
	PF.d20([], 2)
	cast(w, "hold_monster", [o1, o2], {"slot": 6})
	PF.real_dice()
	check(eng.has_cond(o1, "paralyzed") and eng.has_cond(o2, "paralyzed"), "PHB 251: a 6th-level slot: a second creature within 30 ft of the first")

func _animate_objects() -> void:
	print("== Animate Objects (PHB 213)")
	board()
	var w := wiz(Vector2i(2, 5), 10, ["animate_objects"])
	dummy(Vector2i(20, 5))
	PF.fight(eng, w)
	cast(w, "animate_objects", [], {"cell": Vector2i(6, 5)})
	var objs: Array = eng.all_combatants().filter(func(o): return str(o.get("conc_summon", "")) == str(w.id) + ":animate_objects")
	check(objs.size() == 10 and conc(w) == "animate_objects", "PHB 213: ten Tiny objects, concentration")
	check(not objs.is_empty() and int(objs[0].ac) == 18 and int(objs[0].max_hp) == 20, "PHB 213: Tiny: AC 18, 20 HP")
	board()
	w = wiz(Vector2i(2, 5), 10, ["animate_objects"])
	dummy(Vector2i(20, 5))
	PF.fight(eng, w)
	cast(w, "animate_objects", [], {"cell": Vector2i(6, 5), "opts": {"obj_size": "medium"}})
	objs = eng.all_combatants().filter(func(o): return str(o.get("conc_summon", "")) == str(w.id) + ":animate_objects")
	check(objs.size() == 5 and not objs.is_empty() and int(objs[0].ac) == 13 and int(objs[0].max_hp) == 40, "PHB 213: a Medium object counts as two: five, AC 13, 40 HP")
	eng.end_concentration(w)
	objs = eng.all_combatants().filter(func(o): return str(o.get("conc_summon", "")) == str(w.id) + ":animate_objects" and eng.alive(o))
	check(objs.is_empty(), "PHB 213: concentration ends: they are objects again")
	board()
	w = wiz(Vector2i(2, 5), 12, ["animate_objects"])
	dummy(Vector2i(20, 5))
	PF.fight(eng, w)
	cast(w, "animate_objects", [], {"cell": Vector2i(6, 5), "slot": 6})
	objs = eng.all_combatants().filter(func(o): return str(o.get("conc_summon", "")) == str(w.id) + ":animate_objects")
	check(objs.size() == 12, "PHB 213: a 6th-level slot: two more")

# ---------------------------------------------------------------- 5th-level spells

func _wall_of_force() -> void:
	print("== Wall of Force (PHB 285)")
	board()
	var w := wiz(Vector2i(2, 8), 10, ["wall_of_force", "fireball"])
	var orc := dummy(Vector2i(16, 8))
	var o2 := dummy(Vector2i(12, 4))
	var rog := pc("rogue", Vector2i(12, 11), 10)
	PF.fight(eng, w)
	check(cast(w, "wall_of_force", [], {"cell": Vector2i(12, 8)}) and conc(w) == "wall_of_force", "PHB 285: a point within 120 ft, concentration")
	var z: Array = zone_of("wall_of_force")
	check(not z.is_empty() and int(z[0].rounds) == 100, "PHB 285: up to 10 minutes")
	check(eng.blocks_move(Vector2i(12, 8)) and eng.blocks_move(Vector2i(12, 0)) and eng.blocks_move(Vector2i(12, 15)), "PHB 285: a 100-ft wall across the wizard's line of sight")
	check(o2.pos.x > 12, "PHB 285: a creature in its way is pushed to one side: a foe past the wall (%s)" % str(o2.pos))
	check(rog.pos.x < 12, "PHB 285: a friend to the wizard's side (%s)" % str(rog.pos))
	check(not eng.reachable(orc, 300).has(Vector2i(8, 8)), "PHB 285: nothing can physically pass through it")
	check(not eng.los(w, orc), "PHB 285: no line of effect through it: no attacks, no spells")
	check(Fog.opacity(eng, true)[8 * int(eng.s.w) + 12] == 0, "PHB 285: but it is invisible: sight passes")
	var hp0: int = int(orc.hp)
	cast(w, "fireball", [], {"cell": Vector2i(16, 8)})
	check(int(orc.hp) == hp0, "PHB 285: a Fireball can't be put behind it")
	PF.give_turn(eng, orc)
	eng.end_concentration(w)
	check(not eng.blocks_move(Vector2i(12, 8)), "PHB 285: it ends with concentration")
	# A dome.
	board()
	w = wiz(Vector2i(2, 8), 10, ["wall_of_force"])
	var held := dummy(Vector2i(12, 8))
	var edge := dummy(Vector2i(14, 8))
	PF.fight(eng, w)
	cast(w, "wall_of_force", [], {"cell": Vector2i(12, 8), "opts": {"mode": "dome"}})
	check(eng.cheb(edge.pos, Vector2i(12, 8)) < 2, "PHB 285: a dome 10 ft in radius: a foe under its edge is shut in")
	var reach: Dictionary = eng.reachable(held, 300)
	check(not reach.has(Vector2i(16, 8)) and not reach.has(Vector2i(8, 8)), "PHB 285: nothing gets out")
	# Disintegrate.
	board()
	w = wiz(Vector2i(2, 8), 12, ["wall_of_force", "disintegrate"])
	dummy(Vector2i(16, 8))
	PF.fight(eng, w)
	cast(w, "wall_of_force", [], {"cell": Vector2i(12, 8)})
	PF.give_turn(eng, w)
	var a := action(w, "disintegrate_force")
	check(not a.is_empty() and a.get("enabled", false), "PHB 233: Disintegrate can be aimed at the wall")
	var s6: int = eng.slots_free(w, 6)
	check(eng.execute(w.id, "disintegrate_force", {"targets": [w.id]}) and zone_of("wall_of_force").is_empty() and eng.slots_free(w, 6) == s6 - 1, "PHB 233, 285: a Disintegrate spell destroys the wall instantly")
	check(conc(w) == "", "PHB 285: and the wall spell is over")

func _mislead() -> void:
	print("== Mislead (PHB 260)")
	board(40, 16)
	var w := wiz(Vector2i(2, 8), 10, ["mislead"])
	var orc := dummy(Vector2i(6, 8))
	PF.fight(eng, w)
	check(cast(w, "mislead") and eng.has_cond(w, "invisible") and conc(w) == "mislead", "PHB 260: the caster turns invisible, concentration")
	var dbl: Array = w.effects.filter(func(e): return e.get("tag", "") == "mislead")
	check(not dbl.is_empty() and dbl[0].dups[0] == Vector2i(2, 8), "PHB 260: an illusory double appears where it stands")
	PF.give_turn(eng, w)
	check(not eng.execute(w.id, "move_double", {"cell": Vector2i(15, 8)}), "PHB 260: the double moves up to twice the caster's speed (65 ft is too far)")
	check(eng.execute(w.id, "move_double", {"cell": Vector2i(14, 8)}) and dbl[0].dups[0] == Vector2i(14, 8) and int(w.turn.action) == 0, "PHB 260: an action moves it 60 ft")
	PF.give_turn(eng, w)
	PF.d20([], 15)
	cast(w, "fire_bolt", [orc], {"slot": 0})
	PF.real_dice()
	check(not eng.has_cond(w, "invisible"), "PHB 260: the invisibility ends when the caster casts a spell")
	check(conc(w) == "mislead" and has_eff(w, func(e): return e.get("tag", "") == "mislead"), "PHB 260: the double lasts for the duration")

func _greater_restoration() -> void:
	print("== Greater Restoration (PHB 246)")
	board()
	var cle := caster("cleric", Vector2i(2, 5), 9, ["greater_restoration"])
	var rog := pc("rogue", Vector2i(3, 5), 9)
	var orc := dummy(Vector2i(12, 5))
	PF.fight(eng, cle)
	cle.coins = {"gp": 1000}
	eng.add_effect(rog, {"name": "Stone", "cond": "petrified", "src": orc.id, "rounds": 99999, "tick_cid": "none"})
	eng.add_effect(rog, {"name": "Charm A", "cond": "charmed", "src": orc.id, "rounds": 9, "tick_cid": "none"})
	eng.add_effect(rog, {"name": "Charm B", "cond": "charmed", "src": orc.id, "rounds": 9, "tick_cid": "none"})
	eng.add_effect(rog, {"name": "Exhaustion", "src": "env", "mods": {"exhaustion": 1}, "rounds": 99999, "tick_cid": "none"})
	eng.add_effect(rog, {"name": "Exhaustion", "src": "env", "mods": {"exhaustion": 1}, "rounds": 99999, "tick_cid": "none"})
	eng.add_effect(rog, {"name": "Strength drained", "tag": "str_drain", "drain": 3, "src": orc.id, "rounds": 99999, "tick_cid": "none"})
	eng.add_effect(rog, {"name": "Bestow Curse", "spell": "bestow_curse", "src": orc.id, "rounds": 99999, "tick_cid": "none"})
	rog.max_hp_cut = 10
	rog.max_hp = int(rog.max_hp) - 10
	var mh: int = int(rog.max_hp)
	var gp0: int = Inventory.wealth_cp(cle.coins)
	check(cast(cle, "greater_restoration", [rog]) and not eng.has_cond(rog, "petrified"), "PHB 246: touch: it ends the petrification (the worst first)")
	check(Inventory.wealth_cp(cle.coins) == gp0 - 10000, "PHB 246: diamond dust worth 100 gp, consumed")
	check(eng.has_cond(rog, "charmed"), "PHB 246: one effect per casting: the charms remain")
	var steps := [["charm", "PHB 246: one effect that charmed it ends (one of two)"], ["exhaustion", "PHB 246: one level of exhaustion"],
		["ability", "PHB 246: a reduction to an ability score (Strength drained)"], ["curse", "PHB 246: one curse"], ["max_hp", "PHB 246: a reduction of the hit point maximum"]]
	for st in steps:
		PF.give_turn(eng, cle)
		refill(cle)
		cast(cle, "greater_restoration", [rog], {"opts": {"what": st[0]}})
		match str(st[0]):
			"charm":
				check(rog.effects.filter(func(e): return e.get("cond", "") == "charmed").size() == 1, st[1])
			"exhaustion":
				check(eng.exhaustion(rog) == 1, st[1])
			"ability":
				check(eng.str_drained(rog) == 0, st[1])
			"curse":
				check(not has_eff(rog, func(e): return str(e.get("spell", "")) == "bestow_curse"), st[1])
			"max_hp":
				check(int(rog.max_hp) == mh + 10 and int(rog.get("max_hp_cut", 0)) == 0, st[1])

func _raise_dead() -> void:
	print("== Raise Dead (PHB 270)")
	board()
	var cle := caster("cleric", Vector2i(2, 5), 9, ["raise_dead"])
	var rog := pc("rogue", Vector2i(3, 5), 9)
	var zom := PF.add_mon(eng, "zombie", Vector2i(3, 7), "party")
	cle.coins = {"gp": 2000}
	var now: int = int(eng.s.get("clock", 0))
	rog.hp = 0
	rog.death = {"s": 0, "f": 3, "stable": false, "dead": true, "died_at": now - 11 * 14400}
	var gp0: int = Inventory.wealth_cp(cle.coins)
	check(not cast(cle, "raise_dead", [rog]) and Inventory.wealth_cp(cle.coins) == gp0, "PHB 270: not a creature dead longer than 10 days (and nothing is spent)")
	zom.hp = 0
	zom.death = {"s": 0, "f": 3, "stable": false, "dead": true, "died_at": now}
	check(not cast(cle, "raise_dead", [zom]), "PHB 270: not an undead")
	rog.death.died_at = now - 5 * 14400
	eng.add_effect(rog, {"name": "Poisoned", "cond": "poisoned", "src": "env", "rounds": 99999, "tick_cid": "none"})
	check(cast(cle, "raise_dead", [rog]) and not rog.death.dead and int(rog.hp) == 1, "PHB 270: dead 5 days: it returns to life with 1 hit point")
	check(Inventory.wealth_cp(cle.coins) == gp0 - 50000, "PHB 270: a 500 gp diamond, consumed")
	check(not has_eff(rog, func(e): return e.get("cond", "") == "poisoned"), "PHB 270: poisons are neutralized")
	check(eng.mod_list(rog, "attack_penalty_dice").has("4") and eng.mod_list(rog, "save_penalty_dice").has("4") and eng.mod_list(rog, "check_dice").has("-4"), "PHB 270: -4 to attack rolls, saving throws and ability checks")
	PF.d20([10])
	check(not eng.saving_throw(rog, "wis", 10 + int(rog.save_bonus.wis), {}), "PHB 270: a save that would just succeed fails by 4")
	PF.real_dice()
	eng.long_rest()
	check(eng.mod_list(rog, "attack_penalty_dice").has("3"), "PHB 270: each long rest: the penalty drops by 1 (-3)")
	for i in 3:
		eng.long_rest()
	check(not has_eff(rog, func(e): return e.get("tag", "") == "raise_penalty"), "PHB 270: after four long rests it is gone")
	# An hour's casting: not in a fight.
	board()
	cle = caster("cleric", Vector2i(2, 5), 9, ["raise_dead"])
	rog = pc("rogue", Vector2i(3, 5), 9)
	dummy(Vector2i(20, 5))
	cle.coins = {"gp": 2000}
	PF.fight(eng, cle)
	rog.hp = 0
	rog.death = {"s": 0, "f": 3, "stable": false, "dead": true, "died_at": int(eng.s.get("clock", 0))}
	check(not cast(cle, "raise_dead", [rog]) and rog.death.dead, "PHB 270: casting time 1 hour: not in combat")

func _destructive_wave() -> void:
	print("== Destructive Wave (PHB 231)")
	board()
	var pal := caster("paladin", Vector2i(5, 8), 17, ["destructive_wave"])
	var a := dummy(Vector2i(8, 8))
	var b := dummy(Vector2i(5, 12))
	var rog := pc("rogue", Vector2i(5, 6), 17)
	var far := dummy(Vector2i(13, 8))
	PF.fight(eng, pal)
	var ha: int = int(a.hp)
	var hb: int = int(b.hp)
	var hr: int = int(rog.hp)
	var hf: int = int(far.hp)
	PF.all_dice(1)
	PF.d20([2, 20])
	check(cast(pal, "destructive_wave"), "PHB 231: paladin 17: Destructive Wave, an action")
	check(ha - int(a.hp) == 10 and eng.has_cond(a, "prone"), "PHB 231: a failed CON save: 5d6 thunder + 5d6 radiant (10), knocked prone")
	check(hb - int(b.hp) == 5 and not eng.has_cond(b, "prone"), "PHB 231: a success: half (5), and it stays standing")
	check(int(rog.hp) == hr, "PHB 231: creatures the paladin chooses: not a friend")
	check(int(far.hp) == hf, "PHB 231: not one 40 ft away (30 ft)")
	board()
	pal = caster("paladin", Vector2i(5, 8), 17, ["destructive_wave"])
	a = dummy(Vector2i(8, 8))
	PF.fight(eng, pal)
	PF.clear_log(eng)
	PF.d20([], 2)
	cast(pal, "destructive_wave", [], {"opts": {"dtype": "necrotic"}})
	PF.real_dice()
	check("necrotic" in PF.log_text(eng) and not "radiant" in PF.log_text(eng), "PHB 231: or necrotic, the paladin's choice")

func _banishing_smite() -> void:
	print("== Banishing Smite (PHB 217)")
	board()
	var pal := caster("paladin", Vector2i(5, 8), 17, ["banishing_smite"])
	var hh := PF.add_mon(eng, "hell_hound", Vector2i(6, 8))
	PF.fight(eng, pal)
	check(cast(pal, "banishing_smite") and conc(pal) == "banishing_smite" and int(pal.turn.bonus) == 0, "PHB 217: a bonus action, concentration")
	PF.all_dice(1)
	PF.d20([], 15)
	PF.clear_log(eng)
	eng.execute(pal.id, first_attack(pal), {"targets": [hh.id]})
	check("Banishing Smite 5" in PF.log_text(eng), "PHB 217: the hit deals 5d10 force more (5 on 1s)")
	check(not eng.alive(hh), "PHB 217: left at 50 HP or fewer, the hell hound (a fiend) is banished to its home plane")
	check(conc(pal) == "", "PHB 217: and the spell is over")
	board()
	pal = caster("paladin", Vector2i(5, 8), 17, ["banishing_smite"])
	var orc := dummy(Vector2i(6, 8))
	PF.fight(eng, pal)
	orc.hp = 60
	cast(pal, "banishing_smite")
	PF.all_dice(1)
	PF.d20([], 15)
	eng.execute(pal.id, first_attack(pal), {"targets": [orc.id]})
	PF.real_dice()
	check(int(orc.hp) <= 50 and not eng.alive(orc) and has_eff(orc, func(e): return e.get("cond", "") == "banished"), "PHB 217: a native orc goes to a harmless demiplane (%d HP)" % int(orc.hp))
	check(conc(pal) == "banishing_smite", "PHB 217: while the paladin concentrates")
	eng.end_concentration(pal)
	check(eng.alive(orc) and orc.pos == Vector2i(6, 8), "PHB 217: then it reappears where it was")

func _circle_of_power() -> void:
	print("== Circle of Power (PHB 221)")
	board(40, 16)
	var pal := caster("paladin", Vector2i(5, 8), 17, ["circle_of_power"])
	var cle := pc("cleric", Vector2i(9, 8), 17)
	var w := wiz(Vector2i(2, 2), 10, ["fireball"])
	var hh := PF.add_mon(eng, "hell_hound", Vector2i(10, 8))
	var far := pc("cleric", Vector2i(20, 8), 17)
	PF.fight(eng, pal)
	check(cast(pal, "circle_of_power") and conc(pal) == "circle_of_power", "PHB 221: an action, concentration")
	check(eng.in_circle_of_power(cle) and eng.in_circle_of_power(pal) and not eng.in_circle_of_power(far) and not eng.in_circle_of_power(hh), "PHB 221: friendly creatures within 30 ft, the paladin included")
	var dc: int = 10 + int(cle.save_bonus.wis) + 5
	PF.d20([2, 15])
	check(eng.saving_throw(cle, "wis", dc, hh, {"spell": true}), "PHB 221: advantage on saves against spells (2 and 15: 15)")
	PF.d20([2, 15])
	check(not eng.saving_throw(cle, "wis", dc, hh, {}), "PHB 221: not against a nonmagical effect")
	PF.give_turn(eng, w)
	var hc: int = int(cle.hp)
	PF.all_dice(1)
	PF.d20([], 20)
	cast(w, "fireball", [], {"cell": Vector2i(9, 8)})
	check(int(cle.hp) == hc, "PHB 221: a successful save for half against a spell: no damage")
	PF.give_turn(eng, hh)
	var br: Dictionary = action_named(hh, "Fire Breath")
	hc = int(cle.hp)
	eng.execute(hh.id, str(br.get("id", "")), {"targets": [cle.id], "cell": cle.pos})
	PF.real_dice()
	check(hc - int(cle.hp) == 3, "PHB 221: a hell hound's breath isn't magic: half (3)")
	pal.pos = Vector2i(30, 8)
	check(not eng.in_circle_of_power(cle), "PHB 221: the sphere moves with the paladin")
