extends Node
## Druid and monk features automated in the 2026-12 druid/monk audit. Druid: Druidic, Beast Spells, Nature's
## Sanctuary, Elemental Wild Shape, Thousand Forms, Fungal Infestation, Spreading Spores, Speech of the Woods, Mighty
## Summoner, Guardian Spirit, Faithful Summons, Enhanced Bond, Cauterizing Flames, Blazing Revival. Monk: Slow Fall,
## Tongue of the Sun and Moon, Tranquility, Shadow Arts, Opportunist, Flurry of Healing and Harm, Hand of Ultimate
## Mercy, kensei weapons, One with the Blade, Sharpen the Blade, Tipsy Sway, Drunkard's Luck, Visage of the Astral
## Self, Awakened Astral Self, Searing Arc Strike; plus AI fights of every druid circle and monastic tradition.
## Run: Godot --headless --path . res://tests/druid_monk_test.tscn   (exit code 1 on failure)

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

func druid(sub: String, level: int, extra := {}) -> Dictionary:
	var c = Rules.new_character()
	c.merge({"name": "Druid %s" % sub, "race": "human", "background": "hermit",
		"base_scores": {"str": 10, "dex": 14, "con": 14, "int": 10, "wis": 18, "cha": 8},
		"classes": [{"id": "druid", "level": level, "subclass": sub}],
		"skills": ["nature", "perception"],
		"spells": {"druid": ["produce_flame", "cure_wounds", "healing_word", "conjure_animals"]},
		"equipment": {"armor": "", "shield": false, "weapons": ["quarterstaff"]}}, true)
	c.merge(extra, true)
	return c

func monk(sub: String, level: int, extra := {}) -> Dictionary:
	var c = Rules.new_character()
	c.merge({"name": "Monk %s" % sub, "race": "human", "background": "hermit",
		"base_scores": {"str": 10, "dex": 18, "con": 14, "int": 10, "wis": 16, "cha": 8},
		"classes": [{"id": "monk", "level": level, "subclass": sub}],
		"skills": ["acrobatics", "stealth"],
		"equipment": {"armor": "", "shield": false, "weapons": ["shortsword"]}}, true)
	c.merge(extra, true)
	return c

func buddy(name := "Buddy") -> Dictionary:
	var c = Rules.new_character()
	c.merge({"name": name, "race": "human", "background": "soldier",
		"base_scores": {"str": 16, "dex": 12, "con": 14, "int": 10, "wis": 10, "cha": 10},
		"classes": [{"id": "fighter", "level": 5, "subclass": "champion"}],
		"equipment": {"armor": "", "shield": false, "weapons": ["longsword"]}}, true)
	return c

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

## Attack with action `aid` until one lands (a natural 1 misses any armor class); the log then holds that attack.
func land(c: Dictionary, aid: String, t: Dictionary) -> void:
	for i in 8:
		clear_log()
		c.turn.action = 1
		c.turn.attacks = 0
		eng.execute(c.id, aid, {"targets": [t.id]})
		eng.settle_pending_hit()
		if log_text().contains("HIT") or log_text().contains("CRIT"):
			return

func tagged(c: Dictionary, tag: String) -> bool:
	return eng.has_tag(c, tag)

func summons_of(c: Dictionary) -> Array:
	return eng.all_combatants().filter(func(o): return str(o.get("summoner", "")) == str(c.id) and not o.dead)

