extends Node
## Headless: spell effects in the 3D view (3D plan chat 12). Every effect the battle screen can ask for plays and clears
## itself away; bolts leave from one creature's card and land on another's; zones, auras, doubles, ropes, sensors and
## the manifested mind stand where the 2D map shows them; nothing of them shows on ground never seen, nor that there is
## more of them there; numbers stay flat on the screen from any side.

const Shots := preload("res://tests/spells3d_shots.gd")
const Vfx := preload("res://scripts/ui/vfx.gd")
const Spells3D := preload("res://scripts/ui/spells_3d.gd")
const W := Shots.W
const H := Shots.H

var errors := 0
var b
var st
var g
var s: Dictionary

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func settle() -> void:
	Session._broadcast([])
	for i in 200:
		if not g.busy():
			break
		g.work(st.look, 1000000)
	st._pose_pieces(0.0)

func mid(c: Dictionary) -> Vector2:
	return Vector2(c.pos) + Vector2.ONE * int(c.sz) * 0.5

## Play what is on for `t` seconds, a frame at a time. Returns the most shapes seen in one frame, and where they were.
func play(t: float) -> Array:
	var most := 0
	var box := AABB()
	while t > 0.0:
		st.effects.tick(1.0 / 60.0, st.cam)
		t -= 1.0 / 60.0
		var m = st.effects.shapes.mesh
		if m != null:
			var v: PackedVector3Array = m.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			most = maxi(most, v.size())
			for p in v:
				box = AABB(p, Vector3.ZERO) if box == AABB() else box.expand(p)
	return [most, box]

func words(node: Node) -> Array:
	return node.find_children("*", "Label3D", true, false).map(func(l): return l.text)

## All that stands in the scene for spells, as text.
func scene() -> String:
	var out: Array = []
	for n in st.spells.find_children("*", "", true, false):
		if not n.is_queued_for_deletion():
			var at := Vector3.ZERO if not n is Node3D else (n as Node3D).position
			out.append("%s %s %s" % [n.get_class(), at, hash((n as MeshInstance3D).mesh.surface_get_arrays(0)) if n is MeshInstance3D else (n.text if n is Label3D else "")])
	for k in st.extras:
		out.append("piece %s" % k)
	out.append(str(hash(st.spells.tints)))
	return "\n".join(out)

