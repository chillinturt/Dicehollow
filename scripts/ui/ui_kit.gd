class_name UIKit
extends RefCounted
## Shared theme and small widget helpers so every screen is built in code with one look.

const BG := Color("#14111c")
const PANEL := Color("#1f1a2b")
const PANEL_2 := Color("#2a2338")
const GOLD := Color("#c9a14a")
const GOLD_SOFT := Color("#8a6f35")
const INK := Color("#ece6d8")
const MUTED := Color("#a59cb5")
const ACCENT := Color("#8a5cc4")
const GOOD := Color("#5cc892")
const BAD := Color("#ff6b5b")
const PARTY := Color("#4aa3ff")
const ENEMY := Color("#ff5a4a")

static var _theme: Theme
static var _body_font: Font
static var _heading_font: Font
## Bundled fonts (polish chat 5; SIL Open Font License, listed in Options → Credits): Source Sans 3 for text,
## Cinzel for titles and headings.
const BODY_FONT := "res://assets/fonts/SourceSans3.ttf"
const HEADING_FONT := "res://assets/fonts/Cinzel.ttf"
## Labels this size and up use the heading font.
const HEADING_SIZE := 22

static func _font(path: String, weight: int) -> Font:
	var base = load(path) as FontFile
	if base == null:
		return ThemeDB.fallback_font
	var fv := FontVariation.new()
	fv.base_font = base
	fv.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
	return fv

## Body text: Source Sans 3, a touch heavier than regular so it stays crisp on the dark panels.
static func body_font() -> Font:
	if _body_font == null:
		_body_font = _font(BODY_FONT, 500)
	return _body_font

## Titles and headings: Cinzel.
static func heading_font() -> Font:
	if _heading_font == null:
		_heading_font = _font(HEADING_FONT, 600)
	return _heading_font

static func sb(bg: Color, border := Color(0, 0, 0, 0), bw := 0, radius := 6, pad := 8) -> StyleBoxFlat:
	var s = StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = pad * 0.6
	s.content_margin_bottom = pad * 0.6
	return s

