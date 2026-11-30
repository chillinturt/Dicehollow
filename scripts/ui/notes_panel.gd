class_name NotesPanel
extends VBoxContainer
## The table's papers (plan chat 9). The DM gets three tabs: notes on the scene in front of them, the campaign
## journal (an entry ticked "Players see this" becomes a party journal page), and handouts (a picture and/or
## text shown to everyone or to chosen characters). Players get the handouts they have been shown and the party
## journal. Everything the DM changes goes to the host as a request (dm_note, dm_journal, dm_handout); see
## Session "handouts, notes and the journal".

var dm := false
var tabs: TabContainer
# Scene notes
var _note_edit: TextEdit
var _note_lbl: Label
var _note_scene := ""
var _note_timer: Timer
# Journal
var _j_list: ItemList
var _j_title: LineEdit
var _j_text: TextEdit
var _j_shared: CheckBox
var _j_sel := ""
# Handouts (DM)
var _h_list: ItemList
var _h_title: LineEdit
var _h_text: TextEdit
var _h_img := ""
var _h_img_rect: TextureRect
var _h_img_lbl: Label
var _h_everyone: CheckBox
var _h_people: VBoxContainer
var _h_picks := {}
var _h_sel := ""
var _h_buttons: HBoxContainer
var _file: FileDialog
# Player views
var _p_list: ItemList
var _p_view: VBoxContainer
var _pj_list: ItemList
var _pj_view: VBoxContainer
var _p_sel := ""

func _init(for_dm: bool) -> void:
	dm = for_dm
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	tabs = TabContainer.new()
	UIKit.expand(tabs, true, true)
	add_child(tabs)
	if dm:
		_build_notes()
		_build_journal()
		_build_handouts()
	else:
		_build_player_handouts()
		_build_player_journal()

func _ready() -> void:
	Session.notes_changed.connect(refresh)
	Session.handouts_changed.connect(refresh)
	Session.state_changed.connect(func(_e): if not dm: refresh())
	Session.bg_arrived.connect(func(_k): refresh())
	refresh()

## Show the handout with this id (players: from their list).
func show_handout(id: String) -> void:
	if dm:
		tabs.current_tab = 2
		_h_sel = id
		_load_handout()
	else:
		tabs.current_tab = 0
		_p_sel = id
	refresh()

func refresh() -> void:
	if dm:
		_refresh_notes()
		_refresh_journal()
		_refresh_handouts()
	else:
		_refresh_player()

# ================================================================ DM: scene notes

