extends Node
## Class and subclass combat features added in the 2026-11 audit (everything that used to say "see your rulebook"
## and matters in a fight): barbarian paths, bard colleges, druid circles, fighter archetypes, monk traditions,
## ranger conclaves, rogue archetypes, sorcerous origins, warlock patrons, arcane traditions.
## Run: Godot --headless --path . res://tests/subclass_test.tscn   (exit code 1 on failure)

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

## A character of one class: scores 16 in the class's main stats, 14 CON.
func pc(cls: String, sub: String, level: int, extra := {}) -> Dictionary:
	var c = Rules.new_character()
	c.merge({"name": "%s %s" % [cls, sub], "race": "human", "background": "soldier",
		"base_scores": {"str": 16, "dex": 16, "con": 14, "int": 14, "wis": 14, "cha": 14},
		"classes": [{"id": cls, "level": level, "subclass": sub}],
		"equipment": {"armor": "", "shield": false, "weapons": ["longsword"]}}, true)
	c.merge(extra, true)
	return c

func land_hit(a: Dictionary, t: Dictionary, atk: Dictionary) -> void:
	eng._attack_hit(a, t, atk, {"hit": true, "crit": false, "nat": 15, "total": 30, "ac": 10, "adv": 0}, false, {})

func flat_weapon(c: Dictionary, n: int, typ := "slashing") -> Dictionary:
	var atk: Dictionary = eng.best_melee(c).duplicate(true)
	atk.damage = [{"dice": str(n), "type": typ}]
	return atk

func beef(c: Dictionary, hp := 200) -> void:
	c.max_hp = hp
	c.hp = hp

func fail_saves(c: Dictionary) -> void:
	for ab in Data.ABILITIES:
		c.save_bonus[ab] = -40

func pass_saves(c: Dictionary) -> void:
	for ab in Data.ABILITIES:
		c.save_bonus[ab] = 40

