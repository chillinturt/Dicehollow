extends Node
## Headless: the 3D view (3D plan chat 6). The battle screen changes between 2D and 3D in the middle of a game and
## keeps the same spot; squares are pointed at from any side on stepped ground; the ground matches the map's cells
## and heights; nothing never seen is in the scene; only the pieces that change are built again, one a frame.

const MapStage := preload("res://scripts/ui/map_stage.gd")
const Ground3D := preload("res://scripts/ui/ground_3d.gd")
const Shots := preload("res://tests/view3d_shots.gd")
const GAME := "zz view3d_test (delete me)"

var errors := 0
var b

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func near(a: Vector2, c: Vector2, tol := 0.01) -> bool:
	return a.distance_to(c) <= tol

func fill() -> void:
	var g: Ground3D = b.stage.world
	g.refresh()
	for i in 500:
		if not g.busy():
			break
		g.work(b.stage.look, 1000000)

## Every square with any part of the 3D scene on it: square -> highest point.
func built_squares(g: Ground3D) -> Dictionary:
	var out := {}
	for ck in g.pieces:
		var node: Node3D = g.pieces[ck].node
		for ch in node.get_children():
			if ch is MeshInstance3D:
				var arr: Array = ch.mesh.surface_get_arrays(0)
				var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
				if arr[Mesh.ARRAY_INDEX] == null:
					# Things: each stands (or hangs) by the square it takes its light from.
					for q: Vector2 in arr[Mesh.ARRAY_TEX_UV]:
						var on := Vector2i(floori(q.x + node.position.x), floori(q.y + node.position.z))
						out[on] = out.get(on, 0.0)
					continue
				for i in range(0, v.size(), 4):
					# Each face lies on one square, or on its edge: its middle, a hair inside (against its normal).
					var n: Vector3 = arr[Mesh.ARRAY_NORMAL][i]
					var mid := (v[i] + v[i + 1] + v[i + 2] + v[i + 3]) * 0.25 + node.position - n * 0.01
					var c := Vector2i(floori(mid.x), floori(mid.z))
					out[c] = maxf(out.get(c, -INF), maxf(v[i].y, v[i + 2].y))
			elif ch is MultiMeshInstance3D:
				for at in ch.get_meta("stand"):
					if at is Array:   # a door's leaf: its square in the world
						out[at[0] - Vector2i(g._ox, g._oy)] = out.get(at[0] - Vector2i(g._ox, g._oy), 0.0)
						continue
					var p: Vector3 = at + node.position
					out[Vector2i(floori(p.x), floori(p.z))] = p.y + 3.0
	return out

