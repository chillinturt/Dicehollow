extends "res://scripts/ui/map_stage.gd"
## The 3D view of the map: the ground as meshes (Ground3D, ground_3d.gd) under a camera that circles the point it
## looks at. The 3D world draws behind everything 2D, so the battle screen's panels stay as they are.
##
## Nothing a player's 2D map hides is in the 3D scene, whatever the camera does: never-seen ground isn't built
## (Ground3D), and a creature this screen may not show has no piece in the scene (put_creature).
##
## Built one part at a time (the 3D plan). Here now: ground, walls, water, height, the things on the map and background
## pictures (Ground3D), camera, fog, light (Lights3D, lights_3d.gd), creatures (Standee3D, standee_3d.gd), pointing,
## all that is marked on the ground (tints and frames: Ground3D.set_marks; lines, rings and names: Marks3D,
## marks_3d.gd), attack and spell effects (Effects3D, effects_3d.gd) and what spells leave standing (Spells3D,
## spells_3d.gd). Numbers and rolls are flat on the screen.

const Ground3D := preload("res://scripts/ui/ground_3d.gd")
const Standee := preload("res://scripts/ui/standee_3d.gd")
const Marks3D := preload("res://scripts/ui/marks_3d.gd")
const Lights3D := preload("res://scripts/ui/lights_3d.gd")
const Landmarks3D := preload("res://scripts/ui/landmarks_3d.gd")
const Effects3D := preload("res://scripts/ui/effects_3d.gd")
const Spells3D := preload("res://scripts/ui/spells_3d.gd")
const Vfx := preload("res://scripts/ui/vfx.gd")
const TokenScript := preload("res://scripts/ui/token.gd")
const SQ := 64.0               # pixels across a square at zoom 1, as on the flat map

const FOV := 45.0
const TILT_MIN := deg_to_rad(20.0)
const TILT_FAR := deg_to_rad(6.0)    # as low from far off, or the top of a 400 ft mountain could never be seen
const TILT_MAX := deg_to_rad(88.0)
const TILT_START := deg_to_rad(52.0)
const DIST_MIN := 5.0
const LOW := 0
const MEDIUM := 1
const HIGH := 2
const AUTO := -1
const QUALITIES := [[AUTO, "Automatic"], [LOW, "Low"], [MEDIUM, "Medium"], [HIGH, "High"]]
## Automatic quality starts at the first of these (on a phone at Low) and goes on to the next whenever frames are slow:
## [quality, how much of the screen's sharpness, plain ground].
const STEPS := [[HIGH, 1.0, false], [MEDIUM, 1.0, false], [LOW, 0.7, false], [LOW, 0.5, true]]
const PHONE_STEP := 2
const SLOW_MS := 25.0          # a middling frame longer than this (under 40 a second) is slow
const WATCH_FRAMES := 90       # frames looked at before judging
const PHONE_FPS := 60          # phones: often enough while something moves, and it saves the battery
const IDLE_FPS := 30           # and while nothing does
const IDLE_MS := 3000

## The view has gone to a lower automatic quality because frames were slow (or back, when that didn't help).
signal quality_changed(why: String)

static var phone := OS.has_feature("mobile")
static var _step := -1         # where automatic quality has got to since the game started (-1: not begun)
static var _step_ms := {}      # step -> the middling frame there, in ms
static var _step_done := false # none of the steps helped: something else is slow, so leave it be

## How the camera was turned when a 3D view was last on screen: going to 2D and back keeps it.
static var _last_yaw := 0.0
static var _last_tilt := TILT_START

var world: Ground3D
var cam: Camera3D
var sun: DirectionalLight3D
var notes_root: Node2D
var lights: Lights3D           # the hour's sun, the colour of lamplight, flames
var giants: Landmarks3D        # the great landmarks' bodies, above the map's own squares
var lines: Marks3D             # paths, rulers, drawings, pings, gold rings and names on the ground
var spells: Spells3D           # zones, auras, ropes and the like
var effects: Effects3D         # swings, bolts and blasts
var _mouse := Vector2.INF      # where the last mouse event was (INF: none yet)
var _seen_from := Transform3D()   # the camera when view_moved() was last asked
var _pointed := ""             # the creature shown as pointed at
var standees := {}             # creature id -> its Standee
var extras := {}               # people, quest marks and spiritual weapons: what it is and where -> its Standee
var _extras_of := {}           # the same key -> hash of what it was made from
var _order: Array = []         # creature ids as restack left them, the ones underneath first
var _posed_yaw := INF          # how the camera was turned when the cards were last set to face it
var _posed_tilt := INF
var _ground_rev := 0           # counts changes to the ground; every piece stands on it anew
var _posed_rev := -1
var walks := {}                # creature id -> {"pts": spots still to reach, "step", "from", "t"}
var _badges: BadgeSheet
## Numbers and notes that hang over a creature or a spot: [{"node", "cid", "at": point, "off": pixels, "low": over
## the middle of the creature's card (a number), not over its top}].
var notes: Array = []

var look := Vector2.ZERO       # the point looked at (squares)
var look_y := 0.0              # its height, eased as the view passes over steps
var yaw := 0.0                 # 0: north is up
var pitch := TILT_START        # 90 degrees: straight down
var dist := 20.0
var quality := HIGH            # Low, Medium or High, as drawn now
var auto := false              # and it was picked by itself
var _frames := PackedFloat32Array()   # the latest frames' lengths in ms, for judging
var _skip := 0.0               # seconds not judged: right after a change
var _stirred := 0              # when something last moved or was touched
var _stir_view := Transform3D()
var _cam_tw: Tween
var _turn_tw: Tween
var _step_sfx_ms := 0
var _retired := false

