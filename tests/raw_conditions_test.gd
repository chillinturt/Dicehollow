extends Node
## Combat RAW test plan, chat 5: the 15 conditions and the six levels of exhaustion, one check per rule line of
## PHB Appendix A (pp.290-292). Uses tests/helpers/party_fixture.gd and fixed dice.
## Run: Godot --headless --path . res://tests/raw_conditions_test.tscn   (exit code 1 on failure)
##
## Known simplifications, not asserted here:
## - Blinded and deafened don't auto-fail checks that need sight or hearing: the game doesn't tag checks by sense.
## - "Can't speak" isn't tracked, beyond what stops spells.
## - Unconscious doesn't drop what the creature holds.
## - Petrified doesn't track weight or ageing, or disease.

const PF = preload("res://tests/helpers/party_fixture.gd")

var eng: CombatEngine
var a: Dictionary   # a party paladin at (5,5)
var t: Dictionary   # a goblin dummy beside it at (6,5)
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
	_blinded()
	_charmed()
	_deafened()
	_frightened()
	_grappled()
	_incapacitated()
	_invisible()
	_paralyzed()
	_petrified()
	_poisoned()
	_prone()
	_restrained()
	_stunned()
	_unconscious()
	_exhaustion()
	PF.real_dice()
	print("raw_conditions_test: %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ---------------------------------------------------------------- helpers

func board(foe_at := Vector2i(6, 5)) -> void:
	PF.real_dice()
	eng = PF.engine()
	a = PF.add_pc(eng, PF.sheet("paladin", 5), Vector2i(5, 5))
	t = PF.add_mon(eng, "goblin", foe_at)
	t.max_hp = 999
	t.hp = 999
	t.ac = 10
	t.save_bonus = {"str": 0, "dex": 0, "con": 0, "int": 0, "wis": 0, "cha": 0}
	PF.fight(eng, a)

func give(c: Dictionary, cond: String, src: Dictionary = {}) -> void:
	eng.add_effect(c, {"name": cond.capitalize(), "cond": cond, "src": str(src.get("id", "")), "rounds": 99, "tick_cid": "none"})

func exh(c: Dictionary, levels: int) -> void:
	for i in levels:
		eng.add_effect(c, {"name": "Exhaustion", "rounds": 99999, "tick_cid": "none", "mods": {"exhaustion": 1}})

func adv(x: Dictionary, y: Dictionary, melee := true) -> int:
	return eng.attack_advantage(x, y, melee, {} if melee else {"range": 80})

## The net roll of an ability check by `c`: 1 advantage, -1 disadvantage, 0 straight.
func check_roll(c: Dictionary, o: Dictionary) -> int:
	PF.d20([5, 15], 10)
	eng.ability_check(c, o)
	var left: int = Dice.rig_left(20)
	if left > 0:
		PF.real_dice()
		return 0
	PF.d20([15, 5], 10)
	var r: Dictionary = eng.ability_check(c, o)
	PF.real_dice()
	var bonus_free: int = int(r.total) - (eng.skill_bonus(c, str(o.skill)) if o.has("skill") else eng.plain_check_bonus(c, str(o.ability)))
	return 1 if bonus_free == 15 else -1

func save_roll(c: Dictionary, ab: String) -> int:
	c.save_bonus[ab] = 0
	PF.d20([5, 15], 10)
	var low_first: bool = eng.saving_throw(c, ab, 10, {})
	var left: int = Dice.rig_left(20)
	PF.real_dice()
	if left > 0:
		return 0
	return 1 if low_first else -1

func actions_enabled(c: Dictionary) -> Array:
	return eng.get_actions(c).filter(func(x): return x.enabled and x.kind != "toggle" and str(x.id) != "stand").map(func(x): return str(x.id))

func melee_crits(x: Dictionary, y: Dictionary) -> bool:
	PF.d20([], 15)
	var r: Dictionary = eng.roll_attack(x, y, {"name": "Test", "to_hit": 30, "melee": true, "reach": 5}, {"melee": true, "fixed_target": true})
	PF.real_dice()
	return bool(r.hit) and bool(r.crit)

func ranged_crits(x: Dictionary, y: Dictionary) -> bool:
	PF.d20([], 15)
	var r: Dictionary = eng.roll_attack(x, y, {"name": "Test", "to_hit": 30, "melee": false, "range": 80}, {"melee": false, "fixed_target": true})
	PF.real_dice()
	return bool(r.hit) and bool(r.crit)

# ---------------------------------------------------------------- the conditions

func _blinded() -> void:
	print("== Blinded (PHB 290)")
	board()
	give(t, "blinded")
	check(not eng.can_see(t, a), "PHB 290: a blinded creature can't see")
	check(adv(a, t) == 1, "PHB 290: attacks against a blinded creature have advantage")
	check(adv(t, a) == -1, "PHB 290: a blinded creature's attacks have disadvantage")

func _charmed() -> void:
	print("== Charmed (PHB 290)")
	board()
	give(a, "charmed", t)
	check(eng.sanctuary_blocks(a, t), "PHB 290: a charmed creature can't attack or target its charmer with harm")
	var other := PF.add_mon(eng, "goblin", Vector2i(5, 6))
	check(not eng.sanctuary_blocks(a, other), "PHB 290: it can still attack anyone else")
	for sk in ["persuasion", "deception", "intimidation", "performance"]:
		check(check_roll(t, {"skill": sk, "against": a}) == 1, "PHB 290: the charmer has advantage on %s against the creature" % sk)
	check(check_roll(t, {"skill": "athletics", "against": a}) == 0, "PHB 290: no advantage on a check that isn't social")
	check(check_roll(other, {"skill": "persuasion", "against": a}) == 0, "PHB 290: only the charmer has the advantage")

func _deafened() -> void:
	print("== Deafened (PHB 290)")
	board()
	give(t, "deafened")
	check(eng.has_cond(t, "deafened"), "PHB 290: deafened is tracked")
	check(adv(a, t) == 0 and adv(t, a) == 0, "PHB 290: deafened changes no attack rolls")

func _frightened() -> void:
	print("== Frightened (PHB 290)")
	board(Vector2i(10, 5))
	give(a, "frightened", t)
	check(adv(a, t, true) == -1, "PHB 290: disadvantage on attacks while the source is in sight")
	check(check_roll(a, {"ability": "int"}) == -1, "PHB 290: disadvantage on ability checks while the source is in sight")
	check(eng.passive_score(a, "perception") == int(a.passive) - 5, "PHB 175/290: -5 to passive Perception while the source is in sight")
	check(save_roll(a, "con") == 0, "PHB 290: saving throws are unaffected")
	var reach: Dictionary = eng.reachable(a, 30)
	check(not reach.has(Vector2i(6, 5)), "PHB 290: it can't willingly move closer to the source")
	check(reach.has(Vector2i(4, 5)), "PHB 290: it can move away")
	check(reach.has(Vector2i(5, 6)), "PHB 290: it can move without getting closer")
	# A wall between them, right across the map.
	for y in 16:
		eng.set_cell(Vector2i(8, y), EngineBase.WALL)
	check(not eng.los(a, t), "set-up: a wall breaks the line of sight")
	check(adv(a, t, true) == 0, "PHB 290: no disadvantage on attacks once the source is out of sight")
	check(check_roll(a, {"ability": "int"}) == 0, "PHB 290: no disadvantage on checks once the source is out of sight")
	check(eng.passive_score(a, "perception") == int(a.passive), "PHB 290: no passive penalty once the source is out of sight")
	check(not eng.reachable(a, 30).has(Vector2i(6, 5)), "PHB 290: out of sight, it still can't move closer")
	board(Vector2i(10, 5))
	give(a, "frightened", t)
	give(a, "blinded")
	check(not eng.reachable(a, 30).has(Vector2i(6, 5)), "PHB 290: blinded, it still can't move closer to the source")
	board(Vector2i(10, 5))
	give(a, "frightened")
	check(check_roll(a, {"ability": "int"}) == -1, "a fright with no source (set by the DM) gives disadvantage")

func _grappled() -> void:
	print("== Grappled (PHB 290)")
	board()
	eng.add_effect(a, {"name": "Grappled", "cond": "grappled", "src": t.id, "rounds": 99, "tick_cid": "none", "escape_dc": 12})
	check(eng.eff_speed(a) == 0, "PHB 290: a grappled creature's speed is 0")
	eng.add_effect(a, {"name": "Longstrider", "rounds": 99, "tick_cid": "none", "mods": {"speed": 10}})
	check(eng.eff_speed(a) == 0, "PHB 290: it benefits from no bonus to speed")
	give(t, "stunned")
	check(not eng.has_cond(a, "grappled"), "PHB 290: the grapple ends when the grappler is incapacitated")
	board()
	eng.add_effect(a, {"name": "Grappled", "cond": "grappled", "src": t.id, "rounds": 99, "tick_cid": "none", "escape_dc": 12})
	eng.push_creature(a, eng.center_of(t), 15)
	eng.release_broken_grapples()
	check(not eng.has_cond(a, "grappled"), "PHB 290: the grapple ends when an effect takes the creature out of reach")

func _incapacitated() -> void:
	print("== Incapacitated (PHB 290)")
	board()
	check(not actions_enabled(a).is_empty(), "set-up: the paladin has actions")
	check(eng.can_react(a), "set-up: the paladin can react")
	give(a, "incapacitated")
	check(actions_enabled(a).is_empty(), "PHB 290: an incapacitated creature can't take actions or bonus actions")
	check(not eng.can_react(a), "PHB 290: an incapacitated creature can't take reactions")
	check(eng.eff_speed(a) > 0, "PHB 290: incapacitated alone doesn't stop movement")

func _invisible() -> void:
	print("== Invisible (PHB 291)")
	board()
	give(t, "invisible")
	check(not eng.can_see(a, t), "PHB 291: an invisible creature can't be seen without special senses")
	check(adv(a, t) == -1, "PHB 291: attacks against it have disadvantage")
	check(adv(t, a) == 1, "PHB 291: its attacks have advantage")
	eng.add_effect(a, {"name": "See Invisibility", "rounds": 99, "tick_cid": "none", "mods": {"see_invisible_ft": 120}})
	check(eng.can_see(a, t), "PHB 291: magic that sees the invisible sees it")

func _paralyzed() -> void:
	print("== Paralyzed (PHB 291)")
	board()
	give(t, "paralyzed")
	check(eng.is_incapacitated(t), "PHB 291: a paralyzed creature is incapacitated")
	check(not eng.can_react(t), "PHB 291: it can't react")
	check(eng.eff_speed(t) == 0, "PHB 291: it can't move")
	PF.d20([], 20)
	t.save_bonus.str = 30
	t.save_bonus.dex = 30
	check(not eng.saving_throw(t, "str", 5, {}), "PHB 291: it automatically fails STR saves")
	check(not eng.saving_throw(t, "dex", 5, {}), "PHB 291: it automatically fails DEX saves")
	check(eng.saving_throw(t, "wis", 5, {}), "PHB 291: other saves are rolled")
	check(adv(a, t) == 1, "PHB 291: attacks against it have advantage")
	check(melee_crits(a, t), "PHB 291: a hit from within 5 ft is a critical hit")
	t.pos = Vector2i(9, 5)
	check(not ranged_crits(a, t), "PHB 291: a hit from 20 ft is not a critical hit")
	t.pos = Vector2i(6, 5)
	check(ranged_crits(a, t), "PHB 291: a ranged attack that hits from within 5 ft is a critical hit too")

func _petrified() -> void:
	print("== Petrified (PHB 291)")
	board()
	give(t, "petrified")
	check(eng.is_incapacitated(t), "PHB 291: a petrified creature is incapacitated")
	check(eng.eff_speed(t) == 0, "PHB 291: it can't move")
	check(adv(a, t) == 1, "PHB 291: attacks against it have advantage")
	PF.d20([], 20)
	t.save_bonus.str = 30
	t.save_bonus.dex = 30
	check(not eng.saving_throw(t, "str", 5, {}), "PHB 291: it automatically fails STR saves")
	check(not eng.saving_throw(t, "dex", 5, {}), "PHB 291: it automatically fails DEX saves")
	PF.real_dice()
	for typ in ["slashing", "fire", "psychic", "force", "radiant"]:
		t.hp = 999
		eng.apply_damage(t, [{"amount": 20, "type": typ}], a)
		check(t.hp == 989, "PHB 291: it has resistance to %s damage" % typ)
	t.hp = 999
	eng.apply_damage(t, [{"amount": 20, "type": "poison"}], a)
	check(t.hp == 999, "PHB 291: it is immune to poison damage")
	give(t, "poisoned")
	check(not eng.has_cond(t, "poisoned"), "PHB 291: it can't be poisoned")

func _poisoned() -> void:
	print("== Poisoned (PHB 292)")
	board()
	give(a, "poisoned")
	check(adv(a, t) == -1, "PHB 292: a poisoned creature's attacks have disadvantage")
	check(check_roll(a, {"ability": "int"}) == -1, "PHB 292: its ability checks have disadvantage")
	check(save_roll(a, "con") == 0, "PHB 292: its saving throws are unaffected")
	check(adv(t, a) == 0, "PHB 292: attacks against it are unaffected")
	# Initiative is a Dexterity check.
	PF.real_dice()
	eng = PF.engine()
	a = PF.add_pc(eng, PF.sheet("paladin", 5), Vector2i(5, 5))
	a.init_bonus = 0
	give(a, "poisoned")
	PF.d20([15, 5], 10)
	eng.start_combat()
	PF.real_dice()
	check(int(a.init) == 5, "PHB 189/292: initiative is an ability check, so poison gives it disadvantage")

func _prone() -> void:
	print("== Prone (PHB 292)")
	board()
	give(t, "prone")
	check(adv(a, t, true) == 1, "PHB 292: a melee attack from within 5 ft has advantage")
	check(adv(a, t, false) == -1 or adv(a, t, false) == 0, "set-up: a ranged attack in melee already has disadvantage")
	t.pos = Vector2i(10, 5)
	check(adv(a, t, false) == -1, "PHB 292: a ranged attack from 25 ft has disadvantage")
	check(adv(a, t, true) == -1, "PHB 292: any attack from beyond 5 ft has disadvantage, a reach weapon too")
	t.pos = Vector2i(6, 5)
	board()
	give(a, "prone")
	check(adv(a, t) == -1, "PHB 292: a prone creature's attacks have disadvantage")
	var half: int = eng.eff_speed(a) / 2
	check(eng.stand_cost(a) == half, "PHB 190: standing up costs half your speed")
	check(eng.stand_up(a) and not eng.has_cond(a, "prone"), "PHB 190: standing up ends it")
	check(int(a.turn.moved) == half, "PHB 190: the movement is spent")
	board()
	give(a, "prone")
	a.turn.moved = eng.eff_speed(a) - 10
	check(not eng.can_stand(a), "PHB 190: you can't stand up without enough movement left")
	var crawl: Dictionary = eng.reachable(a, eng.move_left(a))
	check(crawl.has(Vector2i(4, 5)) and int(crawl[Vector2i(4, 5)].cost) == 10, "PHB 292: crawling costs 1 extra foot per foot")

func _restrained() -> void:
	print("== Restrained (PHB 292)")
	board()
	give(t, "restrained")
	check(eng.eff_speed(t) == 0, "PHB 292: a restrained creature's speed is 0")
	eng.add_effect(t, {"name": "Longstrider", "rounds": 99, "tick_cid": "none", "mods": {"speed": 10}})
	check(eng.eff_speed(t) == 0, "PHB 292: it benefits from no bonus to speed")
	check(adv(a, t) == 1, "PHB 292: attacks against it have advantage")
	check(adv(t, a) == -1, "PHB 292: its attacks have disadvantage")
	check(save_roll(t, "dex") == -1, "PHB 292: its DEX saves have disadvantage")
	check(save_roll(t, "str") == 0, "PHB 292: its STR saves are unaffected")

func _stunned() -> void:
	print("== Stunned (PHB 292)")
	board()
	give(t, "stunned")
	check(eng.is_incapacitated(t), "PHB 292: a stunned creature is incapacitated")
	check(not eng.can_react(t), "PHB 292: it can't react")
	check(eng.eff_speed(t) == 0, "PHB 292: it can't move")
	PF.d20([], 20)
	t.save_bonus.str = 30
	t.save_bonus.dex = 30
	check(not eng.saving_throw(t, "str", 5, {}), "PHB 292: it automatically fails STR saves")
	check(not eng.saving_throw(t, "dex", 5, {}), "PHB 292: it automatically fails DEX saves")
	check(adv(a, t) == 1, "PHB 292: attacks against it have advantage")
	check(not melee_crits(a, t), "PHB 292: a hit on it is not an automatic critical")

func _unconscious() -> void:
	print("== Unconscious (PHB 292)")
	board()
	give(t, "unconscious")
	check(eng.is_incapacitated(t), "PHB 292: an unconscious creature is incapacitated")
	check(not eng.can_react(t), "PHB 292: it can't react")
	check(eng.eff_speed(t) == 0, "PHB 292: it can't move")
	check(eng.has_cond(t, "prone"), "PHB 292: it falls prone, even with hit points left (Sleep)")
	PF.d20([], 20)
	t.save_bonus.str = 30
	t.save_bonus.dex = 30
	check(not eng.saving_throw(t, "str", 5, {}), "PHB 292: it automatically fails STR saves")
	check(not eng.saving_throw(t, "dex", 5, {}), "PHB 292: it automatically fails DEX saves")
	check(adv(a, t) == 1, "PHB 292: a melee attack against it has advantage")
	check(melee_crits(a, t), "PHB 292: a hit from within 5 ft is a critical hit")
	t.pos = Vector2i(10, 5)
	check(adv(a, t, false) == 0, "PHB 292: from range, its advantage and prone's disadvantage cancel")
	t.pos = Vector2i(6, 5)
	eng.remove_effects_where(t, func(e): return e.get("cond", "") == "unconscious")
	check(eng.has_cond(t, "prone"), "PHB 292: waking up leaves it prone until it stands")
	board()
	a.hp = 0
	check(eng.has_cond(a, "unconscious") and eng.has_cond(a, "prone"), "PHB 197/292: a character at 0 hit points is unconscious and prone")

func _exhaustion() -> void:
	print("== Exhaustion (PHB 291)")
	board()
	check(check_roll(a, {"ability": "int"}) == 0, "PHB 291: no exhaustion, a straight check")
	exh(a, 1)
	check(check_roll(a, {"ability": "int"}) == -1, "PHB 291: level 1, disadvantage on ability checks")
	check(eng.eff_speed(a) == int(a.speed), "PHB 291: level 1, full speed")
	check(adv(a, t) == 0, "PHB 291: level 1, attacks unaffected")
	check(save_roll(a, "con") == 0, "PHB 291: level 1, saves unaffected")
	exh(a, 1)
	check(eng.eff_speed(a) == int(a.speed) / 2, "PHB 291: level 2, speed halved")
	check(adv(a, t) == 0, "PHB 291: level 2, attacks unaffected")
	exh(a, 1)
	check(adv(a, t) == -1, "PHB 291: level 3, disadvantage on attack rolls")
	check(save_roll(a, "con") == -1, "PHB 291: level 3, disadvantage on saving throws")
	check(eng.eff_max_hp(a) == int(a.max_hp), "PHB 291: level 3, full hit point maximum")
	exh(a, 1)
	check(eng.eff_max_hp(a) == int(a.max_hp) / 2, "PHB 291: level 4, hit point maximum halved")
	check(int(a.hp) == int(a.max_hp) / 2, "PHB 291: level 4, current hit points drop to the new maximum")
	eng.heal_creature(a, 999, a, "test")
	check(int(a.hp) == int(a.max_hp) / 2, "PHB 291: level 4, healing stops at the halved maximum")
	check(eng.eff_speed(a) == int(a.speed) / 2, "PHB 291: the effects add up: level 4 still has half speed")
	exh(a, 1)
	check(eng.eff_speed(a) == 0, "PHB 291: level 5, speed 0")
	check(eng.alive(a), "PHB 291: level 5, alive")
	exh(a, 1)
	check(not eng.alive(a) or bool(a.death.dead), "PHB 291: level 6, death")
	board()
	exh(a, 2)
	eng.remove_exhaustion_level(a)
	check(eng.exhaustion(a) == 1, "PHB 291: finishing a rest or Greater Restoration removes one level")
	var sk := PF.add_mon(eng, "skeleton", Vector2i(10, 10))
	exh(sk, 1)
	check(eng.exhaustion(sk) == 0, "MM 272: a creature immune to exhaustion gains no levels")
