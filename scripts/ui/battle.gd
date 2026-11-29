extends Node2D
## The play screen shared by DM and players: battle map, tokens, hotbar, initiative, log and DM tools.

const CELL := 64
const MapViewScript := preload("res://scripts/ui/map_view.gd")
const MonsterEditorScript := preload("res://scripts/ui/monster_editor.gd")
const TokenScript := preload("res://scripts/ui/token.gd")
const Vfx := preload("res://scripts/ui/vfx.gd")
const RIGHT_W := 380   # inspect / log column
const BOTTOM_H := 214  # card / hotbar bar
const DM_W := 350      # DM toolbox
const EDGE_W := 28     # the tab on a screen edge that brings a hidden side panel back
const CAT_COLORS := {"attack": Color("#b5523b"), "spell": Color("#6b4fb0"), "feature": Color("#b08a2e"), "basic": Color("#4a5a6e"), "toggle": Color("#2f7a6a")}

var map_view: Node2D
var tokens_root: Node2D
var fx_root: Node2D
var cam: Camera2D
var tokens := {}

# HUD
var hud: CanvasLayer
var ui: Control
var init_row: HBoxContainer
var title_lbl: Label
var round_lbl: Label
var log_rt: RichTextLabel
var chat_in: LineEdit
var inspect_box: VBoxContainer
var card_box: HBoxContainer
var hotbar: HFlowContainer
var cat_row: HBoxContainer
var econ_lbl: RichTextLabel
var end_btn: Button
var auto_btn: Button
var auto_use_resources := true  # Auto Turn may spend spell slots / limited-use features
var auto_move := true  # Auto Turn may move
var tip: RichTextLabel
var banner: Label
var mode_lbl: Label
var dm_tabs: TabContainer
var dm_box: PanelContainer     # the DM toolbox: a title row (fold, hide) over dm_tabs
var dm_stub: Button            # left-edge tab that brings the hidden DM toolbox back
var side_stub: Button          # right-edge tab that brings the hidden details column back
var view_menu: MenuButton
var dm_shown := true           # the DM toolbox is showing (F1); per-player setting [ui] dm_panel
var side_shown := true         # the details / log column is showing (F2); [ui] side_panel
var dice_tray: DiceTray
var confirm_btn: Button
var cancel_btn: Button
var prompt_box: PanelContainer
var stage_bar: PanelContainer   # "Backstage: <scene>" while the DM edits a scene away from the party
var stage_lbl: Label
var legend_lbl: Label
var _hurt_warned := {}   # cid -> true once "badly hurt" has sounded, until healed above the line

# Interaction state
var selected_cid := ""
var control_cid := ""
var mode := ""              # "", "target", "paint", "place_monster", "spawn"
var pending := {}
var paint_value := 1
var brush := 1
var place_obj := "chest"       # DM: object kind placed in "place_object" mode (MapObjects.PLACEABLE)
var place_obj_locked := false
var stream_chk: CheckBox
var bg_top_chk: CheckBox
var place_mid := ""
var place_ally := false
var hot_cat := "all"
var free_move := false
var painting := false
var paint_buffer: Array = []
var panning := false
var event_queue: Array = []
var playing := false
var last_turn_id := ""
var monster_filter := ""
var mon_fill: Callable
var mon_list: ItemList
var bg_dialog: FileDialog
var bg_fit := true
var _last_hit_col := Color("#ffcf8a")   # spark colour for the next damage number, from the last attack's fx
var shown_hit := ""       # id of the held weapon hit this player was last asked about
var fix_panel: PanelContainer   # "Use Lucky?" and the like (see EngineBase.FIX_NAMES)
var fix_title: Label
var fix_detail: Label
var fix_for: Label
var fix_id := ""
# DM tools: extra selected creatures (Ctrl+click) and the inspect panel's remembered inputs.
var selected_ids: Array = []
var place_hidden := false
var dm_amount := 5
var dm_dtype := "untyped"
var dm_cond_rounds := 0
var roll_pick := "save:dex"
var roll_dc := 15
var roll_damage := ""
var roll_half := true
var _inspect_key := ""
var map_pick: OptionButton
var map_name_edit: LineEdit
var hidden_lbl: Label
var rest_lbl: Label
var rest_btns: Array = []   # [finish, interrupt] buttons on the DM's Combat tab
var dm_restcast := true     # rests pause before the end so casters can restcast
var labels_box: VBoxContainer   # DM map tab: the map's place names
var _ending := false
var top_bar: PanelContainer
var bottom_bar: PanelContainer
var right_panel: PanelContainer
# Character sheets and levelling.
var sheet_win: CharacterSheet
var portrait_win: DialogPanel
var sheet_cid := ""
var level_win: LevelUpWizard
var _announced_levels := {}   # cid -> allowed level already announced to this player
var party_box: VBoxContainer
# Inventory and shop windows (InventoryPanel, ShopPanel) and the DM's Loot tab.
var inv_win: DialogPanel
var inv_panel: InventoryPanel
var inv_cid := ""
var _inv_key := 0
var shop_win: DialogPanel
var shop_panel: ShopPanel
var shop_cid := ""
var _shop_key := 0
var stash_win: DialogPanel
var stash_panel: StoragePanel
var stash_cid := ""
var stash_obj := ""
var _stash_key := 0
var craft_win: DialogPanel
var craft_panel: CraftingPanel
var craft_cid := ""
var _craft_key := 0
var dm_downtime_days := 7
var _sheet_inv_key := 0
var loot_status: Label
var loot_picker: ItemPicker
var loot_shop := {"kind": "general", "name": "", "markup": 100, "buyback": 50, "magic_buyback": 25, "magic_max": "uncommon"}
var stock_picker: ItemPicker
var stock_qty := 0
var loot_coins := 50
var loot_coin := "gp"
var dm_xp_amount := 100
var dm_xp_split := true
# Fog of war: what this screen may show ({} = everything; see Fog.view_for).
var fog_view := {}
var fog_preview := false   # DM: look through the party's eyes
var fog_mode_opt: OptionButton
var fog_range_opt: OptionButton
var light_opt: OptionButton
var fog_shared_chk: CheckBox
# Scenes (the DM's Scenes tab) and the 🗺 Places window.
var scenes_list: ItemList
var scene_box: VBoxContainer
var scene_sel := ""
var _scene_sig := ""
var scene_name_edit: LineEdit
var scene_shown_chk: CheckBox
var scene_light_opt: OptionButton
var scene_fog_opt: OptionButton
var scene_go_btn: Button
var scene_edit_btn: Button
var scene_show_btn: Button
var scene_rm_btn: Button
var scene_info: Label
var scene_maps_pick: OptionButton
var scene_import_pick: OptionButton
var scene_import_row: HBoxContainer
var scene_save_note: Label
var places_btn: Button
var places_win: DialogPanel
var places_list: ItemList
var places_preview: Control
var places_note: Label
var places_want := ""
# The 🌙 Restcasting window (open while a rest waits for the DM to finish it).
var rest_win_btn: Button
var rest_win: DialogPanel
var rest_who: OptionButton
var rest_status: Label
var rest_bar: ProgressBar
var rest_spells: VBoxContainer
var rest_log: Label
var rest_task_what: LineEdit
var rest_task_min: SpinBox
var rest_task_sec: SpinBox
var rest_was_on := false
const FOG_REVEAL := 10     # paint_value for the DM's reveal / re-fog brushes
const FOG_HIDE := 11

func _ready() -> void:
	RenderingServer.set_default_clear_color(UIKit.BG)
	map_view = MapViewScript.new()
	add_child(map_view)
	tokens_root = Node2D.new()
	add_child(tokens_root)
	fx_root = Node2D.new()
	add_child(fx_root)
	cam = Camera2D.new()
	add_child(cam)
	cam.make_current()
	_build_hud()
	Session.state_changed.connect(_on_state)
	Session.chat_received.connect(func(t): log_rt.append_text("\n[color=#9fe6ff]%s[/color]" % t))
	Session.portrait_arrived.connect(func(_k): _sync_tokens([]); _refresh_ui())
	Session.players_changed.connect(_refresh_dm)
	Session.sheets_changed.connect(_on_sheets_changed)
	Session.session_ended.connect(_on_session_ended)
	Session.status.connect(func(t): _flash(t))
	Session.scene_view_arrived.connect(_on_scene_view)
	Session.scenes_changed.connect(func(): _fill_scene_imports(); _refresh_scenes())
	bg_dialog = FileDialog.new()
	bg_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	bg_dialog.access = FileDialog.ACCESS_FILESYSTEM
	bg_dialog.use_native_dialog = true
	bg_dialog.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp, *.bmp ; Images"])
	bg_dialog.file_selected.connect(_on_bg_file)
	add_child(bg_dialog)
	map_view.set_state(Session.vstate)
	_update_fog()
	cam.position = Vector2(Session.vstate.w, Session.vstate.h) * CELL * 0.5
	cam.zoom = Vector2.ONE * 0.8
	_sync_tokens([])
	for line in Session.vstate.get("log", []):
		log_rt.append_text("\n" + line)
	_refresh_ui()
	if Session.role == "player":
		_flash("Waiting for the DM…" if Session.vstate.combatants.is_empty() else "Connected.")

# ================================================================ HUD construction

func _build_hud() -> void:
	hud = CanvasLayer.new()
	add_child(hud)
	ui = Control.new()
	ui.theme = UIKit.theme()
	ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(ui)
	# Top bar. Its height comes from its contents; the side panels are laid out under it (_layout_hud).
	var top = UIKit.panel(null, Color("#17131f"))
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_bottom = 0
	top_bar = top
	ui.add_child(top)
	var th = UIKit.hbox(14)
	top.add_child(th)
	var tv = UIKit.vbox(2)
	tv.custom_minimum_size = Vector2(250, 0)
	title_lbl = UIKit.lbl(Session.game_name if Session.game_name != "" else "Dicehollow", 20, UIKit.GOLD)
	round_lbl = UIKit.lbl("", 14, UIKit.MUTED)
	tv.add_child(title_lbl)
	tv.add_child(round_lbl)
	th.add_child(tv)
	var isc = ScrollContainer.new()
	isc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	UIKit.expand(isc, true, true)
	init_row = UIKit.hbox(6)
	isc.add_child(init_row)
	th.add_child(isc)
	var tb = UIKit.vbox(4)
	var tbr = UIKit.hbox(4)
	tbr.add_child(UIKit.expand(UIKit.btn("Leave", _leave, "Leave the game")))
	tbr.add_child(UIKit.expand(UIKit.btn("Center", func(): _center_on(control_cid if control_cid != "" else selected_cid), "Center the view on your character")))
	places_btn = UIKit.btn("🗺 Places", func(): _open_places(), "The places the party knows: look at the ground explored there")
	places_btn.visible = false
	tbr.add_child(UIKit.expand(places_btn))
	rest_win_btn = UIKit.btn("🌙 Restcasting", func(): _open_restcast(), "A rest is under way: cast spells and rituals, or spend time on downtime tasks, before it ends (less than an hour each)")
	rest_win_btn.visible = false
	tbr.add_child(UIKit.expand(rest_win_btn))
	tbr.add_child(_build_view_menu())
	tb.add_child(tbr)
	tb.add_child(_build_volume())
	th.add_child(tb)
	# Right column: inspect + log + chat.
	var rightp = UIKit.panel(null, Color("#17131f"))
	rightp.anchor_left = 1.0
	rightp.anchor_right = 1.0
	rightp.anchor_bottom = 1.0
	rightp.offset_left = -RIGHT_W
	rightp.offset_top = 98
	right_panel = rightp
	ui.add_child(rightp)
	var rv = UIKit.vbox(6)
	rightp.add_child(rv)
	# Its title row: what the column is for, and » to fold the whole column away (F2).
	var rh = UIKit.hbox(4)
	rh.add_child(UIKit.expand(UIKit.lbl("Details", 14, UIKit.GOLD)))
	var rhide = UIKit.btn("»", func(): _set_panel("side", false), "Hide this panel to see more of the map (F2). The « tab on the right edge brings it back.")
	rhide.custom_minimum_size = Vector2(30, 0)
	rh.add_child(rhide)
	rv.add_child(rh)
	inspect_box = UIKit.vbox(4)
	var isc2 = UIKit.scroll(inspect_box)
	isc2.custom_minimum_size = Vector2(0, 250)
	isc2.size_flags_vertical = Control.SIZE_EXPAND_FILL
	isc2.size_flags_stretch_ratio = 1.1
	rv.add_child(isc2)
	# The log folds away too, leaving the whole column to the selected creature.
	var logv := UIKit.section(rv, "Combat log", "hud.log", true, "The story of the fight: every roll, hit and spell.")
	UIKit.expand(logv, true, true)
	log_rt = UIKit.rich("", false)
	log_rt.scroll_following = true
	log_rt.custom_minimum_size = Vector2(0, 80)
	UIKit.expand(log_rt, true, true)
	log_rt.add_theme_font_size_override("normal_font_size", 14)
	log_rt.add_theme_font_size_override("bold_font_size", 14)
	logv.add_child(log_rt)
	chat_in = UIKit.line("", "Chat, or /roll 2d6+3")
	chat_in.text_submitted.connect(func(t): Session.send_chat(t); chat_in.clear())
	rv.add_child(chat_in)
	# Bottom bar: character card, hotbar, economy. It grows upwards if its contents ever need more room.
	var bottom = UIKit.panel(null, Color("#17131f"))
	bottom.anchor_top = 1.0
	bottom.anchor_bottom = 1.0
	bottom.anchor_right = 1.0
	bottom.offset_top = -BOTTOM_H
	bottom.offset_right = -(RIGHT_W + 6)
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bottom_bar = bottom
	ui.add_child(bottom)
	var bh = UIKit.hbox(10)
	bottom.add_child(bh)
	card_box = UIKit.hbox(8)
	card_box.custom_minimum_size = Vector2(340, 0)
	bh.add_child(card_box)
	var hv = UIKit.vbox(4)
	UIKit.expand(hv, true, true)
	cat_row = UIKit.hbox(4)
	hv.add_child(cat_row)
	for cat in [["all", "All"], ["attack", "Attacks"], ["spell", "Spells"], ["feature", "Features"], ["basic", "Actions"]]:
		var key: String = cat[0]
		var b = UIKit.btn(cat[1], func(): hot_cat = key; Sfx.play("click", 0.0); _refresh_hotbar())
		b.toggle_mode = true
		b.set_meta("cat", key)
		cat_row.add_child(b)
	hotbar = HFlowContainer.new()
	hotbar.add_theme_constant_override("h_separation", 5)
	hotbar.add_theme_constant_override("v_separation", 5)
	var hsc = UIKit.scroll(hotbar)
	UIKit.expand(hsc, true, true)
	hv.add_child(hsc)
	bh.add_child(hv)
	var ev = UIKit.vbox(6)
	ev.custom_minimum_size = Vector2(170, 0)
	econ_lbl = UIKit.rich("", true)
	econ_lbl.custom_minimum_size = Vector2(170, 80)
	ev.add_child(econ_lbl)
	end_btn = UIKit.btn("End Turn", func(): Session.request({"type": "end_turn"}), "End your turn (E)")
	end_btn.custom_minimum_size = Vector2(0, 44)
	end_btn.add_theme_font_size_override("font_size", 18)
	ev.add_child(end_btn)
	var ar = UIKit.hbox(4)
	auto_btn = UIKit.btn("⚙ Auto Turn", func(): Session.request({"type": "ai_turn", "cid": control_cid, "resources": auto_use_resources, "move": auto_move}), "Let the AI play this turn: it moves, picks the best attack or spell and ends the turn.")
	UIKit.expand(auto_btn)
	ar.add_child(auto_btn)
	# Auto Turn settings live in a small menu so the column stays short.
	var opts = MenuButton.new()
	opts.text = "▾"
	opts.flat = false
	opts.tooltip_text = "Auto Turn settings"
	opts.custom_minimum_size = Vector2(30, 0)
	var pm: PopupMenu = opts.get_popup()
	pm.add_check_item("Auto Turn may use resources", 0)
	pm.set_item_checked(0, auto_use_resources)
	pm.set_item_tooltip(0, "Off: Auto Turn never spends spell slots or limited-use features; it sticks to weapons, cantrips and free actions.")
	pm.add_check_item("Auto Turn may move", 1)
	pm.set_item_checked(1, auto_move)
	pm.set_item_tooltip(1, "Off: Auto Turn never moves, Dashes or repositions; it acts from where you stand.")
	pm.id_pressed.connect(func(id):
		var i := pm.get_item_index(id)
		pm.set_item_checked(i, not pm.is_item_checked(i))
		if id == 0:
			auto_use_resources = pm.is_item_checked(i)
		else:
			auto_move = pm.is_item_checked(i))
	ar.add_child(opts)
	# Which of your abilities (Lucky...) are used for you, and which ask first.
	var fix_menu := MenuButton.new()
	fix_menu.text = "🎲"
	fix_menu.flat = false
	fix_menu.tooltip_text = "Lucky, Indomitable and similar abilities: ask me first, or use them automatically"
	fix_menu.custom_minimum_size = Vector2(30, 0)
	var fpm: PopupMenu = fix_menu.get_popup()
	fpm.about_to_popup.connect(func(): _fill_fix_menu(fpm))
	fpm.id_pressed.connect(func(id):
		var fid: String = str(fpm.get_item_metadata(fpm.get_item_index(id)))
		var c: Dictionary = _fix_target()
		if fid != "" and not c.is_empty():
			var on: bool = not bool(c.get("toggles", {}).get("auto_fix", {}).get(fid, false))
			Session.request({"type": "set_auto_fix", "cid": c.id, "id": fid, "on": on}))
	ar.add_child(fix_menu)
	ev.add_child(ar)
	bh.add_child(ev)
	# DM toolbox (left), sized to the space between the top and bottom bars.
	if Session.is_dm():
		dm_box = PanelContainer.new()
		dm_box.add_theme_stylebox_override("panel", UIKit.sb(Color("#17131f"), Color(0, 0, 0, 0), 0, 6, 4))
		dm_box.position = Vector2(8, 100)
		dm_box.custom_minimum_size = Vector2(DM_W, 0)
		dm_box.size = Vector2(DM_W, 470)
		ui.add_child(dm_box)
		var dmv = UIKit.vbox(2)
		dm_box.add_child(dmv)
		var dh = UIKit.hbox(4)
		dh.add_child(UIKit.expand(UIKit.lbl("DM tools", 14, UIKit.GOLD)))
		var fold_btn = UIKit.btn("▸▸", func(): UIKit.fold_all(dm_tabs.get_current_tab_control(), false), "Fold every section on this tab, to see what's there at a glance")
		fold_btn.custom_minimum_size = Vector2(34, 0)
		dh.add_child(fold_btn)
		var unfold_btn = UIKit.btn("▾▾", func(): UIKit.fold_all(dm_tabs.get_current_tab_control(), true), "Open every section on this tab")
		unfold_btn.custom_minimum_size = Vector2(34, 0)
		dh.add_child(unfold_btn)
		var dhide = UIKit.btn("«", func(): _set_panel("dm", false), "Hide the DM tools to see more of the map (F1). The » tab on the left edge brings them back.")
		dhide.custom_minimum_size = Vector2(30, 0)
		dh.add_child(dhide)
		dmv.add_child(dh)
		dm_tabs = TabContainer.new()
		UIKit.expand(dm_tabs, true, true)
		# Narrower tabs and padding than the theme's, so all six titles fit across the column.
		dm_tabs.add_theme_font_size_override("font_size", 13)
		dm_tabs.add_theme_constant_override("side_margin", 0)
		dm_tabs.add_theme_stylebox_override("tab_selected", UIKit.sb(Color("#3a3050"), UIKit.GOLD, 1, 4, 5))
		dm_tabs.add_theme_stylebox_override("tab_unselected", UIKit.sb(UIKit.PANEL_2, Color(0, 0, 0, 0), 0, 4, 5))
		dm_tabs.add_theme_stylebox_override("tab_hovered", UIKit.sb(Color("#332a46"), UIKit.GOLD_SOFT, 1, 4, 5))
		dm_tabs.add_theme_stylebox_override("panel", UIKit.sb(UIKit.PANEL, UIKit.GOLD_SOFT, 1, 6, 6))
		dmv.add_child(dm_tabs)
		_build_dm()
	# Tabs on the screen edges that bring back a hidden side panel.
	dm_stub = _edge_tab("»", "Show the DM tools (F1)", func(): _set_panel("dm", true))
	side_stub = _edge_tab("«", "Show the details and combat log panel (F2)", func(): _set_panel("side", true))
	top.resized.connect(_layout_hud)
	bottom.resized.connect(_layout_hud)
	get_viewport().size_changed.connect(_layout_hud)
	_layout_hud.call_deferred()
	# Floating helpers.
	tip = UIKit.rich("", true)
	tip.autowrap_mode = TextServer.AUTOWRAP_OFF
	tip.selection_enabled = false
	tip.add_theme_font_size_override("normal_font_size", 15)
	tip.add_theme_font_size_override("bold_font_size", 15)
	tip.add_theme_color_override("default_color", Color.WHITE)
	tip.add_theme_stylebox_override("normal", UIKit.sb(Color(0.03, 0.02, 0.06, 0.88), UIKit.GOLD, 1, 4, 8))
	tip.z_index = 10
	tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tip.visible = false
	tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(tip)
	banner = UIKit.lbl("", 30, UIKit.GOLD)
	banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	banner.offset_top = 110
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	banner.add_theme_color_override("font_outline_color", Color.BLACK)
	banner.add_theme_constant_override("outline_size", 8)
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.modulate.a = 0.0
	ui.add_child(banner)
	# What the current mode wants ("Fire Bolt: choose a target"), centred over the map under the top bar
	# (see _place_prompt), with Confirm and Cancel buttons.
	prompt_box = UIKit.panel(null, Color(0.05, 0.03, 0.09, 0.9), UIKit.GOLD)
	prompt_box.add_theme_stylebox_override("panel", UIKit.sb(Color(0.05, 0.03, 0.09, 0.9), UIKit.GOLD, 2, 6, 10))
	var mh = UIKit.hbox(8)
	prompt_box.add_child(mh)
	mode_lbl = UIKit.lbl("", 17, Color.WHITE)
	mode_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	UIKit.expand(mode_lbl)
	mh.add_child(mode_lbl)
	confirm_btn = UIKit.btn("✓ Confirm", _confirm_targets, "Use the targets chosen so far (Enter)")
	mh.add_child(confirm_btn)
	cancel_btn = UIKit.btn("✕ Cancel", _user_cancel, "Put the action back (right-click or Esc)")
	mh.add_child(cancel_btn)
	ui.add_child(prompt_box)
	prompt_box.visible = false
	# While the DM works on a scene backstage (Session.open_backstage): what they're looking at, and the way back.
	stage_bar = UIKit.panel(null, Color(0.1, 0.05, 0.18, 0.94), Color("#c9a7ff"))
	stage_bar.add_theme_stylebox_override("panel", UIKit.sb(Color(0.1, 0.05, 0.18, 0.94), Color("#c9a7ff"), 2, 6, 8))
	var sth = UIKit.hbox(10)
	stage_bar.add_child(sth)
	stage_lbl = UIKit.lbl("", 15, Color("#e6d4ff"))
	stage_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sth.add_child(stage_lbl)
	sth.add_child(UIKit.btn("↩ Back to the party", func(): Session.request({"type": "dm_scene_edit", "id": ""}),
		"Stop editing and look at the party's scene again. Everything you did here is kept in the scene book."))
	ui.add_child(stage_bar)
	stage_bar.visible = false
	confirm_btn.visible = false
	# Symbols used on the hotbar, for newer players (hidden with tips off).
	cat_row.add_child(UIKit.expand(Control.new()))
	legend_lbl = UIKit.lbl("◇ cantrip   L1 spell level   ◐ bonus action   1–0 keys", 12, UIKit.MUTED)
	legend_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	legend_lbl.visible = _tips_on()
	cat_row.add_child(legend_lbl)
	# Dice rolls, in the bottom-left corner of the map (see DiceTray; each player picks what it shows).
	dice_tray = DiceTray.new()
	ui.add_child(dice_tray)
	dice_tray.visible = bool(_ui_get("dice_tray", true))
	dm_shown = bool(_ui_get("dm_panel", true))
	side_shown = bool(_ui_get("side_panel", true))
	_apply_panels()

## A narrow tab on the left or right edge of the screen that brings a hidden panel back.
func _edge_tab(text: String, tip_text: String, cb: Callable) -> Button:
	var b = UIKit.btn(text, cb, tip_text)
	b.custom_minimum_size = Vector2(EDGE_W, 72)
	b.size = b.custom_minimum_size
	b.add_theme_font_size_override("font_size", 18)
	b.visible = false
	ui.add_child(b)
	return b

## Where the map's open area starts and ends across the screen, past whichever side panels are showing.
func _left_edge() -> float:
	return (maxf(DM_W, dm_box.size.x) + 16.0) if dm_box != null and dm_shown else (EDGE_W + 8.0 if dm_box != null else 8.0)

func _right_edge() -> float:
	var vp := ui.get_viewport_rect().size
	return vp.x - (RIGHT_W + 6.0 if side_shown else EDGE_W + 6.0)

## The View menu in the top bar: which panels show, the log, beginner tips, and folding every section.
func _build_view_menu() -> MenuButton:
	view_menu = MenuButton.new()
	view_menu.text = "☰ View"
	view_menu.flat = false
	view_menu.tooltip_text = "Show or hide panels, fold sections away, beginner tips"
	var pm: PopupMenu = view_menu.get_popup()
	if Session.is_dm():
		pm.add_check_item("DM tools (left)   F1", 0)
	pm.add_check_item("Details panel (right)   F2", 1)
	pm.add_check_item("Combat log", 2)
	pm.add_check_item("Dice tray", 3)
	pm.add_check_item("Beginner tips", 4)
	pm.add_separator()
	pm.add_item("Map only: hide both panels   F3", 5)
	pm.add_item("Show every panel", 6)
	pm.add_separator()
	pm.add_item("Open every section", 7)
	pm.add_item("Fold every section", 8)
	pm.about_to_popup.connect(func():
		var marks := {0: dm_shown, 1: side_shown, 2: UIKit.section_open("hud.log"), 3: dice_tray != null and dice_tray.visible, 4: _tips_on()}
		for id in marks:
			var i := pm.get_item_index(id)
			if i >= 0:
				pm.set_item_checked(i, marks[id]))
	pm.id_pressed.connect(_on_view_menu)
	return view_menu

func _on_view_menu(id: int) -> void:
	match id:
		0: _set_panel("dm", not dm_shown)
		1: _set_panel("side", not side_shown)
		2: _set_log(not UIKit.section_open("hud.log"))
		3:
			if dice_tray != null:
				dice_tray.visible = not dice_tray.visible
				_ui_set("dice_tray", dice_tray.visible)
		4: _set_tips(not _tips_on())
		5: _map_only(true)
		6: _map_only(false)
		7, 8:
			UIKit.fold_all(ui, id == 7)
			_inspect_key = "~"
			_refresh_ui()

