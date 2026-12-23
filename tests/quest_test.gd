extends Node
## NPCs and quests (Quests): Adventure towns' people (a leader by the bounty board, an innkeeper, a farmer, a
## merchant), talking, the four kinds of work they give (bounties, beast trouble, recovering an item, carrying
## a parcel to another town), quest monsters placed when the party nears the goal, goals tracked, rewards paid
## (gold shared, items, bonus XP), cooldowns, giving up; the DM's NPCs (placing, editing, hiding, the library)
## and quests (writing, running, completing); saving; what players' machines are sent.
## Run: Godot --headless --path . res://tests/quest_test.tscn

var errors := 0

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func _ready() -> void:
	_town_people()
	_adventure_quests()
	_dropped_chest()
	_dm_quests()
	_saving_and_players()
	print("QUESTS DONE errors=%d" % errors)
	get_tree().quit(1 if errors > 0 else 0)

# ---------------------------------------------------------------- helpers

func _o(st: Dictionary) -> Vector2i:
	return Vector2i(-int(st.stream.ox), -int(st.stream.oy)) if st.get("stream", {}).has("ox") else Vector2i.ZERO

func _open_near(st: Dictionary, p: Vector2i, avoid := {}) -> Vector2i:
	for r in 30:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var q := p + Vector2i(dx, dy)
				if q.x >= 1 and q.y >= 1 and q.x < st.w - 1 and q.y < st.h - 1 and st.cells[q.y * st.w + q.x] == EngineBase.FLOOR \
						and Session.engine.creature_at(q).is_empty() and MapObjects.at(st, q).is_empty() and not avoid.has(q):
					return q
	return p

func _pcs() -> Array:
	return Session.engine.all_combatants().filter(func(c): return c.kind == "pc")

func _clear_monsters() -> void:
	for c in Session.engine.all_combatants():
		if c.kind != "pc":
			Session.state.combatants.erase(c.id)

func _adventure_session(n_pcs := 2) -> void:
	Session.start_offline("DM", 20, 12)
	for i in n_pcs:
		Session.add_character(CharacterStore.premades()[i], 1)
	var m := MapGenerator.generate({"terrain": "forest", "seed": 3, "w": 70, "h": 50, "adventure": true, "include_monsters": false,
		"obstacles": 0.0, "cover": 0.0, "difficult": 0.0, "water": 0.0, "pits": 0.0, "interactables": 0.0, "light": "bright", "endless_max": 160})
	Session.request({"type": "dm_load_map", "map": m})
	Session.state.stream.on = false
	_clear_monsters()

## Put Adventure NPC (town `t`, `role`) on the map at `p` (as the chunk would).
func _put_npc(t: Vector2i, role: String, p: Vector2i) -> Dictionary:
	var data := Quests.town_npc(Session.state.stream, t, role)
	var o := MapObjects.make("board" if role == "board" else "npc", p, EngineBase.FLOOR)
	Quests.clean_npc_into(o, data)
	return MapObjects.place(Session.engine, o)

func _kill_quest_monsters(qid: String) -> int:
	var n := 0
	for c in Session.engine.all_combatants():
		if str(c.get("quest", "")) == qid:
			c.hp = 0
			c.dead = true
			n += 1
	return n

func _gold(c: Dictionary) -> int:
	return Inventory.wealth_cp(Inventory.coins(c))

# ---------------------------------------------------------------- the town's people

func _town_people() -> void:
	print("== town people")
	var m := MapGenerator.generate({"terrain": "forest", "seed": 12, "w": 40, "h": 30, "adventure": true, "include_monsters": false})
	var st: Dictionary = m.stream
	var t0 := Adventure.first_town(st)
	var all: Array = []
	for d in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
		var ch := MapStream.chunk(st, t0.x + d.x, t0.y + d.y)
		for o in ch.objects:
			if MapObjects.KINDS.get(str(o.k), {}).get("npc", false):
				o.chunk = ch
				all.append(o)
	var roles := {}
	for o in all:
		roles[str(o.role)] = o
	for role in ["board", "leader", "innkeeper", "merchant", "farmer"]:
		check(roles.has(role), "the first town has a %s" % role)
	var ok_cells := true
	for o in all:
		var cell: int = o.chunk.cells[int(o.y) * MapStream.CHUNK + int(o.x)]
		if (str(o.k) == "board") != (cell == EngineBase.WALL) or (str(o.k) == "npc" and cell != EngineBase.FLOOR):
			ok_cells = false
	check(ok_cells, "people stand on open ground, the board is solid")
	if roles.has("leader"):
		var l: Dictionary = roles.leader
		check(str(l.nid) == "t%d,%d:leader" % [t0.x, t0.y] and str(l.name) != "" and str(l.title) != "" and str(l.greet) != "" and str(l.story) != "",
			"the leader has a name, a title, a greeting and a story (%s)" % Quests.npc_name(l))
		check(str(l.town) == Adventure.town_name(st, t0), "the leader belongs to the town")
		check(Quests.town_npc(st, t0, "leader").name == l.name, "townsfolk are the same every time (same seed)")
	if roles.has("board"):
		check(str(roles.board.greet).find(Quests.npc_name(roles.leader)) >= 0, "the board says who posted its notices")
	# The innkeeper stands inside the inn.
	var inn_ok := false
	for site in MapStream.chunk(st, t0.x, t0.y).sites:
		if str(site.kind) == "inn" and roles.has("innkeeper") and Rect2i(site.rect).has_point(Vector2i(int(roles.innkeeper.x), int(roles.innkeeper.y))):
			inn_ok = true
	check(inn_ok, "the innkeeper is inside the inn")
	# No NPCs outside towns.
	var wild := 0
	for cx in range(t0.x - 6, t0.x - 2):
		for o in MapStream.chunk(st, cx, t0.y + 3).objects:
			# (Road wardens, hermits, pedlars and things to use at minor sites aside: world generation 7.)
			if MapObjects.KINDS.get(str(o.k), {}).get("npc", false) and str(o.get("nid", "")).begins_with("t"):
				wild += 1
	check(wild == 0, "no townsfolk stand out in the wild")

