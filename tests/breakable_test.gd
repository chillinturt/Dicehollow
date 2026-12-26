extends Node
## Building I (armory chat 25): a breakable world. Walls, trees and rock break by the DMG object rules (AC by material,
## HP per 5-ft section, damage thresholds), mason's tools double damage against masonry, Shatter / Fireball /
## Disintegrate / Earthquake break them, a broken square is rubble (difficult terrain) that opens sight and paths, it
## stays broken after streaming out and back and after a reload, a town fines whoever breaks its property in sight of
## a townsperson, and the DM's "Changeable world" switch turns it all off.
## Polls: natural rock breaks, slowly (AC 17, 54 HP, threshold 10); buildings collapse only from Earthquake.
## Run: Godot --headless --path . res://tests/breakable_test.tscn [-- <seed>]

const WalkSpot = preload("res://tests/helpers/walk_spot.gd")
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
	WorldSpec.test_dir = "user://worlds_breakable_test"
	_materials()
	_break_wall()
	_rock_and_tools()
	_spells()
	_earthquake()
	_switch()
	_quiet()
	_lasting()
	_town_fines()
	print("breakable_test: %d errors (%d ms)" % [errors, Time.get_ticks_msec() - t0])
	print("FAILS: %d" % errors)
	get_tree().quit(1 if errors > 0 else 0)

# ================================================================ helpers

func _board(w := 16, h := 10, theme := "stone") -> Dictionary:
	var st := EngineBase.new_state(w, h)
	st.theme = theme
	eng = CombatEngine.new(st)
	return st

func _pc(pos: Vector2i, idx := 0) -> Dictionary:
	var c = CombatantFactory.from_character(eng.new_id("p"), CharacterStore.premades()[idx], 1)
	c.pos = pos
	eng.s.combatants[c.id] = c
	return c

func _char(cls: String, level: int, spells: Array, scores: Dictionary) -> Dictionary:
	var ch = Rules.new_character()
	ch.merge({"name": cls.capitalize(), "race": "human", "background": "sage", "base_scores": scores,
		"classes": [{"id": cls, "level": level, "subclass": "evocation" if cls == "wizard" else "tempest"}],
		"spells": {cls: spells}, "equipment": {"armor": "", "shield": false, "weapons": ["quarterstaff"]}}, true)
	return ch

func _add(ch: Dictionary, pos: Vector2i, team := "party") -> Dictionary:
	var c = CombatantFactory.from_character(eng.new_id("p"), ch, 1)
	c.pos = pos
	c.team = team
	eng.s.combatants[c.id] = c
	return c

func _mon(mid: String, pos: Vector2i) -> Dictionary:
	var m = CombatantFactory.from_monster(eng.new_id("m"), mid)
	m.pos = pos
	eng.s.combatants[m.id] = m
	return m

## A wall line across x = col (every row), the rest floor.
func _wall_col(col: int) -> void:
	for y in int(eng.s.h):
		eng.set_cell(Vector2i(col, y), EngineBase.WALL)

func _hit(p: Vector2i, amt: int, type := "bludgeoning", src := {}) -> Dictionary:
	var o := BRK.section_at(eng, p)
	if o.is_empty():
		return {}
	o = BRK.materialize(eng, o)
	MapObjects.damage(eng, o, [{"amount": amt, "type": type}], src)
	return o

func _section(p: Vector2i) -> Dictionary:
	for o in MapObjects.at(eng.s, p):
		if BRK.is_section(o):
			return o
	return {}

# ================================================================ materials