static func theme() -> Theme:
	if _theme:
		return _theme
	var t = Theme.new()
	t.default_font = body_font()
	t.default_font_size = 15
	# Text drawn straight onto the map (names, labels, numbers) uses the same face.
	ThemeDB.fallback_font = body_font()
	t.set_color("font_color", "Label", INK)
	t.set_color("font_color", "Button", INK)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", GOLD)
	t.set_color("font_disabled_color", "Button", Color(0.55, 0.52, 0.6))
	t.set_stylebox("normal", "Button", sb(PANEL_2, GOLD_SOFT, 1))
	t.set_stylebox("hover", "Button", sb(Color("#3a3050"), GOLD, 1))
	t.set_stylebox("pressed", "Button", sb(Color("#4a3a68"), GOLD, 2))
	t.set_stylebox("disabled", "Button", sb(Color("#1c1826"), Color("#3a3448"), 1))
	t.set_stylebox("focus", "Button", sb(Color(0, 0, 0, 0), GOLD, 1))
	t.set_stylebox("panel", "PanelContainer", sb(PANEL, GOLD_SOFT, 1, 8, 10))
	t.set_stylebox("panel", "Panel", sb(PANEL, GOLD_SOFT, 1, 8, 10))
	t.set_stylebox("normal", "LineEdit", sb(Color("#120f19"), Color("#4a4060"), 1, 4, 6))
	t.set_stylebox("focus", "LineEdit", sb(Color("#120f19"), GOLD, 1, 4, 6))
	t.set_color("font_color", "LineEdit", INK)
	t.set_stylebox("normal", "OptionButton", sb(PANEL_2, GOLD_SOFT, 1))
	t.set_stylebox("hover", "OptionButton", sb(Color("#3a3050"), GOLD, 1))
	t.set_stylebox("pressed", "OptionButton", sb(Color("#3a3050"), GOLD, 1))
	t.set_stylebox("panel", "TabContainer", sb(PANEL, GOLD_SOFT, 1, 6, 10))
	t.set_stylebox("tab_selected", "TabContainer", sb(Color("#3a3050"), GOLD, 1, 4, 10))
	t.set_stylebox("tab_unselected", "TabContainer", sb(PANEL_2, Color(0, 0, 0, 0), 0, 4, 10))
	t.set_stylebox("tab_hovered", "TabContainer", sb(Color("#332a46"), GOLD_SOFT, 1, 4, 10))
	t.set_color("font_selected_color", "TabContainer", GOLD)
	t.set_color("font_unselected_color", "TabContainer", MUTED)
	t.set_stylebox("panel", "Tree", sb(Color("#120f19"), Color("#4a4060"), 1, 4, 4))
	t.set_color("font_color", "Tree", INK)
	t.set_stylebox("panel", "ItemList", sb(Color("#120f19"), Color("#4a4060"), 1, 4, 4))
	t.set_color("font_color", "ItemList", INK)
	t.set_stylebox("normal", "RichTextLabel", sb(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 0, 2))
	t.set_color("default_color", "RichTextLabel", INK)
	t.set_stylebox("panel", "TooltipPanel", sb(Color("#0f0c16"), GOLD, 1, 4, 8))
	t.set_color("font_color", "TooltipLabel", INK)
	t.set_stylebox("panel", "PopupMenu", sb(Color("#1a1524"), GOLD, 1, 4, 6))
	t.set_stylebox("panel", "PopupPanel", sb(Color("#1a1524"), GOLD, 1, 6, 10))
	t.set_stylebox("normal", "SpinBox", sb(Color("#120f19"), Color("#4a4060"), 1))
	t.set_color("font_color", "CheckBox", INK)
	t.set_color("font_color", "CheckButton", INK)
	# Sliders (the volume control): a visible track that fills gold up to the grabber.
	var track := sb(Color("#0d0b12"), Color("#4a4060"), 1, 3, 0)
	track.content_margin_top = 3
	track.content_margin_bottom = 3
	t.set_stylebox("slider", "HSlider", track)
	var fill := sb(GOLD_SOFT, Color(0, 0, 0, 0), 0, 3, 0)
	fill.content_margin_top = 3
	fill.content_margin_bottom = 3
	t.set_stylebox("grabber_area", "HSlider", fill)
	var fill_hi := fill.duplicate()
	fill_hi.bg_color = GOLD
	t.set_stylebox("grabber_area_highlight", "HSlider", fill_hi)
	_theme = t
	return t

static func lbl(text: String, size := 15, color := INK) -> Label:
	var l = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if size >= HEADING_SIZE:
		l.add_theme_font_override("font", heading_font())
	return l

static func header(text: String, size := 22) -> Label:
	var l = lbl(text, size, GOLD)
	l.add_theme_font_override("font", heading_font())
	return l

static func rich(text := "", fit := true) -> RichTextLabel:
	var r = RichTextLabel.new()
	r.bbcode_enabled = true
	r.text = text
	r.fit_content = fit
	r.scroll_active = not fit
	r.selection_enabled = true
	return r

static func btn(text: String, cb: Callable = Callable(), tip := "") -> Button:
	var b = Button.new()
	b.text = text
	b.tooltip_text = tip
	if cb.is_valid():
		b.pressed.connect(cb)
	return b

static func vbox(sep := 6) -> VBoxContainer:
	var v = VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v

static func hbox(sep := 6) -> HBoxContainer:
	var h = HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h

static func panel(child: Control = null, bg := PANEL, border := GOLD_SOFT) -> PanelContainer:
	var p = PanelContainer.new()
	p.add_theme_stylebox_override("panel", sb(bg, border, 1, 8, 10))
	if child:
		p.add_child(child)
	return p

static func line(text := "", placeholder := "", cb: Callable = Callable()) -> LineEdit:
	var e = LineEdit.new()
	e.text = text
	e.placeholder_text = placeholder
	if cb.is_valid():
		e.text_changed.connect(cb)
	return e

static func spin(mn: float, mx: float, val: float, cb: Callable = Callable(), step := 1.0) -> SpinBox:
	var s = SpinBox.new()
	s.min_value = mn
	s.max_value = mx
	s.step = step
	s.value = val
	if cb.is_valid():
		s.value_changed.connect(cb)
	return s

