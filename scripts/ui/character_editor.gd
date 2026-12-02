extends Control
## Character list + full character builder (race, classes/multiclass, subclasses, ASIs/feats,
## abilities, skills, equipment, spells, portrait) with a live derived sheet.

var chars: Array = []
var ch: Dictionary = {}
var list_box: ItemList
var tabs: TabContainer
var title_lbl: Label
var sheet_rt: RichTextLabel
var dirty := false
var file_dialog: FileDialog
var spell_filter := ""

func _ready() -> void:
	theme = UIKit.theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_fit()
	get_viewport().size_changed.connect(_fit)
	var bg = ColorRect.new()
	bg.color = UIKit.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var root = UIKit.hbox(12)
	var m = UIKit.margin(root, 14)
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(m)
	# Left: list.
	var left = UIKit.vbox(8)
	left.custom_minimum_size = Vector2(300, 0)
	root.add_child(left)
	left.add_child(UIKit.header("Characters"))
	list_box = ItemList.new()
	UIKit.expand(list_box, true, true)
	list_box.item_selected.connect(func(i): _guard_unsaved(func(): _on_pick(i)))
	left.add_child(list_box)
	var row1 = UIKit.hbox()
	row1.add_child(UIKit.expand(UIKit.btn("New", func(): _guard_unsaved(_new_char))))
	row1.add_child(UIKit.expand(UIKit.btn("Duplicate", _dup_char)))
	row1.add_child(UIKit.expand(UIKit.btn("Delete", _delete_char)))
	left.add_child(row1)
	left.add_child(UIKit.btn("Add premade characters", _add_premades, "Adds the sample party, including builds based on your Scribe Artificer and Chronurgist sheets."))
	left.add_child(UIKit.btn("← Back to menu", func(): _guard_unsaved(func(): get_tree().change_scene_to_file("res://scenes/main_menu.tscn"))))
	# Right: editor.
	var right = UIKit.vbox(8)
	UIKit.expand(right, true, true)
	root.add_child(right)
	var top = UIKit.hbox(10)
	title_lbl = UIKit.header("")
	UIKit.expand(title_lbl)
	top.add_child(title_lbl)
	var lvl = UIKit.btn("⬆ Level Up…", func(): _open_level_up(), "Guided level-up: pick a class or multiclass, hit points, subclass, ASI or feat, options and spells. A backup of the current sheet is kept in History.")
	lvl.custom_minimum_size = Vector2(150, 38)
	top.add_child(lvl)
	var save = UIKit.btn("💾 Save Character", _save)
	save.custom_minimum_size = Vector2(180, 38)
	top.add_child(save)
	right.add_child(top)
	var split = HSplitContainer.new()
	UIKit.expand(split, true, true)
	right.add_child(split)
	tabs = TabContainer.new()
	UIKit.expand(tabs, true, true)
	tabs.custom_minimum_size = Vector2(700, 0)
	split.add_child(tabs)
	var sheet_panel = UIKit.panel()
	sheet_panel.custom_minimum_size = Vector2(360, 0)
	sheet_rt = UIKit.rich("", false)
	UIKit.expand(sheet_rt, true, true)
	sheet_panel.add_child(sheet_rt)
	split.add_child(sheet_panel)
	file_dialog = FileDialog.new()
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	file_dialog.use_native_dialog = true
	file_dialog.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp, *.bmp, *.svg ; Images"])
	file_dialog.file_selected.connect(_on_portrait_file)
	add_child(file_dialog)
	_reload_list()
	if chars.is_empty():
		_new_char()
	else:
		list_box.select(0)
		_on_pick(0)

# ================================================================ list

func _reload_list(select_id := "") -> void:
	chars = CharacterStore.list_characters()
	list_box.clear()
	var sel = -1
	for i in chars.size():
		var c: Dictionary = chars[i]
		list_box.add_item("%s\n   %s" % [c.get("name", "?"), Rules.class_summary(c)])
		var tex = CharacterStore.portrait_texture(c.get("portrait", ""))
		if tex:
			list_box.set_item_icon(i, tex)
		if c.get("id", "") == select_id:
			sel = i
	list_box.fixed_icon_size = Vector2i(40, 40)
	if sel >= 0:
		list_box.select(sel)

func _on_pick(idx: int) -> void:
	ch = chars[idx].duplicate(true)
	_ensure_fields()
	dirty = false
	_rebuild()

func _new_char() -> void:
	ch = Rules.new_character()
	ch.base_scores = {"str": 15, "dex": 14, "con": 13, "int": 12, "wis": 10, "cha": 8}
	ch.score_method = "standard"
	_apply_class_defaults(ch.classes[0].id)
	list_box.deselect_all()
	dirty = false
	_rebuild()

func _dup_char() -> void:
	if ch.is_empty():
		return
	ch = ch.duplicate(true)
	ch.id = ""
	ch.name = str(ch.name) + " (copy)"
	_save()

func _delete_char() -> void:
	if ch.get("id", "") == "":
		return
	CharacterStore.delete_character(ch.id)
	_reload_list()
	if chars.is_empty():
		_new_char()
	else:
		list_box.select(0)
		_on_pick(0)

func _add_premades() -> void:
	for p in CharacterStore.premades():
		CharacterStore.save_character(p)
	_reload_list()

func _save() -> void:
	ch.skills = Progression.chosen_skills(ch)
	var why := Progression.proficiency_problem(ch)
	if why != "":
		title_lbl.text = "Not saved: " + why
		for t in tabs.get_tab_count():
			if tabs.get_tab_title(t) == ("Basics" if why.begins_with("Background") else "Skills"):
				tabs.current_tab = t
		return
	# Multiclass prerequisites (unless the DM approved the build) and the spellbook's size.
	var where := "Classes & Feats"
	why = Progression.multiclass_problem(ch)
	if why == "":
		why = Rules.spellbook_problem(ch)
		where = "Spells"
	if why != "":
		title_lbl.text = "Not saved: " + why
		for t in tabs.get_tab_count():
			if tabs.get_tab_title(t) == where:
				tabs.current_tab = t
		return
	_backup_before_save()
	CharacterStore.save_character(ch)
	_reload_list(ch.id)
	dirty = false
	title_lbl.text = "%s — saved ✓" % ch.name

## Keep the saved version in the history before overwriting it with builder edits. Edits saved within
## a few minutes of each other share one backup, so the history isn't flooded.
func _backup_before_save() -> void:
	if str(ch.get("id", "")) == "":
		return
	var prev := CharacterStore.get_character(ch.id)
	if prev.is_empty():
		return
	var a := JSON.stringify(Progression.strip_history(prev), "", true)
	var b := JSON.stringify(Progression.strip_history(ch), "", true)
	if a == b:
		return
	var hist: Array = prev.get("history", [])
	var now := int(Time.get_unix_time_from_system())
	if not hist.is_empty() and str(hist[-1].get("label", "")) == "Before builder edits" and now - int(hist[-1].get("t", 0)) < 900:
		ch.history = hist
		return
	Progression.push_history(prev, "Before builder edits")
	ch.history = prev.history

## Guided level-up from the builder (no DM cap here: the builder is for your own characters).
func _open_level_up() -> LevelUpWizard:
	if ch.is_empty():
		return null
	if Rules.total_level(ch) >= 20:
		title_lbl.text = "%s is already level 20." % ch.get("name", "")
		return null
	for n in get_children():
		if n is LevelUpWizard:
			n.close()
	var w := LevelUpWizard.new(ch)
	w.finished.connect(func(new_sheet, label):
		var old := ch.duplicate(true)
		_backup_before_save()  # unsaved builder edits are kept as their own backup first
		old.history = ch.get("history", [])
		Progression.push_history(old, label)
		var nxt: Dictionary = new_sheet.duplicate(true)
		nxt.history = old.history
		ch = nxt
		CharacterStore.save_character(ch)
		_reload_list(ch.id)
		dirty = false
		_rebuild()
		title_lbl.text = "%s — now level %d ✓ (backup in History)" % [ch.name, Rules.total_level(ch)])
	add_child(w)
	return w

