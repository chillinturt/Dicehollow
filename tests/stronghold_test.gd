extends Node
## Building IV (armory chat 28): strongholds. The DMG table as projects chartered through a town's leader; plans that fit
## (every kind, every way round); founding pays the builders; the stronghold rises in stages over the DMG's days (a third
## as fast while nobody is on the site); upkeep from a treasury the steward keeps; staff leave when it runs dry; a safe
## long rest inside (inn rule, the garrison keeps watch); wagons guarded; raids with the party there (the garrison turns
## out) and away (it holds or falls; damage, repairs); a building of the party's own claimed; Mighty Fortress and the
## Instant Fortress; running a business; saved games, the 🌍 Map, the road home, the talk window.
## Polls: both the DMG project and claimed pieces; raids at the town rate, a stronghold counted as a town; RAW away rule.
## Run: Godot --headless --path . res://tests/stronghold_test.tscn [-- <seed>]

const HOLD := preload("res://scripts/core/strongholds.gd")
const BLD := preload("res://scripts/core/building.gd")
const DAY := 14400

var errors := 0
var seed_n := 7
var eng: CombatEngine

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	var args := OS.get_cmdline_user_args()
	seed_n = int(args[0]) if args.size() > 0 else 7
	WorldSpec.test_dir = "user://worlds_stronghold_test"
	_plans()
	_tower()
	_claim()
	_mighty()
	_instant()
	_business()
	print("stronghold_test: %d errors (%d ms)" % [errors, Time.get_ticks_msec() - t0])
	print("FAILS: %d" % errors)
	get_tree().quit(1 if errors > 0 else 0)

# ================================================================ helpers

func _start(start := "wilds") -> void:
	Session.start_offline("DM", 20, 12)
	Session.add_character(CharacterStore.premades()[0], 1)
	var m := MapGenerator.generate({"terrain": "forest", "seed": seed_n, "w": 60, "h": 40, "adventure": true, "include_monsters": false, "light": "bright",
		"endless_max": 60, "world": WorldSpec.make("endless"), "adventure_start": start})
	Session.request({"type": "dm_load_map", "map": m})
	eng = Session.engine
	var cal: Dictionary = GameCalendar.ensure(Session.state)
	cal.events = false
	# A hundred days on site and more go by here: a lone hero without provisions would starve (PHB p.185), the run
	# would be over, and no raid comes after that. Food and water have their own test.
	cal.food = false
	Session.state.party_follow = false
	_clear_foes()

func _clear_foes() -> void:
	for c in Session.engine.all_combatants().duplicate():
		if str(c.get("team", "")) != "party":
			Session.state.combatants.erase(c.id)
	if Session.state.get("in_combat", false):
		Session.engine.end_combat()

func _hero() -> Dictionary:
	for c in Session.engine.all_combatants():
		if c.get("kind", "") == "pc":
			return c
	return {}

func _give(c: Dictionary, item: String, n := 1) -> void:
	Inventory.add(c, item, n)

func _act(c: Dictionary, aid: String) -> Dictionary:
	for a in eng.get_actions(c):
		if str(a.id) == aid:
			return a
	return {}

func _do(c: Dictionary, aid: String, p: Vector2i, picked := {}) -> bool:
	var a := _act(c, aid)
	if a.is_empty():
		return false
	a = a.duplicate(true)
	a.picked = picked
	return MapObjects.execute(eng, c, a, [], p)

func _wealth(c: Dictionary) -> int:
	return Inventory.wealth_cp(Inventory.coins(c))

func _local(wc: Vector2i) -> Vector2i:
	var st: Dictionary = Session.state.stream
	return wc - Vector2i(int(st.ox), int(st.oy))

func _wc(p: Vector2i) -> Vector2i:
	var st: Dictionary = Session.state.stream
	return p + Vector2i(int(st.ox), int(st.oy))

func _jump(wc: Vector2i) -> void:
	Session._stream_apply(MapStream.relocate(Session.engine, wc), [], true)
	_clear_foes()

func _log() -> String:
	return "\n".join(Session.state.get("log", []))

