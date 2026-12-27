extends Node
## Pictures of fog, light and hidden things in 3D (3D plan chat 9): a dungeon in the dark as the players and the DM see
## it, in 2D and 3D; then a town at noon, dusk and night.
## dungeon() is also what hidden3d_test uses.
## Needs a real window: Godot --path . res://tests/dark3d_shots.tscn -- <folder>

const GAME := "zz dark3d_shots (delete me)"
const MENU := preload("res://scripts/ui/main_menu.gd")
const W := 34
const H := 24

var out := ""
var b

## Three rooms and a hall in the dark. The party stands in the first with a torch; it has been in the hall, never in
## the crystal cave to the east nor in the vault behind the secret door to the south. Returns names -> creatures.
static func dungeon() -> Dictionary:
	Session.start_offline("Tester", W, H)
	var eng: CombatEngine = Session.engine
	var s: Dictionary = Session.state
	s.ground = PackedByteArray()
	s.ground.resize(W * H)
	for i in W * H:
		s.cells[i] = EngineBase.WALL
	var dig := func(r: Rect2i, code := 0) -> void:
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				s.cells[y * W + x] = EngineBase.FLOOR
				s.ground[y * W + x] = code
	dig.call(Rect2i(2, 3, 10, 9))
	dig.call(Rect2i(12, 7, 3, 1))
	dig.call(Rect2i(15, 3, 8, 10))
	dig.call(Rect2i(23, 6, 3, 1))
	dig.call(Rect2i(26, 2, 7, 12), MapGenerator.G_FUNGUS)
	dig.call(Rect2i(3, 15, 9, 6))
	for y in range(9, 12):
		s.cells[y * W + 19] = EngineBase.PIT
		s.ground[y * W + 19] = MapGenerator.G_LAVA
		s.cells[y * W + 20] = EngineBase.PIT
		s.ground[y * W + 20] = MapGenerator.G_LAVA
	for p in [Vector2i(5, 5), Vector2i(8, 5)]:
		s.cells[p.y * W + p.x] = EngineBase.WALL
	s.cells[4 * W + 29] = EngineBase.WALL
	s.props = [{"k": "crystal", "x": 29, "y": 4}, {"k": "glowcap", "x": 27, "y": 9}, {"k": "glowcap", "x": 30, "y": 11}]
	s.light = "dark"
	var who := {}
	for i in 3:
		Session.add_character(CharacterStore.premades()[i], 1, Vector2i(4 + i * 2, 8 + i % 2))
	var pcs: Array = s.combatants.values()
	for c in pcs:
		c.senses = ""
	who.torch = pcs[0]
	eng.add_effect(pcs[0], {"name": "Torch (lit)", "src": pcs[0].id, "light_uid": "t1", "light_ft": 40, "light_bright": 20, "light_id": "torch", "rounds": 600, "tick_cid": pcs[0].id})
	MapObjects.place(eng, MapObjects.make_lamp(Vector2i(21, 4), 20, 20))
	MapObjects.place(eng, MapObjects.make_lamp(Vector2i(28, 5), 5, 15, {"name": "Glowing crystal", "on_picture": true}))
	MapObjects.place(eng, MapObjects.make_lamp(Vector2i(28, 10), 5, 15, {"name": "Glowing fungus", "on_picture": true}))
	s.fog = {"mode": "hard", "shared": true, "range": 0}
	s.fog_seen = {}
	return who

func _snap(name: String, wait := 0.5) -> void:
	await get_tree().create_timer(wait).timeout
	while b.stage.is_3d() and b.stage.world.busy():
		await get_tree().process_frame
	b.hud.visible = false
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + name + ".png")
	print("shot ", name)

func _look(at: Vector2, yaw: float, tilt: float, zoom: float) -> void:
	b.stage.center_on(at)
	b.stage.set_zoom(zoom)
	b.stage.yaw = deg_to_rad(yaw)
	b.stage.pitch = deg_to_rad(tilt)

