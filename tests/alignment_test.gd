extends Node
## Armory rework chat 1, the alignment foundation: a required 3×3 picker in the builder, two-letter codes on
## sheets and creatures (Rules "alignment"), monster texts parsed and rolled at spawn, old sheets asked once,
## alignment shown on the tooltip / inspect card / sheet / monster editor, and Feywild's good/evil checks on top.
## Run: Godot --headless --path . res://tests/alignment_test.tscn

var errors := 0
var made: Array = []   # character files this test wrote (deleted at the end)

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _ready() -> void:
	_codes()
	_monsters()
	_sheets()
	await _builder()
	await _session()
	_monster_editor()
	for id in made:
		CharacterStore.delete_character(id)
	print("alignment_test: %s" % ("all passed" if errors == 0 else "%d FAILED" % errors))
	get_tree().quit(1 if errors > 0 else 0)

# ---------------------------------------------------------------- codes

func _codes() -> void:
	print("== codes, texts and steps")
	check(Rules.ALIGNMENTS.size() == 9 and Rules.ALIGN_NAMES.size() == 10, "nine alignments plus unaligned")
	var texts := {"lg": "lg", "Chaotic Good-ish": "cg", "Neutral Good": "ng", "N": "nn", "true neutral": "nn", "Neutral": "nn",
		"Lawful": "ln", "good": "ng", "evil": "ne", "LE": "le", "c.e.": "ce", "unaligned": "u", "Lawful neutral": "ln",
		"chaotic evil": "ce", "any alignment": "", "": "", "banana": "", "neutral good (50%) or neutral evil (50%)": ""}
	for t in texts:
		check(Rules.alignment_code(t) == texts[t], "\"%s\" reads as \"%s\" (got \"%s\")" % [t, texts[t], Rules.alignment_code(t)])
	check(Rules.alignment_guess("unaligned") == "", "a hero's notes never guess \"unaligned\"")
	check(Rules.alignment_steps("lg", "ng") == 1 and Rules.alignment_steps("lg", "ln") == 1, "LG is one step from NG and LN")
	check(Rules.alignment_steps("lg", "nn") == 2 and Rules.alignment_steps("lg", "ce") == 4 and Rules.alignment_steps("ne", "ne") == 0, "LG-N 2, LG-CE 4, same 0")
	check(Rules.alignment_steps("u", "lg") == -1 and Rules.alignment_steps("", "lg") == -1, "unaligned or none has no steps")
	var ng := Rules.alignment_choices("any non-good alignment")
	check(ng.size() == 6 and not ng.any(func(a): return a.ends_with("g")), "any non-good: the six without good (%s)" % str(ng))
	var nl := Rules.alignment_choices("any non-lawful alignment")
	check(nl.size() == 6 and not nl.any(func(a): return a.begins_with("l")), "any non-lawful: the six without lawful")
	check(Rules.alignment_choices("any evil alignment") == ["le", "ne", "ce"], "any evil: LE, NE, CE")
	check(Rules.alignment_choices("any chaotic alignment") == ["cg", "cn", "ce"], "any chaotic: CG, CN, CE")
	check(Rules.alignment_choices("any alignment").size() == 9, "any alignment: all nine")
	check(Rules.alignment_choices("neutral good (50%) or neutral evil (50%)") == ["ng", "ne"], "\"X or Y\" offers both")
	var c := {"alignment": "cg"}
	check(Rules.is_good(c) and Rules.is_chaotic(c) and not Rules.is_lawful(c) and not Rules.is_evil(c) and not Rules.is_neutral(c), "CG: good and chaotic, not neutral")
	check(Rules.is_neutral({"alignment": "ln"}) and Rules.is_neutral({"alignment": "nn"}) and not Rules.is_neutral({"alignment": "u"}), "LN and N count as neutral; unaligned does not")
	check(Rules.is_evil({"alignment": "Lawful Evil"}), "old free text still answers good/evil")

# ---------------------------------------------------------------- monsters