## A gate square g and a square b south of it, both open, where `kind` fits with its walls running north.
func _site_for(kind: String, town := Vector2i(-99999, -99999)) -> Array:
	var e := Session.engine
	var W := int(Session.state.w)
	var H := int(Session.state.h)
	for r in 30:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var g := Vector2i(W / 2 + dx, H / 2 + 8 + dy)
				var b := g + Vector2i(0, 1)
				if not e.in_bounds(b) or not e.in_bounds(g) or e.cell(b) != EngineBase.FLOOR or e.cell(g) != EngineBase.FLOOR or not MapObjects.at(Session.state, b).is_empty():
					continue
				var lay := HOLD.layout_from(kind, b, g)
				if HOLD.site_problem(e, kind, lay.plan, lay.nw, town) == "":
					return [g, b]
	return []

func _obj_at_wc(wc: Vector2i, k: String) -> Dictionary:
	var p := _local(wc)
	if not Session.engine.in_bounds(p):
		return {}
	for o in MapObjects.at(Session.state, p):
		if str(o.get("k", "")) == k:
			return o
	return {}

func _steward(h: Dictionary) -> Dictionary:
	for o in MapObjects.list(Session.state):
		if str(o.get("k", "")) == "hold_steward" and str(o.get("nid", "")) == "hs:" + str(h.id):
			return o
	return {}

func _days(n: float) -> void:
	Session.engine.pass_time(int(n * DAY))
	for line in HOLD.tick(Session.engine):
		Session.engine.log_line(line)

# ================================================================ plans

func _plans() -> void:
	print("== every kind's plan fits: buildings inside the walls, apart, their doors reachable from the gate, every way round")
	for kind in HOLD.KINDS:
		var d: Dictionary = HOLD.KINDS[kind]
		if int(d.w) <= 0:
			continue
		for side in ["south", "west", "north", "east"]:
			var p := HOLD.plan_facing(kind, side)
			var ok := true
			var why := ""
			var W := int(p.w)
			var H := int(p.h)
			var grid := PackedByteArray()
			grid.resize(W * H)
			for v in p.walls:
				grid[v.y * W + v.x] = EngineBase.WALL
			var doors: Array = []
			var rects: Array = []
			for b in p.blds:
				var r: Rect2i = b.r
				if r.position.x < 0 or r.position.y < 0 or r.end.x > W or r.end.y > H:
					ok = false
					why = "%s off the plan" % b.k
				if str(d.wall) != "" and (r.position.x < 1 or r.position.y < 1 or r.end.x > W - 1 or r.end.y > H - 1):
					ok = false
					why = "%s in the walls" % b.k
				for r2 in rects:
					if r.intersects(r2):
						ok = false
						why = "%s overlaps" % b.k
				rects.append(r)
				var sz := HOLD.bsize(str(b.k), str(b.size), str(b.side))
				if sz != r.size:
					ok = false
					why = "%s size %s vs %s" % [b.k, sz, r.size]
				var stp := DetailPaint.building_stamp({"k": b.k, "st": b.st, "q": [0, 0], "w": r.size.x, "h": r.size.y, "side": b.side, "sd": 5})
				for y in r.size.y:
					for x in r.size.x:
						grid[(r.position.y + y) * W + r.position.x + x] = int(stp.cells[y * r.size.x + x])
				for dq in stp.doors:
					var dp := r.position + Vector2i(int(dq.x), int(dq.y))
					grid[dp.y * W + dp.x] = EngineBase.FLOOR
					doors.append(dp)
			for q in [p.steward, p.store]:
				for r in rects:
					if (r as Rect2i).has_point(q):
						ok = false
						why = "steward or store inside a building"
			# Every building door is reachable from the gate (or the yard) over open squares.
			var start: Vector2i = p.gate if p.gate.x >= 0 else p.steward
			var seen := {start: true}
			var todo: Array = [start]
			while not todo.is_empty():
				var q: Vector2i = todo.pop_back()
				for dd in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var n: Vector2i = q + dd
					if n.x < 0 or n.y < 0 or n.x >= W or n.y >= H or seen.has(n) or grid[n.y * W + n.x] == EngineBase.WALL:
						continue
					seen[n] = true
					todo.append(n)
			for dp in doors:
				if not seen.has(dp):
					ok = false
					why = "a door at %s can't be reached" % dp
			if p.gate.x >= 0:
				var on_wall: bool = p.gate.x == 0 or p.gate.y == 0 or p.gate.x == W - 1 or p.gate.y == H - 1
				var gate_side: String = "south" if p.gate.y == H - 1 else ("north" if p.gate.y == 0 else ("west" if p.gate.x == 0 else "east"))
				if not on_wall or gate_side != side:
					ok = false
					why = "gate on the %s wall" % gate_side
			check(ok, "%s, gate %s: %d x %d, %d buildings%s" % [kind, side, W, H, p.blds.size(), "" if ok else " (%s)" % why])
	check(HOLD.KINDS.tower.gp == 15000 and HOLD.KINDS.tower.days == 100 and HOLD.KINDS.palace.gp == 500000 and HOLD.KINDS.palace.days == 1200 \
		and HOLD.KINDS.guildhall.days == 60 and HOLD.KINDS.keep.upkeep == 100 and HOLD.KINDS.keep.skilled == 50, "the DMG's costs, days and upkeep")
	check(HOLD.ORDER.size() == 9, "all nine kinds of the DMG table on the builders' list")
	check(is_equal_approx(HOLD.AWAY_RATE * 3.0, 1.0), "away from the site, a day is a third of a day's work (DMG: +3 days a day away)")

