extends Node
## The calendar (GameCalendar): day, time and season math; walking takes time by the rules (the party side by
## side); waiting; the day-night light; raids and season bosses (warnings, arrival, cut-short rests, beaten,
## the boss's hoard); what comes fits the land and the level (dragons by colour and age); the DM's controls;
## players don't see the schedule; the calendar is saved and cleaned on load.
## Run: Godot --headless --path . res://tests/calendar_test.tscn

var errors := 0

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func _ready() -> void:
	_math()
	_choices()
	_walking()
	_light_and_wait()
	_raids()
	_boss()
	_dm_and_players()
	_saving()
	print("CALENDAR DONE errors=%d" % errors)
	get_tree().quit(1 if errors > 0 else 0)

func _eng() -> CombatEngine:
	return Session.engine

func _floor(p: Vector2i) -> bool:
	var st: Dictionary = Session.state
	return p.x >= 0 and p.y >= 0 and p.x < st.w and p.y < st.h and st.cells[p.y * st.w + p.x] == EngineBase.FLOOR

## An open forest Adventure map, growth paused, no monsters, `n` heroes standing in a row on a clear lane.
func _session(n := 2, level := 1) -> Array:
	Session.start_offline("DM", 20, 12)
	for i in n:
		Session.add_character(CharacterStore.premades()[i], 1)
	_levels(level)
	var m := MapGenerator.generate({"terrain": "forest", "seed": 3, "w": 70, "h": 50, "adventure": true, "include_monsters": false,
		"obstacles": 0.0, "cover": 0.0, "difficult": 0.0, "water": 0.0, "pits": 0.0, "interactables": 0.0, "light": "bright", "endless_max": 160})
	Session.request({"type": "dm_load_map", "map": m})
	Session.state.stream.on = false
	for c in _eng().all_combatants():
		if c.kind != "pc":
			Session.state.combatants.erase(c.id)
	if Session.state.in_combat:
		_eng().end_combat()
	var st: Dictionary = Session.state
	var row := Vector2i(-1, -1)
	for y in range(6, st.h - 6):
		for x in range(3, st.w - 34):
			var ok := true
			for dx in 30:
				for dy in range(-n, n + 1):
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
	for i in pcs.size():
		pcs[i].pos = row + Vector2i(2, i)
	return pcs

## Treat every hero as `lvl` (what GameCalendar reads to size raids and bosses).
func _levels(lvl: int) -> void:
	for c in _eng().all_combatants():
		if c.kind == "pc":
			c.level = lvl

func _cal() -> Dictionary:
	return Session.state.cal

func _log_has(txt: String) -> bool:
	return Session.state.log.any(func(l): return txt in str(l))

func _foes() -> Array:
	return _eng().all_combatants().filter(func(c): return c.kind == "monster")

# ================================================================ day, time, season

