extends Node
## Seasons on the ground (Adventure, world generation 8; MapStream "seasons on the ground"): snow on open ground
## in winter, lakes freezing out from their shores (solid, thin and rare cracked ice, lakes differing), autumn
## leaves, spring mud and flowers; breaking ice like an object (a sword, an arrow, a cantrip), the chain of cracked
## ice, falling in (prone); and the ground on the map repainted when the calendar's season turns.
## Run: Godot --headless --path . res://tests/season_ground_test.tscn [-- <seed>]

var errors := 0
var seed0 := 1

func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		errors += 1
		print("  FAIL ", what)

func _ready() -> void:
	for a in Array(OS.get_cmdline_user_args()):
		if str(a).is_valid_int():
			seed0 = int(a)
	_looks()
	_ice_kinds()
	_breaking()
	_turning()
	Session.leave()
	print("season_ground_test: %d failure(s)" % errors)
	get_tree().quit(1 if errors > 0 else 0)

func _stream(seed: int, terrain := "forest") -> Dictionary:
	var m := MapGenerator.generate({"terrain": terrain, "seed": seed, "w": 40, "h": 30, "adventure": true, "include_monsters": false,
		"party": [{"level": 3}, {"level": 3}, {"level": 3}, {"level": 3}]})
	var st: Dictionary = m.stream
	st.psize = 4
	return st

func _count(ch: Dictionary, code: int) -> int:
	var n := 0
	for v in ch.ground:
		if v == code:
			n += 1
	return n

# ================================================================ the look of each season