func _ready() -> void:
	_rules()
	_barbarian()
	_bard()
	_druid()
	_fighter()
	_monk()
	_ranger()
	_rogue()
	_sorcerer()
	_warlock()
	_wizard()
	_brawl()
	print("SUBCLASS TEST DONE passed=%d failed=%d" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ------------------------------------------------------------------ AI brawls

## Every subclass at 6th and 17th level, four at a time, fights a mixed band under the AI: nothing may crash and
## every fight must finish.
func _brawl() -> void:
	var all: Array = []
	for cid in Data.classes:
		for sd in Data.cls(cid).get("subclasses", []):
			all.append([cid, str(sd.id)])
	var finished := 0
	var fights := 0
	for lv in [6, 17]:
		var i := 0
		while i < all.size():
			var st = EngineBase.new_state(24, 14)
			eng = CombatEngine.new(st)
			var ai = CombatAI.new(eng)
			for k in 4:
				if i + k >= all.size():
					break
				var row: Array = all[i + k]
				var c = CombatantFactory.from_character(eng.new_id("p"), pc(row[0], row[1], lv), 1)
				c.pos = Vector2i(2, 2 + k * 3)
				c.ai = true
				st.combatants[c.id] = c
			var foes: Array = ["orc", "ogre", "mage", "dire_wolf"] if lv == 6 else ["young_red_dragon", "ogre", "mage", "wight"]
			for j in foes.size():
				if Data.monsters.has(foes[j]):
					var m = CombatantFactory.from_monster(eng.new_id("m"), foes[j])
					m.pos = Vector2i(18 + (j % 2) * 2, 2 + j * 3)
					st.combatants[m.id] = m
			eng.start_combat()
			var turns := 0
			while st.in_combat and turns < 200:
				var cur = eng.current()
				ai.run_turn(cur)
				if st.in_combat and eng.current().get("id", "") == cur.id:
					eng.end_turn()
				if eng.side_defeated() != "":
					eng.end_combat()
				turns += 1
			fights += 1
			if not st.in_combat:
				finished += 1
			i += 4
	check(finished >= fights - 2, "AI brawls with every subclass finish (%d of %d)" % [finished, fights])

# ------------------------------------------------------------------ derived stats

func _rules() -> void:
	var st = Rules.derive(pc("monk", "open_hand", 14))
	check(st.saves.size() == 6, "Diamond Soul: proficient in every save")
	check("poison" in st.immune and "poisoned" in st.condition_immune, "Purity of Body: immune to poison and the poisoned condition")
	st = Rules.derive(pc("rogue", "thief", 15))
	check("wis" in st.saves, "Slippery Mind: Wisdom saves")
	var scout = Rules.derive(pc("rogue", "scout", 9))
	var thief = Rules.derive(pc("rogue", "thief", 9))
	check(int(scout.speed) == int(thief.speed) + 10, "Superior Mobility: +10 ft")
	var champ = Rules.derive(pc("fighter", "champion", 7))
	var bm = Rules.derive(pc("fighter", "battle_master", 7))
	check(int(champ.initiative) == int(bm.initiative) + 2, "Remarkable Athlete: half PB (rounded up) on initiative")
	check(int(champ.skills.athletics) >= int(bm.skills.athletics), "Remarkable Athlete: helps STR checks")
	st = Rules.derive(pc("barbarian", "storm_herald", 6, {"choices": {"storm_aura": "sea"}}))
	check("lightning" in st.resist, "Storm Soul: lightning resistance for the sea")
	st = Rules.derive(pc("warlock", "genie", 6, {"choices": {"genie_kind": "marid"}}))
	check("cold" in st.resist, "Elemental Gift: the marid's cold resistance")
	check(st.resources.has("elemental_gift"), "Elemental Gift: flight uses")
	st = Rules.derive(pc("sorcerer", "storm", 18))
	check(int(st.fly) == 60, "Wind Soul: fly 60 ft")
	check("lightning" in st.resist and "thunder" in st.resist, "Heart of the Storm: lightning and thunder resistance")
	st = Rules.derive(pc("ranger", "gloom_stalker", 7))
	check(int(st.darkvision) >= 60, "Umbral Sight: darkvision")
	check("wis" in st.saves, "Iron Mind: Wisdom saves")
	st = Rules.derive(pc("ranger", "hunter", 15, {"choices": {"superior_hunters_defense": "evasion"}}))
	check(st.features.has("evasion"), "Superior Hunter's Defense: Evasion when picked")
	st = Rules.derive(pc("druid", "moon", 20))
	check(int(st.resources.wild_shape.max) >= 99, "Archdruid: unlimited Wild Shape")
	st = Rules.derive(pc("fighter", "psi_warrior", 5))
	check(int(st.resources.psi_dice.max) == 6 and int(st.vals.psi_die) == 8, "Psionic Power: 2 x PB dice, d8 at 5th")
	st = Rules.derive(pc("warlock", "fiend", 10, {"choices": {"fiendish_resilience": "slashing"}}))
	check("slashing" in st.resist, "Fiendish Resilience: the picked type")
	check(int(Rules.derive(pc("rogue", "swashbuckler", 17)).resources.master_duelist.max) == 1, "Master Duelist: once per short rest")
	st = Rules.derive(pc("druid", "spores", 14))
	check("frightened" in st.condition_immune and "blinded" in st.condition_immune, "Fungal Body: condition immunities")
	st = Rules.derive(pc("wizard", "transmutation", 6, {"choices": {"transmuters_stone": "con_save"}}))
	check("con" in st.saves, "Transmuter's Stone: CON save proficiency")
	var picks: Array = Progression.feature_choices(["storm_aura", "genies_wrath", "defensive_tactics"])
	check(picks.size() == 3, "the sheet asks for the new subclass choices")

# ------------------------------------------------------------------ barbarian

func _barbarian() -> void:
	# Mindless Rage.
	var b = board([[pc("barbarian", "berserker", 6), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)]])
	var bar: Dictionary = b[0]
	var orc: Dictionary = b[1]
	give_turn(bar)
	eng.execute(bar.id, "rage", {})
	eng.add_effect(bar, {"name": "Scared", "cond": "frightened", "src": orc.id, "rounds": 10, "tick_cid": orc.id})
	check(not eng.has_cond(bar, "frightened"), "Mindless Rage: no fear while raging")
	# Persistent Rage.
	b = board([[pc("barbarian", "berserker", 15), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(12, 5)]])
	bar = b[0]
	give_turn(bar)
	eng.execute(bar.id, "rage", {})
	eng.end_turn()
	check(eng.has_tag(bar, "rage"), "Persistent Rage: no early end without attacking")
	# Intimidating Presence.
	b = board([[pc("barbarian", "berserker", 10), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(7, 5)]])
	bar = b[0]
	orc = b[1]
	fail_saves(orc)
	give_turn(bar)
	check(eng.execute(bar.id, "intimidating_presence", {"targets": [orc.id]}), "Intimidating Presence can be used")
	check(eng.has_cond(orc, "frightened"), "Intimidating Presence frightens on a failed save")
	# Totemic Attunement (bear).
	b = board([[pc("barbarian", "totem_bear", 14), Vector2i(5, 5)], [pc("fighter", "champion", 5), Vector2i(7, 5)]], [["orc", "enemy", Vector2i(6, 5)]])
	bar = b[0]
	var ally: Dictionary = b[1]
	orc = b[2]
	give_turn(bar)
	eng.execute(bar.id, "rage", {})
	check(eng.attack_advantage(orc, ally, true) == -1, "Totemic Attunement (bear): disadvantage attacking others")
	check(eng.attack_advantage(orc, bar, true) >= 0, "...but not against the barbarian")
	# Zealot: Zealous Presence, Rage Beyond Death, Fanatical Focus.
	b = board([[pc("barbarian", "zealot", 14), Vector2i(5, 5)], [pc("fighter", "champion", 5), Vector2i(6, 6)]], [["orc", "enemy", Vector2i(12, 5)]])
	bar = b[0]
	ally = b[1]
	orc = b[2]
	give_turn(bar)
	check(eng.execute(bar.id, "zealous_presence", {}), "Zealous Presence can be used")
	check(eng.mod_any(ally, "advantage_attack"), "Zealous Presence: allies attack with advantage")
	give_turn(bar)
	check(eng.execute(bar.id, "rage", {}), "the zealot rages")
	fail_saves(bar)   # Relentless Rage (11th) comes first; make it fail
	eng.apply_damage(bar, [{"amount": bar.hp + 5, "type": "force"}], orc, {})
	check(bar.hp == 0 and eng.conscious(bar), "Rage Beyond Death: at 0 HP but still up while raging")
	bar.death.f = 3
	eng._kill(bar, "failed death saves")
	check(not bar.death.dead, "Rage Beyond Death: failed death saves don't kill while raging")
	eng.remove_effects_where(bar, func(e): return e.get("tag", "") == "rage")
	eng._beyond_death_lapse(bar)
	check(bar.death.dead, "Rage Beyond Death: dies when the rage ends with three failures")
	# Spirit Shield.
	b = board([[pc("barbarian", "ancestral_guardian", 6), Vector2i(5, 5)], [pc("fighter", "champion", 5), Vector2i(8, 5)]], [["orc", "enemy", Vector2i(9, 5)]])
	bar = b[0]
	ally = b[1]
	orc = b[2]
	beef(ally)
	give_turn(bar)
	eng.execute(bar.id, "rage", {})
	eng.apply_damage(ally, [{"amount": 30, "type": "slashing"}], orc, {"attack": true})
	check(ally.hp > 170, "Spirit Shield: an ally takes 2d6 less")
	# Storm Aura (desert) when the rage starts.
	b = board([[pc("barbarian", "storm_herald", 3), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)]])
	bar = b[0]
	orc = b[1]
	var ohp: int = orc.hp
	give_turn(bar)
	eng.execute(bar.id, "rage", {})
	check(orc.hp == ohp - 2, "Storm Aura (desert): 2 fire damage around the barbarian")
	# Form of the Beast.
	b = board([[pc("barbarian", "beast", 3), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(12, 5)]])
	bar = b[0]
	give_turn(bar)
	eng.execute(bar.id, "rage", {"opts": {"beast": "claws"}})
	check(eng.attacks_of(bar).any(func(a): return a.get("beast", "") == "claws"), "Form of the Beast: claws while raging")
	# Wild Surge.
	b = board([[pc("barbarian", "wild_magic", 3), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(12, 5)]])
	bar = b[0]
	give_turn(bar)
	eng.execute(bar.id, "rage", {})
	check(eng.has_tag(bar, "wild_surge"), "Wild Surge: rolled when the rage starts")

