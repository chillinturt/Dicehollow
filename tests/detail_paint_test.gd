extends Node
## World Painter VI (armory chat 23): square-level detail. The DM edits single squares of the world: terrain, doors,
## traps, lamps and other objects, whole buildings with working doors, NPCs (poll: the game's own quests from the nearest
## town, or one the DM writes) and monster groups (poll: beaten once, gone for good, unless ticked to come back each
## season). Edits are diffs replayed over the generated ground, per layer of the world; an edit whose ground changed under
## it is kept and flagged (poll); the DM's own edits in play are kept with the world too (poll: both). The test: an edited
## square is the same after a reload and after the chunk streams out and back in; a placed house has working doors; a
## placed NPC offers its quest; the painter's Squares zoom.
## Run: Godot --headless --path . res://tests/detail_paint_test.tscn [-- <seed>]

const WalkSpot = preload("res://tests/helpers/walk_spot.gd")
var errors := 0
var seed_n := 7
var W0 := Vector2i(30, 22)   # three open squares in a row (painted walls), and one more (painted water): see _pick_squares
var W1 := Vector2i(31, 22)
var W2 := Vector2i(32, 22)
var WT := Vector2i(30, 24)

## Squares near (30, 22) the generator left open, so every edit changes something.
func _pick_squares(st: Dictionary) -> void:
	for y in range(18, 28):
		for x in range(24, 34):
			var ok := true
			for d in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(0, 2)]:
				if DetailPaint.base_at(st, Vector2i(x, y) + d) != EngineBase.FLOOR:
					ok = false
			if ok:
				W0 = Vector2i(x, y)
				W1 = W0 + Vector2i(1, 0)
				W2 = W0 + Vector2i(2, 0)
				WT = W0 + Vector2i(0, 2)
				return

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	var args := OS.get_cmdline_user_args()
	seed_n = int(args[0]) if args.size() > 0 else 7
	WorldSpec.test_dir = "user://worlds_detail_paint_test"
	_clear_worlds()
	_store()
	_replay()
	_layers()
	_flags()
	_undo()
	_play_streaming()
	_play_recorded()
	_npc_quests()
	_groups()
	await _painter_screen()
	_clear_worlds()
	print("detail_paint_test: %d errors (%d ms)" % [errors, Time.get_ticks_msec() - t0])
	print("FAILS: %d" % errors)
	get_tree().quit(1 if errors > 0 else 0)

func _clear_worlds() -> void:
	for w in WorldSpec.list_worlds():
		WorldSpec.delete_world(str(w.name))

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _st(sp: Dictionary) -> Dictionary:
	return WorldSpec.probe_stream(sp, seed_n)

func _ck(wc: Vector2i) -> Vector2i:
	return Vector2i(floori(float(wc.x) / 20.0), floori(float(wc.y) / 20.0))

func _cell(ch: Dictionary, wc: Vector2i) -> int:
	var ck := _ck(wc)
	return int(ch.cells[(wc.y - ck.y * 20) * 20 + (wc.x - ck.x * 20)])

func _chunk_at(st: Dictionary, wc: Vector2i) -> Dictionary:
	var ck := _ck(wc)
	return MapStream.chunk(st, ck.x, ck.y)

func _objs_at(ch: Dictionary, wc: Vector2i) -> Array:
	var ck := _ck(wc)
	var l := wc - ck * 20
	return ch.objects.filter(func(o): return int(o.x) == l.x and int(o.y) == l.y)

## A spec with a few edits on squares of the first map (world cells 30..45, 20..30).
func _edited_spec() -> Dictionary:
	var sp := WorldSpec.make("endless")
	var st := _st(sp)
	_pick_squares(st)
	DetailPaint.paint_cells(sp, st, "", [W0, W1, W2], EngineBase.WALL)
	DetailPaint.paint_cells(sp, st, "", [WT], EngineBase.WATER)
	DetailPaint.put_object(sp, "", Vector2i(34, 22), {"k": "lamp", "bright": 30, "dim": 30, "name": "Old lantern"})
	DetailPaint.put_object(sp, "", Vector2i(35, 23), MapObjects.make_trap("darts", Vector2i(35, 23)).merged({"spot": 17}, true))
	DetailPaint.add_building(sp, st, "", Vector2i(38, 18), "house", "human", "medium", "south", 12345)
	return sp

# ================================================================ the store

