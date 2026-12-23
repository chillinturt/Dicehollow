extends Node
## Lairs in Adventure mode (scripts/core/lairs.gd): where they stand, what every kind is built like (one way in
## for the walled ones, a boss, a hoard), loot graded by how well an open lair's guards can fight at range,
## fortress bowmen who duck behind the wall after shooting, catacomb traps and the mummy's tomb, how a lair is
## painted into chunks and spawns once, and in play: announced, cleared, rumours, the bounty board, the world map.
## Run: Godot --headless --path . res://tests/lair_test.tscn

var errors := 0
var examples := {}   # kind -> [stream, lair]
var many := {}       # kind -> [[stream, lair]...] (up to 4)

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func _ready() -> void:
	_placement()
	_reach_and_loot()
	_kinds()
	_fortress()
	_catacomb()
	_chunks()
	_duck()
	_in_play()
	Session.leave()
	print("lair_test: %d failure(s)" % errors)
	get_tree().quit(1 if errors > 0 else 0)

## An Adventure stream for world seed `seed` (its first map's record), with a party of four at level `lvl`.
func _stream(seed: int, terrain := "forest") -> Dictionary:
	var m := MapGenerator.generate({"terrain": terrain, "seed": seed, "w": 40, "h": 30, "adventure": true, "include_monsters": false,
		"party": [{"level": 3}, {"level": 3}, {"level": 3}, {"level": 3}]})
	var st: Dictionary = m.stream
	st.psize = 4
	return st

# ================================================================ where lairs stand

func _placement() -> void:
	print("== where lairs stand")
	var regions := 0
	var with_lair := 0
	var bad_home := 0
	var bad_town := 0
	var bad_danger := 0
	var bad_dry := 0
	var bad_wreck := 0
	var kinds := {}
	for seed in range(1, 9):
		var st := _stream(seed, ["forest", "mountain", "swamp", "arctic"][seed % 4])
		var home_r := Adventure._region_of(Adventure._chunk_of(Adventure._home(st)))
		for ry in range(-7, 8):
			for rx in range(-7, 8):
				var r := Vector2i(rx, ry)
				var mid := Vector2(r * Adventure.REGION * 20) + Vector2(40, 40)
				var l := Lairs.in_region(st, r)
				if Adventure.ring_danger(st, mid) >= Lairs.min_danger(st) + 1 and r != home_r and Adventure.region_town(st, r) == Adventure.NO_TOWN \
						and r != Adventure._region_of(Adventure.first_town(st)):
					regions += 1
					if not l.is_empty():
						with_lair += 1
				if l.is_empty():
					continue
				kinds[str(l.kind)] = int(kinds.get(str(l.kind), 0)) + 1
				if not examples.has(str(l.kind)):
					examples[str(l.kind)] = [st, l]
				if not many.has(str(l.kind)):
					many[str(l.kind)] = []
				if many[str(l.kind)].size() < 4:
					many[str(l.kind)].append([st, l])
				if r == home_r:
					bad_home += 1
				for dy in int(l.n):
					for dx in int(l.n):
						if Adventure.town_of(st, Vector2i(l.ck) + Vector2i(dx, dy)) != Adventure.NO_TOWN:
							bad_town += 1
				if int(l.danger) < maxi(Lairs.min_danger(st), Lairs.min_of(st, str(l.kind))):
					bad_danger += 1
				var rr: Rect2i = l.rect
				var dry := Adventure.dry_rects(st, Adventure._chunk_of(Vector2(rr.get_center())))
				var wk := Adventure.water_kind(st, rr.get_center().x, rr.get_center().y, dry)
				if str(l.kind) == "wreck":
					if not wk in Adventure.WET and wk != Adventure.W_ISLE and wk != Adventure.W_SAND:
						bad_wreck += 1
				else:
					for p in [rr.position + Vector2i(3, 3), rr.get_center(), rr.end - Vector2i(4, 4)]:
						if Adventure.water_kind(st, p.x, p.y, Adventure.dry_rects(st, Adventure._chunk_of(Vector2(p)))) != Adventure.W_LAND:
							bad_dry += 1
	var frac := float(with_lair) / maxf(1.0, regions)
	print("     %d of %d eligible regions hold a lair (%.2f); kinds: %s" % [with_lair, regions, frac, str(kinds)])
	# (Pace 2, new adventures: more regions hold one, Lairs.PACE_CHANCE.)
	check(frac > 0.3 and frac < 0.62, "about one region in two holds a lair (%.2f)" % frac)
	check(bad_home == 0, "never in the region the party set out from")
	check(bad_town == 0, "never over a town (%d)" % bad_town)
	check(bad_danger == 0, "never below the lowest lair danger, nor below a kind's own (%d)" % bad_danger)
	check(bad_dry == 0, "land lairs stand on dry ground: no sea, lake or river inside (%d)" % bad_dry)
	check(bad_wreck == 0, "wrecks lie out at sea (%d)" % bad_wreck)
	check(kinds.size() >= 8, "many kinds turn up across worlds (%d)" % kinds.size())
	# The same world, the same lairs.
	var st1 := _stream(3)
	var st2 := _stream(3)
	var same := true
	for ry in range(-5, 6):
		for rx in range(-5, 6):
			Lairs._cache.clear()
			var a := Lairs.in_region(st1, Vector2i(rx, ry))
			Lairs._cache.clear()
			var b := Lairs.in_region(st2, Vector2i(rx, ry))
			if str(a.get("key", "")) != str(b.get("key", "")) or str(a.get("kind", "")) != str(b.get("kind", "")) or str(a.get("name", "")) != str(b.get("name", "")):
				same = false
	check(same, "the same world seed always gives the same lairs")
	# Make sure every kind has an example, searching more worlds if needed.
	var seed2 := 20
	while examples.size() < Lairs.KINDS.size() and seed2 < 140:
		var st := _stream(seed2, ["forest", "mountain", "swamp", "arctic", "graveyard", "cave"][seed2 % 6])
		for ry in range(-9, 10):
			for rx in range(-9, 10):
				var l := Lairs.in_region(st, Vector2i(rx, ry))
				if not l.is_empty() and not examples.has(str(l.kind)):
					examples[str(l.kind)] = [st, l]
					many[str(l.kind)] = [[st, l]]
		seed2 += 1
	check(examples.size() == Lairs.KINDS.size(), "found an example of every kind (%s missing)" % str(Lairs.KINDS.keys().filter(func(k): return not examples.has(k))))