## Opens or folds the combat log under the details panel.
func _set_log(on: bool) -> void:
	for n in right_panel.find_children("*", "Button", true, false):
		if n.has_meta("section_key") and str(n.get_meta("section_key")) == "hud.log":
			var body: Control = n.get_meta("section_body")
			if body.visible != on:
				n.emit_signal("pressed")
			return

## Shows or hides a side panel ("dm" for the DM tools, "side" for the details/log column). Remembered per player.
func _set_panel(which: String, on: bool) -> void:
	if which == "dm":
		dm_shown = on
	else:
		side_shown = on
	_ui_set(which + "_panel", on)
	Sfx.play("click", 0.0)
	_apply_panels()

## Both side panels at once: F3 hides both for a clear look at the map, and brings them back.
func _map_only(on: bool) -> void:
	dm_shown = not on
	side_shown = not on
	_ui_set("dm_panel", dm_shown)
	_ui_set("side_panel", side_shown)
	_apply_panels()

func _apply_panels() -> void:
	if dm_box != null:
		dm_box.visible = dm_shown
	if dm_stub != null:
		dm_stub.visible = dm_box != null and not dm_shown
	right_panel.visible = side_shown
	if side_stub != null:
		side_stub.visible = not side_shown
	bottom_bar.offset_right = -(RIGHT_W + 6) if side_shown else -(EDGE_W + 6)
	_layout_hud()

## A per-player HUD setting in user://settings.cfg [ui].
func _ui_get(key: String, default):
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS) != OK:
		return default
	return cfg.get_value("ui", key, default)

func _ui_set(key: String, value) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	cfg.set_value("ui", key, value)
	cfg.save(SETTINGS)

## Fit the side panels into the space the top and bottom bars leave, whatever their real heights.
func _layout_hud() -> void:
	if top_bar == null:
		return
	var vp := ui.get_viewport_rect().size
	var top_h := top_bar.size.y
	var bottom_top := vp.y - bottom_bar.size.y
	right_panel.offset_top = top_h + 6
	if dm_box != null:
		dm_box.position = Vector2(8, top_h + 6)
		dm_box.size = Vector2(DM_W, maxf(200.0, bottom_top - top_h - 12))
	var mid_y := top_h + (bottom_top - top_h) * 0.5 - 36.0
	if dm_stub != null:
		dm_stub.position = Vector2(2, mid_y)
	if side_stub != null:
		side_stub.position = Vector2(vp.x - maxf(EDGE_W, side_stub.size.x) - 2, mid_y)
	var left := _left_edge()
	dice_tray.position = Vector2(left, top_h + 6)
	dice_tray.size = Vector2(DiceTray.CARD_W + 8.0, maxf(100.0, bottom_top - top_h - 12))
	# The "Your turn" banner sits below where the action prompt goes.
	banner.offset_top = top_h + 70
	_place_prompt()
	_place_stage()

## Centres the action prompt over the map, just under the top bar, wrapping it if the map is narrow.
func _place_prompt() -> void:
	if prompt_box == null or top_bar == null:
		return
	var left := _left_edge()
	var right := _right_edge()
	var avail := right - left - 24.0
	mode_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	mode_lbl.custom_minimum_size.x = 0
	prompt_box.reset_size()
	if prompt_box.size.x > avail:
		var btns := cancel_btn.get_combined_minimum_size().x + (confirm_btn.get_combined_minimum_size().x + 8.0 if confirm_btn.visible else 0.0)
		mode_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		mode_lbl.custom_minimum_size.x = maxf(160.0, avail - btns - 40.0)
		prompt_box.reset_size()
	prompt_box.position = Vector2(left + (right - left - prompt_box.size.x) * 0.5, top_bar.size.y + 10.0)

## The backstage banner, centred over the map just above the bottom bar.
func _place_stage() -> void:
	if stage_bar == null or top_bar == null:
		return
	var on: bool = Session.is_dm() and Session.is_backstage()
	stage_bar.visible = on
	if not on:
		return
	stage_lbl.text = "✏ Backstage: %s  ·  the players can't see this" % str(Session.vstate.get("name", ""))
	var vp := ui.get_viewport_rect().size
	var left := _left_edge()
	var right := _right_edge()
	stage_bar.reset_size()
	stage_bar.position = Vector2(left + maxf(0.0, (right - left - stage_bar.size.x) * 0.5), vp.y - bottom_bar.size.y - stage_bar.size.y - 10.0)

## The DM started or stopped working on a scene away from the party: a different map is on screen.
func _on_backstage(e: Dictionary) -> void:
	selected_cid = ""
	selected_ids = []
	mode = ""
	paint_buffer = []
	_place_stage()
	_show_banner(("✏ " if e.get("on", false) else "📍 ") + str(e.get("name", "")))
	cam.position = Vector2(Session.vstate.w, Session.vstate.h) * CELL * 0.5

## Make every label and check box under `node` wrap within its column instead of widening it.
## Only text stacked in a column (or set to expand) wraps: a short label beside buttons in a row keeps its width.
## Drop-downs that don't size to their longest item shorten the chosen one with … (the list shows it whole).
func _wrap_texts(node: Node) -> void:
	for ch in node.get_children():
		if (ch is Label or ch is CheckBox) and (node is VBoxContainer or ch.size_flags_horizontal & Control.SIZE_EXPAND):
			if ch.autowrap_mode == TextServer.AUTOWRAP_OFF:
				ch.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		elif ch is OptionButton and not ch.fit_to_longest_item and ch.text_overrun_behavior == TextServer.OVERRUN_NO_TRIMMING:
			ch.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			ch.custom_minimum_size.x = maxf(ch.custom_minimum_size.x, 80.0)
		_wrap_texts(ch)

# ---------------------------------------------------------------- DM toolbox

func _build_dm() -> void:
	# Combat tab.
	var cv = UIKit.vbox(6)
	var csc = UIKit.scroll(UIKit.margin(cv, 6))
	csc.name = "Combat"
	dm_tabs.add_child(csc)
	var turns := UIKit.section(cv, "Fight", "dm.combat.fight", true)
	var cr1 = UIKit.hbox(4)
	cr1.add_child(UIKit.expand(UIKit.btn("⚔ Start Combat", func(): Session.request({"type": "dm_start_combat"}), "Roll initiative for everyone on the map and start the fight")))
	cr1.add_child(UIKit.expand(UIKit.btn("End Combat", func(): Session.request({"type": "dm_end_combat"}))))
	turns.add_child(cr1)
	var cr2 = UIKit.hbox(4)
	cr2.add_child(UIKit.expand(UIKit.btn("Force next turn", func(): Session.request({"type": "dm_next_turn"}), "End the current turn, whoever's it is")))
	cr2.add_child(UIKit.expand(UIKit.btn("Run AI turn", func(): Session.request({"type": "ai_turn"}), "Let the AI play the current turn")))
	turns.add_child(cr2)
	turns.add_child(UIKit.check("Monsters play automatically", Session.auto_monsters, func(p): Session.request({"type": "dm_auto_monsters", "on": p})))
	turns.add_child(UIKit.check("Free-move tokens (ignore movement)", false, func(p): free_move = p))
	turns.add_child(UIKit.btn("Remove defeated monsters", func(): Session.request({"type": "dm_clear_dead"})))
	var ctab: VBoxContainer = cv
	cv = UIKit.section(ctab, "Rests", "dm.combat.rests", true)
	var rr = UIKit.hbox(4)
	rr.add_child(UIKit.expand(UIKit.btn("Short Rest", func(): Session.request({"type": "dm_short_rest", "window": dm_restcast}), "Everyone takes a short rest (1 hour)")))
	rr.add_child(UIKit.expand(UIKit.btn("Long Rest", func(): Session.request({"type": "dm_long_rest", "window": dm_restcast}), "Everyone takes a long rest (8 hours)")))
	cv.add_child(rr)
	var rc = UIKit.check("Pause before the rest ends (restcasting)", dm_restcast, func(p): dm_restcast = p)
	rc.tooltip_text = "The hours pass, then the rest waits for you to finish it: casters can cast spells first and get the slots back when it ends, and spells cast then last from that moment (Aid, Mage Armor...). PHB p.186: each character may spend up to 59:59 on casting, tasks and fighting (the 🌙 Restcasting window). Untick to rest in one click."
	cv.add_child(rc)
	rest_lbl = UIKit.lbl("", 13, UIKit.MUTED)
	rest_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cv.add_child(rest_lbl)
	var rf = UIKit.hbox(4)
	var rfin = UIKit.btn("✔ Finish rest", func(): Session.request({"type": "dm_finish_rest"}), "End the rest: everyone who rested recovers (slots, hit points, features).")
	var rint = UIKit.btn("✖ Interrupt", func(): Session.request({"type": "dm_interrupt_rest"}), "Call the rest off (an ambush, a long march): nobody recovers anything.")
	rf.add_child(UIKit.expand(rfin))
	rf.add_child(UIKit.expand(rint))
	rest_btns = [rfin, rint]
	cv.add_child(rf)
	cv = UIKit.section(ctab, "Select & ambush", "dm.combat.select", true)
	var selr = UIKit.hbox(4)
	selr.add_child(UIKit.expand(UIKit.btn("Select enemies", func(): _select_team("enemy"), "Select every living enemy on the map (then damage, roll saves or add conditions to all of them)")))
	selr.add_child(UIKit.expand(UIKit.btn("Select party", func(): _select_team("party"), "Select every living party member")))
	cv.add_child(selr)
	hidden_lbl = UIKit.lbl("", 13, UIKit.MUTED)
	cv.add_child(hidden_lbl)
	cv.add_child(UIKit.btn("Reveal all hidden monsters", func(): Session.request({"type": "dm_reveal_all"}), "Spring the ambush: every hidden monster appears (and rolls initiative if a fight is on)"))
	cv = UIKit.section(ctab, "Mouse & keys", "dm.combat.keys", false)
	cv.add_child(UIKit.lbl("Click a token to inspect it: damage, heal, conditions, saves and checks. Ctrl+click selects several. Shift+click moves a token freely. Keys: Delete removes, H hides/reveals, Esc clears. F1 hides these DM tools, F2 the details panel, F3 both.", 13, UIKit.MUTED))
	# Monsters tab.
	var mv = UIKit.vbox(6)
	mv.name = "Monsters"
	dm_tabs.add_child(UIKit.margin(mv, 6))
	dm_tabs.get_child(1).name = "Monsters"
	var search = UIKit.line("", "Search the bestiary…")
	mv.add_child(search)
	var il = ItemList.new()
	mon_list = il
	UIKit.expand(il, true, true)
	il.custom_minimum_size = Vector2(0, 140)
	mv.add_child(il)
	var fill = func():
		il.clear()
		for m in Data.monsters_sorted():
			if monster_filter == "" or monster_filter in str(m.name).to_lower() or monster_filter in str(m.get("type", "")):
				var i = il.add_item("%sCR %s  %s" % ["★ " if Data.custom_monsters.has(m.id) else "", Data.cr_text(m.cr), m.name])
				il.set_item_metadata(i, m.id)
				il.set_item_tooltip(i, "%s %s, AC %d, HP %d" % [str(m.get("size", "")).capitalize(), m.get("type", ""), int(m.ac), int(m.hp)])
	mon_fill = fill
	fill.call()
	search.text_changed.connect(func(t): monster_filter = t.to_lower(); fill.call())
	il.item_selected.connect(func(i):
		place_mid = il.get_item_metadata(i)
		_set_mode("place_monster"))
	mv.add_child(UIKit.check("Place as ally (party side)", place_ally, func(p): place_ally = p))
	var hc = UIKit.check("Place hidden (ambush: players can't see it)", place_hidden, func(p): place_hidden = p)
	hc.tooltip_text = "Hidden monsters stay off the initiative and can't be targeted until you reveal them."
	mv.add_child(hc)
	var mb = UIKit.hbox()
	mb.add_child(UIKit.expand(UIKit.btn("＋ New…", func(): _open_monster_editor({}), "Create a new monster")))
	mb.add_child(UIKit.expand(UIKit.btn("Edit / copy…", func():
		if place_mid != "":
			_open_monster_editor(_editor_template(place_mid)), "Edit the selected custom monster, or copy a bestiary monster to customise it")))
	mv.add_child(mb)
	# Map tab.
	var mpv = UIKit.vbox(6)
	var msc = UIKit.scroll(UIKit.margin(mpv, 6))
	msc.name = "Map"
	dm_tabs.add_child(msc)
	var gen_btn = UIKit.btn("🗺 Generate encounter map…", _open_map_generator, "Build a map from terrain, environment and party settings, with recommended monsters. Select characters first (Ctrl+click) to build for just them.")
	gen_btn.add_theme_color_override("font_color", UIKit.GOLD)
	mpv.add_child(gen_btn)
	var mtab: VBoxContainer = mpv
	mpv = UIKit.section(mtab, "Paint terrain", "dm.map.paint", true, "Drag on the map to paint")
	var grid = GridContainer.new()
	grid.columns = 2
	for p in [[EngineBase.FLOOR, "Floor"], [EngineBase.WALL, "Wall"], [EngineBase.DIFFICULT, "Difficult"], [EngineBase.WATER, "Water"], [EngineBase.PIT, "Pit / chasm"], [-1, "Start points"]]:
		var val: int = p[0]
		grid.add_child(UIKit.expand(UIKit.btn(p[1], func():
			if val < 0:
				_set_mode("spawn")
			else:
				paint_value = val
				_set_mode("paint"))))
	mpv.add_child(grid)
	var bh = UIKit.hbox()
	bh.add_child(UIKit.lbl("Brush", 13, UIKit.MUTED))
	bh.add_child(UIKit.option([[1, "1×1"], [2, "2×2"], [3, "3×3"]], 1, func(v): brush = v))
	mpv.add_child(bh)
	mpv.add_child(UIKit.btn("Clear terrain", func(): Session.request({"type": "dm_clear_map"})))
	mpv = UIKit.section(mtab, "Size, look & background", "dm.map.setup", false)
	mpv.add_child(UIKit.option(MapViewScript.THEME_CHOICES, Session.vstate.get("theme", "stone"), func(id): Session.request({"type": "dm_theme", "theme": id})))
	var rs = UIKit.hbox()
	var ws = UIKit.spin(8, 80, Session.vstate.w)
	var hs = UIKit.spin(8, 60, Session.vstate.h)
	rs.add_child(ws)
	rs.add_child(hs)
	rs.add_child(UIKit.btn("Resize", func(): Session.request({"type": "dm_resize", "w": int(ws.value), "h": int(hs.value)})))
	mpv.add_child(rs)
	mpv.add_child(UIKit.lbl("Background image:", 13, UIKit.MUTED))
	var bgr = UIKit.hbox()
	bgr.add_child(UIKit.expand(UIKit.btn("Upload image…", func(): bg_dialog.popup_centered_ratio(0.7))))
	bgr.add_child(UIKit.expand(UIKit.btn("Remove", func(): Session.request({"type": "dm_background", "key": ""}))))
	mpv.add_child(bgr)
	mpv.add_child(UIKit.check("Fit grid height to the image", bg_fit, func(p): bg_fit = p))
	bg_top_chk = UIKit.check("Image on top: hide the terrain", bool(Session.vstate.get("bg_top", false)), func(p): Session.request({"type": "dm_bg_layer", "on": p}))
	bg_top_chk.tooltip_text = "For an image that already shows walls, water and the like: the picture is drawn instead of the\nterrain, which still blocks, slows and so on exactly as painted. You see it outlined faintly; players don't."
	mpv.add_child(bg_top_chk)
	stream_chk = UIKit.check("Endless map: new ground as the party nears an edge", MapStream.enabled(Session.vstate), func(p): Session.request({"type": "dm_stream", "on": p}))
	stream_chk.tooltip_text = "Only for maps generated with \"Endless\" (forest and other outdoor terrain, caves, town streets)."
	mpv.add_child(stream_chk)
	# Interactable objects: click to place, click an object to remove it.
	mpv = UIKit.section(mtab, "Objects", "dm.map.objects", false, "Chests, barrels, doors...: things to break, lift or open")
	var obj_items: Array = []
	for k in MapObjects.PLACEABLE:
		var kd: Dictionary = MapObjects.KINDS[k]
		var stat := "AC %d, %d HP" % [MapObjects.MAT_AC.get(str(kd.mat), 15), MapObjects.base_hp(k)]
		if kd.get("storage", false):
			stat = "the party stores things in it; unbreakable"
		obj_items.append([k, "%s  (%s%s)" % [kd.name, stat, (", %d lb" % int(kd.lb)) if int(kd.lb) > 0 else ""]])
	var oopt = UIKit.option(obj_items, place_obj, func(id): place_obj = id; _set_mode("place_object"))
	oopt.fit_to_longest_item = false
	mpv.add_child(oopt)
	var orow = UIKit.hbox(4)
	orow.add_child(UIKit.expand(UIKit.btn("Place / remove", func(): _set_mode("place_object"), "Click the map to put the chosen object down; click an object to take it away. Chests get loot for the party's level.")))
	orow.add_child(UIKit.check("Locked", place_obj_locked, func(p): place_obj_locked = p))
	mpv.add_child(orow)
	# Place names (taverns, shops, the town...) on the map, renamable.
	mpv = UIKit.section(mtab, "Place names", "dm.map.labels", false)
	mpv.get_meta("header").add_child(UIKit.check("Show", map_view.show_labels, func(p):
		map_view.show_labels = p
		map_view.queue_redraw()))
	labels_box = UIKit.vbox(4)
	mpv.add_child(labels_box)
	_fill_labels()
	# Light: the ambient light the rules use (darkness hides creatures, dim light hampers Perception).
	mpv = UIKit.section(mtab, "Lighting", "dm.map.light", true)
	light_opt = UIKit.option([["bright", "Bright light"], ["daylight", "Daylight (direct sunlight)"], ["dim", "Dim light (twilight, moonlight)"], ["dark", "Darkness (unlit dungeon, night)"]],
		Lighting.ambient_name(Session.vstate), func(id): Session.request({"type": "dm_light", "light": id}))
	light_opt.fit_to_longest_item = false
	light_opt.tooltip_text = "The light the rules use.\nDarkness: creatures without darkvision can't see anything outside torchlight and other light; attacks against what you can't see have disadvantage, and unseen attackers have advantage.\nDim: lightly obscured (-5 passive Perception for hiding).\nDaylight: like bright, and Sunlight Sensitivity applies.\nTorches, lanterns and light spells light the area around them."
	mpv.add_child(light_opt)
	# Fog of war.
	mpv = UIKit.section(mtab, "Fog of war", "dm.map.fog", true)
	var fs: Dictionary = Fog.settings(Session.vstate)
	fog_mode_opt = UIKit.option([["off", "Off: players see everything"], ["soft", "Soft: terrain visible, creatures hidden"], ["hard", "Hard: unexplored ground hidden"]], fs.mode,
		func(id): Session.request({"type": "dm_fog", "mode": id}))
	fog_mode_opt.fit_to_longest_item = false
	fog_mode_opt.tooltip_text = "Soft: players see the whole map but only the creatures their side can see.\nHard: ground nobody in the party has seen stays black until someone sees it."
	mpv.add_child(fog_mode_opt)
	fog_range_opt = UIKit.option([[0, "Sight: unlimited"], [30, "Sight: 30 ft"], [60, "Sight: 60 ft"], [90, "Sight: 90 ft"], [120, "Sight: 120 ft"]], fs.range,
		func(id): Session.request({"type": "dm_fog", "range": id}))
	fog_range_opt.fit_to_longest_item = false
	fog_range_opt.tooltip_text = "Fog of war only: how far creatures see when the map is lit (mist, gloom); darkvision and other special senses reach further.
For real darkness that the combat rules use, set Lighting to Darkness: then creatures see only as far as their darkvision, plus anything lit."
	mpv.add_child(fog_range_opt)
	fog_shared_chk = UIKit.check("Party shares vision", fs.shared, func(p): Session.request({"type": "dm_fog", "shared": p}))
	fog_shared_chk.tooltip_text = "On: every player sees what any party member sees.\nOff: each player sees only what their own characters see."
	mpv.add_child(fog_shared_chk)
	var pvc = UIKit.check("Preview the players' view", fog_preview, func(p):
		fog_preview = p
		_update_fog()
		_sync_tokens([])
		_refresh_ui())
	pvc.tooltip_text = "Look through the party's eyes. Off, you see everything and the party's blind spots are shaded."
	mpv.add_child(pvc)
	var fb = UIKit.hbox(4)
	fb.add_child(UIKit.expand(UIKit.btn("Reveal brush", func():
		paint_value = FOG_REVEAL
		_set_mode("paint"), "Drag over the map to reveal ground to the players (hard fog)")))
	fb.add_child(UIKit.expand(UIKit.btn("Re-fog brush", func():
		paint_value = FOG_HIDE
		_set_mode("paint"), "Drag over the map to hide explored ground again")))
	mpv.add_child(fb)
	var fa = UIKit.hbox(4)
	fa.add_child(UIKit.expand(UIKit.btn("Reveal map", func(): Session.request({"type": "dm_fog_reveal"}), "Reveal the whole map's terrain to the players")))
	fa.add_child(UIKit.expand(UIKit.btn("Re-fog map", func(): Session.request({"type": "dm_fog_reset"}), "The party forgets everything it has explored (they still see what's in sight now)")))
	mpv.add_child(fa)
	mpv = UIKit.section(mtab, "Save & load maps", "dm.map.save", true)
	var mname = UIKit.line(str(Session.vstate.get("name", "map")), "Map name")
	map_name_edit = mname
	mpv.add_child(mname)
	mpv.add_child(UIKit.btn("Save map + monsters", func():
		var nm: String = mname.text.strip_edges()
		if nm.validate_filename() == "" or nm == "":
			_flash("Give the map a name first.")
			return
		var snap = Session.map_snapshot()
		snap.name = nm
		var existed: bool = nm.validate_filename() in CharacterStore.list_maps()
		CharacterStore.save_map(nm, snap)
		_fill_maps(nm.validate_filename())
		_flash(("Map overwritten: " if existed else "Map saved: ") + nm), "Saves terrain, start points, theme, background and every living monster (hidden ones too)"))
	var lh = UIKit.hbox()
	map_pick = OptionButton.new()
	UIKit.expand(map_pick)
	lh.add_child(map_pick)
	lh.add_child(UIKit.btn("Load", func():
		if map_pick.selected < 0:
			return
		var m = CharacterStore.load_map(str(map_pick.get_item_metadata(map_pick.selected)))
		if m.is_empty():
			_flash("That map could not be read.")
			return
		Session.request({"type": "dm_load_map", "map": m}), "Load the map. Monsters on the current map are replaced; characters move to the start points."))
	mpv.add_child(lh)
	_fill_maps("")
	# Scenes tab: the maps prepared for this game, and moving the party between them.
	var scv = UIKit.vbox(6)
	var scsc = UIKit.scroll(UIKit.margin(scv, 6))
	scsc.name = "Scenes"
	dm_tabs.add_child(scsc)
	_build_scenes(scv)
	# Party tab.
	var pv = UIKit.vbox(6)
	var psc = UIKit.scroll(UIKit.margin(pv, 6))
	psc.name = "Party"
	dm_tabs.add_child(psc)
	party_box = pv
	# Loot tab: the shop, the encumbrance rule, and handing out treasure.
	var lv = UIKit.vbox(6)
	var lsc = UIKit.scroll(UIKit.margin(lv, 6))
	lsc.name = "Loot"
	dm_tabs.add_child(lsc)
	_build_loot(lv)
	_wrap_texts(dm_tabs)
	_refresh_dm()

## The DM's list of place names on the map: edit to rename (Enter or leave the box), 🎲 for a new tavern
## name, ✕ to take the name off the map.
func _fill_labels() -> void:
	if labels_box == null:
		return
	UIKit.clear(labels_box)
	var labels: Array = Session.vstate.get("labels", [])
	labels_box.set_meta("shown", str(labels))
	if labels.is_empty():
		var l = UIKit.lbl("None. Generated towns, taverns and shops get names here.", 12, UIKit.MUTED)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD
		labels_box.add_child(l)
		return
	for i in labels.size():
		var lab: Dictionary = labels[i]
		var row = UIKit.hbox(4)
		var e = UIKit.line(str(lab.text), "Name")
		UIKit.expand(e)
		e.tooltip_text = "Rename: type and press Enter"
		var send := func():
			if e.text.strip_edges() != "" and e.text.strip_edges() != str(lab.text):
				Session.request({"type": "dm_label", "i": i, "text": e.text.strip_edges()})
		e.text_submitted.connect(func(_t): send.call())
		e.focus_exited.connect(send)
		row.add_child(e)
		if str(lab.get("kind", "")) == "tavern":
			row.add_child(UIKit.btn("🎲", func():
				var rng := RandomNumberGenerator.new()
				rng.randomize()
				Session.request({"type": "dm_label", "i": i, "text": TavernGenerator.random_name(rng, str(lab.get("style", "human")))}), "A new random tavern name"))
		row.add_child(UIKit.btn("✕", func(): Session.request({"type": "dm_label", "i": i, "text": ""}), "Take this name off the map"))
		labels_box.add_child(row)

func _open_monster_editor(tpl: Dictionary) -> void:
	var ed = MonsterEditorScript.new(tpl)
	ed.saved.connect(func(id):
		place_mid = id
		if mon_fill.is_valid():
			mon_fill.call()
		_flash("Monster saved: " + str(Data.monster(id).get("name", id))))
	ed.deleted.connect(func(_id):
		place_mid = ""
		if mon_fill.is_valid():
			mon_fill.call())
	ui.add_child(ed)

## The encounter map generator, building for the selected characters (or everyone on the map).
func _open_map_generator() -> void:
	for ch in ui.get_children():
		if ch is MapGeneratorPanel:
			ch.close()
	var pcs: Array = []
	for cid in _selection():
		if _find(cid).get("kind", "") == "pc":
			pcs.append(cid)
	var gen = MapGeneratorPanel.new(pcs)
	gen.applied.connect(func(nm):
		_flash("Generated map loaded: " + nm)
		if map_name_edit:
			map_name_edit.text = nm)
	gen.saved.connect(func(nm):
		_fill_maps(nm)
		_flash("Map saved: " + nm))
	gen.scene_added.connect(func(_nm):
		for t in dm_tabs.get_tab_count():
			if dm_tabs.get_tab_title(t) == "Scenes":
				dm_tabs.current_tab = t
		if not dm_shown:
			_set_panel("dm", true))
	ui.add_child(gen)

func _editor_template(mid: String) -> Dictionary:
	var src: Dictionary = Data.monster(mid).duplicate(true)
	if not Data.custom_monsters.has(mid):
		src.erase("id")
		src.name = str(src.get("name", "")) + " (custom)"
	return src

func _on_bg_file(path: String) -> void:
	var key = CharacterStore.import_background(path)
	if key == "":
		_flash("Could not read that image.")
		return
	Session.request({"type": "dm_background", "key": key, "fit": bg_fit})

