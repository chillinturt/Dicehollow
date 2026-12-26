extends Node
## Two-process test over ENet for familiars, steeds and mounts. Run one instance with "-- server" and another
## with "-- client". The player's wizard casts Find Familiar (an owl, 10 gp) and Phantom Steed as rituals,
## moves the owl, mounts the steed and rides it; the DM hands her a mastiff with the owner picker; in a fight
## the steed moves on her turn (100 ft, with its Dash on her hotbar) while the owl takes its own turn; then
## the DM hurts the steed and it begins to fade.

const PORT := 7793

var net_bad := 0   # checks that failed: the process exits 1

func _ready() -> void:
	var role := OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "server"
	if role == "server":
		await _server()
	else:
		await _client()
	get_tree().quit(1 if net_bad > 0 else 0)

func _wizard() -> Dictionary:
	var ch := Rules.new_character()
	# No id: nothing is written to this machine's saved characters.
	ch.merge({"name": "Netrider", "race": "human", "background": "sage",
		"base_scores": {"str": 8, "dex": 14, "con": 14, "int": 16, "wis": 12, "cha": 10},
		"classes": [{"id": "wizard", "level": 5, "subclass": "evocation"}],
		"spells": {"wizard": ["fire_bolt", "light", "mage_hand", "prestidigitation", "magic_missile", "shield", "misty_step", "phantom_steed"]},
		"spellbook": ["find_familiar", "magic_missile", "shield", "mage_armor", "detect_magic", "misty_step", "phantom_steed"]}, true)
	Inventory.ensure(ch)
	return ch

func _wait(cond: Callable, tenths := 100) -> bool:
	for i in tenths:
		if cond.call():
			return true
		await get_tree().create_timer(0.1).timeout
	return cond.call()