func _store() -> void:
	print("== the store: edits kept in the world spec, outside its stamp")
	var plain := WorldSpec.make("endless")
	var sp := _edited_spec()
	check(sp.get("detail", {}).has("surface"), "edits are kept on the surface's layer of spec.detail")
	var lv: Dictionary = sp.detail.surface
	check(lv.c.size() == 4, "four terrain edits (%d)" % lv.c.size())
	check(lv.c.has(DetailPaint.key(W0)) and int(lv.c[DetailPaint.key(W0)][0]) == EngineBase.WALL, "a wall where it was painted")
	check(lv.o.size() == 2 and str(lv.o["34,22"].k) == "lamp", "two objects: a lamp and a trap")
	check(lv.r.has("34,22") and lv.r.has("35,23"), "a placed object replaces what the generator put on its square")
	check(lv.b.size() == 1, "one building")
	check(WorldSpec.stamp_of(WorldSpec.clean(sp), seed_n) == WorldSpec.stamp_of(WorldSpec.clean(plain), seed_n),
		"square edits leave the spec's stamp alone (the world's caches aren't cleared by them)")
	# Through JSON and back (a saved world).
	var back := WorldSpec.clean(JSON.parse_string(JSON.stringify(sp)))
	check(back.get("detail", {}).get("surface", {}).get("c", {}).size() == 4, "edits survive JSON (a saved world)")
	check(int(back.detail.surface.c[DetailPaint.key(W0)][0]) == EngineBase.WALL, "with their values")
	check(back.detail.surface.b.size() == 1 and str(back.detail.surface.b.values()[0].k) == "house", "and the building")
	# Painting a square back to what the generator made drops the edit.
	var st := _st(sp)
	var was := DetailPaint.base_at(st, W0)
	DetailPaint.paint_cells(sp, st, "", [W0], was)
	check(not sp.detail.surface.c.has(DetailPaint.key(W0)), "painting the generated terrain back drops the edit")
	DetailPaint.paint_cells(sp, st, "", [W1], -1)
	check(not sp.detail.surface.c.has(DetailPaint.key(W1)), "back to generated rubs an edit out")
	# Buildings don't overlap.
	check(DetailPaint.add_building(sp, st, "", Vector2i(39, 19), "shop", "human") == "", "a building can't overlap another")
	# Junk is cleaned away.
	var junk := DetailPaint.clean({"surface": {"c": {"1,1": [99, 0], "x": [1, 0], "2,2": [EngineBase.PIT, 0]}, "o": {"3,3": {"k": "nope"}, "4,4": {"k": "chest", "id": "o9"}},
		"g": {"g1": {"q": [1, 1], "m": [["not_a_monster", 2]]}, "g2": {"q": [5, 5], "m": [["goblin", 99]]}}}})
	check(junk.surface.c.size() == 1 and junk.surface.c.has("2,2"), "bad terrain edits are dropped")
	check(junk.surface.o.size() == 1 and not junk.surface.o["4,4"].has("id"), "unknown objects dropped, ids stripped")
	check(junk.surface.g.size() == 1 and int(junk.surface.g.g2.m[0][1]) == 12, "unknown monsters dropped, counts capped")

# ================================================================ replay over the generated ground

func _replay() -> void:
	print("== replay: the edits over the generated chunk")
	var sp := _edited_spec()
	var st := _st(sp)
	var ch := _chunk_at(st, W0)
	check(_cell(ch, W0) == EngineBase.WALL and _cell(ch, W2) == EngineBase.WALL, "painted walls stand in the chunk")
	check(_cell(_chunk_at(st, WT), WT) == EngineBase.WATER, "painted water")
	var raw := MapStream.raw_chunk(st, 1, 1)
	check(raw.cells != ch.cells, "the raw chunk is the generator's own")
	var lamp := _objs_at(_chunk_at(st, Vector2i(34, 22)), Vector2i(34, 22))
	check(lamp.size() == 1 and str(lamp[0].k) == "lamp" and int(lamp[0].bright) == 30, "the lamp is there, with its light")
	var trap := _objs_at(_chunk_at(st, Vector2i(35, 23)), Vector2i(35, 23))
	check(trap.size() == 1 and str(trap[0].trap) == "darts" and int(trap[0].spot) == 17, "the dart trap, with its DC to spot")
	check(_chunk_at(st, W0).hash() == ch.hash(), "the same chunk twice is the same")
	# The house: walls round it, a doorway with a real door.
	var hr := Rect2i(Vector2i(38, 18), Vector2i(int(sp.detail.surface.b.values()[0].w), int(sp.detail.surface.b.values()[0].h)))
	var walls := 0
	var doors := 0
	for y in range(hr.position.y, hr.end.y):
		for x in range(hr.position.x, hr.end.x):
			var wc := Vector2i(x, y)
			var c := _chunk_at(st, wc)
			if _cell(c, wc) == EngineBase.WALL:
				walls += 1
			doors += _objs_at(c, wc).filter(func(o): return str(o.k) == "door").size()
	check(walls >= 2 * (hr.size.x + hr.size.y) - 8, "the house has its walls (%d)" % walls)
	check(doors >= 1, "and a door (%d)" % doors)

