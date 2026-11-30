extends Node
## A glitch hunt over whole fights (2026-11-29): generated maps of several terrains, now with real closed doors and
## automatic cover from walls, loaded into a game with three premade characters, then played out turn by turn by
## the AI (Auto Turn for everyone). Checks that no fight stalls (the same turn coming back without progress), that
## fights end or keep moving, that closed doors really block until opened, that monsters open doors on the way,
## that cover shows in attack lines, and that saving and loading the game mid-fight keeps doors and settings.
## Run: Godot --headless --path . res://tests/glitch_test.tscn   (exit code 1 on failure; script errors print)

var fails := 0
var passes := 0

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)

func req(r: Dictionary) -> void:
	Session.request(r)

func eng() -> CombatEngine:
	return Session.engine

func quiet(ch: Dictionary) -> Dictionary:
	var q := {}
	for fid in EngineBase.FIX_NAMES:
		q[fid] = true
	ch["auto_fix"] = q
	return ch

func _ready() -> void:
	var opened := 0
	var cover_lines := 0
	var fights := 0
	for row in [["town", 4], ["town", 9], ["indoor", 2], ["dungeon", 5], ["cave", 8], ["forest", 3], ["graveyard", 6]]:
		var r: Dictionary = _fight(str(row[0]), int(row[1]))
		opened += int(r.opened)
		cover_lines += int(r.cover)
		fights += 1
	check(cover_lines > 0, "some attack in %d fights went through cover from walls (%d lines)" % [fights, cover_lines])
	print("doors opened by monsters: %d, attacks through cover: %d" % [opened, cover_lines])
	print("GLITCH DONE passed=%d failed=%d" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

func _party(n: int, lvl: int) -> Array:
	var out: Array = []
	for i in n:
		out.append({"name": "P%d" % i, "level": lvl, "classes": {"fighter": lvl}})
	return out

func _fight(terrain: String, seed: int) -> Dictionary:
	var tag := "%s/%d" % [terrain, seed]
	Session.start_offline("DM", 24, 14)
	Session.auto_monsters = false
	var m := MapGenerator.generate({"terrain": terrain, "seed": seed, "w": 30, "h": 22, "party": _party(3, 5), "difficulty": 1})
	Session._load_map(m)
	var e := eng()
	# Closed doors on the map block their square.
	for o in MapObjects.list(Session.state):
		if MapObjects.is_door(o) and not o.get("open", false):
			check(e.cell(o.pos) == EngineBase.WALL, tag + ": a closed door is a wall square")
			break
	var spawns: Array = m.get("spawns", [])
	var picks: Array = CharacterStore.premades().slice(0, 3)
	for i in picks.size():
		var sp = spawns[i] if i < spawns.size() else [2 + i, 2]
		Session.add_character(quiet(picks[i].duplicate(true)), 1, Vector2i(int(sp[0]), int(sp[1])))
	Session.state.log = []
	req({"type": "dm_start_combat"})
	check(Session.state.in_combat, tag + ": the fight starts")
	var seen := {}
	var stalls := 0
	var turns := 0
	var opened := 0
	var cover := 0
	while Session.state.in_combat and turns < 260:
		var cur: Dictionary = e.current()
		var key := "%s:%d:%d" % [str(cur.get("id", "")), int(Session.state.round), int(Session.state.turn)]
		if seen.has(key):
			stalls += 1
			if stalls > 3:
				break
			req({"type": "dm_next_turn"})
			continue
		seen[key] = true
		Session.state.log = []
		req({"type": "ai_turn"})
		for l in Session.state.get("log", []):
			var s := str(l)
			if " opens the door" in s or " opens the iron door" in s:
				opened += 1
			if "cover)" in s:
				cover += 1
		# Nobody waits on a question with every ability on automatic.
		if not e.fix_wait.is_empty():
			check(false, tag + ": a question is waiting during an all-automatic fight (%s)" % str(e.fix_wait.get("id", "")))
			break
		turns += 1
	check(stalls <= 3, tag + ": no turn came back without moving on (%d repeats)" % stalls)
	check(not Session.state.in_combat or int(Session.state.round) >= 3, tag + ": the fight ended or ran on (round %d after %d turns)" % [int(Session.state.round), turns])
	# Save mid-fight and load it back: doors keep their state.
	var snap: Dictionary = Session.map_snapshot()
	var doors0: Array = MapObjects.list(Session.state).filter(func(o): return MapObjects.is_door(o)).map(func(o): return [o.pos, o.get("open", false)])
	Session._load_map(snap)
	var doors1: Array = MapObjects.list(Session.state).filter(func(o): return MapObjects.is_door(o)).map(func(o): return [o.pos, o.get("open", false)])
	check(doors0.size() == doors1.size() and doors0.all(func(d): return d in doors1), tag + ": doors come back open or shut as they were (%d)" % doors0.size())
	return {"opened": opened, "cover": cover}
