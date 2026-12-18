extends Node
## Combat RAW test plan, chat 3: the Mastermind rogue (Xanathar's Guide p.46), added to the game in the same chat.
## Uses tests/helpers/party_fixture.gd and fixed dice.
## Run: Godot --headless --path . res://tests/mastermind_test.tscn   (exit code 1 on failure)
##
## Known simplifications, not asserted here:
## - Help gives advantage to the first attack by ANY ally of the helper, not to one ally the helper names.
## - Master of Intrigue's mimicry and Soul of Deceit's false thoughts are role-play: the game only notes them
##   (Soul of Deceit in the log when a mind-reading spell is cast within 60 ft).
## - Misdirection counts the cover a creature gives as the lines it cuts (DMG p.251), like wall cover. Creatures
##   still give no cover to ordinary attacks (the user's earlier ruling); only Misdirection asks.

const PF = preload("res://tests/helpers/party_fixture.gd")

var eng: CombatEngine
var fails := 0
var passes := 0

func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
		print("  ok   ", what)
	else:
		fails += 1
		print("  FAIL ", what)

func _ready() -> void:
	_data()
	_intrigue()
	_tactics()
	_help_rules()
	_hotbar()
	_ai()
	_session()
	_manipulator()
	_misdirection()
	_soul_of_deceit()
	PF.real_dice()
	print("mastermind_test: %d passed, %d failed" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

func dummy(mid: String, at: Vector2i, ac := 10, team := "enemy") -> Dictionary:
	var m := PF.add_mon(eng, mid, at, team)
	m.max_hp = 999
	m.hp = 999
	m.ac = ac
	return m

func action(c: Dictionary, aid: String) -> Dictionary:
	for a in eng.get_actions(c):
		if str(a.id) == aid:
			return a
	return {}

func usable(c: Dictionary, aid: String) -> bool:
	var a := action(c, aid)
	return not a.is_empty() and bool(a.enabled)

func helped(t: Dictionary, by: Dictionary) -> bool:
	return t.get("effects", []).any(func(e): return e.get("tag", "") == "helped" and str(e.get("src", "")) == str(by.id))

func melee_atk(c: Dictionary) -> Dictionary:
	for x in eng.attacks_of(c):
		if x.get("melee", true):
			return x
	return {}

func ranged_atk(c: Dictionary) -> Dictionary:
	for x in eng.attacks_of(c):
		if not x.get("melee", true):
			return x
	return {}

# ---------------------------------------------------------------- the subclass in the data

func _data() -> void:
	print("== Mastermind in the data (XGtE 46)")
	var sub: Dictionary = Data.subclass("rogue", "mastermind")
	check(not sub.is_empty() and str(sub.get("name", "")) == "Mastermind" and str(sub.get("source", "")) == "XGtE", "the rogue has a Mastermind archetype from Xanathar's")
	var by_level := {"3": ["master_of_intrigue", "master_of_tactics"], "9": ["insightful_manipulator"], "13": ["misdirection"], "17": ["soul_of_deceit"]}
	check(sub.get("features", {}) == by_level, "features at 3rd, 9th, 13th and 17th level, as in the book")
	var described := true
	for lv in by_level:
		for fid in by_level[lv]:
			var fd: Dictionary = Data.feature(fid)
			if fd.is_empty() or str(fd.get("desc", "")) == "":
				described = false
				print("    missing description: ", fid)
	check(described, "every Mastermind feature has a description in features.json")
	var r2: Dictionary = PF.sheet("rogue", 2)
	var r3: Dictionary = PF.sheet("rogue", 3)
	check(str(r3.classes[0].subclass) == "mastermind", "the party fixture's rogue is a Mastermind from 3rd level")
	var f2: Dictionary = Rules.derive(r2).features
	var f3: Dictionary = Rules.derive(r3).features
	check(not f2.has("master_of_tactics") and f3.has("master_of_intrigue") and f3.has("master_of_tactics"), "Master of Intrigue and Master of Tactics arrive at 3rd level")
	var f8: Dictionary = Rules.derive(PF.sheet("rogue", 8)).features
	var f9: Dictionary = Rules.derive(PF.sheet("rogue", 9)).features
	var f13: Dictionary = Rules.derive(PF.sheet("rogue", 13)).features
	var f17: Dictionary = Rules.derive(PF.sheet("rogue", 17)).features
	check(not f8.has("insightful_manipulator") and f9.has("insightful_manipulator"), "Insightful Manipulator at 9th")
	check(not f9.has("misdirection") and f13.has("misdirection"), "Misdirection at 13th")
	check(not f13.has("soul_of_deceit") and f17.has("soul_of_deceit"), "Soul of Deceit at 17th")

# ---------------------------------------------------------------- Master of Intrigue

func _intrigue() -> void:
	print("== Master of Intrigue (XGtE 46)")
	# A criminal (dice set, thieves' tools): the two kits come plainly, the gaming set is a pick of another set.
	var ch: Dictionary = PF.sheet("rogue", 3, {"rogue": {"background": "criminal"}})
	var tools: Array = Crafting.tool_profs(ch)
	check("disguise_kit" in tools and "forgery_kit" in tools, "proficiency with the disguise kit and the forgery kit")
	var mm: Array = Crafting.grants(ch).filter(func(g): return str(g.source) == "Mastermind")
	check(mm.size() == 3, "three Mastermind tool rows in the builder")
	var game: Array = mm.filter(func(g): return g.has("of") and g.of == ["gaming"])
	check(game.size() == 1 and str(Crafting.pick_of(ch, game[0])) != "dice_set", "one gaming set of your choice; by default one the character doesn't already have")
	ch.tool_picks = {str(game[0].key): "playing_cards"}
	check("playing_cards" in Crafting.tool_profs(ch), "the gaming set pick follows the player's choice")
	# The fixture's charlatan already has both kits: each becomes a free pick of another tool (PHB p.125).
	var chr: Dictionary = PF.sheet("rogue", 3)
	var mm2: Array = Crafting.grants(chr).filter(func(g): return str(g.source) == "Mastermind")
	var picks2: Array = mm2.filter(func(g): return g.has("of"))
	check(picks2.size() == 3, "a charlatan Mastermind gets a free tool pick for each kit it already had")
	var t2: Array = Crafting.tool_profs(chr)
	check(t2.size() == 6 and "disguise_kit" in t2 and "forgery_kit" in t2 and "thieves_tools" in t2, "so it ends with six tools: thieves' tools, both kits and three more")
	check(not Crafting.tool_profs(PF.sheet("rogue", 2, {"rogue": {"background": "criminal"}})).has("disguise_kit"), "no Mastermind tools before 3rd level")
	# Two languages of your choice.
	var langs: Array = Crafting.languages(ch)
	check(langs.size() == 2, "two languages (defaults Elvish and Infernal)")
	ch.choices = {"mastermind_lang_a": "Draconic", "mastermind_lang_b": "Undercommon"}
	langs = Crafting.languages(ch)
	check("Draconic" in langs and "Undercommon" in langs, "the languages follow the sheet's choices")
	var keys: Array = Progression.feature_choices(Rules.derive(ch).features.keys(), ch).map(func(r): return str(r.key))
	check("mastermind_lang_a" in keys and "mastermind_lang_b" in keys, "the builder asks for both languages")
	check(Crafting.languages(PF.sheet("rogue", 2)).is_empty(), "no extra languages before 3rd level")

# ---------------------------------------------------------------- Master of Tactics

func _tactics() -> void:
	print("== Master of Tactics (XGtE 46)")
	eng = PF.engine()
	var rog := PF.add_pc(eng, PF.sheet("rogue", 3), Vector2i(2, 5))
	var pal := PF.add_pc(eng, PF.sheet("paladin", 3), Vector2i(8, 6))
	var gob := dummy("goblin", Vector2i(8, 5))     # 30 ft from the rogue
	var far := dummy("goblin", Vector2i(9, 9))     # 35 ft
	PF.fight(eng, rog)
	var h: Dictionary = action(rog, "help")
	check(int(h.get("range", 0)) == 30, "Help reaches an enemy up to 30 ft away")
	var bh: Dictionary = action(rog, "b_help")
	check(not bh.is_empty() and str(bh.cost) == "bonus" and int(bh.range) == 30, "Help (bonus): the Help action as a bonus action")
	check(str(action(rog, "b_help_check").get("cost", "")) == "bonus", "Help with a check as a bonus action too")
	check(not eng.execute(rog.id, "b_help", {"targets": [far.id]}), "an enemy 35 ft away is out of reach")
	check(eng.execute(rog.id, "b_help", {"targets": [gob.id]}), "Help on an enemy 30 ft away, as a bonus action")
	check(int(rog.turn.bonus) == 0 and int(rog.turn.action) == 1, "it spends the bonus action and leaves the action")
	check(helped(gob, rog), "the enemy is distracted")
	check(not usable(rog, "b_help"), "only one bonus action a turn")
	check(usable(rog, "help"), "the action can still Help")
	# A thief (no Master of Tactics) keeps the 5-ft Help and has no bonus-action copy.
	var th := PF.add_pc(eng, PF.sheet("rogue", 3, {"rogue_sub": "thief"}), Vector2i(2, 12))
	PF.give_turn(eng, th)
	check(int(action(th, "help").range) == 5 and action(th, "b_help").is_empty(), "other rogues: Help only within 5 ft, and only as an action")
	# The far target must see or hear the mastermind.
	eng = PF.engine()
	rog = PF.add_pc(eng, PF.sheet("rogue", 3), Vector2i(2, 5))
	gob = dummy("goblin", Vector2i(6, 5))
	var near := dummy("goblin", Vector2i(3, 5))
	PF.fight(eng, rog)
	eng.add_effect(gob, {"name": "Deaf", "cond": "deafened", "src": "test", "rounds": 10})
	eng.add_effect(gob, {"name": "Blind", "cond": "blinded", "src": "test", "rounds": 10})
	check(not eng.execute(rog.id, "b_help", {"targets": [gob.id]}), "not from 20 ft on a creature that can neither see nor hear you")
	check(int(rog.turn.bonus) == 1, "nothing spent on a refused Help")
	eng.remove_effects_where(gob, func(e): return e.get("cond", "") == "blinded")
	check(eng.execute(rog.id, "b_help", {"targets": [gob.id]}), "a deafened creature that can see you can still be distracted")
	eng.add_effect(near, {"name": "Deaf", "cond": "deafened", "src": "test", "rounds": 10})
	eng.add_effect(near, {"name": "Blind", "cond": "blinded", "src": "test", "rounds": 10})
	check(eng.execute(rog.id, "help", {"targets": [near.id]}), "within 5 ft the plain Help needs neither (PHB 192)")
	# Help with a check as a bonus action.
	eng = PF.engine()
	rog = PF.add_pc(eng, PF.sheet("rogue", 3), Vector2i(2, 5))
	var ally := PF.add_pc(eng, PF.sheet("monk", 3), Vector2i(3, 5))
	dummy("goblin", Vector2i(12, 5))
	PF.fight(eng, rog)
	check(eng.execute(rog.id, "b_help_check", {"targets": [ally.id]}), "bonus-action Help with a check on an ally within 5 ft")
	check(eng.has_tag(ally, "help_check") and int(rog.turn.action) == 1, "the ally's next check has advantage; the action is still free")
	# Out of a fight there is no bonus action to spend: only the ordinary Help forms.
	eng = PF.engine()
	rog = PF.add_pc(eng, PF.sheet("rogue", 3), Vector2i(2, 5))
	check(action(rog, "b_help").is_empty() and action(rog, "b_help_check").is_empty(), "no bonus-action Help out of a fight")

# ---------------------------------------------------------------- what Help gives (PHB 192)

func _help_rules() -> void:
	print("== Help: advantage for an ally, not for the helper (PHB 192)")
	eng = PF.engine()
	var rog := PF.add_pc(eng, PF.sheet("rogue", 3), Vector2i(2, 5))
	var pal := PF.add_pc(eng, PF.sheet("paladin", 3), Vector2i(7, 6))
	var gob := dummy("goblin", Vector2i(7, 5), 10)
	var gob2 := dummy("goblin", Vector2i(8, 5), 10)
	PF.fight(eng, rog)
	check(eng.execute(rog.id, "b_help", {"targets": [gob.id]}), "the rogue Helps against the goblin")
	var bow := ranged_atk(rog)
	check(eng.attack_advantage(rog, gob, false, bow) == 0, "the helper's own attack gets no advantage from its Help")
	check(eng.attack_advantage(gob2, gob, true, melee_atk(gob2)) == 0, "nor does anyone on the other side")
	var sword := melee_atk(pal)
	check(eng.attack_advantage(pal, gob, true, sword) == 1, "an ally's attack has advantage")
	# The helper attacking does not spend it.
	PF.all_dice(15)
	eng.roll_attack(rog, gob, bow, {"melee": false})
	check(helped(gob, rog), "the helper's own attack doesn't use the Help up")
	eng.roll_attack(pal, gob, sword, {"melee": true})
	check(not helped(gob, rog), "the ally's first attack uses it")
	check(eng.attack_advantage(pal, gob, true, sword) == 0, "so the ally's second attack is a straight roll")
	# It ends at the start of the helper's next turn.
	eng.execute(rog.id, "help", {"targets": [gob2.id]})
	PF.give_turn(eng, rog)
	check(not helped(gob2, rog), "an unused Help ends at the start of the helper's next turn")
	PF.real_dice()

# ---------------------------------------------------------------- the hotbar

func _hotbar() -> void:
	print("== the hotbar shows Help (bonus)")
	eng = PF.engine()
	var rog := PF.add_pc(eng, PF.sheet("rogue", 3), Vector2i(2, 5))
	var pal := PF.add_pc(eng, PF.sheet("paladin", 3), Vector2i(3, 6))
	var gob := dummy("goblin", Vector2i(6, 5))
	PF.fight(eng, rog)
	var plan: Dictionary = HotbarPlan.build(eng.get_actions(rog), "all", false, true)
	var hb: Array = plan.main.filter(func(e): return str(e.id) == "help_bonus")
	check(hb.size() == 1, "a Help (bonus) button on the main bar")
	if hb.size() == 1:
		check(str(hb[0].a.name) == "Help (bonus)" and str(hb[0].a.cost) == "bonus", "named Help (bonus), costing the bonus action")
		check(hb[0].variants.size() == 2 and hb[0].choose, "a press asks: help with an attack or with a check")
		check(HotbarPlan.variant_label(hb[0], hb[0].variants[0]).contains("bonus action"), "the choice says it is the bonus action")
	check(plan.more.any(func(e): return str(e.id) == "help"), "the action Help stays in the More fold")
	var basic: Dictionary = HotbarPlan.build(eng.get_actions(rog), "basic", false, true)
	check(basic.main.any(func(e): return str(e.id) == "help_bonus"), "and on the Actions tab")
	eng.execute(rog.id, "b_help", {"targets": [gob.id]})
	plan = HotbarPlan.build(eng.get_actions(rog), "all", false, true)
	hb = plan.main.filter(func(e): return str(e.id) == "help_bonus")
	check(hb.size() == 1 and hb[0].pick.is_empty() and not bool(hb[0].a.enabled), "greyed out once the bonus action is spent")
	var calm := PF.engine()
	var rog2 := PF.add_pc(calm, PF.sheet("rogue", 3), Vector2i(2, 5))
	var out_plan: Dictionary = HotbarPlan.build(calm.get_actions(rog2), "all", false, false)
	check(not out_plan.main.any(func(e): return str(e.id) == "help_bonus"), "no Help (bonus) button out of a fight")
	var th := PF.add_pc(eng, PF.sheet("rogue", 3, {"rogue_sub": "thief"}), Vector2i(2, 12))
	PF.give_turn(eng, th)
	check(not HotbarPlan.build(eng.get_actions(th), "all", false, true).main.any(func(e): return str(e.id) == "help_bonus"), "other rogues have no such button")

# ---------------------------------------------------------------- the AI

func _ai() -> void:
	print("== an automatic Mastermind uses its bonus-action Help")
	eng = PF.engine()
	var rog := PF.add_pc(eng, PF.sheet("rogue", 3), Vector2i(2, 5))
	var pal := PF.add_pc(eng, PF.sheet("paladin", 3), Vector2i(7, 6))
	var gob := dummy("goblin", Vector2i(7, 5))
	var lone := dummy("goblin", Vector2i(3, 12))   # nobody fights this one
	PF.fight(eng, rog)
	var ai := CombatAI.new(eng)
	ai.allow_move = false
	ai.run_turn(rog)
	check(int(rog.turn.bonus) == 0, "the AI spends its bonus action")
	check(helped(gob, rog), "on Help against the enemy its ally is fighting (25 ft away)")
	check(not helped(lone, rog), "not on an enemy no ally is fighting")
	# With no ally fighting anyone it doesn't waste it.
	eng = PF.engine()
	rog = PF.add_pc(eng, PF.sheet("rogue", 3), Vector2i(2, 5))
	gob = dummy("goblin", Vector2i(7, 5))
	PF.fight(eng, rog)
	ai = CombatAI.new(eng)
	ai.allow_move = false
	ai.run_turn(rog)
	check(not helped(gob, rog), "alone, the AI doesn't Help (it can't help itself)")

# ---------------------------------------------------------------- through the Session, as a player

func _session() -> void:
	print("== Help (bonus) as a player's request through the Session")
	Session.start_offline("DM", 24, 14)
	Session.auto_monsters = false
	var rid: String = Session.add_character(PF.sheet("rogue", 3), 2, Vector2i(2, 5))
	var pid: String = Session.add_character(PF.sheet("paladin", 3), 1, Vector2i(7, 6))
	Session.request({"type": "dm_place_monster", "mid": "goblin", "at": Vector2i(7, 5)})
	var e: CombatEngine = Session.engine
	var gobs: Array = e.all_combatants().filter(func(o): return o.kind == "monster")
	check(gobs.size() == 1, "a goblin on the board")
	if gobs.is_empty():
		return
	var gob: Dictionary = gobs[0]
	Session.players[2] = {"name": "Pat", "cids": [rid]}
	e.start_combat()
	var rog: Dictionary = e.C(rid)
	e.s.turn = e.s.order.find(rid)
	e.begin_turn(rog)
	Session._handle(3, {"type": "action", "cid": rid, "aid": "b_help", "params": {"targets": [gob.id]}})
	check(not gob.get("effects", []).any(func(x): return x.get("tag", "") == "helped"), "another player can't use the rogue's Help")
	Session._handle(2, {"type": "action", "cid": rid, "aid": "b_help", "params": {"targets": [gob.id]}})
	gob = e.C(gob.id)
	rog = e.C(rid)
	check(gob.get("effects", []).any(func(x): return x.get("tag", "") == "helped" and str(x.get("src", "")) == rid), "the rogue's player Helps from 25 ft as a bonus action")
	check(int(rog.turn.bonus) == 0 and int(rog.turn.action) == 1, "the bonus action is spent, the action kept")
	check(Session.state.get("log", []).any(func(l): return str(l).contains("Master of Tactics")), "the log names Master of Tactics")
	check(e.attack_advantage(e.C(pid), gob, true, melee_atk(e.C(pid))) == 1, "the paladin's attack has advantage")
	Session.players.erase(2)

# ---------------------------------------------------------------- Insightful Manipulator

func _manipulator() -> void:
	print("== Insightful Manipulator (XGtE 46)")
	eng = PF.engine()
	var rog := PF.add_pc(eng, PF.sheet("rogue", 9), Vector2i(2, 5))
	var npc := PF.add_mon(eng, "commoner", Vector2i(6, 5), "neutral") if not Data.monster("commoner").is_empty() else dummy("goblin", Vector2i(6, 5))
	var a: Dictionary = action(rog, "insightful_manipulator")
	check(not a.is_empty() and bool(a.enabled), "a 9th-level Mastermind can size up a creature out of a fight")
	var traits: Array = a.get("choices", []).map(func(r): return str(r[0]))
	check(traits == ["int", "wis", "cha", "levels"], "the choices are Intelligence, Wisdom, Charisma and class levels")
	var t0: int = int(eng.s.get("clock", 0))
	PF.clear_log(eng)
	check(eng.execute(rog.id, "insightful_manipulator", {"targets": [npc.id], "opts": {"trait1": "int", "trait2": "levels"}}), "used on a commoner")
	var lg := PF.log_text(eng)
	var mine_int: int = int(rog.scores.int)
	var their_int: int = int(npc.scores.get("int", 10))
	var word: String = "equal to" if mine_int == their_int else ("superior to" if their_int > mine_int else "inferior to")
	check(lg.contains("Intelligence score: " + word + " yours"), "Intelligence compared (%d against the rogue's %d): %s" % [their_int, mine_int, word])
	check(lg.contains("Class levels: inferior to yours"), "class levels compared (none against nine)")
	check(not lg.contains("Wisdom") and not lg.contains("Charisma"), "only the two traits picked")
	check(int(eng.s.get("clock", 0)) == t0 + 10, "it takes a minute")
	check(not action(PF.add_pc(eng, PF.sheet("rogue", 8), Vector2i(2, 9)), "insightful_manipulator").size() > 0, "not before 9th level")
	PF.fight(eng, rog)
	check(not usable(rog, "insightful_manipulator"), "not in a fight")

# ---------------------------------------------------------------- Misdirection

func _misdirection() -> void:
	print("== Misdirection (XGtE 46)")
	PF.all_dice(10)
	# An archer shoots at the rogue past a goblin standing beside it: the goblin gives half cover.
	eng = PF.engine()
	var rog := PF.add_pc(eng, PF.sheet("rogue", 13), Vector2i(8, 5))
	var archer := dummy("goblin", Vector2i(2, 5))
	var shield := dummy("goblin", Vector2i(7, 5))
	PF.fight(eng, archer)
	rog.turn.reaction = true
	check(eng.creature_cover(archer, rog, shield) == 2, "the goblin between them gives the rogue half cover")
	var res: Dictionary = eng.roll_attack(archer, rog, ranged_atk(archer), {"melee": false})
	check(str(res.get("target", {}).get("id", "")) == str(shield.id), "Misdirection: the attack targets the goblin instead")
	check(not eng.can_react(rog), "it costs the rogue's reaction")
	res = eng.roll_attack(archer, rog, ranged_atk(archer), {"melee": false})
	check(str(res.get("target", {}).get("id", "")) == str(rog.id), "with the reaction spent, the next attack stays on the rogue")
	# Nothing in the way: no Misdirection.
	eng = PF.engine()
	rog = PF.add_pc(eng, PF.sheet("rogue", 13), Vector2i(8, 5))
	archer = dummy("goblin", Vector2i(2, 5))
	var beside := dummy("goblin", Vector2i(8, 6))
	PF.fight(eng, archer)
	rog.turn.reaction = true
	check(eng.creature_cover(archer, rog, beside) == 0, "a goblin beside the rogue but off the line gives no cover")
	res = eng.roll_attack(archer, rog, ranged_atk(archer), {"melee": false})
	check(str(res.get("target", {}).get("id", "")) == str(rog.id) and eng.can_react(rog), "so the attack stays on the rogue, reaction unspent")
	# A creature giving cover but more than 5 ft from the rogue doesn't count.
	eng = PF.engine()
	rog = PF.add_pc(eng, PF.sheet("rogue", 13), Vector2i(9, 5))
	archer = dummy("goblin", Vector2i(2, 5))
	var mid := dummy("goblin", Vector2i(6, 5))
	PF.fight(eng, archer)
	rog.turn.reaction = true
	check(eng.creature_cover(archer, rog, mid) > 0, "a goblin 15 ft in front gives cover")
	res = eng.roll_attack(archer, rog, ranged_atk(archer), {"melee": false})
	check(str(res.get("target", {}).get("id", "")) == str(rog.id), "but it isn't within 5 ft of the rogue: no Misdirection")
	# An ally in the way: an automatic rogue doesn't turn the attack on a friend; a player is asked.
	eng = PF.engine()
	rog = PF.add_pc(eng, PF.sheet("rogue", 13), Vector2i(8, 5))
	var pal := PF.add_pc(eng, PF.sheet("paladin", 13), Vector2i(7, 5))
	archer = dummy("goblin", Vector2i(2, 5))
	PF.fight(eng, archer)
	rog.turn.reaction = true
	res = eng.roll_attack(archer, rog, ranged_atk(archer), {"melee": false})
	check(str(res.get("target", {}).get("id", "")) == str(rog.id), "automatic: no Misdirection onto an ally")
	eng.fix_ask = true
	eng.fix_answers = [true]
	eng.fix_n = 0
	rog.turn.reaction = true
	res = eng.roll_attack(archer, rog, ranged_atk(archer), {"melee": false})
	check(str(res.get("target", {}).get("id", "")) == str(pal.id), "asked and answered yes, the attack goes to the paladin")
	eng.fix_answers = [false]
	eng.fix_n = 0
	rog.turn.reaction = true
	res = eng.roll_attack(archer, rog, ranged_atk(archer), {"melee": false})
	check(str(res.get("target", {}).get("id", "")) == str(rog.id) and eng.can_react(rog), "answered no, it stays and the reaction is kept")
	eng.fix_ask = false
	# Before 13th level there is no Misdirection.
	eng = PF.engine()
	rog = PF.add_pc(eng, PF.sheet("rogue", 12), Vector2i(8, 5))
	archer = dummy("goblin", Vector2i(2, 5))
	shield = dummy("goblin", Vector2i(7, 5))
	PF.fight(eng, archer)
	rog.turn.reaction = true
	res = eng.roll_attack(archer, rog, ranged_atk(archer), {"melee": false})
	check(str(res.get("target", {}).get("id", "")) == str(rog.id), "a 12th-level Mastermind has no Misdirection yet")
	PF.real_dice()

# ---------------------------------------------------------------- Soul of Deceit

func _soul_of_deceit() -> void:
	print("== Soul of Deceit (XGtE 46)")
	eng = PF.engine()
	var rog := PF.add_pc(eng, PF.sheet("rogue", 17), Vector2i(4, 5))
	var low := PF.add_pc(eng, PF.sheet("rogue", 16), Vector2i(4, 9))
	var caster := dummy("goblin", Vector2i(8, 5))
	PF.clear_log(eng)
	eng.RR.ward(eng, caster, Data.spell("detect_thoughts"), {}, 2, [])
	var lg := PF.log_text(eng)
	check(lg.contains("Soul of Deceit") and lg.contains(str(rog.name)), "Detect Thoughts: the 17th-level Mastermind's mind stays closed")
	check(lg.count("Soul of Deceit") == 1, "only the 17th-level rogue, not the 16th-level one")
	PF.clear_log(eng)
	eng.RR.ward(eng, caster, Data.spell("zone_of_truth"), {}, 2, [])
	check(PF.log_text(eng).contains("can't compel them to tell the truth"), "Zone of Truth: can't compel the truth")
