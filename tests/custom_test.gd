extends Node
## Custom monsters and map backgrounds.

func _fail(t: String) -> void:
	print("FAIL ", t)
	get_tree().quit(1)

func _ready() -> void:
	Session.start_offline("Tester", 24, 16)
	var b = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().process_frame
	# Editor: build a monster through the real save path.
	var ed = MonsterEditor.new({})
	b.ui.add_child(ed)
	await get_tree().process_frame
	ed.d.name = "Test Gribbler"
	ed.d.hp = 33
	ed.attacks[0].damage[0].dice = "2d6+3"
	ed.multi_count = 2
	ed._save()
	var found = ""
	for id in Data.custom_monsters:
		if Data.custom_monsters[id].name == "Test Gribbler":
			found = id
	if found == "":
		return _fail("custom monster not registered")
	var cid = Session.add_monster(found, Vector2i(5, 5))
	var c = Session.engine.C(cid)
	if c.max_hp != 33 or c.attacks.size() != 1 or c.mactions.size() != 1:
		return _fail("combatant stats wrong: %s" % str(c.mactions))
	# Snapshot carries the definition.
	var snap = Session.map_snapshot()
	if not snap.custom_monsters.has(found):
		return _fail("snapshot missing custom monster")
	CharacterStore.delete_custom_monster(found)
	if Data.monsters.has(found):
		return _fail("delete failed")
	Session.request({"type": "dm_load_map", "map": snap})
	if not Data.monsters.has(found):
		return _fail("map load did not restore custom monster")
	CharacterStore.delete_custom_monster(found)
	# Editing a built-in template copies it.
	var ed2 = MonsterEditor.new(b._editor_template("goblin"))
	if ed2.editing_id != "" or ed2.attacks.is_empty():
		return _fail("template copy")
	# Background.
	var img = Image.create(200, 100, false, Image.FORMAT_RGB8)
	img.fill(Color.RED)
	var p = OS.get_temp_dir().path_join("bgtest.png")
	img.save_png(p)
	var key = CharacterStore.import_background(p)
	if key == "":
		return _fail("import_background")
	Session.request({"type": "dm_background", "key": key, "fit": true})
	if Session.state.bg != key or Session.state.h != 12:
		return _fail("background/fit: %s h=%d" % [Session.state.get("bg"), Session.state.h])
	await get_tree().process_frame
	b.stage.map_view.queue_redraw()
	await get_tree().process_frame
	# Image on top: the terrain is hidden but still the rules, and the choice is saved with the map.
	Session.request({"type": "dm_cells", "cells": [Vector2i(2, 2)], "value": EngineBase.WALL})
	Session.request({"type": "dm_bg_layer", "on": true})
	if not Session.state.get("bg_top", false) or not b.bg_top_chk.button_pressed:
		return _fail("bg_top not set / checkbox out of step")
	b.stage.map_view.terrain_hint = true
	b.stage.map_view.queue_redraw()
	await get_tree().process_frame
	if Session.engine.cell(Vector2i(2, 2)) != EngineBase.WALL:
		return _fail("hidden wall no longer blocks")
	var snap2: Dictionary = Session.map_snapshot()
	if not snap2.get("bg_top", false):
		return _fail("bg_top missing from map snapshot")
	Session.request({"type": "dm_bg_layer", "on": false})
	snap2.erase("bg_top")
	Session.request({"type": "dm_load_map", "map": snap2})
	if Session.state.get("bg_top", true):
		return _fail("old maps without bg_top should draw terrain on top")
	snap2.bg_top = true
	Session.request({"type": "dm_load_map", "map": snap2})
	if not Session.state.get("bg_top", false) or Session.state.bg != key:
		return _fail("bg_top/bg not restored by map load")
	# Lined up (BgAlign; bg_align_test has the rest): the placement and grid look go with the map.
	Session.request({"type": "dm_bg_rect", "rect": [-0.5, 0.25, 20.0, 10.0]})
	Session.request({"type": "dm_grid_style", "style": {"show": false}})
	var snap3: Dictionary = Session.map_snapshot()
	Session.request({"type": "dm_load_map", "map": snap2})
	if Session.state.has("bg_rect") or Session.state.has("grid_style"):
		return _fail("a map saved without a placement should stretch the picture")
	Session.request({"type": "dm_load_map", "map": snap3})
	if Session.state.get("bg_rect", []) != [-0.5, 0.25, 20.0, 10.0] or Session.state.get("grid_style", {}).get("show", true):
		return _fail("placement / grid style not restored by map load: %s" % str(Session.state.get("bg_rect")))
	await get_tree().process_frame
	Session.request({"type": "dm_background", "key": ""})
	CharacterStore.delete_bg(CharacterStore.bg_original_of(key))
	print("PASS custom_test")
	get_tree().quit(0)
