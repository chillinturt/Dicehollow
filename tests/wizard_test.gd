extends Node
## Wizard features automated in the 2026-12 wizard audit: Spell Mastery, Signature Spells; Divination (Expert
## Divination, The Third Eye); Necromancy (Animate Dead and Create Undead, Undead Thralls, Command Undead);
## Conjuration (Minor Conjuration, Focused Conjuration, Durable Summons); Enchantment (Instinctive Charm, Split
## Enchantment); Transmutation (Shapechanger, Master Transmuter); War Magic (Deflecting Shroud); Order of Scribes
## (Manifest Mind, One with the Word); Chronurgy (Arcane Abeyance, Convergent Future); Graviturgy (Gravity Well,
## Event Horizon), plus AI fights of every Arcane Tradition.
## Run: Godot --headless --path . res://tests/wizard_test.tscn   (exit code 1 on failure)

var eng: CombatEngine
var fails := 0
var passes := 0

const BOOK := ["magic_missile", "shield", "sleep", "detect_magic", "burning_hands", "mage_armor", "scorching_ray", "hold_person",
	"see_invisibility", "web", "misty_step", "invisibility", "fireball", "lightning_bolt", "counterspell", "haste", "fly", "banishment",
	"dimension_door", "cone_of_cold", "disintegrate", "finger_of_death"]
const PREPARED := ["fire_bolt", "poison_spray", "magic_missile", "detect_magic", "scorching_ray", "hold_person", "see_invisibility", "web", "fireball"]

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

func wiz(sub: String, level: int, extra := {}) -> Dictionary:
	var c = Rules.new_character()
	c.merge({"name": "Wizard %s" % sub, "race": "human", "background": "sage",
		"base_scores": {"str": 8, "dex": 14, "con": 14, "int": 18, "wis": 12, "cha": 10},
		"classes": [{"id": "wizard", "level": level, "subclass": sub}],
		"skills": ["arcana", "history"],
		"spells": {"wizard": PREPARED.duplicate()},
		"spellbook": BOOK.duplicate(),
		"equipment": {"armor": "", "shield": false, "weapons": ["quarterstaff"]}}, true)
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

func slay(m: Dictionary) -> void:
	m.hp = 0
	m.dead = true

func entry(c: Dictionary) -> Dictionary:
	return eng.caster_entry(c, "wizard")

