extends Node
## Headless: the Characters screen's library (folders, favourites, search, sort, grouping, Select mode,
## delete confirmation) and its narrow phone layout. Uses its own library file and "zz_libtest_*" sheets,
## which it deletes at the end.
## Run: --headless --path . res://tests/character_library_test.tscn

var fails := 0
var made: Array = []

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

func _frames(n := 2) -> void:
	for i in n:
		await get_tree().process_frame

func _sheet(id: String, nm: String, cls: String, lv: int, race := "human") -> Dictionary:
	var c := Rules.new_character()
	c.id = id
	c.name = nm
	c.race = race
	c.subrace = ""
	c.classes = [{"id": cls, "level": lv, "subclass": ""}]
	return c

func _ready() -> void:
	CharacterLibrary.path = "user://zz_character_library_test.json"
	DirAccess.remove_absolute(CharacterLibrary.path)
	_core()
	_pickers()
	await _screen()
	for id in made:
		CharacterStore.delete_character(id)
	DirAccess.remove_absolute(CharacterLibrary.path)
	CharacterLibrary.path = CharacterLibrary.PATH
	print("character_library_test: %d failure(s)" % fails)
	get_tree().quit(1 if fails > 0 else 0)

func _core() -> void:
	print("== core")
	check(CharacterLibrary.file() == "user://zz_character_library_test.json", "a custom path is used as given")
	var lib := CharacterLibrary.load_lib()
	check(lib.folders.is_empty() and lib.sort == "name" and lib.group == "folder", "no file: an empty library")
	check(CharacterLibrary.add_folder(lib, "  Sunless   Citadel ") == "", "add a folder")
	check(lib.folders == ["Sunless Citadel"], "names are tidied (%s)" % [lib.folders])
	check(CharacterLibrary.add_folder(lib, "sunless citadel") != "", "no two folders with the same name (any case)")
	check(CharacterLibrary.add_folder(lib, "   ") != "", "a blank name is refused")
	check(CharacterLibrary.add_folder(lib, "No folder") != "", "\"No folder\" is reserved")
	CharacterLibrary.add_folder(lib, "Archive")
	CharacterLibrary.add_folder(lib, "Curse of Strahd")
	check(lib.folders == ["Archive", "Curse of Strahd", "Sunless Citadel"], "folders kept in name order")
	var a := _sheet("a1", "Aria", "wizard", 3, "elf")
	var b := _sheet("b2", "Borin", "cleric", 7, "dwarf")
	var c := _sheet("c3", "Cass", "rogue", 12)
	var d := _sheet("d4", "Dax", "fighter", 1)
	var chars := [d, c, b, a]
	CharacterLibrary.set_folder(lib, ["a1", "b2"], "Sunless Citadel")
	CharacterLibrary.set_folder(lib, ["c3"], "Nowhere")
	check(CharacterLibrary.folder_of(lib, "a1") == "Sunless Citadel" and CharacterLibrary.folder_of(lib, "c3") == "", "move into a folder; an unknown folder means none")
	check(CharacterLibrary.count_in(lib, chars, "Sunless Citadel") == 2, "count per folder")
	var gs := CharacterLibrary.groups(chars, lib)
	check(gs.map(func(g): return g.title) == ["Archive", "Curse of Strahd", "Sunless Citadel", "No folder"], "folder groups incl. empty ones, No folder last (%s)" % [gs.map(func(g): return g.title)])
	check(gs[2].chars.map(func(x): return x.name) == ["Aria", "Borin"], "characters inside a folder")
	check(CharacterLibrary.groups(chars, lib, "dwarf").map(func(g): return g.title) == ["Sunless Citadel"], "searching hides empty folders")
	check(CharacterLibrary.groups(chars, lib, "citadel cleric")[0].chars.map(func(x): return x.name) == ["Borin"], "every word must match (folder + class)")
	check(CharacterLibrary.groups(chars, lib, "level 12", "name", "none")[0].chars.map(func(x): return x.name) == ["Cass"], "search by level")
	check(CharacterLibrary.groups(chars, lib, "ELF", "name", "none")[0].chars.map(func(x): return x.name) == ["Aria"], "search ignores case, finds race")
	var names := func(key: String) -> Array:
		return CharacterLibrary.sorted(chars, lib, key).map(func(x): return x.name)
	check(names.call("name") == ["Aria", "Borin", "Cass", "Dax"], "sort by name")
	check(names.call("name_desc") == ["Dax", "Cass", "Borin", "Aria"], "sort by name, reversed")
	check(names.call("level_desc") == ["Cass", "Borin", "Aria", "Dax"], "sort by level, high first")
	check(names.call("level_asc") == ["Dax", "Aria", "Borin", "Cass"], "sort by level, low first")
	check(names.call("class") == ["Borin", "Dax", "Cass", "Aria"], "sort by class (cleric, fighter, rogue, wizard)")
	CharacterLibrary.set_favorite(lib, ["d4"], true)
	check(names.call("name") == ["Dax", "Aria", "Borin", "Cass"], "favourites come first")
	check(CharacterLibrary.matches(d, lib, "favourite"), "search finds favourites")
	CharacterLibrary.set_favorite(lib, ["d4"], false)
	check(not CharacterLibrary.is_favorite(lib, "d4"), "unfavourite")
	var cg := CharacterLibrary.groups(chars, lib, "", "name", "class")
	check(cg.map(func(g): return g.title) == ["Cleric", "Fighter", "Rogue", "Wizard"], "group by class")
	var lg := CharacterLibrary.groups(chars, lib, "", "name", "level")
	check(lg.map(func(g): return g.title) == ["Levels 1–4", "Levels 5–10", "Levels 11–16"], "group by level tier")
	check(lg[0].chars.map(func(x): return x.name) == ["Aria", "Dax"], "tier 1 members")
	check(CharacterLibrary.rename_folder(lib, "Sunless Citadel", "Archive") != "", "rename can't clash")
	lib.collapsed["folder:Sunless Citadel"] = true
	check(CharacterLibrary.rename_folder(lib, "Sunless Citadel", "Citadel") == "", "rename a folder")
	check(CharacterLibrary.folder_of(lib, "b2") == "Citadel" and lib.folders == ["Archive", "Citadel", "Curse of Strahd"], "its characters follow (%s)" % [lib.folders])
	check(CharacterLibrary.rename_folder(lib, "Citadel", "citadel") == "", "rename to a new case of the same name")
	CharacterLibrary.delete_folder(lib, "citadel")
	check(CharacterLibrary.folder_of(lib, "a1") == "" and not "citadel" in lib.folders, "deleting a folder keeps its characters, outside any folder")
	CharacterLibrary.set_folder(lib, ["a1"], "Archive")
	CharacterLibrary.set_favorite(lib, ["a1", "zz_gone"], true)
	check(CharacterLibrary.prune(lib, chars) and not "zz_gone" in lib.favorites and CharacterLibrary.is_favorite(lib, "a1"), "prune forgets deleted characters only")
	lib.sort = "level_desc"
	lib.group = "class"
	CharacterLibrary.save_lib(lib)
	var back := CharacterLibrary.load_lib()
	check(back.folders == lib.folders and back.folder_of == lib.folder_of and back.sort == "level_desc" and back.group == "class", "save and load round trip")
	var junk := {"folders": ["X", "x", "", "Y"], "folder_of": {"a": "X", "b": "Gone"}, "sort": "bogus", "group": 5}
	var f := FileAccess.open(CharacterLibrary.path, FileAccess.WRITE)
	f.store_string(JSON.stringify(junk))
	f.close()
	var tidy := CharacterLibrary.load_lib()
	check(tidy.folders == ["X", "Y"] and tidy.folder_of == {"a": "X"} and tidy.sort == "name" and tidy.group == "folder", "a damaged file is tidied on load (%s)" % [tidy])
	DirAccess.remove_absolute(CharacterLibrary.path)

