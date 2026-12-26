extends Node
## Building III (armory chat 27): structures. The Build entry stays quiet without tools; pieces cost half their value
## in materials (timber or stone first) and take PHB crafting time (5 gp a worker a day, helpers share it); walls, a
## door the party has the key to, a window, floor and roof make a sheltered hut; barricades give cover; bridges span
## water and fall in when broken; stairs and ladders ease climbing out of a pit; a storage chest keeps loot; felling and
## quarrying give materials; blueprints build a whole building over days; Fabricate shapes wood from timber; Wall of
## Stone sets for good after 10 minutes; enemies path round walls and through unlocked doors; town land needs a plot;
## everything persists through streaming and reloads.
## Polls: PHB crafting time and cost; only on a bought plot inside towns.
## Run: Godot --headless --path . res://tests/building_test.tscn [-- <seed>]

const WalkSpot = preload("res://tests/helpers/walk_spot.gd")
const BLD := preload("res://scripts/core/building.gd")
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
	WorldSpec.test_dir = "user://worlds_building_test"
	_entry()
	_costs()
	_walls_and_doors()
	_hut_and_shelter()
	_barricade_window_bridge()
	_stairs_ladder()
	_chest()
	_paths()
	_fell_quarry()
	_blueprints()
	_fabricate()
	_wall_of_stone()
	_lasting()
	_town_plot()
	print("building_test: %d errors (%d ms)" % [errors, Time.get_ticks_msec() - t0])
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

func _builder(pos: Vector2i, idx := 0) -> Dictionary:
	var c := _pc(pos, idx)
	_give(c, "carpenters_tools")
	_give(c, "masons_tools")
	c.tools = ["carpenters_tools", "masons_tools"]
	Inventory.coins(c).gp = 500
	return c

