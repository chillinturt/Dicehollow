extends Node3D
## Attack and spell effects in the 3D view (MapStage3D): swings, sparks, bolts, blasts. What is drawn on a creature uses
## the flat map's own drawings (Vfx), on a board that hangs at its card and faces the camera: Vfx calls vfx() and motes()
## here instead of making 2D nodes. What crosses the map (projectiles, areas) is made here, in the world.
##
## All of it is one mesh, laid out anew each frame while anything plays. Nothing is drawn over ground never seen.

const Ground3D := preload("res://scripts/ui/ground_3d.gd")
const Vfx := preload("res://scripts/ui/vfx.gd")
const PX := 1.0 / 64.0         # Vfx draws in the flat map's pixels

## UV.x: -1 to 1 across a shape, soft at its rim; UV.y 1: a soft ball, UV2 the place in it.
const SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform%s;
uniform vec4 tint = vec4(1.0);
uniform float pull = 0.0;
void vertex() {
	vec3 at = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX = at * (1.0 - min(0.2, pull / length(at)));
	NORMAL = vec3(0.0, 0.0, 1.0);
}
void fragment() {
	float a = 1.0 - smoothstep(1.0 - min(0.9, fwidth(UV.x) * 1.2), 1.0, abs(UV.x));
	if (UV.y > 0.5) {
		float r = 1.0 - min(1.0, length(UV2));
		a = r * r * (3.0 - 2.0 * r);
	}
	ALBEDO = COLOR.rgb * tint.rgb;
	ALPHA = COLOR.a * tint.a * a;
}
"""

static var _shaders: Array = []

var world: Ground3D
var live: Array = []           # what is playing: {"t", "dur", "by" (how far the map has shifted), "draw", "node", "after"}
var brush := Brush.new()
var shapes: MeshInstance3D
var _through: MeshInstance3D   # the same, faint, through walls and hills

## Where the next Vfx drawing hangs, how far it is pulled towards the camera, and whether it lies on the ground.
var anchor := Vector3.ZERO
var pull := 0.4
var flat := false

func _init() -> void:
	if _shaders.is_empty():
		for more in ["", ", depth_test_disabled"]:
			var sh := Shader.new()
			sh.code = SHADER % more
			_shaders.append(sh)
	shapes = _instance(0, 2, 1.0)
	_through = _instance(1, 1, 0.22)

func _instance(sh: int, priority: int, strength: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := ShaderMaterial.new()
	m.shader = _shaders[sh]
	m.render_priority = priority
	m.set_shader_parameter("tint", Color(1, 1, 1, strength))
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi

# ---------------------------------------------------------------- drawing

## Lays out shapes in the world. The draw_* calls are a CanvasItem's, in pixels about the board's middle.
class Brush:
	var v := PackedVector3Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var ix := PackedInt32Array()
	var eye := Vector3.ZERO
	var right := Vector3.RIGHT
	var up := Vector3.UP
	var by := Vector3.ZERO     # added to every place in the world
	var _o := Vector3.ZERO     # the board: its middle, and a pixel to the right and down on it
	var _x := Vector3.RIGHT
	var _y := Vector3.DOWN

	func clear() -> void:
		v.clear()
		c.clear()
		uv.clear()
		uv2.clear()
		ix.clear()

	## A place moved a little towards the camera; `size` shrinks with it, so it looks as big as before.
	func near(p: Vector3, how: float) -> Vector4:
		var off := eye - p
		var d := off.length()
		var k := minf(how, d * 0.4) / maxf(d, 0.01)
		p += off * k
		return Vector4(p.x, p.y, p.z, 1.0 - k)

	func board(at: Vector3, how: float, lying: bool, off := Vector2.ZERO) -> void:
		var q := near(at + by, how)
		_x = (Vector3.RIGHT if lying else right) * PX * q.w
		_y = (Vector3.BACK if lying else -up) * PX * q.w
		_o = Vector3(q.x, q.y, q.z) + _x * off.x + _y * off.y

	func _on(p: Vector2) -> Vector3:
		return _o + _x * p.x + _y * p.y

	func quad(a: Vector3, b: Vector3, d: Vector3, e: Vector3, ca: Color, cd: Color, edges := true) -> void:
		var s := v.size()
		v.append_array(PackedVector3Array([a, b, d, e]))
		c.append_array(PackedColorArray([ca, ca, cd, cd]))
		var m := 1.0 if edges else 0.0
		uv.append_array(PackedVector2Array([Vector2(-m, 0), Vector2(m, 0), Vector2(m, 0), Vector2(-m, 0)]))
		uv2.append_array(PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]))
		ix.append_array(PackedInt32Array([s, s + 1, s + 2, s, s + 2, s + 3]))

	func draw_line(a: Vector2, b: Vector2, col: Color, width := 1.0, _aa := false) -> void:
		var side := (b - a).normalized().orthogonal() * width * 0.5
		quad(_on(a - side), _on(a + side), _on(b + side), _on(b - side), col, col)

	func draw_polyline(pts: PackedVector2Array, col: Color, width := 1.0, _aa := false) -> void:
		for i in pts.size() - 1:
			draw_line(pts[i], pts[i + 1], col, width)

	func draw_arc(at: Vector2, r: float, from: float, to: float, n: int, col: Color, width := 1.0, _aa := false) -> void:
		for i in n - 1:
			var a := Vector2.from_angle(lerpf(from, to, i / float(n - 1)))
			var b := Vector2.from_angle(lerpf(from, to, (i + 1) / float(n - 1)))
			quad(_on(at + a * (r - width * 0.5)), _on(at + a * (r + width * 0.5)), _on(at + b * (r + width * 0.5)), _on(at + b * (r - width * 0.5)), col, col)

	func draw_circle(at: Vector2, r: float, col: Color) -> void:
		_fan(_on(at), _x * r, _y * r, col)

	func _fan(mid: Vector3, x: Vector3, y: Vector3, col: Color) -> void:
		var s := v.size()
		v.append(mid)
		uv.append(Vector2.ZERO)
		uv2.append(Vector2.ZERO)
		c.append(col)
		for i in 18:
			var d := Vector2.from_angle(TAU * i / 18.0)
			v.append(mid + x * d.x + y * d.y)
			uv.append(Vector2(1, 0))
			uv2.append(Vector2.ZERO)
			c.append(col)
			ix.append_array(PackedInt32Array([s, s + 1 + i, s + 1 + (i + 1) % 18]))

	## A strip from a to b in the world, its flat side to the camera; hw, hw2: half its width at each end.
	func ribbon(a: Vector3, b: Vector3, hw: float, col: Color, hw2 := -1.0, how := 0.25) -> void:
		var p := near(a + by, how)
		var q := near(b + by, how)
		var a2 := Vector3(p.x, p.y, p.z)
		var b2 := Vector3(q.x, q.y, q.z)
		var side := (b2 - a2).cross((a2 + b2) * 0.5 - eye).normalized()
		var w2 := hw if hw2 < 0.0 else hw2
		quad(a2 - side * hw * p.w, a2 + side * hw * p.w, b2 + side * w2 * q.w, b2 - side * w2 * q.w, col, col)

	func dot(p: Vector3, r: float, col: Color, how := 0.25) -> void:
		var q := near(p + by, how)
		_fan(Vector3(q.x, q.y, q.z), right * r * q.w, up * r * q.w, col)

	## A soft ball of light or smoke.
	func puff(p: Vector3, r: float, col: Color, how := 0.0) -> void:
		var q := near(p + by, how)
		_square(Vector3(q.x, q.y, q.z), r * q.w, col, 1.0)

	func mote(p: Vector3, r: float, col: Color) -> void:
		_square(p + by, r, col, 0.0)

	func _square(at: Vector3, r: float, col: Color, soft: float) -> void:
		var s := v.size()
		var x := right * r
		var y := up * r
		v.append_array(PackedVector3Array([at - x - y, at + x - y, at + x + y, at - x + y]))
		c.append_array(PackedColorArray([col, col, col, col]))
		var k := Vector2(0, soft)
		uv.append_array(PackedVector2Array([k, k, k, k]))
		uv2.append_array(PackedVector2Array([Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]))
		ix.append_array(PackedInt32Array([s, s + 1, s + 2, s, s + 2, s + 3]))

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

# ---------------------------------------------------------------- playing

func tick(delta: float, cam: Camera3D) -> void:
	if live.is_empty():
		if shapes.mesh != null:
			shapes.mesh = null
			_through.mesh = null
		return
	brush.clear()
	brush.eye = cam.position
	brush.right = cam.basis.x
	brush.up = cam.basis.y
	for e in live.duplicate():
		e.t += delta
		if e.t >= e.dur:
			live.erase(e)
			if e.has("node"):
				e.node.queue_free()
			if e.has("after"):
				e.after.call(e.by)
	# (What has just begun, an impact, is drawn from its first moment.)
	for e in live:
		brush.by = e.by
		e.draw.call(brush, clampf(e.t / e.dur, 0.0, 1.0), e)
	shapes.mesh = brush.mesh()
	_through.mesh = shapes.mesh

func _play(dur: float, draw: Callable) -> Dictionary:
	var e := {"t": 0.0, "dur": dur, "by": Vector3.ZERO, "draw": draw}
	live.append(e)
	return e

## The map grew to the west or north: what is playing moves along.
func shift(d: Vector2i) -> void:
	for e in live:
		e.by += Vector3(d.x, 0, d.y)
		if e.has("node"):
			e.node.position += Vector3(d.x, 0, d.y)

func _known(p: Vector3) -> bool:
	return world.seen(floori(p.x), floori(p.z))

## Vfx: draw fn(canvas, k) for `dur` seconds, `pos` pixels from the anchor.
func vfx(pos: Vector2, dur: float, fn: Callable) -> void:
	var at := anchor
	var how := pull
	var lying := flat
	_play(dur, func(b: Brush, k: float, _e):
		b.board(at, how, lying, pos)
		fn.call(b, k))

## Vfx.particles: a burst of small squares about the anchor (sizes and speeds in pixels).
func motes(pos: Vector2, col: Color, amount: int, speed: float, opts: Dictionary) -> void:
	var life := float(opts.get("life", 0.6))
	var late := (1.0 - float(opts.get("explosive", 0.9))) * life
	var size := float(opts.get("size", 3.0)) * PX * 0.5
	var g2: Vector2 = opts.get("gravity", Vector2.ZERO)
	var fall := Vector3(0, -g2.y, 0) * PX
	var damp := float(opts.get("damping", 0.0)) * PX
	var wide := float(opts.get("radius", 0.0)) * PX
	var spread := float(opts.get("spread", 180.0))
	var dir: Vector2 = opts.get("dir", Vector2.UP)
	var ahead := (brush.right * dir.x - brush.up * dir.y).normalized()
	var from := anchor + (brush.right * pos.x - brush.up * pos.y) * PX
	var all: Array = []   # [where from, which way, how fast, when, how big]
	for i in maxi(1, amount):
		var way := _any_way()
		if spread < 180.0:
			way = (ahead + way * tan(deg_to_rad(minf(spread, 80.0))) * randf()).normalized()
		all.append([from + _any_way() * wide * sqrt(randf()), way, speed * PX * randf_range(0.4, 1.0), randf() * late, size * randf_range(0.6, 1.0)])
	var first := col.lightened(0.25)
	_play(life + late, func(b: Brush, k: float, _e):
		for m in all:
			var t: float = k * (life + late) - m[3]
			if t < 0.0 or t > life:
				continue
			var run: float = t if damp <= 0.0 else minf(t, m[2] / damp)
			var a := t / life
			b.mote(m[0] + m[1] * (m[2] * run - 0.5 * damp * run * run) + fall * 0.5 * t * t, m[4], Color(first.lerp(col, a), 1.0 - a)))

static func _any_way() -> Vector3:
	var y := randf_range(-1.0, 1.0)
	var a := randf() * TAU
	var r := sqrt(1.0 - y * y)
	return Vector3(cos(a) * r, y, sin(a) * r)

# ---------------------------------------------------------------- projectiles

## From one place in the world to another, as Vfx.projectile (which gives the time it takes, `travel`).
func projectile(from: Vector3, to: Vector3, style: String, col: Color, travel: float) -> void:
	var way := to - from
	var dist := way.length()
	var dir := way / dist if dist > 0.01 else Vector3.RIGHT
	var hold := pull
	var land := func(by: Vector3) -> void:
		if _known(to + by):
			anchor = to + by
			pull = hold
			flat = false
			Vfx.impact(self, Vector2.ZERO, style, col)
	if style == "lightning":
		var one := dir.cross(Vector3.UP if absf(dir.y) < 0.9 else Vector3.RIGHT).normalized()
		var two := dir.cross(one)
		_play(0.3, func(b: Brush, k: float, e):
			var rng := RandomNumberGenerator.new()
			rng.seed = int(k * 9.0) + 1
			var segs := clampi(int(dist / 0.35), 4, 60)
			var a := (1.0 - k * k) * (0.45 if int(k * 12.0) % 3 == 1 else 1.0)
			var p := from
			for i in range(1, segs + 1):
				var q := from.lerp(to, float(i) / segs)
				if i < segs:
					q += one * rng.randf_range(-0.2, 0.2) + two * rng.randf_range(-0.2, 0.2)
				if _known((p + q) * 0.5 + e.by):
					b.ribbon(p, q, 0.07, Color(col, 0.35 * a))
					b.ribbon(p, q, 0.022, Color(1, 1, 1, a))
				p = q)
		land.call(Vector3.ZERO)
		return
	var fly: Dictionary
	match style:
		"bow", "crossbow":
			var long := 0.42 if style == "bow" else 0.28
			fly = _play(travel, func(b: Brush, k: float, e):
				var p := from.lerp(to, k)
				if not _known(p + e.by):
					return
				var tail := p - dir * long
				b.ribbon(p - dir * minf(dist * k, 1.4), tail, 0.004, Color(1, 1, 1, 0.25), 0.02)
				b.ribbon(tail, p, 0.02, Color("#c89a64"))
				b.ribbon(p - dir * 0.03, p + dir * 0.1, 0.06, Color("#d8dde4"), 0.0)
				b.ribbon(tail - dir * 0.08, tail + dir * 0.04, 0.055, Color(1, 1, 1, 0.9), 0.02))
		"throw":
			var high := minf(dist * 0.2, 0.7)
			var side := dir.cross(Vector3.UP).normalized() if absf(dir.y) < 0.99 else Vector3.RIGHT
			fly = _play(travel, func(b: Brush, k: float, e):
				var p := from.lerp(to, k) + Vector3(0, sin(k * PI) * high, 0)
				if _known(p + e.by):
					var r := dir.rotated(side, -k * TAU * 3.0) * 0.13
					b.ribbon(p - r, p + r, 0.03, Color("#cfd4da"))
					b.dot(p, 0.04, Color.WHITE))
		_:
			# A glowing ball with a fading tail.
			fly = _play(travel, func(b: Brush, k: float, e):
				for j in range(6, 0, -1):
					var kk := k - j * 0.035
					var q := from.lerp(to, kk)
					if kk >= 0.0 and _known(q + e.by):
						b.dot(q, 0.115 - j * 0.013, Color(col, 0.5 * (1.0 - j / 6.0)))
				var p := from.lerp(to, k)
				if _known(p + e.by):
					b.puff(p, 0.42, Color(col, 0.75), 0.25)
					b.dot(p, 0.11, col)
					b.dot(p, 0.05, Color.WHITE))
	fly.after = land

# ---------------------------------------------------------------- areas

const PUFFS := {"fire": 0.75, "rage": 0.5, "cold": 0.5, "poison": 0.65, "acid": 0.55, "necrotic": 0.6, "radiant": 0.5, "thunder": 0.25, "psychic": 0.35, "force": 0.3}

## An area spell or breath: its squares flash, a wave rolls out over them from `center`, and fire, frost or smoke wells up.
func area(center: Vector2, cells: Array, col: Color, style: String) -> void:
	var on := {}          # square -> the height of its ground
	for p in cells:
		var c := Vector2i(Vector2(p))
		if world.seen(c.x, c.y):
			on[c] = world.top_y(c.x, c.y)
	if on.is_empty():
		return
	var far := 0.0
	var tiles := Brush.new()
	for c: Vector2i in on:
		var off := (Vector2(c) + Vector2(0.5, 0.5) - center).abs()
		far = maxf(far, maxf(off.x, off.y))
		var y: float = on[c] + 0.03
		tiles.quad(Vector3(c.x + 0.03, y, c.y + 0.03), Vector3(c.x + 0.97, y, c.y + 0.03), Vector3(c.x + 0.97, y, c.y + 0.97), Vector3(c.x + 0.03, y, c.y + 0.97), Color.WHITE, Color.WHITE, false)
	var floor_node := _instance(0, 0, 0.0)
	floor_node.material_override.set_shader_parameter("pull", 0.05)
	floor_node.mesh = tiles.mesh()
	var flash := style in ["lightning", "radiant", "thunder"]
	var picks: Array = on.keys()
	picks.shuffle()
	var clouds: Array = []   # [where, how big, how late]
	if PUFFS.has(style):
		for i in mini(64, picks.size() * 2):
			var c: Vector2i = picks[i % picks.size()]
			# (Nearest the middle first, as the wave gets there.)
			var late := 0.22 * (Vector2(c) + Vector2(0.5, 0.5)).distance_to(center) / (far + 1.0)
			clouds.append([Vector3(c.x + randf_range(0.2, 0.8), on[c] + randf_range(0.2, 0.9), c.y + randf_range(0.2, 0.8)), randf_range(0.6, 1.0), late + randf() * 0.06])
	var thick: float = PUFFS.get(style, 0.0)
	var hot := Color("#fff0b0") if style == "fire" else col.lightened(0.5)
	var smoke := Color(0.25, 0.2, 0.2) if style == "fire" else col.darkened(0.25)
	var e := _play(0.85, func(b: Brush, k: float, me: Dictionary):
		var a := k / 0.12 if k < 0.12 else 1.0 - (k - 0.12) / 0.88
		var fill := Color(col, 0.5 * a)
		if flash and k < 0.12:
			fill = Color(1, 1, 1, 0.6).lerp(fill, k / 0.12)
		floor_node.material_override.set_shader_parameter("tint", fill)
		# The wave spreads the grid way (diagonals 5 ft), over the area's own squares only.
		var r := 0.16 + (far + 0.5) * Vfx._ease_out(minf(1.0, k * 1.6))
		var n := clampi(ceili(r * 2.0), 2, 60)
		var high := 0.75 * (1.0 - k)
		for s in 4:
			var out := Vector2.from_angle(s * PI * 0.5)
			var along := out.orthogonal()
			var last := Vector3.INF
			for i in n + 1:
				var p := center + out * r + along * r * (2.0 * i / n - 1.0)
				var c := Vector2i((p - out * 0.02).floor())
				var q := Vector3(p.x, on[c] + 0.04, p.y) if on.has(c) else Vector3.INF
				if q != Vector3.INF and last != Vector3.INF:
					var w := Vector3(0, high, 0)
					b.quad(last + me.by, q + me.by, q + w + me.by, last + w + me.by, Color(col.lightened(0.35), 0.8 * (1.0 - k)), Color(col, 0.0), false)
				last = q
		for m in clouds:
			var kk := clampf((k - m[2]) / 0.8, 0.0, 1.0)
			if kk > 0.0 and kk < 1.0:
				b.puff(m[0] + Vector3(0, kk * 0.9, 0), m[1] * (0.7 + 0.8 * Vfx._ease_out(kk)), Color(hot.lerp(col, minf(1.0, kk * 3.0)).lerp(smoke, smoothstep(0.35, 1.0, kk)), thick * sin(PI * sqrt(kk)))))
	e.node = floor_node
	flat = false
	for c in picks.slice(0, 10):
		anchor = Vector3(c.x + 0.5, on[c] + 0.3, c.y + 0.5)
		Vfx._style_particles(self, Vector2.ZERO, col, style, 6 if on.size() > 8 else 10, 22.0)