func _ready() -> void:
	_sheet()
	_druid_core()
	_spores()
	_shepherd()
	_wildfire()
	_monk_core()
	_shadow()
	_mercy()
	_kensei()
	_drunken()
	_astral_sun()
	_brawl()
	print("DRUID MONK TEST DONE passed=%d failed=%d" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ------------------------------------------------------------------ sheet rules

func _sheet() -> void:
	for id in ["druidic", "beast_spells", "natures_sanctuary", "elemental_wild_shape", "thousand_forms", "fungal_infestation", "spreading_spores",
			"speech_of_the_woods", "mighty_summoner", "guardian_spirit", "faithful_summons", "enhanced_bond", "cauterizing_flames", "blazing_revival",
			"slow_fall", "tongue_of_sun_and_moon", "tranquility", "shadow_arts", "opportunist", "flurry_of_healing_and_harm", "hand_of_ultimate_mercy",
			"one_with_the_blade", "sharpen_the_blade", "tipsy_sway", "drunkards_luck", "visage_of_the_astral_self", "awakened_astral_self", "searing_arc_strike"]:
		check(bool(Data.feature(id).get("auto", false)), "%s is flagged as automated" % id)
	# Kensei weapons: picked on the sheet, proficient, monk weapons.
	var ks: Dictionary = monk("kensei", 6, {"equipment": {"armor": "", "shield": false, "weapons": ["longsword", "longbow", "greataxe"]}})
	var st = Rules.derive(ks)
	check("longsword" in st.weapon_prof and "longbow" in st.weapon_prof, "Kensei: proficient with the default kensei weapons (longsword, longbow)")
	var ls: Dictionary = st.weapons.filter(func(x): return x.id == "w_longsword")[0]
	var lb: Dictionary = st.weapons.filter(func(x): return x.id == "w_longbow")[0]
	var ga: Dictionary = st.weapons.filter(func(x): return x.id == "w_greataxe")[0]
	check(ls.get("kensei", false) and ls.monk and str(ls.ability) == "dex" and int(ls.to_hit) == 4 + int(st.prof), "Kensei: the longsword is a monk weapon swung with Dexterity")
	check(lb.get("kensei", false) and lb.monk and int(lb.to_hit) == 4 + int(st.prof), "Kensei: the longbow is a kensei weapon")
	check(not ga.get("kensei", false) and not ga.monk, "Kensei: a weapon that wasn't picked is not a kensei weapon")
	ks.choices = {"kensei_melee": "rapier", "kensei_ranged": "shortbow", "kensei_3": "longsword"}
	check(Rules.kensei_weapons(ks) == ["rapier", "shortbow", "longsword"], "Kensei: melee, ranged and the 6th-level pick come from the sheet")
	ks.choices = {"kensei_melee": "greatsword", "kensei_3": "longbow"}
	check(Rules.kensei_weapons(ks) == ["longsword", "longbow"], "Kensei: a heavy weapon or a repeat isn't accepted")
	check(Rules.kensei_weapons(monk("kensei", 2)).is_empty() and Rules.kensei_weapons(monk("open_hand", 6)).is_empty(), "Kensei: no kensei weapons before 3rd level or for other traditions")
	var keys: Array = Progression.feature_choices(st.features.keys(), ks).map(func(x): return str(x.key))
	check("kensei_melee" in keys and "kensei_ranged" in keys and "kensei_3" in keys and not "kensei_4" in keys, "Kensei: the sheet offers the weapon picks for its level")
	# Casting entries for ki spells and Thousand Forms.
	var sh = Rules.derive(monk("shadow", 3))
	var se: Array = sh.casting.filter(func(e): return str(e["class"]) == "shadow_arts")
	check(se.size() == 1 and "darkness" in se[0].spells and "minor_illusion" in se[0].spells and int(se[0].ki) == 2, "Shadow Arts: its spells are on the sheet, 2 ki each")
	var ss = Rules.derive(monk("sun_soul", 8))
	var sa: Array = ss.casting.filter(func(e): return str(e["class"]) == "searing_arc_strike")
	check(sa.size() == 1 and int(sa[0].ki_max_level) == 3, "Searing Arc Strike: up to half the monk level in ki (level 3 at 8th)")
	check(Rules.derive(monk("sun_soul", 5)).casting.is_empty(), "Searing Arc Strike: not before 6th level")
	var mo = Rules.derive(druid("moon", 14))
	check(mo.casting.any(func(e): return str(e["class"]) == "thousand_forms" and "alter_self" in e.at_will), "Thousand Forms: Alter Self at will on the sheet")
	# Uses.
	var sp = Rules.derive(druid("spores", 6))
	check(int(sp.resources.fungal_infestation.max) == 4, "Fungal Infestation: Wisdom modifier uses")
	var wf = Rules.derive(druid("wildfire", 14))
	check(int(wf.resources.cauterizing_flames.max) == int(wf.prof) and int(wf.resources.blazing_revival.max) == 1, "Cauterizing Flames / Blazing Revival uses")
	check(int(Rules.derive(druid("shepherd", 14)).resources.faithful_summons.max) == 1, "Faithful Summons: once per long rest")
	check(not Rules.faithful_beasts().is_empty() and float(Data.monster(Rules.faithful_beast({})).cr) == 2.0, "Faithful Summons: the strongest beast of CR 2 or lower by default")
	check(Rules.faithful_beast({"faithful_beast": "wolf"}) == "wolf", "Faithful Summons: the sheet's pick")

# ------------------------------------------------------------------ druid, land, moon

func _druid_core() -> void:
	# Beast Spells.
	var b: Array = board([[druid("land", 18), Vector2i(5, 5)], [druid("land", 17), Vector2i(5, 8)]], [["orc", "enemy", Vector2i(20, 5)]])
	for d in [b[0], b[1]]:
		give_turn(d)
		check(eng.execute(d.id, "wild_shape", {"opts": {"form": "wolf"}}), "the druid takes beast form")
	b[0].hp = 10
	give_turn(b[0])
	check(not action(b[0], "sp:cure_wounds").is_empty() and action(b[0], "sp:cure_wounds").enabled, "Beast Spells: an 18th-level druid casts in Wild Shape")
	check(action(b[1], "sp:cure_wounds").is_empty(), "Beast Spells: a 17th-level druid can't")
	check(eng.execute(b[0].id, "sp:cure_wounds", {"targets": [b[0].id]}) and not b[0].form.is_empty(), "Beast Spells: Cure Wounds cast in wolf form")
	# Nature's Sanctuary.
	b = board([[druid("land", 14), Vector2i(5, 5)], [buddy(), Vector2i(5, 6)]], [["wolf", "enemy", Vector2i(6, 5)], ["orc", "enemy", Vector2i(4, 5)]])
	var d: Dictionary = b[0]
	var wolf: Dictionary = b[2]
	var orc: Dictionary = b[3]
	beef(d)
	fail_saves(wolf)
	clear_log()
	var r: Dictionary = eng.roll_attack(wolf, d, wolf.attacks[0], {"fixed_target": true})
	check(r.get("sanctuary", false) and log_text().contains("Nature's Sanctuary"), "Nature's Sanctuary: a beast that fails the save can't attack the druid")
	r = eng.roll_attack(wolf, d, wolf.attacks[0], {})
	check(str(r.target.id) == str(b[1].id), "Nature's Sanctuary: it turns on another target instead")
	pass_saves(wolf)
	clear_log()
	r = eng.roll_attack(wolf, d, wolf.attacks[0], {"fixed_target": true})
	check(not r.get("sanctuary", false) and wolf.get("ns_immune", {}).has(str(d.id)), "Nature's Sanctuary: a beast that saves attacks, and is immune for 24 hours")
	fail_saves(wolf)
	clear_log()
	r = eng.roll_attack(wolf, d, wolf.attacks[0], {"fixed_target": true})
	check(not r.get("sanctuary", false) and not log_text().contains("Nature's Sanctuary"), "Nature's Sanctuary: no second save while immune")
	fail_saves(orc)
	clear_log()
	r = eng.roll_attack(orc, d, orc.attacks[0], {"fixed_target": true})
	check(not r.get("sanctuary", false) and not log_text().contains("Nature's Sanctuary"), "Nature's Sanctuary: a humanoid isn't affected")
	# Elemental Wild Shape.
	b = board([[druid("moon", 10), Vector2i(5, 5)], [druid("moon", 9), Vector2i(5, 8)]], [["orc", "enemy", Vector2i(20, 5)]])
	d = b[0]
	give_turn(d)
	var ea: Dictionary = action(d, "elemental_wild_shape")
	check(not ea.is_empty() and ea.enabled and ea.choices.size() == 4 and str(ea.cost) == "bonus", "Elemental Wild Shape: offered at 10th with the four elementals")
	check(action(b[1], "elemental_wild_shape").is_empty(), "Elemental Wild Shape: not at 9th")
	check(eng.execute(d.id, "elemental_wild_shape", {"opts": {"form": "fire_elemental"}}), "Elemental Wild Shape: used")
	check(str(d.form.get("monster_id", "")) == "fire_elemental" and eng.res_left(d, "wild_shape") == 0, "Elemental Wild Shape: a fire elemental, for both uses of Wild Shape")
	var imm: Array = []
	for v in eng.mod_list(d, "immune"):
		imm.append_array(v if v is Array else [v])
	check("fire" in imm, "Elemental Wild Shape: the elemental's immunities come with the form")
	var form_hp: int = int(d.form.hp)
	eng.apply_damage(d, [{"amount": 20, "type": "fire"}], b[2], {})
	check(int(d.form.hp) == form_hp, "Elemental Wild Shape: fire does nothing to a fire elemental")
	d.turn.bonus = 1
	eng.execute(d.id, "revert_form", {})
	imm = []
	for v in eng.mod_list(d, "immune"):
		imm.append_array(v if v is Array else [v])
	check(d.form.is_empty() and not "fire" in imm, "Elemental Wild Shape: reverting ends the immunities")
	d.resources.wild_shape.cur = 1
	check(not action(d, "elemental_wild_shape").enabled, "Elemental Wild Shape: needs two uses")
	d.resources.wild_shape.cur = 2
	d.turn.bonus = 1
	check(eng.execute(d.id, "elemental_wild_shape", {"opts": {"form": "air_elemental"}}) and eng.mod_sum(d, "fly") > 0, "Elemental Wild Shape: an air elemental flies")
	# Thousand Forms.
	b = board([[druid("moon", 14), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(20, 5)]])
	d = b[0]
	give_turn(d)
	var af: Dictionary = action(d, "sp:alter_self")
	check(not af.is_empty() and af.enabled and af.slots == [0], "Thousand Forms: Alter Self costs no slot")
	var used: Array = d.slots_used.duplicate()
	check(eng.execute(d.id, "sp:alter_self", {"targets": [d.id]}) and d.slots_used == used, "Thousand Forms: cast at will")

# ------------------------------------------------------------------ spores

func _spores() -> void:
	var b: Array = board([[druid("spores", 6), Vector2i(5, 5)], [buddy(), Vector2i(7, 5)]], [["orc", "enemy", Vector2i(6, 5)], ["orc", "enemy", Vector2i(20, 12)], ["ogre", "enemy", Vector2i(5, 6)]])
	var d: Dictionary = b[0]
	var orc: Dictionary = b[2]
	var far_orc: Dictionary = b[3]
	var ogre: Dictionary = b[4]
	beef(far_orc)
	give_turn(b[1])
	d.turn.reaction = true   # (an orc that won initiative may have drawn the Halo of Spores reaction)
	var uses: int = eng.res_left(d, "fungal_infestation")
	clear_log()
	eng.apply_damage(orc, [{"amount": 999, "type": "slashing"}], b[1], {})
	var zs: Array = eng.all_combatants().filter(func(o): return o.get("fungal", false))
	check(zs.size() == 1 and int(zs[0].hp) == 1 and str(zs[0].team) == str(d.team) and str(zs[0].get("monster_id", "")) == "zombie", "Fungal Infestation: the orc rises as a 1-HP zombie on the druid's side")
	check(eng.res_left(d, "fungal_infestation") == uses - 1 and not d.turn.reaction, "Fungal Infestation: a use and the reaction")
	check(not zs.is_empty() and zs[0].id in eng.s.order and orc.get("raised", false), "Fungal Infestation: the zombie joins the fight")
	check(tagged(d, "summon_timer"), "Fungal Infestation: it lasts an hour")
	# Not a Large creature, not out of reach, not without the reaction.
	d.turn.reaction = true
	eng.apply_damage(ogre, [{"amount": 999, "type": "slashing"}], b[1], {})
	check(eng.all_combatants().filter(func(o): return o.get("fungal", false)).size() == 1, "Fungal Infestation: not a Large creature")
	eng.apply_damage(far_orc, [{"amount": 999, "type": "slashing"}], b[1], {})
	check(eng.all_combatants().filter(func(o): return o.get("fungal", false)).size() == 1 and eng.res_left(d, "fungal_infestation") == uses - 1, "Fungal Infestation: not beyond 10 ft")
	# Spreading Spores.
	b = board([[druid("spores", 10), Vector2i(5, 5)], [buddy(), Vector2i(3, 5)]], [["orc", "enemy", Vector2i(9, 5)], ["orc", "enemy", Vector2i(6, 5)]])
	d = b[0]
	orc = b[2]
	var near: Dictionary = b[3]
	beef(orc)
	beef(near)
	fail_saves(orc)
	fail_saves(near)
	give_turn(d)
	check(action(d, "spreading_spores").is_empty(), "Spreading Spores: only while Symbiotic Entity is active")
	check(eng.execute(d.id, "symbiotic_entity", {}), "Symbiotic Entity")
	check(eng.execute(d.id, "spreading_spores", {"cell": Vector2i(9, 5)}), "Spreading Spores: used as a bonus action")
	var z: Dictionary = eng._spores_zone(d)
	check(not z.is_empty() and Vector2i(9, 5) in z.cells and z.cells.size() == 4, "Spreading Spores: a 10-ft cube of spores")
	clear_log()
	give_turn(orc)
	check(int(orc.hp) < 300 and log_text().contains("Spreading Spores"), "Spreading Spores: a creature starting its turn in the cube takes the spore damage")
	clear_log()
	d.turn.reaction = true
	give_turn(near)
	check(int(near.hp) == 300 and not log_text().contains("Halo of Spores"), "Spreading Spores: no Halo of Spores reaction while the cube lasts")
	give_turn(d)
	check(eng.execute(d.id, "dismiss_spores", {}) and eng._spores_zone(d).is_empty(), "Spreading Spores: dismissed with a bonus action")
	d.turn.reaction = true
	give_turn(near)
	check(int(near.hp) < 300, "Spreading Spores: the Halo of Spores reaction is back afterwards")
	# The cube ends with Symbiotic Entity.
	give_turn(d)
	eng.execute(d.id, "spreading_spores", {"cell": Vector2i(9, 5)})
	eng.remove_effects_where(d, func(e): return e.get("tag", "") == "symbiotic")
	give_turn(orc)
	check(eng._spores_zone(d).is_empty(), "Spreading Spores: gone when Symbiotic Entity ends")

# ------------------------------------------------------------------ shepherd

func _shepherd() -> void:
	var b: Array = board([[druid("shepherd", 10), Vector2i(5, 5)], [druid("land", 10), Vector2i(5, 9)]], [["orc", "enemy", Vector2i(25, 14)]])
	var d: Dictionary = b[0]
	give_turn(d)
	check(eng.execute(d.id, "sp:conjure_animals", {"cell": Vector2i(8, 5), "slot": 3, "opts": {"form": "wolf"}}), "the shepherd conjures wolves")
	var wolves: Array = summons_of(d)
	var base_hp: int = int(CombatantFactory.from_monster("x", "wolf").max_hp)
	check(wolves.size() == 8 and wolves.all(func(o): return int(o.max_hp) == base_hp + 4 and int(o.hp) == base_hp + 4), "Mighty Summoner: 2 more hit points per Hit Die (wolf: 2 HD)")
	check(wolves.all(func(o): return o.attacks.all(func(x): return x.get("magic", false))), "Mighty Summoner: their natural weapons are magical")
	give_turn(b[1])
	eng.execute(b[1].id, "sp:conjure_animals", {"cell": Vector2i(8, 9), "slot": 3, "opts": {"form": "wolf"}})
	check(summons_of(b[1]).all(func(o): return int(o.max_hp) == base_hp and not o.attacks[0].get("magic", false)), "Mighty Summoner: another druid's wolves are ordinary")
	# Guardian Spirit.
	give_turn(d)
	check(eng.execute(d.id, "spirit_totem", {"cell": Vector2i(8, 5)}), "Spirit Totem")
	var w: Dictionary = wolves[0]
	w.hp = 3
	give_turn(w)
	eng.end_turn()
	check(int(w.hp) == 8, "Guardian Spirit: a summoned beast ending its turn in the aura regains half the druid level")
	var other: Dictionary = summons_of(b[1])[0]
	other.hp = 3
	other.pos = Vector2i(9, 6)
	give_turn(other)
	eng.end_turn()
	check(int(other.hp) == 3, "Guardian Spirit: not another druid's summons")
	w.hp = 3
	eng.remove_effects_where(d, func(e): return e.get("tag", "") == "spirit_totem")
	give_turn(w)
	eng.end_turn()
	check(int(w.hp) == 3, "Guardian Spirit: only inside the Spirit Totem's aura")
	# Faithful Summons.
	b = board([[druid("shepherd", 14), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)]])
	d = b[0]
	clear_log()
	eng.apply_damage(d, [{"amount": int(d.hp) + 3, "type": "slashing"}], b[1], {})
	var pack: Array = summons_of(d)
	var mid: String = Rules.faithful_beast({})
	var bhp: int = int(CombatantFactory.from_monster("x", mid).max_hp)
	var hd: int = int(str(Data.monster(mid).hit_dice).get_slice("d", 0))
	check(int(d.hp) == 0 and pack.size() == 4 and pack.all(func(o): return str(o.monster_id) == mid), "Faithful Summons: four beasts appear when the druid drops")
	check(pack.all(func(o): return int(o.max_hp) == bhp + 2 * hd and str(o.type) == "fey" and o.id in eng.s.order and eng.dist(o, d) <= 20), "Faithful Summons: fey spirits within 20 ft, in the fight, with Mighty Summoner")
	check(eng.res_left(d, "faithful_summons") == 0 and log_text().contains("Faithful Summons"), "Faithful Summons: once per long rest")
	d.hp = 5
	d.death = {"s": 0, "f": 0, "stable": false, "dead": false}
	eng.apply_damage(d, [{"amount": 8, "type": "slashing"}], b[1], {})
	check(summons_of(d).size() == 4, "Faithful Summons: not a second time")

