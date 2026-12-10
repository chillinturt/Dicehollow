class_name PlanetView
extends RefCounted
## World Painter II (armory chat 19): a fast low-resolution picture of a world, drawn straight from its seed and spec.
##
## A render samples one world point per pixel (the middle of the pixel's square of ground) and keeps five bytes per
## pixel: the kind of land (CLASSES), height, temperature, moisture and danger. So switching between the biome
## picture and the height / temperature / moisture / danger overlays never samples the world again, and the land
## shares the dials show ("Water 62%, desert 9%") come from the same samples.
## Rows are sampled on WorkerThreadPool threads while the calling thread waits (Job.step works through a batch of
## rows at a time, so a screen stays responsive between batches). The pixel path only reads the world's noise
## fields and the spec's worked-out numbers, which are made on the calling thread first (_warm), so nothing is
## written while the threads run. Towns, roads, rivers and region names (features) are worked out on the calling
## thread, only when zoomed in far enough for them to matter (the Land zoom, FEATURE_SPP).
## Everything is in world cells (5 ft squares). A finite world's whole extent is WorldSpec.bounds.

const CLASSES := [
	["deep", "deep sea", Color("#173a63")],
	["sea", "sea", Color("#2c6596")],
	["beach", "beach", Color("#d8c78f")],
	["forest", "forest", Color("#3f6f36")],
	["badlands", "desert and badlands", Color("#b08550")],
	["swamp", "swamp", Color("#4f6038")],
	["tundra", "tundra", Color("#d9e3e6")],
	["taiga", "snowy pine woods", Color("#6d8f7c")],
	["frozen_marsh", "frozen marsh", Color("#9db5b7")],
	["mountain", "mountains", Color("#857b6e")],
	["tarns", "mountain tarns", Color("#6e7f88")],
	["graveyard", "barrow-land", Color("#5f5767")],
	["cave", "caves", Color("#4c403a")],
	["ice", "polar ice", Color("#f2f6f8")],
	["rim", "the world's edge", Color("#0b0910")],
	# Armory chat 22: the lands of the realms below (Realms.BIOMES).
	["tunnels", "winding tunnels", Color("#4a4250")],
	["fungus", "fungus forest", Color("#6b4f8f")],
	["dark_lake", "dark lake", Color("#1e2c4a")],
	["crystal", "crystal caves", Color("#5fa0b8")],
	["lava", "lava chasm", Color("#c4502a")],
]
const LAYERS := [["biome", "Lands"], ["height", "Height"], ["temp", "Temperature"], ["moist", "Moisture"], ["danger", "Danger"]]
## Squares per pixel at or below which towns, roads, rivers and region names are drawn (the Land zoom: a chunk
## is a pixel or more).
const FEATURE_SPP := 20.0
## The most regions a features pass looks over (beyond this it would take too long: zoom in).
const FEATURE_REGIONS := 3600

static var _cls_of := {}

static func class_id(name: String) -> int:
	if _cls_of.is_empty():
		for i in CLASSES.size():
			_cls_of[CLASSES[i][0]] = i
	return int(_cls_of.get(name, 12))   # (the realms below: their caves)

## The part of the world a planet view shows whole: a finite world's or patch's bounds (a patch with a margin of
## the endless world round it), else a square about where the party sets out.
static func world_area(st: Dictionary) -> Rect2:
	var b := WorldSpec.bounds(st)
	if b.size != Vector2i.ZERO:
		if WorldSpec.finite(st):
			return Rect2(b)
		return Rect2(b).grow(maxf(b.size.x, b.size.y) * 0.15)
	var half := 40.0 * WorldSpec.REGION_SQ
	return Rect2(Vector2(WorldSpec.ANCHOR) - Vector2.ONE * half, Vector2.ONE * half * 2.0)

## A render's size for `area` that fits within `max_px` pixels on its longer side.
static func fit_size(area: Rect2, max_px: int) -> Vector2i:
	var s := float(max_px) / maxf(area.size.x, area.size.y)
	return Vector2i(maxi(1, roundi(area.size.x * s)), maxi(1, roundi(area.size.y * s)))

# ================================================================ sampling one point

## Squares per pixel above which the sea is read from the world's great lands alone (COARSE): the local sea
## noise makes coves and islets a few hundred squares across, and one sample per pixel of them is only speckle.
const COARSE_SPP := 400.0

## The five bytes of world point p: [class, height, temperature, moisture, danger]. `coarse`: a pixel covers far
## more ground than the local noise (COARSE_SPP), so in a world with great lands (a finite world, WorldSpec macro)
## sea or land comes from the continent field, and the land's look from a point sample.
static func sample(st: Dictionary, p: Vector2, coarse := false) -> PackedByteArray:
	var out := PackedByteArray([0, 0, 0, 0, 0])
	if WorldSpec.finite(st) and WorldSpec._rim(WorldSpec.k(st), Vector2i(p.floor())):
		out[0] = 14
		return out
	if Adventure._below(st):
		# Armory chat 22: a realm below: its own lands and danger band (no sea, height or weather down there).
		out[0] = class_id(Realms.biome_at(st, p))
		out[1] = 128
		out[2] = 128
		out[3] = 128
		out[4] = Realms.danger(st, p)
		return out
	var hv: float = Adventure.height_value(st, p)
	out[1] = _byte(hv)
	out[2] = _byte(WorldSpec.temperature(st, p))
	out[3] = _byte(WorldSpec.moisture(st, p))
	var sea: float = Adventure.sea_value(st, p)
	if coarse and bool(WorldSpec.k(st).get("macro", false)) and WorldSpec.weight(st, p) >= 1.0:
		sea = WorldSpec.sea(st, p, 0.0) + 0.8 * clampf((260.0 - p.distance_to(Adventure._home(st))) / 120.0, 0.0, 1.0)
		if sea >= Adventure.SEA_LEVEL and sea < Adventure.BEACH_TOP:
			sea = Adventure.BEACH_TOP   # (a coast is smaller than a pixel)
	var dg: int = clampi(Adventure.ring_danger(st, p) + LandPaint.danger(st, p), 1, Adventure.MAX_DANGER)
	if sea < Adventure.SEA_LEVEL or WorldSpec.in_seam(st, p):
		out[0] = 0 if sea < Adventure.SEA_LEVEL - 0.18 else 1
		out[4] = dg
		return out
	if WorldSpec.on(st) and float(WorldSpec.climate(st, p)[4]) >= 0.5:
		out[0] = 13
		out[4] = dg
		return out
	if sea < Adventure.BEACH_TOP:
		out[0] = 2
		out[4] = dg
		return out
	var b: String = Adventure.biome_at(st, p)
	out[0] = class_id(b)
	out[4] = mini(dg + (1 if b in Adventure.ROUGH_BIOMES else 0), Adventure.MAX_DANGER)
	return out