func _monsters() -> void:
	print("== every monster file")
	var dir := DirAccess.open("res://data")
	var n := 0
	var bad: Array = []
	var beasts_bad: Array = []
	for f in dir.get_files():
		if not (f.begins_with("monsters") and f.ends_with(".json")):
			continue
		var data = JSON.parse_string(FileAccess.get_file_as_string("res://data/" + f))
		if not data is Array:
			bad.append(f + " (not a list)")
			continue
		for m in data:
			n += 1
			var opts := Rules.alignment_choices(str(m.get("alignment", "")))
			if opts.is_empty():
				bad.append("%s: \"%s\"" % [m.id, m.get("alignment", "")])
				continue
			for i in 3:
				var code := Rules.monster_alignment(m, "m%d" % i)
				if not code in opts:
					bad.append("%s rolled %s" % [m.id, code])
			# Beasts are unaligned, except the few the Monster Manual gives one (giant eagle: neutral good).
			if str(m.get("type", "")) == "beast" and Rules.monster_alignment(m, "x") != "u" and not m.id in ["giant_eagle", "giant_owl", "giant_elk"]:
				beasts_bad.append(m.id)
	check(n > 150 and bad.is_empty(), "all %d monsters parse to a valid code that fits their text %s" % [n, str(bad.slice(0, 8))])
	check(beasts_bad.is_empty(), "every beast is unaligned %s" % str(beasts_bad))
	# "any" texts: per creature, kept by its id, spread across the allowed codes.
	var m := {"id": "zz_bandit", "alignment": "any non-lawful alignment", "type": "humanoid"}
	check(Rules.monster_alignment(m, "e7") == Rules.monster_alignment(m, "e7"), "the same creature keeps its roll")
	var seen := {}
	for i in 60:
		seen[Rules.monster_alignment(m, "e%d" % i)] = true
	check(seen.size() >= 4 and not seen.keys().any(func(a): return a.begins_with("l")), "60 bandits spread over %d non-lawful alignments" % seen.size())
	var commoner_seen := {}
	for i in 40:
		commoner_seen[CombatantFactory.from_monster("e%d" % i, "commoner").alignment] = true
	check(commoner_seen.size() >= 5 and commoner_seen.keys().all(func(a): return a in Rules.ALIGNMENTS), "commoners (any alignment) get real codes at spawn (%d kinds)" % commoner_seen.size())
	var gob := CombatantFactory.from_monster("e1", "goblin")
	check(gob.alignment == "ne" and Rules.is_evil(gob) and Feywild.is_evil(gob), "a goblin spawns neutral evil, and Feywild sees it as evil")
	var wolf := CombatantFactory.from_monster("e2", "wolf")
	check(wolf.alignment == "u" and not Feywild.is_good(wolf) and not Feywild.is_evil(wolf), "a wolf is unaligned: neither good nor evil")
	# Old saved monsters with no code still answer from their data.
	check(Rules.alignment_of({"monster_id": "goblin"}) == "ne", "a creature saved before codes reads its data's alignment")

# ---------------------------------------------------------------- sheets

func _sheets() -> void:
	print("== sheets, premades and starters")
	for p in CharacterStore.premades() + CharacterStore.starters():
		check(str(p.get("alignment", "")) in Rules.ALIGNMENTS, "%s has an alignment (%s)" % [p.name, p.get("alignment", "")])
	check(Rules.new_character().alignment == "" and Rules.alignment_missing(Rules.new_character()), "a new character starts with none picked")
	var old := Rules.new_character()
	old.alignment = "Chaotic Good-ish"
	var c := CombatantFactory.from_character("p1", old, 1)
	check(c.alignment == "cg" and Rules.alignment_missing(old), "an old sheet's text plays as its guess (cg) but still needs confirming")
	old.alignment = ""
	var c2 := CombatantFactory.from_character("p2", old, 1)
	check(c2.alignment == "" and Feywild.is_good(c2), "a hero with nothing picked has no code, and the Feywild still treats them as good")
	old.alignment = "ce"
	var c3 := CombatantFactory.from_character("p3", old, 1)
	check(not Feywild.is_good(c3) and Feywild.is_evil(c3), "a chaotic evil hero is evil to the Feywild")

# ---------------------------------------------------------------- builder

func _old_sheet(id: String, text: String) -> Dictionary:
	var ch: Dictionary = CharacterStore.premades()[3].duplicate(true)
	ch.id = id
	ch.name = "zz Align " + id
	ch.alignment = text
	CharacterStore.save_character(ch)
	made.append(id)
	return ch

func _dialogs(root: Node) -> Array:
	return root.find_children("AlignmentDialog", "", true, false).filter(func(d): return is_instance_valid(d) and not d.is_queued_for_deletion())

