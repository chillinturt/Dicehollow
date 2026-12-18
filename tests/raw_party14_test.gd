extends Node
## Combat RAW test plan, chat 13: levels 11 to 14 and the party's 6th- and 7th-level spells. Improved Divine Smite,
## Cleansing Touch, Diamond Soul, Reliable Talent, Misdirection, Blindsense, Master Scrivener; Heal, Harm, Blade
## Barrier, Globe of Invulnerability, Disintegrate, Chain Lightning, Forcecage, Etherealness, Teleport, Divine Word,
## Plane Shift. 2014 PHB; XGtE p.46 for the Mastermind, TCoE p.78 for the Order of Scribes.
## Uses tests/helpers/party_fixture.gd and fixed dice.
## Run: Godot --headless --path . res://tests/raw_party14_test.tscn   (exit code 1 on failure)
##
## Levels: the wizard is Artificer 1 + wizard, so Master Scrivener (Scribes 10th) comes at character level 11, its
## 6th-level spells at 12 and its 7th-level ones at 14. The cleric's 6th-level spells come at 11, its 7th at 13.
##
## Known simplifications, not asserted here:
## - Globe of Invulnerability: zones and auras laid before the globe went up keep working inside it.
## - Forcecage: a cage's bars stop creatures but let every attack and spell through (nothing small is modelled), a
##   creature only partly inside is pushed out, and a forced push can't carry anyone through its walls.
## - Etherealness: the ethereal traveller sees nothing of the world beyond the creatures beside it on the Ethereal
##   Plane (the fog of war doesn't show the grey world 60 ft round), and flying up and down isn't modelled.
## - Teleport on the battle map: a square the caster can see is "very familiar"; any other square needs to have been
##   seen, so it can't be picked. In Adventure mode a town the party has visited is "seen casually"; a "similar
##   area" is another visited town, or a spot of like ground on the map.
## - Plane Shift: the party's trip (willing mode) is refused in a fight, as the planar items' are. One tuning fork
##   serves for every plane.
## - Harm's cut to the hit point maximum is the disease: Divine Health and disease immunity keep the maximum whole
##   (the damage still lands).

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
	_improved_divine_smite()
	_cleansing_touch()
	_diamond_soul()
	_reliable_talent()
	_misdirection()
	_blindsense()
	_master_scrivener()
	_heal()
	_harm()
	_blade_barrier()
	_globe()
	_disintegrate()
	_chain_lightning()
	_forcecage()
	_etherealness()
	_teleport()
	_divine_word()
	_plane_shift()
	PF.real_dice()
	print("raw_party14_test: %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ---------------------------------------------------------------- helpers

func board(w := 24, h := 16) -> void:
	PF.real_dice()
	eng = PF.engine(w, h)

func pc(role: String, at: Vector2i, level := 14, opts := {}) -> Dictionary:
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

func cond(o: Dictionary, what: String, src: Dictionary, rounds := 9, more := {}) -> Dictionary:
	var e := {"name": what.capitalize(), "cond": what, "src": src.id, "rounds": rounds, "tick_cid": "none"}
	e.merge(more, true)
	return eng.add_effect(o, e)

func attack_id(c: Dictionary, want: Callable) -> String:
	for x in eng.attacks_of(c):
		if want.call(x):
			return "atk:" + str(x.id)
	return ""

func melee_id(c: Dictionary) -> String:
	return attack_id(c, func(x): return not bool(x.get("thrown", false)) and not bool(x.get("ranged", false)) and not bool(x.get("unarmed", false)))

func no_reaction_spells(c: Dictionary) -> void:
	c.toggles["auto_fix"] = {"shield": "never", "absorb_elements": "never", "silvery_barbs": "never", "counterspell": "never"}

func zones_of(sid: String) -> Array:
	return eng.s.zones.filter(func(z): return str(z.get("spell", "")) == sid)

func log_has(txt: String) -> bool:
	return PF.log_text(eng).contains(txt)

## Damage a strike by `c` deals the 500-HP dummy (AC 10) with the d20 on `face` and every damage die on `die`.
func strike(c: Dictionary, aid: String, face := 15, die := 1, setup := Callable()) -> int:
	var t := dummy(c.pos + Vector2i(1, 0))
	PF.fight(eng, c)
	if setup.is_valid():
		setup.call()
	PF.all_dice(die)
	PF.d20([face], face)
	var h0: int = int(t.hp)
	eng.execute(c.id, aid, {"targets": [t.id]})
	PF.real_dice()
	return h0 - int(t.hp)

# ---------------------------------------------------------------- class features

func _improved_divine_smite() -> void:
	print("== Improved Divine Smite (PHB 85)")
	var dmg := {}
	for lv in [10, 11]:
		board()
		var p := pc("paladin", Vector2i(4, 4), lv, {"paladin": {"equipment": {"armor": "chain_mail", "shield": true, "weapons": ["longsword", "javelin", "light_crossbow"], "weapon_bonus": 0, "armor_bonus": 0}}})
		dmg[lv] = {"sword": strike(p, melee_id(p))}
		board()
		p = pc("paladin", Vector2i(4, 4), lv, {"paladin": {"equipment": {"armor": "chain_mail", "shield": true, "weapons": ["longsword", "javelin", "light_crossbow"], "weapon_bonus": 0, "armor_bonus": 0}}})
		dmg[lv].crit = strike(p, melee_id(p), 20)
		board()
		p = pc("paladin", Vector2i(4, 4), lv, {"paladin": {"equipment": {"armor": "chain_mail", "shield": true, "weapons": ["longsword", "javelin", "light_crossbow"], "weapon_bonus": 0, "armor_bonus": 0}}})
		var pp := p
		dmg[lv].smite = strike(p, melee_id(p), 15, 1, func(): pp.toggles["smite"] = 1)
		board()
		p = pc("paladin", Vector2i(4, 4), lv, {"paladin": {"equipment": {"armor": "chain_mail", "shield": true, "weapons": ["longsword", "javelin", "light_crossbow"], "weapon_bonus": 0, "armor_bonus": 0}}})
		dmg[lv].thrown = strike(p, attack_id(p, func(x): return bool(x.get("thrown", false))), 15)
		board()
		p = pc("paladin", Vector2i(4, 4), lv, {"paladin": {"equipment": {"armor": "chain_mail", "shield": true, "weapons": ["longsword", "javelin", "light_crossbow"], "weapon_bonus": 0, "armor_bonus": 0}}})
		Inventory.add(p, "crossbow_bolts", 20)
		dmg[lv].bow = strike(p, attack_id(p, func(x): return not bool(x.get("melee", true)) and not bool(x.get("thrown", false))), 15, 4)
		board()
		p = pc("paladin", Vector2i(4, 4), lv)
		dmg[lv].fist = strike(p, attack_id(p, func(x): return bool(x.get("unarmed", false))), 15)
	check(int(dmg[11].sword) - int(dmg[10].sword) == 1, "PHB 85: paladin 11th: a melee weapon hit deals 1d8 radiant more (every die on 1: +1)")
	check(int(dmg[11].crit) - int(dmg[10].crit) == 2, "PHB 196: a critical hit doubles that die too (+2)")
	check(int(dmg[11].smite) - int(dmg[11].sword) == 2 and int(dmg[10].smite) - int(dmg[10].sword) == 2, "PHB 85: it stacks with Divine Smite (2d8 more on a 1st-level slot)")
	check(int(dmg[11].thrown) - int(dmg[10].thrown) == 1, "PHB 85: a thrown javelin is still a melee weapon: +1d8 (my call: the feature names the weapon, not the attack)")
	check(dmg[11].bow == dmg[10].bow and int(dmg[10].bow) > 0, "PHB 85: a ranged weapon (light crossbow) gets nothing")
	check(dmg[11].fist == dmg[10].fist, "PHB 85, SAC: an unarmed strike is no weapon: nothing")

func _cleansing_touch() -> void:
	print("== Cleansing Touch (PHB 85)")
	board()
	var p := pc("paladin", Vector2i(4, 4), 14)
	check(pc("paladin", Vector2i(20, 14), 13).get("features", {}).has("cleansing_touch") == false and p.features.has("cleansing_touch"), "PHB 85: paladin 14th")
	check(eng.res_left(p, "cleansing_touch") == 4 and int(p.mods.cha) == 4, "PHB 85: uses = Charisma modifier (4), per long rest")
	var ally := pc("rogue", Vector2i(5, 4), 14)
	var foe := dummy(Vector2i(12, 4))
	PF.fight(eng, p)
	cond(ally, "paralyzed", foe, 10, {"spell": "hold_person"})
	cond(ally, "blessed", p, 10, {"spell": "bless", "cond": ""})
	check(eng.execute(p.id, "cleansing_touch", {"targets": [ally.id]}), "PHB 85: an action, touching a willing creature")
	check(not eng.has_cond(ally, "paralyzed") and ally.effects.any(func(e): return str(e.get("spell", "")) == "bless"), "PHB 85: one spell ends (the enemy's Hold Person first; Bless stays)")
	check(eng.res_left(p, "cleansing_touch") == 3, "PHB 85: one use spent")
	PF.give_turn(eng, p)
	check(not eng.execute(p.id, "cleansing_touch", {"targets": [foe.id]}), "PHB 85: not on an unwilling creature")
	cond(foe, "poisoned", foe, 10)
	ally.effects = ally.effects.filter(func(e): return str(e.get("spell", "")) == "")
	cond(ally, "poisoned", foe, 10)
	check(not eng.execute(p.id, "cleansing_touch", {"targets": [ally.id]}), "PHB 85: a poison that is no spell can't be ended")
	cond(p, "blinded", foe, 10, {"spell": "blindness_deafness"})
	check(eng.execute(p.id, "cleansing_touch", {"targets": [p.id]}) and not eng.has_cond(p, "blinded"), "PHB 85: on yourself")
	p.resources["cleansing_touch"].cur = 0
	PF.give_turn(eng, p)
	cond(p, "blinded", foe, 10, {"spell": "blindness_deafness"})
	check(not eng.execute(p.id, "cleansing_touch", {"targets": [p.id]}), "PHB 85: no uses left: nothing")
	eng.long_rest()
	check(eng.res_left(p, "cleansing_touch") == 4, "PHB 85: a long rest restores them")

func _diamond_soul() -> void:
	print("== Diamond Soul (PHB 79)")
	board()
	var m13 := pc("monk", Vector2i(10, 10), 13)
	var mk := pc("monk", Vector2i(4, 4), 14)
	check(int(mk.save_bonus.int) == int(mk.mods.int) + 5 and int(m13.save_bonus.int) == int(m13.mods.int), "PHB 79: monk 14th: proficiency in every saving throw (INT +5)")
	check(int(mk.save_bonus.cha) == int(mk.mods.cha) + 5, "PHB 79: Charisma too")
	var foe := dummy(Vector2i(8, 4))
	PF.fight(eng, foe)
	var dex: int = int(mk.save_bonus.dex)
	var ki0: int = eng.res_left(mk, "ki")
	PF.d20([2, 18], 10)
	var ok: bool = eng.saving_throw(mk, "dex", 2 + dex + 1, foe, {})
	check(ok and eng.res_left(mk, "ki") == ki0 - 1, "PHB 79: a failed save: 1 ki to reroll it (2 fails, 18 passes)")
	PF.d20([12, 2], 10)
	ok = eng.saving_throw(mk, "dex", 13 + dex, foe, {})
	check(not ok and eng.res_left(mk, "ki") == ki0 - 2, "PHB 79: the second roll stands, even if lower")
	PF.d20([18], 10)
	eng.saving_throw(mk, "dex", 2 + dex, foe, {})
	check(eng.res_left(mk, "ki") == ki0 - 2, "PHB 79: no ki spent on a save that passes")
	mk.resources["ki"].cur = 0
	PF.d20([2, 18], 10)
	check(not eng.saving_throw(mk, "dex", 2 + dex + 1, foe, {}), "PHB 79: no ki: no reroll")
	m13.resources["ki"].cur = 5
	PF.d20([2, 18], 10)
	check(not eng.saving_throw(m13, "dex", 2 + int(m13.save_bonus.dex) + 1, foe, {}), "PHB 79: a 13th-level monk can't")
	PF.real_dice()

func _reliable_talent() -> void:
	print("== Reliable Talent (PHB 96)")
	board()
	var rg := pc("rogue", Vector2i(4, 4), 11)
	var r10 := pc("rogue", Vector2i(8, 4), 10)
	PF.d20([], 1)
	check(int(eng.ability_check(rg, {"skill": "stealth", "log": false}).roll) == 10, "PHB 96: rogue 11th: a proficient check treats a d20 of 1 as 10")
	check(int(eng.ability_check(rg, {"skill": "insight", "log": false}).roll) == 10, "PHB 96: any proficient skill (Insight)")
	check(int(eng.ability_check(rg, {"tool": "thieves_tools", "log": false}).roll) == 10, "PHB 96: a tool it is proficient with (thieves' tools)")
	check(int(eng.ability_check(rg, {"skill": "athletics", "log": false}).roll) == 1, "PHB 96: a check with no proficiency stays a 1")
	check(int(eng.ability_check(rg, {"ability": "str", "log": false}).roll) == 1, "PHB 96: a plain ability check stays a 1")
	check(int(eng.ability_check(r10, {"skill": "stealth", "log": false}).roll) == 1, "PHB 96: a 10th-level rogue: no")
	PF.d20([], 14)
	check(int(eng.ability_check(rg, {"skill": "stealth", "log": false}).roll) == 14, "PHB 96: a roll of 10 or more stands")
	PF.real_dice()

func _misdirection() -> void:
	print("== Misdirection (XGtE 46)")
	for lv in [12, 13]:
		board()
		var rg := pc("rogue", Vector2i(5, 5), lv)
		var shield := dummy(Vector2i(6, 5))
		var archer := PF.add_mon(eng, "goblin", Vector2i(12, 5))
		PF.fight(eng, archer)
		var h_r: int = int(rg.hp)
		var h_s: int = int(shield.hp)
		PF.all_dice(3)
		PF.d20([18], 18)
		eng.execute(archer.id, attack_id(archer, func(x): return not bool(x.get("melee", true))), {"targets": [rg.id]})
		PF.real_dice()
		if lv == 13:
			check(int(rg.hp) == h_r and int(shield.hp) < h_s, "XGtE 46: rogue 13th: the shot at the rogue goes to the creature giving it cover")
			check(not eng.can_react(rg), "XGtE 46: it takes the rogue's reaction")
		else:
			check(int(rg.hp) < h_r and int(shield.hp) == h_s, "XGtE 46: a 12th-level rogue is hit")
	board()
	var rg2 := pc("rogue", Vector2i(5, 5), 13)
	dummy(Vector2i(5, 7))
	var archer2 := PF.add_mon(eng, "goblin", Vector2i(12, 5))
	PF.fight(eng, archer2)
	var h2: int = int(rg2.hp)
	PF.all_dice(3)
	PF.d20([18], 18)
	eng.execute(archer2.id, attack_id(archer2, func(x): return not bool(x.get("melee", true))), {"targets": [rg2.id]})
	PF.real_dice()
	check(int(rg2.hp) < h2 and eng.can_react(rg2), "XGtE 46: a creature beside it that gives no cover against the shot: no Misdirection")

func _blindsense() -> void:
	print("== Blindsense (PHB 96)")
	board()
	var rg := pc("rogue", Vector2i(5, 5), 14)
	var r13 := pc("rogue", Vector2i(5, 12), 13)
	var near := PF.add_mon(eng, "goblin", Vector2i(7, 5))
	var far := PF.add_mon(eng, "goblin", Vector2i(9, 5))
	var near13 := PF.add_mon(eng, "goblin", Vector2i(7, 12))
	for g in [near, far, near13]:
		g.hidden = true
	check(eng.enemies_of(rg).has(near), "PHB 96: rogue 14th: knows where a hidden creature within 10 ft is")
	check(not eng.enemies_of(rg).has(far), "PHB 96: not one 20 ft away")
	check(not eng.enemies_of(r13).has(near13), "PHB 96: a 13th-level rogue doesn't")
	check(eng.attack_advantage(rg, near, true) < 0, "PHB 195: knowing where it is isn't seeing it: attacks have disadvantage")
	cond(rg, "deafened", rg, 10)
	check(not eng.enemies_of(rg).has(near), "PHB 96: only while it can hear")
	rg.effects = []
	near.hidden = false
	cond(near, "invisible", near, 10)
	check(eng.enemies_of(rg).has(near) and eng.attack_advantage(rg, near, true) < 0, "PHB 96: an invisible one within 10 ft: located, still unseen (disadvantage)")
	near.effects = []
	PF.fight(eng, near)
	PF.clear_log(eng)
	eng._resolve_hide(near, 30, "")
	check(not bool(near.get("hidden", false)) and log_has("Blindsense"), "PHB 96: a creature within 10 ft can't hide from it")

func _master_scrivener() -> void:
	print("== Master Scrivener (TCoE 78)")
	check(not Crafting.is_master_scrivener(PF.sheet("wizard", 10)) and Crafting.is_master_scrivener(PF.sheet("wizard", 11)), "TCoE 78: Scribes 10th (character 11)")
	var sh: Dictionary = PF.sheet("wizard", 11)
	var can: Array = Crafting.scrivener_spells(sh)
	check("magic_missile" in can and "hold_person" in can, "TCoE 78: a 1st- or 2nd-level spell from the book with a casting time of 1 action")
	check(not "shield" in can and not "fireball" in can and not "find_familiar" in can, "TCoE 78: not a reaction (Shield), a 3rd-level spell or a 1-hour casting")
	check(Crafting.scribe_cost(3, true) * 2 == Crafting.scribe_cost(3, false) and Crafting.scribe_halves(3, true) * 2 == Crafting.scribe_halves(3, false), "TCoE 78: scribing a scroll with the quill: half the gold and half the time")
	board()
	var w := wiz(Vector2i(4, 4), 11, ["magic_missile", "shield"])
	var rg := pc("rogue", Vector2i(4, 6), 11)
	var orc := dummy(Vector2i(10, 4))
	eng.long_rest()
	check(bool(w.get("scriv_ready", false)), "TCoE 78: after a long rest it may make one scroll")
	check(Crafting.scrivener_problem(sh, w, "shield") != "", "TCoE 78: refused for Shield")
	var nm: String = Crafting.scrivener_make(w, "magic_missile")
	var e: Dictionary = {}
	for x in Inventory.list(w):
		if str(x.get("scriv", "")) != "":
			e = x
	check(not e.is_empty() and str(e.id) == "spell_scroll_2" and not bool(w.scriv_ready), "TCoE 78: one scroll, the spell one level higher (a 2nd-level scroll)")
	check(Crafting.scrivener_problem(sh, w, "magic_missile") != "", "TCoE 78: only one per long rest")
	var copy := Inventory.add(rg, "spell_scroll_2", 1, {"spell": "magic_missile", "scriv": str(w.id)})
	PF.fight(eng, w)
	var ra: Dictionary = action(rg, "inv:cast:" + str(copy.uid))
	check(not ra.is_empty() and not bool(ra.get("enabled", true)), "TCoE 78: unintelligible to anyone else")
	var h0: int = int(orc.hp)
	PF.all_dice(1)
	var slots0: Array = w.slots_used.duplicate()
	check(eng.execute(w.id, "inv:cast:" + str(e.uid), {"targets": [orc.id]}), "TCoE 78: read as an action")
	PF.real_dice()
	check(h0 - int(orc.hp) == 8, "TCoE 78: Magic Missile at 2nd level: four darts (8 on 1s)")
	check(w.slots_used == slots0, "DMG 200: no spell slot spent")
	check(not Inventory.list(w).any(func(x): return str(x.get("scriv", "")) != ""), "TCoE 78: the spell vanishes once cast")
	w.scriv_ready = true
	Crafting.scrivener_make(w, "magic_missile")
	eng.end_combat()
	eng.long_rest()
	check(not Inventory.list(w).any(func(x): return str(x.get("scriv", "")) != ""), "TCoE 78: an unused one fades at the wizard's next long rest")
	check(bool(w.scriv_ready), "TCoE 78: and a new one may be made")

# ---------------------------------------------------------------- 6th-level spells

func _heal() -> void:
	print("== Heal (PHB 250)")
	board()
	var cl := caster("cleric", Vector2i(4, 4), 13, ["heal", "harm"])
	var p := pc("paladin", Vector2i(6, 4), 14)
	var z := PF.add_mon(eng, "zombie", Vector2i(8, 4), "party")
	PF.fight(eng, cl)
	p.hp = 5
	cond(p, "blinded", z, 10)
	cond(p, "deafened", z, 10)
	eng.add_effect(p, {"name": "Contagion", "spell": "contagion", "disease": true, "src": z.id, "rounds": 99, "tick_cid": "none", "mods": {}})
	check(cast(cl, "heal", [p], {"slot": 6}), "PHB 250: an action")
	check(int(p.hp) == mini(75, int(p.max_hp)), "PHB 250: 70 hit points")
	check(not eng.has_cond(p, "blinded") and not eng.has_cond(p, "deafened"), "PHB 250: it ends blindness and deafness")
	check(not p.effects.any(func(e): return bool(e.get("disease", false))), "PHB 250: and any disease")
	PF.give_turn(eng, cl)
	p.hp = 5
	cast(cl, "heal", [p], {"slot": 7})
	check(int(p.hp) == mini(85, int(p.max_hp)), "PHB 250: at 7th level: 80")
	PF.give_turn(eng, cl)
	z.hp = 1
	cl.slots_used[5] = 0
	cast(cl, "heal", [z], {"slot": 6})
	check(int(z.hp) == 1, "PHB 250: no effect on undead")

func _harm() -> void:
	print("== Harm (PHB 249)")
	board()
	var cl := caster("cleric", Vector2i(4, 4), 13, ["harm", "heal", "lesser_restoration"])
	var orc := dummy(Vector2i(8, 4))
	PF.fight(eng, cl)
	PF.all_dice(1)
	PF.d20([], 2)
	cast(cl, "harm", [orc], {"slot": 6})
	check(int(orc.hp) == 486 and int(orc.max_hp) == 486, "PHB 249: a failed CON save: 14d6 necrotic (14) and the maximum drops by as much")
	eng.end_combat()
	eng.pass_time(599)
	check(int(orc.max_hp) == 486, "PHB 249: the cut lasts an hour...")
	eng.pass_time(2)
	check(int(orc.max_hp) == 500, "PHB 249: ...then the maximum comes back")
	PF.fight(eng, cl)
	PF.give_turn(eng, cl)
	cl.slots_used[5] = 0
	var h0: int = int(orc.hp)
	PF.d20([], 20)
	cast(cl, "harm", [orc], {"slot": 6})
	check(h0 - int(orc.hp) == 7 and int(orc.max_hp) == 500, "PHB 249: a success: half (7), the maximum untouched")
	PF.give_turn(eng, cl)
	cl.slots_used[5] = 0
	orc.hp = 10
	PF.d20([], 2)
	cast(cl, "harm", [orc], {"slot": 6})
	check(int(orc.hp) == 1, "PHB 249: it can't take the target below 1 hit point")
	PF.give_turn(eng, cl)
	cl.slots_used[5] = 0
	eng.remove_effects_where(orc, func(e): return str(e.get("tag", "")) == "harm_cut")
	orc.hp = 400
	PF.d20([], 2)
	cast(cl, "harm", [orc], {"slot": 6})
	check(int(orc.max_hp) == 486, "PHB 249: cut again")
	PF.give_turn(eng, cl)
	orc.team = "party"
	eng.refresh_teams()
	PF.d20([], 20)
	eng.teleport(orc, Vector2i(5, 4))
	cast(cl, "lesser_restoration", [orc], {"slot": 2})
	check(int(orc.max_hp) == 500, "PHB 249: an effect that removes a disease (Lesser Restoration) gives the maximum back early")
	orc.team = "enemy"
	eng.refresh_teams()
	# Divine Health: the paladin is immune to disease (my call: the damage lands, the cut doesn't).
	var p := pc("paladin", Vector2i(6, 6), 14)
	p.team = "enemy"
	eng.refresh_teams()
	PF.give_turn(eng, cl)
	cl.slots_used[5] = 0
	var hp0: int = int(p.hp)
	var mx0: int = int(p.max_hp)
	PF.d20([], 2)
	cast(cl, "harm", [p], {"slot": 6})
	PF.real_dice()
	check(hp0 - int(p.hp) == 14 and int(p.max_hp) == mx0, "PHB 82, 249: Divine Health: the damage, but no cut to the maximum (my call)")

func _blade_barrier() -> void:
	print("== Blade Barrier (PHB 217)")
	board(30, 26)
	var cl := caster("cleric", Vector2i(2, 12), 11, ["blade_barrier"])
	var in_wall := dummy(Vector2i(12, 12))
	var walker := dummy(Vector2i(14, 14))
	var behind := dummy(Vector2i(16, 12))
	PF.fight(eng, cl)
	PF.all_dice(1)
	PF.d20([], 2)
	check(cast(cl, "blade_barrier", [], {"cell": Vector2i(12, 12)}), "PHB 217: an action, range 90 ft")
	var z: Array = zones_of("blade_barrier")
	check(z.size() == 1 and conc(cl) == "blade_barrier" and int(z[0].rounds) == 100, "PHB 217: concentration, up to 10 minutes")
	check(int(in_wall.hp) == 500, "PHB 217: casting it deals nothing: only entering it or starting a turn in it does")
	check(z.size() == 1 and z[0].cells.size() >= 20 and z[0].cells.size() <= 21, "PHB 217: a wall up to 100 ft long (%d squares)" % (z[0].cells.size() if z.size() > 0 else 0))
	PF.give_turn(eng, in_wall)
	check(int(in_wall.hp) == 494, "PHB 217: a creature starting its turn in it: DEX save, 6d10 slashing (6)")
	PF.give_turn(eng, in_wall)
	PF.d20([], 20)
	var h1: int = int(in_wall.hp)
	PF.give_turn(eng, in_wall)
	check(h1 - int(in_wall.hp) == 3, "PHB 217: half on a save (3)")
	PF.give_turn(eng, walker)
	PF.d20([], 2)
	var spot: Vector2i = Vector2i(-1, -1)
	for q in z[0].cells:
		if eng.cheb(q, walker.pos) <= 2 and eng.creature_at(q, "").is_empty():
			spot = q
			break
	var r: Dictionary = eng.reachable(walker, 30)
	var step_cost: int = int(r.get(spot, {}).get("cost", 0)) if spot.x >= 0 else 0
	eng.move(walker, spot)
	check(int(walker.hp) == 494, "PHB 217: a creature entering it for the first time on a turn: the save and the damage")
	check(step_cost >= 2 * 5 * eng.cheb(spot, Vector2i(14, 14)) or bool(z[0].data.get("difficult", false)), "PHB 217: its space is difficult terrain")
	check(eng.wall_cover(cl, behind) == 5, "PHB 217: three-quarters cover for a creature behind it")
	PF.real_dice()
	# The ring: 60 ft across.
	board(30, 18)
	cl = caster("cleric", Vector2i(2, 8), 11, ["blade_barrier"])
	PF.fight(eng, cl)
	cast(cl, "blade_barrier", [], {"cell": Vector2i(14, 8), "opts": {"shape": "ring"}})
	z = zones_of("blade_barrier")
	var span := 0
	if z.size() == 1:
		var xs: Array = z[0].cells.map(func(q): return q.x)
		span = (int(xs.max()) - int(xs.min()) + 1) * 5
	check(span >= 55 and span <= 65, "PHB 217: or a ring up to 60 ft across (%d ft)" % span)

func _globe() -> void:
	print("== Globe of Invulnerability (PHB 245)")
	board(30, 16)
	var w := wiz(Vector2i(10, 8), 12, ["globe_of_invulnerability"])
	var buddy := pc("rogue", Vector2i(12, 8), 12)
	var cl := caster("cleric", Vector2i(13, 8), 11, ["cure_wounds", "heal"])
	var inner := caster("cleric", Vector2i(11, 9), 11, ["cure_wounds"])
	var foe := wiz(Vector2i(20, 11), 12, ["magic_missile", "fireball", "disintegrate"])
	foe.team = "enemy"
	var orc := dummy(Vector2i(15, 8))
	eng.refresh_teams()
	PF.fight(eng, w)
	check(cast(w, "globe_of_invulnerability"), "PHB 245: an action")
	check(conc(w) == "globe_of_invulnerability", "PHB 245: concentration, up to 1 minute")
	PF.give_turn(eng, foe)
	PF.all_dice(1)
	var hw: int = int(w.hp)
	cast(foe, "magic_missile", [w], {"slot": 1})
	check(int(w.hp) == hw, "PHB 245: a 1st-level spell from outside can't affect a creature inside")
	PF.give_turn(eng, foe)
	var hb: int = int(buddy.hp)
	var ho: int = int(orc.hp)
	PF.d20([], 2)
	cast(foe, "fireball", [], {"cell": Vector2i(12, 8), "slot": 5})
	check(int(buddy.hp) == hb and int(w.hp) == hw, "PHB 245: even a Fireball cast with a 5th-level slot doesn't touch those inside")
	check(int(orc.hp) < ho, "PHB 245: those outside the globe in the blast are burned")
	PF.give_turn(eng, foe)
	PF.d20([], 2)
	cast(foe, "disintegrate", [buddy])
	check(int(buddy.hp) < hb, "PHB 245: a 6th-level spell gets through")
	PF.give_turn(eng, cl)
	buddy.hp = 10
	cast(cl, "cure_wounds", [buddy], {"slot": 5})
	check(int(buddy.hp) == 10, "PHB 245: friendly spells from outside are stopped too (Cure Wounds)")
	PF.give_turn(eng, inner)
	cast(inner, "cure_wounds", [buddy], {"slot": 1})
	check(int(buddy.hp) > 10, "PHB 245: a spell cast inside the globe works on those inside")
	PF.give_turn(eng, w)
	eng.teleport(w, Vector2i(18, 8))
	PF.give_turn(eng, foe)
	hw = int(w.hp)
	var globe_left: bool = zones_of("globe_of_invulnerability").size() == 1 and not zones_of("globe_of_invulnerability")[0].cells.has(w.pos)
	cast(foe, "magic_missile", [w], {"slot": 1})
	check(int(w.hp) < hw and globe_left, "PHB 245: the globe doesn't move: the wizard who leaves it can be hit")
	PF.real_dice()
	# A 7th-level slot: 6th-level spells are stopped too.
	board(30, 16)
	w = wiz(Vector2i(10, 8), 14, ["globe_of_invulnerability"])
	foe = wiz(Vector2i(24, 8), 12, ["disintegrate"])
	foe.team = "enemy"
	eng.refresh_teams()
	PF.fight(eng, w)
	cast(w, "globe_of_invulnerability", [], {"slot": 7})
	PF.give_turn(eng, foe)
	hw = int(w.hp)
	PF.all_dice(1)
	PF.d20([], 2)
	cast(foe, "disintegrate", [w])
	PF.real_dice()
	check(int(w.hp) == hw, "PHB 245: at 7th level it stops 6th-level spells too")

func _disintegrate() -> void:
	print("== Disintegrate (PHB 233)")
	board()
	var w := wiz(Vector2i(4, 4), 12, ["disintegrate"])
	var orc := dummy(Vector2i(8, 4))
	PF.fight(eng, w)
	PF.all_dice(1)
	PF.d20([], 2)
	cast(w, "disintegrate", [orc])
	check(int(orc.hp) == 450, "PHB 233: a failed DEX save: 10d6 + 40 force (50)")
	PF.give_turn(eng, w)
	w.slots_used[5] = 0
	PF.d20([], 20)
	cast(w, "disintegrate", [orc])
	check(int(orc.hp) == 450, "PHB 233: a success: no damage at all")
	PF.give_turn(eng, w)
	w.slots_used[5] = 0
	orc.hp = 30
	PF.d20([], 2)
	cast(w, "disintegrate", [orc])
	check(int(orc.hp) <= 0 and bool(orc.get("body_gone", false)), "PHB 233: brought to 0 hit points: a pile of fine gray dust")
	var hero := pc("rogue", Vector2i(4, 8), 12)
	hero.team = "enemy"
	eng.refresh_teams()
	hero.hp = 20
	PF.give_turn(eng, w)
	w.slots_used[5] = 0
	PF.d20([], 2)
	cast(w, "disintegrate", [hero])
	check(bool(hero.death.dead), "PHB 233: a character brought to 0 is dead, no death saves")
	check(eng.raise_dead_refusal(hero, 10) != "", "PHB 233: nothing left for Raise Dead (only True Resurrection or Wish)")
	board()
	w = wiz(Vector2i(4, 4), 14, ["disintegrate"])
	orc = dummy(Vector2i(8, 4))
	PF.fight(eng, w)
	PF.all_dice(1)
	PF.d20([], 2)
	cast(w, "disintegrate", [orc], {"slot": 7})
	PF.real_dice()
	check(int(orc.hp) == 447, "PHB 233: +3d6 for each slot level above 6th (53)")

func _chain_lightning() -> void:
	print("== Chain Lightning (PHB 221)")
	board(30, 12)
	var w := wiz(Vector2i(2, 5), 12, ["chain_lightning"])
	var o1 := dummy(Vector2i(10, 5))
	var o2 := dummy(Vector2i(12, 5))
	var o3 := dummy(Vector2i(14, 5))
	var o4 := dummy(Vector2i(16, 5))
	var o5 := dummy(Vector2i(17, 5))
	PF.fight(eng, w)
	PF.all_dice(1)
	PF.d20([], 2)
	cast(w, "chain_lightning", [o1, o2, o5, o3])
	check(int(o1.hp) == 490 and int(o2.hp) == 490 and int(o3.hp) == 490, "PHB 221: the first target and others within 30 ft of it: 10d8 lightning (10) on a failed save")
	check(int(o5.hp) == 500, "PHB 221: a creature 35 ft from the first one can't be chosen")
	PF.give_turn(eng, w)
	w.slots_used[5] = 0
	PF.d20([], 20)
	cast(w, "chain_lightning", [o1, o2, o3, o4, o5])
	check(int(o1.hp) == 485 and int(o4.hp) == 495, "PHB 221: half on a success (5)")
	check(int(o5.hp) == 500, "PHB 221: four bolts at most at 6th level")
	board(30, 12)
	w = wiz(Vector2i(2, 5), 14, ["chain_lightning"])
	var os: Array = []
	for x in [10, 11, 12, 13, 14, 15]:
		os.append(dummy(Vector2i(x, 5)))
	PF.fight(eng, w)
	PF.d20([], 2)
	cast(w, "chain_lightning", os, {"slot": 7})
	PF.real_dice()
	check(os.filter(func(o): return int(o.hp) < 500).size() == 5, "PHB 221: one more bolt for each slot level above 6th (five at 7th)")

# ---------------------------------------------------------------- 7th-level spells

func _forcecage() -> void:
	print("== Forcecage (PHB 243)")
	board(30, 16)
	var w := wiz(Vector2i(2, 8), 14, ["forcecage", "dispel_magic", "disintegrate"])
	w.coins = {"cp": 0, "sp": 0, "ep": 0, "gp": 1600, "pp": 0}
	var orc := dummy(Vector2i(10, 8))
	var other := dummy(Vector2i(13, 8))
	PF.fight(eng, w)
	check(cast(w, "forcecage", [], {"cell": Vector2i(10, 8), "opts": {"mode": "box"}}), "PHB 243: an action, range 100 ft")
	var zs: Array = zones_of("forcecage")
	check(zs.size() == 1 and zs[0].cells.size() == 4, "PHB 243: a box 10 ft on a side")
	check(int(w.coins.gp) == 100, "PHB 243: the 1,500 gp of ruby dust is used up")
	check(conc(w) == "" and zs.size() == 1 and int(zs[0].rounds) == 600, "PHB 243: no concentration; it lasts 1 hour")
	var r: Dictionary = eng.reachable(orc, 30)
	check(r.keys().all(func(q): return q in zs[0].cells), "PHB 243: the creature inside can't leave it")
	r = eng.reachable(other, 30)
	check(not r.keys().any(func(q): return q in zs[0].cells), "PHB 243: nothing gets in either")
	check(not eng.los(w, orc), "PHB 243: the box's solid walls stop spells and attacks")
	PF.give_turn(eng, w)
	var h0: int = int(orc.hp)
	cast(w, "fire_bolt", [orc], {"slot": 0})
	check(int(orc.hp) == h0, "PHB 243: a Fire Bolt from outside doesn't reach the creature inside")
	PF.give_turn(eng, w)
	cast(w, "dispel_magic", [orc], {"slot": 3, "cell": orc.pos})
	check(zones_of("forcecage").size() == 1, "PHB 243: Dispel Magic can't end it")
	PF.give_turn(eng, w)
	var da: Dictionary = action_named(w, "Disintegrate the Forcecage")
	check(not da.is_empty() and eng.execute(w.id, str(da.id), {}) and zones_of("forcecage").is_empty(), "PHB 233: Disintegrate destroys it")
	check(eng.reachable(orc, 30).size() > 4, "PHB 233: the creature is free")
	# The cage: bars let attacks through, not creatures.
	board(30, 16)
	w = wiz(Vector2i(2, 8), 14, ["forcecage"])
	w.coins = {"cp": 0, "sp": 0, "ep": 0, "gp": 1500, "pp": 0}
	orc = dummy(Vector2i(10, 8))
	PF.fight(eng, w)
	cast(w, "forcecage", [], {"cell": Vector2i(10, 8), "opts": {"mode": "cage"}})
	zs = zones_of("forcecage")
	check(zs.size() == 1 and zs[0].cells.size() == 16, "PHB 243: a cage 20 ft on a side")
	check(eng.los(w, orc), "PHB 243: spells and attacks pass between the bars")
	r = eng.reachable(orc, 60)
	check(r.keys().all(func(q): return q in zs[0].cells), "PHB 243: but the creature can't walk out")
	PF.give_turn(eng, w)
	check(not cast(w, "forcecage", [], {"cell": Vector2i(20, 8), "opts": {"mode": "box"}}) and zones_of("forcecage").size() == 1, "PHB 243: no ruby dust left: no second cage")
	# Teleporting out: a Charisma save.
	board(30, 16)
	w = wiz(Vector2i(2, 8), 14, ["forcecage"])
	w.coins = {"cp": 0, "sp": 0, "ep": 0, "gp": 1500, "pp": 0}
	var mage := wiz(Vector2i(10, 8), 12, ["misty_step"])
	mage.team = "enemy"
	eng.refresh_teams()
	PF.fight(eng, w)
	cast(w, "forcecage", [], {"cell": Vector2i(10, 8), "opts": {"mode": "box"}})
	PF.give_turn(eng, mage)
	PF.d20([], 1)
	cast(mage, "misty_step", [], {"cell": Vector2i(14, 8), "slot": 2})
	check(mage.pos == Vector2i(10, 8) and int(mage.slots_used[1]) == 1, "PHB 243: a failed CHA save: no way out, and the spell is wasted")
	PF.give_turn(eng, mage)
	PF.d20([], 20)
	cast(mage, "misty_step", [], {"cell": Vector2i(14, 8), "slot": 2})
	PF.real_dice()
	check(mage.pos == Vector2i(14, 8), "PHB 243: a success: the teleport carries it out")

func _etherealness() -> void:
	print("== Etherealness (PHB 238)")
	board(24, 12)
	var cl := caster("cleric", Vector2i(4, 5), 13, ["etherealness"])
	var orc := dummy(Vector2i(5, 5))
	for y in range(0, 12):
		eng.set_cell(Vector2i(8, y), EngineBase.WALL)
	PF.fight(eng, cl)
	check(cast(cl, "etherealness"), "PHB 238: an action")
	check(cl.effects.any(func(e): return int(e.get("rounds", 0)) == 4800), "PHB 238: up to 8 hours, no concentration")
	check(not eng.enemies_of(orc).has(cl) and not eng.can_see(orc, cl), "PHB 238: creatures not on the Ethereal Plane can't perceive it")
	check(not eng.enemies_of(cl).has(orc), "PHB 238: and it can't affect them")
	var r: Dictionary = eng.reachable(cl, 30)
	check(r.has(Vector2i(9, 5)), "PHB 238: it moves through walls")
	var spider := dummy(Vector2i(10, 7), "phase_spider")
	eng._ethereal_jaunt(spider)
	check(eng.enemies_of(cl).has(spider) and eng.enemies_of(spider).has(cl), "PHB 238: other creatures on the Ethereal Plane it can affect, and be affected by")
	eng.move(cl, Vector2i(8, 5))
	check(cl.pos == Vector2i(8, 5), "PHB 238: it can stand inside a wall")
	PF.give_turn(eng, cl)
	var hp0: int = int(cl.hp)
	var back: Dictionary = action_named(cl, "Return from the Ethereal")
	check(not back.is_empty() and str(back.get("cost", "")) == "action", "PHB 238: an action ends it")
	eng.execute(cl.id, str(back.get("id", "")), {})
	check(cl.pos != Vector2i(8, 5) and eng.cell(cl.pos) != EngineBase.WALL, "PHB 238: back in a wall: shunted to the nearest open space")
	check(hp0 - int(cl.hp) == 10, "PHB 238: force damage twice the feet moved (5 ft: 10)")
	check(eng.enemies_of(orc).has(cl), "PHB 238: back on the plane it came from")
	# 8th level: three more willing creatures within 10 ft.
	board(24, 12)
	cl = caster("cleric", Vector2i(4, 5), 15, ["etherealness"])
	var a1 := pc("rogue", Vector2i(5, 5), 14)
	var a2 := pc("monk", Vector2i(4, 6), 14)
	var a3 := pc("paladin", Vector2i(6, 6), 14)
	var a4 := pc("wizard", Vector2i(12, 5), 14)
	PF.fight(eng, cl)
	cast(cl, "etherealness", [a1, a2, a3, a4], {"slot": 8})
	var eth: Array = [cl, a1, a2, a3, a4].filter(func(o): return eng.rope_space(o) != "")
	check(eth.size() == 4 and not eth.has(a4), "PHB 238: at 8th level three more willing creatures within 10 ft come along (not one 40 ft off)")
	check(eng.same_space(cl, a1) and eng.same_space(a1, a2), "PHB 238: they share the Ethereal Plane")

func _teleport() -> void:
	print("== Teleport (PHB 281)")
	board(40, 16)
	var w := wiz(Vector2i(3, 8), 14, ["teleport"])
	var rg := pc("rogue", Vector2i(3, 9), 14)
	var mk := pc("monk", Vector2i(4, 8), 14)
	var cl := pc("cleric", Vector2i(20, 14), 14)
	PF.fight(eng, w)
	PF.all_dice(1)
	Dice.fix(100, 60)
	check(cast(w, "teleport", [rg, mk, cl], {"cell": Vector2i(32, 8)}), "PHB 281: an action")
	check(eng.cheb(w.pos, Vector2i(32, 8)) <= 1, "PHB 281: a place it can see is very familiar: 25-100 on target")
	check(eng.cheb(rg.pos, Vector2i(32, 8)) <= 2 and eng.cheb(mk.pos, Vector2i(32, 8)) <= 2, "PHB 281: willing creatures within 10 ft come along")
	check(cl.pos == Vector2i(20, 14), "PHB 281: one out of range stays")
	# Off target.
	board(40, 16)
	w = wiz(Vector2i(3, 8), 14, ["teleport"])
	PF.fight(eng, w)
	PF.all_dice(5)
	Dice.fix(100, 20)
	cast(w, "teleport", [], {"cell": Vector2i(31, 8)})
	var off: int = eng.cheb(w.pos, Vector2i(31, 8))
	check(off >= 6 and off <= 8, "PHB 281: 14-24 off target: 1d10 x 1d10 percent of the distance away (25%% of 140 ft: 35 ft; %d squares)" % off)
	# Mishap.
	board(40, 16)
	w = wiz(Vector2i(3, 8), 14, ["teleport"])
	PF.fight(eng, w)
	PF.all_dice(1)
	Dice.rig(100, [3, 60])
	var hp0: int = int(w.hp)
	cast(w, "teleport", [], {"cell": Vector2i(30, 8)})
	check(hp0 - int(w.hp) == 3, "PHB 281: 01-05 mishap: 3d10 force damage")
	check(eng.cheb(w.pos, Vector2i(30, 8)) <= 1, "PHB 281: then the table is rolled again (on target)")
	# Similar area.
	board(40, 16)
	w = wiz(Vector2i(3, 8), 14, ["teleport"])
	PF.fight(eng, w)
	PF.all_dice(1)
	Dice.fix(100, 10)
	cast(w, "teleport", [], {"cell": Vector2i(30, 8)})
	check(eng.cheb(w.pos, Vector2i(30, 8)) > 1 and eng.cheb(w.pos, Vector2i(3, 8)) > 1, "PHB 281: 06-13 similar area: somewhere else that looks the same")
	# Out of sight: no destination it knows.
	board(40, 16)
	w = wiz(Vector2i(3, 8), 14, ["teleport"])
	for y in range(0, 16):
		eng.set_cell(Vector2i(10, y), EngineBase.WALL)
	PF.fight(eng, w)
	check(not cast(w, "teleport", [], {"cell": Vector2i(30, 8)}) and int(w.slots_used[6]) == 0, "PHB 281: a spot it has never seen: refused, nothing spent")
	PF.real_dice()

func _divine_word() -> void:
	print("== Divine Word (PHB 234)")
	board(24, 16)
	var cl := caster("cleric", Vector2i(10, 8), 13, ["divine_word"])
	var hp50 := dummy(Vector2i(12, 8))
	var hp40 := dummy(Vector2i(12, 10))
	var hp30 := dummy(Vector2i(12, 6))
	var hp20 := dummy(Vector2i(8, 8))
	var hp51 := dummy(Vector2i(8, 10))
	var deaf := dummy(Vector2i(8, 6))
	var bright := dummy(Vector2i(10, 11))
	var warded := dummy(Vector2i(10, 5))
	var fiend := dummy(Vector2i(13, 8), "imp")
	var far := dummy(Vector2i(20, 8))
	hp50.hp = 50
	hp40.hp = 40
	hp30.hp = 30
	hp20.hp = 20
	hp51.hp = 51
	deaf.hp = 20
	bright.hp = 20
	bright.immune = ["radiant", "necrotic", "force"]
	warded.hp = 20
	far.hp = 20
	eng.add_effect(warded, {"name": "Death Ward", "spell": "death_ward", "src": cl.id, "rounds": 4800, "tick_cid": "none", "mods": {"death_ward": true}})
	cond(deaf, "deafened", deaf, 99)
	PF.fight(eng, cl)
	PF.d20([], 2)
	check(cast(cl, "divine_word"), "PHB 234: a bonus action")
	check(str(action(cl, "sp:divine_word").get("cost", "")) == "bonus", "PHB 234: it costs the bonus action")
	check(eng.has_cond(hp50, "deafened") and not eng.has_cond(hp50, "blinded") and _rounds(hp50, "deafened") == 10, "PHB 234: 50 HP or fewer: deafened for 1 minute")
	check(eng.has_cond(hp40, "deafened") and eng.has_cond(hp40, "blinded") and not eng.has_cond(hp40, "stunned") and _rounds(hp40, "blinded") == 100, "PHB 234: 40 or fewer: deafened and blinded for 10 minutes")
	check(eng.has_cond(hp30, "stunned") and eng.has_cond(hp30, "blinded") and _rounds(hp30, "stunned") == 600, "PHB 234: 30 or fewer: blinded, deafened and stunned for 1 hour")
	check(int(hp20.hp) <= 0, "PHB 234: 20 or fewer: killed instantly")
	check(int(bright.hp) <= 0, "PHB 234: killed, not damaged: immunity to radiant damage doesn't help")
	check(int(warded.hp) == 20 and not warded.effects.any(func(e): return e.get("mods", {}).get("death_ward", false)), "PHB 230: Death Ward negates the instant kill (and is spent)")
	check(int(hp51.hp) == 51 and hp51.effects.is_empty(), "PHB 234: 51 HP: nothing")
	check(int(deaf.hp) == 20, "PHB 234: a creature that can't hear the word is unaffected")
	check(int(far.hp) == 20, "PHB 234: one beyond 30 ft is unaffected")
	check(not eng.s.combatants.has(fiend.id) or bool(fiend.get("gone", false)) or eng.has_cond(fiend, "banished"), "PHB 234: a fiend that fails is sent back to its plane, whatever its hit points")
	board(24, 16)
	cl = caster("cleric", Vector2i(10, 8), 13, ["divine_word"])
	var tough := dummy(Vector2i(12, 8))
	tough.hp = 30
	PF.fight(eng, cl)
	PF.d20([], 20)
	cast(cl, "divine_word")
	PF.real_dice()
	check(tough.effects.is_empty(), "PHB 234: a successful CHA save: nothing")

func _rounds(o: Dictionary, what: String) -> int:
	for e in o.effects:
		if str(e.get("cond", "")) == what:
			return int(e.get("rounds", 0))
	return -1

func _plane_shift() -> void:
	print("== Plane Shift (PHB 266)")
	board()
	var cl := caster("cleric", Vector2i(4, 4), 13, ["plane_shift"])
	var orc := dummy(Vector2i(5, 4))
	PF.fight(eng, cl)
	var a: Dictionary = action(cl, "sp:plane_shift")
	check(not a.is_empty() and not bool(a.get("enabled", true)), "PHB 266: no tuning fork (250 gp, not used up): it can't be cast")
	Inventory.add(cl, "tuning_fork", 1)
	a = action(cl, "sp:plane_shift")
	check(bool(a.get("enabled", false)), "PHB 266: with the fork it can")
	check(a.get("choices", []).size() >= 3, "PHB 266: the caster names the plane")
	PF.all_dice(1)
	PF.d20([15, 2], 10)
	check(cast(cl, "plane_shift", [orc], {"opts": {"plane": "hells", "mode": "banish"}}), "PHB 266: an unwilling creature: a melee spell attack")
	PF.real_dice()
	check(not eng.s.combatants.has(orc.id) or bool(orc.get("gone", false)) or eng.has_cond(orc, "banished"), "PHB 266: a hit and a failed CHA save: it is sent away")
	board()
	cl = caster("cleric", Vector2i(4, 4), 13, ["plane_shift"])
	Inventory.add(cl, "tuning_fork", 1)
	orc = dummy(Vector2i(5, 4))
	PF.fight(eng, cl)
	PF.d20([1], 10)
	cast(cl, "plane_shift", [orc], {"opts": {"plane": "hells", "mode": "banish"}})
	check(eng.s.combatants.has(orc.id) and not bool(orc.get("gone", false)) and int(cl.slots_used[6]) == 1, "PHB 266: a miss: it stays, and the slot is spent")
	PF.give_turn(eng, cl)
	cl.slots_used[6] = 0
	PF.d20([15, 20], 10)
	cast(cl, "plane_shift", [orc], {"opts": {"plane": "hells", "mode": "banish"}})
	check(eng.s.combatants.has(orc.id) and not bool(orc.get("gone", false)), "PHB 266: a hit and a successful save: it stays")
	PF.give_turn(eng, cl)
	cl.slots_used[6] = 0
	check(not cast(cl, "plane_shift", [cl], {"opts": {"plane": "feywild", "mode": "travel"}}) and int(cl.slots_used[6]) == 0, "PHB 266: the party's trip waits until the fight is over (nothing spent)")
	PF.real_dice()
	board()
	cl = caster("cleric", Vector2i(4, 4), 13, ["plane_shift"])
	Inventory.add(cl, "tuning_fork", 1)
	PF.clear_log(eng)
	check(not cast(cl, "plane_shift", [cl], {"opts": {"plane": "hells", "mode": "travel"}}) and log_has("sealed"), "PHB 266: a plane that is sealed for now: a clear refusal")
	check(int(cl.slots_used[6]) == 0, "PHB 266: and nothing spent")
	check(cast(cl, "plane_shift", [cl], {"opts": {"plane": "feywild", "mode": "travel"}}) and str(eng.s.get("plane_trip", {}).get("to", "")) == "feywild", "PHB 266: the Feywild: the party goes")
