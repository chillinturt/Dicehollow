extends Node
## Screenshots of travelling by road (Adventure): the 🛣 Travel menu in a town with towns the party has been to,
## and the arrival at the far town's edge. Into the folder given as the first user arg.
## Needs a real window: Godot --path . res://tests/travel_shots.tscn -- <folder>

var out := ""
var b = null

func _snap(name: String, wait := 0.0) -> void:
	if wait > 0.0:
		await get_tree().create_timer(wait).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + name + ".png")
	print("shot ", name)

func _settings(seed: int, terrain := "forest") -> Dictionary:
	return {"terrain": terrain, "seed": seed, "w": 60, "h": 40, "adventure": true, "adventure_start": "classic",
		"include_monsters": false, "light": "bright", "fog": "off", "endless_max": 140,
		"party": [{"level": 3}, {"level": 3}, {"level": 3}, {"level": 3}]}

## A fresh game on world `seed`, with the battle screen up.
func _start(seed: int, terrain := "forest") -> void:
	if b != null and is_instance_valid(b):
		b.queue_free()
		await get_tree().create_timer(0.2).timeout
	Session.start_offline("Tester", 20, 12)
	for i in 4:
		Session.add_character(CharacterStore.premades()[i], 1)
	Session.auto_monsters = false
	Session.request({"type": "dm_load_map", "map": MapGenerator.generate(_settings(seed, terrain))})
	b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().create_timer(0.3).timeout

## The party moves to world cell `wp` (the map is made anew round it), quiet ground, the camera on world cell `look`.
func _jump(wp: Vector2i, look: Vector2i, zoom := 1.0) -> void:
	var eng: CombatEngine = Session.engine
	var res: Dictionary = MapStream.relocate(eng, wp)
	Session._stream_apply(res, eng.events, true)
	for c in eng.all_combatants().duplicate():
		if c.kind == "monster":
			Session._remove_creature(c)
	if Session.state.in_combat:
		eng.end_combat()
	Session._broadcast([])
	var pcs: Array = eng.all_combatants().filter(func(c): return c.kind == "pc")
	b.control_cid = pcs[0].id
	b.selected_cid = pcs[0].id
	b._refresh_ui()
	var st: Dictionary = Session.state.stream
	var local := look - Vector2i(int(st.ox), int(st.oy))
	b.stage.cam.zoom = Vector2(zoom, zoom)
	b.stage.cam.position = (Vector2(local) + Vector2(0.5, 0.5)) * b.stage.CELL + Vector2(180, 60) / b.stage.cam.zoom

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://"
	get_window().size = Vector2i(1600, 900)
	await _start(5, "forest")
	var st: Dictionary = Session.state.stream
	var t0 := Adventure.first_town(st)
	var links: Array = Adventure.town_links(st, t0)
	for t in links:
		Adventure.visit(st, t)
		for t2 in Adventure.town_links(st, t):
			Adventure.visit(st, t2)
	var tc := t0 * MapStream.CHUNK + Vector2i(MapStream.CHUNK, MapStream.CHUNK)
	await _jump(tc, tc)
	var pcs: Array = Session.engine.all_combatants().filter(func(c): return c.kind == "pc")
	b._refresh_ui()
	await _snap("travel_button", 0.6)
	b._travel_menu(pcs[0].id)
	await _snap("travel_menu", 0.6)
	var opts: Array = Adventure.travel_options(st, Adventure.travel_origin(Session.state, pcs[0]))
	if not opts.is_empty():
		Session.request({"type": "road_travel", "cid": pcs[0].id, "to": str(opts[opts.size() - 1].key)})
		b._refresh_ui()
		var p: Vector2i = pcs[0].pos
		b.stage.cam.position = (Vector2(p) + Vector2(0.5, 0.5)) * b.stage.CELL + Vector2(180, 60) / b.stage.cam.zoom
		await _snap("travel_arrived", 1.0)
	get_tree().quit()