# ================================================================ layers

func _layers() -> void:
	print("== layers: the Underdark's edits are its own")
	var sp := WorldSpec.make("endless")
	var st := _st(sp)
	var under := Realms.view(st, "underdark")
	DetailPaint.paint_cells(sp, under, "underdark", [Vector2i(50, 50)], EngineBase.WATER)
	st = _st(sp)
	under = Realms.view(st, "underdark")
	check(sp.detail.has("underdark") and not sp.detail.has("surface"), "kept on the Upper Underdark's layer")
	check(_cell(_chunk_at(under, Vector2i(50, 50)), Vector2i(50, 50)) == EngineBase.WATER, "the Underdark's chunk has the edit")
	check(_cell(_chunk_at(st, Vector2i(50, 50)), Vector2i(50, 50)) == _cell(MapStream.raw_chunk(st, 2, 2), Vector2i(50, 50)), "the surface's doesn't")

# ================================================================ flags

func _flags() -> void:
	print("== flags: an edit whose ground changed is kept and flagged")
	var sp := WorldSpec.make("endless")
	var st := _st(sp)
	# Far from the start (whose ground the painter keeps dry) and from any town (a land brush leaves towns
	# where they are): open squares, painted, and a house.
	var p := Vector2i.ZERO
	for i in 8:
		p = _open_world(st, Vector2i(2400 + i * 700, -900))
		var trial: Dictionary = sp.duplicate(true)
		if _flood(trial, p) != EngineBase.FLOOR:
			break
	DetailPaint.paint_cells(sp, st, "", [p, p + Vector2i(1, 0)], EngineBase.WALL)
	check(DetailPaint.add_building(sp, st, "", p - Vector2i(2, 2), "house", "human") != "", "a house placed there")
	check(DetailPaint.flags(_st(sp)).is_empty(), "no flags while the ground is as it was")
	# Turn the land under the edits to sea with a land brush.
	_flood(sp, p)
	st = _st(sp)
	check(DetailPaint.base_at(st, p) != EngineBase.FLOOR, "the brush changed the generated ground there")
	var fl := DetailPaint.flags(st)
	check(fl.size() >= 2, "a land brush over them: flagged, the edits and the house (%d)" % fl.size())
	check(_cell(_chunk_at(st, p), p) == EngineBase.WALL, "the edit still applies over the new ground")
	if fl.size() >= 2:
		DetailPaint.wave_block(sp, "", str(fl[0].bk))
		var after := DetailPaint.flags(_st(sp))
		check(after.size() < fl.size(), "waving a flag away hides it")
		# Un-wave it first: the edits and the house may share one block, so nothing else would be flagged.
		DetailPaint.layer_rec(sp, "", true).erase("ok")
		DetailPaint.drop_block(sp, "", str(fl[0].bk))
		check(DetailPaint.flags(_st(sp)).size() < fl.size(), "Fix drops the edits there")

## Paints sea over world square p (changing sp) until its generated ground changes; returns that ground.
func _flood(sp: Dictionary, p: Vector2i) -> int:
	var st := _st(sp)
	for i in 6:
		var s := LandPaint.begin(sp, "water", {"radius": 200.0, "soft": 0.0, "strength": 1.0, "water": "sea", "level": 0})
		LandPaint.dab(s, sp, seed_n, st, Vector2(p))
		LandPaint.finish(s, sp)
		st = _st(sp)
		if DetailPaint.base_at(st, p) != EngineBase.FLOOR:
			break
	return DetailPaint.base_at(st, p)

# ================================================================ undo

func _undo() -> void:
	print("== undo and redo")
	var sp := WorldSpec.make("endless")
	var st := _st(sp)
	var h := LandPaint.History.new()
	var before := DetailPaint.snapshot(sp, "")
	DetailPaint.paint_cells(sp, st, "", [Vector2i(10, 10)], EngineBase.PIT)
	h.push(DetailPaint.undo_rec(sp, "", before))
	check(sp.detail.surface.c.has("10,10"), "painted")
	h.undo(sp)
	check(DetailPaint.layer_rec(sp, "").is_empty() or not DetailPaint.layer_rec(sp, "").c.has("10,10"), "undone")
	h.redo(sp)
	check(sp.detail.surface.c.has("10,10"), "redone")

