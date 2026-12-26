extends Node
## Calmer wilds (Adventure "calmer wilds, the town watch, towns under attack"; EncounterBuilder.wild_ok; Lairs pace 2;
## Quests: recommended level, quarry on unexplored ground, quests at minor sites, camps).
##   - Summoned-only creatures (the Avatar of Death...) and mis-valued stat blocks never turn up in the wild.
##   - Wandering groups are fewer and spaced out (never two side by side, none beside a lair or site, none in a
##     town's watch), so they don't pile into one great fight.
##   - Pace 2 (new adventures): danger 1 reaches further from home, and low-level lairs (goblin camps...) stand near it.
##     Old saves keep pace 1: their world doesn't move.
##   - A town's watch turns out to a fight in its reach, fights beside the party and goes back to its posts after.
##   - Some towns are found under attack: attackers in the streets, fires, the captain's call, saved when they're beaten.
##   - Quests show a recommended level, never put quarry in explored ground, and send the party to dens and camps.
## Run: Godot --headless --path . res://tests/calm_wilds_test.tscn

var errors := 0

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func _ready() -> void:
	_not_wild()
	_density()
	_pace()
	_lairs()
	_watch()
	_assaults()
	_quests()
	print("CALM WILDS DONE errors=%d" % errors)
	get_tree().quit(1 if errors > 0 else 0)

func _stream(seed_n: int, level := 1) -> Dictionary:
	var party: Array = []
	for i in 4:
		party.append({"level": level, "classes": {"fighter": level}})
	var m := MapGenerator.generate({"terrain": "forest", "seed": seed_n, "w": 40, "h": 30, "adventure": true, "include_monsters": false, "party": party})
	var st: Dictionary = m.stream
	st.psize = 4
	return st

func _ck(wp: Vector2) -> Vector2i:
	return Vector2i(floori(wp.x / MapStream.CHUNK), floori(wp.y / MapStream.CHUNK))

# ================================================================ never in the wild

func _not_wild() -> void:
	print("== summoned-only creatures stay out of the wild")
	for id in ["avatar_of_death", "mighty_servant_of_leuko", "apparatus_of_kwalish"]:
		var m := Data.monster(id)
		check(not m.is_empty() and not EncounterBuilder.wild_ok(m) and EncounterBuilder.habitats_of(m).is_empty(), "%s is never wild" % id)
	check(EncounterBuilder.wild_ok(Data.monster("goblin")) and EncounterBuilder.wild_ok(Data.monster("skeleton")) and EncounterBuilder.wild_ok(Data.monster("frog")),
		"ordinary monsters still are")
	# A made-up summon with no CR but a real stat block: the builder would price it at 10 XP.
	check(not EncounterBuilder.wild_ok({"id": "zz_summon", "cr": 0, "xp": 0, "hp": 60, "ac": 15}), "a no-CR stat block with 60 hp is kept out")
	check(not EncounterBuilder.wild_ok({"id": "zz_summon2", "cr": 0, "xp": 0, "hp": 8, "ac": 20}), "and one with AC 20")
	var bad := {}
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for hab in ["graveyard", "dungeon", "town", "forest", "mountain", "swamp", "cave", "underdark_upper", "arctic"]:
		for budget in [25, 100, 450, 2000, 12000]:
			for m in EncounterBuilder.pool({"habitat": hab}, budget):
				if not EncounterBuilder.wild_ok(m):
					bad[str(m.id)] = true
		for lvl in [1, 2, 5]:
			var party: Array = []
			for i in 4:
				party.append({"level": lvl})
			for k in 6:
				var enc := EncounterBuilder.build({"party": party, "habitat": hab, "difficulty": k % 4, "composition": ["auto", "horde", "balanced"][k % 3]}, rng)
				for p in enc.picks:
					if not EncounterBuilder.wild_ok(Data.monster(str(p.mid))):
						bad[str(p.mid)] = true
	# "only" lists (a site's, a lair's) are held to it too.
	for m in EncounterBuilder.pool({"only": ["avatar_of_death", "goblin"]}, 500):
		if not EncounterBuilder.wild_ok(m):
			bad[str(m.id)] = true
	check(bad.is_empty(), "no pool or built encounter holds one (%s)" % str(bad.keys()))

