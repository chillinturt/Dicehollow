extends "res://scripts/ui/map_stage.gd"
## The flat map: the 2D drawing of the battle map (MapView), its camera, the creatures' tokens and the effects
## over them. Everything here works in map pixels (CELL to a square); the battle screen speaks squares (MapStage).

const CELL := 64
const TokenScript := preload("res://scripts/ui/token.gd")
const Vfx := preload("res://scripts/ui/vfx.gd")
const ZOOM_MIN := 0.3
const ZOOM_MAX := 2.5

var map_view: Node2D
var tokens_root: Node2D
var fx_root: Node2D
var cam: Camera2D
var tokens := {}   # creature id -> its Token
var seats := {}    # creature id -> what it sits on (put_creature's "seat")
# Tokens walking on screen: cid -> {"pts": Array of world points still to reach, "step": seconds per square}.
# Moved along in step_walks, so a map shift can move the points too, and several tokens can walk at once.
var walks := {}
var goal_ring: Node2D
var _goal_tw: Tween
var _cam_tw: Tween
var _step_sfx_ms := 0

func _init() -> void:
	map_view = MapView2D.new()
	map_view.marks = marks
	add_child(map_view)
	tokens_root = Node2D.new()
	add_child(tokens_root)
	fx_root = Node2D.new()
	add_child(fx_root)
	cam = Camera2D.new()
	add_child(cam)

func _ready() -> void:
	cam.make_current()

func use_marks(m: MapMarks) -> void:
	marks = m
	map_view.marks = m

func retire() -> void:
	visible = false
	cam.enabled = false

# ---------------------------------------------------------------- the map itself

func set_state(st: Dictionary) -> void:
	map_view.set_state(st)

func set_light(grid: PackedByteArray) -> void:
	map_view.light = grid

func set_fog(view: Dictionary, dm_sees: bool, secrets: bool, terrain_hint: bool) -> void:
	map_view.fog = view
	map_view.fog_dm = dm_sees
	map_view.show_secrets = secrets
	map_view.terrain_hint = terrain_hint

func redraw_changed() -> void:
	map_view.redraw_changed()   # only the layers whose inputs changed (MapView)

func redraw() -> void:
	map_view.queue_redraw()

func redraw_marks() -> void:
	map_view.redraw_overlay()

func shift(d: Vector2i) -> void:
	var px := Vector2(d) * CELL
	# A camera glide still on its way would land in the old frame: stop it where it is (shifted below).
	if _cam_tw != null and _cam_tw.is_valid():
		_cam_tw.kill()
	cam.position += px
	for id in tokens:
		tokens[id].position += px
	# Walks still playing head for the same squares, which have just moved.
	for id in walks:
		walks[id].from += px
		var pts: Array = walks[id].pts
		for i in pts.size():
			pts[i] += px
	for n in fx_root.get_children():
		if n is Node2D or n is Control:
			n.position += px
	marks.hover += d

func add_ping(cell: Vector2i, col: Color, who: String) -> void:
	map_view.add_ping(cell, col, who)

func set_shared_ruler(peer: int, from: Vector2i, to: Vector2i, who: String, col: Color) -> void:
	map_view.set_shared_ruler(peer, from, to, who, col)

func set_goal(cell: Vector2i) -> void:
	if cell.x < 0:
		if goal_ring != null:
			goal_ring.visible = false
		return
	if goal_ring == null:
		goal_ring = Node2D.new()
		goal_ring.name = "GoalRing"
		goal_ring.draw.connect(func():
			goal_ring.draw_arc(Vector2.ZERO, CELL * 0.62, 0.0, TAU, 48, Color("#ffd166"), 4.0, true)
			goal_ring.draw_arc(Vector2.ZERO, CELL * 0.44, 0.0, TAU, 40, Color(1.0, 0.82, 0.4, 0.55), 2.0, true))
		map_view.add_child(goal_ring)
		_goal_tw = create_tween().set_loops()
		_goal_tw.tween_property(goal_ring, "scale", Vector2.ONE * 1.18, 0.6).set_trans(Tween.TRANS_SINE)
		_goal_tw.parallel().tween_property(goal_ring, "modulate:a", 0.55, 0.6)
		_goal_tw.tween_property(goal_ring, "scale", Vector2.ONE, 0.6).set_trans(Tween.TRANS_SINE)
		_goal_tw.parallel().tween_property(goal_ring, "modulate:a", 1.0, 0.6)
	goal_ring.visible = true
	goal_ring.position = Vector2(cell) * CELL + Vector2(CELL, CELL) * 0.5

