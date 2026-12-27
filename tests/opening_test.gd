extends Node
## Polish chat 4, the opening: a first adventure's intro (Adventure start "intro", Opening) played headless from
## start to finish: the road into town, the ring, the villager's job, the goblins in the old shed (scaled to the
## party), their bodies and the locked chest, the pay (level 2 for everyone), the level-up, and the end. Also
## Skip the intro, the hero screen's Skip box, and the battle screen's card and goal ring.
## Run: Godot --headless --path . res://tests/opening_test.tscn   (exit code 1 on failure)

const GAME := "zz opening_test (delete me)"
const MENU := preload("res://scripts/ui/main_menu.gd")
var errors := 0
var passes := 0

func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		errors += 1
		print("  FAIL ", what)

func _frames(n := 2) -> void:
	for i in n:
		await get_tree().process_frame

func eng() -> CombatEngine:
	return Session.engine

func st() -> Dictionary:
	return Session.state

func pcs() -> Array:
	return eng().all_combatants().filter(func(c): return c.kind == "pc")

func logged(text: String) -> bool:
	return st().log.any(func(l): return str(l).contains(text))

func _ready() -> void:
	Hints._seen_cache = {}
	CharacterStore.delete_campaign(GAME)
	_pieces()
	_play(4)
	_play(1)
	_skip()
	await _menu()
	await _screen()
	CharacterStore.delete_campaign(GAME)
	print("OPENING DONE passed=%d failed=%d" % [passes, errors])
	get_tree().quit(1 if errors > 0 else 0)

func _start(n: int) -> void:
	var party: Array = MENU.starter_party(CharacterStore.starters(), 0, "Hero").slice(0, n)
	CharacterStore.delete_campaign(GAME)
	MENU._start_adventure(GAME, party, Opening.KIND, "safe")
	Session.auto_monsters = false

# ---------------------------------------------------------------- the fixed pieces

func _pieces() -> void:
	print("== pieces")
	check(Opening.site(Opening.SHED_CK) == "shed" and Opening.site(Opening.ROAD_CK) == "road" and Opening.site(Vector2i(-2, 0)) == "road", "the road runs west into town; the shed has its own chunk")
	check(Opening.site(Opening.TOWN) == "" and Opening.site(Vector2i(5, 5)) == "", "nowhere else is part of it")
	check(Opening.goblins(1) == 2 and Opening.goblins(2) == 2 and Opening.goblins(3) == 3 and Opening.goblins(4) == 4 and Opening.goblins(6) == 4, "2 goblins for one or two heroes, one more per hero, at most 4")
	check(Opening.SHED.has_point(Opening.DOOR) and Opening.SHED.has_point(Opening.CHEST), "the door and chest are in the shed")
	var plan := Adventure.plan_start(Opening.KIND, 123, 40, 30)
	check(str(plan.kind) == Opening.KIND and Adventure._vec(plan.town) == Opening.TOWN, "plan_start knows the intro")
	var cs := Adventure.clean_start({"kind": "intro", "town": [1, 0], "step": "fight"})
	check(str(cs.get("kind", "")) == "intro" and str(cs.get("step", "")) == "fight", "a saved intro keeps its step")
	check(not Opening.KIND in Adventure.START_PICKS, "Random never picks the intro")

# ---------------------------------------------------------------- start to finish