# ================================================================ reach and loot

func _reach_and_loot() -> void:
	print("== who can fight back at range, and what that's worth")
	for e in [["orc", true, "javelins and Aggressive"], ["gnoll", true, "a longbow"], ["ogre", true, "javelins to 120 ft"], ["harpy", true, "flies"],
			["troll", false, "claws and teeth only"], ["zombie", false, "slow and melee"], ["skeleton", true, "a shortbow"], ["mummy", true, "Dreadful Glare (60 ft)"],
			["giant_octopus", false, "on land"], ["myconid_adult", false, "spores at arm's length"], ["orc_war_chief", true, "Aggressive"]]:
		var m := Data.monster(str(e[0]))
		check(not m.is_empty() and Lairs.reaches(m) == bool(e[1]), "%s %s (%s)" % [str(e[0]), "reaches" if e[1] else "can't reach", str(e[2])])
	check(Lairs.reaches(Data.monster("giant_octopus"), true), "in a water lair a fast swimmer (giant octopus) reaches")
	check(is_equal_approx(Lairs.reach_share(["orc", "orc", "worg"]), 1.0), "an orc band all reaches (share 1)")
	check(Lairs.reach_share(["troll", "ogre_zombie"]) == 0.0, "trolls and ogre zombies don't (share 0)")
	check(Lairs.reaches(Data.monster("ettin")), "an ettin does (speed 40 closes the gap)")
	var mixed := Lairs.reach_share(["hill_giant", "troll"])
	check(mixed > 0.3 and mixed < 0.7, "a hill giant and a troll: about half (%.2f)" % mixed)
	for m in ["ettercap", "drider", "myconid_adult", "myconid_sovereign", "deep_gnome", "hook_horror", "drow_elite_warrior", "orog", "orc_war_chief", "gnoll_pack_lord"]:
		check(not Data.monster(m).is_empty(), "new lair monster %s is in the bestiary" % m)
	var rng := RandomNumberGenerator.new()
	var items := func(loot: Dictionary) -> int:
		return loot.get("gear", []).filter(func(e): return Inventory.is_magic(Data.items.get(str(e.id), {})) and not str(e.id).begins_with("potion_")).size()
	var lo := 0.0
	var hi := 0.0
	var grand := 0.0
	var lo_items := 0
	var hi_items := 0
	var grand_items := 0
	for i in 40:
		rng.seed = 1000 + i
		var a := Lairs.hoard(rng, 6, 0.1, false)
		rng.seed = 1000 + i
		var b := Lairs.hoard(rng, 6, 1.0, false)
		rng.seed = 1000 + i
		var c := Lairs.hoard(rng, 6, 1.0, true)
		lo += int(a.gp)
		hi += int(b.gp)
		grand += int(c.gp)
		lo_items += items.call(a)
		hi_items += items.call(b)
		grand_items += items.call(c)
	print("     average gp: unreachable guards %d, guards who reach %d, grand %d; magic items %d / %d / %d (40 hoards)" % [lo / 40, hi / 40, grand / 40, lo_items, hi_items, grand_items])
	check(lo_items == 0, "an open lair whose guards can't reach the party holds no magic items")
	check(hi > lo * 2.5, "guards who can fight back guard far more gold")
	# Armory chat 17: a DMG treasure hoard (CR 5-10 for danger 6: under two magic items on average, at least one here).
	check(hi_items >= 40, "...and magic items (at least one a hoard: %d)" % hi_items)
	check(grand > hi * 1.3 and grand_items > hi_items, "a grand lair's hoard (the CR 11-16 table) is richest of all (%d items)" % grand_items)
	rng.seed = 77
	var top := Lairs.hoard(rng, 7, 1.0, true)
	check(top.gear.any(func(e): return Inventory.is_magic(Data.items.get(str(e.id), {})) and e.has("table")), "a grand hoard at danger 7 holds magic from the DMG tables")