# ---------------------------------------------------------------- Adventure quests

func _adventure_quests() -> void:
	print("== adventure quests")
	_adventure_session(2)
	var st: Dictionary = Session.state
	var t0 := Adventure.first_town(st.stream)
	var pcs := _pcs()
	var hero: Dictionary = pcs[0]
	var mate: Dictionary = pcs[1]
	hero.pos = _open_near(st, _o(st) + Vector2i(20, 25))
	mate.pos = _open_near(st, hero.pos + Vector2i(0, 2))
	# --- beast trouble (the farmer)
	var farmer := _put_npc(t0, "farmer", _open_near(st, hero.pos + Vector2i(8, 0)))
	check(Quests.npc_mark(st, farmer) == "!", "a farmer who hasn't spoken yet has a ! over the head")
	# The DM may listen in from anywhere (and that makes the farmer think up the job).
	Session.request({"type": "npc_talk", "cid": hero.id, "npc": str(farmer.nid)})
	check(Quests.offers(st, str(farmer.nid)).size() == 1, "the DM can talk with anyone from anywhere")
	Quests.list(st).clear()
	st.erase("quest_npc")
	hero.owner = 2
	Session._handle(2, {"type": "npc_talk", "cid": hero.id, "npc": str(farmer.nid)})
	check(Quests.offers(st, str(farmer.nid)).is_empty(), "a player too far away gets no offer")
	hero.pos = _open_near(st, farmer.pos + Vector2i(-1, 0))
	check(Quests.in_reach(Session.engine, hero, farmer), "standing next to the farmer: in reach")
	Session._handle(2, {"type": "npc_talk", "cid": hero.id, "npc": str(farmer.nid)})
	var offs := Quests.offers(st, str(farmer.nid))
	check(offs.size() == 1, "the farmer offers one job")
	if offs.is_empty():
		return
	var q: Dictionary = offs[0]
	# Calm wilds: with a den or an empty farmstead nearby the farmer sends the party there (a set piece). Check that,
	# then mark the site visited and ask again until the job is beasts out in the wilds (what the rest tests).
	var site_jobs := 0
	while str(q.get("target", {}).get("site", "")) != "" and site_jobs < 6:
		site_jobs += 1
		if site_jobs == 1:
			check(str(q.kind) == "beasts" and Quests.goal_kind(q) == "kill" and int(q.get("danger", 0)) >= 1 and q.target.wpos is Array,
				"beast trouble at a den or farmstead: a set piece to clear (%s)" % str(q.target.site_name))
		if not st.stream.get("minor", null) is Dictionary:
			st.stream.minor = {}
		var rec: Dictionary = st.stream.minor.get(str(q.target.site), {})
		rec.spawned = true
		st.stream.minor[str(q.target.site)] = rec
		Quests.list(st).clear()
		st.erase("quest_npc")
		Session._handle(2, {"type": "npc_talk", "cid": hero.id, "npc": str(farmer.nid)})
		offs = Quests.offers(st, str(farmer.nid))
		if offs.is_empty():
			check(false, "the farmer still has a job once the den is cleared")
			return
		q = offs[0]
	check(str(q.kind) == "beasts" and Quests.goal_kind(q) == "kill" and not q.target.get("mids", []).is_empty(), "beast trouble: monsters to kill (%s)" % str(q.target.mids))
	check(q.target.mids.all(func(mm): return str(Data.monster(str(mm[0])).get("type", "")) == "beast"), "the beasts are beasts")
	check(q.target.mids.all(func(mm): return not str(mm[0]) in Quests.TAME), "and not tame ones (%s)" % Quests._group_text(q.target.mids))
	check(int(q.reward.gp) > 0 and int(q.reward.xp) > 0, "it pays gold and bonus XP (%s)" % Quests.reward_text(q))
	check(str(q.intro).length() > 80 and str(q.intro).find(str(q.reward.gp)) >= 0, "the farmer explains, in the world's words, with the pay")
	check(Quests.direction_text(st, q, hero).begins_with("about"), "the quest log says where: %s" % Quests.direction_text(st, q, hero))
	Session._handle(2, {"type": "npc_talk", "cid": hero.id, "npc": str(farmer.nid)})
	check(Quests.offers(st, str(farmer.nid)).size() == 1, "talking again doesn't pile up offers")
	Session._handle(2, {"type": "quest_accept", "cid": hero.id, "qid": str(q.id), "npc": str(farmer.nid)})
	check(Quests.status_of(q) == "active", "taking it on: under way")
	check(Quests.npc_mark(st, farmer) == "", "no ! while the job is under way")
	# The goal comes onto the map: its monsters appear there.
	var goal := _open_near(st, hero.pos + Vector2i(12, 0))
	q.target.wpos = [goal.x + int(st.stream.ox), goal.y + int(st.stream.oy)]
	check(Quests.target_cell(st, q) == goal, "the goal's cell on the map")
	# The world map marks it (Quests.map_marks / WorldMapPanel).
	check(str(q.target.get("realm", "?")) == Realms.realm_of(st.stream), "the quest knows its realm (%s)" % str(q.target.get("realm", "none")))
	var mk := Quests.map_marks(st).filter(func(m): return m.qid == str(q.id))
	check(mk.size() == 1 and mk[0].what == "goal" and mk[0].at == Vector2i(int(q.target.wpos[0]), int(q.target.wpos[1])), "the world map marks the goal (%s)" % str(mk))
	q.target.realm = "underdark"
	check(Quests.map_marks(st).filter(func(m): return m.qid == str(q.id)).is_empty() and Quests.target_cell(st, q).x < 0, "a goal in another realm isn't marked here")
	q.target.realm = Realms.realm_of(st.stream)
	var wmp := WorldMapPanel.new(func(): return {}, func(): return str(hero.id))
	wmp.size = Vector2(800, 600)
	add_child(wmp)
	var groups := wmp.quest_marks()
	check(groups.any(func(g2): return g2.what == "goal" and str(q.title) in g2.titles), "the 🌍 Map window draws it")
	var note := wmp._quest_note(Vector2i(int(q.target.wpos[0]), int(q.target.wpos[1])))
	check(note.contains(str(q.title)), "hovering it names the quest:%s" % note)
	wmp.queue_free()
	Session.request({"type": "set_ai", "cid": hero.id, "on": false})
	var qm: Array = Session.engine.all_combatants().filter(func(c): return str(c.get("quest", "")) == str(q.id))
	var want := 0
	for mm in q.target.mids:
		want += int(mm[1])
	check(qm.size() == want and q.target.spawned, "its monsters are put down near the goal (%d of %d)" % [qm.size(), want])
	check(qm.all(func(c): return str(c.group) == "q" + str(q.id)), "they are one group (they fight together)")
	# One wanders off the map with its ground: the group comes back later.
	Quests.creature_gone(st, qm[0])
	check(not q.target.spawned, "a living quest monster that leaves the map: the group is placed again next time")
	q.target.spawned = true
	if st.in_combat:
		Session.engine.end_combat()
	_kill_quest_monsters(str(q.id))
	Session.request({"type": "set_ai", "cid": hero.id, "on": false})
	check(Quests.status_of(q) == "ready", "all dead: ready to hand in")
	check(Quests.npc_mark(st, farmer) == "?", "a ? over the farmer")
	var hk := Quests.map_marks(st).filter(func(m): return m.qid == str(q.id))
	check(hk.size() == 1 and hk[0].what == "hand_in" and hk[0].at == farmer.pos - _o(st), "the world map marks where to hand it in (%s)" % str(hk))
	var g0 := _gold(hero)
	var g1 := _gold(mate)
	var xp0 := int(Session.sheets[hero.id].get("xp", 0))
	Session._handle(2, {"type": "quest_turn_in", "cid": hero.id, "qid": str(q.id), "npc": str(farmer.nid)})
	check(Quests.status_of(q) == "done", "handed in: done")
	var paid: int = (_gold(hero) - g0) + (_gold(mate) - g1)
	var items_gp := 0
	check(paid == int(q.reward.gp) * 100, "the gold is paid (%d cp of %d gp)" % [paid, int(q.reward.gp)])
	check(_gold(mate) > g1, "and shared with the rest of the party")
	check(int(Session.sheets[hero.id].get("xp", 0)) > xp0, "bonus XP on top")
	check(Quests.npc_mark(st, farmer) == "", "after paying, the farmer has nothing (until a long rest)")
	Session._handle(2, {"type": "npc_talk", "cid": hero.id, "npc": str(farmer.nid)})
	check(Quests.offers(st, str(farmer.nid)).is_empty(), "no new job straight away")
	st.clock = int(st.get("clock", 0)) + Quests.COOLDOWN + 1
	Session._handle(2, {"type": "npc_talk", "cid": hero.id, "npc": str(farmer.nid)})
	check(Quests.offers(st, str(farmer.nid)).size() == 1, "a long rest later: new work")
	if items_gp:
		pass
	# --- bounties (the board, paid by the leader)
	var board := _put_npc(t0, "board", _open_near(st, hero.pos + Vector2i(0, -3)))
	var leader := _put_npc(t0, "leader", _open_near(st, board.pos + Vector2i(1, 0)))
	hero.pos = _open_near(st, board.pos + Vector2i(0, 1))
	Session._handle(2, {"type": "npc_talk", "cid": hero.id, "npc": str(board.nid)})
	# (Beside them, a notice to clear a lair nearby, if there is one: see lair_test.)
	var lair_notes: Array = Quests.offers(st, str(board.nid)).filter(func(q): return str(q.kind) == "lair")
	check(lair_notes.size() <= 1, "at most one lair notice on the board (%d)" % lair_notes.size())
	var bounties: Array = Quests.offers(st, str(board.nid)).filter(func(q): return str(q.kind) != "lair")
	var bsize := Quests.board_size(st, board)
	check(bounties.size() == bsize, "the bounty board holds %d notices (%d)" % [bsize, bounties.size()])
	check(bounties.size() == bsize and str(bounties[0].intro) != str(bounties[1].intro), "different notices")
	# The pay a giver names is the pay you get, whatever the quest (many made up to cover items in rewards).
	var said_ok := true
	var with_items := 0
	for i in 40:
		var gq := Quests.generate(st, [farmer, board][i % 2])
		if gq.is_empty():
			continue
		if not gq.reward.items.is_empty():
			with_items += 1
		if str(gq.intro).find("%d gp" % int(gq.reward.gp)) < 0:
			said_ok = false
	check(said_ok and with_items > 0, "what the giver promises matches the reward (%d of 40 with items)" % with_items)
	if bounties.size() >= 1:
		var b: Dictionary = bounties[0]
		check(str(b.kind) == "bounty" and str(b.target.boss) != "" and str(b.title).find(str(b.target.boss)) >= 0, "a bounty names its quarry: %s" % str(b.title))
		check(str(b.intro).begins_with("[b]WANTED") and str(b.intro).find(Quests.npc_name(leader)) >= 0, "the notice says who pays")
		check(str(leader.nid) in b.at, "the leader takes bounties in")
		Session._handle(2, {"type": "quest_accept", "cid": hero.id, "qid": str(b.id), "npc": str(board.nid)})
		var bg := _open_near(st, hero.pos + Vector2i(14, 3))
		b.target.wpos = [bg.x + int(st.stream.ox), bg.y + int(st.stream.oy)]
		Session.request({"type": "set_ai", "cid": hero.id, "on": false})
		var named: Array = Session.engine.all_combatants().filter(func(c): return str(c.get("quest", "")) == str(b.id) and str(c.name) == str(b.target.boss))
		check(named.size() == 1, "the quarry is on the map under its name")
		if st.in_combat:
			Session.engine.end_combat()
		_kill_quest_monsters(str(b.id))
		Session.request({"type": "set_ai", "cid": hero.id, "on": false})
		hero.pos = _open_near(st, leader.pos + Vector2i(0, 1))
		Session._handle(2, {"type": "quest_turn_in", "cid": hero.id, "qid": str(b.id), "npc": str(leader.nid)})
		check(Quests.status_of(b) == "done", "the leader pays the bounty")
		Session._handle(2, {"type": "npc_talk", "cid": hero.id, "npc": str(board.nid)})
		check(Quests.offers(st, str(board.nid)).filter(func(q): return str(q.kind) != "lair").size() == Quests.board_size(st, board), "the board puts up a new notice at once")
	# --- recover an item (the innkeeper)
	var inn := _put_npc(t0, "innkeeper", _open_near(st, hero.pos + Vector2i(-4, 0)))
	hero.pos = _open_near(st, inn.pos + Vector2i(1, 0))
	Session._handle(2, {"type": "npc_talk", "cid": hero.id, "npc": str(inn.nid)})
	var rq: Array = Quests.offers(st, str(inn.nid))
	# Calm wilds: a wreck or a den nearby is where the goods went (its chest comes with the site); mark it visited and
	# ask again for the job out in the wilds, which the rest of this tests.
	var tries := 0
	while not rq.is_empty() and str(rq[0].get("target", {}).get("site", "")) != "" and tries < 6:
		tries += 1
		if tries == 1:
			check(Quests.goal_kind(rq[0]) == "fetch" and int(rq[0].get("danger", 0)) >= 1, "the goods went to a set piece: %s" % str(rq[0].target.get("site_name", rq[0].target.site)))
		if not st.stream.get("minor", null) is Dictionary:
			st.stream.minor = {}
		var srec: Dictionary = st.stream.minor.get(str(rq[0].target.site), {})
		srec.spawned = true
		st.stream.minor[str(rq[0].target.site)] = srec
		Quests.list(st).clear()
		st.erase("quest_npc")
		Session._handle(2, {"type": "npc_talk", "cid": hero.id, "npc": str(inn.nid)})
		rq = Quests.offers(st, str(inn.nid))
	check(rq.size() == 1 and Quests.goal_kind(rq[0]) == "fetch" and str(rq[0].target.item) != "", "the innkeeper knows of something to recover")
	if not rq.is_empty():
		var r: Dictionary = rq[0]
		Session._handle(2, {"type": "quest_accept", "cid": hero.id, "qid": str(r.id), "npc": str(inn.nid)})
		var rg := _open_near(st, hero.pos + Vector2i(-12, 6))
		r.target.wpos = [rg.x + int(st.stream.ox), rg.y + int(st.stream.oy)]
		Session.request({"type": "set_ai", "cid": hero.id, "on": false})
		check(Quests.item_on_map(st, str(r.id)), "a chest near the goal holds the item")
		if st.in_combat:
			Session.engine.end_combat()
		_kill_quest_monsters(str(r.id))
		var chest: Dictionary = {}
		for o in MapObjects.list(st):
			for gg in o.get("loot", {}).get("gear", []):
				if str(gg.get("quest", "")) == str(r.id):
					chest = o
		check(Quests.status_of(r) == "active", "killing the guards isn't enough: bring the item")
		if not chest.is_empty():
			MapObjects.take_loot(Session.engine, mate, chest.loot, chest.pos)
			chest.loot = {}
		Session.request({"type": "set_ai", "cid": hero.id, "on": false})
		check(Quests.status_of(r) == "ready" and Quests.carrier(Session.engine, str(r.id)) == mate, "someone in the party carries it: ready")
		var ent: Dictionary = Quests._quest_entry(mate, str(r.id))
		check(Inventory.display_name(ent) == str(r.target.item), "it shows under its own name (%s)" % Inventory.display_name(ent))
		check(Inventory.apply_op(mate, {"op": "sell", "uid": str(ent.get("uid", ""))}, {"shop": {"open": true, "kind": "general", "markup": 100, "buyback": 50}}) != "",
			"no shop buys a quest item")
		Session._handle(2, {"type": "quest_turn_in", "cid": hero.id, "qid": str(r.id), "npc": str(inn.nid)})
		check(Quests.status_of(r) == "done" and Quests.carrier(Session.engine, str(r.id)).is_empty(), "handed in: the item goes back to its owner")
	# --- deliver a parcel to another town (the merchant)
	var merch := _put_npc(t0, "merchant", _open_near(st, hero.pos + Vector2i(3, 3)))
	hero.pos = _open_near(st, merch.pos + Vector2i(-1, 0))
	Session._handle(2, {"type": "npc_talk", "cid": hero.id, "npc": str(merch.nid)})
	var dq: Array = Quests.offers(st, str(merch.nid))
	var other := Quests._other_town(st.stream, t0)
	if other == Adventure.NO_TOWN:
		check(dq.is_empty(), "no other town near: no parcels to carry")
	else:
		check(dq.size() == 1 and Quests.goal_kind(dq[0]) == "deliver", "the merchant has a parcel for %s" % Adventure.town_name(st.stream, other))
		if not dq.is_empty():
			var d: Dictionary = dq[0]
			check(str(d.target.to) == "t%d,%d:merchant" % [other.x, other.y] and str(d.target.to_town) == Adventure.town_name(st.stream, other), "it goes to that town's merchant")
			Session._handle(2, {"type": "quest_accept", "cid": hero.id, "qid": str(d.id), "npc": str(merch.nid)})
			check(Quests.carrier(Session.engine, str(d.id)) == hero, "whoever takes it on carries the parcel")
			# Giving up hands the parcel back.
			Session._handle(2, {"type": "quest_abandon", "cid": hero.id, "qid": str(d.id)})
			check(Quests.status_of(d) == "offered" and Quests.carrier(Session.engine, str(d.id)).is_empty(), "giving up: back on offer, the parcel handed back")
			Session._handle(2, {"type": "quest_accept", "cid": hero.id, "qid": str(d.id), "npc": str(merch.nid)})
			Session._handle(2, {"type": "quest_turn_in", "cid": hero.id, "qid": str(d.id), "npc": str(merch.nid)})
			check(Quests.status_of(d) == "active", "the sender won't take the parcel back as delivered")
			var recv := _put_npc(other, "merchant", _open_near(st, hero.pos + Vector2i(0, 4)))
			check(Quests.npc_mark(st, recv) == "?", "the person it's for has a ?")
			hero.pos = _open_near(st, recv.pos + Vector2i(1, 0))
			var gd := _gold(hero) + _gold(mate)
			Session._handle(2, {"type": "quest_turn_in", "cid": hero.id, "qid": str(d.id), "npc": str(recv.nid)})
			check(Quests.status_of(d) == "done" and Quests.carrier(Session.engine, str(d.id)).is_empty(), "delivered: done, the parcel is gone")
			check(_gold(hero) + _gold(mate) - gd >= int(d.reward.gp) * 100, "the receiver pays")
	# --- moving around people
	var p0: Vector2i = farmer.pos
	var reach := Session.engine.reachable(hero, 9999)
	check(reach.has(p0) and reach[p0].occupied, "you can walk through someone's square but not stop there")
	Session.request({"type": "move", "cid": hero.id, "to": p0, "free": true})
	check(hero.pos != p0, "a move onto an NPC is refused")
	check(not Session._fits(CombatantFactory.from_monster("probe", "goblin"), p0), "nothing is placed on an NPC")
	# --- a new world forgets the old one's work
	var n_auto := Quests.list(st).size()
	Session._adventure_begin(true)
	check(n_auto > 0 and Quests.list(st).is_empty(), "a fresh adventure clears the last one's quests")