func _restore(index: int) -> void:
	var hist: Array = ch.get("history", [])
	if index < 0 or index >= hist.size():
		return
	var entry: Dictionary = hist[index]
	var dlg = ConfirmationDialog.new()
	dlg.title = "Restore an earlier sheet?"
	dlg.dialog_text = "Restore \"%s\" (level %d: %s)?\nThe current sheet is backed up first, so you can undo this." % [entry.get("label", "backup"), int(entry.get("level", 0)), entry.get("summary", "")]
	dlg.dialog_autowrap = true
	dlg.min_size = Vector2i(460, 0)
	dlg.confirmed.connect(func():
		ch = Progression.restore(ch, index)
		_ensure_fields()
		CharacterStore.save_character(ch)
		_reload_list(ch.id)
		dirty = false
		_rebuild()
		title_lbl.text = "%s — restored ✓" % ch.name
		dlg.queue_free())
	dlg.canceled.connect(dlg.queue_free)
	add_child(dlg)
	dlg.popup_centered()

func _ensure_fields() -> void:
	var base = Rules.new_character()
	for k in base:
		if not ch.has(k):
			ch[k] = base[k]
	Inventory.ensure(ch)

# ================================================================ build tabs

func _rebuild() -> void:
	var cur = tabs.current_tab
	UIKit.clear(tabs)
	title_lbl.text = str(ch.get("name", "")) + (UNSAVED if dirty else "")
	_tab_basics()
	_tab_classes()
	_tab_abilities()
	_tab_skills()
	_tab_inventory()
	_tab_spells()
	_tab_plan()
	_tab_history()
	tabs.current_tab = clampi(cur, 0, tabs.get_tab_count() - 1)
	_refresh_sheet()

func _page(name: String) -> VBoxContainer:
	var v = UIKit.vbox(10)
	var sc = UIKit.scroll(UIKit.margin(v, 10))
	sc.name = name
	tabs.add_child(sc)
	return v

func _row(parent: Control, label: String, ctrl: Control, w := 170) -> Control:
	var h = UIKit.hbox(10)
	var l = UIKit.lbl(label, 15, UIKit.MUTED)
	l.custom_minimum_size = Vector2(w, 0)
	h.add_child(l)
	UIKit.expand(ctrl)
	h.add_child(ctrl)
	parent.add_child(h)
	return ctrl

## Shown after the name while the sheet has edits that aren't saved yet.
const UNSAVED := "  • unsaved changes"
const FeatSpellPicker = preload("res://scripts/ui/feat_spell_picker.gd")

func _mark_unsaved() -> void:
	dirty = true
	title_lbl.text = str(ch.get("name", "")) + UNSAVED

## Run `then` (switch character, new character, leave) once unsaved edits are saved or discarded.
func _guard_unsaved(then: Callable) -> void:
	if not dirty:
		then.call()
		return
	var keep_id := str(ch.get("id", ""))
	var dlg = ConfirmationDialog.new()
	dlg.title = "Unsaved changes"
	dlg.dialog_text = "%s has changes that haven't been saved.\nSave them before you go?" % ch.get("name", "This character")
	dlg.ok_button_text = "Save"
	dlg.cancel_button_text = "Stay here"
	dlg.add_button("Discard changes", true, "discard")
	var reselect := func():
		list_box.deselect_all()
		for i in chars.size():
			if keep_id != "" and str(chars[i].get("id", "")) == keep_id:
				list_box.select(i)
	dlg.confirmed.connect(func():
		dlg.queue_free()
		_save()
		if not dirty:
			then.call()
		else:
			reselect.call())  # save refused (e.g. skills not finished): stay and show why
	dlg.custom_action.connect(func(_a):
		dlg.queue_free()
		dirty = false
		then.call())
	dlg.canceled.connect(func():
		dlg.queue_free()
		reselect.call())
	add_child(dlg)
	dlg.popup_centered()

func _changed(rebuild := false) -> void:
	_mark_unsaved()
	if rebuild:
		_rebuild()
	else:
		_refresh_sheet()

# ---------------------------------------------------------------- basics

func _tab_basics() -> void:
	var v = _page("Basics")
	var top = UIKit.hbox(20)
	v.add_child(top)
	# Portrait.
	var pv = UIKit.vbox(6)
	var frame = UIKit.panel(null, Color("#0d0b12"))
	frame.custom_minimum_size = Vector2(180, 180)
	var tr = TextureRect.new()
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.texture = CharacterStore.portrait_texture(ch.get("portrait", ""))
	frame.add_child(tr)
	if tr.texture == null:
		var ini = UIKit.lbl(UIKit.initials(str(ch.name)), 54, Color(ch.get("color", "#7a5cff")))
		ini.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ini.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		frame.add_child(ini)
	pv.add_child(frame)
	pv.add_child(UIKit.btn("📁 Upload your own image…", func(): file_dialog.popup_centered_ratio(0.6), "PNG, JPG, WEBP, BMP or SVG. It's cropped to a square and used as your token."))
	pv.add_child(UIKit.lbl("…or pick an icon:", 13, UIKit.MUTED))
	pv.add_child(_portrait_gallery())
	if ch.get("portrait", "") != "":
		pv.add_child(UIKit.btn("Remove portrait", func(): ch.portrait = ""; ch.portrait_template = ""; _changed(true)))
	var cp = ColorPickerButton.new()
	cp.color = Color(ch.get("color", "#7a5cff"))
	cp.custom_minimum_size = Vector2(0, 30)
	cp.tooltip_text = "Token colour. Template icons are redrawn in this colour."
	cp.color_changed.connect(func(col): ch.color = "#" + col.to_html(false); _changed())
	# Redraw a template portrait (and the gallery) once the colour is chosen.
	cp.popup_closed.connect(func():
		var icon := str(ch.get("portrait_template", ""))
		if icon != "":
			_set_template(icon)
		else:
			_rebuild())
	pv.add_child(UIKit.lbl("Token colour", 13, UIKit.MUTED))
	pv.add_child(cp)
	top.add_child(pv)
	var form = UIKit.vbox(8)
	UIKit.expand(form)
	top.add_child(form)
	_row(form, "Character name", UIKit.line(str(ch.name), "Name", func(t): ch.name = t; _mark_unsaved(); _refresh_sheet()))
	_row(form, "Player", UIKit.line(str(ch.get("player", "")), "Player name", func(t): ch.player = t))
	var races: Array = []
	for r in Data.races.values():
		races.append([r.id, "%s  (%s)" % [r.name, r.get("source", "")]])
	races.sort_custom(func(a, b): return a[1] < b[1])
	_row(form, "Race", UIKit.option(races, ch.race, func(id): ch.race = id; ch.subrace = ""; ch.race_asi_choice = []; _default_subrace(); _changed(true)))
	var race = Data.race(ch.race)
	if race.has("subraces"):
		if ch.subrace == "":
			_default_subrace()
		var subs: Array = []
		for s in race.subraces:
			subs.append([s.id, s.name])
		_row(form, "Subrace / Ancestry", UIKit.option(subs, ch.subrace, func(id): ch.subrace = id; _changed(true)))
	var choice: Dictionary = race.get("asi_choice", {})
	if not choice.is_empty():
		var n = int(choice.count)
		while ch.race_asi_choice.size() < n:
			for a in Data.ABILITIES:
				if not a in ch.race_asi_choice and not a in choice.get("exclude", []):
					ch.race_asi_choice.append(a)
					break
		var hb = UIKit.hbox()
		for i in n:
			var idx = i
			var items: Array = []
			for a in Data.ABILITIES:
				if not a in choice.get("exclude", []):
					items.append([a, a.to_upper()])
			hb.add_child(UIKit.option(items, ch.race_asi_choice[i], func(id): ch.race_asi_choice[idx] = id; _changed()))
		_row(form, "+%d ability choices" % int(choice.amount), hb)
	if race.get("feat", false):
		_row(form, "Racial feat", _feat_picker(ch.feats[0] if ch.feats.size() > 0 else "", func(id):
			ch.feats = [id] if id != "" else []
			_changed(true)))
		if ch.feats.size() > 0:
			_feat_ability_picker(form, ch.feats[0])
	var bgs: Array = []
	for b in Data.BACKGROUNDS:
		bgs.append([b, "%s  (%s)" % [Data.pretty(b), ", ".join(Data.BACKGROUNDS[b].map(func(s): return Data.pretty(s)))]])
	bgs.append(["custom", "Custom background…  (PHB p.125: pick your own)"])
	_row(form, "Background", UIKit.option(bgs, ch.background, func(id):
		if id == "custom" and Crafting.custom_bg(ch).is_empty():
			ch.custom_bg = Crafting.new_custom_bg(str(ch.background))
		ch.background = id
		_changed(true)))
	if ch.background == "custom":
		_custom_bg_form(form)
	var feat_bg := Crafting.bg_feature(ch)
	if not feat_bg.is_empty():
		var fl := _wl("Feature: %s. %s" % [feat_bg[0], feat_bg[1]], 13, UIKit.MUTED)
		form.add_child(fl)
	_row(form, "Alignment", UIKit.line(str(ch.get("alignment", "")), "e.g. Neutral Good", func(t): ch.alignment = t))
	var notes = TextEdit.new()
	notes.text = str(ch.get("notes", ""))
	notes.custom_minimum_size = Vector2(0, 120)
	notes.text_changed.connect(func(): ch.notes = notes.text)
	v.add_child(UIKit.lbl("Notes", 15, UIKit.MUTED))
	v.add_child(notes)
	var traits = ""
	for t in race.get("traits", []) + Data.subrace(ch.race, ch.subrace).get("traits", []):
		traits += "[b]%s.[/b] %s\n" % [t.name, t.desc]
	v.add_child(UIKit.rich("[color=#c9a14a]Racial traits[/color]\n" + traits))