func _looks() -> void:
	print("== the look of each season")
	var st := _stream(seed0)
	check(MapStream.season_on(st), "a new adventure shows the seasons on its ground")
	# Chunks of open country (no town), some with lakes.
	var chunks: Array = []
	var lake_chunks: Array = []
	for cy in range(-10, 11):
		for cx in range(-10, 11):
			var ck := Vector2i(cx, cy)
			if Adventure.chunk_terrain(st, ck) != "forest" or Adventure.site_of(st, ck) != "":
				continue
			if chunks.size() < 12:
				chunks.append(ck)
			st.season = 1
			var ch := MapStream.chunk(st, cx, cy)
			var lake := 0
			for v in ch.cells:
				if v == EngineBase.WATER:
					lake += 1
			if lake >= 20 and lake_chunks.size() < 10:
				lake_chunks.append(ck)
	check(chunks.size() >= 6 and lake_chunks.size() >= 2, "forest chunks to look at (%d, %d with water)" % [chunks.size(), lake_chunks.size()])
	var totals := {}
	for sea in 4:
		st.season = sea
		var t := {"snow": 0, "ice": 0, "leaf": 0, "mud": 0, "bloom": 0, "thin": 0, "brittle": 0, "water": 0}
		for ck in chunks + lake_chunks:
			var ch := MapStream.chunk(st, ck.x, ck.y)
			t.snow += _count(ch, MapGenerator.G_SNOW)
			t.ice += _count(ch, MapGenerator.G_ICE)
			t.leaf += _count(ch, MapGenerator.G_AUTUMN)
			t.mud += _count(ch, MapGenerator.G_MUD)
			t.bloom += _count(ch, MapGenerator.G_BLOOM)
			for v in ch.cells:
				if v == EngineBase.WATER:
					t.water += 1
			for o in ch.objects:
				if str(o.k) == "thin_ice":
					t.thin += 1
				elif str(o.k) == "brittle_ice":
					t.brittle += 1
		totals[sea] = t
		print("     %s: %s" % [["spring", "summer", "autumn", "winter"][sea], str(t)])
	check(totals[1].snow == 0 and totals[1].ice == 0 and totals[1].leaf == 0 and totals[1].mud == 0 and totals[1].bloom == 0, "summer: the land as it is")
	check(totals[3].snow > 1000, "winter: snow lies on the open ground (%d squares)" % totals[3].snow)
	check(totals[3].ice > 20 and totals[3].water < totals[1].water, "winter: lakes freeze at the edges (%d ice squares; water %d → %d)" % [totals[3].ice, totals[1].water, totals[3].water])
	check(totals[3].water > 0, "but not all the way across: open water in the middle")
	check(totals[3].thin + totals[3].brittle > 0 and totals[3].thin + totals[3].brittle < totals[3].ice, "some of the ice is thin (an object that breaks), some solid")
	check(totals[2].leaf > 1000 and totals[2].snow == 0, "autumn: fallen leaves over the woods (%d squares)" % totals[2].leaf)
	check(totals[0].mud > 0 and totals[0].bloom > 0, "spring: mud and flowers")
	# The ice: only near a shore, a difficult square; thin ice sits over water.
	st.season = 3
	var far := 0
	var bad_cell := 0
	var bad_obj := 0
	for ck in lake_chunks:
		var ch := MapStream.chunk(st, ck.x, ck.y)
		var C := MapStream.CHUNK
		for y in C:
			for x in C:
				if ch.ground[y * C + x] != MapGenerator.G_ICE:
					continue
				if ch.cells[y * C + x] != EngineBase.DIFFICULT:
					bad_cell += 1
				var shore := false
				for dy in range(-MapStream.ICE_EDGE, MapStream.ICE_EDGE + 1):
					for dx in range(-MapStream.ICE_EDGE, MapStream.ICE_EDGE + 1):
						var q := Vector2i(x + dx, y + dy)
						if q.x < 0 or q.y < 0 or q.x >= C or q.y >= C:
							shore = true   # (the next chunk's shore; not checked here)
						elif ch.ground[q.y * C + q.x] != MapGenerator.G_ICE and ch.cells[q.y * C + q.x] != EngineBase.WATER:
							shore = true
				if not shore:
					far += 1
		for o in ch.objects:
			if str(o.k) in ["thin_ice", "brittle_ice"]:
				if int(o.get("under", -1)) != EngineBase.WATER or ch.ground[int(o.y) * C + int(o.x)] != MapGenerator.G_ICE:
					bad_obj += 1
	check(far == 0, "ice only within %d squares of a shore" % MapStream.ICE_EDGE)
	check(bad_cell == 0, "ice is difficult terrain anyone can walk on")
	check(bad_obj == 0, "thin and cracked ice are objects on ice squares, with water under them")
	# The arctic is snowy all year: winter adds no snow there.
	var ast := _stream(seed0 + 1, "arctic")
	var arc := Vector2i(999, 999)
	for cy in range(-4, 5):
		for cx in range(-4, 5):
			if arc.x == 999 and Adventure.land_terrain(ast, Vector2i(cx, cy)) == "arctic" and Adventure.site_of(ast, Vector2i(cx, cy)) == "" and Adventure.chunk_terrain(ast, Vector2i(cx, cy)) == "arctic":
				arc = Vector2i(cx, cy)
	if arc.x != 999:
		ast.season = 1
		var summer := MapStream.chunk(ast, arc.x, arc.y)
		ast.season = 3
		var winter := MapStream.chunk(ast, arc.x, arc.y)
		check(summer.ground == winter.ground, "the arctic looks the same in every season")
	# Older worlds keep their ground.
	var old := _stream(seed0)
	old.gen = 7
	old.season = 3
	var ock: Vector2i = chunks[0]
	var o3 := MapStream.chunk(old, ock.x, ock.y)
	check(_count(o3, MapGenerator.G_SNOW) == 0, "a world made before generation 8 shows no season on its ground")

# ================================================================ lakes differ

