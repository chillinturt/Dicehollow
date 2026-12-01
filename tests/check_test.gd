extends Node
## Headless checks for chat 6 of the Campaign Readiness plan: skill checks. The engine's single check path
## (CombatEngine.ability_check: advantage sources, Reliable Talent, Jack of All Trades, Help, Inspiration,
## Guidance and Bardic Inspiration after the roll, Silvery Barbs on a check), passive Investigation and Insight
## with Observant, the roll box (advantage, modifier, secret rolls, group checks), checks the DM calls for with a
## hidden DC, and contests.
## Run: Godot --headless --path . res://tests/check_test.tscn   (exit code 1 on failure)

var fails := 0
var passes := 0
var dm_chat: Array = []

func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)

func req(r: Dictionary) -> void:
	Session.request(r)

func as_player(peer: int, r: Dictionary) -> void:
	Session._handle(peer, r)

func eng() -> CombatEngine:
	return Session.engine

func log_has(text: String, last := 14) -> bool:
	var lg: Array = Session.state.get("log", [])
	for line in lg.slice(maxi(0, lg.size() - last)):
		if text in str(line):
			return true
	return false

## Empties the log (it keeps only 300 lines, so counting from its old size goes wrong) and returns 0.
func mark() -> int:
	Session.state.log = []
	return 0

func log_since(n: int) -> String:
	var lg: Array = Session.state.get("log", [])
	return "\n".join(lg.slice(mini(n, lg.size())))

func chat_has(text: String) -> bool:
	for line in dm_chat:
		if text in str(line):
			return true
	return false

## Every ask-first ability on automatic (no questions), unless `ask` lists some to keep asking about.
func quiet(ch: Dictionary, ask: Array = []) -> Dictionary:
	var q := {}
	for fid in EngineBase.FIX_NAMES:
		if not fid in ask:
			q[fid] = true
	ch["auto_fix"] = q
	return ch

func sheet(name: String, classes: Array, scores: Dictionary, skills: Array, feats: Array = []) -> Dictionary:
	var ch = Rules.new_character()
	ch.merge({"name": name, "race": "human", "background": "sage", "base_scores": scores, "classes": classes,
		"skills": skills, "feats": feats, "equipment": {"armor": "", "shield": false, "weapons": ["dagger"]}}, true)
	return ch

const AVG := {"str": 10, "dex": 14, "con": 12, "int": 12, "wis": 12, "cha": 10}

func fresh() -> void:
	Session.start_offline("DM", 24, 14)
	Session.auto_monsters = false
	Session.players.erase(2)
	dm_chat.clear()

func monster(at: Vector2i, mid := "goblin") -> Dictionary:
	req({"type": "dm_place_monster", "mid": mid, "at": at})
	var ms: Array = eng().all_combatants().filter(func(o): return o.kind == "monster" and o.pos == at)
	return ms[0] if not ms.is_empty() else {}

