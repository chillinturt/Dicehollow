extends Node
## Lucky and the other roll-fixing abilities ask the player first (EngineBase.FIX_NAMES), unless the player
## switched them to automatic. Run: Godot --headless --path . res://tests/fix_test.tscn  (prints FIX TEST FAILED on failure)

var fails := 0
var passes := 0

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)

func _ready() -> void:
	_engine_level()
	await _session_level()
	_reactions_engine()
	await _reactions_session()
	print("FIX TEST: %d passed, %d failed" % [passes, fails])
	if fails > 0:
		print("FIX TEST FAILED")
	get_tree().quit(1 if fails > 0 else 0)

func _lucky_pc() -> Dictionary:
	return CharacterStore.premades().filter(func(ch): return "lucky" in ch.get("feats", []))[0]

## A player's lucky character and a goblin, in a bare engine.
func _board() -> Array:
	var st = EngineBase.new_state(20, 12)
	var eng = CombatEngine.new(st)
	var pc = CombatantFactory.from_character(eng.new_id("p"), _lucky_pc(), 1)
	pc.pos = Vector2i(3, 3)
	st.combatants[pc.id] = pc
	var gob = CombatantFactory.from_monster(eng.new_id("m"), "goblin")
	gob.pos = Vector2i(4, 3)
	st.combatants[gob.id] = gob
	eng.start_combat()
	return [eng, pc, gob]

func _engine_level() -> void:
	# Off by default: the AI and scripted fights use Lucky the old way.
	var b = _board()
	var eng: CombatEngine = b[0]
	var pc: Dictionary = b[1]
	check(eng.res_left(pc, "lucky") == 3, "the premade has 3 luck points")
	eng.saving_throw(pc, "wis", 99, {})
	check(eng.res_left(pc, "lucky") == 2, "with no questions asked, a failed save spends Lucky itself")
	# Asking: nothing is spent until the player says yes, and the question is recorded.
	b = _board()
	eng = b[0]
	pc = b[1]
	eng.fix_ask = true
	var ok: bool = eng.saving_throw(pc, "wis", 99, {})
	check(not ok, "the save fails while the question is open")
	check(eng.res_left(pc, "lucky") == 3, "nothing is spent while the question is open")
	check(str(eng.fix_wait.get("key", "")) == "lucky" and eng.fix_wait.get("cid", "") == pc.id, "the question names Lucky and the character")
	check(eng.fix_wait.answers == [], "no earlier answers")
	# Yes spends a point; no does not.
	b = _board()
	eng = b[0]
	pc = b[1]
	eng.fix_ask = true
	eng.fix_answers = [true]
	eng.saving_throw(pc, "wis", 99, {})
	check(eng.res_left(pc, "lucky") == 2 and eng.fix_wait.is_empty(), "yes spends a luck point and asks nothing more")
	b = _board()
	eng = b[0]
	pc = b[1]
	eng.fix_ask = true
	eng.fix_answers = [false]
	eng.saving_throw(pc, "wis", 99, {})
	check(eng.res_left(pc, "lucky") == 3 and eng.fix_wait.is_empty(), "no keeps the luck point")
	# Automatic setting: uses it without asking.
	b = _board()
	eng = b[0]
	pc = b[1]
	eng.fix_ask = true
	pc.toggles["auto_fix"] = {"lucky": true}
	eng.saving_throw(pc, "wis", 99, {})
	check(eng.res_left(pc, "lucky") == 2 and eng.fix_wait.is_empty(), "an automatic Lucky is spent without a question")
	# A monster never asks.
	b = _board()
	eng = b[0]
	var gob: Dictionary = b[2]
	eng.fix_ask = true
	eng.saving_throw(gob, "wis", 99, {})
	check(eng.fix_wait.is_empty(), "monsters never ask")
	# Your own miss: asked after the roll.
	b = _board()
	eng = b[0]
	pc = b[1]
	gob = b[2]
	gob.ac = 40
	eng.fix_ask = true
	var atk: Dictionary = pc.attacks[0] if not pc.attacks.is_empty() else {"to_hit": 5, "melee": true, "reach": 5}
	var res = eng.roll_attack(pc, gob, atk, {"melee": true})
	if int(res.nat) != 1 and int(res.nat) != 20:
		check(str(eng.fix_wait.get("key", "")) == "lucky", "a missed attack asks about Lucky")
		check(eng.res_left(pc, "lucky") == 3, "and spends nothing yet")
	# Being hit: asked too.
	b = _board()
	eng = b[0]
	pc = b[1]
	gob = b[2]
	pc.ac = 1
	eng.fix_ask = true
	var gatk: Dictionary = {"to_hit": 8, "melee": true, "reach": 5}
	var hit_res = eng.roll_attack(gob, pc, gatk, {"melee": true})
	if int(hit_res.nat) != 1 and int(hit_res.nat) < 20:
		check(str(eng.fix_wait.get("key", "")) == "lucky", "a hit on the character asks about Lucky")

