extends Control
## Title screen: manage characters, host a game as DM, join a game, or start a solo test battle.

var right: VBoxContainer
var status_lbl: Label
var rejoin_btn: Button
## The Join screen while it is up: its message line, Join and Cancel buttons.
var join_msg: Label
var join_go: Button
var join_cancel: Button
## The big Play button and the line under it ("Continue “My Adventure”" / "Start your first adventure").
var play_btn: Button
var play_sub: Label
## Phones (polish chat 6): the menu draws at the same extra size as the game (UIKit.ui_scale) and tightens up on a
## narrow or short screen; the left column scrolls if it still doesn't fit.
var menu_margin: MarginContainer
var left_col: VBoxContainer
var title_lbl: Label
var nav_btns: Array = []
var compact := false

func _ready() -> void:
	UIKit.apply_ui_scale(get_window())
	theme = UIKit.touch_theme() if UIKit.wants_touch() else UIKit.theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_fit()
	get_viewport().size_changed.connect(_fit)
	# The painted dusk landscape behind everything (TitleBackdrop).
	var bg := TitleBackdrop.new()
	add_child(bg)
	var root = UIKit.hbox(30)
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu_margin = UIKit.margin(root, 48)
	add_child(menu_margin)
	# Offsets too, not just anchors: otherwise the margin keeps its old size and squeezes the right panel.
	get_child(1).set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Left column: title and navigation (it scrolls on a short screen).
	var left = UIKit.vbox(14)
	left_col = left
	left.custom_minimum_size = Vector2(380, 0)
	var left_sc := UIKit.scroll(left)
	left_sc.name = "LeftScroll"
	left_sc.size_flags_horizontal = Control.SIZE_FILL
	root.add_child(left_sc)
	var title = UIKit.lbl("Dicehollow", 58, UIKit.GOLD)
	title_lbl = title
	title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	title.add_theme_constant_override("shadow_offset_x", 3)
	title.add_theme_constant_override("shadow_offset_y", 4)
	title.add_theme_constant_override("shadow_outline_size", 6)
	left.add_child(title)
	left.add_child(UIKit.lbl("Fantasy adventures with 5th Edition rules (2014)", 17, UIKit.MUTED))
	left.add_child(_spacer(16))
	# Play: the one big button. A first launch picks a hero; after that it carries on with the last adventure.
	play_btn = UIKit.btn("▶  Play", _play, "")
	play_btn.custom_minimum_size = Vector2(320, 72)
	play_btn.add_theme_font_size_override("font_size", 28)
	play_btn.add_theme_color_override("font_color", UIKit.GOLD)
	play_btn.add_theme_color_override("font_hover_color", Color("#ffe9a8"))
	left.add_child(play_btn)
	play_sub = UIKit.lbl("", 13, UIKit.MUTED)
	play_sub.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	play_sub.custom_minimum_size.x = 320
	left.add_child(play_sub)
	_refresh_play()
	left.add_child(_spacer(6))
	for item in [["Adventures", _show_adventure, "Your saved adventures: continue one, load a save, or start a new one."],
			["Characters", _show_characters, "Make and edit characters, or try one out in a practice fight."],
			["Play with friends", _show_friends, "Host a game as the Dungeon Master, or join a friend's game over the network."],
			["Options", _show_options, "Sound, beginner tips, the dice tray and update checks."],
			["Quit", func(): get_tree().quit(), ""]]:
		var b = UIKit.btn(item[0], item[1], item[2])
		nav_btns.append(b)
		b.custom_minimum_size = Vector2(320, 44)
		b.add_theme_font_size_override("font_size", 18)
		left.add_child(b)
	left.add_child(_spacer(16))
	status_lbl = UIKit.lbl("", 14, UIKit.MUTED)
	status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	left.add_child(status_lbl)
	Session.status.connect(_on_status)
	Session.joined.connect(_on_joined)
	Session.join_failed.connect(_on_join_failed)
	if Session.last_end_reason != "":
		status_lbl.text = Session.last_end_reason
		Session.last_end_reason = ""
	# The connection to the DM dropped: one click to go straight back in.
	if Session.last_end_kind == "drop" and not Session.last_join.is_empty():
		rejoin_btn = UIKit.btn("↻ Rejoin the game", _rejoin, "Join %s again with the same name and character" % Session._join_where())
		rejoin_btn.custom_minimum_size = Vector2(320, 40)
		left.add_child(rejoin_btn)
	var ver_row := UIKit.hbox(10)
	ver_row.add_child(UIKit.lbl("Version " + Session.VERSION, 12, UIKit.MUTED))
	var log_btn := UIKit.btn("📜 What's new", _show_changelog, "Changelog: the notes from every Dicehollow release on GitHub")
	log_btn.flat = true
	log_btn.add_theme_font_size_override("font_size", 12)
	log_btn.add_theme_color_override("font_color", UIKit.GOLD)
	ver_row.add_child(log_btn)
	left.add_child(ver_row)
	# Right column: context panel.
	right = UIKit.vbox(10)
	UIKit.expand(right, true, true)
	# See-through, so the backdrop's castle and moon show behind it.
	var rp = UIKit.panel(UIKit.margin(right, 16), Color(UIKit.PANEL, 0.78))
	UIKit.expand(rp, true, true)
	root.add_child(rp)
	_show_welcome()
	# Armory chat 19: back from the World Painter's ▶ Set out: a new adventure in the world it saved.
	if WorldPainter.chosen != "":
		new_world = WorldPainter.chosen
		WorldPainter.chosen = ""
		_show_new_adventure()
	_apply_compact(UIKit.is_compact(get_viewport_rect().size))
	# The DM's 📺 table view (Session "table view"): this window goes straight into the DM's game, no questions.
	if not Session.watching and Session.start_watch_from_args():
		status_lbl.text = "📺 Opening the table view…"
		return
	Music.follow({})
	Updater.cleanup_old()
	if not Updater.checked and Updater.should_check():
		var up := _updater()
		up.update_available.connect(_offer_update)
		up.check()

var updater: Updater
var update_win: DialogPanel

func _updater() -> Updater:
	if updater == null:
		updater = Updater.new()
		add_child(updater)
	return updater

## Ask whether to update to a newer release (unless the player skipped that version).
func _offer_update(info: Dictionary, forced := false) -> void:
	if not forced and Updater.skipped_version() == str(info.version):
		return
	if is_instance_valid(update_win):
		update_win.queue_free()
	update_win = DialogPanel.new("Update available", Vector2(620, 560))
	add_child(update_win)
	var b := update_win.body
	b.add_child(DialogPanel.wrap_lbl("Dicehollow %s is out. You have %s." % [info.tag, Session.VERSION], 17, UIKit.GOLD))
	b.add_child(DialogPanel.wrap_lbl("Everyone in a multiplayer game needs the same version: the DM turns away players on a different one.", 13))
	if str(info.notes) != "":
		var notes := UIKit.rich(str(info.notes), false)
		notes.custom_minimum_size = Vector2(0, 160)
		UIKit.expand(notes, true, true)
		b.add_child(notes)
	else:
		var gap := Control.new()
		UIKit.expand(gap, true, true)
		b.add_child(gap)
	var bar := ProgressBar.new()
	bar.visible = false
	bar.custom_minimum_size = Vector2(0, 22)
	b.add_child(bar)
	var msg := DialogPanel.wrap_lbl("", 13)
	msg.visible = false
	b.add_child(msg)
	b.add_child(UIKit.check("Check for updates when Dicehollow starts", Updater.check_enabled(),
		func(on): Updater.set_check_enabled(on)))
	var row := UIKit.hbox(10)
	b.add_child(row)
	var self_update := Updater.can_self_update() and str(info.asset_url) != ""
	var go := UIKit.btn("Update now")
	var later := UIKit.btn("Not now", update_win.close, "Ask again next time Dicehollow starts")
	var skip := UIKit.btn("Skip this version", func():
		Updater.skip_version(str(info.version))
		update_win.close(), "Don't ask about %s again (you'll still hear about later versions)" % info.tag)
	if self_update:
		go.tooltip_text = "Download %s and replace this copy of Dicehollow" % info.tag
		go.pressed.connect(func():
			go.disabled = true
			skip.disabled = true
			later.text = "Cancel"
			bar.visible = true
			msg.visible = true
			msg.text = "Starting download…"
			var up := _updater()
			up.progress.connect(func(f, t):
				bar.value = f * 100.0
				msg.text = t)
			up.install_failed.connect(func(e):
				msg.text = e + " You can download it from the release page instead."
				msg.add_theme_color_override("font_color", UIKit.BAD)
				later.text = "Close"
				go.text = "Open release page"
				go.disabled = false
				for c in go.pressed.get_connections():
					go.pressed.disconnect(c.callable)
				go.pressed.connect(func(): OS.shell_open(str(info.page))))
			up.installed.connect(func():
				msg.text = "Dicehollow %s is installed. Restart to use it." % info.tag
				later.text = "Restart later"
				go.text = "Restart now"
				go.disabled = false
				for c in go.pressed.get_connections():
					go.pressed.disconnect(c.callable)
				go.pressed.connect(up.restart))
			up.install(info))
	elif OS.has_feature("android") and str(info.asset_url) != "":
		go.text = "Download update"
		go.tooltip_text = "Downloads the new APK; Android then asks to install it over this copy"
		var how := DialogPanel.wrap_lbl("Your browser downloads the update. Open it when it finishes and tap Update: your characters and saved games stay. If Android blocks it, allow installs from your browser once.", 13)
		b.add_child(how)
		b.move_child(how, row.get_index())
		go.pressed.connect(func():
			OS.shell_open(str(info.asset_url))
			update_win.close())
	else:
		go.text = "Open download page"
		go.tooltip_text = "Opens the release page in your browser"
		go.pressed.connect(func():
			OS.shell_open(str(info.page))
			update_win.close())
	# Closing the window mid-download (Cancel) stops the download.
	update_win.closed.connect(func():
		if updater != null and updater.is_busy():
			updater.queue_free()
			updater = null)
	go.custom_minimum_size = Vector2(0, 40)
	UIKit.expand(go)
	row.add_child(go)
	row.add_child(later)
	row.add_child(skip)

