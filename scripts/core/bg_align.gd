class_name BgAlign
extends RefCounted
## Lining a background image up with the map grid.
##
## Where the picture sits is state.bg_rect = [x, y, w, h]: the image's top-left corner and size in map squares
## (floats, so a picture with a border can start half a square off the map). No bg_rect means the old
## behaviour: the picture is stretched over the whole map. Everything here is pure maths on that rect, plus
## finding the grid printed in a picture so the DM doesn't have to line it up by eye.

const MIN_MAP := 8
const MAX_MAP_W := 120
const MAX_MAP_H := 120
## Stored resolution: aim for this many image pixels per map square (CELL is 64 on screen at zoom 1).
const PPSQ_MIN := 64.0
const PPSQ_MAX := 100.0
## Longest side of a stored picture.
const TEX_CAP := 8192
## A picture imported before it has been lined up is kept at most this big (re-made from the original once aligned).
const UNALIGNED_CAP := 4096

## A rect from a request or a save, checked: [x, y, w, h] floats, or [] for "stretch over the map".
static func clean_rect(v) -> Array:
	if not (v is Array or v is PackedFloat32Array or v is PackedFloat64Array) or v.size() != 4:
		return []
	var out: Array = []
	for i in 4:
		var f := float(v[i])
		if is_nan(f) or is_inf(f):
			return []
		out.append(f)
	if out[2] < 0.5 or out[3] < 0.5 or out[2] > 2000.0 or out[3] > 2000.0 or absf(out[0]) > 2000.0 or absf(out[1]) > 2000.0:
		return []
	return out

## Where the picture is drawn, in squares: bg_rect, or the whole map when there is none.
static func effective_rect(state: Dictionary) -> Rect2:
	var r := clean_rect(state.get("bg_rect", []))
	if r.is_empty():
		return Rect2(0, 0, float(state.get("w", 1)), float(state.get("h", 1)))
	return Rect2(r[0], r[1], r[2], r[3])

static func to_array(r: Rect2) -> Array:
	return [r.position.x, r.position.y, r.size.x, r.size.y]

## The grid overlay's look, checked: {"show", "color" (#rrggbb), "alpha"}; {} = the default look.
static func clean_style(v) -> Dictionary:
	if not v is Dictionary or v.is_empty():
		return {}
	var col := str(v.get("color", "#ffffff"))
	if not Color.html_is_valid(col):
		col = "#ffffff"
	return {"show": bool(v.get("show", true)), "color": "#" + Color.html(col).to_html(false), "alpha": clampf(float(v.get("alpha", 0.22)), 0.0, 1.0)}

## "Crypt_30x20.jpg", "forest [22x34].png", "cave 18 x 24.webp" -> Vector2i(30, 20); ZERO when the name gives no
## size. Pixel sizes such as 1920x1080 are not mistaken for squares.
static func parse_count(file_name: String) -> Vector2i:
	var re := RegEx.new()
	re.compile("(?<![0-9])([0-9]{1,3})\\s*[xX×]\\s*([0-9]{1,3})(?![0-9])")
	var found := Vector2i.ZERO
	for m in re.search_all(file_name.get_file().get_basename()):
		var n := int(m.get_string(1))
		var k := int(m.get_string(2))
		if n >= 1 and k >= 1 and n <= 500 and k <= 500:
			found = Vector2i(n, k)
	return found

## Method 1: "this image is n by m squares".
static func rect_from_count(n: int, m: int) -> Array:
	return [0.0, 0.0, float(maxi(1, n)), float(maxi(1, m))]

## The rect for a picture of img_size pixels whose printed squares are sq_px pixels, with a grid line at image
## pixel `origin` (any line: the one nearest the top-left is put on the map's first line, cell 0).
static func rect_from_grid(img_size: Vector2, sq_px: Vector2, origin: Vector2) -> Array:
	var ox := fposmod(origin.x, sq_px.x)
	var oy := fposmod(origin.y, sq_px.y)
	# A line a hair inside the left edge belongs to the edge (no sliver of a square off the map).
	if sq_px.x - ox < 0.02 * sq_px.x: ox -= sq_px.x
	if sq_px.y - oy < 0.02 * sq_px.y: oy -= sq_px.y
	return [-ox / sq_px.x, -oy / sq_px.y, img_size.x / sq_px.x, img_size.y / sq_px.y]