# ------------------------------------------------------------------ wildfire

func _wildfire() -> void:
	var b: Array = board([[druid("wildfire", 6), Vector2i(3, 5)], [buddy(), Vector2i(4, 5)]], [["orc", "enemy", Vector2i(14, 5)]])
	var d: Dictionary = b[0]
	var bud: Dictionary = b[1]
	give_turn(d)
	var flame: Dictionary = Data.spell("produce_flame")
	var ctx := {"upl": 0, "slot": 0, "opts": {}, "entry": eng.caster_entry(d, "druid")}
	var plain: String = str(eng._spell_damage(d, flame, flame.combat, ctx)[0].dice)
	var cold: Dictionary = Data.spell("ray_of_frost")
	var cold_plain: String = str(eng._spell_damage(d, cold, cold.combat, ctx)[0].dice)
	check(eng.execute(d.id, "summon_wildfire_spirit", {"cell": Vector2i(9, 5)}), "the wildfire spirit is summoned")
	var bonded: String = str(eng._spell_damage(d, flame, flame.combat, ctx)[0].dice)
	check(plain != bonded and Dice.average(bonded) == Dice.average(plain) + 4.5, "Enhanced Bond: a spell's fire damage gains 1d8 while the spirit is out (%s -> %s)" % [plain, bonded])
	check(str(eng._spell_damage(d, cold, cold.combat, ctx)[0].dice) == cold_plain, "Enhanced Bond: not other damage types")
	# Healing: +1d8 on average.
	beef(bud)
	var total := 0
	for i in 40:
		bud.hp = 100
		d.turn.action = 1
		d.slots_used[0] = 0
		eng.execute(d.id, "sp:cure_wounds", {"targets": [bud.id], "slot": 1})
		total += int(bud.hp) - 100
	check(total / 40.0 > 11.3, "Enhanced Bond: healing spells gain 1d8 (average %.1f, 8.5 without)" % (total / 40.0))
	# Casting from the spirit's space.
	var orc: Dictionary = b[2]
	beef(orc)
	d.turn.action = 1
	clear_log()
	check(eng.dist(d, orc) > 30 and eng.execute(d.id, "sp:produce_flame", {"targets": [orc.id]}), "Enhanced Bond: a spell out of reach is cast from the spirit's space")
	check(log_text().contains("Enhanced Bond") and d.pos == Vector2i(3, 5), "Enhanced Bond: the druid stays where it is")
	var spirit: Dictionary = eng._wildfire_spirit_of(d)
	eng._vanish(spirit, "")
	d.turn.action = 1
	check(not eng.execute(d.id, "sp:produce_flame", {"targets": [orc.id]}), "Enhanced Bond: out of range again without the spirit")
	# Cauterizing Flames.
	b = board([[druid("wildfire", 10), Vector2i(5, 5)], [buddy(), Vector2i(8, 5)]], [["orc", "enemy", Vector2i(9, 5)], ["orc", "enemy", Vector2i(9, 8)], ["orc", "enemy", Vector2i(10, 8)], ["orc", "enemy", Vector2i(28, 14)]])
	d = b[0]
	bud = b[1]
	var uses: int = eng.res_left(d, "cauterizing_flames")
	eng.apply_damage(b[2], [{"amount": 999, "type": "slashing"}], bud, {})
	var fl: Array = eng.s.zones.filter(func(z): return str(z.get("flame", "")) == str(d.id))
	check(fl.size() == 1 and Vector2i(9, 5) in fl[0].cells, "Cauterizing Flames: a spectral flame where the orc died")
	eng.apply_damage(b[5], [{"amount": 999, "type": "slashing"}], bud, {})
	check(eng.s.zones.filter(func(z): return str(z.get("flame", "")) == str(d.id)).size() == 1, "Cauterizing Flames: not beyond 30 ft of the druid and its spirit")
	beef(bud, 60)
	bud.hp = 20
	give_turn(bud)
	clear_log()
	eng.move(bud, Vector2i(9, 5))
	check(int(bud.hp) >= 26 and eng.res_left(d, "cauterizing_flames") == uses - 1 and not d.turn.reaction, "Cauterizing Flames: an ally stepping into the flame is healed 2d10 + WIS (reaction, a use)")
	check(eng.s.zones.filter(func(z): return str(z.get("flame", "")) == str(d.id)).is_empty(), "Cauterizing Flames: the flame is spent")
	# An enemy is burned.
	d.turn.reaction = true
	eng.apply_damage(b[3], [{"amount": 999, "type": "slashing"}], bud, {})
	var foe: Dictionary = b[4]
	beef(foe)
	give_turn(foe)
	eng.move(foe, Vector2i(9, 8))
	check(int(foe.hp) <= 300 - 6 and eng.res_left(d, "cauterizing_flames") == uses - 2, "Cauterizing Flames: an enemy stepping into a flame burns")
	# Blazing Revival.
	b = board([[druid("wildfire", 14), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)]])
	d = b[0]
	give_turn(d)
	eng.execute(d.id, "summon_wildfire_spirit", {"cell": Vector2i(9, 9)})
	spirit = eng._wildfire_spirit_of(d)
	clear_log()
	eng.apply_damage(d, [{"amount": int(d.hp) + 5, "type": "slashing"}], b[1], {})
	check(int(d.hp) == eng.eff_max_hp(d) / 2 and spirit.dead and eng.res_left(d, "blazing_revival") == 0, "Blazing Revival: the spirit burns out and the druid is up at half its hit points")
	check(not eng.has_cond(d, "prone") and not eng.has_cond(d, "unconscious"), "Blazing Revival: on its feet")
	give_turn(d)
	d.resources.wild_shape.cur = 2
	eng.execute(d.id, "summon_wildfire_spirit", {"cell": Vector2i(9, 9)})
	check(not eng._wildfire_spirit_of(d).is_empty(), "a second wildfire spirit")
	eng.apply_damage(d, [{"amount": int(d.hp) + 5, "type": "slashing"}], b[1], {})
	check(int(d.hp) == 0, "Blazing Revival: once per long rest")