func _init() -> void:
	world = Ground3D.new()
	add_child(world)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#0b0910")   # never-seen ground, as on the flat map (Ground3D's shader fades to it)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_energy = 0.54
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)
	sun = DirectionalLight3D.new()
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 120.0
	world.add_child(sun)
	lights = Lights3D.new()   # (by day from the north-west, as the flat map is lit)
	lights.world = world
	lights.sun = sun
	lights.env = env
	world.add_child(lights)
	world.set_glow = lights.sync
	lights._set_mood("day")
	lights.mood = ""
	cam = Camera3D.new()
	cam.fov = FOV
	cam.near = 0.3
	cam.far = 900.0
	world.add_child(cam)
	_badges = BadgeSheet.new()
	add_child(_badges)
	notes_root = Node2D.new()
	notes_root.z_index = 3000
	add_child(notes_root)
	giants = Landmarks3D.new()
	giants.world = world
	world.add_child(giants)
	lines = Marks3D.new()
	lines.world = world
	lines.tag_root = notes_root
	world.add_child(lines)
	spells = Spells3D.new()
	spells.world = world
	spells.lines = lines
	spells.shown = func(cid: String) -> bool: return not standees.has(cid) or standees[cid].visible
	world.add_child(spells)
	effects = Effects3D.new()
	effects.world = world
	world.add_child(effects)
	yaw = _last_yaw
	pitch = _last_tilt

func _ready() -> void:
	cam.make_current()
	_apply_quality()
	_aim_camera()

func _exit_tree() -> void:
	_give_back_view()

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for sd in standees.values():
			if is_instance_valid(sd) and sd.get_parent() == null:
				sd.free()

func _give_back_view() -> void:
	if _retired:
		return
	_retired = true
	_last_yaw = yaw
	_last_tilt = pitch
	var vp := get_viewport()
	if vp != null:
		vp.scaling_3d_scale = 1.0
		vp.msaa_3d = Viewport.MSAA_DISABLED
	if phone:
		Engine.max_fps = 0

func is_3d() -> bool:
	return true

func retire() -> void:
	_give_back_view()
	visible = false
	world.visible = false
	cam.current = false
	set_process(false)

func set_quality(q: int) -> void:
	auto = q < LOW
	if auto and _step < 0:
		_step = PHONE_STEP if phone else 0
	quality = STEPS[_step][0] if auto else clampi(q, LOW, HIGH)
	_apply_quality()

## Automatic quality forgets what it found out: it is picked anew.
static func start_over() -> void:
	_step = -1
	_step_ms = {}
	_step_done = false

func _apply_quality() -> void:
	sun.shadow_enabled = quality == HIGH
	lights.sun_base = 0.56 if quality == HIGH else 1.0   # this renderer adds a sun with shadows on brighter
	world.set_plain(auto and STEPS[_step][2])
	_frames.clear()
	_skip = 1.0
	if is_inside_tree() and not _retired:
		var vp := get_viewport()
		vp.scaling_3d_scale = STEPS[_step][1] if auto else (0.7 if quality == LOW else 1.0)
		vp.msaa_3d = Viewport.MSAA_2X if quality == HIGH else Viewport.MSAA_DISABLED

## The quality drawn now, in words.
func quality_word() -> String:
	return QUALITIES[quality + 1][1] + (" (simplest)" if auto and STEPS[_step][2] else "")

## Automatic quality: when the middling frame of the last hundred or so is slow, draw more simply. The middling one, so
## that a hitch (an enemy thinking, a map growing) never counts. If even the simplest is hardly faster, drawing isn't
## what is slow (a screen or a battery saver that allows no more): then it goes back to where it began and stays.
func _judge(delta: float) -> void:
	if not auto or _step_done:
		return
	_skip -= delta
	if _skip > 0.0 or world.busy() or Engine.max_fps == IDLE_FPS:
		return
	_frames.append(delta * 1000.0)
	if _frames.size() < WATCH_FRAMES:
		return
	_frames.sort()
	var mid := _frames[WATCH_FRAMES / 2]
	_frames.clear()
	if mid <= SLOW_MS:
		return
	_step_ms[_step] = mid
	var first: int = _step_ms.keys().min()
	if _step + 1 < STEPS.size():
		_step += 1
	elif mid > _step_ms[first] * 0.8:
		_step = first
		_step_done = true
	else:
		return   # the best it can do
	quality = STEPS[_step][0]
	_apply_quality()
	quality_changed.emit("The 3D view was slow here, but drawing it more simply didn't help. It is back to %s quality." % quality_word() if _step_done
		else "The 3D view was slow, so it is drawn more simply now (%s quality). ☰ View changes it." % quality_word())

## A phone draws no more frames than it needs, or it runs hot: fewer still while nothing on the map moves.
func _pace() -> void:
	if not phone:
		return
	var now := Time.get_ticks_msec()
	if cam.transform != _stir_view or not walks.is_empty() or not notes.is_empty() or not effects.live.is_empty() or world.busy():
		_stirred = now
	_stir_view = cam.transform
	Engine.max_fps = PHONE_FPS if now - _stirred < IDLE_MS else IDLE_FPS

func set_low_walls(on: bool) -> void:
	world.low_walls = on
	redraw_changed()   # the ground, and what lies over wall tops: zone fences, drawings, marks

func _input(event: InputEvent) -> void:
	_stirred = Time.get_ticks_msec()
	if event is InputEventMouse:
		_mouse = event.position

func _pointer() -> Vector2:
	return _mouse if _mouse != Vector2.INF else get_viewport().get_mouse_position()

func _process(delta: float) -> void:
	# No 2D camera here: the screen's own coordinates (another scene's camera may have left them moved).
	get_viewport().canvas_transform = Transform2D.IDENTITY
	# The first fill of a map takes a few longer frames; after that, one piece a frame.
	world.work(look, 12000)
	look_y = lerpf(look_y, _look_height(), 1.0 - exp(-delta * 7.0))
	_aim_camera()
	_pose_pieces(delta)
	lines.level = look_y
	lines.tick(delta)
	_look_past(delta)
	giants.tick(delta, cam.position, Vector3(look.x, look_y, look.y), dist)
	world.swing_doors(delta)
	effects.tick(delta, cam)
	_place_notes()
	lines.place_tags(_project)
	if get_window().mode != Window.MODE_MINIMIZED:
		_judge(delta)
	_pace()

# ---------------------------------------------------------------- the map itself

func set_state(st: Dictionary) -> void:
	world.state = st

func set_light(grid: PackedByteArray) -> void:
	world.light = grid

