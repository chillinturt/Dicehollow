extends Node
## Screenshots of the seasons on the ground (Adventure, world generation 8): one lakeside spot in spring, summer,
## autumn and winter, then thin ice broken under a character. Into the folder given as the first user arg.
## Needs a real window: Godot --path . res://tests/season_shots.tscn -- <folder>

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
	var seed := 3
	await _start(seed, "forest")
	var st: Dictionary = Session.state.stream
	# A forest chunk with a lake.
	var spot := Vector2i(1 << 20, 0)
	for rad in range(2, 12):
		for cy in range(-rad, rad + 1):
			for cx in range(-rad, rad + 1):
				if spot.x != 1 << 20 or Adventure.chunk_terrain(st, Vector2i(cx, cy)) != "forest" or Adventure.site_of(st, Vector2i(cx, cy)) != "":
					continue
				var ch := MapStream.chunk(st, cx, cy)
				var n := 0
				for v in ch.cells:
					if v == EngineBase.WATER:
						n += 1
				if n >= 40:
					spot = Vector2i(cx, cy) * MapStream.CHUNK + Vector2i(10, 10)
	if spot.x == 1 << 20:
		print("no lake found")
		get_tree().quit()
		return
	await _jump(spot + Vector2i(0, 12), spot, 0.8)
	var eng: CombatEngine = Session.engine
	GameCalendar.ensure(Session.state)
	var days := GameCalendar.season_days(Session.state)
	var clock0 := int(Session.state.get("clock", 0))
	for sea in [0, 1, 2, 3]:
		# The calendar moves on whole days (same hour) into the season; the Session repaints the ground for it.
		Session.state.clock = clock0 + sea * days * 24 * GameCalendar.HOUR
		Session._season_check(eng.events)
		Session._broadcast([])
		await _snap("season_%s" % ["spring", "summer", "autumn", "winter"][sea], 0.8)
	# Thin ice breaks under someone standing on it.
	var thin := {}
	for o in MapObjects.list(Session.state):
		if str(o.k) == "thin_ice":
			thin = o
			break
	if not thin.is_empty():
		var pcs: Array = eng.all_combatants().filter(func(c): return c.kind == "pc")
		pcs[1].pos = thin.pos
		MapObjects.damage(eng, thin, [{"amount": 20, "type": "fire"}])
		Session._broadcast([])
		b._refresh_ui()
		await _snap("season_ice_broken", 0.8)
	get_tree().quit()
