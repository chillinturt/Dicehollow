extends Node
## Two-process test over ENet for NPCs and quests (Quests). Run one instance with "-- server" and another with
## "-- client". The DM puts an NPC beside the player and a hidden one elsewhere, and writes a quest from the
## first (with a private note and a goblin to kill). The player sees the NPC but not the hidden one nor the
## note, talks, takes the quest on, sees it become ready when the DM's goblin dies, hands it in and is paid;
## a player can't run the DM's quest requests.
## Each side prints "ok" or "FAIL" per check.

const PORT := 7788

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
	Session.host("DM", "QuestNet", PORT, 20, 12)
	Session.auto_monsters = false
	await _wait(func(): return Session.players.size() > 1, 200)
	var pid := ""
	for c in Session.engine.all_combatants():
		if c.kind == "pc" and int(c.owner) != 1:
			pid = c.id
	if pid == "":
		print("[server] NET QUEST FAIL (no player joined)")
		net_bad += 1
		return
	var eng: CombatEngine = Session.engine
	var pc: Dictionary = eng.C(pid)
	pc.pos = Vector2i(5, 5)
	Session.request({"type": "dm_object", "k": "npc", "at": Vector2i(6, 5)})
	Session.request({"type": "dm_npc", "at": Vector2i(6, 5), "params": {"name": "Hester", "title": "Reeve", "greet": "Welcome to Brindle."}})
	Session.request({"type": "dm_object", "k": "npc", "at": Vector2i(15, 9)})
	Session.request({"type": "dm_npc", "at": Vector2i(15, 9), "params": {"name": "The Stranger", "hidden": true}})
	var gob: String = Session.add_monster("goblin", Vector2i(14, 3))
	var hester := Quests.npc_at(Session.state, Vector2i(6, 5))
	Session.request({"type": "dm_quest", "op": "save", "qid": "", "params": {"title": "The goblin on the hill", "giver": str(hester.nid), "intro": "A goblin watches us from the hill.",
		"target": {"kind": "kill", "cids": [gob]}, "reward": {"gp": 30, "xp": 40}, "dm_note": "SECRET: it's the chief's son."}})
	var q: Dictionary = Quests.list(Session.state)[-1]
	Session.request({"type": "set_ai", "cid": pid, "on": false})   # a broadcast with all of that
	var accepted: bool = await _wait(func(): return Quests.status_of(q) == "active", 200)
	say.call(accepted, "the player took the quest on")
	say.call(str(q.get("by", "")) == str(pc.name), "the log says who took it on")
	eng.C(gob).hp = 0
	eng.C(gob).dead = true
	Session.request({"type": "set_ai", "cid": pid, "on": false})
	say.call(Quests.status_of(q) == "ready", "the goblin is dead: ready")
	var gold0 := Inventory.wealth_cp(Inventory.coins(pc))
	var done: bool = await _wait(func(): return Quests.status_of(q) == "done", 200)
	say.call(done, "the player handed it in")
	say.call(Inventory.wealth_cp(Inventory.coins(pc)) - gold0 == 3000, "and was paid 30 gp")
	await get_tree().create_timer(1.5).timeout
	say.call(Quests.by_id(Session.state, str(q.id)).get("title", "") == "The goblin on the hill", "the player's forged dm_quest changed nothing")
	print("[server] NET QUEST DONE fails=%d" % fails[0])
	await get_tree().create_timer(0.5).timeout
	Session.leave()

func _client() -> void:
	var fails := [0]
	var say := func(ok: bool, what: String) -> void:
		print("[client] %s %s" % ["ok  " if ok else "FAIL", what])
		net_bad += int(not ok)
		if not ok:
			fails[0] += 1
	await get_tree().create_timer(0.8).timeout
	Session.join("127.0.0.1", PORT, "Pat", CharacterStore.premades()[3])
	await _wait(func(): return _mine() != "", 200)
	var pid := _mine()
	var got: bool = await _wait(func(): return not Quests.list(Session.state).is_empty() and not Quests.npc_at(Session.state, Vector2i(6, 5)).is_empty(), 200)
	say.call(got, "the NPC and the quest reached me")
	var hester := Quests.npc_at(Session.state, Vector2i(6, 5))
	say.call(str(hester.get("name", "")) == "Hester" and str(hester.get("greet", "")) == "Welcome to Brindle.", "with the DM's name and words")
	say.call(Quests.npc_at(Session.state, Vector2i(15, 9)).is_empty(), "the hidden NPC never reached me")
	var q: Dictionary = Quests.list(Session.state)[-1]
	say.call(str(q.get("dm_note", "")) == "" and not var_to_str(Session.state.get("quests", [])).contains("SECRET"), "the DM's note never reached me")
	say.call(Quests.npc_mark(Session.state, hester) == "!", "Hester has a ! over her head")
	await _wait(func(): return Session.engine.C(pid).get("pos", Vector2i.ZERO) == Vector2i(5, 5), 100)
	Session.request({"type": "npc_talk", "cid": pid, "npc": str(hester.nid)})
	Session.request({"type": "quest_accept", "cid": pid, "qid": str(q.id), "npc": str(hester.nid)})
	# (The DM's side kills the goblin the moment it sees the quest taken, so "ready" can arrive in the same batch.)
	var active: bool = await _wait(func(): return Quests.status_of(Quests.by_id(Session.state, str(q.id))) in ["active", "ready"], 100)
	say.call(active, "I took it on")
	var ready: bool = await _wait(func(): return Quests.status_of(Quests.by_id(Session.state, str(q.id))) == "ready", 200)
	say.call(ready, "it turned ready when the goblin died")
	say.call(Quests.npc_mark(Session.state, Quests.npc_at(Session.state, Vector2i(6, 5))) == "?", "Hester has a ? now")
	# A player can't use the DM's quest requests.
	Session.request({"type": "dm_quest", "op": "save", "qid": str(q.id), "params": {"title": "Hacked"}})
	Session.request({"type": "quest_turn_in", "cid": pid, "qid": str(q.id), "npc": str(hester.nid)})
	var done: bool = await _wait(func(): return Quests.status_of(Quests.by_id(Session.state, str(q.id))) == "done", 100)
	say.call(done, "handed in")
	var paid: bool = await _wait(func(): return int(Inventory.coins(Session.engine.C(pid)).get("gp", 0)) >= 30, 100)
	say.call(paid, "the gold is in my purse")
	print("[client] NET QUEST DONE fails=%d" % fails[0])
	await get_tree().create_timer(2.5).timeout
	Session.leave()

func _mine() -> String:
	for c in Session.engine.all_combatants():
		if c.kind == "pc" and int(c.owner) == Session.my_peer():
			return c.id
	return ""