func set_fog(view: Dictionary, dm_sees: bool, secrets: bool, terrain_hint: bool) -> void:
	world.fog = view
	world.fog_dm = dm_sees
	world.show_secrets = secrets
	world.show_hints = terrain_hint

func redraw_changed() -> void:
	var first := world.pieces.is_empty()
	world.refresh()
	giants.sync()
	lights.sync_flames()
	_ground_rev += 1
	_sync_extras()
	lines.sync_state(marks.show_labels)
	spells.sync()
	redraw_marks()
	if first:
		look_y = _look_height()

func redraw() -> void:
	redraw_changed()

func redraw_marks() -> void:
	var tints: Array = world.hint_tints + spells.tints
	var frames: Array = []
	if marks.show_spawns:
		tints.append([world.state.get("spawns", []), Color(0.3, 0.7, 1.0, 0.3)])
	tints.append([marks.reach_cells, Color(0.35, 0.65, 1.0, 0.2)])
	frames.append([marks.reach_cells, Color(0.45, 0.72, 1.0, 0.75), false])
	tints.append([marks.target_cells, Color(1.0, 0.3, 0.25, 0.25)])
	tints.append([marks.usable_cells, Color(1.0, 0.85, 0.45, 0.1)])
	frames.append([marks.usable_cells, Color(1.0, 0.85, 0.45, 0.6), true])
	if marks.use_hover.x >= 0:
		tints.append([[marks.use_hover], Color(1.0, 0.88, 0.5, 0.2)])
		frames.append([[marks.use_hover], Color(1.0, 0.88, 0.5, 1.0), true])
	tints.append([marks.object_cells, Color(1.0, 0.82, 0.4, 0.15)])
	frames.append([marks.object_cells, Color(1.0, 0.82, 0.4, 0.9), true])
	tints.append([marks.area_cells, Color(marks.area_color, 0.36)])
	frames.append([marks.area_cells, Color(marks.area_color.lightened(0.25), 0.95), false])
	world.set_marks(tints, frames)
	# The square under the pointer; under a creature's piece, all the ground it stands on.
	var at := Rect2i(marks.hover, Vector2i.ONE)
	if standees.has(marks.piece):
		at = Rect2i(Vector2i((creature_spot(marks.piece) + Vector2(0.5, 0.5)).floor()), Vector2i.ONE * _footing(marks.piece).cells())
	world.set_hover(at)
	if marks.piece != _pointed:
		if standees.has(_pointed):
			standees[_pointed].point_out(false)
		if standees.has(marks.piece):
			standees[marks.piece].point_out(true)
		_pointed = marks.piece
	lines.sync_marks(marks)

func add_ping(cell: Vector2i, col: Color, who: String) -> void:
	lines.add_ping(cell, col, who)

func set_shared_ruler(peer: int, from: Vector2i, to: Vector2i, who: String, col: Color) -> void:
	lines.set_shared_ruler(peer, from, to, who, col)

func set_goal(c: Vector2i) -> void:
	lines.set_goal(c)

func shift(d: Vector2i) -> void:
	if _cam_tw != null and _cam_tw.is_valid():
		_cam_tw.kill()
	var by := Vector2(d)
	look += by
	for sd in standees.values() + extras.values():
		sd.spot += by
	for id in walks:
		walks[id].from += by
		var pts: Array = walks[id].pts
		for i in pts.size():
			pts[i] += by
	for n in notes:
		n.at += by
	marks.hover += d
	_ground_rev += 1
	world.shift(d)
	lights.shift(d)
	giants.shift(d)
	lines.shift(d)
	spells.shift(d)
	effects.shift(d)

# ---------------------------------------------------------------- the camera

func view_point() -> Vector2:
	return look

func _screen() -> Vector2:
	return get_viewport_rect().size

## How far off a square is about 64 pixels across (zoom 1).
func _dist_at_1() -> float:
	return _screen().y / (2.0 * tan(deg_to_rad(FOV) * 0.5) * SQ)

func view_zoom() -> float:
	return _dist_at_1() / dist

func center_on(point: Vector2) -> void:
	if _cam_tw != null and _cam_tw.is_valid():
		_cam_tw.kill()
	look = point
	look_y = _look_height()
	_aim_camera()

func set_zoom(z: float) -> void:
	dist = _clamp_dist(_dist_at_1() / maxf(z, 0.01))
	_aim_camera()

## From one room to the whole map.
func _clamp_dist(d: float) -> float:
	return clampf(d, DIST_MIN, maxf(40.0, maxf(world.state.get("w", 40), world.state.get("h", 40)) * 1.35))

func glide_to(point: Vector2, screen_shift := Vector2.ZERO, time := 0.3) -> void:
	if _cam_tw != null and _cam_tw.is_valid():
		_cam_tw.kill()
	_cam_tw = create_tween()
	_cam_tw.tween_property(self, "look", point + _ground_move(screen_shift), time)

## How far along the ground so many screen pixels are, about the point looked at.
func _ground_move(px: Vector2) -> Vector2:
	var k := dist * 2.0 * tan(deg_to_rad(FOV) * 0.5) / maxf(1.0, _screen().y)
	var right := Vector2(cos(yaw), -sin(yaw))
	var back := Vector2(sin(yaw), cos(yaw))
	return (right * px.x + back * px.y / maxf(0.35, sin(pitch))) * k

func pan(screen_delta: Vector2) -> void:
	if _cam_tw != null and _cam_tw.is_valid():
		_cam_tw.kill()
	look += _ground_move(screen_delta)
	_keep_on_map()

## The view never leaves the map behind altogether.
func _keep_on_map() -> void:
	look = look.clamp(Vector2(-10, -10), Vector2(world.state.get("w", 0), world.state.get("h", 0)) + Vector2(10, 10))
	_aim_camera()

func drag(from: Vector2, to: Vector2) -> void:
	var a := _on_level(from)
	var b := _on_level(to)
	var plain := _ground_move(from - to)
	# Near the horizon a hair on screen is miles of ground: there it slides as it would in the middle.
	var by := a - b if a != Vector2.INF and b != Vector2.INF else plain
	if by.length() > plain.length() * 3.0:
		by = plain
	if _cam_tw != null and _cam_tw.is_valid():
		_cam_tw.kill()
	look += by
	_keep_on_map()

