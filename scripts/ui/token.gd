extends Node2D
## A creature token: circular portrait (or monster icon, or initials), team ring, HP bar, condition badges, turn glow.

const CELL := 64
const MASK := preload("res://scripts/ui/circle_mask.gdshader")
## A rider's token, drawn on top of its mount's (battle.gd places it).
const RIDER_SCALE := 0.7

var cid := ""
var data: Dictionary = {}
var is_current := false
var is_selected := false
var is_targetable := false
var sprite: Sprite2D
var _pulse := 0.0
var _flash := 0.0
var _flash_col := Color.WHITE
var _shake := 0.0
var _jitter := Vector2.ZERO
var _sprite_base := Vector2.ZERO

func _ready() -> void:
	sprite = Sprite2D.new()
	sprite.centered = true
	var mat = ShaderMaterial.new()
	mat.shader = MASK
	sprite.material = mat
	add_child(sprite)

func setup(c: Dictionary) -> void:
	data = c
	var sz: int = cells()
	var tex = CharacterStore.portrait_texture(c.get("portrait", ""))
	sprite.texture = tex
	if tex:
		var px = sz * CELL - 12
		sprite.scale = Vector2.ONE * (float(px) / tex.get_width())
		_sprite_base = Vector2(sz, sz) * CELL * 0.5
		sprite.position = _sprite_base + _jitter
	sprite.visible = tex != null and c.get("form", {}).is_empty()
	(sprite.material as ShaderMaterial).set_shader_parameter("grey", 1.0 if is_down(c) else 0.0)
	modulate.a = alpha_of(c)
	# Up in a Rope Trick space: a half-size ghost above the rope (the stage fans them out).
	var roped := has_tag(c, "rope_trick")
	scale = Vector2.ONE * (0.5 if roped else (RIDER_SCALE if c.has("mount") else 1.0))
	visible = not has_cond(c, "banished")
	queue_redraw()

# ---- what a piece shows of its creature (the 3D view's standees read these too)

static func has_tag(c: Dictionary, tag: String) -> bool:
	for e in c.get("effects", []):
		if e.get("tag", "") == tag:
			return true
	return false

static func has_cond(c: Dictionary, cond: String) -> bool:
	for e in c.get("effects", []):
		if e.get("cond", "") == cond:
			return true
	return false

## Dead, for good or until raised: drawn with a red cross.
static func is_dead(c: Dictionary) -> bool:
	return c.get("dead", false) or c.get("death", {}).get("dead", false)

## Dead or dying: drawn grey.
static func is_down(c: Dictionary) -> bool:
	return is_dead(c) or (c.get("kind", "") == "pc" and int(c.hp) <= 0)

## How solid the piece is drawn: bodies, the invisible and hidden, and those up a rope are see-through.
static func alpha_of(c: Dictionary) -> float:
	var a: float = 0.45 if c.get("dead", false) else (0.55 if has_cond(c, "invisible") or c.get("hidden", false) else 1.0)
	return minf(a, 0.5) if has_tag(c, "rope_trick") else a

## The health bar: {"frac", "temp" (as fractions of the full bar), "color"}. A changed form shows the form's own.
static func health_of(c: Dictionary) -> Dictionary:
	var hp := float(c.get("hp", 0))
	var mx := maxf(1.0, float(c.get("max_hp", 1)))
	var form: Dictionary = c.get("form", {})
	if not form.is_empty():
		hp = float(form.hp)
		mx = maxf(1.0, float(form.max_hp))
	var frac := clampf(hp / mx, 0.0, 1.0)
	var col := Color("#5cc892") if frac > 0.5 else (Color("#e8b84a") if frac > 0.25 else Color("#ff5a4a"))
	if not form.is_empty():
		col = Color("#7fdc7f").lerp(Color("#c8a0ff"), 0.5)
	return {"frac": frac, "temp": maxf(0.0, float(c.get("temp_hp", 0)) / mx), "color": col}

## Concentration and condition badges, at most five: [[key, colour]...].
static func badges_of(c: Dictionary) -> Array:
	var badges: Array = []
	if not c.get("conc", {}).is_empty():
		badges.append(["C", Color("#c8a0ff")])
	var seen := {}
	for e in c.get("effects", []):
		if badges.size() >= 5:
			break
		var cond: String = e.get("cond", "")
		var key := ""
		var bcol := Color("#e0a0ff")
		if cond != "":
			key = cond
		elif e.get("tag", "") in ["rage", "bladesong", "haste", "bonded", "bardic_inspiration", "hunters_mark", "hex", "hexblade_curse"]:
			key = str(e.tag)
			bcol = Color("#ffd166")
		elif e.get("spell", "") == "faerie_fire" or str(e.get("name", "")) == "Outlined" or e.get("mods", {}).get("grants_advantage", false):
			key = "outlined"
			bcol = Color("#ff9be8")
		if key == "" or seen.has(key):
			continue
		seen[key] = true
		badges.append([key, bcol])
	return badges

