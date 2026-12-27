extends Node3D
## The light of the 3D view (MapStage3D): the sun or moon for the hour, the colour torches, lamps and glowing things
## give the ground about them, and the small flames and glows themselves.
##
## How bright a square is comes from the light grid the 2D map is shaded with, and from nothing else. This adds only
## colour: of lights whose place the 2D map shows too. A light carried by somebody out of sight still brightens the
## squares it falls on, as it does there, but gives them no colour, which would point at who carries it.

const Ground3D := preload("res://scripts/ui/ground_3d.gd")

## The hour's light: where the sun stands (tilt, turn; degrees), its colour, how strong it is beside the plain day's,
## the colour of the light from all round, how dark its shadows are, and what dim and dark squares are drawn as. The
## strengths keep level ground as bright as by day: what makes it dark is the light grid, or lamplight would be dull.
const MOODS := {
	"day": [Vector2(-50, -40), Color(1.0, 0.95, 0.86), 1.0, Color(0.86, 0.9, 1.0), 1.0, Color(0.67, 0.68, 0.8), Color(0.32, 0.37, 0.53)],
	"dawn": [Vector2(-30, -78), Color(1.0, 0.86, 0.74), 1.4, Color(0.9, 0.88, 1.0), 0.8, Color(0.74, 0.69, 0.76), Color(0.34, 0.36, 0.5)],
	"dusk": [Vector2(-28, 74), Color(1.0, 0.76, 0.55), 1.5, Color(0.94, 0.86, 1.0), 0.8, Color(0.78, 0.67, 0.69), Color(0.35, 0.34, 0.5)],
	"night": [Vector2(-58, 30), Color(0.84, 0.92, 1.0), 1.0, Color(0.88, 0.92, 1.0), 0.7, Color(0.6, 0.68, 0.88), Color(0.27, 0.36, 0.6)],
	"gloom": [Vector2(-60, -40), Color(0.94, 0.95, 1.0), 1.0, Color(0.9, 0.92, 1.0), 0.5, Color(0.66, 0.68, 0.78), Color(0.33, 0.37, 0.5)],
	"under": [Vector2(-70, -40), Color(1.0, 0.96, 0.9), 0.95, Color(0.95, 0.95, 1.0), 0.45, Color(0.66, 0.67, 0.76), Color(0.33, 0.36, 0.48)],
}

const FIRE := Color(1.17, 0.95, 0.68)
const HUES := {"fungus": Color(0.62, 1.12, 0.9), "crystal": Color(0.7, 0.92, 1.25), "lava": Color(1.28, 0.7, 0.42), "flower": Color(1.06, 0.92, 1.12)}
const SPELL_HUES := {"light": Color(1.1, 1.02, 0.88), "daylight": Color(1.06, 1.04, 1.0), "moonbeam": Color(0.82, 0.96, 1.22), "dancing_lights": Color(1.08, 1.0, 0.92)}
const SHINING := {"glowcap": "fungus", "crystal": "crystal", "glowflower": "flower"}
const MIND := Color(0.8, 1.0, 1.2)

const Props3D := preload("res://scripts/ui/props_3d.gd")

var world: Ground3D
var sun: DirectionalLight3D
var env: Environment
var mood := ""
var flames: MultiMeshInstance3D
var flame_list: Array = []     # what is in it: [[place, size, colour]...] (without a window it can't be read back)
var _flames_key := 0
var _spreads := {}             # a light and the walls about it -> [squares, strengths]
var _glow_of := 0
var _tw: Tween