var changelog_win: DialogPanel

## The changelog window: the last fetched notes straight away, then GitHub's current list.
func _show_changelog() -> void:
	if is_instance_valid(changelog_win):
		changelog_win.queue_free()
	changelog_win = DialogPanel.new("What's new in Dicehollow", Vector2(720, 640))
	add_child(changelog_win)
	var b := changelog_win.body
	var msg := DialogPanel.wrap_lbl("Fetching release notes from GitHub…", 13)
	b.add_child(msg)
	var notes := UIKit.rich(Updater.cached_changelog(), false)
	UIKit.expand(notes, true, true)
	b.add_child(notes)
	var row := UIKit.hbox(10)
	b.add_child(row)
	var page := UIKit.btn("Open releases page", func(): OS.shell_open("https://github.com/" + Updater.REPO + "/releases"),
		"Opens the GitHub releases page in your browser")
	UIKit.expand(page)
	row.add_child(page)
	row.add_child(UIKit.btn("Close", changelog_win.close))
	var win := changelog_win
	var up := _updater()
	for sig in [up.changelog_ready, up.changelog_failed]:   # drop handlers from an earlier window
		for c in sig.get_connections():
			sig.disconnect(c.callable)
	up.changelog_ready.connect(func(bb):
		if is_instance_valid(win):
			msg.visible = false
			notes.text = bb, CONNECT_ONE_SHOT)
	up.changelog_failed.connect(func(e):
		if is_instance_valid(win):
			msg.text = e + (" Showing the notes from last time." if notes.text != "" else " Try again later, or open the releases page.")
			msg.add_theme_color_override("font_color", UIKit.BAD), CONNECT_ONE_SHOT)
	up.fetch_changelog()

func _spacer(h: int) -> Control:
	var c = Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c

func _show_welcome() -> void:
	UIKit.clear(right)
	right.add_child(UIKit.header("Welcome, adventurer"))
	var one := UIKit.lbl("Explore an endless land, fight, loot, level up. Press Play.", 18)
	one.autowrap_mode = TextServer.AUTOWRAP_WORD
	right.add_child(one)
	right.add_child(_spacer(8))
	# The longer story, for DMs and veterans: folded away by default.
	var more := UIKit.section(right, "How Dicehollow works", "menu.about", false)
	var r = UIKit.rich("""• [b]Play[/b] starts a solo adventure, like a computer RPG: no Dungeon Master needed. Towns, wilds and caves go on forever; townsfolk give quests; fights start when monsters spot you; XP comes as you go, and the game saves itself.

• [b]Characters[/b]: build heroes of any 2014 race, class and subclass (Artificer, Twilight and Peace clerics, Scribes and Chronurgy wizards too), with multiclassing, and give them a portrait.

• [b]Play with friends[/b]: the Dungeon Master hosts a game, paints a battle map, drops monsters from the bestiary and runs combat; players join with the DM's address.

• On your turn, click a square to move, click an action on the bar, then a target. Attack rolls, saving throws, damage, resistances, concentration and reactions (Shield, Counterspell, opportunity attacks…) resolve automatically. Click a chest, door or body to use it.

• Monsters play themselves (or the DM takes control), and [b]Auto Turn[/b] lets the AI play a turn for you.""", true)
	more.add_child(r)

## The main menu's Play: a first launch picks a hero for a new adventure; afterwards it continues the adventure
## played last.
func _play() -> void:
	var saved: Array = CharacterStore.list_adventures()
	if saved.is_empty():
		_show_new_adventure()
	else:
		_continue_adventure(str(saved[0]))

## The line under Play says what it will do.
func _refresh_play() -> void:
	if play_btn == null:
		return
	var saved: Array = CharacterStore.list_adventures()
	if saved.is_empty():
		play_sub.text = "Start your first adventure"
		play_btn.tooltip_text = "Pick a hero and set out: no setup needed"
	else:
		play_sub.text = "Continue \"%s\"" % str(saved[0])
		play_btn.tooltip_text = "Carry on with \"%s\" from where it last saved. Adventures lists the others, and starts new ones." % str(saved[0])

## Characters: the editor, or a practice fight to try characters out (the old Solo Test Battle).
func _show_characters() -> void:
	UIKit.clear(right)
	right.add_child(UIKit.header("Characters"))
	for item in [["✎  Make and edit characters", _open_characters, "Build heroes step by step, change their gear and spells, give them portraits, sort them into folders."],
			["⚔  Test a character", _show_solo, "A practice fight against a sample group of monsters, with any of your characters. Nothing is saved."]]:
		var b := UIKit.btn(item[0], item[1], item[2])
		b.custom_minimum_size = Vector2(0, 52)
		b.add_theme_font_size_override("font_size", 18)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		right.add_child(b)
		var d := UIKit.lbl(item[2], 14, UIKit.MUTED)
		d.autowrap_mode = TextServer.AUTOWRAP_WORD
		right.add_child(d)
		right.add_child(_spacer(6))

## Play with friends: host a game as the DM, or join one.
func _show_friends() -> void:
	UIKit.clear(right)
	right.add_child(UIKit.header("Play with friends"))
	for item in [["👑  Host a game (Dungeon Master)", _show_host, "Run the game for your friends: build maps, place monsters, run combat. They join with your address."],
			["🔗  Join a game", _show_join, "Join a friend's game over the network with one of your characters. Ask the DM for the address."]]:
		var b := UIKit.btn(item[0], item[1], item[2])
		b.custom_minimum_size = Vector2(0, 52)
		b.add_theme_font_size_override("font_size", 18)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		right.add_child(b)
		var d := UIKit.lbl(item[2], 14, UIKit.MUTED)
		d.autowrap_mode = TextServer.AUTOWRAP_WORD
		right.add_child(d)
		right.add_child(_spacer(6))

