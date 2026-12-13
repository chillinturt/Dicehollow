extends Node
## Squeezing into a smaller space (PHB p.192): a creature fits a space big enough for one a size smaller (a Large
## horse through a 5-ft stable door). There each foot costs an extra foot, it attacks and makes Dexterity saves at
## disadvantage, and attacks against it have advantage.
## Run: Godot --headless --path . res://tests/squeeze_test.tscn  (exit code 1 on failure)

var eng: CombatEngine
var errors := 0

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func add_mon(mid: String, team: String, at: Vector2i) -> Dictionary:
	var c = CombatantFactory.from_monster(eng.new_id("m"), mid)
	c.team = team
	c.pos = at
	eng.s.combatants[c.id] = c
	return c

func _ready() -> void:
	var st = EngineBase.new_state(20, 14)
	eng = CombatEngine.new(st)
	# A stable: walls around x 3..9, y 2..7, floor inside, one 5-ft door in the south wall at (6, 7).
	for x in range(3, 10):
		for y in range(2, 8):
			if x == 3 or x == 9 or y == 2 or y == 7:
				eng.set_cell(Vector2i(x, y), EngineBase.WALL)
	var door := Vector2i(6, 7)
	eng.set_cell(door, EngineBase.FLOOR)

	print("== out of a fight: the horse leaves its stable")
	var horse := add_mon("riding_horse", "party", Vector2i(5, 4))
	var guard := add_mon("guard", "party", Vector2i(12, 10))
	check(int(horse.sz) == 2 and eng.occupied_cells(horse).size() == 4 and not eng.squeezed(horse), "a riding horse is Large: four squares, not squeezing")
	check(eng.reachable(horse, 9999).has(Vector2i(6, 10)), "the yard outside is reachable through the 5-ft door")
	check(eng.move(horse, door), "it walks into the doorway")
	check(horse.pos == door and eng.squeezed(horse), "and is squeezing there")
	check(eng.occupied_cells(horse) == [door], "taking up the one square of the doorway")
	check(eng.creature_at(door).get("id", "") == horse.id and eng.creature_at(door + Vector2i(1, 0)).is_empty(), "it stands in the doorway, not in the wall beside it")
	check(eng.move(horse, Vector2i(6, 10)), "it walks on into the yard")
	check(not eng.squeezed(horse) and eng.occupied_cells(horse).size() == 4, "and has its full space back")
	check(eng.move(horse, Vector2i(5, 4)) and horse.pos == Vector2i(5, 4), "and back inside")
	var gr: Dictionary = eng.reachable(guard, 9999)
	check(not gr.get(door, {}).get("squeeze", false), "a Medium guard never squeezes")

	print("== a rider goes through with its mount")
	eng.move(guard, Vector2i(6, 9))
	horse.pos = Vector2i(6, 10)
	guard.pos = Vector2i(5, 10)
	eng.mount_up(guard, horse)
	check(eng.mount_of(guard).get("id", "") == horse.id, "the guard is in the saddle")
	check(eng.move(guard, Vector2i(5, 4)) and horse.pos == Vector2i(5, 4) and guard.pos == horse.pos, "and rides in through the door")
	eng.move(guard, door)
	check(horse.pos == door and eng.squeezed(horse) and not eng.squeezed(guard), "in the doorway the horse squeezes; its Medium rider doesn't")
	check(eng.occupied_cells(guard) == [door], "the rider shares the mount's squeezed space")
	eng.move(guard, Vector2i(6, 10))
	eng.dismount(guard, Vector2i(12, 10))

	print("== in a fight: double cost and the penalties")
	horse.pos = Vector2i(6, 5)
	guard.pos = Vector2i(15, 12)
	var gob := add_mon("goblin", "enemy", Vector2i(5, 8))
	eng.start_combat()
	eng.s.turn = eng.s.order.find(horse.id)
	eng.begin_turn(horse)
	var r: Dictionary = eng.reachable(horse, 9999)
	# (6,6): its far side is in the wall, so it squeezes (10); the doorway (10); (6,8) is open again (5).
	check(int(r.get(Vector2i(6, 6), {}).get("cost", -1)) == 10 and r[Vector2i(6, 6)].get("squeeze", false), "pressing up to the door already squeezes: 10 ft")
	check(int(r.get(door, {}).get("cost", -1)) == 20, "the doorway costs another 10 ft")
	check(int(r.get(Vector2i(6, 8), {}).get("cost", -1)) == 25 and not r[Vector2i(6, 8)].get("squeeze", false), "open ground past it costs 5 ft again")
	check(eng.attack_advantage(gob, horse, true) == 0 and eng.attack_advantage(horse, gob, true) == 0, "with room, attacks are straight both ways")
	var moved0: int = int(horse.turn.get("moved", 0))
	check(eng.move(horse, door) and int(horse.turn.moved) - moved0 == 20, "moving into the doorway spends 20 ft")
	check(eng.attack_advantage(gob, horse, true) == 1, "attacks against the squeezing horse have advantage")
	check(eng.attack_advantage(horse, gob, true) == -1, "its own attacks have disadvantage")
	var plain := 0
	var tight := 0
	for i in 400:
		if eng.saving_throw(horse, "dex", 12, {}):
			tight += 1
	horse.pos = Vector2i(6, 10)
	for i in 400:
		if eng.saving_throw(horse, "dex", 12, {}):
			plain += 1
	check(tight < plain - 40, "Dexterity saves are at disadvantage while squeezing (%d vs %d of 400)" % [tight, plain])

	print("== a hostile creature in the gap still blocks it")
	# (A Small goblin wouldn't do: a Large creature may move through the space of one two sizes smaller.)
	horse.pos = Vector2i(6, 5)
	gob.pos = Vector2i(16, 2)
	var orc := add_mon("orc", "enemy", door)
	var rb: Dictionary = eng.reachable(horse, 9999)
	check(eng.size_rank(orc) == 2 and not rb.has(door) and not rb.has(Vector2i(6, 10)), "no squeezing past an orc holding the door")

	print("squeeze_test: %d error(s)" % errors)
	get_tree().quit(1 if errors > 0 else 0)