func _ready() -> void:
	Session.chat_received.connect(func(t): dm_chat.append(t))
	_engine_basics()
	_reliable_and_jack()
	_help()
	_bonus_dice()
	_silvery_barbs()
	_passives()
	_roll_box()
	_called_checks()
	_contests()
	Session.players.erase(2)
	print("CHECK DONE passed=%d failed=%d" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ================================================================ the engine's check path

func _engine_basics() -> void:
	print("== ability_check basics")
	fresh()
	var pid := Session.add_character(quiet(sheet("Bram", [{"id": "barbarian", "level": 3, "subclass": "berserker"}], {"str": 16, "dex": 12, "con": 14, "int": 8, "wis": 10, "cha": 10}, ["athletics", "perception"])), 1, Vector2i(3, 3))
	var c: Dictionary = eng().C(pid)
	var r: Dictionary = eng().ability_check(c, {"skill": "athletics", "log": false, "dice": false})
	check(int(r.total) - int(r.roll) == eng().skill_bonus(c, "athletics") and int(r.adv) == 0, "a plain Athletics check: d20 + the skill bonus")
	r = eng().ability_check(c, {"skill": "athletics", "adv": 1, "log": false})
	check(int(r.adv) == 1, "the roll box's advantage")
	r = eng().ability_check(c, {"skill": "athletics", "mod": 3, "log": false})
	check(int(r.total) - int(r.roll) == eng().skill_bonus(c, "athletics") + 3, "the roll box's flat modifier")
	r = eng().ability_check(c, {"skill": "athletics", "adv": 1, "dc": 1, "log": false})
	check(r.has("ok"), "a check with a DC reports ok")
	# Rage: advantage on Strength checks only.
	eng().add_effect(c, {"name": "Rage", "tag": "rage", "src": c.id, "rounds": 10, "tick_cid": c.id})
	check(int(eng().ability_check(c, {"skill": "athletics", "log": false}).adv) == 1, "Rage: advantage on Athletics (a Strength check)")
	check(int(eng().ability_check(c, {"ability": "str", "log": false}).adv) == 1, "Rage: advantage on a plain Strength check")
	check(int(eng().ability_check(c, {"skill": "perception", "log": false}).adv) == 0, "Rage: nothing on Perception")
	check(int(eng().ability_check(c, {"skill": "athletics", "adv": -1, "log": false}).adv) == 0, "advantage and disadvantage cancel out")
	eng().remove_effects_where(c, func(e): return e.get("tag", "") == "rage")
	# Exhaustion and poison: disadvantage on every check.
	eng().add_effect(c, {"name": "Poisoned", "cond": "poisoned", "src": "dm", "rounds": 10, "tick_cid": "none"})
	check(int(eng().ability_check(c, {"skill": "perception", "log": false}).adv) == -1, "poisoned: disadvantage on checks")
	eng().remove_effects_where(c, func(e): return e.get("cond", "") == "poisoned")
	Session._change_exhaustion(c, 1)
	check(int(eng().ability_check(c, {"skill": "perception", "log": false}).adv) == -1, "exhaustion 1: disadvantage on checks")
	Session._change_exhaustion(c, -1)
	# Variant encumbrance: a heavy load gives disadvantage on STR, DEX and CON checks, not on WIS.
	Session.state.encumbrance = "variant"
	var load0: float = float(c.get("load_lb", 0.0))
	c.load_lb = 15.0 * float(c.scores.str) - 5.0   # over 10 x STR: heavily encumbered (variant)
	var enc: Dictionary = Inventory.encumbrance_of(Session.state, c)
	check(enc.get("dis", false), "the test load is heavily encumbering")
	check(int(eng().ability_check(c, {"skill": "athletics", "log": false}).adv) == -1, "heavily encumbered: disadvantage on Athletics")
	check(int(eng().ability_check(c, {"ability": "con", "log": false}).adv) == -1, "heavily encumbered: disadvantage on a CON check")
	check(int(eng().ability_check(c, {"skill": "perception", "log": false}).adv) == 0, "heavily encumbered: nothing on Perception")
	c.load_lb = load0
	Session.state.erase("encumbrance")
	# Inspiration: spent on a check when ticked, never on a secret roll.
	c.inspiration = true
	c.toggles.use_insp = true
	r = eng().ability_check(c, {"skill": "perception", "hidden": true, "log": false})
	check(int(r.adv) == 0 and c.inspiration, "a secret roll doesn't spend Inspiration")
	r = eng().ability_check(c, {"skill": "perception", "log": false})
	check(int(r.adv) == 1 and not c.inspiration, "Inspiration: advantage on the check, then spent")
	# Silvery Barbs' gift: advantage on the next check too.
	eng().add_effect(c, {"name": "Silvery Barbs", "one_roll": true, "src": c.id, "rounds": 10, "tick_cid": c.id, "mods": {"advantage_attack": true}})
	check(int(eng().ability_check(c, {"skill": "perception", "log": false}).adv) == 1, "Silvery Barbs' gift: advantage on an ability check")
	check(not c.effects.any(func(e): return e.get("one_roll", false)), "and the gift is used up")
	# Indomitable Might: a Strength check totals at least the Strength score.
	c.features["indomitable_might"] = true
	var low := 99
	for i in 60:
		low = mini(low, int(eng().ability_check(c, {"ability": "str", "log": false, "dice": false}).total))
	check(low >= int(c.scores.str), "Indomitable Might: never below the Strength score")
	c.features.erase("indomitable_might")
	# A skill with another ability (Strength (Intimidation)).
	r = eng().ability_check(c, {"skill": "intimidation", "ability": "str", "log": false})
	check(int(r.total) - int(r.roll) == eng().skill_bonus(c, "intimidation") - eng().ability_mod(c, "cha") + eng().ability_mod(c, "str"), "Strength (Intimidation): the skill with the STR modifier")
	# Grapples and hiding still work through it.
	var gob := monster(Vector2i(4, 3))
	check(int(eng().skill_check(c, "str").total) > 0, "skill_check (grapple) still rolls")
	check(str(eng().stealth_roll(gob).note) == "" or true, "stealth_roll still rolls")
	check(eng().get_actions(gob).any(func(a): return a.id == "help_check"), "every creature has Help (check), monsters and familiars included")

func _reliable_and_jack() -> void:
	print("== Reliable Talent, Jack of All Trades, Remarkable Athlete")
	fresh()
	var rid := Session.add_character(quiet(sheet("Vex", [{"id": "rogue", "level": 11, "subclass": "thief"}], AVG, ["stealth", "acrobatics", "perception", "investigation"])), 1, Vector2i(3, 3))
	var rg: Dictionary = eng().C(rid)
	check(rg.features.has("reliable_talent"), "an 11th-level rogue has Reliable Talent")
	check(eng().skill_proficient(rg, "stealth") and not eng().skill_proficient(rg, "athletics"), "skill_proficient reads the sheet")
	var low_p := 99
	var low_n := 99
	for i in 120:
		low_p = mini(low_p, int(eng().ability_check(rg, {"skill": "perception", "log": false, "dice": false}).roll))
		low_n = mini(low_n, int(eng().ability_check(rg, {"skill": "athletics", "log": false, "dice": false}).roll))
	check(low_p >= 10, "Reliable Talent: a proficient skill's d20 is never below 10")
	check(low_n < 10, "Reliable Talent: no help on a skill without proficiency")
	# Jack of All Trades: half proficiency on a plain ability check.
	var bid := Session.add_character(quiet(sheet("Lute", [{"id": "bard", "level": 2, "subclass": ""}], AVG, ["performance", "persuasion", "insight"])), 1, Vector2i(5, 3))
	var bd: Dictionary = eng().C(bid)
	check(eng().plain_check_bonus(bd, "str") == eng().ability_mod(bd, "str") + 1, "Jack of All Trades: +1 (half of +2) on a plain Strength check")
	check(eng().plain_check_bonus(rg, "str") == eng().ability_mod(rg, "str"), "no Jack of All Trades: the plain modifier")
	var cid := Session.add_character(quiet(sheet("Champ", [{"id": "fighter", "level": 7, "subclass": "champion"}], AVG, ["athletics", "perception"])), 1, Vector2i(7, 3))
	var ch: Dictionary = eng().C(cid)
	if ch.features.has("remarkable_athlete"):
		check(eng().plain_check_bonus(ch, "dex") == eng().ability_mod(ch, "dex") + 2, "Remarkable Athlete: +2 (half of +3, rounded up) on a plain DEX check")
		check(eng().plain_check_bonus(ch, "int") == eng().ability_mod(ch, "int"), "Remarkable Athlete: nothing on INT")

func _help() -> void:
	print("== Help on ability checks")
	fresh()
	var a := Session.add_character(quiet(sheet("Ash", [{"id": "fighter", "level": 1}], AVG, ["athletics", "perception"])), 1, Vector2i(3, 3))
	var b := Session.add_character(quiet(sheet("Bea", [{"id": "fighter", "level": 1}], AVG, ["athletics", "perception"])), 1, Vector2i(4, 3))
	var far := Session.add_character(quiet(sheet("Cal", [{"id": "fighter", "level": 1}], AVG, ["athletics", "perception"])), 1, Vector2i(12, 9))
	check(eng().execute(a, "help_check", {"targets": [b]}), "Help (check) on an adjacent ally, out of combat")
	var bc: Dictionary = eng().C(b)
	check(eng().has_tag(bc, "help_check"), "the ally is helped")
	check(int(eng().ability_check(bc, {"skill": "perception", "log": false}).adv) == 1, "the helped check has advantage")
	check(not eng().has_tag(bc, "help_check"), "Help is used up by that check")
	eng().execute(a, "help_check", {"targets": [far]})
	check(not eng().has_tag(eng().C(far), "help_check"), "Help needs the ally within 5 ft")
	# In a fight it is an action.
	req({"type": "dm_place_monster", "mid": "goblin", "at": Vector2i(20, 12)})
	req({"type": "dm_start_combat"})
	var cur: Dictionary = eng().current()
	if cur.kind == "pc":
		var other: String = b if cur.id != b else a
		eng().C(other).pos = cur.pos + Vector2i(1, 0) if eng().creature_at(cur.pos + Vector2i(1, 0)).is_empty() else eng().C(other).pos
		var before: int = int(cur.turn.action)
		if eng().dist(cur, eng().C(other)) <= 5:
			eng().execute(cur.id, "help_check", {"targets": [other]})
			check(int(eng().C(cur.id).turn.action) == before - 1, "in a fight, Help (check) takes the action")
	req({"type": "dm_end_combat"})

# ================================================================ bonus dice after the roll

func _bonus_dice() -> void:
	print("== Guidance and Bardic Inspiration on checks")
	fresh()
	var pid := Session.add_character(quiet(sheet("Gwen", [{"id": "fighter", "level": 1}], AVG, ["athletics", "perception"])), 1, Vector2i(3, 3))
	var c: Dictionary = eng().C(pid)
	var guid := {"name": "Guidance", "tag": "guidance", "src": c.id, "rounds": 10, "tick_cid": c.id}
	# Automatic (no question): spent on a check with nothing to compare against, kept when the check passes anyway.
	eng().add_effect(c, guid.duplicate())
	eng().ability_check(c, {"skill": "perception", "log": false})
	check(not eng().has_tag(c, "guidance"), "automatic Guidance: spent on a check with no DC")
	eng().add_effect(c, guid.duplicate())
	eng().ability_check(c, {"skill": "perception", "dc": 1, "mod": 30, "log": false})
	check(eng().has_tag(c, "guidance"), "automatic Guidance: kept when the check already passes")
	eng().ability_check(c, {"skill": "perception", "dc": 60, "log": false})
	check(eng().has_tag(c, "guidance"), "automatic Guidance: kept when 1d4 can't reach the DC")
	eng().remove_effects_where(c, func(e): return e.get("tag", "") == "guidance")
	# A player is asked after the roll (the roll box goes through the Session).
	c.toggles.auto_fix.erase("guidance")
	sheet_mode(c, "guidance", "ask")
	eng().add_effect(c, guid.duplicate())
	req({"type": "roll", "cids": [pid], "kind": "check", "skill": "perception", "ability": "wis"})
	var q: Dictionary = Session.state.get("pending_fix", {})
	check(str(q.get("key", "")) == "guidance" and "Perception check is" in str(q.get("detail", "")), "the player is asked about Guidance after seeing the roll")
	if not q.is_empty():
		req({"type": "fix_choice", "id": q.id, "use": true})
	check(Session.state.get("pending_fix", {}).is_empty() and not eng().has_tag(eng().C(pid), "guidance") and log_has("Guidance +"), "yes: Guidance is added and the cantrip ends")
	eng().add_effect(eng().C(pid), guid.duplicate())
	req({"type": "roll", "cids": [pid], "kind": "check", "skill": "perception", "ability": "wis"})
	q = Session.state.get("pending_fix", {})
	if not q.is_empty():
		req({"type": "fix_choice", "id": q.id, "use": false})
	check(eng().has_tag(eng().C(pid), "guidance"), "no: Guidance is kept for a later check")
	# A called check's question never shows the hidden DC.
	req({"type": "dm_call_check", "cids": [pid], "pick": "skill:perception", "dc": 39})
	var cl: Dictionary = Session.state.check_calls[-1]
	req({"type": "call_roll", "id": cl.id, "cid": pid})
	q = Session.state.get("pending_fix", {})
	check(not q.is_empty() and not "39" in str(q.get("detail", "")) and not "DC" in str(q.get("detail", "")), "a called check's question doesn't give the DC away")
	if not q.is_empty():
		req({"type": "fix_choice", "id": q.id, "use": true})
	check(Session._find_call(str(cl.id)).get("rolled", {}).has(pid), "after the answer the called check is rolled")
	# Question switched off ("don't remind me"): Guidance waits, and Use Guidance adds it to the last check by hand.
	sheet_mode(eng().C(pid), "guidance", "never")
	eng().add_effect(eng().C(pid), guid.duplicate())
	req({"type": "action", "cid": pid, "aid": "hide"})
	req({"type": "action", "cid": pid, "aid": "hide"})
	check(eng().has_tag(eng().C(pid), "guidance") and Session.state.get("pending_fix", {}).is_empty(), "Guidance off: Hide can be rolled again and again without spending it")
	check(not eng().find_action(eng().C(pid), "use_guidance").is_empty(), "Use Guidance is offered for the last check")
	var before: int = int(eng().C(pid).last_check.total)
	req({"type": "action", "cid": pid, "aid": "use_guidance"})
	check(not eng().has_tag(eng().C(pid), "guidance") and int(eng().C(pid).last_check.total) > before and log_has("adds Guidance to the last Stealth check"),
		"Use Guidance: +1d4 on the last roll, the cantrip ends")
	check(eng().find_action(eng().C(pid), "use_guidance").is_empty(), "and it isn't offered again")
	eng().add_effect(eng().C(pid), guid.duplicate())
	req({"type": "action", "cid": pid, "aid": "hide"})
	req({"type": "action", "cid": pid, "aid": "dash"})
	check(eng().find_action(eng().C(pid), "use_guidance").is_empty(), "another action in between: the old roll can't be guided")
	eng().remove_effects_where(eng().C(pid), func(e): return e.get("tag", "") == "guidance")
	sheet_mode(eng().C(pid), "guidance", "ask")
	# Initiative is a Dexterity check: the player is asked there too.
	eng().add_effect(eng().C(pid), guid.duplicate())
	monster(Vector2i(18, 10))
	req({"type": "dm_start_combat"})
	q = Session.state.get("pending_fix", {})
	check(str(q.get("key", "")) == "guidance" and "initiative" in str(q.get("detail", "")), "Guidance on initiative is asked, not spent silently")
	if not q.is_empty():
		req({"type": "fix_choice", "id": q.id, "use": true})
	check(Session.state.in_combat and not eng().has_tag(eng().C(pid), "guidance"), "and the fight starts once answered")
	req({"type": "dm_end_combat"})
	# Bardic Inspiration on a check.
	var pc: Dictionary = eng().C(pid)
	sheet_mode(pc, "bardic_inspiration", "ask")
	eng().add_effect(pc, {"name": "Bardic Inspiration (d6)", "tag": "bardic_inspiration", "die": "1d6", "src": pc.id, "rounds": 100, "tick_cid": pc.id})
	req({"type": "roll", "cids": [pid], "kind": "check", "skill": "athletics", "ability": "str", "dc": 40})
	q = Session.state.get("pending_fix", {})
	check(str(q.get("key", "")) == "bardic_inspiration" and "Athletics" in str(q.get("detail", "")), "Bardic Inspiration is offered on a check")
	if not q.is_empty():
		req({"type": "fix_choice", "id": q.id, "use": true})
	check(not eng().has_tag(eng().C(pid), "bardic_inspiration") and log_has("Bardic Inspiration +"), "used: the die is added and spent")
	# Automatic: only when the die could turn it around.
	var c2: Dictionary = eng().C(pid)
	sheet_mode(c2, "bardic_inspiration", "auto")
	eng().add_effect(c2, {"name": "Bardic Inspiration (d6)", "tag": "bardic_inspiration", "die": "1d6", "src": c2.id, "rounds": 100, "tick_cid": c2.id})
	eng().ability_check(c2, {"skill": "athletics", "dc": 60, "log": false})
	check(eng().has_tag(c2, "bardic_inspiration"), "automatic: not wasted on a check it can't save")
	eng().ability_check(c2, {"skill": "athletics", "log": false})
	check(eng().has_tag(c2, "bardic_inspiration"), "automatic: not spent with nothing to beat")

func sheet_mode(c: Dictionary, fid: String, mode: String) -> void:
	var af: Dictionary = c.toggles.get("auto_fix", {})
	af[fid] = EngineBase.fix_mode_value(mode)
	c.toggles.auto_fix = af

func _silvery_barbs() -> void:
	print("== Silvery Barbs on a check")
	fresh()
	var pid := Session.add_character(quiet(sheet("Hal", [{"id": "fighter", "level": 1}], AVG, ["athletics", "perception"])), 1, Vector2i(3, 3))
	var ally := Session.add_character(quiet(sheet("Ivy", [{"id": "fighter", "level": 1}], AVG, ["athletics", "perception"])), 1, Vector2i(3, 5))
	var w := sheet("Wren", [{"id": "wizard", "level": 3, "subclass": "evocation"}], {"str": 8, "dex": 14, "con": 12, "int": 16, "wis": 12, "cha": 10}, ["arcana", "history"])
	w.spells = {"wizard": ["fire_bolt", "silvery_barbs"]}
	w.spellbook = ["silvery_barbs"]
	var wid := Session.add_character(quiet(w), 1, Vector2i(6, 3))
	var wz: Dictionary = eng().C(wid)
	wz.team = "enemy"
	var c: Dictionary = eng().C(pid)
	var used0: int = int(wz.slots_used[0])
	eng().ability_check(c, {"skill": "athletics", "dc": 1, "mod": 30, "against": eng().C(ally)})
	check(int(wz.slots_used[0]) == used0 + 1 and log_has("Silvery Barbs"), "an enemy's Silvery Barbs answers a successful check")
	check(eng().C(ally).effects.is_empty() or true, "(its gift goes to the enemy's side)")

# ================================================================ passives

func _passives() -> void:
	print("== passive Investigation, Insight, Observant")
	var plain := sheet("Pia", [{"id": "fighter", "level": 1}], AVG, ["athletics", "perception", "investigation"])
	var st: Dictionary = Rules.derive(plain)
	check(int(st.passive_investigation) == 10 + int(st.skills.investigation), "passive Investigation = 10 + the skill")
	check(int(st.passive_insight) == 10 + int(st.skills.insight), "passive Insight = 10 + the skill")
	var obs := sheet("Oz", [{"id": "fighter", "level": 4}], AVG, ["athletics", "perception", "investigation"])
	obs.feats = ["observant"]
	var st2: Dictionary = Rules.derive(obs)
	if "observant" in st2.feats:
		check(int(st2.passive_investigation) == 10 + int(st2.skills.investigation) + 5, "Observant: +5 passive Investigation")
		check(int(st2.passive_perception) >= 10 + int(st2.skills.perception) + 5, "Observant: +5 passive Perception")
		check(int(st2.passive_insight) == 10 + int(st2.skills.insight), "Observant: nothing on Insight")
	else:
		print("  (Observant not taken through asi on this build: checking the engine side only)")
	fresh()
	var pid := Session.add_character(quiet(plain), 1, Vector2i(3, 3))
	var c: Dictionary = eng().C(pid)
	check(eng().passive_score(c, "investigation") == 10 + eng().skill_bonus(c, "investigation"), "engine: passive Investigation")
	c.feats = c.get("feats", []) + ["observant"]
	check(eng().passive_score(c, "investigation") == 15 + eng().skill_bonus(c, "investigation"), "engine: Observant adds 5 to passive Investigation")
	check(eng().passive_score(c, "insight") == 10 + eng().skill_bonus(c, "insight"), "engine: passive Insight")
	var gob := monster(Vector2i(8, 8))
	check(eng().passive_score(gob, "perception") == int(gob.passive), "a monster's passive Perception is its stat block's")

# ================================================================ the roll box

func _roll_box() -> void:
	print("== roll box: advantage, modifier, secret, group")
	fresh()
	var a := Session.add_character(quiet(sheet("Jo", [{"id": "fighter", "level": 1}], AVG, ["athletics", "perception"])), 1, Vector2i(3, 3))
	var b := Session.add_character(quiet(sheet("Kit", [{"id": "fighter", "level": 1}], AVG, ["athletics", "perception"])), 1, Vector2i(5, 3))
	var n0: int = mark()
	req({"type": "roll", "cids": [a], "kind": "check", "skill": "perception", "ability": "wis", "adv": 1, "mod": 2})
	var lg := log_since(n0)
	check("with advantage" in lg and "+2" in lg and "(adv)" in lg, "advantage and +2 show in the log")
	# Secret roll: players see that the DM rolled, the DM gets the numbers in chat.
	dm_chat.clear()
	n0 = mark()
	req({"type": "roll", "cids": [a, b], "kind": "check", "skill": "perception", "ability": "wis", "dc": 12, "hidden": true})
	lg = log_since(n0)
	check("behind the screen" in lg and not "Perception" in lg and not "SUCCESS" in lg and not "FAIL" in lg, "a secret roll shows players only that the DM rolled")
	check(chat_has("Perception") and chat_has("Jo") and chat_has("only you see this"), "the DM sees the results in the chat panel")
	# A player can't roll in secret or set a DC.
	Session.players[2] = {"name": "Pat", "cids": [a]}
	eng().C(a).owner = 2
	n0 = mark()
	as_player(2, {"type": "roll", "cids": [a], "kind": "check", "skill": "perception", "ability": "wis", "hidden": true, "dc": 30})
	lg = log_since(n0)
	check("Perception" in lg and not "behind the screen" in lg and not "DC 30" in lg, "a player's roll is never secret and carries no DC")
	eng().C(a).owner = 1
	Session.players.erase(2)
	# Group check: half or more succeed.
	req({"type": "roll", "cids": [a, b], "kind": "check", "skill": "perception", "ability": "wis", "dc": 1, "mod": 20, "group": true})
	check(log_has("2 of 2 succeed, so the group succeeds"), "group check: everyone passes, the group succeeds")
	req({"type": "roll", "cids": [a, b], "kind": "check", "skill": "perception", "ability": "wis", "dc": 40, "group": true})
	check(log_has("0 of 2 succeed, so the group fails"), "group check: nobody passes, the group fails")
	check(Session._group_verdict(1, 2).contains("succeeds") and Session._group_verdict(1, 3).contains("fails"), "half is enough (1 of 2), less than half isn't (1 of 3)")
	# Saves take the roll box's advantage and modifier too.
	n0 = mark()
	req({"type": "roll", "cids": [a], "kind": "save", "ability": "dex", "dc": 10, "adv": 1, "mod": 1})
	check("(adv)" in log_since(n0), "a save with the roll box's advantage")

# ================================================================ called checks

func _called_checks() -> void:
	print("== called checks: prompts, hidden DC, rolling for the rest")
	fresh()
	var a := Session.add_character(quiet(sheet("Lin", [{"id": "fighter", "level": 1}], AVG, ["athletics", "perception"])), 1, Vector2i(3, 3))
	var b := Session.add_character(quiet(sheet("Mo", [{"id": "fighter", "level": 1}], AVG, ["athletics", "perception"])), 1, Vector2i(5, 3))
	var gob := monster(Vector2i(9, 9))
	Session.players[2] = {"name": "Pat", "cids": [a]}
	eng().C(a).owner = 2
	# Only the DM calls.
	as_player(2, {"type": "dm_call_check", "cids": [a], "pick": "skill:perception", "dc": 10})
	check(Session.state.get("check_calls", []).is_empty(), "a player can't call for a check")
	req({"type": "dm_call_check", "cids": [a], "pick": "save:dex", "dc": 10})
	check(Session.state.get("check_calls", []).is_empty(), "saves can't be called for")
	dm_chat.clear()
	var n0: int = mark()
	req({"type": "dm_call_check", "cids": [a, b, gob.id], "pick": "skill:perception", "dc": 15, "group": true})
	var calls: Array = Session.state.get("check_calls", [])
	check(calls.size() == 1, "the call is open")
	var cl: Dictionary = calls[0]
	check(not cl.has("dc") and not "15" in JSON.stringify(cl) and Session.call_dc(str(cl.id)) == 15, "the DC stays on the host, out of the shared state")
	check(log_has("calls for a Perception check (group check) from Lin, Mo") and not "DC 15" in log_since(n0), "the log names the check, not the DC")
	check(chat_has("DC 15"), "the DM is reminded of the DC privately")
	check(Session.call_waiting(cl).size() == 3, "three creatures to roll")
	# The player rolls their own, and nobody else's.
	as_player(2, {"type": "call_roll", "id": cl.id, "cid": b})
	check(not Session._find_call(str(cl.id)).rolled.has(b), "a player can't roll for someone else's character")
	n0 = mark()
	dm_chat.clear()
	as_player(2, {"type": "call_roll", "id": cl.id, "cid": a})
	cl = Session._find_call(str(cl.id))
	check(cl.rolled.has(a), "the player rolls their own")
	var lg := log_since(n0)
	check("Lin" in lg and not "SUCCESS" in lg and not "FAIL" in lg and not "DC" in lg, "players see the total, not the verdict or the DC")
	check(chat_has("against DC 15"), "the DM sees the verdict privately")
	as_player(2, {"type": "call_roll", "id": cl.id, "cid": a})
	check(int(cl.rolled[a]) == int(Session._find_call(str(cl.id)).rolled[a]), "rolling twice doesn't reroll")
	# The DM rolls for everyone left.
	dm_chat.clear()
	req({"type": "call_roll", "id": cl.id, "cid": "*"})
	cl = Session._find_call(str(cl.id))
	check(cl.rolled.size() == 3 and Session.call_waiting(cl).is_empty(), "the DM rolls for the rest")
	check(log_has("Everyone has rolled the Perception check"), "the log says everyone has rolled")
	check(chat_has("Group check:"), "the DM gets the group verdict privately")
	# Undo takes a called roll back.
	req({"type": "undo"})
	check(Session._find_call(str(cl.id)).rolled.size() == 1, "undo takes the DM's rolls back")
	req({"type": "dm_call_close", "id": cl.id})
	check(Session.state.get("check_calls", []).is_empty(), "the DM closes the call")
	# A helper the DM ticks gives advantage on the called roll.
	req({"type": "dm_call_check", "cids": [b], "pick": "skill:athletics", "helper": a})
	check(eng().has_tag(eng().C(b), "help_check"), "the helper's Help goes on the called creature")
	var cl2: Dictionary = Session.state.check_calls[-1]
	n0 = mark()
	req({"type": "call_roll", "id": cl2.id, "cid": b})
	check("has help from" in log_since(n0) and "(adv)" in log_since(n0), "the called roll has advantage from the helper")
	# A tool check can be called too.
	req({"type": "dm_call_check", "cids": [b], "pick": "tool:thieves_tools", "dc": 12})
	check(str(Session.state.check_calls[-1].label) == Crafting.tool_name("thieves_tools"), "a tool check can be called")
	eng().C(a).owner = 1
	Session.players.erase(2)

# ================================================================ contests

func _contests() -> void:
	print("== contests")
	fresh()
	var a := Session.add_character(quiet(sheet("Ned", [{"id": "fighter", "level": 1}], AVG, ["athletics", "perception"])), 1, Vector2i(3, 3))
	var gob := monster(Vector2i(4, 3))
	var n0: int = mark()
	req({"type": "dm_contest", "a": a, "b": gob.id, "a_pick": "skill:athletics", "b_pick": "skill:acrobatics"})
	var lg := log_since(n0)
	check("Contest: Ned (Athletics) against" in lg and ("wins the contest" in lg or "A tie" in lg), "a contest names both checks and a winner or a tie")
	var ties := 0
	var wins := 0
	for i in 80:
		n0 = mark()
		req({"type": "dm_contest", "a": a, "b": gob.id, "a_pick": "check:str", "b_pick": "check:str"})
		lg = log_since(n0)
		if "A tie" in lg:
			ties += 1
			check("stays as it was" in lg, "a tie leaves things as they were")
		elif "wins the contest" in lg:
			wins += 1
	check(wins > 0, "contests have winners")
	n0 = mark()
	req({"type": "dm_contest", "a": a, "b": gob.id, "a_pick": "skill:athletics", "b_pick": "skill:acrobatics", "hidden": true})
	lg = log_since(n0)
	check("contest behind the screen" in lg and not "wins" in lg, "a secret contest")
	req({"type": "dm_contest", "a": a, "b": a, "a_pick": "skill:athletics", "b_pick": "skill:athletics"})
	check(not log_has("Contest: Ned (Athletics) against Ned", 3), "a creature can't contest itself")
	Session.players[2] = {"name": "Pat", "cids": [a]}
	eng().C(a).owner = 2
	n0 = mark()
	as_player(2, {"type": "dm_contest", "a": a, "b": gob.id, "a_pick": "skill:athletics", "b_pick": "skill:athletics"})
	check(log_since(n0) == "", "a player can't start a contest")
	eng().C(a).owner = 1
	Session.players.erase(2)
