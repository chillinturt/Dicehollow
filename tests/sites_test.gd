extends Node
## Minor sites and encounters that fit the place (scripts/core/sites.gd; world generation 7): how often sites
## stand and where they never do, what each kind is built like and who keeps it, its treasure (the DMG's
## individual treasure, graded for open sites), wandering groups shaped by the place, road wardens and town
## priests, and in play: coming upon a site, the watchtower's view, standing stones, a shrine's calling (seek the
## priest, or a revelation, then a chain of tasks), a bandit toll (pay, talk, fight), campsite rests, a pedlar's
## cart, a hermit's trouble, rumours and the world map.
## Run: Godot --headless --path . res://tests/sites_test.tscn [-- <seed>]

var errors := 0
var examples := {}   # kind -> [stream, site]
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
	_placement()
	_by_the_road()
	_layouts()
	_loot()
	_encounters()
	_people()
	_in_play()
	Session.leave()
	print("sites_test: %d failure(s)" % errors)
	get_tree().quit(1 if errors > 0 else 0)

## An Adventure stream for world seed `seed` (its first map's record), with a party of four.
func _stream(seed: int, terrain := "forest") -> Dictionary:
	var m := MapGenerator.generate({"terrain": terrain, "seed": seed, "w": 40, "h": 30, "adventure": true, "include_monsters": false,
		"party": [{"level": 3}, {"level": 3}, {"level": 3}, {"level": 3}]})
	var st: Dictionary = m.stream
	st.psize = 4
	return st

# ================================================================ where sites stand

func _placement() -> void:
	print("== where sites stand")
	var wild := 0
	var with_site := 0
	var kinds := {}
	var bad := {"town": 0, "lair": 0, "first": 0, "home": 0, "start": 0, "way": 0, "road": 0, "coast": 0, "toll": 0, "shrine": 0, "wet": 0}
	var R := 22
	for i in 5:
		var seed := seed0 + i
		var st := _stream(seed, ["forest", "mountain", "swamp", "arctic", "forest"][i % 5])
		if i == 0:
			check(Adventure.gen(st) >= Sites.SITE_GEN and Sites.on(st), "seed %d: a new adventure is world generation %d or later, with sites" % [seed, Sites.SITE_GEN])
		var home_r := Adventure._region_of(Adventure._chunk_of(Adventure._home(st)))
		for cy in range(-R, R + 1):
			for cx in range(-R, R + 1):
				var ck := Vector2i(cx, cy)
				var site := Sites.at_chunk(st, ck)
				if Sites.wild(st, ck):
					wild += 1
					if not site.is_empty():
						with_site += 1
				if site.is_empty():
					continue
				var k := str(site.kind)
				kinds[k] = int(kinds.get(k, 0)) + 1
				if not examples.has(k):
					examples[k] = [st, site]
				for dy in range(-1, 2):
					for dx in range(-1, 2):
						if Adventure.town_of(st, ck + Vector2i(dx, dy)) != Adventure.NO_TOWN:
							bad.town += 1
				if not Lairs.at_chunk(st, ck).is_empty():
					bad.lair += 1
				if Adventure._over_first(st, ck):
					bad.first += 1
				if Adventure._region_of(ck) == home_r:
					bad.home += 1
				if Adventure.site_of(st, ck) != "":
					bad.start += 1
				if not Adventure.road_way(st, ck).is_empty():
					bad.way += 1
				if k in ["caravan", "toll"] and Sites.road_point(st, ck).is_empty():
					bad.road += 1
				if (k == "beach_wreck") != (Adventure.chunk_terrain(st, ck) == "coast"):
					bad.coast += 1
				if k == "toll" and int(site.danger) < 2:
					bad.toll += 1
				if k == "shrine" and not bool(site.road) and not bool(site.get("landmark", false)) and not str(site.land) in ["forest", "mountain", "arctic"]:
					bad.shrine += 1
				if k != "beach_wreck":
					var c := Rect2i(site.rect).get_center()
					if Adventure.wet_at(st, c):
						bad.wet += 1
	var rate := float(with_site) / maxf(1.0, float(wild))
	print("     %d sites in %d wild chunks: 1 in %.1f; kinds %s" % [with_site, wild, 1.0 / maxf(rate, 0.0001), str(kinds)])
	check(rate > 1.0 / 7.5 and rate < 1.0 / 4.8, "about one wild chunk in six holds a site (1 in %.1f)" % (1.0 / maxf(rate, 0.0001)))
	check(bad.town == 0, "never in a town or a chunk beside one")
	check(bad.lair == 0, "never on a lair")
	check(bad.first == 0 and bad.home == 0, "never on the first map or in the region the party set out in")
	check(bad.start == 0 and bad.way == 0, "never on a start's set piece or a roadside waystation")
	check(bad.road == 0, "wrecked caravans and bandit tolls only where a road runs through the chunk")
	check(bad.coast == 0, "shipwrecks on the coast, and only shipwrecks there")
	check(bad.toll == 0, "no bandit toll below danger 2")
	check(bad.shrine == 0, "shrines off the road stand in woods, mountains and the cold (but a landmark's own)")
	check(bad.wet == 0, "land sites stand on dry ground")
	for k in Sites.KINDS:
		if k in ["unicorn", "hag_market"]:
			continue    # the Feywild's own (feywild_test)
		check(kinds.has(k), "kind \"%s\" turns up (%d)" % [k, int(kinds.get(k, 0))])
	check(not kinds.has("unicorn") and not kinds.has("hag_market"), "no unicorn glades or hag markets in the world (they are the Feywild's)")
	# The same every time, and none in an older world.
	var st2 := _stream(seed0)
	var st3 := _stream(seed0)
	var same := true
	var old := 0
	var st_old := _stream(seed0)
	st_old.gen = 6
	for cy in range(-10, 11):
		for cx in range(-10, 11):
			var a := Sites.at_chunk(st2, Vector2i(cx, cy))
			var b := Sites.at_chunk(st3, Vector2i(cx, cy))
			if str(a.get("kind", "")) != str(b.get("kind", "")) or str(a.get("name", "")) != str(b.get("name", "")):
				same = false
			if not Sites.at_chunk(st_old, Vector2i(cx, cy)).is_empty():
				old += 1
	check(same, "the same sites stand in the same places for the same seed")
	check(old == 0 and not Sites.on(st_old), "a world of generation 6 has none (old saves keep their world)")
	check(Sites.road_guard(st_old, Vector2i(3, 3)).is_empty() and Sites.foe_fit(st_old, Vector2i(3, 3), true).is_empty(), "...nor road wardens, nor shaped encounters")

# ================================================================ sites beside a road keep off it

