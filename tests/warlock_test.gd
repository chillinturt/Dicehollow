extends Node
## The last class features automated in the 2026-12 audits. Warlock: Mystic Arcanum, Eldritch Master, Dark Delirium,
## Awakened Mind, Create Thrall, Accursed Specter, Master of Hexes, Undying Nature, Bottled Respite and Sanctuary
## Vessel, Limited Wish, Guardian Coil, Grasping Tentacles, Fathomless Plunge. Fighter leftovers: Know Your Enemy,
## Echo Avatar. The flavour features (Timeless Body, Thieves' Cant...) are only checked for their flag. Plus AI fights
## of every warlock patron.
## Run: Godot --headless --path . res://tests/warlock_test.tscn   (exit code 1 on failure)

var eng: CombatEngine
var fails := 0
var passes := 0

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)

## Board with characters [[character, cell], ...] and monsters [[id, team, cell], ...].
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

func clear_log() -> void:
	eng.s.log = []

func warlock(sub: String, level: int, extra := {}) -> Dictionary:
	var c = Rules.new_character()
	c.merge({"name": "Warlock %s" % sub, "race": "human", "background": "sage",
		"base_scores": {"str": 10, "dex": 14, "con": 14, "int": 10, "wis": 10, "cha": 18},
		"classes": [{"id": "warlock", "level": level, "subclass": sub}],
		"skills": ["arcana", "deception"],
		"spells": {"warlock": ["eldritch_blast", "hex", "hold_person", "counterspell", "banishment"]},
		"equipment": {"armor": "", "shield": false, "weapons": ["dagger"]}}, true)
	c.merge(extra, true)
	return c

func fighter(sub: String, level: int) -> Dictionary:
	var c = Rules.new_character()
	c.merge({"name": "Fighter %s" % sub, "race": "human", "background": "soldier",
		"base_scores": {"str": 16, "dex": 12, "con": 14, "int": 10, "wis": 10, "cha": 10},
		"classes": [{"id": "fighter", "level": level, "subclass": sub}],
		"equipment": {"armor": "", "shield": false, "weapons": ["longsword"]}}, true)
	return c

func buddy(name := "Buddy") -> Dictionary:
	return fighter("champion", 5)

func beef(c: Dictionary, hp := 300) -> void:
	c.max_hp = hp
	c.hp = hp

func fail_saves(c: Dictionary) -> void:
	for ab in Data.ABILITIES:
		c.save_bonus[ab] = -40

func pass_saves(c: Dictionary) -> void:
	for ab in Data.ABILITIES:
		c.save_bonus[ab] = 40

func action(c: Dictionary, id: String) -> Dictionary:
	for a in eng.get_actions(c):
		if a.id == id:
			return a
	return {}

func tagged(c: Dictionary, tag: String) -> bool:
	return eng.has_tag(c, tag)

func summons_of(c: Dictionary) -> Array:
	return eng.all_combatants().filter(func(o): return str(o.get("summoner", "")) == str(c.id) and not o.dead)

func kill(t: Dictionary, by: Dictionary) -> void:
	eng.apply_damage(t, [{"amount": 500, "type": "force"}], by, {})