## Refill the saved-maps list, selecting `pick` (or the first map).
func _fill_maps(pick: String) -> void:
	if map_pick == null:
		return
	map_pick.clear()
	var maps = CharacterStore.list_maps()
	for i in maps.size():
		map_pick.add_item(maps[i], i)
		map_pick.set_item_metadata(i, maps[i])
		if maps[i] == pick:
			map_pick.select(i)
	if maps.is_empty():
		map_pick.add_item("(no saved maps)", 0)
		map_pick.set_item_metadata(0, "")
		map_pick.disabled = true
	else:
		map_pick.disabled = false
	# The Scenes tab's "add a saved map" list.
	if scene_maps_pick != null:
		scene_maps_pick.clear()
		for i in maps.size():
			scene_maps_pick.add_item(maps[i], i)
			scene_maps_pick.set_item_metadata(i, maps[i])
		if maps.is_empty():
			scene_maps_pick.add_item("(no saved maps)", 0)
			scene_maps_pick.set_item_metadata(0, "")
		scene_maps_pick.disabled = maps.is_empty()

func _select_team(team: String) -> void:
	var ids: Array = []
	for c in Session.vstate.combatants.values():
		if c.team == team and Session.vengine.alive(c) and not (c.kind != "pc" and c.hp <= 0):
			ids.append(c.id)
	selected_cid = ids[0] if not ids.is_empty() else ""
	selected_ids = ids.slice(1)
	_refresh_ui()

func _refresh_dm() -> void:
	if dm_tabs == null or party_box == null:
		return
	var fo = get_viewport().gui_get_focus_owner()
	if fo != null and party_box.is_ancestor_of(fo) and (fo is SpinBox or fo is LineEdit):
		return  # don't rebuild under the DM's fingers
	var ptab: VBoxContainer = party_box
	UIKit.clear(ptab)
	# Advancement: XP or milestones, chosen by the DM.
	var pv := UIKit.section(ptab, "Advancement", "dm.party.adv", true)
	var adv: String = Session.advancement()
	var ao = UIKit.option([["milestone", "Milestones (you grant levels)"], ["xp", "Experience points"]], adv, func(id): Session.request({"type": "dm_advancement", "mode": id}))
	ao.fit_to_longest_item = false
	ao.tooltip_text = "Milestones: you decide when the party levels. XP: award experience and characters level when they reach the PHB thresholds."
	pv.add_child(ao)
	var who := "selected characters" if _selection().any(func(id): return _find(id).get("kind", "") == "pc") else "the whole party"
	if adv == "xp":
		var xr = UIKit.hbox(4)
		var xs = UIKit.spin(-100000, 100000, dm_xp_amount, func(v): dm_xp_amount = int(v), 25)
		xs.update_on_text_changed = true
		xs.suffix = "XP"
		UIKit.expand(xs)
		xr.add_child(xs)
		xr.add_child(UIKit.check("split", dm_xp_split, func(p): dm_xp_split = p))
		pv.add_child(xr)
		pv.add_child(UIKit.btn("Award XP to %s" % who, func(): Session.request(_pc_req({"type": "dm_xp", "amount": dm_xp_amount, "split": dm_xp_split})),
			"Give this much XP (split: divided evenly) to the selected characters, or to every party member if none are selected. Negative numbers take XP away."))
		var kill_xp: int = Session.encounter_xp() if Session.is_server() else 0
		var kb = UIKit.btn("Award defeated foes' XP (%d)" % kill_xp, func(): Session.request({"type": "dm_award_encounter"}),
			"Adds up the XP of every defeated enemy not yet counted and splits it among the party members still standing.")
		kb.disabled = kill_xp <= 0
		pv.add_child(kb)
	pv.add_child(UIKit.btn("⬆ Grant a level to %s" % who, func(): Session.request(_pc_req({"type": "dm_grant_level"})),
		"Lets each character take one more level. Players then level up from their character sheet (outside combat)."))
	# Downtime (PHB p.187): days between adventures the characters spend crafting.
	pv = UIKit.section(ptab, "Downtime & crafting", "dm.party.downtime", false)
	var dr = UIKit.hbox(4)
	var ds = UIKit.spin(-365, 365, dm_downtime_days, func(v): dm_downtime_days = int(v))
	ds.update_on_text_changed = true
	ds.suffix = "days"
	UIKit.expand(ds)
	dr.add_child(ds)
	dr.add_child(UIKit.btn("⏳ Grant downtime", func(): Session.request(_pc_req({"type": "dm_downtime", "days": dm_downtime_days})),
		"Give %s this many days of downtime to spend crafting (5 gp of an item's price per day, PHB p.187). Negative numbers take days back." % who))
	pv.add_child(dr)
	var fc := UIKit.check("Fabricate: raw materials on hand (free)", bool(Session.state.get("fabricate_free", false)), func(on): Session.request({"type": "dm_fabricate_free", "on": on}))
	fc.tooltip_text = "The Fabricate spell (PHB p.239) turns raw materials into finished items. Off: a caster pays half the item's price for the materials, like crafting. On: the party has the materials to hand (a forest, an ore seam), so it costs nothing."
	pv.add_child(fc)
	# Party roster with levels and sheets.
	pv = UIKit.section(ptab, "Party", "dm.party.roster", true)
	for c in Session.state.combatants.values():
		if c.kind != "pc" or not Session.sheets.has(c.id):
			continue
		var sh: Dictionary = Session.sheets[c.id]
		var row = UIKit.hbox(4)
		var info := "%s  L%d" % [c.name, Rules.total_level(sh)]
		if adv == "xp":
			info += "  ·  %s XP" % CharacterSheet._thousands(int(sh.get("xp", 0)))
		var pend: int = Session.pending_levels(c.id)
		if pend > 0:
			info += "  ·  ⬆%d" % pend
		var il = UIKit.lbl(info, 13, UIKit.GOOD if pend > 0 else UIKit.INK)
		il.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		UIKit.expand(il)
		row.add_child(il)
		var cid: String = c.id
		row.add_child(UIKit.btn("Sheet", func(): _open_sheet(cid), "Open %s's character sheet" % c.name))
		pv.add_child(row)
	pv = UIKit.section(ptab, "Connected players", "dm.party.players", true)
	for pid in Session.players:
		pv.add_child(UIKit.lbl("• %s%s" % [Session.players[pid].name, "" if int(pid) == 1 else "  (peer %s)" % str(pid)], 14))
	pv = UIKit.section(ptab, "Add a character you control", "dm.party.add", false)
	var chars = CharacterStore.list_characters() + CharacterStore.premades()
	var items: Array = []
	for i in chars.size():
		items.append([i, str(chars[i].name)])
	var sel = [0]
	if not items.is_empty():
		pv.add_child(UIKit.option(items, 0, func(id): sel[0] = id))
		pv.add_child(UIKit.btn("Add to map", func(): Session.request({"type": "dm_place_character", "ch": chars[sel[0]]})))
	_wrap_texts(ptab)

## A DM request aimed at the selected PCs (none selected: the server uses the whole party).
func _pc_req(req: Dictionary) -> Dictionary:
	var ids: Array = _selection().filter(func(id): return _find(id).get("kind", "") == "pc")
	if not ids.is_empty():
		req.cids = ids
	return req

# ================================================================ character sheets & levelling

## Can this peer read that creature's sheet? Party members read each other's; the DM reads everyone's.
func _can_view_sheet(c: Dictionary) -> bool:
	return not c.is_empty() and c.kind == "pc" and Session.sheets.has(c.id) and (Session.is_dm() or c.team == "party" or _can_control(c))

## This machine's saved copy of the character (with its history), if there is one.
func _local_copy(cid: String) -> Dictionary:
	var sh: Dictionary = Session.sheets.get(cid, {})
	if str(sh.get("id", "")) == "":
		return {}
	return CharacterStore.get_character(str(sh.id))

func _sheet_opts(cid: String) -> Dictionary:
	var c: Dictionary = Session.vengine.C(cid)
	var mine := _can_control(c)
	var local := _local_copy(cid) if mine else {}
	var note := "Drawing a weapon is your free object interaction; a shield takes an action. Armor and attunement wait until after the fight." if Session.vstate.in_combat else ""
	return {"live": c, "editable": mine, "advancement": Session.advancement(), "history": local.get("history", []),
		"pending": Session.pending_levels(cid), "history_remote": mine and int(c.get("owner", 1)) != Session.my_peer(),
		"inv_holder": func(): return Session.vengine.C(cid), "inv_opts": _inv_opts(cid, mine, note)}

func _open_sheet(cid: String) -> CharacterSheet:
	var c: Dictionary = Session.vengine.C(cid)
	if not _can_view_sheet(c):
		_flash("You can only read the sheets of party members.")
		return null
	if is_instance_valid(sheet_win):
		sheet_win.close()
	sheet_cid = cid
	sheet_win = CharacterSheet.new(Session.sheets[cid], _sheet_opts(cid))
	sheet_win.level_up_requested.connect(func(): _open_level_up(cid))
	sheet_win.plan_changed.connect(func(plan): _send_plan(cid, plan))
	sheet_win.restore_requested.connect(func(i): _confirm_restore(cid, i))
	if sheet_win.inv_panel != null:
		_wire_inventory(sheet_win.inv_panel, func(): return sheet_cid)
		_sheet_inv_key = _gear_key(cid)
	ui.add_child(sheet_win)
	return sheet_win

## Portrait picker for a PC this peer controls: upload an image or pick a template icon, and set the
## token colour. Changes go to the DM, who shares the new portrait with every player.
func _open_portrait_picker(cid: String) -> DialogPanel:
	var c: Dictionary = Session.vengine.C(cid)
	if not _can_control(c) or c.kind != "pc" or not Session.sheets.has(cid):
		return null
	if is_instance_valid(portrait_win):
		portrait_win.close()
	portrait_win = DialogPanel.new("Portrait — %s" % c.name, Vector2(440, 560))
	var fd = FileDialog.new()
	fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.use_native_dialog = true
	fd.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp, *.bmp, *.svg ; Images"])
	fd.file_selected.connect(func(path):
		var key = CharacterStore.import_portrait(path)
		if key == "":
			_flash("Could not read that image.")
			return
		Session.set_portrait(cid, key, "", str(Session.vengine.C(cid).get("color", "")))
		_fill_portrait_picker(cid, key))
	portrait_win.add_child(fd)
	ui.add_child(portrait_win)
	_fill_portrait_picker(cid)
	return portrait_win

## (Re)build the picker body. `shown_key` previews a portrait just chosen, before the DM's echo arrives.
func _fill_portrait_picker(cid: String, shown_key := "", shown_color := "") -> void:
	if not is_instance_valid(portrait_win):
		return
	var c: Dictionary = Session.vengine.C(cid)
	var sheet: Dictionary = Session.sheets.get(cid, {})
	if c.is_empty():
		portrait_win.close()
		return
	var key: String = shown_key if shown_key != "" else str(c.get("portrait", ""))
	var col := Color(shown_color if shown_color != "" else str(c.get("color", "#7a5cff")))
	var cur_tpl: String = str(sheet.get("portrait_template", "")) if key == str(sheet.get("portrait", "")) else ""
	if key.begins_with(PortraitTemplates.KEY_PREFIX):
		cur_tpl = key.trim_prefix(PortraitTemplates.KEY_PREFIX).rsplit("_", true, 1)[0]
	var body := portrait_win.body
	UIKit.clear(body)
	var row = UIKit.hbox(14)
	body.add_child(row)
	var frame = UIKit.panel(null, Color("#0d0b12"), col)
	frame.custom_minimum_size = Vector2(150, 150)
	var tex = CharacterStore.portrait_texture(key)
	if tex:
		var tr = TextureRect.new()
		tr.texture = tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		frame.add_child(tr)
	else:
		var l = UIKit.lbl(UIKit.initials(str(c.name)), 44, col)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		frame.add_child(l)
	frame.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(frame)
	var side = UIKit.vbox(6)
	UIKit.expand(side)
	row.add_child(side)
	side.add_child(DialogPanel.wrap_lbl("Your new portrait shows on your token for everyone at the table and is saved to your character.", 13))
	var fd: FileDialog = null
	for ch in portrait_win.get_children():
		if ch is FileDialog:
			fd = ch
	side.add_child(UIKit.btn("📁 Upload your own image…", func(): fd.popup_centered_ratio(0.6), "PNG, JPG, WEBP, BMP or SVG. It's cropped to a square."))
	side.add_child(UIKit.lbl("Token colour", 13, UIKit.MUTED))
	var cp = ColorPickerButton.new()
	cp.color = col
	cp.custom_minimum_size = Vector2(0, 30)
	cp.tooltip_text = "Token colour. Icons are redrawn in this colour."
	cp.popup_closed.connect(func():
		var hex: String = "#" + cp.color.to_html(false)
		if cur_tpl != "":
			var k := PortraitTemplates.make_portrait(cur_tpl, cp.color)
			Session.set_portrait(cid, k, cur_tpl, hex)
			_fill_portrait_picker(cid, k, hex)
		else:
			Session.set_portrait(cid, key, "", hex)
			_fill_portrait_picker(cid, key, hex))
	side.add_child(cp)
	body.add_child(UIKit.lbl("…or pick an icon:", 13, UIKit.MUTED))
	body.add_child(PortraitTemplates.gallery(col, cur_tpl, PortraitTemplates.suggested(sheet), func(icon):
		var k := PortraitTemplates.make_portrait(icon, col)
		if k == "":
			_flash("Couldn't draw that icon.")
			return
		Session.set_portrait(cid, k, icon, "#" + col.to_html(false))
		_fill_portrait_picker(cid, k, "#" + col.to_html(false))))

## Opens the guided level-up for a PC this peer controls. `force` (tests) opens it without a pending level.
func _open_level_up(cid: String, force := false) -> LevelUpWizard:
	var c: Dictionary = Session.vengine.C(cid)
	if not _can_control(c) or not Session.sheets.has(cid):
		return null
	if not force:
		if Session.pending_levels(cid) <= 0 and not Session.is_dm():
			_flash("No level to take yet: %s" % ("earn more XP." if Session.advancement() == "xp" else "the DM grants levels."))
			return null
		if Session.vstate.in_combat and not Session.is_dm():
			_flash("Level up after the fight. (Levels change outside combat.)")
			return null
	if is_instance_valid(level_win):
		level_win.close()
	var base: Dictionary = Session.sheets[cid].duplicate(true)
	level_win = LevelUpWizard.new(base)
	level_win.finished.connect(func(new_sheet, label): Session.request({"type": "set_sheet", "cid": cid, "sheet": Progression.strip_history(new_sheet), "label": label}))
	ui.add_child(level_win)
	return level_win

func _send_plan(cid: String, plan: Array) -> void:
	if not Session.sheets.has(cid):
		return
	var sh: Dictionary = Session.sheets[cid].duplicate(true)
	sh.level_plan = plan
	Session.request({"type": "set_sheet", "cid": cid, "sheet": sh, "label": ""})

func _confirm_restore(cid: String, index: int) -> void:
	var local := _local_copy(cid)
	var hist: Array = local.get("history", [])
	if index < 0 or index >= hist.size():
		_flash("That backup isn't on this computer.")
		return
	var entry: Dictionary = hist[index]
	var dlg = ConfirmationDialog.new()
	dlg.title = "Restore an earlier sheet?"
	dlg.dialog_text = "Restore \"%s\" (level %d: %s)?\nThe current sheet is backed up first, so you can undo this." % [entry.get("label", "backup"), int(entry.get("level", 0)), entry.get("summary", "")]
	dlg.dialog_autowrap = true
	dlg.min_size = Vector2i(460, 0)
	dlg.confirmed.connect(func():
		var back: Dictionary = Progression.restore(local, index)
		# Restoring saves the current version as a backup; the store handler makes that backup.
		back.history = hist
		Session.request({"type": "set_sheet", "cid": cid, "sheet": Progression.strip_history(back), "label": "Before restoring \"%s\"" % entry.get("label", "backup")}))
	dlg.canceled.connect(dlg.queue_free)
	dlg.confirmed.connect(dlg.queue_free)
	ui.add_child(dlg)
	dlg.popup_centered()

func _on_sheets_changed() -> void:
	if is_instance_valid(sheet_win) and Session.sheets.has(sheet_cid):
		sheet_win.rebuild(Session.sheets[sheet_cid], _sheet_opts(sheet_cid))
	# Tell a player when one of their characters can level up.
	for cid in Session.sheets:
		var c: Dictionary = Session.vengine.C(cid)
		if c.is_empty() or not _can_control(c) or (Session.is_dm() and int(c.owner) != 1):
			continue
		var allowed: int = Progression.allowed_level(Session.sheets[cid], Session.advancement())
		if Session.pending_levels(cid) > 0 and int(_announced_levels.get(cid, 0)) < allowed:
			_announced_levels[cid] = allowed
			_show_banner("Level up available: " + str(c.name))
			Sfx.play("levelup", 0.0)
	_refresh_gear_windows()
	_refresh_ui()
	_refresh_dm()

# ================================================================ state sync & events

func _on_state(events: Array) -> void:
	# Endless map: new ground to the west / north moved everything; the view and anything still on its
	# way to the screen move with it, so nothing seems to jump.
	for e in events:
		if e.get("t", "") == "map_shift":
			_apply_map_shift(e.d)
	var arrived := events.any(func(e): return e.get("t", "") == "scene")
	for e in events:
		if e.get("t", "") == "backstage":
			_on_backstage(e)
	_place_stage()
	map_view.set_state(Session.vstate)
	_refresh_gear_windows()
	_update_fog()
	_sync_tokens(events)
	event_queue.append_array(events)
	if not playing:
		_play_events()
	_refresh_ui()
	if arrived:
		# A new scene: say where the party is and look at its characters.
		_show_banner("📍 " + str(Session.vstate.get("name", "")))
		var me := control_cid
		if me == "":
			for c in Session.vstate.combatants.values():
				if c.kind == "pc":
					me = c.id
					break
		if me != "":
			_center_on(me)

func _apply_map_shift(d: Vector2i) -> void:
	var px := Vector2(d) * CELL
	cam.position += px
	for id in tokens:
		tokens[id].position += px
	for n in fx_root.get_children():
		if n is Node2D or n is Control:
			n.position += px
	MapStream.shift_in_place(event_queue, d)
	map_view.hover += d
	paint_buffer = []

func _sync_tokens(events: Array) -> void:
	var moving = {}
	for e in events:
		if e.get("t", "") in ["move", "teleport"]:
			moving[e.cid] = true
	var seen = {}
	var shown: Array = Session.vstate.combatants.values()
	# The DM also sees hidden monsters, as faint ghosts.
	if Session.is_dm():
		shown += Session.vstate.get("reserve", {}).values()
	for c in shown:
		seen[c.id] = true
		var tk = tokens.get(c.id)
		if tk == null:
			tk = TokenScript.new()
			tk.cid = c.id
			tokens_root.add_child(tk)
			tokens[c.id] = tk
			tk.position = _token_pos(c)
		tk.setup(c)
		if _is_hidden(c.id):
			tk.modulate.a = 0.35
			tk.visible = not fog_preview
		else:
			tk.visible = _seen(c)
		if not moving.has(c.id) and not playing:
			tk.position = _token_pos(c)
	for id in tokens.keys():
		if not seen.has(id):
			tokens[id].queue_free()
			tokens.erase(id)

## Fog of war for this screen. Players see what their side (or, with vision not shared, their own
## characters) can see; the DM sees everything, with the party's blind spots shaded, unless previewing.
func _update_fog() -> void:
	var eng: CombatEngine = Session.vengine
	# Light and darkness, shaded on the map (see Lighting).
	# Players see it through their characters' eyes (darkvision lifts the shade); the DM sees the true light,
	# or the party's view when previewing the fog.
	if Lighting.all_bright(eng):
		map_view.light = PackedByteArray()
	elif Session.is_dm() and not fog_preview:
		map_view.light = Lighting.grid(eng)
	else:
		map_view.light = Lighting.view_grid(eng, Fog.sources(eng, 0 if Session.is_dm() else Session.my_peer()))
	if Session.is_dm():
		var party: Dictionary = Fog.view_for(eng, 0)
		fog_view = party if fog_preview else {}
		map_view.fog = party
		map_view.fog_dm = not fog_preview
		map_view.terrain_hint = not fog_preview
	else:
		fog_view = Fog.view_for(eng, Session.my_peer())
		map_view.fog = fog_view
		map_view.fog_dm = false
		map_view.terrain_hint = false
	map_view.queue_redraw()
	# Players lose sight of (and their selection of) a creature that slips into the fog.
	if not fog_view.is_empty() and selected_cid != "" and not _seen(_find(selected_cid)):
		selected_cid = ""

## Whether this screen may show creature c (always true with no fog).
func _seen(c: Dictionary) -> bool:
	return c.is_empty() or Fog.sees(fog_view, Session.vengine, c)

func _play_events() -> void:
	playing = true
	while not event_queue.is_empty():
		var e: Dictionary = event_queue.pop_front()
		match e.get("t", ""):
			"log":
				log_rt.append_text("\n" + str(e.text))
			"move":
				var tk = tokens.get(e.cid)
				if tk:
					var tw = create_tween()
					var step_n = 0
					for p in e.path:
						if step_n % 2 == 0:
							tw.tween_callback(Sfx.play.bind("step", 0.15))
						step_n += 1
						tw.tween_property(tk, "position", Vector2(p) * CELL, 0.08)
					await tw.finished
			"teleport":
				var tk2 = tokens.get(e.cid)
				if tk2:
					Sfx.play("teleport")
					var tw2 = create_tween()
					tw2.tween_property(tk2, "modulate:a", 0.0, 0.12)
					tw2.tween_callback(func(): tk2.position = Vector2(e.to) * CELL)
					tw2.tween_property(tk2, "modulate:a", 1.0, 0.12)
					await tw2.finished
			"objfloat":
				_spawn_float({"pos": e.pos, "text": e.text, "color": "#ffb347"})
				await get_tree().create_timer(0.1).timeout
			"float":
				_spawn_float(e)
				Sfx.play(_float_sfx(e))
				_check_hurt(str(e.get("cid", "")), str(e.get("text", "")))
				await get_tree().create_timer(0.12).timeout
			"fx":
				var snd = str(e.get("sfx", _fx_sfx(e)))
				Sfx.play(snd)
				# Projectiles hold the next event (usually the damage number) until they land.
				var wait = _spawn_fx(e, snd)
				await get_tree().create_timer(maxf(0.14, wait)).timeout
			"dice":
				if _show_dice(e):
					Sfx.play("dice")
					# Attacks, saves and checks: hold the result (the log line, HIT/Miss) until the dice land.
					if str(e.get("kind", "d20")) == "d20":
						await get_tree().create_timer(DiceTray.ROLL_TIME * 0.85).timeout
			"sfx":
				Sfx.play(str(e.get("name", "")))
				var ctk = tokens.get(str(e.get("cid", "")))
				if ctk and e.get("name", "") == "cast":
					Vfx.cast_circle(fx_root, ctk.center(), Color("#c8a0ff"))
	playing = false
	for c in Session.vstate.combatants.values() + (Session.vstate.get("reserve", {}).values() if Session.is_dm() else []):
		var tk3 = tokens.get(c.id)
		if tk3:
			tk3.position = _token_pos(c)

## Sound for an fx event the server didn't name one for, guessed from its kind and colour.
func _fx_sfx(e: Dictionary) -> String:
	var col = str(e.get("color", "")).to_lower()
	var by_color = {"#ff7a2a": "fire", "#ff6a2a": "fire", "#9fe6ff": "cold", "#fff07a": "lightning", "#9aff5a": "acid",
		"#6ad04a": "poison", "#8a4ac0": "necrotic", "#fff2a8": "radiant", "#7aa8ff": "thunder", "#ff7ae0": "psychic",
		"#c8a0ff": "force", "#7fdc7f": "heal", "#b38cff": "teleport", "#ff4040": "rage"}
	match e.get("kind", ""):
		"slash":
			return "sword" if col == "#ffffff" else by_color.get(col, "sword")
		"bolt":
			return "bow" if col == "#ffffff" else by_color.get(col, "force")
		_:
			return by_color.get(col, "buff")

## One of this player's own characters just took a hit that left it at a quarter of its HP or less:
## a heartbeat and a warning in the log, once until it is healed back above that line.
func _check_hurt(cid: String, text: String) -> void:
	var c: Dictionary = Session.vengine.C(cid)
	if c.is_empty() or not text.begins_with("-") or int(c.owner) != Session.my_peer() or c.kind != "pc":
		return
	var hp := int(c.hp)
	if hp <= 0 or _hurt_warned.has(cid) or float(hp) > float(c.max_hp) * 0.25:
		return
	_hurt_warned[cid] = true
	get_tree().create_timer(0.3).timeout.connect(func(): Sfx.play("danger", 0.0))
	_flash("%s is badly hurt (%d HP left)." % [c.name, hp])

## Clears the "badly hurt" warning for characters healed back above a quarter of their HP.
func _reset_hurt() -> void:
	for cid in _hurt_warned.keys():
		var c: Dictionary = Session.vengine.C(cid)
		if c.is_empty() or float(c.hp) > float(c.max_hp) * 0.25:
			_hurt_warned.erase(cid)

## Sound for a floating combat number or label.
func _float_sfx(e: Dictionary) -> String:
	var text = str(e.get("text", ""))
	var col = str(e.get("color", "")).to_lower()
	if text == "Miss": return "miss"
	if text == "Nat 20!": return "nat20"
	if text in ["Down!", "Slain", "Dead"]: return "down" if text == "Down!" else "death"
	if text.begins_with("-"): return "crit" if col == "#ffd166" else "hit"
	if text.begins_with("+"): return "heal"
	if text in ["Relentless!", "Legendary Resistance"]: return "buff"
	if text == "0": return ""
	return "condition"

## Puts a "dice" event in the dice tray if this player's setting wants it. Returns whether it did.
## "My rolls" means rolls by or against a creature this screen owns (the DM owns the monsters).
## A roll by a creature this screen can't see stays hidden unless it is against one of its own.
func _show_dice(e: Dictionary) -> bool:
	if DiceTray.mode() == "off":
		return false
	var roller: Dictionary = _find(str(e.get("cid", "")))
	var target: Dictionary = _find(str(e.get("tid", "")))
	var me := Session.my_peer()
	var mine_target: bool = not target.is_empty() and int(target.get("owner", 0)) == me
	var mine: bool = mine_target or (not roller.is_empty() and int(roller.get("owner", 0)) == me)
	if not DiceTray.wants(mine):
		return false
	var tk = tokens.get(str(e.get("cid", "")))
	if roller.is_empty() or ((tk == null or not tk.visible) and not mine_target):
		return false
	var col := Color("#8fd0ff") if roller.get("team", "") == "party" else Color("#ff9c8f")
	dice_tray.add_roll(e, str(roller.get("name", "?")), col)
	return true