static func _byte(v: float) -> int:
	return clampi(roundi((v + 1.0) * 127.5), 0, 255)

## Fill every cache the pixel path reads, on this thread, before any worker thread samples (see the class notes).
static func _warm(st: Dictionary) -> void:
	Adventure._seed(st)
	WorldSpec.k(st)
	var p := Vector2(WorldSpec.ANCHOR) + Vector2(1234.5, 567.5)
	sample(st, p)
	Adventure._land(Adventure._lseed(st))
	var g: float = WorldSpec.gain(st)
	if g >= 0.0:
		Adventure._land(Adventure._lseed(st), g)
	Adventure._noises(Adventure._lseed(st))

# ================================================================ a render in steps

## A picture of `area` (world cells) at w × h pixels, sampled a batch of rows at a time.
class Job:
	extends RefCounted
	var st: Dictionary
	var area: Rect2
	var w: int
	var h: int
	var data := PackedByteArray()   # 5 bytes per pixel, rows top to bottom
	var disp := PackedByteArray()   # the look (finish_look): the land each pixel shows, smoothed when zoomed far out
	var hgt := PackedByteArray()    # ...and its height, smoothed alike
	var next_row := 0
	var batch := 4
	var started := 0
	var ms := 0                     # time spent sampling so far
	var _rows := {}
	var _mx := Mutex.new()

	func _init(stream: Dictionary, a: Rect2, pw: int, ph: int) -> void:
		st = stream
		area = a
		w = maxi(1, pw)
		h = maxi(1, ph)
		data.resize(w * h * 5)
		started = Time.get_ticks_msec()

	func done() -> bool:
		return next_row >= h

	## Sample rows for about `budget_ms` (at least one batch); true when the picture is finished.
	func step(budget_ms := 30) -> bool:
		if done():
			return true
		PlanetView._warm(st)
		var t0 := Time.get_ticks_msec()
		while not done():
			var n := mini(batch, h - next_row)
			var y0 := next_row
			_rows.clear()
			var tb := Time.get_ticks_msec()
			var gid := WorkerThreadPool.add_group_task(func(i): _row(y0 + i), n, -1, true, "planet view")
			WorkerThreadPool.wait_for_group_task_completion(gid)
			for i in n:
				var r: PackedByteArray = _rows.get(y0 + i, PackedByteArray())
				if r.size() == w * 5:
					for j in w * 5:
						data[(y0 + i) * w * 5 + j] = r[j]
			next_row += n
			# Grow or shrink the batch toward about a third of the budget per batch.
			var took := maxi(1, Time.get_ticks_msec() - tb)
			batch = clampi(int(float(batch) * clampf(float(budget_ms) / 3.0 / float(took), 0.5, 2.0)), 1, 256)
			if Time.get_ticks_msec() - t0 >= budget_ms:
				break
		ms += Time.get_ticks_msec() - t0
		return done()

	func _row(y: int) -> void:
		var r := PackedByteArray()
		r.resize(w * 5)
		var sx := area.size.x / float(w)
		var sy := area.size.y / float(h)
		var py := area.position.y + (float(y) + 0.5) * sy
		var coarse := maxf(sx, sy) > PlanetView.COARSE_SPP
		for x in w:
			var s := PlanetView.sample(st, Vector2(area.position.x + (float(x) + 0.5) * sx, py), coarse)
			var o := x * 5
			r[o] = s[0]
			r[o + 1] = s[1]
			r[o + 2] = s[2]
			r[o + 3] = s[3]
			r[o + 4] = s[4]
		_mx.lock()
		_rows[y] = r
		_mx.unlock()

	## The whole picture at once (blocking).
	func finish() -> Job:
		while not step(1000):
			pass
		return self

## Render `area` of stream `st` at w × h pixels in one go (blocking; a screen should step a Job instead).
static func render(st: Dictionary, area: Rect2, w: int, h: int) -> Job:
	return Job.new(st, area, w, h).finish()

# ================================================================ pictures and shares

## The picture of a render in layer `layer` (LAYERS): RGBA8, rows not yet sampled left clear.
static func image(job: Job, layer := "biome") -> Image:
	var w := job.w
	var h := job.h
	var rgba := PackedByteArray()
	rgba.resize(w * h * 4)
	var pal := PackedColorArray()
	for c in CLASSES:
		pal.append(c[2])
	var rows := mini(job.next_row, h)
	var look := job.disp.size() == w * h
	for i in rows * w:
		var o := i * 5
		var cls: int = job.disp[i] if look else job.data[o]
		var col: Color = pal[mini(cls, pal.size() - 1)]
		if layer != "biome" and cls != 14:
			var water := cls <= 1
			match layer:
				"height":
					var v := float(job.hgt[i] if look and job.hgt.size() == w * h else job.data[o + 1]) / 255.0
					col = Color(0.12, 0.25, 0.45).lerp(Color(0.2, 0.32, 0.55), v) if water else Color.from_hsv(lerpf(0.30, 0.02, clampf((v - 0.35) / 0.55, 0.0, 1.0)), 0.45, lerpf(0.45, 1.0, v))
				"temp":
					var v2 := clampf((float(job.data[o + 2]) / 255.0 - 0.25) / 0.5, 0.0, 1.0)
					col = Color("#3b6fd9").lerp(Color("#f3f0e0"), v2 * 2.0) if v2 < 0.5 else Color("#f3f0e0").lerp(Color("#d9482b"), v2 * 2.0 - 1.0)
					if water:
						col = col.darkened(0.45)
				"moist":
					var v3 := clampf((float(job.data[o + 3]) / 255.0 - 0.3) / 0.4, 0.0, 1.0)
					col = Color("#c9a35a").lerp(Color("#2f8f6e"), v3)
					if water:
						col = col.darkened(0.45)
				"danger":
					var d := int(job.data[o + 4])
					col = col.darkened(0.35).lerp(WorldMapPanel.danger_color(d, 1.0), 0.0 if water else 0.6)
		rgba[i * 4] = col.r8
		rgba[i * 4 + 1] = col.g8
		rgba[i * 4 + 2] = col.b8
		rgba[i * 4 + 3] = 255
	return Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, rgba)