# ================================================================ every kind

func _kinds() -> void:
	print("== every kind of lair")
	for ex in _all_examples():
		var kind: String = str(ex[1].kind)
		var st: Dictionary = ex[0]
		var l: Dictionary = ex[1]
		var p := Lairs.plan(st, l)
		var N: int = p.n
		check(p.cells.size() == N * N and N == int(l.n) * 20, "%s: plan is %d × %d squares" % [kind, N, N])
		var bosses: Array = p.foes.filter(func(f): return f.get("boss", false))
		check(bosses.size() == 1, "%s: one boss (%s)" % [kind, str(bosses.map(func(f): return str(f.get("name", f.mid))))])
		check(p.foes.size() >= 2, "%s: a garrison of %d (%s)" % [kind, p.foes.size(), _count(p.foes)])
		var hoards: Array = p.chests.filter(func(c): return c.loot.get("gear", []).size() > 0 or int(c.loot.get("gp", 0)) > 0)
		check(not hoards.is_empty(), "%s: a hoard (%d chests)" % [kind, p.chests.size()])
		# Everyone and everything inside can be reached on foot (or swimming) from outside, through doors.
		var from := _outside(p)
		var reach := _bfs(p, from)
		var unreach := 0
		var what: Array = []
		for f in p.foes:
			var m := Data.monster(str(f.mid))
			if not reach.has(f.pos) and not (int(m.get("fly", 0)) > 0):
				unreach += 1
				what.append("%s at %s" % [str(f.mid), str(f.pos)])
		for c in p.chests:
			var ok := false
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(0, 0)]:
				if reach.has(c.pos + d):
					ok = true
			if not ok:
				unreach += 1
				what.append("chest at %s" % str(c.pos))
		check(unreach == 0, "%s: every monster and chest can be reached from outside (%d can't%s)" % [kind, unreach, (": " + ", ".join(what)) if not what.is_empty() else ""])
		if unreach > 0:
			_dump(p, reach)
		var spots := {}
		var overlap := 0
		for f in p.foes:
			var sz: int = CombatantFactory.SIZE_CELLS.get(str(Data.monster(str(f.mid)).get("size", "medium")), 1)
			for dx in sz:
				for dy in sz:
					var q: Vector2i = f.pos + Vector2i(dx, dy)
					if spots.has(q):
						overlap += 1
					spots[q] = true
					var v: int = p.cells[q.y * N + q.x]
					if not v in [EngineBase.FLOOR, EngineBase.DIFFICULT, EngineBase.WATER]:
						overlap += 1
		check(overlap == 0, "%s: monsters stand on open ground and not on each other" % kind)
		if not bool(Lairs.KINDS[kind].open):
			# Walled: the open ground inside meets the outside only at the way in.
			var gate: Vector2i = Lairs._gate(str(l.side), N)[0]
			var leaks := 0
			for i in N:
				for q in [Vector2i(i, 1), Vector2i(i, N - 2), Vector2i(1, i), Vector2i(N - 2, i)]:
					var v: int = p.cells[q.y * N + q.x]
					if v != Lairs.KEEP and v in [EngineBase.FLOOR, EngineBase.DIFFICULT] and Vector2(q - gate).length() > 4.0 and kind != "fortress":
						leaks += 1
			check(leaks == 0, "%s: walled, with one way in (%d other openings)" % [kind, leaks])
		print("     %s \"%s\" at danger %d: %s; hoard %d gp + %d items; grade %.2f" % [kind, str(l.name), int(l.danger), _count(p.foes),
			int(hoards[0].loot.get("gp", 0)) if not hoards.is_empty() else 0, hoards[0].loot.get("gear", []).size() if not hoards.is_empty() else 0, float(p.grade)])
		if bool(Lairs.KINDS[kind].open):
			check(float(p.grade) >= 0.0 and float(p.grade) <= 1.0, "%s: open ground, hoard graded by reach (%.2f)" % [kind, float(p.grade)])

