extends Node
## Where the time goes in a big fight and on a long ride: how much of it is pathfinding (CombatEngine.reachable)?
## A timing subclass counts every reachable() call (the AI's, the movement preview's, a move's, a follower's) and
## prints its share of each scenario. No pass/fail.
## Run: Godot --headless --path . res://tests/path_bench.tscn

class Prof extends CombatEngine:
	var us := 0
	var calls := 0
	var cells := 0
	var depth := 0

	# reachable() = flood() + its Dictionary; route() = flood() alone. Both are timed whole (depth: once per call).
	func reachable(c: Dictionary, budget: int, goal = null) -> Dictionary:
		depth += 1
		var t := Time.get_ticks_usec()
		var r: Dictionary = super(c, budget, goal)
		depth -= 1
		if depth == 0:
			us += Time.get_ticks_usec() - t
			calls += 1
			cells += r.size()
		return r

	func flood(c: Dictionary, budget: int, goal = null, only_goal := false) -> PathFlood:
		depth += 1
		var t := Time.get_ticks_usec()
		var r: PathFlood = super(c, budget, goal, only_goal)
		depth -= 1
		if depth == 0:
			us += Time.get_ticks_usec() - t
			calls += 1
			cells += r.found.size()
		return r

	func zero() -> void:
		us = 0
		calls = 0
		cells = 0

const HeapSearch = preload("res://tests/helpers/heap_search.gd")
const FloodFloor = preload("res://tests/helpers/flood_floor.gd")

var eng: Prof
var st: Dictionary

func _ms(f: Callable, n := 1) -> float:
	var t := Time.get_ticks_usec()
	for i in n:
		f.call()
	return float(Time.get_ticks_usec() - t) / 1000.0 / n

## Fastest of `n` runs, in ms (the least disturbed by everything else the machine is doing).
func _best(f: Callable, n := 9) -> float:
	var best := INF
	for i in n:
		var t := Time.get_ticks_usec()
		f.call()
		best = minf(best, Time.get_ticks_usec() - t)
	return best / 1000.0

func _open_near(p: Vector2i) -> Vector2i:
	for r in 40:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var q := p + Vector2i(dx, dy)
				if q.x >= 1 and q.y >= 1 and q.x < st.w - 1 and q.y < st.h - 1 and st.cells[q.y * st.w + q.x] == EngineBase.FLOOR \
						and eng.creature_at(q).is_empty() and eng.creature_at(q + Vector2i(1, 0)).is_empty() \
						and eng.creature_at(q + Vector2i(0, 1)).is_empty() and eng.creature_at(q + Vector2i(1, 1)).is_empty():
					return q
	return p

func _share(label: String, total_us: int) -> void:
	print("  %s: %.1f ms total, pathfinding %.1f ms (%.0f%%) in %d calls, %.0f cells per call" % [label, total_us / 1000.0,
		eng.us / 1000.0, 100.0 * eng.us / maxf(1.0, total_us), eng.calls, float(eng.cells) / maxf(1.0, eng.calls)])

func _load(w: int, h: int) -> void:
	var m := MapGenerator.generate({"terrain": "forest", "seed": 21, "w": w, "h": h, "include_monsters": false, "obstacles": 0.2})
	Session.request({"type": "dm_load_map", "map": m})
	st = Session.state
	eng = Prof.new(st)
	eng.init_defer = true
	Session.engine = eng
	Session.ai = CombatAI.new(eng)

func _party(at: Vector2i) -> Array:
	var pcs: Array = []
	for i in 4:
		var cid := Session.add_character(CharacterStore.premades()[i], 1, _open_near(at + Vector2i(i * 2, 0)))
		pcs.append(eng.C(cid))
	var horse: Dictionary = eng.C(Session.add_monster("warhorse", _open_near(pcs[0].pos + Vector2i(0, 2))))
	horse.team = "party"
	horse.pos = pcs[0].pos + Vector2i(0, 1)
	if not eng.creature_at(horse.pos, horse.id).is_empty() or eng.blocks_move(horse.pos):
		horse.pos = _open_near(pcs[0].pos + Vector2i(0, 1))
	var ok := eng.mount_up(pcs[0], horse)
	print("  %s mounts the warhorse: %s" % [pcs[0].name, ok])
	return pcs

