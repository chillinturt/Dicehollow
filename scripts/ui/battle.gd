extends Node2D
## The play screen shared by DM and players: battle map, tokens, hotbar, initiative, log and DM tools.

const MapStage := preload("res://scripts/ui/map_stage.gd")
const MapStage2D := preload("res://scripts/ui/map_stage_2d.gd")
const MapStage3D := preload("res://scripts/ui/map_stage_3d.gd")
const MonsterEditorScript := preload("res://scripts/ui/monster_editor.gd")
const Vfx := preload("res://scripts/ui/vfx.gd")
const RIGHT_W := 380   # inspect / log column
const BOTTOM_H := 214  # card / hotbar bar
const DM_W := 350      # DM toolbox
const EDGE_W := 28     # the tab on a screen edge that brings a hidden side panel back
const CAT_COLORS := {"attack": Color("#b5523b"), "spell": Color("#6b4fb0"), "feature": Color("#b08a2e"), "basic": Color("#4a5a6e"), "toggle": Color("#2f7a6a")}

## The map and everything on it. The battle screen reaches it only through MapStage's functions and its marks
## (places in squares, screen positions in pixels); the stage owns the drawing, the camera and the creatures' pieces.
var stage: MapStage
var old_stages: Array = []        # stages changed away from, freed once no event being played waits on them
var view_box: HBoxContainer       # the 2D/3D button and, in 3D, low walls and north
var view_btn: Button
var low_btn: Button
var north_btn: Button
var turning := false              # right-drag in 3D: turn and tilt the view
var sliding := false              # left-drag in 3D: slide it
var held := {}                    # a mouse button held down on the 3D map, not yet known to be a click or a drag (_press_3d)
var align_from_3d := false        # the align tool is open and took the view back to 2D for a while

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
var move_reach: PathFlood   # the movement preview's search (where the controlled creature can go this turn), or null
var pending := {}
var paint_value := 1
var brush := 1
var place_obj := "chest"       # DM: object kind placed in "place_object" mode (MapObjects.PLACEABLE)
var place_obj_locked := false
var place_trap := "pit"        # DM: the trap preset placed (MapObjects.TRAPS)
var place_dc := 15             # DM: the lock DC of a locked chest or door
var place_spot := 15           # DM: the DC to find a secret door
var sel_obj := Vector2i(-1, -1)   # DM: the door or trap picked to change in the details panel ("pick_object" mode)
var notes_win: DialogPanel     # the DM's Notes window / a player's Handouts window (NotesPanel)
var notes_panel: NotesPanel
var notes_btn: Button
var handout_win: DialogPanel   # a handout the DM has just shown
var chat_to: OptionButton      # chat: everyone, or a player to whisper to
var _chat_to_sig := ""
var ruler_from := Vector2i(-1, -1)   # the ruler (R): where it started, and whether the mouse is held
var ruler_drag := false
var draw_col := 0              # drawing on the map (P): the colour picked (Drawings.COLORS) and whether a line is under way
var drawing := false
var stream_chk: CheckBox
var bg_top_chk: CheckBox
var place_mid := ""
var place_ally := false
var hot_cat := "all"
var hot_more := false       # the hotbar's More fold is open (polish chat 2; [ui] hot_more)
var free_move := false
var follow_gap := 10   # feet behind, for the next Follow pick (marching order)
var painting := false
var paint_buffer: Array = []
var panning := false
# Touch screens (phones, tablets): the map reads fingers itself (_touch_input). Godot also turns the first finger
# into a pretend mouse (InputEvent.DEVICE_ID_EMULATION); the map ignores that except in drag-to-use modes, so a
# finger dragging the map pans it instead of clicking where it landed.
const TOUCH_DRAG_MODES := ["paint", "draw", "ruler"]
const TOUCH_SLOP := 14.0          # how far a finger may wander (screen px) and still count as a tap
const TILT_SLOP := 14.0           # 3D: how far two fingers go before it is told whether they tilt or pinch
const TWIST_SLOP := 0.12          # and how far they turn (radians) before the view turns with them
const TOUCH_HOLD_MS := 550        # held this long without moving = long press (cancel / look)
var touches := {}                 # finger index -> screen position, for fingers that landed on the map
var touch_start := Vector2.ZERO
var touch_start_ms := 0
var touch_moved := false          # the finger dragged the map: no tap when it lifts
var touch_multi := false          # a second finger joined (pinch): no tap either
var touch_held := false           # the long press already happened
var touch_gap := 0.0              # pinch: distance between the two fingers last time (0 = start afresh)
var touch_mid := Vector2.ZERO     # pinch: the point between them last time
var touch_from := []              # two fingers on the 3D map: where each came down (or was when the other left)
var touch_way := ""               # what the two are doing there: "" not clear yet, "pinch" (zoom, turn, slide), "tilt"
var touch_line := Vector2.ZERO    # from the one finger to the other last time
var touch_twist := 0.0            # how far they have turned, until it is enough to turn the view
var touch_armed := Vector2i(-1, -1)   # tap-again-to-confirm: the cell the last tap previewed
# Phones (polish chat 6): a map-first layout below UIKit.COMPACT_W x COMPACT_H design pixels. The top bar keeps the
# initiative, 🌍 Map, End Turn and a ☰ menu; the hotbar is one row of big buttons with a More drawer; the details,
# log and chat (and the character card) fold into a pull-up sheet over the bottom bar.
var compact := false
var force_compact := -1           # tests: 1 / 0 force the phone / desktop layout; -1 decides by the screen
var sheet_open := false           # the pull-up sheet is up
var sheet_handle: Button
var sheet_body: VBoxContainer     # what the sheet shows when up (details, log, chat)
var sheet_top: HBoxContainer      # the character card and turn economy, in the sheet on a phone
var sheet_scroll: ScrollContainer
var right_head: HBoxContainer
var title_box: VBoxContainer
var top_btns: VBoxContainer       # the desktop top-right buttons and volume
var top_row: HBoxContainer        # the buttons inside it
var phone_row: HBoxContainer      # phone: 🌍 Map, End Turn, ☰
var bar_row: HBoxContainer        # bottom bar: card | hotbar | economy
var hot_col: VBoxContainer
var hot_scroll: ScrollContainer
var econ_col: VBoxContainer
var hot_row: HBoxContainer        # phone: one row of big buttons
var hot_row_scroll: ScrollContainer
var phone_bar: HBoxContainer       # phone: the row (scrolling) and the More button pinned at its end
var phone_more_box: HBoxContainer
var more_drawer: PanelContainer   # phone: every action of a tab, above the bar
var more_flow: HFlowContainer
var more_open := false
var drawer_tabs: HBoxContainer
var flash_lbl: Label              # phone: the latest log note, shown over the map for a moment
var _flash_tw: Tween
var move_ok_btn: Button           # touch: ✓ Move here at the end of a previewed path
var enemy_card: PanelContainer    # a tapped (or clicked) enemy: who it is, the odds, and Attack
var enemy_card_cid := ""
var _card_aim := ""               # the enemy the card's Attack is aimed at, while a slot or choice popup is open
var _scale_used := 1.0
const PHONE_BTN_H := 52
const SHEET_HANDLE_H := 46
var event_queue: Array = []
var playing := false
const WALK_STEP := 0.08          # seconds per square in a fight
const TRAVEL_STEP := 0.05        # seconds per square outside a fight (a whole party walks together)
const TRAVEL_MAX := 1.6          # the longest a walk outside a fight takes on screen, however far it goes
var _group_step := TRAVEL_STEP
var last_turn_id := ""
var monster_filter := ""
var mon_fill: Callable
var mon_list: ItemList
var bg_dialog: FileDialog
var bg_fit := true
# Background pictures: lining one up with the grid (BgAlignPanel), the library, the grid's look, downloads.
var bg_align: BgAlignPanel
var bg_library: BgLibraryPanel
var align_btn: Button
var grid_show_chk: CheckBox
var grid_color_btn: ColorPickerButton
var grid_alpha_sl: HSlider
var bg_prog_lbl: Label
var map_w_spin: SpinBox
var map_h_spin: SpinBox
var _last_hit_col := Color("#ffcf8a")   # spark colour for the next damage number, from the last attack's fx
var shown_hit := ""       # id of the held weapon hit this player was last asked about
var fix_panel: PanelContainer   # "Use Lucky?" and the like (see EngineBase.FIX_NAMES)
var fix_title: Label
var fix_detail: Label
var fix_for: Label
var fix_row: HFlowContainer
var fix_id := ""
# DM tools: extra selected creatures (Ctrl+click) and the inspect panel's remembered inputs.
var selected_ids: Array = []
var place_hidden := false
var dm_amount := 5
var dm_dtype := "untyped"
var dm_cond_rounds := 0
var dm_fall_ft := 20
var roll_pick := "save:dex"
var roll_dc := 15
var roll_damage := ""
var roll_half := true
var roll_adv := 0          # roll box: +1 advantage, -1 disadvantage
var roll_mod := 0          # roll box: flat bonus or penalty
var roll_hidden := false   # DM: roll behind the screen
var roll_group := false    # DM: group check (half or more succeed)
var roll_helper := ""      # DM: a helper for a called check on one creature
var contest_pick := "skill:athletics"   # DM: the second creature's check in a contest
var call_panel: PanelContainer   # called checks: a player's prompt / the DM's tally
var call_box: VBoxContainer
var call_sig := ""
var _inspect_key := ""
var map_pick: OptionButton
var map_name_edit: LineEdit
var hidden_lbl: Label
var rest_lbl: Label
var rest_btns: Array = []   # [finish, interrupt] buttons on the DM's Combat tab
var dm_restcast := true     # rests pause before the end so casters can restcast
var adv_restcast := true    # the same for Adventure mode's 🏕 Rest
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
var prep_win: PreparePanel
var prep_btn: Button
var rest_prep_btn: Button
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
var over_win: DialogPanel      # Adventure mode: the game-over window
var _shop_key := 0
var stash_win: DialogPanel
var stash_panel: StoragePanel
var stash_cid := ""
var stash_obj := ""
var _stash_key := 0
var talk_win: DialogPanel      # talking with an NPC (TalkPanel)
var talk_panel: TalkPanel
var talk_cid := ""
var talk_nid := ""
var quest_win: DialogPanel     # the quest log (QuestPanel)
var quest_panel: QuestPanel
var cal_win: DialogPanel       # the calendar (CalendarPanel)
var cal_panel: CalendarPanel
var world_win: DialogPanel     # the world map (WorldMapPanel)
var world_panel: WorldMapPanel
var world_btn: Button
var paint_btn: Button
var paint_win: DialogPanel
var clock_btn: Button
var quests_btn: Button
var place_npc_params := {}     # DM: an NPC from the library to put down next ("place_object" with "npc")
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
var stock_scrolls_n := 8
var loot_coins := 50
var loot_coin := "gp"
var dm_xp_amount := 100
var dm_xp_split := true
var dm_away_sel := {}   # character ids ticked on the Party tab's away list: awards go to them too
# Fog of war: what this screen may show ({} = everything; see Fog.view_for).
var fog_view := {}
var fog_preview := false   # DM: look through the party's eyes (always, in a solo adventure's player view)
var fog_preview_chk: CheckBox
var saves_btn: Button
var saves_win: DialogPanel
var saves_panel: SaveSlotsPanel
var admin_on := false      # solo adventure: Admin mode (DM tools as a debug panel); [ui] adv_admin
var _await_loot := {}      # a chest opened or a body searched from the map: open its loot window when it arrives
var _classic := -1         # cached [ui] classic_bar: -1 not loaded, 0 off, 1 on (object actions back on the hotbar)
var dm_search: LineEdit    # DM tools: find a setting by name
var dm_results: ScrollContainer
var dm_results_box: VBoxContainer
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
# Undo (see Session "undo"): the DM's button, a player's "ask the DM" button, and the DM's answer box.
var undo_btn: Button
var undo_ask_btn: Button
var undo_ask_panel: PanelContainer
var bean_panel: PanelContainer   # armory chat 13: the DM picks what a magic bean grows
var deck_panel: PanelContainer   # armory chat 14: the DM is warned before a Deck of Many Things draw
var deck_lbl: Label
var deck_sig := ""
var bean_lbl: Label
var bean_desc: Label
var bean_sig := ""
var undo_ask_lbl: Label
# Start Combat: who sneaks, who is surprised (see _open_surprise).
var surprise_win: DialogPanel
var surprise_rows := {}   # cid -> {"sneak": CheckBox, "surp": CheckBox, "roll": Label}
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
var rest_task_pick: OptionButton   # what the downtime is spent on: a task typed in, or a crafting project
var rest_end_row: HBoxContainer    # ✔ Finish the rest / ✖ Interrupt (the DM, or anyone in Adventure mode)
var rest_order_box: VBoxContainer  # the order of the character's last hour, with ▲ ▼ to change it
var rest_was_on := false
const FOG_REVEAL := 10     # paint_value for the DM's reveal / re-fog brushes
const FOG_HIDE := 11

func _ready() -> void:
	RenderingServer.set_default_clear_color(UIKit.BG)
	# The hand cursor over a usable thing (_hover_usable) never outlives the battle screen.
	tree_exiting.connect(func(): Input.set_default_cursor_shape(Input.CURSOR_ARROW))
	stage = _new_stage(bool(_view_get("3d", false)))
	add_child(stage)
	_build_hud()
	Session.state_changed.connect(_on_state)
	Session.chat_received.connect(func(t): log_rt.append_text("\n[color=#9fe6ff]%s[/color]" % t))
	Session.portrait_arrived.connect(func(_k): _sync_tokens([]); _refresh_ui())
	Session.players_changed.connect(_refresh_dm)
	Session.sheets_changed.connect(_on_sheets_changed)
	Session.session_ended.connect(_on_session_ended)
	Session.status.connect(func(t): _flash(t))
	Session.scene_view_arrived.connect(_on_scene_view)
	Session.handout_shown.connect(_show_handout)
	Session.pinged.connect(_on_ping)
	Session.ruler_shared.connect(func(peer, from, to, who, col): stage.set_shared_ruler(peer, from, to, who, Color(col) if Color.html_is_valid(col) else UIKit.GOLD))
	Session.players_changed.connect(_fill_chat_to)
	Session.scenes_changed.connect(func(): _fill_scene_imports(); _refresh_scenes())
	Session.campaign_saved.connect(func(_ok): _refresh_dm())
	Session.roster_changed.connect(_refresh_dm)
	Session.net_info_changed.connect(_refresh_dm)
	bg_dialog = FileDialog.new()
	bg_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	bg_dialog.access = FileDialog.ACCESS_FILESYSTEM
	bg_dialog.use_native_dialog = true
	bg_dialog.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp, *.bmp, *.dd2vtt, *.uvtt, *.df2vtt ; Images and VTT maps",
		"*.png, *.jpg, *.jpeg, *.webp, *.bmp ; Images", "*.dd2vtt, *.uvtt, *.df2vtt ; Universal VTT maps (Dungeondraft...)"])
	bg_dialog.file_selected.connect(_on_bg_file)
	add_child(bg_dialog)
	# The DM can drop a picture or a VTT export on the window.
	if Session.is_dm():
		get_window().files_dropped.connect(_on_files_dropped)
		tree_exiting.connect(func():
			if get_window().files_dropped.is_connected(_on_files_dropped):
				get_window().files_dropped.disconnect(_on_files_dropped))
	Session.bg_progress.connect(_on_bg_progress)
	stage.set_state(Session.vstate)
	_update_fog()
	stage.center_on(Vector2(Session.vstate.w, Session.vstate.h) * 0.5)
	stage.set_zoom(0.8)
	_sync_tokens([])
	for line in Session.vstate.get("log", []):
		log_rt.append_text("\n" + line)
	_refresh_ui()
	_hint_tick([])   # the opening's card and ring (polish chat 4)
	if Session.watching:
		_flash("📺 Table view: drag this window onto the TV, then press F11 to fill the screen.")
	elif Session.role == "player":
		_flash("Waiting for the DM…" if Session.vstate.combatants.is_empty() else "Connected.")

# ================================================================ HUD construction

func _build_hud() -> void:
	# Phones draw the whole screen bigger (about 6 mm buttons); the [ui] ui_scale option overrides it.
	_scale_used = UIKit.apply_ui_scale(get_window())
	hud = CanvasLayer.new()
	add_child(hud)
	ui = Control.new()
	ui.theme = UIKit.touch_theme() if UIKit.wants_touch() else UIKit.theme()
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
	title_box = tv
	tv.custom_minimum_size = Vector2(250, 0)
	title_lbl = UIKit.lbl(Session.game_name if Session.game_name != "" else "Dicehollow", 20, UIKit.GOLD)
	round_lbl = UIKit.lbl("", 14, UIKit.MUTED)
	tv.add_child(title_lbl)
	tv.add_child(round_lbl)
	# The day and time (GameCalendar): click for the calendar.
	clock_btn = UIKit.btn("", func(): _open_calendar(), "The day and time in the game. Click for the calendar.")
	clock_btn.flat = true
	clock_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	clock_btn.add_theme_font_size_override("font_size", 14)
	clock_btn.add_theme_color_override("font_color", UIKit.INK)
	clock_btn.add_theme_constant_override("h_separation", 0)
	clock_btn.add_theme_stylebox_override("normal", UIKit.sb(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 4, 0))
	clock_btn.add_theme_stylebox_override("hover", UIKit.sb(Color(1, 1, 1, 0.06), Color(0, 0, 0, 0), 0, 4, 0))
	tv.add_child(clock_btn)
	th.add_child(tv)
	var isc = ScrollContainer.new()
	isc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	UIKit.expand(isc, true, true)
	init_row = UIKit.hbox(6)
	isc.add_child(init_row)
	th.add_child(isc)
	var tb = UIKit.vbox(4)
	top_btns = tb
	var tbr = UIKit.hbox(4)
	top_row = tbr
	tbr.add_child(UIKit.expand(UIKit.btn("Leave", _leave, "Leave the game")))
	tbr.add_child(UIKit.expand(UIKit.btn("Center", func(): _center_on(control_cid if control_cid != "" else selected_cid), "Center the view on your character")))
	places_btn = UIKit.btn("🗺 Places", func(): _open_places(), "The places the party knows: look at the ground explored there")
	places_btn.visible = false
	tbr.add_child(UIKit.expand(places_btn))
	rest_win_btn = UIKit.btn("🌙 Restcasting", func(): _open_restcast(), "A rest is under way: cast spells and rituals, or spend time on downtime tasks, before it ends (less than an hour each)")
	rest_win_btn.visible = false
	tbr.add_child(UIKit.expand(rest_win_btn))
	prep_btn = UIKit.btn("📖 Prepare", func(): _open_prepare(""), "A long rest lets your character change its prepared spells, once. Pick the day's list here.")
	prep_btn.visible = false
	tbr.add_child(UIKit.expand(prep_btn))
	if Session.is_dm():
		notes_btn = UIKit.btn("📜 Notes", func(): _open_notes(), "Your notes on this scene, the campaign journal, and handouts to show the players")
	else:
		notes_btn = UIKit.btn("📜 Handouts", func(): _open_notes(), "Handouts the DM has shown you, and the party journal")
	tbr.add_child(UIKit.expand(notes_btn))
	quests_btn = UIKit.btn("🧭 Quests", func(): _open_quests(), "The party's quests: who gave them, how they stand, where to go and the reward" + (". Write and run your own quests here." if Session.is_dm() else ""))
	tbr.add_child(UIKit.expand(quests_btn))
	world_btn = UIKit.btn("🌍 Map", func(): _open_world_map(), "The world map: where the party is, the world origin, and the coordinates of any square (M)")
	tbr.add_child(UIKit.expand(world_btn))
	# Armory chat 24: the World Painter on the running world (the host's, or a player's when the host shares it).
	paint_btn = UIKit.btn("🎨 Paint world", func(): _open_painter(), "The World Painter on this world: repaint the land the party has not reached yet. It shows the whole world, so it spoils what is ahead.")
	paint_btn.visible = false
	tbr.add_child(UIKit.expand(paint_btn))
	# Adventure mode: save slots (the game also saves itself as it goes).
	saves_btn = UIKit.btn("💾 Saves", func(): _open_saves(), "Save the adventure into a slot, or load an earlier save")
	saves_btn.visible = _can_use_slots()
	tbr.add_child(UIKit.expand(saves_btn))
	tbr.add_child(_build_view_menu())
	tb.add_child(tbr)
	tb.add_child(_build_volume())
	th.add_child(tb)
	# Phone: the Map and End Turn buttons and the ☰ menu (filled in _apply_compact).
	phone_row = UIKit.hbox(6)
	phone_row.visible = false
	th.add_child(phone_row)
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
	right_head = rh
	rh.add_child(UIKit.expand(UIKit.lbl("Details", 14, UIKit.GOLD)))
	var rhide = UIKit.btn("»", func(): _set_panel("side", false), "Hide this panel to see more of the map (F2). The « tab on the right edge brings it back.")
	rhide.custom_minimum_size = Vector2(30, 0)
	rh.add_child(rhide)
	rv.add_child(rh)
	# Phone: the handle that pulls the sheet up and down (in place of the title row).
	sheet_handle = UIKit.btn("▴  Details · log", func(): _set_sheet(not sheet_open), "Pull up the details, the combat log and the chat")
	sheet_handle.name = "SheetHandle"
	sheet_handle.custom_minimum_size = Vector2(0, SHEET_HANDLE_H - 8)
	sheet_handle.visible = false
	rv.add_child(sheet_handle)
	# The sheet's contents scroll as a whole on a short phone screen (on a desktop the scroll is switched off).
	sheet_scroll = ScrollContainer.new()
	sheet_scroll.name = "SheetScroll"
	sheet_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sheet_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	UIKit.expand(sheet_scroll, true, true)
	rv.add_child(sheet_scroll)
	var sheet_inner := UIKit.vbox(6)
	UIKit.expand(sheet_inner, true, true)
	sheet_scroll.add_child(sheet_inner)
	sheet_top = UIKit.hbox(10)
	sheet_top.visible = false
	sheet_inner.add_child(sheet_top)
	sheet_body = UIKit.vbox(6)
	UIKit.expand(sheet_body, true, true)
	sheet_inner.add_child(sheet_body)
	inspect_box = UIKit.vbox(4)
	var isc2 = UIKit.scroll(inspect_box)
	isc2.custom_minimum_size = Vector2(0, 250)
	isc2.size_flags_vertical = Control.SIZE_EXPAND_FILL
	isc2.size_flags_stretch_ratio = 1.1
	isc2.name = "InspectScroll"
	sheet_body.add_child(isc2)
	# The log folds away too, leaving the whole column to the selected creature.
	var logv := UIKit.section(sheet_body, "Combat log", "hud.log", true, "The story of the fight: every roll, hit and spell.")
	UIKit.expand(logv, true, true)
	log_rt = UIKit.rich("", false)
	log_rt.scroll_following = true
	log_rt.custom_minimum_size = Vector2(0, 80)
	UIKit.expand(log_rt, true, true)
	log_rt.add_theme_font_size_override("normal_font_size", 14)
	log_rt.add_theme_font_size_override("bold_font_size", 14)
	logv.add_child(log_rt)
	# Chat: to everyone, or a whisper to one player (the DM sees every whisper).
	var crow = UIKit.hbox(4)
	chat_to = OptionButton.new()
	chat_to.tooltip_text = "Who reads it: everyone, or a whisper to one player (the DM sees every whisper).\nYou can also type /w Name message."
	chat_to.custom_minimum_size = Vector2(96, 0)
	chat_to.fit_to_longest_item = false
	chat_to.clip_text = true
	crow.add_child(chat_to)
	chat_in = UIKit.line("", "Chat, /w Name to whisper, /roll 2d6+3")
	chat_in.text_submitted.connect(func(t):
		var to: Array = []
		if chat_to.selected > 0:
			to = [int(chat_to.get_item_id(chat_to.selected))]
		Session.send_chat(t, to)
		chat_in.clear())
	UIKit.expand(chat_in)
	crow.add_child(chat_in)
	sheet_body.add_child(crow)
	_fill_chat_to()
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
	bar_row = bh
	bottom.add_child(bh)
	card_box = UIKit.hbox(8)
	card_box.custom_minimum_size = Vector2(340, 0)
	bh.add_child(card_box)
	var hv = UIKit.vbox(4)
	hot_col = hv
	UIKit.expand(hv, true, true)
	cat_row = UIKit.hbox(4)
	hv.add_child(cat_row)
	for cat in [["all", "All"], ["attack", "Attacks"], ["spell", "Spells"], ["feature", "Features"], ["basic", "Actions"], ["toggle", "Options"]]:
		var key: String = cat[0]
		var b = UIKit.btn(cat[1], func(): hot_cat = key; Sfx.play("click", 0.0); _refresh_hotbar())
		b.toggle_mode = true
		b.set_meta("cat", key)
		if key == "toggle":
			b.tooltip_text = "Switches you set once and leave: Knock Out (instead of killing), Great Weapon Master, Sharpshooter, Reckless Attack, maneuvers, Metamagic and the like."
		cat_row.add_child(b)
	if not _test_run():
		hot_more = bool(_ui_get("hot_more", false))
	hotbar = HFlowContainer.new()
	hotbar.add_theme_constant_override("h_separation", 5)
	hotbar.add_theme_constant_override("v_separation", 5)
	var hsc = UIKit.scroll(hotbar)
	hot_scroll = hsc
	UIKit.expand(hsc, true, true)
	hv.add_child(hsc)
	# Phone: one row of big buttons that scrolls sideways (filled by _refresh_hotbar instead of the flow).
	hot_row = UIKit.hbox(6)
	hot_row.name = "PhoneHotbar"
	hot_row_scroll = ScrollContainer.new()
	hot_row_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	hot_row_scroll.custom_minimum_size = Vector2(0, PHONE_BTN_H + 4)
	hot_row_scroll.add_child(hot_row)
	UIKit.expand(hot_row_scroll, true, false)
	phone_bar = UIKit.hbox(6)
	phone_bar.visible = false
	phone_bar.add_child(hot_row_scroll)
	phone_more_box = UIKit.hbox(0)
	phone_bar.add_child(phone_more_box)
	hv.add_child(phone_bar)
	bh.add_child(hv)
	var ev = UIKit.vbox(6)
	econ_col = ev
	ev.custom_minimum_size = Vector2(170, 0)
	econ_lbl = UIKit.rich("", true)
	econ_lbl.custom_minimum_size = Vector2(170, 80)
	ev.add_child(econ_lbl)
	end_btn = UIKit.btn("End Turn", func(): Session.request({"type": "end_turn"}), "End your turn (E)")
	end_btn.custom_minimum_size = Vector2(0, 44)
	end_btn.add_theme_font_size_override("font_size", 18)
	ev.add_child(end_btn)
	# A player's last move can be taken back if the DM agrees (only until anything else happens).
	undo_ask_btn = UIKit.btn("↶ Ask to undo move", func(): Session.request({"type": "undo_ask"}),
		"Ask the DM to take back your last move. It only works while nothing else has happened since, and the DM decides.")
	undo_ask_btn.visible = false
	ev.add_child(undo_ask_btn)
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
	fix_menu.tooltip_text = "Reactions and rerolls (Shield, Counterspell, Silvery Barbs, Lucky...): for each one, ask me first, use it for me, or switch it off. Click an entry to change it."
	fix_menu.custom_minimum_size = Vector2(30, 0)
	var fpm: PopupMenu = fix_menu.get_popup()
	fpm.hide_on_item_selection = false
	fpm.about_to_popup.connect(func(): _fill_fix_menu(fpm))
	fpm.id_pressed.connect(func(id):
		# Each click moves the ability on: ask me -> automatic -> off -> ask me.
		var idx: int = fpm.get_item_index(id)
		var meta = fpm.get_item_metadata(idx)
		var c: Dictionary = _fix_target()
		if not meta is Array or c.is_empty():
			return
		var next: String = FIX_MODES[(FIX_MODES.find(str(meta[1])) + 1) % FIX_MODES.size()]
		fpm.set_item_metadata(idx, [meta[0], next])
		fpm.set_item_text(idx, _fix_item_text(str(meta[0]), next))
		Session.request({"type": "set_auto_fix", "cid": c.id, "id": str(meta[0]), "mode": next}))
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
		# Find a setting by name across every tab (_on_dm_search).
		dm_search = UIKit.line("", "🔍 Find a setting or tool…")
		dm_search.clear_button_enabled = true
		dm_search.tooltip_text = "Type part of a setting's name (fog, rest, cover, XP, shop...) to list every DM tool that matches, on any tab. Click one to go to it."
		dm_search.text_changed.connect(_on_dm_search)
		dm_search.gui_input.connect(func(ev):
			if ev is InputEventKey and ev.pressed and ev.keycode == KEY_ESCAPE:
				dm_search.text = ""
				_on_dm_search("")
				dm_search.release_focus()
				dm_search.accept_event())
		dmv.add_child(dm_search)
		dm_results_box = UIKit.vbox(2)
		dm_results = UIKit.scroll(UIKit.margin(dm_results_box, 4))
		UIKit.expand(dm_results, true, true)
		dm_results.visible = false
		dmv.add_child(dm_results)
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
	_build_view_box()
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
	# Kept short so the six tabs and it fit beside the card; the tooltip spells it out.
	cat_row.add_child(UIKit.expand(Control.new()))
	legend_lbl = UIKit.lbl("◇ cantrip  L1 level  ◐ bonus  1–0 keys", 12, UIKit.MUTED)
	legend_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	legend_lbl.mouse_filter = Control.MOUSE_FILTER_PASS
	legend_lbl.tooltip_text = "◇ a cantrip   L1 a spell's level   ◐ uses your bonus action   1–0 the number keys that press the first ten buttons"
	legend_lbl.visible = _tips_on()
	cat_row.add_child(legend_lbl)
	# Dice rolls, in the bottom-left corner of the map (see DiceTray; each player picks what it shows).
	dice_tray = DiceTray.new()
	ui.add_child(dice_tray)
	dice_tray.visible = bool(_ui_get("dice_tray", true))
	_build_phone_bits()
	dm_shown = bool(_ui_get("dm_panel", true))
	side_shown = bool(_ui_get("side_panel", true))
	if _solo_adventure():
		# A solo adventure is played from the party's side: no DM tools (unless in Admin mode) and the
		# party's fog of war.
		admin_on = bool(_ui_get("adv_admin", false))
		fog_preview = true
		if fog_preview_chk != null:
			fog_preview_chk.set_pressed_no_signal(true)
		dm_shown = admin_on and dm_shown
		if not admin_on and not Session.auto_monsters:
			Session.request({"type": "dm_auto_monsters", "on": true})
	Session.admin_mode = admin_on and _solo_adventure()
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
	if dm_box == null or _player_view():
		return 8.0
	return (maxf(DM_W, dm_box.size.x) + 16.0) if dm_shown else EDGE_W + 8.0

func _right_edge() -> float:
	var vp := ui.get_viewport_rect().size
	if compact:
		return vp.x - 6.0
	return vp.x - (RIGHT_W + 6.0 if side_shown else EDGE_W + 6.0)

## The View menu in the top bar: which panels show, the log, beginner tips, and folding every section.
func _build_view_menu() -> MenuButton:
	view_menu = MenuButton.new()
	view_menu.text = "☰ View"
	view_menu.flat = false
	view_menu.tooltip_text = "Show or hide panels, fold sections away, beginner tips"
	var pm: PopupMenu = view_menu.get_popup()
	_fill_view_menu(pm)
	pm.about_to_popup.connect(func():
		_fill_view_menu(pm)
		var marks := {0: dm_shown, 1: side_shown, 2: UIKit.section_open("hud.log"), 3: dice_tray != null and dice_tray.visible, 4: _tips_on(), 12: admin_on, 13: _classic_bar(), 14: Hints.toast_on(), 121: Sfx.muted, 122: Music.muted}
		var di := pm.get_item_index(0)
		if di >= 0:
			pm.set_item_disabled(di, _player_view())
		for id in marks:
			var i := pm.get_item_index(id)
			if i >= 0:
				pm.set_item_checked(i, marks[id]))
	pm.id_pressed.connect(_on_view_menu)
	return view_menu

var _menu_btns: Array = []   # phone: the top-bar buttons the ☰ menu lists (ids 100+)

## The ☰ View menu's items. On a phone the top bar's own buttons (Leave, Center, Journal, Quests, Saves...) come
## first, with sound switches, since the bar keeps only 🌍 Map and End Turn.
func _fill_view_menu(pm: PopupMenu) -> void:
	pm.clear()
	pm.add_theme_font_size_override("font_size", 18 if compact else 15)
	_menu_btns = []
	if compact:
		for b in _menu_buttons():
			pm.add_item(str(b.text), 100 + _menu_btns.size())
			_menu_btns.append(b)
		pm.add_check_item("Mute sound", 121)
		pm.add_check_item("Mute music", 122)
		pm.add_separator("View")
	# A solo adventure is played from the party's side: the DM tools hide behind Admin mode, under Advanced.
	if Session.is_dm() and not _solo_adventure():
		pm.add_check_item("DM tools (left)   F1", 0)
	# A phone has no side column or dice tray: the sheet holds the details and log.
	if not compact:
		pm.add_check_item("Details panel (right)   F2", 1)
	pm.add_check_item("Combat log", 2)
	if not compact:
		pm.add_check_item("Dice tray", 3)
	pm.add_check_item("Beginner tips", 4)
	pm.add_check_item("Roll results by the token", 14)
	pm.set_item_tooltip(pm.get_item_index(14), "Each attack, save and check shows its maths for a moment beside the creature that rolled: \"d20 14 + 5 = 19 vs AC 15: Hit\".")
	pm.add_check_item("Classic action bar (object actions too)", 13)
	pm.set_item_tooltip(pm.get_item_index(13), "Off: chests, doors, bodies and weapons on the ground are used by clicking them on the map (right-click or long press for every option); Cunning Dash and the like fold into one button with a ▾; Disengage, Help, Ready, Grapple and Shove sit under More; switches such as Knock Out live on the Options tab. On: every action has its own button, as it used to.")
	if not compact:
		pm.add_separator()
		pm.add_item("Map only: hide both panels   F3", 5)
		pm.add_item("Show every panel", 6)
	pm.add_separator()
	pm.add_check_item("3D view" if compact else "3D view   V", 16)
	pm.set_item_checked(pm.get_item_index(16), stage.is_3d())
	if stage.is_3d():
		pm.add_check_item("Low walls", 17)
		pm.set_item_checked(pm.get_item_index(17), bool(_view_get("low_walls", false)))
		pm.add_item("North up" if compact else "North up   Home", 18)
		for q in MapStage3D.QUALITIES:
			var picked: bool = int(_view_get("quality", MapStage3D.AUTO)) == int(q[0])
			pm.add_radio_check_item("3D quality: " + str(q[1]) + (" (now %s)" % stage.quality_word() if picked and int(q[0]) == MapStage3D.AUTO else ""), 20 + int(q[0]))
			pm.set_item_checked(pm.get_item_index(20 + int(q[0])), picked)
			if int(q[0]) == MapStage3D.AUTO:
				pm.set_item_tooltip(pm.get_item_index(20 + int(q[0])), "Starts at High on a computer and Low on a phone, and draws more simply by itself when frames are slow.")
		pm.add_check_item("Frame rate", 23)
		pm.set_item_checked(pm.get_item_index(23), rate_lbl != null)
	pm.add_separator()
	pm.add_item("Open every section", 7)
	pm.add_item("Fold every section", 8)
	pm.add_separator()
	pm.add_item("Draw on the map   P", 9)
	pm.add_item("Clear my drawings", 10)
	if Session.is_dm() and not _solo_adventure():
		pm.add_item("Clear every drawing", 11)
	if _can_pop_out():
		pm.add_separator()
		pm.add_item("📺 Pop out the table view (for a TV)", 15)
		pm.set_item_tooltip(pm.get_item_index(15), POP_OUT_TIP)
	if _solo_adventure():
		pm.add_separator("Advanced")
		pm.add_check_item("Admin mode: DM tools, for fixing or testing", 12)
		pm.set_item_tooltip(pm.get_item_index(12), "Adventure mode is played from the party's side, with no DM. Admin mode brings back the DM tools (spawn monsters, edit the map, end a fight, heal...) as a debug panel; F1 shows or hides them.")

func _on_view_menu(id: int) -> void:
	if id >= 100 and id < 100 + _menu_btns.size():
		var mbtn: Button = _menu_btns[id - 100]
		if is_instance_valid(mbtn):
			mbtn.pressed.emit()
		return
	match id:
		121: Sfx.set_muted(not Sfx.muted)
		122: Music.set_muted(not Music.muted)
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
		9: _toggle_draw()
		10: Session.request({"type": "draw_clear"})
		11: Session.request({"type": "draw_clear", "all": true})
		12: _set_admin(not admin_on)
		15: _pop_out_table_view()
		14: Hints.set_toast(not Hints.toast_on())
		16: _set_view_3d(not stage.is_3d())
		17: _toggle_low_walls()
		18: stage.north_up()
		19, 20, 21, 22: _set_view_quality(id - 20)
		23: _toggle_rate()
		13:
			_classic = 0 if _classic_bar() else 1
			_ui_set("classic_bar", _classic == 1)
			_inspect_key = "~"
			_refresh_ui()

## Drawing on the map (P): drag to draw a line everyone sees; Shift+click a line to erase it (your own, or as the DM
## anyone's); [ and ] change the colour.
func _toggle_draw() -> void:
	if mode == "draw":
		_user_cancel()
		return
	if mode != "":
		_cancel_mode()
	_set_mode("draw")

func _map_point() -> Vector2:
	return stage.pointer_point()   # the ground itself: a line goes past a piece standing in 3D, not up it

func _draw_erase_at(p: Vector2) -> void:
	var me: String = "DM" if Session.is_dm() else Session.my_name
	var l: Dictionary = Drawings.nearest(Session.vstate, p, 0.6, me, Session.is_dm())
	if l.is_empty():
		_flash("No drawing of yours there.")
		return
	Session.request({"type": "draw_erase", "id": int(l.id)})

func _finish_line() -> void:
	drawing = false
	if stage.marks.draft.size() >= 2:
		var pts: Array = []
		for p in stage.marks.draft:
			pts.append(p.x)
			pts.append(p.y)
		Session.request({"type": "draw", "pts": pts, "col": Drawings.COLORS[draw_col], "w": 3})
	stage.marks.draft = PackedVector2Array()
	stage.redraw_marks()

## Opens or folds the combat log under the details panel.
func _set_log(on: bool) -> void:
	for n in right_panel.find_children("*", "Button", true, false):
		if n.has_meta("section_key") and str(n.get_meta("section_key")) == "hud.log":
			var body: Control = n.get_meta("section_body")
			if body.visible != on:
				n.emit_signal("pressed")
			return

## Shows or hides a side panel ("dm" for the DM tools, "side" for the details/log column). Remembered per player.
## The DM's 📺 table view (Session "table view"): a second window showing only what the party sees, for a TV.
const POP_OUT_TIP := "Opens a second Dicehollow window that shows the map as the players see it: fog, no hidden traps, no DM notes. Drag it onto the TV (a second screen), then press F11 or double-click its title to fill the screen. This window stays your DM view."

