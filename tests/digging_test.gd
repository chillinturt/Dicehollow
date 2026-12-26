extends Node
## Building II (armory chat 26): digging and earthworks. Dig and fill a square, trenches give cover, a covered pit
## catches a monster (and climbing out costs movement), Mold Earth digs as an action, the other shaping spells change
## the same squares, a tunnel through a wall persists through streaming and reloads, a town notices tunnellers who
## fail a group Stealth check, a buried cache survives a reload and comes back up, sites hide caches, a shaft dug
## SHAFT_FT down breaks into the Upper Underdark, and the Build entry stays out of sight unless you carry a tool.
## Polls: 1 hour a cube of earth (shovel), 4 hours stone (miner's pick), helpers divide the time; a long shaft
## reaches the Underdark; tunnels under town walls need a group Stealth check.
## Run: Godot --headless --path . res://tests/digging_test.tscn [-- <seed>]

const WalkSpot = preload("res://tests/helpers/walk_spot.gd")
const DIG := preload("res://scripts/core/digging.gd")
const BRK := preload("res://scripts/core/breakable.gd")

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
	WorldSpec.test_dir = "user://worlds_digging_test"
	_ground()
	_build_entry()
	_dig_and_fill()
	_trench_cover()
	_pit_trap()
	_spells()
	_tunnels()
	_lasting()
	_town_tunnel()
	_caches()
	_site_caches()
	_shaft()
	print("digging_test: %d errors (%d ms)" % [errors, Time.get_ticks_msec() - t0])
	print("FAILS: %d" % errors)
	get_tree().quit(1 if errors > 0 else 0)

# ================================================================ helpers

func _board(w := 16, h := 10, theme := "forest") -> Dictionary:
	var st := EngineBase.new_state(w, h)
	st.theme = theme
	eng = CombatEngine.new(st)
	return st

func _pc(pos: Vector2i, idx := 0) -> Dictionary:
	var c = CombatantFactory.from_character(eng.new_id("p"), CharacterStore.premades()[idx], 1)
	c.pos = pos
	c.team = "party"
	eng.s.combatants[c.id] = c
	return c

func _char(level: int, spells: Array) -> Dictionary:
	var ch = Rules.new_character()
	ch.merge({"name": "Druid", "race": "human", "background": "sage", "base_scores": {"str": 8, "dex": 14, "con": 14, "int": 18, "wis": 16, "cha": 10},
		"classes": [{"id": "wizard", "level": level, "subclass": "evocation"}],
		"spells": {"wizard": spells}, "equipment": {"armor": "", "shield": false, "weapons": ["quarterstaff"]}}, true)
	return ch

func _add(ch: Dictionary, pos: Vector2i) -> Dictionary:
	var c = CombatantFactory.from_character(eng.new_id("p"), ch, 1)
	c.pos = pos
	c.team = "party"
	eng.s.combatants[c.id] = c
	return c

func _mon(mid: String, pos: Vector2i) -> Dictionary:
	var m = CombatantFactory.from_monster(eng.new_id("m"), mid)
	m.pos = pos
	m.team = "enemy"
	eng.s.combatants[m.id] = m
	return m

func _give(c: Dictionary, item: String) -> void:
	if not Inventory.has_item(c, item):
		Inventory.add(c, item, 1)

func _take(c: Dictionary, item: String) -> void:
	for e in Inventory.list(c).duplicate():
		if str(e.get("id", "")) == item:
			Inventory.list(c).erase(e)

func _act(c: Dictionary, aid: String) -> Dictionary:
	for a in eng.get_actions(c):
		if str(a.id) == aid:
			return a
	return {}

func _dig(c: Dictionary, aid: String, p: Vector2i) -> bool:
	return MapObjects.execute(eng, c, _act(c, aid), [], p)

func _has_prop(s: Dictionary, p: Vector2i, k: String) -> bool:
	return s.get("props", []).any(func(pr): return str(pr.k) == k and int(pr.x) == p.x and int(pr.y) == p.y)

# ================================================================ the ground

func _ground() -> void:
	print("== what a tool can dig")
	var st := _board(12, 8, "forest")
	check(DIG.soil_at(eng, Vector2i(3, 3)) == "earth", "forest floor is earth")
	st.theme = "cave"
	check(DIG.soil_at(eng, Vector2i(3, 3)) == "stone", "a cave floor is stone")
	st.theme = "forest"
	var g := PackedByteArray()
	g.resize(12 * 8)
	g[3 * 12 + 3] = MapGenerator.G_PLANK
	g[3 * 12 + 4] = MapGenerator.G_COBBLE
	g[3 * 12 + 5] = MapGenerator.G_SAND
	st.ground = g
	check(DIG.soil_at(eng, Vector2i(3, 3)) == "", "a plank floor can't be dug")
	check(DIG.soil_at(eng, Vector2i(4, 3)) == "stone", "cobbles take a pick")
	check(DIG.soil_at(eng, Vector2i(5, 3)) == "earth", "sand takes a shovel")
	check(DIG.tool_works("shovel", "earth") and not DIG.tool_works("shovel", "stone"), "a shovel works earth only")
	check(DIG.tool_works("pick_miners", "stone") and DIG.tool_works("pick_miners", "earth"), "a miner's pick works stone (and earth)")
	check(DIG.layer_at("earth", 5) == "earth" and DIG.layer_at("earth", 10) == "stone", "below %d ft of earth lies stone" % DIG.SOIL_FT)
	check(BRK.MATS.has("earth") and int(BRK.MATS.earth.ac) == 11, "earth banks are a wall material now (AC 11)")

