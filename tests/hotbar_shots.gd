extends Node
## Screenshots for polish chat 2 (a smaller hotbar): a level-2 rogue's bar in a fight (one Dash with its ▾), the ▾
## menu, the More fold open, the Shove question, the Options tab, and the classic bar for comparison. Into the folder
## given as the first user arg.
## Needs a real window: Godot --path . res://tests/hotbar_shots.tscn -- <folder>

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
	Session.auto_monsters = false
	var ch = Rules.new_character()
	ch.merge({"name": "Pell", "race": "human", "background": "criminal",
		"base_scores": {"str": 10, "dex": 16, "con": 14, "int": 12, "wis": 12, "cha": 12},
		"classes": [{"id": "rogue", "level": 2}], "skills": ["stealth", "perception", "acrobatics", "athletics"],
		"equipment": {"armor": "leather", "shield": false, "weapons": ["shortsword", "shortbow"]}}, true)
	var pid := Session.add_character(ch, 1, Vector2i(8, 7))
	Session.add_monster("goblin", Vector2i(10, 7))
	var b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().create_timer(0.4).timeout
	var eng: CombatEngine = Session.engine
	var hero: Dictionary = eng.C(pid)
	eng.start_combat()
	eng.s.turn = eng.s.order.find(hero.id)
	eng.begin_turn(hero)
	b.control_cid = hero.id
	b.selected_cid = hero.id
	b.hot_more = false
	b._classic = 0
	Session._broadcast([])
	b._refresh_ui()
	b._center_on(hero.id)
	await _snap("hotbar_main", 0.6)
	for nd in b.hotbar.get_children():
		if nd is HBoxContainer and str(nd.get_child(0).text).begins_with("Dash"):
			get_viewport().warp_mouse(nd.get_child(1).get_global_rect().get_center())
			await get_tree().process_frame
			nd.get_child(1).pressed.emit()
	await _snap("hotbar_variant_menu", 0.4)
	await _close_menus(b)
	b._toggle_more()
	await _snap("hotbar_more", 0.4)
	for x in b._hot_buttons():
		if str(x.text).begins_with("Shove"):
			get_viewport().warp_mouse(x.get_global_rect().get_center())
			await get_tree().process_frame
			x.pressed.emit()
	await _snap("hotbar_shove", 0.4)
	await _close_menus(b)
	b.hot_cat = "toggle"
	b._refresh_hotbar()
	await _snap("hotbar_options", 0.4)
	b.hot_cat = "all"
	b._classic = 1
	b._refresh_hotbar()
	await _snap("hotbar_classic", 0.4)
	b._classic = 0
	b.hot_more = false
	get_tree().quit()
