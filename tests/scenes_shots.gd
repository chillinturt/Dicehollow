extends Node
## Screenshots of scenes: the DM's Scenes tab, the Places window (DM and player views) and the map
## generator's light & fog settings and a scene being edited backstage, into the folder given as the first user arg.
## Needs a real window: Godot --path . res://tests/scenes_shots.tscn -- <folder>

var out := ""

func _snap(name: String) -> void:
	await get_tree().create_timer(0.6).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + name + ".png")
	print("shot ", name)

func _gen(terrain: String, nm: String, seed: int) -> Dictionary:
	var st := MapGenerator.defaults_for(terrain)
	st.seed = seed
	var m := MapGenerator.generate(st)
	m.erase("report")
	m.name = nm
	return m

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://"
	get_window().size = Vector2i(1600, 900)
	Session.start_offline("Tester", 26, 18)
	Session.auto_monsters = false
	Session.state.name = "Millbrook"
	Session.add_character(CharacterStore.premades()[0], 1, Vector2i(4, 8))
	Session.add_character(CharacterStore.premades()[1], 1, Vector2i(4, 10))
	Session.request({"type": "dm_scene_add", "map": _gen("forest", "The King's Road", 3)})
	Session.request({"type": "dm_scene_add", "map": _gen("dungeon", "Sunken Crypt", 4)})
	Session.request({"type": "dm_scene_set", "id": Session.scene_order[1], "shown": true})
	var b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	for t in b.dm_tabs.get_tab_count():
		if b.dm_tabs.get_tab_title(t) == "Scenes":
			b.dm_tabs.current_tab = t
	b.scene_sel = Session.scene_order[2]
	b._scene_sig = ""
	b._refresh_scenes()
	await _snap("scenes_tab")
	# Travel to the road (heavy fog), then look at it as a player would.
	Session.request({"type": "dm_scene_go", "id": Session.scene_order[1]})
	await _snap("scenes_arrived")
	b._open_places(Session.scene_order[2])
	await _snap("places_dm")
	b.places_win.close()
	var pv := Session.scene_view(Session.scene_order[1], false)
	b._on_scene_view(pv, true)
	await _snap("places_player")
	b.places_win.close()
	b._open_map_generator()
	for n in b.ui.get_children():
		if n is MapGeneratorPanel:
			var gt: TabContainer = n._find_tabs()
			for t in gt.get_tab_count():
				if gt.get_tab_title(t) == "Environment":
					gt.current_tab = t
	await _snap("generator_light_fog")
	for n in b.ui.get_children():
		if n is MapGeneratorPanel:
			n.close()
	# Backstage: the DM works on the crypt while the party stays on the road.
	Session.request({"type": "dm_scene_edit", "id": Session.scene_order[2]})
	Session.request({"type": "dm_place_monster", "mid": "skeleton", "at": Session.vengine._free_cell_near(Vector2i(12, 8))})
	b.scene_sel = Session.scene_order[2]
	b._scene_sig = ""
	b._refresh_scenes()
	await _snap("scenes_backstage")
	get_tree().quit()