## Speaker toggle plus volume slider, kept in sync with the Sfx settings, and the dice tray setting.
func _build_volume() -> Control:
	var h = UIKit.hbox(4)
	var dice_btn: Button = UIKit.btn("🎲 " + DiceTray.MODE_NAMES[DiceTray.mode()], Callable(),
		"Dice animations: off, only rolls by or against your creatures, or every roll. This setting is yours alone.")
	dice_btn.pressed.connect(func():
		DiceTray.set_mode(DiceTray.next_mode())
		dice_btn.text = "🎲 " + DiceTray.MODE_NAMES[DiceTray.mode()]
		if DiceTray.mode() == "off":
			dice_tray.clear()
		Sfx.play("dice"))
	dice_btn.custom_minimum_size = Vector2(84, 0)
	h.add_child(dice_btn)
	var mute_btn = UIKit.btn("", func(): Sfx.toggle_muted(), "Sound effects on/off")
	mute_btn.custom_minimum_size = Vector2(40, 0)
	h.add_child(mute_btn)
	var sl = HSlider.new()
	sl.min_value = 0.0
	sl.max_value = 1.0
	sl.step = 0.05
	sl.value = Sfx.volume
	sl.custom_minimum_size = Vector2(90, 0)
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sl.tooltip_text = "Sound effects volume"
	sl.value_changed.connect(func(v):
		Sfx.set_volume(v)
		if v > 0.0 and Sfx.muted:
			Sfx.set_muted(false))
	sl.drag_ended.connect(func(_c): Sfx.play("click", 0.0))
	h.add_child(sl)
	var sync = func():
		mute_btn.text = "🔇" if Sfx.muted or Sfx.volume <= 0.0 else "🔊"
		sl.set_value_no_signal(Sfx.volume)
	sync.call()
	Sfx.settings_changed.connect(sync)
	h.tree_exiting.connect(func(): Sfx.settings_changed.disconnect(sync))
	return h

func _spawn_float(e: Dictionary) -> void:
	var tk = tokens.get(e.get("cid", ""))
	if e.has("pos"):
		# A number over an object (MapObjects damage): a stand-in "token" at that cell.
		if not Fog.cell_visible(fog_view, Session.vengine, e.pos):
			return
		tk = {"position": Vector2(e.pos) * CELL, "visible": true}
	if tk == null or not tk.visible:
		return
	var text := str(e.text)
	var crit: bool = text.begins_with("-") and str(e.get("color", "")).to_lower() == "#ffd166"
	var l = Label.new()
	l.text = text + ("!" if crit else "")
	l.add_theme_font_size_override("font_size", 34 if crit else 26)
	l.add_theme_color_override("font_color", Color(e.get("color", "#ffffff")))
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 7 if crit else 6)
	# A little sideways scatter so several numbers on one creature don't print over each other.
	l.position = tk.position + Vector2(CELL * 0.5 - 20 + randf_range(-12.0, 12.0), -10)
	l.z_index = 50
	fx_root.add_child(l)
	l.pivot_offset = l.get_combined_minimum_size() * 0.5
	var tw = create_tween()
	tw.set_parallel(true)
	if crit or text.begins_with("-") or text.begins_with("+"):
		# Numbers pop in, then drift up and fade.
		l.scale = Vector2.ONE * (1.6 if crit else 1.25)
		tw.tween_property(l, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "position:y", l.position.y - 50, 1.2 if crit else 1.1)
	tw.tween_property(l, "modulate:a", 0.0, 1.1).set_delay(0.6 if crit else 0.4)
	tw.chain().tween_callback(l.queue_free)
	_float_vfx(e, tk)

## Hit sparks, heal motes and death puffs that go with a floating number or label.
func _float_vfx(e: Dictionary, tk) -> void:
	var text = str(e.get("text", ""))
	var col = str(e.get("color", "")).to_lower()
	# Object damage passes a stand-in Dictionary {position, visible} rather than a token.
	var is_token: bool = not (tk is Dictionary)
	var pos: Vector2 = tk.center() if is_token else tk.position + Vector2(CELL, CELL) * 0.5
	if text.begins_with("-"):
		var crit = col == "#ffd166"
		var spark = Color("#ffd166") if crit else _last_hit_col
		Vfx.hit(fx_root, pos, spark, crit)
		if is_token:
			tk.hit_react(Color(1, 0.3, 0.25), 2.0 if crit else 1.0)
		if crit:
			_shake_camera(8.0)
	elif text.begins_with("+"):
		Vfx.burst(fx_root, pos, Color(col), "heal")
	elif text in ["Down!", "Slain", "Dead"]:
		Vfx.death(fx_root, pos)
	elif text == "Nat 20!":
		Vfx.burst(fx_root, pos, Color("#ffd166"), "radiant")

func _shake_camera(strength: float) -> void:
	var tw = create_tween()
	for i in 6:
		var amt = strength * (1.0 - i / 6.0)
		tw.tween_property(cam, "offset", Vector2(randf_range(-amt, amt), randf_range(-amt, amt)), 0.03)
	tw.tween_property(cam, "offset", Vector2.ZERO, 0.04)

## Pixel centre of whichever token has its top-left on this cell, or of the cell itself.
func _center_at(p) -> Vector2:
	var tk = _token_at(p)
	if tk != null:
		return tk.center()
	return Vector2(Vector2i(Vector2(p))) * CELL + Vector2(CELL, CELL) * 0.5

## The token in cell `p`: whoever stands there, or failing that someone in a Rope Trick above it.
func _token_at(p):
	var cell = Vector2i(Vector2(p))
	var roped = null
	for c in Session.vstate.combatants.values():
		if Vector2i(Vector2(c.pos)) == cell and tokens.has(c.id):
			if not Session.vengine.in_rope(c):
				return tokens[c.id]
			if roped == null:
				roped = tokens[c.id]
	return roped

## Where a creature's token sits. Creatures up in a Rope Trick space are drawn half-size,
## stacked two abreast from the rope's cell upwards.
func _token_pos(c: Dictionary) -> Vector2:
	var base = Vector2(c.pos) * CELL
	var eng: CombatEngine = Session.vengine
	if eng == null or not eng.in_rope(c):
		return base
	var i: int = 0
	for o in eng.rope_occupants(eng.rope_space(c)):
		if o.id == c.id:
			break
		i += 1
	return base + Vector2((i % 2) * CELL * 0.5, -(i / 2) * CELL * 0.5)

## Whoever the pointer is on: a creature up in a Rope Trick space if it is over that creature's
## (half-size) token, otherwise whoever stands in `cell`.
func _creature_at_pointer(cell: Vector2i) -> Dictionary:
	var eng: CombatEngine = Session.vengine
	var mp = get_global_mouse_position()
	for c in Session.vstate.combatants.values():
		if eng.in_rope(c) and not c.get("dead", false) and tokens.has(c.id):
			var tk = tokens[c.id]
			if Rect2(tk.position, Vector2.ONE * tk.cells() * CELL * tk.scale.x).has_point(mp) and _seen(c):
				return c
	var o: Dictionary = eng.creature_at(cell)
	return o if _seen(o) else {}

## Draws an fx event. style is the event's sound name ("sword", "bow", "fire"...), which picks the look.
## Returns how long to wait before the next event (a projectile's flight time).
func _spawn_fx(e: Dictionary, style: String) -> float:
	# Nothing to watch when it all happens out of sight.
	var eng: CombatEngine = Session.vengine
	if not fog_view.is_empty() and not Fog.cell_visible(fog_view, eng, Vector2i(Vector2(e.from))) and not Fog.cell_visible(fog_view, eng, Vector2i(Vector2(e.to))):
		return 0.0
	var col = Vfx.color_for(style, Color(e.get("color", "#ffffff")))
	var from = _center_at(e.from)
	var to = _center_at(e.to)
	_last_hit_col = col if style in Vfx.MAGIC else Color("#ffcf8a")
	match e.get("kind", ""):
		"slash":
			_lunge(_token_at(e.from), to - from)
			Vfx.melee(fx_root, from, to, style if style in Vfx.MELEE_STYLES or style in Vfx.MAGIC else "sword", col)
			return 0.12
		"bolt":
			return Vfx.projectile(fx_root, from, to, style, col)
		"area":
			var cells: Array = e.get("cells", [])
			if cells.is_empty():
				cells = [e.to]
			Vfx.area(fx_root, to, cells, col, style)
			if cells.size() >= 9:
				_shake_camera(5.0)
		"burst":
			Vfx.burst(fx_root, to, col, style)
	return 0.0

## The attacker steps into its swing and back.
func _lunge(tk, dir: Vector2) -> void:
	if tk == null or dir == Vector2.ZERO:
		return
	var base: Vector2 = tk.position
	var tw = create_tween()
	tw.tween_property(tk, "position", base + dir.normalized() * 14.0, 0.07).set_ease(Tween.EASE_OUT)
	tw.tween_property(tk, "position", base, 0.12).set_ease(Tween.EASE_IN)

# ================================================================ UI refresh

func _can_control(c: Dictionary) -> bool:
	return not c.is_empty() and (Session.is_dm() or int(c.owner) == Session.my_peer())

func _refresh_ui() -> void:
	var eng: CombatEngine = Session.vengine
	var st: Dictionary = Session.vstate
	# Who do I control right now?
	var cur = eng.current()
	if st.in_combat and _can_control(cur):
		control_cid = cur.id
	elif not _can_control(eng.C(control_cid)):
		control_cid = ""
		for c in st.combatants.values():
			if int(c.owner) == Session.my_peer() and not c.dead and (Session.role != "dm" or c.kind == "pc"):
				control_cid = c.id
				break
	if st.in_combat and not cur.is_empty() and cur.id != last_turn_id:
		last_turn_id = cur.id
		if _can_control(cur) and not Session.is_dm() or (Session.is_dm() and cur.kind == "pc" and int(cur.owner) == 1):
			_show_banner("Your turn: " + cur.name)
			Sfx.play("turn", 0.0)
		_cancel_mode()
	# Drop selections of creatures that have gone.
	if selected_cid != "" and _find(selected_cid).is_empty():
		selected_cid = ""
	selected_ids = selected_ids.filter(func(id): return not _find(id).is_empty() and id != selected_cid)
	if selected_cid == "" and not selected_ids.is_empty():
		selected_cid = selected_ids.pop_front()
	if rest_lbl != null:
		var rs = Session.state.get("resting", {})
		var on: bool = rs is Dictionary and not rs.is_empty()
		var used_txt: PackedStringArray = []
		if on:
			for cid in rs.get("who", []):
				var rc: Dictionary = Session.vengine.C(str(cid))
				if not rc.is_empty() and rc.kind == "pc":
					used_txt.append("%s %s" % [rc.name, CombatEngine.fmt_mmss(Session.vengine.rest_spent(rc.id))])
		rest_lbl.text = ("🌙 %s rest under way. Activity used (59:59 each): %s. Finish it when the casters are done." % ["Long" if str(rs.get("kind", "")) == "long" else "Short", ", ".join(used_txt) if not used_txt.is_empty() else "none"]) if on else "No rest under way."
		for b in rest_btns:
			if is_instance_valid(b):
				b.disabled = not on
	if hidden_lbl != null:
		var nh: int = st.get("reserve", {}).size()
		hidden_lbl.text = "%d hidden monster%s waiting" % [nh, "" if nh == 1 else "s"] if nh > 0 else "No hidden monsters"
	if labels_box != null and str(st.get("labels", [])) != str(labels_box.get_meta("shown", "")):
		var editing := false
		for e in labels_box.find_children("*", "LineEdit", true, false):
			editing = editing or e.has_focus()
		if not editing:
			_fill_labels()
	if map_name_edit != null and not map_name_edit.has_focus() and str(st.get("name", "")) != map_name_edit.get_meta("shown", ""):
		map_name_edit.set_meta("shown", str(st.get("name", "")))
		map_name_edit.text = str(st.get("name", ""))
	if light_opt != null:
		for i in light_opt.item_count:
			if str(light_opt.get_item_metadata(i)) == Lighting.ambient_name(st):
				light_opt.select(i)
	if fog_mode_opt != null:
		# Keep the fog controls in step with the state (a loaded map brings its own settings).
		var fs: Dictionary = Fog.settings(st)
		for i in fog_mode_opt.item_count:
			if fog_mode_opt.get_item_metadata(i) == fs.mode:
				fog_mode_opt.select(i)
		for i in fog_range_opt.item_count:
			if int(fog_range_opt.get_item_metadata(i)) == fs.range:
				fog_range_opt.select(i)
		fog_shared_chk.set_pressed_no_signal(fs.shared)
		if stream_chk:
			stream_chk.set_pressed_no_signal(MapStream.enabled(st))
			stream_chk.disabled = st.get("stream", {}).is_empty()
		if bg_top_chk:
			bg_top_chk.set_pressed_no_signal(bool(st.get("bg_top", false)))
	title_lbl.text = str(st.get("name", "Dicehollow"))
	round_lbl.text = ("Round %d — %s's turn" % [st.round, cur.get("name", "")]) if st.in_combat else ("Exploration (no combat)" + ("  •  You are the DM" if Session.is_dm() else ""))
	_reset_hurt()
	_refresh_initiative()
	_refresh_card()
	_refresh_hotbar()
	_refresh_inspect()
	_refresh_highlights()
	# Keep the hover tip true to the new state (an enemy stepped up, a resource was spent).
	if tip.visible and map_view.hover.x >= 0:
		_preview_at(map_view.hover)
	_check_pending_hit()
	_check_pending_fix()
	if is_instance_valid(sheet_win) and not Session.vengine.C(sheet_cid).is_empty():
		sheet_win.update_live(Session.vengine.C(sheet_cid), Session.pending_levels(sheet_cid))
	_refresh_scenes()
	_refresh_restcast()
	if places_btn != null:
		places_btn.visible = not _places().is_empty()
	if is_instance_valid(places_win) and not places_win.is_queued_for_deletion() and str(_places()) != str(places_win.get_meta("rows", "")):
		places_win.set_meta("rows", str(_places()))
		_fill_places_list()
	if dm_tabs != null and dm_tabs.get_tab_title(dm_tabs.current_tab) == "Party":
		_refresh_dm()

## Whose roll-fixing settings the menu shows: the selected character if you control it (the DM picks one
## to change), otherwise the creature you're playing.
func _fix_target() -> Dictionary:
	var sel: Dictionary = Session.vengine.C(selected_cid)
	if not sel.is_empty() and sel.kind == "pc" and _can_control(sel):
		return sel
	return Session.vengine.C(control_cid)

## The menu of roll-fixing abilities for the creature this player controls. A tick means "use it
## automatically"; unticked, the game asks each time.
func _fill_fix_menu(pm: PopupMenu) -> void:
	pm.clear()
	var c: Dictionary = _fix_target()
	if c.is_empty() or c.kind != "pc":
		pm.add_item("No character selected")
		pm.set_item_disabled(0, true)
		return
	pm.add_separator("Use automatically (otherwise ask first)")
	var auto: Dictionary = c.get("toggles", {}).get("auto_fix", {})
	var i := 1
	for id in EngineBase.fix_owned(c):
		pm.add_check_item(str(EngineBase.FIX_NAMES[id]), i)
		var idx := pm.get_item_index(i)
		pm.set_item_metadata(idx, id)
		pm.set_item_checked(idx, bool(auto.get(id, false)))
		i += 1

## A roll-fixing ability a character may use (Lucky...): ask the player who decides.
func _check_pending_fix() -> void:
	var p: Dictionary = Session.vstate.get("pending_fix", {})
	if p.is_empty():
		fix_id = ""
		if fix_panel != null:
			fix_panel.visible = false
		return
	var c: Dictionary = Session.vengine.C(str(p.cid))
	# The player who owns the character answers; the DM can answer for anyone (an absent player).
	if c.is_empty() or not (Session.is_dm() or int(c.owner) == Session.my_peer()):
		if fix_panel != null:
			fix_panel.visible = false
		return
	if fix_panel == null:
		fix_panel = UIKit.panel(null, Color("#2a2338"), UIKit.GOLD)
		fix_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
		fix_panel.offset_top = 150
		fix_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
		var v := UIKit.vbox(6)
		fix_title = UIKit.lbl("", 20, UIKit.GOLD)
		v.add_child(fix_title)
		fix_for = UIKit.lbl("", 14, UIKit.MUTED)
		v.add_child(fix_for)
		fix_detail = UIKit.lbl("", 16)
		fix_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		fix_detail.custom_minimum_size = Vector2(440, 0)
		v.add_child(fix_detail)
		var row := UIKit.hbox(8)
		row.add_child(UIKit.btn("Yes, use it", func(): _answer_fix(true)))
		row.add_child(UIKit.btn("No", func(): _answer_fix(false)))
		v.add_child(row)
		fix_panel.add_child(v)
		ui.add_child(fix_panel)
	fix_id = str(p.id)
	fix_title.text = str(p.title)
	fix_detail.text = str(p.detail)
	var owner_name := ""
	if Session.is_dm() and int(c.owner) != 1:
		owner_name = "Waiting for %s. You can answer for them." % str(Session.players.get(int(c.owner), {}).get("name", "the player"))
	fix_for.text = owner_name
	fix_for.visible = owner_name != ""
	fix_panel.visible = true

func _answer_fix(use: bool) -> void:
	if fix_id == "":
		return
	Session.request({"type": "fix_choice", "id": fix_id, "use": use})
	fix_id = ""
	if fix_panel != null:
		fix_panel.visible = false

## A weapon hit held for this player's on-hit choices (Divine Smite, Stunning Strike, a maneuver):
## ask one question at a time, then send the answers. Closing a popup counts as "no".
func _check_pending_hit() -> void:
	var p: Dictionary = Session.vstate.get("pending_hit", {})
	if p.is_empty() or str(p.id) == shown_hit:
		return
	if not _can_control(Session.vengine.C(str(p.cid))):
		return
	shown_hit = str(p.id)
	_ask_hit(p, {}, ["smite", "stunning", "maneuvers"])

func _ask_hit(p: Dictionary, picks: Dictionary, left: Array) -> void:
	var ch: Dictionary = p.choices
	while not left.is_empty() and not ch.has(left[0]):
		left = left.slice(1)
	if left.is_empty():
		Session.request({"type": "action", "cid": p.cid, "aid": "hit_choice", "params": picks})
		return
	var key: String = left[0]
	var rest: Array = left.slice(1)
	var t: Dictionary = Session.vengine.C(str(p.tid))
	var crit: bool = p.res.get("crit", false)
	var head: String = "%s on %s!" % ["Critical hit" if crit else "Hit", t.get("name", "the target")]
	var items: Array = []
	var pick_key: String = key
	match key:
		"smite":
			items.append([0, "No smite"])
			var extra: int = 1 if str(t.get("type", "")) in ["undead", "fiend"] else 0
			for L in ch.smite:
				var n: int = (mini(5, 1 + int(L)) + extra) * (2 if crit else 1)
				items.append([L, "Divine Smite with a level %d slot: %dd8 radiant" % [L, n]])
		"stunning":
			items.append([false, "No Stunning Strike"])
			items.append([true, "Stunning Strike (1 ki): CON save or stunned"])
		"maneuvers":
			pick_key = "maneuver"
			items.append(["", "No maneuver"])
			for m in ch.maneuvers:
				items.append([m, "%s Attack (1 superiority die)" % str(m).capitalize()])
	var answered := [false]
	var pm = PopupMenu.new()
	pm.add_theme_font_size_override("font_size", 15)
	pm.add_separator(head)
	for i in items.size():
		pm.add_item(str(items[i][1]), i)
	pm.id_pressed.connect(func(id):
		answered[0] = true
		picks[pick_key] = items[id][0]
		_ask_hit(p, picks, rest))
	pm.popup_hide.connect(func():
		pm.queue_free()
		# Dismissed without picking: take the "no" option, after any id_pressed has had its turn.
		(func():
			if not answered[0]:
				answered[0] = true
				picks[pick_key] = items[0][0]
				_ask_hit(p, picks, rest)).call_deferred())
	ui.add_child(pm)
	pm.popup(Rect2i(Vector2i(ui.get_viewport().get_mouse_position()), Vector2i(300, 0)))

func _refresh_initiative() -> void:
	UIKit.clear(init_row)
	var eng: CombatEngine = Session.vengine
	var ids: Array = Session.vstate.order if Session.vstate.in_combat else Session.vstate.combatants.keys()
	var cur = eng.current()
	var next_id := _next_in_order()
	for id in ids:
		var c = eng.C(id)
		if c.is_empty() or (c.dead and not Session.vstate.in_combat):
			continue
		var is_cur: bool = not cur.is_empty() and cur.id == id
		if not _seen(c):
			# Out of sight in the fog of war: a place in the order, nothing more.
			if not Session.vstate.in_combat:
				continue
			var up = UIKit.panel(null, Color("#2a2338") if not is_cur else Color("#4a3a68"), UIKit.GOLD if is_cur else UIKit.MUTED)
			up.custom_minimum_size = Vector2(78, 70)
			var ul = UIKit.lbl("?", 26, UIKit.MUTED)
			ul.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			ul.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			up.add_child(ul)
			up.tooltip_text = "Something you can't see"
			init_row.add_child(up)
			continue
		var p = UIKit.panel(null, Color("#2a2338") if not is_cur else Color("#4a3a68"), UIKit.GOLD if is_cur else (UIKit.PARTY if c.team == "party" else UIKit.ENEMY))
		if is_cur:
			p.add_theme_stylebox_override("panel", UIKit.sb(Color("#4a3a68"), UIKit.GOLD, 2, 8, 10))
		p.custom_minimum_size = Vector2(78, 70)
		var v = UIKit.vbox(0)
		p.add_child(v)
		if Session.vstate.in_combat:
			# A thin top line: "NEXT" on the left for whoever goes after this turn, initiative on the right.
			var top := UIKit.hbox(0)
			top.custom_minimum_size = Vector2(0, 11)
			var nx = UIKit.lbl("NEXT" if id == next_id and not is_cur else ("NOW" if is_cur else ""), 9, UIKit.GOLD)
			nx.add_theme_constant_override("line_spacing", -4)
			top.add_child(UIKit.expand(nx))
			var il = UIKit.lbl(str(int(c.get("init", 0))), 9, UIKit.MUTED)
			il.add_theme_constant_override("line_spacing", -4)
			top.add_child(il)
			v.add_child(top)
		var tex = CharacterStore.portrait_texture(c.portrait)
		var icon = MonsterIcons.for_combatant(c) if tex == null else null
		if tex or icon:
			var pic = TextureRect.new()
			pic.texture = tex if tex else icon
			if icon:
				pic.modulate = Color(c.color).lightened(0.3)
			pic.custom_minimum_size = Vector2(28, 28)
			pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			v.add_child(pic)
		else:
			var l = UIKit.lbl(UIKit.initials(c.name), 18, Color(c.color).lightened(0.35))
			l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
			l.add_theme_constant_override("outline_size", 4)
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			v.add_child(l)
		# "Tamsin (Chronurgist)" fits as "Tamsin": the subclass is on the sheet and in the tooltip.
		var nl = UIKit.lbl(str(c.name).get_slice(" (", 0).substr(0, 11), 11)
		nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(nl)
		var show_hp: bool = c.team == "party" or Session.is_dm()
		var frac = float(maxi(c.hp, 0)) / maxf(1.0, c.max_hp)
		v.add_child(UIKit.bar(c.hp if show_hp else frac * 100.0, c.max_hp if show_hp else 100.0, UIKit.GOOD if frac > 0.5 else (Color("#e8b84a") if frac > 0.25 else UIKit.BAD), 5))
		if c.dead or c.death.dead:
			p.modulate = Color(0.5, 0.5, 0.5, 0.6)
		var cid: String = c.id
		p.gui_input.connect(func(ev):
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
				if ev.double_click and _can_view_sheet(Session.vengine.C(cid)):
					_open_sheet(cid)
					return
				selected_cid = cid
				_center_on(cid)
				_refresh_ui())
		p.tooltip_text = "%s — initiative %d" % [c.name, int(c.get("init", 0))] if Session.vstate.in_combat else str(c.name)
		if is_cur:
			p.tooltip_text += "\nTaking its turn now"
		elif id == next_id:
			p.tooltip_text += "\nGoes next"
		if _can_view_sheet(c):
			p.tooltip_text += "\nDouble-click for the character sheet"
		init_row.add_child(p)

## Who acts after the current creature: the next one in the order that is still in the fight.
func _next_in_order() -> String:
	var st: Dictionary = Session.vstate
	if not st.in_combat or st.order.size() < 2:
		return ""
	var n: int = st.order.size()
	for k in range(1, n):
		var o: Dictionary = Session.vengine.C(st.order[(int(st.turn) + k) % n])
		if not o.is_empty() and not o.get("dead", false) and not o.get("death", {}).get("dead", false):
			return o.id
	return ""