## Through the server: the request is undone, the player is asked, the answer replays it with the same dice.
func _session_level() -> void:
	Session.start_offline("Tester", 20, 12)
	var pid: String = Session.add_character(_lucky_pc(), 1, Vector2i(3, 3))
	var gid: String = Session.add_monster("goblin", Vector2i(4, 3))
	var eng: CombatEngine = Session.engine
	var pc: Dictionary = eng.C(pid)
	var gob: Dictionary = eng.C(gid)
	pc.ac = 1
	Session.request({"type": "dm_start_combat"})
	Session.auto_monsters = true
	var asked := false
	var snap: Dictionary = {}
	var rng_seed := 0
	var rng_state := 0
	for attempt in 40:
		Session.state.erase("pending_fix")
		eng.s.turn = eng.s.order.find(gid)
		eng.begin_turn(gob)
		pc.hp = pc.max_hp
		pc.resources.lucky.cur = 3
		snap = Session.state.duplicate(true)
		rng_seed = Dice.rng.seed
		rng_state = Dice.rng.state
		Session._run_ai_now()
		if not Session.state.get("pending_fix", {}).is_empty():
			asked = true
			break
		# The goblin missed or rolled a critical hit: put everything back and try again with new dice.
		_restore(snap)
	check(asked, "a goblin's hit asks the player about Lucky")
	if not asked:
		return
	pc = eng.C(pid)
	gob = eng.C(gid)
	var q: Dictionary = Session.state.pending_fix
	check(str(q.key) == "lucky" and q.cid == pid, "the question is about Lucky for the right character")
	check(pc.hp == pc.max_hp and eng.res_left(pc, "lucky") == 3, "the unfinished turn was undone")
	check(int(gob.turn.action) == 1, "the goblin's action is back")
	# Another request while the question is open does nothing.
	var pos_before: Vector2i = pc.pos
	Session.request({"type": "move", "cid": pid, "to": Vector2i(8, 8), "free": true})
	check(pc.pos == pos_before, "the game waits for the answer")
	# Answer "no", then run the same turn again with no question possible: the same dice give the same result.
	Session.request({"type": "fix_choice", "id": q.id, "use": false})
	check(Session.state.get("pending_fix", {}).is_empty(), "the question is closed after the answer")
	pc = eng.C(pid)
	var hp_no: int = pc.hp
	check(eng.res_left(pc, "lucky") == 3, "no keeps all 3 luck points")
	check(hp_no < pc.max_hp, "the goblin's hit landed")
	_restore(snap)
	Dice.rng.seed = rng_seed
	Dice.rng.state = rng_state
	eng.C(pid).resources.lucky.cur = 0  # nothing to ask about: the plain, uninterrupted turn
	Session._run_ai_now()
	check(eng.C(pid).hp == hp_no, "the replay rolled the same dice (HP %d vs %d)" % [eng.C(pid).hp, hp_no])
	# Answer "yes" spends a point.
	_restore(snap)
	Dice.rng.seed = rng_seed
	Dice.rng.state = rng_state
	Session._run_ai_now()
	var q2: Dictionary = Session.state.get("pending_fix", {})
	check(not q2.is_empty(), "the same turn asks again")
	if not q2.is_empty():
		# Only the character's owner (or the DM) can answer.
		eng.C(pid).owner = 7
		Session._handle(9, {"type": "fix_choice", "id": q2.id, "use": true})
		check(not Session.state.get("pending_fix", {}).is_empty(), "another player can't answer for the character")
		Session._handle(7, {"type": "fix_choice", "id": "stale", "use": true})
		check(not Session.state.get("pending_fix", {}).is_empty(), "an answer to some other question is ignored")
		Session._handle(7, {"type": "fix_choice", "id": q2.id, "use": true})
		check(eng.res_left(eng.C(pid), "lucky") == 2, "yes spends one luck point")
		check(Session.state.get("pending_fix", {}).is_empty(), "the owner's answer closes the question")
	# Switching Lucky to automatic means no question.
	_restore(snap)
	Session.request({"type": "set_auto_fix", "cid": pid, "id": "lucky", "on": true})
	check(bool(eng.C(pid).toggles.auto_fix.get("lucky", false)), "set_auto_fix turns Lucky automatic")
	Session._run_ai_now()
	check(Session.state.get("pending_fix", {}).is_empty(), "an automatic Lucky doesn't ask")
	# The battle screen shows the question and sends the answer.
	_restore(snap)
	Dice.rng.seed = rng_seed
	Dice.rng.state = rng_state
	var bs = load("res://scenes/battle.tscn").instantiate()
	add_child(bs)
	await get_tree().process_frame
	Session._run_ai_now()
	bs.control_cid = pid
	bs.selected_cid = pid
	bs._refresh_ui()
	check(bs.fix_panel != null and bs.fix_panel.visible, "the battle screen shows the question")
	if bs.fix_panel != null:
		check(bs.fix_title.text.contains("Lucky"), "it names the ability")
	var pm := PopupMenu.new()
	bs.add_child(pm)
	bs._fill_fix_menu(pm)
	check(pm.item_count >= 2, "the setting menu lists the character's abilities")
	bs._answer_fix(false)
	check(Session.state.get("pending_fix", {}).is_empty(), "answering from the screen closes the question")
	check(bs.fix_panel == null or not bs.fix_panel.visible, "and hides it")
	bs.queue_free()
	await get_tree().process_frame