func _by_the_road() -> void:
	print("== sites beside a road keep off it")
	var by := {}
	var blocked := 0
	var on_road := 0
	var gone := 0
	var old_blocked := 0
	for i in 4:
		var st := _stream(seed0 + i)
		var old := st.duplicate(true)
		old.pace = 2
		for cy in range(-22, 23):
			for cx in range(-22, 23):
				var ck := Vector2i(cx, cy)
				var site := Sites.at_chunk(st, ck)
				if site.is_empty() or not Sites._road_through(st, ck) or not str(site.kind) in ["shrine", "campsite", "hermit", "stones", "caravan"]:
					continue
				by[str(site.kind)] = int(by.get(str(site.kind), 0)) + 1
				var ch := _chunk(st, site)
				var was := _chunk(old, site)
				for j in ch.ground.size():
					if int(ch.ground[j]) == MapGenerator.G_ROAD and not int(ch.cells[j]) in [EngineBase.FLOOR, EngineBase.DIFFICULT]:
						blocked += 1
					if int(was.ground[j]) == MapGenerator.G_ROAD and not int(was.cells[j]) in [EngineBase.FLOOR, EngineBase.DIFFICULT]:
						old_blocked += 1
				if str(site.kind) in ["shrine", "stones"]:
					var o := _obj(ch, "shrine" if str(site.kind) == "shrine" else "standing_stone")
					if o.is_empty():
						gone += 1
					elif int(ch.ground[int(o.y) * MapStream.CHUNK + int(o.x)]) == MapGenerator.G_ROAD:
						on_road += 1
	check(by.has("shrine") and by.has("campsite"), "sites with a road through their chunk: %s" % str(by))
	check(blocked == 0, "no tent or stone stands on a road (%d squares blocked)" % blocked)
	check(gone == 0 and on_road == 0, "the shrine itself stands on the verge")
	check(old_blocked > 0, "an adventure begun before this (pace 2) keeps its ground as it was (%d squares)" % old_blocked)

# ================================================================ what each kind is built like

func _chunk(st: Dictionary, site: Dictionary) -> Dictionary:
	return MapStream.chunk(st, int(site.ck.x), int(site.ck.y))

func _obj(ch: Dictionary, k: String) -> Dictionary:
	for o in ch.objects:
		if str(o.k) == k:
			return o
	return {}

func _role(ch: Dictionary, role: String) -> Dictionary:
	for o in ch.objects:
		if str(o.get("role", "")) == role:
			return o
	return {}

## Cells of chunk `ch` walkable from its edge (floor and rough ground, through closed doors).
func _from_edge(ch: Dictionary) -> Dictionary:
	var C := MapStream.CHUNK
	var doors := {}
	for o in ch.objects:
		if str(o.k) in ["door", "iron_door"]:
			doors[Vector2i(int(o.x), int(o.y))] = true
	var open := func(q: Vector2i) -> bool:
		return doors.has(q) or ch.cells[q.y * C + q.x] in [EngineBase.FLOOR, EngineBase.DIFFICULT]
	var seen := {}
	var todo: Array = []
	for i in C:
		for q in [Vector2i(i, 0), Vector2i(i, C - 1), Vector2i(0, i), Vector2i(C - 1, i)]:
			if open.call(q) and not seen.has(q):
				seen[q] = true
				todo.append(q)
	while not todo.is_empty():
		var p: Vector2i = todo.pop_back()
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var q: Vector2i = p + d
			if q.x >= 0 and q.y >= 0 and q.x < C and q.y < C and not seen.has(q) and open.call(q):
				seen[q] = true
				todo.append(q)
	return seen

func _beside(reach: Dictionary, p: Vector2i, r := 1) -> bool:
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if reach.has(p + Vector2i(dx, dy)):
				return true
	return false

func _group(st: Dictionary, site: Dictionary, ch: Dictionary) -> Dictionary:
	st.erase("minor")
	return Sites.group(st, site, site.ck, ch)

