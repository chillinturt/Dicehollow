extends Node
## Screenshots of landmarks (Adventure, world generation 8): each kind from above, the log line when the party makes
## one out, the 🌍 Map marking them, and an innkeeper's talk of one. Into the folder given as the first user arg.
## Needs a real window: Godot --path . res://tests/landmark_shots.tscn -- <folder> [kind ...]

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

func _find(kind: String) -> Array:
	for seed in range(1, 160):
		var terr: String = ["forest", "mountain", "swamp", "arctic", "graveyard"][seed % 5]
		var st: Dictionary = MapGenerator.generate(_settings(seed, terr)).stream
		for l in Landmarks.near(st, Adventure._chunk_of(Adventure._home(st)), 1):
			if str(l.kind) == kind:
				return [seed, terr, l]
	return []

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://"
	var kinds: Array = args.slice(1) if args.size() > 1 else Landmarks.KINDS.keys()
	get_window().size = Vector2i(1600, 900)
	var first := true
	for kind in kinds:
		var f := _find(kind)
		if f.is_empty():
			print("no %s found" % kind)
			continue
		await _start(int(f[0]), str(f[1]))
		var l: Dictionary = f[2]
		var c := Landmarks.center(l)
		print("%s: %s, seed %d" % [kind, str(l.name), int(f[0])])
		await _jump(c, c, 0.55)
		await _snap("landmark_%s" % kind, 1.0)
		if first:
			first = false
			Session.state.log.clear()
			for line in Landmarks.tick(Session.engine):
				Session.engine.log_line(str(line))
			for g in Landmarks.near(Session.state.stream, Adventure._chunk_of(Vector2(c)), 1):
				Landmarks.spotted(Session.state.stream)[str(g.key)] = true
			b._open_world_map()
			await get_tree().create_timer(0.6).timeout
			await _snap("landmark_world_map", 0.4)
			if b.get("world_win") != null and is_instance_valid(b.world_win):
				b.world_win.close()
	get_tree().quit()