func _dump(p: Dictionary, reach: Dictionary) -> void:
	var N: int = p.n
	var marks := {}
	for f in p.foes:
		marks[f.pos] = "M"
	for c in p.chests:
		marks[c.pos] = "$"
	for q in p.doors:
		marks[q] = "D"
	for y in N:
		var row := ""
		for x in N:
			var q := Vector2i(x, y)
			var v: int = p.cells[y * N + x]
			row += str(marks[q]) if marks.has(q) else (" " if v == Lairs.KEEP else ("#" if v == EngineBase.WALL else ("o" if reach.has(q) else "x")))
		print("     ", row)

func _all_examples() -> Array:
	var out: Array = []
	for kind in Lairs.KINDS:
		for ex in many.get(kind, []):
			out.append(ex)
	return out

func _count(foes: Array) -> String:
	var c := {}
	for f in foes:
		c[str(f.mid)] = int(c.get(str(f.mid), 0)) + 1
	return ", ".join(c.keys().map(func(k): return "%d %s" % [c[k], k]))

## An open cell on the plan's edge (KEEP counts as the outside).
func _outside(p: Dictionary) -> Array:
	var N: int = p.n
	var out: Array = []
	for i in N:
		for q in [Vector2i(i, 0), Vector2i(i, N - 1), Vector2i(0, i), Vector2i(N - 1, i)]:
			var v: int = p.cells[q.y * N + q.x]
			if v == Lairs.KEEP or v in [EngineBase.FLOOR, EngineBase.DIFFICULT, EngineBase.WATER]:
				out.append(q)
	return out

func _bfs(p: Dictionary, from: Array) -> Dictionary:
	var N: int = p.n
	var out := {}
	var q: Array = []
	for f in from:
		out[f] = true
		q.append(f)
	var i := 0
	while i < q.size():
		var c: Vector2i = q[i]
		i += 1
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + d
			if n.x < 0 or n.y < 0 or n.x >= N or n.y >= N or out.has(n):
				continue
			var v: int = p.cells[n.y * N + n.x]
			if v == Lairs.KEEP or v in [EngineBase.FLOOR, EngineBase.DIFFICULT, EngineBase.WATER] or p.doors.has(n):
				out[n] = true
				q.append(n)
	return out

# ================================================================ the fortress

