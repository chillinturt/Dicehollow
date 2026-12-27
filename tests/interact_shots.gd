extends Node
## Screenshots for polish chat 1 (one verb per object): the right-click list on a chest, the locked prompt, the
## loot window with Take all, and the hotbar without the object buttons. Into the folder given as the first user arg.
## Needs a real window: Godot --path . res://tests/interact_shots.tscn -- <folder>

var out := ""

func _snap(name: String, wait := 0.0) -> void:
	if wait > 0.0:
		await get_tree().create_timer(wait).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + name + ".png")
	print("shot ", name)

func _close_menus(b: Node) -> void:
	for n in b.ui.get_children():
		if n is PopupMenu:
			n.queue_free()
	await get_tree().process_frame

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://"
	get_window().size = Vector2i(1600, 900)
	Session.start_offline("Tester", 24, 16)
	Session.add_character(CharacterStore.premades()[0], 1, Vector2i(8, 7))
	var b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().create_timer(0.4).timeout
	var eng: CombatEngine = Session.engine
	var hero: Dictionary = eng.all_combatants()[0]
	var ch := MapObjects.place(eng, MapObjects.make("chest", Vector2i(9, 7), EngineBase.FLOOR, {"loot": {"gp": 42, "sp": 15, "items": ["longsword"], "gear": [{"id": "potion_healing", "qty": 2}]}}))
	MapObjects.place(eng, MapObjects.make("chest", Vector2i(8, 8), EngineBase.FLOOR, {"locked": true, "dc": 15, "loot": {"gp": 10}}))
	b.control_cid = hero.id
	b.selected_cid = hero.id
	Session._broadcast([])
	b._refresh_ui()
	b._center_on(hero.id)
	await get_tree().create_timer(0.6).timeout
	var tr: Transform2D = b.get_viewport().get_canvas_transform()
	var at := func(cell: Vector2i) -> Vector2: return tr * ((Vector2(cell) + Vector2(0.5, 0.5)) * b.stage.CELL)
	get_viewport().warp_mouse(at.call(Vector2i(9, 7)))
	await get_tree().process_frame
	b._thing_menu(Vector2i(9, 7))
	await _snap("interact_menu", 0.4)
	await _close_menus(b)
	get_viewport().warp_mouse(at.call(Vector2i(8, 8)))
	b._on_left_click(Vector2i(8, 8), false, false)
	await _snap("interact_locked", 0.4)
	await _close_menus(b)
	b._on_left_click(Vector2i(9, 7), false, false)
	await get_tree().create_timer(0.3).timeout
	b._refresh_gear_windows()
	await _snap("interact_loot", 0.5)
	get_tree().quit()