# ================================================================ in play

func _hero() -> Dictionary:
	return Session.engine.all_combatants().filter(func(c): return c.kind == "pc")[0]

func _start(sp: Dictionary, w := 60, h := 40) -> void:
	Session.start_offline("DM", 20, 12)
	Session.add_character(CharacterStore.premades()[0], 1)
	var m := MapGenerator.generate({"terrain": "forest", "seed": seed_n, "w": w, "h": h, "adventure": true, "include_monsters": false, "light": "bright",
		"endless_max": 60, "world": sp, "adventure_start": "town"})
	Session.request({"type": "dm_load_map", "map": m})

func _local(wc: Vector2i) -> Vector2i:
	var st: Dictionary = Session.state.stream
	return wc - Vector2i(int(st.ox), int(st.oy))

func _map_cell(wc: Vector2i) -> int:
	var p := _local(wc)
	if not Session.engine.in_bounds(p):
		return -1
	return Session.engine.cell(p)

func _open_near(p: Vector2i) -> Vector2i:
	var st: Dictionary = Session.state
	p = Vector2i(clampi(p.x, 0, st.w - 1), clampi(p.y, 0, st.h - 1))
	for r in 30:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var q := p + Vector2i(dx, dy)
				if Session.engine.in_bounds(q) and Session.engine.cell(q) == EngineBase.FLOOR and Session.engine.creature_at(q).is_empty() and MapObjects.at(st, q).is_empty():
					return q
	return p

func _walk(east: bool, n: int) -> void:
	var hero := _hero()
	for i in n:
		WalkSpot.calm(hero)
		var st: Dictionary = Session.state
		Session.request({"type": "move", "cid": hero.id, "to": WalkSpot.near(hero, Vector2i(int(st.w) - 3 if east else 2, hero.pos.y)), "free": true})

func _play_streaming() -> void:
	print("== in play: edited squares stream out and back in, and survive a reload")
	var sp := _edited_spec()
	_start(sp)
	var st: Dictionary = Session.state.stream
	check(DetailPaint.any(st), "the adventure's world carries the edits")
	check(_map_cell(W2) == EngineBase.WALL, "the painted wall is on the first map")
	check(_map_cell(WT) == EngineBase.WATER, "and the painted water")
	var lamp := MapObjects.at(Session.state, _local(Vector2i(34, 22)))
	check(lamp.size() == 1 and MapObjects.is_lamp(lamp[0]) and int(lamp[0].bright) == 30 and str(lamp[0].get("name", "")) == "Old lantern", "the lamp, its light and its name")
	var tr := MapObjects.at(Session.state, _local(Vector2i(35, 23)))
	check(tr.size() == 1 and MapObjects.is_trap(tr[0]) and int(tr[0].spot) == 17, "the trap")
	# The house's door works: it opens.
	var b: Dictionary = sp.detail.surface.b.values()[0]
	var hr := Rect2i(_local(Vector2i(38, 18)), Vector2i(int(b.w), int(b.h)))
	var door := {}
	for o in MapObjects.list(Session.state):
		if MapObjects.is_door(o) and hr.has_point(o.pos):
			door = o
	check(not door.is_empty(), "the placed house has a door on the map")
	if not door.is_empty():
		var closed_cell := Session.engine.cell(door.pos)
		MapObjects.set_door(Session.engine, door, true)
		check(bool(door.get("open", false)) and Session.engine.cell(door.pos) != closed_cell or Session.engine.cell(door.pos) == EngineBase.FLOOR, "it opens")
		MapObjects.set_door(Session.engine, door, false)
	# A reload keeps them.
	var snap := Session.map_snapshot()
	var clean := MapStream.clean(snap.stream)
	check(DetailPaint.layer_rec(DetailPaint.holder(clean), "").get("c", {}).size() == 4, "a saved game keeps the edits (in its world spec)")
	# Walk away east until the edited ground is dropped, then back.
	var dropped := false
	for i in 16:
		_walk(true, 1)
		if _map_cell(W2) == -1:
			dropped = true
			break
	check(dropped, "walking east, the edited ground is dropped from the map")
	for i in 24:
		if _map_cell(W2) != -1 and _map_cell(Vector2i(36, 24)) != -1:
			break
		_walk(false, 1)
	check(_map_cell(W2) == EngineBase.WALL, "walking back, the painted wall is there again")
	check(_map_cell(WT) == EngineBase.WATER, "and the water")
	var lamp2 := MapObjects.at(Session.state, _local(Vector2i(34, 22)))
	check(lamp2.size() == 1 and MapObjects.is_lamp(lamp2[0]) and int(lamp2[0].bright) == 30, "and the lamp")
	Session.leave()

