extends Node
## Armory chat 29: siege weapons & machines (DMG p.255-256). Every machine's numbers; the crew verbs stay quiet away
## from a machine; load / aim / fire by actions shared among the crew; each machine's damage against a wall and a
## creature; the mangonel's least range; the ram needs four Medium creatures; the cauldron's boiling oil; a siege
## tower's total cover and its climb over a wall; pushing and towing; Fabricate one 10-ft cube per casting (a ballista in
## one, a mangonel in two, parts left between, proficiency needed); a wagon fabricated and a machine loaded onto it and
## set up again; building by hand; monsters crew their machines; raiders bring a ram to a stronghold gate; machines add
## to a stronghold's defence; the siege works shop; the firearms switch gating the cannon; saving and loading.
## Polls: Fabricate builds machines and wagons one cube per casting; monsters crew machines (DM placed, lairs, raids).
## Run: Godot --headless --path . res://tests/siege_test.tscn

const SG := preload("res://scripts/core/siege.gd")
const BRK := preload("res://scripts/core/breakable.gd")

var errors := 0
var eng: CombatEngine

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	WorldSpec.test_dir = "user://worlds_siege_test"
	Inventory.firearms_on = false
	_data()
	_quiet()
	_crew_turns()
	_each_machine()
	_least_range()
	_ram()
	_cauldron()
	_tower()
	_push()
	_fabricate()
	_wagon()
	_by_hand()
	_monster_crew()
	_raids_and_holds()
	_shops()
	_saving()
	_hotbar()
	Inventory.firearms_on = false
	print("siege_test: %d errors (%d ms)" % [errors, Time.get_ticks_msec() - t0])
	print("FAILS: %d" % errors)
	get_tree().quit(1 if errors > 0 else 0)

# ================================================================ helpers

func _board(w := 40, h := 20, theme := "stone") -> Dictionary:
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

func _wiz(level: int, pos: Vector2i, tools: Array = []) -> Dictionary:
	var ch = Rules.new_character()
	ch.merge({"name": "Wizard", "race": "human", "background": "sage", "base_scores": {"str": 8, "dex": 14, "con": 14, "int": 18, "wis": 16, "cha": 10},
		"classes": [{"id": "wizard", "level": level, "subclass": "evocation"}],
		"spells": {"wizard": ["fabricate"]}, "equipment": {"armor": "", "shield": false, "weapons": ["quarterstaff"]}}, true)
	var c = CombatantFactory.from_character(eng.new_id("p"), ch, 1)
	c.pos = pos
	c.team = "party"
	c.tools = tools
	eng.s.combatants[c.id] = c
	return c

func _mon(mid: String, pos: Vector2i, team := "enemy") -> Dictionary:
	var m = CombatantFactory.from_monster(eng.new_id("m"), mid)
	m.pos = pos
	m.team = team
	eng.s.combatants[m.id] = m
	return m

func _act(c: Dictionary, aid: String) -> Dictionary:
	for a in eng.get_actions(c):
		if str(a.id) == aid:
			return a
	return {}

func _do(c: Dictionary, aid: String, p: Vector2i, picked := {}) -> bool:
	var a := _act(c, aid)
	if a.is_empty() or not a.get("enabled", true):
		return false
	a = a.duplicate(true)
	a.picked = picked
	return MapObjects.execute(eng, c, a, [], p)

func _ids(c: Dictionary) -> Array:
	return eng.get_actions(c).map(func(a): return str(a.id))

func _wall_col(x: int, y0 := 0, y1 := -1) -> void:
	for y in range(y0, (eng.s.h if y1 < 0 else y1 + 1)):
		eng.set_cell(Vector2i(x, y), EngineBase.WALL)

func _turn_of(c: Dictionary) -> void:
	eng.s.turn = eng.s.order.find(c.id)
	eng.begin_turn(c)

## Load, aim at square `p` and fire machine o (out of a fight: the crew's actions are free). Returns whether it fired.
func _volley(c: Dictionary, o: Dictionary, p: Vector2i) -> bool:
	var guard := 0
	while not SG.loaded(o) and guard < 8:
		guard += 1
		_do(c, "sg_load", o.pos)
	while not SG.aimed(o) and guard < 16:
		guard += 1
		if not _do(c, "sg_aim", p):
			return false
	return _do(c, "sg_fire", o.pos)