# ---------------------------------------------------------------- a chest on ground the map dropped

func _chest_of(qid: String) -> Dictionary:
	for o in MapObjects.list(Session.state):
		if Quests._holds(o, qid):
			return o
	return {}

## Walk `c` (and nobody else) `dir` along x until world cell `wp` is on the map (`on`) or off it.
func _walk_until(c: Dictionary, q: Dictionary, dir: int, on: bool) -> bool:
	var st: Dictionary = Session.state
	for i in 30:
		if (Quests.target_cell(st, q).x >= 4) == on and (not on or Quests.target_cell(st, q).x <= st.w - 5):
			return true
		c.pos = _open_near(st, Vector2i(clampi(c.pos.x + dir * 12, 2, st.w - 3), c.pos.y))
		Session.request({"type": "set_ai", "cid": c.id, "on": false})
		if Session.state.in_combat:
			Session.engine.end_combat()
		for m in Session.engine.all_combatants():
			if m.kind != "pc" and str(m.get("quest", "")) == "":
				Session.state.combatants.erase(m.id)
	return false

func _dropped_chest() -> void:
	print("== a quest chest on ground the map dropped")
	_adventure_session(1)
	var st: Dictionary = Session.state
	st.stream.on = true
	st.stream.max = 100
	var hero: Dictionary = _pcs()[0]
	var g := _open_near(st, Vector2i(20, 25))
	hero.pos = _open_near(st, g + Vector2i(8, 0))
	var q := Quests.clean_quest({"id": "q900", "title": "The coffer", "status": "active", "kind": "heist", "danger": 1,
		"target": {"kind": "fetch", "wpos": [g.x + int(st.stream.ox), g.y + int(st.stream.oy)], "mids": [["drow", 5]], "item": "A locked coffer"}})
	Quests.list(st).append(q)
	Session.request({"type": "set_ai", "cid": hero.id, "on": false})
	check(bool(q.target.get("spawned", false)) and not _chest_of("q900").is_empty(), "the guards and the chest are there")
	if Session.state.in_combat:
		Session.engine.end_combat()
	check(_kill_quest_monsters("q900") == 5, "all five guards beaten")
	var loot0 := str(_chest_of("q900").get("loot", {}))
	check(_walk_until(hero, q, 1, false), "the party goes far enough east for the camp's ground to be dropped")
	check(_chest_of("q900").is_empty() and Quests.status_of(q) == "active", "the chest went with it")
	check(_walk_until(hero, q, -1, true), "and comes back")
	Session.request({"type": "set_ai", "cid": hero.id, "on": false})
	var chest := _chest_of("q900")
	check(not chest.is_empty(), "the chest is back with its ground")
	check(str(chest.get("loot", {})) == loot0, "with the same loot")
	check(not Session.engine.all_combatants().any(func(c): return str(c.get("quest", "")) == "q900" and Session.engine.alive(c) and not c.get("dead", false)), "the beaten guards aren't")
	Session.request({"type": "set_ai", "cid": hero.id, "on": false})
	check(MapObjects.list(st).filter(func(o): return Quests._holds(o, "q900")).size() == 1, "one chest, not one per request")
	if chest.is_empty():
		return
	# The item waiting off the map with an animal isn't lost.
	chest.loot = {}
	st.stream.parked = [{"c": {"id": "mz", "name": "Mule", "pos": Vector2i(0, 0), "inventory": [{"id": Quests.QUEST_ITEM, "qty": 1, "quest": "q900"}]}, "o": [0, 0]}]
	check(Quests.lost_chests(Session.engine).is_empty(), "an item on a mule left behind isn't lost")
	st.stream.erase("parked")
	# Taken, then lost: it can still be found, without the coins a second time.
	Inventory.add(hero, Quests.QUEST_ITEM, 1, {"label": "A locked coffer", "quest": "q900"})
	Session.request({"type": "set_ai", "cid": hero.id, "on": false})
	check(Quests.status_of(q) == "ready" and bool(q.target.get("chest", false)), "the item in hand: ready")
	Inventory.take(hero, str(Quests._quest_entry(hero, "q900").uid))
	Session.request({"type": "set_ai", "cid": hero.id, "on": false})
	Session.request({"type": "set_ai", "cid": hero.id, "on": false})
	var again: Dictionary = _chest_of("q900").get("loot", {})
	check(again.get("gear", []).size() == 1 and again.size() == 1, "lost again: back at the camp, with no second helping of loot")