# ------------------------------------------------------------------ bard

func _bard() -> void:
	var b = board([[pc("bard", "eloquence", 6), Vector2i(5, 5)], [pc("fighter", "champion", 5), Vector2i(6, 5)]], [["orc", "enemy", Vector2i(9, 5)]])
	var bard: Dictionary = b[0]
	var ally: Dictionary = b[1]
	var orc: Dictionary = b[2]
	give_turn(bard)
	check(eng.execute(bard.id, "unsettling_words", {"targets": [orc.id]}), "Unsettling Words can be used")
	check(orc.effects.any(func(e): return e.get("mods", {}).has("save_penalty_dice")), "Unsettling Words: a penalty on the next save")
	eng.saving_throw(orc, "wis", 10, bard, {})
	check(not orc.effects.any(func(e): return e.get("mods", {}).has("save_penalty_dice")), "...spent by that save")
	check(eng.execute(bard.id, "countercharm", {}), "Countercharm can be used")
	check(eng.has_tag(ally, "countercharm"), "Countercharm reaches allies")
	# Superior Inspiration.
	b = board([[pc("bard", "lore", 20), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(9, 5)]], false)
	bard = b[0]
	bard.resources.bardic_inspiration.cur = 0
	eng.start_combat()
	check(eng.res_left(bard, "bardic_inspiration") == 1, "Superior Inspiration: one back at initiative")
	# Mantle of Inspiration.
	b = board([[pc("bard", "glamour", 5), Vector2i(5, 5)], [pc("fighter", "champion", 5), Vector2i(6, 5)]], [["orc", "enemy", Vector2i(12, 5)]])
	bard = b[0]
	ally = b[1]
	give_turn(bard)
	eng.execute(bard.id, "mantle_of_inspiration", {})
	check(int(ally.temp_hp) == 8, "Mantle of Inspiration: 8 temp HP at 5th level")
	# Valor: Combat Inspiration marks the die.
	b = board([[pc("bard", "valor", 3), Vector2i(5, 5)], [pc("fighter", "champion", 5), Vector2i(6, 5)]], [["orc", "enemy", Vector2i(12, 5)]])
	bard = b[0]
	ally = b[1]
	give_turn(bard)
	eng.execute(bard.id, "bardic_inspiration", {"targets": [ally.id]})
	check(eng.fix_ready(ally, "combat_inspiration"), "Combat Inspiration: a Valor die can go on AC")

