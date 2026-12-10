class_name WorldPainter
extends Control
## World Painter II (armory chat 19): the planet view. A DM makes a world from the top down: what kind of world (a
## finite world of a chosen size, a painted patch inside the endless world, or the endless world with its dials
## turned), every WorldSpec dial as a slider with a live readout of how the land comes out ("Water 59%, forest
## 12%..."), a new seed, rerolls of one layer (climate, rivers, towns) and a reset. The preview (PlanetView) is drawn
## from the spec on worker threads and redrawn as the dials move; it pans and zooms (mouse wheel and drag, or pinch
## and drag on a phone), with overlays for height, temperature, moisture and danger, and from the Land zoom in
## (PlanetView.FEATURE_SPP) towns, roads, rivers and region names. The start is marked; the DM moves it with
## 📍 Move start and a click (WorldSpec.move_start). Worlds are saved by name (WorldSpec.save_world).
## Opened from the main menu (its own scene: ▶ Set out goes back to a new adventure in this world) or from a DM's map
## generator (pick_mode: ✓ Use this world hands the world back through use_world). Players never see this screen
## (poll): the DM shows them parts of a world from the 🌍 Map instead.
## On a phone-shaped screen the dials fold into a side sheet over the map (☰ Dials).
## World Painter III (armory chat 20): land brushes (LandPaint). Pick a brush in the 🖌 Land brushes section and drag
## on the map to paint (right or middle drag, or two fingers, still pan); size, softness and strength sliders; a
## brush wide on the screen paints big tiles, a small one at the Land zoom chunk-sized ones. ↶ Undo / ↷ Redo (Ctrl+Z,
## Ctrl+Y) for every stroke. Towns paint no longer suits stay where they stood (poll) and get a ⚠ badge: click it (or
## the ⚠ button) to give the town its land back or leave it as it is.
## World Painter V (armory chat 22): a layer switch (Surface, Upper Underdark, Lower Underdark, Feywild). Each realm
## has its own dials (WorldSpec.RDIALS), brushes (LandPaint.tools_for: the lands of the deep, glow and danger below;
## the surface's brushes plus twilight in the Feywild, which mirrors the surface wherever it isn't painted over) and
## places (PlacePaint.tools_for: cities below; fey towns, court seats, unicorn glades and hag markets above). The
## realm's paint lives in spec.realm[layer] (LandPaint.layer_sp / layer_back: strokes, undo and places work on a
## stand-in spec). Crossings are one thing on both layers (poll): a stair or ring placed from any layer is kept with
## the surface's places, both ends move together (👆 Pick, Move it), and its far end is warned about (⚠).

signal use_world(w: Dictionary)   # pick mode: {"name", "seed", "spec"}
signal closed

const MAX_PX := 360        # the whole world's picture, on its longer side
const DETAIL_PX := 320     # a quick picture of what is on screen, on its longer side
const SHARP_PX := 600      # then a sharper one of the same view, when the screen shows more than the quick one holds
## The map's look (relief, shallows, wandering borders, a texture for each land at every zoom).
const LOOK_SHADER := preload("res://scripts/ui/planet_look.gdshader")
const SIDE_W := 360
const SETTINGS := "user://settings.cfg"
## Main menu: the world ▶ Set out picked, for the new-adventure screen to start in.
static var chosen := ""

var pick_mode := false
## Armory chat 24: the painter opened on the running game's world (pick_mode too): ✓ Apply to the game hands the spec back
## through use_world; the world's shape, seed and start are fixed, so only the ground the party has not reached changes.
var live := false
var live_host := true        # live: the host's painter (it may edit squares too); a player's has no Squares tools
var world_name := ""
var seed_n := 7
var spec := {}
var st := {}
var layer := "biome"
var show := {"towns": true, "roads": true, "rivers": true, "names": true}
var dm_start := false        # the DM placed the start (dial changes keep it, and only warn)
var saved_once := false      # the world has a file (moving the start saves it at once)

var map: Control
var side: PanelContainer
var side_box: VBoxContainer
var body: HBoxContainer
var share_lbl: Label
var status_lbl: Label
var info_lbl: Label
var start_lbl: Label
var name_box: LineEdit
var seed_spin: SpinBox
var move_btn: Button
var dials_btn: Button
var miles_row: HBoxContainer
var size_opt: OptionButton
var edge_opt: OptionButton
var mode_opt: OptionButton
var sliders := {}

var centre := Vector2.ZERO   # view point at the middle of the map (planet-local cells: world - origin)
var spp := 1000.0            # squares per screen pixel
var base_job                 # PlanetView.Job of the whole world
var base_tex: ImageTexture
var base_aux: ImageTexture   # the shader's height / water / texture picture of the whole world (PlanetView.aux_image)
var detail_job
var detail_tex: ImageTexture
var detail_aux: ImageTexture
var detail_shown             # the Job detail_tex was drawn from
var detail_next := 0         # the sharper pass to draw once the quick one is done (longer side, 0 none)
var _look_ci: Array = []     # canvas items drawn behind the map's own drawing: background, world, detail
var _look_mat: Array = []    # the world's and the detail's ShaderMaterials
var detail_area := Rect2()   # world cells
var feats                    # PlanetView.Features of this world (towns, roads, rivers, names; kept as they come)
var _feat_key := ""
var _shares := {}
var _rebuild_at := -1        # msec: rebuild once the sliders settle
var _detail_at := -1
var _view_key := ""
var compact := false
var _built := false
var _touches := {}
var _drag_from = null
var _dragged := false
var hover = null             # view point under the mouse

## The world to open with (set before the screen enters the tree): {"name", "seed", "spec"}, or {} for a new planet.
var pending_world := {}

# Armory chat 20: the land brushes.
var tool := ""               # "" = look (a drag pans); else a LandPaint tool id
var brush := {"px": 28.0, "soft": 0.5, "strength": 1.0, "biome": "forest", "water": "sea"}
var history := LandPaint.History.new()
var flags: Array = []        # LandPaint.flags of the world as it stands
var stroke = null            # the LandPaint.Stroke being drawn
var stroke_st := {}          # the world as it stood when the stroke began (strokes read the ground from it)
var stroke_pts: Array = []   # view points of the stroke's dabs (drawn until it ends)
var show_paint := false
var tool_btns := {}
var warn_btn: Button
var undo_btn: Button
var redo_btn: Button
var brush_lbl: Label
var biome_opt: OptionButton
var water_opt: OptionButton
var _badges: Array = []      # [screen point, flag] of the ⚠ badges last drawn
var _pan_from = null         # right / middle drag pans while a brush is picked
# Armory chat 21 (PlacePaint): the 📍 Places tools (ids "pl:<kind>") and what they place.
var popt := {"people": "", "size": "", "name": "", "walls": "auto", "seat": "", "road": "link", "river": "trace", "lair": "", "lvl": 0,
	"site": "shrine", "deity": "", "landmark": "giant_tree", "cave_w": 2, "gate": "down", "fsite": "unicorn", "court": "spring"}
# Armory chat 22: the layer painted ("" the surface, else a Realms.INFO id), its picker, and the stroke's stand-in spec.
var realm := ""
var realm_opt: OptionButton
var stroke_sp := {}
var moving_place := {}       # 👆 Pick → Move it: {"id", "layer"} of the place the next click moves
var place_box: VBoxContainer
var place_down = null        # view point a place tool's press began at
var place_pts: Array = []    # view points of a road or river being dragged
var road_a = null            # a town-to-town road's first town (view point)
# Armory chat 23 (World Painter VI): the Squares zoom and its tools (SquareEditor, DetailPaint).
var sq: SquareEditor

func _ready() -> void:
	if not _built:
		build(pending_world)

## Build the screen (and start on the default planet, or `w` = a saved world {"name", "seed", "spec"}).
func build(w := {}) -> void:
	_built = true
	sq = SquareEditor.new(self)
	if not pick_mode:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if not pick_mode:
		theme = UIKit.touch_theme() if UIKit.wants_touch() else UIKit.theme()
		var bg := ColorRect.new()
		bg.color = Color("#14111b")
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(bg)
	var root := UIKit.vbox(6)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var m := UIKit.margin(root, 0 if pick_mode else 10)
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(m)
	# Top bar: the world's name and what to do with it.
	var top := HFlowContainer.new()   # (wraps onto a second line on a narrow phone)
	top.add_theme_constant_override("h_separation", 6)
	top.add_theme_constant_override("v_separation", 4)
	top.name = "TopBar"
	dials_btn = UIKit.btn("☰ Dials", func(): _show_side(not side.visible), "Show or hide the world's dials")
	dials_btn.name = "DialsButton"
	top.add_child(dials_btn)
	if not pick_mode:
		top.add_child(UIKit.lbl("🌍 World Painter", 20, UIKit.GOLD))
	name_box = UIKit.line("", "World name")
	name_box.name = "WorldName"
	name_box.custom_minimum_size.x = 140
	UIKit.expand(name_box)
	top.add_child(name_box)
	var sv := UIKit.btn("💾 Save", _save, "Save this world under its name (Adventures and the DM's map generator can then use it)")
	sv.name = "SaveButton"
	top.add_child(sv)
	if not live:
		var op := UIKit.btn("📂 Open", _open_menu, "Open a world you saved")
		op.name = "OpenButton"
		top.add_child(op)
	var shb := UIKit.btn("📤 Share", _share_menu, "Send this world to a friend as a file or a line of text, or bring one in" if not live else "Send this world to a friend as a file or a line of text")
	shb.name = "ShareButton"
	top.add_child(shb)
	if pick_mode:
		var ub := UIKit.btn("✓ Apply to the game" if live else "✓ Use this world", _use, "Repaint the ground the party has not reached yet; what is on the map stays as it is" if live else "Make the map generator's adventure in this world")
		ub.name = "UseButton"
		ub.add_theme_color_override("font_color", UIKit.GOLD)
		top.add_child(ub)
	else:
		var go := UIKit.btn("▶ Set out", _set_out, "Save this world and start a new adventure in it")
		go.name = "SetOutButton"
		go.add_theme_color_override("font_color", UIKit.GOLD)
		top.add_child(go)
		top.add_child(UIKit.btn("✕", _back, "Back to the main menu"))
	root.add_child(top)
	body = UIKit.hbox(8)
	UIKit.expand(body, true, true)
	root.add_child(body)
	# The dials (a column on a desktop, a sheet over the map on a phone).
	side_box = UIKit.vbox(6)
	side_box.custom_minimum_size.x = SIDE_W - 24
	var sc := UIKit.scroll(side_box)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	side = UIKit.panel(UIKit.margin(sc, 8), Color(UIKit.PANEL, 0.96))
	side.name = "SideSheet"
	side.custom_minimum_size.x = SIDE_W
	side.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(side)
	# The map, with its layer picker and readouts.
	var mapcol := UIKit.vbox(4)
	UIKit.expand(mapcol, true, true)
	body.add_child(mapcol)
	var lrow := HFlowContainer.new()
	lrow.add_theme_constant_override("h_separation", 6)
	lrow.add_theme_constant_override("v_separation", 4)
	realm_opt = UIKit.option(WorldSpec.LAYERS, realm, func(id): set_realm(str(id)))
	realm_opt.name = "RealmPick"
	realm_opt.tooltip_text = "Which layer of the world you paint: the surface, the Upper or Lower Underdark, or the Feywild"
	lrow.add_child(realm_opt)
	var lo: OptionButton = UIKit.option(PlanetView.LAYERS, layer, func(id):
		layer = str(id)
		_refresh_textures())
	lo.name = "LayerPick"
	lo.tooltip_text = "What the map shows: the lands, or the height, temperature, moisture or danger of the world"
	lrow.add_child(lo)
	for f in [["towns", "Towns"], ["roads", "Roads"], ["rivers", "Rivers"], ["names", "Names"]]:
		var key: String = f[0]
		var cb := UIKit.check(f[1], true, func(on):
			show[key] = on
			map.queue_redraw())
		cb.name = "Show_" + key
		cb.tooltip_text = "Show %s from the Land zoom in" % str(f[1]).to_lower()
		lrow.add_child(cb)
	var spc := UIKit.check("Paint", false, func(on):
		show_paint = on
		map.queue_redraw())
	spc.name = "Show_paint"
	spc.tooltip_text = "Outline the land you have painted"
	lrow.add_child(spc)
	warn_btn = UIKit.btn("⚠", _warn_menu, "Towns and roads the paint no longer suits")
	warn_btn.name = "WarnButton"
	warn_btn.add_theme_color_override("font_color", Color("#ffb347"))
	warn_btn.visible = false
	lrow.add_child(warn_btn)
	var fit := UIKit.btn("⤢", fit_view, "Show the whole world")
	fit.name = "FitButton"
	lrow.add_child(fit)
	lrow.add_child(UIKit.btn("−", func(): zoom_by(1.6), "Zoom out (mouse wheel)"))
	lrow.add_child(UIKit.btn("+", func(): zoom_by(1.0 / 1.6), "Zoom in (mouse wheel)"))
	mapcol.add_child(lrow)
	map = Control.new()
	map.name = "PlanetMap"
	map.clip_contents = true
	map.custom_minimum_size = Vector2(220, 160)
	map.mouse_filter = Control.MOUSE_FILTER_STOP
	map.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	UIKit.expand(map, true, true)
	map.draw.connect(_draw_map)
	_make_look()
	map.gui_input.connect(_map_input)
	map.resized.connect(func(): map.queue_redraw())
	mapcol.add_child(map)
	info_lbl = UIKit.lbl("", 13, UIKit.MUTED)
	info_lbl.name = "InfoLine"
	info_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info_lbl.custom_minimum_size.x = 100
	mapcol.add_child(info_lbl)
	status_lbl = UIKit.lbl("", 12, UIKit.MUTED)
	status_lbl.name = "StatusLine"
	status_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	status_lbl.custom_minimum_size.x = 100
	mapcol.add_child(status_lbl)
	if w.is_empty():
		var d := WorldSpec.make("finite", "planet")
		load_world({"name": "", "seed": randi() % 100000 if not _tests() else 7, "spec": d}, false)
	else:
		load_world(w, true)
	resized.connect(_fit_layout)
	_fit_layout()

