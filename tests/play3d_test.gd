extends Node
## Headless: playing in 3D (3D plan chat 8), through real mouse events on stepped ground. The right square and the
## right creature are picked from four sides; dragging turns or slides the view and never acts, clicking acts and
## never moves the view; marks lie on the ground at its height and on nothing never seen; menus open to the right of
## their square whichever way the view is turned; and a fight is played to its end with mouse and keys.

const Board := preload("res://tests/play3d_shots.gd")
const Ground3D := preload("res://scripts/ui/ground_3d.gd")
const Marks3D := preload("res://scripts/ui/marks_3d.gd")

var errors := 0
var b
var st
var eng: CombatEngine
var s: Dictionary
var on: Dictionary

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func hover(p: Vector2) -> Vector2i:
	Board.move_mouse(b, p)
	return st.marks.hover

func key(code: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.pressed = true
	get_viewport().push_input(e)

## Whether a point of the world can be seen from the camera: nothing stands before it, neither ground nor cards.
func in_view(p: Vector3) -> bool:
	var q: Vector3 = st._project(p)
	var vp: Vector2 = b.get_viewport_rect().size
	if q.z <= 0.0 or q.x < 5 or q.y < 5 or q.x > vp.x - 5 or q.y > vp.y - 5:
		return false
	var far: float = st.cam.position.distance_to(p)
	st.world.pick(st.cam.position, st._ray(Vector2(q.x, q.y)), st.look_y)
	return st.world.pick_t > far - 0.05

## Whether another card stands before creature `cid`'s at a screen position.
func covered(cid: String, p: Vector2) -> bool:
	var dir: Vector3 = st._ray(p)
	var mine: float = st.standees[cid].hit_at(st.cam.position, dir)
	for id in st.standees:
		if id != cid and st.standees[id].hit_at(st.cam.position, dir) < mine:
			return true
	return false

func ink_of(what: String) -> PackedVector3Array:
	var out := PackedVector3Array()
	if st.lines.parts.has(what):
		for n in st.lines.parts[what].node.get_children():
			if n is MeshInstance3D and out.is_empty():
				for v in n.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
					out.append(v + st.lines.parts[what].node.position)
	return out

func fight_step() -> void:
	var t0 := Time.get_ticks_msec()
	while (b.playing or not b.event_queue.is_empty() or st.walking()) and Time.get_ticks_msec() - t0 < 15000:
		await get_tree().process_frame

func _ready() -> void:
	on = await Board.board(self)
	b = on.b
	st = b.stage
	eng = Session.engine
	s = Session.state
	b._map_only(true)
	b.hud.visible = false   # the map alone: its panels would take some of the clicks
	var at: Vector2i = on.at
	var g: Ground3D = st.world
	while g.busy():
		g.work(st.look, 1000000)
	check(st.is_3d() and int(on.steps) >= 3, "a slope with %d different heights" % on.steps)

	# ---- the square under the pointer, from four sides
	for yaw in [20, 110, 200, 290]:
		for tilt in [35, 60]:
			Board.look(b, Vector2(at), yaw, tilt, 1.0)
			var tried := 0
			var right := 0
			for dy in range(-4, 5):
				for dx in range(-6, 7):
					var c := at + Vector2i(dx, dy)
					var mid := Vector3(c.x + 0.5, g.stand_y(c.x, c.y), c.y + 0.5)
					var p: Vector2 = Board.on_square(b, c)
					if not in_view(mid) or not st._piece_under(p).is_empty():
						continue
					tried += 1
					if hover(p) == c:
						right += 1
			check(tried > 60 and right == tried, "turned %d, tilted %d: the pointer on a square's middle marks that square (%d of %d)" % [yaw, tilt, right, tried])
			# Every creature by its card, and with it the ground it stands on.
			var cards := 0
			var hit := 0
			for c in eng.all_combatants():
				if not c in on.pcs and not c in on.foes:
					continue
				var p: Vector2 = Board.on_card(b, c.id)
				if not in_view(st.standees[c.id].middle()) or covered(c.id, p):
					continue
				cards += 1
				var cell := hover(p)
				if st.creature_at(p) == c.id and cell in eng.occupied_cells(c) and b._creature_at_pointer(cell).get("id", "") == c.id:
					hit += 1
			check(cards >= 6 and hit == cards, "and on a creature's card, that creature (%d of %d)" % [hit, cards])
	# A card before another square: the creature, but the ground behind it for tools that work on the ground.
	Board.look(b, Vector2(at), 0, 30, 1.0)
	var foe: Dictionary = on.foes[0]
	var top: Vector3 = st.standees[foe.id].crown()
	var q: Vector3 = st._project(top.lerp(st.standees[foe.id].middle(), 0.15))
	var tip := Vector2(q.x, q.y)
	check(hover(tip) == Vector2i(foe.pos) and st.marks.piece == foe.id, "the top of a card is its creature's square, not the one behind it")
	b._set_mode("place_monster")
	check(hover(tip).y < int(foe.pos.y) and st.marks.piece == "", "but placing a monster there means the ground behind")
	b._cancel_mode()

	# ---- buttons: a click acts, a drag moves the view
	b.control_cid = on.pcs[0].id
	b._refresh_ui()
	s.stream.erase("next")
	var from: Vector2i = on.pcs[0].pos
	var to := from + Vector2i(1, -1)
	Board.look(b, Vector2(at), 30, 50, 1.0)
	var yaw0: float = st.yaw
	var look0: Vector2 = st.look
	Board.drag(b, Vector2(500, 300), Vector2(700, 340), MOUSE_BUTTON_RIGHT)
	check(st.yaw < yaw0 - 1.0 and st.pitch > deg_to_rad(51) and st.look == look0, "a right-drag turns and tilts")
	var held: Vector2 = st._on_level(Vector2(700, 420))
	Board.drag(b, Vector2(700, 420), Vector2(620, 380), MOUSE_BUTTON_LEFT)
	check(st._on_level(Vector2(620, 380)).distance_to(held) < 0.05 and eng.C(on.pcs[0].id).pos == from, "a left-drag slides the view, the ground staying under the pointer, and nobody walks")
	check(b.held.is_empty() and not b.turning and not b.sliding, "and it is over when the button is up")
	Board.look(b, Vector2(at), 30, 50, 1.0)
	b.selected_cid = ""
	Board.click(b, Board.on_card(b, on.pcs[1].id))
	check(b.selected_cid == on.pcs[1].id and st.yaw == deg_to_rad(30) and st.look == Vector2(at), "a click on a card picks the creature and leaves the view alone")
	Board.click(b, Board.on_card(b, foe.id) + Vector2(2, 2))
	check(b.enemy_card != null and b.enemy_card_cid == foe.id, "a click on a foe opens its card")
	b._process(0.016)
	var fr: Rect2 = st.square_rect(foe.pos, foe.id)
	var in_x := clampf(fr.position.x + fr.size.x * 1.2, b._left_edge(), b._right_edge())
	check(b.enemy_card != null and b.enemy_card.position.x >= minf(in_x, b._right_edge() - b.enemy_card.size.x) - 1.0, "beside the foe")
	b._close_enemy_card()

	# ---- marks: over the steps, at their height
	eng.start_combat()
	for i in 20:
		if eng.current().get("id", "") == on.pcs[0].id:
			break
		s.turn = posmod(int(s.turn) + 1, s.order.size())
	Session._broadcast([])
	await fight_step()
	var me: Dictionary = eng.current()
	b.control_cid = me.id
	b._refresh_ui()
	check(me.id == on.pcs[0].id and not st.marks.reach_cells.is_empty(), "on its turn a hero's range is marked")
	var far := Vector2i(me.pos)
	for c: Vector2i in st.marks.reach_cells:
		if g._ground_ft(c.x, c.y) != g._ground_ft(me.pos.x, me.pos.y) and eng.creature_at(c).is_empty() and (far == me.pos or Vector2(c).distance_to(me.pos) > Vector2(far).distance_to(me.pos)):
			far = c
	Board.look(b, Vector2(at), 0, 70, 0.9)
	check(hover(Board.on_square(b, far)) == far and st.marks.path_cells.size() > 1, "pointing at a square in reach shows the way there")
	var line := ink_of("path")
	var off_ground := 0
	var heights := {}
	for v in line:
		var near_step := false
		for d in [Vector2(0.01, 0), Vector2(-0.01, 0), Vector2(0, 0.01), Vector2(0, -0.01), Vector2.ZERO]:
			if absf(g.stand_y(floori(v.x + d.x), floori(v.z + d.y)) - v.y) < 0.001:
				near_step = true
		if not near_step:
			off_ground += 1
		heights[snappedf(v.y, 0.01)] = true
	check(line.size() > 8 and off_ground == 0 and heights.size() > 1, "the path lies on the ground, up and down its steps (%d points, %d heights)" % [line.size(), heights.size()])
	var key0: int = st.lines.parts.path.key
	st.redraw_marks()
	check(st.lines.parts.path.key == key0, "and isn't laid again while nothing changes")

	# ---- aiming: turning the view keeps the aim, a right-click puts it away
	b.pending = {"action": {"id": "x", "name": "Test blast", "kind": "spell", "target": "point", "range": 60, "area": {"shape": "sphere", "size": 10}, "slots": []}, "slot": 1, "opts": {}, "targets": [], "max": 1}
	b._set_mode("target")
	for yaw in [0, 90, 180, 270]:
		Board.look(b, Vector2(at), yaw, 60, 1.0)
		var spot := Vector2(at) + Vector2(0.8, 0.85)
		hover(st.to_screen(spot))
		var want := at + Vector2i(1, 1)
		check(st.marks.aim_corner == want and st.marks.area_cells.size() == 16, "turned %d: a sphere starts from the corner nearest the pointer" % yaw)
	var ring := ink_of("range")
	check(not ring.is_empty(), "with its range around the caster")
	hover(Board.on_card(b, foe.id))
	var cc: Vector2i = st.marks.aim_corner - Vector2i(foe.pos)
	check(cc.x >= 0 and cc.y >= 0 and cc.x <= 1 and cc.y <= 1 and Vector2i(foe.pos) in st.marks.area_cells, "pointed at a creature's card, from a corner of its square")
	Board.drag(b, Vector2(600, 300), Vector2(760, 300), MOUSE_BUTTON_RIGHT)
	Board.drag(b, Vector2(600, 300), Vector2(560, 330), MOUSE_BUTTON_LEFT)
	check(b.mode == "target" and not b.pending.is_empty(), "turning and sliding the view keep the aim")
	Board.click(b, Vector2(600, 300), MOUSE_BUTTON_RIGHT)
	check(b.mode == "", "a right-click puts it away")
	check(ink_of("range").is_empty() and ink_of("corner").is_empty(), "and its marks go")

	# ---- the pointer keeps up when the camera moves under it
	Board.look(b, Vector2(at), 0, 60, 1.0)
	var still := Vector2(820, 420)
	var was := hover(still)
	st.view_moved()
	st.turn(1.2)
	b._follow_view()
	var now := Vector2i(st.point_at(still, true).floor())
	check(st.marks.hover == now and now != was, "turning by key moves the mark to what is under the pointer now")

	# ---- menus
	var door: Vector2i = Vector2i(me.pos) + Vector2i(1, 0)
	MapObjects.place(eng, MapObjects.make("door", door, EngineBase.FLOOR))
	Session._broadcast([])
	while g.busy():
		g.work(st.look, 1000000)
	for yaw in [0, 90, 180, 270]:
		Board.look(b, Vector2(door), yaw, 45, 1.4)
		var r: Rect2 = st.square_rect(door)
		var up: Vector3 = st._project(Vector3(door.x + 0.5, g.stand_y(door.x, door.y) + 1.6, door.y + 0.5))
		var p := Vector2(up.x, up.y)
		check(hover(p) == door, "turned %d: the pointer near a door's top is on the door" % yaw)
		Board.click(b, p, MOUSE_BUTTON_RIGHT)
		var pms: Array = b.ui.find_children("*", "PopupMenu", true, false).filter(func(m): return m.visible and m.item_count > 1)
		check(pms.size() == 1 and pms[0].position.x >= int(r.end.x) - 1 and pms[0].position.x < r.end.x + r.size.x and absf(pms[0].position.y - r.position.y) < 3.0, "and its menu opens beside it, on the right")
		for m in pms:
			m.hide()
		await frames(2)
	st.set_low_walls(true)
	check(g._thing(door.x, door.y)[0] < 0.3, "low walls: a door is a stump to the pointer too")
	st.set_low_walls(false)

	# ---- ruler, drawing, pings, goals
	key(KEY_R)
	Board.look(b, Vector2(at), 0, 60, 1.0)
	var r0 := at + Vector2i(-2, 3)
	var r1 := at + Vector2i(3, 2)
	Board.drag(b, Board.on_square(b, r0), Board.on_square(b, r1), MOUSE_BUTTON_LEFT)
	check(b.mode == "ruler" and st.marks.ruler == [r0, r1] and st.look == Vector2(at), "R: a left-drag measures and doesn't slide the view")
	check(st.lines.tags.ruler.node.text == "25 ft" and not ink_of("ruler").is_empty(), "with its length beside it")
	Board.drag(b, Vector2(600, 300), Vector2(700, 300), MOUSE_BUTTON_RIGHT)
	check(b.mode == "ruler" and st.marks.ruler == [r0, r1], "a right-drag turns the view and keeps the ruler")
	# The pointer on the sky, or on ground near the horizon: the line stops just off the map (it used to be cut at
	# every square all the way there, and the view froze).
	var slowest := 0
	for off_map in [Vector2i(-9999, -9999), Vector2i(40000, 30000)]:
		st.marks.ruler = [r0, off_map]
		var t_far := Time.get_ticks_msec()
		st.redraw_marks()
		slowest = maxi(slowest, Time.get_ticks_msec() - t_far)
	check(slowest < 25, "a ruler pulled to the horizon or the sky is drawn at once (%d ms)" % slowest)
	st.marks.ruler = [r0, r1]
	st.redraw_marks()
	key(KEY_P)
	check(not st.lines.tags.has("ruler") and ink_of("ruler").is_empty(), "it goes away with its number")
	Board.look(b, Vector2(at), 0, 60, 1.0)
	Board.drag(b, Board.on_square(b, r0), Board.on_square(b, r1), MOUSE_BUTTON_LEFT)
	check(s.get("drawings", []).size() == 1, "P: a left-drag draws")
	key(KEY_ESCAPE)
	st.lines.work(100000)
	var drawn: Array = st.lines.parts.keys().filter(func(k): return k.begins_with("line"))
	check(drawn.size() == 1 and not ink_of(drawn[0]).is_empty(), "and the line lies on the ground")
	var n_lines := ink_of(drawn[0]).size()
	Session.request({"type": "draw_erase", "id": int(s.drawings[0].id)})
	st.redraw_changed()
	check(n_lines > 8 and not st.lines.parts.has(drawn[0]), "until it is erased")
	st.add_ping(r1, Color.RED, "Mira")
	st.set_shared_ruler(9, r0, r1, "Bren", Color.GREEN)
	st.lines.tick(0.1)
	check(not ink_of("pings").is_empty() and st.lines.tags.ping0.node.text == "Mira" and st.lines.tags.ruler9.node.text == "Bren: 25 ft", "pings and other people's rulers, with their names")
	st.lines.tick(5.0)
	st.lines.tick(0.1)
	check(ink_of("pings").is_empty() and not st.lines.tags.has("ping0") and not st.lines.tags.has("ruler9") and st.lines.rulers.is_empty(), "both fade")
	st.set_goal(r0)
	check(not ink_of("goal").is_empty(), "the opening's goal has its gold rings")
	st.set_goal(Vector2i(-1, -1))
	check(ink_of("goal").is_empty(), "and loses them")
	var goal_at := at + Vector2i(0, 2)
	s["quests"] = s.get("quests", []) + [{"id": "zz", "title": "Test hunt", "status": "active", "target": {"kind": "kill", "wpos": [goal_at.x + int(s.stream.ox), goal_at.y + int(s.stream.oy)]}}]
	Session._broadcast([])
	var quest: Array = st.lines.parts.keys().filter(func(k): return k.begins_with("questzz"))
	check(quest.size() == 1 and not ink_of(quest[0]).is_empty(), "a quest's goal too, with its name")
	var names: Array = st.lines.parts[quest[0]].node.find_children("*", "Label3D", true, false)
	check(names.size() == 1 and names[0].text == "Quest: Test hunt", "above it")

	# ---- the map grows to the west: marks move with it
	var y_goal := ink_of(quest[0])[0]
	st.lines.shift(Vector2i(20, 0))
	check(ink_of(quest[0])[0].is_equal_approx(y_goal + Vector3(20, 0, 0)), "marks move along when the map grows to the west")
	st.redraw_changed()
	check(ink_of(quest[0])[0].is_equal_approx(y_goal), "and are laid out again from the state")

	# ---- nothing on squares never seen
	b.fog_preview = true
	s.fog = {"mode": "hard", "shared": true, "range": 0}
	var hid := Vector2i(-1, -1)
	Session._broadcast([])
	st.redraw_changed()
	for y in range(5, int(s.h) - 5):
		for x in range(5, int(s.w) - 5):
			if hid.x < 0 and not g.seen(x, y) and not g.seen(x + 3, y + 3) and not g.seen(x - 3, y - 3) and not g.seen(x + 3, y - 3) and not g.seen(x - 3, y + 3):
				hid = Vector2i(x, y)
	s.quests[-1].target.wpos = [hid.x + int(s.stream.ox), hid.y + int(s.stream.oy)]
	s.labels = [{"x": hid.x + 0.5, "y": hid.y + 0.5, "text": "The Lost Vault", "kind": ""}, {"x": me.pos.x + 0.5, "y": me.pos.y + 0.5, "text": "Here", "kind": "tavern"}]
	Session._broadcast([])
	st.redraw_changed()
	check(hid.x >= 0 and st.lines.parts.keys().filter(func(k): return k.begins_with("quest")).is_empty(), "a goal on ground never seen isn't in the scene")
	var shown: Array = st.lines.parts.labels.node.get_children().filter(func(n): return n.visible).map(func(n): return n.text)
	check(shown == ["Here"], "nor a place's name there %s" % str(shown))
	b.fog_preview = false
	s.fog = {"mode": "off"}
	s.quests.pop_back()
	s.labels = []
	Session._broadcast([])

	await _fight()
	b.queue_free()
	Session.leave()
	CharacterStore.delete_campaign(Board.GAME)
	await get_tree().process_frame
	print("PLAY3D DONE errors=%d" % errors)
	get_tree().quit(1 if errors > 0 else 0)

## A whole fight with mouse and keys: each hero walks up to a foe and strikes it, turn after turn, from a view turned
## another way every time. Foes play themselves.
func _fight() -> void:
	MapObjects.list(s).clear()
	Session._broadcast([])
	Session.auto_monsters = true
	for f in on.foes:
		f.hp = mini(f.hp, 12)
	for p in on.pcs:
		p.max_hp = 200   # (this is about the controls, not the odds)
		p.hp = 200
		p.toggles["auto_fix"] = {}   # nobody is there to answer questions
		for id in EngineBase.FIX_NAMES:
			p.toggles.auto_fix[id] = "never"
	Session._broadcast([])
	Session._maybe_run_ai()
	var strikes := 0
	var walks := 0
	var turns := 0
	var view := 0
	var t0 := Time.get_ticks_msec()
	while s.in_combat and turns < 80 and Time.get_ticks_msec() - t0 < 200000:
		await fight_step()
		await frames(2)
		if not s.in_combat:
			break
		var c: Dictionary = eng.current()
		if not c in on.pcs:
			await get_tree().create_timer(0.05).timeout   # foes and the town's watch play themselves
			continue
		turns += 1
		view += 1
		var foes: Array = on.foes.filter(func(f): return eng.alive(f))
		if foes.is_empty():
			break
		foes.sort_custom(func(x, y): return eng.dist(c, x) < eng.dist(c, y))
		var f: Dictionary = foes[0]
		Board.look(b, Vector2(c.pos), view * 77, 55, 0.8)
		Board.click(b, Board.on_card(b, c.id))
		if b.control_cid != c.id:
			check(false, "a click on %s takes control of them" % c.name)
			b.control_cid = c.id
		# Walk: the square in reach nearest the foe that shows on screen.
		if eng.dist(c, f) > 5:
			b._refresh_ui()
			var best := Vector2i(-1, -1)
			for cell: Vector2i in st.marks.reach_cells:
				if best.x >= 0 and Vector2(cell).distance_to(f.pos) >= Vector2(best).distance_to(f.pos):
					continue
				if eng.creature_at(cell).is_empty() and hover(Board.on_square(b, cell)) == cell and st.marks.path_cells.size() > 1:
					best = cell
			if best.x >= 0 and best != Vector2i(c.pos):
				Board.click(b, Board.on_square(b, best))
				await fight_step()
				walks += 1
				if Vector2i(c.pos) != best and eng.alive(c):
					print("  note: %s stopped at %s on the way to %s" % [c.name, c.pos, best])
		# Strike: a number key, then the foe's card.
		if s.in_combat and eng.current().get("id", "") == c.id and eng.alive(f):
			b._refresh_ui()
			Board.look(b, Vector2(c.pos), view * 77, 55, 0.8)
			var act: Dictionary = {}
			for a in eng.get_actions(c):
				if a.enabled and str(a.target) == "enemy" and str(a.kind) in ["weapon", "attack"] and b._valid_target(c, a, f):
					act = a
					break
			if not act.is_empty():
				b._on_action_pressed(act)
				if b.mode == "target":
					var hp0: int = f.hp
					var n0: int = Session.vstate.get("log", []).size()
					Board.click(b, Board.on_card(b, f.id))
					if b.mode == "" or int(f.hp) != hp0 or Session.vstate.get("log", []).size() != n0:
						strikes += 1
					else:
						b._cancel_mode()
		await fight_step()
		b.pending = {}
		if b.mode != "":
			b._cancel_mode()
		if s.in_combat and eng.current().get("id", "") == c.id:
			key(KEY_E)
			await frames(2)
			if s.in_combat and eng.current().get("id", "") == c.id:
				Session.request({"type": "end_turn"})
	var left: Array = on.foes.filter(func(f): return eng.alive(f))
	check(left.is_empty() and strikes >= 4 and walks >= 1, "a fight played to its end with the mouse in 3D: %d turns, %d walks, %d strikes, %d foes left" % [turns, walks, strikes, left.size()])
