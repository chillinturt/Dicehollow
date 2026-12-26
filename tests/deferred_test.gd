extends Node
## Headless checks for the items the nine Campaign Readiness chats left for later (2026-11-29): automatic cover
## from walls, Inspiration on death saves and initiative, the Stone of Good Luck on every check, passive scores
## with disadvantage, knocked-out monsters waking at a rest, traps set off by forced movement, flying and Slow Fall
## in a fall, Compelled Duel ending on an ally's harmful spell, Vicious Mockery, hidden traps kept off players'
## machines, real doors on generated maps, the shared ruler, Quill's and Tamsin's load, window titles that fit,
## scene notes going with their scene, restoring a saved game's backup, and token icons for steeds and familiars.
## Run: Godot --headless --path . res://tests/deferred_test.tscn   (exit code 1 on failure)

const MapViewScript := preload("res://scripts/ui/map_view.gd")

var fails := 0
var passes := 0
const GAME := "zz deferred_test (delete me)"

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

func mark() -> void:
	Session.state.log = []

func log_text() -> String:
	return "\n".join(Session.state.get("log", []).map(func(l): return str(l)))

func quiet(ch: Dictionary) -> Dictionary:
	var q := {}
	for fid in EngineBase.FIX_NAMES:
		q[fid] = true
	ch["auto_fix"] = q
	return ch

func sheet(name: String, classes: Array, scores := {"str": 10, "dex": 14, "con": 12, "int": 12, "wis": 12, "cha": 14}, extra := {}) -> Dictionary:
	var ch = Rules.new_character()
	ch.merge({"name": name, "race": "human", "background": "sage", "base_scores": scores, "classes": classes,
		"skills": ["perception", "athletics"], "equipment": {"armor": "", "shield": false, "weapons": ["dagger"]}}, true)
	ch.merge(extra, true)
	return quiet(ch)

func fresh() -> void:
	Session.start_offline("DM", 24, 14)
	Session.auto_monsters = false

func monster(at: Vector2i, mid := "goblin") -> Dictionary:
	req({"type": "dm_place_monster", "mid": mid, "at": at})
	var ms: Array = eng().all_combatants().filter(func(o): return o.kind == "monster" and o.pos == at)
	return ms[0] if not ms.is_empty() else {}

