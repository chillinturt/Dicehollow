extends Node
## Timing benchmark for large maps: pathfinding (CombatEngine.reachable) in and out of combat, an AI turn,
## and endless-map growth (MapStream.update). Prints milliseconds; no pass/fail.
## Run: Godot --headless --path . res://tests/perf_bench.tscn

func _ms(f: Callable, n := 1) -> float:
	var t := Time.get_ticks_usec()
	for i in n:
		f.call()
	return float(Time.get_ticks_usec() - t) / 1000.0 / n

func _open_near(st: Dictionary, p: Vector2i) -> Vector2i:
	for r in 30:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var q := p + Vector2i(dx, dy)
				if q.x >= 0 and q.y >= 0 and q.x < st.w and q.y < st.h and st.cells[q.y * st.w + q.x] == EngineBase.FLOOR and Session.engine.creature_at(q).is_empty():
					return q
	return p

func _ready() -> void:
	Session.start_offline("DM", 20, 12)
	var m := MapGenerator.generate({"terrain": "forest", "seed": 21, "w": 120, "h": 120, "include_monsters": false, "obstacles": 0.2})
	Session.request({"type": "dm_load_map", "map": m})
	var st: Dictionary = Session.state
	var eng: CombatEngine = Session.engine
	var pcs: Array = []
	for i in 4:
		var cid := Session.add_character(CharacterStore.premades()[i], 1, _open_near(st, Vector2i(60 + i, 60)))
		pcs.append(eng.C(cid))
	for i in 12:
		Session.add_monster("goblin", _open_near(st, Vector2i(30 + i * 5, 30 + (i % 3) * 20)))
	var hero: Dictionary = pcs[0]
	print("map %dx%d, %d creatures" % [st.w, st.h, eng.all_combatants().size()])
	print("reachable out of combat (whole map): %.1f ms" % _ms(func(): eng.reachable(hero, eng.move_budget(hero)), 3))
	print("  cells reached: %d" % eng.reachable(hero, eng.move_budget(hero)).size())
	st.in_combat = true
	print("reachable in combat, 30 ft: %.2f ms" % _ms(func(): eng.reachable(hero, 30), 20))
	print("reachable in combat, 60 ft (dash): %.2f ms" % _ms(func(): eng.reachable(hero, 60), 20))
	st.in_combat = false
	var to := _open_near(st, hero.pos + Vector2i(25, 10))
	print("out-of-combat move request: %.1f ms" % _ms(func(): Session.request({"type": "move", "cid": hero.id, "to": to, "free": true})))
	# A fight: time a full round of AI turns.
	eng.start_combat()
	if st.in_combat:
		var t := Time.get_ticks_usec()
		var turns := 0
		for i in 16:
			if not st.in_combat:
				break
			var cur: Dictionary = eng.current()
			if cur.kind == "pc":
				eng.end_turn()
			else:
				var t1 := Time.get_ticks_usec()
				Session.ai.run_turn(cur)
				if st.in_combat and eng.current().get("id", "") == cur.id:
					eng.end_turn()
				print("  AI turn %s: %.1f ms" % [cur.name, (Time.get_ticks_usec() - t1) / 1000.0])
				turns += 1
		print("round: %.1f ms over %d AI turns" % [(Time.get_ticks_usec() - t) / 1000.0, turns])
	else:
		print("(combat did not start)")
	# Endless growth.
	if st.in_combat:
		eng.end_combat()
	var em := MapGenerator.generate({"terrain": "forest", "seed": 21, "w": 80, "h": 80, "endless": true, "endless_max": 160, "include_monsters": false})
	Session.request({"type": "dm_load_map", "map": em})
	st = Session.state
	var h2: Dictionary = eng.all_combatants().filter(func(c): return c.kind == "pc")[0]
	var w0: int = st.w
	var t2 := Time.get_ticks_usec()
	Session.request({"type": "move", "cid": h2.id, "to": _open_near(st, Vector2i(st.w - 4, st.h / 2)), "free": true})
	print("endless: move to east edge + growth: %.1f ms (w %d -> %d)" % [(Time.get_ticks_usec() - t2) / 1000.0, w0, st.w])
	print("  MapStream.update alone (no edge in view): %.2f ms" % _ms(func(): MapStream.update(eng), 5))
	print("  sides_in_view: %.2f ms" % _ms(func(): MapStream.sides_in_view(eng), 5))
	print("  Fog.update_seen: %.2f ms" % _ms(func(): Fog.update_seen(eng, []), 5))
	Session.leave()
	get_tree().quit()
