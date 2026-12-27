extends Node
## Headless: the map stage (3D plan chat 5). The battle screen reaches the map only through MapStage: battle.gd
## holds no map view, camera or pixel sizes; the flat stage answers in squares and screen pixels; and the battle
## screen keeps working on a stage that draws nothing (so another stage can be built one part at a time).

const MapStage := preload("res://scripts/ui/map_stage.gd")

var errors := 0
var b

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func near(a: Vector2, c: Vector2, tol := 0.001) -> bool:
	return a.distance_to(c) <= tol

func _ready() -> void:
	# battle.gd keeps to the interface.
	var src := FileAccess.get_file_as_string("res://scripts/ui/battle.gd")
	var code: PackedStringArray = []
	for line in src.split("\n"):
		code.append(line.get_slice("#", 0))   # comments (and the tail of a line with a colour code) don't count
	var body := "\n".join(code)
	for word in ["map_view", "Camera2D", "CELL", "tokens_root", "fx_root", "get_global_mouse_position", "get_canvas_transform", "token.gd", "stage.cam", "stage.tokens", "stage.walks"]:
		var re := RegEx.create_from_string("\\b" + word.replace(".", "\\."))
		check(re.search(body) == null, "battle.gd has no '%s'" % word)
	check(body.count("MapStage2D") == 2, "battle.gd names the flat stage only to load it and make it")
	# The flat stage answers everything the interface asks (but what only a 3D view has, and what the base works out for it).
	var base_src := FileAccess.get_file_as_string("res://scripts/ui/map_stage.gd")
	var flat_src := FileAccess.get_file_as_string("res://scripts/ui/map_stage_2d.gd")
	var fn := RegEx.create_from_string("(?m)^func ([a-z][a-z_0-9]*)\\(")
	var missing: Array = []
	for m in fn.search_all(base_src):
		var name := m.get_string(1)
		if not name in ["turn", "turn_about", "tilt", "north_up", "quality_word", "is_3d", "set_quality", "set_low_walls", "creature_at", "pointer_creature", "square_rect", "drag", "view_moved"] and not flat_src.contains("\nfunc %s(" % name):
			missing.append(name)
	check(missing.is_empty(), "the flat stage has every function of the interface %s" % str(missing))

	Session.start_offline("Tester", 30, 20)
	var y := 4
	for ch0 in CharacterStore.premades().slice(0, 3):
		Session.add_character(ch0.duplicate(true), 1, Vector2i(5, y))
		y += 2
	Session.add_monster("goblin", Vector2i(12, 6))
	var ids: Array = Session.state.combatants.keys()
	b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().process_frame
	await get_tree().process_frame
	var st: MapStage = b.stage
	var vp: Vector2 = b.get_viewport_rect().size

	# Places in squares, screen positions in pixels.
	check(st.map_view.marks == st.marks, "the map draws from the stage's marks")
	st.center_on(Vector2(10.5, 7.5))
	check(near(st.to_screen(Vector2(10.5, 7.5)), vp * 0.5), "center_on puts the point in the middle of the screen")
	for z in [0.5, 1.0, 2.0]:
		st.set_zoom(z)
		var p := Vector2(3.25, 11.75)
		check(near(st.point_at(st.to_screen(p)), p), "screen and map agree at zoom %s" % z)
		check(near(st.to_screen(Vector2(11.5, 7.5)) - st.to_screen(Vector2(10.5, 7.5)), Vector2(64.0 * z, 0)), "a square is %d pixels across at zoom %s" % [int(64 * z), z])
	st.set_zoom(1.0)
	var before := st.to_screen(Vector2(10.5, 7.5))
	st.pan(Vector2(40, -25))
	check(near(st.to_screen(Vector2(10.5, 7.5)), before - Vector2(40, -25)), "pan slides the view by screen pixels")
	var held := Vector2(300, 200)
	var under := st.point_at(held)
	st.zoom_about(1.5, held)
	check(near(st.point_at(held), under), "zoom_about keeps the point under the fingers")
	st.turn(0.3)
	st.tilt(0.3)
	st.north_up()
	check(near(st.point_at(held), under), "the flat map ignores turning and tilting")

	# Creatures.
	var a: String = str(ids[0])
	var ca: Dictionary = Session.vengine.C(a)
	check(st.creature_ids().size() == ids.size() and st.has_creature(a) and not st.has_creature("nobody"), "every creature has a piece")
	check(near(st.creature_spot(a), Vector2(ca.pos)) and near(st.creature_center(a), Vector2(ca.pos) + Vector2(0.5, 0.5)), "a piece stands on its creature's square")
	check(st.creature_shown(a) and st.creature_data(a).get("id", "") == a, "it is shown and knows its creature")
	check(st.on_creature(a, st.to_screen(st.creature_center(a))) and not st.on_creature(a, st.to_screen(st.creature_center(a) + Vector2(1, 0))), "a screen point finds the piece under it")
	st.walk(a, [ca.pos + Vector2i(1, 0), ca.pos + Vector2i(2, 0), ca.pos + Vector2i(2, 1)], 0.05)
	check(st.walking() and st.is_walking(a), "it starts walking")
	st.step_walks(0.075)
	check(near(st.creature_spot(a), Vector2(ca.pos) + Vector2(1.5, 0)), "part way along after a square and a half")
	st.shift(Vector2i(4, 0))
	check(near(st.creature_spot(a), Vector2(ca.pos) + Vector2(5.5, 0)), "a map shift carries it along")
	st.shift(Vector2i(-4, 0))
	for i in 10:
		st.step_walks(0.05)
	check(not st.walking() and near(st.creature_spot(a), Vector2(ca.pos + Vector2i(2, 1))), "and arrives")
	st.place_creature(a, Vector2(ca.pos))
	st.restack(func(c: Dictionary): return 5 if c.id == a else 1)
	check(st.tokens[a].get_index() == st.tokens_root.get_child_count() - 1, "restack draws the highest rank last (on top)")
	st.restack(func(c: Dictionary): return 0 if c.id == a else 1)
	check(st.tokens[a].get_index() == 0, "and the lowest first")
	st.mark_creature(a, true, true)
	st.set_targetable(a, true)
	check(st.tokens[a].is_current and st.tokens[a].is_selected and st.tokens[a].is_targetable, "turn, selection and target marks reach the piece")
	st.remove_creature(a)
	check(not st.has_creature(a) and not st.creature_shown(a), "a piece can be taken away")
	b._sync_tokens([])
	check(st.has_creature(a), "and the battle screen puts it back")

	# Marks, numbers and effects are given in squares.
	b._preview_at(Vector2i(9, 9))
	check(st.marks.hover == Vector2i(9, 9), "the battle screen marks the hovered square")
	var n0: int = st.fx_root.get_child_count()
	st.float_text(Vector2(8, 8), "-7", Color.WHITE, false)
	st.fx_burst(Vector2(8.5, 8.5), Color.WHITE, "fire")
	var num = st.fx_root.get_child(n0)
	check(st.fx_root.get_child_count() > n0 + 1 and num is Label and absf(num.position.y - (8 * 64 - 10)) < 0.01, "a number and a burst appear over the square")
	st.set_goal(Vector2i(7, 3))
	check(st.goal_ring.visible and st.goal_ring.position == Vector2(7.5, 3.5) * 64.0, "the goal ring sits on its square")
	st.set_goal(Vector2i(-1, -1))
	check(not st.goal_ring.visible, "and goes away")

	# The battle screen on a stage that draws nothing: it still takes input, states and events.
	var blank: MapStage = MapStage.new()
	st.queue_free()
	b.stage = blank
	b.add_child(blank)
	b.move_child(blank, 0)
	await get_tree().process_frame
	var path: Array = []
	for i in 4:
		path.append(ca.pos + Vector2i(i + 1, 0))
	b._on_state([{"t": "move", "cid": a, "path": path}, {"t": "float", "cid": a, "text": "-3", "color": "#ffffff"},
		{"t": "fx", "kind": "slash", "from": ca.pos, "to": ca.pos + Vector2i(1, 0), "color": "#ffffff"},
		{"t": "teleport", "cid": a, "to": ca.pos}, {"t": "log", "text": "stage test line"}])
	b._preview_at(b._cell_under_mouse())
	b._on_left_click(Vector2i(2, 2), false)
	b._center_on(a)
	b._apply_map_shift(Vector2i(1, 0))
	b._apply_map_shift(Vector2i(-1, 0))
	var mm := InputEventMouseMotion.new()
	mm.position = Vector2(400, 300)
	b._unhandled_input(mm)
	var t0 := Time.get_ticks_msec()
	while (b.playing or not b.event_queue.is_empty()) and Time.get_ticks_msec() - t0 < 5000:
		await get_tree().process_frame
	check(not b.playing and b.event_queue.is_empty(), "events play out on a stage that draws nothing")
	check(b.log_rt.get_parsed_text().contains("stage test line"), "and the log still fills")

	print("MAP STAGE DONE errors=%d" % errors)
	get_tree().quit(1 if errors > 0 else 0)