func _fortress() -> void:
	print("== the walled fortress")
	if not examples.has("fortress"):
		check(false, "a fortress example")
		return
	var st: Dictionary = examples.fortress[0]
	var l: Dictionary = examples.fortress[1]
	var p := Lairs.plan(st, l)
	var N: int = p.n
	var slits: Array = p.props.filter(func(pr): return str(pr.k) == "slit")
	check(slits.size() >= 16, "arrow slits all round the curtain wall and the keep (%d)" % slits.size())
	check(slits.all(func(pr): return p.cells[int(pr.y) * N + int(pr.x)] == EngineBase.PIT), "a slit can be seen through but not walked through (a pit square)")
	var wall: Array = p.foes.filter(func(f): return str(f.group).ends_with(":walls"))
	check(wall.size() >= 3, "bowmen man the walls (%d: %s)" % [wall.size(), _count(wall)])
	check(wall.all(func(f): return f.get("ducks", false) and Lairs.shooter(Data.monster(str(f.mid)))), "every one a shooter who ducks after shooting")
	# Each bowman's post looks out through a slit.
	var looks := 0
	for f in wall:
		for pr in slits:
			var s := Vector2i(int(pr.x), int(pr.y))
			if (s - f.pos).length_squared() == 1:
				looks += 1
				break
	check(looks == wall.size(), "each stands right behind a slit (%d of %d)" % [looks, wall.size()])
	check(p.foes.any(func(f): return str(f.group).ends_with(":gate")), "guards hold the gate")
	check(p.objects.any(func(o): return str(o.k) == "door" and o.get("locked", false)), "a locked postern on the far side")
	check(p.objects.any(func(o): return str(o.k) == "iron_door" and o.get("locked", false)), "the treasury behind a locked iron door")
	var boss: Array = p.foes.filter(func(f): return f.get("boss", false))
	check(not boss.is_empty() and str(boss[0].group).ends_with(":keep"), "the commander waits in the keep (%s)" % (str(boss[0].get("name", "")) if not boss.is_empty() else "none"))
	# The gate is the only way in for anyone on foot (the postern is locked: count it shut).
	var inner := Rect2i(8, 8, N - 16, N - 16)
	var from: Array = []
	for i in N:
		from.append(Vector2i(i, 1))
		from.append(Vector2i(i, N - 2))
		from.append(Vector2i(1, i))
		from.append(Vector2i(N - 2, i))
	var doors_save: Dictionary = p.doors
	p.doors = {}
	var reach := _bfs(p, from)
	p.doors = doors_save
	var gate: Vector2i = p.get("gate", Vector2i(-1, -1))
	check(reach.has(gate + Lairs._gate(str(l.side), N)[1] * 3), "through the gate on foot")
	var keep_c := Vector2i(N / 2, N / 2)
	check(not reach.has(keep_c), "but not into the keep with its doors shut")

# ================================================================ the catacomb

func _catacomb() -> void:
	print("== the deep catacomb")
	if not examples.has("catacomb"):
		check(false, "a catacomb example")
		return
	var st: Dictionary = examples.catacomb[0]
	var l: Dictionary = examples.catacomb[1]
	var p := Lairs.plan(st, l)
	var N: int = p.n
	var traps: Array = p.objects.filter(func(o): return str(o.k) == "trap")
	check(traps.size() >= 5, "traps all through the halls (%d)" % traps.size())
	check(traps.all(func(o): return Lairs.KINDS.size() > 0 and MapObjects.TRAPS.has(str(o.trap))), "each a real trap preset (%s)" % str(traps.map(func(o): return str(o.trap))))
	# Halls one square wide: a corridor cell (not in a room) has walls on both sides along most of its length.
	var narrow := 0
	var halls := 0
	for y in range(3, N - 3):
		for x in range(3, N - 3):
			var q := Vector2i(x, y)
			if p.cells[y * N + x] != EngineBase.FLOOR:
				continue
			var open_n := 0
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
				var v: int = p.cells[(q + d).y * N + (q + d).x]
				if v in [EngineBase.FLOOR, EngineBase.DIFFICULT]:
					open_n += 1
			if open_n <= 3:
				narrow += 1
			halls += 1
	check(narrow >= 60, "long one-square halls (%d narrow squares)" % narrow)
	var boss: Array = p.foes.filter(func(f): return f.get("boss", false))
	check(not boss.is_empty() and str(boss[0].mid) == "mummy" and str(boss[0].get("name", "")).ends_with("the Undying"), "a mummy waits in the tomb (%s)" % (str(boss[0].get("name", "")) if not boss.is_empty() else "none"))
	if not boss.is_empty():
		# The tomb is small: open squares within 3 of the mummy that it can reach without a door.
		var room := 0
		for dy in range(-4, 5):
			for dx in range(-4, 5):
				var q: Vector2i = boss[0].pos + Vector2i(dx, dy)
				if q.x >= 0 and q.y >= 0 and q.x < N and q.y < N and p.cells[q.y * N + q.x] in [EngineBase.FLOOR, EngineBase.DIFFICULT]:
					room += 1
		check(room <= 40, "in a cramped tomb (%d open squares round it)" % room)
		var hoard: Array = p.chests.filter(func(c): return Vector2(c.pos - boss[0].pos).length() <= 4.5)
		check(not hoard.is_empty() and hoard[0].get("locked", false), "the hoard is in the tomb with it, locked")
		if not hoard.is_empty():
			var mag: Array = hoard[0].loot.get("gear", []).filter(func(e): return Inventory.is_magic(Data.items.get(str(e.id), {})))
			check(mag.size() >= 2, "and it's a grand hoard (%d magic items, healing potions among them)" % mag.size())
	check(p.objects.any(func(o): return str(o.k) == "secret_door"), "a secret door to a side vault")

