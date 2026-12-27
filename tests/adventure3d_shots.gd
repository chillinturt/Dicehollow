extends Node
## A short Adventure played in the 3D view, as a solo player sees it (3D plan chat 14): start in a town, walk out
## into the wilds as the map grows, fight what turns up (Auto Turn plays both sides), look round, open the world map,
## change to the flat map and back. Pictures along the way go into the folder given as the first user arg; the log
## ends with frame times and how far the party got. Exit code 1 if the walk or the fight got stuck.
## Needs a real window: Godot --path . res://tests/adventure3d_shots.tscn -- <folder> [seed] [2d]
## With "2d" the same adventure is played on the flat map, to compare the times.

const Board := preload("res://tests/play3d_shots.gd")

var out := ""
var b = null
var frames: Array = []
var timing := false
var flat := false         # played on the flat map
var asks: Array = []      # how long each walk request took, the screen's redraw included (ms)

func _look(at: Vector2, yaw: float, tilt: float, zoom: float) -> void:
	if flat:
		b.stage.center_on(at)
	else:
		Board.look(b, at, yaw, tilt, zoom)

func _process(delta: float) -> void:
	if timing:
		frames.append(delta * 1000.0)

func _snap(name: String, wait := 0.5) -> void:
	await get_tree().create_timer(wait).timeout
	while b.stage.is_3d() and b.stage.world.busy():
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + name + ".png")
	print("shot ", name)

## Wait until what is being played out (walks, attacks, numbers) is over.
func _settle(most := 6.0) -> void:
	var t := 0.0
	await get_tree().create_timer(0.15).timeout
	while t < most and (b.playing or Session.engine.all_combatants().any(func(c): return b.stage.has_creature(c.id) and b.stage.is_walking(c.id))):
		await get_tree().create_timer(0.1).timeout
		t += 0.1

func _pcs() -> Array:
	return Session.engine.all_combatants().filter(func(c): return c.kind == "pc" and not c.get("dead", false))

func _world(c: Dictionary) -> Vector2i:
	var st: Dictionary = Session.state.stream
	return c.pos + Vector2i(int(st.ox), int(st.oy))