func _build_notes() -> void:
	var v := UIKit.vbox(6)
	v.name = "Scene notes"
	tabs.add_child(v)
	_note_lbl = UIKit.lbl("", 14, UIKit.GOLD)
	v.add_child(_note_lbl)
	var hint := UIKit.lbl("Only you see these. They are kept with this scene and saved with the game.", 12, UIKit.MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(hint)
	_note_edit = TextEdit.new()
	_note_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_note_edit.placeholder_text = "Read-aloud text, what the monsters know, where the secret door is…"
	UIKit.expand(_note_edit, true, true)
	_note_edit.custom_minimum_size = Vector2(0, 260)
	v.add_child(_note_edit)
	_note_timer = Timer.new()
	_note_timer.one_shot = true
	_note_timer.wait_time = 0.8
	_note_timer.timeout.connect(_save_note)
	add_child(_note_timer)
	_note_edit.text_changed.connect(func(): _note_timer.start())
	_note_edit.focus_exited.connect(func():
		if not _note_timer.is_stopped():
			_note_timer.stop()
			_save_note())

func _save_note() -> void:
	if str(Session.scene_notes.get(_note_scene, "")) == _note_edit.text:
		return
	Session.request({"type": "dm_note", "scene": _note_scene, "text": _note_edit.text})

func _refresh_notes() -> void:
	var sid := Session.notes_scene()
	var nm := str(Session.scenes.get(sid, {}).get("name", Session.vstate.get("name", "this map"))) if sid != "" else str(Session.vstate.get("name", "this map"))
	_note_lbl.text = "Notes on %s" % nm
	if sid != _note_scene or not _note_edit.has_focus():
		if sid != _note_scene and not _note_timer.is_stopped():
			_note_timer.stop()
			_save_note()
		_note_scene = sid
		var want := str(Session.scene_notes.get(sid, ""))
		if _note_edit.text != want:
			_note_edit.text = want

# ================================================================ DM: journal

func _build_journal() -> void:
	var h := UIKit.hbox(10)
	h.name = "Journal"
	tabs.add_child(h)
	var left := UIKit.vbox(6)
	left.custom_minimum_size = Vector2(240, 0)
	h.add_child(left)
	_j_list = ItemList.new()
	UIKit.expand(_j_list, true, true)
	_j_list.item_selected.connect(func(i):
		_j_sel = str(_j_list.get_item_metadata(i))
		_load_journal())
	left.add_child(_j_list)
	left.add_child(UIKit.btn("+ New entry", func():
		_j_sel = ""
		_j_title.text = ""
		_j_text.text = ""
		_j_shared.button_pressed = false
		_j_list.deselect_all()
		_j_title.grab_focus(), "Start a new journal entry"))
	var right := UIKit.vbox(6)
	UIKit.expand(right, true, true)
	h.add_child(right)
	_j_title = UIKit.line("", "Title (Session 3: the goblin warrens)")
	right.add_child(_j_title)
	_j_text = TextEdit.new()
	_j_text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_j_text.placeholder_text = "What happened, who the party met, loose ends…"
	UIKit.expand(_j_text, true, true)
	_j_text.custom_minimum_size = Vector2(0, 220)
	right.add_child(_j_text)
	_j_shared = UIKit.check("Players see this (a party journal page)", false)
	_j_shared.tooltip_text = "Ticked, every player can read this entry in their 📜 Handouts window, under Party journal."
	right.add_child(_j_shared)
	var row := UIKit.hbox(6)
	row.add_child(UIKit.expand(UIKit.btn("Save entry", _save_journal, "Save this entry (a new one if none is picked)")))
	row.add_child(UIKit.btn("Delete", func():
		if _j_sel != "":
			Session.request({"type": "dm_journal", "op": "remove", "id": _j_sel})
			_j_sel = "", "Delete the picked entry"))
	right.add_child(row)

func _save_journal() -> void:
	var t := _j_title.text.strip_edges()
	if t == "" and _j_text.text.strip_edges() == "":
		return
	if _j_sel == "":
		Session.request({"type": "dm_journal", "op": "add", "title": t if t != "" else "Untitled", "text": _j_text.text, "on": _j_shared.button_pressed})
		# The new entry is the newest: pick it once the list comes back.
		_j_sel = "*new"
	else:
		Session.request({"type": "dm_journal", "op": "edit", "id": _j_sel, "title": t if t != "" else "Untitled", "text": _j_text.text, "on": _j_shared.button_pressed})

func _load_journal() -> void:
	for e in Session.journal:
		if str(e.id) == _j_sel:
			_j_title.text = str(e.title)
			_j_text.text = str(e.text)
			_j_shared.button_pressed = bool(e.get("shared", false))

func _refresh_journal() -> void:
	if _j_sel == "*new" and not Session.journal.is_empty():
		_j_sel = str(Session.journal[-1].id)
	_j_list.clear()
	for e in Session.journal:
		var i := _j_list.add_item(("👁 " if e.get("shared", false) else "") + (str(e.title) if str(e.title) != "" else "Untitled"))
		_j_list.set_item_metadata(i, str(e.id))
		_j_list.set_item_tooltip(i, "Players can read this entry" if e.get("shared", false) else "Only you see this entry")
		if str(e.id) == _j_sel:
			_j_list.select(i)
	if _j_list.item_count == 0:
		_j_list.add_item("(no entries yet)")
		_j_list.set_item_disabled(0, true)
		_j_list.set_item_metadata(0, "")

# ================================================================ DM: handouts

func _build_handouts() -> void:
	var h := UIKit.hbox(10)
	h.name = "Handouts"
	tabs.add_child(h)
	var left := UIKit.vbox(6)
	left.custom_minimum_size = Vector2(240, 0)
	h.add_child(left)
	_h_list = ItemList.new()
	UIKit.expand(_h_list, true, true)
	_h_list.item_selected.connect(func(i):
		_h_sel = str(_h_list.get_item_metadata(i))
		_load_handout())
	left.add_child(_h_list)
	left.add_child(UIKit.btn("+ New handout", func():
		_h_sel = ""
		_load_handout()
		_h_list.deselect_all()
		_h_title.grab_focus(), "Make a new handout"))
	var sc_body := UIKit.vbox(6)
	var right := UIKit.scroll(sc_body)
	UIKit.expand(right, true, true)
	h.add_child(right)
	sc_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_h_title = UIKit.line("", "Title (A letter sealed with black wax)")
	sc_body.add_child(_h_title)
	var pic_row := UIKit.hbox(6)
	pic_row.add_child(UIKit.btn("🖼 Picture…", func(): _file.popup_centered_ratio(0.6), "A picture to show: a map, a letter, a portrait (PNG, JPG, WebP)"))
	pic_row.add_child(UIKit.btn("No picture", func():
		_h_img = ""
		_show_img(), "Take the picture off this handout"))
	_h_img_lbl = UIKit.lbl("", 12, UIKit.MUTED)
	UIKit.expand(_h_img_lbl)
	pic_row.add_child(_h_img_lbl)
	sc_body.add_child(pic_row)
	_h_img_rect = TextureRect.new()
	_h_img_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_h_img_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_h_img_rect.custom_minimum_size = Vector2(0, 150)
	sc_body.add_child(_h_img_rect)
	_h_text = TextEdit.new()
	_h_text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_h_text.placeholder_text = "The text of the handout (optional)"
	_h_text.custom_minimum_size = Vector2(0, 140)
	sc_body.add_child(_h_text)
	sc_body.add_child(UIKit.lbl("Who sees it", 14, UIKit.GOLD))
	_h_everyone = UIKit.check("Everyone", true, func(p): _h_people.visible = not p)
	sc_body.add_child(_h_everyone)
	_h_people = UIKit.vbox(2)
	_h_people.visible = false
	sc_body.add_child(_h_people)
	_h_buttons = UIKit.hbox(6)
	sc_body.add_child(_h_buttons)
	_file = FileDialog.new()
	_file.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_file.access = FileDialog.ACCESS_FILESYSTEM
	_file.use_native_dialog = true
	_file.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp, *.bmp ; Images"])
	_file.file_selected.connect(func(path):
		var key := CharacterStore.import_handout_image(path)
		if key == "":
			Session.status.emit("That picture couldn't be read.")
			return
		_h_img = key
		_show_img())
	add_child(_file)
	_load_handout()

func _show_img() -> void:
	var tex: Texture2D = CharacterStore.bg_texture(_h_img) if _h_img != "" else null
	_h_img_rect.texture = tex
	_h_img_rect.visible = tex != null
	_h_img_lbl.text = "" if _h_img != "" else "No picture"

func _load_handout() -> void:
	var h: Dictionary = Session.handouts.get(_h_sel, {})
	_h_title.text = str(h.get("title", ""))
	_h_text.text = str(h.get("text", ""))
	_h_img = str(h.get("image", ""))
	var to: Array = h.get("to", [])
	_h_everyone.button_pressed = to.is_empty()
	_h_people.visible = not to.is_empty()
	_h_picks = {}
	for id in to:
		_h_picks[str(id)] = true
	_show_img()
	_fill_people()
	_fill_handout_buttons()

func _fill_people() -> void:
	UIKit.clear(_h_people)
	var people := Session.handout_people()
	if people.is_empty():
		_h_people.add_child(UIKit.lbl("No characters in this game yet.", 12, UIKit.MUTED))
	for p in people:
		var id := str(p.id)
		_h_people.add_child(UIKit.check("%s%s" % [str(p.name), "" if p.here else "  (away)"], _h_picks.has(id), func(on):
			if on:
				_h_picks[id] = true
			else:
				_h_picks.erase(id)))

func _fill_handout_buttons() -> void:
	UIKit.clear(_h_buttons)
	if _h_sel == "" or not Session.handouts.has(_h_sel):
		_h_buttons.add_child(UIKit.expand(UIKit.btn("📜 Show to players", func(): _send_handout("add", true), "Pop it up on their screens now; they keep it in their Handouts list")))
		_h_buttons.add_child(UIKit.btn("Keep for later", func(): _send_handout("add", false), "Save it without showing anyone yet"))
	else:
		_h_buttons.add_child(UIKit.expand(UIKit.btn("Save changes", func(): _send_handout("edit", false), "Update the handout (players who have it see the new version)")))
		_h_buttons.add_child(UIKit.btn("📜 Show", func(): Session.request({"type": "dm_handout", "op": "show", "id": _h_sel}), "Pop it up on their screens again"))
		_h_buttons.add_child(UIKit.btn("Take back", func():
			Session.request({"type": "dm_handout", "op": "remove", "id": _h_sel})
			_h_sel = ""
			_load_handout(), "Remove it from every player's list"))

func _send_handout(op: String, show: bool) -> void:
	var t := _h_title.text.strip_edges()
	if t == "" and _h_text.text.strip_edges() == "" and _h_img == "":
		Session.status.emit("Give the handout a title, some text or a picture first.")
		return
	var to: Array = [] if _h_everyone.button_pressed else _h_picks.keys()
	if not _h_everyone.button_pressed and to.is_empty():
		Session.status.emit("Tick who should see it, or Everyone.")
		return
	var req := {"type": "dm_handout", "op": op, "title": t, "text": _h_text.text, "image": _h_img, "targets": to, "on": show}
	if op == "edit":
		req.id = _h_sel
	else:
		_h_sel = "*new"
	Session.request(req)

func _refresh_handouts() -> void:
	if _h_sel == "*new" and not Session.handout_order.is_empty():
		_h_sel = str(Session.handout_order[-1])
		_load_handout()
	_h_list.clear()
	for id in Session.handout_order:
		var h: Dictionary = Session.handouts.get(id, {})
		if h.is_empty():
			continue
		var who := "everyone" if h.to.is_empty() else "%d character%s" % [h.to.size(), "" if h.to.size() == 1 else "s"]
		var i := _h_list.add_item("%s%s" % ["🖼 " if str(h.image) != "" else "", str(h.title)])
		_h_list.set_item_metadata(i, str(id))
		_h_list.set_item_tooltip(i, "For %s" % who)
		if str(id) == _h_sel:
			_h_list.select(i)
	if _h_list.item_count == 0:
		_h_list.add_item("(no handouts yet)")
		_h_list.set_item_disabled(0, true)
		_h_list.set_item_metadata(0, "")
	_fill_handout_buttons()

# ================================================================ players

func _build_player_handouts() -> void:
	var h := UIKit.hbox(10)
	h.name = "Handouts"
	tabs.add_child(h)
	_p_list = ItemList.new()
	_p_list.custom_minimum_size = Vector2(220, 0)
	_p_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_p_list.item_selected.connect(func(i):
		_p_sel = str(_p_list.get_item_metadata(i))
		_refresh_player())
	h.add_child(_p_list)
	_p_view = UIKit.vbox(6)
	var sc := UIKit.scroll(_p_view)
	UIKit.expand(sc, true, true)
	_p_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(sc)

func _build_player_journal() -> void:
	var h := UIKit.hbox(10)
	h.name = "Party journal"
	tabs.add_child(h)
	_pj_list = ItemList.new()
	_pj_list.custom_minimum_size = Vector2(220, 0)
	_pj_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pj_list.item_selected.connect(func(_i): _refresh_player())
	h.add_child(_pj_list)
	_pj_view = UIKit.vbox(6)
	var sc := UIKit.scroll(_pj_view)
	UIKit.expand(sc, true, true)
	_pj_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(sc)

func _refresh_player() -> void:
	var list: Array = Session.my_handouts
	if _p_sel == "" and not list.is_empty():
		_p_sel = str(list[-1].id)
	_p_list.clear()
	var shown: Dictionary = {}
	for i in range(list.size() - 1, -1, -1):
		var h: Dictionary = list[i]
		var k := _p_list.add_item("%s%s" % ["🖼 " if str(h.image) != "" else "", str(h.title)])
		_p_list.set_item_metadata(k, str(h.id))
		if str(h.id) == _p_sel:
			_p_list.select(k)
			shown = h
	UIKit.clear(_p_view)
	if list.is_empty():
		_p_view.add_child(UIKit.lbl("The DM hasn't shown you any handouts yet.", 14, UIKit.MUTED))
	elif not shown.is_empty():
		fill_view(_p_view, shown)
	# The party journal.
	var pages: Array = Session.vstate.get("journal", [])
	var keep := _pj_list.get_selected_items()
	var keep_id := str(_pj_list.get_item_metadata(keep[0])) if not keep.is_empty() else ""
	_pj_list.clear()
	var page: Dictionary = {}
	for e in pages:
		var k := _pj_list.add_item(str(e.title) if str(e.title) != "" else "Untitled")
		_pj_list.set_item_metadata(k, str(e.id))
		if str(e.id) == keep_id:
			_pj_list.select(k)
			page = e
	if page.is_empty() and not pages.is_empty():
		_pj_list.select(pages.size() - 1)
		page = pages[-1]
	UIKit.clear(_pj_view)
	if pages.is_empty():
		_pj_view.add_child(UIKit.lbl("No party journal pages yet. The DM can share entries from their journal.", 14, UIKit.MUTED))
	else:
		_pj_view.add_child(UIKit.lbl(str(page.get("title", "")), 18, UIKit.GOLD))
		var t := UIKit.rich(str(page.get("text", "")).replace("[", "[lb]"), true)
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_pj_view.add_child(t)

## Fill `box` with handout `h`: its title, picture (or a note while it downloads) and text.
static func fill_view(box: Control, h: Dictionary) -> void:
	box.add_child(UIKit.lbl(str(h.get("title", "")), 20, UIKit.GOLD))
	var key := str(h.get("image", ""))
	if key != "":
		var tex: Texture2D = CharacterStore.bg_texture(key)
		if tex == null:
			box.add_child(UIKit.lbl("The picture is on its way…", 13, UIKit.MUTED))
		else:
			var pic := TextureRect.new()
			pic.texture = tex
			pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			var aspect := float(tex.get_height()) / maxf(1.0, float(tex.get_width()))
			pic.custom_minimum_size = Vector2(0, clampf(560.0 * aspect, 160.0, 460.0))
			pic.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			box.add_child(pic)
	var text := str(h.get("text", ""))
	if text.strip_edges() != "":
		var t := UIKit.rich(text.replace("[", "[lb]"), true)
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_child(t)
