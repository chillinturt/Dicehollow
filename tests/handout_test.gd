extends Node
## Headless checks for plan chat 9, "DM table tools and dungeon objects", at the Session level: the DM's door,
## secret door and trap requests (placing, opening, locking, revealing, changing and springing them), traps on a
## player's move and the DM's free move, the party spotting things after every request; handouts (to everyone or
## chosen characters, edited, shown again, taken back, with a picture), the journal (shared pages), scene notes;
## chat through the host (public lines in the log, whispers, /w, /roll, private rolls), pings; all of it saved
## with the game and brought back; and a campaign exported to one file and imported again.
## Run: Godot --headless --path . res://tests/handout_test.tscn   (exit code 1 on failure)
## It uses the game "zz handout_test (delete me)" (and its import), the custom monster "zz_handout_mon", a
## generated background and handout picture, and deletes them all at the end.

var fails := 0
var passes := 0
const GAME := "zz handout_test (delete me)"
const ANN := 2
const BOB := 3
const MON := "zz_handout_mon"
var _bg_ids: Array = []
var _files: Array = []
var _chat: Array = []
var _pings: Array = []
var _shown: Array = []

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
		print("  ok   ", what)
	else:
		fails += 1
		print("  FAIL ", what)

func req(r: Dictionary) -> void:
	Session.request(r)

func eng() -> CombatEngine:
	return Session.engine

func premade(i: int, id: String) -> Dictionary:
	var ch: Dictionary = CharacterStore.premades()[i].duplicate(true)
	ch.id = id
	var quiet := {}
	for fid in EngineBase.FIX_NAMES:
		quiet[fid] = true
	ch["auto_fix"] = quiet
	return ch

func new_session() -> void:
	Session.start_offline("DM", 20, 12)
	Session.auto_monsters = false
	Session.open_campaign(GAME)

