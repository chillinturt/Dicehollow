extends Node
## Marching order (Follow): one party member follows another outside combat, chains of followers walk as a column,
## the gap is kept, loops and the other side are refused, nobody follows in a fight (except outside an Adventure
## fight), "line everyone up" builds a column, stopping works, and the links ride along with the state.
## Run: Godot --headless --path . res://tests/follow_test.tscn

var errors := 0

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func _ready() -> void:
	_chain()
	_rules()
	_column()
	_fights()
	_summons()
	_party()
	print("FOLLOW DONE errors=%d" % errors)
	get_tree().quit(1 if errors > 0 else 0)

func _eng() -> CombatEngine:
	return Session.engine

func _floor(p: Vector2i) -> bool:
	var st: Dictionary = Session.state
	return p.x >= 0 and p.y >= 0 and p.x < st.w and p.y < st.h and st.cells[p.y * st.w + p.x] == EngineBase.FLOOR

## An open adventure map, growth paused, no monsters, `n` heroes standing in a row west of a clear lane.
func _session(n := 3) -> Array:
	Session.start_offline("DM", 20, 12)
	for i in n:
		Session.add_character(CharacterStore.premades()[i], 1)
	var m := MapGenerator.generate({"terrain": "forest", "seed": 3, "w": 70, "h": 50, "adventure": true, "include_monsters": false,
		"obstacles": 0.0, "cover": 0.0, "difficult": 0.0, "water": 0.0, "pits": 0.0, "interactables": 0.0, "light": "bright", "endless_max": 160})
	Session.request({"type": "dm_load_map", "map": m})
	Session.state.stream.on = false
	Session.state.party_follow = false   # the older sections test hand-made columns alone (see _party)
	for c in _eng().all_combatants():
		if c.kind != "pc":
			Session.state.combatants.erase(c.id)
	if Session.state.in_combat:
		_eng().end_combat()
	var st: Dictionary = Session.state
	# A clear lane: 30 floor cells in a row with floor above and below.
	var row := Vector2i(-1, -1)
	for y in range(5, st.h - 5):
		for x in range(3, st.w - 34):
			var ok := true
			for dx in 30:
				for dy in [-1, 0, 1]:
					if not _floor(Vector2i(x + dx, y + dy)):
						ok = false
						break
				if not ok:
					break
			if ok:
				row = Vector2i(x, y)
				break
		if row.x >= 0:
			break
	check(row.x >= 0, "found a clear lane on the test map")
	var pcs: Array = _eng().all_combatants().filter(func(c): return c.kind == "pc")
	pcs.sort_custom(func(a, b): return str(a.id) < str(b.id))
	# Front at row + (8, 0), then 2 cells apart going west.
	for i in pcs.size():
		pcs[i].pos = row + Vector2i(8 - 2 * i, 0)
	return pcs

func _cheb(a: Dictionary, b: Dictionary) -> int:
	return _eng().cheb(a.pos, b.pos)

# ================================================================ a chain walks as a column

