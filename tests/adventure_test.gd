extends Node
## Endless-map treasure and Adventure mode (Adventure, MapStream).
## Treasure: new ground has no chests unless "treasure in new ground" is on, and then only beside a wandering group.
## Adventure: regions of changing terrain, towns with shops and an inn, danger by distance, fights that start
## themselves for those who know about them (walks stop when spotted, outsiders walk freely and join when they
## act or are seen), victory over the fight only, automatic XP, rests without a DM, game over, saved maps.
## Run: Godot --headless --path . res://tests/adventure_test.tscn

var errors := 0

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func _ready() -> void:
	_treasure()
	_world()
	_fights()
	_mounted_fight()
	_rests_and_shops()
	_game_over()
	_starts()
	print("ADVENTURE DONE errors=%d" % errors)
	get_tree().quit(1 if errors > 0 else 0)

func _chests(objs: Array) -> int:
	return objs.filter(func(o): return str(o.get("k", "")) == "chest").size()

func _open_near(st: Dictionary, p: Vector2i) -> Vector2i:
	for r in 30:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var q := p + Vector2i(dx, dy)
				if q.x >= 0 and q.y >= 0 and q.x < st.w and q.y < st.h and st.cells[q.y * st.w + q.x] == EngineBase.FLOOR and Session.engine.creature_at(q).is_empty():
					return q
	return p

func _pcs() -> Array:
	return Session.engine.all_combatants().filter(func(c): return c.kind == "pc")

func _clear_monsters() -> void:
	for c in Session.engine.all_combatants():
		if c.kind != "pc":
			Session.state.combatants.erase(c.id)

func _goblin(at: Vector2i, group := "") -> Dictionary:
	var cid := Session.add_monster("goblin", _open_near(Session.state, at))
	var g: Dictionary = Session.engine.C(cid)
	if group != "":
		g.group = group
	return g

## An open, bright adventure map with the party on it and no monsters; growth paused unless asked.
func _adventure_session(n_pcs := 1, rest := "safe", w := 70, h := 50) -> void:
	Session.start_offline("DM", 20, 12)
	for i in n_pcs:
		Session.add_character(CharacterStore.premades()[i], 1)
	var m := MapGenerator.generate({"terrain": "forest", "seed": 3, "w": w, "h": h, "adventure": true, "adventure_rest": rest, "include_monsters": false,
		"obstacles": 0.0, "cover": 0.0, "difficult": 0.0, "water": 0.0, "pits": 0.0, "interactables": 0.0, "light": "bright", "endless_max": 160})
	Session.request({"type": "dm_load_map", "map": m})
	Session.state.stream.on = false
	_clear_monsters()
	# (A wandering group that turned up in sight while the map grew on loading may have started a fight.)
	if Session.state.in_combat:
		Session.engine.end_combat()

# ================================================================ treasure in new ground

func _treasure() -> void:
	print("== treasure in new ground")
	var off := MapStream.make({"terrain": "forest", "seed": 4, "loot": "hoard", "interactables": 0.6})
	check(not off.treasure, "treasure in new ground is off by default")
	var free := 0
	for cx in 6:
		free += _chests(MapStream.chunk(off, cx, 2).objects)
	check(free == 0, "no chests in new ground when it's off, even on Hoard (%d)" % free)
	var on := MapStream.make({"terrain": "forest", "seed": 4, "loot": "hoard", "interactables": 0.6, "endless_loot": true})
	var free2 := 0
	for cx in 6:
		free2 += _chests(MapStream.chunk(on, cx, 2).objects)
	check(on.treasure and free2 == 0, "with it on, chunks still lay no free-standing chests (%d)" % free2)
	check(not MapStream.clean({"on": true, "set": {"terrain": "forest"}}).treasure, "an endless map saved before the setting has no treasure in new ground")
	# Through the session: walk east on a map with wandering monsters everywhere.
	for loot in [false, true]:
		Session.start_offline("DM", 20, 12)
		Session.add_character(CharacterStore.premades()[0], 1)
		var party: Array = [{"level": 3, "classes": {"fighter": 3}}]
		var m := MapGenerator.generate({"terrain": "forest", "seed": 9, "w": 30, "h": 20, "endless": true, "endless_max": 120, "include_monsters": false,
			"obstacles": 0.05, "interactables": 0.5, "loot": "rich", "endless_foes": 1.0, "endless_loot": loot, "party": party})
		Session.request({"type": "dm_load_map", "map": m})
		var st: Dictionary = Session.state
		var old_ids := {}
		for o in st.objects:
			old_ids[str(o.get("id", ""))] = true
		var hero: Dictionary = _pcs()[0]
		for i in 3:
			Session.request({"type": "move", "cid": hero.id, "to": _open_near(st, Vector2i(int(st.w) - 3, hero.pos.y)), "free": true})
		var groups := {}
		for c in Session.engine.all_combatants():
			if str(c.get("group", "")) != "":
				groups[str(c.group)] = true
		# Only chests in new ground count: the first map's own may have been dropped with the ground behind.
		var after := _chests(st.objects.filter(func(o): return not old_ids.has(str(o.get("id", "")))))
		if not loot:
			check(after == 0 and not groups.is_empty(), "treasure off: wandering groups (%d) but no new chests (%d)" % [groups.size(), after])
		else:
			check(after >= 1 and after <= st.stream.spawned.size(), "treasure on: chests come with the groups (%d chests, %d groups)" % [after, groups.size()])
			# Each new chest has a monster within a few squares.
			var guarded := true
			for o in st.objects:
				if str(o.k) != "chest" or old_ids.has(str(o.get("id", ""))):
					continue
				var near := Session.engine.all_combatants().any(func(c): return c.kind == "monster" and maxi(absi(c.pos.x - o.pos.x), absi(c.pos.y - o.pos.y)) <= 8)
				guarded = guarded and near
			check(guarded, "every chest in new ground is guarded")

# ================================================================ the world