## Options: the per-player settings that also live in the game's ☰ View menu, gathered in one place.
func _show_options() -> void:
	UIKit.clear(right)
	right.add_child(UIKit.header("Options"))
	var cfg := ConfigFile.new()
	cfg.load("user://settings.cfg")
	var vol := UIKit.hbox(10)
	var vl := UIKit.lbl("Sound volume", 15, UIKit.MUTED)
	vl.custom_minimum_size = Vector2(160, 0)
	vol.add_child(vl)
	var sl := HSlider.new()
	sl.min_value = 0.0
	sl.max_value = 1.0
	sl.step = 0.05
	sl.value = Sfx.volume
	sl.custom_minimum_size = Vector2(220, 0)
	sl.value_changed.connect(func(v): Sfx.set_volume(v))
	vol.add_child(sl)
	right.add_child(vol)
	right.add_child(UIKit.check("Mute sound", Sfx.muted, func(on): Sfx.set_muted(on)))
	var mvol := UIKit.hbox(10)
	var mvl := UIKit.lbl("Music volume", 15, UIKit.MUTED)
	mvl.custom_minimum_size = Vector2(160, 0)
	mvol.add_child(mvl)
	var msl := HSlider.new()
	msl.name = "MusicVolume"
	msl.min_value = 0.0
	msl.max_value = 1.0
	msl.step = 0.05
	msl.value = Music.volume
	msl.custom_minimum_size = Vector2(220, 0)
	msl.tooltip_text = "Music and the ambient sounds under it (wind, birds, crickets, cave drips)."
	msl.value_changed.connect(func(v): Music.set_volume(v))
	mvol.add_child(msl)
	right.add_child(mvol)
	right.add_child(UIKit.check("Mute music", Music.muted, func(on): Music.set_muted(on)))
	# Interface size (polish chat 6): Automatic draws bigger on a phone so buttons are about 6 mm tall.
	var scale_opt := UIKit.option(UIKit.UI_SCALES, UIKit.ui_scale_setting(), func(v):
		UIKit.set_ui_scale_setting(float(v))
		UIKit.apply_ui_scale(get_window())
		theme = UIKit.touch_theme() if UIKit.wants_touch() else UIKit.theme()
		_show_options.call_deferred())
	scale_opt.name = "InterfaceSize"
	scale_opt.tooltip_text = "How big the menus and the game screen draw. Automatic is 100%% on a computer and bigger on a phone (about %d%% on this screen)." % roundi(UIKit.auto_scale() * 100.0)
	_form_row(right, "Interface size", scale_opt)
	var tex := UIKit.check("Textured ground on the map (turn off on a slow phone)", TerrainArt.enabled(), func(on): TerrainArt.set_enabled(on))
	tex.name = "TexturedGround"
	right.add_child(tex)
	var save_ui := func(key: String, v):
		var c3 := ConfigFile.new()
		c3.load("user://settings.cfg")
		c3.set_value("ui", key, v)
		c3.save("user://settings.cfg")
	var three := UIKit.check("Show the map in 3D" + (" (☰ View changes it during a game)" if OS.has_feature("mobile") else " (V changes it during a game)"), bool(cfg.get_value("ui", "view_3d", false)), func(on): save_ui.call("view_3d", on))
	three.name = "View3D"
	right.add_child(three)
	var q3 := UIKit.option([[-1, "Automatic"], [0, "Low (fastest)"], [1, "Medium"], [2, "High (shadows)"]], int(cfg.get_value("ui", "view_quality", -1)), func(v): save_ui.call("view_quality", int(v)))
	q3.name = "Quality3D"
	q3.tooltip_text = "Automatic starts at High on a computer and Low on a phone, and draws more simply by itself when frames are slow."
	_form_row(right, "3D quality", q3)
	right.add_child(UIKit.check("Beginner tips (the turn guide and one-line hints)", bool(cfg.get_value("ui", "tips", true)), func(on):
		var c := ConfigFile.new()
		c.load("user://settings.cfg")
		c.set_value("ui", "tips", on)
		c.save("user://settings.cfg")))
	right.add_child(UIKit.check("Roll results by the token (\"d20 14 + 5 = 19 vs AC 15: Hit\")", Hints.toast_on(), func(on): Hints.set_toast(on)))
	var again := UIKit.btn("Show the hints and the intro again", func():
		Hints.reset()
		_show_error("Done: every hint shows again, and your next new adventure starts with the intro."), "Forget which one-line hints you've seen, and offer the guided intro on your next new adventure.")
	again.name = "HintsAgain"
	right.add_child(again)
	_form_row(right, "Dice tray", UIKit.option([["all", "Show everyone's rolls"], ["mine", "Show my rolls"], ["off", "Off"]], DiceTray.mode(), func(id): DiceTray.set_mode(str(id))))
	right.add_child(UIKit.check("Look for updates when the game starts", Updater.check_enabled(), func(on): Updater.set_check_enabled(on)))
	var note := UIKit.lbl("More switches (panels, the classic action bar, Admin mode in solo adventures) are in the game's ☰ View menu.", 13, UIKit.MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD
	right.add_child(note)
	var cr := UIKit.btn("Credits", _show_credits, "Who made what: the fonts' licences, and how the art and sound are made.")
	cr.name = "Credits"
	right.add_child(cr)

## Credits: the bundled fonts with their licences (SIL Open Font License), and a note that every picture and sound
## in the game is made in code.
func _show_credits() -> void:
	UIKit.clear(right)
	right.add_child(UIKit.header("Credits"))
	var body := UIKit.vbox(8)
	var sc := UIKit.scroll(body)
	UIKit.expand(sc, true, true)
	right.add_child(sc)
	var para := func(t: String, size := 15, col := UIKit.INK) -> void:
		var l := UIKit.lbl(t, size, col)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD
		body.add_child(l)
	para.call("Dicehollow", 20, UIKit.GOLD)
	para.call("Built with the Godot Engine (MIT licence, godotengine.org).", 14)
	para.call("Art, music and sound", 18, UIKit.GOLD)
	para.call("Every map texture, token, prop, sound effect, music loop and ambient sound is drawn or synthesised by the game's own code at run time. There are no image or audio files.", 14)
	para.call("3D models", 18, UIKit.GOLD)
	para.call("Most of the 3D view is built by the game's code too. 39 of its models (furniture, barrels, crates and other small things) are made from five free kits by Kay Lousberg (KayKit, kaylousberg.com): Dungeon Remastered, Halloween Bits, Medieval Hexagon Pack, Furniture Bits and Restaurant Bits. All five are CC0 1.0, public domain. Thank you, Kay.", 14)
	para.call("Fonts", 18, UIKit.GOLD)
	for f in CREDIT_FONTS:
		para.call("%s: %s" % [f[0], f[1]], 14)
		var txt := FileAccess.get_file_as_string(f[2])
		if txt != "":
			var lic := UIKit.rich("[font_size=11]" + txt.replace("[", "[lb]") + "[/font_size]", true)
			lic.name = "Licence" + str(f[0]).replace(" ", "")
			body.add_child(lic)
	var back := UIKit.btn("← Back to Options", _show_options)
	right.add_child(back)

const CREDIT_FONTS := [
	["Cinzel", "Copyright 2020 The Cinzel Project Authors (github.com/NDISCOVER/Cinzel). SIL Open Font License 1.1.", "res://assets/fonts/Cinzel-OFL.txt"],
	["Source Sans 3", "Copyright 2010-2020 Adobe, with Reserved Font Name 'Source'. SIL Open Font License 1.1.", "res://assets/fonts/SourceSans3-OFL.txt"]]

func _form_row(parent: Control, label: String, ctrl: Control) -> Control:
	var h = UIKit.hbox(10)
	var l = UIKit.lbl(label, 15, UIKit.MUTED)
	l.custom_minimum_size = Vector2(160, 0)
	h.add_child(l)
	UIKit.expand(ctrl)
	h.add_child(ctrl)
	parent.add_child(h)
	return ctrl

func _show_host() -> void:
	UIKit.clear(right)
	right.add_child(UIKit.header("Host a Game"))
	right.add_child(UIKit.lbl("You'll be the Dungeon Master. Players join with your address and port (the Party tab shows them once you're hosting).", 14, UIKit.MUTED))
	var hs := Session.host_settings()
	var dm_name: LineEdit = _form_row(right, "Your name", UIKit.line("Dungeon Master"))
	if str(hs.name) != "":
		dm_name.text = str(hs.name)
	var gname: LineEdit = _form_row(right, "Game name", UIKit.line("The Sunless Citadel"))
	var port: SpinBox = _form_row(right, "Port", UIKit.spin(1024, 65535, int(hs.port)))
	var pw: LineEdit = _secret_row("Password (optional)", "No password: anyone with the address can join")
	var w: SpinBox = _form_row(right, "Map width (squares)", UIKit.spin(8, BgAlign.MAX_MAP_W, 28))
	var h: SpinBox = _form_row(right, "Map height (squares)", UIKit.spin(8, BgAlign.MAX_MAP_H, 18))
	# Hosting a game again under the same name carries on where it was left: its scenes, its characters as
	# they stood, the shop, the table's settings and its password.
	var book_lbl = UIKit.lbl("", 13, UIKit.MUTED)
	book_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	right.add_child(book_lbl)
	var rested = UIKit.check("Start everyone rested (a long rest for each character as it comes back)", false)
	rested.tooltip_text = "Off: the game resumes exactly as it was left, wounds, spent slots and all.\nOn: each character gets a normal long rest as it comes back in (full hit points and slots, half its hit dice, one level of exhaustion off). Monsters on the map are not healed."
	rested.visible = false
	right.add_child(rested)
	# Older copies of the saved game (backups, the start of the last session): put one back.
	var restore_btn := UIKit.btn("⏪ Restore an older copy…", func(): pass,
		"Put this game back as it was at an earlier save: one of the last three backups, or the start of the last session. The save you replace is kept, so you can change your mind.")
	restore_btn.visible = false
	right.add_child(restore_btn)
	var filled := [""]   # the password the last saved game filled in (so typing over it isn't undone)
	var show_book := func(t: String):
		var sum: Dictionary = CharacterStore.campaign_summary(t)
		book_lbl.text = saved_game_text(sum)
		book_lbl.visible = not sum.is_empty()
		restore_btn.visible = CharacterStore.has_campaign_backups(t)
		rested.visible = not sum.is_empty() and not sum.characters.is_empty()
		if not rested.visible:
			rested.button_pressed = false
		if pw.text == filled[0]:
			pw.text = str(sum.get("password", ""))
			filled[0] = pw.text
	gname.text_changed.connect(show_book)
	show_book.call(gname.text)
	restore_btn.pressed.connect(func(): _show_restore(gname.text, func(): show_book.call(gname.text)))
	# Moving a game between computers: one file with everything in it (CharacterStore.export_campaign).
	var xrow = UIKit.hbox(6)
	xrow.add_child(UIKit.expand(UIKit.btn("📥 Import a campaign file…", func():
		_pick_file(FileDialog.FILE_MODE_OPEN_FILE, "", func(path):
			var d := CharacterStore.read_campaign_export(path)
			if d.is_empty():
				_show_error("That file can't be imported: %s." % CharacterStore.export_error)
				return
			var nm := CharacterStore.free_campaign_name(str(d.get("name", path.get_file().get_basename())))
			if not CharacterStore.import_campaign(path, nm):
				_show_error("Importing failed: %s." % CharacterStore.export_error)
				return
			gname.text = nm
			show_book.call(nm)
			_show_error("Imported as \"%s\". Start Hosting to play it." % nm)), "Bring in a game exported from another computer (a .%s file)" % CharacterStore.EXPORT_EXT)))
	xrow.add_child(UIKit.expand(UIKit.btn("📤 Export this game…", func():
		if CharacterStore.campaign_summary(gname.text).is_empty():
			_show_error("There is no saved game called \"%s\" to export." % gname.text)
			return
		_pick_file(FileDialog.FILE_MODE_SAVE_FILE, "%s.%s" % [gname.text.validate_filename(), CharacterStore.EXPORT_EXT], func(path):
			if CharacterStore.export_campaign(gname.text, path):
				_show_error("Exported \"%s\" to %s." % [gname.text, path])
			else:
				_show_error("Couldn't export: %s." % CharacterStore.export_error)), "Write the saved game named above to one file, to move it to another computer")))
	right.add_child(xrow)
	var upnp = UIKit.check("Open the port on my router automatically (UPnP)", bool(hs.upnp))
	upnp.tooltip_text = "For players outside your home. Dicehollow asks your router to let them in on this port while you host, and closes it again when you leave.\nIf your router can't, the Party tab says why and what to do instead (port forwarding or Tailscale)."
	right.add_child(upnp)
	var ips = UIKit.lbl("Players in your home join with: " + ", ".join(_ip_labels()), 13, UIKit.MUTED)
	ips.autowrap_mode = TextServer.AUTOWRAP_WORD
	right.add_child(ips)
	var go = UIKit.btn("Start Hosting", func():
		if Session.host(dm_name.text, gname.text, int(port.value), int(w.value), int(h.value), pw.text, upnp.button_pressed) == OK:
			Session.save_host_settings({"name": dm_name.text, "port": int(port.value), "upnp": upnp.button_pressed})
			Session.start_rested = rested.button_pressed
			Session.open_campaign(gname.text)
			get_tree().change_scene_to_file("res://scenes/battle.tscn"))
	go.custom_minimum_size = Vector2(0, 44)
	right.add_child(go)

var restore_win: DialogPanel

## The ⏪ Restore window: each older copy of the game with when it was saved, and a button to put it back.
## `done` runs after a restore (the host screen reads the game again).
func _show_restore(game: String, done: Callable) -> void:
	if is_instance_valid(restore_win):
		restore_win.queue_free()
	restore_win = DialogPanel.new("⏪ Restore \"%s\"" % game, Vector2(640, 460))
	add_child(restore_win)
	var b := restore_win.body
	b.add_child(DialogPanel.wrap_lbl("The game is saved every few minutes and when a fight ends. These are the older copies kept beside it. Restoring one replaces the current save; the current save is kept as \"the save replaced by the last restore\", so you can switch back.", 13))
	var win := restore_win
	for bk in CharacterStore.campaign_backups(game):
		var row := UIKit.hbox(8)
		var what := "%s — saved %s" % [str(bk.label), UIKit.when_text(int(bk.saved))]
		var bits: Array = []
		if int(bk.scenes) > 1:
			bits.append("%d scenes" % int(bk.scenes))
		if int(bk.characters) > 0:
			bits.append("%d character%s" % [int(bk.characters), "" if int(bk.characters) == 1 else "s"])
		if not bits.is_empty():
			what += " (%s)" % ", ".join(bits)
		var l := UIKit.lbl(what, 14)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		UIKit.expand(l)
		row.add_child(l)
		var file := str(bk.file)
		row.add_child(UIKit.btn("Restore", func():
			if CharacterStore.restore_campaign_backup(game, file):
				_show_error("\"%s\" is back as it was %s." % [game, UIKit.when_text(int(bk.saved))])
			else:
				_show_error("Couldn't restore: %s." % CharacterStore.campaign_error)
			if is_instance_valid(win):
				win.close()
			done.call(), "Put the game back to this copy"))
		b.add_child(row)
	b.add_child(UIKit.btn("Close", restore_win.close))

## A password row: dots, and an eye button beside the box to show what was typed.
func _secret_row(label: String, placeholder: String) -> LineEdit:
	var le := UIKit.line("", placeholder)
	le.secret = true
	_form_row(right, label, le)
	var eye := UIKit.btn("👁", func(): pass, "Show or hide the password")
	eye.toggle_mode = true
	eye.toggled.connect(func(on): le.secret = not on)
	le.get_parent().add_child(eye)
	return le

## What the host screen says about a game saved under the name typed in (CharacterStore.campaign_summary).
static func saved_game_text(sum: Dictionary) -> String:
	if sum.is_empty():
		return ""
	var text := "Saved game found, last played %s." % UIKit.when_text(int(sum.get("saved", 0))) if int(sum.get("saved", 0)) > 0 else "Saved game found."
	var n := int(sum.get("scenes", 0))
	if str(sum.get("at", "")) != "":
		text += " It resumes at %s%s." % [str(sum.at), (" (%d scenes)" % n) if n > 1 else ""]
	var names: Array = []
	for ch in sum.get("characters", []):
		names.append("%s L%d%s" % [str(ch.name), int(ch.level), (" (%s)" % str(ch.player)) if str(ch.player) != "" else ""])
	if not names.is_empty():
		text += "\nCharacters: %s. Each comes back as it was left when its player joins with it." % ", ".join(names)
	if str(sum.get("password", "")) != "":
		text += "\nIt has a password (filled in below)."
	if str(sum.get("from", "")) != "":
		text += "\n⚠ The newest save can't be read. The game will resume from an older copy (%s)." % str(sum.from)
	return text

## This machine's addresses, Tailscale ones marked.
func _ip_labels() -> Array:
	var out: Array = []
	for ip in Session.local_addresses():
		out.append(ip + (" (Tailscale)" if Session.is_tailscale(ip) else ""))
	return out if not out.is_empty() else ["127.0.0.1 (this computer only)"]

func _all_characters() -> Array:
	var chars = CharacterStore.list_characters()
	for p in CharacterStore.premades():
		p.name = "[Premade] " + p.name
		chars.append(p)
	for p in starter_heroes():
		chars.append(p.duplicate(true))
	return chars

## The character pickers (Join, Solo, Adventure) list `chars` (from _all_characters) in the same folders,
## order and favourites as the Characters screen: [{title, folder: bool, items: [index into chars]}], empty
## folders left out, premades last in a group of their own. With no folders at all the saved characters
## come under "Your characters".
static func picker_groups(chars: Array, lib: Dictionary) -> Array:
	var saved: Array = []
	var where := {}
	var premade: Array = []
	var starter: Array = []
	for i in chars.size():
		if chars[i].has("starter") and str(chars[i].get("id", "")) == "":
			starter.append(i)
		elif str(chars[i].get("id", "")) == "":
			premade.append(i)
		else:
			saved.append(chars[i])
			where[str(chars[i].id)] = i
	var out: Array = []
	for g in CharacterLibrary.groups(saved, lib, "", str(lib.get("sort", "name")), "folder"):
		if g.chars.is_empty():
			continue
		out.append({"title": g.title, "folder": g.folder, "items": g.chars.map(func(c): return where[str(c.id)])})
	if out.size() == 1 and not out[0].folder:
		out[0].title = "Your characters"
	if not starter.is_empty():
		out.append({"title": "Starter heroes (level 1)", "folder": false, "items": starter})
	if not premade.is_empty():
		out.append({"title": "Premades", "folder": false, "items": premade})
	return out

## How a character reads in a picker: ★ for a favourite, then name and classes.
static func picker_label(ch: Dictionary, lib: Dictionary) -> String:
	var star := "★ " if CharacterLibrary.is_favorite(lib, str(ch.get("id", ""))) else ""
	return "%s%s — %s" % [star, ch.name, Rules.class_summary(ch)]

## A drop-down of `chars` split by folder (separators carry the folder names). Metadata = index into chars;
## `none` adds a "None" entry (-1) at the top. Calls cb(index).
static func character_option(chars: Array, selected: int, cb: Callable, none := false) -> OptionButton:
	var o := OptionButton.new()
	var lib := CharacterLibrary.load_lib()
	if none:
		o.add_item("None")
		o.set_item_metadata(0, -1)
	for g in picker_groups(chars, lib):
		o.add_separator(str(g.title))
		for i in g.items:
			o.add_item(picker_label(chars[i], lib))
			o.set_item_metadata(o.item_count - 1, i)
	for k in o.item_count:
		if not o.is_item_separator(k) and o.get_item_metadata(k) == selected:
			o.select(k)
			break
	if o.selected < 0 or o.is_item_separator(o.selected):
		for k in o.item_count:
			if not o.is_item_separator(k):
				o.select(k)
				break
	o.item_selected.connect(func(k): cb.call(int(o.get_item_metadata(k))))
	return o

## Tick boxes for `chars` under foldable folder headings (open/closed remembered like the Characters
## screen's sections). `picks` (indices) is changed in place as boxes are ticked.
static func character_checklist(chars: Array, picks: Array) -> VBoxContainer:
	var list := UIKit.vbox(4)
	var lib := CharacterLibrary.load_lib()
	var groups := picker_groups(chars, lib)
	for g in groups:
		var box: VBoxContainer = list
		if groups.size() > 1:
			box = UIKit.section(list, "%s  (%d)" % [g.title, g.items.size()], "pick_" + str(g.title), true)
		for i in g.items:
			var idx: int = i
			box.add_child(UIKit.check(picker_label(chars[idx], lib), idx in picks, func(p):
				if p and not idx in picks: picks.append(idx)
				elif not p: picks.erase(idx)))
	return list

## Index of the character saved with this id (or, for a premade, this name) in `chars`; -1 if it's gone.
static func find_character(chars: Array, id: String, nm: String) -> int:
	for i in chars.size():
		if id != "" and str(chars[i].get("id", "")) == id:
			return i
	for i in chars.size():
		if nm != "" and str(chars[i].name).replace("[Premade] ", "") == nm and str(chars[i].get("id", "")) == "":
			return i
	return -1

## "1.2.3.4:7777" typed into the address box: the address and the port.
static func split_address(text: String, port: int) -> Array:
	var t := text.strip_edges()
	var i := t.rfind(":")
	if i > 0 and t.count(":") == 1 and t.substr(i + 1).is_valid_int():
		return [t.substr(0, i), clampi(t.substr(i + 1).to_int(), 1, 65535)]
	return [t, port]

func _show_join() -> void:
	UIKit.clear(right)
	right.add_child(UIKit.header("Join a Game"))
	var chars = _all_characters()
	if chars.is_empty():
		right.add_child(UIKit.lbl("Create a character first.", 15, UIKit.BAD))
		return
	# The last join that worked fills the form in.
	var js := Session.join_settings()
	var pname: LineEdit = _form_row(right, "Your name", UIKit.line(str(js.name) if str(js.name) != "" else "Player"))
	var ip: LineEdit = _form_row(right, "DM's address", UIKit.line(str(js.ip) if str(js.ip) != "" else "127.0.0.1"))
	ip.tooltip_text = "The address the DM gives you (the Party tab shows it to them). You can paste address:port here."
	var port: SpinBox = _form_row(right, "Port", UIKit.spin(1024, 65535, int(js.port)))
	var pw: LineEdit = _secret_row("Password", "Only if the DM set one")
	pw.text = str(js.password)
	var first := maxi(0, find_character(chars, str(js.char), str(js.char_name)))
	var sel = [first]
	var main_opt: OptionButton = _form_row(right, "Character", character_option(chars, first, func(i): sel[0] = i))
	sel[0] = int(main_opt.get_selected_metadata())
	# More characters, played from this machine (a friend at the table without a computer): each comes along
	# unless the DM has switched off "Players may bring more than one character".
	var more: Array = []   # indices into chars
	var ex_ids: PackedStringArray = str(js.extra).split("|", false)
	var ex_names: PackedStringArray = str(js.extra_name).split("|", false)
	for k in maxi(ex_ids.size(), ex_names.size()):
		var idx := find_character(chars, ex_ids[k] if k < ex_ids.size() else "", ex_names[k] if k < ex_names.size() else "")
		if idx >= 0 and idx != sel[0] and not idx in more and more.size() < Session.MAX_CHARS - 1:
			more.append(idx)
	var more_box := UIKit.vbox(6)
	var fill_more := [Callable()]
	fill_more[0] = func():
		UIKit.clear(more_box)
		for k in more.size():
			var slot: int = k
			var h := UIKit.hbox(10)
			var l := UIKit.lbl("Also playing" if k == 0 else "", 15, UIKit.MUTED)
			l.custom_minimum_size = Vector2(160, 0)
			h.add_child(l)
			var o := character_option(chars, int(more[slot]), func(i): more[slot] = i)
			more[slot] = int(o.get_selected_metadata())
			o.tooltip_text = "Another character you play from this computer, such as a friend's who has no computer. On their turn your screen runs them."
			h.add_child(UIKit.expand(o))
			h.add_child(UIKit.btn("✕", func():
				more.remove_at(slot)
				fill_more[0].call(), "Leave this character behind"))
			more_box.add_child(h)
		if more.size() < Session.MAX_CHARS - 1:
			var h := UIKit.hbox(10)
			var l := UIKit.lbl("Also playing" if more.is_empty() else "", 15, UIKit.MUTED)
			l.custom_minimum_size = Vector2(160, 0)
			h.add_child(l)
			h.add_child(UIKit.btn("＋ Add another character", func():
				var pick := -1
				for c in chars.size():
					if c != int(sel[0]) and not c in more:
						pick = c
						break
				if pick >= 0:
					more.append(pick)
					fill_more[0].call(),
				"Bring another character you'll play from this computer (up to %d in all), such as a friend's who has no computer. The DM can switch this off on the Party tab." % Session.MAX_CHARS))
			more_box.add_child(h)
	fill_more[0].call()
	right.add_child(more_box)
	join_msg = UIKit.lbl("", 14, UIKit.MUTED)
	join_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var row := UIKit.hbox(10)
	join_go = UIKit.btn("Join", func():
		var at := split_address(ip.text, int(port.value))
		ip.text = str(at[0])
		port.value = int(at[1])
		var ch: Dictionary = chars[sel[0]].duplicate(true)
		ch.name = str(ch.name).replace("[Premade] ", "")
		var ex: Array = []
		var seen := {int(sel[0]): true}
		for idx in more:
			if seen.has(int(idx)):
				continue   # the same character twice comes once
			seen[int(idx)] = true
			var e: Dictionary = chars[idx].duplicate(true)
			e.name = str(e.name).replace("[Premade] ", "")
			ex.append(e)
		_start_join(str(at[0]), int(at[1]), pname.text, ch, pw.text, ex))
	join_go.custom_minimum_size = Vector2(0, 44)
	UIKit.expand(join_go)
	row.add_child(join_go)
	join_cancel = UIKit.btn("Cancel", _cancel_join, "Stop trying to connect")
	join_cancel.custom_minimum_size = Vector2(120, 44)
	join_cancel.visible = false
	row.add_child(join_cancel)
	right.add_child(row)
	right.add_child(join_msg)

## Join, staying on this screen until the DM's game takes us in (joined) or says no (join_failed).
func _start_join(ip: String, port: int, player: String, ch: Dictionary, pw: String, ex: Array) -> void:
	if is_instance_valid(rejoin_btn):
		rejoin_btn.visible = false
	if Session.join(ip, port, player, ch, pw, ex) != OK:
		return
	_joining_ui(true, "Connecting to %s:%d…" % [ip, port], UIKit.MUTED)

func _joining_ui(busy: bool, text: String, col: Color) -> void:
	if not is_instance_valid(join_go):
		return
	join_go.disabled = busy
	join_go.text = "Connecting…" if busy else "Join"
	join_cancel.visible = busy
	join_msg.text = text
	join_msg.add_theme_color_override("font_color", col)

func _cancel_join() -> void:
	Session.cancel_join()
	_joining_ui(false, "Stopped connecting.", UIKit.MUTED)

## A message under the menu (a campaign imported or exported, or why not).
func _show_error(t: String) -> void:
	status_lbl.text = t

## A native file picker (open or save) that calls `cb` with the path.
func _pick_file(fmode: int, file_name: String, cb: Callable) -> void:
	var fd := FileDialog.new()
	fd.file_mode = fmode
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.use_native_dialog = true
	fd.filters = PackedStringArray(["*.%s ; Dicehollow campaign" % CharacterStore.EXPORT_EXT])
	if file_name != "":
		fd.current_file = file_name
	fd.file_selected.connect(func(path): fd.queue_free(); cb.call(path))
	fd.canceled.connect(fd.queue_free)
	add_child(fd)
	fd.popup_centered_ratio(0.6)

func _on_status(t: String) -> void:
	status_lbl.text = t
	if Session.joining and is_instance_valid(join_msg) and t != "":
		join_msg.text = t

func _on_joined() -> void:
	get_tree().change_scene_to_file("res://scenes/battle.tscn")

func _on_join_failed(reason: String) -> void:
	status_lbl.text = ""
	if is_instance_valid(join_msg):
		_joining_ui(false, "✖ " + reason, UIKit.BAD)
	else:
		status_lbl.text = reason
	if is_instance_valid(rejoin_btn) and Session.last_end_kind != "kicked":
		rejoin_btn.visible = true

## The menu's Rejoin: the Join screen, already joining with the same details as last time.
func _rejoin() -> void:
	var j: Dictionary = Session.last_join
	_show_join()
	var chars := _all_characters()
	var i := find_character(chars, str(j.get("char", "")), str(j.get("char_name", "")))
	if i < 0:
		_joining_ui(false, "✖ The character you played isn't on this computer any more.", UIKit.BAD)
		return
	var ch: Dictionary = chars[i].duplicate(true)
	ch.name = str(ch.name).replace("[Premade] ", "")
	var ex: Array = []
	var ex_ids: PackedStringArray = str(j.get("extra", "")).split("|", false)
	var ex_names: PackedStringArray = str(j.get("extra_name", "")).split("|", false)
	var seen := {i: true}
	for n in ex_ids.size():
		var k := find_character(chars, ex_ids[n], ex_names[n] if n < ex_names.size() else "")
		if k >= 0 and not seen.has(k):
			seen[k] = true
			var e: Dictionary = chars[k].duplicate(true)
			e.name = str(e.name).replace("[Premade] ", "")
			ex.append(e)
	_start_join(str(j.ip), int(j.port), str(j.name), ch, str(j.get("password", "")), ex)

func _show_solo() -> void:
	UIKit.clear(right)
	right.add_child(UIKit.header("Test a character"))
	right.add_child(UIKit.lbl("A practice fight: pick up to six heroes. You control everyone; monsters play themselves.", 14, UIKit.MUTED))
	var chars = _all_characters()
	var picks: Array = []
	# The level-5 premades by default: the sample encounters are built for them.
	for i in chars.size():
		if str(chars[i].name).begins_with("[Premade] ") and picks.size() < 4:
			picks.append(i)
	var sc = UIKit.scroll(character_checklist(chars, picks))
	sc.custom_minimum_size = Vector2(0, 260)
	UIKit.expand(sc, true, true)
	right.add_child(sc)
	var enc = ["goblins", "undead", "beasts", "cultists", "dragon"]
	var enc_sel = ["goblins"]
	_form_row(right, "Encounter", UIKit.option([["goblins", "Goblin warband (easy)"], ["undead", "Restless dead (medium)"], ["beasts", "Owlbear & wolves (medium)"], ["cultists", "Cult and its mage (hard)"], ["dragon", "Young red dragon (deadly)"]], "goblins", func(id): enc_sel[0] = id))
	var go = UIKit.btn("Start Battle", func():
		Session.start_offline("You", 26, 18)
		var x = 3
		var y = 5
		for i in picks.slice(0, 6):
			var ch: Dictionary = chars[i].duplicate(true)
			ch.name = str(ch.name).replace("[Premade] ", "")
			Session.add_character(ch, 1, Vector2i(x + (y % 2), y))
			y += 2
		_sample_map(enc_sel[0])
		get_tree().change_scene_to_file("res://scenes/battle.tscn"))
	go.custom_minimum_size = Vector2(0, 44)
	right.add_child(go)

## Adventures: the saved adventures (continue one, load one of its save slots, or delete it) and a New adventure
## button. With none saved yet, it goes straight to picking a hero.
func _show_adventure() -> void:
	var saved: Array = CharacterStore.list_adventures()
	if saved.is_empty():
		_show_new_adventure()
		return
	UIKit.clear(right)
	right.add_child(UIKit.header("Adventures"))
	var nrow := UIKit.hbox(8)
	var nb := UIKit.btn("＋  New adventure", _show_new_adventure, "Pick a hero and set out on a new adventure (your saved ones stay)")
	nb.custom_minimum_size = Vector2(0, 44)
	nb.add_theme_font_size_override("font_size", 17)
	UIKit.expand(nb)
	nrow.add_child(nb)
	var wb := UIKit.btn("🌍  World Painter", _open_painter, "Make a world of your own: an isle, a kingdom, a continent or a whole planet, with dials for its seas, mountains, climate, rivers and towns")
	wb.name = "WorldPainterButton"
	wb.custom_minimum_size = Vector2(0, 44)
	nrow.add_child(wb)
	right.add_child(nrow)
	right.add_child(UIKit.lbl("Your adventures", 16, UIKit.GOLD))
	var alist := UIKit.vbox(4)
	for g in saved:
		alist.add_child(_adventure_row(str(g)))
	var asc = UIKit.scroll(alist)
	UIKit.expand(asc, true, true)
	right.add_child(asc)
	var tip := UIKit.lbl("The game saves itself as you play; 💾 Saves in the game keeps extra copies in slots.", 13, UIKit.MUTED)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD
	right.add_child(tip)

## The four level-1 starter heroes, made once per menu.
var _starters: Array = []

func starter_heroes() -> Array:
	if _starters.is_empty():
		_starters = CharacterStore.starters()
	return _starters

## Difficulty dots for a starter card: ●○○ Easy, ●●○ Medium, ●●● Harder.
static func difficulty_text(d: int) -> String:
	return "●".repeat(d) + "○".repeat(3 - d) + "  " + ["Easy", "Medium", "Harder"][clampi(d, 1, 3) - 1]

## The party a starter card sets out with: the picked hero first, under the name typed in, and the other three
## starters as companions the player also controls.
static func starter_party(starters: Array, pick: int, hero_name: String) -> Array:
	var out: Array = []
	var hero: Dictionary = starters[pick].duplicate(true)
	if hero_name.strip_edges() != "":
		hero.name = hero_name.strip_edges()
	out.append(hero)
	for i in starters.size():
		if i != pick:
			out.append(starters[i].duplicate(true))
	return out

## New adventure, step by step: pick one of four hero cards, check the name, Start. Where the party sets out and
## how resting works sit folded under Adventure options; Make my own and Bring a party are the ways round it.
var new_pick := 0
var new_cards: Array = []
## The saved world (World Painter, armory chat 19) a new adventure sets out in: "" = a new endless world.
var new_world := ""

## Armory chat 24: map settings for a new adventure without a trip to the painter: a fresh world of a kind ("@" ids),
## made when the adventure starts from a seed of its own; every one can be repainted in the game (🎨 Paint world).
const NEW_WORLDS := [["@paint", "A new endless world (paintable in play)"], ["@isle", "A new isle (10 × 10 miles)"], ["@kingdom", "A new kingdom (60 × 60 miles)"],
	["@continent", "A new continent (250 × 250 miles)"]]

## The world ({"name", "seed", "spec"}) a world-row pick stands for: {} for the plain endless world.
static func _world_for(id: String) -> Dictionary:
	if id == "":
		return {}
	if NEW_WORLDS.any(func(k): return k[0] == id):
		var kind := id.substr(1)
		var spec := WorldSpec.make("endless") if kind == "paint" else WorldSpec.make("finite", kind)
		return {"name": "", "seed": randi() % 100000, "spec": spec}
	return WorldSpec.load_world(id)

## Pick the world a new adventure is set in (a row for a form): "" is a fresh endless world, else a saved world.
func _world_row(parent: Control, on_pick := Callable()) -> OptionButton:
	var items: Array = [["", "A new endless world"]]
	for k in NEW_WORLDS:
		items.append([k[0], k[1]])
	for w in WorldSpec.list_worlds():
		items.append([str(w.name), "%s (%s)" % [str(w.name), WorldPainter._kind_text(w.spec)]])
	if not items.any(func(i): return i[0] == new_world):
		new_world = ""
	var o: OptionButton = _form_row(parent, "World", UIKit.option(items, new_world, func(id):
		new_world = str(id)
		if on_pick.is_valid():
			on_pick.call()))
	o.name = "WorldPick"
	o.tooltip_text = "Where the adventure happens: a new endless world, or one you made in the World Painter"
	return o

func _open_painter() -> void:
	get_tree().change_scene_to_file("res://scenes/world_painter.tscn")

func _show_new_adventure() -> void:
	UIKit.clear(right)
	var heroes := starter_heroes()
	right.add_child(UIKit.header("Pick your hero"))
	var grid := GridContainer.new()
	grid.columns = 4 if right.size.x <= 0 or right.size.x >= 900 else 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	right.add_child(grid)
	new_cards = []
	var name_box := LineEdit.new()
	var typed := [false]
	for i in heroes.size():
		var idx := i
		var card := _starter_card(heroes[i], func():
			new_pick = idx
			_mark_cards()
			if not typed[0]:
				name_box.text = str(heroes[idx].name))
		grid.add_child(card)
		new_cards.append(card)
	new_pick = clampi(new_pick, 0, heroes.size() - 1)
	_mark_cards()
	name_box.text = str(heroes[new_pick].name)
	name_box.placeholder_text = "Your hero's name"
	name_box.text_changed.connect(func(_t): typed[0] = true)
	_form_row(right, "Your hero's name", name_box)
	var comp := UIKit.lbl("The other three come along as your companions: you play the whole party, and they level up with you.", 14, UIKit.MUTED)
	comp.autowrap_mode = TextServer.AUTOWRAP_WORD
	right.add_child(comp)
	# Polish chat 4: a first adventure starts with the intro (Opening), unless skipped; once it is over, never again.
	var skip_intro := [Hints.intro_done()]
	if not skip_intro[0]:
		var sk := UIKit.check("Skip the intro", false, func(on): skip_intro[0] = on)
		sk.name = "SkipIntro"
		sk.tooltip_text = "Your first adventure starts with a short guided intro: walk, talk, a first fight, loot, level 2 (about 10 minutes). Tick this to set out as usual instead, from where Adventure options says."
		right.add_child(sk)
	# Everything else has a default; the curious can change it here.
	var opts := UIKit.section(right, "Adventure options", "menu.adv_options", false)
	var aname: LineEdit = _form_row(opts, "Adventure name", UIKit.line(_free_adventure_name()))
	var start_sel := ["town"]
	var so: OptionButton = _form_row(opts, "Where you set out", UIKit.option(Adventure.STARTS, "town", func(id): start_sel[0] = str(id)))
	so.tooltip_text = START_TIP
	var rest_sel := ["safe"]
	_form_row(opts, "Resting", UIKit.option(REST_OPTIONS, "safe", func(id): rest_sel[0] = str(id)))
	var world_line := UIKit.lbl("", 14, UIKit.GOLD)
	world_line.name = "WorldLine"
	var show_world := func():
		world_line.text = "" if new_world == "" else (("🌍 " + str(NEW_WORLDS.filter(func(k): return k[0] == new_world)[0][1]).to_lower()) if new_world.begins_with("@") and NEW_WORLDS.any(func(k): return k[0] == new_world) else ("🌍 In the world \"%s\"" % new_world))
		world_line.visible = new_world != ""
	_world_row(opts, show_world)
	show_world.call()
	right.add_child(world_line)
	var go := UIKit.btn("▶  Start", func():
		var nm := aname.text.strip_edges()
		if nm.validate_filename() == "":
			_show_error("Give the adventure a name under Adventure options (it's saved under that name).")
			return
		if not CharacterStore.campaign_summary(nm).is_empty():
			_show_error("There is already an adventure called \"%s\": pick another name under Adventure options, or continue it from Adventures." % nm)
			return
		var start: String = start_sel[0] if skip_intro[0] else Opening.KIND
		if skip_intro[0] and not Hints.intro_done():
			Hints.set_intro_done(true)
		_start_adventure(nm, starter_party(heroes, new_pick, name_box.text), start, rest_sel[0], _world_for(new_world))
		get_tree().change_scene_to_file("res://scenes/battle.tscn"), "Set out with this party")
	go.custom_minimum_size = Vector2(0, 52)
	go.add_theme_font_size_override("font_size", 22)
	go.add_theme_color_override("font_color", UIKit.GOLD)
	go.name = "StartButton"
	right.add_child(go)
	var links := UIKit.hbox(16)
	for item in [["Make my own hero", _open_characters, "Build your own character in the Characters screen, then come back and use Bring a party"],
			["Bring a party", _show_party, "Set out with up to four of your own characters or the level-5 premades"],
			["Paint a world", _open_painter, "Make a world of your own in the World Painter, then set out in it"]]:
		var l := UIKit.btn(item[0], item[1], item[2])
		l.flat = true
		l.add_theme_color_override("font_color", UIKit.GOLD)
		links.add_child(l)
	right.add_child(links)

const START_TIP := "Town: in a town square with work on offer. Ambush: robbers attack on the road (their strongbox is nearby), and the road leads to a town. Wilds: by a gnome mine dug down toward the Underdark, where a gnome has a job for you. Goblin camp: a deadly war band with its chief's hoard, close by. Open country: a town to the east."
const REST_OPTIONS := [["safe", "Rest anywhere no enemy is near"], ["inn", "Short rests anywhere safe, long rests only at an inn"]]

## One starter card: portrait, name, class, one line of play style and its difficulty. A toggle button, so the
## whole card is the click target (and a tap target on a phone).
func _starter_card(ch: Dictionary, on_pick: Callable) -> Button:
	var info: Dictionary = ch.get("starter_info", {})
	var b := Button.new()
	b.toggle_mode = true
	b.custom_minimum_size = Vector2(200, 250)
	UIKit.expand(b)
	b.tooltip_text = "%s, %s" % [str(ch.name), Rules.class_summary(ch)]
	b.pressed.connect(on_pick)
	var v := UIKit.vbox(4)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 10)
	b.add_child(v)
	var img := PortraitTemplates.render(str(info.get("icon", "sword")), Color(str(ch.get("color", "#7a5cff"))), 96)
	if img != null:
		var tr := TextureRect.new()
		tr.texture = ImageTexture.create_from_image(img)
		tr.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		tr.custom_minimum_size = Vector2(0, 100)
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(tr)
	var cls := str(Data.cls(str(ch.classes[0].id)).get("name", ch.classes[0].id))
	for line in [[cls, 20, UIKit.GOLD], [str(ch.name), 14, UIKit.INK], [str(info.get("style", "")), 13, UIKit.MUTED],
			[difficulty_text(int(info.get("difficulty", 1))), 13, UIKit.INK]]:
		var l := UIKit.lbl(line[0], line[1], line[2])
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.autowrap_mode = TextServer.AUTOWRAP_WORD
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(l)
	return b

