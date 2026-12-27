extends Node3D
## The great landmarks of the 3D view (MapStage3D): giant tree, broken tower, volcano, waterfall and fallen colossus
## (Landmarks), drawn true to scale: a 400 ft volcano stands 80 squares high. The map's own squares (trunk, ring wall,
## crater, cliff) are Ground3D's as ever, 10 ft high; the body here is only a picture that rises from them. Nothing is
## picked, blocked or lit by it: the pointer goes through it to the ground.
##
## It never hides play. Close by, or with the view on its ground, it fades away down to those 10 ft walls; from afar it
## stands whole. Whatever else lies behind it shows through a hole, as behind walls: creatures, the ground pointed at,
## and (when near) the middle of the view.
##
## It is there once a player has seen any of its ground, and then all of it: its kind, place and height are what the
## log told the party when they made it out from afar. Its shape gives away nothing of the ground under it.

const Ground3D := preload("res://scripts/ui/ground_3d.gd")
const FT := 0.2
const S := 40            # squares a side (Landmarks.N chunks)
const MID := Vector2(20, 20)

## What a face is made of, for the shader.
enum {ROCK, BLOCKS, BARK, LEAVES, WATER, LAVA, CARVED}

## The middle of what is in the way on the ground (the trunk, not the crown), and half its size: with the view on that,
## or a few squares off, the body is gone.
const CORE := {"giant_tree": [Vector2(20, 21), Vector2(3, 3)], "broken_tower": [MID, Vector2(6, 6)], "volcano": [MID, Vector2(11, 11)],
	"waterfall": [Vector2(20, 7.5), Vector2(16, 3.5)], "colossus": [Vector2(20, 18.5), Vector2(15, 5)]}

var world: Ground3D
var bodies := {}               # landmark key -> {"node", "mat", "mist", "kind", "rect" (world squares), "at" (its middle in the world), "tall", "shown", "seen_from" (squares its light is read at), "key"}
var built_usec := 0            # the slowest body built so far (the speed check reads it)
var _near_key := 0
var _near: Array = []          # the landmarks whose ground reaches onto the map
var _lit_key := 0

static var _solid: Shader
static var _mist: Shader

const HEAD := """
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform vec4 lit = vec4(1.0);          // the light on its ground, and how well that is in sight
uniform float shown = 1.0;             // 0: faded away
uniform vec4 middle = vec4(0.0);       // the point looked at, and how wide a hole it gets (at its distance)
uniform int past_n = 0;
uniform vec4 past_at[24];
uniform vec3 eye = vec3(0.0);
varying vec3 wpos;
varying vec3 own;   // the place on the body itself

float hole(vec4 p) {
	vec3 d = p.xyz - eye;
	float far = length(d);
	d /= far;
	vec3 q = wpos - eye;
	float t = dot(q, d);
	return t > 0.0 && t < far - 0.35 ? length(q - d * t) * far / (t * p.w) : 9.0;
}

// How much of it is left at this point (1: all).
float left_of() {
	float keep = shown * smoothstep(1.5, 6.0, length(wpos - eye));
	for (int k = 0; k < past_n; k++) {
		keep = min(keep, smoothstep(0.7, 1.15, hole(past_at[k])));
	}
	if (middle.w > 0.01) {
		// Near by, all that stands nearer than the point looked at goes; no hard cut where that ends.
		float far = length(middle.xyz - eye);
		float t = dot(wpos - eye, (middle.xyz - eye) / far);
		keep = min(keep, max(smoothstep(0.7, 1.3, hole(middle)), smoothstep(far - 7.0, far - 0.5, t)));
	}
	return keep;
}

vec3 lighted(vec3 col, float glow) {
	col *= max(lit.rgb, vec3(glow));
	float past = 1.0 - smoothstep(0.42, 0.75, lit.a);
	col = mix(col, vec3(dot(col, vec3(0.299, 0.587, 0.114))) * vec3(0.96, 0.98, 1.08), 0.5 * past);
	return col * lit.a;
}
"""
const SOLID := """
// UV: the place on its surface (squares); UV2.x: what it is made of. COLOR: its colour.
void vertex() {
	own = VERTEX;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float keep = left_of();
	if (keep < 1.0) {
		ivec2 b = ivec2(FRAGCOORD.xy) & ivec2(3);   // a 4 x 4 screen of dots
		int m = (b.x ^ b.y) & 1;
		int n = ((b.x ^ b.y) >> 1) & 1;
		if (keep < (float(m * 8 + (b.y & 1) * 4 + n * 2 + ((b.y >> 1) & 1)) + 0.5) / 16.0) discard;
	}
	int what = int(UV2.x + 0.5);
	vec3 col = COLOR.rgb;
	float glow = 0.0;
	float big = texture(noise_tex, UV * 0.021).g;
	float fine = texture(noise_tex, UV * 0.13).g;
	if (what == 0) {          // rock, in layers
		float bed = texture(noise_tex, vec2(UV.x * 0.02, UV.y * 0.11)).g;
		col *= 0.55 + 0.35 * bed + 0.3 * fine + 0.25 * big;
	} else if (what == 1) {   // dressed stone: courses two and a half feet high
		float row = floor(UV.y * 2.0);
		vec2 q = vec2(UV.x + 0.5 * mod(row, 2.0), UV.y * 2.0);
		vec2 f = abs(fract(q) - 0.5);
		vec2 fw = fwidth(q);
		float crowd = 1.0 - smoothstep(0.15, 0.5, max(fw.x, fw.y));
		float gap = max(smoothstep(0.47 - fw.x, 0.48, f.x), smoothstep(0.44 - fw.y, 0.46, f.y)) * crowd;
		float one = fract(sin(dot(floor(q), vec2(12.99, 78.23))) * 437.5);
		col *= (0.7 + 0.25 * fine + 0.25 * big + 0.16 * (one - 0.5) * crowd) * (1.0 - 0.5 * gap);
	} else if (what == 2) {   // bark: long furrows
		float fur = texture(noise_tex, vec2(UV.x * 0.22, UV.y * 0.025)).g;
		col *= 0.35 + 0.95 * fur + 0.2 * big;
	} else if (what == 3) {   // leaves
		col *= 0.55 + 0.6 * fine + 0.3 * big;
	} else if (what == 4) {   // falling water
		float a = texture(noise_tex, vec2(UV.x * 0.16, UV.y * 0.012 + TIME * 0.16)).g;
		float b2 = texture(noise_tex, vec2(UV.x * 0.37 + 0.3, UV.y * 0.03 + TIME * 0.27)).g;
		col = mix(col, vec3(0.9, 0.95, 0.98), smoothstep(0.42, 0.68, a * 0.6 + b2 * 0.45));
	} else if (what == 5) {   // molten rock
		float a = texture(noise_tex, vec2(UV.x * 0.09, UV.y * 0.05 + TIME * 0.006)).g;
		col = mix(vec3(0.45, 0.08, 0.02), vec3(1.0, 0.62, 0.18), smoothstep(0.35, 0.62, a));
		glow = 1.0;
	} else {                  // carved stone, worn
		vec2 q = own.xz + own.y * vec2(0.8, 0.6);
		fine = texture(noise_tex, q * 0.13).g;
		col *= 0.72 + 0.3 * fine + 0.25 * texture(noise_tex, q * 0.021).g;
		float moss = smoothstep(0.48, 0.62, texture(noise_tex, q * 0.03 + 0.4).g) * 0.55;
		col = mix(col, vec3(0.24, 0.3, 0.17) * (0.7 + 0.6 * fine), moss);
	}
	col = lighted(col, glow);
	ALBEDO = col * (1.0 - 0.6 * glow);
	EMISSION = col * glow * 0.8;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
"""
## Smoke and spray: puffs that rise from one spot, swell and thin out. UV.x: when each sets out; UV.y: how big.
const MIST := """
uniform vec3 drift = vec3(5.0, 20.0, 2.0);
uniform vec2 swell = vec2(2.0, 6.0);
uniform vec4 tint : source_color = vec4(0.5, 0.48, 0.5, 0.5);
uniform vec3 under = vec3(0.0);   // the light on it from below, near where it starts
uniform float pace = 0.05;
varying float age;
void vertex() {
	age = fract(TIME * pace + UV.x);
	vec3 at = COLOR.rgb * 2.0 - 1.0;
	VERTEX = VERTEX * mix(swell.x, swell.y, sqrt(age)) * UV.y + drift * vec3(age * age, age, age * age) + at * swell.x * vec3(1.0, 0.2, 1.0);
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	float soft = smoothstep(0.1, 0.75, dot(normalize(NORMAL), normalize(VIEW)));
	vec3 col = tint.rgb * (0.8 + 0.4 * texture(noise_tex, UV + wpos.xy * 0.02).g);
	ALBEDO = lighted(col, 0.0) + under * pow(1.0 - age, 5.0) * lit.a;
	ALPHA = tint.a * soft * smoothstep(0.0, 0.12, age) * pow(1.0 - age, 1.4) * left_of();
}
"""

