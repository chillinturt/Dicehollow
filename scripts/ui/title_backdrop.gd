class_name TitleBackdrop
extends Control
## The main menu's backdrop (polish chat 5), drawn in code like the rest of the game: a dusk sky with stars and a
## moon, layered mountains, a castle on a hill with lit windows, pine-covered hills, drifting mist and fireflies.
## The layers shift a little with the mouse (parallax) and drift slowly on their own. A dark wash on the left keeps
## the menu readable.

const SKY_TOP := Color("#0b0a18")
const SKY_MID := Color("#251b3a")
const SKY_LOW := Color("#6e4250")
const MOON := Color("#f3e6c4")
const FAR := Color("#2c2242")
const MID := Color("#1e1830")
const CASTLE := Color("#15111f")
const NEAR := Color("#0e0b16")
const WINDOW := Color("#ffcf6a")

var _t := 0.0
var _par := Vector2.ZERO
var _stars: Array = []
var _flies: Array = []
var _windows: Array = []

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1771
	for i in 140:
		_stars.append([Vector2(rng.randf(), pow(rng.randf(), 1.6) * 0.55), rng.randf_range(0.6, 1.8), rng.randf() * TAU, rng.randf_range(0.6, 2.2)])
	for i in 26:
		_flies.append([Vector2(rng.randf(), rng.randf_range(0.72, 0.97)), rng.randf() * TAU, rng.randf_range(0.2, 0.6), rng.randf_range(10.0, 40.0)])
	# Lit windows on the castle: [x, y] in castle units, each with its own flicker.
	for w in [[-0.9, -2.1], [-0.4, -2.1], [0.5, -1.4], [1.1, -1.4], [-1.6, -0.9], [1.7, -0.9], [0.0, -3.4], [-0.1, -0.7], [2.6, -2.5]]:
		_windows.append([Vector2(w[0], w[1]), rng.randf() * TAU])

func _process(delta: float) -> void:
	_t += delta
	var vp := get_viewport()
	if vp:
		var m := vp.get_mouse_position()
		var s := size if size.x > 0 else Vector2(1600, 900)
		var target := Vector2(clampf(m.x / s.x, 0, 1) - 0.5, clampf(m.y / s.y, 0, 1) - 0.5)
		_par = _par.lerp(target, clampf(delta * 2.0, 0, 1))
	queue_redraw()

## A ridge line across the screen: y in screen pixels for x, from a few sines (seeded per layer).
func _ridge(x: float, base: float, amp: float, seed_f: float) -> float:
	return base - amp * (0.55 * sin(x * 0.0021 + seed_f) + 0.3 * sin(x * 0.0057 + seed_f * 2.3) + 0.15 * sin(x * 0.013 + seed_f * 4.1))

func _layer(base: float, amp: float, seed_f: float, col: Color, shift: float) -> PackedVector2Array:
	var w := size.x
	var h := size.y
	var pts := PackedVector2Array()
	var step := maxf(8.0, w / 160.0)
	var x := -40.0
	while x <= w + 40.0:
		pts.append(Vector2(x, _ridge(x + shift, base, amp, seed_f)))
		x += step
	pts.append(Vector2(w + 40.0, h + 10))
	pts.append(Vector2(-40.0, h + 10))
	draw_colored_polygon(pts, col)
	return pts

func _draw() -> void:
	var w := size.x
	var h := size.y
	if w <= 0 or h <= 0:
		return
	# Sky: three colour stops.
	draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w, h * 0.45), Vector2(0, h * 0.45)]),
		PackedColorArray([SKY_TOP, SKY_TOP, SKY_MID, SKY_MID]))
	draw_polygon(PackedVector2Array([Vector2(0, h * 0.45), Vector2(w, h * 0.45), Vector2(w, h * 0.78), Vector2(0, h * 0.78)]),
		PackedColorArray([SKY_MID, SKY_MID, SKY_LOW, SKY_LOW]))
	draw_rect(Rect2(0, h * 0.78, w, h * 0.22), SKY_LOW)
	# Stars, twinkling.
	for s in _stars:
		var p: Vector2 = s[0] * Vector2(w, h) + _par * Vector2(-6, -3)
		var a := 0.35 + 0.65 * (0.5 + 0.5 * sin(_t * float(s[3]) + float(s[2])))
		draw_circle(p, float(s[1]), Color(1, 0.97, 0.9, a * (1.0 - p.y / (h * 0.6))))
	# The moon and its glow.
	var mc := Vector2(w * 0.8, h * 0.2) + _par * Vector2(-10, -5)
	var mr := h * 0.05
	for i in 6:
		draw_circle(mc, mr * (1.0 + i * 0.7), Color(MOON, 0.05 - i * 0.007))
	draw_circle(mc, mr, MOON)
	draw_circle(mc + Vector2(mr * 0.3, -mr * 0.2), mr * 0.22, Color(MOON.darkened(0.12), 0.7))
	draw_circle(mc + Vector2(-mr * 0.35, mr * 0.3), mr * 0.14, Color(MOON.darkened(0.1), 0.6))
	# Far and middle mountains.
	var drift := _t * 4.0
	_layer(h * 0.62, h * 0.16, 1.3, FAR, _par.x * -20.0 + drift * 0.2)
	var mid_shift := _par.x * -40.0
	_layer(h * 0.72, h * 0.11, 4.7, MID, mid_shift)
	# The castle on its hill, on the middle layer, right of centre (it moves with that layer).
	var lx := w * 0.66
	_castle(Vector2(lx - mid_shift, minf(_ridge(lx, h * 0.72, h * 0.11, 4.7) + h * 0.012, h * 0.7)), h * 0.028)
	# Mist between the layers.
	for i in 5:
		var mx := fposmod(i * w * 0.31 + _t * (8.0 + i * 3.0), w * 1.6) - w * 0.3
		var my := h * (0.74 + i * 0.035)
		draw_set_transform(Vector2(mx, my), 0.0, Vector2(6.0, 1.0))
		draw_circle(Vector2.ZERO, h * 0.06, Color(0.75, 0.7, 0.85, 0.045))
		draw_set_transform(Vector2.ZERO)
	# Near hills with pines.
	_layer(h * 0.86, h * 0.07, 8.2, NEAR, _par.x * -80.0 + drift)
	var step := maxf(10.0, w / 90.0)
	var x := -20.0
	var k := 0
	while x < w + 20.0:
		var tx := x + fposmod(k * 37.0, 23.0)
		var ty := _ridge(tx + _par.x * -80.0 + drift, h * 0.86, h * 0.07, 8.2)
		var th := h * (0.035 + 0.025 * fposmod(k * 0.618, 1.0))
		if fposmod(k * 0.37, 1.0) > 0.25:
			_pine(Vector2(tx, ty + 4), th)
		x += step
		k += 1
	# Fireflies.
	for f in _flies:
		var fp: Vector2 = f[0] * Vector2(w, h) + Vector2(sin(_t * float(f[2]) + float(f[1])), cos(_t * float(f[2]) * 1.3 + float(f[1]))) * float(f[3])
		var fa := 0.5 + 0.5 * sin(_t * 2.0 + float(f[1]) * 3.0)
		draw_circle(fp, 6.0, Color(1.0, 0.85, 0.4, 0.08 * fa))
		draw_circle(fp, 1.8, Color(1.0, 0.92, 0.6, 0.85 * fa))
	# The dark wash behind the menu on the left.
	var wash := Color(UIKit.BG, 0.82)
	draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(w * 0.42, 0), Vector2(w * 0.42, h), Vector2(0, h)]),
		PackedColorArray([wash, Color(wash, 0.0), Color(wash, 0.0), wash]))