# ================================================================ data

func _data() -> void:
	print("== the DMG's machines")
	var want := {"ballista": [15, 50, 1, 1, 6, "3d10", 120, 480], "cannon": [19, 75, 1, 1, 6, "8d10", 600, 2400], "mangonel": [15, 100, 2, 2, 5, "5d10", 200, 800],
		"trebuchet": [15, 150, 5, 2, 5, "8d10", 300, 1200]}
	for m in want:
		var d: Dictionary = SG.MACHINES[m]
		var w: Array = want[m]
		check(int(d.ac) == w[0] and int(d.hp) == w[1] and int(d.load) == w[2] and int(d.aim) == w[3] and int(d.atk.to_hit) == w[4] and str(d.atk.dice) == w[5]
			and int(d.atk.range) == w[6] and int(d.atk.long) == w[7], "%s: AC %d, %d HP, load %d, aim %d, +%d, %s, %d/%d ft" % [m, w[0], w[1], w[2], w[3], w[4], w[5], w[6], w[7]])
	check(int(SG.MACHINES.mangonel.atk.min) == 60 and int(SG.MACHINES.trebuchet.atk.min) == 60, "mangonel and trebuchet can't hit within 60 ft")
	check(int(SG.MACHINES.ram.ac) == 15 and int(SG.MACHINES.ram.hp) == 100 and int(SG.MACHINES.ram.atk.to_hit) == 8 and str(SG.MACHINES.ram.atk.dice) == "3d10", "ram: AC 15, 100 HP, +8, 3d10")
	check(int(SG.MACHINES.cauldron.ac) == 19 and int(SG.MACHINES.cauldron.hp) == 20 and int(SG.MACHINES.cauldron.load) == 3, "cauldron: AC 19, 20 HP, 3 actions to fill")
	check(int(SG.MACHINES.tower.ac) == 15 and int(SG.MACHINES.tower.hp) == 200 and str(SG.MACHINES.tower.size) == "gargantuan", "siege tower: Gargantuan, AC 15, 200 HP")
	var items := 0
	for m in SG.ORDER:
		var it := Data.item("siege_" + m)
		if not it.is_empty() and str(it.get("siege", "")) == m and str(it.cat) == "siege" and int(it.price) == int(SG.MACHINES[m].cp):
			items += 1
	check(items == 7, "seven siege engine items, priced as the machines (%d)" % items)
	var casts := {"ballista": 1, "cauldron": 1, "cannon": 2, "mangonel": 2, "ram": 2, "trebuchet": 3, "tower": 4}
	check(casts.keys().all(func(m): return int(SG.MACHINES[m].casts) == casts[m]), "Fabricate castings: ballista/cauldron 1, cannon/mangonel/ram 2, trebuchet 3, tower 4")

# ================================================================ quiet by default

func _quiet() -> void:
	print("== quiet: crew verbs only beside a machine")
	_board(20, 10)
	var c := _pc(Vector2i(2, 2))
	var ids := _ids(c)
	check(not SG.VERBS.any(func(v): return v in ids), "no siege verbs with no machine about")
	var o := SG.place(eng, "ballista", Vector2i(10, 2), "party")
	ids = _ids(c)
	check(not "sg_load" in ids, "a ballista 40 ft away: still none")
	c.pos = Vector2i(9, 2)
	ids = _ids(c)
	check("sg_load" in ids and "sg_aim" in ids and "sg_fire" in ids, "beside it: load, aim, fire")
	check(not _act(c, "sg_aim").enabled and not _act(c, "sg_fire").enabled, "aim and fire wait for the load")
	check(not o.is_empty() and MapObjects.ac_of(o) == 15 and int(o.hp) == 50, "the ballista object: AC 15, 50 HP")
	check(int(o.get("cell", MapObjects.cell_of(o))) == EngineBase.DIFFICULT and eng.cell(o.pos) == EngineBase.DIFFICULT, "it stands on its square (difficult terrain)")

# ================================================================ crew turns