# ================================================================ chunks

func _chunks() -> void:
	print("== painted into chunks, spawned once")
	if not examples.has("dungeon"):
		check(false, "a dungeon example")
		return
	var st: Dictionary = examples.dungeon[0].duplicate(true)
	var l: Dictionary = examples.dungeon[1]
	var p := Lairs.plan(st, l)
	var N: int = p.n
	var mism := 0
	var objs := 0
	var traps := 0
	for dy in int(l.n):
		for dx in int(l.n):
			var ck: Vector2i = Vector2i(l.ck) + Vector2i(dx, dy)
			var ch := MapStream.chunk(st, ck.x, ck.y)
			for y in 20:
				for x in 20:
					var v: int = p.cells[(dy * 20 + y) * N + dx * 20 + x]
					if v != Lairs.KEEP and ch.cells[y * 20 + x] != v:
						mism += 1
			for o in ch.objects:
				if str(o.k) in ["door", "secret_door", "iron_door"]:
					objs += 1
				if str(o.k) == "trap":
					traps += 1
	check(mism == 0, "the chunks are the lair's plan, square for square (%d differ)" % mism)
	check(objs == p.objects.filter(func(o): return str(o.k).ends_with("door")).size(), "its doors are in the chunks (%d)" % objs)
	check(traps == p.objects.filter(func(o): return str(o.k) == "trap").size(), "and its traps (%d)" % traps)
	var total := 0
	var bosses := 0
	for dy in int(l.n):
		for dx in int(l.n):
			var ck: Vector2i = Vector2i(l.ck) + Vector2i(dx, dy)
			var grp := MapStream.chunk_group(st, ck, MapStream.chunk(st, ck.x, ck.y))
			total += grp.foes.size()
			bosses += grp.foes.filter(func(f): return f.get("boss", false) and str(f.get("lair", "")) == str(l.key)).size()
	check(total == p.foes.size(), "all of the garrison spawns, chunk by chunk (%d of %d)" % [total, p.foes.size()])
	check(bosses == 1, "the boss once, marked with its lair")
	var again := 0
	for dy in int(l.n):
		for dx in int(l.n):
			var ck: Vector2i = Vector2i(l.ck) + Vector2i(dx, dy)
			again += MapStream.chunk_group(st, ck, MapStream.chunk(st, ck.x, ck.y)).foes.size()
	check(again == 0, "and never again (%d)" % again)
	var saved := MapStream.clean(st)
	check(saved.get("lairs", {}).has(str(l.key)) and saved.lairs[str(l.key)].chunks.size() == int(l.n) * int(l.n), "a saved map remembers it")

# ================================================================ ducking behind the wall