func _world() -> void:
	print("== adventure world")
	var m := MapGenerator.generate({"terrain": "forest", "seed": 12, "w": 40, "h": 30, "adventure": true, "include_monsters": false})
	check(m.has("stream") and m.stream.get("adv", false) and m.stream.treasure, "an adventure map is endless, with treasure")
	check(m.stream.home is Array and m.stream.first == [40, 30], "it knows where the party set out and the first map's size")
	check(float(m.stream.foes) > 0.0, "an adventure always has wandering monsters")
	var st: Dictionary = m.stream
	var home := Vector2(float(st.home[0]), float(st.home[1]))
	check(Adventure.danger_world(st, home) == 1, "danger 1 where the party sets out")
	# Pace 2 (calmer wilds): the first ring runs CALM_HOME squares further out, then +1 every 300 ft as before.
	var calm := Adventure.CALM_HOME if Adventure.pace(st) >= 2 else 0.0
	check(Adventure.pace(st) == Adventure.PACE, "a new adventure has the newest pace")
	check(Adventure.ring_danger(st, home + Vector2(59 + calm, 0)) == 1, "danger 1 out to %d ft" % int((60 + calm) * 5))
	check(Adventure.ring_danger(st, home + Vector2(61 + calm, 0)) == 2, "danger 2 past %d ft" % int((60 + calm) * 5))
	check(Adventure.ring_danger(st, home + Vector2(0, -300 - calm)) == 6, "danger 6 at %d ft" % int((300 + calm) * 5))
	check(Adventure.ring_danger(st, home + Vector2(9000, 0)) == Adventure.MAX_DANGER, "danger tops out at %d" % Adventure.MAX_DANGER)
	check(absi(Adventure.danger_world(st, home + Vector2(0, -300 - calm)) - 6) <= Adventure.DANGER_SPAN, "the land moves danger at most %d from the ring" % Adventure.DANGER_SPAN)
	var terrains := {}
	for rx in range(-6, 7):
		for ry in range(-6, 7):
			terrains[Adventure.region_terrain(st, Vector2i(rx, ry))] = true
	check(terrains.size() >= 4, "the land changes from region to region (%s)" % ", ".join(terrains.keys()))
	check(Adventure.region_terrain(st, Adventure._region_of(Adventure._chunk_of(home))) == "forest", "the start region keeps the map's terrain")
	# The first town, just east of the first map.
	var t0 := Adventure.first_town(st)
	check(t0.x * MapStream.CHUNK >= 40, "the first town lies past the first map (chunk %s)" % str(t0))
	check(Adventure.chunk_terrain(st, t0) == "town" and Adventure.chunk_terrain(st, t0 + Vector2i(1, 1)) == "town", "a town is 2 × 2 chunks")
	var kinds := {}
	for d in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
		var ch := MapStream.chunk(st, t0.x + d.x, t0.y + d.y)
		check(ch.terrain == "town", "town chunk %s is town streets" % str(d))
		for site in ch.sites:
			kinds[str(site.kind)] = str(site.name)
	for k in ["shop", "inn", "smithy", "apothecary", "magic"]:
		check(kinds.has(k) and str(kinds[k]) != "", "the town has a %s (%s)" % [k, str(kinds.get(k, "-"))])
	# Towns elsewhere too.
	var towns := 0
	for rx in range(-8, 9):
		for ry in range(-8, 9):
			if Adventure.region_town(st, Vector2i(rx, ry)) != Adventure.NO_TOWN:
				towns += 1
	check(towns >= 4, "towns stand here and there (%d in 17 × 17 regions)" % towns)
	# Another terrain's chunk is drawn in its own colours.
	var other := Vector2i(999, 999)
	for rx in range(-6, 7):
		for ry in range(-6, 7):
			var tr := Adventure.region_terrain(st, Vector2i(rx, ry))
			# (A dry chunk of it: not one the sea covers.)
			if tr in ["arctic", "swamp", "mountain"] and other.x == 999 and Adventure.chunk_terrain(st, Vector2i(rx * Adventure.REGION + 2, ry * Adventure.REGION)) == tr:
				other = Vector2i(rx * Adventure.REGION + 2, ry * Adventure.REGION)
	if other.x != 999:
		var oc := MapStream.chunk(st, other.x, other.y)
		var coded := 0
		for g in oc.ground:
			if g >= MapGenerator.G_BIOME:
				coded += 1
		check(oc.terrain != "forest" and coded > MapStream.CHUNK * MapStream.CHUNK / 2, "a %s chunk has its own ground colours (%d cells)" % [oc.terrain, coded])
	# Wandering groups far out are built for the danger there.
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var far := Vector2i(int(home.x / MapStream.CHUNK) + 20, int(home.y / MapStream.CHUNK))
	var cfg := Adventure.foe_config(st, far, rng)
	check(int(cfg.party[0].level) >= 6 and cfg.party.size() == 4, "a group 400 squares out is built for a level-%d party of %d" % [int(cfg.party[0].level), cfg.party.size()])
	var near_cfg := Adventure.foe_config(st, Vector2i(int(home.x / MapStream.CHUNK), int(home.y / MapStream.CHUNK) - 1), rng)
	check(int(near_cfg.party[0].level) == 1, "near the start, groups are for level 1")
	# The same seed makes the same world.
	check(MapStream.chunk(st, 7, -3).cells == MapStream.chunk(st, 7, -3).cells, "chunks come out the same every time")
	# Saved and loaded.
	var back := MapStream.clean(JSON.parse_string(JSON.stringify(st)))
	check(back.get("adv", false) and back.home == st.home and back.first == st.first and back.rest == "safe", "a saved adventure map keeps its record")

# ================================================================ fights that start themselves

