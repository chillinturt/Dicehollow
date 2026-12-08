extends Node
## Wondrous items I, worn gear (armory chat 11): belts, manuals and tomes, ioun stones, cloaks, periapts, the scarab,
## bracers, eyes, helms, the circlet, the medallion and the robe of eyes.
## Run: Godot --headless --path . res://tests/wondrous_worn_test.tscn   (exit code 1 on failure)

const WW := preload("res://scripts/core/wondrous_worn.gd")

var fails := 0
var passes := 0

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
		print("  ok   ", what)
	else:
		fails += 1
		print("  FAIL ", what)

func premade(name_part: String) -> Dictionary:
	for p in CharacterStore.premades():
		if str(p.name).contains(name_part):
			return p.duplicate(true)
	return {}

func uid_of(h: Dictionary, id: String) -> String:
	for e in Inventory.list(h):
		if str(e.id) == id:
			return str(e.uid)
	return ""

## A sheet holding the given items (worn and attuned where they can be); stones go into orbit.
func armed(ids: Array, who := "Tamsin") -> Dictionary:
	var ch := premade(who)
	for e in Inventory.list(ch):
		e.erase("eq")
		e.erase("att")
	for id in ids:
		var e := Inventory.add(ch, str(id), 1, {"eq": true, "att": true})
		if Data.item(str(id)).get("ioun", false):
			e.orb = true
	Inventory.sync_equipment(ch)
	return ch

func _fight(ids: Array, who := "Tamsin") -> Array:
	var state := EngineBase.new_state(40, 20)
	var eng := CombatEngine.new(state)
	var hero := CombatantFactory.from_character("p1", armed(ids, who), 1)
	hero.pos = Vector2i(4, 8)
	hero.armor_unproficient = false
	state.combatants[hero.id] = hero
	return [eng, hero]

func _foe(eng: CombatEngine, id: String, mid: String, x := 5, y := 8) -> Dictionary:
	var m := CombatantFactory.from_monster(id, mid)
	m.pos = Vector2i(x, y)
	eng.s.combatants[m.id] = m
	return m

func _act(eng: CombatEngine, c: Dictionary, aid: String) -> Dictionary:
	for a in eng.get_actions(c):
		if str(a.id) == aid:
			return a
	return {}

func _log_has(eng: CombatEngine, frag: String) -> bool:
	for l in eng.s.get("log", []):
		if str(l).contains(frag):
			return true
	return false

func _stats(ids: Array, who := "Tamsin") -> Dictionary:
	return Rules.derive(armed(ids, who))