func view_moved() -> bool:
	var was := _seen_from
	_seen_from = cam.transform
	return was != _seen_from

func zoom_at_pointer(f: float) -> void:
	zoom_about(f, _pointer())

func zoom_about(f: float, screen: Vector2) -> void:
	var before := _on_level(screen)
	dist = _clamp_dist(dist / f)
	_aim_camera()
	var after := _on_level(screen)
	if before != Vector2.INF and after != Vector2.INF:
		look += (before - after).limit_length(dist)
		_aim_camera()

## The point under a screen position on the level plane through the point looked at (INF: the sky).
func _on_level(screen: Vector2) -> Vector2:
	var d := _ray(screen)
	if d.y > -0.02:
		return Vector2.INF
	var p := cam.position + d * ((look_y - cam.position.y) / d.y)
	return Vector2(p.x, p.z)

func turn(by: float) -> void:
	_stop_turning()
	yaw = wrapf(yaw + by, -PI, PI)
	_aim_camera()

## Turn the view about the place on the ground under a screen position, which stays put (two fingers).
func turn_about(by: float, screen: Vector2) -> void:
	var before := _on_level(screen)
	turn(by)
	var after := _on_level(screen)
	if before != Vector2.INF and after != Vector2.INF:
		look += (before - after).limit_length(dist)
		_keep_on_map()

func tilt(by: float) -> void:
	_stop_turning()
	pitch = clampf(pitch + by, _lowest_tilt(), TILT_MAX)
	_aim_camera()

func _lowest_tilt() -> float:
	return lerpf(TILT_MIN, TILT_FAR, smoothstep(50.0, 120.0, dist))

func north_up() -> void:
	_stop_turning()
	_turn_tw = create_tween().set_trans(Tween.TRANS_SINE)
	if absf(yaw) > 0.01:
		_turn_tw.tween_property(self, "yaw", 0.0, 0.35)
	else:
		_turn_tw.tween_property(self, "pitch", TILT_START if pitch > TILT_MAX - 0.02 else TILT_MAX, 0.35)

func _stop_turning() -> void:
	if _turn_tw != null and _turn_tw.is_valid():
		_turn_tw.kill()

func shake(strength: float) -> void:
	var tw := create_tween()
	var k := dist / _dist_at_1() / SQ
	for i in 6:
		var amt := strength * (1.0 - i / 6.0) * k
		tw.tween_property(cam, "h_offset", randf_range(-amt, amt), 0.03)
		tw.parallel().tween_property(cam, "v_offset", randf_range(-amt, amt), 0.03)
	tw.tween_property(cam, "h_offset", 0.0, 0.04)
	tw.parallel().tween_property(cam, "v_offset", 0.0, 0.04)

func keep_in_view(cid: String, delta: float) -> void:
	if not standees.has(cid):
		return
	var vp := _screen()
	var off := to_screen(creature_center(cid)) - vp * 0.5
	if absf(off.x) < vp.x * 0.5 and absf(off.y) < vp.y * 0.5:
		var lim := vp * 0.3
		var push := Vector2(signf(off.x) * maxf(0.0, absf(off.x) - lim.x), signf(off.y) * maxf(0.0, absf(off.y) - lim.y))
		if push != Vector2.ZERO:
			pan(push * minf(1.0, delta * 8.0))

## The height the camera looks at: the ground about the point, averaged so a single step doesn't jerk the view.
## Over squares never seen it stays as it is.
func _look_height() -> float:
	var sum := 0.0
	var n := 0
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var c := Vector2i(floori(look.x) + dx, floori(look.y) + dy)
			if world.seen(c.x, c.y):
				sum += world.stand_y(c.x, c.y)
				n += 1
	return sum / n if n > 0 else look_y

func _aim_camera() -> void:
	pitch = maxf(pitch, _lowest_tilt())
	var at := Vector3(look.x, look_y, look.y)
	var away := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * dist
	cam.transform = Transform3D(Basis.from_euler(Vector3(-pitch, yaw, 0.0)), at + away)

## The direction from the camera through a screen position.
func _ray(screen: Vector2) -> Vector3:
	var vp := _screen()
	var k := 2.0 * tan(deg_to_rad(FOV) * 0.5) / maxf(1.0, vp.y)
	return (cam.basis * Vector3((screen.x - vp.x * 0.5) * k, (vp.y * 0.5 - screen.y) * k, -1.0)).normalized()

## Where a point of the 3D world is on screen, and how far from the camera (z; 0 or less: behind it).
func _project(p: Vector3) -> Vector3:
	var vp := _screen()
	var q := cam.transform.affine_inverse() * p
	if q.z > -0.05:
		return Vector3(-99999, -99999, 0)
	var k := vp.y * 0.5 / tan(deg_to_rad(FOV) * 0.5) / -q.z
	return Vector3(vp.x * 0.5 + q.x * k, vp.y * 0.5 - q.y * k, -q.z)

# ---------------------------------------------------------------- pointing

func pointer_point(pieces := false) -> Vector2:
	return point_at(_pointer(), pieces)

## Pointing at pieces goes past walls too: they open up there (_look_past), and what is behind is what is meant. A wall
## is pointed at low down, where the ray ends in it, where nothing known is behind it, where something is on it (a
## hearth, cracks) or where it is itself marked (a target, a square to use). Tools that work on the ground take the wall for what it is.
func point_at(screen: Vector2, pieces := false) -> Vector2:
	_aim = Vector3.INF
	if world.w == 0:
		return Vector2(-9999, -9999)
	if pieces:
		var hit := _piece_under(screen)
		if not hit.is_empty():
			return hit.at
		var at := world.pick(cam.position, _ray(screen), look_y, true)
		var c := world.pick_past
		if c.x < 0 or not (world._cov.has(c) or c in marks.target_cells or c in marks.usable_cells or c in marks.object_cells):
			if world.pick_t < INF and not world.pick_wall:
				_aim = cam.position + _ray(screen) * world.pick_t
			return at
	return world.pick(cam.position, _ray(screen), look_y)

