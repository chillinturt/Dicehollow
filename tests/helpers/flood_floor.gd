extends RefCounted
## Lower bounds for PathFlood in GDScript, run on the very window a real search made (its wt[] terrain, lut[] table,
## start square and budget), so tests/path_bench.gd can say how close the real thing is to what GDScript allows:
## - bare(): the cheapest possible 8-way grid Dijkstra: no game rules beyond the terrain table (no creatures, no
##   memo: each step reads the table), bucket queue, flat arrays, all 8 directions written out;
## - rules(): bare() plus PathFlood's way of handling rules (each square classified once, the first time it is looked
##   at, into info[]: step cost, someone there, the diagonal mask), still all written out and with no function calls.
## Neither builds the Dictionary reachable() returns. Generated: the 8 step blocks of each come from one template.

const INF := 0x3fffffff
const C_BLOCK := 1
const C_BM := 4
const C_SLOW := 8
const C_OCC := 16

static func bare(fl: PathFlood, budget: int) -> int:
	var wt := fl.wt
	var lut := fl.lut
	var w := fl.ww
	var start := fl.start
	var n := wt.size()
	var dist := PackedInt32Array()
	dist.resize(n)
	dist.fill(INF)
	var from := PackedInt32Array()
	from.resize(n)
	var found := PackedInt32Array()
	var buckets: Array = []
	var nb := 0
	dist[start] = 0
	from[start] = start
	found.append(start)
	var cur := PackedInt32Array([start, 0])
	var b := 0
	var k := 0
	var q: int
	var dq: int
	var f: int
	var nc: int
	while true:
		if k >= cur.size():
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
		if cost > dist[p]:
			continue
		var c5 := cost + 5
		if c5 > budget:
			continue
		var r_ := (lut[wt[p + 1]] & C_BM) != 0
		var l_ := (lut[wt[p - 1]] & C_BM) != 0
		var d_ := (lut[wt[p + w]] & C_BM) != 0
		var u_ := (lut[wt[p - w]] & C_BM) != 0
		var pdm: int = (1 if r_ or d_ else 0) | (2 if r_ or u_ else 0) | (4 if l_ or d_ else 0) | (8 if l_ or u_ else 0)
		q = p + 1
		dq = dist[q]
		if dq > c5:
			f = lut[wt[q]]
			if not (f & C_BLOCK):
				nc = cost + (10 if f & C_SLOW else 5)
				if nc <= budget and nc < dq:
					if dq == INF:
						found.append(q)
					dist[q] = nc
					from[q] = p
					if nc == b:
						cur.append(q)
						cur.append(nc)
					else:
						while nb <= nc:
							buckets.append(PackedInt32Array())
							nb += 1
						buckets[nc].append(q)
						buckets[nc].append(nc)
		q = p - 1
		dq = dist[q]
		if dq > c5:
			f = lut[wt[q]]
			if not (f & C_BLOCK):
				nc = cost + (10 if f & C_SLOW else 5)
				if nc <= budget and nc < dq:
					if dq == INF:
						found.append(q)
					dist[q] = nc
					from[q] = p
					if nc == b:
						cur.append(q)
						cur.append(nc)
					else:
						while nb <= nc:
							buckets.append(PackedInt32Array())
							nb += 1
						buckets[nc].append(q)
						buckets[nc].append(nc)
		q = p + w
		dq = dist[q]
		if dq > c5:
			f = lut[wt[q]]
			if not (f & C_BLOCK):
				nc = cost + (10 if f & C_SLOW else 5)
				if nc <= budget and nc < dq:
					if dq == INF:
						found.append(q)
					dist[q] = nc
					from[q] = p
					if nc == b:
						cur.append(q)
						cur.append(nc)
					else:
						while nb <= nc:
							buckets.append(PackedInt32Array())
							nb += 1
						buckets[nc].append(q)
						buckets[nc].append(nc)
		q = p - w
		dq = dist[q]
		if dq > c5:
			f = lut[wt[q]]
			if not (f & C_BLOCK):
				nc = cost + (10 if f & C_SLOW else 5)
				if nc <= budget and nc < dq:
					if dq == INF:
						found.append(q)
					dist[q] = nc
					from[q] = p
					if nc == b:
						cur.append(q)
						cur.append(nc)
					else:
						while nb <= nc:
							buckets.append(PackedInt32Array())
							nb += 1
						buckets[nc].append(q)
						buckets[nc].append(nc)
		if not (pdm & 1):
			q = p + w + 1
			dq = dist[q]
			if dq > c5:
				f = lut[wt[q]]
				if not (f & C_BLOCK):
					nc = cost + (10 if f & C_SLOW else 5)
					if nc <= budget and nc < dq:
						if dq == INF:
							found.append(q)
						dist[q] = nc
						from[q] = p
						if nc == b:
							cur.append(q)
							cur.append(nc)
						else:
							while nb <= nc:
								buckets.append(PackedInt32Array())
								nb += 1
							buckets[nc].append(q)
							buckets[nc].append(nc)
		if not (pdm & 2):
			q = p - w + 1
			dq = dist[q]
			if dq > c5:
				f = lut[wt[q]]
				if not (f & C_BLOCK):
					nc = cost + (10 if f & C_SLOW else 5)
					if nc <= budget and nc < dq:
						if dq == INF:
							found.append(q)
						dist[q] = nc
						from[q] = p
						if nc == b:
							cur.append(q)
							cur.append(nc)
						else:
							while nb <= nc:
								buckets.append(PackedInt32Array())
								nb += 1
							buckets[nc].append(q)
							buckets[nc].append(nc)
		if not (pdm & 4):
			q = p + w - 1
			dq = dist[q]
			if dq > c5:
				f = lut[wt[q]]
				if not (f & C_BLOCK):
					nc = cost + (10 if f & C_SLOW else 5)
					if nc <= budget and nc < dq:
						if dq == INF:
							found.append(q)
						dist[q] = nc
						from[q] = p
						if nc == b:
							cur.append(q)
							cur.append(nc)
						else:
							while nb <= nc:
								buckets.append(PackedInt32Array())
								nb += 1
							buckets[nc].append(q)
							buckets[nc].append(nc)
		if not (pdm & 8):
			q = p - w - 1
			dq = dist[q]
			if dq > c5:
				f = lut[wt[q]]
				if not (f & C_BLOCK):
					nc = cost + (10 if f & C_SLOW else 5)
					if nc <= budget and nc < dq:
						if dq == INF:
							found.append(q)
						dist[q] = nc
						from[q] = p
						if nc == b:
							cur.append(q)
							cur.append(nc)
						else:
							while nb <= nc:
								buckets.append(PackedInt32Array())
								nb += 1
							buckets[nc].append(q)
							buckets[nc].append(nc)
	return found.size()

