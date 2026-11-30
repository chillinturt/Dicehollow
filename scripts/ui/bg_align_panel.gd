class_name BgAlignPanel
extends DialogPanel
## "Align grid": line the map's background picture up with the game grid. While it is open the grid is drawn
## bright, the picture shows whole (dimmed off the map) at the opacity chosen here, and clicks on the map move the
## picture instead of tokens. Four ways, fastest first:
##  - Find the printed grid: the game looks for the grid drawn in the picture by itself.
##  - Count: "this picture is N by M squares" (pre-filled from a file name such as Crypt_30x20.jpg).
##  - Box: drag a box over a block of the picture's printed squares and say how many; the printed lines across
##    the whole picture then pin the size and offset down exactly, so the box can be rough.
##  - By hand: drag the picture, Ctrl+wheel or a corner handle to scale, arrow keys to nudge (1 screen pixel,
##    Shift: 0.1 square), or type the square size and offset in image pixels.
## Every change is a dm_bg_rect request (so it works backstage too); Done (or closing) sends the last one as
## final, which also re-makes the stored picture at the right resolution for the placement.

var battle   # the battle screen: map_view, cam, get_global_mouse_position()
var key := ""
var img_size := Vector2.ONE   # the picture as imported, in pixels (what the numbers here refer to)
var rect: Array = []          # where it sits, in squares
var box_mode := false
var box_img := Rect2()        # the box drawn, in image pixels (empty = none yet)
var lock_aspect := true
var _grab := ""               # "", "move", "box", "scale"
var _from := Vector2.ZERO     # map pixels where the drag began
var _rect0: Array = []
var _pivot := Vector2.ZERO    # squares: the corner that stays put while scaling
var _corner := Vector2.ZERO
var _filling := false
var _done := false

var info_lbl: Label
var alpha_slider: HSlider
var n_spin: SpinBox
var m_spin: SpinBox
var name_hint: Label
var box_btn: Button
var a_spin: SpinBox
var b_spin: SpinBox
var box_apply: Button
var sqw_spin: SpinBox
var sqh_spin: SpinBox
var offx_spin: SpinBox
var offy_spin: SpinBox
var find_lbl: Label

func _init(b) -> void:
	super("📐 Align grid", Vector2(430, 700))
	battle = b
	key = str(Session.vstate.get("bg", ""))
	img_size = CharacterStore.bg_source_size(key)
	if img_size.x < 1 or img_size.y < 1:
		img_size = Vector2.ONE
	rect = BgAlign.to_array(BgAlign.effective_rect(Session.vstate))
	_build()
	_fill()

func _ready() -> void:
	super()
	_moved = true
	var vp := get_viewport_rect().size
	position = Vector2(vp.x - size.x - 12, 64)
	_clamp()
	battle.map_view.aligning = true
	battle.map_view.bg_alpha = alpha_slider.value
	battle.map_view.queue_redraw()