var _aim := Vector3.INF        # the ground pointed at, if walls open up for it
var _opening := {}             # creature id ("": the pointer) -> how far the walls before it have opened

## Open up walls, trees and tall things that stand between the camera and a creature, or the ground pointed at. The
## creature whose turn it is, the selected one and those nearest the middle of the view come first.
func _look_past(delta: float) -> void:
	var spots: Array = []   # [how soon, id, point, half as wide as the hole]
	for all in [standees, extras]:
		for key in all:
			var sd: Standee = all[key]
			if sd.visible and not (is_same(all, extras) and str(key).begins_with("mark")):
				var first: bool = sd.is_current or sd.is_selected or key == _pointed
				spots.append([-1.0 if first else sd.spot.distance_squared_to(look), str(key), sd.middle(), 0.45 + 0.42 * sd.cells()])
	if _aim != Vector3.INF:
		spots.append([-2.0, "", _aim, 0.7])
	spots.sort_custom(func(a, b): return a[0] < b[0])
	var out := PackedVector4Array()
	var opening := {}
	for e in spots.slice(0, Ground3D.PAST_MAX):
		opening[e[1]] = move_toward(_opening.get(e[1], 0.0), 1.0, delta * 5.0)
		out.append(Vector4(e[2].x, e[2].y, e[2].z, e[3] * maxf(0.02, opening[e[1]])))
	_opening = opening
	world.look_past(cam.position, out)

func creature_at(screen: Vector2) -> String:
	return _piece_under(screen).get("cid", "")

func pointer_creature() -> String:
	return creature_at(_pointer())

## The nearest standing piece under a screen position (a creature, a person, a weapon): {"cid": the creature's id or
## "", "at": the point of its own ground right under where the ray meets it}, or {}. Bodies and the unconscious lie on
## their square: there the square is what is pointed at, and the battle screen picks who on it is meant. A piece
## behind ground the pointer is on isn't; behind a wall it is, as its outline shows there.
func _piece_under(screen: Vector2) -> Dictionary:
	if world.w == 0:
		return {}
	var from := cam.position
	var dir := _ray(screen)
	var best := INF
	var on: Standee
	for all in [standees, extras]:
		for sd: Standee in all.values():
			if sd.visible and not sd.lying():
				var t := sd.hit_at(from, dir)
				if t < best:
					best = t
					on = sd
	if on == null:
		return {}
	world.pick(from, dir, look_y)
	if world.pick_t < best - 0.02 and not world.pick_wall:
		return {}
	var foot := on
	if on.cid != "":
		foot = _footing(on.cid)
	var p := from + dir * best
	var lo := foot.spot + Vector2.ONE * 0.02
	return {"cid": on.cid, "at": Vector2(p.x, p.z).clamp(lo, foot.spot + Vector2.ONE * (foot.cells() - 0.02))}

## The piece that stands on the ground for creature `cid`: its own, or its mount's.
func _footing(cid: String) -> Standee:
	var m := _mount_of(standees[cid])
	return m if m != null else standees[cid]

func on_creature(cid: String, screen: Vector2) -> bool:
	var sd: Standee = standees.get(cid)
	return sd != null and sd.visible and sd.hit_by(cam.position, _ray(screen))

func pointer_on_creature(cid: String) -> bool:
	return pointer_creature() == cid

func square_rect(cell: Vector2i, cid := "", _shown := false) -> Rect2:
	var y := _height_at(Vector2(cell) + Vector2(0.5, 0.5), 0.0)
	var pts: Array = []
	for d in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]:
		var c: Vector2i = cell + d
		pts.append(Vector3(c.x, y, c.y))
		if world.seen(cell.x, cell.y):
			pts.append(Vector3(c.x, maxf(y, world.reach_y(cell.x, cell.y)), c.y))
	if standees.has(cid) and standees[cid].visible:
		pts.append_array(standees[cid].corners())
	var out := Rect2()
	for p in pts:
		var q := _project(p)
		if q.z > 0.0:
			out = Rect2(q.x, q.y, 0, 0) if out == Rect2() else out.expand(Vector2(q.x, q.y))
	return out if out != Rect2() else Rect2(_screen() * 0.5, Vector2.ZERO)

## The height at a point on the map: its square's, eased over the last bit before a step.
func _height_at(p: Vector2, reach := 0.3) -> float:
	var sum := 0.0
	var n := 0
	for d in [Vector2(-reach, -reach), Vector2(reach, -reach), Vector2(-reach, reach), Vector2(reach, reach)]:
		var c := Vector2i(floori(p.x + d.x), floori(p.y + d.y))
		if world.seen(c.x, c.y):
			sum += world.stand_y(c.x, c.y)
			n += 1
	return sum / n if n > 0 else look_y

func to_screen(point: Vector2) -> Vector2:
	var q := _project(Vector3(point.x, _height_at(point, 0.0), point.y))
	return Vector2(q.x, q.y)

# ---------------------------------------------------------------- creatures

## The badges (conditions and the like) drawn once each into one picture, eight to a row, which every card reads.
class BadgeSheet extends SubViewport:
	const ACROSS := 8
	const TILE := 48
	var keys: Array = []   # [key, colour] by tile
	var tiles := {}
	var page: Node2D

	func _init() -> void:
		size = Vector2i.ONE * ACROSS * TILE
		transparent_bg = true
		disable_3d = true
		render_target_update_mode = SubViewport.UPDATE_DISABLED
		page = Node2D.new()
		page.draw.connect(_draw_page)
		add_child(page)

	func tile(key: String, col: Color) -> int:
		var k := key + col.to_html()
		if not tiles.has(k):
			if keys.size() >= ACROSS * ACROSS:
				return 0
			tiles[k] = keys.size()
			keys.append([key, col])
			page.queue_redraw()
			render_target_update_mode = SubViewport.UPDATE_ONCE
		return tiles[k]

	func _draw_page() -> void:
		for i in keys.size():
			page.draw_set_transform(Vector2(i % ACROSS + 0.5, i / ACROSS + 0.5) * TILE, 0.0, Vector2.ONE * TILE / 17.0)
			TokenScript.draw_badge(page, keys[i][0], keys[i][1], Vector2.ZERO)