func _init() -> void:
	if _solid == null:
		_solid = Shader.new()
		_solid.code = "shader_type spatial;\nrender_mode cull_back, shadows_disabled;\n" + HEAD + SOLID
		_mist = Shader.new()
		_mist.code = "shader_type spatial;\nrender_mode unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled;\n" + HEAD + MIST

# ---------------------------------------------------------------- which are there

## Bring them up to date with the ground (call after Ground3D.refresh()).
func sync() -> void:
	_find_near()
	var keep := {}
	for l: Dictionary in _near:
		var r: Rect2i = _ground_of(l)
		if world.low_walls or world.pic_top or not _seen(l, r):
			continue
		var key := str(l.key)
		keep[key] = true
		var feet := _feet(l, r)
		var season := _season(r) if str(l.kind) == "giant_tree" else 0
		var made := hash([str(l.kind), _world_rect(l), feet, season])
		if bodies.has(key) and bodies[key].key == made:
			continue
		if bodies.has(key):
			_drop(key)
		var t0 := Time.get_ticks_usec()
		_raise(l, r, feet, season, made)
		built_usec = maxi(built_usec, Time.get_ticks_usec() - t0)
		_lit_key = 0
	for key in bodies.keys():
		if not keep.has(key):
			_drop(key)
	_light()

func _drop(key: String) -> void:
	bodies[key].node.visible = false
	bodies[key].node.queue_free()
	bodies.erase(key)

func _find_near() -> void:
	var strm = world.state.get("stream", null)
	if not strm is Dictionary or world.w == 0 or not Landmarks.on(strm):
		_near = []
		_near_key = 0
		return
	var key := hash([world._ox, world._oy, world.w, world.h, Landmarks._world_key(strm)])
	if key == _near_key:
		return
	_near_key = key
	var here := Vector2i(world._ox + world.w / 2, world._oy + world.h / 2)
	var map := Rect2i(world._ox, world._oy, world.w, world.h)
	_near = Landmarks.near(strm, Vector2i(floori(here.x / 20.0), floori(here.y / 20.0)), 1).filter(func(l): return map.intersects(_world_rect(l)))

static func _world_rect(l: Dictionary) -> Rect2i:
	return Rect2i(int(l.ck[0]) * Landmarks.CHUNK, int(l.ck[1]) * Landmarks.CHUNK, S, S)