func _pine(base: Vector2, hgt: float) -> void:
	var wd := hgt * 0.38
	for i in 3:
		var y0 := base.y - hgt * (0.25 + i * 0.25)
		var ww := wd * (1.0 - i * 0.25)
		draw_colored_polygon(PackedVector2Array([Vector2(base.x - ww, y0 + hgt * 0.3), Vector2(base.x + ww, y0 + hgt * 0.3), Vector2(base.x, y0 - hgt * 0.2)]), NEAR)
	draw_rect(Rect2(base.x - hgt * 0.04, base.y - hgt * 0.12, hgt * 0.08, hgt * 0.14), NEAR)

## A castle silhouette standing on `foot`, in units of `u` pixels: a keep with a spire, two towers, curtain walls.
func _castle(foot: Vector2, u: float) -> void:
	var c := CASTLE
	var r := func(x0: float, y0: float, x1: float, y1: float) -> void:
		draw_rect(Rect2(foot + Vector2(x0, y0) * u, Vector2(x1 - x0, y1 - y0) * u), c)
	var tri := func(x0: float, x1: float, yb: float, yt: float) -> void:
		draw_colored_polygon(PackedVector2Array([foot + Vector2(x0, yb) * u, foot + Vector2(x1, yb) * u, foot + Vector2((x0 + x1) * 0.5, yt) * u]), c)
	# Hill under it.
	draw_set_transform(foot + Vector2(0, u * 1.2), 0.0, Vector2(3.2, 1.0))
	draw_circle(Vector2.ZERO, u * 2.0, MID)
	draw_set_transform(Vector2.ZERO)
	r.call(-3.0, -1.3, 3.0, 0.5)         # curtain wall
	for i in 7:                           # crenels
		r.call(-3.0 + i * 0.9, -1.65, -2.6 + i * 0.9, -1.3)
	r.call(-1.3, -3.0, 1.3, 0.5)          # keep
	r.call(-0.45, -4.2, 0.45, -3.0)       # keep tower
	tri.call(-0.6, 0.6, -4.2, -5.6)       # spire
	r.call(-2.4, -2.0, -1.5, 0.5)         # left tower
	tri.call(-2.6, -1.3, -2.0, -2.9)
	r.call(1.5, -2.0, 2.4, 0.5)           # right tower
	tri.call(1.3, 2.6, -2.0, -2.9)
	r.call(2.3, -3.0, 3.0, 0.5)           # far right turret
	tri.call(2.2, 3.1, -3.0, -3.7)
	# A pennant on the spire, waving.
	var tip := foot + Vector2(0, -5.6) * u
	draw_line(tip, tip + Vector2(0, -u * 0.9), c, maxf(1.0, u * 0.08))
	var wv := sin(_t * 3.0) * u * 0.12
	draw_colored_polygon(PackedVector2Array([tip + Vector2(0, -u * 0.9), tip + Vector2(u * 0.8, -u * 0.75 + wv), tip + Vector2(0, -u * 0.55)]), Color("#7a2630"))
	# Lit windows, flickering a little.
	for wnd in _windows:
		var a := 0.75 + 0.25 * sin(_t * 1.7 + float(wnd[1]))
		var p: Vector2 = foot + wnd[0] * u
		draw_rect(Rect2(p - Vector2(u * 0.12, u * 0.18), Vector2(u * 0.24, u * 0.36)), Color(WINDOW, a))
		draw_circle(p, u * 0.5, Color(WINDOW, 0.06 * a))