func has_creature(cid: String) -> bool:
	return standees.has(cid)

func creature_ids() -> Array:
	return standees.keys()

func creature_data(cid: String) -> Dictionary:
	var sd: Standee = standees.get(cid)
	return sd.data if sd != null else {}

func put_creature(c: Dictionary, spot: Vector2, look_of: Dictionary) -> void:
	var sd: Standee = standees.get(c.id)
	var first := sd == null
	if first:
		sd = Standee.new()
		sd.cid = c.id
		standees[c.id] = sd
		_order.append(c.id)
	sd.dress(c, look_of, _badges.get_texture(), _badges.tile)
	# One this screen may not show is kept up to date, but outside the scene.
	sd.visible = look_of.get("visible", true)
	if sd.visible and sd.get_parent() == null:
		world.add_child(sd)
	elif not sd.visible and sd.get_parent() != null:
		world.remove_child(sd)
	if first or look_of.get("place", false):
		sd.spot = spot
	if first:
		sd.air = sd.air_goal()
	if c.id == _pointed:
		sd.point_out(true)

func remove_creature(cid: String) -> void:
	if standees.has(cid):
		if standees[cid].get_parent() != null:
			world.remove_child(standees[cid])
		standees[cid].queue_free()
		standees.erase(cid)
		walks.erase(cid)
		_order.erase(cid)

func restack(rank_of: Callable) -> void:
	var by: Array = []
	for id in _order:
		by.append([int(rank_of.call(standees[id].data)), by.size(), id])
	by.sort()
	_order = by.map(func(e): return e[2])

func place_creature(cid: String, spot: Vector2) -> void:
	if standees.has(cid):
		standees[cid].spot = spot
		standees[cid].fresh = true

func creature_shown(cid: String) -> bool:
	return standees.has(cid) and standees[cid].visible

## The piece a creature rides, if it rides one.
func _mount_of(sd: Standee) -> Standee:
	return standees.get(str(sd.seat.get("mount", "")))

func creature_spot(cid: String) -> Vector2:
	var m := _mount_of(standees[cid])
	return (m if m != null else standees[cid]).spot

func creature_center(cid: String) -> Vector2:
	var sd: Standee = standees[cid]
	var m := _mount_of(sd)
	if m != null:
		sd = m
	return sd.spot + Vector2.ONE * sd.cells() * 0.5

func mark_creature(cid: String, current: bool, selected: bool) -> void:
	standees[cid].highlight(current, selected, false)

func set_targetable(cid: String, on: bool) -> void:
	var sd: Standee = standees[cid]
	sd.highlight(sd.is_current, sd.is_selected, on)

## Put every piece on its place, facing the camera. One that stands still is left alone until the camera turns or
## the ground changes.
func _pose_pieces(delta: float) -> void:
	var lean := lean_for(pitch)
	var turned := yaw != _posed_yaw or pitch != _posed_tilt
	var all := turned or _posed_rev != _ground_rev
	_posed_yaw = yaw
	_posed_tilt = pitch
	_posed_rev = _ground_rev
	var riders: Array = []
	var lying := {}   # square -> how many bodies lie on it
	for id in _order:
		var sd: Standee = standees[id]
		if not sd.visible:
			continue
		var mount := _mount_of(sd)
		if mount != null and mount.visible:
			riders.append(sd)
			continue
		var c := Vector2i((sd.spot + Vector2(0.5, 0.5)).floor())
		var under := 0.0
		if not lying.is_empty():
			var n := sd.cells()
			for y in range(c.y, c.y + n):
				for x in range(c.x, c.x + n):
					under = maxf(under, lying.get(Vector2i(x, y), 0) * Standee.LYING_H)
		if sd.lying():
			for y in range(c.y, c.y + sd.cells()):
				for x in range(c.x, c.x + sd.cells()):
					lying[Vector2i(x, y)] = roundi(under / Standee.LYING_H) + 1
		var on_way := walks.has(id)
		if not (all or sd.fresh or on_way or sd.lively() or under != sd.under):
			continue
		sd.under = under
		sd.tick(delta)
		if on_way:
			_walk_height(sd, walks[id])
		else:
			sd.hop = 0.0
			sd.ground = _stand_at(sd.spot, sd.cells(), sd.ground)
		sd.set_light(_light_on(sd))
		sd.pose(yaw, lean, null)
	for sd: Standee in riders:
		sd.tick(delta)
		sd.set_light(_light_on(_mount_of(sd)))
		sd.pose(yaw, lean, _mount_of(sd))
	if all:
		for sd: Standee in extras.values():
			sd.ground = _stand_at(sd.spot, 1, sd.ground)
			sd.pose(yaw, lean, null)

## How light it is where a piece stands, eased as it walks from square to square. Pieces are dimmed far less than the
## ground (the flat map doesn't dim its tokens at all): who it is must stay plain to see.
func _light_on(sd: Standee) -> float:
	if world.light.is_empty():
		return 1.0
	var p := sd.spot + Vector2.ONE * (sd.cells() - 1) * 0.5
	var c := Vector2i(p.floor())
	var f := p - Vector2(c)
	var lit := lerpf(lerpf(world.lamp_at(c), world.lamp_at(c + Vector2i(1, 0)), f.x), lerpf(world.lamp_at(c + Vector2i(0, 1)), world.lamp_at(c + Vector2i(1, 1)), f.x), f.y)
	return lerpf(0.6, 1.0, lit)

## How far the cards lean back for a tilt of the camera: upright when it is low, flat when it looks straight down.
static func lean_for(tilt_: float) -> float:
	return PI * 0.5 * pow(clampf((tilt_ - TILT_MIN) / (TILT_MAX - TILT_MIN), 0.0, 1.0), 1.7)

func _stand_at(spot: Vector2, n: int, before: float) -> float:
	var y := world.stand_on(Vector2i((spot + Vector2(0.5, 0.5)).floor()), n) if world.w > 0 else 0.0
	return before if is_nan(y) else y