## items: Array of [id, label]. Calls cb(id) on change.
static func option(items: Array, selected_id = null, cb: Callable = Callable()) -> OptionButton:
	var o = OptionButton.new()
	var sel = 0
	for i in items.size():
		o.add_item(str(items[i][1]), i)
		o.set_item_metadata(i, items[i][0])
		if items[i][0] == selected_id:
			sel = i
	if items.size() > 0:
		o.select(sel)
	if cb.is_valid():
		o.item_selected.connect(func(idx): cb.call(o.get_item_metadata(idx)))
	return o

static func check(text: String, on: bool, cb: Callable = Callable()) -> CheckBox:
	var c = CheckBox.new()
	c.text = text
	c.button_pressed = on
	if cb.is_valid():
		c.toggled.connect(cb)
	return c

static func margin(child: Control, px := 12) -> MarginContainer:
	var m = MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, px)
	m.add_child(child)
	return m

static func scroll(child: Control) -> ScrollContainer:
	var s = ScrollContainer.new()
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	child.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.add_child(child)
	return s

## Collapsible sections (see section()): open/closed per key, remembered in user://settings.cfg [sections].
const SECTIONS_CFG := "user://settings.cfg"
static var _section_state := {}
static var _section_loaded := false
## 1 opens every section whatever was saved (layout tests walk everything); -1 uses the saved state.
static var sections_override := -1

static func section_open(key: String, default_open := true) -> bool:
	if sections_override == 1:
		return true
	if not _section_loaded:
		_section_loaded = true
		var cfg := ConfigFile.new()
		if cfg.load(SECTIONS_CFG) == OK and cfg.has_section("sections"):
			for k in cfg.get_section_keys("sections"):
				_section_state[k] = bool(cfg.get_value("sections", k, true))
	return bool(_section_state.get(key, default_open))

static func set_section_open(key: String, on: bool) -> void:
	section_open(key)
	_section_state[key] = on
	var cfg := ConfigFile.new()
	cfg.load(SECTIONS_CFG)
	cfg.set_value("sections", key, on)
	cfg.save(SECTIONS_CFG)

## A titled block that folds away: a ▾/▸ header (click to open or close) above a column of controls.
## Adds both to `parent` and returns the column to fill. `key` remembers the state between games;
## the header row is the column's "header" meta (add buttons or check boxes to it after the title).
static func section(parent: Node, title: String, key: String, default_open := true, tip := "") -> VBoxContainer:
	var head := hbox(4)
	var b := Button.new()
	b.flat = true
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_color_override("font_color", GOLD)
	b.add_theme_color_override("font_hover_color", INK)
	b.add_theme_font_size_override("font_size", 14)
	b.tooltip_text = (tip + "\n" if tip != "" else "") + "Click to show or hide this section"
	b.set_meta("section_key", key)
	b.set_meta("section_title", title)
	expand(b)
	head.add_child(b)
	var body := vbox(6)
	var open := section_open(key, default_open)
	body.visible = open
	body.set_meta("header", head)
	b.set_meta("section_body", body)
	var paint := func():
		b.text = ("▾  " if body.visible else "▸  ") + title
	paint.call()
	b.pressed.connect(func():
		body.visible = not body.visible
		set_section_open(key, body.visible)
		paint.call())
	if parent != null:
		if parent.get_child_count() > 0 and parent is VBoxContainer:
			parent.add_child(HSeparator.new())
		parent.add_child(head)
		parent.add_child(body)
	return body

## Opens or closes every collapsible section under `root` (without saving), e.g. "expand all".
static func fold_all(root: Node, open: bool, save := true) -> void:
	for ch in root.get_children():
		if ch is Button and ch.has_meta("section_body"):
			var body: Control = ch.get_meta("section_body")
			if body.visible != open:
				body.visible = open
				ch.text = ("▾  " if open else "▸  ") + str(ch.get_meta("section_title"))
				if save:
					set_section_open(str(ch.get_meta("section_key")), open)
		fold_all(ch, open, save)

static func clear(node: Node) -> void:
	for ch in node.get_children():
		node.remove_child(ch)
		ch.queue_free()

