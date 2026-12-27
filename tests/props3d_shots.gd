extends Node
## Pictures of the things on the map in 3D (3D plan chat 10): every kind side by side, then a town, a dungeon and a
## background picture. Needs a real window: Godot --path . res://tests/props3d_shots.tscn -- <folder> [which]

const MapStage3D := preload("res://scripts/ui/map_stage_3d.gd")
const Props3D := preload("res://scripts/ui/props_3d.gd")
var out := ""
var stage: MapStage3D

## Every kind of prop MapDecor draws, read off its own code: a kind added there is found here.
static func kinds() -> Array:
	var src := FileAccess.get_file_as_string("res://scripts/ui/map_decor.gd").replace("\r", "")
	src = src.substr(src.find("static func draw_prop("))
	src = src.substr(0, src.find("static func draw_labels("))
	var re := RegEx.create_from_string("(?m)^\\t\\t((\"[a-z_]+\"(, )?)+):")
	var found: Array = []
	for m in re.search_all(src):
		for k in m.get_string(1).split(", "):
			found.append(k.trim_prefix("\"").trim_suffix("\""))
	return found

const WIDE := {"table_long": [2, 1], "bed": [1, 2], "stage": [3, 2], "stall": [2, 1], "fountain": [2, 2], "cart": [2, 1], "pew": [1, 2], "forge": [2, 1]}

## A flat map with the props given, a dozen to a row, those that hang on walls on a wall.
static func board(list: Array, across := 12) -> Dictionary:
	var rows := ceili(list.size() / float(across))
	var w := across * 3 + 2
	var h := rows * 3 + 2
	var cells := PackedByteArray()
	var ground := PackedByteArray()
	cells.resize(w * h)
	ground.resize(w * h)
	ground.fill(27)
	var props: Array = []
	for i in list.size():
		var k: String = list[i]
		var c := Vector2i((i % across) * 3 + 2, (i / across) * 3 + 2)
		var s: Array = WIDE.get(k, [1, 1])
		var p := {"k": k, "x": c.x, "y": c.y, "w": s[0], "h": s[1]}
		if k in ["door_open", "door_obj"]:
			p.locked = i % 2 == 0
		if k.begins_with("siege_"):
			p.loaded = true
		props.append(p)
		if k in Props3D.ON_WALL or k in ["door_obj", "tree", "pillar", "statue"]:
			cells[c.y * w + c.x] = EngineBase.WALL
			if k in Props3D.ON_WALL or k == "door_obj":
				cells[c.y * w + c.x - 1] = EngineBase.WALL
				cells[c.y * w + c.x + 1] = EngineBase.WALL
	return {"w": w, "h": h, "cells": cells, "ground": ground, "props": props, "objects": [], "theme": "stone"}

func _show(st: Dictionary) -> void:
	if stage != null:
		stage.queue_free()
	stage = MapStage3D.new()
	add_child(stage)
	stage.set_state(st)
	stage.redraw_changed()

func _snap(name: String, at: Vector2, yaw: float, tilt: float, zoom: float) -> void:
	stage.center_on(at)
	stage.set_zoom(zoom)
	stage.yaw = deg_to_rad(yaw)
	stage.pitch = deg_to_rad(tilt)
	await get_tree().create_timer(0.4).timeout
	while stage.world.busy():
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + name + ".png")
	print("shot ", name)

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://"
	get_window().size = Vector2i(1600, 900)
	var all := kinds()
	var part := 48
	for i in ceili(all.size() / float(part)):
		var some := all.slice(i * part, (i + 1) * part)
		var st := board(some)
		_show(st)
		print(i, ": ", some)
		await _snap("all_%d" % i, Vector2(st.w * 0.5, st.h * 0.5 + 0.5), 0, 48, 0.62)
	if args.size() > 1:
		get_tree().quit()
		return
	for e in [["town", 3], ["dungeon", 2]]:
		var m: Dictionary = MapGenerator.generate({"terrain": e[0], "seed": e[1], "w": 40, "h": 30})
		m.objects = []
		m.cells = PackedByteArray(m.cells)
		m.ground = PackedByteArray(m.get("ground", []))
		_show(m)
		await _snap(e[0], Vector2(m.w * 0.5, m.h * 0.5), 20, 45, 0.7)
		await _snap(e[0] + "_near", Vector2(m.w * 0.5, m.h * 0.5), -40, 38, 1.7)
	await _past()
	await _picture()
	get_tree().quit()

