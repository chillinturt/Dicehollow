class_name CharacterLibrary
extends RefCounted
## How the Characters screen organises the saved sheets: folders (made by the player, e.g. one per campaign),
## favourites, search, sort and grouping. Kept in its own file (user://character_library.json), never on the
## sheets themselves, so a sheet sent to a DM doesn't carry the player's folder names and saving the
## organisation never touches a character's history.

const PATH := "user://character_library.json"
## Tests point this somewhere else so they never touch the player's own folders.
static var path := PATH
const TEST_PATH := "user://character_library_test_run.json"

## The file in use. Test runs (any res://tests/ scene on the command line) never read or write the
## player's own folders.
static func file() -> String:
	if path == PATH and Array(OS.get_cmdline_args()).any(func(a): return str(a).begins_with("res://tests/")):
		return TEST_PATH
	return path

const NO_FOLDER := ""
const NO_FOLDER_TITLE := "No folder"
const MAX_NAME := 40

const SORTS := [
	["name", "Name A–Z"],
	["name_desc", "Name Z–A"],
	["level_desc", "Level: high first"],
	["level_asc", "Level: low first"],
	["class", "Class"],
	["race", "Race"],
	["recent", "Recently saved"],
]
const GROUPS := [
	["folder", "Folders"],
	["class", "Class"],
	["level", "Level tier"],
	["none", "No groups"],
]
const TIERS := [[1, 4, "Levels 1–4"], [5, 10, "Levels 5–10"], [11, 16, "Levels 11–16"], [17, 20, "Levels 17–20"]]

static func blank() -> Dictionary:
	return {"folders": [], "folder_of": {}, "favorites": [], "collapsed": {}, "sort": "name", "group": "folder"}

static func load_lib() -> Dictionary:
	var lib := blank()
	if not FileAccess.file_exists(file()):
		return lib
	var raw = JSON.parse_string(FileAccess.get_file_as_string(file()))
	if not raw is Dictionary:
		return lib
	for k in lib:
		if raw.has(k) and typeof(raw[k]) == typeof(lib[k]):
			lib[k] = raw[k]
	# Clean anything a hand edit or an old version left behind.
	var seen := {}
	var folders: Array = []
	for f in lib.folders:
		var n := clean_name(str(f))
		if n != "" and not seen.has(n.to_lower()):
			seen[n.to_lower()] = true
			folders.append(n)
	lib.folders = folders
	for id in lib.folder_of.keys():
		if not str(lib.folder_of[id]) in folders:
			lib.folder_of.erase(id)
	if not lib.sort in SORTS.map(func(s): return s[0]):
		lib.sort = "name"
	if not lib.group in GROUPS.map(func(g): return g[0]):
		lib.group = "folder"
	return lib

static func save_lib(lib: Dictionary) -> void:
	var p := file()
	var text := JSON.stringify(lib, "\t")
	var f := FileAccess.open(p + ".tmp", FileAccess.WRITE)
	if f == null:
		return
	f.store_string(text)
	f.close()
	if DirAccess.rename_absolute(p + ".tmp", p) != OK:
		DirAccess.remove_absolute(p)
		DirAccess.rename_absolute(p + ".tmp", p)

# ---------------------------------------------------------------- folders

static func clean_name(n: String) -> String:
	n = n.strip_edges().replace("\n", " ").replace("\t", " ")
	while "  " in n:
		n = n.replace("  ", " ")
	return n.left(MAX_NAME)

static func _sort_folders(lib: Dictionary) -> void:
	lib.folders.sort_custom(func(a, b): return str(a).naturalnocasecmp_to(str(b)) < 0)

static func has_folder(lib: Dictionary, n: String) -> bool:
	return find_folder(lib, n) != ""

## The folder's exact spelling if one by this name (any case) exists, else "".
static func find_folder(lib: Dictionary, n: String) -> String:
	var low := clean_name(n).to_lower()
	for f in lib.folders:
		if str(f).to_lower() == low:
			return str(f)
	return ""

## Returns "" when done, otherwise why not.
static func add_folder(lib: Dictionary, n: String) -> String:
	n = clean_name(n)
	if n == "":
		return "Give the folder a name."
	if n == NO_FOLDER_TITLE:
		return "\"%s\" is already used for characters outside every folder." % n
	if has_folder(lib, n):
		return "There's already a folder called \"%s\"." % find_folder(lib, n)
	lib.folders.append(n)
	_sort_folders(lib)
	return ""

