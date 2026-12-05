extends Node
## Pictures of a generation-2 Adventure world's land, drawn straight from the data (no window needed):
##   biome_world.png  - 12 × 12 regions (960 squares a side) around the start, one pixel a square: each square's
##                      biome as chunks paint it (borders dithered), seas, lakes and rivers over it, towns red,
##                      the start white, faint lines on region borders. The names of the lands are printed.
##   biome_border.png - 8 × 8 chunks of real ground where several lands meet, 4 pixels a square.
## Run: Godot --headless --path . res://tests/biome_shots.tscn -- <folder> [seed]

const BIOME_COL := {"forest": Color("#3f6e34"), "badlands": Color("#b08a52"), "swamp": Color("#4f6a4a"), "tundra": Color("#e4ecf0"),
	"taiga": Color("#a9c4b8"), "frozen_marsh": Color("#c5d8e2"), "mountain": Color("#8a7d70"), "tarns": Color("#7d8a8a"),
	"graveyard": Color("#6e6478"), "cave": Color("#3d3a40")}
const WATER_COL := {1: Color("#d9c48a"), 2: Color("#3a7ab0"), 3: Color("#123456"), 4: Color("#4a8ac8"), 5: Color("#5aa0e0"), 6: Color("#5f7a40")}

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0] if args.size() > 0 else "user://"
	var sd := int(args[1]) if args.size() > 1 else 21
	var m := MapGenerator.generate({"terrain": "forest", "seed": sd, "w": 40, "h": 30, "adventure": true, "include_monsters": false})
	var st: Dictionary = m.stream
	var home := Vector2i(Adventure._home(st))
	var n := 960
	var o := home - Vector2i(n / 2, n / 2)
	o = Vector2i(floori(o.x / 80.0) * 80, floori(o.y / 80.0) * 80)
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	var dry_cache := {}
	var names := {}
	for py in n:
		for px in n:
			var wx := o.x + px
			var wy := o.y + py
			var ck := Vector2i(floori(wx / 20.0), floori(wy / 20.0))
			if not dry_cache.has(ck):
				dry_cache[ck] = Adventure.dry_rects(st, ck)
			var c: Color = BIOME_COL.get(Adventure.cell_biome(st, wx, wy), Color.MAGENTA)
			var k := Adventure.water_kind(st, wx, wy, dry_cache[ck])
			if WATER_COL.has(k):
				c = WATER_COL[k]
			if Adventure.town_of(st, ck) != Adventure.NO_TOWN:
				c = Color("#c03030")
			if wx % 80 == 0 or wy % 80 == 0:
				c = c.darkened(0.25)
			img.set_pixel(px, py, c)
			if px % 40 == 20 and py % 40 == 20:
				var nm := Adventure.name_at(st, Vector2(wx, wy))
				if nm != "":
					names[nm] = Adventure.land_word(st, Vector2(wx, wy))
	img.fill_rect(Rect2i(home - o - Vector2i(3, 3), Vector2i(7, 7)), Color.WHITE)
	img.save_png(out + "/biome_world.png")
	print("shot biome_world (origin %s); lands: " % o)
	for nm in names:
		print("   ", nm, " (", names[nm], ")")
	# Where the most lands meet, chunk by chunk.
	var hc := Adventure._chunk_of(Adventure._home(st))
	var best := hc
	var bs := -1
	for cy in range(-24, 25, 4):
		for cx in range(-24, 25, 4):
			var seen := {}
			var wet := 0
			for d in [Vector2i(0, 0), Vector2i(4, 0), Vector2i(0, 4), Vector2i(4, 4), Vector2i(2, 2), Vector2i(6, 6), Vector2i(6, 2), Vector2i(2, 6)]:
				var ck: Vector2i = hc + Vector2i(cx, cy) + d
				seen[Adventure.land_terrain(st, ck)] = true
				if Adventure.water_terrain(st, ck) != "":
					wet += 1
			var sc: int = seen.size() * 3 - wet
			if sc > bs:
				bs = sc
				best = hc + Vector2i(cx, cy)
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
					var theme := "forest"
					if g >= MapGenerator.G_BIOME:
						theme = MapGenerator.BIOME_THEMES[g - MapGenerator.G_BIOME]
					var c: Color = {"forest": Color("#3f5e34"), "snow": Color("#dfe8ee"), "swamp": Color("#4c5e3c"), "badlands": Color("#a5845a"),
						"ruins": Color("#6b6470"), "cave": Color("#4a4448"), "beach": Color("#d2bd82")}.get(theme, Color("#3f5e34"))
					if g < MapGenerator.G_BIOME and MapDecor.FLOORS.has(g):
						c = MapDecor.FLOORS[g]
					match v:
						EngineBase.WALL: c = c.darkened(0.55)
						EngineBase.DIFFICULT: c = c.darkened(0.2)
						EngineBase.WATER: c = MapDecor.DEEP_WATER if g == MapGenerator.G_DEEP else Color(0.14, 0.32, 0.48)
						EngineBase.PIT: c = Color.BLACK
					img2.fill_rect(Rect2i((ox * 20 + x) * ps, (oy * 20 + y) * ps, ps, ps), c)
	img2.save_png(out + "/biome_border.png")
	print("shot biome_border at chunk ", best)
	get_tree().quit()