# ---------------------------------------------------------------- pointing

func pointer_point(_pieces := false) -> Vector2:
	return get_global_mouse_position() / CELL

func point_at(screen: Vector2, _pieces := false) -> Vector2:
	return screen_to_world(screen) / CELL

## Screen (viewport) point -> map pixels, from the camera itself (the canvas transform lags a frame behind it).
func screen_to_world(p: Vector2) -> Vector2:
	return cam.position + (p - get_viewport_rect().size * 0.5) / cam.zoom

func on_creature(cid: String, screen: Vector2) -> bool:
	return _token_has(cid, screen_to_world(screen))

func pointer_on_creature(cid: String) -> bool:
	return _token_has(cid, get_global_mouse_position())

func _token_has(cid: String, world: Vector2) -> bool:
	var tk = tokens.get(cid)
	return tk != null and Rect2(tk.position, Vector2.ONE * tk.cells() * CELL * tk.scale.x).has_point(world)

func to_screen(point: Vector2) -> Vector2:
	return (point * CELL - cam.position) * cam.zoom + get_viewport_rect().size * 0.5

func shown_at(point: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform() * (point * CELL)

# ---------------------------------------------------------------- the camera

func view_point() -> Vector2:
	return cam.position / CELL

func view_zoom() -> float:
	return cam.zoom.x

func center_on(point: Vector2) -> void:
	cam.position = point * CELL

func set_zoom(z: float) -> void:
	cam.zoom = Vector2.ONE * clampf(z, ZOOM_MIN, ZOOM_MAX)   # (the 3D view zooms further both ways)

func glide_to(point: Vector2, screen_shift := Vector2.ZERO, time := 0.3) -> void:
	if _cam_tw != null and _cam_tw.is_valid():
		_cam_tw.kill()
	_cam_tw = create_tween()
	_cam_tw.tween_property(cam, "position", point * CELL + screen_shift / cam.zoom, time)

func pan(screen_delta: Vector2) -> void:
	cam.position += screen_delta / cam.zoom

func zoom_at_pointer(f: float) -> void:
	var before = get_global_mouse_position()
	cam.zoom = (cam.zoom * f).clamp(Vector2.ONE * ZOOM_MIN, Vector2.ONE * ZOOM_MAX)
	var after = get_global_mouse_position()
	cam.position += before - after

func zoom_about(f: float, screen: Vector2) -> void:
	var before := screen_to_world(screen)
	cam.zoom = (cam.zoom * f).clamp(Vector2.ONE * ZOOM_MIN, Vector2.ONE * ZOOM_MAX)
	cam.position = before - (screen - get_viewport_rect().size * 0.5) / cam.zoom

func shake(strength: float) -> void:
	var tw = create_tween()
	for i in 6:
		var amt = strength * (1.0 - i / 6.0)
		tw.tween_property(cam, "offset", Vector2(randf_range(-amt, amt), randf_range(-amt, amt)), 0.03)
	tw.tween_property(cam, "offset", Vector2.ZERO, 0.04)

func keep_in_view(cid: String, delta: float) -> void:
	var me = tokens.get(cid)
	if me == null:
		return
	var vp := get_viewport_rect().size
	var off: Vector2 = (me.center() - cam.position) * cam.zoom
	if absf(off.x) < vp.x * 0.5 and absf(off.y) < vp.y * 0.5:
		var lim := vp * 0.3
		var push := Vector2(signf(off.x) * maxf(0.0, absf(off.x) - lim.x), signf(off.y) * maxf(0.0, absf(off.y) - lim.y))
		cam.position += push / cam.zoom * minf(1.0, delta * 8.0)

# ---------------------------------------------------------------- creatures

func has_creature(cid: String) -> bool:
	return tokens.has(cid)

func creature_ids() -> Array:
	return tokens.keys()

func creature_data(cid: String) -> Dictionary:
	var tk = tokens.get(cid)
	return tk.data if tk != null else {}

func put_creature(c: Dictionary, spot: Vector2, look: Dictionary) -> void:
	var tk = tokens.get(c.id)
	var fresh: bool = tk == null
	if fresh:
		tk = TokenScript.new()
		tk.cid = c.id
		tokens_root.add_child(tk)
		tokens[c.id] = tk
	seats[c.id] = look.get("seat", {})
	tk.squeeze = look.get("squeeze", false)
	tk.setup(c)
	if look.get("ghost", false):
		tk.modulate.a = 0.35
	tk.visible = look.get("visible", true)
	if fresh or look.get("place", false):
		place_creature(c.id, spot)

func remove_creature(cid: String) -> void:
	if tokens.has(cid):
		tokens[cid].queue_free()
		tokens.erase(cid)
		seats.erase(cid)

## Tokens are drawn in child order: the lowest rank first, the highest last.
## (Child order rather than z_index, so hit effects and numbers still draw over every token.)
func restack(rank_of: Callable) -> void:
	var by_rank := {}
	for tk in tokens_root.get_children():
		if not tk.is_queued_for_deletion():
			var r: int = rank_of.call(tk.data)
			if not by_rank.has(r):
				by_rank[r] = []
			by_rank[r].append(tk)
	var ranks: Array = by_rank.keys()
	ranks.sort()
	for r in ranks:
		for tk in by_rank[r]:
			tokens_root.move_child(tk, -1)
	_seat_riders()

func place_creature(cid: String, spot: Vector2) -> void:
	var tk = tokens.get(cid)
	if tk:
		# Those up in a Rope Trick space are drawn half-size, two abreast from the rope's square upwards.
		var i := int(seats.get(cid, {}).get("rope", 0))
		tk.position = (spot + Vector2((i % 2) * 0.5, -(i / 2) * 0.5)) * CELL
		if seats.get(cid, {}).has("mount"):
			_seat_riders()

## A rider's (smaller) piece sits on the middle of its mount's, riding high on its top edge so the mount's own
## picture or initials stay readable underneath.
func _seat_riders() -> void:
	for id in seats:
		var m = tokens.get(str(seats[id].get("mount", "")))
		var tk = tokens.get(id)
		if m == null or tk == null:
			continue
		var msz: float = m.cells()
		var rsz: float = float(tk.data.get("sz", 1)) * TokenScript.RIDER_SCALE
		tk.position = m.position + Vector2((msz - rsz) * 0.5, -0.16 * msz) * CELL

func creature_shown(cid: String) -> bool:
	var tk = tokens.get(cid)
	return tk != null and tk.visible

func creature_spot(cid: String) -> Vector2:
	return tokens[cid].position / CELL

func creature_center(cid: String) -> Vector2:
	return tokens[cid].center() / CELL

func mark_creature(cid: String, current: bool, selected: bool) -> void:
	var tk = tokens[cid]
	tk.is_current = current
	tk.is_selected = selected
	tk.is_targetable = false
	tk.queue_redraw()

func set_targetable(cid: String, on: bool) -> void:
	tokens[cid].is_targetable = on

func walk(cid: String, path: Array, step: float) -> void:
	var tk = tokens.get(cid)
	if tk == null:
		return
	var w: Dictionary = walks.get(cid, {})
	if w.is_empty():
		w = {"pts": [], "step": step, "from": tk.position, "t": 0.0}
		walks[cid] = w
	w.step = step
	for p in path:
		var q := Vector2(p) * CELL
		var last: Vector2 = w.pts[-1] if not w.pts.is_empty() else w.from
		if q.distance_squared_to(last) > 1.0:
			w.pts.append(q)
	if w.pts.is_empty():
		walks.erase(cid)

func walking() -> bool:
	return not walks.is_empty()

func is_walking(cid: String) -> bool:
	return walks.has(cid)

func step_walks(delta: float) -> void:
	for id in walks.keys():
		var tk = tokens.get(id)
		if tk == null or not is_instance_valid(tk):
			walks.erase(id)
			continue
		var w: Dictionary = walks[id]
		w.t += delta
		while w.t >= w.step and not w.pts.is_empty():
			w.from = w.pts.pop_front()
			w.t -= w.step
			if Time.get_ticks_msec() - _step_sfx_ms >= 150:
				_step_sfx_ms = Time.get_ticks_msec()
				Sfx.play("step", 0.15)
		if w.pts.is_empty():
			tk.position = w.from
			walks.erase(id)
		else:
			tk.position = (w.from as Vector2).lerp(w.pts[0], w.t / w.step)
	_seat_riders()

func blink_to(cid: String, spot: Vector2) -> void:
	var tk = tokens.get(cid)
	if tk == null:
		return
	var tw = create_tween()
	tw.tween_property(tk, "modulate:a", 0.0, 0.12)
	tw.tween_callback(func(): tk.position = spot * CELL)
	tw.tween_property(tk, "modulate:a", 1.0, 0.12)
	await tw.finished

func lunge(cid: String, dir: Vector2) -> void:
	var tk = tokens.get(cid)
	if tk == null or dir == Vector2.ZERO:
		return
	var base: Vector2 = tk.position
	var tw = create_tween()
	tw.tween_property(tk, "position", base + dir.normalized() * 14.0, 0.07).set_ease(Tween.EASE_OUT)
	tw.tween_property(tk, "position", base, 0.12).set_ease(Tween.EASE_IN)

func hit_react(cid: String, col: Color, strength: float) -> void:
	var tk = tokens.get(cid)
	if tk:
		tk.hit_react(col, strength)

# ---------------------------------------------------------------- effects, numbers and notes over the map

func float_text(spot: Vector2, text: String, col: Color, crit: bool) -> void:
	var l = Label.new()
	l.text = text + ("!" if crit else "")
	l.add_theme_font_size_override("font_size", 34 if crit else 26)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 7 if crit else 6)
	# A little sideways scatter so several numbers on one creature don't print over each other.
	l.position = spot * CELL + Vector2(CELL * 0.5 - 20 + randf_range(-12.0, 12.0), -10)
	l.z_index = 50
	fx_root.add_child(l)
	l.pivot_offset = l.get_combined_minimum_size() * 0.5
	var tw = create_tween()
	tw.set_parallel(true)
	if crit or text.begins_with("-") or text.begins_with("+"):
		# Numbers pop in, then drift up and fade.
		l.scale = Vector2.ONE * (1.6 if crit else 1.25)
		tw.tween_property(l, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "position:y", l.position.y - 50, 1.2 if crit else 1.1)
	tw.tween_property(l, "modulate:a", 0.0, 1.1).set_delay(0.6 if crit else 0.4)
	tw.chain().tween_callback(l.queue_free)