func _materials() -> void:
	print("== materials: what each wall square is made of (DMG p.246-247)")
	var st := _board(12, 8, "stone")
	var p := Vector2i(5, 3)
	eng.set_cell(p, EngineBase.WALL)
	check(BRK.material_at(eng, p) == "stone", "a dungeon's wall is masonry")
	var o := BRK.section_at(eng, p)
	check(MapObjects.ac_of(o) == 17 and int(o.max_hp) == 27 and int(o.threshold) == 5, "stone wall: AC 17, 27 HP a section, damage threshold 5")
	check(o.get("virtual", false) and MapObjects.at(st, p).is_empty(), "an unhit wall has no object yet (a stand-in until the first hit)")
	check(MapObjects.name_of(o) == "Stone wall", "named for its material")
	check(BRK.material_at(eng, Vector2i(4, 3)) == "", "a floor square is not a wall")
	st.theme = "cave"
	check(BRK.material_at(eng, p) == "rock", "a cave's wall is solid rock")
	st.theme = "forest"
	check(BRK.material_at(eng, p) == "tree", "a forest's wall is a tree")
	st.theme = "snow"
	check(BRK.material_at(eng, p) == "ice", "a snowfield's ridge is ice (AC %d)" % int(BRK.MATS.ice.ac))
	st.theme = "stone"
	var g := PackedByteArray()
	g.resize(int(st.w) * int(st.h))
	g[p.y * int(st.w) + p.x] = MapGenerator.G_PLANK
	st.ground = g
	check(BRK.material_at(eng, p) == "wood", "a timber-frame wall (planks under it) is wood")
	g[p.y * int(st.w) + p.x] = MapGenerator.G_BIOME + MapGenerator.BIOME_THEMES.find("cave")
	st.ground = g
	check(BRK.material_at(eng, p) == "rock", "an Adventure map's cave ground: rock")
	g[p.y * int(st.w) + p.x] = 0
	st.ground = g
	st.props = [{"k": "tree", "x": p.x, "y": p.y}]
	check(BRK.material_at(eng, p) == "tree", "a tree drawn on the square makes it a tree")
	st.props = []
	MapObjects.place(eng, MapObjects.make("door", Vector2i(6, 3)))
	check(BRK.material_at(eng, Vector2i(6, 3)) == "", "a door is an object of its own, not a wall section")
	check(MATS_ok(), "every material has AC, HP and a prop it leaves")

func MATS_ok() -> bool:
	for k in BRK.MATS:
		var d: Dictionary = BRK.MATS[k]
		if int(d.ac) <= 0 or int(d.hp) <= 0 or not str(d.left) in ["rubble", "stump"]:
			return false
	return true

# ================================================================ breaking a wall

func _break_wall() -> void:
	print("== a wall section takes damage and breaks, leaving rubble that opens sight and paths")
	var st := _board(16, 10, "stone")
	_wall_col(6)
	var hero := _pc(Vector2i(5, 4))
	hero.scores.str = 18
	hero.mods.str = 4
	var smash := eng.find_action(hero, "obj_smash")
	check(not smash.is_empty(), "Attack Object is offered with only walls about")
	check(smash.get("more", false), "and it sits in the More fold (no new button on the bar)")
	var plan := HotbarPlan.build(eng.get_actions(hero), "all", false, false)
	check(plan.more.any(func(e): return str(e.id) == "obj_smash") and not plan.main.any(func(e): return str(e.id) == "obj_smash"), "the hotbar puts it under More")
	var w := Vector2i(6, 4)
	var tg := MapObjects.valid_targets(eng, hero, smash)
	check(tg.any(func(o): return o.pos == w), "the wall square in reach is a target")
	check(not tg.any(func(o): return o.pos == Vector2i(6, 9)), "a wall square out of reach is not")
	check(not MapObjects.target_at(eng, hero, smash, w).is_empty(), "aiming at it finds it")
	# Threshold: a blow under 5 does nothing.
	var o := _hit(w, 4)
	check(int(o.hp) == 27 and o in MapObjects.list(st), "4 damage is under the stone wall's damage threshold: nothing (DMG p.247)")
	check(MapObjects.damage(eng, o, [{"amount": 50, "type": "poison"}]) == 0, "walls are immune to poison and psychic damage")
	MapObjects.damage(eng, o, [{"amount": 10, "type": "slashing"}])
	check(int(o.hp) == 17, "10 damage goes through (17 / 27 left)")
	check(MapObjects.as_props([o]).any(func(pr): return pr.k == "cracked_wall"), "a damaged section is drawn cracked")
	check(not eng.los_cells(Vector2i(5, 4), Vector2i(8, 4)), "the wall blocks sight")
	# Swing until it breaks (real attacks through the action).
	var tries := 0
	while eng.cell(w) == EngineBase.WALL and tries < 80:
		eng.execute(hero.id, "obj_smash", {"cell": w})
		tries += 1
	check(eng.cell(w) == EngineBase.DIFFICULT, "hitting it enough breaks it (%d swings)" % tries)
	check(st.props.any(func(pr): return pr.k == "rubble" and int(pr.x) == w.x and int(pr.y) == w.y), "it leaves rubble")
	check(eng.is_difficult(w, hero), "rubble is difficult terrain")
	check(_section(w).is_empty(), "the section is gone")
	check(eng.los_cells(Vector2i(5, 4), Vector2i(8, 4)), "sight runs through the gap now")
	var reach: Dictionary = eng.reachable(hero, 30)
	check(reach.has(Vector2i(7, 4)), "and a path does")
	# Light: a lamp beyond the wall now lights this side.
	var st2 := _board(16, 10, "stone")
	st2.light = "dark"
	_wall_col(6)
	MapObjects.place(eng, MapObjects.make_lamp(Vector2i(8, 4), 20, 10))
	var before := int(Lighting.maps(eng).grid[4 * 16 + 4])
	_hit(Vector2i(6, 4), 100)
	var after := int(Lighting.maps(eng).grid[4 * 16 + 4])
	check(after > before, "light shines through the broken wall (%d -> %d)" % [before, after])
	# A tree leaves a stump, and its drawing goes.
	var st3 := _board(12, 8, "forest")
	eng.set_cell(Vector2i(5, 3), EngineBase.WALL)
	st3.props = [{"k": "tree", "x": 5, "y": 3}]
	_hit(Vector2i(5, 3), 100, "slashing")
	check(eng.cell(Vector2i(5, 3)) == EngineBase.DIFFICULT and st3.props.any(func(pr): return pr.k == "stump") and not st3.props.any(func(pr): return pr.k == "tree"),
		"a felled tree leaves a stump (difficult terrain) and the tree is gone")