static func expand(c: Control, h := true, v := false) -> Control:
	if h: c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if v: c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c

static func bar(value: float, max_value: float, color: Color, h := 10) -> ProgressBar:
	var p = ProgressBar.new()
	p.max_value = maxf(1.0, max_value)
	p.value = value
	p.show_percentage = false
	p.custom_minimum_size = Vector2(0, h)
	p.add_theme_stylebox_override("background", sb(Color("#0d0b12"), Color("#3a3448"), 1, 3, 0))
	p.add_theme_stylebox_override("fill", sb(color, Color(0, 0, 0, 0), 0, 3, 0))
	return p

static var _pack_tex: ImageTexture

## A small drawn backpack (20 × 20) for the inventory buttons: the 🎒 emoji renders as an unreadable blob
## at button size in some fonts.
static func pack_icon() -> ImageTexture:
	if _pack_tex != null:
		return _pack_tex
	var img := Image.create(20, 20, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var leather := Color("#b5793c")
	var dark := Color("#4a2e14")
	var flap := Color("#8f5a28")
	var pocket := Color("#c98f52")
	var paint := func(x0: int, y0: int, x1: int, y1: int, col: Color) -> void:
		for x in range(x0, x1 + 1):
			for y in range(y0, y1 + 1):
				img.set_pixel(x, y, col)
	# Handle loop on top.
	paint.call(7, 1, 12, 1, dark)
	paint.call(6, 2, 6, 4, dark)
	paint.call(13, 2, 13, 4, dark)
	# Body with a dark outline and rounded corners.
	paint.call(3, 5, 16, 18, dark)
	paint.call(4, 6, 15, 17, leather)
	for p in [Vector2i(3, 5), Vector2i(16, 5), Vector2i(3, 18), Vector2i(16, 18)]:
		img.set_pixelv(p, Color(0, 0, 0, 0))
	# Flap and buckle.
	paint.call(4, 6, 15, 9, flap)
	paint.call(3, 10, 16, 10, dark)
	paint.call(9, 9, 10, 11, GOLD)
	# Front pocket.
	paint.call(6, 12, 13, 17, dark)
	paint.call(7, 13, 12, 16, pocket)
	_pack_tex = ImageTexture.create_from_image(img)
	return _pack_tex

static func initials(name: String) -> String:
	var parts = name.replace("(", " ").split(" ", false)
	var out = ""
	for p in parts:
		if out.length() < 2 and p.length() > 0 and p[0] == p[0].to_upper():
			out += p[0]
	return out if out != "" else name.substr(0, 2).to_upper()

static func popup_choice(parent: Node, title: String, items: Array, cb: Callable) -> void:
	## items: Array of [id, label]
	var pm = PopupMenu.new()
	pm.add_theme_font_size_override("font_size", 15)
	if title != "":
		pm.add_separator(title)
	for i in items.size():
		pm.add_item(str(items[i][1]), i)
		pm.set_item_metadata(pm.get_item_index(i), items[i][0])
	pm.id_pressed.connect(func(id): cb.call(items[id][0]))
	pm.popup_hide.connect(pm.queue_free)
	parent.add_child(pm)
	pm.popup(Rect2i(Vector2i(parent.get_viewport().get_mouse_position()), Vector2i(220, 0)))

## A moment (unix time) in this machine's own time, to follow a verb: "today at 21:14", "on 28 Nov 2026 at 21:14".
static func when_text(unix: int) -> String:
	if unix <= 0:
		return "at an unknown time"
	var bias: int = int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	var d: Dictionary = Time.get_datetime_dict_from_unix_time(unix + bias)
	var today: Dictionary = Time.get_datetime_dict_from_unix_time(int(Time.get_unix_time_from_system()) + bias)
	var hm := "%02d:%02d" % [int(d.hour), int(d.minute)]
	if int(d.year) == int(today.year) and int(d.month) == int(today.month) and int(d.day) == int(today.day):
		return "today at " + hm
	var months := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
	return "on %d %s %d at %s" % [int(d.day), months[clampi(int(d.month) - 1, 0, 11)], int(d.year), hm]

# ---------------------------------------------------------------- phones and tablets

## How much bigger than the 1600x900 design a screen should draw (Window.content_scale_factor) so a 44 px
## control is about 6 mm tall on this device: 1.0 on desktops, around 1.8-2.2 on a phone. The stretch mode
## already scales the design to the screen; this is the extra on top, capped so at least 440 design pixels of
## height stay on screen.
static func auto_scale() -> float:
	if not OS.has_feature("mobile"):
		return 1.0
	var scr := Vector2(DisplayServer.window_get_size())
	var dpi := float(DisplayServer.screen_get_dpi())
	if scr.x <= 0 or scr.y <= 0:
		return 1.5
	var long_side := maxf(scr.x, scr.y)
	var short_side := minf(scr.x, scr.y)
	var base := minf(long_side / 1600.0, short_side / 900.0)
	if dpi <= 0:
		dpi = 160.0 * maxf(1.0, base * 2.0)
	var want := 0.24 * dpi / 44.0
	var f := want / base
	f = minf(f, short_side / (base * 440.0))
	return clampf(snappedf(f, 0.05), 1.0, 2.5)

static var _touch_theme: Theme

## The shared theme with roomier buttons, fields, tabs and list rows: easier to hit with a finger.
static func touch_theme() -> Theme:
	if _touch_theme:
		return _touch_theme
	var t: Theme = theme().duplicate(true)
	var roomy := func(type: String, names: Array, v: float, h: float) -> void:
		for st in names:
			if t.has_stylebox(st, type):
				var s: StyleBox = t.get_stylebox(st, type).duplicate()
				s.content_margin_top = v
				s.content_margin_bottom = v
				s.content_margin_left = h
				s.content_margin_right = h
				t.set_stylebox(st, type, s)
	roomy.call("Button", ["normal", "hover", "pressed", "disabled", "focus"], 10, 12)
	roomy.call("OptionButton", ["normal", "hover", "pressed"], 10, 12)
	roomy.call("LineEdit", ["normal", "focus"], 9, 8)
	roomy.call("SpinBox", ["normal"], 6, 8)
	roomy.call("TabContainer", ["tab_selected", "tab_unselected", "tab_hovered"], 10, 16)
	t.set_constant("v_separation", "Tree", 12)
	t.set_constant("v_separation", "ItemList", 10)
	t.set_constant("v_separation", "PopupMenu", 16)
	t.set_constant("h_separation", "CheckBox", 10)
	t.set_constant("h_separation", "CheckButton", 10)
	t.set_constant("buttons_width", "SpinBox", 26)
	_touch_theme = t
	return t

## A number box with big − and + buttons beside it (a SpinBox's own arrows are tiny under a finger). The
## SpinBox stays inside, so its value, signals and tooltip work as before.
static func stepper(s: SpinBox) -> HBoxContainer:
	var h := hbox(4)
	var minus := btn("−", func(): if s.editable: s.value -= s.step)
	var plus := btn("+", func(): if s.editable: s.value += s.step)
	for b in [minus, plus]:
		b.custom_minimum_size = Vector2(44, 0)
		b.focus_mode = Control.FOCUS_NONE
		b.tooltip_text = s.tooltip_text
	h.add_child(minus)
	h.add_child(s)
	h.add_child(plus)
	h.size_flags_horizontal = s.size_flags_horizontal
	return h

## The interface size the player picked in Options ([ui] ui_scale): 0 = automatic (UIKit.auto_scale: bigger on
## phones), otherwise a fixed factor. The battle screen and the main menu use it (polish chat 6); test runs always
## draw at 100% unless a test sets `scale_override`.
const UI_SCALES := [[0.0, "Automatic"], [1.0, "100%"], [1.25, "125%"], [1.5, "150%"], [1.75, "175%"], [2.0, "200%"]]
static var scale_override := 0.0

static func _tests() -> bool:
	return Array(OS.get_cmdline_args()).any(func(a): return str(a).begins_with("res://tests/"))

static func ui_scale_setting() -> float:
	var cfg := ConfigFile.new()
	if cfg.load(SECTIONS_CFG) != OK:
		return 0.0
	return float(cfg.get_value("ui", "ui_scale", 0.0))

static func set_ui_scale_setting(v: float) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SECTIONS_CFG)
	cfg.set_value("ui", "ui_scale", v)
	cfg.save(SECTIONS_CFG)

