class_name PathFlood
extends RefCounted
## One movement search over the grid (CombatEngine.flood): Dijkstra, or A* toward a goal out of a fight, with every
## rule CombatEngine.reachable has always applied (footprints and squeezing, difficult ground, creatures in the way,
## doors, pits, known traps, Forcecages, fear, crawling, a climb out of a pit, walls of thorns).
##
## It gives exactly the answers the old Dictionary-and-heap search gave (tests/flood_test.gd keeps that search and
## compares, rule by rule): the same squares, costs and "from" links, found in the same order. Only the bookkeeping
## is different (2026-12-17, about 40 times faster; tests/path_bench.gd measures it):
## - flat arrays over a window of the map (every square the budget could reach, plus a border one square outside the
##   map) instead of Dictionaries keyed by Vector2i, so a step is a few array reads and no bounds checks;
## - what a square is (can the mover stand there, is it difficult, does it bar a diagonal step) comes from its
##   terrain byte through a 256-entry table made once per search; only squares with something more on them (a
##   creature, an NPC, a door, a Wall of Force, a zone or an aura, difficult ground the mover may ignore) are worked
##   out one by one, the first time the search looks at them;
## - what a step into a square costs is worked out once per square (info[]), not on each of the 8 steps into it;
## - a bucket queue (one list per exact priority, first in first out) instead of a binary heap: it pops in the same
##   order the heap did (lowest priority, then earliest pushed);
## - the 8 directions are written out (generated from one template, see tools note at run()).
## reachable() turns the result into its {cell: {"cost", "from", "occupied"}} Dictionary; a mover that only needs one
## path (CombatEngine.move, Follow) reads it straight from here (path_to, cost_at, squeeze_at) and skips that step.

const INF := 0x3fffffff
## info[]: 0 = not looked at yet, -1 = the mover can't go there, else the cost of a step into it | flags | the
## diagonal steps out of it that a wall's corner bars (bits 16..19: directions 4..7 of run()).
const STEP := 0xfff
const SQUEEZE := 1 << 12
const OCCUPIED := 1 << 13
const TRAP := 1 << 14
const DIAG_SHIFT := 16
## Square flags (lut[] by terrain byte, ov[] for squares with more on them).
const C_BLOCK := 1     # can't be part of the mover's space (CombatEngine._can_stand_path)
const C_WALLISH := 2   # a wall or the map's edge cuts in here (CombatEngine._walls_in: squeezing)
const C_BM := 4        # bars a diagonal step past its corner (EngineBase.blocks_move)
const C_SLOW := 8      # costs double to cross in a fight (difficult ground, another creature's space)
const C_OCC := 16      # someone stands here (a creature or an NPC): pass through, don't stop
const C_LAZY := 32     # look closer (_cell) before using it
const C_SET := 64      # ov[]: worked out (0 there = read lut[] instead)
const C_ZONE := 128    # ov[], with C_LAZY: a zone or an aura could make it difficult ground (is_difficult must say)
## Terrain byte of a square outside the map (wt[]).
const OOB := 255
const HARD := C_LAZY | C_BLOCK   # in run(): leave it to _corner

var x0 := 0
var y0 := 0
var ww := 1
var wh := 1
var start := 0
var dist := PackedInt32Array()
var from := PackedInt32Array()
var info := PackedInt32Array()
## Squares in the order they were first reached (the order reachable()'s Dictionary has always had).
var found := PackedInt32Array()

# ---- what the search knows about the mover and the map (set up by CombatEngine.flood)
var eng: EngineBase
var c: Dictionary
var wt := PackedByteArray()    # the window's terrain bytes (OOB outside the map)
var lut := PackedByteArray()   # square flags by terrain byte, for this mover
var ov := PackedByteArray()    # square flags where more than the terrain counts (0 = use lut)
var foot := PackedInt32Array()
var small := PackedInt32Array()
var flying := false
var doors := false
var pass_walls := false
var pass_creatures := false
var high := false
var water_only := false
var force_on := false
var slow_on := false
var dif_on := false
var crawl := false
var occ: Dictionary = {}
var blocks_by: Dictionary = {}
var slows_by: Dictionary = {}
var npcs: Dictionary = {}
var door_cells: Dictionary = {}
var thorn: Dictionary = {}
var traps: Dictionary = {}

## Window index of map square `p`, or -1 outside the window.
func idx(p: Vector2i) -> int:
	var x := p.x - x0
	var y := p.y - y0
	if x < 0 or y < 0 or x >= ww or y >= wh:
		return -1
	return y * ww + x

## Map square of window index `i`.
func at(i: int) -> Vector2i:
	return Vector2i(x0 + i % ww, y0 + i / ww)

func has(p: Vector2i) -> bool:
	var i := idx(p)
	return i >= 0 and dist[i] < INF

## Feet spent to get to `p` (INF when it wasn't reached).
func cost_at(p: Vector2i) -> int:
	var i := idx(p)
	return dist[i] if i >= 0 else INF

## Whether the mover squeezes (PHB p.192) to fit into `p`.
func squeeze_at(p: Vector2i) -> bool:
	var i := idx(p)
	return i >= 0 and i != start and dist[i] < INF and (info[i] & SQUEEZE) != 0

## Whether someone else stands in the space the mover would take at `p` (it may pass, not stop).
func occupied_at(p: Vector2i) -> bool:
	var i := idx(p)
	return i >= 0 and i != start and dist[i] < INF and (info[i] & OCCUPIED) != 0

## The squares stepped through to `dest`, the start left out ([] when it wasn't reached or someone stands there):
## what CombatEngine.path_to gives on reachable()'s Dictionary.
func path_to(dest: Vector2i) -> Array:
	var out: Array = []
	var i := idx(dest)
	if i < 0 or dist[i] >= INF or (i != start and (info[i] & OCCUPIED) != 0):
		return out
	while i != start:
		out.append(at(i))
		i = from[i]
	out.reverse()
	return out

