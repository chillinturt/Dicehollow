extends Node
## Screenshots of the Feywild (Adventure world generation 10, Feywild): a fairy ring in the world and its 💬 window,
## the Feywild beside it (the same land, brighter), a twilight region with its glowing flowers, a town of each fey
## people (an eladrin court with its moon-gate first), a unicorn's glade, a hag's market and the 🌍 Map there. Into
## the folder given as the first user arg.
## Needs a real window: Godot --path . res://tests/feywild_shots.tscn -- <folder>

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

func _start(seed: int) -> void:
	Session.start_offline("Tester", 20, 12)
	for i in 4:
		Session.add_character(CharacterStore.premades()[i], 1)
	Session.auto_monsters = false
	Session.request({"type": "dm_load_map", "map": MapGenerator.generate(_settings(seed))})
	b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().create_timer(0.3).timeout

func _quiet() -> void:
	var eng: CombatEngine = Session.engine
	if Session.state.in_combat:
		eng.end_combat()
	for c in eng.all_combatants().duplicate():
		if c.kind == "monster":
			Session._remove_creature(c)

func _jump(wp: Vector2i, look: Vector2i, zoom := 1.0) -> void:
	var eng: CombatEngine = Session.engine
	var res: Dictionary = MapStream.relocate(eng, wp)
	Session._stream_apply(res, eng.events, true)
	_quiet()
	_look(look, zoom)

func _look(look: Vector2i, zoom := 1.0) -> void:
	_quiet()
	Session._broadcast([])
	var pcs: Array = Session.engine.all_combatants().filter(func(c): return c.kind == "pc")
	b.control_cid = pcs[0].id
	b.selected_cid = pcs[0].id
	b._refresh_ui()
	var st: Dictionary = Session.state.stream
	var local := look - Vector2i(int(st.ox), int(st.oy))
	b.stage.cam.zoom = Vector2(zoom, zoom)
	b.stage.cam.position = (Vector2(local) + Vector2(0.5, 0.5)) * b.stage.CELL + Vector2(180, 60) / b.stage.cam.zoom

func _site_near(st: Dictionary, from: Vector2i, kind: String) -> Dictionary:
	var best := {}
	var c0 := Adventure._chunk_of(Vector2(from))
	for dy in range(-30, 31):
		for dx in range(-30, 31):
			var s := Sites.at_chunk(st, c0 + Vector2i(dx, dy))
			if str(s.get("kind", "")) == kind and (best.is_empty() or Sites.center(s).distance_to(Vector2(from)) < Sites.center(best).distance_to(Vector2(from))):
				best = s
	return best

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://"
	get_window().size = Vector2i(1600, 900)
	await _start(4)
	var st: Dictionary = Session.state.stream
	var home := Adventure._home(st)
	var ring := {}
	for x in Realms.crossings_near(st, home, 5):
		if str(x.key).begins_with("f:") and (ring.is_empty() or Vector2(x.cell).distance_to(home) < Vector2(ring.cell).distance_to(home)):
			ring = x
	if ring.is_empty():
		print("no fairy ring found")
		get_tree().quit()
		return
	var cell: Vector2i = ring.cell
	await _jump(cell + Vector2i(0, 3), cell)
	await _snap("fey_ring_world", 1.0)
	var o := {}
	for ob in MapObjects.list(Session.state):
		if str(ob.get("cross", "")) == str(ring.key):
			o = ob
	var pcs: Array = Session.engine.all_combatants().filter(func(c): return c.kind == "pc")
	if not o.is_empty():
		b._open_talk(pcs[0].id, str(o.nid))
		await _snap("fey_ring_talk", 0.6)
		if is_instance_valid(b.talk_win):
			b.talk_win.close()
		Session.state.fey_warp = false
		Session.request({"type": "site_use", "cid": pcs[0].id, "npc": str(o.nid), "act": "cross"})
	_look(cell)
	await _snap("fey_beside", 1.0)
	# A twilight region, lit by its flowers.
	var r0 := Adventure._region_of(Adventure._chunk_of(Vector2(cell)))
	var tw := Vector2i(-9999, 0)
	for rad in range(0, 6):
		for ry in range(-rad, rad + 1):
			for rx in range(-rad, rad + 1):
				if tw.x == -9999 and Feywild.twilight_region(st, r0 + Vector2i(rx, ry)) and Adventure.region_town(st, r0 + Vector2i(rx, ry)) == Adventure.NO_TOWN:
					tw = (r0 + Vector2i(rx, ry)) * Adventure.REGION * MapStream.CHUNK + Vector2i.ONE * Adventure.REGION * MapStream.CHUNK / 2
	if tw.x != -9999:
		await _jump(tw, tw, 0.75)
		Session.state.light = "dim"
		Session._broadcast([])
		await _snap("fey_twilight", 1.0)
		Session.state.light = "bright"
	# A town of each people, the court first.
	var done := {}
	for rad in range(0, 7):
		for ry in range(-rad, rad + 1):
			for rx in range(-rad, rad + 1):
				if maxi(absi(rx), absi(ry)) != rad:
					continue
				var t := Adventure.region_town(st, r0 + Vector2i(rx, ry))
				if t == Adventure.NO_TOWN:
					continue
				var pp := Adventure.town_people(st, t)
				if done.has(pp):
					continue
				done[pp] = true
				var mid: Vector2i = (t + Vector2i.ONE) * MapStream.CHUNK
				print("%s: %s (%s)" % [pp, Adventure.town_name(st, t), Adventure.town_size(st, t)])
				await _jump(mid, mid, 0.75)
				await _snap("fey_town_" + pp, 1.0)
	for kind in ["unicorn", "hag_market"]:
		var s := _site_near(st, cell, kind)
		if s.is_empty():
			continue
		var c := Vector2i(Sites.center(s))
		await _jump(c + Vector2i(0, 4), c, 1.0)
		await _snap("fey_site_" + kind, 1.0)
	b._open_world_map()
	await _snap("fey_world_map", 0.8)
	get_tree().quit()