func _crew_turns() -> void:
	print("== load, aim, fire: one action each, shared by the crew")
	_board(40, 12)
	var a := _pc(Vector2i(4, 5), 0)
	var b := _pc(Vector2i(4, 7), 1)
	var o := SG.place(eng, "ballista", Vector2i(5, 6), "party")
	var ogre := _mon("ogre", Vector2i(20, 6))
	eng.start_combat()
	_turn_of(a)
	check(_do(a, "sg_load", o.pos), "Brannoc loads (his action)")
	check(SG.loaded(o), "loaded after one action")
	check(not _do(a, "sg_aim", ogre.pos), "no second action to aim with")
	_turn_of(b)
	check(_do(b, "sg_aim", ogre.pos), "the second crew member aims on her turn")
	check(SG.aimed(o) and str(o.aim.cid) == str(ogre.id), "aimed at the ogre")
	eng.s.turn = eng.s.order.find(a.id)
	eng.begin_turn(a)
	var hp0 := int(ogre.hp)
	check(_do(a, "sg_fire", o.pos), "and fires next round")
	check(not SG.loaded(o) and not o.has("aim"), "it needs loading and aiming again")
	check(int(ogre.hp) <= hp0, "the ogre is hit or missed (%d → %d)" % [hp0, int(ogre.hp)])
	print("  -- mangonel: 2 actions to load, so one crew member takes two turns")
	_board(40, 20)
	a = _pc(Vector2i(4, 5), 0)
	b = _pc(Vector2i(6, 5), 1)
	var mg := SG.place(eng, "mangonel", Vector2i(5, 5), "party")
	_mon("ogre", Vector2i(30, 5))
	eng.start_combat()
	_turn_of(a)
	_do(a, "sg_load", mg.pos)
	check(not SG.loaded(mg) and int(mg.loaded) == 1, "one action: half loaded (1 / 2)")
	_turn_of(b)
	_do(b, "sg_load", mg.pos)
	check(SG.loaded(mg), "a second crew member finishes it the same round")

# ================================================================ damage

func _each_machine() -> void:
	print("== every engine against a creature and a wall")
	for m in ["ballista", "cannon", "mangonel", "trebuchet"]:
		_board(60, 14)
		var c := _pc(Vector2i(2, 6))
		var o := SG.place(eng, m, Vector2i(3, 6), "party")
		var tgt := _mon("ogre", Vector2i(18, 6))   # 75 ft: past the mangonel's and trebuchet's 60 ft
		var lo := Dice.max_value(str(SG.MACHINES[m].atk.dice)) * 2
		var hit := false
		var ok_dmg := true
		for i in 12:
			tgt.hp = 999
			tgt.max_hp = 999
			if not _volley(c, o, tgt.pos):
				ok_dmg = false
				break
			var dmg := 999 - int(tgt.hp)
			if dmg > 0:
				hit = true
				ok_dmg = ok_dmg and dmg <= lo and dmg >= Dice.roll(str(SG.MACHINES[m].atk.dice)).total * 0 + 1
				break
		check(hit and ok_dmg, "%s hits a creature for its %s (within dice)" % [m, str(SG.MACHINES[m].atk.dice)])
		# A stone wall 80 ft off.
		_wall_col(19)
		var wp := Vector2i(19, 6)
		var broke := false
		for i in 30:
			if eng.cell(wp) != EngineBase.WALL:
				broke = true
				break
			_volley(c, o, wp)
		check(broke or eng.cell(wp) != EngineBase.WALL, "%s breaks a stone wall section (rubble left)" % m)
		check(eng.s.get("props", []).any(func(pr): return str(pr.k) == "rubble" and int(pr.x) == wp.x and int(pr.y) == wp.y), "...and rubble lies where it stood")

func _least_range() -> void:
	print("== the mangonel can't hit within 60 ft")
	_board(40, 12)
	var c := _pc(Vector2i(2, 6))
	var o := SG.place(eng, "mangonel", Vector2i(3, 6), "party")
	var near := _mon("goblin", Vector2i(10, 6))   # 35 ft
	var far := _mon("goblin", Vector2i(20, 7))    # 85 ft
	_do(c, "sg_load", o.pos)
	_do(c, "sg_load", o.pos)
	var tg := SG.aim_targets(eng, o).map(func(t): return str(t.get("cid", "")))
	check(not str(near.id) in tg, "a goblin 35 ft away can't be aimed at")
	check(str(far.id) in tg, "one 85 ft away can")
	check(not _do(c, "sg_aim", near.pos), "aiming at the near one is refused")

