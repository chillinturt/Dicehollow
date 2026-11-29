extends Node
## Repro: changing a "+1" ability dropdown in the character editor should change the final score.

var fails := 0

func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1

func _opts_with(root: Node, text: String) -> Array:
	var out: Array = []
	for o in root.find_children("*", "OptionButton", true, false):
		if o.item_count > 0 and o.get_item_text(o.selected).begins_with(text) and o.is_visible_in_tree():
			out.append(o)
	return out

func _pick(o: OptionButton, meta) -> void:
	for i in o.item_count:
		if o.get_item_metadata(i) == meta:
			o.select(i)
			o.item_selected.emit(i)
			return

func _ready() -> void:
	var ed = load("res://scripts/ui/character_editor.gd").new()
	add_child(ed)
	await get_tree().process_frame
	for race in ["variant_human", "half_elf"]:
		ed.ch = Rules.new_character()
		ed.ch.race = race
		ed._ensure_fields()
		ed._rebuild()
		await get_tree().process_frame
		var before := Rules.final_scores(ed.ch)
		var first: String = ed.ch.race_asi_choice[0]
		var opts := []
		for o in ed.tabs.find_children("*", "OptionButton", true, false):
			if o.item_count == 6 or o.item_count == 5:
				if str(o.get_item_metadata(o.selected)) == first:
					opts.append(o)
		print("%s: choices %s, found %d dropdowns" % [race, ed.ch.race_asi_choice, opts.size()])
		if opts.size() > 0:
			_pick(opts[0], "wis")
			await get_tree().process_frame
			var after := Rules.final_scores(ed.ch)
			print("   now %s  wis %d -> %d  %s %d -> %d" % [ed.ch.race_asi_choice, before.wis, after.wis, first, before[first], after[first]])
			check(after.wis == before.wis + 1, race + ": wis went up")
	# ASI row in Classes & Feats.
	ed.ch = Rules.new_character()
	ed.ch.classes = [{"id": "cleric", "level": 4, "subclass": "life"}]
	ed._ensure_fields()
	ed._rebuild()
	await get_tree().process_frame
	var b2 := Rules.final_scores(ed.ch)
	var plus := []
	for o in ed.tabs.find_children("*", "OptionButton", true, false):
		if o.item_count > 0 and o.get_item_text(o.selected) == "+1 STR":
			plus.append(o)
	print("ASI: entries %s, found %d +1 STR dropdowns" % [ed.ch.asi, plus.size()])
	if plus.size() > 0:
		_pick(plus[0], "wis")
		await get_tree().process_frame
		var a2 := Rules.final_scores(ed.ch)
		print("   now %s  wis %d -> %d  str %d -> %d" % [ed.ch.asi, b2.wis, a2.wis, b2.str, a2.str])
		check(a2.wis == b2.wis + 1 and a2.str == b2.str - 1, "ASI: str -> wis")
		# Does it survive switching tabs / rebuilding / saving?
		ed._rebuild()
		await get_tree().process_frame
		var a3 := Rules.final_scores(ed.ch)
		print("   after rebuild %s wis %d" % [ed.ch.asi, a3.wis])
		check(a3.wis == a2.wis, "ASI: survives a rebuild")
	print("== unsaved changes guard")
	check(ed.dirty and ed.title_lbl.text.ends_with(ed.UNSAVED), "edit marks the sheet unsaved (%s)" % ed.title_lbl.text)
	var ran := [0]
	ed._guard_unsaved(func(): ran[0] += 1)
	var dlg: ConfirmationDialog = null
	for n in ed.get_children():
		if n is ConfirmationDialog:
			dlg = n
	check(dlg != null and ran[0] == 0, "leaving with unsaved edits asks first")
	if dlg:
		dlg.canceled.emit()
		check(ran[0] == 0 and ed.dirty, "Stay here keeps the edits")
	await get_tree().process_frame
	ed._guard_unsaved(func(): ran[0] += 1)
	for n in ed.get_children():
		if n is ConfirmationDialog and not n.is_queued_for_deletion():
			dlg = n
	dlg.custom_action.emit("discard")
	check(ran[0] == 1 and not ed.dirty, "Discard goes on")
	ed._guard_unsaved(func(): ran[0] += 1)
	check(ran[0] == 2, "no prompt when nothing is unsaved")
	print("FAILS: %d" % fails)
	get_tree().quit(1 if fails > 0 else 0)