## A custom background (PHB p.125): a name, two skills, two tool proficiencies or languages, one background's
## feature and one background's starting equipment.
func _custom_bg_form(form: Control) -> void:
	var cb: Dictionary = Crafting.custom_bg(ch)
	_row(form, "  Name", UIKit.line(str(cb.get("name", "")), "e.g. Exiled Alchemist", func(t): cb.name = t; ch.custom_bg = cb; _changed()))
	var sk_items: Array = []
	for s in Data.SKILLS:
		sk_items.append([s, "%s (%s)" % [Data.pretty(s), str(Data.SKILLS[s]).to_upper()]])
	var skills: Array = cb.get("skills", ["athletics", "insight"])
	while skills.size() < 2:
		skills.append("perception")
	var sh = UIKit.hbox(4)
	for i in 2:
		var idx := i
		sh.add_child(UIKit.expand(UIKit.option(sk_items, skills[i], func(id):
			skills[idx] = id
			cb.skills = skills
			ch.custom_bg = cb
			_changed(true))))
	_row(form, "  Two skills", sh)
	var tl_items: Array = []
	for t in Crafting.all_tools():
		tl_items.append([t, Crafting.tool_name(t)])
	for l in Crafting.LANGUAGES:
		tl_items.append(["lang:" + l, "Language: " + l])
	var tools: Array = cb.get("tools", [])
	while tools.size() < 2:
		tools.append("lang:" + str(Crafting.LANGUAGES[tools.size() + 1]))
	var th = UIKit.hbox(4)
	for i in 2:
		var idx := i
		var o = UIKit.option(tl_items, tools[i], func(id):
			tools[idx] = id
			cb.tools = tools
			ch.custom_bg = cb
			_changed(true))
		o.fit_to_longest_item = false
		th.add_child(UIKit.expand(o))
	_row(form, "  Two tools or languages", th)
	var bg_items: Array = []
	for b in Crafting.BACKGROUND_FEATURES:
		bg_items.append([b, "%s (%s)" % [Crafting.BACKGROUND_FEATURES[b][0], Data.pretty(b)]])
	_row(form, "  Feature", UIKit.option(bg_items, str(cb.get("feature", "soldier")), func(id): cb.feature = id; ch.custom_bg = cb; _changed(true)))
	var kit_items: Array = []
	for b in Inventory.BACKGROUND_KIT:
		kit_items.append([b, "%s's (%d gp)" % [Data.pretty(b), int(Inventory.BACKGROUND_GOLD.get(b, 10))]])
	var ko = UIKit.option(kit_items, str(cb.get("kit", "soldier")), func(id): cb.kit = id; ch.custom_bg = cb; _changed())
	ko.tooltip_text = "Whose starting equipment and gold you get (Inventory tab: Reset to starting equipment)."
	_row(form, "  Equipment as", ko)
	var why := Crafting.custom_problem(ch)
	if why != "":
		form.add_child(_wl(why, 13, UIKit.BAD))

func _default_subrace() -> void:
	var race = Data.race(ch.race)
	if race.has("subraces") and race.subraces.size() > 0:
		ch.subrace = race.subraces[0].id

func _feat_picker(selected: String, cb: Callable) -> OptionButton:
	var items: Array = [["", "— choose a feat —"]]
	var fl = Data.feats.values()
	fl.sort_custom(func(a, b): return a.name < b.name)
	for f in fl:
		items.append([f.id, f.name + ("  ⚙" if f.get("auto", false) else "")])
	var o = UIKit.option(items, selected, cb)
	o.tooltip_text = Data.feat(selected).get("desc", "Feats marked ⚙ are automated in combat.")
	return o

func _feat_ability_picker(parent: Control, fid: String) -> void:
	if Rules.SPELL_FEATS.has(fid):
		parent.add_child(_wl("   %s grants spells: pick them on the Spells tab." % str(Data.feat(fid).get("name", fid)), 13, UIKit.MUTED))
	var abil: Array = Data.feat(fid).get("ability", [])
	if abil.size() > 1:
		var items: Array = []
		for a in abil:
			items.append([a, "+1 " + a.to_upper()])
		_row(parent, "   %s bonus" % Data.feat(fid).name, UIKit.option(items, ch.feat_choices.get(fid, abil[0]), func(id): ch.feat_choices[fid] = id; _changed()))

func _on_portrait_file(path: String) -> void:
	var key = CharacterStore.import_portrait(path)
	if key == "":
		title_lbl.text = "Couldn't read that image."
		return
	ch.portrait = key
	ch.portrait_template = ""
	_changed(true)

## Grid of template icons drawn in the token colour; the class's suggested icon is outlined.
func _portrait_gallery() -> Control:
	var cur := str(ch.get("portrait_template", "")) if ch.get("portrait", "") != "" else ""
	return PortraitTemplates.gallery(Color(ch.get("color", "#7a5cff")), cur, PortraitTemplates.suggested(ch), _set_template)

func _set_template(icon: String) -> void:
	var key := PortraitTemplates.make_portrait(icon, Color(ch.get("color", "#7a5cff")))
	if key == "":
		title_lbl.text = "Couldn't draw that icon."
		return
	ch.portrait = key
	ch.portrait_template = icon
	_changed(true)

# ---------------------------------------------------------------- classes

