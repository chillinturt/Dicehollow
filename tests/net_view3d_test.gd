extends Node
## Three-process test (3D plan chat 14): one live game seen three ways at once, with spells.
##   server: the DM, on the 2D map. Hosts, hides an acolyte behind a wall, tells the others when to act (by chat).
##   client: a player (Brannoc the cleric) in the 3D view. Casts a spell at a goblin and a spell on a spot, watches
##     the acolyte cast out of sight in 3D, then changes to the 2D map and watches it cast again.
##   watch: the DM's table view, in 3D ("-- watch --dicehollow-watch 127.0.0.1:7785 view3dtok").
## Every window shows the player's spells. Nobody but the DM is shown anything where the unseen acolyte stands: no
## piece, no rune circle (the 2D map used to draw one), no number.
## Runs headless; in a window, a folder after the role ("-- client <folder>") also gets pictures of each view.
## Exit code 1 on failure.

const PORT := 7785
const TOKEN := "view3dtok"
var fails := 0
var passes := 0
var role := "server"
var out := ""
var b               # this window's battle screen
var told: Array = []   # what the DM has said so far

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

func heard(word: String) -> bool:
	return told.any(func(t): return str(t).contains(word))

func log_has(s: String) -> bool:
	return Session.state.get("log", []).any(func(l): return str(l).contains(s))

func of_kind(mid: String) -> Dictionary:
	for c in Session.state.combatants.values():
		if str(c.get("mid", c.get("name", ""))).to_lower().contains(mid):
			return c
	return {}

func screen(want_3d: bool) -> void:
	b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().process_frame
	b._set_view_3d(want_3d, false)
	await get_tree().process_frame

## How much is being drawn for effects right now: 3D shapes playing, or 2D effect nodes.
func playing() -> int:
	return b.stage.effects.live.size() if b.stage.is_3d() else b.stage.fx_root.get_child_count()

## The most effects seen at once over `seconds`, looking every frame.
func most_playing(seconds: float) -> int:
	var most := 0
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		most = maxi(most, playing())
		await get_tree().process_frame
	return most

func snap(name: String) -> void:
	if out == "" or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + role + "_" + name + ".png")
	print("[%s] shot %s" % [role, name])