func _math() -> void:
	print("== day, time and season")
	var s := {"clock": 0}
	s.cal = GameCalendar.fresh(s, true)
	check(GameCalendar.day(s) == 1 and GameCalendar.time_text(s) == "08:00", "a run begins on day 1 at 08:00 (%s)" % GameCalendar.long_label(s))
	check(GameCalendar.season(s) == 0 and GameCalendar.year(s) == 1, "in spring of year 1")
	check(str(GameCalendar.phase(s)[1]) == "day" and GameCalendar.day_light(s) == "daylight", "08:00 is day, in daylight")
	s.clock = 10 * GameCalendar.HOUR
	check(GameCalendar.time_text(s) == "18:00" and GameCalendar.day_light(s) == "dim", "10 hours on: 18:00, dusk, dim light")
	s.clock = 13 * GameCalendar.HOUR
	check(GameCalendar.day_light(s) == "dark" and GameCalendar.day(s) == 1, "21:00: night, dark, still day 1")
	s.clock = 16 * GameCalendar.HOUR
	check(GameCalendar.day(s) == 2 and GameCalendar.time_text(s) == "00:00", "midnight starts day 2")
	check(GameCalendar.rounds_until_hour(s, 5) == 5 * GameCalendar.HOUR, "dawn is 5 hours from midnight")
	s.clock = 12 * GameCalendar.DAY
	check(GameCalendar.season(s) == 1 and GameCalendar.day_of_season(s) == 1 and GameCalendar.day(s) == 13, "day 13 is the first of summer")
	s.clock = 48 * GameCalendar.DAY
	check(GameCalendar.year(s) == 2 and GameCalendar.season(s) == 0, "four 12-day seasons make a year")
	check(GameCalendar.span_text(GameCalendar.HOUR * 3 + GameCalendar.MINUTE * 20) == "3 h 20 min", "spans read as hours and minutes")
	check(GameCalendar.span_text(GameCalendar.DAY * 2 + GameCalendar.HOUR) == "2 days 1 h", "and days")
	# The schedule: the first boss on the last day of spring at 20:00, the first raid 2-4 days in.
	var s2 := {"clock": 0}
	var cal := GameCalendar.fresh(s2, true)
	var tb := int(cal.next_boss) + int(cal.offset)
	check(GameCalendar.day_of(tb) == 12 and GameCalendar.clock_text(tb) == "20:00", "first boss: day 12 at 20:00 (day %d %s)" % [GameCalendar.day_of(tb), GameCalendar.clock_text(tb)])
	check(int(cal.next_raid) >= 2 * GameCalendar.DAY and int(cal.next_raid) <= 4 * GameCalendar.DAY, "first raid 2-4 days in (%s)" % GameCalendar.span_text(int(cal.next_raid)))
	var spread_ok := true
	for i in 40:
		cal.seq = i
		var d := GameCalendar.raid_due(cal, 0)
		if d < 2 * GameCalendar.DAY or d > 4 * GameCalendar.DAY or absi(d - int(cal.next_boss)) < GameCalendar.DAY / 2:
			spread_ok = false
	check(spread_ok, "raids always come 3 days apart give or take one, never on top of the boss")
	# Late in a season: the boss is next season's (no warning-less boss).
	var s3 := {"clock": 11 * GameCalendar.DAY + 4 * GameCalendar.HOUR}   # day 12, 12:00
	var cal3 := GameCalendar.fresh(s3, true)
	var tb3 := int(cal3.next_boss) + int(cal3.offset)
	check(GameCalendar.day_of(tb3) == 12, "a calendar begun mid-run counts its own day 1 (boss day %d)" % GameCalendar.day_of(tb3))

# ================================================================ what comes fits the land and level

func _party(level: int, n := 4) -> Array:
	var p: Array = []
	for i in n:
		p.append({"level": level, "classes": {"fighter": level}})
	return p

func _ids(opts: Array, key := "id") -> Array:
	return opts.map(func(o): return str(o.get(key, "")))