func _can_pop_out() -> bool:
	return Session.is_dm() and Session.is_server() and not _solo_adventure() and Session.multiplayer.multiplayer_peer is ENetMultiplayerPeer

func _pop_out_table_view() -> void:
	var why := Session.pop_out_table_view()
	if why != "":
		_flash(why)

## The table view's window: F11 (or Alt+Enter) fills the screen it is on, and back.
func _toggle_fullscreen() -> void:
	var w := get_window()
	w.mode = Window.MODE_WINDOWED if w.mode == Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN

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
	if _player_view():
		dm_shown = false
	if dm_box != null:
		dm_box.visible = dm_shown
	if dm_stub != null:
		dm_stub.visible = dm_box != null and not dm_shown and not _player_view()
	right_panel.visible = side_shown or compact
	if side_stub != null:
		side_stub.visible = not side_shown and not compact
	if compact:
		bottom_bar.offset_right = -6
	else:
		bottom_bar.offset_right = -(RIGHT_W + 6) if side_shown else -(EDGE_W + 6)
	_player_wording()
	_layout_hud()

## Solo play talks to a player, not a DM: the Notes button becomes the party's Journal, the Quests tooltip drops
## "write and run your own quests", and with nobody else connected the chat line is a dice roller with no
## whisper picker. Admin mode (or a real DM at a table) gets the DM wording back.
func _player_wording() -> void:
	if notes_btn == null or not is_instance_valid(notes_btn):
		return
	var pv := _player_view()
	if Session.is_dm():
		notes_btn.text = "📜 Journal" if pv else "📜 Notes"
		notes_btn.tooltip_text = "Your notes and the party's journal" if pv else "Your notes on this scene, the campaign journal, and handouts to show the players"
	quests_btn.tooltip_text = "The party's quests: who gave them, how they stand, where to go and the reward" + (". Write and run your own quests here." if _dm() else "")
	var alone := _alone()
	if chat_to != null:
		chat_to.visible = not alone
	if chat_in != null:
		chat_in.placeholder_text = "Roll dice: /roll 2d6+3, /roll 1d20+5 adv" if alone else "Chat, /w Name to whisper, /roll 2d6+3"
		chat_in.tooltip_text = "Type a roll and press Enter: /roll 1d20+5, /roll 2d6+3, /roll 1d20 adv" if alone else ""

## Nobody else is connected: the solo player (or a DM testing alone).
func _alone() -> bool:
	for pid in Session.players:
		if int(pid) != Session.my_peer():
			return false
	return true

## A per-player HUD setting in user://settings.cfg [ui].
func _ui_get(key: String, default):
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS) != OK:
		return default
	return cfg.get_value("ui", key, default)

func _ui_set(key: String, value) -> void:
	if Session.watching:
		return   # the table view shares this computer's settings with the DM's window: it changes none of them
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	cfg.set_value("ui", key, value)
	cfg.save(SETTINGS)

# ---------------------------------------------------------------- the 2D map or the 3D view
# Each player picks, on their own device: V, the button over the map, ☰ View, or Options on the main menu. The table
# view window keeps its own choice beside the DM's ([ui] table_3d...; the DM's are view_3d...).

func _view_key(key: String) -> String:
	return ("table_" if Session.watching else "view_") + key

func _view_get(key: String, default):
	return _ui_get(_view_key(key), default)

func _view_set(key: String, value) -> void:
	var cfg := ConfigFile.new()   # not _ui_set: the table view does keep these
	cfg.load(SETTINGS)
	cfg.set_value("ui", _view_key(key), value)
	cfg.save(SETTINGS)

func _new_stage(three_d: bool) -> MapStage:
	if not three_d:
		return MapStage2D.new()
	var s := MapStage3D.new()
	s.set_quality(int(_view_get("quality", MapStage3D.AUTO)))
	s.quality_changed.connect(func(why: String): _flash(why))
	s.world.low_walls = bool(_view_get("low_walls", false))
	return s

## Change between the flat map and the 3D view, in the middle of anything: the new one looks at the same spot from
## as near, and the pieces stand where they stood.
func _set_view_3d(on: bool, remember := true) -> void:
	if on == stage.is_3d():
		return
	if on and _align_open():
		_flash("Finish lining up the picture first: that tool works on the 2D map.")
		return
	var old := stage
	stage = _new_stage(on)
	stage.use_marks(old.marks)
	add_child(stage)
	move_child(stage, 0)
	stage.set_state(Session.vstate)
	_update_fog()
	stage.center_on(old.view_point())
	stage.set_zoom(old.view_zoom())
	_sync_tokens([])
	for id in old.creature_ids():
		if stage.has_creature(id) and _seat_of(stage.creature_data(id)).is_empty():
			stage.place_creature(id, old.creature_spot(id))
	_update_goal_ring()
	_refresh_highlights()
	old.retire()
	old_stages.append(old)
	turning = false
	sliding = false
	panning = false
	held = {}
	_touch_pinch_start()
	pointer_cid = ""
	if on and _tips_on() and not _said_3d:
		_said_3d = true
		_flash("3D view: drag to move the map, pinch to zoom, twist two fingers to turn it, slide two fingers up or down to tilt it." if compact or MapStage3D.phone
			else "3D view: drag to move, right-drag to turn and tilt, wheel to zoom. A click without dragging acts, as on the flat map.")
	if remember:
		_view_set("3d", on)
	_update_view_box()

var _said_3d := false

func _toggle_low_walls() -> void:
	var on: bool = not bool(_view_get("low_walls", false))
	_view_set("low_walls", on)
	stage.set_low_walls(on)
	_update_view_box()

func _set_view_quality(q: int) -> void:
	_view_set("quality", q)
	MapStage3D.start_over()
	stage.set_quality(q)

## A small count of the 3D view's frames, to see how a device copes.
var rate_lbl: Label
var _rate_ms := PackedFloat32Array()

func _toggle_rate() -> void:
	if rate_lbl != null:
		rate_lbl.queue_free()
		rate_lbl = null
		return
	rate_lbl = UIKit.lbl("", 14, UIKit.GOLD)
	rate_lbl.name = "FrameRate"
	rate_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rate_ms.clear()
	ui.add_child(rate_lbl)

func _count_frame(delta: float) -> void:
	_rate_ms.append(delta * 1000.0)
	if _rate_ms.size() < 120:
		return
	var sum := 0.0
	for ms in _rate_ms:
		sum += ms
	_rate_ms.sort()
	rate_lbl.text = "%d FPS, slowest %d   %s" % [roundi(120000.0 / sum), roundi(1000.0 / _rate_ms[118]), "3D " + stage.quality_word() if stage.is_3d() else "2D"]
	rate_lbl.position = Vector2(_left_edge() + 8.0, top_bar.size.y + 8.0)
	_rate_ms.clear()

func _build_view_box() -> void:
	view_box = UIKit.hbox(4)
	view_box.name = "ViewBox"
	low_btn = UIKit.btn("Low walls", _toggle_low_walls, "Squash walls and trees down to stumps, to see past them")
	low_btn.name = "LowWalls"
	low_btn.toggle_mode = true
	north_btn = UIKit.btn("⬆ North", func(): stage.north_up(), "Turn the view back to north up (Home). Again: look straight down; once more: tilt back.")
	north_btn.name = "NorthUp"
	view_btn = UIKit.btn("3D", func(): _set_view_3d(not stage.is_3d()), "")
	view_btn.name = "View3D"
	for b in [low_btn, north_btn, view_btn]:
		b.focus_mode = Control.FOCUS_NONE
		view_box.add_child(b)
	ui.add_child(view_box)
	ui.move_child(view_box, 0)   # messages and cards go over it
	_update_view_box()

func _update_view_box() -> void:
	if view_box == null:
		return
	var three: bool = stage.is_3d()
	low_btn.visible = three and not compact   # (a small screen has it in its ☰ menu)
	north_btn.text = "⬆" if compact else "⬆ North"
	low_btn.set_pressed_no_signal(bool(_view_get("low_walls", false)))
	north_btn.visible = three
	view_btn.text = "2D" if three else "3D"
	view_btn.tooltip_text = "Back to the flat map (V)" if three else "See the map in 3D (V). Drag or WASD moves it, right-drag turns and tilts, the wheel zooms, Z and X turn."
	_place_view_box()

## Over the map's top right corner, beside the details panel.
func _place_view_box() -> void:
	if view_box == null or top_bar == null:
		return
	view_box.reset_size()
	var y := top_bar.size.y + 8.0
	if compact and prompt_box.visible:
		y += prompt_box.size.y + 8.0   # (a small screen has what to do next along the top)
	view_box.position = Vector2(_right_edge() - view_box.size.x - 6.0, y)

## Fit the side panels into the space the top and bottom bars leave, whatever their real heights.
func _layout_hud() -> void:
	if top_bar == null:
		return
	_check_compact()
	var vp := ui.get_viewport_rect().size
	var top_h := top_bar.size.y
	var bottom_top := vp.y - bottom_bar.size.y
	if compact:
		_layout_sheet(vp, top_h)
	else:
		_layout_column(top_h)
	if dm_box != null:
		dm_box.position = Vector2(8, top_h + 6)
		dm_box.size = Vector2(minf(DM_W, vp.x - 16.0) if compact else float(DM_W), maxf(200.0, (_map_bottom() if compact else bottom_top) - top_h - 12))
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
	_place_hint()
	_place_stage()
	if view_box != null:
		_update_view_box()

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
	stage_bar.position = Vector2(left + maxf(0.0, (right - left - stage_bar.size.x) * 0.5), _map_bottom() - stage_bar.size.y - 10.0 + 0.0 * vp.y)

## The DM started or stopped working on a scene away from the party: a different map is on screen.
func _on_backstage(e: Dictionary) -> void:
	selected_cid = ""
	selected_ids = []
	mode = ""
	paint_buffer = []
	_place_stage()
	_show_banner(("✏ " if e.get("on", false) else "📍 ") + str(e.get("name", "")))
	stage.center_on(Vector2(Session.vstate.w, Session.vstate.h) * 0.5)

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
	cr1.add_child(UIKit.expand(UIKit.btn("⚔ Start Combat", _open_surprise, "Roll initiative for everyone on the map and start the fight. First you can mark who is surprised (an ambush).")))
	cr1.add_child(UIKit.expand(UIKit.btn("End Combat", func(): Session.request({"type": "dm_end_combat"}))))
	turns.add_child(cr1)
	var cr2 = UIKit.hbox(4)
	cr2.add_child(UIKit.expand(UIKit.btn("Force next turn", func(): Session.request({"type": "dm_next_turn"}), "End the current turn, whoever's it is")))
	cr2.add_child(UIKit.expand(UIKit.btn("Run AI turn", func(): Session.request({"type": "ai_turn"}), "Let the AI play the current turn")))
	turns.add_child(cr2)
	undo_btn = UIKit.btn("↶ Undo", func(): Session.request({"type": "undo"}),
		"Take back the last thing that happened (Ctrl+Z): a move, an attack with its rolls, a whole monster turn, a DM change. The last 20 steps can be undone, one at a time.")
	undo_btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	undo_btn.custom_minimum_size.x = 80
	turns.add_child(undo_btn)
	turns.add_child(UIKit.check("Monsters play automatically", Session.auto_monsters, func(p): Session.request({"type": "dm_auto_monsters", "on": p})))
	turns.add_child(UIKit.check("Free-move tokens (ignore movement)", false, func(p): free_move = p))
	var acv := UIKit.check("Walls give cover automatically", bool(Session.state.get("auto_cover", true)), func(p): Session.request({"type": "dm_auto_cover", "on": p}))
	acv.tooltip_text = "DMG p.251: walls, closed doors and solid objects between an attacker and its target give half cover (+2 AC and DEX saves) or three-quarters cover (+5). Creatures in the way don't count. Untick to use only the cover you set by hand on a creature."
	turns.add_child(acv)
	var chw := UIKit.check("Changeable world", bool(Session.state.get("changeable", true)), func(p): Session.request({"type": "dm_changeable", "on": p}))
	chw.tooltip_text = "Walls, trees and rock can be attacked and broken (DMG p.246: AC by material, HP per 5-ft section, natural rock is slow), Shatter, fire, Disintegrate and Earthquake break them, and what breaks stays broken, even after the ground streams away and back. Untick for fixed maps: walls can't be broken and nothing changes for good."
	turns.add_child(chw)
	if Adventure.on(Session.state):
		var fwv := UIKit.check("Feywild time warp", bool(Session.state.get("fey_warp", true)), func(p): Session.request({"type": "dm_fey_warp", "on": p}))
		fwv.tooltip_text = "DMG p.50: leaving the Feywild after a day or more there, each character makes a DC 10 Wisdom save; if anyone fails, a d20 on the time warp table decides whether days there became minutes, hours or years in the world. Untick for time to run the same in both."
		turns.add_child(fwv)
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
	mpv.add_child(UIKit.option(MapStage.THEME_CHOICES, Session.vstate.get("theme", "stone"), func(id): Session.request({"type": "dm_theme", "theme": id})))
	var rs = UIKit.hbox()
	map_w_spin = UIKit.spin(BgAlign.MIN_MAP, BgAlign.MAX_MAP_W, Session.vstate.w)
	map_h_spin = UIKit.spin(BgAlign.MIN_MAP, BgAlign.MAX_MAP_H, Session.vstate.h)
	rs.add_child(map_w_spin)
	rs.add_child(map_h_spin)
	rs.add_child(UIKit.btn("Resize", func(): Session.request({"type": "dm_resize", "w": int(map_w_spin.value), "h": int(map_h_spin.value)})))
	mpv.add_child(rs)
	mpv.add_child(UIKit.lbl("Background image:", 13, UIKit.MUTED))
	var bgr = UIKit.hbox(4)
	bgr.add_child(UIKit.expand(UIKit.btn("Upload…", func(): bg_dialog.popup_centered_ratio(0.7), "A picture, or a .dd2vtt / .uvtt map export (picture, grid and walls). You can also drop one on the window.")))
	bgr.add_child(UIKit.expand(UIKit.btn("Library…", _open_bg_library, "Pictures you imported before: use one again, or delete it")))
	bgr.add_child(UIKit.expand(UIKit.btn("Remove", func(): Session.request({"type": "dm_background", "key": ""}))))
	mpv.add_child(bgr)
	align_btn = UIKit.btn("📐 Align grid…", _open_bg_align, "Line the game grid up with the grid in the picture: count, box a few squares, or drag and scale by hand")
	align_btn.disabled = str(Session.vstate.get("bg", "")) == ""
	mpv.add_child(align_btn)
	mpv.add_child(UIKit.check("Fit grid height to the image", bg_fit, func(p): bg_fit = p))
	# The grid lines' look, for everyone (hide them over a picture that has its own grid).
	var gr = UIKit.hbox(4)
	grid_show_chk = UIKit.check("Grid", true, func(_p): _send_grid_style())
	grid_show_chk.tooltip_text = "Show the game's grid lines (players see the same)"
	gr.add_child(grid_show_chk)
	grid_color_btn = ColorPickerButton.new()
	grid_color_btn.color = Color.WHITE
	grid_color_btn.edit_alpha = false
	grid_color_btn.custom_minimum_size = Vector2(36, 26)
	grid_color_btn.tooltip_text = "Grid line colour"
	grid_color_btn.popup_closed.connect(_send_grid_style)
	gr.add_child(grid_color_btn)
	grid_alpha_sl = HSlider.new()
	grid_alpha_sl.min_value = 0.05
	grid_alpha_sl.max_value = 1.0
	grid_alpha_sl.step = 0.05
	grid_alpha_sl.value = 0.22
	grid_alpha_sl.tooltip_text = "Grid line opacity"
	grid_alpha_sl.drag_ended.connect(func(_c): _send_grid_style())
	UIKit.expand(grid_alpha_sl)
	gr.add_child(grid_alpha_sl)
	gr.add_child(UIKit.btn("Default", func(): Session.request({"type": "dm_grid_style", "style": {}}), "The usual faint grid"))
	mpv.add_child(gr)
	_sync_grid_controls(Session.vstate)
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
		if kd.get("npc", false):
			stat = "someone to talk to; give them words and quests" if k == "npc" else "notices: quests for anyone who reads it"
		obj_items.append([k, "%s  (%s%s)" % [kd.name, stat, (", %d lb" % int(kd.lb)) if int(kd.lb) > 0 else ""]])
	# Armory chat 29: siege engines (a foe's unless "ally" is ticked in the monster tools: monsters beside it crew it).
	for sm in MapObjects.SIEGE.ORDER:
		var sd: Dictionary = MapObjects.SIEGE.MACHINES[sm]
		obj_items.append(["siege:" + sm, "%s  (siege engine: AC %d, %d HP; monsters beside it crew it)" % [sd.name, int(sd.ac), int(sd.hp)]])
	var oopt = UIKit.option(obj_items, place_obj, func(id): place_obj = id; _set_mode("place_object"))
	oopt.fit_to_longest_item = false
	mpv.add_child(oopt)
	var orow = UIKit.hbox(4)
	orow.add_child(UIKit.expand(UIKit.btn("Place / remove", func(): _set_mode("place_object"), "Click the map to put the chosen object down; click an object to take it away. Chests get loot for the party's level.")))
	orow.add_child(UIKit.check("Locked", place_obj_locked, func(p): place_obj_locked = p))
	mpv.add_child(orow)
	# Doors, secret doors and traps (plan chat 9).
	var drow = UIKit.hbox(4)
	drow.add_child(UIKit.expand(UIKit.lbl("Lock DC (chest, door)", 13, UIKit.MUTED)))
	var dcs = UIKit.spin(5, 30, place_dc, func(v): place_dc = int(v))
	dcs.tooltip_text = "How hard a locked chest or door is to pick (thieves' tools) or force (Strength)"
	drow.add_child(dcs)
	mpv.add_child(drow)
	var srow = UIKit.hbox(4)
	srow.add_child(UIKit.expand(UIKit.lbl("Secret door: DC to find", 13, UIKit.MUTED)))
	var sps = UIKit.spin(1, 30, place_spot, func(v): place_spot = int(v))
	sps.tooltip_text = "Passive Perception this high spots it on sight; otherwise the Search action (Wisdom (Perception)) against it"
	srow.add_child(sps)
	mpv.add_child(srow)
	var titems: Array = []
	for tid in MapObjects.TRAPS:
		titems.append([tid, "Trap: %s" % MapObjects.TRAPS[tid].name])
	var topt = UIKit.option(titems, place_trap, func(id):
		place_trap = str(id)
		place_obj = "trap"
		_set_mode("place_object"))
	topt.fit_to_longest_item = false
	topt.tooltip_text = "\n".join(MapObjects.TRAPS.values().map(func(t): return "%s: %s" % [t.name, t.desc]))
	var trow = UIKit.hbox(4)
	trow.add_child(UIKit.expand(topt))
	trow.add_child(UIKit.btn("Place", func():
		place_obj = "trap"
		_set_mode("place_object"), "Click the map to set this trap (hidden until someone spots it)"))
	mpv.add_child(trow)
	mpv.add_child(UIKit.btn("🔧 Change a door, trap, light or NPC…", func(): _set_mode("pick_object"),
		"Click a door, secret door, trap, lamp or NPC on the map: open, close, lock or reveal it, change a trap's DCs and damage, a light's reach, or an NPC's name, words and quests, in the details panel"))
	# NPCs saved to use again in any game.
	mpv.add_child(UIKit.lbl("NPC library", 13, UIKit.MUTED))
	npc_lib_box = UIKit.vbox(4)
	mpv.add_child(npc_lib_box)
	_fill_npc_lib()
	# Place names (taverns, shops, the town...) on the map, renamable.
	mpv = UIKit.section(mtab, "Place names", "dm.map.labels", false)
	mpv.get_meta("header").add_child(UIKit.check("Show", stage.marks.show_labels, func(p):
		stage.marks.show_labels = p
		stage.redraw()))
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
		if _player_view():
			return
		fog_preview = p
		_update_fog()
		_sync_tokens([])
		_refresh_ui())
	pvc.tooltip_text = "Look through the party's eyes. Off, you see everything and the party's blind spots are shaded."
	fog_preview_chk = pvc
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

## DM tools search: with text in the box, the tabs give way to a list of every tool and setting that matches
## (its own words first, then its tooltip), each with where it lives ("Map › Fog of war"). Clicking one goes
## there: its tab, its sections opened, scrolled into view and flashed.
func _on_dm_search(t: String) -> void:
	var q := t.strip_edges().to_lower()
	dm_results.visible = q != ""
	dm_tabs.visible = q == ""
	if q == "":
		return
	UIKit.clear(dm_results_box)
	var hits := dm_search_hits(q)
	if hits.is_empty():
		var nl := UIKit.lbl("Nothing matches \"%s\"." % t.strip_edges(), 13, UIKit.MUTED)
		nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		dm_results_box.add_child(nl)
		return
	for h in hits:
		var node: Control = h.node
		var b := UIKit.btn(str(h.text), func(): dm_goto(node), str(h.tip))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		b.custom_minimum_size.x = 60
		dm_results_box.add_child(b)
		var pl := UIKit.lbl("    " + str(h.path), 11, UIKit.MUTED)
		pl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		pl.custom_minimum_size.x = 60
		dm_results_box.add_child(pl)

const DM_SEARCH_MAX := 40

## The DM tools matching every word of `q` (lower case): [{"node", "text", "path", "tip"}], best first.
func dm_search_hits(q: String) -> Array:
	var words := q.split(" ", false)
	var strong: Array = []
	var weak: Array = []
	var seen := {}
	for t in dm_tabs.get_tab_count():
		_dm_search_walk(dm_tabs.get_tab_control(t), dm_tabs.get_tab_title(t), words, strong, weak, seen)
	return (strong + weak).slice(0, DM_SEARCH_MAX)

func _dm_search_walk(node: Node, path: String, words: PackedStringArray, strong: Array, weak: Array, seen: Dictionary) -> void:
	for ch in node.get_children():
		if not ch is Control:
			continue
		var body: bool = ch.has_meta("header")   # a section's body: folded sections are searched too
		if not ch.visible and not body:
			continue
		var here := path
		if body:
			for hb in (ch.get_meta("header") as Node).get_children():
				if hb.has_meta("section_title"):
					here = "%s › %s" % [path, str(hb.get_meta("section_title"))]
		var own := ""
		var tip := str(ch.tooltip_text)
		var target: Control = ch
		if ch is Button and ch.has_meta("section_title"):
			own = str(ch.get_meta("section_title"))
			tip = ""
		elif ch is OptionButton:
			var items: PackedStringArray = []
			for i in ch.item_count:
				items.append(ch.get_item_text(i))
			own = ch.text
			tip += " " + " ".join(items)
		elif ch is Button:
			own = ch.text
		elif ch is Label:
			own = ch.text
			# A label naming the control beside it: go to the whole row.
			if ch.get_parent() is HBoxContainer:
				target = ch.get_parent()
		elif ch is LineEdit:
			own = ch.placeholder_text
		elif ch is SpinBox or ch is HSlider or ch is ColorPickerButton:
			own = ""
		if own != "" or (tip != "" and not body):
			var o := own.to_lower()
			var all_text := (own + " " + tip).to_lower()
			var in_own := true
			var in_all := true
			for w in words:
				if not w in o:
					in_own = false
				if not w in all_text:
					in_all = false
			if in_all:
				var shown := own.strip_edges().replace("\n", " ")
				if shown == "":
					shown = tip.strip_edges().get_slice("\n", 0)
				if shown.length() > 70:
					shown = shown.substr(0, 67) + "…"
				var key := "%s|%s" % [shown, here]
				if not seen.has(key):
					seen[key] = true
					(strong if in_own else weak).append({"node": target, "text": shown, "path": here, "tip": tip.strip_edges()})
		_dm_search_walk(ch, here, words, strong, weak, seen)

## Go to a DM tool found by the search: clear the search, pick its tab, open the sections around it, scroll to
## it and flash it.
func dm_goto(node: Control) -> void:
	if not is_instance_valid(node):
		return
	dm_search.text = ""
	_on_dm_search("")
	var n: Node = node
	while n != null and n != dm_tabs:
		if n.get_parent() == dm_tabs:
			dm_tabs.current_tab = n.get_index()
		if n is Control and n.has_meta("header") and not n.visible:
			for hb in (n.get_meta("header") as Node).get_children():
				if hb is Button and hb.has_meta("section_body"):
					hb.emit_signal("pressed")
		n = n.get_parent()
	await get_tree().process_frame
	if not is_instance_valid(node):
		return
	var p: Node = node.get_parent()
	while p != null and p != dm_tabs:
		if p is ScrollContainer:
			p.ensure_control_visible(node)
			break
		p = p.get_parent()
	var tw := create_tween()
	for i in 2:
		tw.tween_property(node, "modulate", Color(1.6, 1.35, 0.7), 0.18)
		tw.tween_property(node, "modulate", Color.WHITE, 0.25)
	if node is LineEdit or node is SpinBox or node is OptionButton:
		node.grab_focus()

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
	if path.get_extension().to_lower() in ["dd2vtt", "uvtt", "df2vtt"]:
		_import_vtt(path)
		return
	var key = CharacterStore.import_background(path)
	if key == "":
		_flash("Could not read that image.")
		return
	# A file name that says its size ("Crypt_30x20.jpg") sizes the map for it straight away; the Align grid
	# window opens either way to check or fine-tune it.
	var cnt := BgAlign.parse_count(path.get_file())
	Session.request({"type": "dm_background", "key": key, "fit": bg_fit and cnt == Vector2i.ZERO})
	if cnt != Vector2i.ZERO:
		Session.request({"type": "dm_bg_rect", "rect": BgAlign.rect_from_count(cnt.x, cnt.y), "w": cnt.x, "h": cnt.y})
		_flash("The file name says %d × %d squares: the map is sized to fit. Fine-tune it in Align grid." % [cnt.x, cnt.y])
	if is_instance_valid(bg_library):
		bg_library.refill()
	_open_bg_align()

## A Universal VTT export (.dd2vtt, .uvtt): a new map with the picture lined up and its walls painted.
func _import_vtt(path: String) -> void:
	var p := VttImport.parse(FileAccess.get_file_as_string(path))
	if not p.ok:
		_flash("Couldn't import %s: %s." % [path.get_file(), p.error])
		return
	var key := CharacterStore.import_background_bytes(p.image, path.get_file().get_basename() + "." + str(p.ext), [0.0, 0.0, p.size.x, p.size.y])
	if key == "":
		_flash("Couldn't read the picture inside %s." % path.get_file())
		return
	Session.request({"type": "dm_load_map", "map": VttImport.to_map(p, key, path.get_file().get_basename())})
	var big: String = "" if (p.size.x <= BgAlign.MAX_MAP_W and p.size.y <= BgAlign.MAX_MAP_H) else " (cut to %d × %d: the most a map can be)" % [p.w, p.h]
	_flash("Imported %s: %d × %d squares%s, %d walls, %d doors and %d lights. The walls follow the picture's lines as whole squares; check them with the terrain outline." % [
		path.get_file(), int(ceil(p.size.x)), int(ceil(p.size.y)), big, p.walls, p.doors, int(p.get("lights", 0))])
	if is_instance_valid(bg_library):
		bg_library.refill()

func _on_files_dropped(files: PackedStringArray) -> void:
	if not Session.is_dm() or files.is_empty():
		return
	var f := str(files[0])
	var ext := f.get_extension().to_lower()
	if ext in CharacterStore.BG_EXTS or ext in ["dd2vtt", "uvtt", "df2vtt"]:
		_on_bg_file(f)
	else:
		_flash("Drop a picture (PNG, JPG, WEBP, BMP) or a .dd2vtt / .uvtt map to use it as the background.")

func _open_bg_align() -> void:
	if str(Session.vstate.get("bg", "")) == "":
		_flash("Upload a background picture first.")
		return
	if is_instance_valid(bg_align) and not bg_align.is_queued_for_deletion():
		bg_align.sync_from_state()
		return
	if mode != "":
		_user_cancel()
	# It lines the picture up on the flat map (MapStage2D): a 3D view goes back to 2D while it is open.
	align_from_3d = stage.is_3d()
	_set_view_3d(false, false)
	bg_align = BgAlignPanel.new(stage)
	ui.add_child(bg_align)
	bg_align.tree_exited.connect(func():
		if align_from_3d and is_inside_tree() and not is_queued_for_deletion():
			align_from_3d = false
			_set_view_3d.call_deferred(true, false))

func _open_bg_library() -> void:
	if is_instance_valid(bg_library) and not bg_library.is_queued_for_deletion():
		bg_library.refill()
		return
	bg_library = BgLibraryPanel.new(self)
	ui.add_child(bg_library)

func _align_open() -> bool:
	return is_instance_valid(bg_align) and not bg_align.is_queued_for_deletion()

func _send_grid_style() -> void:
	Session.request({"type": "dm_grid_style", "style": {"show": grid_show_chk.button_pressed, "color": "#" + grid_color_btn.color.to_html(false), "alpha": grid_alpha_sl.value}})

func _sync_grid_controls(st: Dictionary) -> void:
	if grid_show_chk == null:
		return
	var gs := BgAlign.clean_style(st.get("grid_style", {}))
	grid_show_chk.set_pressed_no_signal(gs.get("show", true))
	grid_color_btn.color = Color(gs.get("color", "#ffffff"))
	grid_alpha_sl.set_value_no_signal(float(gs.get("alpha", 0.22)))
	if align_btn:
		align_btn.disabled = str(st.get("bg", "")) == ""
	# The size boxes follow the map (Count and Crop in Align grid resize it), unless the DM is typing in one.
	var fo := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	for pair in [[map_w_spin, int(st.get("w", 0))], [map_h_spin, int(st.get("h", 0))]]:
		var sb: SpinBox = pair[0]
		if sb != null and fo != sb.get_line_edit():
			sb.set_value_no_signal(pair[1])

## "Receiving map 40%": a picture is downloading from the host.
func _on_bg_progress(_key: String, frac: float) -> void:
	if bg_prog_lbl == null:
		bg_prog_lbl = UIKit.lbl("", 15, Color.WHITE)
		bg_prog_lbl.add_theme_stylebox_override("normal", UIKit.sb(Color(0.05, 0.03, 0.09, 0.85), UIKit.GOLD_SOFT, 1, 6, 8))
		bg_prog_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ui.add_child(bg_prog_lbl)
	bg_prog_lbl.visible = frac < 1.0
	bg_prog_lbl.text = "Receiving map %d%%" % roundi(frac * 100.0)
	bg_prog_lbl.reset_size()
	var left := _left_edge()
	var right := _right_edge()
	bg_prog_lbl.position = Vector2(left + (right - left - bg_prog_lbl.size.x) * 0.5, (top_bar.size.y if top_bar else 0.0) + 64.0)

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
	var away_n: int = _away_picks().size()
	if away_n > 0:
		var an = UIKit.lbl("Awards also go to the %d away character%s ticked below." % [away_n, "" if away_n == 1 else "s"], 12, UIKit.GOOD)
		an.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		pv.add_child(an)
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
	# The calendar: day and time, raids and season bosses (GameCalendar).
	pv = UIKit.section(ptab, "Calendar", "dm.party.calendar", true)
	var cal_l := UIKit.lbl(GameCalendar.short_label(Session.state), 13, UIKit.MUTED)
	cal_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pv.add_child(cal_l)
	pv.add_child(UIKit.btn("📅 Calendar and challenges…", func(): _open_calendar(),
		"Move time on, switch raids and season bosses on or off, let the time of day set the light, or bring a raid or boss now"))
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
		if Session.vengine.prepares_spells(c):
			row.add_child(UIKit.btn("📖", func(): _open_prepare(cid),
				"Change %s's prepared spells yourself (the DM can at any time).%s" % [c.name, " Their player may still change them once." if c.get("prep_open", false) else ""]))
		if Session.campaign_name != "":
			row.add_child(UIKit.btn("💤", func(): Session.request({"type": "dm_roster", "op": "away", "cid": cid}),
				"Send %s away: off the map and onto the away list, kept exactly as they are now (with any familiar or steed). For a player who can't make it." % c.name))
		pv.add_child(row)
	pv.add_child(UIKit.btn("📖 Let %s re-prepare" % who, func(): Session.request(_pc_req({"type": "dm_prepare"})),
		"Players change their prepared spells once after each long rest. This gives the selected characters (or the whole party) one more change now."))
	_build_away(ptab)
	_build_save_box(ptab)
	_build_players(ptab)
	_build_net_help(ptab)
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

## Party tab: who is connected, with Kick and Kick and bar; who is barred; the more-characters switch; the table view.
func _build_players(ptab: VBoxContainer) -> void:
	var pv := UIKit.section(ptab, "Connected players", "dm.party.players", true)
	if _can_pop_out():
		var pop := UIKit.btn("📺 Pop out the table view", _pop_out_table_view, POP_OUT_TIP)
		pv.add_child(pop)
	for pid in Session.players:
		var p: Dictionary = Session.players[pid]
		var row := UIKit.hbox(4)
		var chars: Array = []
		for cid in p.get("cids", []):
			chars.append(str(Session.state.combatants.get(cid, {}).get("name", "?")))
		var l := UIKit.lbl("• %s%s" % [str(p.name), ("  ·  " + ", ".join(chars)) if not chars.is_empty() else ""], 14)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		UIKit.expand(l)
		row.add_child(l)
		if p.get("watch", false) and Session.is_server():
			row.add_child(UIKit.btn("Close", func(): Session.close_table_view(), "Close the table view window"))
		elif int(pid) != 1 and Session.is_server():
			var id := int(pid)
			var nm := str(p.name)
			row.add_child(UIKit.btn("Kick", func(): Session.request({"type": "dm_kick", "pid": id}),
				"Disconnect %s. Their character stays on the map under your control, and they can join again." % nm))
			row.add_child(UIKit.btn("Bar", func(): _confirm_bar(id, nm),
				"Kick %s and keep them out (that name, and the characters they played) until you close the game." % nm))
		pv.add_child(row)
	if not Session.is_server():
		return
	for key in Session.barred.names:
		var nm := str(Session.barred.names[key])
		var row := UIKit.hbox(4)
		var l := UIKit.lbl("⛔ %s is barred until the game closes" % nm, 13, UIKit.MUTED)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		UIKit.expand(l)
		row.add_child(l)
		row.add_child(UIKit.btn("Let back in", func(): Session.request({"type": "dm_unbar", "name": nm}), "Allow %s to join again" % nm))
		pv.add_child(row)
	var ex := UIKit.check("Players may bring more than one character", Session.allow_extra(),
		func(on): Session.request({"type": "dm_allow_extra", "on": on}))
	ex.tooltip_text = "Checked when a player joins: their Join screen can add more characters (up to %d each), say a friend's without a computer, played from the same machine. They come along only while this is ticked.\n(You can always hand any creature to a player with the owner picker.)" % Session.MAX_CHARS
	pv.add_child(ex)
	if Session.game_password != "":
		pv.add_child(UIKit.lbl("🔒 Players need the password to join.", 12, UIKit.MUTED))

func _confirm_bar(pid: int, nm: String) -> void:
	var dlg = ConfirmationDialog.new()
	dlg.title = "Bar %s?" % nm
	dlg.dialog_text = "%s is disconnected and can't join again, under that name or with the characters they played, until you close this game. Their character stays on the map under your control.\nYou can let them back in from this tab." % nm
	dlg.dialog_autowrap = true
	dlg.min_size = Vector2i(460, 0)
	dlg.ok_button_text = "Kick and bar"
	dlg.confirmed.connect(func():
		Session.request({"type": "dm_kick", "pid": pid, "bar": true})
		dlg.queue_free())
	dlg.canceled.connect(dlg.queue_free)
	ui.add_child(dlg)
	dlg.popup_centered()

## Party tab: how players reach this game: the addresses to hand out, what the router said about UPnP, and
## what to do when it can't help (port forwarding or Tailscale).
func _build_net_help(ptab: VBoxContainer) -> void:
	if not Session.is_server() or Session.net_info.is_empty():
		return
	var ni: Dictionary = Session.net_info
	var port := int(ni.get("port", Session.DEFAULT_PORT))
	var pv := UIKit.section(ptab, "Players outside your home", "dm.party.net", true)
	var up := str(ni.get("upnp", "off"))
	var lines: Array = []
	match up:
		"trying":
			lines.append("⏳ Asking your router to open port %d…" % port)
		"open":
			lines.append("✅ Your router opened port %d. Players outside your home join with:" % port)
		"behind":
			lines.append("⚠ %s%s." % [str(ni.why).left(1).to_upper(), str(ni.why).substr(1)])
		"failed":
			lines.append("⚠ Couldn't open port %d on your router: %s." % [port, str(ni.why)])
		_:
			lines.append("Your router wasn't asked to open the port (the Host screen's UPnP box was off).")
	var l := UIKit.lbl("\n".join(lines), 13, UIKit.GOOD if up == "open" else UIKit.INK)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pv.add_child(l)
	if up == "open" and str(ni.get("public", "")) != "":
		_address_row(pv, "%s:%d" % [str(ni.public), port], "Your public address: give it to players outside your home")
	for ip in ni.get("local", []):
		_address_row(pv, "%s:%d" % [str(ip), port], ("Tailscale: players on your tailnet use this" if Session.is_tailscale(str(ip)) else "Players on your home network use this"))
	if up != "open":
		var help := UIKit.lbl("Players outside your home can still get in two ways:\n• Forward UDP port %d on your router to this computer (search \"port forward\" with your router's make).\n• Or everyone installs Tailscale (free) and joins your tailnet; players then use your 100.x address above." % port, 12, UIKit.MUTED)
		help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		pv.add_child(help)
		if up in ["failed", "behind"]:
			pv.add_child(UIKit.btn("Try UPnP again", func(): Session.open_port(port), "Ask your router again to open port %d" % port))

func _address_row(parent: Control, addr: String, tip: String) -> void:
	var row := UIKit.hbox(4)
	var l := UIKit.lbl(addr, 14, UIKit.GOLD)
	l.tooltip_text = tip
	l.mouse_filter = Control.MOUSE_FILTER_PASS
	UIKit.expand(l)
	row.add_child(l)
	row.add_child(UIKit.btn("Copy", func():
		DisplayServer.clipboard_set(addr)
		_flash("Copied %s." % addr), "Copy %s (%s)" % [addr, tip.to_lower()]))
	parent.add_child(row)

## A DM request aimed at the selected PCs (none selected: the server uses the whole party).
func _pc_req(req: Dictionary) -> Dictionary:
	var ids: Array = _selection().filter(func(id): return _find(id).get("kind", "") == "pc")
	if not ids.is_empty():
		req.cids = ids
	var away := _away_picks()
	if not away.is_empty():
		req.away = away
	return req

## The away characters ticked for awards (ids of characters that have since come back are dropped).
func _away_picks() -> Array:
	if not Session.is_server() or dm_away_sel.is_empty():
		return []
	var away := {}
	for r in Session.roster_rows():
		if r.away:
			away[r.id] = true
	for id in dm_away_sel.keys():
		if not away.has(id):
			dm_away_sel.erase(id)
	return dm_away_sel.keys()