# ================================================================ the look (what the painter's map shader is given)

## Squares per texel above which one sample per pixel lands on a random patch of land (the local temperature and
## moisture change every few dozen squares), so the picture shows the land that holds most of each pixel's
## neighbourhood instead of speckle. Coasts are never moved: water, beaches and the world's edge stay as sampled.
const SMOOTH_SPP := 12.0
## The texture the map shader gives each class (CLASSES order): 0 none, 1 water, 2 sand, 3 trees, 4 dunes,
## 5 marsh, 6 snow, 7 barrow, 8 rock, 9 lava.
const KIND := [1, 1, 2, 3, 4, 5, 6, 3, 5, 8, 8, 7, 8, 6, 0, 8, 3, 1, 8, 9]
## Classes the smoothing leaves alone (water, beach, rim, dark lakes).
const FIXED := [1, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 1, 0, 0]
## Classes the coast tidying leaves alone (the world's edge, polar ice).
const TIDY_FIXED := [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 0, 0, 0, 0, 0]
const WATER_H := 110   # the height the shader is given for water (sea level, near enough)

static func is_water(cls: int) -> bool:
	return cls <= 1 or cls == 17

## Work out what the map shows of a finished render (Job.disp, Job.hgt). When a texel covers more ground than the
## land's patches (SMOOTH_SPP), the picture is simplified: on the surface (and in the Feywild) the land comes from
## the temperature, moisture and height smoothed over a few texels (_general), so whole regions of desert, snow,
## marsh and mountain show where they are most common; in the realms below, where each land is found is smoothed
## the same way (_general_below).
static func finish_look(job: Job) -> void:
	var w := job.w
	var h := job.h
	var n := w * h
	var cls := PackedByteArray()
	cls.resize(n)
	var hg := PackedByteArray()
	hg.resize(n)
	for i in mini(job.next_row, h) * w:
		var c: int = job.data[i * 5]
		cls[i] = c
		hg[i] = WATER_H if is_water(c) else job.data[i * 5 + 1]
	var tex_spp := maxf(job.area.size.x / float(w), job.area.size.y / float(h))
	if tex_spp > SMOOTH_SPP and job.done():
		if Adventure._below(job.st):
			cls = _general_below(job, cls)
		else:
			var pair2 := _general(job, cls)
			cls = pair2[0]
			hg = pair2[1]
			# Tidy the coasts too: islets and coves smaller than a pixel or two are speckle at this zoom.
			for _p in 2:
				var pair3 := _smooth(cls, hg, w, h, TIDY_FIXED)
				cls = pair3[0]
				hg = pair3[1]
	job.disp = cls
	job.hgt = hg

## The simplified look of a zoomed-out picture of a realm below (no climate fields down there): where each of its
## lands is found (one channel per land) is blurred like _general's fields and stretched back to its spread, and each
## pixel shows the land that stands out most there. Land the DM painted keeps its paint.
static func _general_below(job: Job, cls: PackedByteArray) -> PackedByteArray:
	var w := job.w
	var h := job.h
	var n := w * h
	var ids: Array = []
	for i in n:
		var c: int = cls[i]
		if c != 14 and not ids.has(c):
			ids.append(c)
	if ids.size() < 2:
		return cls
	var nk := ids.size()
	var groups := ceili(float(nk) / 3.0)
	var blurred: Array = []   # per group of three lands: the blurred float picture
	var shrinks := 3 if maxi(w, h) >= 500 else 2
	for g in groups:
		var fa := PackedFloat32Array()
		fa.resize(n * 3)
		for i in n:
			for c in 3:
				var k := g * 3 + c
				fa[i * 3 + c] = 1.0 if k < nk and int(cls[i]) == int(ids[k]) else 0.0
		var img := Image.create_from_data(w, h, false, Image.FORMAT_RGBF, fa.to_byte_array())
		for _k in shrinks:
			if img.get_width() >= 4 and img.get_height() >= 4:
				img.shrink_x2()
		img.resize(w, h, Image.INTERPOLATE_CUBIC)
		blurred.append(img.get_data().to_float32_array())
	# Each land's share and the spread of its blurred presence.
	var mean := PackedFloat32Array()
	mean.resize(nk)
	var sq := PackedFloat32Array()
	sq.resize(nk)
	var cnt := 0
	for i in n:
		if cls[i] == 14:
			continue
		cnt += 1
		for k in nk:
			var v: float = blurred[k / 3][i * 3 + k % 3]
			mean[k] += v
			sq[k] += v * v
	if cnt < 16:
		return cls
	var share := PackedFloat32Array()
	share.resize(nk)
	var gain := PackedFloat32Array()
	gain.resize(nk)
	for k in nk:
		mean[k] /= cnt
		var sd := sqrt(maxf(0.0, sq[k] / cnt - mean[k] * mean[k]))
		share[k] = mean[k]
		# (presence is 0 or 1: its spread is sqrt(p(1 - p)); stretch the blurred spread back to it, within reason)
		gain[k] = clampf(sqrt(share[k] * (1.0 - share[k])) / maxf(sd, 0.0001), 1.0, 6.0)
	var painted := not LandPaint._ld(job.st).is_empty()
	var sx := job.area.size.x / float(w)
	var sy := job.area.size.y / float(h)
	var out := cls.duplicate()
	for i in n:
		if cls[i] == 14:
			continue
		if painted:
			var pb: String = LandPaint.biome(job.st, Vector2(job.area.position.x + (float(i % w) + 0.5) * sx, job.area.position.y + (float(i / w) + 0.5) * sy))
			if pb != "":
				out[i] = class_id(pb)
				continue
		var best := 0
		var bs := -1e9
		for k in nk:
			var v: float = share[k] + (blurred[k / 3][i * 3 + k % 3] - mean[k]) * gain[k]
			if v > bs:
				bs = v
				best = k
		out[i] = int(ids[best])
	return out