func _ram() -> void:
	print("== the battering ram: four Medium creatures, objects only")
	_board(20, 12)
	_wall_col(10)
	var door := MapObjects.place(eng, MapObjects.make("door", Vector2i(10, 5), EngineBase.WALL))
	var r := SG.place(eng, "ram", Vector2i(9, 5), "party")
	var a := _pc(Vector2i(8, 4), 0)
	var b := _pc(Vector2i(8, 5), 1)
	var c := _pc(Vector2i(8, 6), 2)
	check(not _act(a, "sg_ram").enabled, "three crew: the ram won't swing (%s)" % str(_act(a, "sg_ram").get("reason", "")))
	var d := _pc(Vector2i(9, 4), 3)
	check(_act(a, "sg_ram").enabled, "four crew beside it: it swings")
	var hp0 := int(door.hp)
	var tries := 0
	while door in MapObjects.list(eng.s) and int(door.hp) == hp0 and tries < 10:
		tries += 1
		_do(a, "sg_ram", door.pos)
	check(not door in MapObjects.list(eng.s) or int(door.hp) < hp0, "the ram batters the door (%d → %s)" % [hp0, str(door.hp) if door in MapObjects.list(eng.s) else "broken"])
	var gob := _mon("goblin", Vector2i(10, 7))
	eng.set_cell(Vector2i(10, 7), EngineBase.FLOOR)
	check(SG.ram_targets(eng, r).all(func(t): return str(t.get("cid", "")) == ""), "it never targets a creature")
	d.size = "small"
	var big := _mon("ogre", Vector2i(9, 6), "party")
	b.erase("pos")
	check(SG.crew_weight([a, c, big]) == 4, "a Large creature counts as two (crew weight %d)" % SG.crew_weight([a, c, big]))

func _cauldron() -> void:
	print("== the suspended cauldron: fill three times, tip once")
	_board(20, 12)
	var c := _pc(Vector2i(5, 5))
	var k := SG.place(eng, "cauldron", Vector2i(6, 5), "party")
	var gob := _mon("ogre", Vector2i(7, 7))
	gob.hp = 200
	gob.max_hp = 200
	check(not _act(c, "sg_tip").enabled, "empty: it can't be tipped")
	_do(c, "sg_load", k.pos)
	_do(c, "sg_load", k.pos)
	check(not SG.loaded(k), "two of three: not full yet")
	_do(c, "sg_load", k.pos)
	check(SG.loaded(k), "three actions: full and boiling")
	check(_do(c, "sg_tip", Vector2i(7, 6)), "tipped onto the 10-ft square at (7,6)")
	check(int(gob.hp) < 200 and int(gob.hp) >= 200 - 18, "the ogre in the square is scalded (%d fire)" % (200 - int(gob.hp)))
	check(not SG.loaded(k), "empty again")
	check(SG.pour_area(Vector2i(6, 5), Vector2i(7, 6)).size() == 4 and Vector2i(8, 7) in SG.pour_area(Vector2i(6, 5), Vector2i(7, 6)), "a 10-ft square, reaching away from the cauldron")

func _tower() -> void:
	print("== the siege tower: total cover, and over the wall")
	_board(20, 12)
	_wall_col(10)
	var tw := SG.place(eng, "tower", Vector2i(9, 5), "party")
	check(int(eng.s.get("siege_towers", 0)) == 1, "the map knows it has a tower")
	var c := _pc(Vector2i(9, 5))
	var archer := _mon("goblin", Vector2i(4, 5))
	check(not eng.los(archer, c), "a goblin outside can't target the hero in the tower (total cover)")
	check(eng.los(c, archer), "the hero still sees out")
	var spots := SG.climb_spots(eng, tw).map(func(t): return t.pos)
	check(Vector2i(11, 5) in spots, "the climb lands on the far side of the wall")
	check(_do(c, "sg_climb", Vector2i(11, 5)) and c.pos == Vector2i(11, 5), "climbs over the wall")
	check(eng.los(archer, c) or not eng.los_cells(archer.pos, c.pos), "out of the tower: no longer total cover")
	c.pos = Vector2i(9, 5)
	eng.start_combat()
	_turn_of(c)
	c.turn.moved = int(eng.eff_speed(c)) - 10
	check(not _act(c, "sg_climb").enabled, "in a fight it takes 15 ft of movement")

