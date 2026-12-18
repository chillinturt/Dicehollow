extends Node
## Plan-doc chat 8: feature text for levels 1-5, School Savant copying, the 25 low-level monsters and the
## monster editor's saves, skills, senses, traits, save abilities and on-hit conditions.
## Run: Godot --headless --path . res://tests/content_test.tscn   (exit code 1 on failure)

var fails := 0
var passes := 0

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)

const NEW_MONSTERS := ["mimic", "stirge", "giant_wolf_spider", "twig_blight", "rust_monster", "ochre_jelly", "black_pudding",
	"gargoyle", "grick", "carrion_crawler", "phase_spider", "displacer_beast", "bulette", "ankheg", "green_hag", "wererat",
	"nothic", "flameskull", "spectator", "drow", "duergar", "berserker", "spy", "noble", "young_blue_dragon"]

func _ready() -> void:
	_features()
	_savant()
	_tieflings()
	_monsters()
	await _editor()
	print("CONTENT TEST: %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ---------------------------------------------------------------- feature text
func _features() -> void:
	print("== feature text")
	var missing: Array = []
	var total := 0
	var all_ids: Array = []
	for cl in Data.classes.values():
		for lv in cl.get("features", {}):
			for fid in cl.features[lv]:
				all_ids.append([int(lv), str(fid), str(cl.id)])
		for sub in cl.get("subclasses", []):
			for lv in sub.get("features", {}):
				for fid in sub.features[lv]:
					all_ids.append([int(lv), str(fid), "%s/%s" % [cl.id, sub.id]])
	var later := 0
	for row in all_ids:
		var f: Dictionary = Data.features.get(row[1], {})
		if row[0] <= 5:
			total += 1
			if f.is_empty() or str(f.get("desc", "")).strip_edges() == "" or str(f.get("name", "")).strip_edges() == "":
				missing.append("%s L%d %s" % [row[2], row[0], row[1]])
		elif f.is_empty():
			later += 1
	check(missing.is_empty(), "every class and subclass feature at levels 1-5 has a name and text (%d of %d lack one: %s)" % [missing.size(), total, ", ".join(PackedStringArray(missing.slice(0, 8)))])
	check(Data.feature("evocation_savant").desc.find("rulebook") < 0, "Data.feature() gives real text, not the fallback")
	check(Data.feature("zzz_no_such_feature").desc.find("rulebook") >= 0, "an unknown id still falls back")
	print("   (%d feature ids above level 5 still have no entry: not this chat)" % later)
	# Spot checks that a description says something specific, not a placeholder.
	for fid in ["natural_explorer", "thieves_cant", "slow_fall", "dragon_ancestor", "psionic_spells", "adjust_density"]:
		check(str(Data.feature(fid).desc).length() > 40, "%s has a real description" % fid)
	# Every feature entry has a name and nothing is blank.
	var blank: Array = []
	for f in Data.features.values():
		if str(f.get("id", "")) != "aura_of_vitality_placeholder" and (str(f.get("name", "")) == "" or str(f.get("desc", "")) == ""):
			blank.append(str(f.get("id", "")))
	check(blank.is_empty(), "no feature entry is blank (%s)" % ", ".join(PackedStringArray(blank)))
	# The character sheet shows them.
	var ch := _wizard(2, "evocation")
	var info: Array = Rules.derive(ch).get("feature_info", [])
	var seen := ""
	for fi in info:
		if fi.id == "evocation_savant":
			seen = str(fi.desc)
	check(seen.find("halved") >= 0, "an evocation wizard's sheet lists Evocation Savant with text")

# ---------------------------------------------------------------- School Savant
func _wizard(level: int, school: String) -> Dictionary:
	var w := Rules.new_character()
	w.merge({"name": "Savant Test", "race": "human", "background": "sage",
		"base_scores": {"str": 8, "dex": 14, "con": 14, "int": 16, "wis": 10, "cha": 10},
		"classes": [{"id": "wizard", "level": level, "subclass": school}]}, true)
	w.spells = {"wizard": []}
	w.spellbook = ["shield", "sleep", "magic_missile", "mage_armor", "detect_magic", "identify"]
	Inventory.ensure(w)
	w.coins = {"gp": 1000}
	return w

func _scroll(sheet: Dictionary, spell: String) -> Dictionary:
	for it in Data.items.values():
		if it.has("scroll"):
			return Inventory.add(sheet, str(it.id), 1, {"spell": spell})
	return {}

func _savant() -> void:
	print("== School Savant")
	var evo := _wizard(2, "evocation")
	var s1 := _scroll(evo, "burning_hands")
	check(Data.spell("burning_hands").school == "evocation" and not s1.is_empty(), "test setup: Burning Hands is evocation")
	check(Inventory.copy_cost(s1) == 5000, "no sheet: 50 gp per level")
	check(Inventory.copy_cost(s1, evo) == 2500, "an evocation wizard pays half (25 gp) for an evocation spell")
	var s2 := _scroll(evo, "sleep")
	check(Data.spell("sleep").school == "enchantment" and Inventory.copy_cost(s2, evo) == 5000, "another school pays full price")
	var plain := _wizard(2, "")
	check(Inventory.copy_cost(_scroll(plain, "burning_hands"), plain) == 5000, "a wizard with no school pays full price")
	var lv1 := _wizard(1, "evocation")
	check(Inventory.copy_cost(s1, lv1) == 5000, "School Savant starts at 2nd level")
	var other := _wizard(2, "abjuration")
	check(Inventory.copy_cost(s1, other) == 5000, "a different school gets no discount")
	# Really copying: the gold paid is the halved price and the text says the time is halved.
	var before := Inventory.wealth_cp(Inventory.coins(evo))
	var res: Dictionary = Inventory.copy_spell(evo, evo, s1, 100)
	var paid := before - Inventory.wealth_cp(Inventory.coins(evo))
	check(res.ok and paid == 2500, "copying an evocation spell costs 25 gp (paid %d cp)" % paid)
	check(str(res.text).begins_with("1 hours") or str(res.text).find("1 hours and 25 gp") >= 0 or str(res.text).begins_with("1 hour"), "and takes 1 hour per spell level, not 2 (%s)" % str(res.text).substr(0, 40))
	var before2 := Inventory.wealth_cp(Inventory.coins(evo))
	var res2: Dictionary = Inventory.copy_spell(evo, evo, s2, 100)
	check(res2.ok and before2 - Inventory.wealth_cp(Inventory.coins(evo)) == 5000 and str(res2.text).begins_with("2 hours"), "a spell of another school: 50 gp and 2 hours")
	# Through the normal inventory request, not just the helper.
	var evo2 := _wizard(3, "evocation")
	var s3 := _scroll(evo2, "burning_hands")
	var ctx := {"sheet": evo2, "arcana": 100}
	var err := Inventory.apply_op(evo2, {"op": "copy", "uid": s3.uid}, ctx)
	check(err == "" and "burning_hands" in evo2.spellbook, "the inventory 'copy' op uses the discount (%s)" % err)
	var poor := _wizard(2, "evocation")
	poor.coins = {"gp": 30}
	check(Inventory.copy_problem(poor, poor, _scroll(poor, "burning_hands"), false) == "", "30 gp is enough for the halved price (25 gp)")
	poor.coins = {"gp": 20}
	check(Inventory.copy_problem(poor, poor, _scroll(poor, "burning_hands"), false) != "", "20 gp is not")

# ---------------------------------------------------------------- tiefling variants
func _tieflings() -> void:
	print("== tiefling variants")
	const BLOODLINES := {"asmodeus": "int", "baalzebul": "int", "dispater": "dex", "fierna": "wis", "glasya": "dex",
		"levistus": "con", "mammon": "int", "mephistopheles": "int", "zariel": "str"}
	var race := Data.race("tiefling")
	check(race.get("subraces", []).size() == 9, "nine tiefling bloodlines")
	for sid in BLOODLINES:
		var ch := Rules.new_character()
		ch.merge({"name": "Tief", "race": "tiefling", "subrace": sid, "background": "soldier",
			"base_scores": {"str": 10, "dex": 10, "con": 10, "int": 10, "wis": 10, "cha": 10},
			"classes": [{"id": "warlock", "level": 1, "subclass": "fiend"}]}, true)
		var sc := Rules.final_scores(ch)
		var want := {"str": 10, "dex": 10, "con": 10, "int": 10, "wis": 10, "cha": 12}
		want[BLOODLINES[sid]] += 1
		check(sc == want, "%s: Charisma +2 and %s +1 (got %s)" % [sid, BLOODLINES[sid], str(sc)])
		var st := Rules.derive(ch)
		var legacy := ""
		for fi in st.get("feature_info", []):
			if str(fi.name).begins_with("Legacy of") or str(fi.name) == "Infernal Legacy":
				legacy = str(fi.desc)
		check(legacy.find("3rd level") >= 0 and legacy.find("5th level") >= 0, "%s: its legacy trait is on the sheet" % sid)
		check(st.resist.has("fire") and int(st.darkvision) == 60, "%s: fire resistance and darkvision" % sid)
	# A sheet saved before bloodlines existed has no subrace and keeps its +1 Intelligence.
	var old := Rules.new_character()
	old.merge({"name": "Old Tiefling", "race": "tiefling", "subrace": "", "background": "soldier",
		"base_scores": {"str": 10, "dex": 10, "con": 10, "int": 10, "wis": 10, "cha": 10}}, true)
	check(Rules.final_scores(old).int == 11 and Rules.final_scores(old).cha == 12, "an older tiefling sheet still gets Charisma +2 and Intelligence +1")

# ---------------------------------------------------------------- bestiary
func _hd_average(hd: String) -> int:
	var rx := RegEx.create_from_string("^(\\d+)d(\\d+)([+-]\\d+)?$")
	var m := rx.search(hd)
	if m == null:
		return -1
	var n := int(m.get_string(1))
	var s := int(m.get_string(2))
	var k := int(m.get_string(3)) if m.get_string(3) != "" else 0
	return int(floor(n * (s + 1) / 2.0)) + k

func _monsters() -> void:
	print("== bestiary")
	for mid in NEW_MONSTERS:
		var m: Dictionary = Data.monster(mid)
		check(not m.is_empty(), "%s is in the bestiary" % mid)
		if m.is_empty():
			continue
		var cr := float(m.cr)
		check(int(m.xp) == MonsterEditor.xp_for(cr), "%s: XP %d matches CR %s" % [mid, int(m.xp), Data.cr_text(cr)])
		check(int(m.prof) == MonsterEditor._prof(cr), "%s: proficiency bonus %d for its CR" % [mid, int(m.prof)])
		check(abs(int(m.hp) - _hd_average(str(m.hit_dice))) <= 1, "%s: %d HP matches %s" % [mid, int(m.hp), str(m.hit_dice)])
		for a in m.scores:
			check(int(m.scores[a]) >= 1 and int(m.scores[a]) <= 30, "%s: %s score in range" % [mid, a])
		for a in m.actions:
			if a.kind == "melee" or a.kind == "ranged":
				check(not a.get("damage", []).is_empty(), "%s: %s has damage" % [mid, a.name])
			if a.kind == "multiattack":
				for n in a.sequence:
					var found := false
					for b in m.actions:
						if b.name == n:
							found = true
					check(found, "%s: Multiattack names a real action (%s)" % [mid, n])
		for sid in m.get("spellcasting", {}).get("spells", []) + m.get("spellcasting", {}).get("at_will", []):
			check(Data.spells.has(sid), "%s: spell %s exists" % [mid, sid])
		for k in m.get("condition_immune", []):
			check(k in ["blinded", "charmed", "deafened", "exhaustion", "frightened", "grappled", "paralyzed", "petrified", "poisoned", "prone", "restrained", "stunned", "unconscious", "incapacitated"], "%s: known condition %s" % [mid, k])
		var c: Dictionary = CombatantFactory.from_monster("x", mid)
		check(int(c.max_hp) == int(m.hp) and int(c.ac) == int(m.ac) and not (c.attacks.is_empty() and c.mactions.is_empty()), "%s builds as a combatant with actions" % mid)
	# Specific rules numbers worth a look.
	check(Data.monster("stirge").hp == 2 and Data.monster("stirge").fly == 40, "stirge: 2 HP, flies 40")
	check(Data.monster("bulette").cr == 5 and Data.monster("bulette").ac == 17, "bulette CR 5, AC 17")
	check(Data.monster("young_blue_dragon").cr == 9 and Data.monster("young_blue_dragon").saves.con == 8, "young blue dragon CR 9, Con save +8")
	var breath: Dictionary = {}
	for a in Data.monster("young_blue_dragon").actions:
		if a.name == "Lightning Breath":
			breath = a
	check(breath.get("recharge", 0) == 5 and breath.get("dc", 0) == 16 and breath.damage[0].dice == "10d10", "blue dragon: Lightning Breath DC 16, 10d10, recharge 5-6")
	check(Data.monster("flameskull").spellcasting.slots == [3, 2, 1], "flameskull has three 1st, two 2nd, one 3rd level slots")
	# MM 128: Innate Spellcasting, 1/day each darkness and faerie fire (no spell slots).
	var drow: Dictionary = CombatantFactory.from_monster("x", "drow")
	check(Data.monster("drow").spellcasting.slots == [] and int(drow.resources.get("innate_darkness", {}).get("max", 0)) == 1
		and int(drow.resources.get("innate_faerie_fire", {}).get("max", 0)) == 1, "drow: darkness and faerie fire once each")
	# Every one of them fights without errors, as the party's foe and as the party's ally-less brawl.
	var party := CharacterStore.premades()
	var rounds := 0
	for mid in NEW_MONSTERS:
		var st = EngineBase.new_state(20, 14)
		var eng = CombatEngine.new(st)
		var ai = CombatAI.new(eng)
		var i := 0
		for ch in party.slice(0, 3):
			var pc = CombatantFactory.from_character(eng.new_id("p"), ch, 1)
			pc.pos = Vector2i(2, 2 + i * 2)
			pc.ai = true
			st.combatants[pc.id] = pc
			i += 1
		for j in 2:
			var mc = CombatantFactory.from_monster(eng.new_id("m"), mid)
			mc.pos = Vector2i(12 + j, 3 + j * 3)
			st.combatants[mc.id] = mc
		eng.start_combat()
		var turns := 0
		while st.in_combat and turns < 60:
			var cur = eng.current()
			ai.run_turn(cur)
			if st.in_combat and eng.current().get("id", "") == cur.id:
				eng.end_turn()
			if eng.side_defeated() != "":
				eng.end_combat()
			turns += 1
		rounds += turns
		check(turns > 0, "%s: a fight ran" % mid)
	print("   (%d turns of AI fights across the 25 new monsters)" % rounds)

# ---------------------------------------------------------------- monster editor
func _editor() -> void:
	print("== monster editor")
	var ui := Control.new()
	add_child(ui)
	var ed := MonsterEditor.new({})
	ui.add_child(ed)
	await get_tree().process_frame
	ed.d.name = "zz Content Test Wyrmling"
	ed.d.hp = 60
	ed.d.cr = 3
	ed.d.scores.dex = 14
	ed.d.scores.con = 16
	ed.d.swim = 30
	ed.d.climb = 20
	ed.d.alignment = "chaotic evil"
	ed.d.senses = "darkvision 60 ft., passive Perception 14"
	ed.d.languages = "Draconic"
	ed.d.saves.dex = 4   # as if ticked
	ed.skills_txt = "Stealth +4, Sleight of Hand +4, Perception +4"
	ed.d.traits.append({"name": "Cold Blooded", "desc": "Advantage on saves against being frightened."})
	# On-hit condition and extra damage on the attack.
	var a0: Dictionary = ed.attacks[0]
	a0.name = "Bite"
	ed._oh(a0).condition = "prone"
	ed._oh(a0).save = "str"
	ed._oh(a0).dc = 13
	MonsterEditor._apply_damage(ed._oh(a0), "1d6", "poison")
	ed._oh(a0).half_on_save = true
	# A second attack with nothing special must not grow an on_hit record.
	ed.attacks.append(ed._new_attack())
	ed.attacks[1].name = "Claw"
	# A breath weapon.
	var br: Dictionary = ed._new_save()
	br.name = "Frost Breath"
	br.save = "con"
	br.dc = 14
	br.area = {"shape": "cone", "size": 30}
	MonsterEditor._apply_damage(br, "6d6", "cold")
	br.recharge = 5
	br.condition = "restrained"
	br.duration_rounds = 10
	br.save_ends = true
	ed.save_acts.append(br)
	# A gaze: one target, a condition only.
	var gz: Dictionary = {"name": "Dread Gaze", "kind": "save", "save": "wis", "dc": 12, "range": 30, "condition": "frightened", "duration_rounds": 10, "save_ends": true}
	ed.save_acts.append(gz)
	ed._save()
	var found := ""
	for id in Data.custom_monsters:
		if Data.custom_monsters[id].name == "zz Content Test Wyrmling":
			found = id
	check(found != "", "the monster saved and registered")
	if found == "":
		ui.queue_free()
		return
	var m: Dictionary = Data.monster(found)
	check(m.saves.get("dex", -1) == 4 and m.saves.size() == 1, "saving throws saved (only proficient ones)")
	check(m.skills == {"stealth": 4, "sleight_of_hand": 4, "perception": 4}, "skills parsed from the line (%s)" % str(m.skills))
	check(m.swim == 30 and m.climb == 20 and m.alignment == "chaotic evil" and m.languages == "Draconic", "swim, climb, alignment and languages saved")
	check(m.senses == "darkvision 60 ft., passive Perception 14", "senses saved as typed")
	check(m.traits.size() == 1 and m.traits[0].name == "Cold Blooded", "free-text trait saved")
	var bite: Dictionary = {}
	var claw: Dictionary = {}
	var frost: Dictionary = {}
	var dread: Dictionary = {}
	for a in m.actions:
		match a.name:
			"Bite": bite = a
			"Claw": claw = a
			"Frost Breath": frost = a
			"Dread Gaze": dread = a
	check(bite.get("on_hit", {}).get("condition", "") == "prone" and bite.on_hit.save == "str" and bite.on_hit.dc == 13, "on-hit condition and save saved")
	check(bite.on_hit.get("damage", [{}])[0].get("dice", "") == "1d6" and bite.on_hit.get("half_on_save", false), "on-hit extra damage saved")
	check(not claw.has("on_hit"), "an attack with no extras has no on_hit record")
	check(frost.get("kind", "") == "save" and frost.recharge == 5 and frost.area.shape == "cone" and frost.damage[0].dice == "6d6" and frost.condition == "restrained", "save ability saved with area, recharge and condition")
	check(not dread.has("damage") and not dread.has("area") and dread.range == 30 and dread.condition == "frightened", "a condition-only gaze needs no damage or area")
	# The engine reads it all.
	var st = EngineBase.new_state(20, 14)
	var eng = CombatEngine.new(st)
	var mc = CombatantFactory.from_monster(eng.new_id("m"), found)
	check(mc.attacks.size() == 2 and mc.mactions.size() == 2, "the combatant has two attacks plus the breath and the gaze (%d, %d)" % [mc.attacks.size(), mc.mactions.size()])
	var has_breath := false
	for a in mc.mactions:
		if str(a.get("name", "")) == "Frost Breath":
			has_breath = true
	check(has_breath, "Frost Breath is one of its actions")
	# Reopen it: the editor shows what was saved and saving again changes nothing.
	var ed2 := MonsterEditor.new(Data.monster(found))
	ui.add_child(ed2)
	await get_tree().process_frame
	check(ed2.editing_id == found and ed2.attacks.size() == 2 and ed2.save_acts.size() == 2 and ed2.d.traits.size() == 1, "reopening finds two attacks, two save abilities and the trait")
	check(ed2.skills_txt.find("Stealth +4") >= 0 and ed2.d.saves.has("dex"), "reopening shows the skills and saves")
	ed2._save()
	var m2: Dictionary = Data.monster(found)
	check(JSON.stringify(m2.actions.map(func(a): return a.name)) == JSON.stringify(m.actions.map(func(a): return a.name)) and m2.skills == m.skills and m2.saves == m.saves, "saving again keeps everything")
	# Bad input is refused with a message and nothing is lost.
	var ed3 := MonsterEditor.new(Data.monster(found))
	ui.add_child(ed3)
	await get_tree().process_frame
	ed3.skills_txt = "Basketweaving +3"
	ed3._save()
	check(is_instance_valid(ed3) and not ed3.msg.text.is_empty(), "an unknown skill is refused with a message")
	ed3.skills_txt = "Stealth"
	ed3._save()
	check(not ed3.msg.text.is_empty() and ed3.msg.text.find("no bonus") >= 0, "a skill without a bonus is refused")
	ed3.skills_txt = "Stealth +4"
	ed3.save_acts[0].damage[0].dice = "lots"
	ed3._save()
	check(ed3.msg.text.find("6d6") >= 0 or ed3.msg.text.find("must look like") >= 0, "bad breath damage is refused")
	ed3.save_acts[0].damage[0].dice = "6d6"
	ed3.d.traits[0].name = ""
	ed3._save()
	check(ed3.msg.text.find("trait needs a name") >= 0, "a nameless trait is refused")
	ed3.queue_free()
	# Copying a bestiary monster keeps its save abilities, saves, skills and on-hit riders.
	var dragon := MonsterEditor.new(Data.monster("young_green_dragon").duplicate(true))
	ui.add_child(dragon)
	await get_tree().process_frame
	check(dragon.save_acts.size() == 1 and dragon.save_acts[0].name == "Poison Breath" and dragon.d.saves.has("con") and dragon.d.skills.has("perception"), "a copied dragon's breath, saves and skills show up in the editor")
	var spider := MonsterEditor.new(Data.monster("giant_spider").duplicate(true))
	ui.add_child(spider)
	await get_tree().process_frame
	check(spider.attacks[0].get("on_hit", {}).get("save", "") == "con" and spider.d.traits.size() == 3, "a copied spider's poison rider and traits show up")
	dragon.d.name = "zz Content Test Dragon"
	dragon.d.id = ""
	dragon.d.erase("id")
	dragon._save()
	var dfound := ""
	for id in Data.custom_monsters:
		if Data.custom_monsters[id].name == "zz Content Test Dragon":
			dfound = id
	check(dfound != "", "the copied dragon saved as a new monster")
	if dfound != "":
		var br2: Dictionary = {}
		for a in Data.monster(dfound).actions:
			if a.name == "Poison Breath":
				br2 = a
		check(br2.get("recharge", 0) == 5 and br2.get("area", {}).get("size", 0) == 30 and br2.damage[0].dice == "12d6" and br2.get("half_on_save", false), "its Poison Breath survived the round trip")
		check(Data.monster(dfound).traits.size() == 1 and Data.monster(dfound).traits[0].get("tag", "") == "amphibious", "and its tagged trait kept the tag")
		CharacterStore.delete_custom_monster(dfound)
	CharacterStore.delete_custom_monster(found)
	ui.queue_free()