# ================================================================ a fortified tower, start to finish

func _tower() -> void:
	print("== a fortified tower: charter, founding, stages over the days, upkeep, rest, raids, repair, saves, map, road home")
	_start("wilds")
	var hero := _hero()
	var st: Dictionary = Session.state.stream
	check(_act(hero, "bld_hold").is_empty(), "no Found a Stronghold without a charter (quiet by default)")
	# A town's leader (stand-in: the leader of the first town) charters it.
	var leader := {"k": "npc", "role": "leader", "nid": "t3,0:leader:a", "name": "Mayor Test", "pos": hero.pos}
	check(HOLD.hire_problem(eng, hero, {"k": "npc", "role": "farmer"}, "tower") != "", "only a town's leader charters strongholds")
	check(HOLD.hire(eng, hero, leader, "tower") == "" and HOLD.charter(hero) == "tower", "the leader charters a fortified tower")
	check(not _act(hero, "bld_hold").is_empty(), "now Build › Found a Stronghold shows (in the ⛏ Build fold)")
	check(HotbarPlan.GROUPS.get("bld_hold", "") == "build", "it sits in the Build group")
	var site := _site_for("tower")
	check(not site.is_empty(), "a place in the wilds where a tower fits")
	if site.is_empty():
		Session.leave()
		return
	var g: Vector2i = site[0]
	var gate_wc := _wc(g)
	hero.pos = site[1]
	Inventory.coins(hero).gp = 100
	Session.state.log.clear()
	check(not _do(hero, "bld_hold", g), "not without the builders' fee")
	check(_log().contains("15,000 gp"), "the log names the fee")
	Inventory.coins(hero).gp = 20000
	var w0 := _wealth(hero)
	check(_do(hero, "bld_hold", g), "found it, its gate on the picked square")
	check(w0 - _wealth(hero) == 1500000, "15,000 gp paid up front")
	check(HOLD.charter(hero) == "", "the charter is used up")
	var hs := HOLD.list(Session.state)
	check(hs.size() == 1, "one stronghold on the books")
	if hs.is_empty():
		Session.leave()
		return
	var h: Dictionary = hs[0]
	check(int(h.stage) == 1 and not HOLD.finished(h), "stage 1: the site is cleared")
	check(Vector2i(int(h.gate[0]), int(h.gate[1])) == _wc(g), "the gate is where it was picked")
	check(HOLD.rect(h).has_point(_wc(g)) and not HOLD.rect(h).has_point(_wc(site[1])), "the walls run away from the founder")
	var fm := _steward(h)
	check(not fm.is_empty() and str(fm.get("title", "")) == "Foreman", "a foreman waits by the gate")
	# Stage 2 needs a third of 100 days on site.
	_days(30.0)
	check(int(h.stage) == 1 and absf(float(h.done) - 30.0) < 0.01, "30 days on site: 30 days of work, the walls not up yet")
	_days(4.0)
	check(int(h.stage) == 2, "past a third: the walls stand")
	var p := HOLD.plan_facing("tower", str(h.side))
	var wall_wc: Vector2i = HOLD.rect(h).position + p.walls[3]
	check(not _obj_at_wc(wall_wc, "wall_section").is_empty() and eng.cell(_local(wall_wc)) == EngineBase.WALL, "a stone wall section on the map")
	var lv := DetailPaint.layer_rec(DetailPaint.holder(st), DetailPaint.layer_of(st))
	check(lv.o.has(DetailPaint.key(DetailPaint.to_local(st, wall_wc))), "and kept with the world")
	# Away: a third of the pace (the DMG's +3 days a day away).
	var home_wc := _wc(hero.pos)
	_jump(home_wc + Vector2i(800, 0))
	check(not HOLD.on_site(eng, h), "the party is far away")
	var before := float(h.done)
	_days(30.0)
	check(absf(float(h.done) - before - 10.0) < 0.01, "30 days away: only 10 days of work")
	_jump(home_wc)
	hero = _hero()
	check(HOLD.on_site(eng, h), "back on the site")
	var left := float(h.need) - float(h.done)
	_days(left - 0.5)
	check(not HOLD.finished(h), "half a day short of 100 days of work: not finished")
	_days(0.6)
	check(HOLD.finished(h), "100 days of work: the tower is finished")
	check(_log().contains("is finished"), "the log says so")
	check((h.blds as Array).size() == 1, "its tower is a building of the world")
	var gate := _obj_at_wc(gate_wc, "iron_door")
	check(not gate.is_empty() and gate.get("built", false), "an iron gate the party has the key to")
	var stw := _steward(h)
	check(not stw.is_empty() and str(stw.get("title", "")) == "Steward", "a steward now")
	var store := _obj_at_wc(HOLD.rect(h).position + p.store, "stash")
	check(not store.is_empty() and MapObjects.is_storage(store), "a storehouse to keep loot in")
	check(not h.get("staffed", false), "no staff until the treasury pays them")
	# The steward: deposit, hire, upkeep.
	hero.pos = _local(HOLD.rect(h).position + p.steward) + Vector2i(1, 0)
	var acts: Array = Sites.actions(eng, hero, stw)
	check(acts.any(func(a): return str(a.id) == "dep1000") and acts.any(func(a): return str(a.id) == "hire"), "the steward offers deposits and hiring")
	Inventory.coins(hero).gp = 2000
	Session.request({"type": "site_use", "cid": hero.id, "npc": str(stw.nid), "act": "dep1000"})
	check(int(h.cp) == 100000, "1,000 gp into the treasury (through the host)")
	Session.request({"type": "site_use", "cid": hero.id, "npc": str(stw.nid), "act": "hire"})
	check(h.get("staffed", false) and int(h.skilled) == 10, "10 skilled hirelings hired (DMG: fortified tower)")
	check(HOLD.safe(h), "staffed and whole: a safe place")
	var cp0 := int(h.cp)
	_days(3.0)
	check(cp0 - int(h.cp) == 3 * 2500, "3 days of upkeep paid: 75 gp")
	# Rest: inn rule, inside the walls.
	st.rest = "inn"
	hero.pos = _local(HOLD.rect(h).position + p.steward) + Vector2i(1, 0)
	check(Adventure.rest_problem(eng, true) == "", "rests at inns only: the stronghold will do")
	check(not HOLD.party_home(eng).is_empty(), "the party is home")
	# A wagon inside the walls is guarded.
	check(HOLD.guarded(eng, hero.pos), "wagons and animals inside the walls are guarded from thieves")
	# A raid due during a long rest at home waits for morning, then the garrison turns out.
	var cal: Dictionary = GameCalendar.ensure(Session.state)
	cal.events = true
	cal.next_raid = int(Session.state.clock) + GameCalendar.HOUR * 3
	cal.next_boss = int(Session.state.clock) + DAY * 20
	cal.erase("raid")
	Session.state.log.clear()
	Session.request({"type": "adv_rest", "cid": hero.id, "long": true})
	check(_log().contains("keeps watch"), "the garrison keeps watch: the rest isn't cut short")
	check(not _log().contains("cut short"), "no cut-short rest")
	var guards: Array = eng.all_combatants().filter(func(c): return str(c.get("hold_guard", "")) == str(h.id))
	check(guards.size() > 0 and guards.size() <= HOLD.MUSTER, "after the rest the raid comes, and %d guards turn out" % guards.size())
	check(guards.all(func(c): return str(c.team) == "party" and c.get("ai", false)), "the guards fight on the party's side")
	check(Session.state.get("in_combat", false) and guards.any(func(c): return str(c.id) in Session.state.order), "the fight is on, the garrison in it")
	# The raid ends: one guard fell.
	for c in eng.all_combatants().duplicate():
		if str(c.get("team", "")) == "enemy":
			Session.state.combatants.erase(c.id)
	if not guards.is_empty():
		guards[0].hp = 0
		guards[0].dead = true
	Session.engine.end_combat()
	cal.events = false
	var sk := int(h.skilled)
	HOLD.tick(eng)
	check(eng.all_combatants().all(func(c): return str(c.get("hold_guard", "")) == ""), "the garrison goes back to its posts after the fight")
	check(int(h.skilled) == sk - 1, "a fallen guard is lost to the staff")
	# Raids with the party away: held or broken into.
	_jump(home_wc + Vector2i(800, 0))
	var picks := [{"mid": "orc", "count": 6}]
	var held := 0
	var broke := 0
	for i in 40:
		var hc := h.duplicate(true)
		hc.cp = 100000
		var rng := RandomNumberGenerator.new()
		rng.seed = i
		HOLD.raid_away(eng, hc, picks, rng)
		if bool(hc.last_raid.held):
			held += 1
		else:
			broke += 1
			if int(hc.damage) <= 0 or int(hc.cp) >= 100000:
				check(false, "a breach takes coin and does damage")
	check(held > 0 and broke > 0, "away, the garrison sometimes holds (%d) and sometimes falls (%d)" % [held, broke])
	var bare := h.duplicate(true)
	bare.staffed = false
	check(HOLD.defence(eng, bare) < HOLD.defence(eng, h), "an unstaffed stronghold defends worse")
	# Through the calendar: a raid aimed at the stronghold while the party is away.
	cal.events = true
	cal.raid = {"warned": true, "theme": "orcs", "name": "Orc raiders", "hold": str(h.id), "land": "forest", "warn": "x", "arrive": "y"}
	cal.next_raid = int(Session.state.clock)
	cal.next_boss = int(Session.state.clock) + DAY * 20
	var r: Dictionary = GameCalendar.tick(eng)
	check(r.spawn.is_empty() and "\n".join(r.lines).contains("Word from"), "a raid on the stronghold with the party away: word comes, no fight here")
	check(not cal.has("raid") and int(cal.next_raid) > int(Session.state.clock), "and the next raid is planned")
	cal.events = false
	# Raid aim: sometimes the party, sometimes the stronghold.
	var aimed := 0
	for i in 40:
		var ev := {"name": "Wolves"}
		var rng2 := RandomNumberGenerator.new()
		rng2.seed = 100 + i
		HOLD.raid_aim(eng, ev, rng2)
		if ev.has("hold"):
			aimed += 1
	check(aimed > 5 and aimed < 35, "warned raids go for the stronghold about half the time with one stronghold (%d of 40)" % aimed)
	# Damage and repairs.
	h.damage = 20000
	check(not HOLD.safe(h), "damaged: not safe until repaired")
	_jump(home_wc)
	hero = _hero()
	stw = _steward(h)
	hero.pos = _local(HOLD.rect(h).position + p.steward) + Vector2i(1, 0)
	Session.request({"type": "site_use", "cid": hero.id, "npc": str(stw.nid), "act": "repair"})
	check(int(h.repair_at) > 0, "the steward sets masons to work")
	_days(float(HOLD.repair_days(h)) + 0.1)
	check(int(h.damage) == 0 and HOLD.safe(h), "repaired: safe again")
	# The treasury runs dry: the staff leave.
	Session.request({"type": "site_use", "cid": hero.id, "npc": str(stw.nid), "act": "wdall"})
	check(int(h.cp) == 0, "the treasury emptied")
	_days(1.2)
	check(not h.get("staffed", false), "no upkeep: the staff leave")
	check(not HOLD.safe(h), "and it isn't a safe rest without them")
	# Saved games, the 🌍 Map, the road home.
	var clean := MapStream.clean(Session.map_snapshot().stream)
	check(clean.get("holds", {}).has(str(h.id)) and int(clean.holds[str(h.id)].stage) == 3, "a saved game keeps the stronghold")
	var wm := Session.world_map_view()
	check(wm.get("holds", []).size() == 1 and str(wm.holds[0].name) == str(h.name), "the 🌍 Map shows it")
	_jump(home_wc + Vector2i(300, 0))
	var opts := HOLD.travel_options(eng)
	check(opts.size() == 1 and str(opts[0].key) == "hold:" + str(h.id), "the road-travel menu offers the way home")
	# Walk away, come back: the walls are still there (streamed from the world).
	_jump(home_wc)
	check(eng.cell(_local(wall_wc)) == EngineBase.WALL and not _obj_at_wc(wall_wc, "wall_section").is_empty(), "the walls come back with the ground")
	check(not _steward(h).is_empty(), "so does the steward")
	# The talk window: a leader's builders, the steward's options.
	var lo := {"k": "npc", "role": "leader", "nid": "t3,0:leader:a", "name": "Mayor Test", "title": "Mayor", "pos": hero.pos}
	var tp := TalkPanel.new(func(): return hero, func(): return lo)
	add_child(tp)
	tp.refresh(true)
	var sec := tp.find_child("HoldSection", true, false)
	check(sec != null and tp.find_child("Hold_keep", true, false) != null, "a leader's talk window lists the strongholds to build")
	tp.queue_free()
	Session.leave()