static func _tests() -> bool:
	return Array(OS.get_cmdline_args()).any(func(a): return str(a).begins_with("res://tests/"))

# ================================================================ the dials

func _build_side() -> void:
	UIKit.clear(side_box)
	sliders.clear()
	share_lbl = UIKit.lbl("", 14, UIKit.GOLD)
	share_lbl.name = "ShareLine"
	share_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side_box.add_child(share_lbl)
	var ws := UIKit.section(side_box, "The world", "painter.world", true)
	mode_opt = UIKit.option([["finite", "A world of its own (finite)"], ["patch", "A painted patch in the endless world"], ["endless", "The endless world, dials turned"]],
		str(spec.get("mode", "finite")), func(id): _reshape(str(id), "", ""))
	mode_opt.name = "ModePick"
	mode_opt.tooltip_text = "Finite: a bounded world (an isle, a kingdom, a continent, a whole planet). Patch: a piece of the endless world shaped by these dials, which fades into the ordinary land at its edges. Endless: the ordinary endless world with its dials turned."
	ws.add_child(mode_opt)
	var sizes: Array = []
	for s in WorldSpec.SIZE_ORDER:
		var mi: Array = WorldSpec.SIZES[s].miles
		sizes.append([s, "%s (%s)" % [WorldSpec.SIZES[s].name, "your own size" if s == "custom" else "%d × %d miles" % [mi[0], mi[1]]]])
	size_opt = UIKit.option(sizes, str(spec.get("size", "planet")), func(id): _reshape("", str(id), ""))
	size_opt.name = "SizePick"
	ws.add_child(size_opt)
	miles_row = UIKit.hbox(4)
	var mi0: Array = spec.get("miles", WorldSpec.SIZES.custom.miles)
	var mw := UIKit.spin(WorldSpec.CUSTOM_MIN, WorldSpec.CUSTOM_MAX, int(mi0[0]), Callable())
	var mh := UIKit.spin(WorldSpec.CUSTOM_MIN, WorldSpec.CUSTOM_MAX, int(mi0[1]), Callable())
	var apply_miles := func(_v):
		spec.miles = [int(mw.value), int(mh.value)]
		_reshape("", "custom", "")
	mw.value_changed.connect(apply_miles)
	mh.value_changed.connect(apply_miles)
	miles_row.add_child(UIKit.lbl("Miles", 13))
	miles_row.add_child(mw)
	miles_row.add_child(UIKit.lbl("×", 13))
	miles_row.add_child(mh)
	miles_row.visible = str(spec.get("size", "")) == "custom"
	ws.add_child(miles_row)
	edge_opt = UIKit.option([["ocean", "Edges: open ocean"], ["mountains", "Edges: a wall of mountains"], ["wrap", "Edges: wraps east to west, ice at the poles"]],
		str(spec.get("edge", "wrap")), func(id): _reshape("", "", str(id)))
	edge_opt.name = "EdgePick"
	ws.add_child(edge_opt)
	var srow := UIKit.hbox(4)
	srow.add_child(UIKit.lbl("Seed", 13))
	seed_spin = UIKit.spin(0, 99999, seed_n, func(x):
		seed_n = int(x)
		_reseed(false))
	seed_spin.name = "SeedSpin"
	UIKit.expand(seed_spin)
	srow.add_child(seed_spin)
	ws.add_child(srow)
	var brow := HFlowContainer.new()
	brow.add_theme_constant_override("h_separation", 4)
	brow.add_theme_constant_override("v_separation", 4)
	for b in [["🎲 New seed", func(): _reseed(true), "A whole new world with these dials", "NewSeed"],
			["↻ Climate", func(): _reroll("climate"), "Reroll where it is warm, cold, wet and dry (the land's shape stays)", "RerollClimate"],
			["↻ Rivers", func(): _reroll("rivers"), "Reroll where the rivers spring (zoom in to see them)", "RerollRivers"],
			["↻ Towns", func(): _reroll("towns"), "Reroll which lands hold towns, and the roads between them (zoom in to see them)", "RerollTowns"],
			["Reset dials", _reset, "Every dial back to its default", "ResetDials"]]:
		var bt := UIKit.btn(b[0], b[1], b[2])
		bt.name = b[3]
		brow.add_child(bt)
	ws.add_child(brow)
	start_lbl = UIKit.lbl("", 13, UIKit.MUTED)
	start_lbl.name = "StartLine"
	start_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ws.add_child(start_lbl)
	move_btn = UIKit.btn("📍 Move start", func(): _set_moving(not move_btn.button_pressed), "Then click the map where the party should set out")
	move_btn.toggle_mode = true
	move_btn.name = "MoveStart"
	ws.add_child(move_btn)
	_build_brushes()
	_build_places()
	if not live or live_host:
		sq.build_section(side_box)
	set_tool(tool)
	var ds := UIKit.section(side_box, "Dials" if realm == "" else "Dials of %s" % Realms.name_of(realm), "painter.dials", true)
	if realm != "":
		_build_realm_dials(ds)
		_refresh_shape_controls()
		return
	for id in WorldSpec.DIALS:
		var row: Array = WorldSpec.DIALS[id]
		var key: String = id
		if row[0] is bool:
			var cb := UIKit.check("%s: %s" % [row[3], row[4]], bool(spec.dials.get(key, row[0])), func(on): _dial(key, on))
			cb.name = "Dial_" + key
			cb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			ds.add_child(cb)
			sliders[key] = cb
			continue
		var v := UIKit.vbox(0)
		var lab := UIKit.lbl("", 13)
		v.add_child(lab)
		var sl := HSlider.new()
		sl.name = "Dial_" + key
		sl.min_value = float(row[1])
		sl.max_value = float(row[2])
		sl.step = 1.0 if row[0] is int else 0.05
		sl.value = float(spec.dials.get(key, row[0]))
		sl.tooltip_text = str(row[4]).substr(0, 1).to_upper() + str(row[4]).substr(1)
		sl.custom_minimum_size.y = 28 if UIKit.wants_touch() else 18
		sl.set_meta("label", lab)
		sl.value_changed.connect(func(x):
			_dial_label(key)
			_dial(key, int(x) if row[0] is int else x))
		v.add_child(sl)
		ds.add_child(v)
		sliders[key] = sl
		_dial_label(key)
	_refresh_shape_controls()

## Armory chat 22: the dials of the layer picked (WorldSpec.RDIALS), as sliders in section ds.
func _build_realm_dials(ds: Control) -> void:
	var note := ""
	if Realms.is_under(realm) and not bool(spec.dials.get("underdark", true)):
		note = "The Underdark is switched off on the surface's dials: no way leads down to it."
	elif realm == "feywild" and not bool(spec.dials.get("feywild", true)):
		note = "The Feywild is switched off on the surface's dials: no ring leads to it."
	if note != "":
		var nl := UIKit.lbl(note, 12, Color("#ffb347"))
		nl.name = "RealmOffNote"
		nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ds.add_child(nl)
	for id in WorldSpec.RDIALS[realm]:
		var row: Array = WorldSpec.RDIALS[realm][id]
		var key: String = id
		var v := UIKit.vbox(0)
		var lab := UIKit.lbl("", 13)
		v.add_child(lab)
		var sl := HSlider.new()
		sl.name = "RDial_" + key
		sl.min_value = float(row[1])
		sl.max_value = float(row[2])
		sl.step = 1.0 if row[0] is int else 0.05
		sl.value = float(WorldSpec.rdial_of(spec, realm, key))
		sl.tooltip_text = str(row[4]).substr(0, 1).to_upper() + str(row[4]).substr(1)
		sl.custom_minimum_size.y = 28 if UIKit.wants_touch() else 18
		sl.set_meta("label", lab)
		sl.value_changed.connect(func(x):
			_dial_label(key)
			_rdial(key, int(x) if row[0] is int else x))
		v.add_child(sl)
		ds.add_child(v)
		sliders[key] = sl
		_dial_label(key)
	var rb := UIKit.btn("Reset these dials", _reset, "Every dial of %s back to its default" % Realms.name_of(realm))
	rb.name = "ResetRealmDials"
	ds.add_child(rb)

## Set realm dial `key` of the layer picked.
func _rdial(key: String, v) -> void:
	set_rdial(realm, key, v)
	_rebuild_at = Time.get_ticks_msec() + 250

## Set realm dial `key` of layer `lay` in the spec (kept only while it is off its default).
func set_rdial(lay: String, key: String, v) -> void:
	var rv: Dictionary = spec.get("realm", {}) if spec.get("realm", null) is Dictionary else {}
	var lv: Dictionary = rv.get(lay, {}) if rv.get(lay, null) is Dictionary else {}
	var dv: Dictionary = lv.get("dials", {}) if lv.get("dials", null) is Dictionary else {}
	dv[key] = v
	lv.dials = dv
	rv[lay] = lv
	spec.realm = rv
	spec.realm = WorldSpec.clean_realms(spec.realm)
	if (spec.realm as Dictionary).is_empty():
		spec.erase("realm")

## "Water: 50% (how much of the world is sea)".
func _dial_label(key: String) -> void:
	var sl = sliders.get(key, null)
	if not sl is HSlider:
		return
	var row: Array = WorldSpec.DIALS[key] if realm == "" else WorldSpec.RDIALS[realm][key]
	var val: String = str(int(sl.value)) if row[0] is int else ("%d%%" % roundi(sl.value * 100.0))
	(sl.get_meta("label") as Label).text = "%s: %s" % [row[3], val]

# ================================================================ the land brushes (armory chat 20)

