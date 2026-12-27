extends Node
## Headless: the things on the map in 3D (3D plan chat 10). Every kind the flat map draws has a model; doors swing; what
## is seen in part is built in part; walls open up before a creature and where the mouse points, from any side; the DM
## paints and puts things down in 3D; background pictures lie on the ground and give nothing away.

const Shots := preload("res://tests/props3d_shots.gd")
const Board := preload("res://tests/play3d_shots.gd")
const Props3D := preload("res://scripts/ui/props_3d.gd")
const Ground3D := preload("res://scripts/ui/ground_3d.gd")
const W := 24
const H := 18

var errors := 0
var b
var g: Ground3D
var s: Dictionary
var eng: CombatEngine

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func fill() -> void:
	for i in 200:
		if not g.busy():
			break
		g.work(b.stage.look, 1000000)
	g.work(b.stage.look, 0)

func sync() -> void:
	Session._broadcast([])
	fill()

## The corners of the things built on the map, in squares (a leaf counts as its door).
func corners() -> PackedVector3Array:
	var out := PackedVector3Array()
	for ck in g.pieces:
		for ch in g.pieces[ck].node.get_children():
			if ch is MeshInstance3D and ch.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] == null:
				out.append_array(Transform3D(Basis.IDENTITY, g.pieces[ck].node.position) * (ch.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array))
	return out

func on(c: Vector2i, all: PackedVector3Array) -> int:
	var n := 0
	for p in all:
		n += int(floori(p.x) == c.x and floori(p.z) == c.y)
	return n

func at(x: int, y: int) -> int:
	return int(s.cells[y * W + x])

