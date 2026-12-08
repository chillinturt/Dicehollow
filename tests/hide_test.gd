extends Node
## Hiding by the 2014 rules (PHB p.177, 192): you can't hide from a creature that can see you clearly, so you
## need heavy obscurement, three-quarters cover or more, or to be out of sight (Skulker, Mask of the Wild and
## Naturally Stealthy are the exceptions). A Stealth total stands while you stay hidden (no rerolls), an enemy
## that noticed a failed try keeps track of you until it loses sight of you, and stepping into clear view ends it.
## Run: Godot --headless --path . res://tests/hide_test.tscn  (exit code 1 on failure)

var eng: CombatEngine
var errors := 0

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func board(spec: Array, light := "bright") -> Array:
	var st = EngineBase.new_state(30, 12)
	st.light = light
	eng = CombatEngine.new(st)
	var out: Array = []
	for row in spec:
		var m = CombatantFactory.from_monster(eng.new_id("m"), row[0])
		m.team = row[1]
		m.pos = row[2]
		st.combatants[m.id] = m
		out.append(m)
	eng.start_combat()
	return out

func give_turn(c: Dictionary) -> void:
	eng.s.turn = eng.s.order.find(c.id)
	eng.begin_turn(c)

func try_hide(c: Dictionary) -> bool:
	give_turn(c)
	eng.execute(c.id, "hide", {})
	return c.get("hidden", false)

func hide_enabled(c: Dictionary) -> bool:
	var a: Dictionary = eng.find_action(c, "hide")
	return not a.is_empty() and a.enabled

