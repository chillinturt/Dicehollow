extends RefCounted
## CombatEngine.reachable as it was from 2026-11-30 to 2026-12-17 (binary heap, Dictionaries keyed by Vector2i, every
## rule checked on every step), verbatim apart from self -> eng. PathFlood replaced it; tests/flood_test.gd checks the
## two agree entry for entry, and tests/path_bench.gd times both. Use: preload this file, then
## HeapSearch.reachable(eng, c, budget, goal).

const _DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]

static func _heap_push(h: Array, e: Array) -> void:
	h.append(e)
	var i := h.size() - 1
	while i > 0:
		var pi := (i - 1) >> 1
		var a: Array = h[i]
		var b: Array = h[pi]
		if a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]):
			h[i] = b
			h[pi] = a
			i = pi
		else:
			break

static func _heap_pop(h: Array) -> Array:
	var top: Array = h[0]
	var last: Array = h.pop_back()
	if h.is_empty():
		return top
	h[0] = last
	var n := h.size()
	var i := 0
	while true:
		var l := 2 * i + 1
		if l >= n:
			break
		var m := l
		var r := l + 1
		if r < n and (h[r][0] < h[l][0] or (h[r][0] == h[l][0] and h[r][1] < h[l][1])):
			m = r
		if h[m][0] < h[i][0] or (h[m][0] == h[i][0] and h[m][1] < h[i][1]):
			var t: Array = h[i]
			h[i] = h[m]
			h[m] = t
			i = m
		else:
			break
	return top

static func reachable(eng: CombatEngine, c: Dictionary, budget: int, goal = null) -> Dictionary:
	var s: Dictionary = eng.s
	if c.has("mount") and not eng.mount_of(c).is_empty():
		var sm: Dictionary = eng.steers(c)
		if not sm.is_empty():
			return reachable(eng, sm, budget, goal)
		return {c.pos: {"cost": 0, "from": c.pos, "occupied": false}}
	var start: Vector2i = c.pos
	var dist_map = {start: {"cost": 0, "from": start}}
	var aim: bool = goal != null and not s.in_combat
	var frontier: Array = [[0, 0, start, 0]]
	var seq := 1
	var dirs := _DIRS
	var fsz: int = eng.foot_sz(c)
	var foot: Array = eng.square_cells(Vector2i.ZERO, fsz)
	var small: Array = eng.square_cells(Vector2i.ZERO, fsz - 1) if fsz > 1 else []
	var occ: Dictionary = eng.occupancy(c.id)
	var diff_cache := {}
	var thorn_cost := {}
	for z in s.get("zones", []):
		if int(z.get("data", {}).get("move_cost", 0)) > 1:
			for zc in z.cells:
				thorn_cost[zc] = maxi(int(thorn_cost.get(zc, 1)), int(z.data.move_cost))
	var pass_creatures: bool = eng.mod_any(c, "pass_creatures")
	var high: bool = eng.alt(c) > 0
	var flying: bool = (int(c.get("fly", 0)) > 0 and c.form.is_empty()) or eng.mod_sum(c, "fly") > 0 or eng.stormborn_flies(c)
	if eng.mod_any(c, "no_fly"):
		flying = false
	var enforce: bool = s.in_combat
	var crawl: bool = enforce and eng._crawling(c)
	var mobile_dash: bool = enforce and c.get("feats", []).has("mobile") and eng.is_current(c) and int(c.get("turn", {}).get("dashes", 0)) > 0
	var climb: int = 0 if flying else MapObjects.DIG.climb_cost(eng, c)
	var fears: Array = eng._fear_sources(c) if enforce else []
	var doors: bool = MapObjects.opens_doors(c) and MapObjects.list(s).any(func(o): return MapObjects.is_door(o))
	var known_traps := {}
	for o in MapObjects.list(s):
		if MapObjects.is_trap(o) and MapObjects.avoids(eng, c, o.pos):
			known_traps[o.pos] = true
	var cages: Array = eng._cage_cells_list()
	var ghost: bool = eng.mod_any(c, "pass_walls")
	while not frontier.is_empty():
		var cur: Array = _heap_pop(frontier)
		var cost: int = cur[3]
		var p: Vector2i = cur[2]
		if cost > dist_map[p].cost:
			continue
		if goal != null and p == goal:
			break
		if p != start and known_traps.has(p):
			continue
		for d in dirs:
			var q: Vector2i = p + d
			var qfoot: Array = foot
			var squeeze := false
			if not eng._can_stand_path(c, q, flying, doors, occ, foot):
				if small.is_empty() or not eng._walls_in(c, q, foot, doors) or not eng._can_stand_path(c, q, flying, doors, occ, small):
					continue
				qfoot = small
				squeeze = true
			if d.x != 0 and d.y != 0 and not ghost:
				if eng.blocks_move(Vector2i(p.x + d.x, p.y)) or eng.blocks_move(Vector2i(p.x, p.y + d.y)):
					continue
			if not cages.is_empty() and eng._cage_cut(cages, p, q):
				continue
			var nearer = false
			for f in fears:
				if eng._dist_from(c, q, f) < eng._dist_from(c, p, f):
					nearer = true
					break
			if nearer:
				continue
			var step = 5
			if enforce and not mobile_dash:
				for off in qfoot:
					var oc: Vector2i = q + off
					var dif: bool = false
					if not flying:
						if diff_cache.has(oc):
							dif = diff_cache[oc]
						else:
							dif = eng.is_difficult(oc, c)
							diff_cache[oc] = dif
					if dif or (occ.has(oc) and not pass_creatures and not (high and eng.z_apart(c, occ[oc]))):
						step = 10
						break
			if enforce and not mobile_dash and not thorn_cost.is_empty():
				for off in qfoot:
					if thorn_cost.has(q + off):
						step = maxi(step, 5 * int(thorn_cost[q + off]))
			if crawl:
				step += 5
			if squeeze:
				step += 5
			if climb > 0 and p == start:
				step += climb
			var nc = cost + step
			if nc > budget:
				continue
			if not dist_map.has(q) or nc < dist_map[q].cost:
				dist_map[q] = {"cost": nc, "from": p}
				if squeeze:
					dist_map[q].squeeze = true
				_heap_push(frontier, [nc + eng.cheb(q, goal) * 5 if aim else nc, seq, q, nc])
				seq += 1
	var npcs := Quests.npc_cells(s)
	for q in dist_map.keys():
		dist_map[q].occupied = false
		if q == start:
			continue
		for off in (small if dist_map[q].get("squeeze", false) else foot):
			if occ.has(q + off) or npcs.has(q + off):
				dist_map[q].occupied = true
				break
	return dist_map