# ---------------------------------------------------------------- the DM's NPCs and quests

func _dm_quests() -> void:
	print("== the DM's NPCs and quests")
	Session.start_offline("DM", 20, 12)
	Session.add_character(CharacterStore.premades()[0], 1)
	var st: Dictionary = Session.state
	var hero: Dictionary = _pcs()[0]
	hero.pos = Vector2i(3, 3)
	var at := Vector2i(5, 3)
	Session.request({"type": "dm_object", "k": "npc", "at": at})
	var npc := Quests.npc_at(st, at)
	check(not npc.is_empty() and str(npc.name) != "" and str(npc.nid) != "", "the DM puts down an NPC with a made-up name (%s)" % str(npc.get("name", "")))
	Session.request({"type": "dm_npc", "at": at, "params": {"name": "Old Marta", "title": "Hermit", "icon": "leaf", "color": "#6b8e23", "greet": "Who goes there?",
		"story": "I've lived in these woods since before the war.", "nid": "hack"}})
	check(str(npc.name) == "Old Marta" and str(npc.title) == "Hermit" and str(npc.icon) == "leaf" and str(npc.story).begins_with("I've lived"), "the DM names them and gives them words")
	check(str(npc.nid) != "hack", "an NPC's id can't be changed (quests point at it)")
	Session.request({"type": "dm_npc", "at": at, "params": {"icon": "no_such_icon", "color": "not a colour"}})
	check(str(npc.icon) == "leaf" and str(npc.color) == "#6b8e23", "unknown portraits and colours are ignored")
	var gob: String = Session.add_monster("goblin", Vector2i(12, 8))
	Session.request({"type": "dm_quest", "op": "save", "qid": "", "params": {"title": "The goblin in the cellar", "giver": str(npc.nid), "intro": "There's a goblin in my cellar.",
		"goal": "Kill the goblin.", "target": {"kind": "kill", "cids": [gob]}, "reward": {"gp": 25, "xp": 50, "items": [{"id": "potion_healing", "qty": 2}]}, "dm_note": "She stole it first."}})
	var q: Dictionary = Quests.list(st)[-1] if not Quests.list(st).is_empty() else {}
	check(str(q.get("title", "")) == "The goblin in the cellar" and str(q.giver_name) == "Hermit Old Marta" and Quests.status_of(q) == "offered", "the DM writes a quest from them (on offer)")
	check(Quests.npc_mark(st, npc) == "!", "a DM's NPC with work has a !")
	Session.request({"type": "dm_npc", "at": at, "params": {"name": "Marta"}})
	check(str(q.giver_name) == "Hermit Marta", "renaming the NPC renames the giver in the log")
	hero.pos = Vector2i(4, 3)
	hero.owner = 2
	Session._handle(2, {"type": "quest_accept", "cid": hero.id, "qid": str(q.id), "npc": str(npc.nid)})
	check(Quests.status_of(q) == "active", "a player takes it on")
	Session.engine.C(gob).hp = 0
	Session.engine.C(gob).dead = true
	Session.request({"type": "set_ai", "cid": hero.id, "on": false})
	check(Quests.status_of(q) == "ready", "the creature is dead: ready")
	var g0 := _gold(hero)
	Session._handle(2, {"type": "quest_turn_in", "cid": hero.id, "qid": str(q.id), "npc": str(npc.nid)})
	check(Quests.status_of(q) == "done" and _gold(hero) - g0 == 2500, "handed in: 25 gp paid")
	check(Inventory.count(hero, "potion_healing") >= 2, "and the potions")
	# Manual quests, statuses, completing, failing, deleting.
	Session.request({"type": "dm_quest", "op": "save", "qid": "", "params": {"title": "Find the lost dog", "giver": str(npc.nid), "target": {"kind": "manual"}, "reward": {"gp": 10}}})
	var q2: Dictionary = Quests.list(st)[-1]
	Session.request({"type": "dm_quest", "op": "status", "qid": str(q2.id), "status": "active"})
	check(Quests.status_of(q2) == "active" and str(q2.get("by", "")) == str(hero.name), "the DM starts it for the party")
	Session.request({"type": "dm_quest", "op": "status", "qid": str(q2.id), "status": "ready"})
	check(Quests.status_of(q2) == "ready", "the DM marks it ready")
	var g1 := _gold(hero)
	Session.request({"type": "dm_quest", "op": "complete", "qid": str(q2.id)})
	check(Quests.status_of(q2) == "done" and _gold(hero) - g1 == 1000, "Complete pays the reward")
	Session.request({"type": "dm_quest", "op": "save", "qid": "", "params": {"title": "Bring the locket", "giver": str(npc.nid), "target": {"kind": "fetch", "item": "Marta's locket"}}})
	var q3: Dictionary = Quests.list(st)[-1]
	Session.request({"type": "dm_object", "k": "chest", "at": Vector2i(9, 9)})
	var chest: Dictionary = MapObjects.at(st, Vector2i(9, 9))[0]
	Session.request({"type": "dm_quest", "op": "place", "qid": str(q3.id), "obj": str(chest.id)})
	check(Quests.item_on_map(st, str(q3.id)), "the DM hides the item in a chest")
	Session.request({"type": "dm_quest", "op": "status", "qid": str(q3.id), "status": "active"})
	MapObjects.take_loot(Session.engine, hero, chest.loot, chest.pos)
	chest.loot = {}
	Session.request({"type": "set_ai", "cid": hero.id, "on": false})
	check(Quests.status_of(q3) == "ready", "found: ready")
	Session.request({"type": "dm_quest", "op": "status", "qid": str(q3.id), "status": "failed"})
	check(Quests.status_of(q3) == "failed", "the DM can fail a quest")
	Session.request({"type": "dm_quest", "op": "delete", "qid": str(q3.id)})
	check(Quests.by_id(st, str(q3.id)).is_empty(), "and delete it")
	# Players can't run the DM's requests.
	check(Session.request_problem({"type": "dm_quest", "op": "complete", "qid": str(q.id)}, 2) != "", "players can't use dm_quest")
	check(Session.request_problem({"type": "quest_accept", "qid": 5}, 2) != "", "a broken request is turned away")
	# A deliver quest from the DM: the parcel goes to whoever takes it on, the receiver pays.
	Session.request({"type": "dm_object", "k": "npc", "at": Vector2i(8, 3)})
	var to := Quests.npc_at(st, Vector2i(8, 3))
	Session.request({"type": "dm_quest", "op": "save", "qid": "", "params": {"title": "A letter for Bram", "giver": str(npc.nid), "target": {"kind": "deliver", "item": "A letter", "to": str(to.nid)}, "reward": {"gp": 5}}})
	var q4: Dictionary = Quests.list(st)[-1]
	check(str(q4.target.to_name) == Quests.npc_name(to), "a delivery knows who it's for")
	hero.pos = Vector2i(4, 3)
	Session._handle(2, {"type": "quest_accept", "cid": hero.id, "qid": str(q4.id), "npc": str(npc.nid)})
	check(not Quests.carrier(Session.engine, str(q4.id)).is_empty(), "the parcel is carried")
	hero.pos = Vector2i(7, 4)
	Session._handle(2, {"type": "quest_turn_in", "cid": hero.id, "qid": str(q4.id), "npc": str(to.nid)})
	check(Quests.status_of(q4) == "done", "delivered")
	# A board placed by the DM.
	Session.request({"type": "dm_object", "k": "board", "at": Vector2i(10, 5)})
	var bd := Quests.npc_at(st, Vector2i(10, 5))
	check(not bd.is_empty() and str(bd.name) == "Bounty board" and Session.engine.cell(Vector2i(10, 5)) == EngineBase.WALL, "the DM can put up a bounty board")
	Session.request({"type": "dm_object", "at": Vector2i(10, 5)})
	check(Quests.npc_at(st, Vector2i(10, 5)).is_empty() and Session.engine.cell(Vector2i(10, 5)) == EngineBase.FLOOR, "and take it down again")
	# The NPC library.
	CharacterStore.save_npc({"name": "zz Quest Test NPC", "title": "Tester", "icon": "gear", "color": "#4682b4", "greet": "Testing.", "story": "None."})
	var lib := CharacterStore.npc_library().filter(func(e): return str(e.name) == "zz Quest Test NPC")
	check(lib.size() == 1 and str(lib[0].title) == "Tester", "an NPC saved to the library")
	Session.request({"type": "dm_object", "k": "npc", "at": Vector2i(2, 9), "params": lib[0] if not lib.is_empty() else {}})
	check(str(Quests.npc_at(st, Vector2i(2, 9)).get("name", "")) == "zz Quest Test NPC", "and put down again from it")
	CharacterStore.delete_npc("zz Quest Test NPC")
	check(CharacterStore.npc_library().filter(func(e): return str(e.name) == "zz Quest Test NPC").is_empty(), "and deleted from it")