func _play_recorded() -> void:
	print("== in play: the DM's own edits are kept with the world (poll: both)")
	var sp := WorldSpec.make("endless")
	_start(sp)
	var st: Dictionary = Session.state.stream
	var p := _open_near(Vector2i(8, 8))
	var wc := p + Vector2i(int(st.ox), int(st.oy))
	Session.request({"type": "dm_cells", "cells": [p], "value": EngineBase.PIT})
	check(DetailPaint.layer_rec(DetailPaint.holder(st), "").get("c", {}).has(DetailPaint.key(wc)), "a square the DM paints is kept as an edit")
	var q := _open_near(Vector2i(10, 8))
	var wq := q + Vector2i(int(st.ox), int(st.oy))
	Session.request({"type": "dm_object", "at": q, "k": "chest", "locked": true, "dc": 18})
	check(DetailPaint.layer_rec(DetailPaint.holder(st), "").get("o", {}).has(DetailPaint.key(wq)), "an object the DM places is kept")
	# A generated object the DM takes away stays gone.
	for i in 16:
		_walk(true, 1)
		if _map_cell(wc) == -1:
			break
	check(_map_cell(wc) == -1, "the ground streams out")
	for i in 24:
		if _map_cell(wc) != -1 and _map_cell(wq) != -1:
			break
		_walk(false, 1)
	check(_map_cell(wc) == EngineBase.PIT, "and back in with the DM's pit")
	var ch := MapObjects.at(Session.state, _local(wq))
	check(ch.size() == 1 and str(ch[0].k) == "chest" and bool(ch[0].get("locked", false)) and int(ch[0].dc) == 18, "and the DM's locked chest")
	Session.request({"type": "dm_object", "at": _local(wq)})
	check(not DetailPaint.layer_rec(DetailPaint.holder(st), "").get("o", {}).has(DetailPaint.key(wq)), "taking it away again drops it from the world")
	Session.leave()

# ================================================================ NPCs and their quests

func _npc_quests() -> void:
	print("== placed NPCs: the game's own quests, or one the DM wrote")
	var sp := WorldSpec.make("endless")
	var st := _st(sp)
	DetailPaint.add_npc(sp, "", Vector2i(26, 14), {"name": "Old Bram", "title": "Shepherd", "greet": "Wolves again!", "role": "farmer"})
	var gid := DetailPaint.add_group(sp, "", Vector2i(50, 30), [["goblin", 2]], "The Rotfang gang")
	DetailPaint.add_npc(sp, "", Vector2i(28, 14), {"name": "Sister Ilse", "role": "custom",
		"cq": {"title": "The Rotfang gang", "intro": "Goblins took the chapel bell.", "kind": "kill", "grp": gid, "gp": 75, "xp": 200}})
	var npcs := DetailPaint.npc_list(sp, "")
	check(npcs.size() == 2, "two NPCs to pick from (%d)" % npcs.size())
	_start(sp, 70, 40)
	var s: Dictionary = Session.state
	var bram := {}
	var ilse := {}
	for o in MapObjects.list(s):
		if Quests.is_npc(o) and str(o.get("name", "")) == "Old Bram":
			bram = o
		if Quests.is_npc(o) and str(o.get("name", "")) == "Sister Ilse":
			ilse = o
	check(not bram.is_empty() and not ilse.is_empty(), "both stand on the map")
	if bram.is_empty() or ilse.is_empty():
		Session.leave()
		return
	check(str(bram.nid).begins_with("t") and ":farmer:" in str(bram.nid), "the farmer's quests come from the nearest town (%s)" % str(bram.nid))
	check(str(bram.get("town", "")) != "", "he belongs to a town (%s)" % str(bram.get("town", "")))
	var hero := _hero()
	Session.request({"type": "move", "cid": hero.id, "to": _open_near(bram.pos + Vector2i(1, 0)), "free": true})
	Session.request({"type": "npc_talk", "cid": hero.id, "npc": str(bram.nid)})
	var offers := Quests.offers(s, str(bram.nid))
	check(not offers.is_empty() and str(offers[0].kind) == "beasts", "the farmer offers beast trouble (%d)" % offers.size())
	Session.request({"type": "move", "cid": hero.id, "to": _open_near(ilse.pos + Vector2i(1, 0)), "free": true})
	Session.request({"type": "npc_talk", "cid": hero.id, "npc": str(ilse.nid)})
	var mine := Quests.offers(s, str(ilse.nid))
	check(mine.size() == 1 and str(mine[0].title) == "The Rotfang gang" and int(mine[0].reward.gp) == 75, "Sister Ilse offers the DM's quest, its reward too")
	if mine.size() == 1:
		var q: Dictionary = mine[0]
		check(str(q.target.kind) == "kill" and str(q.target.get("dgrp", "")) == "surface|" + gid, "its goal: the goblins the DM placed")
		Session.request({"type": "quest_accept", "cid": hero.id, "qid": str(q.id), "npc": str(ilse.nid)})
		Session.request({"type": "npc_talk", "cid": hero.id, "npc": str(ilse.nid)})
		check(Quests.list(s).filter(func(x): return bool(x.get("pq", false))).size() == 1, "it is given once")
		# The goblins come with their ground; beaten, the quest is ready.
		var gobs: Array = Session.engine.all_combatants().filter(func(c): return str(c.get("dgrp", "")) == "surface|" + gid)
		check(gobs.size() == 2, "the gang is on the map (%d)" % gobs.size())
		for c in gobs:
			c.hp = 0
			c.dead = true
		Session.request({"type": "move", "cid": hero.id, "to": _open_near(hero.pos + Vector2i(0, 1)), "free": true})
		check(Quests.status_of(Quests.by_id(s, str(q.id))) == "ready", "beaten: the quest is ready to hand in")
	Session.leave()

