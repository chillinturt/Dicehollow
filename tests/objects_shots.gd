extends Node
## Screenshots of interactable objects and an endless map: a generated tavern full of objects, aiming
## "Attack Object" at a weak wall (gold outlines, hover tip), a damaged crate, and an endless forest after it
## has grown. Into the folder given as the first user arg.
## Needs a real window: Godot --path . res://tests/objects_shots.tscn -- <folder>

var out := ""

func _snap(name: String, wait := 0.0) -> void:
	if wait > 0.0:
		await get_tree().create_timer(wait).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + name + ".png")
	print("shot ", name)

func _hover_cell(b, cell: Vector2i) -> void:
	var world: Vector2 = (Vector2(cell) + Vector2(0.5, 0.5)) * b.stage.CELL
	var screen: Vector2 = b.get_viewport().get_canvas_transform() * world
	get_viewport().warp_mouse(screen)
	await get_tree().process_frame
	b._preview_at(cell)

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://"
	get_window().size = Vector2i(1600, 900)
	Session.start_offline("Tester", 24, 16)
	Session.add_character(CharacterStore.premades()[0], 1, Vector2i(5, 5))
	var b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().create_timer(0.4).timeout
	# A hand-made room: every kind of object.
	var eng: CombatEngine = Session.engine
	var hero: Dictionary = eng.all_combatants()[0]
	for y in range(2, 10):
		Session.engine.set_cell(Vector2i(9, y), EngineBase.WALL)
	var x := 2
	for k in MapObjects.PLACEABLE:
		if k in ["weak_wall", "cracked_wall"]:
			continue
		Session.request({"type": "dm_object", "k": k, "at": Vector2i(x, 3)})
		x += 1 if x < 8 else 0
		if x > 8:
			break
	Session.request({"type": "dm_object", "k": "weak_wall", "at": Vector2i(9, 5)})
	Session.request({"type": "dm_object", "k": "cracked_wall", "at": Vector2i(9, 7)})
	Session.request({"type": "dm_object", "k": "chest", "at": Vector2i(3, 7), "locked": true})
	for o in Session.state.objects:
		if o.k == "crate":
			o.hp = 4
	Session.request({"type": "move", "cid": hero.id, "to": Vector2i(8, 5), "free": true})
	b.control_cid = hero.id
	b._refresh_ui()
	b._center_on(hero.id)
	await _snap("objects_room", 0.8)
	for a in eng.get_actions(hero):
		if a.id == "obj_smash":
			b._on_action_pressed(a)
	await _hover_cell(b, Vector2i(9, 5))
	await _snap("objects_aim", 0.4)
	b._cancel_mode()
	await _hover_cell(b, Vector2i(3, 7))
	await _snap("objects_chest_tip", 0.3)
	# Plan chat 9: doors, a secret door and traps, as the DM sees them and as the players do; the ruler, a ping,
	# the DM's door editor and Notes window.
	Session.request({"type": "dm_clear_map"})
	for y in 16:
		for xx in [8, 16]:
			eng.set_cell(Vector2i(xx, y), EngineBase.WALL)
	for xx in range(0, 24):
		eng.set_cell(Vector2i(xx, 9), EngineBase.WALL)
	Session.request({"type": "dm_object", "k": "door", "at": Vector2i(8, 4)})
	Session.request({"type": "dm_object", "k": "iron_door", "at": Vector2i(16, 4), "locked": true, "dc": 18})
	Session.request({"type": "dm_object", "k": "door", "at": Vector2i(4, 9)})
	Session.request({"type": "dm_door", "at": Vector2i(4, 9), "op": "open"})
	Session.request({"type": "dm_object", "k": "secret_door", "at": Vector2i(12, 9), "spot": 25})
	Session.request({"type": "dm_object", "k": "trap", "at": Vector2i(11, 4), "trap": "pit"})
	Session.request({"type": "dm_object", "k": "trap", "at": Vector2i(13, 6), "trap": "darts"})
	Session.request({"type": "dm_object", "k": "trap", "at": Vector2i(5, 12), "trap": "glyph"})
	Session.request({"type": "dm_trap", "at": Vector2i(13, 6), "op": "reveal"})
	hero.passive = 1
	Session.request({"type": "move", "cid": hero.id, "to": Vector2i(10, 5), "free": true})
	b.stage.cam.zoom = Vector2.ONE * 0.75
	b.stage.cam.position = Vector2(12, 7) * b.stage.CELL
	await _snap("doors_traps_dm", 0.6)
	b.fog_preview = true
	b._update_fog()
	b._refresh_ui()
	await _snap("doors_traps_players", 0.4)
	b.fog_preview = false
	b._update_fog()
	await _hover_cell(b, Vector2i(16, 4))
	await _snap("doors_locked_tip", 0.3)
	b._set_mode("ruler")
	b.stage.marks.ruler = [Vector2i(10, 5), Vector2i(14, 2)]
	b.stage.map_view.add_ping(Vector2i(13, 6), Color("#4aa3ff"), "Pat")
	b.stage.map_view.queue_redraw()
	await _snap("ruler_and_ping", 0.5)
	b._cancel_mode()
	b.selected_cid = ""
	b.sel_obj = Vector2i(13, 6)
	b._inspect_key = "~"
	b._refresh_ui()
	await _snap("trap_editor", 0.4)
	b.sel_obj = Vector2i(-1, -1)
	Session.request({"type": "dm_handout", "op": "add", "title": "The letter", "text": "Meet me at midnight by the old well.", "on": false})
	Session.request({"type": "dm_note", "text": "Read aloud: the corridor smells of wet stone.\nThe goblins in room 2 know about the secret door."})
	b._open_notes()
	await _snap("notes_window", 0.5)
	b.notes_panel.tabs.current_tab = 2
	b.notes_panel.show_handout(str(Session.handout_order[-1]))
	await _snap("notes_handouts", 0.4)
	b.notes_win.close()
	# A generated tavern with interactables.
	var tav := MapGenerator.generate({"terrain": "indoor", "interior": "tavern", "seed": 3, "w": 30, "h": 20, "interactables": 1.0, "include_monsters": false})
	Session.request({"type": "dm_load_map", "map": tav})
	b._center_on(hero.id)
	await _snap("objects_tavern", 0.8)
	# An endless forest, after walking east twice.
	var ef := MapGenerator.generate({"terrain": "forest", "seed": 21, "w": 30, "h": 20, "endless": true, "include_monsters": false, "interactables": 0.6})
	Session.request({"type": "dm_load_map", "map": ef})
	for i in 2:
		var tgt := Vector2i(int(Session.state.w) - 3, int(Session.state.h) / 2)
		for r in 6:
			if not Session.engine.blocks_move(tgt):
				break
			tgt += Vector2i(0, 1)
		Session.request({"type": "move", "cid": hero.id, "to": tgt, "free": true})
		await get_tree().create_timer(0.5).timeout
	b.stage.cam.zoom = Vector2.ONE * 0.32
	b.stage.cam.position = Vector2(Session.state.w, Session.state.h) * b.stage.CELL * 0.5
	await _snap("endless_forest", 0.6)
	var town := MapGenerator.generate({"terrain": "town", "seed": 9, "w": 40, "h": 30, "endless": true, "include_monsters": false, "interactables": 0.6})
	Session.request({"type": "dm_load_map", "map": town})
	var tgt2 := Vector2i(int(Session.state.w) - 3, int(Session.state.h) / 2)
	for r in 10:
		if not Session.engine.blocks_move(tgt2):
			break
		tgt2 += Vector2i(0, 1)
	Session.request({"type": "move", "cid": hero.id, "to": tgt2, "free": true})
	await get_tree().create_timer(0.5).timeout
	b.stage.cam.zoom = Vector2.ONE * 0.3
	b.stage.cam.position = Vector2(Session.state.w, Session.state.h) * b.stage.CELL * 0.5
	await _snap("endless_town", 0.6)
	var cave := MapGenerator.generate({"terrain": "cave", "seed": 8, "w": 30, "h": 20, "endless": true, "include_monsters": false, "interactables": 0.6})
	Session.request({"type": "dm_load_map", "map": cave})
	await get_tree().create_timer(0.5).timeout
	b.stage.cam.zoom = Vector2.ONE * 0.35
	b.stage.cam.position = Vector2(Session.state.w, Session.state.h) * b.stage.CELL * 0.5
	await _snap("endless_cave", 0.6)
	Session.leave()
	get_tree().quit()