func _tab_classes() -> void:
	var v = _page("Classes & Feats")
	v.add_child(_wl("Your first class sets saving throws and full armor proficiencies. Add more classes to multiclass, or use ⬆ Level Up for a guided level with every choice explained.", 13, UIKit.MUTED))
	var classes: Array = []
	for c in Data.classes.values():
		classes.append([c.id, "%s  (%s)" % [c.name, c.source]])
	classes.sort_custom(func(a, b): return a[1] < b[1])
	for i in ch.classes.size():
		var idx = i
		var entry: Dictionary = ch.classes[i]
		var cd = Data.cls(entry.id)
		var row = UIKit.hbox(8)
		row.add_child(UIKit.option(classes, entry.id, func(id):
			ch.classes[idx] = {"id": id, "level": entry.level, "subclass": ""}
			if idx == 0:
				_apply_class_defaults(id)
			_changed(true)))
		row.add_child(UIKit.lbl("Level", 14, UIKit.MUTED))
		var sp = UIKit.spin(1, 20, entry.level, func(val):
			ch.classes[idx].level = int(val)
			_changed(true))
		row.add_child(sp)
		var subs: Array = [["", "— %s (level %d) —" % [cd.get("subclass_label", "Subclass"), int(cd.get("subclass_level", 3))]]]
		for s in cd.get("subclasses", []):
			subs.append([s.id, "%s  (%s)" % [s.name, s.get("source", cd.source)]])
		var so = UIKit.option(subs, entry.get("subclass", ""), func(id): ch.classes[idx].subclass = id; _changed(true))
		so.disabled = int(entry.level) < int(cd.get("subclass_level", 3))
		UIKit.expand(so)
		row.add_child(so)
		if ch.classes.size() > 1:
			row.add_child(UIKit.btn("✕", func(): ch.classes.remove_at(idx); _changed(true), "Remove this class"))
		v.add_child(row)
	var total = Rules.total_level(ch)
	var add = UIKit.btn("+ Add a class (multiclass)", func():
		if Rules.total_level(ch) < 20:
			ch.classes.append({"id": Progression.multiclass_default(ch), "level": 1, "subclass": ""})
			_changed(true))
	add.disabled = total >= 20
	add.tooltip_text = "Multiclassing needs 13 or more in the key abilities of the class you add and of every class you already have (PHB p.163)."
	v.add_child(add)
	# Multiclass prerequisites: enforced on Save unless the DM approved the build.
	var unmet: Array = Progression.multiclass_unmet_all(ch)
	if not unmet.is_empty():
		v.add_child(_wl("Multiclass prerequisites not met: %s. Raise those scores, change the class, or tick the box if your DM allows it." % "; ".join(unmet), 14, UIKit.GOOD if ch.get("mc_ok", false) else UIKit.BAD))
		v.add_child(UIKit.check("My DM approved this multiclass", bool(ch.get("mc_ok", false)), func(on):
			if on:
				ch.mc_ok = true
			else:
				ch.erase("mc_ok")
			_changed(true)))
	v.add_child(UIKit.lbl("Total level %d   •   Proficiency bonus +%d" % [total, Rules.prof_bonus(total)], 16, UIKit.GOLD))
	if total > 20:
		v.add_child(UIKit.lbl("Total level can't exceed 20.", 14, UIKit.BAD))
	# Hit points rolled at level-ups (otherwise each level after the first takes the average).
	var rolls: Dictionary = ch.get("hp_rolls", {})
	var rolled: PackedStringArray = []
	for c in ch.classes:
		var got: Array = rolls.get(c.id, [])
		if not got.is_empty():
			rolled.append("%s %s" % [Data.cls(c.id).name, ", ".join(got.map(func(x): return str(int(x))))])
	var hpr = UIKit.hbox(8)
	hpr.add_child(_wl("Hit points per level: " + ("; ".join(rolled) + "  (levels without a roll use the average)" if not rolled.is_empty() else "maximum at 1st level, then the average (rolls made in Level Up are kept here)"), 13, UIKit.MUTED))
	if not rolled.is_empty():
		hpr.add_child(UIKit.btn("Use averages", func(): ch.hp_rolls = {}; _changed(true), "Forget the rolled hit points and use the fixed average for every level"))
	v.add_child(hpr)
	# ASIs / feats, paired with their slots by class and level (not by position).
	Progression.sort_asi(ch)
	var slots = Rules.asi_slots(ch)
	if not slots.is_empty():
		v.add_child(UIKit.header("Ability Score Improvements", 18))
		var asi: Array = ch.asi
		for i in slots.size():
			var sl: Dictionary = slots[i]
			if i >= asi.size():
				asi.append({"class": sl.class, "level": sl.level, "type": "asi", "a": "str", "b": "str"})
			var a: Dictionary = asi[i]
			var idx = i
			var row = UIKit.hbox(8)
			var l = UIKit.lbl("%s %d" % [Data.cls(sl.class).name, sl.level], 14, UIKit.MUTED)
			l.custom_minimum_size = Vector2(130, 0)
			row.add_child(l)
			row.add_child(UIKit.option([["asi", "+2 / +1+1"], ["feat", "Feat"]], a.get("type", "asi"), func(id): asi[idx].type = id; _changed(true)))
			if a.get("type", "asi") == "asi":
				var ab: Array = []
				for x in Data.ABILITIES:
					ab.append([x, "+1 " + x.to_upper()])
				row.add_child(UIKit.option(ab, a.get("a", "str"), func(id): asi[idx].a = id; _changed()))
				row.add_child(UIKit.option(ab, a.get("b", "str"), func(id): asi[idx].b = id; _changed()))
			else:
				row.add_child(UIKit.expand(_feat_picker(a.get("feat", ""), func(id): asi[idx].feat = id; _changed(true))))
			v.add_child(row)
			if a.get("type", "") == "feat" and a.get("feat", "") != "":
				_feat_ability_picker(v, a.feat)
		while asi.size() > slots.size():
			asi.pop_back()
	# Class options.
	var st = Rules.derive(ch)
	for o in Progression.option_limits(ch):
		_multi_pick(v, str(o.title), o.options, str(o.key), int(o.limit))
	for fc in Progression.feature_choices(st.features.keys() + st.tags.keys(), ch):
		var key := str(fc.key)
		_row(v, str(fc.title), UIKit.option(fc.items, ch.choices.get(key, fc.default), func(id): ch.choices[key] = id; _changed()))
	if "elemental_adept" in st.feats:
		var t2: Array = []
		for t in ["acid", "cold", "fire", "lightning", "thunder"]:
			t2.append([t, t.capitalize()])
		_row(v, "Elemental Adept type", UIKit.option(t2, ch.choices.get("elemental_adept", "fire"), func(id): ch.choices.elemental_adept = id; _changed()))
	# Features list.
	v.add_child(UIKit.header("Features", 18))
	var txt = ""
	for fi in st.feature_info:
		txt += "[b]%s[/b] [color=#8a7fa0](%s)[/color]%s\n%s\n\n" % [fi.name, fi.src, "  [color=#5cc892]⚙ automated[/color]" if fi.auto else "", fi.desc]
	v.add_child(UIKit.rich(txt))

## Checkboxes for a limited class choice: once `limit` are ticked, the rest are disabled.
func _multi_pick(parent: Control, title: String, options: Dictionary, key: String, limit: int) -> void:
	if not ch.get(key, null) is Array:
		ch[key] = []
	var head = UIKit.lbl("", 16, UIKit.GOLD)
	parent.add_child(head)
	var grid = GridContainer.new()
	grid.columns = 2
	var boxes: Array = []
	var sync := func():
		var arr: Array = ch[key]
		head.text = "%s: %d / %d chosen" % [title, arr.size(), limit]
		head.add_theme_color_override("font_color", UIKit.BAD if arr.size() > limit else UIKit.GOLD)
		for b in boxes:
			b.disabled = not b.button_pressed and arr.size() >= limit
	for id in options:
		var oid: String = id
		var cb = UIKit.check(Data.pretty(oid), oid in ch[key], func(p):
			var arr: Array = ch[key]
			if p and not oid in arr:
				arr.append(oid)
			elif not p:
				arr.erase(oid)
			sync.call()
			_changed())
		cb.tooltip_text = options[id]
		boxes.append(cb)
		grid.add_child(cb)
	sync.call()
	parent.add_child(grid)

## The class's starting weapons and armor. A new character (never saved) also gets its starting inventory:
## equipment pack, class kit and background gold (Inventory.starting_inventory). force: do that anyway.
func _apply_class_defaults(class_id: String, force := false) -> void:
	var cd = Data.cls(class_id)
	var eq: Dictionary = cd.get("default_equipment", {})
	ch.equipment = {"armor": eq.get("armor", ""), "shield": eq.get("shield", false), "weapons": eq.get("weapons", []).duplicate(), "weapon_bonus": 0, "armor_bonus": 0}
	if force or str(ch.get("id", "")) == "" or not ch.get("inventory", null) is Array:
		Inventory.starting_inventory(ch)

# ---------------------------------------------------------------- abilities