func _chain() -> void:
	print("== a chain of followers")
	var p := _session(3)
	var a: Dictionary = p[0]
	var b: Dictionary = p[1]
	var c: Dictionary = p[2]
	Session.request({"type": "follow", "cid": b.id, "leader": a.id, "gap": 10})
	Session.request({"type": "follow", "cid": c.id, "leader": b.id, "gap": 10})
	check(str(b.get("follow", {}).get("cid", "")) == str(a.id) and int(b.follow.gap) == 10, "B follows A, 10 ft behind")
	check(Follow.followers_of(_eng(), a).map(func(o): return o.id) == [b.id], "A's followers: B")
	var b0: Vector2i = b.pos
	var c0: Vector2i = c.pos
	var dest: Vector2i = a.pos + Vector2i(12, 0)
	Session.request({"type": "move", "cid": a.id, "to": dest})
	check(a.pos == dest, "the leader walks where it was sent")
	check(b.pos != b0 and _cheb(a, b) == 2, "B walks after it and stops 10 ft behind (%d squares)" % _cheb(a, b))
	check(c.pos != c0 and _cheb(b, c) == 2, "C follows B the same way (%d squares)" % _cheb(b, c))
	check(b.pos.y == a.pos.y and c.pos.y == a.pos.y, "they keep to the leader's trail")
	# A short step that leaves the follower close enough: it stays put.
	var b1: Vector2i = b.pos
	Session.request({"type": "move", "cid": a.id, "to": a.pos + Vector2i(0, 1)})
	check(b.pos == b1, "a follower already within the gap stays where it is")
	# Gap 5: right behind.
	Session.request({"type": "follow", "cid": b.id, "leader": a.id, "gap": 5})
	Session.request({"type": "move", "cid": a.id, "to": a.pos + Vector2i(6, 0)})
	check(_cheb(a, b) == 1, "5 ft: right behind the leader (%d)" % _cheb(a, b))
	check(_cheb(b, c) == 2, "...and C still 10 ft behind B (%d)" % _cheb(b, c))
	# Walking back through the column: nobody ends up on top of anyone.
	Session.request({"type": "move", "cid": a.id, "to": a.pos + Vector2i(-8, 2)})
	check(a.pos != b.pos and b.pos != c.pos and a.pos != c.pos, "doubling back: three creatures, three cells")
	# The follower walking on its own keeps the link and catches up later.
	Session.request({"type": "move", "cid": c.id, "to": c.pos + Vector2i(0, -1)})
	check(str(c.get("follow", {}).get("cid", "")) == str(b.id), "walking a follower by hand keeps its place in the column")
	# Stop following.
	Session.request({"type": "follow", "cid": c.id, "leader": ""})
	var cs: Vector2i = c.pos
	Session.request({"type": "move", "cid": a.id, "to": a.pos + Vector2i(8, -2)})
	check(not c.has("follow") and c.pos == cs, "after Stop following, C stays behind")
	# A DM placing the leader by hand (free move) doesn't drag the column along.
	var bs: Vector2i = b.pos
	Session.request({"type": "move", "cid": a.id, "to": a.pos + Vector2i(-4, 0), "free": true})
	check(b.pos == bs, "a DM free-move (placing by hand) leaves the followers")

# ================================================================ who can follow whom

func _rules() -> void:
	print("== what is allowed")
	var p := _session(3)
	var a: Dictionary = p[0]
	var b: Dictionary = p[1]
	var c: Dictionary = p[2]
	Session.request({"type": "follow", "cid": b.id, "leader": a.id, "gap": 10})
	Session.request({"type": "follow", "cid": c.id, "leader": b.id, "gap": 10})
	Session.request({"type": "follow", "cid": a.id, "leader": c.id, "gap": 10})
	check(not a.has("follow"), "a loop (A after C after B after A) is refused")
	check(Follow.problem(_eng(), a, c) != "", "...with a reason")
	Session.request({"type": "follow", "cid": a.id, "leader": a.id, "gap": 10})
	check(not a.has("follow"), "nobody follows itself")
	var gid := Session.add_monster("goblin", a.pos + Vector2i(0, 3))
	Session.request({"type": "follow", "cid": a.id, "leader": gid, "gap": 10})
	check(not a.has("follow"), "a hero can't follow a monster")
	Session.state.combatants.erase(gid)
	Session.request({"type": "follow", "cid": b.id, "leader": a.id, "gap": 13})
	check(int(b.follow.gap) == 10, "gaps come in 5 ft steps (13 -> 10)")
	Session.request({"type": "follow", "cid": b.id, "leader": a.id, "gap": 500})
	check(int(b.follow.gap) == 60, "and at most 60 ft")
	# The link is plain data in the state: it is saved with the map and reaches clients with it.
	var copy: Dictionary = str_to_var(var_to_str(Session.state))
	check(str(copy.combatants[b.id].follow.cid) == str(a.id), "the link survives a save/load of the state")
	# A follower that is down doesn't walk.
	b.hp = 0
	var bs: Vector2i = b.pos
	Session.request({"type": "move", "cid": a.id, "to": a.pos + Vector2i(8, 0)})
	check(b.pos == bs, "an unconscious follower stays down")
	b.hp = int(b.max_hp)
	# A leader that leaves the map: the follower just stops having anyone to follow.
	Session.state.combatants.erase(a.id)
	check(Follow.leader_of(_eng(), b).is_empty(), "a leader that's gone leaves no one to follow")
	Session.request({"type": "move", "cid": b.id, "to": b.pos + Vector2i(2, 0)})
	check(_cheb(b, c) <= 2, "...and its own follower still comes after it")

# ================================================================ line everyone up

