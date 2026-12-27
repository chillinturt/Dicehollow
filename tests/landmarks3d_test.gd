extends Node
## Headless: the great landmarks in the 3D view (3D plan chat 11). Each kind stands true to scale over its own squares,
## is there only once some of its ground has been seen, and never hides play: near by it fades, from afar it stands, and
## the pointer goes through it. Then: what glows in the Underdark shines in its own colour, trees follow the season, and
## the 2D tokens' pictures are as bright as the originals.

const Shots := preload("res://tests/landmarks3d_shots.gd")
const Landmarks3D := preload("res://scripts/ui/landmarks_3d.gd")
const Ground3D := preload("res://scripts/ui/ground_3d.gd")
const Lights3D := preload("res://scripts/ui/lights_3d.gd")

var errors := 0
var b
var g: Ground3D
var giants: Landmarks3D
var s: Dictionary

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func fill() -> void:
	for i in 300:
		if not g.busy():
			break
		g.work(b.stage.look, 1000000)
	g.work(b.stage.look, 0)

func start(seed: int, terrain: String) -> void:
	if b != null:
		b.queue_free()
		await get_tree().process_frame
		await get_tree().process_frame
	Session.start_offline("Tester", 20, 12)
	Session.add_character(CharacterStore.premades()[0], 1)
	Session.auto_monsters = false
	Session.request({"type": "dm_load_map", "map": MapGenerator.generate(Shots.settings(seed, terrain))})
	b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().process_frame
	b._map_only(true)
	b._set_view_3d(true, false)
	b.stage.set_process(false)
	g = b.stage.world
	giants = b.stage.giants
	s = Session.state

## The view on world point `at` from `dist` away, long enough for any fading to be over.
func look(at: Vector2, dist: float) -> void:
	b.stage.dist = dist
	b.stage.center_on(Shots.local(at))
	for i in 10:
		giants.tick(0.1, b.stage.cam.position, Vector3(b.stage.look.x, b.stage.look_y, b.stage.look.y), dist)

func _ready() -> void:
	for kind in Landmarks.KINDS:
		await _kind(kind)
	await _under()
	_trees()
	var code := FileAccess.get_file_as_string("res://scripts/ui/circle_mask.gdshader")
	check(code.contains("COLOR.rgb") and not code.contains("texture("), "a 2D token's picture is multiplied by itself no more")
	print("landmarks3d_test: %s" % ("all passed" if errors == 0 else "%d FAILED" % errors))
	get_tree().quit(1 if errors else 0)

