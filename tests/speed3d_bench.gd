extends Node
## Speed of the 3D view (3D plan chat 13; no pass or fail): the real battle screen on a 120 x 120 Adventure map with
## 60 creatures, at each quality, close by, farther off, with the whole map in view and with the camera turning; then
## what the scripts of the view cost a frame, which is what counts on a slow processor.
## Needs a real window: Godot --path . res://tests/speed3d_bench.tscn -- [seed] ["quick"]

const GAME := "zz speed3d_bench (delete me)"
const MENU := preload("res://scripts/ui/main_menu.gd")
const Shots := preload("res://tests/view3d_shots.gd")
var b
var turning := false

func _process(delta: float) -> void:
	if turning:
		b.stage.turn(delta * 0.5)
		b.stage.pan(Vector2(300, 0) * delta)

func _measure(what: String, secs: float) -> void:
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	await get_tree().create_timer(0.4).timeout
	var frames: Array = []
	var gpu := 0.0
	var cpu := 0.0
	var t0 := Time.get_ticks_usec()
	var last := t0
	while last - t0 < secs * 1000000.0:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		frames.append((now - last) / 1000.0)
		last = now
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp)
		cpu += RenderingServer.viewport_get_measured_render_time_cpu(vp)
	var n := frames.size()
	frames.sort()
	print("BENCH %-26s avg %7.2f ms  slowest 1%% %7.2f ms  gpu %6.2f  render cpu %5.2f  draws %4d  tris %dk" % [what, secs * 1000.0 / n,
		frames[mini(n - 1, int(n * 0.99))], gpu / n, cpu / n, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1000])

func _cost(what: String, times: int, f: Callable) -> void:
	var t0 := Time.get_ticks_usec()
	for i in times:
		f.call()
	print("COST %-34s %8.3f ms" % [what, (Time.get_ticks_usec() - t0) / 1000.0 / times])

func _pose(at: Vector2, yaw: float, tilt: float, zoom: float) -> void:
	b.stage.center_on(at)
	b.stage.set_zoom(zoom)
	b.stage.yaw = deg_to_rad(yaw)
	b.stage.pitch = deg_to_rad(tilt)

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	seed(int(args[0]) if args.size() > 0 else 5)
	var secs := 1.0 if args.has("quick") else 3.0
	if DisplayServer.get_name() != "headless":
		get_window().size = Vector2i(1600, 900)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	print("GPU ", RenderingServer.get_video_adapter_name())
	CharacterStore.delete_campaign(GAME)
	MENU._start_adventure(GAME, MENU.starter_party(CharacterStore.starters(), 0, "Torva"), "town", "safe")
	var eng: CombatEngine = Session.engine
	var s: Dictionary = Session.state
	s.stream.max = 120
	var grown := {"rects": [], "shift": Vector2i.ZERO, "foes": []}
	for i in 12:
		if int(s.w) < 120:
			MapStream._grow(eng, s.stream, ["east", "west"][i % 2], grown)
		if int(s.h) < 120:
			MapStream._grow(eng, s.stream, ["south", "north"][i % 2], grown)
	s.fog = {"mode": "off"}
	b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().process_frame
	Session._broadcast([])
	b._map_only(true)
	var hero: Dictionary = eng.all_combatants().filter(func(c): return c.kind == "pc")[0]
	var kinds := ["goblin", "orc", "wolf", "ogre", "skeleton"]
	var ring := 0
	while eng.all_combatants().size() < 64 and ring < 200:
		Session.request({"type": "dm_place_monster", "mid": kinds[ring % 5], "at": eng._free_cell_near(hero.pos + Vector2i(roundi(cos(ring) * (3 + ring / 5)), roundi(sin(ring) * (3 + ring / 5)))), "team": "enemy", "hidden": false})
		ring += 1
	Session._broadcast([])
	var home := Vector2(hero.pos)
	print("map %d x %d, %d creatures" % [s.w, s.h, eng.all_combatants().size()])
	b.stage.center_on(home)
	await _measure("2D zoom 1", secs)
	var t0 := Time.get_ticks_usec()
	b._set_view_3d(true, false)
	var st = b.stage
	print("BENCH changing to 3D takes %.1f ms" % ((Time.get_ticks_usec() - t0) / 1000.0))
	t0 = Time.get_ticks_usec()
	var slow := 0.0
	var last := t0
	while st.world.busy() or last == t0:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		slow = maxf(slow, (now - last) / 1000.0)
		last = now
	print("BENCH whole map built in %.0f ms, slowest frame %.1f ms, slowest piece %.1f ms" % [(last - t0) / 1000.0, slow, st.world.slowest_usec / 1000.0])
	if DisplayServer.get_name() != "headless":
		for q in [[2, "High"], [1, "Medium"], [0, "Low"], [-1, "Simplest"]]:
			if q[0] < 0:
				st._step = 3   # the last step of automatic quality
			st.set_quality(q[0])
			_pose(home, 20, 50, 1.0)
			await _measure(q[1] + ", close", secs)
			_pose(home, 20, 45, 0.45)
			await _measure(q[1] + ", farther", secs)
			_pose(Vector2(s.w, s.h) * 0.5, 20, 50, 0.16)
			await _measure(q[1] + ", whole map", secs)
			_pose(home, 20, 40, 0.6)
			turning = true
			await _measure(q[1] + ", camera turning", secs)
			turning = false
		st.start_over()
		st.set_quality(-1)
		for i in 4:
			await _measure("Automatic: " + st.quality_word(), 2.0)
	_pose(home, 20, 45, 0.6)
	await get_tree().process_frame
	set_process(false)
	st.set_process(false)
	b.set_process(false)
	_cost("stage frame, still", 200, func(): st._process(0.016))
	_cost("stage frame, turning", 200, func():
		st.turn(0.01)
		st._process(0.016))
	_cost("  pose pieces, still", 200, func(): st._pose_pieces(0.016))
	_cost("  pose pieces, turning", 200, func():
		st.yaw += 0.01
		st._pose_pieces(0.016))
	_cost("  look past", 200, func(): st._look_past(0.016))
	_cost("  lines", 200, func(): st.lines.tick(0.016))
	_cost("  giants", 200, func(): st.giants.tick(0.016, st.cam.position, Vector3(st.look.x, st.look_y, st.look.y), st.dist))
	_cost("  doors", 200, func(): st.world.swing_doors(0.016))
	_cost("  effects", 200, func(): st.effects.tick(0.016, st.cam))
	_cost("  name tags", 200, func(): st.lines.place_tags(st._project))
	_cost("  build queue", 200, func(): st.world.work(st.look, 12000))
	_cost("battle frame", 200, func(): b._process(0.016))
	_cost("point at a square", 100, func(): st.point_at(Vector2(700, 400), true))
	_cost("redraw marks", 50, func(): st.redraw_marks())
	_cost("state change (redraw_changed)", 20, func(): st.redraw_changed())
	_cost("whole broadcast", 10, func(): Session._broadcast([]))
	st.set_process(true)
	b.set_process(true)
	b._set_view_3d(false, false)
	await get_tree().process_frame
	_cost("whole broadcast, 2D", 10, func(): Session._broadcast([]))
	b.queue_free()
	Session.leave()
	CharacterStore.delete_campaign(GAME)
	print("BENCH DONE")
	get_tree().quit()
