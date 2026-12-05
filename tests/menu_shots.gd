extends Node
## Screenshots of the front door (polish chat 3): the main menu, Pick your hero (with Adventure options open),
## Play with friends, Characters, Options, Bring a party, and the solo battle screen's View menu. Desktop
## 1600x900 and a narrow 1000x620 window. Into the folder given as the first user arg.
## Needs a real window: Godot --path . res://tests/menu_shots.tscn -- <folder>

const GAME := "zz menu_shots (delete me)"
var out := ""

func _snap(name: String, wait := 0.3) -> void:
	if wait > 0.0:
		await get_tree().create_timer(wait).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + name + ".png")
	print("shot ", name)

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://"
	UIKit.sections_override = -1
	for sz in [Vector2i(1600, 900), Vector2i(1000, 620)]:
		get_window().size = sz
		var tag := "" if sz.x == 1600 else "_narrow"
		var mm = load("res://scenes/main_menu.tscn").instantiate()
		add_child(mm)
		await _snap("menu_welcome" + tag, 0.4)
		mm._show_new_adventure()
		await _snap("menu_new_adventure" + tag)
		mm.new_cards[2].pressed.emit()
		for b in mm.right.find_children("*", "Button", true, false):
			if b.has_meta("section_key") and str(b.get_meta("section_key")) == "menu.adv_options" and not b.get_meta("section_body").visible:
				b.emit_signal("pressed")
		await _snap("menu_new_adventure_options" + tag)
		for b in mm.right.find_children("*", "Button", true, false):
			if b.has_meta("section_key") and str(b.get_meta("section_key")) == "menu.adv_options":
				b.emit_signal("pressed")
		if tag == "":
			mm._show_friends()
			await _snap("menu_friends")
			mm._show_characters()
			await _snap("menu_characters")
			mm._show_options()
			await _snap("menu_options")
			mm._show_party()
			await _snap("menu_party")
		mm.queue_free()
		await get_tree().create_timer(0.2).timeout
	# The solo battle screen: Journal button, dice line, the View menu with Advanced.
	get_window().size = Vector2i(1600, 900)
	CharacterStore.delete_campaign(GAME)
	var MainMenu = load("res://scripts/ui/main_menu.gd")
	MainMenu._start_adventure(GAME, MainMenu.starter_party(CharacterStore.starters(), 0, "Torva Ironhand"), "town", "safe")
	var b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	if b.admin_on:
		b._set_admin(false)
	await get_tree().create_timer(0.5).timeout
	var hero: Dictionary = Session.engine.all_combatants().filter(func(c): return c.kind == "pc")[0]
	b.control_cid = hero.id
	b.selected_cid = hero.id
	b._refresh_ui()
	b._center_on(hero.id)
	await _snap("menu_solo_battle", 0.8)
	var pm: PopupMenu = b.view_menu.get_popup()
	pm.popup(Rect2i(Vector2i(b.view_menu.global_position) + Vector2i(0, 36), Vector2i.ZERO))
	await _snap("menu_solo_view_menu", 0.4)
	pm.hide()
	b.queue_free()
	Session.leave()
	CharacterStore.delete_campaign(GAME)
	UIKit.sections_override = -1
	get_tree().quit()