func _kind(kind: String) -> void:
	var f := Shots.find(kind)
	check(not f.is_empty(), "a world with a %s" % kind)
	if f.is_empty():
		return
	await start(int(f[0]), str(f[1]))
	var l: Dictionary = f[2]
	var key := str(l.key)
	var c := Vector2(Landmarks.center(l))
	Shots.jump(Vector2i(c) + Vector2i(1, 17))
	fill()
	check(giants.bodies.has(key), "  it stands on the map")
	if not giants.bodies.has(key):
		return
	var body: Dictionary = giants.bodies[key]
	var tall := float(l.height) / 5.0
	check(absf(body.top - tall) <= maxf(0.8, tall * 0.04), "  %d ft tall, to scale (%.1f squares)" % [l.height, body.top])
	var box: AABB = body.node.get_child(body.node.get_child_count() - 1).mesh.get_aabb()
	check(box.position.x > -0.6 and box.position.z > -0.6 and box.end.x < 40.6 and box.end.z < 40.6, "  within its 40 x 40 squares %s" % box)
	var home: Vector3 = body.node.position + Vector3(g._ox, 0, g._oy)
	check(home == Vector3(int(l.ck[0]) * 20, 0, int(l.ck[1]) * 20), "  on its own ground")
	if kind == "colossus":
		var own: PackedByteArray = Landmarks.plan(s.stream, l).cells
		var off := 0
		for p in Landmarks3D._parts(kind, giants._flipped(l)):
			off += int(own[int(p[0].y) * 40 + int(p[0].x)] != EngineBase.WALL)
		check(off == 0, "  its head and limbs lie over their stones")

	# ---- it keeps out of the way
	var on: Vector2 = c + (body.at as Vector2) - Vector2(20, 20)
	look(on, 20.0)
	check(body.shown == 0.0 and not body.node.visible, "  with the view on its ground near by it is gone")
	look(on, 180.0)
	check(body.shown == 1.0 and body.node.visible and body.near == 0.0, "  from afar it stands whole")
	look(on + Vector2(0, body.half.y + 7.0), 20.0)
	check(body.shown == 1.0 and body.near == 1.0, "  a few squares off it stands, and what is nearer than the middle of the view is left out")
	look(on, 180.0)
	b.stage.pitch = deg_to_rad(40)
	b.stage._aim_camera()
	var mid: Vector2 = b.stage.point_at(b.stage._screen() * 0.5)
	check(mid.distance_to(b.stage.look) < 12.0, "  you point through it at the ground (%.1f squares off)" % mid.distance_to(b.stage.look))
	b.stage.world.look_past(b.stage.cam.position, PackedVector4Array([Vector4(1, 2, 3, 0.9)]))
	look(on, 180.0)
	check(body.mat.get_shader_parameter("past_n") == 1 and body.mat.get_shader_parameter("past_at")[0] == Vector4(1, 2, 3, 0.9), "  and it opens before what walls open before")

	# ---- low walls, the unseen
	b.stage.set_low_walls(true)
	check(giants.bodies.is_empty(), "  low walls take it away")
	b.stage.set_low_walls(false)
	check(giants.bodies.has(key), "  and give it back")
	var n: int = g.w * g.h
	var r: Rect2i = giants._ground_of(l)
	var known := PackedByteArray()
	known.resize(n)
	var out := Vector2i(-1, -1)      # a square beside its ground, and one on it
	var own_cells: PackedByteArray = Landmarks.plan(s.stream, l).cells
	for i in n:
		known[i] = int(not r.has_point(Vector2i(i % g.w, i / g.w)))
	for i in own_cells.size():
		if own_cells[i] != Landmarks.KEEP and g._on_map(r.position + Vector2i(i % 40, i / 40)):
			out = r.position + Vector2i(i % 40, i / 40)
	g.fog = {"mode": "hard", "explored": known, "visible": known}
	g.fog_dm = false
	g.refresh()
	giants.sync()
	check(giants.bodies.is_empty() and giants.get_children().all(func(q): return q.is_queued_for_deletion()), "  nothing of it is in the scene while its ground has never been seen")
	known[out.y * g.w + out.x] = 1
	g.fog = {"mode": "hard", "explored": known, "visible": known}
	g.refresh()
	giants.sync()
	check(giants.bodies.has(key), "  one square of it seen, it is there")
	var gone := PackedByteArray()
	gone.resize(n)
	g.fog = {"mode": "hard", "explored": known, "visible": gone}
	g.refresh()
	giants.sync()
	check(giants.bodies.has(key) and giants.bodies[key].lit.w < 0.5, "  out of sight it is dim, as remembered ground is")

func _under() -> void:
	await start(4, "mountain")
	var down := Shots.crossing(s.stream, "upper", "d:")
	Shots.jump(down.cell + Vector2i(0, 3))
	var me: String = Session.engine.all_combatants().filter(func(c): return c.kind == "pc")[0].id
	Session.request({"type": "site_use", "cid": me, "npc": "x%s:descent" % str(down.key), "act": "cross"})
	Shots.quiet()
	Session._broadcast([])
	fill()
	check(giants.bodies.is_empty(), "no landmarks in the Underdark")
	var hues := {}
	var lamps := 0
	for q in b.stage.lights._known_lights(Session.vengine):
		if g._shining.has(q[0]):
			lamps += 1
			hues[g._shining[q[0]]] = q[4]
	check(lamps > 0 and hues.keys().all(func(k): return hues[k] == Lights3D.HUES[Lights3D.SHINING[k]]), "what glows there shines in its own colour (%d of them, %s)" % [lamps, hues.keys()])
	check(not g._props_in.values().any(func(list): return list.any(func(p): return str(p.k) == "lamp" and g._shining.has(Vector2i(int(p.x), int(p.y))))), "and has no lantern standing in it")

func _trees() -> void:
	var at := Vector2i(-1, -1)
	for i in g.w * g.h:
		var c := Vector2i(i % g.w, i / g.w)
		if c.x > 0 and s.cells[i] == EngineBase.WALL and s.cells[i - 1] == EngineBase.FLOOR:
			at = c
			break
	var i := at.y * g.w + at.x - 1
	var was: int = s.ground[i]
	var got := []
	for gc in [MapGenerator.G_SNOW, MapGenerator.G_AUTUMN]:
		s.ground[i] = gc
		got.append(g._season_by(at.x, at.y))
	s.ground[i] = was
	check(got == [MapGenerator.G_SNOW, MapGenerator.G_AUTUMN], "a tree beside snow or fallen leaves is in season")