# ================================================================ rock and mason's tools

func _rock_and_tools() -> void:
	print("== poll: natural rock breaks, slowly; mason's tools double damage against masonry (XGtE)")
	_board(12, 8, "cave")
	var p := Vector2i(5, 3)
	eng.set_cell(p, EngineBase.WALL)
	var o := _hit(p, 9)
	check(int(o.max_hp) == 54 and int(o.hp) == 54, "rock: 54 HP a section, 9 damage is under its threshold of 10")
	MapObjects.damage(eng, o, [{"amount": 12, "type": "bludgeoning"}])
	check(int(o.hp) == 42, "12 goes through")
	var hero := _pc(Vector2i(4, 3))
	var atk := {"name": "Warhammer", "damage": [{"dice": "1d8", "type": "bludgeoning"}]}
	var stone := BRK.setup({"k": "wall_section"}, "stone")
	var rock := BRK.setup({"k": "wall_section"}, "rock")
	hero.tools = []
	check(BRK.mult(hero, stone, atk) == 1, "without mason's tools: normal damage")
	hero.tools = ["masons_tools"]
	check(BRK.mult(hero, stone, atk) == 2, "proficient with mason's tools: double damage against masonry")
	check(BRK.mult(hero, rock, atk) == 1, "but not against natural rock")
	check(BRK.mult(hero, stone, {"name": "Fire Bolt", "spell_attack": true}) == 1, "and not with a spell")

# ================================================================ spells

