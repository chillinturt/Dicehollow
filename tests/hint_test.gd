extends Node
## Polish chat 4, hints: Hints.detect fires each one-line hint the first time its thing happens (a fight, a first
## turn, out of movement, a spell slot spent, a condition, a hero down, a won fight, wounds, a trap found, a job
## done, a level ready, nightfall, someone with work), once, in order, never for creatures that aren't this
## player's; and the roll toast's line (Hints.roll_text). Never touches the player's settings.cfg.
## Run: Godot --headless --path . res://tests/hint_test.tscn   (exit code 1 on failure)

var errors := 0
var passes := 0

func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		errors += 1
		print("  FAIL ", what)

func _ready() -> void:
	Hints._seen_cache = {}
	_detect()
	_roll_text()
	print("HINTS DONE passed=%d failed=%d" % [passes, errors])
	get_tree().quit(1 if errors > 0 else 0)

func ids(due: Array) -> Array:
	return due.map(func(d): return str(d[0]))

## Show everything due (as the card would: each one marked seen as it shows).
func shown(due: Array) -> Array:
	for d in due:
		Hints.mark(str(d[0]), false)
	return ids(due)

func _detect() -> void:
	print("== detect")
	var state := EngineBase.new_state(20, 14)
	var eng := CombatEngine.new(state)
	var st: Array = CharacterStore.starters()
	var hero: Dictionary = CombatantFactory.from_character(eng.new_id("p"), st[3], 1)   # the wizard
	hero.pos = Vector2i(2, 2)
	hero.owner = 1
	state.combatants[hero.id] = hero
	var other: Dictionary = CombatantFactory.from_character(eng.new_id("p"), st[0], 1)
	other.pos = Vector2i(2, 5)
	other.owner = 2   # someone else's
	state.combatants[other.id] = other
	var gob: Dictionary = CombatantFactory.from_monster(eng.new_id("m"), "goblin")
	gob.pos = Vector2i(8, 2)
	state.combatants[gob.id] = gob
	var mine := func(c): return int(c.get("owner", 0)) == 1
	var memo := {}
	check(Hints.detect(state, eng, mine, memo, []).is_empty(), "nothing due on a quiet first look")
	check(Hints.text("condition", {"name": "Mira", "cond": "prone"}).begins_with("Mira is prone."), "lines take names")
	check(Hints.TEXT.keys().all(func(k): return k in Hints.ORDER) and Hints.ORDER.all(func(k): return Hints.TEXT.has(k)), "every hint has a place in the order")
	check(Hints.TEXT.values().all(func(t): return not str(t).contains("\n") and str(t).length() <= 120), "each hint is one short line")
	# A fight: both "fight" and (on the hero's turn) "your_turn", fight first.
	state.combatants[gob.id].init_fixed = 1
	eng.start_combat()
	state.order = [hero.id, gob.id, other.id]
	state.turn = 0
	var due := Hints.detect(state, eng, mine, memo, [])
	check(ids(due) == ["fight", "your_turn"], "a fight on my turn: fight, then your turn (%s)" % str(ids(due)))
	shown(due)
	check(Hints.detect(state, eng, mine, memo, []).is_empty(), "once seen, never again")
	# Out of movement.
	hero.turn.moved = eng.move_left(hero)
	check(ids(Hints.detect(state, eng, mine, memo, [])) == ["no_move"], "out of movement on my turn")
	check(Hints.detect(state, eng, mine, memo, [], {"no_move": true}).is_empty(), "a hint already queued isn't due twice")
	Hints.mark("no_move", false)
	# A spell slot spent.
	if hero.slots_used.size() > 0:
		hero.slots_used[0] = int(hero.slots_used[0]) + 1
	check(ids(Hints.detect(state, eng, mine, memo, [])) == ["slot"], "a spell slot spent")
	Hints.mark("slot", false)
	# A condition, named.
	hero.effects.append({"cond": "frightened", "src": "test"})
	due = Hints.detect(state, eng, mine, memo, [])
	check(ids(due) == ["condition"] and str(due[0][1].cond) == "frightened" and str(due[0][1].name) == str(hero.name), "a condition, with who and what")
	Hints.mark("condition", false)
	# Someone else's hero going down: not my hint. Mine: yes.
	other.hp = 0
	check(Hints.detect(state, eng, mine, memo, []).is_empty(), "another player's hero down: not mine to hear about")
	hero.hp = 0
	due = Hints.detect(state, eng, mine, memo, [])
	check(ids(due) == ["down"] and str(due[0][1].name) == str(hero.name), "my hero down")
	Hints.mark("down", false)
	hero.hp = 2
	other.hp = 10
	# The fight is won: bodies to search, and wounds.
	gob.hp = 0
	gob.dead = true
	eng.end_combat()
	due = Hints.detect(state, eng, mine, memo, [])
	check(ids(due) == ["loot", "hurt"], "won, and hurt: loot, then rest (%s)" % str(ids(due)))
	shown(due)
	# A trap found.
	var trap := MapObjects.make("trap", Vector2i(5, 5), EngineBase.FLOOR, {"trap": "pit", "armed": true, "found": false})
	MapObjects.place(eng, trap)
	check(Hints.detect(state, eng, mine, memo, []).is_empty(), "a hidden trap: nothing")
	MapObjects.list(state)[-1].found = true
	check(ids(Hints.detect(state, eng, mine, memo, [])) == ["trap"], "a trap found")
	Hints.mark("trap", false)
	# A job done.
	Quests.list(state).append({"id": "q1", "title": "Test", "kind": "custom", "status": "active", "target": {"kind": "manual"}})
	check(Hints.detect(state, eng, mine, memo, []).is_empty(), "a job under way: nothing")
	Quests.list(state)[0].status = "ready"
	check(ids(Hints.detect(state, eng, mine, memo, [])) == ["quest_ready"], "a job done")
	Hints.mark("quest_ready", false)
	# A level ready: from the server's log line, with the hero's name.
	due = Hints.detect(state, eng, mine, memo, [{"t": "log", "text": "[color=#ffd166][b]⬆ Mira Quickwick can level up![/b] (300 XP)[/color]"}])
	check(ids(due) == ["level"] and str(due[0][1].name) == "Mira Quickwick", "a level ready, named (%s)" % str(due))
	Hints.mark("level", false)
	# Nightfall (the calendar).
	state.cal = GameCalendar.fresh(state, true)
	check(Hints.detect(state, eng, mine, memo, []).is_empty(), "the calendar starts by day: nothing")
	state.clock = int(state.get("clock", 0)) + GameCalendar.rounds_until_hour(state, 20) + 1
	check(ids(Hints.detect(state, eng, mine, memo, [])) == ["night"], "night falls (%s)" % GameCalendar.time_text(state))
	Hints.mark("night", false)
	# Someone with work: only in an Adventure, near my heroes.
	check(not Hints.detect(state, eng, mine, memo, []).any(func(d): return d[0] == "talk"), "no talk hint outside an Adventure")
	# Hints off: Hints.reset forgets (in memory here).
	Hints.reset(false)
	check(not Hints.was_seen("fight"), "reset: every hint can come again")
	Hints._seen_cache = {}