func _mark_cards() -> void:
	for i in new_cards.size():
		var b: Button = new_cards[i]
		b.set_pressed_no_signal(i == new_pick)
		var picked := i == new_pick
		b.add_theme_stylebox_override("normal", UIKit.sb(Color("#2a2238") if picked else Color("#1d1828"), UIKit.GOLD if picked else Color("#3a3150"), 3 if picked else 1, 10))
		b.add_theme_stylebox_override("pressed", b.get_theme_stylebox("normal"))
		b.add_theme_stylebox_override("hover", UIKit.sb(Color("#2f2740"), UIKit.GOLD if picked else Color("#6a5a8a"), 3 if picked else 2, 10))

## Bring a party: a new adventure with up to four of your own characters or the premades (the old Adventure
## form). A name that is already saved continues that adventure instead.
func _show_party() -> void:
	UIKit.clear(right)
	right.add_child(UIKit.header("Bring a party"))
	var intro = UIKit.lbl("Set out with up to four of your own characters (level 1 works best: the land levels up with you). You control the whole party; monsters play themselves.", 14, UIKit.MUTED)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD
	right.add_child(intro)
	var aname: LineEdit = _form_row(right, "Adventure name", UIKit.line("My Adventure"))
	aname.text = _free_adventure_name()
	var saved_lbl = UIKit.lbl("", 13, UIKit.GOLD)
	saved_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	right.add_child(saved_lbl)
	# A fresh adventure: the heroes, where they set out, and how resting works.
	var fresh := UIKit.vbox(8)
	UIKit.expand(fresh, true, true)
	right.add_child(fresh)
	var chars = _all_characters()
	var picks: Array = []
	var order: Array = range(chars.size())
	# Level-1 characters first in the default picks (the starters, unless you have your own).
	for i in order:
		if picks.size() < 4 and Rules.total_level(chars[i]) <= 1 and str(chars[i].get("id", "")) != "":
			picks.append(i)
	for i in order:
		if picks.size() < 4 and Rules.total_level(chars[i]) <= 1 and not i in picks:
			picks.append(i)
	for i in order:
		if picks.size() < 4 and not i in picks:
			picks.append(i)
	var sc = UIKit.scroll(character_checklist(chars, picks))
	sc.custom_minimum_size = Vector2(0, 200)
	UIKit.expand(sc, true, true)
	fresh.add_child(sc)
	var start_sel := ["random"]
	var so: OptionButton = _form_row(fresh, "Where you set out", UIKit.option(Adventure.STARTS, "random", func(id): start_sel[0] = str(id)))
	so.tooltip_text = START_TIP
	var rest_sel := ["safe"]
	_form_row(fresh, "Resting", UIKit.option(REST_OPTIONS, "safe", func(id): rest_sel[0] = str(id)))
	_world_row(fresh)
	var go = UIKit.btn("Set Out", func(): pass)
	go.custom_minimum_size = Vector2(0, 44)
	right.add_child(go)
	var has_save := [false]
	var refresh := func(t: String):
		var sum: Dictionary = CharacterStore.campaign_summary(t)
		has_save[0] = not sum.is_empty()
		fresh.visible = not has_save[0]
		saved_lbl.text = "" if sum.is_empty() else ("There is already a saved game called \"%s\": this continues it. Type a new name to start a different adventure." % t.strip_edges())
		saved_lbl.visible = has_save[0]
		go.text = ("▶ Continue \"%s\"" % t.strip_edges()) if has_save[0] else "Set Out"
	aname.text_changed.connect(refresh)
	refresh.call(aname.text)
	go.pressed.connect(func():
		var nm := aname.text.strip_edges()
		if nm.validate_filename() == "":
			_show_error("Give the adventure a name (it's saved under that name).")
			return
		if has_save[0]:
			_continue_adventure(nm)
			return
		if picks.is_empty():
			_show_error("Tick at least one hero to set out with.")
			return
		_start_adventure(nm, picks.slice(0, 4).map(func(i): return chars[i]), start_sel[0], rest_sel[0], _world_for(new_world))
		get_tree().change_scene_to_file("res://scenes/battle.tscn"))