func _ready() -> void:
	_sheet()
	_arcanum_master()
	_archfey_goo()
	_hexblade()
	_undying()
	_genie()
	_limited_wish()
	_fathomless()
	_fighter_leftovers()
	_brawl()
	print("WARLOCK TEST DONE passed=%d failed=%d" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ------------------------------------------------------------------ sheet rules

func _sheet() -> void:
	for id in ["mystic_arcanum", "eldritch_master", "dark_delirium", "awakened_mind", "create_thrall", "accursed_specter", "master_of_hexes",
			"undying_nature", "sanctuary_vessel", "limited_wish", "guardian_coil", "grasping_tentacles", "fathomless_plunge", "genies_vessel",
			"visions_of_the_past", "timeless_body", "know_your_enemy", "echo_avatar", "detect_portal", "thieves_cant", "infiltration_expertise",
			"impostor", "alter_memories", "malleable_illusions", "illusory_reality", "minor_alchemy"]:
		check(bool(Data.feature(id).get("auto", false)), "%s is flagged as automated" % id)
	# Mystic Arcanum: one spell per level reached, from the sheet's picks.
	var ch: Dictionary = warlock("fiend", 17)
	var st = Rules.derive(ch)
	var ae: Array = st.casting.filter(func(e): return str(e["class"]) == "feat_mystic_arcanum")
	check(ae.size() == 1 and (ae[0].spells as Array).size() == 4, "Mystic Arcanum: four spells (6th-9th) at 17th level")
	check(ae.size() == 1 and "circle_of_death" in ae[0].spells and "power_word_kill" in ae[0].spells, "Mystic Arcanum: default picks")
	check(st.resources.has("innate_circle_of_death") and int(st.resources.innate_circle_of_death.max) == 1 and str(st.resources.innate_circle_of_death.reset) == "long", "Mystic Arcanum: each once per long rest")
	ch.choices = {"arcanum_6": "eyebite", "arcanum_7": "fireball"}
	var arc: Array = Rules.mystic_arcana(ch)
	check(arc[0] == "eyebite" and arc[1] == "finger_of_death", "Mystic Arcanum: the sheet's pick, and a spell of the wrong level is refused")
	check(Rules.mystic_arcana(warlock("fiend", 13)).size() == 2 and Rules.mystic_arcana(warlock("fiend", 10)).is_empty(), "Mystic Arcanum: 6th and 7th at 13th, none at 10th")
	var keys: Array = Progression.feature_choices(Rules.derive(warlock("fiend", 13)).features.keys(), warlock("fiend", 13)).map(func(x): return str(x.key))
	check("arcanum_6" in keys and "arcanum_7" in keys and not "arcanum_8" in keys, "Mystic Arcanum: the sheet offers the picks for its level")
	var lv: Dictionary = Data.cls("warlock").features
	check("mystic_arcanum" in lv.get("13", []) and "mystic_arcanum" in lv.get("17", []), "Mystic Arcanum: the level-up asks again at 13, 15 and 17")
	# Grasping Tentacles.
	var ft = Rules.derive(warlock("fathomless", 10))
	check(ft.casting.any(func(e): return str(e["class"]) == "feat_grasping_tentacles" and "evards_black_tentacles" in e.spells and e.slot_cast), "Grasping Tentacles: Evard's Black Tentacles on the sheet, free once and with slots")
	check(ft.resources.has("innate_evards_black_tentacles"), "Grasping Tentacles: the free use")
	# Uses.
	check(int(Rules.derive(warlock("archfey", 14)).resources.dark_delirium.max) == 1 and str(Rules.derive(warlock("archfey", 14)).resources.dark_delirium.reset) == "short", "Dark Delirium: once per short rest")
	check(int(Rules.derive(warlock("hexblade", 6)).resources.accursed_specter.max) == 1, "Accursed Specter: once per long rest")
	check(Rules.derive(warlock("genie", 1)).resources.has("genies_vessel") and Rules.derive(warlock("genie", 14)).resources.has("limited_wish"), "Bottled Respite and Limited Wish uses")
	check(Rules.derive(warlock("fathomless", 14)).resources.has("fathomless_plunge") and Rules.derive(warlock("fiend", 20)).resources.has("eldritch_master"), "Fathomless Plunge and Eldritch Master uses")

# ------------------------------------------------------------------ Mystic Arcanum, Eldritch Master

func _arcanum_master() -> void:
	var b: Array = board([[warlock("fiend", 11), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(12, 5)], ["orc", "enemy", Vector2i(13, 6)]])
	var w: Dictionary = b[0]
	give_turn(w)
	var ca: Dictionary = action(w, "sp:circle_of_death")
	check(not ca.is_empty() and ca.enabled and ca.get("innate", false) and ca.slots == [6], "Mystic Arcanum: Circle of Death castable at 6th level without a slot")
	var pact_before: int = int(w.get("pact_used", 0))
	check(eng.execute(w.id, "sp:circle_of_death", {"cell": Vector2i(12, 5), "slot": 6}), "Mystic Arcanum: cast")
	check(eng.res_left(w, "innate_circle_of_death") == 0 and int(w.get("pact_used", 0)) == pact_before, "Mystic Arcanum: the free use is spent, no Pact Magic slot")
	w.turn.action = 1
	check(not action(w, "sp:circle_of_death").enabled, "Mystic Arcanum: once per long rest")
	# Eldritch Master.
	b = board([[warlock("fiend", 20), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(20, 5)]], false)
	w = b[0]
	w.pact_used = 3
	var em: Dictionary = action(w, "eldritch_master")
	check(not em.is_empty() and em.enabled, "Eldritch Master: offered outside a fight with slots spent")
	check(eng.execute(w.id, "eldritch_master", {}) and int(w.pact_used) == 0 and eng.res_left(w, "eldritch_master") == 0, "Eldritch Master: every Pact Magic slot back, use spent")
	w.pact_used = 1
	check(not action(w, "eldritch_master").enabled, "Eldritch Master: once per long rest")
	b = board([[warlock("fiend", 20), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(20, 5)]])
	b[0].pact_used = 2
	give_turn(b[0])
	check(not action(b[0], "eldritch_master").enabled, "Eldritch Master: not in a fight")

# ------------------------------------------------------------------ Archfey, Great Old One

func _archfey_goo() -> void:
	var b: Array = board([[warlock("archfey", 14), Vector2i(5, 5)], [buddy(), Vector2i(5, 7)]], [["ogre", "enemy", Vector2i(9, 5)]])
	var w: Dictionary = b[0]
	var ally: Dictionary = b[1]
	var ogre: Dictionary = b[2]
	beef(ogre)
	fail_saves(ogre)
	give_turn(w)
	var dd: Dictionary = action(w, "dark_delirium")
	check(not dd.is_empty() and dd.enabled and dd.choices.size() == 2, "Dark Delirium: offered, charmed or frightened")
	check(eng.execute(w.id, "dark_delirium", {"targets": [ogre.id], "opts": {"mode": "charmed"}}), "Dark Delirium: used")
	check(eng.has_cond(ogre, "charmed") and str(w.conc.get("spell", "")) == "dark_delirium", "Dark Delirium: charmed, on the warlock's concentration")
	check(eng.charm_blocks(ogre, w) and eng.charm_blocks(ogre, ally), "Dark Delirium: it can't harm the warlock or anyone else")
	check(eng.res_left(w, "dark_delirium") == 0, "Dark Delirium: the use is spent")
	eng.apply_damage(ogre, [{"amount": 3, "type": "fire"}], ally, {})
	check(not eng.has_cond(ogre, "charmed") and not eng.charm_blocks(ogre, ally), "Dark Delirium: damage ends it")
	b = board([[warlock("archfey", 14), Vector2i(5, 5)], [buddy(), Vector2i(5, 7)]], [["ogre", "enemy", Vector2i(9, 5)]])
	fail_saves(b[2])
	give_turn(b[0])
	eng.execute(b[0].id, "dark_delirium", {"targets": [b[2].id], "opts": {"mode": "frightened"}})
	check(eng.has_cond(b[2], "frightened") and not eng.charm_blocks(b[2], b[0]) and eng.charm_blocks(b[2], b[1]), "Dark Delirium (frightened): it may still strike the warlock, nobody else")
	b = board([[warlock("archfey", 14), Vector2i(5, 5)]], [["ogre", "enemy", Vector2i(9, 5)]])
	pass_saves(b[1])
	give_turn(b[0])
	eng.execute(b[0].id, "dark_delirium", {"targets": [b[1].id], "opts": {"mode": "charmed"}})
	check(not eng.has_cond(b[1], "charmed") and b[0].conc.is_empty(), "Dark Delirium: a creature that saves is unaffected (no concentration)")
	# Create Thrall.
	b = board([[warlock("great_old_one", 14), Vector2i(5, 5)], [buddy(), Vector2i(5, 7)]], [["bandit", "enemy", Vector2i(6, 5)], ["wolf", "enemy", Vector2i(4, 5)]])
	w = b[0]
	var bandit: Dictionary = b[2]
	give_turn(w)
	clear_log()
	check(not eng.execute(w.id, "create_thrall", {"targets": [bandit.id]}) and log_text().contains("incapacitated"), "Create Thrall: the humanoid must be incapacitated")
	eng.add_effect(b[3], {"name": "Stunned", "cond": "stunned", "src": w.id, "rounds": 5, "tick_cid": w.id})
	check(not eng.execute(w.id, "create_thrall", {"targets": [b[3].id]}), "Create Thrall: only a humanoid")
	eng.add_effect(bandit, {"name": "Stunned", "cond": "stunned", "src": w.id, "rounds": 5, "tick_cid": w.id})
	check(eng.execute(w.id, "create_thrall", {"targets": [bandit.id]}), "Create Thrall: used on a stunned bandit")
	check(eng.has_cond(bandit, "charmed") and eng.charm_blocks(bandit, w) and eng.charm_blocks(bandit, b[1]), "Create Thrall: charmed, won't harm the warlock or its allies")
	eng._sp_remove_curse(b[1], Data.spell("remove_curse"), {}, [bandit], {})
	check(not eng.has_cond(bandit, "charmed"), "Create Thrall: Remove Curse ends it")

# ------------------------------------------------------------------ Hexblade

func _hexblade() -> void:
	var b: Array = board([[warlock("hexblade", 6), Vector2i(5, 5)]], [["bandit", "enemy", Vector2i(6, 5)], ["bandit", "enemy", Vector2i(6, 6)], ["orc", "enemy", Vector2i(4, 5)]])
	var w: Dictionary = b[0]
	give_turn(w)
	kill(b[1], w)
	var sp: Array = summons_of(w).filter(func(o): return str(o.get("accursed", "")) == str(w.id))
	check(sp.size() == 1 and str(sp[0].get("monster_id", "")) == "specter", "Accursed Specter: a slain humanoid rises as a specter")
	if sp.size() == 1:
		check(int(sp[0].temp_hp) == 3, "Accursed Specter: temporary hit points of half the warlock level")
		var base: int = int(CombatantFactory.from_monster("x", "specter").attacks[0].to_hit)
		check(int(sp[0].attacks[0].to_hit) == base + 4, "Accursed Specter: +CHA to its attack rolls")
		check(sp[0].get("own_init", false) and eng.s.order.has(sp[0].id), "Accursed Specter: rolls its own initiative")
	check(eng.res_left(w, "accursed_specter") == 0, "Accursed Specter: once per long rest")
	kill(b[2], w)
	check(summons_of(w).filter(func(o): return str(o.get("accursed", "")) != "").size() == 1, "Accursed Specter: no second specter before a long rest")
	kill(b[3], w)
	eng.end_combat()
	eng.long_rest()
	check(summons_of(w).filter(func(o): return str(o.get("accursed", "")) != "").is_empty(), "Accursed Specter: it leaves at the warlock's long rest")
	# Master of Hexes.
	b = board([[warlock("hexblade", 14), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)], ["ogre", "enemy", Vector2i(8, 5)]])
	w = b[0]
	w.hp = 20
	eng.add_effect(b[1], {"name": "Hexblade's Curse", "tag": "hexblade_curse", "src": w.id, "rounds": 10, "tick_cid": w.id})
	kill(b[1], w)
	check(b[2].effects.any(func(e): return e.get("tag", "") == "hexblade_curse" and str(e.src) == str(w.id)), "Master of Hexes: the curse moves to another creature")
	check(int(w.hp) == 20, "Master of Hexes: no hit points from the death when the curse moves")
	b = board([[warlock("hexblade", 13), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)], ["ogre", "enemy", Vector2i(8, 5)]])
	b[0].hp = 20
	eng.add_effect(b[1], {"name": "Hexblade's Curse", "tag": "hexblade_curse", "src": b[0].id, "rounds": 10, "tick_cid": b[0].id})
	kill(b[1], b[0])
	check(int(b[0].hp) > 20 and not b[2].effects.any(func(e): return e.get("tag", "") == "hexblade_curse"), "Without Master of Hexes: the warlock heals and the curse ends")