## One badge, centred on bp, 16 pixels across.
static func draw_badge(ci: CanvasItem, key: String, col: Color, bp: Vector2) -> void:
	ci.draw_circle(bp, 8, Color(0, 0, 0, 0.8))
	ci.draw_circle(bp, 7, Color(col, 0.9))
	if not _draw_glyph(ci, key, bp):
		var txt := key if key == "C" else key.substr(0, 2).capitalize()
		ci.draw_string(ThemeDB.fallback_font, bp + Vector2(-6, 4), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color.BLACK)

## Initials for a creature with neither picture nor icon (its form's name, when changed).
static func initials_of(c: Dictionary) -> String:
	var form: Dictionary = c.get("form", {})
	return UIKit.initials(str((c if form.is_empty() else form).get("name", "?")))

## Squeezing into a space one size smaller (EngineBase.squeezed; battle.gd sets it before setup).
var squeeze := false

## Size in cells (wild shape forms can change it; a squeezing creature is drawn a size smaller).
func cells() -> int:
	var sz: int = data.get("sz", 1)
	if not data.get("form", {}).is_empty():
		sz = int(data.form.get("sz", sz))
	if squeeze and sz > 1:
		sz -= 1
	return sz

## Centre of the token in map pixels.
func center() -> Vector2:
	return position + Vector2.ONE * cells() * CELL * 0.5 * scale.x

## Flash a colour over the token and shake it (strength ~1 for a hit, ~2 for a crit).
func hit_react(col: Color, strength := 1.0) -> void:
	_flash = 1.0
	_flash_col = col
	_shake = maxf(_shake, strength)

## The creature whose turn it is bobs gently (pixels up).
func _bob() -> float:
	return absf(sin(_pulse * 0.55)) * 3.0 if is_current and not data.get("dead", false) else 0.0

func _process(delta: float) -> void:
	if is_current or is_targetable:
		_pulse += delta * 4.0
		sprite.position = _sprite_base + _jitter + Vector2(0, -_bob())
		queue_redraw()
	if _flash > 0.0 or _shake > 0.0:
		_flash = maxf(0.0, _flash - delta * 4.0)
		_shake = maxf(0.0, _shake - delta * 5.0)
		_jitter = Vector2(randf_range(-1, 1), randf_range(-1, 1)) * 5.0 * _shake if _shake > 0.0 else Vector2.ZERO
		sprite.modulate = Color.WHITE.lerp(_flash_col, _flash)
		sprite.position = _sprite_base + _jitter + Vector2(0, -_bob())
		queue_redraw()