## Party tab: the characters of this game that aren't on the map (their players haven't joined, or the DM
## sent them away). Ticked ones are included in XP, level, downtime and loot awards.
func _build_away(ptab: VBoxContainer) -> void:
	if not Session.is_server() or Session.campaign_name == "":
		return
	var rows: Array = Session.roster_rows().filter(func(r): return r.away)
	if rows.is_empty():
		return
	var pv := UIKit.section(ptab, "Away (%d)" % rows.size(), "dm.party.away", true,
		"Characters of this game that aren't on the map. Each comes back exactly as it was left when its player joins.")
	var note = UIKit.lbl("Tick a character to include it in XP, level, downtime and loot awards. Its player gets them on joining.", 12, UIKit.MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pv.add_child(note)
	for r in rows:
		var id: String = r.id
		var nm: String = r.name
		var line = UIKit.hbox(4)
		var info := "%s  L%d  ·  %d/%d HP" % [nm, int(r.level), int(r.hp), int(r.max_hp)]
		if Session.advancement() == "xp":
			info += "  ·  %s XP" % CharacterSheet._thousands(int(r.xp))
		if int(r.pending) > 0:
			info += "  ·  ⬆%d" % int(r.pending)
		if int(r.companions) > 0:
			info += "  ·  +%d companion%s" % [int(r.companions), "" if int(r.companions) == 1 else "s"]
		info += "\n%s" % (("played by %s" % r.player) if str(r.player) != "" else "the DM's character")
		var tick = UIKit.check("", dm_away_sel.has(id), func(on):
			if on: dm_away_sel[id] = true
			else: dm_away_sel.erase(id)
			_refresh_dm.call_deferred())
		tick.tooltip_text = "Include %s in awards (XP, levels, downtime, loot)" % nm
		line.add_child(tick)
		var il = UIKit.lbl(info, 13, UIKit.GOOD if int(r.pending) > 0 else UIKit.INK)
		il.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		UIKit.expand(il)
		line.add_child(il)
		line.add_child(UIKit.btn("Bring in", func(): Session.request({"type": "dm_roster", "op": "enter", "id": id}),
			"Put %s on the map under your control, as they were left. Their player takes over by joining; or hand them to someone with the owner picker." % nm))
		line.add_child(UIKit.btn("✕", func(): _confirm_forget(id, nm), "Drop %s from this game for good" % nm))
		pv.add_child(line)

func _confirm_forget(id: String, nm: String) -> void:
	var dlg = ConfirmationDialog.new()
	dlg.title = "Drop %s from this game?" % nm
	dlg.dialog_text = "%s will no longer be part of \"%s\": its hit points, spent slots and place in this game are forgotten.\nThe player's own character file is not touched, so they can join again as a newcomer." % [nm, Session.campaign_name]
	dlg.dialog_autowrap = true
	dlg.min_size = Vector2i(460, 0)
	dlg.ok_button_text = "Drop from the game"
	dlg.confirmed.connect(func():
		Session.request({"type": "dm_roster", "op": "forget", "id": id})
		dlg.queue_free())
	dlg.canceled.connect(dlg.queue_free)
	ui.add_child(dlg)
	dlg.popup_centered()

## Party tab: when the game was last saved, and a button to save it now.
func _build_save_box(ptab: VBoxContainer) -> void:
	if not Session.is_server():
		return
	var pv := UIKit.section(ptab, "Saved game", "dm.party.save", true)
	var text := "A solo game isn't saved. Host a game to keep it under its name."
	var col: Color = UIKit.MUTED
	if Session.campaign_name != "":
		var ls: Dictionary = Session.last_save
		if not ls.ok:
			text = "⚠ Not saved: %s. Retrying every minute; the last good save%s is untouched." % [str(ls.error), (" (%s)" % UIKit.when_text(int(ls.t))) if int(ls.t) > 0 else ""]
			col = UIKit.BAD
		elif int(ls.t) > 0:
			text = "💾 \"%s\" saved %s. Saves itself every minute, after each fight and when you leave." % [Session.campaign_name, UIKit.when_text(int(ls.t))]
		else:
			text = "💾 \"%s\" saves itself every minute, after each fight and when you leave." % Session.campaign_name
	var l = UIKit.lbl(text, 12, col)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pv.add_child(l)
	if Session.campaign_name != "":
		var srow = UIKit.hbox(4)
		srow.add_child(UIKit.expand(UIKit.btn("Save now", func(): Session.request({"type": "dm_save"}),
			"Write the whole game to disk now: every scene, every character as it stands (on the map or away), the shop and your settings. Host \"%s\" again to carry on from here." % Session.campaign_name)))
		srow.add_child(UIKit.expand(UIKit.btn("Export…", _export_dialog,
			"Save the whole game as one .%s file to move it to another computer: scenes, maps, characters, custom monsters, pictures, handouts and notes. Import it from the Host screen there." % CharacterStore.EXPORT_EXT)))
		pv.add_child(srow)

## Pick where to write the exported game (Session.export_campaign).
func _export_dialog() -> void:
	var fd := FileDialog.new()
	fd.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.use_native_dialog = true
	fd.filters = PackedStringArray(["*.%s ; Dicehollow campaign" % CharacterStore.EXPORT_EXT])
	fd.current_file = "%s.%s" % [Session.campaign_name.validate_filename(), CharacterStore.EXPORT_EXT]
	fd.file_selected.connect(func(path): Session.export_campaign(path); fd.queue_free())
	fd.canceled.connect(fd.queue_free)
	add_child(fd)
	fd.popup_centered_ratio(0.6)

# ================================================================ character sheets & levelling

## Can this peer read that creature's sheet? Party members read each other's; the DM reads everyone's.
func _can_view_sheet(c: Dictionary) -> bool:
	return not c.is_empty() and c.kind == "pc" and Session.sheets.has(c.id) and (_dm() or c.team == "party" or _can_control(c))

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
	var note := "Drawing or putting away a weapon is an object interaction (one free a turn, each more an action); a shield on or off takes an action; dropping is free. Armor and attunement wait until after the fight." if Session.vstate.in_combat else ""
	return {"live": c, "copyable": int(c.get("owner", 1)) != Session.my_peer(), "editable": mine, "advancement": Session.advancement(), "history": local.get("history", []),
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
		if Session.pending_levels(cid) <= 0 and not _dm():
			_flash("No level to take yet: %s" % ("earn more XP." if Session.advancement() == "xp" else "the DM grants levels."))
			return null
		if Session.vstate.in_combat and not _dm():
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

## Characters from before the alignment picker: ask their player once, in a window they can put off ("Not now"
## stops it for good, set_alignment with code ""). Off in test runs unless a test turns it on.
var ask_alignment := not _test_run()
var _align_shown := {}
var _align_dlg: Control

func _alignment_check() -> void:
	if not ask_alignment or is_instance_valid(_align_dlg):
		return
	for cid in Session.sheets:
		var c: Dictionary = Session.vengine.C(cid)
		if c.is_empty() or c.kind != "pc" or not _can_control(c) or (_dm() and int(c.owner) != 1):
			continue
		var sh: Dictionary = Session.sheets[cid]
		if bool(c.get("align_asked", false)) or _align_shown.has(cid) or not Rules.alignment_missing(sh):
			continue
		_align_shown[cid] = true
		var acid: String = cid
		_align_dlg = UIKit.alignment_dialog(ui, str(c.name), str(sh.get("alignment", "")), func(code: String):
			Session.request({"type": "set_alignment", "cid": acid, "code": code}))
		return

func _on_sheets_changed() -> void:
	_alignment_check.call_deferred()
	if is_instance_valid(sheet_win) and Session.sheets.has(sheet_cid):
		sheet_win.rebuild(Session.sheets[sheet_cid], _sheet_opts(sheet_cid))
	# Tell a player when one of their characters can level up.
	for cid in Session.sheets:
		var c: Dictionary = Session.vengine.C(cid)
		if c.is_empty() or not _can_control(c) or (_dm() and int(c.owner) != 1):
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
	# The screen catches up with the game: it only reads it, so all of it is one read-only spell (see _refresh_ui).
	var eng_m: CombatEngine = Session.vengine
	if eng_m != null:
		eng_m.memo_open()
	_on_state_in(events)
	if eng_m != null:
		eng_m.memo_close()

func _on_state_in(events: Array) -> void:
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
	stage.set_state(Session.vstate)
	Music.follow(Session.vstate)
	_refresh_gear_windows()
	_update_fog()
	_sync_tokens(events)
	event_queue.append_array(events)
	if not playing:
		_play_events()
	_refresh_ui()
	_refresh_usable()
	_hint_tick(events)
	_alignment_check.call_deferred()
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
	stage.shift(d)
	MapStream.shift_in_place(event_queue, d)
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
		var ghost: bool = _is_hidden(c.id)
		# A piece on its way somewhere (walking, or events still playing) is left where it is.
		var place: bool = not stage.has_creature(c.id) or (not moving.has(c.id) and not playing)
		stage.put_creature(c, Vector2(c.pos), {"seat": _seat_of(c),
			"squeeze": Session.vengine != null and Session.vengine.squeezed(c), "ghost": ghost,
			"visible": (not fog_preview) if ghost else _seen(c), "place": place})
	for id in stage.creature_ids():
		if not seen.has(id):
			stage.remove_creature(id)
	stage.restack(_stack_rank)   # bodies first, then the unconscious, the standing, and riders last

## Who a creature is, when several share a square: the higher number is drawn on top (MapStage.restack).
const STACK_BODY := 0    # dead, or away in Maze's demiplane: under everyone
const STACK_DOWN := 1    # unconscious
const STACK_UP := 2
const STACK_ABOVE := 3   # a rider over its mount, a Rope Trick ghost over whoever stands below

func _stack_rank(c: Dictionary) -> int:
	var eng: CombatEngine = Session.vengine
	if c.get("dead", false) or c.get("death", {}).get("dead", false) or (eng != null and eng.in_maze(c)):
		return STACK_BODY
	if eng != null and (c.has("mount") or eng.in_rope(c)):
		return STACK_ABOVE
	if eng != null and (eng.has_cond(c, "unconscious") or (int(c.get("hp", 1)) <= 0 and not eng.beyond_death(c))):
		return STACK_DOWN
	return STACK_UP

## Fog of war for this screen. Players see what their side (or, with vision not shared, their own
## characters) can see; the DM sees everything, with the party's blind spots shaded, unless previewing.
func _update_fog() -> void:
	var eng_m: CombatEngine = Session.vengine
	if eng_m != null:
		eng_m.memo_open()
	_update_fog_in()
	if eng_m != null:
		eng_m.memo_close()

func _update_fog_in() -> void:
	var eng: CombatEngine = Session.vengine
	# Light and darkness, shaded on the map (see Lighting).
	# Players see it through their characters' eyes (darkvision lifts the shade); the DM sees the true light,
	# or the party's view when previewing the fog.
	if Lighting.all_bright(eng):
		stage.set_light(PackedByteArray())
	elif Session.is_dm() and not fog_preview:
		stage.set_light(Lighting.grid(eng))
	else:
		stage.set_light(Lighting.view_grid(eng, Fog.sources(eng, 0 if Session.is_dm() or Session.watching else Session.my_peer())))
	if Session.is_dm():
		var party: Dictionary = Fog.view_for(eng, 0)
		fog_view = party if fog_preview else {}
		stage.set_fog(party, not fog_preview, not fog_preview, not fog_preview)
	else:
		fog_view = Fog.view_for(eng, 0 if Session.watching else Session.my_peer())   # the table view: the whole party's eyes
		stage.set_fog(fog_view, false, false, false)
	stage.redraw_changed()   # only what changed is drawn again
	# Players lose sight of (and their selection of) a creature that slips into the fog.
	if not fog_view.is_empty() and selected_cid != "" and not _seen(_find(selected_cid)):
		selected_cid = ""

## Whether this screen may show creature c (always true with no fog).
func _seen(c: Dictionary) -> bool:
	return c.is_empty() or Fog.sees(fog_view, Session.vengine, c)

func _play_events() -> void:
	playing = true
	while not event_queue.is_empty() or stage.walking():
		if event_queue.is_empty():
			# Nothing more to play yet: let the walks finish (new events may come in meanwhile).
			await _walks_done(true)
			continue
		var e: Dictionary = event_queue.pop_front()
		# Walks outside a fight play together (the party walks as one); anything else waits for them to end.
		if not str(e.get("t", "")) in ["move", "log"]:
			await _walks_done()
		match e.get("t", ""):
			"log":
				log_rt.append_text("\n" + str(e.text))
			"cal_alert":
				# A warning of a raid or a season boss, or its arrival (GameCalendar).
				_show_banner(str(e.get("text", "")))
				Sfx.play("danger" if str(e.get("kind", "")) == "warn" else "combat_start", 0.0)
			"move":
				if stage.has_creature(str(e.cid)):
					var travel: bool = not Session.vstate.get("in_combat", false)
					var step := WALK_STEP
					if travel:
						# Everyone in this group of walks keeps the same pace, so a column stays a column:
						# quick, and a long trip still takes at most TRAVEL_MAX.
						if not stage.walking():
							_group_step = clampf(TRAVEL_MAX / maxf(1.0, float(_group_len(e))), 0.02, TRAVEL_STEP)
						step = _group_step
					stage.walk(str(e.cid), e.path, step)
					if not travel:
						await _walks_done()
			"teleport":
				if stage.has_creature(str(e.cid)):
					Sfx.play("teleport")
					await stage.blink_to(str(e.cid), Vector2(e.to))
			"objfloat":
				_spawn_float({"pos": e.pos, "text": e.text, "color": "#ffb347"})
				await get_tree().create_timer(0.1).timeout
			"float":
				_spawn_float(e)
				Sfx.play(_float_sfx(e))
				_check_hurt(str(e.get("cid", "")), str(e.get("text", "")))
				# A kill is a big moment: a beat longer before the next thing happens.
				await get_tree().create_timer(0.35 if str(e.get("text", "")) in ["Slain", "Dead"] else 0.12).timeout
			"fx":
				var snd = str(e.get("sfx", _fx_sfx(e)))
				Sfx.play(snd)
				# Projectiles hold the next event (usually the damage number) until they land.
				var wait = _spawn_fx(e, snd)
				await get_tree().create_timer(maxf(0.14, wait)).timeout
			"undo":
				# The DM took a step back: rolls still showing were for something that no longer happened.
				if dice_tray != null:
					dice_tray.mark_undone()
				Sfx.play("click", 0.0)
			"dice":
				# The roll as one line by the token (polish chat 4); a natural 20 holds the game a moment.
				if _roll_toast(e):
					await get_tree().create_timer(0.35).timeout
				if _show_dice(e):
					Sfx.play("dice")
					# Attacks, saves and checks: hold the result (the log line, HIT/Miss) until the dice land.
					if str(e.get("kind", "d20")) == "d20":
						await get_tree().create_timer(DiceTray.ROLL_TIME * 0.85).timeout
			"sfx":
				Sfx.play(str(e.get("name", "")))
				var cast_cid := str(e.get("cid", ""))
				if stage.has_creature(cast_cid) and e.get("name", "") == "cast" and stage.creature_shown(cast_cid):   # never where an unseen caster stands
					stage.fx_cast_circle(stage.creature_center(cast_cid), Color("#c8a0ff"))
	playing = false
	for c in Session.vstate.combatants.values() + (Session.vstate.get("reserve", {}).values() if Session.is_dm() else []):
		if stage.has_creature(c.id):
			stage.place_creature(c.id, Vector2(c.pos))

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
	if roller.is_empty() or (not stage.creature_shown(str(e.get("cid", ""))) and not mine_target):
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
	# Music on/off (its volume is in Options on the main menu).
	var music_btn: Button = UIKit.btn("", func(): Music.toggle_muted(), "Music and ambience on/off (volume: Options on the main menu)")
	music_btn.name = "MusicToggle"
	music_btn.custom_minimum_size = Vector2(40, 0)
	h.add_child(music_btn)
	var msync = func():
		music_btn.text = "🎵"
		music_btn.modulate = Color.WHITE if not Music.muted and Music.volume > 0.0 else Color(1, 1, 1, 0.45)
	msync.call()
	Music.settings_changed.connect(msync)
	h.tree_exiting.connect(func(): Music.settings_changed.disconnect(msync))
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
	var cid := str(e.get("cid", ""))
	var spot: Vector2
	if e.has("pos"):
		# A number over an object (MapObjects damage): on that square, not on a creature.
		if not Fog.cell_visible(fog_view, Session.vengine, e.pos):
			return
		cid = ""
		spot = Vector2(e.pos)
	elif stage.creature_shown(cid):
		spot = stage.creature_spot(cid)
	else:
		return
	var text := str(e.text)
	var crit: bool = text.begins_with("-") and str(e.get("color", "")).to_lower() == "#ffd166"
	stage.float_text(spot, text, Color(e.get("color", "#ffffff")), crit)
	_float_vfx(e, cid, spot)

## Hit sparks, heal motes and death puffs that go with a floating number or label. cid: the creature it is
## over, or "" for a number over an object on the square at `spot`.
func _float_vfx(e: Dictionary, cid: String, spot: Vector2) -> void:
	var text = str(e.get("text", ""))
	var col = str(e.get("color", "")).to_lower()
	var pos: Vector2 = stage.creature_center(cid) if cid != "" else spot + Vector2(0.5, 0.5)
	if text.begins_with("-"):
		var crit = col == "#ffd166"
		var spark = Color("#ffd166") if crit else _last_hit_col
		stage.fx_hit(pos, spark, crit)
		if cid != "":
			stage.hit_react(cid, Color(1, 0.3, 0.25), 2.0 if crit else 1.0)
		if crit:
			stage.shake(8.0)
	elif text.begins_with("+"):
		stage.fx_burst(pos, Color(col), "heal")
	elif text in ["Down!", "Slain", "Dead"]:
		stage.fx_death(pos)
	elif text == "Nat 20!":
		stage.fx_burst(pos, Color("#ffd166"), "radiant")

## The middle (a point, in squares) of whichever creature's piece has its top-left on this cell, or of the cell itself.
func _center_at(p) -> Vector2:
	var cid := _piece_at(p)
	if cid != "":
		return stage.creature_center(cid)
	return Vector2(Vector2i(Vector2(p))) + Vector2(0.5, 0.5)

## The creature (its id, or "") in cell `p`, for effects aimed at that square: whoever is standing there before
## a rider, a ghost up a rope, someone unconscious, and last of all a body.
func _piece_at(p) -> String:
	var cell = Vector2i(Vector2(p))
	var best := ""
	var best_want := -1
	const WANT := [0, 1, 3, 2]   # by stack rank: standing first, then above, down, body
	for c in Session.vstate.combatants.values():
		if Vector2i(Vector2(c.pos)) == cell and stage.has_creature(c.id):
			var want: int = WANT[_stack_rank(c)]
			if want > best_want:
				best_want = want
				best = c.id
	return best

## What a creature sits on, if not the ground of its square: {"mount": its mount's id}, or up in a Rope Trick
## space {"rope": how many are up there before it}. The stage works out where that puts its piece.
func _seat_of(c: Dictionary) -> Dictionary:
	var eng: CombatEngine = Session.vengine
	if eng == null:
		return {}
	if c.has("mount") and not eng.mount_of(c).is_empty():
		return {"mount": str(c.mount)}
	if not eng.in_rope(c):
		return {}
	var i := 0
	for o in eng.rope_occupants(eng.rope_space(c)):
		if o.id == c.id:
			break
		i += 1
	return {"rope": i}

## Whoever the pointer is on: a creature up in a Rope Trick space or a rider if it is over that creature's
## (smaller) piece, otherwise whoever stands in `cell` (for a mounted pair, the mount).
func _creature_at_pointer(cell: Vector2i) -> Dictionary:
	var eng: CombatEngine = Session.vengine
	# In 3D the pointer can be on a piece itself: then it is that one, whoever shares its square.
	if pointer_cid != "" and Vector2i(pointer_at.floor()) == cell:
		var on: Dictionary = eng.C(pointer_cid)
		if not on.is_empty() and not on.get("dead", false) and _seen(on):
			return on
	for c in Session.vstate.combatants.values():
		var small: bool = eng.in_rope(c) or (c.has("mount") and not eng.mount_of(c).is_empty())
		if small and not c.get("dead", false) and stage.pointer_on_creature(c.id) and _seen(c):
			return c
	var o: Dictionary = eng.creature_at(cell)
	# Someone on their feet before someone unconscious, should they share the square.
	if not o.is_empty() and _stack_rank(o) == STACK_DOWN:
		for q in Session.vstate.combatants.values():
			if _stack_rank(q) == STACK_UP and eng.alive(q) and cell in eng.occupied_cells(q) and _seen(q):
				return q
	return o if _seen(o) else {}

## Who action `a` would pick in `cell`. Raising the dead (Revivify and the like) picks the body there, even with
## someone standing on it; everything else picks the living (_creature_at_pointer never finds a body).
func _target_at(cell: Vector2i, a: Dictionary) -> Dictionary:
	if str(a.get("target", "")) == "ally_dead":
		var eng: CombatEngine = Session.vengine
		var body := {}
		for q in Session.vstate.combatants.values():
			if q.get("death", {}).get("dead", false) and cell in eng.occupied_cells(q) and _seen(q):
				# Two bodies in one square: the one this action can actually raise.
				if _valid_target(eng.C(control_cid), a, q):
					return q
				body = q
		if not body.is_empty():
			return body
	return _creature_at_pointer(cell)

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
			stage.lunge(_piece_at(e.from), to - from)   # the attacker steps into its swing and back
			stage.fx_melee(from, to, style if style in Vfx.MELEE_STYLES or style in Vfx.MAGIC else "sword", col)
			return 0.12
		"bolt":
			return stage.fx_projectile(from, to, style, col)
		"area":
			var cells: Array = e.get("cells", [])
			if cells.is_empty():
				cells = [e.to]
			stage.fx_area(to, cells, col, style)
			if cells.size() >= 9:
				stage.shake(5.0)
		"burst":
			stage.fx_burst(to, col, style)
	return 0.0

# ================================================================ UI refresh

func _can_control(c: Dictionary) -> bool:
	if c.is_empty():
		return false
	if _player_view():
		# A solo adventurer plays the party (their heroes and their companions), not the monsters.
		return int(c.owner) == Session.my_peer() and str(c.get("team", "")) == "party"
	return Session.is_dm() or int(c.owner) == Session.my_peer()

## Solo Adventure mode (no DM, no network): the person at the keyboard is the host, so the game treats them as
## the DM, but the screen shows the player's side: the DM tools are hidden, the fog is the party's view and
## only the party can be controlled. Admin mode (☰ View) brings the DM tools back, as a debug panel.
func _solo_adventure() -> bool:
	return Session.is_dm() and Session.is_solo() and Adventure.on(Session.vstate)

func _player_view() -> bool:
	return not admin_on and _solo_adventure()

## Whether this screen shows the DM's side of things (the DM, unless in a solo adventure's player view).
func _dm() -> bool:
	return Session.is_dm() and not _player_view()

## Admin mode in a solo adventure: the DM tools and the DM's powers on screen, for fixing or testing things.
## Off again, the fog goes back to the party's view.
func _set_admin(on: bool) -> void:
	admin_on = on
	Session.admin_mode = on
	_ui_set("adv_admin", on)
	if not on:
		fog_preview = true
		if mode != "":
			_cancel_mode()
		selected_ids = []
		# With no DM at the table, the monsters have to play themselves.
		if not Session.auto_monsters:
			Session.request({"type": "dm_auto_monsters", "on": true})
	if fog_preview_chk != null:
		fog_preview_chk.set_pressed_no_signal(fog_preview)
	dm_shown = on
	_apply_panels()
	_update_fog()
	_sync_tokens([])
	_inspect_key = "~"
	_refresh_ui()
	_flash("Admin mode on: the DM tools are back (F1 hides them). The fog still shows the party's view; untick \"Preview the players' view\" on the Map tab to see everything." if on
		else "Admin mode off: you see what the party sees.")

## The HUD after a change. It only reads the game, so it runs as a read-only spell (EngineBase.memo_open): the light
## map and lines of sight are worked out once for all its parts.
func _refresh_ui() -> void:
	var eng_m: CombatEngine = Session.vengine
	if eng_m != null:
		eng_m.memo_open()
	_refresh_ui_in()
	if eng_m != null:
		eng_m.memo_close()

func _refresh_ui_in() -> void:
	var eng: CombatEngine = Session.vengine
	var st: Dictionary = Session.vstate
	# Who do I control right now?
	var cur = eng.current()
	if st.in_combat and _can_control(cur):
		control_cid = cur.id
	elif not _can_control(eng.C(control_cid)):
		control_cid = ""
		# Your character first; failing that, a creature you run (a familiar, a steed).
		for want_pc in [true, false]:
			for c in st.combatants.values():
				if control_cid == "" and int(c.owner) == Session.my_peer() and not c.dead and (c.kind == "pc") == want_pc and (Session.role != "dm" or c.kind == "pc"):
					control_cid = c.id
	if st.in_combat and not cur.is_empty() and cur.id != last_turn_id:
		last_turn_id = cur.id
		if _can_control(cur) and not _dm() or (_dm() and cur.kind == "pc" and int(cur.owner) == 1):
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
		_sync_grid_controls(st)
		if _align_open():
			bg_align.sync_from_state()
	title_lbl.text = str(st.get("name", "Dicehollow"))
	round_lbl.text = ("Round %d — %s's turn" % [st.round, cur.get("name", "")]) if st.in_combat else ("Exploration (no combat)" + ("  •  You are the DM" if _dm() else ""))
	if Adventure.on(st):
		round_lbl.text += _adventure_status(st)
	_refresh_clock(st)
	if is_instance_valid(world_win) and world_panel != null:
		world_panel.refresh()
	_refresh_game_over(st)
	if saves_btn != null:
		saves_btn.visible = _can_use_slots()
	if paint_btn != null:
		paint_btn.visible = Session.can_paint(Session.my_peer())
	_reset_hurt()
	_refresh_initiative()
	_refresh_card()
	_refresh_hotbar()
	_refresh_inspect()
	_refresh_highlights()
	# Keep the hover tip true to the new state (an enemy stepped up, a resource was spent).
	if tip.visible and stage.marks.hover.x >= 0:
		_preview_at(stage.marks.hover)
	_check_pending_hit()
	_check_pending_fix()
	_refresh_undo()
	_refresh_beans()
	_refresh_deck()
	_refresh_calls()
	if is_instance_valid(sheet_win) and not Session.vengine.C(sheet_cid).is_empty():
		sheet_win.update_live(Session.vengine.C(sheet_cid), Session.pending_levels(sheet_cid))
	_refresh_scenes()
	_refresh_restcast()
	_refresh_prepare()
	if places_btn != null:
		places_btn.visible = not _places().is_empty()
	if is_instance_valid(places_win) and not places_win.is_queued_for_deletion() and str(_places()) != str(places_win.get_meta("rows", "")):
		places_win.set_meta("rows", str(_places()))
		_fill_places_list()
	if dm_tabs != null and dm_tabs.get_tab_title(dm_tabs.current_tab) == "Party":
		_refresh_dm()
	_refresh_phone()

## Whose roll-fixing settings the menu shows: the selected character if you control it (the DM picks one
## to change), otherwise the creature you're playing.
func _fix_target() -> Dictionary:
	var sel: Dictionary = Session.vengine.C(selected_cid)
	if not sel.is_empty() and sel.kind == "pc" and _can_control(sel):
		return sel
	return Session.vengine.C(control_cid)

const FIX_MODES := ["ask", "auto", "never"]
const FIX_MODE_TEXT := {"ask": "ask me", "auto": "automatic", "never": "off"}

func _fix_item_text(id: String, mode: String) -> String:
	return "%s:  %s" % [str(EngineBase.FIX_NAMES.get(id, id)), str(FIX_MODE_TEXT.get(mode, mode))]

## The menu of ask-first abilities (reaction spells, Lucky and the like) for the creature this player controls:
## each is set to "ask me" (the game asks each time), "automatic" (the game decides) or "off" (never used, no
## question). Clicking an entry moves it on to the next setting; each entry's metadata is [id, mode].
func _fill_fix_menu(pm: PopupMenu) -> void:
	pm.clear()
	var c: Dictionary = _fix_target()
	if c.is_empty() or c.kind != "pc":
		pm.add_item("No character selected")
		pm.set_item_disabled(0, true)
		return
	pm.add_separator("%s: click to change (ask me / automatic / off)" % str(c.name))
	var i := 1
	for id in EngineBase.fix_owned(c):
		var mode: String = EngineBase.fix_mode(c, str(id))
		pm.add_item(_fix_item_text(str(id), mode), i)
		var idx := pm.get_item_index(i)
		pm.set_item_metadata(idx, [str(id), mode])
		pm.set_item_tooltip(idx, "Ask me: the game stops and asks before using it. Automatic: the game uses it when it judges it worth it. Off: never used and never asked about, until you switch it back.")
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
		fix_row = HFlowContainer.new()
		fix_row.add_theme_constant_override("h_separation", 8)
		fix_row.add_theme_constant_override("v_separation", 6)
		v.add_child(fix_row)
		fix_panel.add_child(v)
		ui.add_child(fix_panel)
	if fix_id != str(p.id):
		# The buttons: yes / no, or one per way to use it (Counterspell's slot levels), and a way to stop the
		# questions about this ability (it is switched off until turned back on in the 🎲 menu).
		for b in fix_row.get_children():
			fix_row.remove_child(b)
			b.queue_free()
		var fname := str(EngineBase.FIX_NAMES.get(str(p.key), "this"))
		if str(p.key) in EngineBase.FIX_ALWAYS and not p.has("options"):
			# An opportunity attack: "stop asking" means always make it, not never.
			fix_row.add_child(UIKit.btn("⚔ Yes, attack", func(): _answer_fix(true)))
			fix_row.add_child(UIKit.btn("No, let it go", func(): _answer_fix(false), "Keep your reaction for something else"))
			fix_row.add_child(UIKit.btn("Always attack, stop asking", func(): _answer_fix(true, 0, false, true),
				"Attack now, and from here on make every %s by itself without asking. Set it back to \"ask me\" in the 🎲 menu beside Auto Turn." % fname))
		else:
			if p.has("options"):
				for o in p.options:
					var val: int = int(o[1])
					fix_row.add_child(UIKit.btn(str(o[0]), func(): _answer_fix(true, val)))
			else:
				fix_row.add_child(UIKit.btn("Yes, use it", func(): _answer_fix(true)))
			fix_row.add_child(UIKit.btn("No", func(): _answer_fix(false)))
			fix_row.add_child(UIKit.btn("No, stop asking", func(): _answer_fix(false, 0, true),
				"Not now, and don't ask about %s again. It is switched off until you set it back to \"ask me\" in the 🎲 menu beside Auto Turn." % fname))
	fix_id = str(p.id)
	fix_title.text = str(p.title)
	fix_detail.text = str(p.detail)
	var owner_name := ""
	if Session.is_dm() and int(c.owner) != 1:
		owner_name = "Waiting for %s. You can answer for them." % str(Session.players.get(int(c.owner), {}).get("name", "the player"))
	fix_for.text = owner_name
	fix_for.visible = owner_name != ""
	fix_panel.visible = true

## The Undo button (DM), the "ask to undo my move" button (player) and the DM's box answering such a request.
func _refresh_undo() -> void:
	var st: Dictionary = Session.state
	var u: Dictionary = st.get("undo", {})
	var ask: Dictionary = st.get("undo_ask", {})
	if undo_btn != null:
		undo_btn.disabled = u.is_empty()
		undo_btn.text = ("↶ Undo: %s" % str(u.label)) if not u.is_empty() else "↶ Undo (nothing yet)"
		undo_btn.tooltip_text = "Take back the last thing that happened (Ctrl+Z)%s. The last 20 steps can be undone, one at a time." % \
			((": %s. %d step%s kept" % [str(u.label), int(u.n), "" if int(u.n) == 1 else "s"]) if not u.is_empty() else "")
	if undo_ask_btn != null:
		var mine: bool = not Session.is_dm() and not u.is_empty() and str(u.type) == "move" and int(u.peer) == Session.my_peer()
		undo_ask_btn.visible = mine or (not ask.is_empty() and int(ask.peer) == Session.my_peer())
		undo_ask_btn.disabled = not ask.is_empty()
		undo_ask_btn.text = "↶ Waiting for the DM…" if not ask.is_empty() else "↶ Ask to undo move"
	if not Session.is_dm():
		return
	if ask.is_empty():
		if undo_ask_panel != null:
			undo_ask_panel.visible = false
		return
	if undo_ask_panel == null:
		undo_ask_panel = UIKit.panel(null, Color("#2a2338"), UIKit.GOLD)
		undo_ask_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
		undo_ask_panel.offset_top = 150
		undo_ask_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
		var v := UIKit.vbox(6)
		v.add_child(UIKit.lbl("↶ Undo request", 20, UIKit.GOLD))
		undo_ask_lbl = UIKit.lbl("", 16)
		undo_ask_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		undo_ask_lbl.custom_minimum_size = Vector2(420, 0)
		v.add_child(undo_ask_lbl)
		var row := UIKit.hbox(8)
		row.add_child(UIKit.btn("Undo it", func(): Session.request({"type": "undo_answer", "ok": true}), "Take the move back: the character returns to where it was."))
		row.add_child(UIKit.btn("Keep the move", func(): Session.request({"type": "undo_answer", "ok": false})))
		v.add_child(row)
		undo_ask_panel.add_child(v)
		ui.add_child(undo_ask_panel)
	undo_ask_lbl.text = "%s asks to undo: %s." % [str(ask.name), str(ask.label)]
	undo_ask_panel.visible = true

## Armory chat 13: a magic bean was planted in a game the DM runs. The DM sees what the Bag of Beans does (click its
## name for the item's description) and picks what grows, or rolls for it (Session "dm_bean").
func _refresh_beans() -> void:
	var wait: Array = Session.state.get("bean_wait", [])
	if not Session.is_dm() or wait.is_empty():
		if bean_panel != null:
			bean_panel.visible = false
		bean_sig = ""
		return
	var b: Dictionary = wait[0]
	var sig := str(b.get("id", ""))
	if bean_panel == null:
		bean_panel = UIKit.panel(null, Color("#24301f"), UIKit.GOLD)
		bean_panel.name = "BeanPanel"
		bean_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
		bean_panel.offset_top = 150
		bean_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
		var v := UIKit.vbox(6)
		v.add_child(UIKit.lbl("🌱 A magic bean is planted", 20, UIKit.GOLD))
		var row0 := UIKit.hbox(4)
		bean_lbl = UIKit.lbl("", 16)
		row0.add_child(bean_lbl)
		var link := LinkButton.new()
		link.text = "Bag of Beans"
		link.underline = LinkButton.UNDERLINE_MODE_ALWAYS
		link.tooltip_text = "Show what the item does"
		link.pressed.connect(func(): bean_desc.visible = not bean_desc.visible)
		row0.add_child(link)
		v.add_child(row0)
		bean_desc = UIKit.lbl(str(Data.item("bag_of_beans").get("desc", "")), 14, Color("#d8d0c0"))
		bean_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		bean_desc.custom_minimum_size = Vector2(520, 0)
		bean_desc.visible = false
		v.add_child(bean_desc)
		v.add_child(UIKit.lbl("The DMG lets you choose what it grows, or roll d100 on its table:", 14))
		var grid := GridContainer.new()
		grid.columns = 2
		var lo := 1
		for i in Inventory.WM.BEANS.size():
			var row: Array = Inventory.WM.BEANS[i]
			var span := ("%d" % lo) if lo == int(row[0]) else "%d-%d" % [lo, int(row[0])]
			lo = int(row[0]) + 1
			var idx := i
			var bt := UIKit.btn("%s: %s" % [span, str(row[2])], func(): Session.request({"type": "dm_bean", "id": str(Session.state.get("bean_wait", [{}])[0].get("id", "")), "pick": idx}))
			bt.alignment = HORIZONTAL_ALIGNMENT_LEFT
			grid.add_child(bt)
		v.add_child(grid)
		v.add_child(UIKit.btn("🎲 Roll for it", func(): Session.request({"type": "dm_bean", "id": str(Session.state.get("bean_wait", [{}])[0].get("id", "")), "pick": -1}), "Roll d100 on the Bag of Beans table."))
		bean_panel.add_child(v)
		ui.add_child(bean_panel)
	if sig != bean_sig:
		bean_sig = sig
		var who: Dictionary = Session.engine.C(str(b.get("cid", "")))
		bean_lbl.text = "%s planted a bean from a" % str(who.get("name", "Someone"))
		bean_desc.visible = false
	bean_panel.visible = true

## Armory chat 14: someone declared a draw from the Deck of Many Things: the DM lets it happen or stops it.
func _refresh_deck() -> void:
	var wait: Array = Session.state.get("deck_wait", [])
	if not Session.is_dm() or wait.is_empty():
		if deck_panel != null:
			deck_panel.visible = false
		deck_sig = ""
		return
	var w: Dictionary = wait[0]
	if deck_panel == null:
		deck_panel = UIKit.panel(null, Color("#2a1f33"), UIKit.GOLD)
		deck_panel.name = "DeckPanel"
		deck_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
		deck_panel.offset_top = 150
		deck_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
		var v := UIKit.vbox(6)
		v.add_child(UIKit.lbl("🂠 The Deck of Many Things", 20, UIKit.GOLD))
		deck_lbl = UIKit.lbl("", 16)
		deck_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		deck_lbl.custom_minimum_size = Vector2(480, 0)
		v.add_child(deck_lbl)
		var note := UIKit.lbl("Some cards make a hero; Donjon, the Void and the Skull can end one for good, and Talons and Ruin take everything. Each card takes effect as it is drawn.", 14, Color("#d8d0c0"))
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		note.custom_minimum_size = Vector2(480, 0)
		v.add_child(note)
		var row := UIKit.hbox(8)
		row.add_child(UIKit.btn("Let them draw", func(): Session.request({"type": "dm_deck", "id": str(Session.state.get("deck_wait", [{}])[0].get("id", "")), "allow": true})))
		row.add_child(UIKit.btn("Stop it", func(): Session.request({"type": "dm_deck", "id": str(Session.state.get("deck_wait", [{}])[0].get("id", "")), "allow": false})))
		v.add_child(row)
		deck_panel.add_child(v)
		ui.add_child(deck_panel)
	var sig := str(w.get("id", ""))
	if sig != deck_sig:
		deck_sig = sig
		var who: Dictionary = Session.engine.C(str(w.get("cid", "")))
		var n := int(w.get("n", 1))
		deck_lbl.text = "%s means to draw %d card%s." % [str(who.get("name", "Someone")), n, "" if n == 1 else "s"]
	deck_panel.visible = true

## Called checks (Session "called checks"). A player sees a prompt while any of their creatures still has to
## roll; the DM sees every open call: who has rolled, each total with ✓ / ✗ against the DC (kept on the host,
## never sent to players), Roll buttons for anyone (an absent player), "Roll for the rest" and Close.
func _refresh_calls() -> void:
	var calls: Array = Session.state.get("check_calls", [])
	var dm: bool = Session.is_dm()
	var eng: CombatEngine = Session.engine
	var shown: Array = []
	for cl in calls:
		var waiting: Array = Session.call_waiting(cl)
		if dm or waiting.any(func(cid): return int(eng.C(str(cid)).get("owner", 0)) == Session.my_peer()):
			shown.append(cl)
	# A roll-fixing question (Guidance, Bardic Inspiration) sits in the same spot and comes first.
	var asking: bool = fix_panel != null and fix_panel.visible
	var sig: String = str(shown) + str(asking)
	if dm:
		for cl in shown:
			sig += str(Session.call_dc(str(cl.id)))
	if sig == call_sig and call_panel != null:
		return
	call_sig = sig
	if shown.is_empty() or asking:
		if call_panel != null:
			call_panel.visible = false
		return
	if call_panel == null:
		call_panel = UIKit.panel(null, Color("#2a2338"), UIKit.GOLD)
		call_panel.name = "CallPanel"
		call_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
		call_panel.offset_top = 150
		call_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
		call_box = UIKit.vbox(6)
		call_box.custom_minimum_size = Vector2(380, 0)
		call_panel.add_child(call_box)
		ui.add_child(call_panel)
	for ch in call_box.get_children():
		call_box.remove_child(ch)
		ch.queue_free()
	for cl in shown:
		var cid_call: String = str(cl.id)
		var dc: int = Session.call_dc(cid_call) if dm else 0
		var head: String = "📣 %s check%s" % [str(cl.label), " (group)" if cl.get("group", false) else ""]
		if dm:
			head += "  ·  DC %d" % dc if dc > 0 else "  ·  no DC"
		elif int(cl.get("adv", 0)) != 0:
			head += "  ·  with %s" % ("advantage" if int(cl.adv) > 0 else "disadvantage")
		call_box.add_child(UIKit.lbl(head, 18, UIKit.GOLD))
		if not dm:
			call_box.add_child(UIKit.lbl("The DM asks for this check. Your total goes in the log; the DM tells you how it went.", 13, UIKit.MUTED))
		var passed := 0
		for cid in cl.cids:
			var t: Dictionary = eng.C(str(cid))
			if t.is_empty():
				continue
			if cl.rolled.has(str(cid)):
				var tot: int = int(cl.rolled[str(cid)])
				var mark := ""
				if dm and dc > 0:
					mark = "   ✓" if tot >= dc else "   ✗"
					if tot >= dc:
						passed += 1
				call_box.add_child(UIKit.lbl("%s: %d%s" % [str(t.name), tot, mark], 15, Color("#9fe39f") if mark == "   ✓" else (Color("#ff9c8f") if mark != "" else UIKit.INK)))
			elif not eng.alive(t):
				continue
			elif dm or int(t.get("owner", 0)) == Session.my_peer():
				var who_id: String = str(cid)
				call_box.add_child(UIKit.btn("🎲 Roll %s for %s" % [str(cl.label), str(t.name)], func(): Session.request({"type": "call_roll", "id": cid_call, "cid": who_id}),
					"Roll it now. Inspiration (if you ticked Use Inspiration), Guidance, Help and Bardic Inspiration all count."))
			else:
				call_box.add_child(UIKit.lbl("%s: waiting…" % str(t.name), 15, UIKit.MUTED))
		if dm:
			var waiting: Array = Session.call_waiting(cl)
			if waiting.is_empty() and dc > 0 and cl.get("group", false):
				var ok: bool = passed * 2 >= cl.rolled.size()
				call_box.add_child(UIKit.lbl("Group: %d of %d succeed, so the group %s." % [passed, cl.rolled.size(), "succeeds" if ok else "fails"], 15, Color("#9fe39f") if ok else Color("#ff9c8f")))
			var row := UIKit.hbox(8)
			if not waiting.is_empty():
				row.add_child(UIKit.btn("Roll for the rest (%d)" % waiting.size(), func(): Session.request({"type": "call_roll", "id": cid_call, "cid": "*"}),
					"Roll for everyone who hasn't rolled yet (an absent or slow player)."))
			row.add_child(UIKit.btn("Close", func(): Session.request({"type": "dm_call_close", "id": cid_call}),
				"Done with this check. Anyone who hadn't rolled loses the prompt."))
			call_box.add_child(row)
	call_panel.visible = true

## Start Combat: a short list of every creature on the map. Tick who is sneaking and press Roll Stealth to have
## the game work out who is surprised (each sneaker's Stealth against everyone else's passive Perception), or
## tick the Surprised boxes by hand. Surprised creatures lose their first turn (PHB p.189).
func _open_surprise() -> void:
	if is_instance_valid(surprise_win):
		surprise_win.close()
	var eng: CombatEngine = Session.engine
	# Every creature that will take turns (summons and familiars too: each is surprised or not on its own).
	var who: Array = eng.all_combatants().filter(func(o): return eng.alive(o) and not eng.is_controlled_mount(o))
	if who.is_empty():
		Session.request({"type": "dm_start_combat"})
		return
	surprise_rows = {}
	surprise_win = DialogPanel.new("⚔ Start combat: surprise?", Vector2(560, 560))
	var intro := UIKit.lbl("Anyone caught unaware is surprised: they lose their first turn and can't react until it ends. Tick who is sneaking and roll their Stealth, or tick Surprised yourself. Leave everything unticked for a normal start.", 13, UIKit.MUTED)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	surprise_win.body.add_child(intro)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 12)
	for h in ["Creature", "Sneaking", "Surprised", "Stealth"]:
		grid.add_child(UIKit.lbl(h, 13, UIKit.GOLD))
	who.sort_custom(func(a, b): return [a.team, str(a.name)] < [b.team, str(b.name)])
	for o in who:
		var nl := UIKit.lbl("%s%s" % [str(o.name), "  (party)" if o.team == "party" else ""], 14, UIKit.GOOD if o.team == "party" else UIKit.INK)
		UIKit.expand(nl)
		grid.add_child(nl)
		var sn := CheckBox.new()
		sn.tooltip_text = "This creature is creeping up: it rolls Stealth"
		grid.add_child(sn)
		var sp := CheckBox.new()
		sp.tooltip_text = "Surprised: loses its first turn"
		grid.add_child(sp)
		var rl := UIKit.lbl("", 13, UIKit.MUTED)
		grid.add_child(rl)
		surprise_rows[str(o.id)] = {"sneak": sn, "surp": sp, "roll": rl}
	var sc := UIKit.scroll(grid)
	UIKit.expand(sc, true, true)
	surprise_win.body.add_child(sc)
	var res_lbl := UIKit.lbl("", 13, UIKit.MUTED)
	res_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	surprise_win.body.add_child(res_lbl)
	var row := UIKit.hbox(6)
	row.add_child(UIKit.expand(UIKit.btn("🎲 Roll Stealth", func(): _roll_surprise(res_lbl),
		"Each creature ticked as sneaking rolls Stealth once. Anyone on the other side whose passive Perception (−5 in dim light) beats none of those rolls, or who can't see them in the dark, is ticked as surprised. Only you see the rolls. Change any tick before starting.")))
	row.add_child(UIKit.expand(UIKit.btn("⚔ Start combat", func():
		var caught: Array = []
		for id in surprise_rows:
			if surprise_rows[id].surp.button_pressed:
				caught.append(id)
		Session.request({"type": "dm_start_combat", "surprised": caught})
		surprise_win.close(), "Roll initiative and start the fight; the ticked creatures are surprised.")))
	surprise_win.body.add_child(row)
	ui.add_child(surprise_win)

func _roll_surprise(res_lbl: Label) -> void:
	var sneakers: Array = []
	for id in surprise_rows:
		if surprise_rows[id].sneak.button_pressed:
			sneakers.append(id)
	if sneakers.is_empty():
		res_lbl.text = "Tick at least one creature as sneaking first."
		return
	var r: Dictionary = Session.engine.surprise_check(sneakers)
	Session.engine.events = []   # the rolls are for the DM's eyes only
	for id in surprise_rows:
		var row: Dictionary = surprise_rows[id]
		row.roll.text = str(r.rolls[id]) if r.rolls.has(id) else ""
		row.surp.button_pressed = id in r.surprised
	var names: PackedStringArray = []
	for id in r.surprised:
		names.append(str(Session.engine.C(str(id)).get("name", id)))
	res_lbl.text = ("Surprised: %s." % ", ".join(names)) if not names.is_empty() else "Nobody is surprised: someone on each side noticed the sneakers."

func _answer_fix(use: bool, value := 0, never := false, always := false) -> void:
	if fix_id == "":
		return
	var req := {"type": "fix_choice", "id": fix_id, "use": use}
	if value > 0:
		req.value = value
	if never:
		req.never = true
	if always:
		req.always = true
	Session.request(req)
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
	_ask_hit(p, {}, ["smite", "eldritch_smite", "stunning", "maneuvers"])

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
		"eldritch_smite":
			items.append([false, "No Eldritch Smite"])
			items.append([true, "Eldritch Smite (a pact slot): %dd8 force, Huge or smaller knocked prone" % (int(ch.eldritch_smite) * (2 if crit else 1))])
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

## The initiative strip. Each place is rebuilt only when something it shows has changed (_init_sig): with dozens of
## creatures in a fight, building every panel again after each move made the screen stutter.
var _init_cache := {}   # id -> {"sig": Array, "node": Control}

func _refresh_initiative() -> void:
	var eng: CombatEngine = Session.vengine
	var ids: Array = Session.vstate.order if Session.vstate.in_combat else Session.vstate.combatants.keys()
	var cur = eng.current()
	var next_id := _next_in_order()
	var cache := {}
	var shown: Array = []
	for id in ids:
		var c = eng.C(id)
		if c.is_empty() or (c.dead and not Session.vstate.in_combat):
			continue
		var is_cur: bool = not cur.is_empty() and cur.id == id
		var seen := _seen(c)
		if not seen and not Session.vstate.in_combat:
			continue
		var sig: Array = _init_sig(c, str(id), is_cur, seen, next_id)
		var old = _init_cache.get(id)
		var node: Control = old.node if old != null and is_instance_valid(old.node) and old.sig == sig and not cache.has(id) else null
		if node == null:
			node = _init_unseen(is_cur) if not seen else _init_place(c, str(id), is_cur, next_id)
		cache[id] = {"sig": sig, "node": node}
		shown.append(node)
	var keep := {}
	for n in shown:
		keep[n] = true
	for ch in init_row.get_children():
		if not keep.has(ch):
			init_row.remove_child(ch)
			ch.queue_free()
	for i in shown.size():
		var n: Control = shown[i]
		if n.get_parent() != init_row:
			init_row.add_child(n)
		if n.get_index() != i:
			init_row.move_child(n, i)
	_init_cache = cache

## Everything a place in the strip shows (and its tooltip says): the same signature, the same panel.
func _init_sig(c: Dictionary, id: String, is_cur: bool, seen: bool, next_id: String) -> Array:
	if not seen:
		return ["unseen", is_cur]
	var tex = CharacterStore.portrait_texture(c.portrait)
	var icon = MonsterIcons.for_combatant(c) if tex == null else null
	return ["seen", is_cur, Session.vstate.in_combat, id == next_id, int(c.get("init", 0)), tex, icon, str(c.color), str(c.name), str(c.team),
		_dm(), c.hp, c.max_hp, c.dead, c.death.dead, _can_view_sheet(c)]

## Out of sight in the fog of war: a place in the order, nothing more.
func _init_unseen(is_cur: bool) -> Control:
	var up = UIKit.panel(null, Color("#2a2338") if not is_cur else Color("#4a3a68"), UIKit.GOLD if is_cur else UIKit.MUTED)
	up.custom_minimum_size = Vector2(78, 70)
	var ul = UIKit.lbl("?", 26, UIKit.MUTED)
	ul.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ul.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	up.add_child(ul)
	up.tooltip_text = "Something you can't see"
	return up

## One creature's place in the strip.
func _init_place(c: Dictionary, id: String, is_cur: bool, next_id: String) -> Control:
	var eng: CombatEngine = Session.vengine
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
	var show_hp: bool = c.team == "party" or _dm()
	var frac = float(maxi(c.hp, 0)) / maxf(1.0, c.max_hp)
	v.add_child(UIKit.bar(c.hp if show_hp else frac * 100.0, c.max_hp if show_hp else 100.0, UIKit.GOOD if frac > 0.5 else (Color("#e8b84a") if frac > 0.25 else UIKit.BAD), 5))
	if c.dead or c.death.dead:
		p.modulate = Color(0.5, 0.5, 0.5, 0.6)
	var cid: String = c.id
	p.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			# Taken now: the refresh below may rebuild this place, and a click its control lets go of reaches the map
			# (it moved the character to the square under the strip).
			p.accept_event()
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
	return p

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
		var shop_open: bool = _can_control(c) and not Session.shop(cid).is_empty()
		# A drawn backpack icon (the 🎒 emoji was an unreadable pink blob at this size); icon only while the
		# Shop button needs the room.
		var ib = UIKit.btn("" if shop_open else "Pack", func(): _open_inventory(cid), "Inventory: coins, gear, magic items, carrying weight (I)")
		ib.icon = UIKit.pack_icon()
		if shop_open:
			ib.custom_minimum_size = Vector2(36, 0)
		else:
			UIKit.expand(ib)
		gr.add_child(ib)
		if _can_control(c) and not Session.shop(cid).is_empty():
			var shb = UIKit.btn("🛒 Shop", func(): _open_shop(cid), "%s is open: buy and sell." % str(Session.shop(cid).get("name", "The shop")))
			shb.add_theme_color_override("font_color", UIKit.GOLD)
			UIKit.expand(shb)
			gr.add_child(shb)
		pcol.add_child(gr)
		# Adventure mode: the party rests without a DM.
		if Adventure.on(Session.state) and _can_control(c) and c.kind == "pc" and not Session.state.in_combat:
			var inn: bool = str(Session.state.stream.get("rest", "safe")) == "inn"
			var rs_now = Session.vstate.get("resting", {})
			if rs_now is Dictionary and not rs_now.is_empty():
				# A rest is paused for restcasting: this button brings its window back (with ✔ Finish the rest).
				var fb = UIKit.btn("🌙 Finish resting", func(): _open_restcast(),
					"The rest is paused before it ends: open the 🌙 Restcasting window to cast or work first, then press ✔ Finish the rest.")
				fb.add_theme_color_override("font_color", Color("#c8a0ff"))
				pcol.add_child(fb)
			else:
				var rb = UIKit.btn("🏕 Rest", func(): _adventure_rest_menu(cid),
					"Rest the party here: a short rest (1 hour) or a long rest (8 hours). Not with enemies nearby%s." % ("; long rests only at an inn" if inn else ""))
				pcol.add_child(rb)
			# By road to a town the party has been to: from a town, or beside a signpost or milestone.
			if Adventure.roads_on(Session.state.stream) and not Adventure.travel_origin(Session.state, c).has("why"):
				var trb = UIKit.btn("🛣 Travel", func(): _travel_menu(cid),
					"Take the road to a town you've been to. The clock moves on by the walking time (3 miles an hour), and there's a 1 in 6 chance every 4 hours of trouble on the way.")
				trb.add_theme_color_override("font_color", Color("#d9c08a"))
				pcol.add_child(trb)
		# Look around (the Search action): for hidden traps and secret doors nearby.
		if _can_control(c) and c.kind == "pc" and not _classic_bar():
			var sa: Dictionary = Session.vengine.find_action(c, "search")
			if not sa.is_empty():
				var lab = UIKit.btn("👁 Look around", func(): Session.request({"type": "action", "cid": cid, "aid": "search", "params": {}}),
					"Search for hidden traps and secret doors within %d ft that you can see: a Wisdom (Perception) check. Your passive Perception notices things anyway; this looks harder. Takes an action in a fight." % MapObjects.SEARCH_FT)
				lab.disabled = not bool(sa.get("enabled", true)) or (_in_fight(c) and not Session.vengine.is_turn_of(c))
				pcol.add_child(lab)
		# A storage chest within reach: store things in it or take them back.
		if _can_control(c) and c.kind == "pc":
			var near: Array = MapObjects.storage_near(Session.vengine, c)
			if not near.is_empty():
				var oid := str(near[0].id)
				var stb = UIKit.btn("📦 Storage", func(): _open_stash(cid, oid), "Store things in the %s beside you, or take them back." % MapObjects.name_of(near[0]).to_lower())
				stb.add_theme_color_override("font_color", UIKit.GOLD)
				pcol.add_child(stb)
		# Someone to talk to within reach (Quests): what they have to say, the work they offer.
		if _can_control(c) and str(c.get("team", "")) == "party":
			var folk: Array = Quests.near(Session.vengine, c)
			if not folk.is_empty():
				var who: Dictionary = folk[0]
				var nid := str(who.get("nid", ""))
				var mark := Quests.npc_mark(Session.vstate, who)
				var tb2 = UIKit.btn("💬 %s%s" % [{"board": "Read the board", "signpost": "Read the signpost", "waymark": "Read the milestone", "tower_stair": "The watchtower", "shrine": "The shrine",
					"standing_stone": "The standing stones", "toll_post": "Answer the bandits"}.get(str(who.k), "Talk to " + str(who.get("name", "")).split(" ")[0]), "  " + mark if mark != "" else ""],
					func(): _open_talk(cid, nid), "Talk with %s%s." % [Quests.npc_heading(who), (" (%d others nearby: click one on the map)" % (folk.size() - 1)) if folk.size() > 1 else ""])
				if mark != "":
					tb2.add_theme_color_override("font_color", UIKit.GOLD)
				pcol.add_child(tb2)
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
			lb.disabled = Session.vstate.in_combat and not _dm()
			if lb.disabled:
				lb.tooltip_text = "Level up after the fight."
			pcol.add_child(lb)
	# Marching order (Follow): walk after another creature of your side when it moves outside combat. Any creature
	# you control: heroes, and their familiars, steeds, companions and other summons too.
	if _can_control(c) and c.has("pos") and not _follow_leaders(c).is_empty():
		pcol.add_child(_follow_button(c))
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
	# In the saddle: whose legs the movement is.
	var ridden: Dictionary = eng.mount_of(c) if c.has("mount") else {}
	if not ridden.is_empty():
		var ctl: bool = str(ridden.get("mount_mode", "controlled")) == "controlled"
		var ride_l = UIKit.lbl("🐎 Riding %s: %s" % [str(ridden.name), ("it moves where you click, %d ft a turn" % eng.eff_speed(ridden)) if ctl else "it acts on its own turn and carries you"], 12, Color("#ffd166"))
		ride_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(ride_l)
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

var _hot_key = null   # what the hotbar's buttons were last built from (see _refresh_hotbar)

func _refresh_hotbar() -> void:
	var c = Session.vengine.C(control_cid)
	if c.is_empty():
		_hot_key = null
		UIKit.clear(hotbar)
		UIKit.clear(hot_row)
		UIKit.clear(phone_more_box)
		_refresh_cat_row([])
		_set_end_glow(false)
		if compact:
			_set_drawer(false)
		return
	var actions = Session.vengine.get_actions(c)
	# Chests, doors, bodies and weapons on the ground are used on the map now (polish chat 1), and Search is
	# the hero card's Look around: off the bar, unless the classic bar is on.
	if not _classic_bar():
		actions = actions.filter(func(a): return not (MapObjects.is_map_verb(a) or str(a.id) == "search"))
	_refresh_cat_row(actions)
	# Nothing left that spends an action or bonus action: nudge the player towards End Turn.
	var eng: CombatEngine = Session.vengine
	var spent: bool = Session.vstate.in_combat and eng.is_turn_of(c) and _can_control(c) and \
		not actions.any(func(a): return a.enabled and a.cost in ["action", "attack", "bonus", "haste"])
	_set_end_glow(spent)
	# Polish chat 2: merged buttons, the More fold and the Options tab (HotbarPlan).
	var plan: Dictionary = HotbarPlan.build(actions, hot_cat, _classic_bar(), bool(Session.vstate.get("in_combat", false)))
	var shown: Array = plan.main.duplicate()
	if hot_more:
		shown.append_array(plan.more)
	var n := 0
	# The first turn's arrows (a hint): on the first attack, and on End Turn.
	var arrows: bool = _hint_arrows and Session.vstate.in_combat and eng.is_turn_of(c) and _can_control(c)
	var arrowed := false
	end_btn.text = "End Turn  ◀" if arrows else "End Turn"
	# The same buttons as last time (the same actions, with the same names, costs, states and reasons): kept as
	# they are. Rebuilding them is most of a refresh while the monsters take their turns.
	var hk = null if compact else [control_cid, shown, plan.more, hot_more, arrows]
	if hk != null and hk == _hot_key and hotbar.get_child_count() > 0:
		return
	_hot_key = hk
	UIKit.clear(hotbar)
	UIKit.clear(hot_row)
	UIKit.clear(phone_more_box)
	if compact:
		_refresh_phone_bar(actions, arrows)
		return
	for e in shown:
		var b := _hot_button(e.a, n)
		n += 1
		if arrows and not arrowed and str(e.a.get("cat", "")) == "attack" and e.a.get("enabled", true):
			arrowed = true
			b.text = "▶ " + b.text
			b.add_theme_color_override("font_color", UIKit.GOLD)
			b.name = "ArrowedAttack"
		var ent: Dictionary = e
		b.pressed.connect(func():
			Sfx.play("select", 0.0)
			_press_entry(ent))
		if e.split:
			# Dash / Disengage / Hide with a bonus-action copy: the ▾ spends the action instead (or the other way round).
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 0)
			row.add_child(b)
			var arrow := UIKit.btn("▾", func(): _variant_menu(ent), "Choose how to %s: with your bonus action or your action." % str(e.a.name))
			arrow.set_meta("aux", true)
			arrow.custom_minimum_size = Vector2(28, 34)
			row.add_child(arrow)
			hotbar.add_child(row)
		else:
			hotbar.add_child(b)
	if not plan.more.is_empty():
		var names: PackedStringArray = []
		for e in plan.more:
			names.append(str(e.a.name))
		var mb := UIKit.btn("▴ Less" if hot_more else "⋯ More (%d)" % plan.more.size(), _toggle_more,
			("Hide %s again." if hot_more else "Show the actions you need less often: %s.") % ", ".join(names))
		mb.set_meta("aux", true)
		mb.custom_minimum_size = Vector2(0, 34)
		hotbar.add_child(mb)