func _spells() -> void:
	print("== spells: Shatter, Fireball on wood, Disintegrate")
	var scores := {"str": 8, "dex": 14, "con": 14, "int": 18, "wis": 12, "cha": 16}
	# Shatter: a stone wall in its area takes the damage.
	var st := _board(20, 12, "stone")
	_wall_col(10)
	var wiz := _add(_char("wizard", 11, ["shatter", "fireball", "disintegrate", "fire_bolt"], scores), Vector2i(4, 5))
	var dummy := _mon("goblin", Vector2i(18, 11))
	dummy.team = "enemy"
	eng.start_combat()
	eng.s.turn = eng.s.order.find(wiz.id)
	eng.begin_turn(wiz)
	eng.execute(wiz.id, "sp:shatter", {"cell": Vector2i(9, 5), "slot": 2})
	var hurt := 0
	for y in range(3, 8):
		var o := _section(Vector2i(10, y))
		if not o.is_empty() and int(o.hp) < int(o.max_hp) or eng.cell(Vector2i(10, y)) != EngineBase.WALL:
			hurt += 1
	check(hurt >= 3, "Shatter damages the wall sections it reaches (%d)" % hurt)
	check(_section(Vector2i(10, 0)).is_empty() and eng.cell(Vector2i(10, 0)) == EngineBase.WALL, "but not wall outside its area")
	# Fireball: trees burn, stone doesn't.
	_board(24, 14, "forest")
	for y in range(3, 8):
		eng.set_cell(Vector2i(12, y), EngineBase.WALL)
	var g := PackedByteArray()
	g.resize(24 * 14)
	for y in range(3, 8):
		eng.set_cell(Vector2i(14, y), EngineBase.WALL)
		g[y * 24 + 14] = MapGenerator.G_COBBLE
	eng.s.ground = g
	wiz = _add(_char("wizard", 11, ["shatter", "fireball", "disintegrate", "fire_bolt"], scores), Vector2i(13, 12))
	dummy = _mon("goblin", Vector2i(22, 13))
	dummy.team = "enemy"
	eng.start_combat()
	eng.s.turn = eng.s.order.find(wiz.id)
	eng.begin_turn(wiz)
	eng.execute(wiz.id, "sp:fireball", {"cell": Vector2i(13, 5), "slot": 3})
	var trees := 0
	for y in range(3, 8):
		var o := _section(Vector2i(12, y))
		if not o.is_empty() and int(o.hp) < int(o.max_hp) or eng.cell(Vector2i(12, y)) != EngineBase.WALL:
			trees += 1
	var stones := 0
	for y in range(3, 8):
		if not _section(Vector2i(14, y)).is_empty() or eng.cell(Vector2i(14, y)) != EngineBase.WALL:
			stones += 1
	check(trees >= 3, "Fireball sets the trees in its blast burning (%d hurt)" % trees)
	check(stones == 0, "and leaves the stone wall alone (flammable objects only)")
	# Disintegrate at a wall: a 10-ft cube turns to dust.
	_board(20, 12, "stone")
	for y in 12:
		for x in range(10, 14):
			eng.set_cell(Vector2i(x, y), EngineBase.WALL)
	wiz = _add(_char("wizard", 11, ["disintegrate", "fire_bolt"], scores), Vector2i(6, 5))
	var da := eng.find_action(wiz, "obj_disint")
	check(not da.is_empty() and da.get("enabled", true), "a wizard who knows Disintegrate can cast it at an object")
	var used := int(wiz.slots_used[5])
	check(eng.execute(wiz.id, "obj_disint", {"cell": Vector2i(10, 5)}), "cast at the wall")
	check(int(wiz.slots_used[5]) == used + 1, "it spends a 6th-level slot")
	var gone := 0
	for q in [Vector2i(10, 5), Vector2i(11, 5), Vector2i(10, 6), Vector2i(11, 6)]:
		if eng.cell(q) == EngineBase.FLOOR:
			gone += 1
	check(gone == 4, "a 10-ft cube of the wall is gone (%d of 4 squares are floor: dust, no rubble)" % gone)
	check(eng.cell(Vector2i(12, 5)) == EngineBase.WALL, "the wall past the cube stands")
	var crate := MapObjects.place(eng, MapObjects.make("crate", Vector2i(7, 8)))
	wiz.slots_used[5] = 0
	eng.execute(wiz.id, "obj_disint", {"cell": Vector2i(7, 8)})
	check(not crate in MapObjects.list(eng.s), "a crate is disintegrated outright")

