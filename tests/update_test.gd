extends Node
## Update checker: version comparison, release parsing, the in-place install swap, a live check
## against GitHub (skipped if offline) and the title-screen prompt.
## Run: Godot --headless --path . res://tests/update_test.tscn

var errors := 0

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func _ready() -> void:
	print("== versions")
	check(Updater.compare_versions("0.9.0", "0.8.0") == 1, "0.9.0 is newer than 0.8.0")
	check(Updater.compare_versions("v0.10.0", "0.9.9") == 1, "0.10.0 is newer than 0.9.9 (numeric, not text)")
	check(Updater.compare_versions("0.8.0", "v0.8.0") == 0, "a leading v doesn't matter")
	check(Updater.compare_versions("0.8", "0.8.0") == 0, "missing parts count as 0")
	check(Updater.compare_versions("0.7.5", "0.8.0") == -1, "0.7.5 is older")
	check(Updater.compare_versions("1.0.0-beta", "1.0.0") == 0, "pre-release suffix ignored")
	check(Updater.compare_versions("dev", "0.1.0") == -1, "a dev build counts as oldest")

	print("== release info")
	var body := "## What's new\n\n- **Restcasting**: rests pause. Use `[x]`.\n\n## Download\n\n- **Windows**: zip"
	var rel := {"tag_name": "v9.9.9", "body": body, "html_url": "https://example.invalid/r",
		"assets": [{"name": Updater.asset_name(), "browser_download_url": "https://example.invalid/a.zip", "size": 1234},
			{"name": "other.zip", "browser_download_url": "x", "size": 1}]}
	var info := Updater.release_info(rel)
	check(info.version == "9.9.9" and info.tag == "v9.9.9", "version from the tag")
	check(info.asset_url == "https://example.invalid/a.zip" and info.asset_size == 1234, "picks this platform's zip (%s)" % Updater.asset_name())
	check(info.notes.contains("[b]Restcasting[/b]") and info.notes.contains("•"), "notes turned into BBCode: %s" % info.notes)
	check(not info.notes.contains("Download") and not info.notes.contains("Windows"), "download instructions dropped")
	check(info.notes.contains("[lb]x]"), "square brackets escaped")
	check(Updater.release_info({"tag_name": "v1", "draft": true}).is_empty(), "drafts ignored")
	check(Updater.release_info({"tag_name": "v1", "prerelease": true}).is_empty(), "pre-releases ignored")
	check(Updater.release_info(null).is_empty() and Updater.release_info({"message": "rate limited"}).is_empty(), "junk ignored")

	print("== should check")
	check(not Updater.should_check(), "no update check in the editor / headless runs")

	print("== settings")
	var cfg_path := ProjectSettings.globalize_path(Updater.SETTINGS)
	var backup := FileAccess.get_file_as_bytes(cfg_path) if FileAccess.file_exists(cfg_path) else PackedByteArray()
	var was := Updater.check_enabled()
	Updater.set_check_enabled(false)
	check(not Updater.check_enabled(), "startup check can be turned off")
	Updater.set_check_enabled(true)
	check(Updater.check_enabled(), "and on again")
	Updater.skip_version("9.9.9")
	check(Updater.skipped_version() == "9.9.9", "skipped version remembered")
	Updater.set_check_enabled(was)
	if backup.is_empty():
		DirAccess.remove_absolute(cfg_path)
	else:
		var f := FileAccess.open(cfg_path, FileAccess.WRITE)
		f.store_buffer(backup)
		f.close()

	print("== install swap")
	var dir := ProjectSettings.globalize_path("user://update_test")
	DirAccess.make_dir_recursive_absolute(dir)
	var exe := dir.path_join("Dicehollow.exe")
	var old_bytes := PackedByteArray()
	old_bytes.resize(2048)
	old_bytes.fill(1)
	_write(exe, old_bytes)
	var new_bytes := PackedByteArray()
	new_bytes.resize(4096)
	new_bytes.fill(2)
	var zip_path := dir.path_join("rel.zip")
	var zp := ZIPPacker.new()
	zp.open(zip_path)
	zp.start_file("Dicehollow.exe")
	zp.write_file(new_bytes)
	zp.close_file()
	zp.close()
	var err := Updater.install_zip(zip_path, exe)
	check(err == "", "installs from the zip (%s)" % err)
	check(FileAccess.get_file_as_bytes(exe) == new_bytes, "new program in place")
	check(FileAccess.get_file_as_bytes(exe + ".old") == old_bytes, "old program kept as .old")
	check(not FileAccess.file_exists(exe + ".new"), "no .new left behind")
	# A second update replaces the leftover .old.
	err = Updater.install_zip(zip_path, exe)
	check(err == "" and FileAccess.get_file_as_bytes(exe + ".old") == new_bytes, "a second update replaces the old .old")
	_write(dir.path_join("bad.zip"), "not a zip".to_utf8_buffer())
	check(Updater.install_zip(dir.path_join("bad.zip"), exe) != "", "a broken download is refused")
	check(FileAccess.get_file_as_bytes(exe) == new_bytes, "and the program is untouched")
	var empty_zip := dir.path_join("empty.zip")
	zp = ZIPPacker.new()
	zp.open(empty_zip)
	zp.start_file("readme.txt")
	zp.write_file("hi".to_utf8_buffer())
	zp.close_file()
	zp.close()
	check(Updater.install_zip(empty_zip, exe) != "", "a zip without the program is refused")
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)

	print("== live check (GitHub)")
	var up := Updater.new()
	add_child(up)
	var got := {}
	up.update_available.connect(func(i): got["result"] = "newer"; got["info"] = i)
	up.up_to_date.connect(func(): got["result"] = "same")
	up.check_failed.connect(func(m): got["result"] = "failed"; got["msg"] = m)
	up.check()
	var t := 0.0
	while not got.has("result") and t < 20.0:
		await get_tree().create_timer(0.25).timeout
		t += 0.25
	if got.get("result", "failed") == "failed":
		print("  skip offline or GitHub unavailable: ", got.get("msg", "timed out"))
	else:
		check(true, "GitHub answered: %s (this build %s)" % [got.result, Session.VERSION])
		if got.has("info"):
			check(got.info.asset_url.ends_with(Updater.asset_name()), "latest release has a %s" % Updater.asset_name())
		# `-- download`: fetch the real release zip and install it over a scratch file (~40 MB).
		if OS.get_cmdline_user_args().has("download"):
			var rel_info: Dictionary = Updater.release_info(JSON.parse_string(await _get_json(Updater.API)))
			var ddir := ProjectSettings.globalize_path("user://update_dl_test")
			DirAccess.make_dir_recursive_absolute(ddir)
			var fake := ddir.path_join("Dicehollow.exe" if OS.has_feature("windows") else "Dicehollow.x86_64")
			_write(fake, "old build".to_utf8_buffer())
			up.target_exe = fake
			var res := {}
			up.installed.connect(func(): res["ok"] = true)
			up.install_failed.connect(func(m): res["err"] = m)
			var last := [-1]
			up.progress.connect(func(fr, txt):
				if int(fr * 10) != last[0]:
					last[0] = int(fr * 10)
					print("       ", txt))
			up.install(rel_info)
			t = 0.0
			while res.is_empty() and t < 300.0:
				await get_tree().create_timer(0.5).timeout
				t += 0.5
			check(res.has("ok"), "real download installed (%s)" % res.get("err", "ok"))
			var size := FileAccess.get_file_as_bytes(fake).size()
			check(size > 10 * 1048576, "installed program is %.1f MB" % (size / 1048576.0))
			check(not FileAccess.file_exists(ProjectSettings.globalize_path(Updater.DOWNLOAD)), "download zip cleaned up")
			for f in DirAccess.get_files_at(ddir):
				DirAccess.remove_absolute(ddir.path_join(f))
			DirAccess.remove_absolute(ddir)

	print("== offline")
	# No internet: the check fails quietly in the background and the game keeps running.
	for case in [["no DNS (host doesn't exist)", "https://dicehollow-offline.invalid/releases/latest"],
			["no answer (unroutable address)", "https://10.255.255.1/releases/latest"]]:
		var off := Updater.new()
		off.api_url = case[1]
		add_child(off)
		var r := {}
		off.check_failed.connect(func(m): r["failed"] = m)
		off.update_available.connect(func(_i): r["newer"] = true)
		off.up_to_date.connect(func(): r["same"] = true)
		var start := Time.get_ticks_msec()
		var last := start
		var worst := 0
		off.check()
		while r.is_empty() and Time.get_ticks_msec() - start < 30000:
			await get_tree().process_frame
			var now := Time.get_ticks_msec()
			worst = maxi(worst, now - last)
			last = now
		check(r.has("failed"), "%s: check gives up (%s after %.1fs)" % [case[0], r.get("failed", "still waiting"), (Time.get_ticks_msec() - start) / 1000.0])
		check(worst < 500, "%s: game never froze (longest frame %d ms)" % [case[0], worst])
		off.queue_free()
	# The title screen doesn't react to a failed check at all (no error popup).
	var m2 = load("res://scenes/main_menu.tscn").instantiate()
	add_child(m2)
	await get_tree().process_frame
	var u2: Updater = m2._updater()
	u2.check_failed.emit("Couldn't check for updates (no connection).")
	await get_tree().process_frame
	check(not is_instance_valid(m2.update_win), "no window when the check fails")
	m2.queue_free()

	print("== changelog")
	var rels := [
		{"tag_name": "v9.9.9", "published_at": "2030-01-02T03:04:05Z", "body": "## What's new\n\n- **Big** thing\n\n## Download\n\n- zip"},
		{"tag_name": "v9.9.8", "draft": true, "body": "secret"},
		{"tag_name": "v" + Session.VERSION, "published_at": "2026-11-29T00:00:00Z", "body": "Older notes."},
		{"tag_name": "v0.0.1", "body": ""}]
	var cl := Updater.changelog_bbcode(rels)
	check(cl.find("v9.9.9") >= 0 and cl.find("v9.9.9") < cl.find("v" + Session.VERSION), "newest release first")
	check(cl.contains("2030-01-02") and cl.contains("[b]Big[/b]"), "date and notes shown")
	check(not cl.contains("secret") and not cl.contains("zip"), "drafts and download sections left out")
	check(cl.contains("(this version)"), "this build's release is marked")
	check(cl.contains("No notes."), "a release without notes still listed")
	check(Updater.changelog_bbcode({"message": "rate limited"}) == "" and Updater.changelog_bbcode(null) == "", "junk gives no changelog")
	var cl_got := {}
	var cl_up := Updater.new()
	add_child(cl_up)
	cl_up.changelog_ready.connect(func(bb): cl_got["bb"] = bb)
	cl_up.changelog_failed.connect(func(m): cl_got["err"] = m)
	cl_up.fetch_changelog()
	var ct := 0.0
	while cl_got.is_empty() and ct < 20.0:
		await get_tree().create_timer(0.25).timeout
		ct += 0.25
	if cl_got.has("bb"):
		check(cl_got.bb.contains("v0.11.0"), "live changelog from GitHub lists v0.11.0")
		check(Updater.cached_changelog() == cl_got.bb, "changelog cached for offline use")
	else:
		print("  skip offline or GitHub unavailable: ", cl_got.get("err", "timed out"))
	cl_got.clear()
	cl_up.changelog_url = "https://dicehollow-offline.invalid/releases"
	cl_up.fetch_changelog()
	ct = 0.0
	while cl_got.is_empty() and ct < 30.0:
		await get_tree().create_timer(0.25).timeout
		ct += 0.25
	check(cl_got.has("err"), "offline: changelog fetch fails cleanly (%s)" % cl_got.get("err", "still waiting"))
	cl_up.queue_free()
	var m3 = load("res://scenes/main_menu.tscn").instantiate()
	add_child(m3)
	await get_tree().process_frame
	var m3_texts := []
	_collect(m3, m3_texts)
	check(m3_texts.has("📜 What's new") and m3_texts.has("Version " + Session.VERSION), "title screen has the What's new button by the version")
	m3._show_changelog()
	await get_tree().process_frame
	await get_tree().process_frame
	check(is_instance_valid(m3.changelog_win), "changelog window opens")
	check(Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size).encloses(m3.changelog_win.get_global_rect()), "changelog window fits the screen")
	m3._show_changelog()
	await get_tree().process_frame
	check(m3._updater().changelog_ready.get_connections().size() == 1, "reopening doesn't stack handlers")
	m3.queue_free()

	print("== title-screen prompt")
	var menu = load("res://scenes/main_menu.tscn").instantiate()
	add_child(menu)
	await get_tree().process_frame
	menu._offer_update({"tag": "v9.9.9", "version": "9.9.9", "notes": info.notes, "page": "https://example.invalid",
		"asset_url": "https://example.invalid/a.zip", "asset_size": 1234}, true)
	await get_tree().process_frame
	await get_tree().process_frame
	var win: DialogPanel = menu.update_win
	check(is_instance_valid(win), "update window opens")
	var texts := []
	_collect(win, texts)
	check(texts.any(func(s): return s.contains("v9.9.9")), "shows the new version")
	check(texts.has("Open download page"), "editor builds offer the download page, not an in-place update")
	check(texts.has("Skip this version") and texts.has("Not now"), "can say later or skip")
	var vp := get_viewport().get_visible_rect().size
	check(Rect2(Vector2.ZERO, vp).encloses(win.get_global_rect()), "window fits the screen")
	win.close()
	menu.queue_free()

	print("\n%s: %d failure(s)" % ["PASS" if errors == 0 else "FAIL", errors])
	get_tree().quit(1 if errors > 0 else 0)

func _get_json(url: String) -> String:
	var h := HTTPRequest.new()
	add_child(h)
	h.request(url, ["Accept: application/vnd.github+json", "User-Agent: Dicehollow-updater"])
	var r: Array = await h.request_completed
	h.queue_free()
	return (r[3] as PackedByteArray).get_string_from_utf8()

func _write(path: String, data: PackedByteArray) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(data)
	f.close()

func _collect(n: Node, out: Array) -> void:
	if n is Button or n is Label:
		out.append(n.text)
	for c in n.get_children():
		_collect(c, out)