## The squares the mover could stop on (reached, nobody else there), the start among them, in the order found: what
## the movement preview tints.
func stop_cells() -> Array:
	var out: Array = []
	var w := ww
	var in_ := info
	for i in found:
		if i == start or not (in_[i] & OCCUPIED):
			out.append(Vector2i(x0 + i % w, y0 + i / w))
	return out

## reachable()'s answer: {cell: {"cost": ft, "from": cell, "occupied": bool}} (plus "squeeze": true where it squeezes,
## before "occupied", as it always was), the cells in the order the search first reached them.
func to_dict() -> Dictionary:
	var out := {}
	var w := ww
	var ox := x0
	var oy := y0
	var d_ := dist
	var f_ := from
	var in_ := info
	for i in found:
		var f: int = f_[i]
		var inf: int = in_[i]
		if i == start:
			out[Vector2i(ox + i % w, oy + i / w)] = {"cost": d_[i], "from": Vector2i(ox + f % w, oy + f / w), "occupied": false}
		elif inf & SQUEEZE:
			out[Vector2i(ox + i % w, oy + i / w)] = {"cost": d_[i], "from": Vector2i(ox + f % w, oy + f / w), "squeeze": true,
				"occupied": (inf & OCCUPIED) != 0}
		else:
			out[Vector2i(ox + i % w, oy + i / w)] = {"cost": d_[i], "from": Vector2i(ox + f % w, oy + f / w),
				"occupied": (inf & OCCUPIED) != 0}
	return out

## The flags of terrain byte `v` for this mover when nothing else is on the square (what _cell would say there),
## with C_LAZY where it must be looked at square by square. Difficult ground: EngineBase.difficult_ground answers for
## terrain bytes 0..4 once per search (C_SLOW); a mover with winter boots (whose answer depends on the ground byte
## too) and any other terrain byte go square by square to is_difficult (C_LAZY).
## The part that depends on four flags only is made once per combination and kept.
static var _luts := {}

func make_lut() -> void:
	var key: int = int(flying) | (int(pass_walls) << 1) | (int(water_only) << 2) | (int(dif_on) << 3)
	var base: PackedByteArray = _luts.get(key, PackedByteArray())
	if base.is_empty():
		base.resize(256)
		for v in 256:
			var f := 0
			if v == OOB:
				f = C_BLOCK | C_WALLISH | C_BM
			else:
				if v == EngineBase.WALL or v == EngineBase.PIT:
					f |= C_BM
				if v == EngineBase.WALL:
					f |= C_WALLISH
				if ((v == EngineBase.WALL or (v == EngineBase.PIT and not flying)) and not pass_walls) or (v != EngineBase.WATER and water_only):
					f |= C_BLOCK
				elif dif_on and v > EngineBase.PIT:
					f |= C_LAZY
			base[v] = f
		_luts[key] = base
	if not dif_on:
		lut = base
		return
	lut = base.duplicate()
	var boots: bool = c.get("tags", {}).has("winter_boots")
	for v in EngineBase.PIT + 1:
		if lut[v] & C_BLOCK:
			continue
		if boots:
			lut[v] |= C_LAZY
		elif eng.difficult_ground(v, -1, c) == 1:
			lut[v] |= C_SLOW

## Whether creature `o`'s space stops the mover (a hostile creature less than two sizes apart, unless the mover
## slips through or flies over it: _can_stand_path), and whether crossing it costs double in a fight (PHB p.191).
## Worked out the first time the search meets it.
func _rules(o: Dictionary) -> void:
	blocks_by[o.id] = eng.hostile(o, c) and absi(eng.size_rank(o) - eng.size_rank(c)) < 2 and not pass_creatures \
			and not (c.tags.has("halfling_nimbleness") and eng.size_rank(o) > eng.size_rank(c)) and not eng.z_apart(c, o)
	slows_by[o.id] = not pass_creatures and not (high and eng.z_apart(c, o))

## The flags of window square `j`, everything counted; stored in ov[j].
func _cell(j: int) -> int:
	var v: int = wt[j]
	var f := 0
	if v == OOB:
		f = C_BLOCK | C_WALLISH | C_BM
		ov[j] = f | C_SET
		return f
	var p := at(j)
	var door_ok: bool = v == EngineBase.WALL and doors and door_cells.has(p) and MapObjects.door_passable(eng, c, p)
	var force: bool = force_on and eng.force_wall_at(p)
	if v == EngineBase.WALL or v == EngineBase.PIT or force:
		f |= C_BM
	if (v == EngineBase.WALL and not door_ok) or force:
		f |= C_WALLISH
	var o = occ.get(p, null)
	if o != null and not blocks_by.has(o.id):
		_rules(o)
	# The checks of CombatEngine._can_stand_path, in its order (a door the mover opens skips the rest).
	if not door_ok and (force or ((v == EngineBase.WALL or (v == EngineBase.PIT and not flying)) and not pass_walls) \
			or (v != EngineBase.WATER and water_only) or (o != null and blocks_by[o.id])):
		f |= C_BLOCK
	elif slow_on:
		# Difficult ground: EngineBase.is_difficult itself decides where a zone or an aura could reach (C_ZONE) or the
		# terrain table can't (C_LAZY there: winter boots, odd terrain bytes). Anywhere else it would only look at the
		# terrain, which lut[] already has (is_difficult scans every creature's auras: tens of microseconds a call).
		var dif := false
		if dif_on:
			dif = eng.is_difficult(p, c) if (ov[j] & C_ZONE) or (lut[v] & C_LAZY) else (lut[v] & C_SLOW) != 0
		if dif or (o != null and slows_by[o.id]):
			f |= C_SLOW
	if o != null or npcs.has(p):
		f |= C_OCC
	ov[j] = f | C_SET
	return f

## The flags of window square `j` (lut, or ov where more counts).
func flags(j: int) -> int:
	var f: int = ov[j]
	if f == 0:
		f = lut[wt[j]]
	if f & C_LAZY:
		return _cell(j)
	return f & ~C_SET