func _earthquake() -> void:
	print("== poll: buildings collapse only from Earthquake")
	var st := _board(24, 16, "stone")
	# A little stone house (masonry) and a run of natural rock.
	var g := PackedByteArray()
	g.resize(24 * 16)
	for x in range(8, 13):
		for y in range(5, 10):
			if x == 8 or x == 12 or y == 5 or y == 9:
				eng.set_cell(Vector2i(x, y), EngineBase.WALL)
				g[y * 24 + x] = MapGenerator.G_COBBLE
	for y in 16:
		eng.set_cell(Vector2i(20, y), EngineBase.WALL)
		g[y * 24 + 20] = MapGenerator.G_SAND
	st.ground = g
	var scores := {"str": 10, "dex": 10, "con": 14, "int": 10, "wis": 18, "cha": 10}
	var cl := _add(_char("cleric", 15, ["earthquake", "sacred_flame"], scores), Vector2i(2, 2))
	var foe := _mon("ogre", Vector2i(10, 7))   # inside the house
	foe.team = "enemy"
	eng.start_combat()
	eng.s.turn = eng.s.order.find(cl.id)
	eng.begin_turn(cl)
	eng.execute(cl.id, "sp:earthquake", {"cell": Vector2i(4, 12), "slot": 8})
	var down := 0
	for x in range(8, 13):
		for y in range(5, 10):
			if (x == 8 or x == 12 or y == 5 or y == 9) and eng.cell(Vector2i(x, y)) != EngineBase.WALL:
				down += 1
	check(down == 16, "the quake's 50 damage brings down every section of the stone house (%d of 16)" % down)
	check(eng.cell(Vector2i(20, 8)) == EngineBase.WALL and _section(Vector2i(20, 8)).is_empty(), "natural rock is not a structure: it stands")
	var lg := "\n".join(st.log)
	check(lg.contains("brings down") and (lg.contains("buried") or lg.contains("dodges the falling")), "whoever was inside makes a DEX save against the collapse")
	# A failed save buries: prone, restrained, a DC 20 Athletics escape.
	_board(12, 8, "stone")
	g = PackedByteArray()
	g.resize(96)
	eng.set_cell(Vector2i(5, 3), EngineBase.WALL)
	g[3 * 12 + 5] = MapGenerator.G_COBBLE
	eng.s.ground = g
	var caster := _pc(Vector2i(1, 1))
	var buried := false
	var vic := {}
	for i in 30:
		vic = _mon("commoner", Vector2i(5, 4))
		vic.scores.dex = 1
		vic.mods.dex = -5
		eng.set_cell(Vector2i(5, 3), EngineBase.WALL)
		for o in MapObjects.list(eng.s).duplicate():
			MapObjects.list(eng.s).erase(o)
		vic.hp = 200
		vic.max_hp = 200
		BRK.quake(eng, caster, [Vector2i(5, 3)], 30)
		if eng.has_cond(vic, "restrained"):
			buried = true
			break
		eng.s.combatants.erase(vic.id)
	check(buried, "a failed save: buried in the rubble")
	if buried:
		var e := eng.escape_effect(vic)
		check(eng.has_cond(vic, "prone") and int(e.get("escape_dc", 0)) == 20, "prone, and a DC 20 Strength (Athletics) check digs out")
	# Broken walls alone never bring a building down.
	_board(12, 8, "stone")
	for x in range(3, 8):
		eng.set_cell(Vector2i(x, 2), EngineBase.WALL)
	_hit(Vector2i(5, 2), 200)
	check(eng.cell(Vector2i(4, 2)) == EngineBase.WALL and eng.cell(Vector2i(6, 2)) == EngineBase.WALL, "breaking one section leaves the rest of the wall standing (no collapse)")

# ================================================================ the switch

func _switch() -> void:
	print("== the DM's Changeable world switch turns lasting damage off")
	var st := _board(16, 10, "stone")
	_wall_col(6)
	var hero := _pc(Vector2i(5, 4))
	st.changeable = false
	check(BRK.material_at(eng, Vector2i(6, 4)) == "", "off: walls can't be broken")
	check(eng.find_action(hero, "obj_smash").is_empty(), "off: no Attack Object with only walls about")
	var crate := MapObjects.place(eng, MapObjects.make("crate", Vector2i(4, 4)))
	check(not eng.find_action(hero, "obj_smash").is_empty(), "a crate can still be smashed, as before")
	check(not MapObjects.valid_targets(eng, hero, eng.find_action(hero, "obj_smash")).any(func(o): return o.pos == Vector2i(6, 4)), "but the wall is not a target")
	check(crate in MapObjects.list(st), "(crate placed)")
	# Through Session: the request, saved on the state.
	Session.start_offline("DM", 16, 10)
	Session.request({"type": "dm_changeable", "on": false})
	check(Session.state.get("changeable", true) == false, "the DM's request turns it off")
	Session.request({"type": "dm_changeable", "on": true})
	check(Session.state.get("changeable", false) == true, "and on again")
	Session.leave()

func _quiet() -> void:
	print("== quiet by default: a map with a crate keeps Attack Object where it was")
	var st := _board(16, 10, "stone")
	var hero := _pc(Vector2i(5, 4))
	MapObjects.place(eng, MapObjects.make("crate", Vector2i(6, 4)))
	var smash := eng.find_action(hero, "obj_smash")
	check(not smash.get("more", false), "with something loose to break, Attack Object is on the bar as before")
	var tg := MapObjects.valid_targets(eng, hero, smash)
	check(tg.size() == 1 and str(tg[0].k) == "crate", "with no wall in reach, only the crate is a target")
	check(MapObjects.verbs_at(eng, hero, Vector2i(6, 4)).size() > 0, "(the crate's own click menu)")
	_wall_col(7)
	check(MapObjects.verbs_at(eng, hero, Vector2i(7, 4)).get("verbs", []).is_empty(), "clicking a wall opens no menu (no new prompts)")