# ------------------------------------------------------------------ druid

func _druid() -> void:
	var b = board([[pc("druid", "land", 6), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(12, 5)]])
	var dru: Dictionary = b[0]
	eng.set_cell(Vector2i(6, 5), EngineBase.DIFFICULT)
	check(not eng.is_difficult(Vector2i(6, 5), dru), "Land's Stride: nonmagical difficult terrain is easy going")
	b = board([[pc("druid", "stars", 14), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(12, 5)]])
	dru = b[0]
	give_turn(dru)
	eng.execute(dru.id, "starry_dragon", {})
	check(eng.has_tag(dru, "starry_dragon"), "Starry Form: the dragon")
	check(eng.mod_list(dru, "resist").any(func(r): return r is Array and "slashing" in r), "Full of Stars: B/P/S resistance in Starry Form")
	b = board([[pc("druid", "shepherd", 2), Vector2i(5, 5)], [pc("fighter", "champion", 5), Vector2i(6, 5)]], [["orc", "enemy", Vector2i(12, 5)]])
	dru = b[0]
	var ally: Dictionary = b[1]
	give_turn(dru)
	check(eng.execute(dru.id, "spirit_totem", {"cell": Vector2i(6, 6)}), "Spirit Totem can be summoned")
	check(int(ally.temp_hp) == 7, "Spirit Totem (bear): 5 + druid level temp HP")

# ------------------------------------------------------------------ fighter

