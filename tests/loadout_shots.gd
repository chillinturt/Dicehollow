extends Node
## Screenshots of the starting-equipment section (armory chat 2): the builder's Inventory tab for a new fighter
## on a desktop and an emulated phone, and a hand-picked bard. Needs a window.
## Run: --path . res://tests/loadout_shots.tscn -- <folder>

func _frames(n := 3) -> void:
	for i in n:
		await get_tree().process_frame

func _shot(dir: String, name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir.path_join(name + ".png"))
	print("shot ", name)

func _show_section(ce) -> void:
	for t in ce.tabs.get_tab_count():
		if ce.tabs.get_tab_title(t) == "Inventory":
			ce.tabs.current_tab = t
	await _frames(3)
	var box: Node = ce.tabs.find_child("StartingEquipment", true, false)
	if box == null:
		return
	var n: Node = box
	while n != null and not n is ScrollContainer:
		n = n.get_parent()
	if n is ScrollContainer:
		n.ensure_control_visible(box)

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0] if not args.is_empty() else OS.get_user_data_dir()
	get_window().size = Vector2i(1600, 900)
	await _frames(5)
	var ce = load("res://scenes/characters.tscn").instantiate()
	add_child(ce)
	await _frames(6)
	ce._new_char()
	ce.ch.classes = [{"id": "fighter", "level": 1, "subclass": ""}]
	ce.ch.name = "Shot Fighter"
	ce._apply_class_defaults("fighter")
	ce._rebuild()
	await _frames(4)
	await _show_section(ce)
	await _frames(4)
	await _shot(dir, "loadout_fighter")
	ce.ch.classes = [{"id": "bard", "level": 1, "subclass": ""}]
	ce.ch.background = "entertainer"
	ce._apply_class_defaults("bard")
	ce.ch.loadout.picks["0"] = 2
	ce.ch.loadout.auto = false
	Loadout.apply(ce.ch, false)
	ce._rebuild()
	await _frames(4)
	await _show_section(ce)
	await _frames(4)
	await _shot(dir, "loadout_bard_picked")
	get_window().size = Vector2i(1140, 513)
	ce.ui_scale = 2.1
	ce._apply_scale()
	ce._new_char()
	ce.pane = "editor"
	ce._apply_layout()
	await _frames(8)
	await _show_section(ce)
	await _frames(4)
	await _shot(dir, "loadout_phone")
	get_tree().quit()