## "My Adventure", or "My Adventure 2"... the first name no saved game has.
static func _free_adventure_name() -> String:
	var nm := "My Adventure"
	var i := 2
	while not CharacterStore.campaign_summary(nm).is_empty():
		nm = "My Adventure %d" % i
		i += 1
	return nm

## One saved adventure on the Adventure screen: its name, party and when it was played, with Continue,
## Saves (its slots) and Delete.
func _adventure_row(g: String) -> Control:
	var sum: Dictionary = CharacterStore.campaign_summary(g)
	var row := UIKit.hbox(8)
	var v := UIKit.vbox(0)
	UIKit.expand(v)
	var nl := UIKit.lbl(g, 15)
	nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nl.custom_minimum_size.x = 80
	v.add_child(nl)
	var names: Array = []
	for ch in sum.get("characters", []):
		names.append("%s L%d" % [str(ch.name), int(ch.level)])
	var bits: Array = []
	if int(sum.get("saved", 0)) > 0:
		bits.append("played %s" % UIKit.when_text(int(sum.saved)))
	if not names.is_empty():
		bits.append(", ".join(names))
	var used := CharacterStore.used_slots(g)
	if used > 0:
		bits.append("%d save slot%s" % [used, "" if used == 1 else "s"])
	var dl := UIKit.lbl(" · ".join(bits), 12, UIKit.MUTED)
	dl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	dl.custom_minimum_size.x = 80
	dl.tooltip_text = " · ".join(bits)
	dl.mouse_filter = Control.MOUSE_FILTER_PASS
	v.add_child(dl)
	row.add_child(v)
	var cb := UIKit.btn("▶ Continue", func(): _continue_adventure(g), "Carry on from where the game last saved itself")
	cb.add_theme_color_override("font_color", UIKit.GOLD)
	row.add_child(cb)
	row.add_child(UIKit.btn("💾 Saves", func(): _show_adventure_slots(g), "Load one of this adventure's save slots"))
	var db := UIKit.btn("🗑", Callable(), "Delete this adventure and all its saves (click twice)")
	db.pressed.connect(func():
		if db.text == "🗑":
			db.text = "Delete?"
			return
		CharacterStore.delete_campaign(g)
		_show_error("Deleted the adventure \"%s\"." % g)
		_refresh_play()
		_show_adventure())
	row.add_child(db)
	return row