## Put the shared state dictionary back the way it was (in place: the engine and the session hold it).
func _restore(snap: Dictionary) -> void:
	var fresh: Dictionary = snap.duplicate(true)
	Session.state.clear()
	for k in fresh:
		Session.state[k] = fresh[k]

# ================================================================ reaction spells (Shield, Absorb Elements, Silvery Barbs, Counterspell, Feather Fall)

const REACTION_SPELLS := ["shield", "absorb_elements", "silvery_barbs", "counterspell", "feather_fall", "magic_missile", "fireball"]

func _caster_sheet(level := 5) -> Dictionary:
	var ch = Rules.new_character()
	ch.merge({"name": "Zed", "race": "human", "background": "sage",
		"base_scores": {"str": 8, "dex": 14, "con": 14, "int": 16, "wis": 12, "cha": 10},
		"classes": [{"id": "wizard", "level": level, "subclass": "evocation"}],
		"spells": {"wizard": ["fire_bolt"] + REACTION_SPELLS}, "spellbook": REACTION_SPELLS.duplicate(),
		"equipment": {"armor": "", "shield": false, "weapons": ["quarterstaff"]}}, true)
	return ch

## A player's wizard who knows every reaction spell, a fighter friend, a goblin and an enemy mage, in a bare engine.
## Returns [engine, wizard, friend, goblin, mage].
func _caster_board(level := 5) -> Array:
	var st = EngineBase.new_state(30, 12)
	var eng = CombatEngine.new(st)
	var pc = CombatantFactory.from_character(eng.new_id("p"), _caster_sheet(level), 1)
	pc.pos = Vector2i(3, 3)
	pc.max_hp = 200
	pc.hp = 200
	st.combatants[pc.id] = pc
	var pal = CombatantFactory.from_monster(eng.new_id("m"), "knight")
	pal.team = "party"
	pal.pos = Vector2i(3, 5)
	pal.max_hp = 200
	pal.hp = 200
	st.combatants[pal.id] = pal
	var gob = CombatantFactory.from_monster(eng.new_id("m"), "goblin")
	gob.pos = Vector2i(4, 3)
	gob.max_hp = 200
	gob.hp = 200
	st.combatants[gob.id] = gob
	var mage = CombatantFactory.from_monster(eng.new_id("m"), "mage")
	mage.pos = Vector2i(9, 3)
	mage.max_hp = 200
	mage.hp = 200
	st.combatants[mage.id] = mage
	eng.start_combat()
	return [eng, pc, pal, gob, mage]

func _slots_used(c: Dictionary) -> int:
	var n := 0
	for v in c.slots_used:
		n += int(v)
	return n