func _choices() -> void:
	print("== raids and bosses fit the land and the level")
	check(not Data.monster("adult_red_dragon").is_empty() and not Data.monster("white_dragon_wyrmling").is_empty(), "wyrmlings and adult dragons are in the bestiary")
	check(not Data.monster("adult_red_dragon").get("legendary_actions", []).is_empty(), "adult dragons have legendary actions")
	var c := CombatantFactory.from_monster("x", "adult_blue_dragon")
	check(c.get("legendary", {}).get("max", 0) == 3 and int(c.get("legendary_res", 0)) == 3, "an adult dragon gets 3 legendary actions and 3 legendary resistances")
	var f1 := _ids(GameCalendar.raid_options("forest", _party(1)))
	check("wolves" in f1 and "goblins" in f1, "level 1 in a forest: wolves or goblins can raid (%s)" % ", ".join(f1))
	check(not "giants" in f1 and not "lizards" in f1, "...not giants, and nothing from the swamp")
	var f15 := _ids(GameCalendar.raid_options("forest", _party(15)))
	check(not "kobolds" in f15 and not "gnolls" in f15 and "giants" in f15, "level 15 in a forest: giants, not hordes of gnolls (%s)" % ", ".join(f15))
	check("dead" in _ids(GameCalendar.raid_options("graveyard", _party(3))), "the dead walk in graveyards")
	check("deep" in _ids(GameCalendar.raid_options("underdark", _party(5))), "things from below in the Underdark")
	check("lizards" in _ids(GameCalendar.raid_options("swamp", _party(2))), "lizardfolk hunt the swamps")
	# Dragons by colour and age.
	var dragons := func(land: String, lvl: int, sea := 0, n := 4) -> Array:
		return GameCalendar.boss_options(land, sea, _party(lvl, n)).filter(func(o): return str(o.dragon) != "").map(func(o): return str(o.mid))
	check(dragons.call("forest", 1) == ["green_dragon_wyrmling"], "a level 1 party in a forest may meet a green wyrmling (%s)" % str(dragons.call("forest", 1)))
	check(dragons.call("forest", 7) == ["young_green_dragon"], "level 7: a young green dragon")
	check(dragons.call("forest", 14) == ["adult_green_dragon"], "level 14: an adult green dragon")
	check(dragons.call("arctic", 12) == ["adult_white_dragon"], "the snowfields have white dragons")
	var mtn: Array = dragons.call("mountain", 18)
	check("adult_red_dragon" in mtn and "adult_blue_dragon" in mtn, "mountains have red and blue (%s)" % str(mtn))
	check("black_dragon_wyrmling" in dragons.call("swamp", 2), "swamps have black dragons")
	check(dragons.call("graveyard", 10).is_empty(), "no dragons in a graveyard")
	var w := GameCalendar.boss_options("arctic", 3, _party(12)).filter(func(o): return str(o.mid) == "adult_white_dragon")
	var s := GameCalendar.boss_options("arctic", 1, _party(12)).filter(func(o): return str(o.mid) == "adult_white_dragon")
	check(not w.is_empty() and not s.is_empty() and float(w[0].weight) > float(s[0].weight), "a white dragon is likelier in winter")
	var g2 := GameCalendar.boss_options("graveyard", 3, _party(6))
	check(not g2.is_empty() and g2.all(func(o): return Data.monster(str(o.mid)).get("type", "") in ["undead", "fiend", "humanoid"]), "graveyard bosses are undead and their like (%s)" % ", ".join(_ids(g2, "mid")))
	# The fights are the right size.
	Session.start_offline("DM", 20, 12)
	for i in 4:
		Session.add_character(CharacterStore.premades()[i], 1)
	_levels(3)
	var eng := _eng()
	var party := GameCalendar.party_of(eng)
	check(party.size() == 4 and GameCalendar.party_level(eng) == 3, "the party: 4 characters of level 3")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var t := EncounterBuilder.thresholds(party)
	var raid := GameCalendar.build_raid(eng, {"theme": "wolves", "land": "forest"}, rng)
	var rr := EncounterBuilder.rate(raid, 4)
	check(not raid.is_empty() and raid.all(func(p): return str(p.mid) in ["wolf", "dire_wolf", "worg"]), "a wolf raid is all wolves (%s)" % str(raid))
	check(rr.adjusted >= int(t[1]) and rr.adjusted <= int(t[3] * 1.5), "and a hard-ish fight (%d XP; hard %d, deadly %d)" % [rr.adjusted, t[2], t[3]])
	var boss := GameCalendar.build_boss(eng, {"mid": "green_dragon_wyrmling", "minions": ["kobold"]})
	var br := EncounterBuilder.rate(boss, 4)
	check(str(boss[0].mid) == "green_dragon_wyrmling" and boss.size() == 2, "a wyrmling comes with kobolds (%s)" % str(boss))
	check(br.adjusted <= int(t[3] * 1.5), "and stays within deadly (%d XP, deadly %d)" % [br.adjusted, t[3]])

# ================================================================ walking takes time

