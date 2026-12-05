extends Node
## Travelling by road (Adventure "travelling by road", world generation 3 or later): where the party may set off
## (a town, a signpost or milestone), the towns it has been to by road, the walking time, the 1-in-6-every-4-hours
## chance of trouble, refusing when a raid or boss falls due on the way, the trip itself (the map rebuilt round the
## far town's edge, the party placed, the clock moved on), an ambush on the road, and saves.
## Run: Godot --headless --path . res://tests/travel_test.tscn [-- <seed>]

var errors := 0
var seed0 := 1

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func _ready() -> void:
	for a in Array(OS.get_cmdline_user_args()):
		if str(a).is_valid_int():
			seed0 = int(a)
	_odds()
	_in_play()
	Session.leave()
	print("travel_test: %d failure(s)" % errors)
	get_tree().quit(1 if errors > 0 else 0)

# ================================================================ the walking time and the odds

func _odds() -> void:
	print("== walking time and the odds")
	check(absf(Adventure.travel_hours(1056.0) - 1.0 / 3.0) < 0.001, "a mile (1,056 squares) at 3 miles an hour is 20 minutes")
	check(Adventure.travel_text({"dist": 1056.0 * 12.0, "hours": 4.0}).begins_with("12.0 miles") or Adventure.travel_text({"dist": 1056.0 * 12.0, "hours": 4.0}).begins_with("12 miles"),
		"travel text: %s" % Adventure.travel_text({"dist": 1056.0 * 12.0, "hours": 4.0}))
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var N := 6000
	for pair in [[4.0, 1.0 / 6.0], [12.0, 1.0 - pow(5.0 / 6.0, 3)], [2.0, 1.0 / 12.0]]:
		var hits := 0
		var late := 0
		for i in N:
			var t := Adventure.travel_trouble(float(pair[0]), rng)
			if t >= 0.0:
				hits += 1
				if t > float(pair[0]):
					late += 1
		var share := float(hits) / N
		check(absf(share - float(pair[1])) < 0.02 and late == 0, "%.0f hours on the road: trouble %.1f%% of trips (expected %.1f%%), always on the way" % [float(pair[0]), share * 100.0, float(pair[1]) * 100.0])

# ================================================================ in play

func _log_has(t: String) -> bool:
	return Session.state.log.any(func(x): return t in str(x))

func _clear_monsters() -> void:
	var eng: CombatEngine = Session.engine
	if Session.state.in_combat:
		eng.end_combat()
	for c in eng.all_combatants().duplicate():
		if c.kind == "monster":
			Session._remove_creature(c)

func _wpos(c: Dictionary) -> Vector2i:
	var st: Dictionary = Session.state.stream
	return c.pos + Vector2i(int(st.ox), int(st.oy))

