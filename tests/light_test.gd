extends Node
## Light and darkness (Lighting): ambient light, torches and lanterns, darkvision, light spells, magical
## darkness, and what they do to sight, attacks, hiding, spell targeting, opportunity attacks and fog of war.
## Run: Godot --headless --path . res://tests/light_test.tscn  (exit code 1 on failure)

var eng: CombatEngine
var errors := 0

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func board(spec: Array, light := "bright") -> Array:
	var st = EngineBase.new_state(30, 12)
	st.light = light
	eng = CombatEngine.new(st)
	var out: Array = []
	for row in spec:
		var m = CombatantFactory.from_monster(eng.new_id("m"), row[0])
		m.team = row[1]
		m.pos = row[2]
		st.combatants[m.id] = m
		out.append(m)
	eng.start_combat()
	return out

func give_turn(c: Dictionary) -> void:
	eng.s.turn = eng.s.order.find(c.id)
	eng.begin_turn(c)

func teach(c: Dictionary, sid: String) -> void:
	if c.casting.is_empty():
		c.casting.append({"class": "wizard", "ability": "int", "mod": 3, "dc": 15, "attack": 7, "spells": [], "at_will": []})
	if not sid in c.casting[0].spells:
		c.casting[0].spells.append(sid)
	c.slots_max = [4, 3, 3, 3, 3, 2, 1, 1, 1]
	c.slots_used = [0, 0, 0, 0, 0, 0, 0, 0, 0]

func cast(c: Dictionary, sid: String, params: Dictionary) -> bool:
	teach(c, sid)
	give_turn(c)
	return eng.execute(c.id, "sp:" + sid, params)

func torch(c: Dictionary) -> void:
	eng.add_effect(c, {"name": "Torch (lit)", "src": c.id, "light_uid": "t_" + c.id, "light_ft": 40, "light_bright": 20, "light_id": "torch", "rounds": 600, "tick_cid": c.id})

func untorch(c: Dictionary) -> void:
	eng.remove_effects_where(c, func(e): return e.has("light_uid"))