func _ready() -> void:
	Session.start_offline("DM", 20, 12)
	print("== big fight, 120x120 forest: 4 PCs (one on a warhorse) and 24 monsters")
	_load(120, 120)
	var pcs := _party(Vector2i(60, 60))
	var foes := ["goblin", "goblin", "goblin", "goblin", "wolf", "wolf", "wolf", "orc", "orc", "orc", "hobgoblin", "hobgoblin",
		"bugbear", "gnoll", "gnoll", "ogre", "ogre", "giant_spider", "cult_fanatic", "scout", "scout", "worg", "dire_wolf", "owlbear"]
	for i in foes.size():
		var ang := TAU * i / foes.size()
		Session.add_monster(foes[i], _open_near(Vector2i(60, 60) + Vector2i(roundi(cos(ang) * 14), roundi(sin(ang) * 14))))
	print("  %d creatures on the map" % eng.all_combatants().size())
	var rider: Dictionary = pcs[0]
	var walker: Dictionary = pcs[1]
	# The movement preview (BattleScreen._refresh_highlights): flood(c, move_budget(c)) after every change.
	st.in_combat = true
	for who in [[walker, 30, "walker, 30 ft"], [rider, 60, "rider on a warhorse, 60 ft"], [rider, 120, "rider after Dash, 120 ft"], [walker, 120, "walker, 120 ft (for scale)"]]:
		var c: Dictionary = who[0]
		var fl: PathFlood = eng.flood(c, who[1])
		var before := _best(func(): HeapSearch.reachable(eng, c, who[1]), 3)
		# What the battle screen does now (the search, then the list of squares to tint), and reachable() (the search,
		# then the Dictionary the AI and the rules read).
		var preview := _best(func(): eng.flood(c, who[1]).stop_cells(), 15)
		var whole := _best(func(): eng.reachable(c, who[1]), 15)
		var search := _best(func(): eng.flood(c, who[1]), 15)
		var dict := _best(func(): fl.to_dict(), 15)
		var tint := _best(func(): fl.stop_cells(), 15)
		print("  movement preview, %s, %d cells: before %.2f ms; now %.2f ms (search %.2f + squares to tint %.2f) = %.0fx; reachable() %.2f ms (+ Dictionary %.2f) = %.0fx" % [
			who[2], fl.found.size(), before, preview, search, tint, before / preview, whole, dict, before / whole])
		# How fast GDScript could go on this same window (tests/helpers/flood_floor.gd): with no rules at all, and with
		# PathFlood's per-square memo but every call and rare rule left out; plus what each caller needs built.
		var nb := FloodFloor.bare(fl, who[1])
		var bare := _best(func(): FloodFloor.bare(fl, who[1]), 15)
		var rules := _best(func(): FloodFloor.rules(fl, who[1]), 15)
		print("    floors: a bare flood %.2f ms (%d cells), with the rule memo %.2f ms; so the preview at most %.0fx (we are at %.0f%% of that), reachable() at most %.0fx (%.0f%%)" % [
			bare, nb, rules, before / (rules + tint), 100.0 * (rules + tint) / preview, before / (rules + dict), 100.0 * (rules + dict) / whole])
	st.in_combat = false
	# Entering the fight: initiative, surprise, whatever starts with it.
	eng.zero()
	var tc := Time.get_ticks_usec()
	eng.start_combat()
	_share("starting the fight (%d in the order)" % st.order.size(), Time.get_ticks_usec() - tc)
	eng.zero()
	var t0 := Time.get_ticks_usec()
	var turns := 0
	var worst := 0.0
	var worst_who := ""
	var start_round: int = int(st.round)
	while st.in_combat and int(st.round) < start_round + 2 and turns < 80:
		var cur: Dictionary = eng.current()
		var t1 := Time.get_ticks_usec()
		var r0 := eng.us
		if cur.kind == "pc" and cur.id == rider.id:
			# The player's turn: the preview is redrawn after each thing they do (here: once per action tried).
			for k in 4:
				eng.flood(cur, eng.move_budget(cur)).stop_cells()
		Session.ai.run_turn(cur)
		if st.in_combat and eng.current().get("id", "") == cur.id:
			eng.end_turn()
		var dt := (Time.get_ticks_usec() - t1) / 1000.0
		if dt > worst:
			worst = dt
			worst_who = "%s (pathfinding %.1f ms)" % [cur.name, (eng.us - r0) / 1000.0]
		turns += 1
	_share("2 rounds, %d turns" % turns, Time.get_ticks_usec() - t0)
	print("  slowest turn: %.1f ms, %s" % [worst, worst_who])
	if st.in_combat:
		eng.end_combat()
	print("== riding out of a fight, 120x120: the rider leads, three on foot follow")
	_load(120, 120)
	pcs = _party(Vector2i(20, 60))
	rider = pcs[0]
	for i in range(1, 4):
		Session.request({"type": "follow", "cid": pcs[i].id, "leader": rider.id, "gap": 10})
	for leg in [[Vector2i(60, 60), "a 40-square ride"], [Vector2i(100, 30), "a 45-square ride"]]:
		var to := _open_near(leg[0])
		eng.zero()
		var t2 := Time.get_ticks_usec()
		Session.request({"type": "move", "cid": rider.id, "to": to})
		_share("%s (rider now at %s)" % [leg[1], str(rider.pos)], Time.get_ticks_usec() - t2)
	# A click on a square nobody can stand on (a tree): the search toward it covers the whole map before giving up.
	var tree := Vector2i(-1, -1)
	for y in range(10, 110):
		for x in range(10, 110):
			if st.cells[y * st.w + x] == EngineBase.WALL:
				tree = Vector2i(x, y)
	eng.zero()
	var t3 := Time.get_ticks_usec()
	Session.request({"type": "move", "cid": rider.id, "to": tree})
	_share("a click on a tree at %s" % str(tree), Time.get_ticks_usec() - t3)
	Session.leave()
	get_tree().quit()