## Classes _general leaves as sampled: water, beaches, the world's edge, polar ice.
const KEEP := [1, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 0, 0, 1, 0, 0]

## The simplified look of a zoomed-out surface picture: temperature, moisture and height are blurred (shrunk and
## grown back, in the engine), then stretched back to the spread the samples had, so each land keeps about its
## share; the land is then read from them with the generator's own thresholds (Adventure.biome_at, without the
## cave and barrow fields). Land the DM painted keeps its paint. Returns [classes, heights].
static func _general(job: Job, cls: PackedByteArray) -> Array:
	var w := job.w
	var h := job.h
	var n := w * h
	var f := PackedFloat32Array()
	f.resize(n * 3)
	for i in n:
		f[i * 3] = float(job.data[i * 5 + 2]) / 127.5 - 1.0
		f[i * 3 + 1] = float(job.data[i * 5 + 3]) / 127.5 - 1.0
		f[i * 3 + 2] = float(job.data[i * 5 + 1]) / 127.5 - 1.0
	var img := Image.create_from_data(w, h, false, Image.FORMAT_RGBF, f.to_byte_array())
	var shrinks := 3 if maxi(w, h) >= 500 else 2
	for _k in shrinks:
		if img.get_width() >= 4 and img.get_height() >= 4:
			img.shrink_x2()
	img.resize(w, h, Image.INTERPOLATE_CUBIC)
	var b := img.get_data().to_float32_array()
	# The spread of each field over the land, sampled and blurred.
	var keep := PackedByteArray(KEEP)
	var sums := PackedFloat64Array()
	sums.resize(12)   # per field: raw sum, raw sum of squares, blurred sum, blurred sum of squares
	var cnt := 0
	for i in n:
		if keep[cls[i]] == 1:
			continue
		cnt += 1
		for c in 3:
			var r: float = f[i * 3 + c]
			var v: float = b[i * 3 + c]
			sums[c * 4] += r
			sums[c * 4 + 1] += r * r
			sums[c * 4 + 2] += v
			sums[c * 4 + 3] += v * v
	var oc := cls.duplicate()
	var oh := PackedByteArray()
	oh.resize(n)
	for i in n:
		oh[i] = WATER_H if is_water(cls[i]) else job.data[i * 5 + 1]
	if cnt < 16:
		return [oc, oh]
	var mr := PackedFloat32Array([0, 0, 0])
	var mb := PackedFloat32Array([0, 0, 0])
	var gain := PackedFloat32Array([1, 1, 1])
	for c in 3:
		mr[c] = sums[c * 4] / cnt
		mb[c] = sums[c * 4 + 2] / cnt
		var sr := sqrt(maxf(0.0, sums[c * 4 + 1] / cnt - mr[c] * mr[c]))
		var sb := sqrt(maxf(0.0, sums[c * 4 + 3] / cnt - mb[c] * mb[c]))
		gain[c] = clampf(sr / maxf(sb, 0.0001), 1.0, 2.5 if c == 2 else 6.0)   # (height less: stretched, it winds in worms)
	var painted := not LandPaint._pd(job.st).is_empty() or not LandPaint._ld(job.st).is_empty()
	var sx := job.area.size.x / float(w)
	var sy := job.area.size.y / float(h)
	var biome_id := {"mountain": 9, "tarns": 10, "tundra": 6, "frozen_marsh": 8, "taiga": 7, "badlands": 4, "swamp": 5, "forest": 3}
	for k in biome_id:
		biome_id[k] = class_id(k)
	var rows := {}
	var mx := Mutex.new()
	var st := job.st
	var area := job.area
	var fn := func(y: int) -> void:
		var rc := PackedByteArray()
		rc.resize(w)
		var rh := PackedByteArray()
		rh.resize(w)
		for x in w:
			var i := y * w + x
			rc[x] = cls[i]
			rh[x] = oh[i]
			if keep[cls[i]] == 1:
				continue
			var t: float = mr[0] + (b[i * 3] - mb[0]) * gain[0]
			var m: float = mr[1] + (b[i * 3 + 1] - mb[1]) * gain[1]
			var hv: float = mr[2] + (b[i * 3 + 2] - mb[2]) * gain[2]
			rh[x] = _byte(hv)
			if painted:
				var pb: String = LandPaint.biome(st, Vector2(area.position.x + (float(x) + 0.5) * sx, area.position.y + (float(y) + 0.5) * sy))
				if pb != "":
					rc[x] = class_id(pb)
					continue
			var bn := "forest"
			if hv > Adventure.MOUNT_H:
				bn = "tarns" if m > Adventure.MOIST_WET else "mountain"
			elif t < Adventure.COLD:
				bn = "tundra" if m < Adventure.MOIST_DRY + 0.05 else ("frozen_marsh" if m > Adventure.MOIST_WET else "taiga")
			elif m < Adventure.MOIST_DRY:
				bn = "badlands"
			elif m > Adventure.MOIST_WET:
				bn = "swamp" if t > Adventure.COLD + Adventure.SWAMP_WARM + 0.04 else "forest"
			rc[x] = biome_id[bn]
		mx.lock()
		rows[y] = [rc, rh]
		mx.unlock()
	var gid := WorkerThreadPool.add_group_task(fn, h, -1, true, "planet look")
	WorkerThreadPool.wait_for_group_task_completion(gid)
	for y in h:
		var r: Array = rows.get(y, [])
		if r.size() == 2:
			for x in w:
				oc[y * w + x] = r[0][x]
				oh[y * w + x] = r[1][x]
	return [oc, oh]

