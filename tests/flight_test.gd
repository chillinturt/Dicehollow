extends Node
## Flying up and down (PHB p.191): height costs movement, counts toward reach, range and areas, and provokes like
## walking away; prone in mid-air is fine under magic (Fly spell) or hovering, but a winged flier falls.
## Run: Godot --headless --path . res://tests/flight_test.tscn  (exit code 1 on failure)

var eng: CombatEngine
var errors := 0

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func _mon(id: String, team: String, p: Vector2i) -> Dictionary:
	var m = CombatantFactory.from_monster(eng.new_id("m"), id)
	m.team = team
	m.pos = p
	eng.s.combatants[m.id] = m
	return m

func _turn(c: Dictionary) -> void:
	eng.s.turn = eng.s.order.find(c.id)
	eng.begin_turn(c)

func _fly_spell(c: Dictionary) -> Dictionary:
	return eng.add_effect(c, {"name": "Fly", "spell": "fly", "src": c.id, "mods": {"fly": 60}, "rounds": 100, "tick_cid": c.id})

func _logged(bit: String) -> bool:
	for l in eng.s.log:
		if bit in str(l):
			return true
	return false

func _ready() -> void:
	var st = EngineBase.new_state(30, 20)
	eng = CombatEngine.new(st)
	eng.s.theme = "grass"   # out under the sky (no ceiling)
	var g := _mon("guard", "party", Vector2i(5, 5))
	g.max_hp = 300
	g.hp = 300
	var garg := _mon("gargoyle", "enemy", Vector2i(6, 5))
	var gob := _mon("goblin", "enemy", Vector2i(20, 15))
	var wisp := _mon("will_o_wisp", "enemy", Vector2i(25, 3))
	eng.start_combat()
	_turn(g)

	print("== flying up and down")
	check(eng.find_action(g, "fly_alt").is_empty(), "a guard with no flying speed isn't offered Fly Up / Down")
	var fx := _fly_spell(g)
	var fa: Dictionary = eng.find_action(g, "fly_alt")
	check(not fa.is_empty() and fa.enabled, "under the Fly spell it is")
	check(fa.get("choices", []).any(func(ch): return ch[0] == "10"), "10 ft up is one of the heights on offer")
	check(not fa.get("choices", []).any(func(ch): return int(ch[0]) > eng.move_left(g)), "only heights the movement left pays for")
	var left0: int = eng.move_left(g)
	check(eng.dist(g, garg) == 5, "the gargoyle stands beside the guard (5 ft)")
	eng.s.log.clear()
	garg.turn = eng.new_turn(garg)
	check(eng.execute(g.id, "fly_alt", {"opts": {"alt": "10"}}), "the guard flies up 10 ft")
	check(eng.alt(g) == 10, "  it is 10 ft up")
	check(eng.move_left(g) == left0 - 10, "  that cost 10 ft of movement")
	check(_logged("opportunity attack"), "  flying up out of the gargoyle's reach provoked an opportunity attack")
	check(eng.dist(g, garg) == 10, "  the gargoyle is now 10 ft away (height counts)")
	var ga: Dictionary = {}
	for a in eng.get_actions(garg):
		if str(a.id).begins_with("atk:") and a.get("atk", {}).get("melee", false):
			ga = a
			break
	check(not ga.is_empty() and eng.dist(garg, g) > int(ga.range), "  its claws (5 ft reach) can't reach the guard")
	eng.s.log.clear()
	eng.execute(g.id, "fly_alt", {"opts": {"alt": "20"}})
	check(not _logged("opportunity attack"), "flying higher while already out of reach provokes nothing")
	eng.execute(g.id, "fly_alt", {"opts": {"alt": "10"}})
	check(eng.alt(g) == 10 and eng.move_left(g) == left0 - 30, "flying down costs movement too")

	print("== prone in mid-air")
	eng.execute(g.id, "drop_prone", {})
	check(eng.has_cond(g, "prone") and eng.alt(g) == 10, "under the Fly spell the guard lies prone in mid-air and stays up")
	check(eng.held_aloft(g), "  the spell holds it aloft")
	eng.execute(g.id, "stand", {})
	check(not eng.has_cond(g, "prone") and eng.alt(g) == 10, "  and stands up again, still 10 ft up")
	var hp0: int = int(g.hp)
	eng.remove_effect(g, fx.eid)
	eng.settle_fliers()
	check(eng.alt(g) == 0, "when the Fly spell ends, the guard falls")
	check(int(g.hp) < hp0 and eng.has_cond(g, "prone"), "  1d6 for 10 ft, and it lands prone")
	eng.remove_effects_where(g, func(e): return e.get("cond", "") == "prone")

	print("== wings")
	_turn(garg)
	check(eng.execute(garg.id, "fly_alt", {"opts": {"alt": "20"}}), "the gargoyle flies up 20 ft on its wings")
	check(not eng.held_aloft(garg), "  wings don't hold it up when it can't fly")
	var ghp: int = int(garg.hp)
	eng.add_effect(garg, {"name": "Prone", "cond": "prone", "src": g.id, "rounds": 99, "tick_cid": "none"})
	eng.settle_fliers()
	check(eng.alt(garg) == 0 and _logged("Gargoyle[/color] falls 20 ft: 2d6"), "knocked prone, it falls 20 ft (2d6)")
	eng.remove_effects_where(garg, func(e): return e.get("cond", "") == "prone")
	eng.execute(garg.id, "fly_alt", {"opts": {"alt": "10"}})
	var dp: Dictionary = eng.find_action(garg, "drop_prone")
	check("will fall" in str(dp.get("desc", "")), "Drop Prone warns a winged flier that it will fall")
	eng.add_effect(garg, {"name": "Grappled", "cond": "grappled", "src": g.id, "rounds": 99, "tick_cid": "none"})
	eng.settle_fliers()
	check(eng.alt(garg) == 0, "grappled (speed 0), a winged flier falls")
	eng.remove_effects_where(garg, func(e): return e.get("cond", "") == "grappled")
	if eng.has_cond(garg, "prone"):
		var fp: Dictionary = eng.find_action(garg, "fly_alt")
		check(not fp.enabled and fp.reason == "Stand up first", "prone on wings alone, it can't take off until it stands")
		eng.remove_effects_where(garg, func(e): return e.get("cond", "") == "prone")

	print("== hovering")
	check(eng.held_aloft(wisp), "a will-o'-wisp hovers")
	wisp.alt = 20
	wisp.cond_immune = []   # (it is immune to both: pretend it isn't)
	eng.add_effect(wisp, {"name": "Prone", "cond": "prone", "src": g.id, "rounds": 99, "tick_cid": "none"})
	eng.add_effect(wisp, {"name": "Grappled", "cond": "grappled", "src": g.id, "rounds": 99, "tick_cid": "none"})
	check(eng.has_cond(wisp, "prone") and eng.has_cond(wisp, "grappled"), "  (prone and grappled)")
	eng.settle_fliers()
	check(eng.alt(wisp) == 20, "prone and grappled, it stays 20 ft up")
	wisp.effects = []
	wisp.erase("alt")

	print("== passing overhead")
	_turn(g)
	_fly_spell(g)
	g.pos = Vector2i(19, 15)
	check(not eng._can_stand_path(g, gob.pos, true), "on the ground the guard can't move through the goblin")
	eng.execute(g.id, "fly_alt", {"opts": {"alt": "10"}})
	check(eng._can_stand_path(g, gob.pos, true), "10 ft up it passes over the goblin's head")
	var rch: Dictionary = eng.reachable(g, 30)
	check(rch.has(gob.pos) and rch[gob.pos].get("occupied", false), "  but can't stop above it")
	check(rch.has(Vector2i(21, 15)) and int(rch[Vector2i(21, 15)].cost) == 10, "  and flying over it costs no extra")

	print("== areas")
	var caster := _mon("guard", "party", Vector2i(2, 18))
	g.pos = Vector2i(12, 10)
	g.alt = 30
	var area := {"shape": "sphere", "size": 20}
	var cells: Array = eng.area_cells(caster, area, Vector2i(13, 10), false)
	check(not eng.creatures_in_cells(cells, "", eng.area_band(caster, area, Vector2i(13, 10), false)).has(g), "a fireball on the ground doesn't reach a flier 30 ft up")
	var cells2: Array = eng.area_cells(caster, area, g.pos, false)
	check(eng.creatures_in_cells(cells2, "", eng.area_band(caster, area, g.pos, false)).has(g), "aimed at the flier, it bursts up there")
	g.alt = 15
	check(eng.creatures_in_cells(cells, "", eng.area_band(caster, area, Vector2i(13, 10), false)).has(g), "15 ft up is inside a 20-ft radius from the ground")
	check(eng.creatures_in_cells(cells).has(g), "  and inside an area with no height given (half its width)")
	g.alt = 30
	check(not eng.creatures_in_cells(cells).has(g), "  30 ft up isn't")
	check(eng.dist_to_point(caster, g.pos, {"shape": "sphere", "size": 20, "at": "square"}) >= 30, "the range to a point at a flier counts its height")

	print("== ceilings and rests")
	eng.s.theme = "stone"
	check(eng.alt_max() == 15, "underground the ceiling stops a flier at 15 ft")
	eng.settle_fliers()
	check(eng.alt(g) == 15, "  a flier above it is bumped down")
	eng.s.theme = "grass"

	print("== monsters meet fliers at their height")
	g.pos = Vector2i(10, 5)
	g.alt = 20
	garg.pos = Vector2i(12, 5)
	garg.hp = garg.max_hp
	_turn(garg)
	var ai = CombatAI.new(eng)
	eng.s.log.clear()
	ai.run_turn(garg)
	check(eng.alt(garg) == 20, "the gargoyle flies up to the guard's height")
	var gob_ai_ok := true
	_turn(gob)
	ai.run_turn(gob)   # a goblin on the ground can't reach it: it just mustn't hang
	check(gob_ai_ok, "a ground monster's turn against a flier ends")

	print("== levitate")
	var lsp: Dictionary = Data.spell("levitate")
	var le: Dictionary = eng.add_effect(gob, eng._make_effect(caster, lsp, lsp.combat.effect, 13, ""))
	check(eng.alt(gob) == 20, "Levitate lifts the goblin 20 ft")
	check(eng.levitating(gob) and eng.fall_reason(gob) == "", "  it hangs there (speed 0, but it doesn't fall)")
	var under := _mon("guard", "party", gob.pos + Vector2i(1, 0))
	check(eng.dist(under, gob) == 20, "  a guard beside it can't reach it with a spear thrust (20 ft)")
	var ghp2: int = int(gob.hp)
	eng.remove_effect(gob, le.eid)
	eng.settle_fliers()
	check(eng.alt(gob) == 0 and int(gob.hp) == ghp2 and not eng.has_cond(gob, "prone"), "when it ends, it floats gently down unhurt")

	eng.begin_long_rest()
	check(eng.alt(g) == 0 and eng.alt(garg) == 0, "everyone lands to rest")

	print("flight_test: %d error(s)" % errors)
	get_tree().quit(1 if errors > 0 else 0)