const FLAME := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform;
varying flat float phase;
void vertex() {
	vec3 at = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float s = length(MODELVIEW_MATRIX[0].xyz);
	phase = fract(dot(MODEL_MATRIX[3].xz, vec2(0.37, 0.73))) * 6.28;
	VERTEX = at * (1.0 - min(0.2, 0.25 * s / length(at))) + vec3(VERTEX.xy * s, 0.0);
	NORMAL = vec3(0.0, 0.0, 1.0);
}
void fragment() {
	float d = length(UV - 0.5) * 2.0;
	float beat = 0.92 + 0.05 * sin(TIME * 6.0 + phase) + 0.03 * sin(TIME * 13.7 + phase * 2.0);
	float halo = pow(max(0.0, 1.0 - d), 2.4) * 0.6 * beat;
	float core = smoothstep(0.2, 0.06, d);
	ALBEDO = COLOR.rgb * halo + mix(COLOR.rgb, vec3(max(COLOR.r, max(COLOR.g, COLOR.b))), 0.5) * core * 0.7;
}
"""
static var _flame_mat: ShaderMaterial

func _init() -> void:
	if _flame_mat == null:
		var sh := Shader.new()
		sh.code = FLAME
		_flame_mat = ShaderMaterial.new()
		_flame_mat.shader = sh
		_flame_mat.render_priority = 1
	flames = MultiMeshInstance3D.new()
	flames.material_override = _flame_mat
	flames.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(flames)

# ---------------------------------------------------------------- the hour

## Which of the MOODS a map is in: its light as the DM or the hour set it, and whether it lies under the sky.
static func mood_of(st: Dictionary) -> String:
	match Lighting.ambient_name(st):
		"dark":
			return "night" if _under_sky(st) else "under"
		"dim":
			var at := str(GameCalendar.phase(st)[1]) if _under_sky(st) else ""
			return at if at in ["dawn", "dusk"] else "gloom"
	return "day"

static func _under_sky(st: Dictionary) -> bool:
	var below: bool = st.get("stream", null) is Dictionary and Adventure._below(st.stream)
	return not below and bool(GameCalendar.cal_of(st).get("light", false))

## Set the sun for the hour: at once the first time, easing over when the hour turns.
func _set_mood(m: String) -> void:
	if m == mood:
		return
	var first := mood == ""
	mood = m
	var v: Array = MOODS[m]
	world.dim_tint = v[5]
	world.dark_tint = v[6]
	var turn := Vector3(v[0].x, v[0].y, 0)
	if _tw != null and _tw.is_valid():
		_tw.kill()
	if first or not is_inside_tree():
		sun.rotation_degrees = turn
		sun.light_color = v[1]
		env.ambient_light_color = v[3]
		sun.shadow_opacity = v[4]
		sun_strength = v[2]
		return
	_tw = create_tween().set_parallel(true)
	_tw.tween_property(sun, "quaternion", Quaternion.from_euler(turn * PI / 180.0), 1.5)
	_tw.tween_property(sun, "light_color", v[1], 1.5)
	_tw.tween_property(env, "ambient_light_color", v[3], 1.5)
	_tw.tween_property(sun, "shadow_opacity", v[4], 1.5)
	_tw.tween_property(self, "sun_strength", v[2], 1.5)

var sun_strength := 1.0:
	set(v):
		sun_strength = v
		sun.light_energy = sun_base * v
## What the picture quality asks of the sun.
var sun_base := 1.0:
	set(v):
		sun_base = v
		sun.light_energy = v * sun_strength

# ---------------------------------------------------------------- lamplight

## Bring it up to date with the state, light and fog the ground was given (Ground3D.refresh calls this).
func sync() -> void:
	if world.state.is_empty():
		return
	_set_mood(mood_of(world.state))
	var eng: EngineBase = Session.vengine
	var ls: Array = []
	var n: int = int(world.state.w) * int(world.state.h)
	if world.light.size() == n and eng != null and is_same(eng.s, world.state):
		ls = _known_lights(eng)
	var walls := hash([world.state.cells, Fog._zone_hash(world.state)]) if not ls.is_empty() else 0
	var key := hash([ls, walls])
	if key == _glow_of:
		return
	_glow_of = key
	var sum := {}   # square -> the hues that fall on it, each as strong as its light is there; alpha: how strong in all
	if not ls.is_empty():
		var opaque := PackedByteArray()
		for l in ls:
			var k := hash([l, walls])
			if not _spreads.has(k):
				if opaque.is_empty():
					opaque = Fog.opacity(eng, true)
				if _spreads.size() > 400:
					_spreads.clear()
				_spreads[k] = _spread(l, opaque)
			var at: PackedInt32Array = _spreads[k][0]
			var by: PackedFloat32Array = _spreads[k][1]
			var hue: Color = l[4]
			for i in at.size():
				sum[at[i]] = sum.get(at[i], Color(0, 0, 0, 0)) + Color(hue.r, hue.g, hue.b, 1.0) * by[i]
	world.glow = sum
	world.glow_key = key

## The lights whose place this screen shows: [[square, squares it shines from, reach in squares, cone's direction or
## zero, hue]...].
func _known_lights(eng: EngineBase) -> Array:
	var names := {}
	for o in world.state.get("objects", []):
		if o is Dictionary and o.get("pos", null) is Vector2i and MapObjects.is_lamp(o):
			names[o.pos] = str(o.get("name", "")).to_lower()
	var secret := {}
	for z in world.state.get("zones", []):
		if z.get("hidden", false):
			secret[str(z.get("zid", ""))] = true
	var out: Array = []
	for l in Lighting.sources(eng):
		var hue: Color = SPELL_HUES.get(str(l.spell), FIRE)
		if str(l.owner) != "" or l.has("zid"):
			if secret.has(str(l.get("zid", "-"))) or not l.cells.any(world.in_sight):
				continue
			if int(l.bright) == 0 and str(l.spell) == "":
				hue = MIND
		else:
			if not world.seen(l.pos.x, l.pos.y):
				continue
			for what in HUES:
				if str(names.get(l.pos, "")).contains(what):
					hue = HUES[what]
			if world._shining.has(l.pos):
				hue = HUES[SHINING[world._shining[l.pos]]]
		out.append([l.pos, l.cells, int(l.ft) / 5, l.dir if l.cone else Vector2i.ZERO, hue])
	return out

## The squares a light falls on and how strongly it colours each: walls stop it, as they do the light itself.
func _spread(l: Array, opaque: PackedByteArray) -> Array:
	var w: int = world.state.w
	var h: int = world.state.h
	var m := PackedByteArray()
	m.resize(w * h)
	var mid := Vector2.ZERO
	for q: Vector2i in l[1]:
		mid += (Vector2(q) + Vector2(0.5, 0.5)) / l[1].size()
		if q.x >= 0 and q.y >= 0 and q.x < w and q.y < h:
			m[q.y * w + q.x] = 1
			if l[2] > 0:
				Fog._shadowcast(m, opaque, w, h, q, l[2])
	if l[3] != Vector2i.ZERO:
		Lighting._cone_clip(m, w, l[0], l[3])
	var at := PackedInt32Array()
	var by := PackedFloat32Array()
	var r: int = l[2] + 4
	for y in range(maxi(0, l[0].y - r), mini(h, l[0].y + r + 1)):
		for x in range(maxi(0, l[0].x - r), mini(w, l[0].x + r + 1)):
			if m[y * w + x]:
				var s := 1.0 - smoothstep(0.0, l[2] + 1.0, (Vector2(x + 0.5, y + 0.5) - mid).length())
				if s > 0.01:
					at.append(y * w + x)
					by.append(s)
	return [at, by]

# ---------------------------------------------------------------- flames

## The flames and glows of what the 2D map draws alight, on squares that have been seen: fires always, lamps and what
## glows when the light is low. Call after Ground3D.refresh(): they stand on its ground.
func sync_flames() -> void:
	var key := hash([world._cov_key, world.shape_key(), world.shade_key(), world.light.is_empty(), world._known])
	if key == _flames_key:
		return
	_flames_key = key
	var list: Array = []
	for p: Dictionary in world.glowing:
		var g: Array = Props3D.GLOWS[str(p.k)]
		if p.get("hidden", false) or not (g[3] or not world.light.is_empty()):
			continue
		for xf: Transform3D in world.places(p):
			var at: Vector3 = xf * (g[0] as Vector3)
			var c := Vector2i(int(p.x) + int(p.get("w", 1)) / 2, int(p.y) + int(p.get("h", 1)) / 2)
			if world.seen(c.x, c.y) and not (world.low_walls and str(p.k) in Props3D.TALL):
				list.append([at, g[1] * minf(int(p.get("w", 1)), int(p.get("h", 1))), (g[2] as Color) * world.sight_at(c)])
	if list == flame_list:
		return
	flame_list = list
	flames.position = Vector3.ZERO
	if list.is_empty():
		flames.multimesh = null
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = QuadMesh.new()
	mm.instance_count = list.size()
	for i in list.size():
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * list[i][1]), list[i][0]))
		mm.set_instance_color(i, list[i][2])
	flames.multimesh = mm

func shift(d: Vector2i) -> void:
	flames.position += Vector3(d.x, 0, d.y)
	_flames_key = 0
	flame_list = [null]