var slots_win: DialogPanel

## The save slots of adventure `g`, to load one.
func _show_adventure_slots(g: String) -> void:
	if is_instance_valid(slots_win):
		slots_win.queue_free()
	slots_win = DialogPanel.new("💾 Saves of \"%s\"" % g, Vector2(640, 560))
	add_child(slots_win)
	var p := SaveSlotsPanel.new(g, false)
	p.load_pressed.connect(func(n): _continue_adventure(g, n))
	var sc := UIKit.scroll(p)
	UIKit.expand(sc, true, true)
	slots_win.body.add_child(sc)

## Carry on with the saved adventure `nm`: from its own save, or from save slot `slot` (which becomes its save;
## the save it replaces is kept as the "undo" copy).
func _continue_adventure(nm: String, slot := 0) -> void:
	if slot > 0:
		var book: Dictionary = CharacterStore.load_slot(nm, slot)
		if book.is_empty():
			_show_error("That save can't be read.")
			return
		book.erase("slot_label")
		CharacterStore.keep_undo(nm)
		if not CharacterStore.save_campaign(nm, book):
			_show_error("Couldn't load that save: %s." % CharacterStore.campaign_error)
			return
	Session.start_offline("You", 20, 12)
	Session.game_name = nm
	Session.open_campaign(nm)
	get_tree().change_scene_to_file("res://scenes/battle.tscn")

