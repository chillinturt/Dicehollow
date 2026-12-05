extends Node
## Headless checks for polish chat 1, one verb per object: MapObjects.verbs_at (the main verb a click does and the
## right-click list), the locked prompt (disarm first, pick, force, smash, with odds), the loot window (opening into
## the chest's store, Take all, leftovers staying), bodies searched into a loot pile, Pick up as Wield or Pack, a
## picked door opening, walking up to a thing outside a fight (and not in one), and the hotbar filter.
## Run: Godot --headless --path . res://tests/interact_test.tscn   (exit code 1 on failure)

var fails := 0
var passes := 0

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)

func eng() -> CombatEngine:
	return Session.engine

func st() -> Dictionary:
	return Session.state

func fresh(cls := "rogue", sub := "thief") -> Dictionary:
	Session.start_offline("DM", 30, 16)
	Session.auto_monsters = false
	var ch = Rules.new_character()
	ch.merge({"name": "Pell", "race": "human", "background": "criminal", "base_scores": {"str": 12, "dex": 16, "con": 12, "int": 12, "wis": 12, "cha": 10},
		"classes": [{"id": cls, "level": 3, "subclass": sub}], "skills": ["stealth", "perception", "acrobatics", "athletics"],
		"equipment": {"armor": "", "shield": false, "weapons": ["shortsword"]}}, true)
	var pid := Session.add_character(ch, 1, Vector2i(5, 5))
	var c: Dictionary = eng().C(pid)
	if not Inventory.has_item(c, "thieves_tools"):
		Inventory.add(c, "thieves_tools", 1)
	return c

func chest(at: Vector2i, locked := false, dc := 15, loot := {"gp": 30, "items": ["dagger"]}) -> Dictionary:
	var o := MapObjects.place(eng(), MapObjects.make("chest", at, EngineBase.FLOOR, {"locked": locked, "dc": dc, "loot": loot.duplicate(true)}))
	return o

func use(c: Dictionary, aid: String, at: Vector2i, walk := true, peer := 1) -> void:
	Session._handle(peer, {"type": "use_object", "cid": c.id, "aid": aid, "at": at, "walk": walk, "window": true})

func gp(c: Dictionary) -> int:
	return int(Inventory.coins(c).get("gp", 0))