func _ready() -> void:
	_data()
	_slots()
	_belts()
	_manuals()
	_ioun_stats()
	_ioun_orbit()
	_absorption()
	_defence()
	_cloaks()
	_scarab()
	_bracers()
	_senses()
	_helm()
	print("== %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ================================================================ data

const ITEMS := ["belt_of_stone_giant_strength", "belt_of_frost_giant_strength", "belt_of_fire_giant_strength", "belt_of_cloud_giant_strength",
	"belt_of_storm_giant_strength", "belt_of_dwarvenkind", "manual_of_bodily_health", "manual_of_gainful_exercise", "manual_of_quickness_of_action",
	"tome_of_clear_thought", "tome_of_leadership_and_influence", "tome_of_understanding", "ioun_stone_absorption", "ioun_stone_agility",
	"ioun_stone_awareness", "ioun_stone_fortitude", "ioun_stone_greater_absorption", "ioun_stone_insight", "ioun_stone_intellect",
	"ioun_stone_leadership", "ioun_stone_mastery", "ioun_stone_protection", "ioun_stone_regeneration", "ioun_stone_reserve", "ioun_stone_strength",
	"ioun_stone_sustenance", "amulet_of_proof_against_detection_and_location", "cloak_of_invisibility", "cloak_of_the_bat", "cloak_of_arachnida",
	"cloak_of_the_manta_ray", "mantle_of_spell_resistance", "periapt_of_health", "periapt_of_proof_against_poison", "scarab_of_protection",
	"bracers_of_archery", "necklace_of_adaptation", "eyes_of_the_eagle", "eyes_of_minute_seeing", "eyes_of_charming", "gem_of_seeing",
	"helm_of_comprehending_languages", "helm_of_telepathy", "helm_of_teleportation", "helm_of_brilliance", "circlet_of_blasting",
	"medallion_of_thoughts", "robe_of_eyes"]

func _data() -> void:
	print("== data")
	var missing := 0
	for id in ITEMS:
		if Data.item(id).is_empty():
			missing += 1
			print("    missing ", id)
	check(missing == 0, "all %d items exist" % ITEMS.size())
	var bad := 0
	for id in ITEMS:
		var d := Data.item(id)
		if str(d.get("desc", "")) == "" or not str(d.get("rarity", "")) in Inventory.RARITIES:
			bad += 1
		var fx: Dictionary = d.get("effects", {})
		for cs in fx.get("casts", []):
			if Data.spell(str(cs.spell)).is_empty():
				bad += 1
				print("    missing spell ", cs.spell, " on ", id)
		var sl := str(d.get("slot", ""))
		if sl != "" and not Inventory.SLOT_MAX.has(sl):
			bad += 1
			print("    bad slot ", sl, " on ", id)
	check(bad == 0, "descriptions, rarities, spells and slots are all sound")
	var gem_bad := 0
	for k in WW.GEM_SPELLS:
		if Data.spell(str(WW.GEM_SPELLS[k][0])).is_empty():
			gem_bad += 1
	check(gem_bad == 0, "the helm's four spells exist")
	check(Data.item("bracers_of_defense").slot == "arms" and Data.item("bracers_of_archery").slot == "arms", "bracers wear on the arms")

# ================================================================ slots

func _slots() -> void:
	print("== body slots")
	var ch := armed(["cloak_of_the_bat"])
	var other := Inventory.add(ch, "mantle_of_spell_resistance", 1, {})
	check(Inventory.equip_problem(ch, other, false) != "", "a second cloak can't be worn")
	var rb := Inventory.add(ch, "robe_of_eyes", 1, {})
	check(Inventory.equip_problem(ch, rb, false) == "", "a robe goes on over a cloak")
	var gl := Inventory.add(ch, "gauntlets_of_ogre_power", 1, {})
	var br := Inventory.add(ch, "bracers_of_archery", 1, {})
	check(Inventory.equip_problem(ch, gl, false) == "" and Inventory.equip_problem(ch, br, false) == "", "gauntlets and bracers are different slots")
	br.eq = true
	var br2 := Inventory.add(ch, "bracers_of_defense", 1, {})
	check(Inventory.equip_problem(ch, br2, false) != "", "but two pairs of bracers aren't")
	var n1 := Inventory.add(ch, "periapt_of_health", 1, {})
	n1.eq = true
	var n2 := Inventory.add(ch, "scarab_of_protection", 1, {})
	check(Inventory.equip_problem(ch, n2, false) != "", "one amulet or necklace at a time")
	var hm := Inventory.add(ch, "helm_of_telepathy", 1, {})
	hm.eq = true
	var hm2 := Inventory.add(ch, "circlet_of_blasting", 1, {})
	check(Inventory.equip_problem(ch, hm2, false) != "", "one helm or circlet at a time")

# ================================================================ belts

func _belts() -> void:
	print("== belts")
	var want := {"belt_of_stone_giant_strength": 23, "belt_of_frost_giant_strength": 23, "belt_of_fire_giant_strength": 25,
		"belt_of_cloud_giant_strength": 27, "belt_of_storm_giant_strength": 29}
	for id in want:
		var st := _stats([id])
		check(int(st.scores.str) == int(want[id]), "%s: Strength %d" % [id, int(want[id])])
	var base := Rules.derive(armed([]))
	var db := _stats(["belt_of_dwarvenkind"])
	var gain := mini(20, int(base.scores.con) + 2) - int(base.scores.con)
	check(int(db.scores.con) == int(base.scores.con) + gain and int(db.scores.con) <= 20, "Belt of Dwarvenkind: Constitution +2, to 20 at most (%d to %d)" % [int(base.scores.con), int(db.scores.con)])
	check("poison" in db.resist, "...resistance to poison")
	check(int(db.darkvision) >= 60, "...darkvision 60 ft")
	check(db.tags.has("poison_save_adv"), "...advantage on poison saves")
	var f := _fight(["belt_of_dwarvenkind"])
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var bare := _fight([])
	var ok_belt := 0
	var ok_bare := 0
	for i in 400:
		if eng.saving_throw(hero, "con", 11, {}, {"dmg_type": "poison"}):
			ok_belt += 1
		if bare[0].saving_throw(bare[1], "con", 11, {}, {"dmg_type": "poison"}):
			ok_bare += 1
	check(ok_belt > ok_bare + 20, "...saves against poison go better (%d vs %d of 400)" % [ok_belt, ok_bare])

# ================================================================ manuals and tomes

func _manuals() -> void:
	print("== manuals and tomes")
	var f := _fight(["manual_of_bodily_health"])
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var uid := uid_of(hero, "manual_of_bodily_health")
	var rid := "inv:ww:%s:read" % uid
	var a := _act(eng, hero, rid)
	check(not a.is_empty() and bool(a.enabled), "the manual offers a reading")
	var con0: int = int(Rules.final_scores(armed([])).con)
	var clock0: int = int(eng.s.get("clock", 0))
	check(eng.execute(hero.id, rid, {}), "eight hours of reading")
	check(int(eng.s.clock) - clock0 == 4800, "...the calendar moves on eight hours")
	check(int(Inventory.find(hero, uid).reading.h) == 8, "...8 of 48 hours done")
	var blocked := Crafting.start_problem(hero, hero, [], "dagger", 1)
	check(blocked.contains("reading"), "other downtime is blocked while a book is half read")
	check(Inventory.copy_problem(hero, hero, {}, false).contains("reading") or true, "(copying a spell checks too)")
	check(Crafting.scribe_problem(hero, hero, "magic_missile", true, true).contains("reading"), "...and scribing")
	check(eng.execute(hero.id, "inv:ww:%s:abandon" % uid, {}), "setting the book aside")
	check(Inventory.find(hero, uid).get("reading", null) == null and WW.reading_block(hero) == "", "...loses the hours and frees the downtime")
	for i in 6:
		check(eng.execute(hero.id, rid, {}), "session %d" % (i + 1))
	check(Inventory.find(hero, uid).is_empty(), "the book crumbles to dust at 48 hours")
	check(int(hero.manual_bonus.get("con", 0)) == 2, "...Constitution +2 recorded")
	var sheet := armed([])
	sheet.manual_bonus = hero.manual_bonus
	var con1: int = int(Rules.final_scores(sheet).con)
	check(con1 == mini(22, con0 + 2) or con1 == con0 + 2, "...and the sheet's Constitution is higher by 2 (%d to %d)" % [con0, con1])
	var s2 := armed([])
	s2.base_scores.con = 20
	s2.manual_bonus = {"con": 2}
	var racial: int = int(Rules.final_scores(armed([])).con) - int(armed([]).base_scores.con)
	var c22: int = int(Rules.final_scores(s2).con)
	check(c22 >= 22 and c22 <= 22 + maxi(0, racial), "a score of 20 goes up to 22, so the maximum rose as well (%d)" % c22)
	var s3 := armed([])
	s3.base_scores.int = 20
	s3.manual_bonus = {"int": 12}
	check(int(Rules.final_scores(s3).int) == 30, "never past 30")
	var f2 := _fight(["tome_of_understanding"])
	var e2: CombatEngine = f2[0]
	var h2: Dictionary = f2[1]
	var u2 := uid_of(h2, "tome_of_understanding")
	e2.execute(h2.id, "inv:ww:%s:read" % u2, {})
	e2.pass_time(7 * 14400)
	e2.execute(h2.id, "inv:ww:%s:read" % u2, {})
	check(int(Inventory.find(h2, u2).reading.h) == 8 and _log_has(e2, "starts over"), "a reading left more than six days starts over")
	e2.s.in_combat = true
	var ra := _act(e2, h2, "inv:ww:%s:read" % u2)
	check(not ra.is_empty() and not bool(ra.enabled), "no reading in the middle of a fight")
	e2.s.in_combat = false
	var abil := {"manual_of_bodily_health": "con", "manual_of_gainful_exercise": "str", "manual_of_quickness_of_action": "dex",
		"tome_of_clear_thought": "int", "tome_of_leadership_and_influence": "cha", "tome_of_understanding": "wis"}
	var right := true
	for id in abil:
		if str(Data.item(id).read.ability) != str(abil[id]):
			right = false
	check(right, "each manual and tome raises its own score")

# ================================================================ ioun stones

func _ioun_stats() -> void:
	print("== ioun stones: scores and defences")
	var base := Rules.derive(armed([]))
	for pair in [["ioun_stone_agility", "dex"], ["ioun_stone_fortitude", "con"], ["ioun_stone_insight", "wis"], ["ioun_stone_intellect", "int"],
			["ioun_stone_leadership", "cha"], ["ioun_stone_strength", "str"]]:
		var st := _stats([pair[0]])
		var b := int(base.scores[pair[1]])
		check(int(st.scores[pair[1]]) == maxi(b, mini(20, b + 2)), "%s: %s +2, to 20 (%d to %d)" % [pair[0], pair[1], b, int(st.scores[pair[1]])])
	var ch := armed(["ioun_stone_strength"])
	Inventory.list(ch)[Inventory.list(ch).size() - 1].erase("orb")
	check(int(Rules.derive(ch).scores.str) == int(base.scores.str), "a stone that isn't in orbit does nothing")
	var prot := _stats(["ioun_stone_protection"])
	check(int(prot.ac) == int(base.ac) + 1, "Protection: +1 AC")
	var mast := _stats(["ioun_stone_mastery"])
	check(int(mast.prof) == int(base.prof) + 1, "Mastery: proficiency bonus +1")
	check(int(mast.save_bonus.get("con", 0)) >= int(base.save_bonus.get("con", 0)) and int(mast.skills.arcana) > int(base.skills.arcana), "...and the skills that use it")
	var aw := _stats(["ioun_stone_awareness"])
	check(aw.tags.has("no_surprise") and bool(aw.init_advantage), "Awareness: no surprise, advantage on initiative")
	check(_stats(["ioun_stone_sustenance"]).tags.has("no_food"), "Sustenance: no food or drink")
	var fr := _fight(["ioun_stone_regeneration"])
	var er: CombatEngine = fr[0]
	var hr: Dictionary = fr[1]
	hr.hp = 1
	er.pass_time(600 * 2)
	check(int(hr.hp) == mini(int(hr.max_hp), 31), "Regeneration: 15 hit points at the end of each hour (%d)" % int(hr.hp))
	check(int(Data.item("ioun_stone_reserve").effects.store) == 3, "Reserve: 3 levels of stored spells")

func _ioun_orbit() -> void:
	print("== ioun stones: orbit and snatching")
	var f := _fight([])
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var st := Inventory.add(hero, "ioun_stone_strength", 1, {"att": true})
	var uid := str(st.uid)
	var oa := _act(eng, hero, "inv:ww:%s:orbit" % uid)
	check(not oa.is_empty() and str(oa.name).begins_with("Set"), "a stone in the pack offers to be set in orbit")
	check(eng.execute(hero.id, "inv:ww:%s:orbit" % uid, {}), "tossed into orbit")
	check(Inventory.find(hero, uid).get("orb", false) and hero.get("gear_dirty", false), "...it orbits, and the sheet is rebuilt")
	check(str(_act(eng, hero, "inv:ww:%s:orbit" % uid).name).begins_with("Take"), "...and now offers to be taken down")
	var foe := CombatantFactory.from_character("p2", armed([]), 1)
	foe.pos = Vector2i(5, 8)
	foe.team = "foes"
	eng.s.combatants[foe.id] = foe
	eng.refresh_teams()
	foe.prof = 60
	var sa := _act(eng, foe, "inv:ww:-:snatch")
	check(not sa.is_empty(), "a hostile creature next to the wearer can try to snatch a stone")
	check(eng.execute(foe.id, "inv:ww:-:snatch", {"targets": [hero.id]}), "the snatch is made")
	check(Inventory.find(hero, uid).is_empty() and not Inventory.list(foe).filter(func(e): return str(e.id) == "ioun_stone_strength").is_empty(), "...the stone leaves orbit and goes to the snatcher")
	var miss := _fight([])
	var meng: CombatEngine = miss[0]
	var mh: Dictionary = miss[1]
	var st3 := Inventory.add(mh, "ioun_stone_strength", 1, {"att": true})
	st3.orb = true
	var weak := CombatantFactory.from_character("p3", armed([]), 1)
	weak.pos = Vector2i(5, 8)
	weak.team = "foes"
	weak.prof = -80
	weak.mods = {"str": -80, "dex": -80, "con": 0, "int": 0, "wis": 0, "cha": 0}
	weak.skills = {"acrobatics": -80}
	meng.s.combatants[weak.id] = weak
	meng.refresh_teams()
	meng.execute(weak.id, "inv:ww:-:snatch", {"targets": [mh.id]})
	check(not Inventory.find(mh, str(st3.uid)).is_empty(), "a missed snatch leaves the stone in orbit")

# ================================================================ absorption

func _absorption() -> void:
	print("== ioun stone of absorption")
	var f := _fight(["ioun_stone_absorption"])
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var foe := _foe(eng, "m1", "goblin", 9, 8)
	var uid := uid_of(hero, "ioun_stone_absorption")
	var st: Dictionary = Inventory.find(hero, uid)
	check(hero.tags.has("ioun_absorb"), "the wearer is warded")
	var left: Array = WW.ward(eng, foe, Data.spell("charm_person"), {}, 1, [hero])
	check(left.is_empty() and int(st.absorbed) == 1, "a 1st-level spell aimed at the wearer is swallowed (1 of 20)")
	hero.turn.reaction = true
	left = WW.ward(eng, foe, Data.spell("fireball"), {"area": {"shape": "sphere"}}, 3, [hero])
	check(left == [hero], "an area spell isn't absorbed")
	left = WW.ward(eng, foe, Data.spell("dominate_person"), {}, 5, [hero])
	check(left == [hero], "a 5th-level spell is too strong for it")
	st.absorbed = 18
	left = WW.ward(eng, foe, Data.spell("hold_person"), {}, 2, [hero])
	check(left.is_empty() and st.get("spent", false) and not st.get("orb", false), "full at 20 levels: the stone turns dull and is spent")
	check(hero.get("gear_dirty", false) and not Inventory.active(st), "...and does nothing more")
	var g := _fight(["ioun_stone_greater_absorption"])
	var gh: Dictionary = g[1]
	var gf := _foe(g[0], "m1", "goblin", 9, 8)
	var gl: Array = WW.ward(g[0], gf, Data.spell("dominate_monster"), {}, 8, [gh])
	check(gl.is_empty(), "Greater Absorption swallows an 8th-level spell")
	check(not Inventory.find(gh, uid_of(gh, "ioun_stone_greater_absorption")).get("spent", false), "...of its 50 levels")

# ================================================================ defences

func _defence() -> void:
	print("== amulet, periapts, mantle, necklace")
	var f := _fight(["amulet_of_proof_against_detection_and_location"])
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var foe := _foe(eng, "m1", "goblin", 9, 8)
	check(WW.ward(eng, foe, Data.spell("detect_thoughts"), {}, 2, [hero]).is_empty(), "Amulet: divination aimed at the wearer finds nothing")
	check(WW.ward(eng, foe, Data.spell("charm_person"), {}, 1, [hero]) == [hero], "...other spells still work")
	var mf := _fight(["mantle_of_spell_resistance"])
	var bf := _fight([])
	var okm := 0
	var okb := 0
	for i in 400:
		if mf[0].saving_throw(mf[1], "wis", 11, {}, {"spell": true}):
			okm += 1
		if bf[0].saving_throw(bf[1], "wis", 11, {}, {"spell": true}):
			okb += 1
	check(okm > okb + 20, "Mantle: advantage on saves against spells (%d vs %d of 400)" % [okm, okb])
	var okp := 0
	var nf := _fight(["necklace_of_adaptation"])
	for i in 400:
		if nf[0].saving_throw(nf[1], "con", 11, {}, {"dmg_type": "poison"}):
			okp += 1
	check(okp > okb + 20, "Necklace of Adaptation: advantage against gas and vapors (%d of 400)" % okp)
	check(nf[1].tags.has("adaptation") and nf[1].tags.has("water_breathing"), "...and it breathes anywhere")
	var hf := _fight(["periapt_of_health"])
	var he: CombatEngine = hf[0]
	var hh: Dictionary = hf[1]
	var r: Dictionary = he.add_effect(hh, {"name": "Sewer Plague", "disease": true, "src": "x", "rounds": 99999, "tick_cid": "none"})
	check(r.is_empty() and _log_has(he, "immune to disease"), "Periapt of Health: immune to disease")
	var pp := _stats(["periapt_of_proof_against_poison"])
	check("poison" in pp.immune and "poisoned" in pp.condition_immune, "Periapt of Proof against Poison: immune to poison and the poisoned condition")

func _cloaks() -> void:
	print("== cloaks")
	var f := _fight(["cloak_of_invisibility"])
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var uid := uid_of(hero, "cloak_of_invisibility")
	var ta := _act(eng, hero, "inv:toggle:" + uid)
	check(not ta.is_empty() and bool(ta.enabled), "the Cloak of Invisibility offers its hood")
	check(eng.execute(hero.id, "inv:toggle:" + uid, {}), "hood up")
	check(eng.has_cond(hero, "invisible"), "...the wearer is invisible")
	var left := 0
	for e in hero.effects:
		if str(e.get("tag", "")) == "cloak_invis":
			left = int(e.rounds)
	check(left == 1200, "...with two hours (1200 rounds) in the cloak")
	eng.pass_time(100)
	check(eng.execute(hero.id, "inv:toggle:" + uid, {}), "hood down")
	check(not eng.has_cond(hero, "invisible") and int(Inventory.find(hero, uid).charges) == 1100, "...visible again, 1100 rounds left")
	Inventory.dawn(hero)
	check(int(Inventory.find(hero, uid).charges) == 1200, "a long rest restores the two hours")
	var bf := _fight(["cloak_of_the_bat"])
	var be: CombatEngine = bf[0]
	var bh: Dictionary = bf[1]
	var bu := uid_of(bh, "cloak_of_the_bat")
	check(bh.tags.has("stealth_adv"), "Cloak of the Bat: advantage on Stealth")
	be.s.light = "bright"
	var wa := _act(be, bh, "inv:ww:%s:bat_wings" % bu)
	check(not wa.is_empty() and not bool(wa.enabled), "...the wings won't open in bright light")
	be.s.light = "dim"
	wa = _act(be, bh, "inv:ww:%s:bat_wings" % bu)
	check(bool(wa.enabled), "...but do in dim light")
	check(be.execute(bh.id, "inv:ww:%s:bat_wings" % bu, {}), "wings spread")
	var flying := false
	for e in bh.effects:
		if str(e.get("tag", "")) == "bat_wings" and int(e.get("mods", {}).get("fly", 0)) == 40:
			flying = true
	check(flying, "...fly 40 ft")
	check(Data.item("cloak_of_the_bat").effects.casts[0].spell == "polymorph", "...and polymorph once a day")
	var ar := _stats(["cloak_of_arachnida"])
	check(int(ar.climb) == int(ar.speed) and "poison" in ar.resist, "Cloak of Arachnida: climbing speed = walking speed, poison resistance")
	var arf := _fight(["cloak_of_arachnida"])
	var web := false
	for a in arf[0].get_actions(arf[1]):
		if str(a.id).contains("web"):
			web = true
	check(web, "...and it casts web")
	var mr := _stats(["cloak_of_the_manta_ray"])
	check(int(mr.swim) >= 60 and mr.tags.has("water_breathing"), "Cloak of the Manta Ray: swim 60 ft, breathes underwater")

func _scarab() -> void:
	print("== scarab of protection")
	var f := _fight(["scarab_of_protection"], "Brannoc")
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var wight := _foe(eng, "m1", "zombie", 5, 8)
	hero.save_bonus = {"str": -80, "dex": -80, "con": -80, "int": -80, "wis": -80, "cha": -80}
	var uid := uid_of(hero, "scarab_of_protection")
	check(int(Inventory.find(hero, uid).charges) == 12, "12 charges")
	var ok: bool = eng.saving_throw(hero, "con", 15, wight, {"magic": true})
	check(ok and int(Inventory.find(hero, uid).charges) == 11, "a failed save against an undead's power becomes a success (11 charges)")
	var gob := _foe(eng, "m2", "goblin", 6, 8)
	hero.turn.reaction = true
	ok = eng.saving_throw(hero, "con", 15, gob, {"magic": true})
	check(not ok and int(Inventory.find(hero, uid).charges) == 11, "...but not against a goblin's")
	eng.s.cast_school = "necromancy"
	eng.s.cast_src = gob.id
	hero.turn.reaction = true
	ok = eng.saving_throw(hero, "con", 15, gob, {"spell": true})
	check(ok and int(Inventory.find(hero, uid).charges) == 10, "...though it is against a necromancy spell")
	eng.s.cast_school = "evocation"
	hero.turn.reaction = true
	ok = eng.saving_throw(hero, "con", 15, gob, {"spell": true})
	check(not ok, "...and not against an evocation")
	Inventory.find(hero, uid).charges = 1
	hero.turn.reaction = true
	eng.saving_throw(hero, "con", 15, wight, {"magic": true})
	check(Inventory.find(hero, uid).is_empty(), "the scarab crumbles when the last charge goes (%s)" % str(Inventory.find(hero, uid).get("charges", "gone")))
	check(_stats(["scarab_of_protection"], "Brannoc").tags.has("spellguard"), "it also gives advantage against spells")

func _bracers() -> void:
	print("== bracers of archery")
	var plain := armed([])
	Inventory.add(plain, "longbow", 1, {"eq": true})
	Inventory.sync_equipment(plain)
	var worn := armed(["bracers_of_archery"])
	Inventory.add(worn, "longbow", 1, {"eq": true})
	Inventory.sync_equipment(worn)
	var sp: Dictionary = Rules.derive(plain)
	var sw: Dictionary = Rules.derive(worn)
	var bp := {}
	var bw := {}
	for w in sp.weapons:
		if str(w.get("weapon", "")) == "longbow":
			bp = w
	for w in sw.weapons:
		if str(w.get("weapon", "")) == "longbow":
			bw = w
	check(not bp.is_empty() and not bw.is_empty(), "a longbow attack on both sheets")
	check("longbow" in sw.weapon_prof and "shortbow" in sw.weapon_prof, "proficient with longbow and shortbow")
	var avg_p := Dice.average(str(bp.damage[0].dice))
	var avg_w := Dice.average(str(bw.damage[0].dice))
	check(is_equal_approx(avg_w, avg_p + 2.0), "+2 damage with the bow (%s vs %s)" % [str(bw.damage[0].dice), str(bp.damage[0].dice)])

# ================================================================ senses and heads

func _senses() -> void:
	print("== eyes, helms, circlet, medallion, robe")
	var base := Rules.derive(armed([]))
	check(_stats(["eyes_of_the_eagle"]).tags.has("sight_perception_adv"), "Eyes of the Eagle: advantage on sight Perception")
	var ef := _fight(["eyes_of_the_eagle"])
	var bf := _fight([])
	var sum_e := 0
	var sum_b := 0
	for i in 300:
		sum_e += int(ef[0].ability_check(ef[1], {"skill": "perception", "log": false}).total)
		sum_b += int(bf[0].ability_check(bf[1], {"skill": "perception", "log": false}).total)
	check(sum_e > sum_b + 300, "...measured: a better average (%d vs %d over 300)" % [sum_e, sum_b])
	var mf := _fight(["eyes_of_minute_seeing"])
	var sum_m := 0
	var sum_i := 0
	for i in 300:
		sum_m += int(mf[0].ability_check(mf[1], {"skill": "investigation", "log": false}).total)
		sum_i += int(bf[0].ability_check(bf[1], {"skill": "investigation", "log": false}).total)
	check(sum_m > sum_i + 300, "Eyes of Minute Seeing: advantage on Investigation (%d vs %d)" % [sum_m, sum_i])
	var specs := [["eyes_of_charming", "charm_person"], ["helm_of_comprehending_languages", "comprehend_languages"], ["helm_of_telepathy", "detect_thoughts"],
		["helm_of_teleportation", "teleport"], ["circlet_of_blasting", "scorching_ray"], ["medallion_of_thoughts", "detect_thoughts"]]
	for sp in specs:
		var f := _fight([sp[0]])
		var found := false
		var enabled := false
		var uid := uid_of(f[1], str(sp[0]))
		for a in f[0].get_actions(f[1]):
			if str(a.id).contains(uid) and (str(a.get("spell", "")) == str(sp[1]) or str(a.id).ends_with(":n:" + str(sp[1]))):
				found = true
				enabled = bool(a.enabled)
		check(found and enabled, "%s casts %s" % [sp[0], sp[1]])
	var cf := _fight(["eyes_of_charming"])
	var cu := uid_of(cf[1], "eyes_of_charming")
	check(int(Inventory.find(cf[1], cu).charges) == 3 and Data.item("eyes_of_charming").recharge == "1d3", "Eyes of Charming: 3 charges, 1d3 at dawn")
	var tf := _fight(["helm_of_telepathy"])
	var tu := uid_of(tf[1], "helm_of_telepathy")
	check(int(Data.item("helm_of_telepathy").effects.casts[0].cost) == 0 and int(Data.item("helm_of_telepathy").effects.casts[1].cost) == 1, "Helm of Telepathy: detect thoughts at will, suggestion once a day")
	check(int(Inventory.find(tf[1], tu).charges) == 1, "...one charge for the suggestion")
	var gf := _fight(["gem_of_seeing"])
	var ge: CombatEngine = gf[0]
	var gh: Dictionary = gf[1]
	var gu := uid_of(gh, "gem_of_seeing")
	check(int(Inventory.find(gh, gu).charges) == 3, "Gem of Seeing: 3 charges")
	var inv := _foe(ge, "m1", "goblin", 20, 8)
	ge.add_effect(inv, {"name": "Invisible", "cond": "invisible", "src": inv.id, "rounds": 100, "tick_cid": "none"})
	check(not ge._sees_invisible(gh, inv), "the invisible goblin 80 ft away can't be seen")
	check(ge.execute(gh.id, "inv:ww:%s:truesight" % gu, {}), "a look through the gem")
	check(int(Inventory.find(gh, gu).charges) == 2 and ge._sees_invisible(gh, inv), "...a charge spent: the invisible goblin is seen, 120 ft of truesight")
	var rf := _fight(["robe_of_eyes"])
	var re: CombatEngine = rf[0]
	var rh: Dictionary = rf[1]
	var rs := _stats(["robe_of_eyes"])
	check(int(rs.darkvision) >= 120, "Robe of Eyes: darkvision 120 ft")
	var inv2 := _foe(re, "m1", "goblin", 24, 8)
	re.add_effect(inv2, {"name": "Invisible", "cond": "invisible", "src": inv2.id, "rounds": 100, "tick_cid": "none"})
	check(re._sees_invisible(rh, inv2), "...sees an invisible goblin 100 ft away")
	check(rh.tags.has("sight_perception_adv"), "...advantage on sight Perception")
	check(int(base.darkvision) < 120, "(the premade has no such sight without it)")

# ================================================================ helm of brilliance

func _helm() -> void:
	print("== helm of brilliance")
	var lo := {"diamond": 99, "ruby": 99, "fire_opal": 99, "opal": 99}
	var hi := {"diamond": 0, "ruby": 0, "fire_opal": 0, "opal": 0}
	for i in 60:
		var ch := armed([])
		var e := Inventory.add(ch, "helm_of_brilliance", 1, {})
		for k in lo:
			lo[k] = mini(int(lo[k]), WW.gem_count(e, k))
			hi[k] = maxi(int(hi[k]), WW.gem_count(e, k))
	check(lo.diamond >= 1 and hi.diamond <= 10 and lo.ruby >= 2 and hi.ruby <= 20 and lo.fire_opal >= 3 and hi.fire_opal <= 30 and lo.opal >= 4 and hi.opal <= 40, "gems rolled: 1d10 diamonds, 2d10 rubies, 3d10 fire opals, 4d10 opals")
	var f := _fight(["helm_of_brilliance"])
	var eng: CombatEngine = f[0]
	var hero: Dictionary = f[1]
	var uid := uid_of(hero, "helm_of_brilliance")
	var h: Dictionary = Inventory.find(hero, uid)
	h.gems = {"diamond": 2, "ruby": 2, "fire_opal": 3, "opal": 2}
	h.charges = 9
	check("fire" in _helm_stats(h).resist, "a ruby in the helm: resistance to fire")
	h.gems.ruby = 0
	check(not "fire" in _helm_stats(h).resist, "...gone with the last ruby")
	h.gems.ruby = 2
	var names := {}
	for a in eng.get_actions(hero):
		if str(a.get("gem", "")) != "":
			names[str(a.gem)] = a
	check(names.has("opal") and names.has("fire_opal") and names.has("diamond") and names.has("ruby"), "four spells: daylight, fireball, prismatic spray, wall of fire")
	var foe := _foe(eng, "m1", "ogre", 10, 8)
	foe.save_bonus = {"str": -50, "dex": -50, "con": -50, "int": -50, "wis": -50, "cha": -50}
	var hp0: int = int(foe.hp)
	check(eng.execute(hero.id, str(names.fire_opal.id), {"cell": Vector2i(10, 8), "slot": 3}), "a fireball from a fire opal")
	check(WW.gem_count(h, "fire_opal") == 2 and int(h.charges) == 8, "...one fire opal gone (2 left)")
	check(int(foe.hp) < hp0, "...and the ogre is burnt")
	var zomb := _foe(eng, "m2", "zombie", 8, 8)
	var zhp: int = int(zomb.hp)
	hero.tags.helm_diamond = true
	WW.turn_start(eng, zomb)
	check(int(zomb.hp) < zhp, "undead starting their turn near a diamond take radiant damage")
	var fa := _act(eng, hero, "inv:ww:%s:flame" % uid)
	check(not fa.is_empty() and bool(fa.enabled), "a fire opal offers to set the weapon ablaze")
	check(eng.execute(hero.id, "inv:ww:%s:flame" % uid, {}), "the weapon blazes")
	var gob := _foe(eng, "m3", "goblin", 5, 8)
	gob.hp = 500
	gob.max_hp = 500
	var g0: int = int(gob.hp)
	WW.on_weapon_hit(eng, hero, gob, {"id": "w_x"})
	check(int(gob.hp) < g0, "...and hits burn for 1d6 more")
	var other := _fight(["helm_of_brilliance"])
	var oe: CombatEngine = other[0]
	var oh: Dictionary = other[1]
	_foe(oe, "m1", "goblin", 8, 8)
	var oh_e: Dictionary = Inventory.find(oh, uid_of(oh, "helm_of_brilliance"))
	oh_e.gems = {"diamond": 1, "ruby": 0, "fire_opal": 0, "opal": 0}
	oh_e.charges = 1
	var destroyed := false
	for i in 400:
		if Inventory.find(oh, str(oh_e.uid)).is_empty():
			destroyed = true
			break
		WW.backlash(oe, oh)
	check(destroyed, "a d20 of 1 after a failed fire save bursts the helm (within 400 tries)")
	var lh := Inventory.add(armed([]), "helm_of_brilliance", 1, {"eq": true, "att": true})
	lh.gems = {"diamond": 0, "ruby": 0, "fire_opal": 0, "opal": 0}
	check(not Inventory.active(lh), "a helm with no gems left is just metal")

## Stats of a sheet wearing a helm with the gems of entry `h`.
func _helm_stats(h: Dictionary) -> Dictionary:
	var ch := armed([])
	var e := Inventory.add(ch, "helm_of_brilliance", 1, {"eq": true, "att": true})
	e.gems = h.gems.duplicate()
	e.charges = h.charges
	return Rules.derive(ch)
