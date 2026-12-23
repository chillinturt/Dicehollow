extends CanvasLayer
## Tutorial video recorder: draws a caption box, gold highlight boxes and title cards over the real game,
## saves one PNG per step and writes manifest.json (image, title, narration) for build_tutorials.ps1.

const UIKit = preload("res://scripts/ui/ui_kit.gd")

var out := ""
var steps: Array = []
var rects: Array = []           # Rect2s to outline, in canvas coordinates
var hl: Control                 # draws the outlines
var cap: PanelContainer
var cap_title: Label
var cap_body: Label
var cap_count: Label
var card: Control
var card_title: Label
var card_sub: Label
var chapter := ""

func _init(folder: String) -> void:
	out = folder
	layer = 120
	DirAccess.make_dir_recursive_absolute(out)

func _ready() -> void:
	hl = Control.new()
	hl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hl.set_anchors_preset(Control.PRESET_FULL_RECT)
	hl.draw.connect(_draw_rects)
	add_child(hl)
	# Title card: a dark wash over the screen with a big heading.
	card = ColorRect.new()
	(card as ColorRect).color = Color(0.04, 0.03, 0.07, 0.82)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.set_anchors_preset(Control.PRESET_FULL_RECT)
	var cv := VBoxContainer.new()
	cv.set_anchors_preset(Control.PRESET_FULL_RECT)
	cv.alignment = BoxContainer.ALIGNMENT_CENTER
	cv.add_theme_constant_override("separation", 22)
	card.add_child(cv)
	card_title = Label.new()
	card_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	card_title.add_theme_font_override("font", load(UIKit.HEADING_FONT))
	card_title.add_theme_font_size_override("font_size", 60)
	card_title.add_theme_color_override("font_color", UIKit.GOLD)
	card_title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	card_title.add_theme_constant_override("shadow_offset_y", 4)
	cv.add_child(card_title)
	card_sub = Label.new()
	card_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	card_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	card_sub.custom_minimum_size = Vector2(1000, 0)
	card_sub.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	card_sub.add_theme_font_override("font", load(UIKit.BODY_FONT))
	card_sub.add_theme_font_size_override("font_size", 26)
	card_sub.add_theme_color_override("font_color", UIKit.INK)
	cv.add_child(card_sub)
	card.visible = false
	add_child(card)
	# Caption box.
	cap = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.055, 0.1, 0.94)
	sb.border_color = UIKit.GOLD
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	sb.content_margin_top = 12
	sb.content_margin_bottom = 14
	sb.shadow_color = Color(0, 0, 0, 0.55)
	sb.shadow_size = 12
	cap.add_theme_stylebox_override("panel", sb)
	cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	cap.add_child(v)
	var top := HBoxContainer.new()
	v.add_child(top)
	cap_title = Label.new()
	cap_title.add_theme_font_override("font", load(UIKit.HEADING_FONT))
	cap_title.add_theme_font_size_override("font_size", 22)
	cap_title.add_theme_color_override("font_color", UIKit.GOLD)
	cap_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(cap_title)
	cap_count = Label.new()
	cap_count.add_theme_font_override("font", load(UIKit.BODY_FONT))
	cap_count.add_theme_font_size_override("font_size", 15)
	cap_count.add_theme_color_override("font_color", UIKit.MUTED)
	top.add_child(cap_count)
	cap_body = Label.new()
	cap_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cap_body.add_theme_font_override("font", load(UIKit.BODY_FONT))
	cap_body.add_theme_font_size_override("font_size", 20)
	cap_body.add_theme_color_override("font_color", UIKit.INK)
	v.add_child(cap_body)
	add_child(cap)

func _draw_rects() -> void:
	for r in rects:
		var rr: Rect2 = r
		for i in 4:
			hl.draw_rect(rr.grow(4 + i * 3), Color(UIKit.GOLD, 0.22 - i * 0.05), false, 3.0)
		hl.draw_rect(rr.grow(2), Color("#ffd970"), false, 3.0)

