extends Node
## Pictures of a generation-4 Adventure world's landforms:
##   landform_world.png  - 640 × 640 squares around the start, a pixel a square: the land shaded by its height,
##                         cliffs black, passes red, roads yellow, water blue (drawn from data, no window needed).
##   landform_danger.png - the same area tinted by danger per chunk (the 🌍 Map's tint), towns marked.
##   landform_ground.png - the built ground of 3 × 3 chunks around a ridge, 8 pixels a square.
##   landform_cave.png   - the built ground of 3 × 3 cave chunks, 8 pixels a square (openings shared at the seams).
##   landform_map.png    - (with a window) the battle map's own drawing of a ridge: slope shading and cliff edges;
##   landform_map_close.png - the same at full size, on a pass.
## Run: Godot --path . res://tests/landform_shots.tscn -- <folder> [seed]   (add --headless to skip landform_map)

const C := MapStream.CHUNK
const BIOME_COL := {"forest": Color("#3f6e34"), "badlands": Color("#b08a52"), "swamp": Color("#4f6a4a"), "tundra": Color("#e4ecf0"),
	"taiga": Color("#a9c4b8"), "frozen_marsh": Color("#c5d8e2"), "mountain": Color("#8a7d70"), "tarns": Color("#7d8a8a"),
	"graveyard": Color("#6e6478"), "cave": Color("#3d3a40")}
const CELL_COL := {EngineBase.FLOOR: Color("#6f8a55"), EngineBase.WALL: Color("#2a2420"), EngineBase.DIFFICULT: Color("#a08a5a"),
	EngineBase.WATER: Color("#3a7ab0"), EngineBase.PIT: Color("#000000")}

var st: Dictionary
var out := "user://"

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://"
	var sd := int(args[1]) if args.size() > 1 else 7
	st = MapGenerator.generate({"terrain": "mountain", "seed": sd, "w": 40, "h": 30, "adventure": true, "include_monsters": false}).stream
	_world()
	_danger()
	var ridge := _ridge_chunk()
	_ground(ridge, "landform_ground.png", st)
	var cst: Dictionary = MapGenerator.generate({"terrain": "cave", "seed": sd, "w": 40, "h": 30, "adventure": true, "include_monsters": false}).stream
	var h := Adventure._chunk_of(Adventure._home(cst))
	var cave := h + Vector2i(6, 0)
	for k in 200:
		var ck := h + Vector2i(k % 20 - 10, k / 20 - 5)
		if Adventure.chunk_terrain(cst, ck) == "cave" and not Adventure._over_first(cst, ck) and Adventure.site_of(cst, ck) == "":
			cave = ck
			break
	_ground(cave, "landform_cave.png", cst)
	if DisplayServer.get_name() != "headless":
		await _map_view(ridge)
	get_tree().quit(0)

func _ridge_chunk() -> Vector2i:
	var h := Adventure._chunk_of(Adventure._home(st))
	var best := h
	var most := 0
	for dy in range(-16, 17):
		for dx in range(-16, 17):
			var ck := h + Vector2i(dx, dy)
			var m := Adventure.ridge_mask(st, ck)
			if m.count(1) > most and not Adventure.ridge_passes(st, ck).is_empty():
				most = m.count(1)
				best = ck
	print("ridge chunk ", best, " with ", most, " cliff squares")
	return best

func _world() -> void:
	var home := Vector2i(Adventure._home(st))
	var n := 640
	var o := home - Vector2i(n / 2, n / 2)
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	var bh := Adventure.block_heights(st, o.x, o.y, n, n)
	var dry := {}
	for py in n:
		for px in n:
			var i := py * n + px
			var wx := o.x + px
			var wy := o.y + py
			var ck := Vector2i(floori(wx / float(C)), floori(wy / float(C)))
			if not dry.has(ck):
				dry[ck] = Adventure.dry_rects(st, ck)
			var c: Color = BIOME_COL.get(Adventure._biome5(st, wx, wy), Color.MAGENTA)
			var g: PackedFloat32Array = bh.g
			var sl := 0.0
			if px > 0 and py > 0:
				sl = (g[i] - g[i - 1]) + (g[i] - g[i - n])
			c = c.lightened(clampf(sl * 0.08, 0.0, 0.3)) if sl > 0 else c.darkened(clampf(-sl * 0.08, 0.0, 0.3))
			var k := Adventure.water_kind(st, wx, wy, dry[ck])
			if k in [Adventure.W_SHALLOW, Adventure.W_SEA, Adventure.W_LAKE, Adventure.W_RIVER]:
				c = Color("#3a7ab0")
			if Adventure.cliff_at(st, Vector2i(wx, wy)):
				c = Color.BLACK
			if Adventure.town_of(st, ck) != Adventure.NO_TOWN:
				c = Color("#c03030")
			img.set_pixel(px, py, c)
	# Roads and passes.
	var seen := {}
	for cy in range(floori(o.y / float(C)), floori((o.y + n) / float(C)) + 1):
		for cx in range(floori(o.x / float(C)), floori((o.x + n) / float(C)) + 1):
			for e in Adventure.roads_near(st, Vector2i(cx, cy)):
				if seen.has(e.key):
					continue
				seen[e.key] = true
				var pts: PackedVector2Array = e.pts
				for k in pts.size() - 1:
					var a: Vector2 = pts[k]
					var b: Vector2 = pts[k + 1]
					for s in int(a.distance_to(b)) + 1:
						var q := a.lerp(b, s / maxf(1.0, a.distance_to(b))) - Vector2(o)
						if q.x >= 0 and q.y >= 0 and q.x < n and q.y < n:
							img.set_pixel(int(q.x), int(q.y), Color("#ffd23a"))
			for pp in Adventure.ridge_passes(st, Vector2i(cx, cy)):
				var q: Vector2 = pp - Vector2(o)
				for dy in range(-1, 2):
					for dx in range(-1, 2):
						if q.x + dx >= 0 and q.y + dy >= 0 and q.x + dx < n and q.y + dy < n:
							img.set_pixel(int(q.x) + dx, int(q.y) + dy, Color("#ff3030"))
	for dy in range(-3, 4):
		for dx in range(-3, 4):
			img.set_pixel(n / 2 + dx, n / 2 + dy, Color.WHITE)
	img.save_png(out.path_join("landform_world.png"))
	print("shot landform_world")

