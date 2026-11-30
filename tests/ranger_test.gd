extends Node
## Ranger features that used to do nothing: Favored Foe / Favored Enemy, Deft Explorer / Natural Explorer,
## Primeval Awareness, the Beast Master's companion, Hide in Plain Sight, Vanish and Feral Senses.
## Run: Godot --headless --path . res://tests/ranger_test.tscn   (exit code 1 on failure)

var eng: CombatEngine
var fails := 0
var passes := 0

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)

func board(pcs: Array, mons: Array, fight := true) -> Array:
	var st = EngineBase.new_state(30, 16)
	eng = CombatEngine.new(st)
	var out: Array = []
	for row in pcs:
		var c = CombatantFactory.from_character(eng.new_id("p"), row[0], 1)
		c.pos = row[1]
		st.combatants[c.id] = c
		out.append(c)
	for row in mons:
		var m = CombatantFactory.from_monster(eng.new_id("m"), row[0])
		m.team = row[1]
		m.pos = row[2]
		st.combatants[m.id] = m
		out.append(m)
	if fight:
		eng.start_combat()
	return out

func give_turn(c: Dictionary) -> void:
	eng.s.turn = eng.s.order.find(c.id)
	eng.begin_turn(c)

func log_text() -> String:
	return "\n".join(eng.s.get("log", []))

func act(c: Dictionary, id: String) -> Dictionary:
	for a in eng.get_actions(c):
		if a.id == id:
			return a
	return {}

## A wood elf ranger, DEX 17 WIS 15.
func ranger(sub: String, level: int, choices := {}) -> Dictionary:
	var c = Rules.new_character()
	c.merge({"name": "Aria Vale", "race": "elf", "subrace": "wood_elf", "background": "outlander",
		"base_scores": {"str": 10, "dex": 15, "con": 14, "int": 10, "wis": 14, "cha": 8},
		"classes": [{"id": "ranger", "level": level, "subclass": sub}], "fighting_styles": ["archery"],
		"skills": ["stealth", "survival", "perception"],
		"spells": {"ranger": ["cure_wounds", "hunters_mark"]}, "choices": choices,
		"equipment": {"armor": "leather", "shield": false, "weapons": ["shortsword", "longbow"]}}, true)
	return c