## Open or close the hotbar's More fold (remembered in [ui] hot_more).
func _toggle_more() -> void:
	hot_more = not hot_more
	Sfx.play("click", 0.0)
	if not _test_run():
		_ui_set("hot_more", hot_more)
	_refresh_hotbar()

## The tab row: which tab is pressed, and the Options tab (switches) with how many are on.
func _refresh_cat_row(actions: Array) -> void:
	var any_toggle: bool = actions.any(func(a): return str(a.get("kind", "")) == "toggle")
	if hot_cat == "toggle" and not any_toggle:
		hot_cat = "all"
	for b in cat_row.get_children().filter(func(nd): return nd is Button):
		b.button_pressed = b.get_meta("cat") == hot_cat
		if b.get_meta("cat") == "toggle":
			b.visible = any_toggle
			var on: int = HotbarPlan.options_on(actions)
			# A gold count of the switches that are on, kept short so the tab row fits beside the card.
			b.text = "Options" if on == 0 else "Options %d" % on
			if on > 0:
				b.add_theme_color_override("font_color", UIKit.GOLD)
			else:
				b.remove_theme_color_override("font_color")
			b.tooltip_text = "Switches you set once and leave: Knock Out (instead of killing), Great Weapon Master, Sharpshooter, Reckless Attack, maneuvers, Metamagic and the like.%s" % ("" if on == 0 else "
%d switched on." % on)

## One hotbar button, styled by category, with its tooltip and (for the first ten) its number key.
func _hot_button(a: Dictionary, n: int) -> Button:
	var cat: String = a.cat
	var txt: String = a.name
	# (A spell's repeat action, "rp:" such as Call Lightning's next bolt, has no level of its own: no mark.)
	if cat == "spell" and a.has("level"):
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
		tipt += "\nCost: %s" % {"attack": "one attack (uses your action)", "action": "action", "bonus": "bonus action", "reaction": "reaction", "haste": "Haste action", "free": "free (uses movement)" if a.id in ["stand", "fly_alt"] else ("free (no movement)" if a.id == "drop_prone" else "free")}.get(a.cost, a.cost)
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
	b.tooltip_text = tipt
	b.set_meta("reason", str(a.get("reason", "")))
	b.set_meta("action_name", str(a.name))
	return b

## The hotbar's real action buttons in the order shown (not the ▾ or More buttons): what the number keys press.
func _hot_buttons() -> Array:
	var out: Array = []
	for nd in ((hot_row as Container) if compact else (hotbar as Container)).get_children():
		if nd is Button and not nd.has_meta("aux"):
			out.append(nd)
		elif nd is HBoxContainer and nd.get_child_count() > 0 and nd.get_child(0) is Button:
			out.append(nd.get_child(0))
	return out

## A press of a hotbar button: the action behind it, or for Help and Shove the question of which (asked only when
## more than one applies).
func _press_entry(e: Dictionary) -> void:
	if e.pick.is_empty():
		return
	if not e.choose:
		_on_action_pressed(e.pick)
		return
	var on: Array = e.variants.filter(func(v): return v.enabled)
	if str(e.id) in ["help", "help_bonus"]:
		var fits: Array = on.filter(func(v): return _help_fits(v))
		if fits.size() == 1:
			_on_action_pressed(fits[0])
			return
	_choose_variant(e, on, str(e.a.name))

## The ▾ beside a merged Dash / Disengage / Hide: spend the bonus action or the action.
func _variant_menu(e: Dictionary) -> void:
	_choose_variant(e, e.variants.filter(func(v): return v.enabled), "%s with…" % str(e.a.name))

func _choose_variant(e: Dictionary, vs: Array, title: String) -> void:
	if vs.is_empty():
		return
	var items: Array = []
	for v in vs:
		items.append([str(v.id), HotbarPlan.variant_label(e, v)])
	UIKit.popup_choice(ui, title, items, func(id):
		for v in vs:
			if str(v.id) == str(id):
				_on_action_pressed(v)
				return)

## Can this form of Help be used right now: an enemy in reach to distract (5 ft, or 30 ft with Master of Tactics),
## or an ally within 5 ft to help?
func _help_fits(v: Dictionary) -> bool:
	var eng: CombatEngine = Session.vengine
	var c: Dictionary = eng.C(control_cid)
	if c.is_empty():
		return false
	var rng: int = maxi(5, int(v.get("range", 5)))
	if str(v.id) in ["help", "b_help"]:
		return eng.enemies_of(c).any(func(o): return eng.alive(o) and eng.dist(c, o) <= rng)
	return eng.allies_of(c, false).any(func(o): return eng.alive(o) and o.id != c.id and eng.dist(c, o) <= rng)

## True in a run of one of the res://tests/ scenes (nothing is written to the player's settings).
func _test_run() -> bool:
	return Array(OS.get_cmdline_args()).any(func(x): return str(x).begins_with("res://tests/"))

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
	if c.is_empty() and _dm():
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

var _inspect_idle = null   # what the "nothing selected" inspect panel was built for (see _refresh_inspect)

func _refresh_inspect() -> void:
	# Don't rebuild under the DM's fingers while they are typing a number or a name.
	var fo = get_viewport().gui_get_focus_owner()
	if fo != null and inspect_box.is_ancestor_of(fo) and (fo is LineEdit or fo is SpinBox or fo is TextEdit) and _inspect_key == _selection_key():
		return
	_inspect_key = _selection_key()
	# Nothing selected: the hint and the guide, which only change with who is looking and the tips setting. Kept
	# as they are when those haven't changed (rebuilding the guide's text is most of this refresh).
	var idle_key = null
	if _find(selected_cid).is_empty() and not (_dm() and sel_obj.x >= 0):
		idle_key = [_dm(), _tips_on(), compact or OS.has_feature("mobile")]
		if idle_key == _inspect_idle and inspect_box.get_child_count() > 0:
			return
	_inspect_idle = idle_key
	UIKit.clear(inspect_box)
	# Long names, summaries and check boxes wrap inside the column instead of widening it.
	_wrap_texts.call_deferred(inspect_box)
	var eng: CombatEngine = Session.vengine
	var dm = _dm()
	var sel := _selection()
	var c = _find(selected_cid)
	if c.is_empty() and dm and sel_obj.x >= 0 and _build_object_editor():
		return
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
		var al_c := Rules.alignment_of(c)
		var sm = UIKit.lbl(str(c.summary) + ("  ·  " + Rules.alignment_name(al_c) if al_c != "" else ""), 12, UIKit.MUTED)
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
			var marks: PackedStringArray = []
			if c.get("inspiration", false):
				marks.append("✨ Inspiration%s" % (" (ready to use)" if c.get("toggles", {}).get("use_insp", false) else ""))
			if eng.manual_cover(c) > 0:
				marks.append("🛡 %s" % str(EngineBase.COVER_NAMES[eng.manual_cover(c)]).capitalize())
			if c.get("surprised", false):
				marks.append("⚠ Surprised")
			if c.get("toggles", {}).get("knockout", false):
				marks.append("👊 Knocks out")
			if not marks.is_empty():
				inspect_box.add_child(UIKit.lbl("   ".join(marks), 13, UIKit.GOLD))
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
			inspect_box.add_child(UIKit.lbl("Passive  Perception %d · Investigation %d · Insight %d" % [eng.passive_score(c, "perception"),
				eng.passive_score(c, "investigation"), eng.passive_score(c, "insight")], 11, UIKit.MUTED))
		for e in c.effects:
			if e.get("name", "") != "":
				inspect_box.add_child(UIKit.lbl("• %s%s" % [e.name, (" (%d rd)" % int(e.rounds)) if int(e.get("rounds", 0)) < 100 else ""], 12, Color("#e0a0ff")))
		# Riding, or ridden.
		var its_mount: Dictionary = eng.mount_of(c) if c.has("mount") else {}
		var its_rider: Dictionary = eng.rider_of(c) if c.has("rider") else {}
		if not its_mount.is_empty():
			var mmode: String = str(its_mount.get("mount_mode", "controlled"))
			inspect_box.add_child(UIKit.lbl("🐎 Riding %s (%s)" % [str(its_mount.name), mmode], 12, Color("#ffd166")))
			if dm:
				var rid: String = c.id
				var to_mode: String = "independent" if mmode == "controlled" else "controlled"
				inspect_box.add_child(UIKit.btn("Mount: make it %s" % to_mode, func(): Session.request({"type": "dm_mount_mode", "cid": rid, "mode": to_mode}),
					"Controlled: the mount moves on its rider's turn and can only Dash, Disengage or Dodge. Independent: it takes its own turn and can attack, but goes where it chooses. The DM can set either for any mount."))
		elif not its_rider.is_empty():
			inspect_box.add_child(UIKit.lbl("🐎 Ridden by %s (%s mount)" % [str(its_rider.name), str(c.get("mount_mode", "controlled"))], 12, Color("#ffd166")))
		if (c.kind == "monster" or (c.kind == "summon" and str(c.get("monster_id", "")) != "")) and see:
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
	if not sel.any(func(id): return _is_hidden(id)):
		_build_cover_row(dm, sel, c)
		_build_inspiration_row(dm, sel, c)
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
	# A monster with lair actions (an adult dragon, a mummy lord): is it in its lair?
	if sel.size() == 1 and c.get("lair_acts", null) is Array and not c.lair_acts.is_empty():
		var lair_on: bool = c.get("in_lair", false)
		box.add_child(UIKit.btn("🏰 In its lair: %s" % ("yes" if lair_on else "no"), func(): Session.request(_sel_req({"type": "dm_lair", "on": not lair_on})),
			"In its lair it takes a lair action on initiative count 20 each round (losing ties): %s. Run by the game, it picks one itself; run by you, you're asked which." \
				% ", ".join(c.lair_acts.map(func(la): return str(la.get("name", "?"))))))
	var h3 = UIKit.hbox(4)
	h3.add_child(UIKit.lbl("Exhaustion %d" % eng.exhaustion(c), 13, UIKit.MUTED))
	h3.add_child(UIKit.btn("＋", func(): Session.request(_sel_req({"type": "dm_exhaustion", "delta": 1})), "Add a level of exhaustion"))
	h3.add_child(UIKit.btn("－", func(): Session.request(_sel_req({"type": "dm_exhaustion", "delta": -1})), "Remove a level of exhaustion"))
	box.add_child(h3)
	# A fall (PHB p.183): 1d6 per 10 ft, prone. Anyone who can cast Feather Fall is asked first.
	var hfall = UIKit.hbox(4)
	var fs = UIKit.spin(10, 500, dm_fall_ft, func(v): dm_fall_ft = int(v), 10)
	fs.update_on_text_changed = true
	fs.suffix = "ft"
	fs.tooltip_text = "How far the selected creatures fall"
	UIKit.expand(fs)
	hfall.add_child(fs)
	hfall.add_child(UIKit.expand(UIKit.btn("⬇ Fall", func(): Session.request(_sel_req({"type": "dm_fall", "feet": dm_fall_ft})),
		"The selected creatures fall this far: 1d6 bludgeoning per 10 ft (20d6 at most) and they land prone. A character with Feather Fall within 60 ft is asked whether to cast it first.")))
	box.add_child(hfall)
	# Single creature: fix any number by hand (folded away by default).
	if sel.size() == 1 and not _is_hidden(c.id):
		_build_dm_edit(c)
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
		# Who runs it: a character, or any other creature the DM wants a player to play (a hireling, a pet, a mount).
		if Session.players.size() > 1:
			var owners: Array = []
			for pid in Session.players:
				owners.append([int(pid), ("Played by " if c.kind == "pc" else "Run by ") + str(Session.players[pid].name)])
			var own_opt = UIKit.option(owners, int(c.owner), func(id): Session.request({"type": "dm_owner", "cid": c.id, "owner": id}))
			own_opt.tooltip_text = "Hand this creature to a player: they move it and choose its actions on its turn. (Switch side makes it fight for the party.)"
			more.add_child(own_opt)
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

## Cover by hand (PHB p.196): none, half (+2) or three-quarters (+5) to AC and DEX saves, until the creature moves.
## The DM sets it on any creature; a player on their own.
## The DM's controls for the door or trap picked with "Change a door or trap" (sel_obj). False when there's none.
func _build_object_editor() -> bool:
	var objs: Array = MapObjects.at(Session.vstate, sel_obj).filter(func(ob): return MapObjects.is_door(ob) or MapObjects.is_trap(ob) or MapObjects.is_lamp(ob) or Quests.is_npc(ob))
	if objs.is_empty():
		sel_obj = Vector2i(-1, -1)
		return false
	var o: Dictionary = objs[0]
	var at := sel_obj
	if Quests.is_npc(o):
		_build_npc_editor(o, at)
		return true
	inspect_box.add_child(UIKit.lbl(MapObjects.name_of(o), 18, UIKit.GOLD))
	var info := UIKit.rich(MapObjects.tip(o, true), true)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inspect_box.add_child(info)
	var door_req := func(op: String, extra := {}):
		var r := {"type": "dm_door", "at": at, "op": op}
		r.merge(extra)
		Session.request(r)
	var trap_req := func(op: String, params := {}):
		Session.request({"type": "dm_trap", "at": at, "op": op, "params": params})
	if MapObjects.is_door(o):
		var r1 := UIKit.hbox(4)
		r1.add_child(UIKit.expand(UIKit.btn("Close" if o.get("open", false) else "Open", func(): door_req.call("close" if o.get("open", false) else "open"))))
		r1.add_child(UIKit.expand(UIKit.btn("Unlock" if o.get("locked", false) else "Lock", func(): door_req.call("unlock" if o.get("locked", false) else "lock", {"dc": int(o.get("dc", place_dc))}),
			"A locked door must be picked (thieves' tools), forced (Strength) or broken down")))
		inspect_box.add_child(r1)
		var r2 := UIKit.hbox(4)
		r2.add_child(UIKit.expand(UIKit.lbl("Lock DC", 13, UIKit.MUTED)))
		r2.add_child(UIKit.spin(5, 30, int(o.get("dc", 15)), func(v): door_req.call("dc", {"value": int(v)})))
		inspect_box.add_child(r2)
		if MapObjects.is_secret(o):
			var r3 := UIKit.hbox(4)
			r3.add_child(UIKit.expand(UIKit.lbl("DC to find", 13, UIKit.MUTED)))
			r3.add_child(UIKit.spin(1, 30, int(o.get("spot", 15)), func(v): door_req.call("spot", {"value": int(v)})))
			inspect_box.add_child(r3)
			inspect_box.add_child(UIKit.btn("Hide it again" if o.get("found", false) else "Reveal it to the players", func(): door_req.call("hide" if o.get("found", false) else "reveal")))
	elif MapObjects.is_lamp(o):
		var lamp_req := func(params: Dictionary):
			Session.request({"type": "dm_lamp", "at": at, "params": params})
		inspect_box.add_child(UIKit.check("Lit", not o.get("out", false), func(p): lamp_req.call({"out": not p})))
		for n in [["bright", "Bright light (ft)"], ["dim", "Dim light beyond (ft)"]]:
			var row := UIKit.hbox(4)
			row.add_child(UIKit.expand(UIKit.lbl(str(n[1]), 13, UIKit.MUTED)))
			var key := str(n[0])
			row.add_child(UIKit.spin(0, MapObjects.LAMP_MAX_FT, int(o.get(key, 20)), func(v): lamp_req.call({key: int(v)}), 5.0))
			inspect_box.add_child(row)
		var pic := UIKit.check("Part of the background picture", bool(o.get("on_picture", false)), func(p): lamp_req.call({"on_picture": p}))
		pic.tooltip_text = "Players see only its light, not a lamp drawn on top of the picture"
		inspect_box.add_child(pic)
	else:
		var titems: Array = []
		for tid in MapObjects.TRAPS:
			titems.append([tid, MapObjects.TRAPS[tid].name])
		var topt := UIKit.option(titems, str(o.get("trap", "pit")), func(id): trap_req.call("edit", {"trap": str(id)}))
		topt.fit_to_longest_item = false
		topt.tooltip_text = "Another kind of trap: its usual settings replace these"
		inspect_box.add_child(topt)
		var nums := [["spot", "DC to spot", 1, 30], ["disarm", "Disarm DC (0: can't)", 0, 30]]
		if int(o.get("attack", 0)) > 0:
			nums.append(["attack", "Attack bonus", 0, 20])
		else:
			nums.append(["dc", "Save DC", 1, 30])
		nums.append_array([["fall", "Pit depth (ft)", 0, 200], ["area", "Reach around it (ft)", 0, 30]])
		for n in nums:
			var row := UIKit.hbox(4)
			row.add_child(UIKit.expand(UIKit.lbl(str(n[1]), 13, UIKit.MUTED)))
			var key := str(n[0])
			row.add_child(UIKit.spin(int(n[2]), int(n[3]), int(o.get(key, 0)), func(v): trap_req.call("edit", {key: int(v)}), 5.0 if key in ["fall", "area"] else 1.0))
			inspect_box.add_child(row)
		var drow := UIKit.hbox(4)
		var dmg := UIKit.line(str(o.get("dmg", "")), "Damage (2d10)")
		dmg.custom_minimum_size = Vector2(90, 0)
		dmg.text_submitted.connect(func(t): trap_req.call("edit", {"dmg": str(t)}))
		dmg.focus_exited.connect(func(): if dmg.text != str(o.get("dmg", "")): trap_req.call("edit", {"dmg": dmg.text}))
		drow.add_child(dmg)
		var types: Array = Data.DAMAGE_TYPES.map(func(t): return [t, t])
		var dto := UIKit.option(types, str(o.get("dtype", "bludgeoning")), func(id): trap_req.call("edit", {"dtype": str(id)}))
		dto.fit_to_longest_item = false
		drow.add_child(UIKit.expand(dto))
		inspect_box.add_child(drow)
		if int(o.get("attack", 0)) <= 0:
			var srow := UIKit.hbox(4)
			var so := UIKit.option([["", "No save"], ["str", "STR save"], ["dex", "DEX save"], ["con", "CON save"], ["int", "INT save"], ["wis", "WIS save"], ["cha", "CHA save"]],
				str(o.get("save", "")), func(id): trap_req.call("edit", {"save": str(id)}))
			so.fit_to_longest_item = false
			srow.add_child(UIKit.expand(so))
			srow.add_child(UIKit.check("Half on a save", bool(o.get("half", false)), func(p): trap_req.call("edit", {"half": p})))
			inspect_box.add_child(srow)
		var co := UIKit.option([["", "No condition"], ["restrained", "Restrained (net)"], ["poisoned", "Poisoned"], ["prone", "Knocked prone"]],
			str(o.get("cond", "")), func(id): trap_req.call("edit", {"cond": str(id)}))
		co.fit_to_longest_item = false
		inspect_box.add_child(co)
		inspect_box.add_child(UIKit.check("Catches monsters too", bool(o.get("any", false)), func(p): trap_req.call("edit", {"any": p})))
		# Armory chat 3: a glyph can be keyed to an alignment; a Symbol has one of eight effects.
		if str(o.get("trap", "")) in ["glyph", "symbol"]:
			if str(o.trap) == "symbol":
				var syo := UIKit.option(CombatEngine.SYMBOLS.keys().map(func(k): return [k, "Symbol of %s (%s)" % [str(CombatEngine.SYMBOLS[k].name), str(CombatEngine.SYMBOLS[k].save).to_upper()]]),
					str(o.get("symbol", "fear")), func(id): trap_req.call("edit", {"symbol": str(id)}))
				syo.fit_to_longest_item = false
				syo.name = "SymbolKind"
				inspect_box.add_child(syo)
			var wrow := UIKit.hbox(4)
			wrow.add_child(UIKit.lbl("Goes off for", 13, UIKit.MUTED))
			var wo := UIKit.option(Rules.WARDS.map(func(w): return [str(w[0]), str(w[1]).replace(" (but your party)", "")]), str(o.get("ward", "")), func(id): trap_req.call("edit", {"ward": str(id)}))
			wo.fit_to_longest_item = false
			wo.name = "GlyphWard"
			wo.tooltip_text = "Glyph of Warding and Symbol can be set to spare, or to wait for, creatures of an alignment"
			wrow.add_child(UIKit.expand(wo))
			inspect_box.add_child(wrow)
		var brow := UIKit.hbox(4)
		brow.add_child(UIKit.expand(UIKit.btn("Hide" if o.get("found", false) else "Reveal", func(): trap_req.call("hide" if o.get("found", false) else "reveal"),
			"Show the trap to the players (as if spotted), or hide it again")))
		brow.add_child(UIKit.expand(UIKit.btn("Disarm" if o.get("armed", true) else "Re-arm", func(): trap_req.call("disarm" if o.get("armed", true) else "arm"),
			"A disarmed trap stays on the map but does nothing; re-arming closes a pit's lid again")))
		inspect_box.add_child(brow)
		var spring := UIKit.btn("Set it off now", func(): trap_req.call("spring"), "Spring it on whoever is standing on it")
		spring.disabled = not o.get("armed", true) or Session.vengine.creature_at(at).is_empty()
		inspect_box.add_child(spring)
	inspect_box.add_child(UIKit.btn("Remove from the map", func():
		Session.request({"type": "dm_object", "at": at})
		sel_obj = Vector2i(-1, -1), "Take it off the map"))
	var hint := UIKit.lbl("Esc to put it down.", 12, UIKit.MUTED)
	inspect_box.add_child(hint)
	return true

## The DM's controls for an NPC (or a bounty board): who they are, how they look, what they say, whether the
## players can see them yet, their quests, and the NPC library.
func _build_npc_editor(o: Dictionary, at: Vector2i) -> void:
	var board := str(o.get("k", "")) == "board"
	var nid := str(o.get("nid", ""))
	inspect_box.add_child(UIKit.lbl(Quests.npc_heading(o), 18, UIKit.GOLD))
	var name_e := UIKit.line(str(o.get("name", "")), "Name")
	inspect_box.add_child(name_e)
	var title_e := UIKit.line(str(o.get("title", "")), "Title (Mayor, Innkeeper, Hermit...)")
	if not board:
		inspect_box.add_child(title_e)
	var icon_o := UIKit.option(Quests.ICONS, str(o.get("icon", "hood")))
	icon_o.fit_to_longest_item = false
	var col_o := UIKit.option(Quests.COLORS, str(o.get("color", "#5f6b73")))
	col_o.fit_to_longest_item = false
	if not board:
		var pr := UIKit.hbox(4)
		pr.add_child(UIKit.expand(icon_o))
		pr.add_child(col_o)
		inspect_box.add_child(pr)
	inspect_box.add_child(UIKit.lbl("What they say first" if not board else "What the board says", 12, UIKit.MUTED))
	var greet_e := TextEdit.new()
	greet_e.text = str(o.get("greet", ""))
	greet_e.custom_minimum_size = Vector2(0, 70)
	greet_e.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	inspect_box.add_child(greet_e)
	inspect_box.add_child(UIKit.lbl("Their story (players read it under \"About them\")", 12, UIKit.MUTED))
	var story_e := TextEdit.new()
	story_e.text = str(o.get("story", ""))
	story_e.custom_minimum_size = Vector2(0, 110)
	story_e.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	inspect_box.add_child(story_e)
	var fields := func() -> Dictionary:
		return {"name": name_e.text, "title": title_e.text, "icon": QuestPanel._opt_id(icon_o), "color": QuestPanel._opt_id(col_o), "greet": greet_e.text, "story": story_e.text}
	var save := UIKit.btn("💾 Save changes", func():
		Session.request({"type": "dm_npc", "at": at, "params": fields.call()})
		_inspect_key = "~"
		_refresh_ui(), "Players see the new name, look and words at once")
	save.add_theme_color_override("font_color", UIKit.GOLD)
	inspect_box.add_child(save)
	inspect_box.add_child(UIKit.check("Hidden from the players", bool(o.get("hidden", false)), func(p):
		Session.request({"type": "dm_npc", "at": at, "params": {"hidden": p}})))
	var row := UIKit.hbox(4)
	row.add_child(UIKit.expand(UIKit.btn("💬 Talk", func(): _open_talk("", nid), "See the conversation as the players will (you can't take on quests yourself)")))
	row.add_child(UIKit.expand(UIKit.btn("📚 To library", func():
		CharacterStore.save_npc(fields.call())
		_fill_npc_lib()
		_flash("%s is in your NPC library: put them down in any game from the Map tab (Objects)." % name_e.text), "Save this NPC to use again in other games")))
	inspect_box.add_child(row)
	# Their quests.
	var mine: Array = Quests.list(Session.vstate).filter(func(q): return str(q.get("giver", "")) == nid)
	inspect_box.add_child(UIKit.lbl("Quests they give", 14, UIKit.GOLD))
	for q in mine:
		var qid := str(q.id)
		var qb := UIKit.btn("%s  (%s)" % [str(q.title), Quests.STATUS_NAMES.get(Quests.status_of(q), "")], func(): _open_quests(qid), "Open it in 🧭 Quests")
		qb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		qb.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		inspect_box.add_child(qb)
	if mine.is_empty():
		inspect_box.add_child(UIKit.lbl("None yet." + (" Adventure townsfolk make up their own work when the party talks to them." if str(o.get("role", "")) != "" else ""), 12, UIKit.MUTED))
	inspect_box.add_child(UIKit.btn("＋ Write a quest for them", func():
		_open_quests("+")
		quest_panel.new_giver = nid
		quest_panel._key = 0
		quest_panel.refresh(), "Opens 🧭 Quests with a new quest from this NPC"))
	inspect_box.add_child(UIKit.btn("Remove from the map", func():
		Session.request({"type": "dm_object", "at": at})
		sel_obj = Vector2i(-1, -1), "Take them off the map (their quests stay in the log)"))
	inspect_box.add_child(UIKit.lbl("Esc to put it down.", 12, UIKit.MUTED))

## The Map tab's NPC library: saved NPCs to put down again.
var npc_lib_box: VBoxContainer

func _fill_npc_lib() -> void:
	if npc_lib_box == null or not is_instance_valid(npc_lib_box):
		return
	UIKit.clear(npc_lib_box)
	var lib: Array = CharacterStore.npc_library()
	if lib.is_empty():
		var el := UIKit.lbl("Your NPC library is empty: pick an NPC (🔧 below) and press 📚 To library.", 12, UIKit.MUTED)
		el.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		npc_lib_box.add_child(el)
		return
	var items: Array = []
	for e in lib:
		items.append([str(e.name), ("%s, %s" % [e.name, e.title]) if str(e.title) != "" else str(e.name)])
	var opt := UIKit.option(items, null)
	opt.fit_to_longest_item = false
	var row := UIKit.hbox(4)
	row.add_child(UIKit.expand(opt))
	row.add_child(UIKit.btn("Place", func():
		var nm := QuestPanel._opt_id(opt)
		for e in CharacterStore.npc_library():
			if str(e.name) == nm:
				place_npc_params = e
		place_obj = "npc"
		_set_mode("place_object"), "Click the map to put this NPC down"))
	row.add_child(UIKit.btn("✕", func():
		CharacterStore.delete_npc(QuestPanel._opt_id(opt))
		_fill_npc_lib(), "Delete from the library"))
	npc_lib_box.add_child(row)

## Chat's "to" picker: everyone, then each other player.
func _fill_chat_to() -> void:
	if chat_to == null:
		return
	var sig := str(Session.players)
	if sig == _chat_to_sig:
		return
	_chat_to_sig = sig
	var keep := int(chat_to.get_item_id(chat_to.selected)) if chat_to.selected > 0 else 0
	chat_to.clear()
	chat_to.add_item("Everyone", 0)
	var pick := 0
	for pid in Session.players:
		if int(pid) == Session.my_peer():
			continue
		chat_to.add_item("🤫 " + str(Session.players[pid].get("name", "?")), int(pid))
		if int(pid) == keep:
			pick = chat_to.item_count - 1
	chat_to.select(pick)
	_player_wording()

# ================================================================ handouts, notes, pings

## The DM's Notes window, or a player's Handouts window.
func _open_notes(show_id := "") -> void:
	if not is_instance_valid(notes_win):
		notes_win = DialogPanel.new(("📜 Journal" if _player_view() else "📜 Notes") if Session.is_dm() else "📜 Handouts", Vector2(940, 640))
		notes_panel = NotesPanel.new(Session.is_dm())
		notes_win.body.add_child(notes_panel)
		# Solo play has no players to show handouts to.
		if _player_view():
			notes_panel.tabs.set_tab_hidden(2, true)
		ui.add_child(notes_win)
	elif show_id == "":
		notes_win.close()
		return
	if notes_win.minimized:
		notes_win.set_minimized(false)
	if show_id != "":
		notes_panel.show_handout(show_id)

## The DM has just shown a handout: it pops up (players keep it in their Handouts list).
func _show_handout(h: Dictionary) -> void:
	if is_instance_valid(handout_win):
		handout_win.close()
	handout_win = DialogPanel.new("📜 A handout from the DM", Vector2(720, 620))
	var box := UIKit.vbox(8)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	NotesPanel.fill_view(box, h)
	var sc := UIKit.scroll(box)
	UIKit.expand(sc, true, true)
	handout_win.body.add_child(sc)
	handout_win.body.add_child(UIKit.lbl("It stays in your 📜 Handouts window to read again.", 12, UIKit.MUTED))
	ui.add_child(handout_win)
	Sfx.play("chest", 0.0)
	var key := str(h.get("image", ""))
	if key != "" and CharacterStore.bg_texture(key) == null:
		# The picture is still on its way: fill the window again once it arrives.
		var redo := func(k):
			if k == key and is_instance_valid(handout_win):
				UIKit.clear(box)
				NotesPanel.fill_view(box, h)
		Session.bg_arrived.connect(redo, CONNECT_ONE_SHOT)

## Someone pinged a square: a ring there for a moment, and a chime.
func _on_ping(cell: Vector2i, who: String, col: String) -> void:
	stage.add_ping(cell, Color(col) if Color.html_is_valid(col) else UIKit.GOLD, who)
	Sfx.play("ping", 0.0)

func _build_cover_row(dm: bool, sel: Array, c: Dictionary) -> void:
	if not dm and not (sel.size() == 1 and _can_control(c)):
		return
	var eng: CombatEngine = Session.vengine
	var cur: int = eng.manual_cover(c) if sel.size() == 1 else -1
	var row := UIKit.hbox(4)
	row.add_child(UIKit.lbl("Cover", 13, UIKit.MUTED))
	for opt in [[0, "None"], [2, "Half +2"], [5, "¾ +5"]]:
		var v: int = int(opt[0])
		var b := UIKit.btn(("✓ " if cur == v else "") + str(opt[1]), func(): Session.request(_sel_req({"type": "cover", "value": v})),
			"%s: %s to AC and DEX saving throws until the creature moves." % [str(EngineBase.COVER_NAMES[v]).capitalize(), ("+%d" % v) if v > 0 else "nothing"] if v > 0 else "No cover (clears cover set by hand).")
		row.add_child(UIKit.expand(b))
	inspect_box.add_child(row)

## Inspiration (PHB p.125): the DM grants or takes it; a player who has it can hand it to another character.
## Spending it is the "Use Inspiration" switch on the action bar.
func _build_inspiration_row(dm: bool, sel: Array, c: Dictionary) -> void:
	var pcs: Array = sel.filter(func(id): return _find(id).get("kind", "") == "pc")
	if pcs.is_empty():
		return
	var have: bool = pcs.all(func(id): return _find(id).get("inspiration", false))
	if dm:
		inspect_box.add_child(UIKit.btn("✨ Take back Inspiration" if have else "✨ Grant Inspiration", func(): Session.request({"type": "dm_inspiration", "cids": pcs, "on": not have}),
			"Inspiration: the player spends it for advantage on one attack, save or check (the Use Inspiration switch on their action bar). A character has it or not; it doesn't stack."))
		return
	if sel.size() != 1 or not _can_control(c) or not c.get("inspiration", false):
		return
	var others: Array = [["", "✨ Give Inspiration to…"]]
	for o in Session.vengine.all_combatants():
		if o.get("kind", "") == "pc" and o.id != c.id and not o.get("inspiration", false):
			others.append([str(o.id), str(o.name)])
	if others.size() == 1:
		return
	var from_id: String = c.id
	var gi := UIKit.option(others, "", func(id):
		if id != "":
			Session.request({"type": "give_inspiration", "cid": from_id, "to": id}))
	gi.fit_to_longest_item = false
	gi.tooltip_text = "Hand your Inspiration to another player character who has none (a reward for good play at the table)."
	inspect_box.add_child(gi)

## The DM fixes one creature by hand: temporary HP, the HP maximum, spell slots, class resources, hit dice, death
## saves, concentration and any effect on it (request dm_edit). Each number has its own Set button.
func _build_dm_edit(c: Dictionary) -> void:
	var box := UIKit.section(inspect_box, "DM: fix numbers & effects", "inspect.dm_edit", false)
	var cid: String = c.id
	var add_row = func(label: String, val: int, lo: int, hi: int, key: String, sub = null, tip := "") -> void:
		var r := UIKit.hbox(4)
		var l := UIKit.lbl(label, 13, UIKit.MUTED)
		UIKit.expand(l)
		r.add_child(l)
		var sp = UIKit.spin(lo, hi, val)
		sp.update_on_text_changed = true
		r.add_child(sp)
		r.add_child(UIKit.btn("Set", func():
			var q := {"type": "dm_edit", "cid": cid}
			if sub == null:
				q[key] = int(sp.value)
			else:
				q[key] = {sub: int(sp.value)}
			Session.request(q), tip))
		box.add_child(r)
	add_row.call("Temporary HP", int(c.temp_hp), 0, 999, "temp_hp", null, "Set temporary hit points (0 removes them)")
	add_row.call("Hit point maximum", int(c.max_hp), 1, 9999, "max_hp", null, "Change the maximum (current HP is cut down to it). It stays changed through level-ups until set back.")
	for i in c.get("slots_max", []).size():
		var mx: int = int(c.slots_max[i])
		if mx > 0:
			add_row.call("Level %d slots (of %d)" % [i + 1, mx], mx - int(c.slots_used[i]), 0, mx, "slots", i + 1, "Spell slots of this level left")
	if int(c.get("pact_max", 0)) > 0:
		add_row.call("Pact slots, level %d (of %d)" % [int(c.pact_level), int(c.pact_max)], int(c.pact_max) - int(c.pact_used), 0, int(c.pact_max), "pact", null, "Warlock pact slots left")
	for rid in c.get("resources", {}):
		var r: Dictionary = c.resources[rid]
		if int(r.get("max", 0)) > 0:
			add_row.call("%s (of %d)" % [str(r.get("name", rid)), int(r.max)], int(r.get("cur", 0)), 0, int(r.max), "res", str(rid), "Uses left")
	if c.get("hd_max", null) is Dictionary:
		for die in c.hd_max:
			var mxd: int = int(c.hd_max[die])
			add_row.call("Hit dice %s (of %d)" % [str(die), mxd], mxd - int(c.get("hd_used", {}).get(die, 0)), 0, mxd, "hd", str(die), "Hit dice left to spend on a short rest")
	if c.kind == "pc" and int(c.hp) <= 0 and not c.death.get("dead", false):
		var dr := UIKit.hbox(4)
		dr.add_child(UIKit.lbl("Death saves", 13, UIKit.MUTED))
		var ss = UIKit.spin(0, 2, int(c.death.s))
		ss.prefix = "✓"
		dr.add_child(ss)
		var fs = UIKit.spin(0, 2, int(c.death.f))
		fs.prefix = "✗"
		dr.add_child(fs)
		var stc := UIKit.check("stable", bool(c.death.get("stable", false)), func(_p): pass)
		dr.add_child(stc)
		dr.add_child(UIKit.btn("Set", func(): Session.request({"type": "dm_edit", "cid": cid, "death": {"s": int(ss.value), "f": int(fs.value), "stable": stc.button_pressed}}),
			"Successes and failures so far (three of either ends it: use Set HP or Heal to bring the character round)"))
		box.add_child(dr)
	if not c.get("conc", {}).is_empty():
		box.add_child(UIKit.btn("End concentration (%s)" % str(c.conc.get("name", c.conc.get("spell", "spell"))), func(): Session.request({"type": "dm_edit", "cid": cid, "end_conc": true}),
			"The spell it is concentrating on ends, with everything that depends on it"))
	var effs: Array = c.effects.filter(func(e): return str(e.get("name", "")) != "" and str(e.get("eid", "")) != "")
	if not effs.is_empty():
		box.add_child(UIKit.lbl("Effects (✕ removes one)", 13, UIKit.MUTED))
		for e in effs:
			var er := UIKit.hbox(4)
			var el := UIKit.lbl("• %s%s" % [str(e.name), (" (%d rd)" % int(e.rounds)) if int(e.get("rounds", 0)) < 100 else ""], 12, Color("#e0a0ff"))
			UIKit.expand(el)
			er.add_child(el)
			var eid: String = str(e.eid)
			er.add_child(UIKit.btn("✕", func(): Session.request({"type": "dm_edit", "cid": cid, "remove_effect": eid}), "Remove this effect"))
			box.add_child(er)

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
		"[color=#a59cb5]C sheet · Enter confirm · WASD pan · wheel zoom[/color]\n" + \
		"[color=#a59cb5]Alt+click pings a square for everyone · R ruler · P draw · pick a name beside the chat to whisper[/color]"
	if dm:
		txt += "\n[color=#a59cb5]DM: Shift+click moves freely · H hides · Del removes · 📜 Notes for handouts[/color]"
	if compact or OS.has_feature("mobile"):
		# A finger, not a mouse and keyboard (polish chat 6).
		txt = "[color=#8fd0ff]1. Move:[/color] tap a lit square, then ✓ Move here. A [color=#ff9c8f]red path[/color] means an enemy gets a free swing.\n" + \
			"[color=#5cc892]2. Act:[/color] tap an enemy for your odds and Attack, or an action on the bar, then a target.\n" + \
			"[color=#ffb347]3. Per turn:[/color] one action, one bonus action (◐), your movement. One reaction a round.\n" + \
			"[color=#ffd166]4. End Turn[/color] (top right). A long press cancels an action.\n" + \
			"[color=#a59cb5]Drag to pan · pinch to zoom · long press a chest or door for every option · ☰ for the journal, quests and saves[/color]"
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
	return ",".join(_selection()) + ("|o%d,%d" % [sel_obj.x, sel_obj.y] if sel_obj.x >= 0 else "")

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
	r1.add_child(UIKit.btn("Roll", func(): _do_roll(), "Roll for the selected creature(s) now"))
	into.add_child(r1)
	# Advantage / disadvantage and a flat modifier (a ruling: +2 for a clever plan); the DM can roll in secret.
	var ra = UIKit.hbox(4)
	var ao = UIKit.option([[0, "Normal"], [1, "Advantage"], [-1, "Disadvantage"]], roll_adv, func(id): roll_adv = int(id))
	ao.tooltip_text = "Roll with advantage or disadvantage on top of whatever the creature already has (they cancel out, PHB p.173)."
	UIKit.expand(ao)
	ra.add_child(ao)
	var ms = UIKit.spin(-20, 20, roll_mod, func(v): roll_mod = int(v))
	ms.update_on_text_changed = true
	ms.prefix = "±"
	ms.tooltip_text = "A flat bonus or penalty added to the roll (0 = none)"
	ra.add_child(ms)
	if dm:
		var hc = UIKit.check("Secret", roll_hidden, func(p): roll_hidden = p)
		hc.tooltip_text = "Roll behind the screen: the results go to your chat panel only, players just see that the DM rolled. Nothing of theirs is spent (Inspiration, Guidance)."
		ra.add_child(hc)
	into.add_child(ra)
	if not dm:
		return
	var r2 = UIKit.hbox(4)
	var de = UIKit.line(roll_damage, "Damage on fail, e.g. 4d10")
	de.text_changed.connect(func(t): roll_damage = t)
	de.tooltip_text = "Optional. Rolled once; each creature that fails takes it all, and with 'half' a success takes half (Evasion applies to DEX saves)."
	UIKit.expand(de)
	r2.add_child(de)
	r2.add_child(UIKit.check("half", roll_half, func(p): roll_half = p))
	into.add_child(r2)
	var sel := _selection()
	var eng: CombatEngine = Session.vengine
	# Call for a check: each player rolls their own; the DC stays hidden.
	var r3 = UIKit.hbox(4)
	r3.add_child(UIKit.expand(UIKit.btn("📣 Call for this check", func(): _call_check(),
		"Ask the selected creatures' players to roll this check themselves. They see a prompt and their own total; the DC and who passed stay with you. Saves can't be called: use Roll.")))
	if sel.size() > 1:
		var gc = UIKit.check("Group", roll_group, func(p): roll_group = p)
		gc.tooltip_text = "Group check (PHB p.175): with a DC, the group succeeds if at least half succeed. Works for Roll and for a called check."
		r3.add_child(gc)
	into.add_child(r3)
	if sel.size() == 1:
		# A helper for the called check (PHB p.175): advantage on the roll.
		var helpers: Array = [["", "No helper"]]
		for o in eng.all_combatants():
			if o.id != sel[0] and eng.conscious(o) and not _is_hidden(o.id) and not eng.hostile(o, eng.C(sel[0])):
				helpers.append([str(o.id), "Helped by %s" % o.name])
		if not helpers.any(func(h): return h[0] == roll_helper):
			roll_helper = ""
		var ho = UIKit.option(helpers, roll_helper, func(id): roll_helper = str(id))
		ho.fit_to_longest_item = false
		ho.tooltip_text = "Someone helping with the task (the Help action): the called check is rolled with advantage. You decide whether they could really help."
		UIKit.expand(ho)
		into.add_child(ho)
	elif sel.size() == 2:
		# A contest (PHB p.174): the first creature rolls the check picked above, the second this one.
		var a: Dictionary = eng.C(sel[0])
		var b: Dictionary = eng.C(sel[1])
		var rc = UIKit.hbox(4)
		var items2: Array = []
		for a2 in Data.ABILITIES:
			items2.append(["check:" + a2, "%s check" % Data.ABILITY_NAMES[a2]])
		var sk2: Array = Data.SKILLS.keys()
		sk2.sort()
		for s2 in sk2:
			items2.append(["skill:" + s2, str(s2).replace("_", " ").capitalize()])
		var co = UIKit.option(items2, contest_pick, func(id): contest_pick = str(id))
		co.fit_to_longest_item = false
		co.tooltip_text = "%s's check in the contest (%s rolls the check picked above)." % [str(b.get("name", "")), str(a.get("name", ""))]
		UIKit.expand(co)
		rc.add_child(co)
		rc.add_child(UIKit.btn("⚔ Contest", func(): _contest(),
			"%s (the check above) against %s (this check). The higher total wins; a tie leaves things as they were." % [str(a.get("name", "")), str(b.get("name", ""))]))
		into.add_child(rc)

## The DM's 📣 Call: the roll-box pick, DC and options go to every selected creature's player.
func _call_check() -> void:
	var parts: PackedStringArray = roll_pick.split(":")
	if parts[0] == "save":
		_flash("Saves can't be called for: use Roll. Pick a check, skill or tool to call for.")
		return
	var req := {"type": "dm_call_check", "pick": roll_pick, "dc": roll_dc, "adv": roll_adv, "mod": roll_mod, "group": roll_group}
	if roll_helper != "":
		req.helper = roll_helper
	Session.request(_sel_req(req))

func _contest() -> void:
	var sel := _selection()
	if sel.size() != 2:
		return
	var a_pick: String = roll_pick if not roll_pick.begins_with("save:") else "skill:athletics"
	Session.request({"type": "dm_contest", "a": sel[0], "b": sel[1], "a_pick": a_pick, "b_pick": contest_pick, "hidden": roll_hidden, "adv_a": roll_adv})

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
	req.adv = roll_adv
	req.mod = roll_mod
	if _dm():
		req.hidden = roll_hidden
		req.group = roll_group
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
	stage.marks.reach_cells = []
	move_reach = null
	stage.marks.path_cells = []
	stage.marks.area_cells = []
	stage.marks.target_cells = []
	stage.marks.object_cells = []
	stage.marks.range_ft = 0
	stage.marks.show_spawns = _dm() and not Session.vstate.in_combat
	for id in stage.creature_ids():
		stage.mark_creature(id, Session.vstate.in_combat and eng.current().get("id", "") == id, id == selected_cid or id == control_cid or id in selected_ids)
	if c.is_empty():
		stage.redraw_marks()
		return
	if mode == "target":
		var a: Dictionary = pending.action
		stage.marks.range_center = eng.center_of(c)
		stage.marks.range_side = int(sqrt(eng.occupied_cells(c).size()))
		stage.marks.range_ft = int(a.range)
		# Spiritual Weapon: its reach is measured from where it floats; the squares it can fly to are lit up.
		if a.get("via_weapon", false) and eng.sw_pos(c).x >= 0:
			stage.marks.range_center = Vector2(eng.sw_pos(c)) + Vector2(0.5, 0.5)
			stage.marks.range_side = 1
			if a.target == "point":
				stage.marks.reach_cells = eng.sw_reach(c).keys()
		for o in Session.vstate.combatants.values():
			if _valid_target(c, a, o):
				stage.set_targetable(o.id, true)
		if a.target == "object":
			for ob in MapObjects.valid_targets(eng, c, a):
				if Fog.cell_visible(fog_view, eng, ob.pos):
					stage.marks.object_cells.append(ob.pos)
	elif mode == "" and Session.vstate.in_combat and eng.is_turn_of(c) and _can_control(c):
		# The search itself, not reachable()'s Dictionary: building that took about a third of the time.
		move_reach = eng.flood(c, eng.move_budget(c))
		stage.marks.reach_cells = move_reach.stop_cells()
	stage.redraw_marks()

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
			# Master Transmuter's Restore Life (long_dead) has no one-minute limit.
			if eng.hostile(c, o) or not (eng.revivable(o) or (a.get("long_dead", false) and o.death.dead)): return false
		"creature":
			if not eng.alive(o): return false
		_:
			return false
	# Spiritual Weapon: the floating weapon has to reach the creature (it flies 20 ft, then strikes within 5 ft).
	if a.get("via_weapon", false):
		return eng.sw_strike_spot(c, o).x >= 0
	# Manifest Mind (Order of Scribes): a wizard spell can reach from the spectral mind's space.
	var via_mind: bool = a.get("kind", "") == "spell" and o.id != c.id and eng._cast_from_mind(c, a, o.pos, o)
	if int(a.range) > 0 and eng.dist(c, o) > int(a.range) and not via_mind:
		# A touch spell can go through the caster's familiar, if it is beside the target.
		return not eng.touch_courier(c, a, o).is_empty()
	if o.id != c.id and eng.sight_needed(a) and not eng.can_see(c, o):
		return false
	return o.id == c.id or eng.los(c, o) or via_mind

## The pointer over `cell`: the move path, the area or the target under it, and the tip (read-only, see _refresh_ui).
func _preview_at(cell: Vector2i) -> void:
	var eng_m: CombatEngine = Session.vengine
	if eng_m != null:
		eng_m.memo_open()
	_preview_at_in(cell)
	if eng_m != null:
		eng_m.memo_close()

func _preview_at_in(cell: Vector2i) -> void:
	var eng: CombatEngine = Session.vengine
	var c = eng.C(control_cid)
	stage.marks.hover = cell
	stage.marks.piece = pointer_cid if Vector2i(pointer_at.floor()) == cell else ""
	_hover_usable(c, cell)
	stage.marks.path_cells = []
	stage.marks.path_danger = false
	stage.marks.area_cells = []
	stage.marks.aim_corner = stage.marks.NO_CORNER
	tip.visible = false
	if c.is_empty() and mode == "":
		# Nobody to play (yet): hovering a creature still says who it is.
		var oc = _creature_at_pointer(cell)
		if not oc.is_empty():
			_show_tip(_creature_tip(oc))
		stage.redraw_marks()
		return
	if c.is_empty():
		stage.redraw_marks()
		return
	if mode == "aim_light":
		stage.marks.area_cells = Lighting.beam_cells(eng, c, cell)
		stage.marks.area_color = Color("#ffe08a")
		if cell != c.pos:
			_show_tip("[b]Aim the beam here[/b]\nClick to turn %s (free). Right-click or Esc to cancel." % _bb(str(c.name)))
	elif mode == "target":
		stage.marks.area_color = Color(1, 0.5, 0.2)
		var a: Dictionary = pending.action
		var area: Dictionary = _aim_area(a)
		var pt: Vector2i = _aim_point(a, cell)
		if a.target in ["point", "self_area"] or (a.target == "self" and not area.is_empty()):
			if not area.is_empty():
				var from_self: bool = a.target == "self_area" or area.get("shape", "") in ["cone", "line", "emanation"]
				stage.marks.area_cells = eng.area_cells(c, area, pt, from_self)
				if EngineBase.corner_area(area, from_self) and a.target == "point":
					stage.marks.aim_corner = pt
				var hits: Array = eng.creatures_in_cells(stage.marks.area_cells, c.id if from_self else "").filter(_seen)
				var foes = hits.filter(func(o): return eng.hostile(c, o)).size()
				var friends = hits.size() - foes
				var txt := "[b]%s[/b]\n%d %s in the area" % [_bb(a.name), foes, "enemy" if foes == 1 else "enemies"]
				if friends > 0:
					txt += "\n[color=#ff9c8f]⚠ %d all%s caught in it too[/color]" % [friends, "y is" if friends == 1 else "ies are"]
				_show_tip(txt, Color("#ff9c8f") if friends > 0 else UIKit.GOLD)
			else:
				stage.marks.area_cells = [cell]
			if a.target == "point" and int(a.range) > 0 and eng.dist_to_point(c, pt, area) > int(a.range) and not a.get("no_los", false) and not (a.get("kind", "") == "spell" and eng._cast_from_mind(c, a, cell, {})):
				_show_tip("[color=#ff9c8f]Out of range[/color] (%d ft max)" % int(a.range), UIKit.BAD)
			elif a.target == "point" and a.get("via_weapon", false):
				if eng.sw_reach(c).has(cell) and cell != eng.sw_pos(c):
					_show_tip("[b]%s[/b]\nThe weapon flies here (%d ft)." % [_bb(a.name), int(eng.sw_reach(c)[cell])])
				else:
					_show_tip("[color=#ff9c8f]Too far[/color]: the weapon flies only 20 ft, and not through walls", UIKit.BAD)
		elif a.target == "object":
			var ob: Dictionary = MapObjects.target_at(eng, c, a, cell) if Fog.cell_visible(fog_view, eng, cell) else {}
			if ob.is_empty():
				if not MapObjects.at(Session.vstate, cell).is_empty() and Fog.cell_visible(fog_view, eng, cell):
					_show_tip("[color=#ff9c8f]%s can't be used on that[/color]" % _bb(a.name), UIKit.BAD)
			elif stage.marks.object_cells.has(cell):
				var txt := "[b]%s[/b] → %s" % [_bb(a.name), MapObjects.tip(ob, _dm())]
				if a.has("atk"):
					var pw: int = 5 if eng.power_attack_on(c, a.atk, a.atk.get("melee", true)) else 0
					var p := eng.hit_chance(int(a.atk.to_hit) - pw, MapObjects.ac_of(ob), 0)
					txt += "\n%s%s" % [_odds("Hit chance", p), _odds_word(p)]
				_show_tip(txt)
			else:
				_show_tip("[color=#ff9c8f]Out of reach[/color]: %s reaches %d ft" % [_bb(a.name), int(a.range)], UIKit.BAD)
		else:
			var o = _target_at(cell, a)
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
		var reach: PathFlood = move_reach
		var in_reach: bool = reach != null and reach.has(cell)
		var obj_here: Array = MapObjects.at(Session.vstate, cell) if Fog.cell_visible(fog_view, eng, cell) else []
		# Traps and secret doors nobody has found stay secret (the DM sees them unless previewing the party's view).
		obj_here = obj_here.filter(func(ob): return not MapObjects.hidden(ob) or (_dm() and not fog_preview))
		if not o2.is_empty():
			_show_tip(_creature_tip(o2))
		elif not obj_here.is_empty() and not (Session.vstate.in_combat and in_reach):
			_show_tip(MapObjects.tip(obj_here[0], _dm()) + ("\n[color=#a59cb5]Click to use it · right-click for every option[/color]" if _tips_on() else ""))
		elif _spirit_weapon_tip(cell) != "" and not (Session.vstate.in_combat and in_reach):
			_show_tip(_spirit_weapon_tip(cell))
		elif Session.vstate.in_combat and eng.is_turn_of(c) and _can_control(c) and in_reach and not reach.occupied_at(cell):
			var path: Array = reach.path_to(cell)
			stage.marks.path_cells = [c.pos] + path
			var cost := reach.cost_at(cell)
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
				stage.marks.path_danger = true
			# A trap the party knows about on the square: say so (the move would set it off).
			if MapObjects.avoids(eng, c, cell):
				txt += "\n[color=#ff9c8f]⚠ A known trap is on that square: stepping there sets it off.[/color]"
				stage.marks.path_danger = true
				threats.append(c)
			_show_tip(txt, UIKit.BAD if not threats.is_empty() else UIKit.GOLD)
	elif mode == "paint" or mode == "spawn" or mode == "place_monster" or mode == "place_object" or mode == "pick_object":
		stage.marks.area_cells = _brush_cells(cell) if mode == "paint" else [cell]
		stage.marks.area_color = Color(0.6, 0.8, 1.0)
	stage.redraw_marks()

## The hover text for a floating spiritual weapon on `cell` ("" when there is none, or it is out of sight).
func _spirit_weapon_tip(cell: Vector2i) -> String:
	if not Fog.cell_visible(fog_view, Session.vengine, cell):
		return ""
	for sw in MapStage.spirit_weapons(Session.vstate):
		if sw.pos == cell:
			return "[b]Spiritual Weapon[/b] (%s's)\n[color=#a59cb5]A floating spectral weapon, not a creature. On its caster's turn, a bonus action: it flies up to 20 ft and strikes a creature within 5 ft of it.[/color]" % _bb(sw.caster)
	return ""

func _target_tip(c: Dictionary, a: Dictionary, o: Dictionary) -> String:
	var eng: CombatEngine = Session.vengine
	if a.kind == "weapon" or a.has("atk"):
		var atk: Dictionary = a.atk
		# Spiritual Weapon strikes from the square beside the target it flies to.
		var od: Dictionary = eng.attack_odds_from(c, eng.sw_strike_spot(c, o), o, atk, {"spell": true}) if a.get("via_weapon", false) else eng.attack_odds(c, o, atk)
		var p: float = od.p
		var dmg = 0.0
		for d in atk.damage:
			dmg += Dice.average(d.dice)
		if od.power:
			dmg += 10
		return "[b]%s[/b] → %s\n%s%s   ·   ~%d damage%s%s" % [_bb(atk.name), _bb(o.name), _odds("Hit chance", p), _adv_txt(od.adv), int(dmg), _odds_notes(od), _odds_word(p)] + _light_note(c, o)
	if a.kind == "spell":
		var sp = Data.spell(a.spell)
		var cb = sp.get("combat", null)
		if cb is Dictionary:
			if cb.get("attack", null) != null:
				var atk2 := {"to_hit": int(a.spell_attack), "melee": cb.attack == "melee", "range": int(sp.range)}
				# Spiritual Weapon appears beside the creature and strikes from there.
				var od2: Dictionary = eng.attack_odds_from(c, eng.sw_cast_spot(c, o), o, atk2, {"spell": true}) if str(cb.get("special", "")) == "spiritual_weapon" else eng.attack_odds(c, o, atk2, {"spell": true})
				var p2: float = od2.p
				return "[b]%s[/b] → %s\n%s%s%s%s" % [_bb(sp.name), _bb(o.name), _odds("Hit chance", p2), _adv_txt(od2.adv), _odds_notes(od2), _odds_word(p2)] + _light_note(c, o)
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
	return "\n[color=%s]%s[/color]" % [_odds_color(p), "Good odds" if p >= 0.65 else ("About even" if p >= 0.4 else "Unlikely")]

## What went into a hit chance beyond advantage: the final bonus against the final AC, then any Sharpshooter,
## Bless, cover, Halfling Lucky... that changed it.
func _odds_notes(od: Dictionary) -> String:
	var bits: PackedStringArray = od.get("notes", PackedStringArray())
	var line := "%+d vs AC %d" % [int(od.to_hit), int(od.ac)]
	if not bits.is_empty():
		line += "  ·  " + ", ".join(bits)
	return "\n[color=#a59cb5]%s[/color]" % line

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
	var al := Rules.alignment_of(o)
	if al != "":
		txt += "  [color=#a59cb5]%s[/color]" % Rules.alignment_name(al)
	var frac := float(maxi(int(o.hp), 0)) / maxf(1.0, float(o.max_hp))
	var hp_col := "#5cc892" if frac > 0.5 else ("#e8b84a" if frac > 0.25 else "#ff7a6a")
	if o.get("dead", false) or o.get("death", {}).get("dead", false):
		txt += "\n[color=#ff7a6a]Dead[/color]"
	elif _dm() or o.team == "party":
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
	if eng.alt(o) > 0:
		txt += "\n[color=#8fd0ff]Flying %d ft up[/color]%s" % [eng.alt(o), "" if mine.is_empty() or mine.id == o.id else "  [color=#a59cb5](%d ft from you)[/color]" % eng.dist(mine, o)]
	if o.has("mount") and not eng.mount_of(o).is_empty():
		txt += "\n[color=#ffd166]Riding %s[/color]" % _bb(str(eng.mount_of(o).name))
	elif o.has("rider") and not eng.rider_of(o).is_empty():
		txt += "\n[color=#ffd166]Ridden by %s[/color] [color=#a59cb5](the small token on top)[/color]" % _bb(str(eng.rider_of(o).name))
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
			var free_txt := ""
			if int(a.get("free_at", 0)) == int(L):
				free_txt = "  (no slot: %s)" % ("Signature Spell" if str(a.get("free_res", "")) != "" else "Spell Mastery")
			# A monk's ki spells (Searing Arc Strike): ki instead of a slot.
			if int(a.get("ki_cost", 0)) > 0:
				free_txt = "  (%d ki)" % (int(a.ki_cost) + int(L) - int(a.level))
			items.append([L, "Cast at level %d%s%s" % [L, "" if L == a.level else "  (upcast)", free_txt]])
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
			# What was already chosen (a spell's slot) is carried along.
			var kept: Dictionary = pending.duplicate()
			UIKit.popup_choice(ui, str(a.get("choice_title", a.name)), a.choices, func(k):
				kept.choice = k
				_resume_action(a, kept))
			return
		opts[str(a.choice_key)] = pending.choice
	# ...and a second pick (Find Familiar: the form, then what kind of spirit it is): a.choices2.
	if a.get("choices2", []).size() > 0 and str(a.get("choice_key2", "")) != "":
		if not pending.has("choice2"):
			var kept2: Dictionary = pending.duplicate()
			UIKit.popup_choice(ui, str(a.get("choice_title2", a.name)), a.choices2, func(k):
				kept2.choice2 = k
				_resume_action(a, kept2))
			return
		opts[str(a.choice_key2)] = pending.choice2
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

## The damage types to offer for a spell (Chromatic Orb, Dragon's Breath, an element to pick, the Awakened Spellbook):
## the engine's list, which it also checks the pick against.
func _dtype_options(c: Dictionary, a: Dictionary, slot: int) -> Array:
	return Session.vengine.dtype_options(c, a, slot)

func _max_targets(a: Dictionary) -> int:
	var n = int(a.get("max_targets", 1)) + int(a.get("targets_per_slot", 0)) * maxi(0, int(pending.get("slot", 0)) - int(a.get("level", 0)))
	var c = Session.vengine.C(control_cid)
	# Split Enchantment (Enchantment 10th): a second creature.
	if a.get("split", false) and n == 1:
		n = 2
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
	return not Session.vstate.in_combat or eng.is_turn_of(c) or _dm()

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
			var what = "a point" if a.target in ["point", "self_area"] else (("any number of targets" if mx >= 99 else "up to %d targets" % mx) if mx > 1 else "a target")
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
			var what_obj: String = MapObjects.TRAPS[place_trap].name.to_lower() + " trap" if place_obj == "trap" else (str(MapObjects.SIEGE.info(place_obj.trim_prefix("siege:")).get("name", "siege engine")).to_lower() + (" (yours)" if place_ally else " (a foe's)") if place_obj.begins_with("siege:") else MapObjects.KINDS[place_obj].name.to_lower())
			mode_lbl.text = "Click to place: %s%s (click an object to remove it)" % [what_obj, (" (locked, DC %d)" % place_dc) if place_obj_locked and (place_obj == "chest" or MapObjects.KINDS.get(place_obj, {}).get("door", false)) else ""]
		"pick_object":
			mode_lbl.text = "Click a door, secret door, trap, lamp or NPC to change it in the details panel"
		"ruler":
			mode_lbl.text = "Ruler: drag on the map to measure (R or Esc to stop)"
		"draw":
			mode_lbl.text = "Drawing in %s: drag to draw · Shift+click a line to erase it · [ ] colour (P or Esc to stop)" % Drawings.COLOR_NAMES[draw_col]
			stage.marks.draft_color = Color(Drawings.COLORS[draw_col])
	cancel_btn.text = "✕ Cancel" if m in ["target", "aim_light"] else "✕ Stop"
	if m == "target" and _card_aim != "":
		_card_autotarget.call_deferred()   # the enemy card's Attack, after a slot or choice popup
	_place_prompt.call_deferred()
	_refresh_highlights()

## Right-click or Esc out of a mode (with a sound when backing out of aiming an action).
func _user_cancel() -> void:
	if mode in ["target", "aim_light"]:
		Sfx.play("cancel", 0.0)
	_cancel_mode()

## Number keys 1-9 and 0 press the first ten hotbar buttons in the order they are shown.
func _press_hotkey(slot: int) -> void:
	var buttons: Array = _hot_buttons()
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
	ruler_drag = false
	if drawing or not stage.marks.draft.is_empty():
		drawing = false
		stage.marks.draft = PackedVector2Array()
		stage.redraw_marks()
	if not stage.marks.ruler.is_empty():
		stage.marks.ruler = []
		stage.redraw_marks()
		Session.share_ruler(Vector2i(-1, -1), Vector2i(-1, -1))   # put it away on everyone's screen too
	prompt_box.visible = false
	confirm_btn.visible = false
	tip.visible = false
	_card_aim = ""
	_disarm_move()
	_refresh_highlights()

## Show the ruler to everyone else: at most every RULER_SEND_MS while it moves (now = true sends at once), and
## again every second or so while it stays out, so other screens keep it (see MapView.set_shared_ruler).
const RULER_SEND_MS := 60
var _ruler_sent_ms := -100000

func _share_ruler(now: bool) -> void:
	if stage.marks.ruler.size() < 2:
		return
	var t := Time.get_ticks_msec()
	if not now and t - _ruler_sent_ms < RULER_SEND_MS:
		return
	_ruler_sent_ms = t
	Session.share_ruler(stage.marks.ruler[0], stage.marks.ruler[1])

func _brush_cells(cell: Vector2i) -> Array:
	var out: Array = []
	for dx in brush:
		for dy in brush:
			out.append(cell + Vector2i(dx, dy))
	return out

# ================================================================ input

## The pointer's last place on the map (mouse or finger; a point, in squares), for snapping point-aimed spheres to
## a grid corner.
var pointer_at := Vector2.ZERO
## The creature whose standing piece it was on (3D; on the flat map always "": there a piece is its square).
var pointer_cid := ""

## Modes that act on the ground: a piece standing in the way (3D) doesn't stand for its square then.
const GROUND_MODES := ["paint", "draw", "spawn", "place_monster", "place_object"]

func _cell_under_mouse() -> Vector2i:
	var pieces: bool = not mode in GROUND_MODES
	pointer_at = stage.pointer_point(pieces)
	pointer_cid = stage.pointer_creature() if pieces else ""
	return Vector2i(floori(pointer_at.x), floori(pointer_at.y))

## How far (screen pixels) the mouse may move with a button down and still click, on the 3D map.
const CLICK_SLOP := 6.0

## A mouse button on the 3D map does nothing until it is let go or has moved. Moved more than CLICK_SLOP it drags the
## view: the left one slides it, the right one turns and tilts it. Let go before that, it is the click it is on the
## flat map. So turning or sliding the view never puts an aimed spell away, opens a menu or walks anyone anywhere.
## (Tools that draw with a drag keep the left button, and alt+click pings at once.) True when the event is taken.
func _press_3d(mb: InputEventMouseButton) -> bool:
	if not mb.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		return false
	if not mb.pressed:
		return _drag_3d(mb)
	if mb.button_index == MOUSE_BUTTON_LEFT and (mode in TOUCH_DRAG_MODES or mb.alt_pressed):
		return false
	if held.is_empty() or held.button == mb.button_index:
		held = {"button": mb.button_index, "at": mb.position, "shift": mb.shift_pressed, "ctrl": mb.ctrl_pressed or mb.meta_pressed}
		turning = false
		sliding = false
	return true

## The rest of it: the mouse moving with a button held on the 3D map, and the button let go. Called before the HUD
## gets the event (_input), so a drag goes on over the panels. True when the event is taken.
func _drag_3d(event: InputEvent) -> bool:
	if not stage.is_3d():
		return false
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if panning:
			stage.drag(mm.position - mm.relative, mm.position)
			return true
		if held.is_empty():
			return false
		var from: Vector2 = mm.position - mm.relative
		if not (turning or sliding):
			if mm.position.distance_to(held.at) <= CLICK_SLOP:
				return true
			turning = held.button == MOUSE_BUTTON_RIGHT
			sliding = not turning
			from = held.at
			tip.visible = false
		var by := mm.position - from
		if turning:
			stage.turn(-by.x * 0.008)
			stage.tilt(by.y * 0.006)
		else:
			stage.drag(from, mm.position)
		return true
	if event is InputEventMouseButton and not event.pressed and not held.is_empty() and held.button == event.button_index:
		var h := held
		held = {}
		if turning or sliding:
			turning = false
			sliding = false
			if not _pointer_on_hud():
				_preview_at(_cell_under_mouse())
		elif h.button == MOUSE_BUTTON_LEFT:
			_on_left_click(_cell_under_mouse(), h.shift, h.ctrl)
		elif mode != "":
			_user_cancel()
		else:
			_thing_menu(_cell_under_mouse())
		return true
	return false

## The camera of a 3D view moved under a mouse that lies still: what is under the pointer may have changed.
func _follow_view() -> void:
	if not stage.view_moved() or not _mouse_on_map or not held.is_empty() or panning or not touches.is_empty() or get_viewport().gui_get_hovered_control() != null:
		return
	var cell := _cell_under_mouse()
	if cell != stage.marks.hover or pointer_cid != stage.marks.piece:
		_preview_at(cell)

var _mouse_on_map := false   # the last the mouse did was move over the map

## The area an aimed action would place (a zone being moved previews the spell's own area).
func _aim_area(a: Dictionary) -> Dictionary:
	var area: Dictionary = a.get("area", {})
	return area if not area.is_empty() else a.get("zone_area", {})

## Where a point-aimed sphere would start: the grid intersection nearest the pointer (DMG p.251), named by the
## square on its bottom-right (EngineBase.corner_area). Other actions aim at the square itself.
func _aim_point(a: Dictionary, cell: Vector2i) -> Vector2i:
	if a.get("target", "") != "point" or not EngineBase.corner_area(_aim_area(a)):
		return cell
	if Vector2i(floori(pointer_at.x), floori(pointer_at.y)) != cell:
		return cell   # not from the pointer (a token click): the square's top-left corner
	return Vector2i(roundi(pointer_at.x), roundi(pointer_at.y))

## The mouse wheel belongs to whatever it started on until it rests for WHEEL_LATCH_MS: the map (zoom) or the HUD
## (a list scrolls). So a list scrolled to its end doesn't go on to zoom the map, and a zoom that drifts over a panel
## doesn't start scrolling it.
const WHEEL_LATCH_MS := 350
var _wheel_on_hud := false
var _wheel_ms := -100000

func _is_wheel(event: InputEvent) -> bool:
	return event is InputEventMouseButton and (event as InputEventMouseButton).button_index in \
		[MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]

## The pointer is on a part of the HUD that keeps the map's input: a stopping control or a scrolling list.
func _pointer_on_hud() -> bool:
	var c := get_viewport().gui_get_hovered_control()
	while c != null:
		if c is ScrollContainer or c.mouse_filter == Control.MOUSE_FILTER_STOP:
			return true
		c = c.get_parent() as Control
	return false

## `p` (viewport coordinates) is on the top bar: the initiative strip and its buttons, never the map under them.
func _on_top_bar(p: Vector2) -> bool:
	return top_bar != null and top_bar.is_visible_in_tree() and top_bar.get_global_rect().has_point(p)

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		# Another window took the mouse: the button may be let go there.
		held = {}
		turning = false
		sliding = false

func _input(event: InputEvent) -> void:
	if event is InputEventMouse and event.device != InputEvent.DEVICE_ID_EMULATION and _drag_3d(event):
		get_viewport().set_input_as_handled()
		return
	if not _is_wheel(event) or not (event as InputEventMouseButton).pressed:
		return
	var now := Time.get_ticks_msec()
	var on_hud := _pointer_on_hud()
	if now - _wheel_ms > WHEEL_LATCH_MS:
		_wheel_on_hud = on_hud
	_wheel_ms = now
	if _wheel_on_hud and not on_hud:
		get_viewport().set_input_as_handled()   # a list's scroll that drifted onto the map: not a zoom
	elif not _wheel_on_hud and on_hud:
		# A zoom that drifted onto a panel: keep zooming, and leave the panel's lists where they are.
		get_viewport().set_input_as_handled()
		var mb := event as InputEventMouseButton
		if not _align_open() and mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			stage.zoom_at_pointer(1.1 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.1)

func _unhandled_input(event: InputEvent) -> void:
	# The wheel on a list (scrolled to its end) or on the HUD: the list's, never the map's zoom.
	if _is_wheel(event) and (_wheel_on_hud or _pointer_on_hud()):
		return
	# A click or tap on the top bar that its control let go of (it was rebuilt under the pointer): not the map's.
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed and _on_top_bar((event as InputEventMouseButton).position):
		return
	if event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed and _on_top_bar((event as InputEventScreenTouch).position):
		return
	# Lining up the background: the map's clicks, Ctrl+wheel and arrow keys move the picture, not tokens.
	if _align_open() and not (event is InputEventKey and _typing()) and bg_align.map_input(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		_touch_input(event)
		return
	if (event is InputEventMouseButton or event is InputEventMouseMotion) and event.device == InputEvent.DEVICE_ID_EMULATION \
			and not (mode in TOUCH_DRAG_MODES and touches.size() <= 1):
		return   # a finger pretending to be the mouse: _touch_input has it
	if event is InputEventMouseButton:
		var mb = event as InputEventMouseButton
		if stage.is_3d() and _press_3d(mb):
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			stage.zoom_at_pointer(1.1)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			stage.zoom_at_pointer(1.0 / 1.1)
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			panning = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			if mode != "":
				_user_cancel()
			elif not _thing_menu(_cell_under_mouse()):
				panning = true
		elif mb.button_index == MOUSE_BUTTON_RIGHT and not mb.pressed:
			panning = false
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed and mb.alt_pressed:
				# Alt+click: ping the square for everyone.
				Session.ping(_cell_under_mouse())
			elif mb.pressed:
				_on_left_click(_cell_under_mouse(), mb.shift_pressed, mb.ctrl_pressed or mb.meta_pressed)
			elif painting:
				painting = false
				_flush_paint()
			elif ruler_drag:
				ruler_drag = false
				_share_ruler(true)   # where it ended up
			elif drawing:
				_finish_line()
	elif event is InputEventMouseMotion:
		var mm = event as InputEventMouseMotion
		if _drag_3d(mm):
			return
		if panning:
			stage.pan(-mm.relative)
		_mouse_on_map = true
		var cell = _cell_under_mouse()
		if painting and mode == "paint":
			for p in _brush_cells(cell):
				if not p in paint_buffer:
					paint_buffer.append(p)
		if drawing and mode == "draw":
			var mp := _map_point()
			if stage.marks.draft.is_empty() or mp.distance_to(stage.marks.draft[stage.marks.draft.size() - 1]) >= 0.15:
				if stage.marks.draft.size() < Drawings.MAX_POINTS:
					stage.marks.draft.append(mp)
				stage.redraw_marks()
		if ruler_drag and mode == "ruler" and (stage.marks.ruler.size() < 2 or stage.marks.ruler[1] != cell):
			stage.marks.ruler = [ruler_from, cell]
			_share_ruler(false)
			stage.redraw_marks()
		if cell != stage.marks.hover or mode == "target" or pointer_cid != stage.marks.piece:
			_preview_at(cell)
	elif event is InputEventKey and event.pressed and not event.echo:
		if _typing():
			return
		match event.keycode:
			KEY_ESCAPE:
				if mode != "":
					_user_cancel()
				elif _dm() and sel_obj.x >= 0:
					sel_obj = Vector2i(-1, -1)
					_inspect_key = "~"
					_refresh_ui()
				elif _dm() and selected_cid != "":
					selected_cid = ""
					selected_ids = []
					_refresh_ui()
			KEY_F1:
				if _player_view():
					_flash("Adventure mode has no DM tools: you play the party. For fixing or testing, turn on Admin mode in ☰ View.")
				elif dm_box != null:
					_set_panel("dm", not dm_shown)
			KEY_F2:
				_set_panel("side", not side_shown)
			KEY_F3:
				_map_only(side_shown or (dm_box != null and dm_shown))
			KEY_F11:
				_toggle_fullscreen()
			KEY_V:
				_set_view_3d(not stage.is_3d())
			KEY_HOME:
				stage.north_up()
			KEY_E:
				if not end_btn.disabled:
					Session.request({"type": "end_turn"})
			KEY_ENTER, KEY_KP_ENTER:
				_confirm_targets()
			KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9, KEY_0:
				# Hotbar shortcuts: the number on each of the first ten buttons, in the order shown.
				var slot: int = 9 if event.keycode == KEY_0 else int(event.keycode - KEY_1)
				_press_hotkey(slot)
			KEY_R:
				# The ruler: measure in feet (diagonals count 5 ft, as the game moves).
				if mode == "ruler":
					_user_cancel()
				else:
					if mode != "":
						_cancel_mode()
					_set_mode("ruler")
			KEY_M:
				_open_world_map()
			KEY_P:
				_toggle_draw()
			KEY_BRACKETLEFT, KEY_BRACKETRIGHT:
				if mode == "draw":
					draw_col = posmod(draw_col + (1 if event.keycode == KEY_BRACKETRIGHT else -1), Drawings.COLORS.size())
					_set_mode("draw")
			KEY_L:
				if mode == "aim_light":
					_user_cancel()
				else:
					_start_aim_light()
			KEY_DELETE:
				if _dm() and mode == "":
					_remove_selected()
			KEY_Z:
				# Ctrl+Z: the DM takes back the last step (see Session "undo").
				if _dm() and (event.ctrl_pressed or event.meta_pressed) and mode == "":
					Session.request({"type": "undo"})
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
				if _dm() and mode == "" and not _selection().is_empty() and not _selection().any(func(id): return _find(id).kind == "pc"):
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

## The most squares any walk takes in the run of walks starting with move event `e` (and the ones queued right
## after it), so the whole group can share one pace.
func _group_len(e: Dictionary) -> int:
	var most: int = e.get("path", []).size()
	for q in event_queue:
		var t := str(q.get("t", ""))
		if t == "log":
			continue
		if t != "move":
			break
		most = maxi(most, q.get("path", []).size())
	return most

## Wait until every token has finished walking (or, with `one_frame`, just one frame).
func _walks_done(one_frame := false) -> void:
	if one_frame:
		await get_tree().process_frame
		return
	while stage.walking():
		await get_tree().process_frame

func _process(delta: float) -> void:
	if not old_stages.is_empty() and not playing:
		for s in old_stages:
			s.queue_free()
		old_stages.clear()
	stage.step_walks(delta)
	# Outside a fight the camera keeps the walker you control in view.
	if stage.is_walking(control_cid) and stage.creature_shown(control_cid) and not Session.vstate.get("in_combat", false):
		stage.keep_in_view(control_cid, delta)
	# A ruler left out stays on the other screens (they drop one that hasn't been heard of in 4 s).
	if stage.marks.ruler.size() >= 2 and Time.get_ticks_msec() - _ruler_sent_ms > 1500:
		_share_ruler(true)
	# The map's hover tip goes away while the pointer is over the HUD.
	if tip.visible and get_viewport().gui_get_hovered_control() != null:
		tip.visible = false
	_follow_view()
	if rate_lbl != null:
		_count_frame(delta)
	if compact:
		_place_view_box()
	_place_move_ok()
	if enemy_card != null and not compact:
		_place_enemy_card()
	if touches.size() == 1 and not (touch_moved or touch_multi or touch_held) and Time.get_ticks_msec() - touch_start_ms >= TOUCH_HOLD_MS:
		touch_held = true
		_touch_hold(touch_start)
	if _typing():
		return
	var dir = Vector2.ZERO
	var arrows: bool = not (_align_open() and bg_align.wants_arrows())   # the arrows nudge the picture then
	if Input.is_key_pressed(KEY_A) or (arrows and Input.is_key_pressed(KEY_LEFT)): dir.x -= 1
	if Input.is_key_pressed(KEY_D) or (arrows and Input.is_key_pressed(KEY_RIGHT)): dir.x += 1
	if Input.is_key_pressed(KEY_W) or (arrows and Input.is_key_pressed(KEY_UP)): dir.y -= 1
	if Input.is_key_pressed(KEY_S) or (arrows and Input.is_key_pressed(KEY_DOWN)): dir.y += 1
	if dir != Vector2.ZERO:
		stage.pan(dir * 700.0 * delta)
	# Turning a 3D view: Z and X (E is End Turn), Page Up and Page Down tilt.
	if stage.is_3d() and not (Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_META)):
		var by := float(Input.is_key_pressed(KEY_X)) - float(Input.is_key_pressed(KEY_Z))
		var lean := float(Input.is_key_pressed(KEY_PAGEUP)) - float(Input.is_key_pressed(KEY_PAGEDOWN))
		if by != 0.0:
			stage.turn(by * 1.8 * delta)
		if lean != 0.0:
			stage.tilt(lean * 1.2 * delta)

func _touch_cell(p: Vector2) -> Vector2i:
	var pieces: bool = not mode in GROUND_MODES
	var w := stage.point_at(p, pieces)
	pointer_at = w
	pointer_cid = stage.creature_at(p) if pieces else ""
	_mouse_on_map = false
	return Vector2i(floori(w.x), floori(w.y))

## Fingers on the map. One finger: tap = click, drag = pan, hold = cancel the action / look at the square.
## Two fingers: pinch to zoom, move both to pan. Fingers that land on the HUD never get here (the GUI takes them).
func _touch_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			touches[st.index] = st.position
			if touches.size() == 1:
				touch_start = st.position
				touch_start_ms = Time.get_ticks_msec()
				touch_moved = false
				touch_multi = false
				touch_held = false
			else:
				touch_multi = true
				_touch_pinch_start()
				_touch_stop_drawing()
		elif touches.has(st.index):
			touches.erase(st.index)
			_touch_pinch_start()
			if touches.is_empty() and not (touch_moved or touch_multi or touch_held or st.canceled):
				_touch_tap(st.position)
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if not touches.has(sd.index):
			return
		touches[sd.index] = sd.position
		if touches.size() >= 2:
			var ids: Array = touches.keys()
			var a: Vector2 = touches[ids[0]]
			var b: Vector2 = touches[ids[1]]
			if stage.is_3d():
				_two_fingers(a, b)
				return
			var gap := a.distance_to(b)
			var mid := (a + b) / 2.0
			if touch_gap > 0.0 and gap > 1.0:
				stage.pan(touch_mid - mid)
				stage.zoom_about(gap / touch_gap, mid)
			touch_gap = gap
			touch_mid = mid
		elif not (mode in TOUCH_DRAG_MODES) and not _align_open():
			if stage.is_3d():
				# The ground under the finger stays under it.
				var from := sd.position - sd.relative
				if not touch_moved and (touch_multi or sd.position.distance_to(touch_start) > TOUCH_SLOP):
					touch_moved = true
					from = from if touch_multi else touch_start
				if touch_moved:
					stage.drag(from, sd.position)
				return
			if not touch_moved and (touch_multi or sd.position.distance_to(touch_start) > TOUCH_SLOP):
				touch_moved = true
				if not touch_multi:
					stage.pan(-(sd.position - touch_start - sd.relative))   # catch up the slop
			if touch_moved:
				stage.pan(-sd.relative)

## Two fingers on the 3D map. Both going up or down together tilt the view; anything else zooms it by how far apart they
## are, turns it as they turn and slides it as they go, the ground between them staying there. Which it is shows in
## the first bit of the way and holds until a finger lifts, so a pinch never tilts the view by the way.
func _two_fingers(a: Vector2, b: Vector2) -> void:
	var mid := (a + b) * 0.5
	if touch_way == "":
		var da: Vector2 = a - touch_from[0]
		var db: Vector2 = b - touch_from[1]
		var far := maxf(da.length(), db.length())
		var near := minf(da.length(), db.length())
		# (Fingers report one after the other: one may have gone a little way before the other is heard of.)
		if far < TILT_SLOP or (near < far * 0.35 and far < TILT_SLOP * 2.5):
			return
		var level := near >= far * 0.35 and da.y * db.y > 0.0 and absf(da.y) > absf(da.x) * 1.5 and absf(db.y) > absf(db.x) * 1.5
		touch_way = "tilt" if level else "pinch"
	elif touch_way == "tilt":
		stage.tilt((mid.y - touch_mid.y) * 5.4 / maxf(1.0, get_viewport().get_visible_rect().size.y))
	else:
		if touch_gap > 1.0 and a.distance_to(b) > 1.0:
			var by := touch_line.angle_to(b - a)
			if absf(touch_twist) < TWIST_SLOP:
				touch_twist += by
				by = 0.0
			stage.drag(touch_mid, mid)
			stage.zoom_about(a.distance_to(b) / touch_gap, mid)
			if by != 0.0:
				stage.turn_about(by, mid)
	touch_gap = a.distance_to(b)
	touch_line = b - a
	touch_mid = mid

## Measure the pinch from where the first two fingers are now (or stop pinching with fewer than two).
func _touch_pinch_start() -> void:
	touch_gap = 0.0
	touch_way = ""
	touch_twist = 0.0
	touch_from = touches.values().slice(0, 2)
	if touches.size() >= 2:
		var ids: Array = touches.keys()
		touch_gap = (touches[ids[0]] as Vector2).distance_to(touches[ids[1]])
		touch_mid = ((touches[ids[0]] as Vector2) + (touches[ids[1]] as Vector2)) / 2.0

## A second finger landed while one was painting, drawing or measuring: finish that so the pinch doesn't scribble.
func _touch_stop_drawing() -> void:
	if painting:
		painting = false
		_flush_paint()
	if drawing:
		_finish_line()
	if ruler_drag:
		ruler_drag = false
		_share_ruler(true)

## One finger tapped the map without moving. Moves in a fight and area spells take two taps: the first shows the
## path or the area (what hovering does with a mouse), the second on the same square does it.
func _touch_tap(p: Vector2) -> void:
	if mode in TOUCH_DRAG_MODES or _align_open():
		return   # the pretend mouse already did those
	var cell := _touch_cell(p)
	if mode == "":
		_close_enemy_card()
	_preview_at(cell)
	# The first tap shows the path (or the area) with ✓ Move here at its end; a second tap there does it too.
	if _tap_needs_confirm(cell) and cell != touch_armed:
		_arm_move(cell)
		return
	_disarm_move()
	_on_left_click(cell, false, false)

func _tap_needs_confirm(cell: Vector2i) -> bool:
	var eng: CombatEngine = Session.vengine
	if mode == "target":
		var a: Dictionary = pending.get("action", {})
		return str(a.get("target", "")) in ["point", "self_area"] or (str(a.get("target", "")) == "self" and not a.get("area", {}).is_empty())
	if mode != "" or not Session.vstate.in_combat:
		return false
	var c = eng.C(control_cid)
	if c.is_empty() or not _can_control(c) or not eng.in_bounds(cell) or cell == c.pos:
		return false
	return _creature_at_pointer(cell).is_empty() and Quests.npc_at(Session.vstate, cell).is_empty() and eng.is_turn_of(c)

## A long press: what right-click does with a mouse (put the action back), or, with nothing to put back, a look
## at the square (the tip a mouse shows on hover).
func _touch_hold(p: Vector2) -> void:
	if mode in TOUCH_DRAG_MODES or _align_open():
		return
	Input.vibrate_handheld(30)
	_disarm_move()
	if mode != "":
		_user_cancel()
		return
	var cell := _touch_cell(p)
	_preview_at(cell)
	# A chest, door, body or weapon: every option for it (what right-click does with a mouse).
	if _thing_menu(cell, p):
		return
	var o = _creature_at_pointer(cell)
	if not o.is_empty():
		if _card_wanted(Session.vengine.C(control_cid), o):
			_open_enemy_card(o)
		else:
			_show_tip(_creature_tip(o))

## A hidden monster (DM only) whose space covers `cell`.
func _hidden_at(cell: Vector2i) -> Dictionary:
	for h in Session.vstate.get("reserve", {}).values():
		if cell in Session.vengine.occupied_cells(h):
			return h
	return {}

func _on_left_click(cell: Vector2i, shift: bool, ctrl := false) -> void:
	var eng: CombatEngine = Session.vengine
	if mode == "":
		_close_enemy_card()
		if more_open:
			_set_drawer(false)
			_refresh_hotbar()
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
				var preq := {"type": "dm_object", "k": place_obj, "at": cell, "locked": place_obj_locked, "dc": place_dc, "spot": place_spot, "trap": place_trap, "ally": place_ally}
				var had_npc := not Quests.npc_at(Session.vstate, cell).is_empty()
				if place_obj == "npc" and not place_npc_params.is_empty():
					preq.params = place_npc_params
				Session.request(preq)
				# A new NPC: straight to its editor (name it, give it words and a quest).
				if place_obj in ["npc", "board"] and not had_npc and not Quests.npc_at(Session.vstate, cell).is_empty():
					place_npc_params = {}
					sel_obj = cell
					selected_cid = ""
					selected_ids = []
					_set_mode("pick_object")
					_inspect_key = "~"
					_refresh_ui()
			return
		"pick_object":
			var picked: Array = MapObjects.at(Session.vstate, cell).filter(func(ob): return MapObjects.is_door(ob) or MapObjects.is_trap(ob) or MapObjects.is_lamp(ob) or Quests.is_npc(ob))
			if picked.is_empty():
				_flash("No door, trap, lamp or NPC there.")
				return
			sel_obj = cell
			selected_cid = ""
			selected_ids = []
			_inspect_key = "~"
			_refresh_ui()
			return
		"draw":
			if shift:
				_draw_erase_at(_map_point())
			else:
				drawing = true
				stage.marks.draft = PackedVector2Array([_map_point()])
			return
		"ruler":
			ruler_from = cell
			ruler_drag = true
			stage.marks.ruler = [cell, cell]
			_share_ruler(true)
			stage.redraw_marks()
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
	if o.is_empty() and _dm():
		o = _hidden_at(cell)
	var c = eng.C(control_cid)
	if not o.is_empty():
		if ctrl and _dm():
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
		sel_obj = Vector2i(-1, -1)
		# An enemy: a small card with the odds and an Attack button (polish chat 6).
		var card: bool = _card_wanted(c, o)
		if _can_control(o) and not _is_hidden(o.id) and (not Session.vstate.in_combat or eng.is_turn_of(o)):
			control_cid = o.id
		_refresh_ui()
		if card:
			_open_enemy_card(o)
		return
	# An NPC (Quests): click to talk with them (one of your characters has to be near enough; the DM listens in).
	var npc := Quests.npc_at(Session.vstate, cell)
	if not npc.is_empty() and (_dm() or not Quests.secret_npc(npc)) and not (_dm() and _is_hidden(selected_cid)):
		var talker: Dictionary = c if not c.is_empty() and _can_control(c) else {}
		if talker.is_empty() and not _dm():
			_flash("Select one of your characters, walk up to %s and click again to talk." % Quests.npc_name(npc))
			return
		_open_talk(str(talker.get("id", "")), str(npc.get("nid", "")))
		return
	# The DM moves a hidden monster by selecting it and clicking an empty cell.
	if _dm() and _is_hidden(selected_cid) and eng.in_bounds(cell):
		Session.request({"type": "dm_move_hidden", "cid": selected_cid, "to": cell})
		return
	# A chest, door, body or weapon on the ground: the click does its main verb (polish chat 1).
	if not shift and not ctrl and not c.is_empty() and _can_control(c) and _use_thing_at(c, cell):
		return
	if c.is_empty() or not _can_control(c) or not eng.in_bounds(cell):
		return
	if Session.vstate.in_combat and not eng.is_turn_of(c) and not (_dm() and (free_move or shift)):
		Sfx.play("error", 0.0)
		_flash("It's not %s's turn." % c.name)
		return
	Session.request({"type": "move", "cid": c.id, "to": cell, "free": free_move or shift})

# ================================================================ using things on the map (polish chat 1)
# One verb per object: a click on a chest, door, body or weapon does its main verb; right-click (a long press on a
# phone) lists every verb that applies now. A locked chest or door asks: disarm first, pick, force or smash.

func _classic_bar() -> bool:
	if _classic < 0:
		_classic = 1 if bool(_ui_get("classic_bar", false)) else 0
	return _classic == 1

## In the fight's turn order (a party member outside an Adventure fight moves and acts freely).
func _in_fight(c: Dictionary) -> bool:
	var st: Dictionary = Session.vstate
	if not st.get("in_combat", false):
		return false
	return not (st.get("fight_only", false) and Adventure.on(st) and str(c.get("team", "")) == "party" and not Adventure.in_fight(st, c))

## Things the creature I play can use from where it stands (a chest, door, body or weapon within 10 ft, in sight):
## the map frames them softly in gold, so the eye finds them (polish chat 5).
func _refresh_usable() -> void:
	var eng: CombatEngine = Session.vengine
	var c: Dictionary = eng.C(control_cid)
	var cells: Array = []
	if not c.is_empty() and c.has("pos") and _can_control(c) and not (_in_fight(c) and not eng.is_turn_of(c)):
		var near: Array = []
		for o in Session.vstate.get("objects", []):
			if o is Dictionary and o.get("pos", null) is Vector2i and _cheb(o.pos, c.pos) <= 2:
				near.append(o.pos)
		for b in MapObjects.corpses(eng):
			var m: Dictionary = eng.C(str(b.cid))
			if not m.is_empty() and m.get("pos", null) is Vector2i and _cheb(m.pos, c.pos) <= 2:
				near.append(m.pos)
		if not near.is_empty():
			var acts: Array = eng.get_actions(c)
			for p in near:
				if cells.has(p) or not Fog.cell_visible(fog_view, eng, p):
					continue
				var r: Dictionary = MapObjects.verbs_at(eng, c, p, acts)
				if not r.is_empty() and not r.main.is_empty() and r.main.get("reach", false):
					cells.append(p)
	if cells != stage.marks.usable_cells:
		stage.marks.usable_cells = cells
		stage.redraw_marks()

static func _cheb(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))