## Method 2: the DM boxed a block of `sq` printed squares; box is in image pixels.
static func rect_from_box(img_size: Vector2, box: Rect2, sq: Vector2i) -> Array:
	var spx := Vector2(box.size.x / maxf(1, sq.x), box.size.y / maxf(1, sq.y))
	return rect_from_grid(img_size, spx, box.position)

## Method 3's numeric fields: one square in image pixels, and where the map's first grid line falls in the image.
static func square_px(img_size: Vector2, rect: Array) -> Vector2:
	return Vector2(img_size.x / float(rect[2]), img_size.y / float(rect[3]))

static func offset_px(img_size: Vector2, rect: Array) -> Vector2:
	var s := square_px(img_size, rect)
	return Vector2(-float(rect[0]) * s.x, -float(rect[1]) * s.y)

static func rect_from_fields(img_size: Vector2, sq_px: Vector2, off_px: Vector2) -> Array:
	sq_px = sq_px.max(Vector2(1, 1))
	return [-off_px.x / sq_px.x, -off_px.y / sq_px.y, img_size.x / sq_px.x, img_size.y / sq_px.y]

## Scale the picture by f about a point (in squares) that stays put.
static func scale_about(rect: Array, f: Vector2, pivot: Vector2) -> Array:
	return [pivot.x + (float(rect[0]) - pivot.x) * f.x, pivot.y + (float(rect[1]) - pivot.y) * f.y, float(rect[2]) * f.x, float(rect[3]) * f.y]

## "Crop map to image": the whole squares the picture covers. {"w", "h", "rect"} with the rect moved so the first
## whole square is the map's first; w and h within the map limits.
static func crop(rect: Array) -> Dictionary:
	var eps := 0.02
	var fx := ceili(float(rect[0]) - eps)
	var fy := ceili(float(rect[1]) - eps)
	var lx := floori(float(rect[0]) + float(rect[2]) + eps)
	var ly := floori(float(rect[1]) + float(rect[3]) + eps)
	return {"w": clampi(lx - fx, MIN_MAP, MAX_MAP_W), "h": clampi(ly - fy, MIN_MAP, MAX_MAP_H),
		"rect": [float(rect[0]) - fx, float(rect[1]) - fy, float(rect[2]), float(rect[3])]}

## How much to shrink an img_size picture for storing, given where it sits: about PPSQ_MAX pixels per square at
## most, never enlarged, and no side over the texture limit. 1.0 = keep it as it is.
static func store_scale(img_size: Vector2, rect: Array, max_tex := TEX_CAP) -> float:
	var f := 1.0
	if not rect.is_empty():
		var ppsq := minf(img_size.x / float(rect[2]), img_size.y / float(rect[3]))
		if ppsq > PPSQ_MAX:
			f = PPSQ_MAX / ppsq
	else:
		f = minf(1.0, float(UNALIGNED_CAP) / maxf(img_size.x, img_size.y))
	return minf(f, float(mini(max_tex, TEX_CAP)) / maxf(1.0, maxf(img_size.x, img_size.y)))

## The biggest texture this machine can draw (the Compatibility renderer can't be asked, so it's TEX_CAP there,
## 4096 on phones).
static func max_texture_size() -> int:
	var rd := RenderingServer.get_rendering_device()
	if rd != null:
		return mini(TEX_CAP, int(rd.limit_get(RenderingDevice.LIMIT_MAX_TEXTURE_SIZE_2D)))
	return 4096 if OS.has_feature("mobile") else TEX_CAP

# ---------------------------------------------------------------- finding the printed grid

## The picture as grey bytes (one per pixel), shrunk if huge so this stays quick. {"l", "w", "h", "f"}: f is
## the shrink factor (positions found are divided by it).
static func luma(img: Image, max_side := 3000) -> Dictionary:
	var g := img.duplicate() as Image
	if g.is_compressed():
		g.decompress()
	var f := 1.0
	var big := maxi(g.get_width(), g.get_height())
	if big > max_side:
		f = float(max_side) / big
		g.resize(maxi(1, roundi(g.get_width() * f)), maxi(1, roundi(g.get_height() * f)), Image.INTERPOLATE_BILINEAR)
	g.convert(Image.FORMAT_L8)
	return {"l": g.get_data(), "w": g.get_width(), "h": g.get_height(), "f": f}