# ------------------------------------------------------------------ Undying

func _undying() -> void:
	var b: Array = board([[warlock("undying", 10), Vector2i(5, 5)], [buddy(), Vector2i(5, 7)]], [["mage", "enemy", Vector2i(20, 5)]])
	var gas: Dictionary = Data.spell("stinking_cloud").combat.zone
	clear_log()
	eng._resolve_area_effect(b[2], b[0], gas, 15, "stinking_cloud", 0)
	check(log_text().contains("unaffected by the gas"), "Undying Nature: holding its breath, the warlock ignores Stinking Cloud")
	clear_log()
	eng._resolve_area_effect(b[2], b[1], gas, 15, "stinking_cloud", 0)
	check(not log_text().contains("unaffected by the gas"), "Undying Nature: a creature that breathes is affected")

# ------------------------------------------------------------------ Genie: Bottled Respite, Sanctuary Vessel

func _genie() -> void:
	var b: Array = board([[warlock("genie", 10), Vector2i(5, 5)], [buddy(), Vector2i(5, 8)], [buddy("Far"), Vector2i(25, 5)]], [["orc", "enemy", Vector2i(12, 5)]])
	var w: Dictionary = b[0]
	var ally: Dictionary = b[1]
	var orc: Dictionary = b[3]
	give_turn(w)
	var br: Dictionary = action(w, "bottled_respite")
	check(not br.is_empty() and br.enabled and br.choices.size() == 2, "Bottled Respite: offered, with Sanctuary Vessel's choice")
	check(eng.execute(w.id, "bottled_respite", {"opts": {"mode": "allies"}}), "Bottled Respite: used")
	check(eng.in_vessel(w) and eng.in_vessel(ally) and not eng.in_vessel(b[2]), "Sanctuary Vessel: an ally within 30 ft comes in, a far one doesn't")
	check(not eng.enemies_of(orc).any(func(o): return o.id == w.id or o.id == ally.id), "Bottled Respite: nothing outside can target those inside")
	check(eng.res_left(w, "genies_vessel") == 0, "Bottled Respite: once per long rest")
	check(action(w, "vessel_rest").enabled == false, "Sanctuary Vessel: no resting in the vessel during a fight")
	eng.end_combat()
	w.pact_used = 2
	ally.hp = 5
	check(eng.execute(w.id, "vessel_rest", {}), "Sanctuary Vessel: rest in the vessel")
	check(int(w.pact_used) == 0 and int(ally.get("vessel_hd", 0)) == int(w.prof), "Sanctuary Vessel: a short rest's benefits, and the Hit Dice bonus ready")
	clear_log()
	eng.spend_hit_dice(ally, 1)
	check(log_text().contains("Sanctuary Vessel") and not ally.has("vessel_hd"), "Sanctuary Vessel: the first Hit Die spent heals the bonus too")
	check(eng.execute(w.id, "leave_vessel", {}) and not eng.in_vessel(w) and not eng.in_vessel(ally), "Bottled Respite: leaving brings everyone out")
	# Alone, and the vessel spilling out when the warlock drops.
	b = board([[warlock("genie", 6), Vector2i(5, 5)], [buddy(), Vector2i(5, 7)]], [["orc", "enemy", Vector2i(20, 5)]])
	give_turn(b[0])
	check(action(b[0], "bottled_respite").get("choices", []).is_empty(), "Bottled Respite: alone before Sanctuary Vessel")
	eng.execute(b[0].id, "bottled_respite", {})
	check(eng.in_vessel(b[0]) and not eng.in_vessel(b[1]), "Bottled Respite: only the warlock goes in")
	b = board([[warlock("genie", 10), Vector2i(5, 5)], [buddy(), Vector2i(5, 7)]], [["orc", "enemy", Vector2i(20, 5)]])
	give_turn(b[0])
	eng.execute(b[0].id, "bottled_respite", {"opts": {"mode": "allies"}})
	b[0].hp = 0
	eng._vessel_check()
	check(not eng.in_vessel(b[1]), "Bottled Respite: everyone is ejected when the warlock drops")

