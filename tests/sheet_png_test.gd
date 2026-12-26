extends Node
## "Save as picture" on the character sheet (SheetPng): every premade drawn to a PNG of the right width, tall
## enough to hold the whole sheet, stitched cleanly from strips (no blank band at a seam), with a live game's
## hit points and the window's button wiring. Also writes each picture into the folder given (default user://sheet_png).
## Needs a real window (skips itself headless): Godot --path . res://tests/sheet_png_test.tscn -- [folder]

const SheetPng := preload("res://scripts/ui/sheet_png.gd")

var errors := 0

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

## Is any row band [y0, y1) a single flat colour all the way across? (a strip that failed to draw)
func _flat_band(img: Image, y0: int, y1: int) -> bool:
	var c0 := img.get_pixel(0, y0)
	for y in range(y0, y1, 3):
		for x in range(0, img.get_width(), 7):
			if not img.get_pixel(x, y).is_equal_approx(c0):
				return false
	return true

func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		print("sheet_png_test: SKIPPED (needs a window: run it without --headless)")
		get_tree().quit()
		return
	var args := OS.get_cmdline_user_args()
	var out: String = args[0] if args.size() > 0 else OS.get_user_data_dir() + "/sheet_png"
	DirAccess.make_dir_recursive_absolute(out)
	get_window().size = Vector2i(1400, 900)
	await get_tree().process_frame
	print("== premades")
	var tallest := 0
	for ch in CharacterStore.premades():
		var img = await SheetPng.render(ch, {}, self)
		if img is String:
			check(false, "%s drawn (%s)" % [ch.name, img])
			continue
		var im: Image = img
		check(im.get_width() == SheetPng.WIDTH, "%s: %d px wide" % [ch.name, im.get_width()])
		check(im.get_height() > 900, "%s: tall enough for the whole sheet (%d px)" % [ch.name, im.get_height()])
		var blank := false
		var y := SheetPng.STRIP
		while y < im.get_height() - 40:
			if _flat_band(im, y - 20, y + 20):
				blank = true
			y += SheetPng.STRIP
		check(not blank, "%s: no blank band at a strip seam" % ch.name)
		tallest = maxi(tallest, im.get_height())
		im.save_png(out + "/" + SheetPng.file_name(ch))
	check(tallest > SheetPng.STRIP, "at least one premade spans more than one strip (%d px)" % tallest)
	print("== the window's button, in a game")
	Session.start_offline("Tester", 16, 12)
	Session.auto_monsters = false
	var ch: Dictionary = CharacterStore.premades()[0]
	var cid := Session.add_character(ch, 1, Vector2i(4, 4))
	var c: Dictionary = Session.engine.C(cid)
	c.hp = 3
	var cs := CharacterSheet.new(Session.sheets[cid], {"live": c, "editable": true})
	add_child(cs)
	var found := false
	for b in cs.header_extra.get_children():
		if b is Button and "picture" in b.text:
			found = true
	check(found, "the sheet window has a Save as picture button")
	var path := out + "/live sheet"
	var err: String = await cs.save_picture(path)
	check(err == "", "save_picture works (%s)" % err)
	check(FileAccess.file_exists(path + ".png"), "\".png\" added to a name without it")
	check("Saved" in cs.export_lbl.text and cs.export_lbl.visible, "the window says where it went: " + cs.export_lbl.text)
	var bad: String = await cs.save_picture(out + "/no such folder/x.png")
	check(bad != "" and "Couldn't" in cs.export_lbl.text, "an unwritable path is reported: " + cs.export_lbl.text)
	var pr := CharacterSheet.new(Session.sheets[cid], {"live": c, "print": true})
	var txt := ""
	var stack: Array = [pr.print_root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Label or n is RichTextLabel:
			txt += n.text + "\n"
		stack.append_array(n.get_children())
	check("HP 3 /" in txt, "the picture shows live hit points")
	check("Gear" in txt and "Features" in txt and "Spells" in txt, "the picture has the Features, Spells and Gear pages")
	pr.print_root.free()
	pr.free()
	cs.close()
	print("== the Characters screen")
	var ce = load("res://scenes/characters.tscn").instantiate()
	add_child(ce)
	await get_tree().process_frame
	check(ce.pic_btn != null and not ce.pic_btn.disabled, "it has a Picture button")
	var cpath := out + "/from characters.png"
	DirAccess.remove_absolute(cpath)
	var cerr: String = await ce.save_picture(CharacterStore.premades()[0], cpath)
	check(cerr == "" and FileAccess.file_exists(cpath), "it saves the picture (%s)" % cerr)
	check("Saved" in ce.count_lbl.text, "and says so: " + ce.count_lbl.text)
	for i in 5:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(out + "/characters screen.png")
	print("sheet_png_test: %s  (pictures in %s)" % ["all passed" if errors == 0 else "%d FAILED" % errors, out])
	get_tree().quit(1 if errors > 0 else 0)