func _server() -> void:
	var fails := 0
	var say := func(ok: bool, what: String) -> bool:
		print("[server] %s %s" % ["ok  " if ok else "FAIL", what])
		net_bad += int(not ok)
		return ok
	Session.host("DM", "CompanionTest", PORT, 40, 14)
	Session.auto_monsters = false
	await _wait(func(): return Session.players.size() > 1)
	var pid := ""
	var peer := 0
	for c in Session.engine.all_combatants():
		if c.kind == "pc" and int(c.owner) != 1:
			pid = c.id
			peer = int(c.owner)
	if pid == "":
		print("[server] NET COMPANION FAIL (no player joined)")
		net_bad += 1
		return
	var eng: CombatEngine = Session.engine
	var me: Dictionary = eng.C(pid)
	me.coins = {"gp": 25}
	Session._broadcast([])
	# 1. Find Familiar: the player's owl.
	var fam := func() -> Dictionary:
		var l: Array = eng.companions_of(eng.C(pid), "familiar")
		return l[0] if not l.is_empty() else {}
	var got: bool = await _wait(func(): return not fam.call().is_empty())
	var owl: Dictionary = fam.call()
	if not say.call(got and int(owl.get("owner", 0)) == peer and str(owl.get("monster_id", "")) == "owl" and str(owl.get("type", "")) == "fey", "the player's Find Familiar made a fey owl she owns"): fails += 1
	if not say.call(int(eng.C(pid).coins.get("gp", 0)) == 15 and int(Session.sheets[pid].get("coins", {}).get("gp", 0)) == 15, "10 gp left her purse, on the map and on her sheet"): fails += 1
	var home: Vector2i = owl.get("pos", Vector2i.ZERO)
	got = await _wait(func(): return fam.call().get("pos", home) != home)
	if not say.call(got, "she moved the owl herself"): fails += 1
	# 2. Phantom Steed: cast, mounted, ridden.
	var steed_of := func() -> Dictionary:
		var l: Array = eng.companions_of(eng.C(pid), "phantom")
		return l[0] if not l.is_empty() else {}
	got = await _wait(func(): return not steed_of.call().is_empty())
	var ps: Dictionary = steed_of.call()
	if not say.call(got and int(ps.get("speed", 0)) == 100 and int(ps.get("owner", 0)) == peer and int(ps.get("sz", 0)) == 2, "her Phantom Steed appeared: Large, speed 100, hers"): fails += 1
	got = await _wait(func(): return str(eng.C(pid).get("mount", "")) == str(ps.get("id", "?")))
	if not say.call(got, "she mounted it"): fails += 1
	var start: Vector2i = ps.get("pos", Vector2i.ZERO)
	got = await _wait(func(): return ps.get("pos", start) != start)
	if not say.call(got and eng.C(pid).pos == ps.pos, "moving her character moved the steed, with her on it"): fails += 1
	# 3. The owner picker for any creature: a mastiff handed to the player.
	Session.request({"type": "dm_place_monster", "mid": "mastiff", "at": Vector2i(6, 10), "team": "party"})
	var dog: Dictionary = {}
	for o in eng.all_combatants():
		if str(o.get("monster_id", "")) == "mastiff":
			dog = o
	Session.request({"type": "dm_owner", "cid": dog.id, "owner": peer})
	got = await _wait(func(): return dog.pos != Vector2i(6, 10))
	if not say.call(got and int(dog.owner) == peer, "the DM handed her a mastiff and she moved it"): fails += 1
	# 4. A fight: the steed has no turn of its own, the owl does; she rides 100 ft on her turn.
	var gid: String = Session.add_monster("goblin", Vector2i(38, 12))
	eng.C(gid).hp = 200
	eng.C(gid).max_hp = 200
	Session.request({"type": "dm_start_combat"})
	if not say.call(pid in Session.state.order and not ps.id in Session.state.order and owl.id in Session.state.order and dog.id in Session.state.order, "initiative: the rider, the owl and the dog, but not the ridden steed"): fails += 1
	# Run the turns until hers has come and gone (the DM ends everyone else's; she ends her own and the owl's).
	var before: Vector2i = ps.pos
	var rode := false
	for i in 200:
		await get_tree().create_timer(0.1).timeout
		var cur: Dictionary = eng.current()
		if cur.is_empty():
			break
		if ps.pos != before:
			rode = true
		if rode and owl.has("turn_round") and cur.id == gid:
			break
		if int(cur.owner) == 1:
			Session.request({"type": "dm_next_turn"})
	if not say.call(rode and eng.cheb(before, ps.pos) >= 8, "on her turn she rode the steed %d ft" % (eng.cheb(before, ps.pos) * 5)): fails += 1
	if not say.call(int(Session.state.round) >= 1 and Session.state.in_combat, "and the fight went on"): fails += 1
	# 5. The steed is hurt: it begins to fade under her.
	Session.request({"type": "dm_hp", "cid": ps.id, "amount": -1})
	if not say.call(ps.get("fading", false) and not ps.dead and str(eng.C(pid).get("mount", "")) == str(ps.id), "one point of damage: the Phantom Steed begins to fade, with her still on it"): fails += 1
	await get_tree().create_timer(1.0).timeout   # let the player see it fading
	Session.request({"type": "dm_end_combat"})
	if not say.call(not Session.state.combatants.has(ps.id) and not eng.C(pid).has("mount"), "when the fight ends it is gone and she stands on her own feet"): fails += 1
	net_bad += int(not (fails == 0))
	print("[server] NET COMPANION ", "OK" if fails == 0 else "FAIL (%d)" % fails)
	await get_tree().create_timer(1.5).timeout

