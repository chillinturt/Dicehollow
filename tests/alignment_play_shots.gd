extends Node
## Screenshots for armory chat 3 (alignment in play): the builder's Deity row with a cleric's warning, and with a
## god of the same mind. Needs a window.
## Run: --path . res://tests/alignment_play_shots.tscn -- <folder>

func _frames(n := 3) -> void:
	for i in n:
		await get_tree().process_frame

func _shot(dir: String, name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir.path_join(name + ".png"))
	print("shot ", name)

func _show(ce, node_name: String) -> void:
	var found: Array = ce.tabs.find_children(node_name, "", true, false)
	if found.is_empty():
		return
	var n: Node = found[0]
	while n != null and not n is ScrollContainer:
		n = n.get_parent()
	if n is ScrollContainer:
		n.ensure_control_visible(found[0])

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0] if not args.is_empty() else OS.get_user_data_dir()
	get_window().size = Vector2i(1600, 900)
	await _frames(5)
	var ce = load("res://scenes/characters.tscn").instantiate()
	add_child(ce)
	await _frames(6)
	ce._new_char()
	ce.ch.classes = [{"id": "cleric", "level": 1, "subclass": "life"}]
	ce.ch.alignment = "lg"
	ce.ch.deity = "the Spider Queen"
	ce._rebuild()
	await _frames(4)
	_show(ce, "DeityNote")
	await _frames(4)
	await _shot(dir, "deity_warning")
	ce.ch.deity = "the Dawnfather"
	ce._rebuild()
	await _frames(4)
	_show(ce, "DeityNote")
	await _frames(4)
	await _shot(dir, "deity_kindred")
	get_tree().quit()
