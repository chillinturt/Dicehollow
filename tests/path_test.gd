extends Node
## Pathfinding (CombatEngine.reachable): the fast version (heap, occupancy table, early stop at a goal, A* out
## of a fight) must give the same answers as the original plain Dijkstra, kept below as a reference: same
## cells, same costs, same "from" links (so the same paths, and the same opportunity attacks along them).
## Run: Godot --headless --path . res://tests/path_test.tscn

var errors := 0

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

## The pre-2026-11-30 reachable(), verbatim apart from `self` → `eng` (no rider / door / trap handling needed
## for the creatures used here).
func old_reachable(eng: CombatEngine, c: Dictionary, budget: int) -> Dictionary:
	var start: Vector2i = c.pos
	var dist_map = {start: {"cost": 0, "from": start}}
	var frontier: Array = [[0, start]]
	var dirs = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]
	var flying: bool = (int(c.get("fly", 0)) > 0 and c.form.is_empty()) or eng.mod_sum(c, "fly") > 0
	var enforce: bool = eng.s.in_combat
	while not frontier.is_empty():
		var best_i = 0
		for i in frontier.size():
			if frontier[i][0] < frontier[best_i][0]:
				best_i = i
		var cur: Array = frontier[best_i]
		frontier.remove_at(best_i)
		var cost: int = cur[0]
		var p: Vector2i = cur[1]
		if cost > dist_map[p].cost:
			continue
		for d in dirs:
			var q: Vector2i = p + d
			if not eng._can_stand_path(c, q, flying, false):
				continue
			if d.x != 0 and d.y != 0:
				if eng.blocks_move(Vector2i(p.x + d.x, p.y)) or eng.blocks_move(Vector2i(p.x, p.y + d.y)):
					continue
			var step = 5
			if enforce:
				for oc in eng.occupied_cells(c, q):
					if (not flying and eng.is_difficult(oc, c)) or (not eng.creature_at(oc, c.id).is_empty() and not eng.mod_any(c, "pass_creatures")):
						step = 10
						break
			# Added 2026-12-13 with squeezing (PHB p.192): a big creature in a space cut into by walls pays double.
			var squeeze: bool = eng.squeezed(c, q)
			if squeeze:
				step += 5
			var nc = cost + step
			if nc > budget:
				continue
			if not dist_map.has(q) or nc < dist_map[q].cost:
				dist_map[q] = {"cost": nc, "from": p}
				if squeeze:
					dist_map[q].squeeze = true
				frontier.append([nc, q])
	for q in dist_map.keys():
		dist_map[q].occupied = false
		if q == start:
			continue
		for oc in eng.occupied_cells(c, q):
			if not eng.creature_at(oc, c.id).is_empty():
				dist_map[q].occupied = true
				break
	return dist_map

func same(a: Dictionary, b: Dictionary) -> String:
	if a.size() != b.size():
		return "size %d vs %d" % [a.size(), b.size()]
	for k in a:
		if not b.has(k):
			return "missing %s" % str(k)
		if int(a[k].cost) != int(b[k].cost) or a[k].from != b[k].from or bool(a[k].occupied) != bool(b[k].occupied):
			return "differs at %s: %s vs %s" % [str(k), str(a[k]), str(b[k])]
	return ""

func _ready() -> void:
	var w := 40
	var h := 30
	var eng := CombatEngine.new(EngineBase.new_state(w, h))
	var rng := RandomNumberGenerator.new()
	rng.seed = 1234
	var cells := PackedByteArray()
	cells.resize(w * h)
	for i in w * h:
		var r := rng.randf()
		cells[i] = EngineBase.WALL if r < 0.15 else (EngineBase.DIFFICULT if r < 0.3 else EngineBase.FLOOR)
	eng.s.cells = cells
	var free_cell := func() -> Vector2i:
		while true:
			var p := Vector2i(rng.randi_range(0, w - 1), rng.randi_range(0, h - 1))
			if eng.cell(p) != EngineBase.WALL and eng.creature_at(p).is_empty():
				return p
		return Vector2i.ZERO
	var party: Array = []
	for i in 4:
		var c = CombatantFactory.from_character(eng.new_id("p"), CharacterStore.premades()[i], 1)
		c.pos = free_cell.call()
		eng.s.combatants[c.id] = c
		party.append(c)
	for mid in ["goblin", "goblin", "ogre", "orc", "wolf", "goblin", "giant_spider", "orc"]:
		var m = CombatantFactory.from_monster(eng.new_id("m"), mid)
		if m.is_empty():
			continue
		m.pos = free_cell.call()
		eng.s.combatants[m.id] = m
	print("== same answers as the original search")
	for fight in [true, false]:
		eng.s.in_combat = fight
		for c in eng.all_combatants():
			for budget in ([30, 60] if fight else [9999]):
				var diff := same(old_reachable(eng, c, budget), eng.reachable(c, budget))
				check(diff == "", "%s, %s, %d ft: %s" % [c.name, "fight" if fight else "exploring", budget, diff if diff != "" else "same"])
	print("== stopping at a goal gives the same path")
	for fight in [true, false]:
		eng.s.in_combat = fight
		var c: Dictionary = party[0]
		var full: Dictionary = eng.reachable(c, 60 if fight else 9999)
		var bad := 0
		var shorter := 0
		var tried := 0
		for dest in full:
			if full[dest].occupied or dest == c.pos:
				continue
			tried += 1
			var part: Dictionary = eng.reachable(c, 60 if fight else 9999, dest)
			var p1: Array = eng.path_to(c, dest, full)
			var p2: Array = eng.path_to(c, dest, part)
			if fight and p1 != p2:
				bad += 1
			# Out of a fight A* may pick another path of the same length.
			if not fight and (p2.is_empty() or int(part[dest].cost) != int(full[dest].cost)):
				bad += 1
			if part.size() < full.size():
				shorter += 1
		check(bad == 0, "%s: goal search agrees for %d destinations (%d mismatches)" % ["fight: same path" if fight else "exploring: same cost", tried, bad])
		check(shorter > tried / 2, "and usually searches less of the map (%d of %d)" % [shorter, tried])
	print("PATH DONE errors=%d" % errors)
	get_tree().quit(1 if errors > 0 else 0)
