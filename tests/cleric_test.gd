extends Node
## Every Cleric feature and Divine Domain feature against the rules (PHB, Xanathar's, Tasha's).
## Run: Godot --headless --path . res://tests/cleric_test.tscn   (exit code 1 on failure)

var eng: CombatEngine
var fails := 0
var passes := 0

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)

## Board with characters [[character, cell], ...] and monsters [[id, team, cell], ...].
func board(pcs: Array, mons: Array, fight := true) -> Array:
	var st = EngineBase.new_state(30, 16)
	eng = CombatEngine.new(st)
	var out: Array = []
	for row in pcs:
		var c = CombatantFactory.from_character(eng.new_id("p"), row[0], 1)
		c.pos = row[1]
		st.combatants[c.id] = c
		out.append(c)
	for row in mons:
		var m = CombatantFactory.from_monster(eng.new_id("m"), row[0])
		m.team = row[1]
		m.pos = row[2]
		st.combatants[m.id] = m
		out.append(m)
	if fight:
		eng.start_combat()
	return out

func give_turn(c: Dictionary) -> void:
	eng.s.turn = eng.s.order.find(c.id)
	eng.begin_turn(c)

func log_text() -> String:
	return "\n".join(eng.s.get("log", []))

func clear_log() -> void:
	eng.s.log = []

func cleric(sub: String, level := 17, extra := {}) -> Dictionary:
	var c = Rules.new_character()
	c.merge({"name": "Cleric", "race": "human", "background": "acolyte",
		"base_scores": {"str": 14, "dex": 10, "con": 14, "int": 10, "wis": 16, "cha": 10},
		"classes": [{"id": "cleric", "level": level, "subclass": sub}],
		"spells": {"cleric": ["sacred_flame", "guidance", "healing_word", "cure_wounds", "bless", "aid", "mass_cure_wounds"]},
		# Heavy armor only for the domains that grant it (anything else would be worn without proficiency).
		"equipment": {"armor": "chain_mail" if sub in ["life", "twilight", "war", "tempest", "forge", "order"] else "scale_mail", "shield": true, "weapons": ["mace"]}}, true)
	c.merge(extra, true)
	return c

func fighter(level := 5) -> Dictionary:
	var f = Rules.new_character()
	f.merge({"name": "Fighter", "race": "human", "background": "soldier",
		"base_scores": {"str": 16, "dex": 12, "con": 14, "int": 8, "wis": 10, "cha": 10},
		"classes": [{"id": "fighter", "level": level, "subclass": "champion"}], "fighting_styles": ["defense"],
		"equipment": {"armor": "chain_mail", "shield": true, "weapons": ["longsword"]}}, true)
	return f

func res(c: Dictionary, id: String) -> int:
	return eng.res_left(c, id)