func _play(n: int) -> void:
	print("== the opening, %d hero%s" % [n, "" if n == 1 else "es"])
	_start(n)
	var s := st()
	var stream: Dictionary = s.stream
	check(Adventure.start_kind(stream) == Opening.KIND and Opening.step(stream) == "move", "it starts on the first step")
	check(pcs().size() == n, "%d heroes" % n)
	check(str(s.name).begins_with("The road to "), "the map is the road to the town (%s)" % str(s.name))
	check(logged("The road to") and not logged("Towns have people to talk to"), "one opening line in the log, not the usual wall")
	check(eng().all_combatants().filter(func(c): return c.team == "enemy").is_empty(), "nothing hostile on the first map")
	# The villager, the ring, the shed and its chest.
	var vg := Quests.npc_by_nid(s, Opening.NID)
	check(not vg.is_empty() and str(vg.get("role", "")) == "villager", "the villager stands by the road")
	check(not vg.is_empty() and vg.pos == Opening.villager_cell(s), "where the opening says")
	check(Quests.npc_mark(s, vg) == "!", "with a ! over their head")
	var ring := Opening.ring_cell(stream)
	check(Opening.goal_cell(s) == ring and eng().cell(ring) == EngineBase.FLOOR, "the goal is the ring, on open road")
	check(Opening.step_text(s).contains("ring"), "the card says to walk to it")
	var door: Array = MapObjects.at(s, Opening.door_cell(stream)).filter(func(o): return MapObjects.is_door(o))
	check(door.size() == 1 and not door[0].get("open", false), "the shed has a real door, closed")
	var shed := Rect2i(Opening.door_cell(stream) - (Opening.DOOR - Opening.SHED.position), Opening.SHED.size)
	check(eng().cell(shed.position) == EngineBase.WALL and eng().cell(shed.position + Vector2i(1, 1)) == EngineBase.FLOOR, "walls round a floor")
	var chest: Array = MapObjects.at(s, Opening.chest_cell(stream)).filter(func(o): return str(o.k) == "chest")
	check(chest.size() == 1 and chest[0].get("locked", false) and int(chest[0].get("dc", 0)) == 10, "a locked chest in the shed (DC 10)")
	check(chest.size() == 1 and int(chest[0].loot.get("gp", 0)) > 0, "with coin in it")
	var hero: Dictionary = pcs()[0]
	# 1. Move: to the ring.
	Session.request({"type": "move", "cid": hero.id, "to": ring + Vector2i(-1, 0), "free": true})
	check(Opening.step(stream) == "talk", "reaching the ring: on to talking (%s)" % Opening.step(stream))
	check(logged(str(Opening.LOG.talk)), "the log says so")
	check(Opening.goal_cell(s) == vg.pos, "the goal is now the villager")
	# 2. Talk: the job.
	Session.request({"type": "npc_talk", "cid": hero.id, "npc": Opening.NID})
	var offs := Quests.offers(s, Opening.NID)
	check(offs.size() == 1, "the villager offers one job")
	if offs.is_empty():
		return
	var q: Dictionary = offs[0]
	var want := Opening.goblins(n)
	check(str(q.kind) == "intro" and Quests.goal_kind(q) == "kill" and q.target.mids == [["goblin", want]], "goblins to clear: %s" % str(q.target.mids))
	check(int(q.reward.xp) == 300 * n and int(q.reward.gp) == 20, "it pays 20 gp and 300 XP a hero (%s)" % Quests.reward_text(q))
	check(str(q.intro).contains("20 gp"), "the villager says what it pays")
	check(eng().all_combatants().filter(func(c): return c.team == "enemy").is_empty(), "no goblins until the job is taken")
	Session.request({"type": "quest_accept", "cid": hero.id, "qid": str(q.id), "npc": Opening.NID})
	check(Opening.step(stream) == "fight", "job taken: on to the fight")
	check(Opening.goal_cell(s) == Opening.door_cell(stream), "the goal is the shed door")
	var gobs: Array = eng().all_combatants().filter(func(c): return str(c.get("quest", "")) == str(q.id))
	check(gobs.size() == want, "%d goblins appear (%d)" % [want, gobs.size()])
	check(gobs.all(func(g): return shed.grow(-1).has_point(g.pos)), "inside the shed")
	check(not s.in_combat, "and the fight waits until they see you")
	check(Quests.npc_mark(s, vg) == "", "no ! while the job is under way")
	# 3. Fight: (the goblins fall).
	for g in gobs:
		g.hp = 0
		eng()._kill(g, "test")
	if s.in_combat:
		eng().end_combat()
	Session.request({"type": "set_ai", "cid": hero.id, "on": false})
	check(Quests.status_of(q) == "ready", "all down: the job is done")
	check(Opening.step(stream) == "loot", "on to the loot (%s)" % Opening.step(stream))
	check(Opening.goal_cell(s) == Opening.chest_cell(stream), "the goal is the chest")
	# 4. Loot: open the chest (its lock picked).
	if not chest.is_empty():
		chest[0].locked = false
		hero.pos = Opening.chest_cell(stream) + Vector2i(-1, 0)
		Session.request({"type": "use_object", "cid": hero.id, "aid": "obj_open", "at": Opening.chest_cell(stream), "walk": true, "window": true})
		check(chest[0].get("opened", false), "the chest opens")
	check(Opening.step(stream) == "home", "chest open: time to get paid (%s)" % Opening.step(stream))
	check(Quests.npc_mark(s, vg) == "?", "a ? over the villager")
	# 5. Home: hand it in. Everyone reaches level 2.
	Session.request({"type": "quest_turn_in", "cid": hero.id, "qid": str(q.id), "npc": Opening.NID})
	check(Quests.status_of(q) == "done", "handed in")
	check(Opening.step(stream) == "level", "on to levelling up (%s)" % Opening.step(stream))
	check(Opening.goal_cell(s).x < 0, "nothing on the map to point at now")
	check(pcs().all(func(c): return Progression.pending_levels(Session.sheets[c.id], "xp") >= 1), "every hero can reach level 2")
	check(logged("can level up!"), "the log says so")
	Session.request({"type": "npc_talk", "cid": hero.id, "npc": Opening.NID})
	check(Quests.offers(s, Opening.NID).is_empty() and Quests.npc_mark(s, vg) == "", "the villager has no more work, ever")
	# 6. Level: the first hero levels up; the opening ends.
	hero.level = 2
	Session.request({"type": "set_ai", "cid": hero.id, "on": false})
	check(Opening.step(stream) == "done" and not Opening.active(stream), "a hero at level 2: the intro is over")
	check(logged("The intro is over"), "the log says the land is yours")
	check(Opening.step_text(s) == "", "no more intro lines")
	Session.leave()