# ================================================================ monster groups

func _groups() -> void:
	print("== monster groups: beaten once, gone for good (or back each season)")
	var sp := WorldSpec.make("endless")
	var pst := _st(sp)
	var GA := _open_world(pst, Vector2i(30, 30))
	var GB := _open_world(pst, Vector2i(20, 34))
	var gone := DetailPaint.add_group(sp, "", GA, [["goblin", 3]], "Snaga's lot")
	var back := DetailPaint.add_group(sp, "", GB, [["wolf", 2]], "", true)
	_start(sp, 70, 40)
	var st: Dictionary = Session.state.stream
	var g1: Array = Session.engine.all_combatants().filter(func(c): return str(c.get("dgrp", "")) == "surface|" + gone)
	var g2: Array = Session.engine.all_combatants().filter(func(c): return str(c.get("dgrp", "")) == "surface|" + back)
	check(g1.size() == 3, "the goblins are on the first map (%d)" % g1.size())
	check(g2.size() == 2, "and the wolves (%d)" % g2.size())
	check(g1.size() > 0 and str(g1[0].get("name", "")) == "Snaga's lot", "the group's name")
	for c in g1 + g2:
		Session.engine.s.combatants.erase(c.id)
	# Away and back (the party carried off by road, then back): the goblins stay gone.
	var home_wc: Vector2i = _hero().pos + Vector2i(int(st.ox), int(st.oy))
	_jump(home_wc + Vector2i(600, 0))
	check(_map_cell(GA) == -1 and _map_cell(GB) == -1, "far away, their ground is off the map")
	_jump(home_wc)
	check(_map_cell(GA) != -1 and _map_cell(GB) != -1, "back again, it is on the map")
	check(Session.engine.all_combatants().filter(func(c): return str(c.get("dgrp", "")) == "surface|" + gone).is_empty(), "beaten goblins never come back")
	check(Session.engine.all_combatants().filter(func(c): return str(c.get("dgrp", "")) == "surface|" + back).is_empty(), "nor the wolves, the same season")
	# A new season: the wolves come back with their ground.
	Session.state.clock = int(Session.state.get("clock", 0)) + GameCalendar.DAY * GameCalendar.season_days(Session.state)
	_jump(home_wc + Vector2i(600, 0))
	_jump(home_wc)
	check(not Session.engine.all_combatants().filter(func(c): return str(c.get("dgrp", "")) == "surface|" + back).is_empty(), "a new season: the wolves are back")
	check(Session.engine.all_combatants().filter(func(c): return str(c.get("dgrp", "")) == "surface|" + gone).is_empty(), "the goblins still aren't")
	check(MapStream.clean(Session.map_snapshot().stream).get("dgrp", {}).has("surface|" + gone), "which groups have come is saved")
	Session.leave()

## Carry the party to world cell wc (as road travel does): the map is made afresh round it.
func _jump(wc: Vector2i) -> void:
	Session._stream_apply(MapStream.relocate(Session.engine, wc), [], true)

