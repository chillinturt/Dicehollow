extends Node
## Headless: the 3D view on a phone (3D plan chat 13). Fingers on the 3D map (drag, pinch, twist, two-finger tilt, tap,
## long press, the ruler), and the quality that drops by itself when frames are slow, and the phone's frame limits.
## Run: --headless --path . res://tests/touch3d_test.tscn

const MapStage3D := preload("res://scripts/ui/map_stage_3d.gd")
var fails := 0
var b: Node

func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _win(p: Vector2) -> Vector2:
	return get_viewport().get_screen_transform() * p

func _touch(i: int, p: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = i
	e.position = _win(p)
	e.pressed = down
	get_viewport().push_input(e)

func _drag(i: int, p: Vector2, by: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = i
	e.position = _win(p)
	e.relative = get_viewport().get_screen_transform().basis_xform(by)
	get_viewport().push_input(e)

func _mouse_as_finger(p: Vector2, pressed: bool, moved := Vector2.INF) -> void:
	var e: InputEventMouse = InputEventMouseMotion.new() if moved != Vector2.INF else InputEventMouseButton.new()
	if moved != Vector2.INF:
		e.relative = get_viewport().get_screen_transform().basis_xform(moved)
	else:
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
	e.device = InputEvent.DEVICE_ID_EMULATION
	e.position = _win(p)
	e.global_position = e.position
	get_viewport().push_input(e)

func _tap(p: Vector2) -> void:
	_touch(0, p, true)
	_touch(0, p, false)

## Two fingers go from a pair of places to another, in steps, one after the other as a phone tells it.
func _two(a0: Vector2, b0: Vector2, a1: Vector2, b1: Vector2, steps := 12, curve := Callable()) -> void:
	_touch(0, a0, true)
	_touch(1, b0, true)
	var a := a0
	var c := b0
	for i in steps:
		var u := (i + 1.0) / steps
		var na: Vector2 = curve.call(0, u) if curve.is_valid() else a0.lerp(a1, u)
		var nc: Vector2 = curve.call(1, u) if curve.is_valid() else b0.lerp(b1, u)
		_drag(0, na, na - a)
		_drag(1, nc, nc - c)
		a = na
		c = nc
	_touch(0, a, false)
	_touch(1, c, false)

func _look(at := Vector2(15.5, 10.5), yaw := 0.0, tilt := 52.0, zoom := 0.8) -> void:
	var st = b.stage
	st.yaw = deg_to_rad(yaw)
	st.pitch = deg_to_rad(tilt)
	st.set_zoom(zoom)
	st.center_on(at)

func _ready() -> void:
	Session.start_offline("Tester", 30, 20)
	Session.state.theme = "grass"
	var ch: Dictionary = CharacterStore.premades()[0].duplicate(true)
	var no_q := {}
	for fid in EngineBase.FIX_NAMES:
		no_q[fid] = true
	ch["auto_fix"] = no_q
	Session.add_character(ch, 1, Vector2i(12, 10))
	Session.add_monster("goblin", Vector2i(18, 12))
	b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await _frames(3)
	var pc: Dictionary = Session.state.combatants.values().filter(func(c): return c.kind == "pc")[0]
	var gob: Dictionary = Session.state.combatants.values().filter(func(c): return c.kind != "pc")[0]
	b.control_cid = pc.id
	b._map_only(true)
	b._set_view_3d(true, false)
	var st = b.stage
	await _frames(3)
	while st.world.busy():
		await get_tree().process_frame
	var mid: Vector2 = b.get_viewport_rect().size * 0.5

	print("== one finger")
	for yaw in [0.0, 130.0]:
		_look(Vector2(15.5, 10.5), yaw)
		var p := mid + Vector2(60, 40)
		var under: Vector2 = st._on_level(p)
		_touch(0, p, true)
		for i in 10:
			_drag(0, p + Vector2(-12, 7) * (i + 1), Vector2(-12, 7))
		_touch(0, p + Vector2(-120, 70), false)
		check(st._on_level(p + Vector2(-120, 70)).distance_to(under) < 0.05, "turned %d: the ground stays under a dragging finger (off by %.3f)" % [yaw, st._on_level(p + Vector2(-120, 70)).distance_to(under)])
	check(Session.engine.C(pc.id).pos == Vector2i(12, 10), "a drag walks nobody")
	_look(Vector2(12.5, 10.5), 40.0)
	await _frames(2)
	_tap(st.to_screen(Vector2(13.5, 12.5)))
	await _frames(2)
	check(Session.engine.C(pc.id).pos == Vector2i(13, 12), "a tap walks there (at %s)" % Session.engine.C(pc.id).pos)
	while b.playing or st.walking():
		await get_tree().process_frame

	print("== two fingers")
	_look()
	var d0: float = st.dist
	var on: Vector2 = st._on_level(mid + Vector2(80, 30))
	var at := mid + Vector2(80, 30)
	_two(at + Vector2(-50, 0), at + Vector2(50, 0), at + Vector2(-100, 0), at + Vector2(100, 0))
	check(st.dist < d0 * 0.65 and st.dist > d0 * 0.4, "spreading them comes nearer (%.1f to %.1f)" % [d0, st.dist])
	check(st._on_level(at).distance_to(on) < 0.1, "to the ground between them (off by %.3f)" % st._on_level(at).distance_to(on))
	check(is_zero_approx(st.yaw) and absf(st.pitch - deg_to_rad(52)) < 0.001, "without turning or tilting")
	_look()
	on = st._on_level(at)
	var turn := deg_to_rad(60)
	_two(at + Vector2(-90, 0), at + Vector2(90, 0), Vector2.ZERO, Vector2.ZERO, 24, func(k: int, u: float) -> Vector2: return at + Vector2(-90 if k == 0 else 90, 0).rotated(turn * u))
	check(st.yaw > turn - 0.35 and st.yaw < turn + 0.01, "twisting them turns the view the same way (%d degrees)" % roundi(rad_to_deg(st.yaw)))
	check(st._on_level(at).distance_to(on) < 0.15 and absf(st.pitch - deg_to_rad(52)) < 0.001, "about the ground between them (off by %.3f)" % st._on_level(at).distance_to(on))
	_look()
	d0 = st.dist
	var look0: Vector2 = st.look
	_two(mid + Vector2(-80, -40), mid + Vector2(80, -30), mid + Vector2(-78, 40), mid + Vector2(84, 52))
	check(st.pitch > deg_to_rad(62), "sliding both down looks more from above (%d degrees)" % roundi(rad_to_deg(st.pitch)))
	check(st.dist == d0 and is_zero_approx(st.yaw) and st.look == look0, "and does nothing else")
	_two(mid + Vector2(-80, 80), mid + Vector2(80, 80), mid + Vector2(-80, -100), mid + Vector2(80, -100))
	check(st.pitch < deg_to_rad(40), "sliding both up looks from lower (%d degrees)" % roundi(rad_to_deg(st.pitch)))
	_look()
	_two(mid + Vector2(-80, 0), mid + Vector2(80, 0), mid + Vector2(-180, 4), mid + Vector2(-20, -4))
	check(absf(st.pitch - deg_to_rad(52)) < 0.001 and st.look.x > 16.0, "sliding both sideways moves the map")
	check(Session.engine.C(pc.id).pos == Vector2i(13, 12) and b.touches.is_empty(), "two fingers never tap")
	# One finger lifts and the other goes on: the map moves, nothing jumps.
	_look()
	_touch(0, mid + Vector2(-60, 0), true)
	_touch(1, mid + Vector2(60, 0), true)
	for i in 5:
		_drag(0, mid + Vector2(-60 - 8 * (i + 1), 0), Vector2(-8, 0))
		_drag(1, mid + Vector2(60 + 8 * (i + 1), 0), Vector2(8, 0))
	_touch(1, mid + Vector2(100, 0), false)
	var was: Vector2 = st.look
	_drag(0, mid + Vector2(-101, 0), Vector2(-1, 0))
	check(st.look.distance_to(was) < 0.1, "one finger lifts: the other goes on without a jump")
	_touch(0, mid + Vector2(-101, 0), false)

	print("== a fight by touch")
	_look(Vector2(14.5, 11.5), 25.0, 50.0, 1.0)
	Session.request({"type": "dm_start_combat"})
	for i in 10:
		if Session.engine.current().kind == "pc":
			break
		Session.request({"type": "ai_turn", "cid": Session.engine.current().id})
	await _frames(3)
	while b.playing or st.walking():
		await get_tree().process_frame
	b.control_cid = pc.id
	var from: Vector2i = Session.engine.C(pc.id).pos
	var to := from + Vector2i(-1, 1)
	_look(Vector2(from) + Vector2(0.5, 0.5), 25.0, 50.0, 1.0)
	await _frames(2)
	_tap(st.to_screen(Vector2(to) + Vector2(0.5, 0.5)))
	await _frames(2)
	check(Session.engine.C(pc.id).pos == from and b.move_ok_btn.visible and not st.marks.path_cells.is_empty(), "the first tap shows the path and Move here")
	_tap(st.to_screen(Vector2(to) + Vector2(0.5, 0.5)))
	await _frames(2)
	check(Session.engine.C(pc.id).pos == to, "the second walks it (at %s)" % Session.engine.C(pc.id).pos)
	while b.playing or st.walking():
		await get_tree().process_frame
	var gsd = st.standees[gob.id]
	_look(Vector2(Session.engine.C(gob.id).pos) + Vector2(0.5, 0.5), 25.0, 45.0, 1.0)
	await _frames(2)
	var card: Vector3 = st._project(gsd.middle())
	b._set_mode("aim_light")
	_touch(0, Vector2(card.x, card.y), true)
	b.touch_start_ms -= b.TOUCH_HOLD_MS + 50
	await _frames(2)
	_touch(0, Vector2(card.x, card.y), false)
	check(b.mode == "", "a long press puts an action back")
	_tap(Vector2(card.x, card.y))
	await _frames(2)
	check(b.pointer_cid == gob.id, "a tap on a creature's card is on that creature")
	b._close_enemy_card()
	b._cancel_mode()

	print("== tools that draw with a finger")
	b._set_mode("ruler")
	_look()
	await _frames(2)
	var r0: Vector2 = st.to_screen(Vector2(14.5, 10.5))
	var r1: Vector2 = st.to_screen(Vector2(18.5, 10.5))
	_touch(0, r0, true)
	_mouse_as_finger(r0, true)
	_drag(0, r1, r1 - r0)
	_mouse_as_finger(r1, true, r1 - r0)
	check(st.marks.ruler == [Vector2i(14, 10), Vector2i(18, 10)] and st.look == Vector2(15.5, 10.5), "the ruler follows the finger and the map stays (%s)" % str(st.marks.ruler))
	_touch(0, r1, false)
	_mouse_as_finger(r1, false)
	b._cancel_mode()

	print("== quality by itself")
	var said: Array = []
	st.quality_changed.connect(func(why): said.append(why))
	st.set_process(false)
	var run := func(ms: float, frames: int) -> void:
		b.stage._frames.clear()
		for i in frames:
			b.stage._judge(ms / 1000.0)
	MapStage3D.start_over()
	st.set_quality(-1)
	check(st.auto and st.quality == 2, "a computer starts at High")
	run.call(16.7, 400)
	check(st.quality == 2 and said.is_empty(), "60 frames a second: it stays")
	for i in 40:
		run.call(8.0, 9)
		run.call(400.0, 1)
	check(st.quality == 2, "a hitch now and then (an enemy thinking) doesn't count")
	run.call(33.0, 125)
	check(st.quality == 1 and said.size() == 1, "30 a second: Medium, and the player is told")
	run.call(30.0, 125)
	check(st.quality == 0 and is_equal_approx(get_viewport().scaling_3d_scale, 0.7), "still slow: Low")
	run.call(18.0, 400)
	check(st.quality == 0 and said.size() == 2, "fast enough now: it stays there")
	b._set_view_3d(false, false)
	check(get_viewport().scaling_3d_scale == 1.0, "2D is drawn sharp again")
	await _frames(2)
	b._set_view_3d(true, false)
	st = b.stage
	st.set_process(false)
	while st.world.busy():
		st.world.work(st.look, 1000000)
	check(st.auto and st.quality == 0, "2D and back: it remembers")
	st.set_quality(2)
	run.call(50.0, 400)
	check(not st.auto and st.quality == 2, "a quality the player picked is left alone")
	MapStage3D.start_over()
	st.set_quality(-1)
	run.call(33.3, 1500)
	check(st.quality == 2 and MapStage3D._step_done, "when nothing helps (a screen of 30 a second) it goes back to High and stays")

	print("== on a phone")
	MapStage3D.phone = true
	MapStage3D.start_over()
	st.set_quality(-1)
	check(st.quality == 0 and not st.world.plain, "a phone starts at Low")
	run.call(40.0, 150)
	check(st.quality == 0 and st.world.plain and st.quality_word().contains("simplest"), "slow even there: simpler still")
	st._stirred = Time.get_ticks_msec()
	st._pace()
	check(Engine.max_fps == 60, "60 frames a second while things move")
	st._stirred = Time.get_ticks_msec() - 5000
	st._pace()
	check(Engine.max_fps == 30, "30 while nothing does")
	_touch(0, mid, true)
	_touch(0, mid, false)
	st._pace()
	check(Engine.max_fps == 60, "a finger wakes it")
	b._set_view_3d(false, false)
	check(Engine.max_fps == 0, "no limit is left behind on the 2D map")
	MapStage3D.phone = false
	MapStage3D.start_over()
	b.queue_free()
	Session.leave()
	print("FAILS: %d" % fails)
	get_tree().quit(1 if fails > 0 else 0)
