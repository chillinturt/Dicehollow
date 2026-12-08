extends Node
## Headless checks for Guidance on initiative. Initiative is a Dexterity check, so Guidance cast before a
## fight can add its 1d4 to it. A player set to "ask" is asked after the roll, once the order is set, and the
## first turn waits for the answer. That works however the fight started: by the DM, or by itself in
## Adventure mode (a tick after the request, where the old ask-and-replay question was lost). A creature
## joining a fight under way is asked too.
## Run: Godot --headless --path . res://tests/init_guidance_test.tscn   (exit code 1 on failure)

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

func eng() -> CombatEngine:
	return Session.engine

const AVG := {"str": 10, "dex": 14, "con": 12, "int": 12, "wis": 12, "cha": 10}

func sheet(name: String) -> Dictionary:
	var ch = Rules.new_character()
	ch.merge({"name": name, "race": "human", "background": "sage", "base_scores": AVG, "classes": [{"id": "fighter", "level": 1}],
		"skills": ["athletics", "perception"], "feats": [], "equipment": {"armor": "", "shield": false, "weapons": ["dagger"]}}, true)
	# Every ask-first ability on automatic except Guidance.
	var q := {}
	for fid in EngineBase.FIX_NAMES:
		if fid != "guidance":
			q[fid] = true
	ch["auto_fix"] = q
	return ch

func fresh() -> String:
	Session.start_offline("DM", 24, 14)
	Session.auto_monsters = false
	Session.players.erase(2)
	var pid := Session.add_character(sheet("Gwen"), 1, Vector2i(3, 3))
	req({"type": "dm_place_monster", "mid": "goblin", "at": Vector2i(18, 10)})
	req({"type": "dm_place_monster", "mid": "goblin", "at": Vector2i(19, 10)})
	return pid

func guide(c: Dictionary) -> void:
	eng().add_effect(c, {"name": "Guidance", "tag": "guidance", "src": c.id, "rounds": 10, "tick_cid": c.id})

func set_mode(c: Dictionary, mode: String) -> void:
	var af: Dictionary = c.toggles.get("auto_fix", {})
	af["guidance"] = EngineBase.fix_mode_value(mode)
	c.toggles.auto_fix = af

func pending() -> Dictionary:
	return Session.state.get("pending_fix", {})

func sorted_ok() -> bool:
	var last := 1 << 30
	for id in Session.state.order:
		var o: Dictionary = eng().C(str(id))
		if o.get("kind", "") == "summon" and not o.get("own_init", false):
			continue
		if int(o.init) > last:
			return false
		last = int(o.init)
	return true

func _ready() -> void:
	_dm_start()
	_adventure_start()
	_never_and_auto()
	_join()
	print("INIT GUIDANCE DONE passed=%d failed=%d" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

func _dm_start() -> void:
	print("== the DM starts the fight")
	var pid := fresh()
	var c: Dictionary = eng().C(pid)
	guide(c)
	req({"type": "dm_start_combat"})
	var q := pending()
	check(Session.state.in_combat, "the fight is on")
	check(str(q.get("key", "")) == "guidance" and q.get("init", false) and "initiative" in str(q.get("detail", "")), "Gwen is asked about Guidance on her initiative")
	check(str(q.get("detail", "")).contains(str(int(c.init))), "the question shows the roll she got")
	check(Session.state.get("init_hold", false), "the first turn waits for the answer")
	var before: int = int(c.init)
	req({"type": "move", "cid": pid, "to": [4, 3]})
	check(c.pos == Vector2i(3, 3), "nothing else happens while the question is open")
	req({"type": "fix_choice", "id": q.get("id", ""), "use": true})
	check(pending().is_empty() and not Session.state.has("init_hold"), "answered: the question closes and the fight goes on")
	check(int(c.init) - before >= 1 and int(c.init) - before <= 4, "Guidance adds 1d4 to her initiative (%d -> %d)" % [before, int(c.init)])
	check(not eng().has_tag(c, "guidance"), "and the cantrip ends")
	check(sorted_ok() and Session.state.turn == 0, "the order is sorted again, from the top")

func _adventure_start() -> void:
	print("== a fight that starts by itself (Adventure-style tick)")
	var pid := fresh()
	var c: Dictionary = eng().C(pid)
	guide(c)
	# The same as Session._adventure_tick: start_combat runs after the request, then the broadcast finishes.
	eng().start_combat([], [])
	Session._broadcast([])
	var q := pending()
	check(str(q.get("key", "")) == "guidance" and q.get("init", false), "a fight started by itself still asks about Guidance on initiative")
	check(eng().has_tag(c, "guidance"), "nothing is spent before the answer")
	var before: int = int(c.init)
	req({"type": "fix_choice", "id": q.get("id", ""), "use": false})
	check(pending().is_empty() and not Session.state.has("init_hold"), "no: the fight goes on")
	check(int(c.init) == before and eng().has_tag(c, "guidance"), "no: initiative unchanged and Guidance kept for a later check")

func _never_and_auto() -> void:
	print("== stop asking, and automatic")
	var pid := fresh()
	var c: Dictionary = eng().C(pid)
	guide(c)
	req({"type": "dm_start_combat"})
	var q := pending()
	req({"type": "fix_choice", "id": q.get("id", ""), "use": false, "never": true})
	check(EngineBase.fix_mode(c, "guidance") == "never" and pending().is_empty(), "stop asking switches Guidance questions off")
	req({"type": "dm_end_combat"})
	set_mode(c, "auto")
	req({"type": "dm_start_combat"})
	check(pending().is_empty() and not eng().has_tag(c, "guidance"), "automatic: Guidance goes on initiative with no question")
	check(not Session.state.has("init_hold"), "and the first turn isn't held")

func _join() -> void:
	print("== joining a fight under way")
	var pid := fresh()
	var c: Dictionary = eng().C(pid)
	req({"type": "dm_start_combat"})
	check(pending().is_empty(), "no Guidance, no question")
	var cur_id: String = str(eng().current().id)
	var bid := Session.add_character(sheet("Bryn"), 1, Vector2i(5, 5))
	var b: Dictionary = eng().C(bid)
	if not bid in Session.state.order:
		guide(b)
		Session._join_initiative(b)
	else:
		# Added straight into the fight: give Guidance and ask as a joiner would be.
		guide(b)
		Session.state.init_offers = [bid]
	Session._broadcast([])
	var q := pending()
	check(str(q.get("key", "")) == "guidance" and str(q.get("cid", "")) == bid, "a joiner with Guidance is asked too")
	var before: int = int(b.init)
	req({"type": "fix_choice", "id": q.get("id", ""), "use": true})
	check(int(b.init) > before and not eng().has_tag(b, "guidance"), "yes: the joiner's initiative goes up")
	check(str(eng().current().id) == cur_id and sorted_ok(), "the creature whose turn it is keeps it")
