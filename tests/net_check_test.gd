extends Node
## Two-process test over ENet for chat 6 (skill checks). Run one instance with "-- server" and another with
## "-- client". The DM calls for a Perception check with a DC; the player rolls their own and never sees the DC
## or the verdict (not in the shared state, not in the log); the DM rolls for the goblin and gets the verdicts
## privately. The DM rolls a secret check for the player's character (the player sees only that the DM rolled).
## With Guidance on the character, a called check asks the player after the roll and the answer comes back over
## the wire. A contest's result reaches the player. Each side prints "ok" or "FAIL" per check.

const PORT := 7791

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
	Session.chat_received.connect(func(t): chat.append(str(t)))
	var keys := {}   # every question asked (one may be answered between two looks at the state)
	Session.state_changed.connect(func(_evs): keys[str(Session.state.get("pending_fix", {}).get("key", ""))] = true)
	Session.host("DM", "CheckTest", PORT, 24, 12)
	Session.auto_monsters = false
	var mid: String = Session.add_monster("goblin", Vector2i(16, 6))
	await _wait(func(): return Session.players.size() > 1)
	var pid := ""
	for c in Session.engine.all_combatants():
		if c.kind == "pc" and int(c.owner) != 1:
			pid = c.id
	if pid == "":
		print("[server] NET CHECK FAIL (no player joined)")
		net_bad += 1
		return
	var eng: CombatEngine = Session.engine
	await get_tree().create_timer(0.5).timeout
	# 1. A called check with a hidden DC.
	Session.request({"type": "dm_call_check", "cids": [pid, mid], "pick": "skill:perception", "dc": 23})
	var cl: Dictionary = Session.state.check_calls[-1]
	var rolled: bool = await _wait(func(): return Session._find_call(str(cl.id)).get("rolled", {}).has(pid), 120)
	say.call(rolled, "the player rolled their own Perception")
	say.call(chat.any(func(t): return "against DC 23" in t), "the DM got the player's verdict privately")
	Session.request({"type": "call_roll", "id": cl.id, "cid": "*"})
	say.call(Session.call_waiting(Session._find_call(str(cl.id))).is_empty(), "the DM rolled for the goblin; everyone has rolled")
	await get_tree().create_timer(1.0).timeout
	Session.request({"type": "dm_call_close", "id": cl.id})
	# 2. A secret roll for the player's character.
	await get_tree().create_timer(1.0).timeout
	chat.clear()
	Session.request({"type": "roll", "cids": [pid], "kind": "check", "skill": "insight", "ability": "wis", "dc": 12, "hidden": true})
	say.call(chat.any(func(t): return "Insight" in t), "the secret roll's result is in the DM's chat")
	# 3. Guidance: the player is asked after rolling a called check.
	await get_tree().create_timer(1.0).timeout
	eng.add_effect(eng.C(pid), {"name": "Guidance", "tag": "guidance", "src": pid, "rounds": 10, "tick_cid": pid})
	Session.request({"type": "dm_call_check", "cids": [pid], "pick": "skill:athletics"})
	var cl2: Dictionary = Session.state.check_calls[-1]
	var asked: bool = await _wait(func(): return keys.has("guidance"), 120)
	say.call(asked, "the player's roll stopped to ask about Guidance")
	var answered: bool = await _wait(func(): return Session._find_call(str(cl2.id)).get("rolled", {}).has(pid), 120)
	say.call(answered and not eng.has_tag(eng.C(pid), "guidance"), "the player said yes: Guidance added, the check is rolled")
	Session.request({"type": "dm_call_close", "id": cl2.id})
	# 4. A contest.
	await get_tree().create_timer(1.0).timeout
	Session.request({"type": "dm_contest", "a": pid, "b": mid, "a_pick": "skill:athletics", "b_pick": "skill:acrobatics"})
	say.call(Session.state.log.any(func(l): return "Contest:" in str(l)), "the contest is in the log")
	await get_tree().create_timer(3.0).timeout
	print("[server] NET CHECK DONE fails=%d" % fails[0])

