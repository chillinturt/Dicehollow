class_name Updater
extends Node
## Update checks against the GitHub releases of Dicehollow.
## check() asks GitHub for the latest release and emits update_available when it is newer than this
## build. install() downloads this platform's zip, puts the new executable where the running one
## lives (the running file is renamed to *.old, which the next start deletes) and emits installed;
## restart() then launches the new build. macOS ships an .app bundle, so there (and wherever the
## game folder can't be written) the menu opens the release page instead. Android can't replace
## itself: the menu opens the release's APK link, the browser downloads it and Android offers to
## install it over this copy (every release is signed with the same key).
## Settings live in user://settings.cfg [updates]: check (bool) and skip (a version to stay quiet about).

signal update_available(info: Dictionary)   # {version, tag, notes, page, asset_url, asset_size}
signal check_failed(msg: String)
signal up_to_date
signal progress(frac: float, text: String)
signal installed
signal install_failed(msg: String)

const REPO := "chillinturt/Dicehollow"
const API := "https://api.github.com/repos/" + REPO + "/releases/latest"
const PAGE := "https://github.com/" + REPO + "/releases/latest"
const SETTINGS := "user://settings.cfg"
const DOWNLOAD := "user://update_download.zip"
const RELEASES_API := "https://api.github.com/repos/" + REPO + "/releases?per_page=50"
const CHANGELOG_CACHE := "user://changelog.json"

signal changelog_ready(bbcode: String)
signal changelog_failed(msg: String)

## Only ask once per run (coming back to the title screen doesn't ask again).
static var checked := false

var _http: HTTPRequest
var _busy := false
var _want_bytes := 0
## Executable to replace (tests point this at a scratch file); empty = the running program.
var target_exe := ""
## Where to ask for the latest release (tests point this somewhere unreachable).
var api_url := API
## Where to fetch the release list for the changelog (tests point this somewhere unreachable).
var changelog_url := RELEASES_API

# ---------------------------------------------------------------- settings

static func _cfg() -> ConfigFile:
	var c := ConfigFile.new()
	c.load(SETTINGS)
	return c

static func check_enabled() -> bool:
	return bool(_cfg().get_value("updates", "check", true))

static func set_check_enabled(on: bool) -> void:
	var c := _cfg()
	c.set_value("updates", "check", on)
	c.save(SETTINGS)

static func skipped_version() -> String:
	return str(_cfg().get_value("updates", "skip", ""))

static func skip_version(v: String) -> void:
	var c := _cfg()
	c.set_value("updates", "skip", v)
	c.save(SETTINGS)

# ---------------------------------------------------------------- helpers

## "v0.10.1" -> [0, 10, 1]. Anything after a '-' or '+' (pre-release tags) is ignored.
static func parse_version(v: String) -> Array:
	var s := v.strip_edges().trim_prefix("v").trim_prefix("V")
	s = s.split("-")[0].split("+")[0]
	var out: Array = []
	for part in s.split("."):
		out.append(int(part) if part.is_valid_int() else 0)
	while out.size() < 3:
		out.append(0)
	return out

## -1 if a is older than b, 0 if equal, 1 if newer.
static func compare_versions(a: String, b: String) -> int:
	var pa := parse_version(a)
	var pb := parse_version(b)
	for i in maxi(pa.size(), pb.size()):
		var x: int = pa[i] if i < pa.size() else 0
		var y: int = pb[i] if i < pb.size() else 0
		if x != y:
			return -1 if x < y else 1
	return 0

## The release asset for this platform.
static func asset_name() -> String:
	if OS.has_feature("android"):
		return "Dicehollow-android.apk"
	if OS.has_feature("windows"):
		return "Dicehollow-windows.zip"
	if OS.has_feature("macos"):
		return "Dicehollow-macos.zip"
	if OS.has_feature("linux"):
		return "Dicehollow-linux.zip"
	return ""

## Whether to look for updates at all: exported builds only (not the editor, not headless tests).
static func should_check() -> bool:
	if OS.has_feature("editor") or DisplayServer.get_name() == "headless":
		return false
	if OS.has_feature("mobile") and not OS.has_feature("android"):
		return false   # no iOS build to offer
	if str(ProjectSettings.get_setting("application/config/version", "")) == "":
		return false
	return check_enabled()

## Whether install() can replace the running build in place.
static func can_self_update() -> bool:
	if OS.has_feature("editor") or not (OS.has_feature("windows") or OS.has_feature("linux")):
		return false
	var dir := OS.get_executable_path().get_base_dir()
	var probe := dir.path_join(".dicehollow_write_test")
	var f := FileAccess.open(probe, FileAccess.WRITE)
	if f == null:
		return false
	f.close()
	DirAccess.remove_absolute(probe)
	return true