# ================================================================ quiet by default

func _build_entry() -> void:
	print("== the Build entry: only with a digging tool, and in the More fold")
	_board(14, 8, "forest")
	var hero := _pc(Vector2i(5, 4))
	_take(hero, "shovel")
	_take(hero, "pick_miners")
	var ids: Array = eng.get_actions(hero).map(func(a): return str(a.id))
	check(not ids.any(func(i): return str(i).begins_with("bld_")), "no digging verbs without a shovel or a pick")
	var plan0 := HotbarPlan.build(eng.get_actions(hero), "all", false, false)
	check(not (plan0.main + plan0.more).any(func(e): return str(e.id) == "build"), "and no Build button at all")
	_give(hero, "shovel")
	var acts: Array = eng.get_actions(hero)
	var dig := _act(hero, "bld_dig")
	check(not dig.is_empty() and dig.get("more", false) and dig.enabled, "a shovel brings Dig (in the More fold)")
	check(not _act(hero, "bld_fill").is_empty() and not _act(hero, "bld_cover").is_empty() and not _act(hero, "bld_bury").is_empty(), "with Fill In, Cover Pit and Bury Cache")
	check(_act(hero, "bld_shaft").is_empty(), "no shaft on a map with no Underdark below")
	var plan := HotbarPlan.build(acts, "all", false, false)
	var build: Array = plan.more.filter(func(e): return str(e.id) == "build")
	check(build.size() == 1 and not plan.main.any(func(e): return str(e.id).begins_with("bld")), "one ⛏ Build entry, under More (nothing new on the bar)")
	check(build.size() == 1 and build[0].choose and str(build[0].a.name).contains("Build"), "pressing it asks which verb")
	check(build.size() == 1 and HotbarPlan.variant_label(build[0], dig).begins_with("Dig"), "labelled for the question")
	# In a fight: an hour's work can't be done.
	var gob := _mon("goblin", Vector2i(12, 7))
	eng.start_combat()
	dig = _act(hero, "bld_dig")
	check(not dig.enabled and str(dig.reason).contains("not in a fight"), "in a fight the verbs are greyed out")
	eng.end_combat()
	eng.s.changeable = false
	dig = _act(hero, "bld_dig")
	check(not dig.enabled and str(dig.reason).contains("Changeable world"), "with Changeable world off they're greyed out too")
	eng.s.changeable = true
	gob.dead = true

# ================================================================ dig and fill

func _dig_and_fill() -> void:
	print("== dig and fill a square (1 hour a cube of earth, 4 hours stone)")
	var st := _board(16, 10, "forest")
	var hero := _pc(Vector2i(5, 5))
	_take(hero, "pick_miners")
	_give(hero, "shovel")
	var p := Vector2i(6, 5)
	var c0 := int(st.get("clock", 0))
	check(_dig(hero, "bld_dig", p), "Dig on the square next to the hero")
	check(int(st.clock) - c0 == DIG.CUBE_EARTH, "a cube of earth took an hour (%d rounds)" % (int(st.clock) - c0))
	var o := DIG.dug_at(st, p)
	check(not o.is_empty() and int(o.depth) == 5 and eng.cell(p) == EngineBase.DIFFICULT, "a trench 5 ft deep: difficult terrain")
	check(MapObjects.name_of(o) == "Trench", "named a trench")
	_dig(hero, "bld_dig", p)
	check(int(o.depth) == 10 and eng.cell(p) == EngineBase.PIT and MapObjects.name_of(o) == "Pit (10 ft)", "dug again: a pit 10 ft deep")
	check(eng.blocks_move(p), "a pit blocks walking (you'd fall in)")
	var c1 := int(st.clock)
	check(not _dig(hero, "bld_dig", p) and int(o.depth) == 10 and int(st.clock) == c1, "below 10 ft is stone: a shovel can't dig it (no time spent)")
	_give(hero, "pick_miners")
	_dig(hero, "bld_dig", p)
	check(int(o.depth) == 15 and int(st.clock) - c1 == DIG.CUBE_STONE, "a miner's pick digs the stone: 4 hours (%d rounds)" % (int(st.clock) - c1))
	# A helper with a shovel halves earth work (but can't help with the stone).
	var mate := _pc(Vector2i(5, 6), 1)
	_take(mate, "pick_miners")
	_give(mate, "shovel")
	check(DIG.helpers(eng, hero, p, "earth").size() == 2 and DIG.helpers(eng, hero, p, "stone").size() == 1, "a helper with a shovel counts for earth, not stone")
	var c2 := int(st.clock)
	check(_dig(hero, "bld_fill", p), "Fill In")
	check(int(st.clock) - c2 == DIG.CUBE_EARTH * 3 / 2, "three cubes of earth with two diggers: 1.5 hours (%d rounds)" % (int(st.clock) - c2))
	check(DIG.dug_at(st, p).is_empty() and eng.cell(p) == EngineBase.FLOOR, "the pit is filled: level ground")
	check(_has_prop(st, p, "dug_earth"), "fresh earth drawn where it was")
	check(not _dig(hero, "bld_dig", hero.pos), "nobody digs the square they stand on")