func _roll_text() -> void:
	print("== roll toast")
	var e := {"t": "dice", "label": "Longsword · AC 15", "dice": [{"s": 20, "v": 14}], "mod": 5, "total": 19, "result": "HIT", "kind": "d20"}
	check(Hints.roll_text(e) == "Longsword: d20 14 + 5 = 19 vs AC 15: Hit", "an attack (%s)" % Hints.roll_text(e))
	e = {"label": "DEX save · DC 13", "dice": [{"s": 20, "v": 4, "off": true}, {"s": 20, "v": 9}], "mod": -1, "total": 8, "result": "FAIL", "kind": "d20"}
	check(Hints.roll_text(e) == "DEX save: d20 9 - 1 = 8 vs DC 13: Fail", "a save with disadvantage keeps the right die (%s)" % Hints.roll_text(e))
	e = {"label": "Thieves' tools", "dice": [{"s": 20, "v": 12}], "mod": 0, "total": 12, "result": "SUCCESS", "kind": "d20"}
	check(Hints.roll_text(e) == "Thieves' tools: d20 12: Success", "no bonus, no DC shown (%s)" % Hints.roll_text(e))
	e = {"label": "Rapier · AC 13", "dice": [{"s": 20, "v": 20}], "mod": 5, "total": 25, "result": "CRIT", "kind": "d20"}
	check(Hints.roll_text(e).ends_with("Critical hit!") and Hints.nat20(e), "a natural 20: a critical hit, and a big moment")
	check(not Hints.nat20({"dice": [{"s": 20, "v": 20, "off": true}, {"s": 20, "v": 3}]}), "a 20 not kept isn't a natural 20")
	check(Hints.roll_text({"label": "Damage", "dice": [{"s": 8, "v": 5}], "mod": 3, "total": 8, "kind": "damage"}) == "", "no toast for damage")
	check(Hints.roll_text({"label": "Initiative", "dice": [{"s": 20, "v": 11}], "mod": 2, "total": 13, "kind": "init"}) == "", "nor initiative")