## Its 40 x 40 squares on the map as it lies now.
func _ground_of(l: Dictionary) -> Rect2i:
	var r := _world_rect(l)
	return Rect2i(r.position - Vector2i(world._ox, world._oy), r.size)

## Whether any square of its own ground is known.
func _seen(l: Dictionary, r: Rect2i) -> bool:
	var own: PackedByteArray = Landmarks.plan(world.state.stream, l).cells
	var on := r.intersection(Rect2i(0, 0, world.w, world.h))
	for y in range(on.position.y, on.end.y):
		for x in range(on.position.x, on.end.x):
			if own[(y - r.position.y) * S + x - r.position.x] != Landmarks.KEEP and world.seen(x, y):
				return true
	return false

## The parts a body stands on, each as [middle, half its size] in its own squares.
static func _parts(kind: String, flip: bool) -> Array:
	match kind:
		"giant_tree":
			return [[Vector2(20, 21), Vector2(4, 4)]]
		"broken_tower":
			return [[MID, Vector2(7, 7)]]
		"volcano":
			return [[MID, Vector2(19, 19)]]
		"waterfall":
			return [[Vector2(12, 7.5), Vector2(8, 4)], [Vector2(20, 7.5), Vector2(3, 4)], [Vector2(31.5, 7.5), Vector2(8, 4)]]
	var out := []
	for q in [[8.5, 18.5, 3.5, 3.5], [19, 18.5, 6, 4.5], [28.5, 16.5, 2.5, 1.5], [28.5, 20.5, 2.5, 1.5], [33.5, 16.5, 2.5, 1.5], [15.5, 12, 1.5, 2], [20.5, 27, 1.5, 3]]:
		out.append([Vector2(S - q[0] if flip else q[0], q[1]), Vector2(q[2], q[3])])
	return out

## Whether a colossus lies with its head to the east.
func _flipped(l: Dictionary) -> bool:
	if str(l.kind) != "colossus":
		return false
	var own: PackedByteArray = Landmarks.plan(world.state.stream, l).cells
	return [Vector2i(14, 11), Vector2i(15, 12), Vector2i(16, 11)].any(func(q): return own[q.y * S + q.x] != EngineBase.WALL)   # an arm lies there, or not

## The lowest ground under each of its parts, in feet.
func _feet(l: Dictionary, r: Rect2i) -> Array:
	var out := []
	for p in _parts(str(l.kind), _flipped(l)):
		var lo := 1 << 20
		for y in range(floori(p[0].y - p[1].y), ceili(p[0].y + p[1].y), 2):
			for x in range(floori(p[0].x - p[1].x), ceili(p[0].x + p[1].x), 2):
				lo = mini(lo, world._ground_ft(r.position.x + x, r.position.y + y))
		out.append(lo)
	return out

# ---------------------------------------------------------------- light and fading

## As light as the ground they stand on: the best lit and best seen of it.
func _light() -> void:
	var key := hash([world.shade_key(), world._ox, world._oy])
	if key == _lit_key:
		return
	_lit_key = key
	for b: Dictionary in bodies.values():
		var o: Vector2i = b.rect.position - Vector2i(world._ox, world._oy)
		var sum := Color(0, 0, 0, 0)
		var n := 0
		var best := 0.0
		for y in range(1, S, 3):
			for x in range(1, S, 3):
				var c := o + Vector2i(x, y)
				if not world._on_map(c):
					continue
				var t := world.shade_img.get_pixel(c.x, c.y)
				if t.a > best + 0.02:
					best = t.a
					sum = Color(0, 0, 0, 0)
					n = 0
				if t.a > best - 0.02 and t.a > 0.0:
					sum += t
					n += 1
		var lit := Vector4(0.4, 0.42, 0.5, 0.42)   # only a corner of it seen, between the squares asked: as remembered
		if n > 0:
			lit = Vector4(sum.r / n * 1.3, sum.g / n * 1.3, sum.b / n * 1.3, best)
		b.lit = lit
		_set_param(b, "lit", lit)

static func _set_param(b: Dictionary, what: String, v) -> void:
	b.mat.set_shader_parameter(what, v)
	if b.mist != null:
		b.mist.set_shader_parameter(what, v)

## How far away the camera must be for all of a landmark so tall to stand.
static func whole_at(tall: float) -> float:
	return 24.0 + 1.1 * tall

## Whether a body stands with the view on `look` from `dist` away: always from afar, but not near by with the view on
## its ground or close to it. (What it does now holds on a little, or it would flicker at the edge.)
static func stands(b: Dictionary, look: Vector2, dist: float) -> bool:
	var now: float = 0.5 if b.up else -0.5
	return is_afar(b, dist) or ((look - b.mid).abs() - b.half).max(Vector2.ZERO).length() > 4.0 - now

static func is_afar(b: Dictionary, dist: float) -> bool:
	return dist > whole_at(b.tall) * (0.92 if b.afar else 1.0)

## Each frame: `look` is the point looked at (squares), `at` the same in the 3D world.
func tick(delta: float, eye: Vector3, at: Vector3, dist: float) -> void:
	for b: Dictionary in bodies.values():
		b.mid = Vector2(b.node.position.x, b.node.position.z) + b.at
		b.up = stands(b, Vector2(at.x, at.z), dist)
		b.afar = is_afar(b, dist)
		var first: bool = b.shown < 0.0
		b.shown = float(b.up) if first else move_toward(b.shown, float(b.up), delta * 3.0)
		b.near = float(not b.afar) if first else move_toward(b.near, float(not b.afar), delta * 3.0)
		b.node.visible = b.shown > 0.0
		if not b.node.visible:
			continue
		_set_param(b, "shown", b.shown)
		_set_param(b, "eye", eye)
		_set_param(b, "middle", Vector4(at.x, at.y, at.z, dist * 2.0 * b.near))
		var past := world.past.duplicate()
		var n := mini(past.size(), Ground3D.PAST_MAX)
		past.resize(Ground3D.PAST_MAX)
		_set_param(b, "past_n", n)
		_set_param(b, "past_at", past)