## Average brightness of each column (vertical=true) or row, over every few rows/columns.
static func profile(lu: Dictionary, vertical: bool) -> PackedFloat32Array:
	var w: int = lu.w
	var h: int = lu.h
	var data: PackedByteArray = lu.l
	var n := w if vertical else h
	var across := h if vertical else w
	var step := maxi(1, across / 400)
	var out := PackedFloat32Array()
	out.resize(n)
	var cnt := 0
	for j in range(0, across, step):
		cnt += 1
		if vertical:
			var base := j * w
			for i in w:
				out[i] += data[base + i]
		else:
			var s := 0
			var base2 := j
			for i in h:
				s = data[i * w + base2]
				out[i] += s
	for i in n:
		out[i] /= cnt
	return out

## How much each column/row stands out from its neighbourhood: printed grid lines are columns that are darker
## (or lighter) than the picture around them all the way down.
static func contrast(p: PackedFloat32Array, radius := 6) -> PackedFloat32Array:
	var n := p.size()
	var pre := PackedFloat64Array()
	pre.resize(n + 1)
	for i in n:
		pre[i + 1] = pre[i] + p[i]
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var a := maxi(0, i - radius)
		var b := mini(n, i + radius + 1)
		var avg := (pre[b] - pre[a] - p[i]) / maxf(1, b - a - 1)
		out[i] = absf(p[i] - avg)
	return out

static func _median(a: PackedFloat32Array) -> float:
	if a.is_empty():
		return 0.0
	var s := a.duplicate()
	s.sort()
	return s[s.size() / 2]

## The grid line nearest `at` (within `rad` pixels) in contrast profile d, as a position between pixels (a line
## drawn on pixels 34 and 35 is the boundary 35.0), or -1 when nothing there stands out over `thr`.
static func _line_near(d: PackedFloat32Array, at: float, rad: float, thr: float) -> float:
	var a := maxi(0, floori(at - rad))
	var b := mini(d.size() - 1, ceili(at + rad))
	var best := -1
	for i in range(a, b + 1):
		if best < 0 or d[i] > d[best]:
			best = i
	if best < 0 or d[best] <= thr:
		return -1.0
	# The whole line (it may be a few pixels wide): neighbours at least half as strong.
	var lo := best
	var hi := best
	while lo - 1 >= a and d[lo - 1] >= d[best] * 0.5:
		lo -= 1
	while hi + 1 <= b and d[hi + 1] >= d[best] * 0.5:
		hi += 1
	var sw := 0.0
	var sx := 0.0
	for i in range(lo, hi + 1):
		sw += d[i]
		sx += d[i] * (i + 0.5)
	return sx / sw

## Refine one axis: start from square size p and a line at o (pixels) that are roughly right near lines k_lo..k_hi,
## then fit every printed line across the picture. Returns Vector2(p, o) refined, or the input when too few
## lines were found.
static func refine_axis(d: PackedFloat32Array, p: float, o: float, k_lo: int, k_hi: int) -> Vector2:
	var n := d.size()
	var thr := maxf(0.6, _median(d) * 3.0)
	var lo := k_lo
	var hi := k_hi
	var k_min := floori(-o / p) - 1
	var k_max := ceili((n - o) / p) + 1
	for _round in 10:
		var ks: Array = []
		var xs: Array = []
		for k in range(maxi(lo, k_min), mini(hi, k_max) + 1):
			var at := o + p * k
			if at < 1 or at > n - 1:
				continue
			var x := _line_near(d, at, clampf(p * 0.22, 2.0, 12.0), thr)
			if x >= 0:
				ks.append(k)
				xs.append(x)
		if ks.size() >= 2:
			# Least squares: x = o + p k.
			var m := float(ks.size())
			var sk := 0.0
			var sx := 0.0
			var skk := 0.0
			var skx := 0.0
			for i in ks.size():
				sk += ks[i]
				sx += xs[i]
				skk += ks[i] * ks[i]
				skx += ks[i] * xs[i]
			var den := m * skk - sk * sk
			if absf(den) > 1e-9:
				var np := (m * skx - sk * sx) / den
				if np > 2.0:
					p = np
					o = (sx - p * sk) / m
		if lo <= k_min and hi >= k_max:
			break
		var span := hi - lo + 1
		lo -= span
		hi += span
	return Vector2(p, o)

