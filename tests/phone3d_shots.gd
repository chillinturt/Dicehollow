extends Node
## Pictures of the 3D view on a phone (3D plan chat 13): the opening adventure on a 2400 x 1080 phone held sideways and
## upright, at a phone's quality. From the flat map to 3D, turned and tilted, a move, the enemy card, the View menu.
## Needs a real window: Godot --path . res://tests/phone3d_shots.tscn -- <folder>

const GAME := "zz phone3d_shots (delete me)"
const MENU := preload("res://scripts/ui/main_menu.gd")
const MapStage3D := preload("res://scripts/ui/map_stage_3d.gd")
var out := ""
var b

func _snap(name: String, wait := 0.5) -> void:
	await get_tree().create_timer(wait).timeout
	while b.stage.is_3d() and b.stage.world.busy():
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + name + ".png")
	print("shot ", name)

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://"
	Hints._seen_cache = {}
	UIKit.scale_override = 1.8
	MapStage3D.phone = true
	for shape in [["land", Vector2i(1140, 513)], ["port", Vector2i(513, 1140)]]:
		get_window().size = shape[1]
		await get_tree().create_timer(0.3).timeout
		await _play(str(shape[0]))
	CharacterStore.delete_campaign(GAME)
	UIKit.scale_override = 0.0
	get_tree().root.content_scale_factor = 1.0
	get_tree().quit()

func _play(tag: String) -> void:
	CharacterStore.delete_campaign(GAME)
	MENU._start_adventure(GAME, MENU.starter_party(CharacterStore.starters(), 0, "Torva"), "town", "safe")
	b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().create_timer(0.5).timeout
	var eng: CombatEngine = Session.engine
	var hero: Dictionary = eng.all_combatants().filter(func(c): return c.kind == "pc")[0]
	b._center_on(hero.id)
	b._hint_dismiss()
	await _snap(tag + "_1_flat")
	b._set_view_3d(true, false)
	await _snap(tag + "_2_3d")
	await get_tree().create_timer(6.0).timeout
	b._hint_dismiss()
	b.stage.turn(0.6)
	b.stage.tilt(-0.25)
	await _snap(tag + "_3_turned")
	Session.request({"type": "dm_place_monster", "mid": "goblin", "at": eng._free_cell_near(hero.pos + Vector2i(3, 1)), "team": "enemy", "hidden": false})
	Session.request({"type": "dm_start_combat"})
	for i in 12:
		if str(eng.current().get("kind", "")) == "pc":
			break
		Session.request({"type": "dm_next_turn"})
	await get_tree().create_timer(0.6).timeout
	var me: Dictionary = eng.current()
	b.control_cid = me.id
	b._center_on(me.id)
	for d in [Vector2i(-2, 0), Vector2i(0, -2), Vector2i(2, 0), Vector2i(-1, -1)]:
		if eng.in_bounds(me.pos + d) and b._tap_needs_confirm(me.pos + d):
			b._preview_at(me.pos + d)
			b._arm_move(me.pos + d)
			break
	await _snap(tag + "_4_move_here")
	b._disarm_move()
	var foe: Dictionary = eng.all_combatants().filter(func(c): return c.team != "party")[0]
	b._open_enemy_card(foe)
	await _snap(tag + "_5_enemy")
	b._close_enemy_card()
	b._toggle_rate()
	b.view_menu.show_popup()
	await _snap(tag + "_6_menu", 2.5)
	b.view_menu.get_popup().hide()
	b.queue_free()
	Session.leave()
	await get_tree().create_timer(0.3).timeout