func _refresh_card() -> void:
	UIKit.clear(card_box)
	var c = Session.vengine.C(control_cid)
	if c.is_empty():
		card_box.add_child(UIKit.lbl("No character selected.\nClick one of your tokens.", 14, UIKit.MUTED))
		econ_lbl.text = ""
		end_btn.disabled = true
		auto_btn.disabled = true
		return
	var eng: CombatEngine = Session.vengine
	var frame = UIKit.panel(null, Color("#0d0b12"), Color(c.color))
	frame.custom_minimum_size = Vector2(96, 96)
	var tex = CharacterStore.portrait_texture(c.portrait)
	if tex and c.form.is_empty():
		var tr = TextureRect.new()
		tr.texture = tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		frame.add_child(tr)
	elif MonsterIcons.for_combatant(c):
		var ti = TextureRect.new()
		ti.texture = MonsterIcons.for_combatant(c)
		ti.modulate = Color(c.color).lightened(0.3)
		ti.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ti.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		frame.add_child(ti)
	else:
		var l = UIKit.lbl(UIKit.initials(c.name if c.form.is_empty() else str(c.form.name)), 36, Color(c.color))
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		frame.add_child(l)
	# Portrait with the sheet (and level-up) buttons under it.
	var pcol = UIKit.vbox(4)
	frame.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	pcol.add_child(frame)
	if _can_view_sheet(c):
		var cid: String = c.id
		var sb = UIKit.btn("📜 Sheet", func(): _open_sheet(cid), "Character sheet, features, spells, level plan and history (C)")
		pcol.add_child(sb)
		var gr = UIKit.hbox(4)
		var shop_open: bool = _can_control(c) and not Session.shop().is_empty()
		# A drawn backpack icon (the 🎒 emoji was an unreadable pink blob at this size); icon only while the
		# Shop button needs the room.
		var ib = UIKit.btn("" if shop_open else "Pack", func(): _open_inventory(cid), "Inventory: coins, gear, magic items, carrying weight (I)")
		ib.icon = UIKit.pack_icon()
		if shop_open:
			ib.custom_minimum_size = Vector2(36, 0)
		else:
			UIKit.expand(ib)
		gr.add_child(ib)
		if _can_control(c) and not Session.shop().is_empty():
			var shb = UIKit.btn("🛒 Shop", func(): _open_shop(cid), "%s is open: buy and sell." % str(Session.shop().get("name", "The shop")))
			shb.add_theme_color_override("font_color", UIKit.GOLD)
			UIKit.expand(shb)
			gr.add_child(shb)
		pcol.add_child(gr)
		# A storage chest within reach: store things in it or take them back.
		if _can_control(c) and c.kind == "pc":
			var near: Array = MapObjects.storage_near(Session.vengine, c)
			if not near.is_empty():
				var oid := str(near[0].id)
				var stb = UIKit.btn("📦 Storage", func(): _open_stash(cid, oid), "Store things in the %s beside you, or take them back." % MapObjects.name_of(near[0]).to_lower())
				stb.add_theme_color_override("font_color", UIKit.GOLD)
				pcol.add_child(stb)
		# A bullseye lantern (or any light that shines one way): turn to point the beam. Free, any time on your turn.
		if _can_control(c) and Lighting.has_beam(c):
			var alb = UIKit.btn("🔦 Aim light", func(): _start_aim_light(), "Turn to point your beam: click where it should shine. Free, no action, as often as you like on your turn (L).")
			alb.add_theme_color_override("font_color", Color("#ffe08a"))
			alb.disabled = not _can_aim_light(c)
			if alb.disabled:
				alb.tooltip_text = "Aim your light on your turn."
			pcol.add_child(alb)
		if _can_control(c) and c.kind == "pc" and Session.sheets.has(cid):
			var dt := Crafting.downtime(Session.sheets[cid])
			var cb = UIKit.btn("🔨 Crafting" + (" (%dd)" % dt if dt > 0 else ""), func(): _open_crafting(cid), "Downtime crafting with your tools: start projects, spend the downtime days the DM grants, help party members." + (" Fabricate makes an item at once." if Session.vengine.knows_spell(c, Crafting.FAB_SPELL) else ""))
			if dt > 0:
				cb.add_theme_color_override("font_color", UIKit.GOLD)
			pcol.add_child(cb)
		if _can_control(c):
			pcol.add_child(UIKit.btn("🖼 Portrait", func(): _open_portrait_picker(cid), "Pick an icon or upload a new image for this character's token."))
		if _can_control(c) and Session.pending_levels(c.id) > 0:
			var lb = UIKit.btn("⬆ Level up", func(): _open_level_up(cid), "A new level is ready. Opens the guided level-up.")
			lb.add_theme_color_override("font_color", UIKit.GOLD)
			lb.add_theme_stylebox_override("normal", UIKit.sb(Color("#3a2c12"), UIKit.GOLD, 2))
			lb.disabled = Session.vstate.in_combat and not Session.is_dm()
			if lb.disabled:
				lb.tooltip_text = "Level up after the fight."
			pcol.add_child(lb)
	card_box.add_child(pcol)
	var v = UIKit.vbox(2)
	UIKit.expand(v)
	var vsc = ScrollContainer.new()
	vsc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	UIKit.expand(vsc, true, true)
	vsc.add_child(v)
	var nm_l = UIKit.lbl(str(c.name) + ("  (%s)" % c.form.name if not c.form.is_empty() else ""), 17, UIKit.GOLD)
	nm_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(nm_l)
	var hp_txt = "HP %d / %d" % [maxi(c.hp, 0), c.max_hp]
	if c.temp_hp > 0: hp_txt += "  +%d temp" % c.temp_hp
	if not c.form.is_empty(): hp_txt += "  (beast %d/%d)" % [c.form.hp, c.form.max_hp]
	v.add_child(UIKit.lbl(hp_txt, 14))
	v.add_child(UIKit.bar(maxi(c.hp, 0), c.max_hp, UIKit.GOOD, 8))
	var info = "AC %d   Speed %d ft" % [eng.eff_ac(c), eng.eff_speed(c)]
	if not c.get("hd_max", {}).is_empty():
		var left: Dictionary = eng.hit_dice_left(c)
		var hd: PackedStringArray = []
		for k in c.hd_max:
			hd.append("%d/%dd%s" % [int(left.get(k, 0)), int(c.hd_max[k]), k])
		info += "   HD " + " ".join(hd)
	if not c.conc.is_empty():
		info += "   ◈ " + str(c.conc.name)
	var info_l = UIKit.lbl(info, 13, UIKit.MUTED)
	info_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(info_l)
	var res_txt = ""
	if c.slots_max.size() > 0:
		var parts: PackedStringArray = []
		for i in c.slots_max.size():
			if int(c.slots_max[i]) > 0:
				parts.append("L%d %s" % [i + 1, "●".repeat(int(c.slots_max[i]) - int(c.slots_used[i])) + "○".repeat(int(c.slots_used[i]))])
		res_txt += "  ".join(parts)
	if c.pact_max > 0:
		res_txt += "  Pact L%d %s" % [c.pact_level, "●".repeat(c.pact_max - c.pact_used) + "○".repeat(c.pact_used)]
	if res_txt != "":
		var sl_l = UIKit.lbl(res_txt.strip_edges(), 12, Color("#c8a0ff"))
		sl_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(sl_l)
	var rparts: PackedStringArray = []
	for k in c.resources:
		var r: Dictionary = c.resources[k]
		if not k.begins_with("innate_"):
			rparts.append("%s %d/%d" % [r.name, r.cur, r.max])
	if not rparts.is_empty():
		var rl = UIKit.lbl(", ".join(rparts), 12, Color("#ffd166"))
		rl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(rl)
	var conds: PackedStringArray = []
	for e in c.effects:
		if e.get("name", "") != "":
			conds.append(str(e.name))
	if c.kind == "pc" and c.hp <= 0 and not c.death.dead:
		conds.append("Dying (✓%d ✗%d)" % [c.death.s, c.death.f])
	if not conds.is_empty():
		var cl = UIKit.lbl(", ".join(conds), 12, Color("#e0a0ff"))
		cl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(cl)
	card_box.add_child(vsc)
	# Economy.
	var my_turn = eng.is_turn_of(c)
	var t: Dictionary = c.get("turn", {})
	if Session.vstate.in_combat:
		# Available: a bright dot and the name. Spent: a hollow dot and the name struck through.
		var res = func(what: String, on: bool, col: String) -> String:
			return "[color=%s]●[/color] %s" % [col, what] if on else "[color=#5e5770]○ [s]%s[/s][/color]" % what
		var extra := ""
		if int(t.get("attacks", 0)) > 0:
			extra += "\nAttacks left: %d" % int(t.attacks)
		if my_turn and int(t.get("haste_action", 0)) > 0 and eng.has_tag(c, "haste"):
			extra += "\n[color=#7fdcff]● Haste action[/color] (1 attack, Dash, Disengage, Hide)"
		if my_turn and eng.has_cond(c, "prone") and c.hp > 0:
			extra += "\n[color=#e0c060]Prone: standing costs %d ft%s[/color]" % [eng.stand_cost(c), "" if eng.can_stand(c) else " (crawling)"]
		if my_turn and t.get("speed_zero", false):
			extra += "\n[color=#ff9c8f]Speed 0 for the rest of the turn[/color]"
		elif my_turn and eng.eff_speed(c) == 0:
			extra += "\n[color=#ff9c8f]Speed 0[/color]"
		var move_txt := "[color=#7f7890]Move: on your turn[/color]"
		if my_turn:
			var left: int = eng.move_left(c)
			var total: int = left + int(t.get("moved", 0))
			move_txt = "[color=%s]Move %d[/color][color=#7f7890] / %d ft[/color]" % ["#8fd0ff" if left > 0 else "#5e5770", left, total]
		econ_lbl.text = "%s   %s\n%s\n%s%s%s" % [
			res.call("Action", int(t.get("action", 0)) > 0 or int(t.get("attacks", 0)) > 0, "#5cc892"), res.call("Bonus", int(t.get("bonus", 0)) > 0, "#ffb347"),
			res.call("Reaction", t.get("reaction", true), "#c8a0ff"), move_txt,
			(" (dashed ×%d)" % int(t.dashes)) if my_turn and int(t.get("dashes", 0)) > 0 else "", extra]
		econ_lbl.tooltip_text = "Each turn you get one action, one bonus action and your movement. You get one reaction per round (opportunity attacks, Shield…). Spent ones are struck through."
	else:
		econ_lbl.text = "[color=#a59cb5]Out of combat:\nmove and act freely.[/color]"
		econ_lbl.tooltip_text = ""
	end_btn.disabled = not (Session.vstate.in_combat and my_turn)
	auto_btn.disabled = not (Session.vstate.in_combat and my_turn)

func _refresh_hotbar() -> void:
	UIKit.clear(hotbar)
	for b in cat_row.get_children().filter(func(nd): return nd is Button):
		b.button_pressed = b.get_meta("cat") == hot_cat
	var c = Session.vengine.C(control_cid)
	if c.is_empty():
		_set_end_glow(false)
		return
	var actions = Session.vengine.get_actions(c)
	var order = {"attack": 0, "spell": 1, "feature": 2, "toggle": 3, "basic": 4}
	actions.sort_custom(func(a, b): return [order.get(a.cat, 9), int(a.get("level", 0)), a.name] < [order.get(b.cat, 9), int(b.get("level", 0)), b.name])
	# Nothing left that spends an action or bonus action: nudge the player towards End Turn.
	var eng: CombatEngine = Session.vengine
	var spent: bool = Session.vstate.in_combat and eng.is_turn_of(c) and _can_control(c) and \
		not actions.any(func(a): return a.enabled and a.cost in ["action", "attack", "bonus", "haste"])
	_set_end_glow(spent)
	var n := 0
	for a in actions:
		var cat: String = a.cat
		if hot_cat != "all" and cat != hot_cat and not (hot_cat == "feature" and cat == "toggle"):
			continue
		var txt: String = a.name
		if cat == "spell":
			txt = ("◇ " if int(a.level) == 0 else "L%d " % int(a.level)) + txt
		if a.cost == "bonus": txt += "  ◐"
		if a.kind == "toggle":
			txt += ": " + (a.value_text if a.value_text != "" else ("ON" if a.on else "off"))
		var b = Button.new()
		b.text = txt
		b.custom_minimum_size = Vector2(0, 34)
		var col: Color = CAT_COLORS.get(cat, Color.GRAY)
		var on: bool = a.kind == "toggle" and a.get("on", false)
		b.add_theme_stylebox_override("normal", UIKit.sb(col.darkened(0.55 if not on else 0.1), col, 1 if not on else 2, 5, 8))
		b.add_theme_stylebox_override("hover", UIKit.sb(col.darkened(0.3), Color.WHITE, 1, 5, 8))
		b.add_theme_stylebox_override("pressed", UIKit.sb(col, Color.WHITE, 2, 5, 8))
		b.add_theme_stylebox_override("disabled", UIKit.sb(Color("#1a1722"), Color("#2e2a38"), 1, 5, 8))
		b.disabled = not a.enabled and a.kind != "toggle"
		var tipt = "%s\n%s" % [a.name, a.desc]
		if a.cost != "free":
			tipt += "\nCost: %s" % {"attack": "one attack (uses your action)", "action": "action", "bonus": "bonus action", "reaction": "reaction", "haste": "Haste action", "free": "free (uses movement)" if a.id == "stand" else "free"}.get(a.cost, a.cost)
		if int(a.get("range", 0)) > 0:
			tipt += "   Range: %d ft" % int(a.range)
		if a.get("concentration", false):
			tipt += "   (Concentration)"
		if not a.enabled and a.reason != "":
			tipt += "\n[%s]" % a.reason
		# The first ten buttons answer to the number keys; a small number in the corner says which.
		if n < 10:
			var key := str((n + 1) % 10)
			tipt += "\nShortcut: %s" % key
			for st in ["normal", "hover", "pressed", "disabled"]:
				var sbx: StyleBoxFlat = b.get_theme_stylebox(st)
				sbx.content_margin_left = 22
			var kl := UIKit.lbl(key, 11, Color(1, 1, 1, 0.45 if b.disabled else 0.7))
			kl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			kl.set_anchors_preset(Control.PRESET_LEFT_WIDE)
			kl.offset_left = 7
			kl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			b.add_child(kl)
		n += 1
		b.tooltip_text = tipt
		b.set_meta("reason", str(a.get("reason", "")))
		b.set_meta("action_name", str(a.name))
		var act: Dictionary = a
		b.pressed.connect(func():
			Sfx.play("select", 0.0)
			_on_action_pressed(act))
		hotbar.add_child(b)

## A slow golden pulse on End Turn while there is nothing left to spend an action or bonus action on.
var _end_glow: Tween
func _set_end_glow(on: bool) -> void:
	if on and end_btn.disabled:
		on = false
	if on == (_end_glow != null):
		return
	if _end_glow != null:
		_end_glow.kill()
		_end_glow = null
	end_btn.modulate = Color.WHITE
	end_btn.remove_theme_stylebox_override("normal")
	end_btn.tooltip_text = "End your turn (E)"
	if on:
		end_btn.add_theme_stylebox_override("normal", UIKit.sb(Color("#3a2c12"), UIKit.GOLD, 2))
		end_btn.tooltip_text = "Nothing left to spend an action on. End your turn (E)"
		_end_glow = create_tween().set_loops()
		_end_glow.tween_property(end_btn, "modulate", Color(1.35, 1.2, 0.85), 0.7).set_trans(Tween.TRANS_SINE)
		_end_glow.tween_property(end_btn, "modulate", Color.WHITE, 0.7).set_trans(Tween.TRANS_SINE)

## A creature on the map, or (for the DM) one hidden from the players.
func _find(cid: String) -> Dictionary:
	var c: Dictionary = Session.vengine.C(cid)
	if c.is_empty() and Session.is_dm():
		c = Session.vstate.get("reserve", {}).get(cid, {})
	return c

func _is_hidden(cid: String) -> bool:
	return Session.vstate.get("reserve", {}).has(cid)

## The DM's current selection (Ctrl+click adds and removes creatures), primary first.
func _selection() -> Array:
	var out: Array = []
	for id in [selected_cid] + selected_ids:
		if id != "" and not id in out and not _find(id).is_empty():
			out.append(id)
	return out

func _sel_req(req: Dictionary) -> Dictionary:
	req.cids = _selection()
	return req

func _refresh_inspect() -> void:
	# Don't rebuild under the DM's fingers while they are typing a number or a name.
	var fo = get_viewport().gui_get_focus_owner()
	if fo != null and inspect_box.is_ancestor_of(fo) and (fo is LineEdit or fo is SpinBox) and _inspect_key == _selection_key():
		return
	_inspect_key = _selection_key()
	UIKit.clear(inspect_box)
	# Long names, summaries and check boxes wrap inside the column instead of widening it.
	_wrap_texts.call_deferred(inspect_box)
	var eng: CombatEngine = Session.vengine
	var dm = Session.is_dm()
	var sel := _selection()
	var c = _find(selected_cid)
	if c.is_empty():
		inspect_box.add_child(UIKit.lbl("Click a token to inspect it." + ("\nCtrl+click to select several." if dm else ""), 14, UIKit.MUTED))
		_add_guide(dm)
		return
	if sel.size() > 1:
		var names: PackedStringArray = []
		for id in sel:
			var o = _find(id)
			names.append("%s (%d/%d)" % [o.name, maxi(int(o.hp), 0), int(o.max_hp)])
		inspect_box.add_child(UIKit.lbl("%d creatures selected" % sel.size(), 18, UIKit.GOLD))
		var nl = UIKit.lbl(", ".join(names), 12, UIKit.MUTED)
		nl.autowrap_mode = TextServer.AUTOWRAP_WORD
		inspect_box.add_child(nl)
	else:
		inspect_box.add_child(UIKit.lbl(str(c.name) + ("  (hidden)" if _is_hidden(c.id) else ""), 18, UIKit.GOLD))
		var sm = UIKit.lbl(str(c.summary), 12, UIKit.MUTED)
		sm.autowrap_mode = TextServer.AUTOWRAP_WORD
		inspect_box.add_child(sm)
		if _can_view_sheet(c):
			var scid: String = c.id
			var shb = UIKit.btn("📜 Character sheet", func(): _open_sheet(scid), "Read the full sheet: abilities, skills, features, spells and level plan")
			if _can_control(c) and Session.pending_levels(c.id) > 0:
				shb.text = "📜 Character sheet  ·  ⬆ level up ready"
				shb.add_theme_color_override("font_color", UIKit.GOLD)
			inspect_box.add_child(shb)
		var see: bool = dm or c.team == "party"
		if see:
			var hp_line := "HP %d/%d%s   AC %d   Speed %d" % [maxi(c.hp, 0), c.max_hp, (" +%d" % c.temp_hp) if c.temp_hp > 0 else "", eng.eff_ac(c), eng.eff_speed(c)]
			if Session.vstate.in_combat and c.id in Session.vstate.order:
				hp_line += "   Init %d" % int(c.get("init", 0))
			inspect_box.add_child(UIKit.lbl(hp_line, 14))
			if c.kind == "pc" and c.hp <= 0 and not c.death.get("dead", false):
				inspect_box.add_child(UIKit.lbl("Dying: ✓%d  ✗%d%s" % [c.death.s, c.death.f, "  (stable)" if c.death.get("stable", false) else ""], 13, Color("#ff9c8f")))
		else:
			var frac = float(c.hp) / maxf(1.0, c.max_hp)
			inspect_box.add_child(UIKit.lbl("Condition: " + ("Unhurt" if frac >= 1.0 else ("Wounded" if frac > 0.5 else ("Bloodied" if frac > 0.25 else ("Near death" if c.hp > 0 else "Down")))), 14))
		var ab: PackedStringArray = []
		for a in Data.ABILITIES:
			ab.append("%s %d" % [a.to_upper(), int(c.scores.get(a, 10))])
		inspect_box.add_child(UIKit.lbl("  ".join(ab), 11, UIKit.MUTED))
		if see and int(c.get("passive", 0)) > 0:
			inspect_box.add_child(UIKit.lbl("Passive Perception %d" % int(c.passive), 11, UIKit.MUTED))
		for e in c.effects:
			if e.get("name", "") != "":
				inspect_box.add_child(UIKit.lbl("• %s%s" % [e.name, (" (%d rd)" % int(e.rounds)) if int(e.get("rounds", 0)) < 100 else ""], 12, Color("#e0a0ff")))
		if c.kind == "monster" and see:
			var txt = ""
			for a in c.attacks:
				txt += "[b]%s[/b] %s\n" % [a.name, eng._weapon_desc(a)]
			for a in c.mactions:
				txt += "[b]%s[/b] %s\n" % [a.name, a.get("desc", "")]
			for t in c.get("traits", []):
				txt += "[i]%s.[/i] %s\n" % [t.name, t.get("desc", "")]
			var r = UIKit.rich("[font_size=12]" + txt + "[/font_size]")
			UIKit.section(inspect_box, "Attacks & traits", "inspect.statblock", true).add_child(r)
		if _can_control(c) and not _is_hidden(c.id):
			inspect_box.add_child(UIKit.check("AI plays this creature's turns", c.get("ai", false), func(p): Session.request({"type": "set_ai", "cid": c.id, "on": p})))
	# Rolls: anyone can roll checks and saves for creatures they control; the DM can add a DC and damage.
	var rollable: bool = dm or (_can_control(c) and sel.size() == 1)
	if rollable and not sel.any(func(id): return _is_hidden(id)):
		_build_roll_box(dm, UIKit.section(inspect_box, "Roll a check or save", "inspect.roll", true))
	if not dm:
		return
	var box := UIKit.section(inspect_box, "DM: hit points & conditions", "inspect.dm", true)
	# Hit points.
	var h = UIKit.hbox(4)
	var amt = UIKit.spin(0, 999, dm_amount, func(v): dm_amount = int(v))
	amt.update_on_text_changed = true
	amt.tooltip_text = "Amount for Damage, Half, Heal and Set HP"
	h.add_child(amt)
	var dtypes: Array = [["untyped", "Untyped"]]
	for t in Data.DAMAGE_TYPES:
		dtypes.append([t, t.capitalize()])
	var dto = UIKit.option(dtypes, dm_dtype, func(id): dm_dtype = id)
	dto.fit_to_longest_item = false
	dto.tooltip_text = "Damage type (resistance, immunity and vulnerability apply). Untyped ignores them."
	UIKit.expand(dto)
	h.add_child(dto)
	box.add_child(h)
	var h1 = UIKit.hbox(4)
	h1.add_child(UIKit.expand(UIKit.btn("Damage", func(): Session.request(_sel_req({"type": "dm_hp", "amount": -dm_amount, "dtype": dm_dtype})), "Deal this much damage to the selected creatures")))
	h1.add_child(UIKit.expand(UIKit.btn("Half", func(): Session.request(_sel_req({"type": "dm_hp", "amount": -(dm_amount / 2), "dtype": dm_dtype})), "Deal half (rounded down), e.g. a successful save")))
	h1.add_child(UIKit.expand(UIKit.btn("Heal", func(): Session.request(_sel_req({"type": "dm_hp", "amount": dm_amount})), "Heal. Also restores a slain monster.")))
	h1.add_child(UIKit.expand(UIKit.btn("Set HP", func(): Session.request(_sel_req({"type": "dm_set_hp", "hp": dm_amount})), "Set current HP to this number (above 0 brings the dead back)")))
	box.add_child(h1)
	# Conditions.
	var h2 = UIKit.hbox(4)
	var conds: Array = [["", "Toggle condition…"]]
	for cd in Data.CONDITIONS:
		var have: bool = sel.all(func(id): return eng.has_cond(_find(id), cd))
		conds.append([cd, ("✓ " if have else "") + cd.capitalize()])
	var co = UIKit.option(conds, "", func(id):
		if id != "":
			Session.request(_sel_req({"type": "dm_condition", "cond": id, "rounds": dm_cond_rounds})))
	co.fit_to_longest_item = false
	UIKit.expand(co)
	h2.add_child(co)
	var rs = UIKit.spin(0, 100, dm_cond_rounds, func(v): dm_cond_rounds = int(v))
	rs.update_on_text_changed = true
	rs.tooltip_text = "Rounds the condition lasts (0 = until removed). It ends at the end of the creature's own turn."
	rs.prefix = "rd"
	h2.add_child(rs)
	box.add_child(h2)
	var h3 = UIKit.hbox(4)
	h3.add_child(UIKit.lbl("Exhaustion %d" % eng.exhaustion(c), 13, UIKit.MUTED))
	h3.add_child(UIKit.btn("＋", func(): Session.request(_sel_req({"type": "dm_exhaustion", "delta": 1})), "Add a level of exhaustion"))
	h3.add_child(UIKit.btn("－", func(): Session.request(_sel_req({"type": "dm_exhaustion", "delta": -1})), "Remove a level of exhaustion"))
	box.add_child(h3)
	# Single-creature tools: initiative, name, owner (folded away by default: rarely needed mid-fight).
	if sel.size() == 1 and not _is_hidden(c.id):
		var more := UIKit.section(inspect_box, "DM: initiative, name & player", "inspect.dm_more", false)
		if Session.vstate.in_combat and c.id in Session.vstate.order:
			var hi = UIKit.hbox(4)
			hi.add_child(UIKit.lbl("Initiative", 13, UIKit.MUTED))
			var isp = UIKit.spin(-10, 50, int(c.get("init", 0)))
			isp.update_on_text_changed = true
			hi.add_child(isp)
			hi.add_child(UIKit.btn("Set", func(): Session.request({"type": "dm_init", "cid": c.id, "init": int(isp.value)}), "Use a rolled initiative (for players rolling their own dice)"))
			more.add_child(hi)
		var hn = UIKit.hbox(4)
		var ne = UIKit.line(str(c.name), "Name")
		UIKit.expand(ne)
		hn.add_child(ne)
		var do_rename = func(_t = ""): Session.request({"type": "dm_rename", "cid": c.id, "name": ne.text})
		ne.text_submitted.connect(do_rename)
		hn.add_child(UIKit.btn("Rename", do_rename))
		more.add_child(hn)
		if c.kind == "pc" and Session.players.size() > 1:
			var owners: Array = []
			for pid in Session.players:
				owners.append([int(pid), "Played by " + str(Session.players[pid].name)])
			more.add_child(UIKit.option(owners, int(c.owner), func(id): Session.request({"type": "dm_owner", "cid": c.id, "owner": id})))
	var h4 = UIKit.hbox(4)
	var any_pc: bool = sel.any(func(id): return _find(id).kind == "pc")
	if not any_pc:
		var hidden_now: bool = sel.all(func(id): return _is_hidden(id))
		h4.add_child(UIKit.expand(UIKit.btn("Reveal" if hidden_now else "Hide", func(): Session.request(_sel_req({"type": "dm_hidden"})),
			"Show it to the players (it joins the initiative if a fight is on)" if hidden_now else "Hide it from the players: it leaves the map and the initiative until revealed (H)")))
	if not sel.any(func(id): return _is_hidden(id)):
		h4.add_child(UIKit.expand(UIKit.btn("Switch side", func(): Session.request(_sel_req({"type": "dm_team"})))))
	h4.add_child(UIKit.expand(UIKit.btn("Remove", func(): _remove_selected(), "Remove from the map (Delete)")))
	box.add_child(h4)

## A short "how to play a turn" card for newer players, with every shortcut. Hidden with tips off.
func _add_guide(dm: bool) -> void:
	if not _tips_on():
		var sb := UIKit.btn("💡 Show tips", func(): _set_tips(true), "Turn the beginner tips back on: this guide, plain-words odds and warnings.")
		sb.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		inspect_box.add_child(sb)
		return
	var p := UIKit.panel(null, Color("#211b2e"), UIKit.GOLD_SOFT)
	var v := UIKit.vbox(4)
	p.add_child(v)
	v.add_child(UIKit.lbl("How to play a turn", 16, UIKit.GOLD))
	var txt := "[color=#8fd0ff]1. Move:[/color] click a lit square. A [color=#ff9c8f]red path[/color] means an enemy gets a free swing.\n" + \
		"[color=#5cc892]2. Act:[/color] click an action (or its number key), then a target. Hover a target for your odds.\n" + \
		"[color=#ffb347]3. Per turn:[/color] one action, one bonus action (◐), your movement. One reaction a round.\n" + \
		"[color=#ffd166]4. End Turn[/color] (E). Right-click or Esc cancels.\n" + \
		"[color=#a59cb5]C sheet · Enter confirm · WASD pan · wheel zoom[/color]"
	if dm:
		txt += "\n[color=#a59cb5]DM: Shift+click moves freely · H hides · Del removes[/color]"
	var r := UIKit.rich(txt)
	r.add_theme_font_size_override("normal_font_size", 13)
	r.selection_enabled = false
	v.add_child(r)
	var hb := UIKit.btn("Hide tips", func(): _set_tips(false), "Hide this guide and the plain-words hints. The 💡 button brings them back.")
	hb.size_flags_horizontal = Control.SIZE_SHRINK_END
	v.add_child(hb)
	inspect_box.add_child(p)

const SETTINGS := "user://settings.cfg"
var _tips := -1   # cached [ui] tips setting: -1 not loaded yet, 0 off, 1 on

## Beginner tips (the guide card, plain-words odds, the symbol legend). Each player's own setting.
func _tips_on() -> bool:
	if _tips == -1:
		var cfg := ConfigFile.new()
		_tips = 1 if cfg.load(SETTINGS) != OK or bool(cfg.get_value("ui", "tips", true)) else 0
	return _tips == 1

func _set_tips(on: bool) -> void:
	_tips = 1 if on else 0
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	cfg.set_value("ui", "tips", on)
	cfg.save(SETTINGS)
	Sfx.play("click", 0.0)
	if legend_lbl != null:
		legend_lbl.visible = on
	_inspect_key = "~"
	_refresh_ui()

func _selection_key() -> String:
	return ",".join(_selection())