# ================================================================ cover

func _trench_cover() -> void:
	print("== a trench is half cover from anyone not beside it")
	var st := _board(16, 10, "forest")
	var hero := _pc(Vector2i(5, 5))
	_give(hero, "shovel")
	_dig(hero, "bld_dig", Vector2i(6, 5))
	hero.pos = Vector2i(6, 5)
	var far := _mon("goblin", Vector2i(13, 5))
	var near := _mon("goblin", Vector2i(7, 5))
	check(eng.wall_cover(far, hero) == 2, "+2 against the goblin across the field")
	check(eng.wall_cover(near, hero) == 0, "none against the goblin beside the trench")
	var o := DIG.dug_at(st, Vector2i(6, 5))
	o.depth = 10
	DIG.setup(o)
	check(eng.wall_cover(far, hero) == 0, "a pit is no trench (no cover rule for it)")
	o.depth = 5
	DIG.setup(o)
	# Both in trenches: no cover between them.
	hero.pos = Vector2i(5, 5)
	_dig(hero, "bld_dig", Vector2i(5, 4))
	far.pos = Vector2i(5, 4)
	hero.pos = Vector2i(6, 5)
	far.pos = Vector2i(13, 5)
	check(eng.wall_cover(far, hero) == 2, "still +2 (sanity)")

# ================================================================ a covered pit catches a monster

func _pit_trap() -> void:
	print("== a covered pit catches a monster, and climbing out costs movement")
	var st := _board(18, 9, "forest")
	var hero := _pc(Vector2i(4, 4))
	_give(hero, "pick_miners")
	var p := Vector2i(5, 4)
	_dig(hero, "bld_dig", p)
	_dig(hero, "bld_dig", p)
	check(DIG.depth_at(st, p) == 10, "a 10-ft pit dug")
	hero.skills = {"survival": 12}
	check(_dig(hero, "bld_cover", p), "Cover Pit")
	var tr := MapObjects.trap_at(st, p)
	check(not tr.is_empty() and int(tr.fall) == 10 and tr.get("any", false) and str(tr.get("safe_team", "")) == "party", "a hidden pit trap: catches anyone but the party")
	check(eng.cell(p) == EngineBase.FLOOR and DIG.dug_at(st, p).is_empty(), "the lid is solid ground to look at")
	check(int(tr.spot) >= 10 and tr.get("found", false), "the party knows where it is (spot DC %d)" % int(tr.spot))
	check(not MapObjects.catches(eng, tr, hero), "the party walks over it safely")
	var gob := _mon("orc", Vector2i(10, 4))
	check(not MapObjects.avoids(eng, gob, p), "a monster knows nothing of it")
	hero.pos = Vector2i(2, 2)
	gob.pos = Vector2i(6, 4)
	eng.move(gob, Vector2i(4, 4))
	check(gob.pos == p, "the orc walking over it stops in the pit")
	check(eng.cell(p) == EngineBase.PIT and not tr.get("armed", true), "the lid gave way: an open pit")
	check("\n".join(st.log).contains("falls 10 ft"), "the orc fell 10 ft (1d6, PHB)")
	# Climbing out: 2 ft of movement a foot (10 ft deep: 15 ft extra on the first step).
	eng.remove_effects_where(gob, func(e): return e.get("cond", "") == "prone")
	check(DIG.climb_cost(eng, gob) == 15, "climbing out of 10 ft costs 15 ft extra (%d)" % DIG.climb_cost(eng, gob))
	var reach := eng.reachable(gob, 30)
	check(reach.has(Vector2i(6, 4)) and int(reach[Vector2i(6, 4)].cost) == 20, "the first step out costs 20 ft (%s)" % str(reach.get(Vector2i(6, 4), {}).get("cost", "-")))
	check(not reach.has(Vector2i(9, 4)), "so the orc can't get far this turn")
	# A deep pit takes the whole move.
	tr.fall = 40
	check(DIG.climb_cost(eng, gob) == eng.eff_speed(gob) - 5, "a 40-ft pit takes the whole move to climb out")
	tr.fall = 10
	# The party can cover it again.
	gob.pos = Vector2i(12, 7)
	hero.pos = Vector2i(4, 4)
	check(not DIG.spot_info(eng, hero, "bld_cover", p).is_empty(), "a sprung pit can be covered again")
	check(not DIG.spot_info(eng, hero, "bld_fill", p).is_empty(), "or filled in")