# ================================================================ fewer, spaced-out wandering groups

func _density() -> void:
	print("== wandering groups: fewer and spaced out")
	for seed_n in [3, 11]:
		var st := _stream(seed_n)
		var home := Adventure._home(st)
		var c0 := _ck(home)
		var may := {}
		var groups := {}
		var total := 0
		var watched_bad := 0
		var lair_bad := 0
		for dy in range(-14, 15):
			for dx in range(-14, 15):
				var ck := c0 + Vector2i(dx, dy)
				var ch := MapStream.chunk(st, ck.x, ck.y)
				if str(ch.get("terrain", "")) == "town" or Adventure._over_first(st, ck):
					continue
				total += 1
				var wc := Adventure.wild_chance(st, ck, float(st.foes))
				if wc > 0.0:
					may[ck] = true
					if Adventure.watched_chunk(st, ck):
						watched_bad += 1
				var grp := MapStream.chunk_group(st, ck, ch)
				var tag := "w%d,%d" % [ck.x, ck.y]
				if grp.get("foes", []).any(func(f): return str(f.get("group", "")) == tag):
					groups[ck] = true
					for ddy in range(-1, 2):
						for ddx in range(-1, 2):
							if Vector2i(ddx, ddy) != Vector2i.ZERO and not Lairs.at_chunk(st, ck + Vector2i(ddx, ddy)).is_empty():
								lair_bad += 1
		var touching := 0
		for ck in groups:
			for ddy in range(-1, 2):
				for ddx in range(-1, 2):
					if Vector2i(ddx, ddy) != Vector2i.ZERO and groups.has(ck + Vector2i(ddx, ddy)):
						touching += 1
		var frac := float(groups.size()) / maxf(1.0, total)
		print("     seed %d: %d wandering groups in %d wild chunks (%.3f); %d chunks may hold one" % [seed_n, groups.size(), total, frac, may.size()])
		check(frac > 0.01 and frac < 0.12, "seed %d: about one chunk in fifteen holds a wandering group, not one in two (%.3f)" % [seed_n, frac])
		check(touching == 0, "seed %d: no two groups in neighbouring chunks (%d)" % [seed_n, touching])
		check(watched_bad == 0, "seed %d: none starts within a town's watch" % seed_n)
		check(lair_bad == 0, "seed %d: none beside a lair (%d)" % [seed_n, lair_bad])
	# The watch's reach: round the first town, out to WATCH_R squares.
	var st2 := _stream(5)
	var t := Adventure.first_town(st2)
	var C := MapStream.CHUNK
	var corner := Vector2(t * C)
	check(Adventure.watch_town(st2, corner + Vector2(20, 20)) == t, "the streets are in the watch's reach")
	check(Adventure.watch_town(st2, corner - Vector2(Adventure.WATCH_R - 2, 0)) == t, "and %d ft round them" % (Adventure.WATCH_R * 5))
	check(Adventure.watch_town(st2, corner - Vector2(Adventure.WATCH_R + 12, 0)) == Adventure.NO_TOWN, "but not far beyond")
	check(Adventure.wild_chance(st2, t + Vector2i(-1, 0), 1.0) == 0.0 and Adventure.wild_chance(st2, t + Vector2i(2, 1), 1.0) == 0.0,
		"no wandering group starts next to a town")

# ================================================================ pace: a wider safe ring for new adventures, old saves kept