func _ice_kinds() -> void:
	print("== lakes differ")
	var st := _stream(seed0 + 2)
	var all := {"solid": 0, "thin": 0, "brittle": 0}
	var blocks := {"solid": 0, "thin": 0, "mixed": 0}
	# 60 × 60-square patches standing in for lakes.
	for by in range(-8, 8):
		for bx in range(-8, 8):
			var k := {"solid": 0, "thin": 0, "brittle": 0}
			for i in 40:
				var x := bx * 60 + (i * 37) % 60
				var y := by * 60 + (i * 23) % 60
				var v := MapStream.ice_kind(st, x, y)
				k[v] += 1
				all[v] += 1
			var thin := int(k.thin) + int(k.brittle)
			if thin <= 4:
				blocks.solid += 1
			elif thin >= 36:
				blocks.thin += 1
			else:
				blocks.mixed += 1
	var tot := float(all.solid + all.thin + all.brittle)
	print("     squares: %s; patches: %s" % [str(all), str(blocks)])
	check(blocks.solid > 0, "some lakes freeze solid (no breakable ice)")
	check(blocks.thin > 0, "some are all breakable ice")
	check(blocks.mixed > blocks.solid and blocks.mixed > blocks.thin, "most are a mix")
	check(all.brittle > 0 and all.brittle / tot < 0.15, "cracked ice that breaks in a chain is rare (%.1f%%)" % (all.brittle / tot * 100.0))
	check(MapStream.ice_kind(st, 123, -456) == MapStream.ice_kind(st, 123, -456), "the same square is always the same ice")

# ================================================================ breaking the ice

func _ice(eng: CombatEngine, k: String, p: Vector2i) -> Dictionary:
	var s: Dictionary = eng.s
	s.cells[p.y * int(s.w) + p.x] = EngineBase.DIFFICULT
	var o := MapObjects.make(k, p, EngineBase.WATER)
	o.id = eng.new_id("o")
	MapObjects.list(s).append(o)
	return o

func _act(eng: CombatEngine, c: Dictionary, id: String) -> Dictionary:
	for a in eng.get_actions(c):
		if str(a.id) == id:
			return a
	return {}