# ================================================================ claiming the party's own building (poll)

func _claim() -> void:
	print("== a hut of the party's own, claimed as a stronghold (a lodge)")
	_start("wilds")
	var hero := _hero()
	_give(hero, "carpenters_tools")
	hero.tools = ["carpenters_tools"]
	Inventory.coins(hero).gp = 500
	var site := _site_for("tower")
	if site.is_empty():
		check(false, "open ground for a hut")
		Session.leave()
		return
	var m := _open3(site[0] + Vector2i(0, -4))
	hero.pos = m
	check(_act(hero, "bld_claim").is_empty(), "out in the open: nothing to claim")
	BLD.build_hut(eng, hero, m, "south")
	check(not _act(hero, "bld_claim").is_empty(), "inside a hut with a door: Claim as Stronghold")
	check(_do(hero, "bld_claim", m), "claim it")
	var hs := HOLD.list(Session.state)
	check(hs.size() == 1 and str(hs[0].kind) == "lodge" and HOLD.finished(hs[0]), "a lodge (upkeep 1 gp a day)")
	if hs.is_empty():
		Session.leave()
		return
	var h: Dictionary = hs[0]
	var stw := _steward(h)
	check(not stw.is_empty(), "a steward inside")
	check(HOLD.claim_problem(eng, hero) != "", "it can't be claimed twice")
	Session.leave()

