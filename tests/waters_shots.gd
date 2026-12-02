extends Node
## Pictures of an Adventure world's waters, drawn straight from the data (no window needed):
##   waters_world.png - 2400 × 2400 squares around the start, 4 squares a pixel: land, beach, shallows, deep
##                      sea, islands, lakes, rivers, towns (red), the start (white).
##   waters_coast.png - 8 × 8 chunks of real ground where the coast and islands are, 4 pixels a square.
## Run: Godot --headless --path . res://tests/waters_shots.tscn -- <folder> [seed]

const COL := {0: Color("#3f5e34"), 1: Color("#c4a96e"), 2: Color("#3a7ab0"), 3: Color("#123456"), 4: Color("#4a8ac8"), 5: Color("#5aa0e0"), 6: Color("#5f7a40")}

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0] if args.size() > 0 else "user://"
	var sd := int(args[1]) if args.size() > 1 else 21
	var m := MapGenerator.generate({"terrain": "forest", "seed": sd, "w": 40, "h": 30, "adventure": true, "include_monsters": false})
	var st: Dictionary = m.stream
	var n := 600
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	var dry_cache := {}
	for py in n:
		for px in n:
			var wx := (px - n / 2) * 4
			var wy := (py - n / 2) * 4
			var ck := Vector2i(floori(wx / 20.0), floori(wy / 20.0))
			if not dry_cache.has(ck):
				dry_cache[ck] = Adventure.dry_rects(st, ck)
			var k := Adventure.water_kind(st, wx, wy, dry_cache[ck])
			var c: Color = COL[k]
			if k == 0 and Adventure.town_of(st, ck) != Adventure.NO_TOWN:
				c = Color("#c03030")
			img.set_pixel(px, py, c)
	var home := Vector2i(int(st.home[0]), int(st.home[1])) / 4 + Vector2i(n / 2, n / 2)
	img.fill_rect(Rect2i(home - Vector2i(2, 2), Vector2i(5, 5)), Color.WHITE)
	img.save_png(out + "/waters_world.png")
	print("shot waters_world")
	# A coast with islands, chunk by chunk.
	var best := Vector2i.ZERO
	var bs := -1
	for cy in range(-40, 41, 2):
		for cx in range(-40, 41, 2):
			var sc := 0
			for d in [Vector2i(0, 0), Vector2i(3, 0), Vector2i(0, 3), Vector2i(3, 3), Vector2i(1, 2), Vector2i(5, 5)]:
				var t := Adventure.chunk_terrain(st, Vector2i(cx, cy) + d)
				sc += {"islands": 3, "coast": 2, "ocean": 1}.get(t, 0)
			if sc > bs:
				bs = sc
				best = Vector2i(cx, cy)
	var span := 8
	var ps := 4
	var img2 := Image.create(span * 20 * ps, span * 20 * ps, false, Image.FORMAT_RGB8)
	for oy in span:
		for ox in span:
			var ch := MapStream.chunk(st, best.x + ox, best.y + oy)
			for y in 20:
				for x in 20:
					var i := y * 20 + x
					var v: int = ch.cells[i]
					var g: int = ch.ground[i]
					var c := Color("#3f5e34")
					if MapDecor.FLOORS.has(g):
						c = MapDecor.FLOORS[g]
					match v:
						EngineBase.WALL: c = Color("#1d2f19") if g != MapGenerator.G_SAND else Color("#6e5a3a")
						EngineBase.DIFFICULT: c = c.darkened(0.2)
						EngineBase.WATER: c = MapDecor.DEEP_WATER if g == MapGenerator.G_DEEP else Color(0.14, 0.32, 0.48)
						EngineBase.PIT: c = Color.BLACK
					img2.fill_rect(Rect2i((ox * 20 + x) * ps, (oy * 20 + y) * ps, ps, ps), c)
			for p in ch.props:
				if str(p.k) == "palm":
					img2.fill_rect(Rect2i((ox * 20 + int(p.x)) * ps + 1, (oy * 20 + int(p.y)) * ps + 1, ps - 2, ps - 2), Color("#2f8a2a"))
	img2.save_png(out + "/waters_coast.png")
	print("shot waters_coast at chunk ", best)
	get_tree().quit()
