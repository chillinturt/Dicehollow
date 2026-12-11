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

	print("== a party animal left behind")
	# Not told to stay: it is a party member, so the map holds its ground (and can't make much more ahead).
	Session.request({"type": "dm_load_map", "map": m})
	st = Session.state
	hero = Session.engine.all_combatants().filter(func(c): return c.kind == "pc")[0]
	Session.request({"type": "move", "cid": hero.id, "to": _open_near(st, Vector2i(3, st.h / 2)), "free": true})
	var mule: Dictionary = Hauling.buy_animal(Session.engine, hero, "mule")
	check(not mule.is_empty() and str(mule.team) == "party", "a bought mule is a party member")
	var e0: int = int(st.stream.ox) + int(st.w)
	for i in 12:
		Session.request({"type": "move", "cid": hero.id, "to": _open_near(st, Vector2i(int(st.w) - 3, hero.pos.y)), "free": true})
	check(not Session.engine.C(str(mule.id)).is_empty(), "a mule that wasn't told to wait stays on the map")
	check(int(st.stream.ox) + int(st.w) - e0 < 60, "and holds the map where it is (%d more columns)" % (int(st.stream.ox) + int(st.w) - e0))
	# Told to wait: the party walks on as far as it likes.
	Session.request({"type": "dm_load_map", "map": m})
	st = Session.state
	hero = Session.engine.all_combatants().filter(func(c): return c.kind == "pc")[0]
	for o in Session.engine.all_combatants().filter(func(c): return c.kind != "pc"):
		Session.engine.s.combatants.erase(o.id)
	Session.request({"type": "move", "cid": hero.id, "to": _open_near(st, Vector2i(3, st.h / 2)), "free": true})
	mule = Hauling.buy_animal(Session.engine, hero, "mule")
	var mid := str(mule.id)
	mule.store = {"inventory": [], "coins": {"gp": 7}}
	Session.request({"type": "stay", "cid": mid, "on": true})
	check(mule.get("stay", false) and MapStream.left_behind(Session.engine, mule), "told to wait, it counts as left behind")
	check(not MapStream.left_behind(Session.engine, hero), "a hero told nothing isn't")
	var mworld: Vector2i = mule.pos + Vector2i(int(st.stream.ox), int(st.stream.oy))
	e0 = int(st.stream.ox) + int(st.w)
	Session.state.log.clear()
	for i in 12:
		Session.request({"type": "move", "cid": hero.id, "to": _open_near(st, Vector2i(int(st.w) - 3, hero.pos.y)), "free": true})
	check(int(st.stream.ox) + int(st.w) - e0 >= 60, "the map grows on past the waiting mule (%d more columns)" % (int(st.stream.ox) + int(st.w) - e0))
	check(int(st.w) <= 60, "the size limit holds (%d)" % int(st.w))
	check(Session.engine.C(mid).is_empty(), "the mule is off the map")
	check(st.stream.get("parked", []).any(func(e): return str(e.c.id) == mid and str(e.c.team) == "party"), "and remembered with its ground")
	check(Session.state.log.any(func(l): return str(l).contains("waits behind")), "the log says it waits behind")
	var wv: Array = Session.world_map_view().get("waiting", [])
	check(wv.size() == 1 and Vector2i(int(wv[0].x), int(wv[0].y)) == mworld, "the world map shows where it waits")
	var snap2 := Session.map_snapshot()
	check(MapStream.clean(snap2.stream).get("parked", []).any(func(e): return str(e.c.id) == mid), "a saved game keeps it")
	# The oldest monsters are forgotten past the limit, the party's own never.
	var many: Array = [{"c": {"id": "zz", "team": "party", "pos": Vector2i.ZERO}, "o": [0, 0]}]
	for i in MapStream.PARK_MAX + 5:
		many.append({"c": {"id": "m%d" % i, "team": "enemy", "pos": Vector2i.ZERO}, "o": [0, 0]})
	var capped: Array = MapStream._park_cap(many)
	check(capped.size() == MapStream.PARK_MAX and str(capped[0].c.id) == "zz" and str(capped[1].c.id) == "m6", "the limit on remembered monsters never drops a waiting animal")
	for i in 16:
		if not Session.engine.C(mid).is_empty():
			break
		Session.request({"type": "move", "cid": hero.id, "to": _open_near(st, Vector2i(2, hero.pos.y)), "free": true})
	var mb: Dictionary = Session.engine.C(mid)
	check(not mb.is_empty(), "walking back, the mule is there again")
	if not mb.is_empty():
		var mnow: Vector2i = mb.pos + Vector2i(int(st.stream.ox), int(st.stream.oy))
		check(mnow == mworld, "in the same spot (%s, was %s)" % [str(mnow), str(mworld)])
		check(int(mb.store.coins.get("gp", 0)) == 7 and str(mb.summoner) == str(hero.id) and mb.get("owned", false), "with its packs, still its owner's")
		check(mb.get("stay", false), "still waiting until told to come along")
	check(Session.world_map_view().get("waiting", []).is_empty(), "and the world map no longer marks it")
	# A far journey: the waiting mule isn't carried along; one that comes along is.
	var mule2: Dictionary = Hauling.buy_animal(Session.engine, hero, "mule")
	var here: Vector2i = hero.pos + Vector2i(int(st.stream.ox), int(st.stream.oy))
	Session._stream_apply(MapStream.relocate(Session.engine, here + Vector2i(400, 0)), [], true)
	check(Session.engine.C(mid).is_empty() and st.stream.get("parked", []).any(func(e): return str(e.c.id) == mid), "a far journey leaves the waiting mule where it stands")
	check(not Session.engine.C(str(mule2.id)).is_empty() and Session.engine.cheb(mule2.pos, hero.pos) <= 13, "and takes along the one that follows")
	Session._stream_apply(MapStream.relocate(Session.engine, mworld + Vector2i(2, 0)), [], true)
	check(not Session.engine.C(mid).is_empty(), "travelling back, it is there")
	# A creature a running spell keeps can't wait that way: it fades.
	var wolf: Dictionary = CombatantFactory.summoned(Session.engine.new_id("s"), hero, "wolf")
	wolf.pos = _open_near(st, hero.pos + Vector2i(2, 2))
	wolf.conc_summon = str(hero.id) + ":conjure_animals"
	wolf.stay = true
	Session.engine.s.combatants[wolf.id] = wolf
	here = hero.pos + Vector2i(int(st.stream.ox), int(st.stream.oy))
	Session._stream_apply(MapStream.relocate(Session.engine, here + Vector2i(400, 0)), [], true)
	check(Session.engine.C(str(wolf.id)).is_empty() and not st.stream.get("parked", []).any(func(e): return str(e.c.id) == str(wolf.id)), "a conjured wolf left behind fades instead")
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