func _ready() -> void:
	# ---- the interface
	var base_src := FileAccess.get_file_as_string("res://scripts/ui/map_stage.gd")
	var src := FileAccess.get_file_as_string("res://scripts/ui/map_stage_3d.gd")
	var later := ["use_marks", "shown_at", "fx_melee", "fx_projectile", "fx_area", "fx_burst", "fx_cast_circle", "fx_hit", "fx_death"]
	var missing: Array = []
	for m in RegEx.create_from_string("(?m)^func ([a-z][a-z_0-9]*)\\(").search_all(base_src):
		if not src.contains("\nfunc %s(" % m.get_string(1)) and not m.get_string(1) in later:
			missing.append(m.get_string(1))
	check(missing.is_empty(), "the 3D stage has the interface but for later chats' parts %s" % str(missing))

	# ---- a flat map with every ground code, and the change from 2D to 3D and back
	var m := Shots.sampler()
	Session.start_offline("Tester", m.w, m.h)
	Session.state.cells = m.cells
	Session.state.ground = m.ground
	for i in 3:
		Session.add_character(CharacterStore.premades()[i].duplicate(true), 1, Vector2i(3 + i * 2, 14))
	b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().process_frame
	check(not b.stage.is_3d(), "a game starts on the 2D map")
	var cid: String = Session.state.combatants.keys()[0]
	b.stage.center_on(Vector2(12.5, 9.25))
	b.stage.set_zoom(1.3)
	b.stage.marks.hover = Vector2i(4, 4)
	b.stage.place_creature(cid, Vector2(7.5, 14))
	var old = b.stage
	# (As the table view: its choice is its own, so the tests running beside this one keep starting in 2D.)
	Session.watching = true
	b._set_view_3d(true)
	Session.watching = false
	var st = b.stage
	check(st.is_3d() and near(st.view_point(), Vector2(12.5, 9.25)) and absf(st.view_zoom() - 1.3) < 0.01, "3D looks at the same spot from as near")
	check(near(st.to_screen(Vector2(12.5, 9.25)), b.get_viewport_rect().size * 0.5, 0.5), "with that spot in the middle of the screen")
	check(near(st.creature_spot(cid), Vector2(7.5, 14)) and st.creature_ids().size() == 3, "the pieces stand where they stood, even mid-walk")
	check(st.marks.hover == Vector2i(4, 4) and st.marks == old.marks, "the marks carry over")
	Session.watching = true
	check(b._view_key("3d") == "table_3d" and bool(b._view_get("3d", false)), "the choice is kept")
	b._view_set("3d", false)
	Session.watching = false
	check(b.view_btn.text == "2D" and b.low_btn.visible, "the buttons follow")
	check(b._view_key("3d") == "view_3d" and not bool(b._view_get("3d", false)), "the table view's choice isn't the DM's")
	await get_tree().process_frame
	await get_tree().process_frame
	check(not is_instance_valid(old), "the 2D stage is freed")
	fill()
	var g: Ground3D = st.world
	var sq := built_squares(g)
	check(sq.size() == int(m.w) * int(m.h), "every square of the map is built (%d)" % sq.size())
	check(g.stand_y(0, 0) == 0.0 and g._levels.is_empty(), "a map outside Adventure is flat")
	var bad := []
	for c in 33:
		var wall := g.tops(c + 1, 1)
		var pit := g.tops(c + 1, 7)
		var wet := g.tops(c + 1, 12)
		var wood: bool = g._look(EngineBase.WALL, c)[1] == Ground3D.W_TREE
		if not (wood or (wall.y >= 1.3 and wall.y <= 2.6)) or pit.x > -0.2 or (c != MapGenerator.G_LAVA and pit.x > -2.0) or wet.x > -0.5 or sq[Vector2i(c + 1, 1)] < 1.3:
			bad.append(c)
	check(bad.is_empty(), "walls stand, pits drop and water lies low for every ground code %s" % str(bad))
	check(g.tops(MapGenerator.G_DEEP + 1, 12).x < g.tops(2, 12).x, "deep water is deeper")

	# ---- the camera
	st.turn(-10.0 * TAU + 0.5)
	check(absf(st.yaw - 0.5) < 0.001, "turning goes round")
	st.tilt(9.0)
	check(absf(st.pitch - deg_to_rad(88)) < 0.001, "tilt stops short of straight down")
	st.tilt(-9.0)
	check(absf(st.pitch - deg_to_rad(20)) < 0.001, "and above the horizon")
	st.pitch = deg_to_rad(50)
	for yaw in [0.0, 1.2, PI, -2.0]:
		st.center_on(Vector2(16, 9))
		st.yaw = yaw
		st._aim_camera()
		var held := Vector2(500, 420)
		var under: Vector2 = st._on_level(held)
		st.zoom_about(1.3, held)
		check(near(st._on_level(held), under, 0.02), "zooming keeps the point under the pointer (turned %d degrees)" % roundi(rad_to_deg(yaw)))
		st.zoom_about(1.0 / 1.3, held)
		var p0: Vector2 = st.to_screen(st.look)
		var was: Vector2 = st.look
		st.pan(Vector2(60, 0))
		var moved: Vector2 = st.to_screen(was) - p0
		check(absf(moved.x + 60.0) < 1.0 and absf(moved.y) < 1.0, "panning right slides the map left on screen, whichever way is north")
	st.yaw = 1.0
	st.north_up()
	await get_tree().create_timer(0.5).timeout
	check(absf(st.yaw) < 0.01 and absf(st.pitch - deg_to_rad(50)) < 0.01, "North turns back and keeps the tilt")
	st.north_up()
	await get_tree().create_timer(0.5).timeout
	check(st.pitch > deg_to_rad(87), "and again looks straight down")

	# ---- quality and low walls
	var vp := get_viewport()
	st.set_quality(0)
	check(absf(vp.scaling_3d_scale - 0.7) < 0.01 and not st.sun.shadow_enabled, "Low: smaller picture, no shadows")
	st.set_quality(2)
	check(vp.scaling_3d_scale == 1.0 and st.sun.shadow_enabled and vp.msaa_3d == Viewport.MSAA_2X, "High: shadows and smooth edges")
	var top_pt := Vector2(3.5, 1.5)
	st.center_on(top_pt)
	st.yaw = 0.0
	st.pitch = deg_to_rad(45)
	st._aim_camera()
	var over_wall: Vector2 = st.to_screen(Vector2(3.5, 3.4))
	var behind: Vector2 = st._project(Vector3(3.5, 0.0, 0.5)).x * Vector2.RIGHT + st._project(Vector3(3.5, 0.0, 0.5)).y * Vector2.DOWN
	check(Vector2i(st.point_at(behind).floor()) != Vector2i(3, 0), "a wall hides the square behind it")
	Session.watching = true
	b._toggle_low_walls()
	check(Vector2i(st.point_at(behind).floor()) == Vector2i(3, 0) and st.world.low_walls and bool(b._view_get("low_walls", false)), "low walls: it can be seen and pointed at")
	check(Vector2i(st.point_at(over_wall).floor()) == Vector2i(3, 3), "the square before the wall is the same either way")
	b._toggle_low_walls()
	Session.watching = false

	# ---- the mouse and keys
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_RIGHT
	press.pressed = true
	press.position = Vector2(400, 300)
	b._unhandled_input(press)
	check(not b.turning and not b.panning, "the right button down does nothing yet in 3D")
	var drag := InputEventMouseMotion.new()
	drag.position = Vector2(440, 310)
	drag.relative = Vector2(40, 10)
	var yaw0: float = st.yaw
	b._unhandled_input(drag)
	check(b.turning and st.yaw < yaw0 and st.pitch > deg_to_rad(45), "dragged sideways it turns the view, down it tilts it")
	press.position = drag.position
	press.pressed = false
	b._unhandled_input(press)
	check(not b.turning, "until the button is up")
	Session.watching = true
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_V
	b._unhandled_input(key)
	check(not b.stage.is_3d() and vp.scaling_3d_scale == 1.0 and vp.msaa_3d == Viewport.MSAA_DISABLED, "V goes back to 2D and gives the screen back")
	press.pressed = true
	b._unhandled_input(press)
	check(b.panning and not b.turning, "where a right-drag still slides the map")
	press.pressed = false
	b._unhandled_input(press)
	b._unhandled_input(key)
	check(b.stage.is_3d(), "and to 3D again")
	b._view_set("3d", false)
	Session.watching = false

	# ---- lining up a picture works on the flat map only
	Session.state.bg = "zz_test"
	Session.vstate.bg = "zz_test"
	b._open_bg_align()
	check(not b.stage.is_3d() and b._align_open(), "the align tool takes the view to 2D")
	b._set_view_3d(true, false)
	check(not b.stage.is_3d(), "and holds it there")
	b.bg_align.close()
	for i in 30:
		await get_tree().process_frame
	check(b.stage.is_3d(), "until it is closed")
	Session.state.bg = ""

	# ---- the battle screen plays on in 3D
	st = b.stage
	var c0: Dictionary = Session.vengine.C(cid)
	var path: Array = []
	for i in 4:
		path.append(c0.pos + Vector2i(i + 1, 0))
	b._on_state([{"t": "move", "cid": cid, "path": path}, {"t": "float", "cid": cid, "text": "-3", "color": "#ffffff"},
		{"t": "fx", "kind": "slash", "from": c0.pos, "to": c0.pos + Vector2i(1, 0), "color": "#ffffff"},
		{"t": "teleport", "cid": cid, "to": c0.pos}, {"t": "log", "text": "view3d test line"}])
	await get_tree().process_frame
	check(st.walking() or b.playing, "a walk plays in 3D")
	b._set_view_3d(false, false)   # changed in the middle of it, and back
	b._set_view_3d(true, false)
	var t0 := Time.get_ticks_msec()
	while (b.playing or not b.event_queue.is_empty()) and Time.get_ticks_msec() - t0 < 6000:
		await get_tree().process_frame
	check(not b.playing and b.event_queue.is_empty() and b.log_rt.get_parsed_text().contains("view3d test line"), "changing views mid-walk doesn't stop the events")
	check(near(b.stage.creature_spot(cid), Vector2(c0.pos)), "and the piece ends where its creature is")
	await get_tree().process_frame
	await get_tree().process_frame
	check(b.old_stages.is_empty(), "no old stage is left behind")
	b.queue_free()
	Session.leave()
	await get_tree().process_frame

	await _adventure()
	print("VIEW3D DONE errors=%d" % errors)
	get_tree().quit(1 if errors > 0 else 0)

