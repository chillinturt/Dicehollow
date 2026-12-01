extends Node
## Endless maps keep monsters left behind: when the map drops the ground a monster stands on (to stay under
## its size limit), the monster is stored off the map (MapStream._park) and comes back, in the same spot,
## when the party returns there. Before this, any living monster on the far side stopped the map growing.
## Run: Godot --headless --path . res://tests/park_test.tscn

var errors := 0

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func _ready() -> void:
	print("== monsters left behind on an endless map")
	Session.start_offline("DM", 20, 12)
	var m := MapGenerator.generate({"terrain": "forest", "seed": 21, "w": 30, "h": 20, "endless": true, "endless_max": 60,
		"include_monsters": false, "obstacles": 0.1})
	Session.add_character(CharacterStore.premades()[0], 1)
	Session.request({"type": "dm_load_map", "map": m})
	var st: Dictionary = Session.state
	var hero: Dictionary = Session.engine.all_combatants().filter(func(c): return c.kind == "pc")[0]
	Session.request({"type": "move", "cid": hero.id, "to": _open_near(st, Vector2i(2, st.h / 2)), "free": true})
	var gid := Session.add_monster("goblin", _open_near(st, Vector2i(1, 4)))
	var gob: Dictionary = Session.engine.C(gid)
	var world: Vector2i = gob.pos + Vector2i(int(st.stream.ox), int(st.stream.oy))
	var east0: int = int(st.stream.ox) + int(st.w)
	# Walk east well past the size limit.
	for i in 12:
		Session.request({"type": "move", "cid": hero.id, "to": _open_near(st, Vector2i(int(st.w) - 3, hero.pos.y)), "free": true})
	var east1: int = int(st.stream.ox) + int(st.w)
	check(int(st.w) <= 60, "the size limit holds (%d)" % int(st.w))
	check(east1 - east0 >= 60, "the map keeps growing east past the goblin left behind (%d more columns)" % (east1 - east0))
	check(Session.engine.C(gid).is_empty(), "the goblin is no longer on the map")
	var parked: Array = st.stream.get("parked", [])
	check(parked.any(func(e): return str(e.c.id) == gid), "it is remembered off the map")
	check(not Session._player_state().get("stream", {}).has("parked"), "players aren't sent the monsters kept off the map")
	# New monsters don't reuse its id or its name.
	Session._bump_next_id()
	check(int(str(gid).substr(1)) < int(st.next_id), "ids stay ahead of the remembered goblin")
	# Saved and loaded: still remembered.
	var snap := Session.map_snapshot()
	check(snap.stream.get("parked", []).size() == parked.size(), "a saved map keeps the monsters off it")
	check(MapStream.clean(snap.stream).get("parked", []).size() == parked.size(), "and they survive loading")
	# Walk back west until its ground comes back.
	for i in 16:
		if not Session.engine.C(gid).is_empty():
			break
		Session.request({"type": "move", "cid": hero.id, "to": _open_near(st, Vector2i(2, hero.pos.y)), "free": true})
	var back: Dictionary = Session.engine.C(gid)
	check(not back.is_empty(), "walking back, the goblin is there again")
	if not back.is_empty():
		var now: Vector2i = back.pos + Vector2i(int(st.stream.ox), int(st.stream.oy))
		check(Session.engine.cheb(now, world) <= 4, "in the same spot (%s, was %s)" % [str(now), str(world)])
		check(int(back.hp) == int(gob.hp) and str(back.name) == str(gob.name), "the same goblin (hp %d)" % int(back.hp))
	check(not st.stream.get("parked", []).any(func(e): return str(e.c.id) == gid), "and no longer kept off the map")

	print("== what still holds the map in place")
	# A party member left on the far side still stops the map dropping that ground.
	Session.request({"type": "dm_load_map", "map": m})
	st = Session.state
	var pcs: Array = Session.engine.all_combatants().filter(func(c): return c.kind == "pc")
	hero = pcs[0]
	var guard := Session.add_monster("goblin", _open_near(st, Vector2i(1, 8)))
	var g2: Dictionary = Session.engine.C(guard)
	# A quest that names this goblin by id keeps it on the map (or the quest would count it beaten).
	st.quests = [{"id": "q1", "title": "Get him", "kind": "custom", "status": "active", "target": {"cids": [guard]}}]
	for i in 12:
		Session.request({"type": "move", "cid": hero.id, "to": _open_near(st, Vector2i(int(st.w) - 3, hero.pos.y)), "free": true})
	check(not Session.engine.C(guard).is_empty() and g2.pos.x >= 0, "a goblin a quest names stays on the map (blocks the trim)")
	check(int(st.w) <= 60, "and the size limit still holds (%d)" % int(st.w))
	st.quests = []
	Session.leave()
	print("park_test: %d failure(s)" % errors)
	get_tree().quit(1 if errors > 0 else 0)

func _open_near(st: Dictionary, p: Vector2i) -> Vector2i:
	p = Vector2i(clampi(p.x, 0, st.w - 1), clampi(p.y, 0, st.h - 1))
	for r in 20:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var q := p + Vector2i(dx, dy)
				if q.x >= 0 and q.y >= 0 and q.x < st.w and q.y < st.h and st.cells[q.y * st.w + q.x] == EngineBase.FLOOR and Session.engine.creature_at(q).is_empty():
					return q
	return p