func _fights() -> void:
	print("== fights that start themselves")
	_adventure_session(2)
	var st: Dictionary = Session.state
	check(Adventure.on(st) and Session.advancement() == "xp" and Session.auto_monsters, "loading an adventure map switches on XP levelling and monsters that play themselves")
	var pcs := _pcs()
	var hero: Dictionary = pcs[0]
	var friend: Dictionary = pcs[1]
	Session.auto_monsters = false   # the test plays the monsters' turns itself
	st.party_follow = false   # a split party on purpose (the friend would otherwise come along: Follow.party_on)
	hero.pos = _open_near(st, _o(st) + Vector2i(10, 25))
	friend.pos = _open_near(st, _o(st) + Vector2i(60, 25))
	var a1 := _goblin(_o(st) + Vector2i(30, 25), "A")
	var a2 := _goblin(_o(st) + Vector2i(31, 26), "A")
	var b1 := _goblin(_o(st) + Vector2i(45, 5), "B")
	Session.request({"type": "set_ai", "cid": hero.id, "on": false})
	check(not st.in_combat, "nobody in sight: no fight")
	# Walk toward group A, aiming well past it: the walk stops where a goblin spots the hero.
	Session.request({"type": "move", "cid": hero.id, "to": _open_near(st, _o(st) + Vector2i(28, 25)), "free": false})
	check(hero.pos.x - _o(st).x < 27, "the walk stops when the hero is spotted (at x %d)" % (hero.pos.x - _o(st).x))
	check(st.in_combat and st.get("fight_only", false), "being spotted starts a fight")
	check(a1.id in st.order and a2.id in st.order and hero.id in st.order, "the goblins that saw the hero and the hero are in it")
	check(not b1.id in st.order, "a group elsewhere isn't")
	check(not friend.id in st.order, "a party member far away isn't")
	# The friend outside walks freely, not on its turn.
	var fp: Vector2i = friend.pos
	Session.request({"type": "move", "cid": friend.id, "to": _open_near(st, fp + Vector2i(0, 3)), "free": false})
	check(friend.pos != fp and not friend.id in st.order, "a party member outside the fight walks freely")
	# Acting brings it in.
	var aid := "dash"
	Session.request({"type": "action", "cid": friend.id, "aid": aid, "params": {}})
	check(friend.id in st.order, "acting brings a party member outside into the fight")
	# Group B notices someone in the fight: it joins.
	b1.pos = _open_near(st, hero.pos + Vector2i(6, 0))
	Session.request({"type": "set_ai", "cid": hero.id, "on": false})
	check(b1.id in st.order, "another group that sees a party member joins the fight")
	# Victory over the fight only: a goblin far away doesn't keep it going.
	var c1 := _goblin(_o(st) + Vector2i(65, 45), "C")
	var xp0 := int(Session.sheets[hero.id].get("xp", 0))
	for g in [a1, a2, b1]:
		g.hp = 0
		g.dead = true
	Session.request({"type": "set_ai", "cid": hero.id, "on": false})
	check(not st.in_combat, "the fight ends when everyone in it is beaten, though a goblin lives elsewhere")
	check(int(Session.sheets[hero.id].get("xp", 0)) > xp0, "XP is awarded at once (%d → %d)" % [xp0, int(Session.sheets[hero.id].get("xp", 0))])
	check(Session.engine.alive(c1) and not st.get("adv_over", false), "the far goblin is still there, and the game goes on")
	# Attacking a group that hasn't seen you: it is caught unaware.
	_clear_monsters()
	var lone := _goblin(hero.pos + Vector2i(1, 0), "D")
	lone.hidden = false
	# It saw the hero at once (adjacent): a fight starts on the next look, not surprised.
	Session.request({"type": "set_ai", "cid": hero.id, "on": false})
	check(st.in_combat and not lone.get("surprised", false), "a monster that sees you first isn't surprised")
	Session.request({"type": "dm_end_combat"})
	# Behind a wall it can't see the hero; an arrow from nowhere makes the fight, and it's surprised.
	_clear_monsters()
	var blind := _goblin(hero.pos + Vector2i(5, 0), "E")
	Session.engine.add_effect(blind, {"name": "Blinded", "cond": "blinded", "rounds": 100})
	Session.request({"type": "set_ai", "cid": hero.id, "on": false})
	check(not st.in_combat, "a blinded monster doesn't spot anyone")
	blind.hp = int(blind.hp) - 1
	Session.request({"type": "set_ai", "cid": hero.id, "on": false})
	check(st.in_combat and blind.id in st.order and (blind.get("surprised", false) or str(st.get("log", [])).contains("Surprised: ")), "attacking it starts a fight, and it is surprised")
	check(not friend.id in st.order, "a party member far off stays out of it")
	# An ally near someone in the fight comes to their aid (the friend is blinded, so it can't see the goblin).
	Session.engine.add_effect(friend, {"name": "Blinded", "cond": "blinded", "rounds": 100})
	friend.pos = _open_near(st, hero.pos + Vector2i(-4, 0))
	Session.request({"type": "set_ai", "cid": hero.id, "on": false})
	check(friend.id in st.order, "a party member near an ally in the fight joins it")
	Session.request({"type": "dm_end_combat"})
	# At the start too: an ally beside the one attacked is in the fight from the first round.
	friend.pos = _open_near(st, hero.pos + Vector2i(-3, 0))
	blind.hp = int(blind.hp) - 1
	Session.request({"type": "set_ai", "cid": hero.id, "on": false})
	check(st.in_combat and hero.id in st.order and friend.id in st.order, "an ally near the fight's start is in it from the start")
	Session.request({"type": "dm_end_combat"})
	# A miss gives the archer away too: an attack roll alone (no damage dealt) starts the fight.
	var hp_before := int(blind.hp)
	Session.engine.roll_attack(hero, blind, {"to_hit": -50, "melee": false, "range": 80, "long_range": 320})
	Session.request({"type": "set_ai", "cid": hero.id, "on": false})
	check(int(blind.hp) == hp_before and st.in_combat and blind.id in st.order, "a missed shot starts the fight")
	check(not blind.has("adv_struck"), "the attacked mark is cleared after the look")
	Session.request({"type": "dm_end_combat"})
	# A save forced by a party creature counts the same.
	Session.engine.saving_throw(blind, "dex", 1, hero)
	Session.request({"type": "set_ai", "cid": hero.id, "on": false})
	check(st.in_combat and blind.id in st.order, "forcing a save on a monster starts the fight")
	Session.request({"type": "dm_end_combat"})
	# Slain in one shot before any fight starts: the experience still comes, once, shared by the party.
	_clear_monsters()
	var sniped := _goblin(hero.pos + Vector2i(5, 0), "F")
	Session.engine.add_effect(sniped, {"name": "Blinded", "cond": "blinded", "rounds": 100})
	Session.request({"type": "set_ai", "cid": hero.id, "on": false})
	check(not st.in_combat, "the blinded goblin hasn't spotted anyone")
	var hx0 := int(Session.sheets[hero.id].get("xp", 0))
	var fx0 := int(Session.sheets[friend.id].get("xp", 0))
	Session.engine.apply_damage(sniped, [{"amount": 999, "type": "piercing"}], hero, {"attack": true, "ranged": true})
	Session.request({"type": "set_ai", "cid": hero.id, "on": false})
	var hx1 := int(Session.sheets[hero.id].get("xp", 0))
	check(not st.in_combat and hx1 == hx0 + 25 and int(Session.sheets[friend.id].get("xp", 0)) == fx0 + 25,
		"a goblin killed in one shot out of combat gives its 50 XP, split (%d → %d)" % [hx0, hx1])
	Session.request({"type": "set_ai", "cid": hero.id, "on": false})
	check(int(Session.sheets[hero.id].get("xp", 0)) == hx1, "and only once")
	_mule_bait()