func _tab_abilities() -> void:
	var v = _page("Abilities")
	var methods = [["point_buy", "Point buy (27)"], ["standard", "Standard array"], ["manual", "Manual / rolled"]]
	_row(v, "Method", UIKit.option(methods, ch.get("score_method", "manual"), func(id):
		ch.score_method = id
		if id == "point_buy":
			for a in Data.ABILITIES: ch.base_scores[a] = 8
		elif id == "standard":
			var arr = Data.STANDARD_ARRAY.duplicate()
			var i = 0
			for a in Data.ABILITIES:
				ch.base_scores[a] = arr[i]
				i += 1
		_changed(true)))
	var final = Rules.final_scores(ch)
	var grid = GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 18)
	for h in ["Ability", "Base", "Bonuses", "Score", "Modifier"]:
		grid.add_child(UIKit.lbl(h, 14, UIKit.MUTED))
	var method: String = ch.get("score_method", "manual")
	for a in Data.ABILITIES:
		var ab: String = a
		grid.add_child(UIKit.lbl(Data.ABILITY_NAMES[a], 16))
		if method == "standard":
			var items: Array = []
			for val in [15, 14, 13, 12, 10, 8]:
				items.append([val, str(val)])
			grid.add_child(UIKit.option(items, int(ch.base_scores[a]), func(val):
				# Swap with whichever ability had this value.
				for other in Data.ABILITIES:
					if other != ab and int(ch.base_scores[other]) == int(val):
						ch.base_scores[other] = ch.base_scores[ab]
				ch.base_scores[ab] = val
				_changed(true)))
		else:
			var mn = 8 if method == "point_buy" else 1
			var mx = 15 if method == "point_buy" else 20
			grid.add_child(UIKit.spin(mn, mx, int(ch.base_scores[a]), func(val): ch.base_scores[ab] = int(val); _changed(true)))
		var bonus: int = int(final[a]) - int(ch.base_scores[a])
		grid.add_child(UIKit.lbl(Rules.fmt_mod(bonus) if bonus != 0 else "—", 16, UIKit.GOOD if bonus > 0 else UIKit.MUTED))
		grid.add_child(UIKit.lbl(str(final[a]), 20, UIKit.GOLD))
		grid.add_child(UIKit.lbl(Rules.fmt_mod(Rules.mod(int(final[a]))), 18))
	v.add_child(grid)
	if method == "point_buy":
		var spent = 0
		for a in Data.ABILITIES:
			spent += int(Data.POINT_BUY_COST.get(int(ch.base_scores[a]), 0))
		v.add_child(UIKit.lbl("Points spent: %d / 27" % spent, 16, UIKit.BAD if spent > 27 else UIKit.GOOD))

# ---------------------------------------------------------------- skills

func _tab_skills() -> void:
	var v = _page("Skills")
	# Skills granted by background or race never use a choice: drop stale duplicates.
	var bg_sk: Array = Crafting.bg_skills(ch)
	ch.skills = Progression.chosen_skills(ch)
	var pools := Progression.skill_pools(ch)
	var need := Progression.skill_choice_count(ch)
	var exp_lim := Progression.expertise_limit(ch)
	var src: PackedStringArray = []
	for p in pools:
		src.append("%d from %s" % [int(p.count), "any skill (%s)" % p.source if "*" in p.list else "the %s list" % p.source])
	v.add_child(_wl("Skills: %d / %d chosen (%s). Background and racial skills are automatic.%s" % [ch.skills.size(), need, ", ".join(src),
		"\nExpertise: %d / %d chosen." % [ch.expertise.size(), exp_lim] if exp_lim > 0 or not ch.expertise.is_empty() else ""], 14, UIKit.GOLD))
	var why := Progression.proficiency_problem(ch)
	if why != "":
		v.add_child(_wl(why, 14, UIKit.BAD))
	var st = Rules.derive(ch)
	var show_exp: bool = exp_lim > 0 or not ch.expertise.is_empty()
	var full: bool = ch.skills.size() >= need
	var grid = GridContainer.new()
	grid.columns = 4 if show_exp else 3
	grid.add_theme_constant_override("h_separation", 16)
	for h in (["Skill", "Proficient", "Expertise", "Bonus"] if show_exp else ["Skill", "Proficient", "Bonus"]):
		grid.add_child(UIKit.lbl(h, 13, UIKit.MUTED))
	for s in Data.SKILLS:
		var sk: String = s
		var auto: String = "background" if sk in bg_sk else ("race" if sk in st.skill_prof and not sk in ch.skills else "")
		var mine: bool = sk in ch.skills
		var can_add: bool = auto == "" and not mine and Progression.skills_placed(pools, ch.skills + [sk]) > ch.skills.size()
		grid.add_child(UIKit.lbl("%s (%s)" % [Data.pretty(sk), Data.SKILLS[sk].to_upper()], 15, UIKit.INK if auto != "" or mine or can_add else UIKit.MUTED))
		var pc = UIKit.check(auto, auto != "" or mine, func(p):
			if p and not sk in ch.skills: ch.skills.append(sk)
			elif not p:
				ch.skills.erase(sk)
				ch.expertise.erase(sk)
			_changed(true))
		pc.disabled = auto != "" or not (mine or can_add)
		if auto == "" and not mine and not can_add:
			pc.tooltip_text = "All your skill choices are used: untick one first." if full else "Not on a skill list you can still choose from."
		grid.add_child(pc)
		if show_exp:
			var has_exp: bool = sk in ch.expertise
			var ec = UIKit.check("", has_exp, func(p):
				if p and not sk in ch.expertise: ch.expertise.append(sk)
				elif not p: ch.expertise.erase(sk)
				_changed(true))
			ec.disabled = not has_exp and (not sk in st.skill_prof or ch.expertise.size() >= exp_lim)
			grid.add_child(ec)
		grid.add_child(UIKit.lbl(Rules.fmt_mod(int(st.skills[sk])), 16, UIKit.GOLD))
	v.add_child(grid)
	_tools_section(v, st)

## Tool proficiencies: what class, background and race grant (choosing where they let you choose), extras from
## feats or training, and a rogue's Expertise with thieves' tools.
func _tools_section(v: Control, st: Dictionary) -> void:
	v.add_child(UIKit.header("Tool proficiencies", 18))
	v.add_child(_wl("Proficiency with a tool adds your proficiency bonus to checks made with it, and lets you craft items with it during downtime (🔨 Crafting in a game).", 13, UIKit.MUTED))
	var grid = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	for g in Crafting.grants(ch):
		var gr: Dictionary = g
		grid.add_child(UIKit.lbl(str(gr.source), 14, UIKit.MUTED))
		if gr.has("id"):
			grid.add_child(UIKit.lbl(Crafting.tool_name(str(gr.id)), 15))
			continue
		var items: Array = []
		for t in Crafting.all_tools(gr.of):
			items.append([t, Crafting.tool_name(t)])
		var o = UIKit.option(items, Crafting.pick_of(ch, gr), func(id):
			var picks = ch.get("tool_picks", {})
			if not picks is Dictionary:
				picks = {}
			picks[gr.key] = id
			ch.tool_picks = picks
			_changed(true))
		o.tooltip_text = "Choose a %s." % Crafting.pick_label(gr.of)
		grid.add_child(o)
	v.add_child(grid)
	# Extras: a feat, downtime training (PHB p.187: 250 days and 250 gp), or the DM's say-so.
	var own: Array = ch.get("tools", []) if ch.get("tools", []) is Array else []
	var eh = UIKit.hbox(6)
	eh.add_child(UIKit.lbl("Other tools (feats, training, the DM):", 14, UIKit.MUTED))
	for t in own:
		var tid := str(t)
		eh.add_child(UIKit.btn("%s ✕" % Crafting.tool_name(tid), func():
			own.erase(tid)
			ch.tools = own
			_changed(true), "Remove this proficiency"))
	v.add_child(eh)
	var add_items: Array = []
	for t in Crafting.all_tools():
		if not t in st.tools:
			add_items.append([t, Crafting.tool_name(t)])
	if not add_items.is_empty():
		var pick := [str(add_items[0][0])]
		var ah = UIKit.hbox(6)
		var ao = UIKit.option(add_items, pick[0], func(id): pick[0] = id)
		ao.fit_to_longest_item = false
		ah.add_child(UIKit.expand(ao))
		ah.add_child(UIKit.btn("Add proficiency", func():
			if not pick[0] in own:
				own.append(pick[0])
			ch.tools = own
			_changed(true), "A tool proficiency from somewhere else: a feat, learning it in downtime (250 days, 250 gp), the DM."))
		v.add_child(ah)
	# PHB p.96: a rogue's Expertise can go on thieves' tools instead of a skill.
	if Rules.class_level(ch, "rogue") > 0 and "thieves_tools" in st.tools:
		var has_tt: bool = "thieves_tools" in ch.expertise
		var tt = UIKit.check("Expertise with thieves' tools (uses one of your Expertise choices)", has_tt, func(p):
			if p and not "thieves_tools" in ch.expertise: ch.expertise.append("thieves_tools")
			elif not p: ch.expertise.erase("thieves_tools")
			_changed(true))
		tt.disabled = not has_tt and ch.expertise.size() >= Progression.expertise_limit(ch)
		v.add_child(tt)