# ------------------------------------------------------------------ monk

func _monk_core() -> void:
	# Slow Fall.
	var b: Array = board([[monk("open_hand", 4), Vector2i(5, 5)], [monk("open_hand", 3), Vector2i(5, 8)]], [], false)
	for m in b:
		beef(m, 200)
	clear_log()
	eng.fall([b[0].id, b[1].id], 60)
	check(log_text().contains("Slow Fall") and int(b[0].hp) > int(b[1].hp), "Slow Fall: a 4th-level monk takes less from a fall")
	# Tranquility.
	b = board([[monk("open_hand", 11), Vector2i(5, 5)], [buddy(), Vector2i(5, 7)]], [["orc", "enemy", Vector2i(6, 5)]], false)
	var m: Dictionary = b[0]
	var orc: Dictionary = b[2]
	eng.long_rest()
	check(m.effects.any(func(e): return e.get("tag", "") == "sanctuary" and int(e.get("dc", 0)) == int(m.vals.ki_dc)), "Tranquility: Sanctuary at the end of a long rest, at the ki save DC")
	check(not b[1].effects.any(func(e): return e.get("tag", "") == "sanctuary"), "Tranquility: only the monk")
	eng.long_rest()
	check(m.effects.filter(func(e): return e.get("tag", "") == "sanctuary").size() == 1, "Tranquility: one ward, renewed at the next long rest")
	eng.start_combat()
	fail_saves(orc)
	var r: Dictionary = eng.roll_attack(orc, m, orc.attacks[0], {"fixed_target": true})
	check(r.get("sanctuary", false), "Tranquility: an attacker that fails the save can't attack the monk")
	beef(orc)
	give_turn(m)
	eng.execute(m.id, "atk:unarmed", {"targets": [orc.id]})
	eng.settle_pending_hit()
	check(not m.effects.any(func(e): return e.get("tag", "") == "sanctuary"), "Tranquility: it ends when the monk attacks")