## A mule left near the enemies, the party shooting from past their sight: the whole party is in the fight it starts,
## and a fight with only the mule in it goes on (it used to end at once, for another free shot).
func _mule_bait() -> void:
	for how in ["arrow", "missile", "none"]:
		_adventure_session(2)
		var st: Dictionary = Session.state
		Session.auto_monsters = false
		st.party_follow = false
		var hero: Dictionary = _pcs()[0]
		var friend: Dictionary = _pcs()[1]
		hero.pos = _open_near(st, _o(st) + Vector2i(8, 25))
		friend.pos = _open_near(st, _o(st) + Vector2i(8, 48))   # too far from everyone to see or hear it
		var mule := Hauling.buy_animal(Session.engine, hero, "mule")
		mule.pos = _open_near(st, _o(st) + Vector2i(36, 25))
		var g := _goblin(_o(st) + Vector2i(40, 25), "M")
		var begun0 := str(st.get("log", [])).count("Combat begins!")   # (one may have started as the map loaded)
		if how == "arrow":
			Session.engine.roll_attack(hero, g, {"to_hit": -50, "melee": false, "range": 150, "long_range": 600})
		elif how == "missile":
			Session.engine.apply_damage(g, [{"amount": 1, "type": "force"}], hero, {"spell": true})
		Session.request({"type": "set_ai", "cid": hero.id, "on": false})
		check(st.in_combat and g.id in st.order and mule.id in st.order, "mule bait (%s): the goblin and the mule are in a fight" % how)
		check((hero.id in st.order) == (how != "none") and (friend.id in st.order) == (how != "none"), "mule bait (%s): the whole party is in it only if one of them attacked" % how)
		for i in 4:
			if not st.in_combat:
				break
			var cur: Dictionary = Session.engine.current()
			if cur.id == mule.id:
				Session.request({"type": "move", "cid": mule.id, "to": _open_near(st, mule.pos + Vector2i(-3, 0)), "free": false})
			Session.request({"type": "end_turn"})
		var begun := str(st.get("log", [])).count("Combat begins!") - begun0
		check(st.in_combat and begun == 1, "mule bait (%s): the same fight goes on when the mule moves (begun %d times)" % [how, begun])
		if how == "none":
			mule.hp = 0
			mule.dead = true
			Session.request({"type": "set_ai", "cid": hero.id, "on": false})
			check(not st.in_combat and not st.get("adv_over", false), "mule bait: it ends when the mule falls, and the adventure goes on")

# ================================================================ rests and shops

func _rests_and_shops() -> void:
	print("== rests and town shops")
	_adventure_session(1)
	var st: Dictionary = Session.state
	var hero: Dictionary = _pcs()[0]
	hero.pos = _open_near(st, _o(st) + Vector2i(20, 25))
	hero.hp = 1
	var g := _goblin(hero.pos + Vector2i(14, 0), "R")
	g.hidden = true   # (not seen, so no fight; but it is near)
	Session.request({"type": "adv_rest", "cid": hero.id, "long": true})
	check(int(hero.hp) == 1, "no rest with an enemy nearby")
	_clear_monsters()
	Session.request({"type": "adv_rest", "cid": hero.id, "long": true})
	check(int(hero.hp) == int(hero.max_hp), "a long rest anywhere safe (hp %d/%d)" % [int(hero.hp), int(hero.max_hp)])
	# Restcasting in Adventure mode: the rest pauses, the party casts, and a player ends it.
	hero.hp = 1
	Session.request({"type": "adv_rest", "cid": hero.id, "long": true, "window": true})
	check(str(Session.engine.resting().get("kind", "")) == "long" and int(hero.hp) == 1, "a long rest with the restcasting pause: the hours pass, no benefit yet")
	check(Session.engine.rest_time_left(hero.id) == 3599, "59:59 to spend before it ends")
	Session.request({"type": "adv_wait", "cid": hero.id, "what": "hour"})
	check(not Session.engine.resting().is_empty(), "no waiting in the middle of a rest")
	Session.request({"type": "rest_task", "cid": hero.id, "minutes": 20, "what": "keeping watch"})
	check(Session.engine.rest_spent(hero.id) == 1200, "a downtime task in the pause")
	check(not Session.request_problem({"type": "rest_end", "cid": hero.id}, 2).begins_with("only the DM"), "a player may send rest_end")
	Session.request({"type": "rest_end", "cid": hero.id})
	check(Session.engine.resting().is_empty() and int(hero.hp) == int(hero.max_hp), "the player finishes the rest and the party recovers")
	Session.request({"type": "adv_rest", "cid": hero.id, "long": false, "window": true})
	Session.request({"type": "rest_end", "cid": hero.id, "interrupt": true})
	check(Session.engine.resting().is_empty(), "or calls it off")
	# The inn rule.
	_adventure_session(1, "inn")
	st = Session.state
	hero = _pcs()[0]
	hero.hp = 1
	Session.request({"type": "adv_rest", "cid": hero.id, "long": true})
	check(int(hero.hp) == 1, "inn rule: no long rest out in the wild")
	# An inn (and a shop) on the map: put the sites in by hand where the hero can stand.
	var p: Vector2i = _open_near(st, _o(st) + Vector2i(20, 25))
	var wp := p + Vector2i(int(st.stream.ox), int(st.stream.oy))
	st.stream.sites = [{"key": "t,inn", "kind": "inn", "shop": "", "name": "The Test Inn", "town": "Testford", "rect": [wp.x - 2, wp.y - 2, 5, 5]},
		{"key": "t,shop", "kind": "smithy", "shop": "smith", "name": "Testford Forge", "town": "Testford", "rect": [wp.x + 8, wp.y - 2, 5, 5]}]
	hero.pos = p
	Session.request({"type": "adv_rest", "cid": hero.id, "long": true})
	check(int(hero.hp) == int(hero.max_hp), "inn rule: a long rest at the inn")
	check(Session.shop(hero.id).is_empty(), "no shop at the inn")
	hero.pos = p + Vector2i(10, 0)
	Session.request({"type": "set_ai", "cid": hero.id, "on": false})
	var sh: Dictionary = Session.shop(hero.id)
	check(not sh.is_empty() and str(sh.kind) == "smith" and str(sh.name) == "Testford Forge" and not sh.stock.is_empty(), "standing in a smithy, the character can trade there (%d items)" % sh.get("stock", []).size())
	check(Session.shop().is_empty(), "it's that character's shop, not one the DM opened")
	# Buy something.
	var coins0: Dictionary = hero.get("coins", {}).duplicate()
	Inventory.give_coins(hero, {"gp": 500})
	Session.request({"type": "inv", "cid": hero.id, "op": "buy", "id": str(sh.stock[0])})
	check(hero.get("coins", {}) != coins0, "buying works in a town shop")
	hero.pos = p + Vector2i(20, 0)
	check(Session.shop(hero.id).is_empty(), "walking out leaves the shop behind")