## Delete the build an earlier update replaced (it couldn't be deleted while it was running).
static func cleanup_old() -> void:
	if OS.has_feature("editor"):
		return
	var old := OS.get_executable_path() + ".old"
	if FileAccess.file_exists(old):
		DirAccess.remove_absolute(old)

## Turn the "What's new" part of a release body (GitHub markdown) into BBCode.
static func notes_bbcode(body: String) -> String:
	var lines: Array = []
	for raw in body.replace("\r", "").split("\n"):
		var l: String = raw
		if l.begins_with("## ") and lines.size() > 0:
			break   # only the first section (What's new); Download instructions don't apply here
		if l.begins_with("#"):
			continue
		l = l.replace("[", "[lb]")
		var re := RegEx.create_from_string("\\*\\*(.+?)\\*\\*")
		l = re.sub(l, "[b]$1[/b]", true)
		l = RegEx.create_from_string("`([^`]+)`").sub(l, "[code]$1[/code]", true)
		if l.begins_with("- ") or l.begins_with("* "):
			l = "•  " + l.substr(2)
		lines.append(l)
	return "\n".join(lines).strip_edges()

## The changelog (BBCode) built from GitHub's release list JSON: newest first, drafts and
## pre-releases left out, each release's version (and date) as a heading over its "What's new" notes.
## The release this build is gets a "(this version)" tag. "" if the JSON isn't a release list.
static func changelog_bbcode(rels) -> String:
	if not (rels is Array):
		return ""
	var parts: Array = []
	for rel in rels:
		var info := release_info(rel)
		if info.is_empty():
			continue
		var head := "[font_size=19][color=#%s]%s[/color][/font_size]" % [UIKit.GOLD.to_html(false), info.tag]
		var date := str(rel.get("published_at", "")).substr(0, 10)
		if date != "":
			head += "  [color=#%s]%s[/color]" % [UIKit.MUTED.to_html(false), date]
		if compare_versions(info.version, Session.VERSION) == 0:
			head += "  [color=#%s](this version)[/color]" % UIKit.GOOD.to_html(false)
		var notes: String = info.notes if str(info.notes) != "" else "[i]No notes.[/i]"
		parts.append(head + "\n" + notes)
	return "\n\n".join(parts)

## The last changelog fetched (shown straight away, and when offline). "" if never fetched.
static func cached_changelog() -> String:
	if not FileAccess.file_exists(CHANGELOG_CACHE):
		return ""
	return changelog_bbcode(JSON.parse_string(FileAccess.get_file_as_string(CHANGELOG_CACHE)))

## Unpack the executable from a release zip and swap it in for exe_path. Returns "" or an error.
static func install_zip(zip_path: String, exe_path: String) -> String:
	var zip := ZIPReader.new()
	if zip.open(zip_path) != OK:
		return "The download isn't a valid zip file."
	var want := exe_path.get_file()
	var pick := ""
	for f in zip.get_files():
		if f.ends_with("/"):
			continue
		if f.get_file() == want:
			pick = f
			break
		if pick == "" and (f.ends_with(".exe") or f.ends_with(".x86_64")):
			pick = f
	if pick == "":
		zip.close()
		return "The download has no Dicehollow program in it."
	var data := zip.read_file(pick)
	zip.close()
	if data.size() < 1024:
		return "The program in the download is empty."
	var fresh := exe_path + ".new"
	var f := FileAccess.open(fresh, FileAccess.WRITE)
	if f == null:
		return "Can't write to %s." % exe_path.get_base_dir()
	f.store_buffer(data)
	f.close()
	var old := exe_path + ".old"
	if FileAccess.file_exists(old):
		DirAccess.remove_absolute(old)
	# A running program can be renamed (on Windows too), just not overwritten.
	if DirAccess.rename_absolute(exe_path, old) != OK:
		DirAccess.remove_absolute(fresh)
		return "Can't move the running program aside."
	if DirAccess.rename_absolute(fresh, exe_path) != OK:
		DirAccess.rename_absolute(old, exe_path)
		return "Can't put the new program in place."
	if not OS.has_feature("windows"):
		OS.execute("chmod", ["+x", exe_path])
	return ""

# ---------------------------------------------------------------- network

func _ready() -> void:
	_http = HTTPRequest.new()
	_http.timeout = 15.0
	add_child(_http)
	set_process(false)

func is_busy() -> bool:
	return _busy

func _exit_tree() -> void:
	# Freed mid-download (cancelled): drop the partial file.
	if _busy and _http.download_file != "":
		_http.cancel_request()
		DirAccess.remove_absolute(ProjectSettings.globalize_path(DOWNLOAD))

