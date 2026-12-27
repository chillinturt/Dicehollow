extends Node
## Headless: walks on the battle screen. Outside a fight a party walks together, at a quick shared pace that caps a
## long trip's time, and a map shift (endless ground growing) in the middle of a walk moves the walk with it, so no
## token jumps off to its old squares.

var errors := 0

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func _ready() -> void:
	Session.start_offline("Tester", 60, 20)
	var ids: Array = []
	var y := 2
	for ch0 in CharacterStore.premades().slice(0, 4):
		var ch: Dictionary = ch0.duplicate(true)
		Session.add_character(ch, 1, Vector2i(3, y))
		y += 2
	for c in Session.state.combatants.values():
		ids.append(str(c.id))
	var b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().process_frame
	await get_tree().process_frame
	check(not Session.vstate.get("in_combat", false), "out of combat")
	# Everyone walks 40 squares east: one batch of move events, as a party walk sends.
	var evs: Array = []
	var starts := {}
	for id in ids:
		var c: Dictionary = Session.vengine.C(id)
		var p: Array = []
		for i in 41:
			p.append(c.pos + Vector2i(i, 0))
		starts[id] = c.pos
		b.stage.tokens[id].position = Vector2(c.pos) * b.stage.CELL
		evs.append({"t": "move", "cid": id, "path": p})
	var t0 := Time.get_ticks_msec()
	b._on_state(evs)
	await get_tree().process_frame
	check(b.stage.walks.size() == ids.size(), "the whole party walks at once (%d of %d)" % [b.stage.walks.size(), ids.size()])
	await get_tree().create_timer(0.4).timeout
	var a: String = ids[0]
	var before: float = b.stage.tokens[a].position.x / b.stage.CELL
	check(before > float(starts[a].x) + 3.0, "walking quickly (%.1f squares in 0.4 s)" % (before - starts[a].x))
	# The endless map grows 10 squares to the west in the middle of the walk.
	b._apply_map_shift(Vector2i(10, 0))
	var worst := 0.0
	var frames := 0
	while not b.stage.walks.is_empty() and frames < 600:
		for id in b.stage.walks:
			var x: float = b.stage.tokens[id].position.x / b.stage.CELL
			# Never back behind where it was (shifted), never past the shifted end.
			worst = maxf(worst, maxf((before + 10.0 - 0.01) - x if id == a else 0.0, x - (float(starts[id].x) + 50.0)))
		await get_tree().process_frame
		frames += 1
	var took := (Time.get_ticks_msec() - t0) / 1000.0
	check(worst <= 0.05, "no token jumps after a map shift mid-walk (worst %.2f squares off)" % worst)
	check(took <= b.TRAVEL_MAX + 0.5, "a 40-square trip takes %.2f s on screen (cap %.1f)" % [took, b.TRAVEL_MAX])
	# In a fight, walks still play one after another.
	Session.state.in_combat = true
	Session.vstate["in_combat"] = true
	var evs2: Array = []
	for id in ids.slice(0, 2):
		var c2: Dictionary = Session.vengine.C(id)
		evs2.append({"t": "move", "cid": id, "path": [c2.pos, c2.pos + Vector2i(1, 0), c2.pos + Vector2i(2, 0)]})
		b.stage.tokens[id].position = Vector2(c2.pos) * b.stage.CELL
	b._on_state(evs2)
	await get_tree().process_frame
	check(b.stage.walks.size() == 1, "in a fight one creature walks at a time")
	while b.playing:
		await get_tree().process_frame
	print("WALK ANIM DONE errors=%d" % errors)
	get_tree().quit()
