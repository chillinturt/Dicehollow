extends Node
## Two-process test over ENet for plan chat 9 (DM table tools). Run one instance with "-- server" and another
## with "-- client". The DM shows a handout with a picture to everyone (it pops up on the player's screen and
## the picture downloads) and one to a character who isn't there (the player never gets it); whispers to the
## player and chats to everyone; the player chats back through the host (who logs it), can't send chat lines
## straight to other screens, pings a square, and opens a door with the Open / Close Door action. The player
## leaves and joins again: their handout and the whisper come back. Also (deferred items, 2026-11-29): a hidden
## trap and a secret door never reach the player's machine until found, and each side sees the other's ruler.
## Each side prints "ok" or "FAIL" per check.

const PORT := 7789
const CACHE := "user://zz_net_handout_test_cache"

var net_bad := 0   # checks that failed: the process exits 1

func _ready() -> void:
	var role := OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "server"
	if role == "server":
		await _server()
	else:
		await _client()
	get_tree().quit(1 if net_bad > 0 else 0)

func _wait(cond: Callable, tenths := 100) -> bool:
	for i in tenths:
		if cond.call():
			return true
		await get_tree().create_timer(0.1).timeout
	return cond.call()

func _server() -> void:
	var fails := [0]
	var say := func(ok: bool, what: String) -> void:
		print("[server] %s %s" % ["ok  " if ok else "FAIL", what])
		net_bad += int(not ok)
		if not ok:
			fails[0] += 1
	var chat: Array = []
	var pings: Array = []
	Session.chat_received.connect(func(t): chat.append(str(t)))
	Session.pinged.connect(func(c, w, _col): pings.append([c, w]))
	var rulers: Array = []
	Session.ruler_shared.connect(func(_p, f, t, w, _col): rulers.append([t, w, f]))
	Session.host("DM", "HandoutNet", PORT, 20, 12)
	Session.auto_monsters = false
	await _wait(func(): return Session.players.size() > 1, 200)
	var pid := ""
	var peer := 0
	for c in Session.engine.all_combatants():
		if c.kind == "pc" and int(c.owner) != 1:
			pid = c.id
			peer = int(c.owner)
	if pid == "":
		print("[server] NET HANDOUT FAIL (no player joined)")
		net_bad += 1
		return
	var eng: CombatEngine = Session.engine
	var pc: Dictionary = eng.C(pid)
	pc.pos = Vector2i(5, 5)
	# A door right beside the player, in a short wall.
	for y in range(3, 8):
		if y != 5:
			eng.set_cell(Vector2i(6, y), EngineBase.WALL)
	Session.request({"type": "dm_object", "k": "door", "at": Vector2i(6, 5)})
	await get_tree().create_timer(0.8).timeout
	# 1. Handouts: one for everyone with a picture, one for a character who isn't here.
	var img := Image.create(400, 300, false, Image.FORMAT_RGB8)
	img.fill(Color(0.3, 0.25, 0.5))
	var key := CharacterStore.handout_image_from(img)
	Session.request({"type": "dm_handout", "op": "add", "title": "Map of the keep", "text": "X marks the vault.", "image": key, "on": true})
	Session.request({"type": "dm_handout", "op": "add", "title": "For someone else", "text": "Not for Pat.", "targets": ["nobody_here"], "on": true})
	say.call(Session.handout_order.size() == 2, "two handouts made")
	# 2. A whisper to the player, and a line for everyone.
	await get_tree().create_timer(1.5).timeout
	Session.send_chat("Only you hear this", [peer])
	Session.send_chat("Welcome, everyone")
	# 3. The player's chat arrives through the host and is logged; a forged line isn't.
	var got_chat: bool = await _wait(func(): return chat.any(func(t): return "hello from Pat" in t), 150)
	say.call(got_chat and Session.state.log.any(func(l): return "hello from Pat" in str(l)), "the player's chat came through the host and into the log")
	await get_tree().create_timer(1.0).timeout
	say.call(not chat.any(func(t): return "FORGED" in t), "a chat line sent straight from the player's screen didn't arrive")
	# 4. The player's ping.
	var pinged: bool = await _wait(func(): return pings.any(func(p): return p[0] == Vector2i(9, 9)), 150)
	say.call(pinged, "the player's ping reached the DM")
	# 5. The player opens the door.
	var opened: bool = await _wait(func(): return MapObjects.door_at(Session.state, Vector2i(6, 5)).get("open", false), 150)
	say.call(opened and eng.cell(Vector2i(6, 5)) == EngineBase.FLOOR, "the player opened the door")
	# 5b. A hidden trap and a secret door never reach the player's machine until found; rulers go both ways.
	var trap: Dictionary = MapObjects.place(eng, MapObjects.make_trap("pit", Vector2i(12, 8)))
	MapObjects.place(eng, MapObjects.make("secret_door", Vector2i(14, 3)))
	Session._broadcast([])
	await get_tree().create_timer(0.8).timeout
	Session.share_ruler(Vector2i(2, 2), Vector2i(6, 2))
	var got_ruler: bool = await _wait(func(): return rulers.any(func(r): return r[1] == "Pat" and r[0] == Vector2i(9, 1)), 150)
	say.call(got_ruler, "the player's ruler showed on the DM's map")
	trap.found = true
	Session._broadcast([])
	await get_tree().create_timer(1.5).timeout
	# 6. The player leaves and comes back.
	await _wait(func(): return Session.players.size() <= 1, 150)
	var back: bool = await _wait(func(): return Session.players.size() > 1, 200)
	say.call(back, "the player joined again")
	await get_tree().create_timer(4.0).timeout
	DirAccess.remove_absolute(CharacterStore.BG_DIR + "/" + key + ".jpg")
	print("[server] NET HANDOUT DONE fails=%d" % fails[0])
	Session.leave()