## The pointer over something it can use: a brighter frame and the hand cursor.
func _hover_usable(c: Dictionary, cell: Vector2i) -> void:
	var on := false
	if mode == "" and not c.is_empty() and _can_control(c) and _creature_at_pointer(cell).is_empty():
		var eng: CombatEngine = Session.vengine
		if eng.in_bounds(cell) and Fog.cell_visible(fog_view, eng, cell):
			var r: Dictionary = MapObjects.verbs_at(eng, c, cell)
			on = not r.is_empty() and not r.main.is_empty()
	stage.marks.use_hover = cell if on else Vector2i(-1, -1)
	Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if on else Input.CURSOR_ARROW)

## A click on a thing: its main verb. False when the click should walk instead (nothing to use there, or in a
## fight it's out of reach or not this creature's turn: the click moves, as before).
func _use_thing_at(c: Dictionary, cell: Vector2i) -> bool:
	var eng: CombatEngine = Session.vengine
	if not eng.in_bounds(cell) or not Fog.cell_visible(fog_view, eng, cell):
		return false
	var r: Dictionary = MapObjects.verbs_at(eng, c, cell)
	if r.is_empty() or r.main.is_empty():
		return false
	if _in_fight(c) and (not r.main.reach or not eng.is_turn_of(c)):
		return false
	_do_verb(c, r, r.main)
	return true