func _duck() -> void:
	print("== a bowman shoots through a slit, then ducks out of sight")
	Session.start_offline("DM", 20, 12)
	Session.add_character(CharacterStore.premades()[0], 1)
	var m := MapGenerator.generate({"terrain": "forest", "seed": 5, "w": 30, "h": 20, "include_monsters": false, "obstacles": 0.0, "cover": 0.0,
		"difficult": 0.0, "water": 0.0, "pits": 0.0, "interactables": 0.0, "light": "bright"})
	Session.request({"type": "dm_load_map", "map": m})
	var eng: CombatEngine = Session.engine
	# A wall along x = 15, two thick, with a slit at y = 10.
	for y in 20:
		for x in [15, 16]:
			eng.set_cell(Vector2i(x, y), EngineBase.WALL)
	eng.set_cell(Vector2i(15, 10), EngineBase.PIT)
	eng.set_cell(Vector2i(16, 10), EngineBase.FLOOR)
	for o in MapObjects.list(Session.state).duplicate():
		MapObjects.list(Session.state).erase(o)
	var hero: Dictionary = eng.all_combatants().filter(func(c): return c.kind == "pc")[0]
	Session.request({"type": "move", "cid": hero.id, "to": Vector2i(5, 10), "free": true})
	var sid := Session.add_monster("scout", Vector2i(16, 10))
	var sc: Dictionary = eng.C(sid)
	sc.ducks = true
	check(eng.los(sc, hero) and eng.los(hero, sc), "at the slit, the scout and the hero see each other")
	check(eng.blocks_move(Vector2i(15, 10)) and not eng.blocks_sight(Vector2i(15, 10)), "but nobody walks through the slit")
	var hp0 := int(hero.hp)
	var shots := 0
	var hidden := 0
	for t in 6:
		eng.start_combat([], [])
		state_order_first(sid)
		sc.turn = eng.new_turn(sc)
		var before: int = Session.state.log.size()
		CombatAI.new(eng).run_turn(sc)
		var lines: Array = Session.state.log.slice(before)
		if t == 0:
			print("     first turn: ", " | ".join(lines.map(func(x): return str(x).substr(0, 90))))
		if lines.any(func(x): return "Scout" in str(x) and "→" in str(x)):
			shots += 1
		if not eng.los(hero, sc):
			hidden += 1
		eng.end_combat()
		# Back to the post for the next try.
		eng.move(sc, Vector2i(16, 10), true, true)
	print("     the scout shot on %d turns and ended %d of 6 turns out of sight (hero hp %d -> %d)" % [shots, hidden, hp0, int(hero.hp)])
	check(shots >= 5, "it shoots through the slit each turn")
	check(hidden == 6, "and ends every turn behind the wall, out of the hero's sight")

func state_order_first(cid: String) -> void:
	var order: Array = Session.state.order
	order.erase(cid)
	order.push_front(cid)
	Session.state.turn = 0

# ================================================================ in play