func _build_brushes() -> void:
	tool_btns.clear()
	place_box = null
	var bs := UIKit.section(side_box, "🖌 Land brushes", "painter.brush", true)
	var grid := HFlowContainer.new()
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	var tools: Array = [["", "✋ Look", "No brush: a drag moves the map, a click says what is there"]]
	tools.append_array(LandPaint.tools_for(realm))
	for t in tools:
		var id: String = t[0]
		var b := UIKit.btn(str(t[1]), func(): set_tool(id), str(t[2]))
		b.toggle_mode = true
		b.name = "Tool_" + (id if id != "" else "none")
		grid.add_child(b)
		tool_btns[id] = b
	bs.add_child(grid)
	var bios: Array = []
	if not str(brush.biome) in LandPaint.biomes_for(realm):
		brush.biome = str(LandPaint.biomes_for(realm)[0]) if realm != "" else "forest"
	for b in LandPaint.biomes_for(realm):
		var nm := str(PlanetView.CLASSES[PlanetView.class_id(b)][1])
		bios.append([b, nm.substr(0, 1).to_upper() + nm.substr(1)])
	biome_opt = UIKit.option(bios, str(brush.biome), func(id): brush.biome = str(id))
	biome_opt.name = "BrushBiome"
	biome_opt.tooltip_text = "The land the 🌲 Land brush paints"
	bs.add_child(biome_opt)
	water_opt = UIKit.option(LandPaint.WATER_MODES, str(brush.water), func(id): brush.water = str(id))
	water_opt.name = "BrushWater"
	water_opt.tooltip_text = "What the 🌊 Water brush fills with: the sea, a lake, or dry land"
	bs.add_child(water_opt)
	for s in [["px", "BrushSize", "Size", 4.0, 120.0, 1.0, "How wide the brush is on the screen (zoom out to paint wider)"],
			["soft", "BrushSoft", "Softness", 0.0, 1.0, 0.05, "How gently the brush fades at its edge"],
			["strength", "BrushStrength", "Strength", 0.1, 1.0, 0.05, "How much one stroke does"]]:
		var key: String = s[0]
		var lab := UIKit.lbl("", 13)
		bs.add_child(lab)
		var sl := HSlider.new()
		sl.name = s[1]
		sl.min_value = s[3]
		sl.max_value = s[4]
		sl.step = s[5]
		sl.value = float(brush[key])
		sl.tooltip_text = s[6]
		sl.custom_minimum_size.y = 28 if UIKit.wants_touch() else 18
		var word: String = s[2]
		var show_val := func():
			lab.text = "%s: %s" % [word, ("%d px" % int(sl.value)) if key == "px" else ("%d%%" % roundi(sl.value * 100.0))]
		show_val.call()
		sl.value_changed.connect(func(x):
			brush[key] = x
			show_val.call()
			_brush_text())
		bs.add_child(sl)
	brush_lbl = UIKit.lbl("", 12, UIKit.MUTED)
	brush_lbl.name = "BrushLine"
	brush_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bs.add_child(brush_lbl)
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 4)
	row.add_theme_constant_override("v_separation", 4)
	undo_btn = UIKit.btn("↶ Undo", undo_paint, "Undo the last stroke (Ctrl+Z)")
	undo_btn.name = "UndoButton"
	row.add_child(undo_btn)
	redo_btn = UIKit.btn("↷ Redo", redo_paint, "Redo it (Ctrl+Y)")
	redo_btn.name = "RedoButton"
	row.add_child(redo_btn)
	var cb := UIKit.btn("Clear all paint", clear_paint, "Rub out every brush stroke: the world as the dials make it")
	cb.name = "ClearPaint"
	row.add_child(cb)
	bs.add_child(row)
	set_tool(tool)
	_refresh_undo()

## Pick brush `id` ("" = look).
func set_tool(id: String) -> void:
	if stroke != null:
		_stroke_end()
	place_down = null
	place_pts.clear()
	if id != tool:
		road_a = null
		moving_place = {}
	tool = id
	for k in tool_btns:
		(tool_btns[k] as Button).set_pressed_no_signal(k == id)
	if biome_opt != null:
		biome_opt.visible = id == "biome"
		water_opt.visible = id == "water"
	if id != "" and move_btn != null:
		_set_moving(false)
	_place_options()
	if sq != null:
		sq.stroke = {}
		sq.down = null
		sq.options()
	_brush_text()
	if map != null:
		map.queue_redraw()

## "Brush 0.4 miles across, painting in 100 ft pieces. Drag on the map to paint."
func _brush_text() -> void:
	if brush_lbl == null:
		return
	if tool == "" or tool.begins_with("pl:") or tool.begins_with("sq:"):
		brush_lbl.text = "Pick a brush, then drag on the map to paint. Right-drag (or two fingers) moves the map."
		return
	var radius := float(brush.px) * spp
	var lv := LandPaint.level_for(radius, spp)
	brush_lbl.text = "%s: %s across, painting in %s pieces. Drag on the map; right-drag moves it." % [LandPaint.tool_text(tool),
		_miles_text(radius * 2.0 / WorldSpec.MILE), _miles_text(float(LandPaint.tile_size(lv)) / WorldSpec.MILE)]

func _known_towns() -> Array:
	var out: Array = []
	if feats != null:
		for t in feats.towns.values():
			if t.has("t"):
				out.append(t.t)
	return out

func _stroke_begin(q: Vector2) -> void:
	if tool == "":
		return
	if tool.begins_with("sq:"):
		sq.begin(q)
		map.queue_redraw()
		return
	if tool.begins_with("pl:"):
		_place_begin(q)
		return
	stroke_st = vst()
	stroke_sp = LandPaint.layer_sp(spec, realm)   # (armory chat 22: the layer's stand-in spec; the surface's is spec itself)
	var radius := float(brush.px) * spp
	stroke = LandPaint.begin(stroke_sp, tool, {"radius": radius, "soft": brush.soft, "strength": brush.strength, "biome": brush.biome, "water": brush.water,
		"level": LandPaint.level_for(radius, spp), "layer": realm})
	stroke_pts = [q]
	LandPaint.dab(stroke, stroke_sp, seed_n, stroke_st, q, _known_towns() if realm == "" else [])
	map.queue_redraw()

func _stroke_drag(q: Vector2) -> void:
	if tool.begins_with("sq:"):
		sq.drag(q)
		return
	if place_down != null:
		_place_drag(q)
		return
	if stroke == null:
		return
	if LandPaint.drag(stroke, stroke_sp, seed_n, stroke_st, q, _known_towns() if realm == "" else []) > 0 or stroke.last == q:
		stroke_pts.append(q)
		map.queue_redraw()

func _stroke_end() -> void:
	if tool.begins_with("sq:"):
		sq.finish()
		map.queue_redraw()
		return
	if place_down != null:
		_place_end()
		return
	if stroke == null:
		return
	var rec := LandPaint.finish(stroke, stroke_sp)
	LandPaint.layer_back(spec, stroke.layer, stroke_sp)
	stroke = null
	stroke_pts.clear()
	if rec.is_empty():
		map.queue_redraw()
		return
	history.push(rec)
	_after_paint()

## A whole stroke from code: dabs at view points `pts` with the picked brush, `radius` squares.
func paint_stroke_at(pts: Array, radius: float) -> void:
	if tool == "" or pts.is_empty():
		return
	var keep: float = brush.px
	brush.px = radius / spp
	_stroke_begin(pts[0])
	for i in range(1, pts.size()):
		_stroke_drag(pts[i])
	_stroke_end()
	brush.px = keep

## The world after the paint changed: draw it again, and look again at what it did to towns and roads.
func _after_paint() -> void:
	_rebuild()
	_refresh_flags()
	_refresh_undo()

func _refresh_undo() -> void:
	if undo_btn != null:
		undo_btn.disabled = not history.can_undo()
		redo_btn.disabled = not history.can_redo()

func _refresh_flags() -> void:
	if realm == "":
		flags = LandPaint.flags(st) if LandPaint.has_paint(spec) or spec.get("paint", null) is Dictionary else []
		flags.append_array(PlacePaint.flags(st))   # (armory chat 21: the places)
	else:
		flags = PlacePaint.flags(vst())   # (armory chat 22: the places of the layer picked)
	flags.append_array(DetailPaint.flags(vst_detail()))   # (armory chat 23: square edits whose ground changed)
	# Armory chat 22: the far ends of crossings (every layer), and the danger bands below (on those layers).
	for f in PlacePaint.cross_flags(st):
		if str(f.kind) != "band" or Realms.is_under(realm):
			flags.append(f)
	if warn_btn != null:
		warn_btn.visible = not flags.is_empty()
		warn_btn.text = "⚠ %d" % flags.size()
		warn_btn.tooltip_text = "\n".join(flags.slice(0, 8).map(func(f): return str(f.why)))
	if map != null:
		map.queue_redraw()

func undo_paint() -> void:
	if stroke != null:
		_stroke_end()
	if history.can_undo() and str(history.done[-1].get("tool", "")) == "detail":
		history.undo(spec)
		_after_detail(true)
		status_lbl.text = "Undone."
		return
	if history.undo(spec):
		_after_paint()
		status_lbl.text = "Undone."

func redo_paint() -> void:
	if history.can_redo() and str(history.undone[-1].get("tool", "")) == "detail":
		history.redo(spec)
		_after_detail(true)
		status_lbl.text = "Redone."
		return
	if history.redo(spec):
		_after_paint()
		status_lbl.text = "Redone."

func clear_paint() -> void:
	var h := LandPaint.layer_sp(spec, realm)
	if not h.get("paint", null) is Dictionary:
		status_lbl.text = "Nothing is painted."
		return
	var rec := LandPaint.whole(h, {})
	LandPaint.put(rec, h, "new")
	LandPaint.layer_back(spec, realm, h)
	if realm != "":
		rec.layer = realm
	history.push(rec)
	_after_paint()
	status_lbl.text = "Every stroke rubbed out (↶ Undo brings them back)."

## The ⚠ list: every warning; picking one shows it and offers what to do.
func _warn_menu() -> void:
	if flags.is_empty():
		return
	var items: Array = []
	for i in flags.size():
		items.append([i, ("⚠ " if bool(flags[i].serious) else "· ") + str(flags[i].why)])
	UIKit.popup_choice(self, "What the paint did", items, func(i):
		if int(i) < flags.size():
			var f: Dictionary = flags[int(i)]
			centre = Vector2(f.at) - origin()
			spp = minf(spp, PlanetView.FEATURE_SPP * 0.5)
			_view_changed()
			_flag_menu(f))

## What to do about warning f: give the town its land back, or leave it as it is.
func _flag_menu(f: Dictionary) -> void:
	if str(f.kind) == "detail":
		# Armory chat 23: square edits whose ground changed (poll: kept, and flagged).
		var lay := str(f.get("layer", ""))
		UIKit.popup_choice(self, str(f.why), [["fix", "Take my edits here away"], ["leave", "Leave them as they are"]], func(id):
			var before := DetailPaint.snapshot(spec, lay)
			if str(id) == "fix":
				DetailPaint.drop_block(spec, lay, str(f.bk))
			else:
				DetailPaint.wave_block(spec, lay, str(f.bk))
			var rec := DetailPaint.undo_rec(spec, lay, before)
			if not rec.is_empty():
				history.push(rec)
			_after_detail(true)
			status_lbl.text = "Your edits there are gone." if str(id) == "fix" else "Your edits there are left as they are.")
		return
	if str(f.kind) == "band":
		UIKit.popup_choice(self, str(f.why), [["ok", "Fine (lower the Upper Underdark's dials or raise the Lower's to clear it)"]], func(_id): pass)
		return
	if str(f.kind) == "place":
		var lay := str(f.get("layer", ""))
		var h := LandPaint.layer_sp(spec, lay)
		UIKit.popup_choice(self, str(f.why), [["remove", "Remove it"], ["leave", "Leave it as it is"]], func(id):
			if str(id) == "remove":
				_place_change(PlacePaint.with_removed(h, str(f.id)), "%s removed." % str(f.name), lay)
			else:
				_place_change(PlacePaint.with_field(h, str(f.id), "ok", true), "%s is left as it is." % str(f.name), lay))
		return
	UIKit.popup_choice(self, str(f.why), [["fix", "Give it its land back (rub out the paint round it)"], ["leave", "Leave it as it is"]], func(id):
		if str(id) == "fix":
			fix_flag(f)
		else:
			wave_flag(f))

## Rub out the paint round warning f's town (or road), back to generated there.
func fix_flag(f: Dictionary) -> void:
	var radius := 400.0
	if str(f.kind) == "road":
		radius = maxf(400.0, (Vector2(f.t) - Vector2(f.b)).length() * MapStream.CHUNK * 0.5 + 200.0)
	var s := LandPaint.begin(spec, "erase", {"radius": radius, "soft": 0.0, "strength": 1.0})
	LandPaint.dab(s, spec, seed_n, st, Vector2(f.at) - origin())
	history.push(LandPaint.finish(s, spec))
	_after_paint()
	status_lbl.text = "Rubbed out the paint round %s." % str(f.name)