func _breaking() -> void:
	print("== breaking the ice")
	Session.start_offline("DM", 20, 12)
	var heroes: Array = []
	for pm in CharacterStore.premades():
		heroes.append(pm)
	for i in mini(4, heroes.size()):
		Session.add_character(heroes[i], 1)
	var m := MapGenerator.generate({"terrain": "forest", "seed": seed0 + 5, "w": 60, "h": 40, "adventure": true, "adventure_start": "classic", "include_monsters": false,
		"obstacles": 0.0, "cover": 0.0, "difficult": 0.0, "water": 0.0, "pits": 0.0, "interactables": 0.0, "light": "bright", "endless_max": 140})
	Session.request({"type": "dm_load_map", "map": m})
	var eng: CombatEngine = Session.engine
	var s: Dictionary = Session.state
	var pcs: Array = eng.all_combatants().filter(func(c): return c.kind == "pc")
	var a: Dictionary = pcs[0]
	var b: Dictionary = pcs[1]
	# A strip of open ground to work on.
	var y0 := 20
	for x in range(10, 40):
		for y in range(y0 - 2, y0 + 3):
			s.cells[y * int(s.w) + x] = EngineBase.FLOOR
			for o in MapObjects.at(s, Vector2i(x, y)):
				MapObjects.list(s).erase(o)
			var cr: Dictionary = eng.creature_at(Vector2i(x, y))
			if not cr.is_empty() and cr.kind != "pc":
				Session._remove_creature(cr)
	for c in pcs:
		c.pos = Vector2i(2 + pcs.find(c), 2)
	# No wandering group may spot the party and start a fight mid-test: clear every monster on the map.
	for cr in eng.all_combatants().filter(func(c): return c.kind != "pc"):
		Session._remove_creature(cr)
	if s.in_combat:
		eng.end_combat()
	# ---- thin ice, a sword
	var ice := _ice(eng, "thin_ice", Vector2i(21, y0))
	a.pos = Vector2i(20, y0)
	b.pos = Vector2i(21, y0)
	check(eng.cell(ice.pos) == EngineBase.DIFFICULT and MapObjects.destructible(ice), "thin ice: a difficult square, an object that can be broken (AC %d, %d HP)" % [MapObjects.ac_of(ice), int(ice.hp)])
	var smash := _act(eng, a, "obj_smash")
	check(not smash.is_empty(), "beside it, %s can Attack Object" % str(a.name))
	s.log.clear()
	for i in 30:
		if not ice in MapObjects.list(s):
			break
		a.turn = {}
		eng.execute(a.id, "obj_smash", {"cell": ice.pos})
	check(not ice in MapObjects.list(s), "hit hard enough, the ice breaks")
	check(eng.cell(Vector2i(21, y0)) == EngineBase.WATER, "leaving open water")
	check(eng.has_cond(b, "prone"), "%s, standing on it, falls in and is knocked prone" % str(b.name))
	check(s.log.any(func(t): return "drops through the ice" in str(t)), "the log says so")
	eng.remove_effects_where(b, func(e): return e.get("cond", "") == "prone")
	# ---- an arrow or a thrown weapon
	var ice2 := _ice(eng, "thin_ice", Vector2i(30, y0))
	b.pos = Vector2i(14, y0)
	a.pos = Vector2i(20, y0 + 1)
	var shooter := {}
	for c in pcs:
		if not _act(eng, c, "obj_shoot").is_empty():
			shooter = c
			break
	check(not shooter.is_empty(), "someone can shoot or throw at it (%s)" % str(shooter.get("name", "")))
	if not shooter.is_empty():
		shooter.pos = Vector2i(24, y0 - 1)
		# Every try starts with the whole kit: a hero whose only ranged weapon is one thrown dagger has nothing left
		# to throw after a miss.
		var kit: Array = shooter.inventory.duplicate(true)
		var atks: Array = shooter.attacks.duplicate(true)
		for i in 40:
			if not ice2 in MapObjects.list(s):
				break
			shooter.turn = {}
			shooter.inventory = kit.duplicate(true)
			shooter.attacks = atks.duplicate(true)
			eng.execute(shooter.id, "obj_shoot", {"cell": ice2.pos})
		check(not ice2 in MapObjects.list(s), "a ranged attack breaks it too")
	# ---- a cantrip
	var caster := {}
	for c in pcs:
		if not MapObjects._cantrip_attack(eng, c).is_empty():
			caster = c
			break
	if caster.is_empty():
		# Give one of them Fire Bolt.
		caster = pcs[2] if pcs.size() > 2 else a
		caster.casting = caster.get("casting", []) + [{"name": "Test", "ability": "int", "attack": 5, "dc": 13, "spells": ["fire_bolt"]}]
	var cant := MapObjects._cantrip_attack(eng, caster)
	check(not cant.is_empty() and bool(cant.spell_attack), "%s has a spell-attack cantrip to use on objects: %s" % [str(caster.name), str(cant.get("name", ""))])
	var ice3 := _ice(eng, "thin_ice", Vector2i(34, y0))
	caster.pos = Vector2i(34, y0 - 2)
	var ca := _act(eng, caster, "obj_cantrip")
	check(not ca.is_empty() and str(ca.cost) == "action", "Cantrip at Object: the caster's action")
	for i in 40:
		if not ice3 in MapObjects.list(s):
			break
		caster.turn = {}
		eng.execute(caster.id, "obj_cantrip", {"cell": ice3.pos})
	check(not ice3 in MapObjects.list(s), "a cantrip breaks the ice")
	var hi := caster.duplicate(true)
	hi.cl = 11
	var c11 := MapObjects._cantrip_attack(eng, hi)
	check(not c11.is_empty() and str(c11.damage[0].dice) != str(cant.damage[0].dice) or str(cant.name) == "Eldritch Blast", "a cantrip's damage grows with level (%s at 11th)" % str(c11.get("damage", [])))
	# ---- cracked ice: a chain
	var chain: Array = []
	for x in range(12, 18):
		chain.append(_ice(eng, "brittle_ice", Vector2i(x, y0 + 2)))
	var lone := _ice(eng, "brittle_ice", Vector2i(12, y0 - 2))   # not touching the rest
	var plain := _ice(eng, "thin_ice", Vector2i(18, y0 + 2))     # thin ice beside it doesn't go
	b.pos = Vector2i(17, y0 + 2)
	s.log.clear()
	MapObjects.damage(eng, chain[0], [{"amount": 50, "type": "fire"}])
	check(chain.all(func(o): return not o in MapObjects.list(s)), "break one square of cracked ice and every square touching it goes, in a chain")
	check(range(12, 18).all(func(x): return eng.cell(Vector2i(x, y0 + 2)) == EngineBase.WATER), "all of it open water")
	check(lone in MapObjects.list(s) and plain in MapObjects.list(s), "cracked ice not touching it, and thin ice beside it, stay")
	check(eng.has_cond(b, "prone"), "%s, at the far end, falls in too" % str(b.name))
	check(s.log.any(func(t): return "in a chain" in str(t)), "the log tells of the chain")
	# A flying monster over it doesn't fall.
	var bat_ice := _ice(eng, "thin_ice", Vector2i(36, y0 + 2))
	var flier: Dictionary = eng.C(Session.add_monster("giant_bat" if Data.monsters.has("giant_bat") else "stirge", Vector2i(36, y0 + 2)))
	if not flier.is_empty():
		MapObjects.damage(eng, bat_ice, [{"amount": 50, "type": "fire"}])
		check(not eng.has_cond(flier, "prone"), "a flying monster over the ice doesn't fall in")
		Session._remove_creature(flier)