## A new solo adventure called `nm` with these character sheets: an offline session saved under the name, the
## heroes added, and a fresh Adventure map loaded (start = an Adventure.STARTS id, rest = "safe" / "inn"). `world`: a
## World Painter world ({"name", "seed", "spec"}, WorldSpec.load_world) to set out in, else a new endless world.
static func _start_adventure(nm: String, heroes: Array, start: String, rest: String, world := {}) -> void:
	Session.start_offline("You", 40, 30)
	Session.game_name = nm
	Session.state.name = nm
	Session.auto_monsters = true
	Session.open_campaign(nm)
	for sheet in heroes:
		var ch: Dictionary = sheet.duplicate(true)
		ch.name = str(ch.name).replace("[Premade] ", "")
		Session.add_character(ch, 1)
	var party: Array = []
	for c in Session.engine.all_combatants():
		if c.kind == "pc":
			party.append({"name": c.name, "level": int(c.get("level", 1)), "classes": c.get("class_levels", {}).duplicate()})
	var gs := {"terrain": "forest", "seed": randi() % 100000, "w": 40, "h": 30, "adventure": true,
		"adventure_start": start, "adventure_rest": rest, "endless": true, "endless_foes": 0.5, "include_monsters": false,
		"party": party, "spawn_count": maxi(6, party.size())}
	gs.merge(WorldSpec.world_settings(world), true)
	var m := MapGenerator.generate(gs)
	Session.request({"type": "dm_load_map", "map": m})
	# Saved at once, so the name continues it from the menu even if the window closes before the first autosave.
	Session._save_campaign()