## Check / save roller under the inspect panel.
func _build_roll_box(dm: bool, into: VBoxContainer) -> void:
	var items: Array = []
	for a in Data.ABILITIES:
		items.append(["save:" + a, "%s save" % Data.ABILITY_NAMES[a]])
	for a in Data.ABILITIES:
		items.append(["check:" + a, "%s check" % Data.ABILITY_NAMES[a]])
	var sk: Array = Data.SKILLS.keys()
	sk.sort()
	for s in sk:
		items.append(["skill:" + s, "%s (%s)" % [str(s).replace("_", " ").capitalize(), str(Data.SKILLS[s]).to_upper()]])
	# Checks with a tool (PHB p.154): proficiency, expertise and the tool in the pack count (Session._group_roll).
	for t in Crafting.all_tools():
		items.append(["tool:" + t, "%s (%s)" % [Crafting.tool_name(t), str(Crafting.TOOL_ABILITY.get(t, "dex")).to_upper()]])
	var r1 = UIKit.hbox(4)
	var ro = UIKit.option(items, roll_pick, func(id): roll_pick = id)
	ro.fit_to_longest_item = false
	ro.custom_minimum_size = Vector2(120, 0)
	UIKit.expand(ro)
	r1.add_child(ro)
	if dm:
		var dcs = UIKit.spin(0, 40, roll_dc, func(v): roll_dc = int(v))
		dcs.update_on_text_changed = true
		dcs.prefix = "DC"
		dcs.tooltip_text = "Difficulty class (0 = just roll and report totals)"
		r1.add_child(dcs)
	r1.add_child(UIKit.btn("Roll", func(): _do_roll(), "Roll for the selected creature(s)"))
	into.add_child(r1)
	if dm:
		var r2 = UIKit.hbox(4)
		var de = UIKit.line(roll_damage, "Damage on fail, e.g. 4d10")
		de.text_changed.connect(func(t): roll_damage = t)
		de.tooltip_text = "Optional. Rolled once; each creature that fails takes it all, and with 'half' a success takes half (Evasion applies to DEX saves)."
		UIKit.expand(de)
		r2.add_child(de)
		r2.add_child(UIKit.check("half", roll_half, func(p): roll_half = p))
		into.add_child(r2)

func _do_roll() -> void:
	var parts: PackedStringArray = roll_pick.split(":")
	var req := {"type": "roll", "kind": "save" if parts[0] == "save" else "check"}
	if parts[0] == "tool":
		req.tool = parts[1]
		req.ability = str(Crafting.TOOL_ABILITY.get(parts[1], "dex"))
	elif parts[0] == "skill":
		req.skill = parts[1]
		req.ability = Data.SKILLS[parts[1]]
	else:
		req.ability = parts[1]
	if Session.is_dm():
		req.dc = roll_dc
		if roll_damage.strip_edges() != "" and roll_dc > 0:
			req.damage = roll_damage.strip_edges()
			req.dtype = dm_dtype
			req.half = roll_half
	Session.request(_sel_req(req))

func _remove_selected() -> void:
	var sel := _selection()
	if sel.is_empty():
		return
	Session.request({"type": "dm_remove", "cids": sel})
	selected_cid = ""
	selected_ids = []
	_refresh_ui()

# ================================================================ highlights & previews

func _refresh_highlights() -> void:
	var eng: CombatEngine = Session.vengine
	var c = eng.C(control_cid)
	map_view.reach_cells = {}
	map_view.path_cells = []
	map_view.area_cells = []
	map_view.target_cells = []
	map_view.object_cells = []
	map_view.range_ft = 0
	map_view.show_spawns = Session.is_dm() and not Session.vstate.in_combat
	for id in tokens:
		var tk = tokens[id]
		tk.is_current = Session.vstate.in_combat and eng.current().get("id", "") == id
		tk.is_selected = id == selected_cid or id == control_cid or id in selected_ids
		tk.is_targetable = false
		tk.queue_redraw()
	if c.is_empty():
		map_view.queue_redraw()
		return
	if mode == "target":
		var a: Dictionary = pending.action
		map_view.range_center = eng.center_of(c) * CELL
		map_view.range_ft = int(a.range)
		for o in Session.vstate.combatants.values():
			if _valid_target(c, a, o):
				tokens[o.id].is_targetable = true
		if a.target == "object":
			for ob in MapObjects.valid_targets(eng, c, a):
				if Fog.cell_visible(fog_view, eng, ob.pos):
					map_view.object_cells.append(ob.pos)
	elif mode == "" and Session.vstate.in_combat and eng.is_turn_of(c) and _can_control(c):
		map_view.reach_cells = eng.reachable(c, eng.move_budget(c))
	map_view.queue_redraw()

func _valid_target(c: Dictionary, a: Dictionary, o: Dictionary) -> bool:
	var eng: CombatEngine = Session.vengine
	if o.get("dead", false) or eng.has_cond(o, "banished"):
		return false
	match a.target:
		"enemy":
			if not eng.hostile(c, o) or not eng.alive(o): return false
		"ally":
			if eng.hostile(c, o) or o.death.dead: return false
		"ally_other":
			if eng.hostile(c, o) or o.id == c.id or o.death.dead: return false
		"ally_dead":
			if eng.hostile(c, o) or not eng.revivable(o): return false
		"creature":
			if not eng.alive(o): return false
		_:
			return false
	if int(a.range) > 0 and eng.dist(c, o) > int(a.range):
		return false
	if o.id != c.id and eng.sight_needed(a) and not eng.can_see(c, o):
		return false
	return o.id == c.id or eng.los(c, o)

func _preview_at(cell: Vector2i) -> void:
	var eng: CombatEngine = Session.vengine
	var c = eng.C(control_cid)
	map_view.hover = cell
	map_view.path_cells = []
	map_view.path_danger = false
	map_view.area_cells = []
	tip.visible = false
	if c.is_empty() and mode == "":
		# Nobody to play (yet): hovering a creature still says who it is.
		var oc = _creature_at_pointer(cell)
		if not oc.is_empty():
			_show_tip(_creature_tip(oc))
		map_view.queue_redraw()
		return
	if c.is_empty():
		map_view.queue_redraw()
		return
	if mode == "aim_light":
		map_view.area_cells = Lighting.beam_cells(eng, c, cell)
		map_view.area_color = Color("#ffe08a")
		if cell != c.pos:
			_show_tip("[b]Aim the beam here[/b]\nClick to turn %s (free). Right-click or Esc to cancel." % _bb(str(c.name)))
	elif mode == "target":
		map_view.area_color = Color(1, 0.5, 0.2)
		var a: Dictionary = pending.action
		var area: Dictionary = a.get("area", {})
		if a.target in ["point", "self_area"] or (a.target == "self" and not area.is_empty()):
			if not area.is_empty():
				var from_self: bool = a.target == "self_area" or area.get("shape", "") in ["cone", "line", "emanation"]
				map_view.area_cells = eng.area_cells(c, area, cell, from_self)
				var hits: Array = eng.creatures_in_cells(map_view.area_cells, c.id if from_self else "").filter(_seen)
				var foes = hits.filter(func(o): return eng.hostile(c, o)).size()
				var friends = hits.size() - foes
				var txt := "[b]%s[/b]\n%d %s in the area" % [_bb(a.name), foes, "enemy" if foes == 1 else "enemies"]
				if friends > 0:
					txt += "\n[color=#ff9c8f]⚠ %d all%s caught in it too[/color]" % [friends, "y is" if friends == 1 else "ies are"]
				_show_tip(txt, Color("#ff9c8f") if friends > 0 else UIKit.GOLD)
			else:
				map_view.area_cells = [cell]
			if a.target == "point" and int(a.range) > 0 and eng.dist_to_cell(c, cell) > int(a.range):
				_show_tip("[color=#ff9c8f]Out of range[/color] (%d ft max)" % int(a.range), UIKit.BAD)
		elif a.target == "object":
			var ob: Dictionary = MapObjects.target_at(eng, c, a, cell) if Fog.cell_visible(fog_view, eng, cell) else {}
			if ob.is_empty():
				if not MapObjects.at(Session.vstate, cell).is_empty() and Fog.cell_visible(fog_view, eng, cell):
					_show_tip("[color=#ff9c8f]%s can't be used on that[/color]" % _bb(a.name), UIKit.BAD)
			elif map_view.object_cells.has(cell):
				var txt := "[b]%s[/b] → %s" % [_bb(a.name), MapObjects.tip(ob, Session.is_dm())]
				if a.has("atk"):
					var p := eng.hit_chance(int(a.atk.to_hit), MapObjects.ac_of(ob), 0)
					txt += "\n%s%s" % [_odds("Hit chance", p), _odds_word(p)]
				_show_tip(txt)
			else:
				_show_tip("[color=#ff9c8f]Out of reach[/color]: %s reaches %d ft" % [_bb(a.name), int(a.range)], UIKit.BAD)
		else:
			var o = _creature_at_pointer(cell)
			if not o.is_empty():
				if _valid_target(c, a, o):
					_show_tip(_target_tip(c, a, o))
				elif int(a.range) > 0 and eng.dist(c, o) > int(a.range):
					_show_tip("[color=#ff9c8f]Out of range[/color]: %d ft away, %s reaches %d ft" % [eng.dist(c, o), _bb(a.name), int(a.range)], UIKit.BAD)
				elif o.id != c.id and eng.sight_needed(a) and not eng.can_see(c, o):
					_show_tip("[color=#ff9c8f]Can't see %s[/color]%s: %s needs a creature you can see" % [_bb(o.name), eng.sight_reason(c, o), _bb(a.name)], UIKit.BAD)
				else:
					_show_tip("[color=#ff9c8f]Not a valid target[/color] for %s" % _bb(a.name), UIKit.BAD)
	elif mode == "":
		var o2 = _creature_at_pointer(cell)
		var reach: Dictionary = map_view.reach_cells
		var obj_here: Array = MapObjects.at(Session.vstate, cell) if Fog.cell_visible(fog_view, eng, cell) else []
		if not o2.is_empty():
			_show_tip(_creature_tip(o2))
		elif not obj_here.is_empty() and not (Session.vstate.in_combat and reach.has(cell)):
			_show_tip(MapObjects.tip(obj_here[0], Session.is_dm()) + ("\n[color=#a59cb5]Actions tab: Attack Object, Pick Up, Open…[/color]" if _tips_on() else ""))
		elif Session.vstate.in_combat and eng.is_turn_of(c) and _can_control(c) and reach.has(cell) and not reach[cell].get("occupied", false):
			var path: Array = eng.path_to(c, cell, reach)
			map_view.path_cells = [c.pos] + path
			var cost := int(reach[cell].cost)
			var txt := "Move %d ft  ·  %d ft left after" % [cost, maxi(0, eng.move_budget(c) - cost)]
			# Leaving an enemy's reach provokes an opportunity attack: say so before the click.
			var threats: Array = eng.opportunity_threats(c, path).filter(_seen)
			if not threats.is_empty():
				var names: PackedStringArray = []
				for o in threats:
					names.append(_bb(str(o.name)))
				txt += "\n[color=#ff9c8f]⚠ Opportunity attack from %s[/color]" % ", ".join(names)
				if _tips_on():
					txt += "\n[color=#a59cb5]Leaving an enemy's reach lets it strike you.\nDisengage first to move away safely.[/color]"
				map_view.path_danger = true
			_show_tip(txt, UIKit.BAD if not threats.is_empty() else UIKit.GOLD)
	elif mode == "paint" or mode == "spawn" or mode == "place_monster" or mode == "place_object":
		map_view.area_cells = _brush_cells(cell) if mode == "paint" else [cell]
		map_view.area_color = Color(0.6, 0.8, 1.0)
	map_view.queue_redraw()

func _target_tip(c: Dictionary, a: Dictionary, o: Dictionary) -> String:
	var eng: CombatEngine = Session.vengine
	if a.kind == "weapon" or a.has("atk"):
		var atk: Dictionary = a.atk
		var adv = eng.attack_advantage(c, o, atk.get("melee", true), atk)
		var p = eng.hit_chance(int(atk.to_hit), eng.eff_ac(o), adv)
		var dmg = 0.0
		for d in atk.damage:
			dmg += Dice.average(d.dice)
		return "[b]%s[/b] → %s\n%s%s   ·   ~%d damage%s" % [_bb(atk.name), _bb(o.name), _odds("Hit chance", p), _adv_txt(adv), int(dmg), _odds_word(p)] + _light_note(c, o)
	if a.kind == "spell":
		var sp = Data.spell(a.spell)
		var cb = sp.get("combat", null)
		if cb is Dictionary:
			if cb.get("attack", null) != null:
				var adv2 = eng.attack_advantage(c, o, cb.attack == "melee", {"range": int(sp.range)})
				var p2 := eng.hit_chance(int(a.spell_attack), eng.eff_ac(o), adv2)
				return "[b]%s[/b] → %s\n%s%s%s" % [_bb(sp.name), _bb(o.name), _odds("Hit chance", p2), _adv_txt(adv2), _odds_word(p2)] + _light_note(c, o)
			if cb.get("save", null) != null:
				var fail = 1.0 - eng.save_chance(o, cb.save, int(a.dc))
				var how := ""
				if _tips_on():
					how = "\n[color=#a59cb5]It rolls a %s save against your DC %d; on a fail the spell takes full effect.[/color]" % [str(cb.save).to_upper(), int(a.dc)]
				return "[b]%s[/b] → %s\n%s save DC %d  ·  %s%s%s" % [_bb(sp.name), _bb(o.name), str(cb.save).to_upper(), int(a.dc), _odds("fails", fail), _odds_word(fail), how]
		return "[b]%s[/b] → %s" % [_bb(sp.name), _bb(o.name)]
	return "[b]%s[/b] → %s" % [_bb(a.name), _bb(o.name)]

## Why the light changes an attack: the target unseen in the dark (disadvantage), or the attacker unseen by it (advantage).
func _light_note(c: Dictionary, o: Dictionary) -> String:
	var eng: CombatEngine = Session.vengine
	var out := ""
	var why: String = Lighting.dark_reason(eng, c, o)
	if why != "":
		out += "\n[color=#ff9c8f]%s is in %s: you can't see it (disadvantage)[/color]" % [_bb(o.name), why]
	if Lighting.hidden_by_dark(eng, o, c):
		out += "\n[color=#5cc892]It can't see you in the dark (advantage)[/color]"
	if Lighting.sunlit(eng.s) and c.get("tags", {}).has("sunlight_sensitivity"):
		out += "\n[color=#ff9c8f]Sunlight Sensitivity (disadvantage)[/color]"
	return out

## "Hit chance 65%" with the number coloured by how good the odds are.
func _odds(label: String, p: float) -> String:
	return "%s [b][color=%s]%d%%[/color][/b]" % [label, _odds_color(p), int(round(p * 100))]

func _odds_color(p: float) -> String:
	return "#5cc892" if p >= 0.65 else ("#e8b84a" if p >= 0.4 else "#ff7a6a")

## A plain-words reading of the odds for newer players (hidden with tips off).
func _odds_word(p: float) -> String:
	if not _tips_on():
		return ""
	return "\n[color=%s]%s[/color]" % [_odds_color(p), "Good odds" if p >= 0.65 else ("About even" if p >= 0.4 else "Long shot")]

func _adv_txt(adv: int) -> String:
	if adv > 0:
		return "  [color=#5cc892](advantage)[/color]"
	if adv < 0:
		return "  [color=#ff9c8f](disadvantage)[/color]"
	return ""

## Who a creature is, at a glance: side, health and what's affecting it.
func _creature_tip(o: Dictionary) -> String:
	var eng: CombatEngine = Session.vengine
	var mine: Dictionary = eng.C(control_cid)
	var side := "ally" if o.team == "party" else "enemy"
	if not mine.is_empty():
		side = "you" if o.id == mine.id else ("enemy" if eng.hostile(mine, o) else "ally")
	var side_col := "#8fd0ff" if side in ["you", "ally"] else "#ff9c8f"
	var txt := "[b]%s[/b]  [color=%s]%s[/color]" % [_bb(str(o.name)), side_col, side]
	var frac := float(maxi(int(o.hp), 0)) / maxf(1.0, float(o.max_hp))
	var hp_col := "#5cc892" if frac > 0.5 else ("#e8b84a" if frac > 0.25 else "#ff7a6a")
	if o.get("dead", false) or o.get("death", {}).get("dead", false):
		txt += "\n[color=#ff7a6a]Dead[/color]"
	elif Session.is_dm() or o.team == "party":
		txt += "\n[color=%s]HP %d / %d[/color]%s" % [hp_col, maxi(int(o.hp), 0), int(o.max_hp), ("  +%d temp" % int(o.temp_hp)) if int(o.get("temp_hp", 0)) > 0 else ""]
		if o.kind == "pc" and int(o.hp) <= 0:
			txt += "  [color=#ff9c8f]dying ✓%d ✗%d[/color]" % [int(o.death.s), int(o.death.f)]
	else:
		var word := "Unhurt" if frac >= 1.0 else ("Wounded" if frac > 0.5 else ("Bloodied" if frac > 0.25 else ("Near death" if int(o.hp) > 0 else "Down")))
		txt += "\n[color=%s]%s[/color]" % [hp_col, word]
	var conds: PackedStringArray = []
	for e in o.get("effects", []):
		if str(e.get("name", "")) != "":
			conds.append(_bb(str(e.name)))
	if not o.get("conc", {}).is_empty():
		conds.append("concentrating on %s" % _bb(str(o.conc.name)))
	if not conds.is_empty():
		txt += "\n[color=#e0a0ff]%s[/color]" % ", ".join(conds)
	if Session.vstate.in_combat and o.id in Session.vstate.order:
		var cur: Dictionary = eng.current()
		if not cur.is_empty() and cur.id == o.id:
			txt += "\n[color=#ffd166]Taking its turn[/color]"
	return txt

## Escapes BBCode in names and other text that goes into the rich tooltip.
func _bb(s: String) -> String:
	return s.replace("[", "[lb]")

func _show_tip(text: String, border := UIKit.GOLD) -> void:
	tip.text = text
	tip.add_theme_stylebox_override("normal", UIKit.sb(Color(0.03, 0.02, 0.06, 0.88), border, 1, 4, 8))
	tip.visible = true
	tip.reset_size()
	# Beside the pointer, kept on screen.
	var vp := ui.get_viewport_rect().size
	var p := get_viewport().get_mouse_position() + Vector2(18, 18)
	if p.x + tip.size.x > vp.x - 4:
		p.x = get_viewport().get_mouse_position().x - tip.size.x - 12
	if p.y + tip.size.y > vp.y - 4:
		p.y = get_viewport().get_mouse_position().y - tip.size.y - 12
	tip.position = p

# ================================================================ actions & targeting

func _on_action_pressed(a: Dictionary) -> void:
	var c = Session.vengine.C(control_cid)
	if c.is_empty():
		return
	if a.kind == "toggle":
		_send_action(a, {})
		return
	# Choose slot level for leveled spells with several options.
	if a.kind == "spell" and a.slots.size() > 1 and not pending.has("slot_chosen"):
		var items: Array = []
		for L in a.slots:
			items.append([L, "Cast at level %d%s" % [L, "" if L == a.level else "  (upcast)"]])
		UIKit.popup_choice(ui, a.name, items, func(L): _resume_action(a, {"slot": L, "slot_chosen": true}))
		return
	var slot: int = pending.get("slot", a.slots[0] if a.get("slots", []).size() > 0 else 0)
	var opts = {}
	# Damage-type choice (Chromatic Orb, Awakened Spellbook, Dragon's Breath …).
	if a.kind == "spell" and not pending.has("dtype"):
		var types = _dtype_options(c, a, slot)
		if types.size() > 1:
			var items2: Array = []
			for t in types:
				items2.append([t, t.capitalize()])
			UIKit.popup_choice(ui, "Damage type", items2, func(t): _resume_action(a, {"slot": slot, "slot_chosen": true, "dtype": t}))
			return
	if pending.has("dtype"):
		opts.dtype = pending.dtype
	# Command: the one-word command the targets must obey on their next turn.
	if a.get("spell", "") == "command":
		if not pending.has("command"):
			var words: Array = [
				["approach", "Approach: it moves toward you and ends its turn if it gets within 5 ft"],
				["drop", "Drop: it drops what it is holding and ends its turn"],
				["flee", "Flee: it spends its turn moving away from you as fast as it can"],
				["grovel", "Grovel: it falls prone and ends its turn"],
				["halt", "Halt: it doesn't move and takes no actions"]]
			UIKit.popup_choice(ui, "Command (one word)", words, func(w): _resume_action(a, {"slot": slot, "slot_chosen": true, "command": w}))
			return
		opts.command = pending.command
	# Animate Objects: what size of object to bring to life.
	if a.get("spell", "") == "animate_objects":
		if not pending.has("obj_size"):
			var sizes: Array = []
			for sz in ["tiny", "small", "medium", "large", "huge"]:
				var n: int = Session.vengine.animated_object_count(sz, maxi(0, slot - int(a.level)))
				if n > 0:
					var st: Dictionary = CombatantFactory.ANIMATED_OBJECTS[sz]
					sizes.append([sz, "%d %s object%s  (HP %d, AC %d, Slam %+d, %s)" % [n, sz.capitalize(), "" if n == 1 else "s", st.hp, st.ac, st.to_hit, st.dice]])
			UIKit.popup_choice(ui, "Animate which objects?", sizes, func(sz): _resume_action(a, {"slot": slot, "slot_chosen": true, "obj_size": sz}))
			return
		opts.obj_size = pending.obj_size
	# Lay on Hands: the paladin chooses how many points to spend (1 is enough to get a fallen ally up).
	if a.id == "lay_on_hands":
		if not pending.has("loh"):
			var pool: int = Session.vengine.res_left(c, "lay_on_hands")
			var amounts: Array = [[0, "Heal as much as needed (up to %d)" % pool]]
			for n in [1, 5, 10, 15, 20, 30, 40, 50, 75]:
				if n < pool:
					amounts.append([n, "Heal %d HP%s" % [n, "  (get a fallen ally back up)" if n == 1 else ""]])
			if pool >= 5:
				amounts.append([-5, "Neutralize a poison or cure a disease (5 points)"])
			UIKit.popup_choice(ui, "Lay on Hands (%d points left)" % pool, amounts, func(n): _resume_action(a, {"loh": n}))
			return
		if int(pending.loh) < 0:
			opts.cure = true
		elif int(pending.loh) > 0:
			opts.amount = int(pending.loh)
	if a.id == "wild_shape" and not pending.has("form"):
		var forms: Array = []
		for f in a.get("forms", []):
			forms.append([f.id, f.name])
		if forms.is_empty():
			_flash("No beast forms available.")
			return
		UIKit.popup_choice(ui, "Choose a beast form", forms, func(fid): _send_action(a, {"opts": {"form": fid}}))
		return
	if a.id == "eldritch_cannon":
		UIKit.popup_choice(ui, "Cannon type", [["flamethrower", "Flamethrower (15 ft cone, DEX save)"], ["force_ballista", "Force Ballista (ranged attack, push)"], ["protector", "Protector (temp HP to allies)"]], func(k): _send_action(a, {"opts": {"cannon": k}}))
		return
	# Features that ask for one pick first (Knowledge of the Ages: which skill): a.choices [[key, label]...].
	if a.get("choices", []).size() > 0 and str(a.get("choice_key", "")) != "":
		if not pending.has("choice"):
			UIKit.popup_choice(ui, str(a.get("choice_title", a.name)), a.choices, func(k): _resume_action(a, {"choice": k}))
			return
		opts[str(a.choice_key)] = pending.choice
	var area: Dictionary = a.get("area", {})
	if a.target == "self" and (area.is_empty() or area.get("shape", "") == "emanation"):
		_send_action(a, {"slot": slot, "opts": opts, "targets": [c.id]})
		return
	pending = {"action": a, "slot": slot, "opts": opts, "targets": []}
	_set_mode("target")

## Re-enter _on_action_pressed after a popup choice. Only clear the temporary
## choice state if the action didn't move on to targeting (which needs `pending`).
func _resume_action(a: Dictionary, choice: Dictionary) -> void:
	pending = choice
	_on_action_pressed(a)
	if mode != "target":
		pending = {}

func _dtype_options(c: Dictionary, a: Dictionary, slot: int) -> Array:
	var sp = Data.spell(a.spell)
	var cb = sp.get("combat", null)
	if sp.id == "dragons_breath":
		return ["acid", "cold", "fire", "lightning", "poison"]
	# Spells that let the caster pick an element (Protection from Energy, Elemental Weapon, Fire Shield...).
	if cb is Dictionary and cb.get("choose_type", []).size() > 1:
		return cb.choose_type
	if not cb is Dictionary or cb.get("damage", []).is_empty():
		return []
	if sp.id == "chromatic_orb":
		return ["acid", "cold", "fire", "lightning", "poison", "thunder"]
	if c.features.has("awakened_spellbook") and a.get("class", "") == "wizard" and slot > 0 and int(a.get("ritual", 0)) == 0:
		var types: Array = [cb.damage[0].type]
		for e in c.casting:
			if e["class"] != "wizard":
				continue
			# Awakened Spellbook draws on any spell in the book, prepared or not.
			for sid in e.get("spellbook", e.spells):
				var o = Data.spell(sid)
				var oc = o.get("combat", null)
				if int(o.get("level", 0)) == slot and oc is Dictionary:
					for d in oc.get("damage", []):
						if not d.type in types:
							types.append(d.type)
		return types
	return []

func _max_targets(a: Dictionary) -> int:
	var n = int(a.get("max_targets", 1)) + int(a.get("targets_per_slot", 0)) * maxi(0, int(pending.get("slot", 0)) - int(a.get("level", 0)))
	var c = Session.vengine.C(control_cid)
	if str(c.get("toggles", {}).get("metamagic", "")) == "twinned":
		n += 1
	n = maxi(n, _shots(a))
	return maxi(1, n)

## Darts / rays / beams the pending spell fires (0 if it isn't that kind of spell). Each is aimed
## with its own click, so the same creature can be picked more than once.
func _shots(a: Dictionary) -> int:
	if a.get("spell", "") == "":
		return 0
	return Session.vengine.spell_shots(Session.vengine.C(control_cid), a, int(pending.get("slot", 0)))

func _shot_word(a: Dictionary) -> String:
	var cb = Data.spell(a.get("spell", "")).get("combat", {})
	if cb is Dictionary and int(cb.get("darts", 0)) > 0:
		return "darts"
	if cb is Dictionary and cb.get("beams_scale", false):
		return "beams"
	return "rays"

## Whether `c` may turn its beam now: out of combat, on its own turn, or always for the DM.
func _can_aim_light(c: Dictionary) -> bool:
	var eng: CombatEngine = Session.vengine
	if not _can_control(c) or not Lighting.has_beam(c) or c.hp <= 0 or eng.is_incapacitated(c):
		return false
	return not Session.vstate.in_combat or eng.is_turn_of(c) or Session.is_dm()

## Aiming mode for a bullseye lantern: the hovered cell previews the lit cone, a click turns the bearer.
func _start_aim_light() -> void:
	var c = Session.vengine.C(control_cid)
	if c.is_empty() or not Lighting.has_beam(c):
		return
	if not _can_aim_light(c):
		Sfx.play("error", 0.0)
		_flash("%s can aim the light on their turn." % c.name)
		return
	if mode != "":
		_cancel_mode()
	pending = {}
	_set_mode("aim_light")
	_preview_at(_cell_under_mouse())