# ------------------------------------------------------------------ Genie: Limited Wish

func _limited_wish() -> void:
	var b: Array = board([[warlock("genie", 14), Vector2i(5, 5)]], [["ogre", "enemy", Vector2i(14, 5)]])
	var w: Dictionary = b[0]
	give_turn(w)
	var lw: Dictionary = action(w, "limited_wish")
	check(not lw.is_empty() and lw.enabled and str(lw.cost) == "free" and lw.choices.size() > 100, "Limited Wish: offered, free to name the spell, a long list")
	check(lw.choices.any(func(r): return r[0] == "fireball") and not lw.choices.any(func(r): return r[0] == "shield") and not lw.choices.any(func(r): return r[0] == "wish"), "Limited Wish: 1-action spells of 6th level or lower only")
	check(eng.execute(w.id, "limited_wish", {"opts": {"spell": "fireball"}}), "Limited Wish: Fireball named")
	var fa: Dictionary = action(w, "lw:fireball")
	check(not fa.is_empty() and fa.enabled and fa.slots == [3] and str(fa.cost) == "action", "Limited Wish: Fireball castable with its action, at 3rd level")
	var pact_before: int = int(w.get("pact_used", 0))
	check(eng.execute(w.id, "lw:fireball", {"cell": Vector2i(14, 5), "slot": 3}), "Limited Wish: Fireball cast")
	check(int(w.get("pact_used", 0)) == pact_before and eng.res_left(w, "limited_wish") == 0, "Limited Wish: no slot used, the wish is spent")
	var wait: int = int(w.get("wish_wait", 0))
	check(wait >= 1 and wait <= 4 and action(w, "lw:fireball").is_empty(), "Limited Wish: 1d4 long rests to wait, the spell is gone")
	check(not action(w, "limited_wish").enabled, "Limited Wish: can't be named again yet")
	eng.end_combat()
	var rests := 0
	while eng.res_left(w, "limited_wish") <= 0 and rests < 6:
		eng.long_rest()
		rests += 1
	check(rests == wait, "Limited Wish: back after exactly the rolled number of long rests (%d / %d)" % [rests, wait])
	# Costly components are waived.
	b = board([[warlock("genie", 14), Vector2i(5, 5)]], [["ogre", "enemy", Vector2i(14, 5)]], false)
	b[0].coins = {"cp": 0, "sp": 0, "ep": 0, "gp": 0, "pp": 0}
	eng.execute(b[0].id, "limited_wish", {"opts": {"spell": "raise_dead"}})
	if Data.spell("raise_dead").get("casting_time", "") == "action":
		check(eng.spell_gold_cost(b[0], action(b[0], "lw:raise_dead"), Data.spell("raise_dead")) == 0, "Limited Wish: no costly components")