func _ready() -> void:
	# ---- the models
	var kinds := Shots.kinds()
	check(kinds.size() > 125, "the flat map draws %d kinds of thing" % kinds.size())
	var bare: Array = kinds.filter(func(k): return Props3D.model(k).missing)
	check(bare.is_empty(), "each has a model in 3D %s" % str(bare))
	var listed: Array = Props3D.ON_WALL + Props3D.BACK + Props3D.ANY_WAY + Props3D.QUARTERS + Props3D.IN_LINE + Props3D.TALL + Props3D.GLOWS.keys() + Props3D.STRETCH.keys()
	var strange: Array = listed.filter(func(k): return not k in kinds)
	check(strange.is_empty(), "and the lists of how they stand name no others %s" % str(strange))
	check(MapObjects.DRAWN.values().all(func(k): return k in kinds), "every object of the rules is drawn as one of them")
	var wrong: Array = []
	for k in kinds:
		var m := Props3D.model(k)
		if m.h <= 0.0 or m.h > 3.2 or m.r > (1.5 if k == "palm" else 1.0) or m.v.size() != m.c.size() or m.v.size() != m.n.size() or m.v.size() % 3 or m.v.size() > 3500 or Array(m.n).slice(0, 60).any(func(n): return absf(n.length() - 1.0) > 0.02):
			wrong.append([k, m.h, m.r, m.v.size()])
	check(wrong.is_empty(), "of a sensible size, and light enough %s" % str(wrong))

	# ---- a house in the 3D view
	Session.start_offline("Tester", W, H)
	s = Session.state
	eng = Session.engine
	s.ground = PackedByteArray()
	s.ground.resize(W * H)
	for y in H:
		for x in W:
			var i := y * W + x
			s.ground[i] = 5
			if x >= 4 and x <= 14 and y >= 4 and y <= 10:
				s.ground[i] = 1
				if x in [4, 14] or y in [4, 10]:
					s.cells[i] = EngineBase.WALL
	s.props = [{"k": "hearth", "x": 9, "y": 10}, {"k": "table_long", "x": 7, "y": 7, "w": 3}, {"k": "lamp", "x": 20, "y": 3}, {"k": "brazier", "x": 21, "y": 3}]
	var hero := Session.add_monster("goblin", Vector2i(9, 2))
	var door := Vector2i(9, 4)
	MapObjects.place(eng, MapObjects.make("door", door, EngineBase.FLOOR))
	b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().process_frame
	b._map_only(true)
	b.hud.visible = false
	b._set_view_3d(true, false)
	b.stage.set_process(false)
	g = b.stage.world
	sync()
	var all := corners()
	check(on(door, all) > 0 and on(Vector2i(7, 7), all) > 0 and on(Vector2i(9, 7), all) > 0, "the door's frame and the long table are there")
	var hearth: Transform3D = g.places(s.props[0])[0]
	check(hearth.origin.distance_to(Vector3(9.5, 0, 9.998)) < 0.02 and hearth.basis.z.distance_to(Vector3.FORWARD) < 0.01, "the hearth is on the inside of its wall")

	# ---- doors
	var key: Vector2i = door + Vector2i(g._ox, g._oy)
	check(g._doors.has(key) and g._doors[key].t == 0.0 and g._leaves[key][0].instance_count == 1, "its door is shut, with a leaf to it")
	var o: Dictionary = MapObjects.door_at(s, door)
	check(at(door.x, door.y) == EngineBase.WALL, "(a shut door blocks)")
	MapObjects.set_door(eng, o, true)
	sync()
	check(g._doors[key].open and g._doors[key].t == 0.0, "opened, it starts to swing")
	g.swing_doors(0.16)
	var half: float = g._doors[key].t
	g.swing_doors(1.0)
	check(half > 0.3 and half < 0.7 and g._doors[key].t == 1.0, "and is open a moment later")

	# ---- lamps by day, fires always
	var flames: Array = b.stage.lights.flame_list
	check(flames.size() == 2, "by day the brazier and the hearth burn, the lamp shows no glow (%d)" % flames.size())
	s.light = "dark"
	sync()
	check(b.stage.lights.flame_list.size() == 3, "in the dark it does")
	s.light = "bright"
	sync()

	# ---- seen in part
	var known := PackedByteArray()
	known.resize(W * H)
	for y in H:
		for x in 8:
			known[y * W + x] = 1
	var was: Dictionary = g.fog
	g.fog = {"mode": "hard", "explored": known, "visible": known}
	g.fog_dm = false
	g.refresh()
	fill()
	var part := corners()
	check(on(Vector2i(7, 7), part) > 0 and not Array(part).any(func(p): return p.x > 8.001), "of a table seen in part only that part is built")
	g.fog = was
	g.refresh()
	fill()

	# ---- walls open up
	var st = b.stage
	for yaw in [0.0, 90.0, 180.0, 270.0]:
		var foe := Vector2i(9, 2)
		var from := Vector2(sin(deg_to_rad(yaw)), cos(deg_to_rad(yaw)))
		# The creature right behind a wall, as seen from this side.
		foe = {0.0: Vector2i(8, 3), 90.0: Vector2i(3, 7), 180.0: Vector2i(8, 11), 270.0: Vector2i(15, 7)}[yaw]
		eng.C(hero).pos = foe
		Session._broadcast([])
		st.place_creature(hero, Vector2(foe))
		Board.look(b, Vector2(foe), yaw, 30, 1.2)
		st._look_past(1.0)
		var wall := Vector3(foe.x + 0.5 + from.x, 0.9, foe.y + 0.5 + from.y)
		var aside := wall + Vector3(from.y, 0, -from.x) * 4.0
		check(at(floori(wall.x), floori(wall.z)) == EngineBase.WALL and g.opened_at(wall) and not g.opened_at(aside), "from %d degrees the wall before a creature opens up, and no more of it" % yaw)
		check(not g.opened_at(Vector3(foe.x + 0.5 - from.x, 0.9, foe.y + 0.5 - from.y)), "and nothing behind it")
	st.standees[hero].visible = false
	st._look_past(1.0)
	check(g.past.is_empty(), "a creature not shown opens nothing")
	st.standees[hero].visible = true

	# ---- pointing past a wall, and at it
	Board.look(b, Vector2(8, 4), 0, 35, 1.2)
	var behind: Vector2 = st.to_screen(Vector2(7.5, 9.4))
	check(Vector2i(st.point_at(behind, true).floor()) == Vector2i(7, 9), "open ground is pointed at")
	behind = st.to_screen(Vector2(7.5, 3.4))
	check(Vector2i(st.point_at(behind, true).floor()) == Vector2i(7, 3) and st._aim != Vector3.INF, "ground behind a wall is pointed at through it")
	st._look_past(1.0)
	check(g.opened_at(Vector3(7.5, 1.0, 4.4)), "and the wall opens up there")
	check(Vector2i(st.point_at(behind, false).floor()) == Vector2i(7, 4) and st._aim == Vector3.INF, "the DM's ground tools take the wall itself")
	st.marks.target_cells = [Vector2i(7, 4)]
	check(Vector2i(st.point_at(behind, true).floor()) == Vector2i(7, 4), "so does anyone when the wall is a target")
	st.marks.target_cells = []
	check(Vector2i(st.point_at(st.to_screen(Vector2(6.5, 4.9)), true).floor()) == Vector2i(6, 4), "low down a wall is pointed at")

	# ---- the DM's tools
	st.set_process(true)
	Board.look(b, Vector2(18, 13), 30, 50, 1.0)
	b.paint_value = EngineBase.WALL
	b.brush = 1
	b._set_mode("paint")
	Board.drag(b, Board.on_square(b, Vector2i(17, 13)), Board.on_square(b, Vector2i(21, 13)), MOUSE_BUTTON_LEFT)
	await get_tree().process_frame
	fill()
	check(range(17, 22).all(func(x): return at(x, 13) == EngineBase.WALL) and g.tops(19, 13).y > 1.0, "a wall painted with the mouse stands there")
	b.paint_value = EngineBase.FLOOR
	b._set_mode("paint")
	var top: Vector3 = st._project(Vector3(19.5, 1.0, 14.0))
	Board.move_mouse(b, Vector2(top.x, top.y))
	Board.button(b, Vector2(top.x, top.y), MOUSE_BUTTON_LEFT, true)
	Board.button(b, Vector2(top.x, top.y), MOUSE_BUTTON_LEFT, false)
	await get_tree().process_frame
	fill()
	check(at(19, 13) == EngineBase.FLOOR and g.tops(19, 13).y < 0.0, "and painted away by pointing at it")
	b.place_obj = "crate"
	b._set_mode("place_object")
	Board.click(b, Board.on_square(b, Vector2i(18, 15)))
	await get_tree().process_frame
	fill()
	check(not MapObjects.at(s, Vector2i(18, 15)).is_empty() and on(Vector2i(18, 15), corners()) > 0, "a crate put down with a click stands there")
	var crate: Dictionary = MapObjects.at(s, Vector2i(18, 15))[0]
	crate.hp = 1
	sync()
	check(g.bars.get_meta("stand").size() == 1, "damaged, it has a bar over it")
	b._cancel_mode()

	# ---- background pictures
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color("#806040"))
	CharacterStore._bg_cache["zz_pic"] = ImageTexture.create_from_image(img)
	s.bg = "zz_pic"
	s.bg_rect = [1.0, 2.0, 20.0, 14.0]
	sync()
	check(g.mat_ground.get_shader_parameter("pic_on") == 1 and g.mat_ground.get_shader_parameter("pic_rect") == Vector4(1, 2, 20, 14), "a background picture lies on the ground, where it was lined up")
	check(g.tops(4, 7).y > 1.9, "with the walls standing on it")
	s.bg_top = true
	sync()
	check(g.pic_top and range(W * H).all(func(i): return g.tops(i % W, i / W).y < 0.0), "one over the terrain is flat: no wall shows")
	check(on(Vector2i(8, 7), corners()) == 0 and on(Vector2i(18, 15), corners()) > 0, "nor furniture, but placed things do")
	check(not g.hint_tints.is_empty(), "the DM gets a hint of the terrain")
	b.fog_preview = true
	b._update_fog()
	sync()
	check(g.hint_tints.is_empty(), "the players don't")
	b.fog_preview = false
	s.bg = ""
	s.bg_top = false
	sync()
	check(g.mat_ground.get_shader_parameter("pic_on") == 0 and g.tops(4, 7).y > 1.9, "without the picture the walls are back")
	print("PROPS3D DONE errors=%d" % errors)
	get_tree().quit(1 if errors else 0)
