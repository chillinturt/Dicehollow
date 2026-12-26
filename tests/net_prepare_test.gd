extends Node
## Two-process test over ENet for spellcasting control. Run one instance with "-- server" and another with
## "-- client". The player's wizard prepares new spells during a long rest's pause (once: a second try is
## refused), answers the DM's fall with "No, stop asking" about Feather Fall, and counters an enemy mage's
## Fireball by picking a slot level from the question's choices.

const PORT := 7794

var net_bad := 0   # checks that failed: the process exits 1

func _ready() -> void:
	var role := OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "server"
	if role == "server":
		await _server()
	else:
		await _client()
	get_tree().quit(1 if net_bad > 0 else 0)

func _wizard() -> Dictionary:
	var ch := Rules.new_character()
	# No id: nothing is written to this machine's saved characters.
	ch.merge({"name": "Netmage", "race": "human", "background": "sage",
		"base_scores": {"str": 8, "dex": 14, "con": 14, "int": 16, "wis": 12, "cha": 10},
		"classes": [{"id": "wizard", "level": 7, "subclass": "evocation"}],
		"spells": {"wizard": ["fire_bolt", "light", "mage_hand", "prestidigitation", "feather_fall", "counterspell", "magic_missile", "sleep"]},
		"spellbook": ["feather_fall", "counterspell", "magic_missile", "sleep", "mage_armor", "detect_magic", "misty_step", "fireball"]}, true)
	Inventory.ensure(ch)
	return ch

func _wait(cond: Callable, tenths := 100) -> bool:
	for i in tenths:
		if cond.call():
			return true
		await get_tree().create_timer(0.1).timeout
	return cond.call()

func _server() -> void:
	var fails := 0
	var say := func(ok: bool, what: String) -> bool:
		print("[server] %s %s" % ["ok  " if ok else "FAIL", what])
		net_bad += int(not ok)
		return ok
	Session.host("DM", "PrepareTest", PORT, 24, 12)
	await _wait(func(): return Session.players.size() > 1)
	var pid := ""
	for c in Session.engine.all_combatants():
		if c.kind == "pc" and int(c.owner) != 1:
			pid = c.id
	if pid == "":
		print("[server] NET PREPARE FAIL (no player joined)")
		net_bad += 1
		return
	var eng: CombatEngine = Session.engine
	await get_tree().create_timer(0.3).timeout
	# 1. Preparing during the long rest's pause.
	Session.request({"type": "dm_long_rest", "window": true})
	var done: bool = await _wait(func(): return "mage_armor" in Session.sheets[pid].spells.wizard)
	if not say.call(done and not "sleep" in Session.sheets[pid].spells.wizard, "the player's new list arrived (Mage Armor in, Sleep out)"): fails += 1
	if not say.call(eng.knows_spell(eng.C(pid), "mage_armor") and not eng.C(pid).get("prep_open", false), "it is in play and the one change is used"): fails += 1
	# The client tries a second change straight away: wait, then see that nothing moved.
	await get_tree().create_timer(1.2).timeout
	if not say.call("mage_armor" in Session.sheets[pid].spells.wizard and not "detect_magic" in Session.sheets[pid].spells.wizard, "a second change in the same rest is refused"): fails += 1
	Session.request({"type": "dm_finish_rest"})
	await get_tree().create_timer(0.3).timeout
	# 2. A fall: the question goes to the player, who answers "No, stop asking".
	var hp0: int = eng.C(pid).hp
	Session.request({"type": "dm_fall", "cids": [pid], "feet": 30})
	if not say.call(str(Session.state.get("pending_fix", {}).get("key", "")) == "feather_fall" and eng.C(pid).hp == hp0, "the fall waits for the player's answer about Feather Fall"): fails += 1
	var answered: bool = await _wait(func(): return Session.state.get("pending_fix", {}).is_empty())
	if not say.call(answered and eng.C(pid).hp < hp0, "the player said no: the fall hurt"): fails += 1
	if not say.call(EngineBase.fix_mode(eng.C(pid), "feather_fall") == "never" and str(Session.sheets[pid].get("auto_fix", {}).get("feather_fall", "")) == "never", "\"stop asking\" switched Feather Fall off, on the character and its sheet"): fails += 1
	var hp1: int = eng.C(pid).hp
	Session.request({"type": "dm_fall", "cids": [pid], "feet": 30})
	if not say.call(Session.state.get("pending_fix", {}).is_empty() and (eng.C(pid).hp < hp1 or eng.C(pid).hp <= 0), "the next fall asks nothing"): fails += 1
	# 3. Counterspell: an enemy mage casts Fireball; the player picks the 4th-level slot.
	Session.request({"type": "dm_set_hp", "cids": [pid], "hp": 40})
	var mid: String = Session.add_monster("mage", eng.C(pid).pos + Vector2i(6, 0))
	Session.auto_monsters = false
	Session.request({"type": "dm_start_combat"})
	eng.s.turn = eng.s.order.find(mid)
	eng.begin_turn(eng.C(mid))
	eng.C(mid).turn.reaction = false   # its reaction is spent: a mage would counter the Counterspell
	var hp2: int = eng.C(pid).hp
	Session._handle(1, {"type": "action", "cid": mid, "aid": "sp:fireball", "params": {"cell": eng.C(pid).pos}})
	var q: Dictionary = Session.state.get("pending_fix", {})
	if not say.call(str(q.get("key", "")) == "counterspell" and q.has("options"), "the mage's spell waits for the player's answer about Counterspell, with slot choices"): fails += 1
	answered = await _wait(func(): return Session.state.get("pending_fix", {}).is_empty())
	var pc: Dictionary = eng.C(pid)
	if not say.call(answered and int(pc.slots_used[3]) == 1 and int(pc.slots_used[2]) == 0 and pc.hp == hp2, "the player's 4th-level slot stopped the Fireball"): fails += 1
	if not say.call(Session.state.log.any(func(l): return str(l).contains("countered")), "the log says so"): fails += 1
	net_bad += int(not (fails == 0))
	print("[server] NET PREPARE ", "OK" if fails == 0 else "FAIL (%d)" % fails)
	await get_tree().create_timer(1.5).timeout

