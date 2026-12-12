extends Node
## Saves characters, maps and portraits under user:// and caches portrait textures.

const CHAR_DIR := "user://characters"
const PORTRAIT_DIR := "user://portraits"
const MAP_DIR := "user://maps"
const PORTRAIT_SIZE := 256
const MONSTER_DIR := "user://monsters"
const BG_DIR := "user://backgrounds"
const CAMPAIGN_DIR := "user://campaigns"   # the DM's scene book for each game (see Session "scenes")

var _tex_cache := {}
var portrait_bytes := {}  # key -> PackedByteArray (received over the network or loaded)
var bg_bytes := {}   # key -> jpg bytes
var _bg_cache := {}

func _ready() -> void:
	for d in [CHAR_DIR, PORTRAIT_DIR, MAP_DIR, MONSTER_DIR, BG_DIR, CAMPAIGN_DIR]:
		DirAccess.make_dir_recursive_absolute(d)
	for m in list_custom_monsters():
		Data.register_monster(m)

func new_id() -> String:
	var s = ""
	for i in 16:
		s += "%x" % Dice.rng.randi_range(0, 15)
	return s

# ---------------------------------------------------------------- characters

func list_characters() -> Array:
	var out: Array = []
	var dir = DirAccess.open(CHAR_DIR)
	if dir == null:
		return out
	for f in dir.get_files():
		if f.ends_with(".json"):
			var ch = Data.normalize(JSON.parse_string(FileAccess.get_file_as_string(CHAR_DIR + "/" + f)))
			if ch is Dictionary:
				Inventory.ensure(ch)  # sheets from before inventories get their starting gear
				PortraitTemplates.apply_default(ch)  # no portrait yet: the class icon
				out.append(ch)
	out.sort_custom(func(a, b): return str(a.get("name", "")).naturalnocasecmp_to(str(b.get("name", ""))) < 0)
	return out

func save_character(ch: Dictionary) -> void:
	if ch.get("id", "") == "":
		ch.id = new_id()
	# Written beside the old file first: a crash in the middle of a save must not leave half a character.
	var path: String = CHAR_DIR + "/" + str(ch.id) + ".json"
	var text := JSON.stringify(ch, "\t")
	var f = FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if f == null:
		return
	f.store_string(text)
	var werr: int = f.get_error()
	f.close()
	if werr != OK or FileAccess.get_file_as_string(path + ".tmp") != text:
		DirAccess.remove_absolute(path + ".tmp")
		return
	if DirAccess.rename_absolute(path + ".tmp", path) != OK:
		DirAccess.remove_absolute(path)
		DirAccess.rename_absolute(path + ".tmp", path)

## Save another player's sheet (as the game sent it) as a character of this machine's own: a fresh id, so the two
## never sync or get mistaken for each other, no player name, and its portrait kept on disk. The original is
## never changed. Returns the name it was saved under, or "" if it couldn't be written.
func copy_shared(sheet: Dictionary) -> String:
	if sheet.is_empty():
		return ""
	var ch := Progression.strip_history(sheet)
	ch.id = new_id()
	ch.erase("player")
	var base := str(ch.get("name", "Character")).replace("[Premade] ", "")
	var taken := {}
	for o in list_characters():
		taken[str(o.get("name", "")).to_lower()] = true
	var nm := base
	var n := 1
	while taken.has(nm.to_lower()):
		nm = base + (" (copy)" if n == 1 else " (copy %d)" % n)
		n += 1
	ch.name = nm
	persist_portrait(str(ch.get("portrait", "")))
	save_character(ch)
	return nm if FileAccess.file_exists(CHAR_DIR + "/" + str(ch.id) + ".json") else ""

func delete_character(id: String) -> void:
	DirAccess.remove_absolute(CHAR_DIR + "/" + id + ".json")

func get_character(id: String) -> Dictionary:
	var p = CHAR_DIR + "/" + id + ".json"
	if not FileAccess.file_exists(p):
		return {}
	var ch = Data.normalize(JSON.parse_string(FileAccess.get_file_as_string(p)))
	if ch is Dictionary:
		Inventory.ensure(ch)
		PortraitTemplates.apply_default(ch)
	return ch if ch is Dictionary else {}

# ---------------------------------------------------------------- portraits

## Import any image file as a square 256px portrait. Returns the portrait key or "".
func import_portrait(path: String) -> String:
	var img = Image.load_from_file(path)
	if img == null or img.is_empty():
		return ""
	var side = mini(img.get_width(), img.get_height())
	var x = (img.get_width() - side) / 2
	var y = (img.get_height() - side) / 4  # bias towards the top (faces)
	img = img.get_region(Rect2i(x, y, side, side))
	img.resize(PORTRAIT_SIZE, PORTRAIT_SIZE, Image.INTERPOLATE_LANCZOS)
	return save_portrait_image(img)

## Save a ready-made portrait image under a key (a fresh one if empty). Returns the key or "".
func save_portrait_image(img: Image, key := "") -> String:
	if img == null or img.is_empty():
		return ""
	img.convert(Image.FORMAT_RGBA8)
	if key == "":
		key = new_id()
	if img.save_png(PORTRAIT_DIR + "/" + key + ".png") != OK:
		return ""
	portrait_bytes.erase(key)
	_tex_cache.erase(key)
	return key

func get_portrait_bytes(key: String) -> PackedByteArray:
	if key == "":
		return PackedByteArray()
	if portrait_bytes.has(key):
		return portrait_bytes[key]
	var p = PORTRAIT_DIR + "/" + key + ".png"
	# A class-icon template nobody sent us yet is drawn here from its key.
	if not FileAccess.file_exists(p) and valid_portrait_key(key):
		PortraitTemplates.make_from_key(key)
	if FileAccess.file_exists(p):
		var b = FileAccess.get_file_as_bytes(p)
		portrait_bytes[key] = b
		return b
	return PackedByteArray()