func _layouts() -> void:
	print("== what each kind is built like")
	var C := MapStream.CHUNK
	for k in examples:
		var st: Dictionary = examples[k][0]
		var site: Dictionary = examples[k][1]
		var ch := _chunk(st, site)
		var ch2 := _chunk(st, site)
		check(ch.cells == ch2.cells and ch.ground == ch2.ground and str(ch.objects) == str(ch2.objects), "%s: its chunk is built the same every time" % k)
		check(ch.has("minor") and str(ch.minor.kind) == k, "%s: the chunk carries the site's spots" % k)
		var reach := _from_edge(ch)
		var thing := str(Sites.KINDS[k].get("obj", ""))
		if thing != "":
			var o := _obj(ch, thing)
			check(not o.is_empty() and str(o.nid) == Sites.nid_of(site, thing) and str(o.get("greet", "")) != "", "%s: its %s is there to use (nid %s)" % [k, thing, str(o.get("nid", "-"))])
			if not o.is_empty():
				check(ch.cells[int(o.y) * C + int(o.x)] == EngineBase.WALL and _beside(reach, Vector2i(int(o.x), int(o.y))), "%s: it stands on its own square, and can be walked up to" % k)
				check(not Sites.of_object(st, o).is_empty() and str(Sites.of_object(st, o).key) == str(site.key), "%s: the object leads back to its site" % k)
		var grp := _group(st, site, ch)
		var again: Dictionary = Sites.group(st, site, site.ck, ch)
		check(again.foes.is_empty() and again.chests.is_empty() and bool(again.rolled), "%s: its keepers and its box come once" % k)
		var want: int = EngineBase.WATER if k == "beach_wreck" else EngineBase.FLOOR
		check(grp.foes.all(func(f): return ch.cells[f.pos.y * C + f.pos.x] == want), "%s: its keepers stand on %s (%d of them)" % [k, "water" if k == "beach_wreck" else "open ground", grp.foes.size()])
		check(grp.chests.all(func(c): return ch.cells[c.pos.y * C + c.pos.x] == EngineBase.FLOOR and _beside(reach, c.pos, 0)), "%s: its box (if any) stands on open ground that can be reached" % k)
		check(grp.foes.all(func(f): return str(f.site) == str(site.key)), "%s: its keepers know their site" % k)
		match k:
			"watchtower":
				check(reach.has(Sites.C + Vector2i(1, 0)) or reach.has(Sites.C + Vector2i(0, 1)) or reach.has(Sites.C - Vector2i(1, 0)) or reach.has(Sites.C - Vector2i(0, 1)), "watchtower: the way in to the stair is open")
			"shrine":
				check(str(site.get("deity", "")) != "" and str(site.name) == "Shrine of %s" % str(site.deity), "shrine: it belongs to a god (%s)" % str(site.get("deity", "")))
			"stones":
				check(ch.props.filter(func(p): return str(p.k) == "stone").size() >= 6, "stones: a ring of standing stones")
			"farmstead":
				check(ch.objects.filter(func(o): return str(o.k) == "door").size() >= 2, "farmstead: a house and a barn, each with a door")
				check(grp.chests.size() == 1 and not grp.chests[0].get("locked", false), "farmstead: a box in the house, not locked")
			"caravan":
				check(grp.foes.size() >= 1 and grp.chests.size() == 1 and bool(grp.chests[0].get("locked", false)), "caravan: robbers camp nearby, and the strongbox is locked")
				check(grp.foes.all(func(f): return str(f.mid) in Sites.ROBBERS), "caravan: the robbers are robbers (%s)" % str(grp.foes.map(func(f): return f.mid)))
				var cart: Array = ch.props.filter(func(p): return str(p.k) == "cart")
				check(not cart.is_empty() and ch.minor.get("camp", null) is Vector2i and Vector2(Vector2i(int(cart[0].x), int(cart[0].y)) - ch.minor.camp).length() >= 3.5, "caravan: the camp is off the road, away from the wreck")
			"campsite":
				check(ch.sites.any(func(s): return str(s.kind) == "camp") and bool(ch.get("quiet", false)), "campsite: a place to rest, and nothing prowls there")
				check(grp.foes.is_empty(), "campsite: no monsters")
			"hermit":
				var h := _role(ch, "hermit")
				check(not h.is_empty() and str(h.k) == "npc" and ch.sites.any(func(s): return str(s.shop) == "herbalist"), "hermit: someone to talk to, with herbs to sell")
			"pedlar":
				var p := _role(ch, "pedlar")
				check(not p.is_empty() and ch.sites.any(func(s): return str(s.shop) == "pedlar" and Rect2i(s.rect).grow(-1).has_point(Vector2i(int(p.x), int(p.y)))), "pedlar: a pedlar at a cart, trading where they stand")
			"den":
				check(grp.foes.size() >= 1 and grp.foes.size() <= 2, "den: one or two monsters (%s)" % str(grp.foes.map(func(f): return f.mid)))
				check(grp.foes.all(func(f): return str(Data.monster(str(f.mid)).get("type", "")) != "humanoid" and not str(f.mid) in Quests.TAME), "den: beasts and monsters, not people or livestock")
				check(grp.chests.size() == 1, "den: a box at the back")
				# One way in: wall off the entrance and nothing inside can be reached.
				var shut: Dictionary = ch.duplicate(true)
				var gaps := 0
				for y in range(Sites.C.y - 6, Sites.C.y + 7):
					for x in range(Sites.C.x - 6, Sites.C.x + 7):
						var d := Vector2(x - Sites.C.x, y - Sites.C.y).length()
						if d > 3.8 and d < 5.0 and ch.cells[y * C + x] != EngineBase.WALL:
							gaps += 1
							shut.cells[y * C + x] = EngineBase.WALL
				check(gaps >= 1 and gaps <= 4, "den: a ring of rock with one gap (%d open squares in it)" % gaps)
				check(reach.has(Sites.C) and not _from_edge(shut).has(Sites.C), "den: one way in, and no other")
			"beach_wreck":
				check(grp.foes.all(func(f): return int(Data.monster(str(f.mid)).get("swim", 0)) > 0), "beach wreck: its guard swims (%s)" % str(grp.foes.map(func(f): return f.mid)))
				check(grp.foes.is_empty() or (grp.chests.size() == 1 and bool(grp.chests[0].get("locked", false))), "beach wreck: a locked strongbox in the hull")
			"toll":
				check(grp.foes.size() >= 2 and grp.foes.all(func(f): return str(f.get("toll", "")) == str(site.key) and str(f.mid) in Sites.BANDITS), "toll: bandits, every one of them the toll's (%s)" % str(grp.foes.map(func(f): return f.mid)))
				check(grp.foes[0].get("toll_boss", false) and "Toll-taker" in str(grp.foes[0].get("name", "")), "toll: led by %s" % str(grp.foes[0].get("name", "?")))
				check(grp.chests.is_empty(), "toll: no box (their takings are in their purses)")
				var post := _obj(ch, "toll_post")
				check(int(post.get("talk_ft", 0)) == Sites.TOLL_TALK_FT, "toll: the bandits can be answered from %d ft" % Sites.TOLL_TALK_FT)
				check(Sites.toll_gp(site) == Sites.TOLL_GP * int(site.danger), "toll: %d gp at danger %d" % [Sites.toll_gp(site), int(site.danger)])
	# A stretch of country builds without errors, sites and all, and joins up.
	var st0: Dictionary = examples.values()[0][0]
	var n := 0
	for cy in range(-12, 13):
		for cx in range(-12, 13):
			var s := Sites.at_chunk(st0, Vector2i(cx, cy))
			if s.is_empty():
				continue
			var ch := MapStream.chunk(st0, cx, cy)
			n += 1
			var reach := _from_edge(ch)
			for o in ch.objects:
				if MapObjects.KINDS.get(str(o.k), {}).get("npc", false) and not _beside(reach, Vector2i(int(o.x), int(o.y))):
					errors += 1
					print("  FAIL %s at chunk %d,%d: %s can't be reached" % [str(s.kind), cx, cy, str(o.k)])
	check(n >= 10, "%d site chunks built in one stretch of country: everything to talk to can be reached" % n)

# ================================================================ treasure

func _loot() -> void:
	print("== treasure: the DMG's individual treasure, graded for open sites")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var avg := func(lvl: int, n: int) -> float:
		var t := 0.0
		for i in 300:
			var l := Sites.individual_treasure(rng, lvl, n)
			t += float(l.gp) + float(l.sp) / 10.0 + float(l.cp) / 100.0
		return t / 300.0
	var a2: float = avg.call(2, 1)
	var a7: float = avg.call(7, 1)
	var a13: float = avg.call(13, 1)
	var a18: float = avg.call(18, 1)
	print("     one creature's purse: level 2 %.1f gp, level 7 %.0f gp, level 13 %.0f gp, level 18 %.0f gp" % [a2, a7, a13, a18])
	check(a2 > 2.0 and a2 < 12.0, "challenge 0-4: a few gold a head (DMG p.136: about 5)")
	check(a7 > 60.0 and a7 < 150.0, "challenge 5-10: about a hundred")
	check(a13 > 600.0 and a13 < 1600.0 and a18 > 5000.0, "challenge 11-16 and 17+: hundreds, then thousands")
	check(absf(float(avg.call(2, 4)) - a2 * 4.0) < a2 * 1.2, "a group's box holds each member's share")
	var hoard := 0.0
	for i in 200:
		hoard += float(Lairs.hoard(rng, 3, 1.0, false).get("gp", 0))
	check(a2 * 2.0 < hoard / 200.0, "a den's box (%.0f gp for two) is far below a lair's hoard (%.0f gp)" % [a2 * 2.0, hoard / 200.0])
	var g := Sites._graded({"gp": 100, "sp": 40, "cp": 9, "gear": [{"id": "rations", "qty": 2}]}, 0.25)
	check(int(g.gp) == 25 and int(g.sp) == 10 and g.gear.size() == 1, "an open site's coins are graded by its guard's reach (a quarter at worst)")
	var magic := 0
	for k in examples:
		var st: Dictionary = examples[k][0]
		var site: Dictionary = examples[k][1]
		for c in _group(st, site, _chunk(st, site)).chests:
			for e in c.loot.get("gear", []):
				if Inventory.is_magic(Data.item(str(e.id))):
					magic += 1
			for key in c.loot:
				if not key in ["gp", "sp", "cp", "gear"]:
					magic += 1
	check(magic == 0, "no site's box holds magic: coins, and a farm's supplies")

# ================================================================ encounters that fit the place

func _share(st: Dictionary, chunks: Array, night: bool, hit: Callable) -> float:
	st.night = night
	var n := 0
	var yes := 0
	for ck in chunks:
		for rep in 3:
			var rng := RandomNumberGenerator.new()
			rng.seed = hash([ck, rep, "t"])
			var cfg := Adventure.foe_config(st, ck, rng)
			# (The roll that decides whether the place shapes the group is per chunk and hour: vary the chunk.)
			Sites.fit_config(st, ck, cfg)
			var enc := EncounterBuilder.build(cfg, rng)
			if enc.get("picks", []).is_empty():
				continue
			n += 1
			if enc.picks.any(func(p): return hit.call(Data.monster(str(p.mid)))):
				yes += 1
	st.erase("night")
	return float(yes) / maxf(1.0, float(n))