# ================================================================ shaping spells

func _spells() -> void:
	print("== shaping spells: Mold Earth, Move Earth, Stone Shape, Transmute Rock, Shape Water, Passwall")
	var st := _board(30, 16, "forest")
	var wiz := _add(_char(17, ["mold_earth", "shape_water", "stone_shape", "passwall", "transmute_rock", "move_earth"]), Vector2i(4, 8))
	var gob := _mon("goblin", Vector2i(28, 15))
	eng.start_combat()
	eng.s.turn = eng.s.order.find(wiz.id)
	eng.begin_turn(wiz)
	var me := _act(wiz, "sp:mold_earth")
	check(not me.is_empty() and str(me.get("choice_key", "")) == "mode" and me.choices.size() == 3, "Mold Earth asks what to do with the earth")
	var p := Vector2i(7, 8)
	eng.execute(wiz.id, "sp:mold_earth", {"cell": p, "opts": {"mode": "dig"}})
	check(DIG.depth_at(st, p) == 5 and eng.cell(p) == EngineBase.DIFFICULT, "Mold Earth digs a trench as an action")
	check(not wiz.turn.get("action", true), "spending the action")
	eng.begin_turn(wiz)
	eng.execute(wiz.id, "sp:mold_earth", {"cell": p, "opts": {"mode": "dig"}})
	check(DIG.depth_at(st, p) == 10, "again: 10 ft")
	eng.begin_turn(wiz)
	eng.execute(wiz.id, "sp:mold_earth", {"cell": p, "opts": {"mode": "dig"}})
	check(DIG.depth_at(st, p) == 10, "but it moves loose earth only (no stone below 10 ft)")
	eng.begin_turn(wiz)
	eng.execute(wiz.id, "sp:mold_earth", {"cell": p, "opts": {"mode": "fill"}})
	check(DIG.depth_at(st, p) == 5, "Fill pours 5 ft back")
	var q := Vector2i(6, 10)
	eng.begin_turn(wiz)
	eng.execute(wiz.id, "sp:mold_earth", {"cell": q, "opts": {"mode": "rough"}})
	check(eng.cell(q) == EngineBase.DIFFICULT, "rough earth: difficult terrain")
	eng.end_combat()
	eng.pass_time(DIG.SPELL_HOUR + 1)
	check(eng.cell(q) == EngineBase.FLOOR and st.get("temp_cells", []).is_empty(), "smooth again after an hour")
	# Move Earth: trench a 40-ft square.
	wiz.pos = Vector2i(4, 8)
	wiz.slots = {"1": 4, "2": 3, "3": 3, "4": 3, "5": 2, "6": 1, "7": 1, "8": 1, "9": 1}
	eng.execute(wiz.id, "sp:move_earth", {"cell": Vector2i(20, 8), "slot": 6, "opts": {"mode": "trench"}})
	var n := 0
	for y in range(4, 12):
		for x in range(16, 24):
			if DIG.depth_at(st, Vector2i(x, y)) == 5:
				n += 1
	check(n >= 50, "Move Earth trenches a 40-ft square (%d squares)" % n)
	wiz.slots["6"] = 1
	eng.execute(wiz.id, "sp:move_earth", {"cell": Vector2i(20, 8), "slot": 6, "opts": {"mode": "fill"}})
	check(DIG.depth_at(st, Vector2i(20, 8)) == 0 and eng.cell(Vector2i(20, 8)) == EngineBase.FLOOR, "and fills it again")
	# Stone Shape, in a cave: a passage, a wall.
	st = _board(20, 12, "cave")
	for y in 12:
		for x in range(10, 14):
			eng.set_cell(Vector2i(x, y), EngineBase.WALL)
	wiz = _add(_char(17, ["stone_shape", "passwall", "transmute_rock", "shape_water"]), Vector2i(9, 5))
	eng.execute(wiz.id, "sp:stone_shape", {"cell": Vector2i(10, 5), "slot": 4, "opts": {"mode": "passage"}})
	check(eng.cell(Vector2i(10, 5)) == EngineBase.FLOOR and _has_prop(st, Vector2i(10, 5), "scree"), "Stone Shape opens a passage in the rock")
	eng.execute(wiz.id, "sp:stone_shape", {"cell": Vector2i(8, 5), "slot": 4, "opts": {"mode": "wall"}})
	var w := {}
	for o in MapObjects.at(st, Vector2i(8, 5)):
		if BRK.is_section(o):
			w = o
	check(eng.cell(Vector2i(8, 5)) == EngineBase.WALL and str(w.get("mat", "")) == "stone", "and raises a stone wall")
	# Passwall: 20 ft deep for an hour, then it closes and pushes out whoever is inside.
	wiz.pos = Vector2i(9, 7)
	eng.execute(wiz.id, "sp:passwall", {"cell": Vector2i(10, 7), "slot": 5})
	var open := 0
	for x in range(10, 14):
		if eng.cell(Vector2i(x, 7)) == EngineBase.FLOOR:
			open += 1
	check(open == 4, "Passwall opens 20 ft through the wall (%d squares)" % open)
	var bat := _mon("goblin", Vector2i(12, 7))
	eng.pass_time(DIG.SPELL_HOUR + 1)
	check(eng.cell(Vector2i(12, 7)) == EngineBase.WALL and eng.cell(Vector2i(10, 7)) == EngineBase.WALL, "an hour later the wall is whole again")
	check(eng.cell(bat.pos) != EngineBase.WALL and bat.pos != Vector2i(12, 7), "the goblin inside was pushed out (%s)" % str(bat.pos))
	# Transmute Rock: rock to mud, mud to rock.
	var vic := _mon("goblin", Vector2i(4, 4))
	vic.saves = {"str": -30}
	eng.execute(wiz.id, "sp:transmute_rock", {"cell": Vector2i(4, 4), "slot": 5, "opts": {"mode": "mud"}})
	check(eng.cell(Vector2i(4, 4)) == EngineBase.DIFFICULT and _has_prop(st, Vector2i(4, 4), "mud"), "Transmute Rock turns the stone floor to mud")
	check(eng.has_cond(vic, "restrained") or "\n".join(st.log).contains("keeps clear"), "the goblin standing in it is mired (or saved)")
	eng.execute(wiz.id, "sp:transmute_rock", {"cell": Vector2i(4, 4), "slot": 5, "opts": {"mode": "rock"}})
	check(eng.cell(Vector2i(4, 4)) == EngineBase.FLOOR and not _has_prop(st, Vector2i(4, 4), "mud"), "and back to rock")
	# Shape Water: freeze a path across water for an hour.
	eng.set_cell(Vector2i(2, 9), EngineBase.WATER)
	wiz.pos = Vector2i(3, 9)
	eng.execute(wiz.id, "sp:shape_water", {"cell": Vector2i(2, 9), "opts": {"mode": "freeze"}})
	check(eng.cell(Vector2i(2, 9)) == EngineBase.DIFFICULT, "Shape Water freezes the water: walkable ice")
	var snap_cells: Array = st.get("temp_cells", [])
	check(snap_cells.size() == 1 and int(snap_cells[0].was) == EngineBase.WATER, "it remembers it was water")
	eng.pass_time(DIG.SPELL_HOUR + 1)
	check(eng.cell(Vector2i(2, 9)) == EngineBase.WATER, "an hour later it thaws")
	# Changeable world off: spells leave the ground alone.
	st.changeable = false
	eng.execute(wiz.id, "sp:stone_shape", {"cell": Vector2i(13, 3), "slot": 4, "opts": {"mode": "passage"}})
	check(eng.cell(Vector2i(13, 3)) == EngineBase.WALL, "with Changeable world off the stone stays")
	st.changeable = true
	gob.dead = true