## Method 2, refined: the DM's box over sq printed squares (image pixels) is only roughly drawn; the printed lines
## across the whole picture pin it down. Returns the rect (squares), or the plain box maths when the picture
## shows no grid lines to find.
static func calibrate(img: Image, box: Rect2, sq: Vector2i) -> Array:
	var size := Vector2(img.get_width(), img.get_height())
	var lu := luma(img)
	var f: float = lu.f
	var px := box.size.x / maxf(1, sq.x) * f
	var py := box.size.y / maxf(1, sq.y) * f
	var rx := refine_axis(contrast(profile(lu, true), maxi(3, roundi(px * 0.25))), px, box.position.x * f, 0, sq.x)
	var ry := refine_axis(contrast(profile(lu, false), maxi(3, roundi(py * 0.25))), py, box.position.y * f, 0, sq.y)
	return rect_from_grid(size, Vector2(rx.x, ry.x) / f, Vector2(rx.y, ry.y) / f)

## The repeating distance in a contrast profile (pixels), or 0 when there's no clear grid. Looks for the shortest
## spacing at which the lines line up with themselves (autocorrelation), between lo and hi pixels.
static func period(d: PackedFloat32Array, lo := 12, hi := 400) -> float:
	var n := d.size()
	hi = mini(hi, n / 3)
	if hi <= lo:
		return 0.0
	var mean := 0.0
	for v in d:
		mean += v
	mean /= maxf(1, n)
	var z := PackedFloat32Array()
	z.resize(n)
	for i in n:
		z[i] = d[i] - mean
	var ac := PackedFloat32Array()
	ac.resize(hi + 2)
	for lag in range(lo - 1, hi + 2):
		var s := 0.0
		for i in range(0, n - lag):
			s += z[i] * z[i + lag]
		ac[lag] = s / (n - lag)
	var top := 0.0
	for lag in range(lo, hi + 1):
		top = maxf(top, ac[lag])
	if top <= 0.0:
		return 0.0
	for lag in range(lo, hi + 1):
		if ac[lag] >= top * 0.6 and ac[lag] >= ac[lag - 1] and ac[lag] >= ac[lag + 1]:
			# Sub-pixel peak (parabola through the three samples).
			var a := ac[lag - 1]
			var b := ac[lag]
			var c := ac[lag + 1]
			var den := a - 2.0 * b + c
			return lag + (0.5 * (a - c) / den if absf(den) > 1e-9 else 0.0)
	return 0.0

## "Find the printed grid": no help from the DM. {"ok", "rect", "sq_px"}; ok is false for a gridless picture.
static func detect(img: Image) -> Dictionary:
	var size := Vector2(img.get_width(), img.get_height())
	var lu := luma(img, 2400)
	var f: float = lu.f
	var out := {"ok": false}
	var res: Array = []
	for vertical in [true, false]:
		var dpre := contrast(profile(lu, vertical), 4)
		var p := period(dpre)
		if p <= 0.0:
			return out
		var d := contrast(profile(lu, vertical), maxi(3, roundi(p * 0.25)))
		# The strongest line near the middle anchors the fit.
		var n := d.size()
		var mid := n / 2
		var best := mid
		for i in range(maxi(0, mid - ceili(p)), mini(n, mid + ceili(p))):
			if d[i] > d[best]:
				best = i
		var r := refine_axis(d, p, best + 0.5, -1, 1)
		res.append(r)
	# Squares: the two axes should agree; a picture with a strong pattern one way only isn't a grid.
	if absf(res[0].x - res[1].x) > 0.08 * maxf(res[0].x, res[1].x):
		return out
	return {"ok": true, "sq_px": Vector2(res[0].x, res[1].x) / f,
		"rect": rect_from_grid(size, Vector2(res[0].x, res[1].x) / f, Vector2(res[0].y, res[1].y) / f)}