# ================================================================ game over

func _game_over() -> void:
	print("== game over")
	_adventure_session(1)
	var st: Dictionary = Session.state
	var hero: Dictionary = _pcs()[0]
	Session.auto_monsters = false
	hero.pos = _open_near(st, _o(st) + Vector2i(20, 25))
	var g := _goblin(hero.pos + Vector2i(4, 0), "Z")
	Session.request({"type": "set_ai", "cid": hero.id, "on": false})
	check(st.in_combat, "a fight starts")
	hero.hp = 0
	Session.request({"type": "set_ai", "cid": hero.id, "on": false})
	check(st.get("adv_over", false) and not st.in_combat, "the whole party down: game over")
	hero.owner = 2
	Session._handle(2, {"type": "set_ai", "cid": hero.id, "on": true})
	hero.owner = 1
	check(not hero.get("ai", false), "while it's over, players' requests are turned away")
	Session.request({"type": "adv_continue"})
	check(not st.get("adv_over", false), "the DM can carry on")
	check(not Session.adventure_reload(), "an unsaved game has no save to load")

## Where the first map's cell (0, 0) is now (the map may have grown west or north while loading).
func _o(st: Dictionary) -> Vector2i:
	return Vector2i(-int(st.stream.ox), -int(st.stream.oy)) if st.get("stream", {}).has("ox") else Vector2i.ZERO

# ================================================================ where an adventure begins

## A generated adventure map that sets out from start `kind`.
func _start_map(kind: String, sd: int, extra := {}) -> Dictionary:
	var set := {"terrain": "forest", "seed": sd, "w": 40, "h": 30, "adventure": true, "adventure_start": kind, "include_monsters": false, "light": "bright"}
	set.merge(extra, true)
	return MapGenerator.generate(set)

## The start's map loaded with `n` characters on it.
func _start_session(m: Dictionary, n := 1) -> void:
	Session.start_offline("DM", 20, 12)
	for i in n:
		Session.add_character(CharacterStore.premades()[i], 1)
	Session.auto_monsters = false
	Session.request({"type": "dm_load_map", "map": m})

func _objs(m: Dictionary, k: String) -> Array:
	return m.get("objects", []).filter(func(o): return str(o.get("k", "")) == k)

func _starts() -> void:
	print("== where an adventure begins")
	# Random picks one of the four, the same one every time for a seed, and all four turn up.
	var seen := {}
	for sd in 40:
		seen[str(Adventure.plan_start("random", sd, 40, 30).kind)] = true
	check(seen.size() == 4 and seen.keys().all(func(k): return k in Adventure.START_PICKS), "a random start is one of the four (%s)" % ", ".join(seen.keys()))
	check(Adventure.plan_start("random", 7, 40, 30) == Adventure.plan_start("random", 7, 40, 30), "the same seed, the same start")
	var classic := MapGenerator.generate({"terrain": "forest", "seed": 12, "w": 40, "h": 30, "adventure": true, "include_monsters": false})
	check(Adventure.start_kind(classic.stream) == "classic" and classic.stream.first == [40, 30], "settings that don't name a start keep the classic one")
	check(str(MapGenerator.DEFAULTS.adventure_start) == "random", "the generator panel starts at Random")
	var rnd := _start_map("random", 5)
	check(Adventure.start_kind(rnd.stream) in Adventure.START_PICKS, "random builds one of them (%s)" % Adventure.start_kind(rnd.stream))
	for kind in Adventure.START_PICKS:
		var m := _start_map(kind, 21)
		var st: Dictionary = m.stream
		var w := int(m.w)
		check(Adventure.start_kind(st) == kind and st.first == [0, 0] and not m.spawns.is_empty(), "%s: the map knows its start, and has start points (%d)" % [kind, m.spawns.size()])
		var home := Vector2i(int(st.home[0]), int(st.home[1]))
		check(int(m.cells[home.y * w + home.x]) == EngineBase.FLOOR, "%s: the party sets out on open ground" % kind)
		var back := MapStream.clean(JSON.parse_string(JSON.stringify(st)))
		check(back.get("start", {}) == Adventure.clean_start(st.start) and Adventure.first_town(back) == Adventure.first_town(st), "%s: a saved map keeps its start" % kind)
		# The first map is made of the world's own chunks (but for the start's own extras: robbers, a strongbox, a cart).
		var ch := MapStream.chunk(st, 1, 1)
		var same := true
		for y in range(20, 30):
			for x in range(20, 40):
				if int(m.cells[y * w + x]) != int(ch.cells[(y - 20) * MapStream.CHUNK + x - 20]) and not m.get("objects", []).any(func(o): return int(o.x) == x and int(o.y) == y):
					same = false
		check(same, "%s: the first map matches the chunks that grow later" % kind)
	_start_town()
	_start_ambush()
	_start_wild()
	_start_camp()

