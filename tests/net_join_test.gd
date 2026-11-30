extends Node
## Two-process test for connecting and join safety (plan-doc chat 7). Run one instance with "-- server" and
## another with "-- client" (port 7790). The client: fails to reach a port nobody hosts on, is turned away
## without and with a wrong password (seeing nothing of the game), joins with two characters, sends broken
## requests and a second registration (the host ignores them and carries on), is barred, can't get back in,
## is let back in and takes its characters back by id, and finally sees the host drop (Rejoin territory).
## Exit code 1 on failure.

const PORT := 7790
var fails := 0
var passes := 0
var role := "server"

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
		print("[%s] ok: %s" % [role, what])
	else:
		fails += 1
		print("[%s] FAIL: %s" % [role, what])

func wait_for(cond: Callable, seconds: float) -> bool:
	var t := 0.0
	while t < seconds:
		if cond.call():
			return true
		await get_tree().create_timer(0.1).timeout
		t += 0.1
	return cond.call()

func premade(i: int) -> Dictionary:
	return CharacterStore.premades()[i].duplicate(true)

func mine() -> Array:
	return Session.state.combatants.values().filter(func(c): return int(c.owner) == Session.my_peer())

func _ready() -> void:
	role = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "server"
	if role == "server":
		await _server()
	else:
		await _client()
	print("[%s] net_join_test: %d passed, %d failed" % [role, passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

func _server() -> void:
	var said: Array = []
	Session.status.connect(func(t): said.append(str(t)))
	check(Session.host("DM", "NetJoin", PORT, 20, 12, "owlbear") == OK, "hosting with a password")
	Session.add_monster("goblin", Vector2i(14, 6))
	Session.request({"type": "dm_allow_extra", "on": true})
	var player := func() -> int:
		for pid in Session.players:
			if int(pid) != 1:
				return int(pid)
		return 0
	check(await wait_for(func(): return said.any(func(s): return s.contains("has a password")), 40.0), "a player without the password is turned away at the door")
	check(Session.players.size() == 1, "and isn't in the game")
	check(await wait_for(func(): return said.any(func(s): return s.contains("Wrong password")), 20.0), "a wrong password is turned away")
	check(await wait_for(func(): return player.call() != 0, 20.0), "the player gets in with the right password")
	var pid: int = player.call()
	check(await wait_for(func(): return Session.players.get(pid, {}).get("cids", []).size() == 2, 5.0), "with both characters (the DM allows two)")
	# The client sends broken requests and registers again; the host ignores them.
	check(await wait_for(func(): return said.filter(func(s): return s.contains("Ignored a broken request")).size() >= 3, 15.0), "broken requests are ignored")
	await get_tree().create_timer(1.0).timeout
	check(Session.players.get(pid, {}).get("cids", []).size() == 2, "a second registration adds nothing")
	var gob: Dictionary = Session.state.combatants.values().filter(func(c): return c.kind == "monster")[0]
	check(int(gob.hp) == int(gob.max_hp), "the goblin is untouched")
	# The client then moves one character to (4, 4): the host is still working. Then kick and bar.
	var first: String = Session.players[pid].cids[0]
	check(await wait_for(func(): return Session.engine.C(first).get("pos", Vector2i(-1, -1)) == Vector2i(4, 4), 10.0), "a good move after all that still works")
	var char_ids: Array = Session.players[pid].cids.map(func(c): return str(Session.engine.C(c).char_id))
	Session.request({"type": "dm_kick", "pid": pid, "bar": true})
	check(await wait_for(func(): return not Session.players.has(pid), 5.0), "the barred player is gone")
	check(Session.engine.C(first).get("orphan", false), "their character waits with the DM")
	check(await wait_for(func(): return said.any(func(s): return s.contains("barred")), 20.0), "the barred player can't get back in")
	Session.request({"type": "dm_unbar", "name": "Alice"})
	check(await wait_for(func(): return player.call() != 0, 25.0), "let back in, the player joins again")
	pid = player.call()
	await wait_for(func(): return Session.players.get(pid, {}).get("cids", []).size() == 2, 5.0)
	var back: Array = Session.players[pid].cids.map(func(c): return str(Session.engine.C(c).char_id))
	check(back == char_ids, "and takes the same characters back (by id)")
	check(Session.state.combatants.values().filter(func(c): return c.kind == "pc").size() == 2, "no twins on the map")
	await get_tree().create_timer(2.0).timeout
	# The DM's game drops (the window closes): the player should be offered Rejoin.
	Session.multiplayer.multiplayer_peer.close()
	Session._reset()
	await get_tree().create_timer(1.0).timeout

func _client() -> void:
	Session.remember_join = false
	var fail := [""]
	var ok := [false]
	var ended := [""]
	Session.join_failed.connect(func(r): fail[0] = r)
	Session.joined.connect(func(): ok[0] = true)
	Session.session_ended.connect(func(r): ended[0] = r)
	await get_tree().create_timer(1.0).timeout
	# Nobody hosts on PORT + 1: the join gives up with a reason (ENet's own failure, or our 15-second limit).
	Session.join("127.0.0.1", PORT + 1, "Alice", premade(0))
	check(Session.joining, "joining is under way")
	check(await wait_for(func(): return fail[0] != "", Session.JOIN_TIMEOUT + 5.0), "a join to a port nobody hosts on fails")
	check(fail[0].contains("Couldn't reach") or fail[0].contains("No answer"), "with a reason: " + fail[0])
	check(not Session.joining and Session.role == "", "and leaves no game behind")
	# No password, then a wrong one.
	fail[0] = ""
	Session.join("127.0.0.1", PORT, "Alice", premade(0))
	check(await wait_for(func(): return fail[0] != "", 10.0) and fail[0].contains("has a password"), "no password: " + fail[0])
	check(Session.state.combatants.is_empty() and not ok[0], "nothing of the game was seen")
	fail[0] = ""
	await get_tree().create_timer(0.5).timeout
	Session.join("127.0.0.1", PORT, "Alice", premade(0), "goblin")
	check(await wait_for(func(): return fail[0] != "", 10.0) and fail[0].contains("Wrong password"), "wrong password: " + fail[0])
	fail[0] = ""
	await get_tree().create_timer(0.5).timeout
	Session.join("127.0.0.1", PORT, "Alice", premade(0), "owlbear", premade(3))
	check(await wait_for(func(): return ok[0], 10.0), "the right password gets in (joined)")
	check(await wait_for(func(): return mine().size() == 2, 5.0), "with two characters")
	check(Session.state.combatants.values().any(func(c): return c.kind == "monster"), "and the game is there")
	var me: Array = mine().map(func(c): return str(c.id))
	# Broken requests, sent past the usual request() path, and a second registration.
	Session._rpc_request.rpc_id(1, {"type": "move", "cid": me[0]})
	Session._rpc_request.rpc_id(1, {"type": "dm_hp", "cid": me[0], "amount": -50})
	Session._rpc_request.rpc_id(1, {"type": "action", "cid": me[0], "aid": 7})
	Session._rpc_register.rpc_id(1, "Alice again", premade(1), PackedByteArray(), Session.VERSION)
	await get_tree().create_timer(1.5).timeout
	check(mine().size() == 2, "still two characters")
	check(Session.state.combatants.values().filter(func(c): return c.kind == "pc").size() == 2, "nobody extra on the map")
	# The host kicks straight after it sees the move, so the moved state and the kick can land in one frame:
	# note the move as the state arrives rather than polling for it.
	var moved := [false]
	var on_state := func(_e): if Session.engine.C(me[0]).get("pos", Vector2i(-1, -1)) == Vector2i(4, 4): moved[0] = true
	Session.state_changed.connect(on_state)
	Session.request({"type": "move", "cid": me[0], "to": Vector2i(4, 4)})
	check(await wait_for(func(): return moved[0], 5.0), "a good move works")
	Session.state_changed.disconnect(on_state)
	# Barred.
	check(await wait_for(func(): return ended[0] != "", 10.0) and ended[0].contains("barred"), "kicked and barred: " + ended[0])
	check(Session.last_end_kind == "kicked" and Session.role == "", "the game is gone, and it was a kick (no Rejoin)")
	await get_tree().create_timer(0.5).timeout
	fail[0] = ""
	Session.join("127.0.0.1", PORT, "Alice", premade(0), "owlbear", premade(3))
	check(await wait_for(func(): return fail[0] != "", 10.0) and fail[0].contains("barred"), "can't come back: " + fail[0])
	# The DM lets us back in; try again until it works.
	ok[0] = false
	for attempt in 8:
		await get_tree().create_timer(2.0).timeout
		fail[0] = ""
		Session.join("127.0.0.1", PORT, "Alice", premade(0), "owlbear", premade(3))
		await wait_for(func(): return ok[0] or fail[0] != "", 10.0)
		if ok[0]:
			break
	check(ok[0], "let back in")
	check(await wait_for(func(): return mine().size() == 2, 5.0), "with both characters again")
	check(mine().map(func(c): return str(c.id)) == me, "the very same tokens (taken back by id)")
	check(Session.engine.C(me[0]).pos == Vector2i(4, 4), "where they were left")
	# The host drops.
	ended[0] = ""
	check(await wait_for(func(): return ended[0] != "", 20.0), "the host dropping ends the game: " + ended[0])
	check(Session.last_end_kind == "drop", "as a drop, so the menu offers Rejoin")
	check(Session.last_join.get("ip", "") == "127.0.0.1" and int(Session.last_join.get("port", 0)) == PORT, "with the details to rejoin")
