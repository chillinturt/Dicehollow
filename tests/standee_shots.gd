extends Node
## Pictures of every way a creature can look (3D plan chat 7): the same board in 2D, then in 3D from several tilts and
## sides. board() is also what standee_test checks.
## Needs a real window: Godot --path . res://tests/standee_shots.tscn -- <folder>

var b

static func _add(eng: CombatEngine, id: String, at: Vector2i) -> Dictionary:
	Session.add_monster(id, at)
	return eng.all_combatants()[-1]

static func _effect(c: Dictionary, e: Dictionary) -> void:
	e.merge({"id": "t%d" % c.effects.size(), "name": "test", "src": "", "rounds": 99, "tick_cid": "none"})
	c.effects.append(e)

## A stone floor with a wall, a pool, and a creature in every state a piece can show. Returns who is who.
static func board() -> Dictionary:
	Session.start_offline("Tester", 22, 14)
	var s: Dictionary = Session.state
	for x in range(1, 21):
		s.cells[1 * 22 + x] = EngineBase.WALL
	for x in range(8, 12):
		s.cells[11 * 22 + x] = EngineBase.WALL
	for p in [Vector2i(16, 11), Vector2i(17, 11), Vector2i(16, 12), Vector2i(17, 12)]:
		s.cells[p.y * 22 + p.x] = EngineBase.WATER
	var eng: CombatEngine = Session.engine
	var who := {}
	var pcs := CharacterStore.premades()
	for i in 8:
		Session.add_character(pcs[i % pcs.size()].duplicate(true), 1, Vector2i(2 + i * 2, 4))
	var all: Array = eng.all_combatants()
	for i in 8:
		all[i].pos = Vector2i(2 + i * 2, 4)
	who.plain = all[0]
	who.hurt = all[1]
	who.hurt.hp = maxi(1, int(who.hurt.max_hp * 0.2))
	who.hurt.temp_hp = int(who.hurt.max_hp * 0.4)
	who.badges = all[2]
	who.badges.conc = {"spell": "bless", "name": "Bless"}
	for cond in ["poisoned", "prone", "restrained"]:
		_effect(who.badges, {"cond": cond})
	_effect(who.badges, {"tag": "rage"})
	who.unseen = all[3]
	_effect(who.unseen, {"cond": "invisible"})
	who.changed = all[4]
	who.changed.form = CombatantFactory.wild_shape_form("brown_bear")
	who.spare = all[5]
	who.rider = all[6]
	who.dying = all[7]
	who.dying.hp = 0
	_effect(who.dying, {"cond": "unconscious"})
	who.goblin = _add(eng, "goblin", Vector2i(2, 7))
	who.ogre = _add(eng, "ogre", Vector2i(4, 7))
	who.giant = _add(eng, "hill_giant", Vector2i(7, 7))
	who.mount = _add(eng, "warhorse", Vector2i(11, 7))
	who.rider.pos = who.mount.pos
	who.rider.mount = who.mount.id
	who.mount.rider = who.rider.id
	who.mount.team = "party"
	who.body = _add(eng, "orc", Vector2i(14, 7))
	who.body2 = _add(eng, "goblin", Vector2i(14, 7))
	for k in ["body", "body2"]:
		who[k].hp = 0
		who[k].dead = true
	who.over = _add(eng, "skeleton", Vector2i(14, 7))
	who.alone = _add(eng, "wolf", Vector2i(16, 7))
	who.alone.hp = 0
	who.alone.dead = true
	who.dragon = _add(eng, "young_red_dragon", Vector2i(18, 7))
	who.dragon.alt = 40
	who.flyer = _add(eng, "stirge", Vector2i(12, 4))
	who.flyer.alt = 10
	who.behind = _add(eng, "goblin", Vector2i(9, 10))
	who.swimmer = _add(eng, "goblin", Vector2i(16, 11))
	s.ropes = [{"id": "r1", "src": who.plain.id, "team": "party", "pos": Vector2i(3, 11), "rounds": 100, "name": "Rope Trick"}]
	for i in 3:
		var g := _add(eng, ["goblin", "wolf", "orc"][i], Vector2i(3, 11))
		g.team = "party"
		_effect(g, {"tag": "rope_trick", "src": who.plain.id})
		who["roped%d" % i] = g
	_effect(who.plain, {"tag": "spiritual_weapon", "name": "Spiritual Weapon", "attack": 5, "dice": "1d8+3", "wpos": Vector2i(6, 11)})
	MapObjects.place(eng, MapObjects.make("npc", Vector2i(13, 11), EngineBase.FLOOR))
	who.person = MapObjects.at(s, Vector2i(13, 11))[0]
	who.person.name = "Marta Vell"
	who.person.icon = "hood"
	return who

func _snap(out: String, name: String) -> void:
	await get_tree().create_timer(0.8).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + name + ".png")
	print("shot ", name)

func _pose(at: Vector2, yaw: float, tilt: float, zoom: float) -> void:
	b.stage.center_on(at)
	b.stage.set_zoom(zoom)
	if b.stage.is_3d():
		b.stage.yaw = deg_to_rad(yaw)
		b.stage.pitch = deg_to_rad(tilt)

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0] if args.size() > 0 else "user://"
	get_window().size = Vector2i(1600, 900)
	var who := board()
	b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().process_frame
	Session._broadcast([])
	b._map_only(true)
	for three in [false, true]:
		b._set_view_3d(three, false)
		b.hud.visible = false
		b.stage.mark_creature(who.plain.id, true, true)
		b.stage.mark_creature(who.hurt.id, false, true)
		b.stage.set_targetable(who.goblin.id, true)
		b.stage.set_targetable(who.rider.id, true)
		_pose(Vector2(11.5, 7.5), 0, 52, 1.05)
		if not three:
			await _snap(out, "1_2d")
	await _snap(out, "2_start_tilt")
	_pose(Vector2(11.5, 7.5), 0, 22, 1.05)
	await _snap(out, "3_low")
	_pose(Vector2(11.5, 7.5), 0, 72, 1.05)
	await _snap(out, "4_high")
	_pose(Vector2(11.5, 7.5), 0, 88, 1.05)
	await _snap(out, "5_above")
	_pose(Vector2(11.5, 7.5), 130, 45, 1.05)
	await _snap(out, "6_from_behind")
	_pose(Vector2(5.5, 6.5), 0, 45, 2.4)
	await _snap(out, "7_near_west")
	_pose(Vector2(14, 7.5), -20, 45, 2.2)
	await _snap(out, "8_near_east")
	_pose(Vector2(9.5, 11), 0, 45, 2.0)
	await _snap(out, "9_wall_and_rope")
	b.stage.set_low_walls(true)
	b.stage.set_quality(0)
	b.stage.hit_react(who.behind.id, Color(1, 0.3, 0.25), 2.0)
	b.stage.float_text(Vector2(who.behind.pos), "-7", Color.WHITE, false)
	await get_tree().create_timer(0.1).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/10_hit_low_quality.png")
	b.queue_free()
	Session.leave()
	get_tree().quit()
