extends Node
## Headless: fog, light and hidden things in the 3D view (3D plan chat 9). What a player's 2D map hides isn't in their
## 3D scene: the whole scene is read off, node by node, before and after hiding things all over the map, and nothing in
## it may differ, however the camera stands. Then: the light is the 2D map's, coloured only by lights in sight; ground
## no longer known goes at once; the hour sets the sun.

const Dark := preload("res://tests/dark3d_shots.gd")
const Lights3D := preload("res://scripts/ui/lights_3d.gd")
const W := Dark.W
const H := Dark.H

var errors := 0
var b
var g
var s: Dictionary
var eng: CombatEngine

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func settle() -> void:
	if s.in_combat:
		eng.end_combat()
	Session._broadcast([])
	for i in 200:
		if not g.busy():
			break
		g.work(b.stage.look, 1000000)
	g.work(b.stage.look, 0)
	b.stage._pose_pieces(0.0)

func view(players: bool) -> void:
	b.fog_preview = players
	settle()

## Everything in the 3D scene, a line for each thing: what it is, where, its shape, words, colours and settings; and
## the pictures the ground is drawn from.
func scene_of() -> Dictionary:
	var out := {}
	_read(b.stage, out)
	var i := 0
	for pic in [g._idx_img, g.shade_img]:
		var px: PackedByteArray = pic.get_data()
		for y in H:
			out["%s picture row %d: %d" % [["ground", "light"][i], y, hash(px.slice(y * px.size() / H, (y + 1) * px.size() / H))]] = true
		i += 1
	out["reach %s glow %s" % [g._known.count(1), hash(g.glow)]] = true
	return out

func _read(n: Node, out: Dictionary) -> void:
	if n.is_queued_for_deletion():
		return
	var line := n.get_class()
	if n is Node3D:
		line += " at %s vis %s" % [n.global_transform, n.is_visible_in_tree()]
	elif n is CanvasItem:
		line += " vis %s" % n.is_visible_in_tree()
	if n is Label3D or n is Label:
		line += " says '%s'" % n.text
	if n is MeshInstance3D and n.mesh is ArrayMesh:
		line += " mesh %d" % hash(n.mesh.surface_get_arrays(0))
	if n is MultiMeshInstance3D and n.multimesh != null:
		line += " %d of it %s" % [n.multimesh.instance_count, n.get_meta("stand", b.stage.lights.flame_list)]
	if n is GeometryInstance3D and n.material_override is ShaderMaterial and n.material_override != g.mat_ground and n.material_override != g.mat_water:
		for p in ["col", "team", "hp", "alpha", "shade", "mode", "badge_n", "cross_out"]:
			line += " %s=%s" % [p, n.material_override.get_shader_parameter(p)]
	while out.has(line):
		line += "+"
	out[line] = true
	for ch in n.get_children():
		_read(ch, out)

## What is in one scene and not in the other.
func differ(a: Dictionary, c: Dictionary) -> Array:
	return a.keys().filter(func(k): return not c.has(k)) + c.keys().filter(func(k): return not a.has(k))

func turned(deg: float, tilt: float) -> Dictionary:
	b.stage.yaw = deg_to_rad(deg)
	b.stage.pitch = deg_to_rad(tilt)
	b.stage._aim_camera()
	b.stage._pose_pieces(0.0)
	return scene_of()

func says(scene: Dictionary, what: String) -> bool:
	return scene.keys().any(func(k): return k.contains(what))

func mult(c: Vector2i) -> Color:
	return g.shade_img.get_pixel(c.x, c.y)

