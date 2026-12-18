extends SceneTree
## Writes the end of scripts/core/path_flood.gd, from its "Generated" marker on: run() and its two copies of the search.
## Each copy has its 8 steps written out, one block per direction: a loop over the directions, or a call per step, made
## the search a fifth to a third slower. Edit the templates here, never the generated code, then run
##   Godot --headless --path . -s res://tests/helpers/gen_path_flood.gd
## and tests/flood_test.tscn (which compares the search with the old one) and tests/path_bench.tscn (the timings).

const PATH := "res://scripts/core/path_flood.gd"
const MARK := "## ---- Generated from here on by tests/helpers/gen_path_flood.gd: edit the templates there, then run it. ----"

## [label, where q is, the bit of dm that bars it (0: a side step, never barred)], in the order the search has always
## tried them.
const DIRS := [["+x", "p + 1", 0], ["-x", "p - 1", 0], ["+y", "p + w", 0], ["-y", "p - w", 0],
	["+x+y", "p + w + 1", 1], ["+x-y", "p - w + 1", 2], ["-x+y", "p + w - 1", 4], ["-x-y", "p - w - 1", 8]]

const RUN := """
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
"""

const LOCALS := """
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
"""

const POP := """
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
"""

const PLAIN := """
## run() with none of the rare rules in play.
func _loop_plain(budget: int, fast: int, dmt: PackedInt32Array) -> void:
@LOCALS@@POP@		var c5 := cost + 5
		if c5 > budget:
			continue
		var dm: int = smask if p == start else (info_[p] >> DIAG_SHIFT) & 15
@BLOCKS@"""

const FULL := """
## run() with every rule.
func _loop(budget: int, goal: int, aim: bool, gx: int, gy: int, climb: int, cages: Array, fears: Array, fast: int,
		dmt: PackedInt32Array) -> void:
@LOCALS@	var pr: int
	var rare := not cages.is_empty() or not fears.is_empty()
	if aim:
		b = 5 * maxi(absi(start % w - gx), absi(start / w - gy))
@POP@		if p == goal:
			break
		var pinf: int = info_[p]
		if p != start and (pinf & TRAP):
			continue
		var c5 := cost + 5
		if c5 > budget:
			continue
		var dm: int = smask if p == start else (pinf >> DIAG_SHIFT) & 15
		var cl := climb if p == start else 0
@BLOCKS@"""

## One step to q: what it costs (looked at once per square: info[]), then the usual Dijkstra relaxation.
const STEP_HEAD := """
q = @Q@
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
"""

const PLAIN_TAIL := """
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
"""

const FULL_TAIL := """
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
"""

func _strip(t: String) -> String:
	return t.trim_prefix("\n")

func _indent(t: String, n: int) -> String:
	var tabs := "\t".repeat(n)
	var out := PackedStringArray()
	for line in _strip(t).split("\n"):
		out.append(tabs + line if line != "" else "")
	return "\n".join(out)

func _blocks(tail: String) -> String:
	var out := ""
	for d in DIRS:
		var body := (_strip(STEP_HEAD) + _strip(tail)).replace("@Q@", d[1])
		if d[2] == 0:
			out += "\t\t# %s\n%s" % [d[0], _indent(body, 2)]
		else:
			out += "\t\t# %s, unless a corner bars it\n\t\tif not (dm & %d):\n%s" % [d[0], d[2], _indent(body, 3)]
	return out

func _init() -> void:
	var src := FileAccess.get_file_as_string(PATH)
	var at := src.find(MARK)
	if at < 0:
		push_error("no marker in " + PATH)
		quit(1)
		return
	var gen := MARK + "\n" + RUN
	for t in [[PLAIN, PLAIN_TAIL], [FULL, FULL_TAIL]]:
		gen += t[0].replace("@LOCALS@", _strip(LOCALS)).replace("@POP@", _strip(POP)).replace("@BLOCKS@", _blocks(t[1]))
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	f.store_string(src.substr(0, at) + gen)
	f.close()
	print("wrote %s: %d lines generated" % [PATH, gen.count("\n")])
	quit()