func shift(d: Vector2i) -> void:
	for b in bodies.values():
		b.node.position += Vector3(d.x, 0, d.y)
	_near_key = 0
	_lit_key = 0

# ---------------------------------------------------------------- building one

func _raise(l: Dictionary, r: Rect2i, feet: Array, season: int, made: int) -> void:
	var kind := str(l.kind)
	var m := Body.new()
	m.rng.seed = hash([str(l.key), kind])
	var ys := feet.map(func(f): return f * FT)
	var tall := float(l.height) * FT
	var node := Node3D.new()
	var mist: ShaderMaterial = null
	match kind:
		"giant_tree":
			_tree(m, ys[0], tall, season)
		"broken_tower":
			_tower(m, ys[0], tall)
		"volcano":
			_volcano(m, ys[0], tall)
			mist = _puffs(node, Vector3(20, ys[0] + tall - 4.0, 20), Vector3(9, 34, 4), Vector2(3.4, 9.0), Color(0.4, 0.38, 0.4, 0.62), 0.035, 16)
			mist.set_shader_parameter("under", Vector3(0.75, 0.24, 0.05))
		"waterfall":
			_waterfall(m, ys, tall)
			mist = _puffs(node, Vector3(20, ys[1], 11.5), Vector3(0.5, 6, 3), Vector2(1.8, 3.6), Color(0.86, 0.92, 0.96, 0.4), 0.16, 12)
		_:
			_colossus(m, ys, _flipped(l))
	var mi := MeshInstance3D.new()
	mi.mesh = m.mesh()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # it would lie over the whole board, and come and go with the fading
	var mat := ShaderMaterial.new()
	mat.shader = _solid
	mat.set_shader_parameter("noise_tex", Ground3D._noise[0])
	mi.material_override = mat
	node.add_child(mi)
	node.position = Vector3(r.position.x, 0, r.position.y)
	add_child(node)
	bodies[str(l.key)] = {"node": node, "mat": mat, "mist": mist, "kind": kind, "rect": _world_rect(l), "at": CORE[kind][0], "half": CORE[kind][1], "tall": tall,
		"mid": Vector2(r.position) + CORE[kind][0], "shown": -1.0, "near": 0.0, "up": true, "afar": false, "lit": Vector4.ONE, "key": made, "top": mi.mesh.get_aabb().end.y - float(ys[mini(1, ys.size() - 1)])}

## Snow or fallen leaves on its ground: the ground code most of what is known of it lies under, or 0.
func _season(r: Rect2i) -> int:
	var n := {}
	for y in range(1, S, 3):
		for x in range(1, S, 3):
			var c := r.position + Vector2i(x, y)
			if world.seen(c.x, c.y):
				var gc: int = world._code(c.y * world.w + c.x)
				n[gc] = n.get(gc, 0) + 1
	for gc in [MapGenerator.G_SNOW, MapGenerator.G_AUTUMN]:
		if n.get(gc, 0) * 4 > n.values().reduce(func(a, b): return a + b, 0):
			return gc
	return 0

func _puffs(node: Node3D, at: Vector3, drift: Vector3, swell: Vector2, tint: Color, pace: float, count: int) -> ShaderMaterial:
	var m := Body.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in count:
		m.lump(Vector3.ZERO, Vector3.ONE, 0, Color(rng.randf(), rng.randf(), rng.randf()), 9, 6, 0.0)
		var u := Vector2((i + rng.randf() * 0.5) / count, rng.randf_range(0.7, 1.25))
		for j in range(m.uv.size() - 9 * 6 * 6, m.uv.size()):
			m.uv[j] = u
	for j in m.v.size():
		m.n[j] = m.v[j].normalized()   # round, not faceted
	var mat := ShaderMaterial.new()
	mat.shader = _mist
	mat.set_shader_parameter("noise_tex", Ground3D._noise[0])
	mat.set_shader_parameter("drift", drift)
	mat.set_shader_parameter("swell", swell)
	mat.set_shader_parameter("tint", tint)
	mat.set_shader_parameter("pace", pace)
	var mi := MeshInstance3D.new()
	mi.mesh = m.mesh()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = at
	mi.custom_aabb = AABB(Vector3(-20, -10, -20), Vector3(50, drift.y + 30, 50))   # (the shader moves it)
	node.add_child(mi)
	return mat