func _builder() -> void:
	print("== the builder")
	_old_sheet("zz_align_text", "Chaotic Good-ish")
	_old_sheet("zz_align_blank", "")
	var loaded := CharacterStore.get_character("zz_align_text")
	check(str(loaded.get("alignment", "")) == "Chaotic Good-ish", "an old sheet loads with its text kept")
	var ce = load("res://scenes/characters.tscn").instantiate()
	add_child(ce)
	await _frames(2)
	# A new character: the grid replaces the text box, and Save needs a pick.
	ce._new_char()
	await _frames(1)
	var grids: Array = ce.tabs.find_children("AlignmentGrid", "", true, false)
	check(grids.size() == 1 and grids[0].get_child_count() == 9, "the Basics tab has the 3×3 alignment grid")
	var boxes: Array = ce.tabs.find_children("*", "LineEdit", true, false).filter(func(e): return "Neutral Good" in str(e.placeholder_text))
	check(boxes.is_empty(), "the free-text alignment box is gone")
	ce.ch.name = "zz Align New"
	var need := Progression.skill_choice_count(ce.ch)
	var auto := Progression.auto_skills(ce.ch)
	for s in Data.cls(ce.ch.classes[0].id).skill_list:
		if ce.ch.skills.size() < need and not s in auto:
			ce.ch.skills.append(s)
	ce._rebuild()
	await _frames(1)
	var before: int = CharacterStore.list_characters().size()
	ce.tabs.current_tab = 0
	for t in ce.tabs.get_tab_count():
		if ce.tabs.get_tab_title(t) == "Skills":
			ce.tabs.current_tab = t
	ce._save()
	check(CharacterStore.list_characters().size() == before and "alignment" in str(ce.title_lbl.text), "Save refuses without an alignment (%s)" % ce.title_lbl.text)
	check(ce.tabs.get_tab_title(ce.tabs.current_tab) == "Basics", "and shows the Basics tab")
	var note: Array = ce.tabs.find_children("AlignmentNote", "", true, false)
	check(note.size() == 1 and "needed" in str(note[0].text), "the note under the grid says a pick is needed")
	var btns: Array = ce.tabs.find_children("Align_le", "", true, false)
	check(btns.size() == 1, "each square is a button (Align_le)")
	if btns.size() == 1:
		btns[0].button_pressed = true
		btns[0].pressed.emit()
	check(ce.ch.alignment == "le" and "Lawful evil" in str(note[0].text), "pressing Lawful evil picks le and names it")
	ce._save()
	var new_id := str(ce.ch.get("id", ""))
	if new_id != "":
		made.append(new_id)
	check(new_id != "" and CharacterStore.get_character(new_id).get("alignment", "") == "le", "with a pick it saves, as the code")
	# Opening an old character asks once, guessing from its text.
	ce.ask_alignment = true
	ce._reload_list("zz_align_text")
	ce._open_id("zz_align_text")
	await _frames(2)
	var dl := _dialogs(ce)
	check(dl.size() == 1, "opening an old character asks for its alignment")
	if dl.size() == 1:
		var ok: Button = dl[0].find_child("ConfirmAlignment", true, false)
		var cg: Button = dl[0].find_child("Align_cg", true, false)
		check(ok != null and not ok.disabled and cg != null and cg.button_pressed, "\"Chaotic Good-ish\" preselects Chaotic good, ready to confirm")
		if ok:
			ok.pressed.emit()
		await _frames(2)
	check(CharacterStore.get_character("zz_align_text").get("alignment", "") == "cg" and ce.ch.alignment == "cg", "Confirm writes cg into the file and the open sheet")
	check(_dialogs(ce).is_empty(), "the window closes")
	ce._open_id("zz_align_blank")
	await _frames(2)
	dl = _dialogs(ce)
	if dl.size() == 1:
		var ok2: Button = dl[0].find_child("ConfirmAlignment", true, false)
		check(ok2 != null and ok2.disabled, "a blank old sheet has nothing preselected, so Confirm waits for a pick")
		var later: Button = dl[0].find_child("LaterAlignment", true, false)
		if later:
			later.pressed.emit()
		await _frames(2)
	else:
		check(false, "a blank old sheet is asked too")
	check(CharacterStore.get_character("zz_align_blank").get("alignment", "x") == "", "Not now leaves the file alone")
	ce._open_id("zz_align_text")
	ce._open_id("zz_align_blank")
	await _frames(2)
	check(_dialogs(ce).is_empty(), "and isn't asked again on this visit")
	ce.queue_free()
	await _frames(1)

# ---------------------------------------------------------------- in a game

