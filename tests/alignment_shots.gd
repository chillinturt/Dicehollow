extends Node
## Screenshots of the alignment picker (armory chat 1): the builder's Basics tab on a desktop and an emulated
## phone, and the one-time window an old character gets. Needs a window.
## Run: --path . res://tests/alignment_shots.tscn -- <folder>

var made: Array = []

func _frames(n := 3) -> void:
	for i in n:
		await get_tree().process_frame

func _shot(dir: String, name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir.path_join(name + ".png"))
	print("shot ", name)

func _show_grid(ce) -> void:
	var grids: Array = ce.tabs.find_children("AlignmentGrid", "", true, false)
	if grids.is_empty():
		return
	var n: Node = grids[0]
	while n != null and not n is ScrollContainer:
		n = n.get_parent()
	if n is ScrollContainer:
		n.ensure_control_visible(grids[0])

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0] if not args.is_empty() else OS.get_user_data_dir()
	var old: Dictionary = CharacterStore.premades()[4].duplicate(true)
	old.id = "zz_alignshot_old"
	old.alignment = "Chaotic Good-ish"
	CharacterStore.save_character(old)
	made.append(old.id)
	get_window().size = Vector2i(1600, 900)
	await _frames(5)
	var ce = load("res://scenes/characters.tscn").instantiate()
	add_child(ce)
	await _frames(6)
	ce._new_char()
	await _frames(4)
	_show_grid(ce)
	await _frames(4)
	await _shot(dir, "align_builder_new")
	ce.ch.alignment = "le"
	ce._rebuild()
	await _frames(4)
	_show_grid(ce)
	await _frames(4)
	await _shot(dir, "align_builder_picked")
	ce.ask_alignment = true
	ce.dirty = false
	ce._reload_list(old.id)
	ce._open_id(old.id)
	await _frames(6)
	await _shot(dir, "align_dialog")
	for d in ce.find_children("AlignmentDialog", "", true, false):
		d.close()
	await _frames(2)
	# Phone: 2400x1080 at about 2.1x extra, shown in a 1140x513 window.
	get_window().size = Vector2i(1140, 513)
	ce.ui_scale = 2.1
	ce._apply_scale()
	ce._new_char()
	ce.pane = "editor"
	ce._apply_layout()
	await _frames(8)
	_show_grid(ce)
	await _frames(4)
	await _shot(dir, "align_phone")
	ce.dirty = false
	ce.queue_free()
	get_tree().root.content_scale_factor = 1.0
	await _frames()
	for id in made:
		CharacterStore.delete_character(id)
	get_tree().quit()
