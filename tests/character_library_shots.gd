extends Node
## Screenshots of the Characters screen: the folder list on a desktop, and the phone layout (a 2400x1080 phone
## drawn at the automatic size, emulated in a smaller window). Needs a window.
## Run: --path . res://tests/character_library_shots.tscn -- <folder>

var made: Array = []

func _frames(n := 3) -> void:
	for i in n:
		await get_tree().process_frame

func _shot(dir: String, name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir.path_join(name + ".png"))
	print("shot ", name)

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0] if not args.is_empty() else OS.get_user_data_dir()
	CharacterLibrary.path = "user://zz_character_library_shots.json"
	DirAccess.remove_absolute(CharacterLibrary.path)
	var lib := CharacterLibrary.load_lib()
	CharacterLibrary.add_folder(lib, "Sunless Citadel")
	CharacterLibrary.add_folder(lib, "Curse of Strahd")
	CharacterLibrary.add_folder(lib, "One-shots")
	var i := 0
	for p in CharacterStore.premades():
		var c: Dictionary = p.duplicate(true)
		c.id = "zz_libshot_%d" % i
		CharacterStore.save_character(c)
		made.append(c.id)
		CharacterLibrary.set_folder(lib, [c.id], ["Sunless Citadel", "Curse of Strahd", "", "Sunless Citadel"][i % 4])
		i += 1
	CharacterLibrary.set_favorite(lib, [made[0]], true)
	CharacterLibrary.save_lib(lib)
	get_window().size = Vector2i(1600, 900)
	await _frames(5)
	var ce = load("res://scenes/characters.tscn").instantiate()
	add_child(ce)
	await _frames(6)
	await _shot(dir, "chars_desktop")
	ce.select_btn.button_pressed = true
	ce._toggle_select_mode()
	ce._toggle_checked(made[1])
	ce._toggle_checked(made[2])
	await _frames(4)
	await _shot(dir, "chars_desktop_select")
	ce.select_btn.button_pressed = false
	ce._toggle_select_mode()
	# Phone: 2400x1080 at about 2.1x extra, shown in a 1140x513 window (same design-pixel space).
	get_window().size = Vector2i(1140, 513)
	ce.ui_scale = 2.1
	ce._apply_scale()
	ce.pane = "list"
	ce._apply_layout()
	await _frames(8)
	await _shot(dir, "chars_phone_list")
	ce._open_id(made[0])
	await _frames(6)
	await _shot(dir, "chars_phone_basics")
	for t in ce.tabs.get_tab_count():
		if ce.tabs.get_tab_title(t) == "Abilities":
			ce.tabs.current_tab = t
	ce.ch.score_method = "point_buy"
	ce._rebuild()
	await _frames(6)
	await _shot(dir, "chars_phone_abilities")
	for t in ce.tabs.get_tab_count():
		if ce.tabs.get_tab_title(t) == "Skills":
			ce.tabs.current_tab = t
	await _frames(6)
	await _shot(dir, "chars_phone_skills")
	ce.dirty = false
	ce.queue_free()
	await _frames()
	# The main menu's character pickers in the same folders.
	get_tree().root.content_scale_factor = 1.0
	var m = load("res://scenes/main_menu.tscn").instantiate()
	add_child(m)
	await _frames(4)
	m._show_solo()
	await _frames(4)
	await _shot(dir, "menu_solo_folders")
	m._show_join()
	await _frames(4)
	var opts: Array = m.find_children("*", "OptionButton", true, false)
	if not opts.is_empty():
		opts[0].show_popup()
		await _frames(4)
		await _shot(dir, "menu_join_folders")
		opts[0].get_popup().hide()
	m.queue_free()
	await _frames()
	for id in made:
		CharacterStore.delete_character(id)
	DirAccess.remove_absolute(CharacterLibrary.path)
	get_tree().quit()