func _shadow() -> void:
	var b: Array = board([[monk("shadow", 5), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(12, 5)]])
	var m: Dictionary = b[0]
	give_turn(m)
	var da: Dictionary = action(m, "sp:darkness")
	check(not da.is_empty() and da.enabled and int(da.get("ki_cost", 0)) == 2 and da.slots == [2], "Shadow Arts: Darkness for 2 ki")
	check(not action(m, "sp:minor_illusion").is_empty() and not action(m, "sp:silence").is_empty() and not action(m, "sp:pass_without_trace").is_empty() and not action(m, "sp:darkvision").is_empty(), "Shadow Arts: Minor Illusion, Silence, Pass without Trace and Darkvision too")
	var ki: int = eng.res_left(m, "ki")
	clear_log()
	check(eng.execute(m.id, "sp:darkness", {"cell": Vector2i(12, 5)}), "Shadow Arts: Darkness is cast")
	check(eng.res_left(m, "ki") == ki - 2 and eng.s.zones.any(func(z): return str(z.get("spell", "")) == "darkness") and log_text().contains("2 ki"), "Shadow Arts: it costs 2 ki and no slot")
	m.resources.ki.cur = 1
	check(not action(m, "sp:silence").enabled and str(action(m, "sp:silence").reason).contains("ki"), "Shadow Arts: needs 2 ki")
	# Opportunist.
	b = board([[monk("shadow", 17), Vector2i(5, 5)], [buddy(), Vector2i(7, 5)], [monk("shadow", 16, {"name": "Novice"}), Vector2i(6, 4)]], [["orc", "enemy", Vector2i(6, 5)], ["orc", "enemy", Vector2i(8, 5)]])
	m = b[0]
	var bud: Dictionary = b[1]
	var orc: Dictionary = b[3]
	beef(orc)
	orc.ac = -50
	b[4].ac = -50
	beef(b[4])
	give_turn(bud)
	m.turn.reaction = true
	land(bud, "atk:w_longsword", orc)
	check(log_text().contains("Opportunist") and not m.turn.reaction, "Opportunist: the shadow monk strikes a creature within 5 ft that an ally hit")
	check(b[2].turn.reaction, "Opportunist: not a 16th-level monk")
	m.turn.reaction = true
	land(bud, "atk:w_longsword", b[4])
	check(not log_text().contains("Opportunist") and m.turn.reaction, "Opportunist: not a creature more than 5 ft away")
	give_turn(m)
	m.turn.reaction = true
	clear_log()
	eng.execute(m.id, "atk:unarmed", {"targets": [orc.id]})
	eng.settle_pending_hit()
	check(not log_text().contains("Opportunist"), "Opportunist: not on the monk's own hits")
	# A spell attack that hits counts too.
	b = board([[monk("shadow", 17), Vector2i(5, 5)], [druid("land", 5), Vector2i(8, 5)]], [["orc", "enemy", Vector2i(6, 5)]])
	beef(b[2])
	b[2].ac = -50
	give_turn(b[1])
	b[0].turn.reaction = true
	clear_log()
	for i in 6:   # (a natural 1 misses even AC -50)
		b[1].turn.action = 1
		eng.execute(b[1].id, "sp:produce_flame", {"targets": [b[2].id]})
		if log_text().contains("HIT") or log_text().contains("CRIT"):
			break
	check(log_text().contains("Opportunist") and not b[0].turn.reaction, "Opportunist: an ally's spell attack that hits draws the strike too")