# ================================================================ lasting changes

func _start(sp: Dictionary, terrain := "forest") -> void:
	Session.start_offline("DM", 20, 12)
	Session.add_character(CharacterStore.premades()[0], 1)
	var m := MapGenerator.generate({"terrain": terrain, "seed": seed_n, "w": 60, "h": 40, "adventure": true, "include_monsters": false, "light": "bright",
		"endless_max": 60, "world": sp, "adventure_start": "town"})
	Session.request({"type": "dm_load_map", "map": m})
	eng = Session.engine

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

## Breakable wall squares facing open ground, nearest p first, with no object on them.
func _walls_near(p: Vector2i, n: int) -> Array:
	var out: Array = []
	var e := Session.engine
	for r in 40:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var q := p + Vector2i(dx, dy)
				if e.in_bounds(q) and e.cell(q) == EngineBase.WALL and BRK.exposed(e, q) and BRK.material_at(e, q) != "" and MapObjects.at(Session.state, q).is_empty():
					out.append(q)
					if out.size() >= n:
						return out
	return out

func _lasting() -> void:
	print("== a broken wall stays broken after streaming out and back, and after a reload")
	var sp := WorldSpec.make("endless")
	_start(sp)
	var st: Dictionary = Session.state.stream
	var hero := _hero()
	var ws := _walls_near(Vector2i(8, int(Session.state.h) / 2), 3)
	check(ws.size() == 3, "found wall squares to break (%d)" % ws.size())
	if ws.size() < 3:
		Session.leave()
		return
	var wa: Vector2i = _wc(ws[0])
	var wb: Vector2i = _wc(ws[1])
	var wd: Vector2i = _wc(ws[2])
	var mat_a := BRK.material_at(eng, ws[0])
	_hit(ws[0], 300, "slashing", hero)
	check(eng.cell(ws[0]) == EngineBase.DIFFICULT, "a %s square breaks" % mat_a)
	var o := _hit(ws[1], 3 + int(BRK.MATS[BRK.material_at(eng, ws[1])].thr), "bludgeoning", hero)
	var hp_b := int(o.hp)
	check(hp_b < int(o.max_hp), "another is only damaged (%d / %d)" % [hp_b, int(o.max_hp)])
	var lv := DetailPaint.layer_rec(DetailPaint.holder(st), "")
	var ka := DetailPaint.key(DetailPaint.to_local(st, wa))
	check(lv.get("c", {}).has(ka) and lv.c[ka].size() == 3, "the break is kept with the world's square edits, with its rubble mark")
	check(lv.get("o", {}).has(DetailPaint.key(DetailPaint.to_local(st, wb))), "the damaged section is kept with its hit points")
	# Reload: the saved stream keeps both.
	var snap := Session.map_snapshot()
	var clean := MapStream.clean(snap.stream)
	var lv2 := DetailPaint.layer_rec(DetailPaint.holder(clean), "")
	check(lv2.get("c", {}).has(ka) and int(lv2.c[ka][2]) in [1, 2], "a saved game keeps the break and its mark")
	var back := WorldSpec.clean(JSON.parse_string(JSON.stringify(WorldSpec.clean(st.spec))))
	check(DetailPaint.layer_rec(back, "").get("c", {}).has(ka), "and a saved world (JSON) too")
	# Walk away until the ground is dropped, then back.
	var dropped := false
	for i in 20:
		_walk(true, 1)
		if _map_cell(wa) == -1 and _map_cell(wb) == -1:
			dropped = true
			break
	check(dropped, "walking east, the broken ground is dropped from the map")
	for i in 30:
		if _map_cell(wa) != -1 and _map_cell(wb) != -1:
			break
		_walk(false, 1)
	check(_map_cell(wa) == EngineBase.DIFFICULT, "walking back, the broken square is still rubble (difficult)")
	var la := _local(wa)
	check(Session.state.props.any(func(pr): return pr.k in ["rubble", "stump"] and int(pr.x) == la.x and int(pr.y) == la.y), "with its rubble drawn")
	var ob := _section(_local(wb))
	check(not ob.is_empty() and int(ob.hp) == hp_b, "the damaged section came back with its hit points (%d)" % int(ob.get("hp", -1)))
	check(_map_cell(wd) == EngineBase.WALL, "an untouched wall is still a wall")
	# The switch off: nothing new is kept.
	Session.request({"type": "dm_changeable", "on": false})
	var n0: int = DetailPaint.layer_rec(DetailPaint.holder(st), "").get("c", {}).size()
	var crate := MapObjects.place(eng, MapObjects.make("crate", _open_near(_local(wd) + Vector2i(2, 0))))
	MapObjects.damage(eng, crate, [{"amount": 200, "type": "bludgeoning"}], hero)
	check(DetailPaint.layer_rec(DetailPaint.holder(st), "").get("c", {}).size() == n0, "with Changeable world off, a smashed crate is not kept with the world")
	Session.leave()
	# An ordinary Adventure (no World Painter world): kept on the stream itself.
	_start({})
	st = Session.state.stream
	hero = _hero()
	ws = _walls_near(Vector2i(8, int(Session.state.h) / 2), 1)
	if not ws.is_empty():
		_hit(ws[0], 300, "slashing", hero)
		var k2 := DetailPaint.key(DetailPaint.to_local(st, _wc(ws[0])))
		check(DetailPaint.layer_rec(DetailPaint.holder(st), "").get("c", {}).has(k2), "an ordinary Adventure keeps breaks on its own stream")
	Session.leave()

