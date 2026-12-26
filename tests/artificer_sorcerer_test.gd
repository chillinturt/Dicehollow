extends Node
## Artificer and sorcerer features automated in the 2026-12 artificer/sorcerer audit. Artificer: Magical Tinkering,
## The Right Tool for the Job, Tool Expertise, Magic Item Adept / Savant / Master, Spell-Storing Item, Soul of
## Artifice, Experimental Elixir, Restorative Reagents, Arcane Armor, Armor Modifications, Perfected Armor, Explosive
## Cannon, Improved Defender (with the Steel Defender's Deflect Attack). Sorcerer: Dragon Ancestor, Draconic Presence,
## Controlled Chaos, Spell Bombardment, Empowered Healing, Hound of Ill Omen, Umbral Form, Wind Speaker, Storm Guide,
## Telepathic Speech, Psionic Sorcery, Revelation in Flesh, Bastion of Law, Trance of Order, Clockwork Cavalcade; plus
## AI fights of every artificer specialist and sorcerous origin.
## Run: Godot --headless --path . res://tests/artificer_sorcerer_test.tscn   (exit code 1 on failure)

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

func artificer(sub: String, level: int, extra := {}) -> Dictionary:
	var c = Rules.new_character()
	c.merge({"name": "Artificer %s" % sub, "race": "human", "background": "guild_artisan",
		"base_scores": {"str": 10, "dex": 14, "con": 14, "int": 18, "wis": 10, "cha": 8},
		"classes": [{"id": "artificer", "level": level, "subclass": sub}],
		"skills": ["arcana", "investigation"],
		"spells": {"artificer": ["cure_wounds", "faerie_fire"]},
		"equipment": {"armor": "", "shield": false, "weapons": ["light_crossbow"]}}, true)
	c.merge(extra, true)
	return c

func sorcerer(sub: String, level: int, extra := {}) -> Dictionary:
	var c = Rules.new_character()
	c.merge({"name": "Sorcerer %s" % sub, "race": "human", "background": "sage",
		"base_scores": {"str": 8, "dex": 14, "con": 14, "int": 10, "wis": 10, "cha": 18},
		"classes": [{"id": "sorcerer", "level": level, "subclass": sub}],
		"skills": ["arcana", "persuasion"],
		"spells": {"sorcerer": ["fire_bolt", "magic_missile", "burning_hands"]},
		"equipment": {"armor": "", "shield": false, "weapons": ["dagger"]}}, true)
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

func plenty(c: Dictionary, res: String, n := 50) -> void:
	c.resources[res].max = n
	c.resources[res].cur = n

## The bonus a save added, read off its log line ("X CON save: 12 = 17 vs DC 10").
func save_bonus_logged() -> int:
	var re := RegEx.new()
	re.compile("save: (\\d+)(?: \\((?:adv|dis)\\))? = (-?\\d+) vs DC")
	var m := re.search(log_text())
	return int(m.get_string(2)) - int(m.get_string(1)) if m != null else -999