## Right-click or long press on a thing: the list of everything it can do now. False when there's nothing there.
func _thing_menu(cell: Vector2i, at := Vector2(-1, -1)) -> bool:
	var eng: CombatEngine = Session.vengine
	var c: Dictionary = eng.C(control_cid)
	if c.is_empty() or not _can_control(c) or not eng.in_bounds(cell) or not Fog.cell_visible(fog_view, eng, cell):
		return false
	if not _creature_at_pointer(cell).is_empty():
		return false
	var r: Dictionary = MapObjects.verbs_at(eng, c, cell)
	if r.is_empty():
		return false
	_verb_menu(c, r, r.verbs, _thing_name(r), "menu", at)
	return true

func _thing_name(r: Dictionary) -> String:
	var o: Dictionary = r.get("obj", {})
	return str(o.get("name", "Body")) if str(o.get("k", "")) == "corpse" else MapObjects.name_of(o)

## Do verb `v` on the thing in `r` (MapObjects.verbs_at): a prompt for a locked lid or a choice, else the request.
func _do_verb(c: Dictionary, r: Dictionary, v: Dictionary) -> void:
	var nm := _thing_name(r)
	if v.get("locked", false):
		Sfx.play("click", 0.0)
		_flash("The %s is locked." % nm.to_lower())
		_verb_menu(c, r, v.get("choices", []), "Locked: %s" % nm, "lock")
		return
	if v.has("choices"):
		_verb_menu(c, r, v.choices, nm, "choice")
		return
	if not v.get("enabled", true):
		Sfx.play("error", 0.0)
		_flash(str(v.reason) if str(v.get("reason", "")) != "" else "%s can't do that now." % c.name)
		return
	if not v.get("reach", true) and _in_fight(c):
		Sfx.play("error", 0.0)
		_flash("The %s is out of reach." % nm.to_lower())
		return
	Sfx.play("click", 0.0)
	if v.id == "stash":
		if v.reach:
			_open_stash(str(c.id), str(r.obj.id))
		else:
			_await_loot = {"obj": str(r.obj.id), "cid": str(c.id), "ms": Time.get_ticks_msec()}
			Session.request({"type": "move", "cid": c.id, "to": r.cell})
		return
	Session.request({"type": "use_object", "cid": c.id, "aid": v.id, "at": v.get("cell", r.cell), "walk": true, "window": true})
	if v.base in ["obj_open", "obj_picklock", "obj_force"] and str(r.obj.get("k", "")) != "corpse":
		_await_loot = {"obj": str(r.obj.get("id", "")), "cid": str(c.id), "ms": Time.get_ticks_msec()}
	elif v.base == "obj_search":
		_await_loot = {"body": str(r.obj.get("cid", "")), "cid": str(c.id), "ms": Time.get_ticks_msec()}