## Whether the mover's corner can go to window index `q`, what a step there costs, and which diagonal steps out of it
## a corner bars: stored in info[q]. (Run once per square; the reads are written out for speed.)
func _corner(q: int) -> int:
	var ov_ := ov
	var lut_ := lut
	var wt_ := wt
	if wt_[q] == OOB:
		info[q] = -1
		return -1
	var inf := 0
	var step := 5
	if small.is_empty() and foot.size() == 1:
		# A one-square creature (most of them).
		var f: int = ov_[q]
		if f == 0:
			f = lut_[wt_[q]]
		if f & C_LAZY:
			f = _cell(q)
		if f & C_BLOCK:
			info[q] = -1
			return -1
		if slow_on:
			if f & C_SLOW:
				step = 10
			if not thorn.is_empty():
				var p := at(q)
				if thorn.has(p):
					step = maxi(step, 5 * int(thorn[p]))
		if f & C_OCC:
			inf = OCCUPIED
	else:
		# A bigger one: what any square of its space has (one pass, the reads written out).
		var qf := foot
		var any := 0
		for o in foot:
			var j: int = q + o
			var f: int = ov_[j]
			if f == 0:
				f = lut_[wt_[j]]
			if f & C_LAZY:
				f = _cell(j)
			any |= f
		if any & C_BLOCK:
			# Too big for the gap: it squeezes through if a creature one size smaller would fit (walls must be what's
			# in the way, see CombatEngine._walls_in).
			if small.is_empty() or not (any & C_WALLISH):
				info[q] = -1
				return -1
			any = 0
			for o in small:
				var j: int = q + o
				var f: int = ov_[j]
				if f == 0:
					f = lut_[wt_[j]]
				if f & C_LAZY:
					f = _cell(j)
				any |= f
			if any & C_BLOCK:
				info[q] = -1
				return -1
			qf = small
			inf = SQUEEZE
		if slow_on:
			if any & C_SLOW:
				step = 10
			if not thorn.is_empty():
				for o in qf:
					var p := at(q + o)
					if thorn.has(p):
						step = maxi(step, 5 * int(thorn[p]))
		if any & C_OCC:
			inf |= OCCUPIED
	if crawl:
		step += 5
	if inf & SQUEEZE:
		step += 5
	if not traps.is_empty() and traps.has(at(q)):
		inf |= TRAP
	# The diagonal steps out of q that a wall's corner bars (only the terrain bars them, and a Wall of Force).
	var dm := 0
	if force_on:
		dm = diag_mask(q)
	elif not pass_walls:
		var w := ww
		var r_: bool = (lut_[wt_[q + 1]] & C_BM) != 0
		var l_: bool = (lut_[wt_[q - 1]] & C_BM) != 0
		var d_: bool = (lut_[wt_[q + w]] & C_BM) != 0
		var u_: bool = (lut_[wt_[q - w]] & C_BM) != 0
		dm = (1 if r_ or d_ else 0) | (2 if r_ or u_ else 0) | (4 if l_ or d_ else 0) | (8 if l_ or u_ else 0)
	inf |= mini(step, STEP) | (dm << DIAG_SHIFT)
	info[q] = inf
	return inf

## Bits 0..3: the diagonal steps (directions 4..7 of run()) out of window square `p` that a wall's corner bars
## (EngineBase.blocks_move on either side square). Nothing bars a creature that passes through walls.
func diag_mask(p: int) -> int:
	if pass_walls:
		return 0
	var w := ww
	var r_ := (flags(p + 1) & C_BM) != 0
	var l_ := (flags(p - 1) & C_BM) != 0
	var d_ := (flags(p + w) & C_BM) != 0
	var u_ := (flags(p - w) & C_BM) != 0
	return (1 if r_ or d_ else 0) | (2 if r_ or u_ else 0) | (4 if l_ or d_ else 0) | (8 if l_ or u_ else 0)

## A step from p to q that a Forcecage's wall cuts, or that brings a frightened mover closer to what it fears.
func _barred(p: int, q: int, cages: Array, fears: Array) -> bool:
	var ce := eng as CombatEngine
	var pp := at(p)
	var qq := at(q)
	if not cages.is_empty() and ce._cage_cut(cages, pp, qq):
		return true
	for f in fears:
		if ce._dist_from(c, qq, f) < ce._dist_from(c, pp, f):
			return true
	return false

## ---- Generated from here on by tests/helpers/gen_path_flood.gd: edit the templates there, then run it. ----

## The search itself. `goal`: window index to stop at (-1: none); `aim`: steer at it (A*; gx, gy its window x and y);
## `climb`: extra feet for the first step (out of a pit); `cages` / `fears`: see CombatEngine.flood.
## Two copies of it follow: _loop_plain when none of the rare rules is in play (no goal, known trap, pit to climb out
## of, Forcecage or fear: the movement preview, most of the AI's searches) and _loop with every rule. In both, the 8
## steps are one block written out per direction, with _corner's common case written out too (`fast`: a one-square or
## a 2x2 mover, no crawling, traps, thorns, Wall of Force or passing through walls, on a square nobody needs a closer
## look at).
func run(budget: int, goal: int, aim: bool, gx: int, gy: int, climb: int, cages: Array, fears: Array) -> void:
	var w := ww
	var fast := 0
	if not (crawl or force_on or pass_walls) and traps.is_empty() and thorn.is_empty():
		if foot.size() == 1 and small.is_empty():
			fast = 1
		elif foot == PackedInt32Array([0, w, 1, w + 1]):
			fast = 2
	# _corner's diagonal mask by which side squares bar a corner (bit 0 +x, 1 -x, 2 +y, 3 -y), shifted into place.
	var dmt := PackedInt32Array()
	dmt.resize(16)
	for i in 16:
		var r_ := i & 1
		var l_ := i & 2
		var dn := i & 4
		var u_ := i & 8
		dmt[i] = ((1 if r_ or dn else 0) | (2 if r_ or u_ else 0) | (4 if l_ or dn else 0) | (8 if l_ or u_ else 0)) << DIAG_SHIFT
	dist[start] = 0
	from[start] = start
	found.append(start)
	if goal < 0 and not aim and climb == 0 and cages.is_empty() and fears.is_empty() and traps.is_empty():
		_loop_plain(budget, fast, dmt)
	else:
		_loop(budget, goal, aim, gx, gy, climb, cages, fears, fast, dmt)

