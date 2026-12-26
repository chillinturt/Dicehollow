extends Node
## Combat RAW test plan, chat 15: CR 7-30 monsters (2014 MM). Adult and ancient chromatic dragons, lich, beholder, mind
## flayer, vampire, aboleth, drow priestess of Lolth, the bosses the Underdark and the Feywild field, and the golems.
## Uses tests/helpers/party_fixture.gd and fixed dice. Legendary action timing, Legendary Resistance and lair actions
## themselves are raw_legendary_test's.
## Run: Godot --headless --path . res://tests/raw_foes3_test.tscn   (exit code 1 on failure)
##
## Known simplifications, not asserted here:
## - The drow matron is the Monster Manual's Drow Priestess of Lolth (the Matron Mother is from Mordenkainen's, outside
##   the plan's books). Her Summon Demon is left to the DM.
## - The ancient dragons' numbers are the 2014 Monster Manual's as remembered, not checked against the printed page.
## - A lich's phylactery is not an object: it rejuvenates unless the DM removes its body from the map. It has no lair actions.
## - A beholder the game plays leaves its central eye as the DM aimed it (closed to begin with); it has no lair actions.
##   The Telekinetic Ray pushes the target 30 ft away, and doesn't move objects.
## - A vampire's mist is taken off the fight at once and reforms after 3 hours at 1 hit point. Forbiddance, running water,
##   a stake to the heart, shapechanging and Children of the Night are the DM's, and so is breaking its Charm by harm.
## - An aboleth's Mucous Cloud is the DM's, it doesn't control what an enslaved creature does, and its disease's
##   underwater healing is the DM's.
## - A troll still dies on reaching 0 hit points; only what stops its Regeneration is asserted.
## - A clay golem's Haste and a flesh golem's Berserk are the DM's.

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
	_dragons()
	_lich()
	_beholder_rays()
	_beholder_cone()
	_mind_flayer()
	_regeneration()
	_vampire()
	_aboleth()
	_drow()
	_realm_bosses()
	_golems()
	_game_plays_them()
	PF.real_dice()
	print("raw_foes3_test: %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ---------------------------------------------------------------- helpers

func board() -> void:
	PF.real_dice()
	eng = PF.engine(48, 32)
	eng.s.legendary_auto = false

func pc(at: Vector2i, role := "paladin") -> Dictionary:
	var c := PF.add_pc(eng, PF.sheet(role, 11), at)
	c.max_hp = 400
	c.hp = 400
	c.resist = []
	c.features.erase("aura_of_protection")
	c.features.erase("aura_of_courage")
	c.features.erase("aura_of_devotion")
	c.features.erase("uncanny_dodge")
	c.cond_immune = []
	return c

func mon(mid: String, at: Vector2i, team := "enemy") -> Dictionary:
	return PF.add_mon(eng, mid, at, team)

func saves(t: Dictionary, pass_them: bool) -> void:
	for a in Data.ABILITIES:
		t.save_bonus[a] = 60 if pass_them else -60

func act(c: Dictionary, kind: String, name_has: String) -> Dictionary:
	for a in eng.get_actions(c):
		if a.kind == kind and name_has in str(a.name):
			return a
	return {}

func use(c: Dictionary, a: Dictionary, targets: Array, cell := Vector2i(-1, -1)) -> bool:
	var p := {"targets": targets.map(func(t): return t.id)}
	if cell.x >= 0:
		p.cell = cell
	elif not targets.is_empty():
		p.cell = targets[0].pos
	return eng.execute(c.id, str(a.id), p)

func save_act(c: Dictionary, name_: String, targets: Array, cell: Vector2i) -> void:
	for m in c.mactions:
		if str(m.name) == name_:
			eng._monster_save_action(c, {"m": m, "area": m.get("area", {}), "target": "self_area"}, targets, cell)

func atk(c: Dictionary, name_: String) -> Dictionary:
	for a in c.attacks:
		if str(a.name) == name_:
			return a
	return {}

## A sure hit (d20 15 against AC 1), every other die `v`.
func strike(c: Dictionary, t: Dictionary, name_: String, v := 3) -> void:
	t.ac = 1
	PF.all_dice(v)
	PF.d20([], 15)
	eng._attack_with(c, t, atk(c, name_))
	PF.real_dice()

func conds(t: Dictionary, cond: String) -> bool:
	return eng.has_cond(t, cond)

func clean(t: Dictionary) -> void:
	t.effects = []
	t.hp = t.max_hp
	t.dead = false
	t.death = {"s": 0, "f": 0, "stable": false, "dead": false}
	t.erase("body_gone")

func leg(c: Dictionary, name_: String) -> Dictionary:
	for la in c.get("legendary_acts", []):
		if str(la.name) == name_:
			return la
	return {}

func leg_do(c: Dictionary, name_: String, targets: Array) -> bool:
	for a in eng._legendary_actions(c):
		if str(a.leg.name) == name_:
			return eng._legendary_do(c, a, targets, targets[0].pos if not targets.is_empty() else c.pos)
	return false

func hurt(t: Dictionary, n: int, type: String, magic := true) -> void:
	eng.apply_damage(t, [{"amount": n, "type": type}], {}, {"magic": magic})

# ---------------------------------------------------------------- dragons

func _dragons() -> void:
	print("== adult and ancient dragons")
	# colour, age, CR, AC, HP, breath dice count, die, save, DC, type, Frightful Presence DC, wing DC
	var rows := [
		["white", "adult", 13, 18, 200, 12, 8, "con", 19, "cold", 14, 19],
		["black", "adult", 14, 19, 195, 12, 8, "dex", 18, "acid", 16, 19],
		["green", "adult", 15, 19, 207, 16, 6, "con", 18, "poison", 16, 19],
		["blue", "adult", 16, 19, 225, 12, 10, "dex", 19, "lightning", 17, 20],
		["red", "adult", 17, 19, 256, 18, 6, "dex", 21, "fire", 19, 22],
		["white", "ancient", 20, 20, 333, 16, 8, "con", 22, "cold", 16, 22],
		["black", "ancient", 21, 22, 367, 15, 8, "dex", 22, "acid", 19, 23],
		["green", "ancient", 22, 21, 385, 22, 6, "con", 22, "poison", 19, 23],
		["blue", "ancient", 23, 22, 481, 16, 10, "dex", 23, "lightning", 20, 24],
		["red", "ancient", 24, 22, 546, 26, 6, "dex", 24, "fire", 21, 25]]
	for r in rows:
		var who := "%s %s dragon" % [r[1], r[0]]
		board()
		var d := mon("%s_%s_dragon" % [r[1], r[0]], Vector2i(10, 10))
		check(int(d.cr) == r[2] and int(d.ac) == r[3] and int(d.max_hp) == r[4], "MM: %s is CR %d, AC %d, %d hp" % [who, r[2], r[3], r[4]])
		check(int(d.get("legendary", {}).get("max", 0)) == 3 and int(d.get("legendary_res", 0)) == 3, "MM: %s has 3 legendary actions and Legendary Resistance 3/day" % who)
		check(d.get("lair_acts", []).size() >= 2, "MM: %s has its colour's lair actions" % who)
		var breath: Dictionary = {}
		var fp: Dictionary = {}
		for m in d.mactions:
			if "Breath" in str(m.name) and m.has("damage"):
				breath = m
			if str(m.name) == "Frightful Presence":
				fp = m
		check(str(breath.get("save", "")) == r[7] and int(breath.get("dc", 0)) == r[8], "MM: %s breath is a DC %d %s save" % [who, r[8], str(r[7]).to_upper()])
		check(int(fp.get("dc", 0)) == r[10], "MM: %s Frightful Presence is DC %d" % [who, r[10]])
		check(int(leg(d, "Wing Attack").get("dc", leg(d, "Wing Attack (2 actions)").get("dc", 0))) == r[11], "MM: %s Wing Attack is DC %d" % [who, r[11]])
		var t := pc(Vector2i(15, 11))
		for ok in [false, true]:
			clean(t)
			saves(t, ok)
			PF.all_dice(2)
			PF.d20([], 10)
			save_act(d, str(breath.name), [t], t.pos)
			PF.real_dice()
			var full: int = 2 * int(r[5])
			var want: int = full / 2 if ok else full
			check(400 - int(t.hp) == want, "MM: %s breath deals %dd%d %s, %s" % [who, r[5], r[6], r[9], "half on a save" if ok else "all on a failure"])
	board()
	var a := mon("ancient_red_dragon", Vector2i(10, 10))
	check(int(a.sz) == 4 and int(atk(a, "Bite").reach) == 15 and int(atk(a, "Tail").reach) == 20, "MM: an ancient dragon is Gargantuan, with a 15-ft bite and a 20-ft tail")
	check(int(leg(a, "Wing Attack").get("area", {}).get("size", 0)) == 15, "MM: an ancient dragon's Wing Attack reaches 15 ft")

# ---------------------------------------------------------------- lich

func _lich() -> void:
	print("== lich")
	board()
	var l := mon("lich", Vector2i(10, 10))
	var t := pc(Vector2i(11, 10))
	check(int(l.cr) == 21 and int(l.ac) == 17 and int(l.max_hp) == 135, "MM 202: lich is CR 21, AC 17, 135 hp")
	check(l.tags.has("turn_resistance") and int(l.legendary_res) == 3, "MM 202: Turn Resistance and Legendary Resistance 3/day")
	check(int(l.casting[0].dc) == 20 and l.slots_max.size() == 9, "MM 202: an 18th-level wizard's slots up to 9th, spell save DC 20")
	for sid in l.casting[0].spells:
		if Data.spell(sid).is_empty():
			check(false, "lich spell %s exists" % sid)
	hurt(l, 30, "slashing", false)
	check(int(l.hp) == 135, "MM 202: immune to nonmagical slashing")
	hurt(l, 30, "slashing", true)
	check(int(l.hp) == 105, "MM 202: a magic weapon hurts it")
	hurt(l, 20, "cold", true)
	check(int(l.hp) == 95, "MM 202: resistance to cold")
	hurt(l, 20, "poison", true)
	check(int(l.hp) == 95, "MM 202: immune to poison")
	for cnd in ["charmed", "frightened", "paralyzed", "poisoned"]:
		eng.add_effect(l, {"name": cnd, "cond": cnd, "src": t.id, "rounds": 5})
		check(not conds(l, cnd), "MM 202: can't be %s" % cnd)
	# Paralyzing Touch.
	check(int(atk(l, "Paralyzing Touch").to_hit) == 12 and atk(l, "Paralyzing Touch").magic, "MM 203: Paralyzing Touch is a +12 melee spell attack")
	saves(t, false)
	strike(l, t, "Paralyzing Touch")
	check(400 - int(t.hp) == 9, "MM 203: Paralyzing Touch deals 3d6 cold")
	check(conds(t, "paralyzed"), "MM 203: a failed DC 18 CON save paralyzes")
	check(t.effects.any(func(e): return e.get("cond", "") == "paralyzed" and e.has("save_ends")), "MM 203: the paralysis is repeated-save")
	clean(t)
	saves(t, true)
	strike(l, t, "Paralyzing Touch")
	check(not conds(t, "paralyzed") and int(t.hp) == 391, "MM 203: a made save takes the damage without the paralysis")
	# Legendary actions.
	check(int(leg(l, "Cantrip").cost) == 1 and int(leg(l, "Paralyzing Touch").cost) == 2 and int(leg(l, "Frightening Gaze").cost) == 2 and int(leg(l, "Disrupt Life").cost) == 3, "MM 203: legendary costs 1, 2, 2 and 3")
	l.hp = 135
	clean(t)
	PF.fight(eng, t)
	var zombie := mon("zombie", Vector2i(10, 12))
	eng.s.order.append(zombie.id)
	saves(t, false)
	saves(zombie, false)
	var zhp: int = int(zombie.hp)
	PF.all_dice(2)
	PF.d20([], 10)
	check(leg_do(l, "Disrupt Life", [t]), "MM 203: Disrupt Life can be taken")
	PF.real_dice()
	check(400 - int(t.hp) == 12, "MM 203: Disrupt Life deals 6d6 necrotic on a failure")
	check(int(zombie.hp) == zhp, "MM 203: Disrupt Life passes over undead")
	check(int(l.legendary.left) == 0, "MM 203: Disrupt Life spends all three actions")
	l.legendary.left = 3
	clean(t)
	saves(t, true)
	check(leg_do(l, "Frightening Gaze", [t]) and not conds(t, "frightened"), "MM 203: a made save shrugs off Frightening Gaze")
	saves(t, false)
	l.legendary.left = 3
	leg_do(l, "Frightening Gaze", [t])
	check(not conds(t, "frightened"), "MM 203: after a success the creature is immune to the gaze for 24 hours")
	var t2 := pc(Vector2i(9, 10))
	saves(t2, false)
	l.legendary.left = 3
	leg_do(l, "Frightening Gaze", [t2])
	check(conds(t2, "frightened"), "MM 203: a failed DC 18 WIS save frightens")
	l.legendary.left = 3
	clean(t)
	t.ac = 1
	PF.all_dice(2)
	PF.d20([], 15)
	check(leg_do(l, "Cantrip", [t]), "MM 203: Cantrip can be taken")
	PF.real_dice()
	check(400 - int(t.hp) == 8 and int(l.legendary.left) == 2, "MM 203: the cantrip is Ray of Frost, 4d8 cold, for one action")
	# Rejuvenation.
	eng.end_combat()
	l.hp = 1
	PF.all_dice(3)
	hurt(l, 500, "force")
	PF.real_dice()
	check(l.dead and int(l.get("rejuv_at", 0)) == int(eng.s.get("clock", 0)) + 3 * 14400, "MM 202: a destroyed lich sets a new body for 1d10 days later")
	eng.pass_time(2 * 14400)
	check(l.dead, "MM 202: not back before the days are up")
	eng.pass_time(14400)
	check(not l.dead and int(l.hp) == 135, "MM 202: Rejuvenation: it returns with all its hit points")

# ---------------------------------------------------------------- beholder

func ray(b: Dictionary, t: Dictionary, n: int, pass_it: bool, die := 3) -> void:
	clean(t)
	saves(t, pass_it)
	PF.all_dice(die)
	PF.d20([], 10)
	eng.eye_ray(b, {"dc": 16, "range": 120}, t, n)
	PF.real_dice()

func _beholder_rays() -> void:
	print("== beholder: eye rays")
	board()
	var b := mon("beholder", Vector2i(10, 10))
	var t := pc(Vector2i(16, 10))
	check(int(b.cr) == 13 and int(b.ac) == 18 and int(b.max_hp) == 180 and b.get("hover", false), "MM 28: beholder is CR 13, AC 18, 180 hp, and hovers")
	ray(b, t, 1, false)
	check(conds(t, "charmed"), "MM 28: Charm Ray charms on a failed WIS save")
	ray(b, t, 1, true)
	check(not conds(t, "charmed"), "MM 28: Charm Ray does nothing on a save")
	ray(b, t, 2, false)
	check(conds(t, "paralyzed"), "MM 28: Paralyzing Ray paralyzes on a failed CON save")
	ray(b, t, 3, false)
	check(conds(t, "frightened"), "MM 28: Fear Ray frightens on a failed WIS save")
	ray(b, t, 4, false)
	check(eng.mod_any(t, "no_reactions") and t.effects.any(func(e): return float(e.get("mods", {}).get("speed_mult", 1.0)) == 0.5), "MM 28: Slowing Ray halves speed and takes reactions")
	ray(b, t, 4, true)
	check(t.effects.is_empty(), "MM 28: Slowing Ray does nothing on a DEX save")
	ray(b, t, 5, false)
	check(400 - int(t.hp) == 24, "MM 28: Enervation Ray deals 8d8 necrotic")
	ray(b, t, 5, true)
	check(400 - int(t.hp) == 12, "MM 28: Enervation Ray deals half on a save")
	var at: Vector2i = t.pos
	ray(b, t, 6, false)
	check(conds(t, "restrained"), "MM 28: Telekinetic Ray restrains on a failed STR save")
	check(absi(t.pos.x - at.x) + absi(t.pos.y - at.y) > 0 and eng.dist_to_cell(t, at) <= 30, "MM 28: Telekinetic Ray moves the target up to 30 ft")
	t.pos = at
	ray(b, t, 7, false)
	check(conds(t, "unconscious"), "MM 28: Sleep Ray knocks out on a failed WIS save")
	hurt(t, 5, "fire")
	check(not conds(t, "unconscious"), "MM 28: damage wakes the sleeper")
	var sk := mon("skeleton", Vector2i(12, 14))
	saves(sk, false)
	eng.eye_ray(b, {"dc": 16}, sk, 7)
	check(not conds(sk, "unconscious"), "MM 28: Sleep Ray doesn't touch undead")
	ray(b, t, 8, false)
	check(conds(t, "restrained") and t.effects.any(func(e): return e.get("tag", "") == "turning_to_stone" and e.tick_cid == t.id), "MM 28: Petrification Ray restrains and starts turning the target to stone")
	eng.start_combat()
	PF.give_turn(eng, t)
	PF.all_dice(3)
	PF.d20([], 10)
	eng.end_turn()
	PF.real_dice()
	check(conds(t, "petrified"), "MM 28: failing again at the end of its next turn, it is petrified")
	eng.end_combat()
	ray(b, t, 9, false)
	check(400 - int(t.hp) == 30, "MM 28: Disintegration Ray deals 10d8 force")
	ray(b, t, 9, true)
	check(int(t.hp) == 400, "MM 28: Disintegration Ray does nothing on a DEX save")
	clean(t)
	saves(t, false)
	t.hp = 10
	PF.all_dice(3)
	eng.eye_ray(b, {"dc": 16}, t, 9)
	PF.real_dice()
	check(t.death.dead and t.get("body_gone", false), "MM 28: a creature the Disintegration Ray drops to 0 is dust")
	ray(b, t, 10, false)
	check(400 - int(t.hp) == 30, "MM 28: Death Ray deals 10d10 necrotic")
	clean(t)
	saves(t, false)
	t.hp = 10
	PF.all_dice(3)
	eng.eye_ray(b, {"dc": 16}, t, 10)
	PF.real_dice()
	check(t.death.dead and not t.get("body_gone", false), "MM 28: a creature the Death Ray drops to 0 dies")
	# Three different rays, over up to three targets.
	clean(t)
	var t2 := pc(Vector2i(16, 14))
	var t3 := pc(Vector2i(16, 6))
	for x in [t, t2, t3]:
		saves(x, true)
	PF.fight(eng, b)
	PF.clear_log(eng)
	PF.all_dice(3)
	PF.d20([], 10)
	Dice.rig(10, [5, 5, 9, 10])
	check(use(b, act(b, "meyes", "Eye Rays"), [t, t2, t3]), "MM 28: Eye Rays is an action at up to three targets")
	PF.real_dice()
	var txt := PF.log_text(eng)
	check("Enervation Ray" in txt and "Disintegration Ray" in txt and "Death Ray" in txt, "MM 28: a repeated roll is rerolled: three different rays")
	check(txt.count("Enervation Ray") == 1, "MM 28: the same ray isn't fired twice")
	# Legendary: one random ray.
	PF.give_turn(eng, t)
	PF.clear_log(eng)
	b.legendary.left = 3
	PF.all_dice(3)
	PF.d20([], 10)
	check(leg_do(b, "Eye Ray", [t]), "MM 28: its legendary action is one eye ray")
	PF.real_dice()
	check(int(b.legendary.left) == 2 and "Fear Ray" in PF.log_text(eng), "MM 28: the legendary ray is random (a 3 is Fear) and costs one action")

func _beholder_cone() -> void:
	print("== beholder: antimagic cone")
	board()
	var b := mon("beholder", Vector2i(20, 15))
	var front := pc(Vector2i(28, 15), "cleric")
	var back := pc(Vector2i(8, 15), "cleric")
	PF.fight(eng, b)
	check(not eng.in_antimagic(front), "MM 28: no antimagic while the eye is closed")
	var a := act(b, "mcone", "Antimagic Cone")
	check(not a.is_empty() and str(a.cost) == "free", "MM 28: aiming the central eye takes no action")
	check(use(b, a, [], Vector2i(26, 15)), "MM 28: the beholder aims its cone")
	check(eng.in_antimagic(front), "MM 28: a creature in front, inside 150 ft, is in antimagic")
	check(not eng.in_antimagic(back), "MM 28: a creature behind it isn't")
	check(not eng.in_antimagic(b), "MM 28: the beholder isn't in its own cone")
	check(eng.cell_in_antimagic(Vector2i(26, 15)) and not eng.cell_in_antimagic(Vector2i(10, 15)), "MM 28: the cone's squares are antimagic, those behind aren't")
	var bless := eng.add_effect(front, {"name": "Test ward", "spell": "bless", "src": back.id, "rounds": 10, "mods": {"ac": 5}})
	check(not bless.is_empty() and eng.mod_sum(front, "ac") == 0, "MM 28: a spell effect is suppressed in the cone")
	PF.clear_log(eng)
	front.effects = []
	saves(front, false)
	PF.all_dice(3)
	eng.eye_ray(b, {"dc": 16}, front, 5)
	PF.real_dice()
	check(int(front.hp) == 400, "MM 28: the cone works against the beholder's own eye rays")
	eng.eye_ray(b, {"dc": 16}, back, 5)
	check(int(back.hp) < 400, "MM 28: a ray at a creature outside the cone works")
	use(b, act(b, "mcone", "Antimagic Cone"), [], Vector2i(14, 15))
	check(eng.in_antimagic(back) and not eng.in_antimagic(front), "MM 28: turning the eye moves the cone")
	use(b, act(b, "mcone", "Antimagic Cone"), [], b.pos)
	check(not eng.in_antimagic(back) and not b.has("amf_cone"), "MM 28: it can close the eye")
	PF.give_turn(eng, front)
	check(not act(b, "mcone", "Antimagic Cone").get("enabled", true), "MM 28: it aims the cone only on its own turn")

# ---------------------------------------------------------------- mind flayer

func _mind_flayer() -> void:
	print("== mind flayer")
	board()
	var f := mon("mind_flayer", Vector2i(10, 10))
	var t := pc(Vector2i(11, 10))
	check(int(f.cr) == 7 and int(f.ac) == 15 and int(f.max_hp) == 71 and f.tags.has("magic_resistance"), "MM 222: mind flayer is CR 7, AC 15, 71 hp, with Magic Resistance")
	saves(t, false)
	PF.all_dice(3)
	save_act(f, "Mind Blast", [t], t.pos)
	PF.real_dice()
	check(400 - int(t.hp) == 16, "MM 222: Mind Blast deals 4d8 + 4 psychic on a failure")
	check(conds(t, "stunned") and t.effects.any(func(e): return e.get("cond", "") == "stunned" and e.has("save_ends")), "MM 222: and stuns for a minute, with a repeated save")
	check(not f.recharge.get("Mind Blast", true), "MM 222: Mind Blast recharges on 5-6")
	clean(t)
	saves(t, true)
	save_act(f, "Mind Blast", [t], t.pos)
	check(int(t.hp) == 400 and not conds(t, "stunned"), "MM 222: a made INT save avoids all of it")
	clean(t)
	saves(t, false)
	strike(f, t, "Tentacles")
	check(400 - int(t.hp) == 10, "MM 222: Tentacles deal 2d10 + 4 psychic")
	check(conds(t, "grappled") and t.effects.any(func(e): return e.get("cond", "") == "grappled" and int(e.get("escape_dc", 0)) == 15), "MM 222: a Medium target is grappled, escape DC 15")
	check(conds(t, "stunned"), "MM 222: and stunned on a failed DC 15 INT save")
	eng.remove_effects_where(t, func(e): return e.get("cond", "") == "grappled")
	check(not conds(t, "stunned"), "MM 222: the stun ends with the grapple")
	clean(t)
	saves(t, true)
	strike(f, t, "Tentacles")
	check(conds(t, "grappled") and not conds(t, "stunned"), "MM 222: a made save leaves it grappled, not stunned")
	var big := mon("ogre", Vector2i(10, 14), "party")
	strike(f, big, "Tentacles")
	check(not conds(big, "grappled"), "MM 222: a Large creature isn't grappled")
	# Extract Brain.
	var brain: Dictionary = atk(f, "Extract Brain")
	clean(t)
	check(eng.attack_requirement(f, t, brain) != "", "MM 222: no Extract Brain on a creature it isn't grappling")
	eng.add_effect(t, {"name": "Grappled", "cond": "grappled", "src": f.id, "rounds": 99})
	check(eng.attack_requirement(f, t, brain) != "", "MM 222: nor on one it grapples that can still act")
	eng.add_effect(t, {"name": "Stunned", "cond": "stunned", "src": f.id, "rounds": 99})
	check(eng.attack_requirement(f, t, brain) == "", "MM 222: an incapacitated humanoid it grapples can have its brain extracted")
	var owl := mon("owlbear", Vector2i(10, 6), "party")
	eng.add_effect(owl, {"name": "Grappled", "cond": "grappled", "src": f.id, "rounds": 99})
	eng.add_effect(owl, {"name": "Stunned", "cond": "stunned", "src": f.id, "rounds": 99})
	check(eng.attack_requirement(f, owl, brain) != "", "MM 222: only a humanoid")
	strike(f, t, "Extract Brain")
	check(int(t.hp) > 0 and not t.death.dead, "MM 222: damage that leaves it standing doesn't kill")
	t.hp = 10
	strike(f, t, "Extract Brain", 5)
	check(t.death.dead, "MM 222: Extract Brain kills a creature it drops to 0 hit points")
	clean(t)
	PF.fight(eng, f)
	for a in eng.get_actions(f):
		if a.kind == "weapon" and str(a.atk.name) == "Extract Brain":
			check(not use(f, a, [t]), "MM 222: the action is refused against a creature that doesn't qualify")

# ---------------------------------------------------------------- regeneration

func _turn_of(c: Dictionary) -> void:
	PF.all_dice(3)
	PF.d20([], 10)
	PF.give_turn(eng, c)
	PF.real_dice()

func _regeneration() -> void:
	print("== regeneration and what stops it")
	for row in [["troll", "fire", 10], ["troll", "acid", 10], ["vampire_spawn", "radiant", 10], ["vampire", "radiant", 20]]:
		board()
		var m := mon(row[0], Vector2i(10, 10))
		var t := pc(Vector2i(20, 20))
		PF.fight(eng, t)
		m.hp = 40
		_turn_of(m)
		check(int(m.hp) == 40 + int(row[2]), "MM: %s regains %d hit points at the start of its turn" % [row[0], row[2]])
		m.hp = 60
		hurt(m, 8, row[1])
		var after: int = int(m.hp)
		_turn_of(m)
		check(int(m.hp) == after, "MM: %s damage stops the %s regenerating at its next turn" % [row[1], row[0]])
		_turn_of(m)
		check(int(m.hp) == after + int(row[2]), "MM: and the %s regenerates again the turn after" % row[0])
	board()
	var tr := mon("troll", Vector2i(10, 10))
	var p := pc(Vector2i(20, 20))
	PF.fight(eng, p)
	tr.hp = 40
	hurt(tr, 8, "slashing")
	_turn_of(tr)
	check(int(tr.hp) == 42, "MM 291: slashing doesn't stop a troll")

# ---------------------------------------------------------------- vampire

func _vampire() -> void:
	print("== vampire")
	board()
	var v := mon("vampire", Vector2i(10, 10))
	var t := pc(Vector2i(11, 10))
	check(int(v.cr) == 13 and int(v.ac) == 16 and int(v.max_hp) == 144 and int(v.legendary_res) == 3, "MM 297: vampire is CR 13, AC 16, 144 hp, Legendary Resistance 3/day")
	hurt(v, 20, "slashing", false)
	check(int(v.hp) == 134, "MM 297: resistance to nonmagical slashing")
	hurt(v, 20, "slashing", true)
	check(int(v.hp) == 114, "MM 297: a magic weapon does full damage")
	# Sunlight.
	PF.fight(eng, t)
	eng.s.light = "daylight"
	v.hp = 100
	v.erase("regen_off")
	_turn_of(v)
	check(int(v.hp) == 80, "MM 297: 20 radiant damage for starting its turn in sunlight, and no regeneration")
	check(eng.attack_advantage(v, t, true, atk(v, "Unarmed Strike")) < 0, "MM 297: disadvantage on attack rolls in sunlight")
	PF.d20([15, 3], 10)
	var dark_r: Dictionary = eng.ability_check(v, {"label": "Strength", "ability": "str"})
	check(Dice.rig_left(20) == 0, "MM 297: disadvantage on ability checks in sunlight (two d20s)")
	eng.s.light = "bright"
	PF.d20([15, 3], 10)
	eng.ability_check(v, {"label": "Strength", "ability": "str"})
	check(Dice.rig_left(20) == 1, "MM 297: one d20 for a check out of the sun")
	PF.real_dice()
	check(eng.attack_advantage(v, t, true, atk(v, "Unarmed Strike")) >= 0, "MM 297: no disadvantage out of the sun")
	# Bite.
	var bite: Dictionary = atk(v, "Bite")
	clean(t)
	check(eng.attack_requirement(v, t, bite) != "", "MM 297: no bite on a free, able creature")
	saves(t, false)
	strike(v, t, "Unarmed Strike (grapple)")
	check(int(t.hp) == 400 and conds(t, "grappled") and t.effects.any(func(e): return int(e.get("escape_dc", 0)) == 18), "MM 297: instead of damage, the unarmed strike grapples (escape DC 18)")
	check(eng.attack_requirement(v, t, bite) == "", "MM 297: it can bite a creature it grapples")
	v.hp = 60
	strike(v, t, "Bite")
	var lost: int = 400 - int(t.hp)
	check(lost == 16, "MM 297: Bite deals 1d6 + 4 piercing and 3d6 necrotic")
	check(int(t.max_hp) == 391 and int(t.max_hp_cut) == 9, "MM 297: the hit point maximum drops by the necrotic damage taken")
	check(int(v.hp) == 69, "MM 297: and the vampire regains that many hit points")
	clean(t)
	t.max_hp = 400
	eng.add_effect(t, {"name": "Restrained", "cond": "restrained", "src": "", "rounds": 9})
	check(eng.attack_requirement(v, t, bite) == "", "MM 297: it can bite a restrained creature")
	clean(t)
	eng.add_effect(t, {"name": "Stunned", "cond": "stunned", "src": "", "rounds": 9})
	check(eng.attack_requirement(v, t, bite) == "", "MM 297: it can bite an incapacitated creature")
	# Charm.
	clean(t)
	saves(t, false)
	save_act(v, "Charm", [t], t.pos)
	check(conds(t, "charmed"), "MM 297: Charm: a humanoid that fails a DC 17 WIS save is charmed")
	var wolf := mon("wolf", Vector2i(10, 13), "party")
	saves(wolf, false)
	save_act(v, "Charm", [wolf], wolf.pos)
	check(not conds(wolf, "charmed"), "MM 297: Charm works on humanoids only")
	# Legendary.
	check(int(leg(v, "Move").cost) == 1 and int(leg(v, "Unarmed Strike").cost) == 1 and int(leg(v, "Bite").cost) == 2, "MM 298: legendary Move 1, Unarmed Strike 1, Bite 2")
	clean(t)
	v.legendary.left = 3
	check(not leg_do(v, "Bite", [t]) and int(v.legendary.left) == 3, "MM 298: the legendary Bite needs a held creature too, and isn't spent otherwise")
	eng.add_effect(t, {"name": "Grappled", "cond": "grappled", "src": v.id, "rounds": 99})
	t.ac = 1
	PF.all_dice(3)
	PF.d20([], 15)
	check(leg_do(v, "Bite", [t]) and int(v.legendary.left) == 1, "MM 298: a legendary Bite costs two actions")
	PF.real_dice()
	# Misty Escape.
	eng.end_combat()
	v.hp = 5
	PF.clear_log(eng)
	hurt(v, 500, "force")
	check(v.dead and v.get("misted", false) and "Misty Escape" in PF.log_text(eng), "MM 297: dropped to 0 hit points out of the sun, it turns to mist")
	eng.pass_time(1800)
	check(not v.dead and int(v.hp) == 1 and not v.has("misted"), "MM 297: and it reforms in its coffin at 1 hit point")
	eng.s.light = "daylight"
	hurt(v, 500, "force")
	check(v.dead and not v.get("misted", false) and not v.has("rejuv_at"), "MM 297: dropped in sunlight, there is no escape")

# ---------------------------------------------------------------- aboleth

func _aboleth() -> void:
	print("== aboleth")
	board()
	var a := mon("aboleth", Vector2i(10, 10))
	var t := pc(Vector2i(12, 10), "rogue")
	check(int(a.cr) == 10 and int(a.ac) == 17 and int(a.max_hp) == 135 and int(a.swim) == 40, "MM 13: aboleth is CR 10, AC 17, 135 hp, swim 40")
	check(int(atk(a, "Tentacle").to_hit) == 9 and int(atk(a, "Tentacle").reach) == 10, "MM 13: Tentacle +9, reach 10 ft")
	saves(t, false)
	strike(a, t, "Tentacle")
	check(400 - int(t.hp) == 11, "MM 13: Tentacle deals 2d6 + 5 bludgeoning")
	check(t.effects.any(func(e): return e.get("tag", "") == "aboleth_disease" and e.get("disease", false)), "MM 13: a failed DC 14 CON save gives its disease")
	var before: int = int(t.hp)
	eng.heal_creature(t, 20, {})
	check(int(t.hp) == before, "MM 13: the diseased creature can't regain hit points")
	clean(t)
	saves(t, true)
	strike(a, t, "Tentacle")
	check(t.effects.is_empty(), "MM 13: a made save avoids the disease")
	PF.fight(eng, a)
	clean(t)
	saves(t, false)
	check(use(a, act(a, "msave", "Enslave"), [t]), "MM 13: Enslave is an action")
	check(conds(t, "charmed"), "MM 13: a failed DC 14 WIS save enslaves (charmed)")
	check(int(a.resources["mact_Enslave"].cur) == 2 and int(a.resources["mact_Enslave"].max) == 3, "MM 13: Enslave is 3/day")
	hurt(t, 5, "fire")
	check(conds(t, "charmed"), "MM 13: a failed repeat save on taking damage keeps it enslaved")
	saves(t, true)
	hurt(t, 5, "fire")
	check(not conds(t, "charmed"), "MM 13: a made repeat save on taking damage frees it")
	# Legendary.
	check(int(leg(a, "Detect").cost) == 1 and int(leg(a, "Tail Swipe").cost) == 1 and int(leg(a, "Psychic Drain").cost) == 2, "MM 13: legendary Detect 1, Tail Swipe 1, Psychic Drain 2")
	clean(t)
	a.legendary.left = 3
	check(not leg_do(a, "Psychic Drain", [t]) and int(a.legendary.left) == 3, "MM 13: Psychic Drain needs a creature it has charmed")
	eng.add_effect(t, {"name": "Charmed", "cond": "charmed", "src": a.id, "rounds": 99})
	a.hp = 100
	PF.all_dice(3)
	check(leg_do(a, "Psychic Drain", [t]), "MM 13: Psychic Drain on an enslaved creature")
	PF.real_dice()
	check(400 - int(t.hp) == 9 and int(a.hp) == 109 and int(a.legendary.left) == 1, "MM 13: 3d6 psychic, the aboleth heals as much, two actions spent")
	clean(t)
	a.legendary.left = 3
	t.ac = 1
	PF.all_dice(3)
	PF.d20([], 15)
	check(leg_do(a, "Tail Swipe", [t]), "MM 13: Tail Swipe can be taken")
	PF.real_dice()
	check(400 - int(t.hp) == 14, "MM 13: Tail Swipe is its tail: 3d6 + 5 bludgeoning")

# ---------------------------------------------------------------- drow

func _drow() -> void:
	print("== drow priestess of Lolth")
	board()
	var d := mon("drow_priestess", Vector2i(10, 10))
	var t := pc(Vector2i(11, 10))
	check(int(d.cr) == 8 and int(d.ac) == 16 and int(d.max_hp) == 71, "MM 129: priestess of Lolth is CR 8, AC 16, 71 hp")
	check(int(d.casting[0].dc) == 14 and d.slots_max == [4, 3, 3, 3, 2], "MM 129: a 10th-level cleric's slots, spell save DC 14")
	for sid in d.casting[0].spells:
		if Data.spell(sid).is_empty():
			check(false, "priestess spell %s exists" % sid)
	strike(d, t, "Scourge")
	check(400 - int(t.hp) == 20, "MM 129: Scourge deals 1d6 + 2 piercing and 5d6 poison")
	check(d.tags.has("fey_ancestry"), "MM 129: Fey Ancestry")
	eng.s.light = "daylight"
	check(eng.attack_advantage(d, t, true, atk(d, "Scourge")) < 0, "MM 129: Sunlight Sensitivity: disadvantage on attacks in daylight")
	eng.s.light = "bright"
	check(eng.attack_advantage(d, t, true, atk(d, "Scourge")) >= 0, "MM 129: none underground")

# ---------------------------------------------------------------- realm bosses

func _realm_bosses() -> void:
	print("== Underdark and Feywild bosses")
	var ids := func(h: String) -> Array:
		return EncounterBuilder.pool({"habitat": h, "no_aquatic": false}, 1000000).map(func(m): return str(m.id))
	var lower: Array = ids.call("underdark_lower")
	for mid in ["beholder", "mind_flayer", "aboleth", "vampire", "drow_priestess"]:
		check(mid in lower, "the Lower Underdark can field a %s" % mid)
	var upper: Array = ids.call("underdark_upper")
	check("mind_flayer" in upper and "drow_priestess" in upper and not "beholder" in upper, "the Upper Underdark has mind flayers and drow priestesses, and no beholder")
	var fey: Array = ids.call("feywild")
	check("treant" in fey and not "lich" in fey and not "ancient_red_dragon" in fey, "a Feywild court's strongest is the treant, not a lich or an ancient dragon")
	board()
	var tr := mon("treant", Vector2i(10, 10))
	var t := pc(Vector2i(12, 10))
	check(int(tr.cr) == 9 and int(tr.ac) == 16 and int(tr.max_hp) == 138, "MM 289: treant is CR 9, AC 16, 138 hp")
	strike(tr, t, "Slam")
	check(400 - int(t.hp) == 15, "MM 289: Slam deals 3d6 + 6 bludgeoning")
	clean(t)
	t.pos = Vector2i(20, 10)
	strike(tr, t, "Rock")
	check(400 - int(t.hp) == 18, "MM 289: Rock deals 4d10 + 6 bludgeoning at range")

# ---------------------------------------------------------------- golems

func _golems() -> void:
	print("== golems")
	for row in [["flesh_golem", "lightning"], ["clay_golem", "acid"], ["iron_golem", "fire"]]:
		board()
		var g := mon(row[0], Vector2i(10, 10))
		g.hp = 40
		hurt(g, 25, row[1])
		check(int(g.hp) == 65, "MM 167-170: %s absorbs %s: no damage, and it regains that many hit points" % [row[0], row[1]])
		g.hp = int(g.max_hp) - 5
		hurt(g, 25, row[1])
		check(int(g.hp) == int(g.max_hp), "MM 167-170: %s doesn't absorb past its maximum" % row[0])
		g.hp = 60
		eng.apply_damage(g, [{"amount": 10, "type": row[1]}, {"amount": 7, "type": "force"}], {}, {"magic": true})
		check(int(g.hp) == 63, "MM 167-170: %s takes the rest of a mixed blow as normal" % row[0])
	for mid in ["flesh_golem", "clay_golem", "stone_golem", "iron_golem"]:
		board()
		var g := mon(mid, Vector2i(10, 10))
		var t := pc(Vector2i(14, 10), "wizard")
		check(g.tags.has("magic_resistance"), "MM 167-170: %s has Magic Resistance" % mid)
		check(atk(g, "Slam").magic, "MM 167-170: %s's attacks are magical" % mid)
		hurt(g, 30, "slashing", false)
		check(int(g.hp) == int(g.max_hp), "MM 167-170: %s is immune to nonmagical slashing" % mid)
		hurt(g, 30, "slashing", true)
		check(int(g.hp) == int(g.max_hp) - 30, "MM 167-170: %s is hurt by a magic weapon" % mid)
		saves(g, false)
		PF.clear_log(eng)
		eng._sp_polymorph(t, Data.spell("polymorph"), {}, [g], {"opts": {}, "dc": 30})
		check(g.form.is_empty() and "Immutable Form" in PF.log_text(eng), "MM 167-170: %s can't be polymorphed (Immutable Form)" % mid)
		for cnd in ["charmed", "frightened", "paralyzed", "petrified", "poisoned"]:
			eng.add_effect(g, {"name": cnd, "cond": cnd, "src": t.id, "rounds": 5})
			check(not conds(g, cnd), "MM 167-170: %s can't be %s" % [mid, cnd])
	# Aversion of Fire.
	board()
	var f := mon("flesh_golem", Vector2i(10, 10))
	var p := pc(Vector2i(11, 10))
	PF.fight(eng, p)
	hurt(f, 6, "cold")
	check(not eng.mod_any(f, "disadvantage_attack"), "MM 169: cold doesn't trouble a flesh golem")
	hurt(f, 6, "fire")
	check(eng.mod_any(f, "disadvantage_attack") and f.effects.any(func(e): return e.get("tag", "") == "fire_aversion" and "str" in e.mods.check_dis), "MM 169: Aversion of Fire: disadvantage on attacks and ability checks")
	PF.give_turn(eng, f)
	check(eng.mod_any(f, "disadvantage_attack"), "MM 169: still during its next turn")
	PF.all_dice(3)
	PF.d20([], 10)
	eng.end_turn()
	PF.real_dice()
	check(not eng.mod_any(f, "disadvantage_attack"), "MM 169: it ends with that turn")
	# Stone golem: Slow.
	board()
	var st := mon("stone_golem", Vector2i(10, 10))
	var t2 := pc(Vector2i(12, 10))
	saves(t2, false)
	save_act(st, "Slow", [], t2.pos)
	check(eng.mod_any(t2, "no_reactions") and t2.effects.any(func(e): return e.get("name", "") == "Slowed" and e.has("save_ends")), "MM 170: a stone golem's Slow: DC 17 WIS save or no reactions and half speed, repeated save")
	check(not st.recharge.get("Slow", true), "MM 170: Slow recharges on 5-6")
	clean(t2)
	saves(t2, true)
	save_act(st, "Slow", [], t2.pos)
	check(t2.effects.is_empty(), "MM 170: a made save isn't slowed")
	# Iron golem: Poison Breath.
	board()
	var ir := mon("iron_golem", Vector2i(10, 10))
	var t3 := pc(Vector2i(12, 10))
	saves(t3, false)
	PF.all_dice(3)
	save_act(ir, "Poison Breath", [t3], t3.pos)
	PF.real_dice()
	check(400 - int(t3.hp) == 30, "MM 170: an iron golem's Poison Breath deals 10d8 poison on a failed DC 19 CON save")

# ---------------------------------------------------------------- the game plays them

## Each new monster fights the party under the game's AI: it must act, and every fight must keep moving.
func _game_plays_them() -> void:
	print("== the game plays them")
	for mid in ["ancient_white_dragon", "ancient_black_dragon", "ancient_green_dragon", "ancient_blue_dragon", "ancient_red_dragon",
			"lich", "beholder", "mind_flayer", "vampire", "aboleth", "drow_priestess"]:
		PF.real_dice()
		eng = PF.engine(30, 20)
		var ai := CombatAI.new(eng)
		var party: Dictionary = PF.add_party(eng, 15, Vector2i(3, 3))
		for p in party.values():
			p.ai = true
		var m := mon(mid, Vector2i(16, 7))
		# Five 15th-level heroes can kill a 71 HP mind flayer or priestess before its first turn: enough HP to get there.
		m.max_hp = maxi(int(m.max_hp), 400)
		m.hp = m.max_hp
		eng.start_combat()
		PF.clear_log(eng)
		var turns := 0
		var its := 0
		var said := false
		while eng.s.in_combat and turns < 36 and its < 4:
			var cur: Dictionary = eng.current()
			if cur.id == m.id:
				its += 1
				PF.clear_log(eng)
			ai.run_turn(cur)
			if cur.id == m.id and (" uses " in PF.log_text(eng) or "attack" in PF.log_text(eng).to_lower() or "cast" in PF.log_text(eng).to_lower()):
				said = true
			if eng.s.in_combat and str(eng.current().get("id", "")) == str(cur.id):
				eng.end_turn()
			if eng.side_defeated() != "":
				eng.end_combat()
			turns += 1
		check(its > 0 and said, "the game plays a %s: it acts on its turn" % mid)