func _client() -> void:
	CharacterStore.bg_cache_dir = CACHE
	_clear_cache()
	var fails := [0]
	var say := func(ok: bool, what: String) -> void:
		print("[client] %s %s" % ["ok  " if ok else "FAIL", what])
		net_bad += int(not ok)
		if not ok:
			fails[0] += 1
	var chat: Array = []
	var shown: Array = []
	var rulers: Array = []
	Session.chat_received.connect(func(t): chat.append(str(t)))
	Session.handout_shown.connect(func(h): shown.append(h))
	Session.ruler_shared.connect(func(_p, f, t, w, _col): rulers.append([t, w, f]))
	await get_tree().create_timer(0.8).timeout
	Session.join("127.0.0.1", PORT, "Pat", CharacterStore.premades()[3])
	await _wait(func(): return _mine() != "", 200)
	var pid := _mine()
	# 1. The handout pops up, its picture downloads; the other one never comes.
	var popped: bool = await _wait(func(): return shown.any(func(h): return h.title == "Map of the keep"), 150)
	say.call(popped, "the handout popped up on my screen")
	var key := ""
	for h in Session.my_handouts:
		if h.title == "Map of the keep":
			key = str(h.image)
	var pic: bool = await _wait(func(): return key != "" and CharacterStore.bg_texture(key) != null, 150)
	say.call(pic, "its picture downloaded")
	say.call(Session.my_handouts.size() == 1 and not shown.any(func(h): return h.title == "For someone else"), "the handout for someone else never reached me")
	# 2. The whisper and the public line.
	var whispered: bool = await _wait(func(): return chat.any(func(t): return "Only you hear this" in t), 150)
	say.call(whispered and chat.any(func(t): return "whisper to Pat" in t), "the DM's whisper reached me")
	var pub: bool = await _wait(func(): return chat.any(func(t): return "Welcome, everyone" in t), 100)
	say.call(pub, "the DM's line for everyone reached me")
	# 3. Chat back through the host; a forged line straight to the other screens goes nowhere.
	Session.send_chat("hello from Pat")
	var echoed: bool = await _wait(func(): return chat.any(func(t): return "hello from Pat" in t), 100)
	say.call(echoed, "my line came back from the host")
	Session._rpc_chat.rpc("[b]FORGED[/b] line")
	# 4. Ping.
	await get_tree().create_timer(0.5).timeout
	Session.ping(Vector2i(9, 9))
	# 5. Open the door beside me.
	await _wait(func(): return not MapObjects.door_at(Session.state, Vector2i(6, 5)).is_empty() and Session.engine.C(pid).get("pos", Vector2i.ZERO) == Vector2i(5, 5), 100)
	var a: Dictionary = Session.engine.find_action(Session.engine.C(pid), "obj_door")
	say.call(not a.is_empty(), "Open / Close Door is on my action bar")
	Session.request({"type": "action", "cid": pid, "aid": "obj_door", "params": {"cell": Vector2i(6, 5)}})
	var open: bool = await _wait(func(): return MapObjects.door_at(Session.state, Vector2i(6, 5)).get("open", false), 100)
	say.call(open, "the door is open on my screen")
	# 5b. The DM's ruler shows on my map; the hidden trap and secret door are not in what I was sent.
	var dm_ruler: bool = await _wait(func(): return rulers.any(func(r): return str(r[1]).begins_with("DM") and r[0] == Vector2i(6, 2)), 150)
	say.call(dm_ruler, "the DM's ruler showed on my map")
	await get_tree().create_timer(0.5).timeout
	var kinds: Array = MapObjects.list(Session.state).map(func(o): return str(o.k))
	say.call(not "trap" in kinds and not "secret_door" in kinds and "door" in kinds, "the hidden trap and secret door never reached my machine")
	Session.share_ruler(Vector2i(5, 5), Vector2i(9, 1))
	var seen_trap: bool = await _wait(func(): return MapObjects.list(Session.state).any(func(o): return str(o.k) == "trap"), 150)
	say.call(seen_trap, "once found, the trap is on my map")
	# 6. Leave and join again: the handout and the whisper come back.
	await get_tree().create_timer(1.0).timeout
	Session.leave()
	await get_tree().create_timer(1.5).timeout
	chat.clear()
	Session.my_handouts = []
	Session.join("127.0.0.1", PORT, "Pat", CharacterStore.premades()[3])
	var again: bool = await _wait(func(): return Session.my_handouts.size() == 1, 200)
	say.call(again, "after joining again, my handout is back")
	var w2: bool = await _wait(func(): return chat.any(func(t): return "Only you hear this" in t), 100)
	say.call(w2, "and so is the whisper")
	var logged: bool = Session.state.get("log", []).any(func(l): return "hello from Pat" in str(l))
	say.call(logged, "the earlier chat is in the log I was sent")
	print("[client] NET HANDOUT DONE fails=%d" % fails[0])
	await get_tree().create_timer(0.5).timeout
	Session.leave()
	_clear_cache()

func _mine() -> String:
	for c in Session.engine.all_combatants():
		if c.kind == "pc" and int(c.owner) == Session.my_peer():
			return c.id
	return ""

func _clear_cache() -> void:
	var d := DirAccess.open(CACHE)
	if d:
		for f in d.get_files():
			d.remove(f)
		DirAccess.remove_absolute(CACHE)