static func rename_folder(lib: Dictionary, old: String, n: String) -> String:
	n = clean_name(n)
	if not old in lib.folders:
		return "That folder is gone."
	if n == "":
		return "Give the folder a name."
	if n == NO_FOLDER_TITLE:
		return "\"%s\" is already used for characters outside every folder." % n
	var clash := find_folder(lib, n)
	if clash != "" and clash != old:
		return "There's already a folder called \"%s\"." % clash
	lib.folders[lib.folders.find(old)] = n
	_sort_folders(lib)
	for id in lib.folder_of:
		if lib.folder_of[id] == old:
			lib.folder_of[id] = n
	if lib.collapsed.has(old):
		lib.collapsed[n] = lib.collapsed[old]
		lib.collapsed.erase(old)
	return ""

## The folder goes; its characters stay, outside every folder.
static func delete_folder(lib: Dictionary, n: String) -> void:
	lib.folders.erase(n)
	lib.collapsed.erase(n)
	for id in lib.folder_of.keys():
		if lib.folder_of[id] == n:
			lib.folder_of.erase(id)

static func folder_of(lib: Dictionary, id: String) -> String:
	return str(lib.folder_of.get(id, NO_FOLDER))

static func set_folder(lib: Dictionary, ids: Array, folder: String) -> void:
	for id in ids:
		if str(id) == "":
			continue
		if folder == NO_FOLDER or not folder in lib.folders:
			lib.folder_of.erase(str(id))
		else:
			lib.folder_of[str(id)] = folder

static func count_in(lib: Dictionary, chars: Array, folder: String) -> int:
	var n := 0
	for c in chars:
		if folder_of(lib, str(c.get("id", ""))) == folder:
			n += 1
	return n

# ---------------------------------------------------------------- favourites

static func is_favorite(lib: Dictionary, id: String) -> bool:
	return id in lib.favorites

static func set_favorite(lib: Dictionary, ids: Array, on: bool) -> void:
	for id in ids:
		var s := str(id)
		if s == "":
			continue
		if on and not s in lib.favorites:
			lib.favorites.append(s)
		elif not on:
			lib.favorites.erase(s)

## A character that was deleted (here or by hand) leaves nothing behind.
static func forget(lib: Dictionary, ids: Array) -> void:
	for id in ids:
		lib.folder_of.erase(str(id))
		lib.favorites.erase(str(id))

static func prune(lib: Dictionary, chars: Array) -> bool:
	var live := {}
	for c in chars:
		live[str(c.get("id", ""))] = true
	var gone: Array = []
	for id in lib.folder_of:
		if not live.has(id):
			gone.append(id)
	for id in lib.favorites:
		if not live.has(id) and not id in gone:
			gone.append(id)
	forget(lib, gone)
	return not gone.is_empty()

# ---------------------------------------------------------------- search

static func level(ch: Dictionary) -> int:
	var n := 0
	for c in ch.get("classes", []):
		n += int(c.get("level", 0))
	return n

## The class a character is mostly (highest level; the first one on a tie).
static func main_class(ch: Dictionary) -> String:
	var best := ""
	var lv := -1
	for c in ch.get("classes", []):
		if int(c.get("level", 0)) > lv:
			lv = int(c.get("level", 0))
			best = str(c.get("id", ""))
	return best

static func class_name_of(id: String) -> String:
	return str(Data.cls(id).get("name", id.capitalize())) if id != "" else "No class"

static func race_name(ch: Dictionary) -> String:
	var r := str(ch.get("race", ""))
	var nm := str(Data.race(r).get("name", r.capitalize()))
	var sub := Data.subrace(r, str(ch.get("subrace", "")))
	if not sub.is_empty():
		nm = "%s (%s)" % [nm, sub.get("name", "")]
	return nm