## run() with none of the rare rules in play.
func _loop_plain(budget: int, fast: int, dmt: PackedInt32Array) -> void:
	var d_ := dist
	var info_ := info
	var from_ := from
	var found_ := found
	var ov_ := ov
	var lut_ := lut
	var wt_ := wt
	var w := ww
	var w1 := w + 1
	var smask := diag_mask(start)
	var slowbit := C_SLOW if slow_on else 0
	var buckets: Array = []
	var nb := 0
	var b := 0
	var cur := PackedInt32Array([start, 0])
	var k := 0
	var q: int
	var dq: int
	var inf: int
	var nc: int
	var f: int
	var g: int
	while true:
		if k >= cur.size():
			# The next priority with anything waiting.
			b += 1
			while b < nb and (buckets[b] as PackedInt32Array).is_empty():
				b += 1
			if b >= nb:
				break
			cur = buckets[b]
			buckets[b] = PackedInt32Array()
			k = 0
		var p: int = cur[k]
		var cost: int = cur[k + 1]
		k += 2
		if cost > d_[p]:
			continue
		var c5 := cost + 5
		if c5 > budget:
			continue
		var dm: int = smask if p == start else (info_[p] >> DIAG_SHIFT) & 15
		# +x
		q = p + 1
		dq = d_[q]
		if dq > c5:
			inf = info_[q]
			if inf == 0:
				# First look at q: _corner, its common cases written out.
				f = 0
				if fast != 0:
					f = ov_[q]
					if f == 0:
						f = lut_[wt_[q]]
					if fast == 2 and not (f & HARD):
						g = ov_[q + 1]
						f |= g if g != 0 else lut_[wt_[q + 1]]
						g = ov_[q + w]
						f |= g if g != 0 else lut_[wt_[q + w]]
						g = ov_[q + w1]
						f |= g if g != 0 else lut_[wt_[q + w1]]
				if fast == 0 or (f & HARD):
					inf = _corner(q)
				else:
					g = ((lut_[wt_[q + 1]] & C_BM) >> 2) | ((lut_[wt_[q - 1]] & C_BM) >> 1) | (lut_[wt_[q + w]] & C_BM) | ((lut_[wt_[q - w]] & C_BM) << 1)
					inf = (10 if f & slowbit else 5) | (OCCUPIED if f & C_OCC else 0) | dmt[g]
					info_[q] = inf
			if inf > 0:
				nc = cost + (inf & STEP)
				if nc <= budget and nc < dq:
					if dq == INF:
						found_.append(q)
					d_[q] = nc
					from_[q] = p
					if nc == b:
						cur.append(q)
						cur.append(nc)
					else:
						while nb <= nc:
							buckets.append(PackedInt32Array())
							nb += 1
						buckets[nc].append(q)
						buckets[nc].append(nc)
		# -x
		q = p - 1
		dq = d_[q]
		if dq > c5:
			inf = info_[q]
			if inf == 0:
				# First look at q: _corner, its common cases written out.
				f = 0
				if fast != 0:
					f = ov_[q]
					if f == 0:
						f = lut_[wt_[q]]
					if fast == 2 and not (f & HARD):
						g = ov_[q + 1]
						f |= g if g != 0 else lut_[wt_[q + 1]]
						g = ov_[q + w]
						f |= g if g != 0 else lut_[wt_[q + w]]
						g = ov_[q + w1]
						f |= g if g != 0 else lut_[wt_[q + w1]]
				if fast == 0 or (f & HARD):
					inf = _corner(q)
				else:
					g = ((lut_[wt_[q + 1]] & C_BM) >> 2) | ((lut_[wt_[q - 1]] & C_BM) >> 1) | (lut_[wt_[q + w]] & C_BM) | ((lut_[wt_[q - w]] & C_BM) << 1)
					inf = (10 if f & slowbit else 5) | (OCCUPIED if f & C_OCC else 0) | dmt[g]
					info_[q] = inf
			if inf > 0:
				nc = cost + (inf & STEP)
				if nc <= budget and nc < dq:
					if dq == INF:
						found_.append(q)
					d_[q] = nc
					from_[q] = p
					if nc == b:
						cur.append(q)
						cur.append(nc)
					else:
						while nb <= nc:
							buckets.append(PackedInt32Array())
							nb += 1
						buckets[nc].append(q)
						buckets[nc].append(nc)
		# +y
		q = p + w
		dq = d_[q]
		if dq > c5:
			inf = info_[q]
			if inf == 0:
				# First look at q: _corner, its common cases written out.
				f = 0
				if fast != 0:
					f = ov_[q]
					if f == 0:
						f = lut_[wt_[q]]
					if fast == 2 and not (f & HARD):
						g = ov_[q + 1]
						f |= g if g != 0 else lut_[wt_[q + 1]]
						g = ov_[q + w]
						f |= g if g != 0 else lut_[wt_[q + w]]
						g = ov_[q + w1]
						f |= g if g != 0 else lut_[wt_[q + w1]]
				if fast == 0 or (f & HARD):
					inf = _corner(q)
				else:
					g = ((lut_[wt_[q + 1]] & C_BM) >> 2) | ((lut_[wt_[q - 1]] & C_BM) >> 1) | (lut_[wt_[q + w]] & C_BM) | ((lut_[wt_[q - w]] & C_BM) << 1)
					inf = (10 if f & slowbit else 5) | (OCCUPIED if f & C_OCC else 0) | dmt[g]
					info_[q] = inf
			if inf > 0:
				nc = cost + (inf & STEP)
				if nc <= budget and nc < dq:
					if dq == INF:
						found_.append(q)
					d_[q] = nc
					from_[q] = p
					if nc == b:
						cur.append(q)
						cur.append(nc)
					else:
						while nb <= nc:
							buckets.append(PackedInt32Array())
							nb += 1
						buckets[nc].append(q)
						buckets[nc].append(nc)
		# -y
		q = p - w
		dq = d_[q]
		if dq > c5:
			inf = info_[q]
			if inf == 0:
				# First look at q: _corner, its common cases written out.
				f = 0
				if fast != 0:
					f = ov_[q]
					if f == 0:
						f = lut_[wt_[q]]
					if fast == 2 and not (f & HARD):
						g = ov_[q + 1]
						f |= g if g != 0 else lut_[wt_[q + 1]]
						g = ov_[q + w]
						f |= g if g != 0 else lut_[wt_[q + w]]
						g = ov_[q + w1]
						f |= g if g != 0 else lut_[wt_[q + w1]]
				if fast == 0 or (f & HARD):
					inf = _corner(q)
				else:
					g = ((lut_[wt_[q + 1]] & C_BM) >> 2) | ((lut_[wt_[q - 1]] & C_BM) >> 1) | (lut_[wt_[q + w]] & C_BM) | ((lut_[wt_[q - w]] & C_BM) << 1)
					inf = (10 if f & slowbit else 5) | (OCCUPIED if f & C_OCC else 0) | dmt[g]
					info_[q] = inf
			if inf > 0:
				nc = cost + (inf & STEP)
				if nc <= budget and nc < dq:
					if dq == INF:
						found_.append(q)
					d_[q] = nc
					from_[q] = p
					if nc == b:
						cur.append(q)
						cur.append(nc)
					else:
						while nb <= nc:
							buckets.append(PackedInt32Array())
							nb += 1
						buckets[nc].append(q)
						buckets[nc].append(nc)
		# +x+y, unless a corner bars it
		if not (dm & 1):
			q = p + w + 1
			dq = d_[q]
			if dq > c5:
				inf = info_[q]
				if inf == 0:
					# First look at q: _corner, its common cases written out.
					f = 0
					if fast != 0:
						f = ov_[q]
						if f == 0:
							f = lut_[wt_[q]]
						if fast == 2 and not (f & HARD):
							g = ov_[q + 1]
							f |= g if g != 0 else lut_[wt_[q + 1]]
							g = ov_[q + w]
							f |= g if g != 0 else lut_[wt_[q + w]]
							g = ov_[q + w1]
							f |= g if g != 0 else lut_[wt_[q + w1]]
					if fast == 0 or (f & HARD):
						inf = _corner(q)
					else:
						g = ((lut_[wt_[q + 1]] & C_BM) >> 2) | ((lut_[wt_[q - 1]] & C_BM) >> 1) | (lut_[wt_[q + w]] & C_BM) | ((lut_[wt_[q - w]] & C_BM) << 1)
						inf = (10 if f & slowbit else 5) | (OCCUPIED if f & C_OCC else 0) | dmt[g]
						info_[q] = inf
				if inf > 0:
					nc = cost + (inf & STEP)
					if nc <= budget and nc < dq:
						if dq == INF:
							found_.append(q)
						d_[q] = nc
						from_[q] = p
						if nc == b:
							cur.append(q)
							cur.append(nc)
						else:
							while nb <= nc:
								buckets.append(PackedInt32Array())
								nb += 1
							buckets[nc].append(q)
							buckets[nc].append(nc)
		# +x-y, unless a corner bars it
		if not (dm & 2):
			q = p - w + 1
			dq = d_[q]
			if dq > c5:
				inf = info_[q]
				if inf == 0:
					# First look at q: _corner, its common cases written out.
					f = 0
					if fast != 0:
						f = ov_[q]
						if f == 0:
							f = lut_[wt_[q]]
						if fast == 2 and not (f & HARD):
							g = ov_[q + 1]
							f |= g if g != 0 else lut_[wt_[q + 1]]
							g = ov_[q + w]
							f |= g if g != 0 else lut_[wt_[q + w]]
							g = ov_[q + w1]
							f |= g if g != 0 else lut_[wt_[q + w1]]
					if fast == 0 or (f & HARD):
						inf = _corner(q)
					else:
						g = ((lut_[wt_[q + 1]] & C_BM) >> 2) | ((lut_[wt_[q - 1]] & C_BM) >> 1) | (lut_[wt_[q + w]] & C_BM) | ((lut_[wt_[q - w]] & C_BM) << 1)
						inf = (10 if f & slowbit else 5) | (OCCUPIED if f & C_OCC else 0) | dmt[g]
						info_[q] = inf
				if inf > 0:
					nc = cost + (inf & STEP)
					if nc <= budget and nc < dq:
						if dq == INF:
							found_.append(q)
						d_[q] = nc
						from_[q] = p
						if nc == b:
							cur.append(q)
							cur.append(nc)
						else:
							while nb <= nc:
								buckets.append(PackedInt32Array())
								nb += 1
							buckets[nc].append(q)
							buckets[nc].append(nc)
		# -x+y, unless a corner bars it
		if not (dm & 4):
			q = p + w - 1
			dq = d_[q]
			if dq > c5:
				inf = info_[q]
				if inf == 0:
					# First look at q: _corner, its common cases written out.
					f = 0
					if fast != 0:
						f = ov_[q]
						if f == 0:
							f = lut_[wt_[q]]
						if fast == 2 and not (f & HARD):
							g = ov_[q + 1]
							f |= g if g != 0 else lut_[wt_[q + 1]]
							g = ov_[q + w]
							f |= g if g != 0 else lut_[wt_[q + w]]
							g = ov_[q + w1]
							f |= g if g != 0 else lut_[wt_[q + w1]]
					if fast == 0 or (f & HARD):
						inf = _corner(q)
					else:
						g = ((lut_[wt_[q + 1]] & C_BM) >> 2) | ((lut_[wt_[q - 1]] & C_BM) >> 1) | (lut_[wt_[q + w]] & C_BM) | ((lut_[wt_[q - w]] & C_BM) << 1)
						inf = (10 if f & slowbit else 5) | (OCCUPIED if f & C_OCC else 0) | dmt[g]
						info_[q] = inf
				if inf > 0:
					nc = cost + (inf & STEP)
					if nc <= budget and nc < dq:
						if dq == INF:
							found_.append(q)
						d_[q] = nc
						from_[q] = p
						if nc == b:
							cur.append(q)
							cur.append(nc)
						else:
							while nb <= nc:
								buckets.append(PackedInt32Array())
								nb += 1
							buckets[nc].append(q)
							buckets[nc].append(nc)
		# -x-y, unless a corner bars it
		if not (dm & 8):
			q = p - w - 1
			dq = d_[q]
			if dq > c5:
				inf = info_[q]
				if inf == 0:
					# First look at q: _corner, its common cases written out.
					f = 0
					if fast != 0:
						f = ov_[q]
						if f == 0:
							f = lut_[wt_[q]]
						if fast == 2 and not (f & HARD):
							g = ov_[q + 1]
							f |= g if g != 0 else lut_[wt_[q + 1]]
							g = ov_[q + w]
							f |= g if g != 0 else lut_[wt_[q + w]]
							g = ov_[q + w1]
							f |= g if g != 0 else lut_[wt_[q + w1]]
					if fast == 0 or (f & HARD):
						inf = _corner(q)
					else:
						g = ((lut_[wt_[q + 1]] & C_BM) >> 2) | ((lut_[wt_[q - 1]] & C_BM) >> 1) | (lut_[wt_[q + w]] & C_BM) | ((lut_[wt_[q - w]] & C_BM) << 1)
						inf = (10 if f & slowbit else 5) | (OCCUPIED if f & C_OCC else 0) | dmt[g]
						info_[q] = inf
				if inf > 0:
					nc = cost + (inf & STEP)
					if nc <= budget and nc < dq:
						if dq == INF:
							found_.append(q)
						d_[q] = nc
						from_[q] = p
						if nc == b:
							cur.append(q)
							cur.append(nc)
						else:
							while nb <= nc:
								buckets.append(PackedInt32Array())
								nb += 1
							buckets[nc].append(q)
							buckets[nc].append(nc)

