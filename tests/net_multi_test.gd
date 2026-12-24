extends Node
## Three-process test (2026-12-23): one player's machine plays several characters, opportunity attacks ask
## first, and the DM's 📺 table view. Run one instance with "-- server", one with "-- client" and one with
## "-- watch --dicehollow-watch 127.0.0.1:7791 testtok" (port 7791).
##   client: a table-view knock with the wrong token is turned away; then joins with three characters (Aria,
##     Bram, Cole: premades 0-2) and runs all three; moves Bram on Bram's turn; answers the three
##     opportunity-attack questions as the goblin walks away: Aria yes, Bram no, Cole "always, stop asking".
##   server: hosts (monsters run by the DM), lets the table view in with its token, checks the client owns
##     three, sets up the fight, walks the goblin out of all three reaches and checks each answer.
##   watch: joins with Session.start_watch_from_args (no character, no password), sees the game, can't move
##     anyone.
## Exit code 1 on failure.

const PORT := 7791
const TOKEN := "testtok"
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
	var ch: Dictionary = CharacterStore.premades()[i].duplicate(true)
	ch.name = str(ch.name).replace("[Premade] ", "")
	return ch

func mine() -> Array:
	return Session.state.combatants.values().filter(func(c): return int(c.owner) == Session.my_peer())

func named(nm: String) -> Dictionary:
	for c in Session.state.combatants.values():
		if str(c.name) == nm:
			return c
	return {}

func log_both(x: String, y: String) -> bool:
	return Session.state.get("log", []).any(func(l): return str(l).contains(x) and str(l).contains(y))

func log_has(s: String) -> bool:
	return Session.state.get("log", []).any(func(l): return str(l).contains(s))