## Between two squares: up a step early, down it late, so the piece goes over the edge and not through it.
func _walk_height(sd: Standee, wk: Dictionary) -> void:
	var u := clampf(wk.t / wk.step, 0.0, 1.0)
	var y0 := _stand_at(wk.from, sd.cells(), sd.ground)
	var y1 := _stand_at(wk.pts[0], sd.cells(), y0) if not wk.pts.is_empty() else y0
	sd.ground = lerpf(y0, y1, smoothstep(0.0, 0.45, u) if y1 > y0 else smoothstep(0.55, 1.0, u))
	sd.hop = sin(u * PI) * 0.07 if sd.air < 0.01 else 0.0

func walk(cid: String, path: Array, step: float) -> void:
	if not standees.has(cid):
		return
	var wk: Dictionary = walks.get(cid, {})
	if wk.is_empty():
		wk = {"pts": [], "step": step, "from": standees[cid].spot, "t": 0.0}
		walks[cid] = wk
	wk.step = step
	for p in path:
		var q := Vector2(p)
		var last: Vector2 = wk.pts[-1] if not wk.pts.is_empty() else wk.from
		if q.distance_squared_to(last) > 0.0003:
			wk.pts.append(q)
	if wk.pts.is_empty():
		walks.erase(cid)

func walking() -> bool:
	return not walks.is_empty()

func is_walking(cid: String) -> bool:
	return walks.has(cid)

func step_walks(delta: float) -> void:
	for id in walks.keys():
		var wk: Dictionary = walks[id]
		wk.t += delta
		while wk.t >= wk.step and not wk.pts.is_empty():
			wk.from = wk.pts.pop_front()
			wk.t -= wk.step
			if Time.get_ticks_msec() - _step_sfx_ms >= 150:
				_step_sfx_ms = Time.get_ticks_msec()
				Sfx.play("step", 0.15)
		if wk.pts.is_empty():
			walks.erase(id)
			place_creature(id, wk.from)
		else:
			standees[id].spot = (wk.from as Vector2).lerp(wk.pts[0], wk.t / wk.step)

func blink_to(cid: String, spot: Vector2) -> void:
	var sd: Standee = standees.get(cid)
	if sd == null:
		return
	var tw := create_tween()
	tw.tween_method(sd.set_fade, 1.0, 0.0, 0.12)
	tw.tween_callback(func(): place_creature(cid, spot))
	tw.tween_method(sd.set_fade, 0.0, 1.0, 0.12)
	await tw.finished

func lunge(cid: String, dir: Vector2) -> void:
	if not standees.has(cid) or dir == Vector2.ZERO:
		return
	var base: Vector2 = standees[cid].spot
	var tw := create_tween()
	tw.tween_method(func(p: Vector2): place_creature(cid, p), base, base + dir.normalized() * 0.22, 0.07).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(p: Vector2): place_creature(cid, p), base + dir.normalized() * 0.22, base, 0.12).set_ease(Tween.EASE_IN)

func hit_react(cid: String, col: Color, strength: float) -> void:
	if standees.has(cid):
		standees[cid].react(col, strength)

## The people to talk to, the marks over those with a quest to give or take, and floating spiritual weapons: they are
## in the map's state, not among the creatures. Shown where the 2D map shows them, and as dim.
func _sync_extras() -> void:
	var st := world.state
	if st.is_empty():
		return
	var want: Array = []   # [key, square, "person" | "mark" | "weapon", what, brightness]
	for o in st.get("objects", []):
		if not o is Dictionary or not Quests.is_npc(o) or not o.get("pos", null) is Vector2i:
			continue
		var secret := Quests.secret_npc(o)
		if (secret and not world.show_secrets) or not world.seen(o.pos.x, o.pos.y):
			continue
		var person: bool = str(o.get("k", "")) in ["npc", "hold_steward"]
		if person:
			want.append(["person%s" % o.pos, o.pos, "person", o, world.shade_at(o.pos)])
		var mark := Quests.npc_mark(st, o)
		if mark != "":
			want.append(["mark%s" % o.pos, o.pos, "mark" if person else "sign", mark, world.shade_at(o.pos)])
	for sw in spirit_weapons(st):
		if world.in_sight(sw.pos):
			want.append(["weapon%s %s" % [sw.pos, sw.caster], sw.pos, "weapon", sw.color, 1.0])
	for c in st.get("combatants", {}).values():
		for e in c.get("effects", []):
			if str(e.get("tag", "")) in ["duplicity", "mislead"]:
				for q in e.get("dups", []):
					if q is Vector2i and world.seen(q.x, q.y) and world.in_sight(q):
						# (Only what it looks like, so that a change to the creature's health doesn't make it anew.)
						var like := {"name": c.get("name", ""), "color": c.get("color", "#7a5cff"), "portrait": c.get("portrait", ""), "form": c.get("form", {}), "kind": c.get("kind", ""), "monster_id": c.get("monster_id", ""), "icon": c.get("icon", "")}
						want.append(["double%s %s" % [q, c.get("id", "")], q, "double", [like, "Double" if str(e.tag) == "mislead" else "Duplicate", c], 1.0])
	var gone := extras.duplicate()
	for e in want:
		gone.erase(e[0])
		var made := hash([e[2], e[3].slice(0, 2) if e[2] == "double" else e[3]])
		if _extras_of.get(e[0], 0) == made:
			extras[e[0]].set_shade(e[4])
			continue
		if extras.has(e[0]):
			extras[e[0]].queue_free()
		var sd: Standee = Standee.new()
		world.add_child(sd)
		sd.spot = Vector2(e[1])
		match e[2]:
			"person":
				sd.dress_person(e[3], Quests.secret_npc(e[3]))
			"weapon":
				sd.dress_weapon(Color(str(e[3])))
			"double":
				sd.dress_double(e[3][2], e[3][1])
			_:
				sd.dress_mark(e[3])
				sd.hover = 1.1 if e[2] == "mark" else 1.35
		sd.set_shade(e[4])
		extras[e[0]] = sd
		_extras_of[e[0]] = made
	for k in gone:
		gone[k].queue_free()
		extras.erase(k)
		_extras_of.erase(k)

