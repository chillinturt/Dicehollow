extends Node
## Screenshots of lining up a background picture into the folder given as the first user arg: the picture
## stretched (before), the Align grid window with a box being drawn, the picture lined up with the game grid
## hidden, the background library, and an imported VTT map with its walls outlined.
## Needs a real window: Godot --path . res://tests/bg_shots.tscn -- <folder>
## The pictures it imports are deleted again.

var out := ""
var made: Array = []

func _snap(name: String) -> void:
	await get_tree().create_timer(0.6).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + name + ".png")
	print("shot ", name)

## A dungeon-ish picture with a 35 px border and a printed grid of 70 px squares (like the spec's example).
func _picture() -> Image:
	var w := 2100
	var h := 1400
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	img.fill(Color(0.1, 0.09, 0.1))
	for by in range(35, h - 35, 14):
		for bx in range(35, w - 35, 14):
			var t := rng.randf_range(-0.05, 0.05)
			img.fill_rect(Rect2i(bx, by, 14, 14), Color(0.52 + t, 0.47 + t, 0.4 + t))
	# A few rooms of darker stone and a pool.
	img.fill_rect(Rect2i(35 + 70 * 4, 35 + 70 * 3, 70 * 6, 70 * 5), Color(0.38, 0.34, 0.3))
	img.fill_rect(Rect2i(35 + 70 * 16, 35 + 70 * 8, 70 * 7, 70 * 4), Color(0.2, 0.35, 0.5))
	var x := 35
	while x <= w - 35:
		img.fill_rect(Rect2i(x - 1, 35, 2, h - 70), Color(0.15, 0.13, 0.12))
		x += 70
	var y := 35
	while y <= h - 35:
		img.fill_rect(Rect2i(35, y - 1, w - 70, 2), Color(0.15, 0.13, 0.12))
		y += 70
	return img

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://"
	get_window().size = Vector2i(1600, 900)
	Session.start_offline("DM", 24, 16)
	Session.auto_monsters = false
	var p := OS.get_temp_dir().path_join("zz Sunken Hall_29x19.png")
	_picture().save_png(p)
	var key := CharacterStore.import_background(p)
	DirAccess.remove_absolute(p)
	made.append(CharacterStore.bg_original_of(key))
	Session.add_character(CharacterStore.premades()[0], 1, Vector2i(8, 6))
	Session.add_monster("goblin", Vector2i(14, 9))
	var b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	for t in b.dm_tabs.get_tab_count():
		if b.dm_tabs.get_tab_title(t) == "Map":
			b.dm_tabs.current_tab = t
	Session.request({"type": "dm_background", "key": key, "fit": false})
	b.stage.cam.position = Vector2(12, 8) * 64 + Vector2(160, 40)
	b.stage.cam.zoom = Vector2.ONE * 0.55
	await _snap("bg_stretched")
	b._open_bg_align()
	await get_tree().process_frame
	var ap: BgAlignPanel = b.bg_align
	# A rough box over 5 x 5 printed squares, as the DM would drag it.
	var to_map := func(px: Vector2) -> Vector2: return px / Vector2(2100, 1400) * Vector2(24, 16) * 64.0
	ap._set_box_mode(true)
	ap._begin(to_map.call(Vector2(250, 170)))
	ap._move(to_map.call(Vector2(590, 532)))
	await _snap("bg_align_box")
	ap._end(to_map.call(Vector2(590, 532)))
	ap._apply_box()
	await _snap("bg_align_applied")
	ap._crop()
	await _snap("bg_align_cropped")
	ap.close()
	Session.request({"type": "dm_grid_style", "style": {"show": false, "color": "#ffffff", "alpha": 0.2}})
	b.stage.cam.position = Vector2(14, 9) * 64 + Vector2(160, 40)
	await _snap("bg_aligned_grid_hidden")
	Session.request({"type": "dm_grid_style", "style": {}})
	b._open_bg_library()
	await _snap("bg_library")
	b.bg_library.close()
	# A Universal VTT export: a room with a door, walls outlined for the DM (image on top).
	var vimg := Image.create(700, 560, false, Image.FORMAT_RGB8)
	vimg.fill(Color(0.08, 0.08, 0.1))
	vimg.fill_rect(Rect2i(140, 140, 350, 280), Color(0.55, 0.5, 0.42))
	vimg.fill_rect(Rect2i(280, 120, 70, 40), Color(0.45, 0.3, 0.15))
	var vtt := {"format": 0.3, "resolution": {"map_origin": {"x": 0, "y": 0}, "map_size": {"x": 10, "y": 8}, "pixels_per_grid": 70},
		"line_of_sight": [[{"x": 2, "y": 2}, {"x": 4, "y": 2}], [{"x": 5, "y": 2}, {"x": 7, "y": 2}, {"x": 7, "y": 6}, {"x": 2, "y": 6}, {"x": 2, "y": 2}]],
		"portals": [{"bounds": [{"x": 4, "y": 2}, {"x": 5, "y": 2}], "closed": true}], "image": Marshalls.raw_to_base64(vimg.save_png_to_buffer())}
	var vp := OS.get_temp_dir().path_join("zz Crypt Door.dd2vtt")
	var f := FileAccess.open(vp, FileAccess.WRITE)
	f.store_string(JSON.stringify(vtt))
	f.close()
	b._import_vtt(vp)
	DirAccess.remove_absolute(vp)
	made.append(CharacterStore.bg_original_of(str(Session.state.bg)))
	b.stage.map_view.terrain_hint = true
	b.stage.cam.position = Vector2(5, 4) * 64 + Vector2(160, 40)
	b.stage.cam.zoom = Vector2.ONE * 1.0
	b._refresh_ui()
	await _snap("bg_vtt_import")
	Session.request({"type": "dm_background", "key": ""})
	for id in made:
		if id != "":
			CharacterStore.delete_bg(id)
	get_tree().quit()