func _send_action(a: Dictionary, params: Dictionary) -> void:
	Session.request({"type": "action", "cid": control_cid, "aid": a.id, "params": params})
	_cancel_mode()

func _confirm_targets() -> void:
	if mode == "target" and not pending.targets.is_empty():
		_send_action(pending.action, {"targets": pending.targets, "slot": pending.slot, "opts": pending.opts})

func _set_mode(m: String) -> void:
	mode = m
	prompt_box.visible = m != ""
	confirm_btn.visible = false
	match m:
		"target":
			var a: Dictionary = pending.action
			var mx = _max_targets(a)
			pending.max = mx
			var what = "a point" if a.target in ["point", "self_area"] else ("up to %d targets" % mx if mx > 1 else "a target")
			if a.target == "object":
				what = "an object (outlined in gold)"
				mx = 1
				pending.max = 1
			if _shots(a) > 1 and not a.target in ["point", "self_area", "self"]:
				what = "a target for each of %d %s (click a creature again to send it more)" % [mx, _shot_word(a)]
			mode_lbl.text = "%s: choose %s" % [a.name, what]
			confirm_btn.visible = mx > 1
		"paint":
			var what: String = {FOG_REVEAL: "revealed ground (fog of war)", FOG_HIDE: "fog back over explored ground"}.get(paint_value, "")
			if what == "":
				what = ["floor", "wall", "difficult terrain", "water", "pit"][paint_value]
			mode_lbl.text = "Painting %s: drag on the map" % what
		"aim_light":
			mode_lbl.text = "Aim %s's light: click where the beam should shine (free)" % str(Session.vengine.C(control_cid).get("name", ""))
		"spawn":
			mode_lbl.text = "Click cells to toggle player start points"
		"place_monster":
			mode_lbl.text = "Click to place %s" % Data.monster(place_mid).get("name", "")
		"place_object":
			mode_lbl.text = "Click to place: %s%s (click an object to remove it)" % [MapObjects.KINDS[place_obj].name.to_lower(), " (locked)" if place_obj_locked and place_obj == "chest" else ""]
	cancel_btn.text = "✕ Cancel" if m in ["target", "aim_light"] else "✕ Stop"
	_place_prompt.call_deferred()
	_refresh_highlights()

## Right-click or Esc out of a mode (with a sound when backing out of aiming an action).
func _user_cancel() -> void:
	if mode in ["target", "aim_light"]:
		Sfx.play("cancel", 0.0)
	_cancel_mode()

## Number keys 1-9 and 0 press the first ten hotbar buttons in the order they are shown.
func _press_hotkey(slot: int) -> void:
	var buttons: Array = hotbar.get_children().filter(func(n): return n is Button)
	if slot >= buttons.size():
		return
	var b: Button = buttons[slot]
	if b.disabled:
		Sfx.play("error", 0.0)
		var why: String = str(b.get_meta("reason", ""))
		_flash("%s: %s" % [b.get_meta("action_name", "That action"), why if why != "" else "not available right now."])
		return
	if mode != "":
		_cancel_mode()
	b.pressed.emit()

func _cancel_mode() -> void:
	mode = ""
	pending = {}
	prompt_box.visible = false
	confirm_btn.visible = false
	tip.visible = false
	_refresh_highlights()

func _brush_cells(cell: Vector2i) -> Array:
	var out: Array = []
	for dx in brush:
		for dy in brush:
			out.append(cell + Vector2i(dx, dy))
	return out

# ================================================================ input

func _cell_under_mouse() -> Vector2i:
	var p = get_global_mouse_position()
	return Vector2i(floori(p.x / CELL), floori(p.y / CELL))

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom(1.1)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom(1.0 / 1.1)
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			panning = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			if mode != "":
				_user_cancel()
			else:
				panning = true
		elif mb.button_index == MOUSE_BUTTON_RIGHT and not mb.pressed:
			panning = false
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_on_left_click(_cell_under_mouse(), mb.shift_pressed, mb.ctrl_pressed or mb.meta_pressed)
			elif painting:
				painting = false
				_flush_paint()
	elif event is InputEventMouseMotion:
		var mm = event as InputEventMouseMotion
		if panning:
			cam.position -= mm.relative / cam.zoom
		var cell = _cell_under_mouse()
		if painting and mode == "paint":
			for p in _brush_cells(cell):
				if not p in paint_buffer:
					paint_buffer.append(p)
		if cell != map_view.hover or mode == "target":
			_preview_at(cell)
	elif event is InputEventKey and event.pressed and not event.echo:
		if _typing():
			return
		match event.keycode:
			KEY_ESCAPE:
				if mode != "":
					_user_cancel()
				elif Session.is_dm() and selected_cid != "":
					selected_cid = ""
					selected_ids = []
					_refresh_ui()
			KEY_F1:
				if dm_box != null:
					_set_panel("dm", not dm_shown)
			KEY_F2:
				_set_panel("side", not side_shown)
			KEY_F3:
				_map_only(side_shown or (dm_box != null and dm_shown))
			KEY_E:
				if not end_btn.disabled:
					Session.request({"type": "end_turn"})
			KEY_ENTER, KEY_KP_ENTER:
				_confirm_targets()
			KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9, KEY_0:
				# Hotbar shortcuts: the number on each of the first ten buttons, in the order shown.
				var slot: int = 9 if event.keycode == KEY_0 else int(event.keycode - KEY_1)
				_press_hotkey(slot)
			KEY_L:
				if mode == "aim_light":
					_user_cancel()
				else:
					_start_aim_light()
			KEY_DELETE:
				if Session.is_dm() and mode == "":
					_remove_selected()
			KEY_I:
				# Inventory of your character (or the selected party member).
				var want_i: String = control_cid if control_cid != "" else selected_cid
				if want_i != "" and _can_view_sheet(Session.vengine.C(want_i)):
					if is_instance_valid(inv_win) and inv_cid == want_i:
						inv_win.close()
					else:
						_open_inventory(want_i)
			KEY_C:
				# Your own character sheet (or the selected party member's).
				var want: String = control_cid if control_cid != "" else selected_cid
				if want != "" and _can_view_sheet(Session.vengine.C(want)):
					if is_instance_valid(sheet_win) and sheet_cid == want:
						sheet_win.close()
					else:
						_open_sheet(want)
			KEY_H:
				if Session.is_dm() and mode == "" and not _selection().is_empty() and not _selection().any(func(id): return _find(id).kind == "pc"):
					Session.request(_sel_req({"type": "dm_hidden"}))

## True while a text field has the keyboard (so WASD and hotkeys don't fire).
func _typing() -> bool:
	var fo = get_viewport().gui_get_focus_owner()
	if fo is LineEdit or fo is TextEdit or fo is SpinBox:
		return true
	# A dialog such as the monster editor is open: keys belong to it, not the map.
	for n in ui.get_children():
		if n is MonsterEditor or n is MapGeneratorPanel:
			return true
	return false

func _process(delta: float) -> void:
	# The map's hover tip goes away while the pointer is over the HUD.
	if tip.visible and get_viewport().gui_get_hovered_control() != null:
		tip.visible = false
	if _typing():
		return
	var dir = Vector2.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT): dir.x -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT): dir.x += 1
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP): dir.y -= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN): dir.y += 1
	if dir != Vector2.ZERO:
		cam.position += dir * 700.0 * delta / cam.zoom.x

func _zoom(f: float) -> void:
	var before = get_global_mouse_position()
	cam.zoom = (cam.zoom * f).clamp(Vector2.ONE * 0.3, Vector2.ONE * 2.5)
	var after = get_global_mouse_position()
	cam.position += before - after

## A hidden monster (DM only) whose space covers `cell`.
func _hidden_at(cell: Vector2i) -> Dictionary:
	for h in Session.vstate.get("reserve", {}).values():
		if cell in Session.vengine.occupied_cells(h):
			return h
	return {}

func _on_left_click(cell: Vector2i, shift: bool, ctrl := false) -> void:
	var eng: CombatEngine = Session.vengine
	match mode:
		"paint":
			painting = true
			paint_buffer = _brush_cells(cell)
			return
		"spawn":
			Session.request({"type": "dm_spawn", "at": cell})
			return
		"place_monster":
			if eng.in_bounds(cell):
				Session.request({"type": "dm_place_monster", "mid": place_mid, "at": cell, "team": "party" if place_ally else "enemy", "hidden": place_hidden})
			return
		"place_object":
			if eng.in_bounds(cell):
				Session.request({"type": "dm_object", "k": place_obj, "at": cell, "locked": place_obj_locked})
			return
		"target":
			_target_click(cell)
			return
		"aim_light":
			var ac = eng.C(control_cid)
			if not ac.is_empty() and cell != ac.pos:
				Sfx.play("click", 0.0)
				Session.request({"type": "face", "cid": control_cid, "to": cell})
				_cancel_mode()
			return
	var o = _creature_at_pointer(cell)
	if o.is_empty() and Session.is_dm():
		o = _hidden_at(cell)
	var c = eng.C(control_cid)
	if not o.is_empty():
		if ctrl and Session.is_dm():
			# Ctrl+click: add to or take out of the selection.
			if o.id == selected_cid:
				selected_cid = selected_ids.pop_front() if not selected_ids.is_empty() else ""
			elif o.id in selected_ids:
				selected_ids.erase(o.id)
			elif selected_cid == "":
				selected_cid = o.id
			else:
				selected_ids.append(o.id)
			_refresh_ui()
			return
		selected_cid = o.id
		selected_ids = []
		if _can_control(o) and not _is_hidden(o.id) and (not Session.vstate.in_combat or eng.is_turn_of(o)):
			control_cid = o.id
		_refresh_ui()
		return
	# The DM moves a hidden monster by selecting it and clicking an empty cell.
	if Session.is_dm() and _is_hidden(selected_cid) and eng.in_bounds(cell):
		Session.request({"type": "dm_move_hidden", "cid": selected_cid, "to": cell})
		return
	if c.is_empty() or not _can_control(c) or not eng.in_bounds(cell):
		return
	if Session.vstate.in_combat and not eng.is_turn_of(c) and not (Session.is_dm() and (free_move or shift)):
		Sfx.play("error", 0.0)
		_flash("It's not %s's turn." % c.name)
		return
	Session.request({"type": "move", "cid": c.id, "to": cell, "free": free_move or shift})

func _target_click(cell: Vector2i) -> void:
	var eng: CombatEngine = Session.vengine
	var c = eng.C(control_cid)
	var a: Dictionary = pending.action
	if a.target in ["point", "self_area", "self"]:
		_send_action(a, {"cell": cell, "slot": pending.slot, "opts": pending.opts, "targets": []})
		return
	if a.target == "object":
		if not map_view.object_cells.has(cell):
			Sfx.play("error", 0.0)
			_flash("Pick a highlighted object." if not map_view.object_cells.is_empty() else "Nothing within reach to %s." % str(a.name).to_lower())
			return
		Sfx.play("click", 0.0)
		_send_action(a, {"cell": cell, "targets": []})
		return
	var o = _creature_at_pointer(cell)
	if o.is_empty() or not _valid_target(c, a, o):
		Sfx.play("error", 0.0)
		_flash("Not a valid target.")
		return
	var shots: int = _shots(a)
	if shots <= 1 and o.id in pending.targets:
		Sfx.play("error", 0.0)
		_flash("%s is already chosen." % o.name)
		return
	Sfx.play("click", 0.0)
	pending.targets.append(o.id)
	var mx: int = pending.get("max", 1)
	if pending.targets.size() >= mx:
		_confirm_targets()
	elif shots > 1:
		var counts = {}
		for tid in pending.targets:
			counts[tid] = int(counts.get(tid, 0)) + 1
		var parts: Array = []
		for tid in counts:
			parts.append("%s ×%d" % [eng.C(tid).get("name", "?"), counts[tid]])
		mode_lbl.text = "%s: %d / %d %s aimed (%s). Click more, or Confirm to spread the rest" % [a.name, pending.targets.size(), mx, _shot_word(a), ", ".join(parts)]
	else:
		mode_lbl.text = "%s: %d / %d targets chosen. Click more, or Confirm" % [a.name, pending.targets.size(), mx]
	_place_prompt.call_deferred()

func _flush_paint() -> void:
	if paint_buffer.is_empty():
		return
	if paint_value in [FOG_REVEAL, FOG_HIDE]:
		Session.request({"type": "dm_fog_paint", "cells": paint_buffer.duplicate(), "reveal": paint_value == FOG_REVEAL})
	else:
		Session.request({"type": "dm_cells", "cells": paint_buffer.duplicate(), "value": paint_value})
	paint_buffer = []

# ================================================================ misc

func _center_on(cid: String) -> void:
	var c = Session.vengine.C(cid)
	if not c.is_empty() and _seen(c):
		var tw = create_tween()
		tw.tween_property(cam, "position", (Vector2(c.pos) + Vector2(0.5, 0.5)) * CELL + Vector2(180, 60) / cam.zoom, 0.3)

func _show_banner(text: String) -> void:
	banner.text = text
	var tw = create_tween()
	tw.tween_property(banner, "modulate:a", 1.0, 0.25)
	tw.tween_interval(1.3)
	tw.tween_property(banner, "modulate:a", 0.0, 0.6)

func _flash(text: String) -> void:
	log_rt.append_text("\n[color=#a59cb5][i]%s[/i][/color]" % text)

func _leave() -> void:
	Session.leave()
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")

func _on_session_ended(reason: String) -> void:
	if _ending:
		return
	_ending = true
	Session.last_end_reason = reason
	_flash(reason)
	await get_tree().create_timer(1.5).timeout
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")

# ================================================================ inventory, shop and loot

## Party members a character can hand things to.
func _give_targets(cid: String) -> Array:
	var out: Array = []
	for o in Session.vengine.all_combatants():
		if o.kind == "pc" and o.id != cid and o.team == "party" and Session.sheets.has(o.id) and not o.get("dead", false):
			out.append([str(o.id), str(o.name)])
	return out

func _gear_key(cid: String) -> int:
	var c: Dictionary = Session.vengine.C(cid)
	return hash([c.get("inventory", []), c.get("coins", {}), c.get("scores", {}), Session.state.get("encumbrance", ""), Session.shop(), _give_targets(cid), _stash_targets(cid)])

## A character's inventory window (read-only for party members who don't control it).
func _open_inventory(cid: String) -> DialogPanel:
	var c: Dictionary = Session.vengine.C(cid)
	if not _can_view_sheet(c):
		_flash("You can only look in the packs of party members.")
		return null
	if is_instance_valid(inv_win):
		inv_win.close()
	inv_cid = cid
	var mine := _can_control(c)
	inv_win = DialogPanel.new("Inventory — %s" % c.name, Vector2(660, 660))
	var note := "Drawing a weapon is your free object interaction; a shield takes an action. Armor and attunement wait until after the fight." if Session.vstate.in_combat else ""
	inv_panel = InventoryPanel.new(func(): return Session.vengine.C(inv_cid), _inv_opts(cid, mine, note))
	_wire_inventory(inv_panel, func(): return inv_cid)
	var sc = UIKit.scroll(inv_panel)
	UIKit.expand(sc, true, true)
	inv_win.body.add_child(sc)
	_inv_key = _gear_key(cid)
	ui.add_child(inv_win)
	return inv_win

## Options for an InventoryPanel showing character `cid` in the game (the 🎒 window and the sheet's tab).
func _inv_opts(cid: String, mine: bool, note := "") -> Dictionary:
	return {"editable": mine, "in_game": true, "free": false, "give_to": func(): return _give_targets(cid),
		"stash_to": func(): return _stash_targets(cid) if mine else [],
		"variant": str(Session.state.get("encumbrance", "")) == "variant", "note": note}

## Send what an InventoryPanel asks for to the server, for the character `cid_fn` returns.
func _wire_inventory(p: InventoryPanel, cid_fn: Callable) -> void:
	p.op_requested.connect(func(op: Dictionary):
		var r: Dictionary = op.duplicate()
		# "Store in the chest" from the ⋯ menu goes to the storage chest, not the inventory op.
		if r.has("stash"):
			r.obj = r.stash
			r.erase("stash")
			r.op = "put"
			r.type = "stash"
		else:
			r.type = "inv"
		r.cid = cid_fn.call()
		Session.request(r))
	p.give_requested.connect(func(to: String, uid: String, qty: int, coins: Dictionary):
		var r := {"type": "inv_give", "cid": cid_fn.call(), "to": to}
		if coins.is_empty():
			r.uid = uid
			r.qty = qty
		else:
			r.coins = coins
		Session.request(r))

## Storage chests character `cid` can reach, as [[object id, name]].
func _stash_targets(cid: String) -> Array:
	var c: Dictionary = Session.vengine.C(cid)
	if c.is_empty() or c.kind != "pc":
		return []
	return MapObjects.storage_near(Session.vengine, c).map(func(o): return [str(o.id), MapObjects.name_of(o).to_lower()])

func _stash_key_of() -> int:
	var o := MapObjects.by_id(Session.vstate, stash_obj)
	return hash([_gear_key(stash_cid), o.get("store", {}), Session.vstate.in_combat])

## A storage chest beside one of your characters: store things in it and take them back.
func _open_stash(cid: String, oid: String) -> DialogPanel:
	var c: Dictionary = Session.vengine.C(cid)
	if not _can_control(c) or MapObjects.by_id(Session.vstate, oid).is_empty():
		return null
	if is_instance_valid(stash_win):
		stash_win.close()
	stash_cid = cid
	stash_obj = oid
	stash_win = DialogPanel.new("📦 %s — %s" % [MapObjects.name_of(MapObjects.by_id(Session.vstate, oid)), c.name], Vector2(900, 660))
	stash_panel = StoragePanel.new(func(): return Session.vengine.C(stash_cid), func(): return MapObjects.by_id(Session.vstate, stash_obj))
	stash_panel.request_made.connect(func(r: Dictionary):
		var q: Dictionary = r.duplicate()
		q.type = "stash"
		q.cid = stash_cid
		q.obj = stash_obj
		Session.request(q))
	var sc = UIKit.scroll(stash_panel)
	UIKit.expand(sc, true, true)
	stash_win.body.add_child(sc)
	_stash_key = _stash_key_of()
	ui.add_child(stash_win)
	return stash_win

## What the crafting window shows: the character's gear and sheet, and every party member's projects.
func _craft_key_of() -> int:
	var projs: Array = []
	for id in Session.sheets:
		projs.append([Session.sheets[id].get("crafting", []), Session.sheets[id].get("downtime", 0)])
	var cc: Dictionary = Session.vengine.C(craft_cid)
	return hash([_gear_key(craft_cid), cc.get("tools", []), projs, Session.vstate.in_combat, cc.get("slots_used", []), cc.get("pact_used", 0),
		Session.state.get("fabricate_free", false)])

## Downtime crafting for one of your characters (PHB p.187): projects, helping the party, starting new ones.
func _open_crafting(cid: String) -> DialogPanel:
	var c: Dictionary = Session.vengine.C(cid)
	if not _can_control(c) or c.get("kind", "") != "pc" or not Session.sheets.has(cid):
		return null
	if is_instance_valid(craft_win):
		craft_win.close()
	craft_cid = cid
	craft_win = DialogPanel.new("🔨 Crafting — %s" % c.name, Vector2(820, 660))
	craft_panel = CraftingPanel.new(func(): return Session.engine.C(craft_cid), func(): return Session.sheets.get(craft_cid, {}), func():
		var out: Array = []
		for o in Session.engine.all_combatants():
			if o.get("kind", "") == "pc" and str(o.id) != craft_cid and Session.sheets.has(o.id):
				out.append([o, Session.sheets[o.id]])
		return out)
	craft_panel.request_made.connect(func(r: Dictionary):
		var q: Dictionary = r.duplicate()
		q.cid = craft_cid
		Session.request(q))
	var sc = UIKit.scroll(craft_panel)
	UIKit.expand(sc, true, true)
	craft_win.body.add_child(sc)
	_craft_key = _craft_key_of()
	ui.add_child(craft_win)
	return craft_win

## The DM's open shop, for one of your characters.
func _open_shop(cid: String) -> DialogPanel:
	var c: Dictionary = Session.vengine.C(cid)
	if not _can_control(c) or Session.shop().is_empty():
		return null
	if is_instance_valid(shop_win):
		shop_win.close()
	shop_cid = cid
	shop_win = DialogPanel.new("🛒 %s — %s" % [str(Session.shop().get("name", "Shop")), c.name], Vector2(720, 660))
	shop_panel = ShopPanel.new(func(): return Session.vengine.C(shop_cid), func(): return Session.shop())
	shop_panel.op_requested.connect(func(op: Dictionary):
		var r: Dictionary = op.duplicate()
		r.type = "inv"
		r.cid = shop_cid
		Session.request(r))
	var sc = UIKit.scroll(shop_panel)
	UIKit.expand(sc, true, true)
	shop_win.body.add_child(sc)
	_shop_key = _gear_key(cid)
	ui.add_child(shop_win)
	return shop_win

## Keep open inventory and shop windows in step with the game (only rebuilt when something changed).
func _refresh_gear_windows() -> void:
	if is_instance_valid(inv_win):
		if Session.vengine.C(inv_cid).is_empty():
			inv_win.close()
		elif _gear_key(inv_cid) != _inv_key:
			_inv_key = _gear_key(inv_cid)
			inv_panel.opts.variant = str(Session.state.get("encumbrance", "")) == "variant"
			inv_panel.refresh()
	if is_instance_valid(shop_win):
		if Session.vengine.C(shop_cid).is_empty():
			shop_win.close()
		elif _gear_key(shop_cid) != _shop_key:
			_shop_key = _gear_key(shop_cid)
			shop_panel.refresh()
	if is_instance_valid(stash_win):
		var sc: Dictionary = Session.vengine.C(stash_cid)
		var so := MapObjects.by_id(Session.vstate, stash_obj)
		# Walked away (or the chest is gone): the window closes. The DM can reach any chest.
		if sc.is_empty() or so.is_empty() or not MapObjects.is_storage(so) or (not Session.is_dm() and not MapObjects._in_reach(Session.vengine, sc, so, 5)):
			stash_win.close()
		elif _stash_key_of() != _stash_key:
			_stash_key = _stash_key_of()
			stash_panel.refresh()
	if is_instance_valid(craft_win):
		if Session.vengine.C(craft_cid).is_empty() or not Session.sheets.has(craft_cid):
			craft_win.close()
		elif _craft_key_of() != _craft_key:
			_craft_key = _craft_key_of()
			craft_panel.refresh()
	if is_instance_valid(sheet_win) and sheet_win.inv_panel != null and is_instance_valid(sheet_win.inv_panel) and Session.vengine.C(sheet_cid).size() > 0:
		var k := _gear_key(sheet_cid)
		if k != _sheet_inv_key:
			_sheet_inv_key = k
			sheet_win.inv_panel.opts.variant = str(Session.state.get("encumbrance", "")) == "variant"
			sheet_win.inv_panel.refresh()
	if is_instance_valid(loot_status):
		var sh: Dictionary = Session.shop()
		loot_status.text = ("Open: %s (%d items, %d limited)" % [str(sh.name), sh.get("stock", []).size(), sh.get("qty", {}).size()]) if not sh.is_empty() else "No shop open."

## The DM's Loot tab: open a shop, choose the encumbrance rule, hand out coins and items.
func _build_loot(ltab: VBoxContainer) -> void:
	var lv := UIKit.section(ltab, "Shop", "dm.loot.shop", true, "Open a shop the players can buy from and sell to")
	var kinds: Array = []
	for k in Inventory.SHOPS:
		kinds.append([k, str(Inventory.SHOPS[k].name)])
	var ko = UIKit.option(kinds, loot_shop.kind, func(v): loot_shop.kind = str(v))
	ko.fit_to_longest_item = false
	ko.tooltip_text = "General store: gear, food, light, rope, tools, packs. Blacksmith: weapons, armor, shields, ammunition. Alchemist: potions of healing, acid, alchemist's fire, antitoxin, holy water. Magic shop: magic items up to the rarity below. Grand bazaar: everything in the Player's Handbook."
	lv.add_child(ko)
	lv.add_child(UIKit.line(str(loot_shop.name), "Shop name (optional)", func(t): loot_shop.name = str(t)))
	var pr = UIKit.hbox(4)
	var mk = UIKit.spin(10, 1000, int(loot_shop.markup), func(v): loot_shop.markup = int(v), 5)
	mk.prefix = "Prices"
	mk.suffix = "%"
	mk.tooltip_text = "Prices as a share of the Player's Handbook list price (100% = list price)."
	UIKit.expand(mk)
	pr.add_child(mk)
	var bb = UIKit.spin(0, 100, int(loot_shop.buyback), func(v): loot_shop.buyback = int(v), 5)
	bb.prefix = "Buys at"
	bb.suffix = "%"
	bb.tooltip_text = "What the shop pays for gear the players sell, as a share of its list price (PHB p.144: half)."
	UIKit.expand(bb)
	pr.add_child(bb)
	lv.add_child(pr)
	var rar: Array = []
	for r in Inventory.RARITIES:
		rar.append([r, "Magic up to %s" % r.replace("_", " ")])
	var mr = UIKit.hbox(4)
	var ro = UIKit.option(rar, loot_shop.magic_max, func(v): loot_shop.magic_max = str(v))
	ro.tooltip_text = "For a magic shop: the rarest items it sells."
	ro.fit_to_longest_item = false
	UIKit.expand(ro)
	mr.add_child(ro)
	var mb = UIKit.spin(0, 100, int(loot_shop.magic_buyback), func(v): loot_shop.magic_buyback = int(v), 5)
	mb.prefix = "Magic at"
	mb.suffix = "%"
	mb.tooltip_text = "What the shop pays for magic items the players sell, as a share of the list price (default 25%: magic is hard to sell). Gems and art objects always fetch their full value."
	mr.add_child(mb)
	lv.add_child(mr)
	var sr = UIKit.hbox(4)
	sr.add_child(UIKit.expand(UIKit.btn("Open / update", func():
		var r: Dictionary = loot_shop.duplicate()
		r.type = "dm_shop"
		r.open = true
		Session.request(r), "Open the shop (or change it). Players get a 🛒 button under their portrait, outside combat.")))
	sr.add_child(UIKit.expand(UIKit.btn("Close", func(): Session.request({"type": "dm_shop", "open": false}))))
	lv.add_child(sr)
	loot_status = UIKit.lbl("", 13, UIKit.MUTED)
	loot_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lv.add_child(loot_status)
	# The open shop's shelves: add anything (in a limited number, or as many as wanted) or take it off sale.
	lv = UIKit.section(ltab, "Shop stock", "dm.loot.stock", false, "Put particular items on the open shop's shelves, or take them off")
	stock_picker = ItemPicker.new("magic", false)
	lv.add_child(stock_picker)
	var skr = UIKit.hbox(4)
	var sq = UIKit.spin(0, 9999, stock_qty, func(v): stock_qty = int(v))
	sq.prefix = "Only"
	sq.tooltip_text = "How many the shop has (0 = as many as anyone wants). Each one bought comes off the shelf; at 0 left it's gone."
	skr.add_child(sq)
	skr.add_child(UIKit.expand(UIKit.btn("Stock it", func():
		var r: Dictionary = stock_picker.current()
		Session.request({"type": "dm_shop_stock", "op": "add", "id": str(r.id), "qty": stock_qty}), "Put the item on sale in the open shop (or change how many it has).")))
	skr.add_child(UIKit.expand(UIKit.btn("Remove", func():
		Session.request({"type": "dm_shop_stock", "op": "remove", "id": str(stock_picker.current().id)}), "Take the item off sale.")))
	lv.add_child(skr)
	# Give treasure first: it's what the DM reaches for mid-game; the house rules below rarely change.
	lv = UIKit.section(ltab, "Give treasure", "dm.loot.give", true)
	lv.add_child(UIKit.lbl("To the selected characters (none selected: the whole party)", 12, UIKit.MUTED))
	var cr = UIKit.hbox(4)
	var cs = UIKit.spin(1, 1000000, loot_coins, func(v): loot_coins = int(v))
	UIKit.expand(cs)
	cr.add_child(cs)
	var copts: Array = []
	for k in Inventory.COINS:
		copts.append([k, k])
	cr.add_child(UIKit.option(copts, loot_coin, func(v): loot_coin = str(v)))
	cr.add_child(UIKit.btn("Give coins", func(): Session.request(_pc_req({"type": "dm_give", "coins": {loot_coin: loot_coins}})), "Each chosen character gets this many coins."))
	lv.add_child(cr)
	lv.add_child(UIKit.btn("⚖ Split coins evenly", func(): Session.request(_pc_req({"type": "dm_split_coins"})),
		"Pool the coins of the chosen characters (none chosen: the whole party) and share them out evenly, coin by coin. Odd coins go one each around the party."))
	loot_picker = ItemPicker.new("magic")
	lv.add_child(loot_picker)
	lv.add_child(UIKit.btn("Give item", func():
		var r: Dictionary = loot_picker.current()
		r.type = "dm_give"
		Session.request(_pc_req(r)), "Each chosen character gets the item (a magic weapon or armor is made from the base you pick)."))
	lv = UIKit.section(ltab, "House rules", "dm.loot.rules", false, "Encumbrance, attunement and which monsters carry treasure")
	lv.add_child(UIKit.lbl("Encumbrance", 13, UIKit.MUTED))
	var eo = UIKit.option([["standard", "Standard (only over 15 × STR)"], ["variant", "Variant (5× / 10× STR slow you)"]],
		str(Session.state.get("encumbrance", "standard")), func(v): Session.request({"type": "dm_encumbrance", "mode": str(v)}))
	eo.fit_to_longest_item = false
	eo.tooltip_text = "PHB p.176. Standard: carry up to Strength × 15 lb; more than that and you can only push or drag it at 5 ft. Variant: over 5 × STR, speed -10 ft; over 10 × STR, speed -20 ft and disadvantage on STR, DEX and CON ability checks, attacks and saves."
	lv.add_child(eo)
	var ac := UIKit.check("Players attune without a rest", bool(Session.state.get("attune_free", false)), func(on): Session.request({"type": "dm_attune_free", "on": on}))
	ac.tooltip_text = "DMG p.136-138: attuning to a magic item, or ending an attunement, takes a short rest focused on it, so a player's change waits for the next short or long rest (one item per rest). Tick this to let it happen at once. You can always attune a character yourself from their inventory."
	lv.add_child(ac)
	lv.add_child(UIKit.lbl("Treasure on slain monsters", 13, UIKit.MUTED))
	var to = UIKit.option(Inventory.TREASURE_MODES, str(Session.state.get("treasure", "mindless")), func(v): Session.request({"type": "dm_treasure", "mode": str(v)}))
	to.fit_to_longest_item = false
	to.tooltip_text = "Search Body on a slain monster rolls DMG individual treasure for its challenge rating (coins). Choose which monsters carry a purse in your game."
	lv.add_child(to)

