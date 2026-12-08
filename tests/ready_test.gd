extends Node
## Headless checks for the Ready action (PHB p.193): readying a weapon attack or a spell, the triggers (an enemy
## comes into view / range, a chosen creature, a chosen door opens), the player's question when it fires (and
## "no" keeping it ready), one attack only, held spells (slot spent at once, concentration, lost when it breaks),
## the action lapsing at the start of the readier's next turn, and Ready being a fight-only action.
## Run: Godot --headless --path . res://tests/ready_test.tscn   (exit code 1 on failure)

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

func _archer_sheet() -> Dictionary:
	var ch = Rules.new_character()
	ch.merge({"name": "Wren", "race": "human", "background": "soldier",
		"base_scores": {"str": 12, "dex": 16, "con": 14, "int": 10, "wis": 12, "cha": 8},
		"classes": [{"id": "fighter", "level": 5, "subclass": "champion"}], "skills": ["perception", "stealth"],
		"equipment": {"armor": "leather", "shield": false, "weapons": ["longbow", "shortsword"]}}, true)
	return ch

func _wizard_sheet() -> Dictionary:
	var ch = Rules.new_character()
	ch.merge({"name": "Zed", "race": "human", "background": "sage",
		"base_scores": {"str": 8, "dex": 14, "con": 14, "int": 16, "wis": 12, "cha": 10},
		"classes": [{"id": "wizard", "level": 5, "subclass": "evocation"}],
		"spells": {"wizard": ["fire_bolt", "magic_missile", "shield", "bless"]}, "spellbook": ["magic_missile", "shield"],
		"equipment": {"armor": "", "shield": false, "weapons": ["quarterstaff"]}}, true)
	return ch

## A 24x12 room: a wall down column 10 with a closed door at (10, 5). The character stands inside at (3, 5).
func _room(sheet: Dictionary) -> Dictionary:
	Session.start_offline("DM", 24, 12)
	Session.auto_monsters = false
	var e := eng()
	for y in 12:
		e.set_cell(Vector2i(10, y), EngineBase.WALL)
	var door := MapObjects.place(e, MapObjects.make("door", Vector2i(10, 5)))
	var pid: String = Session.add_character(sheet, 1, Vector2i(3, 5))
	return {"pc": e.C(pid), "door": door}

func _goblin(at: Vector2i) -> Dictionary:
	var gid: String = Session.add_monster("goblin", at)
	var g: Dictionary = eng().C(gid)
	g.hp = 200
	g.max_hp = 200
	return g

func _turn_of(c: Dictionary) -> void:
	var e := eng()
	e.s.turn = e.s.order.find(c.id)
	e.begin_turn(c)

func _act(c: Dictionary, aid: String, params: Dictionary) -> void:
	Session.request({"type": "action", "cid": c.id, "aid": aid, "params": params})

func _readied(c: Dictionary) -> Dictionary:
	return eng()._readied_of(eng().C(c.id))

func _log_has(txt: String) -> bool:
	return Session.state.log.any(func(l): return txt in str(l))

func _bow_id(pc: Dictionary) -> String:
	for a in eng().get_actions(pc):
		if a.kind == "weapon" and "Longbow" in str(a.name) and not a.has("ammo_uid"):
			return str(a.id)
	return ""