class Body:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var rng := RandomNumberGenerator.new()

	func tri(a: Vector3, b: Vector3, d: Vector3, ua: Vector2, ub: Vector2, ud: Vector2, what: int, col: Color) -> void:
		var nn := (d - a).cross(b - a)
		if nn.length_squared() < 1e-9:
			nn = Vector3.UP
		nn = nn.normalized()
		v.append_array(PackedVector3Array([a, b, d]))
		n.append_array(PackedVector3Array([nn, nn, nn]))
		c.append_array(PackedColorArray([col, col, col]))
		uv.append_array(PackedVector2Array([ua, ub, ud]))
		uv2.append_array(PackedVector2Array([Vector2(what, 0), Vector2(what, 0), Vector2(what, 0)]))

	## A flat face; its corners run clockwise as seen from its front, from its top left.
	func quad(a: Vector3, b: Vector3, d: Vector3, e: Vector3, what: int, col: Color, u0 := 0.0, u1 := -1.0) -> void:
		if u1 < u0:
			u1 = u0 + maxf(a.distance_to(b), e.distance_to(d))
		var flat := absf(a.y - e.y) < 0.01 and absf(b.y - d.y) < 0.01
		var ua := Vector2(a.x, a.z) if flat else Vector2(u0, a.y)
		var ub := Vector2(b.x, b.z) if flat else Vector2(u1, b.y)
		var ud := Vector2(d.x, d.z) if flat else Vector2(u1, d.y)
		var ue := Vector2(e.x, e.z) if flat else Vector2(u0, e.y)
		tri(a, b, d, ua, ub, ud, what, col)
		tri(a, d, e, ua, ud, ue, what, col)

	## Skin between rings of points (each ring's points run the same way round: clockwise from above for ones that
	## stand on each other from the bottom up). `cols`: a colour for each strip.
	func skin(rings: Array, what: int, cols: Array, closed := true) -> void:
		var count: int = rings[0].size()
		for i in rings.size() - 1:
			var lo: PackedVector3Array = rings[i]
			var hi: PackedVector3Array = rings[i + 1]
			var col: Color = cols[mini(i, cols.size() - 1)]
			var u := 0.0
			for k in (count if closed else count - 1):
				var k2 := (k + 1) % count
				var w := lo[k].distance_to(lo[k2])
				quad(hi[k2], hi[k], lo[k], lo[k2], what, col * (0.94 + 0.12 * rng.randf()), -u - w, -u)
				u += w

	## A lid over a ring, seen from above.
	func lid(ring: PackedVector3Array, what: int, col: Color) -> void:
		var mid := Vector3.ZERO
		for p in ring:
			mid += p / ring.size()
		for k in ring.size():
			var a := ring[k]
			var b := ring[(k + 1) % ring.size()]
			tri(mid, a, b, Vector2(mid.x, mid.z), Vector2(a.x, a.z), Vector2(b.x, b.z), what, col)

	func ring(mid: Vector3, r: float, sides: int, rough := 0.0, wave: Callable = Callable()) -> PackedVector3Array:
		var out := PackedVector3Array()
		for k in sides:
			var a := TAU * k / sides
			var q := r * (1.0 + rng.randf_range(-rough, rough)) * (float(wave.call(a)) if wave.is_valid() else 1.0)
			out.append(mid + Vector3(cos(a) * q, 0, sin(a) * q))
		return out

	## A round lump with flat facets, `half` its size each way.
	func lump(mid: Vector3, half: Vector3, what: int, col: Color, sides := 9, rows := 5, rough := 0.1) -> void:
		var rings: Array = []
		var cols: Array = []
		for i in rows + 1:
			var a := PI * i / rows - PI * 0.5
			var rr := PackedVector3Array()
			for k in sides:
				var t := TAU * (k + 0.5 * (i & 1)) / sides
				var q := 1.0 + rng.randf_range(-rough, rough)
				rr.append(mid + Vector3(cos(t) * cos(a) * half.x, sin(a) * half.y, sin(t) * cos(a) * half.z) * (q if i > 0 and i < rows else 1.0))
			rings.append(rr)
			cols.append(col * (0.72 + 0.36 * (i + 0.5) / rows) if rough > 0.0 else col)
		skin(rings, what, cols)

	## A round beam from a to b.
	func limb(a: Vector3, b: Vector3, r0: float, r1: float, what: int, col: Color, sides := 7) -> void:
		var d := (b - a).normalized()
		var x := d.cross(Vector3.UP if absf(d.y) < 0.95 else Vector3.RIGHT).normalized()
		var z := d.cross(x)
		var rings: Array = [PackedVector3Array(), PackedVector3Array()]
		for k in sides:
			var t := TAU * k / sides
			var o := x * cos(t) + z * sin(t)
			rings[0].append(a + o * r0)
			rings[1].append(b + o * r1)
		if (rings[0][1] - rings[0][0]).cross(d).dot(rings[0][0] - a) > 0.0:   # so that it faces outward
			rings[0].reverse()
			rings[1].reverse()
		skin(rings, what, [col])

	func box(lo: Vector3, hi: Vector3, what: int, col: Color) -> void:
		var r0 := PackedVector3Array([Vector3(hi.x, lo.y, lo.z), Vector3(hi.x, lo.y, hi.z), Vector3(lo.x, lo.y, hi.z), Vector3(lo.x, lo.y, lo.z)])
		var r1 := PackedVector3Array()
		for p in r0:
			r1.append(Vector3(p.x, hi.y, p.z))
		skin([r0, r1], what, [col])
		lid(r1, what, col * 1.1)

	func mesh() -> ArrayMesh:
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_NORMAL] = n
		arr[Mesh.ARRAY_COLOR] = c
		arr[Mesh.ARRAY_TEX_UV] = uv
		arr[Mesh.ARRAY_TEX_UV2] = uv2
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		return m

# ---------------------------------------------------------------- the five