# ------------------------------------------------------------------ Fathomless

func _fathomless() -> void:
	# Guardian Coil.
	var b: Array = board([[warlock("fathomless", 10), Vector2i(5, 5)], [buddy(), Vector2i(10, 5)]], [["ogre", "enemy", Vector2i(11, 5)]])
	var w: Dictionary = b[0]
	var ally: Dictionary = b[1]
	beef(ally)
	eng.add_effect(w, {"name": "Tentacle of the Deeps", "tag": "tentacle", "pos": Vector2i(11, 6), "src": w.id, "rounds": 10, "tick_cid": w.id, "tick_on": "start"})
	w.turn.reaction = 1
	clear_log()
	var before: int = int(ally.hp)
	eng.apply_damage(ally, [{"amount": 20, "type": "slashing"}], b[2], {"attack": true})
	check(log_text().contains("Guardian Coil") and before - int(ally.hp) < 20, "Guardian Coil: damage near the tentacle is reduced")
	check(not eng.can_react(w), "Guardian Coil: uses the warlock's reaction")
	ally.pos = Vector2i(20, 12)
	b[0].turn.reaction = 1
	clear_log()
	eng.apply_damage(ally, [{"amount": 20, "type": "slashing"}], b[2], {"attack": true})
	check(not log_text().contains("Guardian Coil"), "Guardian Coil: not for a creature far from the tentacle")
	# Grasping Tentacles.
	b = board([[warlock("fathomless", 10), Vector2i(5, 5)]], [["ogre", "enemy", Vector2i(12, 5)]])
	w = b[0]
	beef(w)
	give_turn(w)
	var ga: Dictionary = action(w, "sp:evards_black_tentacles")
	check(not ga.is_empty() and ga.enabled and ga.get("innate", false), "Grasping Tentacles: Evard's Black Tentacles free to cast")
	check(eng.execute(w.id, "sp:evards_black_tentacles", {"cell": Vector2i(12, 5), "slot": 4}), "Grasping Tentacles: cast")
	check(int(w.temp_hp) >= 10 and eng.res_left(w, "innate_evards_black_tentacles") == 0, "Grasping Tentacles: temporary hit points equal to the warlock level, free use spent")
	check(str(w.conc.get("spell", "")) == "evards_black_tentacles", "Grasping Tentacles: concentrating on it")
	fail_saves(w)
	eng.apply_damage(w, [{"amount": 60, "type": "fire"}], b[1], {})
	check(str(w.conc.get("spell", "")) == "evards_black_tentacles", "Grasping Tentacles: damage can't break the concentration")
	w.turn.action = 1
	var ga2: Dictionary = action(w, "sp:evards_black_tentacles")
	check(ga2.enabled and not ga2.get("innate", false), "Grasping Tentacles: then cast with warlock slots")
	# Fathomless Plunge.
	b = board([[warlock("fathomless", 14), Vector2i(3, 3)], [buddy(), Vector2i(3, 5)], [buddy("Far"), Vector2i(3, 14)]], [["orc", "enemy", Vector2i(28, 14)]], false)
	for x in range(20, 25):
		for y in range(3, 8):
			eng.set_cell(Vector2i(x, y), EngineBase.WATER)
	clear_log()
	check(not eng.execute(b[0].id, "fathomless_plunge", {"cell": Vector2i(10, 10), "opts": {"mode": "allies"}}), "Fathomless Plunge: needs water")
	check(eng.execute(b[0].id, "fathomless_plunge", {"cell": Vector2i(22, 5), "opts": {"mode": "allies"}}), "Fathomless Plunge: used")
	check(eng.dist_to_cell(b[0], Vector2i(22, 5)) <= 15 and eng.dist_to_cell(b[1], Vector2i(22, 5)) <= 15, "Fathomless Plunge: the warlock and a nearby ally arrive at the water")
	check(b[2].pos == Vector2i(3, 14), "Fathomless Plunge: an ally farther than 30 ft stays behind")
	check(eng.res_left(b[0], "fathomless_plunge") == 0, "Fathomless Plunge: once per short rest")