func _ready() -> void:
	_base()
	_life()
	_light()
	_twilight()
	_peace()
	_war()
	_tempest()
	_knowledge()
	_trickery()
	_forge()
	_grave()
	_order()
	print("CLERIC TEST DONE passed=%d failed=%d" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ------------------------------------------------------------------ base class

func _base() -> void:
	var st = Rules.derive(cleric("life", 6))
	check(int(st.resources.channel_divinity.max) == 2, "Channel Divinity: 2 uses at 6th level")
	check(int(Rules.derive(cleric("life", 18)).resources.channel_divinity.max) == 3, "Channel Divinity: 3 uses at 18th level")
	check(int(Rules.derive(cleric("life", 1)).resources.get("channel_divinity", {}).get("max", 0)) == 0, "no Channel Divinity at 1st level")
	# Divine Intervention: automatic at 20th, then a 7-day wait.
	var cs = board([[cleric("life", 20), Vector2i(4, 6)]], [["orc", "enemy", Vector2i(20, 6)]])
	var cle = cs[0]
	give_turn(cle)
	check(eng.execute(cle.id, "divine_intervention", {"targets": [cle.id]}), "Divine Intervention can be called on")
	check(log_text().contains("deity answers"), "a 20th-level cleric's Divine Intervention always succeeds")
	check(int(cle.get("di_until", 0)) == int(eng.s.get("clock", 0)) + 7 * 14400, "after a success the cleric waits 7 days (by the game clock)")
	eng.end_combat()
	eng.long_rest()
	var di = eng.find_action(cle, "divine_intervention")
	check(not di.get("enabled", true), "Divine Intervention can't be used again during the wait (a long rest isn't 7 days)")
	eng.s.clock = int(cle.di_until)
	check(eng.find_action(cle, "divine_intervention").get("enabled", false), "after 7 days it can be called on again")
	# Destroy Undead thresholds.
	cs = board([[cleric("life", 8), Vector2i(4, 6)]], [["zombie", "enemy", Vector2i(6, 6)]])
	cs[1].save_bonus.wis = -30
	give_turn(cs[0])
	eng.execute(cs[0].id, "turn_undead", {"targets": [cs[0].id]})
	check(cs[1].dead or cs[1].hp <= 0, "an 8th-level cleric destroys a CR 1/4 zombie that fails against Turn Undead")
	# Guidance: initiative is a Dexterity check, so Guidance cast before the fight adds 1d4 to it and ends.
	cs = board([[cleric("life", 5), Vector2i(4, 6)], [fighter(), Vector2i(5, 6)]], [["orc", "enemy", Vector2i(20, 6)]], false)
	var g_ally = cs[1]
	check(eng.execute(cs[0].id, "sp:guidance", {"targets": [g_ally.id]}), "Guidance can be cast before a fight")
	check(eng.has_tag(g_ally, "guidance"), "Guidance marks the touched creature")
	clear_log()
	eng.start_combat()
	var gi: int = int(g_ally.init) - int(g_ally.init_bonus) - int(eng.mod_sum(g_ally, "initiative"))
	check(log_text().contains("Guidance: +"), "Guidance adds its 1d4 to the initiative roll")
	check(gi >= 2 and gi <= 24, "initiative total includes the d4 (d20 + d4 = %d)" % gi)
	check(not eng.has_tag(g_ally, "guidance"), "Guidance is spent by the initiative roll")
	check(cs[0].conc.is_empty(), "the cleric's concentration on Guidance ends once it's used")
	# Without Guidance nothing is added.
	eng.end_combat()
	clear_log()
	eng.start_combat()
	check(not log_text().contains("Guidance: +"), "no Guidance bonus without the spell")

# ------------------------------------------------------------------ Life

func _life() -> void:
	var cs = board([[cleric("life", 17), Vector2i(4, 6)], [fighter(), Vector2i(5, 6)]], [["orc", "enemy", Vector2i(20, 6)]])
	var cle = cs[0]
	var ally = cs[1]
	ally.hp = 1
	cle.hp = cle.max_hp - 10
	give_turn(cle)
	eng.execute(cle.id, "sp:cure_wounds", {"targets": [ally.id], "slot": 1})
	# Supreme Healing: 1d8 maxed (8) + WIS 3, Disciple of Life: 2 + 1.
	check(ally.hp == 1 + 14, "Supreme Healing + Disciple of Life: Cure Wounds heals 8 + 3 + 3 = 14 (got %d)" % (ally.hp - 1))
	check(cle.hp == cle.max_hp - 10 + 3, "Blessed Healer: healing someone else with a 1st-level spell heals the cleric 3")
	# Aid isn't healing: no Disciple of Life bonus.
	var before_max: int = ally.max_hp
	give_turn(cle)
	eng.execute(cle.id, "sp:aid", {"targets": [ally.id], "slot": 2})
	check(ally.max_hp - before_max == 5, "Aid raises the HP maximum by 5 at 2nd level, without Disciple of Life (got %d)" % (ally.max_hp - before_max))
	# Preserve Life: never above half the maximum.
	ally.hp = 1
	give_turn(cle)
	eng.execute(cle.id, "preserve_life", {"targets": [cle.id]})
	check(ally.hp == ally.max_hp / 2, "Preserve Life raises a creature only to half its HP maximum")

# ------------------------------------------------------------------ Light

func _light() -> void:
	var cs = board([[cleric("light", 17), Vector2i(4, 6)], [fighter(), Vector2i(6, 6)]], [["orc", "enemy", Vector2i(7, 6)]])
	var cle = cs[0]
	var ally = cs[1]
	var orc = cs[2]
	var atk: Dictionary = orc.attacks[0] if not orc.attacks.is_empty() else {"to_hit": 5, "damage": [{"dice": "1d12+3", "type": "slashing"}], "melee": true, "reach": 5}
	# Improved Flare protects a badly hurt ally.
	ally.hp = 5
	var n0: int = res(cle, "warding_flare")
	eng.roll_attack(orc, ally, atk, {"melee": true})
	check(res(cle, "warding_flare") == n0 - 1 and log_text().contains("Improved Flare"), "Improved Flare shields a badly hurt ally")
	# Not against a creature immune to blindness.
	cle.turn.reaction = true
	orc.cond_immune = ["blinded"]
	n0 = res(cle, "warding_flare")
	orc.pos = Vector2i(5, 6)
	eng.roll_attack(orc, cle, atk, {"melee": true})
	check(res(cle, "warding_flare") == n0, "Warding Flare doesn't work on a creature immune to blindness")
	orc.cond_immune = []
	# Not beyond 30 ft.
	cle.turn.reaction = true
	var far = CombatantFactory.from_monster(eng.new_id("m"), "orc")
	far.team = "enemy"
	far.pos = Vector2i(14, 6)
	eng.s.combatants[far.id] = far
	n0 = res(cle, "warding_flare")
	eng.roll_attack(far, cle, {"to_hit": 5, "melee": false, "range": 80, "long_range": 320, "damage": [{"dice": "1d8", "type": "piercing"}]}, {"melee": false})
	check(res(cle, "warding_flare") == n0, "Warding Flare needs the attacker within 30 ft")
	# Corona of Light.
	give_turn(cle)
	check(eng.execute(cle.id, "corona_of_light", {"targets": [cle.id]}), "Corona of Light can be used")
	check(res(cle, "corona_of_light") == 0, "Corona of Light is once per long rest")
	clear_log()
	eng.saving_throw(orc, "dex", 10, cle, {"spell": true, "dmg_type": "fire"})
	check(log_text().contains("(dis)"), "enemies in the corona save at disadvantage against fire spells")
	clear_log()
	eng.saving_throw(orc, "dex", 10, cle, {"spell": true, "dmg_type": "cold"})
	check(not log_text().contains("(dis)"), "the corona doesn't affect saves against cold spells")
	check(Lighting.sources(eng).any(func(l): return str(l.owner) == cle.id and int(l.bright) == 60), "the corona sheds 60 ft of bright light")
	# Radiance of the Dawn dispels magical darkness and spares creatures behind total cover.
	eng.s.zones.append({"zid": "z1", "spell": "darkness", "src": orc.id, "cells": [Vector2i(5, 8)], "data": {"obscure": "darkness"}, "center": Vector2i(5, 8)})
	give_turn(cle)
	eng.execute(cle.id, "radiance_of_the_dawn", {"targets": [cle.id]})
	check(not eng.s.zones.any(func(z): return str(z.get("zid", "")) == "z1"), "Radiance of the Dawn dispels magical darkness within 30 ft")

# ------------------------------------------------------------------ Twilight

func _twilight() -> void:
	var cs = board([[cleric("twilight", 17), Vector2i(4, 6)], [fighter(), Vector2i(5, 6)]], [["orc", "enemy", Vector2i(20, 6)]])
	var cle = cs[0]
	var ally = cs[1]
	check(str(cle.senses).contains("300"), "Eyes of Night: darkvision 300 ft")
	check(not cle.get("init_adv", false), "Vigilant Blessing doesn't give permanent initiative advantage")
	# Share Eyes of Night.
	give_turn(cle)
	eng.execute(cle.id, "eyes_of_night", {"targets": [cle.id]})
	check(Lighting.sense_ft(ally, "darkvision") == 300, "Eyes of Night can be shared with a creature within 10 ft")
	# Vigilant Blessing: next initiative only.
	give_turn(cle)
	eng.execute(cle.id, "vigilant_blessing", {"targets": [ally.id]})
	check(eng.has_tag(ally, "vigilant_blessing"), "Vigilant Blessing marks the touched creature")
	eng.end_combat()
	check(eng.has_tag(ally, "vigilant_blessing"), "the blessing lasts until the next initiative roll")
	clear_log()
	eng.start_combat()
	var init_key: String = "%s[/color] rolls initiative" % ally.name
	check(log_text().contains(init_key) and log_text().split(init_key)[1].split("\n")[0].contains("(adv)"), "the blessed creature rolls initiative with advantage")
	check(not eng.has_tag(ally, "vigilant_blessing"), "the blessing is spent by the roll")
	# Twilight Sanctuary: ends fear instead of temp HP; Twilight Shroud gives half cover.
	var ac0: int = eng.eff_ac(ally)
	give_turn(cle)
	eng.execute(cle.id, "twilight_sanctuary", {"targets": [cle.id]})
	check(eng.eff_ac(ally) == ac0 + 2, "Twilight Shroud: +2 AC inside the sanctuary")
	eng.add_effect(ally, {"name": "Frightened", "cond": "frightened", "src": cs[2].id, "rounds": 10, "tick_cid": cs[2].id})
	ally.temp_hp = 0
	eng._aura_triggers(ally, "end_turn")
	check(not eng.has_cond(ally, "frightened") and int(ally.temp_hp) == 0, "Twilight Sanctuary ends a fear effect (instead of temp HP)")
	eng._aura_triggers(ally, "end_turn")
	check(int(ally.temp_hp) > 0, "Twilight Sanctuary grants temp HP when there's nothing to end")
	# The sanctuary ends when the cleric is incapacitated.
	eng.add_effect(cle, {"name": "Stunned", "cond": "stunned", "src": cs[2].id, "rounds": 2, "tick_cid": cs[2].id})
	eng._aura_triggers(ally, "end_turn")
	check(not eng.has_tag(cle, "twilight_sanctuary"), "Twilight Sanctuary ends if the cleric is incapacitated")
	eng.remove_effects_where(cle, func(e): return e.get("cond", "") == "stunned")
	# Steps of Night: only in dim light or darkness.
	give_turn(cle)
	var steps = eng.find_action(cle, "steps_of_night")
	check(not steps.get("enabled", true), "Steps of Night needs dim light or darkness")
	eng.s.light = "dark"
	give_turn(cle)
	check(eng.execute(cle.id, "steps_of_night", {"targets": [cle.id]}), "Steps of Night works in darkness")
	check(int(eng.mod_sum(cle, "fly")) == int(cle.speed), "Steps of Night gives a flying speed equal to the walking speed")
	check(res(cle, "steps_of_night") == int(cle.prof) - 1, "Steps of Night has PB uses")

# ------------------------------------------------------------------ Peace

func _peace() -> void:
	var st = Rules.derive(cleric("peace", 6, {"choices": {"peace_skill": "insight"}}))
	check("insight" in st.skill_prof, "Implement of Peace: chosen skill proficiency")
	var cs = board([[cleric("peace", 17), Vector2i(4, 6)], [fighter(), Vector2i(5, 6)]], [["orc", "enemy", Vector2i(20, 6)]])
	var cle = cs[0]
	var ally = cs[1]
	give_turn(cle)
	eng.execute(cle.id, "emboldening_bond", {"targets": [cle.id]})
	give_turn(cle)
	eng.execute(cle.id, "emboldening_bond", {"targets": [cle.id]})
	check(eng.effects_named(ally, "bonded").size() == 1, "a new Emboldening Bond replaces the old one")
	ally.pos = Vector2i(14, 6)
	check(not eng.bond_partners(ally).is_empty(), "Expansive Bond: the bond works within 60 ft")
	ally.pos = Vector2i(5, 6)
	# The d4 is once per turn, on anyone's turn.
	check(eng._bond_available(ally), "the bond d4 is ready")
	eng._spend_bond(ally)
	check(not eng._bond_available(ally), "the bond d4 is once per turn")
	eng.s.turn_serial = int(eng.s.turn_serial) + 1
	check(eng._bond_available(ally), "the bond d4 comes back on the next turn (anyone's)")
	# Protective Bond with Expansive Bond: the cleric takes the hit, with resistance.
	ally.hp = 3
	var c_hp: int = cle.hp
	eng.apply_damage(ally, [{"amount": 20, "type": "slashing"}], cs[2], {"attack": true, "melee": true})
	check(ally.hp == 3, "Protective Bond: the bonded ally takes no damage")
	check(cle.hp == c_hp - 10, "Protective Bond + Expansive Bond: the protector takes the damage with resistance (took %d)" % (c_hp - cle.hp))
	check(not cle.turn.reaction, "Protective Bond uses the protector's reaction")
	# Balm of Peace: move without opportunity attacks, healing those passed within 5 ft.
	cs = board([[cleric("peace", 2), Vector2i(4, 6)], [fighter(), Vector2i(8, 7)]], [["orc", "enemy", Vector2i(5, 5)]])
	cle = cs[0]
	ally = cs[1]
	ally.hp = 1
	var c_hp2: int = cle.hp
	give_turn(cle)
	check(eng.execute(cle.id, "balm_of_peace", {"cell": Vector2i(9, 6)}), "Balm of Peace moves the cleric")
	check(cle.pos == Vector2i(9, 6), "the cleric ends where it chose")
	check(ally.hp > 1, "an ally passed within 5 ft is healed")
	check(cle.hp == c_hp2, "no opportunity attack for leaving the orc's reach")
	check(int(cle.turn.moved) == 0, "Balm of Peace doesn't use the cleric's movement")

# ------------------------------------------------------------------ War

func _war() -> void:
	var cs = board([[cleric("war", 17), Vector2i(4, 6)], [fighter(), Vector2i(5, 6)]], [["ogre", "enemy", Vector2i(6, 6)]])
	var cle = cs[0]
	var ally = cs[1]
	var ogre = cs[2]
	var hp0: int = cle.hp
	eng.apply_damage(cle, [{"amount": 10, "type": "slashing"}], ogre, {"attack": true, "melee": true})
	check(cle.hp == hp0 - 5, "Avatar of Battle: nonmagical slashing is halved")
	hp0 = cle.hp
	eng.apply_damage(cle, [{"amount": 10, "type": "slashing"}], ogre, {"attack": true, "melee": true, "magic": true})
	check(cle.hp == hp0 - 10, "Avatar of Battle doesn't cover magical attacks")
	# War God's Blessing: +10 to an ally's missed attack.
	var cd0: int = res(cle, "channel_divinity")
	var fix = eng._attack_miss_helpers(ally, ogre, 5, 0, 7)
	check(fix.hit and res(cle, "channel_divinity") == cd0 - 1 and not cle.turn.reaction, "War God's Blessing: a reaction and Channel Divinity give an ally +10")
	# War Priest falls back to a ranged weapon.
	var archer = cleric("war", 1, {"equipment": {"armor": "chain_mail", "shield": false, "weapons": ["light_crossbow"]}})
	cs = board([[archer, Vector2i(4, 6)]], [["ogre", "enemy", Vector2i(10, 6)]])
	var wp = eng.find_action(cs[0], "war_priest")
	check(not wp.is_empty() and int(wp.range) >= 80, "War Priest works with a ranged weapon too")

# ------------------------------------------------------------------ Tempest

func _tempest() -> void:
	var cs = board([[cleric("tempest", 17), Vector2i(4, 6)]], [["ogre", "enemy", Vector2i(5, 6)]])
	var cle = cs[0]
	var ogre = cs[1]
	# Wrath of the Storm: any attack from within 5 ft (a thrown javelin too).
	var w0: int = res(cle, "wrath_of_the_storm")
	eng.apply_damage(cle, [{"amount": 5, "type": "piercing"}], ogre, {"attack": true, "melee": false, "ranged_weapon": true})
	check(res(cle, "wrath_of_the_storm") == w0 - 1, "Wrath of the Storm answers a ranged attack from within 5 ft")
	# Destructive Wrath: maximum damage for a big lightning roll.
	var cd0: int = res(cle, "channel_divinity")
	check(eng.roll_storm(cle, "3d8", "thunder", false) == 24, "Destructive Wrath maxes 3d8 thunder (24)")
	check(res(cle, "channel_divinity") == cd0 - 1, "Destructive Wrath spends Channel Divinity")
	eng.roll_storm(cle, "1d8", "thunder", false)
	check(res(cle, "channel_divinity") == cd0 - 1, "Destructive Wrath isn't wasted on a small roll")
	# Thunderbolt Strike pushes a Large creature.
	var p0: Vector2i = ogre.pos
	eng.apply_damage(ogre, [{"amount": 5, "type": "lightning"}], cle, {"spell": true})
	check(ogre.pos != p0 and eng.dist(cle, ogre) > 5, "Thunderbolt Strike pushes a Large creature away")
	# Stormborn: flight outdoors only.
	eng.s.theme = "forest"
	check(eng.stormborn_flies(cle), "Stormborn: flying speed outdoors")
	eng.s.theme = "cave"
	check(not eng.stormborn_flies(cle), "Stormborn: no flying underground")

# ------------------------------------------------------------------ Knowledge

func _knowledge() -> void:
	var ch = cleric("knowledge", 6, {"choices": {"knowledge_skill_a": "nature", "knowledge_skill_b": "arcana"}})
	var st = Rules.derive(ch)
	check(int(st.skills.nature) == 0 + 2 * 3 and int(st.skills.arcana) == 0 + 2 * 3, "Blessings of Knowledge: expertise in the two chosen skills")
	check(Progression.proficiency_problem(cleric("knowledge", 6, {"choices": {"knowledge_skill_a": "arcana", "knowledge_skill_b": "arcana"}})).contains("Knowledge"),
		"Blessings of Knowledge needs two different skills")
	var cs = board([[ch, Vector2i(4, 6)]], [["zombie", "enemy", Vector2i(8, 6)]])
	var cle = cs[0]
	var z = cs[1]
	var ath0: int = eng.skill_bonus(cle, "athletics")
	give_turn(cle)
	check(eng.execute(cle.id, "knowledge_of_the_ages", {"targets": [cle.id], "opts": {"skill": "athletics"}}), "Knowledge of the Ages can be used")
	check(eng.skill_bonus(cle, "athletics") == ath0 + 3, "Knowledge of the Ages adds proficiency to the chosen skill")
	# Read Thoughts: a failed save opens a free Suggestion that can't be resisted.
	z.save_bonus.wis = -30
	cle.resources.channel_divinity.cur = 2
	give_turn(cle)
	eng.execute(cle.id, "read_thoughts", {"targets": [z.id]})
	check(eng.has_tag(z, "read_thoughts"), "Read Thoughts: a failed WIS save lets the cleric read the creature")
	var sug = eng.find_action(cle, "read_thoughts_suggestion")
	check(not sug.is_empty(), "Read Thoughts offers a free Suggestion")
	z.save_bonus.wis = 30
	var slots0: Array = cle.slots_used.duplicate()
	give_turn(cle)
	eng.execute(cle.id, "read_thoughts_suggestion", {"targets": [z.id]})
	check(eng.has_cond(z, "charmed") and cle.slots_used == slots0, "the Suggestion lands with no save and no slot")

# ------------------------------------------------------------------ Trickery

func _trickery() -> void:
	var cs = board([[cleric("trickery", 17), Vector2i(4, 6)], [fighter(), Vector2i(4, 7)]], [["ogre", "enemy", Vector2i(5, 5)]])
	var cle = cs[0]
	var ally = cs[1]
	var ogre = cs[2]
	give_turn(cle)
	eng.execute(cle.id, "blessing_of_the_trickster", {"targets": [ally.id]})
	check(int(eng.stealth_roll(ally).adv) >= 0 and eng.skill_adv(ally, "stealth"), "Blessing of the Trickster: advantage on Stealth")
	check(eng.find_action(cle, "blessing_of_the_trickster").target == "ally_other", "the Trickster's blessing can't target the cleric")
	var adv0: int = eng.attack_advantage(cle, ogre, true)
	give_turn(cle)
	check(eng.execute(cle.id, "invoke_duplicity", {"cell": Vector2i(7, 6)}), "Invoke Duplicity makes a duplicate")
	var dup: Array = eng.effects_named(cle, "duplicity")[0].dups
	check(dup.size() == 4, "Improved Duplicity: four duplicates")
	check(eng.attack_advantage(cle, ogre, true) >= adv0 and eng.attack_advantage(cle, ogre, true) == 1, "advantage when the cleric and a duplicate are next to the target")
	check(cle.conc.get("spell", "") == "invoke_duplicity", "Invoke Duplicity needs concentration")
	give_turn(cle)
	check(eng.execute(cle.id, "move_duplicity", {"cell": Vector2i(12, 6)}), "a bonus action moves the duplicates")
	check(not eng.execute(cle.id, "move_duplicity", {"cell": Vector2i(29, 6)}), "a duplicate moves no more than 30 ft")
	# Cast a spell from a duplicate's space: a target out of the cleric's own reach.
	var far = CombatantFactory.from_monster(eng.new_id("m"), "orc")
	far.team = "enemy"
	far.pos = Vector2i(18, 6)
	eng.s.combatants[far.id] = far
	give_turn(cle)
	check(eng.execute(cle.id, "sp:sacred_flame", {"targets": [far.id]}), "a spell can be cast from a duplicate's space (out of the cleric's own range)")
	give_turn(cle)
	eng.execute(cle.id, "cloak_of_shadows", {"targets": [cle.id]})
	check(eng.has_cond(cle, "invisible"), "Cloak of Shadows: invisible")
	eng.roll_attack(cle, ogre, {"to_hit": 5, "melee": true, "reach": 5, "damage": [{"dice": "1d6", "type": "bludgeoning"}]}, {"melee": true})
	check(not eng.has_cond(cle, "invisible"), "attacking ends Cloak of Shadows")

# ------------------------------------------------------------------ Forge

func _forge() -> void:
	var armor_st = Rules.derive(cleric("forge", 17))
	var weapon_st = Rules.derive(cleric("forge", 17, {"choices": {"forge_blessing": "weapon"}}))
	var base_ac: int = 16 + 2
	check(int(armor_st.ac) == base_ac + 2, "Blessing of the Forge on armor (+1) and Soul of the Forge in heavy armor (+1): AC %d (got %d)" % [base_ac + 2, int(armor_st.ac)])
	check(int(weapon_st.ac) == base_ac + 1, "a weapon blessing leaves the armor alone")
	check(int(weapon_st.weapons[0].to_hit) == int(armor_st.weapons[0].to_hit) + 1 and weapon_st.weapons[0].magic, "Blessing of the Forge on a weapon: +1 and magical")
	check("smiths_tools" in armor_st.tools, "Forge Domain: smith's tools proficiency")
	check("fire" in armor_st.immune, "Saint of Forge and Fire: fire immunity")
	check("fire" in Rules.derive(cleric("forge", 6)).resist, "Soul of the Forge: fire resistance")
	var cs = board([[cleric("forge", 17), Vector2i(4, 6)]], [["ogre", "enemy", Vector2i(5, 6)]])
	var cle = cs[0]
	var hp0: int = cle.hp
	eng.apply_damage(cle, [{"amount": 10, "type": "bludgeoning"}], cs[1], {"attack": true, "melee": true})
	check(cle.hp == hp0 - 5, "Saint of Forge and Fire: nonmagical bludgeoning halved in heavy armor")
	# Artisan's Blessing.
	cle.coins = {"gp": 50}
	check(Crafting.artisan_problem(cle, "longsword", false) == "", "Artisan's Blessing can make a longsword")
	check(Crafting.artisan_problem(cle, "plate", false) != "", "Artisan's Blessing can't make plate armor (over 100 gp)")
	check(Crafting.artisan_problem(cle, "longsword", true) != "", "Artisan's Blessing isn't for the middle of a fight")

# ------------------------------------------------------------------ Grave

func _grave() -> void:
	var cs = board([[cleric("grave", 17), Vector2i(4, 6)], [fighter(), Vector2i(5, 7)]], [["ogre", "enemy", Vector2i(5, 6)], ["orc", "enemy", Vector2i(6, 7)]])
	var cle = cs[0]
	var ally = cs[1]
	var ogre = cs[2]
	var orc = cs[3]
	var spare = eng.find_action(cle, "sp:spare_the_dying")
	check(spare.cost == "bonus" and int(spare.range) == 30, "Circle of Mortality: Spare the Dying is a bonus action at 30 ft")
	# Path to the Grave: vulnerability, so resistance cancels.
	give_turn(cle)
	eng.execute(cle.id, "path_to_the_grave", {"targets": [ogre.id]})
	var o0: int = ogre.hp
	eng.apply_damage(ogre, [{"amount": 10, "type": "slashing"}], ally, {"attack": true, "melee": true})
	check(o0 - ogre.hp == 20, "Path to the Grave: the next hit from an ally deals double (vulnerability)")
	give_turn(cle)
	cle.resources.channel_divinity.cur = 1
	eng.execute(cle.id, "path_to_the_grave", {"targets": [ogre.id]})
	ogre.resist = ["slashing"]
	o0 = ogre.hp
	eng.apply_damage(ogre, [{"amount": 10, "type": "slashing"}], ally, {"attack": true, "melee": true})
	check(o0 - ogre.hp == 10, "resistance and Path to the Grave's vulnerability cancel out")
	# Sentinel at Death's Door turns a critical hit into a normal one.
	eng.add_effect(ally, {"name": "Paralyzed", "cond": "paralyzed", "src": ogre.id, "rounds": 10, "tick_cid": ogre.id})
	var s0: int = res(cle, "sentinel_at_deaths_door")
	cle.turn.reaction = true
	Dice.fix(20, 15)   # a natural 1 would miss
	var r = eng.roll_attack(ogre, ally, {"to_hit": 100, "melee": true, "reach": 5, "damage": [{"dice": "2d8", "type": "bludgeoning"}]}, {"melee": true})
	Dice.unrig()
	check(r.hit and not r.crit and res(cle, "sentinel_at_deaths_door") == s0 - 1, "Sentinel at Death's Door turns a crit into a normal hit")
	# Keeper of Souls: a dying enemy (orc: 2 hit dice) heals an ally 2.
	ally.hp = 5
	eng.apply_damage(orc, [{"amount": 999, "type": "force"}], ally, {})
	check(ally.hp == 7, "Keeper of Souls: an orc's death (2 Hit Dice) heals a hurt ally 2 (got %d)" % (ally.hp - 5))

# ------------------------------------------------------------------ Order

func _order() -> void:
	var st = Rules.derive(cleric("order", 1, {"choices": {"order_skill": "intimidation"}}))
	check("intimidation" in st.skill_prof, "Order Domain: Intimidation or Persuasion proficiency")
	var cs = board([[cleric("order", 17, {"spells": {"cleric": ["healing_word", "sacred_flame"]}}), Vector2i(4, 6)], [fighter(), Vector2i(7, 6)]], [["ogre", "enemy", Vector2i(8, 6)], ["orc", "enemy", Vector2i(20, 6)]])
	var cle = cs[0]
	var ally = cs[1]
	var ogre = cs[2]
	# Voice of Authority: a spell on an ally lets it attack with its reaction.
	ally.hp = ally.max_hp - 5
	clear_log()
	give_turn(cle)
	eng.execute(cle.id, "sp:healing_word", {"targets": [ally.id], "slot": 1})
	check(not ally.turn.reaction and log_text().contains("Voice of Authority"), "Voice of Authority: the ally attacks with its reaction")
	# Embodiment of the Law: an enchantment spell as a bonus action.
	cle.toggles.embodiment = true
	var cmd = eng.find_action(cle, "sp:command")
	check(cmd.cost == "bonus", "Embodiment of the Law: Command is a bonus action when armed")
	var e0: int = res(cle, "embodiment_of_the_law")
	give_turn(cle)
	cle.toggles.embodiment = true
	eng.execute(cle.id, "sp:command", {"targets": [ogre.id], "slot": 1, "opts": {"command": "halt"}})
	check(res(cle, "embodiment_of_the_law") == e0 - 1 and int(cle.turn.action) == 1, "casting it that way spends a use and keeps the action")
	# Order's Demand.
	ogre.save_bonus.wis = -30
	give_turn(cle)
	eng.execute(cle.id, "orders_demand", {"targets": [cle.id]})
	check(eng.has_cond(ogre, "charmed"), "Order's Demand charms a creature that fails")
	check(not eng.has_cond(cs[3], "charmed"), "Order's Demand reaches only 30 ft")
	# Order's Wrath: Divine Strike curses; the next ally hit adds 2d8 psychic.
	eng.remove_effects_where(ogre, func(e): return e.get("cond", "") == "charmed")
	ogre.pos = Vector2i(5, 6)
	give_turn(cle)
	var mace: Dictionary = cle.attacks[0].duplicate(true)
	mace.to_hit = 100
	Dice.fix(20, 15)
	eng._attack_with(cle, ogre, mace, {})
	Dice.unrig()
	check(eng.has_tag(ogre, "orders_wrath"), "Order's Wrath curses the creature struck by Divine Strike")
	var sw: Dictionary = ally.attacks[0].duplicate(true)
	sw.to_hit = 100
	clear_log()
	Dice.fix(20, 15)
	eng._attack_with(ally, ogre, sw, {})
	Dice.unrig()
	check(log_text().contains("Order's Wrath") and not eng.has_tag(ogre, "orders_wrath"), "an ally's hit spends the curse for 2d8 psychic")