func _ready() -> void:
	_rules()
	_spell_mastery()
	_signature_spells()
	_divination()
	_necromancy()
	_conjuration()
	_enchantment()
	_transmutation()
	_war_magic()
	_scribes()
	_chronurgy()
	_graviturgy()
	_asking()
	_brawl()
	print("WIZARD TEST DONE passed=%d failed=%d" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ------------------------------------------------------------------ sheet values

func _rules() -> void:
	print("== rules")
	var st = Rules.derive(wiz("evocation", 18))
	var we: Dictionary = st.casting.filter(func(e): return e["class"] == "wizard")[0]
	check(we.get("mastery", []) == ["magic_missile", "scorching_ray"], "Spell Mastery: the first 1st- and 2nd-level spells of the book by default (%s)" % str(we.get("mastery", [])))
	check(not we.has("signature"), "no Signature Spells before 20th")
	st = Rules.derive(wiz("evocation", 18, {"choices": {"mastery_1": "shield", "mastery_2": "misty_step"}}))
	we = st.casting.filter(func(e): return e["class"] == "wizard")[0]
	check(we.mastery == ["shield", "misty_step"], "Spell Mastery: the spells picked on the sheet")
	check(not Rules.derive(wiz("evocation", 17)).casting[0].has("mastery"), "no Spell Mastery before 18th")
	var w20: Dictionary = wiz("evocation", 20, {"spells": {"wizard": ["fire_bolt", "magic_missile"]}})
	st = Rules.derive(w20)
	we = st.casting.filter(func(e): return e["class"] == "wizard")[0]
	check(we.get("signature", []) == ["fireball", "lightning_bolt"], "Signature Spells: the first two 3rd-level spells of the book by default")
	check("fireball" in we.spells and "lightning_bolt" in we.bonus_spells, "Signature Spells are always prepared")
	check(st.resources.has("signature_1") and str(st.resources.signature_2.reset) == "short", "Signature Spells: one free casting each per short rest")
	var info: Array = Rules.prepare_info(w20)
	check(not info.is_empty() and "fireball" in info[0].always and not "fireball" in info[0].pool, "Signature Spells don't take a prepared place")
	st = Rules.derive(wiz("evocation", 20, {"choices": {"signature_1": "haste", "signature_2": "fly"}}))
	check(st.casting[0].signature == ["haste", "fly"], "Signature Spells: the spells picked on the sheet")
	var fc: Array = Progression.feature_choices(["spell_mastery", "signature_spells"], w20)
	var keys: Array = fc.map(func(r): return r.key)
	check("mastery_1" in keys and "mastery_2" in keys and "signature_1" in keys and "signature_2" in keys, "the sheet asks for the Spell Mastery and Signature spells")
	var m1: Dictionary = fc.filter(func(r): return r.key == "mastery_1")[0]
	check(m1.items.any(func(i): return i[0] == "shield") and not m1.items.any(func(i): return i[0] == "fireball"), "Spell Mastery offers the 1st-level spells of the spellbook")
	check(Progression.feature_choices(["spell_mastery"]).is_empty(), "no spellbook, no question")
	# Spells an Arcane Tradition writes into the book.
	st = Rules.derive(wiz("necromancy", 6))
	check("animate_dead" in st.casting[0].spellbook, "Undead Thralls: Animate Dead is in the spellbook")
	check(not "animate_dead" in Rules.derive(wiz("necromancy", 5)).casting[0].spellbook, "not before 6th level")
	st = Rules.derive(wiz("transmutation", 10))
	check("polymorph" in st.casting[0].spellbook, "Shapechanger: Polymorph is in the spellbook")
	check(st.resources.has("shapechanger") and str(st.resources.shapechanger.reset) == "short", "Shapechanger: once per short rest")
	check(Rules.derive(wiz("transmutation", 14)).resources.has("master_transmuter"), "Master Transmuter: once per long rest")
	st = Rules.derive(wiz("divination", 10))
	check(st.resources.has("the_third_eye") and str(st.resources.the_third_eye.reset) == "short", "The Third Eye: once per short rest")
	st = Rules.derive(wiz("scribes", 14))
	check(st.resources.has("manifest_mind") and int(st.resources.mind_cast.max) == int(st.prof), "Manifest Mind: proficiency bonus castings a day")
	check(st.resources.has("one_with_the_word"), "One with the Word: once per long rest")
	st = Rules.derive(wiz("chronurgy", 14))
	check(st.resources.has("arcane_abeyance") and str(st.resources.arcane_abeyance.reset) == "short", "Arcane Abeyance: once per short rest")
	check(Rules.derive(wiz("graviturgy", 14)).resources.has("event_horizon"), "Event Horizon: once per long rest")
	for fid in ["spell_mastery", "signature_spells", "expert_divination", "the_third_eye", "undead_thralls", "command_undead", "minor_conjuration",
			"focused_conjuration", "durable_summons", "instinctive_charm", "split_enchantment", "shapechanger", "master_transmuter", "deflecting_shroud",
			"manifest_mind", "master_scrivener", "one_with_the_word", "arcane_abeyance", "convergent_future", "gravity_well", "event_horizon",
			"evocation_savant", "abjuration_savant", "divination_savant", "necromancy_savant", "conjuration_savant", "enchantment_savant", "illusion_savant", "transmutation_savant"]:
		check(bool(Data.feature(fid).get("auto", false)), "%s is marked automated" % fid)
	check(Inventory.savant_halves(wiz("necromancy", 2), "animate_dead") and not Inventory.savant_halves(wiz("necromancy", 2), "fireball"), "Necromancy Savant halves necromancy spells only")
	for fid in EngineBase.FIX_NAMES:
		check(EngineBase.FIX_RULES.has(fid) or EngineBase.FIX_SPELLS.has(fid) or fid in ["lucky", "indomitable", "flash_of_genius", "favored_by_the_gods", "guided_strike", "war_gods_blessing",
			"destructive_wrath", "sentinel_at_deaths_door", "protective_bond", "precision", "bardic_inspiration", "guidance", "emboldening_bond", "relentless_avenger", "soul_of_vengeance",
			"aura_of_the_guardian", "rebuke_the_violent", "glorious_defense", "inspiring_smite", "living_legend", "magical_inspiration", "counterstrike",
			"lair_action", "legendary_resistance", "opportunity_attack"], "ask-first ability %s has a readiness rule" % fid)

# ------------------------------------------------------------------ Spell Mastery, Signature Spells

func _spell_mastery() -> void:
	print("== spell mastery")
	var b := board([[wiz("evocation", 18), Vector2i(2, 2)]], [["ogre", "enemy", Vector2i(8, 2)]])
	var w: Dictionary = b[0]
	var og: Dictionary = b[1]
	beef(og, 2000)
	give_turn(w)
	w.slots_used[0] = w.slots_max[0]
	var a := action(w, "sp:magic_missile")
	check(a.get("enabled", false) and int(a.get("free_at", 0)) == 1 and 1 in a.slots, "Spell Mastery: Magic Missile can be cast with no 1st-level slots left")
	var hp0: int = og.hp
	check(eng.execute(w.id, "sp:magic_missile", {"targets": [og.id], "slot": 1}), "the mastered spell is cast")
	check(og.hp < hp0 and int(w.slots_used[0]) == int(w.slots_max[0]), "at its lowest level it costs no slot")
	check("Spell Mastery" in log_text(), "the log says why")
	check(not 1 in action(w, "sp:detect_magic").get("slots", [1]), "another 1st-level spell still needs a slot")
	give_turn(w)
	var u2: int = int(w.slots_used[1])
	eng.execute(w.id, "sp:magic_missile", {"targets": [og.id], "slot": 2})
	check(int(w.slots_used[1]) == u2 + 1, "cast at a higher level it spends that slot")
	give_turn(w)
	w.slots_used[1] = w.slots_max[1]
	a = action(w, "sp:scorching_ray")
	check(a.get("enabled", false) and int(a.get("free_at", 0)) == 2, "Spell Mastery: the 2nd-level spell is free at 2nd level")
	check(eng.execute(w.id, "sp:scorching_ray", {"targets": [og.id], "slot": 2}) and int(w.slots_used[1]) == int(w.slots_max[1]), "Scorching Ray without a slot")
	# Reaction spells: Shield as the mastered 1st-level spell.
	b = board([[wiz("evocation", 18, {"spells": {"wizard": ["fire_bolt", "shield", "magic_missile"]}, "choices": {"mastery_1": "shield"}}), Vector2i(2, 2)]], [["ogre", "enemy", Vector2i(3, 2)]])
	w = b[0]
	w.slots_used[0] = w.slots_max[0]
	check(eng.fix_ready(w, "shield") and eng.free_cast_level(w, "shield") == 1, "Spell Mastery: Shield is ready with no 1st-level slots left")
	var used: Array = w.slots_used.duplicate()
	var ac: int = eng.eff_ac(w)
	var res: Dictionary = eng._attack_hit_defense(b[1], w, ac + 2, ac, 0, 5)
	check(not res.hit and eng.has_tag(w, "shield") and w.slots_used == used, "Shield is cast as a reaction without a slot")
	b = board([[wiz("evocation", 18, {"spells": {"wizard": ["fire_bolt", "shield", "magic_missile"]}}), Vector2i(2, 2)]], [["ogre", "enemy", Vector2i(3, 2)]])
	b[0].slots_used[0] = 0
	ac = eng.eff_ac(b[0])
	eng._attack_hit_defense(b[1], b[0], ac + 2, ac, 0, 5)
	check(int(b[0].slots_used[0]) == 1, "a Shield that isn't the mastered spell costs its slot")
	# A 17th-level wizard has no such thing.
	b = board([[wiz("evocation", 17), Vector2i(2, 2)]], [["ogre", "enemy", Vector2i(8, 2)]])
	give_turn(b[0])
	b[0].slots_used[0] = b[0].slots_max[0]
	check(not 1 in action(b[0], "sp:magic_missile").slots, "no free castings before 18th level")

func _signature_spells() -> void:
	print("== signature spells")
	var b := board([[wiz("evocation", 20, {"spells": {"wizard": ["fire_bolt", "magic_missile"]}}), Vector2i(2, 2)]], [["ogre", "enemy", Vector2i(12, 2)]])
	var w: Dictionary = b[0]
	var og: Dictionary = b[1]
	beef(og, 2000)
	give_turn(w)
	var a := action(w, "sp:fireball")
	check(not a.is_empty(), "a Signature Spell is castable without being on the prepared list")
	w.slots_used[2] = w.slots_max[2]
	a = action(w, "sp:fireball")
	check(a.get("enabled", false) and int(a.get("free_at", 0)) == 3 and str(a.get("free_res", "")) == "signature_1", "Signature Spell: free at 3rd level")
	var hp0: int = og.hp
	check(eng.execute(w.id, "sp:fireball", {"cell": og.pos, "slot": 3}), "Fireball is cast")
	check(og.hp < hp0 and eng.res_left(w, "signature_1") == 0 and int(w.slots_used[2]) == int(w.slots_max[2]), "no slot spent, the free casting is used up")
	give_turn(w)
	a = action(w, "sp:fireball")
	check(int(a.get("free_at", 0)) == 0 and not 3 in a.slots, "the second casting needs a slot")
	check(eng.res_left(w, "signature_2") == 1, "the other Signature Spell is still free")
	eng.short_rest()
	check(eng.res_left(w, "signature_1") == 1, "a short rest brings it back")
	# Counterspell as a Signature Spell: the reaction is free at 3rd level once per short rest.
	var cs: Dictionary = wiz("evocation", 20, {"spells": {"wizard": ["fire_bolt", "magic_missile"]}, "choices": {"signature_1": "counterspell", "signature_2": "fireball"}})
	b = board([[cs, Vector2i(2, 2)]], [["mage", "enemy", Vector2i(8, 2)]])
	w = b[0]
	var mage: Dictionary = b[1]
	# (The mage's reaction is already spent, so it can't counter the wizard's Counterspell back: PHB p.228.)
	mage.turn["reaction"] = false
	w.slots_used[2] = w.slots_max[2]
	check(eng.fix_ready(w, "counterspell") and eng.free_cast_level(w, "counterspell") == 3, "Signature Spell: Counterspell is ready without a 3rd-level slot")
	var before: Array = w.slots_used.duplicate()
	check(eng._try_counterspell(mage, Data.spell("magic_missile"), 1), "the mage's spell is countered")
	check(w.slots_used == before and eng.res_left(w, "signature_1") == 0, "no slot spent; the free casting is used")
	give_turn(w)
	before = w.slots_used.duplicate()
	eng._try_counterspell(mage, Data.spell("magic_missile"), 1)
	check(w.slots_used != before, "the next Counterspell needs a slot")

# ------------------------------------------------------------------ Divination

func _divination() -> void:
	print("== divination")
	var b := board([[wiz("divination", 10), Vector2i(5, 5)]], [["goblin", "enemy", Vector2i(7, 5)], ["goblin", "enemy", Vector2i(12, 5)]], false)
	var w: Dictionary = b[0]
	w.slots_used[0] = 2
	check(eng.execute(w.id, "sp:see_invisibility", {"targets": [w.id], "slot": 2}), "See Invisibility is cast")
	check(int(w.slots_used[0]) == 1 and int(w.slots_used[1]) == 1, "Expert Divination: a 2nd-level divination gives back a 1st-level slot")
	w.slots_used[1] = 2
	w.slots_used[0] = 0
	eng.execute(w.id, "sp:see_invisibility", {"targets": [w.id], "slot": 4})
	check(int(w.slots_used[1]) == 1, "cast with a 4th-level slot it gives back the highest lower slot that is spent (2nd)")
	w.slots_used[0] = 2
	eng.execute(w.id, "sp:web", {"cell": Vector2i(12, 5), "slot": 2})
	check(int(w.slots_used[0]) == 2, "a spell of another school gives nothing back")
	b = board([[wiz("evocation", 10), Vector2i(5, 5)]], [], false)
	b[0].slots_used[0] = 2
	eng.execute(b[0].id, "sp:see_invisibility", {"targets": [b[0].id], "slot": 2})
	check(int(b[0].slots_used[0]) == 2, "another tradition has no Expert Divination")
	# The Third Eye.
	b = board([[wiz("divination", 10), Vector2i(5, 5)]], [["goblin", "enemy", Vector2i(7, 5)], ["goblin", "enemy", Vector2i(12, 5)]], false)
	w = b[0]
	for g in [b[1], b[2]]:
		eng.add_effect(g, {"name": "Invisible", "cond": "invisible", "src": g.id, "rounds": 1000, "tick_cid": g.id})
	check(not eng.can_see(w, b[1]), "an invisible goblin can't be seen")
	check(eng.execute(w.id, "the_third_eye", {"targets": [w.id], "opts": {"eye": "invisible"}}), "The Third Eye opens")
	check(eng.can_see(w, b[1]) and not eng.can_see(w, b[2]), "See Invisibility: within 10 ft only")
	check(eng.res_left(w, "the_third_eye") == 0 and action(w, "the_third_eye").is_empty(), "one sight at a time, once per short rest")
	eng.short_rest()
	check(not eng.has_tag(w, "third_eye") and eng.res_left(w, "the_third_eye") == 1 and not eng.can_see(w, b[1]), "it closes at a rest and can be opened again")
	check(Lighting.sense_ft(w, "darkvision") == 0, "a human has no darkvision")
	eng.execute(w.id, "the_third_eye", {"targets": [w.id], "opts": {"eye": "darkvision"}})
	check(Lighting.sense_ft(w, "darkvision") == 60, "The Third Eye: darkvision 60 ft")

# ------------------------------------------------------------------ Necromancy

func _necromancy() -> void:
	print("== necromancy")
	var necro: Dictionary = wiz("necromancy", 8, {"spells": {"wizard": ["fire_bolt", "magic_missile", "animate_dead"]}})
	var b := board([[necro, Vector2i(5, 5)]], [["bandit", "enemy", Vector2i(6, 5)], ["goblin", "enemy", Vector2i(5, 6)], ["bandit", "enemy", Vector2i(6, 6)], ["ogre", "enemy", Vector2i(4, 5)]], false)
	var w: Dictionary = b[0]
	check(not action(w, "sp:animate_dead").get("enabled", true), "Animate Dead: nothing to raise while everyone is alive")
	for i in range(1, 5):
		slay(b[i])
	check(eng.raisable_bodies(w, 10).size() == 3, "three humanoid bodies in reach (the ogre is no humanoid)")
	var a := action(w, "sp:animate_dead")
	check(a.get("enabled", false) and a.get("choices", []).size() == 2, "Animate Dead: skeleton or zombie")
	check(eng.execute(w.id, "sp:animate_dead", {"targets": [w.id], "slot": 3, "opts": {"form": "skeleton"}}), "Animate Dead is cast")
	var thralls: Array = eng.thralls_of(w)
	check(thralls.size() == 2, "Undead Thralls: one extra undead (%d)" % thralls.size())
	if thralls.size() == 2:
		var sk: Dictionary = thralls[0]
		check(sk.kind == "summon" and sk.team == "party" and str(sk.monster_id) == "skeleton", "the skeleton serves the necromancer")
		check(int(sk.max_hp) == 13 + 8 and int(sk.hp) == int(sk.max_hp), "Undead Thralls: + wizard level hit points (%d)" % int(sk.max_hp))
		var base_avg: float = Dice.average(str(Data.monster("skeleton").actions[0].damage[0].dice))
		check(is_equal_approx(Dice.average(str(sk.attacks[0].damage[0].dice)), base_avg + float(w.prof)), "Undead Thralls: + proficiency bonus weapon damage")
		check(int(sk.thrall_until) == int(eng.s.get("clock", 0)) + 14400, "it obeys for 24 hours")
	check(eng.raisable_bodies(w, 10).size() == 1, "a body is raised only once")
	eng.execute(w.id, "sp:animate_dead", {"targets": [w.id], "slot": 4, "opts": {"form": "zombie"}})
	check(eng.thralls_of(w).size() == 3 and eng.thralls_of(w).any(func(o): return str(o.monster_id) == "zombie"), "a second casting raises the last body as a zombie")
	# No body left: the next casting keeps control.
	for o in eng.thralls_of(w):
		o.thrall_until = 5
	check(action(w, "sp:animate_dead").get("enabled", false), "with undead to command the spell can still be cast")
	eng.execute(w.id, "sp:animate_dead", {"targets": [w.id], "slot": 3, "opts": {"form": "skeleton"}})
	check(eng.thralls_of(w).all(func(o): return int(o.thrall_until) > 5), "casting it again renews the control")
	# The hold runs out.
	var lost: Dictionary = eng.thralls_of(w)[0]
	lost.thrall_until = int(eng.s.get("clock", 0)) + 1
	eng.pass_time(2)
	check(lost.kind == "monster" and lost.team == "enemy" and str(lost.get("thrall", "")) == "" and eng.thralls_of(w).size() == 2, "after 24 hours an undead turns on the living")
	# Any wizard can cast it; only the necromancer gets the extras.
	var plain: Dictionary = wiz("evocation", 5, {"spells": {"wizard": ["fire_bolt", "animate_dead"]}, "spellbook": ["animate_dead", "magic_missile"]})
	b = board([[plain, Vector2i(5, 5)]], [["bandit", "enemy", Vector2i(6, 5)], ["bandit", "enemy", Vector2i(5, 6)]], false)
	slay(b[1])
	slay(b[2])
	eng.execute(b[0].id, "sp:animate_dead", {"targets": [b[0].id], "slot": 3, "opts": {"form": "zombie"}})
	check(eng.thralls_of(b[0]).size() == 1 and int(eng.thralls_of(b[0])[0].max_hp) == int(Data.monster("zombie").hp), "another wizard raises one, with its normal hit points")
	# Create Undead.
	if Data.monsters.has("ghoul"):
		var high: Dictionary = wiz("necromancy", 11, {"spells": {"wizard": ["fire_bolt", "create_undead"]}, "spellbook": ["create_undead", "magic_missile"]})
		b = board([[high, Vector2i(5, 5)]], [["bandit", "enemy", Vector2i(6, 5)], ["bandit", "enemy", Vector2i(5, 6)], ["bandit", "enemy", Vector2i(6, 6)], ["bandit", "enemy", Vector2i(4, 5)]], false)
		for i in range(1, 5):
			slay(b[i])
		Inventory.give_cp(b[0], 100000)
		check(eng.execute(b[0].id, "sp:create_undead", {"targets": [b[0].id], "slot": 6, "opts": {"form": "ghoul"}}), "Create Undead is cast")
		var gh: Array = eng.thralls_of(b[0], "create_undead")
		check(gh.size() == 3 and str(gh[0].monster_id) == "ghoul", "Create Undead: three ghouls (%d)" % gh.size())
		check(gh.size() > 0 and int(gh[0].max_hp) == int(Data.monster("ghoul").hp) + 11, "Undead Thralls strengthens them too")
	# Command Undead.
	b = board([[wiz("necromancy", 14), Vector2i(5, 5)]], [["zombie", "enemy", Vector2i(8, 5)], ["wraith", "enemy", Vector2i(8, 8)], ["ogre", "enemy", Vector2i(20, 12)]])
	w = b[0]
	var zo: Dictionary = b[1]
	var wr: Dictionary = b[2]
	give_turn(w)
	check(not eng.execute(w.id, "command_undead", {"targets": [b[3].id]}), "Command Undead: only undead")
	pass_saves(zo)
	check(eng.execute(w.id, "command_undead", {"targets": [zo.id]}) and zo.team == "enemy", "a zombie that saves stays hostile")
	give_turn(w)
	fail_saves(zo)
	eng.execute(w.id, "command_undead", {"targets": [zo.id]})
	check(zo.team == "party" and zo.effects.any(func(e): return e.get("cmd_undead", false)), "Command Undead: the zombie now obeys")
	give_turn(w)
	fail_saves(wr)
	eng.execute(w.id, "command_undead", {"targets": [wr.id]})
	check(wr.team == "party" and zo.team == "enemy", "commanding another releases the first")
	var ce: Array = wr.effects.filter(func(e): return e.get("cmd_undead", false))
	check(not ce.is_empty() and ce[0].has("save_at"), "a clever undead (INT 12+) gets a new save every hour")
	pass_saves(wr)
	eng.s.clock = int(eng.s.get("clock", 0)) + 700
	eng._check_thralls()
	check(wr.team == "enemy", "...and breaks free when it makes one")

# ------------------------------------------------------------------ Conjuration

func _conjuration() -> void:
	print("== conjuration")
	var conj: Dictionary = wiz("conjuration", 14, {"spells": {"wizard": ["fire_bolt", "web", "find_familiar", "hold_person"]}, "spellbook": BOOK + ["find_familiar"]})
	var b := board([[conj, Vector2i(5, 5)]], [["ogre", "enemy", Vector2i(12, 5)]], false)
	var w: Dictionary = b[0]
	var items: Array = eng.minor_conjuration_items()
	check(items.size() > 10 and items.all(func(r): return float(Data.item(str(r[0])).get("lb", 0)) <= 10.0), "Minor Conjuration: ordinary objects of 10 lb or less (%d)" % items.size())
	check(not items.any(func(r): return str(Data.item(str(r[0])).get("cat", "")) in ["treasure", "component", "consumable"]), "no gems, components or potions")
	var a := action(w, "minor_conjuration")
	check(not a.is_empty() and a.get("choices", []).size() == items.size(), "the wizard picks what to conjure")
	var first := str(items[0][0])
	var second := str(items[1][0])
	check(eng.execute(w.id, "minor_conjuration", {"targets": [w.id], "opts": {"item": first}}), "an object is conjured")
	var made: Array = w.inventory.filter(func(e): return str(e.get("conj", "")) != "")
	check(made.size() == 1 and str(made[0].id) == first and "(conjured)" in Inventory.display_name(made[0]), "it is in the wizard's hands, marked as conjured")
	eng.execute(w.id, "minor_conjuration", {"targets": [w.id], "opts": {"item": second}})
	made = w.inventory.filter(func(e): return str(e.get("conj", "")) != "")
	check(made.size() == 1 and str(made[0].id) == second, "conjuring another replaces the first")
	eng.pass_time(599)
	check(w.inventory.any(func(e): return str(e.get("conj", "")) != ""), "it lasts an hour")
	eng.pass_time(2)
	check(not w.inventory.any(func(e): return str(e.get("conj", "")) != ""), "...and then vanishes")
	check(not eng.execute(w.id, "minor_conjuration", {"targets": [w.id], "opts": {"item": "longsword"}}), "weapons can't be conjured")
	# Focused Conjuration.
	fail_saves(w)
	beef(w, 200)
	eng.start_concentration(w, "web", "Web")
	eng.apply_damage(w, [{"amount": 30, "type": "force"}], b[1], {})
	check(str(w.conc.get("spell", "")) == "web", "Focused Conjuration: damage can't break concentration on a conjuration spell")
	eng.start_concentration(w, "hold_person", "Hold Person")
	eng.apply_damage(w, [{"amount": 30, "type": "force"}], b[1], {})
	check(w.conc.is_empty(), "a spell of another school can still be lost")
	# Durable Summons.
	Inventory.give_cp(w, 10000)
	check(eng.execute(w.id, "sp:find_familiar", {"cell": Vector2i(6, 5), "slot": 1, "opts": {"form": "owl", "spirit": "fey"}}), "Find Familiar is cast")
	var fam: Array = eng.companions_of(w, "familiar")
	check(fam.size() == 1 and int(fam[0].temp_hp) == 30, "Durable Summons: the familiar has 30 temporary hit points")
	b = board([[wiz("conjuration", 10, {"spells": {"wizard": ["find_familiar"]}, "spellbook": BOOK + ["find_familiar"]}), Vector2i(5, 5)]], [], false)
	Inventory.give_cp(b[0], 10000)
	eng.execute(b[0].id, "sp:find_familiar", {"cell": Vector2i(6, 5), "slot": 1, "opts": {"form": "owl", "spirit": "fey"}})
	check(eng.companions_of(b[0], "familiar").size() == 1 and int(eng.companions_of(b[0], "familiar")[0].temp_hp) == 0, "not before 14th level")

# ------------------------------------------------------------------ Enchantment

func _enchantment() -> void:
	print("== enchantment")
	var b := board([[wiz("enchantment", 10), Vector2i(5, 5)], [buddy(), Vector2i(14, 12)]], [["ogre", "enemy", Vector2i(6, 5)], ["goblin", "enemy", Vector2i(7, 5)]])
	var w: Dictionary = b[0]
	var og: Dictionary = b[2]
	var gob: Dictionary = b[3]
	var club: Dictionary = og.attacks[0]
	fail_saves(og)
	clear_log()
	var res: Dictionary = eng.roll_attack(og, w, club, {})
	check(str(res.target.id) == str(gob.id), "Instinctive Charm: the ogre's attack turns on the goblin beside it")
	check(not eng.can_react(w) and "Instinctive Charm" in log_text(), "it takes the enchanter's reaction")
	res = eng.roll_attack(og, w, club, {})
	check(str(res.target.id) == str(w.id), "without a reaction the attack comes through")
	give_turn(w)
	pass_saves(og)
	res = eng.roll_attack(og, w, club, {})
	check(str(res.target.id) == str(w.id) and str(og.id) in w.get("ic_immune", []), "an attacker that saves can't be swayed again before a long rest")
	give_turn(w)
	fail_saves(og)
	clear_log()
	eng.roll_attack(og, w, club, {})
	check(not "Instinctive Charm" in log_text() and eng.can_react(w), "...so the enchanter doesn't try")
	# The nearest creature is the enchanter's friend: an automatic enchanter leaves it be.
	b = board([[wiz("enchantment", 10), Vector2i(5, 5)], [buddy(), Vector2i(7, 5)]], [["ogre", "enemy", Vector2i(6, 5)]])
	fail_saves(b[2])
	res = eng.roll_attack(b[2], b[0], b[2].attacks[0], {})
	check(str(res.target.id) == str(b[0].id), "an automatic enchanter doesn't turn the attack on a friend")
	# Split Enchantment.
	b = board([[wiz("enchantment", 10), Vector2i(5, 5)]], [["bandit", "enemy", Vector2i(8, 5)], ["bandit", "enemy", Vector2i(8, 7)]])
	w = b[0]
	fail_saves(b[1])
	fail_saves(b[2])
	give_turn(w)
	var a := action(w, "sp:hold_person")
	check(a.get("split", false), "Split Enchantment: Hold Person can take a second target")
	check(not action(w, "sp:fireball").get("split", false) and not action(w, "sp:scorching_ray").get("split", false), "only single-target enchantments")
	eng.execute(w.id, "sp:hold_person", {"targets": [b[1].id, b[2].id], "slot": 2})
	check(eng.has_cond(b[1], "paralyzed") and eng.has_cond(b[2], "paralyzed"), "both creatures are held by a 2nd-level slot")
	b = board([[wiz("evocation", 10), Vector2i(5, 5)]], [["bandit", "enemy", Vector2i(8, 5)], ["bandit", "enemy", Vector2i(8, 7)]])
	fail_saves(b[1])
	fail_saves(b[2])
	give_turn(b[0])
	eng.execute(b[0].id, "sp:hold_person", {"targets": [b[1].id, b[2].id], "slot": 2})
	check(eng.has_cond(b[1], "paralyzed") and not eng.has_cond(b[2], "paralyzed"), "another wizard holds one")

# ------------------------------------------------------------------ Transmutation

func _transmutation() -> void:
	print("== transmutation")
	var b := board([[wiz("transmutation", 14), Vector2i(5, 5)], [buddy(), Vector2i(6, 5)], [buddy("Fallen"), Vector2i(5, 6)]], [["ogre", "enemy", Vector2i(20, 12)]])
	var w: Dictionary = b[0]
	var ally: Dictionary = b[1]
	var dead: Dictionary = b[2]
	give_turn(w)
	var a := action(w, "shapechanger")
	check(not a.is_empty() and a.choices.any(func(r): return r[0] == "wolf") and not a.choices.any(func(r): return float(Data.monster(str(r[0])).cr) > 1.0), "Shapechanger: beasts of CR 1 or lower")
	var used: Array = w.slots_used.duplicate()
	check(eng.execute(w.id, "shapechanger", {"targets": [w.id], "opts": {"form": "wolf"}}), "Shapechanger is used")
	check(not w.form.is_empty() and str(w.conc.get("spell", "")) == "polymorph" and w.slots_used == used and eng.res_left(w, "shapechanger") == 0, "the wizard is a wolf, concentrating on Polymorph, with no slot spent")
	eng.end_concentration(w, true)
	check(w.form.is_empty(), "the form ends with the concentration")
	check(not eng.execute(w.id, "shapechanger", {"targets": [w.id], "opts": {"form": "wolf"}}), "once per short rest")
	# Master Transmuter.
	give_turn(w)
	ally.hp = 5
	eng.add_effect(ally, {"name": "Poisoned", "cond": "poisoned", "src": b[3].id, "rounds": 100, "tick_cid": b[3].id})
	eng.add_effect(ally, {"name": "Cursed", "tag": "cursed", "curse": true, "src": b[3].id, "rounds": 100, "tick_cid": b[3].id})
	check(eng.execute(w.id, "mt_panacea", {"targets": [ally.id]}), "Master Transmuter: Panacea")
	check(int(ally.hp) == int(ally.max_hp) and not eng.has_cond(ally, "poisoned") and not eng.has_tag(ally, "cursed"), "all hit points back, poison and curse gone")
	check(eng.res_left(w, "master_transmuter") == 0 and not action(w, "mt_restore_life").get("enabled", true), "the stone is used up until a long rest")
	w.resources.master_transmuter.cur = 1
	give_turn(w)
	dead.hp = 0
	dead.death = {"s": 0, "f": 3, "stable": false, "dead": true, "died_at": -5000}
	check(not eng.revivable(dead), "the fallen friend died long ago (too late for Revivify)")
	check(eng.execute(w.id, "mt_restore_life", {"targets": [dead.id]}), "Master Transmuter: Restore Life")
	check(int(dead.hp) == 1 and not dead.death.dead, "the friend lives again with 1 hit point")
	w.resources.master_transmuter.cur = 1
	give_turn(w)
	check(not eng.execute(w.id, "mt_restore_life", {"targets": [ally.id]}), "Restore Life needs a dead creature")
	clear_log()
	check(eng.execute(w.id, "mt_other", {"targets": [w.id], "opts": {"mt": "youth"}}) and "younger" in log_text(), "Restore Youth is narrated")

# ------------------------------------------------------------------ War Magic

func _war_magic() -> void:
	print("== war magic")
	var b := board([[wiz("war_magic", 14), Vector2i(5, 5)]], [["ogre", "enemy", Vector2i(6, 5)], ["ogre", "enemy", Vector2i(8, 5)], ["ogre", "enemy", Vector2i(10, 5)], ["ogre", "enemy", Vector2i(14, 5)]])
	var w: Dictionary = b[0]
	var ac: int = eng.eff_ac(w)
	var res: Dictionary = eng._attack_hit_defense(b[1], w, ac + 1, ac, 0, 5)
	check(not res.hit and "Arcane Deflection" in str(res.note), "Arcane Deflection turns a near miss")
	var hurt: Array = [b[1], b[2], b[3], b[4]].filter(func(o): return int(o.hp) < int(o.max_hp))
	check(hurt.size() == 3 and int(b[4].hp) == int(b[4].max_hp), "Deflecting Shroud: the three nearest enemies are struck")
	check(hurt.all(func(o): return int(o.max_hp) - int(o.hp) == 7), "half the wizard level in force damage (7)")
	b = board([[wiz("war_magic", 10), Vector2i(5, 5)]], [["ogre", "enemy", Vector2i(6, 5)]])
	ac = eng.eff_ac(b[0])
	eng._attack_hit_defense(b[1], b[0], ac + 1, ac, 0, 5)
	check(int(b[1].hp) == int(b[1].max_hp), "no shroud before 14th level")
	b = board([[wiz("war_magic", 14), Vector2i(5, 5)]], [["ogre", "enemy", Vector2i(6, 5)]])
	b[0].save_bonus["dex"] = 0
	# A failed save within 4 of the DC: Arcane Deflection (+4) and the shroud.
	var out: Dictionary = eng._save_helpers(b[0], "dex", 15, 12, 0, 0)
	check(out.ok and int(b[1].hp) == int(b[1].max_hp) - 7, "Deflecting Shroud also answers a deflected saving throw")

# ------------------------------------------------------------------ Order of Scribes

func _scribes() -> void:
	print("== order of scribes")
	var b := board([[wiz("scribes", 14), Vector2i(1, 1)]], [["ogre", "enemy", Vector2i(28, 1)], ["ogre", "enemy", Vector2i(6, 1)]])
	var w: Dictionary = b[0]
	var far: Dictionary = b[1]
	var near: Dictionary = b[2]
	beef(far, 2000)
	beef(near, 2000)
	give_turn(w)
	check(not eng.execute(w.id, "sp:fire_bolt", {"targets": [far.id], "slot": 0}), "the far ogre is out of Fire Bolt's range")
	check(eng.execute(w.id, "manifest_mind", {"cell": Vector2i(12, 1)}), "Manifest Mind appears within 60 ft")
	check(not eng.manifest_mind_of(w).is_empty() and eng.res_left(w, "manifest_mind") == 0, "the free use is spent")
	check(not eng.execute(w.id, "manifest_mind", {"cell": Vector2i(20, 1)}), "while it is out the actions are Move and Dismiss")
	var casts: int = eng.res_left(w, "mind_cast")
	check(casts == int(w.prof), "castings through the mind: proficiency bonus")
	give_turn(w)
	check(not eng.execute(w.id, "move_mind", {"cell": Vector2i(25, 1)}), "the mind moves 30 ft at most")
	check(eng.execute(w.id, "move_mind", {"cell": Vector2i(16, 1)}) and eng.manifest_mind_of(w).pos == Vector2i(16, 1), "Move Manifest Mind")
	var hp0: int = far.hp
	var tries := 0
	while int(far.hp) == hp0 and tries < 12:
		give_turn(w)
		check(eng.execute(w.id, "sp:fire_bolt", {"targets": [far.id], "slot": 0}) or tries > 0, "Fire Bolt reaches the far ogre through the mind")
		tries += 1
		w.resources.mind_cast.cur = casts - 1
	check(int(far.hp) < hp0, "...and burns it")
	check(w.pos == Vector2i(1, 1), "the scribe hasn't moved")
	check(eng.res_left(w, "mind_cast") == casts - 1, "one casting through the mind is used")
	give_turn(w)
	eng.execute(w.id, "sp:fire_bolt", {"targets": [near.id], "slot": 0})
	check(eng.res_left(w, "mind_cast") == casts - 1, "a spell that reaches from the scribe itself doesn't use the mind")
	give_turn(w)
	check(eng.execute(w.id, "sp:web", {"cell": far.pos, "slot": 2}) and eng.res_left(w, "mind_cast") == casts - 2, "an area spell out of the scribe's own range is aimed through the mind too")
	give_turn(w)
	eng.execute(w.id, "sp:fireball", {"cell": far.pos, "slot": 3})
	check(eng.res_left(w, "mind_cast") == casts - 2, "Fireball reaches that far by itself: no use of the mind")
	w.resources.mind_cast.cur = 0
	give_turn(w)
	check(not eng.execute(w.id, "sp:fire_bolt", {"targets": [far.id], "slot": 0}), "with no castings left the mind can't carry a spell")
	eng.execute(w.id, "dismiss_mind", {"targets": [w.id]})
	check(eng.manifest_mind_of(w).is_empty(), "Dismiss Manifest Mind")
	give_turn(w)
	var s1: int = int(w.slots_used[0])
	check(eng.execute(w.id, "manifest_mind", {"cell": Vector2i(4, 1)}) and int(w.slots_used[0]) == s1 + 1, "calling it again the same day costs a spell slot")
	# One with the Word.
	check(eng.skill_adv(w, "arcana"), "One with the Word: advantage on Arcana checks")
	w.hp = 10
	clear_log()
	var dealt: int = eng.apply_damage(w, [{"amount": 40, "type": "slashing"}], near, {"attack": true})
	check(dealt == 0 and int(w.hp) == 10, "One with the Word: the Manifest Mind takes the whole blow")
	check(eng.manifest_mind_of(w).is_empty() and eng.res_left(w, "one_with_the_word") == 0 and not eng.can_react(w), "the mind is gone, the reaction and the use are spent")
	var lost: Dictionary = w.get("word_lost", {})
	var levels := 0
	for sid in lost:
		levels += int(Data.spell(sid).level)
	check(not lost.is_empty() and levels >= 3 and levels <= 18 + 8, "3d6 levels of spells burn out of the book (%d levels: %s)" % [levels, str(lost.keys())])
	check(lost.keys().all(func(sid): return not sid in entry(w).spells) or lost.size() > 8, "unprepared spells burn first")
	w.word_lost["fireball"] = 2
	give_turn(w)
	var fa := action(w, "sp:fireball")
	check(not fa.get("enabled", true) and "Burned" in str(fa.get("reason", "")), "a burned spell can't be cast")
	eng.long_rest()
	check(int(w.get("word_lost", {}).get("fireball", 0)) == 1, "a long rest counts the days down")
	eng.long_rest()
	check(not w.get("word_lost", {}).has("fireball") and action(w, "sp:fireball").get("enabled", false), "...and the spell comes back")
	# Without the mind out, damage lands as usual.
	b = board([[wiz("scribes", 14), Vector2i(1, 1)]], [["ogre", "enemy", Vector2i(2, 1)]])
	b[0].hp = 10
	check(eng.apply_damage(b[0], [{"amount": 5, "type": "slashing"}], b[1], {"attack": true}) == 5, "no Manifest Mind, no One with the Word")

# ------------------------------------------------------------------ Chronurgy

func _chronurgy() -> void:
	print("== chronurgy")
	var b := board([[wiz("chronurgy", 14), Vector2i(5, 5)], [buddy(), Vector2i(6, 5)]], [["ogre", "enemy", Vector2i(10, 5)]])
	var w: Dictionary = b[0]
	var ally: Dictionary = b[1]
	var og: Dictionary = b[2]
	beef(og, 2000)
	give_turn(w)
	check(not action(w, "tog:abeyance").is_empty(), "Arcane Abeyance can be armed")
	eng.execute(w.id, "tog:abeyance", {})
	var s1: int = int(w.slots_used[0])
	var hp0: int = og.hp
	check(eng.execute(w.id, "sp:magic_missile", {"targets": [og.id], "slot": 1}), "Magic Missile is cast into a bead")
	var beads: Array = w.effects.filter(func(e): return e.get("tag", "") == "abeyance_bead")
	check(int(og.hp) == hp0 and beads.size() == 1 and int(w.slots_used[0]) == s1 + 1, "the spell does nothing yet; the slot is spent; the wizard holds a bead")
	check(eng.res_left(w, "arcane_abeyance") == 0 and action(w, "tog:abeyance").is_empty(), "once per short rest")
	if beads.size() == 1:
		var eid := str(beads[0].eid)
		check(not action(w, "bead:" + eid).is_empty(), "the holder can release it")
		check(eng.execute(w.id, "bead_give:" + eid, {"targets": [ally.id]}), "the bead is handed to a friend")
		check(ally.effects.any(func(e): return str(e.get("eid", "")) == eid) and not w.effects.any(func(e): return str(e.get("eid", "")) == eid), "the friend holds it now")
		give_turn(ally)
		var ra := action(ally, "bead:" + eid)
		check(ra.get("enabled", false) and int(ra.get("dc", 0)) == int(entry(w).dc) and str(ra.cost) == "action", "a fighter can release it, with the chronurgist's save DC")
		check(eng.execute(ally.id, "bead:" + eid, {"targets": [og.id], "slot": 1}), "the fighter crushes the bead")
		check(int(og.hp) < hp0 and not ally.effects.any(func(e): return e.get("tag", "") == "abeyance_bead"), "the Magic Missile strikes and the bead is gone")
		check(int(ally.turn.get("action", 1)) == 0, "releasing it took the fighter's action")
	# A 5th-level slot is too much for a bead.
	b = board([[wiz("chronurgy", 14), Vector2i(5, 5)]], [["ogre", "enemy", Vector2i(10, 5)]])
	beef(b[1], 2000)
	give_turn(b[0])
	eng.execute(b[0].id, "tog:abeyance", {})
	eng.execute(b[0].id, "sp:magic_missile", {"targets": [b[1].id], "slot": 5})
	check(int(b[1].hp) < 2000 and eng.res_left(b[0], "arcane_abeyance") == 1, "a spell cast with a 5th-level slot isn't frozen")
	# Convergent Future: an ally's failed save.
	b = board([[wiz("chronurgy", 14), Vector2i(5, 5)], [buddy(), Vector2i(6, 5)]], [["ogre", "enemy", Vector2i(10, 5)]])
	w = b[0]
	ally = b[1]
	w.resources.chronal_shift.cur = 0
	ally.hp = 5
	fail_saves(ally)
	check(eng.saving_throw(ally, "dex", 15, b[2], {}), "Convergent Future: a badly hurt ally's failed save succeeds")
	check(eng.exhaustion(w) == 1 and not eng.can_react(w), "the chronurgist gains a level of exhaustion and spends the reaction")
	give_turn(w)
	check(not eng.saving_throw(ally, "dex", 15, b[2], {}), "an automatic chronurgist doesn't pile up exhaustion")
	# ...an enemy's successful save against the chronurgist's spell.
	b = board([[wiz("chronurgy", 14), Vector2i(5, 5)]], [["ogre", "enemy", Vector2i(10, 5)]])
	w = b[0]
	w.resources.chronal_shift.cur = 0
	pass_saves(b[1])
	check(not eng.saving_throw(b[1], "wis", 15, w, {"spell": true}), "Convergent Future: an enemy's save against the chronurgist's spell fails")
	check(eng.exhaustion(w) == 1, "at the price of exhaustion")
	# ...an enemy's hit on a friend close to death.
	b = board([[wiz("chronurgy", 14), Vector2i(5, 5)], [buddy(), Vector2i(6, 5)]], [["ogre", "enemy", Vector2i(7, 5)]])
	w = b[0]
	ally = b[1]
	w.resources.chronal_shift.cur = 0
	ally.hp = 3
	var ac: int = eng.eff_ac(ally)
	var res: Dictionary = eng._attack_hit_defense(b[2], ally, ac + 6, ac, 0, 5)
	check(not res.hit and "Convergent Future" in str(res.note) and eng.exhaustion(w) == 1, "Convergent Future: a hit on a dying friend becomes a miss")
	ally.hp = ally.max_hp
	give_turn(w)
	w.effects = w.effects.filter(func(e): return not e.get("exhaustion", false))
	res = eng._attack_hit_defense(b[2], ally, ac + 6, ac, 0, 5)
	check(res.hit and eng.exhaustion(w) == 0, "a healthy friend is left to take the hit")
	# A 13th-level chronurgist has none of it.
	b = board([[wiz("chronurgy", 13), Vector2i(5, 5)], [buddy(), Vector2i(6, 5)]], [["ogre", "enemy", Vector2i(10, 5)]])
	b[0].resources.chronal_shift.cur = 0
	b[1].hp = 5
	fail_saves(b[1])
	check(not eng.saving_throw(b[1], "dex", 15, b[2], {}), "no Convergent Future before 14th level")

# ------------------------------------------------------------------ Graviturgy

func _graviturgy() -> void:
	print("== graviturgy")
	var b := board([[wiz("graviturgy", 14), Vector2i(5, 5)], [buddy(), Vector2i(5, 7)]], [["ogre", "enemy", Vector2i(6, 5)]])
	var w: Dictionary = b[0]
	var og: Dictionary = b[2]
	beef(og, 2000)
	fail_saves(og)
	give_turn(w)
	check(str(action(w, "tog:gravity_well").get("value_text", "")) == "push", "Gravity Well pushes by default")
	eng.execute(w.id, "sp:poison_spray", {"targets": [og.id], "slot": 0})
	check(eng.dist(w, og) == 10, "Gravity Well: the creature is pushed 5 ft away (%d ft)" % eng.dist(w, og))
	eng.execute(w.id, "tog:gravity_well", {})
	check(str(action(w, "tog:gravity_well").value_text) == "pull", "the setting cycles to pull")
	give_turn(w)
	eng.execute(w.id, "sp:poison_spray", {"targets": [og.id], "slot": 0})
	check(eng.dist(w, og) == 5, "...pulled 5 ft closer")
	eng.execute(w.id, "tog:gravity_well", {})
	check(str(action(w, "tog:gravity_well").value_text) == "off", "...and to off")
	give_turn(w)
	var at: Vector2i = og.pos
	eng.execute(w.id, "sp:poison_spray", {"targets": [og.id], "slot": 0})
	check(og.pos == at, "switched off, nothing moves")
	eng.execute(w.id, "tog:gravity_well", {})
	pass_saves(og)
	give_turn(w)
	eng.execute(w.id, "sp:poison_spray", {"targets": [og.id], "slot": 0})
	check(og.pos == at, "a creature that saves isn't moved")
	# Event Horizon.
	fail_saves(og)
	give_turn(w)
	var slots: Array = w.slots_used.duplicate()
	check(eng.execute(w.id, "event_horizon", {"targets": [w.id]}), "Event Horizon is raised")
	check(eng.has_tag(w, "event_horizon") and str(w.conc.get("spell", "")) == "event_horizon" and w.slots_used == slots and eng.res_left(w, "event_horizon") == 0, "concentration, the free use spent")
	var hp0: int = og.hp
	give_turn(og)
	check(int(og.hp) < hp0 and eng.eff_speed(og) == 0, "a creature that fails the save is hurt and can't move")
	pass_saves(og)
	hp0 = og.hp
	give_turn(og)
	check(int(og.hp) < hp0 and eng.eff_speed(og) > 0 and eng.eff_speed(og) < int(og.speed) / 2, "one that saves takes half and crawls (speed %d)" % eng.eff_speed(og))
	var bhp: int = b[1].hp
	give_turn(b[1])
	check(int(b[1].hp) == bhp, "friends aren't caught in it")
	eng.end_concentration(w, true)
	check(not eng.has_tag(w, "event_horizon"), "it ends with the concentration")
	hp0 = og.hp
	give_turn(og)
	check(int(og.hp) == hp0 and eng.eff_speed(og) == int(og.speed), "and then the ogre moves freely")
	give_turn(w)
	var l3: int = int(w.slots_used[2])
	check(eng.execute(w.id, "event_horizon", {"targets": [w.id]}) and int(w.slots_used[2]) == l3 + 1, "a second use costs a 3rd-level slot")

# ------------------------------------------------------------------ a player is asked first

func _asking() -> void:
	print("== asking the player")
	# Instinctive Charm.
	var b := board([[wiz("enchantment", 10), Vector2i(5, 5)]], [["ogre", "enemy", Vector2i(6, 5)], ["goblin", "enemy", Vector2i(7, 5)]])
	var w: Dictionary = b[0]
	var og: Dictionary = b[1]
	fail_saves(og)
	eng.fix_ask = true
	eng.roll_attack(og, w, og.attacks[0], {})
	check(str(eng.fix_wait.get("key", "")) == "instinctive_charm" and str(eng.fix_wait.get("cid", "")) == str(w.id), "a player's enchanter is asked about Instinctive Charm")
	check("Goblin" in str(eng.fix_wait.get("detail", "")) and eng.can_react(w), "the question names where the attack would go; nothing is spent yet")
	eng.fix_wait = {}
	eng.fix_n = 0
	eng.fix_answers = [false]
	var res: Dictionary = eng.roll_attack(og, w, og.attacks[0], {})
	check(str(res.target.id) == str(w.id) and eng.can_react(w) and eng.fix_wait.is_empty(), "no: the attack comes through and the reaction is kept")
	eng.fix_n = 0
	eng.fix_answers = [true]
	res = eng.roll_attack(og, w, og.attacks[0], {})
	check(str(res.target.id) == str(b[2].id) and not eng.can_react(w), "yes: the attack turns on the goblin")
	check("instinctive_charm" in EngineBase.fix_owned(w), "the setting menu lists Instinctive Charm")
	# One with the Word.
	b = board([[wiz("scribes", 14), Vector2i(1, 1)]], [["ogre", "enemy", Vector2i(2, 1)]])
	w = b[0]
	give_turn(w)
	eng.execute(w.id, "manifest_mind", {"cell": Vector2i(4, 1)})
	eng.fix_ask = true
	eng.fix_answers = []
	eng.fix_n = 0
	eng.apply_damage(w, [{"amount": 3, "type": "slashing"}], b[1], {"attack": true})
	check(str(eng.fix_wait.get("key", "")) == "one_with_the_word" and eng.res_left(w, "one_with_the_word") == 1, "a player's scribe is asked about One with the Word, even for a scratch")
	eng.fix_wait = {}
	eng.fix_n = 0
	eng.fix_answers = [true]
	var hp0: int = w.hp
	check(eng.apply_damage(w, [{"amount": 3, "type": "slashing"}], b[1], {"attack": true}) == 0 and int(w.hp) == hp0 and w.has("word_lost"), "yes: no damage, and the book pays")
	check("one_with_the_word" in EngineBase.fix_owned(w), "the setting menu lists One with the Word")
	# Convergent Future.
	b = board([[wiz("chronurgy", 14), Vector2i(5, 5)], [buddy(), Vector2i(6, 5)]], [["ogre", "enemy", Vector2i(10, 5)]])
	w = b[0]
	w.resources.chronal_shift.cur = 0
	b[1].ai = true   # the friend's own abilities don't ask; only the chronurgist's player is asked
	fail_saves(b[1])
	eng.fix_ask = true
	eng.fix_answers = []
	eng.fix_n = 0
	eng.saving_throw(b[1], "dex", 15, b[2], {})
	check(str(eng.fix_wait.get("key", "")) == "convergent_future" and str(eng.fix_wait.get("cid", "")) == str(w.id), "a player's chronurgist is asked about Convergent Future on a healthy friend's failed save")
	check("exhaustion" in str(eng.fix_wait.get("detail", "")) and eng.exhaustion(w) == 0, "the question warns about the exhaustion")
	eng.fix_wait = {}
	eng.fix_n = 0
	eng.fix_answers = [true]
	check(eng.saving_throw(b[1], "dex", 15, b[2], {}) and eng.exhaustion(w) == 1, "yes: the save succeeds and the chronurgist is exhausted")
	check("convergent_future" in EngineBase.fix_owned(w), "the setting menu lists Convergent Future")
	eng.fix_ask = false

# ------------------------------------------------------------------ AI fights

func _brawl() -> void:
	print("== brawl")
	var finished := 0
	var fights := 0
	var subs: Array = ["evocation", "abjuration", "divination", "necromancy", "conjuration", "enchantment", "illusion", "transmutation", "bladesinging", "war_magic", "scribes", "chronurgy", "graviturgy"]
	for lv in [6, 10, 14, 20]:
		for half in 2:
			var st = EngineBase.new_state(26, 16)
			eng = CombatEngine.new(st)
			var ai = CombatAI.new(eng)
			var k := 0
			for sub in subs.slice(half * 7, half * 7 + 7):
				var c = CombatantFactory.from_character(eng.new_id("p"), wiz(sub, lv), 1)
				c.pos = Vector2i(1 + (k % 3) * 2, 1 + (k / 3) * 3)
				c.ai = true
				st.combatants[c.id] = c
				k += 1
			var foes: Array = ["orc", "ogre", "zombie", "bandit", "orc", "skeleton"] if lv < 14 else ["young_red_dragon", "ogre", "mage", "wight", "ogre", "wraith"]
			for j in foes.size():
				if Data.monsters.has(foes[j]):
					var m = CombatantFactory.from_monster(eng.new_id("m"), foes[j])
					m.pos = Vector2i(19 + (j % 2) * 2, 1 + j * 2)
					m.team = "enemy"
					m.ai = true
					st.combatants[m.id] = m
			eng.start_combat()
			fights += 1
			var steps := 0
			while eng.s.in_combat and steps < 900:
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
				print("  brawl at level %d (group %d) still running after %d turns" % [lv, half, steps])
	check(finished == fights, "AI brawls finish (%d/%d)" % [finished, fights])