# ------------------------------------------------------------------ fighter leftovers

func _fighter_leftovers() -> void:
	var b: Array = board([[fighter("battle_master", 7), Vector2i(5, 5)]], [["ogre", "enemy", Vector2i(12, 5)]], false)
	var f: Dictionary = b[0]
	var ogre: Dictionary = b[1]
	var ky: Dictionary = action(f, "know_your_enemy")
	check(not ky.is_empty() and ky.enabled and ky.choices.size() == 10 and ky.choices2.size() == 10, "Know Your Enemy: offered outside a fight, two traits to pick")
	clear_log()
	check(eng.execute(f.id, "know_your_enemy", {"targets": [ogre.id], "opts": {"trait1": "str", "trait2": "levels"}}), "Know Your Enemy: used")
	var want_str: String = "equal to" if int(ogre.scores.str) == int(f.scores.str) else ("superior to" if int(ogre.scores.str) > int(f.scores.str) else "inferior to")
	check(log_text().contains("Strength score: %s yours" % want_str) and log_text().contains("Total class levels: inferior to yours"), "Know Your Enemy: the log compares the two traits")
	b = board([[fighter("battle_master", 7), Vector2i(5, 5)]], [["ogre", "enemy", Vector2i(12, 5)]])
	give_turn(b[0])
	check(not action(b[0], "know_your_enemy").enabled, "Know Your Enemy: not in a fight")
	# Echo Avatar.
	b = board([[fighter("echo_knight", 7), Vector2i(5, 5)]], [["ogre", "enemy", Vector2i(25, 14)]])
	f = b[0]
	give_turn(f)
	check(action(f, "echo_avatar").is_empty(), "Echo Avatar: needs an echo")
	eng.execute(f.id, "manifest_echo", {"cell": Vector2i(7, 5)})
	var echo: Array = eng.echoes_of(f)
	check(echo.size() == 1, "Echo Avatar: an echo is out")
	check(eng.execute(f.id, "echo_avatar", {}), "Echo Avatar: used")
	check(eng.has_cond(f, "blinded") and eng.has_cond(f, "deafened") and tagged(f, "echo_avatar"), "Echo Avatar: blinded and deafened in its own body")
	if echo.size() == 1:
		echo[0].pos = Vector2i(25, 5)
		eng._echo_leash(f)
		check(not eng.echoes_of(f).is_empty(), "Echo Avatar: the echo roams 100 ft away without fading")
		f.turn.action = 1
		check(eng.execute(f.id, "end_echo_avatar", {}) and not eng.has_cond(f, "blinded"), "Echo Avatar: ended at will")
		eng._echo_leash(f)
		check(eng.echoes_of(f).is_empty(), "Echo Avatar: once it ends, the far echo fades")

