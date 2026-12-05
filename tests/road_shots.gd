extends Node
## Pictures of a generation-3 Adventure world's roads, drawn straight from the data (no window needed):
##   road_world.png  - 16 × 16 regions around the start, one pixel a square: the land (as biome_shots), towns red,
##                     roads yellow, roadside inns orange, milestone shrines white, the start white.
##   road_ground.png - real ground of a stretch of road out of a town, 5 pixels a square: road, verge, a bridge
##                     if one is near (planks, railings), signposts (S) and waystations.
##   road_inn.png    - the ground of a roadside inn's chunk and its neighbours, 8 pixels a square.
## Run: Godot --headless --path . res://tests/road_shots.tscn -- <folder> [seed]

const BIOME_COL := {"forest": Color("#3f6e34"), "badlands": Color("#b08a52"), "swamp": Color("#4f6a4a"), "tundra": Color("#e4ecf0"),
	"taiga": Color("#a9c4b8"), "frozen_marsh": Color("#c5d8e2"), "mountain": Color("#8a7d70"), "tarns": Color("#7d8a8a"),
	"graveyard": Color("#6e6478"), "cave": Color("#3d3a40")}
const WATER_COL := {1: Color("#d9c48a"), 2: Color("#3a7ab0"), 3: Color("#123456"), 4: Color("#4a8ac8"), 5: Color("#5aa0e0"), 6: Color("#5f7a40")}

var st: Dictionary

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0] if args.size() > 0 else "user://"
	var sd := int(args[1]) if args.size() > 1 else 21
	var m := MapGenerator.generate({"terrain": "forest", "seed": sd, "w": 40, "h": 30, "adventure": true, "include_monsters": false})
	st = m.stream
	_world(out)
	_ground(out)
	_inn(out)
	get_tree().quit(0)

func _world(out: String) -> void:
	var home := Vector2i(Adventure._home(st))
	var n := 1280
	var o := home - Vector2i(n / 2, n / 2)
	o = Vector2i(floori(o.x / 80.0) * 80, floori(o.y / 80.0) * 80)
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	var dry_cache := {}
	for py in n:
		for px in n:
			var wx := o.x + px
			var wy := o.y + py
			var ck := Vector2i(floori(wx / 20.0), floori(wy / 20.0))
			if not dry_cache.has(ck):
				dry_cache[ck] = Adventure.dry_rects(st, ck)
			var c: Color = BIOME_COL.get(Adventure.biome_at(st, Vector2(wx, wy)), Color.MAGENTA)
			var k := Adventure.water_kind(st, wx, wy, dry_cache[ck])
			if WATER_COL.has(k):
				c = WATER_COL[k]
			if Adventure.town_of(st, ck) != Adventure.NO_TOWN:
				c = Color("#c03030")
			img.set_pixel(px, py, c)
	# Roads: every road that touches the picture, drawn along its middle line.
	var seen := {}
	var r0 := Adventure._region_of(Adventure._chunk_of(Vector2(o)))
	var r1 := Adventure._region_of(Adventure._chunk_of(Vector2(o + Vector2i(n - 1, n - 1))))
	var ways := 0
	for ry in range(r0.y, r1.y + 1):
		for rx in range(r0.x, r1.x + 1):
			for e in Adventure.roads_near_region(st, Vector2i(rx, ry)):
				if seen.has(e.key):
					continue
				seen[e.key] = true
				Adventure._edge_path(st, e)
				var pts: PackedVector2Array = e.pts
				for k in pts.size() - 1:
					var a := pts[k]
					var b := pts[k + 1]
					var steps := int(a.distance_to(b)) + 1
					for s in steps + 1:
						var p := Vector2i(a.lerp(b, float(s) / steps)) - o
						for d in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
							var q: Vector2i = p + d
							if q.x >= 0 and q.y >= 0 and q.x < n and q.y < n:
								img.set_pixelv(q, Color("#f2d24a"))
	# Waystations.
	for cy in range(floori(o.y / 20.0), floori((o.y + n) / 20.0)):
		for cx in range(floori(o.x / 20.0), floori((o.x + n) / 20.0)):
			if Adventure.road_cost(st, Vector2i(cx, cy)) > 50.0:
				continue
			var w := Adventure.road_way(st, Vector2i(cx, cy))
			if w.is_empty():
				continue
			ways += 1
			var p := Vector2i(w.at) - o
			img.fill_rect(Rect2i(p - Vector2i(4, 4), Vector2i(9, 9)), Color("#ff8a2a") if str(w.kind) == "inn" else Color.WHITE)
	img.fill_rect(Rect2i(home - o - Vector2i(5, 5), Vector2i(11, 11)), Color.WHITE)
	img.save_png(out + "/road_world.png")
	print("shot road_world: %d roads, %d waystations (origin %s)" % [seen.size(), ways, o])

