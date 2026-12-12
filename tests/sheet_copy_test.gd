extends Node
## Copying another player's character from their sheet window (headless, ~2 s).
## Deletes the characters it saves. Exit code 1 on failure.

var fails := 0

func check(cond: bool, what: String) -> void:
	print(("ok: " if cond else "FAIL: ") + what)
	if not cond:
		fails += 1

func files() -> Array:
	return Array(DirAccess.open(CharacterStore.CHAR_DIR).get_files()).filter(func(f): return f.ends_with(".json"))

func _ready() -> void:
	var before := files()
	Session.start_offline("You", 20, 12)
	var theirs: Dictionary = CharacterStore.premades()[0].duplicate(true)
	theirs.name = "zz Shared Hero"
	theirs.id = CharacterStore.new_id()
	theirs.portrait = "zzsharetest"
	CharacterStore.register_portrait("zzsharetest", Image.create(8, 8, false, Image.FORMAT_RGBA8).save_png_to_buffer())
	var cid: String = Session.add_character(theirs, 7)
	var mine: String = Session.add_character(CharacterStore.premades()[1].duplicate(true), 1)
	Session.sheets[cid].player = "Sam"
	var battle: Node = load("res://scenes/battle.tscn").instantiate()
	add_child(battle)
	await get_tree().process_frame
	await get_tree().process_frame
	var own: CharacterSheet = battle._open_sheet(mine)
	check(own.copy_btn == null, "no copy button on your own character")
	var win: CharacterSheet = battle._open_sheet(cid)
	check(win != null and win.copy_btn != null, "another player's sheet offers the copy")
	var orig: Dictionary = Session.sheets[cid].duplicate(true)
	win.copy_btn.pressed.emit()
	var made := files().filter(func(f): return not f in before)
	check(made.size() == 1, "one character saved")
	if made.size() == 1:
		var ch: Dictionary = CharacterStore.get_character(str(made[0]).get_basename())
		check(ch.name == "zz Shared Hero" and not ch.has("player"), "same name, no longer marked as theirs")
		check(str(ch.id) != str(theirs.id), "a fresh id")
		check(Rules.derive(ch).max_hp == Rules.derive(orig).max_hp and ch.inventory.size() == orig.inventory.size(), "same build and gear")
	check(FileAccess.file_exists(CharacterStore.PORTRAIT_DIR + "/zzsharetest.png"), "the portrait is kept on disk")
	check(Session.sheets[cid] == orig, "the original is unchanged")
	check(win.copy_btn.disabled and win.export_lbl.visible, "the window says it was saved")
	check(CharacterStore.copy_shared(orig) == "zz Shared Hero (copy)", "a second copy gets its own name")
	for f in files():
		if not f in before:
			CharacterStore.delete_character(str(f).get_basename())
	DirAccess.remove_absolute(CharacterStore.PORTRAIT_DIR + "/zzsharetest.png")
	print("sheet_copy_test: %d failed" % fails)
	get_tree().quit(1 if fails > 0 else 0)