func _encounters() -> void:
	print("== encounters that fit the place")
	var st := _stream(seed0)
	var road: Array = []
	var plain: Array = []
	var grave: Array = []
	var bad: Array = []
	var lake: Array = []
	for cy in range(-40, 41):
		for cx in range(-40, 41):
			var ck := Vector2i(cx, cy)
			if Adventure.town_of(st, ck) != Adventure.NO_TOWN or Adventure._over_first(st, ck) or Adventure.chunk_terrain(st, ck) in ["ocean", "islands", "coast", "town"]:
				continue
			var fit := Sites.foe_fit(st, ck, true)
			var why := str(fit.get("why", ""))
			if why == "the road" and road.size() < 60:
				road.append(ck)
			elif why == "a graveyard" and grave.size() < 40:
				grave.append(ck)
			elif why == "the badlands" and bad.size() < 40:
				bad.append(ck)
			elif why == "the water" and lake.size() < 40:
				lake.append(ck)
			elif fit.is_empty() and Adventure.chunk_biome(st, ck) == "forest" and plain.size() < 60:
				plain.append(ck)
	print("     chunks found: road %d, forest %d, graveyard %d, badlands %d, water %d" % [road.size(), plain.size(), grave.size(), bad.size(), lake.size()])
	var is_bandit := func(m: Dictionary) -> bool: return str(m.get("id", "")) in Sites.BANDITS
	var is_undead := func(m: Dictionary) -> bool: return str(m.get("type", "")) == "undead"
	var is_beast := func(m: Dictionary) -> bool: return str(m.get("type", "")) == "beast"
	var is_gnoll := func(m: Dictionary) -> bool: return str(m.get("id", "")) in Sites.GNOLLS_ORCS
	check(road.size() >= 20 and plain.size() >= 20, "roads and plain forest to compare")
	if road.size() >= 20 and plain.size() >= 20:
		var rn := _share(st, road, true, is_bandit)
		var rd := _share(st, road, false, is_bandit)
		var off := _share(st, plain, true, is_bandit)
		print("     groups with bandits: on the road at night %.0f%%, by day %.0f%%, off the road %.0f%%" % [rn * 100, rd * 100, off * 100])
		check(rn > rd + 0.15 and rd > off, "bandits work the roads, mostly at night")
		check(Sites.foe_fit(st, road[0], true).p > Sites.foe_fit(st, road[0], false).p, "the road's pull is stronger after dark")
		check(Sites.chance_mult(st, plain[0]) == 1.0, "off the road, groups are as likely as ever")
		st.night = true
		var cn := Sites.chance_mult(st, road[0])
		st.night = false
		var cd := Sites.chance_mult(st, road[0])
		st.erase("night")
		check(cn > 1.0 and cd < 1.0, "a road is busier with trouble at night (×%.1f) and quieter by day (×%.1f)" % [cn, cd])
		if grave.size() >= 5:
			var gu := _share(st, grave, true, is_undead)
			var fu := _share(st, plain, true, is_undead)
			print("     groups with undead: graveyards %.0f%%, forest %.0f%%" % [gu * 100, fu * 100])
			check(gu > fu + 0.2, "the dead walk in graveyards")
		else:
			print("     (no graveyard in reach of this seed: skipped)")
		if bad.size() >= 5:
			var bg := _share(st, bad, true, is_gnoll)
			check(bg > 0.3 and bg > _share(st, plain, true, is_gnoll) + 0.15, "gnolls and orcs hold the badlands (%.0f%% of groups)" % (bg * 100))
		else:
			print("     (no badlands in reach of this seed: skipped)")
		if lake.size() >= 5:
			var lb := _share(st, lake, true, is_beast)
			print("     groups with beasts: by water %.0f%%" % (lb * 100))
			check(lb > 0.5, "beasts gather at the water")
		else:
			print("     (no lake country in reach of this seed: skipped)")
	# The "only" filter itself.
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var cfg := Adventure.foe_config(st, Vector2i(9, 9), rng)
	cfg.only = Sites.BANDITS
	var pool := EncounterBuilder.pool(cfg, 100000)
	check(not pool.is_empty() and pool.all(func(m): return str(m.id) in Sites.BANDITS), "the encounter builder keeps to a place's own monsters when asked")
	cfg.only = ["no_such_monster"]
	check(EncounterBuilder.pool(cfg, 100000).size() > 4, "...and falls back to the usual pool when none exists")

# ================================================================ road wardens and priests

func _people() -> void:
	print("== road wardens and town priests")
	var st := _stream(seed0)
	var C := MapStream.CHUNK
	var towns: Array = [Adventure.first_town(st)]
	for ry in range(-6, 7):
		for rx in range(-6, 7):
			var t := Adventure.region_town(st, Vector2i(rx, ry))
			if t != Adventure.NO_TOWN and not t in towns:
				towns.append(t)
	var wardens := 0
	var far := 0
	var missing := 0
	for t in towns:
		for dy in range(-3, 5):
			for dx in range(-3, 5):
				var ck: Vector2i = t + Vector2i(dx, dy)
				var w := Sites.road_guard(st, ck)
				if w.is_empty():
					continue
				wardens += 1
				var near_town := false
				for ey in range(-2, 3):
					for ex in range(-2, 3):
						if Adventure.town_of(st, ck + Vector2i(ex, ey)) != Adventure.NO_TOWN:
							near_town = true
				if not near_town or Adventure.town_of(st, ck) != Adventure.NO_TOWN:
					far += 1
				var ch := MapStream.chunk(st, ck.x, ck.y)
				var o := _role(ch, "warden")
				if o.is_empty() or ch.cells[int(o.y) * C + int(o.x)] != EngineBase.FLOOR:
					missing += 1
	check(wardens >= 2, "road wardens stand on the roads near towns (%d near %d towns)" % [wardens, towns.size()])
	check(far == 0, "never more than two chunks out")
	check(missing == 0, "each stands on open ground by the road")
	var bad := 0
	var titles := {}
	for t in towns.slice(0, 8):
		var n := 0
		for dy in 2:
			for dx in 2:
				var ch := MapStream.chunk(st, t.x + dx, t.y + dy)
				for o in ch.objects:
					if str(o.get("role", "")) == "priest":
						n += 1
						titles[str(o.title)] = true
						if ch.cells[int(o.y) * C + int(o.x)] != EngineBase.FLOOR:
							bad += 1
		if n != 1:
			bad += 1
			print("     %s (%s): %d priests" % [Adventure.town_name(st, t), Adventure.town_people(st, t), n])
		var pr := Quests.town_npc(st, t, "priest")
		if str(pr.title) != str(Quests.PRIEST_TITLES.get(Adventure.town_people(st, t), "Priest")):
			bad += 1
	check(bad == 0, "every town has one priest, standing in the open, with its people's title (%s)" % ", ".join(titles.keys()))
	var st_old := _stream(seed0)
	st_old.gen = 6
	var t0 := Adventure.first_town(st_old)
	var old := 0
	for dy in 2:
		for dx in 2:
			for o in MapStream.chunk(st_old, t0.x + dx, t0.y + dy).objects:
				if str(o.get("role", "")) == "priest":
					old += 1
	check(old == 0, "a generation-6 town has no priest (old saves keep their towns)")
	var pf := Quests.priest_for(st, Vector2(500, 500))
	check(not pf.is_empty() and str(pf.npc.role) == "priest" and str(pf.npc.nid).ends_with(":priest"), "a shrine's priest is the nearest town's (%s of %s)" % [str(pf.npc.name), str(pf.npc.town)])

