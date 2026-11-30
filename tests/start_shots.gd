extends Node
## Screenshots of the Adventure starts: the town square, the ambush on the road, the cave mouth with its gnome
## (and the gnome's job), and the goblin camp. Into the folder given as the first user arg.
## Needs a real window: Godot --path . res://tests/start_shots.tscn -- <folder>

var out := ""

func _snap(name: String, wait := 0.0) -> void:
	if wait > 0.0:
		await get_tree().create_timer(wait).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + name + ".png")
	print("shot ", name)

func _open_near(st: Dictionary, p: Vector2i) -> Vector2i:
	for r in 30:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var q := p + Vector2i(dx, dy)
				if q.x >= 0 and q.y >= 0 and q.x < st.w and q.y < st.h and st.cells[q.y * st.w + q.x] == EngineBase.FLOOR and Session.engine.creature_at(q).is_empty():
					return q
	return p

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://"
	get_window().size = Vector2i(1600, 900)
	for kind in Adventure.START_PICKS:
		Session.start_offline("Tester", 20, 12)
		for i in 4:
			Session.add_character(CharacterStore.premades()[i], 1)
		Session.auto_monsters = false
		var m := MapGenerator.generate({"terrain": "forest", "seed": 21, "w": 40, "h": 30, "adventure": true, "adventure_start": kind,
			"include_monsters": false, "light": "bright", "fog": "off"})
		Session.request({"type": "dm_load_map", "map": m})
		var b = load("res://scenes/battle.tscn").instantiate()
		add_child(b)
		await get_tree().create_timer(0.4).timeout
		var st: Dictionary = Session.state
		var eng: CombatEngine = Session.engine
		var pcs: Array = eng.all_combatants().filter(func(c): return c.kind == "pc")
		var hero: Dictionary = pcs[0]
		b.control_cid = hero.id
		b.selected_cid = hero.id
		b._refresh_ui()
		b._center_on(hero.id)
		await _snap("start_%s" % kind, 0.8)
		if kind == "wild":
			var g := Quests.npc_by_nid(st, "s:gnome")
			if not g.is_empty():
				hero.pos = _open_near(st, g.pos + Vector2i(0, 1))
				b._refresh_ui()
				b._center_on(hero.id)
				b._open_talk(hero.id, "s:gnome")
				await _snap("start_wild_gnome", 0.6)
				b.talk_win.close()
		if kind == "camp":
			# Walk most of the way there (the camp comes onto the map) and look.
			for i in 10:
				var goal := Adventure.site_center(st.stream) - Vector2i(int(st.stream.ox), int(st.stream.oy))
				if hero.pos.distance_to(goal) < 14:
					break
				var step: Vector2i = hero.pos + (goal - hero.pos).clamp(Vector2i(-6, -6), Vector2i(6, 6))
				Session.request({"type": "move", "cid": hero.id, "to": _open_near(st, step), "free": true})
				if st.in_combat:
					eng.end_combat()
			b._refresh_ui()
			b._center_on(hero.id)
			await _snap("start_camp_near", 0.8)
		b.queue_free()
		await get_tree().create_timer(0.2).timeout
	get_tree().quit()