static func _smooth(cls: PackedByteArray, hg: PackedByteArray, w: int, h: int, fixed_ids: Array) -> Array:
	var rows := {}
	var mx := Mutex.new()
	var nc := CLASSES.size()
	var fixed := PackedByteArray(fixed_ids)
	var fn := func(y: int) -> void:
		var rc := PackedByteArray()
		rc.resize(w)
		var rh := PackedByteArray()
		rh.resize(w)
		var counts := PackedInt32Array()
		counts.resize(nc)
		for x in w:
			var i := y * w + x
			var c: int = cls[i]
			rc[x] = c
			rh[x] = hg[i]
			if fixed[c] == 1:
				continue
			var hs := 0
			var hn := 0
			var y0 := maxi(0, y - 1)
			var y1 := mini(h - 1, y + 1)
			var x0 := maxi(0, x - 1)
			var x1 := mini(w - 1, x + 1)
			for yy in range(y0, y1 + 1):
				for xx in range(x0, x1 + 1):
					var j := yy * w + xx
					var v: int = cls[j]
					if fixed[v] == 0:
						counts[v] += 1
						hs += hg[j]
						hn += 1
			var best := c
			var bc := counts[c]
			for yy in range(y0, y1 + 1):
				for xx in range(x0, x1 + 1):
					var v: int = cls[yy * w + xx]
					if counts[v] > bc:
						bc = counts[v]
						best = v
			for yy in range(y0, y1 + 1):
				for xx in range(x0, x1 + 1):
					counts[cls[yy * w + xx]] = 0
			rc[x] = best
			if hn > 0:
				rh[x] = roundi(float(hs) / float(hn))
		mx.lock()
		rows[y] = [rc, rh]
		mx.unlock()
	var gid := WorkerThreadPool.add_group_task(fn, h, -1, true, "planet look")
	WorkerThreadPool.wait_for_group_task_completion(gid)
	var oc := PackedByteArray()
	oc.resize(w * h)
	var oh := PackedByteArray()
	oh.resize(w * h)
	for y in h:
		var r: Array = rows.get(y, [])
		if r.size() == 2:
			for x in w:
				oc[y * w + x] = r[0][x]
				oh[y * w + x] = r[1][x]
	return [oc, oh]

## The shader's second picture of a render (RGBA8): R height, G water (255) or land (0), B the class's texture
## (KIND × 25), A 255. From the look when it is worked out, else straight from the samples.
static func aux_image(job: Job) -> Image:
	var n := job.w * job.h
	var look := job.disp.size() == n and job.hgt.size() == n
	var out := PackedByteArray()
	out.resize(n * 4)
	for i in mini(job.next_row, job.h) * job.w:
		var c: int = job.disp[i] if look else job.data[i * 5]
		var wet := is_water(c)
		out[i * 4] = job.hgt[i] if look else (WATER_H if wet else job.data[i * 5 + 1])
		out[i * 4 + 1] = 255 if wet else 0
		out[i * 4 + 2] = int(KIND[mini(c, KIND.size() - 1)]) * 25
		out[i * 4 + 3] = 255
	return Image.create_from_data(job.w, job.h, false, Image.FORMAT_RGBA8, out)

## What share of the sampled land (rim left out) each kind takes: {"water", "desert", "forest", "swamp",
## "cold", "mountain", "barrow", "cave"} (0..1), from the rows sampled so far.
static func shares(job: Job) -> Dictionary:
	var counts := PackedInt32Array()
	counts.resize(CLASSES.size())
	var n := 0
	for i in mini(job.next_row, job.h) * job.w:
		var c: int = job.data[i * 5]
		if c == 14:
			continue
		counts[c] += 1
		n += 1
	var f := func(ids: Array) -> float:
		var t := 0
		for id in ids:
			t += counts[class_id(id)]
		return float(t) / maxf(1.0, float(n))
	return {"water": f.call(["deep", "sea"]), "desert": f.call(["badlands"]), "forest": f.call(["forest"]), "swamp": f.call(["swamp"]),
		"cold": f.call(["tundra", "taiga", "frozen_marsh", "ice"]), "mountain": f.call(["mountain", "tarns"]), "barrow": f.call(["graveyard"]),
		"cave": f.call(["cave"]), "beach": f.call(["beach"]), "samples": n,
		"tunnels": f.call(["tunnels"]), "fungus": f.call(["fungus"]), "dark_lake": f.call(["dark_lake"]), "crystal": f.call(["crystal"]), "lava": f.call(["lava"])}

## "Water 62%, forest 20%, desert 9%..." (the biggest first, shares under 1% left out).
static func shares_text(sh: Dictionary) -> String:
	var names := {"water": "Water", "forest": "forest", "desert": "desert", "cold": "snow and ice", "mountain": "mountains", "swamp": "swamp",
		"barrow": "barrow-land", "cave": "caves", "tunnels": "tunnels", "fungus": "fungus forest", "dark_lake": "dark lakes", "crystal": "crystal caves",
		"lava": "lava chasms"}
	var keys: Array = names.keys().filter(func(k): return float(sh.get(k, 0.0)) >= 0.01)
	keys.sort_custom(func(a, b): return float(sh[a]) > float(sh[b]))
	var parts: Array = []
	for k in keys:
		var word: String = names[k]
		if parts.is_empty():
			word = word.substr(0, 1).to_upper() + word.substr(1)
		parts.append("%s %d%%" % [word, roundi(float(sh[k]) * 100.0)])
	return ", ".join(parts) if not parts.is_empty() else "No land sampled yet"

