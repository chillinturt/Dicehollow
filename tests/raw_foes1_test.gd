extends Node
## Combat RAW test plan, chat 5: the CR 0-2 monsters the party meets first, each trait in a fight with exact numbers
## (2014 MM). Uses tests/helpers/party_fixture.gd and fixed dice.
## Run: Godot --headless --path . res://tests/raw_foes1_test.tscn   (exit code 1 on failure)
##
## Known simplifications, not asserted here:
## - Aggressive is a bonus-action Dash offered while the orc can see an enemy; the extra movement isn't held to
##   "toward that enemy".
## - A giant spider's web is ended by the Strength check only; the web can't be attacked (AC 10, 5 HP).
## - A creature killed by a shadow doesn't rise as a new shadow.
## - A stirge doesn't detach itself by choice with 5 ft of movement; it lets go when full or when its host drops dead.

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
	_goblin()
	_kobold()
	_wolf()
	_zombie()
	_skeleton()
	_orc()
	_stirge()
	_spider()
	_cultist()
	_captain()
	_ghoul()
	_shadow()
	_bugbear()
	PF.real_dice()
	print("raw_foes1_test: %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ---------------------------------------------------------------- helpers

func pc(role: String, at: Vector2i, opts := {}) -> Dictionary:
	var c := PF.add_pc(eng, PF.sheet(role, 3, opts), at)
	c.max_hp = 200
	c.hp = 200
	c.ac = 10
	return c

func mon(mid: String, at: Vector2i) -> Dictionary:
	return PF.add_mon(eng, mid, at)

func board() -> void:
	PF.real_dice()
	eng = PF.engine()

func atk(c: Dictionary, name: String) -> Dictionary:
	for x in eng.attacks_of(c):
		if str(x.name) == name:
			return x
	return {}

## `c` swings `name` at `t`; the attack d20 is `d`, every other d20 `save`, every other die `die`.
func swing(c: Dictionary, t: Dictionary, name: String, d := 15, save := 2, die := 3) -> Dictionary:
	PF.all_dice(die)
	PF.d20([d], save)
	var r: Dictionary = eng._attack_with(c, t, atk(c, name))
	PF.real_dice()
	return r

func action(c: Dictionary, aid: String) -> Dictionary:
	for x in eng.get_actions(c):
		if str(x.id) == aid:
			return x
	return {}

func usable(c: Dictionary, aid: String) -> bool:
	var x := action(c, aid)
	return not x.is_empty() and bool(x.enabled)

# ---------------------------------------------------------------- the monsters

func _goblin() -> void:
	print("== Goblin: Nimble Escape (MM 166)")
	board()
	var p := pc("paladin", Vector2i(5, 5))
	var g := mon("goblin", Vector2i(6, 5))
	PF.fight(eng, g)
	check(usable(g, "b_disengage"), "MM 166: Disengage as a bonus action")
	check(not action(g, "b_hide").is_empty(), "MM 166: Hide as a bonus action")
	check(action(g, "b_dash").is_empty(), "MM 166: no Dash as a bonus action")
	check(eng.execute(g.id, "b_disengage", {}), "it disengages")
	check(int(g.turn.action) > 0, "MM 166: the action is still free after the bonus Disengage")
	check(bool(g.turn.get("disengaged", false)), "PHB 192: its movement provokes nothing")
	check(eng.opportunity_threats(g, [Vector2i(7, 5), Vector2i(8, 5)]).is_empty() and eng.can_react(p), "PHB 195: no opportunity attack from the paladin")

func _kobold() -> void:
	print("== Kobold: Pack Tactics (MM 195)")
	board()
	var p := pc("paladin", Vector2i(5, 5))
	var k := mon("kobold", Vector2i(6, 5))
	var mate := mon("kobold", Vector2i(12, 12))
	PF.fight(eng, k)
	check(eng.attack_advantage(k, p, true) == 0, "MM 195: alone against the target, a straight roll")
	mate.pos = Vector2i(5, 6)
	check(eng.attack_advantage(k, p, true) == 1, "MM 195: advantage with an ally within 5 ft of the target")
	mate.pos = Vector2i(5, 7)
	check(eng.attack_advantage(k, p, true) == 0, "MM 195: no advantage with the ally 10 ft from the target")
	mate.pos = Vector2i(5, 6)
	eng.add_effect(mate, {"name": "Stunned", "cond": "stunned", "rounds": 9, "tick_cid": "none"})
	check(eng.attack_advantage(k, p, true) == 0, "MM 195: no advantage from an incapacitated ally")
	var friend := pc("rogue", Vector2i(4, 5))
	check(eng.attack_advantage(k, p, true) == 0, "MM 195: the target's own friends don't count")

func _wolf() -> void:
	print("== Wolf: Bite knocks prone (MM 341)")
	board()
	var p := pc("paladin", Vector2i(5, 5))
	var w := mon("wolf", Vector2i(6, 5))
	PF.fight(eng, w)
	p.save_bonus.str = 0
	swing(w, p, "Bite", 15, 11)
	check(not eng.has_cond(p, "prone"), "MM 341: a STR save of 11 keeps its feet (DC 11)")
	check(p.hp == 200 - 8, "MM 341: the bite deals 2d4 + 2 (3s: 8)")
	PF.give_turn(eng, w)
	swing(w, p, "Bite", 15, 10)
	check(eng.has_cond(p, "prone"), "MM 341: a STR save of 10 is knocked prone")

func _zombie() -> void:
	print("== Zombie: Undead Fortitude (MM 316)")
	board()
	var p := pc("paladin", Vector2i(5, 5))
	var z := mon("zombie", Vector2i(6, 5))
	PF.fight(eng, p)
	z.save_bonus.con = 0
	z.hp = 5
	PF.d20([], 15)
	eng.apply_damage(z, [{"amount": 10, "type": "slashing"}], p)
	check(eng.alive(z) and int(z.hp) == 1, "MM 316: 10 damage, a CON save of 15 leaves it at 1 hp (DC 5 + 10)")
	z.hp = 5
	PF.d20([], 14)
	eng.apply_damage(z, [{"amount": 10, "type": "slashing"}], p)
	check(int(z.hp) <= 0, "MM 316: 10 damage, a CON save of 14 drops it: the DC counts all the damage, not the excess")
	board()
	p = pc("paladin", Vector2i(5, 5))
	z = mon("zombie", Vector2i(6, 5))
	PF.fight(eng, p)
	z.hp = 5
	PF.d20([], 20)
	eng.apply_damage(z, [{"amount": 6, "type": "radiant"}], p)
	check(int(z.hp) <= 0, "MM 316: no save against radiant damage")
	board()
	p = pc("paladin", Vector2i(5, 5))
	z = mon("zombie", Vector2i(6, 5))
	PF.fight(eng, p)
	z.hp = 5
	PF.d20([], 20)
	eng.apply_damage(z, [{"amount": 6, "type": "slashing"}], p, {"crit": true})
	check(int(z.hp) <= 0, "MM 316: no save against a critical hit")

func _skeleton() -> void:
	print("== Skeleton: vulnerable to bludgeoning (MM 272)")
	board()
	var p := pc("paladin", Vector2i(5, 5))
	var k := mon("skeleton", Vector2i(6, 5))
	PF.fight(eng, p)
	k.max_hp = 500
	for row in [["bludgeoning", 14], ["slashing", 7], ["piercing", 7], ["poison", 0]]:
		k.hp = 500
		eng.apply_damage(k, [{"amount": 7, "type": row[0]}], p)
		check(500 - int(k.hp) == int(row[1]), "MM 272: 7 %s damage does %d" % [row[0], row[1]])
	eng.add_effect(k, {"name": "Poisoned", "cond": "poisoned", "rounds": 9, "tick_cid": "none"})
	check(not eng.has_cond(k, "poisoned"), "MM 272: immune to being poisoned")

func _orc() -> void:
	print("== Orc: Aggressive (MM 246)")
	board()
	var p := pc("paladin", Vector2i(5, 5))
	var o := mon("orc", Vector2i(16, 5))
	PF.fight(eng, o)
	check(usable(o, "b_dash"), "MM 246: a bonus-action move while it can see an enemy")
	for y in 16:
		eng.set_cell(Vector2i(10, y), EngineBase.WALL)
	check(not usable(o, "b_dash"), "MM 246: not without a hostile creature it can see")
	for y in 16:
		eng.set_cell(Vector2i(10, y), EngineBase.FLOOR)
	var before: int = eng.move_left(o)
	check(eng.execute(o.id, "b_dash", {}), "it uses Aggressive")
	check(eng.move_left(o) == before + 30, "MM 246: up to its speed in extra movement")
	check(int(o.turn.action) > 0, "MM 246: the action is still free")

func _stirge() -> void:
	print("== Stirge: attach and drain (MM 284)")
	board()
	var p := pc("paladin", Vector2i(5, 5))
	var ally := pc("rogue", Vector2i(4, 5))
	var st := mon("stirge", Vector2i(6, 5))
	PF.fight(eng, st)
	swing(st, p, "Blood Drain", 15, 10, 2)
	check(p.hp == 195, "MM 284: the hit deals 1d4 + 3 (a 2: 5)")
	check(eng.attached_to(st) == p.id, "MM 284: the stirge attaches to the creature it hit")
	check(eng.attacks_of(st).is_empty(), "MM 284: attached, it makes no attacks")
	PF.all_dice(1)
	PF.give_turn(eng, st)
	check(p.hp == 191, "MM 284: at the start of the stirge's turn the target loses 1d4 + 3 (a 1: 4)")
	check(eng.attached_to(st) == p.id, "MM 284: 4 drained, it stays on")
	PF.all_dice(2)
	PF.give_turn(eng, st)
	check(p.hp == 186, "MM 284: the second drain takes 5")
	check(eng.attached_to(st) == p.id, "MM 284: 9 drained, it stays on")
	PF.give_turn(eng, st)
	check(p.hp == 181, "MM 284: the third drain takes 5")
	check(eng.attached_to(st) == "", "MM 284: it detaches once it has drained 10 or more")
	check(not eng.attacks_of(st).is_empty(), "MM 284: detached, it can attack again")
	PF.real_dice()

	board()
	p = pc("paladin", Vector2i(5, 5))
	ally = pc("rogue", Vector2i(4, 5))
	st = mon("stirge", Vector2i(6, 5))
	PF.fight(eng, st)
	check(action(ally, "pull_off").is_empty(), "no Pull off action with nothing attached")
	swing(st, p, "Blood Drain", 15, 10, 2)
	PF.give_turn(eng, ally)
	check(usable(ally, "pull_off"), "MM 284: a creature within 5 ft of the target can pull the stirge off")
	check(eng.execute(ally.id, "pull_off", {"targets": [p.id]}), "the rogue pulls it off")
	check(eng.attached_to(st) == "", "MM 284: it is detached")
	check(int(ally.turn.action) <= 0, "MM 284: pulling it off takes an action")

	board()
	p = pc("paladin", Vector2i(5, 5))
	ally = pc("rogue", Vector2i(4, 5))
	st = mon("stirge", Vector2i(6, 5))
	PF.fight(eng, st)
	swing(st, p, "Blood Drain", 15, 10, 2)
	PF.give_turn(eng, p)
	check(usable(p, "pull_off"), "MM 284: the target can pull it off itself")
	p.death.dead = true
	p.dead = true
	p.hp = 0
	check(eng.attached_to(st) == "", "MM 284: it detaches when the target dies")

	board()
	p = pc("paladin", Vector2i(5, 5))
	st = mon("stirge", Vector2i(6, 5))
	PF.fight(eng, st)
	swing(st, p, "Blood Drain", 1, 10, 2)
	check(eng.attached_to(st) == "", "MM 284: a miss doesn't attach it")

func _spider() -> void:
	print("== Giant spider: bite and web (MM 328)")
	board()
	var p := pc("paladin", Vector2i(5, 5))
	var sp := mon("giant_spider", Vector2i(6, 5))
	PF.fight(eng, sp)
	p.save_bonus.con = 0
	swing(sp, p, "Bite", 15, 10, 3)
	check(p.hp == 200 - 6 - 6, "MM 328: a failed DC 11 CON save adds 2d8 poison (3s: 6 + 6)")
	p.hp = 200
	swing(sp, p, "Bite", 15, 11, 3)
	check(p.hp == 200 - 6 - 3, "MM 328: a successful save halves the poison (3)")
	board()
	p = pc("paladin", Vector2i(5, 5))
	sp = mon("giant_spider", Vector2i(10, 5))
	PF.fight(eng, sp)
	PF.d20([], 15)
	check(eng.execute(sp.id, "atk:" + str(atk(sp, "Web").get("id", "")), {"targets": [p.id]}), "the spider shoots its web")
	PF.real_dice()
	check(eng.has_cond(p, "restrained"), "MM 328: a web hit restrains")
	check(p.hp == 200, "MM 328: the web deals no damage")
	PF.give_turn(eng, sp)
	sp.recharge["Web"] = false
	check(not usable(sp, "atk:" + str(atk(sp, "Web").get("id", ""))), "MM 328: Web waits for its recharge")
	PF.all_dice(4)
	PF.give_turn(eng, sp)
	check(not bool(sp.recharge.get("Web", true)), "MM 328: a 4 doesn't recharge it")
	PF.all_dice(5)
	PF.give_turn(eng, sp)
	check(bool(sp.recharge.get("Web", true)), "MM 328: Recharge 5-6: a 5 does")
	PF.real_dice()
	p.skills.athletics = 0
	p.skills.acrobatics = 30
	PF.give_turn(eng, p)
	PF.d20([], 11)
	eng.execute(p.id, "escape", {})
	check(eng.has_cond(p, "restrained"), "MM 328: a Strength check of 11 doesn't break the web (DC 12)")
	PF.give_turn(eng, p)
	PF.d20([], 12)
	eng.execute(p.id, "escape", {})
	PF.real_dice()
	check(not eng.has_cond(p, "restrained"), "MM 328: a Strength check of 12 breaks it, as an action")

func _cultist() -> void:
	print("== Cultist: Dark Devotion (MM 345)")
	for mid in ["cultist", "cult_fanatic"]:
		board()
		var c := mon(mid, Vector2i(6, 5))
		c.save_bonus.wis = 0
		for cond in ["charmed", "frightened"]:
			PF.d20([5, 15], 10)
			check(eng.saving_throw(c, "wis", 12, {}, {"cond": cond}), "MM 345: %s has advantage on a save against being %s" % [mid, cond])
		PF.d20([5, 15], 10)
		check(not eng.saving_throw(c, "wis", 12, {}, {"cond": "paralyzed"}), "MM 345: %s has none against anything else" % mid)
	PF.real_dice()

func _captain() -> void:
	print("== Bandit captain: Parry (MM 344)")
	board()
	var p := pc("paladin", Vector2i(5, 5))
	var b := mon("bandit_captain", Vector2i(6, 5))
	PF.fight(eng, p)
	var sword := {"name": "Test sword", "to_hit": 0, "melee": true, "reach": 5}
	PF.d20([], 16)
	var r: Dictionary = eng.roll_attack(p, b, sword, {"melee": true, "fixed_target": true})
	check(not r.hit, "MM 344: a melee attack of 16 against AC 15 is parried (+2)")
	check(not eng.can_react(b), "MM 344: the parry used its reaction")
	r = eng.roll_attack(p, b, sword, {"melee": true, "fixed_target": true})
	check(r.hit, "MM 344: the next attack of 16 hits: one reaction a round")
	b.turn.reaction = true
	r = eng.roll_attack(p, b, {"name": "Test bow", "to_hit": 0, "melee": false, "range": 80}, {"melee": false, "fixed_target": true})
	check(r.hit and eng.can_react(b), "MM 344: no parry against a ranged attack")
	PF.d20([], 19)
	r = eng.roll_attack(p, b, sword, {"melee": true, "fixed_target": true})
	check(r.hit and eng.can_react(b), "MM 344: it keeps the reaction when +2 wouldn't turn the hit")
	PF.d20([], 16)
	eng.add_effect(b, {"name": "Blinded", "cond": "blinded", "rounds": 9, "tick_cid": "none"})
	PF.d20([], 16)
	r = eng.roll_attack(p, b, sword, {"melee": true, "fixed_target": true})
	check(r.hit, "MM 344: no parry against an attacker it can't see")
	PF.real_dice()

func _ghoul() -> void:
	print("== Ghoul: paralyzing claws (MM 148)")
	board()
	var p := pc("paladin", Vector2i(5, 5))
	var g := mon("ghoul", Vector2i(6, 5))
	PF.fight(eng, g)
	p.save_bonus.con = 0
	swing(g, p, "Claws", 15, 10)
	check(not eng.has_cond(p, "paralyzed"), "MM 148: a CON save of 10 resists (DC 10)")
	swing(g, p, "Claws", 15, 9)
	check(eng.has_cond(p, "paralyzed"), "MM 148: a CON save of 9 is paralyzed")
	check(p.effects.any(func(e): return e.get("cond", "") == "paralyzed" and int(e.get("rounds", 0)) == 10 and int(e.get("save_ends", {}).get("dc", 0)) == 10), "MM 148: for 1 minute, with a new save at the end of each of its turns")
	board()
	var elf := pc("monk", Vector2i(5, 5))
	g = mon("ghoul", Vector2i(6, 5))
	PF.fight(eng, g)
	elf.save_bonus.con = -30
	swing(g, elf, "Claws", 15, 2)
	check(elf.hp < 200, "the claws hit the elf")
	check(not eng.has_cond(elf, "paralyzed"), "MM 148: an elf isn't paralyzed")
	board()
	g = mon("ghoul", Vector2i(6, 5))
	var z := mon("zombie", Vector2i(5, 5))
	z.team = "party"
	PF.fight(eng, g)
	z.cond_immune = []
	z.save_bonus.con = -30
	z.ac = 5
	swing(g, z, "Claws", 15, 2)
	check(not eng.has_cond(z, "paralyzed"), "MM 148: an undead creature isn't paralyzed")

func _shadow() -> void:
	print("== Shadow: Strength Drain (MM 269)")
	board()
	var p := pc("paladin", Vector2i(5, 5))
	var sh := mon("shadow", Vector2i(6, 5))
	PF.fight(eng, sh)
	var str0: int = int(p.scores.str)
	var mod0: int = eng.ability_mod(p, "str")
	var sword: Dictionary = atk(p, "Longsword")
	var hit0: int = int(sword.to_hit)
	var ath0: int = eng.skill_bonus(p, "athletics")
	var dex0: int = eng.ability_mod(p, "dex")
	swing(sh, p, "Strength Drain", 15, 10, 4)
	var mod1: int = Rules.mod(str0 - 4)
	check(p.hp == 200 - 10, "MM 269: the touch deals 2d6 + 2 necrotic (4s: 10)")
	check(eng.ability_mod(p, "str") == mod1, "MM 269: Strength drops by 1d4 (a 4)")
	check(int(atk(p, "Longsword").to_hit) == hit0 + mod1 - mod0, "MM 269: the lower Strength lowers a Strength attack bonus")
	check(str(atk(p, "Longsword").damage[0].dice) != str(sword.damage[0].dice), "MM 269: and its damage bonus")
	check(eng.skill_bonus(p, "athletics") == ath0 + mod1 - mod0, "MM 269: and Athletics")
	check(eng.ability_mod(p, "dex") == dex0, "MM 269: nothing else changes")
	p.save_bonus.str = 0
	PF.d20([], 10)
	check(not eng.saving_throw(p, "str", 10, {}), "MM 269: and Strength saves")
	PF.real_dice()
	swing(sh, p, "Strength Drain", 15, 10, 1)
	check(eng.ability_mod(p, "str") == Rules.mod(str0 - 5), "MM 269: a second touch adds up")
	eng.end_combat()
	eng._finish_short_rest([p.id])
	check(eng.ability_mod(p, "str") == mod0, "MM 269: the Strength comes back after a short rest")
	check(int(atk(p, "Longsword").to_hit) == hit0, "MM 269: and so does the attack bonus")
	board()
	p = pc("paladin", Vector2i(5, 5))
	sh = mon("shadow", Vector2i(6, 5))
	PF.fight(eng, sh)
	p.scores.str = 3
	swing(sh, p, "Strength Drain", 15, 10, 4)
	check(bool(p.death.dead), "MM 269: a creature drained to Strength 0 dies, whatever its hit points")

func _bugbear() -> void:
	print("== Bugbear: Surprise Attack and Brute (MM 33)")
	board()
	var p := pc("paladin", Vector2i(5, 5))
	var b := mon("bugbear", Vector2i(6, 5))
	eng.start_combat()
	PF.give_turn(eng, b)
	swing(b, p, "Morningstar", 15, 10, 3)
	check(p.hp == 200 - 8, "MM 33: Brute: 2d8 + 2 (3s: 8), and no Surprise Attack on a creature that wasn't surprised")
	board()
	p = pc("paladin", Vector2i(5, 5))
	var bystander := pc("rogue", Vector2i(7, 5))
	b = mon("bugbear", Vector2i(6, 5))
	b.init_bonus = 100
	eng.start_combat([p.id])
	PF.give_turn(eng, b)
	swing(b, p, "Morningstar", 15, 10, 3)
	check(p.hp == 200 - 14, "MM 33: a surprised creature takes 2d6 more in the first round (3s: 8 + 6)")
	PF.give_turn(eng, b)
	swing(b, bystander, "Morningstar", 15, 10, 3)
	check(bystander.hp == 200 - 8, "MM 33: not against a creature that wasn't surprised, in the same fight")
	board()
	p = pc("paladin", Vector2i(5, 5))
	b = mon("bugbear", Vector2i(6, 5))
	b.init_bonus = -100
	p.init_bonus = 100
	eng.start_combat([p.id])
	PF.give_turn(eng, b)
	swing(b, p, "Morningstar", 15, 10, 3)
	check(p.hp == 200 - 14, "MM 33: still in the first round after the surprised creature's lost turn")
	board()
	p = pc("paladin", Vector2i(5, 5))
	b = mon("bugbear", Vector2i(6, 5))
	b.init_bonus = 100
	eng.start_combat([p.id])
	eng.s.round = 2
	PF.give_turn(eng, b)
	swing(b, p, "Morningstar", 15, 10, 3)
	check(p.hp == 200 - 8, "MM 33: nothing extra in round 2")
