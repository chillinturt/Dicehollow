extends Node
## Pictures of the 3D view's landmarks, realms and seasons (3D plan chat 11): each landmark from afar, from its foot and
## with the party in it; the Underdark, dark and lit; the Feywild by day and in a twilight region; one lakeside in all
## four seasons. Into the folder given as the first user arg; the parts wanted (landmarks, under, fey, seasons, or a
## landmark's kind) may follow.
## Needs a real window: Godot --path . res://tests/landmarks3d_shots.tscn -- <folder> [part ...]

var out := ""
var b = null

func _snap(name: String, wait := 0.6) -> void:
	await get_tree().create_timer(wait).timeout
	while b.stage.is_3d() and b.stage.world.busy():
		await get_tree().process_frame
	b.hud.visible = false
	await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + name + ".png")
	print("shot ", name)

static func settings(seed: int, terrain := "forest") -> Dictionary:
	return {"terrain": terrain, "seed": seed, "w": 60, "h": 40, "adventure": true, "adventure_start": "classic",
		"include_monsters": false, "light": "bright", "fog": "off", "endless_max": 140,
		"party": [{"level": 3}, {"level": 3}, {"level": 3}, {"level": 3}]}

## A fresh game on world `seed`, the battle screen up in 3D.
func _start(seed: int, terrain := "forest") -> void:
	if b != null and is_instance_valid(b):
		b.queue_free()
		await get_tree().create_timer(0.2).timeout
	Session.start_offline("Tester", 20, 12)
	for i in 4:
		Session.add_character(CharacterStore.premades()[i], 1)
	Session.auto_monsters = false
	Session.request({"type": "dm_load_map", "map": MapGenerator.generate(settings(seed, terrain))})
	b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().process_frame
	b._map_only(true)
	b._set_view_3d(true, false)

static func quiet() -> void:
	if Session.state.in_combat:
		Session.engine.end_combat()
	for c in Session.engine.all_combatants().duplicate():
		if c.kind == "monster":
			Session._remove_creature(c)

## The party goes to world cell `wp`: the map is made anew round it.
static func jump(wp: Vector2i) -> void:
	var eng: CombatEngine = Session.engine
	var res: Dictionary = MapStream.relocate(eng, wp)
	Session._stream_apply(res, eng.events, true)
	quiet()
	GameCalendar.ensure(Session.state)
	Session._broadcast([])

static func local(wp: Vector2) -> Vector2:
	var st: Dictionary = Session.state.stream
	return wp - Vector2(int(st.ox), int(st.oy))

func _pose(at: Vector2, yaw: float, tilt: float, dist: float) -> void:
	b.stage.yaw = deg_to_rad(yaw)
	b.stage.pitch = deg_to_rad(tilt)
	b.stage.dist = dist
	b.stage.center_on(local(at))

## The nearest landmark of a kind: [seed, terrain, landmark].
static func find(kind: String) -> Array:
	for seed in range(1, 160):
		var terr: String = ["forest", "mountain", "swamp", "arctic", "graveyard"][seed % 5]
		var st: Dictionary = MapGenerator.generate(settings(seed, terr)).stream
		for l in Landmarks.near(st, Adventure._chunk_of(Adventure._home(st)), 1):
			if str(l.kind) == kind:
				return [seed, terr, l]
	return []

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://"
	var parts: Array = args.slice(1) if args.size() > 1 else ["landmarks", "under", "fey", "seasons"]
	get_window().size = Vector2i(1600, 900)
	for kind in Landmarks.KINDS:
		if kind in parts or "landmarks" in parts:
			await _landmark(kind)
	if "under" in parts:
		await _under()
	if "fey" in parts:
		await _fey()
	if "seasons" in parts:
		await _seasons()
	get_tree().quit()

func _landmark(kind: String) -> void:
	var f := find(kind)
	if f.is_empty():
		print("no %s found" % kind)
		return
	await _start(int(f[0]), str(f[1]))
	var l: Dictionary = f[2]
	var c := Vector2(Landmarks.center(l))
	print("%s: %s, seed %d %s" % [kind, str(l.name), int(f[0]), str(f[1])])
	jump(Vector2i(c) + Vector2i(1, 17))
	var tall := float(l.height) / 5.0
	_pose(c + Vector2(-6, -30) * (tall / 36.0) * (1.3 if tall > 60.0 else 1.0), 20, 21, clampf(tall * 2.6, 48.0, 185.0))
	await _snap(kind + "_1_far", 1.2)
	if tall > 60.0:
		_pose(c + Vector2(20, 55), 20, 6, 185.0)
		await _snap(kind + "_1_top")
	_pose(c, -50, 45, 60)
	await _snap(kind + "_2_mid")
	_pose(c + Vector2(1, 15), 10, 30, 22)
	await _snap(kind + "_3_foot")
	jump(Vector2i(c) + Vector2i(0, 9))
	_pose(c + Vector2(0, 7), 0, 52, 20)
	await _snap(kind + "_4_in")
	_pose(c, 160, 52, 34)
	await _snap(kind + "_5_behind")
	print("  built in %.1f ms" % (b.stage.giants.built_usec / 1000.0))

func _cross(nid: String) -> void:
	quiet()
	var pcs: Array = Session.engine.all_combatants().filter(func(c): return c.kind == "pc")
	Session.state.fey_warp = false
	Session.request({"type": "site_use", "cid": pcs[0].id, "npc": nid, "act": "cross"})
	quiet()
	Session._broadcast([])

