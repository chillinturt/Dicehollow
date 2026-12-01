extends Node
## Screenshots of the world map (WorldMapPanel): an Adventure party that has walked far enough for the map to
## drop the ground behind it, the window at its usual zoom, zoomed out with a pin, and the 🌍 Map button.
## Into the folder given as the first user arg.
## Needs a real window: Godot --path . res://tests/world_map_shots.tscn -- <folder>

const GAME := "zz world_map_shots (delete me)"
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
	MainMenu._start_adventure(GAME, CharacterStore.premades().slice(0, 3), "classic", "safe")
	if Session.state.in_combat:
		Session.engine.end_combat()
	var b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	b.admin_on = false
	b._apply_panels()
	await get_tree().create_timer(0.4).timeout
	var st: Dictionary = Session.state
	var heroes: Array = Session.engine.all_combatants().filter(func(c): return c.kind == "pc")
	var hero: Dictionary = heroes[0]
	b.control_cid = hero.id
	b.selected_cid = hero.id
	# A long walk east, then south: the map drops the ground behind the party.
	for leg in [[Vector2i(1, 0), 14], [Vector2i(0, 1), 8], [Vector2i(1, 0), 4]]:
		for i in int(leg[1]):
			_clear_monsters()
			var d: Vector2i = leg[0]
			var target: Vector2i = hero.pos + d * 18
			for h in heroes:
				var to := _open_near(st, target + Vector2i(heroes.find(h), 0))
				Session.request({"type": "move", "cid": h.id, "to": to, "free": true})
	_clear_monsters()
	b._refresh_ui()
	b._center_on(hero.id)
	await _snap("world_top_bar", 0.6)
	b._open_world_map()
	await _snap("world_map", 0.8)
	b.world_panel.zoom_step(-2)
	b.world_panel.centre_on(Vector2(b.world_panel.my_square()) * 0.5)
	b.world_panel.pin = Vector2i(40, 25)
	b.world_panel._update_hover()
	b.world_panel.map.queue_redraw()
	await _snap("world_map_zoomed_out_pin", 0.5)
	b.world_win.close()
	b.queue_free()
	Session.leave()
	CharacterStore.delete_campaign(GAME)
	get_tree().quit()

func _clear_monsters() -> void:
	if Session.state.in_combat:
		Session.engine.end_combat()
	for c in Session.engine.all_combatants():
		if c.kind == "monster":
			Session.state.combatants.erase(c.id)

func _open_near(st: Dictionary, p: Vector2i) -> Vector2i:
	p = Vector2i(clampi(p.x, 0, st.w - 1), clampi(p.y, 0, st.h - 1))
	for r in 20:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var q := p + Vector2i(dx, dy)
				if q.x >= 0 and q.y >= 0 and q.x < st.w and q.y < st.h and st.cells[q.y * st.w + q.x] == EngineBase.FLOOR and Session.engine.creature_at(q).is_empty():
					return q
	return p