func _adventure() -> void:
	var MENU = load("res://scripts/ui/main_menu.gd")
	seed(77)
	CharacterStore.delete_campaign(GAME)
	MENU._start_adventure(GAME, MENU.starter_party(CharacterStore.starters(), 0, "Torva"), "town", "safe")
	var eng: CombatEngine = Session.engine
	var s: Dictionary = Session.state
	s.stream.max = 160
	var grown := {"rects": [], "shift": Vector2i.ZERO, "foes": []}
	while int(s.w) < 100:
		MapStream._grow(eng, s.stream, "east", grown)
	while int(s.h) < 100:
		MapStream._grow(eng, s.stream, "south", grown)
	b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().process_frame
	Session._broadcast([])
	b._set_view_3d(true, false)
	b.stage.set_process(false)   # this test does the building
	# ---- hard fog: only what has been seen is there
	b.fog_preview = true
	s.fog = {"mode": "hard", "shared": true, "range": 0}
	Session._broadcast([])
	fill()
	var g: Ground3D = b.stage.world
	var w: int = s.w
	var known: PackedByteArray = b.fog_view.explored
	var sq := built_squares(g)
	var leaks := 0
	var lack := 0
	for c in sq:
		if known[c.y * w + c.x] == 0:
			leaks += 1
	for i in known.size():
		if known[i] and not sq.has(Vector2i(i % w, i / w)):
			lack += 1
	check(known.count(0) > 1000 and known.count(1) > 50, "some of the map has been seen, most not (%d of %d)" % [known.count(1), known.size()])
	check(leaks == 0 and lack == 0, "squares never seen aren't in the 3D scene at all; the seen ones are (%d, %d)" % [leaks, lack])
	# ---- a quest's place shows once it has been seen
	var far := Vector2i(-1, -1)
	var near_ := Vector2i(-1, -1)
	for i in known.size():
		if known[i]:
			near_ = Vector2i(i % w, i / w)
		else:
			far = Vector2i(i % w, i / w)
	for e in [[far, false], [near_, true]]:
		s.quests = [{"id": "q9", "title": "The Ozmar job", "status": "active", "target": {"kind": "fetch", "wpos": [e[0].x + int(s.stream.ox), e[0].y + int(s.stream.oy)]}}]
		Session._broadcast([])
		check(b.stage.lines.parts.keys().any(func(k): return k.contains("Ozmar")) == e[1], "a quest's place %s seen is%s marked" % (["already", ""] if e[1] else ["never", " not"]))
	s.quests = []
	# ---- no fog: heights, walls, pointing
	b.fog_preview = false
	s.fog = {"mode": "off"}
	Session._broadcast([])
	fill()
	check(built_squares(g).size() == w * int(s.h), "with no fog all of it is")
	var steps := {}
	var wrong := 0
	for y in range(0, int(s.h), 3):
		for x in range(0, w, 3):
			var v: int = s.cells[y * w + x]
			var ft := Adventure.height_at(s.stream, Vector2i(x + int(s.stream.ox), y + int(s.stream.oy)))
			steps[ft] = true
			if g._heights[y * w + x] != ft:
				wrong += 1
			if v == EngineBase.FLOOR and g._levels[y * w + x] == ft and absf(g.tops(x, y).x - ft / 5.0) > 0.001:
				wrong += 1
	check(wrong == 0 and steps.size() > 3, "5 ft of height is one square high (%d different heights)" % steps.size())
	for yaw in [0.3, 0.3 + PI * 0.5, 0.3 + PI, 0.3 - PI * 0.5]:
		var hit := 0
		var tried := 0
		var odd := 0
		for at in [Vector2(50, 40), Vector2(30, 70), Vector2(75, 25)]:
			b.stage.center_on(at)
			b.stage.set_zoom(0.9)
			b.stage.yaw = yaw
			b.stage.pitch = deg_to_rad(50)
			b.stage._aim_camera()
			for dy in range(-5, 6):
				for dx in range(-7, 8):
					var c := Vector2i(at) + Vector2i(dx, dy)
					if g.tops(c.x, c.y).y > Ground3D.NO_TOP or s.cells[c.y * w + c.x] != EngineBase.FLOOR:
						continue
					tried += 1
					var mid := Vector2(c) + Vector2(0.5, 0.5)
					var p: Vector2 = b.stage.point_at(b.stage.to_screen(mid))
					if near(p, mid, 0.02):
						hit += 1
					elif Vector2(p - mid).dot(Vector2(sin(yaw), cos(yaw))) < 0.0:
						odd += 1   # something behind it was picked: never right
		check(hit > tried * 0.6 and odd == 0, "turned %d degrees: a square's middle on screen points at that square, or at what stands before it (%d of %d, %d wrong)" % [roundi(rad_to_deg(yaw)), hit, tried, odd])
	# ---- only what changed is built again
	g.built = 0
	Session._broadcast([])
	fill()
	check(g.built == 0, "nothing changed: nothing is built")
	eng.set_cell(Vector2i(50, 50), EngineBase.WALL if s.cells[50 * w + 50] != EngineBase.WALL else EngineBase.FLOOR)
	Session._broadcast([])
	fill()
	check(g.built >= 1 and g.built <= 4, "one square changed: only the pieces it touches (%d)" % g.built)
	var ck := Vector2i(2, 2)
	var node: Node3D = g.pieces[ck].node
	var spot: Vector2 = b.stage.look
	g.built = 0
	var g2 := {"rects": [], "shift": Vector2i.ZERO, "foes": []}
	MapStream._grow(eng, s.stream, "west", g2)
	Session._broadcast([{"t": "map_shift", "d": g2.shift}])
	check(near(b.stage.look, spot + Vector2(20, 0), 0.001), "the map grew to the west: the view moves with it")
	check(g.pieces.has(ck + Vector2i(1, 0)) and g.pieces[ck + Vector2i(1, 0)].node == node and node.position == Vector3(60, 0, 40), "standing pieces keep their meshes")
	var frames := 0
	var most := 0
	while g.busy() and frames < 200:
		var had: int = g.built
		g.work(b.stage.look, 12000)
		most = maxi(most, g.built - had)
		frames += 1
	check(most == 1 and g.built <= 2 * ceili(float(s.h) / 20.0) + 2, "the new ground is built one piece a frame (%d pieces)" % g.built)
	check(built_squares(g).size() == int(s.w) * int(s.h), "and all of it is there")
	# ---- a secret door nobody has found is a wall
	var door := Vector2i(-1, -1)
	for y in range(30, 70):
		for x in range(40, 100):
			if door.x < 0 and s.cells[y * int(s.w) + x] == EngineBase.FLOOR and MapObjects.at(s, Vector2i(x, y)).is_empty():
				door = Vector2i(x, y)
	MapObjects.place(eng, MapObjects.make("secret_door", door, EngineBase.FLOOR))
	b.fog_preview = true
	Session._broadcast([])
	var kind: int = g._wall_kind(door.x, door.y, door.y * int(s.w) + door.x)
	check(not g._cov.has(door) and kind != Ground3D.W_THING, "a secret door nobody has found isn't among the things in the 3D scene")
	b.queue_free()
	Session.leave()
	CharacterStore.delete_campaign(GAME)
	await get_tree().process_frame
