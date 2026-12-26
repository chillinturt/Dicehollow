extends Node
## Two-process test over ENet for the live world spec (armory chat 24, WorldShare). Run one instance with "-- server" and
## another with "-- client". The host loads an Adventure in a painted world (with a square edit the players must not
## get); the player's state holds the world's spec (sent once) but none of the DM's squares; a repaint by the host or by
## a player the host shares the painter with reaches everyone as a change of the paint alone.
## Each side prints "ok" or "FAIL" per check.

const PORT := 7790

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

func _spec() -> Dictionary:
	var sp := WorldSpec.make("endless")
	var res: Array = PlacePaint.with_added(sp, {"k": "town", "q": [4000.0, 3000.0], "people": "dwarf", "size": "town", "name": "Zz Netholm", "walls": "off"})
	sp.paint = res[0]
	DetailPaint.put_object(sp, "", Vector2i(10, 10), {"k": "lamp", "bright": 30, "dim": 30, "name": "Zz Secret Lamp"})
	return sp

func _server() -> void:
	var fails := [0]
	var say := func(ok: bool, what: String) -> void:
		print("[server] %s %s" % ["ok  " if ok else "FAIL", what])
		net_bad += int(not ok)
		if not ok:
			fails[0] += 1
	Session.host("DM", "WorldShareNet", PORT, 20, 12)
	Session.auto_monsters = false
	var m := MapGenerator.generate({"terrain": "forest", "seed": 5, "w": 40, "h": 30, "adventure": true, "include_monsters": false, "endless_max": 60, "world": _spec(), "adventure_start": "town"})
	Session.request({"type": "dm_load_map", "map": m})
	await _wait(func(): return Session.players.size() > 1, 200)
	say.call(Session.players.size() > 1, "a player joined")
	await get_tree().create_timer(1.5).timeout
	say.call(Session._spec_have.size() == 1 and Session._spec_have.values()[0].has("paint") and not Session._spec_have.values()[0].has("detail"), "the host sent the player the spec once, without the squares")
	# The host repaints: only the paint goes.
	var sp := WorldSpec.clean(Session.state.stream.spec)
	sp.dials.water = 0.77
	Session.request({"type": "world_edit", "spec": sp})
	await get_tree().create_timer(1.5).timeout
	# The painter shared: the player repaints (the client asks after seeing the share).
	Session.request({"type": "dm_paint_share", "on": true})
	await get_tree().create_timer(5.0).timeout
	say.call(is_equal_approx(float(Session.state.stream.spec.dials.water), 0.41), "the shared player's repaint reached the host (water %s)" % str(Session.state.stream.spec.dials.water))
	say.call(Session.state.stream.spec.has("detail"), "…and the host's squares are still there")
	print("[server] NET WORLD SHARE DONE fails=%d" % fails[0])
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
	var came: bool = await _wait(func(): return MapStream.enabled(Session.state) and WorldSpec.on(Session.state.stream), 200)
	say.call(came, "the adventure and its world spec reached me")
	var sp: Dictionary = Session.state.get("stream", {}).get("spec", {})
	say.call(sp.has("paint") and sp.paint.get("places", {}).size() == 1, "I hold the painted place")
	say.call(not sp.has("detail") and not var_to_str(Session.state.stream).contains("Zz Secret Lamp"), "…and none of the DM's square edits")
	say.call(not Session.state.stream.has("spec_ref"), "the pointer is resolved")
	say.call(not Session.can_paint(Session.my_peer()), "I can't paint until the host shares it")
	var water: bool = await _wait(func(): return is_equal_approx(float(Session.state.stream.get("spec", {}).get("dials", {}).get("water", 0.0)), 0.77), 100)
	say.call(water, "the host's repaint reached me (water 0.77)")
	var stamp := int(Session.state.stream.spec_stamp)
	say.call(stamp == WorldSpec.stamp_of(Session.state.stream.spec, int(Session.state.stream.set.seed)), "…and my copy is the same world (stamp)")
	var shared: bool = await _wait(func(): return Session.can_paint(Session.my_peer()), 100)
	say.call(shared, "the host shared the painter")
	var mine := WorldSpec.clean(Session.state.stream.spec)
	mine.dials.water = 0.41
	Session.request({"type": "world_edit", "spec": mine})
	var back: bool = await _wait(func(): return is_equal_approx(float(Session.state.stream.spec.dials.water), 0.41), 100)
	say.call(back, "my repaint came back to me through the host")
	print("[client] NET WORLD SHARE DONE fails=%d" % fails[0])
	await get_tree().create_timer(1.0).timeout
	Session.leave()
