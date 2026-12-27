extends Node
## Pictures of the 3D view (3D plan chat 6), and its speed. A 120 x 120 Adventure map from several sides, the same
## spot in 2D, low walls, fog, then a made-up map with every ground code and theme. Then a hero walks across the
## big map and the slowest frame is printed.
## Needs a real window: Godot --path . res://tests/view3d_shots.tscn -- <folder> [seed]

const GAME := "zz view3d_shots (delete me)"
const MENU := preload("res://scripts/ui/main_menu.gd")
var out := ""
var hide_hud := false   # the map alone
var b

func _snap(name: String, wait := 0.5) -> void:
	await get_tree().create_timer(wait).timeout
	while b.stage.is_3d() and b.stage.world.busy():
		await get_tree().process_frame
	b.hud.visible = not hide_hud
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + name + ".png")
	print("shot ", name)

func _pose(at: Vector2, yaw: float, tilt: float, zoom: float) -> void:
	b.stage.center_on(at)
	b.stage.set_zoom(zoom)
	b.stage.yaw = deg_to_rad(yaw)
	b.stage.pitch = deg_to_rad(tilt)

## A flat map: a row of floor and a wall block for every ground code.
static func sampler() -> Dictionary:
	var w := 35
	var h := 16
	var cells := PackedByteArray()
	var ground := PackedByteArray()
	cells.resize(w * h)
	ground.resize(w * h)
	for g in 33:
		for y in h:
			var i := y * w + g + 1
			ground[i] = g
			if y >= 1 and y <= 2:
				cells[i] = EngineBase.WALL
			elif y == 5:
				cells[i] = EngineBase.DIFFICULT
			elif y >= 7 and y <= 8:
				cells[i] = EngineBase.PIT
			elif y >= 11 and y <= 13:
				cells[i] = EngineBase.WATER
	return {"w": w, "h": h, "cells": cells, "ground": ground}

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://"
	seed(int(args[1]) if args.size() > 1 else 5)
	get_window().size = Vector2i(1600, 900)
	CharacterStore.delete_campaign(GAME)
	MENU._start_adventure(GAME, MENU.starter_party(CharacterStore.starters(), 0, "Torva"), "town", "safe")
	var eng: CombatEngine = Session.engine
	var s: Dictionary = Session.state
	s.stream.max = 120
	var grown := {"rects": [], "shift": Vector2i.ZERO, "foes": []}
	for i in 12:
		if int(s.w) < 120:
			MapStream._grow(eng, s.stream, ["east", "west"][i % 2], grown)
		if int(s.h) < 120:
			MapStream._grow(eng, s.stream, ["south", "north"][i % 2], grown)
	b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().process_frame
	Session._broadcast([])
	b._map_only(true)
	var hero: Dictionary = eng.all_combatants().filter(func(c): return c.kind == "pc")[0]
	b._center_on(hero.id)
	print("map %d x %d, hero %s, theme %s, fog %s" % [s.w, s.h, hero.pos, s.theme, s.get("fog", {})])
	await _snap("1_2d")
	var t0 := Time.get_ticks_usec()
	b._set_view_3d(true, false)
	print("switch took %.1f ms" % ((Time.get_ticks_usec() - t0) / 1000.0))
	await _snap("2_3d_same_spot")
	b.fog_preview = false
	s.fog = {"mode": "off"}
	Session._broadcast([])
	var home := Vector2(hero.pos)
	hide_hud = true
	await _snap("3_no_fog")
	print("pieces built %d, slowest %.2f ms" % [b.stage.world.built, b.stage.world.slowest_usec / 1000.0])
	_pose(home, 35, 40, 0.9)
	await _snap("4_turned")
	_pose(home, 200, 30, 1.6)
	await _snap("5_close_low")
	b.stage.set_low_walls(true)
	await _snap("6_low_walls")
	b.stage.set_low_walls(false)
	_pose(Vector2(s.w, s.h) * 0.5, 20, 50, 0.16)
	await _snap("7_whole_map")
	# The nearest water with a step in it, and the highest ground.
	var g = b.stage.world
	var wet := Vector2i(-1, -1)
	var high := Vector2i.ZERO
	for y in int(s.h):
		for x in int(s.w):
			var v: int = s.cells[y * int(s.w) + x]
			if v == EngineBase.WATER and (wet.x < 0 or Vector2(x, y).distance_to(home) < Vector2(wet).distance_to(home)):
				wet = Vector2i(x, y)
			if g._ground_ft(x, y) > g._ground_ft(high.x, high.y):
				high = Vector2i(x, y)
	if wet.x >= 0:
		_pose(Vector2(wet), 30, 38, 1.1)
		await _snap("8_water")
	_pose(Vector2(high), -40, 28, 0.6)
	await _snap("9_high_ground")
	b.stage.set_quality(0)
	await _snap("10_low_quality")
	b.stage.set_quality(2)
	# A walk of 60 squares, frame by frame, with the fog lifting as it goes.
	s.fog = {"mode": "hard", "shared": true, "range": 0}
	b.fog_preview = true
	b._center_on(hero.id)
	_pose(home, 20, 50, 1.0)
	Session._broadcast([])
	await _snap("11_hard_fog", 1.0)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	for three in [true, false]:
		b._set_view_3d(three, false)
		await get_tree().create_timer(1.0).timeout
		if three:
			b.stage.world.slowest_usec = 0
			b.stage.world.built = 0
		var frames: Array = []
		var last := Time.get_ticks_usec()
		var went := 0
		for leg in 8:
			var to: Vector2i = hero.pos + Vector2i(8 if leg % 4 < 2 else -8, 0 if leg % 2 else (5 if leg < 4 else -5))
			to = eng._free_cell_near(to)
			var was: Vector2i = hero.pos
			Session.request({"type": "move", "cid": hero.id, "to": to, "free": true})
			went += maxi(absi(hero.pos.x - was.x), absi(hero.pos.y - was.y))
			last = Time.get_ticks_usec()   # the request itself (rules, fog) is the same in both views
			while b.playing or b.stage.walking() or (three and b.stage.world.busy()):
				await get_tree().process_frame
				var now := Time.get_ticks_usec()
				frames.append((now - last) / 1000.0)
				last = now
		frames.sort()
		print("%s walk: %d squares, %d frames, median %.2f ms, slowest 1%% %.2f ms, worst %.2f ms" % ["3D" if three else "2D", went, frames.size(),
			frames[frames.size() / 2], frames[int(frames.size() * 0.99)], frames[-1]])
		if three:
			print("pieces built on the walk %d, slowest %.2f ms" % [b.stage.world.built, b.stage.world.slowest_usec / 1000.0])
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
	await _snap("12_2d_after")
	b.queue_free()
	Session.leave()
	CharacterStore.delete_campaign(GAME)
	await get_tree().process_frame
	# Every ground code: floor, wall, rubble, pit and water; then the themes' own ground.
	var m := sampler()
	Session.start_offline("Tester", m.w, m.h)
	Session.state.cells = m.cells
	Session.state.ground = m.ground
	b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().process_frame
	Session._broadcast([])
	b._map_only(true)
	await _snap("20_codes_2d")
	b._set_view_3d(true, false)
	_pose(Vector2(11, 9), 0, 50, 0.95)
	await _snap("21_codes_west")
	_pose(Vector2(25, 9), 0, 50, 0.95)
	await _snap("22_codes_east")
	for th in ["stone", "snow", "swamp", "badlands", "cave", "tavern", "ruins", "beach", "dwarfhold"]:
		Session.state.ground.fill(0)
		Session.state.theme = th
		Session._broadcast([])
		_pose(Vector2(11, 7), 25, 45, 1.0)
		await _snap("30_theme_" + th, 0.3)
	b.queue_free()
	Session.leave()
	get_tree().quit()