func _ready() -> void:
	print("== bright light changes nothing")
	var r := board([["guard", "party", Vector2i(2, 5)], ["goblin", "enemy", Vector2i(6, 5)]])
	var guard: Dictionary = r[0]
	var gob: Dictionary = r[1]
	check(Lighting.all_bright(eng) and eng.can_see(guard, gob) and eng.attack_advantage(guard, gob, true) == 0, "bright: the guard sees the goblin and attacks normally")

	print("== darkness")
	eng.s.light = "dark"
	check(Lighting.level_at(eng, Vector2i(6, 5)) == Lighting.DARK, "dark ambient: an unlit cell is dark")
	check(not eng.can_see(guard, gob), "no darkvision: the guard can't see the goblin 20 ft away in the dark")
	check(eng.can_see(gob, guard), "darkvision 60 ft: the goblin sees the guard")
	check(Lighting.seen_level(eng, gob, guard.pos) == Lighting.DIM, "darkvision sees darkness as dim light")
	check(eng.attack_advantage(guard, gob, true) == -1, "attacking a creature you can't see: disadvantage")
	check(eng.attack_advantage(gob, guard, true) == 1, "attacked by a creature you can't see: advantage")
	check(Lighting.dark_reason(eng, guard, gob) == "darkness", "the reason reads 'darkness'")
	gob.pos = Vector2i(16, 5)   # 70 ft: past the goblin's darkvision
	check(not eng.can_see(gob, guard), "beyond its darkvision range the goblin can't see the guard either")
	check(eng.attack_advantage(gob, guard, false) == 0, "two creatures that can't see each other roll normally")
	gob.pos = Vector2i(6, 5)

	print("== a torch")
	torch(guard)
	check(Lighting.level_at(eng, Vector2i(6, 5)) == Lighting.BRIGHT and Lighting.level_at(eng, Vector2i(9, 5)) == Lighting.DIM and Lighting.level_at(eng, Vector2i(11, 5)) == Lighting.DARK,
		"a torch: bright to 20 ft, dim to 40 ft, dark beyond")
	check(eng.can_see(guard, gob) and eng.attack_advantage(guard, gob, true) == 0 and eng.attack_advantage(gob, guard, true) == 0, "in torchlight both see each other: normal attacks")
	gob.pos = Vector2i(9, 5)
	check(eng.can_see(guard, gob) and Lighting.creature_level(eng, guard, gob) == Lighting.DIM, "35 ft away the goblin is in dim light: seen, lightly obscured")
	check(Lighting.passive_vs(eng, guard, gob) == int(guard.passive) - 5, "dim light: -5 to passive Perception")
	check(Lighting.passive_vs(eng, gob, guard) == int(gob.passive), "the goblin sees the torch-bearer in bright light: no penalty")
	gob.pos = Vector2i(12, 5)
	check(not eng.can_see(guard, gob) and eng.can_see(gob, guard), "past the torchlight the goblin sees the guard but not the other way round")
	gob.pos = Vector2i(5, 5)
	for y in 12:
		eng.set_cell(Vector2i(4, y), EngineBase.WALL)
	check(Lighting.level_at(eng, Vector2i(5, 5)) == Lighting.DARK, "walls stop the light")
	for y in 12:
		eng.set_cell(Vector2i(4, y), EngineBase.FLOOR)
	gob.pos = Vector2i(6, 5)
	untorch(guard)
	check(not eng.can_see(guard, gob), "torch out: dark again")

	print("== the light the target carries")
	torch(gob)
	check(eng.can_see(guard, gob), "a creature carrying a torch is seen from the dark")
	# Put it out again: the checks below are about the room's light, not the goblin's own torch.
	untorch(gob)
	check(not eng.can_see(guard, gob), "torch out again: the goblin is back in the dark")

	print("== a burning torch on the floor")
	MapObjects.list(eng.s).append({"id": "o1", "k": "torch", "pos": Vector2i(7, 5), "hp": 1, "max_hp": 1})
	check(eng.can_see(guard, gob), "a torch lying on the floor lights the goblin beside it")
	eng.s.objects = []

	print("== dim ambient")
	eng.s.light = "dim"
	check(eng.can_see(guard, gob) and eng.attack_advantage(guard, gob, true) == 0, "dim light: creatures are seen (only lightly obscured)")
	check(Lighting.passive_vs(eng, guard, gob) == int(guard.passive) - 5 and Lighting.passive_vs(eng, gob, guard) == int(gob.passive), "dim light: -5 passive Perception, but darkvision treats dim as bright")

	print("== hiding in the dark")
	eng.s.light = "dark"
	guard.passive = 100
	give_turn(gob)
	eng.execute(gob.id, "hide", {})
	check(gob.get("hidden", false), "a creature the enemy can't see by the light hides from it (even against passive 100)")
	gob.hidden = false
	torch(guard)
	give_turn(gob)
	eng.execute(gob.id, "hide", {})
	check(not gob.get("hidden", false), "in torchlight it has to beat passive Perception")
	untorch(guard)
	guard.passive = 12

	print("== spells that need a creature you can see")
	r = board([["guard", "party", Vector2i(2, 5)], ["goblin", "enemy", Vector2i(6, 5)]], "dark")
	guard = r[0]
	gob = r[1]
	gob.max_hp = 500
	gob.hp = 500
	check(eng.sight_needed({"spell": "hold_person", "target": "enemy"}), "Hold Person needs sight")
	check(not eng.sight_needed({"spell": "fire_bolt", "target": "enemy"}), "Fire Bolt (an attack roll) doesn't")
	check(not eng.sight_needed({"spell": "cure_wounds", "target": "ally"}), "Cure Wounds (touch) doesn't")
	check(not cast(guard, "hold_person", {"targets": [gob.id], "slot": 2}), "Hold Person can't target a goblin hidden in darkness")
	check(guard.slots_used[1] == 0, "and no slot is spent")
	check(cast(guard, "fire_bolt", {"targets": [gob.id]}), "Fire Bolt can still be aimed at it (with disadvantage)")
	torch(guard)
	check(cast(guard, "hold_person", {"targets": [gob.id], "slot": 2}), "with a torch lit, Hold Person can target it")
	untorch(guard)

	print("== opportunity attacks")
	r = board([["guard", "party", Vector2i(2, 5)], ["goblin", "enemy", Vector2i(3, 5)]], "dark")
	guard = r[0]
	gob = r[1]
	check(eng.opportunity_threats(gob, [Vector2i(4, 5), Vector2i(5, 5)]).is_empty(), "the guard can't see the goblin leave its reach in the dark: no opportunity attack")
	torch(guard)
	check(not eng.opportunity_threats(gob, [Vector2i(4, 5), Vector2i(5, 5)]).is_empty(), "in torchlight it can")
	check(not eng.opportunity_threats(guard, [Vector2i(1, 5), Vector2i(0, 5)]).is_empty(), "the goblin (darkvision) gets its opportunity attack in the dark")

	print("== Light")
	r = board([["guard", "party", Vector2i(2, 5)], ["goblin", "enemy", Vector2i(6, 5)], ["guard", "party", Vector2i(2, 6)]], "dark")
	guard = r[0]
	gob = r[1]
	var guard2: Dictionary = r[2]
	check(cast(guard, "light", {"targets": [guard.id]}), "Light is castable in combat")
	check(Inventory.light_sources(guard).any(func(l): return int(l.ft) == 40 and int(l.bright) == 20), "Light: bright 20 ft, dim 20 ft more")
	check(eng.can_see(guard, gob), "the guard sees the goblin by its own Light")
	check(cast(guard, "light", {"targets": [guard2.id]}), "Light cast again on another creature")
	check(Inventory.light_sources(guard).is_empty() and not Inventory.light_sources(guard2).is_empty(), "the first Light ends when it's cast again")

	print("== Darkness dispels Light; Daylight dispels Darkness")
	check(cast(gob, "darkness", {"cell": Vector2i(4, 8), "slot": 2}), "Darkness cast")
	check(Inventory.light_sources(guard2).is_empty(), "Darkness snuffs out a Light spell it overlaps")
	check(Lighting.is_magic_dark(eng, Vector2i(4, 8)) and Lighting.level_at(eng, Vector2i(4, 8)) == Lighting.DARK, "magical darkness")
	var inside := Vector2i(4, 8)
	gob.pos = inside
	guard.senses = "darkvision 60 ft"
	check(not eng.can_see(guard, gob), "darkvision can't see into magical darkness")
	guard.senses = ""
	guard.invocations = ["devils_sight"]
	check(eng.can_see(guard, gob), "Devil's Sight can")
	guard.invocations = []
	torch(guard)
	check(not eng.can_see(guard, gob), "a torch doesn't light magical darkness")
	untorch(guard)
	gob.pos = Vector2i(6, 5)
	check(cast(guard, "daylight", {"cell": Vector2i(8, 8), "slot": 3}), "Daylight cast")
	check(not Lighting.is_magic_dark(eng, inside), "Daylight dispels the Darkness")
	check(Lighting.level_at(eng, Vector2i(8, 8)) == Lighting.BRIGHT and Lighting.level_at(eng, Vector2i(8, 0)) == Lighting.BRIGHT, "Daylight: bright light 60 ft around")

	print("== Dancing Lights and Flaming Sphere")
	r = board([["guard", "party", Vector2i(2, 5)], ["goblin", "enemy", Vector2i(14, 5)]], "dark")
	guard = r[0]
	gob = r[1]
	check(cast(guard, "dancing_lights", {"cell": Vector2i(15, 5)}), "Dancing Lights cast at a point 65 ft away")
	check(eng.can_see(guard, gob) and Lighting.creature_level(eng, guard, gob) == Lighting.DIM, "the goblin beside the lights is seen in dim light")
	var mover: Array = eng.get_actions(guard).filter(func(a): return str(a.name) == "Move Dancing Lights")
	check(mover.size() == 1 and mover[0].cost == "bonus", "a bonus action moves the lights")
	eng.end_concentration(guard, true)
	check(not eng.can_see(guard, gob), "the lights go out with concentration")
	check(cast(guard, "flaming_sphere", {"cell": Vector2i(13, 4), "slot": 2}), "Flaming Sphere cast")
	check(eng.can_see(guard, gob), "Flaming Sphere sheds light too")

	print("== Darkvision spell")
	r = board([["guard", "party", Vector2i(2, 5)], ["goblin", "enemy", Vector2i(8, 5)]], "dark")
	guard = r[0]
	gob = r[1]
	check(not eng.can_see(guard, gob), "before: the guard can't see the goblin 30 ft away")
	check(cast(guard, "darkvision", {"targets": [guard.id], "slot": 2}), "Darkvision cast on the guard")
	check(Lighting.sense_ft(guard, "darkvision") == 60 and eng.can_see(guard, gob), "after: darkvision 60 ft sees the goblin")
	check(Fog.special_sight_ft(guard) == 60, "and the fog of war knows it")
	var wd := int(eng.s.w)
	var vgrid := Lighting.view_grid(eng, [guard])
	check(Lighting.grid(eng)[5 * wd + 8] == Lighting.DARK and vgrid[5 * wd + 8] == Lighting.DIM, "the map is shaded as the guard sees it: darkness within darkvision shows as dim")
	check(vgrid[5 * wd + 15] == Lighting.DARK, "beyond its darkvision the map stays dark")
	check(Lighting.view_grid(eng, [])[5 * wd + 8] == Lighting.DARK, "with no viewers the shading is the true light")

	print("== Sunlight Sensitivity")
	r = board([["kobold", "enemy", Vector2i(2, 5)], ["guard", "party", Vector2i(3, 5)]], "daylight")
	var kob: Dictionary = r[0]
	guard = r[1]
	check(eng.attack_advantage(kob, guard, true) == -1, "a kobold in direct sunlight attacks at disadvantage")
	eng.s.light = "bright"
	check(eng.attack_advantage(kob, guard, true) != -1, "not under ordinary bright light")

	print("== fog of war in the dark")
	r = board([["guard", "party", Vector2i(2, 5)], ["goblin", "party", Vector2i(2, 8)]], "dark")
	guard = r[0]
	gob = r[1]
	eng.s.fog = {"mode": "soft", "shared": true, "range": 0}
	var w := int(eng.s.w)
	var v := Fog.vision(eng, guard)
	check(v[5 * w + 2] == 1 and v[5 * w + 4] == 0, "no darkvision, no light: the guard sees only its own space")
	torch(guard)
	v = Fog.vision(eng, guard)
	check(v[5 * w + 9] == 1 and v[5 * w + 12] == 0, "a torch: it sees out to 40 ft")
	untorch(guard)
	var vg := Fog.vision(eng, gob)
	check(vg[8 * w + 13] == 1 and vg[8 * w + 15] == 0, "darkvision 60 ft: the goblin sees 60 ft and no further")
	torch(guard)
	vg = Fog.vision(eng, gob)
	check(vg[5 * w + 2] == 1, "it also sees the torch-lit guard")
	eng.s.light = "bright"
	untorch(guard)
	v = Fog.vision(eng, guard)
	check(v[5 * w + 25] == 1, "bright light: sight is unlimited again")


	print("== aiming a bullseye lantern")
	r = board([["guard", "party", Vector2i(10, 6)], ["goblin", "enemy", Vector2i(25, 1)]], "dark")
	guard = r[0]
	gob = r[1]
	check(not Lighting.has_beam(guard), "no lantern: nothing to aim")
	eng.add_effect(guard, {"name": "Bullseye lantern (lit)", "src": guard.id, "light_uid": "b_" + guard.id, "light_ft": 120, "light_bright": 60, "light_id": "lantern_bullseye", "rounds": 600, "tick_cid": guard.id})
	check(Lighting.has_beam(guard), "a lit bullseye lantern is a beam")
	guard.facing = [1, 0]
	var east: Vector2i = guard.pos + Vector2i(8, 0)
	var ne: Vector2i = guard.pos + Vector2i(6, -6)
	var se: Vector2i = guard.pos + Vector2i(6, 6)
	check(Lighting.level_at(eng, east) > Lighting.DARK and Lighting.level_at(eng, ne) == Lighting.DARK, "facing east lights straight ahead, not off at 45 degrees")
	check(eng.face(guard, guard.pos + Vector2i(4, -2)) and guard.facing == [2, -1], "facing keeps the exact angle (reduced [dx, dy])")
	check(Lighting.level_at(eng, ne) > Lighting.DARK and Lighting.level_at(eng, se) == Lighting.DARK, "turned: the beam now lights up and to the right, not down")
	check(not eng.face(guard, guard.pos + Vector2i(8, -4)), "the same angle again changes nothing")
	check(not eng.face(guard, guard.pos), "can't face its own square")
	give_turn(guard)
	var before := int(guard.turn.get("action", 0))
	eng.face(guard, guard.pos + Vector2i(-3, 0))
	check(guard.facing == [-1, 0] and int(guard.turn.get("action", 0)) == before and eng.move_left(guard) == eng.eff_speed(guard), "turning is free: no action, no movement")
	var pc: Array = Lighting.beam_cells(eng, guard, guard.pos + Vector2i(0, 3))
	check(pc.has(guard.pos + Vector2i(0, 4)) and not pc.has(guard.pos + Vector2i(0, -4)) and not pc.has(guard.pos + Vector2i(5, 0)), "the aiming preview shows the cone toward the pointer")
	check(guard.facing == [-1, 0], "previewing doesn't turn the guard")
	eng.add_effect(guard, {"name": "Paralyzed", "src": guard.id, "cond": "paralyzed", "rounds": 1})
	check(not eng.face(guard, guard.pos + Vector2i(0, 3)), "an incapacitated creature can't turn")

	print("== aiming through the server (the \"face\" request)")
	Session.start_offline("DM", 20, 12)
	Session.auto_monsters = false
	var ch: Dictionary = CharacterStore.premades()[0].duplicate(true)
	var hero: Dictionary = Session.engine.C(Session.add_character(ch, 1, Vector2i(5, 5)))
	var other: Dictionary = Session.engine.C(Session.add_character(ch, 1, Vector2i(5, 8)))
	Session.engine.add_effect(hero, {"name": "Bullseye lantern (lit)", "src": hero.id, "light_uid": "b_srv", "light_ft": 120, "light_bright": 60, "light_id": "lantern_bullseye", "rounds": 600, "tick_cid": hero.id})
	hero.owner = 5
	other.owner = 6
	Session._handle(5, {"type": "face", "cid": hero.id, "to": Vector2i(5, 1)})
	check(hero.facing == [0, -1], "out of combat, a player turns their own character")
	Session._handle(6, {"type": "face", "cid": hero.id, "to": Vector2i(9, 5)})
	check(hero.facing == [0, -1], "another player can't turn it")
	Session.add_monster("goblin", Vector2i(16, 5))
	Session.request({"type": "dm_start_combat"})
	if Session.state.in_combat:
		var mine: bool = Session.engine.is_turn_of(hero)
		Session._handle(5, {"type": "face", "cid": hero.id, "to": Vector2i(1, 5)})
		check(hero.facing == ([-1, 0] if mine else [0, -1]), "in combat, only on its own turn")
		Session.request({"type": "face", "cid": hero.id, "to": Vector2i(9, 7)})
		check(hero.facing == [2, 1], "the DM can turn it any time")
	else:
		check(false, "combat started")

	print("light_test: %s (%d failures)" % ["PASS" if errors == 0 else "FAIL", errors])
	get_tree().quit(1 if errors > 0 else 0)