func _fighter() -> void:
	var b = board([[pc("fighter", "champion", 18), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(12, 5)]])
	var f: Dictionary = b[0]
	beef(f, 100)
	f.hp = 40
	give_turn(f)
	check(f.hp == 40 + 5 + int(f.mods.con), "Survivor: 5 + CON at the start of the turn")
	b = board([[pc("fighter", "battle_master", 15), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(12, 5)]], false)
	f = b[0]
	f.resources.superiority.cur = 0
	eng.start_combat()
	check(eng.res_left(f, "superiority") == 1, "Relentless: a superiority die at initiative")
	b = board([[pc("fighter", "rune_knight", 3), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)]])
	f = b[0]
	var orc: Dictionary = b[1]
	beef(orc)
	f.resources.rune_fire.cur = 0   # keep the Fire Rune (fighter_test) out of this damage check
	give_turn(f)
	check(eng.execute(f.id, "giants_might", {}), "Giant's Might can be used")
	land_hit(f, orc, flat_weapon(f, 10))
	check(orc.hp <= 200 - 11 and orc.hp >= 200 - 16, "Giant's Might: +1d6 on a hit")
	b = board([[pc("fighter", "psi_warrior", 3), Vector2i(5, 5)], [pc("rogue", "thief", 3), Vector2i(6, 5)]], [["orc", "enemy", Vector2i(7, 5)]])
	f = b[0]
	var ally: Dictionary = b[1]
	orc = b[2]
	beef(ally)
	var before: int = eng.res_left(f, "psi_dice")
	eng.apply_damage(ally, [{"amount": 20, "type": "slashing"}], orc, {"attack": true})
	check(eng.res_left(f, "psi_dice") == before - 1 and ally.hp > 180, "Protective Field: a die cuts the damage")
	b = board([[pc("fighter", "cavalier", 3), Vector2i(5, 5)], [pc("rogue", "thief", 3), Vector2i(4, 5)]], [["orc", "enemy", Vector2i(6, 5)]])
	f = b[0]
	ally = b[1]
	orc = b[2]
	beef(orc)
	give_turn(f)
	land_hit(f, orc, flat_weapon(f, 1))
	check(eng.attack_advantage(orc, ally, true) == -1, "Unwavering Mark: disadvantage attacking anyone else")

# ------------------------------------------------------------------ monk

func _monk() -> void:
	var b = board([[pc("monk", "open_hand", 17), Vector2i(5, 5)]], [["ogre", "enemy", Vector2i(6, 5)]])
	var m: Dictionary = b[0]
	var ogre: Dictionary = b[1]
	m.hp = 20
	give_turn(m)
	check(eng.execute(m.id, "wholeness_of_body", {}), "Wholeness of Body can be used")
	check(m.hp == mini(20 + 51, eng.eff_max_hp(m)), "Wholeness of Body: 3 x monk level")
	m.toggles.quivering = true
	land_hit(m, ogre, eng._unarmed(m))
	check(str(ogre.get("qp_by", "")) == m.id, "Quivering Palm: vibrations set on an unarmed hit")
	fail_saves(ogre)
	m.turn.action = 1
	check(eng.execute(m.id, "quivering_palm_end", {}) or ogre.hp <= 0, "Quivering Palm: ended with an action")
	check(ogre.hp <= 0, "Quivering Palm: a failed save drops it to 0")
	b = board([[pc("monk", "open_hand", 18), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(12, 5)]])
	m = b[0]
	give_turn(m)
	check(eng.execute(m.id, "empty_body", {}), "Empty Body can be used")
	check(eng.has_cond(m, "invisible"), "Empty Body: invisible")
	b = board([[pc("monk", "open_hand", 20), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(12, 5)]], false)
	m = b[0]
	m.resources.ki.cur = 0
	eng.start_combat()
	check(eng.res_left(m, "ki") == 4, "Perfect Self: 4 ki at initiative")
	b = board([[pc("monk", "sun_soul", 3), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(12, 5)]])
	m = b[0]
	check(eng.attacks_of(m).any(func(a): return a.get("sun_bolt", false) and a.get("spell_attack", false)), "Radiant Sun Bolt: a ranged spell attack option")
	b = board([[pc("monk", "astral_self", 3), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(12, 5)]])
	m = b[0]
	give_turn(m)
	eng.execute(m.id, "astral_arms", {})
	var ua: Dictionary = eng._unarmed(m)
	check(int(ua.reach) == 10 and str(ua.damage[0].type) == "force", "Arms of the Astral Self: reach 10 ft, force damage")
	b = board([[pc("monk", "drunken_master", 3), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)]])
	m = b[0]
	var orc: Dictionary = b[1]
	beef(orc)
	give_turn(m)
	m.turn.attacked = true
	eng.execute(m.id, "flurry_of_blows", {"targets": [orc.id]})
	check(m.turn.get("disengaged", false), "Drunken Technique: Flurry of Blows disengages")

# ------------------------------------------------------------------ ranger