func _walking() -> void:
	print("== walking takes time, by the rules")
	var p := _session(2)
	var a: Dictionary = p[0]
	var b: Dictionary = p[1]
	check(Session.state.get("cal", null) is Dictionary and _cal().get("events", false) and _cal().get("light", false),
		"a new Adventure has a calendar, raids and the day-night light on")
	var c0 := int(Session.state.clock)
	check(GameCalendar.time_text(Session.state) == "08:00", "it's 08:00 when the party sets out")
	Session.request({"type": "move", "cid": a.id, "to": a.pos + Vector2i(6, 0)})
	var sp := _eng().eff_speed(a)
	check(int(Session.state.clock) - c0 == int(30.0 / sp), "walking 30 ft at speed %d takes %d round(s) (%d)" % [sp, int(30.0 / sp), int(Session.state.clock) - c0])
	var c1 := int(Session.state.clock)
	Session.request({"type": "move", "cid": b.id, "to": b.pos + Vector2i(6, 0)})
	check(int(Session.state.clock) == c1, "a second hero walking beside the first adds no time (side by side)")
	Session.request({"type": "move", "cid": b.id, "to": b.pos + Vector2i(12, 0)})
	check(int(Session.state.clock) - c1 == int(60.0 / _eng().eff_speed(b)) - int(30.0 / sp) or int(Session.state.clock) > c1,
		"walking further than anyone moves the clock on (%d → %d)" % [c1, int(Session.state.clock)])
	# A long walk: 300 ft is a minute at speed 30.
	var c2 := int(Session.state.clock)
	_eng().pass_time(1)   # time passed another way: the walkers start level again
	var c3 := int(Session.state.clock)
	check(c3 == c2 + 1, "pass_time moves the clock")
	Session.request({"type": "move", "cid": a.id, "to": a.pos + Vector2i(20, 0)})
	check(int(Session.state.clock) - c3 >= int(100.0 / sp), "a fresh walk after time passed counts from zero (%d rounds)" % (int(Session.state.clock) - c3))
	# In a fight the rounds are the clock: moving adds nothing more.
	_eng().start_combat([])
	var c4 := int(Session.state.clock)
	check(GameCalendar.walk(_eng(), {str(a.id): 300.0}) == 0 and int(Session.state.clock) == c4, "walking in a fight costs no extra time")
	_eng().end_combat()

# ================================================================ the light, waiting

func _light_and_wait() -> void:
	print("== the day-night light, waiting")
	var p := _session(2)
	var a: Dictionary = p[0]
	Session.request({"type": "adv_wait", "cid": a.id, "what": "noon"})
	check(GameCalendar.time_text(Session.state) == "12:00", "waiting until noon (%s)" % GameCalendar.time_text(Session.state))
	check(Lighting.ambient_name(Session.state) == "daylight", "noon is daylight (%s)" % Lighting.ambient_name(Session.state))
	Session.request({"type": "adv_wait", "cid": a.id, "what": "dusk"})
	check(GameCalendar.time_text(Session.state) == "18:00" and Lighting.ambient_name(Session.state) == "dim", "dusk: 18:00, dim light")
	check(_log_has("Dusk"), "dusk is announced in the log")
	Session.request({"type": "adv_wait", "cid": a.id, "what": "night"})
	check(Lighting.ambient_name(Session.state) == "dark", "night: darkness")
	Session.request({"type": "adv_wait", "cid": a.id, "what": "hour"})
	check(GameCalendar.time_text(Session.state) == "21:00", "waiting an hour")
	# Effects run down while waiting.
	_eng().add_effect(a, {"name": "Test hour", "tag": "zz_hour", "rounds": GameCalendar.HOUR})
	_eng().add_effect(a, {"name": "Test day", "tag": "zz_day", "rounds": GameCalendar.DAY})
	Session.request({"type": "adv_wait", "cid": a.id, "what": "dawn"})
	check(not a.effects.any(func(e): return e.get("tag", "") == "zz_hour"), "an hour-long effect is over by dawn")
	var day_e: Array = a.effects.filter(func(e): return e.get("tag", "") == "zz_day")
	check(day_e.size() == 1 and int(day_e[0].rounds) == GameCalendar.DAY - 8 * GameCalendar.HOUR, "a day-long effect has 16 hours left")
	check(GameCalendar.day(Session.state) == 2 and Lighting.ambient_name(Session.state) == "dim", "dawn of day 2, dim")
	# The DM's light override holds until the next part of the day.
	Session.request({"type": "dm_light", "light": "bright"})
	Session.request({"type": "adv_wait", "cid": a.id, "what": "hour"})
	check(Lighting.ambient_name(Session.state) == "bright", "the DM's lighting stays until the time of day changes")
	# Can't wait with an enemy near, or in a fight.
	var gid := Session.add_monster("goblin", a.pos + Vector2i(3, 0))
	var c0 := int(Session.state.clock)
	Session.request({"type": "adv_wait", "cid": a.id, "what": "hour"})
	check(int(Session.state.clock) == c0 or Session.state.in_combat, "no waiting with an enemy in sight")
	if Session.state.in_combat:
		_eng().end_combat()
	Session.state.combatants.erase(gid)
	# Switching the light off leaves it alone.
	Session.request({"type": "dm_cal", "light": false})
	Session.request({"type": "dm_light", "light": "bright"})
	Session.request({"type": "dm_time", "what": "midnight"})
	check(Lighting.ambient_name(Session.state) == "bright" and GameCalendar.hour(Session.state) == 0, "with the light switch off, midnight stays bright")