## The factor to draw at now (Window.content_scale_factor).
static func ui_scale() -> float:
	if scale_override > 0.0:
		return scale_override
	if _tests():
		return 1.0
	var v := ui_scale_setting()
	return auto_scale() if v <= 0.0 else v

## Sets the window's extra size to ui_scale(). Returns the factor used.
static func apply_ui_scale(win: Window) -> float:
	var f := ui_scale()
	if win != null and absf(win.content_scale_factor - f) > 0.001:
		win.content_scale_factor = f
	return f

## Phone-shaped screen, in design pixels after scaling: narrow (portrait) or short (landscape phone).
const COMPACT_W := 1000.0
const COMPACT_H := 620.0
static func is_compact(size: Vector2) -> bool:
	return size.x < COMPACT_W or size.y < COMPACT_H

## Touch-sized controls: a phone or tablet, or a size picked above 115%.
static func wants_touch() -> bool:
	return OS.has_feature("mobile") or ui_scale() > 1.15

# ---------------------------------------------------------------- alignment picker

## The PHB's 3×3 alignment grid (Lawful good … Chaotic evil) as toggle buttons named "Align_<code>"; exactly one
## stays pressed. cb(code) runs on each pick. `current` is pressed at the start ("" = none).
static func alignment_grid(current: String, cb: Callable) -> GridContainer:
	var g := GridContainer.new()
	g.name = "AlignmentGrid"
	g.columns = 3
	g.add_theme_constant_override("h_separation", 6)
	g.add_theme_constant_override("v_separation", 6)
	var group := ButtonGroup.new()
	for code in Rules.ALIGNMENTS:
		var a: String = code
		var b := Button.new()
		b.name = "Align_" + a
		b.text = str(Rules.ALIGN_NAMES[a]).replace(" ", "\n") if a != "nn" else "Neutral"
		b.tooltip_text = "%s (%s). %s" % [Rules.ALIGN_NAMES[a], Rules.ALIGN_SHORT[a], Rules.ALIGN_TIPS[a]]
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = a == current
		b.custom_minimum_size = Vector2(104, 48)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if cb.is_valid():
			b.pressed.connect(func(): cb.call(a))
		g.add_child(b)
	return g

