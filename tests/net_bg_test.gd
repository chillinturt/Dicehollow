extends Node
## Two-process background picture test over ENet. Run one instance with "-- server" and another with "-- client".
## The DM puts a picture on the map, lines it up and hides the grid; the player must download it in pieces (with
## progress), see it placed exactly as the DM did and the same grid. The player then leaves and joins again: the
## picture must come from their disk, not the network. The DM presses Done on a placement that needs a smaller
## copy: the player gets the new copy. The player keeps downloads in a folder of its own here (both processes
## share one user:// folder), which is deleted at the end, as is the DM's test picture.

const PORT := 7796
const GAME := "zz net_bg_test (delete me)"
const CACHE := "user://zz_net_bg_test_cache"
const RECT := [-0.5, -0.5, 30.0, 20.0]

var net_bad := 0   # checks that failed: the process exits 1

func _ready() -> void:
	var role := OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "server"
	if role == "server":
		await _server()
	else:
		await _client()
	get_tree().quit(1 if net_bad > 0 else 0)

func _wait(cond: Callable, secs := 10.0) -> bool:
	for i in int(secs * 10):
		if cond.call():
			return true
		await get_tree().create_timer(0.1).timeout
	return cond.call()

func _server() -> void:
	Session.host("DM", GAME, PORT, 24, 16)
	# A picture no earlier run has seen (the player must really download it): noise seeded by the clock.
	var img := Image.create(3000, 2000, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = Time.get_ticks_usec()
	for by in range(0, 2000, 20):
		for bx in range(0, 3000, 20):
			img.fill_rect(Rect2i(bx, by, 20, 20), Color(rng.randf(), rng.randf(), rng.randf()))
	var path := OS.get_temp_dir().path_join("zz_net_bg_test.png")
	img.save_png(path)
	var key := CharacterStore.import_background(path)
	DirAccess.remove_absolute(path)
	var id := CharacterStore.bg_original_of(key)
	Session.request({"type": "dm_background", "key": key})
	Session.request({"type": "dm_bg_rect", "rect": RECT, "w": 29, "h": 19})
	Session.request({"type": "dm_grid_style", "style": {"show": false, "color": "#ff0000", "alpha": 0.4}})
	print("[server] picture %s: %d bytes" % [key, CharacterStore.get_bg_bytes(key).size()])
	await _wait(func(): return Session.players.size() > 1, 15.0)
	# The player leaves and comes back.
	await _wait(func(): return Session.players.size() <= 1, 30.0)
	await _wait(func(): return Session.players.size() > 1, 15.0)
	await get_tree().create_timer(2.0).timeout
	print("[server] pictures sent after the rejoin: %d (want 1)" % Session.bg_sends)
	# Done on 15 x 10 squares: 200 px squares -> a 1500 x 1000 copy.
	Session.request({"type": "dm_bg_rect", "rect": [0.0, 0.0, 15.0, 10.0], "w": 15, "h": 10, "final": true})
	print("[server] re-made copy %s (%s)" % [Session.state.bg, str(CharacterStore.bg_size(Session.state.bg))])
	await _wait(func(): return Session.players.size() <= 1, 30.0)
	CharacterStore.delete_bg(id)
	print("[server] done, sends=%d" % Session.bg_sends)
	Session.leave()

func _client() -> void:
	CharacterStore.bg_cache_dir = CACHE
	_clear_cache()
	await get_tree().create_timer(0.5).timeout
	var fails := 0
	var progress: Array = []
	Session.bg_progress.connect(func(k, f): progress.append(f))
	Session.join("127.0.0.1", PORT, "Player", CharacterStore.premades()[0])
	var have := func() -> bool: return str(Session.state.get("bg", "")) != "" and CharacterStore.bg_texture(str(Session.state.bg)) != null
	var got: bool = await _wait(have, 20.0)
	var parts := progress.filter(func(f): return f > 0.0 and f < 1.0).size()
	var ok1: bool = got and Session.bg_downloads == 1 and parts >= 2 and progress.back() == 1.0
	print("[client] downloaded the picture in pieces with progress (%d steps, %d bytes)=%s" % [progress.size(), CharacterStore.get_bg_bytes(str(Session.state.get("bg", ""))).size(), ok1])
	fails += int(not ok1)
	var r: Array = BgAlign.clean_rect(Session.state.get("bg_rect", []))
	var ok2: bool = r.size() == 4 and r == RECT and Session.state.w == 29 and Session.state.h == 19
	print("[client] lined up as the DM did: %s, map %dx%d=%s" % [str(r), Session.state.w, Session.state.h, ok2])
	fails += int(not ok2)
	var gs: Dictionary = Session.state.get("grid_style", {})
	var ok3: bool = gs.get("show", true) == false and gs.get("color", "") == "#ff0000"
	print("[client] same grid (hidden)=%s" % ok3)
	fails += int(not ok3)
	var key: String = Session.state.bg
	var on_disk := FileAccess.file_exists(CACHE + "/" + key + ".jpg")
	print("[client] kept on disk for next time=%s" % on_disk)
	fails += int(not on_disk)
	# Leave and join again: nothing is downloaded, the copy on disk is used.
	Session.leave()
	CharacterStore.bg_bytes.clear()
	CharacterStore._bg_cache.clear()
	await get_tree().create_timer(1.5).timeout
	var hits0 := Session.bg_cached_hits
	Session.join("127.0.0.1", PORT, "Player", CharacterStore.premades()[0])
	got = await _wait(func(): return Session.bg_cached_hits > hits0 and have.call(), 15.0)
	var ok4: bool = got and Session.bg_downloads == 1 and str(Session.state.bg) == key
	print("[client] rejoined: the picture came from disk, not downloaded again=%s (downloads %d)" % [ok4, Session.bg_downloads])
	fails += int(not ok4)
	# The DM pressed Done: a new, smaller copy arrives, and the placement with it.
	got = await _wait(func(): return str(Session.state.get("bg", "")) != key and have.call(), 20.0)
	var tex: Texture2D = CharacterStore.bg_texture(str(Session.state.bg))
	var ok5: bool = got and Session.bg_downloads == 2 and tex != null and Vector2i(tex.get_size()) == Vector2i(1500, 1000) \
		and BgAlign.clean_rect(Session.state.get("bg_rect", [])) == [0.0, 0.0, 15.0, 10.0]
	print("[client] re-made copy after Done arrived (%s)=%s" % [str(tex.get_size()) if tex else "none", ok5])
	fails += int(not ok5)
	print("NET BG DONE failed=%d" % fails)
	net_bad += fails
	Session.leave()
	_clear_cache()

func _clear_cache() -> void:
	var d := DirAccess.open(CACHE)
	if d:
		for f in d.get_files():
			d.remove(f)
		DirAccess.remove_absolute(CACHE)