func _ready() -> void:
	var who := Shots.board()
	s = Session.state
	s.fog = {"mode": "off"}
	b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().process_frame
	b._set_view_3d(true, false)
	st = b.stage
	st.set_process(false)
	g = st.world
	settle()
	await get_tree().process_frame
	st.center_on(Vector2(14, 11))
	st.set_zoom(0.9)

	# ---- effects
	var styles: Array = Vfx.MELEE_STYLES + Vfx.MAGIC + Vfx.PHYSICAL_PROJECTILES + ["heal", "buff", "teleport", "rage", "", "nonsense"]
	var dull: Array = []
	var left: Array = []
	for style in styles:
		var col := Vfx.color_for(style, Color.WHITE)
		for what in ["melee", "bolt", "area", "burst"]:
			match what:
				"melee":
					st.fx_melee(mid(who.a), mid(who.goblin), style, col)
				"bolt":
					var t: float = st.fx_projectile(mid(who.a), mid(who.ogre), style, col)
					if absf(t - Vfx.travel_time(mid(who.a).distance_to(mid(who.ogre)) * 64.0, style)) > 0.001:
						dull.append(style + " time")
				"area":
					st.fx_area(Vector2(14, 11), s.zones[0].cells, col, style)
				"burst":
					st.fx_burst(mid(who.b), col, style)
			if play(0.4)[0] < 4:
				dull.append("%s %s" % [what, style])
			play(2.6)
			if not st.effects.live.is_empty() or st.effects.shapes.mesh != null or st.effects.get_children().any(func(q): return q != st.effects.shapes and q != st.effects._through and not q.is_queued_for_deletion()):
				left.append("%s %s" % [what, style])
	check(dull.is_empty(), "every style shows as a swing, a bolt, a blast and a burst, for as long as in 2D %s" % str(dull))
	check(left.is_empty(), "and leaves nothing behind %s" % str(left))
	for f in [func(): st.fx_hit(mid(who.ogre), Color.WHITE, true), func(): st.fx_death(mid(who.goblin)), func(): st.fx_cast_circle(mid(who.c), Color.WHITE)]:
		f.call()
		check(play(0.3)[0] > 20, "a hit, a death and a casting circle show")
		play(2.0)

	# A bolt goes from card to card, up to someone flying.
	st.standees[who.goblin.id].data.alt = 15
	for i in 200:
		st._pose_pieces(0.05)
	var from: Vector3 = st.standees[who.a.id].middle()
	var to: Vector3 = st.standees[who.goblin.id].middle()
	check(to.y > 3.0, "the goblin flies (%.1f)" % to.y)
	st.fx_projectile(mid(who.a), mid(who.goblin), "bow", Color.WHITE)
	st.effects.tick(0.01, st.cam)
	var early: AABB = st.effects.shapes.mesh.get_aabb()
	st.effects.tick(st.effects.live[0].dur - 0.02, st.cam)
	var late: AABB = st.effects.shapes.mesh.get_aabb()
	check(early.grow(0.5).has_point(from) and not early.grow(0.5).has_point(to) and late.grow(0.5).has_point(to), "an arrow leaves one card and arrives at the other")
	play(2.0)
	who.goblin.alt = 0
	# The map grows under it: it stays on its creature.
	st.fx_burst(mid(who.b), Color.WHITE, "fire")
	play(0.05)
	var was: Vector3 = st.effects.shapes.mesh.get_aabb().get_center()
	st.effects.shift(Vector2i(20, 0))
	st.effects.tick(0.0, st.cam)
	check(absf(st.effects.shapes.mesh.get_aabb().get_center().x - was.x - 20.0) < 1.5, "when the map grows, what is playing moves along")
	play(2.0)

	# Numbers: on the screen by the creature, the same size from any side.
	for deg in [0, 130, -80]:
		st.turn(deg_to_rad(deg) - st.yaw)
		st._pose_pieces(0.0)
		b._spawn_float({"cid": who.ogre.id, "text": "-9", "color": "#ffffff"})
		st._place_notes()
		var l = st.notes[-1].node
		var q: Vector3 = st._project(st.standees[who.ogre.id].middle())
		check(l is Label and l.position.distance_to(Vector2(q.x, q.y)) < 60.0 and l.get_theme_font_size("font_size") == 26, "a number stands by its creature, seen from %d degrees" % deg)
		play(1.5)

	# ---- what spells leave standing
	st.turn(-st.yaw)
	settle()
	var names := words(st.spells)
	for z in s.zones:
		check((z.name in names) == (not z.get("hidden", false)), "%s %s" % [z.name, "stands" if not z.get("hidden", false) else "(hidden in 2D too) doesn't show"])
	check("Mind" in names and "Rope Trick" in names, "the manifested mind and the rope stand")
	check(st.spells.parts.keys().any(func(k): return k.begins_with("sensor")) and st.spells.parts.keys().any(func(k): return k.begins_with("aura")), "so do the scrying sensor and the aura")
	var doubles: Array = st.extras.keys().filter(func(k): return k.begins_with("double"))
	check(doubles.size() == 2 and st.extras[doubles[0]]._alpha < 0.6 and st.extras[doubles[0]].tag.text == "Duplicate", "two faint duplicates")
	var kinds := func(what: String) -> Array: return st.spells.parts[what].node.get_children().filter(func(n): return n.has_meta("kind")).map(func(n): return n.get_meta("kind"))
	check(Spells3D.MIST in kinds.call("zonez1") and Spells3D.MIST in kinds.call("zonez2") and Spells3D.FLAME in kinds.call("zonez3") and Spells3D.THORN in kinds.call("zonez4") and Spells3D.BEAM in kinds.call("zonez5") and kinds.call("zonez7") == [Spells3D.FENCE] + ([Spells3D.SPARK] if kinds.call("zonez7").size() > 1 else []), "mist, darkness, flames, thorns and light, each by its kind")
	check(st.spells.tints.any(func(t): return t[0].has(Vector2(2, 3))) and not st.spells.tints.any(func(t): return t[0].has(Vector2(2, 9))), "their squares are tinted")
	var before: Node = st.spells.parts.zonez1.node
	settle()
	check(st.spells.parts.zonez1.node == before, "nothing is laid out again when nothing changed")
	s.zones.remove_at(0)
	who.b.effects.clear()
	s.ropes = []
	settle()
	check(not st.spells.parts.has("zonez1") and not "Rope Trick" in st.spells.parts.keys() and st.extras.keys().all(func(k): return not k.begins_with("double")), "and they go when they end")

	# A great area doesn't cost the earth.
	var big := Shots.zone("big", "Storm of Vengeance", "storm_of_vengeance", Rect2i(1, 1, 30, 18), "#7aa8ff", {"trigger": "none", "obscure": "fog"})
	s.zones.append(big)
	settle()
	var n := 0
	for c in st.spells.parts.zonebig.node.get_children():
		if c is MeshInstance3D and int(c.get_meta("kind")) != Spells3D.FENCE:
			n += c.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size() / 4
	check(n > 100 and n < Spells3D.MOST * 1.5, "a zone of 540 squares has %d wisps" % n)
	s.zones.erase(big)

	# ---- hidden things: a zone half in the dark, more things where nobody has looked
	s.zones = [Shots.zone("half", "Fog Cloud", "fog_cloud", Rect2i(4, 12, 6, 6), "#c8a0ff", {"trigger": "none"})]
	for y in range(1, H):
		s.cells[y * W + 18] = EngineBase.WALL
	who.ogre.pos = Vector2i(25, 10)
	s.fog = {"mode": "hard", "shared": true, "range": 0}
	s.fog_seen = {}
	b.fog_preview = true
	settle()
	var known: PackedByteArray = b.fog_view.explored
	check(known[10 * W + 25] == 0 and known[15 * W + 5] == 1, "the east room has never been seen")
	s.zones[0].cells.append_array(range(10, 19).map(func(x): return Vector2i(x, 14)))
	settle()
	var one := scene()
	var far: Array = Shots.zone("", "", "", Rect2i(20, 5, 8, 8), "", {}).cells
	s.zones[0].cells.append_array(far)
	s.zones.append(Shots.zone("dark", "Wall of Fire", "wall_of_fire", Rect2i(21, 3, 6, 2), "#ff7a2a", {}, "wall"))
	s.ropes = [{"id": "r9", "pos": Vector2i(24, 14), "name": "Rope Trick"}]
	who.ogre.effects.append({"id": "q1", "name": "x", "src": "", "rounds": 9, "tick_cid": "none", "aura": {"radius": 60}})
	who.b.effects.append({"id": "q2", "name": "x", "src": "", "rounds": 9, "tick_cid": "none", "tag": "duplicity", "dups": [Vector2i(26, 12)]})
	who.c.effects.append({"id": "q3", "name": "x", "src": "", "rounds": 9, "tick_cid": "none", "tag": "manifest_mind", "pos": Vector2i(22, 12)})
	settle()
	check(b.fog_view.explored == known, "none of it changes what the party can see")
	check(scene() == one, "nothing a spell left where nobody has looked is in the players' 3D scene, nor that a zone goes on there")
	st.fx_burst(mid(who.ogre), Color.WHITE, "fire")
	st.fx_hit(mid(who.ogre), Color.WHITE, true)
	st.fx_area(mid(who.ogre), far, Color.WHITE, "fire")
	check(st.effects.live.is_empty(), "nor does a blow or a blast there show")
	st.fx_projectile(mid(who.ogre), mid(who.a), "fire", Color.WHITE)
	var box: AABB = play(0.6)[1]
	check(box.end.x < 19.5 and box.size.x > 1.0, "a bolt out of the dark shows from where the known ground begins (%.1f)" % box.end.x)
	play(2.0)
	b.fog_preview = false
	settle()
	check("Wall of Fire" in words(st.spells) and st.spells.parts.has("ropes") == false and st.extras.keys().any(func(k): return k.begins_with("double")), "the DM sees them")
	# A caster out of sight: no circle gives away where it stands.
	b.fog_preview = true
	settle()
	b._on_state([{"t": "sfx", "name": "cast", "cid": who.ogre.id}])
	for i in 5:
		await get_tree().process_frame
	check(st.effects.live.is_empty(), "nor does the circle of a caster out of sight")
	b.queue_free()
	Session.leave()
	await get_tree().process_frame
	print("SPELLS3D DONE errors=%d" % errors)
	get_tree().quit(1 if errors > 0 else 0)