func add_toast(panel: Control, cid: String) -> void:
	var tk = tokens.get(cid)
	fx_root.add_child(panel)
	panel.reset_size()
	# Stack over any toast still showing on the same token.
	var n := 0
	for other in fx_root.get_children():
		if other != panel and other.has_meta("toast_cid") and str(other.get_meta("toast_cid")) == cid:
			n += 1
	panel.set_meta("toast_cid", cid)
	panel.position = tk.position + Vector2(CELL * 0.5 - panel.size.x * 0.5, -panel.size.y - 6.0 - n * (panel.size.y + 2.0))

func fx_melee(from: Vector2, to: Vector2, style: String, col: Color) -> void:
	Vfx.melee(fx_root, from * CELL, to * CELL, style, col)

func fx_projectile(from: Vector2, to: Vector2, style: String, col: Color) -> float:
	return Vfx.projectile(fx_root, from * CELL, to * CELL, style, col)

func fx_area(at: Vector2, cells: Array, col: Color, style: String) -> void:
	Vfx.area(fx_root, at * CELL, cells, col, style)

func fx_burst(at: Vector2, col: Color, style: String) -> void:
	Vfx.burst(fx_root, at * CELL, col, style)

func fx_cast_circle(at: Vector2, col: Color) -> void:
	Vfx.cast_circle(fx_root, at * CELL, col)

func fx_hit(at: Vector2, col: Color, crit: bool) -> void:
	Vfx.hit(fx_root, at * CELL, col, crit)

func fx_death(at: Vector2) -> void:
	Vfx.death(fx_root, at * CELL)
