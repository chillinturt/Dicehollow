extends Node
## Bard and barbarian features automated in the 2026-12 bard/barbarian audit. Barbarian: Primal Champion, Aspect of the
## Beast, Warrior of the Gods, Consult the Spirits, Shielding Storm, Raging Storm, Infectious Fury, Call the Hunt, Magic
## Awareness, Bolstering Magic, Unstable Backlash, Controlled Surge. Bard: Magical Secrets, Bonus Proficiencies,
## Additional Magical Secrets, Peerless Skill, Battle Magic, Enthralling Performance, Unbreakable Majesty, Words of
## Terror, Mantle of Whispers, Shadow Lore, Silver Tongue, Unfailing Inspiration, Universal Speech, Infectious
## Inspiration, Mote of Potential, Performance of Creation, Animating Performance, Creative Crescendo; plus AI fights of
## every bard college and barbarian path.
## Run: Godot --headless --path . res://tests/bard_barbarian_test.tscn   (exit code 1 on failure)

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

func bard(sub: String, level: int, extra := {}) -> Dictionary:
	var c = Rules.new_character()
	c.merge({"name": "Bard %s" % sub, "race": "human", "background": "entertainer",
		"base_scores": {"str": 10, "dex": 14, "con": 14, "int": 10, "wis": 10, "cha": 18},
		"classes": [{"id": "bard", "level": level, "subclass": sub}],
		"skills": ["performance", "persuasion", "deception"],
		"spells": {"bard": ["vicious_mockery", "healing_word", "dissonant_whispers"]},
		"equipment": {"armor": "", "shield": false, "weapons": ["rapier"]}}, true)
	c.merge(extra, true)
	return c

func barb(sub: String, level: int, extra := {}) -> Dictionary:
	var c = Rules.new_character()
	c.merge({"name": "Barbarian %s" % sub, "race": "human", "background": "outlander",
		"base_scores": {"str": 18, "dex": 14, "con": 16, "int": 8, "wis": 12, "cha": 10},
		"classes": [{"id": "barbarian", "level": level, "subclass": sub}],
		"skills": ["athletics", "perception"],
		"equipment": {"armor": "", "shield": false, "weapons": ["greataxe"]}}, true)
	c.merge(extra, true)
	return c

func buddy(name := "Buddy") -> Dictionary:
	var c = Rules.new_character()
	c.merge({"name": name, "race": "human", "background": "soldier",
		"base_scores": {"str": 16, "dex": 12, "con": 14, "int": 10, "wis": 10, "cha": 10},
		"classes": [{"id": "fighter", "level": 5, "subclass": "champion"}],
		"equipment": {"armor": "", "shield": false, "weapons": ["longsword"]}}, true)
	return c

func land_hit(a: Dictionary, t: Dictionary, atk: Dictionary) -> void:
	eng._attack_hit(a, t, atk, {"hit": true, "crit": false, "nat": 15, "total": 30, "ac": 10, "adv": 0}, false, {})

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

func plenty(c: Dictionary, res: String, n := 50) -> void:
	c.resources[res].max = n
	c.resources[res].cur = n

