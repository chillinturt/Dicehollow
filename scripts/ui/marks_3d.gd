extends Node3D
## The lines, rings and names on the ground of the 3D view (MapStage3D): the path about to be walked, the range of
## what is being aimed, the corner a sphere starts from, rulers, drawings, pings, the opening's and the quests' gold
## rings, place names. (Tinted and framed squares are the ground's own: Ground3D.set_marks.)
##
## Everything here is laid over the ground: a line is cut where it crosses from square to square, lies on each at that
## square's height, and climbs the step between two. What a hill, a wall or a tree hides shows through faintly.
## Only heights of squares the player has seen are used; over others a line keeps the height it had.

const Ground3D := preload("res://scripts/ui/ground_3d.gd")
const MapMarks := preload("res://scripts/ui/map_marks.gd")
const MapView2D := preload("res://scripts/ui/map_view.gd")
const Self := preload("res://scripts/ui/marks_3d.gd")

const GOLD := Color("#ffd166")
const PATH := Color(1.0, 0.9, 0.5)
const DANGER := Color(1.0, 0.4, 0.35)
const RIM := 100.0             # added to a line's beat: a dark edge, to stand out on snow and sand

var world: Ground3D
var level := 0.0               # the height the camera looks at: stands in where nothing around a point has been seen
var goal := Vector2i(-1, -1)
var pings: Array = []          # [{"cell", "color", "who", "t"}], as MapView's
var rulers := {}               # peer -> {"from", "to", "who", "color", "t"}
## What is drawn: name -> {"key": hash of what it was made from, "node": Node3D holding its meshes and names}.
var parts := {}
## Names that hang on the screen over a point of the world: name -> {"node": Label, "at": Vector3, "off": pixels}.
var tags := {}
var tag_root: Node2D
var _lines := {}               # drawings of the state still to be laid out: part name -> [key, drawing]

static var _mat: ShaderMaterial
static var _faint: ShaderMaterial

