extends Node
## Screenshots of the raw-material objects: a camp forge, drying rack, alchemist's bench and the gathering nodes
## (ore vein, felled timber, herb patch, clay bank), with the forge's hover tip. Into the folder given as the
## first user arg.
## Needs a real window: Godot --path . res://tests/materials_shots.tscn -- <folder>

var out := ""

func _snap(name: String, wait := 0.0) -> void:
	if wait > 0.0:
		await get_tree().create_timer(wait).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + name + ".png")
	print("shot ", name)

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://"
	get_window().size = Vector2i(1600, 900)
	Session.start_offline("Tester", 24, 16)
	Session.add_character(CharacterStore.premades()[0], 1, Vector2i(5, 6))
	var b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().create_timer(0.4).timeout
	var eng: CombatEngine = Session.engine
	var hero: Dictionary = eng.all_combatants()[0]
	var x := 2
	for k in ["anvil", "hide_rack", "alchemy_bench", "ore_vein", "timber_pile", "herb_patch", "clay_bank"]:
		MapObjects.place(eng, MapObjects.make(k, Vector2i(x, 4), EngineBase.FLOOR, {"loot": {"gear": [{"id": "mat_iron", "qty": 10}]}}))
		x += 2
	b.control_cid = hero.id
	Session._broadcast([])
	b._refresh_ui()
	b._center_on(hero.id)
	await _snap("materials_objects", 0.8)
	var world: Vector2 = (Vector2(2, 4) + Vector2(0.5, 0.5)) * b.stage.CELL
	get_viewport().warp_mouse(b.get_viewport().get_canvas_transform() * world)
	await get_tree().process_frame
	await _snap("materials_forge_tip", 0.6)
	get_tree().quit()
