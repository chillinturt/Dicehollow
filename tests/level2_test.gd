extends Node
## Level-2 audit: the 2nd-level class and subclass features that were missing or text only now work.
## Run: Godot --headless --path . res://tests/level2_test.tscn   (exit code 1 on failure)

var eng: CombatEngine
var fails := 0
var passes := 0

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)

func pc(cls: String, level := 2, subclass := "", extra := {}, race := "human") -> Dictionary:
	var ch = Rules.new_character()
	ch.merge({"name": "Test", "race": race, "subrace": "", "background": "sage",
		"base_scores": {"str": 10, "dex": 14, "con": 14, "int": 16, "wis": 16, "cha": 16},
		"classes": [{"id": cls, "level": level, "subclass": subclass}],
		"equipment": {"armor": "", "shield": false, "weapons": ["dagger"]}}, true)
	ch.merge(extra, true)
	var q := {}
	for fid in EngineBase.FIX_NAMES:
		q[fid] = true
	ch["auto_fix"] = q
	return ch

func board(pcs: Array, mons: Array) -> Array:
	var st = EngineBase.new_state(24, 14)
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
	eng.start_combat()
	return out

func give_turn(c: Dictionary) -> void:
	eng.s.turn = eng.s.order.find(c.id)
	eng.begin_turn(c)

func action(c: Dictionary, aid: String) -> Dictionary:
	for a in eng.get_actions(c):
		if a.id == aid:
			return a
	return {}

func log_text(e: EngineBase) -> String:
	return "\n".join(e.s.get("log", []).map(func(l): return str(l)))