# ---------------------------------------------------------------- saving, and what players see

func _saving_and_players() -> void:
	print("== saving and players")
	var st: Dictionary = Session.state
	# Hidden NPCs and DM notes never reach the players.
	var npc := Quests.npc_at(st, Vector2i(5, 3))
	Session.request({"type": "dm_npc", "at": Vector2i(5, 3), "params": {"hidden": true}})
	var ps: Dictionary = Session._player_state()
	check(not ps.objects.any(func(o): return str(o.get("nid", "")) == str(npc.nid)), "a hidden NPC isn't sent to players")
	check(st.objects.any(func(o): return str(o.get("nid", "")) == str(npc.nid)), "(the DM still has them)")
	check(ps.quests.all(func(q): return str(q.get("dm_note", "")) == ""), "the DM's notes on quests aren't sent")
	check(Quests.list(st).any(func(q): return str(q.get("dm_note", "")) != ""), "(the DM keeps them)")
	check(MapObjects.as_props(st.objects, false, st).all(func(p): return true), "drawing a map with NPCs works")
	Session.request({"type": "dm_npc", "at": Vector2i(5, 3), "params": {"hidden": false}})
	# Saved with the game.
	var g: Dictionary = Session._game_state()
	check(g.has("quests") and g.quests.size() == Quests.list(st).size() and g.has("quest_seq"), "quests are saved with the game")
	var keep := Quests.list(st).duplicate(true)
	st.quests = []
	g.quests.append({"id": "", "title": "broken"})
	g.quests.append("junk")
	Session._load_game_state(g)
	check(Quests.list(st).size() == keep.size(), "and loaded back (broken entries dropped)")
	check(int(st.quest_seq) >= keep.size(), "new quests won't reuse an id")
	# Map files keep NPCs.
	var arr := MapObjects.to_map(st.objects)
	var eng: CombatEngine = Session.engine
	MapObjects.load_into(eng, arr)
	var back := Quests.npc_at(st, Vector2i(5, 3))
	check(str(back.get("name", "")) == "Marta" and str(back.get("nid", "")) == str(npc.nid) and str(back.get("greet", "")) == "Who goes there?", "a map file keeps its NPCs, words and ids")
	check(Quests.clean_quest({"id": "q9", "status": "nonsense", "kind": "x", "reward": {"gp": -5, "items": [{"id": "no_such"}]}}).status == "offered", "a damaged quest is repaired")