func _ready() -> void:
	var ua: Array = Array(OS.get_cmdline_user_args())
	role = str(ua[0]) if ua.size() > 0 else "server"
	if ua.size() > 1 and not str(ua[1]).begins_with("--"):
		out = str(ua[1])
	Session.chat_received.connect(func(t): told.append(str(t)))
	if role == "server":
		await _server()
	elif role == "watch":
		await _watch()
	else:
		await _client()
	print("[%s] net_view3d_test: %d passed, %d failed" % [role, passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

func _server() -> void:
	check(Session.host("DM", "NetView3D", PORT, 26, 14) == OK, "hosting")
	Session._watch_token = TOKEN
	Session.auto_monsters = false
	for y in 14:
		Session.engine.set_cell(Vector2i(14, y), EngineBase.WALL)
	var gid := Session.add_monster("goblin", Vector2i(9, 6))
	var aid := Session.add_monster("acolyte", Vector2i(20, 6))
	Session.engine.C(gid).max_hp = 999
	Session.engine.C(gid).hp = 999
	await screen(false)
	check(not b.stage.is_3d(), "the DM is on the 2D map")
	var player := func() -> int:
		for pid in Session.players:
			if int(pid) != 1 and not Session.players[pid].get("watch", false):
				return int(pid)
		return 0
	check(await wait_for(func(): return player.call() != 0 and Session.players[player.call()].cids.size() == 1, 40.0), "the player comes in")
	check(await wait_for(func(): return Session.players.values().any(func(p): return p.get("watch", false)), 40.0), "the table view comes in")
	var pc: String = str(Session.players[player.call()].cids[0])
	Session._handle(1, {"type": "move", "cid": pc, "to": Vector2i(5, 6), "free": true})
	Session.request({"type": "dm_fog", "mode": "hard", "shared": false})
	await get_tree().create_timer(1.5).timeout
	await snap("1_start")

	# The player's two spells: the DM's 2D map plays them too.
	Session.send_chat("go:bolt")
	var seen: int = await most_playing(0.1)
	var t0 := Time.get_ticks_msec()
	while seen == 0 and Time.get_ticks_msec() - t0 < 20000:
		seen = await most_playing(0.2)
	check(seen > 0, "the DM's 2D map plays the player's spell")
	await get_tree().create_timer(2.0).timeout
	Session.send_chat("go:area")
	check(await wait_for(func(): return heard("did:area"), 30.0), "the player has cast on a spot")
	await get_tree().create_timer(1.5).timeout

	# The acolyte, out of the player's sight, casts: the DM sees its rune circle, nobody else anything.
	Session.send_chat("go:hidden")
	await get_tree().create_timer(1.0).timeout
	var lines: int = Session.state.get("log", []).size()
	Session._handle(1, {"type": "action", "cid": aid, "aid": "sp:bless", "params": {"targets": [aid]}})
	check(Session.state.get("log", []).size() > lines or log_has("Bless"), "the acolyte casts Bless out of the player's sight")
	check(await most_playing(1.5) > 0, "the DM sees the acolyte's rune circle")
	await snap("2_hidden_cast")
	await get_tree().create_timer(2.5).timeout
	Session.send_chat("go:2d")
	check(await wait_for(func(): return heard("did:2d"), 30.0), "the player changes to the 2D map")
	await get_tree().create_timer(0.5).timeout
	Session._handle(1, {"type": "action", "cid": aid, "aid": "sp:sanctuary", "params": {"targets": [aid]}})
	check(log_has("Sanctuary"), "the acolyte casts again")
	await get_tree().create_timer(4.0).timeout
	Session.send_chat("go:done")
	check(await wait_for(func(): return Session.players.size() == 1, 40.0), "the player and the table view leave")

func _client() -> void:
	await get_tree().create_timer(0.5).timeout
	var got_in := [false]
	Session.joined.connect(func(): got_in[0] = true)
	var ch: Dictionary = CharacterStore.premades()[2].duplicate(true)
	Session.join("127.0.0.1", PORT, "Player", ch)
	check(await wait_for(func(): return got_in[0], 30.0), "joined")
	await screen(true)
	check(b.stage.is_3d(), "the player is in the 3D view")
	check(await wait_for(func(): return heard("go:bolt"), 60.0), "the DM says go")
	var me: Dictionary = Session.state.combatants.values().filter(func(c): return int(c.owner) == Session.my_peer())[0]
	var gob: Dictionary = of_kind("goblin")
	var aco: Dictionary = of_kind("acolyte")
	check(not gob.is_empty() and b.stage.creature_shown(str(gob.id)), "the goblin stands in the 3D view")
	check(aco.is_empty() or not b.stage.creature_shown(str(aco.id)), "the acolyte behind the wall does not")
	await snap("1_start")
	# A spell at a creature, then a spell on a spot.
	var acts: Array = Session.engine.get_actions(me).filter(func(a): return str(a.id).begins_with("sp:") and a.get("enabled", false))
	var bolt: Array = acts.filter(func(a): return str(a.get("target", "")) == "enemy" and int(a.get("range", 0)) >= 30 and int(a.get("level", 0)) == 0)
	check(not bolt.is_empty(), "the cleric has a cantrip to throw")
	if not bolt.is_empty():
		print("[client] casts %s" % str(bolt[0].name))
		Session.request({"type": "action", "cid": str(me.id), "aid": str(bolt[0].id), "params": {"targets": [str(gob.id)]}})
		var seen: int = await most_playing(4.0)
		check(seen > 0, "the 3D view plays %s (%d effects at once)" % [str(bolt[0].name), seen])
	check(await wait_for(func(): return heard("go:area"), 30.0), "the DM says go again")
	var spot: Array = acts.filter(func(a): return str(a.get("target", "")) in ["point", "cell", "area"] and int(a.get("level", 0)) >= 1)
	if spot.is_empty():
		print("[client] no spell to put on a spot: skipped")
	else:
		print("[client] casts %s" % str(spot[0].name))
		var lines: int = Session.state.get("log", []).size()
		Session.request({"type": "action", "cid": str(me.id), "aid": str(spot[0].id), "params": {"cell": gob.pos}})
		var seen2: int = await most_playing(4.0)
		check(Session.state.get("log", []).size() > lines, "%s is cast" % str(spot[0].name))
		check(seen2 > 0, "the 3D view plays it (%d effects at once)" % seen2)
		await snap("2_area")
	Session.send_chat("did:area")
	# The unseen acolyte casts: nothing plays here, in 3D...
	check(await wait_for(func(): return heard("go:hidden"), 30.0), "the DM says the acolyte is about to cast")
	check(await most_playing(3.5) == 0, "3D: nothing is drawn when the unseen acolyte casts")
	check(not b.stage.creature_shown(str(of_kind("acolyte").get("id", ""))), "3D: it is still not shown")
	# ...nor on the 2D map.
	check(await wait_for(func(): return heard("go:2d"), 30.0), "the DM says to change views")
	b._set_view_3d(false, false)
	await get_tree().process_frame
	check(not b.stage.is_3d(), "now on the 2D map, in the same game")
	check(b.stage.creature_shown(str(gob.id)) and not b.stage.creature_shown(str(of_kind("acolyte").get("id", ""))), "2D: the goblin is shown, the acolyte is not")
	Session.send_chat("did:2d")
	check(await most_playing(3.5) == 0, "2D: no rune circle where the unseen acolyte casts")
	await snap("3_2d")
	check(await wait_for(func(): return heard("go:done"), 30.0), "the DM ends it")
	Session.leave()

func _watch() -> void:
	var got_in := [false]
	Session.joined.connect(func(): got_in[0] = true)
	check(Session.start_watch_from_args(), "the command line starts the table view")
	check(await wait_for(func(): return got_in[0], 30.0), "the DM's game lets it in")
	await screen(true)
	check(b.stage.is_3d(), "the table view is in 3D")
	check(await wait_for(func(): return heard("go:bolt") or not of_kind("goblin").is_empty(), 60.0), "it sees the game")
	var seen := 0
	var t0 := Time.get_ticks_msec()
	while seen == 0 and Time.get_ticks_msec() - t0 < 25000:
		seen = await most_playing(0.2)
	check(seen > 0, "the table view plays the player's spell in 3D")
	check(await wait_for(func(): return not of_kind("goblin").is_empty() and b.stage.creature_shown(str(of_kind("goblin").id)), 10.0), "it shows the goblin")
	await snap("1_spell")
	check(await wait_for(func(): return heard("go:hidden"), 60.0), "it hears the acolyte is about to cast")
	check(await most_playing(3.5) == 0, "the table view draws nothing when the unseen acolyte casts")
	check(not b.stage.creature_shown(str(of_kind("acolyte").get("id", ""))), "and does not show it")
	check(await wait_for(func(): return heard("go:done"), 60.0), "the DM ends it")
	Session.leave()
