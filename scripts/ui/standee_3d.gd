extends Node3D
## A creature in the 3D view: its picture on a card standing on a round base in its side's colour. The card always
## faces the camera and leans back as the camera rises, until from straight above it lies flat like a 2D token; it
## turns about its own middle, so it never leaves its square. Health, badges, the frame and the red cross are drawn
## on the card itself, so whatever stands before it covers them too. MapStage3D places it and calls pose().
##
## What a piece says about its creature comes from token.gd (the 2D token), so both views always agree.
## People (NPCs), quest marks and spiritual weapons use the same card.

const TokenScript := preload("res://scripts/ui/token.gd")
const Self := preload("res://scripts/ui/standee_3d.gd")

## The card of a creature one square big (a bigger one's is as many times bigger).
const W := 0.8
const H := 0.96
const THICK := 0.05
const ROUND := 0.1
const BASE_H := 0.08
const BASE_R := 0.4
const LYING_H := 0.035       # how much of the ground's height one lying body takes up

enum {PICTURE, ICON, PLAIN, CUTOUT}

const PARTY := Color("#4aa3ff")
const FOE := Color("#ff5a4a")
const TURN := Color("#ffd959")
const TARGET := Color("#ff4d40")

var cid := ""
var data: Dictionary = {}
var seat: Dictionary = {}
var squeeze := false
var is_current := false
var is_selected := false
var is_targetable := false

var spot := Vector2.ZERO     # where it stands (squares), and what posed it last
var ground := 0.0            # the height it stands at
var under := 0.0             # what lies on its square beneath it
var air := 0.0               # how far up it is drawn (flying), easing to air_goal()
var hop := 0.0
var fade := 1.0              # blinking out and in
var fresh := true            # to be posed again
var small := 1.0             # a quest mark's card is smaller,
var hover := 0.0             # and it and a spiritual weapon float this far up, with no base
var on_base := true

var card: MeshInstance3D
var ghost: MeshInstance3D    # the faint outline seen through walls and trees
var shadow: MeshInstance3D   # casts the card's shadow (what is drawn see-through casts none)
var base: MeshInstance3D
var ring: MeshInstance3D
var stalk: MeshInstance3D
var blot: MeshInstance3D     # a flyer's shadow on its square
var words: Label3D           # initials
var tag: Label3D             # the height it flies at, or a person's name
var mat: ShaderMaterial

var _alpha := 1.0
var _team := PARTY
var _flash := 0.0
var _flash_col := Color.WHITE
var _shake := 0.0
var _pulse := 0.0
var _lit_by := 1.0

static var _card_mesh: ArrayMesh
static var _base_mesh: CylinderMesh
static var _ring_mesh: ArrayMesh
static var _disc_mesh: ArrayMesh
static var _stalk_mesh: CylinderMesh
static var _shader: Shader
static var _ghost_shader: Shader
static var _ring_shader: Shader
static var _mats := {}       # shared materials by what they are for
static var _pics := {}       # pictures with smaller copies for far away
static var _sword: Texture2D

## The cards are drawn after the ground and its water (priority 1), so the outlines drawn between the two show only
## where a wall, a tree or a hill is in the way. Every one writes its depth, so near cards cover far ones.
const CARD := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_always, cull_back, shadows_disabled;
uniform sampler2D pic : filter_linear_mipmap, repeat_disable;
uniform sampler2D atlas : filter_linear, repeat_disable;
uniform int mode = 2;
uniform vec3 col = vec3(0.5);
uniform vec3 team = vec3(0.3, 0.6, 1.0);
uniform vec4 halo = vec4(0.0);
uniform float beat = 4.0;
uniform float chosen = 0.0;
uniform float lit = 0.0;
uniform float grey = 0.0;
uniform float cross_out = 0.0;
uniform float alpha = 1.0;
uniform float shade = 1.0;
uniform vec4 flash = vec4(0.0);
uniform float unit = 1.0;
uniform float hp = -1.0;
uniform float temp_hp = 0.0;
uniform vec3 hp_col = vec3(0.3, 0.8, 0.5);
uniform int badge_n = 0;
uniform float badges[5];

float edge(vec2 p, vec2 size, float r) {
	vec2 q = abs(p - size * 0.5) - size * 0.5 + r;
	return r - length(max(q, 0.0)) - min(max(q.x, q.y), 0.0);
}