func _pace() -> void:
	print("== pace: danger near home")
	var st := _stream(4)
	var home := Adventure._home(st)
	check(Adventure.pace(st) == Adventure.PACE, "a new adventure is the newest pace")
	check(Adventure.ring_danger(st, home + Vector2(140, 0)) == 1, "danger 1 out to 700 ft (was 300)")
	check(Adventure.ring_danger(st, home + Vector2(160, 0)) == 2, "danger 2 past 750 ft")
	var back := MapStream.clean(JSON.parse_string(JSON.stringify(st)))
	check(Adventure.pace(back) == Adventure.PACE, "the pace is saved")
	var old := st.duplicate(true)
	old.erase("pace")
	var ob := MapStream.clean(old)
	check(Adventure.pace(ob) == 1, "a save from before the pace is pace 1")
	check(Adventure.ring_danger(ob, home + Vector2(61, 0)) == 2 and Adventure.ring_danger(ob, home + Vector2(0, -300)) == 6,
		"and keeps its danger rings where they were")
	var odd := st.duplicate(true)
	odd.pace = 99
	check(Adventure.pace(MapStream.clean(odd)) == Adventure.PACE, "a pace from the future is held to the newest")

# ================================================================ lairs a low-level party can take on

func _lairs() -> void:
	print("== low-level lairs (pace 2)")
	var low := 0
	var goblins := 0
	var old_low := 0
	var named_ok := true
	for seed_n in range(1, 25):
		var st := _stream(seed_n)
		var old := st.duplicate(true)
		old.pace = 1
		var r0 := Adventure._region_of(_ck(Adventure._home(st)))
		for dy in range(-4, 5):
			for dx in range(-4, 5):
				var l := Lairs.in_region(st, r0 + Vector2i(dx, dy))
				if not l.is_empty() and int(l.danger) <= 2:
					low += 1
					if str(l.theme) == "goblins":
						goblins += 1
						named_ok = named_ok and str(l.name).ends_with("Goblin Camp") and str(l.kind) == "orc_camp"
				var lo := Lairs.in_region(old, r0 + Vector2i(dx, dy))
				if not lo.is_empty() and int(lo.danger) < Lairs.MIN_DANGER:
					old_low += 1
	print("     %d lairs at danger 1-2 near home (%d goblin camps)" % [low, goblins])
	check(low >= 10, "lairs stand within reach of a new party (%d)" % low)
	check(goblins >= 1 and named_ok, "goblin camps among them, named so (%d)" % goblins)
	check(old_low == 0, "an old save's lairs keep their danger 3+ (%d)" % old_low)
	# A goblin camp's garrison is goblinoid.
	for seed_n in range(1, 40):
		var st := _stream(seed_n)
		var r0 := Adventure._region_of(_ck(Adventure._home(st)))
		for dy in range(-4, 5):
			for dx in range(-4, 5):
				var l := Lairs.in_region(st, r0 + Vector2i(dx, dy))
				if l.is_empty() or str(l.theme) != "goblins":
					continue
				var p := Lairs.plan(st, l)
				var mids: Array = p.foes.map(func(f): return str(f.mid))
				check(not mids.is_empty() and mids.all(func(m): return m in Lairs.POOLS.goblins), "a goblin camp holds goblins and their kin (%s)" % str(mids))
				return

# ================================================================ the town watch

func _session_near_town() -> Dictionary:
	Session.start_offline("DM", 20, 12)
	Session.add_character(CharacterStore.premades()[0], 1)
	var m := MapGenerator.generate({"terrain": "forest", "seed": 3, "w": 70, "h": 50, "adventure": true, "include_monsters": false,
		"obstacles": 0.0, "cover": 0.0, "difficult": 0.0, "water": 0.0, "pits": 0.0, "interactables": 0.0, "light": "bright", "endless_max": 200})
	Session.request({"type": "dm_load_map", "map": m})
	Session.state.stream.on = false
	for c in Session.engine.all_combatants():
		if c.kind != "pc":
			Session.state.combatants.erase(c.id)
	if Session.state.in_combat:
		Session.engine.end_combat()
	var st: Dictionary = Session.state.stream
	var t := Adventure.first_town(st)
	# Stand the hero on open ground and line the map up so that it is just outside the town's west edge, in its
	# watch (the town itself needn't be on the map for the watch to come).
	var hero: Dictionary = Session.engine.all_combatants().filter(func(c): return c.kind == "pc")[0]
	hero.pos = _free_near(Vector2i(30, 25))
	var want := Vector2i(t * MapStream.CHUNK) + Vector2i(-6, 12)
	st.ox = want.x - hero.pos.x
	st.oy = want.y - hero.pos.y
	return {"t": t, "at": hero.pos}