# ---------------------------------------------------------------- inventory

## The builder's shop: every mundane item at Player's Handbook prices (magic items come from the DM: add
## them with "Add an item").
const EDITOR_SHOP := {"open": true, "name": "Starting equipment (Player's Handbook prices)", "markup": 100, "buyback": 50}
var _inv_panel: InventoryPanel
var _shop_panel: ShopPanel
var _inv_warn: Label

func _tab_inventory() -> void:
	var v = _page("Inventory")
	Inventory.ensure(ch)
	v.add_child(_wl("Everything this character owns, saved with the sheet. What you wear and wield sets your AC and attacks. In a game, loot from chests and the DM's shop lands here and is saved on your computer.", 13, UIKit.MUTED))
	_inv_warn = _wl("", 13, Color(1.0, 0.7, 0.4))
	v.add_child(_inv_warn)
	var br = UIKit.hbox(6)
	br.add_child(UIKit.btn("🎲 Roll starting gold", func():
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		var cls := str(ch.classes[0].id)
		var gp := Inventory.roll_starting_gold(cls, rng)
		ch.coins = {"pp": 0, "gp": gp, "ep": 0, "sp": 0, "cp": 0}
		title_lbl.text = "%s: starting wealth %d gp (%dd4%s, PHB p.143)" % [ch.name, gp, int(Inventory.STARTING_GOLD.get(cls, [4, 10])[0]), "" if int(Inventory.STARTING_GOLD.get(cls, [4, 10])[1]) == 1 else " × 10"]
		_inv_refresh(),
		"PHB p.143: instead of the class's starting equipment, roll its starting wealth and buy your gear in the shop below. This replaces the coins you have."))
	br.add_child(UIKit.btn("Empty pack", func():
		ch.inventory = []
		Inventory.sync_equipment(ch)
		_inv_refresh(), "Remove every item (keeps the coins): start from nothing and buy your own gear."))
	br.add_child(UIKit.btn("Reset to starting equipment", func():
		_apply_class_defaults(ch.classes[0].id, true)
		_inv_refresh(), "Your class's starting weapons and armor, its equipment pack and kit, and your background's gold. Replaces everything you have."))
	v.add_child(br)
	_inv_panel = InventoryPanel.new(func(): return ch, {"editable": true, "free": true})
	_inv_panel.op_requested.connect(_inv_op)
	v.add_child(UIKit.panel(_inv_panel))
	v.add_child(UIKit.header("Shop", 18))
	_shop_panel = ShopPanel.new(func(): return ch, func(): return _editor_shop())
	_shop_panel.op_requested.connect(_inv_op)
	v.add_child(UIKit.panel(_shop_panel))
	v.add_child(UIKit.lbl("Tip: two light melee weapons, both wielded, enable an off-hand bonus attack.", 13, UIKit.MUTED))
	_inv_refresh(false)

static func _editor_shop() -> Dictionary:
	var s := EDITOR_SHOP.duplicate()
	s.stock = Inventory.shop_stock("everything")
	return s

func _inv_op(op: Dictionary) -> void:
	var ctx := {"free": true, "shop": _editor_shop(), "info": Inventory.sheet_info(ch)}
	var err := Inventory.apply_op(ch, op, ctx)
	if err != "":
		title_lbl.text = err
		return
	# Copying a scroll into a spellbook reports how the Arcana check went.
	if str(ctx.get("result", "")) != "":
		title_lbl.text = str(ctx.result)
	Inventory.sync_equipment(ch)
	_inv_refresh()

func _inv_refresh(changed := true) -> void:
	if is_instance_valid(_inv_panel):
		_inv_panel.refresh()
	if is_instance_valid(_shop_panel):
		_shop_panel.refresh()
	if is_instance_valid(_inv_warn):
		var st = Rules.derive(ch)
		var warn: PackedStringArray = []
		if st.get("armor_unproficient", false):
			warn.append("⚠ Without proficiency in this armor or shield you can't cast spells, and you have disadvantage on attack rolls and saves that use Strength or Dexterity.")
		for w in st.weapons:
			var wd := Data.item(str(w.get("weapon", "")))
			if not wd.is_empty() and not Rules.is_proficient_weapon(wd, st.weapon_prof) and not w.get("offhand", false) and not str(w.id).begins_with("wt_"):
				warn.append("⚠ Not proficient with the %s: no proficiency bonus to hit." % str(wd.name).to_lower())
		var arm := Data.item(str(Inventory.equipment_of(ch).get("armor", "")))
		if int(arm.get("str", 0)) > int(st.scores.str) and not Inventory.equipment_of(ch).get("no_str_req", false):
			warn.append("⚠ %s needs Strength %d: your speed drops by 10 ft." % [str(arm.name), int(arm.str)])
		_inv_warn.text = "\n".join(warn)
		_inv_warn.visible = not warn.is_empty()
	if changed:
		_changed(false)
# ---------------------------------------------------------------- spells