# ================================================================ the season turns

func _turning() -> void:
	print("== the season turns on the map")
	var eng: CombatEngine = Session.engine
	var s: Dictionary = Session.state
	var st: Dictionary = s.stream
	# Start in summer, with the ground made for it.
	MapStream.reseason(eng, 1)
	var n := MapStream.reseason(eng, 3)
	var snow := 0
	for v in s.ground:
		if v == MapGenerator.G_SNOW:
			snow += 1
	check(n > 0 and snow > 0, "winter comes: the ground on the map is repainted (%d squares, %d of snow)" % [n, snow])
	check(MapStream.season_of(st) == 3, "and the stream remembers the season")
	check(MapStream.reseason(eng, 3) == 0, "turning to the same season changes nothing")
	var back := MapStream.reseason(eng, 1)
	var snow2 := 0
	for v in s.ground:
		if v == MapGenerator.G_SNOW:
			snow2 += 1
	check(back > 0 and snow2 == 0, "summer again: the snow is gone")
	check(not MapObjects.list(s).any(func(o): return str(o.k) in ["thin_ice", "brittle_ice"] and int(eng.cell(o.pos)) == EngineBase.WATER), "no ice objects left on open water")
	# The Session turns it from the calendar.
	GameCalendar.ensure(s)
	var cal: Dictionary = GameCalendar.cal_of(s)
	var days := GameCalendar.season_days(s)
	s.log.clear()
	s.clock = int(s.get("clock", 0)) + days * 2 * 24 * GameCalendar.HOUR
	var sea := GameCalendar.season(s)
	Session._season_check(eng.events)
	check(MapStream.season_of(st) == sea, "the Session follows the calendar's season (%d)" % sea)
	check(s.log.any(func(t): return str(t) == str(Session.SEASON_GROUND[sea])), "and the log says how the land looks: %s" % str(Session.SEASON_GROUND[sea]).substr(0, 80))
	check(MapStream.clean(st).get("season", -1) == sea, "the season is kept through a save")