# ================================================================ tunnels

func _tunnels() -> void:
	print("== tunnels through rock, stone and earth")
	var st := _board(16, 8, "cave")
	for y in 8:
		eng.set_cell(Vector2i(8, y), EngineBase.WALL)
	var hero := _pc(Vector2i(7, 3))
	_take(hero, "pick_miners")
	_give(hero, "shovel")
	var p := Vector2i(8, 3)
	var sp := DIG.spot_info(eng, hero, "bld_dig", p)
	check(str(sp.get("mode", "")) == "tunnel", "Dig offers to tunnel the rock")
	var c0 := int(st.clock)
	check(not _dig(hero, "bld_dig", p) and eng.cell(p) == EngineBase.WALL and int(st.clock) == c0, "a shovel can't tunnel rock")
	_give(hero, "pick_miners")
	check(_dig(hero, "bld_dig", p), "a miner's pick can")
	check(eng.cell(p) == EngineBase.FLOOR and int(st.clock) - c0 == DIG.CUBE_STONE, "4 hours later: a 5-ft tunnel")
	check(_has_prop(st, p, "scree") and not _has_prop(st, p, "rubble"), "its floor is clear (no rubble)")
	check(eng.los_cells(Vector2i(7, 3), Vector2i(9, 3)), "sight runs through it")
	# Trees and iron take no tunnel.
	st.theme = "forest"
	check(DIG.wall_dig(eng, Vector2i(8, 5)) == "", "a tree can't be tunnelled (break it instead)")

# ================================================================ lasting changes

func _start(sp: Dictionary, terrain := "forest") -> void:
	Session.start_offline("DM", 20, 12)
	Session.add_character(CharacterStore.premades()[0], 1)
	var m := MapGenerator.generate({"terrain": terrain, "seed": seed_n, "w": 60, "h": 40, "adventure": true, "include_monsters": false, "light": "bright",
		"endless_max": 60, "world": sp, "adventure_start": "town"})
	Session.request({"type": "dm_load_map", "map": m})
	eng = Session.engine
	var cal: Dictionary = GameCalendar.ensure(Session.state)
	cal.events = false   # (no raid cutting a long dig short)