func _column() -> void:
	print("== line everyone up")
	var p := _session(4)
	var lead: Dictionary = p[3]   # the rearmost leads: the others turn round and queue behind
	Session.request({"type": "form_column", "cid": lead.id, "gap": 10})
	var chain: Array = []
	var at: Dictionary = lead
	for i in 6:
		var nxt: Array = Follow.followers_of(_eng(), at)
		if nxt.size() != 1:
			break
		chain.append(nxt[0].id)
		at = nxt[0]
	check(chain.size() == 3, "a single column of three behind the leader (%d)" % chain.size())
	check(chain == [p[2].id, p[1].id, p[0].id], "nearest first")
	check(not lead.has("follow"), "the leader follows nobody")
	Session.request({"type": "move", "cid": lead.id, "to": lead.pos + Vector2i(0, -1)})
	Session.request({"type": "move", "cid": lead.id, "to": lead.pos + Vector2i(-6, -1)})
	var ok := true
	at = lead
	for id in chain:
		var o: Dictionary = _eng().C(id)
		if _cheb(at, o) > 2:
			ok = false
		at = o
	check(ok, "the whole column comes along, each within 10 ft of the one ahead")
	# An order given front to back.
	Session.request({"type": "form_column", "cid": p[0].id, "gap": 15, "order": [p[3].id, p[1].id, p[2].id]})
	check(str(p[3].follow.cid) == str(p[0].id) and str(p[1].follow.cid) == str(p[3].id) and str(p[2].follow.cid) == str(p[1].id), "a chosen order (front, middle, rear)")
	check(int(p[2].follow.gap) == 15, "with the chosen gap")

# ================================================================ fights

func _fights() -> void:
	print("== in a fight")
	var p := _session(2)
	var a: Dictionary = p[0]
	var b: Dictionary = p[1]
	Session.request({"type": "follow", "cid": b.id, "leader": a.id, "gap": 5})
	Session.state.in_combat = true
	Session.state.order = [a.id, b.id]
	var bs: Vector2i = b.pos
	var ev0 := _eng().events.size()
	a.pos = a.pos + Vector2i(5, 0)
	_eng().events.append({"t": "move", "cid": a.id, "path": [a.pos - Vector2i(5, 0), a.pos]})
	Follow.after_move(_eng(), a, Follow.walked_since(_eng(), a, ev0))
	check(b.pos == bs, "nobody follows during a fight")
	# An Adventure fight the two aren't part of: they walk on as a column.
	Session.state.fight_only = true
	Session.state.order = []
	check(Follow.moves_now(_eng(), b, a), "outside an Adventure fight, followers still follow")
	Session.state.order = [a.id]
	check(not Follow.moves_now(_eng(), b, a), "...but not after a leader that's in the fight")
	Session.state.in_combat = false
	Session.state.erase("fight_only")
	Session.state.order = []

# ================================================================ summons follow too

func _summons() -> void:
	print("== familiars and summons")
	var p := _session(2)
	var a: Dictionary = p[0]
	var b: Dictionary = p[1]
	var owl: Dictionary = _eng().summon_creature(b, "owl", b.pos + Vector2i(-2, 0), {"role": "familiar"})
	check(not owl.is_empty() and owl.kind == "summon", "a familiar is on the map")
	check(str(owl.team) == str(b.team), "...on its summoner's side")
	owl.owner = 1
	Session.request({"type": "follow", "cid": owl.id, "leader": b.id, "gap": 5})
	check(owl.has("follow") and str(owl.follow.cid) == str(b.id), "a familiar can follow its summoner")
	Session.request({"type": "follow", "cid": b.id, "leader": a.id, "gap": 10})
	Session.request({"type": "move", "cid": a.id, "to": a.pos + Vector2i(10, 0)})
	check(_cheb(a, b) <= 2, "the summoner walks after the leader")
	check(_cheb(b, owl) <= 1, "...and its familiar comes right behind it (%d)" % _cheb(b, owl))
	# A summon can lead too (once the old links are cleared), and "line everyone up" takes it in.
	Session.request({"type": "follow", "cid": owl.id, "leader": ""})
	Session.request({"type": "follow", "cid": b.id, "leader": ""})
	Session.request({"type": "follow", "cid": a.id, "leader": owl.id, "gap": 10})
	check(a.has("follow") and str(a.follow.cid) == str(owl.id), "a hero can follow a summon")
	Session.request({"type": "form_column", "cid": a.id, "gap": 10})
	check(not Follow.followers_of(_eng(), a).is_empty() and owl.has("follow"), "the familiar joins a column the hero lines up")

