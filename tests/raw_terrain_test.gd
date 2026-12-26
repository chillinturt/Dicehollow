extends Node
## Combat RAW test plan, chat 16: the environment and edge cases. Underwater combat and suffocation, falling, squeezing,
## heavy obscurement, invisible attackers and targets, mounted combat, dragging a grappled creature, improvised weapons,
## two-weapon fighting with thrown weapons, darkvision in dim light.
## Uses tests/helpers/party_fixture.gd and fixed dice.
## Run: Godot --headless --path . res://tests/raw_terrain_test.tscn   (exit code 1 on failure)
##
## Known simplifications, not asserted here:
## - "Underwater" is the Dive / Surface choice in a water square (user's ruling, 2026-12-17); wading is not underwater,
##   and water has no depth. A creature at 0 hit points stays where it is until someone drags or moves it out.
## - A creature underwater can still speak, so verbal spells work and speaking spends no breath.
## - Sahuagin's Limited Amphibiousness has no 4-hour clock, and creatures that breathe only water don't suffocate in air.
## - Monsters the game plays don't dive by choice.
## - A dragged creature is pulled along behind the grappler automatically; letting go first leaves it where it is.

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
	_diving()
	_underwater_melee()
	_underwater_ranged()
	_underwater_fire()
	_holding_breath()
	_suffocating()
	_who_needs_air()
	_falling()
	_squeezing()
	_obscured()
	_invisible()
	_mounted()
	_dragging()
	_improvised()
	_two_weapons()
	_darkvision()
	PF.real_dice()
	print("raw_terrain_test: %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ---------------------------------------------------------------- helpers

func board() -> void:
	PF.real_dice()
	eng = PF.engine(48, 32)
	eng.s.legendary_auto = false

func pc(at: Vector2i, role := "paladin", level := 5, opts := {}) -> Dictionary:
	var c := PF.add_pc(eng, PF.sheet(role, level, opts), at)
	c.max_hp = 400
	c.hp = 400
	return c

func mon(mid: String, at: Vector2i, team := "enemy") -> Dictionary:
	return PF.add_mon(eng, mid, at, team)

func pool(x0: int, y0: int, x1: int, y1: int) -> void:
	for x in range(x0, x1 + 1):
		for y in range(y0, y1 + 1):
			eng.set_cell(Vector2i(x, y), EngineBase.WATER)

func under(c: Dictionary) -> void:
	eng.set_cell(c.pos, EngineBase.WATER)
	c.under = true

func act(c: Dictionary, aid: String) -> Dictionary:
	for a in eng.get_actions(c):
		if str(a.id) == aid:
			return a
	return {}

func on(c: Dictionary, aid: String) -> bool:
	var a := act(c, aid)
	return not a.is_empty() and a.get("enabled", true)

func wpn(name_: String, melee := true, rng := 0, long := 0, extra := {}) -> Dictionary:
	var d: Dictionary = {"id": "t_" + name_, "name": name_, "weapon": name_, "melee": melee, "ability": "str", "to_hit": 5,
		"damage": [{"dice": "1d6", "type": "piercing"}], "die": "1d6", "reach": 5, "range": rng, "long_range": long, "props": [], "magic": false}
	d.merge(extra, true)
	return d

func adv(a: Dictionary, t: Dictionary, atk: Dictionary) -> int:
	return eng.attack_advantage(a, t, bool(atk.melee), atk)

func hurt(t: Dictionary, n: int, type: String) -> int:
	var before: int = int(t.hp)
	eng.apply_damage(t, [{"amount": n, "type": type}], {}, {})
	return before - int(t.hp)

func cond(t: Dictionary, name_: String) -> Dictionary:
	return eng.add_effect(t, {"name": name_.capitalize(), "cond": name_, "src": "x", "rounds": 99, "tick_cid": "none"})

# ---------------------------------------------------------------- underwater

func _diving() -> void:
	print("== diving and surfacing")
	board()
	var p := pc(Vector2i(5, 5))
	mon("goblin", Vector2i(20, 20))
	PF.fight(eng, p)
	check(act(p, "dive").is_empty() and act(p, "surface").is_empty(), "on dry ground there is no Dive or Surface")
	pool(4, 4, 8, 8)
	check(on(p, "dive"), "standing in water: Dive is offered")
	check(not eng.underwater(p), "wading is not being underwater")
	var left: int = eng.move_left(p)
	check(eng.execute(p.id, "dive", {}) and eng.underwater(p), "Dive puts the creature underwater")
	check(eng.move_left(p) == left - 5, "diving costs 5 ft of movement")
	check(on(p, "surface") and act(p, "dive").is_empty(), "underwater, the button is Surface")
	check(eng.execute(p.id, "surface", {}) and not eng.underwater(p), "Surface brings it back up")
	check(eng.move_left(p) == left - 10, "surfacing costs 5 ft of movement")
	p.turn.moved = eng.eff_speed(p)
	check(not on(p, "dive"), "no movement left: Dive is greyed out")
	PF.give_turn(eng, p)
	p.under = true
	check(eng.move(p, Vector2i(9, 5)) and not p.has("under"), "walking out of the water ends the dive")
	var q := mon("quipper", Vector2i(6, 6))
	check(eng.underwater(q), "a water-only creature is always underwater")
	p.pos = Vector2i(6, 7)
	p.under = true
	p.alt = 10
	check(not eng.underwater(p), "a creature flying over the water is not underwater")

func _underwater_melee() -> void:
	print("== underwater: melee weapons")
	board()
	var p := pc(Vector2i(5, 5))
	var g := mon("goblin", Vector2i(6, 5))
	p.swim = 0
	check(adv(p, g, wpn("longsword")) == 0, "on land a longsword attack is straight")
	under(p)
	check(adv(p, g, wpn("longsword")) == -1, "PHB 198: no swimming speed, longsword underwater = disadvantage")
	check(adv(p, g, wpn("greataxe")) == -1, "PHB 198: greataxe underwater = disadvantage")
	check(adv(p, g, wpn("rapier")) == -1, "PHB 198: rapier underwater = disadvantage")
	for w in ["dagger", "javelin", "shortsword", "spear", "trident"]:
		check(adv(p, g, wpn(w)) == 0, "PHB 198: %s underwater attacks normally" % w)
	check(adv(p, g, wpn("", true, 0, 0, {"name": "Unarmed Strike", "unarmed": true})) == -1, "PHB 198: an unarmed strike is a melee weapon attack: disadvantage")
	check(adv(p, g, wpn("", true, 0, 0, {"name": "Trident"})) == 0, "a monster's Trident counts by its name")
	check(adv(p, g, wpn("", true, 0, 0, {"name": "Claw"})) == -1, "a monster's Claw without a swimming speed: disadvantage")
	check(adv(p, g, wpn("", true, 0, 0, {"name": "Shocking Grasp", "spell_attack": true})) == 0, "a melee spell attack is not a weapon attack: no penalty")
	p.swim = 30
	check(adv(p, g, wpn("longsword")) == 0, "PHB 198: a natural swimming speed removes the penalty")
	p.swim = 0
	var e := eng.add_effect(p, {"name": "Swim", "src": p.id, "rounds": 10, "tick_cid": p.id, "mods": {"swim": 30}})
	check(adv(p, g, wpn("longsword")) == 0, "PHB 198: a swimming speed granted by magic does too")
	eng.remove_effect(p, e.eid)
	p.under = false
	under(g)
	check(adv(p, g, wpn("longsword")) == 0, "an attacker that is not underwater has no penalty, wherever the target is")

func _underwater_ranged() -> void:
	print("== underwater: ranged weapons")
	board()
	var p := pc(Vector2i(5, 5))
	var g := mon("goblin", Vector2i(11, 5))
	var bow := wpn("shortbow", false, 80, 320)
	check(adv(p, g, bow) == 0, "on land a shortbow shot at 30 ft is straight")
	under(p)
	check(adv(p, g, bow) == -1, "PHB 198: a shortbow within normal range underwater = disadvantage")
	p.swim = 30
	check(adv(p, g, bow) == -1, "PHB 198: a swimming speed doesn't help a bow")
	p.swim = 0
	for w in ["light_crossbow", "hand_crossbow", "heavy_crossbow", "net"]:
		check(adv(p, g, wpn(w, false, 80, 320)) == 0, "PHB 198: %s within normal range attacks normally" % w)
	for w in ["javelin", "spear", "trident"]:
		check(adv(p, g, wpn(w, false, 30, 120, {"thrown": true})) == 0, "PHB 198: a thrown %s attacks normally" % w)
	check(adv(p, g, wpn("dart", false, 30, 60)) == 0, "PHB 198: a dart attacks normally")
	check(adv(p, g, wpn("dagger", false, 30, 60, {"thrown": true})) == -1, "PHB 198: a thrown dagger = disadvantage")
	check(adv(p, g, wpn("handaxe", false, 30, 60, {"thrown": true})) == -1, "PHB 198: a thrown handaxe = disadvantage")
	check(adv(p, g, wpn("", false, 120, 120, {"name": "Fire Bolt", "spell_attack": true})) == 0, "a ranged spell attack is not a weapon attack: no penalty")
	g.pos = Vector2i(25, 5)
	g.ac = 1
	PF.all_dice(20)
	var short := wpn("light_crossbow", false, 80, 320)
	var res: Dictionary = eng.roll_attack(p, g, short)
	check(not res.hit and not res.crit, "PHB 198: beyond normal range underwater misses automatically, even on a natural 20")
	check(float(eng.attack_odds(p, g, short).p) == 0.0, "the hit-chance tooltip says 0%")
	g.pos = Vector2i(21, 5)
	res = eng.roll_attack(p, g, short)
	check(res.hit, "PHB 198: at exactly normal range it can hit")
	p.feats = ["sharpshooter"]
	g.pos = Vector2i(25, 5)
	check(not eng.roll_attack(p, g, short).hit, "Sharpshooter doesn't get a shot past normal range underwater")
	p.under = false
	check(eng.roll_attack(p, g, short).hit, "the same shot from the surface hits")
	PF.real_dice()

func _underwater_fire() -> void:
	print("== underwater: fire resistance")
	board()
	var p := pc(Vector2i(5, 5))
	p.resist = []
	check(hurt(p, 20, "fire") == 20, "on land, 20 fire is 20")
	pool(5, 5, 5, 5)
	check(hurt(p, 20, "fire") == 20, "wading is not fully immersed: 20 fire is 20")
	p.under = true
	check(hurt(p, 20, "fire") == 10, "PHB 198: fully immersed, fire damage is halved")
	check(hurt(p, 21, "fire") == 10, "PHB 197: halved rounding down")
	check(hurt(p, 20, "cold") == 20, "only fire: 20 cold is 20")
	p.resist = ["fire"]
	check(hurt(p, 20, "fire") == 10, "PHB 197: two sources of fire resistance halve once")
	var q := mon("quipper", Vector2i(8, 8))
	eng.set_cell(q.pos, EngineBase.WATER)
	q.max_hp = 100
	q.hp = 100
	check(hurt(q, 20, "fire") == 10, "a fish in the water resists fire too")

# ---------------------------------------------------------------- air

func _holding_breath() -> void:
	print("== holding breath")
	board()
	var p := pc(Vector2i(5, 5))
	for row in [[2, 30], [0, 10], [4, 50], [-1, 5], [-3, 5]]:
		p.mods.con = row[0]
		check(eng.breath_rounds(p) == row[1], "PHB 183: CON %+d holds its breath %d rounds" % [row[0], row[1]])
	var lz := mon("lizardfolk", Vector2i(10, 10))
	check(eng.breath_rounds(lz) == 150, "MM 204: a lizardfolk's Hold Breath is 15 minutes")
	p.race_traits = [{"name": "Hold Breath", "desc": "Hold your breath for up to 1 hour."}]
	check(eng.breath_rounds(p) == 600, "a tortle's Hold Breath is 1 hour")
	p.erase("race_traits")
	p.mods.con = 2
	pool(5, 5, 5, 5)
	mon("goblin", Vector2i(20, 20))
	PF.fight(eng, p)
	eng.execute(p.id, "dive", {})
	check(int(p.get("air", -1)) == 30, "diving starts the clock with 30 rounds of air")
	PF.give_turn(eng, p)
	check(int(p.air) == 29, "each of its turns underwater spends a round of air")
	eng.execute(p.id, "surface", {})
	check(not p.has("air") and not p.has("choke"), "surfacing gives all of it back")
	PF.give_turn(eng, p)
	check(not p.has("air"), "turns spent wading spend no air")

func _suffocating() -> void:
	print("== suffocating")
	board()
	var p := pc(Vector2i(5, 5))
	var h := pc(Vector2i(6, 5), "cleric")
	p.mods.con = 2
	p.tags.erase("relentless_endurance")
	mon("goblin", Vector2i(20, 20))
	under(p)
	PF.fight(eng, p)
	p.air = 1
	p.erase("choke")
	PF.give_turn(eng, p)
	check(int(p.air) == 0 and int(p.hp) == 400, "the last round of air: still fine")
	PF.give_turn(eng, p)
	check(int(p.choke) == 1 and int(p.hp) == 400, "PHB 183: out of breath, it survives CON mod rounds (1st of 2)")
	PF.give_turn(eng, p)
	check(int(p.choke) == 0 and int(p.hp) == 400, "PHB 183: (2nd of 2)")
	p.temp_hp = 12
	PF.give_turn(eng, p)
	check(int(p.hp) == 0 and int(p.temp_hp) == 0, "PHB 183: at the start of its next turn it drops to 0 hit points")
	check(eng.has_tag(p, "suffocating") and not p.death.dead, "it is dying, not dead")
	eng.heal_creature(p, 30, h, "Cure Wounds")
	check(int(p.hp) == 0, "PHB 183: it can't regain hit points until it can breathe")
	eng.make_stable(p)
	check(not p.death.stable, "PHB 183: it can't be stabilized")
	PF.all_dice(20)
	PF.give_turn(eng, h)
	p.death = {"s": 0, "f": 0, "stable": false, "dead": false}
	check(not eng.stabilize_check(h, p), "PHB 183: not even a natural 20 on the Medicine check")
	PF.real_dice()
	p.tags.wound_closure = true
	PF.d20([], 12)
	PF.give_turn(eng, p)
	check(not p.death.stable, "a Periapt of Wound Closure doesn't stabilize a drowning creature")
	p.tags.erase("wound_closure")
	PF.real_dice()
	p.erase("under")
	eng.breathe_tick(p, 0)
	check(not eng.has_tag(p, "suffocating"), "out of the water, the suffocation ends")
	p.death.dead = false
	p.dead = false
	eng.heal_creature(p, 30, h, "Cure Wounds")
	check(int(p.hp) == 30, "and healing works again")
	# CON 8: still one round.
	board()
	var w := pc(Vector2i(5, 5))
	w.mods.con = -1
	mon("goblin", Vector2i(20, 20))
	under(w)
	PF.fight(eng, w)
	w.air = 0
	w.erase("choke")
	PF.give_turn(eng, w)
	check(int(w.hp) == 400, "PHB 183: a negative CON modifier still survives 1 round")
	Dice.fix(20, 20)
	PF.give_turn(eng, w)
	Dice.unrig()
	check(int(w.hp) == 0, "and drops on the turn after it (a natural 20 on the death save gives nothing back)")
	# A monster drops to 0 and dies like any monster.
	board()
	var o := mon("orc", Vector2i(5, 5))
	pc(Vector2i(20, 20))
	under(o)
	PF.fight(eng, o)
	o.air = 0
	o.choke = 0
	PF.give_turn(eng, o)
	check(int(o.hp) <= 0, "a monster suffocates too")
	# Outside a fight the clock does it.
	board()
	var t := pc(Vector2i(5, 5))
	t.mods.con = 2
	under(t)
	eng.pass_time(20)
	check(int(t.air) == 10 and int(t.hp) == 400, "out of combat, 2 minutes underwater spends 20 rounds of air")
	eng.pass_time(100)
	check(int(t.hp) == 0 and eng.has_tag(t, "suffocating"), "and long enough underwater drops the creature")

func _who_needs_air() -> void:
	print("== who needs air")
	board()
	var p := pc(Vector2i(5, 5))
	check(eng.needs_air(p), "a human paladin needs air")
	for row in [["skeleton", false, "undead don't breathe"], ["animated_armor", false, "constructs don't breathe"], ["giant_toad", false, "Amphibious breathes water"],
			["quipper", false, "a fish breathes water"], ["orc", true, "an orc needs air"], ["lizardfolk", true, "Hold Breath is not water breathing"]]:
		check(eng.needs_air(mon(row[0], Vector2i(10, 10))) == row[1], "MM: %s (%s)" % [row[2], row[0]])
	p.tags.water_breathing = true
	check(not eng.needs_air(p), "DMG: a Cap of Water Breathing")
	p.tags.erase("water_breathing")
	p.tags.adaptation = true
	check(not eng.needs_air(p), "DMG 182: a Necklace of Adaptation")
	p.tags.erase("adaptation")
	var e := eng.add_effect(p, {"name": "Water Breathing (potion)", "tag": "water_breathing", "src": p.id, "rounds": 600, "tick_cid": p.id})
	check(not eng.needs_air(p), "DMG 188: a Potion of Water Breathing")
	eng.remove_effect(p, e.eid)
	for row in [["elf", "sea", false, "MToF: a sea elf"], ["genasi", "water", false, "EEPC: a water genasi"], ["genasi", "air", false, "EEPC: an air genasi holds its breath for ever"], ["elf", "wood", true, "a wood elf needs air"]]:
		var c := pc(Vector2i(12, 12), "paladin", 5, {"paladin": {"race": row[0], "subrace": row[1]}})
		check(eng.needs_air(c) == row[2], row[3])
	var wz := pc(Vector2i(6, 5), "wizard", 7, {"wizard": {"spellbook": ["water_breathing"], "spells": {"wizard": ["water_breathing"], "artificer": []}}})
	wz.armor_unproficient = false
	mon("goblin", Vector2i(30, 30))
	PF.fight(eng, wz)
	eng.execute(wz.id, "sp:water_breathing", {"targets": [wz.id, p.id]})
	check(not eng.needs_air(p) and not eng.needs_air(wz), "PHB 287: Water Breathing covers the caster and an ally")

# ---------------------------------------------------------------- falling

func _falling() -> void:
	print("== falling")
	for row in [[5, 0], [10, 3], [19, 3], [30, 9], [100, 30], [200, 60], [250, 60]]:
		board()
		var p := pc(Vector2i(5, 5))
		p.resist = []
		PF.all_dice(3)
		eng.fall([p.id], row[0])
		check(400 - int(p.hp) == row[1], "PHB 183: a %d ft fall with every d6 a 3 deals %d" % [row[0], row[1]])
		check(eng.has_cond(p, "prone") == (row[1] > 0), "PHB 183: after %d ft it %s" % [row[0], "lands prone" if row[1] > 0 else "stays on its feet"])
	board()
	var t := pc(Vector2i(5, 5))
	t.resist = ["bludgeoning"]
	t.immune = ["bludgeoning"]
	PF.all_dice(3)
	eng.fall([t.id], 50)
	check(int(t.hp) == 400 and not eng.has_cond(t, "prone"), "PHB 183: a creature that avoids the damage doesn't land prone")
	board()
	var m := pc(Vector2i(5, 5), "monk", 4)
	m.resist = []
	mon("goblin", Vector2i(30, 30))
	PF.fight(eng, m)
	PF.all_dice(6)
	eng.fall([m.id], 60)
	check(400 - int(m.hp) == 16, "PHB 78: Slow Fall takes 5 x monk level off (36 - 20)")
	check(not m.turn.reaction, "PHB 78: and uses the monk's reaction")
	PF.real_dice()

# ---------------------------------------------------------------- squeezing

func _squeezing() -> void:
	print("== squeezing")
	board()
	for x in range(3, 16):
		eng.set_cell(Vector2i(x, 4), EngineBase.WALL)
		eng.set_cell(Vector2i(x, 6), EngineBase.WALL)
	var h := mon("riding_horse", Vector2i(18, 12), "party")
	var g := mon("orc", Vector2i(25, 25))
	check(not eng.squeezed(h), "a Large horse in the open is not squeezing")
	PF.fight(eng, h)
	h.pos = Vector2i(8, 5)
	check(eng.squeezed(h), "PHB 192: in a 5-ft corridor it is")
	var bite := wpn("", true, 0, 0, {"name": "Hooves"})
	check(adv(h, g, bite) == -1, "PHB 192: it attacks at disadvantage")
	check(adv(g, h, wpn("greataxe")) == 1, "PHB 192: attacks against it have advantage")
	h.save_bonus.dex = 0
	PF.d20([18, 2], 10)
	check(not eng.saving_throw(h, "dex", 12, {}), "PHB 192: its Dexterity saves take the lower die (18 and 2 against DC 12)")
	h.save_bonus.wis = 0
	PF.d20([18, 2], 10)
	check(eng.saving_throw(h, "wis", 12, {}), "PHB 192: its Wisdom saves don't")
	PF.real_dice()
	h.pos = Vector2i(8, 8)
	PF.give_turn(eng, h)
	h.pos = Vector2i(2, 5)
	var r: Dictionary = eng.reachable(h, 9999)
	check(int(r.get(Vector2i(3, 5), {}).get("cost", -1)) == 10, "PHB 192: each foot in the narrow space costs an extra foot")

# ---------------------------------------------------------------- unseen

func fog(cells: Array, kind := "fog") -> void:
	eng.s.zones.append({"zid": "zt", "src": "", "spell": "", "dc": 0, "conc": false, "area": {}, "rounds": 10, "name": "Cloud", "cells": cells, "data": {"obscure": kind}, "center": cells[0]})

func _obscured() -> void:
	print("== heavily obscured areas")
	board()
	var p := pc(Vector2i(5, 5))
	var g := mon("orc", Vector2i(6, 5))
	p.senses = ""
	g.senses = ""
	check(eng.can_see(p, g) and adv(p, g, wpn("longsword")) == 0, "clear air: seen, a straight roll")
	fog([Vector2i(6, 5)])
	check(not eng.can_see(p, g), "PHB 183: a creature in heavy obscurement can't be seen")
	check(not eng.can_see(g, p), "PHB 183: and can't see out of it: it is effectively blinded")
	eng.attack_advantage(p, g, true, wpn("longsword"))
	check(eng.adv_flags == [true, true], "PHB 194-195: attacking into it is both unseen target and unseen attacker")
	check(adv(p, g, wpn("longsword")) == 0, "PHB 173: the two cancel to a straight roll")
	cond(g, "prone")
	g.pos = Vector2i(6, 5)
	p.pos = Vector2i(10, 5)
	eng.attack_advantage(p, g, false, wpn("shortbow", false, 80, 320))
	check(eng.adv_flags == [true, true], "a prone target at range in fog: still both flags, a straight roll")
	g.effects = []
	p.pos = Vector2i(5, 5)
	p.feats = []
	g.feats = ["alert"]
	check(adv(p, g, wpn("longsword")) == -1, "PHB 165: against Alert the attacker keeps only the disadvantage")
	g.feats = []
	p.senses = "blindsight 30 ft"
	check(eng.can_see(p, g), "PHB 183: blindsight sees through it")
	check(adv(p, g, wpn("longsword")) == 1, "so the sighted attacker has advantage on the blinded target")
	p.pos = Vector2i(20, 5)
	check(not eng.can_see(p, g), "MM 9: not beyond its range")
	board()
	p = pc(Vector2i(5, 5))
	g = mon("orc", Vector2i(6, 5))
	g.senses = ""
	fog([Vector2i(6, 5)], "darkness")
	p.senses = "truesight 60 ft"
	check(eng.can_see(p, g), "PHB 185: truesight sees through magical darkness")
	eng.s.zones = []
	fog([Vector2i(6, 5)], "fog")
	check(not eng.can_see(p, g), "PHB 185: truesight doesn't see through fog")

func _invisible() -> void:
	print("== invisible attackers and targets")
	board()
	var p := pc(Vector2i(5, 5))
	var g := mon("orc", Vector2i(6, 5))
	p.senses = ""
	g.senses = ""
	p.feats = []
	cond(p, "invisible")
	check(adv(p, g, wpn("longsword")) == 1, "PHB 194: an unseen attacker has advantage")
	check(adv(g, p, wpn("greataxe")) == -1, "PHB 194: an unseen target is attacked at disadvantage")
	check(not eng.can_see(g, p), "PHB 291: an invisible creature can't be seen")
	cond(g, "invisible")
	check(adv(p, g, wpn("longsword")) == 0, "PHB 173: two invisible creatures roll straight")
	g.effects = []
	g.senses = "truesight 60 ft"
	check(eng.can_see(g, p), "MM 9: truesight sees an invisible creature")
	check(adv(p, g, wpn("longsword")) == 1, "PHB 291: an invisible attacker keeps advantage against truesight (it is still invisible)")
	check(adv(g, p, wpn("greataxe")) == -1, "PHB 291: and truesight still attacks it at disadvantage")
	g.senses = "blindsight 10 ft"
	check(eng.can_see(g, p), "MM 8: blindsight finds an invisible creature in range")
	check(adv(p, g, wpn("longsword")) == 1 and adv(g, p, wpn("greataxe")) == -1, "PHB 291: blindsight doesn't end the condition's attack effects")
	g.senses = ""
	var e := eng.add_effect(g, {"name": "See Invisibility", "src": g.id, "rounds": 10, "tick_cid": g.id, "mods": {"see_invisible": true}})
	check(eng.can_see(g, p), "PHB 274: See Invisibility sees it")
	check(adv(p, g, wpn("longsword")) == 1 and adv(g, p, wpn("greataxe")) == -1, "PHB 291: See Invisibility doesn't end the condition's attack effects either")
	eng.remove_effect(g, e.eid)
	var ff := eng.add_effect(p, {"name": "Faerie Fire", "src": g.id, "rounds": 10, "tick_cid": g.id, "mods": {"no_invisible": true}})
	check(adv(p, g, wpn("longsword")) == 0 and adv(g, p, wpn("greataxe")) == 0, "PHB 239: Faerie Fire: it can't benefit from being invisible")
	eng.remove_effect(p, ff.eid)
	g.feats = ["alert"]
	check(adv(p, g, wpn("longsword")) == 0, "PHB 165: no advantage from being unseen against Alert")

# ---------------------------------------------------------------- mounted combat

func _mounted() -> void:
	print("== mounted combat")
	board()
	var p := pc(Vector2i(5, 5))
	var h := mon("riding_horse", Vector2i(6, 5), "party")
	mon("goblin", Vector2i(30, 30))
	PF.fight(eng, p)
	var sp: int = eng.eff_speed(p)
	check(eng.mount_cost(p) == sp / 2, "PHB 198: mounting costs half your speed")
	check(eng.execute(p.id, "mount:" + str(h.id), {}) and str(p.get("mount", "")) == str(h.id), "PHB 198: onto a willing creature a size larger")
	p.save_bonus.dex = 0
	PF.d20([], 15)
	var e := cond(p, "prone")
	check(e.is_empty() and p.has("mount"), "PHB 198: knocked prone in the saddle, a passed DC 10 DEX save keeps the seat")
	PF.d20([], 5)
	e = cond(p, "prone")
	check(not p.has("mount") and eng.has_cond(p, "prone") and eng.dist(p, h) == 5, "PHB 198: a failed one lands you prone within 5 ft")
	p.effects = []
	PF.give_turn(eng, p)
	eng.mount_up(p, h)
	p.save_bonus.dex = 0
	PF.d20([], 5)
	var x: int = h.pos.x
	eng.push_creature(h, Vector2(h.pos) - Vector2(4, -0.5), 10)
	check(h.pos.x > x and not p.has("mount") and eng.has_cond(p, "prone"), "PHB 198: the mount is moved against its will and the save fails: thrown, prone")
	p.effects = []
	p.pos = h.pos + Vector2i(0, 3)
	PF.give_turn(eng, p)
	p.pos = h.pos + Vector2i(0, 2)
	eng.mount_up(p, h)
	p.turn.reaction = true
	cond(h, "prone")
	check(not p.has("mount") and not eng.has_cond(p, "prone") and not p.turn.reaction, "PHB 198: the mount is knocked prone: a reaction lands the rider on their feet")
	h.effects = []
	PF.give_turn(eng, p)
	eng.mount_up(p, h)
	p.turn.reaction = false
	cond(h, "prone")
	check(not p.has("mount") and eng.has_cond(p, "prone"), "PHB 198: with no reaction left the rider goes down too")
	PF.real_dice()

# ---------------------------------------------------------------- dragging

func grab(by: Dictionary, t: Dictionary) -> void:
	eng.add_effect(t, {"name": "Grappled", "cond": "grappled", "src": by.id, "rounds": 99, "tick_cid": by.id, "tick_on": "start", "escape_dc": 12})

func _dragging() -> void:
	print("== dragging a grappled creature")
	board()
	var p := pc(Vector2i(10, 10))
	p.speed = 30
	var g := mon("orc", Vector2i(9, 10))
	PF.fight(eng, p)
	g.turn.reaction = false
	check(eng.move_left(p) == 30 and not eng.drags(p), "holding nobody: the full 30 ft")
	grab(p, g)
	check(eng.drags(p) and eng.move_left(p) == 15, "PHB 195: holding a Medium orc, 15 ft of movement")
	check(not eng.reachable(p, eng.move_left(p)).has(Vector2i(14, 10)), "four squares away is out of reach this turn")
	check(eng.move(p, Vector2i(13, 10)) and p.pos == Vector2i(13, 10), "three squares away is not")
	check(g.pos == Vector2i(12, 10), "PHB 195: the orc is dragged along behind")
	check(eng.has_cond(g, "grappled"), "and is still grappled")
	check(eng.move_left(p) == 0, "15 ft of dragging used the whole 30 ft of speed")
	PF.give_turn(eng, p)
	check(eng.move(p, Vector2i(13, 11)), "one step")
	check(int(p.turn.moved) == 10 and eng.move_left(p) == 10, "each 5 ft dragged costs 10 ft")
	check(g.pos == Vector2i(12, 10), "still in reach, so it wasn't moved")
	PF.give_turn(eng, p)
	eng.execute(p.id, "release", {})
	check(not eng.has_cond(g, "grappled") and eng.move_left(p) == 30, "PHB 195: letting go gives the full speed back")
	eng.move(p, Vector2i(16, 11))
	check(g.pos == Vector2i(12, 10), "and the orc stays where it was")
	# Two sizes smaller: no penalty.
	board()
	p = pc(Vector2i(10, 10))
	p.speed = 30
	var rat := mon("rat", Vector2i(9, 10))
	PF.fight(eng, p)
	rat.turn.reaction = false
	grab(p, rat)
	check(eng.size_rank(rat) == 0 and not eng.drags(p) and eng.move_left(p) == 30, "PHB 195: a Tiny rat is two sizes smaller: full speed")
	eng.move(p, Vector2i(16, 10))
	check(p.pos == Vector2i(16, 10) and eng.dist(p, rat) == 5, "and it still comes along")
	# One size smaller: half.
	board()
	p = pc(Vector2i(10, 10))
	p.speed = 30
	var gob := mon("goblin", Vector2i(9, 10))
	PF.fight(eng, p)
	grab(p, gob)
	check(eng.drags(p) and eng.move_left(p) == 15, "PHB 195: a Small goblin is only one size smaller: half speed")
	# The DM placing a token doesn't drag.
	eng.move(p, Vector2i(25, 25), true, true)
	check(gob.pos == Vector2i(9, 10), "a DM placing the grappler elsewhere leaves the goblin behind")
	# Dragged out of the water.
	board()
	p = pc(Vector2i(10, 10))
	p.speed = 30
	p.swim = 30
	var d := pc(Vector2i(9, 10), "cleric")
	pool(9, 10, 9, 10)
	d.under = true
	mon("goblin", Vector2i(35, 25))
	PF.fight(eng, p)
	grab(p, d)
	d.effects.append({"eid": "sx", "name": "Suffocating", "tag": "suffocating", "src": d.id, "rounds": 999999, "tick_cid": "none", "mods": {"no_heal": true}})
	eng.move(p, Vector2i(13, 10))
	check(not eng.underwater(d) and not d.has("under"), "a creature dragged out of the water is no longer underwater")
	check(not eng.has_tag(d, "suffocating"), "and can breathe again")

# ---------------------------------------------------------------- improvised weapons

func _improvised() -> void:
	print("== improvised weapons")
	board()
	var p := pc(Vector2i(5, 5))
	var strm: int = int(p.mods.str)
	var junk := {"k": "item", "item": ""}
	var a: Dictionary = MapObjects.improvised_attack(eng, p, junk, false)
	check(a.damage[0].dice == Dice.add("1d4", str(strm)), "PHB 148: an object that resembles no weapon deals 1d4")
	check(int(a.to_hit) == strm, "PHB 148: with no proficiency bonus")
	a = MapObjects.improvised_attack(eng, p, junk, true)
	check(int(a.range) == 20 and int(a.long_range) == 60, "PHB 148: thrown, its range is 20/60")
	var club := {"k": "item", "item": "club"}
	a = MapObjects.improvised_attack(eng, p, club, false)
	check(a.die == "1d4" and int(a.to_hit) == strm + int(p.prof), "PHB 148: one that is (or resembles) a club is used as a club, with proficiency")
	var sword := {"k": "item", "item": "longsword"}
	a = MapObjects.improvised_attack(eng, p, sword, true)
	check(a.damage[0].dice == Dice.add("1d4", str(strm)), "PHB 148: a longsword thrown deals 1d4")
	check(int(a.to_hit) == strm and a.improvised, "PHB 148: and is an improvised weapon, no proficiency")
	check(int(a.range) == 20 and int(a.long_range) == 60, "PHB 148: at 20/60")
	a = MapObjects.improvised_attack(eng, p, {"k": "item", "item": "javelin"}, true)
	check(int(a.range) == 30 and int(a.long_range) == 120 and not a.improvised, "PHB 149: a javelin is made for throwing: its own 30/120")
	p.feats = ["tavern_brawler"]
	a = MapObjects.improvised_attack(eng, p, junk, false)
	check(int(a.to_hit) == strm + int(p.prof), "PHB 170: Tavern Brawler adds proficiency")

# ---------------------------------------------------------------- two-weapon fighting

func rogue_with(weapons: Array, level := 5) -> Dictionary:
	var inv: Array = []
	for w in weapons:
		inv.append({"uid": "u%d" % inv.size(), "id": w, "qty": 1, "eq": true})
	return pc(Vector2i(5, 5), "rogue", level, {"rogue": {"inventory": inv, "coins": {}, "equipment": {"armor": "leather", "shield": false, "weapons": weapons, "weapon_bonus": 0, "armor_bonus": 0}}})

func atk_of(c: Dictionary, id_: String) -> Dictionary:
	for a in eng.attacks_of(c):
		if str(a.id) == id_:
			return a
	return {}

func _two_weapons() -> void:
	print("== two-weapon fighting")
	board()
	var p := rogue_with(["shortsword", "dagger", "rapier"])
	var g := mon("orc", Vector2i(6, 5))
	g.max_hp = 4000
	g.hp = 4000
	var off := atk_of(p, "offhand")
	var th := atk_of(p, "offhand_throw")
	check(not off.is_empty() and str(off.weapon) == "dagger", "PHB 195: a second light weapon gives an off-hand attack")
	check(not th.is_empty() and th.thrown and not th.melee, "PHB 195: an off-hand dagger can be thrown instead")
	check(int(th.range) == 20 and int(th.long_range) == 60, "PHB 149: at the dagger's 20/60")
	check(str(th.damage[0].dice) == str(off.damage[0].dice) and str(off.damage[0].dice) == Dice.add("1d4", "0"), "PHB 195: neither adds the ability modifier to damage")
	check(int(th.to_hit) == int(off.to_hit), "both attack with the same bonus")
	PF.fight(eng, p)
	check(not on(p, "atk:offhand") and not on(p, "atk:offhand_throw"), "PHB 195: not before the Attack action")
	g.ac = 1
	PF.all_dice(10)
	check(eng.execute(p.id, "atk:w_rapier", {"targets": [g.id]}), "the rogue takes the Attack action with a rapier")
	check(not on(p, "atk:offhand"), "PHB 195: a rapier isn't light, so no bonus attack")
	check(str(act(p, "atk:offhand").get("reason", "")) == "Attack with a light melee weapon first", "the button says why")
	check(not on(p, "atk:offhand_throw"), "nor the thrown one")
	PF.give_turn(eng, p)
	check(eng.execute(p.id, "atk:w_shortsword", {"targets": [g.id]}), "next turn, the Attack action with a shortsword")
	check(on(p, "atk:offhand") and on(p, "atk:offhand_throw"), "PHB 195: a light melee weapon opens both")
	var daggers: int = Inventory.count(p, "dagger")
	check(eng.execute(p.id, "atk:offhand_throw", {"targets": [g.id]}), "the off-hand dagger is thrown as the bonus action")
	check(int(p.turn.bonus) == 0, "it spent the bonus action")
	check(Inventory.count(p, "dagger") == daggers - 1, "and the dagger left the rogue's hand")
	check(eng.s.get("objects", []).any(func(o): return str(o.get("k", "")) == "item" and str(o.get("entry", {}).get("id", "")) == "dagger"), "it is lying where it was thrown")
	# No thrown property, no throw.
	board()
	p = rogue_with(["dagger", "shortsword"])
	check(not atk_of(p, "offhand").is_empty() and atk_of(p, "offhand_throw").is_empty(), "PHB 195: a shortsword has no thrown property, so it can't be thrown off-hand")
	# Throwing the first dagger counts as the light-weapon attack.
	board()
	p = rogue_with(["dagger", "dagger"])
	g = mon("orc", Vector2i(8, 5))
	g.max_hp = 4000
	g.hp = 4000
	PF.fight(eng, p)
	PF.all_dice(10)
	var tid := "atk:wt_dagger"
	check(eng.execute(p.id, tid, {"targets": [g.id]}), "the Attack action with a thrown dagger")
	check(p.turn.get("light_attacked", false), "PHB 195: a thrown light melee weapon counts as the light-weapon attack")
	# Dual Wielder.
	board()
	p = rogue_with(["longsword", "longsword"])
	p.feats = ["dual_wielder"]
	g = mon("orc", Vector2i(6, 5))
	PF.fight(eng, p)
	PF.all_dice(10)
	g.ac = 1
	g.max_hp = 4000
	g.hp = 4000
	check(eng.execute(p.id, "atk:w_longsword", {"targets": [g.id]}) and p.turn.get("light_attacked", false), "PHB 165: with Dual Wielder the weapon needn't be light")
	PF.real_dice()

# ---------------------------------------------------------------- darkvision

func _darkvision() -> void:
	print("== darkvision in dim light and darkness")
	board()
	var h := pc(Vector2i(5, 5))
	var d := pc(Vector2i(5, 6), "cleric")
	var g := mon("orc", Vector2i(10, 5))
	h.senses = ""
	d.senses = "darkvision 60 ft"
	check(Lighting.passive_vs(eng, h, g) == int(h.passive) and Lighting.passive_vs(eng, d, g) == int(d.passive), "bright light: no penalty to passive Perception")
	eng.s.light = "dim"
	check(eng.can_see(h, g), "PHB 183: dim light is only lightly obscured: creatures are seen")
	check(Lighting.passive_vs(eng, h, g) == int(h.passive) - 5, "PHB 183: without darkvision, -5 to passive Perception in dim light")
	check(Lighting.seen_level(eng, d, g.pos) == Lighting.BRIGHT, "PHB 183: darkvision sees dim light as bright")
	check(Lighting.passive_vs(eng, d, g) == int(d.passive), "so no penalty")
	eng.s.light = "dark"
	check(Lighting.seen_level(eng, d, g.pos) == Lighting.DIM, "PHB 183: darkvision sees darkness as dim light")
	check(eng.can_see(d, g) and Lighting.passive_vs(eng, d, g) == int(d.passive) - 5, "PHB 183: it sees the orc, at -5 to passive Perception")
	check(not eng.can_see(h, g), "PHB 183: without darkvision, darkness is heavily obscured")
	g.pos = Vector2i(17, 6)
	check(eng.can_see(d, g), "PHB 183: it works out to 60 ft")
	g.pos = Vector2i(18, 6)
	check(not eng.can_see(d, g), "PHB 183: and no further")