func _ready() -> void:
	_hotbar()
	_open_and_take()
	_locked()
	_doors()
	_bodies()
	_pick_up()
	_walking()
	_in_a_fight()
	await _ui()
	print("INTERACT DONE passed=%d failed=%d" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

func _hotbar() -> void:
	print("== hotbar filter")
	var c := fresh()
	chest(Vector2i(6, 5))
	var acts: Array = eng().get_actions(c)
	var open: Array = acts.filter(func(a): return str(a.id) == "obj_open")
	check(not open.is_empty() and MapObjects.is_map_verb(open[0]), "Open / Loot is a map verb (leaves the hotbar)")
	check(not acts.filter(func(a): return str(a.get("cat", "")) == "attack").any(func(a): return MapObjects.is_map_verb(a)), "no weapon attack is filtered off the bar")
	check(MapObjects.is_map_verb({"id": "fh:obj_picklock", "fast_hands": "obj_picklock"}), "a Fast Hands copy counts as its base verb")
	check(not MapObjects.is_map_verb({"id": "dash"}), "Dash stays on the bar")

func _open_and_take() -> void:
	print("== open into the loot window, Take all")
	var c := fresh()
	var o := chest(Vector2i(6, 5))
	var r := MapObjects.verbs_at(eng(), c, Vector2i(6, 5))
	check(not r.is_empty() and str(r.main.get("id", "")) == "obj_open" and r.main.reach, "a chest in reach: the click opens it")
	check(str(r.main.label) == "Open" and not r.main.get("locked", false), "labelled Open, not locked")
	check(r.verbs.any(func(v): return v.get("group", "") == "attack"), "the list also has a way to break it")
	check(r.verbs[0].id == r.main.id, "the main verb comes first in the list")
	var g0 := gp(c)
	use(c, "obj_open", Vector2i(6, 5))
	check(o.get("opened", false) and gp(c) == g0, "opening from the map takes nothing by itself")
	check(MapObjects.is_storage(o) and int(o.store.coins.get("gp", 0)) == 30, "the coins wait in the chest's store")
	check(Inventory.list(o.store).any(func(e): return str(e.id) == "dagger"), "the dagger waits in the store (not dropped on the floor)")
	check(MapObjects.list(st()).filter(func(q): return str(q.k) == "item").is_empty(), "no weapon is dropped beside the chest")
	var r2 := MapObjects.verbs_at(eng(), c, Vector2i(6, 5))
	check(str(r2.main.get("id", "")) == "stash", "an opened chest: the click opens the loot window again")
	# Take one thing, leave the rest.
	var dag: Dictionary = Inventory.list(o.store).filter(func(e): return str(e.id) == "dagger")[0]
	Session._handle(1, {"type": "stash", "cid": c.id, "obj": str(o.id), "op": "take", "uid": str(dag.uid)})
	check(Inventory.list(c).any(func(e): return str(e.id) == "dagger") and int(o.store.coins.get("gp", 0)) == 30, "taking one thing leaves the coins in the chest")
	Session._handle(1, {"type": "stash", "cid": c.id, "obj": str(o.id), "op": "take_all"})
	check(gp(c) == g0 + 30 and MapObjects.store_empty(o), "Take all empties it into the pack")
	check(MapObjects.list(st()).has(o) and MapObjects.is_storage(o), "the empty chest stays, to store things in")
	# The old path (no window) still takes it all at once: the AI, tests and the classic bar use it.
	var o2 := chest(Vector2i(5, 6), false, 15, {"gp": 7})
	eng().execute(c.id, "obj_open", {"cell": Vector2i(5, 6)})
	check(o2.get("opened", false) and gp(c) == g0 + 37, "Open / Loot from the bar still takes everything")
	# A loot pile opened from the map goes when it's emptied.
	var pile := MapObjects.place(eng(), MapObjects.make("pile", Vector2i(4, 5), EngineBase.FLOOR, {"loot": {"sp": 12}}))
	var rp := MapObjects.verbs_at(eng(), c, Vector2i(4, 5))
	check(str(rp.main.get("label", "")) == "Search", "a loot pile reads Search")
	use(c, "obj_open", Vector2i(4, 5))
	check(MapObjects.list(st()).has(pile) and MapObjects.is_storage(pile), "the pile waits for the loot window")
	Session._handle(1, {"type": "stash", "cid": c.id, "obj": str(pile.id), "op": "take_all"})
	check(not MapObjects.list(st()).has(pile) and int(Inventory.coins(c).get("sp", 0)) >= 12, "an emptied pile is gone")

func _locked() -> void:
	print("== the locked prompt")
	var c := fresh()
	var o := chest(Vector2i(6, 5), true, 15)
	var r := MapObjects.verbs_at(eng(), c, Vector2i(6, 5))
	check(r.main.get("locked", false) and str(r.main.label) == "Open (locked)", "a locked chest: Open meets the lock")
	var ch: Array = r.main.get("choices", [])
	var ids: Array = ch.map(func(v): return str(v.id))
	check("obj_picklock" in ids and "obj_force" in ids, "the prompt offers Pick the lock and Force it open")
	check(ch.any(func(v): return v.get("small", false) and str(v.label).begins_with("Smash it")), "and a small Smash it")
	check(ids.find("obj_picklock") < ids.find("obj_force"), "pick before force")
	var odds := MapObjects.lock_odds(eng(), c, o)
	var pick: Dictionary = ch.filter(func(v): return v.id == "obj_picklock")[0]
	check(int(pick.odds) == clampi(21 - (15 - int(odds.pick_bonus)), 0, 20) * 5 and ("%d%%" % int(pick.odds)) in str(pick.label), "Pick the lock shows the hero's odds (%s)" % pick.label)
	check(int(odds.force_bonus) == eng().skill_bonus(c, "athletics"), "Force uses Strength (Athletics)")
	# No tools: the pick is greyed out with the reason.
	while Inventory.consume(c, "thieves_tools", 1): pass
	var nt: Array = MapObjects.verbs_at(eng(), c, Vector2i(6, 5)).main.choices.filter(func(v): return v.id == "obj_picklock")
	check(not nt.is_empty() and not nt[0].enabled and "thieves' tools" in str(nt[0].reason), "without thieves' tools the pick is greyed out and says why")
	Inventory.add(c, "thieves_tools", 1)
	# A found trap on the chest: Disarm first, on top.
	var trap := MapObjects.place(eng(), MapObjects.make_trap("poison_needle", Vector2i(6, 5)) if MapObjects.TRAPS.has("poison_needle") else MapObjects.make_trap(str(MapObjects.TRAPS.keys()[0]), Vector2i(6, 5)))
	trap.found = true
	var rt := MapObjects.verbs_at(eng(), c, Vector2i(6, 5))
	check(str(rt.get("obj", {}).get("k", "")) == "chest", "the chest is still what the click is about with a trap on it")
	check(not rt.main.get("choices", []).is_empty() and str(rt.main.choices[0].id) == "obj_disarm", "a found trap puts Disarm first at the top")
	MapObjects.list(st()).erase(trap)
	# A failed pick can be tried again (out of a fight it's just another try).
	o.dc = 99
	use(c, "obj_picklock", Vector2i(6, 5))
	check(o.get("locked", false), "a DC 99 lock stays locked")
	check(MapObjects.verbs_at(eng(), c, Vector2i(6, 5)).main.choices.any(func(v): return v.id == "obj_picklock" and v.enabled), "and the pick can be tried again")
	# A success opens it, into the loot window.
	o.dc = 1
	use(c, "obj_picklock", Vector2i(6, 5))
	check(not o.get("locked", false) and o.get("opened", false) and int(MapObjects.store_of(o).coins.get("gp", 0)) == 30, "a picked lock opens the chest into the loot window")

func _doors() -> void:
	print("== doors")
	var c := fresh()
	var d := MapObjects.place(eng(), MapObjects.make("door", Vector2i(7, 5), EngineBase.FLOOR, {"locked": true, "dc": 1}))
	var r := MapObjects.verbs_at(eng(), c, Vector2i(7, 5))
	check(str(r.main.get("base", "")) == "obj_door" and r.main.get("locked", false), "a locked door: Open meets the lock")
	use(c, "obj_picklock", Vector2i(7, 5))
	check(not d.get("locked", false) and d.get("open", false) and eng().cell(Vector2i(7, 5)) == EngineBase.FLOOR, "picking a door's lock opens it too (no second Open)")
	var r2 := MapObjects.verbs_at(eng(), c, Vector2i(7, 5))
	check(str(r2.main.get("label", "")) == "Close", "an open door's click closes it")
	use(c, "obj_door", Vector2i(7, 5))
	check(not d.get("open", false), "and it closes")

func _bodies() -> void:
	print("== bodies")
	var c := fresh()
	st().treasure = "all"
	Session._handle(1, {"type": "dm_place_monster", "mid": "goblin", "at": Vector2i(6, 5)})
	var gob: Dictionary = eng().all_combatants().filter(func(o): return o.kind == "monster")[0]
	gob.hp = 0
	eng()._kill(gob, "test")
	var r := MapObjects.verbs_at(eng(), c, Vector2i(6, 5))
	check(str(r.get("main", {}).get("id", "")) == "obj_search" and str(r.obj.get("k", "")) == "corpse", "a body: the click searches it")
	var g0 := gp(c)
	use(c, "obj_search", Vector2i(6, 5))
	check(gob.get("searched", false), "the body is searched")
	var piles: Array = MapObjects.at(st(), Vector2i(6, 5)).filter(func(q): return str(q.k) == "pile")
	check(piles.size() == 1 and MapObjects.is_storage(piles[0]) and gp(c) == g0, "what it carried waits in a loot pile on its square")
	if piles.size() == 1:
		Session._handle(1, {"type": "stash", "cid": c.id, "obj": str(piles[0].id), "op": "take_all"})
		check(MapObjects.at(st(), Vector2i(6, 5)).filter(func(q): return str(q.k) == "pile").is_empty(), "Take all clears the pile")
	check(MapObjects.verbs_at(eng(), c, Vector2i(6, 5)).is_empty(), "a searched body has nothing more to offer")

func _pick_up() -> void:
	print("== pick up: wield or pack")
	var c := fresh()
	MapObjects.place(eng(), MapObjects.make("item", Vector2i(6, 5), EngineBase.FLOOR, {"item": "longsword"}))
	var r := MapObjects.verbs_at(eng(), c, Vector2i(6, 5))
	check(str(r.main.get("id", "")) == "pick_up", "a weapon on the ground: the click is Pick up")
	var cids: Array = r.main.get("choices", []).map(func(v): return str(v.base))
	check(cids == ["obj_stow", "obj_lift"], "which asks Put in pack or Wield it (%s)" % str(cids))
	check(not r.verbs.any(func(v): return v.base in ["obj_stow", "obj_lift"]), "the list doesn't repeat them beside Pick up")
	use(c, "obj_stow", Vector2i(6, 5))
	check(Inventory.list(c).any(func(e): return str(e.id) == "longsword") and MapObjects.at(st(), Vector2i(6, 5)).is_empty(), "Put in pack stows it")

func _walking() -> void:
	print("== walking up to it (outside a fight)")
	var c := fresh()
	var o := chest(Vector2i(12, 5))
	var r := MapObjects.verbs_at(eng(), c, Vector2i(12, 5))
	check(not r.main.reach, "a chest 35 ft away is out of reach")
	use(c, "obj_open", Vector2i(12, 5))
	check(MapObjects._in_reach(eng(), c, o, 5) and o.get("opened", false), "one click walks the hero over and opens it (at %s)" % str(c.pos))
	var o2 := chest(Vector2i(20, 5))
	use(c, "obj_open", Vector2i(20, 5), false)
	check(not o2.get("opened", false), "without walk, out of reach does nothing")

func _in_a_fight() -> void:
	print("== in a fight")
	var c := fresh()
	c.owner = 2
	Session._handle(1, {"type": "dm_place_monster", "mid": "goblin", "at": Vector2i(20, 12)})
	var far := chest(Vector2i(12, 5))
	var near := chest(Vector2i(6, 5), false, 15, {"gp": 5, "sp": 3})
	eng().start_combat()
	var guard := 0
	while eng().current().id != c.id and guard < 10:
		eng().end_turn()
		guard += 1
	check(eng().is_turn_of(c), "the hero's turn")
	var p0: Vector2i = c.pos
	use(c, "obj_open", Vector2i(12, 5), true, 2)
	check(not far.get("opened", false) and c.pos == p0, "in a fight a click out of reach neither walks nor opens")
	use(c, "obj_open", Vector2i(6, 5), true, 2)
	check(near.get("opened", false) and c.turn.get("obj_used", false), "opening in reach spends the free object interaction")
	Session._handle(2, {"type": "stash", "cid": c.id, "obj": str(near.id), "op": "take_all"})
	check(MapObjects.store_empty(near) and int(c.turn.get("action", 0)) > 0, "Take all right after opening costs nothing more (the action is still there)")
	# A failed pick in a fight: another try costs another action.
	var lk := chest(Vector2i(4, 5), true, 99)
	use(c, "obj_picklock", Vector2i(4, 5), true, 2)
	check(lk.get("locked", false) and int(c.turn.get("action", 0)) == 0, "a failed pick spends the action")
	var again: Array = MapObjects.verbs_at(eng(), c, Vector2i(4, 5)).main.choices.filter(func(v): return v.id == "obj_picklock")
	check(not again.is_empty() and not again[0].enabled, "trying again needs another action (greyed out now)")
	eng().end_combat()

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _menus(b: Node) -> Array:
	return b.ui.get_children().filter(func(n): return n is PopupMenu and str(n.name).begins_with("VerbMenu"))

func _menu_texts(pm: PopupMenu) -> Array:
	var out: Array = []
	for i in pm.item_count:
		out.append(pm.get_item_text(i))
	return out

func _ui() -> void:
	print("== the battle screen")
	var c := fresh()
	var o := chest(Vector2i(6, 5))
	var lk := chest(Vector2i(5, 6), true, 15)
	var b: Node = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await _frames(3)
	b.control_cid = c.id
	b.selected_cid = c.id
	b._refresh_ui()
	await _frames(2)
	var texts: Array = []
	for n in b.hotbar.get_children():
		if n is Button:
			texts.append(n.text)
	check(not texts.any(func(t): return "Open / Loot" in t or "Pick Lock" in t or t == "Search"), "the hotbar no longer lists Open / Loot, Pick Lock or Search")
	b._on_left_click(Vector2i(6, 5), false, false)
	await _frames(2)
	b._refresh_gear_windows()
	check(o.get("opened", false), "clicking the chest opens it")
	check(is_instance_valid(b.stash_win) and str(b.stash_obj) == str(o.id), "and its loot window opens")
	if is_instance_valid(b.stash_win):
		b.stash_win.close()
	await _frames(1)
	b._on_left_click(Vector2i(5, 6), false, false)
	await _frames(1)
	var ms := _menus(b)
	check(lk.get("locked", false) and ms.size() == 1, "clicking a locked chest asks instead of trying")
	if ms.size() == 1:
		var t := _menu_texts(ms[0])
		check(t.any(func(x): return "Pick the lock" in x and "%" in x) and t.any(func(x): return "Force it open" in x) and t.any(func(x): return "Smash it" in x), "the prompt: pick, force, smash, with odds (%s)" % str(t))
		ms[0].queue_free()
	await _frames(1)
	check(b._thing_menu(Vector2i(6, 5)), "right-click on a chest opens its list")
	ms = _menus(b)
	if ms.size() >= 1:
		var t2 := _menu_texts(ms[ms.size() - 1])
		check(t2.any(func(x): return "Inspect" in x) and t2.any(func(x): return "Hit it with" in x or "Attack it" in x), "the list has Inspect and a way to break it (%s)" % str(t2))
		for m in ms:
			m.queue_free()
	check(not b._thing_menu(Vector2i(15, 12)), "right-click on bare ground: no list (it pans)")
	b.queue_free()
	await _frames(2)