func _ready() -> void:
	_menu()
	_door_trigger()
	_sees_trigger()
	_who_trigger()
	_held_spell()
	_magic_stone()
	_lapses()
	print("READY DONE passed=%d failed=%d" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

func _menu() -> void:
	print("== the Ready action")
	var r := _room(_archer_sheet())
	var pc: Dictionary = r.pc
	var gob := _goblin(Vector2i(15, 5))
	var ra: Dictionary = eng().find_action(pc, "ready")
	check(not ra.is_empty() and not ra.enabled and "fight" in str(ra.reason), "out of a fight Ready is greyed out")
	Session.request({"type": "dm_start_combat"})
	_turn_of(pc)
	ra = eng().find_action(eng().C(pc.id), "ready")
	check(ra.enabled and str(ra.cost) == "action", "in a fight, on its turn, Ready costs the action")
	var bow := _bow_id(pc)
	check(bow != "" and ra.choices.any(func(x): return str(x[0]) == bow), "the longbow can be readied")
	check(ra.choices.all(func(x): return not str(x[0]).begins_with("sp:")), "a fighter has no spells to ready")
	var whens: Array = ra.choices2.map(func(x): return str(x[0]))
	check("sees" in whens, "trigger: an enemy comes within range")
	check(("door:" + str(r.door.id)) in whens, "trigger: the door opens")
	check(not ("who:" + str(gob.id)) in whens, "a goblin behind the closed door can't be named (not seen)")
	_act(pc, "ready", {"targets": [pc.id], "opts": {"ready_with": "nonsense", "ready_when": "sees"}})
	check(_readied(pc).is_empty() and int(eng().C(pc.id).turn.action) == 1, "a bad pick readies nothing and keeps the action")

## The user's case: hidden inside, bow readied for when the door opens.
func _door_trigger() -> void:
	print("== when the door opens")
	var r := _room(_archer_sheet())
	var pc: Dictionary = r.pc
	var gob := _goblin(Vector2i(14, 5))
	Session.request({"type": "dm_start_combat"})
	_turn_of(pc)
	pc = eng().C(pc.id)
	pc.hidden = true
	var bow := _bow_id(pc)
	_act(pc, "ready", {"targets": [pc.id], "opts": {"ready_with": bow, "ready_when": "door:" + str(r.door.id)}})
	pc = eng().C(pc.id)
	var rd := _readied(pc)
	check(not rd.is_empty() and str(rd.when) == "door", "the bow is readied for the door")
	check(int(pc.turn.action) == 0, "readying spent the action")
	check(pc.hidden, "readying doesn't give away a hidden archer")
	check(eng().has_tag(pc, "readied"), "it shows as an effect on the character")
	# The goblin's turn: it walks to the door and opens it.
	gob = eng().C(gob.id)
	_turn_of(gob)
	Session.state.log = []
	Session.request({"type": "move", "cid": gob.id, "to": Vector2i(8, 5)})
	var q: Dictionary = Session.state.get("pending_fix", {})
	check(str(q.get("key", "")) == "readied" and str(q.get("cid", "")) == str(pc.id), "the player is asked whether to shoot")
	check("opens the door" in str(q.get("detail", "")), "the question says the goblin opened the door")
	if q.is_empty():
		return
	Session.request({"type": "fix_choice", "id": q.id, "use": true})
	pc = eng().C(pc.id)
	gob = eng().C(gob.id)
	check(_log_has("readied action") and _log_has("vs AC"), "yes: the readied arrow flies")
	check(not eng().can_react(pc), "the shot used the reaction")
	check(_readied(pc).is_empty(), "the readied action is spent")
	check(not pc.hidden, "shooting gives the archer away")
	check(MapObjects.door_at(eng().s, Vector2i(10, 5)).get("open", false), "the door is open")
	var shots: int = Session.state.log.filter(func(l): return "vs AC" in str(l)).size()
	check(shots == 1, "one attack roll, with advantage from hiding")
	check(_log_has("(adv"), "the hidden archer shoots with advantage")

## "An enemy comes within range" with a shortsword: it goes off as the goblin steps next to the fighter, once.
func _sees_trigger() -> void:
	print("== an enemy comes within range")
	var r := _room(_archer_sheet())
	var pc: Dictionary = r.pc
	MapObjects.set_door(eng(), r.door, true)
	var gob := _goblin(Vector2i(8, 5))
	Session.request({"type": "dm_start_combat"})
	_turn_of(pc)
	pc = eng().C(pc.id)
	var sword := ""
	for a in eng().get_actions(pc):
		if a.kind == "weapon" and a.atk.get("melee", false) and sword == "":
			sword = str(a.id)
	_act(pc, "ready", {"targets": [pc.id], "opts": {"ready_with": sword, "ready_when": "sees"}})
	check(not _readied(pc).is_empty(), "the shortsword is readied")
	# Say "no" the first time: it stays ready.
	gob = eng().C(gob.id)
	_turn_of(gob)
	Session.state.log = []
	Session.request({"type": "move", "cid": gob.id, "to": Vector2i(4, 5)})
	var q: Dictionary = Session.state.get("pending_fix", {})
	check(str(q.get("key", "")) == "readied", "asked as the goblin steps into reach")
	if not q.is_empty():
		Session.request({"type": "fix_choice", "id": q.id, "use": false})
	pc = eng().C(pc.id)
	gob = eng().C(gob.id)
	check(gob.pos == Vector2i(4, 5), "no: the goblin finishes its move")
	check(not _readied(pc).is_empty() and eng().can_react(pc), "no: the action stays ready and the reaction unspent")
	# Switched to automatic: the next one to step in gets it without a question.
	pc.toggles.auto_fix = {"readied": true}
	var g2 := _goblin(Vector2i(8, 7))
	g2.initiative = -5
	eng().s.order.append(g2.id)
	_turn_of(g2)
	Session.state.log = []
	var hp0: int = int(g2.hp)
	Session.request({"type": "move", "cid": g2.id, "to": Vector2i(4, 6)})
	pc = eng().C(pc.id)
	check(Session.state.get("pending_fix", {}).is_empty(), "automatic: no question")
	check(_log_has("readied action"), "automatic: it goes off")
	check(_readied(pc).is_empty() and not eng().can_react(pc), "spent with the reaction")
	var swings: int = Session.state.log.filter(func(l): return "Unarmed" in str(l) or "Shortsword" in str(l) or "Quarterstaff" in str(l)).size()
	check(swings <= 2, "one attack, not the Extra Attack pair (%d lines)" % swings)

## A named creature: other enemies coming into range don't set it off.
func _who_trigger() -> void:
	print("== a chosen creature")
	var r := _room(_archer_sheet())
	var pc: Dictionary = r.pc
	MapObjects.set_door(eng(), r.door, true)
	var boss := _goblin(Vector2i(4, 9))
	boss.name = "Boss"
	var minion := _goblin(Vector2i(6, 1))
	Session.request({"type": "dm_start_combat"})
	pc = eng().C(pc.id)
	pc.toggles.auto_fix = {"readied": true}
	_turn_of(pc)
	var sword := ""
	for a in eng().get_actions(pc):
		if a.kind == "weapon" and a.atk.get("melee", false) and sword == "":
			sword = str(a.id)
	var ra: Dictionary = eng().find_action(pc, "ready")
	check(ra.choices2.any(func(x): return str(x[0]) == "who:" + str(boss.id)), "the boss can be named")
	_act(pc, "ready", {"targets": [pc.id], "opts": {"ready_with": sword, "ready_when": "who:" + str(boss.id)}})
	minion = eng().C(minion.id)
	_turn_of(minion)
	Session.state.log = []
	Session.request({"type": "move", "cid": minion.id, "to": Vector2i(4, 4)})
	check(not _readied(pc).is_empty() and not _log_has("readied action"), "the minion stepping up doesn't set it off")
	boss = eng().C(boss.id)
	_turn_of(boss)
	Session.request({"type": "move", "cid": boss.id, "to": Vector2i(3, 6)})
	check(_log_has("readied action") and _readied(pc).is_empty(), "the boss does")

## A readied spell: the slot goes when it's readied, it's held with concentration, and lost if that breaks.
func _held_spell() -> void:
	print("== held spells")
	var r := _room(_wizard_sheet())
	var pc: Dictionary = r.pc
	MapObjects.set_door(eng(), r.door, true)
	var gob := _goblin(Vector2i(20, 5))
	Session.request({"type": "dm_start_combat"})
	pc = eng().C(pc.id)
	pc.toggles.auto_fix = {"readied": true}
	_turn_of(pc)
	var ra: Dictionary = eng().find_action(pc, "ready")
	var ids: Array = ra.choices.map(func(x): return str(x[0]))
	check("sp:magic_missile" in ids and "sp:fire_bolt" in ids, "Magic Missile and Fire Bolt can be readied")
	check(not "sp:shield" in ids and not "sp:bless" in ids, "Shield (a reaction) and Bless (not an attack) can't")
	var used0: int = int(pc.slots_used[0])
	_act(pc, "ready", {"targets": [pc.id], "opts": {"ready_with": "sp:magic_missile", "ready_when": "sees"}})
	pc = eng().C(pc.id)
	check(int(pc.slots_used[0]) == used0 + 1, "readying Magic Missile spends the 1st-level slot now")
	check(str(pc.conc.get("spell", "")) == "readied:magic_missile", "the wizard concentrates on the held spell")
	eng().end_concentration(pc)
	check(_readied(pc).is_empty(), "lost concentration: the held spell is gone")
	# Again with Fire Bolt, and this time it is released.
	_turn_of(pc)
	pc = eng().C(pc.id)
	_act(pc, "ready", {"targets": [pc.id], "opts": {"ready_with": "sp:fire_bolt", "ready_when": "sees"}})
	gob = eng().C(gob.id)
	gob.hp = 200
	_turn_of(gob)
	Session.state.log = []
	# Fire Bolt reaches 120 ft: the goblin is already in range, so stepping around in view doesn't count;
	# hide it behind the wall first and let it come back through the doorway.
	eng().s.combatants[gob.id].pos = Vector2i(12, 2)
	_turn_of(pc)
	pc = eng().C(pc.id)
	pc.effects = pc.effects.filter(func(e): return e.get("tag", "") != "readied")
	pc.conc = {}
	_act(pc, "ready", {"targets": [pc.id], "opts": {"ready_with": "sp:fire_bolt", "ready_when": "sees"}})
	gob = eng().C(gob.id)
	_turn_of(gob)
	Session.state.log = []
	Session.request({"type": "move", "cid": gob.id, "to": Vector2i(9, 5)})
	pc = eng().C(pc.id)
	check(_log_has("readied action") and _log_has("Fire Bolt"), "the goblin comes through the doorway and the held Fire Bolt is released")
	check(pc.conc.is_empty(), "released: no concentration left over")
	check(not eng().can_react(pc), "it took the reaction")

## Until the start of the readier's next turn.
func _lapses() -> void:
	print("== it lapses")
	var r := _room(_archer_sheet())
	var pc: Dictionary = r.pc
	_goblin(Vector2i(15, 5))
	Session.request({"type": "dm_start_combat"})
	_turn_of(pc)
	pc = eng().C(pc.id)
	_act(pc, "ready", {"targets": [pc.id], "opts": {"ready_with": _bow_id(pc), "ready_when": "sees"}})
	check(not _readied(pc).is_empty(), "readied")
	_turn_of(pc)
	check(_readied(pc).is_empty(), "gone at the start of the next turn")
	Session.request({"type": "dm_end_combat"})
	check(_readied(pc).is_empty(), "and nothing is left after the fight")

## Magic Stone: a stone in hand can be readied as a throw (no slot, no concentration); a stone is used when it goes off.
func _magic_stone() -> void:
	print("== readying a magic stone")
	var r := _room(_wizard_sheet())
	var pc: Dictionary = r.pc
	MapObjects.set_door(eng(), r.door, true)
	var gob := _goblin(Vector2i(12, 2))
	Session.request({"type": "dm_start_combat"})
	pc = eng().C(pc.id)
	pc.toggles.auto_fix = {"readied": true}
	eng().add_effect(pc, {"name": "Magic Stones", "tag": "magic_stone", "src": pc.id, "spell": "magic_stone", "attack": 6, "dice": "1d6+3", "uses": 3, "rounds": 10, "tick_cid": pc.id, "tick_on": "start"})
	_turn_of(pc)
	pc = eng().C(pc.id)
	var ra: Dictionary = eng().find_action(pc, "ready")
	check(ra.choices.any(func(x): return str(x[0]) == "magic_stone_throw"), "a held magic stone can be readied")
	_act(pc, "ready", {"targets": [pc.id], "opts": {"ready_with": "magic_stone_throw", "ready_when": "sees"}})
	pc = eng().C(pc.id)
	var rd := _readied(pc)
	check(not rd.is_empty() and int(rd.range) == 60, "the stone is readied with its 60 ft range")
	check(pc.conc.is_empty(), "no concentration for a readied stone")
	var stones: Callable = func() -> int:
		var n := 0
		for e in eng().C(pc.id).effects:
			if e.get("tag", "") == "magic_stone":
				n += int(e.uses)
		return n
	check(stones.call() == 3, "readying doesn't use a stone yet")
	gob = eng().C(gob.id)
	_turn_of(gob)
	Session.state.log = []
	Session.request({"type": "move", "cid": gob.id, "to": Vector2i(9, 5)})
	pc = eng().C(pc.id)
	check(_log_has("readied action") and (_log_has("bludgeoning") or _log_has("MISS")), "the goblin comes into range and the stone is thrown (hit or miss)")
	check(stones.call() == 2, "the throw used one stone")
	check(not eng().can_react(pc) and _readied(pc).is_empty(), "it took the reaction and the readied action is spent")
