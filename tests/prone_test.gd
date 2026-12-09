extends Node
## Dropping prone on purpose (PHB p.190-191): free, no speed used, on your turn; standing costs half your speed.
## Run: Godot --headless --path . res://tests/prone_test.tscn  (exit code 1 on failure)

var eng: CombatEngine
var errors := 0

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func _ready() -> void:
	var st = EngineBase.new_state(20, 10)
	eng = CombatEngine.new(st)
	var g = CombatantFactory.from_monster(eng.new_id("m"), "guard")
	g.team = "party"
	g.pos = Vector2i(2, 5)
	st.combatants[g.id] = g
	var gob = CombatantFactory.from_monster(eng.new_id("m"), "goblin")
	gob.team = "enemy"
	gob.pos = Vector2i(10, 5)
	st.combatants[gob.id] = gob
	eng.start_combat()
	eng.s.turn = eng.s.order.find(g.id)
	eng.begin_turn(g)

	var a: Dictionary = eng.find_action(g, "drop_prone")
	check(not a.is_empty() and a.enabled, "Drop Prone is offered on your turn")
	check(eng.find_action(g, "stand").is_empty(), "Stand Up is not offered while standing")
	var left0: int = eng.move_left(g)
	var acts0: int = int(g.turn.get("actions", 0))
	eng.execute(g.id, "drop_prone", {})
	check(eng.has_cond(g, "prone"), "the guard is prone")
	check(eng.move_left(g) == left0, "dropping prone used no movement")
	check(int(g.turn.get("actions", 0)) == acts0, "and no action")
	check(eng.find_action(g, "drop_prone").is_empty(), "Drop Prone is gone while prone")
	var sa: Dictionary = eng.find_action(g, "stand")
	check(not sa.is_empty() and sa.enabled, "Stand Up is offered")
	eng.execute(g.id, "stand", {})
	check(not eng.has_cond(g, "prone"), "stood up")
	check(eng.move_left(g) == left0 - eng.stand_cost(g), "standing cost half speed")

	eng.s.turn = eng.s.order.find(gob.id)
	eng.begin_turn(gob)
	var ga: Dictionary = eng.find_action(g, "drop_prone")
	check(not ga.is_empty() and not ga.enabled, "not on someone else's turn")

	g.hp = 0
	check(eng.find_action(g, "drop_prone").is_empty(), "a downed creature isn't offered it")

	print("prone_test: %d error(s)" % errors)
	get_tree().quit(1 if errors > 0 else 0)