func _hero() -> Dictionary:
	for c in Session.engine.all_combatants():
		if c.get("kind", "") == "pc":
			return c
	return {}

func _local(wc: Vector2i) -> Vector2i:
	var st: Dictionary = Session.state.stream
	return wc - Vector2i(int(st.ox), int(st.oy))

func _wc(p: Vector2i) -> Vector2i:
	var st: Dictionary = Session.state.stream
	return p + Vector2i(int(st.ox), int(st.oy))

func _map_cell(wc: Vector2i) -> int:
	var p := _local(wc)
	if not Session.engine.in_bounds(p):
		return -1
	return Session.engine.cell(p)

func _open_near(p: Vector2i) -> Vector2i:
	var st: Dictionary = Session.state
	p = Vector2i(clampi(p.x, 0, st.w - 1), clampi(p.y, 0, st.h - 1))
	for r in 30:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var q := p + Vector2i(dx, dy)
				if Session.engine.in_bounds(q) and Session.engine.cell(q) == EngineBase.FLOOR and Session.engine.creature_at(q).is_empty() and MapObjects.at(st, q).is_empty():
					return q
	return p

func _walk(east: bool, n: int) -> void:
	var hero := _hero()
	for i in n:
		WalkSpot.calm(hero)
		var st: Dictionary = Session.state
		Session.request({"type": "move", "cid": hero.id, "to": WalkSpot.near(hero, Vector2i(int(st.w) - 3 if east else 2, hero.pos.y)), "free": true})

## Round trip: walk east until world cells `wcs` are dropped from the map, then back until they are all on it again.
func _round_trip(wcs: Array) -> bool:
	var dropped := false
	for i in 20:
		_walk(true, 1)
		if wcs.all(func(w): return _map_cell(w) == -1):
			dropped = true
			break
	for i in 30:
		if wcs.all(func(w): return _map_cell(w) != -1):
			break
		_walk(false, 1)
	return dropped and wcs.all(func(w): return _map_cell(w) != -1)

## A diggable square of open earth next to an open square the hero can stand on: [ground, stand].
func _earth_spot(near: Vector2i) -> Array:
	var e := Session.engine
	for r in 30:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var q := near + Vector2i(dx, dy)
				if not e.in_bounds(q) or e.cell(q) != EngineBase.FLOOR or DIG.soil_at(e, q) != "earth" or not MapObjects.at(Session.state, q).is_empty() or not e.creature_at(q).is_empty():
					continue
				var s := q + Vector2i(-1, 0)
				if e.in_bounds(s) and e.cell(s) == EngineBase.FLOOR and e.creature_at(s).is_empty() and MapObjects.at(Session.state, s).is_empty():
					return [q, s]
	return []

## A tunnellable wall square with an open square beside it: [wall, stand], or [] (in_town: only town walls / none).
func _wall_spot(near: Vector2i, in_town: int) -> Array:
	var e := Session.engine
	for r in 40:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var q := near + Vector2i(dx, dy)
				if not e.in_bounds(q) or e.cell(q) != EngineBase.WALL or DIG.wall_dig(e, q) == "" or not MapObjects.at(Session.state, q).is_empty():
					continue
				var town := BRK.town_at(e, q) != Adventure.NO_TOWN
				if (in_town == 1 and not town) or (in_town == 0 and town):
					continue
				if in_town == 1 and not BRK.MATS.get(BRK.material_at(e, q), {}).get("struct", false):
					continue
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var s: Vector2i = q + d
					if e.in_bounds(s) and e.cell(s) == EngineBase.FLOOR and e.creature_at(s).is_empty() and MapObjects.at(Session.state, s).is_empty():
						return [q, s]
	return []