func _ready() -> void:
	_rules()
	_tinkering_and_tools()
	_spell_storing()
	_elixirs()
	_soul_of_artifice()
	_armorer()
	_artillery_and_defender()
	_draconic_wild()
	_divine_shadow()
	_storm_aberrant()
	_clockwork()
	_brawl()
	print("ARTIFICER SORCERER TEST DONE passed=%d failed=%d" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ------------------------------------------------------------------ sheet rules

func _rules() -> void:
	var st = Rules.derive(artificer("alchemist", 6, {"tools": ["smiths_tools"]}))
	check(not st.tools.is_empty() and st.tool_exp.size() == st.tools.size(), "Tool Expertise: expertise with every proficient tool")
	check(Inventory.attune_max(artificer("alchemist", 9)) == 3 and Inventory.attune_max(artificer("alchemist", 10)) == 4, "Magic Item Adept: four attuned items at 10th")
	check(Inventory.attune_max(artificer("alchemist", 14)) == 5 and Inventory.attune_max(artificer("alchemist", 18)) == 6, "Magic Item Savant / Master: five and six")
	check(Inventory.sheet_info(artificer("alchemist", 14)).umd and not Inventory.sheet_info(artificer("alchemist", 13)).umd, "Magic Item Savant: attunement requirements ignored at 14th")
	check(Crafting.is_item_adept(artificer("alchemist", 10)) and not Crafting.is_item_adept(artificer("alchemist", 9)), "Magic Item Adept: from 10th level")
	check(Crafting.scribe_cost(3, false, true) == 25000 and Crafting.scribe_halves(3, false, true) == 2, "Magic Item Adept: a 3rd-level scroll for half the gold, a quarter of the time")
	check(Crafting.scribe_cost(4, false, true) == 250000 and Crafting.scribe_halves(4, false, true) == 20, "Magic Item Adept: a rare (4th-level) scroll costs full price")
	check(Crafting.scribe_cost(1, false) == 2500, "Scroll costs unchanged without the feature")
	# Arcane Armor: heavy armor without the Strength.
	var arm: Dictionary = artificer("armorer", 3, {"base_scores": {"str": 8, "dex": 14, "con": 14, "int": 18, "wis": 10, "cha": 8}, "inventory": []})
	Inventory.add(arm, "plate", 1, {"eq": true})
	var plain: Dictionary = buddy()
	plain.base_scores.str = 8
	plain.inventory = []
	Inventory.add(plain, "plate", 1, {"eq": true})
	check(int(Rules.derive(arm).speed) == 30 and int(Rules.derive(plain).speed) == 20, "Arcane Armor: plate's Strength requirement doesn't slow the armorer")
	# Armor Modifications: the gauntlets take an infusion of their own.
	var am: Dictionary = artificer("armorer", 10, {"infusions": ["enhanced_weapon", "enhanced_defense", "repeating_shot", "mind_sharpener"], "inventory": []})
	var pl: Dictionary = Inventory.add(am, "plate", 1, {"eq": true})
	var g0: int = int(Rules.derive(am).weapons.filter(func(x): return x.id == "thunder_gauntlets")[0].to_hit)
	check(Inventory.infuse(am, am, {"infusion": "enhanced_defense", "uid": pl.uid}, false) == "", "Armor Modifications: the armor takes its own infusion")
	check(Inventory.infuse(am, am, {"infusion": "enhanced_weapon", "uid": pl.uid, "part": "weapon"}, false) == "", "Armor Modifications: the gauntlets take Enhanced Weapon")
	var g1: int = int(Rules.derive(am).weapons.filter(func(x): return x.id == "thunder_gauntlets")[0].to_hit)
	check(g1 == g0 + 2, "Armor Modifications: Enhanced Weapon (+2 at 10th) on the Thunder Gauntlets (%d -> %d)" % [g0, g1])
	check(Inventory.infusion_cap(am, am) == Inventory.infusion_limit(10) + 2, "Armor Modifications: two more infusions at a time")
	check(Inventory.infuse(am, am, {"infusion": "mind_sharpener", "uid": pl.uid, "part": "weapon"}, false) != "", "Armor Modifications: only weapon infusions on the gauntlets")
	check(Inventory.infuse(am, am, {"infusion": "", "uid": pl.uid, "part": "weapon"}, false) == "" and Inventory.armor_part(am, "weapon") == "", "Armor Modifications: the gauntlets' infusion can end")
	st = Rules.derive(artificer("armorer", 15, {"choices": {"armor_model": "guardian"}}))
	check(int(st.resources.perfected_armor.max) == int(st.prof), "Perfected Armor (Guardian): proficiency bonus uses")
	st = Rules.derive(artificer("armorer", 15, {"choices": {"armor_model": "infiltrator"}}))
	check(not st.resources.has("perfected_armor"), "Perfected Armor (Infiltrator): no uses to count")
	st = Rules.derive(artificer("alchemist", 9))
	check(int(st.resources.restorative_reagents.max) == int(st.mods.int), "Restorative Reagents: INT uses of Lesser Restoration")
	check("lesser_restoration" in st.casting.filter(func(e): return e["class"] == "artificer")[0].spells, "Restorative Reagents: Lesser Restoration always ready")
	st = Rules.derive(artificer("alchemist", 11))
	check(st.resources.has("spell_storing_item"), "Spell-Storing Item: once per long rest")
	st = Rules.derive(sorcerer("clockwork_soul", 18))
	check(st.resources.has("trance_of_order") and st.resources.has("clockwork_cavalcade"), "Trance of Order / Clockwork Cavalcade: once per long rest")
	var flagged := 0
	for fid in ["magical_tinkering", "right_tool", "tool_expertise", "magic_item_adept", "spell_storing_item", "magic_item_savant", "magic_item_master",
			"soul_of_artifice", "experimental_elixir", "restorative_reagents", "arcane_armor", "armor_modifications", "perfected_armor", "explosive_cannon",
			"improved_defender", "dragon_ancestor", "draconic_presence", "controlled_chaos", "spell_bombardment", "empowered_healing", "hound_of_ill_omen",
			"umbral_form", "wind_speaker", "storm_guide", "telepathic_speech", "psionic_sorcery", "revelation_in_flesh", "bastion_of_law", "trance_of_order",
			"clockwork_cavalcade"]:
		if Data.feature(fid).get("auto", false):
			flagged += 1
	check(flagged == 30, "All 30 features flagged automated (%d)" % flagged)

# ------------------------------------------------------------------ Magical Tinkering, The Right Tool for the Job

func _tinkering_and_tools() -> void:
	var sh: Dictionary = artificer("alchemist", 1, {"inventory": []})
	Inventory.add(sh, "tinkers_tools", 1)
	var cands: Array = []
	for i in 6:
		cands.append(Inventory.add(sh, "candle", 1))
	# Candles stack: split pieces come off as they are tinkered.
	var stack: Dictionary = cands[0]
	check(Inventory.tinker(sh, sh, stack.uid, "light") == "", "Magical Tinkering: a candle gets the light property")
	var lit: Array = Inventory.list(sh).filter(func(e): return str(e.get("tinker", "")) == "light")
	check(lit.size() == 1 and int(lit[0].qty) == 1, "Magical Tinkering: one object from a stack")
	check(Inventory.light_sources(sh).any(func(l): return int(l.ft) == 10 and int(l.bright) == 5), "Magical Tinkering: bright light in 5 ft, dim 5 ft more")
	for i in 5:
		var rest: Array = Inventory.list(sh).filter(func(e): return str(e.id) == "candle" and str(e.get("tinker", "")) == "")
		Inventory.tinker(sh, sh, rest[0].uid, "sound")
	var n_t: int = Inventory.list(sh).filter(func(e): return str(e.get("tinker", "")) != "").size()
	check(n_t == 4, "Magical Tinkering: no more than INT modifier objects (%d)" % n_t)
	check(not Inventory.list(sh).any(func(e): return str(e.get("tinker", "")) == "light"), "Magical Tinkering: the oldest property ends first")
	var pot: Dictionary = Inventory.add(sh, "potion_healing", 1)
	check(Inventory.tinker(sh, sh, pot.uid, "image") != "", "Magical Tinkering: not on a magic item")
	check(Inventory.tinker(buddy(), buddy(), stack.uid, "light") != "", "Magical Tinkering: artificers only")
	# The Right Tool for the Job.
	var b = board([[artificer("alchemist", 3, {"inventory": []}), Vector2i(3, 3)]], [], false)
	var art: Dictionary = b[0]
	check(eng.execute(art.id, "right_tool", {"opts": {"tool": "smiths_tools"}}), "The Right Tool for the Job: used out of a fight")
	check(Inventory.count(art, "smiths_tools") == 1, "The Right Tool for the Job: smith's tools appear")
	eng.execute(art.id, "right_tool", {"opts": {"tool": "carpenters_tools"}})
	check(Inventory.count(art, "smiths_tools") == 0 and Inventory.count(art, "carpenters_tools") == 1, "The Right Tool for the Job: a new set replaces the old")
	eng._tick_conjured()
	check(Inventory.count(art, "carpenters_tools") == 1, "The Right Tool for the Job: the tools don't fade with time")
	b = board([[artificer("alchemist", 3, {"inventory": []}), Vector2i(3, 3)]], [["orc", "enemy", Vector2i(20, 3)]])
	check(not action(b[0], "right_tool").get("enabled", true), "The Right Tool for the Job: not in a fight")

# ------------------------------------------------------------------ Spell-Storing Item, Magic Item Savant

func _spell_storing() -> void:
	var b = board([[artificer("alchemist", 11, {"inventory": []}), Vector2i(3, 3)], [buddy(), Vector2i(4, 3)]], [], false)
	var art: Dictionary = b[0]
	var bud: Dictionary = b[1]
	var dag: Dictionary = Inventory.add(art, "dagger", 1)
	var cnd: Dictionary = Inventory.add(art, "candle", 1)
	check(Inventory.store_ssi(art, cnd.uid, "cure_wounds", false) != "", "Spell-Storing Item: not in a candle")
	check(Inventory.store_ssi(art, dag.uid, "fireball", false) != "", "Spell-Storing Item: only 1st- or 2nd-level artificer spells")
	check(Inventory.store_ssi(art, dag.uid, "cure_wounds", true) != "", "Spell-Storing Item: not during a fight")
	check(Inventory.store_ssi(art, dag.uid, "cure_wounds", false) == "", "Spell-Storing Item: Cure Wounds goes in the dagger")
	check(int(dag.ssi.uses) == 8, "Spell-Storing Item: twice INT modifier uses (%d)" % int(dag.ssi.get("uses", 0)))
	check(Inventory.store_ssi(art, dag.uid, "cure_wounds", false) != "", "Spell-Storing Item: once per long rest")
	check("cure_wounds" in Inventory.ssi_spells() and not "magic_missile" in Inventory.ssi_spells(), "Spell-Storing Item: the artificer list")
	# Handed to the fighter, who casts it.
	Inventory.transfer(art, bud, dag.uid)
	var held: Array = Inventory.list(bud).filter(func(e): return e.get("ssi", null) is Dictionary)
	check(held.size() == 1, "Spell-Storing Item: the stored spell goes with the dagger")
	var uid: String = str(held[0].uid)
	var sa: Dictionary = action(bud, "inv:ssi:" + uid)
	check(not sa.is_empty() and sa.enabled, "Spell-Storing Item: the fighter can cast it")
	bud.hp = 5
	check(eng.execute(bud.id, "inv:ssi:" + uid, {"targets": [bud.id]}), "Spell-Storing Item: cast")
	check(int(bud.hp) > 5, "Spell-Storing Item: Cure Wounds heals")
	check(int(Inventory.find(bud, uid).ssi.uses) == 7, "Spell-Storing Item: a use is gone")
	# Magic Item Savant: any spell scroll can be read.
	var sv = board([[artificer("alchemist", 14, {"inventory": []}), Vector2i(3, 3)]], [], false)[0]
	Inventory.add(sv, "spell_scroll_1", 1, {"spell": "magic_missile"})
	var sc: Array = eng.get_actions(sv).filter(func(a): return str(a.get("spell", "")) == "magic_missile" and str(a.id).begins_with("inv:"))
	check(not sc.is_empty() and sc[0].enabled, "Magic Item Savant: a wizard scroll can be read")
	check(Inventory.combatant_info(sv).umd, "Magic Item Savant: attunement requirements ignored in play")

# ------------------------------------------------------------------ Experimental Elixir, Restorative Reagents

func _elixirs() -> void:
	var b = board([[artificer("alchemist", 6, {"inventory": []}), Vector2i(3, 3)], [buddy(), Vector2i(4, 3)]], [], false)
	var al: Dictionary = b[0]
	eng._finish_long_rest([al.id])
	var els: Array = Inventory.list(al).filter(func(e): return str(e.get("elixir", "")) != "")
	var cnt := 0
	for e in els:
		cnt += int(e.get("qty", 1))
	check(cnt == 2, "Experimental Elixir: two after a long rest at 6th level (%d)" % cnt)
	eng._finish_long_rest([al.id])
	cnt = 0
	for e in Inventory.list(al).filter(func(e): return str(e.get("elixir", "")) != ""):
		cnt += int(e.get("qty", 1))
	check(cnt == 2, "Experimental Elixir: last rest's elixirs lose their magic")
	check(Inventory.display_name(els[0]).begins_with("Experimental Elixir ("), "Experimental Elixir: named for its effect")
	# Drinking: Resilience.
	var res: Dictionary = eng.make_elixir(al, "resilience")
	var ac0: int = eng.eff_ac(al)
	check(eng.execute(al.id, "inv:drink:" + str(res.uid), {"targets": [al.id]}), "Experimental Elixir: drunk")
	check(eng.eff_ac(al) == ac0 + 1, "Elixir of Resilience: +1 AC")
	var heal: Dictionary = eng.make_elixir(al, "healing")
	al.hp = 1
	eng.execute(al.id, "inv:drink:" + str(heal.uid), {"targets": [al.id]})
	check(int(al.hp) >= 1 + 2 + 4, "Elixir of Healing: 2d4 + INT (%d)" % int(al.hp))
	var fl: Dictionary = eng.make_elixir(al, "flight")
	eng.execute(al.id, "inv:drink:" + str(fl.uid), {"targets": [b[1].id]})
	check(int(eng.mod_sum(b[1], "fly")) == 10, "Elixir of Flight: given to an ally, fly 10 ft")
	check(Inventory.apply_op(al, {"op": "sell", "uid": str(eng.make_elixir(al, "boldness").uid)}, {"shop": {"open": true}}) != "", "Experimental Elixir: no shop buys it")
	# One more for a spell slot.
	var used0: int = int(al.slots_used[0])
	check(eng.execute(al.id, "brew_elixir", {"opts": {"elixir": "swiftness"}}), "Experimental Elixir: brewed with a spell slot")
	check(int(al.slots_used[0]) == used0 + 1 and Inventory.list(al).any(func(e): return str(e.get("elixir", "")) == "swiftness"), "Experimental Elixir: the slot is spent, the chosen elixir made")
	# Restorative Reagents.
	var b9 = board([[artificer("alchemist", 9, {"inventory": []}), Vector2i(3, 3)]], [], false)
	var a9: Dictionary = b9[0]
	var sw: Dictionary = eng.make_elixir(a9, "swiftness")
	eng.execute(a9.id, "inv:drink:" + str(sw.uid), {"targets": [a9.id]})
	check(int(a9.temp_hp) >= 2 + 4, "Restorative Reagents: an elixir gives 2d6 + INT temporary HP (%d)" % int(a9.temp_hp))
	var lr: Dictionary = action(a9, "sp:lesser_restoration")
	check(not lr.is_empty() and int(lr.get("free_at", 0)) == 2, "Restorative Reagents: Lesser Restoration without a slot")
	for i in a9.slots_used.size():
		a9.slots_used[i] = a9.slots_max[i]
	a9.effects.append({"eid": "px", "name": "Poisoned", "cond": "poisoned", "src": "", "rounds": 100, "tick_cid": "none"})
	check(eng.execute(a9.id, "sp:lesser_restoration", {"targets": [a9.id], "slot": 2}), "Restorative Reagents: cast with every slot spent")
	check(not eng.has_cond(a9, "poisoned") and int(a9.resources.restorative_reagents.cur) == int(a9.resources.restorative_reagents.max) - 1, "Restorative Reagents: the free use is spent")

# ------------------------------------------------------------------ Soul of Artifice

func _soul_of_artifice() -> void:
	var b = board([[artificer("alchemist", 20, {"inventory": [], "infusions": ["enhanced_weapon", "enhanced_defense"]}), Vector2i(3, 3)]], [["orc", "enemy", Vector2i(4, 3)]])
	var a: Dictionary = b[0]
	for id in ["ring_of_protection", "cloak_of_protection", "amulet_of_health"]:
		if not Data.item(id).is_empty():
			Inventory.add(a, id, 1, {"att": true})
	var n_att: int = Inventory.attuned_count(a)
	clear_log()
	eng.saving_throw(a, "wis", 10, {}, {})
	var with_b: int = save_bonus_logged()
	check(with_b == int(a.save_bonus.wis) + n_att, "Soul of Artifice: +1 per attuned item on saves (%d attuned, bonus %d)" % [n_att, with_b])
	var dg: Dictionary = Inventory.add(a, "dagger", 1, {"infused": "enhanced_weapon"})
	a.hp = 10
	a.erase("surprised")
	a.turn.reaction = true
	clear_log()
	eng.apply_damage(a, [{"amount": 15, "type": "slashing"}], b[1], {})
	if int(a.hp) != 1:
		print("  soul hp=", a.hp, " log=", log_text())
	check(int(a.hp) == 1, "Soul of Artifice: Cheat Death drops the artificer to 1 HP instead")
	check(str(Inventory.find(a, dg.uid).get("infused", "")) == "", "Soul of Artifice: an infusion is used up")
	check(not a.turn.get("reaction", true), "Soul of Artifice: it takes the reaction")
	a.turn.reaction = true
	eng.apply_damage(a, [{"amount": 5, "type": "slashing"}], b[1], {})
	check(int(a.hp) <= 0, "Soul of Artifice: with no infusion left the artificer falls")

# ------------------------------------------------------------------ Armorer

func _armorer() -> void:
	var b = board([[artificer("armorer", 15, {"choices": {"armor_model": "guardian"}}), Vector2i(3, 3)]], [["orc", "enemy", Vector2i(8, 3)]])
	var gd: Dictionary = b[0]
	var orc: Dictionary = b[1]
	fail_saves(orc)
	beef(orc)
	orc.ac = -10   # the follow-up strike lands unless it rolls a 1
	Dice.fix(20, 10)   # the follow-up strike doesn't roll a 1
	give_turn(orc)
	eng.end_turn()
	Dice.unrig()
	check(eng.dist(gd, orc) <= 5, "Perfected Armor (Guardian): the orc is pulled beside the armorer (%d ft)" % eng.dist(gd, orc))
	check(int(gd.resources.perfected_armor.cur) == int(gd.resources.perfected_armor.max) - 1, "Perfected Armor (Guardian): a use (%d / %d)" % [int(gd.resources.perfected_armor.cur), int(gd.resources.perfected_armor.max)])
	check(int(orc.hp) < 300 or log_text().contains("Thunder Gauntlets"), "Perfected Armor (Guardian): the armorer strikes as part of it")
	# Infiltrator.
	b = board([[artificer("armorer", 15, {"choices": {"armor_model": "infiltrator"}}), Vector2i(3, 3)], [buddy(), Vector2i(10, 4)]], [["ogre", "enemy", Vector2i(10, 3)]])
	var inf: Dictionary = b[0]
	var og: Dictionary = b[2]
	beef(og)
	var la: Dictionary = eng.attacks_of(inf).filter(func(x): return x.id == "lightning_launcher")[0]
	eng._attack_hit(inf, og, la, {"hit": true, "crit": false, "nat": 15, "total": 30, "ac": 10, "adv": 0}, false, {})
	check(eng.has_tag(og, "infil_glow"), "Perfected Armor (Infiltrator): the launcher leaves the ogre glowing")
	var r: Dictionary = eng.roll_attack(b[1], og, eng.attacks_of(b[1])[0], {})
	check(int(r.get("adv", 0)) == 1 and not eng.has_tag(og, "infil_glow"), "Perfected Armor (Infiltrator): the next attack has advantage and uses the glow")
	clear_log()
	eng._attack_hit(b[1], og, eng.attacks_of(b[1])[0], {"hit": true, "crit": false, "nat": 15, "total": 30, "ac": 10, "adv": 0}, false, {})
	check(log_text().contains("Perfected Armor") and not og.has("glow_bonus"), "Perfected Armor (Infiltrator): +1d6 lightning on that hit")

# ------------------------------------------------------------------ Artillerist, Battle Smith

func _artillery_and_defender() -> void:
	var b = board([[artificer("artillerist", 9), Vector2i(3, 3)]], [["orc", "enemy", Vector2i(9, 3)], ["orc", "enemy", Vector2i(9, 5)]])
	var ar: Dictionary = b[0]
	fail_saves(b[1])
	fail_saves(b[2])
	give_turn(ar)
	eng.execute(ar.id, "eldritch_cannon", {"cell": Vector2i(4, 4), "opts": {"cannon": "protector"}})
	for o in eng.companions_of(ar):
		if str(o.get("cannon", "")) != "":
			o.pos = Vector2i(8, 4)
	var cn: Array = eng.companions_of(ar).filter(func(o): return str(o.get("cannon", "")) != "")
	check(cn.size() == 1, "Eldritch Cannon made")
	ar.turn.action = 1
	var hp1: int = int(b[1].hp)
	var da: Dictionary = action(ar, "detonate_cannon")
	check(not da.is_empty() and da.enabled, "Explosive Cannon: Detonate offered")
	check(eng.execute(ar.id, "detonate_cannon", {"cell": cn[0].pos}), "Explosive Cannon: detonated")
	check(int(b[1].hp) < hp1 or not eng.alive(b[1]), "Explosive Cannon: 3d8 force to creatures within 20 ft")
	check(cn[0].dead or not eng.alive(cn[0]), "Explosive Cannon: the cannon is destroyed")
	# Battle Smith: Improved Defender, Deflect Attack.
	b = board([[artificer("battle_smith", 15), Vector2i(3, 3)], [buddy(), Vector2i(10, 3)]], [["orc", "enemy", Vector2i(11, 3)]])
	var bs: Dictionary = b[0]
	var df: Array = eng.companions_of(bs).filter(func(o): return o.get("steel_defender", false))
	check(df.size() == 1 and int(df[0].ac) == 17, "Improved Defender: the Steel Defender has AC 17")
	df[0].pos = Vector2i(11, 4)
	var orc: Dictionary = b[2]
	beef(orc)
	var r: Dictionary = eng.roll_attack(orc, b[1], eng.attacks_of(orc)[0], {})
	check(int(r.get("adv", 0)) == -1, "Deflect Attack: disadvantage on an attack against the defender's ally")
	check(int(orc.hp) < 300, "Improved Defender: the attacker takes 1d4 + INT force damage")
	check(not df[0].turn.get("reaction", true), "Deflect Attack: the defender's reaction")
	var w: Dictionary = eng.attacks_of(bs)[0].duplicate(true)
	w.magic = true
	var jre := RegEx.new()
	jre.compile("Arcane Jolt ([0-9]+)")
	var jolts: Array = []
	for i in 12:
		give_turn(bs)
		plenty(bs, "arcane_jolt")
		clear_log()
		eng._attack_hit(bs, orc, w, {"hit": true, "crit": false, "nat": 15, "total": 30, "ac": 10, "adv": 0}, false, {})
		var jm := jre.search(log_text())
		if jm != null:
			jolts.append(int(jm.get_string(1)))
	check(jolts.size() == 12, "Improved Defender: Arcane Jolt fires on each hit (%d)" % jolts.size())
	check(not jolts.is_empty() and jolts.max() > 12 and jolts.min() >= 4, "Improved Defender: Arcane Jolt deals 4d6 (%s)" % str(jolts))

# ------------------------------------------------------------------ Draconic Bloodline, Wild Magic

func _draconic_wild() -> void:
	var b = board([[sorcerer("draconic", 18), Vector2i(3, 3)]], [["orc", "enemy", Vector2i(10, 3)], ["orc", "enemy", Vector2i(12, 3)]])
	var dr: Dictionary = b[0]
	var d1: Dictionary = b[1]
	var d2: Dictionary = b[2]
	# Dragon Ancestor: proficiency twice on Charisma checks against a dragon.
	var dragon := {"type": "dragon", "id": "x"}
	var r1: Dictionary = eng.ability_check(dr, {"skill": "persuasion", "against": dragon, "log": false})
	var r2: Dictionary = eng.ability_check(dr, {"skill": "persuasion", "against": d1, "log": false})
	check(int(r1.bonus) == int(r2.bonus) + int(dr.prof), "Dragon Ancestor: Persuasion with a dragon adds proficiency again (%d vs %d)" % [int(r1.bonus), int(r2.bonus)])
	# Draconic Presence.
	fail_saves(d1)
	pass_saves(d2)
	give_turn(dr)
	dr.resources.sorcery_points.cur = 18
	check(eng.execute(dr.id, "draconic_presence", {"opts": {"mode": "fear"}}), "Draconic Presence: used")
	check(int(dr.resources.sorcery_points.cur) == 13 and str(dr.conc.get("spell", "")) == "draconic_presence", "Draconic Presence: 5 points and concentration")
	give_turn(d1)
	check(eng.has_cond(d1, "frightened"), "Draconic Presence: an orc that fails is frightened")
	give_turn(d2)
	check(not eng.has_cond(d2, "frightened") and d2.get("dp_immune", {}).has(dr.id), "Draconic Presence: an orc that saves is immune")
	eng.end_concentration(dr)
	check(not eng.has_cond(d1, "frightened"), "Draconic Presence: it ends with concentration")
	# Wild Magic: Controlled Chaos picks the better of two surges.
	var wb = board([[sorcerer("wild_magic", 14), Vector2i(3, 3)], [sorcerer("wild_magic", 6), Vector2i(5, 3)]], [["orc", "enemy", Vector2i(20, 3)]])
	var w14: Dictionary = wb[0]
	var w6: Dictionary = wb[1]
	var s14 := 0.0
	var s6 := 0.0
	for i in 300:
		s14 += float(eng.SURGE_RANK[(eng._surge_d100(w14) - 1) / 2])
		s6 += float(eng.SURGE_RANK[(eng._surge_d100(w6) - 1) / 2])
	check(s14 / 300.0 > s6 / 300.0 + 0.8, "Controlled Chaos: two rolls, the better kept (avg %.2f vs %.2f)" % [s14 / 300.0, s6 / 300.0])
	# Spell Bombardment.
	var bb = board([[sorcerer("wild_magic", 18), Vector2i(3, 3)]], [["orc", "enemy", Vector2i(20, 3)]])
	var w18: Dictionary = bb[0]
	give_turn(w18)
	clear_log()
	var p1: Array = eng._roll_parts(w18, [{"dice": "30d4", "type": "fire"}], false, {"entry": {"class": "sorcerer"}, "meta": ""})
	check(log_text().contains("Spell Bombardment"), "Spell Bombardment: a maximum die adds another")
	clear_log()
	eng._roll_parts(w18, [{"dice": "30d4", "type": "fire"}], false, {"entry": {"class": "sorcerer"}, "meta": ""})
	check(not log_text().contains("Spell Bombardment"), "Spell Bombardment: once per turn")
	give_turn(w18)
	clear_log()
	eng._roll_parts(w18, [{"dice": "30d4", "type": "fire"}], false, {})
	check(not log_text().contains("Spell Bombardment"), "Spell Bombardment: only spell damage")
	check(not p1.is_empty(), "Spell Bombardment: damage still rolled")

# ------------------------------------------------------------------ Divine Soul, Shadow Magic

func _divine_shadow() -> void:
	var b = board([[sorcerer("divine_soul", 6), Vector2i(3, 3)], [buddy(), Vector2i(4, 3)], [buddy("Far"), Vector2i(12, 3)]], [["orc", "enemy", Vector2i(20, 3)]])
	var ds: Dictionary = b[0]
	give_turn(ds)
	var sp0: int = int(ds.resources.sorcery_points.cur)
	clear_log()
	eng.spell_heal_amount(ds, b[1], "20d8", 1)
	check(int(ds.resources.sorcery_points.cur) == sp0 - 1 and log_text().contains("Empowered Healing"), "Empowered Healing: 1 sorcery point rerolls the low dice")
	eng.spell_heal_amount(ds, b[1], "20d8", 1)
	check(int(ds.resources.sorcery_points.cur) == sp0 - 1, "Empowered Healing: once per turn")
	give_turn(b[1])
	eng.spell_heal_amount(b[1], b[1], "20d8", 1)
	check(int(ds.resources.sorcery_points.cur) == sp0 - 2, "Empowered Healing: an ally within 5 ft heals too")
	give_turn(b[2])
	eng.spell_heal_amount(b[2], b[2], "20d8", 1)
	check(int(ds.resources.sorcery_points.cur) == sp0 - 2, "Empowered Healing: not an ally farther away")
	# Shadow Magic: Hound of Ill Omen, Umbral Form.
	var sb = board([[sorcerer("shadow", 18), Vector2i(3, 3)], [buddy(), Vector2i(4, 3)]], [["ogre", "enemy", Vector2i(12, 3)], ["orc", "enemy", Vector2i(14, 8)]])
	var sh: Dictionary = sb[0]
	var og: Dictionary = sb[2]
	var orc: Dictionary = sb[3]
	beef(og, 200)
	give_turn(sh)
	var spa: int = int(sh.resources.sorcery_points.cur)
	check(eng.execute(sh.id, "hound_of_ill_omen", {"targets": [og.id]}), "Hound of Ill Omen: summoned")
	var hounds: Array = eng.all_combatants().filter(func(o): return str(o.get("hound_target", "")) == og.id and not o.dead)
	check(hounds.size() == 1 and int(sh.resources.sorcery_points.cur) == spa - 3, "Hound of Ill Omen: one hound for 3 points")
	var hd: Dictionary = hounds[0]
	check(int(hd.temp_hp) == 9 and eng.dist(hd, og) <= 5, "Hound of Ill Omen: half the sorcerer's level in temp HP, beside its quarry")
	check(hd.id in eng.s.order, "Hound of Ill Omen: it rolls its own initiative")
	clear_log()
	eng.saving_throw(og, "wis", 15, sh, {"spell": true})
	check(log_text().contains("(dis)"), "Hound of Ill Omen: the quarry saves at disadvantage against the sorcerer's spells")
	clear_log()
	eng.saving_throw(og, "wis", 15, sb[1], {"spell": true})
	check(not log_text().contains("(dis)"), "Hound of Ill Omen: not against anyone else's")
	check(eng.sanctuary_blocks(hd, orc), "Hound of Ill Omen: it can't harm anything but its quarry")
	check(not eng.enemies_of(hd).is_empty(), "Hound of Ill Omen: it still sees enemies")
	og.hp = 0
	eng._hound_check()
	check(hd.dead, "Hound of Ill Omen: gone when its quarry drops")
	# Umbral Form.
	sh.turn.bonus = 1
	check(eng.execute(sh.id, "umbral_form", {}), "Umbral Form: used")
	beef(sh, 200)
	eng.apply_damage(sh, [{"amount": 20, "type": "fire"}], orc, {})
	check(int(sh.hp) == 190, "Umbral Form: fire damage halved")
	eng.apply_damage(sh, [{"amount": 20, "type": "radiant"}], orc, {})
	check(int(sh.hp) == 170, "Umbral Form: radiant damage isn't")
	check(eng.mod_any(sh, "pass_creatures"), "Umbral Form: move through creatures")

# ------------------------------------------------------------------ Storm Sorcery, Aberrant Mind

func _storm_aberrant() -> void:
	var b = board([[sorcerer("storm", 6), Vector2i(3, 3)], [buddy(), Vector2i(6, 3)]], [["orc", "enemy", Vector2i(20, 3)]])
	var st: Dictionary = b[0]
	give_turn(st)
	check(eng.execute(st.id, "storm_guide", {"opts": {"mode": "wind"}}), "Storm Guide: used")
	check(eng.has_tag(st, "storm_guide"), "Storm Guide: the wind turns around the sorcerer")
	check(Rules.derive(sorcerer("storm", 1)).features.has("wind_speaker"), "Wind Speaker: on the sheet")
	var ab = board([[sorcerer("aberrant_mind", 14), Vector2i(3, 3)], [buddy(), Vector2i(6, 3)]], [["orc", "enemy", Vector2i(8, 3)]])
	var am: Dictionary = ab[0]
	give_turn(am)
	check(eng.execute(am.id, "telepathic_speech", {"targets": [ab[1].id]}), "Telepathic Speech: used")
	check(eng.has_tag(am, "telepathic_link") and eng.has_tag(ab[1], "telepathic_link"), "Telepathic Speech: both are linked")
	# Psionic Sorcery.
	give_turn(am)
	for i in am.slots_used.size():
		am.slots_used[i] = am.slots_max[i]
	var pa: Dictionary = action(am, "psi:arms_of_hadar")
	check(not pa.is_empty() and pa.enabled and pa.get("psi", false), "Psionic Sorcery: Arms of Hadar castable with every slot spent")
	var sp0: int = int(am.resources.sorcery_points.cur)
	am.pos = Vector2i(7, 3)
	check(eng.execute(am.id, "psi:arms_of_hadar", {}), "Psionic Sorcery: cast")
	check(int(am.resources.sorcery_points.cur) == sp0 - 1, "Psionic Sorcery: 1 sorcery point for a 1st-level spell")
	check(action(am, "psi:magic_missile").is_empty(), "Psionic Sorcery: only the psionic spells")
	# Revelation in Flesh.
	give_turn(am)
	sp0 = int(am.resources.sorcery_points.cur)
	check(eng.revelation_choices(1).size() == 4 and eng.revelation_choices(4).size() == 15, "Revelation in Flesh: one benefit per point")
	check(eng.execute(am.id, "revelation_in_flesh", {"opts": {"forms": "fly+swim+ooze"}}), "Revelation in Flesh: used")
	check(int(am.resources.sorcery_points.cur) == sp0 - 3, "Revelation in Flesh: 3 points for three benefits")
	check(int(eng.mod_sum(am, "fly")) == int(am.speed) and eng.swim_speed(am) == 2 * int(am.speed), "Revelation in Flesh: fly at walking speed, swim at twice it")
	am.effects.append({"eid": "gx", "name": "Grappled", "cond": "grappled", "src": ab[2].id, "escape_dc": 12, "rounds": 99, "tick_cid": "none"})
	var sf: Dictionary = action(am, "slip_free")
	if sf.is_empty() or not sf.enabled:
		print("  slip_free: ", sf, " forms=", eng._revelation_forms(am), " move=", eng.move_left(am))
	check(not sf.is_empty() and sf.enabled, "Revelation in Flesh: Slip Free offered while grappled")
	eng.execute(am.id, "slip_free", {})
	check(not eng.has_cond(am, "grappled"), "Revelation in Flesh: oozes out of the grapple")

# ------------------------------------------------------------------ Clockwork Soul

func _clockwork() -> void:
	var b = board([[sorcerer("clockwork_soul", 18), Vector2i(3, 3)], [buddy(), Vector2i(4, 3)]], [["orc", "enemy", Vector2i(9, 3)]])
	var cw: Dictionary = b[0]
	var bud: Dictionary = b[1]
	var orc: Dictionary = b[2]
	give_turn(cw)
	plenty(cw, "sorcery_points", 30)
	# Bastion of Law.
	check(eng.execute(cw.id, "bastion_of_law", {"targets": [bud.id], "opts": {"dice": "3"}}), "Bastion of Law: used")
	check(int(cw.resources.sorcery_points.cur) == 27 and eng.has_tag(bud, "bastion"), "Bastion of Law: 3 points, 3 dice on the fighter")
	beef(bud, 100)
	eng.apply_damage(bud, [{"amount": 10, "type": "slashing"}], orc, {})
	check(int(bud.hp) >= 93 and not eng.has_tag(bud, "bastion"), "Bastion of Law: the dice turn the blow aside (%d HP left)" % int(bud.hp))
	cw.turn.action = 1
	eng.execute(cw.id, "bastion_of_law", {"targets": [bud.id], "opts": {"dice": "2"}})
	eng._finish_long_rest([cw.id])
	check(not eng.has_tag(bud, "bastion"), "Bastion of Law: ends at the sorcerer's long rest")
	# Trance of Order.
	give_turn(cw)
	check(eng.execute(cw.id, "trance_of_order", {}), "Trance of Order: used")
	check(int(cw.resources.trance_of_order.cur) == 0 and eng.has_tag(cw, "trance_of_order"), "Trance of Order: the free use")
	var r: Dictionary = eng.roll_attack(orc, cw, eng.attacks_of(orc)[0], {"adv": 1})
	check(int(r.get("adv", 0)) == 0, "Trance of Order: attacks against the sorcerer lose advantage")
	var low_save := true
	for i in 20:
		clear_log()
		eng.saving_throw(cw, "str", 30, {}, {})
		var re := RegEx.new()
		re.compile("save: (\\d+)")
		var m := re.search(log_text())
		if m == null or int(m.get_string(1)) < 10:
			low_save = false
	check(low_save, "Trance of Order: no save d20 below 10")
	var low_check := true
	for i in 20:
		if int(eng.ability_check(cw, {"ability": "str", "log": false}).roll) < 10:
			low_check = false
	check(low_check, "Trance of Order: no ability check d20 below 10")
	remove_tag(cw, "trance_of_order")
	cw.turn.bonus = 1
	var sp_b: int = int(cw.resources.sorcery_points.cur)
	eng.execute(cw.id, "trance_of_order", {})
	check(int(cw.resources.sorcery_points.cur) == sp_b - 5, "Trance of Order: again for 5 sorcery points")
	# Clockwork Cavalcade.
	give_turn(cw)
	bud.hp = 10
	eng.add_effect(bud, {"name": "Bane", "spell": "bane", "src": orc.id, "mods": {"attack_penalty_dice": "1d4"}, "rounds": 10, "tick_cid": orc.id})
	eng.add_effect(orc, {"name": "Bless", "spell": "bless", "src": orc.id, "mods": {"attack_dice": "1d4"}, "rounds": 10, "tick_cid": orc.id})
	var orc_far: Dictionary = orc
	orc_far.pos = Vector2i(6, 3)
	check(eng.execute(cw.id, "clockwork_cavalcade", {"cell": Vector2i(5, 3)}), "Clockwork Cavalcade: used")
	check(int(bud.hp) == eng.eff_max_hp(bud), "Clockwork Cavalcade: the fighter is healed")
	check(not bud.effects.any(func(e): return str(e.get("spell", "")) == "bane"), "Clockwork Cavalcade: the enemy's Bane on the fighter ends")
	check(not orc.effects.any(func(e): return str(e.get("spell", "")) == "bless"), "Clockwork Cavalcade: the orc's own Bless ends")
	check(int(cw.resources.clockwork_cavalcade.cur) == 0, "Clockwork Cavalcade: the free use")
	cw.turn.action = 1
	var sp_c: int = int(cw.resources.sorcery_points.cur)
	eng.execute(cw.id, "clockwork_cavalcade", {"cell": Vector2i(5, 3)})
	check(int(cw.resources.sorcery_points.cur) == sp_c - 7, "Clockwork Cavalcade: again for 7 sorcery points")

func remove_tag(c: Dictionary, tag: String) -> void:
	eng.remove_effects_where(c, func(e): return e.get("tag", "") == tag)

# ------------------------------------------------------------------ AI fights

func _brawl() -> void:
	var finished := 0
	var fights := 0
	for lv in [3, 6, 9, 15, 18, 20]:
		var st = EngineBase.new_state(24, 14)
		eng = CombatEngine.new(st)
		var ai = CombatAI.new(eng)
		var k := 0
		var subs: Array = [["artificer", "alchemist"], ["artificer", "armorer"], ["artificer", "artillerist"], ["artificer", "battle_smith"],
			["sorcerer", "draconic"], ["sorcerer", "wild_magic"], ["sorcerer", "divine_soul"], ["sorcerer", "shadow"], ["sorcerer", "storm"],
			["sorcerer", "aberrant_mind"], ["sorcerer", "clockwork_soul"]]
		for row in subs:
			var ch: Dictionary = artificer(row[1], lv) if row[0] == "artificer" else sorcerer(row[1], lv)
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
	check(finished == fights, "AI fights of every artificer specialist and sorcerous origin finish (%d / %d)" % [finished, fights])
