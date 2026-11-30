extends Node
## Screenshots of NPCs and quests: the party walks into the first town of an Adventure map (its people with !
## over their heads, the bounty board), reads the board, talks to the farmer, takes the job on, the quest log,
## and the DM's NPC editor. Into the folder given as the first user arg.
## Needs a real window: Godot --path . res://tests/quest_shots.tscn -- <folder>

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
	Session.start_offline("Tester", 20, 12)
	Session.add_character(CharacterStore.premades()[0], 1)
	Session.add_character(CharacterStore.premades()[1], 1)
	var m := MapGenerator.generate({"terrain": "forest", "seed": 21, "w": 40, "h": 30, "adventure": true, "include_monsters": false, "light": "bright", "fog": "off", "endless_foes": 0.0})
	Session.request({"type": "dm_load_map", "map": m})
	var b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().create_timer(0.4).timeout
	var st: Dictionary = Session.state
	var eng: CombatEngine = Session.engine
	var pcs: Array = eng.all_combatants().filter(func(c): return c.kind == "pc")
	var hero: Dictionary = pcs[0]
	var t0 := Adventure.first_town(st.stream)
	# Walk to the town square (the map grows as we go).
	for i in 12:
		var goal := t0 * MapStream.CHUNK + Vector2i(MapStream.CHUNK - 3, MapStream.CHUNK - 3) - Vector2i(int(st.stream.ox), int(st.stream.oy))
		var step: Vector2i = hero.pos + (goal - hero.pos).clamp(Vector2i(-15, -15), Vector2i(15, 15))
		if st.in_combat:
			eng.end_combat()
		Session.request({"type": "move", "cid": hero.id, "to": _open_near(st, step), "free": true})
		Session.request({"type": "move", "cid": pcs[1].id, "to": _open_near(st, hero.pos + Vector2i(-1, 1)), "free": true})
		if hero.pos.distance_to(goal) < 3:
			break
	for c in eng.all_combatants():
		if c.kind != "pc":
			st.combatants.erase(c.id)
	pcs[1].pos = _open_near(st, hero.pos + Vector2i(-1, 1))
	var board: Dictionary = {}
	var farmer: Dictionary = {}
	for o in MapObjects.list(st):
		if str(o.get("role", "")) == "board":
			board = o
		elif str(o.get("role", "")) == "farmer":
			farmer = o
	print("npcs on map: ", MapObjects.list(st).filter(func(o): return Quests.is_npc(o)).map(func(o): return Quests.npc_heading(o)))
	if not board.is_empty():
		hero.pos = _open_near(st, board.pos + Vector2i(0, 1))
	b.control_cid = hero.id
	b.selected_cid = hero.id
	b._refresh_ui()
	b._center_on(hero.id)
	await _snap("quest_town", 0.8)
	if not board.is_empty():
		b._open_talk(hero.id, str(board.nid))
		await _snap("quest_board", 0.5)
		b.talk_win.close()
	if not farmer.is_empty():
		hero.pos = _open_near(st, farmer.pos + Vector2i(1, 0))
		b._refresh_ui()
		b._center_on(hero.id)
		b._open_talk(hero.id, str(farmer.nid))
		await _snap("quest_farmer", 0.5)
		var offs := Quests.offers(st, str(farmer.nid))
		if not offs.is_empty():
			Session.request({"type": "quest_accept", "cid": hero.id, "qid": str(offs[0].id), "npc": str(farmer.nid)})
		b.talk_win.close()
		b._open_quests()
		await _snap("quest_log", 0.5)
		b.quest_win.close()
		b.selected_cid = ""
		b.sel_obj = farmer.pos
		b._inspect_key = "~"
		b._refresh_ui()
		await _snap("quest_npc_editor", 0.5)
	get_tree().quit()

func _open_near(st: Dictionary, p: Vector2i) -> Vector2i:
	for r in 30:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var q := p + Vector2i(dx, dy)
				if q.x >= 1 and q.y >= 1 and q.x < st.w - 1 and q.y < st.h - 1 and st.cells[q.y * st.w + q.x] == EngineBase.FLOOR \
						and Session.engine.creature_at(q).is_empty() and MapObjects.at(st, q).is_empty():
					return q
	return p
