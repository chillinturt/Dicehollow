extends Node
## Screenshots of light and darkness (Lighting) into the folder given as the first user arg.
## Needs a real window: Godot --path . res://tests/light_shots.tscn -- <folder>

var out := ""

func _snap(name: String) -> void:
	await get_tree().create_timer(0.6).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + name + ".png")
	print("shot ", name)

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://"
	get_window().size = Vector2i(1600, 900)
	Session.start_offline("Tester", 26, 18)
	var eng: CombatEngine = Session.engine
	for y in 18:
		if y != 8:
			eng.set_cell(Vector2i(12, y), EngineBase.WALL)
	var ch: Dictionary = CharacterStore.premades()[0]
	Session.add_character(ch, 1, Vector2i(4, 8))
	Session.add_monster("goblin", Vector2i(9, 6))
	Session.add_monster("goblin", Vector2i(18, 10))
	var pc: Dictionary = Session.state.combatants.values().filter(func(o): return o.kind == "pc")[0]
	pc.senses = ""
	Session.request({"type": "dm_light", "light": "dark"})
	var b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	b.dm_tabs.current_tab = 2
	b.stage.cam.position = Vector2(13, 9) * 64 + Vector2(160, 40)
	b.stage.cam.zoom = Vector2.ONE * 0.7
	b._update_fog()
	await _snap("light_dark")
	eng.add_effect(pc, {"name": "Torch (lit)", "src": pc.id, "light_uid": "t1", "light_ft": 40, "light_bright": 20, "light_id": "torch", "rounds": 600, "tick_cid": pc.id})
	Session.request({"type": "dm_fog", "mode": "soft", "range": 0})
	b._update_fog()
	b._refresh_ui()
	await _snap("light_torch")
	Session.request({"type": "dm_light", "light": "dim"})
	b._update_fog()
	await _snap("light_dim")
	get_tree().quit()
