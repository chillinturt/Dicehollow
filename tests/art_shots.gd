extends Node
## Polish chat 5 (Look and sound): the battle map's ground, before and after textured ground, on generated maps of
## each kind, plus a timing of a full-map redraw both ways. Needs a window.
##   art_<terrain>_before.png / art_<terrain>_after.png - a 24 × 14 square view at the battle map's own size.
##   art_<terrain>_wide.png - a wider view (half size) with textures.
## Run: Godot --path . res://tests/art_shots.tscn -- <folder> [terrain,terrain,...]

const TERRAINS := ["forest", "town", "cave", "arctic", "swamp", "graveyard", "mountain", "dungeon", "indoor", "adv_forest", "adv_mountain", "adv_swamp"]

var out := "user://"

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://"
	var only: Array = Array(args[1].split(",")) if args.size() > 1 else TERRAINS
	get_window().size = Vector2i(1600, 900)
	RenderingServer.set_default_clear_color(Color("#0b0910"))
	var was := TerrainArt.enabled()
	for t in only:
		# adv_<terrain>: an Adventure map (roads, other lands' ground at the edges, seasons).
		var adv: bool = str(t).begins_with("adv_")
		var tn: String = str(t).trim_prefix("adv_")
		if not MapGenerator.TERRAINS.has(tn):
			print("no terrain ", t)
			continue
		var m: Dictionary = MapGenerator.generate({"terrain": tn, "seed": 5, "w": 48 if not adv else 40, "h": 32 if not adv else 30, "include_monsters": false, "adventure": adv})
		if adv:
			# The ground around the start, 3 × 3 chunks of the endless world.
			m = _adventure_view(m.stream)
			m.theme = str(MapGenerator.TERRAINS[tn].theme)
		var st := {"w": m.w, "h": m.h, "cells": m.cells, "ground": m.get("ground", PackedByteArray()), "props": m.get("props", []),
			"objects": m.get("objects", []), "labels": m.get("labels", []), "theme": m.get("theme", "stone"), "combatants": {}, "order": []}
		for on in [false, true]:
			TerrainArt._enabled = 1 if on else 0
			await _shot(st, 1.0, Vector2(-8 * 64, -6 * 64), "art_%s_%s.png" % [t, "after" if on else "before"])
		await _shot(st, 0.5, Vector2.ZERO, "art_%s_wide.png" % t)
	await _timing()
	TerrainArt._enabled = 1 if was else 0
	get_tree().quit(0)

func _adventure_view(strm: Dictionary) -> Dictionary:
	var C := MapStream.CHUNK
	var home := Adventure._chunk_of(Adventure._home(strm)) + Vector2i(1, 1)
	var W := C * 3
	var cells := PackedByteArray()
	cells.resize(W * W)
	var ground := PackedByteArray()
	ground.resize(W * W)
	var props: Array = []
	for dy in 3:
		for dx in 3:
			var ch := MapStream.chunk(strm, home.x + dx - 1, home.y + dy - 1)
			for y in C:
				for x in C:
					cells[(dy * C + y) * W + dx * C + x] = ch.cells[y * C + x]
					ground[(dy * C + y) * W + dx * C + x] = ch.ground[y * C + x]
			for p in ch.props:
				var np: Dictionary = p.duplicate()
				np.x = int(p.x) + dx * C
				np.y = int(p.y) + dy * C
				props.append(np)
	return {"w": W, "h": W, "cells": cells, "ground": ground, "props": props, "theme": str(strm.get("theme", "forest"))}

func _shot(st: Dictionary, sc: float, pos: Vector2, file: String) -> void:
	var mv = load("res://scripts/ui/map_view.gd").new()
	add_child(mv)
	mv.scale = Vector2(sc, sc)
	mv.position = pos * sc
	mv.set_state(st)
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join(file))
	print("shot ", file, " textured=", mv.textured)
	mv.queue_free()
	await get_tree().process_frame

## How long MapView._draw takes on a 120 × 120 forest map, flat and textured (the CPU side: the shader runs on the
## GPU), and frames per second over two seconds each way.
func _timing() -> void:
	var m: Dictionary = MapGenerator.generate({"terrain": "forest", "seed": 21, "w": 120, "h": 120, "include_monsters": false})
	var st := {"w": m.w, "h": m.h, "cells": m.cells, "ground": m.get("ground", PackedByteArray()), "props": m.get("props", []),
		"objects": [], "labels": m.get("labels", []), "theme": m.get("theme", "forest"), "combatants": {}, "order": []}
	for on in [false, true]:
		TerrainArt._enabled = 1 if on else 0
		var mv = load("res://scripts/ui/map_view.gd").new()
		add_child(mv)
		mv.scale = Vector2(0.25, 0.25)
		mv.set_state(st)
		await RenderingServer.frame_post_draw
		var t := Time.get_ticks_usec()
		var n := 20
		for i in n:
			mv.marks.hover = Vector2i(i, i)
			mv.queue_redraw()
			await RenderingServer.frame_post_draw
		var per := (Time.get_ticks_usec() - t) / 1000.0 / n
		print("120x120 %s: %.1f ms a redraw (frame incl.)" % ["textured" if on else "flat", per])
		mv.queue_free()
		await get_tree().process_frame
