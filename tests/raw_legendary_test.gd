extends Node
## Combat RAW test plan, chat 12: legendary creatures for levels 5-20 (2014 MM p.11 and the stat blocks). Lair actions on
## initiative count 20 (losing ties), legendary actions at the end of other creatures' turns, Legendary Resistance,
## Magic Resistance, Frightful Presence, Swallow, Innate Spellcasting, turn resistance, shapechangers and the senses
## that find invisible creatures. Uses tests/helpers/party_fixture.gd and fixed dice.
## Run: Godot --headless --path . res://tests/raw_legendary_test.tscn   (exit code 1 on failure)
##
## Known simplifications, not asserted here:
## - A DM running a lair creature picks which lair action it takes; the game aims it (the point, the line, the wall).
## - Lair walls (thorns, ice) have no hit points per section and can't be broken. The wall of thorns also blocks line
##   of effect, and a way through it costs 4 ft of movement for every foot.
## - The blue dragon's lightning runs through the aimed point along one of four directions, wall to wall (up to 120 ft).
## - The red dragon's magma geyser is a 5-ft-radius sphere on the ground; its 20-ft height is ignored.
## - Buried creatures (blue dragon) don't suffocate, and only they can dig themselves out. Only the restrained
##   creature itself can break free of the green dragon's roots.
## - Wing Attack doesn't let the dragon fly afterwards. In the Whirlwind of Sand the mummy lord slips free and draws no
##   opportunity attacks; its immunity to damage during the move isn't modelled.
## - "Aware of it" (Frightful Presence) means: not surprised, and able to see or hear the dragon.
## - A swallowed creature can't act against the swallower from inside, and climbs out of its corpse at once.
## - A giant toad or frog can still bite another creature while it grapples one.
## - Mummy rot's loss of hit point maximum every 24 hours is left to the DM.
## - Only a mimic changes back when Moonbeam's light catches it; a lycanthrope keeps its hybrid statistics, and imps
##   and quasits stay in their true forms (their beast forms are not modelled).
## - The lair actions' numbers are the 2014 Monster Manual's as remembered, not checked against the printed page.

