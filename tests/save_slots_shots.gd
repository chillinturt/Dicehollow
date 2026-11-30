extends Node
## Screenshots of save slots and the solo adventure's player view: the main menu's Adventure screen with a
## saved adventure, its slots window, the game in player view with the 💾 Saves window, and Admin mode with
## the DM tools search. Into the folder given as the first user arg.
## Needs a real window: Godot --path . res://tests/save_slots_shots.tscn -- <folder>

const GAME := "zz save_slots_shots (delete me)"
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
	CharacterStore.delete_campaign(GAME)
	var MainMenu = load("res://scripts/ui/main_menu.gd")
	MainMenu._start_adventure(GAME, CharacterStore.premades().slice(0, 3), "town", "safe")
	Session.save_slot(1, "in town")
	Session.save_slot(3)
	# The game in player view.
	var b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	b.admin_on = false
	b.fog_preview = true
	b._apply_panels()
	await get_tree().create_timer(0.4).timeout
	var hero: Dictionary = Session.engine.all_combatants().filter(func(c): return c.kind == "pc")[0]
	b.control_cid = hero.id
	b.selected_cid = hero.id
	b._refresh_ui()
	b._center_on(hero.id)
	await _snap("slots_player_view", 0.8)
	b._open_saves()
	await _snap("slots_saves_window", 0.5)
	b.saves_win.close()
	b._set_admin(true)
	b.dm_search.text = "rest"
	b._on_dm_search("rest")
	await _snap("slots_admin_search", 0.5)
	b.dm_search.text = ""
	b._on_dm_search("")
	b._set_admin(false)
	b.queue_free()
	Session.leave()
	await get_tree().create_timer(0.2).timeout
	# The main menu's Adventure screen.
	var mm = load("res://scenes/main_menu.tscn").instantiate()
	add_child(mm)
	await get_tree().create_timer(0.3).timeout
	mm._show_adventure()
	await _snap("slots_menu", 0.5)
	mm._show_adventure_slots(GAME)
	await _snap("slots_menu_window", 0.5)
	mm.queue_free()
	CharacterStore.delete_campaign(GAME)
	get_tree().quit()