func _ready() -> void:
	_scribes()
	_wizard_schools()
	_druids()
	_sorcerer_warlock_artificer()
	_tasha_optional()
	print("level2_test: %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ================================================================ Order of Scribes

func _scribes() -> void:
	print("== order of scribes")
	var scribe := pc("wizard", 2, "scribes")
	var plain := pc("wizard", 2, "")
	var evoker := pc("wizard", 2, "evocation")
	check(Crafting.has_wizardly_quill(scribe), "a 2nd-level Order of Scribes wizard has the Wizardly Quill")
	check(not Crafting.has_wizardly_quill(pc("wizard", 1, "scribes")), "not before 2nd level")
	check(Inventory.copy_rounds(scribe, "magic_missile") == 2 * GameCalendar.MINUTE, "the Quill copies a 1st-level spell in 2 minutes")
	check(Inventory.copy_rounds(scribe, "fireball") == 6 * GameCalendar.MINUTE, "and a 3rd-level one in 6")
	check(Inventory.copy_rounds(plain, "magic_missile") == 2 * GameCalendar.HOUR, "without it, 2 hours per level")
	check(Inventory.copy_rounds(evoker, "magic_missile") == GameCalendar.HOUR, "School Savant halves it for the wizard's school")
	check(Inventory.copy_rounds(evoker, "shield") == 2 * GameCalendar.HOUR, "but not for another school")
	check(Inventory.copy_label(scribe, "magic_missile") == "2 minutes, 50 gp", "the copy button says so (%s)" % Inventory.copy_label(scribe, "magic_missile"))
	check("2 minutes per level" in Inventory.describe({"id": "spellbook", "book": ["sleep"]}), "a found book mentions the Quill")
	# In play, copying moves the clock on.
	Session.start_offline("DM", 24, 14)
	Session.auto_monsters = false
	var sid: String = Session.add_character(pc("wizard", 3, "scribes", {"spells": {"wizard": ["fire_bolt", "magic_missile"]}, "spellbook": ["magic_missile", "shield"]}), 1, Vector2i(3, 3))
	var c: Dictionary = Session.engine.C(sid)
	c.coins = {"gp": 500}
	Session.request({"type": "dm_give", "cids": [sid], "id": "spellbook", "book": ["sleep", "misty_step"], "owner": "Morgrave"})
	var bk: Array = Inventory.list(c).filter(func(x): return x.get("book", null) is Array)
	var clock0 := int(Session.state.get("clock", 0))
	Session.request({"type": "inv", "cid": sid, "op": "copy", "uid": str(bk[0].uid) if not bk.is_empty() else "", "spell": "misty_step"})
	check("misty_step" in Rules.wizard_spellbook(Session.sheets[sid]), "the scribe copies Misty Step from a found book")
	check(int(Session.state.get("clock", 0)) - clock0 == 4 * GameCalendar.MINUTE, "and 4 minutes pass (%d rounds)" % (int(Session.state.get("clock", 0)) - clock0))
	check("4 minutes with the Wizardly Quill" in log_text(Session.engine), "the log says it took 4 minutes with the Quill")
	var wid: String = Session.add_character(pc("wizard", 3, "", {"name": "Plain", "spells": {"wizard": ["fire_bolt"]}, "spellbook": ["magic_missile"]}), 1, Vector2i(5, 3))
	var w: Dictionary = Session.engine.C(wid)
	w.coins = {"gp": 500}
	Session.request({"type": "dm_give", "cids": [wid], "id": "spellbook", "book": ["sleep"], "owner": "Morgrave"})
	var bk2: Array = Inventory.list(w).filter(func(x): return x.get("book", null) is Array)
	clock0 = int(Session.state.get("clock", 0))
	Session.request({"type": "inv", "cid": wid, "op": "copy", "uid": str(bk2[0].uid) if not bk2.is_empty() else "", "spell": "sleep"})
	check(int(Session.state.get("clock", 0)) - clock0 == 2 * GameCalendar.HOUR, "another wizard's copy takes 2 hours of game time")
	# A raid due before the ink is dry: no copying.
	GameCalendar.ensure(Session.state)
	Session.state.cal.events = true
	var due: int = GameCalendar.due_within(Session.state, GameCalendar.DAY * 10)
	if due > GameCalendar.HOUR:
		Session.engine.pass_time(due - GameCalendar.HOUR)
		Session.request({"type": "dm_give", "cids": [wid], "id": "spellbook", "book": ["detect_magic"], "owner": "Morgrave"})
		var bk3: Array = Inventory.list(w).filter(func(x): return x.get("book", null) is Array and "detect_magic" in x.book)
		Session.request({"type": "inv", "cid": wid, "op": "copy", "uid": str(bk3[0].uid) if not bk3.is_empty() else "", "spell": "detect_magic"})
		check(not "detect_magic" in Rules.wizard_spellbook(Session.sheets[wid]), "copying is refused when a raid will come before it's done")
	# Awakened Spellbook: a slot spell takes a damage type from another spell of the slot's level in the book.
	var aw := pc("wizard", 2, "scribes", {"spells": {"wizard": ["magic_missile", "burning_hands"]}, "spellbook": ["magic_missile", "burning_hands"]})
	var b := board([[aw, Vector2i(2, 2)]], [["goblin", "enemy", Vector2i(5, 2)]])
	var wz: Dictionary = b[0]
	var gob: Dictionary = b[1]
	give_turn(wz)
	check(wz.resources.has("awakened_ritual"), "the scribe has a quick ritual a day")
	gob.hp = 200
	gob.max_hp = 200
	eng.s.log = []
	check(eng.execute(wz.id, "sp:magic_missile", {"targets": [gob.id], "slot": 1, "opts": {"dtype": "fire"}}), "Magic Missile is cast with the damage type swapped")
	check("fire" in log_text(eng), "and it deals fire damage")

# ================================================================ other wizard schools

func _wizard_schools() -> void:
	print("== wizard schools")
	# Bladesinging: Training in War and Song.
	var bs := Rules.derive(pc("wizard", 2, "bladesinging"))
	check("light" in bs.armor_prof, "a Bladesinger has light armor")
	check("rapier" in bs.weapon_prof, "and a rapier by default")
	check(not "scimitar" in bs.weapon_prof and not "longsword" in bs.weapon_prof, "only the one chosen weapon (TCoE)")
	check("performance" in bs.skill_prof, "and Performance")
	var bs2 := Rules.derive(pc("wizard", 2, "bladesinging", {"choices": {"bladesong_weapon": "longsword"}}))
	check("longsword" in bs2.weapon_prof and not "rapier" in bs2.weapon_prof, "a chosen longsword replaces the rapier")
	var bs3 := Rules.derive(pc("wizard", 2, "bladesinging", {"choices": {"bladesong_weapon": "greatsword"}}))
	check(not "greatsword" in bs3.weapon_prof, "a two-handed weapon can't be the choice")
	check(not "performance" in Rules.derive(pc("wizard", 2, "evocation")).skill_prof, "other wizards don't get Performance")
	check(Progression.feature_choices(["training_in_war_and_song"]).any(func(fc): return fc.key == "bladesong_weapon"), "the level-up wizard asks for the weapon")
	# Bladesong: not with a shield, ends with one; advantage on Acrobatics.
	var b := board([[pc("wizard", 2, "bladesinging"), Vector2i(2, 2)], [pc("wizard", 2, "bladesinging", {"equipment": {"armor": "", "shield": true, "weapons": ["dagger"]}}), Vector2i(4, 4)]], [["goblin", "enemy", Vector2i(9, 2)]])
	var blade: Dictionary = b[0]
	var shielded: Dictionary = b[1]
	give_turn(blade)
	check(action(blade, "bladesong").get("enabled", true), "Bladesong can start")
	check(eng.execute(blade.id, "bladesong", {}), "Bladesong starts")
	check(eng.skill_adv(blade, "acrobatics"), "Bladesong gives advantage on Acrobatics")
	blade.has_shield = true
	eng.check_bladesong(blade)
	check(not eng.has_tag(blade, "bladesong"), "and ends when a shield goes on")
	give_turn(shielded)
	check(not action(shielded, "bladesong").get("enabled", true), "Bladesong can't start with a shield (%s)" % str(action(shielded, "bladesong").get("reason", "")))
	# Illusion: Improved Minor Illusion.
	var ill := Rules.derive(pc("wizard", 2, "illusion"))
	var we := {}
	for e in ill.casting:
		if e["class"] == "wizard":
			we = e
	check("minor_illusion" in we.get("spells", []) and "minor_illusion" in we.get("bonus_spells", []), "an Illusionist knows Minor Illusion for free")
	# Graviturgy: Adjust Density.
	var g := board([[pc("wizard", 2, "graviturgy"), Vector2i(2, 2)], [pc("fighter", 2), Vector2i(3, 3)]], [["goblin", "enemy", Vector2i(6, 2)], ["ogre", "enemy", Vector2i(9, 9)]])
	var grav: Dictionary = g[0]
	var ally: Dictionary = g[1]
	var gob: Dictionary = g[2]
	give_turn(grav)
	var ad := action(grav, "adjust_density")
	check(not ad.is_empty() and ad.get("choices", []).size() == 2, "a Graviturgist has Adjust Density, lighter or heavier")
	check(eng.execute(grav.id, "adjust_density", {"targets": [ally.id], "opts": {"density": "halve"}}), "Adjust Density lightens an ally")
	check(str(grav.conc.get("spell", "")) == "adjust_density", "it takes concentration")
	check(eng.mod_sum(ally, "speed") == 10.0, "the ally is 10 ft faster")
	var r := eng.ability_check(ally, {"skill": "athletics", "log": false})
	check(r.why.any(func(x): return "STR: dis" in str(x)), "and has disadvantage on Strength checks")
	give_turn(grav)
	check(eng.execute(grav.id, "adjust_density", {"targets": [gob.id], "opts": {"density": "double"}}), "then makes a goblin heavier")
	check(eng.mod_sum(ally, "speed") == 0.0, "the first effect ends with the concentration")
	check(eng.mod_sum(gob, "speed") == -10.0, "the goblin is 10 ft slower")
	eng.end_concentration(grav)
	check(eng.mod_sum(gob, "speed") == 0.0, "until concentration ends")

# ================================================================ druid circles

func druid_entry(st: Dictionary) -> Dictionary:
	for e in st.casting:
		if e["class"] == "druid":
			return e
	return {}

func _druids() -> void:
	print("== druid circles")
	# Land: a bonus cantrip, the land's circle spells, Natural Recovery.
	var base_c := int(Rules.spell_counts(pc("druid", 2, "moon"), {"id": "druid", "level": 2, "subclass": "moon"}, {"wis": 16}).cantrips)
	var land_c := int(Rules.spell_counts(pc("druid", 2, "land"), {"id": "druid", "level": 2, "subclass": "land"}, {"wis": 16}).cantrips)
	check(land_c == base_c + 1, "a Circle of the Land druid learns one more cantrip (%d vs %d)" % [land_c, base_c])
	check(Progression.feature_choices(["natural_recovery"]).any(func(fc): return fc.key == "land_type"), "the land is chosen with the circle")
	var l3 := druid_entry(Rules.derive(pc("druid", 3, "land", {"choices": {"land_type": "coast"}})))
	check("misty_step" in l3.get("bonus_spells", []) and "mirror_image" in l3.get("spells", []), "a 3rd-level coast druid has Misty Step and Mirror Image prepared")
	check(not "hold_person" in l3.get("spells", []), "and not another land's spells")
	check(not "misty_step" in druid_entry(Rules.derive(pc("druid", 2, "land", {"choices": {"land_type": "coast"}}))).get("bonus_spells", []), "circle spells start at 3rd level")
	var b := board([[pc("druid", 4, "land"), Vector2i(2, 2)]], [])
	var dr: Dictionary = b[0]
	eng.end_combat()
	eng.s.in_combat = false
	dr.slots_used[0] = 2
	dr.slots_used[1] = 1
	check(action(dr, "nature_rec_1").is_empty(), "no Natural Recovery before a short rest")
	eng.short_rest()
	check(int(dr.get("nature_budget", 0)) == 2, "after a short rest, a 4th-level druid may recover 2 levels of slots")
	check(eng.execute(dr.id, "nature_rec_2", {}), "the druid regains a level 2 slot")
	check(int(dr.slots_used[1]) == 0 and eng.res_left(dr, "natural_recovery") == 0, "the slot is back and the daily use is spent")
	check(action(dr, "nature_rec_1").is_empty(), "and the budget is used up")
	eng.short_rest()
	check(int(dr.get("nature_budget", 0)) == 0, "a second short rest that day gives nothing")
	# Moon: a slot heals in beast form.
	b = board([[pc("druid", 2, "moon"), Vector2i(2, 2)]], [["goblin", "enemy", Vector2i(9, 9)]])
	var moon: Dictionary = b[0]
	give_turn(moon)
	check(action(moon, "moon_heal").is_empty(), "no Combat Wild Shape healing outside beast form")
	check(eng.execute(moon.id, "wild_shape", {"opts": {"form": "wolf"}}), "the Moon druid becomes a wolf")
	give_turn(moon)
	var mh := action(moon, "moon_heal")
	check(not mh.is_empty() and mh.get("enabled", false), "in beast form, a slot can heal")
	moon.hp = 1
	var used0 := int(moon.slots_used[0])
	check(eng.execute(moon.id, "moon_heal", {"opts": {"slot_level": "1"}}), "Combat Wild Shape heals")
	check(moon.hp > 1 and int(moon.slots_used[0]) == used0 + 1, "for a level 1 slot (hp %d)" % moon.hp)
	# Stars: Star Map.
	var stars := Rules.derive(pc("druid", 2, "stars"))
	var se := druid_entry(stars)
	check("guidance" in se.get("bonus_spells", []) and "guiding_bolt" in se.get("bonus_spells", []), "a Circle of Stars druid knows Guidance and has Guiding Bolt prepared")
	check(int(stars.resources.get("innate_guiding_bolt", {}).get("max", 0)) == 2, "and casts Guiding Bolt free twice per long rest (PB)")
	b = board([[pc("druid", 2, "stars"), Vector2i(2, 2)]], [["ogre", "enemy", Vector2i(6, 2)]])
	var st: Dictionary = b[0]
	var ogre: Dictionary = b[1]
	give_turn(st)
	var free_gb := action(st, "spf:guiding_bolt")
	check(not free_gb.is_empty() and free_gb.get("enabled", false), "the free Guiding Bolt is its own action")
	var slots0 := int(st.slots_used[0])
	check(eng.execute(st.id, "spf:guiding_bolt", {"targets": [ogre.id], "slot": 1}), "cast it")
	check(int(st.slots_used[0]) == slots0 and eng.res_left(st, "innate_guiding_bolt") == 1, "without a slot (one free use left)")
	# Wildfire: the spirit.
	b = board([[pc("druid", 2, "wildfire"), Vector2i(2, 2)], [pc("fighter", 2), Vector2i(3, 2)]], [["goblin", "enemy", Vector2i(7, 3)], ["goblin", "enemy", Vector2i(12, 12)]])
	var wf: Dictionary = b[0]
	var pal: Dictionary = b[1]
	var g1: Dictionary = b[2]
	g1.hp = 100
	g1.max_hp = 100
	give_turn(wf)
	var sw := action(wf, "summon_wildfire_spirit")
	check(not sw.is_empty() and sw.get("enabled", false), "a Circle of Wildfire druid can summon the spirit")
	var ws0 := eng.res_left(wf, "wild_shape")
	check(eng.execute(wf.id, "summon_wildfire_spirit", {"cell": Vector2i(6, 3)}), "the spirit is summoned")
	var spirits: Array = eng.all_combatants().filter(func(o): return o.get("wildfire", false) and eng.alive(o))
	check(spirits.size() == 1, "one wildfire spirit is on the board")
	check(eng.res_left(wf, "wild_shape") == ws0 - 1, "for a use of Wild Shape")
	var spirit: Dictionary = spirits[0] if not spirits.is_empty() else {}
	check(int(spirit.get("max_hp", 0)) == 15 and int(spirit.get("ac", 0)) == 13, "HP 5 + 5 x level, AC 13")
	check(spirit.get("summoner", "") == wf.id and spirit.get("team", "") == wf.team, "on the druid's side")
	check(eng.s.order.find(spirit.get("id", "")) == eng.s.order.find(wf.id) + 1, "acting right after the druid")
	var flame := {}
	for a in eng.get_actions(spirit):
		if str(a.get("name", "")) == "Flame Seed":
			flame = a
	check(not flame.is_empty(), "it has Flame Seed")
	check(not action(spirit, "mt:fiery_teleport").is_empty(), "and Fiery Teleportation")
	give_turn(spirit)
	spirit.pos = Vector2i(4, 2)
	eng.s.log = []
	check(eng.execute(spirit.id, "mt:fiery_teleport", {"cell": Vector2i(4, 5)}), "the spirit teleports")
	check(spirit.pos == Vector2i(4, 5) and eng.cheb(pal.pos, spirit.pos) <= 1, "taking the ally beside it along")
	check(not eng.execute(spirit.id, "mt:fiery_teleport", {"cell": Vector2i(20, 12)}), "not beyond 15 ft")
	give_turn(wf)
	wf.resources.wild_shape.cur = 1
	check(eng.execute(wf.id, "summon_wildfire_spirit", {"cell": Vector2i(2, 5)}), "summoning again")
	check(eng.all_combatants().filter(func(o): return o.get("wildfire", false) and eng.alive(o)).size() == 1, "replaces the first spirit")

# ================================================================ sorcerer, warlock, artificer

func _sorcerer_warlock_artificer() -> void:
	print("== sorcerer, warlock, artificer")
	# Font of Magic: a slot becomes sorcery points.
	var b := board([[pc("sorcerer", 2, "draconic"), Vector2i(2, 2)]], [["goblin", "enemy", Vector2i(9, 9)]])
	var so: Dictionary = b[0]
	give_turn(so)
	check(not action(so, "fos_1").is_empty() and not action(so, "fos_1").get("enabled", true), "with full sorcery points, a slot can't be turned into more")
	so.resources.sorcery_points.cur = 0
	var fos := action(so, "fos_1")
	check(fos.get("enabled", false), "a sorcerer can turn a level 1 slot into sorcery points")
	var used0 := int(so.slots_used[0])
	check(eng.execute(so.id, "fos_1", {}), "converting")
	check(int(so.resources.sorcery_points.cur) == 1 and int(so.slots_used[0]) == used0 + 1, "spends the slot for 1 point")
	check(int(so.turn.bonus) == 0, "as a bonus action")
	# Warlock invocations at 2nd level.
	var opts: Dictionary = {}
	for row in Progression.option_limits(pc("warlock", 2, "fiend", {"spells": {"warlock": ["eldritch_blast", "minor_illusion", "hex", "armor_of_agathys"]}})):
		if row.key == "invocations":
			opts = row.options
	var wl := pc("warlock", 2, "fiend", {"spells": {"warlock": ["eldritch_blast", "minor_illusion", "hex", "armor_of_agathys"]}})
	var no_eb := pc("warlock", 2, "fiend", {"spells": {"warlock": ["chill_touch", "minor_illusion", "hex", "armor_of_agathys"]}})
	check(Progression.invocation_unmet("agonizing_blast", 2, "", Progression.knows_eldritch_blast(wl)) == "", "Agonizing Blast with Eldritch Blast known")
	check(Progression.invocation_unmet("agonizing_blast", 2, "", Progression.knows_eldritch_blast(no_eb)) != "", "but not without it")
	for k in ["fiendish_vigor", "thief_of_five_fates", "beguiling_influence", "misty_visions", "mask_of_many_faces", "eldritch_sight", "beast_speech", "lance_of_lethargy", "eyes_of_the_rune_keeper", "gaze_of_two_minds"]:
		check(Data.INVOCATIONS.has(k) and Progression.invocation_unmet(k, 2, "") == "", "%s can be taken at 2nd level" % k)
	var inv_ch := pc("warlock", 2, "fiend", {"spells": {"warlock": ["eldritch_blast", "minor_illusion", "hex", "armor_of_agathys"]}, "invocations": ["fiendish_vigor", "thief_of_five_fates", "beguiling_influence"]})
	var ist := Rules.derive(inv_ch)
	check("deception" in ist.skill_prof and "persuasion" in ist.skill_prof, "Beguiling Influence: Deception and Persuasion")
	check(ist.resources.has("thief_of_five_fates"), "Thief of Five Fates: once per long rest")
	b = board([[inv_ch, Vector2i(2, 2)], [pc("warlock", 2, "fiend", {"spells": {"warlock": ["eldritch_blast", "minor_illusion", "hex", "armor_of_agathys"]}, "invocations": ["agonizing_blast", "lance_of_lethargy"], "name": "Lance"}), Vector2i(2, 6)]], [["ogre", "enemy", Vector2i(6, 2)], ["ogre", "enemy", Vector2i(6, 6)]])
	var w1: Dictionary = b[0]
	var w2: Dictionary = b[1]
	var o1: Dictionary = b[2]
	var o2: Dictionary = b[3]
	give_turn(w1)
	var fv := action(w1, "sp:false_life")
	check(not fv.is_empty() and fv.get("slots", [1]) == [0], "Fiendish Vigor: False Life at will, no slot")
	var bane := action(w1, "sp:bane")
	check(not bane.is_empty() and bane.get("enabled", false), "Thief of Five Fates: Bane is castable")
	check(eng.execute(w1.id, "sp:bane", {"targets": [o1.id], "slot": 1}), "cast Bane")
	check(eng.res_left(w1, "thief_of_five_fates") == 0, "the once-a-day use is spent")
	eng.end_concentration(w1)
	w1.pact_used = 0
	check(not action(w1, "sp:bane").get("enabled", true), "and Bane can't be cast again until a long rest")
	give_turn(w2)
	o2.hp = 300
	o2.max_hp = 300
	var hit := false
	for i in 12:
		w2.turn.action = 1
		eng.s.turn_serial = int(eng.s.get("turn_serial", 0)) + 1
		eng.execute(w2.id, "sp:eldritch_blast", {"targets": [o2.id]})
		if o2.effects.any(func(e): return e.get("tag", "") == "lethargy"):
			hit = true
			break
	check(hit, "Lance of Lethargy slows a creature an Eldritch Blast hits")
	check(eng.mod_sum(o2, "speed") == -10.0, "by 10 ft")
	# Artificer infusions.
	var art := pc("artificer", 2)
	var aopts := {}
	for row in Progression.option_limits(art):
		if row.key == "infusions":
			aopts = row
	check(int(aopts.get("limit", 0)) == 4 and not aopts.get("options", {}).has("radiant_weapon") and aopts.get("options", {}).has("mind_sharpener"), "a 2nd-level artificer knows 4 infusions, not Radiant Weapon yet")
	check(Inventory.infusion_fits("returning_weapon", {"id": "javelin"}) and not Inventory.infusion_fits("returning_weapon", {"id": "longsword"}), "Returning Weapon goes on a thrown weapon")
	check(Inventory.infusion_fits("mind_sharpener", {"id": "robes"}) and Inventory.infusion_fits("mind_sharpener", {"id": "leather"}), "Mind Sharpener goes on robes or armor")
	var h := {"inventory": [], "classes": [{"id": "artificer", "level": 2}], "infusions": ["radiant_weapon", "mind_sharpener"]}
	var spear := Inventory.add(h, "spear", 1)
	check(Inventory.infuse(h, h, {"infusion": "radiant_weapon", "uid": spear.uid}, false).contains("level 6"), "Radiant Weapon needs 6th level")
	var robe := Inventory.add(h, "robes", 1)
	check(Inventory.infuse(h, h, {"infusion": "mind_sharpener", "uid": robe.uid}, false) == "" and int(robe.get("charges", 0)) == 4, "Mind Sharpener: 4 charges")
	# Mind Sharpener saves concentration.
	b = board([[pc("artificer", 2, "", {"spells": {"artificer": ["guidance", "mending", "faerie_fire", "cure_wounds"]}}), Vector2i(2, 2)]], [["goblin", "enemy", Vector2i(3, 2)]])
	var ar: Dictionary = b[0]
	var sharp := Inventory.add(ar, "robes", 1)
	sharp.infused = "mind_sharpener"
	sharp.charges = 4
	sharp.eq = true
	ar.conc = {"spell": "faerie_fire", "name": "Faerie Fire"}
	ar.scores.con = 1
	ar.save_bonus.con = -20
	ar.hp = 100
	ar.max_hp = 100
	eng.apply_damage(ar, [{"amount": 30, "type": "slashing"}], b[1], {})
	check(not ar.conc.is_empty() and int(sharp.charges) == 3, "a failed concentration save is turned into a success for a charge")

# ================================================================ Tasha's optional class features (always on)

func _tasha_optional() -> void:
	print("== tasha's optional features")
	# Harness Divine Power.
	var b := board([[pc("cleric", 2, "life"), Vector2i(2, 2)]], [["goblin", "enemy", Vector2i(9, 9)]])
	var cl: Dictionary = b[0]
	give_turn(cl)
	check(int(cl.resources.get("harness_divine_power", {}).get("max", 0)) == 1, "a 2nd-level cleric can Harness Divine Power once a day")
	check(not action(cl, "harness_divine_power").get("enabled", true), "not with every slot unspent")
	cl.slots_used[0] = 2
	give_turn(cl)
	check(action(cl, "harness_divine_power").get("enabled", false), "with a slot spent, it can")
	check(eng.execute(cl.id, "harness_divine_power", {"opts": {"slot_level": "1"}}), "Harness Divine Power")
	check(int(cl.slots_used[0]) == 1 and eng.res_left(cl, "channel_divinity") == 0 and eng.res_left(cl, "harness_divine_power") == 0, "regains a level 1 slot for Channel Divinity")
	check(Rules.derive(pc("paladin", 3, "devotion")).resources.has("harness_divine_power") and not Rules.derive(pc("paladin", 2)).resources.has("harness_divine_power"), "paladins get it at 3rd level")
	# Magical Inspiration.
	b = board([[pc("bard", 2, "", {"spells": {"bard": ["vicious_mockery", "minor_illusion", "healing_word", "thunderwave", "sleep", "charm_person"]}}), Vector2i(2, 2)],
		[pc("wizard", 2, "", {"name": "Mage", "spells": {"wizard": ["fire_bolt", "magic_missile"]}, "spellbook": ["magic_missile", "shield"]}), Vector2i(3, 2)]], [["ogre", "enemy", Vector2i(6, 2)]])
	var bard: Dictionary = b[0]
	var mage: Dictionary = b[1]
	var ogre: Dictionary = b[2]
	give_turn(bard)
	check(eng.execute(bard.id, "bardic_inspiration", {"targets": [mage.id]}), "the bard inspires the wizard")
	check(eng.has_tag(mage, "bardic_inspiration"), "who holds the die")
	mage.toggles.auto_fix = {"magical_inspiration": false}
	eng.fix_ask = true
	eng.fix_answers = [true]
	eng.fix_n = 0
	give_turn(mage)
	eng.s.log = []
	ogre.hp = 300
	ogre.max_hp = 300
	ogre.ac = 1
	var used := false
	for i in 15:
		mage.turn.action = 1
		eng.fix_answers = [true]
		eng.fix_n = 0
		eng.execute(mage.id, "sp:fire_bolt", {"targets": [ogre.id]})
		if "adds Bardic Inspiration" in log_text(eng):
			used = true
			break
	check(used and not eng.has_tag(mage, "bardic_inspiration"), "Magical Inspiration: the wizard adds the die to Fire Bolt's damage")
	eng.fix_ask = false
	# Wild Companion.
	b = board([[pc("druid", 2, "moon"), Vector2i(2, 2)]], [["goblin", "enemy", Vector2i(12, 12)]])
	var dr: Dictionary = b[0]
	give_turn(dr)
	var wc := action(dr, "wild_companion")
	check(not wc.is_empty() and wc.get("choices", []).size() > 3, "a druid has Wild Companion with familiar forms")
	check(eng.execute(dr.id, "wild_companion", {"cell": Vector2i(3, 2), "opts": {"form": "owl"}}), "Wild Companion")
	var fams: Array = eng.companions_of(dr, "familiar")
	check(fams.size() == 1 and str(fams[0].get("spirit", "fey")) == "fey", "a fey familiar appears")
	check(eng.res_left(dr, "wild_shape") == 1, "for a use of Wild Shape")
	check(dr.effects.any(func(e): return e.get("tag", "") == "summon_timer" and int(e.get("rounds", 0)) == GameCalendar.HOUR), "for 1 hour (half the druid level)")
	# Dedicated Weapon.
	var monk := Rules.derive(pc("monk", 2, "", {"choices": {"dedicated_weapon": "spear"}, "equipment": {"armor": "", "shield": false, "weapons": ["spear"]}}, "human"))
	var sp_atk := {}
	for a in monk.weapons:
		if str(a.get("weapon", "")) == "spear":
			sp_atk = a
	check(sp_atk.get("monk", false), "a spear is a monk weapon anyway")
	var monk2 := Rules.derive(pc("monk", 2, "", {"choices": {"dedicated_weapon": "longsword"}, "equipment": {"armor": "", "shield": false, "weapons": ["longsword"]}}, "elf"))
	var ls := {}
	for a in monk2.weapons:
		if str(a.get("weapon", "")) == "longsword":
			ls = a
	check(Rules.dedicated_weapon(pc("monk", 2, "", {"choices": {"dedicated_weapon": "longsword"}}), Rules.derive(pc("monk", 2))) == "", "a longsword can't be dedicated without proficiency")
	var hum := pc("monk", 2, "", {"choices": {"dedicated_weapon": "longsword"}, "equipment": {"armor": "", "shield": false, "weapons": ["longsword"]}})
	hum.race = "elf"
	hum.subrace = "high"
	var hst := Rules.derive(hum)
	var hls := {}
	for a in hst.weapons:
		if str(a.get("weapon", "")) == "longsword":
			hls = a
	check(hls.get("monk", false), "a high elf monk's dedicated longsword is a monk weapon")
	check(not "greatsword" in Rules.dedicatable_weapons() and not "lance" in Rules.dedicatable_weapons(), "heavy and special weapons can't be dedicated")
	check(Progression.feature_choices(["dedicated_weapon"]).any(func(fc): return fc.key == "dedicated_weapon"), "the weapon is picked on the sheet")
	# Blessed Warrior / Druidic Warrior.
	var pal_opts: Dictionary = Progression.style_options(pc("paladin", 2), {"paladin": 2}, [])
	check(pal_opts.has("blessed_warrior") and not pal_opts.has("druidic_warrior"), "paladins may take Blessed Warrior")
	check(Progression.style_options(pc("ranger", 2), {"ranger": 2}, []).has("druidic_warrior"), "rangers may take Druidic Warrior")
	check(not Progression.style_options(pc("fighter", 2), {"fighter": 2}, []).has("blessed_warrior"), "fighters may not")
	var bw := Rules.derive(pc("paladin", 2, "", {"fighting_styles": ["blessed_warrior"], "feat_spells": {"blessed_warrior": {"spells": ["sacred_flame", "guidance"]}}}))
	var bwe := {}
	for e in bw.casting:
		if e["class"] == "feat_blessed_warrior":
			bwe = e
	check("sacred_flame" in bwe.get("spells", []) and "guidance" in bwe.get("spells", []) and str(bwe.get("ability", "")) == "cha", "Blessed Warrior: two cleric cantrips, cast with Charisma")
	var dw := Rules.derive(pc("ranger", 2, "", {"fighting_styles": ["druidic_warrior"], "feat_spells": {"druidic_warrior": {"spells": ["shillelagh", "fire_bolt", "thorn_whip"]}}}))
	var dwe := {}
	for e in dw.casting:
		if e["class"] == "feat_druidic_warrior":
			dwe = e
	check(dwe.get("spells", []) == ["shillelagh", "thorn_whip"] and str(dwe.get("ability", "")) == "wis", "Druidic Warrior: two druid cantrips (not a wizard one), cast with Wisdom (%s)" % str(dwe.get("spells", [])))