func _danger() -> void:
	var home := Vector2i(Adventure._home(st))
	var n := 640
	var o := home - Vector2i(n / 2, n / 2)
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	var cache := {}
	for py in n:
		for px in n:
			var ck := Vector2i(floori((o.x + px) / float(C)), floori((o.y + py) / float(C)))
			if not cache.has(ck):
				cache[ck] = Adventure.danger_chunk(st, ck)
			var c := WorldMapPanel.danger_color(int(cache[ck]), 1.0)
			if Adventure.town_of(st, ck) != Adventure.NO_TOWN:
				c = Color("#202020")
			if (o.x + px) % C == 0 or (o.y + py) % C == 0:
				c = c.darkened(0.15)
			img.set_pixel(px, py, c)
	img.save_png(out.path_join("landform_danger.png"))
	print("shot landform_danger")

func _ground(centre: Vector2i, name: String, wst: Dictionary) -> void:
	var px := 8
	var W := C * 3
	var img := Image.create(W * px, W * px, false, Image.FORMAT_RGB8)
	for dy in 3:
		for dx in 3:
			var ck := centre + Vector2i(dx - 1, dy - 1)
			var ch := MapStream.chunk(wst, ck.x, ck.y)
			var m := Adventure.ridge_mask(wst, ck)
			for y in C:
				for x in C:
					var v: int = ch.cells[y * C + x]
					var c: Color = CELL_COL.get(v, Color.MAGENTA)
					if v == EngineBase.WALL and not m.is_empty() and m[y * C + x]:
						c = Color("#5a4a3a")   # cliff rock
					if v == EngineBase.FLOOR:
						c = c.darkened(clampf((60.0 - Adventure.height_at(wst, ck * C + Vector2i(x, y))) / 400.0, -0.2, 0.3))
					img.fill_rect(Rect2i(((dx * C + x) * px), ((dy * C + y) * px), px, px), c)
	# Chunk seams.
	for k in [1, 2]:
		img.fill_rect(Rect2i(C * px * k, 0, 1, W * px), Color(0.9, 0.9, 0.9))
		img.fill_rect(Rect2i(0, C * px * k, W * px, 1), Color(0.9, 0.9, 0.9))
	img.save_png(out.path_join(name))
	print("shot ", name.get_basename())

## The battle map's own drawing (MapView) of the 3 × 3 chunks around a ridge.
func _map_view(centre: Vector2i) -> void:
	get_window().size = Vector2i(1600, 1000)
	var W := C * 3
	var cells := PackedByteArray()
	cells.resize(W * W)
	var ground := PackedByteArray()
	ground.resize(W * W)
	var props: Array = []
	for dy in 3:
		for dx in 3:
			var ck := centre + Vector2i(dx - 1, dy - 1)
			var ch := MapStream.chunk(st, ck.x, ck.y)
			for y in C:
				for x in C:
					cells[(dy * C + y) * W + dx * C + x] = ch.cells[y * C + x]
					ground[(dy * C + y) * W + dx * C + x] = ch.ground[y * C + x]
			for p in ch.props:
				var np: Dictionary = p.duplicate()
				np.x = int(p.x) + dx * C
				np.y = int(p.y) + dy * C
				props.append(np)
	var strm: Dictionary = st.duplicate(true)
	strm.ox = (centre.x - 1) * C
	strm.oy = (centre.y - 1) * C
	var mv = load("res://scripts/ui/map_view.gd").new()
	add_child(mv)
	var sc := 1000.0 / (W * 64.0)
	mv.scale = Vector2(sc, sc)
	mv.position = Vector2(300, 0)
	mv.set_state({"w": W, "h": W, "cells": cells, "ground": ground, "props": props, "objects": [], "labels": [], "theme": "badlands",
		"stream": strm, "combatants": {}, "order": []})
	var okh: bool = mv._height_data(W, W)
	var drops := 0
	var smax := 0.0
	for i in W * W:
		if mv._h_drop[i] != 0:
			drops += 1
		smax = maxf(smax, absf(mv._h_shade[i]))
	print("map view heights: ", okh, " drops ", drops, " strongest slope ", smax)
	mv._h_key = 0
	await get_tree().create_timer(0.4).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join("landform_map.png"))
	print("shot landform_map")
	# Close up, at the battle map's own size, on a pass.
	var ps := Adventure.ridge_passes(st, centre)
	var at := Vector2(ps[0]) - Vector2((centre.x - 1) * C, (centre.y - 1) * C) if not ps.is_empty() else Vector2(30, 30)
	mv.scale = Vector2.ONE
	mv.position = Vector2(800, 500) - at * 64.0
	mv.queue_redraw()
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join("landform_map_close.png"))
	print("shot landform_map_close")