func _screen() -> void:
	print("== screen")
	for s in [_sheet("zz_libtest_a", "zz Lib Aria", "wizard", 3, "elf"), _sheet("zz_libtest_b", "zz Lib Borin", "cleric", 7, "dwarf"),
			_sheet("zz_libtest_c", "zz Lib Cass", "rogue", 12)]:
		CharacterStore.save_character(s)
		made.append(s.id)
	var ce = load("res://scenes/characters.tscn").instantiate()
	ce.force_compact = 0
	add_child(ce)
	await _frames(3)
	check(ce.tree != null and ce.shown_ids.has("zz_libtest_a"), "the list shows saved characters")
	ce.search_box.text = "zz lib"
	ce._fill_tree()
	check(ce.shown_ids.size() == 3, "search narrows the list (%d)" % ce.shown_ids.size())
	check(ce.count_lbl.text.begins_with("3 of"), "count says how many match (%s)" % ce.count_lbl.text)
	ce.search_box.text = "zz lib dwarf"
	ce._fill_tree()
	check(ce.shown_ids == ["zz_libtest_b"], "two words narrow further")
	ce.search_box.text = "zz lib"
	ce._fill_tree()
	# A folder from the dialog, then move by the Move to menu.
	var dlg: ConfirmationDialog = ce._new_folder()
	await _frames()
	var e: LineEdit = dlg.find_children("*", "LineEdit", true, false)[0]
	e.text = "zz Lib Campaign"
	dlg.confirmed.emit()
	await _frames()
	check(CharacterLibrary.has_folder(ce.lib, "zz Lib Campaign"), "New folder dialog makes a folder")
	var dlg2: ConfirmationDialog = ce._new_folder()
	await _frames()
	dlg2.find_children("*", "LineEdit", true, false)[0].text = "ZZ LIB CAMPAIGN"
	dlg2.confirmed.emit()
	await _frames()
	var why: bool = is_instance_valid(dlg2) and dlg2.find_children("*", "Label", true, false).any(func(l): return l.text.contains("already"))
	check(why, "a clashing name keeps the dialog open and says why")
	dlg2.canceled.emit()
	ce._open_id("zz_libtest_a")
	var pm: PopupMenu = ce.move_btn.get_popup()
	ce._fill_move_menu(pm, ce._targets())
	var idx := -1
	for i in pm.item_count:
		if pm.get_item_text(i).ends_with("zz Lib Campaign"):
			idx = i
	check(idx >= 0, "Move to lists the folder")
	pm.index_pressed.emit(idx)
	await _frames()
	check(CharacterLibrary.folder_of(ce.lib, "zz_libtest_a") == "zz Lib Campaign", "Move to puts the open character in the folder")
	check(CharacterLibrary.folder_of(CharacterLibrary.load_lib(), "zz_libtest_a") == "zz Lib Campaign", "and it is saved")
	var folder_item: TreeItem = null
	for it in ce._items():
		var md = it.get_metadata(0)
		if md is Dictionary and md.get("group", "") == "zz Lib Campaign":
			folder_item = it
	check(folder_item != null and folder_item.get_child_count() == 1 and folder_item.get_text(0).contains("(1)"), "the folder row shows its character and count")
	# Collapse is remembered (not while searching: then every group is open).
	ce.search_box.text = ""
	ce._fill_tree()
	for it in ce._items():
		var md2 = it.get_metadata(0)
		if md2 is Dictionary and md2.get("group", "") == "zz Lib Campaign":
			folder_item = it
	folder_item.collapsed = true
	check(bool(ce.lib.collapsed.get("folder:zz Lib Campaign", false)), "closing a folder is remembered")
	ce._collapse_all(false)
	# Favourite.
	ce._toggle_favorite()
	check(CharacterLibrary.is_favorite(ce.lib, "zz_libtest_a") and ce.fav_btn.text.begins_with("★"), "Favourite button")
	check(ce._item_of("zz_libtest_a").get_text(0).contains("★"), "favourites are marked ★")
	ce._toggle_favorite()
	# Drag onto the folder (desktop).
	ce._move(["zz_libtest_b"], "zz Lib Campaign")
	check(CharacterLibrary.folder_of(ce.lib, "zz_libtest_b") == "zz Lib Campaign", "moving a second character")
	# Select mode: tick two, move both out, delete one with confirmation.
	ce.select_btn.button_pressed = true
	ce._toggle_select_mode()
	check(ce.select_mode and ce._item_of("zz_libtest_c").get_text(0).begins_with("☐"), "Select mode shows tick boxes")
	ce._toggle_checked("zz_libtest_b")
	ce._toggle_checked("zz_libtest_c")
	await _frames()
	check(ce._item_of("zz_libtest_c").get_text(0).begins_with("☑") and ce.del_btn.text == "🗑 Delete (2)", "ticked rows; Delete counts them (%s)" % ce.del_btn.text)
	check(ce.dup_btn.disabled, "Copy is off with several ticked")
	ce._fill_move_menu(pm, ce._targets())
	for i in pm.item_count:
		if pm.get_item_text(i).ends_with("No folder"):
			pm.index_pressed.emit(i)
	check(CharacterLibrary.folder_of(ce.lib, "zz_libtest_b") == "" and CharacterLibrary.folder_of(ce.lib, "zz_libtest_c") == "", "bulk move to No folder")
	ce.checked.erase("zz_libtest_b")
	ce._fill_tree()
	var del_dlg: ConfirmationDialog = ce._delete_ids_ask(ce._targets())
	await _frames()
	check(del_dlg != null and del_dlg.dialog_text.contains("zz Lib Cass"), "delete asks first, naming the character")
	del_dlg.canceled.emit()
	await _frames()
	check(FileAccess.file_exists(CharacterStore.CHAR_DIR + "/zz_libtest_c.json"), "cancel keeps the sheet")
	del_dlg = ce._delete_ids_ask(ce._targets())
	del_dlg.confirmed.emit()
	await _frames()
	check(not FileAccess.file_exists(CharacterStore.CHAR_DIR + "/zz_libtest_c.json") and not ce.shown_ids.has("zz_libtest_c"), "confirm deletes it")
	ce.select_btn.button_pressed = false
	ce._toggle_select_mode()
	check(not ce.select_mode and ce.checked.is_empty(), "leaving Select mode clears the ticks")
	# A new character made while looking at a folder is saved into it.
	ce._open_id("zz_libtest_a")
	ce._select_id("zz_libtest_a")
	ce._new_char()
	check(ce.pending_folder == "zz Lib Campaign", "New remembers the folder being looked at")
	var keep_folder: String = ce.pending_folder
	ce.ch = CharacterStore.premades()[0].duplicate(true)
	ce.ch.id = ""
	ce.ch.name = "zz Lib New"
	ce.pending_folder = keep_folder
	ce._save()
	var new_id := str(ce.ch.get("id", ""))
	if new_id != "":
		made.append(new_id)
	check(new_id != "" and CharacterLibrary.folder_of(ce.lib, new_id) == "zz Lib Campaign", "its first save puts it in that folder (%s)" % ce.title_lbl.text)
	# Duplicate keeps the folder.
	ce._dup_char()
	var dup_id := str(ce.ch.get("id", ""))
	if dup_id != "" and dup_id != new_id:
		made.append(dup_id)
	check(dup_id != new_id and CharacterLibrary.folder_of(ce.lib, dup_id) == "zz Lib Campaign", "a copy stays in the folder")
	# Grouping and sorting from the dropdowns.
	ce.group_opt.select(1)
	ce.group_opt.item_selected.emit(1)
	check(ce.lib.group == "class" and ce._items().any(func(it): return it.get_text(0).begins_with("Wizard")), "group by class")
	ce.group_opt.select(3)
	ce.group_opt.item_selected.emit(3)
	check(ce.lib.group == "none" and ce._items().all(func(it): return it.get_metadata(0).has("id")), "no groups: just characters")
	check(ce._item_of("zz_libtest_a").get_text(0).contains("📁 zz Lib Campaign"), "without folder groups a row names its folder")
	ce.sort_opt.select(2)
	ce.sort_opt.item_selected.emit(2)
	check(ce.lib.sort == "level_desc" and ce.shown_ids.find("zz_libtest_b") < ce.shown_ids.find("zz_libtest_a"), "sort by level")
	ce.group_opt.select(0)
	ce.group_opt.item_selected.emit(0)
	# Rename and delete the folder.
	var rn: ConfirmationDialog = ce._rename_folder("zz Lib Campaign")
	await _frames()
	rn.find_children("*", "LineEdit", true, false)[0].text = "zz Lib Renamed"
	rn.confirmed.emit()
	await _frames()
	check(CharacterLibrary.folder_of(ce.lib, "zz_libtest_a") == "zz Lib Renamed", "rename moves its characters along")
	ce._delete_folder("zz Lib Renamed")
	await _frames()
	var fd: ConfirmationDialog = null
	for n in ce.get_children():
		if n is ConfirmationDialog and n.title == "Delete folder?":
			fd = n
	check(fd != null and fd.dialog_text.contains("kept"), "deleting a folder asks first and says characters are kept")
	if fd:
		fd.confirmed.emit()
	await _frames()
	check(not CharacterLibrary.has_folder(ce.lib, "zz Lib Renamed") and FileAccess.file_exists(CharacterStore.CHAR_DIR + "/zz_libtest_a.json"), "folder gone, character kept")
	# Phone layout: one pane at a time, bigger controls, − / + beside number boxes.
	print("== phone layout")
	ce.force_compact = 1
	ce.pane = "list"
	ce._apply_layout()
	await _frames()
	check(ce.left_pane.visible and not ce.right_pane.visible, "narrow: the list fills the screen")
	check(ce.theme == UIKit.touch_theme(), "narrow: the roomier touch theme")
	ce._on_tree_selected()  # nothing selected: no change
	ce._select_id("zz_libtest_b")
	ce._on_tree_selected()
	await _frames()
	check(not ce.left_pane.visible and ce.right_pane.visible and str(ce.ch.get("id", "")) == "zz_libtest_b", "picking a character opens the builder")
	check(ce.list_btn.visible and ce.sheet_btn.visible, "builder has ☰ Characters and 📋 Sheet buttons")
	ce.sheet_btn.pressed.emit()
	check(ce.sheet_panel.visible and not ce.tabs.visible, "📋 Sheet shows the finished sheet")
	ce.sheet_btn.pressed.emit()
	check(ce.tabs.visible and not ce.sheet_panel.visible, "✎ Builder goes back")
	for t in ce.tabs.get_tab_count():
		if ce.tabs.get_tab_title(t) == "Abilities":
			ce.tabs.current_tab = t
	ce.ch.score_method = "point_buy"
	ce._rebuild()
	var steppers: Array = ce.tabs.find_children("*", "Button", true, false).filter(func(b): return b.text == "+" and b.is_visible_in_tree())
	check(steppers.size() >= 6, "point buy has + buttons (%d)" % steppers.size())
	if not steppers.is_empty():
		var sp: SpinBox = steppers[0].get_parent().get_child(1)
		var was: float = sp.value
		steppers[0].pressed.emit()
		check(sp.value == was + 1 or was == sp.max_value, "+ raises the score (%s -> %s)" % [was, sp.value])
	check(ce.dirty, "and marks the sheet unsaved")
	ce.dirty = false
	ce.list_btn.pressed.emit()
	check(ce.left_pane.visible and not ce.right_pane.visible, "☰ Characters goes back to the list")
	ce.force_compact = 0
	ce._apply_layout()
	await _frames()
	check(ce.left_pane.visible and ce.right_pane.visible and ce.theme == UIKit.theme(), "wide again: both panes, normal theme")
	check(ce.tabs.find_children("*", "Button", true, false).filter(func(b): return b.text == "+").is_empty(), "desktop number boxes have no extra buttons")
	check(UIKit.auto_scale() == 1.0, "automatic size is 100% on a desktop")
	ce.queue_free()
	await _frames()