## Leave warning f's town as it is: the badge goes (undo brings it back).
func wave_flag(f: Dictionary) -> void:
	var probe := spec.duplicate(true)
	LandPaint.wave(probe, f.t)
	var rec := LandPaint.whole(spec, probe.get("paint", {}))
	LandPaint.put(rec, spec, "new")
	history.push(rec)
	_after_paint()
	status_lbl.text = "%s is left as it is." % str(f.name)

func _unhandled_input(e: InputEvent) -> void:
	if not is_visible_in_tree() or not e is InputEventKey or not (e as InputEventKey).pressed:
		return
	var k := e as InputEventKey
	if k.ctrl_pressed and k.keycode == KEY_Z:
		if k.shift_pressed:
			redo_paint()
		else:
			undo_paint()
		get_viewport().set_input_as_handled()
	elif k.ctrl_pressed and k.keycode == KEY_Y:
		redo_paint()
		get_viewport().set_input_as_handled()
	elif k.keycode == KEY_ESCAPE and not moving_place.is_empty():
		moving_place = {}
		_place_options()
	elif k.keycode == KEY_ESCAPE and road_a != null:
		road_a = null
		_place_options()
		map.queue_redraw()
	elif k.keycode == KEY_ESCAPE and tool != "":
		set_tool("")
		get_viewport().set_input_as_handled()

func _refresh_shape_controls() -> void:
	if size_opt == null:
		return
	var mode := str(spec.get("mode", "finite"))
	size_opt.visible = mode != "endless"
	edge_opt.visible = mode == "finite"
	miles_row.visible = mode != "endless" and str(spec.get("size", "")) == "custom"
	move_btn.visible = mode != "endless"
	if move_btn.visible == false:
		_set_moving(false)
	if live:
		# The running world keeps its shape, seed and start: only the paint, places and dials ahead of the party change.
		for c in [mode_opt, size_opt, edge_opt, miles_row, move_btn, seed_spin.get_parent()]:
			c.visible = false
		for nm in ["NewSeed", "RerollClimate", "RerollRivers", "RerollTowns", "ResetDials"]:
			var b := side_box.find_child(nm, true, false)
			if b != null:
				b.visible = false

# ================================================================ changing the world

## Show world w ({"name", "seed", "spec"}); `as_saved`: it came from a file (its start stays where it is).
func load_world(w: Dictionary, as_saved: bool) -> void:
	world_name = str(w.get("name", ""))
	seed_n = int(w.get("seed", 7))
	spec = WorldSpec.clean(w.get("spec", {}))
	if spec.is_empty():
		spec = WorldSpec.make("finite", "planet")
	dm_start = as_saved and bool(spec.get("fixed", false))
	if live:
		dm_start = spec.get("origin", null) is Array   # (the running world keeps its start)
	saved_once = as_saved
	if name_box != null:
		name_box.text = world_name
	history.clear()
	stroke = null
	stroke_pts.clear()
	_prepare(false)
	_build_side()
	_rebuild()
	_refresh_flags()
	fit_view()

## Pick the start again unless the DM placed it (or `force`): then the spec is fixed, so an adventure in it sets out
## exactly where the painter shows.
func _prepare(force: bool) -> void:
	if not str(spec.get("mode", "")) in ["finite", "patch"]:
		spec = WorldSpec.prepare(spec, seed_n)
		return
	if dm_start and not force and spec.get("origin", null) is Array:
		spec.fixed = true
		return
	spec.erase("fixed")
	spec.erase("origin")
	spec.erase("start")
	spec.erase("nseed")
	spec = WorldSpec.prepare(spec, seed_n)
	spec.fixed = true
	dm_start = false

func _reshape(mode: String, size: String, edge: String) -> void:
	var m := mode if mode != "" else str(spec.get("mode", "finite"))
	var s := size if size != "" else str(spec.get("size", "planet"))
	var e := edge if edge != "" else (str(WorldSpec.SIZES[s].edge) if size != "" else str(spec.get("edge", "ocean")))
	var keep := spec.duplicate(true)
	spec = WorldSpec.make(m, s, e, keep.get("dials", {}), keep.get("miles", []))
	for k in ["peoples", "salt", "seats", "paint", "realm", "detail"]:
		if keep.has(k):
			spec[k] = keep[k]
	spec = WorldSpec.clean(spec)
	dm_start = false
	_prepare(true)
	if size_opt != null:
		size_opt.select(size_opt.get_item_index(WorldSpec.SIZE_ORDER.find(str(spec.size))))
		for i in edge_opt.item_count:
			if str(edge_opt.get_item_metadata(i)) == str(spec.edge):
				edge_opt.select(i)
	_refresh_shape_controls()
	_rebuild()
	fit_view()

func _dial(key: String, v) -> void:
	spec.dials[key] = v
	_rebuild_at = Time.get_ticks_msec() + 250   # (waits for the slider to settle)

func _reseed(new_seed: bool) -> void:
	if new_seed:
		seed_n = randi() % 100000
		if seed_spin != null:
			seed_spin.set_value_no_signal(seed_n)
	dm_start = false
	_prepare(true)
	_rebuild()

func _reroll(which: String) -> void:
	var s: Dictionary = spec.get("salt", {})
	s[which] = 1 + randi() % 999999
	spec.salt = s
	if which == "climate" and not dm_start:
		_prepare(true)
	_rebuild()
	status_lbl.text = {"climate": "New climate.", "rivers": "New rivers: zoom in to the Land zoom to see them.", "towns": "New towns and roads: zoom in to the Land zoom to see them."}[which]

func _reset() -> void:
	if realm != "":
		# (Armory chat 22: the layer picked: its own dials back to their defaults; its paint stays.)
		var rv = spec.get("realm", {})
		if rv is Dictionary and rv.get(realm, null) is Dictionary:
			rv[realm].erase("dials")
			spec.realm = WorldSpec.clean_realms(rv)
			if (spec.realm as Dictionary).is_empty():
				spec.erase("realm")
		_build_side()
		_rebuild()
		return
	for id in WorldSpec.DIALS:
		spec.dials[id] = WorldSpec.DIALS[id][0]
	spec.erase("salt")
	dm_start = false
	_prepare(true)
	_build_side()
	_rebuild()

## Start drawing the world again (the dials moved, or the world changed).
func _rebuild() -> void:
	_rebuild_at = -1
	# A dial change may have put the start in the sea: pick it again then (unless the DM placed it).
	if str(spec.get("mode", "")) in ["finite", "patch"] and spec.get("start", null) is Array:
		var chk := WorldSpec.move_start(spec, seed_n, Vector2i(int(spec.start[0]), int(spec.start[1])))
		if not chk.ok and not dm_start:
			_prepare(true)
	st = WorldSpec.probe_stream(spec, seed_n)
	var area := PlanetView.world_area(st)
	var sz := PlanetView.fit_size(area, MAX_PX)
	base_job = PlanetView.Job.new(vst(), area, sz.x, sz.y)
	base_tex = null
	base_aux = null
	detail_job = null
	detail_tex = null
	detail_aux = null
	detail_shown = null
	detail_next = 0
	feats = PlanetView.Features.new(vst())
	_feat_key = ""
	_view_key = ""
	_sync_detail()
	if sq != null:
		sq.clear()
	_update_start_text()
	if map != null:
		map.queue_redraw()

func _update_start_text() -> void:
	if start_lbl == null:
		return
	if not str(spec.get("mode", "")) in ["finite", "patch"]:
		start_lbl.text = "The endless world: the party sets out at its middle, and the land goes on forever."
		return
	var wh := WorldSpec.size_sq(spec)
	var s: Array = spec.get("start", [0, 0])
	start_lbl.text = "Start: %d miles from the west edge, %d from the north (%s)." % [roundi(float(s[0]) / WorldSpec.MILE), roundi(float(s[1]) / WorldSpec.MILE),
		"placed by you" if dm_start else "picked for mild, dry land"]
	if wh.x > 0 and dm_start:
		var chk := WorldSpec.move_start(spec, seed_n, Vector2i(int(s[0]), int(s[1])))
		if str(chk.get("warn", "")) != "":
			start_lbl.text += " " + str(chk.warn)

func _set_moving(on: bool) -> void:
	if on and tool != "":
		set_tool("")   # (armory chat 20: the next click places the start, not paint)
	if move_btn != null:
		move_btn.set_pressed_no_signal(on)
	if on and status_lbl != null:
		status_lbl.text = "Click the map where the party should set out."

## Move the start to view point q (planet-local); saves the world at once if it has been saved before.
func move_start_to(q: Vector2) -> bool:
	var res := WorldSpec.move_start(spec, seed_n, Vector2i(q.round()))
	if not res.ok:
		status_lbl.text = "Can't start there: " + str(res.why)
		return false
	spec = res.spec
	dm_start = true
	_set_moving(false)
	_rebuild()
	var msg := "Start moved." + ((" " + str(res.warn)) if str(res.get("warn", "")) != "" else "")
	if saved_once and world_name != "":
		if WorldSpec.save_world(world_name, seed_n, spec):
			msg += " Saved."
	status_lbl.text = msg
	return true

# ================================================================ saving, opening, using

func _name_now() -> String:
	var nm := name_box.text.strip_edges()
	if nm == "":
		nm = "World %d" % seed_n
		name_box.text = nm
	return nm

func _save() -> bool:
	var nm := _name_now()
	if nm.validate_filename() != nm:
		status_lbl.text = "A world's name can't hold / \\ : * ? \" < > |."
		return false
	if not WorldSpec.save_world(nm, seed_n, spec):
		status_lbl.text = "Couldn't save the world."
		return false
	world_name = nm
	saved_once = true
	status_lbl.text = "Saved \"%s\"." % nm
	return true

func _open_menu() -> void:
	var items: Array = []
	for w in WorldSpec.list_worlds():
		items.append([str(w.name), "%s (%s)" % [str(w.name), _kind_text(w.spec)]])
	if items.is_empty():
		status_lbl.text = "No saved worlds yet: 💾 Save keeps this one."
		return
	UIKit.popup_choice(self, "Saved worlds", items, func(nm):
		var w := WorldSpec.load_world(str(nm))
		if not w.is_empty():
			load_world(w, true))

static func _kind_text(sp: Dictionary) -> String:
	match str(sp.get("mode", "")):
		"finite":
			return str(WorldSpec.SIZES.get(str(sp.get("size", "")), {}).get("name", "World"))
		"patch":
			return "painted patch"
	return "endless"

func current_world() -> Dictionary:
	return {"name": world_name, "seed": seed_n, "spec": spec.duplicate(true)}

func _use() -> void:
	if live:
		use_world.emit(current_world())   # (nothing is saved to the library: the game keeps the world)
		return
	if not _save():
		return
	use_world.emit(current_world())

# ---- sharing (armory chat 24: WorldShare)

func _share_menu() -> void:
	var items: Array = [["file_out", "📤 Export to a file…"], ["text_out", "📋 Copy as one line of text"]]
	if not live:
		items.append_array([["file_in", "📥 Import from a file…"], ["text_in", "📥 Import pasted text"]])
	UIKit.popup_choice(self, "Share a world", items, func(id): share_do(str(id)))

func share_do(what: String) -> void:
	match what:
		"file_out":
			var fd := FileDialog.new()
			fd.file_mode = FileDialog.FILE_MODE_SAVE_FILE
			fd.access = FileDialog.ACCESS_FILESYSTEM
			fd.use_native_dialog = true
			fd.filters = PackedStringArray(["*.%s ; Dicehollow world" % WorldShare.EXT])
			fd.current_file = "%s.%s" % [WorldShare.clean_name(_name_now()), WorldShare.EXT]
			fd.file_selected.connect(func(path):
				export_to(str(path))
				fd.queue_free())
			fd.canceled.connect(fd.queue_free)
			add_child(fd)
			fd.popup_centered_ratio(0.6)
		"text_out":
			var t := WorldShare.pack_text(_name_now(), seed_n, spec)
			DisplayServer.clipboard_set(t)
			status_lbl.text = "Copied the world as one line (%d KB): paste it into a message. Your friend uses 📤 Share → Import pasted text." % maxi(1, t.length() / 1024)
		"file_in":
			var fd2 := FileDialog.new()
			fd2.file_mode = FileDialog.FILE_MODE_OPEN_FILE
			fd2.access = FileDialog.ACCESS_FILESYSTEM
			fd2.use_native_dialog = true
			fd2.filters = PackedStringArray(["*.%s ; Dicehollow world" % WorldShare.EXT, "*.json ; World file"])
			fd2.file_selected.connect(func(path):
				import_text(FileAccess.get_file_as_string(str(path)), str(path).get_file().get_basename())
				fd2.queue_free())
			fd2.canceled.connect(fd2.queue_free)
			add_child(fd2)
			fd2.popup_centered_ratio(0.6)
		"text_in":
			import_text(DisplayServer.clipboard_get(), "")