const PF = preload("res://tests/helpers/party_fixture.gd")
const TAIL := "Tail Attack (legendary)"
const WING := "Wing Attack (legendary, 2 actions)"
const DETECT := "Detect (legendary)"
const TEMP_MONSTERS := ["zz_leg_turn_res", "zz_leg_turn_imm"]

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
	_lair_timing()
	_lair_rounds()
	_lair_dm()
	_lair_expiry()
	_red_lair()
	_black_lair()
	_blue_lair()
	_green_lair()
	_white_lair()
	_mummy_lair()
	_legendary_timing()
	_legendary_game()
	_detect()
	_unicorn()
	_mummy_lord_legendary()
	_legendary_resistance()
	_magic_resistance()
	_frightful_presence()
	_dreadful_glare()
	_swallow()
	_innate()
	_turning()
	_shapechangers()
	_see_invisible()
	PF.real_dice()
	for mid in TEMP_MONSTERS:
		Data.monsters.erase(mid)
	print("raw_legendary_test: %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ---------------------------------------------------------------- helpers

func board(w := 32, h := 20) -> void:
	PF.real_dice()
	eng = PF.engine(w, h)
	eng.s.legendary_auto = false   # the DM runs the monsters unless a part says otherwise

func pc(role: String, at: Vector2i, lv := 11, opts := {}) -> Dictionary:
	var c := PF.add_pc(eng, PF.sheet(role, lv, opts), at)
	c.max_hp = 200
	c.hp = 200
	c.ac = 10
	for a in Data.ABILITIES:
		c.save_bonus[a] = 0
	return c

func mon(mid: String, at: Vector2i, team := "enemy") -> Dictionary:
	return PF.add_mon(eng, mid, at, team)

## A legendary creature in its lair.
func lord(mid: String, at: Vector2i) -> Dictionary:
	var d := mon(mid, at)
	d.in_lair = true
	return d

## Two harmless lair actions (1 thunder damage to each foe within 120 ft), for the timing checks.
func quiet_lair(d: Dictionary) -> void:
	d.lair_acts = [
		{"id": "rumble", "name": "Rumble", "kind": "save", "area": {"shape": "emanation", "size": 120}, "foes_only": true,
			"save": "dex", "dc": 30, "damage": [{"dice": "1", "type": "thunder"}]},
		{"id": "groan", "name": "Groan", "kind": "save", "area": {"shape": "emanation", "size": 120}, "foes_only": true,
			"save": "con", "dc": 30, "damage": [{"dice": "1", "type": "thunder"}]}]

## Roll initiative with every d20 at 10 (so initiative = 10 + init_bonus) and every other die 3.
func start(surprised := []) -> void:
	PF.all_dice(3)
	PF.d20([], 10)
	eng.start_combat(surprised)
	PF.real_dice()

## End the current turn (d20s 10, other dice 3).
func step() -> void:
	PF.all_dice(3)
	PF.d20([], 10)
	eng.end_turn()
	PF.real_dice()

## End turns until it is `c`'s turn.
func to_turn(c: Dictionary) -> void:
	var guard := 0
	while eng.s.in_combat and str(eng.current().get("id", "")) != str(c.id) and guard < 12:
		step()
		guard += 1

## How many lair actions the log shows.
func lairs() -> int:
	return PF.log_text(eng).count("Initiative count 20:")

## The DM answers the next questions with `answers`.
func dm(answers: Array) -> void:
	eng.fix_ask = true
	eng.fix_answers = answers
	eng.fix_n = 0
	eng.fix_wait = {}

func no_dm() -> void:
	eng.fix_ask = false
	eng.fix_answers = []
	eng.fix_n = 0
	eng.fix_wait = {}

## The DM has `d` take lair action number `n` (1 = the first in its stat block); the game aims it. d20s `d20v`.
func lair_pick(d: Dictionary, n: int, d20v := 5) -> void:
	dm([n])
	PF.all_dice(3)
	PF.d20([], d20v)
	eng._lair_take(d)
	PF.real_dice()
	no_dm()

func zones_of(d: Dictionary, act := "") -> Array:
	return eng.s.zones.filter(func(z): return str(z.get("lair", "")) == str(d.id) and (act == "" or str(z.get("lair_act", "")) == act))

func eff(t: Dictionary, tag: String) -> Dictionary:
	for e in t.effects:
		if str(e.get("tag", "")) == tag:
			return e
	return {}

func cond_eff(t: Dictionary, cond: String) -> Dictionary:
	for e in t.effects:
		if str(e.get("cond", "")) == cond:
			return e
	return {}

func named(c: Dictionary, name: String) -> Dictionary:
	for x in eng.get_actions(c):
		if str(x.name) == name:
			return x
	return {}

func act_id(c: Dictionary, aid: String) -> Dictionary:
	for x in eng.get_actions(c):
		if str(x.id) == aid:
			return x
	return {}

func usable(c: Dictionary, name: String) -> bool:
	var x := named(c, name)
	return not x.is_empty() and bool(x.enabled)

func why(c: Dictionary, name: String) -> String:
	return str(named(c, name).get("reason", ""))

## `c` takes the action called `name` (every d20 `d20v`, every other die `die`).
func use(c: Dictionary, name: String, params := {}, d20v := 15, die := 3) -> bool:
	var a := named(c, name)
	if a.is_empty():
		print("    (no action called %s)" % name)
		return false
	PF.all_dice(die)
	PF.d20([], d20v)
	var ok: bool = eng.execute(c.id, str(a.id), params)
	PF.real_dice()
	return ok

func atk(c: Dictionary, name: String) -> Dictionary:
	for x in eng.attacks_of(c):
		if str(x.name) == name:
			return x
	return {}

## `c` swings `name` at `t`: the attack d20 is `d`, every other d20 `save`, every other die `die`.
func swing(c: Dictionary, t: Dictionary, name: String, d := 15, save := 2, die := 3) -> Dictionary:
	PF.all_dice(die)
	PF.d20([d], save)
	var r: Dictionary = eng._attack_with(c, t, atk(c, name))
	PF.real_dice()
	return r

func invisible(c: Dictionary) -> void:
	eng.add_effect(c, {"name": "Invisible", "cond": "invisible", "src": c.id, "rounds": 99, "tick_cid": "none"})

func res_max(c: Dictionary, rid: String) -> int:
	return int(c.get("resources", {}).get(rid, {}).get("max", 0))

## d20s: 3 then 18 (advantage takes the 18, a single roll the 3), then 3s.
func adv_dice() -> void:
	PF.all_dice(3)
	PF.d20([3, 18], 3)

# ---------------------------------------------------------------- lair actions: when

func _lair_timing() -> void:
	print("== Lair actions on initiative count 20, losing ties (MM 11)")
	board()
	var d := lord("adult_red_dragon", Vector2i(16, 6))
	quiet_lair(d)
	var a := pc("paladin", Vector2i(6, 7))
	var b := pc("rogue", Vector2i(6, 11))
	d.init_bonus = 20
	a.init_bonus = 10
	b.init_bonus = 2
	PF.clear_log(eng)
	start()
	check(eng.s.order == [d.id, a.id, b.id], "set-up: initiative 30 (the dragon), 20 and 12")
	check(eng.current().id == d.id and lairs() == 0, "MM 11: no lair action before the turn of a creature above 20")
	step()
	check(eng.current().id == a.id and lairs() == 0, "MM 11: lair actions lose initiative ties: the creature at 20 goes first")
	step()
	check(eng.current().id == b.id and lairs() == 1, "MM 11: the lair acts on initiative count 20, before the creature at 12")
	var first := str(d.get("lair_last", {}).get("id", ""))
	step()
	check(int(eng.s.round) == 2 and eng.current().id == d.id and lairs() == 1, "MM 11: one lair action a round (none as the round ends)")
	step()
	step()
	check(eng.current().id == b.id and lairs() == 2, "MM 11: again on count 20 the next round")
	var second := str(d.get("lair_last", {}).get("id", ""))
	check(first != "" and second != "" and second != first, "MM 11: not the same lair action two rounds running (%s, then %s)" % [first, second])

func _lair_rounds() -> void:
	print("== Count 20 when nobody is below 20, at the start, surprised, incapacitated, outside the lair (MM 11)")
	board()
	var d := lord("adult_red_dragon", Vector2i(16, 6))
	quiet_lair(d)
	var a := pc("paladin", Vector2i(6, 7))
	d.init_bonus = 20
	a.init_bonus = 15
	PF.clear_log(eng)
	start()
	step()
	check(eng.current().id == a.id and lairs() == 0, "MM 11: no lair action while every creature so far is above 20 (30, 25)")
	step()
	check(int(eng.s.round) == 2 and eng.current().id == d.id and lairs() == 1, "MM 11: with nobody below 20, the lair acts as the round ends")
	# Everyone below 20: the lair goes first.
	board()
	d = lord("adult_red_dragon", Vector2i(16, 6))
	quiet_lair(d)
	a = pc("paladin", Vector2i(6, 7))
	d.init_bonus = 0
	a.init_bonus = 5
	PF.clear_log(eng)
	start()
	check(eng.current().id == a.id and lairs() == 1, "MM 11: with every initiative below 20, the lair acts before the first turn")
	# Surprised.
	board()
	d = lord("adult_red_dragon", Vector2i(16, 6))
	quiet_lair(d)
	a = pc("paladin", Vector2i(6, 7))
	d.init_bonus = 0
	a.init_bonus = 5
	PF.clear_log(eng)
	start([d.id])
	check(eng.current().id == a.id and lairs() == 0, "MM 11: a surprised creature takes no lair action before its first turn")
	var guard := 0
	while not (int(eng.s.round) == 2 and eng.current().id == a.id) and guard < 6:
		step()
		guard += 1
	check(int(eng.s.round) == 2 and lairs() == 1, "MM 11: after its first turn it does (count 20 in round 2)")
	# Incapacitated.
	board()
	d = lord("adult_red_dragon", Vector2i(16, 6))
	quiet_lair(d)
	a = pc("paladin", Vector2i(6, 7))
	d.init_bonus = 20
	a.init_bonus = 5
	eng.add_effect(d, {"name": "Stunned", "cond": "stunned", "src": a.id, "rounds": 99, "tick_cid": "none"})
	PF.clear_log(eng)
	start()
	to_turn(a)
	check(eng.current().id == a.id and lairs() == 0, "MM 11: no lair action while it is incapacitated (stunned)")
	# Outside its lair.
	board()
	d = mon("adult_red_dragon", Vector2i(16, 6))
	quiet_lair(d)
	a = pc("paladin", Vector2i(6, 7))
	d.init_bonus = 20
	a.init_bonus = 5
	PF.clear_log(eng)
	start()
	step()
	check(eng.current().id == a.id and lairs() == 0, "MM 11: lair actions only in its lair (the DM's switch is off)")
	d.in_lair = true
	step()
	step()
	check(eng.current().id == a.id and lairs() == 1, "MM 11: on the next count 20 after the DM switches it on")

func _lair_dm() -> void:
	print("== The DM picks the lair action, the game aims it (MM 11)")
	board()
	var d := lord("adult_red_dragon", Vector2i(16, 6))
	var a := pc("cleric", Vector2i(8, 7))
	PF.clear_log(eng)
	dm([])
	eng._lair_take(d)
	var opts: Array = eng.fix_wait.get("options", [])
	check(str(eng.fix_wait.get("key", "")) == "lair_action" and opts.size() == 3 and lairs() == 0,
		"MM 11: a DM running the dragon is asked which lair action it takes; nothing happens before the answer")
	check(opts.size() == 3 and str(opts[0][0]).begins_with("Magma Geyser") and str(opts[1][0]).begins_with("Tremor")
		and str(opts[2][0]).begins_with("Volcanic Gases"), "MM 97: the choices are the red dragon's three lair actions")
	no_dm()
	lair_pick(d, 2, 5)
	check(lairs() == 1 and str(d.get("lair_last", {}).get("id", "")) == "tremor" and eng.has_cond(a, "prone"),
		"MM 97: the DM's pick happens: Tremor, DC 15 DEX (5 fails) or prone")
	dm([0])
	eng._lair_take(d)
	no_dm()
	check(lairs() == 1, "MM 11: the DM may let count 20 pass")
	eng.s.legendary_auto = true
	dm([])
	PF.all_dice(3)
	PF.d20([], 5)
	eng._lair_take(d)
	PF.real_dice()
	check(eng.fix_wait.is_empty() and lairs() == 2, "a dragon the game plays picks its lair action itself, unasked")
	no_dm()
	eng.s.legendary_auto = false
	eng.s.round = 5
	d.lair_last = {"id": "magma", "round": 4}
	dm([])
	eng._lair_take(d)
	var vals: Array = eng.fix_wait.get("options", []).map(func(o): return int(o[1]))
	no_dm()
	check(vals == [2, 3], "MM 11: last round's lair action (Magma Geyser) isn't offered this round")

func _lair_expiry() -> void:
	print("== How long lair effects last (MM 87, 97, 100)")
	board()
	var d := lord("adult_red_dragon", Vector2i(16, 6))
	var a := pc("cleric", Vector2i(8, 7))
	d.init_bonus = 20
	a.init_bonus = 5
	start()
	lair_pick(d, 3, 15)
	eng.s.lair_round = 1
	check(zones_of(d, "gases").size() == 1 and eng.in_zone_flag(a, "light_obscure"), "MM 97: Volcanic Gases: a 20-ft-radius cloud, lightly obscured")
	to_turn(a)
	check(eng.has_cond(a, "poisoned") and eng.is_incapacitated(a), "MM 97: starting its turn in the gases: DC 13 CON (10 fails) or poisoned, and incapacitated while poisoned so")
	step()
	check(not eng.has_cond(a, "poisoned"), "MM 97: ... until the end of its turn")
	dm([0])
	to_turn(d)
	step()
	no_dm()
	check(eng.current().id == a.id and zones_of(d, "gases").is_empty(), "MM 97: the gases last until initiative count 20 on the next round")
	# Until it uses that lair action again (darkness), and until it dies.
	board()
	var b := lord("adult_black_dragon", Vector2i(16, 6))
	a = pc("paladin", Vector2i(8, 7))
	eng.s.round = 1
	lair_pick(b, 3, 15)
	var dark1: Array = zones_of(b, "darkness")
	eng.s.round = 2
	PF.clear_log(eng)
	lair_pick(b, 3, 15)
	check(lairs() == 0 and zones_of(b, "darkness").size() == 1, "MM 87: the darkness can't be used again the next round")
	lair_pick(b, 2, 15)
	check(zones_of(b, "darkness").size() == 1 and zones_of(b, "insects").size() == 1, "MM 87: the darkness stays while the dragon uses another lair action")
	eng.s.round = 3
	lair_pick(b, 3, 15)
	var dark3: Array = zones_of(b, "darkness")
	check(dark1.size() == 1 and dark3.size() == 1 and str(dark3[0].zid) != str(dark1[0].zid), "MM 87: ... and ends when the dragon uses that lair action again")
	eng.apply_damage(b, [{"amount": 9999, "type": "force"}], a)
	check(zones_of(b).is_empty(), "MM 87: what its lair actions made is gone when the dragon dies")
	# Until it uses another lair action (freezing fog).
	board()
	var w := lord("adult_white_dragon", Vector2i(16, 6))
	a = pc("paladin", Vector2i(8, 7))
	eng.s.round = 1
	lair_pick(w, 1, 15)
	check(zones_of(w, "fog").size() == 1, "MM 100: freezing fog fills a 20-ft-radius sphere")
	eng.s.round = 2
	lair_pick(w, 2, 15)
	check(zones_of(w, "fog").is_empty(), "MM 100: the fog lasts until the dragon uses another lair action")

# ---------------------------------------------------------------- lair actions: each dragon

func _red_lair() -> void:
	print("== Red dragon's lair: magma geyser, tremor (MM 97)")
	board()
	var d := lord("adult_red_dragon", Vector2i(16, 6))
	var a := pc("cleric", Vector2i(8, 7))
	lair_pick(d, 1, 5)
	check(a.hp == 200 - 18, "MM 97: Magma Geyser: DC 15 DEX, 6d6 fire on a failure (3s: 18)")
	board()
	d = lord("adult_red_dragon", Vector2i(16, 6))
	a = pc("cleric", Vector2i(8, 7))
	lair_pick(d, 1, 15)
	check(a.hp == 200 - 9, "MM 97: ... half on a success (9)")
	board()
	d = lord("adult_red_dragon", Vector2i(16, 6))
	a = pc("cleric", Vector2i(8, 7))
	var f := pc("rogue", Vector2i(8, 11))
	f.alt = 10
	var g := mon("goblin", Vector2i(12, 12))
	lair_pick(d, 2, 5)
	check(eng.has_cond(a, "prone") and not eng.has_cond(f, "prone"), "MM 97: Tremor: creatures on the ground within 60 ft, DC 15 DEX or prone; a creature in the air is untouched")
	check(eng.has_cond(g, "prone") and not eng.has_cond(d, "prone"), "MM 97: ... its allies too (each creature other than the dragon)")

func _black_lair() -> void:
	print("== Black dragon's lair: grasping tide, swarming insects, darkness (MM 87)")
	board()
	var d := lord("adult_black_dragon", Vector2i(20, 4))
	for x in range(8, 11):
		for y in range(10, 13):
			eng.set_cell(Vector2i(x, y), EngineBase.WATER)
	var a := pc("cleric", Vector2i(13, 11))
	var far := pc("rogue", Vector2i(2, 2))
	lair_pick(d, 1, 5)
	check(eng.cell(a.pos) == EngineBase.WATER and eng.has_cond(a, "prone"), "MM 87: grasping tide: within 20 ft of a pool, DC 15 STR or pulled up to 20 ft into the water and knocked prone")
	check(far.pos == Vector2i(2, 2) and not eng.has_cond(far, "prone"), "MM 87: ... not a creature farther from the water")
	board()
	d = lord("adult_black_dragon", Vector2i(20, 4))
	a = pc("cleric", Vector2i(10, 8))
	d.init_bonus = 20
	a.init_bonus = 5
	start()
	lair_pick(d, 2, 5)
	eng.s.lair_round = 1
	check(a.hp == 200 - 9 and eng.in_zone_flag(a, "light_obscure"), "MM 87: swarming insects: DC 15 CON or 3d6 piercing (9) as the cloud appears; lightly obscured")
	to_turn(a)
	step()
	check(a.hp == 200 - 18, "MM 87: a creature ending its turn in the cloud takes 3d6 piercing (9 more)")
	board()
	d = lord("adult_black_dragon", Vector2i(16, 6))
	a = pc("cleric", Vector2i(10, 7))
	var r := pc("rogue", Vector2i(2, 7))
	lair_pick(d, 3, 15)
	check(eng.in_zone_flag(a, "obscure") and not eng.can_see(r, a), "MM 87: magical darkness, a 15-ft-radius sphere: a creature outside can't see in, darkvision or not")
	check(eng.can_see(d, a), "MM 88: the dragon's blindsight (60 ft) still finds a creature in it")

func _blue_lair() -> void:
	print("== Blue dragon's lair: collapse, sand, lightning (MM 90)")
	board()
	var d := lord("adult_blue_dragon", Vector2i(20, 4))
	var a := pc("cleric", Vector2i(8, 8))
	d.init_bonus = 20
	a.init_bonus = 5
	start()
	lair_pick(d, 1, 5)
	eng.s.lair_round = 1
	check(a.hp == 200 - 9 and eng.has_cond(a, "prone") and eng.has_cond(a, "restrained") and not eff(a, "buried").is_empty(),
		"MM 90: the ceiling collapses on one creature: DC 15 DEX or 3d6 bludgeoning (9), prone and buried (restrained)")
	to_turn(a)
	check(usable(a, "Break Free"), "MM 90: a buried creature can take an action to dig itself out")
	use(a, "Break Free", {}, 15)
	check(eff(a, "buried").is_empty() and eng.has_cond(a, "prone"), "MM 90: a DC 10 Strength check ends the buried state (still prone)")
	board()
	d = lord("adult_blue_dragon", Vector2i(20, 4))
	a = pc("cleric", Vector2i(8, 8))
	lair_pick(d, 1, 15)
	check(a.hp == 200 and not eng.has_cond(a, "prone"), "MM 90: ... nothing on a success")
	board()
	d = lord("adult_blue_dragon", Vector2i(20, 4))
	a = pc("cleric", Vector2i(8, 8))
	d.init_bonus = 20
	a.init_bonus = 5
	start()
	lair_pick(d, 2, 5)
	eng.s.lair_round = 1
	var bl := cond_eff(a, "blinded")
	check(not bl.is_empty() and int(bl.get("rounds", 0)) == 10 and str(bl.get("save_ends", {}).get("ability", "")) == "con",
		"MM 90: a cloud of sand: DC 15 CON or blinded for 1 minute, saving again at the end of each of its turns")
	to_turn(a)
	PF.all_dice(3)
	PF.d20([], 18)
	eng.end_turn()
	PF.real_dice()
	check(not eng.has_cond(a, "blinded"), "MM 90: ... which ends it on a success")
	board()
	d = lord("adult_blue_dragon", Vector2i(20, 2))
	eng.set_cell(Vector2i(3, 9), EngineBase.WALL)
	eng.set_cell(Vector2i(17, 9), EngineBase.WALL)
	a = pc("cleric", Vector2i(8, 9))
	var b := pc("rogue", Vector2i(12, 9))
	lair_pick(d, 3, 5)
	check(a.hp == 200 - 9 and b.hp == 200 - 9, "MM 90: lightning arcs in a 5-ft line between two walls: DC 15 DEX or 3d6 lightning (9), everyone in the line")
	board()
	d = lord("adult_blue_dragon", Vector2i(20, 2))
	eng.set_cell(Vector2i(3, 9), EngineBase.WALL)
	eng.set_cell(Vector2i(17, 9), EngineBase.WALL)
	a = pc("cleric", Vector2i(8, 9))
	lair_pick(d, 3, 15)
	check(a.hp == 200, "MM 90: ... no damage on a success")

func _green_lair() -> void:
	print("== Green dragon's lair: roots and vines, wall of thorns, charming fog (MM 93)")
	board()
	var d := lord("adult_green_dragon", Vector2i(20, 4))
	var a := pc("cleric", Vector2i(8, 8))
	eng.s.round = 1
	lair_pick(d, 1, 5)
	check(eng.has_cond(a, "restrained") and eng.in_zone_flag(a, "difficult"), "MM 93: roots and vines: difficult terrain in a 20-ft radius, DC 15 STR or restrained")
	check(int(eng.escape_effect(a).get("escape_dc", 0)) == 15, "MM 93: an action and a DC 15 Strength check free it")
	eng.s.round = 3
	lair_pick(d, 1, 18)
	check(not eng.has_cond(a, "restrained") and zones_of(d, "roots").size() == 1, "MM 93: the old roots wilt when the dragon uses this lair action again")
	eng.s.round = 5
	lair_pick(d, 1, 5)
	eng.apply_damage(d, [{"amount": 9999, "type": "force"}], a)
	check(not eng.has_cond(a, "restrained") and zones_of(d).is_empty(), "MM 93: ... or when the dragon dies")
	board()
	d = lord("adult_green_dragon", Vector2i(20, 2))
	a = pc("cleric", Vector2i(8, 8))
	lair_pick(d, 2, 5)
	var wall: Array = zones_of(d, "thorns")
	var cells: Array = wall[0].cells if not wall.is_empty() else []
	check(a.hp == 200 - 12 and not cells.is_empty() and not a.pos in cells, "MM 93: a wall of thorns appears: DC 15 DEX or 4d8 piercing (12) and pushed out of its space")
	check(not cells.is_empty() and eng.blocks_sight(cells[0]), "MM 93: ... it blocks line of sight")
	check(not wall.is_empty() and int(wall[0].data.get("move_cost", 0)) == 4, "MM 93: 4 ft of movement for every 1 ft through it")
	board()
	d = lord("adult_green_dragon", Vector2i(20, 2))
	a = pc("cleric", Vector2i(8, 8))
	d.init_bonus = 20
	a.init_bonus = 5
	start()
	lair_pick(d, 3, 5)
	eng.s.lair_round = 1
	check(eng.has_cond(a, "charmed"), "MM 93: magical fog around one creature: DC 15 WIS or charmed by the dragon")
	step()
	check(eng.has_cond(a, "charmed"), "MM 93: still charmed through the rest of the round")
	dm([0])
	to_turn(d)
	step()
	no_dm()
	check(eng.current().id == a.id and not eng.has_cond(a, "charmed"), "MM 93: ... until initiative count 20 on the next round")
	board()
	d = lord("adult_green_dragon", Vector2i(20, 2))
	var q := mon("quasit", Vector2i(8, 8), "party")
	dm([3])
	adv_dice()
	eng._lair_take(d)
	PF.real_dice()
	no_dm()
	check(not eng.has_cond(q, "charmed"), "MM 63: Magic Resistance: advantage on the save against the magical fog (3 and 18)")

func _white_lair() -> void:
	print("== White dragon's lair: freezing fog, ice shards, wall of ice (MM 100)")
	board()
	var d := lord("adult_white_dragon", Vector2i(20, 2))
	var a := pc("cleric", Vector2i(8, 8))
	lair_pick(d, 1, 5)
	check(a.hp == 200 - 9 and eng.in_zone_flag(a, "obscure"), "MM 100: freezing fog, heavily obscured: DC 10 CON or 3d6 cold (9)")
	board()
	d = lord("adult_white_dragon", Vector2i(20, 2))
	a = pc("cleric", Vector2i(8, 8))
	lair_pick(d, 1, 15)
	check(a.hp == 200 - 4, "MM 100: ... half on a success (4)")
	board()
	d = lord("adult_white_dragon", Vector2i(16, 4))
	a = pc("cleric", Vector2i(15, 5))
	var b := pc("rogue", Vector2i(6, 10))
	var c := pc("wizard", Vector2i(8, 12))
	a.hp = 150
	b.hp = 160
	c.hp = 170
	dm([2])
	PF.all_dice(3)
	PF.d20([15, 1], 15)
	eng._lair_take(d)
	PF.real_dice()
	no_dm()
	check(a.hp == 150 - 9, "MM 100: ice shards fall from above: a ranged attack (+7) with no disadvantage for the creature beside the dragon (15 hits: 3d6 = 9)")
	check(b.hp == 160 and c.hp == 170 - 9, "MM 100: one attack against each of up to three creatures (a natural 1 misses the second)")
	board()
	d = lord("adult_white_dragon", Vector2i(20, 2))
	a = pc("cleric", Vector2i(8, 8))
	lair_pick(d, 3, 5)
	var iw: Array = zones_of(d, "icewall")
	var cells: Array = iw[0].cells if not iw.is_empty() else []
	check(not cells.is_empty() and cells.size() <= 6 and not a.pos in cells, "MM 100: a wall of ice up to 30 ft long; a creature in its space is pushed out")
	check(not cells.is_empty() and eng.blocks_move(cells[0]) and eng.blocks_sight(cells[0]), "MM 100: the opaque wall blocks movement and sight")
	eng.apply_damage(d, [{"amount": 9999, "type": "force"}], a)
	check(not cells.is_empty() and not eng.blocks_move(cells[0]), "MM 100: the wall disappears when the dragon dies")

func _mummy_lair() -> void:
	print("== Mummy lord's lair (MM 229)")
	board()
	var ml := lord("mummy_lord", Vector2i(16, 6))
	mon("mummy", Vector2i(14, 8))
	var cl := pc("cleric", Vector2i(8, 7))
	var r := pc("rogue", Vector2i(10, 12))
	r.hidden = true
	r.hide_total = 30
	lair_pick(ml, 1, 10)
	check(not r.get("hidden", false), "MM 229: each undead in the lair knows where the living within 120 ft are: a hidden creature is found")
	r.hidden = true
	r.hide_total = 30
	eng.check_hiders()
	check(not r.get("hidden", false), "MM 229: ... and it can't hide from them again until count 20 next round")
	# Unholy Defiance.
	board()
	var mu := mon("mummy", Vector2i(12, 6))
	cl = pc("cleric", Vector2i(8, 6))
	adv_dice()
	eng._turn_creatures(cl, ["undead"], 15, -1.0)
	PF.real_dice()
	check(not eff(mu, "turned").is_empty(), "PHB 59: set-up: a mummy (WIS +2) rolling 3 against DC 15 is turned")
	board()
	ml = lord("mummy_lord", Vector2i(20, 6))
	mu = mon("mummy", Vector2i(12, 6))
	cl = pc("cleric", Vector2i(8, 6))
	lair_pick(ml, 2, 10)
	adv_dice()
	eng._turn_creatures(cl, ["undead"], 15, -1.0)
	PF.real_dice()
	check(eff(mu, "turned").is_empty(), "MM 229: the lair's undead have advantage on saves against turning (3 and 18)")
	# Wracking pain for spellcasters.
	board()
	ml = lord("mummy_lord", Vector2i(16, 6))
	cl = pc("cleric", Vector2i(8, 7))
	ml.init_bonus = 20
	cl.init_bonus = 5
	start()
	lair_pick(ml, 3, 10)
	eng.s.lair_round = 1
	to_turn(cl)
	var hp0: int = int(ml.hp)
	var s1: int = eng.slots_free(cl, 1)
	PF.all_dice(3)
	PF.d20([], 5)
	eng.execute(cl.id, "sp:guiding_bolt", {"targets": [ml.id], "slot": 1})
	PF.real_dice()
	check(cl.hp == 200 - 3 and int(ml.hp) == hp0 and eng.slots_free(cl, 1) == s1 - 1,
		"MM 229: casting a spell of 4th level or lower in the lair: DC 16 CON (5 fails), 1d6 necrotic per spell level (3), and the spell is wasted")
	cl.turn.action = 1
	PF.all_dice(3)
	PF.d20([], 15)
	eng.execute(cl.id, "sp:guiding_bolt", {"targets": [ml.id], "slot": 5})
	PF.real_dice()
	check(cl.hp == 200 - 3 and int(ml.hp) < hp0, "MM 229: a spell of 5th level is untouched (Guiding Bolt with a 5th-level slot)")
	cl.turn.action = 1
	var hp1: int = int(ml.hp)
	PF.all_dice(3)
	PF.d20([], 5)
	eng.execute(cl.id, "sp:sacred_flame", {"targets": [ml.id]})
	PF.real_dice()
	check(cl.hp == 200 - 3 and int(ml.hp) == hp1, "MM 229 (rules call): a cantrip has no level: on a failed save it is wasted, with no damage")

# ---------------------------------------------------------------- legendary actions

func _legendary_timing() -> void:
	print("== Legendary actions: at the end of another creature's turn, one at a time (MM 11)")
	board()
	var d := mon("adult_red_dragon", Vector2i(10, 6))
	var p := pc("cleric", Vector2i(9, 7))
	var q := pc("rogue", Vector2i(3, 7))
	d.init_bonus = 20
	p.init_bonus = 10
	q.init_bonus = 2
	start()
	check(not usable(d, TAIL) and "other creatures" in why(d, TAIL), "MM 11: not on its own turn")
	step()
	check(not usable(d, TAIL) and "own turn" in why(d, TAIL), "MM 11: not at the end of its own turn")
	p.turn.moved = 5
	check(usable(d, TAIL), "MM 11: declared during another creature's turn...")
	check(use(d, TAIL, {"targets": [p.id]}) and p.hp == 200 and int(d.legendary.left) == 3 and eng.s.get("leg_queue", []).size() == 1,
		"MM 11: ... it waits for that turn to end")
	check(not usable(d, DETECT) and "One legendary action" in why(d, DETECT), "MM 11: one legendary action option at a time")
	step()
	check(p.hp == 200 - 14 and int(d.legendary.left) == 2, "MM 98: as the turn ends, Tail Attack (+14, 2d8 + 8 bludgeoning; 3s: 14)")
	check(not usable(d, TAIL) and "One legendary action" in why(d, TAIL), "MM 11: that turn's end is spent: none more before the next creature acts")
	step()
	check(int(eng.s.round) == 2 and int(d.legendary.left) == 3, "MM 11: it regains spent legendary actions at the start of its turn")
	step()
	step()
	check(usable(d, TAIL) and use(d, TAIL, {"targets": [p.id]}) and p.hp == 200 - 28 and int(d.legendary.left) == 2,
		"MM 11: right after another creature's turn ends (before the next one acts), it happens at once")
	q.turn.moved = 5
	check(use(d, WING) and int(d.legendary.left) == 2, "MM 11: during the next creature's turn, Wing Attack waits for its end")
	PF.clear_log(eng)
	step()
	check(p.hp == 200 - 42 and eng.has_cond(p, "prone") and q.hp == 200 and "takes a legendary action: Wing Attack" in PF.log_text(eng),
		"MM 98: Wing Attack (2 actions): within 10 ft, DC 22 DEX or 2d6 + 8 bludgeoning (14) and prone; the rogue 35 ft away is untouched")
	# Surprised, incapacitated, before any turn has ended.
	board()
	d = mon("adult_red_dragon", Vector2i(10, 6))
	p = pc("cleric", Vector2i(9, 7))
	q = pc("rogue", Vector2i(3, 7))
	d.init_bonus = 0
	p.init_bonus = 10
	q.init_bonus = 5
	start()
	check(not usable(d, TAIL) and "no turn has ended" in why(d, TAIL), "MM 11: not before any turn has ended")
	board()
	d = mon("adult_red_dragon", Vector2i(10, 6))
	p = pc("cleric", Vector2i(9, 7))
	q = pc("rogue", Vector2i(3, 7))
	d.init_bonus = 0
	p.init_bonus = 10
	q.init_bonus = 5
	start([d.id])
	step()
	check(not usable(d, TAIL) and "Surprised" in why(d, TAIL), "MM 11: a surprised creature takes none until after its first turn")
	board()
	d = mon("adult_red_dragon", Vector2i(10, 6))
	p = pc("cleric", Vector2i(9, 7))
	q = pc("rogue", Vector2i(3, 7))
	d.init_bonus = 20
	p.init_bonus = 10
	q.init_bonus = 5
	start()
	eng.add_effect(d, {"name": "Stunned", "cond": "stunned", "src": p.id, "rounds": 99, "tick_cid": "none"})
	to_turn(q)
	check(not usable(d, TAIL) and "Incapacitated" in why(d, TAIL), "MM 11: none while it is incapacitated")

func _legendary_game() -> void:
	print("== Legendary actions of a dragon the game plays (MM 11)")
	board()
	eng.s.legendary_auto = true
	var d := mon("adult_red_dragon", Vector2i(10, 6))
	var p := pc("cleric", Vector2i(9, 7))
	var q := pc("rogue", Vector2i(3, 12))
	d.init_bonus = 20
	p.init_bonus = 10
	q.init_bonus = 2
	start()
	step()
	check(int(d.legendary.left) == 3, "MM 11: none at the end of its own turn")
	step()
	check(int(d.legendary.left) == 1 and eng.has_cond(p, "prone") and p.hp == 200 - 14,
		"MM 98: at the end of the cleric's turn it uses Wing Attack (2 actions): DC 22 DEX or 14 bludgeoning and prone")
	step()
	check(int(d.legendary.left) == 3 and p.hp == 200 - 28, "MM 98: at the end of the next turn, its last action on a Tail Attack (14); all three back on its turn")

func _detect() -> void:
	print("== Detect: a Wisdom (Perception) check against a hiding creature (MM 98, PHB 177)")
	board()
	var d := mon("adult_red_dragon", Vector2i(10, 6))
	var r := pc("rogue", Vector2i(3, 12))
	var p := pc("cleric", Vector2i(3, 2))
	r.hidden = true
	r.hide_total = 20
	PF.d20([7], 7)
	eng._legendary_detect(d)
	PF.real_dice()
	check(r.get("hidden", false), "PHB 174: a tie (Perception +13 and 7 = 20 against Stealth 20) leaves it hidden")
	d.init_bonus = 20
	p.init_bonus = 10
	r.init_bonus = 2
	start()
	to_turn(r)
	check(use(d, DETECT, {}, 8) and not r.get("hidden", false), "MM 98: Detect (legendary): Perception 21 against Stealth 20 finds the rogue")

func _unicorn() -> void:
	print("== Unicorn: Shimmering Shield and Heal Self (MM 294)")
	board()
	var u := mon("unicorn", Vector2i(10, 6))
	var g := mon("goblin", Vector2i(12, 6))
	var p := pc("cleric", Vector2i(13, 6))
	var q := pc("rogue", Vector2i(3, 12))
	u.init_bonus = 20
	p.init_bonus = 10
	q.init_bonus = 2
	g.init_bonus = -20
	start()
	to_turn(q)
	var ac0: int = eng.eff_ac(g)
	check(use(u, "Shimmering Shield (legendary, 2 actions)", {"targets": [g.id]}) and eng.eff_ac(g) == ac0 + 2,
		"MM 294: Shimmering Shield: a creature it can see within 60 ft gets +2 AC")
	to_turn(u)
	check(eng.eff_ac(g) == ac0 + 2, "MM 294: ... through the unicorn's next turn")
	step()
	check(eng.eff_ac(g) == ac0, "MM 294: ... and no longer once that turn ends")
	u.hp = 30
	to_turn(q)
	check(use(u, "Heal Self (legendary, 3 actions)") and int(u.hp) == 38, "MM 294: Heal Self (3 actions): 2d8 + 2 hit points (3s: 8)")

func _mummy_lord_legendary() -> void:
	print("== Mummy lord's legendary actions (MM 229)")
	board()
	var ml := mon("mummy_lord", Vector2i(10, 6))
	var mu := mon("mummy", Vector2i(10, 7))
	var p := pc("cleric", Vector2i(11, 6))
	var q := pc("rogue", Vector2i(16, 6))
	ml.init_bonus = 20
	p.init_bonus = 10
	q.init_bonus = 2
	mu.init_bonus = -20
	start()
	to_turn(q)
	check(use(ml, "Blinding Dust (legendary)", {}, 5) and eng.has_cond(p, "blinded") and not eng.has_cond(q, "blinded"),
		"MM 229: Blinding Dust: each creature within 5 ft, DC 16 CON (5 fails) or blinded")
	q.turn.moved = 5
	check(use(ml, "Blasphemous Word (legendary, 2 actions)"), "MM 229: Blasphemous Word (2 actions), declared during the rogue's turn")
	step()
	check(eng.has_cond(p, "stunned") and not eng.has_cond(mu, "stunned") and int(ml.legendary.left) == 0,
		"MM 229: each non-undead creature within 10 ft that hears it: DC 16 CON (10 fails) or stunned; the mummy is spared")
	to_turn(ml)
	check(eng.has_cond(p, "stunned") and eng.has_cond(p, "blinded"), "MM 229: both last into the mummy lord's next turn")
	step()
	check(eng.current().id == p.id and not eng.has_cond(p, "stunned") and eng.has_cond(p, "blinded"),
		"MM 229: stunned until the end of the mummy lord's next turn")
	step()
	check(not eng.has_cond(p, "blinded"), "MM 229: blinded until the end of the creature's own next turn")
	var hp0: int = int(p.hp)
	p.hp = 150
	check(use(ml, "Channel Negative Energy (legendary, 2 actions)") and eng.heal_creature(p, 10, p) == 0 and int(p.hp) == 150,
		"MM 229: Channel Negative Energy: creatures within 60 ft can't regain hit points")
	to_turn(ml)
	step()
	check(eng.heal_creature(p, 10, p) == 10, "MM 229: ... until the end of the mummy lord's next turn")
	p.hp = hp0
	board()
	ml = mon("mummy_lord", Vector2i(10, 6))
	p = pc("cleric", Vector2i(11, 6))
	q = pc("rogue", Vector2i(3, 14))
	ml.init_bonus = 20
	p.init_bonus = 10
	q.init_bonus = 2
	start()
	to_turn(q)
	eng.add_effect(ml, {"name": "Grappled", "cond": "grappled", "src": p.id, "rounds": 999, "tick_cid": "none", "escape_dc": 15})
	check(use(ml, "Whirlwind of Sand (legendary, 2 actions)", {"cell": Vector2i(10, 15)}) and ml.pos == Vector2i(10, 15)
		and not eng.has_cond(ml, "grappled") and bool(p.turn.reaction),
		"MM 229: Whirlwind of Sand: it moves 60 ft as a whirlwind, slipping the grapple, with no opportunity attack")

func _legendary_resistance() -> void:
	print("== Legendary Resistance (3/Day) (MM 98)")
	board()
	var d := mon("adult_red_dragon", Vector2i(10, 6))
	var p := pc("cleric", Vector2i(4, 6))
	check(int(d.get("legendary_res", 0)) == 3, "MM 98: an adult red dragon has three Legendary Resistances")
	var oks: Array = []
	for i in 4:
		PF.d20([], 1)
		oks.append(eng.saving_throw(d, "wis", 30, p, {"spell": true}))
	PF.real_dice()
	check(oks == [true, true, true, false] and int(d.legendary_res) == 0, "MM 98: three failed saves become successes; the fourth stands")
	eng.long_rest()
	check(int(d.legendary_res) == 3, "MM 98: all three come back after a long rest (3/Day)")
	eng.add_effect(d, {"name": "Paralyzed", "cond": "paralyzed", "src": p.id, "rounds": 99, "tick_cid": "none"})
	check(eng.saving_throw(d, "dex", 15, p, {"spell": true}) and int(d.legendary_res) == 2, "MM 98: even a save failed outright (paralyzed, DEX) can become a success")
	dm([])
	PF.d20([], 1)
	check(not eng.saving_throw(d, "wis", 30, p, {"spell": true}) and str(eng.fix_wait.get("key", "")) == "legendary_resistance" and int(d.legendary_res) == 2,
		"a DM running the dragon is asked before one is spent (paralyzed or not)")
	dm([1])
	PF.d20([], 1)
	check(eng.saving_throw(d, "wis", 30, p, {"spell": true}) and int(d.legendary_res) == 1, "... yes: the failure becomes a success")
	dm([0])
	PF.d20([], 1)
	check(not eng.saving_throw(d, "wis", 30, p, {"spell": true}) and int(d.legendary_res) == 1, "... no: the save fails and it keeps the use")
	PF.real_dice()
	no_dm()
	var ml := mon("mummy_lord", Vector2i(16, 10))
	check(int(ml.get("legendary_res", 0)) == 0 and ml.get("legendary_acts", []).size() == 5, "MM 229: a mummy lord has five legendary actions but no Legendary Resistance")
	check(CombatantFactory.known_trait_tag("Legendary Resistance (2/Day)") == ["legendary_resistance", 2],
		"a custom monster's trait named Legendary Resistance (2/Day) gives two")

# ---------------------------------------------------------------- other monster traits

func _magic_resistance() -> void:
	print("== Magic Resistance: advantage against spells and other magical effects only (MM 63)")
	board()
	var q := mon("quasit", Vector2i(8, 8), "party")
	var cl := pc("cleric", Vector2i(4, 8))
	var d := mon("adult_black_dragon", Vector2i(14, 6))
	adv_dice()
	var ok1: bool = eng.saving_throw(q, "dex", 15, cl, {"spell": true})
	adv_dice()
	var ok2: bool = eng.saving_throw(q, "dex", 15, d, {})
	PF.real_dice()
	check(ok1, "MM 63: advantage on a save against a spell (3 and 18 + 3 against DC 15)")
	check(not ok2, "MM 63: none against a dragon's breath or other effect that isn't magical (3 + 3)")
	q.max_hp = 500
	q.hp = 500
	adv_dice()
	eng._monster_save_action(d, named(d, "Acid Breath"), [q], q.pos)
	PF.real_dice()
	check(int(q.hp) == 500 - 36, "MM 88: the black dragon's Acid Breath isn't magic: the quasit fails (3) and takes 12d8 acid (36)")
	board()
	var b := lord("adult_blue_dragon", Vector2i(20, 2))
	q = mon("quasit", Vector2i(8, 8), "party")
	dm([2])
	adv_dice()
	eng._lair_take(b)
	PF.real_dice()
	no_dm()
	check(eng.has_cond(q, "blinded"), "MM 90: the blue dragon's swirling sand isn't magical: no advantage (3 fails)")
	check(CombatantFactory.known_trait_tag("Magic Resistance") == ["magic_resistance", true], "a custom monster's trait named Magic Resistance works")

func _frightful_presence() -> void:
	print("== Frightful Presence (MM 98)")
	board()
	var d := mon("adult_red_dragon", Vector2i(14, 6))
	var a := pc("cleric", Vector2i(13, 7))
	var r := pc("rogue", Vector2i(4, 12))
	var g := mon("goblin", Vector2i(12, 12))
	d.init_bonus = 20
	start()
	check(use(d, "Multiattack", {"targets": [a.id]}, 15) and eng.has_cond(a, "frightened") and eng.has_cond(r, "frightened"),
		"MM 98: Multiattack opens with Frightful Presence: within 120 ft, DC 19 WIS (15 fails) or frightened")
	check(a.hp == 200 - 48, "MM 98: ... then bite (2d10 + 8 piercing + 2d6 fire: 20) and two claws (2d6 + 8: 14 each)")
	check(not eng.has_cond(g, "frightened"), "MM 98: only creatures of its choice (not its goblin ally)")
	to_turn(r)
	PF.all_dice(3)
	PF.d20([], 19)
	eng.end_turn()
	PF.real_dice()
	check(not eng.has_cond(r, "frightened"), "MM 98: a new save at the end of each of its turns ends it on a success (19)")
	to_turn(d)
	PF.all_dice(3)
	PF.d20([], 1)
	eng._monster_save_action(d, named(d, "Frightful Presence"), [], d.pos)
	PF.real_dice()
	check(not eng.has_cond(r, "frightened"), "MM 98: ... and it is then immune to this dragon's Frightful Presence for 24 hours")
	board()
	d = mon("adult_red_dragon", Vector2i(14, 6))
	r = pc("rogue", Vector2i(4, 12))
	var c := pc("wizard", Vector2i(4, 2))
	eng.add_effect(c, {"name": "Blinded", "cond": "blinded", "src": c.id, "rounds": 99, "tick_cid": "none"})
	eng.add_effect(c, {"name": "Deafened", "cond": "deafened", "src": c.id, "rounds": 99, "tick_cid": "none"})
	d.init_bonus = 20
	start([r.id])
	PF.all_dice(3)
	PF.d20([], 1)
	eng._monster_save_action(d, named(d, "Frightful Presence"), [], d.pos)
	PF.real_dice()
	check(not eng.has_cond(r, "frightened") and not eng.has_cond(c, "frightened"),
		"MM 98: only creatures aware of the dragon: not one surprised, nor one that can neither see nor hear it")
	board()
	d = mon("adult_red_dragon", Vector2i(14, 6))
	var q := mon("quasit", Vector2i(6, 8), "party")
	d.init_bonus = 20
	q.init_bonus = 10
	start()
	PF.all_dice(3)
	PF.d20([3, 20], 3)
	eng._monster_save_action(d, named(d, "Frightful Presence"), [], d.pos)
	PF.real_dice()
	check(eng.has_cond(q, "frightened"), "MM 98: Frightful Presence isn't magic: Magic Resistance doesn't help (3, not 20)")
	to_turn(q)
	PF.all_dice(3)
	PF.d20([3, 20], 3)
	eng.end_turn()
	PF.real_dice()
	check(eng.has_cond(q, "frightened"), "MM 98: ... nor on the repeat save at the end of its turn")

func _dreadful_glare() -> void:
	print("== Dreadful Glare (MM 228, 229)")
	board()
	var ml := mon("mummy_lord", Vector2i(10, 6))
	var mu := mon("mummy", Vector2i(10, 10))
	var a := pc("cleric", Vector2i(14, 6))
	var b := pc("rogue", Vector2i(14, 10))
	glare(ml, a, 1)
	check(eng.has_cond(a, "frightened") and eng.has_cond(a, "paralyzed"), "MM 229: DC 16 WIS or frightened; failing by 5 or more (1), paralyzed too")
	glare(ml, b, 18)
	check(not eng.has_cond(b, "frightened"), "MM 229: a success (18)...")
	glare(mu, b, 1)
	check(not eng.has_cond(b, "frightened"), "MM 229: ... makes it immune to the Dreadful Glare of every mummy and mummy lord for 24 hours")
	var c := pc("monk", Vector2i(6, 10))
	glare(mu, c, 18)
	glare(ml, c, 1)
	check(eng.has_cond(c, "frightened"), "MM 228: beating a mummy's glare gives no protection from a mummy lord's")
	var e := pc("wizard", Vector2i(6, 4))
	eng.add_effect(e, {"name": "Blinded", "cond": "blinded", "src": e.id, "rounds": 99, "tick_cid": "none"})
	glare(ml, e, 1)
	check(not eng.has_cond(e, "frightened"), "MM 229: only a target that can see the mummy lord")
	var q := mon("quasit", Vector2i(12, 2), "party")
	adv_dice()
	eng._monster_save_action(ml, named(ml, "Dreadful Glare"), [q], q.pos)
	PF.real_dice()
	check(not eng.has_cond(q, "frightened"), "MM 63: Magic Resistance helps against the glare ('against this magic': 3 and 18)")
	var m2 := pc("paladin", Vector2i(6, 14), 5)
	swing(mu, m2, "Rotting Fist", 15, 2)
	check(not eff(m2, "mummy_rot").is_empty() and eng.heal_creature(m2, 10, m2) == 0, "MM 228: Rotting Fist: DC 12 CON (2 fails) or cursed with mummy rot: no hit points regained")

func glare(src: Dictionary, t: Dictionary, d20v: int) -> void:
	PF.all_dice(3)
	PF.d20([], d20v)
	eng._monster_save_action(src, named(src, "Dreadful Glare"), [t], t.pos)
	PF.real_dice()

func _swallow() -> void:
	print("== Swallow (giant toad, MM 329)")
	board()
	var t := mon("giant_toad", Vector2i(10, 6))
	var p := pc("cleric", Vector2i(12, 6))
	p.resist = []   # the fixture cleric is a hill dwarf (poison resistance)
	var q := pc("rogue", Vector2i(3, 12))
	t.init_bonus = 20
	start()
	swing(t, p, "Bite", 15)
	check(p.hp == 200 - 8 and eng.has_cond(p, "grappled") and eng.has_cond(p, "restrained"),
		"MM 329: Bite: 1d10 + 2 piercing and 1d10 poison (8), grappled (escape DC 13) and restrained while grappled")
	PF.give_turn(eng, t)
	check(use(t, "Swallow", {"targets": [p.id]}, 15) and not eff(p, "swallowed").is_empty() and eng.has_cond(p, "blinded")
		and eng.has_cond(p, "restrained") and not eng.has_cond(p, "grappled"),
		"MM 329: Swallow: a bite at the creature it grapples; on a hit it is swallowed (blinded, restrained) and the grapple ends")
	check(p.hp == 200 - 16 and eng.creature_at(t.pos).get("id", "") == t.id, "MM 329: the bite's damage too (8); the creature is inside the toad, out of reach")
	eng.add_effect(q, {"name": "Grappled", "cond": "grappled", "src": t.id, "rounds": 999, "tick_cid": "none", "escape_dc": 13})
	q.pos = Vector2i(9, 6)
	check(not usable(t, "Swallow"), "MM 329: one creature swallowed at a time")
	PF.all_dice(3)
	PF.give_turn(eng, t)
	PF.real_dice()
	check(p.hp == 200 - 25, "MM 329: 3d6 acid at the start of each of the toad's turns (9)")
	eng.apply_damage(t, [{"amount": 999, "type": "force"}], q)
	check(eff(p, "swallowed").is_empty() and not eng.has_cond(p, "blinded") and not eng.has_cond(p, "restrained") and eng.has_cond(p, "prone"),
		"MM 329: when the toad dies, the creature climbs out of the corpse, prone")
	board()
	t = mon("giant_toad", Vector2i(10, 6))
	var o := mon("ogre", Vector2i(12, 6), "party")
	t.init_bonus = 20
	start()
	eng.add_effect(o, {"name": "Grappled", "cond": "grappled", "src": t.id, "rounds": 999, "tick_cid": "none", "escape_dc": 13})
	check(not usable(t, "Swallow"), "MM 329: only a Medium or smaller creature (not a Large ogre)")

func _innate() -> void:
	print("== Innate Spellcasting: so many times a day (MM 10)")
	var dr: Dictionary = CombatantFactory.from_monster("x", "dryad")
	check(res_max(dr, "innate_entangle") == 3 and res_max(dr, "innate_goodberry") == 3 and res_max(dr, "innate_barkskin") == 1
		and res_max(dr, "innate_pass_without_trace") == 1 and res_max(dr, "innate_shillelagh") == 1,
		"MM 121: a dryad: 3/day each entangle and goodberry, 1/day each barkskin, pass without trace and shillelagh")
	var dw: Dictionary = CombatantFactory.from_monster("x", "drow")
	check(res_max(dw, "innate_darkness") == 1 and res_max(dw, "innate_faerie_fire") == 1 and not dw.resources.has("innate_dancing_lights"),
		"MM 128: a drow: dancing lights at will, 1/day each darkness and faerie fire")
	var ef: Dictionary = CombatantFactory.from_monster("x", "efreeti")
	check(res_max(ef, "innate_enlarge_reduce") == 3 and res_max(ef, "innate_invisibility") == 1, "MM 145: an efreeti: 3/day enlarge/reduce, 1/day invisibility")
	var nh: Dictionary = CombatantFactory.from_monster("x", "night_hag")
	check(res_max(nh, "innate_sleep") == 2 and res_max(nh, "innate_ray_of_enfeeblement") == 2, "MM 178: a night hag: 2/day each ray of enfeeblement and sleep")
	board()
	var drow := mon("drow", Vector2i(8, 8))
	pc("cleric", Vector2i(10, 8))
	drow.init_bonus = 20
	start()
	var ff := act_id(drow, "sp:faerie_fire")
	check(not ff.is_empty() and bool(ff.enabled), "MM 128: the drow can cast faerie fire")
	drow.resources.innate_faerie_fire.cur = 0
	ff = act_id(drow, "sp:faerie_fire")
	check(not ff.is_empty() and not bool(ff.enabled) and "Already used" in str(ff.get("reason", "")), "MM 10: ... once, then not again until a long rest")

func _turning() -> void:
	print("== Turn Undead against turn resistance, turn immunity and Magic Resistance (PHB 59, MM 202)")
	var base := {"size": "medium", "type": "undead", "alignment": "neutral evil", "cr": 5, "hp": 60, "ac": 12, "speed": 30,
		"scores": {"str": 12, "dex": 10, "con": 12, "int": 10, "wis": 10, "cha": 10}, "saves": {}, "skills": {}, "senses": "darkvision 60 ft.",
		"actions": [{"name": "Claw", "kind": "melee", "to_hit": 4, "reach": 5, "damage": [{"dice": "1d6+2", "type": "slashing"}]}]}
	var tr: Dictionary = base.duplicate(true)
	tr.id = "zz_leg_turn_res"
	tr.name = "zz Turn Resistant"
	tr.traits = [{"name": "Turn Resistance", "desc": "Advantage on saving throws against any effect that turns undead."}]
	Data.monsters[tr.id] = tr
	var ti: Dictionary = base.duplicate(true)
	ti.id = "zz_leg_turn_imm"
	ti.name = "zz Turn Immune"
	ti.traits = [{"name": "Turn Immunity", "desc": "It is immune to effects that turn undead."}]
	Data.monsters[ti.id] = ti
	board()
	var cl := pc("cleric", Vector2i(6, 6))
	var mu := mon("mummy", Vector2i(9, 6))
	var r := mon("zz_leg_turn_res", Vector2i(9, 8))
	var i := mon("zz_leg_turn_imm", Vector2i(9, 10))
	check(r.tags.has("turn_resistance") and i.tags.has("turn_immunity"), "a custom monster's trait named Turn Resistance or Turn Immunity works like the bestiary's")
	PF.clear_log(eng)
	PF.all_dice(3)
	PF.d20([3, 18, 3], 3)
	eng._turn_creatures(cl, ["undead"], 15, -1.0)
	PF.real_dice()
	check(not eff(mu, "turned").is_empty(), "PHB 59: Turn Undead: a mummy rolling 3 (+2) against DC 15 is turned")
	check(eff(r, "turned").is_empty(), "MM 202: Turn Resistance: advantage on saves against effects that turn undead (18 and 3)")
	check(eff(i, "turned").is_empty() and "immune to being turned" in PF.log_text(eng), "turn immunity: never turned")
	board()
	cl = pc("cleric", Vector2i(6, 6))
	var ml := mon("mummy_lord", Vector2i(9, 6))
	adv_dice()
	eng._turn_creatures(cl, ["undead"], 20, -1.0)
	PF.real_dice()
	check(eff(ml, "turned").is_empty(), "MM 229: Magic Resistance helps against Turn Undead, a magical effect (18 + 9 against DC 20)")

func _shapechangers() -> void:
	print("== Shapechangers and Moonbeam (MM 7, PHB 261)")
	board()
	var imp := mon("imp", Vector2i(2, 2))
	var qs := mon("quasit", Vector2i(4, 2))
	var mi := mon("mimic", Vector2i(8, 8))
	var ww := mon("werewolf", Vector2i(6, 2))
	var gb := mon("goblin", Vector2i(8, 2))
	check(eng.is_shapechanger(imp) and eng.is_shapechanger(qs) and eng.is_shapechanger(mi) and eng.is_shapechanger(ww) and not eng.is_shapechanger(gb),
		"MM 76, 63, 220, 211: imps, quasits, mimics and lycanthropes are shapechangers; a goblin isn't")
	var dr := pc("cleric", Vector2i(4, 8))
	mi.init_bonus = 20
	start()
	to_turn(mi)
	check(not mi.get("true_form", false) and usable(mi, "Take true form"), "set-up: the mimic is an object and can change")
	var zd: Dictionary = (Data.spell("moonbeam").combat.zone as Dictionary).duplicate(true)
	var z := {"zid": "zmoon", "src": dr.id, "spell": "moonbeam", "name": "Moonbeam", "cells": [Vector2i(8, 8)], "data": zd, "dc": 15,
		"center": Vector2i(8, 8), "area": {"shape": "sphere", "size": 5}, "upl": 0, "hit": {}}
	eng.s.zones.append(z)
	PF.all_dice(3)
	PF.d20([18, 3], 10)
	eng._resolve_area_effect(dr, mi, zd, 15, "moonbeam", 0, z)
	PF.real_dice()
	check(mi.get("true_form", false), "PHB 261: Moonbeam: a shapechanger saves with disadvantage (18 and 3: 3) and, failing, reverts to its true form")
	check(not usable(mi, "Take object form") and "Moonbeam" in why(mi, "Take object form"), "PHB 261: ... and can't take another form while it stays in the light")
	mi.pos = Vector2i(12, 8)
	check(usable(mi, "Take object form"), "PHB 261: ... out of the beam it can again")
	gb.pos = Vector2i(8, 8)
	PF.all_dice(3)
	PF.d20([18, 3], 10)
	eng._resolve_area_effect(dr, gb, zd, 15, "moonbeam", 0, z)
	PF.real_dice()
	check(str(gb.get("moonlit", "")) == "", "PHB 261: a creature that isn't a shapechanger saves normally (18)")

func _see_invisible() -> void:
	print("== Finding invisible creatures: blindsight and truesight have a range (MM 8, 9)")
	board(34, 16)
	var d := mon("adult_red_dragon", Vector2i(2, 5))
	var r1 := pc("rogue", Vector2i(14, 6))
	var r2 := pc("rogue", Vector2i(18, 10))
	invisible(r1)
	invisible(r2)
	check(eng.can_see(d, r1) and not eng.can_see(d, r2), "MM 98: blindsight 60 ft: the dragon perceives an invisible creature 50 ft away, not one 70 ft away")
	eng.add_effect(d, {"name": "Blinded", "cond": "blinded", "src": r1.id, "rounds": 99, "tick_cid": "none"})
	check(eng.can_see(d, r1) and not eng.can_see(d, r2), "MM 8: blinded, it still perceives what is within its blindsight")
	var n := mon("nothic", Vector2i(2, 12))
	var r3 := pc("rogue", Vector2i(24, 12))
	var r4 := pc("rogue", Vector2i(28, 12))
	invisible(r3)
	invisible(r4)
	check(eng.can_see(n, r3) and not eng.can_see(n, r4), "MM 236: truesight 120 ft: the nothic sees an invisible creature 110 ft away, not one 130 ft away")
	var gc := mon("gelatinous_cube", Vector2i(2, 1))
	var v1 := pc("monk", Vector2i(13, 1))
	var v2 := pc("monk", Vector2i(17, 1))
	check(eng.can_see(gc, v1) and not eng.can_see(gc, v2), "MM 242: blindsight 60 ft (blind beyond this radius): nothing beyond 60 ft")
