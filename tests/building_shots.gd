extends Node
## Screenshots for Building III (armory chat 27): a built yard (timber and stone walls, a door, a shuttered window, a
## roofed hut, a barricade, a bridge span over a stream, a lean-to, a party chest, a ladder down a pit, a building site
## pegged out), the Build entry's piece list, and the squares highlighted for placing a piece.
## Needs a real window: Godot --path . res://tests/building_shots.tscn -- <folder>

const BLD := preload("res://scripts/core/building.gd")
const DIG := preload("res://scripts/core/digging.gd")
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
	Session.start_offline("Tester", 26, 16)
	Session.add_character(CharacterStore.premades()[0], 1, Vector2i(6, 8))
	var b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().create_timer(0.4).timeout
	var eng: CombatEngine = Session.engine
	var hero: Dictionary = eng.all_combatants()[0]
	Session.state.theme = "forest"
	Inventory.add(hero, "carpenters_tools", 1)
	Inventory.add(hero, "masons_tools", 1)
	hero.tools = ["carpenters_tools", "masons_tools"]
	# A yard: a timber wall with a door and a window, a stone corner.
	for x in range(3, 12):
		if x != 6 and x != 9:
			BLD.place_piece(eng, hero, "wall_wood" if x < 8 else "wall_stone", Vector2i(x, 4))
	BLD.place_piece(eng, hero, "door", Vector2i(6, 4))
	BLD.place_piece(eng, hero, "window", Vector2i(9, 4))
	# A roofed hut.
	BLD.build_hut(eng, hero, Vector2i(5, 2) + Vector2i(9, 0), "south")
	# A stream with a bridge.
	for y in 16:
		eng.set_cell(Vector2i(18, y), EngineBase.WATER)
		eng.set_cell(Vector2i(19, y), EngineBase.WATER)
	BLD.place_piece(eng, hero, "bridge", Vector2i(18, 8))
	BLD.place_piece(eng, hero, "bridge", Vector2i(19, 8))
	BLD.place_piece(eng, hero, "barricade", Vector2i(9, 8))
	BLD.place_piece(eng, hero, "barricade", Vector2i(9, 9))
	BLD.place_piece(eng, hero, "lean_to", Vector2i(3, 11))
	BLD.place_piece(eng, hero, "chest", Vector2i(4, 6))
	BLD.place_piece(eng, hero, "floor", Vector2i(5, 6))
	BLD.place_piece(eng, hero, "floor", Vector2i(6, 6))
	var dg := MapObjects.make("dug", Vector2i(12, 11), EngineBase.FLOOR, {"depth": 15})
	DIG.setup(dg)
	MapObjects.place(eng, dg)
	BLD.place_piece(eng, hero, "ladder", Vector2i(12, 11))
	var site := MapObjects.make("build_site", Vector2i(13, 12), EngineBase.FLOOR, {"bp": "hut", "side": "south", "w": 3, "h": 3, "need": 4300, "done": 900, "name": "Building site: hut"})
	MapObjects.place(eng, site)
	Session.request({"type": "move", "cid": hero.id, "to": Vector2i(7, 8), "free": true})
	b.control_cid = hero.id
	b._refresh_ui()
	b._center_on(hero.id)
	await _snap("building_yard", 0.8)
	for a in eng.get_actions(hero):
		if a.id == "bld_piece":
			b._on_action_pressed(a)
	await _snap("building_pick_piece", 0.5)
	get_tree().quit()