## Write the world to `path` (a .dhworld file); the status line says how it went.
func export_to(path: String) -> bool:
	var why := WorldShare.export_file({"name": _name_now(), "seed": seed_n, "spec": spec}, path)
	status_lbl.text = ("Exported to %s." % path.get_file()) if why == "" else why
	return why == ""

## Bring a world in from text (a file's, or the clipboard's): saved under a free name in the library and opened.
func import_text(text: String, want: String) -> bool:
	var r := WorldShare.import_text(text, want)
	if not r.ok:
		status_lbl.text = str(r.why)
		return false
	load_world(r.world, true)
	status_lbl.text = "Imported \"%s\" into your saved worlds." % str(r.name)
	return true

func _set_out() -> void:
	if not _save():
		return
	chosen = world_name
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")

func _back() -> void:
	closed.emit()
	if not pick_mode:
		get_tree().change_scene_to_file("res://scenes/main_menu.tscn")

# ================================================================ the layers (armory chat 22)

## The stream the layer picked answers for: the world's (the surface), or a view of it in a realm.
func vst() -> Dictionary:
	return st if realm == "" else Realms.view(st, realm)

## Paint layer `id` ("" the surface, "underdark", "deep", "feywild"): its dials, brushes and places, and its picture.
func set_realm(id: String) -> void:
	if not WorldSpec.LAYERS.any(func(e): return e[0] == id):
		id = ""
	if stroke != null:
		_stroke_end()
	moving_place = {}
	set_tool("")
	realm = id
	if realm_opt != null:
		for i in realm_opt.item_count:
			if str(realm_opt.get_item_metadata(i)) == id:
				realm_opt.select(i)
	if not str(popt.gate) in PlacePaint.LAYER_GATES.get(id, []):
		popt.gate = str(PlacePaint.LAYER_GATES.get(id, ["down"])[0])
	popt.people = ""
	_build_side()
	_rebuild()
	_refresh_flags()
	if status_lbl != null:
		status_lbl.text = {"": "Painting the surface.", "underdark": "Painting the Upper Underdark: its own caves, cities and stairs.",
			"deep": "Painting the Lower Underdark: hotter, darker and deadlier.",
			"feywild": "Painting the Feywild: it mirrors the surface wherever you leave it unpainted."}.get(id, "")

# ================================================================ the view

func origin() -> Vector2:
	var o = spec.get("origin", null)
	return Vector2(int(o[0]), int(o[1])) if o is Array and str(spec.get("mode", "")) in ["finite", "patch"] else Vector2.ZERO

func to_screen(q: Vector2) -> Vector2:
	return (q - centre) / spp + map.size * 0.5

func to_view(screen: Vector2) -> Vector2:
	return (screen - map.size * 0.5) * spp + centre

func world_rect_screen(r: Rect2) -> Rect2:
	var a := to_screen(r.position - origin())
	return Rect2(a, r.size / spp)

## The whole world on screen.
func fit_view() -> void:
	if base_job == null or map == null:
		return
	var a: Rect2 = base_job.area
	centre = a.get_center() - origin()
	var ms := map.size if map.size.x > 10 else Vector2(800, 500)
	spp = maxf(a.size.x / ms.x, a.size.y / ms.y) * 1.04
	_view_changed()

func zoom_by(f: float, at = null) -> void:
	var before = to_view(at) if at != null else null
	var maxs := 1e9
	if base_job != null:
		maxs = maxf(base_job.area.size.x, base_job.area.size.y) / 100.0
	spp = clampf(spp * f, SquareEditor.MIN_SPP, maxs)   # (armory chat 23: down to single squares)
	if before != null:
		centre += before - to_view(at)
	_view_changed()

func _view_changed() -> void:
	_detail_at = Time.get_ticks_msec() + 220
	_brush_text()
	if map != null:
		map.queue_redraw()

func view_area_world() -> Rect2:
	return Rect2(to_view(Vector2.ZERO) + origin(), map.size * spp)

func _process(_dt: float) -> void:
	if not _built or base_job == null:
		return
	if _rebuild_at > 0 and Time.get_ticks_msec() >= _rebuild_at:
		_rebuild()
	# Armory chat 23: the Squares zoom builds what is on screen, chunk by chunk.
	if sq != null and sq.active():
		sq.process()
	if not base_job.done():
		base_job.step(25)
		if base_job.done():
			PlanetView.finish_look(base_job)
			base_aux = ImageTexture.create_from_image(PlanetView.aux_image(base_job))
		_refresh_textures()
		if base_job.done():
			_shares = PlanetView.shares(base_job)
			share_lbl.text = PlanetView.shares_text(_shares)
			status_lbl.text = "Drawn in %.1f s (%d × %d)." % [float(base_job.ms) / 1000.0, base_job.w, base_job.h]
		return
	# Zoomed in past the whole-world picture: draw what is on screen in more detail once the view settles.
	# The screen shows more than the whole-world picture holds (zoomed in, or a big screen): draw what is on screen
	# again once the view settles, quickly first and then sharper (about a sample for every screen pixel or two).
	var base_spp: float = maxf(base_job.area.size.x / base_job.w, base_job.area.size.y / base_job.h)
	if _detail_at > 0 and Time.get_ticks_msec() >= _detail_at:
		_detail_at = -1
		var va := view_area_world().intersection(base_job.area.grow(base_job.area.size.x * 0.02))
		if va.size.x > 1 and va.size.y > 1 and spp < base_spp * 0.77:
			var longest := maxf(va.size.x, va.size.y)
			var want := clampi(int(longest / spp / 1.25), 64, SHARP_PX)   # texels the screen could use across it
			var have := longest / base_spp                                 # ...and what the world picture has
			if want > have * 1.3:
				var first := mini(DETAIL_PX, want)
				if first <= have * 1.2:
					first = want
				detail_next = want if want > first * 1.3 else 0
				var sz := PlanetView.fit_size(va, first)
				detail_job = PlanetView.Job.new(vst(), va, sz.x, sz.y)
	if detail_job != null and not detail_job.done():
		detail_job.step(25)
		if detail_job.done():
			PlanetView.finish_look(detail_job)
			detail_shown = detail_job
			detail_area = detail_job.area
			detail_tex = ImageTexture.create_from_image(PlanetView.image(detail_job, layer))
			detail_aux = ImageTexture.create_from_image(PlanetView.aux_image(detail_job))
			map.queue_redraw()
			if detail_next > 0:
				var sz2 := PlanetView.fit_size(detail_job.area, detail_next)
				detail_next = 0
				detail_job = PlanetView.Job.new(vst(), detail_job.area, sz2.x, sz2.y)
		# (the sharper pass of a view already shown shares the frames with its towns and names)
		if detail_shown == null or detail_shown.area != detail_job.area:
			return
	# Towns, roads, rivers and names for what is on screen, from the Land zoom in, a piece each frame.
	if feats != null and spp <= PlanetView.FEATURE_SPP:
		var va := view_area_world()
		var fk := "%d,%d,%d,%d,%d" % [roundi(va.position.x / 400.0), roundi(va.position.y / 400.0), roundi(va.size.x / 400.0), roundi(va.size.y / 400.0), int(spp <= PlanetView.NEAR_SPP)]
		if fk != _feat_key:
			_feat_key = fk
			feats.want(va.grow(maxf(va.size.x, va.size.y) * 0.1), spp, ["towns", "roads", "rivers", "names"] + (["gates"] if realm != "" else []))
			if feats.cut:
				status_lbl.text = "Showing towns and names round the middle of the view: zoom in to see them all."
		if feats.busy():
			feats.step(12)
			map.queue_redraw()
			if not feats.busy():
				status_lbl.text = "%d towns, %d roads, %d rivers worked out so far%s." % [feats.towns.size(), feats.roads.size(), feats.rivers.size(),
					"" if spp <= PlanetView.NEAR_SPP else " (zoom in closer for roads and rivers)"]

func _refresh_textures() -> void:
	if base_job != null and base_job.next_row > 0:
		base_tex = ImageTexture.create_from_image(PlanetView.image(base_job, layer))
	if detail_shown != null:
		detail_tex = ImageTexture.create_from_image(PlanetView.image(detail_shown, layer))
	if map != null:
		map.queue_redraw()

## The canvas items the world is drawn on with the look shader, behind the map's own drawing (towns, names, marks).
func _make_look() -> void:
	for k in 3:
		var ci := RenderingServer.canvas_item_create()
		RenderingServer.canvas_item_set_parent(ci, map.get_canvas_item())
		RenderingServer.canvas_item_set_draw_behind_parent(ci, true)
		if k > 0:
			var m := ShaderMaterial.new()
			m.shader = LOOK_SHADER
			RenderingServer.canvas_item_set_material(ci, m.get_rid())
			_look_mat.append(m)
		_look_ci.append(ci)

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for ci in _look_ci:
			RenderingServer.free_rid(ci)
		_look_ci.clear()

## Draw one picture of the world (the whole world's, or the detail of the view) through the look shader.
func _draw_look(k: int, tex: ImageTexture, aux: ImageTexture, area: Rect2) -> void:
	var ci: RID = _look_ci[k + 1]
	RenderingServer.canvas_item_clear(ci)
	if tex == null or area.size.x <= 0.0:
		return
	var m: ShaderMaterial = _look_mat[k]
	# World positions from a reference point near the view, so the shader's numbers stay small (float precision).
	var ref := (centre + origin()).snapped(Vector2.ONE * 65536.0)
	m.set_shader_parameter("col_tex", tex)
	m.set_shader_parameter("has_aux", aux != null)
	if aux != null:
		m.set_shader_parameter("aux_near", aux)
		m.set_shader_parameter("aux_lin", aux)
	m.set_shader_parameter("tex_px", Vector2(tex.get_width(), tex.get_height()))
	m.set_shader_parameter("world", Vector4(area.position.x - ref.x, area.position.y - ref.y, area.size.x, area.size.y))
	m.set_shader_parameter("spp", spp)
	m.set_shader_parameter("mode", 0 if layer == "biome" else 1)
	RenderingServer.canvas_item_add_texture_rect(ci, world_rect_screen(area), tex.get_rid())