func _client() -> void:
	var fails := [0]
	var say := func(ok: bool, what: String) -> void:
		print("[client] %s %s" % ["ok  " if ok else "FAIL", what])
		net_bad += int(not ok)
		if not ok:
			fails[0] += 1
	var seen: Array = []   # every log line this screen was sent
	Session.state_changed.connect(func(evs):
		for e in evs:
			if str(e.get("t", "")) == "log":
				seen.append(str(e.text)))
	await get_tree().create_timer(0.8).timeout
	Session.join("127.0.0.1", PORT, "Pat", CharacterStore.premades()[0])
	await _wait(func(): return _mine() != "")
	var pid: String = _mine()
	# This hero has the Lucky feat: every roll stops to ask about it. Say no each time (Guidance is answered below).
	var asked := {}
	Session.state_changed.connect(func(_evs):
		var pf: Dictionary = Session.state.get("pending_fix", {})
		if str(pf.get("key", "")) == "lucky" and str(pf.get("cid", "")) == pid and not asked.has(str(pf)):
			asked[str(pf)] = true
			Session.request.call_deferred({"type": "fix_choice", "id": pf.id, "use": false}))
	# 1. The call arrives with no DC in it.
	var got: bool = await _wait(func(): return not Session.state.get("check_calls", []).is_empty(), 100)
	var cl: Dictionary = Session.state.check_calls[-1] if got else {}
	say.call(got and pid in Session.call_waiting(cl), "the call arrived and waits on my character")
	say.call(got and not cl.has("dc") and not "23" in JSON.stringify(Session.state.check_calls), "the DC isn't in what this screen was sent")
	say.call(Session.call_dc(str(cl.get("id", ""))) == 0, "this screen doesn't know the DC")
	Session.request({"type": "call_roll", "id": cl.get("id", ""), "cid": pid})
	var done: bool = await _wait(func(): return Session.state.get("check_calls", []).any(func(x): return Session.call_waiting(x).is_empty()), 120)
	say.call(done, "everyone has rolled")
	await get_tree().create_timer(0.5).timeout
	var leaked: bool = seen.any(func(l): return "DC 23" in l or "SUCCESS" in l or "FAIL" in l)
	say.call(not leaked and seen.any(func(l): return "Perception" in l or "calls for" in l), "the log showed totals, never the DC or a verdict")
	# 2. The DM's secret roll: only that a roll was made.
	var secret: bool = await _wait(func(): return seen.any(func(l): return "behind the screen" in l), 100)
	say.call(secret and not seen.any(func(l): return "Insight" in l), "a secret roll: I only see that the DM rolled")
	# 3. A called Athletics check; Guidance is offered after the roll.
	var call2: bool = await _wait(func(): return Session.state.get("check_calls", []).any(func(x): return str(x.label) == "Athletics"), 100)
	var cl2: Dictionary = {}
	for x in Session.state.get("check_calls", []):
		if str(x.label) == "Athletics":
			cl2 = x
	say.call(call2, "the Athletics call arrived")
	Session.request({"type": "call_roll", "id": cl2.get("id", ""), "cid": pid})
	var q: bool = await _wait(func(): return str(Session.state.get("pending_fix", {}).get("key", "")) == "guidance", 100)
	say.call(q and not "DC" in str(Session.state.pending_fix.get("detail", "")), "asked about Guidance, with no DC in the question")
	if q:
		Session.request({"type": "fix_choice", "id": Session.state.pending_fix.id, "use": true})
	var added: bool = await _wait(func(): return seen.any(func(l): return "Guidance" in l), 100)
	say.call(added, "Guidance went on the roll")
	# 4. The contest's result.
	var contest: bool = await _wait(func(): return seen.any(func(l): return "wins the contest" in l or "A tie" in l), 120)
	say.call(contest, "saw the contest's result")
	print("[client] NET CHECK DONE fails=%d" % fails[0])

func _mine() -> String:
	for c in Session.engine.all_combatants():
		if c.kind == "pc" and int(c.owner) == Session.my_peer():
			return c.id
	return ""