func _ready() -> void:
	_explorer()
	_favored_foe()
	_primeval()
	_beast_master()
	_late_features()
	print("RANGER TEST DONE passed=%d failed=%d" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

func _explorer() -> void:
	var st1 = Rules.derive(ranger("hunter", 1))
	check(st1.features.has("favored_foe") and st1.features.has("deft_explorer"), "Tasha's features by default at 1st level")
	check(int(st1.resources.get("favored_foe", {}).get("max", 0)) == 2, "Favored Foe: proficiency bonus uses")
	check(int(st1.skills.survival) == int(st1.mods.wis) + 2 * int(st1.prof), "Canny: expertise in Survival (the default pick)")
	check(st1.feature_info.any(func(f): return f.id == "favored_foe") and not st1.feature_info.any(func(f): return f.id == "favored_enemy"), "the sheet lists Favored Foe in place of Favored Enemy")
	var st_phb = Rules.derive(ranger("hunter", 10, {"ranger_favored": "enemy", "ranger_explorer": "natural"}))
	check(not st_phb.features.has("favored_foe") and not st_phb.features.has("roving") and not st_phb.resources.has("favored_foe"), "PHB picks keep the PHB features")
	var base_speed: int = int(st_phb.speed)
	var st10 = Rules.derive(ranger("hunter", 10, {"canny_skill": "stealth"}))
	check(int(st10.speed) == base_speed + 5 and int(st10.climb) == int(st10.speed) and int(st10.swim) == int(st10.speed), "Roving: +5 ft, climb and swim speeds")
	check(int(st10.skills.stealth) == int(st10.mods.dex) + 2 * int(st10.prof), "Canny follows the sheet's pick")
	check(int(st10.resources.get("tireless", {}).get("max", 0)) == int(st10.prof), "Tireless: proficiency bonus uses")
	var bs = board([[ranger("hunter", 10), Vector2i(5, 5)]], [["goblin", "enemy", Vector2i(12, 5)]])
	var r: Dictionary = bs[0]
	give_turn(r)
	check(not act(r, "tireless").is_empty(), "Tireless is an action")
	eng.execute(r.id, "tireless", {})
	check(int(r.temp_hp) >= 1, "Tireless gives temporary HP")
	check(int(r.swim) > 0, "the combatant swims (Roving)")

func _favored_foe() -> void:
	var bs = board([[ranger("hunter", 6), Vector2i(5, 5)]], [["ogre", "enemy", Vector2i(6, 5)]])
	var r: Dictionary = bs[0]
	var o: Dictionary = bs[1]
	give_turn(r)
	var atk: Dictionary = eng.best_melee(r).duplicate(true)
	atk.damage = [{"dice": "1", "type": "slashing"}]
	var parts: Array = eng.weapon_damage(r, o, atk, {"crit": false, "hit": true}, {})
	var tot := 0
	for p in parts:
		tot += int(p.amount)
	check(tot >= 2 and tot <= 7, "the marking hit deals 1d6 extra at 6th level (got %d)" % tot)
	check(o.effects.any(func(e): return e.get("tag", "") == "favored_foe"), "the target is marked")
	check(str(r.conc.get("spell", "")) == "favored_foe", "Favored Foe takes concentration")
	check(eng.res_left(r, "favored_foe") == int(r.prof) - 1, "a use is spent")
	var parts2: Array = eng.weapon_damage(r, o, atk, {"crit": false, "hit": true}, {})
	check(parts2.size() == 1, "only the first hit each turn gets the extra die")
	# An automatic ranger concentrating on a spell doesn't drop it for the mark.
	var bs2 = board([[ranger("hunter", 6), Vector2i(5, 5)]], [["ogre", "enemy", Vector2i(6, 5)]])
	var r2: Dictionary = bs2[0]
	give_turn(r2)
	eng.start_concentration(r2, "hunters_mark", "Hunter's Mark")
	eng.weapon_damage(r2, bs2[1], atk, {"crit": false, "hit": true}, {})
	check(str(r2.conc.get("spell", "")) == "hunters_mark", "no automatic mark while concentrating on a spell")
	check("favored_foe" in EngineBase.fix_owned(r2), "Favored Foe has an ask / automatic / off setting")

func _primeval() -> void:
	var bs = board([[ranger("hunter", 3), Vector2i(5, 5)]], [["skeleton", "enemy", Vector2i(20, 5)], ["goblin", "enemy", Vector2i(22, 8)]])
	var r: Dictionary = bs[0]
	give_turn(r)
	var used0: int = int(r.slots_used[0])
	eng.execute(r.id, "primeval_awareness", {})
	check(int(r.slots_used[0]) == used0 + 1, "Primeval Awareness spends a slot")
	check(log_text().contains("undead") and not log_text().contains("goblins"), "it senses undead, not goblins")

func _beast_master() -> void:
	var bs = board([[ranger("beast_master", 3, {"ranger_beast": "panther"}), Vector2i(5, 5)]], [["ogre", "enemy", Vector2i(9, 5)]])
	var r: Dictionary = bs[0]
	var beast: Dictionary = eng.beast_companion_of(r)
	check(not beast.is_empty(), "the companion joins the fight")
	if beast.is_empty():
		return
	check(str(beast.name).contains("Panther"), "it is the beast picked on the sheet (%s)" % beast.name)
	check(int(beast.max_hp) == 13, "HP: the beast's own maximum (13) beats 4 x 3")
	check(int(beast.ac) == 12 + int(r.prof), "AC + proficiency bonus")
	check(eng.s.order.find(beast.id) == eng.s.order.find(r.id) + 1, "it acts right after the ranger")
	# No command: no attacking.
	give_turn(beast)
	var bite: Array = eng.get_actions(beast).filter(func(a): return a.get("cat", "") == "attack")
	check(not bite.is_empty() and bite.all(func(a): return not a.enabled), "without a command it can't attack")
	check(act(beast, "dodge").get("enabled", false), "it can always Dodge")
	give_turn(r)
	var cmd := act(r, "beast_cmd_attack")
	check(cmd.get("cost", "") == "action", "commanding an attack takes the action before Extra Attack")
	eng.execute(r.id, "beast_cmd_attack", {})
	give_turn(beast)
	check(eng.get_actions(beast).any(func(a): return a.get("cat", "") == "attack" and a.enabled), "commanded, it can attack")
	# 11th level: two attacks, magical; 5th level: the command takes one attack.
	var bs11 = board([[ranger("beast_master", 11), Vector2i(5, 5)]], [["ogre", "enemy", Vector2i(9, 5)]])
	var r11: Dictionary = bs11[0]
	var w11: Dictionary = eng.beast_companion_of(r11)
	check(int(w11.max_hp) == 44, "HP 4 x 11 for a wolf")
	check(int(w11.get("vals", {}).get("attacks", 1)) == 2 and w11.attacks[0].get("magic", false), "Bestial Fury and Exceptional Training")
	give_turn(r11)
	check(act(r11, "beast_cmd_attack").get("cost", "") == "attack", "with Extra Attack the command takes one attack")
	check(act(r11, "beast_cmd_other").get("cost", "") == "bonus", "Exceptional Training: bonus-action commands")
	# Death: no new companion until a long rest.
	eng.apply_damage(w11, [{"amount": 500, "type": "force"}], bs11[1])
	check(w11.dead and r11.get("companion_lost", false), "the companion dies and is marked lost")
	eng.end_combat()
	eng.start_combat()
	check(eng.beast_companion_of(r11).is_empty(), "a dead companion isn't replaced before a long rest")
	eng.long_rest()
	eng.start_combat()
	check(not eng.beast_companion_of(r11).is_empty(), "a new companion after the long rest")

func _late_features() -> void:
	var bs = board([[ranger("hunter", 18), Vector2i(5, 5)]], [["goblin", "enemy", Vector2i(6, 5)]], false)
	var r: Dictionary = bs[0]
	var g: Dictionary = bs[1]
	check(not act(r, "camouflage").is_empty(), "Hide in Plain Sight outside a fight")
	var before: int = eng.skill_bonus(r, "stealth")
	eng.execute(r.id, "camouflage", {})
	check(eng.skill_bonus(r, "stealth") == before + 10, "+10 Stealth while camouflaged")
	eng.move(r, Vector2i(5, 6))
	check(eng.skill_bonus(r, "stealth") == before, "moving ends the camouflage")
	eng.start_combat()
	give_turn(r)
	check(act(r, "b_hide").get("cost", "") == "bonus", "Vanish: hide as a bonus action")
	g.hidden = true
	check(eng.attack_advantage(r, g, true) >= 0, "Feral Senses: no disadvantage against a hidden target")
