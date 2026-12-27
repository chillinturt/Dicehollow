extends Node
## Headless: the mouse wheel on the battle screen. A list scrolled to its end doesn't go on to zoom the map, a zoom
## that drifts over a list doesn't scroll it (the wheel belongs to what it started on until it rests), and a click
## on the initiative strip at the top never reaches the map under it (it once walked the character there).
## Run: --headless --path . res://tests/scroll_zoom_test.tscn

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
	Session.add_monster("goblin", Vector2i(16, 12))
	b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await _frames(3)
	var pc: Dictionary = Session.state.combatants.values().filter(func(c): return c.kind == "pc")[0]
	b.control_cid = pc.id
	b.selected_cid = pc.id
	b._refresh_ui()
	await _frames(2)
	b.stage.cam.position = Vector2(10.5, 10.5) * b.stage.CELL
	b.stage.cam.zoom = Vector2.ONE
	await _frames(2)

	# A tall list on the HUD (stands in for any scrolling panel).
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.position = Vector2(700, 300)
	sc.size = Vector2(200, 200)
	var inner := VBoxContainer.new()
	inner.custom_minimum_size = Vector2(180, 1200)
	sc.add_child(inner)
	b.ui.add_child(sc)
	await _frames(3)
	var on_list: Vector2 = sc.get_global_rect().get_center()
	var on_map: Vector2 = _screen_of(Vector2i(10, 10))
	if sc.get_global_rect().has_point(on_map):
		on_map = Vector2(300, 600)

	# == the wheel on the map zooms.
	_rest()
	_hover(on_map)
	await _frames(1)
	var z0: float = b.stage.cam.zoom.x
	_wheel(on_map, MOUSE_BUTTON_WHEEL_DOWN)
	await _frames(1)
	check(b.stage.cam.zoom.x < z0 - 0.01, "the wheel on the map zooms out (%.2f -> %.2f)" % [z0, b.stage.cam.zoom.x])

	# == a list at its end: more wheel stays the list's, the map doesn't zoom.
	b.stage.cam.zoom = Vector2.ONE
	sc.scroll_vertical = 100000
	await _frames(2)
	var end_at: int = sc.scroll_vertical
	check(end_at > 0, "the list is scrolled to its end (%d)" % end_at)
	_rest()
	_hover(on_list)
	await _frames(1)
	for i in 6:
		_wheel(on_list, MOUSE_BUTTON_WHEEL_DOWN)
		await _frames(1)
	check(is_equal_approx(b.stage.cam.zoom.x, 1.0), "scrolling past the list's end doesn't zoom the map (%.2f)" % b.stage.cam.zoom.x)
	check(sc.scroll_vertical == end_at, "the list stays at its end")

	# == the list still scrolls when it can.
	_rest()
	sc.scroll_vertical = 0
	await _frames(2)
	_wheel(on_list, MOUSE_BUTTON_WHEEL_DOWN)
	await _frames(2)
	check(sc.scroll_vertical > 0, "the wheel on the list scrolls it (%d)" % sc.scroll_vertical)
	check(is_equal_approx(b.stage.cam.zoom.x, 1.0), "…and doesn't zoom")

	# == a list scroll that drifts onto the map, without a rest: no zoom.
	_hover(on_map)
	await _frames(1)
	_wheel(on_map, MOUSE_BUTTON_WHEEL_DOWN)
	await _frames(1)
	check(is_equal_approx(b.stage.cam.zoom.x, 1.0), "a list scroll carried onto the map doesn't zoom (%.2f)" % b.stage.cam.zoom.x)

	# == and the other way: a zoom that drifts onto the list keeps zooming, the list stays put.
	_rest()
	sc.scroll_vertical = 0
	await _frames(2)
	_wheel(on_map, MOUSE_BUTTON_WHEEL_DOWN)
	await _frames(1)
	var z1: float = b.stage.cam.zoom.x
	check(z1 < 0.99, "zooming on the map")
	_hover(on_list)
	await _frames(1)
	_wheel(on_list, MOUSE_BUTTON_WHEEL_DOWN)
	await _frames(2)
	check(sc.scroll_vertical == 0, "a zoom carried onto the list doesn't scroll it (%d)" % sc.scroll_vertical)
	check(b.stage.cam.zoom.x < z1 - 0.01, "…the map keeps zooming (%.2f -> %.2f)" % [z1, b.stage.cam.zoom.x])

	# == after a rest, the wheel on the list is the list's again.
	_rest()
	_wheel(on_list, MOUSE_BUTTON_WHEEL_DOWN)
	await _frames(2)
	check(sc.scroll_vertical > 0, "after a pause the list scrolls again")
	sc.queue_free()
	b.stage.cam.zoom = Vector2.ONE
	b.stage.cam.position = Vector2(10.5, 10.5) * b.stage.CELL
	await _frames(2)

	# == the initiative strip: a click picks the creature and never walks anyone.
	b._refresh_initiative()
	await _frames(2)
	var gob_place: Control = null
	for n in b.init_row.get_children():
		if str(n.tooltip_text).begins_with("Goblin"):
			gob_place = n
	check(gob_place != null, "the goblin has a place in the strip")
	# Headless runs don't move the real mouse, so a click that reaches the map is caught with the ruler: any map click
	# starts a measurement there.
	b._set_mode("ruler")
	var pos0: Vector2i = Session.engine.C(pc.id).pos
	if gob_place != null:
		var gp: Vector2 = gob_place.get_global_rect().get_center()
		_hover(gp)
		_click(gp, true)
		await _frames(1)
		check(b.selected_cid != pc.id, "clicking the goblin's place picks it (%s)" % b.selected_cid)
		check(not b.ruler_drag, "…and the click never reaches the map")
		_click(gp, false)
		await _frames(2)
		check(Session.engine.C(pc.id).pos == pos0, "…nor moves the character (at %s)" % str(Session.engine.C(pc.id).pos))
	# A click on the top bar that its control let go of (rebuilt under the pointer) still isn't the map's.
	var tb: Rect2 = b.top_bar.get_global_rect()
	var stray := InputEventMouseButton.new()
	stray.button_index = MOUSE_BUTTON_LEFT
	stray.pressed = true
	stray.position = Vector2(tb.get_center().x, tb.end.y - 4.0)
	b._unhandled_input(stray)
	check(not b.ruler_drag, "a stray click on the top bar isn't a map click")
	var tap := InputEventScreenTouch.new()
	tap.position = stray.position
	tap.pressed = true
	b._unhandled_input(tap)
	check(b.touches.is_empty(), "a stray finger on the top bar isn't a map touch")
	# The same click below the bar is the map's.
	stray.position = Vector2(tb.get_center().x, tb.end.y + 200.0)
	b._unhandled_input(stray)
	check(b.ruler_drag, "a click below the bar still reaches the map")
	b._user_cancel()

	print("SCROLL ZOOM TEST DONE, failures: %d" % fails)
	get_tree().quit(1 if fails > 0 else 0)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

## Forget the last wheel turn (as if the wheel had rested longer than the latch).
func _rest() -> void:
	b._wheel_ms = -100000

func _screen_of(cell: Vector2i) -> Vector2:
	return b.get_canvas_transform() * ((Vector2(cell) + Vector2(0.5, 0.5)) * b.stage.CELL)

func _hover(p: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = _win(p)
	e.global_position = e.position
	get_viewport().push_input(e)

func _wheel(p: Vector2, button: MouseButton) -> void:
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = button
		e.pressed = down
		e.factor = 1.0
		e.position = _win(p)
		e.global_position = e.position
		get_viewport().push_input(e)

func _click(p: Vector2, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.position = _win(p)
	e.global_position = e.position
	get_viewport().push_input(e)

## Viewport (1600-wide) coordinates -> window coordinates, which push_input expects (headless windows are tiny).
func _win(p: Vector2) -> Vector2:
	return get_viewport().get_final_transform() * p