## The middle of a (2n+1) square block of open, empty ground near p.
func _open_n(near: Vector2i, n: int) -> Vector2i:
	var e := Session.engine
	for r in 30:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var m := near + Vector2i(dx, dy)
				var ok := true
				for yy in range(-n, n + 1):
					for xx in range(-n, n + 1):
						var q := m + Vector2i(xx, yy)
						if not e.in_bounds(q) or e.cell(q) != EngineBase.FLOOR or not MapObjects.at(Session.state, q).is_empty() or not e.creature_at(q).is_empty():
							ok = false
				if ok:
					return m
	return near

## The middle of a 3x3 block of open, empty ground near p.
func _open3(near: Vector2i) -> Vector2i:
	var e := Session.engine
	for r in 30:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var m := near + Vector2i(dx, dy)
				var ok := true
				for yy in range(-1, 2):
					for xx in range(-1, 2):
						var q := m + Vector2i(xx, yy)
						if not e.in_bounds(q) or e.cell(q) != EngineBase.FLOOR or not MapObjects.at(Session.state, q).is_empty() or MapObjects.BRK.town_at(e, q) != Adventure.NO_TOWN:
							ok = false
				if ok:
					return m
	return near

# ================================================================ Mighty Fortress

func _mighty() -> void:
	print("== Mighty Fortress: a stone fortress at once, for 7 days; renewed; a year makes it permanent")
	_start("wilds")
	var hero := _hero()
	var site := _site_for("mighty")
	if site.is_empty():
		check(false, "room for a fortress")
		Session.leave()
		return
	var p := HOLD.plan("mighty")
	var at: Vector2i = site[0] + Vector2i(0, -(int(p.h) - 1 - int(p.h) / 2))
	hero.pos = site[1]
	Session.state.log.clear()
	check(HOLD.cast_mighty(eng, hero, at), "cast it")
	if HOLD.list(Session.state).is_empty():
		print("    (", _log(), ")")
	var hs := HOLD.list(Session.state)
	check(hs.size() == 1 and str(hs[0].kind) == "mighty" and HOLD.finished(hs[0]), "it rises at once, finished")
	if hs.is_empty():
		Session.leave()
		return
	var h: Dictionary = hs[0]
	check((h.blds as Array).size() == 5, "four towers and a keep")
	check(HOLD.safe(h), "kept by its servants: safe")
	_days(6.0)
	check(HOLD.cast_mighty(eng, hero, at) and int(h.casts) == 2, "cast again on day 6: renewed")
	_days(6.0)
	check(not HOLD.list(Session.state).is_empty(), "still there on day 12")
	var wall_wc: Vector2i = HOLD.rect(h).position + p.walls[2]
	check(eng.cell(_local(wall_wc)) == EngineBase.WALL, "its walls stand")
	_days(1.5)
	check(HOLD.list(Session.state).is_empty(), "7 days after the last casting it fades")
	check(eng.cell(_local(wall_wc)) != EngineBase.WALL or MapObjects.at(Session.state, _local(wall_wc)).is_empty(), "and its walls are gone")
	var lv := DetailPaint.layer_rec(DetailPaint.holder(Session.state.stream), "surface")
	check(lv.is_empty() or not lv.get("o", {}).has(DetailPaint.key(DetailPaint.to_local(Session.state.stream, wall_wc))), "from the world too")
	Session.state.log.clear()
	check(HOLD.cast_mighty(eng, hero, at), "cast once more")
	if HOLD.list(Session.state).is_empty():
		print("    (", _log(), ")")
		Session.leave()
		return
	var h2: Dictionary = HOLD.list(Session.state)[0]
	h2.casts = HOLD.MIGHTY_CASTS - 1
	HOLD.cast_mighty(eng, hero, at)
	check(int(h2.until) == 0, "the 52nd casting makes it permanent")
	_days(10.0)
	check(not HOLD.list(Session.state).is_empty(), "and it stays")
	check(str(Data.spell("mighty_fortress").get("combat", {}).get("special", "")) == "mighty_fortress", "the spell is castable (special mighty_fortress)")
	Session.leave()
	_mighty_spell()