## Portrait keys become file names, so only short [A-Za-z0-9_] keys are accepted from the network.
func valid_portrait_key(key: String) -> bool:
	if key.is_empty() or key.length() > 48:
		return false
	for ch in key:
		if not (ch == "_" or (ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9")):
			return false
	return true

## Write a portrait known only in memory (received over the network) to disk, so a saved character keeps it.
func persist_portrait(key: String) -> void:
	if not valid_portrait_key(key) or not portrait_bytes.has(key):
		return
	var p = PORTRAIT_DIR + "/" + key + ".png"
	if FileAccess.file_exists(p):
		return
	var f = FileAccess.open(p, FileAccess.WRITE)
	if f:
		f.store_buffer(portrait_bytes[key])

func register_portrait(key: String, bytes: PackedByteArray) -> void:
	if key == "" or bytes.is_empty():
		return
	portrait_bytes[key] = bytes
	_tex_cache.erase(key)

func portrait_texture(key: String) -> Texture2D:
	if key == "":
		return null
	if _tex_cache.has(key):
		return _tex_cache[key]
	var bytes = get_portrait_bytes(key)
	if bytes.is_empty():
		return null
	var img = Image.new()
	if img.load_png_from_buffer(bytes) != OK:
		return null
	var tex = ImageTexture.create_from_image(img)
	_tex_cache[key] = tex
	return tex

# ---------------------------------------------------------------- maps

func list_maps() -> Array:
	var out: Array = []
	var dir = DirAccess.open(MAP_DIR)
	if dir:
		for f in dir.get_files():
			if f.ends_with(".json"):
				out.append(f.get_basename())
	out.sort()
	return out

func save_map(name: String, data: Dictionary) -> void:
	var f = FileAccess.open(MAP_DIR + "/" + name.validate_filename() + ".json", FileAccess.WRITE)
	f.store_string(JSON.stringify(data))

func load_map(name: String) -> Dictionary:
	var p = MAP_DIR + "/" + name + ".json"
	if not FileAccess.file_exists(p):
		return {}
	var d = Data.normalize(JSON.parse_string(FileAccess.get_file_as_string(p)))
	return d if d is Dictionary else {}

# ---------------------------------------------------------------- scene books
# One file per game name, in Godot's binary variant format (scenes hold creatures with Vector2i cells and
# fog-of-war masks, which JSON would flatten).

func _campaign_path(game: String) -> String:
	return CAMPAIGN_DIR + "/" + game.strip_edges().validate_filename() + ".scenes"

## Games with a saved scene book (file names).
func list_campaigns() -> Array:
	var out: Array = []
	var dir = DirAccess.open(CAMPAIGN_DIR)
	if dir:
		for f in dir.get_files():
			if f.ends_with(".scenes"):
				out.append(f.get_basename())
	out.sort()
	return out

## Older copies kept beside a campaign file: <file>.bak1 (newest) to .bak3, moved along at most once every
## CAMPAIGN_BACKUP_EVERY seconds, so autosaves a minute apart don't push a good copy out within minutes.
## <file>.start is the campaign as it stood when it was last opened for hosting (see campaign_session_start).
const CAMPAIGN_BACKUPS := 3
const CAMPAIGN_BACKUP_EVERY := 600
## Why the last save_campaign failed ("" when it worked), and which file the last load_campaign read when the
## main one was missing or damaged ("" when it read the main file).
var campaign_error := ""
var campaign_loaded_from := ""

## A campaign file's contents, or {} if it is missing, cut short or not a scene book.
func _read_campaign_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f = FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() < 8:
		return {}
	# store_var writes the size of what follows first: a file cut short (or not a save at all) shows here.
	if int(f.get_32()) != int(f.get_length()) - 4:
		f.close()
		return {}
	f.seek(0)
	var d = f.get_var()
	f.close()
	return d if d is Dictionary and d.get("scenes", null) is Dictionary else {}

## Save a game's book. The new copy is written beside the old one and read back before it takes the old one's
## place, so a crash or a full disk in the middle of a save never costs the last good save. Returns false
## (see campaign_error) when nothing was replaced.
func save_campaign(game: String, book: Dictionary) -> bool:
	campaign_error = ""
	if game.strip_edges().validate_filename() == "":
		campaign_error = "the game has no name to save under"
		return false
	DirAccess.make_dir_recursive_absolute(CAMPAIGN_DIR)
	var path := _campaign_path(game)
	var tmp := path + ".tmp"
	var f = FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		campaign_error = "can't write to %s (error %d)" % [ProjectSettings.globalize_path(CAMPAIGN_DIR), FileAccess.get_open_error()]
		return false
	f.store_var(book)
	var werr: int = f.get_error()
	f.close()
	var back := _read_campaign_file(tmp)
	if werr != OK or back.is_empty() or back.get("scenes", {}).size() != book.get("scenes", {}).size() \
			or back.get("roster", {}).size() != book.get("roster", {}).size():
		DirAccess.remove_absolute(tmp)
		campaign_error = "the new save didn't read back correctly (disk full?)"
		return false
	# Move the backups along, unless the newest one is still fresh (or the save being replaced is damaged:
	# that one is not worth a backup slot).
	if not _read_campaign_file(path).is_empty():
		var newest := path + ".bak1"
		var now := int(Time.get_unix_time_from_system())
		if not FileAccess.file_exists(newest) or now - int(FileAccess.get_modified_time(newest)) >= CAMPAIGN_BACKUP_EVERY:
			for i in range(CAMPAIGN_BACKUPS, 1, -1):
				var older := "%s.bak%d" % [path, i - 1]
				if FileAccess.file_exists(older):
					DirAccess.rename_absolute(older, "%s.bak%d" % [path, i])
			DirAccess.copy_absolute(path, newest)
	var err := DirAccess.rename_absolute(tmp, path)
	if err != OK:
		# Some systems won't rename over a file that exists. The temp copy is complete, and load_campaign
		# reads it if the main file is gone, so taking the old one away first is safe.
		DirAccess.remove_absolute(path)
		err = DirAccess.rename_absolute(tmp, path)
	if err != OK:
		campaign_error = "couldn't put the new save in place (error %d)" % err
		return false
	return true

## Every file a campaign may be read from, best first: the save itself, a finished save that never got
## renamed, then the backups from newest to oldest and the copy from the start of the last session.
func _campaign_sources(game: String) -> Array:
	var path := _campaign_path(game)
	var out: Array = [path, path + ".tmp"]
	for i in range(1, CAMPAIGN_BACKUPS + 1):
		out.append("%s.bak%d" % [path, i])
	out.append(path + ".start")
	out.append(path + ".undo")
	return out

## The copies a saved game can be put back to (the host screen's ⏪ Restore), newest first:
## [{"file": "bak1".."bak3" / "start" / "undo", "label", "saved" (unix time), "scenes", "characters"}].
## Copies that can't be read are left out.
const BACKUP_KINDS := ["bak1", "bak2", "bak3", "start", "undo"]

## Whether any older copy of the game exists (cheap: for the host screen while the name is typed).
func has_campaign_backups(game: String) -> bool:
	if game.strip_edges().validate_filename() == "":
		return false
	var path := _campaign_path(game)
	return BACKUP_KINDS.any(func(k): return FileAccess.file_exists(path + "." + k))

func campaign_backups(game: String) -> Array:
	var out: Array = []
	if game.strip_edges().validate_filename() == "":
		return out
	var path := _campaign_path(game)
	var names := {"start": "From the start of the last session", "undo": "The save replaced by the last restore or loaded slot"}
	for k in BACKUP_KINDS:
		var p: String = path + "." + k
		var d := _read_campaign_file(p)
		if d.is_empty():
			continue
		var t := int(d.get("saved", 0))
		if t <= 0:
			t = int(FileAccess.get_modified_time(p))
		var ros = d.get("roster", {})
		out.append({"file": k, "label": str(names.get(k, "Backup %s" % k.trim_prefix("bak"))), "saved": t,
			"scenes": 0 if d.get("implicit", false) else d.get("scenes", {}).size(), "characters": ros.size() if ros is Dictionary else 0})
	out.sort_custom(func(a, b): return int(a.saved) > int(b.saved))
	return out

## Put a saved game back to one of its copies (see campaign_backups). The save it replaces is kept as
## <file>.undo, so a restore can itself be taken back. Returns false (see campaign_error) when nothing changed.
func restore_campaign_backup(game: String, which: String) -> bool:
	campaign_error = ""
	if not which in BACKUP_KINDS or game.strip_edges().validate_filename() == "":
		campaign_error = "there is no such copy"
		return false
	var path := _campaign_path(game)
	var src: String = path + "." + which
	if _read_campaign_file(src).is_empty():
		campaign_error = "that copy can't be read"
		return false
	var tmp := path + ".tmp"
	var keep := path + ".undo.tmp"
	DirAccess.remove_absolute(keep)
	if not _read_campaign_file(path).is_empty():
		DirAccess.copy_absolute(path, keep)
	DirAccess.remove_absolute(tmp)
	if DirAccess.copy_absolute(src, tmp) != OK or _read_campaign_file(tmp).is_empty():
		DirAccess.remove_absolute(tmp)
		DirAccess.remove_absolute(keep)
		campaign_error = "couldn't copy it (disk full?)"
		return false
	var err := DirAccess.rename_absolute(tmp, path)
	if err != OK:
		DirAccess.remove_absolute(path)   # load_campaign reads the .tmp if the main file is gone
		err = DirAccess.rename_absolute(tmp, path)
	if err != OK:
		campaign_error = "couldn't put the copy in place (error %d)" % err
		return false
	if FileAccess.file_exists(keep):
		DirAccess.remove_absolute(path + ".undo")
		DirAccess.rename_absolute(keep, path + ".undo")
	return true

func load_campaign(game: String) -> Dictionary:
	campaign_loaded_from = ""
	if game.strip_edges().validate_filename() == "":
		return {}
	var sources := _campaign_sources(game)
	for i in sources.size():
		var d := _read_campaign_file(sources[i])
		if not d.is_empty():
			if i > 0:
				campaign_loaded_from = str(sources[i]).get_file()
			return d
	return {}

## Called when a game is opened for hosting: keep a copy of the campaign as it stands now, so a session that
## goes wrong can be undone as a whole (rename <game>.scenes.start to <game>.scenes).
func campaign_session_start(game: String) -> void:
	var path := _campaign_path(game)
	if game.strip_edges().validate_filename() != "" and not _read_campaign_file(path).is_empty():
		DirAccess.copy_absolute(path, path + ".start")

## What a saved game holds, for the host screen: {} if there is none, else {"scenes", "at" (the scene the
## party is in), "saved" (unix time, 0 if unknown), "characters": [{"name", "player", "level"}], "from"}.
func campaign_summary(game: String) -> Dictionary:
	var book := load_campaign(game)
	if book.is_empty():
		return {}
	return _summarize(book)

## Whether a saved book is an Adventure-mode game: saved with the flag, or (older saves) a scene on an
## Adventure map.
static func book_is_adventure(book: Dictionary) -> bool:
	if bool(book.get("adventure", false)):
		return true
	var scs = book.get("scenes", {})
	if scs is Dictionary:
		for sc in scs.values():
			if sc is Dictionary and sc.get("map", null) is Dictionary:
				var st = sc.map.get("stream", {})
				if st is Dictionary and bool(st.get("adv", false)):
					return true
	return false

func _summarize(book: Dictionary) -> Dictionary:
	var implicit: bool = book.get("implicit", false)
	var act = book.get("scenes", {}).get(str(book.get("active", "")), {})
	var chars: Array = []
	var ros = book.get("roster", {})
	if ros is Dictionary:
		for id in ros:
			var e = ros[id]
			if e is Dictionary and e.get("sheet", null) is Dictionary:
				chars.append({"name": str(e.sheet.get("name", "?")), "player": str(e.get("player", "")), "level": Rules.total_level(e.sheet)})
	return {"scenes": 0 if implicit else book.get("scenes", {}).size(), "at": str(act.get("name", "")) if act is Dictionary else "",
		"saved": int(book.get("saved", 0)), "characters": chars, "from": campaign_loaded_from,
		"password": str(book.get("password", "")) if book.get("password", "") is String else "",
		"adventure": book_is_adventure(book)}

func delete_campaign(game: String) -> void:
	if game.strip_edges().validate_filename() == "":
		return
	for p in _campaign_sources(game):
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
	for n in range(1, ADVENTURE_SLOTS + 1):
		delete_slot(game, n)

## The saved games that are Adventure-mode games (file names), most recently played first.
func list_adventures() -> Array:
	var out: Array = []
	for g in list_campaigns():
		var s := campaign_summary(g)
		if not s.is_empty() and s.adventure:
			out.append([g, int(s.saved)])
	out.sort_custom(func(a, b): return a[1] > b[1])
	return out.map(func(e): return e[0])

# ---------------------------------------------------------------- save slots (Adventure mode)
# Besides its own save (written as it goes), an adventure has ADVENTURE_SLOTS slots the player saves into by
# hand: <file>.slot1 .. .slotN beside the campaign file, each a whole book. Loading one puts it in as the
# game's save (CharacterStore.save_campaign, so the save it replaces becomes the newest backup).
const ADVENTURE_SLOTS := 6
var slot_error := ""

func _slot_path(game: String, n: int) -> String:
	return "%s.slot%d" % [_campaign_path(game), n]

## Write `book` into slot n of `game`: a temp copy read back before it replaces the slot. False (see
## slot_error) when the slot is unchanged.
func save_slot(game: String, n: int, book: Dictionary) -> bool:
	slot_error = ""
	if game.strip_edges().validate_filename() == "" or n < 1 or n > ADVENTURE_SLOTS:
		slot_error = "there is no such slot"
		return false
	DirAccess.make_dir_recursive_absolute(CAMPAIGN_DIR)
	var path := _slot_path(game, n)
	var tmp := path + ".tmp"
	var f = FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		slot_error = "can't write to %s (error %d)" % [ProjectSettings.globalize_path(CAMPAIGN_DIR), FileAccess.get_open_error()]
		return false
	f.store_var(book)
	var werr: int = f.get_error()
	f.close()
	if werr != OK or _read_campaign_file(tmp).is_empty():
		DirAccess.remove_absolute(tmp)
		slot_error = "the save didn't read back correctly (disk full?)"
		return false
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	if DirAccess.rename_absolute(tmp, path) != OK:
		slot_error = "couldn't put the save in place"
		return false
	return true

## The book in slot n, or {} for an empty or damaged slot.
func load_slot(game: String, n: int) -> Dictionary:
	if game.strip_edges().validate_filename() == "":
		return {}
	return _read_campaign_file(_slot_path(game, n))

func delete_slot(game: String, n: int) -> void:
	if game.strip_edges().validate_filename() == "":
		return
	for p in [_slot_path(game, n), _slot_path(game, n) + ".tmp"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)

## Every slot of `game`, in order: [{"slot": n, "empty": true}] or the slot's summary (see campaign_summary)
## with "slot" and "empty": false. A damaged slot shows as {"slot", "empty": false, "broken": true}.
func list_slots(game: String) -> Array:
	var out: Array = []
	for n in range(1, ADVENTURE_SLOTS + 1):
		var p := _slot_path(game, n)
		if game.strip_edges().validate_filename() == "" or not FileAccess.file_exists(p):
			out.append({"slot": n, "empty": true})
			continue
		var book := _read_campaign_file(p)
		if book.is_empty():
			out.append({"slot": n, "empty": false, "broken": true})
			continue
		var s := _summarize(book)
		s.slot = n
		s.empty = false
		s.label = str(book.get("slot_label", ""))
		out.append(s)
	return out

## How many slots of `game` hold a save.
func used_slots(game: String) -> int:
	return list_slots(game).filter(func(s): return not s.empty).size()

## Keep the game's save as it is now as <file>.undo (offered by the host screen's ⏪ Restore), before
## something replaces it on purpose (loading a save slot).
func keep_undo(game: String) -> void:
	var path := _campaign_path(game)
	if game.strip_edges().validate_filename() != "" and not _read_campaign_file(path).is_empty():
		DirAccess.copy_absolute(path, path + ".undo")

# ---------------------------------------------------------------- custom monsters

func list_custom_monsters() -> Array:
	var out: Array = []
	var dir = DirAccess.open(MONSTER_DIR)
	if dir:
		for f in dir.get_files():
			if f.ends_with(".json"):
				var m = Data.normalize(JSON.parse_string(FileAccess.get_file_as_string(MONSTER_DIR + "/" + f)))
				if m is Dictionary and m.has("id"):
					out.append(m)
	return out

func save_custom_monster(m: Dictionary) -> void:
	var f = FileAccess.open(MONSTER_DIR + "/" + str(m.id).validate_filename() + ".json", FileAccess.WRITE)
	f.store_string(JSON.stringify(m, "\t"))
	Data.register_monster(m)

func delete_custom_monster(id: String) -> void:
	DirAccess.remove_absolute(MONSTER_DIR + "/" + id.validate_filename() + ".json")
	Data.unregister_monster(id)

# ---------------------------------------------------------------- the DM's NPC library

## NPCs the DM has saved to use again in any game: [{"name", "title", "icon", "color", "greet", "story"}], by name.
const NPC_LIBRARY := "user://npcs.json"
const NPC_FIELDS := ["name", "title", "icon", "color", "greet", "story"]

func npc_library() -> Array:
	if not FileAccess.file_exists(NPC_LIBRARY):
		return []
	var arr = JSON.parse_string(FileAccess.get_file_as_string(NPC_LIBRARY))
	if not arr is Array:
		return []
	var out: Array = []
	for e in arr:
		if e is Dictionary and str(e.get("name", "")) != "":
			var o := {}
			for k in NPC_FIELDS:
				o[k] = str(e.get(k, ""))
			out.append(o)
	return out

## Save NPC `o` (an NPC object or library entry) to the library; one with the same name is replaced.
func save_npc(o: Dictionary) -> void:
	var entry := {}
	for k in NPC_FIELDS:
		entry[k] = str(o.get(k, ""))
	if entry.name == "":
		return
	var lib := npc_library().filter(func(e): return str(e.name) != str(entry.name))
	lib.append(entry)
	lib.sort_custom(func(a, b): return str(a.name).naturalnocasecmp_to(str(b.name)) < 0)
	_write_npcs(lib)

func delete_npc(npc_name: String) -> void:
	_write_npcs(npc_library().filter(func(e): return str(e.name) != npc_name))

func _write_npcs(lib: Array) -> void:
	var f := FileAccess.open(NPC_LIBRARY, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(lib, "\t"))

# ---------------------------------------------------------------- map backgrounds

## A background is stored three ways under BG_DIR:
##  originals/<id>.<ext>  the file as imported, never re-compressed (id = hash of its bytes);
##  <key>.jpg              the working copy the map draws and players download (key = hash of its bytes), sized
##                         for how the picture is lined up (BgAlign.store_scale): about 64-100 px per square;
##  thumbs/<id>.jpg        a small preview for the background library.
## library.json lists the originals ({id: {name, w, h, ext, added}}) and which original each working copy came
## from ("works": {key: id}). Players keep the working copies they download in the same folder, so a player who
## rejoins (or comes back next session) doesn't download them again. Keys from before this (16 random hex digits)
## still load.
const BG_ORIG_DIR := BG_DIR + "/originals"
const BG_THUMB_DIR := BG_DIR + "/thumbs"
const BG_LIBRARY := BG_DIR + "/library.json"
const BG_THUMB := 192
const BG_EXTS := ["png", "jpg", "jpeg", "webp", "bmp"]
var _bg_lib := {}

## The content key of some bytes: the first 32 hex digits of their SHA-256.
static func bg_hash(bytes: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	return ctx.finish().hex_encode().left(32)

## A key made from content (as opposed to an old random one): what arrives under it can be checked.
static func is_hash_key(key: String) -> bool:
	return key.length() == 32 and key.is_valid_hex_number()

func _lib() -> Dictionary:
	if _bg_lib.is_empty():
		var d = JSON.parse_string(FileAccess.get_file_as_string(BG_LIBRARY)) if FileAccess.file_exists(BG_LIBRARY) else null
		_bg_lib = d if d is Dictionary else {}
		if not _bg_lib.get("originals", null) is Dictionary: _bg_lib.originals = {}
		if not _bg_lib.get("works", null) is Dictionary: _bg_lib.works = {}
	return _bg_lib

func _save_lib() -> void:
	DirAccess.make_dir_recursive_absolute(BG_DIR)
	var f := FileAccess.open(BG_LIBRARY, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(_lib(), "\t"))

static func _image_from_bytes(bytes: PackedByteArray, ext := "") -> Image:
	var img := Image.new()
	var order := ["png", "jpg", "webp", "bmp"]
	ext = ext.to_lower().replace("jpeg", "jpg")
	if ext in order:
		order.erase(ext)
		order.push_front(ext)
	for e in order:
		var err := ERR_FILE_UNRECOGNIZED
		match e:
			"png": err = img.load_png_from_buffer(bytes)
			"jpg": err = img.load_jpg_from_buffer(bytes)
			"webp": err = img.load_webp_from_buffer(bytes)
			"bmp": err = img.load_bmp_from_buffer(bytes)
		if err == OK and not img.is_empty():
			return img
	return null

## Import an image file as a map background. Returns its key, or "" when it can't be read.
func import_background(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	return import_background_bytes(FileAccess.get_file_as_bytes(path), path.get_file())

## Import a picture from bytes (a file, or the image inside a VTT export). The original is kept; the working
## copy is made for `rect` (how it will be lined up), or capped at BgAlign.UNALIGNED_CAP when that isn't known.
func import_background_bytes(bytes: PackedByteArray, file_name: String, rect: Array = []) -> String:
	var ext := file_name.get_extension().to_lower().replace("jpeg", "jpg")
	var img := _image_from_bytes(bytes, ext)
	if img == null:
		return ""
	if not ext in BG_EXTS:
		ext = "png"
	var id := bg_hash(bytes)
	DirAccess.make_dir_recursive_absolute(BG_ORIG_DIR)
	DirAccess.make_dir_recursive_absolute(BG_THUMB_DIR)
	var lib := _lib()
	if not lib.originals.has(id):
		var f := FileAccess.open("%s/%s.%s" % [BG_ORIG_DIR, id, ext], FileAccess.WRITE)
		if f == null:
			return ""
		f.store_buffer(bytes)
		f.close()
		var th := img.duplicate() as Image
		var tf := float(BG_THUMB) / maxi(th.get_width(), th.get_height())
		if tf < 1.0:
			th.resize(maxi(1, roundi(th.get_width() * tf)), maxi(1, roundi(th.get_height() * tf)), Image.INTERPOLATE_BILINEAR)
		th.convert(Image.FORMAT_RGB8)
		th.save_jpg("%s/%s.jpg" % [BG_THUMB_DIR, id], 0.8)
		lib.originals[id] = {"name": file_name.get_file().left(120), "w": img.get_width(), "h": img.get_height(), "ext": ext,
			"added": int(Time.get_unix_time_from_system())}
	return _bake(id, img, rect)

## The working copy of original `id` (its image already loaded) for a picture placed at `rect`.
func _bake(id: String, img: Image, rect: Array) -> String:
	var f := BgAlign.store_scale(Vector2(img.get_width(), img.get_height()), rect, BgAlign.max_texture_size())
	var work := img.duplicate() as Image
	if work.is_compressed():
		work.decompress()
	if f < 0.999:
		work.resize(maxi(1, roundi(work.get_width() * f)), maxi(1, roundi(work.get_height() * f)), Image.INTERPOLATE_LANCZOS)
	work.convert(Image.FORMAT_RGB8)
	var out := work.save_jpg_to_buffer(0.9)
	var key := bg_hash(out)
	var p := BG_DIR + "/" + key + ".jpg"
	if not FileAccess.file_exists(p):
		var fw := FileAccess.open(p, FileAccess.WRITE)
		if fw == null:
			return ""
		fw.store_buffer(out)
	bg_bytes[key] = out
	_lib().works[key] = id
	_save_lib()
	return key

## Once the DM has lined a picture up: the working copy sized for that placement (a new key), made again from
## the original so nothing is compressed twice. The same key when it is already the right size, or when there is
## no original here (an old background, or one received from a host).
func rebake(key: String, rect: Array) -> String:
	var id := str(_lib().works.get(key, ""))
	var meta = _lib().originals.get(id, null)
	if id == "" or not meta is Dictionary or rect.is_empty():
		return key
	var osz := Vector2(int(meta.w), int(meta.h))
	var f := BgAlign.store_scale(osz, rect, BgAlign.max_texture_size())
	var want := Vector2i(maxi(1, roundi(osz.x * f)), maxi(1, roundi(osz.y * f))) if f < 0.999 else Vector2i(osz)
	var cur := bg_size(key)
	if cur == want:
		return key
	var path := "%s/%s.%s" % [BG_ORIG_DIR, id, str(meta.get("ext", "png"))]
	if not FileAccess.file_exists(path):
		return key
	var img := _image_from_bytes(FileAccess.get_file_as_bytes(path), str(meta.get("ext", "")))
	if img == null:
		return key
	var nk := _bake(id, img, rect)
	return nk if nk != "" else key

## Pixel size of a working copy (Vector2i.ZERO if unknown), read from the JPEG header without decoding it.
func bg_size(key: String) -> Vector2i:
	var b := get_bg_bytes(key)
	var i := 2
	while i + 9 < b.size():
		if b[i] != 0xFF:
			i += 1
			continue
		var mk := b[i + 1]
		if mk in [0xC0, 0xC1, 0xC2]:
			return Vector2i((b[i + 7] << 8) | b[i + 8], (b[i + 5] << 8) | b[i + 6])
		i += 2 + ((b[i + 2] << 8) | b[i + 3])
	var tex := bg_texture(key)
	return Vector2i(tex.get_size()) if tex else Vector2i.ZERO

## The size of the picture as imported (what the DM's numbers refer to): the original's, else the working copy's.
func bg_source_size(key: String) -> Vector2:
	var meta = _lib().originals.get(str(_lib().works.get(key, "")), null)
	if meta is Dictionary:
		return Vector2(int(meta.w), int(meta.h))
	return Vector2(bg_size(key))

## The file name the picture was imported from ("" if unknown): "Crypt_30x20.jpg" says how many squares it is.
func bg_source_name(key: String) -> String:
	var meta = _lib().originals.get(str(_lib().works.get(key, "")), null)
	return str(meta.get("name", "")) if meta is Dictionary else ""

## The full-size original as an Image (for finding its printed grid), else the working copy.
func bg_source_image(key: String) -> Image:
	var id := str(_lib().works.get(key, ""))
	var meta = _lib().originals.get(id, null)
	if meta is Dictionary:
		var path := "%s/%s.%s" % [BG_ORIG_DIR, id, str(meta.get("ext", "png"))]
		if FileAccess.file_exists(path):
			var img := _image_from_bytes(FileAccess.get_file_as_bytes(path), str(meta.get("ext", "")))
			if img:
				return img
	return _image_from_bytes(get_bg_bytes(key), "jpg")

## Pictures imported before the library existed (BG_DIR/<16 random hex digits>.jpg) join it once, as their own
## originals, so they can be picked and deleted like the rest. Downloads from a host (content keys) don't.
func _adopt_old_backgrounds() -> void:
	var lib := _lib()
	if lib.get("adopted", false):
		return
	lib.adopted = true
	var d := DirAccess.open(BG_DIR)
	if d:
		for f in d.get_files():
			var k := f.get_basename()
			if f.get_extension() != "jpg" or k.length() != 16 or not k.is_valid_hex_number() or lib.works.has(k):
				continue
			var bytes := FileAccess.get_file_as_bytes(BG_DIR + "/" + f)
			var img := _image_from_bytes(bytes, "jpg")
			if img == null:
				continue
			var id := bg_hash(bytes)
			DirAccess.make_dir_recursive_absolute(BG_ORIG_DIR)
			DirAccess.make_dir_recursive_absolute(BG_THUMB_DIR)
			DirAccess.copy_absolute(BG_DIR + "/" + f, "%s/%s.jpg" % [BG_ORIG_DIR, id])
			var th := img.duplicate() as Image
			var tf := float(BG_THUMB) / maxi(th.get_width(), th.get_height())
			if tf < 1.0:
				th.resize(maxi(1, roundi(th.get_width() * tf)), maxi(1, roundi(th.get_height() * tf)), Image.INTERPOLATE_BILINEAR)
			th.save_jpg("%s/%s.jpg" % [BG_THUMB_DIR, id], 0.8)
			var when := int(FileAccess.get_modified_time(BG_DIR + "/" + f))
			lib.originals[id] = {"name": "Picture from %s" % Time.get_date_string_from_unix_time(when), "w": img.get_width(), "h": img.get_height(),
				"ext": "jpg", "added": when}
			lib.works[k] = id
	_save_lib()

## The background library: [{"id", "name", "w", "h", "added", "key" (its newest working copy), "thumb"}], newest first.
func bg_library() -> Array:
	_adopt_old_backgrounds()
	var lib := _lib()
	var newest := {}
	for k in lib.works:
		var id := str(lib.works[k])
		if FileAccess.file_exists(BG_DIR + "/" + str(k) + ".jpg"):
			newest[id] = str(k)
	var out: Array = []
	for id in lib.originals:
		var m: Dictionary = lib.originals[id]
		var thumb: Texture2D = null
		var tp := "%s/%s.jpg" % [BG_THUMB_DIR, id]
		if FileAccess.file_exists(tp):
			var ti := Image.load_from_file(tp)
			if ti:
				thumb = ImageTexture.create_from_image(ti)
		out.append({"id": str(id), "name": str(m.get("name", "")), "w": int(m.get("w", 0)), "h": int(m.get("h", 0)),
			"added": int(m.get("added", 0)), "key": str(newest.get(id, "")), "thumb": thumb})
	out.sort_custom(func(a, b): return a.added > b.added)
	return out

## Which library picture a working copy came from ("" if none).
func bg_original_of(key: String) -> String:
	return str(_lib().works.get(key, ""))

## The working copy to use for library picture `id`: its newest one, or a fresh one made from the original.
func bg_key_for(id: String) -> String:
	for row in bg_library():
		if row.id == id:
			if row.key != "":
				return row.key
			var meta: Dictionary = _lib().originals[id]
			var path := "%s/%s.%s" % [BG_ORIG_DIR, id, str(meta.get("ext", "png"))]
			var img := _image_from_bytes(FileAccess.get_file_as_bytes(path), str(meta.get("ext", ""))) if FileAccess.file_exists(path) else null
			return _bake(id, img, []) if img else ""
	return ""

## Delete a library picture: its original, thumbnail and every working copy. Maps that use it lose their background.
func delete_bg(id: String) -> void:
	var lib := _lib()
	var meta = lib.originals.get(id, null)
	if meta is Dictionary:
		DirAccess.remove_absolute("%s/%s.%s" % [BG_ORIG_DIR, id, str(meta.get("ext", "png"))])
	DirAccess.remove_absolute("%s/%s.jpg" % [BG_THUMB_DIR, id])
	for k in lib.works.keys():
		if str(lib.works[k]) == id:
			DirAccess.remove_absolute(BG_DIR + "/" + str(k) + ".jpg")
			bg_bytes.erase(k)
			_bg_cache.erase(k)
			lib.works.erase(k)
	lib.originals.erase(id)
	_save_lib()

## Where working copies are read from and downloads are kept. A test that runs a host and a player on one machine
## gives the player its own folder (bg_cache_dir), or the player would find the host's copy and never download it.
var bg_cache_dir := ""

func _bg_dir() -> String:
	return bg_cache_dir if bg_cache_dir != "" else BG_DIR

## True when this machine has the picture (in memory or on disk), so it needn't be downloaded.
func has_bg(key: String) -> bool:
	return key != "" and (bg_bytes.has(key) or FileAccess.file_exists(_bg_dir() + "/" + key.validate_filename() + ".jpg"))

func get_bg_bytes(key: String) -> PackedByteArray:
	if key == "":
		return PackedByteArray()
	if bg_bytes.has(key):
		return bg_bytes[key]
	var p = _bg_dir() + "/" + key.validate_filename() + ".jpg"
	if FileAccess.file_exists(p):
		bg_bytes[key] = FileAccess.get_file_as_bytes(p)
		return bg_bytes[key]
	return PackedByteArray()

## A picture received from the host. Content keys are checked against the bytes and kept on disk for next time.
## Returns false (and keeps nothing) when the bytes don't match their key.
func register_bg(key: String, bytes: PackedByteArray) -> bool:
	if key == "" or bytes.is_empty():
		return false
	if is_hash_key(key):
		if bg_hash(bytes) != key:
			return false
		var p := _bg_dir() + "/" + key + ".jpg"
		if not FileAccess.file_exists(p):
			DirAccess.make_dir_recursive_absolute(_bg_dir())
			var f := FileAccess.open(p, FileAccess.WRITE)
			if f:
				f.store_buffer(bytes)
	bg_bytes[key] = bytes
	_bg_cache.erase(key)
	return true

func bg_texture(key: String) -> Texture2D:
	if key == "":
		return null
	if _bg_cache.has(key):
		return _bg_cache[key]
	var bytes = get_bg_bytes(key)
	if bytes.is_empty():
		return null
	var img = Image.new()
	if img.load_jpg_from_buffer(bytes) != OK:
		return null
	# A picture bigger than this machine's graphics card can hold is shrunk here (drawn at the same place).
	var mx := BgAlign.max_texture_size()
	if maxi(img.get_width(), img.get_height()) > mx:
		var f := float(mx) / maxi(img.get_width(), img.get_height())
		img.resize(maxi(1, int(img.get_width() * f)), maxi(1, int(img.get_height() * f)), Image.INTERPOLATE_BILINEAR)
	var tex = ImageTexture.create_from_image(img)
	_bg_cache[key] = tex
	return tex


# ---------------------------------------------------------------- campaign export and import
# One file carries a whole game to another computer (plan chat 9): the saved scene book (scenes, maps, the
# roster with every character's sheet, handouts, journal, notes, settings and password), the custom monsters it
# uses, its map and handout pictures (the working copies the maps draw, and the originals they were made from,
# so a map can still be lined up again), and the characters' portraits. Godot's variant format, compressed.

const EXPORT_EXT := "dhcampaign"
const EXPORT_FORMAT := "dicehollow-campaign"
const EXPORT_VERSION := 1
var export_error := ""

## Every picture key a book uses: map pictures in each scene, handout pictures.
static func _book_pictures(book: Dictionary) -> Array:
	var keys := {}
	for sc in book.get("scenes", {}).values():
		if sc is Dictionary and sc.get("map", null) is Dictionary and str(sc.map.get("bg", "")) != "":
			keys[str(sc.map.bg)] = true
	var t = book.get("table", {})
	if t is Dictionary:
		for h in t.get("handouts", []):
			if h is Dictionary and str(h.get("image", "")) != "":
				keys[str(h.image)] = true
	return keys.keys()

## Every portrait key a book uses: the roster's sheets and the creatures left in its scenes.
static func _book_portraits(book: Dictionary) -> Array:
	var keys := {}
	var ros = book.get("roster", {})
	if ros is Dictionary:
		for e in ros.values():
			if e is Dictionary and e.get("sheet", null) is Dictionary and str(e.sheet.get("portrait", "")) != "":
				keys[str(e.sheet.portrait)] = true
			if e is Dictionary and e.get("c", null) is Dictionary and str(e.c.get("portrait", "")) != "":
				keys[str(e.c.portrait)] = true
	for sc in book.get("scenes", {}).values():
		if sc is Dictionary and sc.get("live", null) is Dictionary:
			for c in sc.live.get("creatures", []):
				if c is Dictionary and str(c.get("portrait", "")) != "":
					keys[str(c.portrait)] = true
	return keys.keys()

## Custom monster ids a book uses: in its maps, and among the creatures left in its scenes.
static func _book_monsters(book: Dictionary) -> Array:
	var ids := {}
	for sc in book.get("scenes", {}).values():
		if not sc is Dictionary:
			continue
		if sc.get("map", null) is Dictionary:
			for mid in sc.map.get("custom_monsters", {}):
				ids[str(mid)] = true
			for m in sc.map.get("monsters", []):
				if m is Dictionary:
					ids[str(m.get("mid", ""))] = true
		if sc.get("live", null) is Dictionary:
			for c in sc.live.get("creatures", []) + sc.live.get("reserve", {}).values():
				if c is Dictionary:
					ids[str(c.get("monster_id", ""))] = true
	return ids.keys().filter(func(id): return id != "" and Data.custom_monsters.has(id))

## Write game `game` (as last saved) to `path`. Returns false (see export_error) when it can't.
func export_campaign(game: String, path: String) -> bool:
	export_error = ""
	var book := load_campaign(game)
	if book.is_empty():
		export_error = "there is no saved game called \"%s\"" % game
		return false
	var pictures := {}
	var originals := {}
	for key in _book_pictures(book):
		var bytes := get_bg_bytes(str(key))
		if bytes.is_empty():
			continue
		pictures[key] = bytes
		var id := bg_original_of(str(key))
		var meta = _lib().originals.get(id, null)
		if id != "" and meta is Dictionary and not originals.has(id):
			var op := "%s/%s.%s" % [BG_ORIG_DIR, id, str(meta.get("ext", "png"))]
			if FileAccess.file_exists(op):
				originals[id] = {"meta": meta.duplicate(), "bytes": FileAccess.get_file_as_bytes(op), "works": [key]}
		elif originals.has(id):
			originals[id].works.append(key)
	var portraits := {}
	for key in _book_portraits(book):
		var pb := get_portrait_bytes(str(key))
		if not pb.is_empty() and valid_portrait_key(str(key)):
			portraits[key] = pb
	var monsters := {}
	for mid in _book_monsters(book):
		monsters[mid] = Data.custom_monsters[mid].duplicate(true)
	var out := {"format": EXPORT_FORMAT, "version": EXPORT_VERSION, "app": str(ProjectSettings.get_setting("application/config/version", "dev")),
		"name": game, "exported": int(Time.get_unix_time_from_system()), "book": book, "pictures": pictures, "originals": originals,
		"portraits": portraits, "monsters": monsters}
	if not path.get_extension().to_lower() == EXPORT_EXT:
		path += "." + EXPORT_EXT
	var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		export_error = "can't write %s (error %d)" % [path, FileAccess.get_open_error()]
		return false
	f.store_var(out)
	var err := f.get_error()
	f.close()
	if err != OK:
		export_error = "writing %s failed (error %d)" % [path, err]
		return false
	return true

## What an exported file holds, checked: {} (see export_error) when it isn't one.
func read_campaign_export(path: String) -> Dictionary:
	export_error = ""
	if not FileAccess.file_exists(path):
		export_error = "the file isn't there"
		return {}
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		export_error = "the file can't be read"
		return {}
	var d = f.get_var()
	f.close()
	if not d is Dictionary or str(d.get("format", "")) != EXPORT_FORMAT or not d.get("book", null) is Dictionary or not d.book.get("scenes", null) is Dictionary:
		export_error = "it isn't a Dicehollow campaign file"
		return {}
	if int(d.get("version", 0)) > EXPORT_VERSION:
		export_error = "it was made by a newer Dicehollow (%s): update first" % str(d.get("app", "?"))
		return {}
	return d

## A game name not taken yet: `want`, or "want (2)", "want (3)"...
func free_campaign_name(want: String) -> String:
	want = want.strip_edges()
	if want.validate_filename() == "":
		want = "Imported game"
	var taken := list_campaigns()
	if not want.validate_filename() in taken:
		return want
	var n := 2
	while ("%s (%d)" % [want, n]).validate_filename() in taken:
		n += 1
	return "%s (%d)" % [want, n]

## Bring an exported game onto this computer as `game` (a free name: see free_campaign_name). Pictures go into
## the background library, portraits into the portrait folder, custom monsters into the bestiary (one already
## here under the same id is kept as it is). Returns false (see export_error) when nothing was imported.
func import_campaign(path: String, game: String) -> bool:
	var d := read_campaign_export(path)
	if d.is_empty():
		return false
	var lib := _lib()
	DirAccess.make_dir_recursive_absolute(BG_ORIG_DIR)
	DirAccess.make_dir_recursive_absolute(BG_THUMB_DIR)
	var pics = d.get("pictures", {})
	if pics is Dictionary:
		for key in pics:
			if pics[key] is PackedByteArray and is_hash_key(str(key)) and bg_hash(pics[key]) == str(key):
				var p := BG_DIR + "/" + str(key) + ".jpg"
				if not FileAccess.file_exists(p):
					var fw := FileAccess.open(p, FileAccess.WRITE)
					if fw:
						fw.store_buffer(pics[key])
	var origs = d.get("originals", {})
	if origs is Dictionary:
		for id in origs:
			var o = origs[id]
			if not o is Dictionary or not o.get("bytes", null) is PackedByteArray or not o.get("meta", null) is Dictionary:
				continue
			if bg_hash(o.bytes) != str(id):
				continue
			var ext := str(o.meta.get("ext", "png")).validate_filename()
			if not ext in BG_EXTS:
				ext = "png"
			if not lib.originals.has(id):
				var fo := FileAccess.open("%s/%s.%s" % [BG_ORIG_DIR, id, ext], FileAccess.WRITE)
				if fo == null:
					continue
				fo.store_buffer(o.bytes)
				fo.close()
				var img := _image_from_bytes(o.bytes, ext)
				if img:
					var th := img.duplicate() as Image
					var tf := float(BG_THUMB) / maxi(th.get_width(), th.get_height())
					if tf < 1.0:
						th.resize(maxi(1, roundi(th.get_width() * tf)), maxi(1, roundi(th.get_height() * tf)), Image.INTERPOLATE_BILINEAR)
					th.convert(Image.FORMAT_RGB8)
					th.save_jpg("%s/%s.jpg" % [BG_THUMB_DIR, id], 0.8)
				lib.originals[id] = {"name": str(o.meta.get("name", "Imported picture")).left(120), "w": int(o.meta.get("w", 0)), "h": int(o.meta.get("h", 0)),
					"ext": ext, "added": int(Time.get_unix_time_from_system())}
			for key in o.get("works", []):
				if is_hash_key(str(key)) and FileAccess.file_exists(BG_DIR + "/" + str(key) + ".jpg"):
					lib.works[str(key)] = str(id)
		_save_lib()
	var ports = d.get("portraits", {})
	if ports is Dictionary:
		DirAccess.make_dir_recursive_absolute(PORTRAIT_DIR)
		for key in ports:
			if valid_portrait_key(str(key)) and ports[key] is PackedByteArray and Image.new().load_png_from_buffer(ports[key]) == OK:
				register_portrait(str(key), ports[key])
				persist_portrait(str(key))
	var mons = d.get("monsters", {})
	if mons is Dictionary:
		for mid in mons:
			var m = Data.normalize(mons[mid])
			if m is Dictionary and str(m.get("id", "")) == str(mid) and not Data.monsters.has(str(mid)):
				DirAccess.make_dir_recursive_absolute(MONSTER_DIR)
				save_custom_monster(m)
	var book: Dictionary = d.book
	if not save_campaign(game, book):
		export_error = campaign_error
		return false
	return true

## A picture for a handout: kept like a map picture's working copy (a jpg named by the hash of its bytes, at
## most 2048 px a side), so it reaches players the same way. Returns its key, or "" when it can't be read.
func import_handout_image(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var bytes := FileAccess.get_file_as_bytes(path)
	var img := _image_from_bytes(bytes, path.get_extension().to_lower().replace("jpeg", "jpg"))
	if img == null:
		return ""
	return handout_image_from(img)

func handout_image_from(img: Image) -> String:
	var work := img.duplicate() as Image
	if work.is_compressed():
		work.decompress()
	var f := 2048.0 / maxi(work.get_width(), work.get_height())
	if f < 1.0:
		work.resize(maxi(1, roundi(work.get_width() * f)), maxi(1, roundi(work.get_height() * f)), Image.INTERPOLATE_LANCZOS)
	work.convert(Image.FORMAT_RGB8)
	var out := work.save_jpg_to_buffer(0.9)
	var key := bg_hash(out)
	DirAccess.make_dir_recursive_absolute(BG_DIR)
	var p := BG_DIR + "/" + key + ".jpg"
	if not FileAccess.file_exists(p):
		var fw := FileAccess.open(p, FileAccess.WRITE)
		if fw == null:
			return ""
		fw.store_buffer(out)
	bg_bytes[key] = out
	return key

# ---------------------------------------------------------------- premade characters

## Quill and Tamsin wear scale mail on Strength 8: with the whole dungeoneer's pack they carried 135 lb, over
## their 120 lb limit (speed 5 ft). They start with a lighter pack instead (the user's choice, 2026-11): two days
## of rations, two torches, no hammer or pitons.
func _lighter_pack(ch: Dictionary) -> void:
	Inventory.starting_inventory(ch)
	var keep := {"rations": 2, "torch": 2, "hammer": 0, "piton": 0}
	for e in Inventory.list(ch).duplicate():
		var id := str(e.get("id", ""))
		if keep.has(id) and int(e.get("qty", 1)) > int(keep[id]):
			Inventory.take(ch, str(e.uid), int(e.get("qty", 1)) - int(keep[id]))

func premades() -> Array:
	var out: Array = []
	# Based on C:\D&D\scribe-artificer-sheet.html (Artificer 1 / Order of Scribes wizard).
	var scribe = Rules.new_character()
	scribe.merge({"name": "Quill (Scribe Artificer)", "alignment": "ng", "race": "variant_human", "race_asi_choice": ["con", "int"], "background": "sage",
		"base_scores": {"str": 8, "dex": 14, "con": 15, "int": 15, "wis": 10, "cha": 8}, "feats": ["lucky"],
		"classes": [{"id": "artificer", "level": 1, "subclass": ""}, {"id": "wizard", "level": 4, "subclass": "scribes"}],
		"asi": [{"class": "wizard", "level": 4, "type": "asi", "a": "int", "b": "int"}],
		"skills": ["investigation", "perception", "insight"],
		"spells": {"artificer": ["guidance", "magic_stone", "cure_wounds", "faerie_fire", "sanctuary"],
			"wizard": ["fire_bolt", "mind_sliver", "minor_illusion", "mage_hand", "shield", "sleep", "magic_missile", "absorb_elements", "web", "misty_step", "tashas_mind_whip", "dragons_breath"]},
		"spellbook": ["shield", "find_familiar", "sleep", "magic_missile", "absorb_elements", "detect_magic", "chromatic_orb", "tashas_hideous_laughter", "web", "misty_step", "tashas_mind_whip", "dragons_breath"],
		"equipment": {"armor": "scale_mail", "shield": true, "weapons": ["light_crossbow", "dagger"], "weapon_bonus": 0, "armor_bonus": 0},
		"color": "#c08a3e"}, true)
	_lighter_pack(scribe)
	out.append(scribe)
	# Based on C:\D&D\chronurgist-sheet.html (Artificer 1 / Chronurgy wizard).
	var chrono = Rules.new_character()
	chrono.merge({"name": "Tamsin (Chronurgist)", "alignment": "ln", "race": "variant_human", "race_asi_choice": ["con", "int"], "background": "sage",
		"base_scores": {"str": 8, "dex": 14, "con": 15, "int": 15, "wis": 10, "cha": 8}, "feats": ["lucky"],
		"classes": [{"id": "artificer", "level": 1, "subclass": ""}, {"id": "wizard", "level": 4, "subclass": "chronurgy"}],
		"asi": [{"class": "wizard", "level": 4, "type": "asi", "a": "int", "b": "int"}],
		"skills": ["investigation", "perception", "insight"],
		"spells": {"artificer": ["guidance", "magic_stone", "cure_wounds", "faerie_fire", "sanctuary"],
			"wizard": ["mind_sliver", "toll_the_dead", "minor_illusion", "ray_of_frost", "shield", "sleep", "magic_missile", "absorb_elements", "tashas_hideous_laughter", "web", "rope_trick", "misty_step"]},
		"spellbook": ["shield", "sleep", "magic_missile", "find_familiar", "absorb_elements", "comprehend_languages", "gift_of_alacrity", "tashas_hideous_laughter", "web", "rope_trick", "tashas_mind_whip", "misty_step"],
		"equipment": {"armor": "scale_mail", "shield": true, "weapons": ["light_crossbow", "dagger"], "weapon_bonus": 0, "armor_bonus": 0},
		"color": "#4a3fc9"}, true)
	_lighter_pack(chrono)
	out.append(chrono)
	var cleric = Rules.new_character()
	cleric.merge({"name": "Brannoc (Twilight Cleric)", "alignment": "lg", "race": "dwarf", "subrace": "hill", "background": "acolyte",
		"base_scores": {"str": 14, "dex": 10, "con": 14, "int": 8, "wis": 15, "cha": 10},
		"classes": [{"id": "cleric", "level": 5, "subclass": "twilight"}],
		"asi": [{"class": "cleric", "level": 4, "type": "asi", "a": "wis", "b": "wis"}],
		"skills": ["medicine", "persuasion"],
		"spells": {"cleric": ["sacred_flame", "toll_the_dead", "guidance", "thaumaturgy", "bless", "healing_word", "cure_wounds", "guiding_bolt", "spiritual_weapon", "aid", "spirit_guardians", "revivify", "mass_healing_word"]},
		"equipment": {"armor": "chain_mail", "shield": true, "weapons": ["warhammer", "light_crossbow"], "weapon_bonus": 0, "armor_bonus": 0},
		"color": "#3a5a9f"}, true)
	out.append(cleric)
	var fighter = Rules.new_character()
	fighter.merge({"name": "Grukka (Battle Master)", "alignment": "cn", "race": "half_orc", "background": "soldier",
		"base_scores": {"str": 15, "dex": 13, "con": 14, "int": 8, "wis": 12, "cha": 10},
		"classes": [{"id": "fighter", "level": 5, "subclass": "battle_master"}],
		"asi": [{"class": "fighter", "level": 4, "type": "feat", "feat": "great_weapon_master"}],
		"skills": ["perception", "survival"], "fighting_styles": ["great_weapon_fighting"], "maneuvers": ["precision", "trip", "riposte"],
		"equipment": {"armor": "chain_mail", "shield": false, "weapons": ["greatsword", "javelin"], "weapon_bonus": 0, "armor_bonus": 0},
		"color": "#7a3a2a"}, true)
	out.append(fighter)
	var rogue = Rules.new_character()
	rogue.merge({"name": "Pip (Swashbuckler)", "alignment": "cg", "race": "halfling", "subrace": "lightfoot", "background": "urchin",
		"base_scores": {"str": 8, "dex": 15, "con": 14, "int": 10, "wis": 12, "cha": 13},
		"classes": [{"id": "rogue", "level": 5, "subclass": "swashbuckler"}],
		"asi": [{"class": "rogue", "level": 4, "type": "asi", "a": "dex", "b": "dex"}],
		"skills": ["acrobatics", "perception", "deception", "persuasion"], "expertise": ["stealth", "perception"],
		"equipment": {"armor": "studded_leather", "shield": false, "weapons": ["rapier", "dagger", "shortbow"], "weapon_bonus": 0, "armor_bonus": 0},
		"color": "#2f7a4a"}, true)
	out.append(rogue)
	var paladin = Rules.new_character()
	paladin.merge({"name": "Seraphine (Vengeance Paladin)", "alignment": "ln", "race": "dragonborn", "subrace": "gold", "background": "noble",
		"base_scores": {"str": 15, "dex": 8, "con": 13, "int": 8, "wis": 12, "cha": 15},
		"classes": [{"id": "paladin", "level": 5, "subclass": "vengeance"}],
		"asi": [{"class": "paladin", "level": 4, "type": "asi", "a": "str", "b": "cha"}],
		"skills": ["athletics", "intimidation"], "fighting_styles": ["defense"],
		"spells": {"paladin": ["bless", "cure_wounds", "shield_of_faith", "divine_favor", "aid"]},
		"equipment": {"armor": "chain_mail", "shield": true, "weapons": ["longsword", "javelin"], "weapon_bonus": 0, "armor_bonus": 0},
		"color": "#c9a14a"}, true)
	out.append(paladin)
	for p in out:
		Inventory.ensure(p)  # class pack, kit and background gold
	return out

# ---------------------------------------------------------------- level-1 starter heroes

## The four level-1 heroes on the "Pick your hero" cards of a new adventure (the main menu's Play): plain builds a
## newcomer can play without reading the rules. Kept apart from premades() (level-5 builds that the tests index
## into). Each sheet carries "starter" (its card id) and "starter_info" {style, difficulty 1-3, icon}; id "" so the
## game never writes them into the character folder.
const STARTERS := [
	{"id": "fighter", "style": "Hits hard and is hard to kill. Armour, a sword and a shield.", "difficulty": 1, "icon": "sword"},
	{"id": "cleric", "style": "Heals friends, blesses them and burns undead with holy light.", "difficulty": 2, "icon": "sun"},
	{"id": "rogue", "style": "Strikes from hiding for big damage, then slips away. Picks locks.", "difficulty": 2, "icon": "hood"},
	{"id": "wizard", "style": "Powerful spells from far away, but easily hurt. Keep friends in front.", "difficulty": 3, "icon": "hat"},
]

func starters() -> Array:
	var out: Array = []
	var fighter = Rules.new_character()
	fighter.merge({"name": "Torva Ironhand", "alignment": "lg", "race": "dwarf", "subrace": "mountain", "background": "soldier",
		"base_scores": {"str": 15, "dex": 13, "con": 14, "int": 8, "wis": 12, "cha": 10},
		"classes": [{"id": "fighter", "level": 1, "subclass": ""}],
		"skills": ["perception", "survival"], "fighting_styles": ["defense"],
		"equipment": {"armor": "chain_mail", "shield": true, "weapons": ["longsword", "javelin"], "weapon_bonus": 0, "armor_bonus": 0},
		"color": "#a0522d"}, true)
	out.append(fighter)
	var cleric = Rules.new_character()
	cleric.merge({"name": "Aldric Dawnward", "alignment": "ng", "race": "human", "background": "acolyte",
		"base_scores": {"str": 14, "dex": 10, "con": 14, "int": 8, "wis": 15, "cha": 10},
		"classes": [{"id": "cleric", "level": 1, "subclass": "life"}],
		"skills": ["medicine", "persuasion"],
		"spells": {"cleric": ["sacred_flame", "guidance", "light", "healing_word", "guiding_bolt", "shield_of_faith", "sanctuary"]},
		"equipment": {"armor": "chain_mail", "shield": true, "weapons": ["mace", "light_crossbow"], "weapon_bonus": 0, "armor_bonus": 0},
		"color": "#d4a72c"}, true)
	out.append(cleric)
	var rogue = Rules.new_character()
	rogue.merge({"name": "Wren Swiftleaf", "alignment": "cn", "race": "elf", "subrace": "wood", "background": "criminal",
		"base_scores": {"str": 8, "dex": 15, "con": 14, "int": 12, "wis": 13, "cha": 10},
		"classes": [{"id": "rogue", "level": 1, "subclass": ""}],
		"skills": ["acrobatics", "athletics", "investigation", "sleight_of_hand"], "expertise": ["stealth", "perception"],
		"equipment": {"armor": "leather", "shield": false, "weapons": ["rapier", "shortbow"], "weapon_bonus": 0, "armor_bonus": 0},
		"color": "#3f7d4e"}, true)
	out.append(rogue)
	var wizard = Rules.new_character()
	wizard.merge({"name": "Mira Quickwick", "alignment": "ng", "race": "gnome", "subrace": "rock", "background": "sage",
		"base_scores": {"str": 8, "dex": 14, "con": 13, "int": 15, "wis": 12, "cha": 10},
		"classes": [{"id": "wizard", "level": 1, "subclass": ""}],
		"skills": ["investigation", "insight"],
		"spells": {"wizard": ["fire_bolt", "ray_of_frost", "shocking_grasp", "magic_missile", "shield", "sleep", "mage_armor"]},
		"spellbook": ["magic_missile", "shield", "sleep", "mage_armor", "burning_hands", "thunderwave"],
		"equipment": {"armor": "", "shield": false, "weapons": ["quarterstaff", "dagger"], "weapon_bonus": 0, "armor_bonus": 0},
		"color": "#5b4fc9"}, true)
	out.append(wizard)
	for p in out:
		for info in STARTERS:
			if str(p.classes[0].id) == info.id:
				p["starter"] = info.id
				p["starter_info"] = {"style": info.style, "difficulty": info.difficulty, "icon": info.icon}
		# The best PHB starting equipment for the hero's scores (armory chat 2), like a new character's.
		Loadout.apply(p, true)
	# Card order: the STARTERS order.
	out.sort_custom(func(a, b): return STARTERS.map(func(s): return s.id).find(a.starter) < STARTERS.map(func(s): return s.id).find(b.starter))
	return out