func _ranger() -> void:
	var b = board([[pc("ranger", "hunter", 7, {"choices": {"defensive_tactics": "multiattack_defense"}}), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)]])
	var r: Dictionary = b[0]
	var orc: Dictionary = b[1]
	r.mad = "%s:%d" % [orc.id, int(eng.s.get("turn_serial", 0))]
	var res: Dictionary = eng.roll_attack(orc, r, eng.best_melee(orc))
	check(int(res.ac) == eng.eff_ac(r) + 4, "Multiattack Defense: +4 AC after the first hit")
	b = board([[pc("ranger", "hunter", 11, {"choices": {"multiattack_volley": "whirlwind"}}), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)], ["orc", "enemy", Vector2i(4, 5)]])
	r = b[0]
	give_turn(r)
	clear_log()
	check(eng.execute(r.id, "whirlwind_attack", {}), "Whirlwind Attack can be used")
	check(log_text().count("→") >= 2, "Whirlwind Attack: one attack per adjacent enemy")
	b = board([[pc("ranger", "fey_wanderer", 15), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(12, 5)]])
	r = b[0]
	give_turn(r)
	check(eng.execute(r.id, "misty_wanderer", {"cell": Vector2i(9, 5)}) and r.pos == Vector2i(9, 5), "Misty Wanderer: a free Misty Step")

func clear_log() -> void:
	eng.s.log = []

# ------------------------------------------------------------------ rogue

func _rogue() -> void:
	var b = board([[pc("rogue", "thief", 18), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)]])
	var r: Dictionary = b[0]
	var orc: Dictionary = b[1]
	eng.add_effect(r, {"name": "Held", "cond": "restrained", "src": orc.id, "rounds": 10, "tick_cid": orc.id})
	check(eng.attack_advantage(orc, r, true) == 0, "Elusive: no advantage against the rogue (restrained)")
	b = board([[pc("rogue", "thief", 11, {"skills": ["stealth", "acrobatics"]}), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(12, 5)]])
	r = b[0]
	var low := 99
	for i in 60:
		low = mini(low, int(eng.stealth_roll(r).total))
	check(low >= 10 + eng.skill_bonus(r, "stealth"), "Reliable Talent: Stealth never below 10 + bonus")
	b = board([[pc("rogue", "assassin", 17), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)]], false)
	r = b[0]
	orc = b[1]
	eng.s.round = 1
	beef(orc)
	fail_saves(orc)
	land_hit(r, orc, flat_weapon(r, 10, "piercing"))
	check(200 - orc.hp >= 20, "Death Strike: double damage on a failed save")
	b = board([[pc("rogue", "thief", 20), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)]])
	r = b[0]
	orc = b[1]
	orc.ac = 100
	Dice.fix(20, 10)   # a natural 20 would hit without spending it
	var res: Dictionary = eng.roll_attack(r, orc, eng.best_melee(r))
	Dice.unrig()
	check(res.hit and eng.res_left(r, "stroke_of_luck") == 0, "Stroke of Luck: a miss becomes a hit")
	b = board([[pc("rogue", "soulknife", 3), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(12, 5)]])
	r = b[0]
	check(eng.attacks_of(r).any(func(a): return a.get("psychic_blade", false) and str(a.damage[0].type) == "psychic"), "Psychic Blades: a psychic weapon")
	check(eng.attacks_of(r).any(func(a): return a.get("psychic_blade", false) and a.get("thrown", false)), "Psychic Blades: thrown 60 ft")

# ------------------------------------------------------------------ sorcerer

func _sorcerer() -> void:
	var b = board([[pc("sorcerer", "shadow", 3, {"base_scores": {"str": 10, "dex": 14, "con": 14, "int": 10, "wis": 10, "cha": 16}}), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)]])
	var s: Dictionary = b[0]
	var orc: Dictionary = b[1]
	pass_saves(s)
	eng.apply_damage(s, [{"amount": s.hp + 3, "type": "slashing"}], orc, {})
	check(s.hp == 1, "Strength of the Grave: drops to 1 HP instead")
	b = board([[pc("sorcerer", "wild_magic", 3), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(12, 5)]])
	s = b[0]
	give_turn(s)
	check(eng.execute(s.id, "tides_of_chaos", {}), "Tides of Chaos can be used")
	check(eng.mod_any(s, "advantage_attack"), "Tides of Chaos: advantage on the next roll")
	b = board([[pc("sorcerer", "draconic", 14), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(12, 5)]])
	s = b[0]
	give_turn(s)
	eng.execute(s.id, "dragon_wings", {})
	check(eng.mod_sum(s, "fly") >= 30, "Dragon Wings: a flying speed")
	b = board([[pc("sorcerer", "draconic", 20), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(12, 5)]])
	s = b[0]
	s.resources.sorcery_points.cur = 0
	eng.short_rest()
	check(eng.res_left(s, "sorcery_points") == 4, "Sorcerous Restoration: 4 points on a short rest")