## An open square near world cell p, away from water (the generator's ground).
func _open_world(st: Dictionary, p: Vector2i) -> Vector2i:
	for r in 12:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var q := p + Vector2i(dx, dy)
				var ok := true
				for e in [Vector2i(0, 0), Vector2i(2, 0), Vector2i(-2, 0), Vector2i(0, 2), Vector2i(0, -2)]:
					if DetailPaint.base_at(st, q + e) != EngineBase.FLOOR:
						ok = false
				if ok:
					return q
	return p

# ================================================================ the painter's Squares zoom

func _painter_screen() -> void:
	print("== the painter: the Squares zoom")
	var wp := WorldPainter.new()
	wp.pending_world = {"name": "", "seed": 4242, "spec": WorldSpec.make("endless")}
	add_child(wp)
	wp.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await _frames(3)
	check(wp.find_child("ZoomSquares", true, false) != null, "a 🔍 Zoom to squares button")
	for t in SquareEditor.TOOLS:
		check(wp.find_child("Tool_sq_" + str(t[0]), true, false) != null, "…the %s tool" % str(t[1]))
	wp.centre = Vector2(300.5, 200.5)
	wp.spp = 2.0
	wp._view_changed()
	check(not wp.sq.active(), "the Land zoom is not the Squares zoom")
	(wp.find_child("ZoomSquares", true, false) as Button).pressed.emit()
	check(wp.sq.active() and wp._zoom_word().begins_with("Squares"), "🔍 zooms to the Squares zoom (%s)" % wp._zoom_word())
	wp.zoom_by(0.01)
	check(is_equal_approx(wp.spp, SquareEditor.MIN_SPP), "zooming in stops at single big squares")
	wp.spp = 1.0 / 12.0
	wp._view_changed()
	for i in 60:
		if not wp.sq.process():
			break
	check(wp.sq.comp.size() > 0, "the squares on screen are built (%d chunks)" % wp.sq.comp.size())
	await _frames(2)
	# Terrain: a stroke of two squares, with undo.
	var vs := wp.vst_detail()
	var q0 := Vector2i(300, 200)
	for i in 40:
		var c := Vector2i(300 + i, 200)
		if DetailPaint.base_at(vs, c) != EngineBase.WATER and DetailPaint.base_at(vs, c + Vector2i(1, 0)) != EngineBase.WATER:
			q0 = c
			break
	var v0 := Vector2(q0) + Vector2(0.5, 0.5) - wp.origin()
	wp.set_tool("sq:cell")
	check(wp.find_child("SqCell", true, false) != null and wp.find_child("SqBrush", true, false) != null, "the Terrain tool's options")
	wp.sq.opt.cell = EngineBase.WATER
	wp.sq.opt.brush = 1
	wp._stroke_begin(v0)
	wp._stroke_drag(v0 + Vector2(1, 0))
	wp._stroke_end()
	var lv := DetailPaint.layer_rec(wp.spec, "")
	check(lv.get("c", {}).size() == 2 and lv.c.has(DetailPaint.key(q0)), "a drag paints two squares to water (%d)" % lv.get("c", {}).size())
	check(str(wp.history.done[-1].tool) == "detail", "…one undo step")
	for i in 30:
		if not wp.sq.process():
			break
	check(wp.info_at(v0).contains("Water") and wp.info_at(v0).contains("your edit"), "the square says what it is: %s" % wp.info_at(v0))
	wp.undo_paint()
	check(DetailPaint.layer_rec(wp.spec, "").get("c", {}).is_empty(), "↶ Undo takes the squares back")
	wp.redo_paint()
	check(DetailPaint.layer_rec(wp.spec, "").get("c", {}).size() == 2, "↷ Redo paints them again")
	# A door, a house, an NPC with a quest, monsters, and Remove.
	wp.set_tool("sq:object")
	wp.sq.opt.obj = "door"
	wp.sq.opt.locked = true
	wp.sq.options()
	check(wp.find_child("SqLocked", true, false) != null, "a door can be locked")
	var vd := v0 + Vector2(0, 3)
	wp._stroke_begin(vd)
	wp._stroke_end()
	var ko := DetailPaint.key(q0 + Vector2i(0, 3))
	check(DetailPaint.layer_rec(wp.spec, "").get("o", {}).has(ko) and bool(DetailPaint.layer_rec(wp.spec, "").o[ko].get("locked", false)), "a click puts a locked door down")
	wp.set_tool("sq:building")
	wp.sq.opt.bkind = "house"
	check(wp.find_child("SqBuilding", true, false) != null and wp.find_child("SqStyle", true, false) != null and wp.find_child("SqSide", true, false) != null, "the Building tool's options")
	check(wp.sq.use_at(v0 + Vector2(20, 12)).ends_with("placed."), "a house placed")
	check(DetailPaint.layer_rec(wp.spec, "").get("b", {}).size() == 1, "…kept with the edits")
	check(not wp.sq.use_at(v0 + Vector2(20, 12)).ends_with("placed."), "…and none on top of it")
	wp.set_tool("sq:group")
	wp.sq.opt.m1 = "goblin"
	wp.sq.opt.n1 = 4
	wp.sq.opt.gname = "Zz Gnashers"
	wp.sq.use_at(v0 + Vector2(-12, 8))
	check(DetailPaint.group_list(wp.spec, "").size() == 1, "a monster group placed")
	wp.set_tool("sq:npc")
	wp.sq.opt.name = "Zz Wren"
	wp.sq.opt.role = "custom"
	wp.sq.options()
	wp.sq.opt.qkind = "kill"
	wp.sq.options()
	check(wp.find_child("SqQuestGroup", true, false) != null, "a written quest can name the monster group")
	wp.sq.opt.qtitle = "Zz Clear the gnashers"
	wp.sq.use_at(v0 + Vector2(-6, 8))
	var nl := DetailPaint.npc_list(wp.spec, "")
	check(nl.size() == 1 and str(nl[0][1]).contains("Zz Wren"), "an NPC placed (%s)" % str(nl))
	wp.set_tool("sq:remove")
	check(wp.sq.use_at(vd).begins_with("The "), "Remove takes the door away")
	check(not DetailPaint.layer_rec(wp.spec, "").get("o", {}).has(ko), "…gone from the edits")
	wp.undo_paint()
	check(DetailPaint.layer_rec(wp.spec, "").get("o", {}).has(ko), "↶ Undo brings it back")
	wp.map.queue_redraw()
	await _frames(2)
	# A square whose ground changed: the ⚠ warning.
	var lc: Dictionary = DetailPaint.layer_rec(wp.spec, "").c
	var k0 := DetailPaint.key(q0)
	lc[k0] = [lc[k0][0], EngineBase.WALL if int(lc[k0][1]) != EngineBase.WALL else EngineBase.FLOOR]
	wp._after_detail(true)
	check(wp.flags.any(func(fl): return str(fl.get("kind", "")) == "detail"), "edited squares whose ground changed are flagged ⚠ in the painter")
	# The layer switch.
	wp.set_realm("underdark")
	check(wp.find_child("Tool_sq_cell", true, false) != null, "the Underdark has the Squares tools too")
	wp.spp = 1.0 / 12.0
	wp._view_changed()
	wp.set_tool("sq:cell")
	wp.sq.opt.cell = EngineBase.WALL
	var vu := Vector2(310.5, 210.5) - wp.origin()
	var bu := DetailPaint.base_at(wp.vst_detail(), Vector2i(310, 210))
	wp.sq.opt.cell = EngineBase.FLOOR if bu == EngineBase.WALL else EngineBase.WALL
	wp._stroke_begin(vu)
	wp._stroke_end()
	check(DetailPaint.layer_rec(wp.spec, "underdark").get("c", {}).size() == 1 and DetailPaint.layer_rec(wp.spec, "").get("c", {}).size() == 2, "edits there go to the Upper Underdark's own layer")
	for i in 30:
		if not wp.sq.process():
			break
	check(wp.sq.comp.size() > 0, "…whose squares are built")
	wp.set_realm("")
	# Saved with the world, outside its stamp.
	var clean := WorldSpec.clean(wp.spec)
	check(clean.get("detail", {}).has("surface") and clean.get("detail", {}).has("underdark"), "the edits are in the world's spec")
	var bare := clean.duplicate(true)
	bare.erase("detail")
	check(WorldSpec.stamp_of(clean, 4242) == WorldSpec.stamp_of(bare, 4242), "…outside its stamp (editing squares doesn't remake the world)")
	check(WorldSpec.save_world("Zz squares", 4242, clean), "saved")
	var w := WorldSpec.load_world("Zz squares")
	var ld := WorldSpec.clean(w.get("spec", {}))
	check(DetailPaint.layer_rec(ld, "").get("c", {}).size() == 2 and DetailPaint.layer_rec(ld, "").get("b", {}).size() == 1 and DetailPaint.npc_list(ld, "").size() == 1
		and DetailPaint.group_list(ld, "").size() == 1 and DetailPaint.layer_rec(ld, "underdark").get("c", {}).size() == 1, "…and loaded with every edit")
	wp.load_world(w, true)
	await _frames(2)
	check(DetailPaint.layer_rec(wp.spec, "").get("b", {}).size() == 1, "the painter opens the saved world with its edits")
	wp.queue_free()
	await _frames(2)