func _as_players(on: bool) -> void:
	b.fog_preview = on
	b._update_fog()
	b._sync_tokens([])

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://"
	get_window().size = Vector2i(1600, 900)
	var who := dungeon()
	var eng: CombatEngine = Session.engine
	# The hall has been walked through already.
	Fog.paint(Session.state, range(15, 23).reduce(func(a, x): return a + range(3, 13).map(func(y): return Vector2i(x, y)), []), true)
	Session.add_monster("goblin", Vector2i(10, 5))
	Session.add_monster("ogre", Vector2i(17, 5))
	Session.add_monster("orc", Vector2i(28, 8))
	b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().process_frame
	if Session.state.in_combat:
		eng.end_combat()
	Session._broadcast([])
	b._map_only(true)
	b.stage.center_on(Vector2(15, 11))
	b.stage.set_zoom(0.62)
	_as_players(true)
	await _snap("1_players_2d")
	b._set_view_3d(true, false)
	_look(Vector2(15, 11), 0, 55, 0.62)
	await _snap("2_players_3d")
	_look(Vector2(8, 8), 35, 35, 1.2)
	await _snap("3_players_low")
	_look(Vector2(17, 8), 200, 25, 0.8)
	await _snap("4_players_from_the_dark")
	_as_players(false)
	_look(Vector2(15, 11), 0, 55, 0.62)
	await _snap("5_dm_3d")
	_look(Vector2(28, 8), -30, 40, 1.2)
	await _snap("6_dm_cave")
	_as_players(true)
	Session.request({"type": "move", "cid": who.torch.id, "to": Vector2i(17, 8), "free": true})
	while b.playing or b.stage.walking():
		await get_tree().process_frame
	_look(Vector2(18, 8), 20, 45, 1.1)
	await _snap("7_players_hall")
	Session.state.light = "dim"
	Session._broadcast([])
	await _snap("8_dim", 2.0)
	b.queue_free()
	Session.leave()
	await get_tree().process_frame
	await _town()
	get_tree().quit()

func _town() -> void:
	seed(5)
	CharacterStore.delete_campaign(GAME)
	MENU._start_adventure(GAME, MENU.starter_party(CharacterStore.starters(), 0, "Torva"), "town", "safe")
	var eng: CombatEngine = Session.engine
	var s: Dictionary = Session.state
	s.stream.max = 80
	var grown := {"rects": [], "shift": Vector2i.ZERO, "foes": []}
	for i in 4:
		MapStream._grow(eng, s.stream, ["east", "west", "south", "north"][i], grown)
	b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().process_frame
	b._map_only(true)
	var hero: Dictionary = eng.all_combatants().filter(func(c): return c.kind == "pc")[0]
	var lamp := Vector2(hero.pos)
	for o in s.objects:
		if MapObjects.lamp_lit(o) and (lamp == Vector2(hero.pos) or Vector2(o.pos).distance_to(hero.pos) < lamp.distance_to(hero.pos)):
			lamp = Vector2(o.pos)
	print("lights in town: ", s.objects.filter(MapObjects.lamp_lit).size())
	b._set_view_3d(true, false)
	for e in [["day", 12], ["dusk", 18], ["night", 22], ["dawn", 5]]:
		s.cal.offset = int(e[1]) * GameCalendar.HOUR - int(s.get("clock", 0))
		s.light = GameCalendar.day_light(s)
		Session._broadcast([])
		_as_players(true)
		_look(Vector2(hero.pos), 25, 42, 0.8)
		await _snap("1%d_town_%s" % [["day", "dusk", "night", "dawn"].find(e[0]), e[0]], 2.0)
	s.light = "dark"
	MapObjects.place(eng, MapObjects.make_lamp(hero.pos + Vector2i(2, 2), 20, 20))
	MapObjects.place(eng, MapObjects.make_lamp(hero.pos + Vector2i(-5, -3), 20, 20))
	Session._broadcast([])
	_as_players(true)
	await _snap("20_town_night_lamps", 2.0)
	_as_players(false)
	_look(Vector2(s.w, s.h) * 0.5, 25, 45, 0.3)
	await _snap("21_dm_night_wide")
	b.queue_free()
	Session.leave()
	CharacterStore.delete_campaign(GAME)
