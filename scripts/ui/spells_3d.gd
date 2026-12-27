extends Node3D
## What spells leave standing on the map of the 3D view (MapStage3D): zones and auras, ropes, scrying sensors, a
## manifested mind. (Illusory doubles and spiritual weapons are pieces: MapStage3D._sync_extras.)
##
## Shown where the flat map shows them (MapView._draw_mid), and then only what is over ground that has been seen: how a
## zone goes on where nobody has looked shows nowhere, not even as an edge that is missing. A zone tints its squares
## (tints, which the ground draws with its other marks), has a low see-through fence around it, and by its kind mist,
## darkness, flames, thorns, light or drifting sparks. All of it moves in the shader, so it costs nothing while it stands.

const Ground3D := preload("res://scripts/ui/ground_3d.gd")
const Marks3D := preload("res://scripts/ui/marks_3d.gd")

const FENCE := 0
const MIST := 1
const FLAME := 2
const THORN := 3
const SPARK := 4
const BEAM := 5
const ORB := 6
const DOOR := 7                # the way into a Rope Trick
const MOST := 260              # sprites of one kind in one zone
const ROPE_H := 2.4            # where those up a rope are drawn (Standee3D)

const SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform;
uniform int kind = 0;
varying flat float ph;
varying float life;
void vertex() {
	vec3 at = VERTEX;
	ph = fract(sin(dot(floor(at.xz * 16.0), vec2(12.9898, 78.233))) * 43758.5453);
	life = 1.0;
	vec2 o = UV2;
	float wind = TIME * 0.4 + ph * 6.283;
	if (kind == 1) {
		at += vec3(sin(wind) * 0.14, sin(wind * 1.7) * 0.05, cos(wind * 0.8) * 0.14);
	} else if (kind == 2) {
		o.y *= 0.82 + 0.18 * sin(TIME * 7.0 + ph * 40.0) + 0.1 * sin(TIME * 13.0 + ph * 71.0);
	} else if (kind == 3) {
		o.x += UV.y * 0.05 * sin(TIME * 1.3 + ph * 6.283);
	} else if (kind == 4) {
		float k = fract(TIME * 0.22 + ph);
		at += vec3(sin(TIME * 0.9 + ph * 20.0) * 0.2, k * 1.3, cos(TIME * 0.7 + ph * 31.0) * 0.2);
		life = sin(k * PI);
	} else if (kind == 6) {
		at.y += sin(TIME * 1.4 + ph * 6.283) * 0.04;
	}
	vec3 p = (MODELVIEW_MATRIX * vec4(at, 1.0)).xyz;
	if (kind == 7) {
		p += (MODELVIEW_MATRIX * vec4(o.x, 0.0, o.y, 0.0)).xyz;
	} else if (kind == 2 || kind == 3 || kind == 5) {
		// They stand up; from straight above they lie towards the top of the picture.
		vec3 up = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
		up = mix(up, vec3(0.0, 1.0, 0.0), smoothstep(0.75, 1.0, up.z) * 0.7);
		p += vec3(o.x, 0.0, 0.0) + up * o.y;
	} else if (kind != 0) {
		p += vec3(o, 0.0);
	}
	VERTEX = p;
	NORMAL = vec3(0.0, 0.0, 1.0);
}
void fragment() {
	float a = 1.0;
	float x = abs(UV.x);
	vec3 c = COLOR.rgb;
	if (kind == 0) {
		a = pow(1.0 - UV.y, 1.7) * (0.8 + 0.2 * sin(TIME * 1.6 + UV.x * 4.0)) + 0.6 * (1.0 - smoothstep(0.03, 0.07, UV.y));
	} else if (kind == 1) {
		float r = 1.0 - min(1.0, length(vec2(UV.x, UV.y * 2.0 - 1.0)));
		a = r * r * (3.0 - 2.0 * r);
	} else if (kind == 2) {
		float y = UV.y;
		float w = 1.15 * (1.0 - y) * sqrt(y + 0.12) + 0.02;
		float mid = 0.25 * y * sin(y * 5.0 - TIME * 8.0 + ph * 30.0);
		float d = abs(UV.x - mid) / w;
		a = smoothstep(1.0, 0.35, d) * smoothstep(0.0, 0.08, y);
		c = mix(c, vec3(1.0, 0.95, 0.7) * max(c.r, max(c.g, c.b)), (1.0 - smoothstep(0.0, 0.8, d)) * (1.0 - y) * 0.8);
	} else if (kind == 3) {
		float d = x / max(0.02, 1.0 - UV.y);
		a = 1.0 - smoothstep(0.85, 1.0, d);
		c *= 0.65 + 0.5 * UV.y;
	} else if (kind == 4) {
		a = (1.0 - smoothstep(0.5, 1.0, length(vec2(UV.x, UV.y * 2.0 - 1.0)))) * life;
	} else if (kind == 5) {
		a = (1.0 - x * x) * (1.0 - UV.y) * (0.85 + 0.15 * sin(TIME * 1.1 + ph * 6.283));
	} else if (kind == 6) {
		float r = length(vec2(UV.x, UV.y * 2.0 - 1.0));
		float ring = 1.0 - smoothstep(0.03, 0.09, abs(r - 0.8));
		float core = 1.0 - smoothstep(0.26, 0.36, r);
		a = max(max(core, ring * 0.7), 0.3 * (1.0 - smoothstep(0.2, 0.85, r)));
		c = mix(c, vec3(1.0) * max(c.r, max(c.g, c.b)), core * 0.7);
	} else {
		float r = length(vec2(UV.x, UV.y * 2.0 - 1.0));
		a = r > 1.0 ? 0.0 : max(1.0 - smoothstep(0.03, 0.12, abs(r - 0.86)), 0.35 + 0.1 * sin(r * 14.0 - TIME * 2.0));
	}
	ALBEDO = c;
	ALPHA = clamp(COLOR.a * a, 0.0, 1.0);
}
"""

static var _mats := {}
static var _rope_mat: StandardMaterial3D

var world: Ground3D
var lines: Marks3D             # (it makes the names)
var tints: Array = []          # [[squares, colour]...] for Ground3D.set_marks, under all its other marks
var parts := {}                # what it is -> {"key": hash of what it was made from, "node"}

class Ink:
	var v := PackedVector3Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var ix := PackedInt32Array()

	func _four(col: Color) -> void:
		var s := v.size() - 4
		c.append_array(PackedColorArray([col, col, col, col]))
		ix.append_array(PackedInt32Array([s, s + 1, s + 2, s, s + 2, s + 3]))

	## A picture `w` wide and from `lo` to `hi` high about `at`, turned to the camera by the shader.
	func sprite(at: Vector3, w: float, lo: float, hi: float, col: Color) -> void:
		v.append_array(PackedVector3Array([at, at, at, at]))
		uv.append_array(PackedVector2Array([Vector2(-1, 0), Vector2(1, 0), Vector2(1, 1), Vector2(-1, 1)]))
		uv2.append_array(PackedVector2Array([Vector2(-w * 0.5, lo), Vector2(w * 0.5, lo), Vector2(w * 0.5, hi), Vector2(-w * 0.5, hi)]))
		_four(col)

	func fence(a: Vector3, b: Vector3, high: float, col: Color) -> void:
		var up := Vector3(0, high, 0)
		v.append_array(PackedVector3Array([a, b, b + up, a + up]))
		uv.append_array(PackedVector2Array([Vector2(a.x + a.z, 0), Vector2(b.x + b.z, 0), Vector2(b.x + b.z, 1), Vector2(a.x + a.z, 1)]))
		uv2.append_array(PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]))
		_four(col)

static func _material(kind: int) -> ShaderMaterial:
	if not _mats.has(kind):
		if not _mats.has("shader"):
			_mats.shader = Shader.new()
			_mats.shader.code = SHADER
		var m := ShaderMaterial.new()
		m.shader = _mats.shader
		m.set_shader_parameter("kind", kind)
		_mats[kind] = m
	return _mats[kind]

## Bring everything up to date with the map's state (after Ground3D.refresh).
func sync() -> void:
	var st := world.state
	tints = []
	if st.is_empty() or world.w == 0:
		return
	var land := hash([world.shape_key(), world.shade_key()])
	var want := {}
	var zones: Array = st.get("zones", [])
	for i in zones.size():
		var z: Dictionary = zones[i]
		if z.get("hidden", false) or not z.get("cells", []).any(world.in_sight):
			continue
		var cells: Array = z.cells.filter(func(p): return world.seen(int(p.x), int(p.y)))
		if cells.is_empty():
			continue
		var col := Color(str(z.get("color", "#c8a0ff")))
		var how := look_of(z)
		tints.append([PackedVector2Array(cells.map(func(p): return Vector2(p))), Color(Color("#0a0714") if how.has("dark") else col, 0.45 if how.has("dark") else 0.28)])
		_part("zone%s" % z.get("zid", i), hash([str(z.get("name", "")), col, how, cells, land]), want, _zone.bind(cells, col, how, str(z.get("name", ""))))
	for c in st.get("combatants", {}).values():
		_auras(c, land, want)
		for e in c.get("effects", []):
			if str(e.get("tag", "")) == "manifest_mind" and e.get("pos", null) is Vector2i and _shown(e.pos):
				var at := _mid(e.pos)
				var lit := world.sight_at(e.pos)
				_part("mind%s" % c.get("id", ""), hash([e.pos, land]), want, func(node: Node3D):
					var ink := Ink.new()
					ink.sprite(at + Vector3(0, 0.62, 0), 0.85, -0.425, 0.425, Color(0.66, 0.88, 1.0) * Color(lit, lit, lit, 0.95))
					_add(node, ink, ORB)
					_say(node, "Mind", at + Vector3(0, 0.14, 0), 0.17, lit))
	# A crystal ball's unseen sensor, beside the creature it follows: for the DM, the scryer and those who see such things.
	var me := Session.my_peer()
	var see := false
	for c in st.get("combatants", {}).values():
		if int(c.get("owner", 1)) == me and Inventory.WM.sees_invisible(c):
			see = true
	for sn in Inventory.WM.sensors(st):
		var p: Vector2i = sn.pos
		if (me == 1 or int(sn.owner) == me or (see and world.in_sight(p))) and world.seen(p.x, p.y):
			_part("sensor%s" % sn.by, hash([p, land]), want, func(node: Node3D):
				var ink := Ink.new()
				ink.sprite(_mid(p) + Vector3(0.36, 1.25, -0.2), 0.3, -0.15, 0.15, Color(0.75, 0.88, 1.0, 0.9))
				_add(node, ink, ORB))
	for rp in st.get("ropes", []):
		if rp.get("pos", null) is Vector2i and _shown(rp.pos):
			_part("rope%s" % rp.get("id", rp.pos), hash([rp.pos, str(rp.get("name", "")), land]), want, _rope.bind(rp.pos, str(rp.get("name", "Rope Trick"))))
	for what in parts.keys():
		if not want.has(what):
			parts[what].node.queue_free()
			parts.erase(what)

## In sight, and on ground that is drawn.
func _shown(p: Vector2i) -> bool:
	return world.in_sight(p) and world.seen(p.x, p.y)

## The map grew to the west or north: all of it moves along until it is laid out again.
func shift(d: Vector2i) -> void:
	for what in parts:
		parts[what].node.position += Vector3(d.x, 0, d.y)
		parts[what].key = 1
	for t in tints:
		for i in t[0].size():
			t[0][i] += Vector2(d)

func _part(what: String, key: int, want: Dictionary, make: Callable) -> void:
	want[what] = true
	if parts.has(what):
		if parts[what].key == key:
			return
		parts[what].node.free()
	var node := Node3D.new()
	add_child(node)
	parts[what] = {"key": key, "node": node}
	make.call(node)

func _add(node: Node3D, ink: Ink, kind: int) -> void:
	if ink.v.is_empty():
		return
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = ink.v
	arr[Mesh.ARRAY_COLOR] = ink.c
	arr[Mesh.ARRAY_TEX_UV] = ink.uv
	arr[Mesh.ARRAY_TEX_UV2] = ink.uv2
	arr[Mesh.ARRAY_INDEX] = ink.ix
	var mi := MeshInstance3D.new()
	mi.mesh = ArrayMesh.new()
	mi.mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	mi.material_override = _material(kind)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 2.5
	mi.set_meta("kind", kind)
	node.add_child(mi)

func _say(node: Node3D, text: String, at: Vector3, tall: float, lit: float) -> void:
	var l := lines._name(node, text, at, tall, Color(lit, lit, lit, 0.9))
	l.render_priority = 2   # over the mist and the flames
	l.outline_render_priority = 1

func _mid(c: Vector2i) -> Vector3:
	return Vector3(c.x + 0.5, world.stand_y(c.x, c.y), c.y + 0.5)

static func _rand(c: Vector2i, n: int) -> float:
	return float(hash(Vector3i(c.x, c.y, n)) & 1023) / 1023.0

# ---------------------------------------------------------------- zones

## What rises from a zone: {kind: colour...} of "mist", "dark", "fire", "thorns", "beam", "sparks", and "high": its fence.
static func look_of(z: Dictionary) -> Dictionary:
	var text := (str(z.get("spell", "")) + " " + str(z.get("name", ""))).to_lower().replace("_", " ")
	var data: Dictionary = z.get("data", {}) if z.get("data", null) is Dictionary else {}
	var col := Color(str(z.get("color", "#c8a0ff")))
	var has := func(words: Array) -> bool: return words.any(func(q): return text.contains(q))
	var out := {"high": 2.0 if str(z.get("area", {}).get("shape", "") if z.get("area", null) is Dictionary else "") == "wall" else 0.5}
	var dims := str(data.get("obscure", ""))
	if data.get("damage", null) is Array and data.damage.any(func(d): return d is Dictionary and str(d.get("type", "")) == "fire") or has.call(["fire", "flam", "incendiary"]):
		out.fire = Color("#ff8a35") if col.s > 0.2 and col.r > col.b else col
	if dims == "darkness" or has.call(["darkness", "hunger of hadar"]):
		out.dark = Color("#07040d")
	elif has.call(["stinking", "poison", "cloudkill", "spores"]):
		out.mist = Color("#a5b855")
	elif has.call(["sand", "dust"]):
		out.mist = Color("#c9ad78")
	elif (dims != "" and dims != "false") or data.get("light_obscure", false) or has.call(["cloud", "smoke", "mist", "fog", "sleet"]):
		if not text.contains("dagger"):
			out.mist = Color("#5d5450") if out.has("fire") else Color("#c3cad2")
	if has.call(["thorn", "spike", "entangl", "plant growth", "vine"]):
		out.thorns = Color("#5d7a35")
	elif text.contains("tentacle"):
		out.thorns = Color("#3d2c52")
	elif text.contains("web"):
		out.mist = Color("#e8e8ee")
	if has.call(["moonbeam", "dawn", "daylight", "radiance", "healing spirit", "guardian"]):
		out.beam = col.lightened(0.3)
	if out.size() == 1 and str(data.get("trigger", "none")) != "none":
		out.sparks = col.lightened(0.2)
	return out

func _zone(node: Node3D, cells: Array, col: Color, how: Dictionary, text: String) -> void:
	_fence(node, cells, Color("#1a1230") if how.has("dark") else col, how.high, 0.5)
	var many := cells.size()
	var fade := {}
	for c: Vector2i in cells:
		fade[c] = world.shade_at(c)
	var tall: float = 1.7 if how.high > 1.0 else 1.0
	for e in [["mist", MIST], ["dark", MIST], ["fire", FLAME], ["thorns", THORN], ["beam", BEAM], ["sparks", SPARK]]:
		if not how.has(e[0]):
			continue
		var c0: Color = how[e[0]]
		var each: int = {"mist": 2, "dark": 3, "fire": 5 if tall > 1.0 else 3, "thorns": 4, "beam": 1, "sparks": 2}[e[0]]
		var ink := Ink.new()
		var skip := maxi(1, ceili(float(many * each) / MOST))   # a great area has fewer, chosen by where they are
		for c: Vector2i in cells:
			var y := world.top_y(c.x, c.y)
			for n in each:
				if skip > 1 and hash(Vector3i(c.x, c.y, n + 77)) % skip:
					continue
				var at := Vector3(c.x + 0.12 + 0.76 * _rand(c, n * 3), y, c.y + 0.12 + 0.76 * _rand(c, n * 3 + 1))
				var r := _rand(c, n * 3 + 2)
				# Fire and light of its own keep more of their brightness in the dark.
				var lit: float = lerpf(0.6, 1.0, world.lamp_at(c)) * world.sight_at(c) if e[0] in ["fire", "beam", "sparks"] else fade[c]
				var k := Color(c0.r * lit, c0.g * lit, c0.b * lit)
				match e[0]:
					"mist":
						ink.sprite(at + Vector3(0, 0.3 + 0.45 * n * tall, 0), 1.4 + r * 0.6, -0.8, 0.8, Color(k, 0.36))
					"dark":
						ink.sprite(at + Vector3(0, 0.25 + 0.4 * n, 0), 1.5, -0.75, 0.75, Color(k, 0.5))
					"fire":
						ink.sprite(at, 0.5 + 0.25 * r, 0.0, (0.5 + 0.4 * r) * tall, Color(k, 0.85))
					"thorns":
						ink.sprite(at, 0.07 + 0.05 * r, 0.0, (0.22 + 0.3 * r) * tall, Color(k * (0.8 + 0.4 * r), 1.0))
					"beam":
						ink.sprite(Vector3(c.x + 0.5, y, c.y + 0.5), 1.05, 0.0, 2.6, Color(k, 0.3 if many <= 12 else 0.16))
					"sparks":
						ink.sprite(at, 0.09, -0.045, 0.045, Color(k, 0.9))
		_add(node, ink, e[1])
	if text != "":
		var mid := Vector2.ZERO
		for c: Vector2i in cells:
			mid += Vector2(c) / many
		var at: Vector2i = cells[0]
		for c: Vector2i in cells:
			if Vector2(c).distance_squared_to(mid) < Vector2(at).distance_squared_to(mid) - 0.001:
				at = c
		_say(node, text, _mid(at) + Vector3(0, 0.12 if many < 2 else 0.2, 0), 0.2, lerpf(0.4, 1.0, fade[at]))

## A low see-through fence where the squares end; where they run into ground never seen there is none, whatever is there.
func _fence(node: Node3D, cells: Array, col: Color, high: float, strength: float) -> void:
	var on := {}
	for c in cells:
		on[Vector2i(c)] = true
	var ink := Ink.new()
	for c: Vector2i in on:
		var y := world.top_y(c.x, c.y)
		var s := lerpf(0.35, 1.0, world.shade_at(c))
		for d: Vector2i in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]:
			var q := c + d
			if on.has(q) or (world._on_map(q) and not world.seen(q.x, q.y)):
				continue
			var m := Vector2(c) + Vector2(0.5, 0.5) + Vector2(d) * 0.49
			var side := Vector2(d).orthogonal() * 0.5
			ink.fence(Vector3(m.x - side.x, y, m.y - side.y), Vector3(m.x + side.x, y, m.y + side.y), high, Color(col.lightened(0.15) * s, strength))
	_add(node, ink, FENCE)

## The auras a creature carries: a square around it, as they reach the grid way.
func _auras(c: Dictionary, land: int, want: Dictionary) -> void:
	if c.get("dead", false) or not c.get("pos", null) is Vector2i or not c.get("effects", []).any(func(e): return e.get("aura", {}) is Dictionary and not e.get("aura", {}).is_empty()):
		return
	if not (world.fog.is_empty() or world.fog_dm or Fog.sees(world.fog, Session.vengine, c)):
		return
	if shown.is_valid() and not shown.call(str(c.get("id", ""))):
		return
	var n := 0
	for e in c.get("effects", []):
		var a = e.get("aura", null)
		if not a is Dictionary or a.is_empty():
			continue
		n += 1
		var r := int(float(a.get("radius", 10)) / 5.0)
		var col := Color("#fff2a8") if a.has("temp_hp") else Color("#c8a0ff")
		var cells: Array = []
		for y in range(c.pos.y - r, c.pos.y + int(c.get("sz", 1)) + r):
			for x in range(c.pos.x - r, c.pos.x + int(c.get("sz", 1)) + r):
				if world.seen(x, y):
					cells.append(Vector2i(x, y))
		if cells.is_empty():
			continue
		tints.append([PackedVector2Array(cells.map(func(p): return Vector2(p))), Color(col, 0.09)])
		_part("aura%s %d" % [c.get("id", ""), n], hash([cells, col, land]), want, func(node: Node3D):
			_fence(node, cells, col, 0.4, 0.45)
			var ink := Ink.new()
			for q: Vector2i in cells:
				if hash(Vector3i(q.x, q.y, 5)) % 3 == 0:
					var s := world.sight_at(q)
					ink.sprite(_mid(q), 0.08, -0.04, 0.04, Color(col * s, 0.7))
			_add(node, ink, SPARK))

## Whether creature `id`'s piece is in the scene (MapStage3D): an aura never shows who isn't.
var shown := Callable()

# ---------------------------------------------------------------- ropes

func _rope(node: Node3D, p: Vector2i, text: String) -> void:
	var foot := _mid(p)
	var lit := world.shade_at(p)
	if _rope_mat == null:
		_rope_mat = StandardMaterial3D.new()
		_rope_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_rope_mat.vertex_color_use_as_albedo = true
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ring := func(i: int, k: int) -> Vector3:
		var f := i / 16.0
		return foot + Vector3(sin(f * TAU * 1.5) * 0.05, 0.12 + f * (ROPE_H - 0.12), cos(f * TAU) * 0.03) + Vector3(cos(TAU * k / 6.0), 0, sin(TAU * k / 6.0)) * 0.035
	for i in 16:
		for k in 6:
			st.set_color(Color("#d9b77a") * (0.75 if (i + k) % 2 else 1.0) * lerpf(0.45, 1.0, lit))
			for q in [[0, 0], [1, 0], [1, 1], [0, 0], [1, 1], [0, 1]]:
				st.add_vertex(ring.call(i + q[0], k + q[1]))
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _rope_mat
	node.add_child(mi)
	var ink := Ink.new()
	ink.sprite(foot + Vector3(0, ROPE_H, 0), 0.9, -0.45, 0.45, Color(0.85, 0.75, 1.0) * Color(lit, lit, lit, 0.9))
	_add(node, ink, DOOR)
	_say(node, text, foot + Vector3(0, 0.2, 0), 0.17, lerpf(0.4, 1.0, lit))