# ================================================================ town property

func _town_fines() -> void:
	print("== a town fines whoever breaks its property in sight of a townsperson")
	_start({})
	var s: Dictionary = Session.state
	var hero := _hero()
	# A townsperson and a wall they can see, in town.
	var pick := {}
	for o in MapObjects.list(s):
		if str(o.get("k", "")) != "npc" or o.get("hidden", false):
			continue
		if BRK.town_at(eng, o.pos) == Adventure.NO_TOWN:
			continue
		for w in _walls_near(o.pos, 12):
			if Vector2(w - o.pos).length() * 5.0 <= 25.0 and eng.los_cells(o.pos, w) and BRK.town_at(eng, w) != Adventure.NO_TOWN:
				pick = {"npc": o, "wall": w}
				break
		if not pick.is_empty():
			break
	check(not pick.is_empty(), "found a townsperson and a town wall in their sight")
	if pick.is_empty():
		Session.leave()
		return
	Inventory.coins(hero).gp = 100
	var before := Inventory.wealth_cp(Inventory.coins(hero))
	var m := BRK.material_at(eng, pick.wall)
	_hit(pick.wall, 300, "bludgeoning", hero)
	var fine := int(BRK.MATS[m].fine)
	var after := Inventory.wealth_cp(Inventory.coins(hero))
	check(fine <= 0 or before - after == fine, "breaking a %s wall costs a fine of %s (%d cp paid)" % [m, Inventory.fmt_cp(fine), before - after])
	check(fine <= 0 or "\n".join(s.log).contains("fined"), "the log says who saw it and what it cost")
	check(fine <= 0 or s.get("town_fines", []).size() >= 1, "the fine is on the town's record")
	# A monster breaking it: no fine. Out of sight: no fine.
	var w2s := _walls_near(pick.wall, 6).filter(func(q): return q != pick.wall)
	var mon := {}
	for c in Session.engine.all_combatants():
		if str(c.get("team", "")) != "party":
			mon = c
	if not w2s.is_empty():
		var b2 := Inventory.wealth_cp(Inventory.coins(hero))
		var fake := {"id": "nobody"}
		_hit(w2s[0], 300, "bludgeoning", fake)
		check(Inventory.wealth_cp(Inventory.coins(hero)) == b2, "damage the party didn't do costs the party nothing")
	# Hide every townsperson: nobody sees.
	for o in MapObjects.list(s):
		if str(o.get("k", "")) == "npc":
			o.hidden = true
	var w3s := _walls_near(pick.wall + Vector2i(0, 3), 8).filter(func(q): return eng.cell(q) == EngineBase.WALL and BRK.town_at(eng, q) != Adventure.NO_TOWN)
	if not w3s.is_empty():
		var b3 := Inventory.wealth_cp(Inventory.coins(hero))
		_hit(w3s[0], 300, "bludgeoning", hero)
		check(Inventory.wealth_cp(Inventory.coins(hero)) == b3, "with nobody watching, no fine")
	Session.leave()