func _in_play() -> void:
	print("== in play: come upon, cleared, rumours, the board, the world map")
	Session.start_offline("DM", 20, 12)
	for i in 2:
		Session.add_character(CharacterStore.premades()[i], 1)
	var m := MapGenerator.generate({"terrain": "forest", "seed": 3, "w": 60, "h": 40, "adventure": true, "adventure_start": "classic", "include_monsters": false,
		"obstacles": 0.0, "cover": 0.0, "difficult": 0.0, "water": 0.0, "pits": 0.0, "interactables": 0.0, "light": "bright", "endless_max": 140})
	Session.request({"type": "dm_load_map", "map": m})
	var st: Dictionary = Session.state.stream
	# The nearest walled lair.
	var home := Adventure._home(st)
	var best := {}
	var bd := INF
	for l in Lairs.near(st, home, 4):
		var d := Vector2(Rect2i(l.rect).get_center()).distance_to(home)
		if not bool(Lairs.KINDS[str(l.kind)].open) and d < bd:
			bd = d
			best = l
	check(not best.is_empty(), "a walled lair within a few regions of home")
	if best.is_empty():
		return
	print("     heading for %s (%s, danger %d), %d squares away" % [str(best.name), str(best.kind), int(best.danger), int(bd)])
	# Rumours in the first town, and a board notice.
	var t0 := Adventure.first_town(st)
	var rum := Lairs.rumour(st, t0)
	check(rum != "" and " ft " in rum, "the first town's innkeeper has heard of a lair (%s...)" % rum.substr(0, 80))
	var board := Quests.town_npc(st, t0, "board")
	board.k = "board"
	var got := {}
	for i in 12:
		var q := Quests.generate(Session.state, board)
		if str(q.get("kind", "")) == "lair":
			got = q
			break
		Session.state.quest_seq = int(Session.state.get("quest_seq", 0)) + 1
	check(not got.is_empty(), "the bounty board posts a lair notice (%s)" % str(got.get("title", "")))
	if not got.is_empty():
		check(int(got.reward.gp) > 0 and int(got.reward.xp) > 0, "it pays gold and bonus XP (%d gp, %d XP)" % [int(got.reward.gp), int(got.reward.xp)])
		got.status = "active"
		Quests.list(Session.state).append(got)
	# Walk the party there (DM moves, a stride at a time).
	var eng: CombatEngine = Session.engine
	var pcs: Array = eng.all_combatants().filter(func(c): return c.kind == "pc")
	var target: Vector2i = Rect2i(best.rect).get_center()
	var gate: Array = Lairs._gate(str(best.side), Rect2i(best.rect).size.x)
	var door_w: Vector2i = Rect2i(best.rect).position + gate[0] - gate[1] * 4
	for step in 60:
		for c in eng.all_combatants().duplicate():
			if c.kind == "monster" and not c.has("lair_boss") and str(c.get("group", "")).find(str(best.key)) < 0:
				Session._remove_creature(c)
		if Session.state.in_combat:
			eng.end_combat()
		var here: Vector2i = pcs[0].pos + Vector2i(int(st.ox), int(st.oy))
		var d: Vector2i = door_w - here
		if maxi(absi(d.x), absi(d.y)) <= 2:
			break
		var stride := Vector2i(clampi(d.x, -12, 12), clampi(d.y, -12, 12))
		for c in pcs:
			var to := _open_near(Session.state, c.pos + stride)
			Session.request({"type": "move", "cid": c.id, "to": to, "free": true})
	var rec: Dictionary = st.get("lairs", {}).get(str(best.key), {})
	check(bool(rec.get("seen", false)), "coming near, the party comes upon it (announced)")
	check(Session.state.log.any(func(x): return "You come upon" in str(x) and str(best.name) in str(x)), "with a line in the log")
	# Walk in a little so the whole lair is on the map.
	for i in 4:
		for c in pcs:
			if Session.state.in_combat:
				eng.end_combat()
			var to2 := _open_near(Session.state, c.pos + gate[1] * 2)
			Session.request({"type": "move", "cid": c.id, "to": to2, "free": true})
	var boss: Array = eng.all_combatants().filter(func(c): return str(c.get("lair_boss", "")) == str(best.key))
	check(boss.size() == 1, "its boss is on the map (%s)" % (str(boss[0].name) if not boss.is_empty() else "not yet"))
	# The walls held: no tunnels were dug through the lair's rock.
	var p := Lairs.plan(st, best)
	var N: int = p.n
	var o := Vector2i(int(st.ox), int(st.oy))
	var dug := 0
	var seen_cells := 0
	for y in N:
		for x in N:
			if p.cells[y * N + x] != EngineBase.WALL or p.doors.has(Vector2i(x, y)):
				continue
			var lc: Vector2i = Rect2i(best.rect).position + Vector2i(x, y) - o
			if eng.in_bounds(lc):
				seen_cells += 1
				if eng.cell(lc) != EngineBase.WALL:
					dug += 1
	check(seen_cells > 100 and dug <= 2, "the lair's walls stand as built: nothing dug through them (%d of %d)" % [dug, seen_cells])
	if not boss.is_empty():
		eng.apply_damage(boss[0], [{"amount": 9999, "type": "force"}], {}, {})
		Session._broadcast([])
		check(Lairs.cleared(st, str(best.key)), "its boss falls: the lair is cleared")
		check(Session.state.log.any(func(x): return "is cleared" in str(x)), "and the log says so")
		if not got.is_empty() and str(got.target.lair) == str(best.key):
			check(Quests.status_of(got) == "ready", "the bounty is ready to hand in")
		check(not Lairs.rumour(st, t0).contains(str(best.name)) or Lairs.open_near(st, Quests._town_center(t0), 4).size() > 2, "rumours move on to lairs not yet cleared")
	var view := Session.world_map_view()
	check(view.get("lairs", []).any(func(e): return str(e.name) == str(best.name)), "the world map marks it")
	check(view.lairs.any(func(e): return str(e.name) == str(best.name) and e.cleared), "...as cleared")

func _open_near(s: Dictionary, p: Vector2i) -> Vector2i:
	p = Vector2i(clampi(p.x, 0, int(s.w) - 1), clampi(p.y, 0, int(s.h) - 1))
	for r in 12:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var q := p + Vector2i(dx, dy)
				if q.x >= 0 and q.y >= 0 and q.x < int(s.w) and q.y < int(s.h) and Session.engine.cell(q) == EngineBase.FLOOR and Session.engine.creature_at(q).is_empty():
					return q
	return p