static func crossing(st: Dictionary, here: String, prefix: String) -> Dictionary:
	var best := {}
	var home := Adventure._home(st)
	for x in Realms.crossings_near(st, home, 5):
		if (here == "" or str(x.here) == here) and str(x.key).begins_with(prefix) and (best.is_empty() or Vector2(x.cell).distance_to(home) < Vector2(best.cell).distance_to(home)):
			best = x
	return best

func _under() -> void:
	await _start(4, "mountain")
	var st: Dictionary = Session.state.stream
	var down := crossing(st, "upper", "d:")
	if down.is_empty():
		print("no way down found")
		return
	var at := Vector2(down.cell)
	jump(down.cell + Vector2i(0, 3))
	_cross("x%s:descent" % str(down.key))
	_pose(at, 20, 50, 24)
	await _snap("under_1_dark", 1.0)
	# The ground with the most that glows.
	var best := Vector2i.ZERO
	var most := 0
	for cy in range(-4, 5):
		for cx in range(-4, 5):
			var ck := Adventure._chunk_of(at) + Vector2i(cx, cy)
			var ch := MapStream.chunk(st, ck.x, ck.y)
			var n: int = ch.props.filter(func(p): return str(p.k) in ["glowcap", "crystal", "giant_mushroom"]).size()
			if n > most:
				most = n
				best = ck
	var mid := Vector2(best * MapStream.CHUNK) + Vector2(10, 10)
	jump(Vector2i(mid))
	_pose(mid, 30, 45, 26)
	await _snap("under_2_glow", 1.0)
	Session.state.light = "bright"
	Session._broadcast([])
	await _snap("under_3_lit")
	for rad in range(0, 5):
		for ry in range(-rad, rad + 1):
			for rx in range(-rad, rad + 1):
				if rad < 0 or maxi(absi(rx), absi(ry)) != rad:
					continue
				var t := Adventure.region_town(st, Adventure._region_of(Adventure._chunk_of(at)) + Vector2i(rx, ry))
				if t != Adventure.NO_TOWN:
					mid = Vector2((t + Vector2i.ONE) * MapStream.CHUNK)
					rad = -9
					break
			if rad < 0:
				break
		if rad < 0:
			break
	Session.state.light = "dark"
	jump(Vector2i(mid))
	_pose(mid, 30, 48, 34)
	await _snap("under_4_city", 1.0)

func _fey() -> void:
	await _start(4)
	var st: Dictionary = Session.state.stream
	var ring := crossing(st, "", "f:")
	if ring.is_empty():
		print("no fairy ring found")
		return
	var at := Vector2(ring.cell)
	jump(ring.cell + Vector2i(0, 3))
	_pose(at, 20, 45, 22)
	await _snap("fey_1_ring", 1.0)
	for o in MapObjects.list(Session.state):
		if str(o.get("cross", "")) == str(ring.key):
			_cross(str(o.nid))
			break
	_pose(at, 20, 45, 26)
	await _snap("fey_2_beside", 1.0)
	var r0 := Adventure._region_of(Adventure._chunk_of(at))
	var tw := Vector2i(-9999, 0)
	for rad in range(0, 6):
		for ry in range(-rad, rad + 1):
			for rx in range(-rad, rad + 1):
				if tw.x == -9999 and Feywild.twilight_region(st, r0 + Vector2i(rx, ry)) and Adventure.region_town(st, r0 + Vector2i(rx, ry)) == Adventure.NO_TOWN:
					tw = (r0 + Vector2i(rx, ry)) * Adventure.REGION * MapStream.CHUNK + Vector2i.ONE * Adventure.REGION * MapStream.CHUNK / 2
	if tw.x != -9999:
		jump(tw)
		Session.state.light = "dim"
		Session._broadcast([])
		_pose(Vector2(tw), 20, 45, 28)
		await _snap("fey_3_twilight", 1.0)

func _seasons() -> void:
	await _start(3, "forest")
	var st: Dictionary = Session.state.stream
	var spot := Vector2i(1 << 20, 0)
	for rad in range(2, 12):
		for cy in range(-rad, rad + 1):
			for cx in range(-rad, rad + 1):
				if spot.x != 1 << 20 or Adventure.chunk_terrain(st, Vector2i(cx, cy)) != "forest" or Adventure.site_of(st, Vector2i(cx, cy)) != "":
					continue
				if MapStream.chunk(st, cx, cy).cells.count(EngineBase.WATER) >= 40:
					spot = Vector2i(cx, cy) * MapStream.CHUNK + Vector2i(10, 10)
	if spot.x == 1 << 20:
		print("no lake found")
		return
	jump(spot + Vector2i(0, 12))
	GameCalendar.ensure(Session.state)
	var days := GameCalendar.season_days(Session.state)
	var clock0 := int(Session.state.get("clock", 0))
	for sea in 4:
		Session.state.clock = clock0 + sea * days * 24 * GameCalendar.HOUR
		Session._season_check(Session.engine.events)
		Session._broadcast([])
		_pose(Vector2(spot) + Vector2(0, 2), 25, 42, 30)
		await _snap("season_%d_%s" % [sea + 1, ["spring", "summer", "autumn", "winter"][sea]], 1.0)
	for o in MapObjects.list(Session.state):
		if str(o.k) in ["thin_ice", "brittle_ice"]:
			_pose(Vector2(o.pos) + Vector2(int(st.ox), int(st.oy)), 25, 38, 12)
			await _snap("season_5_ice")
			break
