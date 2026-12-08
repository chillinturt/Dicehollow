extends Node
## Character builder skill and expertise limits (Progression.skill_pools / proficiency_problem) and the
## builder refusing to save an unfinished sheet.

var passed := 0
var failed := 0

func check(cond: bool, what: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", what)

func _ready() -> void:
	# Every premade is a legal build.
	for p in CharacterStore.premades():
		var why := Progression.proficiency_problem(p)
		check(why == "", "premade %s: %s" % [p.name, why])
	# Fighter (2 from list), human, soldier (athletics, intimidation).
	var f := Rules.new_character()
	f.merge({"race": "human", "background": "soldier", "classes": [{"id": "fighter", "level": 1, "subclass": ""}], "skills": []}, true)
	check(Progression.skill_choice_count(f) == 2, "fighter chooses 2")
	check(Progression.proficiency_problem(f).begins_with("Choose 2 more"), "no skills chosen is refused")
	f.skills = ["perception"]
	check(Progression.proficiency_problem(f).begins_with("Choose 1 more"), "one short is refused")
	f.skills = ["perception", "survival"]
	check(Progression.proficiency_problem(f) == "", "two from the list is fine")
	f.skills = ["perception", "survival", "acrobatics"]
	check(Progression.proficiency_problem(f) != "", "a third skill is refused")
	f.skills = ["perception", "arcana"]
	check(Progression.proficiency_problem(f) != "", "a skill off the fighter list is refused")
	f.skills = ["perception", "athletics", "survival"]
	check(Progression.chosen_skills(f) == ["perception", "survival"], "a background skill doesn't use a choice")
	check(Progression.proficiency_problem(f) == "", "background duplicate ignored")
	# Half-elf rogue 1: 4 rogue + 2 any; 2 expertise.
	var r := Rules.new_character()
	r.merge({"race": "half_elf", "background": "criminal", "classes": [{"id": "rogue", "level": 1, "subclass": ""}], "skills": []}, true)
	check(Progression.skill_choice_count(r) == 6, "half-elf rogue chooses 6")
	r.skills = ["acrobatics", "athletics", "insight", "perception", "arcana", "history"]
	r.expertise = ["perception"]
	check(Progression.proficiency_problem(r).contains("Expertise"), "one expertise short is refused")
	r.expertise = ["perception", "thieves_tools"]
	check(Progression.proficiency_problem(r) == "", "thieves' tools counts as an expertise choice")
	r.expertise = ["perception", "stealth", "arcana"]
	check(Progression.proficiency_problem(r).begins_with("Too much"), "three expertise at rogue 1 is refused")
	r.expertise = ["perception", "medicine"]
	check(Progression.proficiency_problem(r).contains("needs proficiency"), "expertise without proficiency is refused")
	# Matching: a skill on two lists goes where it leaves room.
	var pools := [{"count": 1, "list": ["arcana", "history"]}, {"count": 1, "list": ["arcana"]}]
	check(Progression.skills_placed(pools, ["arcana", "history"]) == 2, "arcana moves to the arcana-only slot")
	check(Progression.skills_placed(pools, ["history", "arcana", "nature"]) == 2, "nature has no slot")
	# Multiclass into rogue adds one rogue skill.
	var mc := Rules.new_character()
	mc.merge({"race": "human", "background": "soldier", "classes": [{"id": "fighter", "level": 3, "subclass": ""}, {"id": "rogue", "level": 1, "subclass": ""}]}, true)
	check(Progression.skill_choice_count(mc) == 3, "fighter/rogue chooses 3")
	# Skill Expert adds one any skill.
	var se := f.duplicate(true)
	se.race = "variant_human"
	se.feats = ["skill_expert"]
	check(Progression.skill_choice_count(se) == 4, "variant human + Skill Expert fighter chooses 4")
	await _builder()
	print("skill_choice_test: %d passed, %d failed" % [passed, failed])
	get_tree().quit(1 if failed > 0 else 0)

func _builder() -> void:
	var ce = load("res://scenes/characters.tscn").instantiate()
	add_child(ce)
	await get_tree().process_frame
	ce._new_char()
	var before: int = CharacterStore.list_characters().size()
	ce.ch.name = "Skill Test Unfinished"
	ce.ch.skills = []
	ce._save()
	check(CharacterStore.list_characters().size() == before, "builder won't save a sheet with skills unchosen")
	check(ce.title_lbl.text.begins_with("Not saved"), "builder says why it didn't save")
	check(ce.tabs.get_tab_title(ce.tabs.current_tab) == "Skills", "builder shows the Skills tab")
	# Fill the choices from the class list and save.
	var need := Progression.skill_choice_count(ce.ch)
	var auto := Progression.auto_skills(ce.ch)
	for s in Data.cls(ce.ch.classes[0].id).skill_list:
		if ce.ch.skills.size() < need and not s in auto:
			ce.ch.skills.append(s)
	ce._rebuild()
	var lim := Progression.expertise_limit(ce.ch)
	ce.ch.alignment = "ng"   # the alignment picker is required too (alignment_test covers it)
	ce._save()
	check(lim > 0 or CharacterStore.list_characters().size() == before + 1, "builder saves a complete sheet")
	if str(ce.ch.get("id", "")) != "":
		CharacterStore.delete_character(ce.ch.id)
	ce.queue_free()
	await get_tree().process_frame