## The five bytes of the render at world point p, or [] outside it.
static func at(job: Job, p: Vector2) -> PackedByteArray:
	var x := floori((p.x - job.area.position.x) / job.area.size.x * job.w)
	var y := floori((p.y - job.area.position.y) / job.area.size.y * job.h)
	if x < 0 or y < 0 or x >= job.w or y >= job.h or y >= job.next_row:
		return PackedByteArray()
	return job.data.slice((y * job.w + x) * 5, (y * job.w + x) * 5 + 5)

static func class_name_of(cls: int) -> String:
	return str(CLASSES[clampi(cls, 0, CLASSES.size() - 1)][1])

# ================================================================ towns, roads, rivers and names (the Land zoom)

## Squares per pixel at or below which roads and rivers are drawn too (they take longer to work out than towns).
const NEAR_SPP := 6.0
const NEAR_REGIONS := 1700   # (roads and rivers: at most this many regions round the middle of the view)

## Towns, roads, rivers and region names, worked out a piece at a time (step) and kept for the world they belong
## to, so panning back over ground already seen costs nothing. want(area, spp) queues what a view needs: towns and
## names from the Land zoom (FEATURE_SPP), roads and rivers from NEAR_SPP. Results (world cells): towns {key:
## {"x", "y", "name", "size"}}, roads {key: PackedVector2Array}, rivers {key: PackedVector2Array}, names {key:
## {"x", "y", "name"}}.
class Features:
	extends RefCounted
	var st: Dictionary
	var towns := {}
	var roads := {}
	var rivers := {}
	var names := {}
	var gates := {}        # armory chat 22: the crossings in view {key: {"x", "y", "name", "here", "fey"}} (a layer's view)
	var _done := {}        # task key -> true
	var _queue: Array = []
	var cut := false       # the last view asked for was too big to work out

	func _init(stream: Dictionary) -> void:
		st = stream

	func busy() -> bool:
		return not _queue.is_empty()

	## Queue what view `area` needs at `spp` squares per pixel (`what` limits it); what is already known is skipped.
	func want(area: Rect2, spp: float, what := ["towns", "roads", "rivers", "names"]) -> void:
		_queue.clear()
		cut = false
		if spp > PlanetView.FEATURE_SPP:
			return
		var R := float(WorldSpec.REGION_SQ)
		var r0 := Vector2i(floori(area.position.x / R), floori(area.position.y / R))
		var r1 := Vector2i(floori(area.end.x / R), floori(area.end.y / R))
		var n := (r1.x - r0.x + 1) * (r1.y - r0.y + 1)
		if n > PlanetView.FEATURE_REGIONS:
			# Too wide a view (a big screen at the Land zoom): work out the middle of it, as much as the cap allows.
			cut = true
			var k := sqrt(float(PlanetView.FEATURE_REGIONS) / float(n))
			var c := Vector2(r0 + r1) * 0.5
			var half := Vector2(r1 - r0 + Vector2i.ONE) * k * 0.5
			r0 = Vector2i((c - half).ceil())
			r1 = Vector2i((c + half).floor())
		var mid := (Vector2(r0 + r1) * 0.5)
		var rows: Array = range(r0.y, r1.y + 1)
		rows.sort_custom(func(a, b): return absf(a - mid.y) < absf(b - mid.y))   # (from the middle of the view out)
		if "towns" in what or "roads" in what:
			for ry in rows:
				_add(["t", r0.x, r1.x, ry])
		if "gates" in what:
			for ry in rows:
				_add(["g", r0.x, r1.x, ry])
		if "names" in what and Adventure.gen(st) >= 2:
			var NC := Adventure.NAME_CELL
			for by in range(floori(float(r0.y) / NC), floori(float(r1.y) / NC) + 1):
				_add(["n", floori(float(r0.x) / NC), floori(float(r1.x) / NC), by])
		if spp <= PlanetView.NEAR_SPP:
			# Roads and rivers cost more: a tighter cap, round the middle of the view.
			var q0 := r0
			var q1 := r1
			var nq := (q1.x - q0.x + 1) * (q1.y - q0.y + 1)
			if nq > PlanetView.NEAR_REGIONS:
				cut = true
				var kq := sqrt(float(PlanetView.NEAR_REGIONS) / float(nq))
				var cq := Vector2(q0 + q1) * 0.5
				var hq := Vector2(q1 - q0 + Vector2i.ONE) * kq * 0.5
				q0 = Vector2i((cq - hq).ceil())
				q1 = Vector2i((cq + hq).floor())
			if "rivers" in what and Adventure.gen(st) >= 2 and not Adventure._below(st):
				var RC := WorldSpec.REGION_SQ / MapStream.CHUNK   # (chunks a region)
				for cy in range(floori(float(q0.y * RC) / 10.0) * 10, (q1.y + 1) * RC, 10):
					for cx in range(floori(float(q0.x * RC) / 10.0) * 10, (q1.x + 1) * RC, 10):
						_add(["v", cx, cy])
			if "roads" in what and Adventure.roads_on(st):
				_add(["r", q0, q1])

	func _add(task: Array) -> void:
		if not _done.has(str(task)):
			_queue.append(task)

	## Work for about `budget_ms`; true when nothing is left to do.
	func step(budget_ms := 15) -> bool:
		var t0 := Time.get_ticks_msec()
		while not _queue.is_empty() and Time.get_ticks_msec() - t0 < budget_ms:
			var task: Array = _queue.pop_front()
			var key := str(task)
			if _done.has(key):
				continue
			_done[key] = true
			match str(task[0]):
				"t":
					_town_row(int(task[1]), int(task[2]), int(task[3]))
				"n":
					_name_row(int(task[1]), int(task[2]), int(task[3]))
				"r":
					_done.erase(key)   # (roads are worked out town by town, below, and asked for again by each view)
					_roads_in(task[1], task[2], t0, budget_ms)
				"v":
					_rivers_at(Vector2i(int(task[1]), int(task[2])))
				"g":
					_gate_row(int(task[1]), int(task[2]), int(task[3]))
		return _queue.is_empty()

	func finish() -> Features:
		while not step(1000):
			pass
		return self

	func _town_row(rx0: int, rx1: int, ry: int) -> void:
		var C := MapStream.CHUNK
		for t in Adventure.towns_in(st, Vector2i(rx0, ry), Vector2i(rx1, ry)):
			var k := "%d,%d" % [t.x, t.y]
			if not towns.has(k):
				var c := Vector2(t * C) + Vector2.ONE * C
				towns[k] = {"x": c.x, "y": c.y, "name": Adventure.town_name(st, t), "size": Adventure.town_size(st, t), "t": t}

	## The region names of name cells bx0..bx1 in row by. The land family is read from the sea field and the chunk's
	## biome (name_at's own water survey is far slower; a coast chunk may be named for its land instead of its sea).
	func _name_row(bx0: int, bx1: int, by: int) -> void:
		var NC := Adventure.NAME_CELL
		var R := float(WorldSpec.REGION_SQ)
		for bx in range(bx0, bx1 + 1):
			var hsh := absi(hash([Adventure._seed(st), bx, by, "namept"]))
			var pt := (Vector2(bx, by) + Vector2(float(hsh % 1000) / 1000.0, float((hsh >> 10) % 1000) / 1000.0)) * NC * R
			if WorldSpec.finite(st) and WorldSpec.rim_at(st, Vector2i(pt)):
				continue
			var fam := ""
			if Adventure._below(st):
				fam = str(st.get("realm", ""))
			elif Adventure.sea_value(st, pt) < Adventure.SEA_LEVEL:
				fam = "sea"
			elif Adventure._fey(st):
				fam = "feywild"
			else:
				fam = Adventure.land_terrain(st, Adventure._chunk_of(pt))
			if not Adventure.NAME_PARTS.has(fam):
				fam = "forest"
			var nm := Adventure._name_of_key(st, [fam, Vector2i(bx, by)])
			if nm != "":
				names["%d,%d" % [bx, by]] = {"x": pt.x, "y": pt.y, "name": nm.substr(0, 1).to_upper() + nm.substr(1)}

	func _roads_in(r0: Vector2i, r1: Vector2i, t0: int, budget_ms: int) -> void:
		for k in towns:
			var t: Vector2i = towns[k].t
			var rt := Adventure._region_of(t)
			if rt.x < r0.x or rt.y < r0.y or rt.x > r1.x or rt.y > r1.y or _done.has("road " + k):
				continue
			if Time.get_ticks_msec() - t0 >= budget_ms:
				_queue.push_front(["r", r0, r1])   # (more next step)
				return
			_done["road " + k] = true
			for b in Adventure.town_links(st, t):
				var e: Dictionary = Adventure._edge(st, t, b)
				if roads.has(e.key):
					continue
				Adventure._edge_path(st, e)
				if not (e.pts as PackedVector2Array).is_empty():
					roads[e.key] = e.pts
		if not _done.has("painted roads"):
			# (Armory chat 21: the roads the DM drew, those out into the wilds too.)
			_done["painted roads"] = true
			for e in PlacePaint.edges(st, Adventure._roads_of(st)):
				Adventure._edge_path(st, e)
				if not roads.has(e.key) and not (e.pts as PackedVector2Array).is_empty():
					roads[e.key] = e.pts

	## The crossings whose squares lie in regions rx0..rx1 of row ry (both ends: those leading on from this layer and
	## back up to the one above).
	func _gate_row(rx0: int, rx1: int, ry: int) -> void:
		if not Realms.on(st):
			return
		var R := float(WorldSpec.REGION_SQ)
		for rx in range(rx0, rx1 + 1):
			for x in Realms.crossings_near(st, Vector2(rx + 0.5, ry + 0.5) * R, 0):
				var k := str(x.key) + ":" + str(x.here)
				if not gates.has(k):
					gates[k] = {"x": float(x.cell.x) + 0.5, "y": float(x.cell.y) + 0.5, "name": str(x.name), "here": str(x.here), "fey": Feywild.is_fey_key(str(x.key)),
						"key": str(x.key), "painted": str(x.get("painted", ""))}

	func _rivers_at(ck: Vector2i) -> void:
		var w: Dictionary = Adventure._trace_near(st, ck)
		for i in w.rivers.size():
			var pts: PackedVector2Array = w.rivers[i].pts
			if pts.size() >= 2:
				rivers["%d:%d,%d" % [i, roundi(pts[0].x), roundi(pts[0].y)]] = pts