func _ready() -> void:
	_cleanup()
	Session.chat_received.connect(func(t): _chat.append(t))
	Session.pinged.connect(func(c, w, col): _pings.append([c, w, col]))
	Session.handout_shown.connect(func(h): _shown.append(h))
	new_session()
	var ann_cid := _join(premade(0, "zzhandout0ann"), ANN, "Ann")
	var bob_cid := _join(premade(2, "zzhandout0bob"), BOB, "Bob")
	_doors_and_traps(ann_cid, bob_cid)
	_handouts()
	_journal_and_notes()
	_chat_and_pings()
	_saved_and_back()
	_export_import()
	_cleanup()
	print("HANDOUT DONE passes=%d fails=%d" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

func _join(ch: Dictionary, peer: int, nm: String) -> String:
	Session.players[peer] = {"name": nm, "cids": []}
	var cid := Session._join_character(ch, peer, nm)
	Session.players[peer].cids.append(cid)
	return cid

# ================================================================ doors and traps through the DM's requests

func _doors_and_traps(ann_cid: String, bob_cid: String) -> void:
	print("== doors and traps (requests)")
	var st: Dictionary = Session.state
	for y in 12:
		if y != 6:
			eng().set_cell(Vector2i(10, y), EngineBase.WALL)
	var ann: Dictionary = eng().C(ann_cid)
	var bob: Dictionary = eng().C(bob_cid)
	ann.pos = Vector2i(3, 3)
	bob.pos = Vector2i(3, 9)
	ann.passive = 1
	bob.passive = 1
	req({"type": "dm_object", "k": "door", "at": Vector2i(10, 6), "locked": true, "dc": 17})
	var door := MapObjects.door_at(st, Vector2i(10, 6))
	check(not door.is_empty() and door.get("locked", false) and int(door.dc) == 17 and eng().cell(Vector2i(10, 6)) == EngineBase.WALL, "the DM places a locked door (DC 17) in the gap")
	req({"type": "dm_door", "at": Vector2i(10, 6), "op": "open"})
	check(door.get("open", false) and eng().cell(Vector2i(10, 6)) == EngineBase.FLOOR, "the DM opens it")
	req({"type": "dm_door", "at": Vector2i(10, 6), "op": "lock", "dc": 12})
	check(not door.get("open", false) and door.locked and int(door.dc) == 12, "locking it shuts it (DC 12)")
	req({"type": "dm_door", "at": Vector2i(10, 6), "op": "dc", "value": 20})
	check(int(door.dc) == 20, "the DM changes the lock DC")
	req({"type": "dm_door", "at": Vector2i(10, 6), "op": "unlock"})
	check(not door.locked, "and unlocks it")
	req({"type": "dm_object", "k": "secret_door", "at": Vector2i(10, 2), "spot": 18})
	var sd := MapObjects.door_at(st, Vector2i(10, 2))
	check(MapObjects.hidden(sd) and int(sd.spot) == 18, "a secret door (DC 18 to find) is placed hidden")
	req({"type": "dm_door", "at": Vector2i(10, 2), "op": "reveal"})
	check(not MapObjects.hidden(sd), "the DM reveals it to the players")
	req({"type": "dm_door", "at": Vector2i(10, 2), "op": "hide"})
	check(MapObjects.hidden(sd), "and hides it again")
	# A trap, its settings changed by the DM.
	req({"type": "dm_object", "k": "trap", "at": Vector2i(6, 3), "trap": "darts"})
	var tr: Dictionary = MapObjects.trap_at(st, Vector2i(6, 3))
	check(not tr.is_empty() and tr.trap == "darts" and int(tr.attack) == 8 and MapObjects.hidden(tr), "the DM sets a poison darts trap")
	req({"type": "dm_trap", "at": Vector2i(6, 3), "op": "edit", "params": {"spot": 22, "dmg": "2d4"}})
	check(int(tr.spot) == 22 and tr.dmg == "2d4", "the DM changes its DC to spot and its damage")
	req({"type": "dm_trap", "at": Vector2i(6, 3), "op": "edit", "params": {"trap": "fire_jet"}})
	check(tr.trap == "fire_jet" and not tr.has("attack") and tr.save == "dex" and int(tr.dc) == 13 and tr.dmg == "4d10" and tr.name == "Fire jet", "another kind of trap takes that kind's settings")
	check(MapObjects.list(st).has(tr) and tr.pos == Vector2i(6, 3), "it stays where it was")
	# The party spots it after a request, by passive Perception.
	ann.passive = 25
	req({"type": "dm_light", "light": "bright"})
	check(tr.found and st.log.any(func(l): return "finds a trap" in str(l)), "after a request, Ann's passive Perception 25 spots the trap in view")
	ann.passive = 1
	req({"type": "dm_trap", "at": Vector2i(6, 3), "op": "hide"})
	req({"type": "dm_light", "light": "bright"})
	check(not tr.found, "hidden again by the DM, nobody spots it with passive Perception 1")
	# The DM's free move doesn't set traps off; an ordinary move does.
	req({"type": "move", "cid": ann_cid, "to": Vector2i(8, 3), "free": true})
	check(ann.pos == Vector2i(8, 3) and tr.armed, "the DM's free move carries Ann over the trap")
	var hp0 := int(ann.hp)
	req({"type": "move", "cid": ann_cid, "to": Vector2i(4, 3)})
	check(ann.pos == Vector2i(6, 3) and not tr.armed and int(ann.hp) < hp0, "walking back, Ann sets it off and stops on it")
	req({"type": "dm_trap", "at": Vector2i(6, 3), "op": "arm"})
	check(tr.armed, "the DM re-arms it")
	req({"type": "dm_trap", "at": Vector2i(6, 3), "op": "disarm"})
	check(not tr.armed, "and disarms it")
	req({"type": "dm_trap", "at": Vector2i(6, 3), "op": "arm"})
	var hp1 := int(ann.hp)
	req({"type": "dm_trap", "at": Vector2i(6, 3), "op": "spring"})
	check(not tr.armed and int(ann.hp) < hp1, "the DM sets it off on Ann")
	# A pit, sprung and re-armed: the lid goes back.
	req({"type": "dm_object", "k": "trap", "at": Vector2i(3, 7), "trap": "pit"})
	var pit: Dictionary = MapObjects.trap_at(st, Vector2i(3, 7))
	req({"type": "move", "cid": bob_cid, "to": Vector2i(3, 5)})
	check(not pit.armed and eng().cell(Vector2i(3, 7)) == EngineBase.PIT and bob.pos == Vector2i(3, 7), "Bob falls into the pit")
	req({"type": "move", "cid": bob_cid, "to": Vector2i(4, 8), "free": true})
	req({"type": "dm_trap", "at": Vector2i(3, 7), "op": "arm"})
	check(pit.armed and eng().cell(Vector2i(3, 7)) == EngineBase.FLOOR, "re-armed, the pit's lid closes over it again")
	# Undo puts a door back as it was.
	req({"type": "dm_door", "at": Vector2i(10, 6), "op": "open"})
	req({"type": "undo"})
	var door2 := MapObjects.door_at(Session.state, Vector2i(10, 6))
	check(not door2.get("open", false) and eng().cell(Vector2i(10, 6)) == EngineBase.WALL, "undo closes the door again")
	# Removing the door from a wall leaves the wall.
	req({"type": "dm_object", "at": Vector2i(10, 2)})
	check(MapObjects.door_at(Session.state, Vector2i(10, 2)).is_empty() and eng().cell(Vector2i(10, 2)) == EngineBase.WALL, "taking the secret door away leaves wall")
	# Backstage the DM's door and trap requests are allowed.
	check("dm_door" in Session.BACKSTAGE_EDIT and "dm_trap" in Session.BACKSTAGE_EDIT, "doors and traps can be changed backstage")
	# Players can't use the DM's requests.
	check(Session.request_problem({"type": "dm_trap", "at": Vector2i(1, 1), "op": "spring"}, ANN) != "", "a player can't send dm_trap")

# ================================================================ handouts

func _handouts() -> void:
	print("== handouts")
	_shown.clear()
	var img := Image.create(64, 40, false, Image.FORMAT_RGB8)
	img.fill(Color(0.6, 0.2, 0.2))
	var key := CharacterStore.handout_image_from(img)
	_files.append(CharacterStore.BG_DIR + "/" + key + ".jpg")
	check(key != "" and CharacterStore.has_bg(key) and CharacterStore.bg_texture(key) != null, "a handout picture is kept like a map picture")
	req({"type": "dm_handout", "op": "add", "title": "The letter", "text": "Meet me at [b]midnight[/b].", "image": key, "targets": [], "on": true})
	check(Session.handout_order.size() == 1, "the handout is kept")
	var h: Dictionary = Session.handouts[Session.handout_order[0]]
	check(h.title == "The letter" and h.image == key and h.to.is_empty(), "with its title, picture and everyone as the audience")
	check(Session.my_handouts.size() == 1, "the DM's own list has it")
	check(Session.handouts_for(ANN).size() == 1 and Session.handouts_for(BOB).size() == 1, "Ann and Bob may open it")
	check(Session.state.log.any(func(l): return "shows everyone a handout: The letter" in str(l)), "the log says it was shown to everyone")
	req({"type": "dm_handout", "op": "add", "title": "Ann's dream", "text": "A tower of bone.", "targets": ["zzhandout0ann"], "on": true})
	var hid2: String = Session.handout_order[1]
	check(Session.handouts_for(ANN).size() == 2 and Session.handouts_for(BOB).size() == 1, "a handout for Ann alone reaches only Ann")
	check(Session.state.log.any(func(l): return "shows Quill" in str(l) and "Ann's dream" in str(l)), "the log names who it was for")
	req({"type": "dm_handout", "op": "edit", "id": hid2, "title": "Ann's dream (2)", "targets": ["zzhandout0ann", "zzhandout0bob"]})
	check(Session.handouts[hid2].title == "Ann's dream (2)" and Session.handouts_for(BOB).size() == 2, "edited: a new title, and Bob added")
	req({"type": "dm_handout", "op": "add", "title": "Bad picture", "image": "deadbeef", "on": false})
	var hid3: String = Session.handout_order[2]
	check(Session.handouts[hid3].image == "", "a picture the host doesn't have is dropped")
	check(not Session.state.log.any(func(l): return "Bad picture" in str(l)), "a handout kept for later isn't announced")
	req({"type": "dm_handout", "op": "remove", "id": hid3})
	check(not Session.handouts.has(hid3) and Session.handout_order.size() == 2, "a handout taken back is gone")
	var before: int = Session.state.log.size()
	req({"type": "dm_handout", "op": "show", "id": hid2})
	check(Session.state.log.size() > before, "showing it again tells the table")
	check(Session.request_problem({"type": "dm_handout", "op": "add", "title": "x"}, ANN) != "", "a player can't make handouts")
	check(Session.handout_people().any(func(p): return p.id == "zzhandout0ann") and Session.handout_people().any(func(p): return p.id == "zzhandout0bob"), "the DM can pick Ann's and Bob's characters")

# ================================================================ journal and notes

func _journal_and_notes() -> void:
	print("== journal and scene notes")
	req({"type": "dm_journal", "op": "add", "title": "Secrets", "text": "The mayor is a wererat."})
	req({"type": "dm_journal", "op": "add", "title": "Session 1", "text": "The party met Belak.", "on": true})
	check(Session.journal.size() == 2, "two journal entries")
	var pages: Array = Session.state.get("journal", [])
	check(pages.size() == 1 and pages[0].title == "Session 1", "only the shared one is in the players' state")
	var jid: String = Session.journal[0].id
	req({"type": "dm_journal", "op": "edit", "id": jid, "text": "The mayor is TWO wererats.", "on": true})
	check(Session.journal[0].text == "The mayor is TWO wererats." and Session.state.journal.size() == 2, "edited and shared")
	req({"type": "dm_journal", "op": "edit", "id": jid, "on": false})
	check(Session.state.journal.size() == 1, "unshared again")
	req({"type": "dm_journal", "op": "remove", "id": Session.journal[1].id})
	check(Session.journal.size() == 1 and not Session.state.has("journal"), "removing the only shared page leaves the players none")
	req({"type": "dm_note", "text": "Goblins in the kitchen. Read aloud: the smell of smoke."})
	check(str(Session.scene_notes.get(Session.notes_scene(), "")).begins_with("Goblins"), "a note on the current scene")
	check(not var_to_str(Session.state).contains("Goblins in the kitchen") and not var_to_str(Session.state).contains("wererat"), "notes and unshared journal entries never go to the players")
	# Undo leaves the log and the journal alone.
	req({"type": "dm_light", "light": "dim"})
	var log_n: int = Session.state.log.size()
	req({"type": "dm_journal", "op": "add", "title": "Shared", "text": "x", "on": true})
	req({"type": "undo"})
	check(Session.state.log.size() >= log_n and Session.state.get("journal", []).size() == 1, "undo keeps the log and the shared journal")

# ================================================================ chat and pings

func _chat_and_pings() -> void:
	print("== chat and pings")
	_chat.clear()
	var log_n: int = Session.state.log.size()
	Session._chat_in(ANN, "Hello [color=red]all[/color]", [])
	check(Session.state.log.size() == log_n + 1 and str(Session.state.log[-1]).contains("Ann:") and not str(Session.state.log[-1]).contains("[color=red]"), "a chat line goes into the log, with BBCode defused")
	check(_chat.any(func(t): return "Ann:" in t), "and out to every screen")
	Session._chat_in(ANN, "Psst, Bob", [BOB])
	check(Session.state.log.size() == log_n + 1, "a whisper isn't in the log")
	check(Session._whispers.size() == 1 and "Bob" in Session._whispers[0].names and "Ann" in Session._whispers[0].names and "DM (DM)" in Session._whispers[0].names, "a whisper goes to Ann, Bob and the DM")
	check(_chat.any(func(t): return "whisper to Bob" in t), "the DM sees the whisper")
	Session._chat_in(BOB, "/w ann see you there", [])
	check(Session._whispers.size() == 2 and Session._whispers[1].line.contains("whisper to Ann") and Session._whispers[1].line.contains("see you there"), "/w Name whispers by name (any case)")
	_chat.clear()
	Session._chat_in(BOB, "/w Zed hello", [])
	check(Session._whispers.size() == 2, "a whisper to nobody isn't sent")
	Session._chat_in(ANN, "/roll 2d6+3", [])
	check(str(Session.state.log[-1]).contains("rolls 2d6+3"), "/roll is rolled by the host and logged for everyone")
	var n: int = Session.state.log.size()
	Session._chat_in(ANN, "/hroll 1d20", [])
	check(Session.state.log.size() == n and Session._whispers[-1].line.contains("(private)"), "/hroll goes to the DM only")
	Session._chat_in(ANN, "/roll banana", [])
	check(Session.state.log.size() == n, "dice that can't be read aren't rolled")
	Session._chat_in(ANN, "x".repeat(2000), [])
	check(str(Session.state.log[-1]).length() < 700, "a very long line is cut short")
	check(Session._peer_named("bo") == BOB and Session._peer_named("zz") == 0 and Session._peer_named("dm") == 1, "names match by the start, the DM as \"dm\"")
	# Pings: every screen hears; a flood is held back.
	_pings.clear()
	Session.ping(Vector2i(4, 4))
	check(_pings.size() == 1 and _pings[0][0] == Vector2i(4, 4), "a ping reaches every screen")
	Session.ping(Vector2i(5, 5))
	check(_pings.size() == 1, "a second ping straight after is held back")
	Session._last_ping.clear()
	Session.ping(Vector2i(99, 99))
	check(_pings.size() == 1, "a ping off the map is ignored")
	check(preload("res://scripts/ui/map_view.gd").ruler_feet(Vector2i(0, 0), Vector2i(3, 5)) == 25, "the ruler counts diagonals as 5 ft (3 across, 5 down: 25 ft)")

# ================================================================ saved and back

func _saved_and_back() -> void:
	print("== saved with the game")
	# A custom monster and a background, so the export has something to carry.
	var m := Data.monster("goblin").duplicate(true)
	m.id = MON
	m.name = "Handout Test Goblin"
	CharacterStore.save_custom_monster(m)
	Session.add_monster(MON, Vector2i(15, 3))
	var img := Image.create(320, 240, false, Image.FORMAT_RGB8)
	img.fill(Color(0.2, 0.4, 0.3))
	var bg := CharacterStore.import_background_bytes(img.save_png_to_buffer(), "zz handout test map.png")
	_bg_ids.append(CharacterStore.bg_original_of(bg))
	Session.state.bg = bg
	for o in MapObjects.at(Session.state, Vector2i(6, 3)):
		if MapObjects.is_trap(o):
			o.dc = 19
	check(Session._save_campaign(), "the game saves")
	var book := CharacterStore.load_campaign(GAME)
	check(book.get("table", {}).get("handouts", []).size() == 2 and book.table.journal.size() == 2 and not book.table.notes.is_empty(), "handouts, journal and notes are in the save")
	new_session()
	check(Session.handout_order.size() == 2 and Session.handouts[Session.handout_order[0]].title == "The letter", "handouts come back")
	check(Session.journal.size() == 2 and Session.journal[0].title == "Secrets", "the journal comes back (undo leaves journal entries alone)")
	check(str(Session.scene_notes.get(Session.notes_scene(), "")).begins_with("Goblins"), "the scene notes come back")
	check(Session.my_handouts.size() == 2, "the DM's handout list is filled again")
	var door := MapObjects.door_at(Session.state, Vector2i(10, 6))
	check(not door.is_empty() and eng().cell(Vector2i(10, 6)) == EngineBase.WALL, "the door is back, closed")
	var tr2: Dictionary = {}
	for o in MapObjects.at(Session.state, Vector2i(6, 3)):
		if MapObjects.is_trap(o):
			tr2 = o
	check(not tr2.is_empty() and tr2.trap == "fire_jet" and int(tr2.dc) == 19, "the trap is back with its settings")
	check(Session.state.log.any(func(l): return "Ann:" in str(l) and "Hello" in str(l)), "the chat is in the saved log")

# ================================================================ export and import

func _export_import() -> void:
	print("== campaign export and import")
	var out := OS.get_user_data_dir() + "/zz_handout_test_export"
	_files.append(out + "." + CharacterStore.EXPORT_EXT)
	check(CharacterStore.export_campaign(GAME, out), "the game is exported (%s)" % CharacterStore.export_error)
	var file := out + "." + CharacterStore.EXPORT_EXT
	check(FileAccess.file_exists(file), "as one .%s file" % CharacterStore.EXPORT_EXT)
	var d := CharacterStore.read_campaign_export(file)
	check(not d.is_empty() and d.name == GAME, "it reads back as a Dicehollow campaign")
	check(d.pictures.has(str(Session.state.bg)), "it carries the map picture")
	check(d.originals.size() >= 1, "and the original it was made from")
	check(d.monsters.has(MON), "and the custom monster on the map")
	var hkey: String = str(Session.handouts[Session.handout_order[0]].image)
	check(d.pictures.has(hkey), "and the handout picture")
	check(d.book.get("roster", {}).has("zzhandout0ann") and d.book.roster.zzhandout0ann.get("sheet", {}).get("name", "") != "", "and the roster with Ann's sheet")
	check(str(d.book.get("password", "x")) == "" or d.book.has("password"), "and the password slot")
	# Import on "another computer": the picture, monster and campaign are gone, then come back from the file.
	var bg := str(Session.state.bg)
	var name2 := CharacterStore.free_campaign_name(GAME)
	check(name2 == GAME + " (2)", "a name already taken gets \"(2)\"")
	for id in _bg_ids:
		CharacterStore.delete_bg(id)
	CharacterStore.bg_bytes.erase(hkey)
	DirAccess.remove_absolute(CharacterStore.BG_DIR + "/" + hkey + ".jpg")
	CharacterStore.delete_custom_monster(MON)
	check(not CharacterStore.has_bg(bg) and not Data.monsters.has(MON), "(the picture and monster are gone from this computer)")
	check(CharacterStore.import_campaign(file, name2), "the file is imported as \"%s\"" % name2)
	check(CharacterStore.has_bg(bg) and CharacterStore.has_bg(hkey), "the map and handout pictures are back")
	check(CharacterStore.bg_library().any(func(r): return r.id in _bg_ids), "the original is back in the background library")
	check(Data.monsters.has(MON), "the custom monster is back in the bestiary")
	Session.start_offline("DM", 20, 12)
	Session.open_campaign(name2)
	check(Session.handout_order.size() == 2 and Session.journal.size() == 2 and Session.roster.has("zzhandout0ann"), "the imported game opens with its handouts, journal and characters")
	check(str(Session.state.bg) == bg and CharacterStore.bg_texture(bg) != null, "and its map picture shows")
	check(not MapObjects.door_at(Session.state, Vector2i(10, 6)).is_empty(), "and its door")
	check(CharacterStore.read_campaign_export(OS.get_user_data_dir() + "/no such file.dhcampaign").is_empty() and CharacterStore.export_error != "", "a missing file is refused with a reason")
	var junk := OS.get_user_data_dir() + "/zz_handout_junk.dhcampaign"
	_files.append(junk)
	var jf := FileAccess.open(junk, FileAccess.WRITE)
	jf.store_string("not a campaign")
	jf.close()
	check(CharacterStore.read_campaign_export(junk).is_empty(), "a file that isn't a campaign is refused")

func _cleanup() -> void:
	Session.start_offline("DM", 8, 8)
	Session.campaign_name = ""
	CharacterStore.delete_campaign(GAME)
	CharacterStore.delete_campaign(GAME + " (2)")
	for id in _bg_ids:
		CharacterStore.delete_bg(id)
	for f in _files:
		if FileAccess.file_exists(f):
			DirAccess.remove_absolute(f)
	if Data.custom_monsters.has(MON):
		CharacterStore.delete_custom_monster(MON)
	for id in ["zzhandout0ann", "zzhandout0bob"]:
		CharacterStore.delete_character(id)