# ================================================================ raids

func _raids() -> void:
	print("== raids")
	var p := _session(2, 2)
	var a: Dictionary = p[0]
	var cal := _cal()
	var now := int(Session.state.clock)
	cal.next_raid = now + 4 * GameCalendar.HOUR
	cal.next_boss = now + 20 * GameCalendar.DAY
	Session.request({"type": "adv_wait", "cid": a.id, "what": "hour"})
	check(not cal.get("raid", {}).get("warned", false), "3 hours out: no warning yet")
	Session.request({"type": "adv_wait", "cid": a.id, "what": "hour"})
	var ev: Dictionary = cal.get("raid", {})
	check(ev.get("warned", false) and str(ev.get("name", "")) != "", "2 hours out: the warning comes (%s)" % str(ev.get("name", "")))
	check(_log_has(str(ev.get("warn", "??"))), "and is in the log")
	var land := GameCalendar.raid_theme(str(ev.get("theme", "")))
	check(land.is_empty() or "forest" in land.lands, "the band fits the forest")
	check(GameCalendar.warnings(Session.state).size() == 1, "the calendar lists what's coming")
	# A long rest now is cut short when the raid lands.
	var hurt: int = int(a.max_hp) - 1
	a.hp = 1
	var c0 := int(Session.state.clock)
	Session.request({"type": "adv_rest", "cid": a.id, "long": true})
	check(int(Session.state.clock) - c0 == 2 * GameCalendar.HOUR, "the long rest stops after 2 hours (%s)" % GameCalendar.span_text(int(Session.state.clock) - c0))
	check(int(a.hp) == 1 and hurt > 0, "and gives no rest")
	check(_log_has("rest is cut short"), "the log says the rest was cut short")
	var foes := _foes()
	check(not foes.is_empty() and foes.all(func(f): return str(f.get("cal_event", "")) == "raid"), "the raiders are on the map (%d)" % foes.size())
	check(Session.state.in_combat, "and the fight is on")
	check(not foes.is_empty() and foes.all(func(f): return Vector2(f.pos).distance_to(Vector2(a.pos)) >= 3.0), "they arrive a little way off")
	if not land.is_empty():
		check(foes.all(func(f): return str(f.monster_id) in land.mids), "they're the band the warning promised")
	check(not cal.has("raid") and int(cal.next_raid) > int(Session.state.clock) + GameCalendar.DAY, "the next raid is days away")
	check(cal.history.size() == 1 and str(cal.history[0].result) == "came", "the history notes the raid")
	# Beat them.
	for f in foes:
		f.hp = 0
		f.dead = true
	_eng().end_combat()
	Session.request({"type": "adv_wait", "cid": a.id, "what": "hour"})
	check(str(cal.history[0].result) == "beaten" and cal.active.is_empty(), "beaten: noted in the history")
	check(_log_has("raid is beaten"), "and in the log")
	# Due in a fight: it waits for the fight to end.
	for f in _foes():
		Session.state.combatants.erase(f.id)
	cal.next_raid = int(Session.state.clock)
	_eng().start_combat([])
	var r: Dictionary = GameCalendar.tick(_eng())
	check(r.spawn.is_empty() and int(cal.next_raid) == int(Session.state.clock), "no raid arrives in the middle of a fight")
	_eng().end_combat()
	Session.request({"type": "adv_wait", "cid": a.id, "what": "hour"})
	check(_foes().any(func(f): return f.get("cal_event", "") == "raid"), "it comes once the fight is over")
	if Session.state.in_combat:
		_eng().end_combat()