# ------------------------------------------------------------------ AI fights

func _brawl() -> void:
	var finished := 0
	var fights := 0
	for lv in [6, 10, 14, 20]:
		var st = EngineBase.new_state(24, 16)
		eng = CombatEngine.new(st)
		var ai = CombatAI.new(eng)
		var k := 0
		for sub in ["archfey", "fiend", "great_old_one", "hexblade", "celestial", "undying", "genie", "fathomless"]:
			var c = CombatantFactory.from_character(eng.new_id("p"), warlock(sub, lv), 1)
			c.pos = Vector2i(1 + (k % 3) * 2, 1 + (k / 3) * 2)
			c.ai = true
			st.combatants[c.id] = c
			k += 1
		var foes: Array = ["bandit", "ogre", "orc", "bandit_captain", "orc"] if lv < 14 else ["young_red_dragon", "ogre", "mage", "wight", "bandit"]
		for j in foes.size():
			if Data.monsters.has(foes[j]):
				var m = CombatantFactory.from_monster(eng.new_id("m"), foes[j])
				m.pos = Vector2i(18 + (j % 2) * 2, 1 + j * 2)
				m.team = "enemy"
				m.ai = true
				st.combatants[m.id] = m
		eng.start_combat()
		fights += 1
		var steps := 0
		while eng.s.in_combat and steps < 1500:
			steps += 1
			var cur: Dictionary = eng.current()
			if cur.is_empty():
				break
			ai.run_turn(cur)
			if eng.s.in_combat and eng.current().get("id", "") == cur.id:
				eng.end_turn()
			if eng.side_defeated() != "":
				eng.end_combat()
		if not eng.s.in_combat:
			finished += 1
	check(finished == fights, "AI fights of every warlock patron finish (%d / %d)" % [finished, fights])