## Towns, roads, rivers and region names in `area` (world cells), all at once (for tests and the 🌍 Map's shown
## parts): {"towns": [...], "roads": [PackedVector2Array], "rivers": [...], "names": [...], "cut": true when the area
## was too big (FEATURE_REGIONS)}. `what` picks which (default all).
static func features(st: Dictionary, area: Rect2, what := ["towns", "roads", "rivers", "names"]) -> Dictionary:
	var f := Features.new(st)
	f.want(area, minf(FEATURE_SPP, NEAR_SPP) if ("roads" in what or "rivers" in what) else FEATURE_SPP, what)
	f.finish()
	var inside := func(d): return area.has_point(Vector2(float(d.x), float(d.y)))
	return {"towns": f.towns.values().filter(inside), "roads": f.roads.values(), "rivers": f.rivers.values().filter(func(p): return area.grow(200.0).has_point(p[0])),
		"names": f.names.values().filter(inside), "cut": f.cut}

# ================================================================ showing players the map (armory chat 19 poll)
# Players never see the planet view, but the DM can show them parts of a world, or all of it, on their 🌍 Map, and
# maps bought in towns do the same for the land round the town (Inventory "reveal", Adventure shop maps).
# stream.reveal = {"all": bool, "rects": [[x, y, w, h]...]} in world cells (one realm's own: Realms.OWN_KEYS).
# The 🌍 Map draws each shown part as a coarse picture of its lands (reveal_view), with its towns named while the
# part is small enough (FEATURE_REGIONS). Pictures are worked out on the host and kept (_reveal_cache).