func _skip() -> void:
	print("== skip the intro")
	_start(2)
	var stream: Dictionary = st().stream
	Session._handle(2, {"type": "intro_skip"})
	check(Opening.active(stream), "a player who isn't the host can't skip it")
	Session.request({"type": "intro_skip"})
	check(Opening.step(stream) == "done" and Opening.goal_cell(st()).x < 0, "the host skips it: over, no goal")
	check(logged("The intro is over"), "the log says so")
	# The villager's job is still there to take: the world just carries on.
	var hero: Dictionary = pcs()[0]
	Session.request({"type": "npc_talk", "cid": hero.id, "npc": Opening.NID})
	check(Quests.offers(st(), Opening.NID).size() == 1, "the villager still has the job")
	Session.leave()
	# Nothing wanders near the start, but the wider world is as ever.
	var s2 := {"adv": true, "start": {"kind": "intro", "town": [1, 0]}, "seed": 9, "foes": 1.0}
	check(Opening.quiet_chunk(s2, Vector2i(0, 0)) and Opening.quiet_chunk(s2, Vector2i(-2, 1)) and not Opening.quiet_chunk(s2, Vector2i(5, 3)) and Opening.quiet_chunk(s2, Vector2i(1, -1)), "the chunks around the start are quiet")

# ---------------------------------------------------------------- the hero screen and the battle screen

func _menu() -> void:
	print("== hero screen")
	var m = load("res://scenes/main_menu.tscn").instantiate()
	add_child(m)
	await _frames()
	m._show_new_adventure()
	await _frames()
	var sk = m.right.find_child("SkipIntro", true, false)
	check((sk != null) == not Hints.intro_done(), "a Skip the intro box while the intro hasn't been played")
	m._show_options()
	await _frames()
	check(m.right.find_child("HintsAgain", true, false) != null, "Options: show the hints and the intro again")
	var t: Array = m.right.find_children("*", "CheckBox", true, false).map(func(c): return c.text)
	check(t.any(func(x): return str(x).begins_with("Roll results by the token")), "Options: the roll toast switch")
	m.queue_free()
	await _frames()