func _build() -> void:
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	UIKit.expand(sc, true, true)
	body.add_child(sc)
	var v := UIKit.vbox(6)
	UIKit.expand(v)
	sc.add_child(v)
	info_lbl = DialogPanel.wrap_lbl("", 13, UIKit.INK)
	v.add_child(info_lbl)
	var ar := UIKit.hbox(6)
	ar.add_child(UIKit.lbl("Picture opacity", 13, UIKit.MUTED))
	alpha_slider = HSlider.new()
	alpha_slider.min_value = 0.15
	alpha_slider.max_value = 1.0
	alpha_slider.step = 0.05
	alpha_slider.value = 0.75
	alpha_slider.custom_minimum_size = Vector2(120, 0)
	alpha_slider.tooltip_text = "See the game grid through the picture while you line it up (players always see it solid)"
	alpha_slider.value_changed.connect(func(x):
		battle.map_view.bg_alpha = x
		battle.map_view.queue_redraw())
	UIKit.expand(alpha_slider)
	ar.add_child(alpha_slider)
	v.add_child(ar)

	var s0 := UIKit.section(v, "Find the printed grid", "align.find", true)
	s0.add_child(DialogPanel.wrap_lbl("For a picture with grid lines drawn on it: the game finds them and lines the map up.", 12))
	var fr := UIKit.hbox(6)
	fr.add_child(UIKit.btn("🔍 Find it for me", _find_grid, "Looks for evenly spaced lines across the whole picture"))
	find_lbl = UIKit.lbl("", 12, UIKit.MUTED)
	UIKit.expand(find_lbl)
	fr.add_child(find_lbl)
	s0.add_child(fr)

	var s1 := UIKit.section(v, "1. Count the squares", "align.count", true)
	var cr := UIKit.hbox(4)
	cr.add_child(UIKit.lbl("The picture is", 13))
	n_spin = UIKit.spin(1, 500, 20)
	cr.add_child(n_spin)
	cr.add_child(UIKit.lbl("×", 13))
	m_spin = UIKit.spin(1, 500, 20)
	cr.add_child(m_spin)
	cr.add_child(UIKit.lbl("squares", 13))
	s1.add_child(cr)
	name_hint = UIKit.lbl("", 12, UIKit.MUTED)
	s1.add_child(name_hint)
	s1.add_child(UIKit.btn("Apply: size the map to it", _apply_count, "The picture covers the map exactly, and the map gets that many squares"))

	var s2 := UIKit.section(v, "2. Box some printed squares", "align.box", true)
	s2.add_child(DialogPanel.wrap_lbl("Drag a box over a block of the picture's own squares (say 5 by 5), roughly: the printed lines pin it down.", 12))
	box_btn = UIKit.btn("▭ Draw a box on the map", func(): _set_box_mode(not box_mode))
	s2.add_child(box_btn)
	var br := UIKit.hbox(4)
	br.add_child(UIKit.lbl("The box is", 13))
	a_spin = UIKit.spin(1, 200, 5)
	br.add_child(a_spin)
	br.add_child(UIKit.lbl("×", 13))
	b_spin = UIKit.spin(1, 200, 5)
	br.add_child(b_spin)
	br.add_child(UIKit.lbl("squares", 13))
	s2.add_child(br)
	box_apply = UIKit.btn("Apply the box", _apply_box)
	box_apply.disabled = true
	s2.add_child(box_apply)

	var s3 := UIKit.section(v, "3. By hand", "align.manual", false)
	s3.add_child(DialogPanel.wrap_lbl("Drag the picture to slide it. Ctrl+wheel or a gold corner to scale. Arrow keys nudge 1 screen pixel, Shift+arrows 0.1 square.", 12))
	var g := GridContainer.new()
	g.columns = 2
	g.add_child(UIKit.lbl("Square width (image px)", 13, UIKit.MUTED))
	sqw_spin = _num(1, 4000)
	g.add_child(sqw_spin)
	g.add_child(UIKit.lbl("Square height (image px)", 13, UIKit.MUTED))
	sqh_spin = _num(1, 4000)
	g.add_child(sqh_spin)
	g.add_child(UIKit.lbl("Grid starts at X (image px)", 13, UIKit.MUTED))
	offx_spin = _num(-100000, 100000)
	g.add_child(offx_spin)
	g.add_child(UIKit.lbl("Grid starts at Y (image px)", 13, UIKit.MUTED))
	offy_spin = _num(-100000, 100000)
	g.add_child(offy_spin)
	s3.add_child(g)
	s3.add_child(UIKit.check("Keep squares square", lock_aspect, func(p):
		lock_aspect = p
		if p:
			sqh_spin.set_value_no_signal(sqw_spin.value)
			_from_fields()))

	var bot := UIKit.hbox(6)
	bot.add_child(UIKit.expand(UIKit.btn("✂ Crop map to image", _crop, "Make the map exactly the whole squares the picture covers")))
	bot.add_child(UIKit.btn("Reset", _reset, "Stretch the picture over the whole map again"))
	body.add_child(bot)
	var done := UIKit.btn("✓ Done", close, "Finish lining up (Esc)")
	done.add_theme_color_override("font_color", UIKit.GOLD)
	body.add_child(done)

func _num(mn: float, mx: float) -> SpinBox:
	var s := UIKit.spin(mn, mx, 0, func(_x): _from_fields(), 0.01)
	s.custom_minimum_size = Vector2(110, 0)
	return s