func _draw_map() -> void:
	var sz := map.size
	RenderingServer.canvas_item_clear(_look_ci[0])
	RenderingServer.canvas_item_add_rect(_look_ci[0], Rect2(Vector2.ZERO, sz), Color("#0b0910"))
	if base_job == null:
		_draw_look(0, null, null, Rect2())
		_draw_look(1, null, null, Rect2())
		return
	_draw_look(0, base_tex, base_aux, base_job.area)
	_draw_look(1, detail_tex, detail_aux, detail_area)
	var font := map.get_theme_default_font()
	var o := origin()
	# Armory chat 23: the Squares zoom, the world square by square with the DM's edits.
	var sq_on := sq != null and sq.active()
	if sq_on:
		sq.draw(font)
	# A finite world's edge.
	var b := WorldSpec.bounds(st)
	if b.size != Vector2i.ZERO:
		map.draw_rect(world_rect_screen(Rect2(b)), Color(UIKit.GOLD_SOFT, 0.6), false, 1.0)
	# The Land zoom: rivers, roads, towns, names.
	if spp <= PlanetView.FEATURE_SPP and feats != null and not sq_on:
		var vw := view_area_world().grow(200.0)
		if show.rivers and spp <= PlanetView.NEAR_SPP:
			for pts in feats.rivers.values():
				if vw.has_point(pts[0]) or vw.has_point(pts[pts.size() - 1]):
					map.draw_polyline(_screen_pts(pts, o), Color("#6fb0e8"), maxf(1.0, 3.0 / spp), true)
		if show.roads and spp <= PlanetView.NEAR_SPP:
			for pts in feats.roads.values():
				map.draw_polyline(_screen_pts(pts, o), Color("#c9a46a"), maxf(1.0, 2.5 / spp), true)
		if show.towns:
			for t in feats.towns.values():
				if not vw.has_point(Vector2(float(t.x), float(t.y))):
					continue
				var p := to_screen(Vector2(float(t.x), float(t.y)) - o)
				var r := 5.0 if str(t.get("size", "")) == "city" else 3.5
				map.draw_circle(p, r + 1.5, Color.BLACK)
				map.draw_circle(p, r, Color("#e8c37a"))
				if spp <= PlanetView.FEATURE_SPP * 0.5:
					_label(font, p + Vector2(7, 4), str(t.name), Color("#ffe1a0"), 12)
		if show.names:
			var used: Array = []
			for nm in feats.names.values():
				var p2 := to_screen(Vector2(float(nm.x), float(nm.y)) - o)
				var tw := font.get_string_size(str(nm.name), HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
				var box := Rect2(p2 - Vector2(tw * 0.5 + 4, 13), Vector2(tw + 8, 20))
				if box.position.x > sz.x or box.end.x < 0 or box.position.y > sz.y or box.end.y < 0 or used.any(func(u): return box.intersects(u)):
					continue
				used.append(box)
				_label(font, p2 - Vector2(tw * 0.5, -4), str(nm.name), Color("#cfe8c8", 0.85), 13)
	# Where the party sets out: always world cell ANCHOR.
	if str(spec.get("mode", "")) in ["finite", "patch", "endless"]:
		var sp := to_screen(Vector2(WorldSpec.ANCHOR) - o)
		map.draw_circle(sp, 8.0, Color.BLACK)
		map.draw_circle(sp, 6.0, Color("#5cc892"))
		map.draw_arc(sp, 11.0, 0, TAU, 24, Color(1, 1, 1, 0.8), 1.5)
		_label(font, sp + Vector2(12, 5), "Start", Color("#a6f0c6"), 13)
	if move_btn != null and move_btn.button_pressed and hover != null:
		var hp := to_screen(hover)
		map.draw_arc(hp, 9.0, 0, TAU, 20, Color("#5cc892"), 2.0)
	_draw_paint(font, o)
	# Scale: how many miles across the screen.
	var miles := sz.x * spp / WorldSpec.MILE
	_label(font, Vector2(8, sz.y - 8), "%s across  ·  %s" % [_miles_text(miles), _zoom_word()], Color(1, 1, 1, 0.7), 12)
	if base_job != null and not base_job.done():
		_label(font, Vector2(8, 18), "Drawing the world… %d%%" % roundi(100.0 * base_job.next_row / maxf(1.0, base_job.h)), UIKit.GOLD, 13)

## The land brushes on the map: painted tiles (Paint ticked), the stroke being drawn, the brush, ⚠ badges.
func _draw_paint(font: Font, o: Vector2) -> void:
	var lsp := LandPaint.layer_sp(spec, realm)
	if show_paint and lsp.get("paint", null) is Dictionary:
		var va := Rect2(to_view(Vector2.ZERO), map.size * spp)
		for e in LandPaint.tiles_in(lsp, va, 3000):
			var r := Rect2(to_screen(e[0].position), (e[0] as Rect2).size / spp)
			var t: Dictionary = e[1]
			var col := Color(1, 1, 1, 0.10)
			if t.has("b"):
				col = Color(PlanetView.CLASSES[PlanetView.class_id(str(t.b))][2], 0.35)
			elif float(t.get("w", 0)) > 0.0 or float(t.get("l", 0)) > 0.0:
				col = Color("#6fb0e8", 0.25)
			elif float(t.get("h", 0)) != 0.0:
				col = Color("#c9a46a", 0.22)
			elif float(t.get("g", 0)) != 0.0:
				col = Color("#b48cff", 0.25) if float(t.g) > 0.0 else Color("#101020", 0.35)
			map.draw_rect(r, col)
			if r.size.x >= 6.0:
				map.draw_rect(r, Color(UIKit.GOLD_SOFT, 0.35), false, 1.0)
	if not stroke_pts.is_empty() and stroke != null:
		var rr: float = stroke.radius / spp
		for q in stroke_pts:
			map.draw_circle(to_screen(q), rr, Color(1.0, 0.85, 0.5, 0.10))
	_draw_places(font, o)
	if tool != "" and not tool.begins_with("pl:") and not tool.begins_with("sq:") and hover != null:
		map.draw_arc(to_screen(hover), float(brush.px), 0, TAU, 40, Color(1, 1, 1, 0.85), 1.5)
		map.draw_arc(to_screen(hover), float(brush.px) * (1.0 - float(brush.soft)), 0, TAU, 40, Color(1, 1, 1, 0.35), 1.0)
	_badges.clear()
	for f in flags:
		var p := to_screen(Vector2(f.at) - o)
		if p.x < -20 or p.y < -20 or p.x > map.size.x + 20 or p.y > map.size.y + 20:
			continue
		var col2 := Color("#ff6b5a") if bool(f.serious) else Color("#ffb347")
		var tri := PackedVector2Array([p + Vector2(0, -11), p + Vector2(10, 7), p + Vector2(-10, 7)])
		map.draw_colored_polygon(tri, Color.BLACK)
		map.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -8), p + Vector2(7.5, 5), p + Vector2(-7.5, 5)]), col2)
		_label(font, p + Vector2(-2.5, 4), "!", Color.BLACK, 11)
		_badges.append([p, f])

func _screen_pts(pts: PackedVector2Array, o: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in pts:
		out.append(to_screen(p - o))
	return out

static func _miles_text(m: float) -> String:
	if m >= 10.0:
		return "%d miles" % roundi(m)
	if m >= 1.0:
		return "%.1f miles" % m
	return "%d ft" % roundi(m * 5280.0)

## "Planet zoom" / "Land zoom" (PlanetView.FEATURE_SPP).
func _zoom_word() -> String:
	if spp <= SquareEditor.SQ_SPP:
		return "Squares zoom: edit single squares (🔍 Squares)"
	return "Land zoom: towns, roads, rivers, names" if spp <= PlanetView.FEATURE_SPP else "zoom in for towns and names"

func _label(font: Font, at: Vector2, text: String, col: Color, fsize := 13) -> void:
	map.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, 4, Color(0, 0, 0, 0.85))
	map.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, col)

## What is at view point q: "Forest · 312 miles from the start · danger 9".
func info_at(q: Vector2) -> String:
	if sq != null and sq.active():
		var si := sq.info_at(q)
		if si != "":
			return si
	var wp := q + origin()
	var s := PackedByteArray()
	if detail_shown != null and detail_area.has_point(wp):
		s = PlanetView.at(detail_shown, wp)
	if s.is_empty() and base_job != null:
		s = PlanetView.at(base_job, wp)
	if s.is_empty():
		return ""
	var kind := PlanetView.class_name_of(int(s[0]))
	if int(s[0]) == 14:
		return "Past the edge of the world."
	var d := wp.distance_to(Vector2(WorldSpec.ANCHOR)) / WorldSpec.MILE
	return "%s  ·  %s from the start  ·  danger %d" % [kind.substr(0, 1).to_upper() + kind.substr(1), _miles_text(d), int(s[4])]

# ================================================================ places & routes (armory chat 21: PlacePaint)

## The 📍 Places section: a button per place tool, and what the picked one places.
func _build_places() -> void:
	var ps := UIKit.section(side_box, "📍 Places & routes" if realm == "" else "📍 Places of %s" % Realms.name_of(realm), "painter.places", true,
		"Stamp towns, draw roads and rivers, place lairs, sites, landmarks, mines and gates, name the land; keep anything the dials made")
	var grid := HFlowContainer.new()
	grid.name = "PlaceTools"
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	for t in PlacePaint.tools_for(realm):
		var id: String = "pl:" + str(t[0])
		var b := UIKit.btn(str(t[1]), func(): set_tool(id), str(t[2]))
		b.toggle_mode = true
		b.name = "Tool_pl_" + str(t[0])
		grid.add_child(b)
		tool_btns[id] = b
	ps.add_child(grid)
	place_box = UIKit.vbox(4)
	place_box.name = "PlaceOptions"
	ps.add_child(place_box)
	if realm == "":
		var kb := UIKit.btn("Keep the rivers and roads on screen", keep_lines_here, "Copy every river and road in view into your places, so rerolls keep them")
		kb.name = "KeepLines"
		ps.add_child(kb)

## The picked place tool's options (who builds a town, a lair's kind and level, a site's god...).
func _place_options() -> void:
	if place_box == null:
		return
	UIKit.clear(place_box)
	place_box.visible = tool.begins_with("pl:")
	if not place_box.visible:
		return
	var k := tool.substr(3)
	var add_opt := func(nm: String, items: Array, key: String, tip: String, rebuild: bool) -> void:
		var o := UIKit.option(items, popt[key], func(id):
			popt[key] = id
			if rebuild:
				_place_options.call_deferred())
		o.name = nm
		o.tooltip_text = tip
		place_box.add_child(o)
	var add_name := func(tip: String) -> void:
		var ln := UIKit.line(str(popt.name), "Name (blank: the world names it)", func(t): popt.name = str(t))
		ln.name = "PlaceName"
		ln.tooltip_text = tip
		ln.text_changed.connect(func(t): popt.name = str(t))
		place_box.add_child(ln)
	var hint := ""
	match k:
		"town":
			var pp: Array = [["", "Any people (the land picks)"]]
			if not str(popt.people) in PlacePaint.peoples_for(realm):
				popt.people = ""
			for id in PlacePaint.peoples_for(realm):
				pp.append([id, TownPeoples.name_of(id)])
			add_opt.call("PlacePeople", pp, "people", "Who builds it", true)
			add_opt.call("PlaceSize", PlacePaint.SIZES, "size", "How big it is", false)
			add_opt.call("PlaceWalls", PlacePaint.WALLS, "walls", "A town wall (peoples with a planned layout keep their own plan)", false)
			var seats: Array = PlacePaint.seat_choices("city", str(popt.people)) if realm == "" else []
			if seats.size() > 1:
				add_opt.call("PlaceSeat", seats, "seat", "An artifact whose questline starts in this city (one place a world)", false)
			add_name.call("The city's name" if Realms.is_under(realm) else "The town's name")
			hint = "Click where it stands. One %s a region: a new one replaces the old." % ("city" if Realms.is_under(realm) else "town")
		"court":
			add_opt.call("PlaceCourt", PlacePaint.SEASON_KINDS, "court", "The season the court keeps (its herald's charms, its days of favour)", false)
			add_name.call("The court's name (blank: the world names it)")
			hint = "Click where it stands. An elf town stands on the same spot in the world, with a moon-gate between them."
		"notown":
			hint = "Click a region: the generator puts no town there."
		"road":
			add_opt.call("PlaceRoad", PlacePaint.ROAD_MODES, "road", "Town to town routes it like the generator's roads; freehand follows your line", false)
			hint = "Town to town: click one town, then the other. Freehand: drag the road's line (an end may stop out in the wilds). Bridges come by themselves."
			if road_a != null:
				hint = "Now click the town the road runs to (Esc to stop)."
		"river":
			add_opt.call("PlaceRiver", PlacePaint.RIVER_MODES, "river", "Downhill: it finds its own way to the sea or a lake; along my path: it runs where you drag", false)
			hint = "Downhill: click high ground for its spring. Along my path: drag its course."
		"lair":
			var lk: Array = [["", "Let the land's danger pick"]]
			for id in Lairs.KINDS:
				lk.append([id, str(Lairs.KINDS[id].name)])
			add_opt.call("PlaceLair", lk, "lair", "Who holds it", false)
			var lv: Array = [[0, "Level: the land's danger"]]
			for i in range(1, Adventure.MAX_DANGER + 1):
				lv.append([i, "Level %d" % i])
			add_opt.call("PlaceLevel", lv, "lvl", "What level of party it is built for (above the land's danger is allowed, with a warning)", false)
			add_name.call("The lair's name")
			hint = "Click where it stands. One lair a region."
		"site":
			if realm == "feywild":
				add_opt.call("PlaceSite", PlacePaint.FEY_SITE_KINDS, "fsite", "What stands there", false)
				add_name.call("The site's name")
				hint = "Click where it stands (a unicorn's glade wants forest or fen)."
				var hl0 := UIKit.lbl(hint, 12, UIKit.MUTED)
				hl0.name = "PlaceHint"
				hl0.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				place_box.add_child(hl0)
				return
			add_opt.call("PlaceSite", PlacePaint.SITE_KINDS, "site", "What stands there", true)
			if str(popt.site) == "shrine":
				var dl: Array = [["", "A god of the land"]]
				for d in PlacePaint.deities():
					dl.append([d, d])
				add_opt.call("PlaceDeity", dl, "deity", "Whose shrine it is (its god's questline starts here)", true)
				var ss: Array = PlacePaint.seat_choices("shrine", "", PlacePaint.deity_kind(str(popt.deity)))
				if ss.size() > 1:
					add_opt.call("PlaceSeat", ss, "seat", "An artifact whose questline starts at this shrine (one place a world)", false)
			add_name.call("The site's name")
			hint = "Click where it stands (a roadside inn or milestone shrine goes on a road)."
		"landmark":
			var mk: Array = []
			for id in Landmarks.KINDS:
				mk.append([id, str(Landmarks.KINDS[id].name)])
			add_opt.call("PlaceLandmark", mk, "landmark", "What it is", true)
			if str(popt.landmark) == "broken_tower":
				var ts: Array = PlacePaint.seat_choices("tower")
				if ts.size() > 1:
					add_opt.call("PlaceSeat", ts, "seat", "An artifact whose questline starts in this tower (one place a world)", false)
			add_name.call("The landmark's name")
			hint = "Click where it stands. One landmark in about five regions a side."
		"cave":
			add_opt.call("PlaceCave", [[2, "Caves 2 chunks wide"], [3, "Caves 3 chunks wide"]], "cave_w", "How big the mine is", false)
			add_name.call("The clan who dig it (\"the <clan> Mines\")")
			hint = "Click where its mouth opens: the caves run east of it, with a way on down."
		"gate":
			add_opt.call("PlaceGate", PlacePaint.gate_kinds_for(realm), "gate", "Where it leads", false)
			hint = "Click where it stands. Its other end opens on the same spot %s; move either end and both go (👆 Pick)." % (
				"below (or in the Feywild)" if realm == "" else ("in the world" if realm == "feywild" else "above or below"))
		"name":
			add_name.call("The land's new name")
			hint = "Type a name, then click the land it names."
		"pick":
			add_name.call("A new name, for Rename")
			hint = "Click a place, yours or the world's: remove it, move it, keep it through rerolls, or rename it."
			if not moving_place.is_empty():
				hint = "Now click where it goes (Esc to stop)."
	var hl := UIKit.lbl(hint, 12, UIKit.MUTED)
	hl.name = "PlaceHint"
	hl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	place_box.add_child(hl)