func _mighty_spell() -> void:
	print("== Mighty Fortress cast through the spell itself")
	_start("wilds")
	var site := _site_for("mighty")
	if site.is_empty():
		check(false, "room for a fortress")
		Session.leave()
		return
	var p := HOLD.plan("mighty")
	var at: Vector2i = site[0] + Vector2i(0, -(int(p.h) - 1 - int(p.h) / 2))
	var ch = Rules.new_character()
	ch.merge({"name": "Archmage", "race": "human", "background": "sage", "base_scores": {"str": 8, "dex": 14, "con": 14, "int": 20, "wis": 12, "cha": 10},
		"classes": [{"id": "wizard", "level": 17, "subclass": "evocation"}],
		"spells": {"wizard": ["mighty_fortress"]}, "equipment": {"armor": "", "shield": false, "weapons": ["quarterstaff"]}}, true)
	var wiz = CombatantFactory.from_character(eng.new_id("p"), ch, 1)
	wiz.pos = site[1]
	wiz.team = "party"
	eng.s.combatants[wiz.id] = wiz
	Inventory.give_coins(wiz, {"gp": 600})
	eng.begin_turn(wiz)
	# first with the party standing inside: refused before anything is spent
	var nw: Vector2i = at - Vector2i(int(p.w) / 2, int(p.h) / 2)
	var hero := _hero()
	hero.pos = at
	var slots_before := str(wiz.get("slots", {}))
	Session.state.log.clear()
	eng.execute(wiz.id, "sp:mighty_fortress", {"cell": at})
	check(HOLD.list(Session.state).is_empty(), "with someone in the way (or out of sight) it is refused")
	check(Inventory.wealth_cp(Inventory.coins(wiz)) == 60000 and str(wiz.get("slots", {})) == slots_before, "before the slot or the 500 gp are spent")
	# then with the party out of the way and a clear view (trees inside the footprint felled)
	var k := 1
	for o in eng.all_combatants():
		if o.get("kind", "") == "pc" and o.id != wiz.id:
			o.pos = site[1] + Vector2i(k, 1)
			k += 1
	for y in range(-1, int(p.h) + 1):
		for x in range(-1, int(p.w) + 1):
			var q := nw + Vector2i(x, y)
			if eng.in_bounds(q) and eng.cell(q) != EngineBase.FLOOR:
				eng.set_cell(q, EngineBase.FLOOR)
	eng.begin_turn(wiz)
	Session.state.log.clear()
	eng.execute(wiz.id, "sp:mighty_fortress", {"cell": at})
	var hs := HOLD.list(Session.state)
	if hs.is_empty():
		print("    (", _log(), ")")
	check(hs.size() == 1 and str(hs[0].kind) == "mighty", "casting the spell raises the fortress")
	check(Inventory.wealth_cp(Inventory.coins(wiz)) == 10000, "and uses up the 500 gp of materials")
	Session.leave()