## A window asking for a character's alignment once: the grid (the `guess` from old notes preselected), a line
## naming the guess, "Confirm" (needs a pick) and "Not now". done(code) gets the pick, or "" for Not now / ✕.
static func alignment_dialog(parent: Node, who: String, old_text: String, done: Callable) -> DialogPanel:
	var dlg := DialogPanel.new("Alignment for %s" % who, Vector2(470, 380))
	dlg.name = "AlignmentDialog"
	var picked := [Rules.alignment_guess(old_text)]
	var intro := "Pick %s's alignment: how they tend to act. It matters for some spells, places and people." % who
	if picked[0] != "":
		intro += "\nTheir notes said \"%s\", so %s is picked: confirm it or choose another." % [old_text.strip_edges(), Rules.alignment_name(picked[0])]
	elif old_text.strip_edges() != "":
		intro += "\nTheir notes said \"%s\"." % old_text.strip_edges()
	dlg.body.add_child(DialogPanel.wrap_lbl(intro, 14))
	var ok := btn("Confirm")
	ok.name = "ConfirmAlignment"
	ok.disabled = picked[0] == ""
	dlg.body.add_child(alignment_grid(picked[0], func(a): picked[0] = a; ok.disabled = false))
	var row := hbox(8)
	var answered := [false]
	ok.pressed.connect(func():
		answered[0] = true
		done.call(picked[0])
		dlg.close())
	row.add_child(ok)
	var later := btn("Not now", func():
		answered[0] = true
		done.call("")
		dlg.close(), "Ask again another time")
	later.name = "LaterAlignment"
	row.add_child(later)
	dlg.body.add_child(row)
	dlg.closed.connect(func():
		if not answered[0]:
			done.call(""))
	parent.add_child(dlg)
	return dlg