# ================================================================ in play

func _log_has(t: String) -> bool:
	return Session.state.log.any(func(x): return t in str(x))

func _open_near(s: Dictionary, p: Vector2i) -> Vector2i:
	p = Vector2i(clampi(p.x, 0, int(s.w) - 1), clampi(p.y, 0, int(s.h) - 1))
	for r in 14:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var q := p + Vector2i(dx, dy)
				if q.x >= 0 and q.y >= 0 and q.x < int(s.w) and q.y < int(s.h) and Session.engine.cell(q) == EngineBase.FLOOR and Session.engine.creature_at(q).is_empty() \
						and MapObjects.at(s, q).is_empty():
					return q
	return p

## The nearest site of one of `kinds` to world point `from` (within `rad` chunks), or {}.
func _nearest(st: Dictionary, from: Vector2, kinds: Array, rad := 30, skip: Array = []) -> Dictionary:
	for s in Sites.near(st, from, rad):
		if str(s.kind) in kinds and not str(s.key) in skip:
			return s
	return {}

## A stand-in for a site's object, as if it stood at local cell `at`.
func _fake(site: Dictionary, k: String, at: Vector2i) -> Dictionary:
	return {"k": k, "pos": at, "nid": Sites.nid_of(site, k), "name": str(site.name), "talk_ft": Sites.TOLL_TALK_FT if k == "toll_post" else 0}

## A cell `dist` squares from creature `c` along a row or column of open ground it can see down.
func _clear_spot(c: Dictionary, dist: int) -> Vector2i:
	var eng: CombatEngine = Session.engine
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
		var ok := true
		for k in range(1, dist + 4):
			var q: Vector2i = c.pos + d * k
			if not eng.in_bounds(q) or eng.cell(q) != EngineBase.FLOOR or not MapObjects.at(Session.state, q).is_empty():
				ok = false
				break
		if ok:
			return c.pos + d * dist
	# No clear lane: make one.
	for k in range(1, dist + 4):
		var q2: Vector2i = c.pos + Vector2i(k, 0)
		if eng.in_bounds(q2):
			Session.state.cells[q2.y * int(Session.state.w) + q2.x] = EngineBase.FLOOR
			for dy in [-1, 1]:
				if eng.in_bounds(q2 + Vector2i(0, dy)):
					Session.state.cells[(q2.y + dy) * int(Session.state.w) + q2.x] = EngineBase.FLOOR
	return c.pos + Vector2i(dist, 0)

func _bandits(site: Dictionary, at: Vector2i, n := 3) -> Array:
	var out: Array = []
	for i in n:
		var p := at if i == 0 else _open_near(Session.state, at + Vector2i(0, i))
		var b: Dictionary = Session.engine.C(Session.add_monster("bandit", p))
		b.toll = str(site.key)
		b.site = str(site.key)
		b.parley = true
		b.group = "m" + str(site.key)
		if i == 0:
			b.toll_boss = true
		out.append(b)
	Sites.record(Session.state.stream, str(site.key)).spawned = true
	return out

func _clear_monsters() -> void:
	var eng: CombatEngine = Session.engine
	if Session.state.in_combat:
		eng.end_combat()
	for c in eng.all_combatants().duplicate():
		if c.kind == "monster":
			Session._remove_creature(c)