func _client() -> void:
	await get_tree().create_timer(0.8).timeout
	Session.join("127.0.0.1", PORT, "Alice", _wizard())
	var step := 0
	var saw_forms := false
	var saw_dash := false
	var saw_fade := false
	var rode_turn := false
	var owl_turn := false
	var down := false
	for i in 500:
		await get_tree().create_timer(0.1).timeout
		if multiplayer.multiplayer_peer == null or Session.state.is_empty():
			continue
		var eng: CombatEngine = Session.engine
		var me: Dictionary = {}
		for c in Session.state.get("combatants", {}).values():
			if c.kind == "pc" and int(c.owner) == Session.my_peer():
				me = c
		if me.is_empty():
			continue
		var fams: Array = eng.companions_of(me, "familiar")
		var steeds: Array = eng.companions_of(me, "phantom")
		match step:
			0:
				# Wait for the DM's gold, then cast the ritual with a form and a spirit picked.
				var a: Dictionary = eng.find_action(me, "rit:find_familiar")
				if not a.is_empty() and a.enabled and int(me.get("coins", {}).get("gp", 0)) == 25:
					saw_forms = a.get("choices", []).size() == 15 and a.get("choices2", []).size() == 3
					Session.request({"type": "action", "cid": me.id, "aid": "rit:find_familiar", "params": {"cell": me.pos + Vector2i(0, 2), "opts": {"form": "owl", "spirit": "fey"}}})
					step = 1
			1:
				if not fams.is_empty() and int(fams[0].owner) == Session.my_peer():
					print("[client] my familiar: %s (%s)" % [fams[0].name, fams[0].type])
					Session.request({"type": "move", "cid": fams[0].id, "to": fams[0].pos + Vector2i(3, 3)})
					Session.request({"type": "action", "cid": me.id, "aid": "rit:phantom_steed", "params": {"cell": me.pos + Vector2i(1, 0)}})
					step = 2
			2:
				if not steeds.is_empty():
					var ma: Dictionary = eng.find_action(me, "mount:" + str(steeds[0].id))
					print("[client] my steed: %s, speed %d; mount action enabled: %s" % [steeds[0].name, int(steeds[0].speed), str(ma.get("enabled", false))])
					Session.request({"type": "action", "cid": me.id, "aid": "mount:" + str(steeds[0].id), "params": {}})
					step = 3
			3:
				if not eng.mount_of(me).is_empty():
					Session.request({"type": "move", "cid": me.id, "to": me.pos + Vector2i(6, 0)})
					step = 4
			4:
				for o in Session.state.combatants.values():
					if str(o.get("monster_id", "")) == "mastiff" and int(o.owner) == Session.my_peer():
						Session.request({"type": "move", "cid": o.id, "to": o.pos + Vector2i(2, 0)})
						step = 5
			5:
				if Session.state.in_combat:
					var cur: Dictionary = eng.current()
					if cur.get("id", "") == me.id and not rode_turn:
						saw_dash = eng.get_actions(me).any(func(x): return str(x.name) == "Phantom Steed: Dash" and x.enabled) and eng.move_left(me) == 100
						var reach: Dictionary = eng.reachable(me, eng.move_budget(me))
						var best: Vector2i = me.pos
						for cell in reach:
							if not reach[cell].get("occupied", false) and int(reach[cell].cost) == 100 and cell.x > best.x:
								best = cell
						print("[client] my turn in the saddle: %d ft to spend, riding to %s" % [eng.move_left(me), str(best)])
						Session.request({"type": "move", "cid": me.id, "to": best})
						Session.request({"type": "end_turn"})
						rode_turn = true
					elif int(cur.get("owner", 0)) == Session.my_peer() and cur.get("id", "") != me.id:
						if cur.get("familiar", false):
							owl_turn = true
							Session.request({"type": "action", "cid": cur.id, "aid": "dodge", "params": {}})
						Session.request({"type": "end_turn"})
						await get_tree().create_timer(0.3).timeout
				if not steeds.is_empty() and steeds[0].get("fading", false):
					saw_fade = true
				if rode_turn and saw_fade and not Session.state.in_combat and steeds.is_empty() and not me.has("mount"):
					down = true
					break
	print("[client] form picker offered 15 forms and 3 spirits: ", saw_forms)
	print("[client] in the saddle: 100 ft and the steed's Dash on my hotbar: ", saw_dash, "; my owl took its own turn: ", owl_turn)
	print("[client] saw the steed fade: ", saw_fade, "; set down at the end: ", down)
	net_bad += int(not (step == 5 and saw_forms and saw_dash and rode_turn and owl_turn and saw_fade and down))
	print("[client] NET COMPANION CLIENT ", "OK" if step == 5 and saw_forms and saw_dash and rode_turn and owl_turn and saw_fade and down else "FAIL (step %d)" % step)
	await get_tree().create_timer(0.5).timeout