func _tab_spells() -> void:
	var st = Rules.derive(ch)
	if st.casting.is_empty() and Data.subrace(ch.race, ch.subrace).get("bonus_cantrip", "") == "" and Rules.feat_spells(ch).is_empty():
		var v0 = _page("Spells")
		v0.add_child(UIKit.lbl("This character has no spellcasting.", 15, UIKit.MUTED))
		return
	var v = _page("Spells")
	# Racial magic (tiefling, drow, genasi...): known automatically, the leveled ones once per rest without a slot.
	for e in st.casting:
		if e["class"] == "race" and not (e.get("bonus_spells", []) as Array).is_empty():
			var parts: Array = []
			for sid in e.bonus_spells:
				var nm_: String = str(Data.spell(sid).get("name", sid))
				if sid in e.get("at_will", []):
					nm_ += " (at will)"
				elif int(Data.spell(sid).get("level", 0)) > 0:
					nm_ += " (once per %s rest%s)" % [str(st.resources.get("innate_" + sid, {}).get("reset", "long")), ", level %d" % int(e.innate_slot[sid]) if int(e.get("innate_slot", {}).get(sid, 0)) > int(Data.spell(sid).get("level", 0)) else ""]
				parts.append(nm_)
			v.add_child(_wl("Racial spells (%s): %s" % [str(e.ability).to_upper(), ", ".join(parts)], 14, UIKit.GOOD))
	var search = UIKit.line(spell_filter, "Filter spells by name or text…")
	v.add_child(search)
	var boxes: Array = []
	for c in ch.classes:
		var t = Rules.caster_type(c)
		if t == "":
			continue
		var counts = Rules.spell_counts(ch, c, st.scores)
		var list_id = Rules.spell_list_id(c)
		var max_lv = Rules.max_spell_level_for(c)
		var chosen: Array = ch.spells.get(c.id, [])
		ch.spells[c.id] = chosen
		var bonus: Array = []
		for e in st.casting:
			if e["class"] == c.id:
				bonus = e.bonus_spells
		# Wizards keep a spellbook and prepare their leveled spells from it ("Book" column).
		var wiz: bool = c.id == "wizard"
		if wiz and not ch.has("spellbook"):
			ch.spellbook = Rules.wizard_spellbook(ch)
		# The book holds six spells, two more per wizard level, and those copied or found (counted from now on:
		# what an older character has above the free number counts as copied).
		if wiz and not ch.has("book_extra"):
			ch.book_extra = Rules.spellbook_extra(ch)
		var book_col: int = 1 if wiz else -1
		var lvl_col: int = 2 if wiz else 1
		var sum_col: int = 3 if wiz else 2
		var cname: String = Data.cls(c.id).name
		var wiz_level: int = int(c.level)
		var head_text = func() -> String:
			var arr: Array = ch.spells[c.id]
			var nc: int = arr.filter(func(x): return int(Data.spell(x).get("level", 0)) == 0).size()
			var txt: String = "%s spells — cantrips %d/%d, %s %d/%d" % [cname, nc, counts.cantrips, "known" if counts.prepare == "known" and not wiz else "prepared", arr.size() - nc, counts.spells]
			if wiz:
				txt += ", spellbook %d/%d (%d free from wizard levels + %d copied or found)" % [(ch.spellbook as Array).size(), Rules.spellbook_cap(ch), Rules.spellbook_free_spells(wiz_level), Rules.spellbook_extra(ch)]
			return txt + " (max level %d)" % max_lv
		var head = _wl(head_text.call(), 16, UIKit.GOLD)
		v.add_child(head)
		if wiz:
			v.add_child(_wl("Tick Book for every spell written in your spellbook, and the first box for the ones you have prepared today. Only spells in the book can be prepared. The book holds six spells at 1st level and two more for each wizard level after that; spells copied from scrolls or found in other books come on top.", 13, UIKit.MUTED))
			var xr = UIKit.hbox(8)
			xr.add_child(UIKit.lbl("Spells copied or found (beyond the free ones)", 14, UIKit.MUTED))
			var xs = UIKit.spin(0, 200, Rules.spellbook_extra(ch), func(val):
				ch.book_extra = int(val)
				head.text = head_text.call()
				_changed())
			xs.tooltip_text = "Raise this for spells your DM let the character copy or find before now. Copying a scroll in play adds to it by itself."
			xr.add_child(xs)
			v.add_child(xr)
			var bwhy: String = Rules.spellbook_problem(ch)
			if bwhy != "":
				v.add_child(_wl(bwhy, 14, UIKit.BAD))
		if not bonus.is_empty():
			v.add_child(_wl("Always prepared: " + ", ".join(bonus.map(func(x): return Data.spell(x).get("name", x))), 13, UIKit.GOOD))
		if not Rules.expanded_spells(ch, c).is_empty():
			v.add_child(_wl("Your patron's expanded spells (marked \"patron\") are added to your warlock spell list. Learn them like any other warlock spell: they count against your spells known.", 13, UIKit.MUTED))
		var tree = Tree.new()
		tree.columns = 4 if wiz else 3
		tree.hide_root = true
		tree.column_titles_visible = true
		tree.set_column_title(0, "Prepared" if wiz else "Spell")
		if wiz:
			tree.set_column_title(book_col, "Book")
			tree.set_column_expand(book_col, false)
			tree.set_column_custom_minimum_width(book_col, 60)
		tree.set_column_title(lvl_col, "Lvl")
		tree.set_column_title(sum_col, "Summary")
		tree.set_column_expand(lvl_col, false)
		tree.set_column_custom_minimum_width(lvl_col, 40)
		tree.set_column_custom_minimum_width(0, 220)
		tree.set_column_expand(0, false)
		tree.custom_minimum_size = Vector2(0, 520)
		tree.set_meta("sum_col", sum_col)
		var root = tree.create_item()
		var pool: Array = Rules.class_spell_pool(ch, c, max_lv)
		var expanded: Array = Rules.expanded_spells(ch, c)
		for s in pool:
			var it = tree.create_item(root)
			it.set_cell_mode(0, TreeItem.CELL_MODE_CHECK)
			it.set_editable(0, true)
			it.set_text(0, s.name + ("" if s.get("combat", null) != null else " ·"))
			it.set_checked(0, s.id in chosen)
			if wiz and int(s.level) > 0:
				it.set_cell_mode(book_col, TreeItem.CELL_MODE_CHECK)
				it.set_editable(book_col, true)
				it.set_checked(book_col, s.id in ch.spellbook)
			it.set_text(lvl_col, "C" if int(s.level) == 0 else str(s.level))
			it.set_text(sum_col, str(s.get("summary", "")))
			it.set_tooltip_text(sum_col, str(s.get("summary", "")))
			it.set_metadata(0, s.id)
			if s.id in bonus:
				it.set_custom_color(0, UIKit.GOOD)
			elif s.id in expanded:
				it.set_text(0, it.get_text(0) + " (patron)")
				it.set_custom_color(0, UIKit.GOLD)
		var cid: String = c.id
		tree.item_edited.connect(func():
			var it: TreeItem = tree.get_edited()
			var col: int = tree.get_edited_column()
			var sid: String = it.get_metadata(0)
			var arr: Array = ch.spells[cid]
			var leveled: bool = int(Data.spell(sid).get("level", 0)) > 0
			if col == book_col and book_col >= 0:
				var bk: Array = ch.spellbook
				if it.is_checked(book_col):
					if not sid in bk:
						if bk.size() >= Rules.spellbook_cap(ch):
							it.set_checked(book_col, false)
							title_lbl.text = "The spellbook is full (%d spells). Take one out, or raise the number copied or found." % Rules.spellbook_cap(ch)
							return
						bk.append(sid)
				else:
					# Taken out of the book, it can't stay prepared.
					bk.erase(sid)
					arr.erase(sid)
					it.set_checked(0, false)
			elif it.is_checked(0):
				# Preparing a spell that isn't in the book writes it in, while the book has room.
				if wiz and leveled and not sid in ch.spellbook:
					if (ch.spellbook as Array).size() >= Rules.spellbook_cap(ch):
						it.set_checked(0, false)
						title_lbl.text = "%s isn't in the spellbook, and the book is full (%d spells)." % [str(Data.spell(sid).get("name", sid)), Rules.spellbook_cap(ch)]
						return
					(ch.spellbook as Array).append(sid)
					it.set_checked(book_col, true)
				if not sid in arr:
					arr.append(sid)
			else:
				arr.erase(sid)
			head.text = head_text.call()
			_refresh_sheet())
		boxes.append(tree)
		v.add_child(tree)
	var sr = Data.subrace(ch.race, ch.subrace)
	if sr.get("bonus_cantrip", "") != "":
		var arr: Array = ch.spells.get("race", [])
		ch.spells["race"] = arr
		var items: Array = [["", "— choose —"]]
		for s in Data.spells_for_class(sr.bonus_cantrip, 0):
			items.append([s.id, s.name])
		_row(v, "%s cantrip" % sr.name, UIKit.option(items, arr[0] if arr.size() > 0 else "", func(id): ch.spells["race"] = [id] if id != "" else []; _changed()))
	# Pact of the Tome: three cantrips from any class's list; Book of Ancient Secrets adds rituals from any class.
	if str(st.get("pact_boon", "")) == "tome":
		v.add_child(_wl("Book of Shadows (Pact of the Tome): three cantrips from any class. They count as warlock spells for you.", 15, UIKit.GOLD))
		var tarr: Array = ch.spells.get("tome", [])
		ch.spells["tome"] = tarr
		var citems: Array = [["", "— choose —"]]
		var cans: Array = Data.spells.values().filter(func(s): return int(s.get("level", -1)) == 0)
		cans.sort_custom(func(a, b): return str(a.name) < str(b.name))
		for s in cans:
			citems.append([str(s.id), str(s.name)])
		for i in 3:
			var idx := i
			_row(v, "Tome cantrip %d" % (i + 1), UIKit.option(citems, str(tarr[i]) if i < tarr.size() else "", func(id):
				var cur: Array = ch.spells.get("tome", [])
				while cur.size() <= idx:
					cur.append("")
				cur[idx] = str(id)
				ch.spells["tome"] = cur.filter(func(x): return str(x) != "")
				_changed()))
		if "book_of_ancient_secrets" in st.get("invocations", []):
			v.add_child(_wl("Book of Ancient Secrets: rituals from any class written in the book (two to start; more you find and copy, up to half your warlock level). Cast only as rituals.", 13, UIKit.MUTED))
			var rarr: Array = ch.spells.get("tome_rituals", [])
			ch.spells["tome_rituals"] = rarr
			var maxr: int = ceili(Rules.class_level(ch, "warlock") / 2.0)
			var ritems: Array = [["", "— none —"]]
			var rits: Array = Data.spells.values().filter(func(s): return bool(s.get("ritual", false)) and int(s.get("level", 0)) >= 1 and int(s.get("level", 0)) <= maxr)
			rits.sort_custom(func(a, b): return [int(a.level), str(a.name)] < [int(b.level), str(b.name)])
			for s in rits:
				ritems.append([str(s.id), "%s (level %d)" % [str(s.name), int(s.level)]])
			for i in maxi(2, rarr.size() + 1):
				var ridx := i
				_row(v, "Ritual %d" % (i + 1), UIKit.option(ritems, str(rarr[i]) if i < rarr.size() else "", func(id):
					var cur: Array = ch.spells.get("tome_rituals", [])
					while cur.size() <= ridx:
						cur.append("")
					cur[ridx] = str(id)
					ch.spells["tome_rituals"] = cur.filter(func(x): return str(x) != "")
					_changed()))
	# Feats that grant spells (Magic Initiate, Fey Touched, Ritual Caster...): their picks live in ch.feat_spells.
	for f in Rules.feat_spells(ch):
		if not ch.get("feat_spells", null) is Dictionary:
			ch.feat_spells = {}
		if not ch.feat_spells.get(f.feat, null) is Dictionary:
			ch.feat_spells[f.feat] = {}
		FeatSpellPicker.build(v, ch, str(f.feat), ch.feat_spells[f.feat], func(rb): _changed(rb))
		if str(f.missing) != "":
			v.add_child(_wl("   Still to pick: " + str(f.missing), 13, UIKit.BAD))
	v.add_child(_wl("Spells marked · have no combat automation (the DM adjudicates them).", 13, UIKit.MUTED))
	search.text_changed.connect(func(t):
		spell_filter = t.to_lower()
		for tree in boxes:
			var it: TreeItem = tree.get_root().get_first_child()
			while it:
				it.visible = spell_filter == "" or spell_filter in it.get_text(0).to_lower() or spell_filter in it.get_text(int(tree.get_meta("sum_col", 2))).to_lower()
				it = it.get_next())

