extends Node
## Two-process test over ENet for chat 5 (DM override, undo and table rules). Run one instance with "-- server"
## and another with "-- client". The DM damages the player's character and undoes it (the client sees the hit
## points come back); the player moves, asks to undo the move, and the DM agrees (the client sees its token back
## where it was); a second request is refused; the DM grants Inspiration, which the player spends on a save;
## the player takes cover; the DM starts a fight with a goblin surprised. Each side prints "ok" or "FAIL" per check.

const PORT := 7792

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
	Session.host("DM", "UndoTest", PORT, 24, 12)
	Session.auto_monsters = false
	var mid: String = Session.add_monster("goblin", Vector2i(16, 6))
	await _wait(func(): return Session.players.size() > 1)
	var pid := ""
	for c in Session.engine.all_combatants():
		if c.kind == "pc" and int(c.owner) != 1:
			pid = c.id
	if pid == "":
		print("[server] NET UNDO FAIL (no player joined)")
		net_bad += 1
		return
	var eng: CombatEngine = Session.engine
	await get_tree().create_timer(0.5).timeout
	# 1. Damage, then undo.
	var hp0: int = int(eng.C(pid).hp)
	Session.request({"type": "dm_hp", "cids": [pid], "amount": -5})
	await get_tree().create_timer(1.0).timeout
	Session.request({"type": "undo"})
	say.call(int(eng.C(pid).hp) == hp0, "undo put the hit points back")
	# 2. The player moves and asks; the DM agrees.
	var p0: Vector2i = eng.C(pid).pos
	var asked: bool = await _wait(func(): return not Session.state.get("undo_ask", {}).is_empty(), 100)
	say.call(asked and eng.C(pid).pos != p0, "the player moved and asked to undo it")
	Session.request({"type": "undo_answer", "ok": true})
	say.call(eng.C(pid).pos == p0 and Session.state.get("undo_ask", {}).is_empty(), "the DM agreed: the move is taken back")
	# 3. A second move and request: refused.
	asked = await _wait(func(): return not Session.state.get("undo_ask", {}).is_empty(), 100)
	var p1: Vector2i = eng.C(pid).pos
	Session.request({"type": "undo_answer", "ok": false})
	say.call(asked and p1 != p0 and eng.C(pid).pos == p1, "refused: the second move stands")
	# 4. Inspiration: the player switches it on and rolls a save.
	Session.request({"type": "dm_inspiration", "cids": [pid], "on": true})
	var spent: bool = await _wait(func(): return not eng.C(pid).get("inspiration", true), 100)
	say.call(spent, "the player spent the Inspiration the DM granted")
	# 5. Cover the player set.
	var covered: bool = await _wait(func(): return eng.manual_cover(eng.C(pid)) == 2, 100)
	say.call(covered, "the player took half cover")
	# 6. A surprised goblin loses its first turn.
	eng.C(mid).init_bonus = 100
	Session.request({"type": "dm_start_combat", "surprised": [mid]})
	say.call(Session.state.in_combat and eng.current().get("id", "") != mid and not eng.C(mid).get("surprised", false), "the surprised goblin's first turn was skipped")
	await get_tree().create_timer(2.0).timeout
	print("[server] NET UNDO DONE fails=%d" % fails[0])

func _client() -> void:
	var fails := [0]
	var say := func(ok: bool, what: String) -> void:
		print("[client] %s %s" % ["ok  " if ok else "FAIL", what])
		net_bad += int(not ok)
		if not ok:
			fails[0] += 1
	await get_tree().create_timer(0.8).timeout
	Session.join("127.0.0.1", PORT, "Pat", CharacterStore.premades()[0])
	await _wait(func(): return _mine() != "")
	var pid: String = _mine()
	var hp0: int = int(Session.engine.C(pid).hp)
	# 1. The DM's damage and its undo reach this screen.
	var hurt: bool = await _wait(func(): return int(Session.engine.C(pid).hp) < hp0, 60)
	var back: bool = await _wait(func(): return int(Session.engine.C(pid).hp) == hp0, 60)
	say.call(hurt and back, "saw the damage, then saw it undone")
	await get_tree().create_timer(0.5).timeout
	# 2. Move, then ask to undo.
	var p0: Vector2i = Session.engine.C(pid).pos
	Session.request({"type": "move", "cid": pid, "to": p0 + Vector2i(2, 0)})
	var moved: bool = await _wait(func(): return Session.engine.C(pid).pos == p0 + Vector2i(2, 0) and int(Session.state.get("undo", {}).get("peer", 0)) == Session.my_peer(), 60)
	say.call(moved and str(Session.state.get("undo", {}).get("type", "")) == "move", "moved; the newest undo step is my move")
	Session.request({"type": "undo_ask"})
	var undone: bool = await _wait(func(): return Session.engine.C(pid).pos == p0, 80)
	say.call(undone, "the DM agreed: my token is back where it was")
	# 3. Again, and the DM says no.
	await get_tree().create_timer(0.5).timeout
	Session.request({"type": "move", "cid": pid, "to": p0 + Vector2i(0, 2)})
	await _wait(func(): return Session.engine.C(pid).pos == p0 + Vector2i(0, 2), 60)
	Session.request({"type": "undo_ask"})
	await _wait(func(): return not Session.state.get("undo_ask", {}).is_empty(), 40)
	var cleared: bool = await _wait(func(): return Session.state.get("undo_ask", {}).is_empty(), 80)
	say.call(cleared and Session.engine.C(pid).pos == p0 + Vector2i(0, 2), "the DM refused: my move stands")
	# 4. Inspiration arrives; switch it on and roll a save.
	var inspired: bool = await _wait(func(): return Session.engine.C(pid).get("inspiration", false), 80)
	say.call(inspired, "the DM's Inspiration arrived")
	Session.request({"type": "action", "cid": pid, "aid": "tog:use_insp"})
	await _wait(func(): return Session.engine.C(pid).get("toggles", {}).get("use_insp", false), 40)
	Session.request({"type": "roll", "cids": [pid], "kind": "save", "ability": "dex", "dc": 10})
	var spent: bool = await _wait(func(): return not Session.engine.C(pid).get("inspiration", true), 60)
	say.call(spent, "spent it on a DEX save")
	# 5. Take cover.
	Session.request({"type": "cover", "cids": [pid], "value": 2})
	var covered: bool = await _wait(func(): return int(Session.engine.C(pid).get("cover", 0)) == 2, 60)
	say.call(covered, "took half cover")
	var fight: bool = await _wait(func(): return Session.state.in_combat, 80)
	say.call(fight, "the fight started")
	print("[client] NET UNDO DONE fails=%d" % fails[0])

func _mine() -> String:
	for c in Session.engine.all_combatants():
		if c.kind == "pc" and int(c.owner) == Session.my_peer():
			return c.id
	return ""
