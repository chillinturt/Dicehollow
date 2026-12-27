extends Node
## Pictures of a fight played in 3D (3D plan chat 8): movement range and path over steps, a sphere and a cone being
## aimed, targets, ruler, pings, drawings, the gold rings of goals, and menus beside a door from four sides.
## board() and the mouse helpers are also what play3d_test uses.
## Needs a real window: Godot --path . res://tests/play3d_shots.tscn -- <folder>

const GAME := "zz play3d_test (delete me)"
const MENU := preload("res://scripts/ui/main_menu.gd")

var b
var out := ""

## An Adventure map with no fog, the party of four on a slope of 5 ft steps and four foes across from it. Returns
## {"b": the battle screen, in 3D, "at": the middle of the slope, "pcs", "foes"}. (`host` keeps the battle screen.)
static func board(host: Node) -> Dictionary:
	seed(77)
	Dice.rng.seed = 77
	CharacterStore.delete_campaign(GAME)
	MENU._start_adventure(GAME, MENU.starter_party(CharacterStore.starters(), 0, "Torva"), "town", "safe")
	var eng: CombatEngine = Session.engine
	var s: Dictionary = Session.state
	s.stream.max = 160
	var grown := {"rects": [], "shift": Vector2i.ZERO, "foes": []}
	while int(s.w) < 100:
		MapStream._grow(eng, s.stream, "east", grown)
	while int(s.h) < 100:
		MapStream._grow(eng, s.stream, "south", grown)
	s.fog = {"mode": "off"}
	s.light = "bright"
	for c in eng.all_combatants():
		if c.kind != "pc":
			s.combatants.erase(c.id)
	var bt = load("res://scenes/battle.tscn").instantiate()
	host.add_child(bt)
	await host.get_tree().process_frame
	bt._set_view_3d(true, false)
	Session._broadcast([])
	var g = bt.stage.world
	# The most stepped open ground: 13 x 9 squares of bare floor.
	var best := Vector2i(-1, -1)
	var most := 0
	var props := {}
	for o in s.get("objects", []):
		props[o.pos] = true
	for y in range(10, int(s.h) - 10):
		for x in range(12, int(s.w) - 12):
			var hs := {}
			var ok := true
			for dy in range(-4, 5):
				for dx in range(-6, 7):
					var c := Vector2i(x + dx, y + dy)
					if s.cells[c.y * int(s.w) + c.x] != EngineBase.FLOOR or props.has(c):
						ok = false
						break
					hs[g._ground_ft(c.x, c.y)] = true
				if not ok:
					break
			if ok and hs.size() > most:
				most = hs.size()
				best = Vector2i(x, y)
	var pcs: Array = eng.all_combatants().filter(func(c): return c.kind == "pc")
	for i in pcs.size():
		pcs[i].pos = best + Vector2i(-4, -3 + i * 2)
	for i in 4:
		Session.add_monster(["goblin", "orc", "goblin", "ogre"][i], best + Vector2i(1 + i % 2, -4 + i * 2))
	Session._broadcast([])
	var foes: Array = eng.all_combatants().filter(func(c): return str(c.team) != "party")
	if s.in_combat:
		eng.end_combat()   # they had spotted the party already (the dice decide): the caller says when it starts
	return {"b": bt, "at": best, "pcs": pcs, "foes": foes, "steps": most}

# ---------------------------------------------------------------- the mouse, through the real input path

static func _send(b_, e: InputEventMouse, p: Vector2, by := Vector2.ZERO) -> void:
	var vp: Viewport = b_.get_viewport()
	var tr := vp.get_final_transform()   # push_input takes window coordinates
	e.position = tr * p
	e.global_position = e.position
	if e is InputEventMouseMotion:
		e.relative = tr.basis_xform(by)
	vp.push_input(e)

static func move_mouse(b_, p: Vector2, by := Vector2.ZERO) -> void:
	_send(b_, InputEventMouseMotion.new(), p, by)

