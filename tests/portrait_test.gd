extends Node
## Portrait templates: every icon renders, picking one saves a portrait that loads like an
## uploaded image, and the character editor's gallery sets / redraws / clears it.
## Run: Godot --headless --path . res://tests/portrait_test.tscn [-- <sheet.png>]

var errors := 0

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func _ready() -> void:
	print("== templates")
	var cols := [Color("#7a5cff"), Color("#c0392b"), Color("#f2e9c9"), Color("#2e8b57")]
	var sheet := Image.create(64 * PortraitTemplates.ORDER.size(), 64 * cols.size(), false, Image.FORMAT_RGBA8)
	for i in PortraitTemplates.ORDER.size():
		var icon: String = PortraitTemplates.ORDER[i][0]
		check(PortraitTemplates.has(icon), "%s is a known icon" % icon)
		for j in cols.size():
			var img := PortraitTemplates.render(icon, cols[j], 64)
			if img == null:
				check(false, "%s renders" % icon)
				continue
			sheet.blit_rect(img, Rect2i(0, 0, 64, 64), Vector2i(i * 64, j * 64))
	for cid in PortraitTemplates.CLASS_ICON:
		check(not Data.cls(cid).is_empty(), "suggested-icon class %s exists" % cid)
		check(PortraitTemplates.has(PortraitTemplates.CLASS_ICON[cid]), "class %s maps to a real icon" % cid)
	check(PortraitTemplates.suggested({"classes": [{"id": "wizard", "level": 1}]}) == "hat", "wizards are suggested the hat")
	check(PortraitTemplates.render("nope", Color.RED) == null, "unknown icon renders nothing")

	print("== saved portrait")
	var key := PortraitTemplates.make_portrait("sword", Color("#7a5cff"))
	check(key == "tpl_sword_7a5cff", "key is deterministic (%s)" % key)
	var tex := CharacterStore.portrait_texture(key)
	check(tex != null and tex.get_width() == CharacterStore.PORTRAIT_SIZE, "portrait loads at full size")
	check(not CharacterStore.get_portrait_bytes(key).is_empty(), "portrait bytes available for network sync")

	print("== editor")
	var ed = load("res://scripts/ui/character_editor.gd").new()
	add_child(ed)
	await get_tree().process_frame
	ed.ch = Rules.new_character()
	ed.ch.classes = [{"id": "fighter", "level": 1, "subclass": ""}]
	ed.ch.color = "#c0392b"
	ed._set_template("axe")
	check(ed.ch.portrait == "tpl_axe_c0392b" and ed.ch.portrait_template == "axe", "picking an icon sets the portrait")
	check(CharacterStore.portrait_texture(ed.ch.portrait) != null, "picked portrait has a texture")
	ed.ch.color = "#2e8b57"
	ed._set_template(ed.ch.portrait_template)
	check(ed.ch.portrait == "tpl_axe_2e8b57", "colour change redraws the template")
	ed._on_portrait_file("res://icon.svg")
	check(ed.ch.portrait != "" and not ed.ch.portrait.begins_with("tpl_") and ed.ch.portrait_template == "", "uploading an image replaces the template")
	for k in [key, "tpl_axe_c0392b", "tpl_axe_2e8b57", ed.ch.portrait]:
		DirAccess.remove_absolute(CharacterStore.PORTRAIT_DIR + "/" + k + ".png")
	ed.queue_free()

	print("== class icon by default")
	var d := Rules.new_character()
	d.classes = [{"id": "wizard", "level": 1, "subclass": ""}]
	d.color = "#c0392b"
	check(PortraitTemplates.apply_default(d), "a sheet with no portrait gets one")
	check(d.portrait == "tpl_hat_c0392b" and d.portrait_template == "hat" and d.portrait_auto == true, "it is the class icon on the token colour (%s)" % d.portrait)
	check(not PortraitTemplates.apply_default(d), "applying again changes nothing")
	d.classes = [{"id": "cleric", "level": 1, "subclass": "life"}]
	d.color = "#2e8b57"
	PortraitTemplates.apply_default(d)
	check(d.portrait == "tpl_sun_2e8b57", "the automatic icon follows class and colour (%s)" % d.portrait)
	var own := {"classes": [{"id": "rogue", "level": 1}], "color": "#7a5cff", "portrait": "abc123", "portrait_template": ""}
	check(not PortraitTemplates.apply_default(own) and own.portrait == "abc123", "a player's own portrait is left alone")
	var picked := {"classes": [{"id": "rogue", "level": 1}], "color": "#7a5cff", "portrait": "tpl_crown_7a5cff", "portrait_template": "crown"}
	check(not PortraitTemplates.apply_default(picked) and picked.portrait == "tpl_crown_7a5cff", "a picked icon is left alone")
	var none := {"classes": [], "color": "#7a5cff", "portrait": ""}
	check(not PortraitTemplates.apply_default(none) and none.portrait == "", "no class, no icon (initials stay)")
	DirAccess.remove_absolute(CharacterStore.PORTRAIT_DIR + "/tpl_sun_2e8b57.png")
	CharacterStore.portrait_bytes.erase("tpl_sun_2e8b57")
	check(not CharacterStore.get_portrait_bytes("tpl_sun_2e8b57").is_empty(), "a template key nobody sent is drawn from the key")
	check(CharacterStore.get_portrait_bytes("tpl_nope_2e8b57").is_empty() and CharacterStore.get_portrait_bytes("tpl_hat_zzzzzz").is_empty(), "bad template keys draw nothing")
	var ed2 = load("res://scripts/ui/character_editor.gd").new()
	add_child(ed2)
	await get_tree().process_frame
	ed2.ch = Rules.new_character()
	ed2.ch.classes = [{"id": "monk", "level": 1, "subclass": ""}]
	ed2.ch.color = "#c0392b"
	ed2._changed()
	check(ed2.ch.portrait == "tpl_fist_c0392b" and ed2.ch.portrait_auto == true, "the editor gives a new monk the fist")
	ed2._set_template("crown")
	check(not ed2.ch.has("portrait_auto"), "picking an icon makes it the player's own")
	ed2.ch.classes = [{"id": "bard", "level": 1, "subclass": ""}]
	ed2._changed()
	check(ed2.ch.portrait == "tpl_crown_c0392b", "a picked icon survives a class change")
	ed2.queue_free()
	for k in ["tpl_hat_c0392b", "tpl_sun_2e8b57", "tpl_fist_c0392b", "tpl_crown_c0392b"]:
		DirAccess.remove_absolute(CharacterStore.PORTRAIT_DIR + "/" + k + ".png")

	print("== in game")
	Session.start_offline("Tester", 20, 12)
	var cid := Session.add_character(CharacterStore.premades()[0], 1, Vector2i(3, 3))
	check(str(Session.engine.C(cid).portrait).begins_with("tpl_" + PortraitTemplates.suggested(Session.sheets[cid]) + "_"), "a premade joins with its class icon (%s)" % Session.engine.C(cid).portrait)
	var b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().process_frame
	var pw: DialogPanel = b._open_portrait_picker(cid)
	check(pw != null, "the picker opens for your own character")
	var grid: GridContainer = null
	for n in pw.find_children("*", "GridContainer", true, false):
		if n.get_child_count() == PortraitTemplates.ORDER.size():
			grid = n
	check(grid != null and grid.get_child_count() == PortraitTemplates.ORDER.size(), "the picker shows every icon")
	var crown_i := -1
	for i in PortraitTemplates.ORDER.size():
		if PortraitTemplates.ORDER[i][0] == "crown":
			crown_i = i
	(grid.get_child(crown_i) as Button).pressed.emit()
	var tc: Dictionary = Session.engine.C(cid)
	check(str(tc.portrait).begins_with("tpl_crown_"), "clicking an icon changes the token portrait (%s)" % tc.portrait)
	check(str(Session.sheets[cid].get("portrait_template", "")) == "crown", "the sheet remembers the icon")
	check(CharacterStore.portrait_texture(tc.portrait) != null, "the new portrait has a texture")
	Session.set_portrait(cid, "../escape", "", "#ff0000")
	check(str(Session.engine.C(cid).portrait).begins_with("tpl_crown_"), "a path-like key is refused")
	DirAccess.remove_absolute(CharacterStore.PORTRAIT_DIR + "/" + str(tc.portrait) + ".png")
	pw.close()
	b.queue_free()
	Session.leave()

	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		sheet.save_png(args[0])
		print("sheet -> ", args[0])
	print("portrait_test: %s (%d errors)" % ["PASS" if errors == 0 else "FAIL", errors])
	get_tree().quit(1 if errors else 0)
