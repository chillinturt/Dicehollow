extends Node
## Screenshots for polish chat 6 (the phone pass): the opening adventure on a 2400x1080 phone held sideways and
## upright, drawn at 180% (the automatic size for such a phone), in a window of the same shape. The map-first
## layout, ✓ Move here, the enemy card, the pull-up sheet, the More drawer, and the main menu.
## Needs a real window: Godot --path . res://tests/phone_shots.tscn -- <folder>

const GAME := "zz phone_shots (delete me)"
const MENU := preload("res://scripts/ui/main_menu.gd")
var out := ""

func _snap(name: String, wait := 0.3) -> void:
	if wait > 0.0:
		await get_tree().create_timer(wait).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + name + ".png")
	print("shot ", name)

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://"
	Hints._seen_cache = {}
	UIKit.scale_override = 1.8
	for shape in [["land", Vector2i(1140, 513)], ["port", Vector2i(513, 1140)]]:
		get_window().size = shape[1]
		await get_tree().create_timer(0.3).timeout
		await _battle(str(shape[0]))
		await _menu(str(shape[0]))
	CharacterStore.delete_campaign(GAME)
	UIKit.scale_override = 0.0
	get_tree().root.content_scale_factor = 1.0
	get_tree().quit()

func _battle(tag: String) -> void:
	CharacterStore.delete_campaign(GAME)
	MENU._start_adventure(GAME, MENU.starter_party(CharacterStore.starters(), 0, "Torva"), Opening.KIND, "safe")
	var b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().create_timer(0.5).timeout
	var eng: CombatEngine = Session.engine
	var s: Dictionary = Session.state
	var hero: Dictionary = eng.all_combatants().filter(func(c): return c.kind == "pc")[0]
	b._center_on(hero.id)
	await _snap("phone_%s_1_opening" % tag, 0.8)
	# The fight at the shed door.
	Session.request({"type": "npc_talk", "cid": hero.id, "npc": Opening.NID})
	var offers: Array = Quests.offers(s, Opening.NID)
	if not offers.is_empty():
		Session.request({"type": "quest_accept", "cid": hero.id, "qid": str(offers[0].id), "npc": Opening.NID})
	b._hint_dismiss()
	hero.pos = Opening.door_cell(s.stream) + Vector2i(0, -1)
	Session.request({"type": "use_object", "cid": hero.id, "aid": "obj_open", "at": Opening.door_cell(s.stream), "walk": false, "window": true})
	await get_tree().create_timer(0.3).timeout
	if not s.in_combat:
		eng.start_combat()
	for i in 8:
		if str(eng.current().get("kind", "")) == "pc":
			break
		Session.request({"type": "dm_next_turn"})
	b.control_cid = str(eng.current().id)
	Session._broadcast([])
	b.hint_now = ""
	if b.hint_card != null:
		b.hint_card.visible = false
	var me: Dictionary = eng.C(b.control_cid)
	b._center_on(me.id)
	b.stage.cam.position = (Vector2(me.pos) + Vector2(0.5, 0.5)) * b.stage.CELL
	await _snap("phone_%s_2_fight" % tag, 0.6)
	# A tap on open ground: the path and ✓ Move here.
	var free: Vector2i = me.pos + Vector2i(-2, 0)
	for d in [Vector2i(-2, 0), Vector2i(0, -2), Vector2i(2, 0), Vector2i(-1, -1)]:
		if eng.in_bounds(me.pos + d) and b._tap_needs_confirm(me.pos + d):
			free = me.pos + d
			break
	b._preview_at(free)
	b._arm_move(free)
	await _snap("phone_%s_3_move_here" % tag)
	b._disarm_move()
	# The enemy card: the nearest goblin.
	var foes: Array = eng.all_combatants().filter(func(c): return c.team != "party" and eng.alive(c))
	foes.sort_custom(func(x, y): return eng.dist(me, x) < eng.dist(me, y))
	if not foes.is_empty():
		# Brought into sight, two squares off, so the card has odds to show.
		for d in [Vector2i(2, 0), Vector2i(-2, 0), Vector2i(0, 2), Vector2i(2, 1)]:
			if eng.in_bounds(me.pos + d) and b._creature_at_pointer(me.pos + d).is_empty():
				eng.C(foes[0].id).pos = me.pos + d
				Session._broadcast([])
				break
		b._refresh_ui()
		await get_tree().create_timer(0.2).timeout
		b._open_enemy_card(eng.C(foes[0].id))
		await _snap("phone_%s_4_enemy_card" % tag)
		b._close_enemy_card()
	# The More drawer, then the sheet pulled up.
	b._set_drawer(true)
	b._refresh_hotbar()
	b._layout_hud()
	await _snap("phone_%s_5_more" % tag)
	b._set_drawer(false)
	b._refresh_hotbar()
	b._set_sheet(true)
	await _snap("phone_%s_6_sheet" % tag)
	b._set_sheet(false)
	b._flash("Tap a goblin to see your odds.")
	await _snap("phone_%s_7_flash" % tag, 0.1)
	b.queue_free()
	Session.leave()
	await get_tree().create_timer(0.2).timeout

func _menu(tag: String) -> void:
	var m = load("res://scenes/main_menu.tscn").instantiate()
	add_child(m)
	await _snap("phone_%s_8_menu" % tag, 0.5)
	m._show_options()
	await _snap("phone_%s_9_options" % tag, 0.3)
	m.queue_free()
	await get_tree().create_timer(0.2).timeout
