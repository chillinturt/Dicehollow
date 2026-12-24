extends Node
## The world map: an endless map drops ground the party walked away from (MapStream._trim), but the atlas
## (MapStream "the atlas") remembers what the party saw of it, in world coordinates, and WorldMapPanel draws it
## with the world origin, the party and the coordinates of any square.
## Run: Godot --headless --path . res://tests/world_map_test.tscn

var errors := 0

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func _ready() -> void:
	print("== the atlas remembers dropped ground")
	Session.start_offline("DM", 20, 12)
	var m := MapGenerator.generate({"terrain": "forest", "seed": 33, "w": 30, "h": 20, "endless": true, "endless_max": 60,
		"include_monsters": false, "obstacles": 0.1})
	Session.add_character(CharacterStore.premades()[0], 1)
	Session.request({"type": "dm_load_map", "map": m})
	var st: Dictionary = Session.state
	check(Fog.enabled(st), "the generated map has fog of war")
	var hero: Dictionary = Session.engine.all_combatants().filter(func(c): return c.kind == "pc")[0]
	Session.request({"type": "move", "cid": hero.id, "to": _open_near(st, Vector2i(2, st.h / 2)), "free": true})
	# A square the hero has seen now, in world coordinates, and what it is.
	var seen_local: Vector2i = hero.pos
	var seen_world: Vector2i = seen_local + Vector2i(int(st.stream.ox), int(st.stream.oy))
	var gr: PackedByteArray = st.get("ground", PackedByteArray())
	var seen_code: int = MapStream.atlas_code(st.cells[seen_local.y * st.w + seen_local.x], gr[seen_local.y * st.w + seen_local.x] if gr.size() == st.w * st.h else 0)
	var west0: int = int(st.stream.ox)
	for i in 12:
		Session.request({"type": "move", "cid": hero.id, "to": _open_near(st, Vector2i(int(st.w) - 3, hero.pos.y)), "free": true})
	check(int(st.stream.ox) - west0 >= 40, "the map has dropped its west side (%d columns)" % (int(st.stream.ox) - west0))
	check(seen_world.x < int(st.stream.ox), "the first square seen is off the map now")
	var atlas: Dictionary = st.stream.get("atlas", {})
	check(not atlas.is_empty(), "the atlas has chunks (%d)" % atlas.size())
	check(_code_at(atlas, seen_world) == seen_code, "it remembers the dropped square as it was (code %d, was %d)" % [_code_at(atlas, seen_world), seen_code])
	# Under fog of war only what the party saw is kept: the far corners of the first map were never seen.
	var unseen := 0
	var total := 0
	for k in atlas:
		var p: PackedStringArray = str(k).split(",")
		if int(p[0]) * MapStream.CHUNK + MapStream.CHUNK <= int(st.stream.ox):
			for b in atlas[k]:
				total += 1
				if b == 0:
					unseen += 1
	check(total > 0 and unseen > 0 and unseen < total, "squares never seen stay blank (%d of %d)" % [unseen, total])

	print("== sent to players on request only")
	check(not Session._player_state().get("stream", {}).has("atlas"), "players' state copies don't carry the atlas")
	check(Session.state.stream.has("atlas"), "the host's state still does")
	var got := []
	var cb := func(v): got.append(v)
	Session.world_map_arrived.connect(cb)
	Session.request_world_map()
	Session.world_map_arrived.disconnect(cb)
	check(got.size() == 1 and got[0].get("chunks", {}).size() >= atlas.size(), "the host answers its own request at once")
	var view: Dictionary = got[0] if got.size() == 1 else {}
	var raw := var_to_bytes(view)
	var packed := raw.compress(FileAccess.COMPRESSION_ZSTD)
	var back = bytes_to_var(packed.decompress(raw.size(), FileAccess.COMPRESSION_ZSTD))
	check(back is Dictionary and back.chunks.size() == view.chunks.size(), "it survives the trip over the network (%d KB raw, %d KB packed)" % [raw.size() / 1024, packed.size() / 1024])
	var here: Vector2i = hero.pos + Vector2i(int(st.stream.ox), int(st.stream.oy))
	check(view.get("chunks", {}).has(MapStream.atlas_key(floori(float(here.x) / MapStream.CHUNK), floori(float(here.y) / MapStream.CHUNK))),
		"the map in play now is in it too")

	print("== saved and loaded")
	var snap := Session.map_snapshot()
	check(snap.stream.get("atlas", {}).size() == st.stream.atlas.size(), "a saved map keeps the atlas")
	check(_code_at(MapStream.clean(snap.stream).get("atlas", {}), seen_world) == seen_code, "it survives loading")
	var js = JSON.parse_string(JSON.stringify(snap.stream))
	var from_json := MapStream.clean(js)
	check(_code_at(from_json.get("atlas", {}), seen_world) == seen_code, "and a map file (JSON) round trip (%d chunks)" % from_json.get("atlas", {}).size())
	check(MapStream.atlas_clean({"bad": PackedByteArray([1]), "1,x": [], "2,3": PackedByteArray([1, 2])}).is_empty(), "broken atlas entries are dropped")

	print("== the size cap")
	var big := {}
	for i in MapStream.ATLAS_MAX + 50:
		var b := PackedByteArray()
		b.resize(MapStream.CHUNK * MapStream.CHUNK)
		big[MapStream.atlas_key(i, 500)] = b
	var keep_atlas: Dictionary = st.stream.atlas
	st.stream.atlas = big
	MapStream.atlas_record(Session.engine)
	check(st.stream.atlas.size() == MapStream.ATLAS_MAX, "the atlas stays under %d chunks" % MapStream.ATLAS_MAX)
	check(not st.stream.atlas.has(MapStream.atlas_key(MapStream.ATLAS_MAX + 49, 500)), "the farthest chunks go first")
	st.stream.atlas = keep_atlas

	print("== towns")
	var fake := {"sites": [{"town": "Brindle", "rect": [5, 5, 4, 4]}, {"town": "Brindle", "rect": [11, 5, 4, 4]}, {"town": "Farhold", "rect": [300, 300, 4, 4]}],
		"atlas": {}}
	var ch := PackedByteArray()
	ch.resize(MapStream.CHUNK * MapStream.CHUNK)
	ch[6 * MapStream.CHUNK + 6] = 1
	fake.atlas[MapStream.atlas_key(0, 0)] = ch
	var towns := MapStream.atlas_towns(fake)
	check(towns.size() == 1 and towns[0].name == "Brindle", "only towns the party has seen are marked")
	check(towns.size() == 1 and towns[0].x == 10 and towns[0].y == 7, "at the middle of the town (%s)" % str(towns))

	print("== the window")
	var fog_v := Fog.view_for(Session.engine, 0)
	var panel := WorldMapPanel.new(func(): return fog_v, func(): return str(hero.id))
	panel.size = Vector2(800, 600)
	add_child(panel)
	await get_tree().process_frame
	await get_tree().process_frame
	check(panel._tex.size() == Session.state.stream.atlas.size(), "it draws every atlas chunk (%d)" % panel._tex.size())
	check(panel._cur_tex != null, "and the map in play")
	var me = panel.my_square()
	check(me == hero.pos + Vector2i(int(st.stream.ox), int(st.stream.oy)), "it knows where the character is in the world (%s)" % str(me))
	check(me != null and panel.info.text.contains(WorldMapPanel.coord_text(me)), "and says so: " + panel.info.text)
	check(panel._known(seen_world), "the dropped square counts as explored")
	check(not panel._known(Vector2i(-5000, -5000)), "far away doesn't")
	check(WorldMapPanel.coord_text(Vector2i(12, -30)) == "(12, -30)", "coordinates read (x, y)")
	check(WorldMapPanel.from_origin_text(Vector2i(12, -30)) == "60 ft east and 150 ft north of the origin", "and as distance from the origin")
	check(WorldMapPanel.from_origin_text(Vector2i.ZERO) == "at the origin", "the origin itself")
	check(WorldMapPanel._compass(Vector2i(0, -5)) == "north" and WorldMapPanel._compass(Vector2i(3, 3)) == "south-east", "compass directions")
	panel.centre_on(Vector2.ZERO)
	var mid: Vector2 = panel.map.size * 0.5
	check(Vector2i(panel.to_world(mid).floor()) == Vector2i.ZERO, "centred on the origin, the middle is (0, 0)")
	panel.pin = Vector2i(7, -3)
	panel._update_hover()
	check(panel.hover_lbl.text.contains("(7, -3)"), "a pin shows its coordinates: " + panel.hover_lbl.text.replace("\n", " / "))
	panel.zoom_step(1, mid)
	check(Vector2i(panel.to_world(mid).floor()) == Vector2i.ZERO, "zooming at a point keeps it under the mouse")
	panel.queue_free()

	print("\n%s: %d failure%s" % ["PASS" if errors == 0 else "FAILED", errors, "" if errors == 1 else "s"])
	get_tree().quit(1 if errors > 0 else 0)

func _code_at(atlas: Dictionary, p: Vector2i) -> int:
	var cx := floori(float(p.x) / MapStream.CHUNK)
	var cy := floori(float(p.y) / MapStream.CHUNK)
	var b = atlas.get(MapStream.atlas_key(cx, cy), null)
	if not b is PackedByteArray or b.size() != MapStream.CHUNK * MapStream.CHUNK:
		return -1
	return b[(p.y - cy * MapStream.CHUNK) * MapStream.CHUNK + p.x - cx * MapStream.CHUNK]

func _open_near(st: Dictionary, p: Vector2i) -> Vector2i:
	p = Vector2i(clampi(p.x, 0, st.w - 1), clampi(p.y, 0, st.h - 1))
	for r in 20:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var q := p + Vector2i(dx, dy)
				if q.x >= 0 and q.y >= 0 and q.x < st.w and q.y < st.h and st.cells[q.y * st.w + q.x] == EngineBase.FLOOR and Session.engine.creature_at(q).is_empty():
					return q
	return p