# ================================================================ the season's boss

func _boss() -> void:
	print("== the season's boss")
	var p := _session(4, 7)
	var a: Dictionary = p[0]
	var cal := _cal()
	cal.next_raid = int(Session.state.clock) + 30 * GameCalendar.DAY
	Session.request({"type": "dm_event_now", "kind": "boss"})
	var foes := _foes()
	var boss: Array = foes.filter(func(f): return str(f.get("cal_event", "")) == "boss" and Data.monster(str(f.monster_id)).get("cr", 0) >= 4)
	check(not boss.is_empty(), "the boss is on the map (%s)" % ", ".join(foes.map(func(f): return "%s (%s)" % [f.name, f.monster_id])))
	if boss.is_empty():
		return
	var b: Dictionary = boss[0]
	check(str(b.name) != str(Data.monster(str(b.monster_id)).get("name", "")), "it has a name of its own (%s)" % str(b.name))
	check("forest" in EncounterBuilder.habitats_of(Data.monster(str(b.monster_id))) or GameCalendar.BOSSES.any(func(x): return str(x[0]) == str(b.monster_id) and "forest" in x[1]),
		"it belongs in the forest (%s)" % str(b.monster_id))
	check(Session.state.in_combat and int(cal.next_boss) > int(Session.state.clock) + 10 * GameCalendar.DAY, "the fight is on; the next boss is a season away")
	check(_log_has("A vast shadow") or GameCalendar.BOSS_WARN_LINES.any(func(l): return _log_has(l)), "a warning came first")
	var objs0: int = Session.state.objects.filter(func(o): return str(o.get("k", "")) == "chest").size()
	for f in foes:
		f.hp = 0
		f.dead = true
	_eng().end_combat()
	Session.request({"type": "adv_wait", "cid": a.id, "what": "hour"})
	var chests: Array = Session.state.objects.filter(func(o): return str(o.get("k", "")) == "chest")
	check(chests.size() == objs0 + 1, "a slain boss leaves a hoard (a chest)")
	if chests.size() > objs0:
		var loot: Dictionary = chests[-1].get("loot", {})
		check(int(loot.get("gp", 0)) > 0 and not loot.get("gear", []).is_empty(), "with gold and a magic item (%s)" % str(loot.get("gear", [])))
	check(_log_has("season's terror is slain"), "the log celebrates")
	# Every land and level finds a boss.
	var any_fail := ""
	for land in ["forest", "swamp", "mountain", "arctic", "graveyard", "cave", "underdark", "town", "dungeon"]:
		for lvl in [1, 4, 9, 15, 20]:
			Session.start_offline("DM", 20, 12)
			for i in 3:
				Session.add_character(CharacterStore.premades()[i], 1)
			_levels(lvl)
			var rng := RandomNumberGenerator.new()
			rng.seed = lvl * 31 + land.length()
			# (land() reads the map: test pick_boss's pieces directly.)
			var opts := GameCalendar.boss_options(land, 0, GameCalendar.party_of(_eng()))
			if opts.is_empty() and lvl < 20 and land in ["forest", "mountain", "swamp", "arctic"]:
				any_fail += " %s/%d" % [land, lvl]
	check(any_fail == "", "outdoor lands have boss choices at every level but the very top (missing:%s)" % any_fail)

# ================================================================ the DM's controls, what players see