## Draw world rect r of real ground, `px` pixels a square.
func _draw(r: Rect2i, px: int) -> Image:
	var img := Image.create(r.size.x * px, r.size.y * px, false, Image.FORMAT_RGB8)
	var cache := {}
	var marks: Array = []
	for cy in range(floori(r.position.y / 20.0), floori((r.end.y - 1) / 20.0) + 1):
		for cx in range(floori(r.position.x / 20.0), floori((r.end.x - 1) / 20.0) + 1):
			var ch := MapStream.chunk(st, cx, cy)
			cache[Vector2i(cx, cy)] = ch
			for o in ch.objects:
				marks.append([Vector2i(cx, cy) * 20 + Vector2i(int(o.x), int(o.y)), str(o.k)])
			for p in ch.props:
				if str(p.k) == "rail":
					marks.append([Vector2i(cx, cy) * 20 + Vector2i(int(p.x), int(p.y)), "rail"])
	for y in r.size.y:
		for x in r.size.x:
			var w := r.position + Vector2i(x, y)
			var ck := Vector2i(floori(w.x / 20.0), floori(w.y / 20.0))
			var ch: Dictionary = cache[ck]
			var i := (w.y - ck.y * 20) * 20 + w.x - ck.x * 20
			var cell := int(ch.cells[i])
			var g := int(ch.ground[i])
			var c := Color("#3f6e34")
			if MapDecor.FLOORS.has(g):
				c = MapDecor.FLOORS[g]
			match cell:
				EngineBase.WALL: c = Color("#1c2a18") if not MapDecor.WALLS.has(g) else MapDecor.WALLS[g][1]
				EngineBase.WATER: c = Color("#2d5f8f") if g != MapGenerator.G_DEEP else Color("#123456")
				EngineBase.DIFFICULT: c = c.darkened(0.2)
				EngineBase.PIT: c = Color.BLACK
			if g == MapGenerator.G_ROAD:
				c = Color("#c9a86a") if cell == EngineBase.FLOOR else Color("#8fa0a8")
			img.fill_rect(Rect2i(x * px, y * px, px, px), c)
	for mk in marks:
		var q: Vector2i = mk[0] - r.position
		if q.x < 0 or q.y < 0 or q.x >= r.size.x or q.y >= r.size.y:
			continue
		var col: Color = {"signpost": Color("#ff3030"), "waymark": Color.WHITE, "rail": Color("#5a3a1a"), "npc": Color("#ffd166"), "door": Color("#b07040")}.get(mk[1], Color("#ff00ff"))
		var inset := 0 if mk[1] == "rail" else maxi(1, px / 5)
		img.fill_rect(Rect2i(q.x * px + inset, q.y * px + inset, px - inset * 2, px - inset * 2), col)
	return img

func _ground(out: String) -> void:
	# A road out of a town, preferring one that crosses water.
	var hr := Adventure._region_of(Adventure._chunk_of(Adventure._home(st)))
	var pick := {}
	var wet_pick := {}
	var seen := {}
	for rr in range(0, 8):
		for ry in range(hr.y - rr, hr.y + rr + 1):
			for rx in range(hr.x - rr, hr.x + rr + 1):
				for e in Adventure.roads_near_region(st, Vector2i(rx, ry)):
					if seen.has(e.key) or not wet_pick.is_empty():
						continue
					seen[e.key] = true
					Adventure._edge_path(st, e)
					if (e.nodes as Array).size() < 4:
						continue
					if pick.is_empty():
						pick = e
					for c in e.nodes:
						if wet_pick.is_empty() and Adventure.water_survey(st, c).fresh >= 2 and Adventure.town_of(st, c) == Adventure.NO_TOWN:
							wet_pick = {"e": e, "c": c}
	var e: Dictionary = wet_pick.get("e", pick)
	var focus: Vector2i = wet_pick.get("c", (e.nodes as Array)[1])
	var r := Rect2i(focus * 20 - Vector2i(50, 40), Vector2i(120, 100))
	_draw(r, 5).save_png(out + "/road_ground.png")
	print("shot road_ground: %s → %s around chunk %s%s" % [Adventure.town_name(st, e.a), Adventure.town_name(st, e.b), focus, " (water)" if not wet_pick.is_empty() else ""])

func _inn(out: String) -> void:
	var hr := Adventure._region_of(Adventure._chunk_of(Adventure._home(st)))
	var seen := {}
	for rr in range(0, 9):
		for ry in range(hr.y - rr, hr.y + rr + 1):
			for rx in range(hr.x - rr, hr.x + rr + 1):
				for e in Adventure.roads_near_region(st, Vector2i(rx, ry)):
					if seen.has(e.key):
						continue
					seen[e.key] = true
					Adventure._edge_path(st, e)
					for c in e.nodes:
						var w := Adventure.road_way(st, c)
						if w.is_empty() or str(w.kind) != "inn":
							continue
						var ch := MapStream.chunk(st, c.x, c.y)
						if not ch.sites.any(func(s): return str(s.kind) == "inn"):
							continue
						_draw(Rect2i(c * 20 - Vector2i(10, 10), Vector2i(40, 40)), 8).save_png(out + "/road_inn.png")
						var keeper: Array = ch.objects.filter(func(o): return str(o.get("role", "")) == "waykeeper")
						print("shot road_inn at chunk %s: %s" % [c, str(ch.sites.filter(func(s): return str(s.kind) == "inn")[0].name)])
						if not keeper.is_empty():
							print("   innkeeper: ", keeper[0].greet)
						for o in ch.objects:
							if str(o.k) == "signpost":
								print("   signpost: ", str(o.greet).replace("\n", " / "))
						return
	print("no roadside inn found near home")