func _start_town() -> void:
	var m := _start_map("town", 21)
	var st: Dictionary = m.stream
	var home := Vector2i(int(st.home[0]), int(st.home[1]))
	check(Adventure.town_of(st, Adventure._chunk_of(Vector2(home))) == Vector2i(0, 0), "town: the party sets out inside the town")
	check(not _objs(m, "board").is_empty() and _objs(m, "npc").any(func(o): return str(o.get("role", "")) == "leader"), "town: the bounty board and the leader are on the first map")
	check(st.sites.any(func(x): return str(x.kind) == "inn") and st.sites.any(func(x): return str(x.shop) != ""), "town: the inn and a shop are on the first map")
	check(m.monsters.is_empty(), "town: no monsters in town")
	_start_session(m)
	var s: Dictionary = Session.state
	check(not s.in_combat and str(s.log).contains("You set out from") and str(s.log).contains("bounty board"), "town: the log says where you are and where the work is")
	var board := Quests.npc_by_nid(s, "t0,0:board")
	check(not board.is_empty() and Quests.npc_mark(s, board) == "!", "town: the board has work (!)")

func _start_ambush() -> void:
	var m := _start_map("ambush", 21)
	var st: Dictionary = m.stream
	var w := int(m.w)
	var t0 := Adventure.first_town(st)
	check(t0.x >= 3 and t0.y == 0, "ambush: the town lies east along the road (chunk %s)" % str(t0))
	var road := true
	for x in w:
		for y in [9, 10]:
			if int(m.cells[y * w + x]) in [EngineBase.WALL, EngineBase.PIT]:
				road = false
	for cx in range(-2, t0.x):
		var ch := MapStream.chunk(st, cx, 0)
		for x in MapStream.CHUNK:
			for y in [9, 10]:
				if ch.cells[y * MapStream.CHUNK + x] in [EngineBase.WALL, EngineBase.PIT]:
					road = false
	check(road, "ambush: an open road runs from the start to the town's streets")
	var robbers: Array = m.monsters.filter(func(x): return str(x.get("group", "")) == "ambush")
	check(robbers.size() >= 1 and robbers.size() == m.monsters.size(), "ambush: robbers around the party (%s)" % ", ".join(robbers.map(func(x): return str(x.mid))))
	check(robbers.all(func(x): return str(Data.monster(str(x.mid)).get("type", "")) == "humanoid" and not str(x.mid) in Adventure.NOT_ROBBERS), "ambush: they're the sort to rob travellers")
	check(robbers.any(func(x): return str(x.get("name", "")) == str(st.start.get("boss", "-"))), "ambush: their leader has a name (%s)" % str(st.start.get("boss", "")))
	var chests := _objs(m, "chest")
	check(chests.size() == 1 and chests[0].get("locked", false) and int(chests[0].loot.get("gp", 0)) >= 25, "ambush: their strongbox is nearby, locked, with gold in it (%d gp)" % (int(chests[0].loot.get("gp", 0)) if not chests.is_empty() else 0))
	check(m.props.any(func(p): return str(p.k) == "cart"), "ambush: the party's cart lies wrecked on the road")
	# Several seeds: the strongbox often holds a magic item.
	var magic := 0
	for sd in 12:
		for o in _objs(_start_map("ambush", 100 + sd), "chest"):
			if o.loot.get("gear", []).any(func(e): return Inventory.is_magic(Data.item(str(e.get("id", ""))))):
				magic += 1
	check(magic >= 3, "ambush: the strongbox often holds magic (%d of 12)" % magic)
	_start_session(m)
	var s: Dictionary = Session.state
	var in_fight: Array = Session.engine.all_combatants().filter(func(c): return str(c.get("group", "")) == "ambush" and c.id in s.order)
	check(s.in_combat and not in_fight.is_empty() and _pcs().any(func(c): return c.id in s.order), "ambush: the fight starts as the game does (%d robbers in it)" % in_fight.size())
	check(str(s.log).contains("Ambush!") and str(s.log).contains("follow the road east"), "ambush: the log says what's happening and where to go")

