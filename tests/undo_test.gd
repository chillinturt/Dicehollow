extends Node
## Headless checks for chat 5 of the Campaign Readiness plan: undo (DM steps, a player's request, questions and
## their answers, AI turns, map-picture drags, vanished summons), the DM's dm_edit request, surprise, knocking a
## creature out, cover set by hand and Inspiration.
## Run: Godot --headless --path . res://tests/undo_test.tscn   (exit code 1 on failure)

var fails := 0
var passes := 0

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)

func req(r: Dictionary) -> void:
	Session.request(r)

## A request from a player on peer `peer` (no network needed: the server handles it as it would an RPC).
func as_player(peer: int, r: Dictionary) -> void:
	Session._handle(peer, r)

func eng() -> CombatEngine:
	return Session.engine

func undo_n() -> int:
	return int(Session.state.get("undo", {}).get("n", 0))

func last_log() -> String:
	var lg: Array = Session.state.get("log", [])
	return str(lg[-1]) if not lg.is_empty() else ""

func log_has(text: String, last := 12) -> bool:
	var lg: Array = Session.state.get("log", [])
	for line in lg.slice(maxi(0, lg.size() - last)):
		if text in str(line):
			return true
	return false

## A premade fighter that never stops to ask about Lucky and friends.
func hero_sheet(i := 0) -> Dictionary:
	var ch: Dictionary = CharacterStore.premades()[i].duplicate(true)
	var quiet := {}
	for fid in EngineBase.FIX_NAMES:
		quiet[fid] = true
	ch["auto_fix"] = quiet
	return ch

const REACTION_SPELLS := ["shield", "absorb_elements", "silvery_barbs", "counterspell", "feather_fall", "magic_missile", "fireball"]

## A wizard who asks before every reaction spell (Feather Fall makes dm_fall stop for a question).
func caster_sheet(level := 5) -> Dictionary:
	var ch = Rules.new_character()
	ch.merge({"name": "Zed", "race": "human", "background": "sage",
		"base_scores": {"str": 8, "dex": 14, "con": 14, "int": 16, "wis": 12, "cha": 10},
		"classes": [{"id": "wizard", "level": level, "subclass": "evocation"}],
		"spells": {"wizard": ["fire_bolt"] + REACTION_SPELLS}, "spellbook": REACTION_SPELLS.duplicate(),
		"equipment": {"armor": "", "shield": false, "weapons": ["quarterstaff"]}}, true)
	return ch

func slots_used(c: Dictionary) -> int:
	var n := 0
	for v in c.slots_used:
		n += int(v)
	return n

func fresh() -> void:
	Session.start_offline("DM", 24, 14)
	Session.auto_monsters = false
	Session.players.erase(2)