## The numbers shown, from the rect.
func _fill() -> void:
	_filling = true
	var sp := BgAlign.square_px(img_size, rect)
	var off := BgAlign.offset_px(img_size, rect)
	sqw_spin.set_value_no_signal(snappedf(sp.x, 0.01))
	sqh_spin.set_value_no_signal(snappedf(sp.y, 0.01))
	offx_spin.set_value_no_signal(snappedf(off.x, 0.01))
	offy_spin.set_value_no_signal(snappedf(off.y, 0.01))
	var cnt := BgAlign.parse_count(CharacterStore.bg_source_name(key))
	if cnt != Vector2i.ZERO and name_hint.text == "":
		n_spin.set_value_no_signal(cnt.x)
		m_spin.set_value_no_signal(cnt.y)
		name_hint.text = "%d × %d from the file name" % [cnt.x, cnt.y]
	elif name_hint.text == "":
		n_spin.set_value_no_signal(roundi(float(rect[2])))
		m_spin.set_value_no_signal(roundi(float(rect[3])))
	var st: Dictionary = Session.vstate
	info_lbl.text = "Picture %d × %d px · %.1f px per square · it covers %.1f × %.1f squares · map %d × %d" % [
		int(img_size.x), int(img_size.y), sp.x, float(rect[2]), float(rect[3]), int(st.w), int(st.h)]
	_filling = false

## The state changed (our own request came back, or something else moved the map).
func sync_from_state() -> void:
	if _grab != "" or not is_inside_tree():
		return
	var nk := str(Session.vstate.get("bg", ""))
	if nk == "":
		close()
		return
	if nk != key:
		key = nk
		img_size = CharacterStore.bg_source_size(key)
	rect = BgAlign.to_array(BgAlign.effective_rect(Session.vstate))
	battle.map_view.bg_preview = []
	_fill()

func _send(extra := {}) -> void:
	var req := {"type": "dm_bg_rect", "rect": rect.duplicate()}
	req.merge(extra, true)
	battle.map_view.bg_preview = rect.duplicate()
	battle.map_view.queue_redraw()
	Session.request(req)
	_fill()

func _apply_count() -> void:
	rect = BgAlign.rect_from_count(int(n_spin.value), int(m_spin.value))
	_send({"w": int(n_spin.value), "h": int(m_spin.value)})

func _find_grid() -> void:
	find_lbl.text = "Looking…"
	await get_tree().process_frame
	var img := CharacterStore.bg_source_image(key)
	var res := BgAlign.detect(img) if img else {"ok": false}
	if not res.ok:
		find_lbl.text = "No grid found: try the box."
		return
	rect = res.rect
	find_lbl.text = "Found: %.1f px squares" % res.sq_px.x
	_send()

func _set_box_mode(on: bool) -> void:
	box_mode = on
	box_btn.text = "Drawing: drag over the squares (click to stop)" if on else "▭ Draw a box on the map"

func _apply_box() -> void:
	if box_img.size.x < 2 or box_img.size.y < 2:
		return
	var img := CharacterStore.bg_source_image(key)
	var sq := Vector2i(int(a_spin.value), int(b_spin.value))
	if img:
		rect = BgAlign.calibrate(img, box_img, sq)
	else:
		rect = BgAlign.rect_from_box(img_size, box_img, sq)
	box_img = Rect2()
	box_apply.disabled = true
	battle.map_view.align_box = Rect2()
	_send()

func _from_fields() -> void:
	if _filling:
		return
	if lock_aspect:
		sqh_spin.set_value_no_signal(sqw_spin.value)
	rect = BgAlign.rect_from_fields(img_size, Vector2(sqw_spin.value, sqh_spin.value), Vector2(offx_spin.value, offy_spin.value))
	_send()

func _crop() -> void:
	var c := BgAlign.crop(rect)
	rect = c.rect
	_send({"w": c.w, "h": c.h})

func _reset() -> void:
	rect = [0.0, 0.0, float(Session.vstate.w), float(Session.vstate.h)]
	Session.request({"type": "dm_bg_rect", "rect": []})
	battle.map_view.bg_preview = []
	_fill()

func close() -> void:
	if not _done:
		_done = true
		if str(Session.vstate.get("bg", "")) != "" and not BgAlign.clean_rect(Session.vstate.get("bg_rect", [])).is_empty():
			Session.request({"type": "dm_bg_rect", "rect": BgAlign.clean_rect(Session.vstate.bg_rect), "final": true})
	if is_instance_valid(battle) and battle.map_view:
		battle.map_view.aligning = false
		battle.map_view.bg_preview = []
		battle.map_view.align_box = Rect2()
		battle.map_view.queue_redraw()
	super()