func _char(level: int, spells: Array) -> Dictionary:
	var ch = Rules.new_character()
	ch.merge({"name": "Wizard", "race": "human", "background": "sage", "base_scores": {"str": 8, "dex": 14, "con": 14, "int": 18, "wis": 16, "cha": 10},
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

func _give(c: Dictionary, item: String, n := 1) -> void:
	Inventory.add(c, item, n)

func _take(c: Dictionary, item: String) -> void:
	for e in Inventory.list(c).duplicate():
		if str(e.get("id", "")) == item:
			Inventory.list(c).erase(e)

func _act(c: Dictionary, aid: String) -> Dictionary:
	for a in eng.get_actions(c):
		if str(a.id) == aid:
			return a
	return {}

## Run Build verb `aid` with the player's picks at square p (as the hotbar would: MapObjects.execute).
func _do(c: Dictionary, aid: String, p: Vector2i, picked := {}) -> bool:
	var a := _act(c, aid)
	if a.is_empty():
		return false
	a = a.duplicate(true)
	a.picked = picked
	return MapObjects.execute(eng, c, a, [], p)

func _piece(c: Dictionary, piece: String, p: Vector2i) -> bool:
	return _do(c, "bld_piece", p, {"piece": piece})

func _obj(p: Vector2i, k: String) -> Dictionary:
	for o in MapObjects.at(eng.s, p):
		if str(o.get("k", "")) == k:
			return o
	return {}

func _wealth(c: Dictionary) -> int:
	return Inventory.wealth_cp(Inventory.coins(c))

func _has_prop(s: Dictionary, p: Vector2i, k: String) -> bool:
	return s.get("props", []).any(func(pr): return str(pr.k) == k and int(pr.x) == p.x and int(pr.y) == p.y)

func _log() -> String:
	return "\n".join(eng.s.get("log", []))

# ================================================================ quiet by default

func _entry() -> void:
	print("== the Build entry: only with building tools (or Fabricate), in the More fold")
	_board(14, 8)
	var hero := _pc(Vector2i(5, 4))
	for t in ["shovel", "pick_miners", "carpenters_tools", "masons_tools"]:
		_take(hero, t)
	var ids: Array = eng.get_actions(hero).map(func(a): return str(a.id))
	check(not ids.any(func(i): return str(i) in BLD.VERBS), "no building verbs without tools")
	_give(hero, "carpenters_tools")
	hero.tools = ["carpenters_tools"]
	var bp := _act(hero, "bld_piece")
	check(not bp.is_empty() and str(bp.get("choice_key", "")) == "piece", "carpenter's tools: Build asks which piece")
	var pids: Array = bp.get("choices", []).map(func(e): return str(e[0]))
	check("wall_wood" in pids and "door" in pids and "roof" in pids and not "wall_stone" in pids, "wooden pieces only (stone takes mason's tools)")
	check(not _act(hero, "bld_plan").is_empty() and str(_act(hero, "bld_plan").get("choice_key2", "")) == "side", "a blueprint asks which one and which way the door faces")
	check(_act(hero, "bld_plot").is_empty(), "no Buy Plot outside a town")
	check(not _act(hero, "bld_fell").is_empty() and _act(hero, "bld_quarry").is_empty(), "Fell Tree with carpenter's tools; no Quarry")
	var plan := HotbarPlan.build(eng.get_actions(hero), "all", false, false)
	var be: Array = plan.more.filter(func(e): return str(e.id) == "build")
	check(be.size() == 1 and not plan.main.any(func(e): return str(e.id) == "build"), "one ⛏ Build entry, in the More fold")
	check(be.size() == 1 and be[0].variants.any(func(v): return str(v.id) == "bld_piece"), "with Build inside it")
	eng.s.changeable = false
	check(not _act(hero, "bld_piece").get("enabled", true), "Changeable world off: greyed out")
	eng.s.changeable = true
	eng.s.in_combat = true
	check(not _act(hero, "bld_piece").get("enabled", true), "and in a fight")
	eng.s.in_combat = false
	var wiz := _add(_char(7, ["fabricate"]), Vector2i(8, 4))
	check(not _act(wiz, "bld_fab").is_empty(), "Fabricate prepared: Fabricate Structure under Build")

# ================================================================ cost and time (poll: PHB crafting)

func _costs() -> void:
	print("== PHB crafting: half the value in materials, 5 gp of progress a worker a day")
	_board(14, 8)
	check(BLD.work_rounds(500, 1) == BLD.DAY_WORK, "a 5-gp piece is one 8-hour day for one worker")
	check(BLD.work_rounds(500, 2) == BLD.DAY_WORK / 2, "two workers: half a day")
	check(BLD.calendar_rounds(BLD.DAY_WORK) == BLD.DAY_WORK, "a day's work passes 8 hours")
	check(BLD.calendar_rounds(BLD.DAY_WORK * 2) == BLD.DAY + BLD.DAY_WORK, "two days' work passes a night between")
	check(BLD.materials_cp("wall_wood") == 250 and BLD.materials_cp("wall_stone") == 500, "materials: half the value")
	check(int(BLD.PIECES.barricade.rounds) == 100 and int(BLD.PIECES.ladder.rounds) == 100, "small pieces take minutes")
	var hero := _builder(Vector2i(5, 4))
	_give(hero, "mat_timber", 2)
	var sp := BLD.split(hero, "wood", 250)
	check(int(sp.stock) == 2 and int(sp.coins) == 50, "timber the builder carries pays first, at full value (2 gp + 5 sp)")
	check(not Data.item("mat_stone").is_empty() and Crafting.MATERIAL_OF.get("masons_tools", "") == "mat_stone", "cut stone is a raw material (mason's tools)")

# ================================================================ walls and doors

func _walls_and_doors() -> void:
	print("== a timber wall, a stone wall, a door with the party's key")
	var st := _board(16, 10)
	var hero := _builder(Vector2i(5, 5))
	var c0 := int(st.get("clock", 0))
	var w0 := _wealth(hero)
	check(_piece(hero, "wall_wood", Vector2i(6, 4)), "Build: a timber wall")
	check(eng.cell(Vector2i(6, 4)) == EngineBase.WALL, "the square is a wall now")
	var ws := _obj(Vector2i(6, 4), "wall_section")
	check(not ws.is_empty() and str(ws.mat) == "wood" and ws.get("built", false) and str(ws.team) == "party", "a timber wall section, the party's")
	check(int(st.clock) - c0 == BLD.DAY_WORK, "8 hours of work alone")
	check(w0 - _wealth(hero) == 250, "2 gp 5 sp of materials")
	# A helper with the tools halves the time.
	var helper := _builder(Vector2i(4, 5), 1)
	c0 = int(st.clock)
	check(_piece(hero, "wall_stone", Vector2i(6, 6)), "Build: a stone wall")
	check(int(st.clock) - c0 == BLD.DAY_WORK, "10 gp of work with a helper: one day, not two")
	check(str(_obj(Vector2i(6, 6), "wall_section").mat) == "stone", "mortared stone")
	check(int(st.ground[6 * int(st.w) + 6]) == MapGenerator.G_FLAG and int(st.ground[4 * int(st.w) + 6]) == MapGenerator.G_PLANK, "built walls are drawn as stone blocks and a timber frame, not as the ground around them")
	helper.pos = Vector2i(12, 1)
	# A door in the gap between the walls.
	check(not _piece(hero, "door", Vector2i(4, 4)), "a door needs a gap in a wall")
	check(_piece(hero, "door", Vector2i(6, 5)), "a door in the gap")
	var d := MapObjects.door_at(st, Vector2i(6, 5))
	check(not d.is_empty() and d.get("built", false) and eng.cell(Vector2i(6, 5)) == EngineBase.WALL, "a closed door")
	check(not _act(hero, "obj_lock").is_empty(), "Lock / Unlock Door for the party's own door")
	check(MapObjects.execute(eng, hero, _act(hero, "obj_lock"), [], Vector2i(6, 5)) and d.get("locked", false), "the party locks it")
	var gob := _mon("goblin", Vector2i(7, 5))
	check(not MapObjects.door_passable(eng, gob, Vector2i(6, 5)), "a goblin can't open the locked door")
	check(MapObjects.execute(eng, hero, _act(hero, "obj_door"), [], Vector2i(6, 5)) and d.get("open", false), "the party opens it anyway: it has the key")
	MapObjects.set_door(eng, d, false)
	check(not d.get("locked", false) and MapObjects.door_passable(eng, gob, Vector2i(6, 5)), "unlocked, the goblin can open it")
	# Fortified Position (XGtE carpenter's tools).
	var dc0 := int(d.get("dc", 15))
	check(_do(hero, "bld_fortify", Vector2i(6, 5)) and int(d.dc) == dc0 + 5, "Fortify: lock DC +5")
	check(_do(hero, "bld_fortify", Vector2i(6, 5)) == false, "once only")
	# Not without the proficiency.
	var novice := _pc(Vector2i(10, 8), 1)
	_give(novice, "carpenters_tools")
	novice.tools = []
	Inventory.coins(novice).gp = 50
	check(not _piece(novice, "wall_wood", Vector2i(11, 8)), "carpenter's tools without proficiency: no wall")
	check(_piece(novice, "barricade", Vector2i(11, 8)), "but anyone can pile up a barricade")
	# The party's own walls are breakable like any timber, and nobody fines it for them.
	check(BRK.MATS.has("conjured") and int(BRK.MATS.conjured.hp) == 90, "Wall of Stone has its own material (90 hp a square)")

# ================================================================ floors, roofs, shelter

func _hut_and_shelter() -> void:
	print("== a hut from pieces: walls, door, floor and roof: shelter")
	var st := _board(16, 10)
	var hero := _builder(Vector2i(2, 2))
	_give(hero, "mat_timber", 60)
	var m := Vector2i(8, 5)
	for d in [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(-1, 1), Vector2i(1, 1)]:
		var q: Vector2i = m + d
		hero.pos = q + Vector2i(0, 0) + (d * 1)
		BLD.place_piece(eng, hero, "wall_wood", q)
	hero.pos = m + Vector2i(0, 1)
	check(eng.cell(m + Vector2i(0, 1)) != EngineBase.WALL and BLD.gap(eng, m + Vector2i(0, 1)), "a gap left for the door")
	check(_piece(hero, "floor", m), "a plank floor (from the doorway)")
	check(BLD.floored(eng, m), "planks underfoot")
	check(_piece(hero, "roof", m), "a roof on the walls")
	hero.pos = m + Vector2i(0, 2)
	check(_piece(hero, "door", m + Vector2i(0, 1)), "the door")
	hero.pos = m
	check(BLD.roofed(st, m) and _has_prop(st, m, "roof"), "the square is roofed (and drawn so)")
	check(BLD.sheltered(eng, m) and BLD.party_sheltered(eng), "inside the hut is shelter")
	hero.pos = Vector2i(2, 2)
	check(BLD.square_problem(eng, "roof", Vector2i(3, 8)) != "", "a roof needs a wall or a roof to rest on")
	var t0 := int(st.clock)
	hero.pos = Vector2i(3, 7)
	check(_piece(hero, "lean_to", Vector2i(3, 8)), "a lean-to (no tools needed)")
	check(int(st.clock) - t0 == 600, "an hour's work")
	check(BLD.sheltered(eng, Vector2i(3, 7)), "beside it is shelter too")
	eng.pass_time(BLD.DAY * 3 + 10)
	check(_obj(Vector2i(3, 8), "lean_to").is_empty(), "and it falls apart within 1d3 days")

# ================================================================ barricade, window, bridge

func _barricade_window_bridge() -> void:
	print("== a barricade gives cover; a window opens to look through; a bridge spans water")
	var st := _board(18, 10)
	var hero := _builder(Vector2i(5, 5))
	check(_piece(hero, "barricade", Vector2i(6, 5)), "a barricade")
	check(eng.cell(Vector2i(6, 5)) == EngineBase.DIFFICULT, "difficult terrain")
	var archer := _mon("goblin", Vector2i(12, 5))
	check(BLD.barricade_cover(eng, archer, hero) == 2, "half cover against attacks from across it")
	check(eng.wall_cover(archer, hero) >= 2, "and the engine's cover sees it")
	archer.pos = Vector2i(2, 5)
	check(BLD.barricade_cover(eng, archer, hero) == 0, "none from behind")
	archer.pos = Vector2i(12, 5)
	# A window in a gap.
	BLD.place_piece(eng, hero, "wall_wood", Vector2i(9, 2))
	BLD.place_piece(eng, hero, "wall_wood", Vector2i(9, 4))
	hero.pos = Vector2i(8, 3)
	check(_piece(hero, "window", Vector2i(9, 3)), "a shuttered window")
	var wd := MapObjects.door_at(st, Vector2i(9, 3))
	check(eng.cell(Vector2i(9, 3)) == EngineBase.WALL, "shut: it blocks sight")
	MapObjects.set_door(eng, wd, true)
	check(eng.cell(Vector2i(9, 3)) == EngineBase.DIFFICULT, "open: you see through and climb through (difficult terrain)")
	# A bridge over water.
	for y in 10:
		eng.set_cell(Vector2i(15, y), EngineBase.WATER)
	hero.pos = Vector2i(14, 6)
	check(_piece(hero, "bridge", Vector2i(15, 6)), "a bridge span over the water")
	check(eng.cell(Vector2i(15, 6)) == EngineBase.FLOOR, "walkable")
	var br := _obj(Vector2i(15, 6), "bridge_span")
	MapObjects.destroy(eng, br)
	check(eng.cell(Vector2i(15, 6)) == EngineBase.WATER, "broken, it falls into the water")

# ================================================================ stairs and ladders

func _stairs_ladder() -> void:
	print("== stairs and a ladder down a dug pit")
	var st := _board(14, 8)
	var hero := _builder(Vector2i(5, 4))
	var dg := MapObjects.make("dug", Vector2i(6, 4), EngineBase.FLOOR, {"depth": 20})
	DIG.setup(dg)
	MapObjects.place(eng, dg)
	var gob := _mon("goblin", Vector2i(6, 4))
	var full := DIG.climb_cost(eng, gob)
	gob.pos = Vector2i(12, 7)
	check(_piece(hero, "ladder", Vector2i(6, 4)), "a ladder down the pit (10 minutes, no tools needed)")
	gob.pos = Vector2i(6, 4)
	check(DIG.climb_cost(eng, gob) < full and DIG.climb_cost(eng, gob) > 0, "a ladder: half the extra climbing (%d ft, was %d)" % [DIG.climb_cost(eng, gob), full])
	check(str(dg.get("aid", "")) == "ladder", "kept on the dug square")
	gob.pos = Vector2i(12, 7)
	check(not _piece(hero, "stairs", Vector2i(6, 4)), "one way out a pit")
	var dg2 := MapObjects.make("dug", Vector2i(4, 2), EngineBase.FLOOR, {"depth": 15})
	DIG.setup(dg2)
	MapObjects.place(eng, dg2)
	hero.pos = Vector2i(4, 3)
	check(_piece(hero, "stairs", Vector2i(4, 2)), "stairs cut down another")
	gob.pos = Vector2i(4, 2)
	check(DIG.climb_cost(eng, gob) == 0, "stairs: walk out")
	check(MapObjects.as_props([dg2]).any(func(p): return str(p.k) == "stairs"), "drawn")

# ================================================================ storage

func _chest() -> void:
	print("== a party chest keeps loot")
	var st := _board(14, 8)
	var hero := _builder(Vector2i(5, 4))
	check(_piece(hero, "chest", Vector2i(6, 4)), "a storage chest")
	var ch := _obj(Vector2i(6, 4), "stash")
	check(MapObjects.is_storage(ch) and ch.get("built", false), "it opens in the storage window")
	Inventory.add(MapObjects.store_of(ch), "potion_healing", 2)
	check(MapObjects.storage_near(eng, hero).has(ch), "within reach of the builder")
	var rec: Dictionary = MapObjects.to_map([ch])[0]
	var back := MapObjects.from_map(rec, ch.pos)
	check(Inventory.count(back.get("store", {}), "potion_healing") == 2 and back.get("built", false), "what's in it survives saving")

# ================================================================ enemies and built walls

func _paths() -> void:
	print("== enemies path around built walls and through unlocked doors")
	var st := _board(16, 10)
	var hero := _builder(Vector2i(2, 2))
	# A wall right across the board at x = 8, with a door at y = 5.
	for y in 10:
		if y != 5:
			BLD.place_piece(eng, hero, "wall_wood", Vector2i(8, y))
	BLD.place_piece(eng, hero, "door", Vector2i(8, 5))
	var d := MapObjects.door_at(st, Vector2i(8, 5))
	var gob := _mon("goblin", Vector2i(12, 5))
	var far := Vector2i(4, 5)
	var r: Dictionary = eng.reachable(gob, 400)
	check(not r.has(Vector2i(8, 3)), "built wall squares can't be walked")
	check(r.has(far), "a goblin walks through the closed (unlocked) door")
	d.locked = true
	r = eng.reachable(gob, 400)
	check(not r.has(far), "locked: it can't get through")
	d.locked = false
	# Remove a wall section: the goblin goes round through the gap instead.
	MapObjects.destroy(eng, _obj(Vector2i(8, 0), "wall_section"))
	d.locked = true
	r = eng.reachable(gob, 400)
	check(r.has(far), "a broken section: it goes round through the gap")

# ================================================================ timber and stone from the land

func _fell_quarry() -> void:
	print("== felling a tree for timber, quarrying rock for stone")
	var st := _board(14, 8, "forest")
	var hero := _builder(Vector2i(5, 4))
	eng.set_cell(Vector2i(6, 4), EngineBase.WALL)
	st.props = [{"k": "tree", "x": 6, "y": 4}]
	check(BRK.material_at(eng, Vector2i(6, 4)) == "tree", "a tree beside the builder")
	var n0 := Crafting.stock(hero, "mat_timber")
	var c0 := int(st.clock)
	check(_do(hero, "bld_fell", Vector2i(6, 4)), "Fell Tree")
	var got := Crafting.stock(hero, "mat_timber") - n0
	check(got >= 5 and got <= 8, "5-8 pieces of seasoned timber (%d)" % got)
	check(eng.cell(Vector2i(6, 4)) == EngineBase.DIFFICULT and _has_prop(st, Vector2i(6, 4), "stump"), "a stump is left")
	check(int(st.clock) - c0 == 600, "an hour")
	st.theme = "cave"
	eng.set_cell(Vector2i(4, 4), EngineBase.WALL)
	st.props = []
	check(BRK.material_at(eng, Vector2i(4, 4)) == "rock", "natural rock on the other side")
	check(_do(hero, "bld_quarry", Vector2i(4, 4)) and Crafting.stock(hero, "mat_stone") == 4, "Quarry Stone: 4 pieces of cut stone")
	check(eng.cell(Vector2i(4, 4)) == EngineBase.FLOOR, "and a passage")
	var w0 := _wealth(hero)
	hero.pos = Vector2i(9, 4)
	check(_piece(hero, "wall_stone", Vector2i(10, 4)) and w0 - _wealth(hero) == 100 and Crafting.stock(hero, "mat_stone") == 0, "the stone pays for a stone wall (4 gp of 5, then 1 gp in coin)")

# ================================================================ blueprints

func _blueprints() -> void:
	print("== blueprints: a building site, worked a day at a time or until done")
	var st := _board(30, 20)
	var hero := _builder(Vector2i(4, 4))
	Inventory.coins(hero).gp = 2000
	var hv := BLD.blueprint_value("hut")
	check(hv == 7 * 500 + 500 + 100 + 200, "a hut is worth its pieces (%s)" % Inventory.fmt_cp(hv))
	var w0 := _wealth(hero)
	check(_do(hero, "bld_plan", Vector2i(5, 5), {"bp": "hut", "side": "south"}), "peg out a hut site")
	var site := _obj(Vector2i(5, 5), "build_site")
	check(not site.is_empty() and int(site.need) == hv and int(site.done) == 0, "a site with %s of work to do" % Inventory.fmt_cp(hv))
	check(w0 - _wealth(hero) == int(ceil(hv / 2.0)), "materials paid up front")
	check(BLD.square_problem(eng, "wall_wood", Vector2i(6, 6)) != "", "the site's ground is spoken for")
	check(MapObjects.as_props([site]).filter(func(p): return str(p.k) == "site_mark").size() == 9, "pegs round its 9 squares")
	var c0 := int(st.clock)
	check(_do(hero, "bld_work", Vector2i(5, 5)), "a day's work on it")
	check(int(site.done) == 500 and int(st.clock) - c0 == BLD.DAY_WORK, "5 gp of progress in 8 hours")
	check(_do(hero, "bld_finish", Vector2i(5, 5)), "work until it's done")
	check(_obj(Vector2i(5, 5), "build_site").is_empty(), "the site is gone")
	check(eng.cell(Vector2i(5, 5)) == EngineBase.WALL and MapObjects.door_at(st, Vector2i(6, 7)).get("built", false), "a hut: walls and a south door")
	check(BLD.roofed(st, Vector2i(6, 6)) and BLD.floored(eng, Vector2i(6, 6)), "a floored, roofed middle")
	var days := (int(st.clock) - c0) / BLD.DAY
	check(days >= 7, "about 9 days of work for one builder (%d days on the calendar)" % days)
	# A house rises all at once.
	var hs := BLD.blueprint_size("house", "south")
	hero.pos = Vector2i(13, 5)
	check(_do(hero, "bld_plan", Vector2i(14, 5), {"bp": "house", "side": "south"}), "a house site (%dx%d)" % [hs.x, hs.y])
	var site2 := _obj(Vector2i(14, 5), "build_site")
	site2.done = int(site2.need) - 100
	check(_do(hero, "bld_finish", Vector2i(14, 5)), "finished")
	var walls := 0
	for y in hs.y:
		for x in hs.x:
			if eng.cell(Vector2i(14 + x, 5 + y)) == EngineBase.WALL:
				walls += 1
	check(walls >= hs.x * 2, "a house stands there (%d wall squares)" % walls)
	check(MapObjects.list(st).any(func(o): return MapObjects.is_door(o) and Rect2i(14, 5, hs.x, hs.y).has_point(o.pos)), "with a door")
	check(BLD.roofed(st, Vector2i(14 + hs.x / 2, 5 + hs.y / 2)), "and roofed rooms")

# ================================================================ Fabricate

func _fabricate() -> void:
	print("== Fabricate: a bridge from timber in 10 minutes, one 4th-level slot")
	var st := _board(20, 12)
	for y in 12:
		for x in range(8, 13):
			eng.set_cell(Vector2i(x, y), EngineBase.WATER)
	var wiz := _add(_char(7, ["fabricate"]), Vector2i(7, 6))
	Inventory.coins(wiz).gp = 0
	_give(wiz, "mat_timber", 20)
	var c0 := int(st.clock)
	check(_do(wiz, "bld_fab", Vector2i(8, 6), {"piece": "bridge"}), "Fabricate a bridge")
	var spans := 0
	for x in range(8, 13):
		if eng.cell(Vector2i(x, 6)) == EngineBase.FLOOR:
			spans += 1
	check(spans == 5, "five spans across the water (%d)" % spans)
	check(Crafting.stock(wiz, "mat_timber") == 20 - 13, "12 gp 5 sp of timber used (13 pieces: %d left)" % Crafting.stock(wiz, "mat_timber"))
	check(int(st.clock) - c0 == 100, "10 minutes")
	check(eng.lowest_slot(wiz, 4) == 0, "the 4th-level slot is spent")
	check(not _do(wiz, "bld_fab", Vector2i(8, 8), {"piece": "bridge"}), "no slot left: no more")
	check(BLD.fab_squares(eng, wiz, "wall_stone", Vector2i(6, 6)).size() == 1, "stone: one cube only")
	check(BLD.fab_squares(eng, wiz, "wall_wood", Vector2i(5, 3)).size() == BLD.FAB_WOOD, "wood: a row of up to 8")

# ================================================================ Wall of Stone

func _wall_of_stone() -> void:
	print("== Wall of Stone: crumbles if concentration breaks, permanent after 10 minutes")
	var st := _board(30, 16)
	var wiz := _add(_char(11, ["wall_of_stone"]), Vector2i(4, 8))
	var gob := _mon("goblin", Vector2i(28, 15))
	var a := _act(wiz, "sp:wall_of_stone")
	check(not a.is_empty() and str(a.get("choice_key", "")) == "mode", "Wall of Stone asks which way it runs")
	eng.execute(wiz.id, "sp:wall_of_stone", {"cell": Vector2i(12, 8), "opts": {"mode": "across"}})
	var n := MapObjects.list(st).filter(func(o): return str(o.get("conc_by", "")) == wiz.id).size()
	check(n >= 12, "a row of stone squares (%d)" % n)
	check(eng.cell(Vector2i(12, 8)) == EngineBase.WALL and str(_obj(Vector2i(12, 8), "wall_section").mat) == "conjured", "stone where it was aimed")
	check(str(wiz.get("conc", {}).get("spell", "")) == "wall_of_stone", "held by concentration")
	eng.end_concentration(wiz)
	check(eng.cell(Vector2i(12, 8)) == EngineBase.FLOOR, "concentration broken early: it crumbles")
	eng.execute(wiz.id, "sp:wall_of_stone", {"cell": Vector2i(12, 8), "opts": {"mode": "toward"}})
	check(eng.cell(Vector2i(12, 8)) == EngineBase.WALL and eng.cell(Vector2i(14, 8)) == EngineBase.WALL, "again, running away from the caster")
	eng.pass_time(50)
	eng.pass_time(55)
	check(eng.cell(Vector2i(12, 8)) == EngineBase.WALL and _obj(Vector2i(12, 8), "wall_section").get("conc_by", "") == "", "held 10 minutes: permanent")
	check(wiz.get("conc", {}).is_empty(), "and the spell has run its course")

# ================================================================ lasting (an Adventure world)

func _start(sp: Dictionary, start := "town") -> void:
	Session.start_offline("DM", 20, 12)
	Session.add_character(CharacterStore.premades()[0], 1)
	var m := MapGenerator.generate({"terrain": "forest", "seed": seed_n, "w": 60, "h": 40, "adventure": true, "include_monsters": false, "light": "bright",
		"endless_max": 60, "world": sp, "adventure_start": start})
	Session.request({"type": "dm_load_map", "map": m})
	eng = Session.engine
	var cal: Dictionary = GameCalendar.ensure(Session.state)
	cal.events = false
	# (No wandering beast in sight to stop the work.)
	for c in Session.engine.all_combatants().duplicate():
		if str(c.get("team", "")) != "party":
			Session.state.combatants.erase(c.id)
	if Session.state.get("in_combat", false):
		Session.engine.end_combat()

func _hero() -> Dictionary:
	for c in Session.engine.all_combatants():
		if c.get("kind", "") == "pc":
			_give(c, "carpenters_tools")
			_give(c, "masons_tools")
			c.tools = ["carpenters_tools", "masons_tools"]
			Inventory.coins(c).gp = 2000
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

## A 3x3 block of open ground (not town land unless `town`) near `near`: its centre.
func _open_block(near: Vector2i, town: bool) -> Vector2i:
	var e := Session.engine
	for r in 40:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var m := near + Vector2i(dx, dy)
				var ok := true
				for yy in range(-2, 3):
					for xx in range(-2, 3):
						var q := m + Vector2i(xx, yy)
						if not e.in_bounds(q) or e.cell(q) != EngineBase.FLOOR or not MapObjects.at(Session.state, q).is_empty() or not e.creature_at(q).is_empty() \
							or (BRK.town_at(e, q) != Adventure.NO_TOWN) != town:
							ok = false
				if ok:
					return m
	return Vector2i(-1, -1)

func _lasting() -> void:
	print("== built things stay after streaming out and back, and in a saved game")
	_start(WorldSpec.make("endless"), "wilds")
	var st: Dictionary = Session.state.stream
	var hero := _hero()
	var m := _open_block(Vector2i(int(Session.state.w) / 2, int(Session.state.h) / 2), false)
	check(m.x >= 0, "found open wild ground")
	if m.x < 0:
		Session.leave()
		return
	hero.pos = m
	var wall := m + Vector2i(-1, 0)
	var wall2 := m + Vector2i(1, 0)
	Session.state.log.clear()
	check(_piece(hero, "wall_wood", Vector2i(m.x - 1, m.y - 1)) and _piece(hero, "wall_wood", Vector2i(m.x - 1, m.y + 1)), "two walls")
	check(_piece(hero, "door", wall), "a door between them")
	check(_piece(hero, "wall_stone", wall2), "a stone wall")
	hero.pos = m + Vector2i(0, 1)
	check(_piece(hero, "floor", m) and _piece(hero, "roof", m), "a floor and a roof")
	check(_piece(hero, "chest", m + Vector2i(1, 1)), "a chest")
	Inventory.add(hero, "rope_hempen", 1)
	var rope: Dictionary = Inventory.list(hero).filter(func(e): return str(e.id) == "rope_hempen")[0]
	Session.request({"type": "stash", "cid": hero.id, "obj": str(_obj(m + Vector2i(1, 1), "stash").id), "op": "put", "uid": str(rope.uid), "qty": 1})
	check(Inventory.count(MapObjects.store_of(_obj(m + Vector2i(1, 1), "stash")), "rope_hempen") >= 1, "a rope put away through the storage window")
	var wcs := [_wc(wall), _wc(wall2), _wc(m), _wc(m + Vector2i(1, 1))]
	var lv := DetailPaint.layer_rec(DetailPaint.holder(st), "")
	var km := DetailPaint.key(DetailPaint.to_local(st, wcs[2]))
	check(lv.get("c", {}).has(km) and int(lv.c[km][2]) == BLD.MARK_FLOOR_ROOF, "the floor and roof are kept with the world")
	check(lv.get("o", {}).has(DetailPaint.key(DetailPaint.to_local(st, wcs[0]))), "the door too")
	var clean := MapStream.clean(Session.map_snapshot().stream)
	var lv2 := DetailPaint.layer_rec(DetailPaint.holder(clean), "")
	check(lv2.get("c", {}).has(km) and int(lv2.c[km][2]) == BLD.MARK_FLOOR_ROOF, "a saved game keeps the roofed floor's mark")
	# Rest: an inn-only adventure takes a long rest under the party's own roof.
	st.rest = "inn"
	hero.pos = m
	check(Adventure.rest_problem(eng, true) == "", "rests at inns only: the party's own roof will do")
	hero.pos = m + Vector2i(0, 2)
	check(_round_trip(wcs), "walked away (the ground dropped) and back")
	check(_map_cell(wcs[0]) == EngineBase.WALL and MapObjects.door_at(Session.state, _local(wcs[0])).get("built", false), "the door is still the party's door")
	var g2: PackedByteArray = eng.s.get("ground", PackedByteArray())
	var lp := _local(wcs[1])
	check(g2.size() > 0 and int(g2[lp.y * int(eng.s.w) + lp.x]) == MapGenerator.G_FLAG, "and still looks like stone after the round trip")
	check(str(_obj(_local(wcs[1]), "wall_section").get("mat", "")) == "stone", "the stone wall stands")
	check(BLD.floored(eng, _local(wcs[2])) and BLD.roofed(Session.state, _local(wcs[2])), "planks and a roof again")
	var ch := _obj(_local(wcs[3]), "stash")
	check(not ch.is_empty() and Inventory.count(MapObjects.store_of(ch), "rope_hempen") == 1, "the chest still holds the rope")
	Session.leave()

# ================================================================ town plots (poll)

func _town_plot() -> void:
	print("== town land: only on a plot bought from the town")
	_start({}, "town")
	var hero := _hero()
	var m := _plot_spot(Vector2i(int(Session.state.w) / 2, int(Session.state.h) / 2))
	check(m.x >= 0, "found open town ground")
	if m.x < 0:
		Session.leave()
		return
	hero.pos = m + Vector2i(0, 1)
	check(not _act(hero, "bld_plot").is_empty(), "in town: Buy Plot under Build")
	Session.state.log.clear()
	check(not _piece(hero, "barricade", m), "no building on town land without a plot")
	check("\n".join(Session.state.log).contains("buy a plot"), "the log says why")
	var price := BLD.plot_price(eng, m)
	var w0 := _wealth(hero)
	var pr := BLD.plot_buy_problem(eng, m)
	if pr != "":
		check(false, "a plot can be bought here (%s)" % pr)
		Session.leave()
		return
	check(_do(hero, "bld_plot", m), "buy a 30-ft plot")
	check(w0 - _wealth(hero) == price and price in BLD.PLOT_GP.values(), "for %s" % Inventory.fmt_cp(price))
	check(BLD.in_plot(Session.state, m), "the square is the party's plot")
	check(_piece(hero, "barricade", m), "building on it is fine")
	check(MapStream.clean(Session.map_snapshot().stream).get("plots", []).size() == 1, "a saved game keeps the plot")
	Session.leave()

## Town land where a plot can be bought, with open ground at its middle and beside it: the middle square.
func _plot_spot(near: Vector2i) -> Vector2i:
	var e := Session.engine
	for r in 40:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var m := near + Vector2i(dx, dy)
				if not e.in_bounds(m) or BRK.town_at(e, m) == Adventure.NO_TOWN or BLD.plot_buy_problem(e, m) != "":
					continue
				var s := m + Vector2i(0, 1)
				if BLD.open_ground(e, m) and e.creature_at(m).is_empty() and e.in_bounds(s) and e.cell(s) == EngineBase.FLOOR and e.creature_at(s).is_empty():
					return m
	return Vector2i(-1, -1)