func _lasting() -> void:
	print("== a pit and a tunnel stay after streaming out and back, and after a reload")
	_start(WorldSpec.make("endless"))
	var st: Dictionary = Session.state.stream
	var hero := _hero()
	_give(hero, "pick_miners")
	var mid := Vector2i(int(Session.state.w) / 2, int(Session.state.h) / 2)
	var es := _earth_spot(mid)
	check(es.size() == 2, "found open earth to dig")
	var ws := _wall_spot(mid, -1)
	check(ws.size() == 2, "found a wall to tunnel (%s)" % (BRK.material_at(eng, ws[0]) if ws.size() == 2 else "-"))
	if es.size() < 2 or ws.size() < 2:
		Session.leave()
		return
	hero.pos = es[1]
	_dig(hero, "bld_dig", es[0])
	_dig(hero, "bld_dig", es[0])
	var pit_w: Vector2i = _wc(es[0])
	check(DIG.depth_at(Session.state, es[0]) == 10, "a 10-ft pit dug in the Adventure")
	hero.pos = ws[1]
	var wall_w: Vector2i = _wc(ws[0])
	check(_dig(hero, "bld_dig", ws[0]) and eng.cell(ws[0]) == EngineBase.FLOOR, "a tunnel dug through the %s" % BRK.material_at(eng, ws[0]) if eng.cell(ws[0]) == EngineBase.WALL else "a tunnel dug through the wall")
	var lv := DetailPaint.layer_rec(DetailPaint.holder(st), "")
	check(lv.get("o", {}).has(DetailPaint.key(DetailPaint.to_local(st, pit_w))), "the pit is kept with the world's square edits")
	var kt := DetailPaint.key(DetailPaint.to_local(st, wall_w))
	check(lv.get("c", {}).has(kt) and int(lv.c[kt][2]) == BRK.MARK.tunnel, "the tunnel too, with its mark")
	var snap := Session.map_snapshot()
	var clean := MapStream.clean(snap.stream)
	var lv2 := DetailPaint.layer_rec(DetailPaint.holder(clean), "")
	check(lv2.get("c", {}).has(kt) and lv2.get("o", {}).has(DetailPaint.key(DetailPaint.to_local(st, pit_w))), "a saved game keeps both")
	check(_round_trip([pit_w, wall_w]), "walked away (the ground dropped) and back")
	check(_map_cell(pit_w) == EngineBase.PIT and DIG.depth_at(Session.state, _local(pit_w)) == 10, "the pit is still a 10-ft pit")
	check(_map_cell(wall_w) == EngineBase.FLOOR, "the tunnel is still open")
	check(_has_prop(Session.state, _local(wall_w), "scree"), "with its floor drawn")
	Session.leave()

func _town_tunnel() -> void:
	print("== tunnelling under a town wall: a group Stealth check, or the watch hears it")
	_start({})
	var hero := _hero()
	_give(hero, "pick_miners")
	var ws := _wall_spot(Vector2i(int(Session.state.w) / 2, int(Session.state.h) / 2), 1)
	check(ws.size() == 2, "found a town wall to tunnel under")
	if ws.size() < 2:
		Session.leave()
		return
	Inventory.coins(hero).gp = 100
	hero.pos = ws[1]
	hero.skills = {"stealth": 60}
	var before := Inventory.wealth_cp(Inventory.coins(hero))
	Session.state.log.clear()
	_dig(hero, "bld_dig", ws[0])
	check(eng.cell(ws[0]) == EngineBase.FLOOR, "the tunnel goes through")
	check("\n".join(Session.state.log).contains("Group Stealth") and "\n".join(Session.state.log).contains("nobody in town notices"), "a quiet party: nobody notices")
	check(Inventory.wealth_cp(Inventory.coins(hero)) == before, "and nobody pays")
	var ws2 := _wall_spot(ws[0], 1)
	if ws2.size() == 2:
		hero.pos = ws2[1]
		hero.skills = {"stealth": -60}
		var mat := BRK.material_at(eng, ws2[0])
		_dig(hero, "bld_dig", ws2[0])
		check("\n".join(Session.state.log).contains("heard the digging"), "a noisy party: the town watch hears it")
		var fine := int(BRK.MATS[mat].fine)
		check(before - Inventory.wealth_cp(Inventory.coins(hero)) == fine, "and fines them as for breaking the %s wall (%s)" % [mat, Inventory.fmt_cp(fine)])
	else:
		check(false, "found a second town wall")
	Session.leave()

# ================================================================ caches

func _caches() -> void:
	print("== a buried cache survives a reload and comes back up")
	_start(WorldSpec.make("endless"))
	var hero := _hero()
	_give(hero, "shovel")
	var es := _earth_spot(Vector2i(int(Session.state.w) / 2, int(Session.state.h) / 2))
	check(es.size() == 2, "found earth to bury it in")
	if es.size() < 2:
		Session.leave()
		return
	hero.pos = es[1]
	check(_dig(hero, "bld_bury", es[0]), "Bury Cache digs a hole")
	var o := DIG.cache_at(Session.state, es[0])
	check(not o.is_empty() and MapObjects.is_storage(o) and not o.get("buried", true), "an open cache: the party's storage")
	check(not MapObjects.storage_near(eng, hero).is_empty(), "within reach of the 📦 storage window")
	Inventory.add(MapObjects.store_of(o), "potion_healing", 2)
	Inventory.coins(MapObjects.store_of(o)).gp = 77
	check(_dig(hero, "bld_fill", es[0]), "Fill In buries it")
	check(o.get("buried", false) and not MapObjects.is_storage(o), "buried: nobody can open it")
	check(not MapObjects.hidden(o), "the party knows where (a mound on the map)")
	var props := MapObjects.as_props([o])
	check(props.size() == 1 and str(props[0].k) == "dirt_mound", "drawn as a mound of earth")
	var cw: Vector2i = _wc(es[0])
	# A reload: the saved map keeps the cache and what's in it.
	var snap := Session.map_snapshot()
	var saved: Array = snap.objects.filter(func(q): return str(q.get("k", "")) == "cache")
	check(saved.size() == 1 and saved[0].get("buried", false) and int(saved[0].store.coins.gp) == 77, "a saved map keeps the buried cache and its 77 gp")
	var back := MapObjects.from_map(saved[0], es[0])
	check(back.get("buried", false) and back.get("found", false) and MapObjects.store_text(back).contains("2 items"), "loaded back: still buried, still holding its things")
	# Streaming out and back.
	check(_round_trip([cw]), "walked away and back")
	var o2 := DIG.cache_at(Session.state, _local(cw))
	check(not o2.is_empty() and o2.get("buried", false) and int(MapObjects.store_of(o2).coins.gp) == 77, "the cache is still there, buried, with its gold")
	hero = _hero()
	hero.pos = _open_near(_local(cw) + Vector2i(-1, 0))
	if eng.dist_to_cell(hero, _local(cw)) > 5:
		hero.pos = _local(cw) + Vector2i(-1, 0)
	check(str(DIG.spot_info(eng, hero, "bld_dig", _local(cw)).get("mode", "")) == "unbury", "Dig on it digs it up")
	_dig(hero, "bld_dig", _local(cw))
	o2 = DIG.cache_at(Session.state, _local(cw))
	check(not o2.is_empty() and MapObjects.is_storage(o2) and int(MapObjects.store_of(o2).coins.gp) == 77 and Inventory.count(MapObjects.store_of(o2), "potion_healing") == 2,
		"dug up: open, the potions and 77 gp inside")
	Session.leave()

