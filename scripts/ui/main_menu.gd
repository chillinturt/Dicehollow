extends Control
## Title screen: manage characters, host a game as DM, join a game, or start a solo test battle.

var right: VBoxContainer
var status_lbl: Label
var rejoin_btn: Button
## The Join screen while it is up: its message line, Join and Cancel buttons.
var join_msg: Label
var join_go: Button
var join_cancel: Button

func _ready() -> void:
	theme = UIKit.theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_fit()
	get_viewport().size_changed.connect(_fit)
	var bg = ColorRect.new()
	bg.color = UIKit.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var root = UIKit.hbox(30)
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(UIKit.margin(root, 48))
	# Offsets too, not just anchors: otherwise the margin keeps its old size and squeezes the right panel.
	get_child(1).set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Left column: title and navigation.
	var left = UIKit.vbox(14)
	left.custom_minimum_size = Vector2(380, 0)
	root.add_child(left)
	var title = UIKit.lbl("Dicehollow", 54, UIKit.GOLD)
	left.add_child(title)
	left.add_child(UIKit.lbl("A virtual tabletop for 5th Edition (2014 rules)", 17, UIKit.MUTED))
	left.add_child(_spacer(20))
	for item in [["Characters", _open_characters, "Create and edit characters, upload portraits."],
			["Host a Game (DM)", _show_host, "Run a game: build maps, place monsters, run combat."],
			["Join a Game", _show_join, "Join a DM's game over the network with one of your characters."],
			["Adventure", _show_adventure, "Play like a computer RPG, no DM needed: explore an endless land, take quests, level up. Saved as you go."],
			["Solo Test Battle", _show_solo, "Try the combat system locally against a sample encounter."],
			["Quit", func(): get_tree().quit(), ""]]:
		var b = UIKit.btn(item[0], item[1], item[2])
		b.custom_minimum_size = Vector2(320, 48)
		b.add_theme_font_size_override("font_size", 19)
		left.add_child(b)
	left.add_child(_spacer(20))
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
	var rp = UIKit.panel(UIKit.margin(right, 16))
	UIKit.expand(rp, true, true)
	root.add_child(rp)
	_show_welcome()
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
	var r = UIKit.rich("""[color=#a59cb5]How it works[/color]

• [b]Players[/b] build characters in [b]Characters[/b] (any 2014 race, class, subclass — including Artificer, Twilight and Peace clerics, Scribes and Chronurgy wizards — with multiclassing) and upload a portrait image for their token.

• The [b]DM[/b] hosts a game, paints a battle map, drops monsters from the bestiary, and starts combat.

• Players join with the DM's IP address. On your turn, click a cell to move and click an action on the hotbar, then a target. Attack rolls, saving throws, damage, resistances, concentration, reactions (Shield, Counterspell, opportunity attacks…) and class features resolve automatically.

• Monsters play themselves (or the DM can take control), and anyone can press [b]Auto Turn[/b] to let the AI play their turn.

• No DM? [b]Adventure[/b] is a solo game like a computer RPG: an endless land of towns, wilds and caves, quests from the townsfolk, fights that start when monsters spot you, and XP as you go.

[color=#a59cb5]Tip:[/color] start with [b]Solo Test Battle[/b] to see everything working with the premade party.""", true)
	right.add_child(r)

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
	return chars