func _ready() -> void:
	_rules()
	_storm_herald()
	_beast()
	_wild_magic()
	_other_paths()
	_bardic_dice()
	_lore_valor()
	_glamour_whispers()
	_eloquence()
	_creation()
	_brawl()
	print("BARD BARBARIAN TEST DONE passed=%d failed=%d" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ------------------------------------------------------------------ sheet values

func _rules() -> void:
	var st = Rules.derive(barb("berserker", 20))
	var st19 = Rules.derive(barb("berserker", 19))
	check(int(st.scores.str) == int(st19.scores.str) + 4 and int(st.scores.con) == int(st19.scores.con) + 4, "Primal Champion: STR and CON +4")
	st = Rules.derive(barb("berserker", 20, {"base_scores": {"str": 20, "dex": 14, "con": 16, "int": 8, "wis": 12, "cha": 10}}))
	check(int(st.scores.str) == 24, "Primal Champion: no higher than 24")
	var bear = Rules.derive(barb("totem_bear", 6))
	var wolf = Rules.derive(barb("totem_wolf", 6))
	check(is_equal_approx(float(bear.carry_mult), 2.0 * float(wolf.carry_mult)), "Aspect of the Beast (bear): carrying capacity doubles")
	check(int(bear.capacity) == 2 * int(wolf.capacity), "Aspect of the Beast (bear): capacity shown doubled")
	st = Rules.derive(bard("lore", 3))
	check("arcana" in st.skill_prof and "history" in st.skill_prof and "insight" in st.skill_prof, "Bonus Proficiencies: three skills by default")
	st = Rules.derive(bard("lore", 3, {"choices": {"lore_bonus_1": "stealth"}}))
	check("stealth" in st.skill_prof and not "arcana" in st.skill_prof, "Bonus Proficiencies: the picked skill")
	var qs: Array = Progression.feature_choices(st.features.keys(), bard("lore", 3))
	check(qs.filter(func(q): return str(q.key).begins_with("lore_bonus_")).size() == 3, "Bonus Proficiencies: three choices on the sheet")
	# Magical Secrets.
	var plain: Dictionary = bard("glamour", 10)
	var secret: Dictionary = bard("glamour", 10, {"choices": {"bard_secret_1": "fireball", "bard_secret_2": "chain_lightning"}})
	var e0: Dictionary = Rules.derive(plain).casting.filter(func(e): return e["class"] == "bard")[0]
	var e1: Dictionary = Rules.derive(secret).casting.filter(func(e): return e["class"] == "bard")[0]
	check("fireball" in e1.spells, "Magical Secrets: a wizard spell becomes a bard spell")
	check(not "chain_lightning" in e1.spells, "Magical Secrets: not a spell above the level the bard can cast")
	check(int(e1.counts.spells) == int(e0.counts.spells) - 1, "Magical Secrets: the pick takes a place among spells known")
	qs = Progression.feature_choices(Rules.derive(plain).features.keys(), plain)
	check(qs.filter(func(q): return str(q.key).begins_with("bard_secret_")).size() == 2, "Magical Secrets: two picks at 10th")
	var q1: Dictionary = qs.filter(func(q): return q.key == "bard_secret_1")[0]
	check(q1.items.any(func(it): return it[0] == "fireball") and not q1.items.any(func(it): return it[0] == "vicious_mockery"), "Magical Secrets: other classes' spells listed, not the bard's own")
	check(Progression.feature_choices(Rules.derive(bard("glamour", 18)).features.keys(), bard("glamour", 18)).filter(func(q): return str(q.key).begins_with("bard_secret_")).size() == 6, "Magical Secrets: six picks at 18th")
	for lv in [9, 13, 17]:
		var g: Dictionary = Progression.gains(bard("glamour", lv), "bard")
		check("magical_secrets" in g.features, "Magical Secrets: the level-up wizard asks at %d" % (lv + 1))
	var lore6: Dictionary = bard("lore", 6, {"choices": {"lore_secret_1": "counterspell"}})
	var e2: Dictionary = Rules.derive(lore6).casting.filter(func(e): return e["class"] == "bard")[0]
	var e3: Dictionary = Rules.derive(bard("lore", 6)).casting.filter(func(e): return e["class"] == "bard")[0]
	check("counterspell" in e2.spells and int(e2.counts.spells) == int(e3.counts.spells), "Additional Magical Secrets: extra to spells known")
	# Consult the Spirits.
	st = Rules.derive(barb("ancestral_guardian", 10))
	check(st.casting.any(func(e): return e["class"] == "consult" and "augury" in e.spells and "clairvoyance" in e.spells), "Consult the Spirits: Augury and Clairvoyance")
	check(st.resources.has("consult_the_spirits") and str(st.resources.consult_the_spirits.reset) == "short", "Consult the Spirits: once per short rest")
	# Uses.
	st = Rules.derive(barb("beast", 14))
	check(int(st.resources.infectious_fury.max) == int(st.prof) and int(st.resources.call_the_hunt.max) == int(st.prof), "Infectious Fury / Call the Hunt: proficiency bonus uses")
	st = Rules.derive(barb("wild_magic", 6))
	check(st.resources.has("magic_awareness") and st.resources.has("bolstering_magic"), "Magic Awareness / Bolstering Magic uses")
	st = Rules.derive(bard("eloquence", 14))
	check(int(st.resources.infectious_inspiration.max) == int(st.mods.cha) and st.resources.has("universal_speech"), "Infectious Inspiration: CHA uses")
	st = Rules.derive(bard("whispers", 14))
	check(st.resources.has("words_of_terror") and st.resources.has("mantle_of_whispers") and str(st.resources.shadow_lore.reset) == "long", "College of Whispers uses")
	var flagged := 0
	for fid in ["primal_champion", "aspect_of_the_beast", "warrior_of_the_gods", "consult_the_spirits", "shielding_storm", "raging_storm", "infectious_fury",
			"call_the_hunt", "magic_awareness", "bolstering_magic", "unstable_backlash", "controlled_surge", "magical_secrets", "bonus_proficiencies",
			"additional_magical_secrets", "peerless_skill", "battle_magic", "enthralling_performance", "unbreakable_majesty", "words_of_terror",
			"mantle_of_whispers", "shadow_lore", "silver_tongue", "unfailing_inspiration", "universal_speech", "infectious_inspiration",
			"mote_of_potential", "performance_of_creation", "animating_performance", "creative_crescendo"]:
		if Data.feature(fid).get("auto", false):
			flagged += 1
	check(flagged == 30, "All 30 features flagged automated (%d)" % flagged)

# ------------------------------------------------------------------ Storm Herald

func _storm_herald() -> void:
	# Shielding Storm: an ally next to a raging desert herald resists fire.
	var b = board([[barb("storm_herald", 10), Vector2i(3, 3)], [buddy(), Vector2i(4, 3)]], [["orc", "enemy", Vector2i(20, 10)]])
	var sh: Dictionary = b[0]
	var al: Dictionary = b[1]
	beef(al)
	var hp0: int = int(al.hp)
	eng.apply_damage(al, [{"amount": 10, "type": "fire"}], {}, {})
	check(hp0 - int(al.hp) == 10, "Shielding Storm: nothing while not raging")
	give_turn(sh)
	eng.execute(sh.id, "rage", {})
	hp0 = int(al.hp)
	eng.apply_damage(al, [{"amount": 10, "type": "fire"}], {}, {})
	check(hp0 - int(al.hp) == 5, "Shielding Storm: an ally in the aura resists fire")
	al.pos = Vector2i(10, 10)
	hp0 = int(al.hp)
	eng.apply_damage(al, [{"amount": 10, "type": "fire"}], {}, {})
	check(hp0 - int(al.hp) == 10, "Shielding Storm: not outside the aura")
	# Raging Storm, desert: a creature that hits the herald takes half its barbarian level in fire.
	b = board([[barb("storm_herald", 14), Vector2i(3, 3)]], [["orc", "enemy", Vector2i(4, 3)]])
	sh = b[0]
	var orc: Dictionary = b[1]
	beef(sh)
	beef(orc)
	fail_saves(orc)
	give_turn(sh)
	eng.execute(sh.id, "rage", {})
	var ohp: int = int(orc.hp)
	sh.turn.reaction = true
	clear_log()
	eng.apply_damage(sh, [{"amount": 5, "type": "slashing"}], orc, {"attack": true, "melee": true})
	check(ohp - int(orc.hp) == 7 and log_text().contains("Raging Storm"), "Raging Storm (desert): 7 fire to the attacker")
	# Sea: a hit knocks the creature prone.
	b = board([[barb("storm_herald", 14, {"choices": {"storm_aura": "sea"}}), Vector2i(3, 3)]], [["orc", "enemy", Vector2i(4, 3)]])
	sh = b[0]
	orc = b[1]
	beef(orc)
	fail_saves(orc)
	give_turn(sh)
	eng.execute(sh.id, "rage", {})
	sh.turn.reaction = true
	land_hit(sh, orc, eng.attacks_of(sh)[0])
	check(eng.has_cond(orc, "prone"), "Raging Storm (sea): the creature hit falls prone")
	# Tundra: the aura freezes one creature in place.
	b = board([[barb("storm_herald", 14, {"choices": {"storm_aura": "tundra"}}), Vector2i(3, 3)]], [["orc", "enemy", Vector2i(4, 3)]])
	sh = b[0]
	orc = b[1]
	fail_saves(orc)
	give_turn(sh)
	eng.execute(sh.id, "rage", {})
	check(eng.eff_speed(orc) == 0, "Raging Storm (tundra): speed 0 when the aura works")

# ------------------------------------------------------------------ Path of the Beast

func _beast_atk(c: Dictionary) -> Dictionary:
	for a in eng.attacks_of(c):
		if a.has("beast"):
			return a
	return {}

func _beast() -> void:
	var b = board([[barb("beast", 14), Vector2i(3, 3)], [buddy(), Vector2i(4, 4)], [buddy("Far"), Vector2i(25, 14)]],
		[["orc", "enemy", Vector2i(4, 3)], ["orc", "enemy", Vector2i(5, 3)]])
	var bs: Dictionary = b[0]
	var al: Dictionary = b[1]
	var far: Dictionary = b[2]
	var o1: Dictionary = b[3]
	var o2: Dictionary = b[4]
	beef(o1)
	beef(o2)
	fail_saves(o1)
	give_turn(bs)
	eng.execute(bs.id, "rage", {"opts": {"beast": "bite"}})
	check(eng.has_tag(al, "call_the_hunt") and not eng.has_tag(far, "call_the_hunt"), "Call the Hunt: an ally within 30 ft joins, not one far off")
	check(int(bs.temp_hp) >= 5, "Call the Hunt: 5 temporary HP per ally")
	check(int(bs.resources.call_the_hunt.cur) == int(bs.resources.call_the_hunt.max) - 1, "Call the Hunt: a use spent")
	var ba: Dictionary = _beast_atk(bs)
	check(not ba.is_empty(), "Form of the Beast: natural weapon attack")
	clear_log()
	var left: int = eng.res_left(bs, "infectious_fury")
	land_hit(bs, o1, ba)
	check(eng.res_left(bs, "infectious_fury") == left - 1 and log_text().contains("Infectious Fury"), "Infectious Fury: used on a natural-weapon hit")
	check(log_text().contains("turns on") or log_text().contains("psychic"), "Infectious Fury: attacks its ally or takes psychic damage")
	# The ally adds 1d6 once on its turn.
	give_turn(al)
	clear_log()
	land_hit(al, o2, eng.attacks_of(al)[0])
	check(log_text().contains("Call the Hunt"), "Call the Hunt: +1d6 on the ally's hit")
	clear_log()
	land_hit(al, o2, eng.attacks_of(al)[0])
	check(not log_text().contains("Call the Hunt"), "Call the Hunt: once a turn")

# ------------------------------------------------------------------ Wild Magic

func _wild_magic() -> void:
	# Magic Awareness: an invisible creature under a spell can't hide.
	var b = board([[barb("wild_magic", 3), Vector2i(3, 3)]], [["orc", "enemy", Vector2i(8, 3)]])
	var wm: Dictionary = b[0]
	var orc: Dictionary = b[1]
	orc.hidden = true
	eng.add_effect(orc, {"name": "Invisibility", "cond": "invisible", "spell": "invisibility", "src": orc.id, "rounds": 10, "tick_cid": orc.id})
	check(not eng.enemies_of(wm).any(func(o): return o.id == orc.id), "Magic Awareness: the invisible orc is hidden at first")
	give_turn(wm)
	clear_log()
	check(eng.execute(wm.id, "magic_awareness", {}), "Magic Awareness: used")
	check(eng.enemies_of(wm).any(func(o): return o.id == orc.id), "Magic Awareness: the barbarian knows where it is")
	check(log_text().contains("illusion"), "Magic Awareness: names the school")
	# Bolstering Magic.
	var wiz := Rules.new_character()
	wiz.merge({"name": "Wiz", "race": "human", "classes": [{"id": "wizard", "level": 5, "subclass": "evocation"}],
		"base_scores": {"str": 8, "dex": 14, "con": 14, "int": 18, "wis": 10, "cha": 10}, "equipment": {"armor": "", "shield": false, "weapons": ["dagger"]}}, true)
	b = board([[barb("wild_magic", 6), Vector2i(3, 3)], [wiz, Vector2i(4, 3)]], [["orc", "enemy", Vector2i(20, 3)]])
	wm = b[0]
	var wz: Dictionary = b[1]
	give_turn(wm)
	eng.execute(wm.id, "bolstering_magic", {"targets": [wm.id], "opts": {"mode": "bolster"}})
	check(eng.mod_list(wm, "attack_dice").has("1d3") and eng.mod_list(wm, "check_dice").has("1d3"), "Bolstering Magic: +1d3 to attacks and checks")
	wz.slots_used[0] = 1
	give_turn(wm)
	check(eng.execute(wm.id, "bolstering_magic", {"targets": [wz.id], "opts": {"mode": "slot"}}), "Bolstering Magic: slot mode used")
	check(int(wz.slots_used[0]) == 0, "Bolstering Magic: a 1st-level slot comes back")
	wz.slots_used[0] = 1
	give_turn(wm)
	check(not eng.execute(wm.id, "bolstering_magic", {"targets": [wz.id], "opts": {"mode": "slot"}}), "Bolstering Magic: one slot per creature per long rest")
	# Unstable Backlash: damage while raging rolls a new surge with the reaction.
	b = board([[barb("wild_magic", 10), Vector2i(3, 3)]], [["orc", "enemy", Vector2i(4, 3)]])
	wm = b[0]
	orc = b[1]
	beef(wm)
	give_turn(wm)
	eng.execute(wm.id, "rage", {})
	for e in wm.effects:
		if e.get("tag", "") == "wild_surge":
			e.roll = 2
	wm.turn.reaction = true
	clear_log()
	eng.apply_damage(wm, [{"amount": 4, "type": "slashing"}], orc, {"attack": true, "melee": true})
	check(log_text().contains("Unstable Backlash"), "Unstable Backlash: a new surge when hurt")
	check(not eng.can_react(wm), "Unstable Backlash: uses the reaction")
	check(wm.effects.filter(func(e): return e.get("tag", "") == "wild_surge").size() == 1, "Unstable Backlash: the new surge replaces the old")
	# Controlled Surge: two rolls, the better one kept, so Force Weapon (4) turns up far more often than 1 in 8.
	b = board([[barb("wild_magic", 14), Vector2i(3, 3)]], [["orc", "enemy", Vector2i(25, 14)]])
	wm = b[0]
	var fours := 0
	for i in 80:
		eng._wild_surge(wm)
		for e in wm.effects:
			if e.get("tag", "") == "wild_surge" and int(e.roll) == 4:
				fours += 1
	check(fours >= 15, "Controlled Surge: picks the better of two rolls (%d/80 Force Weapon)" % fours)
	check(log_text().contains("Controlled Surge"), "Controlled Surge: logged")

# ------------------------------------------------------------------ Totem, Zealot, Ancestral Guardian

func _other_paths() -> void:
	var b = board([[barb("totem_bear", 6), Vector2i(3, 3)]], [["orc", "enemy", Vector2i(20, 3)]], false)
	var tb: Dictionary = b[0]
	var r: Dictionary = eng.ability_check(tb, {"ability": "str", "dc": 10, "dice": false})
	check(int(r.adv) == 1, "Aspect of the Beast (bear): advantage on plain Strength checks")
	r = eng.ability_check(tb, {"skill": "perception", "dc": 10, "dice": false})
	check(int(r.adv) == 0, "Aspect of the Beast (bear): not on other checks")
	# Consult the Spirits: Augury without a slot, out of a fight.
	b = board([[barb("ancestral_guardian", 10), Vector2i(3, 3)]], [["orc", "enemy", Vector2i(20, 3)]], false)
	var ag: Dictionary = b[0]
	var aug: Dictionary = action(ag, "sp:augury")
	check(not aug.is_empty() and aug.enabled, "Consult the Spirits: Augury can be cast (%s)" % str(aug.get("reason", "missing")))
	check(str(aug.get("desc", "")).contains("Consult the Spirits"), "Consult the Spirits: shown as free")
	eng.execute(ag.id, "sp:augury", {"slot": int(aug.slots[0]) if not aug.is_empty() else 0})
	check(eng.res_left(ag, "consult_the_spirits") == 0, "Consult the Spirits: the use is spent")
	aug = action(ag, "sp:augury")
	check(aug.is_empty() or not aug.enabled, "Consult the Spirits: once per short rest")
	# Warrior of the Gods: Revivify on the zealot needs no diamond.
	var cl := Rules.new_character()
	cl.merge({"name": "Cleric", "race": "human", "classes": [{"id": "cleric", "level": 5, "subclass": "life"}],
		"base_scores": {"str": 10, "dex": 10, "con": 14, "int": 10, "wis": 18, "cha": 10}, "spells": {"cleric": ["revivify"]},
		"equipment": {"armor": "", "shield": false, "weapons": ["mace"]}}, true)
	b = board([[cl, Vector2i(3, 3)], [barb("zealot", 5), Vector2i(4, 3)]], [["orc", "enemy", Vector2i(20, 3)]], false)
	var cc: Dictionary = b[0]
	cc.coins = {"cp": 0, "sp": 0, "ep": 0, "gp": 0, "pp": 0}
	var rv: Dictionary = action(cc, "sp:revivify")
	check(not rv.is_empty() and not str(rv.get("reason", "")).contains("gp of materials"), "Warrior of the Gods: Revivify open with a zealot about")
	b = board([[cl, Vector2i(3, 3)], [buddy(), Vector2i(4, 3)]], [["orc", "enemy", Vector2i(20, 3)]], false)
	b[0].coins = {"cp": 0, "sp": 0, "ep": 0, "gp": 0, "pp": 0}
	rv = action(b[0], "sp:revivify")
	check(str(rv.get("reason", "")).contains("gp of materials"), "Warrior of the Gods: others still need the diamond")

# ------------------------------------------------------------------ Bardic Inspiration riders

func _bi_effect(c: Dictionary) -> Dictionary:
	for e in c.effects:
		if e.get("tag", "") == "bardic_inspiration":
			return e
	return {}

func _bardic_dice() -> void:
	# Unfailing Inspiration: a failed roll keeps the die.
	var b = board([[bard("eloquence", 6), Vector2i(3, 3)], [buddy(), Vector2i(4, 3)]], [["orc", "enemy", Vector2i(20, 3)]])
	var bd: Dictionary = b[0]
	var al: Dictionary = b[1]
	eng.give_bardic(bd, al)
	eng.bardic_spent(al, _bi_effect(al), "save", 2, false)
	check(not _bi_effect(al).is_empty(), "Unfailing Inspiration: a failed save keeps the die")
	eng.bardic_spent(al, _bi_effect(al), "save", 6, true)
	check(_bi_effect(al).is_empty(), "Unfailing Inspiration: a success spends it")
	b = board([[bard("lore", 6), Vector2i(3, 3)], [buddy(), Vector2i(4, 3)]], [["orc", "enemy", Vector2i(20, 3)]])
	eng.give_bardic(b[0], b[1])
	eng.bardic_spent(b[1], _bi_effect(b[1]), "save", 2, false)
	check(_bi_effect(b[1]).is_empty(), "Without Unfailing Inspiration a failed roll spends the die")
	# Infectious Inspiration: a success passes a die to another ally, for the bard's reaction.
	b = board([[bard("eloquence", 14), Vector2i(3, 3)], [buddy(), Vector2i(4, 3)], [buddy("Third"), Vector2i(5, 3)]], [["orc", "enemy", Vector2i(20, 3)]])
	bd = b[0]
	al = b[1]
	var th: Dictionary = b[2]
	bd.turn.reaction = true
	eng.give_bardic(bd, al)
	var left: int = eng.res_left(bd, "infectious_inspiration")
	eng.bardic_spent(al, _bi_effect(al), "attack", 5, true)
	check(not _bi_effect(th).is_empty(), "Infectious Inspiration: another ally gets a die")
	check(eng.res_left(bd, "infectious_inspiration") == left - 1 and not eng.can_react(bd), "Infectious Inspiration: a use and the reaction")
	# Mote of Potential.
	b = board([[bard("creation", 3), Vector2i(3, 3)], [buddy(), Vector2i(5, 3)]], [["orc", "enemy", Vector2i(6, 3)], ["orc", "enemy", Vector2i(7, 3)], ["orc", "enemy", Vector2i(15, 3)]])
	bd = b[0]
	al = b[1]
	var o1: Dictionary = b[2]
	var o2: Dictionary = b[3]
	var o3: Dictionary = b[4]
	for o in [o1, o2, o3]:
		beef(o)
		fail_saves(o)
	beef(al)
	var ahp: int = int(al.hp)
	eng.give_bardic(bd, al)
	eng.bardic_spent(al, _bi_effect(al), "attack", 5, true, o1)
	check(int(o1.hp) == 295 and int(o2.hp) == 295, "Mote of Potential (attack): the target and a creature beside it take thunder")
	check(int(o3.hp) == 300 and int(al.hp) == ahp, "Mote of Potential (attack): not the roller or creatures far off")
	eng.give_bardic(bd, al)
	al.temp_hp = 0
	eng.bardic_spent(al, _bi_effect(al), "save", 3, true)
	check(int(al.temp_hp) == 3 + int(bd.mods.cha), "Mote of Potential (save): temporary HP = die + CHA")
	var with_mote := 0
	var without := 0
	b = board([[bard("lore", 3), Vector2i(3, 3)], [bard("creation", 3), Vector2i(5, 3)]], [], false)
	for i in 400:
		without += eng.bardic_roll({"die": "1d6", "src": b[0].id}, "check")
		with_mote += eng.bardic_roll({"die": "1d6", "src": b[1].id}, "check")
	check(with_mote > without + 150, "Mote of Potential (check): rolled twice, higher kept (%d vs %d)" % [with_mote, without])

# ------------------------------------------------------------------ Lore, Valor

func _lore_valor() -> void:
	# Peerless Skill: the bard adds its own die to a check.
	var b = board([[bard("lore", 14), Vector2i(3, 3)]], [["orc", "enemy", Vector2i(20, 3)]], false)
	var lb: Dictionary = b[0]
	plenty(lb, "bardic_inspiration")
	var used := 0
	for i in 40:
		var r: Dictionary = eng.ability_check(lb, {"skill": "history", "dc": 18, "dice": false})
		if ", ".join(r.notes).contains("Peerless Skill"):
			used += 1
	check(used > 0, "Peerless Skill: adds a Bardic Inspiration die to a check")
	check(eng.res_left(lb, "bardic_inspiration") == 50 - used, "Peerless Skill: one use each time")
	# Battle Magic: a bard spell with the action opens a bonus weapon attack.
	b = board([[bard("valor", 14), Vector2i(3, 3)]], [["orc", "enemy", Vector2i(4, 3)]])
	var vb: Dictionary = b[0]
	var orc: Dictionary = b[1]
	beef(orc)
	give_turn(vb)
	check(action(vb, "battle_magic").is_empty(), "Battle Magic: nothing before a spell")
	eng.execute(vb.id, "sp:vicious_mockery", {"targets": [orc.id]})
	var bm: Dictionary = action(vb, "battle_magic")
	check(not bm.is_empty() and bm.enabled and bm.cost == "bonus", "Battle Magic: a bonus weapon attack after casting")
	check(eng.execute(vb.id, "battle_magic", {"targets": [orc.id]}), "Battle Magic: the attack is made")
	# Magical Secrets in play.
	b = board([[bard("glamour", 10, {"choices": {"bard_secret_1": "fireball"}}), Vector2i(3, 3)]], [["orc", "enemy", Vector2i(12, 3)]])
	check(not action(b[0], "sp:fireball").is_empty(), "Magical Secrets: Fireball on the action list")

# ------------------------------------------------------------------ Glamour, Whispers

func _glamour_whispers() -> void:
	# Unbreakable Majesty.
	var b = board([[bard("glamour", 14), Vector2i(3, 3)]], [["orc", "enemy", Vector2i(4, 3)], ["orc", "enemy", Vector2i(3, 4)]])
	var gb: Dictionary = b[0]
	var o1: Dictionary = b[1]
	var o2: Dictionary = b[2]
	fail_saves(o1)
	pass_saves(o2)
	give_turn(gb)
	check(eng.execute(gb.id, "unbreakable_majesty", {}), "Unbreakable Majesty: used")
	check(eng.has_tag(gb, "unbreakable_majesty"), "Unbreakable Majesty: lasts")
	var atk: Dictionary = eng.attacks_of(o1)[0]
	var r: Dictionary = eng.roll_attack(o1, gb, atk)
	check(r.get("sanctuary", false), "Unbreakable Majesty: a failed save turns the attack away")
	r = eng.roll_attack(o1, gb, atk)
	check(r.get("sanctuary", false), "Unbreakable Majesty: no second try this turn")
	r = eng.roll_attack(o2, gb, atk)
	check(not r.get("sanctuary", false) and o2.effects.any(func(e): return e.get("tag", "") == "majesty_dis"), "Unbreakable Majesty: a save lets it attack, at a cost")
	# Spells aren't turned away (only attacks are).
	check(not eng.sanctuary_blocks(o1, gb), "Unbreakable Majesty: a spell aimed at the bard isn't turned away")
	# Enthralling Performance (out of a fight).
	b = board([[bard("glamour", 3), Vector2i(3, 3)], [buddy(), Vector2i(4, 3)]], [["bandit", "enemy", Vector2i(8, 3)], ["bandit", "enemy", Vector2i(9, 3)], ["dire_wolf", "enemy", Vector2i(8, 5)]], false)
	gb = b[0]
	for o in [b[2], b[3], b[4]]:
		fail_saves(o)
	var ep: Dictionary = action(gb, "enthralling_performance")
	check(not ep.is_empty() and ep.enabled, "Enthralling Performance: open out of a fight")
	check(eng.execute(gb.id, "enthralling_performance", {}), "Enthralling Performance: performed")
	check(eng.has_cond(b[2], "charmed") and eng.has_cond(b[3], "charmed"), "Enthralling Performance: humanoids who watched are charmed")
	check(not eng.has_cond(b[4], "charmed"), "Enthralling Performance: not a beast")
	check(eng.charm_blocks(b[2], b[1]), "Enthralling Performance: friendly to the bard's side")
	b = board([[bard("glamour", 3), Vector2i(3, 3)]], [["bandit", "enemy", Vector2i(8, 3)]])
	check(not action(b[0], "enthralling_performance").get("enabled", true), "Enthralling Performance: not in a fight")
	# Words of Terror.
	b = board([[bard("whispers", 3), Vector2i(3, 3)]], [["bandit", "enemy", Vector2i(5, 3)]], false)
	fail_saves(b[1])
	check(eng.execute(b[0].id, "words_of_terror", {"targets": [b[1].id]}), "Words of Terror: spoken")
	check(eng.has_cond(b[1], "frightened"), "Words of Terror: frightened for an hour")
	# Mantle of Whispers.
	b = board([[bard("whispers", 6), Vector2i(3, 3)]], [["bandit", "enemy", Vector2i(5, 3)], ["orc", "enemy", Vector2i(20, 10)]])
	var wb: Dictionary = b[0]
	wb.turn.reaction = true
	eng.apply_damage(b[1], [{"amount": 500, "type": "slashing"}], b[2], {})
	check(wb.get("shadow", null) is Dictionary and str(wb.shadow.name) == str(b[1].name), "Mantle of Whispers: the shadow is caught")
	var ws: Dictionary = action(wb, "wear_shadow")
	check(not ws.is_empty(), "Mantle of Whispers: Wear Shadow offered")
	var dec0: int = eng.skill_bonus(wb, "deception")
	give_turn(wb)
	eng.execute(wb.id, "wear_shadow", {})
	check(eng.has_tag(wb, "mantle_shadow") and eng.skill_bonus(wb, "deception") == dec0 + 5, "Mantle of Whispers: disguised, +5 Deception")
	check(not wb.has("shadow"), "Mantle of Whispers: the shadow is used up")
	# Shadow Lore.
	b = board([[bard("whispers", 14), Vector2i(3, 3)], [buddy(), Vector2i(4, 3)]], [["orc", "enemy", Vector2i(5, 3)]])
	fail_saves(b[2])
	give_turn(b[0])
	check(eng.execute(b[0].id, "shadow_lore", {"targets": [b[2].id]}), "Shadow Lore: used")
	check(eng.has_cond(b[2], "charmed") and eng.charm_blocks(b[2], b[1]), "Shadow Lore: charmed, and won't harm the bard's side")

# ------------------------------------------------------------------ Eloquence

func _eloquence() -> void:
	var b = board([[bard("eloquence", 3), Vector2i(3, 3)]], [], false)
	var eb: Dictionary = b[0]
	var low := 99
	for i in 60:
		var r: Dictionary = eng.ability_check(eb, {"skill": "persuasion", "dc": 5, "dice": false})
		low = mini(low, int(r.roll))
	check(low >= 10, "Silver Tongue: a d20 of 9 or lower counts as 10")
	low = 99
	for i in 60:
		var r2: Dictionary = eng.ability_check(eb, {"skill": "athletics", "dc": 5, "dice": false})
		low = mini(low, int(r2.roll))
	check(low < 10, "Silver Tongue: only Persuasion and Deception")
	# Universal Speech: once free, then for a spell slot.
	b = board([[bard("eloquence", 6), Vector2i(3, 3)], [buddy(), Vector2i(4, 3)]], [], false)
	eb = b[0]
	check(eng.execute(eb.id, "universal_speech", {}), "Universal Speech: used")
	check(eng.res_left(eb, "universal_speech") == 0 and eng.has_tag(b[1], "universal_speech"), "Universal Speech: the free use, and a listener")
	var used0: int = int(eb.slots_used[0])
	var us: Dictionary = action(eb, "universal_speech")
	check(us.enabled, "Universal Speech: again for a spell slot")
	eng.execute(eb.id, "universal_speech", {})
	check(int(eb.slots_used[0]) == used0 + 1, "Universal Speech: the slot is spent")

# ------------------------------------------------------------------ Creation

func _creation() -> void:
	var b = board([[bard("creation", 3), Vector2i(3, 3)]], [], false)
	var cb: Dictionary = b[0]
	var pc: Dictionary = action(cb, "performance_of_creation")
	check(not pc.is_empty() and pc.enabled, "Performance of Creation: offered")
	check(pc.choices.any(func(it): return it[0] == "backpack") and not pc.choices.any(func(it): return it[0] == "plate"), "Performance of Creation: worth no more than 20 gp per level")
	check(eng.execute(cb.id, "performance_of_creation", {"opts": {"item": "backpack"}}), "Performance of Creation: made")
	var made: Array = cb.inventory.filter(func(e): return e.get("creation", false))
	check(made.size() == 1 and str(made[0].id) == "backpack", "Performance of Creation: the item is in hand")
	check(int(made[0].get("until", 0)) == int(eng.s.clock) + 600 * int(cb.prof), "Performance of Creation: lasts PB hours")
	check(not eng.execute(cb.id, "performance_of_creation", {"opts": {"item": "plate"}}), "Performance of Creation: too costly refused")
	eng.s.clock = int(eng.s.clock) + 600 * int(cb.prof) + 1
	eng._tick_conjured()
	check(cb.inventory.filter(func(e): return e.get("creation", false)).is_empty(), "Performance of Creation: gone when the hours run out")
	# Creative Crescendo: several items, any value; making more unmakes the last batch.
	b = board([[bard("creation", 14), Vector2i(3, 3)]], [], false)
	cb = b[0]
	check(eng.execute(cb.id, "performance_of_creation", {"opts": {"item": "plate"}}), "Creative Crescendo: any value")
	var cr: Dictionary = action(cb, "creative_crescendo")
	check(not cr.is_empty() and int(cb.crescendo_left) == int(cb.mods.cha) - 1, "Creative Crescendo: more items in the same performance")
	eng.execute(cb.id, "creative_crescendo", {"opts": {"item": "backpack"}})
	check(cb.inventory.filter(func(e): return e.get("creation", false)).size() == 2, "Creative Crescendo: two items made")
	eng.execute(cb.id, "performance_of_creation", {"opts": {"item": "rope_hempen" if not Data.item("rope_hempen").is_empty() else "backpack"}})
	check(cb.inventory.filter(func(e): return e.get("creation", false)).size() == 1, "Performance of Creation: a new performance unmakes the old items")
	# Animating Performance.
	b = board([[bard("creation", 6), Vector2i(3, 3)]], [["orc", "enemy", Vector2i(12, 3)]])
	cb = b[0]
	give_turn(cb)
	check(eng.execute(cb.id, "animating_performance", {"cell": Vector2i(5, 3)}), "Animating Performance: used")
	var di: Array = eng.companions_of(cb).filter(func(o): return o.get("dancing", false))
	check(di.size() == 1 and int(di[0].max_hp) == 40 and int(di[0].ac) == 16, "Animating Performance: a Dancing Item, 10 + 5 x level HP")
	check(not di.is_empty() and eng.s.order.find(di[0].id) == eng.s.order.find(cb.id) + 1, "Animating Performance: it acts right after the bard")
	check(eng.res_left(cb, "animating_performance") == 0, "Animating Performance: the free use spent")
	give_turn(cb)
	var ap: Dictionary = action(cb, "animating_performance")
	check(ap.enabled == (eng.lowest_slot(cb, 3) > 0), "Animating Performance: again only for a 3rd-level slot")

# ------------------------------------------------------------------ AI brawls

func _brawl() -> void:
	var finished := 0
	var fights := 0
	for lv in [3, 6, 10, 14, 20]:
		var st = EngineBase.new_state(24, 14)
		eng = CombatEngine.new(st)
		var ai = CombatAI.new(eng)
		var k := 0
		var subs: Array = [["bard", "lore"], ["bard", "valor"], ["bard", "swords"], ["bard", "glamour"], ["bard", "whispers"], ["bard", "eloquence"], ["bard", "creation"],
			["barbarian", "berserker"], ["barbarian", "totem_bear"], ["barbarian", "zealot"], ["barbarian", "ancestral_guardian"], ["barbarian", "storm_herald"],
			["barbarian", "beast"], ["barbarian", "wild_magic"]]
		for row in subs:
			var ch: Dictionary = bard(row[1], lv) if row[0] == "bard" else barb(row[1], lv)
			var c = CombatantFactory.from_character(eng.new_id("p"), ch, 1)
			c.pos = Vector2i(1 + (k % 3) * 2, 1 + (k / 3) * 2)
			c.ai = true
			st.combatants[c.id] = c
			k += 1
		var foes: Array = ["orc", "ogre", "dire_wolf", "orc", "bandit_captain"] if lv < 14 else ["young_red_dragon", "ogre", "mage", "wight", "ogre"]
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
		while eng.s.in_combat and steps < 1200:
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
		else:
			print("  brawl at level %d didn't finish in %d steps" % [lv, steps])
	check(finished == fights, "AI fights of every bard college and barbarian path finish (%d/%d)" % [finished, fights])
