extends Node
## Combat RAW test plan, chat 17: whole-party fights at each tier. The fixture party at levels 1, 3, 5, 8, 11, 15 and 20
## fights a named encounter and one from EncounterBuilder, each on several fixed dice seeds, the game playing both sides.
## After every turn the board is checked for state the rules don't allow, and the rules log for any line that says a
## rule was skipped. The single rules themselves are the other raw_*_tests'.
## Run: Godot --headless --path . res://tests/raw_party_fights_test.tscn   (exit code 1 on failure)
## One level only: add  -- <level>
##
## Known simplifications, not asserted here:
## - The fights are played by CombatAI on both sides: who wins, and how well either side plays, is not asserted.
## - Questions a player would be asked (reactions set to "ask") answer themselves here; fix_test and the Session tests
##   cover the asking.

const PF = preload("res://tests/helpers/party_fixture.gd")

const LEVELS := [1, 3, 5, 8, 11, 15, 20]
const NAMED := {
	1: ["goblin", "goblin", "goblin"],
	3: ["orc", "orc", "orc", "orc"],
	5: ["troll", "ogre"],
	8: ["young_green_dragon", "ettercap", "ettercap"],
	11: ["mind_flayer", "mind_flayer", "drow_priestess"],
	15: ["beholder", "troll", "troll"],
	20: ["ancient_red_dragon"],
}
const SEEDS := 3
const MAX_TURNS := 600

## Log text that means the engine handed a rule back instead of applying it.
const UNHANDLED := ["no combat automation", "not automated", "dm resolves", "fallback", "simplif", "unhandled", "not implemented", "not supported"]

## Spells on the party's lists that have nothing to resolve on a battle map: utility, disguises, questions and answers.
const NARRATED := ["detect_magic", "find_familiar", "minor_illusion", "mage_hand", "thaumaturgy", "disguise_self", "zone_of_truth", "commune"]

