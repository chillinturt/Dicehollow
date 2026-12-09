extends Node
## Areas on the grid counted the way movement and range are (PHB p.192: every square 5 ft, diagonals too).
## A sphere or cylinder aimed at a point starts at a grid intersection (DMG p.251): radius r covers 2r x 2r squares;
## one centred on a square or creature ("at": "square") and an emanation cover 2r+1 squares across; cones and lines
## reach as many squares diagonally as straight; Sleep catches a creature standing on the diagonal inside 20 ft.
## Run: Godot --headless --path . res://tests/grid_area_test.tscn  (exit code 1 on failure)

var eng: CombatEngine
var errors := 0

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func reach(cells: Array, from: Vector2i) -> int:
	var best := 0
	for p in cells:
		best = maxi(best, eng.cheb(p, from))
	return best

func _ready() -> void:
	var st = EngineBase.new_state(60, 60)
	eng = CombatEngine.new(st)
	var me = CombatantFactory.from_monster(eng.new_id("m"), "goblin")
	me.team = "party"
	me.pos = Vector2i(30, 30)
	st.combatants[me.id] = me

	print("== point spheres and cylinders start at a grid corner")
	var at := Vector2i(20, 20)   # the intersection on square (20, 20)'s top-left corner
	var sph: Array = eng.area_cells(me, {"shape": "sphere", "size": 20}, at, false)
	check(sph.size() == 64, "20-ft sphere covers 8x8 squares, 40 ft across (%d)" % sph.size())
	check(Vector2i(16, 16) in sph and Vector2i(23, 23) in sph and Vector2i(16, 23) in sph, "it reaches 20 ft from the corner each way")
	check(not Vector2i(24, 20) in sph and not Vector2i(15, 20) in sph and not Vector2i(24, 24) in sph, "nothing past 20 ft")
	var cyl: Array = eng.area_cells(me, {"shape": "cylinder", "size": 10}, at, false)
	check(cyl.size() == 16, "10-ft cylinder covers 4x4 squares (%d)" % cyl.size())
	var mb: Array = eng.area_cells(me, Data.spells.get("moonbeam", {}).get("combat", {}).get("area", {}), at, false)
	check(mb.size() == 4, "Moonbeam (5-ft radius) covers 2x2 squares (%d)" % mb.size())
	var sq: Array = eng.area_cells(me, {"shape": "sphere", "size": 20, "at": "square"}, at, false)
	check(sq.size() == 81, "a sphere centred on a square covers 9x9 (%d)" % sq.size())
	var fs_area: Dictionary = Data.spells.get("flaming_sphere", {}).get("combat", {}).get("area", {})
	check(eng.area_cells(me, fs_area, at, false).size() == 9, "Flaming Sphere burns the 3x3 around its square")

	print("== range and sight to a corner")
	check(eng.dist_to_point(me, Vector2i(33, 30), {"shape": "sphere", "size": 20}) == 10, "a corner 2 squares past the goblin's edge is 10 ft away")
	check(eng.dist_to_point(me, Vector2i(31, 31), {"shape": "sphere", "size": 20}) == 0, "its own corner is 0 ft away")
	check(eng.dist_to_point(me, Vector2i(33, 30), {"shape": "cube", "size": 20}) == 15, "a square target is measured to the square")

	print("== cones and lines reach as far diagonally as straight")
	var cone_e: Array = eng.area_cells(me, {"shape": "cone", "size": 15}, Vector2i(40, 30), true)
	var cone_d: Array = eng.area_cells(me, {"shape": "cone", "size": 15}, Vector2i(40, 40), true)
	check(reach(cone_e, me.pos) == 3, "15-ft cone east reaches 3 squares (%d)" % reach(cone_e, me.pos))
	check(reach(cone_d, me.pos) == 3 and Vector2i(33, 33) in cone_d, "15-ft cone diagonal reaches 3 squares too (%d)" % reach(cone_d, me.pos))
	var line_e: Array = eng.area_cells(me, {"shape": "line", "size": 50, "width": 5}, Vector2i(50, 30), true)
	var line_d: Array = eng.area_cells(me, {"shape": "line", "size": 50, "width": 5}, Vector2i(50, 50), true)
	check(line_e.size() == 10 and reach(line_e, me.pos) == 10, "50-ft line east: 10 squares (%d)" % line_e.size())
	check(line_d.size() == 10 and Vector2i(40, 40) in line_d and not Vector2i(41, 41) in line_d, "50-ft line diagonal: 10 squares, 50 ft out (%d)" % line_d.size())

	print("== emanations")
	var em: Array = eng.area_cells(me, {"shape": "emanation", "size": 10}, me.pos, true)
	check(em.size() == 24, "10-ft emanation from a Small creature: 5x5 minus its own square (%d)" % em.size())

	print("== Sleep at a diagonal 20 ft")
	var sp: Dictionary = Data.spells.get("sleep", {}).get("combat", {})
	check(not sp.is_empty() and str(sp.get("area", {}).get("shape", "")) == "sphere", "Sleep is a sphere")
	var sl: Array = eng.area_cells(me, sp.get("area", {"shape": "sphere", "size": 20}), at, false)
	var foe = CombatantFactory.from_monster(eng.new_id("m"), "goblin")
	foe.team = "enemy"
	foe.pos = at + Vector2i(3, 3)
	st.combatants[foe.id] = foe
	check(foe in eng.creatures_in_cells(sl), "a goblin in the square 15-20 ft out on the diagonal is in Sleep's area")
	foe.pos = at + Vector2i(4, 4)
	check(not foe in eng.creatures_in_cells(sl), "one a square further is not")

	print("\n%s" % ("ALL PASSED" if errors == 0 else "%d FAILED" % errors))
	get_tree().quit(1 if errors > 0 else 0)