func _drawing() -> bool:
	return stroke != null or place_down != null or (sq != null and sq.drawing())

## Armory chat 23: the stream with the painter's square edits in its spec (the probe stream keeps a copy of the spec).
func vst_detail() -> Dictionary:
	_sync_detail()
	return vst()

func _sync_detail() -> void:
	if st.get("spec", null) is Dictionary:
		if spec.get("detail", null) is Dictionary:
			st.spec.detail = spec.detail
		else:
			st.spec.erase("detail")

## The square edits changed: the Squares zoom is put together again (full: the warnings and undo buttons too).
func _after_detail(full: bool) -> void:
	_sync_detail()
	if sq != null:
		sq.changed()
	if full:
		_refresh_flags()
		_refresh_undo()
	if map != null:
		map.queue_redraw()

func _place_begin(q: Vector2) -> void:
	place_down = q
	place_pts = [q]

func _place_drag(q: Vector2) -> void:
	if place_down == null:
		return
	if to_screen(q).distance_to(to_screen(place_pts[-1])) >= 6.0:
		place_pts.append(q)
		map.queue_redraw()

func _place_end() -> void:
	if place_down == null:
		return
	var q0: Vector2 = place_down
	var pts: Array = place_pts.duplicate()
	place_down = null
	place_pts.clear()
	var long := 0.0
	for i in range(1, pts.size()):
		long += to_screen(pts[i]).distance_to(to_screen(pts[i - 1]))
	place_at(q0, pts if long > 12.0 else [])
	map.queue_redraw()

static func _qa(q: Vector2) -> Array:
	return [roundi(q.x), roundi(q.y)]

## Use the picked place tool at view point q (`pts`: a dragged line of view points, for roads and rivers). Returns the
## new place's id ("" when nothing was placed).
func place_at(q: Vector2, pts: Array = []) -> String:
	var k := tool.substr(3)
	var qa := _qa(q)
	var nm := str(popt.name).strip_edges()
	match k:
		"pick":
			if not moving_place.is_empty():
				var mp := moving_place
				moving_place = {}
				move_place(str(mp.id), str(mp.layer), q)
				_place_options()
				return ""
			pick_at(q)
			return ""
		"court":
			# (Armory chat 22, poll: a court seat stamps an elf town on the surface, its moon-gate between them.)
			return add_place({"k": "town", "q": qa, "people": "elf", "size": "", "name": "", "walls": "auto", "court": popt.court, "cname": nm}, "")
		"road":
			if pts.size() >= 2:
				road_a = null
				return add_place({"k": "road", "mode": "path", "q": _qa(pts[0]), "pts": pts.map(func(p): return _qa(p))})
			var t := PlacePaint.town_near(st, q + origin())
			if t == Adventure.NO_TOWN:
				status_lbl.text = "Click a town (or drag a freehand road)."
				return ""
			var c := Adventure._town_centre(st, t) - origin()
			if road_a == null:
				road_a = c
				status_lbl.text = "From %s: now click the town the road runs to." % Adventure.town_name(st, t)
				_place_options()
				return ""
			var a: Vector2 = road_a
			road_a = null
			_place_options()
			if a.distance_to(c) < 1.0:
				status_lbl.text = "A road needs two towns."
				return ""
			return add_place({"k": "road", "mode": "link", "q": _qa(a), "a": _qa(a), "b": _qa(c)})
		"river":
			if pts.size() >= 2:
				return add_place({"k": "river", "mode": "path", "q": _qa(pts[0]), "pts": pts.map(func(p): return _qa(p))})
			if str(popt.river) == "path":
				status_lbl.text = "Drag the river's course on the map."
				return ""
			return add_place({"k": "river", "mode": "trace", "q": qa})
		"town":
			return add_place({"k": "town", "q": qa, "people": popt.people, "size": popt.size, "name": nm, "walls": popt.walls, "seat": popt.seat if realm == "" else ""})
		"notown":
			return add_place({"k": "notown", "q": qa})
		"lair":
			return add_place({"k": "lair", "q": qa, "kind": popt.lair, "lvl": int(popt.lvl), "name": nm})
		"site":
			if realm == "feywild":
				return add_place({"k": "site", "q": qa, "kind": popt.fsite, "name": nm})
			return add_place({"k": "site", "q": qa, "kind": popt.site, "deity": popt.deity, "name": nm, "seat": popt.seat})
		"landmark":
			return add_place({"k": "landmark", "q": qa, "kind": popt.landmark, "name": nm, "seat": popt.seat})
		"cave":
			return add_place({"k": "cave", "q": qa, "cw": int(popt.cave_w), "name": nm})
		"gate":
			match str(popt.gate):
				"grove":
					return add_place({"k": "landmark", "q": qa, "kind": "giant_tree", "name": ""})
				"moongate":
					return add_place({"k": "town", "q": qa, "people": "elf", "size": "", "name": "", "walls": "auto"})
			if not str(popt.gate) in PlacePaint.LAYER_GATES.get(realm, []):
				popt.gate = str(PlacePaint.LAYER_GATES.get(realm, ["down"])[0])
			return add_place({"k": "gate", "q": qa, "kind": popt.gate}, "")   # (a crossing is kept with the surface's places)
		"name":
			if nm == "":
				status_lbl.text = "Type the name first."
				return ""
			return add_place({"k": "name", "q": qa, "name": nm})
	return ""

## Add place record rec (one undoable change) to the places of layer `lay` (the layer picked, unless given: gates and
## court seats go to the surface's, ""); its id, or "" (refused: the status line says why).
func add_place(rec: Dictionary, lay = null) -> String:
	var ly: String = realm if lay == null else str(lay)
	var why := PlacePaint.refuse(st if ly == "" else Realms.view(st, ly), str(rec.k), Vector2(rec.q[0], rec.q[1]) + origin())
	if why != "":
		status_lbl.text = why
		return ""
	var h := LandPaint.layer_sp(spec, ly)
	var res: Array = PlacePaint.with_added(h, rec)
	if str(res[1]) == "":
		status_lbl.text = "That can't be placed."
		return ""
	_commit_places(res[0], ly)
	_after_paint()
	var r: Dictionary = PlacePaint.places_of(LandPaint.layer_sp(spec, ly)).get(res[1], {})
	status_lbl.text = "%s placed%s." % [PlacePaint.tool_text(str(rec.k)).substr(2) if rec.k != "name" else "The name", "" if flags.filter(func(f): return str(f.get("id", "")) == str(res[1])).is_empty() else " (see its ⚠)"]
	return str(res[1]) if not r.is_empty() else ""

## Change the paint of layer `lay` (the layer picked, unless given) to `after` (one undoable change).
func _place_change(after: Dictionary, text: String, lay = null) -> void:
	_commit_places(after, realm if lay == null else str(lay))
	_after_paint()
	status_lbl.text = text

func _commit_places(after: Dictionary, lay: String) -> void:
	var h := LandPaint.layer_sp(spec, lay)
	var rec := PlacePaint.commit(h, after)
	LandPaint.layer_back(spec, lay, h)
	if lay != "":
		rec.layer = lay
	history.push(rec)

## Move place `id` of layer `lay` to view point q (a crossing: both its ends; armory chat 22). False when refused.
func move_place(id: String, lay: String, q: Vector2) -> bool:
	var h := LandPaint.layer_sp(spec, lay)
	var rec: Dictionary = PlacePaint.places_of(h).get(id, {})
	if rec.is_empty() or rec.has("pts") or rec.has("a"):
		status_lbl.text = "That can't be moved."
		return false
	var why := PlacePaint.refuse(st if lay == "" else Realms.view(st, lay), str(rec.k), q + origin())
	if why != "":
		status_lbl.text = why
		return false
	_place_change(PlacePaint.with_field(h, id, "q", _qa(q)), "%s moved%s." % [PlacePaint.label(st if lay == "" else Realms.view(st, lay), rec),
		" (both ends)" if str(rec.k) == "gate" or str(rec.get("court", "")) != "" else ""], lay)
	return true

## The 👆 Pick menu for what is at view point q.
func pick_at(q: Vector2) -> void:
	var wp := q + origin()
	var p := PlacePaint.pick(vst(), wp, maxf(14.0 * spp, 30.0))
	var nm := str(popt.name).strip_edges()
	var items: Array = []
	if p.is_empty():
		if nm != "":
			items.append(["name_land", "Name the land here \"%s\"" % nm])
		if items.is_empty():
			status_lbl.text = "Nothing here to pick."
			return
	elif str(p.painted) != "":
		var rec: Dictionary = PlacePaint.places_of(LandPaint.layer_sp(spec, str(p.get("layer", "")))).get(str(p.painted), {})
		items.append(["remove", "Remove it"])
		if not rec.has("pts") and not rec.has("a"):
			items.append(["move", "Move it (then click where it goes)" + (": both its ends" if str(rec.get("k", "")) == "gate" else "")])
		if nm != "" and str(rec.get("k", "")) in ["town", "lair", "site", "landmark", "cave", "name"]:
			items.append(["rename", "Rename it \"%s\"" % nm])
	else:
		var kr := PlacePaint.keep_rec(vst(), p, origin())
		if not kr.is_empty():
			items.append(["keep", "Keep it through rerolls"])
			if nm != "" and str(kr.k) in ["town", "lair", "site", "landmark", "cave"]:
				items.append(["keep_rename", "Keep it, renamed \"%s\"" % nm])
	if not p.is_empty() and nm != "":
		items.append(["name_land", "Name the land here \"%s\"" % nm])
	UIKit.popup_choice(self, str(p.get("name", "Here")), items, func(id): pick_do(str(id), p, q))