func check() -> void:
	if _busy:
		return
	_busy = true
	checked = true
	_http.download_file = ""
	_http.timeout = 15.0
	_http.request_completed.connect(_on_checked, CONNECT_ONE_SHOT)
	var headers := ["Accept: application/vnd.github+json", "User-Agent: Dicehollow-updater"]
	if _http.request(api_url, headers) != OK:
		_http.request_completed.disconnect(_on_checked)
		_busy = false
		check_failed.emit("Couldn't reach GitHub.")

func _on_checked(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_busy = false
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		check_failed.emit("Couldn't check for updates (%s)." % (("HTTP %d" % code) if result == HTTPRequest.RESULT_SUCCESS else "no connection"))
		return
	var info = release_info(JSON.parse_string(body.get_string_from_utf8()))
	if info.is_empty():
		check_failed.emit("GitHub sent an unexpected answer.")
	elif compare_versions(info.version, Session.VERSION) > 0:
		update_available.emit(info)
	else:
		up_to_date.emit()

## Pick what the menu needs out of GitHub's release JSON ({} if it isn't a usable release).
static func release_info(rel) -> Dictionary:
	if not (rel is Dictionary) or not rel.has("tag_name") or rel.get("draft", false) or rel.get("prerelease", false):
		return {}
	var info := {"tag": str(rel.tag_name), "version": str(rel.tag_name).trim_prefix("v"),
		"notes": notes_bbcode(str(rel.get("body", ""))), "page": str(rel.get("html_url", PAGE)),
		"asset_url": "", "asset_size": 0}
	for a in rel.get("assets", []):
		if a is Dictionary and str(a.get("name", "")) == asset_name():
			info.asset_url = str(a.get("browser_download_url", ""))
			info.asset_size = int(a.get("size", 0))
	return info

## Fetch every release's notes (its own request, so it can run alongside an update check).
## Emits changelog_ready with BBCode (and caches the JSON) or changelog_failed.
func fetch_changelog() -> void:
	var http := HTTPRequest.new()
	http.timeout = 15.0
	add_child(http)
	http.request_completed.connect(func(result: int, code: int, _h: PackedStringArray, body: PackedByteArray):
		http.queue_free()
		if result != HTTPRequest.RESULT_SUCCESS or code != 200:
			changelog_failed.emit("Couldn't reach GitHub (%s)." % (("HTTP %d" % code) if result == HTTPRequest.RESULT_SUCCESS else "no connection"))
			return
		var text := body.get_string_from_utf8()
		var bb := changelog_bbcode(JSON.parse_string(text))
		if bb == "":
			changelog_failed.emit("GitHub sent an unexpected answer.")
			return
		var f := FileAccess.open(CHANGELOG_CACHE, FileAccess.WRITE)
		if f != null:
			f.store_string(text)
			f.close()
		changelog_ready.emit(bb), CONNECT_ONE_SHOT)
	if http.request(changelog_url, ["Accept: application/vnd.github+json", "User-Agent: Dicehollow-updater"]) != OK:
		http.queue_free()
		changelog_failed.emit.call_deferred("Couldn't reach GitHub.")

func install(info: Dictionary) -> void:
	if _busy:
		return
	if str(info.get("asset_url", "")) == "":
		install_failed.emit("This release has no download for your system.")
		return
	_busy = true
	_want_bytes = int(info.get("asset_size", 0))
	_http.download_file = DOWNLOAD
	_http.timeout = 0.0   # big file: no overall time limit
	_http.request_completed.connect(_on_downloaded, CONNECT_ONE_SHOT)
	if _http.request(str(info.asset_url), ["User-Agent: Dicehollow-updater"]) != OK:
		_http.request_completed.disconnect(_on_downloaded)
		_busy = false
		install_failed.emit("Couldn't start the download.")
		return
	set_process(true)

func _process(_delta: float) -> void:
	var got := _http.get_downloaded_bytes()
	var total := _want_bytes if _want_bytes > 0 else _http.get_body_size()
	var frac := clampf(float(got) / total, 0.0, 1.0) if total > 0 else 0.0
	progress.emit(frac, "Downloading… %.1f / %.1f MB" % [got / 1048576.0, maxi(total, 0) / 1048576.0])

func _on_downloaded(result: int, code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	set_process(false)
	_busy = false
	var path := ProjectSettings.globalize_path(DOWNLOAD)
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		DirAccess.remove_absolute(path)
		install_failed.emit("The download failed (%s)." % (("HTTP %d" % code) if result == HTTPRequest.RESULT_SUCCESS else "connection lost"))
		return
	progress.emit(1.0, "Installing…")
	var err := install_zip(path, target_exe if target_exe != "" else OS.get_executable_path())
	DirAccess.remove_absolute(path)
	if err != "":
		install_failed.emit(err)
	else:
		installed.emit()

## Start the freshly installed build and close this one.
func restart() -> void:
	var args := OS.get_cmdline_args()
	OS.create_process(OS.get_executable_path(), args)
	get_tree().quit()