func _reactions_engine() -> void:
	print("== reaction spells, engine")
	var b = _caster_board()
	var eng: CombatEngine = b[0]
	var pc: Dictionary = b[1]
	for sid in ["shield", "absorb_elements", "silvery_barbs", "counterspell", "feather_fall"]:
		check(sid in EngineBase.fix_owned(pc), "%s is on the wizard's list of ask-first abilities" % sid)
		check(eng.fix_ready(pc, sid), "%s is ready while there is a slot and a reaction" % sid)
	check(not "hellish_rebuke" in EngineBase.fix_owned(pc), "a spell the wizard doesn't know isn't listed")
	check(EngineBase.fix_mode(pc, "shield") == "ask", "reaction spells ask by default")

	# ---- Shield: asked when the hit would turn into a miss.
	eng.fix_ask = true
	var res: Dictionary = eng._attack_hit_defense(b[3], pc, int(pc.ac) + 2, int(pc.ac), 0, 4)
	check(str(eng.fix_wait.get("key", "")) == "shield" and _slots_used(pc) == 0, "a hit Shield would stop asks about Shield and spends nothing yet")
	check(str(eng.fix_wait.get("detail", "")).contains("Shield"), "the question says what Shield would do")
	b = _caster_board()
	eng = b[0]
	pc = b[1]
	eng.fix_ask = true
	eng.fix_answers = [true]
	res = eng._attack_hit_defense(b[3], pc, int(pc.ac) + 2, int(pc.ac), 0, 4)
	check(not res.hit and _slots_used(pc) == 1 and eng.has_tag(pc, "shield") and not eng.can_react(pc), "yes: Shield is cast, the hit misses, a slot and the reaction are spent")
	b = _caster_board()
	eng = b[0]
	pc = b[1]
	eng.fix_ask = true
	eng.fix_answers = [false, false]
	res = eng._attack_hit_defense(b[3], pc, int(pc.ac) + 2, int(pc.ac), 0, 4)
	check(res.hit and _slots_used(pc) == 0 and eng.can_react(pc) and eng.fix_wait.is_empty(), "no (to Shield, then to Silvery Barbs): the hit lands and nothing is spent")
	b = _caster_board()
	eng = b[0]
	pc = b[1]
	eng.fix_ask = true
	res = eng._attack_hit_defense(b[3], pc, int(pc.ac) + 7, int(pc.ac), 0, 4)
	check(str(eng.fix_wait.get("key", "")) == "silvery_barbs", "a hit too good for Shield doesn't ask about Shield (it asks about Silvery Barbs)")
	# Automatic and off.
	b = _caster_board()
	eng = b[0]
	pc = b[1]
	eng.fix_ask = true
	pc.toggles["auto_fix"] = {"shield": true}
	res = eng._attack_hit_defense(b[3], pc, int(pc.ac) + 2, int(pc.ac), 0, 4)
	check(not res.hit and _slots_used(pc) == 1 and eng.fix_wait.is_empty(), "automatic: Shield is cast without a question")
	b = _caster_board()
	eng = b[0]
	pc = b[1]
	pc.toggles["auto_fix"] = {"shield": "never", "silvery_barbs": "never"}
	check(EngineBase.fix_mode(pc, "shield") == "never", "\"never\" is its own setting")
	for asking in [true, false]:
		eng.fix_ask = asking
		res = eng._attack_hit_defense(b[3], pc, int(pc.ac) + 2, int(pc.ac), 0, 4)
		check(res.hit and _slots_used(pc) == 0 and eng.fix_wait.is_empty(), "off: Shield is never cast and never asked about (questions %s)" % ("on" if asking else "off"))
	# A monster keeps casting it by itself.
	b = _caster_board()
	eng = b[0]
	var mage: Dictionary = b[4]
	eng.fix_ask = true
	res = eng._attack_hit_defense(b[1], mage, int(mage.ac) + 2, int(mage.ac), 0, 4)
	check(not res.hit and eng.fix_wait.is_empty() and _slots_used(mage) == 1, "an enemy mage still casts Shield by itself")

	# ---- Magic Missile against Shield: one question for the whole volley.
	b = _caster_board()
	eng = b[0]
	pc = b[1]
	mage = b[4]
	for e in pc.casting:
		e.spells.erase("counterspell")
	eng.s.turn = eng.s.order.find(mage.id)
	eng.begin_turn(mage)
	eng.fix_ask = true
	eng.fix_answers = [true]
	eng.execute(mage.id, "sp:magic_missile", {"targets": [pc.id, pc.id, pc.id]})
	check(pc.hp == 200 and _slots_used(pc) == 1 and eng.fix_wait.is_empty(), "Shield stops every dart of a Magic Missile with one answer")
	b = _caster_board()
	eng = b[0]
	pc = b[1]
	mage = b[4]
	for e in pc.casting:
		e.spells.erase("counterspell")
	eng.s.turn = eng.s.order.find(mage.id)
	eng.begin_turn(mage)
	eng.fix_ask = true
	eng.fix_answers = [false]
	eng.execute(mage.id, "sp:magic_missile", {"targets": [pc.id, pc.id, pc.id]})
	check(pc.hp < 200 and _slots_used(pc) == 0 and eng.fix_wait.is_empty(), "declining Shield once lets all three darts through, with no second question")

	# ---- Absorb Elements: asked for any elemental damage; the automatic rule waits for 6 or more from an enemy.
	b = _caster_board()
	eng = b[0]
	pc = b[1]
	eng.fix_ask = true
	eng.apply_damage(pc, [{"amount": 3, "type": "fire"}], b[3], {})
	check(str(eng.fix_wait.get("key", "")) == "absorb_elements" and _slots_used(pc) == 0, "3 fire damage asks about Absorb Elements")
	b = _caster_board()
	eng = b[0]
	pc = b[1]
	eng.fix_ask = true
	eng.apply_damage(pc, [{"amount": 12, "type": "cold"}], {}, {})
	check(str(eng.fix_wait.get("key", "")) == "absorb_elements", "damage with no creature behind it (a trap) asks too")
	b = _caster_board()
	eng = b[0]
	pc = b[1]
	eng.fix_ask = true
	eng.fix_answers = [true]
	eng.apply_damage(pc, [{"amount": 20, "type": "fire"}], b[3], {})
	check(pc.hp == 190 and _slots_used(pc) == 1 and not eng.can_react(pc), "yes: the fire is halved for a slot and the reaction")
	b = _caster_board()
	eng = b[0]
	pc = b[1]
	eng.fix_ask = true
	eng.fix_answers = [false]
	eng.apply_damage(pc, [{"amount": 20, "type": "fire"}], b[3], {})
	check(pc.hp == 180 and _slots_used(pc) == 0, "no: full damage, nothing spent")
	b = _caster_board()
	eng = b[0]
	pc = b[1]
	eng.apply_damage(pc, [{"amount": 3, "type": "fire"}], b[3], {})
	check(_slots_used(pc) == 0, "with no questions, 3 fire damage isn't worth a slot")
	eng.apply_damage(pc, [{"amount": 10, "type": "fire"}], b[3], {})
	check(_slots_used(pc) == 1, "with no questions, 10 fire damage from an enemy is")
	eng.fix_ask = true
	eng.apply_damage(pc, [{"amount": 10, "type": "slashing"}], b[3], {})
	check(eng.fix_wait.is_empty(), "weapon damage never asks about Absorb Elements")

	# ---- Silvery Barbs: any success by an enemy the caster sees within 60 ft.
	b = _caster_board()
	eng = b[0]
	pc = b[1]
	var gob: Dictionary = b[3]
	eng.fix_ask = true
	eng.saving_throw(gob, "dex", -50, {})
	check(str(eng.fix_wait.get("key", "")) == "silvery_barbs" and _slots_used(pc) == 0, "an enemy passing any save asks about Silvery Barbs")
	b = _caster_board()
	eng = b[0]
	pc = b[1]
	gob = b[3]
	eng.saving_throw(gob, "dex", -50, {})
	check(_slots_used(pc) == 0, "with no questions, a save against no spell isn't answered with Silvery Barbs")
	b = _caster_board()
	eng = b[0]
	pc = b[1]
	gob = b[3]
	eng.fix_ask = true
	eng.fix_answers = [true]
	eng.saving_throw(gob, "dex", -50, {})
	check(_slots_used(pc) == 1 and not eng.can_react(pc) and pc.effects.any(func(e): return e.get("one_roll", false)), "yes: the slot is spent and someone gets advantage on their next roll")
	b = _caster_board()
	eng = b[0]
	pc = b[1]
	eng.fix_ask = true
	res = eng._attack_hit_defense(b[3], b[2], int(b[2].ac) + 1, int(b[2].ac), 0, 4)
	check(str(eng.fix_wait.get("key", "")) == "silvery_barbs" and str(eng.fix_wait.cid) == pc.id, "an enemy hitting a friend asks the wizard about Silvery Barbs")
	b = _caster_board()
	eng = b[0]
	pc = b[1]
	gob = b[3]
	gob.pos = Vector2i(25, 3)
	eng.fix_ask = true
	eng.saving_throw(gob, "dex", -50, {})
	check(eng.fix_wait.is_empty(), "beyond 60 ft there is no question")
	b = _caster_board()
	eng = b[0]
	pc = b[1]
	eng.fix_ask = true
	eng.saving_throw(b[2], "dex", -50, {})
	check(eng.fix_wait.is_empty(), "a friend's success never asks")
	# A critical hit can be answered too.
	b = _caster_board()
	eng = b[0]
	pc = b[1]
	gob = b[3]
	gob.vals = {"crit_range": 2}
	var asked_crit := false
	for i in 12:
		eng.fix_ask = true
		eng.fix_wait = {}
		var r2: Dictionary = eng.roll_attack(gob, b[2], {"name": "Scimitar", "to_hit": 4, "melee": true, "reach": 5}, {"melee": true})
		if int(r2.nat) >= 2 and str(eng.fix_wait.get("key", "")) == "silvery_barbs" and str(eng.fix_wait.detail).contains("critical"):
			asked_crit = true
			break
	check(asked_crit, "a critical hit asks about Silvery Barbs")
	# "Stop asking" from a question: later chances in the same request are passed over, earlier answers keep their place.
	b = _caster_board()
	eng = b[0]
	pc = b[1]
	gob = b[3]
	eng.fix_ask = true
	eng.fix_answers = [false]
	eng.fix_mutes = {"%s|silvery_barbs" % pc.id: 1}
	eng.saving_throw(gob, "dex", -50, {})
	eng.saving_throw(gob, "dex", -50, {})
	eng.saving_throw(gob, "dex", -50, {})
	check(eng.fix_wait.is_empty() and eng.fix_n == 1 and _slots_used(pc) == 0, "after \"stop asking\" the same request asks nothing more about that spell")

	# ---- Counterspell: the player isn't told the spell and picks the slot.
	b = _caster_board(7)
	eng = b[0]
	pc = b[1]
	mage = b[4]
	for e in pc.casting:
		e.spells.erase("shield")
	eng.s.turn = eng.s.order.find(mage.id)
	eng.begin_turn(mage)
	eng.fix_ask = true
	eng.execute(mage.id, "sp:fire_bolt", {"targets": [pc.id]})
	check(str(eng.fix_wait.get("key", "")) == "counterspell", "PHB 228: a cantrip can be counterspelled too, so the player is asked")
	b = _caster_board(7)
	eng = b[0]
	pc = b[1]
	mage = b[4]
	eng.s.turn = eng.s.order.find(mage.id)
	eng.begin_turn(mage)
	eng.fix_ask = true
	eng.execute(mage.id, "sp:fireball", {"cell": pc.pos})
	var w: Dictionary = eng.fix_wait
	check(str(w.get("key", "")) == "counterspell" and str(w.get("cid", "")) == pc.id, "an enemy's leveled spell asks about Counterspell")
	var txt: String = str(w.get("title", "")) + " " + str(w.get("detail", ""))
	check(not txt.contains("Fireball") and not txt.to_lower().contains("3rd") and not txt.contains("level 3 spell"), "the question doesn't say which spell it is or its level")
	var vals: Array = (w.get("options", []) as Array).map(func(o): return int(o[1]))
	check(vals == [3, 4], "the choices are the slot levels the wizard has left, 3rd and up (%s)" % str(vals))
	b = _caster_board(7)
	eng = b[0]
	pc = b[1]
	mage = b[4]
	eng.s.turn = eng.s.order.find(mage.id)
	eng.begin_turn(mage)
	# (The mage's reaction is already spent, so it can't counter the wizard's Counterspell back: see below.)
	mage.turn.reaction = false
	eng.fix_ask = true
	eng.fix_answers = [4]
	eng.execute(mage.id, "sp:fireball", {"cell": pc.pos})
	check(pc.hp == 200 and int(pc.slots_used[3]) == 1 and int(pc.slots_used[2]) == 0 and not eng.can_react(pc), "answering with the 4th-level slot spends that slot and stops the Fireball")
	check(eng.s.log.any(func(l): return str(l).contains("countered")), "the log says the spell was countered")
	b = _caster_board(7)
	eng = b[0]
	pc = b[1]
	mage = b[4]
	eng.s.turn = eng.s.order.find(mage.id)
	eng.begin_turn(mage)
	eng.fix_ask = true
	eng.fix_answers = [0, false]
	eng.execute(mage.id, "sp:fireball", {"cell": pc.pos})
	check(pc.hp < 200 and int(pc.slots_used[2]) == 0 and int(pc.slots_used[3]) == 0, "answering no lets the Fireball through and spends no slot")
	b = _caster_board(7)
	eng = b[0]
	pc = b[1]
	mage = b[4]
	eng.s.turn = eng.s.order.find(mage.id)
	eng.begin_turn(mage)
	eng.fix_ask = true
	eng.fix_answers = [9, false]
	eng.execute(mage.id, "sp:fireball", {"cell": pc.pos})
	check(pc.hp < 200 and _slots_used(pc) == 0, "a slot level that wasn't offered counts as no")
	b = _caster_board(7)
	eng = b[0]
	pc = b[1]
	mage = b[4]
	eng.add_effect(mage, {"name": "Invisible", "cond": "invisible", "src": mage.id, "rounds": 100, "tick_cid": mage.id})
	eng.s.turn = eng.s.order.find(mage.id)
	eng.begin_turn(mage)
	# The Fireball catches the goblin too: if it saves, Silvery Barbs is a second question. Switched off here so the
	# count below is about Counterspell alone (the one question left is Absorb Elements).
	var quiet: Dictionary = pc.toggles.get("auto_fix", {})
	quiet["silvery_barbs"] = "never"
	pc.toggles["auto_fix"] = quiet
	eng.fix_ask = true
	eng.fix_answers = [false, false]
	eng.execute(mage.id, "sp:fireball", {"cell": pc.pos})
	check(int(pc.slots_used[2]) == 0 and int(pc.slots_used[3]) == 0 and eng.fix_n <= 1, "a caster the wizard can't see can't be counterspelled")
	# The player's own spell is still countered by an enemy mage without any question.
	b = _caster_board(7)
	eng = b[0]
	pc = b[1]
	mage = b[4]
	eng.s.turn = eng.s.order.find(pc.id)
	eng.begin_turn(pc)
	eng.fix_ask = true
	eng.execute(pc.id, "sp:fireball", {"cell": mage.pos})
	check(_slots_used(mage) >= 1 and mage.hp == 200, "an enemy mage counterspells the wizard's Fireball by itself")
	check(str(eng.fix_wait.get("key", "")) == "counterspell" and str(eng.fix_wait.get("cid", "")) == pc.id,
		"PHB 228: Counterspell is a spell, so the wizard is asked whether to counter the mage's Counterspell")

	# ---- Feather Fall and falling.
	b = _caster_board()
	eng = b[0]
	pc = b[1]
	eng.fix_ask = true
	eng.fall([pc.id], 30)
	check(str(eng.fix_wait.get("key", "")) == "feather_fall" and _slots_used(pc) == 0, "a fall asks about Feather Fall first")
	b = _caster_board()
	eng = b[0]
	pc = b[1]
	eng.fix_ask = true
	eng.fix_answers = [true]
	var floated: Array = eng.fall([pc.id, b[2].id], 60)
	check(floated.size() == 2 and pc.hp == 200 and b[2].hp == 200 and _slots_used(pc) == 1 and not eng.has_cond(pc, "prone"), "yes: the wizard and a friend within 60 ft float down unhurt on one casting")
	b = _caster_board()
	eng = b[0]
	pc = b[1]
	eng.fix_ask = true
	eng.fix_answers = [false]
	eng.fall([pc.id], 30)
	check(pc.hp < 200 and pc.hp >= 200 - 18 and eng.has_cond(pc, "prone") and _slots_used(pc) == 0, "no: 3d6 damage for 30 ft and prone (hp %d)" % pc.hp)
	b = _caster_board()
	eng = b[0]
	pc = b[1]
	eng.fix_ask = true
	eng.fall([b[3].id], 30)
	check(eng.fix_wait.is_empty() and b[3].hp < 200, "an enemy's fall doesn't ask the wizard")
	b = _caster_board()
	eng = b[0]
	pc = b[1]
	eng.fix_ask = true
	eng.fall([pc.id], 5)
	check(eng.fix_wait.is_empty() and pc.hp == 200 and not eng.has_cond(pc, "prone"), "a 5 ft drop does nothing")
	b = _caster_board()
	eng = b[0]
	pc = b[1]
	eng.fall([b[2].id], 500)
	check(b[2].hp == 200 and _slots_used(pc) == 1, "with no questions, Feather Fall is cast for a falling friend")
	b = _caster_board()
	eng = b[0]
	pc = b[1]
	pc.toggles["auto_fix"] = {"feather_fall": "never"}
	eng.fall([pc.id], 2000)
	check(pc.hp <= 200 - 20 and _slots_used(pc) == 0, "20d6 at most, and \"never\" means Feather Fall stays unused")

