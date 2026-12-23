extends Node
## A stand-in Dungeon Master for the player tutorial video: hosts on 127.0.0.1:<port> (headless) and does
## what the recorder asks, one command per line in user://tut_cmd.txt:
##   setup  - a small dungeon room with goblins across it
##   combat - start combat
##   win    - drop the remaining foes, end combat, award their XP and hand out a little treasure
##   level  - grant the party a level
##   quit
## Args (after --): <port>

var done := 0

func _ready() -> void:
	var port := int(OS.get_cmdline_user_args()[0])
	if FileAccess.file_exists("user://tut_cmd.txt"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://tut_cmd.txt"))
	get_tree().create_timer(900.0).timeout.connect(func(): get_tree().quit())
	if Session.host("Morgan", "Tutorial Table", port, 18, 12, "", false) != OK:
		print("HOST failed")
		get_tree().quit(1)
		return
	Session.auto_monsters = true
	print("HOST ready")
	var t := Timer.new()
	t.wait_time = 0.3
	t.autostart = true
	t.timeout.connect(_poll)
	add_child(t)

func _poll() -> void:
	if not FileAccess.file_exists("user://tut_cmd.txt"):
		return
	var lines := FileAccess.get_file_as_string("user://tut_cmd.txt").strip_edges().split("\n", false)
	while done < lines.size():
		_do(lines[done].strip_edges())
		done += 1

func _foes() -> Array:
	return Session.state.combatants.values().filter(func(o): return o.team != "party" and not o.get("dead", false))

func _do(cmd: String) -> void:
	print("HOST cmd ", cmd)
	match cmd:
		"setup":
			Session.request({"type": "dm_theme", "theme": "stone"})
			# A room: walls round the edge, a pillar or two.
			Session.request({"type": "dm_resize", "w": 18, "h": 12})
			var walls: Array = [Vector2i(8, 3), Vector2i(8, 8), Vector2i(9, 3), Vector2i(9, 8)]
			for x in 18:
				walls.append_array([Vector2i(x, 0), Vector2i(x, 11)])
			for y in 12:
				walls.append_array([Vector2i(0, y), Vector2i(17, y)])
			Session.request({"type": "dm_cells", "value": EngineBase.WALL, "cells": walls})
			Session.request({"type": "dm_cells", "value": EngineBase.DIFFICULT, "cells": [Vector2i(11, 5), Vector2i(11, 6), Vector2i(12, 6)]})
			for i in 3:
				Session.request({"type": "dm_place_monster", "mid": "goblin", "at": [Vector2i(10, 5), Vector2i(13, 7), Vector2i(13, 3)][i]})
			# Every player's character to the west side.
			var y := 4
			for c in Session.state.combatants.values():
				if c.kind == "pc":
					Session.request({"type": "move", "cid": c.id, "free": true, "to": Vector2i(3, y)})
					y += 2
			Session.request({"type": "dm_save"})
		"combat":
			Session.request({"type": "dm_start_combat"})
		"win":
			Session.request({"type": "dm_hp", "cids": _foes().map(func(o): return o.id), "amount": -999})
			await get_tree().create_timer(1.0).timeout
			Session.request({"type": "dm_end_combat"})
			# Back on their feet for the loot and level-up part of the video.
			var pcs: Array = Session.state.combatants.values().filter(func(o): return o.kind == "pc").map(func(o): return o.id)
			Session.request({"type": "dm_hp", "cids": pcs, "amount": 50})
			Session.request({"type": "dm_advancement", "mode": "xp"})
			Session.request({"type": "dm_award_encounter"})
			Session.request({"type": "dm_give", "coins": {"gp": 25}})
			Session.request({"type": "dm_give", "id": "potion_healing", "qty": 1})
		"level":
			Session.request({"type": "dm_advancement", "mode": "milestone"})
			Session.request({"type": "dm_grant_level"})
		"quit":
			Session.leave()
			get_tree().quit()