## A strip: VERTEX is its middle; UV2 how far to go sideways from there (east, south); UV.x -1 to 1 across it; UV.y
## how fast it pulses (0: not), and RIM. It is never thinner than a pixel or so, and is pulled a little towards the
## camera, so the ground it lies on doesn't cut it.
const LINE := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform%s;
uniform float strength = 1.0;
void vertex() {
	vec3 at = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float d = length(at);
	float hw = length(UV2);
	if (hw > 0.0) {
		float px = 2.0 * d / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
		at += (MODELVIEW_MATRIX * vec4(UV2.x, 0.0, UV2.y, 0.0)).xyz * max(1.0, px * 0.9 / hw);
	}
	at *= 1.0 - min(0.2, (0.05 + d * 0.002) / d);
	VERTEX = at;
	NORMAL = vec3(0.0, 0.0, 1.0);
}
void fragment() {
	float e = abs(UV.x);
	float aa = fwidth(UV.x);
	float beat = mod(UV.y, 100.0);
	ALBEDO = COLOR.rgb * (UV.y > 99.0 ? 1.0 - 0.7 * smoothstep(0.62, 0.72, e) : 1.0);
	ALPHA = COLOR.a * strength * (1.0 - smoothstep(1.0 - min(0.9, aa * 1.2), 1.0, e)) * (beat > 0.0 ? 0.72 + 0.28 * sin(TIME * beat) : 1.0);
}
"""

func _init() -> void:
	if _mat == null:
		_mat = _material("", 1, 1.0)
		_faint = _material(", depth_test_disabled", 0, 0.24)

static func _material(more: String, priority: int, strength: float) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = LINE % more
	var m := ShaderMaterial.new()
	m.shader = sh
	m.render_priority = priority
	m.set_shader_parameter("strength", strength)
	return m

# ---------------------------------------------------------------- strips

class Ink:
	var v := PackedVector3Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var ix := PackedInt32Array()

	## A strip from a to b; sa, sb: half its width sideways at each end.
	func strip(a: Vector3, b: Vector3, sa: Vector2, sb: Vector2, col: Color, beat: float) -> void:
		var s := v.size()
		v.append_array(PackedVector3Array([a, a, b, b]))
		uv.append_array(PackedVector2Array([Vector2(-1, beat), Vector2(1, beat), Vector2(1, beat), Vector2(-1, beat)]))
		uv2.append_array(PackedVector2Array([-sa, sa, sb, -sb]))
		c.append_array(PackedColorArray([col, col, col, col]))
		ix.append_array(PackedInt32Array([s, s + 1, s + 2, s, s + 2, s + 3]))

	func disc(at: Vector3, r: float, col: Color, beat := 0.0) -> void:
		var s := v.size()
		v.append(at)
		uv.append(Vector2(0, beat))
		uv2.append(Vector2.ZERO)
		c.append(col)
		for i in 20:
			v.append(at)
			uv.append(Vector2(1, beat))
			uv2.append(Vector2.from_angle(TAU * i / 20.0) * r)
			c.append(col)
			ix.append_array(PackedInt32Array([s, s + 1 + i, s + 1 + (i + 1) % 20]))

	func mesh() -> ArrayMesh:
		if v.is_empty():
			return null
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_COLOR] = c
		arr[Mesh.ARRAY_TEX_UV] = uv
		arr[Mesh.ARRAY_TEX_UV2] = uv2
		arr[Mesh.ARRAY_INDEX] = ix
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		return m

## The height a line lies at on a square: the ground there, or with `over` the top of a wall. NAN: never seen.
func height(c: Vector2i, over := false) -> float:
	if not world.seen(c.x, c.y):
		return NAN
	if over and world.state.cells[c.y * world.w + c.x] == Ground3D.WALL:
		return world.top_y(c.x, c.y)
	return world.stand_y(c.x, c.y)

const OFF_MAP := 8.0   # how far past the map's edge a line may run, in squares

## Lay a line over the ground through `pts` (points on the map). hw: half its width in squares. closed: back to the
## start. over: over the tops of walls, not through them. known: leave out what lies on squares never seen. taut: like
## a string pulled tight from end to end, over the hills and across the dips.
func lay(ink: Ink, pts: PackedVector2Array, hw: float, col: Color, beat := 0.0, closed := false, over := false, known := false, taut := false) -> void:
	var n := pts.size()
	if n < 2:
		return
	# A point far off the map (the pointer near the horizon, or on the sky) is brought back to just outside it: a
	# line is cut once for every square it crosses, and one to the horizon froze the view.
	var edge := Vector2(world.w + OFF_MAP, world.h + OFF_MAP)
	var near := PackedVector2Array()
	for p in pts:
		near.append(p.clamp(Vector2(-OFF_MAP, -OFF_MAP), edge))
	pts = near
	var sides := PackedVector2Array()
	for i in n:
		var d0 := pts[i] - pts[posmod(i - 1, n)] if closed or i > 0 else Vector2.ZERO
		var d1 := pts[(i + 1) % n] - pts[i] if closed or i < n - 1 else Vector2.ZERO
		d0 = d0.normalized()
		d1 = d1.normalized()
		var t := (d0 + d1).normalized()
		if t == Vector2.ZERO:
			t = d1
		var side := t.orthogonal()
		sides.append(side * hw / maxf(0.5, absf(side.dot((d1 if d1 != Vector2.ZERO else d0).orthogonal()))))
	var ends := Vector2(_at(pts[0]).y, _at(pts[-1]).y) if taut else Vector2(-INF, -INF)
	var y := NAN
	for s in (n if closed else n - 1):
		var a := pts[s]
		var b := pts[(s + 1) % n]
		var sa := sides[s]
		var sb := sides[(s + 1) % n]
		var cuts := _cuts(a, b)
		var t0 := 0.0
		for t1 in cuts:
			if t1 - t0 < 1e-5:
				continue
			var h := height(Vector2i(a.lerp(b, (t0 + t1) * 0.5).floor()), over)
			if is_nan(h):
				if known:
					y = NAN
					t0 = t1
					continue
				h = y if not is_nan(y) else _first_height(pts, over)
			var p0 := a.lerp(b, t0)
			var p1 := a.lerp(b, t1)
			var s0 := sa.lerp(sb, t0)
			var y0 := maxf(h, lerpf(ends.x, ends.y, t0)) if taut else h
			var y1 := maxf(h, lerpf(ends.x, ends.y, t1)) if taut else h
			if not is_nan(y) and absf(y0 - y) > 0.001:
				ink.strip(Vector3(p0.x, y, p0.y), Vector3(p0.x, y0, p0.y), s0, s0, col, beat)
			ink.strip(Vector3(p0.x, y0, p0.y), Vector3(p1.x, y1, p1.y), s0, sa.lerp(sb, t1), col, beat)
			y = y1
			t0 = t1

## Where the way from a to b (0 to 1) crosses into another square, in order, and its end.
static func _cuts(a: Vector2, b: Vector2) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for k in 2:
		var from := a[k]
		var to := b[k]
		if absf(to - from) < 1e-6:
			continue
		for g in range(floori(minf(from, to)) + 1, ceili(maxf(from, to))):
			out.append((g - from) / (to - from))
	if out.size() > 1:
		out.sort()
	out.append(1.0)
	return out

func _first_height(pts: PackedVector2Array, over: bool) -> float:
	for p in pts:
		var h := height(Vector2i(p.floor()), over)
		if not is_nan(h):
			return h
	return level

static func circle(at: Vector2, r: float, sides := 48) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in sides:
		out.append(at + Vector2.from_angle(TAU * i / sides) * r)
	return out

func _at(p: Vector2, over := false) -> Vector3:
	var h := height(Vector2i(p.floor()), over)
	return Vector3(p.x, h if not is_nan(h) else level, p.y)

# ---------------------------------------------------------------- parts

## Draw part `what` again if `key` (a hash of all it depends on) is new: make.call(ink, node) lays its lines, and
## may add names to the node.
func _part(what: String, key: int, make: Callable) -> void:
	if parts.has(what):
		if parts[what].key == key:
			return
		parts[what].node.free()
	var node := Node3D.new()
	add_child(node)
	parts[what] = {"key": key, "node": node}
	var ink := Ink.new()
	make.call(ink, node)
	var m := ink.mesh()
	if m == null:
		return
	for mat in [_faint, _mat]:
		var mi := MeshInstance3D.new()
		mi.mesh = m
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 1.0
		node.add_child(mi)

func _drop(what: String) -> void:
	if parts.has(what):
		parts[what].node.queue_free()
		parts.erase(what)

## A name standing in the world, facing the camera, seen through walls unless `hides`.
func _name(node: Node3D, text: String, at: Vector3, tall: float, col: Color, hides := false) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = 48
	l.outline_size = 16
	l.outline_modulate = Color(0.05, 0.04, 0.07, 0.9)
	l.modulate = col
	l.pixel_size = tall / 48.0
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.shaded = false
	l.no_depth_test = not hides
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	l.position = at
	node.add_child(l)
	return l

## A name on the screen beside a point of the world, the same size however far off it is ("" takes it away).
func _tag(what: String, text: String, col: Color, at := Vector3.ZERO, off := Vector2(14, -34)) -> void:
	if text == "":
		if tags.has(what):
			tags[what].node.queue_free()
			tags.erase(what)
		return
	if not tags.has(what):
		var l := Label.new()
		l.add_theme_font_size_override("font_size", 18)
		l.add_theme_stylebox_override("normal", UIKit.sb(Color(0.08, 0.06, 0.1, 0.85), Color(0, 0, 0, 0), 0, 4, 5))
		tag_root.add_child(l)
		tags[what] = {"node": l}
	var t: Dictionary = tags[what]
	t.at = at
	t.off = off
	if t.node.text != text:
		t.node.text = text
		t.node.reset_size()
	if t.get("col", Color(0, 0, 0, 0)) != col:
		t.col = col
		t.node.modulate = Color(1, 1, 1, col.a)
		t.node.add_theme_color_override("font_color", Color(col, 1.0))

## Put the names on the screen where their places are now. project: MapStage3D._project.
func place_tags(project: Callable) -> void:
	for what in tags:
		var t: Dictionary = tags[what]
		var q: Vector3 = project.call(t.at)
		t.node.visible = q.z > 0.0
		t.node.position = Vector2(q.x, q.y) + t.off

# ---------------------------------------------------------------- what follows the pointer

func sync_marks(marks: MapMarks) -> void:
	var land := world.shape_key()
	# The range of what is being aimed: a square, as diagonals count 5 ft. Drawn just inside its last squares.
	_part("range", hash([marks.range_ft, marks.range_center, marks.range_side, land]) if marks.range_ft > 0 else 0, func(ink: Ink, _n):
		if marks.range_ft > 0:
			_range(ink, marks.range_center, marks.range_ft / 5.0 + marks.range_side * 0.5 - 0.04))
	_part("path", hash([marks.path_cells, marks.path_danger, land]) if marks.path_cells.size() > 1 else 0, func(ink: Ink, _n):
		if marks.path_cells.size() > 1:
			var pts := PackedVector2Array()
			for p in marks.path_cells:
				pts.append(Vector2(p) + Vector2(0.5, 0.5))
			var col := DANGER if marks.path_danger else PATH
			lay(ink, pts, 0.07, Color(col, 0.95), RIM)
			ink.disc(_at(pts[-1]), 0.19, col, RIM))
	var corner: bool = marks.aim_corner != MapMarks.NO_CORNER and not marks.area_cells.is_empty()
	_part("corner", hash([marks.aim_corner, land]) if corner else 0, func(ink: Ink, _n):
		if corner:
			_corner(ink, marks.aim_corner))
	_ruler("ruler", marks.ruler[0] if marks.ruler.size() >= 2 else Vector2i(-1, -1), marks.ruler[1] if marks.ruler.size() >= 2 else Vector2i(-1, -1), "", GOLD, land)
	_part("draft", hash([marks.draft, marks.draft_color, land]) if marks.draft.size() >= 2 else 0, func(ink: Ink, _n):
		if marks.draft.size() >= 2:
			lay(ink, marks.draft, 0.03, Color(marks.draft_color, 0.95), 0.0, false, true))
	var spawns: Array = world.state.get("spawns", []) if marks.show_spawns else []
	_part("spawns", hash([spawns, land]) if not spawns.is_empty() else 0, func(_ink, node):
		for p in spawns:
			if world.seen(p.x, p.y):
				_name(node, "START", _at(Vector2(p) + Vector2(0.5, 0.5)) + Vector3(0, 0.2, 0), 0.2, Color(0.6, 0.85, 1.0), true))

## The part of a square ring around `at` that lies on the map.
func _range(ink: Ink, at: Vector2, half: float) -> void:
	var lo := at - Vector2.ONE * half
	var hi := at + Vector2.ONE * half
	var size := Vector2(world.w, world.h)
	for k in 2:
		var o := 1 - k
		var from := clampf(lo[k], 0.0, size[k])
		var to := clampf(hi[k], 0.0, size[k])
		for edge: float in [lo[o], hi[o]]:
			if edge > 0.0 and edge < size[o] and to > from:
				var a := Vector2.ZERO
				var b := Vector2.ZERO
				a[k] = from
				b[k] = to
				a[o] = edge
				b[o] = edge
				lay(ink, PackedVector2Array([a, b]), 0.03, Color(1.0, 0.85, 0.4, 0.75))

## The grid corner a sphere starts from: a dot and a cross, on the highest square that meets there.
func _corner(ink: Ink, c: Vector2i) -> void:
	var y := -INF
	for d in [Vector2i.ZERO, Vector2i(-1, 0), Vector2i(0, -1), Vector2i(-1, -1)]:
		var h := height(c + d)
		if not is_nan(h):
			y = maxf(y, h)
	if y == -INF:
		return
	var at := Vector3(c.x, y + 0.01, c.y)
	for d in [Vector2(0.26, 0), Vector2(0, 0.26)]:
		var v := Vector3(d.x, 0, d.y)
		ink.strip(at - v, at + v, d.orthogonal().normalized() * 0.025, d.orthogonal().normalized() * 0.025, Color(1, 0.85, 0.5, 0.95), 0.0)
	ink.disc(at, 0.12, Color(1, 0.75, 0.35), RIM)

func _ruler(what: String, from: Vector2i, to: Vector2i, who: String, col: Color, land: int) -> void:
	var on := from != Vector2i(-1, -1)
	_part(what, hash([from, to, col, land]) if on else 0, func(ink: Ink, _n):
		if on:
			var a := Vector2(from) + Vector2(0.5, 0.5)
			var b := Vector2(to) + Vector2(0.5, 0.5)
			if from != to:
				lay(ink, PackedVector2Array([a, b]), 0.055, col, RIM, false, false, false, true)
			ink.disc(_at(a), 0.13, col, RIM)
			ink.disc(_at(b), 0.13, col, RIM))
	var ft := MapView2D.ruler_feet(from, to)
	_tag(what, "" if not on else ("%s: %d ft" % [who, ft] if who != "" else "%d ft" % ft), col, _at(Vector2(to) + Vector2(0.5, 0.5)))

# ---------------------------------------------------------------- what belongs to the map

func set_goal(c: Vector2i) -> void:
	goal = c
	_goal()

## The opening's goal: two gold rings that pulse.
func _goal() -> void:
	var on := goal.x >= 0 and world.w > 0
	_part("goal", hash([goal, world.shape_key()]) if on else 0, func(ink: Ink, _n):
		if on:
			var at := Vector2(goal) + Vector2(0.5, 0.5)
			lay(ink, circle(at, 0.62), 0.04, GOLD, 5.2, true, false, true)
			lay(ink, circle(at, 0.44, 40), 0.02, Color(1.0, 0.82, 0.4, 0.6), 5.2, true, false, true))

## After a change to the state: quest goals, place names, drawings.
func sync_state(show_labels: bool) -> void:
	var land := world.shape_key()
	var st := world.state
	var want := {}
	_goal()
	for q in st.get("quests", []):
		if not q is Dictionary or str(q.get("status", "")) != "active" or not str(q.get("target", {}).get("kind", "")) in ["kill", "fetch"]:
			continue
		var c: Vector2i = Quests.target_cell(st, q)
		if c.x < 0 or not world.seen(c.x, c.y):
			continue
		var what := "quest%s %s" % [q.get("id", ""), q.get("title", "")]
		want[what] = true
		var lit := lerpf(0.45, 1.0, world.shade_at(c))
		_part(what, hash([c, land, lit]), func(ink: Ink, node):
			var at := Vector2(c) + Vector2(0.5, 0.5)
			lay(ink, circle(at, 1.65), 0.035, Color(1, 0.82, 0.4, 0.8 * lit), 2.5, true, false, true)
			lay(ink, circle(at, 2.4, 64), 0.02, Color(1, 0.82, 0.4, 0.4 * lit), 0.0, true, false, true)
			_name(node, "Quest: " + str(q.get("title", "")), _at(at) + Vector3(0, 1.9, 0), 0.24, Color(1, 0.88, 0.55) * Color(lit, lit, lit)))
	# Place names, where the 2D map shows them: not on squares never seen (those aren't in the scene at all), and as
	# dim as the square.
	var labels: Array = st.get("labels", []).filter(func(l): return world.seen(floori(float(l.x)), floori(float(l.y)))) if show_labels else []
	if not labels.is_empty():
		want["labels"] = true
		_part("labels", hash([labels, world._levels_key]), func(_ink, node):
			for l in labels:
				var kind := str(l.get("kind", ""))
				var tall := 0.34 if kind == "town" else (0.3 if kind == "tavern" else 0.26)
				var c := Vector2i(floori(float(l.x)), floori(float(l.y)))
				_name(node, str(l.text), Vector3(float(l.x), world._ground_ft(c.x, c.y) * Ground3D.FT + 0.6, float(l.y)), tall, Color.WHITE).set_meta("of", l))
		for n in parts.labels.node.get_children():
			var l: Dictionary = n.get_meta("of")
			var c := Vector2i(floori(float(l.x)), floori(float(l.y)))
			var s := world.shade_at(c)
			n.modulate = (Color("#ffd27a") if str(l.get("kind", "")) in ["tavern", "town"] else Color("#ece6d8")) * Color(s, s, s)
	_lines.clear()
	for d in st.get("drawings", []):
		if d.get("pts", []).size() < 4:
			continue
		var what := "line%s" % d.get("id", hash(d))
		want[what] = true
		var key := hash([d, land])
		if not parts.has(what) or parts[what].key != key:
			_lines[what] = [key, d]
	for what: String in parts.keys():
		if not want.has(what) and (what == "labels" or what.begins_with("quest") or what.begins_with("line")):
			_drop(what)

## Lay out drawings still to be done, for up to `usec` (at least one): a changed map can move hundreds of them.
func work(usec: int) -> void:
	var t0 := Time.get_ticks_usec()
	while not _lines.is_empty():
		var what: String = _lines.keys()[0]
		var key: int = _lines[what][0]
		var d: Dictionary = _lines[what][1]
		_lines.erase(what)
		_part(what, key, func(ink: Ink, _n):
			var pts := PackedVector2Array()
			for i in range(0, d.pts.size() - 1, 2):
				pts.append(Vector2(float(d.pts[i]), float(d.pts[i + 1])))
			var cs := str(d.get("col", "#ffd166"))
			lay(ink, pts, float(d.get("w", 3)) * 0.01, Color(Color(cs) if Color.html_is_valid(cs) else GOLD, 0.95), 0.0, false, true))
		if Time.get_ticks_usec() - t0 > usec:
			return

# ---------------------------------------------------------------- pings and other people's rulers

func add_ping(cell: Vector2i, col: Color, who: String) -> void:
	pings.append({"cell": cell, "color": col, "who": who, "t": 0.0})

func set_shared_ruler(peer: int, from: Vector2i, to: Vector2i, who: String, col: Color) -> void:
	if from == Vector2i(-1, -1):
		rulers.erase(peer)
		_drop("ruler%d" % peer)
		_tag("ruler%d" % peer, "", col)
	else:
		rulers[peer] = {"from": from, "to": to, "who": who, "color": col, "t": 0.0}

func tick(delta: float) -> void:
	work(2000)
	if not pings.is_empty():
		for i in pings.size():
			_tag("ping%d" % i, "", Color.WHITE)
		for p in pings:
			p.t = float(p.t) + delta
		pings = pings.filter(func(p): return float(p.t) < MapView2D.PING_TIME)
		_drop("pings")
		if not pings.is_empty():
			_part("pings", Time.get_ticks_usec(), func(ink: Ink, _n): _ping_rings(ink))
	for k: int in rulers.keys():
		var r: Dictionary = rulers[k]
		r.t = float(r.t) + delta
		if float(r.t) >= MapView2D.SHARED_RULER_TIME:
			set_shared_ruler(k, Vector2i(-1, -1), Vector2i(-1, -1), "", Color.WHITE)
			continue
		var fade := ceilf(clampf((MapView2D.SHARED_RULER_TIME - float(r.t)) / 0.5, 0.0, 1.0) * 8.0) / 8.0
		_ruler("ruler%d" % k, r.from, r.to, str(r.who), Color(r.color, 0.75 * fade), world.shape_key())

func _ping_rings(ink: Ink) -> void:
	for i in pings.size():
		var p: Dictionary = pings[i]
		var at := Vector2(p.cell) + Vector2(0.5, 0.5)
		var f := float(p.t) / MapView2D.PING_TIME
		var col: Color = p.color
		for k in 3:
			var g := fmod(f * 2.0 + k / 3.0, 1.0)
			lay(ink, circle(at, 0.2 + g * 1.1, 28), 0.05, Color(col, (1.0 - g) * (1.0 - f)), 0.0, true, true)
		var mid := _at(at, true)
		ink.disc(mid, 0.16, Color(col, 1.0 - f), RIM)
		# A post of light over it, so it is found from any side.
		var side := Vector2.from_angle(0.8) * 0.03
		for q in [side, side.orthogonal()]:
			ink.strip(mid, mid + Vector3(0, 2.6, 0), q, q * 0.4, Color(col, 0.7 * (1.0 - f)), 0.0)
		_tag("ping%d" % i, str(p.who), Color(1, 1, 1, 1.0 - f), mid, Vector2(18, -30))

## The map grew to the west or north: what is drawn moves along until it is laid out again.
func shift(d: Vector2i) -> void:
	for p in pings:
		p.cell += d
	for k in rulers:
		rulers[k].from += d
		rulers[k].to += d
	if goal.x >= 0:
		goal += d
	for what in parts:
		parts[what].node.position += Vector3(d.x, 0, d.y)
		parts[what].key = 1
	for what in tags:
		tags[what].at += Vector3(d.x, 0, d.y)