# ================================================================ the Instant Fortress

func _instant() -> void:
	print("== an Instant Fortress counts as a stronghold while it stands")
	_start("wilds")
	var hero := _hero()
	var e: Dictionary = Inventory.add(hero, "instant_fortress", 1)
	var site := _site_for("tower")
	if site.is_empty() or e.is_empty():
		check(false, "room and the cube")
		Session.leave()
		return
	var at := _open_n(site[0] + Vector2i(0, -4), 3)
	hero.pos = at + Vector2i(-2, -2)
	check(Inventory.WT._raise_fortress(eng, hero, e, at), "the fortress springs up")
	var hs := HOLD.list(Session.state)
	check(hs.size() == 1 and str(hs[0].kind) == "instant", "a stronghold while it stands")
	hero.pos = at + Vector2i(1, 1)
	check(not HOLD.party_home(eng).is_empty(), "inside it the party is home: a safe rest")
	Inventory.WT._fold_fortress(eng, e)
	check(HOLD.list(Session.state).is_empty(), "folded back up: gone")
	Session.leave()

# ================================================================ running a business

func _business() -> void:
	print("== a trading post run as a business (DMG Running a Business)")
	_start("wilds")
	var hero := _hero()
	var site := _site_for("trading_post")
	if site.is_empty():
		check(false, "room for a trading post")
		Session.leave()
		return
	var lay := HOLD.layout_from("trading_post", site[1], site[0])
	var h := HOLD.make(eng, "trading_post", lay.nw, lay.plan, lay.side, hero)
	HOLD.advance(eng, h, 3)
	check(HOLD.finished(h) and (h.blds as Array).size() == 3, "a trading post (store, stable, house)")
	h.cp = 100000
	h.staffed = true
	h.skilled = 4
	h.untrained = 2
	h.pay_at = int(Session.state.clock) + DAY
	var cp0 := int(h.cp)
	var res := HOLD.run_business(eng, hero, h, 95)
	check(int(res.get("profit", 0)) > 0, "a good tenday (d100 95 + 10): it covers its upkeep and makes a profit")
	check(int(h.cp) == cp0 - 10 * 1000 + int(res.back) + int(res.profit) and int(res.back) == 10000, "upkeep paid, then paid back, plus the profit")
	var cp1 := int(h.cp)
	var res2 := HOLD.run_business(eng, hero, h, 5)
	check(int(res2.back) == -5000 and int(h.cp) == cp1 - 10000 - 5000, "a bad one (5 + 10): it costs half its upkeep again")
	var stw := _steward(h)
	check(not stw.is_empty() and Sites.actions(eng, hero, stw).any(func(a): return str(a.id) == "business"), "the steward offers it")
	Session.leave()