func _ready() -> void:
	var ua: Array = Array(OS.get_cmdline_user_args())
	role = str(ua[0]) if ua.size() > 0 else "server"
	Session.status.connect(func(t): if str(t) != "": print("[%s] status: %s" % [role, t]))
	Session.chat_received.connect(func(t): print("[%s] chat: %s" % [role, t]))
	if role == "server":
		await _server()
	elif role == "watch":
		await _watch()
	else:
		await _client()
	print("[%s] net_multi_test: %d passed, %d failed" % [role, passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

func _server() -> void:
	var names: Array = [premade(0).name, premade(1).name, premade(2).name]
	check(Session.host("DM", "NetMulti", PORT, 22, 12) == OK, "hosting")
	Session._watch_token = TOKEN   # as pop_out_table_view would make it
	Session.auto_monsters = false
	var gid := Session.add_monster("goblin", Vector2i(10, 6))
	var player := func() -> int:
		for pid in Session.players:
			if int(pid) != 1 and not Session.players[pid].get("watch", false):
				return int(pid)
		return 0
	var watcher := func() -> int:
		for pid in Session.players:
			if Session.players[pid].get("watch", false):
				return int(pid)
		return 0
	check(await wait_for(func(): return player.call() != 0 and Session.players[player.call()].cids.size() == 3, 40.0), "the player comes in with three characters")
	var pid: int = player.call()
	check(Session.players.get(pid, {}).get("cids", []).all(func(cid): return int(Session.engine.C(cid).owner) == pid), "all three are the player's")
	check(await wait_for(func(): return watcher.call() != 0, 40.0), "the table view comes in with its token")
	var wid: int = watcher.call()
	check(Session.players.get(wid, {}).get("cids", ["x"]).is_empty() and str(Session.players.get(wid, {}).get("name", "")) == Session.WATCH_NAME, "with no character, as the table view")
	check(Session.table_view_open(), "the host knows the table view is open")
	var a: Dictionary = named(names[0])
	var b: Dictionary = named(names[1])
	var c: Dictionary = named(names[2])
	var gob: Dictionary = Session.engine.C(gid)
	gob.max_hp = 999
	gob.hp = 999
	# Aria and Cole beside the goblin; Bram two squares off, to step in on his turn.
	for p in [[a, Vector2i(9, 6)], [b, Vector2i(10, 4)], [c, Vector2i(11, 5)]]:
		Session._handle(1, {"type": "move", "cid": str(p[0].id), "to": p[1], "free": true})
	check(a.pos == Vector2i(9, 6) and b.pos == Vector2i(10, 4) and c.pos == Vector2i(11, 5), "the party is placed")
	Session._handle(1, {"type": "dm_start_combat"})
	check(bool(Session.state.in_combat), "the fight begins")
	for p in [[b, 25], [gob, 20], [a, 5], [c, 4]]:
		Session._handle(1, {"type": "dm_init", "cid": str(p[0].id), "init": p[1]})
	for i in 8:
		if str(Session.engine.current().get("id", "")) == str(b.id):
			break
		Session._handle(1, {"type": "dm_next_turn"})
	check(str(Session.engine.current().get("id", "")) == str(b.id), "Bram's turn")
	# The client moves Bram and ends his turn: one machine, several characters, each on its own turn.
	check(await wait_for(func(): return b.pos == Vector2i(10, 5), 20.0), "the player moves Bram on his turn")
	check(await wait_for(func(): return str(Session.engine.current().get("id", "")) == gid, 20.0), "and ends it: the goblin's turn")
	# The goblin walks out of all three reaches: three questions, one after another, to the player's machine.
	Session._handle(1, {"type": "move", "cid": gid, "to": Vector2i(14, 6)})
	check(str(Session.state.get("pending_fix", {}).get("key", "")) == "opportunity_attack", "the walk stops at a question: an opportunity attack")
	check(str(Session.state.get("pending_fix", {}).get("cid", "")) in [str(a.id), str(b.id), str(c.id)], "one of the player's characters is asked")
	check(Session.engine.C(gid).pos == Vector2i(10, 6), "the goblin hasn't moved while the player decides")
	check(await wait_for(func(): return Session.state.get("pending_fix", {}).is_empty() and Session.engine.C(gid).pos == Vector2i(14, 6), 30.0), "all three answered, the goblin gets where it was going")
	a = named(names[0])
	b = named(names[1])
	c = named(names[2])
	check(log_both(a.name, "makes an [b]opportunity attack"), "Aria attacks")
	check(log_both(b.name, " lets ") and not log_both(b.name, "makes an [b]opportunity attack"), "Bram lets it go")
	check(not Session.engine.can_react(a) and Session.engine.can_react(b), "Aria's reaction is spent, Bram keeps his")
	check(log_both(c.name, "makes an [b]opportunity attack"), "Cole attacks too (always)")
	check(EngineBase.fix_mode(c, "opportunity_attack") == "auto", "and won't be asked again")
	check(EngineBase.fix_mode(a, "opportunity_attack") == "ask", "Aria still will be")
	check(Session.sheets.get(c.id, {}).get("auto_fix", {}).get("opportunity_attack", false) == true, "Cole's setting is on his sheet")
	# Automatic now: the next opportunity attack of Cole's goes without a question.
	check(await wait_for(func(): return Session.players.size() == 1, 40.0), "the player and the table view leave")

func _client() -> void:
	var names: Array = [premade(0).name, premade(1).name, premade(2).name]
	# A knock as the table view with the wrong token: turned away.
	var failed: Array = []
	Session.join_failed.connect(func(r): failed.append(str(r)))
	Session.watching = true
	Session.join("127.0.0.1", PORT, "Sneaky", {}, "")
	Session.last_join.token = "wrong"
	check(await wait_for(func(): return not failed.is_empty(), 30.0), "a table view without the right token is turned away")
	Session.watching = false
	await get_tree().create_timer(1.0).timeout
	var got_in := [false]
	Session.joined.connect(func(): got_in[0] = true)
	Session.join("127.0.0.1", PORT, "Alice", premade(0), "", [premade(1), premade(2)])
	check(await wait_for(func(): return got_in[0] and mine().size() == 3, 30.0), "joined with three characters")
	check(str(Session.last_join.get("extra_name", "")).split("|").size() == 2, "the two extras are remembered for Rejoin")
	# Bram's turn: move him beside the goblin and end the turn.
	check(await wait_for(func(): return Session.state.in_combat and str(Session.engine.current().get("id", "")) == str(named(names[1]).get("id", "?")), 40.0), "Bram's turn comes to this machine")
	Session.request({"type": "move", "cid": str(named(names[1]).id), "to": Vector2i(10, 5)})
	check(await wait_for(func(): return named(names[1]).pos == Vector2i(10, 5), 10.0), "Bram moves")
	Session.request({"type": "end_turn"})
	# The three questions: Aria yes, Bram no, Cole always.
	var answers := {names[0]: {"use": true}, names[1]: {"use": false}, names[2]: {"use": true, "always": true}}
	var asked: Array = []
	var seen_who: Array = []
	var n := 0
	for _q in 12:
		if n >= 3:
			break
		var ok: bool = await wait_for(func():
			var p: Dictionary = Session.state.get("pending_fix", {})
			return not p.is_empty() and not str(p.id) in asked, 30.0)
		if not ok:
			check(false, "question %d arrives" % (n + 1))
			return
		var p: Dictionary = Session.state.pending_fix
		asked.append(str(p.id))
		var who: String = str(Session.engine.C(str(p.cid)).get("name", ""))
		print("[client] asked: %s | %s" % [str(p.title), str(p.detail).replace("\n", " / ")])
		if str(p.key) != "opportunity_attack":
			Session.request({"type": "fix_choice", "id": p.id, "use": false})   # something else (a reroll...): no
			continue
		n += 1
		check(who in names and not who in seen_who, "question %d: %s's opportunity attack" % [n, who])
		seen_who.append(who)
		check(str(p.detail).contains("leaving your reach") and str(p.detail).contains("to hit"), "it says who is leaving and the odds")
		var req: Dictionary = {"type": "fix_choice", "id": p.id}
		req.merge(answers.get(who, {"use": false}))
		Session.request(req)
	check(await wait_for(func(): return Session.state.get("pending_fix", {}).is_empty() and log_has(" lets "), 20.0), "the walk finishes")
	await get_tree().create_timer(1.0).timeout
	Session.leave()

func _watch() -> void:
	var got_in := [false]
	Session.joined.connect(func(): got_in[0] = true)
	check(Session.start_watch_from_args(), "the command line starts the table view")
	check(Session.watching, "this window is the table view")
	check(AudioServer.is_bus_mute(0), "and keeps quiet (the DM's window plays the sound)")
	check(await wait_for(func(): return got_in[0], 30.0), "the DM's game lets it in, with no password")
	check(mine().is_empty(), "it has no character")
	check(await wait_for(func(): return not Session.state.combatants.is_empty(), 10.0), "it sees the map's creatures")
	var gob: Array = Session.state.combatants.values().filter(func(x): return x.kind == "monster")
	var a: Dictionary = named(premade(0).name)
	check(await wait_for(func(): return not named(premade(0).name).is_empty(), 20.0), "it sees the party")
	a = named(premade(0).name)
	var was: Vector2i = a.pos
	Session.request({"type": "move", "cid": str(a.id), "to": was + Vector2i(0, 3)})
	await get_tree().create_timer(1.5).timeout
	check(named(premade(0).name).pos == was or Session.state.in_combat, "it can't move anyone")
	check(gob.size() == 1, "it sees the goblin")
	# It never gets the question (the panel only shows to the character's owner and the DM).
	check(await wait_for(func(): return log_has(" lets "), 60.0), "it watches the fight play out")
	await get_tree().create_timer(0.5).timeout
	Session.leave()