## The small list by the pointer. kind: "menu" (everything, plus Inspect), "lock" (a locked lid's choices),
## "choice" (Wield or Pack), "attack" (the ways to break it).
func _verb_menu(c: Dictionary, r: Dictionary, verbs: Array, title: String, kind := "menu", at := Vector2(-1, -1)) -> PopupMenu:
	var pm := PopupMenu.new()
	pm.name = "VerbMenu"
	pm.add_theme_font_size_override("font_size", 18 if OS.has_feature("mobile") else 15)
	pm.add_separator(title)
	var picks: Array = []
	var fighting := _in_fight(c)
	var attack: Array = []
	for v in verbs:
		if kind == "menu" and v.get("group", "") == "attack":
			attack.append(v)
			continue
		picks.append({"v": v})
		var txt := "%s  %s" % [str(v.get("icon", "•")), str(v.label)]
		if kind == "lock" and v.get("small", false):
			txt = "      %s" % str(v.label)
		pm.add_item(txt, picks.size() - 1)
		var why := ""
		if not v.get("enabled", true):
			why = str(v.get("reason", ""))
			if why == "":
				why = "not now"
		elif not v.get("reach", true) and fighting:
			why = "out of reach"
		if why != "" and not v.has("choices"):
			var idx := pm.get_item_index(picks.size() - 1)
			pm.set_item_disabled(idx, true)
			pm.set_item_text(idx, "%s  (%s)" % [txt, why])
	if attack.size() == 1:
		picks.append({"v": attack[0]})
		pm.add_item("%s  %s" % [str(attack[0].icon), str(attack[0].label)], picks.size() - 1)
	elif attack.size() > 1:
		picks.append({"sub": attack})
		pm.add_item("⚔  Attack it…", picks.size() - 1)
	if kind == "menu":
		picks.append({"inspect": true})
		pm.add_item("🔍  Inspect", picks.size() - 1)
	elif kind == "lock":
		if verbs.is_empty():
			pm.add_item("Nothing %s can do about the lock" % str(c.get("name", "")), -1)
		picks.append({"cancel": true})
		pm.add_item("Leave it shut", picks.size() - 1)
	pm.id_pressed.connect(func(i: int):
		if i < 0 or i >= picks.size():
			return
		var p: Dictionary = picks[i]
		if p.has("sub"):
			_verb_menu.call_deferred(c, r, p.sub, "Attack the %s" % title.to_lower(), "attack", at)
		elif p.has("inspect"):
			_inspect_thing(r)
		elif p.has("v"):
			_do_verb(c, r, p.v))
	pm.popup_hide.connect(pm.queue_free)
	ui.add_child(pm)
	# Beside the thing itself (just right of its square), so a prompt never opens far from what it's about.
	var sq := stage.square_rect(r.get("cell", Vector2i.ZERO), "", true)
	var pos: Vector2 = at if at.x >= 0 else sq.position + Vector2(sq.size.x * 1.05, 0.0)
	pm.popup(Rect2i(Vector2i(pos), Vector2i(260, 0)))
	return pm

## What the thing is, in the log and as a tip (Inspect).
func _inspect_thing(r: Dictionary) -> void:
	var o: Dictionary = r.get("obj", {})
	var txt := ""
	if str(o.get("k", "")) == "corpse":
		var m: Dictionary = Session.vengine.C(str(o.get("cid", "")))
		txt = "[b]%s[/b]" % _bb(str(o.get("name", "Body"))) + ("\n" + _creature_tip(m) if not m.is_empty() else "")
	else:
		txt = MapObjects.tip(o, _dm())
	_show_tip(txt)
	log_rt.append_text("\n" + txt)

## The loot window for a chest just opened or a body just searched from the map, once the server's answer shows it.
func _check_await_loot() -> void:
	if _await_loot.is_empty():
		return
	if Time.get_ticks_msec() - int(_await_loot.get("ms", 0)) > 8000:
		_await_loot = {}
		return
	var eng: CombatEngine = Session.vengine
	var c: Dictionary = eng.C(str(_await_loot.cid))
	if c.is_empty():
		_await_loot = {}
		return
	var found: Dictionary = {}
	if _await_loot.has("obj"):
		var o := MapObjects.by_id(Session.vstate, str(_await_loot.obj))
		if not o.is_empty() and MapObjects.is_storage(o) and (str(o.get("k", "")) == "stash" or not MapObjects.store_empty(o)) and MapObjects._in_reach(eng, c, o, 5):
			found = o
	elif _await_loot.has("body"):
		var m: Dictionary = eng.C(str(_await_loot.body))
		if not m.is_empty():
			for q in MapObjects.list(Session.vstate):
				if str(q.get("k", "")) == "pile" and MapObjects.is_storage(q) and q.pos in eng.occupied_cells(m):
					found = q
	if not found.is_empty():
		_await_loot = {}
		_open_stash(str(c.id), str(found.id))

func _target_click(cell: Vector2i) -> void:
	var eng: CombatEngine = Session.vengine
	var c = eng.C(control_cid)
	var a: Dictionary = pending.action
	if a.target in ["point", "self_area", "self"]:
		_send_action(a, {"cell": _aim_point(a, cell), "slot": pending.slot, "opts": pending.opts, "targets": []})
		return
	if a.target == "object":
		if not stage.marks.object_cells.has(cell):
			Sfx.play("error", 0.0)
			_flash("Pick a highlighted object." if not stage.marks.object_cells.is_empty() else "Nothing within reach to %s." % str(a.name).to_lower())
			return
		Sfx.play("click", 0.0)
		_send_action(a, {"cell": cell, "targets": []})
		return
	var o = _target_at(cell, a)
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
		stage.glide_to(Vector2(c.pos) + Vector2(0.5, 0.5), Vector2(180, 60))

func _show_banner(text: String) -> void:
	banner.text = text
	var tw = create_tween()
	tw.tween_property(banner, "modulate:a", 1.0, 0.25)
	tw.tween_interval(1.3)
	tw.tween_property(banner, "modulate:a", 0.0, 0.6)

func _flash(text: String) -> void:
	log_rt.append_text("\n[color=#a59cb5][i]%s[/i][/color]" % text)
	_phone_flash(text)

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
	return hash([c.get("inventory", []), c.get("coins", {}), c.get("scores", {}), Session.state.get("encumbrance", ""), Session.shop(cid), _give_targets(cid), _stash_targets(cid)])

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
	var note := "Drawing or putting away a weapon is an object interaction (one free a turn, each more an action); a shield on or off takes an action; dropping is free. Armor and attunement wait until after the fight." if Session.vstate.in_combat else ""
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
	var o := MapObjects.holder(Session.vstate, stash_obj)
	return hash([_gear_key(stash_cid), o.get("store", {}), Session.vstate.in_combat])

## A storage chest beside one of your characters: store things in it and take them back.
func _open_stash(cid: String, oid: String) -> DialogPanel:
	var c: Dictionary = Session.vengine.C(cid)
	if not _can_control(c) or MapObjects.holder(Session.vstate, oid).is_empty():
		return null
	if is_instance_valid(stash_win):
		stash_win.close()
	stash_cid = cid
	stash_obj = oid
	stash_win = DialogPanel.new("📦 %s — %s" % [MapObjects.name_of(MapObjects.holder(Session.vstate, oid)), c.name], Vector2(900, 660))
	stash_panel = StoragePanel.new(func(): return Session.vengine.C(stash_cid), func(): return MapObjects.holder(Session.vstate, stash_obj))
	stash_panel.request_made.connect(func(r: Dictionary):
		var q: Dictionary = r.duplicate()
		q.type = "stash"
		q.cid = stash_cid
		q.obj = stash_obj
		Session.request(q)
		# Took the lot: nothing more to choose, so the loot window gets out of the way.
		if str(q.get("op", "")) == "take_all" and is_instance_valid(stash_win):
			stash_win.close())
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
	if not _can_control(c) or Session.shop(cid).is_empty():
		return null
	if is_instance_valid(shop_win):
		shop_win.close()
	shop_cid = cid
	shop_win = DialogPanel.new("🛒 %s — %s" % [str(Session.shop(cid).get("name", "Shop")), c.name], Vector2(720, 660))
	shop_panel = ShopPanel.new(func(): return Session.vengine.C(shop_cid), func(): return Session.shop(shop_cid))
	# In an Adventure town, the shopkeeper knows which nearby town sells a scroll.
	if Adventure.on(Session.state) and Session.shop(cid).has("tc"):
		shop_panel.rumour_fn = func(sid: String) -> String: return Session.scroll_rumour(shop_cid, sid)
		shop_panel.refresh()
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

# ================================================================ Adventure mode

## The top bar on an Adventure map: the danger level where your character stands, and whether it is outside
## the fight under way.
func _adventure_status(st: Dictionary) -> String:
	var c: Dictionary = Session.vengine.C(control_cid)
	if c.is_empty() or not c.get("pos", null) is Vector2i:
		for o in Session.vengine.all_combatants():
			if o.kind == "pc" and o.team == "party":
				c = o
				break
	if c.is_empty():
		return ""
	var out := "  •  ⚠ Danger %d (%d ft out)" % [Adventure.danger_at(st, c.pos), Adventure.feet_from_home(st, c.pos)]
	var site: Dictionary = Adventure.site_at(st, c.pos)
	if not site.is_empty():
		out += "  •  %s" % str(site.name)
	if st.in_combat and st.get("fight_only", false) and c.team == "party" and not Adventure.in_fight(st, c):
		out += "  •  %s is outside the fight" % str(c.name)
	return out

# ================================================================ marching order (Follow)

## Creatures `c` could follow: others of its side on the map that this player can see.
func _follow_leaders(c: Dictionary) -> Array:
	var eng: CombatEngine = Session.vengine
	return eng.all_combatants().filter(func(o): return o.id != c.id and o.has("pos") and eng.alive(o) and not o.get("dead", false) \
		and str(o.get("team", "")) == str(c.get("team", "")) and not _is_hidden(o.id) \
		and not (o.has("rider") and not eng.rider_of(o).is_empty()))

func _follow_button(c: Dictionary) -> Button:
	var eng: CombatEngine = Session.vengine
	var lead: Dictionary = Follow.leader_of(eng, c)
	var behind: Array = Follow.followers_of(eng, c).map(func(o): return str(o.name))
	var txt := "👣 Follow…"
	if not lead.is_empty():
		txt = "👣 After %s, %d ft" % [str(lead.name).split(" ")[0], Follow.gap_of(c)]
	elif not behind.is_empty():
		txt = "👣 Leading %d" % behind.size()
	elif c.get("stay", false):
		txt = "👣 Waiting here" if str(c.get("kind", "")) != "pc" else "👣 Staying put"
	elif Follow.party_on(Session.state) and str(c.get("team", "")) == "party":
		txt = "👣 With the party"
	var tip := "Marching order: follow another party member. When it walks outside combat, %s walks after it along its trail and stops that far behind; whoever follows %s comes next. Set up a column (front, middle, rear) and walk only the leader." % [c.name, c.name]
	if Follow.party_on(Session.state):
		tip = "The party keeps together: whoever you walk outside a fight leads, and the rest of your party comes along behind. Pick Stay put to leave %s where it is, or set up a column by hand.\n" % c.name + tip
	if not behind.is_empty():
		tip += "\nFollowing %s: %s." % [c.name, ", ".join(behind)]
	if Session.state.in_combat:
		tip += "\nNobody follows during a fight (except party members still outside an Adventure fight)."
	var cid := str(c.id)
	var b := UIKit.btn(txt, func(): _follow_menu(cid), tip)
	if not lead.is_empty() or not behind.is_empty():
		b.add_theme_color_override("font_color", Color("#9be7a0"))
	return b

func _follow_menu(cid: String) -> void:
	var eng: CombatEngine = Session.vengine
	var c: Dictionary = eng.C(cid)
	if c.is_empty():
		return
	var lead: Dictionary = Follow.leader_of(eng, c)
	if not lead.is_empty():
		follow_gap = Follow.gap_of(c)
	var leaders: Array = _follow_leaders(c)
	var pm := PopupMenu.new()
	pm.add_theme_font_size_override("font_size", 15)
	pm.hide_on_checkable_item_selection = false
	pm.add_separator("%s follows…" % c.name)
	for i in leaders.size():
		var o: Dictionary = leaders[i]
		pm.add_radio_check_item(str(o.name), 100 + i)
		var idx := pm.get_item_index(100 + i)
		pm.set_item_checked(idx, not lead.is_empty() and str(lead.id) == str(o.id))
		var why: String = Follow.problem(eng, c, o)
		if why != "":
			pm.set_item_disabled(idx, true)
			pm.set_item_tooltip(idx, why)
	if not lead.is_empty():
		pm.add_item("Stop following", 1)
	var beast: bool = str(c.get("kind", "")) != "pc"
	pm.add_check_item("Wait here (leave behind)" if beast else "Stay put while the others walk", 3)
	pm.set_item_checked(pm.get_item_index(3), c.get("stay", false))
	pm.set_item_tooltip(pm.get_item_index(3), ("%s waits here while the party goes on, however far: it keeps its packs and will be standing here when you come back (the 🌍 Map shows where). Untick to have it come along again." if beast \
		else "%s stays where it is when you walk someone else; walk it yourself whenever you like.") % c.name)
	if Session.is_dm():
		pm.add_check_item("Whole party keeps together", 4)
		pm.set_item_checked(pm.get_item_index(4), Follow.party_on(Session.state))
		pm.set_item_tooltip(pm.get_item_index(4), "On: whoever you walk outside a fight leads, and the rest of the party you control comes along behind, nearest first. Off: each hero walks alone unless it follows someone.")
	pm.add_separator("Distance behind")
	for i in Follow.GAPS.size():
		var g: int = Follow.GAPS[i]
		pm.add_radio_check_item("%d ft%s" % [g, "  (right behind)" if g == 5 else ""], 200 + i)
		pm.set_item_checked(pm.get_item_index(200 + i), g == follow_gap)
	pm.add_separator("Marching order")
	pm.add_item("Line everyone up behind %s" % c.name, 2)
	pm.set_item_tooltip(pm.get_item_index(2), "%s leads; the others you control follow in a column, nearest first, %d ft apart. Change any link afterwards to reorder (front, middle, rear)." % [c.name, follow_gap])
	pm.id_pressed.connect(func(id: int):
		if id >= 200:
			follow_gap = int(Follow.GAPS[id - 200])
			for k in Follow.GAPS.size():
				pm.set_item_checked(pm.get_item_index(200 + k), k == id - 200)
			var cur: Dictionary = Follow.leader_of(Session.vengine, Session.vengine.C(cid))
			if not cur.is_empty():
				Session.request({"type": "follow", "cid": cid, "leader": str(cur.id), "gap": follow_gap})
			return
		if id >= 100:
			Session.request({"type": "follow", "cid": cid, "leader": str(leaders[id - 100].id), "gap": follow_gap})
		elif id == 1:
			Session.request({"type": "follow", "cid": cid, "leader": ""})
		elif id == 2:
			Session.request({"type": "form_column", "cid": cid, "gap": follow_gap})
		elif id == 3:
			Session.request({"type": "stay", "cid": cid, "on": not Session.vengine.C(cid).get("stay", false)})
		elif id == 4:
			Session.request({"type": "party_follow", "on": not Follow.party_on(Session.state)})
		pm.hide())
	pm.popup_hide.connect(pm.queue_free)
	ui.add_child(pm)
	pm.popup(Rect2i(Vector2i(get_viewport().get_mouse_position()), Vector2i.ZERO))

## Road travel (Adventure "travelling by road"): the towns the party has been to that a road reaches from here.
func _travel_menu(cid: String) -> void:
	var c: Dictionary = Session.vengine.C(cid)
	var origin: Dictionary = Adventure.travel_origin(Session.state, c)
	var opts: Array = Adventure.travel_options(Session.state.stream, origin)
	var pm := PopupMenu.new()
	pm.add_theme_font_size_override("font_size", 15)
	pm.add_separator("Take the road to…")
	if opts.is_empty():
		pm.add_item("No town you've been to is on a road from here yet", 0)
		pm.set_item_disabled(0, true)
	for i in mini(opts.size(), 30):
		var r: Dictionary = opts[i]
		pm.add_item("%s  —  %s" % [str(r.name), Adventure.travel_text(r)], 100 + i)
	# Armory chat 28: home to a stronghold of the party's.
	var homes: Array = MapObjects.HOLD.travel_options(Session.vengine)
	if not homes.is_empty():
		pm.add_separator("Go home to…")
		for i in mini(homes.size(), 12):
			pm.add_item("🏰 %s  —  %s" % [str(homes[i].name), Adventure.travel_text(homes[i])], 200 + i)
	pm.id_pressed.connect(func(id: int):
		if id >= 200:
			Session.request({"type": "road_travel", "cid": cid, "to": str(homes[id - 200].key)})
		elif id >= 100:
			Session.request({"type": "road_travel", "cid": cid, "to": str(opts[id - 100].key)}))
	pm.popup_hide.connect(pm.queue_free)
	ui.add_child(pm)
	pm.popup(Rect2i(Vector2i(get_viewport().get_mouse_position()), Vector2i.ZERO))

func _adventure_rest_menu(cid: String) -> void:
	var pm := PopupMenu.new()
	pm.add_item("🏕 Short rest (1 hour)", 0)
	pm.add_item("🌙 Long rest (8 hours)", 1)
	pm.add_check_item("Pause before the rest ends (restcasting)", 5)
	pm.set_item_checked(pm.get_item_index(5), adv_restcast)
	pm.set_item_tooltip(pm.get_item_index(5), "The hours pass, then the rest waits: cast spells (Goodberry, Mage Armor...) and spend downtime in the 🌙 Restcasting window, less than an hour each. The slots come back and the spells last from then on. Press ✔ Finish the rest there when done.")
	pm.add_separator()
	pm.add_item("⏳ Wait an hour", 10)
	pm.add_item("⏳ Wait until dawn", 11)
	pm.add_item("⏳ Wait until dusk", 12)
	pm.add_item("📅 Calendar…", 20)
	pm.id_pressed.connect(_on_rest_menu.bind(cid))
	pm.popup_hide.connect(pm.queue_free)
	ui.add_child(pm)
	pm.popup(Rect2i(Vector2i(get_viewport().get_mouse_position()), Vector2i.ZERO))

func _on_rest_menu(id: int, cid: String) -> void:
	if id <= 1:
		Session.request({"type": "adv_rest", "cid": cid, "long": id == 1, "window": adv_restcast})
	elif id == 5:
		adv_restcast = not adv_restcast
	elif id >= 10 and id <= 12:
		Session.request({"type": "adv_wait", "cid": cid, "what": ["hour", "dawn", "dusk"][id - 10]})
	elif id == 20:
		_open_calendar()

# ================================================================ the calendar (GameCalendar)

## The clock in the top bar: day, time, season; a ⚠ while a raid or boss has been announced.
func _refresh_clock(st: Dictionary) -> void:
	if clock_btn == null:
		return
	var warned: Array = GameCalendar.warnings(st)
	clock_btn.text = GameCalendar.short_label(st) + ("  ⚠" if not warned.is_empty() else "")
	clock_btn.tooltip_text = GameCalendar.long_label(st) + "\n" + ("\n".join(warned.map(func(w): return "⚠ " + str(w[2]))) + "\n" if not warned.is_empty() else "") \
		+ "Click for the calendar."
	if not warned.is_empty():
		clock_btn.add_theme_color_override("font_color", Color("#ff9c8f"))
	else:
		clock_btn.add_theme_color_override("font_color", UIKit.INK)
	if is_instance_valid(cal_win) and cal_panel != null:
		cal_panel.refresh()

func _open_calendar() -> void:
	if is_instance_valid(cal_win):
		if cal_win.minimized:
			cal_win.set_minimized(false)
		else:
			cal_win.close()
		return
	cal_win = DialogPanel.new("📅 Calendar", Vector2(720, 600))
	cal_panel = CalendarPanel.new(_dm(), func(): return control_cid if control_cid != "" else selected_cid)
	cal_panel.request_made.connect(func(r: Dictionary): Session.request(r))
	cal_win.body.add_child(cal_panel)
	ui.add_child(cal_win)

# ================================================================ the world map (WorldMapPanel)

func _open_world_map() -> void:
	if is_instance_valid(world_win):
		if world_win.minimized:
			world_win.set_minimized(false)
		else:
			world_win.close()
		return
	world_win = DialogPanel.new("🌍 World map", Vector2(900, 700))
	world_panel = WorldMapPanel.new(func(): return fog_view, func(): return control_cid if control_cid != "" else selected_cid,
		func(): return Session.is_dm() and (not _solo_adventure() or admin_on))
	world_win.body.add_child(world_panel)
	ui.add_child(world_win)

## Armory chat 24: the World Painter on the running world. Opens on the world as the game holds it (a player's copy has
## no square edits); ✓ Apply sends it back as a world_edit request, and the host keeps the shape, seed and start.
func _open_painter() -> void:
	if is_instance_valid(paint_win):
		paint_win.close()
		return
	var strm: Dictionary = Session.vstate.get("stream", {})
	if not strm.get("spec", null) is Dictionary:
		return
	paint_win = DialogPanel.new("🌍 World Painter: the land ahead", Vector2(4000, 3000))   # (as big as the screen allows: more map)
	ui.add_child(paint_win)
	var wp := WorldPainter.new()
	wp.pick_mode = true
	wp.live = true
	wp.live_host = Session.is_server()
	wp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	wp.custom_minimum_size = Vector2(600, 420)
	wp.pending_world = {"name": str(Session.vstate.get("name", "")), "seed": int(strm.get("set", {}).get("seed", 0)), "spec": strm.spec.duplicate(true)}
	paint_win.body.add_child(wp)
	wp.use_world.connect(func(w):
		Session.request({"type": "world_edit", "spec": w.spec, "detail": Session.is_server()})
		paint_win.close())
	wp.closed.connect(func(): paint_win.close())

## Game over (the whole party fell on an Adventure map): a window for everyone; the host can load the last save
## or carry on as DM.
func _refresh_game_over(st: Dictionary) -> void:
	var over: bool = Adventure.on(st) and st.get("adv_over", false)
	if not over:
		if is_instance_valid(over_win):
			over_win.close()
		return
	if is_instance_valid(over_win):
		return
	over_win = DialogPanel.new("☠ Game over", Vector2(520, 260))
	var msg := "The whole party has fallen."
	if Session.is_dm():
		msg += " Load the last save to try again from before the fight." if Session.campaign_name != "" else " This game isn't saved: host a game under a name to have it saved, so a party wipe can be tried again."
	else:
		msg += " Waiting for the host to load the last save."
	var l := UIKit.lbl(msg, 15)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	over_win.body.add_child(l)
	if Session.is_dm():
		var row := UIKit.hbox(8)
		if Session.campaign_name != "":
			var lb := UIKit.btn("⟲ Load last save", func():
				if Session.adventure_reload():
					get_tree().reload_current_scene(), "Load the game as it was last saved (before this fight)")
			lb.add_theme_color_override("font_color", UIKit.GOLD)
			UIKit.expand(lb)
			row.add_child(lb)
		if _can_use_slots() and CharacterStore.used_slots(Session.campaign_name) > 0:
			var sb := UIKit.btn("💾 Load a save…", _open_saves, "Load one of your save slots instead")
			UIKit.expand(sb)
			row.add_child(sb)
		var cb := UIKit.btn("Carry on as DM", func():
			if _player_view():
				_set_admin(true)
			Session.request({"type": "adv_continue"}), "Keep playing from here, as the DM (raise the fallen, say)" + (". This turns on Admin mode." if _player_view() else ""))
		UIKit.expand(cb)
		row.add_child(cb)
		over_win.body.add_child(row)
	ui.add_child(over_win)

## Save slots are for Adventure games this computer hosts under a name.
func _can_use_slots() -> bool:
	return Session.is_server() and Session.is_dm() and Session.campaign_name != "" and Adventure.on(Session.vstate)

## The 💾 Saves window (SaveSlotsPanel): the game's own save and its slots, to save into or load.
func _open_saves() -> DialogPanel:
	if not _can_use_slots():
		return null
	if is_instance_valid(saves_win):
		saves_win.close()
	saves_win = DialogPanel.new("💾 Saves — %s" % Session.campaign_name, Vector2(660, 600))
	saves_panel = SaveSlotsPanel.new(Session.campaign_name, true, Session.slot_save_blocked())
	saves_panel.save_pressed.connect(func(n: int, label: String):
		Session.save_slot(n, label)
		saves_panel.save_blocked = Session.slot_save_blocked())
	saves_panel.load_pressed.connect(func(n: int):
		var ok := Session.adventure_reload() if n == 0 else Session.load_slot(n)
		if ok:
			get_tree().reload_current_scene())
	var sc := UIKit.scroll(saves_panel)
	UIKit.expand(sc, true, true)
	saves_win.body.add_child(sc)
	ui.add_child(saves_win)
	return saves_win

# ================================================================ NPCs and quests (Quests)

## Talk with NPC `nid` as character `cid` (the DM may listen in with no character). Tells the host, so an
## Adventure NPC makes up the work it has.
func _open_talk(cid: String, nid: String) -> DialogPanel:
	var o := Quests.npc_by_nid(Session.vstate, nid)
	if o.is_empty():
		return null
	var c: Dictionary = Session.vengine.C(cid)
	if not _dm() and (not _can_control(c) or not Quests.in_reach(Session.vengine, c, o)):
		_flash("Walk up to %s to talk." % Quests.npc_name(o))
		return null
	if is_instance_valid(talk_win):
		talk_win.close()
	talk_cid = cid if _can_control(c) else ""
	talk_nid = nid
	Session.request({"type": "npc_talk", "cid": talk_cid, "npc": nid})
	talk_win = DialogPanel.new("💬 %s" % Quests.npc_heading(o), Vector2(640, 640))
	talk_panel = TalkPanel.new(func(): return Session.vengine.C(talk_cid), func(): return Quests.npc_by_nid(Session.vstate, talk_nid))
	talk_panel.request_made.connect(func(r: Dictionary):
		var q: Dictionary = r.duplicate()
		q.cid = talk_cid
		Session.request(q))
	var sc = UIKit.scroll(talk_panel)
	UIKit.expand(sc, true, true)
	talk_win.body.add_child(sc)
	ui.add_child(talk_win)
	Sfx.play("click", 0.0)
	return talk_win

## The quest log (players: the party's quests; the DM: every quest, and the quest editor). Toggles.
func _open_quests(show_id := "") -> void:
	if is_instance_valid(quest_win) and show_id == "":
		quest_win.close()
		return
	if not is_instance_valid(quest_win):
		quest_win = DialogPanel.new("🧭 Quests", Vector2(980, 680))
		quest_panel = QuestPanel.new(_dm(), func(): return Session.vengine.C(control_cid if control_cid != "" else selected_cid))
		quest_panel.request_made.connect(func(r: Dictionary):
			var q: Dictionary = r.duplicate()
			if not q.has("cid"):
				q.cid = control_cid if control_cid != "" else selected_cid
			Session.request(q))
		quest_win.body.add_child(quest_panel)
		ui.add_child(quest_win)
	if quest_win.minimized:
		quest_win.set_minimized(false)
	if show_id != "":
		quest_panel._sel = show_id
		quest_panel._key = 0
		quest_panel.refresh()

## The Quests button glows while a quest is ready to hand in.
func _mark_quests_btn() -> void:
	if quests_btn == null or not is_instance_valid(quests_btn):
		return
	var ready := Quests.list(Session.vstate).filter(func(q): return Quests.status_of(q) == "ready").size()
	var going := Quests.list(Session.vstate).filter(func(q): return Quests.status_of(q) in ["active", "ready"]).size()
	quests_btn.text = "🧭 Quests" + (" (%d)" % going if going > 0 else "")
	if ready > 0:
		quests_btn.add_theme_color_override("font_color", UIKit.GOLD)
	else:
		quests_btn.remove_theme_color_override("font_color")

## Keep open inventory and shop windows in step with the game (only rebuilt when something changed).
func _refresh_gear_windows() -> void:
	_check_await_loot()
	if is_instance_valid(inv_win):
		if Session.vengine.C(inv_cid).is_empty():
			inv_win.close()
		elif _gear_key(inv_cid) != _inv_key:
			_inv_key = _gear_key(inv_cid)
			inv_panel.opts.variant = str(Session.state.get("encumbrance", "")) == "variant"
			inv_panel.refresh()
	if is_instance_valid(shop_win):
		if Session.vengine.C(shop_cid).is_empty() or Session.shop(shop_cid).is_empty():
			shop_win.close()
		elif _gear_key(shop_cid) != _shop_key:
			_shop_key = _gear_key(shop_cid)
			shop_panel.refresh()
	if is_instance_valid(stash_win):
		var sc: Dictionary = Session.vengine.C(stash_cid)
		var so := MapObjects.holder(Session.vstate, stash_obj)
		# Walked away (or the chest is gone): the window closes. The DM can reach any chest.
		if sc.is_empty() or so.is_empty() or not MapObjects.is_storage(so) or (not _dm() and not MapObjects._in_reach(Session.vengine, sc, so, 5)):
			stash_win.close()
		elif _stash_key_of() != _stash_key:
			_stash_key = _stash_key_of()
			stash_panel.refresh()
	if is_instance_valid(talk_win):
		var tn := Quests.npc_by_nid(Session.vstate, talk_nid)
		var tc: Dictionary = Session.vengine.C(talk_cid)
		# Walked away (or they're gone): the conversation ends. The DM can listen in from anywhere.
		if tn.is_empty() or (not _dm() and (tc.is_empty() or not Quests.in_reach(Session.vengine, tc, tn))):
			talk_win.close()
		else:
			talk_panel.refresh()
	if is_instance_valid(quest_win):
		quest_panel.refresh()
	_mark_quests_btn()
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
		var r: Dictionary = stock_picker.current()
		Session.request({"type": "dm_shop_stock", "op": "remove", "id": str(r.id), "spell": str(r.get("spell", ""))}), "Take the item off sale (a spell scroll: that spell, or with Random spell every scroll of its level).")))
	lv.add_child(skr)
	# Spell scrolls are sold by name: pick a Spell Scroll above with a spell (or Random spell) and Stock it,
	# or roll a fresh random list here.
	var scr = UIKit.hbox(4)
	var sn = UIKit.spin(1, 30, 8, func(v): stock_scrolls_n = int(v))
	sn.prefix = "Scrolls"
	sn.tooltip_text = "How many different scrolls a random list holds (one or two of each, up to the level the shop's magic rarity allows)."
	scr.add_child(sn)
	scr.add_child(UIKit.expand(UIKit.btn("Roll scrolls", func():
		Session.request({"type": "dm_shop_scrolls", "op": "roll", "n": stock_scrolls_n}), "Replace the open shop's scrolls with a new random list of named spells.")))
	lv.add_child(scr)
	lv.add_child(UIKit.btn("No scrolls", func(): Session.request({"type": "dm_shop_scrolls", "op": "clear"}), "Take every scroll off sale."))
	var sh_l := UIKit.lbl("Scrolls are sold by spell: pick a Spell Scroll above, choose its spell (or Random spell) and Stock it.", 12, UIKit.MUTED)
	sh_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lv.add_child(sh_l)
	# Give treasure first: it's what the DM reaches for mid-game; the house rules below rarely change.
	lv = UIKit.section(ltab, "Give treasure", "dm.loot.give", true)
	var sel_l := UIKit.lbl("To the selected characters (none selected: the whole party)", 12, UIKit.MUTED)
	sel_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lv.add_child(sel_l)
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
	var sbk := UIKit.check("Spellcasters carry spellbooks", bool(Session.state.get("loot_spellbooks", false)), func(on): Session.request({"type": "dm_loot_spellbooks", "on": on}))
	sbk.tooltip_text = "Not a 5e rule, so off by default: searching a slain mage, archmage or other caster with wizard spell slots finds a spellbook with its spells, which a wizard can copy. Otherwise spellbooks turn up only where you put them (Give treasure: Spellbook)."
	lv.add_child(sbk)
	var fbk := UIKit.check("Firearms and gunpowder", bool(Session.state.get("firearms", false)), func(on): Session.request({"type": "dm_firearms", "on": on}))
	fbk.tooltip_text = "DMG optional rule, off by default: pistols, muskets, bullets, bombs and gunpowder. When on, they turn up in chests and crates, and gunsmiths (some towns and cities) and gnome tinkers may sell them; no other shop does. Off, none are found, sold or crafted."
	lv.add_child(fbk)
	var smp := UIKit.check("Maps for sale", bool(Session.state.get("shop_maps", true)), func(on): Session.request({"type": "dm_shop_maps", "on": on}))
	smp.tooltip_text = "On by default: general stores in Adventure towns sell maps of the land round their town (a local map, a regional map in towns and cities, a map of the land in cities). Reading one marks that land and its towns on the players' 🌍 Map. You can also show players any part of the world, or all of it, from the 🌍 Map yourself."
	lv.add_child(smp)
	var pshare := UIKit.check("Players can use the World Painter", bool(Session.state.get("paint_share", false)), func(on): Session.request({"type": "dm_paint_share", "on": on}))
	pshare.name = "PaintShare"
	pshare.tooltip_text = "Off by default: the 🎨 Paint world button is yours alone. Tick this to share it: players can repaint the land the party has not reached yet (what is on the map stays as it is). They see the whole world while they do, which spoils what is ahead, but not your square edits (hidden objects, NPCs, monster groups). Only adventures in a painter world (or a paintable endless one) have it."
	lv.add_child(pshare)
	var rcu := UIKit.check("Random curses", bool(Session.state.get("random_curses", false)), func(on): Session.request({"type": "dm_random_curses", "on": on}))
	rcu.tooltip_text = "DMG optional rule, off by default: about 1 found magic item in 20 that needs attunement is secretly cursed (worse saves, checks, AC or hit points, or a vulnerability). Identify doesn't show it; the curse wakes when someone attunes, and the item won't be parted from them until Remove Curse. You can also curse any item by hand from its ⋯ menu."
	lv.add_child(rcu)
	var unk := UIKit.check("Found magic items are unknown", bool(Session.state.get("unknown_items", true)), func(on): Session.request({"type": "dm_unknown_items", "on": on}))
	unk.tooltip_text = "DMG p.136, on by default: a magic item found as treasure shows as \"Unknown ring\", \"Longsword (unknown magic)\" and the like until someone learns what it is. A taste names a potion or oil; a short rest spent handling an item (one per character, the same rest attunement takes) or the identify spell names anything. Bought, crafted and quest-reward items are always known. Untick to name everything at once."
	lv.add_child(unk)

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
		scene_save_note.text = ("Saved automatically with the game \"%s\" (every minute; see the Party tab): host it again under that name to carry on." % Session.campaign_name) if Session.campaign_name != "" \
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

# ---------------------------------------------------------------- preparing spells
# After a long rest (from the moment it begins, so during the restcasting pause too) a character that prepares
# spells may change its list once (combatant prep_open; Session request "prepare"). The DM can do it for
# anyone at any time.

## The characters this screen may prepare spells for right now.
func _prep_mine() -> Array:
	var out: Array = []
	for c in Session.vstate.combatants.values():
		if c.kind == "pc" and c.get("prep_open", false) and _can_control(c) and Session.sheets.has(c.id) \
				and (int(c.owner) == Session.my_peer() or not _dm()) and Session.vengine.prepares_spells(c):
			out.append(c)
	return out

## Open the Prepare spells window for `cid` (or, with "", for the first of your characters that may prepare).
func _open_prepare(cid: String) -> PreparePanel:
	if cid == "":
		var mine := _prep_mine()
		var pick: Array = mine.filter(func(o): return o.id == control_cid)
		cid = str((pick[0] if not pick.is_empty() else mine[0]).id) if not mine.is_empty() else ""
	var c: Dictionary = Session.vengine.C(cid)
	if c.is_empty() or not _can_control(c) or not Session.sheets.has(cid):
		return null
	if not Session.vengine.prepares_spells(c):
		_flash("%s doesn't prepare spells." % c.name)
		return null
	if Session.vstate.in_combat:
		_flash("Spells are prepared outside a fight.")
		return null
	if not c.get("prep_open", false) and not _dm():
		_flash("%s has already prepared spells since the last long rest." % c.name)
		return null
	if is_instance_valid(prep_win) and not prep_win.is_queued_for_deletion():
		prep_win.close()
	var note: String = "You can do this once after each long rest." if c.get("prep_open", false) else "As the DM you can change this list at any time."
	prep_win = PreparePanel.new(Session.sheets[cid].duplicate(true), str(c.name), note)
	prep_win.confirmed.connect(func(lists): Session.request({"type": "prepare", "cid": cid, "spells": lists}))
	ui.add_child(prep_win)
	return prep_win

func _refresh_prepare() -> void:
	if prep_btn != null:
		prep_btn.visible = not Session.vstate.in_combat and not _prep_mine().is_empty()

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
		if not c.is_empty() and _can_control(c) and (c.kind == "pc" or not _dm()):
			out.append(c)
	return out