func _free_near(p: Vector2i) -> Vector2i:
	return Session.engine._free_spot_near(p, 1, false)

func _watch() -> void:
	print("== the town watch")
	var ctx := _session_near_town()
	var eng: CombatEngine = Session.engine
	var hero: Dictionary = eng.all_combatants().filter(func(c): return c.kind == "pc")[0]
	check(Adventure.watch_town(Session.state.stream, Vector2(hero.pos + Vector2i(int(Session.state.stream.ox), int(Session.state.stream.oy)))) == ctx.t, "the hero stands in the watch's reach")
	var gid := Session.add_monster("goblin", _free_near(hero.pos + Vector2i(-3, 0)))
	eng.start_combat([], [str(hero.id), gid])
	Session.state.fight_only = true
	Session._watch_tick([])
	var guards: Array = eng.all_combatants().filter(func(c): return str(c.get("town_guard", "")) != "")
	check(guards.size() == int(Adventure.WATCH.get(Adventure.town_size(Session.state.stream, ctx.t), 3)), "the watch turns out (%d guards)" % guards.size())
	check(guards.all(func(g): return g.team == "party" and g.get("ai", false) and g.id in Session.state.order and Adventure.in_fight(Session.state, g)),
		"on the party's side, run by the AI, in the fight")
	check(guards.all(func(g): return not eng.hostile(g, hero) and eng.hostile(g, eng.C(gid))), "friends to the party, foes to the goblin")
	Session._watch_tick([])
	check(eng.all_combatants().filter(func(c): return str(c.get("town_guard", "")) != "").size() == guards.size(), "only once a fight")
	# One falls; the fight ends; they go back to their posts, and the fallen are replaced next time.
	guards[0].hp = 0
	guards[0].dead = true
	eng.C(gid).hp = 0
	eng.C(gid).dead = true
	eng.end_combat()
	var lines := Adventure.watch_after_fight(eng)
	check(eng.all_combatants().filter(func(c): return str(c.get("town_guard", "")) != "").is_empty(), "after the fight the watch leaves the map")
	check(lines.size() == 1 and "1 fell" in str(lines[0]), "and says who fell (%s)" % str(lines))
	var gid2 := Session.add_monster("goblin", _free_near(hero.pos + Vector2i(-3, 1)))
	eng.start_combat([], [str(hero.id), gid2])
	Session._watch_tick([])
	check(eng.all_combatants().filter(func(c): return str(c.get("town_guard", "")) != "" and eng.alive(c)).size() == guards.size(), "a full watch turns out to the next fight")
	eng.end_combat()
	Adventure.watch_after_fight(eng)
	# Far from any town: no watch.
	var st: Dictionary = Session.state.stream
	var far := Vector2i(3, 3)
	if Adventure.watch_town(st, Vector2(far + Vector2i(int(st.ox), int(st.oy)))) == Adventure.NO_TOWN:
		hero.pos = _free_near(far)
		var gid3 := Session.add_monster("goblin", _free_near(far + Vector2i(2, 0)))
		eng.start_combat([], [str(hero.id), gid3])
		Session._watch_tick([])
		check(eng.all_combatants().filter(func(c): return str(c.get("town_guard", "")) != "").is_empty(), "no watch out in the wilds")
		eng.end_combat()

# ================================================================ towns under attack