## The character pickers (Join, Solo, Adventure) list `chars` (from _all_characters) in the same folders,
## order and favourites as the Characters screen: [{title, folder: bool, items: [index into chars]}], empty
## folders left out, premades last in a group of their own. With no folders at all the saved characters
## come under "Your characters".
static func picker_groups(chars: Array, lib: Dictionary) -> Array:
	var saved: Array = []
	var where := {}
	var premade: Array = []
	for i in chars.size():
		if str(chars[i].get("id", "")) == "":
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
	var second := find_character(chars, str(js.extra), str(js.extra_name)) if str(js.extra) != "" or str(js.extra_name) != "" else -1
	var sel2 = [second]
	var ex_opt = _form_row(right, "Second character", character_option(chars, second, func(i): sel2[0] = i, true))
	ex_opt.tooltip_text = "Optional. Comes along only if the DM has ticked \"Players may bring a second character\"."
	join_msg = UIKit.lbl("", 14, UIKit.MUTED)
	join_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var row := UIKit.hbox(10)
	join_go = UIKit.btn("Join", func():
		var at := split_address(ip.text, int(port.value))
		ip.text = str(at[0])
		port.value = int(at[1])
		var ch: Dictionary = chars[sel[0]].duplicate(true)
		ch.name = str(ch.name).replace("[Premade] ", "")
		var ex: Dictionary = {}
		if int(sel2[0]) >= 0 and int(sel2[0]) != int(sel[0]):
			ex = chars[sel2[0]].duplicate(true)
			ex.name = str(ex.name).replace("[Premade] ", "")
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
func _start_join(ip: String, port: int, player: String, ch: Dictionary, pw: String, ex: Dictionary) -> void:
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
	var ex: Dictionary = {}
	var k := find_character(chars, str(j.get("extra", "")), str(j.get("extra_name", ""))) if str(j.get("extra", "")) != "" else -1
	if k >= 0 and k != i:
		ex = chars[k].duplicate(true)
		ex.name = str(ex.name).replace("[Premade] ", "")
	_start_join(str(j.ip), int(j.port), str(j.name), ch, str(j.get("password", "")), ex)

func _show_solo() -> void:
	UIKit.clear(right)
	right.add_child(UIKit.header("Solo Test Battle"))
	right.add_child(UIKit.lbl("Pick up to six heroes. You control everyone; monsters play themselves.", 14, UIKit.MUTED))
	var chars = _all_characters()
	var picks: Array = []
	for i in chars.size():
		if i >= chars.size() - 6 and picks.size() < 4:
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

## Adventure mode on its own (no DM, no network): saved solo games on an endless Adventure map. The saved
## adventures are listed first (continue one, load one of its save slots, or delete it); below, a new one.
func _show_adventure() -> void:
	UIKit.clear(right)
	right.add_child(UIKit.header("Adventure"))
	var intro = UIKit.lbl("Play like a computer RPG, no DM needed. You control the party; monsters play themselves. The land goes on forever and gets more dangerous the farther you go. Towns have shops, an inn and work on offer; fights start when a group spots you; XP is awarded automatically. The game saves as you go, and you can keep extra saves in slots (💾 Saves in the game).", 14, UIKit.MUTED)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD
	right.add_child(intro)
	# The saved adventures, most recently played first.
	var saved: Array = CharacterStore.list_adventures()
	if not saved.is_empty():
		right.add_child(UIKit.lbl("Your adventures", 16, UIKit.GOLD))
		var alist := UIKit.vbox(4)
		for g in saved:
			alist.add_child(_adventure_row(str(g)))
		var asc = UIKit.scroll(alist)
		asc.custom_minimum_size = Vector2(0, mini(saved.size(), 3) * 58)
		right.add_child(asc)
		right.add_child(HSeparator.new())
		right.add_child(UIKit.lbl("New adventure", 16, UIKit.GOLD))
	var aname: LineEdit = _form_row(right, "Adventure name", UIKit.line("My Adventure"))
	aname.text = _free_adventure_name()
	var saved_lbl = UIKit.lbl("", 13, UIKit.GOLD)
	saved_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	right.add_child(saved_lbl)
	# A fresh adventure: the heroes, where they set out, and how resting works.
	var fresh := UIKit.vbox(8)
	UIKit.expand(fresh, true, true)
	right.add_child(fresh)
	fresh.add_child(UIKit.lbl("Pick up to four heroes (level 1 works best: the land levels up with you).", 14, UIKit.MUTED))
	var chars = _all_characters()
	var picks: Array = []
	var order: Array = range(chars.size())
	# Level-1 characters first in the default picks.
	for i in order:
		if picks.size() < 4 and Rules.total_level(chars[i]) <= 1:
			picks.append(i)
	for i in order:
		if picks.size() < 4 and not i in picks:
			picks.append(i)
	var sc = UIKit.scroll(character_checklist(chars, picks))
	sc.custom_minimum_size = Vector2(0, 120 if not saved.is_empty() else 200)
	UIKit.expand(sc, true, true)
	fresh.add_child(sc)
	var start_sel := ["random"]
	var so: OptionButton = _form_row(fresh, "Where you set out", UIKit.option(Adventure.STARTS, "random", func(id): start_sel[0] = str(id)))
	so.tooltip_text = "Town: in a town square with work on offer. Ambush: robbers attack on the road (their strongbox is nearby), and the road leads to a town. Wilds: by a cave down into the Underdark, where a gnome has a job for you. Goblin camp: a deadly war band with its chief's hoard, close by. Open country: a town to the east."
	var rest_sel := ["safe"]
	_form_row(fresh, "Resting", UIKit.option([["safe", "Rest anywhere no enemy is near"], ["inn", "Short rests anywhere safe, long rests only at an inn"]], "safe", func(id): rest_sel[0] = str(id)))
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
		_start_adventure(nm, picks.slice(0, 4).map(func(i): return chars[i]), start_sel[0], rest_sel[0])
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
## heroes added, and a fresh Adventure map loaded (start = an Adventure.STARTS id, rest = "safe" / "inn").
static func _start_adventure(nm: String, heroes: Array, start: String, rest: String) -> void:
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
	var m := MapGenerator.generate({"terrain": "forest", "seed": randi() % 100000, "w": 40, "h": 30, "adventure": true,
		"adventure_start": start, "adventure_rest": rest, "endless": true, "endless_foes": 0.5, "include_monsters": false,
		"party": party, "spawn_count": maxi(6, party.size())})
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