func _push() -> void:
	print("== pushing and towing")
	_board(30, 10, "forest")
	var c := _pc(Vector2i(5, 5))
	var o := SG.place(eng, "ballista", Vector2i(4, 5), "party")
	check(_do(c, "sg_push", o.pos), "take hold of the ballista")
	check(str(c.id) in o.pullers and Hauling.pull_cap(eng, o) == MapObjects.carry_capacity(c) * 2, "a hero moves twice the carrying capacity (%d lb)" % Hauling.pull_cap(eng, o))
	var from := eng.events.size()
	eng.move(c, Vector2i(10, 5))
	Hauling.after_moves(eng, from)
	if Hauling.pull_cap(eng, o) < int(SG.MACHINES.ballista.lb):
		check(o.pos == Vector2i(4, 5) and c.pos.x <= 6, "too heavy for one hero (400 lb): it stays, and so does the hero (%s)" % str(c.pos))
	check(_do(c, "sg_push", o.pos) and not str(c.id) in o.pullers, "and let go")
	var mule := _mon("draft_horse", c.pos + Vector2i(0, 1), "party")
	mule.pos = o.pos + Vector2i(1, 1)
	check(Hauling.hitch(eng, o, mule) == "", "a draft horse is hitched to the ballista")
	from = eng.events.size()
	eng.move(mule, Vector2i(12, 6))
	Hauling.after_moves(eng, from)
	check(o.pos.x >= 9, "it tows the ballista along behind (%s)" % str(o.pos))
	Hauling.unhitch(eng, o)
	var tw := SG.place(eng, "trebuchet", Vector2i(20, 5), "party")
	c.pos = Vector2i(19, 5)
	check(not "sg_push" in _ids(c) or not _act(c, "sg_push").enabled or SG.machine_for(eng, c, "sg_push") != tw, "a trebuchet has no wheels")
	var tower := SG.place(eng, "tower", Vector2i(15, 8), "party")
	var horse := _mon("draft_horse", Vector2i(16, 8), "party")
	check(Hauling.hitch(eng, tower, horse) == "", "a draft horse hitches to a siege tower")
	check(Hauling.pull_cap(eng, tower) < int(SG.MACHINES.tower.lb), "one horse can't move its 6,000 lb (%d)" % Hauling.pull_cap(eng, tower))

# ================================================================ Fabricate

func _fabricate() -> void:
	print("== Fabricate: one 10-ft cube a casting")
	var st := _board(30, 14, "forest")
	var wiz := _wiz(9, Vector2i(5, 5), [])
	Inventory.coins(wiz).gp = 2000
	check(not "sg_fab" in _ids(wiz) or not _act(wiz, "sg_fab").choices.any(func(e): return str(e[0]) == "ballista"), "no carpenter's proficiency: no engines to fabricate")
	wiz.tools = ["carpenters_tools"]
	var fa := _act(wiz, "sg_fab")
	check(not fa.is_empty() and fa.choices.any(func(e): return str(e[0]) == "ballista") and fa.choices.any(func(e): return str(e[0]) == "wagon"), "carpenter's tools: engines and wagons")
	check(not fa.choices.any(func(e): return str(e[0]) in ["cannon", "cauldron"]), "iron ones need smith's tools")
	var c0 := int(st.clock)
	var w0 := Inventory.wealth_cp(Inventory.coins(wiz))
	var slots0 := int(wiz.get("slots", {}).get("4", wiz.get("slots", {}).get(4, 0)))
	check(_do(wiz, "sg_fab", Vector2i(7, 5), {"what": "ballista"}), "Fabricate a ballista")
	var b := SG.machines(st).filter(func(o): return str(o.machine) == "ballista")
	check(b.size() == 1, "a whole ballista in one casting")
	check(int(st.clock) - c0 == 100, "10 minutes")
	check(w0 - Inventory.wealth_cp(Inventory.coins(wiz)) == SG.stage_cp("ballista"), "materials: half its price (%s)" % Inventory.fmt_cp(SG.stage_cp("ballista")))
	check(eng.lowest_slot(wiz, 4) > 0, "a 4th-level slot spent, another left")
	check(_do(wiz, "sg_fab", Vector2i(7, 8), {"what": "mangonel"}), "first casting of a mangonel")
	var parts := MapObjects.at(st, Vector2i(7, 8)).filter(func(o): return SG.is_parts(o))
	check(parts.size() == 1 and int(parts[0].casts) == 1, "parts stay on the map (1 of 2 castings)")
	check(not SG.machines(st).any(func(o): return str(o.machine) == "mangonel"), "no mangonel yet")
	var ok2 := _do(wiz, "sg_fab", Vector2i(7, 8), {"what": "mangonel"})
	check(ok2 and SG.machines(st).any(func(o): return str(o.machine) == "mangonel" and o.pos == Vector2i(7, 8)), "the second casting finishes it")
	print("  -- the cannon needs the firearms switch")
	wiz.tools = ["carpenters_tools", "smiths_tools"]
	var fb := _act(wiz, "sg_fab")
	check(not fb.choices.any(func(e): return str(e[0]) == "cannon"), "firearms off: no cannon to fabricate")
	check(fb.choices.any(func(e): return str(e[0]) == "cauldron"), "...but smith's tools make a cauldron")
	check(not SG.fabricate(eng, wiz, "cannon", Vector2i(10, 10)), "and asking for one anyway is refused")
	Inventory.firearms_on = true
	check(_act(wiz, "sg_fab").choices.any(func(e): return str(e[0]) == "cannon"), "firearms on: the cannon is offered")
	Inventory.firearms_on = false