func _assaults() -> void:
	print("== towns under attack")
	var found := {}
	for seed_n in range(1, 60):
		var st := _stream(seed_n, 3)
		var r0 := Adventure._region_of(_ck(Adventure._home(st)))
		for dy in range(-5, 6):
			for dx in range(-5, 6):
				var t := Adventure.region_town(st, r0 + Vector2i(dx, dy))
				if t != Adventure.NO_TOWN and Adventure.assault_planned(st, t):
					found = {"st": st, "t": t}
					break
			if not found.is_empty():
				break
		if not found.is_empty():
			break
	check(not found.is_empty(), "some towns are found under attack")
	if found.is_empty():
		return
	var st: Dictionary = found.st
	var t: Vector2i = found.t
	check(not Adventure.assault_planned(st, Adventure.first_town(st)), "never the first town")
	var key := "%d,%d" % [t.x, t.y]
	var a := Adventure.ASSAULT_CHUNKS[0] as Vector2i
	var ch := MapStream.chunk(st, t.x + a.x, t.y + a.y)
	var g := Adventure.assault_group(st, t + a, ch)
	check(g.get("begun", false) and Adventure.assault_state(st, t) == "on", "the attack begins as the town comes onto the map")
	check(not g.foes.is_empty() and g.foes.all(func(f): return str(f.get("assault", "")) == key), "attackers in its streets (%d)" % g.foes.size())
	var band := GameCalendar.raid_theme(str(Adventure.assault_rec(st, t).band))
	check(g.foes.all(func(f): return str(f.mid) in band.get("mids", []) or str(f.mid) == "bandit"), "all of one band (%s)" % str(band.get("name", "")))
	check(not g.fires.is_empty(), "its houses burn (%d fires)" % g.fires.size())
	var again := Adventure.assault_group(st, t + a, ch)
	check(again.foes.is_empty() and again.fires.is_empty(), "each chunk only once")
	var calm := Adventure.assault_group(st, t, MapStream.chunk(st, t.x, t.y))
	check(calm.foes.is_empty() and not calm.fires.is_empty(), "the other chunks burn, without attackers")
	# A town already visited is never found under attack.
	var st2: Dictionary = st.duplicate(true)
	st2.erase("assaults")
	st2.visited = [key]
	check(Adventure.assault_group(st2, t + a, ch).foes.is_empty() and Adventure.assault_state(st2, t) == "", "a town the party knows is never attacked")
	check(MapStream.clean(JSON.parse_string(JSON.stringify(st))).get("assaults", {}).get(key, {}).get("s", "") == "on", "the attack is saved with the map")
	# In play: the captain's call, then the town saved.
	var ctx := _session_near_town()
	var eng: CombatEngine = Session.engine
	var s: Dictionary = Session.state
	var ft := Adventure.first_town(s.stream)
	var fk := "%d,%d" % [ft.x, ft.y]
	s.stream.assaults = {fk: {"s": "on", "band": "goblins", "seen": [], "groups": 1, "quest": ""}}
	var hero: Dictionary = eng.all_combatants().filter(func(c): return c.kind == "pc")[0]
	var raider := Session.add_monster("goblin", _free_near(hero.pos + Vector2i(-8, 0)))
	eng.C(raider).assault = fk
	s.props.append({"k": "blaze", "x": 1, "y": 1, "assault": fk})
	var lines := Adventure.assault_tick(eng)
	var dq: Array = Quests.list(s).filter(func(q): return str(q.get("kind", "")) == "defend")
	check(dq.size() == 1 and str(dq[0].status) == "active" and str(dq[0].target.assault) == fk, "the watch captain calls for help: the defence quest is under way")
	check(lines.any(func(l): return "📯" in str(l)), "and the call is in the log")
	check(Quests.level_text(dq[0]) != "", "with a recommended level")
	Adventure.assault_tick(eng)
	check(Quests.list(s).filter(func(q): return str(q.get("kind", "")) == "defend").size() == 1, "only once")
	s.stream.assaults[fk].groups = 2
	Adventure.assault_tick(eng)
	check(Adventure.assault_state(s.stream, ft) == "on", "not saved while an attacker stands")
	eng.C(raider).hp = 0
	eng.C(raider).dead = true
	var won := Adventure.assault_tick(eng)
	check(Adventure.assault_state(s.stream, ft) == "won" and won.any(func(l): return "is saved" in str(l)), "the town is saved when the last attacker falls")
	check(not s.props.any(func(p): return str(p.get("assault", "")) == fk), "the fires go out")
	check(Adventure.town_friend(s.stream, ft), "and the town counts the party as friends")
	Quests.update(eng)
	check(str(dq[0].status) == "ready", "the defence quest is ready to hand in")
	check(str(dq[0].at[0]).ends_with(":captain"), "to the captain of the watch")