# ---------------------------------------------------------------- numbers and notes (flat on the screen)

func float_text(spot: Vector2, text: String, col: Color, crit: bool) -> void:
	var l := Label.new()
	l.text = text + ("!" if crit else "")
	l.add_theme_font_size_override("font_size", 34 if crit else 26)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 7 if crit else 6)
	notes_root.add_child(l)
	l.pivot_offset = l.get_combined_minimum_size() * 0.5
	# Over whoever stands there, if anyone does.
	var cid := ""
	for id in _order:
		if standees[id].visible and creature_spot(id).distance_squared_to(spot) < 0.01:
			cid = id
	var note := {"node": l, "cid": cid, "at": spot + Vector2(0.5, 0.5), "low": true, "off": Vector2(-20 + randf_range(-12.0, 12.0), -10)}
	notes.append(note)
	var tw := create_tween()
	tw.set_parallel(true)
	if crit or text.begins_with("-") or text.begins_with("+"):
		l.scale = Vector2.ONE * (1.6 if crit else 1.25)
		tw.tween_property(l, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(y: float): note.off.y = y, -10.0, -60.0, 1.2 if crit else 1.1)
	tw.tween_property(l, "modulate:a", 0.0, 1.1).set_delay(0.6 if crit else 0.4)
	tw.chain().tween_callback(l.queue_free)

func add_toast(panel: Control, cid: String) -> void:
	notes_root.add_child(panel)
	panel.reset_size()
	var up := 0
	for n in notes:
		if n.cid == cid and is_instance_valid(n.node):
			up += 1
	notes.append({"node": panel, "cid": cid, "at": creature_center(cid) if standees.has(cid) else look, "low": false,
		"off": Vector2(-panel.size.x * 0.5, -panel.size.y - 6.0 - up * (panel.size.y + 2.0))})

func _place_notes() -> void:
	for i in range(notes.size() - 1, -1, -1):
		var n: Dictionary = notes[i]
		if not is_instance_valid(n.node) or n.node.is_queued_for_deletion():
			notes.remove_at(i)
			continue
		var p: Vector3
		var sd: Standee = standees.get(n.cid)
		if sd != null and not sd.fresh:
			n.at = creature_center(n.cid)
			p = sd.middle() if n.low else sd.crown()
		else:
			p = Vector3(n.at.x, _height_at(n.at) + 0.5, n.at.y)
		var q := _project(p)
		n.node.position = Vector2(q.x, q.y) + n.off

# ---------------------------------------------------------------- attack and spell effects

## The piece whose space has its middle at `at` (the one on top, where several share it), or null.
func _piece_about(at: Vector2) -> Standee:
	var on: Standee = null
	var best := 0.3
	for id in _order:
		var d := creature_center(id).distance_to(at)
		if standees[id].visible and d <= best:
			best = d
			on = standees[id]
	return on

## Where in the world an effect at a point of the map belongs: the middle of the card of whoever is there, else a little
## over the ground, or before the thing that fills the square. INF: on ground never seen, where nothing is drawn.
func _fx_at(at: Vector2) -> Vector3:
	effects.flat = false
	effects.pull = 0.4
	effects.brush.right = cam.basis.x
	effects.brush.up = cam.basis.y
	var sd := _piece_about(at)
	if sd != null:
		effects.pull = 0.3 + 0.15 * sd.size()
		return sd.middle()
	var c := Vector2i(at.floor())
	if not world.seen(c.x, c.y):
		return Vector3.INF
	var y := world.stand_y(c.x, c.y)
	var up := world.reach_y(c.x, c.y) - y
	if up > 0.3:
		effects.pull = 0.9
	return Vector3(at.x, y + clampf(up * 0.6, 0.45, 1.3), at.y)

func fx_melee(from: Vector2, to: Vector2, style: String, col: Color) -> void:
	var a := _fx_at(from)
	var b := _fx_at(to)
	if b == Vector3.INF:
		return
	var way := Vector2.RIGHT
	if a != Vector3.INF:
		var p := _project(a)
		var q := _project(b)
		if p.z > 0.0 and q.z > 0.0 and Vector2(q.x - p.x, q.y - p.y).length() > 1.0:
			way = Vector2(q.x - p.x, q.y - p.y).normalized()
	effects.anchor = b
	Vfx.melee(effects, -way * 64.0, Vector2.ZERO, style, col)

func fx_projectile(from: Vector2, to: Vector2, style: String, col: Color) -> float:
	var travel := Vfx.travel_time(from.distance_to(to) * SQ, style)
	var a := _fx_at(from)
	var b := _fx_at(to)
	# An end on ground never seen is taken to be as high as the other: its own height would tell of it.
	if a == Vector3.INF:
		a = Vector3(from.x, b.y, from.y)
	if b == Vector3.INF:
		b = Vector3(to.x, a.y, to.y)
	if a.y != INF and b.y != INF:
		effects.projectile(a, b, style, col, travel)
	return travel

func fx_area(at: Vector2, cells: Array, col: Color, style: String) -> void:
	_fx_at(at)
	effects.area(at, cells, col, style)

func _fx_on(at: Vector2, draw: Callable) -> void:
	var p := _fx_at(at)
	if p != Vector3.INF:
		effects.anchor = p
		draw.call()

func fx_burst(at: Vector2, col: Color, style: String) -> void:
	_fx_on(at, func(): Vfx.burst(effects, Vector2.ZERO, col, style))

## The rune circle lies under the caster's feet.
func fx_cast_circle(at: Vector2, col: Color) -> void:
	_fx_on(at, func():
		var sd := _piece_about(at)
		effects.anchor.y = (sd.position.y + sd.air if sd != null else _height_at(at, 0.0)) + 0.04
		effects.flat = true
		effects.pull = 0.12
		Vfx.cast_circle(effects, Vector2.ZERO, col))

func fx_hit(at: Vector2, col: Color, crit: bool) -> void:
	_fx_on(at, func(): Vfx.hit(effects, Vector2.ZERO, col, crit))

func fx_death(at: Vector2) -> void:
	_fx_on(at, func(): Vfx.death(effects, Vector2.ZERO))