## The screen rect of a target: a Control, a Rect2, or [TabContainer, "Tab title"].
static func rect_of(t) -> Rect2:
	if t is Rect2:
		return t
	if t is Array and t.size() == 2 and (t[0] is TabContainer or t[0] is TabBar):
		var bar: TabBar = t[0].get_tab_bar() if t[0] is TabContainer else t[0]
		for i in bar.tab_count:
			if bar.get_tab_title(i) == str(t[1]):
				var r := bar.get_tab_rect(i)
				var xf := bar.get_global_transform_with_canvas()
				return Rect2(xf * r.position, r.size * xf.get_scale())
		return Rect2()
	if t is Control and is_instance_valid(t) and t.is_visible_in_tree():
		var xf: Transform2D = t.get_global_transform_with_canvas()
		return Rect2(xf.origin, t.size * xf.get_scale())
	return Rect2()

## The first visible control under `root` whose text contains `needle` (buttons first).
static func find_text(root: Node, needle: String) -> Control:
	var best: Control = null
	for n in root.find_children("*", "Control", true, false):
		if not (n as Control).is_visible_in_tree():
			continue
		var t = n.get("text")
		if t == null or str(t).find(needle) < 0:
			continue
		if n is BaseButton:
			return n
		if best == null:
			best = n
	return best

## A box around several targets at once.
static func union(ts: Array) -> Rect2:
	var r := Rect2()
	for t in ts:
		var x := rect_of(t)
		if x.size == Vector2.ZERO:
			continue
		r = x if r.size == Vector2.ZERO else r.merge(x)
	return r

func _place_caption(pos: String, width: float) -> void:
	var vp := get_viewport().get_visible_rect().size
	cap.custom_minimum_size = Vector2(width, 0)
	cap.size = Vector2(width, 0)
	cap.reset_size()
	await get_tree().process_frame
	cap.reset_size()
	var s := cap.size
	var x := (vp.x - s.x) * 0.5
	var y := vp.y - s.y - 28
	if pos.begins_with("top"):
		y = 28
	elif pos.begins_with("mid"):
		y = (vp.y - s.y) * 0.5
	if pos.ends_with("left"):
		x = 28
	elif pos.ends_with("right"):
		x = vp.x - s.x - 28
	cap.position = Vector2(x, y)

## One step of the video: caption + highlights, then a screenshot. opts: pos, width, wait, hide (no caption).
func step(title: String, say: String, targets: Array = [], opts: Dictionary = {}) -> void:
	await get_tree().create_timer(float(opts.get("wait", 0.45))).timeout
	card.visible = false
	rects = []
	for t in targets:
		var r := rect_of(t)
		if r.size != Vector2.ZERO:
			rects.append(r)
		else:
			print("TUTORIAL WARN no rect for target in step: ", title)
	hl.queue_redraw()
	cap.visible = not opts.get("hide", false)
	cap_title.text = title
	cap_body.text = say
	cap_count.text = chapter
	await _place_caption(str(opts.get("pos", "bottom")), float(opts.get("width", 1180)))
	await _shoot(title, say, opts)

## A full-screen title card over whatever is on screen.
func title_card(title: String, sub: String, say := "", opts: Dictionary = {}) -> void:
	await get_tree().create_timer(float(opts.get("wait", 0.45))).timeout
	rects = []
	hl.queue_redraw()
	cap.visible = false
	card.visible = true
	card_title.text = title
	card_sub.text = sub
	await _shoot(title, say if say != "" else sub, opts.merged({"card": true}))
	card.visible = false

func _shoot(title: String, say: String, opts: Dictionary) -> void:
	for i in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var name := "%03d.png" % steps.size()
	get_viewport().get_texture().get_image().save_png(out.path_join(name))
	steps.append({"img": name, "title": title, "say": say, "card": bool(opts.get("card", false)), "hold": float(opts.get("hold", 0.0))})
	print("TUTORIAL step %d: %s" % [steps.size(), title])

func finish() -> void:
	var f := FileAccess.open(out.path_join("manifest.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(steps, "\t"))
	f.close()
	print("TUTORIAL done: %d steps" % steps.size())