## run() with every rule.
func _loop(budget: int, goal: int, aim: bool, gx: int, gy: int, climb: int, cages: Array, fears: Array, fast: int,
		dmt: PackedInt32Array) -> void:
	var d_ := dist
	var info_ := info
	var from_ := from
	var found_ := found
	var ov_ := ov
	var lut_ := lut
	var wt_ := wt
	var w := ww
	var w1 := w + 1
	var smask := diag_mask(start)
	var slowbit := C_SLOW if slow_on else 0
	var buckets: Array = []
	var nb := 0
	var b := 0
	var cur := PackedInt32Array([start, 0])
	var k := 0
	var q: int
	var dq: int
	var inf: int
	var nc: int
	var f: int
	var g: int
	var pr: int
	var rare := not cages.is_empty() or not fears.is_empty()
	if aim:
		b = 5 * maxi(absi(start % w - gx), absi(start / w - gy))
	while true:
		if k >= cur.size():
			# The next priority with anything waiting.
			b += 1
			while b < nb and (buckets[b] as PackedInt32Array).is_empty():
				b += 1
			if b >= nb:
				break
			cur = buckets[b]
			buckets[b] = PackedInt32Array()
			k = 0
		var p: int = cur[k]
		var cost: int = cur[k + 1]
		k += 2
		if cost > d_[p]:
			continue
		if p == goal:
			break
		var pinf: int = info_[p]
		if p != start and (pinf & TRAP):
			continue
		var c5 := cost + 5
		if c5 > budget:
			continue
		var dm: int = smask if p == start else (pinf >> DIAG_SHIFT) & 15
		var cl := climb if p == start else 0
		# +x
		q = p + 1
		dq = d_[q]
		if dq > c5:
			inf = info_[q]
			if inf == 0:
				# First look at q: _corner, its common cases written out.
				f = 0
				if fast != 0:
					f = ov_[q]
					if f == 0:
						f = lut_[wt_[q]]
					if fast == 2 and not (f & HARD):
						g = ov_[q + 1]
						f |= g if g != 0 else lut_[wt_[q + 1]]
						g = ov_[q + w]
						f |= g if g != 0 else lut_[wt_[q + w]]
						g = ov_[q + w1]
						f |= g if g != 0 else lut_[wt_[q + w1]]
				if fast == 0 or (f & HARD):
					inf = _corner(q)
				else:
					g = ((lut_[wt_[q + 1]] & C_BM) >> 2) | ((lut_[wt_[q - 1]] & C_BM) >> 1) | (lut_[wt_[q + w]] & C_BM) | ((lut_[wt_[q - w]] & C_BM) << 1)
					inf = (10 if f & slowbit else 5) | (OCCUPIED if f & C_OCC else 0) | dmt[g]
					info_[q] = inf
			if inf > 0 and not (rare and _barred(p, q, cages, fears)):
				nc = cost + (inf & STEP) + cl
				if nc <= budget and nc < dq:
					if dq == INF:
						found_.append(q)
					d_[q] = nc
					from_[q] = p
					pr = nc + (5 * maxi(absi(q % w - gx), absi(q / w - gy)) if aim else 0)
					if pr == b:
						cur.append(q)
						cur.append(nc)
					else:
						while nb <= pr:
							buckets.append(PackedInt32Array())
							nb += 1
						buckets[pr].append(q)
						buckets[pr].append(nc)
		# -x
		q = p - 1
		dq = d_[q]
		if dq > c5:
			inf = info_[q]
			if inf == 0:
				# First look at q: _corner, its common cases written out.
				f = 0
				if fast != 0:
					f = ov_[q]
					if f == 0:
						f = lut_[wt_[q]]
					if fast == 2 and not (f & HARD):
						g = ov_[q + 1]
						f |= g if g != 0 else lut_[wt_[q + 1]]
						g = ov_[q + w]
						f |= g if g != 0 else lut_[wt_[q + w]]
						g = ov_[q + w1]
						f |= g if g != 0 else lut_[wt_[q + w1]]
				if fast == 0 or (f & HARD):
					inf = _corner(q)
				else:
					g = ((lut_[wt_[q + 1]] & C_BM) >> 2) | ((lut_[wt_[q - 1]] & C_BM) >> 1) | (lut_[wt_[q + w]] & C_BM) | ((lut_[wt_[q - w]] & C_BM) << 1)
					inf = (10 if f & slowbit else 5) | (OCCUPIED if f & C_OCC else 0) | dmt[g]
					info_[q] = inf
			if inf > 0 and not (rare and _barred(p, q, cages, fears)):
				nc = cost + (inf & STEP) + cl
				if nc <= budget and nc < dq:
					if dq == INF:
						found_.append(q)
					d_[q] = nc
					from_[q] = p
					pr = nc + (5 * maxi(absi(q % w - gx), absi(q / w - gy)) if aim else 0)
					if pr == b:
						cur.append(q)
						cur.append(nc)
					else:
						while nb <= pr:
							buckets.append(PackedInt32Array())
							nb += 1
						buckets[pr].append(q)
						buckets[pr].append(nc)
		# +y
		q = p + w
		dq = d_[q]
		if dq > c5:
			inf = info_[q]
			if inf == 0:
				# First look at q: _corner, its common cases written out.
				f = 0
				if fast != 0:
					f = ov_[q]
					if f == 0:
						f = lut_[wt_[q]]
					if fast == 2 and not (f & HARD):
						g = ov_[q + 1]
						f |= g if g != 0 else lut_[wt_[q + 1]]
						g = ov_[q + w]
						f |= g if g != 0 else lut_[wt_[q + w]]
						g = ov_[q + w1]
						f |= g if g != 0 else lut_[wt_[q + w1]]
				if fast == 0 or (f & HARD):
					inf = _corner(q)
				else:
					g = ((lut_[wt_[q + 1]] & C_BM) >> 2) | ((lut_[wt_[q - 1]] & C_BM) >> 1) | (lut_[wt_[q + w]] & C_BM) | ((lut_[wt_[q - w]] & C_BM) << 1)
					inf = (10 if f & slowbit else 5) | (OCCUPIED if f & C_OCC else 0) | dmt[g]
					info_[q] = inf
			if inf > 0 and not (rare and _barred(p, q, cages, fears)):
				nc = cost + (inf & STEP) + cl
				if nc <= budget and nc < dq:
					if dq == INF:
						found_.append(q)
					d_[q] = nc
					from_[q] = p
					pr = nc + (5 * maxi(absi(q % w - gx), absi(q / w - gy)) if aim else 0)
					if pr == b:
						cur.append(q)
						cur.append(nc)
					else:
						while nb <= pr:
							buckets.append(PackedInt32Array())
							nb += 1
						buckets[pr].append(q)
						buckets[pr].append(nc)
		# -y
		q = p - w
		dq = d_[q]
		if dq > c5:
			inf = info_[q]
			if inf == 0:
				# First look at q: _corner, its common cases written out.
				f = 0
				if fast != 0:
					f = ov_[q]
					if f == 0:
						f = lut_[wt_[q]]
					if fast == 2 and not (f & HARD):
						g = ov_[q + 1]
						f |= g if g != 0 else lut_[wt_[q + 1]]
						g = ov_[q + w]
						f |= g if g != 0 else lut_[wt_[q + w]]
						g = ov_[q + w1]
						f |= g if g != 0 else lut_[wt_[q + w1]]
				if fast == 0 or (f & HARD):
					inf = _corner(q)
				else:
					g = ((lut_[wt_[q + 1]] & C_BM) >> 2) | ((lut_[wt_[q - 1]] & C_BM) >> 1) | (lut_[wt_[q + w]] & C_BM) | ((lut_[wt_[q - w]] & C_BM) << 1)
					inf = (10 if f & slowbit else 5) | (OCCUPIED if f & C_OCC else 0) | dmt[g]
					info_[q] = inf
			if inf > 0 and not (rare and _barred(p, q, cages, fears)):
				nc = cost + (inf & STEP) + cl
				if nc <= budget and nc < dq:
					if dq == INF:
						found_.append(q)
					d_[q] = nc
					from_[q] = p
					pr = nc + (5 * maxi(absi(q % w - gx), absi(q / w - gy)) if aim else 0)
					if pr == b:
						cur.append(q)
						cur.append(nc)
					else:
						while nb <= pr:
							buckets.append(PackedInt32Array())
							nb += 1
						buckets[pr].append(q)
						buckets[pr].append(nc)
		# +x+y, unless a corner bars it
		if not (dm & 1):
			q = p + w + 1
			dq = d_[q]
			if dq > c5:
				inf = info_[q]
				if inf == 0:
					# First look at q: _corner, its common cases written out.
					f = 0
					if fast != 0:
						f = ov_[q]
						if f == 0:
							f = lut_[wt_[q]]
						if fast == 2 and not (f & HARD):
							g = ov_[q + 1]
							f |= g if g != 0 else lut_[wt_[q + 1]]
							g = ov_[q + w]
							f |= g if g != 0 else lut_[wt_[q + w]]
							g = ov_[q + w1]
							f |= g if g != 0 else lut_[wt_[q + w1]]
					if fast == 0 or (f & HARD):
						inf = _corner(q)
					else:
						g = ((lut_[wt_[q + 1]] & C_BM) >> 2) | ((lut_[wt_[q - 1]] & C_BM) >> 1) | (lut_[wt_[q + w]] & C_BM) | ((lut_[wt_[q - w]] & C_BM) << 1)
						inf = (10 if f & slowbit else 5) | (OCCUPIED if f & C_OCC else 0) | dmt[g]
						info_[q] = inf
				if inf > 0 and not (rare and _barred(p, q, cages, fears)):
					nc = cost + (inf & STEP) + cl
					if nc <= budget and nc < dq:
						if dq == INF:
							found_.append(q)
						d_[q] = nc
						from_[q] = p
						pr = nc + (5 * maxi(absi(q % w - gx), absi(q / w - gy)) if aim else 0)
						if pr == b:
							cur.append(q)
							cur.append(nc)
						else:
							while nb <= pr:
								buckets.append(PackedInt32Array())
								nb += 1
							buckets[pr].append(q)
							buckets[pr].append(nc)
		# +x-y, unless a corner bars it
		if not (dm & 2):
			q = p - w + 1
			dq = d_[q]
			if dq > c5:
				inf = info_[q]
				if inf == 0:
					# First look at q: _corner, its common cases written out.
					f = 0
					if fast != 0:
						f = ov_[q]
						if f == 0:
							f = lut_[wt_[q]]
						if fast == 2 and not (f & HARD):
							g = ov_[q + 1]
							f |= g if g != 0 else lut_[wt_[q + 1]]
							g = ov_[q + w]
							f |= g if g != 0 else lut_[wt_[q + w]]
							g = ov_[q + w1]
							f |= g if g != 0 else lut_[wt_[q + w1]]
					if fast == 0 or (f & HARD):
						inf = _corner(q)
					else:
						g = ((lut_[wt_[q + 1]] & C_BM) >> 2) | ((lut_[wt_[q - 1]] & C_BM) >> 1) | (lut_[wt_[q + w]] & C_BM) | ((lut_[wt_[q - w]] & C_BM) << 1)
						inf = (10 if f & slowbit else 5) | (OCCUPIED if f & C_OCC else 0) | dmt[g]
						info_[q] = inf
				if inf > 0 and not (rare and _barred(p, q, cages, fears)):
					nc = cost + (inf & STEP) + cl
					if nc <= budget and nc < dq:
						if dq == INF:
							found_.append(q)
						d_[q] = nc
						from_[q] = p
						pr = nc + (5 * maxi(absi(q % w - gx), absi(q / w - gy)) if aim else 0)
						if pr == b:
							cur.append(q)
							cur.append(nc)
						else:
							while nb <= pr:
								buckets.append(PackedInt32Array())
								nb += 1
							buckets[pr].append(q)
							buckets[pr].append(nc)
		# -x+y, unless a corner bars it
		if not (dm & 4):
			q = p + w - 1
			dq = d_[q]
			if dq > c5:
				inf = info_[q]
				if inf == 0:
					# First look at q: _corner, its common cases written out.
					f = 0
					if fast != 0:
						f = ov_[q]
						if f == 0:
							f = lut_[wt_[q]]
						if fast == 2 and not (f & HARD):
							g = ov_[q + 1]
							f |= g if g != 0 else lut_[wt_[q + 1]]
							g = ov_[q + w]
							f |= g if g != 0 else lut_[wt_[q + w]]
							g = ov_[q + w1]
							f |= g if g != 0 else lut_[wt_[q + w1]]
					if fast == 0 or (f & HARD):
						inf = _corner(q)
					else:
						g = ((lut_[wt_[q + 1]] & C_BM) >> 2) | ((lut_[wt_[q - 1]] & C_BM) >> 1) | (lut_[wt_[q + w]] & C_BM) | ((lut_[wt_[q - w]] & C_BM) << 1)
						inf = (10 if f & slowbit else 5) | (OCCUPIED if f & C_OCC else 0) | dmt[g]
						info_[q] = inf
				if inf > 0 and not (rare and _barred(p, q, cages, fears)):
					nc = cost + (inf & STEP) + cl
					if nc <= budget and nc < dq:
						if dq == INF:
							found_.append(q)
						d_[q] = nc
						from_[q] = p
						pr = nc + (5 * maxi(absi(q % w - gx), absi(q / w - gy)) if aim else 0)
						if pr == b:
							cur.append(q)
							cur.append(nc)
						else:
							while nb <= pr:
								buckets.append(PackedInt32Array())
								nb += 1
							buckets[pr].append(q)
							buckets[pr].append(nc)
		# -x-y, unless a corner bars it
		if not (dm & 8):
			q = p - w - 1
			dq = d_[q]
			if dq > c5:
				inf = info_[q]
				if inf == 0:
					# First look at q: _corner, its common cases written out.
					f = 0
					if fast != 0:
						f = ov_[q]
						if f == 0:
							f = lut_[wt_[q]]
						if fast == 2 and not (f & HARD):
							g = ov_[q + 1]
							f |= g if g != 0 else lut_[wt_[q + 1]]
							g = ov_[q + w]
							f |= g if g != 0 else lut_[wt_[q + w]]
							g = ov_[q + w1]
							f |= g if g != 0 else lut_[wt_[q + w1]]
					if fast == 0 or (f & HARD):
						inf = _corner(q)
					else:
						g = ((lut_[wt_[q + 1]] & C_BM) >> 2) | ((lut_[wt_[q - 1]] & C_BM) >> 1) | (lut_[wt_[q + w]] & C_BM) | ((lut_[wt_[q - w]] & C_BM) << 1)
						inf = (10 if f & slowbit else 5) | (OCCUPIED if f & C_OCC else 0) | dmt[g]
						info_[q] = inf
				if inf > 0 and not (rare and _barred(p, q, cages, fears)):
					nc = cost + (inf & STEP) + cl
					if nc <= budget and nc < dq:
						if dq == INF:
							found_.append(q)
						d_[q] = nc
						from_[q] = p
						pr = nc + (5 * maxi(absi(q % w - gx), absi(q / w - gy)) if aim else 0)
						if pr == b:
							cur.append(q)
							cur.append(nc)
						else:
							while nb <= pr:
								buckets.append(PackedInt32Array())
								nb += 1
							buckets[pr].append(q)
							buckets[pr].append(nc)