# ---------------------------------------------------------------- level plan & history

## A label that wraps in its column.
func _wl(text: String, fsize := 14, color := UIKit.INK) -> Label:
	var l = UIKit.lbl(text, fsize, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(80, 0)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l

func _tab_plan() -> void:
	var v = _page("Level Plan")
	var plan := LevelPlanView.new(ch, true)
	plan.changed.connect(func(_p): _mark_unsaved())
	v.add_child(plan)

func _tab_history() -> void:
	var v = _page("History")
	v.add_child(_wl("A backup is saved before every level-up and restore, and when you save changes in the builder (edits within 15 minutes share one backup). Restoring makes that version current; the version you replace is backed up too. XP and levels granted by a DM are kept.", 13, UIKit.MUTED))
	var hist: Array = ch.get("history", [])
	if hist.is_empty():
		v.add_child(UIKit.lbl("No backups yet.", 14, UIKit.MUTED))
		return
	for i in range(hist.size() - 1, -1, -1):
		var h: Dictionary = hist[i]
		var row = UIKit.hbox(10)
		var info = UIKit.vbox(2)
		UIKit.expand(info)
		info.add_child(UIKit.lbl(str(h.get("label", "Backup")), 15, UIKit.INK))
		var when := Time.get_datetime_string_from_unix_time(int(h.get("t", 0)) + CharacterSheet._tz_offset(), true)
		info.add_child(_wl("%s   ·   level %d: %s" % [when, int(h.get("level", 0)), str(h.get("summary", ""))], 12, UIKit.MUTED))
		var diffs := Progression.diff_lines(h.get("data", {}), ch)
		if not diffs.is_empty():
			info.add_child(_wl("Differs from now: " + "; ".join(diffs.slice(0, 4)) + (" …" if diffs.size() > 4 else ""), 12, Color("#c8b48a")))
		row.add_child(info)
		var idx := i
		var rb = UIKit.btn("Restore", func(): _restore(idx), "Make this version the current sheet (the current one is backed up first)")
		rb.custom_minimum_size = Vector2(96, 34)
		row.add_child(rb)
		v.add_child(row)
		v.add_child(HSeparator.new())

# ================================================================ sheet

func _refresh_sheet() -> void:
	if ch.is_empty():
		return
	var st = Rules.derive(ch)
	var t = "[font_size=22][color=#c9a14a]%s[/color][/font_size]\n" % ch.get("name", "")
	t += "[color=#a59cb5]%s %s • %s[/color]\n\n" % [CombatantFactory._race_name(ch), Rules.class_summary(ch), Crafting.bg_name(ch)]
	t += "[b]HP[/b] %d   [b]AC[/b] %d [color=#8a7fa0](%s)[/color]   [b]Speed[/b] %d ft   [b]Init[/b] %s   [b]PB[/b] +%d\n" % [st.max_hp, st.ac, st.ac_note, st.speed, Rules.fmt_mod(st.initiative), st.prof]
	t += "[b]Passive[/b] Perception %d · Investigation %d · Insight %d%s\n\n" % [st.passive_perception, st.passive_investigation, st.passive_insight,
		("   [b]Darkvision[/b] %d ft" % st.darkvision) if st.darkvision > 0 else ""]
	t += "[table=6]"
	for a in Data.ABILITIES:
		t += "[cell][center][color=#a59cb5]%s[/color][/center][/cell]" % a.to_upper()
	for a in Data.ABILITIES:
		t += "[cell][center][b]%d[/b] (%s)[/center][/cell]" % [st.scores[a], Rules.fmt_mod(st.mods[a])]
	t += "[/table]\n"
	var sv: PackedStringArray = []
	for a in Data.ABILITIES:
		sv.append("%s%s %s" % ["● " if a in st.saves else "", a.to_upper(), Rules.fmt_mod(st.save_bonus[a])])
	t += "[b]Saves[/b] " + "  ".join(sv) + "\n"
	var sk: PackedStringArray = []
	for s in st.skill_prof:
		sk.append("%s %s" % [Data.pretty(s), Rules.fmt_mod(st.skills[s])])
	t += "[b]Skills[/b] " + ", ".join(sk) + "\n"
	var tl: PackedStringArray = []
	for tid in st.tools:
		var ab := str(Crafting.TOOL_ABILITY.get(tid, "dex"))
		tl.append("%s %s" % [Crafting.tool_name(tid), Rules.fmt_mod(Crafting.check_bonus({"mods": st.mods, "prof": st.prof, "tools": st.tools,
			"tool_exp": st.get("tool_exp", []), "features": st.features}, tid, ab))])
	if not tl.is_empty():
		t += "[b]Tools[/b] " + ", ".join(tl) + "\n"
	var langs := Crafting.bg_languages(ch)
	if not langs.is_empty():
		t += "[b]Languages[/b] " + ", ".join(langs) + "\n"
	t += "\n"
	t += "[color=#c9a14a]Attacks[/color]\n"
	for w in st.weapons:
		var dmg: PackedStringArray = []
		for d in w.damage:
			dmg.append("%s %s" % [d.dice, d.type])
		t += "• %s: %s, %s\n" % [w.name, Rules.fmt_mod(w.to_hit), " + ".join(dmg)]
	if not st.casting.is_empty():
		t += "\n[color=#c9a14a]Spellcasting[/color]\n"
		for e in st.casting:
			t += "• %s (%s): DC %d, attack %s — %d spells%s\n" % [e.name, e.ability.to_upper(), e.dc, Rules.fmt_mod(e.attack), e.spells.size(), (" prepared, spellbook %d" % e.spellbook.size()) if e.has("spellbook") else ""]
		if not st.slots.is_empty():
			t += "Slots: %s\n" % "  ".join(PackedStringArray(range(st.slots.size()).map(func(i): return "L%d×%d" % [i + 1, st.slots[i]])))
		if st.pact.count > 0:
			t += "Pact slots: %d × level %d\n" % [st.pact.count, st.pact.level]
	if not st.resources.is_empty():
		t += "\n[color=#c9a14a]Resources[/color]\n"
		for k in st.resources:
			var r: Dictionary = st.resources[k]
			t += "• %s: %d (%s rest)\n" % [r.name, r.max, r.reset]
	if ch.get("inventory", null) is Array:
		t += "\n[color=#c9a14a]Gear[/color]\n"
		t += "Coins: %s\n" % Inventory.fmt_coins(Inventory.coins(ch))
		t += "Load: %s / %d lb\n" % [Inventory._lb_txt(snappedf(float(st.load_lb), 0.1)), int(st.capacity)]
		if not st.magic.items.is_empty():
			t += "Magic: %s\n" % ", ".join(st.magic.items)
	sheet_rt.text = t

func _fit() -> void:
	position = Vector2.ZERO
	size = get_viewport_rect().size