static func button(b_, p: Vector2, which: MouseButton, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = which
	e.pressed = down
	_send(b_, e, p)

static func click(b_, p: Vector2, which := MOUSE_BUTTON_LEFT) -> void:
	move_mouse(b_, p)
	button(b_, p, which, true)
	button(b_, p, which, false)

static func drag(b_, from: Vector2, to: Vector2, which: MouseButton) -> void:
	move_mouse(b_, from)
	button(b_, from, which, true)
	for i in 10:
		var p := from.lerp(to, (i + 1) / 10.0)
		move_mouse(b_, p, (to - from) / 10.0)
	button(b_, to, which, false)

## Where the middle of a square's ground is on screen.
static func on_square(b_, c: Vector2i) -> Vector2:
	return b_.stage.to_screen(Vector2(c) + Vector2(0.5, 0.5))

## Where the middle of a creature's card is on screen.
static func on_card(b_, cid: String) -> Vector2:
	var q: Vector3 = b_.stage._project(b_.stage.standees[cid].middle())
	return Vector2(q.x, q.y)

static func look(b_, at: Vector2, yaw: float, tilt: float, zoom: float) -> void:
	b_.stage.center_on(at)
	b_.stage.set_zoom(zoom)
	b_.stage.yaw = deg_to_rad(yaw)
	b_.stage.pitch = deg_to_rad(tilt)
	b_.stage._aim_camera()
	b_.stage._pose_pieces(0.0)

# ---------------------------------------------------------------- the pictures

func _snap(name: String, wait := 0.4) -> void:
	await get_tree().create_timer(wait).timeout
	while b.stage.world.busy():
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + name + ".png")
	print("shot ", name)

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://"
	get_window().size = Vector2i(1600, 900)
	var on := await board(self)
	b = on.b
	b._map_only(true)
	b.hud.visible = false
	var eng: CombatEngine = Session.engine
	var at := Vector2(on.at)
	print("slope at %s, %d heights" % [on.at, on.steps])
	look(b, at, 0, 50, 1.1)
	# The gold rings: the opening's goal, a quest's; pings, a ruler and drawings.
	b.stage.add_ping(on.at + Vector2i(4, 2), Color("#5cc8ff"), "Mira")
	b.stage.set_shared_ruler(7, on.at + Vector2i(-4, 4), on.at + Vector2i(1, 1), "Bren", Color("#7fdc7f"))
	b._set_mode("ruler")
	drag(b, on_square(b, on.at + Vector2i(-3, -2)), on_square(b, on.at + Vector2i(5, 1)), MOUSE_BUTTON_LEFT)
	b._set_mode("draw")
	var pts: Array = []
	for i in 40:
		var p := at + Vector2(3, 3) + Vector2.from_angle(i * 0.16) * Vector2(3.0, 1.6)
		pts.append_array([p.x, p.y])
	Session.request({"type": "draw", "pts": pts, "col": "#c8a0ff", "w": 3})
	b.stage.set_goal(on.at + Vector2i(-2, 3))
	await _snap("1_marks", 0.5)
	b._cancel_mode()
	look(b, at, 40, 32, 1.3)
	await _snap("2_marks_low")
	b.stage.set_goal(Vector2i(-1, -1))
	# A fight: range and path of whoever's turn it is.
	eng.start_combat()
	for i in 12:
		if eng.current().kind == "pc":
			break
		eng.end_turn()
	Session._broadcast([])
	var cur: Dictionary = eng.current()
	b.control_cid = cur.id
	b._refresh_ui()
	look(b, at, 0, 50, 1.1)
	move_mouse(b, on_square(b, cur.pos + Vector2i(4, 2)))
	await _snap("3_move")
	look(b, at, 150, 40, 1.1)
	move_mouse(b, on_square(b, cur.pos + Vector2i(4, 2)))
	await _snap("4_move_turned")
	look(b, at, 0, 50, 1.1)
	move_mouse(b, on_card(b, on.foes[1].id))
	await _snap("5_hover_card")
	# A sphere aimed at a corner, a weapon at a foe.
	b.pending = {"action": {"id": "x", "name": "Fireball", "kind": "spell", "target": "point", "range": 60, "area": {"shape": "sphere", "size": 20}, "slots": []}, "slot": 3, "opts": {}, "targets": [], "max": 1}
	b._set_mode("target")
	move_mouse(b, on_square(b, on.at + Vector2i(2, 0)) + Vector2(20, 14))
	await _snap("6_sphere")
	look(b, at, -60, 35, 1.1)
	move_mouse(b, on_card(b, on.foes[3].id))
	await _snap("7_sphere_on_card")
	for c in on.pcs:
		for a in eng.get_actions(c):
			if str(a.target) == "enemy" and int(a.range) >= 30 and int(a.range) <= 120:
				b.control_cid = c.id
				b.pending.action = a
	b._refresh_highlights()
	move_mouse(b, on_card(b, on.foes[1].id))
	await _snap("8_targets")
	b._cancel_mode()
	# The menu of a door, from four sides.
	eng.end_combat()
	var door: Vector2i = on.pcs[0].pos + Vector2i(1, 1)
	MapObjects.place(eng, MapObjects.make("door", door, EngineBase.FLOOR))
	Session._broadcast([])
	b.control_cid = on.pcs[0].id
	b._refresh_ui()
	b.hud.visible = true
	for yaw in [0, 90, 180, 270]:
		look(b, Vector2(door), yaw, 45, 1.6)
		var r: Rect2 = b.stage.square_rect(door)
		click(b, r.get_center(), MOUSE_BUTTON_RIGHT)
		await _snap("9_door_%d" % yaw)
		for pm in b.ui.find_children("VerbMenu*", "PopupMenu", true, false):
			pm.hide()
	b._open_enemy_card(on.foes[1])
	look(b, Vector2(on.foes[1].pos), 180, 45, 1.6)
	await _snap("10_enemy_card")
	b.queue_free()
	Session.leave()
	CharacterStore.delete_campaign(GAME)
	get_tree().quit()