# ---------------------------------------------------------------- the map while lining up

const CELL := 64

func _px_rect() -> Rect2:
	return Rect2(Vector2(float(rect[0]), float(rect[1])) * CELL, Vector2(float(rect[2]), float(rect[3])) * CELL)

func _to_image(p: Vector2) -> Vector2:
	var r := _px_rect()
	return (p - r.position) / r.size * img_size

## Map input while the panel is open (called first by the battle screen). True = used here.
func map_input(ev: InputEvent) -> bool:
	if minimized:
		return false
	var mouse: Vector2 = battle.get_global_mouse_position()
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_begin(mouse)
			else:
				_end(mouse)
			return true
		if mb.pressed and mb.ctrl_pressed and mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var f := (1.005 if mb.shift_pressed else 1.02)
			if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				f = 1.0 / f
			rect = BgAlign.scale_about(rect, Vector2(f, f), mouse / CELL)
			_send()
			return true
	elif ev is InputEventMouseMotion and _grab != "":
		_move(mouse)
		return true
	elif ev is InputEventKey and ev.pressed:
		var k := (ev as InputEventKey).keycode
		var dir := Vector2.ZERO
		match k:
			KEY_LEFT: dir = Vector2.LEFT
			KEY_RIGHT: dir = Vector2.RIGHT
			KEY_UP: dir = Vector2.UP
			KEY_DOWN: dir = Vector2.DOWN
		if dir != Vector2.ZERO:
			var step: float = 0.1 if ev.shift_pressed else 1.0 / (battle.cam.zoom.x * CELL)
			rect = [float(rect[0]) + dir.x * step, float(rect[1]) + dir.y * step, rect[2], rect[3]]
			_send()
			return true
	return false

## Arrow keys belong to the picture while the panel is open (not the camera).
func wants_arrows() -> bool:
	return not minimized

func _begin(mouse: Vector2) -> void:
	_from = mouse
	_rect0 = rect.duplicate()
	if box_mode:
		_grab = "box"
		battle.map_view.align_box = Rect2(mouse, Vector2.ZERO)
		return
	var r := _px_rect()
	var tol: float = maxf(float(battle.map_view.HANDLE) * 1.5, 14.0 / battle.cam.zoom.x)
	var corners := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
	for i in 4:
		if mouse.distance_to(corners[i]) <= tol:
			_grab = "scale"
			_corner = corners[i] / CELL
			_pivot = corners[(i + 2) % 4] / CELL
			return
	_grab = "move"

func _move(mouse: Vector2) -> void:
	match _grab:
		"box":
			battle.map_view.align_box = Rect2(_from, Vector2.ZERO).expand(mouse)
		"move":
			var d := (mouse - _from) / CELL
			rect = [float(_rect0[0]) + d.x, float(_rect0[1]) + d.y, _rect0[2], _rect0[3]]
		"scale":
			var want := mouse / CELL - _pivot
			var had := _corner - _pivot
			var fx := want.x / had.x if absf(had.x) > 0.001 else 1.0
			var fy := want.y / had.y if absf(had.y) > 0.001 else 1.0
			if lock_aspect:
				fx = (fx + fy) * 0.5
				fy = fx
			rect = BgAlign.scale_about(_rect0, Vector2(maxf(fx, 0.05), maxf(fy, 0.05)), _pivot)
	battle.map_view.bg_preview = rect.duplicate()
	battle.map_view.queue_redraw()

func _end(mouse: Vector2) -> void:
	var was := _grab
	_grab = ""
	match was:
		"box":
			var b: Rect2 = battle.map_view.align_box
			if b.size.x < 6 or b.size.y < 6:
				battle.map_view.align_box = Rect2()
				_set_box_mode(false)
				return
			var a := _to_image(b.position)
			box_img = Rect2(a, _to_image(b.end) - a)
			box_apply.disabled = false
			_set_box_mode(false)
		"move", "scale":
			if mouse.distance_to(_from) > 0.5 or was == "scale":
				_send()