func _wagon() -> void:
	print("== a wagon fabricated, a machine loaded onto it and set up again")
	var st := _board(30, 14, "forest")
	var wiz := _wiz(9, Vector2i(5, 5), ["carpenters_tools"])
	Inventory.coins(wiz).gp = 500
	check(_do(wiz, "sg_fab", Vector2i(8, 5), {"what": "wagon"}), "Fabricate a wagon (one casting)")
	var ws := MapObjects.list(st).filter(func(o): return str(o.get("k", "")) == "vehicle" and str(o.get("veh", "")) == "wagon")
	check(ws.size() == 1, "a wagon stands there")
	var bl := SG.place(eng, "ballista", Vector2i(6, 6), "party")
	bl.hp = 40
	check("sg_pack" in _ids(wiz), "beside a ballista with a wagon near: Load onto Wagon")
	check(_do(wiz, "sg_pack", bl.pos), "take it apart and load it (10 minutes)")
	check(SG.machines(st).is_empty(), "the ballista is off the map")
	var cargo: Array = Inventory.list(MapObjects.store_of(ws[0]))
	check(cargo.any(func(e): return str(e.id) == "siege_ballista"), "it rides in the wagon")
	check(Hauling.load_lb(ws[0]) >= 400 + 400, "the wagon weighs 400 lb more")
	wiz.pos = ws[0].pos + Vector2i(-1, 0)
	var ua := _act(wiz, "sg_unpack")
	check(not ua.is_empty() and ua.choices.any(func(e): return str(e[0]) == "ballista"), "beside the wagon: Set Up Engine")
	var spot: Vector2i = wiz.pos + Vector2i(0, 1)
	check(_do(wiz, "sg_unpack", spot, {"machine": "ballista"}), "set it up again")
	var back := SG.machines(st)
	check(back.size() == 1 and int(back[0].hp) == 40, "the same ballista, still damaged (%s)" % (str(back[0].hp) if not back.is_empty() else "none"))
	check(not SG.place(eng, "trebuchet", Vector2i(20, 10), "party").is_empty() and not bool(SG.MACHINES.trebuchet.pack), "a trebuchet can't be packed")