func _start_wild() -> void:
	var m := _start_map("wild", 21)
	var st: Dictionary = m.stream
	var w := int(m.w)
	var r := Adventure.underdark_rect(st)
	check(r.size == Adventure.COMPLEX * MapStream.CHUNK and Adventure.chunk_terrain(st, r.position / MapStream.CHUNK + Vector2i(1, 1)) == "underdark", "wild: Underdark caves beside the start")
	check(Adventure.first_town(st).x < 0, "wild: the town lies the other way (chunk %s)" % str(Adventure.first_town(st)))
	var gnome: Array = _objs(m, "npc").filter(func(o): return str(o.get("role", "")) == "gnome")
	check(gnome.size() == 1 and str(gnome[0].nid) == "s:gnome", "wild: a gnome stands by the cave (%s)" % (str(gnome[0].name) if not gnome.is_empty() else "-"))
	# The rock is solid but for the mouth.
	var sealed := true
	for y in range(0, 30):
		for x in [r.position.x, r.position.x + 1]:
			var v := int(m.cells[y * w + x])
			if (y >= 9 and y <= 11) != (v != EngineBase.WALL):
				sealed = false
	check(sealed, "wild: a wall of rock with one way in")
	var cfg := Adventure.foe_config(st, Vector2i(2, 1), RandomNumberGenerator.new())
	check(str(cfg.habitat) == "underdark" and EncounterBuilder.pool(cfg, 400).all(func(x): return "underdark" in EncounterBuilder.habitats_of(x)), "wild: Underdark monsters live in the caves")
	# The caves: from the mouth you can walk to the far end.
	var cw := r.size.x
	var cells := PackedByteArray()
	cells.resize(r.size.x * r.size.y)
	for cy in Adventure.COMPLEX.y:
		for cx in Adventure.COMPLEX.x:
			var ch := MapStream.chunk(st, r.position.x / MapStream.CHUNK + cx, r.position.y / MapStream.CHUNK + cy)
			for y in MapStream.CHUNK:
				for x in MapStream.CHUNK:
					cells[(cy * MapStream.CHUNK + y) * cw + cx * MapStream.CHUNK + x] = ch.cells[y * MapStream.CHUNK + x]
	var seen := {Vector2i(0, 10): true}
	var q: Array = [Vector2i(0, 10)]
	var i := 0
	while i < q.size():
		var c: Vector2i = q[i]
		i += 1
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + d
			if n.x >= 0 and n.y >= 0 and n.x < cw and n.y < r.size.y and not seen.has(n) and not int(cells[n.y * cw + n.x]) in [EngineBase.WALL, EngineBase.PIT]:
				seen[n] = true
				q.append(n)
	check(seen.keys().any(func(c): return c.x >= cw - MapStream.CHUNK), "wild: the far caves can be reached on foot from the mouth (%d squares)" % seen.size())
	# The gnome's job.
	_start_session(m)
	var s: Dictionary = Session.state
	check(not s.in_combat and str(s.log).contains("Underdark") and str(s.log).contains("Talk"), "wild: the log points to the cave and the gnome")
	var g := Quests.npc_by_nid(s, "s:gnome")
	check(not g.is_empty() and Quests.npc_mark(s, g) == "!", "wild: the gnome has work (!)")
	if g.is_empty():
		return
	var hero: Dictionary = _pcs()[0]
	hero.pos = Session._fit_near(hero, g.pos + Vector2i(0, 1))
	Session.request({"type": "npc_talk", "cid": hero.id, "npc": "s:gnome"})
	var offers := Quests.offers(s, "s:gnome")
	check(offers.size() == 1 and str(offers[0].kind) == "delve" and Quests.goal_kind(offers[0]) == "fetch", "wild: talking to the gnome brings a mine delve")
	if offers.is_empty():
		return
	var dq: Dictionary = offers[0]
	var wp := Vector2i(int(dq.target.wpos[0]), int(dq.target.wpos[1]))
	check(r.has_point(wp) and wp.x >= r.position.x + MapStream.CHUNK * 2, "wild: what was left behind lies deep in the caves")
	var clan := str(Quests.start_npc(st, "gnome").clan)
	check(str(dq.title).begins_with("Down the %s Mines: " % clan) and str(dq.goal).contains("%s mines" % clan) and not str(dq.title).contains("Underdark"), "wild: the job is a mine delve, not the Underdark (%s)" % str(dq.title))
	var mch := MapStream.chunk(st, r.position.x / MapStream.CHUNK - 1, r.position.y / MapStream.CHUNK)
	check(mch.labels.any(func(l): return str(l.text) == "The %s Mines" % clan) and str(m.get("name", "")) == "The %s Mines" % clan, "wild: the mine's sign and the map are named for the gnome's clan (The %s Mines)" % clan)
	# The mine's deep way: a real stair down to the Upper Underdark in its deepest chunk.
	var hc := r.end / MapStream.CHUNK - Vector2i.ONE
	var deep: Array = Realms.crossings_at(st, hc).filter(func(x): return str(x.key).begins_with("w:"))
	check(deep.size() == 1 and str(deep[0].lower) == "underdark" and str(deep[0].here) == "upper", "wild: the mine's deepest chunk holds a way down to the Underdark")
	var hch := MapStream.chunk(st, hc.x, hc.y)
	check(hch.objects.any(func(o): return str(o.get("k", "")) == "descent" and str(o.get("cross", "")).begins_with("w:")), "wild: the way down stands in the mine")
	check(not dq.target.mids.is_empty() and not dq.reward.items.is_empty() and int(dq.reward.gp) > 0 and int(dq.reward.xp) > 0, "wild: guarded, and paid in gold, XP and an item (%s)" % Quests.reward_text(dq))
	check(str(dq.intro).contains(" ft ") and Quests.clean_quest(JSON.parse_string(JSON.stringify(dq))).kind == "delve", "wild: the gnome says where; the quest saves")
	Session.request({"type": "quest_accept", "cid": hero.id, "qid": str(dq.id), "npc": "s:gnome"})
	check(Quests.status_of(dq) == "active" and Quests.npc_mark(s, g) == "", "wild: taken on, the gnome waits")

