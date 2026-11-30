extends Node
## Headless: the battle map's touch gestures (phones / tablets). Events go through the real viewport (push_input),
## so a finger on the HUD is taken by the GUI just as on a device.
## Run: --headless --path . res://tests/touch_test.tscn

var fails := 0
var b: Node

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

func _ready() -> void:
	Session.start_offline("Tester", 30, 20)
	var ch: Dictionary = CharacterStore.premades()[0].duplicate(true)
	var no_q := {}
	for fid in EngineBase.FIX_NAMES:
		no_q[fid] = true
	ch["auto_fix"] = no_q
	Session.add_character(ch, 1, Vector2i(10, 10))
	Session.add_monster("goblin", Vector2i(26, 17))
	b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await _frames(3)
	var pc: Dictionary = Session.state.combatants.values().filter(func(c): return c.kind == "pc")[0]
	b.control_cid = pc.id
	b.selected_cid = pc.id
	b._refresh_ui()
	await _frames(2)
	b.cam.position = Vector2(10.5, 10.5) * b.CELL
	b.cam.zoom = Vector2.ONE
	await _frames(2)

	# == pan: one finger drags the map; nobody moves.
	var start := _screen_of(Vector2i(12, 10))
	var cam0: Vector2 = b.cam.position
	_touch(0, start, true)
	check(b.touches.size() == 1, "a finger on the map reaches the map")
	for i in 10:
		_drag(0, start + Vector2(-10 * (i + 1), 0), Vector2(-10, 0))
	_touch(0, start + Vector2(-100, 0), false)
	await _frames(2)
	check(absf(b.cam.position.x - (cam0.x + 100.0)) < 1.0, "dragging 100 px left pans the camera 100 px (%.1f)" % (b.cam.position.x - cam0.x))
	check(Session.engine.C(pc.id).pos == Vector2i(10, 10), "a drag doesn't move the character")
	check(b.touches.is_empty(), "lifted finger forgotten")

	# == small wobble still counts as a tap (out of combat: walks straight there).
	b.cam.position = Vector2(10.5, 10.5) * b.CELL
	await _frames(2)
	var dest := Vector2i(12, 10)
	var p := _screen_of(dest)
	_touch(0, p, true)
	_drag(0, p + Vector2(4, 3), Vector2(4, 3))
	_touch(0, p + Vector2(4, 3), false)
	await _frames(2)
	check(Session.engine.C(pc.id).pos == dest, "a tap (with a little wobble) walks there out of combat (at %s)" % str(Session.engine.C(pc.id).pos))

	# == pinch: two fingers spread apart zoom in around the point between them.
	b.cam.zoom = Vector2.ONE * 0.6
	await _frames(2)
	var mid := _screen_of(Vector2i(13, 11))
	var world_mid: Vector2 = b._screen_to_world(mid)
	var z0: float = b.cam.zoom.x
	_touch(0, mid + Vector2(-40, 0), true)
	_touch(1, mid + Vector2(40, 0), true)
	for i in 8:
		var d := 40.0 + 10.0 * (i + 1)
		_drag(0, mid + Vector2(-d, 0), Vector2(-10, 0))
		_drag(1, mid + Vector2(d, 0), Vector2(10, 0))
	_touch(0, mid + Vector2(-120, 0), false)
	_touch(1, mid + Vector2(120, 0), false)
	await _frames(2)
	check(absf(b.cam.zoom.x - z0 * 3.0) < 0.01, "spreading two fingers 80 -> 240 px zooms in (%.2f -> %.2f)" % [z0, b.cam.zoom.x])
	check(b._screen_to_world(mid).distance_to(world_mid) < 2.0, "the point between the fingers stays put (%s vs %s)" % [b._screen_to_world(mid), world_mid])
	check(Session.engine.C(pc.id).pos == dest, "a pinch never taps")

	# == a fight: moving takes two taps on the same square.
	b.cam.zoom = Vector2.ONE
	b.cam.position = Vector2(12.5, 10.5) * b.CELL
	Session.request({"type": "dm_start_combat"})
	for i in 10:
		var cur = Session.engine.current()
		if cur.kind == "pc":
			break
		Session.request({"type": "ai_turn", "cid": cur.id})
	await _frames(2)
	b.control_cid = pc.id
	check(Session.engine.is_turn_of(Session.engine.C(pc.id)), "the character's turn")
	var from: Vector2i = Session.engine.C(pc.id).pos
	var to := from + Vector2i(0, 2)
	_tap(_screen_of(to))
	await _frames(2)
	check(Session.engine.C(pc.id).pos == from, "first tap in a fight only previews the move")
	check(b.map_view.hover == to and not b.map_view.path_cells.is_empty(), "…and shows the path")
	_tap(_screen_of(to))
	await _frames(2)
	check(Session.engine.C(pc.id).pos == to, "second tap on the same square moves (at %s)" % str(Session.engine.C(pc.id).pos))

	# == long press: puts an action back (right-click with a mouse).
	b.mode = "aim_light"
	b._set_mode("aim_light")
	var hp := _screen_of(to + Vector2i(2, 0))
	_touch(0, hp, true)
	b.touch_start_ms -= b.TOUCH_HOLD_MS + 50
	await _frames(2)
	check(b.mode == "", "a long press cancels the action")
	_touch(0, hp, false)
	await _frames(2)
	check(Session.engine.C(pc.id).pos == to, "lifting after a long press doesn't tap")

	# == the HUD keeps its fingers: a tap on a button never reaches the map.
	var btn: Control = b.cancel_btn
	b._set_mode("aim_light")
	await _frames(2)
	var bp: Vector2 = btn.get_global_rect().get_center()
	_touch(0, bp, true)
	check(b.touches.is_empty(), "a finger on a HUD button isn't a map touch")
	_touch(0, bp, false)
	await _frames(2)
	b._cancel_mode()

	# == pretend-mouse clicks from a finger are ignored by the map (they would move on touch-down).
	var cell2 := to + Vector2i(1, 0)
	var mb := InputEventMouseButton.new()
	mb.device = InputEvent.DEVICE_ID_EMULATION
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	mb.position = _win(_screen_of(cell2))
	mb.global_position = mb.position
	get_viewport().push_input(mb)
	await _frames(2)
	check(Session.engine.C(pc.id).pos == to, "an emulated mouse click doesn't move anyone")

	print("TOUCH TEST DONE, failures: %d" % fails)
	get_tree().quit()

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _screen_of(cell: Vector2i) -> Vector2:
	return b.get_canvas_transform() * ((Vector2(cell) + Vector2(0.5, 0.5)) * b.CELL)

func _touch(idx: int, pos: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = idx
	e.position = _win(pos)
	e.pressed = down
	get_viewport().push_input(e)

func _drag(idx: int, pos: Vector2, rel: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = idx
	e.position = _win(pos)
	e.relative = get_viewport().get_final_transform().basis_xform(rel)
	get_viewport().push_input(e)

func _tap(pos: Vector2) -> void:
	_touch(0, pos, true)
	_touch(0, pos, false)

## Viewport (1600-wide) coordinates -> window coordinates, which push_input expects (headless windows are tiny).
func _win(p: Vector2) -> Vector2:
	return get_viewport().get_final_transform() * p