func _session() -> void:
	print("== in a game")
	Session.start_offline("DM", 20, 12)
	var sh := _old_sheet("zz_align_game", "")
	var cid := Session.add_character(sh, 1, Vector2i(3, 3))
	var c: Dictionary = Session.engine.C(cid)
	check(c.alignment == "" and Rules.alignment_missing(Session.sheets[cid]), "an old hero joins with no alignment")
	Session.request({"type": "set_alignment", "cid": cid, "code": "xx"})
	check(c.alignment == "" and not c.get("align_asked", false), "a made-up code is refused")
	c.owner = 2
	Session._handle(2, {"type": "set_alignment", "cid": "nobody", "code": "lg"})
	var gid := Session.add_monster("goblin", Vector2i(8, 8))
	Session._handle(2, {"type": "set_alignment", "cid": gid, "code": "lg"})
	check(Session.engine.C(gid).alignment == "ne", "a player can't set a monster's alignment")
	c.owner = 1
	# The battle screen asks the owner once.
	var b: Node = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await _frames(3)
	b.ask_alignment = true
	b.control_cid = cid
	b._alignment_check()
	await _frames(1)
	var dl := _dialogs(b)
	check(dl.size() == 1, "the game screen asks the hero's player for an alignment")
	if dl.size() == 1:
		var cn: Button = dl[0].find_child("Align_cn", true, false)
		var ok: Button = dl[0].find_child("ConfirmAlignment", true, false)
		if cn and ok:
			cn.button_pressed = true
			cn.pressed.emit()
			check(not ok.disabled, "picking a square enables Confirm")
			ok.pressed.emit()
		await _frames(2)
	c = Session.engine.C(cid)
	check(c.alignment == "cn" and Session.sheets[cid].alignment == "cn", "Confirm sets it on the creature and the sheet")
	check(CharacterStore.get_character("zz_align_game").get("alignment", "") == "cn", "and saves it into the character file")
	b._alignment_check()
	await _frames(1)
	check(_dialogs(b).is_empty(), "no second ask")
	check("Chaotic neutral" in b._creature_tip(c), "the token tooltip shows the alignment")
	check("Neutral evil" in b._creature_tip(Session.engine.C(gid)), "monsters' tooltips too")
	b.selected_cid = gid
	b._refresh_ui()
	await _frames(1)
	var found: bool = b.inspect_box.find_children("*", "Label", true, false).any(func(l): return "Neutral evil" in str(l.text))
	check(found, "the inspect card names the monster's alignment")
	var sheet_win = b._open_sheet(cid)
	await _frames(1)
	if sheet_win:
		var hdr: bool = sheet_win.find_children("*", "Label", true, false).any(func(l): return "Chaotic neutral" in str(l.text))
		check(hdr, "the character sheet's header shows it")
		sheet_win.close()
	# "Not now" stops asking for good (saved on the creature).
	var sh2 := _old_sheet("zz_align_game2", "")
	var cid2 := Session.add_character(sh2, 1, Vector2i(4, 4))
	b._alignment_check()
	await _frames(1)
	dl = _dialogs(b)
	check(dl.size() == 1, "a second old hero is asked")
	if dl.size() == 1:
		var later: Button = dl[0].find_child("LaterAlignment", true, false)
		if later:
			later.pressed.emit()
		await _frames(2)
	check(Session.engine.C(cid2).get("align_asked", false) and Session.engine.C(cid2).alignment == "", "Not now marks it asked and leaves it blank")
	b._align_shown.clear()
	b._alignment_check()
	await _frames(1)
	check(_dialogs(b).is_empty(), "and it isn't asked again, even after the screen forgets")
	b.queue_free()
	await _frames(1)
	Session.leave()

# ---------------------------------------------------------------- monster editor

func _monster_editor() -> void:
	print("== the monster editor")
	var ed := MonsterEditor.new(Data.monster("goblin"))
	add_child(ed)
	var o: OptionButton = ed.find_child("AlignmentOption", true, false)
	check(o != null and o.get_item_text(o.selected).to_lower() == "neutral evil", "a goblin opens on Neutral evil")
	var texts: Array = []
	if o:
		for i in o.item_count:
			texts.append(o.get_item_text(i).to_lower())
	check("any non-lawful alignment" in texts and "unaligned" in texts and texts.size() >= 19, "the list has the nine, unaligned and the \"any\" kinds")
	var ed2 := MonsterEditor.new({"name": "zz Old", "alignment": "usually chaotic neutral"})
	add_child(ed2)
	var o2: OptionButton = ed2.find_child("AlignmentOption", true, false)
	check(o2 != null and o2.get_item_text(o2.selected) == "usually chaotic neutral", "a custom monster's own text stays selectable")
	ed.queue_free()
	ed2.queue_free()