func _board(w: int, h: int) -> Dictionary:
	var cells := PackedByteArray()
	var ground := PackedByteArray()
	cells.resize(w * h)
	ground.resize(w * h)
	ground.fill(27)
	return {"w": w, "h": h, "cells": cells, "ground": ground, "props": [], "objects": [], "theme": "stone"}

## Creatures behind walls, seen from low down: the walls open up before them, and where the mouse points.
func _past() -> void:
	var st := _board(16, 12)
	for y in 12:
		for x in 16:
			if y in [4, 8] and x != 7 or x == 11 and y > 4:
				st.cells[y * 16 + x] = EngineBase.WALL
	st.cells[6 * 16 + 4] = EngineBase.WALL
	st.cells[6 * 16 + 9] = EngineBase.WALL
	st.props = [{"k": "tree", "x": 4, "y": 6}, {"k": "statue", "x": 9, "y": 6}]
	_show(st)
	Session.start_offline("Tester", 16, 12)
	var ids: Array = []
	for e in [["goblin", Vector2i(3, 3)], ["orc", Vector2i(9, 3)], ["goblin", Vector2i(4, 5)], ["ogre", Vector2i(12, 9)]]:
		var m: Dictionary = Session.state.combatants[Session.add_monster(e[0], e[1])]
		ids.append(m.id)
		stage.put_creature(m, Vector2(e[1]), {"visible": true, "place": true, "seat": {}})
	await _snap("past_low", Vector2(7, 6), 0, 30, 1.5)
	stage.yaw = deg_to_rad(50)
	stage._aim_camera()
	stage._mouse = stage.to_screen(Vector2(8.5, 3.0))
	stage.pointer_point(true)
	await _snap("past_side", Vector2(8, 6), 50, 32, 1.5)
	for id in ids:
		stage.remove_creature(id)
	stage._aim = Vector3.INF
	await _snap("past_none", Vector2(7, 6), 0, 30, 1.5)

## A background picture under the terrain, then over it with the DM's hints.
func _picture() -> void:
	var img := Image.create(640, 480, false, Image.FORMAT_RGBA8)
	for y in 480:
		for x in 640:
			img.set_pixel(x, y, Color.from_hsv(0.1 + 0.05 * sin(x * 0.05) * sin(y * 0.04), 0.5, 0.45 + 0.2 * sin((x + y) * 0.03)) if (x / 40 + y / 40) % 5 else Color("#3c5c78"))
	CharacterStore._bg_cache["zz_pic"] = ImageTexture.create_from_image(img)
	var st := board(["door_obj", "crate", "bed", "hearth", "chest", "table_round"], 3)
	st.bg = "zz_pic"
	st.ground.fill(0)
	for x in 4:
		st.ground[st.w * 7 + x] = 1
	st.cells[st.w * 6 + 1] = EngineBase.WATER
	_show(st)
	await _snap("picture_under", Vector2(st.w * 0.5, st.h * 0.5), 15, 50, 1.6)
	var st2 := st.duplicate(true)
	st2.bg_top = true
	var o := MapObjects.make("chest", Vector2i(6, 6), EngineBase.FLOOR)
	o.hp = 3
	st2.objects = [o]
	stage.set_fog({}, true, true, true)
	stage.set_state(st2)
	stage.redraw_changed()
	await _snap("picture_over", Vector2(st.w * 0.5, st.h * 0.5), 15, 50, 1.6)