## Do Pick action `what` ("remove", "rename", "keep", "keep_rename", "name_land") to picked thing p (PlacePaint.pick) at q.
func pick_do(what: String, p: Dictionary, q: Vector2) -> void:
	var nm := str(popt.name).strip_edges()
	var lay := str(p.get("layer", realm))
	var h := LandPaint.layer_sp(spec, lay)
	match what:
		"remove":
			_place_change(PlacePaint.with_removed(h, str(p.painted)), "%s removed." % str(p.name), lay)
		"rename":
			var prec: Dictionary = PlacePaint.places_of(h).get(str(p.painted), {})
			var field := "cname" if str(prec.get("court", "")) != "" else "name"
			_place_change(PlacePaint.with_field(h, str(p.painted), field, nm), "Renamed %s." % nm, lay)
		"move":
			moving_place = {"id": str(p.painted), "layer": lay}
			_place_options()
			status_lbl.text = "Click where %s goes." % str(p.name)
		"keep", "keep_rename":
			var kr := PlacePaint.keep_rec(vst(), p, origin())
			if kr.is_empty():
				return
			if what == "keep_rename":
				kr.name = nm
			var kl := "" if str(kr.k) == "gate" else realm   # (a crossing is kept with the surface's places)
			var res: Array = PlacePaint.with_added(LandPaint.layer_sp(spec, kl), kr)
			if str(res[1]) != "":
				_place_change(res[0], "%s is kept through rerolls." % (nm if what == "keep_rename" else str(p.name)), kl)
		"name_land":
			add_place({"k": "name", "q": _qa(q), "name": nm})

## Keep every river and road in view (Keep the rivers and roads on screen).
func keep_lines_here() -> void:
	if spp > PlanetView.NEAR_SPP:
		status_lbl.text = "Zoom in to the Land zoom first (rivers and roads show there)."
		return
	var recs := PlacePaint.keep_lines(st, view_area_world(), origin())
	if recs.is_empty():
		status_lbl.text = "No rivers or roads in view."
		return
	var probe := spec.duplicate(true)
	for r in recs:
		probe.paint = PlacePaint.with_added(probe, r)[0]
	_place_change(probe.get("paint", {}), "Kept %d rivers and roads." % recs.size())

## The places on the map: each painted thing, drawn lines, the road being drawn, the first town of a road.
func _draw_places(font: Font, o: Vector2) -> void:
	var vs := vst()
	# Armory chat 22: the crossings in view (a realm's layer, from the Land zoom in), both ends.
	if realm != "" and feats != null and spp <= PlanetView.FEATURE_SPP:
		for g in feats.gates.values():
			var gp := to_screen(Vector2(float(g.x), float(g.y)) - o)
			if gp.x < -20 or gp.y < -20 or gp.x > map.size.x + 20 or gp.y > map.size.y + 20:
				continue
			var gc := Color("#d8b8ff") if bool(g.fey) else Color("#c9b8ff")
			map.draw_colored_polygon(PackedVector2Array([gp + Vector2(0, -8), gp + Vector2(8, 0), gp + Vector2(0, 8), gp + Vector2(-8, 0)]), Color(0, 0, 0, 0.75))
			map.draw_polyline(PackedVector2Array([gp + Vector2(0, -8), gp + Vector2(8, 0), gp + Vector2(0, 8), gp + Vector2(-8, 0), gp + Vector2(0, -8)]), gc, 1.5)
			_label(font, gp + Vector2(-5, 4), "🍄" if bool(g.fey) else ("⬇" if str(g.here) == "upper" else "⬆"), Color.WHITE, 10)
	if realm == "feywild" and spp <= 200.0:
		# The Feywild's endless twilight, region by region.
		var va := view_area_world()
		var R := float(WorldSpec.REGION_SQ)
		var r0 := Vector2i(floori(va.position.x / R), floori(va.position.y / R))
		var r1 := Vector2i(floori(va.end.x / R), floori(va.end.y / R))
		if (r1.x - r0.x + 1) * (r1.y - r0.y + 1) <= 6000:
			for ry in range(r0.y, r1.y + 1):
				for rx in range(r0.x, r1.x + 1):
					if Feywild.twilight_region(vs, Vector2i(rx, ry)):
						map.draw_rect(world_rect_screen(Rect2(Vector2(rx, ry) * R, Vector2(R, R))), Color(0.25, 0.2, 0.6, 0.28))
	for r in PlacePaint.all(vs) + PlacePaint.shared(vs):
		var col := Color("#ffd27a") if bool(r.get("lock", false)) else Color("#9fe0ff")
		if realm != "" and not PlacePaint.all(vs).has(r):
			col = Color("#d8b8ff")   # (a crossing or court kept with the surface's places)
		if r.has("wpts"):
			var sp := _screen_pts(r.wpts, o)
			map.draw_polyline(sp, Color(0, 0, 0, 0.6), 4.0, true)
			map.draw_polyline(sp, Color("#6fb0e8") if r.k == "river" else Color("#e0b070"), 2.0, true)
			continue
		if r.has("wa"):
			var a := to_screen((r.wa as PackedVector2Array)[0] - o)
			var b := to_screen((r.wb as PackedVector2Array)[0] - o)
			map.draw_dashed_line(a, b, Color("#e0b070"), 2.0, 6.0)
			continue
		var p := to_screen(Vector2(r.w) - o)
		if p.x < -20 or p.y < -20 or p.x > map.size.x + 20 or p.y > map.size.y + 20:
			continue
		map.draw_circle(p, 9.0, Color(0, 0, 0, 0.7))
		map.draw_arc(p, 9.0, 0, TAU, 20, col, 1.5)
		var icon := str(PlacePaint.ICON.get("court" if str(r.get("court", "")) != "" else str(r.k), "?"))
		_label(font, p + Vector2(-7, 5), icon, Color.WHITE, 12)
		var rn := str(r.get("cname", "")) if str(r.get("court", "")) != "" and realm == "feywild" else str(r.get("name", ""))
		if spp <= PlanetView.FEATURE_SPP and rn != "":
			_label(font, p + Vector2(11, 4), rn, col, 12)
	if place_pts.size() >= 2:
		var lp := PackedVector2Array()
		for q in place_pts:
			lp.append(to_screen(q))
		map.draw_polyline(lp, Color(1, 0.9, 0.6, 0.9), 2.0, true)
	if road_a != null:
		var ra := to_screen(road_a)
		map.draw_arc(ra, 11.0, 0, TAU, 24, Color("#e0b070"), 2.5)
		if hover != null:
			map.draw_dashed_line(ra, to_screen(hover), Color("#e0b070", 0.7), 1.5, 5.0)

# ================================================================ input (mouse, and touch on a phone)

func _map_input(e: InputEvent) -> void:
	if e is InputEventMouse and (e as InputEventMouse).device == InputEvent.DEVICE_ID_EMULATION:
		return   # (a touch screen's mouse copies: the touches themselves are handled)
	if e is InputEventMouseButton:
		var mb := e as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom_by(1.0 / 1.25, mb.position)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom_by(1.25, mb.position)
		elif mb.button_index == MOUSE_BUTTON_LEFT and tool != "":
			# A brush: press, drag and lift paint one stroke.
			if mb.pressed:
				_stroke_begin(to_view(mb.position))
			else:
				_stroke_end()
		elif mb.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
			_pan_from = mb.position if mb.pressed else null
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_drag_from = mb.position
				_dragged = false
			else:
				if not _dragged:
					tap_at(mb.position)
				_drag_from = null
		map.accept_event()
	elif e is InputEventMouseMotion:
		var mm := e as InputEventMouseMotion
		if _drawing() and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT):
			_stroke_drag(to_view(mm.position))
		elif _pan_from != null and (mm.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE)):
			centre -= mm.relative * spp
			_view_changed()
		elif _drag_from != null and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT):
			if _dragged or mm.position.distance_to(_drag_from) > 4.0:
				_dragged = true
				centre -= mm.relative * spp
				_view_changed()
		hover = to_view(mm.position)
		info_lbl.text = info_at(hover)
		map.queue_redraw()
		map.accept_event()
	elif e is InputEventMagnifyGesture:
		zoom_by(1.0 / maxf(0.1, (e as InputEventMagnifyGesture).factor), (e as InputEventMagnifyGesture).position)
		map.accept_event()
	elif e is InputEventScreenTouch:
		var t := e as InputEventScreenTouch
		if t.pressed:
			_touches[t.index] = {"pos": t.position, "from": t.position, "moved": false}
			# A brush: one finger paints; a second finger ends the stroke (and pinches or pans instead).
			if tool != "" and _touches.size() == 1:
				_stroke_begin(to_view(t.position))
			elif _drawing():
				_stroke_end()
		else:
			var was: Dictionary = _touches.get(t.index, {})
			_touches.erase(t.index)
			if _drawing():
				_stroke_end()
				was = {}
			if _touches.is_empty() and not was.is_empty() and not bool(was.moved):
				tap_at(t.position)
			for k in _touches:
				_touches[k].moved = true   # (lifting one finger of a pinch is no tap)
		map.accept_event()
	elif e is InputEventScreenDrag:
		var d := e as InputEventScreenDrag
		if not _touches.has(d.index):
			_touches[d.index] = {"pos": d.position, "from": d.position, "moved": true}
		var old: Vector2 = _touches[d.index].pos
		if _drawing() and _touches.size() == 1:
			_stroke_drag(to_view(d.position))
			_touches[d.index].pos = d.position
			map.accept_event()
			return
		if _touches.size() >= 2:
			# Pinch: zoom about the middle of the two fingers, and pan with it.
			var other = null
			for k in _touches:
				if k != d.index:
					other = _touches[k].pos
					break
			var d0: float = old.distance_to(other)
			var d1: float = d.position.distance_to(other)
			var mid0: Vector2 = (old + other) * 0.5
			var mid1: Vector2 = (d.position + other) * 0.5
			if d0 > 4.0 and d1 > 4.0:
				zoom_by(d0 / d1, mid1)
			centre -= (mid1 - mid0) * spp
			for k in _touches:
				_touches[k].moved = true
		elif d.position.distance_to(_touches[d.index].from) > 10.0 or bool(_touches[d.index].moved):
			_touches[d.index].moved = true
			centre -= (d.position - old) * spp
		_touches[d.index].pos = d.position
		_view_changed()
		map.accept_event()

## A click or tap on the map: moves the start when 📍 Move start is on, else says what is there.
func tap_at(screen: Vector2) -> void:
	var q := to_view(screen)
	if move_btn != null and move_btn.button_pressed:
		move_start_to(q)
		return
	for b in _badges:
		if (b[0] as Vector2).distance_to(screen) <= 13.0:
			info_lbl.text = str(b[1].why)
			_flag_menu(b[1])
			return
	info_lbl.text = info_at(q)

# ================================================================ desktop and phone layouts

func _fit_layout() -> void:
	var on := UIKit.is_compact(get_viewport_rect().size) or (pick_mode and size.x > 0 and size.x < 900)
	if on == compact and side.get_parent() != null and side.has_meta("laid"):
		return
	side.set_meta("laid", true)
	compact = on
	if on:
		# The dials become a sheet over the map's left side, folded away until ☰ Dials.
		if side.get_parent() == body:
			body.remove_child(side)
			add_child(side)
		side.set_anchors_preset(Control.PRESET_LEFT_WIDE)
		side.offset_top = 60
		side.offset_bottom = -6
		side.offset_left = 6
		side.offset_right = 6 + minf(SIDE_W, get_viewport_rect().size.x * 0.85)
		side.visible = false
	else:
		if side.get_parent() != body:
			side.get_parent().remove_child(side)
			body.add_child(side)
			body.move_child(side, 0)
		side.set_anchors_preset(Control.PRESET_TOP_LEFT)
		side.visible = true
	# On a desktop the button folds the dials column away too, giving the map the whole width.
	dials_btn.visible = true
	_show_side(side.visible)

func _show_side(on: bool) -> void:
	side.visible = on
	if compact:
		dials_btn.text = "✕ Dials" if on else "☰ Dials"
	else:
		dials_btn.text = "◀ Hide dials" if on else "☰ Dials"
	dials_btn.tooltip_text = "Hide the dials to give the map more room" if on else "Show the world's dials"