func _mercy() -> void:
	var b: Array = board([[monk("mercy", 11), Vector2i(5, 5)], [buddy(), Vector2i(5, 6)]], [["orc", "enemy", Vector2i(6, 5)]])
	var m: Dictionary = b[0]
	var bud: Dictionary = b[1]
	var orc: Dictionary = b[2]
	beef(orc)
	orc.ac = -50
	beef(bud, 100)
	bud.hp = 10
	give_turn(m)
	check(not action(m, "flurry_heal").enabled, "Flurry of Healing and Harm: after the Attack action")
	m.turn.attacked = true
	var ki: int = eng.res_left(m, "ki")
	check(eng.execute(m.id, "flurry_heal", {"targets": [bud.id], "opts": {"mode": "two"}}), "Flurry of Healing and Harm: two Hands of Healing")
	check(int(bud.hp) >= 10 + 2 * 4 and eng.res_left(m, "ki") == ki - 1, "Flurry of Healing and Harm: two heals for the Flurry's 1 ki")
	var ohp: int = int(orc.hp)
	for i in 6:   # (the strike misses on a natural 1)
		m.turn.bonus = 1
		bud.hp = 10
		eng.execute(m.id, "flurry_heal", {"targets": [bud.id], "opts": {"mode": "one"}})
		if int(orc.hp) < ohp:
			break
	check(int(bud.hp) >= 14 and int(orc.hp) < ohp, "Flurry of Healing and Harm: one heal and one strike")
	m.resources.ki.cur = int(m.resources.ki.max)
	# Hand of Harm is free on a Flurry of Blows hit.
	give_turn(m)
	m.turn.attacked = true
	ki = eng.res_left(m, "ki")
	clear_log()
	eng.execute(m.id, "flurry_of_blows", {"targets": [orc.id]})
	check(log_text().contains("Hand of Harm (free") and eng.res_left(m, "ki") == ki - 1, "Flurry of Healing and Harm: Hand of Harm costs no ki on a Flurry hit")
	# Hand of Ultimate Mercy.
	b = board([[monk("mercy", 17), Vector2i(5, 5)], [buddy(), Vector2i(5, 6)]], [["orc", "enemy", Vector2i(20, 5)]])
	m = b[0]
	bud = b[1]
	give_turn(m)
	check(not eng.execute(m.id, "hand_of_ultimate_mercy", {"targets": [bud.id]}), "Hand of Ultimate Mercy: only on the dead")
	eng._kill(bud, "test")
	eng.s.clock = int(eng.s.get("clock", 0)) + 5000
	ki = eng.res_left(m, "ki")
	m.turn.action = 1
	check(eng.execute(m.id, "hand_of_ultimate_mercy", {"targets": [bud.id]}), "Hand of Ultimate Mercy: used on a creature dead for hours")
	check(not bud.death.dead and int(bud.hp) >= 4 + 3 and eng.res_left(m, "ki") == ki - 5 and eng.res_left(m, "hand_of_ultimate_mercy") == 0, "Hand of Ultimate Mercy: back to life with 4d10 + WIS for 5 ki, once per long rest")
	eng._kill(bud, "test")
	m.turn.action = 1
	check(not eng.execute(m.id, "hand_of_ultimate_mercy", {"targets": [bud.id]}), "Hand of Ultimate Mercy: not twice")
	m.resources.hand_of_ultimate_mercy.cur = 1
	eng.s.clock = int(eng.s.clock) + 15000
	check(not eng.execute(m.id, "hand_of_ultimate_mercy", {"targets": [bud.id]}), "Hand of Ultimate Mercy: not after 24 hours")