func _open_restcast() -> void:
	if is_instance_valid(rest_win) and not rest_win.is_queued_for_deletion():
		if rest_win.minimized:
			rest_win.set_minimized(false)
		_fill_restcast()
		return
	rest_win = DialogPanel.new("🌙 Restcasting", Vector2(720, 640))
	# Everything scrolls except the ✔ Finish / ✖ Interrupt row, pinned at the bottom so it's always on screen.
	var v = UIKit.vbox(8)
	var vsc = UIKit.scroll(v)
	vsc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rest_win.body.add_child(vsc)
	var intro = UIKit.lbl("The hours of the rest have passed. Before it ends, each resting character may spend up to 59:59 on strenuous activity: casting spells, downtime, fighting. A full hour interrupts the rest (PHB p.186). Slots spent now come back when the rest is finished, and spells cast now last from now (Goodberry's berries keep 24 hours, Mage Armor's 8 hours and Longstrider's hour start now, Aid...). Rituals need no slot but take 10 minutes longer.", 13, UIKit.MUTED)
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
	rest_prep_btn = UIKit.btn("📖 Prepare spells for the new day", func(): _open_prepare(_rest_sel()),
		"Change this character's prepared spells: once per long rest, now or after the rest ends.")
	rest_prep_btn.visible = false
	v.add_child(rest_prep_btn)
	v.add_child(UIKit.lbl("Spells you can cast now", 14))
	rest_spells = UIKit.vbox(3)
	var sc = UIKit.scroll(rest_spells)
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.custom_minimum_size = Vector2(0, 200)
	v.add_child(sc)
	v.add_child(UIKit.lbl("Downtime (less than an hour)", 14))
	var pr = UIKit.hbox(6)
	rest_task_pick = OptionButton.new()
	rest_task_pick.tooltip_text = "Work on a crafting project or scroll (8 hours make a day's work; no downtime days spent), or describe any other task"
	rest_task_pick.item_selected.connect(func(_i): rest_task_what.editable = str(rest_task_pick.get_item_metadata(rest_task_pick.selected)) == "")
	pr.add_child(UIKit.expand(rest_task_pick))
	pr.add_child(UIKit.btn("🔨 Crafting…", func():
		if _rest_sel() != "":
			_open_crafting(_rest_sel()), "Start a project or scroll, or cast Fabricate (its 10 minutes come out of the rest's time)"))
	pr.add_child(UIKit.btn("🎒 Inventory…", func():
		if _rest_sel() != "":
			_open_inventory(_rest_sel()), "Copy a spell into your spellbook (with the Wizardly Quill it fits in the rest), and the rest of your gear"))
	v.add_child(pr)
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
		var job = rest_task_pick.get_item_metadata(rest_task_pick.selected) if rest_task_pick.item_count > 0 and rest_task_pick.selected >= 0 else ""
		if job is Array:
			Session.request({"type": "craft", "op": "rest_work", "cid": cid, "owner": str(job[0]), "pid": str(job[1]),
				"minutes": int(rest_task_min.value), "seconds": int(rest_task_sec.value)})
		else:
			Session.request({"type": "rest_task", "cid": cid, "minutes": int(rest_task_min.value), "seconds": int(rest_task_sec.value), "what": rest_task_what.text})
		rest_task_what.text = "", "Book this much activity against the character's hour")))
	v.add_child(tb)
	rest_log = UIKit.lbl("", 12, UIKit.MUTED)
	rest_log.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(rest_log)
	var ol = UIKit.lbl("Order of the last hour (top first; the rest ends right after the bottom one)", 14)
	ol.tooltip_text = "Everything done in the pause happens in the rest's last hour. A spell has already run for the time of everything below it when the rest ends; the bottom one lasts its full duration from the end. Tasks go first and the shortest spells last unless you move them."
	ol.mouse_filter = Control.MOUSE_FILTER_PASS
	v.add_child(ol)
	rest_order_box = UIKit.vbox(2)
	var osc = UIKit.scroll(rest_order_box)
	osc.custom_minimum_size = Vector2(0, 110)
	v.add_child(osc)
	rest_end_row = UIKit.hbox(6)
	rest_end_row.add_child(UIKit.expand(UIKit.btn("✔ Finish the rest", func():
		Session.request({"type": "rest_end", "cid": _rest_end_cid()}), "End the rest now: everyone who rested gets its benefits (slots, hit points, features). Do this when every caster is done.")))
	rest_end_row.add_child(UIKit.expand(UIKit.btn("✖ Interrupt", func():
		Session.request({"type": "rest_end", "cid": _rest_end_cid(), "interrupt": true}), "Call the rest off: the hours are gone and nobody recovers anything.")))
	rest_win.body.add_child(rest_end_row)
	ui.add_child(rest_win)
	_fill_restcast()

## Who asks to end the rest: the picked character, else any resting one this player controls ("" for the DM).
func _rest_end_cid() -> String:
	if _rest_sel() != "":
		return _rest_sel()
	var mine := _rest_mine()
	return str(mine[0].id) if not mine.is_empty() else ""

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
	rest_end_row.visible = _dm() or (Adventure.on(Session.vstate) and not mine.is_empty())
	_fill_rest_jobs(want)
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
	rest_prep_btn.visible = bool(c.get("prep_open", false)) and Session.sheets.has(want) and eng.prepares_spells(c)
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
	_fill_rest_order(want)

## The order list: each task or casting with its time, what a spell will have run by the end, and ▲ ▼.
func _fill_rest_order(cid: String) -> void:
	for ch in rest_order_box.get_children():
		ch.queue_free()
	var eng: CombatEngine = Session.vengine
	var order: Array = eng.rest_order(cid)
	if order.is_empty():
		rest_order_box.add_child(UIKit.lbl("Nothing yet.", 13, UIKit.MUTED))
		return
	var by_id := {}
	for t in eng.resting().get("tasks", []):
		if t.has("id"):
			by_id[str(t.id)] = t
	for i in order.size():
		var t: Dictionary = by_id.get(order[i], {})
		var row = UIKit.hbox(4)
		var spell: bool = str(t.get("kind", "")) == "spell"
		var after: int = eng.rest_after(cid, str(order[i]))
		var note := ""
		if spell and int(t.get("dur", 0)) > 0:
			note = "  — full duration from the end of the rest" if after == 0 else "  — will have run %s by the end" % CombatEngine.fmt_mmss(after)
			if after > 0 and ceili(after / 6.0) >= int(t.get("dur", 0)):
				note = "  — runs out before the rest ends!"
		var l = UIKit.lbl("%d. %s %s  (%s)%s" % [i + 1, "✨" if spell else "🔨", str(t.get("what", "")), CombatEngine.fmt_mmss(int(t.get("s", 0))), note], 13,
			UIKit.GOLD if spell and after == 0 else UIKit.INK)
		row.add_child(UIKit.expand(l))
		var up = UIKit.btn("▲", func(): _move_rest_task(cid, order, i, -1), "Do this earlier")
		up.disabled = i == 0
		row.add_child(up)
		var dn = UIKit.btn("▼", func(): _move_rest_task(cid, order, i, 1), "Do this later (nearer the end of the rest)")
		dn.disabled = i == order.size() - 1
		row.add_child(dn)
		rest_order_box.add_child(row)

func _move_rest_task(cid: String, order: Array, i: int, by: int) -> void:
	var j := i + by
	if j < 0 or j >= order.size():
		return
	var o: Array = order.duplicate()
	var x = o[i]
	o[i] = o[j]
	o[j] = x
	Session.request({"type": "rest_order", "cid": cid, "ids": o})

## The downtime picker: a task typed in, then the character's own crafting projects and scrolls, then party
## members' projects it could help with (not scrolls: only the scribe writes one). Keeps the pick if it's still there.
func _fill_rest_jobs(cid: String) -> void:
	var keep = rest_task_pick.get_item_metadata(rest_task_pick.selected) if rest_task_pick.item_count > 0 and rest_task_pick.selected >= 0 else ""
	rest_task_pick.clear()
	rest_task_pick.add_item("Another task (describe it below)")
	rest_task_pick.set_item_metadata(0, "")
	if cid != "":
		var jobs: Array = []
		for p in Crafting.projects(Session.sheets.get(cid, {})):
			jobs.append([cid, p, ""])
		for o in Session.vengine.all_combatants():
			if o.get("kind", "") == "pc" and str(o.id) != cid and Session.sheets.has(o.id):
				for p in Crafting.projects(Session.sheets[o.id]):
					if not Crafting.is_scroll(p):
						jobs.append([str(o.id), p, str(o.name)])
		for j in jobs:
			var p: Dictionary = j[1]
			var label: String = Crafting.describe(p)
			rest_task_pick.add_item(("🔨 Help %s: %s" % [j[2], label]) if str(j[2]) != "" else ("🔨 " + label))
			rest_task_pick.set_item_metadata(rest_task_pick.item_count - 1, [str(j[0]), str(p.pid)])
	rest_task_pick.select(0)
	for i in rest_task_pick.item_count:
		if str(rest_task_pick.get_item_metadata(i)) == str(keep):
			rest_task_pick.select(i)
	rest_task_what.editable = str(rest_task_pick.get_item_metadata(rest_task_pick.selected)) == ""

## Keep the window and its button in step with the game; it opens when a rest window starts.
func _refresh_restcast() -> void:
	var rs = Session.vstate.get("resting", {})
	var on: bool = rs is Dictionary and not rs.is_empty()
	var mine := _rest_mine()
	if rest_win_btn != null:
		rest_win_btn.visible = on and (not mine.is_empty() or _dm())
	# The window closes when its character's one change is used up or a fight starts.
	if is_instance_valid(prep_win) and not prep_win.is_queued_for_deletion() and Session.vstate.in_combat:
		prep_win.close()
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

# ================================================================ hints, the opening and the roll toast (polish chat 4)

var hint_card: PanelContainer
var hint_head: Label
var hint_lbl: RichTextLabel
var hint_got: Button
var hint_off: Button
var hint_skip: Button
var hint_queue: Array = []   # [[id, fill]] waiting their turn (Hints.detect)
var hint_now := ""           # the hint showing: an id, "intro" (the opening's step), or ""
var _hint_memo := {}
var _hint_arrows := false    # the first turn: arrows on an attack and on End Turn

## After every state: the opening's goal ring, new hints, and the card.
func _hint_tick(events: Array) -> void:
	var st: Dictionary = Session.vstate
	_update_goal_ring()
	# Once the opening is over (finished or skipped) this player isn't offered it again.
	if Opening.on(st.get("stream", {})) and not Opening.active(st.stream) and not _test_run() and not Hints.intro_done():
		Hints.set_intro_done(true)
	var skip := {}
	for h in hint_queue:
		skip[h[0]] = true
	if hint_now != "":
		skip[hint_now] = true
	var due: Array = Hints.detect(st, Session.vengine, func(c): return _can_control(c), _hint_memo, events, skip)
	if Hints.enabled() and _tips_on():
		hint_queue.append_array(due)
	else:
		hint_queue.clear()
	_show_next_hint()

## The card shows the next hint waiting, else the opening's step, else nothing. A hint stays until Got it.
func _show_next_hint() -> void:
	if hint_now != "" and hint_now != "intro":
		_place_hint()
		return
	if not hint_queue.is_empty():
		var h: Array = hint_queue.pop_front()
		Hints.mark(str(h[0]), not _test_run())
		_show_hint(str(h[0]), Hints.text(str(h[0]), h[1]))
		return
	var st: Dictionary = Session.vstate
	if Opening.active(st.get("stream", {})):
		_show_hint("intro", Opening.step_text(st))
		return
	_hide_hint()

func _show_hint(id: String, text: String) -> void:
	if hint_card == null:
		_build_hint_card()
	hint_now = id
	var intro := id == "intro"
	hint_head.text = ("Intro %d/6" % Opening.step_no(Session.vstate.stream)) if intro else "💡 Tip"
	hint_lbl.text = text
	hint_got.visible = not intro
	hint_off.visible = not intro
	hint_skip.visible = intro and Session.is_server()
	hint_card.visible = true
	if id == "your_turn":
		_hint_arrows = true
		_refresh_hotbar()
	_place_hint()

func _hide_hint() -> void:
	hint_now = ""
	if hint_card != null:
		hint_card.visible = false

## Got it: the next hint (or the opening's step), and the first-turn arrows go.
func _hint_dismiss() -> void:
	Sfx.play("click", 0.0)
	if hint_now == "your_turn" and _hint_arrows:
		_hint_arrows = false
		_refresh_hotbar()
	hint_now = ""
	_show_next_hint()

func _build_hint_card() -> void:
	hint_card = UIKit.panel(null, Color("#2a2338"), UIKit.GOLD)
	hint_card.name = "HintCard"
	var h := UIKit.hbox(12)
	hint_head = UIKit.lbl("💡 Tip", 15, UIKit.GOLD)
	hint_head.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(hint_head)
	hint_lbl = RichTextLabel.new()
	hint_lbl.bbcode_enabled = true
	hint_lbl.fit_content = true
	hint_lbl.scroll_active = false
	hint_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint_lbl.custom_minimum_size = Vector2(380, 0)
	hint_lbl.add_theme_font_size_override("normal_font_size", 16)
	hint_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hint_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(hint_lbl)
	var bv := UIKit.vbox(4)
	bv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hint_got = UIKit.btn("Got it", _hint_dismiss, "Hide this hint. It won't come again.")
	hint_got.add_theme_color_override("font_color", UIKit.GOLD)
	bv.add_child(hint_got)
	hint_off = UIKit.btn("Turn hints off", func():
		_set_tips(false)
		hint_queue.clear()
		_hint_dismiss(), "No more hints or beginner tips. Options (or ☰ View) turns them back on.")
	hint_off.flat = true
	hint_off.add_theme_font_size_override("font_size", 12)
	bv.add_child(hint_off)
	hint_skip = UIKit.btn("Skip the intro", _skip_intro, "End the intro here and carry on in the open world. It won't be offered again.")
	hint_skip.flat = true
	hint_skip.add_theme_font_size_override("font_size", 13)
	bv.add_child(hint_skip)
	h.add_child(bv)
	hint_card.add_child(h)
	hint_card.resized.connect(_place_hint)
	ui.add_child(hint_card)

## The card sits over the map, centred just above the bottom bar.
func _place_hint() -> void:
	if hint_card == null or not hint_card.visible or bottom_bar == null:
		return
	hint_card.reset_size()
	var vp := ui.get_viewport_rect().size
	var left := _left_edge()
	var right := _right_edge()
	var w := minf(hint_card.size.x, right - left - 16.0)
	hint_card.position = Vector2(left + maxf(8.0, (right - left - w) * 0.5), _map_bottom() - hint_card.size.y - 14.0)

func _skip_intro() -> void:
	Sfx.play("click", 0.0)
	Session.request({"type": "intro_skip"})
	if not _test_run():
		Hints.set_intro_done(true)

## The opening's goal: a pulsing gold ring on the cell its step points at (the road, the villager, the shed door,
## the chest).
func _update_goal_ring() -> void:
	stage.set_goal(Opening.goal_cell(Session.vstate))

## A d20 roll as one line by the roller's token ("Longsword: d20 14 + 5 = 19 vs AC 15: Hit"), fading after
## 1.5 s. Returns whether it was a natural 20 (a big moment: the caller holds a little longer).
func _roll_toast(e: Dictionary) -> bool:
	if not Hints.toast_on():
		return false
	var txt := Hints.roll_text(e)
	if txt == "":
		return false
	var roller: Dictionary = _find(str(e.get("cid", "")))
	var target: Dictionary = _find(str(e.get("tid", "")))
	var mine_target: bool = not target.is_empty() and int(target.get("owner", 0)) == Session.my_peer()
	if roller.is_empty() or not stage.has_creature(str(e.get("cid", ""))) or (not stage.creature_shown(str(e.get("cid", ""))) and not mine_target):
		return false
	var big := Hints.nat20(e)
	var res := str(e.get("result", ""))
	var col := UIKit.GOLD if big or res == "CRIT" else (Color("#9fe6a8") if res in ["HIT", "SUCCESS"] else (Color("#ff9c8f") if res in ["MISS", "FAIL"] else UIKit.INK))
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", UIKit.sb(Color(0.08, 0.06, 0.12, 0.88), col, 2 if big else 1, 6, 6))
	var l := UIKit.lbl(txt, 17 if big else 14, col)
	pc.add_child(l)
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.z_index = 60
	pc.name = "RollToast"
	stage.add_toast(pc, str(e.cid))   # just above the roller, over any toast still showing there
	pc.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(pc, "modulate:a", 1.0, 0.1)
	tw.tween_interval(1.5 if not big else 2.0)
	tw.tween_property(pc, "modulate:a", 0.0, 0.4)
	tw.tween_callback(pc.queue_free)
	return big

# ================================================================ phones (polish chat 6)
# Below UIKit.COMPACT_W x COMPACT_H design pixels (after the phone's extra size) the screen turns map-first: the top
# bar keeps the initiative, 🌍 Map, End Turn and a ☰ menu; the hotbar is one row of big buttons with a More drawer;
# the details, log, chat and the character card fold into a pull-up sheet just above the bar. On any screen a tap
# (or click) on an enemy opens a small card with the odds and an Attack button, and on a touch screen a move in a
# fight shows its path with a ✓ Move here button at the end.

func _build_phone_bits() -> void:
	# The More drawer: every action of the chosen tab, over the map just above the bar.
	more_drawer = UIKit.panel(null, Color("#17131f"), UIKit.GOLD_SOFT)
	more_drawer.name = "MoreDrawer"
	var dv := UIKit.vbox(6)
	more_drawer.add_child(dv)
	drawer_tabs = UIKit.hbox(4)
	var dts := ScrollContainer.new()
	dts.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	dts.add_child(drawer_tabs)
	dts.custom_minimum_size = Vector2(0, 48)
	dv.add_child(dts)
	for cat in [["all", "All"], ["attack", "Attacks"], ["spell", "Spells"], ["feature", "Features"], ["basic", "Actions"], ["toggle", "Options"]]:
		var key: String = cat[0]
		var b := UIKit.btn(cat[1], func(): hot_cat = key; Sfx.play("click", 0.0); _refresh_hotbar())
		b.toggle_mode = true
		b.set_meta("cat", key)
		drawer_tabs.add_child(b)
	more_flow = HFlowContainer.new()
	more_flow.add_theme_constant_override("h_separation", 6)
	more_flow.add_theme_constant_override("v_separation", 6)
	var msc := UIKit.scroll(more_flow)
	UIKit.expand(msc, true, true)
	dv.add_child(msc)
	more_drawer.visible = false
	ui.add_child(more_drawer)
	# The latest note from the log, over the map for a moment (the log itself is folded into the sheet).
	flash_lbl = UIKit.lbl("", 16, Color.WHITE)
	flash_lbl.name = "PhoneFlash"
	flash_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	flash_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	flash_lbl.add_theme_stylebox_override("normal", UIKit.sb(Color(0.05, 0.03, 0.09, 0.85), UIKit.GOLD_SOFT, 1, 6, 10))
	flash_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flash_lbl.visible = false
	flash_lbl.z_index = 15
	ui.add_child(flash_lbl)
	# Touch: ✓ Move here (or Cast here) at the end of a previewed path or area.
	move_ok_btn = UIKit.btn("✓ Move here", _press_move_ok, "Do it: move along the path shown (or tap the same square again)")
	move_ok_btn.name = "MoveHere"
	move_ok_btn.custom_minimum_size = Vector2(0, 48)
	move_ok_btn.add_theme_font_size_override("font_size", 18)
	move_ok_btn.add_theme_color_override("font_color", UIKit.GOLD)
	move_ok_btn.add_theme_stylebox_override("normal", UIKit.sb(Color(0.08, 0.06, 0.12, 0.94), UIKit.GOLD, 2, 8, 12))
	move_ok_btn.z_index = 20
	move_ok_btn.visible = false
	ui.add_child(move_ok_btn)

## The phone layout is wanted: a forced test setting, or a narrow or short screen.
func _want_compact() -> bool:
	if force_compact >= 0:
		return force_compact == 1
	return UIKit.is_compact(ui.get_viewport_rect().size)

## Re-checks the screen shape (the phone turned, the window resized) and switches layouts if needed.
func _check_compact() -> void:
	if _want_compact() != compact:
		_apply_compact(not compact)
		_apply_panels()

## Moves the HUD's pieces between the desktop and phone layouts. Nothing is rebuilt: the same buttons change place.
func _apply_compact(on: bool) -> void:
	compact = on
	ui.theme = UIKit.touch_theme() if (on or UIKit.wants_touch()) else UIKit.theme()
	title_box.visible = not on
	top_btns.visible = not on
	phone_row.visible = on
	if on:
		world_btn.set_meta("home_index", world_btn.get_index())
		world_btn.reparent(phone_row, false)
		end_btn.reparent(phone_row, false)
		view_menu.reparent(phone_row, false)
		view_menu.text = "☰"
		view_menu.custom_minimum_size = Vector2(PHONE_BTN_H, 0)
		world_btn.size_flags_horizontal = Control.SIZE_FILL
		end_btn.custom_minimum_size = Vector2(0, PHONE_BTN_H - 8)
		card_box.reparent(sheet_top, false)
		econ_col.reparent(sheet_top, false)
		bottom_bar.offset_top = -(PHONE_BTN_H + 24)
	else:
		world_btn.reparent(top_row, false)
		top_row.move_child(world_btn, mini(int(world_btn.get_meta("home_index", top_row.get_child_count() - 1)), top_row.get_child_count() - 1))
		UIKit.expand(world_btn)
		view_menu.reparent(top_row, false)
		view_menu.text = "☰ View"
		view_menu.custom_minimum_size = Vector2.ZERO
		end_btn.reparent(econ_col, false)
		econ_col.move_child(end_btn, mini(1, econ_col.get_child_count() - 1))
		end_btn.custom_minimum_size = Vector2(0, 44)
		card_box.reparent(bar_row, false)
		bar_row.move_child(card_box, 0)
		econ_col.reparent(bar_row, false)
		bottom_bar.offset_top = -BOTTOM_H
	Hints.touch_ui = on or OS.has_feature("mobile")
	_inspect_key = "~"   # the turn guide says tap, not click
	cat_row.visible = not on
	hot_scroll.visible = not on
	phone_bar.visible = on
	right_head.visible = not on
	sheet_handle.visible = on
	sheet_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if on else ScrollContainer.SCROLL_MODE_DISABLED
	# The details and log need less room in the sheet than in the desktop column.
	var isc := sheet_body.get_node_or_null("InspectScroll") as Control
	if isc != null:
		isc.custom_minimum_size.y = 90 if on else 250
	log_rt.custom_minimum_size.y = 50 if on else 80
	if dice_tray != null:
		dice_tray.visible = not on and bool(_ui_get("dice_tray", true))
	if not on:
		_set_drawer(false)
		_close_flash()
	_set_sheet(sheet_open if on else false)
	_refresh_hotbar()

## Pulls the sheet up or down (phone layout only; on a desktop the column always shows its contents).
func _set_sheet(on: bool) -> void:
	sheet_open = on and compact
	sheet_scroll.visible = sheet_open or not compact
	sheet_body.visible = sheet_open or not compact
	sheet_top.visible = sheet_open
	if sheet_open:
		_set_drawer(false)
	_paint_handle()
	_layout_hud()

## The handle says who is selected and how they stand, so the sheet can stay down most of the time.
func _paint_handle() -> void:
	if sheet_handle == null:
		return
	var c: Dictionary = Session.vengine.C(control_cid)
	var who := ""
	if not c.is_empty():
		who = "%s  HP %d/%d  ·  " % [str(c.name), maxi(0, int(c.hp)), int(c.max_hp)]
	sheet_handle.text = ("▾  " if sheet_open else "▴  ") + who + ("Hide details" if sheet_open else "Details · log")

## Lays out the sheet over the bottom bar (called from _layout_hud on a phone).
func _layout_sheet(vp: Vector2, top_h: float) -> void:
	var bottom_h := _bottom_h()
	var avail := vp.y - bottom_h - top_h - 12.0
	var h := float(SHEET_HANDLE_H)
	if sheet_open:
		h = avail if vp.y < 700.0 else minf(vp.y * 0.62, avail)
	right_panel.anchor_left = 0.0
	right_panel.anchor_right = 1.0
	right_panel.anchor_top = 1.0
	right_panel.anchor_bottom = 1.0
	right_panel.offset_left = 6.0
	right_panel.offset_right = -6.0
	right_panel.offset_bottom = -bottom_h - 2.0
	right_panel.offset_top = right_panel.offset_bottom - h
	right_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	if more_drawer != null and more_drawer.visible:
		# As tall as its buttons need (the flow wraps at the drawer's width), up to half the screen.
		more_flow.custom_minimum_size.x = 0
		var need: float = 48.0 + 6.0 + _flow_height(more_flow, vp.x - 40.0) + 26.0
		var dh := minf(minf(vp.y * 0.5, avail), need)
		more_drawer.position = Vector2(6.0, vp.y - bottom_h - dh - 2.0)
		more_drawer.size = Vector2(vp.x - 12.0, dh)

## How tall an HFlowContainer's children wrap to at width `w`.
func _flow_height(flow: HFlowContainer, w: float) -> float:
	var sep_h := float(flow.get_theme_constant("h_separation"))
	var sep_v := float(flow.get_theme_constant("v_separation"))
	var x := 0.0
	var line_h := 0.0
	var total := 0.0
	for ch in flow.get_children():
		if not ch is Control or not ch.visible:
			continue
		var m: Vector2 = ch.get_combined_minimum_size()
		if x > 0.0 and x + m.x > w:
			total += line_h + sep_v
			x = 0.0
			line_h = 0.0
		x += m.x + sep_h
		line_h = maxf(line_h, m.y)
	return total + line_h

## The desktop column, back on the right.
func _layout_column(top_h: float) -> void:
	right_panel.anchor_left = 1.0
	right_panel.anchor_right = 1.0
	right_panel.anchor_top = 0.0
	right_panel.anchor_bottom = 1.0
	right_panel.offset_left = -RIGHT_W
	right_panel.offset_right = 0.0
	right_panel.offset_bottom = 0.0
	right_panel.offset_top = top_h + 6
	right_panel.grow_vertical = Control.GROW_DIRECTION_END

## The lowest point of the open map: above the bottom bar, and above the sheet's handle on a phone.
func _map_bottom() -> float:
	var vp := ui.get_viewport_rect().size
	var y := vp.y - _bottom_h()
	if compact and right_panel.visible:
		y -= (right_panel.offset_bottom - right_panel.offset_top) + 2.0
	if compact and more_drawer != null and more_drawer.visible:
		y = minf(y, more_drawer.position.y - 2.0)
	return y

## The bottom bar's height, including a change of its offsets this frame (its size catches up a frame later).
func _bottom_h() -> float:
	return maxf(maxf(bottom_bar.size.y, -bottom_bar.offset_top), bottom_bar.get_combined_minimum_size().y)

# ---------------------------------------------------------------- phone hotbar

## The More drawer (phone): open or closed.
func _set_drawer(on: bool) -> void:
	more_open = on and compact
	if more_drawer == null:
		return
	more_drawer.visible = more_open
	if more_open and sheet_open:
		_set_sheet(false)
	if more_open:
		_layout_hud()

## One row of big buttons (the All tab's main bar) and a More button for the drawer.
func _refresh_phone_bar(actions: Array, arrows: bool) -> void:
	var in_combat: bool = bool(Session.vstate.get("in_combat", false))
	var plan: Dictionary = HotbarPlan.build(actions, "all", _classic_bar(), in_combat)
	var n := 0
	var arrowed := false
	for e in plan.main:
		var arrow_it: bool = arrows and not arrowed and str(e.a.get("cat", "")) == "attack" and e.a.get("enabled", true)
		arrowed = arrowed or arrow_it
		_add_hot_entry(hot_row, e, n, arrow_it, PHONE_BTN_H)
		n += 1
	var more_n: int = plan.more.size() + (1 if HotbarPlan.has_options(actions) else 0)
	var mb := UIKit.btn("✕ Close" if more_open else ("⋯ More" + (" (%d)" % more_n if more_n > 0 else "")), func(): Sfx.play("click", 0.0); _set_drawer(not more_open); _refresh_hotbar(),
		"Every action, by kind: attacks, spells, features, actions and switches")
	mb.name = "PhoneMore"
	mb.set_meta("aux", true)
	mb.custom_minimum_size = Vector2(0, PHONE_BTN_H)
	phone_more_box.add_child(mb)
	if more_open:
		_fill_drawer(actions, in_combat)

func _fill_drawer(actions: Array, in_combat: bool) -> void:
	UIKit.clear(more_flow)
	var any_toggle: bool = actions.any(func(a): return str(a.get("kind", "")) == "toggle")
	if hot_cat == "toggle" and not any_toggle:
		hot_cat = "all"
	for b in drawer_tabs.get_children():
		b.button_pressed = b.get_meta("cat") == hot_cat
		if b.get_meta("cat") == "toggle":
			b.visible = any_toggle
	var plan: Dictionary = HotbarPlan.build(actions, hot_cat, _classic_bar(), in_combat)
	var n := 10
	for e in plan.main + plan.more:
		_add_hot_entry(more_flow, e, n, false, PHONE_BTN_H - 6)
		n += 1
	if more_flow.get_child_count() == 0:
		more_flow.add_child(UIKit.lbl("Nothing here right now.", 15, UIKit.MUTED))

## One action button (or a button with its ▾) added to `parent`. `n` under 10 gets a number key.
func _add_hot_entry(parent: Container, e: Dictionary, n: int, arrow_it: bool, h := 34) -> Button:
	var b := _hot_button(e.a, n)
	b.custom_minimum_size.y = h
	if arrow_it:
		b.text = "▶ " + b.text
		b.add_theme_color_override("font_color", UIKit.GOLD)
		b.name = "ArrowedAttack"
	var ent: Dictionary = e
	var in_drawer: bool = parent == more_flow
	b.pressed.connect(func():
		Sfx.play("select", 0.0)
		if in_drawer and ent.a.get("kind", "") != "toggle":
			_set_drawer(false)
		_press_entry(ent))
	if e.split:
		# Dash / Disengage / Hide with a bonus-action copy: the ▾ spends the action instead (or the other way round).
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 0)
		row.add_child(b)
		var arrow := UIKit.btn("▾", func(): _variant_menu(ent), "Choose how to %s: with your bonus action or your action." % str(e.a.name))
		arrow.set_meta("aux", true)
		arrow.custom_minimum_size = Vector2(28 if h <= 34 else 40, h)
		row.add_child(arrow)
		parent.add_child(row)
	else:
		parent.add_child(b)
	return b

# ---------------------------------------------------------------- phone ☰ menu and the flash line

## The top-bar buttons a phone folds into the ☰ menu (those showing right now).
func _menu_buttons() -> Array:
	var out: Array = []
	for b in top_row.get_children():
		if b is Button and not b is MenuButton and b.visible:
			out.append(b)
	return out

## The log note over the map for 2.5 s (phone: the log is folded into the sheet).
func _phone_flash(text: String) -> void:
	if flash_lbl == null or not compact:
		return
	flash_lbl.text = text
	flash_lbl.visible = true
	flash_lbl.modulate.a = 1.0
	var vp := ui.get_viewport_rect().size
	var w := minf(vp.x - 24.0, 560.0)
	# A wrapping label's height follows its width: set the width first, then fit the height to the text.
	flash_lbl.custom_minimum_size = Vector2(w, 0)
	flash_lbl.size = Vector2(w, 10)
	flash_lbl.size = Vector2(w, flash_lbl.get_minimum_size().y)
	var y := top_bar.size.y + 10.0
	if prompt_box.visible:
		y += prompt_box.size.y + 8.0
	flash_lbl.position = Vector2((vp.x - w) * 0.5, y)
	if _flash_tw != null and _flash_tw.is_valid():
		_flash_tw.kill()
	_flash_tw = create_tween()
	_flash_tw.tween_interval(2.5)
	_flash_tw.tween_property(flash_lbl, "modulate:a", 0.0, 0.5)
	_flash_tw.tween_callback(func(): flash_lbl.visible = false)

func _close_flash() -> void:
	if flash_lbl != null:
		flash_lbl.visible = false

# ---------------------------------------------------------------- ✓ Move here (touch)

## A tap previewed a move (or an area) on `cell`: put the button at the end of the path.
func _arm_move(cell: Vector2i) -> void:
	touch_armed = cell
	move_ok_btn.text = "✓ Move here" if mode == "" else "✓ Cast here"
	move_ok_btn.visible = true
	move_ok_btn.reset_size()
	_place_move_ok()

func _disarm_move() -> void:
	touch_armed = Vector2i(-1, -1)
	if move_ok_btn != null:
		move_ok_btn.visible = false

func _press_move_ok() -> void:
	var cell := touch_armed
	_disarm_move()
	if cell.x < 0:
		return
	Sfx.play("click", 0.0)
	_preview_at(cell)
	_on_left_click(cell, false, false)

## Keeps the button just above its square as the map pans and zooms (and on screen).
func _place_move_ok() -> void:
	if move_ok_btn == null or not move_ok_btn.visible:
		return
	var vp := ui.get_viewport_rect().size
	var sq := stage.square_rect(touch_armed)
	var p := Vector2(sq.get_center().x, sq.position.y) - Vector2(move_ok_btn.size.x * 0.5, move_ok_btn.size.y + 8.0)
	if p.y < top_bar.size.y + 4.0:
		p.y = sq.end.y + 8.0   # no room above: under the square instead
	p.x = clampf(p.x, _left_edge(), maxf(_left_edge(), _right_edge() - move_ok_btn.size.x))
	p.y = clampf(p.y, top_bar.size.y + 4.0, maxf(top_bar.size.y + 4.0, _map_bottom() - move_ok_btn.size.y - 4.0))
	move_ok_btn.position = p

# ---------------------------------------------------------------- the enemy card

## A click or tap on this creature opens the card: one I can't control, hostile to the creature I play, while
## mine may act (out of a fight, or on its turn).
func _card_wanted(c: Dictionary, o: Dictionary) -> bool:
	var eng: CombatEngine = Session.vengine
	if c.is_empty() or o.is_empty() or c.id == o.id or not _can_control(c):
		return false
	# A creature the click takes control of (the DM's own monster on its turn, or out of a fight) gets no card.
	if _can_control(o) and (not Session.vstate.get("in_combat", false) or eng.is_turn_of(o)):
		return false
	if not eng.hostile(c, o) or not eng.alive(o) or not _seen(o):
		return false
	return not _in_fight(c) or eng.is_turn_of(c)

## Attacks and spells the creature I play could aim at `o` right now, best first (weapon attacks, then cantrips,
## then spells by level).
func card_attacks(c: Dictionary, o: Dictionary) -> Array:
	var eng: CombatEngine = Session.vengine
	var out: Array = []
	for a in eng.get_actions(c):
		if not a.get("enabled", false) or not str(a.get("cat", "")) in ["attack", "spell"]:
			continue
		if not str(a.get("target", "")) in ["enemy", "creature"]:
			continue
		if _valid_target(c, a, o):
			out.append(a)
	out.sort_custom(func(x, y): return [0 if x.cat == "attack" else 1, int(x.get("level", 0))] < [0 if y.cat == "attack" else 1, int(y.get("level", 0))])
	return out

## Why nothing can be aimed at `o` (shown on the card in place of the odds).
func _card_reason(c: Dictionary, o: Dictionary) -> String:
	var eng: CombatEngine = Session.vengine
	var best := 0
	var why := ""
	for a in eng.get_actions(c):
		if str(a.get("cat", "")) != "attack" or not str(a.get("target", "")) in ["enemy", "creature"]:
			continue
		if not a.get("enabled", false):
			if why == "" and str(a.get("reason", "")) != "":
				why = str(a.reason)
			continue
		best = maxi(best, int(a.get("range", 0)))
	var d: int = eng.dist(c, o)
	if best > 0 and d > best:
		return "Out of reach: %d ft away, and %s reaches %d ft. Move closer first." % [d, str(c.name), best]
	if why != "":
		return why[0].to_upper() + why.substr(1)
	return "Nothing %s has can reach it from here." % str(c.name)

func _open_enemy_card(o: Dictionary) -> void:
	_close_enemy_card()
	var eng: CombatEngine = Session.vengine
	var c: Dictionary = eng.C(control_cid)
	if not _card_wanted(c, o):
		return
	var opts := card_attacks(c, o)
	enemy_card = UIKit.panel(null, Color(0.05, 0.03, 0.09, 0.95), Color("#ff9c8f"))
	enemy_card.name = "EnemyCard"
	enemy_card.z_index = 12
	enemy_card_cid = str(o.id)
	var v := UIKit.vbox(6)
	enemy_card.add_child(v)
	var head := UIKit.hbox(6)
	var who := UIKit.rich(_creature_tip(o), true)
	who.autowrap_mode = TextServer.AUTOWRAP_OFF
	who.selection_enabled = false
	UIKit.expand(who)
	head.add_child(who)
	var x := UIKit.btn("✕", _close_enemy_card, "Close")
	x.custom_minimum_size = Vector2(40, 40)
	x.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	head.add_child(x)
	v.add_child(head)
	var odds := UIKit.rich("", true)
	odds.autowrap_mode = TextServer.AUTOWRAP_OFF
	odds.selection_enabled = false
	v.add_child(odds)
	var row := UIKit.hbox(6)
	v.add_child(row)
	var oid := str(o.id)
	if opts.is_empty():
		odds.text = "[color=#ff9c8f]%s[/color]" % _bb(_card_reason(c, o))
		var none := UIKit.btn("⚔ Attack", Callable(), "Nothing can reach it from here")
		none.disabled = true
		none.name = "CardAttack"
		none.custom_minimum_size = Vector2(0, 48)
		UIKit.expand(none)
		row.add_child(none)
	else:
		var a0: Dictionary = opts[0]
		odds.text = _target_tip(c, a0, o)
		var atk := UIKit.btn("⚔ " + str(a0.name), func(): _card_attack(a0, oid), "Attack it with %s" % str(a0.name))
		atk.name = "CardAttack"
		atk.custom_minimum_size = Vector2(0, 48)
		atk.add_theme_font_size_override("font_size", 17)
		atk.add_theme_color_override("font_color", UIKit.GOLD)
		UIKit.expand(atk)
		row.add_child(atk)
		if opts.size() > 1:
			var other := UIKit.btn("Other ▾", func():
				var items: Array = []
				for i in opts.size():
					items.append([i, ("◇ " if opts[i].cat == "spell" and int(opts[i].get("level", 0)) == 0 else ("L%d " % int(opts[i].level) if opts[i].cat == "spell" else "")) + str(opts[i].name)])
				UIKit.popup_choice(ui, "Attack it with…", items, func(i): _card_attack(opts[int(i)], oid)),
				"Another attack or spell that can reach it")
			other.name = "CardOther"
			other.custom_minimum_size = Vector2(0, 48)
			row.add_child(other)
	ui.add_child(enemy_card)
	enemy_card.reset_size()
	_place_enemy_card()

func _close_enemy_card() -> void:
	if enemy_card != null and is_instance_valid(enemy_card):
		enemy_card.queue_free()
		ui.remove_child(enemy_card)
	enemy_card = null
	enemy_card_cid = ""

## Beside the enemy on a desktop; centred over the bottom of the map on a phone (out of the thumb's way of the map).
func _place_enemy_card() -> void:
	if enemy_card == null:
		return
	var vp := ui.get_viewport_rect().size
	var sz := enemy_card.size
	var left := _left_edge()
	var right := _right_edge()
	var top := top_bar.size.y + 6.0
	var bottom := _map_bottom() - 6.0
	var p := Vector2.ZERO
	if compact:
		# Above the intro's card, if it is showing (both sit at the bottom of the map).
		if hint_card != null and hint_card.visible:
			bottom = minf(bottom, hint_card.position.y - 6.0)
		p = Vector2((vp.x - sz.x) * 0.5, bottom - sz.y)
	else:
		var o: Dictionary = Session.vengine.C(enemy_card_cid)
		var sq := stage.square_rect(o.get("pos", Vector2i.ZERO), enemy_card_cid)
		p = sq.position + Vector2(sq.size.x * 1.2, 0.0)
	p.x = clampf(p.x, left, maxf(left, right - sz.x))
	p.y = clampf(p.y, top, maxf(top, bottom - sz.y))
	enemy_card.position = p

## The card's Attack: the action goes straight at the enemy (a slot or choice popup first, if it has one).
func _card_attack(a: Dictionary, oid: String) -> void:
	_close_enemy_card()
	if mode != "":
		_cancel_mode()
	_card_aim = oid
	_on_action_pressed(a)
	_card_autotarget()

## Aim the pending action at the card's enemy, once the action is waiting for a target.
func _card_autotarget() -> void:
	if _card_aim == "" or mode != "target":
		return
	var o: Dictionary = Session.vengine.C(_card_aim)
	_card_aim = ""
	if not o.is_empty():
		_target_click(o.pos)

## After each state change: the handle's line, the card (still wanted? the odds may have moved), the ✓ button.
func _refresh_phone() -> void:
	_paint_handle()
	if enemy_card_cid != "":
		var o: Dictionary = Session.vengine.C(enemy_card_cid)
		if mode == "" and _card_wanted(Session.vengine.C(control_cid), o):
			_open_enemy_card(o)
		else:
			_close_enemy_card()
	if touch_armed.x >= 0 and not _tap_needs_confirm(touch_armed):
		_disarm_move()