# ================================================================ scenes
# The DM's Scenes tab (the scene book: Session "scenes") and the 🗺 Places window, where everyone looks at
# the places they may see (the DM: every scene, monsters and start points included).

func _build_scenes(v: VBoxContainer) -> void:
	var stab: VBoxContainer = v
	var about := UIKit.section(stab, "How scenes work", "dm.scenes.about", false)
	var about_txt := UIKit.rich("[color=#a59cb5]Prepare several maps for this game and move the party from one to the next. A scene keeps its monsters, chests and explored ground while the party is away. Players see only the scenes you show them. ✏ Edit backstage lets you work on any other scene without the players seeing it.[/color]")
	about_txt.add_theme_font_size_override("normal_font_size", 12)
	about_txt.selection_enabled = false
	about.add_child(about_txt)
	v = UIKit.section(stab, "Scene book", "dm.scenes.book", true)
	scenes_list = ItemList.new()
	scenes_list.custom_minimum_size = Vector2(0, 150)
	scenes_list.item_selected.connect(func(i):
		scene_sel = str(scenes_list.get_item_metadata(i))
		_scene_sig = ""
		_refresh_scenes())
	scenes_list.item_activated.connect(func(i): _open_places(str(scenes_list.get_item_metadata(i))))
	v.add_child(scenes_list)
	scene_box = UIKit.vbox(6)
	v.add_child(scene_box)
	scene_name_edit = UIKit.line("", "Scene name")
	scene_name_edit.tooltip_text = "Rename: type and press Enter"
	var send_name := func():
		var t := scene_name_edit.text.strip_edges()
		if t != "" and scene_sel != "" and t != str(_scene_row(scene_sel).get("name", "")):
			Session.request({"type": "dm_scene_set", "id": scene_sel, "name": t})
	scene_name_edit.text_submitted.connect(func(_t): send_name.call())
	scene_name_edit.focus_exited.connect(send_name)
	scene_box.add_child(scene_name_edit)
	scene_shown_chk = UIKit.check("Players can see this scene (🗺 Places)", false, func(p): Session.request({"type": "dm_scene_set", "id": scene_sel, "shown": p}))
	scene_shown_chk.tooltip_text = "Shown scenes are listed in the players' 🗺 Places window, where they can look at the ground they've explored there (never the monsters). Hidden scenes stay secret, names included."
	scene_box.add_child(scene_shown_chk)
	scene_light_opt = UIKit.option([["bright", "Bright light"], ["daylight", "Daylight (sunlight)"], ["dim", "Dim light"], ["dark", "Darkness"]], "bright",
		func(id): Session.request({"type": "dm_scene_set", "id": scene_sel, "light": id}))
	scene_light_opt.fit_to_longest_item = false
	scene_light_opt.tooltip_text = "This scene's light (the same as Lighting on the Map tab once the party is there)."
	scene_box.add_child(scene_light_opt)
	scene_fog_opt = UIKit.option(Fog.PRESET_CHOICES + [["custom", "Custom (set on the Map tab)"]], Fog.DEFAULT_PRESET,
		func(id):
			if id != "custom":
				Session.request({"type": "dm_scene_set", "id": scene_sel, "fog": id}))
	scene_fog_opt.fit_to_longest_item = false
	scene_fog_opt.tooltip_text = "This scene's fog of war, set before the party arrives so nothing is revealed by accident.\n" + Fog.PRESET_TIP
	scene_box.add_child(scene_fog_opt)
	scene_go_btn = UIKit.btn("➜ Move the party here", func(): Session.request({"type": "dm_scene_go", "id": scene_sel}),
		"Load this scene for everyone. The party's characters (with their familiars and summons) go to its start points; the scene they leave is kept as it is, ready for their return. Ends any fight.")
	scene_go_btn.add_theme_color_override("font_color", UIKit.GOLD)
	scene_box.add_child(scene_go_btn)
	scene_edit_btn = UIKit.btn("✏ Edit backstage", func():
		Session.request({"type": "dm_scene_edit", "id": "" if _scene_row(scene_sel).get("editing", false) else scene_sel}),
		"Open this scene on your screen only and work on it while the party plays on: paint terrain, place or hide monsters, set chests, fog and light, or load a generated map into it. The players see nothing of it until you move them there.")
	scene_box.add_child(scene_edit_btn)
	var r2 = UIKit.hbox(4)
	r2.add_child(UIKit.expand(UIKit.btn("👁 Preview", func(): _open_places(scene_sel), "Look at this scene yourself: terrain, start points and monsters")))
	scene_show_btn = UIKit.btn("📣 Show players", func(): Session.request({"type": "dm_scene_show", "id": scene_sel}),
		"Open this scene on every player's screen, like a handout: fog of war applies and monsters never show. Set its fog to Light or Off to show the whole map.")
	r2.add_child(UIKit.expand(scene_show_btn))
	scene_box.add_child(r2)
	var r3 = UIKit.hbox(4)
	r3.add_child(UIKit.expand(UIKit.btn("▲", func(): Session.request({"type": "dm_scene_move", "id": scene_sel, "dir": -1}), "Move up the list")))
	r3.add_child(UIKit.expand(UIKit.btn("▼", func(): Session.request({"type": "dm_scene_move", "id": scene_sel, "dir": 1}), "Move down the list")))
	scene_rm_btn = UIKit.btn("Remove", func(): Session.request({"type": "dm_scene_remove", "id": scene_sel}), "Take this scene out of the game (the party can't be in it)")
	r3.add_child(UIKit.expand(scene_rm_btn))
	scene_box.add_child(r3)
	scene_info = UIKit.lbl("", 12, UIKit.MUTED)
	scene_box.add_child(scene_info)
	# Adding scenes.
	v = UIKit.section(stab, "Add a scene", "dm.scenes.add", true)
	var gb = UIKit.btn("🗺 Generate a map…", _open_map_generator, "Open the map generator and use \"＋ Add as scene\" (light and fog of war are on its Environment tab)")
	v.add_child(gb)
	var sr = UIKit.hbox(4)
	scene_maps_pick = OptionButton.new()
	scene_maps_pick.fit_to_longest_item = false
	UIKit.expand(scene_maps_pick)
	sr.add_child(scene_maps_pick)
	sr.add_child(UIKit.btn("＋ Add", func():
		if scene_maps_pick.selected < 0 or str(scene_maps_pick.get_item_metadata(scene_maps_pick.selected)) == "":
			return
		var m = CharacterStore.load_map(str(scene_maps_pick.get_item_metadata(scene_maps_pick.selected)))
		if m.is_empty():
			_flash("That map could not be read.")
			return
		Session.request({"type": "dm_scene_add", "map": m}), "Add a saved map as a scene (maps saved without fog of war get heavy fog)"))
	v.add_child(sr)
	var br = UIKit.hbox(4)
	br.add_child(UIKit.expand(UIKit.btn("＋ Copy of this map", func(): Session.request({"type": "dm_scene_copy"}), "A new scene from the map the party is on, as it is now")))
	br.add_child(UIKit.expand(UIKit.btn("＋ Blank", func(): Session.request({"type": "dm_scene_blank", "edit": true}), "An empty floor the size of the current map, with heavy fog. It opens backstage, so you can paint it while the party plays on.")))
	v.add_child(br)
	scene_import_row = UIKit.hbox(4)
	scene_import_pick = OptionButton.new()
	scene_import_pick.fit_to_longest_item = false
	UIKit.expand(scene_import_pick)
	scene_import_row.add_child(scene_import_pick)
	scene_import_row.add_child(UIKit.btn("Import", func():
		if scene_import_pick.selected >= 0:
			Session.request({"type": "dm_scene_import", "game": str(scene_import_pick.get_item_metadata(scene_import_pick.selected))}),
		"Copy every scene of another game into this one, as fresh maps"))
	v.add_child(UIKit.lbl("Scenes from another game:", 12, UIKit.MUTED))
	v.add_child(scene_import_row)
	scene_save_note = UIKit.lbl("", 12, UIKit.MUTED)
	v.add_child(scene_save_note)
	_fill_scene_imports()
	_fill_maps(map_pick.get_item_metadata(map_pick.selected) if map_pick and map_pick.selected >= 0 else "")
	_refresh_scenes()

## Other games' scene books, for Import.
func _fill_scene_imports() -> void:
	if scene_import_pick == null:
		return
	scene_import_pick.clear()
	var mine: String = Session.campaign_name.validate_filename()
	for g in CharacterStore.list_campaigns():
		if g != mine:
			scene_import_pick.add_item(g)
			scene_import_pick.set_item_metadata(scene_import_pick.item_count - 1, g)
	scene_import_pick.disabled = scene_import_pick.item_count == 0
	if scene_import_pick.item_count == 0:
		scene_import_pick.add_item("(no other games)")
		scene_import_pick.set_item_metadata(0, "")

func _scene_row(id: String) -> Dictionary:
	for r in Session.scene_rows():
		if r.id == id:
			return r
	return {}

static func _scene_line(r: Dictionary) -> String:
	return "%s%s%s%s" % ["📍 " if r.active else "", "✏ " if r.get("editing", false) else "", r.name, "" if r.shown or r.active else "   (hidden)"]

## Keep the Scenes tab in step with the scene book (rebuilt only when something changed).
func _refresh_scenes() -> void:
	if scenes_list == null or not Session.is_server():
		return
	var rows: Array = Session.scene_rows()
	var sig := str(rows) + "|" + scene_sel + "|" + str(Session.state.in_combat)
	if sig == _scene_sig:
		return
	_scene_sig = sig
	if _scene_row(scene_sel).is_empty():
		scene_sel = Session.active_scene
	scenes_list.clear()
	for r in rows:
		var i := scenes_list.add_item(_scene_line(r))
		scenes_list.set_item_metadata(i, r.id)
		var fog_id := Fog.preset_of(r.fog)
		scenes_list.set_item_tooltip(i, "%d × %d squares · %s · %s fog of war%s%s" % [r.w, r.h, Lighting.LABELS.get(r.light, r.light), fog_id.capitalize(),
			"\nThe party is here." if r.active else "", "" if r.active or r.visited else "\nNot visited yet."])
		if not r.shown and not r.active:
			scenes_list.set_item_custom_fg_color(i, UIKit.MUTED)
		if r.id == scene_sel:
			scenes_list.select(i)
	var row := _scene_row(scene_sel)
	scene_box.visible = not row.is_empty()
	if rows.is_empty():
		var i := scenes_list.add_item("Only this map so far. Add a scene below.")
		scenes_list.set_item_metadata(i, "")
		scenes_list.set_item_disabled(i, true)
	if scene_save_note:
		scene_save_note.text = ("Saved automatically with the game \"%s\": host it again under that name to carry on." % Session.campaign_name) if Session.campaign_name != "" \
			else "A solo game keeps its scenes until you leave. Host a game to have them saved under its name."
	if row.is_empty():
		return
	if not scene_name_edit.has_focus():
		scene_name_edit.text = str(row.name)
	scene_shown_chk.set_pressed_no_signal(row.shown or row.active)
	scene_shown_chk.disabled = row.active
	for i in scene_light_opt.item_count:
		if str(scene_light_opt.get_item_metadata(i)) == str(row.light):
			scene_light_opt.select(i)
	var fid := Fog.preset_of(row.fog)
	for i in scene_fog_opt.item_count:
		if str(scene_fog_opt.get_item_metadata(i)) == fid:
			scene_fog_opt.select(i)
	scene_go_btn.disabled = row.active
	scene_go_btn.text = "📍 The party is here" if row.active else "➜ Move the party here"
	scene_edit_btn.disabled = row.active
	scene_edit_btn.text = "↩ Stop editing (back to the party)" if row.get("editing", false) else "✏ Edit backstage"
	scene_rm_btn.disabled = row.active
	var bits: Array = ["%d × %d squares" % [row.w, row.h]]
	if not row.active:
		bits.append("visited before: it is as the party left it" if row.visited else "not visited yet")
		if row.get("editing", false):
			bits.append("on your screen now, players can't see it")
		if Session.state.in_combat:
			bits.append("moving ends the fight")
	scene_info.text = " · ".join(bits)

# ---------------------------------------------------------------- the Places window

## The scenes this screen may look at: every scene for the DM, the shown ones (and the current) for players.
func _places() -> Array:
	if Session.is_server() and Session.is_dm():
		return Session.scene_rows()
	return Session.vstate.get("scene_list", [])

func _open_places(pick := "") -> void:
	if not is_instance_valid(places_win) or places_win.is_queued_for_deletion():
		places_win = DialogPanel.new("🗺 Places", Vector2(1000, 680))
		var body = UIKit.hbox(10)
		UIKit.expand(body, true, true)
		places_win.body.add_child(body)
		places_list = ItemList.new()
		places_list.custom_minimum_size = Vector2(230, 0)
		places_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
		places_list.item_selected.connect(func(i):
			var id := str(places_list.get_item_metadata(i))
			if id != "":
				places_want = id
				Session.request_scene_view(id))
		body.add_child(places_list)
		var right = UIKit.vbox(6)
		UIKit.expand(right, true, true)
		body.add_child(right)
		places_preview = MapGeneratorPanel.MapPreview.new()
		UIKit.expand(places_preview, true, true)
		places_preview.custom_minimum_size = Vector2(0, 300)
		var pp = UIKit.panel(places_preview, Color("#0b0910"))
		pp.size_flags_vertical = Control.SIZE_EXPAND_FILL
		right.add_child(pp)
		places_note = UIKit.lbl("", 13, UIKit.MUTED)
		places_note.autowrap_mode = TextServer.AUTOWRAP_WORD
		right.add_child(places_note)
		ui.add_child(places_win)
	_fill_places_list(pick)

func _fill_places_list(pick := "") -> void:
	if not is_instance_valid(places_win) or places_win.is_queued_for_deletion():
		return
	var rows := _places()
	if pick == "":
		pick = places_want
	if pick == "" or not rows.any(func(r): return r.id == pick):
		for r in rows:
			if r.get("active", false):
				pick = r.id
	places_list.clear()
	for r in rows:
		var i := places_list.add_item(_scene_line({"active": r.get("active", false), "name": r.name, "shown": r.get("shown", true)}))
		places_list.set_item_metadata(i, r.id)
		if r.id == pick:
			places_list.select(i)
	if rows.is_empty():
		places_preview.set_map({})
		places_note.text = "No places yet: the DM hasn't shown the party any."
		return
	if pick != "" and pick != str(places_preview.map.get("id", "")):
		places_want = pick
		Session.request_scene_view(pick)

## A scene picture arrived (asked for, or put on screen by the DM).
func _on_scene_view(view: Dictionary, shown: bool) -> void:
	if shown:
		places_want = str(view.id)
		_open_places(str(view.id))
		_show_banner("🗺 " + str(view.name))
	elif not is_instance_valid(places_win) or places_win.is_queued_for_deletion() or str(view.id) != places_want:
		return
	places_win.title_lbl.text = "🗺 " + str(view.name)
	places_preview.set_map(view)
	var notes: Array = []
	if view.get("active", false):
		notes.append("The party is here.")
	if view.has("explored"):
		var any := false
		for b in view.explored:
			if b != 0:
				any = true
				break
		notes.append("Only the ground the party has explored is shown." if any else "The party hasn't explored any of this place yet.")
	if shown:
		notes.push_front("The DM is showing you this map.")
	if Session.is_dm() and not shown:
		notes.append("Your view: start points in blue, monsters in red (outlined: hidden). Players never see monsters here.")
	places_note.text = " ".join(notes)

# ---------------------------------------------------------------- the Restcasting window
# While a rest waits for the DM to finish it (Session state.resting), each resting character may spend up to
# 59 minutes 59 seconds on strenuous activity (PHB p.186: an hour of it interrupts the rest): casting spells
# (rituals take 10 minutes longer; the Awakened Spellbook's quick ritual doesn't), downtime tasks, fighting.

## The resting characters this screen can act for.
func _rest_mine() -> Array:
	var out: Array = []
	var rs = Session.vstate.get("resting", {})
	if not rs is Dictionary or rs.is_empty():
		return out
	for cid in rs.get("who", []):
		var c: Dictionary = Session.vengine.C(str(cid))
		if not c.is_empty() and _can_control(c) and (c.kind == "pc" or not Session.is_dm()):
			out.append(c)
	return out

func _open_restcast() -> void:
	if is_instance_valid(rest_win) and not rest_win.is_queued_for_deletion():
		_fill_restcast()
		return
	rest_win = DialogPanel.new("🌙 Restcasting", Vector2(720, 640))
	var v = UIKit.vbox(8)
	UIKit.expand(v, true, true)
	rest_win.body.add_child(v)
	var intro = UIKit.lbl("The hours of the rest have passed. Before it ends, each resting character may spend up to 59:59 on strenuous activity: casting spells, downtime tasks, fighting. A full hour interrupts the rest (PHB p.186). Slots spent now come back when the DM finishes the rest, and spells cast now last from now (Mage Armor, Aid...). Rituals need no slot but take 10 minutes longer.", 13, UIKit.MUTED)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(intro)
	var wr = UIKit.hbox(6)
	wr.add_child(UIKit.lbl("Character:", 14))
	rest_who = OptionButton.new()
	rest_who.item_selected.connect(func(_i): _fill_restcast())
	wr.add_child(UIKit.expand(rest_who))
	v.add_child(wr)
	rest_status = UIKit.lbl("", 15, UIKit.GOLD)
	v.add_child(rest_status)
	rest_bar = UIKit.bar(0, CombatEngine.REST_CAST_CAP - 1, UIKit.ACCENT, 12)
	v.add_child(rest_bar)
	v.add_child(UIKit.lbl("Spells you can cast now", 14))
	rest_spells = UIKit.vbox(3)
	var sc = UIKit.scroll(rest_spells)
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.custom_minimum_size = Vector2(0, 200)
	v.add_child(sc)
	v.add_child(UIKit.lbl("Downtime task", 14))
	var tr = UIKit.hbox(6)
	rest_task_what = LineEdit.new()
	rest_task_what.placeholder_text = "What (walk the perimeter, study a map...)"
	rest_task_what.max_length = 60
	tr.add_child(UIKit.expand(rest_task_what))
	rest_task_min = UIKit.spin(0, 59, 10)
	rest_task_min.suffix = "min"
	tr.add_child(rest_task_min)
	rest_task_sec = UIKit.spin(0, 59, 0)
	rest_task_sec.suffix = "s"
	tr.add_child(rest_task_sec)
	v.add_child(tr)
	var tb = UIKit.hbox(6)
	tb.add_child(UIKit.expand(UIKit.btn("⏳ All the time left", func():
		var left: int = Session.vengine.rest_time_left(_rest_sel())
		rest_task_min.value = left / 60
		rest_task_sec.value = left % 60, "Fill in every second still free (59:59 on a fresh rest)")))
	tb.add_child(UIKit.expand(UIKit.btn("Spend the time", func():
		var cid := _rest_sel()
		if cid == "":
			return
		Session.request({"type": "rest_task", "cid": cid, "minutes": int(rest_task_min.value), "seconds": int(rest_task_sec.value), "what": rest_task_what.text})
		rest_task_what.text = "", "Book this much activity against the character's hour")))
	v.add_child(tb)
	rest_log = UIKit.lbl("", 12, UIKit.MUTED)
	rest_log.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(rest_log)
	ui.add_child(rest_win)
	_fill_restcast()

## The character picked in the window ("" if none).
func _rest_sel() -> String:
	if rest_who == null or rest_who.item_count == 0 or rest_who.selected < 0:
		return ""
	return str(rest_who.get_item_metadata(rest_who.selected))

func _fill_restcast() -> void:
	if not is_instance_valid(rest_win) or rest_win.is_queued_for_deletion():
		return
	var eng: CombatEngine = Session.vengine
	var mine := _rest_mine()
	var want := _rest_sel()
	if want == "" or not mine.any(func(o): return o.id == want):
		want = control_cid if mine.any(func(o): return o.id == control_cid) else (str(mine[0].id) if not mine.is_empty() else "")
	rest_who.clear()
	for o in mine:
		rest_who.add_item("%s  (%s left)" % [o.name, CombatEngine.fmt_mmss(eng.rest_time_left(o.id))])
		rest_who.set_item_metadata(rest_who.item_count - 1, o.id)
		if o.id == want:
			rest_who.select(rest_who.item_count - 1)
	for ch in rest_spells.get_children():
		ch.queue_free()
	var rs = Session.vstate.get("resting", {})
	if not rs is Dictionary or rs.is_empty():
		rest_status.text = "No rest under way."
		rest_bar.value = 0
		rest_log.text = ""
		return
	if want == "":
		rest_status.text = "None of your characters is resting."
		rest_bar.value = 0
		rest_log.text = ""
		return
	var c: Dictionary = eng.C(want)
	var used: int = eng.rest_spent(want)
	rest_status.text = "%s rest  •  %s used  •  %s left" % ["Long" if str(rs.get("kind", "")) == "long" else "Short", CombatEngine.fmt_mmss(used), CombatEngine.fmt_mmss(eng.rest_time_left(want))]
	rest_bar.value = used
	var n := 0
	for a in eng.get_actions(c):
		if a.kind != "spell" or a.cost == "reaction" or (int(a.level) == 0 and int(a.get("ritual", 0)) == 0):
			continue
		var sp: Dictionary = Data.spell(str(a.spell))
		var row = UIKit.hbox(6)
		var t: String = CombatEngine.fmt_mmss(CombatEngine.action_cast_seconds(a, sp))
		var name_l = UIKit.lbl("L%d %s" % [int(a.level), a.name], 14, UIKit.INK if a.enabled else UIKit.MUTED)
		name_l.tooltip_text = str(a.desc) + ("" if a.enabled else "\n[%s]" % a.reason)
		name_l.mouse_filter = Control.MOUSE_FILTER_PASS
		row.add_child(UIKit.expand(name_l))
		row.add_child(UIKit.lbl(t, 13, UIKit.MUTED))
		var cb = UIKit.btn("Cast", func():
			control_cid = want
			_on_action_pressed(a), "Cast it now (%s of the rest's time)" % t)
		cb.disabled = not a.enabled
		if not a.enabled:
			cb.tooltip_text = str(a.reason)
		row.add_child(cb)
		rest_spells.add_child(row)
		n += 1
	if n == 0:
		rest_spells.add_child(UIKit.lbl("No leveled spells or rituals to cast.", 13, UIKit.MUTED))
	var lines: PackedStringArray = []
	for tk in rs.get("tasks", []):
		if str(tk.get("cid", "")) == want:
			lines.append("%s  %s" % [CombatEngine.fmt_mmss(int(tk.s)), str(tk.what)])
	rest_log.text = ("Done so far: " + ", ".join(lines)) if not lines.is_empty() else "Nothing done yet this rest."

## Keep the window and its button in step with the game; it opens when a rest window starts.
func _refresh_restcast() -> void:
	var rs = Session.vstate.get("resting", {})
	var on: bool = rs is Dictionary and not rs.is_empty()
	var mine := _rest_mine()
	if rest_win_btn != null:
		rest_win_btn.visible = on and (not mine.is_empty() or Session.is_dm())
	if on and not rest_was_on and not mine.is_empty():
		_open_restcast()
	elif not on and rest_was_on and is_instance_valid(rest_win) and not rest_win.is_queued_for_deletion():
		rest_win.queue_free()
	rest_was_on = on
	if is_instance_valid(rest_win) and not rest_win.is_queued_for_deletion():
		var key := str(rs) + str(mine.map(func(o): return [o.slots_used, o.get("pact_used", 0), o.resources]))
		if key != str(rest_win.get_meta("key", "")):
			rest_win.set_meta("key", key)
			_fill_restcast()