func _kensei() -> void:
	var gear := {"equipment": {"armor": "", "shield": false, "weapons": ["longsword", "longbow"]}}
	var b: Array = board([[monk("kensei", 6, gear), Vector2i(5, 5)], [monk("kensei", 5, gear), Vector2i(5, 8)]], [["orc", "enemy", Vector2i(6, 5)]])
	var m: Dictionary = b[0]
	var orc: Dictionary = b[2]
	beef(orc)
	orc.ac = -50
	var ls = func(c): return eng.attacks_of(c).filter(func(x): return str(x.id) == "w_longsword")[0]
	check(ls.call(m).get("magic", false) and not ls.call(b[1]).get("magic", false), "One with the Blade: kensei weapons count as magical from 6th level")
	give_turn(m)
	check(not action(m, "tog:deft_strike").is_empty() and action(b[1], "tog:deft_strike").is_empty(), "Deft Strike: a toggle from 6th level")
	var ki: int = eng.res_left(m, "ki")
	clear_log()
	eng.execute(m.id, "atk:w_longsword", {"targets": [orc.id]})
	eng.settle_pending_hit()
	check(eng.res_left(m, "ki") == ki and not log_text().contains("Deft Strike"), "Deft Strike: off unless armed")
	eng.execute(m.id, "tog:deft_strike", {})
	give_turn(m)
	land(m, "atk:w_longsword", orc)
	check(eng.res_left(m, "ki") == ki - 1 and log_text().contains("Deft Strike"), "Deft Strike: 1 ki adds a martial arts die to a kensei weapon hit")
	land(m, "atk:w_longsword", orc)
	check(eng.res_left(m, "ki") == ki - 1 and not log_text().contains("Deft Strike"), "Deft Strike: once a turn")
	give_turn(m)
	clear_log()
	eng.execute(m.id, "atk:unarmed", {"targets": [orc.id]})
	eng.settle_pending_hit()
	check(not log_text().contains("Deft Strike"), "Deft Strike: not with an unarmed strike")
	# Sharpen the Blade.
	b = board([[monk("kensei", 11, gear), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)]])
	m = b[0]
	give_turn(m)
	var sa: Dictionary = action(m, "sharpen_the_blade")
	check(not sa.is_empty() and sa.enabled and sa.choices.size() == 6, "Sharpen the Blade: each kensei weapon, 1 to 3 ki")
	var hit0: int = int(ls.call(m).to_hit)
	var avg0: float = Dice.average(str(ls.call(m).damage[0].dice))
	ki = eng.res_left(m, "ki")
	check(not eng.execute(m.id, "sharpen_the_blade", {"opts": {"sharpen": "greataxe|2"}}), "Sharpen the Blade: only a kensei weapon")
	check(eng.execute(m.id, "sharpen_the_blade", {"opts": {"sharpen": "longsword|3"}}), "Sharpen the Blade: used")
	check(int(ls.call(m).to_hit) == hit0 + 3 and Dice.average(str(ls.call(m).damage[0].dice)) == avg0 + 3.0 and eng.res_left(m, "ki") == ki - 3, "Sharpen the Blade: +3 to attack and damage for 3 ki")
	var bow: Dictionary = eng.attacks_of(m).filter(func(x): return str(x.id) == "w_longbow")[0]
	check(not str(bow.name).contains("sharpened"), "Sharpen the Blade: only the weapon that was honed")
	m.turn.bonus = 1
	eng.execute(m.id, "sharpen_the_blade", {"opts": {"sharpen": "longsword|1"}})
	check(int(ls.call(m).to_hit) == hit0 + 1, "Sharpen the Blade: a new use replaces the old")

func _drunken() -> void:
	var b: Array = board([[monk("drunken_master", 6), Vector2i(5, 5)], [monk("open_hand", 6), Vector2i(5, 9)]], [["orc", "enemy", Vector2i(6, 5)], ["orc", "enemy", Vector2i(4, 5)]])
	var m: Dictionary = b[0]
	var attacker: Dictionary = b[2]
	var victim: Dictionary = b[3]
	check(eng.stand_cost(m) == 5 and eng.stand_cost(b[1]) > 5, "Tipsy Sway: standing up costs 5 ft of movement")
	beef(attacker)
	beef(victim)
	m.ac = 60
	var ki: int = eng.res_left(m, "ki")
	give_turn(attacker)
	var turned := false
	var hp_before := 0
	for i in 12:   # (a natural 20 hits whatever the armor class)
		clear_log()
		m.turn.reaction = true
		hp_before = int(m.hp)
		eng._attack_with(attacker, m, attacker.attacks[0], {})
		if log_text().contains("Tipsy Sway"):
			turned = true
			break
	check(turned and int(victim.hp) < 300 and int(m.hp) == hp_before, "Tipsy Sway: a melee miss is turned on another creature next to the monk")
	check(eng.res_left(m, "ki") == ki - 1 and not m.turn.reaction, "Tipsy Sway: 1 ki and the reaction")
	var vhp: int = int(victim.hp)
	clear_log()
	eng._attack_with(attacker, m, attacker.attacks[0], {})
	check(int(victim.hp) == vhp or not log_text().contains("Tipsy Sway"), "Tipsy Sway: not without a reaction")
	# Drunkard's Luck.
	b = board([[monk("drunken_master", 11), Vector2i(5, 5)], [monk("drunken_master", 10, {"name": "Tippler"}), Vector2i(5, 9)]], [["orc", "enemy", Vector2i(6, 5)], ["orc", "enemy", Vector2i(6, 9)]])
	m = b[0]
	eng.add_effect(m, {"name": "Restrained", "cond": "restrained", "src": b[2].id, "rounds": 10, "tick_cid": "none"})
	eng.add_effect(b[1], {"name": "Restrained", "cond": "restrained", "src": b[2].id, "rounds": 10, "tick_cid": "none"})
	give_turn(m)
	ki = eng.res_left(m, "ki")
	clear_log()
	var r: Dictionary = eng.roll_attack(m, b[2], eng._unarmed(m), {})
	check(int(r.adv) == 0 and eng.res_left(m, "ki") == ki - 2 and log_text().contains("Drunkard's Luck"), "Drunkard's Luck: 2 ki cancel disadvantage on an attack roll")
	r = eng.roll_attack(b[1], b[3], eng._unarmed(b[1]), {})
	check(int(r.adv) == -1, "Drunkard's Luck: not at 10th level")
	ki = eng.res_left(m, "ki")
	clear_log()
	eng.saving_throw(m, "dex", 10, b[2], {})
	check(eng.res_left(m, "ki") == ki - 2 and not log_text().contains("(dis)"), "Drunkard's Luck: and on a saving throw")
	ki = eng.res_left(m, "ki")
	clear_log()
	eng.add_effect(m, {"name": "Frightened", "cond": "frightened", "src": b[2].id, "rounds": 10, "tick_cid": "none"})
	eng.ability_check(m, {"skill": "stealth", "dc": 10})
	eng.remove_effects_where(m, func(e): return str(e.get("cond", "")) == "frightened")
	check(eng.res_left(m, "ki") == ki, "Drunkard's Luck: a monk the game plays doesn't spend ki on a plain check")
	m.resources.ki.cur = 1
	r = eng.roll_attack(m, b[2], eng._unarmed(m), {})
	check(int(r.adv) == -1, "Drunkard's Luck: needs 2 ki")