## The Join / Solo / Adventure pickers use the same folders (main_menu.picker_groups and friends).
func _pickers() -> void:
	print("== pickers")
	var MENU = load("res://scripts/ui/main_menu.gd")
	var lib := CharacterLibrary.blank()
	var a := _sheet("pa", "Aria", "wizard", 3, "elf")
	var b := _sheet("pb", "Borin", "cleric", 7, "dwarf")
	var c := _sheet("pc", "Cass", "rogue", 12)
	var pre := _sheet("", "[Premade] Pip", "bard", 1, "halfling")
	var chars := [c, b, a, pre]
	var g: Array = MENU.picker_groups(chars, lib)
	check(g.size() == 2 and g[0].title == "Your characters" and g[1].title == "Premades", "no folders: your characters, then premades (%s)" % [g.map(func(x): return x.title)])
	check(g[0].items == [2, 1, 0] and g[1].items == [3], "sorted by name like the Characters screen (%s)" % [g[0].items])
	CharacterLibrary.add_folder(lib, "Citadel")
	CharacterLibrary.add_folder(lib, "Empty one")
	CharacterLibrary.set_folder(lib, ["pb"], "Citadel")
	CharacterLibrary.set_favorite(lib, ["pc"], true)
	g = MENU.picker_groups(chars, lib)
	check(g.map(func(x): return x.title) == ["Citadel", "No folder", "Premades"], "folders first, empty ones left out (%s)" % [g.map(func(x): return x.title)])
	check(g[1].items == [0, 2], "a favourite comes first in its group (%s)" % [g[1].items])
	check(MENU.picker_label(c, lib).begins_with("★ Cass"), "favourites carry a star")
	CharacterLibrary.save_lib(lib)
	var picked := [-2]
	var o: OptionButton = MENU.character_option(chars, 1, func(i): picked[0] = i)
	var seps: Array = []
	for k in o.item_count:
		if o.is_item_separator(k):
			seps.append(o.get_item_text(k))
	check(seps == ["Citadel", "No folder", "Premades"], "the drop-down splits by folder (%s)" % [seps])
	check(o.get_selected_metadata() == 1, "the asked-for character is selected")
	o.select(o.item_count - 1)
	o.item_selected.emit(o.item_count - 1)
	check(picked[0] == 3, "choosing reports the index into the list (%d)" % picked[0])
	var o2: OptionButton = MENU.character_option(chars, -1, func(i): pass, true)
	check(o2.get_item_text(0) == "None" and o2.get_selected_metadata() == -1, "the second-character list starts at None")
	o.free()
	o2.free()
	var picks := [1]
	var list: VBoxContainer = MENU.character_checklist(chars, picks)
	var boxes: Array = list.find_children("*", "CheckBox", true, false)
	check(boxes.size() == 4, "a tick box per character (%d)" % boxes.size())
	var heads: Array = list.find_children("*", "Button", true, false).filter(func(x): return x.has_meta("section_key"))
	check(heads.size() == 3, "a foldable heading per folder (%d)" % heads.size())
	var cass: CheckBox = boxes.filter(func(x): return x.text.begins_with("★ Cass"))[0]
	cass.button_pressed = true
	check(picks.has(0) and picks.has(1), "ticking adds to the picks (%s)" % [picks])
	cass.button_pressed = false
	check(picks == [1], "unticking takes it off")
	list.free()
	DirAccess.remove_absolute(CharacterLibrary.file())
