extends Node
## Two-process campaign test over ENet. Run one instance with "-- server" and another with "-- client".
## The DM hosts a saved game; a player joins with a premade (which is then saved on the player's machine),
## is wounded and awarded XP and coins. The DM leaves (the game is saved) and hosts the same game again: the
## character waits on the away list, where it is awarded more XP. The player rejoins with the copy from their
## own disk and gets the character back as it was left, and the XP awarded while away reaches their file.

const PORT := 7799
const GAME := "zz net_campaign_test (delete me)"

var net_bad := 0   # checks that failed: the process exits 1

func _ready() -> void:
	var role := OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "server"
	if role == "server":
		await _server()
	else:
		await _client()
	get_tree().quit(1 if net_bad > 0 else 0)

func _wait_player() -> void:
	for i in 150:
		await get_tree().create_timer(0.1).timeout
		if Session.players.size() > 1:
			break
	await get_tree().create_timer(0.5).timeout

func _server() -> void:
	CharacterStore.delete_campaign(GAME)
	Session.host("DM", GAME, PORT, 20, 12)
	Session.open_campaign(GAME)
	await _wait_player()
	var pc := {}
	for c in Session.engine.all_combatants():
		if c.kind == "pc" and int(c.owner) != 1:
			pc = c
	if pc.is_empty():
		print("[server] NET CAMPAIGN FAIL: no player joined")
		net_bad += 1
		return
	var char_id := str(pc.char_id)
	var first_peer := int(pc.owner)
	Session.request({"type": "dm_set_hp", "cid": pc.id, "hp": 5})
	Session.request({"type": "dm_xp", "cids": [pc.id], "amount": 100})
	Session.request({"type": "dm_give", "cids": [pc.id], "coins": {"gp": 7}})
	var gp: int = int(Inventory.coins(pc).gp)
	pc.slots_used[0] = 2
	Session.request({"type": "dm_condition", "cid": pc.id, "cond": "poisoned"})
	var stood: Vector2i = pc.pos
	print("[server] session one: %s (played by %s) at 5 HP, 100 XP" % [pc.name, str(pc.get("player", ""))])
	await get_tree().create_timer(1.5).timeout
	# The session ends. Everything from here on is a new hosting of the same game.
	Session.leave()
	await get_tree().create_timer(0.7).timeout
	Session.host("DM", GAME, PORT, 20, 12)
	Session.open_campaign(GAME)
	var rows: Array = Session.roster_rows()
	var away_ok: bool = rows.size() == 1 and rows[0].away and rows[0].id == char_id and int(rows[0].hp) == 5 and str(rows[0].player) == "Alice" \
		and Session._pc_on_map(char_id).is_empty()
	print("[server] hosted again: the character waits on the away list=%s" % away_ok)
	Session.request({"type": "dm_xp", "away": [char_id], "amount": 200})
	await _wait_player()
	var back: Dictionary = Session._pc_on_map(char_id)
	var back_ok: bool = not back.is_empty() and int(back.hp) == 5 and int(back.owner) != 1 and int(back.owner) != first_peer and back.pos == stood \
		and int(back.slots_used[0]) == 2 and Session.engine.has_cond(back, "poisoned") and int(Inventory.coins(back).gp) == gp
	var sheet_ok: bool = not back.is_empty() and int(Session.sheets.get(back.id, {}).get("xp", 0)) == 300
	print("[server] the player rejoined: character as it was left=%s, XP awarded while away kept=%s" % [back_ok, sheet_ok])
	net_bad += int(not (away_ok and back_ok and sheet_ok))
	print("[server] NET CAMPAIGN ", "OK" if away_ok and back_ok and sheet_ok else "FAIL")
	await get_tree().create_timer(2.5).timeout
	Session.campaign_name = ""   # don't save the test game again on the way out
	Session.leave()
	CharacterStore.delete_campaign(GAME)

func _mine() -> Dictionary:
	for c in Session.state.get("combatants", {}).values():
		if c.kind == "pc" and int(c.owner) == Session.my_peer():
			return c
	return {}

func _client() -> void:
	await get_tree().create_timer(0.8).timeout
	Session.join("127.0.0.1", PORT, "Alice", CharacterStore.premades()[2])   # Brannoc, cleric 5
	var me := {}
	for i in 150:
		await get_tree().create_timer(0.1).timeout
		me = _mine()
		if not me.is_empty() and int(me.hp) == 5 and int(Session.sheets.get(me.id, {}).get("xp", 0)) == 100:
			break
	var sid: String = Session.sheets.get(me.get("id", ""), {}).get("id", "")
	await get_tree().create_timer(0.5).timeout
	var local: Dictionary = CharacterStore.get_character(sid)
	var kept: bool = not local.is_empty() and int(local.get("xp", 0)) == 100 and int(Inventory.coins(local).gp) >= 7
	print("[client] session one: the premade was saved on this machine with its XP and coins=%s" % kept)
	# The DM leaves; wait for the game to end here, then join the new hosting with the copy from disk.
	for i in 150:
		await get_tree().create_timer(0.1).timeout
		if Session.role == "":
			break
	var ended: bool = Session.role == ""
	await get_tree().create_timer(2.0).timeout
	Session.join("127.0.0.1", PORT, "Alice", local)
	me = {}
	for i in 150:
		await get_tree().create_timer(0.1).timeout
		me = _mine()
		if not me.is_empty():
			break
	await get_tree().create_timer(0.8).timeout
	var as_left: bool = not me.is_empty() and int(me.hp) == 5 and int(me.slots_used[0]) == 2 and Session.engine.has_cond(me, "poisoned")
	var xp_here: int = int(Session.sheets.get(me.get("id", ""), {}).get("xp", 0))
	var on_disk: Dictionary = CharacterStore.get_character(sid)
	var delivered: bool = int(on_disk.get("xp", 0)) == 300
	print("[client] session two: the first game ended=%s, character back as it was left=%s, XP in the game=%d, on this machine=%d" % [ended, as_left, xp_here, int(on_disk.get("xp", 0))])
	net_bad += int(not (kept and ended and as_left and xp_here == 300 and delivered))
	print("[client] NET CAMPAIGN ", "OK" if kept and ended and as_left and xp_here == 300 and delivered else "FAIL")
	if sid != "":
		CharacterStore.delete_character(sid)
	await get_tree().create_timer(0.5).timeout
	Session.leave()