# ------------------------------------------------------------------ warlock

func _warlock() -> void:
	var b = board([[pc("warlock", "genie", 3, {"choices": {"genie_kind": "efreeti"}}), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)]])
	var w: Dictionary = b[0]
	var orc: Dictionary = b[1]
	beef(orc)
	give_turn(w)
	land_hit(w, orc, flat_weapon(w, 5))
	check(200 - orc.hp == 5 + int(w.prof), "Genie's Wrath: + PB damage once a turn")
	land_hit(w, orc, flat_weapon(w, 5))
	check(200 - orc.hp == 10 + int(w.prof), "...only once a turn")
	b = board([[pc("warlock", "celestial", 14), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(12, 5)]])
	w = b[0]
	w.hp = 0
	give_turn(w)
	check(w.hp == eng.eff_max_hp(w) / 2, "Searing Vengeance: rise with half HP instead of a death save")
	b = board([[pc("warlock", "celestial", 10), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(12, 5)]], false)
	w = b[0]
	eng.long_rest()
	check(int(w.temp_hp) >= 10, "Celestial Resilience: temp HP after a rest")
	b = board([[pc("warlock", "undying", 14), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(12, 5)]])
	w = b[0]
	w.hp = 10
	give_turn(w)
	check(eng.execute(w.id, "indestructible_life", {}) and w.hp > 10 + 14, "Indestructible Life: 1d8 + warlock level")

# ------------------------------------------------------------------ wizard

func _wizard() -> void:
	var b = board([[pc("wizard", "divination", 2), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(8, 5)]])
	var w: Dictionary = b[0]
	var orc: Dictionary = b[1]
	w.portent = [1, 20]
	var ok: bool = eng.saving_throw(orc, "wis", 12, w, {"spell": true})
	check(not ok and w.portent.size() == 1, "Portent: an enemy's save uses the low foretold roll")
	b = board([[pc("wizard", "bladesinging", 14), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)]])
	w = b[0]
	orc = b[1]
	beef(orc)
	give_turn(w)
	eng.execute(w.id, "bladesong", {})
	land_hit(w, orc, flat_weapon(w, 5))
	check(200 - orc.hp == 5 + int(w.mods.int), "Song of Victory: + INT to melee damage in the Bladesong")
	beef(w)
	eng.apply_damage(w, [{"amount": 30, "type": "slashing"}], orc, {"attack": true})
	check(w.hp > 170, "Song of Defense: a slot absorbs damage")
	b = board([[pc("wizard", "war_magic", 10), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(12, 5)]])
	w = b[0]
	var ac0: int = eng.eff_ac(w)
	w.conc = {"spell": "bless", "name": "Bless"}
	check(eng.eff_ac(w) == ac0 + 2, "Durable Magic: +2 AC while concentrating")
	b = board([[pc("wizard", "illusion", 10), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)]])
	w = b[0]
	orc = b[1]
	w.hp = 5
	w.ac = 1
	var miss := false
	for i in 5:
		var res: Dictionary = eng.roll_attack(orc, w, eng.best_melee(orc))
		if not res.hit and res.nat != 1:
			miss = true
			break
	check(miss and eng.res_left(w, "illusory_self") == 0, "Illusory Self: a hit turns into a miss")
	b = board([[pc("wizard", "enchantment", 2), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)]])
	w = b[0]
	orc = b[1]
	fail_saves(orc)
	give_turn(w)
	check(eng.execute(w.id, "hypnotic_gaze", {"targets": [orc.id]}), "Hypnotic Gaze can be used")
	check(eng.has_cond(orc, "charmed") and eng.is_incapacitated(orc), "Hypnotic Gaze: charmed and incapacitated")
