extends Node
## Screenshots of the realms below (Adventure world generation 9, Realms): a way down on the surface and its 💬
## window, the Upper Underdark at the foot of the stair (dark, with what glows), the same lit to show the ground,
## a city of each Underdark people, the deep stairs and the Lower Underdark, and the 🌍 Map below. Into the folder
## given as the first user arg.
## Needs a real window: Godot --path . res://tests/realm_shots.tscn -- <folder>

var out := ""
var b = null

func _snap(name: String, wait := 0.0) -> void:
	if wait > 0.0:
		await get_tree().create_timer(wait).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + name + ".png")
	print("shot ", name)

func _settings(seed: int, terrain := "mountain") -> Dictionary:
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

## Move the party to world cell `wp` (in the realm it is in), the camera on world cell `look`.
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

func _nearest(st: Dictionary, from: Vector2, here: String, prefix: String) -> Dictionary:
	var best := {}
	for x in Realms.crossings_near(st, from, 4):
		if str(x.here) == here and str(x.key).begins_with(prefix) and (best.is_empty() or Vector2(x.cell).distance_to(from) < Vector2(best.cell).distance_to(from)):
			best = x
	return best

func _cross(nid: String) -> void:
	_quiet()
	var pcs: Array = Session.engine.all_combatants().filter(func(c): return c.kind == "pc")
	Session.request({"type": "site_use", "cid": pcs[0].id, "npc": nid, "act": "cross"})
	_quiet()

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://"
	get_window().size = Vector2i(1600, 900)
	await _start(4)
	var st: Dictionary = Session.state.stream
	var home := Adventure._home(st)
	var down := _nearest(st, home, "upper", "d:")
	if down.is_empty():
		print("no way down found")
		get_tree().quit()
		return
	var cell: Vector2i = down.cell
	await _jump(cell + Vector2i(0, 3), cell)
	await _snap("realm_way_down", 1.0)
	var o := Quests.npc_by_nid(Session.state, "x%s:descent" % str(down.key))
	var pcs: Array = Session.engine.all_combatants().filter(func(c): return c.kind == "pc")
	if not o.is_empty():
		b._open_talk(pcs[0].id, str(o.nid))
		await _snap("realm_way_down_talk", 0.6)
		if is_instance_valid(b.talk_win):
			b.talk_win.close()
	_cross("x%s:descent" % str(down.key))
	_look(cell)
	await _snap("realm_upper_dark", 1.0)
	Session.state.light = "bright"
	Session._broadcast([])
	await _snap("realm_upper_lit", 0.6)
	# A city of each people, nearest first.
	var done := {}
	for rad in range(0, 7):
		for ry in range(-rad, rad + 1):
			for rx in range(-rad, rad + 1):
				if maxi(absi(rx), absi(ry)) != rad:
					continue
				var t := Adventure.region_town(st, Adventure._region_of(Adventure._chunk_of(Vector2(cell))) + Vector2i(rx, ry))
				if t == Adventure.NO_TOWN:
					continue
				var pp := Adventure.town_people(st, t)
				if done.has(pp):
					continue
				done[pp] = true
				var mid: Vector2i = (t + Vector2i.ONE) * MapStream.CHUNK
				print("%s: %s (%s)" % [pp, Adventure.town_name(st, t), Adventure.town_size(st, t)])
				await _jump(mid, mid, 0.75)
				await _snap("realm_city_" + pp, 1.0)
	# The deep stairs, and the Lower Underdark below them.
	var deep := _nearest(st, Vector2(cell), "upper", "s:")
	if not deep.is_empty():
		var dc: Vector2i = deep.cell
		await _jump(dc + Vector2i(0, 3), dc)
		await _snap("realm_deep_stairs", 1.0)
		_cross("x%s:descent" % str(deep.key))
		Session.state.light = "bright"
		_look(dc + Vector2i(6, 0), 0.75)
		await _snap("realm_lower_lit", 1.0)
		b._open_world_map()
		await _snap("realm_world_map", 0.8)
	get_tree().quit()