# ================================================================ quests

func _quests() -> void:
	print("== quests: levels, unexplored ground, set pieces")
	check(Quests.level_text({"auto": true, "danger": 3}) == "Recommended level 3", "a quest says the level it's for")
	check("deadly" in Quests.level_text({"auto": true, "danger": 5}, 2), "and warns when it's far beyond the party")
	check("hard" in Quests.level_text({"auto": true, "danger": 3}, 2), "or a stretch")
	check(Quests.level_text({"auto": false, "danger": 1}) == "", "the DM's own quests show none")
	# Quarry never in explored ground.
	var st := _stream(8)
	var c := Vector2(Adventure.first_town(st) * MapStream.CHUNK) + Vector2(20, 20)
	var spawned: Array = []
	for dy in range(-4, 5):
		for dx in range(-4, 5):
			var ck := _ck(c) + Vector2i(dx, dy)
			spawned.append("%d,%d" % [ck.x, ck.y])
	st.spawned = spawned
	var rng := RandomNumberGenerator.new()
	var in_explored := 0
	var in_watch := 0
	var own := Adventure.watch_rect(st, Adventure.first_town(st))
	for i in 30:
		rng.seed = i
		var wp := Quests._wild_spot_at(st, c, rng, 28.0, 50.0)
		if Quests.explored(st, _ck(Vector2(wp))):
			in_explored += 1
		if own.has_point(Vector2(wp)):
			in_watch += 1
	check(in_explored == 0, "quest quarry is put in ground the party hasn't explored (%d of 30 weren't)" % in_explored)
	check(in_watch == 0, "never within the giving town's watch (%d)" % in_watch)
	# Camps.
	var q := {"id": "q9", "target": {"mids": [["bandit", 3], ["bandit_captain", 1]]}}
	var props := Quests.camp_props(q, Vector2i(20, 20), func(_p): return true)
	var ks: Array = props.map(func(p): return str(p.k))
	check("fire" in ks and "tent" in ks, "bandits hole up in a camp (%s)" % str(ks))
	check(Quests.camp_name(q) == "Bandit camp", "named on the map (%s)" % Quests.camp_name(q))
	var q2 := {"id": "q10", "target": {"mids": [["giant_spider", 2]]}}
	check("web" in Quests.camp_props(q2, Vector2i(20, 20), func(_p): return true).map(func(p): return str(p.k)), "spiders in webs")
	check(Quests.camp_props(q, Vector2i(20, 20), func(_p): return false).is_empty(), "nothing where there's no room")
	# Farmers and innkeepers send the party to a den or a farmstead when one is near (Sites).
	var site_quests := 0
	var all := 0
	for seed_n in range(1, 16):
		Session.start_offline("DM", 20, 12)
		var m := MapGenerator.generate({"terrain": "forest", "seed": seed_n, "w": 40, "h": 30, "adventure": true, "include_monsters": false})
		Session.request({"type": "dm_load_map", "map": m})
		var s: Dictionary = Session.state
		var t := Adventure.first_town(s.stream)
		for role in ["farmer", "innkeeper"]:
			var o := Quests.town_npc(s.stream, t, role)
			o.k = "npc"
			var gq := Quests.generate(s, o)
			if gq.is_empty():
				continue
			all += 1
			if str(gq.get("target", {}).get("site", "")) != "":
				site_quests += 1
				check(int(gq.danger) >= 1 and str(gq.get("goal", "")) != "", "a site quest has a level and a goal (%s)" % str(gq.title))
	print("     %d of %d farm and inn quests go to a den, farmstead or caravan" % [site_quests, all])
	check(site_quests >= 1, "some quests send the party to a set piece (%d of %d)" % [site_quests, all])