## A trunk seven squares across that splits into great boughs under a crown as wide as its clearing.
static func _tree(m: Body, y: float, tall: float, season: int) -> void:
	var bark := Color(0.44, 0.37, 0.26)
	var mid := Vector3(20, y, 21)
	var lobes := func(a: float) -> float: return 1.0 + 0.1 * sin(a * 5.0) + 0.05 * sin(a * 9.0 + 1.0)
	var rings: Array = []
	for q in [[1.9, 3.95], [3.4, 3.3], [6.0, 2.75], [10.0, 2.45], [15.0, 2.4], [19.0, 2.7], [22.0, 1.6]]:
		rings.append(m.ring(mid + Vector3(0, q[0], 0), q[1], 18, 0.03, lobes))
	m.skin(rings, BARK, [bark * 0.8, bark * 0.92, bark])
	m.lid(rings[-1], BARK, bark)
	var greens: Array = [Color(0.25, 0.44, 0.2), Color(0.31, 0.51, 0.23), Color(0.38, 0.57, 0.27)]
	if season == MapGenerator.G_AUTUMN:
		greens = [Color(0.66, 0.3, 0.12), Color(0.78, 0.44, 0.14), Color(0.84, 0.58, 0.2)]
	elif season == MapGenerator.G_SNOW:
		greens = [Color(0.5, 0.58, 0.56), Color(0.72, 0.79, 0.82), Color(0.86, 0.91, 0.96)]
	var top := tall - 1.9
	for ring in [[9, 10.2, 0.56, 5.0, 0], [7, 6.6, 0.74, 5.4, 1], [1, 0.0, 0.92, 6.0, 2]]:
		for i in ring[0]:
			var a: float = TAU * (i + 0.35 * m.rng.randf()) / ring[0] + ring[4] * 0.4
			var at := mid + Vector3(cos(a) * ring[1], top * ring[2] + m.rng.randf_range(-1.2, 1.2), sin(a) * ring[1])
			var r: float = ring[3] * m.rng.randf_range(0.9, 1.1)
			if ring[4] == 2:
				at.y = y + tall - r * 0.72
			else:
				m.limb(mid + Vector3(cos(a) * 1.5, 13.0 + 2.5 * ring[4] + m.rng.randf() * 2.0, sin(a) * 1.5), at - Vector3(0, 0.8, 0), 0.85, 0.35, BARK, bark)
			m.lump(at, Vector3(r, r * 0.72, r), LEAVES, greens[ring[4]], 11, 6, 0.12)
			for j in 2:   # smaller clumps break its outline
				var b: float = a + m.rng.randf_range(-1.2, 1.2)
				m.lump(at + Vector3(cos(b) * r * 0.7, m.rng.randf_range(-1.0, 1.0) if ring[4] < 2 else -2.0, sin(b) * r * 0.7), Vector3.ONE * r * 0.5, LEAVES, greens[mini(2, ring[4] + j)], 8, 5, 0.14)

## Its ring wall two squares thick, whole on the west, torn down in steps towards the breach in the east.
static func _tower(m: Body, y: float, tall: float) -> void:
	var stone := Color(0.41, 0.39, 0.44)
	var n := 40
	var tops: Array = []
	for i in n:
		var a := TAU * (i + 0.5) / n
		var d := absf(wrapf(a, -PI, PI))   # 0: east
		var t := 0.0
		if d > 0.78:
			t = lerpf(2.6, tall - 1.0, pow(clampf((d - 0.78) / 1.35, 0.0, 1.0), 0.8))
			if t < tall - 1.5:
				t = roundf((t + m.rng.randf_range(-1.4, 1.4)) * 2.0) / 2.0
			elif i % 2 == 0:
				t += 1.0   # battlements
		tops.append(maxf(t, 0.0) if t > 2.0 else 0.0)
	var at := func(k: int, r: float, h: float) -> Vector3:
		var a := TAU * k / n
		var q: float = r - 0.022 * h
		return Vector3(20 + cos(a) * q, y + h, 20 + sin(a) * q)
	for i in n:
		var t: float = tops[i]
		if t <= 0.0:
			continue
		var u := i * TAU * 7.0 / n
		var wide := TAU * 7.0 / n
		m.quad(at.call(i + 1, 7.05, t), at.call(i, 7.05, t), at.call(i, 7.05, 1.9), at.call(i + 1, 7.05, 1.9), BLOCKS, stone, u, u + wide)
		m.quad(at.call(i, 5.1, t), at.call(i + 1, 5.1, t), at.call(i + 1, 5.1, 1.9), at.call(i, 5.1, 1.9), BLOCKS, stone * 0.72, u, u + wide)
		m.quad(at.call(i, 5.1, t), at.call(i, 7.05, t), at.call(i + 1, 7.05, t), at.call(i + 1, 5.1, t), BLOCKS, stone * 1.12)
		var before: float = tops[(i + n - 1) % n]
		var after: float = tops[(i + 1) % n]
		if before < t:
			var lo := maxf(1.9, before)
			m.quad(at.call(i, 7.05, t), at.call(i, 5.1, t), at.call(i, 5.1, lo), at.call(i, 7.05, lo), BLOCKS, stone * 0.85)
		if after < t:
			var lo := maxf(1.9, after)
			m.quad(at.call(i + 1, 5.1, t), at.call(i + 1, 7.05, t), at.call(i + 1, 7.05, lo), at.call(i + 1, 5.1, lo), BLOCKS, stone * 0.85)
		# Windows, one above the other, turning as the stair inside does.
		for f in 3:
			var h := 4.5 + f * 4.4
			if (i + f * 3) % 8 == 4 and t > h + 2.5:
				for s in [[7.09, 1], [5.06, 0]]:
					var a0: Vector3 = at.call(i + s[1], s[0], h + 1.5).lerp(at.call(i + 1 - s[1], s[0], h + 1.5), 0.22)
					var a1: Vector3 = at.call(i + s[1], s[0], h + 1.5).lerp(at.call(i + 1 - s[1], s[0], h + 1.5), 0.78)
					m.quad(a0, a1, a1 - Vector3(0, 1.5, 0), a0 - Vector3(0, 1.5, 0), CARVED, Color(0.09, 0.08, 0.11))
		# What is left of its two upper floors.
		for h: float in [6.4, 11.6]:
			if t > h + 1.0:
				var deep := 5.1 - 2.6 * (0.5 + 0.5 * m.rng.randf()) * clampf((t - h) / 6.0, 0.2, 1.0)
				m.quad(at.call(i, deep, h), at.call(i, 5.1, h), at.call(i + 1, 5.1, h), at.call(i + 1, deep, h), BARK, Color(0.6, 0.44, 0.3))
				m.quad(at.call(i, deep, h), at.call(i + 1, deep, h), at.call(i + 1, deep, h - 0.35), at.call(i, deep, h - 0.35), BARK, Color(0.42, 0.3, 0.2))

