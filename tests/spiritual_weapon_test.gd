extends Node
## Spiritual Weapon (PHB p.278) as a thing on the map (2026-12-16, a player report: "no token appeared for the
## weapon and I can't seem to do follow-up attacks"):
## - the weapon appears beside the creature it first strikes (an empty square the caster can see, never a wall) and
##   is listed for the map to draw (MapView.spirit_weapons);
## - the follow-up is its own clearly named bonus action, "Spiritual Weapon: Strike", on the Attacks tab;
## - its reach is measured from where it floats: it flies up to 20 ft (over creatures, not through walls) and strikes
##   within 5 ft, however far the cleric is;
## - it strikes from its own square (a prone creature beside it gives advantage);
## - "Spiritual Weapon: Move" flies it without striking;
## - the AI only picks creatures the weapon can reach; the feather token whip keeps its old behaviour.

const PF = preload("res://tests/helpers/party_fixture.gd")
const MapViewScript = preload("res://scripts/ui/map_view.gd")

var eng: CombatEngine
var fails := 0
var passes := 0

func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
		print("  ok   ", what)
	else:
		fails += 1
		print("  FAIL ", what)

func _ready() -> void:
	_cast_and_draw()
	_strike_reach()
	_walls()
	_prone()
	_move()
	_ai()
	_odds()
	_whip()
	PF.real_dice()
	print("spiritual_weapon_test: %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ---------------------------------------------------------------- helpers

func board(w := 24, h := 16) -> void:
	PF.real_dice()
	eng = PF.engine(w, h)

func cleric(at: Vector2i, level := 5) -> Dictionary:
	var base: Dictionary = PF.sheet("cleric", level)
	var cantrips: Array = base.spells.get("cleric", []).filter(func(x): return int(Data.spell(x).get("level", 0)) == 0)
	return PF.add_pc(eng, PF.sheet("cleric", level, {"cleric": {"spells": {"cleric": cantrips + ["spiritual_weapon", "bless"]}}}), at)

func dummy(at: Vector2i, team := "enemy") -> Dictionary:
	var m := PF.add_mon(eng, "orc", at, team)
	m.max_hp = 500
	m.hp = 500
	m.ac = 10
	m.save_bonus = {"str": 0, "dex": 0, "con": 0, "int": 0, "wis": 0, "cha": 0}
	return m

func join(o: Dictionary) -> void:
	if not o.id in eng.s.order:
		eng.s.order.append(o.id)

func action(c: Dictionary, aid: String) -> Dictionary:
	for x in eng.get_actions(c):
		if str(x.id) == aid:
			return x
	return {}

func cast(c: Dictionary, t: Dictionary) -> bool:
	return eng.execute(c.id, "sp:spiritual_weapon", {"targets": [t.id], "slot": 2, "cell": t.pos})

func strike(c: Dictionary, t: Dictionary) -> bool:
	return eng.execute(c.id, "spiritual_weapon_attack", {"targets": [t.id]})

func wall(cells: Array) -> void:
	for p in cells:
		eng.set_cell(p, EngineBase.WALL)

func weapons() -> int:
	return MapViewScript.spirit_weapons(eng.s).size()

# ---------------------------------------------------------------- tests

func _cast_and_draw() -> void:
	print("== casting: the weapon appears beside its first target and is drawn")
	board()
	var cle := cleric(Vector2i(2, 5))
	var orc := dummy(Vector2i(8, 5))
	PF.fight(eng, cle)
	check(weapons() == 0, "no weapon on the map before the spell")
	PF.all_dice(1)
	PF.d20([], 15)
	var hp0 := int(orc.hp)
	check(cast(cle, orc), "cast at an orc 30 ft away")
	check(hp0 - int(orc.hp) == 1 + int(cle.mods.wis), "it strikes on the casting: 1d8 + WIS force")
	PF.real_dice()
	check(eng.sw_pos(cle) == Vector2i(7, 5), "it floats beside the orc, on the cleric's side (%s)" % str(eng.sw_pos(cle)))
	var drawn: Array = MapViewScript.spirit_weapons(eng.s)
	check(drawn.size() == 1 and drawn[0].pos == eng.sw_pos(cle) and str(drawn[0].caster) == str(cle.name), "the map has one spiritual weapon to draw, at its square, with its caster's name")
	check(eng.creature_at(eng.sw_pos(cle)).is_empty() and not eng.blocks_move(eng.sw_pos(cle)), "the weapon is not a creature: its square stays open")
	# A second casting replaces the first weapon.
	PF.give_turn(eng, cle)
	var orc2 := dummy(Vector2i(4, 10))
	join(orc2)
	cast(cle, orc2)
	check(weapons() == 1 and eng._sw_beside(orc2, eng.sw_pos(cle)), "casting it again: still one weapon, now beside the new target")
	# Ending the spell takes it off the map.
	eng.remove_effects_where(cle, func(e): return str(e.get("tag", "")) == "spiritual_weapon")
	check(weapons() == 0, "when the spell ends, the weapon leaves the map")
	# Endless maps shift every square in the state: the weapon moves with the map.
	cast_fresh_and_shift()

func cast_fresh_and_shift() -> void:
	board()
	var cle := cleric(Vector2i(2, 5))
	var orc := dummy(Vector2i(8, 5))
	PF.fight(eng, cle)
	cast(cle, orc)
	var was := eng.sw_pos(cle)
	MapStream.shift_in_place(eng.s, Vector2i(3, -2))
	check(eng.sw_pos(cle) == was + Vector2i(3, -2), "an endless map's shift moves the weapon with everything else")
	# The natural square taken by an ally: an empty one instead (and never a wall).
	board()
	cle = cleric(Vector2i(2, 5))
	orc = dummy(Vector2i(8, 5))
	var ally := dummy(Vector2i(7, 5), "party")
	wall([Vector2i(7, 4), Vector2i(7, 6)])
	PF.fight(eng, cle)
	check(cast(cle, orc), "cast with an ally standing on the near square")
	var p := eng.sw_pos(cle)
	check(p != ally.pos and eng.creature_at(p).is_empty() and not eng.blocks_move(p) and eng._sw_beside(orc, p), "the weapon takes an empty square beside the orc, not the ally's or a wall (%s)" % str(p))

func _strike_reach() -> void:
	print("== the follow-up strike: its own button, reach from the weapon")
	board(40, 16)
	var cle := cleric(Vector2i(2, 5))
	var orc := dummy(Vector2i(8, 5))
	var near := dummy(Vector2i(12, 5))
	var far := dummy(Vector2i(14, 12))
	PF.fight(eng, cle)
	cast(cle, orc)
	var sa := action(cle, "spiritual_weapon_attack")
	check(not sa.is_empty() and not sa.enabled, "the strike is listed, but not on the casting turn (the bonus action is spent)")
	PF.give_turn(eng, cle)
	sa = action(cle, "spiritual_weapon_attack")
	var sp := action(cle, "sp:spiritual_weapon")
	check(sa.get("enabled", false) and str(sa.name) == "Spiritual Weapon: Strike", "next turn: \"Spiritual Weapon: Strike\" is ready (%s)" % str(sa.get("name", "")))
	check(str(sa.get("cat", "")) == "attack" and str(sa.cost) == "bonus" and sa.get("via_weapon", false), "it is a bonus-action attack on the Attacks tab, measured from the weapon")
	check(str(sp.get("name", "")) == "Spiritual Weapon" and str(sp.get("cat", "")) == "spell", "the spell keeps its own button (casting it again is a different thing)")
	var mv := action(cle, "spiritual_weapon_move")
	check(not mv.is_empty() and str(mv.target) == "point" and str(mv.cost) == "bonus", "\"Spiritual Weapon: Move\" flies it without striking (bonus action, pick a square)")
	# 25 ft from the weapon (20 ft flight + 5 ft): in reach. 35 ft: not.
	check(eng.sw_strike_spot(cle, near).x >= 0, "a creature 25 ft from the weapon is in its reach")
	check(eng.sw_strike_spot(cle, far).x < 0, "a creature 35 ft from it is not")
	check(not strike(cle, far) and cle.turn.bonus, "striking the far one is refused, and the bonus action is kept")
	PF.all_dice(1)
	PF.d20([], 15)
	var hp0 := int(near.hp)
	var from := eng.sw_pos(cle)
	check(strike(cle, near) and hp0 - int(near.hp) == 1 + int(cle.mods.wis), "it strikes the creature 25 ft away")
	PF.real_dice()
	check(eng._sw_beside(near, eng.sw_pos(cle)) and eng.cheb(from, eng.sw_pos(cle)) <= 4, "it flew (at most 20 ft) to a square beside its target (%s)" % str(eng.sw_pos(cle)))
	check(not action(cle, "spiritual_weapon_attack").enabled, "one strike per bonus action")
	# The cleric's own range no longer matters: 70 ft away is fine if the weapon is close.
	PF.give_turn(eng, cle)
	var faraway := dummy(Vector2i(16, 5))
	join(faraway)
	check(eng.dist(cle, faraway) > 60, "a creature more than 60 ft from the cleric...")
	check(strike(cle, faraway), "...is struck all the same when the weapon is near it")

func _walls() -> void:
	print("== walls: it flies around them, not through them")
	board()
	var cle := cleric(Vector2i(2, 5))
	var orc := dummy(Vector2i(6, 5))
	PF.fight(eng, cle)
	cast(cle, orc)
	check(eng.sw_pos(cle) == Vector2i(5, 5), "weapon at (5,5)")
	# A pillar between the weapon and a creature: it goes round (15 ft).
	var behind := dummy(Vector2i(8, 5))
	join(behind)
	wall([Vector2i(6, 4), Vector2i(7, 4), Vector2i(7, 5), Vector2i(7, 6), Vector2i(6, 6)])
	PF.give_turn(eng, cle)
	var spot := eng.sw_strike_spot(cle, behind)
	check(spot.x >= 0 and not eng.blocks_move(spot), "a creature behind a short wall: the weapon flies round it (%s)" % str(spot))
	check(strike(cle, behind), "and strikes")
	# A creature beyond a solid wall: out of reach, even 10 ft away.
	board()
	cle = cleric(Vector2i(2, 5))
	orc = dummy(Vector2i(6, 5))
	PF.fight(eng, cle)
	cast(cle, orc)
	var cut := dummy(Vector2i(9, 5))
	join(cut)
	var col: Array = []
	for y in 16:
		col.append(Vector2i(8, y))
	wall(col)
	PF.give_turn(eng, cle)
	check(eng.sw_strike_spot(cle, cut).x < 0 and not strike(cle, cut), "a creature beyond a solid wall is out of its reach")

func _prone() -> void:
	print("== it strikes from its own square")
	board()
	var cle := cleric(Vector2i(2, 5))
	var orc := dummy(Vector2i(10, 5))
	orc.ac = 16
	PF.fight(eng, cle)
	PF.all_dice(1)
	PF.d20([1], 10)
	cast(cle, orc)
	PF.give_turn(eng, cle)
	eng.add_effect(orc, {"name": "Prone", "cond": "prone", "src": orc.id, "rounds": 9999, "tick_cid": "none"})
	var od: Dictionary = eng.attack_odds_from(cle, eng.sw_strike_spot(cle, orc), orc, action(cle, "spiritual_weapon_attack").atk, {"spell": true})
	check(int(od.adv) > 0, "a prone creature beside the weapon: advantage, though the cleric is 40 ft away")
	# With advantage the 18 counts (18 + 7 hits AC 16); with the old disadvantage the 3 would miss.
	PF.d20([3, 18], 10)
	var hp0 := int(orc.hp)
	strike(cle, orc)
	check(int(orc.hp) < hp0, "the strike rolls with advantage and hits")
	PF.real_dice()

func _move() -> void:
	print("== Spiritual Weapon: Move")
	board()
	var cle := cleric(Vector2i(2, 5))
	var orc := dummy(Vector2i(8, 5))
	PF.fight(eng, cle)
	cast(cle, orc)
	PF.give_turn(eng, cle)
	var from := eng.sw_pos(cle)
	check(not eng.execute(cle.id, "spiritual_weapon_move", {"cell": from + Vector2i(5, 0)}) and eng.sw_pos(cle) == from and cle.turn.bonus, "25 ft is too far to fly (refused, bonus kept)")
	wall([from + Vector2i(-1, -1), from + Vector2i(-1, 0), from + Vector2i(-1, 1)])
	check(eng.sw_reach(cle).has(from + Vector2i(-2, 0)), "a short wall: it can fly round (reach map)")
	check(not eng.sw_reach(cle).has(from + Vector2i(-1, 0)), "...but never into a wall")
	check(eng.execute(cle.id, "spiritual_weapon_move", {"cell": from + Vector2i(0, 4)}) and eng.sw_pos(cle) == from + Vector2i(0, 4), "20 ft straight down the map: it flies there")
	check(not cle.turn.bonus, "flying it spends the bonus action")
	check(not action(cle, "spiritual_weapon_attack").enabled, "so no strike this turn")

func _ai() -> void:
	print("== the AI strikes only what the weapon can reach")
	board(40, 16)
	var cle := cleric(Vector2i(2, 5))
	var orc := dummy(Vector2i(8, 5))
	var far := dummy(Vector2i(20, 5))
	PF.fight(eng, cle)
	cast(cle, orc)
	PF.give_turn(eng, cle)
	eng.s.combatants.erase(orc.id)
	eng.s.order.erase(orc.id)
	var ai = CombatAI.new(eng)
	var plan: Dictionary = ai._eval_feature(cle, action(cle, "spiritual_weapon_attack"), {})
	check(plan.is_empty(), "nothing in the weapon's reach: the AI doesn't try a strike (the far one is 60 ft from the cleric)")
	var near := dummy(Vector2i(11, 7))
	join(near)
	plan = ai._eval_feature(cle, action(cle, "spiritual_weapon_attack"), {})
	check(plan.get("targets", []) == [near.id] and not plan.has("cell"), "a creature near the weapon: the AI strikes it without walking the cleric")

func _odds() -> void:
	print("== hit odds from a square")
	board()
	var cle := cleric(Vector2i(2, 5))
	var orc := dummy(Vector2i(10, 5))
	eng.add_effect(orc, {"name": "Prone", "cond": "prone", "src": orc.id, "rounds": 9999, "tick_cid": "none"})
	var atk := {"to_hit": 5, "melee": true, "reach": 60, "damage": [{"dice": "1d8", "type": "force"}], "spell_attack": true}
	check(int(eng.attack_odds(cle, orc, atk).adv) < 0 and int(eng.attack_odds_from(cle, Vector2i(9, 5), orc, atk).adv) > 0, "attack_odds_from: the same prone creature is disadvantage from 40 ft, advantage from beside it")
	check(cle.pos == Vector2i(2, 5), "and the cleric is back on its own square afterwards")

func _whip() -> void:
	print("== the feather token whip keeps its old behaviour")
	board()
	var hero := cleric(Vector2i(2, 5))
	eng.add_effect(hero, {"name": "Feather Token Whip", "tag": "spiritual_weapon", "whip": true, "src": hero.id, "attack": 9, "dice": "1d6+5", "rounds": 600, "tick_cid": hero.id, "tick_on": "start"})
	var wa := action(hero, "spiritual_weapon_attack")
	check(str(wa.get("name", "")) == "Feather Token Whip" and not wa.get("via_weapon", false), "the whip's attack is unchanged")
	check(action(hero, "spiritual_weapon_move").is_empty() and weapons() == 0, "no Move button and nothing drawn for it")