func _ready() -> void:
	_cover()
	_inspiration()
	_luckstone_and_passives()
	_knockout_wakes()
	_forced_traps()
	_falls()
	_duel_and_mockery()
	_hidden_objects()
	_generated_doors()
	await _ruler_and_titles()
	_premades_and_icons()
	_scene_notes()
	_backups()
	print("DEFERRED DONE passed=%d failed=%d" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

# ================================================================ automatic cover

func _cover() -> void:
	print("== cover from walls")
	fresh()
	var e := eng()
	var pid := Session.add_character(sheet("Archer", [{"id": "fighter", "level": 3, "subclass": ""}]), 1, Vector2i(3, 5))
	var a: Dictionary = e.C(pid)
	var gob := monster(Vector2i(8, 5))
	check(e.wall_cover(a, gob) == 0, "open ground: no cover")
	# A lone pillar halfway: the best corner still has two of the four lines cut.
	e.set_cell(Vector2i(6, 5), EngineBase.WALL)
	check(e.wall_cover(a, gob) == 2, "a pillar between them gives half cover")
	e.set_cell(Vector2i(6, 5), EngineBase.FLOOR)
	# A wall square right in front of the target: an attacker picks a corner that sees past it (half), a blast from
	# straight ahead has every line cut (three-quarters).
	e.set_cell(Vector2i(7, 5), EngineBase.WALL)
	check(e.wall_cover(a, gob) == 2, "a wall right in front: half cover against an attacker (best corner)")
	check(e.wall_cover_from(Vector2(3.5, 5.5), gob) == 5, "the same wall: three-quarters cover from a point straight ahead")
	# Next to each other: nothing between them.
	var gob2 := monster(Vector2i(4, 6))
	check(e.wall_cover(a, gob2) == 0, "adjacent creatures: no cover")
	# Walls that only touch at a corner leave a gap a line can pass through.
	check(EngineBase._seg_hits_cell(Vector2(0, 0), Vector2(2, 2), Vector2i(1, 0)) == false, "a line along a corner doesn't count as cut")
	check(EngineBase._seg_hits_cell(Vector2(0, 0.5), Vector2(3, 0.5), Vector2i(1, 0)), "a line through a square is cut")
	# The attack roll: AC goes up by the cover, and the log says why.
	mark()
	var atk: Dictionary = e.attacks_of(a)[0]
	var res: Dictionary = e.roll_attack(a, gob, atk, {"melee": false})
	check(int(res.ac) == e.eff_ac(gob) + 2, "an attack through half cover is against AC +2")
	check("(half cover)" in log_text(), "the attack's log line names the cover")
	# Hand-set three-quarters is better than the wall's half: only the best counts.
	gob.cover = 5
	res = e.roll_attack(a, gob, atk, {"melee": false})
	check(int(res.ac) == e.eff_ac(gob), "the DM's three-quarters cover beats the wall's half (no extra)")
	gob.erase("cover")
	# DEX saves against a blast: +5 from the wall makes a DC of bonus + 6 a sure pass.
	var dc: int = int(gob.save_bonus.dex) + 6
	var all_pass := true
	var some_fail := false
	for i in 40:
		if not e.saving_throw(gob, "dex", dc, a, {"spell": true, "cover_from": Vector2(3.5, 5.5)}):
			all_pass = false
		if not e.saving_throw(gob, "dex", dc, a, {"spell": true}):
			some_fail = true
	check(all_pass, "three-quarters cover: +5 on DEX saves against the blast")
	check(some_fail, "without the blast's origin there is no wall cover on the save")
	# The DM's switch.
	req({"type": "dm_auto_cover", "on": false})
	check(Session.state.auto_cover == false and e.wall_cover(a, gob) == 0, "Automatic cover off: walls give nothing")
	check(Session._game_state().get("auto_cover", true) == false, "the switch is saved with the game")
	req({"type": "dm_auto_cover", "on": true})
	check(e.wall_cover(a, gob) == 2, "and back on")

# ================================================================ Inspiration

func _inspiration() -> void:
	print("== Inspiration on death saves and initiative")
	fresh()
	var e := eng()
	var pid := Session.add_character(sheet("Dying", [{"id": "fighter", "level": 2, "subclass": ""}]), 1, Vector2i(3, 3))
	var c: Dictionary = e.C(pid)
	monster(Vector2i(9, 9))
	req({"type": "dm_start_combat"})
	c.hp = 0
	c.death = {"s": 0, "f": 0, "stable": false, "dead": false}
	c.inspiration = true
	var acts: Array = e.get_actions(c)
	check(acts.size() == 1 and acts[0].id == "tog:use_insp", "a dying character with Inspiration is offered only Use Inspiration")
	req({"type": "action", "cid": pid, "aid": "tog:use_insp"})
	check(c.get("toggles", {}).get("use_insp", false), "and can switch it on at 0 HP")
	mark()
	Dice.fix(20, 12)   # a natural 20 would put it back on its feet
	e._death_save(c)
	Dice.unrig()
	check(not c.inspiration and "spends Inspiration" in log_text() and "death save" in log_text(), "the death save spends it (advantage)")
	c.inspiration = false
	check(e.get_actions(c).is_empty(), "no Inspiration: nothing to do at 0 HP")
	# Initiative.
	fresh()
	e = eng()
	pid = Session.add_character(sheet("Quick", [{"id": "fighter", "level": 2, "subclass": ""}]), 1, Vector2i(3, 3))
	c = e.C(pid)
	monster(Vector2i(9, 9))
	c.inspiration = true
	c.toggles.use_insp = true
	mark()
	req({"type": "dm_start_combat"})
	check(not c.inspiration and "initiative roll" in log_text(), "Inspiration spent on the initiative roll")

# ================================================================ Stone of Good Luck, passive scores

func _luckstone_and_passives() -> void:
	print("== Stone of Good Luck, passives with disadvantage")
	fresh()
	var e := eng()
	var plain := sheet("Plain", [{"id": "rogue", "level": 1, "subclass": ""}])
	var lucky := sheet("Lucky", [{"id": "rogue", "level": 1, "subclass": ""}])
	Inventory.ensure(lucky)
	Inventory.add(lucky, "stone_of_good_luck", 1, {"att": true})
	var st0: Dictionary = Rules.derive(plain)
	var st1: Dictionary = Rules.derive(lucky)
	check(int(st1.check_item) == 1 and int(st0.get("check_item", 0)) == 0, "the stone shows as +1 to checks")
	check(int(st1.initiative) == int(st0.initiative) + 1, "the stone adds 1 to initiative (a DEX check)")
	var p0: Dictionary = e.C(Session.add_character(plain, 1, Vector2i(3, 3)))
	var p1: Dictionary = e.C(Session.add_character(lucky, 1, Vector2i(5, 3)))
	check(e.plain_check_bonus(p1, "str") == e.plain_check_bonus(p0, "str") + 1, "the stone adds 1 to a plain Strength check")
	check(Crafting.check_bonus(p1, "thieves_tools", "dex") == Crafting.check_bonus(p0, "thieves_tools", "dex") + 1, "and to a tool check")
	check(e.skill_bonus(p1, "athletics") == e.skill_bonus(p0, "athletics") + 1, "skills still get it once (from the sheet)")
	# Passive scores: -5 when the check would have disadvantage.
	var pp: int = e.passive_score(p0, "perception")
	var pi: int = e.passive_score(p0, "investigation")
	e.add_effect(p0, {"name": "Poisoned", "cond": "poisoned", "src": "dm", "rounds": 10, "tick_cid": "none"})
	check(e.passive_score(p0, "perception") == pp - 5 and e.passive_score(p0, "investigation") == pi - 5, "poisoned: -5 to passive scores")
	var gob := monster(Vector2i(9, 3))
	check(Lighting.passive_vs(e, p0, gob) <= pp - 5, "hiding is checked against the lowered passive Perception")
	e.remove_effects_where(p0, func(x): return x.get("cond", "") == "poisoned")
	check(e.passive_score(p0, "perception") == pp, "back to normal once the poison is gone")

# ================================================================ knocked out

func _knockout_wakes() -> void:
	print("== knocked-out monsters wake at a rest")
	fresh()
	var e := eng()
	var pid := Session.add_character(sheet("Brawler", [{"id": "fighter", "level": 2, "subclass": ""}]), 1, Vector2i(3, 3))
	var gob := monster(Vector2i(6, 3))
	e._knock_out(gob, e.C(pid))
	check(e.knocked_out(gob) and gob.hp == 0, "knocked out")
	e.long_rest()
	check(gob.hp == 1 and not e.knocked_out(gob), "after a long rest it has 1 hit point and is awake")
	var woke := 0
	for i in 40:
		e._knock_out(gob, e.C(pid))
		e.short_rest()
		if gob.hp >= 1 and not e.knocked_out(gob):
			woke += 1
		else:
			gob.hp = 0
	check(woke > 0 and woke < 40, "a short rest wakes it about one time in four (1d4 hours): %d of 40" % woke)

# ================================================================ forced movement onto traps

func _forced_traps() -> void:
	print("== forced movement sets off traps")
	fresh()
	var e := eng()
	var pid := Session.add_character(sheet("Shoved", [{"id": "fighter", "level": 2, "subclass": ""}]), 1, Vector2i(5, 5))
	var c: Dictionary = e.C(pid)
	var pit: Dictionary = MapObjects.place(e, MapObjects.make_trap("darts", Vector2i(6, 5)))
	mark()
	e.push_creature(c, Vector2(4.5, 5.5), 15)
	check(not pit.get("armed", true) and "sets off a trap" in log_text(), "pushed onto a trap: it goes off")
	check(c.pos == Vector2i(6, 5), "and the push stops on the trap")
	var pit2: Dictionary = MapObjects.place(e, MapObjects.make_trap("darts", Vector2i(8, 5)))
	e.pull_creature(c, Vector2(12.5, 5.5), 15)
	check(not pit2.get("armed", true) and c.pos == Vector2i(8, 5), "pulled across a trap: it goes off and the pull stops there")

# ================================================================ falling

func _falls() -> void:
	print("== flying and Slow Fall")
	fresh()
	var e := eng()
	var gob := monster(Vector2i(6, 6))
	gob.fly = 50
	var hp0: int = gob.hp
	mark()
	e.fall([gob.id], 40)
	check(gob.hp == hp0 and "flies clear" in log_text(), "a flier doesn't fall")
	e.add_effect(gob, {"name": "Prone", "cond": "prone", "src": gob.id, "rounds": 9, "tick_cid": "none"})
	e.fall([gob.id], 40)
	check(gob.hp < hp0 or gob.dead or "falls 40 ft" in log_text(), "a prone flier falls like anyone")
	var mid := Session.add_character(sheet("Monk", [{"id": "monk", "level": 4, "subclass": ""}], {"str": 10, "dex": 16, "con": 14, "int": 10, "wis": 14, "cha": 8}), 1, Vector2i(3, 3))
	var m: Dictionary = e.C(mid)
	check(m.features.has("slow_fall"), "a 4th-level monk has Slow Fall")
	m.hp = m.max_hp
	mark()
	e.fall([mid], 60)
	check("Slow Fall" in log_text() and m.max_hp - m.hp <= 36 - 20, "Slow Fall cuts 20 damage off a 60 ft fall")

# ================================================================ Compelled Duel, Vicious Mockery

func _duel_and_mockery() -> void:
	print("== Compelled Duel, Vicious Mockery")
	fresh()
	var e := eng()
	var pal: Dictionary = e.C(Session.add_character(sheet("Pal", [{"id": "paladin", "level": 2, "subclass": ""}]), 1, Vector2i(3, 3)))
	var wiz: Dictionary = e.C(Session.add_character(sheet("Wiz", [{"id": "wizard", "level": 3, "subclass": ""}], {"str": 8, "dex": 14, "con": 12, "int": 16, "wis": 12, "cha": 10},
		{"spells": {"wizard": ["hold_person"]}, "spellbook": ["hold_person"]}), 1, Vector2i(3, 5)))
	var gob := monster(Vector2i(6, 4))
	pal.conc = {"spell": "compelled_duel"}
	e.add_effect(gob, {"name": "Compelled Duel", "spell": "compelled_duel", "src": pal.id, "rounds": 10, "tick_cid": pal.id})
	check(e.duel_target(pal).get("id", "") == gob.id, "the duel is on")
	mark()
	e.execute(wiz.id, "sp:hold_person", {"targets": [gob.id]})
	check(e.duel_target(pal).is_empty() and "Compelled Duel ends" in log_text(), "an ally's harmful spell (no damage) ends the duel")
	var vm: Dictionary = Data.spell("vicious_mockery")
	check(not vm.is_empty() and "bard" in vm.classes and str(vm.combat.save) == "wis", "Vicious Mockery is in the spell list (bard, WIS save)")
	var bard: Dictionary = e.C(Session.add_character(sheet("Bard", [{"id": "bard", "level": 1, "subclass": ""}], {"str": 8, "dex": 14, "con": 12, "int": 10, "wis": 12, "cha": 16},
		{"spells": {"bard": ["vicious_mockery"]}}), 1, Vector2i(9, 9)))
	var gob2 := monster(Vector2i(12, 9))
	var mocked := false
	for i in 30:
		if not e.alive(gob2):
			break
		gob2.hp = gob2.max_hp
		e.execute(bard.id, "sp:vicious_mockery", {"targets": [gob2.id]})
		if gob2.effects.any(func(x): return str(x.get("name", "")) == "Mocked"):
			mocked = true
			break
		bard.turn = e.new_turn(bard)
	check(mocked, "a failed save leaves the target Mocked (disadvantage on its next attack)")

# ================================================================ hidden traps stay on the DM's machine

func _hidden_objects() -> void:
	print("== hidden traps and secret doors are not sent to players")
	fresh()
	var e := eng()
	var trap: Dictionary = MapObjects.place(e, MapObjects.make_trap("pit", Vector2i(10, 10)))
	var sdoor: Dictionary = MapObjects.place(e, MapObjects.make("secret_door", Vector2i(12, 10)))
	MapObjects.place(e, MapObjects.make("chest", Vector2i(14, 10)))
	var ps: Dictionary = Session._player_state()
	var ids: Array = ps.get("objects", []).map(func(o): return str(o.id))
	check(not trap.id in ids and not sdoor.id in ids and ids.size() == 1, "the players' copy has the chest only")
	check(MapObjects.list(Session.state).size() == 3, "the DM's state still has all three")
	trap.found = true
	ids = Session._player_state().get("objects", []).map(func(o): return str(o.id))
	check(trap.id in ids, "a trap once found is sent")
	var sv: Dictionary = Session.scene_view(Session.active_scene, false) if Session.active_scene != "" else {}
	if not sv.is_empty():
		check(not sv.get("objects", []).any(func(o): return str(o.get("k", "")) == "secret_door"), "a scene picture for players leaves the secret door out")

# ================================================================ generated doors

func _generated_doors() -> void:
	print("== generated maps get real doors")
	var found := false
	for seed in [3, 7, 11, 19]:
		var m := MapGenerator.generate({"terrain": "town", "seed": seed})
		var doors: Array = m.get("objects", []).filter(func(o): return str(o.k) == "door")
		var door_props: Array = m.get("props", []).filter(func(p): return str(p.k) == "door")
		if doors.is_empty():
			continue
		found = true
		check(door_props.is_empty(), "no picture doors are left where real ones are (seed %d)" % seed)
		check(doors.all(func(d): return int(m.cells[int(d.y) * int(m.w) + int(d.x)]) != EngineBase.WALL), "each door stands in a doorway, not a wall (seed %d)" % seed)
		# Loaded into a game, a closed door is a wall square until opened.
		fresh()
		Session._load_map(m)
		var live: Array = MapObjects.list(Session.state).filter(func(o): return MapObjects.is_door(o))
		if not live.is_empty():
			var d: Dictionary = live[0]
			check(d.get("open", false) or eng().cell(d.pos) == EngineBase.WALL, "a closed door blocks its square")
		break
	check(found, "a town map has door objects")

# ================================================================ shared ruler, window titles

func _ruler_and_titles() -> void:
	print("== shared ruler, window titles")
	var mv = MapViewScript.new()
	add_child(mv)
	mv.set_shared_ruler(5, Vector2i(1, 1), Vector2i(4, 5), "Ada", Color.RED)
	check(mv.shared_rulers.has(5) and int(mv.shared_rulers[5].to.y) == 5, "someone else's ruler is shown")
	mv._process(1.0)
	check(mv.shared_rulers.has(5), "it stays while it's recent")
	mv._process(MapViewScript.SHARED_RULER_TIME)
	check(not mv.shared_rulers.has(5), "it goes once it hasn't moved for a while")
	mv.set_shared_ruler(5, Vector2i(1, 1), Vector2i(2, 2), "Ada", Color.RED)
	mv.set_shared_ruler(5, Vector2i(-1, -1), Vector2i(-1, -1), "Ada", Color.RED)
	check(mv.shared_rulers.is_empty(), "putting it away takes it off at once")
	mv.queue_free()
	Session.start_offline("DM", 24, 14)
	Session.share_ruler(Vector2i(1, 1), Vector2i(3, 3))   # solo: nobody to tell, no error
	check(true, "sharing a ruler in a solo game is harmless")
	var ctl := Control.new()
	ctl.size = Vector2(1600, 900)
	add_child(ctl)
	var dp := DialogPanel.new("Portrait — Sir Bartholomew Longname-Featherstonehaugh the Third", Vector2(440, 560))
	ctl.add_child(dp)
	await get_tree().process_frame
	await get_tree().process_frame
	var font: Font = dp.title_lbl.get_theme_font("font")
	var tw: float = font.get_string_size(dp.title_lbl.text, HORIZONTAL_ALIGNMENT_LEFT, -1, dp.title_lbl.get_theme_font_size("font_size")).x
	check(dp.size.x >= tw + 100.0, "a window widens to fit a long title (%d px for %d px of text)" % [int(dp.size.x), int(tw)])
	ctl.queue_free()

# ================================================================ premades, icons

func _premades_and_icons() -> void:
	print("== Quill and Tamsin's load, token icons")
	for p in CharacterStore.premades():
		if str(p.name).begins_with("Quill") or str(p.name).begins_with("Tamsin"):
			var lb: float = Inventory.carried_lb(p)
			var cap: float = 15.0 * float(Rules.derive(p).scores.str)
			check(lb <= cap, "%s carries %.1f lb, within %d lb" % [p.name, lb, int(cap)])
			check(Inventory.list(p).any(func(x): return str(x.id) == "rations" and int(x.qty) == 2), "%s keeps two days of rations" % p.name)
	for row in [["warhorse", "horse"], ["riding_horse", "horse"], ["pony", "horse"], ["owl", "bird"], ["hawk", "bird"], ["raven", "bird"], ["bat", "bat"], ["mastiff", "wolf"], ["pseudodragon", "dragon"]]:
		check(MonsterIcons.icon_for(row[0]) == row[1], "%s has the %s icon" % row)
	for ic in ["horse", "bird", "bat"]:
		check(MonsterIcons.texture(ic) != null, "the %s icon draws" % ic)

# ================================================================ scene notes

func _scene_notes() -> void:
	print("== notes go with their scene")
	fresh()
	req({"type": "dm_scene_blank"})
	req({"type": "dm_scene_blank"})
	var sid: String = Session.scene_order[Session.scene_order.size() - 1]
	check(sid != Session.active_scene, "a second scene to remove")
	req({"type": "dm_note", "scene": sid, "text": "Secret: the well is a portal."})
	check(Session.scene_notes.has(sid), "the scene has a note")
	req({"type": "dm_scene_remove", "id": sid})
	check(not Session.scenes.has(sid) and not Session.scene_notes.has(sid), "removing the scene removes its note")

# ================================================================ restoring a backup

func _backups() -> void:
	print("== restoring a saved game's backup")
	CharacterStore.delete_campaign(GAME)
	var book1 := {"version": 2, "saved": 1000, "scenes": {"s0": {"id": "s0", "name": "One"}}, "order": ["s0"], "roster": {}, "mark": 1}
	var book2 := {"version": 2, "saved": 2000, "scenes": {"s0": {"id": "s0", "name": "Two"}}, "order": ["s0"], "roster": {}, "mark": 2}
	check(not CharacterStore.has_campaign_backups(GAME), "a new game has no older copies")
	CharacterStore.save_campaign(GAME, book1)
	CharacterStore.save_campaign(GAME, book2)
	check(CharacterStore.has_campaign_backups(GAME), "the second save leaves a backup of the first")
	var bks: Array = CharacterStore.campaign_backups(GAME)
	check(bks.size() == 1 and str(bks[0].file) == "bak1" and int(bks[0].saved) == 1000, "the backup is listed with when it was saved")
	check(CharacterStore.restore_campaign_backup(GAME, "bak1"), "restore it")
	check(int(CharacterStore.load_campaign(GAME).get("mark", 0)) == 1, "the game is back to the first save")
	bks = CharacterStore.campaign_backups(GAME)
	check(bks.any(func(b): return str(b.file) == "undo" and int(b.saved) == 2000), "the replaced save is kept as an undo copy")
	check(CharacterStore.restore_campaign_backup(GAME, "undo"), "change your mind")
	check(int(CharacterStore.load_campaign(GAME).get("mark", 0)) == 2, "the game is back to the second save")
	check(not CharacterStore.restore_campaign_backup(GAME, "bak3"), "a copy that isn't there can't be restored")
	check(not CharacterStore.restore_campaign_backup(GAME, "../evil"), "only the known copies can be named")
	CharacterStore.delete_campaign(GAME)
	check(not CharacterStore.has_campaign_backups(GAME) and CharacterStore.load_campaign(GAME).is_empty(), "deleting the game removes every copy, the undo one too")