## A steep cone, hollow at the top, with fire in it and fire running down.
static func _volcano(m: Body, y: float, tall: float) -> void:
	var sides := 26
	var ribs := func(a: float) -> float: return 1.0 + 0.05 * sin(a * 7.0) + 0.04 * sin(a * 11.0 + 2.0)
	var rings: Array = []
	var cols: Array = []
	for q in [[0.0, 18.2], [0.07, 17.1], [0.15, 15.9], [0.25, 14.5], [0.36, 12.7], [0.48, 10.9], [0.6, 9.3], [0.72, 7.9], [0.83, 6.8], [0.92, 6.0], [0.985, 5.4]]:
		rings.append(m.ring(Vector3(20, y + tall * q[0], 20), q[1], sides, 0.035, ribs))
		cols.append(Color(0.42, 0.37, 0.35).lerp(Color(0.24, 0.21, 0.22), clampf(q[0] * 1.6, 0.0, 1.0)))
	for k in sides:   # a ragged lip
		rings[-1][k].y += m.rng.randf_range(-1.4, tall * 0.015)
	m.skin(rings, ROCK, cols)
	var lip: PackedVector3Array = rings[-1]
	var floor_y := y + tall - 6.0
	var pool := PackedVector3Array()
	for p in lip:
		pool.append(Vector3(20 + (p.x - 20) * 0.72, floor_y, 20 + (p.z - 20) * 0.72))
	var lip2 := lip.duplicate()
	lip2.reverse()
	var pool2 := pool.duplicate()
	pool2.reverse()
	m.skin([pool2, lip2], ROCK, [Color(0.5, 0.26, 0.18)])
	m.lid(pool, LAVA, Color.WHITE)
	# Streams of fire down its sides, lying just over the rock.
	for s in [[3, 9], [11, 6], [17, 8], [22, 4]]:
		var k: int = s[0]
		for i in s[1]:
			var hi: PackedVector3Array = rings[rings.size() - 1 - i]
			var lo: PackedVector3Array = rings[rings.size() - 2 - i]
			var wide: float = 0.5 * (1.0 - float(i) / s[1]) + 0.12
			var out := Vector3(cos(TAU * (k + 0.5) / sides), 0.1, sin(TAU * (k + 0.5) / sides)) * 0.12
			var w2: float = 0.5 * (1.0 - float(i + 1) / s[1]) + 0.12
			m.quad(hi[(k + 1) % sides].lerp(hi[k], 0.5 - wide * 0.5) + out, hi[(k + 1) % sides].lerp(hi[k], 0.5 + wide * 0.5) + out,
				lo[(k + 1) % sides].lerp(lo[k], 0.5 + w2 * 0.5) + out, lo[(k + 1) % sides].lerp(lo[k], 0.5 - w2 * 0.5) + out, LAVA, Color.WHITE)

## A cliff of rough pillars, highest in the middle, where the water comes over a lip and falls into the pool.
static func _waterfall(m: Body, ys: Array, tall: float) -> void:
	var rock := Color(0.5, 0.42, 0.33)
	var base: float = ys.min()
	var x := 4.0
	while x < 39.5:
		var wide := minf(m.rng.randf_range(1.8, 3.2), 40.0 - x)
		var fall := x + wide > 17.0 and x < 23.0
		if x < 17.0 and x + wide > 16.0:
			wide = 17.0 - x
			fall = false
		if fall:
			wide = 23.0 - x if x + wide > 21.5 else wide
		var mid := x + wide * 0.5
		var off := absf(mid - 20.0) - 3.0
		var high := tall * (1.0 if off < 3.5 else clampf(1.05 - (off - 3.5) * (0.055 if mid < 20.0 else 0.048), 0.2, 1.0)) * (1.0 if fall else m.rng.randf_range(0.93, 1.05 if off > 3.5 else 1.0))
		var front := 7.4 if fall else m.rng.randf_range(10.6, 11.1)
		var back := m.rng.randf_range(3.0, 3.6)
		var rings: Array = []
		var cols: Array = []
		for i in 7:
			var f := i / 6.0
			var lean := 0.0 if fall else (1.9 * f * f + m.rng.randf_range(-0.3, 0.3))
			var x0 := x - 0.25 + (m.rng.randf_range(0.0, 0.3) if i else 0.0)
			var x1 := x + wide + 0.25 - (m.rng.randf_range(0.0, 0.3) if i else 0.0)
			var yy := base + high * f
			rings.append(PackedVector3Array([Vector3(x1, yy, back + f * 0.8), Vector3(x1, yy, front - lean), Vector3((x0 + x1) * 0.5, yy, front - lean + (0.0 if fall else 0.35)), Vector3(x0, yy, front - lean), Vector3(x0, yy, back + f * 0.8)]))
			cols.append(rock * (0.78 + 0.3 * f))
		m.skin(rings, ROCK, cols)
		m.lid(rings[-1], ROCK, Color(0.42, 0.52, 0.3) if not fall else rock * 0.8)   # grass on top
		x += wide
	# The water: along its bed on the top, over the lip, down.
	var top := base + tall
	var line: Array = [Vector2(3.6, top + 0.25), Vector2(7.2, top + 0.2), Vector2(8.3, top - 0.9), Vector2(9.0, top - 4.0), Vector2(9.6, top - 14.0), Vector2(9.9, base + 12.0), Vector2(10.3, ys[1] - 0.2)]
	for i in line.size() - 1:
		var a: Vector2 = line[i]
		var b: Vector2 = line[i + 1]
		for k in 6:
			var l := 17.1 + k * 0.97
			var bow := func(q: float) -> float: return 0.5 * sin((q - 17.1) / 5.82 * PI) * (1.0 if i > 1 else 0.0)
			var col := Color(0.42, 0.62, 0.76) if k % 2 else Color(0.48, 0.68, 0.8)
			var p := [Vector3(l, a.y, a.x + bow.call(l)), Vector3(l + 0.97, a.y, a.x + bow.call(l + 0.97)), Vector3(l + 0.97, b.y, b.x + bow.call(l + 0.97)), Vector3(l, b.y, b.x + bow.call(l))]
			m.quad(p[0], p[1], p[2], p[3], WATER, col, l, l + 0.97)
			if i > 1:
				m.quad(p[1], p[0], p[3], p[2], WATER, col * 0.8, l, l + 0.97)