func _start_camp() -> void:
	var m := _start_map("camp", 21)
	var st: Dictionary = m.stream
	var site := Vector2i(int(st.start.site[0]), int(st.start.site[1]))
	var home := Vector2(float(st.home[0]), float(st.home[1]))
	var d := Vector2(Adventure.site_center(st)).distance_to(home)
	check(Adventure.site_of(st, site) == "camp" and d >= 20.0 and d <= 55.0, "camp: a goblin camp %d squares from the start" % int(d))
	var t0 := Adventure.first_town(st)
	check(not Rect2i(t0, Vector2i(2, 2)).has_point(site) and Adventure.town_of(st, site) == Adventure.NO_TOWN, "camp: not in the town")
	var ch := MapStream.chunk(st, site.x, site.y)
	check(ch.get("hoard", Vector2i(-1, -1)).x >= 0 and ch.get("gates", []).size() == 2 and ch.props.any(func(p): return str(p.k) == "tent"), "camp: a palisade with two gates, tents and the chief's hoard")
	var grp := MapStream.chunk_group(st, site, ch)
	var mids: Array = grp.get("foes", []).map(func(f): return str(f.mid))
	check(mids.size() >= 3 and mids.all(func(x): return x in Adventure.GOBLINOIDS), "camp: a goblinoid war band (%s)" % ", ".join(mids))
	check(grp.get("foes", []).any(func(f): return str(f.get("name", "")) == Adventure.camp_chief(st)), "camp: led by %s" % Adventure.camp_chief(st))
	var party: Array = []
	for i in 4:
		party.append({"level": 1})
	var picks := {}
	for x in mids:
		picks[x] = int(picks.get(x, 0)) + 1
	var plist: Array = []
	for x in picks:
		plist.append({"mid": x, "count": picks[x]})
	var adj := int(EncounterBuilder.rate(plist, 4).adjusted)
	check(adj >= int(EncounterBuilder.thresholds(party)[2]), "camp: high risk, a hard-to-deadly fight for four level-1 heroes (%d XP adjusted)" % adj)
	check(grp.has("chest") and grp.chest.locked and grp.chest.loot.get("gear", []).any(func(e): return Inventory.is_magic(Data.item(str(e.get("id", ""))))) \
		and int(grp.chest.loot.gp) >= 40, "camp: high reward, a locked hoard with a magic item (%d gp)" % int(grp.get("chest", {}).get("loot", {}).get("gp", 0)))
	check(MapStream.chunk_group(st, site, ch).foes.size() == grp.foes.size(), "camp: the band comes out the same every time")
	var solo: Dictionary = st.duplicate(true)
	solo.psize = 1
	check(MapStream.chunk_group(solo, site, ch).foes.size() >= 1, "camp: a lone hero still finds a band there")
	# On the first map now, or when the camp comes into view.
	var whole := Rect2i(site * MapStream.CHUNK, Vector2i(MapStream.CHUNK, MapStream.CHUNK))
	var on_first := Rect2i(0, 0, int(m.w), int(m.h)).encloses(whole)
	check(on_first == (not m.monsters.is_empty()) and on_first == ("%d,%d" % [site.x, site.y] in st.spawned), "camp: its band is placed with the camp (on the first map: %s)" % str(on_first))
	_start_session(m, 4)
	var s: Dictionary = Session.state
	check(str(s.log).contains("goblin camp") and str(s.log).contains(Adventure.camp_chief(st)), "camp: the log points to the camp and its chief")
	# Walk toward it until it is on the map: the band is there.
	var hero: Dictionary = _pcs()[0]
	for step in 14:
		if Session.engine.all_combatants().any(func(c): return str(c.get("group", "")) == "camp"):
			break
		var target := Adventure.site_center(st) - Vector2i(int(s.stream.ox), int(s.stream.oy))
		var dv: Vector2i = target - hero.pos
		var to: Vector2i = hero.pos + Vector2i(clampi(dv.x, -6, 6), clampi(dv.y, -6, 6))
		Session.request({"type": "move", "cid": hero.id, "to": Session._fit_near(hero, to), "free": true})
	var band: Array = Session.engine.all_combatants().filter(func(c): return str(c.get("group", "")) == "camp")
	check(band.size() == grp.foes.size() and band.any(func(c): return str(c.name) == Adventure.camp_chief(st)), "camp: the war band is in the camp, chief and all (%d)" % band.size())
	var cc := Adventure.site_center(st) - Vector2i(int(s.stream.ox), int(s.stream.oy))
	check(s.objects.any(func(o): return str(o.k) == "chest" and o.get("locked", false) and Vector2(o.pos).distance_to(Vector2(cc)) <= Adventure.CAMP_R), "camp: the hoard is in the camp")

# ================================================================ riding in a fight (PHB p.198)

## A controlled mount moves on its rider's turn only: the fight doesn't take it for a party member outside it
## (who would walk freely, and join with a turn of its own).
func _mounted_fight() -> void:
	print("== riding in a fight that starts itself")
	_adventure_session(1)
	var st: Dictionary = Session.state
	var eng: CombatEngine = Session.engine
	Session.auto_monsters = false
	var hero: Dictionary = _pcs()[0]
	Session.request({"type": "set_ai", "cid": hero.id, "on": false})
	hero.pos = Vector2i(20, 25)
	var horse: Dictionary = eng.C(Session.add_monster("warhorse", Vector2i(21, 25)))
	horse.team = "party"
	check(eng.mount_up(hero, horse), "the hero is in the saddle")
	var gob := _goblin(hero.pos + Vector2i(8, 0), "M")
	gob.hp = 500
	gob.max_hp = 500
	gob.ai = false
	for i in 3:
		Session.request({"type": "set_ai", "cid": hero.id, "on": false})
	check(st.in_combat and st.get("fight_only", false) and hero.id in st.order, "the goblin in sight starts a fight")
	check(st.order.size() == 2 and not horse.id in st.order, "the horse gets no turn of its own (order of %d)" % st.order.size())
	# Between the rider's turns the horse stands still.
	st.turn = st.order.find(gob.id)
	eng.begin_turn(gob)
	var at: Vector2i = horse.pos
	Session.request({"type": "move", "cid": horse.id, "to": at + Vector2i(-3, 0), "free": false})
	check(horse.pos == at, "on the goblin's turn the horse can't be walked about")
	Session.request({"type": "action", "cid": horse.id, "aid": "dash", "params": {}})
	check(not horse.id in st.order, "nor does acting give it a turn")
	# On the rider's turn it moves its speed, once.
	st.turn = st.order.find(hero.id)
	eng.begin_turn(hero)
	Session.request({"type": "move", "cid": hero.id, "to": at + Vector2i(-6, 0), "free": false})
	check(horse.pos == at + Vector2i(-6, 0) and hero.pos == horse.pos and eng.move_left(hero) == 30, "on the rider's turn it carries the rider (%d ft left)" % eng.move_left(hero))
	at = horse.pos
	Session.request({"type": "move", "cid": horse.id, "to": at + Vector2i(0, 3), "free": false})
	check(horse.pos == at, "and has no free walk besides")
	# Joining goes through the rider, and a fight saved with the extra turn is put right.
	Session._join_initiative(horse)
	eng.join_initiative(horse)
	check(st.order.size() == 2 and not horse.id in st.order, "a ridden horse can't join by itself")
	st.order.append(horse.id)
	Session.request({"type": "set_ai", "cid": hero.id, "on": false})
	check(st.order.size() == 2 and eng.current().id == hero.id, "an old save's extra turn for the horse is taken away")
	st.order.erase(hero.id)
	st.turn = 0
	Session._join_initiative(horse)
	check(hero.id in st.order and not horse.id in st.order, "when the pair comes into a fight, only the rider rolls initiative")
	Session.request({"type": "dm_end_combat"})