class ErrorWatch extends Logger:
	var hits: Array = []
	func _log_error(_function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_SCRIPT and OS.get_thread_caller_id() == OS.get_main_thread_id():
			hits.append("%s at %s:%d" % [rationale if rationale != "" else code, file.get_file(), line])
	func _log_message(_message: String, _error: bool) -> void:
		pass

var fails := 0
var passes := 0
var errors := ErrorWatch.new()

func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
		print("  ok   ", what)
	else:
		fails += 1
		print("  FAIL ", what)

func _ready() -> void:
	OS.add_logger(errors)
	var only := 0
	for a in OS.get_cmdline_user_args():
		if str(a).is_valid_int():
			only = int(a)
	var t0 := Time.get_ticks_msec()
	if only == 0:
		_modify_memory()
	for lv in LEVELS:
		if only > 0 and lv != only:
			continue
		var t1 := Time.get_ticks_msec()
		print("== level %d" % lv)
		_spell_lists(lv)
		_tier(lv, "named", NAMED[lv])
		_tier(lv, "built", _built(lv))
		print("   (%.1f s)" % ((Time.get_ticks_msec() - t1) / 1000.0))
	OS.remove_logger(errors)
	PF.real_dice()
	Dice.rng.randomize()
	randomize()
	print("raw_party_fights_test: %d passed, %d failed, %.1f s" % [passes, fails, (Time.get_ticks_msec() - t0) / 1000.0])
	get_tree().quit(1 if fails > 0 else 0)

func _built(lv: int) -> Array:
	var party: Array = []
	for i in PF.ROLES.size():
		party.append({"level": lv, "classes": {["wizard", "monk", "paladin", "cleric", "rogue"][i]: lv}})
	var rng := RandomNumberGenerator.new()
	rng.seed = 1700 + lv
	var res: Dictionary = EncounterBuilder.build({"party": party, "difficulty": 1, "terrain": "dungeon", "match_habitat": false,
		"allow_custom": false, "max_monsters": 8}, rng)
	check(not res.picks.is_empty() and str(res.difficulty) in ["easy", "medium", "hard"], "DMG 82: an encounter for five characters of level %d is built (%s)" % [lv, str(res.difficulty)])
	var out: Array = []
	for p in res.picks:
		for n in int(p.count):
			out.append(str(p.mid))
	return out

## Every spell the party brings at this level either resolves in combat or is one with nothing to resolve.
func _spell_lists(lv: int) -> void:
	var eng := PF.engine()
	var party: Dictionary = PF.add_party(eng, lv)
	for role in party:
		var bad: PackedStringArray = []
		for e in party[role].casting:
			for sid in e.get("spells", []) + e.get("at_will", []):
				var sp: Dictionary = Data.spell(str(sid))
				if sp.get("combat", null) is Dictionary or str(sid) in NARRATED or str(sid) in bad:
					continue
				bad.append(str(sid))
		check(bad.is_empty(), "level %d %s: every combat spell it brings is automated%s" % [lv, role, "" if bad.is_empty() else " (not: %s)" % ", ".join(bad)])

## Found by the spell lists: a Trickery domain spell from 9th level that was narration only.
func _modify_memory() -> void:
	print("== Modify Memory")
	var eng := PF.engine()
	var cleric: Dictionary = PF.add_pc(eng, PF.sheet("cleric", 9), Vector2i(3, 3))
	var monk: Dictionary = PF.add_pc(eng, PF.sheet("monk", 9), Vector2i(3, 6))
	var foe: Dictionary = PF.add_mon(eng, "ogre", Vector2i(6, 3))
	foe.max_hp = 400
	foe.hp = 400
	PF.fight(eng, cleric)
	var held := func() -> bool: return foe.effects.any(func(e): return str(e.get("spell", "")) == "modify_memory")
	var cast := func() -> void:
		eng.end_concentration(cleric, true)
		cleric.slots_used.fill(0)
		PF.give_turn(eng, cleric)
		for a in eng.get_actions(cleric):
			if str(a.id) == "sp:modify_memory":
				eng.execute(cleric.id, a.id, {"targets": [foe.id], "cell": foe.pos, "slot": 5})
	foe.save_bonus.wis = 0
	PF.all_dice(3)
	PF.d20([2, 19], 2)
	cast.call()
	check(not held.call(), "PHB 261: Modify Memory's save has advantage against a creature you are fighting")
	foe.save_bonus.wis = -60
	cast.call()
	check(held.call() and eng.has_cond(foe, "charmed"), "PHB 261: a failed WIS save against Modify Memory charms")
	check(eng.is_incapacitated(foe), "PHB 261: a creature under Modify Memory is incapacitated")
	check(str(cleric.conc.get("spell", "")) == "modify_memory", "PHB 261: Modify Memory needs concentration")
	eng.apply_damage(foe, [{"amount": 3, "type": "bludgeoning"}], monk)
	check(not held.call(), "PHB 261: any damage ends Modify Memory")
	cast.call()
	PF.give_turn(eng, cleric)
	cleric.turn.action = 1
	for a in eng.get_actions(cleric):
		if str(a.id) == "sp:sacred_flame":
			eng.execute(cleric.id, a.id, {"targets": [foe.id], "cell": foe.pos})
	check(not held.call(), "PHB 261: being targeted by another spell ends Modify Memory")
	PF.real_dice()

func _tier(lv: int, kind: String, mids: Array) -> void:
	for i in SEEDS:
		_fight(lv, kind, mids, lv * 1000 + (500 if kind == "built" else 0) + i)

func _fight(lv: int, kind: String, mids: Array, seed_: int) -> void:
	PF.real_dice()
	seed(seed_)
	Dice.rng.seed = seed_
	errors.hits.clear()
	var label := "level %d vs %s (%s, seed %d)" % [lv, ", ".join(PackedStringArray(mids)), kind, seed_]
	var eng := PF.engine(40, 24)
	var ai := CombatAI.new(eng)
	var party: Dictionary = PF.add_party(eng, lv, Vector2i(3, 6))
	for p in party.values():
		p.ai = true
	var missing: PackedStringArray = []
	for n in mids.size():
		if Data.monster(str(mids[n])).is_empty():
			missing.append(str(mids[n]))
			continue
		PF.add_mon(eng, str(mids[n]), Vector2i(19 + 5 * (n / 4), 3 + 5 * (n % 4)))
	check(missing.is_empty() and not mids.is_empty(), label + ": every monster is in the data")
	if not missing.is_empty() or mids.is_empty():
		return
	eng.start_combat()
	var wrong := {}      # problem -> the round it was first seen in
	var bad_lines := {}
	var acted := {}
	var turns := 0
	var stuck := 0
	var rounds := 0
	eng.events.clear()
	while eng.s.in_combat and turns < MAX_TURNS:
		rounds = maxi(rounds, int(eng.s.get("round", 0)))
		if eng.side_defeated() != "":
			eng.end_combat()
			break
		var cur: Dictionary = eng.current()
		var serial: int = int(eng.s.get("turn_serial", 0))
		acted[str(cur.id)] = true
		ai.run_turn(cur)
		if eng.s.in_combat and eng.side_defeated() == "" and int(eng.s.get("turn_serial", 0)) == serial:
			eng.end_turn()
			if int(eng.s.get("turn_serial", 0)) == serial:
				stuck += 1
				if stuck > 3:
					wrong["the turn never passes from " + str(cur.name)] = int(eng.s.get("round", 0))
					break
			else:
				stuck = 0
		for ev in eng.events:
			if str(ev.get("t", "")) == "log":
				var low: String = str(ev.text).to_lower()
				for m in UNHANDLED:
					if m in low:
						bad_lines[str(ev.text)] = true
		eng.events.clear()
		for p in _problems(eng):
			if not wrong.has(p):
				wrong[p] = int(eng.s.get("round", 0))
		turns += 1
	check(not eng.s.in_combat or eng.side_defeated() != "", "%s: one side is beaten (%d rounds)" % [label, rounds])
	if eng.s.in_combat:
		for c in eng.all_combatants():
			print("       left: %s team %s hp %d/%d at %s effects %s" % [c.name, c.team, c.hp, c.max_hp, str(c.pos), str(c.effects.map(func(e): return e.get("name", e.get("tag", "?"))))])
		for line in eng.s.log.slice(maxi(0, eng.s.log.size() - 30)):
			print("       | ", line)
	var idle: PackedStringArray = []
	for p in party.values():
		if rounds > 1 and not acted.has(str(p.id)):
			idle.append(str(p.name))
	check(idle.is_empty(), "%s: every party member gets a turn%s" % [label, "" if idle.is_empty() else " (not: %s)" % ", ".join(idle)])
	check(bad_lines.is_empty(), "%s: no rule line is handed back%s" % [label, "" if bad_lines.is_empty() else " (%s)" % " / ".join(PackedStringArray(bad_lines.keys()))])
	var found: PackedStringArray = []
	for p in wrong:
		found.append("%s [round %d]" % [p, wrong[p]])
	check(found.is_empty(), "%s: no illegal state after any turn%s" % [label, "" if found.is_empty() else " (%s)" % " / ".join(found)])
	check(errors.hits.is_empty(), "%s: no script errors%s" % [label, "" if errors.hits.is_empty() else " (%s)" % str(errors.hits[0])])
	if eng.s.in_combat:
		eng.end_combat()
	check(eng.s.get("leg_queue", []).is_empty() and eng.s.get("extra_turns", []).is_empty(), label + ": no legendary action or extra turn is left waiting")

## What the board may never show between two turns.
func _problems(eng: CombatEngine) -> PackedStringArray:
	var out: PackedStringArray = []
	for c in eng.all_combatants():
		var who := str(c.name)
		if c.hp < 0:
			out.append("PHB 197: %s is below 0 hit points" % who)
		if c.hp > c.max_hp:
			out.append("PHB 196: %s has more hit points than its maximum" % who)
		if int(c.get("temp_hp", 0)) < 0:
			out.append("PHB 198: %s has negative temporary hit points" % who)
		for i in c.get("slots_max", []).size():
			if int(c.slots_used[i]) > int(c.slots_max[i]):
				out.append("PHB 201: %s has spent more level %d slots than it has" % [who, i + 1])
		for r in c.get("resources", {}):
			if int(c.resources[r].get("cur", 0)) < 0:
				out.append("%s has overspent %s" % [who, str(r)])
		if not c.conc.is_empty() and (c.hp <= 0 or eng.is_incapacitated(c)):
			out.append("PHB 203: %s concentrates on %s while incapacitated or at 0 hit points" % [who, str(c.conc.get("spell", ""))])
		for e in c.effects:
			if not e.get("conc", false) or str(e.get("src", "")) == "":
				continue
			var src: Dictionary = eng.C(str(e.src))
			if src.is_empty() or str(src.conc.get("spell", "")) != str(e.get("spell", "")):
				out.append("PHB 203: an effect of %s stays on %s after the concentration ended" % [str(e.get("spell", "?")), who])
	return out