func _ready() -> void:
	var who := Dark.dungeon()
	s = Session.state
	eng = Session.engine
	Session.add_monster("goblin", Vector2i(10, 6))
	b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().process_frame
	b._set_view_3d(true, false)
	b.stage.set_process(false)
	g = b.stage.world
	view(true)
	await get_tree().process_frame

	# ---- the party's own room and what it sees of the rest
	var known: PackedByteArray = b.fog_view.explored
	check(known.count(1) > 100 and known.count(0) > 300, "most of the dungeon has never been seen (%d of %d squares)" % [known.count(0), known.size()])
	var before := [turned(0, 50), turned(130, 22), turned(-75, 88)]
	check(before[0].size() > 20 and says(before[0], "Label3D") or before[0].size() > 20, "the scene can be read off (%d things)" % before[0].size())
	check(differ(before[0], turned(0, 50)).is_empty(), "and reads the same twice")

	# ---- hide things everywhere
	var dark := func(p: Vector2i) -> bool: return known[p.y * W + p.x] == 0
	for y in H:
		for x in W:
			var i := y * W + x
			if not known[i] and y >= 14 and (x + y) % 3:
				s.cells[i] = [EngineBase.WALL, EngineBase.WATER, EngineBase.PIT, EngineBase.DIFFICULT, EngineBase.FLOOR][(x * 7 + y) % 5]
			if not known[i]:
				s.ground[i] = 1 + (x * 5 + y) % 30
	var vault := Vector2i(6, 18)
	check(dark.call(vault) and dark.call(Vector2i(6, 12)) == false, "the vault is unseen, the wall before it is seen")
	MapObjects.place(eng, MapObjects.make("secret_door", Vector2i(6, 12), EngineBase.FLOOR))
	MapObjects.place(eng, MapObjects.make("trap", Vector2i(7, 7), EngineBase.FLOOR))
	MapObjects.place(eng, MapObjects.make_lamp(vault, 20, 20))
	MapObjects.place(eng, MapObjects.make("torch", vault + Vector2i(2, 0)))
	MapObjects.place(eng, MapObjects.make("npc", Vector2i(30, 12), EngineBase.FLOOR, {"name": "Zebulon", "icon": "hood"}))
	MapObjects.place(eng, MapObjects.make("npc", Vector2i(4, 5), EngineBase.FLOOR, {"name": "Quillfeather", "icon": "hood", "hidden": true}))
	s.props = s.get("props", []) + [{"k": "statue", "x": 8, "y": 17}, {"k": "crystal", "x": 30, "y": 20}, {"k": "brazier", "x": 4, "y": 19}]
	s.labels = [{"text": "Vault of Ozmar", "x": 6.5, "y": 17.5, "kind": "town"}]
	Session.add_monster("ogre", Vector2i(8, 19))
	Session.add_monster("orc", Vector2i(27, 12))
	Session.add_monster("goblin", Vector2i(9, 9))
	var mons: Array = s.combatants.values().filter(func(c): return c.kind != "pc")
	var lurker: Dictionary = mons[-1]
	lurker.name = "Lurker"
	s.combatants.erase(lurker.id)
	if not s.has("reserve"):
		s.reserve = {}
	s.reserve[lurker.id] = lurker
	who.torch.effects.append({"name": "Spiritual Weapon", "tag": "spiritual_weapon", "src": who.torch.id, "wpos": vault, "rounds": 10, "attack": 5, "dice": "1d8+3"})
	settle()
	check(b.fog_view.explored == known, "none of it changes what the party can see")
	var after := [turned(0, 50), turned(130, 22), turned(-75, 88)]
	for i in 3:
		var d := differ(before[i], after[i])
		check(d.is_empty(), "nothing hidden is in the players' 3D scene, camera %d %s" % [i + 1, str(d.slice(0, 4)).left(600)])
	check(b.stage.has_creature(lurker.id) and not b.stage.creature_shown(lurker.id) and not b.stage.standees[lurker.id].is_inside_tree(), "a hidden creature's piece is outside the scene")
	var hit := 0
	for y in range(0, 900, 60):
		for x in range(0, 1600, 60):
			var cid: String = b.stage.creature_at(Vector2(x, y))
			if cid != "" and cid in [lurker.id, mons[-2].id, mons[-3].id]:
				hit += 1
	check(hit == 0, "nor can one be pointed at")
	# The table view and a player at another computer get the same fog, never the DM's.
	b.stage.set_fog(b.fog_view, false, false, false)
	b.stage.redraw_changed()
	check(differ(after[2], turned(-75, 88)).is_empty(), "the table view's scene is the same")
	# Soft fog: the land is there, the creatures out of sight aren't.
	s.fog.mode = "soft"
	settle()
	var soft := scene_of()
	check(g._known.is_empty() and not b.stage.creature_shown(mons[-2].id) and not b.stage.standees[mons[-2].id].is_inside_tree(), "soft fog shows the land, not who is out of sight")
	check(not says(soft, "Lurker") and not says(soft, "Quillfeather"), "nor what is hidden in plain sight")
	s.fog.mode = "hard"

	# ---- the DM sees it all (so the reading above would have found it)
	view(false)
	var dm := scene_of()
	var lack: Array = ["Vault of Ozmar", "Zebulon", "Quillfeather", "Weapon"].filter(func(t): return not says(dm, t))
	check(lack.is_empty(), "the DM's scene has the hidden things %s" % str(lack))
	check(b.stage.standees[lurker.id].is_inside_tree() and is_equal_approx(b.stage.standees[lurker.id].mat.get_shader_parameter("alpha"), 0.35), "the lurker as a ghost")
	check(g._known.is_empty() and g.pieces.size() == 4, "and all the ground")
	# Back to the players' view: what they don't know is gone in the same frame, before anything is built again.
	b.fog_preview = true
	b._update_fog()
	b._sync_tokens([])
	check(g.pieces.values().all(func(p): return p.node.is_queued_for_deletion() or not p.node.visible) or g.pieces.is_empty(), "the DM looking as the players do: the unknown ground goes at once")
	settle()
	check(differ(after[2], turned(-75, 88)).is_empty(), "and the scene is the players' again")

	# ---- light
	var lit: PackedByteArray = g.light
	var bad := 0
	for y in H:
		for x in W:
			var m := mult(Vector2i(x, y))
			if known[y * W + x] == 0:
				bad += int(m.a > 0.0)
			else:
				var lum := (m.r * 0.299 + m.g * 0.587 + m.b * 0.114) * 1.3
				bad += int(m.a == 0.0 or absf(lum - [0.36, 0.7, 1.0][lit[y * W + x]]) > (0.3 if lit[y * W + x] == 1 else 0.13))
	check(bad == 0, "each square is as bright as the 2D map's light grid says (%d wrong)" % bad)
	var near: Vector2i = who.torch.pos + Vector2i(1, 0)
	check(mult(near).r > mult(near).b * 1.3, "torchlight is warm (%s)" % mult(near))
	check(b.stage.lights.mood == "under" and g.shade_at(who.torch.pos) == 1.0, "a dungeon has no moon")
	check(b.stage.lights.flame_list.all(func(f): return g.seen(floori(f[0].x), floori(f[0].z))) and b.stage.lights.flame_list.size() == 1, "one flame: the hall's lamp (%d)" % b.stage.lights.flame_list.size())
	# A torch carried where nobody sees who carries it: the squares are as bright, but not coloured.
	var pc2: Dictionary = s.combatants.values().filter(func(c): return c.kind == "pc")[1]
	var n0: int = b.stage.lights._known_lights(Session.vengine).size()
	mons[-3].pos = Vector2i(18, 12)
	eng.add_effect(mons[-3], {"name": "Torch (lit)", "src": mons[-3].id, "light_uid": "t2", "light_ft": 40, "light_bright": 20, "light_id": "torch", "rounds": 600, "tick_cid": mons[-3].id})
	settle()
	if not b.fog_view.visible[12 * W + 18]:
		check(b.stage.lights._known_lights(Session.vengine).size() == n0, "a light carried out of sight gives no colour away")
	else:
		check(false, "(the ogre should stand out of sight)")
	view(false)
	check(b.stage.lights._known_lights(Session.vengine).size() >= n0 + 2, "the DM sees whose it is")
	view(true)
	# Walls stop the colour as they stop the light.
	check(not g.glow.has(6 * W + 0) and not g.glow.has(18 * W + 6), "colour doesn't go through walls")
	who.torch.effects = who.torch.effects.filter(func(e): return str(e.get("tag", "")) == "spiritual_weapon")
	pc2.senses = "darkvision 60 ft."
	settle()
	check(mult(near).b > mult(near).r and g.light[near.y * W + near.x] == Lighting.DIM, "without the torch the elf's eyes see it dim and cold")
	b.queue_free()
	Session.leave()
	await get_tree().process_frame

	# ---- the hour
	var cal := {"clock": 0, "cal": GameCalendar.fresh({"clock": 0}, true)}
	for e in [[12, "day"], [18, "dusk"], [23, "night"], [5, "dawn"]]:
		cal.cal.offset = e[0] * GameCalendar.HOUR
		cal.light = GameCalendar.day_light(cal)
		check(Lights3D.mood_of(cal) == e[1], "%d:00 is %s" % [e[0], e[1]])
	check(Lights3D.mood_of({"light": "dark"}) == "under" and Lights3D.mood_of({"light": "dim"}) == "gloom" and Lights3D.mood_of({}) == "day", "a map with no hours: a lit room, a gloomy one, a dark one")
	print("HIDDEN3D DONE errors=%d" % errors)
	get_tree().quit(1 if errors > 0 else 0)