# ================================================================ the party keeps together (default)

func _party() -> void:
	print("== the party keeps together by default")
	var p := _session(3)
	Session.state.erase("party_follow")
	var a: Dictionary = p[0]
	var b: Dictionary = p[1]
	var c: Dictionary = p[2]
	check(Follow.party_on(Session.state), "on by default on an Adventure map")
	check(not Follow.party_on({}), "...and off on a plain battle map")
	# Walk the rear hero ahead of the others: it leads, the other two come along behind it.
	var to: Vector2i = a.pos + Vector2i(10, 0)
	Session.request({"type": "move", "cid": c.id, "to": to})
	check(c.pos == to, "the hero walked gets where it was sent")
	check(_cheb(c, a) <= 3 and _cheb(c, b) <= 3, "the other two come along behind it (%d, %d squares)" % [_cheb(c, a), _cheb(c, b)])
	check(a.pos.x < c.pos.x and b.pos.x < c.pos.x, "...behind it, not ahead of it")
	check(not a.has("follow") and not b.has("follow"), "without setting up any column")
	# Walk another one: now it leads.
	var to2: Vector2i = b.pos + Vector2i(0, 0) + Vector2i(12, 0)
	Session.request({"type": "move", "cid": b.id, "to": to2})
	check(_cheb(b, a) <= 3 and _cheb(b, c) <= 3, "whoever walks leads (%d, %d)" % [_cheb(b, a), _cheb(b, c)])
	# Stay put.
	Session.request({"type": "stay", "cid": a.id, "on": true})
	check(a.get("stay", false), "a hero can be told to stay put")
	var as0: Vector2i = a.pos
	Session.request({"type": "move", "cid": b.id, "to": b.pos + Vector2i(6, 0)})
	check(a.pos == as0, "...and stays where it is while the others walk")
	check(_cheb(b, c) <= 2, "...while the rest still comes along")
	Session.request({"type": "stay", "cid": a.id, "on": false})
	check(not a.has("stay"), "it can come along again")
	Session.request({"type": "move", "cid": b.id, "to": b.pos + Vector2i(4, 0)})
	check(_cheb(b, a) <= 3, "...and catches up on the next walk (%d)" % _cheb(b, a))
	# Following someone by hand clears "stay put".
	Session.request({"type": "stay", "cid": a.id, "on": true})
	Session.request({"type": "follow", "cid": a.id, "leader": c.id, "gap": 5})
	check(not a.has("stay"), "following someone ends staying put")
	Session.request({"type": "follow", "cid": a.id, "leader": ""})
	# A player walking their hero doesn't drag along heroes other players control.
	a.owner = 2
	b.owner = 3
	var bs: Vector2i = b.pos
	Session._handle(2, {"type": "move", "cid": a.id, "to": a.pos + Vector2i(8, 0)})
	check(b.pos == bs, "another player's hero isn't dragged along (it moved %s)" % str(b.pos - bs))
	a.owner = 1
	b.owner = 1
	# A fight: nobody tags along.
	Session.state.in_combat = true
	Session.state.order = [a.id, b.id, c.id]
	check(Follow.tagalongs(_eng(), a, func(x): return true).size() == 2 and not Follow.moves_now(_eng(), b, a), "nobody tags along in a fight")
	Session.state.in_combat = false
	Session.state.order = []
	# The DM switch, saved with the game.
	Session.request({"type": "party_follow", "on": false})
	check(not Follow.party_on(Session.state), "the DM can switch it off")
	check(Session._game_state().get("party_follow", true) == false, "...and the setting is saved with the game")
	var bs2: Vector2i = b.pos
	Session.request({"type": "move", "cid": a.id, "to": a.pos + Vector2i(5, 0)})
	check(b.pos == bs2, "switched off, the others stay where they are")
	check(Follow.tagalongs(_eng(), a, func(x): return true).is_empty(), "...nobody tags along")
	Session.request({"type": "party_follow", "on": true})
	check(Follow.party_on(Session.state), "...and back on")
	# Monsters never tag along.
	check(Follow.tagalongs(_eng(), {"id": "zz", "team": "enemy", "pos": a.pos}, func(x): return true).is_empty(), "monsters don't")