func _ready() -> void:
	print("== in plain view: no hiding")
	var r := board([["goblin", "enemy", Vector2i(2, 5)], ["guard", "party", Vector2i(8, 5)]])
	var gob: Dictionary = r[0]
	var guard: Dictionary = r[1]
	guard.passive = -50
	check(eng.sees_clearly(guard, gob) == "in plain view", "bright open ground: the guard sees the goblin clearly")
	check(not hide_enabled(gob) and "can see you clearly" in str(eng.find_action(gob, "hide").reason), "Hide is greyed out with the reason")
	check(not try_hide(gob), "and the goblin can't hide even against passive -50")

	print("== dim light is only lightly obscured")
	eng.s.light = "dim"
	guard.senses = ""
	check(eng.sees_clearly(guard, gob) == "only lightly obscured", "dim light: still seen clearly enough")
	check(not try_hide(gob), "no hiding in dim light")
	gob.feats = ["skulker"]
	check(eng.sees_clearly(guard, gob) == "" and try_hide(gob), "Skulker: can hide when lightly obscured")
	gob.hidden = false
	gob.erase("hide_total")
	gob.feats = []
	gob.tags["mask_of_the_wild"] = true
	check(eng.sees_clearly(guard, gob) != "", "Mask of the Wild: dim light isn't a natural phenomenon")
	eng.s.zones.append({"zid": "zr", "src": "", "spell": "", "dc": 0, "conc": false, "area": {}, "rounds": 10, "name": "Rain", "cells": [Vector2i(2, 5)], "data": {"trigger": "none", "light_obscure": true}, "center": Vector2i(2, 5)})
	check(eng.sees_clearly(guard, gob) == "", "Mask of the Wild: heavy rain is")
	eng.s.zones = []
	gob.tags.erase("mask_of_the_wild")
	eng.s.light = "bright"

	print("== heavy obscurement, darkness, invisibility")
	eng.s.zones.append({"zid": "zf", "src": "", "spell": "", "dc": 0, "conc": false, "area": {}, "rounds": 10, "name": "Fog Cloud", "cells": [Vector2i(2, 5)], "data": {"obscure": "fog"}, "center": Vector2i(2, 5)})
	check(eng.sees_clearly(guard, gob) == "", "inside a Fog Cloud: not seen clearly")
	check(try_hide(gob), "so it can hide there")
	gob.hidden = false
	gob.erase("hide_total")
	eng.s.zones = []
	eng.s.light = "dark"
	guard.senses = ""
	check(eng.sees_clearly(guard, gob) == "", "darkness to a guard without darkvision")
	eng.s.light = "bright"
	eng.add_effect(gob, {"name": "Invisible", "cond": "invisible", "src": gob.id, "rounds": 10, "tick_cid": gob.id})
	check(eng.sees_clearly(guard, gob) == "", "invisible: not seen")
	eng.remove_effects_where(gob, func(e): return e.get("cond", "") == "invisible")

	print("== cover")
	gob.cover = 2

	check(eng.sees_clearly(guard, gob) != "", "half cover is not enough")

	gob.cover = 5
	check(eng.sees_clearly(guard, gob) == "", "three-quarters cover is")
	gob.erase("cover")
	for y in range(0, 12):
		eng.set_cell(Vector2i(5, y), EngineBase.WALL)
	check(not eng.los(guard, gob) and eng.sees_clearly(guard, gob) == "", "behind a wall (total cover)")
	check(try_hide(gob), "it hides behind the wall")

	print("== one roll stands")
	var tot: int = int(gob.hide_total)
	check(not hide_enabled(gob) and "Already hidden" in str(eng.find_action(gob, "hide").reason), "Hide can't be rolled again while hidden")
	give_turn(gob)
	eng.execute(gob.id, "hide", {})
	check(int(gob.hide_total) == tot, "the Stealth total is unchanged")

	print("== stepping into view ends it")
	for y in range(0, 12):
		eng.set_cell(Vector2i(5, y), EngineBase.FLOOR)
	eng.check_hiders(guard)
	check(not gob.get("hidden", false), "the wall gone: the guard spots it")

	print("== a failed try can't be rerolled on the spot")
	for y in range(0, 12):
		eng.set_cell(Vector2i(5, y), EngineBase.WALL)
	eng.set_cell(Vector2i(5, 5), EngineBase.FLOOR)   # a gap: the guard still has a line through it
	gob.cover = 5   # crouched behind the doorframe
	guard.passive = 100
	check(eng.sees_clearly(guard, gob) == "", "three-quarters cover at the gap")
	check(not try_hide(gob) and gob.get("hide_noticed", {}).has(guard.id), "fails against passive 100: the guard noticed it")
	guard.passive = -50
	check(not hide_enabled(gob) and "noticed you" in str(eng.find_action(gob, "hide").reason), "it can't just roll again while the guard watches")
	eng.set_cell(Vector2i(5, 5), EngineBase.WALL)
	eng.check_hiders(guard)
	check(not gob.has("hide_noticed") and hide_enabled(gob), "out of the guard's sight, it can try again")
	check(try_hide(gob), "and hides")
	gob.erase("cover")

	print("== Naturally Stealthy")
	r = board([["goblin", "enemy", Vector2i(2, 5)], ["ogre", "enemy", Vector2i(4, 5)], ["guard", "party", Vector2i(8, 5)]])
	gob = r[0]
	var ogre: Dictionary = r[1]
	guard = r[2]
	guard.passive = -50
	check(eng.sees_clearly(guard, gob) != "", "a goblin behind an ogre is still seen")
	gob.tags["naturally_stealthy"] = true
	check(eng.sees_clearly(guard, gob) == "" and try_hide(gob), "with Naturally Stealthy it hides behind the ogre")
	give_turn(ogre)
	eng.move(ogre, Vector2i(4, 9), true)
	check(not gob.get("hidden", false), "the ogre walks off: the goblin is in plain view")

	print("== the old exploit: rolling until a 20 out of combat")
	r = board([["goblin", "enemy", Vector2i(2, 5)], ["guard", "party", Vector2i(8, 5)]])
	gob = r[0]
	guard = r[1]
	eng.end_combat()
	var hidden_n := 0
	for i in 30:
		eng.execute(gob.id, "hide", {})
		if gob.get("hidden", false):
			hidden_n += 1
	check(hidden_n == 0, "in plain view, thirty tries out of combat never hide it")

	print("== hiding carefully (DMG p.237: ten times the time, the d20 counts as a 20)")
	var careful: Dictionary = eng.find_action(gob, "hide_careful")
	check(not careful.is_empty() and not careful.enabled and "see" in str(careful.reason), "in plain view: Hide carefully is greyed out too")
	r = board([["goblin", "enemy", Vector2i(2, 5)], ["guard", "party", Vector2i(8, 5)]])
	gob = r[0]
	guard = r[1]
	check(eng.find_action(gob, "hide_careful").is_empty(), "not offered in a fight")
	for y in range(0, 12):
		eng.set_cell(Vector2i(5, y), EngineBase.WALL)
	eng.end_combat()
	guard.passive = 10
	var want: int = 20 + eng.skill_bonus(gob, "stealth")
	check(eng.careful_hide_total(gob) == want, "the careful total is 20 + Stealth (%d)" % want)
	gob.hidden = true
	gob.hide_total = 3
	careful = eng.find_action(gob, "hide_careful")
	check(careful.enabled, "already hidden with a poor roll: Hide carefully is still there to do better")
	var clock0: int = int(eng.s.get("clock", 0))
	eng.execute(gob.id, "hide_careful", {})
	check(gob.get("hidden", false) and int(gob.hide_total) == want, "it hides with Stealth %d" % want)
	check(int(eng.s.get("clock", 0)) - clock0 == 10, "a minute (10 rounds) passed on the clock")
	careful = eng.find_action(gob, "hide_careful")
	check(not careful.enabled and "can't beat" in str(careful.reason), "and then there's nothing more to gain")
	gob.stealth_dis = true
	gob.hidden = false
	eng.execute(gob.id, "hide_careful", {})
	check(int(gob.hide_total) == want, "disadvantage (armour) doesn't lower a careful hide")
	gob.erase("stealth_dis")
	guard.passive = want + 1
	gob.hidden = false
	eng.execute(gob.id, "hide_careful", {})
	check(not gob.get("hidden", false), "an enemy whose passive Perception beats even that still notices")
	guard.passive = 10
	for y in range(0, 12):
		eng.set_cell(Vector2i(5, y), EngineBase.FLOOR)
	gob.erase("hide_noticed")
	gob.cover = 5
	careful = eng.find_action(gob, "hide_careful")
	check(not careful.enabled and "can see where you are" in str(careful.reason), "an enemy watching from behind three-quarters cover: no taking your time")
	gob.erase("cover")
	var plan: Dictionary = HotbarPlan.build(eng.get_actions(gob), "all", false, false)
	var hent: Array = (plan.main + plan.more).filter(func(e): return str(e.id) == "hide")
	check(hent.size() == 1, "the hotbar shows one Hide button")
	gob.pos = Vector2i(2, 5)
	for y in range(0, 12):
		eng.set_cell(Vector2i(5, y), EngineBase.WALL)
	plan = HotbarPlan.build(eng.get_actions(gob), "all", false, false)
	hent = (plan.main + plan.more).filter(func(e): return str(e.id) == "hide")
	check(hent.size() == 1 and str(hent[0].pick.get("id", "")) == "hide_careful" and hent[0].split, "out of a fight its press hides carefully, the ▾ keeps a quick roll")

	print("== one press hides the whole party carefully")
	r = board([["goblin", "enemy", Vector2i(2, 5)], ["goblin", "enemy", Vector2i(3, 7)], ["wolf", "enemy", Vector2i(1, 3)],
		["goblin", "enemy", Vector2i(9, 9)], ["guard", "party", Vector2i(8, 5)]])
	var boss: Dictionary = r[0]
	var mate: Dictionary = r[1]
	var wolf: Dictionary = r[2]
	var outside: Dictionary = r[3]
	guard = r[4]
	wolf.summoner = boss.id
	for y in range(0, 12):
		eng.set_cell(Vector2i(5, y), EngineBase.WALL)
	eng.end_combat()
	guard.passive = 5
	boss.hidden = true
	boss.hide_total = 99
	check(not eng.careful_hide_block(boss).is_empty() and eng.find_action(boss, "hide_careful").enabled,
		"the leader can't do better itself, but the button is live for the others")
	clock0 = int(eng.s.get("clock", 0))
	eng.execute(boss.id, "hide_careful", {})
	check(int(eng.s.get("clock", 0)) - clock0 == 10, "the party shares one minute, not one each")
	check(mate.get("hidden", false) and int(mate.hide_total) == 20 + eng.skill_bonus(mate, "stealth"), "the second goblin hid carefully too")
	check(wolf.get("hidden", false) and int(wolf.hide_total) == 20 + eng.skill_bonus(wolf, "stealth"), "and so did the summoned wolf")
	check(int(boss.hide_total) == 99, "the leader's better total stands")
	check(not outside.get("hidden", false), "the goblin out in the guard's view stays as it is")

	print("\n%s: %d failure(s)" % ["PASS" if errors == 0 else "FAILED", errors])
	get_tree().quit(1 if errors > 0 else 0)