func _site_caches() -> void:
	print("== some sites hide a buried cache")
	_start({})
	var st: Dictionary = Session.state.stream
	var found := {}
	var sites := 0
	for cy in range(-30, 30):
		for cx in range(-30, 30):
			var ms := Sites.at_chunk(st, Vector2i(cx, cy))
			if ms.is_empty():
				continue
			sites += 1
			var ch := MapStream.chunk(st, cx, cy)
			for q in ch.get("objects", []):
				if str(q.get("k", "")) == "cache":
					found = q
					break
			if not found.is_empty():
				break
		if not found.is_empty():
			break
	check(sites > 0 and not found.is_empty(), "a site with a cache among %d sites" % sites)
	if not found.is_empty():
		var o := MapObjects.from_map(found, Vector2i(int(found.x), int(found.y)))
		check(o.get("buried", false) and not o.get("found", true), "buried and unknown")
		check(MapObjects.hidden(o), "hidden from the players' screens")
		check(int(MapObjects.store_of(o).coins.get("gp", 0)) > 0, "with coins in it (%d gp)" % int(MapObjects.store_of(o).coins.get("gp", 0)))
		check(int(o.spot) == 15, "turned earth to spot: DC 15")
	Session.leave()

# ================================================================ the shaft (poll: yes)

func _shaft() -> void:
	print("== a shaft dug %d ft down breaks into the Upper Underdark" % DIG.SHAFT_FT)
	_start({})
	var s: Dictionary = Session.state
	var st: Dictionary = s.stream
	var hero := _hero()
	_give(hero, "pick_miners")
	check(DIG.shaft_possible(s), "the surface of an Adventure with an Underdark below")
	check(not _act(hero, "bld_shaft").is_empty(), "Dig a Shaft is offered")
	var es := _earth_spot(Vector2i(int(s.w) / 2 + 6, int(s.h) / 2))
	check(es.size() == 2, "found ground for it")
	if es.size() < 2:
		Session.leave()
		return
	hero.pos = es[1]
	var c0 := int(s.clock)
	check(_dig(hero, "bld_shaft", es[0]), "dig the shaft")
	var hours := float(int(s.clock) - c0) / 600.0
	check(is_equal_approx(hours, 2.0 + 4.0 * float(DIG.SHAFT_FT / 5 - 2)), "%.0f hours alone: 2 cubes of earth, the rest stone" % hours)
	var wc: Vector2i = _wc(es[0])
	var key := "%d,%d" % [wc.x, wc.y]
	check(st.get("shafts", {}).has(key), "the shaft is kept with the world")
	var down := {}
	for o in MapObjects.at(s, es[0]):
		if str(o.get("k", "")) == "descent":
			down = o
	check(not down.is_empty() and str(down.get("cross", "")) == "h:" + key and str(down.get("to", "")) == "underdark", "it is a way down to the Upper Underdark")
	var r := Adventure._region_of(Adventure._chunk_of(Vector2(wc)))
	check(Realms.crossings_from(st, "", r).any(func(x): return str(x.key) == "h:" + key), "the world lists it as a crossing")
	check(MapStream.clean(Session.map_snapshot().stream).get("shafts", {}).has(key), "a saved game keeps it")
	# Down it goes: the other end is a way up.
	Session._realm_cross(hero, down)
	check(Realms.realm_of(st) == "underdark", "climbing down lands in the Upper Underdark")
	var up := {}
	for o in MapObjects.list(s):
		if str(o.get("k", "")) == "ascent" and str(o.get("cross", "")) == "h:" + key:
			up = o
	check(not up.is_empty(), "with a way up at the shaft's foot")
	check(not DIG.shaft_possible(s), "no digging further down from here (deep stairs lead on)")
	Session.leave()