func _sample_map(kind: String) -> void:
	var eng = Session.engine
	# A ruined hall: border walls, pillars, rubble.
	for x in Session.state.w:
		eng.set_cell(Vector2i(x, 0), EngineBase.WALL)
		eng.set_cell(Vector2i(x, Session.state.h - 1), EngineBase.WALL)
	for y in Session.state.h:
		eng.set_cell(Vector2i(0, y), EngineBase.WALL)
		eng.set_cell(Vector2i(Session.state.w - 1, y), EngineBase.WALL)
	for p in [Vector2i(9, 4), Vector2i(9, 12), Vector2i(15, 4), Vector2i(15, 12)]:
		eng.set_cell(p, EngineBase.WALL)
		eng.set_cell(p + Vector2i(1, 0), EngineBase.WALL)
	for p in [Vector2i(12, 7), Vector2i(12, 8), Vector2i(13, 8), Vector2i(11, 9), Vector2i(6, 14), Vector2i(7, 14)]:
		eng.set_cell(p, EngineBase.DIFFICULT)
	for p in [Vector2i(18, 15), Vector2i(19, 15), Vector2i(19, 16), Vector2i(20, 16)]:
		eng.set_cell(p, EngineBase.WATER)
	var groups = {
		"goblins": ["goblin", "goblin", "goblin", "goblin", "hobgoblin", "wolf"],
		"undead": ["skeleton", "skeleton", "zombie", "zombie", "ghoul", "shadow"],
		"beasts": ["owlbear", "wolf", "wolf", "dire_wolf"],
		"cultists": ["cultist", "cultist", "cultist", "cult_fanatic", "mage", "thug"],
		"dragon": ["young_red_dragon", "kobold", "kobold", "kobold"],
	}
	var i = 0
	for mid in groups.get(kind, groups.goblins):
		if Data.monsters.has(mid):
			Session.add_monster(mid, Vector2i(19 + (i % 3) * 2, 3 + (i / 3) * 4 + (i % 2) * 2))
			i += 1
	Session.engine.log_line("[color=#ffd166]Solo battle ready. Press [b]Start Combat[/b] in the DM panel when you're set.[/color]")

func _open_characters() -> void:
	get_tree().change_scene_to_file("res://scenes/characters.tscn")

func _fit() -> void:
	position = Vector2.ZERO
	size = get_viewport_rect().size
	_apply_compact(UIKit.is_compact(size))

## Tighter margins, a smaller title and a narrower left column on a phone-shaped screen.
func _apply_compact(on: bool) -> void:
	if menu_margin == null or (on == compact and left_col.get_meta("done", false)):
		return
	compact = on
	left_col.set_meta("done", true)
	var m := 16 if on else 48
	for side in ["left", "right", "top", "bottom"]:
		menu_margin.add_theme_constant_override("margin_" + side, m)
	(menu_margin.get_child(0) as BoxContainer).add_theme_constant_override("separation", 14 if on else 30)
	left_col.custom_minimum_size.x = 290 if on else 380
	left_col.add_theme_constant_override("separation", 8 if on else 14)
	title_lbl.add_theme_font_size_override("font_size", 40 if on else 58)
	var w := 270 if on else 320
	play_btn.custom_minimum_size = Vector2(w, 60 if on else 72)
	play_sub.custom_minimum_size.x = w
	for b in nav_btns:
		b.custom_minimum_size = Vector2(w, 44)