## Both sides play their turns until the fight is over. Returns the turns it took, or -1 if it never ended.
func _fight(shot: String) -> int:
	var turns := 0
	while Session.state.in_combat and turns < 300:
		var fix: Dictionary = Session.state.get("pending_fix", {})
		if not fix.is_empty():
			Session.request({"type": "fix_choice", "id": fix.id, "use": false})
		else:
			Session.request({"type": "ai_turn"})
			turns += 1
		await _settle(5.0)
		if turns == 3 and shot != "":
			await _snap(shot, 0.1)
			shot = ""
	if Session.state.in_combat:
		# Stuck: who is left, and the last of the log.
		for c in Session.engine.all_combatants():
			if Session.engine.alive(c):
				print("    left: %s (%s) hp %d at %s%s" % [str(c.name), str(c.get("team", "")), int(c.hp), str(c.pos), " hidden" if c.get("hidden", false) else ""])
		for l in Session.state.get("log", []).slice(-14):
			print("    log: ", str(l).left(200))
		return -1
	return turns

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://"
	var seed := int(args[1]) if args.size() > 1 else 7
	flat = args.size() > 2 and str(args[2]) == "2d"
	get_window().size = Vector2i(1600, 900)
	var bad := 0
	# As the main menu starts one (MainMenu._start_adventure), without saving it.
	Session.start_offline("You", 40, 30)
	Session.auto_monsters = true
	var party: Array = []
	for i in [2, 3, 4, 5]:
		var ch: Dictionary = CharacterStore.premades()[i].duplicate(true)
		ch.name = str(ch.name).replace("[Premade] ", "")
		Session.add_character(ch, 1)
	for c in _pcs():
		party.append({"name": c.name, "level": int(c.get("level", 1)), "classes": c.get("class_levels", {}).duplicate()})
	Session.request({"type": "dm_load_map", "map": MapGenerator.generate({"terrain": "forest", "seed": seed, "w": 40, "h": 30,
		"adventure": true, "adventure_start": "town", "endless": true, "endless_foes": 0.5, "include_monsters": false,
		"party": party, "spawn_count": 6})})
	b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().create_timer(0.5).timeout
	b._set_view_3d(not flat, false)
	var hero: Dictionary = _pcs()[0]
	b.control_cid = hero.id
	b.selected_cid = hero.id
	b._refresh_ui()
	print("solo player view: %s, fog %s, light %s" % [b._player_view(), str(Session.state.get("fog", {}).get("mode", "?")), str(Session.state.get("light", "?"))])
	await _snap("01_town_start", 1.0)
	_look(Vector2(hero.pos) + Vector2(0.5, 0.5), 35, 38, 0.9)
	await _snap("02_town_low_angle")

	# ---- the walk: out of town, the same way until something is in the way, then another way
	var start := _world(hero)
	var ways := [Vector2(1, 0.25), Vector2(0.2, 1), Vector2(1, -0.4), Vector2(-0.3, 1)]
	var way := 0
	var stuck := 0
	var fights := 0
	var hops := 0
	var lost := 0
	timing = true
	for hop in 60:
		hero = Session.engine.C(hero.id)
		if hero.is_empty() or hero.get("dead", false) or int(hero.hp) <= 0:
			hero = _pcs()[0]
			b.control_cid = hero.id
		if Session.state.in_combat:
			timing = false
			fights += 1
			print("a fight starts at hop %d: %s" % [hop, ", ".join(Session.engine.all_combatants().filter(func(c): return c.kind == "monster" and Session.engine.alive(c)).map(func(c): return str(c.name)).slice(0, 6))])
			var turns: int = await _fight("1%d_fight" % fights if fights <= 2 else "")
			print("  over in %d turns" % turns)
			if turns < 0:
				bad += 1
				print("  FAIL the fight never ended")
				break
			if fights <= 2:
				await _snap("1%d_after_fight" % fights)
			timing = true
			continue
		# As a player would: the view a little ahead of the hero, then a click on a square in sight, up to 8 squares off.
		_look(Vector2(hero.pos) + Vector2(0.5, 0.5) + ways[way].normalized() * 4.0, 35, 38, 0.9)
		var reach: Dictionary = Session.engine.reachable(hero, 40)
		var best: Vector2i = hero.pos
		var score := 0.0
		for cell in reach:
			# Only where a player could click: on the screen, clear of the panels round its edge.
			var px: Vector2 = b.stage.to_screen(Vector2(cell) + Vector2(0.5, 0.5))
			if px.x < 60 or px.x > 1500 or px.y < 110 or px.y > 500:
				continue
			var s: float = Vector2(cell - hero.pos).dot(ways[way].normalized())
			if s > score:
				score = s
				best = cell
		if score < 3.0:
			stuck += 1
			way = (way + 1) % ways.size()
			if stuck > 12:
				break
			continue
		var before := _world(hero)
		var t_ask := Time.get_ticks_usec()
		Session.request({"type": "move", "cid": hero.id, "to": best})
		asks.append((Time.get_ticks_usec() - t_ask) / 1000.0)
		await _settle(4.0)
		hero = Session.engine.C(hero.id)
		hops += 1
		# The view keeps the walker you control on screen.
		var on: Vector2 = b.stage.to_screen(b.stage.creature_center(hero.id))
		var vp := Vector2(get_window().size)
		if on.x < 0 or on.y < 0 or on.x > vp.x or on.y > vp.y:
			lost += 1
			print("  hop %d: the walker is off the screen at %s (view looks at %s, walker at %s, in a fight %s)" % [hop, str(on.round()), str(b.stage.view_point().round()), str(hero.pos), str(Session.state.in_combat)])
		if _world(hero) == before:
			stuck += 1
			way = (way + 1) % ways.size()
		if hop in [8, 20, 35, 50]:
			await _snap("0%d_walk_hop_%02d" % [3 + [8, 20, 35, 50].find(hop), hop], 0.3)
	timing = false
	hero = _pcs()[0] if Session.engine.C(hero.id).is_empty() else Session.engine.C(hero.id)
	var went: float = Vector2(_world(hero) - start).length()
	print("walked %d hops, %d squares from the start (%d ft), %d fights, stuck %d times" % [hops, int(went), int(went) * 5, fights, stuck])
	if lost > 0:
		bad += 1
		print("  FAIL the view lost the walker %d times" % lost)
	if went < 60.0:
		bad += 1
		print("  FAIL the party got nowhere")
	var together := _pcs().filter(func(c): return Vector2(c.pos - hero.pos).length() <= 12.0).size()
	print("party together at the end: %d of %d" % [together, _pcs().size()])

	# ---- a fight for certain: goblins and an acolyte come out of the trees
	if Session.state.in_combat:
		await _fight("")
	var open: Array = Session.engine.reachable(hero, 40).keys().filter(func(cell): return Vector2(cell - hero.pos).length() >= 5.0)
	open.sort_custom(func(x, y): return Vector2(x - hero.pos).length() < Vector2(y - hero.pos).length())
	var n := 0
	for mid in ["goblin", "goblin", "goblin", "acolyte"]:
		if n < open.size():
			Session.add_monster(mid, open[n * 2 % open.size()])
			n += 1
	Session.request({"type": "dm_start_combat"})
	await _settle(3.0)
	_look(Vector2(hero.pos) + Vector2(0.5, 0.5), -25, 42, 1.0)
	var t2: int = await _fight("20_set_fight")
	print("the set fight: over in %d turns, %d of the party standing" % [t2, _pcs().filter(func(c): return int(c.hp) > 0).size()])
	if t2 < 0:
		bad += 1
		print("  FAIL the set fight never ended")
	await _snap("21_after_set_fight")

	# ---- looking round: low walls, straight down, the world map, the flat map and back
	if flat:
		_report()
		get_tree().quit(1 if bad > 0 else 0)
		return
	b.stage.set_low_walls(true)
	_look(Vector2(hero.pos) + Vector2(0.5, 0.5), 120, 30, 0.7)
	await _snap("30_low_walls_turned")
	b.stage.set_low_walls(false)
	_look(Vector2(hero.pos) + Vector2(0.5, 0.5), 0, 89, 0.5)
	await _snap("31_straight_down_far")
	b._open_world_map()
	await _snap("32_world_map", 1.0)
	b._open_world_map()   # (and shut again)
	b._set_view_3d(false, false)
	await _snap("33_flat_map")
	b._set_view_3d(true, false)
	_look(Vector2(hero.pos) + Vector2(0.5, 0.5), 0, 50, 1.0)
	await _snap("34_back_in_3d")

	_report()
	print("adventure3d_shots: %s" % ("FAILED" if bad > 0 else "played through"))
	get_tree().quit(1 if bad > 0 else 0)

func _report() -> void:
	frames.sort()
	asks.sort()
	var view := "2D" if flat else "3D"
	if not frames.is_empty():
		print("walking in %s: %d frames, median %.2f ms, slowest 1%% %.2f ms, worst %.2f ms" % [view, frames.size(), frames[frames.size() / 2], frames[int(frames.size() * 0.99)], frames[-1]])
	if not asks.is_empty():
		print("a walk request in %s, redraw included: %d of them, median %.1f ms, worst %.1f ms" % [view, asks.size(), asks[asks.size() / 2], asks[-1]])