func _astral_sun() -> void:
	var b: Array = board([[monk("astral_self", 6), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(20, 5)]])
	var m: Dictionary = b[0]
	give_turn(m)
	var ki: int = eng.res_left(m, "ki")
	check(not Lighting.devils_sight(m) and not eng.skill_adv(m, "insight"), "Visage of the Astral Self: nothing before it is summoned")
	check(eng.execute(m.id, "astral_visage", {}), "Visage of the Astral Self: summoned")
	check(Lighting.devils_sight(m) and eng.skill_adv(m, "insight") and eng.skill_adv(m, "intimidation") and not eng.skill_adv(m, "stealth"), "Visage of the Astral Self: sight through darkness, advantage on Insight and Intimidation")
	check(eng.res_left(m, "ki") == ki - 1 and action(m, "astral_visage").is_empty(), "Visage of the Astral Self: 1 ki, 10 minutes")
	b = board([[monk("astral_self", 6), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(20, 5)]])
	m = b[0]
	give_turn(m)
	ki = eng.res_left(m, "ki")
	check(eng.execute(m.id, "astral_arms_visage", {}) and tagged(m, "astral_arms") and tagged(m, "astral_visage") and eng.res_left(m, "ki") == ki - 2, "Visage of the Astral Self: with the arms in one bonus action, 2 ki")
	# Awakened Astral Self.
	b = board([[monk("astral_self", 17), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)]])
	m = b[0]
	beef(b[1])
	give_turn(m)
	ki = eng.res_left(m, "ki")
	var ac0: int = eng.eff_ac(m)
	check(eng.execute(m.id, "awakened_astral_self", {}), "Awakened Astral Self: used")
	check(tagged(m, "astral_arms") and tagged(m, "astral_visage") and tagged(m, "awakened_astral") and eng.res_left(m, "ki") == ki - 5, "Awakened Astral Self: arms, visage and body for 5 ki")
	check(eng.eff_ac(m) == ac0 + 2, "Awakened Astral Self: +2 AC")
	eng.pay(m, "attack")
	check(int(m.turn.attacks) == 2, "Awakened Astral Self: three attacks with the Attack action")
	# Searing Arc Strike.
	b = board([[monk("sun_soul", 8), Vector2i(5, 5)]], [["orc", "enemy", Vector2i(6, 5)], ["orc", "enemy", Vector2i(7, 5)]])
	m = b[0]
	for o in [b[1], b[2]]:
		beef(o)
		fail_saves(o)
	give_turn(m)
	var bh: Dictionary = action(m, "sp:burning_hands")
	check(not bh.is_empty() and str(bh.cost) == "bonus" and not bh.enabled and bh.slots == [1, 2, 3], "Searing Arc Strike: Burning Hands as a bonus action, after the Attack action, up to 3rd level")
	m.turn.attacked = true
	ki = eng.res_left(m, "ki")
	check(action(m, "sp:burning_hands").enabled and eng.execute(m.id, "sp:burning_hands", {"cell": Vector2i(7, 5), "slot": 2}), "Searing Arc Strike: cast")
	check(eng.res_left(m, "ki") == ki - 3 and int(b[1].hp) < 300 and int(m.turn.bonus) == 0, "Searing Arc Strike: 3 ki for a 2nd-level Burning Hands, with the bonus action")

# ------------------------------------------------------------------ AI fights

func _brawl() -> void:
	var finished := 0
	var fights := 0
	for lv in [3, 6, 11, 14, 17, 20]:
		var st = EngineBase.new_state(24, 16)
		eng = CombatEngine.new(st)
		var ai = CombatAI.new(eng)
		var k := 0
		var subs: Array = [["druid", "land"], ["druid", "moon"], ["druid", "spores"], ["druid", "stars"], ["druid", "shepherd"], ["druid", "wildfire"],
			["monk", "open_hand"], ["monk", "shadow"], ["monk", "mercy"], ["monk", "kensei"], ["monk", "drunken_master"], ["monk", "astral_self"], ["monk", "sun_soul"]]
		for row in subs:
			var ch: Dictionary = druid(row[1], lv) if row[0] == "druid" else monk(row[1], lv, {"equipment": {"armor": "", "shield": false, "weapons": ["longsword", "longbow"]}} if row[1] == "kensei" else {})
			var c = CombatantFactory.from_character(eng.new_id("p"), ch, 1)
			c.pos = Vector2i(1 + (k % 3) * 2, 1 + (k / 3) * 2)
			c.ai = true
			st.combatants[c.id] = c
			k += 1
		var foes: Array = ["orc", "ogre", "dire_wolf", "wolf", "orc", "bandit_captain"] if lv < 14 else ["young_red_dragon", "ogre", "mage", "wight", "ogre", "dire_wolf"]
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
	check(finished == fights, "AI fights of every druid circle and monastic tradition finish (%d / %d)" % [finished, fights])
