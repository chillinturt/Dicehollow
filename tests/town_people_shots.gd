extends Node
## Pictures of world generation 5 towns, one per people (and a city of each that builds them):
##   town_<people>_<size>.png     - the town's 2 × 2 chunks and a chunk round them, drawn from data, 8 pixels a
##                                  square: ground colours, walls, water, props as dots, townsfolk red, shops and
##                                  inns outlined in gold (no window needed);
##   town_<people>_<size>_map.png - (with a window) the battle map's own drawing of the same ground.
## Run: Godot --path . res://tests/town_people_shots.tscn -- <folder> [seed]   (add --headless to skip the _map ones)

const C := MapStream.CHUNK
const PX := 8
var out := "user://"
var st: Dictionary

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://"
	var sd := int(args[1]) if args.size() > 1 else 3
	st = MapGenerator.generate({"terrain": "forest", "seed": sd, "w": 40, "h": 30, "adventure": true, "include_monsters": false}).stream
	var picks := {}
	for t in Adventure.towns_in(st, Vector2i(-24, -24), Vector2i(24, 24)):
		var key := "%s_%s" % [Adventure.town_people(st, t), Adventure.town_size(st, t)]
		if not picks.has(key):
			picks[key] = t
		# Any town of a people (the newer peoples build no cities; a village will do if that's all there is).
		var any := "%s_any" % Adventure.town_people(st, t)
		if not picks.has(any) or (Adventure.town_size(st, t) == "town" and Adventure.town_size(st, picks[any]) != "town"):
			picks[any] = t
	# A human town with docks, if there is one.
	for t in Adventure.towns_in(st, Vector2i(-18, -18), Vector2i(18, 18)):
		if Adventure.town_people(st, t) == "human" and not picks.has("human_docks"):
			for rel in [Vector2i(-1, 0), Vector2i(2, 0), Vector2i(0, -1), Vector2i(0, 2), Vector2i(-1, 1), Vector2i(2, 1), Vector2i(1, -1), Vector2i(1, 2)]:
				if Adventure.town_of(st, t + rel) == Adventure.NO_TOWN and MapStream.chunk(st, t.x + rel.x, t.y + rel.y).labels.any(func(l): return str(l.text) == "Docks"):
					picks["human_docks"] = t
	var headless := DisplayServer.get_name() == "headless"
	for key in ["human_town", "human_city", "human_docks", "northfolk_town", "northfolk_city", "dwarf_town", "dwarf_city", "elf_town", "elf_village",
			"halfling_any", "gnome_any", "orc_any", "dragonborn_any", "tiefling_any", "lizardfolk_any"]:
		if not picks.has(key):
			print("no ", key, " in this world")
			continue
		var area := _area(picks[key])
		_data_shot(area, "town_%s.png" % key)
		if not headless:
			await _map_shot(area, picks[key], "town_%s_map.png" % key)
	get_tree().quit()

## The 4 × 4 chunks round town t, put together.
func _area(t: Vector2i) -> Dictionary:
	var W := C * 4
	var cells := PackedByteArray()
	cells.resize(W * W)
	var ground := PackedByteArray()
	ground.resize(W * W)
	var props: Array = []
	var labels: Array = []
	var objects: Array = []
	var sites: Array = []
	for dy in 4:
		for dx in 4:
			var ck := t + Vector2i(dx - 1, dy - 1)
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
			for l in ch.labels:
				var nl: Dictionary = l.duplicate()
				nl.x = float(l.x) + dx * C
				nl.y = float(l.y) + dy * C
				labels.append(nl)
			for o in ch.objects:
				var no: Dictionary = o.duplicate()
				no.x = int(o.x) + dx * C
				no.y = int(o.y) + dy * C
				objects.append(no)
			for s in ch.sites:
				sites.append(Rect2i(Rect2i(s.rect).position + Vector2i(dx, dy) * C, Rect2i(s.rect).size))
	return {"w": W, "cells": cells, "ground": ground, "props": props, "labels": labels, "objects": objects, "sites": sites, "origin": (t - Vector2i(1, 1)) * C}

func _data_shot(a: Dictionary, name: String) -> void:
	var W: int = a.w
	var img := Image.create(W * PX, W * PX, false, Image.FORMAT_RGB8)
	for y in W:
		for x in W:
			var v: int = a.cells[y * W + x]
			var gc: int = a.ground[y * W + x]
			var c := Color("#5f7a4a")
			match v:
				EngineBase.WALL: c = (MapDecor.WALLS[gc][1] if MapDecor.WALLS.has(gc) else Color("#2a2420"))
				EngineBase.WATER: c = Color("#1f4f7a") if gc == MapGenerator.G_DEEP else Color("#3a7ab0")
				EngineBase.DIFFICULT: c = Color("#8a7a4a")
				_: c = MapDecor.FLOORS.get(gc, c)
			img.fill_rect(Rect2i(x * PX, y * PX, PX, PX), c)
	for p in a.props:
		var col := Color("#1d3a1a") if str(p.k) == "tree" else Color("#d9a441")
		var pw := int(p.get("w", 1))
		var ph := int(p.get("h", 1))
		img.fill_rect(Rect2i(int(p.x) * PX + 2, int(p.y) * PX + 2, pw * PX - 4, ph * PX - 4), col)
	for s in a.sites:
		var r: Rect2i = s
		for x in range(r.position.x * PX, r.end.x * PX):
			img.set_pixel(x, r.position.y * PX, Color.GOLD)
			img.set_pixel(x, r.end.y * PX - 1, Color.GOLD)
		for y in range(r.position.y * PX, r.end.y * PX):
			img.set_pixel(r.position.x * PX, y, Color.GOLD)
			img.set_pixel(r.end.x * PX - 1, y, Color.GOLD)
	for o in a.objects:
		if str(o.get("k", "")) in ["npc", "board"]:
			img.fill_rect(Rect2i(int(o.x) * PX + 1, int(o.y) * PX + 1, PX - 2, PX - 2), Color("#e04040"))
	# The town's own chunks outlined.
	for k in [C, 3 * C]:
		img.fill_rect(Rect2i(k * PX, C * PX, 1, 2 * C * PX), Color(1, 1, 1, 0.6))
		img.fill_rect(Rect2i(C * PX, k * PX, 2 * C * PX, 1), Color(1, 1, 1, 0.6))
	img.save_png(out.path_join(name))
	print("shot ", name.get_basename())

func _map_shot(a: Dictionary, t: Vector2i, name: String) -> void:
	get_window().size = Vector2i(1600, 1000)
	var W: int = a.w
	var strm: Dictionary = st.duplicate(true)
	strm.ox = int(a.origin.x)
	strm.oy = int(a.origin.y)
	var mv = load("res://scripts/ui/map_view.gd").new()
	add_child(mv)
	var sc := 1000.0 / (W * 64.0)
	mv.scale = Vector2(sc, sc)
	mv.position = Vector2(300, 0)
	var objs: Array = []
	for o in a.objects:
		var q: Dictionary = o.duplicate()
		q.pos = Vector2i(int(o.x), int(o.y))
		objs.append(q)
	mv.set_state({"w": W, "h": W, "cells": a.cells, "ground": a.ground, "props": a.props, "objects": objs, "labels": a.labels, "theme": "village",
		"stream": strm, "combatants": {}, "order": []})
	await get_tree().create_timer(0.4).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join(name))
	print("shot ", name.get_basename())
	mv.queue_free()