func _dm_and_players() -> void:
	print("== the DM's controls; players don't see the schedule")
	var p := _session(1)
	var cal := _cal()
	var c0 := int(Session.state.clock)
	Session.request({"type": "dm_time", "rounds": GameCalendar.HOUR})
	check(int(Session.state.clock) - c0 == GameCalendar.HOUR, "the DM moves time on an hour")
	Session.request({"type": "dm_cal", "raid_every": 6})
	check(int(cal.raid_every) == 6 and int(cal.next_raid) - int(Session.state.clock) >= 5 * GameCalendar.DAY, "raids every 6 days: the next is replanned")
	Session.request({"type": "dm_cal", "season_days": 20})
	check(GameCalendar.season_days(Session.state) == 20 and GameCalendar.day_of(int(cal.next_boss) + int(cal.offset)) == 20, "20-day seasons: the boss on day 20")
	Session.request({"type": "dm_cal", "events": false})
	check(not cal.events and GameCalendar.due_within(Session.state, GameCalendar.DAY * 100) == -1, "events off: nothing is due")
	cal.next_raid = 0
	Session.request({"type": "dm_cal", "events": true})
	check(cal.events and int(cal.next_raid) > int(Session.state.clock), "back on: the schedule starts again from now")
	# What players get.
	cal.raid = {"warned": false, "name": "Secret band", "theme": "wolves", "warn": "x"}
	var pl := GameCalendar.for_players(cal)
	check(not pl.has("next_raid") and not pl.has("next_boss") and not pl.has("seed"), "players don't get the schedule")
	check((pl.get("raid", {}) as Dictionary).is_empty(), "nor a band not yet announced")
	cal.raid.warned = true
	pl = GameCalendar.for_players(cal)
	check(str(pl.raid.get("name", "")) == "Secret band" and not pl.raid.has("theme"), "an announced band shows its name only")
	var ps: Dictionary = Session._player_state()
	check(ps.get("cal", {}).has("offset") and not ps.get("cal", {}).has("next_raid"), "the state sent to players carries the cut-down calendar")
	check(Session.state.cal.has("next_raid"), "the host keeps the full one")
	cal.erase("raid")
	# Request checks: players may not use the DM's controls.
	check(Session.request_problem({"type": "dm_time", "rounds": 600}, 2) != "", "a player can't move time")
	check(Session.request_problem({"type": "adv_wait", "cid": "x", "what": "dusk"}, 2) == "", "a player may ask to wait")
	# Any game: a plain DM game has no calendar until the DM sets one up; then events are off by default.
	Session.start_offline("DM", 20, 12)
	Session.add_character(CharacterStore.premades()[0], 1)
	check(not Session.state.has("cal") or not Session.state.cal.get("events", false), "a non-Adventure game has no raids unless the DM wants them")
	Session.request({"type": "dm_time", "rounds": GameCalendar.HOUR * 2})
	check(Session.state.has("cal") and GameCalendar.time_text(Session.state) == "10:00" and not Session.state.cal.events, "the DM can still keep the time there (10:00)")
	Session.request({"type": "dm_cal", "events": true})
	check(Session.state.cal.events and Session.state.cal.has("next_boss"), "and switch raids on")

# ================================================================ saving

func _saving() -> void:
	print("== saved and cleaned")
	var p := _session(1)
	var cal := _cal()
	cal.history = [{"at": 5, "kind": "raid", "name": "Wolf pack", "result": "beaten"}]
	var g: Dictionary = Session._game_state()
	check(g.has("cal") and g.cal.has("next_raid"), "the calendar is saved with the game")
	var back := GameCalendar.clean(g.cal)
	check(int(back.offset) == int(cal.offset) and int(back.next_raid) == int(cal.next_raid) and back.history.size() == 1, "and comes back the same")
	var junk := GameCalendar.clean({"offset": "x", "raid_every": 900, "history": [1, "a", {"name": 5}], "active": [{"ids": "no"}]})
	check(int(junk.raid_every) == 30 and junk.history.size() == 1 and junk.active.is_empty(), "a damaged calendar is cleaned")
	check(GameCalendar.clean(null).is_empty() and GameCalendar.clean([]).is_empty(), "no calendar is fine")
	Session.state.erase("cal")
	Session._load_game_state(g)
	check(Session.state.get("cal", {}).get("history", []).size() == 1, "loading the game state brings it back")
