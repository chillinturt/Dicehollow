extends Node
## Combat RAW test plan, chat 7: the party's cleric (Trickery) and wizard (Artificer 1, then Order of Scribes) at
## levels 2-3, multiclass spell slots, and the rogue's Cunning Action, with exact numbers. 2014 PHB; TCoE for the
## artificer, Harness Divine Power and the Order of Scribes; MM for the ghast and the death knight.
## Uses tests/helpers/party_fixture.gd and fixed dice.
## Run: Godot --headless --path . res://tests/raw_party3b_test.tscn   (exit code 1 on failure)
##
## Known simplifications, not asserted here:
## - Invoke Duplicity's advantage only checks that the creature isn't blinded. Darkness or fog that hides the
##   illusion hides the cleric beside it too, which gives advantage anyway.
## - A duplicate can be moved onto another creature's space (the PHB doesn't say it can't).
## - A self-centred spell (Thunderwave, Spirit Guardians) is always cast from the cleric's own space, not the illusion's.
## - The Wizardly Quill is always at hand: the game has no bonus action to make it.
## - The Awakened Spellbook works without the book in hand. The damage types it offers are the ones a spell deals,
##   lets the caster pick or names in its text; a summoned spirit's resistances don't count. A spell that picks
##   its own element (Fire Shield, Elemental Bane) keeps to its own list.
## - Arcane Recovery can be used until the next fight or long rest after the short rest, not only as the rest ends.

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
	_duplicity_make()
	_duplicity_conc()
	_duplicity_move()
	_duplicity_adv()
	_duplicity_cast()
	_turn_undead()
	_turned_turn()
	_turn_senses()
	_turn_defiance()
	_harness()
	_quill()
	_awakened_types()
	_awakened_ritual()
	_mc_slots()
	_mc_spells()
	_arcane_recovery()
	_cunning_action()
	PF.real_dice()
	print("raw_party3b_test: %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ---------------------------------------------------------------- helpers

func board(w := 24, h := 16) -> void:
	PF.real_dice()
	eng = PF.engine(w, h)

func pc(role: String, at: Vector2i, level := 3, opts := {}) -> Dictionary:
	return PF.add_pc(eng, PF.sheet(role, level, opts), at)

## A monster that soaks up anything and makes its saves on a bare d20.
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

func usable(c: Dictionary, aid: String) -> bool:
	var x := action(c, aid)
	return not x.is_empty() and bool(x.enabled)

func atk_of(c: Dictionary, weapon: String) -> Dictionary:
	for x in eng.attacks_of(c):
		if str(x.get("weapon", "")) == weapon and not bool(x.get("thrown", false)):
			return x
	return {}

func cast(c: Dictionary, sid: String, targets: Array = [], extra := {}) -> bool:
	var p := {"targets": targets.map(func(t): return t.id)}
	p.merge(extra, true)
	return eng.execute(c.id, "sp:" + sid, p)

func lost(t: Dictionary, f: Callable) -> int:
	var before: int = int(t.hp)
	f.call()
	return before - int(t.hp)

func conc(c: Dictionary) -> String:
	return str(c.conc.get("spell", ""))

## The cleric's Invoke Duplicity effect ({} when there is none).
func dup_fx(c: Dictionary) -> Dictionary:
	for e in c.effects:
		if str(e.get("tag", "")) == "duplicity":
			return e
	return {}

func dups(c: Dictionary) -> Array:
	return dup_fx(c).get("dups", [])

func invoke(c: Dictionary, at: Vector2i) -> bool:
	return eng.execute(c.id, "invoke_duplicity", {"cell": at})

func move_dup(c: Dictionary, to: Vector2i) -> bool:
	return eng.execute(c.id, "move_duplicity", {"cell": to})

## A wall down column x, the whole height of the board.
func wall_col(x: int) -> void:
	for y in int(eng.s.h):
		eng.set_cell(Vector2i(x, y), EngineBase.WALL)

func turned(o: Dictionary) -> bool:
	return eng.has_tag(o, "turned")

func turn_rounds(o: Dictionary) -> int:
	for e in o.effects:
		if str(e.get("tag", "")) == "turned":
			return int(e.get("rounds", 0))
	return 0

func condition(o: Dictionary, cond: String, src: Dictionary) -> void:
	eng.add_effect(o, {"name": cond.capitalize(), "cond": cond, "src": src.id, "rounds": 9, "tick_cid": "none"})

## Turn Undead with the d20s rigged so that only advantage saves: DC - 1, then DC.
func turn_now(cle: Dictionary) -> bool:
	var dc: int = int(cle.vals.cd_dc_wis)
	PF.d20([dc - 1, dc], dc - 1)
	var ok: bool = eng.execute(cle.id, "turn_undead", {})
	PF.real_dice()
	return ok

## A level 2 cleric at (2, 5) on a 40 x 16 board with `mons` ([monster id, cell]) on the enemy side, who has just
## used Turn Undead (turn_now). Returns the monsters.
func turn_board(mons: Array) -> Array:
	board(40, 16)
	var cle := pc("cleric", Vector2i(2, 5), 2)
	var out: Array = []
	for m in mons:
		out.append(dummy(m[1], m[0]))
	PF.fight(eng, cle)
	turn_now(cle)
	return out

const SCRIBE_BOOK := ["magic_missile", "burning_hands", "thunderwave", "shield", "sleep", "find_familiar", "detect_magic", "mage_armor"]

## The party's wizard at `level` with spellbook `book`, every leveled spell in it prepared, and Catapult
## and Cure Wounds prepared as artificer spells.
func scribe(level: int, book: Array, at := Vector2i(5, 5)) -> Dictionary:
	var prep: Array = book.filter(func(x): return int(Data.spell(x).get("level", 0)) > 0)
	return pc("wizard", at, level, {"wizard": {"spellbook": book, "spells": {"wizard": ["fire_bolt", "mind_sliver", "toll_the_dead"] + prep, "artificer": ["guidance", "catapult", "cure_wounds"]}}})

func sorted(a: Array) -> Array:
	var b := a.duplicate()
	b.sort()
	return b

# ---------------------------------------------------------------- Invoke Duplicity (PHB p.63)

func _duplicity_make() -> void:
	print("== Invoke Duplicity: making the illusion (PHB 63)")
	board()
	check(action(pc("cleric", Vector2i(5, 5), 1), "invoke_duplicity").is_empty(), "PHB 63: not at level 1 (Channel Divinity comes at 2nd level)")
	board()
	var cle := pc("cleric", Vector2i(5, 5), 2)
	pc("rogue", Vector2i(7, 5))
	dummy(Vector2i(20, 14))
	PF.fight(eng, cle)
	var a := action(cle, "invoke_duplicity")
	check(not a.is_empty() and str(a.cost) == "action", "PHB 63: it takes an action")
	check(eng.res_left(cle, "channel_divinity") == 1, "PHB 58: a level 2 cleric has one use of Channel Divinity")
	check(not invoke(cle, Vector2i(12, 5)), "PHB 63: not 35 ft away (within 30 ft)")
	check(not invoke(cle, Vector2i(7, 5)), "PHB 63: not in an occupied space")
	eng.set_cell(Vector2i(9, 9), EngineBase.WALL)
	check(not invoke(cle, Vector2i(9, 9)), "PHB 63: not inside a wall")
	check(int(cle.turn.action) == 1 and eng.res_left(cle, "channel_divinity") == 1, "a refused try spends nothing")
	check(invoke(cle, Vector2i(11, 5)), "PHB 63: an unoccupied space 30 ft away is fine")
	check(int(cle.turn.action) == 0 and eng.res_left(cle, "channel_divinity") == 0, "PHB 63: it took the action and the Channel Divinity use")
	check(dups(cle) == [Vector2i(11, 5)], "the illusion stands where it was put")
	check(int(dup_fx(cle).get("rounds", 0)) == 10, "PHB 63: it lasts 1 minute")
	check(conc(cle) == "invoke_duplicity", "PHB 63: the cleric concentrates on it as on a spell")
	eng.short_rest()
	check(eng.res_left(cle, "channel_divinity") == 1, "PHB 58: Channel Divinity comes back after a short rest")
	board()
	cle = pc("cleric", Vector2i(5, 5), 2)
	dummy(Vector2i(20, 14))
	wall_col(8)
	PF.fight(eng, cle)
	check(not invoke(cle, Vector2i(10, 5)), "PHB 63: not a space the cleric can't see (behind a wall, 25 ft away)")

func _duplicity_conc() -> void:
	print("== Invoke Duplicity: concentration (PHB 63, 203)")
	board()
	var cle := pc("cleric", Vector2i(5, 5))
	var ally := pc("rogue", Vector2i(6, 6))
	var foe := dummy(Vector2i(20, 14))
	PF.fight(eng, cle)
	invoke(cle, Vector2i(8, 5))
	PF.give_turn(eng, cle)
	cast(cle, "bless", [ally])
	check(dup_fx(cle).is_empty() and conc(cle) == "bless", "PHB 203: casting Bless ends the illusion (one concentration at a time)")
	eng.short_rest()
	PF.fight(eng, cle)
	invoke(cle, Vector2i(8, 5))
	cle.max_hp = 500
	cle.hp = 500
	cle.save_bonus.con = 0
	PF.d20([], 10)
	eng.apply_damage(cle, [{"amount": 12, "type": "slashing"}], foe)
	check(not dup_fx(cle).is_empty(), "PHB 203: 12 damage and a CON save of 10 (DC 10): the illusion stays")
	PF.d20([], 9)
	eng.apply_damage(cle, [{"amount": 12, "type": "slashing"}], foe)
	PF.real_dice()
	check(dup_fx(cle).is_empty() and conc(cle) == "", "PHB 203: a save of 9 breaks concentration, and the illusion is gone")
	eng.short_rest()
	PF.fight(eng, cle)
	invoke(cle, Vector2i(8, 5))
	condition(cle, "stunned", foe)
	check(dup_fx(cle).is_empty(), "PHB 203: stunned (incapacitated), the cleric loses it")

func _duplicity_move() -> void:
	print("== Invoke Duplicity: moving the illusion (PHB 63)")
	board(40, 16)
	var cle := pc("cleric", Vector2i(2, 5))
	dummy(Vector2i(38, 14))
	PF.fight(eng, cle)
	check(action(cle, "move_duplicity").is_empty(), "nothing to move before there is an illusion")
	invoke(cle, Vector2i(8, 5))
	PF.give_turn(eng, cle)
	var a := action(cle, "move_duplicity")
	check(not a.is_empty() and str(a.cost) == "bonus", "PHB 63: moving it takes a bonus action")
	check(not move_dup(cle, Vector2i(15, 5)), "PHB 63: not 35 ft in one move (up to 30 ft)")
	check(int(cle.turn.bonus) == 1, "a refused move keeps the bonus action")
	check(move_dup(cle, Vector2i(14, 5)) and dups(cle) == [Vector2i(14, 5)], "PHB 63: 30 ft is fine")
	check(int(cle.turn.bonus) == 0 and int(cle.turn.action) == 1, "PHB 63: it took the bonus action, not the action")
	check(not move_dup(cle, Vector2i(16, 5)), "one move for each bonus action")
	PF.give_turn(eng, cle)
	move_dup(cle, Vector2i(20, 5))
	PF.give_turn(eng, cle)
	check(move_dup(cle, Vector2i(26, 5)) and dups(cle) == [Vector2i(26, 5)], "PHB 63: 120 ft from the cleric is fine")
	PF.give_turn(eng, cle)
	check(not move_dup(cle, Vector2i(27, 5)), "PHB 63: not 125 ft from the cleric (it stays within 120 ft)")
	board()
	cle = pc("cleric", Vector2i(2, 5))
	dummy(Vector2i(20, 14))
	PF.fight(eng, cle)
	invoke(cle, Vector2i(5, 5))
	wall_col(7)
	PF.give_turn(eng, cle)
	check(not move_dup(cle, Vector2i(9, 5)), "PHB 63: not to a space the cleric can't see (behind a wall)")

func _duplicity_adv() -> void:
	print("== Invoke Duplicity: advantage (PHB 63)")
	board()
	var cle := pc("cleric", Vector2i(5, 5))
	var t := dummy(Vector2i(6, 5))
	var rog := pc("rogue", Vector2i(6, 6))
	PF.fight(eng, cle)
	var mace := atk_of(cle, "mace")
	check(eng.attack_advantage(cle, t, true, mace) == 0, "fixture: no advantage before the illusion")
	invoke(cle, Vector2i(7, 5))
	check(eng.attack_advantage(cle, t, true, mace) == 1, "PHB 63: the cleric and the illusion both within 5 ft of the creature: advantage")
	check(eng.attack_advantage(rog, t, true, atk_of(rog, "rapier")) == 0, "PHB 63: only the cleric's attacks gain it, not an ally's")
	PF.all_dice(1)
	PF.d20([2, 19], 10)
	var hit := lost(t, func(): eng._attack_with(cle, t, mace))
	PF.real_dice()
	check(hit == 3, "PHB 173: with advantage the higher d20 counts (2 and 19: a hit for 1d6 + 2) (%d)" % hit)
	check(move_dup(cle, Vector2i(8, 5)), "the illusion steps back to 10 ft from the creature")
	check(eng.attack_advantage(cle, t, true, mace) == 0, "PHB 63: the illusion 10 ft from the creature: no advantage")
	dup_fx(cle).dups = [Vector2i(7, 5)]
	cle.pos = Vector2i(3, 5)
	check(eng.attack_advantage(cle, t, false, atk_of(cle, "light_crossbow")) == 0, "PHB 63: the cleric 15 ft from the creature: no advantage")
	cle.pos = Vector2i(5, 5)
	var gb := {"to_hit": 5, "melee": false, "range": 120, "spell_attack": true}
	check(eng.attack_advantage(cle, t, false, gb) == 0 and bool(eng.adv_flags[0]) and bool(eng.adv_flags[1]), "PHB 63, 195: a spell attack from 5 ft gains it too, and it cancels the disadvantage of a ranged attack next to a foe")

func _duplicity_cast() -> void:
	print("== Invoke Duplicity: casting from the illusion's space (PHB 63)")
	board(40, 16)
	var cle := pc("cleric", Vector2i(2, 5))
	var t := dummy(Vector2i(18, 5))
	var t2 := dummy(Vector2i(25, 5))
	PF.fight(eng, cle)
	check(not cast(cle, "sacred_flame", [t]), "fixture: Sacred Flame (60 ft) can't reach 80 ft from the cleric's own space")
	invoke(cle, Vector2i(8, 5))
	PF.give_turn(eng, cle)
	PF.all_dice(4)
	PF.d20([], 1)
	check(lost(t, func(): cast(cle, "sacred_flame", [t])) == 4, "PHB 63: cast as though from the illusion's space, 50 ft away: it reaches (1d8 = 4)")
	PF.give_turn(eng, cle)
	check(not cast(cle, "sacred_flame", [t2]), "PHB 63: the range counts from the illusion: not 85 ft from it")
	PF.real_dice()
	# The illusion 120 ft out: the attack is made from there, 30 ft from the target.
	board(48, 16)
	cle = pc("cleric", Vector2i(2, 5))
	t = dummy(Vector2i(32, 5))
	PF.fight(eng, cle)
	invoke(cle, Vector2i(8, 5))
	dup_fx(cle).dups = [Vector2i(26, 5)]
	PF.give_turn(eng, cle)
	PF.all_dice(1)
	PF.d20([19, 2], 10)
	check(lost(t, func(): cast(cle, "guiding_bolt", [t], {"slot": 1})) == 4, "PHB 63: Guiding Bolt from the illusion's space 30 ft away is rolled normally, 150 ft from the cleric (19 and 2: a hit, 4d6 = 4)")
	PF.real_dice()
	# The cleric uses its own senses.
	board()
	cle = pc("cleric", Vector2i(2, 5))
	t = dummy(Vector2i(10, 5))
	PF.fight(eng, cle)
	invoke(cle, Vector2i(6, 5))
	wall_col(4)
	PF.give_turn(eng, cle)
	PF.all_dice(4)
	PF.d20([], 1)
	check(not cast(cle, "sacred_flame", [t]), "PHB 63: the cleric uses its own senses: Sacred Flame needs a creature the cleric can see, and a wall is in the way")
	PF.give_turn(eng, cle)
	PF.all_dice(1)
	PF.d20([19, 2], 10)
	var used: int = int(cle.slots_used[0])
	var hp_lost := lost(t, func(): cast(cle, "guiding_bolt", [t], {"slot": 1}))
	PF.real_dice()
	check(int(cle.slots_used[0]) == used + 1 and hp_lost == 0, "PHB 63, 194: a spell attack through the illusion at a creature the cleric can't see has disadvantage (19 and 2: a miss)")

# ---------------------------------------------------------------- Turn Undead (PHB p.59)

func _turn_undead() -> void:
	print("== Channel Divinity: Turn Undead (PHB 59)")
	board()
	check(action(pc("cleric", Vector2i(2, 2), 1), "turn_undead").is_empty(), "PHB 59: not at level 1")
	board()
	var cle := pc("cleric", Vector2i(2, 5), 2)
	var z1 := dummy(Vector2i(6, 5), "zombie")
	var z2 := dummy(Vector2i(8, 5), "zombie")
	var far := dummy(Vector2i(9, 5), "zombie")
	var orc := dummy(Vector2i(4, 3))
	var pet := dummy(Vector2i(5, 7), "skeleton", "party")
	PF.fight(eng, cle)
	var dc: int = int(cle.vals.cd_dc_wis)
	check(dc == 8 + int(cle.prof) + int(cle.mods.wis) and dc == int(eng.caster_entry(cle, "cleric").get("dc", -1)), "PHB 58: the save DC is the cleric's spell save DC, 8 + PB + WIS (%d)" % dc)
	check(str(action(cle, "turn_undead").get("cost", "")) == "action", "PHB 59: it takes an action")
	PF.d20([], dc - 1)
	check(eng.execute(cle.id, "turn_undead", {}), "it goes off")
	PF.real_dice()
	check(int(cle.turn.action) == 0 and eng.res_left(cle, "channel_divinity") == 0, "PHB 59: an action and the Channel Divinity use")
	check(turned(z1) and turned(z2), "PHB 59: undead within 30 ft that fail the WIS save are turned (20 ft and 30 ft)")
	check(not turned(far), "PHB 59: not one 35 ft away")
	check(not turned(orc), "PHB 59: not a creature that isn't undead")
	check(turned(pet), "PHB 59: each undead within 30 ft, one on the cleric's side too")
	check(turn_rounds(z1) == 10, "PHB 59: turned for 1 minute")
	check(not eng.can_react(z1), "PHB 59: a turned creature can't take reactions")
	eng.apply_damage(z2, [{"amount": 1, "type": "bludgeoning"}], cle)
	check(not turned(z2), "PHB 59: or until it takes damage")
	eng.short_rest()
	check(eng.res_left(cle, "channel_divinity") == 1, "PHB 58: the use comes back after a short rest")
	board()
	cle = pc("cleric", Vector2i(2, 5), 2)
	z1 = dummy(Vector2i(6, 5), "zombie")
	PF.fight(eng, cle)
	PF.d20([], int(cle.vals.cd_dc_wis))
	eng.execute(cle.id, "turn_undead", {})
	PF.real_dice()
	check(not turned(z1), "PHB 59: a save equal to the DC resists it")
	board()
	cle = pc("cleric", Vector2i(2, 5), 2)
	z1 = dummy(Vector2i(6, 5), "zombie")
	PF.fight(eng, cle)
	z1.save_bonus.wis = 3
	PF.d20([], int(cle.vals.cd_dc_wis) - 3)
	eng.execute(cle.id, "turn_undead", {})
	PF.real_dice()
	check(not turned(z1), "PHB 59: it is a WIS save (+3 to WIS saves and a d20 of DC - 3: resisted)")

func _turned_turn() -> void:
	print("== Turned: the creature's turn (PHB 59)")
	board(30, 16)
	var cle := pc("cleric", Vector2i(2, 5), 2)
	var z := dummy(Vector2i(5, 5), "zombie")
	PF.fight(eng, cle)
	PF.d20([], 1)
	eng.execute(cle.id, "turn_undead", {})
	PF.real_dice()
	PF.give_turn(eng, z)
	check(eng.dist(cle, z) == 55, "PHB 59: it moves as far from the cleric as it can and Dashes (speed 20: from 15 ft to 55 ft) (%d ft)" % eng.dist(cle, z))
	check(int(z.turn.action) == 0 and int(z.turn.bonus) == 0, "PHB 59: its action went on the Dash and it does nothing else")
	board()
	cle = pc("cleric", Vector2i(2, 5), 2)
	z = dummy(Vector2i(6, 5), "zombie")
	for d in [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(-1, 1), Vector2i(0, 1), Vector2i(1, 1)]:
		eng.set_cell(z.pos + d, EngineBase.WALL)
	PF.fight(eng, cle)
	PF.d20([], 1)
	eng.execute(cle.id, "turn_undead", {})
	PF.real_dice()
	check(turned(z), "fixture: a walled-in zombie that hears the cleric is turned")
	PF.give_turn(eng, z)
	check(eng.has_tag(z, "dodge") and z.pos == Vector2i(6, 5), "PHB 59: with nowhere to move, it takes the Dodge action")
	board()
	cle = pc("cleric", Vector2i(2, 5), 2)
	z = dummy(Vector2i(6, 5), "zombie")
	var rog := pc("rogue", Vector2i(7, 5))
	PF.fight(eng, cle)
	eng.add_effect(z, {"name": "Grappled", "cond": "grappled", "escape_dc": 30, "src": rog.id, "rounds": 99, "tick_cid": "none"})
	PF.d20([], 1)
	eng.execute(cle.id, "turn_undead", {})
	PF.d20([], 10)
	PF.clear_log(eng)
	PF.give_turn(eng, z)
	PF.real_dice()
	check(PF.log_text(eng).contains("struggles to get away") and z.pos == Vector2i(6, 5), "PHB 59: held in place (speed 0), it uses its action to try to escape")

func _turn_senses() -> void:
	print("== Turn Undead: an undead that can see or hear the cleric (PHB 59)")
	board()
	var cle := pc("cleric", Vector2i(2, 5), 2)
	var blind := dummy(Vector2i(5, 3), "zombie")
	var deaf := dummy(Vector2i(5, 5), "zombie")
	var both := dummy(Vector2i(5, 7), "zombie")
	PF.fight(eng, cle)
	for o in [blind, both]:
		condition(o, "blinded", cle)
	for o in [deaf, both]:
		condition(o, "deafened", cle)
	PF.d20([], 1)
	eng.execute(cle.id, "turn_undead", {})
	PF.real_dice()
	check(turned(blind), "PHB 59: a blinded undead that hears the cleric is turned")
	check(turned(deaf), "PHB 59: a deafened undead that sees the cleric is turned")
	check(not turned(both), "PHB 59: one that can neither see nor hear the cleric isn't")

func _turn_defiance() -> void:
	print("== Turning Defiance (MM 148) and Marshal Undead (MM 47)")
	var r := turn_board([["ghoul", Vector2i(5, 5)]])
	check(turned(r[0]), "fixture: a lone ghoul fails on the rigged d20s (DC - 1, then DC)")
	r = turn_board([["ghast", Vector2i(5, 5)]])
	check(not turned(r[0]), "MM 148: a ghast has advantage on saves against turn undead")
	r = turn_board([["ghoul", Vector2i(5, 5)], ["ghast", Vector2i(10, 5)]])
	check(not turned(r[0]), "MM 148: so does a ghoul within 30 ft of a ghast (the ghast is 40 ft from the cleric)")
	r = turn_board([["ghoul", Vector2i(5, 5)], ["ghast", Vector2i(12, 5)]])
	check(turned(r[0]), "MM 148: not a ghoul 35 ft from the ghast")
	r = turn_board([["zombie", Vector2i(5, 5)], ["ghast", Vector2i(10, 5)]])
	check(turned(r[0]), "MM 148: only ghouls share it, not a zombie")
	r = turn_board([["zombie", Vector2i(5, 5)], ["death_knight", Vector2i(16, 5)]])
	check(not turned(r[0]), "MM 47: an undead within 60 ft of a death knight has advantage (Marshal Undead)")
	board(40, 16)
	var cle := pc("cleric", Vector2i(2, 5), 2)
	var z := dummy(Vector2i(5, 5), "zombie")
	var dk := dummy(Vector2i(16, 5), "death_knight")
	PF.fight(eng, cle)
	condition(dk, "stunned", cle)
	turn_now(cle)
	check(turned(z), "MM 47: not while the death knight is incapacitated")

func _harness() -> void:
	print("== Harness Divine Power (TCoE 31)")
	board()
	var cle := pc("cleric", Vector2i(5, 5), 2)
	dummy(Vector2i(20, 14))
	PF.fight(eng, cle)
	check(not usable(cle, "harness_divine_power"), "TCoE 31: nothing to regain with no slot spent")
	eng.spend_slot(cle, 1)
	check(usable(cle, "harness_divine_power") and str(action(cle, "harness_divine_power").cost) == "bonus", "TCoE 31: with a slot spent, it is a bonus action")
	var free0: int = eng.slots_free(cle, 1)
	check(eng.execute(cle.id, "harness_divine_power", {"opts": {"slot_level": "1"}}) and eng.slots_free(cle, 1) == free0 + 1, "TCoE 31: the 1st-level slot comes back")
	check(eng.res_left(cle, "channel_divinity") == 0 and int(cle.turn.bonus) == 0, "TCoE 31: it spends the Channel Divinity use and the bonus action")
	eng.short_rest()
	eng.spend_slot(cle, 1)
	check(eng.res_left(cle, "channel_divinity") == 1 and not usable(cle, "harness_divine_power"), "TCoE 31: once per long rest at level 2, even with Channel Divinity back")
	eng.long_rest()
	eng.spend_slot(cle, 1)
	check(usable(cle, "harness_divine_power"), "TCoE 31: back after a long rest")
	board()
	cle = pc("cleric", Vector2i(5, 5), 3)
	dummy(Vector2i(20, 14))
	PF.fight(eng, cle)
	eng.spend_slot(cle, 2)
	check(not usable(cle, "harness_divine_power"), "TCoE 31: no higher than half the proficiency bonus, rounded up: not a 2nd-level slot at level 3")

# ---------------------------------------------------------------- Order of Scribes (TCoE p.77)

func _quill() -> void:
	print("== Order of Scribes: Wizardly Quill (TCoE 77)")
	var w2 := PF.sheet("wizard", 2)
	var w3 := PF.sheet("wizard", 3)
	check(not Crafting.has_wizardly_quill(w2) and Crafting.has_wizardly_quill(w3), "TCoE 77: the quill comes with the Order of Scribes at wizard level 2 (character level 3)")
	check(Inventory.copy_rounds(w3, "burning_hands") == 2 * GameCalendar.MINUTE and Inventory.copy_rounds(w3, "scorching_ray") == 4 * GameCalendar.MINUTE, "TCoE 77: with the quill, copying a spell takes 2 minutes per spell level")
	check(Inventory.copy_rounds(w2, "burning_hands") == 2 * GameCalendar.HOUR, "PHB 114: without it, 2 hours per level")
	check(Inventory.copy_cost({"spell": "burning_hands"}, w3) == 5000 and Inventory.copy_cost({"spell": "scorching_ray"}, w3) == 10000, "PHB 114: the quill saves time, not the 50 gp per level")
	board()
	check(Crafting.has_wizardly_quill(pc("wizard", Vector2i(5, 5), 3)), "the combatant has it too")

func _awakened_types() -> void:
	print("== Order of Scribes: Awakened Spellbook, damage types (TCoE 77)")
	board()
	var wz := scribe(3, SCRIBE_BOOK)
	var t := dummy(Vector2i(10, 5))
	t.immune = ["fire"]
	PF.fight(eng, wz)
	check(wz.features.has("awakened_spellbook"), "TCoE 77: the Awakened Spellbook comes at wizard level 2")
	var mm := action(wz, "sp:magic_missile")
	check(sorted(eng.dtype_options(wz, mm, 1)) == ["fire", "force", "thunder"], "TCoE 77: at a 1st-level slot, Magic Missile can take a type from another 1st-level spell in the book (Burning Hands, Thunderwave) %s" % str(eng.dtype_options(wz, mm, 1)))
	check(eng.dtype_options(wz, mm, 2).is_empty(), "TCoE 77: the other spell must be of the slot's level: no 2nd-level spell in the book, no choice at a 2nd-level slot")
	check(eng.dtype_options(wz, action(wz, "sp:fire_bolt"), 0).is_empty(), "TCoE 77: a cantrip isn't cast with a slot: no choice")
	check(eng.dtype_options(wz, action(wz, "sp:catapult"), 1).is_empty(), "TCoE 77: only a wizard spell: not Catapult prepared as an artificer spell")
	PF.all_dice(4)
	check(lost(t, func(): cast(wz, "magic_missile", [t], {"slot": 1, "opts": {"dtype": "fire"}})) == 0, "TCoE 77: fire Magic Missile against a creature immune to fire: nothing")
	PF.give_turn(eng, wz)
	check(lost(t, func(): cast(wz, "magic_missile", [t], {"slot": 1, "opts": {"dtype": "thunder"}})) == 15, "TCoE 77: thunder Magic Missile: three darts of 1d4 + 1 (15)")
	PF.give_turn(eng, wz)
	var used: Array = wz.slots_used.duplicate()
	check(not cast(wz, "magic_missile", [t], {"slot": 1, "opts": {"dtype": "cold"}}) and wz.slots_used == used, "TCoE 77: no 1st-level cold spell in the book: refused, and no slot spent")
	check(not cast(wz, "magic_missile", [t], {"slot": 2, "opts": {"dtype": "fire"}}) and wz.slots_used == used, "TCoE 77: Burning Hands doesn't lend fire to a 2nd-level slot")
	check(not cast(wz, "fire_bolt", [t], {"opts": {"dtype": "thunder"}}), "TCoE 77: not a cantrip")
	check(not cast(wz, "catapult", [t], {"slot": 1, "opts": {"dtype": "fire"}}), "TCoE 77: not an artificer spell")
	PF.real_dice()
	board()
	wz = scribe(3, SCRIBE_BOOK + ["absorb_elements", "chromatic_orb"])
	var bh := action(wz, "sp:burning_hands")
	var opts := eng.dtype_options(wz, bh, 1)
	check(sorted(opts) == ["acid", "cold", "fire", "force", "lightning", "poison", "thunder"], "TCoE 77: types a spell's text names count: Absorb Elements and Chromatic Orb add acid, cold, lightning and poison %s" % str(opts))
	board()
	wz = scribe(5, SCRIBE_BOOK + ["scorching_ray"])
	t = dummy(Vector2i(10, 5))
	t.immune = ["fire"]
	PF.fight(eng, wz)
	mm = action(wz, "sp:magic_missile")
	check(sorted(eng.dtype_options(wz, mm, 2)) == ["fire", "force"], "TCoE 77: Artificer 1 / Wizard 4 with Scorching Ray in the book: a 2nd-level Magic Missile can be fire")
	PF.all_dice(4)
	check(lost(t, func(): cast(wz, "magic_missile", [t], {"slot": 2, "opts": {"dtype": "fire"}})) == 0, "TCoE 77: four fire darts against a creature immune to fire: nothing")
	PF.real_dice()

func _awakened_ritual() -> void:
	print("== Order of Scribes: Awakened Spellbook, quick ritual (TCoE 77)")
	board()
	var wz := scribe(3, SCRIBE_BOOK)
	dummy(Vector2i(20, 14))
	PF.fight(eng, wz)
	var a := action(wz, "ritq:detect_magic")
	check(not a.is_empty() and bool(a.enabled) and str(a.cost) == "action", "TCoE 77: a ritual at its normal casting time (an action), in a fight")
	var used: Array = wz.slots_used.duplicate()
	check(eng.execute(wz.id, "ritq:detect_magic", {}) and conc(wz) == "detect_magic", "it is cast")
	check(wz.slots_used == used, "PHB 201: as a ritual, no slot")
	PF.give_turn(eng, wz)
	check(not usable(wz, "ritq:detect_magic"), "TCoE 77: once per long rest")
	eng.short_rest()
	check(eng.res_left(wz, "awakened_ritual") == 0, "TCoE 77: a short rest doesn't bring it back")
	eng.long_rest()
	check(eng.res_left(wz, "awakened_ritual") == 1, "TCoE 77: a long rest does")
	var sp: Dictionary = Data.spell("detect_magic")
	check(eng.action_cast_seconds(action(wz, "ritq:detect_magic"), sp) == eng.cast_seconds(sp), "TCoE 77: the quick ritual takes the spell's normal casting time")
	check(eng.action_cast_seconds(action(wz, "rit:detect_magic"), sp) == eng.cast_seconds(sp) + 600, "PHB 201: the ordinary ritual still takes 10 minutes longer")

# ---------------------------------------------------------------- multiclass spellcasting (PHB p.164)

func _mc_slots() -> void:
	print("== Multiclass spell slots (PHB 164, TCoE 9)")
	check(Rules.spell_slots(PF.sheet("wizard", 1)).slots == [2], "TCoE 9: Artificer 1 alone: two 1st-level slots")
	check(Rules.spell_slots(PF.sheet("wizard", 2)).slots == [3], "TCoE 9: artificer levels count half, rounded up: Artificer 1 / Wizard 1 is caster level 2 (three 1st-level slots)")
	check(Rules.spell_slots(PF.sheet("wizard", 3)).slots == [4, 2], "PHB 165: Artificer 1 / Wizard 2 is caster level 3 (4 and 2)")
	var s5: Dictionary = Rules.spell_slots(PF.sheet("wizard", 5))
	check(int(s5.caster_level) == 5 and s5.slots == [4, 3, 2], "PHB 165: Artificer 1 / Wizard 4 is caster level 5: 3rd-level slots (4, 3, 2)")
	board()
	var wz := pc("wizard", Vector2i(5, 5), 5)
	check(wz.slots_max.slice(0, 3) == [4, 3, 2] and wz.slots_max.slice(3).all(func(x): return int(x) == 0), "the combatant has those slots %s" % str(wz.slots_max))

func _mc_spells() -> void:
	print("== Multiclass: spells by class level (PHB 164)")
	var sh: Dictionary = PF.sheet("wizard", 5, {"wizard": {"spellbook": SCRIBE_BOOK + ["scorching_ray", "fireball"]}})
	var wiz: Dictionary = {}
	var art: Dictionary = {}
	for k in sh.classes:
		if str(k.id) == "wizard": wiz = k
		if str(k.id) == "artificer": art = k
	check(Rules.max_spell_level_for(wiz) == 2 and Rules.max_spell_level_for(art) == 1, "PHB 164: spells known and prepared go by each class's own level: 2nd for Wizard 4, 1st for Artificer 1")
	var pool: Array = []
	for i in Rules.prepare_info(sh):
		if str(i["class"]) == "wizard":
			pool = i.pool
	check("scorching_ray" in pool and not "fireball" in pool, "PHB 164: no 3rd-level wizard spell to prepare, even with 3rd-level slots and Fireball in the book")
	check(Rules.prepare_problem(sh, {"wizard": ["fireball"]}) != "", "PHB 164: preparing Fireball is refused")
	sh.coins = {"gp": 500}
	var scroll: Dictionary = {}
	for it in Data.items.values():
		if it.has("scroll"):
			scroll = Inventory.add(sh, str(it.id), 1, {"spell": "lightning_bolt"})
			break
	check(Inventory.copy_problem(sh, sh, scroll, false) != "", "PHB 114, 164: a 3rd-level spell can't be copied into the book yet (%s)" % Inventory.copy_problem(sh, sh, scroll, false))
	board()
	var wz := scribe(5, SCRIBE_BOOK)
	var t := dummy(Vector2i(10, 5))
	var ally := pc("rogue", Vector2i(6, 5))
	PF.fight(eng, wz)
	check(3 in action(wz, "sp:magic_missile").get("slots", []), "PHB 165: the 3rd-level slots can cast a lower-level wizard spell")
	PF.all_dice(1)
	check(lost(t, func(): cast(wz, "magic_missile", [t], {"slot": 3})) == 10, "PHB 257, 165: Magic Missile at 3rd level: five darts (1d4 + 1 = 2 each)")
	PF.give_turn(eng, wz)
	ally.hp = 1
	cast(wz, "cure_wounds", [ally], {"slot": 3})
	check(int(ally.hp) == 1 + 3 + int(wz.mods.int), "PHB 230, 165: an artificer's Cure Wounds with a 3rd-level slot: 3d8 + INT (%d)" % (int(ally.hp) - 1))
	PF.real_dice()

func _arcane_recovery() -> void:
	print("== Arcane Recovery: wizard levels only (PHB 115, 164)")
	board()
	var wz := pc("wizard", Vector2i(5, 5), 3)
	wz.slots_used[0] = 2
	eng.short_rest()
	check(int(wz.get("arcane_budget", 0)) == 1, "PHB 115: half the wizard level, rounded up: Wizard 2 recovers 1 level of slots (not 2 for character level 3)")
	check(usable(wz, "arcane_rec_1"), "PHB 115: after a short rest, a 1st-level slot can be recovered")
	eng.execute(wz.id, "arcane_rec_1", {})
	check(eng.slots_free(wz, 1) == 3 and not usable(wz, "arcane_rec_1"), "PHB 115: one slot back, and the budget is used up")
	wz.slots_used[0] = 2
	eng.short_rest()
	check(not usable(wz, "arcane_rec_1"), "PHB 115: once a day: not after the next short rest")
	eng.long_rest()
	wz.slots_used[0] = 1
	eng.short_rest()
	check(usable(wz, "arcane_rec_1"), "PHB 115: back after a long rest")
	board()
	wz = pc("wizard", Vector2i(5, 5), 5)
	wz.slots_used[0] = 2
	wz.slots_used[1] = 1
	wz.slots_used[2] = 1
	eng.short_rest()
	check(int(wz.get("arcane_budget", 0)) == 2, "PHB 115: Wizard 4 recovers 2 levels of slots")
	check(action(wz, "arcane_rec_3").is_empty(), "PHB 115: not a 3rd-level slot (more than the 2 levels)")
	check(usable(wz, "arcane_rec_2") and usable(wz, "arcane_rec_1"), "PHB 115: a 2nd-level slot, or 1st-level ones")
	eng.execute(wz.id, "arcane_rec_1", {})
	check(action(wz, "arcane_rec_2").is_empty() and usable(wz, "arcane_rec_1"), "PHB 115: after a 1st-level slot, 1 level is left")
	eng.execute(wz.id, "arcane_rec_1", {})
	check(eng.slots_free(wz, 1) == 4 and action(wz, "arcane_rec_1").is_empty(), "PHB 115: two 1st-level slots back, combined level 2")
	board()
	wz = pc("wizard", Vector2i(5, 5), 3)
	wz.slots_used[0] = 2
	eng.short_rest()
	dummy(Vector2i(20, 14))
	PF.fight(eng, wz)
	check(action(wz, "arcane_rec_1").is_empty(), "PHB 115: it is chosen as the short rest ends, not in the next fight")

# ---------------------------------------------------------------- Cunning Action (PHB p.96)

func _cunning_action() -> void:
	print("== Rogue: Cunning Action (PHB 96)")
	board()
	var r1 := pc("rogue", Vector2i(5, 5), 1)
	check(action(r1, "b_dash").is_empty() and action(r1, "b_disengage").is_empty() and action(r1, "b_hide").is_empty(), "PHB 96: not at level 1")
	board()
	var r := pc("rogue", Vector2i(5, 5), 2)
	var orc := dummy(Vector2i(6, 5))
	PF.fight(eng, r)
	for aid in ["b_dash", "b_disengage", "b_hide"]:
		check(str(action(r, aid).get("cost", "")) == "bonus", "PHB 96: %s is a bonus action" % aid.substr(2).capitalize())
	var m0: int = eng.move_left(r)
	check(eng.execute(r.id, "b_dash", {}) and eng.move_left(r) == m0 + 30, "PHB 96, 192: Dash as a bonus action: 30 ft more movement (%d -> %d)" % [m0, eng.move_left(r)])
	check(int(r.turn.action) == 1 and int(r.turn.bonus) == 0, "PHB 96: the action is still there")
	check(not eng.execute(r.id, "b_disengage", {}), "PHB 189: one bonus action a turn")
	PF.give_turn(eng, r)
	check(eng.execute(r.id, "b_disengage", {}) and bool(r.turn.get("disengaged", false)), "PHB 96: Disengage as a bonus action")
	var hp0: int = int(r.hp)
	PF.d20([], 19)
	eng.move(r, Vector2i(3, 5))
	PF.real_dice()
	check(int(r.hp) == hp0 and eng.can_react(orc), "PHB 192: leaving the orc's reach provokes no opportunity attack")
	board()
	r = pc("rogue", Vector2i(5, 5), 2)
	orc = dummy(Vector2i(9, 5))
	wall_col(7)
	PF.fight(eng, r)
	PF.d20([], 10)
	check(eng.execute(r.id, "b_hide", {}) and bool(r.get("hidden", false)), "PHB 96, 177: Hide as a bonus action, out of the orc's sight (Stealth 10 + 7 beats its passive Perception)")
	PF.real_dice()
	check(int(r.turn.action) == 1, "PHB 96: and the action is still there")