func _in_play() -> void:
	print("== in play")
	Session.start_offline("DM", 20, 12)
	for i in 3:
		Session.add_character(CharacterStore.premades()[i], 1)
	var m := MapGenerator.generate({"terrain": "forest", "seed": seed0 + 4, "w": 60, "h": 40, "adventure": true, "adventure_start": "classic", "include_monsters": false,
		"obstacles": 0.0, "cover": 0.0, "difficult": 0.0, "water": 0.0, "pits": 0.0, "interactables": 0.0, "light": "bright", "endless_max": 140})
	Session.request({"type": "dm_load_map", "map": m})
	var st: Dictionary = Session.state.stream
	var eng: CombatEngine = Session.engine
	var pcs: Array = eng.all_combatants().filter(func(c): return c.kind == "pc")
	var a: Dictionary = pcs[0]
	check(Adventure.roads_on(st), "roads run in a new adventure")
	var t0 := Adventure.first_town(st)
	# ---- where the party may set off
	var o0 := Adventure.travel_origin(Session.state, a)
	var in_town := Adventure.town_of(st, Adventure._chunk_of(Vector2(_wpos(a)))) != Adventure.NO_TOWN
	if in_town:
		check(o0.has("town"), "in a town, the party may set off from it")
	else:
		check(o0.has("why") or o0.has("edge"), "out of town, away from a signpost, it can't: %s" % str(o0.get("why", "(by a signpost)")))
	check(Adventure.travel_options(st, {"why": "x"}).is_empty(), "no origin, no options")
	# ---- towns the party has been to
	var links: Array = Adventure.town_links(st, t0)
	check(not links.is_empty(), "the first town has a road to another (%d)" % links.size())
	if links.is_empty():
		return
	var origin := {"town": t0}
	st.visited = []
	check(Adventure.travel_options(st, origin).is_empty(), "until the party has been to another town, there's nowhere to go by road")
	# Two towns along the roads: the nearest neighbour and one of its own neighbours beyond.
	var t1: Vector2i = links[0]
	var t2 := Adventure.NO_TOWN
	for t in Adventure.town_links(st, t1):
		if t != t0 and not t in links:
			t2 = t
			break
	Adventure.visit(st, t1)
	if t2 != Adventure.NO_TOWN:
		Adventure.visit(st, t2)
	Adventure.visit(st, t1)
	check(Adventure.visited(st).size() == (2 if t2 != Adventure.NO_TOWN else 1), "visited towns are noted once each")
	var opts: Array = Adventure.travel_options(st, origin)
	print("     options: %s" % ", ".join(opts.map(func(r): return "%s (%s)" % [str(r.name), Adventure.travel_text(r)])))
	var r1 := {}
	var r2 := {}
	for r in opts:
		if r.town == t1:
			r1 = r
		if r.town == t2:
			r2 = r
	check(not r1.is_empty() and float(r1.dist) > 20.0 and not r1.legs.is_empty(), "the neighbouring town is on the list, with its road")
	check(not opts.any(func(r): return r.town == t0), "not the town the party is in")
	if t2 != Adventure.NO_TOWN:
		check(not r2.is_empty() and float(r2.dist) > float(r1.dist), "a town further along the roads is on the list too, further off (%d leg(s))" % r2.get("legs", []).size())
	for i in opts.size() - 1:
		if float(opts[i].dist) > float(opts[i + 1].dist):
			check(false, "nearest first")
	# Along the route: the point at the end of it is by the far town.
	var end := Adventure.travel_point(r1, float(r1.dist))
	var tc := Vector2(t1 * MapStream.CHUNK) + Vector2(MapStream.CHUNK, MapStream.CHUNK)
	check(not end.is_empty() and Vector2(end.at).distance_to(tc) < 60.0, "the route ends at the far town (%.0f squares from its middle)" % Vector2(end.at).distance_to(tc))
	var mid := Adventure.travel_point(r1, float(r1.dist) / 2.0)
	check(not mid.is_empty() and not Adventure.road_at(st, mid.at, 4.0).is_empty(), "half-way, the point is on a road")
	# A start on a road (beside a signpost): both ends of that road are reachable.
	var e: Dictionary = r1.legs[0].e
	var ropts := Adventure.travel_options(st, {"edge": e, "s": Adventure._road_len(e) / 2.0})
	check(ropts.any(func(r): return r.town == t1), "setting off beside a signpost half-way along, the far town is there too")

	# ---- refused
	Session.state.in_combat = true
	check(Session._travel_problem(a) != "", "not in the middle of a fight: %s" % Session._travel_problem(a))
	Session.state.in_combat = false
	GameCalendar.ensure(Session.state)
	var cal: Dictionary = GameCalendar.cal_of(Session.state)
	var raid0 = cal.get("next_raid", null)
	cal.events = true
	cal.next_raid = int(Session.state.get("clock", 0)) + 3
	Session.state.cal = cal
	var ox0 := int(st.ox)
	Session.state.log.clear()
	Session._road_travel(r1, str(a.name))
	check(_log_has("Not now") and int(st.ox) == ox0, "a raid due on the way: the party doesn't set off")
	cal.next_raid = int(Session.state.get("clock", 0)) + 100000
	cal.next_boss = int(Session.state.get("clock", 0)) + 200000
	Session.state.cal = cal

	# ---- the trip
	var arrived := 0
	var ambushed := 0
	var tries := 0
	while tries < 4:
		tries += 1
		_clear_monsters()
		var clock0 := int(Session.state.get("clock", 0))
		Session.state.log.clear()
		var o_before := Vector2i(int(st.ox), int(st.oy))
		var go := r1 if tries % 2 == 1 else r2 if not r2.is_empty() else r1
		Session._road_travel(go, str(a.name))
		st = Session.state.stream
		var moved := Vector2i(int(st.ox), int(st.oy)) != o_before
		var on_map := pcs.all(func(c): return eng.in_bounds(c.pos) and eng.cell(c.pos) != EngineBase.WALL)
		var apart := true
		for i in pcs.size():
			for j in range(i + 1, pcs.size()):
				if pcs[i].pos == pcs[j].pos:
					apart = false
		var spent := int(Session.state.get("clock", 0)) - clock0
		if Session.state.in_combat:
			ambushed += 1
			var foes: Array = eng.all_combatants().filter(func(c): return c.kind == "monster" and str(c.get("group", "")).begins_with("road"))
			check(not foes.is_empty() and _log_has("Trouble on the road"), "trip %d: trouble on the road: %d foes, the fight begins" % [tries, foes.size()])
			check(foes.all(func(f): return Vector2(f.pos).distance_to(Vector2(a.pos)) >= 3.0), "a little way off along the road")
			check(spent < int(ceil(float(go.hours) * GameCalendar.HOUR)) + 1, "the clock moves on only as far as the trouble came")
		else:
			if _log_has("arrive at the edge"):
				arrived += 1
				var wp := Vector2(_wpos(a))
				var tcen := Vector2(go.town * MapStream.CHUNK) + Vector2(MapStream.CHUNK, MapStream.CHUNK)
				check(wp.distance_to(tcen) < 70.0, "trip %d: the party arrives at the edge of %s (%.0f squares from its middle)" % [tries, str(go.name), wp.distance_to(tcen)])
				check(spent == int(ceil(float(go.hours) * GameCalendar.HOUR)), "the clock moves on by the walking time (%s)" % Adventure.travel_text(go))
				check(Adventure.travel_origin(Session.state, a).has("town") or Adventure.travel_origin(Session.state, a).has("why"), "and may set off again from there")
			elif _log_has("thinks better"):
				ambushed += 1
		check(moved and on_map and apart, "trip %d: the map is made anew round the arrival, everyone on it, on open ground, apart (%s %s %s; %s)" % [tries, moved, on_map, apart, str(pcs.map(func(c): return [c.pos, eng.cell(c.pos) if eng.in_bounds(c.pos) else -1]))])
	print("     %d trips: %d arrived, %d stopped on the road" % [tries, arrived, ambushed])
	check(arrived >= 1, "trips arrive")
	_clear_monsters()
	# ---- an ambush, made to happen
	Session.state.log.clear()
	Session._travel_ambush(a.pos, "3 miles, about 1 hour on foot")
	check(Session.state.in_combat or _log_has("thinks better"), "an ambush starts a fight with a band that fits the place")
	if Session.state.in_combat:
		var order: Array = Session.state.get("order", [])
		check(order.all(func(id): return str(eng.C(id).get("team", "")) == "party" or str(eng.C(id).get("group", "")).begins_with("road")), "only the band and the party are in it")
	_clear_monsters()
	# ---- through a request
	var here := Adventure.travel_origin(Session.state, a)
	if here.has("town"):
		Adventure.visit(st, t0)
		var back := Adventure.travel_options(st, here)
		check(not back.is_empty(), "from the far town, the way back is on the list")
		if not back.is_empty():
			var o1 := Vector2i(int(st.ox), int(st.oy))
			Session.request({"type": "road_travel", "cid": a.id, "to": str(back[0].key)})
			check(Vector2i(int(Session.state.stream.ox), int(Session.state.stream.oy)) != o1, "the road_travel request takes the party (to %s)" % str(back[0].name))
	_clear_monsters()
	Session.state.log.clear()
	Session.request({"type": "road_travel", "cid": a.id, "to": "999,999"})
	check(Session.state.log.is_empty() or not _log_has("leads the party"), "a town the party hasn't been to is refused")
	# ---- saves
	var kept := MapStream.clean(Session.state.stream)
	check(kept.get("visited", []).size() >= 2, "visited towns are kept through a save")