func _screen() -> void:
	print("== battle screen")
	_start(4)
	var b: Node = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await _frames(4)
	var s := st()
	check(b.hint_card != null and b.hint_card.visible and b.hint_now == "intro", "the intro card shows")
	check(b.hint_card != null and b.hint_lbl.text == Opening.step_text(s), "with the step's line")
	check(b.hint_card != null and b.hint_head.text == "Intro 1/6", "and which step it is (%s)" % (b.hint_head.text if b.hint_card != null else ""))
	check(b.hint_card != null and b.hint_skip.visible and not b.hint_got.visible, "Skip the intro, no Got it")
	var vp: Vector2 = b.ui.get_viewport_rect().size
	check(b.hint_card != null and Rect2(Vector2.ZERO, vp).encloses(b.hint_card.get_global_rect()), "the card is on screen")
	check(b.stage.goal_ring != null and b.stage.goal_ring.visible and b.stage.goal_ring.position == Vector2(Opening.ring_cell(s.stream)) * b.stage.CELL + Vector2(b.stage.CELL, b.stage.CELL) * 0.5, "a ring glows on the road")
	# A one-time hint takes the card, then the intro line comes back.
	b.hint_queue.append(["fight", {}])
	b._hint_dismiss()
	check(b.hint_now == "fight" and b.hint_got.visible and not b.hint_skip.visible, "a hint takes the card, with Got it")
	b._hint_dismiss()
	check(b.hint_now == "intro", "Got it: back to the intro line")
	# The first turn: arrows on an attack and on End Turn.
	var hero: Dictionary = pcs()[0]
	var spot := Vector2i(-1, -1)
	for r in range(2, 6):
		for d in [Vector2i(r, 0), Vector2i(-r, 0), Vector2i(0, r), Vector2i(0, -r), Vector2i(r, r)]:
			var q: Vector2i = hero.pos + d
			if spot.x < 0 and eng().in_bounds(q) and eng().cell(q) == EngineBase.FLOOR and eng().creature_at(q).is_empty() and MapObjects.at(s, q).is_empty():
				spot = q
	Session.add_monster("goblin", spot)
	if not s.in_combat:
		Session.request({"type": "dm_start_combat"})
	await _frames(3)
	for i in 8:
		if str(eng().current().get("kind", "")) == "pc":
			break
		Session.request({"type": "dm_next_turn"})
	await _frames(2)
	check(s.in_combat and str(eng().current().get("kind", "")) == "pc", "a fight, on a hero's turn")
	b.control_cid = str(eng().current().get("id", hero.id))
	b._hint_arrows = true
	b._refresh_hotbar()
	check(b.end_btn.text.contains("◀"), "End Turn has an arrow")
	check(b.hotbar.find_child("ArrowedAttack", true, false) != null, "and so does an attack")
	b._hint_arrows = false
	b._refresh_hotbar()
	check(b.end_btn.text == "End Turn" and b.hotbar.find_child("ArrowedAttack", true, false) == null, "they go when the hint does")
	# The roll toast.
	var n0: int = b.stage.fx_root.get_children().filter(func(x): return x.name.begins_with("RollToast")).size()
	var big: bool = b._roll_toast({"t": "dice", "cid": hero.id, "tid": "", "label": "Longsword · AC 12", "dice": [{"s": 20, "v": 20}], "mod": 5, "total": 25, "result": "CRIT", "kind": "d20"})
	var n1: int = b.stage.fx_root.get_children().filter(func(x): return x.name.begins_with("RollToast")).size()
	check(n1 == n0 + 1 or not Hints.toast_on(), "a roll toast appears by the token")
	check(big or not Hints.toast_on(), "a natural 20 is a big moment")
	check(not b._roll_toast({"t": "dice", "cid": hero.id, "label": "Damage", "dice": [{"s": 8, "v": 5}], "mod": 3, "total": 8, "kind": "damage"}), "no toast for damage")
	eng().end_combat()
	# Skip the intro from the card.
	b._skip_intro()
	await _frames(3)
	check(not Opening.active(s.stream), "Skip the intro ends it")
	check(b.hint_now != "intro", "the intro card goes")
	check(b.stage.goal_ring == null or not b.stage.goal_ring.visible, "and the ring")
	b.queue_free()
	await _frames(1)
	Session.leave()