func _client() -> void:
	await get_tree().create_timer(0.8).timeout
	var told: Array = []
	Session.status.connect(func(t): told.append(str(t)))
	Session.join("127.0.0.1", PORT, "Alice", _wizard())
	var prepared := 0
	var seen_q: Dictionary = {}
	var saw_options := false
	var no_name := true
	for i in 400:
		await get_tree().create_timer(0.1).timeout
		if multiplayer.multiplayer_peer == null or Session.state.is_empty():
			continue
		var me: Dictionary = {}
		for c in Session.state.get("combatants", {}).values():
			if c.kind == "pc" and int(c.owner) == Session.my_peer():
				me = c
		if me.is_empty():
			continue
		# Prepare once when the rest opens the change, then try again (refused by the host).
		if prepared == 0 and me.get("prep_open", false) and Session.sheets.has(me.id):
			var lists := {"wizard": ["feather_fall", "counterspell", "magic_missile", "mage_armor"]}
			print("[client] preparing: ", Rules.prepare_problem(Session.sheets[me.id], lists) == "")
			Session.request({"type": "prepare", "cid": me.id, "spells": lists})
			prepared = 1
		elif prepared == 1 and Session.sheets.has(me.id) and "mage_armor" in Session.sheets[me.id].spells.wizard:
			print("[client] my sheet shows the new list; trying a second change")
			Session.request({"type": "prepare", "cid": me.id, "spells": {"wizard": ["feather_fall", "counterspell", "magic_missile", "detect_magic"]}})
			prepared = 2
		var q: Dictionary = Session.state.get("pending_fix", {})
		if not q.is_empty() and str(q.get("cid", "")) == me.id and not seen_q.has(q.id):
			seen_q[q.id] = true
			var key := str(q.get("key", ""))
			print("[client] asked: %s | %s" % [q.get("title", ""), q.get("detail", "")])
			if key == "feather_fall":
				Session.request({"type": "fix_choice", "id": q.id, "never": true})
			elif key == "counterspell":
				saw_options = q.has("options") and (q.options as Array).map(func(o): return int(o[1])) == [3, 4]
				no_name = not (str(q.title) + str(q.detail)).contains("Fireball") and not Session.state.log.any(func(l): return str(l).contains("Fireball"))
				Session.request({"type": "fix_choice", "id": q.id, "value": 4})
			else:
				Session.request({"type": "fix_choice", "id": q.id, "use": false})
		if Session.state.get("log", []).any(func(l): return str(l).contains("countered")):
			break
	print("[client] refused a second change: ", told.any(func(t): return t.contains("already prepared")))
	print("[client] Counterspell offered slots 3 and 4: ", saw_options, "; spell kept secret: ", no_name)
	net_bad += int(not (prepared == 2 and saw_options and no_name and told.any(func(t): return t.contains("already prepared"))))
	print("[client] NET PREPARE CLIENT ", "OK" if prepared == 2 and saw_options and no_name and told.any(func(t): return t.contains("already prepared")) else "FAIL")
	await get_tree().create_timer(0.5).timeout