func _in_play() -> void:
	print("== in play")
	Session.start_offline("DM", 20, 12)
	for i in 2:
		Session.add_character(CharacterStore.premades()[i], 1)
	var m := MapGenerator.generate({"terrain": "forest", "seed": seed0 + 2, "w": 60, "h": 40, "adventure": true, "adventure_start": "classic", "include_monsters": false,
		"obstacles": 0.0, "cover": 0.0, "difficult": 0.0, "water": 0.0, "pits": 0.0, "interactables": 0.0, "light": "bright", "endless_max": 140})
	Session.request({"type": "dm_load_map", "map": m})
	var st: Dictionary = Session.state.stream
	var eng: CombatEngine = Session.engine
	var pcs: Array = eng.all_combatants().filter(func(c): return c.kind == "pc")
	var home := Adventure._home(st)
	var a: Dictionary = pcs[0]
	var b: Dictionary = pcs[1]

	# ---- walking up to a site
	var goal := _nearest(st, home, ["watchtower", "stones"], 24)
	check(not goal.is_empty(), "a watchtower or standing stones within reach of home")
	if not goal.is_empty():
		var thing := str(Sites.KINDS[str(goal.kind)].obj)
		print("     walking to %s (%s), %d squares off" % [str(goal.name), str(goal.kind), int(Sites.center(goal).distance_to(home))])
		var target := Vector2i(Sites.center(goal)) + Vector2i(0, 3)
		for step in 80:
			_clear_monsters()
			var here: Vector2i = a.pos + Vector2i(int(st.ox), int(st.oy))
			var d: Vector2i = target - here
			if maxi(absi(d.x), absi(d.y)) <= 1:
				break
			var stride := Vector2i(clampi(d.x, -12, 12), clampi(d.y, -12, 12))
			for c in pcs:
				Session.request({"type": "move", "cid": c.id, "to": _open_near(Session.state, c.pos + stride), "free": true})
		_clear_monsters()
		check(bool(Sites.rec_of(st, str(goal.key)).get("seen", false)) and _log_has("You come upon") and _log_has(str(goal.name)), "coming near, the party comes upon it (announced once)")
		var o := Quests.npc_by_nid(Session.state, Sites.nid_of(goal, thing))
		check(not o.is_empty() and str(o.k) == thing, "its %s stands on the map, to be used through 💬" % thing)
		check(Session.world_map_view().get("minor", []).any(func(e): return str(e.name) == str(goal.name)) == bool(Sites.KINDS[str(goal.kind)].get("map", false)),
			"the world map marks shrines and watchtowers once seen, and not standing stones")
		if not o.is_empty():
			# Walk right up, and use it through the Session as a player would.
			for c in pcs:
				Session.request({"type": "move", "cid": c.id, "to": _open_near(Session.state, o.pos + Vector2i(0, 1)), "free": true})
			_clear_monsters()
			var acts: Array = Sites.actions(eng, a, o)
			check(acts.size() >= 1 and str(acts[0].why) == "", "standing beside it, %s can: %s" % [str(a.name), str(acts[0].label)])
			check(Quests.in_reach(eng, a, o), "it is within talking reach")
			Session.state.log.clear()
			Session.request({"type": "site_use", "cid": a.id, "npc": str(o.nid), "act": str(acts[0].id)})
			check(Session.state.log.size() > 0, "the site_use request does it (%s)" % str(Session.state.log[-1]).substr(0, 90))
			check(Sites.use(eng, a, o, "no_such_act") != "", "an act the thing doesn't offer is refused")

	if not goal.is_empty() and st.get("minor", {}).has(str(goal.key)):
		st.minor[str(goal.key)].erase("tried")
		st.minor[str(goal.key)].erase("state")

	# ---- a watchtower's view
	var tower := _nearest(st, home, ["watchtower"], 40)
	check(not tower.is_empty(), "a watchtower somewhere in the world")
	if not tower.is_empty():
		var fog_on := Fog.enabled(Session.state)
		Session.state.erase("fog_seen")
		Fog.update_seen(eng)
		Session.state.log.clear()
		check(Sites.use(eng, a, _fake(tower, "tower_stair", a.pos), "climb") == "", "climbing a watchtower")
		var seen: PackedByteArray = Session.state.get("fog_seen", {}).get(Fog.DM_REVEAL, PackedByteArray())
		check(seen.count(1) > 1500, "the fog lifts for %d ft around it (%d squares shown; fog %s)" % [Sites.TOWER_SIGHT * 5, seen.count(1), "on" if fog_on else "off"])
		check(_log_has("climbs the watchtower"), "and the log says what can be seen")
		check(str(Sites.rec_of(st, str(tower.key)).get("state", "")) == "climbed" and Session.world_map_view().minor.any(func(e): return str(e.name) == str(tower.name) and e.done), "the world map marks it as climbed")

	# ---- standing stones
	var stones := _nearest(st, home, ["stones"], 40)
	check(not stones.is_empty(), "standing stones somewhere in the world")
	if not stones.is_empty():
		var so := _fake(stones, "standing_stone", a.pos + Vector2i(1, 0))
		Session.state.log.clear()
		check(Sites.study_result(eng, a, so, false) == "" and _log_has("stay lines in stone"), "a failed Arcana check reads nothing")
		check(Sites.actions(eng, a, so)[0].why != "", "the same character can't try again today")
		check(Sites.actions(eng, b, so)[0].why == "", "another can")
		var lairs0: int = Session.world_map_view().lairs.size()
		var minor0: int = Session.world_map_view().minor.size()
		var found := Sites.study_result(eng, b, so, true)
		check(found != "" and " ft " in found, "a success points to a lair or site not yet found (%s...)" % found.substr(0, 70))
		var view := Session.world_map_view()
		check(view.lairs.size() + view.minor.size() == lairs0 + minor0 + 1, "which goes on the world map")
		st.minor[str(stones.key)].erase("tried")
		var found2 := Sites.study_result(eng, a, so, true)
		check(found2 != found, "read again, the stones point to the next one")

	# ---- a shrine's calling: seek the priest
	var shrine := _nearest(st, home, ["shrine"], 40)
	check(not shrine.is_empty(), "a shrine somewhere in the world")
	if not shrine.is_empty():
		var sho := _fake(shrine, "shrine", a.pos + Vector2i(1, 0))
		Session.state.log.clear()
		check(Sites.vision_dc(1) == 20 and Sites.vision_dc(5) == 18 and Sites.vision_dc(11) == 16 and Sites.vision_dc(17) == 15, "a revelation is hard for the young, easier for the mighty (20 / 18 / 16 / 15)")
		check(Sites.pray_result(eng, a, sho, 6) == "silent" and Quests.deity_quest(Session.state, str(shrine.key)).is_empty(), "a poor Religion check: the shrine is silent")
		check(Sites.actions(eng, a, sho)[0].why != "" and Sites.actions(eng, b, sho)[0].why == "", "one prayer a day for each character")
		var res := Sites.pray_result(eng, b, sho, Sites.PRAY_DC + 1)
		var q := Quests.deity_quest(Session.state, str(shrine.key))
		check(res == "priest" and not q.is_empty(), "DC %d: the shrine's order needs help" % Sites.PRAY_DC)
		if not q.is_empty():
			var pf := Quests.priest_for(st, Sites.center(shrine))
			check(str(q.kind) == "deity" and Quests.goal_kind(q) == "speak" and str(q.target.to) == str(pf.npc.nid) and Quests.status_of(q) == "active",
				"a quest to seek the priest of the nearest town (%s)" % str(q.title))
			check(_log_has(str(pf.npc.town)) and int(q.chain.step) == 0 and int(q.chain.n) == Quests.deity_steps(shrine), "the log names the town; the calling has %d tasks" % int(q.chain.n))
			check(str(Sites.rec_of(st, str(shrine.key)).state) == "called" and Sites.actions(eng, a, sho)[0].why != "", "the shrine has called: no more prayers for work")
			check(Sites.pray_result(eng, a, sho, 30) != "vision" or Quests.list(Session.state).filter(func(x): return x.get("chain", null) is Dictionary).size() == 1, "one calling per shrine")
			var priest: Dictionary = pf.npc.duplicate()
			priest.k = "npc"
			check(Quests.handins(Session.state, str(priest.nid)).has(q) and Quests.handin_problem(eng, q, priest, a) == "" and Quests.npc_mark(Session.state, priest) == "?", "the priest is waiting to hear of it")
			check(Quests.handin_problem(eng, q, sho, a) != "", "...and nobody else will do")
			var n := int(q.chain.n)
			var gps: Array = []
			var step := 0
			var guard := 0
			var kinds_seen := {}
			while not q.is_empty() and guard < 8:
				guard += 1
				step = int(q.chain.step)
				if step > 0:
					var t: Dictionary = q.target
					kinds_seen[Quests.goal_kind(q) + (":lair" if t.has("lair") else (":den" if t.has("site") else ""))] = true
					var wp := Vector2(int(t.wpos[0]), int(t.wpos[1]))
					check(Quests.status_of(q) == "active" and wp.distance_to(Sites.center(shrine)) < 420.0 and "%d of %d" % [step, n] in str(q.title),
						"task %d of %d starts at once: %s (%s, %d squares from the shrine)" % [step, n, str(q.title), Quests.goal_kind(q), int(wp.distance_to(Sites.center(shrine)))])
					check(str(priest.nid) in Quests.turn_in_at(q) and Sites.nid_of(shrine, "shrine") in Quests.turn_in_at(q), "  it can be handed in to the priest or at the shrine")
					check(int(q.reward.gp) > 0 and int(q.reward.xp) > 0, "  it pays %s" % Quests.reward_text(q))
					gps.append(int(q.reward.gp))
					if step == n:
						check(not q.reward.items.is_empty() and Inventory.is_magic(Data.item(str(q.reward.items[0].id))), "  the last task pays a magic item (%s)" % Quests.reward_text(q))
					check(Quests.clean_quest(q).get("chain", {}).get("step", -1) == step, "  it survives a save")
					# Done, by whatever means.
					if Quests.goal_kind(q) == "fetch":
						Inventory.add(a, Quests.QUEST_ITEM, 1, {"label": str(t.item), "quest": str(q.id)})
					q.status = "ready"
				Session._pay_quest(q, a, Quests.npc_name(priest))
				if step == 0:
					check(Quests.status_of(q) == "done", "the priest hears it: the first task follows")
				q = Quests.deity_quest(Session.state, str(shrine.key))
			check(step == n and q.is_empty(), "the calling runs its %d tasks and ends" % n)
			check(gps.size() == n and gps[-1] > gps[0], "the last task pays far more than the first (%s gp)" % str(gps))
			check(str(Sites.rec_of(st, str(shrine.key)).state) == "done" and _log_has("calling is fulfilled"), "the shrine is at peace, and says so")
			check(Session.world_map_view().minor.any(func(e): return str(e.name) == str(shrine.name) and e.done) or not bool(Sites.rec_of(st, str(shrine.key)).get("seen", false)), "the world map shows its work as done")
			print("     task goals seen: %s" % str(kinds_seen.keys()))
		# ---- a revelation
		var shrine2 := _nearest(st, home, ["shrine"], 60, [str(shrine.key)])
		check(not shrine2.is_empty(), "a second shrine")
		if not shrine2.is_empty():
			var sho2 := _fake(shrine2, "shrine", a.pos + Vector2i(1, 0))
			Session.state.log.clear()
			var r2 := Sites.pray_result(eng, a, sho2, Sites.vision_dc(int(a.get("level", 1))))
			var q2 := Quests.deity_quest(Session.state, str(shrine2.key))
			check(r2 == "vision" and not q2.is_empty() and int(q2.chain.step) == 1 and bool(q2.chain.vision) and Quests.status_of(q2) == "active",
				"a great Religion check is a revelation: the first task starts at once, no priest needed (%s)" % str(q2.get("title", "")))
			check(_log_has("the world goes quiet") and str(q2.get("giver", "")) == Sites.nid_of(shrine2, "shrine"), "the god's servant speaks; the shrine itself is where it is handed in")
			if not q2.is_empty():
				Quests.abandon(eng, q2)
				check(Quests.status_of(q2) == "offered" and Quests.offers(Session.state, Sites.nid_of(shrine2, "shrine")).has(q2), "given up, the task waits at the shrine")

	# ---- the tasks a calling can set, over many shrines
	var goals := {}
	var broken := 0
	var tried := 0
	for s in Sites.near(st, home, 45):
		if str(s.kind) != "shrine" or tried >= 14:
			continue
		tried += 1
		for step in [1, 2, 3]:
			var tq := Quests._deity_step(eng, s, {"shrine": str(s.key), "step": 0, "n": 3, "vision": tried % 2 == 0}, step)
			if tq.is_empty():
				broken += 1
				continue
			var tt: Dictionary = tq.target
			var gk := Quests.goal_kind(tq) + (":lair" if tt.has("lair") else (":den" if tt.has("site") else ""))
			goals[gk] = int(goals.get(gk, 0)) + 1
			if str(tq.intro) == "" or str(tq.goal) == "" or str(tq.done_text) == "" or not tt.has("wpos") or int(tq.reward.gp) <= 0 \
					or (Quests.goal_kind(tq) == "fetch" and (str(tt.get("item", "")) == "" or tt.get("mids", []).is_empty())) \
					or (gk == "kill" and tt.get("mids", []).is_empty()) or (step == 3) != (not tq.reward.items.is_empty() and Inventory.is_magic(Data.item(str(tq.reward.items[0].id)))) and step == 3:
				broken += 1
				print("     odd task: %s" % str(tq).substr(0, 300))
	print("     tasks over %d shrines: %s" % [tried, str(goals)])
	check(tried >= 5 and broken == 0, "every task of every calling is whole: a goal, a place, words, a reward")
	check(goals.has("fetch") and goals.has("kill"), "callings ask for enemies destroyed and relics brought back")
	check(goals.has("kill:lair") or goals.has("kill:den"), "...and for lairs or dens to be cleared")

	# ---- a bandit toll
	var tolls: Array = []
	for s in Sites.near(st, home, 60):
		if str(s.kind) == "toll" and tolls.size() < 4:
			tolls.append(s)
	check(tolls.size() >= 4, "bandit tolls in the world (%d)" % tolls.size())
	if tolls.size() >= 4:
		_clear_monsters()
		# (The other character waits well back, out of the bandits' way.)
		Session.request({"type": "move", "cid": b.id, "to": _open_near(Session.state, a.pos - (_clear_spot(a, 7) - a.pos) * 2), "free": true})
		var spot := _clear_spot(a, 7)
		# 1: hailed, then paid.
		var t1: Dictionary = tolls[0]
		var band := _bandits(t1, spot)
		var post := _fake(t1, "toll_post", spot)
		Session.state.log.clear()
		Session._broadcast([])
		check(not Session.state.in_combat and band.all(func(x): return x.get("parley", false)), "bandits at a toll don't attack on sight")
		check(_log_has("Hold there!") and Sites.toll_state(st, t1) == "open", "they call out the price when the party comes near (%d gp)" % Sites.toll_gp(t1))
		Session.state.log.clear()
		Session._broadcast([])
		check(not _log_has("Hold there!"), "once")
		var acts := Sites.actions(eng, a, post)
		check(acts.map(func(x): return x.id) == ["pay", "talk_persuasion", "talk_intimidation", "fight"], "the choices: pay, talk them round, stare them down, or fight")
		check(Quests.in_reach(eng, a, post), "the bandits can be answered from where the party stands (%d ft off)" % eng.dist_to_cell(a, post.pos))
		Inventory.pay(a, Inventory.wealth_cp(Inventory.coins(a)))
		check(Sites.use(eng, a, post, "pay") != "" and Sites.toll_state(st, t1) == "open", "no coin, no passage")
		Inventory.give_cp(a, 50000)
		var had := Inventory.wealth_cp(Inventory.coins(a))
		check(Sites.use(eng, a, post, "pay") == "" and Sites.toll_state(st, t1) == "passed" and had - Inventory.wealth_cp(Inventory.coins(a)) == Sites.toll_gp(t1) * 100,
			"paying the toll (%d gp) settles it" % Sites.toll_gp(t1))
		for c in pcs:
			Session.request({"type": "move", "cid": c.id, "to": _open_near(Session.state, band[0].pos + Vector2i(0, 2)), "free": true})
		check(not Session.state.in_combat and band.all(func(x): return x.get("parley", false)), "paid, the party walks past them unharmed")
		check(Adventure.rest_problem(eng, false) == "", "(and bandits who have been paid don't stop a rest)")
		eng.apply_damage(band[1], [{"amount": 1, "type": "force"}], {}, {})
		Session._broadcast([])
		check(Sites.toll_state(st, t1) == "fight" and not band[0].get("parley", false) and Session.state.in_combat, "but draw blood and the whole band fights")
		# 2: talk fails, then too close.
		_clear_monsters()
		for c in pcs:
			c.hp = c.max_hp
		var t2: Dictionary = tolls[1]
		spot = _clear_spot(a, 7)
		band = _bandits(t2, spot)
		post = _fake(t2, "toll_post", spot)
		Session._broadcast([])
		Sites.talk_result(eng, a, t2, false, 15)
		check(Sites.toll_state(st, t2) == "open" and Sites.actions(eng, a, post).filter(func(x): return str(x.id).begins_with("talk") and x.why == "").is_empty(), "a failed try at talking: it's pay or fight now, and no second try")
		check(not Session.state.in_combat, "they still wait for an answer")
		Session.request({"type": "move", "cid": a.id, "to": _open_near(Session.state, band[0].pos + Vector2i(0, 2)), "free": true})
		check(Sites.toll_state(st, t2) == "fight" and Session.state.in_combat and _log_has("close enough"), "walking up to them unpaid starts the fight")
		# 3: talked round.
		_clear_monsters()
		for c in pcs:
			c.hp = c.max_hp
		var t3: Dictionary = tolls[2]
		spot = _clear_spot(a, 7)
		band = _bandits(t3, spot)
		post = _fake(t3, "toll_post", spot)
		Session._broadcast([])
		Sites.talk_result(eng, a, t3, true, 9)
		check(Sites.toll_state(st, t3) == "passed" and Sites.actions(eng, a, post)[0].id == "", "talked round: they wave the party through for nothing")
		# 4: the contest itself, and a refusal.
		_clear_monsters()
		var t4: Dictionary = tolls[3]
		spot = _clear_spot(a, 7)
		band = _bandits(t4, spot)
		post = _fake(t4, "toll_post", spot)
		Session._broadcast([])
		Session.state.log.clear()
		check(Sites.use(eng, a, post, "talk_persuasion") == "" and bool(Sites.rec_of(st, str(t4.key)).get("talked", false)) and Sites.toll_state(st, t4) in ["open", "passed"],
			"Persuasion against the leader's Insight is rolled (%s)" % Sites.toll_state(st, t4))
		if Sites.toll_state(st, t4) == "open":
			check(Sites.use(eng, a, post, "fight") == "" and Sites.toll_state(st, t4) == "fight", "refusing starts the fight")
			Session._broadcast([])
			check(Session.state.in_combat, "at once")
		_clear_monsters()
		for c in pcs:
			c.hp = c.max_hp

	# ---- a den cleared (for a quest)
	var den := {}
	for s in Sites.near(st, home, 40):
		if str(s.kind) == "den" and not bool(Sites.rec_of(st, str(s.key)).get("spawned", false)) and den.is_empty():
			den = s
	check(not den.is_empty(), "a den somewhere the party hasn't been")
	if not den.is_empty():
		check(not Sites.cleared(eng, str(den.key)), "a den nobody has been to isn't cleared")
		Sites.record(st, str(den.key)).spawned = true
		var keeper: Dictionary = eng.C(Session.add_monster("wolf", _open_near(Session.state, a.pos + Vector2i(20, 12))))
		keeper.site = str(den.key)
		check(not Sites.cleared(eng, str(den.key)), "nor while its keeper lives")
		var dq := {"id": "zden", "title": "Den", "kind": "deity", "status": "active", "giver": "x", "giver_name": "the priest", "target": {"kind": "kill", "site": str(den.key), "site_name": "the den"}, "reward": {}}
		Quests.list(Session.state).append(dq)
		eng.apply_damage(keeper, [{"amount": 999, "type": "force"}], {}, {})
		Session._broadcast([])
		check(Sites.cleared(eng, str(den.key)) and Quests.status_of(dq) == "ready", "its keepers dead, the den is cleared and a quest to clear it is ready")
		_clear_monsters()

	# ---- campsite rests
	st.rest = "inn"
	check(Adventure.rest_problem(eng, true) != "", "under the inn rule, no long rest in the open")
	var sites: Array = st.get("sites", [])
	var w: Vector2i = a.pos + Vector2i(int(st.ox), int(st.oy))
	sites.append({"key": "zz,camp", "kind": "camp", "shop": "", "name": "Sheltered campsite", "town": "", "rect": [w.x - 5, w.y - 5, 11, 11]})
	st.sites = sites
	check(Sites.at_camp(Session.state) and Adventure.rest_problem(eng, true) == "", "a sheltered campsite counts as an inn for long rests")
	st.rest = "safe"
	GameCalendar.ensure(Session.state)
	var cal: Dictionary = Session.state.cal
	cal.events = true
	cal.next_raid = int(Session.state.clock) + GameCalendar.HOUR / 2
	Session.state.log.clear()
	Session.request({"type": "adv_rest", "cid": a.id, "long": false})
	check(_log_has("well hidden") and not _log_has("cut short"), "a short rest there isn't cut short by a raid on its way")
	st.sites = sites.filter(func(s): return str(s.key) != "zz,camp")
	check(not Sites.at_camp(Session.state), "away from the camp, rests are as they were")
	cal.next_raid = int(Session.state.clock) + 30 * GameCalendar.DAY
	if cal.has("raid"):
		cal.erase("raid")
	_clear_monsters()

	# ---- a pedlar's cart, a hermit's herbs and trouble
	var ped := _nearest(st, home, ["pedlar"], 60)
	if not ped.is_empty():
		var pch := MapStream.chunk(st, int(ped.ck.x), int(ped.ck.y))
		var psite: Dictionary = pch.sites.filter(func(s): return str(s.shop) == "pedlar")[0]
		w = a.pos + Vector2i(int(st.ox), int(st.oy))
		sites = st.get("sites", [])
		sites.append({"key": "zz,ped", "kind": "pitch", "shop": "pedlar", "name": str(psite.name), "town": "", "rect": [w.x - 3, w.y - 3, 7, 7]})
		st.sites = sites
		var sh: Dictionary = Session.shop(a.id)
		if sh.is_empty():
			Session._broadcast([])
			sh = Session.shop(a.id)
		check(not sh.is_empty() and str(sh.kind) == "pedlar" and sh.stock.size() >= 5 and sh.stock.size() <= 14, "standing at a pedlar's cart opens a small shop (%d kinds of goods)" % sh.get("stock", []).size())
		check(sh.get("stock", []).all(func(id): return not Inventory.is_magic(Data.item(str(id)))) and int(sh.get("buyback", 50)) < 50, "plain goods only, and poor prices for what you sell")
		st.sites = sites.filter(func(s): return str(s.key) != "zz,ped")
	var her := _nearest(st, home, ["hermit"], 60)
	if not her.is_empty():
		var hch := MapStream.chunk(st, int(her.ck.x), int(her.ck.y))
		var ho: Dictionary = _role(hch, "hermit").duplicate()
		ho.pos = Vector2i(0, 0)
		check(Quests._would_offer(Session.state, ho), "a hermit has trouble to share")
		var hq := Quests.generate(Session.state, ho)
		check(str(hq.get("kind", "")) == "beasts" and Quests.goal_kind(hq) == "kill" and hq.reward.items.size() == 1 and str(hq.reward.items[0].id).begins_with("potion"),
			"beasts near the glade, paid in a little coin and two draughts (%s)" % (Quests.reward_text(hq) if not hq.is_empty() else "-"))
		var hs := Adventure.pitch_shop(st, {"key": "x", "shop": "herbalist", "name": "herbs"})
		check(hs.stock.has("potion_healing") and hs.stock.size() <= 5, "and sells herbs and healing draughts (%s)" % ", ".join(hs.stock))

	# ---- rumours, saving
	var t0 := Adventure.first_town(st)
	var rum := Sites.rumour(st, t0, 2)
	check(rum != "" and " ft " in rum, "the first town's innkeeper has heard of sites nearby (%s...)" % rum.substr(0, 90))
	var cleaned := MapStream.clean(st.duplicate(true))
	check(cleaned.has("minor") and cleaned.minor.size() == st.minor.size() and cleaned.gen == Adventure.GEN, "what the party has found and done at sites is saved with the map")
	check(not cleaned.has("night"), "(the hour is not)")
	var ps: Dictionary = Session._player_state() if Session.has_method("_player_state") else Session.state
	check(ps.get("stream", {}).has("minor"), "players' machines know the sites' records (for the 💬 window)")