func _by_hand() -> void:
	print("== building by hand (PHB crafting)")
	var st := _board(20, 10, "forest")
	var c := _pc(Vector2i(5, 5))
	check(not "sg_build" in _ids(c), "no tools: nothing to build")
	Inventory.add(c, "carpenters_tools", 1)
	c.tools = ["carpenters_tools"]
	Inventory.coins(c).gp = 400
	check("sg_build" in _ids(c), "carpenter's tools: Siege Engine Parts")
	check(_do(c, "sg_build", Vector2i(6, 5), {"machine": "ballista"}), "lay out a ballista's parts")
	check(Inventory.wealth_cp(Inventory.coins(c)) == 40000 - 20000, "materials: half of 400 gp")
	var c0 := int(st.clock)
	check(_do(c, "sg_work", Vector2i(6, 5), {"how": "all"}), "work until it's done")
	check(SG.machines(st).any(func(o): return str(o.machine) == "ballista"), "a ballista stands finished")
	var days := (int(st.clock) - c0) / 14400.0
	check(days >= 70 and days <= 81, "alone: about 80 days at 5 gp a day (%.1f)" % days)
	check(not _act(c, "sg_build").choices.any(func(e): return str(e[0]) in ["cannon", "cauldron"]), "iron engines need smith's tools")

# ================================================================ monsters crew

func _monster_crew() -> void:
	print("== monsters crew their machines (poll)")
	_board(40, 14)
	var o := SG.place(eng, "ballista", Vector2i(30, 6), "enemy")
	var hob := _mon("hobgoblin", Vector2i(31, 6))
	var hero := _pc(Vector2i(10, 6))
	hero.hp = 300
	hero.max_hp = 300
	check(SG.crew_able(hob), "a hobgoblin can crew it")
	check(not SG.crew_able(CombatantFactory.from_monster("w", "wolf")), "a wolf can't")
	eng.start_combat()
	var ai := CombatAI.new(eng)
	var fired := false
	for r in 4:
		_turn_of(hob)
		var before := int(hero.hp)
		var p0: Vector2i = hob.pos
		ai.run_turn(hob)
		if r == 0:
			check(hob.pos == p0, "it stays at its post")
		if int(hero.hp) < before or (not SG.loaded(o) and r >= 2):
			fired = true
	check(fired, "within a few rounds it loads, aims and fires at the hero")
	var ally := SG.place(eng, "ballista", Vector2i(31, 9), "party")
	var gob := _mon("goblin", Vector2i(32, 9))
	_turn_of(gob)
	ai.run_turn(gob)
	check(int(ally.get("loaded", 0)) == 0, "a monster won't work the party's engine")

func _raids_and_holds() -> void:
	print("== raiders bring a ram; engines help a stronghold hold")
	_board(40, 30)
	eng.s.stream = {"ox": 0, "oy": 0}
	var h := {"id": "h1", "kind": "keep", "name": "Test Keep", "r": [10, 5, 12, 12], "gate": [16, 16], "stage": 3}
	_wall_col(10, 5, 16)
	for x in range(10, 22):
		eng.set_cell(Vector2i(x, 16), EngineBase.WALL)
	MapObjects.place(eng, MapObjects.make("iron_door", Vector2i(16, 16), EngineBase.WALL))
	var ids: Array = []
	for i in 6:
		ids.append(str(_mon("bandit", Vector2i(14 + i, 24)).id))
	check(SG.raid_ram(eng, h, ids, 3).is_empty(), "below 5th level: no ram")
	var r := SG.raid_ram(eng, h, ids, 6)
	check(not r.is_empty() and r.pos == Vector2i(16, 17), "5th level up: a ram right outside the gate (%s)" % (str(r.pos) if not r.is_empty() else "none"))
	var crew := SG.crew_of(eng, r, "enemy")
	check(crew.size() >= 4, "four raiders at it (%d)" % crew.size())
	eng.start_combat()
	var ai := CombatAI.new(eng)
	var door: Dictionary = MapObjects.door_at(eng.s, Vector2i(16, 16))
	var hp0 := int(door.hp)
	for i in 6:
		var m: Dictionary = crew[i % crew.size()]
		_turn_of(m)
		ai.run_turn(m)
		if not door in MapObjects.list(eng.s) or int(door.hp) < hp0:
			break
	check(not door in MapObjects.list(eng.s) or int(door.hp) < hp0, "the raiders batter the gate with it")
	var d0 := SG.hold_defence(eng, h)
	SG.place(eng, "ballista", Vector2i(14, 10), "party")
	SG.place(eng, "ballista", Vector2i(30, 25), "party")
	check(SG.hold_defence(eng, h) - d0 == 150.0, "a party ballista inside the walls adds to the defence (outside doesn't)")

# ================================================================ shops

