extends Node
## Screenshots for Building I (armory chat 25): a stone wall aimed at with Attack Object from the More fold (gold outlines
## on the wall squares in reach, the hover tip with AC, HP and damage threshold), a cracked section, a gap broken through
## with rubble, a felled tree's stump, and the DM's Changeable world switch.
## Needs a real window: Godot --path . res://tests/breakable_shots.tscn -- <folder>

const BRK := preload("res://scripts/core/breakable.gd")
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
	Session.add_character(CharacterStore.premades()[0], 1, Vector2i(6, 6))
	var b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().create_timer(0.4).timeout
	var eng: CombatEngine = Session.engine
	var hero: Dictionary = eng.all_combatants()[0]
	Session.state.theme = "stone"
	for y in 16:
		eng.set_cell(Vector2i(9, y), EngineBase.WALL)
	# A cracked section, and a gap already broken through.
	var cr := BRK.materialize(eng, BRK.section_at(eng, Vector2i(9, 7)))
	MapObjects.damage(eng, cr, [{"amount": 14, "type": "bludgeoning"}], hero)
	var gp := BRK.materialize(eng, BRK.section_at(eng, Vector2i(9, 3)))
	MapObjects.damage(eng, gp, [{"amount": 99, "type": "bludgeoning"}], hero)
	# A few trees east of the wall, one felled.
	for p in [Vector2i(13, 4), Vector2i(14, 6), Vector2i(12, 9)]:
		eng.set_cell(p, EngineBase.WALL)
		Session.state.props.append({"k": "tree", "x": p.x, "y": p.y})
	var tr := BRK.materialize(eng, BRK.section_at(eng, Vector2i(14, 6)))
	MapObjects.damage(eng, tr, [{"amount": 99, "type": "slashing"}], hero)
	Session.request({"type": "move", "cid": hero.id, "to": Vector2i(8, 6), "free": true})
	b.control_cid = hero.id
	b._refresh_ui()
	b._center_on(hero.id)
	await _snap("breakable_room", 0.8)
	for a in eng.get_actions(hero):
		if a.id == "obj_smash":
			b._on_action_pressed(a)
	await _hover_cell(b, Vector2i(9, 7))
	await _snap("breakable_aim", 0.4)
	b._cancel_mode()
	b._open_dm_tab() if b.has_method("_open_dm_tab") else null
	await _snap("breakable_dm_switch", 0.5)
	get_tree().quit()
