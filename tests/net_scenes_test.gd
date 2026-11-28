extends Node
## Two-process scenes test over ENet. Run one instance with "-- server" and another with "-- client".
## The DM keeps a hidden scene and a shown one. The player must see only the shown scene's name, be refused
## a picture of the hidden one, get pictures without monsters, receive a scene the DM puts on screen, and
## follow the party when the DM moves it to the next scene. Then the DM edits the hidden scene backstage
## (paint, monsters, rename, a generated map, light): nothing of it may reach the player, while the next live change does.

const PORT := 7798

func _ready() -> void:
	var role := OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "server"
	if role == "server":
		await _server()
	else:
		await _client()
	get_tree().quit()

func _gen(terrain: String, nm: String) -> Dictionary:
	var st := MapGenerator.defaults_for(terrain)
	st.seed = 5
	st.include_monsters = false
	var m := MapGenerator.generate(st)
	m.erase("report")
	m.name = nm
	return m

func _server() -> void:
	Session.host("DM", "ScenesNetTest", PORT, 20, 12)
	Session.state.name = "Camp"
	Session.add_monster("goblin", Vector2i(15, 6))
	Session.request({"type": "dm_scene_add", "map": _gen("forest", "Secret Lair")})
	Session.request({"type": "dm_scene_add", "map": _gen("cave", "Mine Entrance")})
	var lair: String = Session.scene_order[1]
	var mine: String = Session.scene_order[2]
	Session.request({"type": "dm_scene_set", "id": mine, "shown": true, "fog": "light"})
	for i in 100:
		await get_tree().create_timer(0.1).timeout
		if Session.players.size() > 1:
			break
	await get_tree().create_timer(1.5).timeout
	Session.request({"type": "dm_scene_show", "id": mine})
	await get_tree().create_timer(1.5).timeout
	Session.request({"type": "dm_scene_go", "id": mine})
	await get_tree().create_timer(2.5).timeout
	# Backstage: the DM works on the hidden lair while the player is in the mine. None of it may reach them.
	Session.request({"type": "dm_scene_edit", "id": lair})
	Session.request({"type": "dm_cells", "cells": [Vector2i(4, 4), Vector2i(5, 4)], "value": EngineBase.FLOOR})
	Session.request({"type": "dm_place_monster", "mid": "wolf", "at": Vector2i(4, 4)})
	Session.request({"type": "dm_cells", "cells": [Vector2i(1, 1), Vector2i(2, 1)], "value": EngineBase.WALL})
	Session.request({"type": "dm_scene_set", "id": lair, "name": "Secret Lair II"})
	Session.request({"type": "dm_load_map", "map": _gen("dungeon", "Secret Lair III")})
	Session.request({"type": "dm_light", "light": "dark"})
	await get_tree().create_timer(2.0).timeout
	Session.request({"type": "dm_scene_edit", "id": ""})
	# Back with the party: this goblin is live, so the player gets it.
	Session.request({"type": "dm_place_monster", "mid": "goblin", "at": Session.engine._free_cell_near(Vector2i(10, 6))})
	await get_tree().create_timer(2.5).timeout
	print("[server] done (lair %s kept hidden)" % lair)

func _client() -> void:
	await get_tree().create_timer(0.5).timeout
	Session.join("127.0.0.1", PORT, "Player", CharacterStore.premades()[0])
	var fails := 0
	var views: Array = []
	Session.scene_view_arrived.connect(func(v, shown): views.append({"v": v, "shown": shown}))
	# Wait for the scene list.
	var list: Array = []
	for i in 60:
		await get_tree().create_timer(0.1).timeout
		list = Session.state.get("scene_list", [])
		if list.size() >= 2:
			break
	var names: Array = list.map(func(r): return str(r.name))
	var ok_list: bool = "Camp" in names and "Mine Entrance" in names and not "Secret Lair" in names
	print("[client] scene list %s: hidden scene left out=%s" % [names, ok_list])
	fails += int(not ok_list)
	# Ask for every scene id we know of, plus a guess at the hidden one.
	var mine_id := ""
	for r in list:
		if r.name == "Mine Entrance":
			mine_id = r.id
	Session.request_scene_view(mine_id)
	Session.request_scene_view("s2")   # the hidden lair's id (the book numbers scenes s1, s2, s3)
	await get_tree().create_timer(1.0).timeout
	var got_mine := views.filter(func(e): return not e.shown and e.v.id == mine_id)
	var got_lair := views.filter(func(e): return e.v.get("name", "") == "Secret Lair")
	var ok_pic: bool = got_mine.size() == 1 and got_mine[0].v.monsters.is_empty() and int(got_mine[0].v.w) > 0
	print("[client] picture of a shown scene, without monsters=%s; hidden scene refused=%s" % [ok_pic, got_lair.is_empty()])
	fails += int(not ok_pic) + int(not got_lair.is_empty())
	# The DM puts the mine on screen, then moves the party there.
	var shown_ok := false
	var moved_ok := false
	for i in 60:
		await get_tree().create_timer(0.1).timeout
		if not shown_ok and views.any(func(e): return e.shown and e.v.id == mine_id):
			shown_ok = true
			print("[client] the DM showed a scene: arrived=true")
		if str(Session.state.get("scene", "")) == mine_id and Session.state.name == "Mine Entrance":
			var me: Array = Session.engine.all_combatants().filter(func(c): return int(c.owner) == Session.my_peer())
			var monsters: Array = Session.engine.all_combatants().filter(func(c): return c.kind == "monster")
			moved_ok = me.size() == 1 and Session.engine.in_bounds(me[0].pos) and monsters.is_empty()
			print("[client] moved to the mine with my character, the camp goblin left behind=%s" % moved_ok)
			break
	fails += int(not shown_ok) + int(not moved_ok)
	# Backstage edits of the hidden lair must not show up here; the live goblin placed afterwards must.
	var cells0: PackedByteArray = Session.state.cells.duplicate()
	var light0 := Lighting.ambient_name(Session.state)
	var leak := false
	var got_live := false
	for i in 120:
		await get_tree().create_timer(0.1).timeout
		var names2: Array = Session.state.get("scene_list", []).map(func(r): return str(r.name))
		if Session.state.name != "Mine Entrance" or Session.state.cells != cells0 or Lighting.ambient_name(Session.state) != light0 \
				or names2.any(func(n): return str(n).begins_with("Secret Lair")):
			leak = true
		var mons: Array = Session.engine.all_combatants().filter(func(c): return c.kind == "monster")
		if mons.any(func(c): return str(c.monster_id) != "goblin"):
			leak = true
		if not mons.is_empty():
			got_live = mons.size() == 1
			break
	print("[client] DM's backstage edits stayed hidden=%s; live change afterwards arrived=%s" % [not leak, got_live])
	fails += int(leak) + int(not got_live)
	print("NET SCENES DONE failed=%d" % fails)
	Session.leave()