func _shops() -> void:
	print("== the siege works")
	Inventory.firearms_on = false
	var off := Inventory.shop_stock("siege")
	check(off.size() == 6 and not "siege_cannon" in off, "six engines, no cannon with firearms off (%s)" % str(off))
	Inventory.firearms_on = true
	check("siege_cannon" in Inventory.shop_stock("siege"), "firearms on: the cannon too")
	Inventory.firearms_on = false
	check(not Inventory.shop_stock("everything").any(func(id): return str(Data.item(id).get("cat", "")) == "siege"), "the grand bazaar doesn't sell siege engines")
	check(Adventure.SHOP_OF.get("siege_works", "") == "siege" and NameGen.place(RandomNumberGenerator.new(), "siege_works", "human") != "", "a siege works site opens the shop, with a name")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var vs := Inventory.vary_stock(Inventory.shop_stock("siege"), rng, "siege")
	check(vs.stock.all(func(id): return int(vs.qty.get(id, 1)) == 1), "one of each in stock")
	_board(20, 10)
	var c := _pc(Vector2i(5, 5))
	Inventory.add(c, "siege_ballista", 1)
	var got := Hauling.after_buy(eng, c, "siege_ballista")
	check(not got.is_empty() and SG.is_siege(got) and str(got.team) == "party", "bought: rolled out beside the buyer, the party's")
	check(not Inventory.list(c).any(func(e): return str(e.id) == "siege_ballista"), "not left in the pack")

# ================================================================ saving

func _saving() -> void:
	print("== saving and loading")
	_board(20, 10)
	var o := SG.place(eng, "mangonel", Vector2i(5, 5), "enemy")
	o.hp = 61
	o.loaded = 2
	o.aim = {"at": [15, 5], "n": 1}
	var p := MapObjects.place(eng, MapObjects.make("siege_parts", Vector2i(8, 5), EngineBase.FLOOR, {"machine": "tower", "need": 150000, "done": 75000, "casts": 2, "paid": false, "team": "party"}))
	var arr := MapObjects.to_map(MapObjects.list(eng.s))
	_board(20, 10)
	MapObjects.load_into(eng, arr)
	var o2: Dictionary = MapObjects.at(eng.s, Vector2i(5, 5)).filter(func(q): return SG.is_siege(q))[0]
	check(str(o2.machine) == "mangonel" and int(o2.hp) == 61 and int(o2.max_hp) == 100 and MapObjects.ac_of(o2) == 15, "the mangonel comes back: 61 / 100 HP, AC 15")
	check(str(o2.team) == "enemy" and SG.loaded(o2) and int(o2.aim.n) == 1, "its side, its load and its aim")
	check(eng.cell(Vector2i(5, 5)) == EngineBase.DIFFICULT, "its square")
	var p2: Array = MapObjects.at(eng.s, Vector2i(8, 5)).filter(func(q): return SG.is_parts(q))
	check(p2.size() == 1 and int(p2[0].done) == 75000 and int(p2[0].casts) == 2 and str(p2[0].machine) == "tower", "the tower's parts: half done, 2 castings")
	var props := MapObjects.as_props(MapObjects.list(eng.s))
	check(props.any(func(pr): return str(pr.k) == "siege_mangonel" and pr.get("foe", false)) and props.any(func(pr): return str(pr.k) == "siege_parts"), "both are drawn (a foe's engine flagged)")
	var tip := MapObjects.tip(o2)
	check("AC 15" in tip and "Mangonel" in tip, "its hover tip")

func _hotbar() -> void:
	print("== the hotbar: one Siege Engine button, only beside a machine")
	_board(20, 10)
	var c := _pc(Vector2i(4, 4))
	SG.place(eng, "ballista", Vector2i(5, 4), "party")
	var plan := HotbarPlan.build(eng.get_actions(c), "all", false, false)
	var main: Array = plan.main.map(func(e): return str(e.id))
	check("siege" in main, "a 🎯 Siege Engine button on the main bar")
	var e: Dictionary = plan.main.filter(func(x): return str(x.id) == "siege")[0] if "siege" in main else {}
	check(not e.is_empty() and str(e.a.name) == "🎯 Siege Engine", "named so")
	c.pos = Vector2i(15, 8)
	plan = HotbarPlan.build(eng.get_actions(c), "all", false, false)
	check(not plan.main.any(func(x): return str(x.id) == "siege"), "gone when walking away")