func _ready() -> void:
	_undo_basics()
	_undo_questions()
	_undo_player()
	_undo_ai()
	_undo_misc()
	_dm_edit()
	_surprise_engine()
	_surprise_session()
	_knockout()
	_cover()
	_inspiration()
	Session.players.erase(2)
	print("UNDO DONE passed=%d failed=%d" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ================================================================ undo

func _undo_basics() -> void:
	print("== undo: DM steps")
	fresh()
	check(undo_n() == 0, "a new game has nothing to undo")
	var hid := Session.add_character(hero_sheet(), 1, Vector2i(3, 3))
	req({"type": "dm_place_monster", "mid": "goblin", "at": Vector2i(10, 5)})
	var gob: Dictionary = eng().all_combatants().filter(func(o): return o.kind == "monster")[0]
	check(undo_n() == 1 and "monster" in str(Session.state.undo.label), "placing a monster is a step (%s)" % str(Session.state.get("undo", {})))
	var hp0: int = int(gob.hp)
	req({"type": "dm_hp", "cid": gob.id, "amount": -3})
	check(int(eng().C(gob.id).hp) == hp0 - 3 and undo_n() == 2, "damage is the next step")
	check("hit points" in str(Session.state.undo.label), "named after what was done (%s)" % str(Session.state.undo.label))
	req({"type": "undo"})
	check(int(eng().C(gob.id).hp) == hp0 and undo_n() == 1, "undo puts the hit points back")
	check("undid" in last_log() and "hit points" in last_log(), "the log says what was undone: " + last_log())
	# A move out of combat.
	req({"type": "move", "cid": hid, "to": Vector2i(6, 3)})
	check(eng().C(hid).pos == Vector2i(6, 3), "the hero moves")
	req({"type": "undo"})
	check(eng().C(hid).pos == Vector2i(3, 3), "undo takes the move back")
	# A refused request is no step.
	var n0 := undo_n()
	req({"type": "dm_rename", "cid": gob.id, "name": "   "})
	req({"type": "dm_save"})
	check(undo_n() == n0, "a refused request and Save leave nothing to undo")
	# Only the last 20.
	for i in 25:
		req({"type": "dm_hp", "cid": gob.id, "amount": 1})
	check(undo_n() == 20, "only the last 20 steps are kept (%d)" % undo_n())
	for i in 20:
		req({"type": "undo"})
	check(undo_n() == 0 and Session.state.get("undo", {}).is_empty(), "twenty undos empty the list")
	var hp_now: int = int(eng().C(gob.id).hp)
	req({"type": "undo"})
	check(int(eng().C(gob.id).hp) == hp_now, "with nothing left, undo changes nothing")
	# Turns: a whole fight's start and a turn's end.
	req({"type": "dm_start_combat"})
	check(Session.state.in_combat, "combat starts")
	var turn0: int = int(Session.state.turn)
	var round0: int = int(Session.state.round)
	req({"type": "dm_next_turn"})
	check(int(Session.state.turn) != turn0 or int(Session.state.round) != round0, "the turn moves on")
	req({"type": "undo"})
	check(int(Session.state.turn) == turn0 and int(Session.state.round) == round0, "undo gives the turn back")
	req({"type": "undo"})
	check(not Session.state.in_combat and Session.state.order.is_empty(), "undoing the start of combat ends it again")
	# The players' sheets follow: loot picked up is put back.
	var coins0: Dictionary = Session.sheets[hid].get("coins", {}).duplicate()
	req({"type": "dm_give", "cids": [hid], "coins": {"gp": 50}})
	var got: bool = Session.sheets[hid].get("coins", {}) != coins0
	req({"type": "undo"})
	check(not got or Session.sheets[hid].get("coins", {}) == coins0, "undo takes back what was given, on the sheet too")

func _undo_questions() -> void:
	print("== undo: a question and its answer are one step")
	fresh()
	var pid: String = Session.add_character(caster_sheet(7), 1, Vector2i(3, 3))
	var pc: Dictionary = eng().C(pid)
	pc.max_hp = 200
	pc.hp = 200
	var n0 := undo_n()
	req({"type": "dm_fall", "cids": [pid], "feet": 40})
	var q: Dictionary = Session.state.get("pending_fix", {})
	check(str(q.get("key", "")) == "feather_fall", "the fall stops to ask about Feather Fall")
	check(undo_n() == n0, "no step while the question is open")
	req({"type": "fix_choice", "id": q.get("id", ""), "use": true})
	check(slots_used(eng().C(pid)) == 1 and undo_n() == n0 + 1, "the answer finishes the step: one slot spent, one step")
	check("fall" in str(Session.state.undo.label), "the step is the fall (%s)" % str(Session.state.undo.label))
	req({"type": "undo"})
	check(slots_used(eng().C(pid)) == 0 and Session.state.get("pending_fix", {}).is_empty() and undo_n() == n0, "one undo takes back the fall and the answer together")
	# Answered no: the damage and the answer go together.
	req({"type": "dm_fall", "cids": [pid], "feet": 60})
	q = Session.state.get("pending_fix", {})
	req({"type": "fix_choice", "id": q.get("id", ""), "use": false})
	check(int(eng().C(pid).hp) < 200, "no Feather Fall: the fall hurts")
	req({"type": "undo"})
	check(int(eng().C(pid).hp) == 200 and Session.state.get("pending_fix", {}).is_empty(), "and undo heals it, with no question left behind")

func _undo_player() -> void:
	print("== undo: a player asks, the DM decides")
	fresh()
	var hid := Session.add_character(hero_sheet(), 1, Vector2i(3, 3))
	req({"type": "dm_place_monster", "mid": "goblin", "at": Vector2i(12, 8)})
	var gob: Dictionary = eng().all_combatants().filter(func(o): return o.kind == "monster")[0]
	Session.players[2] = {"name": "Pat", "cids": [hid]}
	eng().C(hid).owner = 2
	as_player(2, {"type": "undo"})
	check(eng().all_combatants().size() == 2, "a player can't undo directly")
	as_player(2, {"type": "undo_ask"})
	check(Session.state.get("undo_ask", {}).is_empty(), "a player can't ask to undo the DM's step")
	as_player(2, {"type": "move", "cid": hid, "to": Vector2i(6, 3)})
	check(eng().C(hid).pos == Vector2i(6, 3), "the player moves")
	check(int(Session.state.undo.peer) == 2 and str(Session.state.undo.type) == "move", "the newest step is the player's move")
	as_player(2, {"type": "undo_ask"})
	var ask: Dictionary = Session.state.get("undo_ask", {})
	check(str(ask.get("name", "")) == "Pat" and eng().C(hid).pos == Vector2i(6, 3), "the request waits for the DM, nothing undone yet")
	req({"type": "undo_answer", "ok": true})
	check(eng().C(hid).pos == Vector2i(3, 3) and Session.state.get("undo_ask", {}).is_empty(), "the DM agrees: the move is taken back")
	# Refused.
	as_player(2, {"type": "move", "cid": hid, "to": Vector2i(5, 4)})
	as_player(2, {"type": "undo_ask"})
	req({"type": "undo_answer", "ok": false})
	check(eng().C(hid).pos == Vector2i(5, 4) and Session.state.get("undo_ask", {}).is_empty(), "the DM refuses: the move stands")
	# Lapsed: something else happened first.
	as_player(2, {"type": "move", "cid": hid, "to": Vector2i(7, 4)})
	as_player(2, {"type": "undo_ask"})
	check(not Session.state.get("undo_ask", {}).is_empty(), "asked again")
	req({"type": "dm_hp", "cid": gob.id, "amount": -1})
	check(Session.state.get("undo_ask", {}).is_empty() and log_has("lapsed"), "anything else happening first lapses the request")
	req({"type": "undo_answer", "ok": true})
	check(eng().C(hid).pos == Vector2i(7, 4), "a late yes changes nothing")
	# Players who left: their creatures come back to the DM.
	as_player(2, {"type": "move", "cid": hid, "to": Vector2i(8, 4)})
	Session.players.erase(2)
	eng().C(hid).owner = 1
	req({"type": "undo"})
	check(int(eng().C(hid).owner) == 1 and eng().C(hid).get("orphan", false), "undoing past a departed player hands their character to the DM")

func _undo_ai() -> void:
	print("== undo: an AI turn")
	fresh()
	var hid := Session.add_character(hero_sheet(), 1, Vector2i(3, 3))
	var mid := Session.add_monster("goblin", Vector2i(9, 3))
	req({"type": "dm_start_combat"})
	# Make it the goblin's turn.
	while Session.engine.current().get("id", "") != mid:
		Session.engine.end_turn()
	var g_pos: Vector2i = eng().C(mid).pos
	var n0 := undo_n()
	Session._run_ai_now()
	check(undo_n() == n0 + 1 and "AI" in str(Session.state.undo.label), "a monster's AI turn is one step (%s)" % str(Session.state.get("undo", {}).get("label", "")))
	check(Session.engine.current().get("id", "") != mid, "the goblin's turn is over")
	req({"type": "undo"})
	check(Session.engine.current().get("id", "") == mid and eng().C(mid).pos == g_pos, "undo: the goblin's turn again, from where it stood")
	Session.auto_monsters = true
	Session._maybe_run_ai()
	check(not Session._ai_busy and Session.engine.current().get("id", "") == mid, "the AI waits for the DM instead of replaying that turn")
	Session.auto_monsters = false
	req({"type": "ai_turn"})
	check(Session.engine.current().get("id", "") != mid, "Run AI turn plays it")
	check(hid != "", "")

func _undo_misc() -> void:
	print("== undo: sheets, scenes, map picture, summons")
	fresh()
	var hid := Session.add_character(hero_sheet(), 1, Vector2i(3, 3))
	req({"type": "dm_hp", "cid": hid, "amount": -1})
	check(undo_n() == 1, "a step to start with")
	req({"type": "set_sheet", "cid": hid, "sheet": Session.sheets[hid].duplicate(true), "label": ""})
	check(undo_n() == 0, "a sheet change (a level-up) starts the undo list afresh")
	# Dragging the map picture: many requests, one step closed by Done.
	req({"type": "dm_bg_rect", "rect": [0, 0, 10, 8]})
	req({"type": "dm_bg_rect", "rect": [1, 0, 10, 8]})
	req({"type": "dm_bg_rect", "rect": [2, 1, 10, 8]})
	req({"type": "dm_bg_rect", "rect": [2, 1, 12, 9], "final": true})
	check(undo_n() == 1 and Session.state.get("bg_rect", []).size() == 4, "aligning the picture is one step (%d)" % undo_n())
	req({"type": "dm_bg_rect", "rect": [3, 3, 5, 5], "final": true})
	check(undo_n() == 2, "a second alignment is a step of its own")
	req({"type": "undo"})
	req({"type": "undo"})
	check(not Session.state.has("bg_rect"), "two undos: the picture is stretched again, as before the drag")
	# A familiar that vanishes at 0 HP comes back with an undo.
	var hero: Dictionary = eng().C(hid)
	var fam: Dictionary = eng().summon_creature(hero, "rat", Vector2i(4, 3))
	fam.vanishes = true
	fam.familiar = true
	var fid: String = fam.id
	req({"type": "dm_hp", "cid": fid, "amount": -50})
	check(eng().C(fid).is_empty(), "the familiar vanishes at 0 hit points")
	req({"type": "undo"})
	check(not eng().C(fid).is_empty() and int(eng().C(fid).hp) > 0, "undo brings it back")
	# A player joining starts afresh.
	req({"type": "dm_hp", "cid": hid, "amount": -1})
	Session._join_character(hero_sheet(1), 1, "Newcomer")
	check(Session.state.get("undo", {}).is_empty(), "someone joining starts the undo list afresh")

# ================================================================ dm_edit

func _dm_edit() -> void:
	print("== dm_edit")
	fresh()
	var pid: String = Session.add_character(caster_sheet(5), 1, Vector2i(3, 3))
	var pc: Dictionary = eng().C(pid)
	req({"type": "dm_edit", "cid": pid, "temp_hp": 7})
	check(int(eng().C(pid).temp_hp) == 7, "temporary HP set")
	var mx: int = int(pc.max_hp)
	req({"type": "dm_edit", "cid": pid, "max_hp": mx + 10})
	check(int(eng().C(pid).max_hp) == mx + 10, "hit point maximum raised")
	Session._apply_sheet(eng().C(pid), Session.sheets[pid])
	check(int(eng().C(pid).max_hp) == mx + 10, "the DM's change survives the sheet being re-applied (a level-up)")
	req({"type": "dm_edit", "cid": pid, "max_hp": 5})
	check(int(eng().C(pid).max_hp) == 5 and int(eng().C(pid).hp) <= 5, "lowered: current HP is cut down to it")
	req({"type": "dm_edit", "cid": pid, "slots": {1: 1, 3: 0}})
	pc = eng().C(pid)
	check(int(pc.slots_max[0]) - int(pc.slots_used[0]) == 1 and int(pc.slots_max[2]) - int(pc.slots_used[2]) == 0, "slots left set per level")
	req({"type": "dm_edit", "cid": pid, "slots": {1: 99}})
	check(int(eng().C(pid).slots_used[0]) == 0, "never more than the maximum")
	var rid := ""
	for k in pc.resources:
		if int(pc.resources[k].get("max", 0)) > 0:
			rid = str(k)
			break
	if rid != "":
		req({"type": "dm_edit", "cid": pid, "res": {rid: 0}})
		check(int(eng().C(pid).resources[rid].cur) == 0, "a class resource set (%s)" % rid)
	var die: String = str(pc.hd_max.keys()[0])
	req({"type": "dm_edit", "cid": pid, "hd": {die: 1}})
	check(Session.engine.hit_dice_left(eng().C(pid))[die] == 1, "hit dice left set")
	eng().start_concentration(eng().C(pid), "shield", "Test spell")
	req({"type": "dm_edit", "cid": pid, "end_conc": true})
	check(eng().C(pid).conc.is_empty(), "concentration ended")
	var e: Dictionary = eng().add_effect(eng().C(pid), {"name": "Cursed", "src": "dm", "rounds": 9999, "tick_cid": "none", "mods": {"ac": -2}})
	req({"type": "dm_edit", "cid": pid, "remove_effect": str(e.eid)})
	check(not eng().C(pid).effects.any(func(x): return x.get("name", "") == "Cursed"), "an effect removed")
	# Death saves of a dying character.
	req({"type": "dm_set_hp", "cid": pid, "hp": 0})
	req({"type": "dm_edit", "cid": pid, "death": {"s": 2, "f": 1, "stable": false}})
	pc = eng().C(pid)
	check(int(pc.death.s) == 2 and int(pc.death.f) == 1, "death saves set")
	req({"type": "dm_edit", "cid": pid, "death": {"s": 0, "f": 0, "stable": true}})
	check(eng().C(pid).death.stable, "made stable")
	# Players can't, and each edit is an undo step.
	Session.players[2] = {"name": "Pat", "cids": [pid]}
	eng().C(pid).owner = 2
	as_player(2, {"type": "dm_edit", "cid": pid, "temp_hp": 50})
	check(int(eng().C(pid).temp_hp) != 50, "a player can't use dm_edit")
	Session.players.erase(2)
	eng().C(pid).owner = 1
	req({"type": "dm_edit", "cid": pid, "temp_hp": 3})
	req({"type": "undo"})
	check(int(eng().C(pid).temp_hp) != 3 and "edited" in last_log(), "an edit is an undo step")

# ================================================================ surprise

func _board() -> Array:
	var st = EngineBase.new_state(20, 10)
	var e = CombatEngine.new(st)
	var pc = CombatantFactory.from_character(e.new_id("p"), hero_sheet(), 1)
	pc.pos = Vector2i(3, 3)
	st.combatants[pc.id] = pc
	var gob = CombatantFactory.from_monster(e.new_id("m"), "goblin")
	gob.pos = Vector2i(4, 3)
	st.combatants[gob.id] = gob
	return [e, pc, gob]

func _surprise_engine() -> void:
	print("== surprise (engine)")
	var b := _board()
	var e: CombatEngine = b[0]
	var pc: Dictionary = b[1]
	var gob: Dictionary = b[2]
	gob.init_bonus = -100   # the hero acts first
	pc.init_bonus = 100
	e.start_combat([gob.id])
	check(e.current().id == pc.id, "the hero acts first")
	check(gob.get("surprised", false) and not e.can_react(gob), "the surprised goblin can't react before its first turn")
	check(e.s.log.any(func(l): return "Surprised: " in str(l)), "the log names who is surprised")
	# Walk away: no opportunity attack from a surprised goblin.
	var hp0: int = int(pc.hp)
	e.move(pc, Vector2i(1, 3))
	check(int(pc.hp) == hp0 and not e.s.log.any(func(l): return "opportunity" in str(l).to_lower()), "walking away provokes nothing")
	var gpos: Vector2i = gob.pos
	e.end_turn()
	check(e.current().id == pc.id and int(e.s.round) == 2, "the goblin's first turn is skipped: round 2, the hero again")
	check(gob.pos == gpos and e.s.log.any(func(l): return "is surprised" in str(l)), "it didn't move, and the log says why")
	check(not gob.get("surprised", false) and e.can_react(gob), "its reaction is back once that turn is over")
	# Surprise stops ask-first reactions too (Shield): fix_ready needs can_react.
	var b2 := _board()
	var e2: CombatEngine = b2[0]
	var wiz: Dictionary = CombatantFactory.from_character(e2.new_id("p"), caster_sheet(5), 1)
	wiz.pos = Vector2i(6, 6)
	e2.s.combatants[wiz.id] = wiz
	wiz.init_bonus = -100
	b2[1].init_bonus = 100
	e2.start_combat([wiz.id])
	check(not e2.fix_ready(wiz, "shield"), "a surprised wizard can't cast Shield")
	e2.end_combat()
	check(not wiz.has("surprised"), "the fight's end clears surprise")
	check(e2.fix_ready(wiz, "shield"), "and Shield is ready again")
	# The Stealth roll helper: passive Perception decides.
	var b3 := _board()
	var e3: CombatEngine = b3[0]
	var hero3: Dictionary = b3[1]
	var gob3: Dictionary = b3[2]
	var gob4 = CombatantFactory.from_monster(e3.new_id("m"), "goblin")
	gob4.pos = Vector2i(10, 3)
	e3.s.combatants[gob4.id] = gob4
	hero3.passive = -100
	var r: Dictionary = e3.surprise_check([gob3.id])
	check(r.rolls.has(gob3.id) and hero3.id in r.surprised, "a hero who notices nothing is surprised (Stealth %s)" % str(r.rolls))
	check(not gob4.id in r.surprised, "the sneaker's own side is not")
	hero3.passive = 100
	r = e3.surprise_check([gob3.id])
	check(not hero3.id in r.surprised, "a hero whose passive Perception beats the Stealth is not")

func _surprise_session() -> void:
	print("== surprise (session)")
	fresh()
	var hid := Session.add_character(hero_sheet(), 1, Vector2i(3, 3))
	var mid := Session.add_monster("goblin", Vector2i(9, 3))
	eng().C(mid).init_bonus = 100
	req({"type": "dm_start_combat", "surprised": [mid]})
	check(Session.state.in_combat and eng().current().get("id", "") == hid, "dm_start_combat with the goblin surprised: its turn is skipped, the hero's comes")
	check(not eng().C(mid).get("surprised", false), "its surprise is spent")
	req({"type": "undo"})
	check(not Session.state.in_combat, "and the start of the fight can be undone")

# ================================================================ knocking out

func _knockout() -> void:
	print("== knock out")
	var b := _board()
	var e: CombatEngine = b[0]
	var pc: Dictionary = b[1]
	var gob: Dictionary = b[2]
	check(not e.find_action(pc, "tog:knockout").is_empty(), "Knock Out is on the action bar")
	check(not pc.toggles.get("knockout", false), "off by default: kill")
	e.execute(pc.id, "tog:knockout", {})
	check(pc.toggles.get("knockout", false), "switched on")
	e.apply_damage(gob, [{"amount": 50, "type": "bludgeoning"}], pc, {"attack": true, "melee": true})
	check(int(gob.hp) == 0 and not gob.dead and e.alive(gob) and e.has_cond(gob, "unconscious"), "a melee blow knocks the goblin out: alive, unconscious")
	check(e.has_cond(gob, "prone") and e.s.log.any(func(l): return "knocks" in str(l)), "prone, and the log says so")
	e.s.in_combat = true
	e.s.order = [pc.id]
	check(e.side_defeated() == "enemy", "a knocked-out goblin counts as beaten")
	e.s.in_combat = false
	e.heal_creature(gob, 3, {}, "test")
	check(int(gob.hp) == 3 and not e.has_cond(gob, "unconscious"), "healing wakes it")
	# Ranged attacks kill, and so does the switch off.
	e.apply_damage(gob, [{"amount": 50, "type": "piercing"}], pc, {"attack": true, "melee": false})
	check(gob.dead, "a ranged attack can't knock out: slain")
	var b2 := _board()
	var e2: CombatEngine = b2[0]
	e2.apply_damage(b2[2], [{"amount": 50, "type": "bludgeoning"}], b2[1], {"attack": true, "melee": true})
	check(b2[2].dead, "switch off: slain as usual")
	# A character knocked out is stable: no death saves.
	var b3 := _board()
	var e3: CombatEngine = b3[0]
	var gob3: Dictionary = b3[2]
	gob3.toggles["knockout"] = true
	var hero3: Dictionary = b3[1]
	e3.apply_damage(hero3, [{"amount": int(hero3.hp) + 3, "type": "bludgeoning"}], gob3, {"attack": true, "melee": true})
	check(int(hero3.hp) == 0 and hero3.death.stable and not hero3.death.dead, "a knocked-out character is unconscious and stable")

# ================================================================ cover

func _cover() -> void:
	print("== cover")
	fresh()
	var hid := Session.add_character(hero_sheet(), 1, Vector2i(3, 3))
	var mid := Session.add_monster("goblin", Vector2i(9, 3))
	var ac0: int = eng().eff_ac(eng().C(mid))
	req({"type": "cover", "cids": [mid], "value": 2})
	check(eng().eff_ac(eng().C(mid)) == ac0 + 2, "half cover: +2 AC")
	req({"type": "cover", "cids": [mid], "value": 5})
	check(eng().eff_ac(eng().C(mid)) == ac0 + 5, "three-quarters: +5 AC")
	req({"type": "cover", "cids": [mid], "value": 3})
	check(eng().eff_ac(eng().C(mid)) == ac0 + 5, "only 0, 2 or 5")
	req({"type": "move", "cid": mid, "to": Vector2i(10, 4)})
	check(eng().eff_ac(eng().C(mid)) == ac0 and not eng().C(mid).has("cover"), "moving ends cover set by hand")
	Session.players[2] = {"name": "Pat", "cids": [hid]}
	eng().C(hid).owner = 2
	as_player(2, {"type": "cover", "cids": [mid], "value": 5})
	check(eng().eff_ac(eng().C(mid)) == ac0, "a player can't give a monster cover")
	var hac: int = eng().eff_ac(eng().C(hid))
	as_player(2, {"type": "cover", "cids": [hid], "value": 2})
	check(eng().eff_ac(eng().C(hid)) == hac + 2, "but can take cover themselves")
	Session.players.erase(2)
	eng().C(hid).owner = 1

# ================================================================ inspiration

func _inspiration() -> void:
	print("== inspiration")
	fresh()
	var hid := Session.add_character(hero_sheet(), 1, Vector2i(3, 3))
	var h2 := Session.add_character(hero_sheet(1), 1, Vector2i(3, 5))
	var mid := Session.add_monster("goblin", Vector2i(4, 3))
	check(eng().find_action(eng().C(hid), "tog:use_insp").is_empty(), "no Use Inspiration switch without Inspiration")
	req({"type": "dm_inspiration", "cids": [hid], "on": true})
	check(eng().C(hid).get("inspiration", false), "the DM grants Inspiration")
	check(not eng().find_action(eng().C(hid), "tog:use_insp").is_empty(), "the switch appears")
	# Not switched on: a save doesn't spend it.
	eng().saving_throw(eng().C(hid), "dex", 10, {}, {})
	check(eng().C(hid).get("inspiration", false), "unused until the player switches it on")
	req({"type": "action", "cid": hid, "aid": "tog:use_insp"})
	eng().saving_throw(eng().C(hid), "dex", 10, {}, {})
	check(not eng().C(hid).get("inspiration", false) and not eng().C(hid).toggles.get("use_insp", false), "the next save spends it")
	check(log_has("spends Inspiration", 6), "with a log line")
	# On an attack.
	req({"type": "dm_inspiration", "cids": [hid], "on": true})
	req({"type": "action", "cid": hid, "aid": "tog:use_insp"})
	var atk: Dictionary = eng().attacks_of(eng().C(hid))[0]
	eng().roll_attack(eng().C(hid), eng().C(mid), atk)
	check(not eng().C(hid).get("inspiration", false), "or the next attack")
	# On a check from the DM's roll box.
	req({"type": "dm_inspiration", "cids": [hid], "on": true})
	req({"type": "action", "cid": hid, "aid": "tog:use_insp"})
	req({"type": "roll", "cids": [hid], "kind": "check", "skill": "athletics"})
	check(not eng().C(hid).get("inspiration", false), "or the next check")
	# Given to a friend.
	req({"type": "dm_inspiration", "cids": [hid], "on": true})
	req({"type": "give_inspiration", "cid": hid, "to": h2})
	check(not eng().C(hid).get("inspiration", false) and eng().C(h2).get("inspiration", false), "a player hands it to another character")
	req({"type": "dm_inspiration", "cids": [hid], "on": true})
	req({"type": "give_inspiration", "cid": hid, "to": h2})
	check(eng().C(hid).get("inspiration", false), "not to one who already has it")
	req({"type": "dm_inspiration", "cids": [hid, h2], "on": false})
	check(not eng().C(hid).get("inspiration", false) and not eng().C(h2).get("inspiration", false), "the DM takes it back")