## The same through the server: questions with choices, "stop asking", the three settings, the DM's fall tool.
func _reactions_session() -> void:
	print("== reaction spells, session")
	Session.start_offline("Tester", 30, 12)
	var pid: String = Session.add_character(_caster_sheet(7), 1, Vector2i(3, 3))
	var mid: String = Session.add_monster("mage", Vector2i(9, 3))
	var eng: CombatEngine = Session.engine
	var pc: Dictionary = eng.C(pid)
	pc.max_hp = 200
	pc.hp = 200
	eng.C(mid).max_hp = 200
	eng.C(mid).hp = 200
	# The DM's fall tool asks about Feather Fall.
	Session.request({"type": "dm_fall", "cids": [pid], "feet": 40})
	var q: Dictionary = Session.state.get("pending_fix", {})
	check(str(q.get("key", "")) == "feather_fall" and eng.C(pid).hp == 200, "dm_fall stops to ask about Feather Fall")
	Session.request({"type": "fix_choice", "id": q.get("id", ""), "use": true})
	pc = eng.C(pid)
	check(Session.state.get("pending_fix", {}).is_empty() and pc.hp == 200 and _slots_used(pc) == 1, "yes: no damage, one slot")
	# "No, stop asking": this fall hurts, the setting becomes "never", and the next fall asks nothing.
	Session.request({"type": "dm_fall", "cids": [pid], "feet": 40})
	q = Session.state.get("pending_fix", {})
	check(str(q.get("key", "")) == "feather_fall", "the next fall asks again")
	Session.request({"type": "fix_choice", "id": q.get("id", ""), "never": true})
	pc = eng.C(pid)
	var hp_after: int = pc.hp
	check(Session.state.get("pending_fix", {}).is_empty() and hp_after < 200 and _slots_used(pc) == 1, "\"stop asking\" answers no")
	check(EngineBase.fix_mode(pc, "feather_fall") == "never", "and switches Feather Fall off for that character")
	check(str(Session.sheets[pid].get("auto_fix", {}).get("feather_fall", "")) == "never", "the setting is kept on the sheet")
	Session.request({"type": "dm_fall", "cids": [pid], "feet": 40})
	check(Session.state.get("pending_fix", {}).is_empty() and eng.C(pid).hp < hp_after, "switched off: the next fall just happens")
	# Back to "ask me", then to automatic.
	Session.request({"type": "set_auto_fix", "cid": pid, "id": "feather_fall", "mode": "ask"})
	check(EngineBase.fix_mode(eng.C(pid), "feather_fall") == "ask", "set_auto_fix mode \"ask\" turns the question back on")
	Session.request({"type": "dm_fall", "cids": [pid], "feet": 40})
	q = Session.state.get("pending_fix", {})
	check(str(q.get("key", "")) == "feather_fall", "and the fall asks once more")
	Session.request({"type": "fix_choice", "id": q.get("id", ""), "use": false})
	Session.request({"type": "set_auto_fix", "cid": pid, "id": "feather_fall", "mode": "auto"})
	check(EngineBase.fix_mode(eng.C(pid), "feather_fall") == "auto", "mode \"auto\"")
	Session.request({"type": "set_auto_fix", "cid": pid, "id": "feather_fall", "mode": "bogus"})
	check(EngineBase.fix_mode(eng.C(pid), "feather_fall") == "ask", "an unknown mode falls back to asking")
	# Counterspell: the question carries the slot choices; the answer is a value.
	pc = eng.C(pid)
	pc.hp = 200
	for i in pc.slots_used.size():
		pc.slots_used[i] = 0
	for e in pc.casting:
		e.spells.erase("shield")
		e.spells.erase("absorb_elements")
		e.spells.erase("silvery_barbs")
	Session.request({"type": "dm_start_combat"})
	Session.auto_monsters = false
	eng.s.turn = eng.s.order.find(mid)
	eng.begin_turn(eng.C(mid))
	# (The mage's reaction is already spent, so it can't counter the wizard's Counterspell back.)
	eng.C(mid).turn.reaction = false
	Session._handle(1, {"type": "action", "cid": mid, "aid": "sp:fireball", "params": {"cell": eng.C(pid).pos}})
	q = Session.state.get("pending_fix", {})
	check(str(q.get("key", "")) == "counterspell" and q.has("options"), "the server's question about Counterspell carries the slot choices")
	check(not Session.state.log.any(func(l): return str(l).contains("Fireball")), "and the log hasn't given the spell away")
	check(eng.C(pid).hp == 200 and _slots_used(eng.C(mid)) == 0, "the casting is undone while the question is open")
	# The battle screen offers one button per slot, No, and "stop asking".
	var bs = load("res://scenes/battle.tscn").instantiate()
	add_child(bs)
	await get_tree().process_frame
	bs.control_cid = pid
	bs.selected_cid = pid
	bs._refresh_ui()
	check(bs.fix_panel != null and bs.fix_panel.visible and bs.fix_row.get_child_count() == (q.options as Array).size() + 2, "the screen shows a button per slot level, No, and No, stop asking")
	var pm := PopupMenu.new()
	bs.add_child(pm)
	bs._fill_fix_menu(pm)
	var texts: Array = []
	for i in pm.item_count:
		texts.append(pm.get_item_text(i))
	check(texts.any(func(t): return str(t).begins_with("Counterspell") and str(t).contains("ask me")), "the 🎲 menu lists Counterspell as \"ask me\"")
	check(texts.any(func(t): return str(t).begins_with("Feather Fall")), "and Feather Fall")
	bs._answer_fix(true, 3)
	check(Session.state.get("pending_fix", {}).is_empty(), "answering from the screen closes the question")
	pc = eng.C(pid)
	check(int(pc.slots_used[2]) == 1 and pc.hp == 200, "the 3rd-level slot is spent and the Fireball is stopped")
	check(Session.state.log.any(func(l): return str(l).contains("countered")), "the log tells what happened")
	bs.queue_free()
	await get_tree().process_frame
	Session.request({"type": "dm_end_combat"})