static func rules(fl: PathFlood, budget: int) -> int:
	var wt := fl.wt
	var lut := fl.lut
	var w := fl.ww
	var start := fl.start
	var n := wt.size()
	var dist := PackedInt32Array()
	dist.resize(n)
	dist.fill(INF)
	var from := PackedInt32Array()
	from.resize(n)
	var info := PackedInt32Array()
	info.resize(n)
	info.fill(0)
	var ov := PackedByteArray()
	ov.resize(n)
	ov.fill(0)
	var found := PackedInt32Array()
	var buckets: Array = []
	var nb := 0
	dist[start] = 0
	from[start] = start
	found.append(start)
	var cur := PackedInt32Array([start, 0])
	var b := 0
	var k := 0
	var q: int
	var dq: int
	var inf: int
	var nc: int
	var f: int
	var dm: int
	var sr_ := (lut[wt[start + 1]] & C_BM) != 0
	var sl_ := (lut[wt[start - 1]] & C_BM) != 0
	var sd_ := (lut[wt[start + w]] & C_BM) != 0
	var su_ := (lut[wt[start - w]] & C_BM) != 0
	var smask: int = (1 if sr_ or sd_ else 0) | (2 if sr_ or su_ else 0) | (4 if sl_ or sd_ else 0) | (8 if sl_ or su_ else 0)
	while true:
		if k >= cur.size():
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
		if cost > dist[p]:
			continue
		var c5 := cost + 5
		if c5 > budget:
			continue
		var pdm: int = smask if p == start else (info[p] >> 16) & 15
		q = p + 1
		dq = dist[q]
		if dq > c5:
			inf = info[q]
			if inf == 0:
				f = ov[q]
				if f == 0:
					f = lut[wt[q]]
				if f & C_BLOCK:
					inf = -1
				else:
					dm = 0
					var r_: bool = (lut[wt[q + 1]] & C_BM) != 0
					var l_: bool = (lut[wt[q - 1]] & C_BM) != 0
					var d_: bool = (lut[wt[q + w]] & C_BM) != 0
					var u_: bool = (lut[wt[q - w]] & C_BM) != 0
					dm = (1 if r_ or d_ else 0) | (2 if r_ or u_ else 0) | (4 if l_ or d_ else 0) | (8 if l_ or u_ else 0)
					inf = (10 if f & C_SLOW else 5) | ((1 << 13) if f & C_OCC else 0) | (dm << 16)
				info[q] = inf
			if inf > 0:
				nc = cost + (inf & 0xfff)
				if nc <= budget and nc < dq:
					if dq == INF:
						found.append(q)
					dist[q] = nc
					from[q] = p
					if nc == b:
						cur.append(q)
						cur.append(nc)
					else:
						while nb <= nc:
							buckets.append(PackedInt32Array())
							nb += 1
						buckets[nc].append(q)
						buckets[nc].append(nc)
		q = p - 1
		dq = dist[q]
		if dq > c5:
			inf = info[q]
			if inf == 0:
				f = ov[q]
				if f == 0:
					f = lut[wt[q]]
				if f & C_BLOCK:
					inf = -1
				else:
					dm = 0
					var r_: bool = (lut[wt[q + 1]] & C_BM) != 0
					var l_: bool = (lut[wt[q - 1]] & C_BM) != 0
					var d_: bool = (lut[wt[q + w]] & C_BM) != 0
					var u_: bool = (lut[wt[q - w]] & C_BM) != 0
					dm = (1 if r_ or d_ else 0) | (2 if r_ or u_ else 0) | (4 if l_ or d_ else 0) | (8 if l_ or u_ else 0)
					inf = (10 if f & C_SLOW else 5) | ((1 << 13) if f & C_OCC else 0) | (dm << 16)
				info[q] = inf
			if inf > 0:
				nc = cost + (inf & 0xfff)
				if nc <= budget and nc < dq:
					if dq == INF:
						found.append(q)
					dist[q] = nc
					from[q] = p
					if nc == b:
						cur.append(q)
						cur.append(nc)
					else:
						while nb <= nc:
							buckets.append(PackedInt32Array())
							nb += 1
						buckets[nc].append(q)
						buckets[nc].append(nc)
		q = p + w
		dq = dist[q]
		if dq > c5:
			inf = info[q]
			if inf == 0:
				f = ov[q]
				if f == 0:
					f = lut[wt[q]]
				if f & C_BLOCK:
					inf = -1
				else:
					dm = 0
					var r_: bool = (lut[wt[q + 1]] & C_BM) != 0
					var l_: bool = (lut[wt[q - 1]] & C_BM) != 0
					var d_: bool = (lut[wt[q + w]] & C_BM) != 0
					var u_: bool = (lut[wt[q - w]] & C_BM) != 0
					dm = (1 if r_ or d_ else 0) | (2 if r_ or u_ else 0) | (4 if l_ or d_ else 0) | (8 if l_ or u_ else 0)
					inf = (10 if f & C_SLOW else 5) | ((1 << 13) if f & C_OCC else 0) | (dm << 16)
				info[q] = inf
			if inf > 0:
				nc = cost + (inf & 0xfff)
				if nc <= budget and nc < dq:
					if dq == INF:
						found.append(q)
					dist[q] = nc
					from[q] = p
					if nc == b:
						cur.append(q)
						cur.append(nc)
					else:
						while nb <= nc:
							buckets.append(PackedInt32Array())
							nb += 1
						buckets[nc].append(q)
						buckets[nc].append(nc)
		q = p - w
		dq = dist[q]
		if dq > c5:
			inf = info[q]
			if inf == 0:
				f = ov[q]
				if f == 0:
					f = lut[wt[q]]
				if f & C_BLOCK:
					inf = -1
				else:
					dm = 0
					var r_: bool = (lut[wt[q + 1]] & C_BM) != 0
					var l_: bool = (lut[wt[q - 1]] & C_BM) != 0
					var d_: bool = (lut[wt[q + w]] & C_BM) != 0
					var u_: bool = (lut[wt[q - w]] & C_BM) != 0
					dm = (1 if r_ or d_ else 0) | (2 if r_ or u_ else 0) | (4 if l_ or d_ else 0) | (8 if l_ or u_ else 0)
					inf = (10 if f & C_SLOW else 5) | ((1 << 13) if f & C_OCC else 0) | (dm << 16)
				info[q] = inf
			if inf > 0:
				nc = cost + (inf & 0xfff)
				if nc <= budget and nc < dq:
					if dq == INF:
						found.append(q)
					dist[q] = nc
					from[q] = p
					if nc == b:
						cur.append(q)
						cur.append(nc)
					else:
						while nb <= nc:
							buckets.append(PackedInt32Array())
							nb += 1
						buckets[nc].append(q)
						buckets[nc].append(nc)
		if not (pdm & 1):
			q = p + w + 1
			dq = dist[q]
			if dq > c5:
				inf = info[q]
				if inf == 0:
					f = ov[q]
					if f == 0:
						f = lut[wt[q]]
					if f & C_BLOCK:
						inf = -1
					else:
						dm = 0
						var r_: bool = (lut[wt[q + 1]] & C_BM) != 0
						var l_: bool = (lut[wt[q - 1]] & C_BM) != 0
						var d_: bool = (lut[wt[q + w]] & C_BM) != 0
						var u_: bool = (lut[wt[q - w]] & C_BM) != 0
						dm = (1 if r_ or d_ else 0) | (2 if r_ or u_ else 0) | (4 if l_ or d_ else 0) | (8 if l_ or u_ else 0)
						inf = (10 if f & C_SLOW else 5) | ((1 << 13) if f & C_OCC else 0) | (dm << 16)
					info[q] = inf
				if inf > 0:
					nc = cost + (inf & 0xfff)
					if nc <= budget and nc < dq:
						if dq == INF:
							found.append(q)
						dist[q] = nc
						from[q] = p
						if nc == b:
							cur.append(q)
							cur.append(nc)
						else:
							while nb <= nc:
								buckets.append(PackedInt32Array())
								nb += 1
							buckets[nc].append(q)
							buckets[nc].append(nc)
		if not (pdm & 2):
			q = p - w + 1
			dq = dist[q]
			if dq > c5:
				inf = info[q]
				if inf == 0:
					f = ov[q]
					if f == 0:
						f = lut[wt[q]]
					if f & C_BLOCK:
						inf = -1
					else:
						dm = 0
						var r_: bool = (lut[wt[q + 1]] & C_BM) != 0
						var l_: bool = (lut[wt[q - 1]] & C_BM) != 0
						var d_: bool = (lut[wt[q + w]] & C_BM) != 0
						var u_: bool = (lut[wt[q - w]] & C_BM) != 0
						dm = (1 if r_ or d_ else 0) | (2 if r_ or u_ else 0) | (4 if l_ or d_ else 0) | (8 if l_ or u_ else 0)
						inf = (10 if f & C_SLOW else 5) | ((1 << 13) if f & C_OCC else 0) | (dm << 16)
					info[q] = inf
				if inf > 0:
					nc = cost + (inf & 0xfff)
					if nc <= budget and nc < dq:
						if dq == INF:
							found.append(q)
						dist[q] = nc
						from[q] = p
						if nc == b:
							cur.append(q)
							cur.append(nc)
						else:
							while nb <= nc:
								buckets.append(PackedInt32Array())
								nb += 1
							buckets[nc].append(q)
							buckets[nc].append(nc)
		if not (pdm & 4):
			q = p + w - 1
			dq = dist[q]
			if dq > c5:
				inf = info[q]
				if inf == 0:
					f = ov[q]
					if f == 0:
						f = lut[wt[q]]
					if f & C_BLOCK:
						inf = -1
					else:
						dm = 0
						var r_: bool = (lut[wt[q + 1]] & C_BM) != 0
						var l_: bool = (lut[wt[q - 1]] & C_BM) != 0
						var d_: bool = (lut[wt[q + w]] & C_BM) != 0
						var u_: bool = (lut[wt[q - w]] & C_BM) != 0
						dm = (1 if r_ or d_ else 0) | (2 if r_ or u_ else 0) | (4 if l_ or d_ else 0) | (8 if l_ or u_ else 0)
						inf = (10 if f & C_SLOW else 5) | ((1 << 13) if f & C_OCC else 0) | (dm << 16)
					info[q] = inf
				if inf > 0:
					nc = cost + (inf & 0xfff)
					if nc <= budget and nc < dq:
						if dq == INF:
							found.append(q)
						dist[q] = nc
						from[q] = p
						if nc == b:
							cur.append(q)
							cur.append(nc)
						else:
							while nb <= nc:
								buckets.append(PackedInt32Array())
								nb += 1
							buckets[nc].append(q)
							buckets[nc].append(nc)
		if not (pdm & 8):
			q = p - w - 1
			dq = dist[q]
			if dq > c5:
				inf = info[q]
				if inf == 0:
					f = ov[q]
					if f == 0:
						f = lut[wt[q]]
					if f & C_BLOCK:
						inf = -1
					else:
						dm = 0
						var r_: bool = (lut[wt[q + 1]] & C_BM) != 0
						var l_: bool = (lut[wt[q - 1]] & C_BM) != 0
						var d_: bool = (lut[wt[q + w]] & C_BM) != 0
						var u_: bool = (lut[wt[q - w]] & C_BM) != 0
						dm = (1 if r_ or d_ else 0) | (2 if r_ or u_ else 0) | (4 if l_ or d_ else 0) | (8 if l_ or u_ else 0)
						inf = (10 if f & C_SLOW else 5) | ((1 << 13) if f & C_OCC else 0) | (dm << 16)
					info[q] = inf
				if inf > 0:
					nc = cost + (inf & 0xfff)
					if nc <= budget and nc < dq:
						if dq == INF:
							found.append(q)
						dist[q] = nc
						from[q] = p
						if nc == b:
							cur.append(q)
							cur.append(nc)
						else:
							while nb <= nc:
								buckets.append(PackedInt32Array())
								nb += 1
							buckets[nc].append(q)
							buckets[nc].append(nc)
	return found.size()