void fragment() {
	vec2 size = vec2(0.8, 0.96) * unit;
	vec2 p = UV * size;
	float root = sqrt(unit);
	float fw = 0.05 * root;
	float d = edge(p, size, 0.1 * unit);
	vec3 c = col;
	float a = alpha;
	if (mode == 3) {
		vec4 t = texture(pic, vec2((UV.x - 0.5) * 0.8333 + 0.5, UV.y));
		if (UV2.x > 0.5 || t.a < 0.1) discard;
		c = t.rgb;
		a *= t.a;
	} else if (UV2.x > 0.5) {
		c = team * 0.45;
	} else {
		if (mode == 0) {
			vec4 t = texture(pic, vec2((UV.x - 0.5) * 0.8333 + 0.5, UV.y));
			c = mix(col * 0.6, t.rgb, t.a);
		} else {
			c = col * mix(1.05, 0.72, UV.y);
			if (mode == 1) {
				float side = size.x * 0.8;
				vec2 q = (p - vec2(size.x * 0.5, size.y * 0.48)) / side + 0.5;
				vec2 q2 = q - vec2(0.022, 0.03);
				vec2 in1 = step(vec2(0.0), q) * step(q, vec2(1.0));
				vec2 in2 = step(vec2(0.0), q2) * step(q2, vec2(1.0));
				float dark = texture(pic, q2).a * in2.x * in2.y;
				vec4 t = texture(pic, q);
				c = mix(c, vec3(0.0), dark * 0.45);
				c = mix(c, t.rgb, t.a * in1.x * in1.y * 0.95);
			}
		}
		c = mix(c, vec3(dot(c, vec3(0.299, 0.587, 0.114)) * 0.6), grey);
		float aa = fwidth(d) + 0.0001;
		if (cross_out > 0.5) {
			vec2 m = (p - size * 0.5) / size.x;
			float x = min(abs(m.x - m.y), abs(m.x + m.y)) * 0.7071 * size.x;
			c = mix(c, vec3(1.0, 0.19, 0.19), (1.0 - smoothstep(0.035 * root, 0.035 * root + aa, x)) * step(abs(m.x), 0.32));
		}
		c = mix(c, flash.rgb, flash.a * 0.7);
		c = mix(c, vec3(1.0), lit * 0.14);
		// The frame: its side's colour; whose turn it is and who can be aimed at glow at the rim.
		c = mix(c, vec3(1.0), max(chosen, lit * 0.8) * (1.0 - smoothstep(fw * 1.55, fw * 1.55 + aa, d)));
		c = mix(c, team, 1.0 - smoothstep(fw, fw + aa, d));
		if (halo.a > 0.0) {
			float g = 0.6 + 0.4 * sin(TIME * beat);
			c = mix(c, halo.rgb, (1.0 - smoothstep(fw * 0.85, fw * 0.85 + aa, d)) * g);
		}
		if (hp >= 0.0) {
			// The health bar, along the foot of the card, temporary hit points in blue on top of it.
			float bh = 0.095 * root;
			vec2 b0 = vec2(fw + 0.02 * root, size.y - fw - 0.02 * root - bh);
			vec2 b1 = vec2(size.x - b0.x, b0.y + bh);
			if (p.x > b0.x && p.x < b1.x && p.y > b0.y && p.y < b1.y) {
				float rim = 0.016 * root;
				float along = (p.x - b0.x - rim) / (b1.x - b0.x - 2.0 * rim);
				bool in_y = p.y > b0.y + rim && p.y < b1.y - rim;
				c = mix(c, vec3(0.0), 0.78);
				if (in_y && along > 0.0 && along < hp) c = hp_col;
			} else if (temp_hp > 0.0 && p.y > b0.y - 0.045 * root && p.y <= b0.y && p.x > b0.x && p.x < b0.x + (b1.x - b0.x) * min(1.0, temp_hp)) {
				c = vec3(0.56, 0.82, 1.0);
			}
		}
		if (badge_n > 0) {
			// Badges from the top left, as many to a row as fit.
			float bs = 0.25 * min(1.0, unit) * max(1.0, root * 0.8);
			float per = max(1.0, floor((size.x - 0.02) / bs));
			vec2 q = (p - vec2((size.x - per * bs) * 0.5, 0.02)) / bs;
			if (q.x >= 0.0 && q.y >= 0.0 && q.x < per) {
				int k = int(q.y) * int(per) + int(q.x);
				if (k < badge_n) {
					float n = badges[k];
					vec4 t = texture(atlas, (vec2(mod(n, 8.0), floor(n / 8.0)) + clamp(fract(q), 0.02, 0.98)) / 8.0);
					c = mix(c, t.rgb, t.a);
				}
			}
		}
	}
	ALBEDO = c * shade;
	ALPHA = a;
}
"""
const GHOST := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_test_disabled, depth_draw_never, cull_back, shadows_disabled;
uniform vec3 team = vec3(1.0);
void fragment() {
	vec2 e = min(UV, 1.0 - UV) * vec2(0.8, 0.96);
	if (UV2.x > 0.5) discard;
	ALBEDO = team;
	ALPHA = min(e.x, e.y) < 0.06 ? 0.55 : 0.16;
}
"""
const RING := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec4 col = vec4(1.0);
uniform float beat = 0.0;
void fragment() {
	ALBEDO = col.rgb;
	ALPHA = col.a * (beat > 0.0 ? 0.8 + 0.2 * sin(TIME * beat) : 1.0);
}
"""

func _init() -> void:
	_make_shared()
	mat = ShaderMaterial.new()
	mat.shader = _shader
	mat.render_priority = 1
	card = _part(_card_mesh, mat)
	base = _part(_base_mesh, null)
	base.position.y = BASE_H * 0.5

func _part(mesh: Mesh, m: Material, parent: Node3D = self) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

# ---------------------------------------------------------------- what it shows

## A creature (state Dictionary); look: see MapStage.put_creature. `atlas` holds the badges (MapStage3D draws it):
## badge_tile(key, colour) gives a badge's place in it.
func dress(c: Dictionary, look: Dictionary, atlas: Texture2D, badge_tile: Callable) -> void:
	data = c
	seat = look.get("seat", {})
	squeeze = look.get("squeeze", false)
	_team = PARTY if c.get("team", "") == "party" else FOE
	_alpha = 0.35 if look.get("ghost", false) else TokenScript.alpha_of(c)
	var tex: Texture2D = CharacterStore.portrait_texture(c.get("portrait", "")) if c.get("form", {}).is_empty() else null
	var mode := PICTURE
	if tex == null:
		tex = MonsterIcons.for_combatant(c)
		mode = ICON if tex != null else PLAIN
	_picture(tex, mode, Color(c.get("color", "#777777")))
	_word(TokenScript.initials_of(c) if mode == PLAIN else "", 0.4)
	var bar := TokenScript.health_of(c)
	_param("hp", bar.frac)
	_param("temp_hp", bar.temp)
	_param("hp_col", bar.color)
	_param("grey", 1.0 if TokenScript.is_down(c) else 0.0)
	_param("cross_out", 1.0 if TokenScript.is_dead(c) else 0.0)
	var tiles := PackedFloat32Array()
	for b in TokenScript.badges_of(c):
		tiles.append(badge_tile.call(str(b[0]), b[1]))
	_param("badge_n", tiles.size())
	tiles.resize(5)
	_param("badges", tiles)
	_param("atlas", atlas)
	var up := int(c.get("alt", 0))
	_tag("↑ %d ft" % up if up > 0 else "", Color.WHITE, Color("#123048"))
	_dressed()

## Somebody to talk to (Quests), as the 2D map draws them: their picture, a gold frame and their name.
func dress_person(o: Dictionary, secret: bool) -> void:
	_team = UIKit.GOLD
	_alpha = 0.5 if secret else 1.0
	var col := Color(str(o.get("color", "#5f6b73")))
	var tex: Texture2D = PortraitTemplates.preview(str(o.get("icon", "hood")), col, 128)
	_picture(tex, PICTURE if tex != null else PLAIN, col)
	_tag(str(o.get("name", "")).split(" ")[0] + (" (hidden)" if secret else ""), Color(1, 0.93, 0.75) if not secret else Color("#c8a0ff"), Color(0, 0, 0))
	_dressed()

## The ! or ? over somebody with a quest to give or take.
func dress_mark(mark: String) -> void:
	_team = Color("#2a1f10")
	_picture(null, PLAIN, Color("#ffd166") if mark == "!" else Color("#8fd0ff"))
	_word(mark, 0.62)
	words.modulate = Color("#2a1f10")
	words.outline_size = 0
	small = 0.42
	on_base = false
	_dressed()

## A floating spiritual weapon: a pale sword over a ring in its caster's colour.
func dress_weapon(col: Color) -> void:
	_team = col
	if _sword == null:
		var img := Image.new()
		img.load_svg_from_string("<svg xmlns='http://www.w3.org/2000/svg' width='128' height='128' viewBox='0 0 64 64'><g transform='rotate(14 32 32)' stroke='#3a2c10' stroke-width='1.2'>"
			+ "<path d='M32 2 L36.5 11 L35.5 41 L28.5 41 L27.5 11 Z' fill='#fff8d8'/><path d='M32 8 L32 41' stroke='#d9c98a'/><path d='M20 41 H44 V45.5 H20 Z' fill='#ffd973'/>"
			+ "<path d='M30 45.5 H34 V56 H30 Z' fill='#b98a3a'/><circle cx='32' cy='58.5' r='3.6' fill='#ffd973'/></g></svg>")
		_sword = _pic(ImageTexture.create_from_image(img))
	_picture(_sword, CUTOUT, col)
	_tag("Weapon", Color.WHITE, Color(0, 0, 0))
	hover = 0.25
	on_base = false
	_dressed()
	_ring(Color(col, 0.8), 0.0)

## An illusory double of creature `c` (Invoke Duplicity, Mislead): a faint copy of its picture, with no health or badges.
func dress_double(c: Dictionary, word: String) -> void:
	_team = Color(0.85, 0.75, 1.0)
	_alpha = 0.45
	var tex: Texture2D = CharacterStore.portrait_texture(c.get("portrait", "")) if c.get("form", {}).is_empty() else null
	var mode := PICTURE
	if tex == null:
		tex = MonsterIcons.for_combatant(c)
		mode = ICON if tex != null else PLAIN
	_picture(tex, mode, Color(c.get("color", "#7a5cff")))
	_word(TokenScript.initials_of(c) if mode == PLAIN else "", 0.4)
	_tag(word, Color.WHITE, Color(0, 0, 0))
	_dressed()

func _picture(tex: Texture2D, mode: int, col: Color) -> void:
	_param("pic", _pic(tex) if tex != null else null)
	_param("mode", mode)
	_param("col", col)

func _dressed() -> void:
	_param("team", _team)
	_param("unit", size())
	base.visible = on_base and seat.is_empty() and not lying()
	base.scale = Vector3(size(), 1.0, size())
	base.material_override = _base_material()
	var solid := _alpha > 0.99
	if solid and not data.is_empty() and not lying():
		if ghost == null:
			ghost = _part(_card_mesh, null, card)
		ghost.material_override = _shared("ghost" + _team.to_html(), _ghost_shader, {"team": _team}, 0)
	if ghost != null:
		ghost.visible = solid and not lying()
	if shadow == null:
		shadow = _part(_card_mesh, null, card)
		shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	shadow.visible = solid
	base.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if solid else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_param("alpha", _alpha * fade)
	_light()
	fresh = true

func _word(text: String, tall: float) -> void:
	if words == null:
		if text == "":
			return
		words = _label(96, 14)
	words.text = text
	words.pixel_size = tall / 96.0
	words.position = Vector3(0, 0.0, THICK * 0.5 + 0.012)

func _tag(text: String, col: Color, rim: Color) -> void:
	if tag == null:
		if text == "":
			return
		tag = _label(40, 14)
	tag.text = text
	tag.modulate = col
	tag.outline_modulate = rim
	var big := size()
	tag.pixel_size = (0.2 * minf(1.0, 8.0 / maxf(1.0, text.length())) if data.is_empty() else 0.16 / pow(big, 0.6)) / 40.0
	# Above the health bar; a name takes the foot of the card.
	tag.position = Vector3(0, -H * 0.5 + (0.1 if data.is_empty() else 0.25 / sqrt(big)), THICK * 0.5 + 0.014)

func _label(px: int, rim: int) -> Label3D:
	var l := Label3D.new()
	l.font_size = px
	l.outline_size = rim
	l.outline_modulate = Color(0, 0, 0, 0.75)
	l.shaded = false
	l.double_sided = false
	l.render_priority = 3
	l.outline_render_priority = 2
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	card.add_child(l)
	return l

func _param(what: String, v) -> void:
	mat.set_shader_parameter(what, v)

## As dim as the 2D map draws its square (1: not at all).
func set_shade(s: float) -> void:
	_param("shade", s)

## The light on a creature (1: full).
func set_light(s: float) -> void:
	s = snappedf(s, 0.02)
	if s != _lit_by:
		_lit_by = s
		set_shade(s)
		base.material_override = _base_material()

func highlight(current: bool, selected: bool, targetable: bool) -> void:
	is_current = current
	is_selected = selected
	is_targetable = targetable
	fresh = true
	_light()

## The pointer is on it: a little brighter, with a light rim.
func point_out(on: bool) -> void:
	_param("lit", 1.0 if on else 0.0)

## The ring about its base and the rim of its card: red when it can be aimed at, gold on its turn, white when it is
## selected. A flyer has one on its square always, in its side's colour.
func _light() -> void:
	var col := Color(0, 0, 0, 0)
	var beat := 0.0
	if is_targetable:
		col = TARGET
		beat = 6.0
	elif is_current:
		col = TURN
		beat = 4.0
	_param("halo", col)
	_param("beat", beat)
	_param("chosen", 1.0 if is_selected else 0.0)
	if col.a == 0.0 and is_selected:
		col = Color(1, 1, 1, 0.9)
	if col.a == 0.0 and air_goal() > 0.0:
		col = Color(_team, 0.8)
	_ring(col, beat)

func _ring(col: Color, beat: float) -> void:
	if col.a > 0.0 and ring == null:
		ring = _part(_ring_mesh, null)
	if ring != null:
		ring.visible = col.a > 0.0 and seat.is_empty()
		ring.scale = Vector3(size(), 1.0, size())
		if col.a > 0.0:
			ring.material_override = _shared("ring%s%s" % [col.to_html(), beat], _ring_shader, {"col": col, "beat": beat}, 1)

func react(col: Color, strength: float) -> void:
	_flash = 1.0
	_flash_col = col
	_shake = maxf(_shake, strength)

func set_fade(a: float) -> void:
	fade = a
	_param("alpha", _alpha * a)
	for p in [ghost, shadow]:
		if p != null:
			p.visible = a > 0.99 and _alpha > 0.99 and not (p == ghost and lying())

# ---------------------------------------------------------------- its size and place

## Size in squares (as the 2D token's: a form can change it, a squeezing creature is drawn a size smaller).
func cells() -> int:
	var sz: int = data.get("sz", 1)
	if not data.get("form", {}).is_empty():
		sz = int(data.form.get("sz", sz))
	return sz - 1 if squeeze and sz > 1 else sz

## How big its card is, in cards of one square.
func size() -> float:
	return small * cells() * (0.5 if seat.has("rope") else (TokenScript.RIDER_SCALE if seat.has("mount") else 1.0))

## Bodies and the unconscious lie on the ground, under whoever stands there.
func lying() -> bool:
	if data.is_empty() or not seat.is_empty():
		return false
	if TokenScript.is_dead(data) or TokenScript.has_cond(data, "unconscious"):
		return true
	return TokenScript.is_down(data) and not (Session.vengine != null and Session.vengine.beyond_death(data))

## How far up a flyer is drawn (squares): true to scale to 15 ft; higher up is drawn closer, or it would be out of
## the picture (at most 5.5 squares). Its tag says the height in feet.
func air_goal() -> float:
	if not seat.is_empty() or lying():
		return 0.0
	var ft := float(data.get("alt", 0))
	return ft / 5.0 if ft <= 15.0 else 3.0 + 2.5 * (1.0 - exp(-(ft - 15.0) / 60.0))

## Whether it is moving by itself (and so has to be posed every frame).
func lively() -> bool:
	return is_current or _flash > 0.0 or _shake > 0.0 or air != air_goal()

func tick(delta: float) -> void:
	air = lerpf(air, air_goal(), 1.0 - exp(-delta * 6.0)) if absf(air - air_goal()) > 0.001 else air_goal()
	if is_current:
		_pulse += delta * 2.2
	if _flash > 0.0 or _shake > 0.0:
		_flash = maxf(0.0, _flash - delta * 4.0)
		_shake = maxf(0.0, _shake - delta * 5.0)
		_param("flash", Color(_flash_col, _flash))

## Stand it on its place for a camera turned `yaw`, its card leaning back by `lean`. `mount`: the piece it rides.
func pose(yaw: float, lean: float, mount: Self) -> void:
	fresh = false
	var n := size()
	var mid := spot + Vector2.ONE * cells() * 0.5
	var turn := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -lean)
	var at := Vector3.ZERO
	if mount != null:
		# On its mount's back: high on the mount's card, so the mount's own picture can still be seen.
		position = mount.position
		var m := mount.size()
		at = mount.card.position + turn * Vector3(0, H * (m * 0.24 + n * 0.5), THICK * (m + n) * 0.5 + 0.02)
	elif seat.has("rope"):
		# At the top of the rope, two abreast and then upwards.
		position = Vector3(mid.x, ground, mid.y)
		var i := int(seat.rope)
		at = Vector3(0, 2.4, 0) + turn * Vector3((i % 2 - 0.5) * W * 0.55, (i / 2) * H * 0.55 + H * 0.25, 0)
	elif lying():
		# Flat on the ground, each turned its own way, whichever way the camera looks.
		position = Vector3(mid.x, ground + under, mid.y)
		turn = Basis(Vector3.UP, (float(hash(cid) & 255) / 255.0 - 0.5) * 1.1) * Basis(Vector3.RIGHT, -PI * 0.5)
		at = Vector3(0, THICK * 0.5 * n, 0)
	else:
		position = Vector3(mid.x, ground + under + hop, mid.y)
		at = Vector3(0, air + hover + (BASE_H if base.visible else 0.0) + (H * cos(lean) * 0.5 + THICK * 0.6) * n, 0)
	if is_current and not lying():
		at.y += absf(sin(_pulse)) * 0.05
	if _shake > 0.0:
		at += turn * Vector3(randf_range(-0.08, 0.08), randf_range(-0.08, 0.08), 0) * _shake
	card.transform = Transform3D(turn.scaled(Vector3.ONE * n), at)
	base.position.y = air + BASE_H * 0.5
	_pose_air()

func _pose_air() -> void:
	var up := air
	if up > 0.02 and stalk == null:
		stalk = _part(_stalk_mesh, _plain("stalk", Color("#aebfd0")))
		blot = _part(_disc_mesh, _shared("blot", _ring_shader, {"col": Color(0, 0, 0, 0.4), "beat": 0.0}, 0))
		blot.position.y = 0.015
	if stalk != null:
		stalk.visible = up > 0.02
		blot.visible = stalk.visible
		stalk.scale = Vector3(1, maxf(up, 0.01), 1)
		stalk.position.y = up * 0.5
		var n := size()
		blot.scale = Vector3(n, 1, n)
	if ring != null:
		ring.position.y = 0.025 - hop

## The middle of its card, and the middle of the card's top edge, in the world.
func middle() -> Vector3:
	return position + card.position

func crown() -> Vector3:
	return position + card.transform * Vector3(0, H * 0.5, 0)

## Whether a ray meets its card.
func hit_by(from: Vector3, dir: Vector3) -> bool:
	return hit_at(from, dir) < INF

## How far along a ray it meets the card (INF: it doesn't).
func hit_at(from: Vector3, dir: Vector3) -> float:
	var off := middle() - from
	var along := off.dot(dir)
	if along <= 0.0 or off.length_squared() - along * along > pow(0.7 * size(), 2.0):
		return INF
	var inv := (transform * card.transform).affine_inverse()
	var a := inv * from
	var d := inv.basis * dir
	if absf(d.z) < 1e-6 or a.z / d.z > 0.0:
		return INF
	var p := a - d * (a.z / d.z)
	return -a.z / d.z if absf(p.x) <= W * 0.5 and absf(p.y) <= H * 0.5 else INF

## The corners of its card in the world.
func corners() -> Array:
	return [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)].map(func(k): return position + card.transform * Vector3(k.x * W * 0.5, k.y * H * 0.5, 0))

# ---------------------------------------------------------------- shared parts

func _base_material() -> Material:
	return _plain("base", _team.darkened(0.3) * snappedf(_lit_by, 0.1), _alpha)

static func _plain(what: String, col: Color, alpha := 1.0) -> Material:
	var key := "%s%s%.2f" % [what, col.to_html(), alpha]
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(col, alpha)
		m.roughness = 1.0
		m.metallic_specular = 0.0
		m.disable_receive_shadows = true   # its own card would streak it
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA   # drawn with the cards, over the outlines (see CARD)
		m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_ALWAYS
		m.render_priority = 1
		_mats[key] = m
	return _mats[key]

static func _shared(key: String, sh: Shader, params: Dictionary, priority: int) -> Material:
	if not _mats.has(key):
		var m := ShaderMaterial.new()
		m.shader = sh
		m.render_priority = priority
		for k in params:
			m.set_shader_parameter(k, params[k])
		_mats[key] = m
	return _mats[key]

## A picture with smaller copies of itself, so it doesn't sparkle from far off.
static func _pic(tex: Texture2D) -> Texture2D:
	if not _pics.has(tex):
		var img := tex.get_image()
		if img == null or img.is_empty():
			return tex
		img = img.duplicate()
		if img.is_compressed():
			img.decompress()
		if img.get_width() > 512:
			img.resize(512, 512 * img.get_height() / img.get_width(), Image.INTERPOLATE_BILINEAR)
		img.generate_mipmaps()
		_pics[tex] = ImageTexture.create_from_image(img)
	return _pics[tex]

static func _make_shared() -> void:
	if _shader != null:
		return
	_shader = Shader.new()
	_shader.code = CARD
	_ghost_shader = Shader.new()
	_ghost_shader.code = GHOST
	_ring_shader = Shader.new()
	_ring_shader.code = RING
	_card_mesh = _make_card()
	_base_mesh = CylinderMesh.new()
	_base_mesh.top_radius = BASE_R - 0.03
	_base_mesh.bottom_radius = BASE_R
	_base_mesh.height = BASE_H
	_base_mesh.radial_segments = 28
	_base_mesh.rings = 1
	_stalk_mesh = CylinderMesh.new()
	_stalk_mesh.top_radius = 0.022
	_stalk_mesh.bottom_radius = 0.022
	_stalk_mesh.height = 1.0
	_stalk_mesh.radial_segments = 6
	_stalk_mesh.rings = 1
	_ring_mesh = _make_ring(0.405, 0.495)
	_disc_mesh = _make_ring(0.0, 0.38)

## The card: a rounded front and the edge around it. UV runs over the front; UV2.x is 1 on the edge.
static func _make_card() -> ArrayMesh:
	var rim := PackedVector2Array()
	for k in 4:
		var c: Vector2 = [Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1), Vector2(1, -1)][k] * Vector2(W * 0.5 - ROUND, H * 0.5 - ROUND)
		for i in 6:
			rim.append(c + Vector2.from_angle((k + i / 5.0) * PI * 0.5) * ROUND)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var put := func(p: Vector2, z: float, side: float, n: Vector3) -> void:
		st.set_normal(n)
		st.set_uv(Vector2(p.x / W + 0.5, 0.5 - p.y / H))
		st.set_uv2(Vector2(side, 0))
		st.add_vertex(Vector3(p.x, p.y, z))
	var f := THICK * 0.5
	for i in rim.size():
		var p := rim[i]
		var q := rim[(i + 1) % rim.size()]
		put.call(Vector2.ZERO, f, 0.0, Vector3.BACK)
		put.call(q, f, 0.0, Vector3.BACK)
		put.call(p, f, 0.0, Vector3.BACK)
		var n2 := (q - p).orthogonal().normalized() * -1.0
		var n := Vector3(n2.x, n2.y, 0)
		for e in [[p, f], [q, f], [q, -f], [p, f], [q, -f], [p, -f]]:
			put.call(e[0], e[1], 1.0, n)
	return st.commit()

static func _make_ring(r0: float, r1: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 40:
		var a := Vector2.from_angle(TAU * i / 40.0)
		var b := Vector2.from_angle(TAU * (i + 1) / 40.0)
		for p: Vector2 in [a * r0, a * r1, b * r1, a * r0, b * r1, b * r0]:
			st.set_normal(Vector3.UP)
			st.add_vertex(Vector3(p.x, 0, p.y))
	return st.commit()