const REVEAL_MAX := 40        # rects kept (the oldest dropped)
const REVEAL_PX := 160        # a shown part's picture, on its longer side
const ALL_REGIONS := 60       # "the whole map" of the endless world: this many regions each way round the start
static var _reveal_cache := {}

## stream.reveal checked ({} when nothing is shown).
static func reveal_clean(v) -> Dictionary:
	if not v is Dictionary:
		return {}
	var rects: Array = []
	for r in v.get("rects", []):
		if r is Array and r.size() >= 4 and int(r[2]) > 0 and int(r[3]) > 0:
			rects.append([int(r[0]), int(r[1]), mini(int(r[2]), 1 << 22), mini(int(r[3]), 1 << 22)])
	var out := {}
	if not rects.is_empty():
		out.rects = rects.slice(-REVEAL_MAX)
	if bool(v.get("all", false)):
		out.all = true
	return out

## Show players rect r (world cells) of stream st's realm; false when it was already shown.
static func reveal_rect(st: Dictionary, r: Rect2i) -> bool:
	var rv := reveal_clean(st.get("reveal", {}))
	var rects: Array = rv.get("rects", [])
	for e in rects:
		if Rect2i(int(e[0]), int(e[1]), int(e[2]), int(e[3])).encloses(r):
			return false
	# A new rect swallows any it holds whole.
	rects = rects.filter(func(e): return not r.encloses(Rect2i(int(e[0]), int(e[1]), int(e[2]), int(e[3]))))
	rects.append([r.position.x, r.position.y, r.size.x, r.size.y])
	rv.rects = rects.slice(-REVEAL_MAX)
	st.reveal = rv
	return true

## Show players the whole map (on), or take back everything shown (clear).
static func reveal_all(st: Dictionary, on: bool) -> void:
	var rv := reveal_clean(st.get("reveal", {}))
	if on:
		rv.all = true
	else:
		rv = {}
	if rv.is_empty():
		st.erase("reveal")
	else:
		st.reveal = rv

## The world cells "the whole map" means: a finite world's bounds, else ALL_REGIONS regions round the start.
static func all_rect(st: Dictionary) -> Rect2i:
	var b := WorldSpec.bounds(st)
	if b.size != Vector2i.ZERO and WorldSpec.finite(st):
		return b
	var h := Vector2i(Adventure._home(st).round())
	var half := ALL_REGIONS * WorldSpec.REGION_SQ
	return Rect2i(h - Vector2i.ONE * half, Vector2i.ONE * half * 2)

## What the 🌍 Map draws for the parts shown: {"pics": [{"rect": [x, y, w, h], "w", "h", "cls": bytes}], "towns":
## [{"name", "x", "y"}], "rects": [...], "all": bool}. Pictures are coarse (REVEAL_PX) and kept between calls.
static func reveal_view(st: Dictionary) -> Dictionary:
	var rv := reveal_clean(st.get("reveal", {}))
	if rv.is_empty():
		return {}
	var out := {"pics": [], "towns": [], "rects": rv.get("rects", []), "all": bool(rv.get("all", false))}
	var parts: Array = []
	if out.all:
		parts.append(all_rect(st))
	for e in rv.get("rects", []):
		parts.append(Rect2i(int(e[0]), int(e[1]), int(e[2]), int(e[3])))
	var seen_t := {}
	for r in parts:
		var key := hash([Adventure._seed(st), st.get("spec_stamp", 0), st.get("home", null), str(st.get("realm", "")), r])
		if not _reveal_cache.has(key):
			if _reveal_cache.size() > 64:
				_reveal_cache.clear()
			var area := Rect2(r)
			var sz := fit_size(area, REVEAL_PX)
			var job := render(st, area, sz.x, sz.y)
			var cls := PackedByteArray()
			cls.resize(job.w * job.h)
			for i in job.w * job.h:
				cls[i] = job.data[i * 5]
			var towns: Array = []
			if not Adventure._below(st) and not Adventure._fey(st):
				var f := features(st, area, ["towns"])
				for t in f.get("towns", []):
					towns.append({"name": str(t.name), "x": int(t.x), "y": int(t.y)})
			_reveal_cache[key] = {"pic": {"rect": [r.position.x, r.position.y, r.size.x, r.size.y], "w": job.w, "h": job.h, "cls": cls}, "towns": towns}
		var c: Dictionary = _reveal_cache[key]
		out.pics.append(c.pic)
		for t in c.towns:
			var tk := "%d,%d" % [int(t.x), int(t.y)]
			if not seen_t.has(tk):
				seen_t[tk] = true
				out.towns.append(t)
	return out

## A picture from a reveal_view pic's class bytes (CLASSES colours; the world's edge left clear).
static func class_image(cls: PackedByteArray, w: int, h: int) -> Image:
	var rgba := PackedByteArray()
	rgba.resize(w * h * 4)
	for i in mini(cls.size(), w * h):
		var c: int = cls[i]
		if c >= CLASSES.size() or c == 14:
			continue
		var col: Color = CLASSES[c][2]
		rgba[i * 4] = col.r8
		rgba[i * 4 + 1] = col.g8
		rgba[i * 4 + 2] = col.b8
		rgba[i * 4 + 3] = 255
	return Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, rgba)

## Read a bought map (Inventory entry e with "reveal", bought where "map_at" says): its land is shown on the 🌍 Map.
## Returns the rect shown (world cells), or an empty rect when the map shows nothing new.
static func read_map(st: Dictionary, e: Dictionary) -> Rect2i:
	var d := Data.item(str(e.get("id", "")))
	var rad := int(d.get("reveal", 0))
	var at = e.get("map_at", null)
	if rad <= 0 or not at is Array or at.size() < 2:
		return Rect2i()
	var r := Rect2i(Vector2i(int(at[0]), int(at[1])) - Vector2i.ONE * rad, Vector2i.ONE * rad * 2)
	return r if reveal_rect(st, r) else Rect2i()