## Everything a search can find a character by.
static func search_text(ch: Dictionary, lib: Dictionary) -> String:
	var parts: PackedStringArray = [str(ch.get("name", "")), race_name(ch), Rules.class_summary(ch),
		str(ch.get("background", "")).replace("_", " "), str(ch.get("alignment", "")),
		"level %d" % level(ch), "lvl %d" % level(ch), folder_of(lib, str(ch.get("id", "")))]
	if is_favorite(lib, str(ch.get("id", ""))):
		parts.append("favorite favourite ★")
	return " ".join(parts).to_lower()

## Every word of the query must appear somewhere (so "dwarf cleric" and "citadel 5" both narrow down).
static func matches(ch: Dictionary, lib: Dictionary, query: String) -> bool:
	var q := query.strip_edges().to_lower()
	if q == "":
		return true
	var hay := search_text(ch, lib)
	for w in q.split(" ", false):
		if not w in hay:
			return false
	return true

# ---------------------------------------------------------------- sort and group

static func saved_time(ch: Dictionary) -> int:
	var id := str(ch.get("id", ""))
	if id == "":
		return 0
	return int(FileAccess.get_modified_time(CharacterStore.CHAR_DIR + "/" + id + ".json"))

static func _by_name(a: Dictionary, b: Dictionary) -> int:
	return str(a.get("name", "")).naturalnocasecmp_to(str(b.get("name", "")))

## Sorted copy. Favourites always come first; ties fall back on the name.
static func sorted(chars: Array, lib: Dictionary, key: String) -> Array:
	var out := chars.duplicate()
	var times := {}
	if key == "recent":
		for c in out:
			times[str(c.get("id", ""))] = saved_time(c)
	out.sort_custom(func(a, b):
		var fa := is_favorite(lib, str(a.get("id", "")))
		var fb := is_favorite(lib, str(b.get("id", "")))
		if fa != fb:
			return fa
		var d := 0
		match key:
			"name_desc":
				d = -_by_name(a, b)
			"level_desc":
				d = level(b) - level(a)
			"level_asc":
				d = level(a) - level(b)
			"class":
				d = class_name_of(main_class(a)).naturalnocasecmp_to(class_name_of(main_class(b)))
			"race":
				d = race_name(a).naturalnocasecmp_to(race_name(b))
			"recent":
				d = int(times.get(str(b.get("id", "")), 0)) - int(times.get(str(a.get("id", "")), 0))
		if d == 0:
			d = _by_name(a, b)
		return d < 0)
	return out

static func tier_of(lv: int) -> int:
	for i in TIERS.size():
		if lv <= int(TIERS[i][1]):
			return i
	return TIERS.size() - 1

## [{key, title, folder: bool, chars: Array}] in display order. In "folder" grouping empty folders are listed
## too (so a new folder shows up straight away), except while searching.
static func groups(chars: Array, lib: Dictionary, query := "", sort_key := "name", group_key := "folder") -> Array:
	var hits: Array = sorted(chars.filter(func(c): return matches(c, lib, query)), lib, sort_key)
	var out: Array = []
	match group_key:
		"folder":
			var by := {}
			for c in hits:
				var f := folder_of(lib, str(c.get("id", "")))
				if not by.has(f):
					by[f] = []
				by[f].append(c)
			for f in lib.folders:
				if by.has(f) or query.strip_edges() == "":
					out.append({"key": f, "title": f, "folder": true, "chars": by.get(f, [])})
			if by.has(NO_FOLDER):
				out.append({"key": NO_FOLDER, "title": NO_FOLDER_TITLE, "folder": false, "chars": by[NO_FOLDER]})
		"class":
			var by := {}
			for c in hits:
				var k := main_class(c)
				if not by.has(k):
					by[k] = []
				by[k].append(c)
			var keys := by.keys()
			keys.sort_custom(func(a, b): return class_name_of(a).naturalnocasecmp_to(class_name_of(b)) < 0)
			for k in keys:
				out.append({"key": k, "title": class_name_of(k), "folder": false, "chars": by[k]})
		"level":
			var by := {}
			for c in hits:
				var t := tier_of(level(c))
				if not by.has(t):
					by[t] = []
				by[t].append(c)
			for t in TIERS.size():
				if by.has(t):
					out.append({"key": "tier%d" % t, "title": TIERS[t][2], "folder": false, "chars": by[t]})
		_:
			out.append({"key": "", "title": "", "folder": false, "chars": hits})
	return out
