extends RefCounted
## Saves a character sheet as one PNG picture: the header, overview, features, spells and gear laid out
## one after another on a single tall page (CharacterSheet's print mode), drawn off-screen in a SubViewport.
## A tall sheet is drawn in strips and stitched together, so it never runs into the GPU's texture limit.
## Needs a real renderer: in a headless run there is nothing to draw with, and save() says so.

const WIDTH := 1240      # pixels across (a sheet of A4/Letter at ~150 dpi)
const MARGIN := 32
const STRIP := 2048      # tallest piece drawn at once
const BG := Color("#191422")

## Draw `sheet` and write it to `path`. opts: live, advancement (as CharacterSheet takes them). `host` is any
## node in the tree (the viewport is parented to it for the few frames it takes). Returns "" on success, else why not.
static func save(sheet: Dictionary, opts: Dictionary, path: String, host: Node) -> String:
	var img = await render(sheet, opts, host)
	if img is String:
		return img
	var err: int = (img as Image).save_png(path)
	return "" if err == OK else "the file couldn't be written (%s)" % error_string(err)

## The sheet as an Image, or a String saying why it couldn't be drawn.
static func render(sheet: Dictionary, opts: Dictionary, host: Node) -> Variant:
	if DisplayServer.get_name() == "headless":
		return "pictures can't be drawn without a screen"
	if host == null or not host.is_inside_tree():
		return "nothing to draw with"
	var po := opts.duplicate()
	po.print = true
	po.editable = false
	po.pending = 0
	var cs := CharacterSheet.new(sheet, po)
	var root: VBoxContainer = cs.print_root
	cs.free()
	var frame := PanelContainer.new()
	frame.theme = UIKit.theme()
	frame.add_theme_stylebox_override("panel", UIKit.sb(BG, UIKit.GOLD, 0, 0, MARGIN))
	frame.add_child(root)
	root.add_child(UIKit.lbl("Dicehollow  ·  %s" % Time.get_date_string_from_system(), 11, UIKit.MUTED))
	var vp := SubViewport.new()
	vp.disable_3d = true
	vp.transparent_bg = false
	vp.gui_disable_input = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.size = Vector2i(WIDTH, 64)
	vp.add_child(frame)
	host.add_child(vp)
	var tree := host.get_tree()
	# Let wrapped text and fit-to-content labels settle: the height grows over a few frames, so wait until it stops.
	frame.size = Vector2(WIDTH, 0)
	var h := 0.0
	for i in 30:
		await tree.process_frame
		frame.size = Vector2(WIDTH, 0)
		var nh := frame.get_combined_minimum_size().y
		if i >= 3 and is_equal_approx(nh, h):
			break
		h = nh
	var full_h := int(ceil(h))
	frame.size = Vector2(WIDTH, full_h)
	var out := Image.create(WIDTH, full_h, false, Image.FORMAT_RGBA8)
	var y := 0
	while y < full_h:
		var piece := mini(STRIP, full_h - y)
		vp.size = Vector2i(WIDTH, piece)
		frame.position = Vector2(0, -y)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var part := vp.get_texture().get_image()
		if part == null or part.is_empty():
			vp.queue_free()
			return "the picture came out empty"
		part.convert(Image.FORMAT_RGBA8)
		out.blit_rect(part, Rect2i(0, 0, WIDTH, piece), Vector2i(0, y))
		y += piece
	vp.queue_free()
	return out

## A file name for the picture: "Pell - level 2.png".
static func file_name(sheet: Dictionary) -> String:
	return ("%s - level %d.png" % [str(sheet.get("name", "Character")), int(Rules.derive(sheet).level)]).validate_filename()