## A stone giant on its back, broken apart: head (looking up, crowned), chest, arms and legs.
static func _colossus(m: Body, ys: Array, flip: bool) -> void:
	var stone := Color(0.44, 0.43, 0.45)
	var was := m.v.size()
	# A half-round shape along a line of [place, half its width, height]: along x, or along z.
	var vault := func(y: float, side: float, along_z: bool, cuts: Array) -> void:
		var rings: Array = []
		for q in cuts:
			var r := PackedVector3Array()
			for k in 13:
				var a := PI * k / 12.0
				var cs := signf(cos(a)) * pow(absf(cos(a)), 0.62) * float(q[1])
				var sn := pow(maxf(0.0, sin(a)), 0.62) * float(q[2])
				r.append(Vector3(side - cs, y + sn, q[0]) if along_z else Vector3(q[0], y + sn, side + cs))
			rings.append(r)
		var first: PackedVector3Array = rings[0].duplicate()
		first.reverse()
		m.lid(first, CARVED, stone * 0.7)
		m.skin(rings, CARVED, [stone, stone * 1.05, stone * 0.95, stone * 1.02], false)
		m.lid(rings[-1], CARVED, stone * 0.7)
	# The head: brow, nose, mouth and closed eyes to the sky, a broken crown behind it.
	var y: float = ys[0]
	vault.call(y, 18.5, false, [[4.95, 2.7, 3.6], [5.95, 3.62, 5.2], [7.6, 3.75, 6.2], [9.6, 3.7, 6.0], [11.05, 3.62, 4.9], [12.1, 2.7, 3.2]])
	for z: float in [17.0, 20.0]:
		m.lump(Vector3(7.5, y + 5.75, z), Vector3(0.55, 0.42, 0.85), CARVED, stone * 0.62, 8, 4, 0.0)
	m.box(Vector3(6.55, y + 5.2, 16.0), Vector3(7.05, y + 6.55, 21.0), CARVED, stone * 1.05)
	m.limb(Vector3(7.0, y + 6.1, 18.5), Vector3(9.0, y + 6.55, 18.5), 0.4, 0.62, CARVED, stone * 1.08, 6)
	m.box(Vector3(9.9, y + 5.3, 17.3), Vector3(10.15, y + 6.05, 19.7), CARVED, stone * 0.5)
	for i in 5:
		if i != 1:
			var z := 15.9 + i * 1.3
			m.limb(Vector3(5.6, y + 3.4 + 1.3 * (1.0 - absf(i - 2.0) / 2.0), z), Vector3(4.4, y + 5.0 + 1.6 * (1.0 - absf(i - 2.0) / 2.5), z), 0.55, 0.08, CARVED, stone * 1.1, 5)
	# Chest and belt.
	y = ys[1]
	vault.call(y, 18.5, false, [[12.9, 4.6, 5.2], [14.2, 4.65, 6.6], [17.0, 4.65, 7.0], [20.0, 4.6, 6.2], [23.0, 4.55, 5.4], [25.1, 4.55, 5.0]])
	vault.call(y, 18.5, false, [[22.0, 4.7, 5.95], [22.9, 4.7, 5.75]])
	m.lump(Vector3(22.4, y + 5.8, 18.5), Vector3(0.75, 0.4, 0.9), CARVED, stone * 1.15, 8, 4, 0.0)
	# Legs, one of them whole down to the foot.
	vault.call(ys[2], 16.5, false, [[25.9, 1.62, 3.9], [28.5, 1.62, 4.0], [31.0, 1.6, 3.4]])
	vault.call(ys[3], 20.5, false, [[25.9, 1.62, 3.9], [28.0, 1.62, 4.0], [30.2, 1.6, 3.6], [31.1, 1.58, 2.6]])
	vault.call(ys[4], 16.5, false, [[31.1, 1.58, 3.3], [33.0, 1.6, 3.5], [34.6, 1.55, 2.9], [34.7, 1.6, 5.3], [36.1, 1.55, 5.0]])
	# Arms: a stump at the shoulder, and one whose hand still points.
	vault.call(ys[5], 15.5, true, [[9.9, 1.55, 3.0], [12.0, 1.62, 3.5], [14.2, 1.62, 3.7]])
	y = ys[6]
	vault.call(y, 20.5, true, [[23.4, 1.62, 3.7], [26.0, 1.62, 3.3], [27.6, 1.55, 2.7], [28.2, 1.62, 3.1], [30.1, 1.6, 2.9]])
	m.limb(Vector3(19.7, y + 2.4, 29.2), Vector3(19.4, y + 6.4, 30.0), 0.42, 0.26, CARVED, stone * 1.08, 6)
	if flip:
		for i in range(was, m.v.size(), 3):
			for j in 3:
				m.v[i + j].x = S - m.v[i + j].x
				m.n[i + j].x = -m.n[i + j].x
			var t := m.v[i + 1]
			m.v[i + 1] = m.v[i + 2]
			m.v[i + 2] = t
			var tu := m.uv[i + 1]
			m.uv[i + 1] = m.uv[i + 2]
			m.uv[i + 2] = tu