func _draw() -> void:
	if data.is_empty():
		return
	draw_set_transform(_jitter)
	var sz := cells()
	var size = sz * CELL
	var c = Vector2(size, size) * 0.5
	var r = size * 0.5 - 5.0
	var team_col = Color("#4aa3ff") if data.get("team", "") == "party" else Color("#ff5a4a")
	var col = Color(data.get("color", "#777777"))
	# Shadow: soft, on the ground; it stays put and shrinks a little while the token bobs.
	# Up in the air (flying up, PHB p.191) the token rides higher over a smaller, fainter shadow.
	var up: int = int(data.get("alt", 0))
	var air: float = minf(16.0, 6.0 + up * 0.2) if up > 0 else 0.0
	var lift := _bob() + air
	var shade: float = 0.55 if up > 0 else 1.0
	var shrink: float = r * 0.25 if up > 0 else 0.0
	draw_circle(c + Vector2(3, 5), r + 3 - lift * 0.4 - shrink, Color(0, 0, 0, 0.18 * shade))
	draw_circle(c + Vector2(3, 5), r + 1 - lift * 0.4 - shrink, Color(0, 0, 0, 0.3 * shade))
	draw_set_transform(_jitter + Vector2(0, -lift))
	if is_current:
		var g = 0.5 + 0.5 * sin(_pulse)
		draw_circle(c, r + 7 + g * 2, Color(1, 0.85, 0.35, 0.25 + 0.2 * g))
	if is_targetable:
		var g2 = 0.5 + 0.5 * sin(_pulse * 1.5)
		draw_arc(c, r + 6, 0, TAU, 48, Color(1, 0.3, 0.25, 0.6 + 0.4 * g2), 3)
	if not sprite.visible:
		draw_circle(c, r, col.darkened(0.35))
		draw_circle(c, r - 4, col)
		var icon = MonsterIcons.for_combatant(data)
		if icon:
			var half = r * 0.78
			# Dark offset copy so white icons still read on pale tokens (skeletons, ghosts).
			draw_texture_rect(icon, Rect2(c - Vector2(half, half) + Vector2(1.5, 2), Vector2(half, half) * 2.0), false, Color(0, 0, 0, 0.45))
			draw_texture_rect(icon, Rect2(c - Vector2(half, half), Vector2(half, half) * 2.0), false, Color(1, 1, 1, 0.95))
		else:
			var label := initials_of(data)
			var fs = int(r * 0.8)
			var font = ThemeDB.fallback_font
			var ts = font.get_string_size(label, HORIZONTAL_ALIGNMENT_CENTER, -1, fs)
			draw_string(font, c + Vector2(-ts.x * 0.5, fs * 0.35), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.95))
	if _flash > 0.0 and not sprite.visible:
		draw_circle(c, r, Color(_flash_col, 0.6 * _flash))
	draw_arc(c, r, 0, TAU, 48, team_col, 3.5 if not is_selected else 5.0)
	if is_selected:
		draw_arc(c, r + 4, 0, TAU, 48, Color(1, 1, 1, 0.9), 2)
	# HP bar.
	var hpb := health_of(data)
	var bw = size - 14.0
	var by = size - 9.0
	draw_rect(Rect2(7, by, bw, 7), Color(0, 0, 0, 0.75))
	draw_rect(Rect2(8, by + 1, (bw - 2) * hpb.frac, 5), hpb.color)
	if hpb.temp > 0.0:
		draw_rect(Rect2(8, by - 4, minf(bw - 2, (bw - 2) * hpb.temp), 3), Color("#8fd0ff"))
	# Concentration and condition badges.
	var badges := badges_of(data)
	for i in badges.size():
		draw_badge(self, str(badges[i][0]), badges[i][1], Vector2(10 + i * 17, 10))
	# Height tag: a small up-arrow and the feet above the ground.
	if up > 0:
		var txt2 := "%d ft" % up
		var font2 = ThemeDB.fallback_font
		var tw: float = font2.get_string_size(txt2, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		var box := Rect2(Vector2(size - tw - 22, size - 30), Vector2(tw + 18, 15))
		draw_rect(box, Color(0.05, 0.12, 0.2, 0.85))
		draw_rect(box, Color("#8fd0ff"), false, 1.0)
		var ax: float = box.position.x + 7
		var ay: float = box.position.y + 7.5
		draw_colored_polygon(PackedVector2Array([Vector2(ax - 4, ay + 3), Vector2(ax + 4, ay + 3), Vector2(ax, ay - 4)]), Color("#8fd0ff"))
		draw_string(font2, Vector2(box.position.x + 13, box.position.y + 11.5), txt2, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE)
	if is_dead(data):
		draw_line(c - Vector2(r, r) * 0.6, c + Vector2(r, r) * 0.6, Color("#ff3030"), 5)
		draw_line(c + Vector2(-r, r) * 0.6, c + Vector2(r, -r) * 0.6, Color("#ff3030"), 5)


## Small vector glyphs for status badges, centred on p. Returns false if there is no glyph for the key.
static func _draw_glyph(ci: CanvasItem, key: String, p: Vector2) -> bool:
	var k := Color.BLACK
	match key:
		"outlined":  # Faerie Fire: a glowing starburst.
			for i in 4:
				var a := PI * 0.25 * i
				var d := Vector2(cos(a), sin(a)) * 5.5
				ci.draw_line(p - d, p + d, k, 1.5)
			ci.draw_circle(p, 2.0, k)
		"restrained", "grappled":  # Web: spokes plus a ring.
			for i in 4:
				var a2 := PI * 0.25 * i
				var d2 := Vector2(cos(a2), sin(a2)) * 5.5
				ci.draw_line(p - d2, p + d2, k, 1.0)
			ci.draw_arc(p, 3.0, 0, TAU, 12, k, 1.0)
		"frightened":
			ci.draw_line(p + Vector2(0, -5), p + Vector2(0, 1), k, 2.0)
			ci.draw_circle(p + Vector2(0, 4), 1.3, k)
		"poisoned":
			ci.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -5), p + Vector2(3.5, 1), p + Vector2(0, 5), p + Vector2(-3.5, 1)]), k)
		"prone":
			ci.draw_line(p + Vector2(-5, 3), p + Vector2(5, 3), k, 2.0)
			ci.draw_circle(p + Vector2(-3.5, -1), 1.8, k)
		"blinded":
			ci.draw_arc(p, 4.0, PI, TAU, 8, k, 1.5)
			ci.draw_arc(p, 4.0, 0, PI, 8, k, 1.5)
			ci.draw_line(p + Vector2(-5, 5), p + Vector2(5, -5), k, 1.5)
		"paralyzed", "stunned", "unconscious", "petrified", "incapacitated":
			ci.draw_rect(Rect2(p + Vector2(-3.5, -4), Vector2(2.5, 8)), k)
			ci.draw_rect(Rect2(p + Vector2(1, -4), Vector2(2.5, 8)), k)
		"charmed":
			ci.draw_circle(p + Vector2(-2, -1.5), 2.3, k)
			ci.draw_circle(p + Vector2(2, -1.5), 2.3, k)
			ci.draw_colored_polygon(PackedVector2Array([p + Vector2(-4.2, -0.5), p + Vector2(4.2, -0.5), p + Vector2(0, 4.5)]), k)
		_:
			return false
	return true
