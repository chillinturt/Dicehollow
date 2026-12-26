extends Node
## Two-process test over ENet for the world map (MapStream "the atlas", Session.request_world_map). Run one
## instance with "-- server" and another with "-- client". The DM loads an endless map whose atlas remembers
## dropped ground; the player's state never carries the atlas, but asking for the world map brings it, with
## the towns the party has seen.
## Each side prints "ok" or "FAIL" per check.

const PORT := 7787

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
	Session.host("DM", "WorldNet", PORT, 20, 12)
	Session.auto_monsters = false
	var m := MapGenerator.generate({"terrain": "forest", "seed": 5, "w": 30, "h": 20, "endless": true, "endless_max": 60,
		"include_monsters": false, "obstacles": 0.1})
	Session.request({"type": "dm_load_map", "map": m})
	await _wait(func(): return Session.players.size() > 1, 200)
	# Ground far to the west the party once saw (and a town there), long since dropped from the map.
	var b := PackedByteArray()
	b.resize(MapStream.CHUNK * MapStream.CHUNK)
	b[0] = MapStream.atlas_code(EngineBase.WATER, 0)
	b[1] = MapStream.atlas_code(EngineBase.FLOOR, MapGenerator.G_ROAD)
	Session.state.stream.atlas = {MapStream.atlas_key(-40, 0): b}
	Session.state.stream.sites = [{"key": "t", "kind": "inn", "shop": "", "name": "The Drowned Cup", "town": "Mere", "rect": [-800, 0, 4, 4]}]
	Session.request({"type": "set_ai", "cid": Session.engine.all_combatants().filter(func(c): return c.kind == "pc")[0].id, "on": false})
	say.call(Session.state.stream.has("atlas"), "the host keeps the atlas in its state")
	await get_tree().create_timer(6.0).timeout
	print("[server] NET WORLD MAP DONE fails=%d" % fails[0])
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
	var endless: bool = await _wait(func(): return MapStream.enabled(Session.state), 200)
	say.call(endless, "the endless map reached me")
	await get_tree().create_timer(1.0).timeout
	say.call(not Session.state.get("stream", {}).has("atlas"), "its atlas didn't come with the state")
	var got := []
	Session.world_map_arrived.connect(func(v): got.append(v))
	Session.request_world_map()
	var came: bool = await _wait(func(): return not got.is_empty(), 100)
	say.call(came, "asking for the world map brings an answer")
	var v: Dictionary = got[0] if came else {}
	var ch = v.get("chunks", {}).get(MapStream.atlas_key(-40, 0), null)
	say.call(ch is PackedByteArray and ch.size() == MapStream.CHUNK * MapStream.CHUNK and ch[0] == MapStream.atlas_code(EngineBase.WATER, 0),
		"with the dropped ground far to the west")
	say.call(ch is PackedByteArray and ch.size() > 1 and ch[1] == MapStream.atlas_code(EngineBase.FLOOR, MapGenerator.G_ROAD)
		and WorldMapPanel.code_color(ch[1], "stone") != WorldMapPanel.code_color(MapStream.atlas_code(EngineBase.FLOOR, 0), "stone"),
		"and a stretch of road there, drawn in road colour")
	say.call(v.get("chunks", {}).size() > 1, "and the map in play (%d chunks)" % v.get("chunks", {}).size())
	say.call(v.get("towns", []).size() == 1 and str(v.towns[0].name) == "Mere", "and the town the party saw there")
	print("[client] NET WORLD MAP DONE fails=%d" % fails[0])
	await get_tree().create_timer(1.0).timeout
	Session.leave()
