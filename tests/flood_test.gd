extends Node
## PathFlood (CombatEngine.flood, behind reachable / route) must give exactly what the heap-and-Dictionary search it
## replaced on 2026-12-17 gave: the same squares in the same order (callers break ties by that order), the same
## costs, "from" links, "occupied" and "squeeze". The old search is kept in tests/helpers/heap_search.gd (verbatim).
## Random maps exercise every rule it has: walls, difficult ground, water, pits, every creature size (squeezing),
## fliers high and low, water-only swimmers, doors a monster opens (open, locked, secret), known traps, NPCs,
## difficult / thorn / Wall of Force / Forcecage zones, difficult auras, fear, crawling, Mobile after a Dash,
## pass_walls / pass_creatures / no_fly / fly, Halfling Nimbleness, free action, water walking, winter boots on snow,
## Land's Stride, a climb out of a dug pit, riders (controlled and independent mounts), goals in and out of fights.
## Also: route(c, budget, dest).path_to(dest) gives the old path_to(c, dest, reachable(c, budget, dest)), with the
## same cost and squeeze at every step, including where route() skips the search (a wall, someone standing there).
## Run: Godot --headless --path . res://tests/flood_test.tscn   (exit code 1 on failure)

const HeapSearch = preload("res://tests/helpers/heap_search.gd")

var errors := 0
var checks := 0
var eng: CombatEngine
var rng := RandomNumberGenerator.new()

func fail(what: String) -> void:
	errors += 1
	if errors <= 25:
		print("  FAIL ", what)

# ---------------------------------------------------------------- comparing

func same(a: Dictionary, b: Dictionary) -> String:
	if a.size() != b.size():
		return "size %d vs %d" % [a.size(), b.size()]
	var ka: Array = a.keys()
	var kb: Array = b.keys()
	for i in ka.size():
		if ka[i] != kb[i]:
			return "order: entry %d is %s vs %s" % [i, str(ka[i]), str(kb[i])]
		var x: Dictionary = a[ka[i]]
		var y: Dictionary = b[kb[i]]
		if x.size() != y.size() or int(x.cost) != int(y.cost) or x.from != y.from or bool(x.occupied) != bool(y.occupied) \
				or bool(x.get("squeeze", false)) != bool(y.get("squeeze", false)):
			return "at %s: %s vs %s" % [str(ka[i]), str(x), str(y)]
	return ""

## How often each rule was in play in a search that was compared (each must be, or the comparison proves little).
var seen := {}

func tally(key: String, on: bool) -> void:
	if on:
		seen[key] = int(seen.get(key, 0)) + 1

func coverage(c: Dictionary, old: Dictionary) -> void:
	var s: Dictionary = eng.s
	var m: Dictionary = c
	if c.has("mount") and not eng.mount_of(c).is_empty():
		tally("rider", true)
		m = eng.steers(c) if not eng.steers(c).is_empty() else c
	tally("squeeze", old.values().any(func(e): return e.get("squeeze", false)))
	tally("occupied", old.values().any(func(e): return e.occupied))
	tally("door opened on the way", old.keys().any(func(q): return eng.cell(q) == EngineBase.WALL))
	tally("known trap", MapObjects.list(s).any(func(o): return MapObjects.is_trap(o) and old.has(o.pos) and MapObjects.avoids(eng, m, o.pos)))
	tally("npc", Quests.npc_cells(s).keys().any(func(q): return old.has(q)))
	tally("thorns", s.in_combat and s.zones.any(func(z): return z.data.has("move_cost") and z.cells.any(func(q): return old.has(q))))
	tally("difficult zone", s.in_combat and s.zones.any(func(z): return z.data.get("difficult", false) and z.cells.any(func(q): return old.has(q))))
	tally("wall of force", s.get("force_on", false) and s.zones.any(func(z): return z.data.get("force", false) and z.cells.any(func(q): return old.has(q + Vector2i(1, 0)))))
	tally("forcecage", s.get("cage_on", false) and s.zones.any(func(z): return z.data.has("forcecage") and z.cells.any(func(q): return old.has(q))))
	tally("aura", s.in_combat and eng.all_combatants().any(func(o): return o.effects.any(func(e): return e.has("aura"))) and old.size() > 1)
	tally("fear", s.in_combat and not eng._fear_sources(m).is_empty() and old.size() > 1)
	tally("crawl", eng._crawling(m) and old.size() > 1)
	tally("mobile dash", s.in_combat and m.get("feats", []).has("mobile") and eng.is_current(m) and old.size() > 1)
	tally("climb out of a pit", MapObjects.DIG.climb_cost(eng, m) > 0 and old.size() > 1)
	tally("high flier", eng.alt(m) > 0 and old.size() > 1)
	tally("water only", eng.water_only(m) and old.size() > 1)
	tally("pass walls", eng.mod_any(m, "pass_walls") and old.size() > 1)
	tally("pass creatures", eng.mod_any(m, "pass_creatures") and old.size() > 1)
	tally("flying", (int(m.get("fly", 0)) > 0 or eng.mod_sum(m, "fly") > 0) and not eng.mod_any(m, "no_fly") and old.size() > 1)
	tally("winter boots", m.get("tags", {}).has("winter_boots") and s.in_combat and old.size() > 1)
	tally("Gargantuan", eng.foot_sz(m) >= 4 and old.size() > 1)

func compare(c: Dictionary, budget: int, goal, what: String) -> void:
	checks += 1
	var old: Dictionary = HeapSearch.reachable(eng, c, budget, goal)
	coverage(c, old)
	var new: Dictionary = eng.reachable(c, budget, goal)
	var d := same(old, new)
	if d != "":
		fail("%s: %s" % [what, d])
	if goal != null:
		checks += 1
		var p_old: Array = eng.path_to(c, goal, old)
		var fl: PathFlood = eng.route(c, budget, goal)
		var p_new: Array = fl.path_to(goal)
		if p_old != p_new:
			fail("%s: route to %s: %s vs %s" % [what, str(goal), str(p_old), str(p_new)])
		else:
			for q in p_old:
				if int(old[q].cost) != fl.cost_at(q) or bool(old[q].get("squeeze", false)) != fl.squeeze_at(q):
					fail("%s: route step %s: %s vs cost %d squeeze %s" % [what, str(q), str(old[q]), fl.cost_at(q), fl.squeeze_at(q)])
					break

# ---------------------------------------------------------------- random worlds

const MONSTERS := ["goblin", "wolf", "orc", "ogre", "hill_giant", "giant_eagle", "owlbear", "quipper", "giant_crab",
	"ancient_white_dragon", "warhorse", "pseudodragon", "giant_spider", "bugbear"]

func rnd_cell(w: int, h: int) -> Vector2i:
	return Vector2i(rng.randi_range(0, w - 1), rng.randi_range(0, h - 1))

func free_cell(w: int, h: int) -> Vector2i:
	for i in 200:
		var p := rnd_cell(w, h)
		if eng.cell(p) != EngineBase.WALL and eng.creature_at(p).is_empty():
			return p
	return Vector2i(0, 0)

func world(seed_: int) -> void:
	rng.seed = seed_
	var w := rng.randi_range(14, 34)
	var h := rng.randi_range(12, 26)
	eng = CombatEngine.new(EngineBase.new_state(w, h))
	var s: Dictionary = eng.s
	var walls := rng.randf_range(0.05, 0.3)
	var cells := PackedByteArray()
	cells.resize(w * h)
	for i in w * h:
		var r := rng.randf()
		cells[i] = EngineBase.WALL if r < walls else (EngineBase.DIFFICULT if r < walls + 0.12 else \
			(EngineBase.WATER if r < walls + 0.17 else (EngineBase.PIT if r < walls + 0.19 else EngineBase.FLOOR)))
	s.cells = cells
	# Snow and ice under some of it (winter boots).
	var ground := PackedByteArray()
	ground.resize(w * h)
	for i in w * h:
		ground[i] = 12 if rng.randf() < 0.3 else 0
	s.ground = ground
	s.zones = []
	s.objects = []
	# Doors in walls (some locked, open, secret), known and hidden traps, NPCs, a dug pit.
	for i in rng.randi_range(0, 6):
		var p := rnd_cell(w, h)
		eng.set_cell(p, EngineBase.WALL)
		var k: String = ["door", "door", "iron_door", "secret_door"][rng.randi_range(0, 3)]
		var o := MapObjects.make(k, p)
		o.id = eng.new_id("o")
		if rng.randf() < 0.25:
			o.locked = true
		if rng.randf() < 0.15:
			o.open = true
		s.objects.append(o)
	for i in rng.randi_range(0, 5):
		var t := MapObjects.make_trap("pit", rnd_cell(w, h))
		t.id = eng.new_id("o")
		t.found = rng.randf() < 0.7
		s.objects.append(t)
	for i in rng.randi_range(0, 3):
		var o := MapObjects.make("npc", rnd_cell(w, h))
		o.id = eng.new_id("o")
		s.objects.append(o)
	# Zones: difficult ground, a wall of thorns, a Wall of Force, a Forcecage.
	var zone_cells := func(n: int) -> Array:
		var out: Array = []
		var c0 := rnd_cell(w, h)
		for j in n:
			out.append(c0 + Vector2i(rng.randi_range(-2, 2), rng.randi_range(-2, 2)))
		return out
	if rng.randf() < 0.5:
		s.zones.append({"id": "z1", "cells": zone_cells.call(10), "data": {"difficult": true}})
	if rng.randf() < 0.4:
		s.zones.append({"id": "z2", "cells": zone_cells.call(8), "data": {"move_cost": 4}})
	if rng.randf() < 0.25:
		s.zones.append({"id": "z3", "cells": zone_cells.call(6), "data": {"force": true}})
		s.force_on = true
	if rng.randf() < 0.2:
		var c0 := rnd_cell(w, h)
		var box: Array = []
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				box.append(c0 + Vector2i(dx, dy))
		s.zones.append({"id": "z4", "cells": box, "data": {"forcecage": "cage"}})
		s.cage_on = true
	# Creatures.
	for i in rng.randi_range(2, 4):
		var pc = CombatantFactory.from_character(eng.new_id("p"), CharacterStore.premades()[rng.randi_range(0, 3)], 1)
		pc.pos = free_cell(w, h)
		s.combatants[pc.id] = pc
	for i in rng.randi_range(3, 7):
		var m = CombatantFactory.from_monster(eng.new_id("m"), MONSTERS[rng.randi_range(0, MONSTERS.size() - 1)])
		if m.is_empty():
			continue
		m.team = "party" if rng.randf() < 0.3 else "enemy"
		m.pos = free_cell(w, h)
		if rng.randf() < 0.15 and int(m.get("fly", 0)) > 0:
			m.alt = 20
		s.combatants[m.id] = m
	var all: Array = eng.all_combatants()
	# A difficult aura on someone (Warding Wind, Investiture of Ice), sometimes sparing allies.
	if rng.randf() < 0.4:
		var o: Dictionary = all[rng.randi_range(0, all.size() - 1)]
		o.effects.append({"name": "Aura", "aura": {"difficult": true, "radius": [5, 10, 15][rng.randi_range(0, 2)], "enemies_only": rng.randf() < 0.5}})
	# A rider on a warhorse (controlled or independent).
	var pcs: Array = all.filter(func(o): return o.kind == "pc")
	if rng.randf() < 0.5 and not pcs.is_empty():
		var horse = CombatantFactory.from_monster(eng.new_id("m"), "warhorse")
		horse.team = pcs[0].team
		horse.pos = pcs[0].pos + Vector2i(1, 0)
		if eng.in_bounds(horse.pos) and not eng._walled(horse.pos, 2) and eng.in_bounds(horse.pos + Vector2i(1, 1)):
			s.combatants[horse.id] = horse
			if not eng.mount_up(pcs[0], horse):
				s.combatants.erase(horse.id)
			elif rng.randf() < 0.3:
				horse.mount_mode = "independent"
	s.order = eng.all_combatants().map(func(o): return o.id)
	s.turn = 0

## Odd things about the mover, picked at random.
func dress(c: Dictionary) -> void:
	var others: Array = eng.all_combatants().filter(func(o): return o.id != c.id)
	if rng.randf() < 0.1:
		c.effects.append({"name": "Kinetic Jaunt", "mods": {"pass_creatures": true}})
	if rng.randf() < 0.08:
		c.effects.append({"name": "Etherealness", "mods": {"pass_walls": true}})
	if rng.randf() < 0.08:
		c.effects.append({"name": "Earthbind", "mods": {"no_fly": true}})
	if rng.randf() < 0.1:
		c.effects.append({"name": "Fly", "mods": {"fly": 60}})
	if rng.randf() < 0.15 and not others.is_empty():
		c.effects.append({"name": "Frightened", "cond": "frightened", "src": others[rng.randi_range(0, others.size() - 1)].id})
	if rng.randf() < 0.15:
		c.effects.append({"name": "Prone", "cond": "prone"})
	if rng.randf() < 0.1:
		c.tags["halfling_nimbleness"] = true
	if rng.randf() < 0.08:
		c.tags["free_action"] = true
	if rng.randf() < 0.08:
		c.tags["water_walk"] = true
	if rng.randf() < 0.1:
		c.tags["winter_boots"] = true
	if rng.randf() < 0.08:
		c.features["lands_stride"] = true
	if rng.randf() < 0.1:
		c.feats = c.get("feats", []) + ["mobile"]
		eng.s.turn = maxi(0, eng.s.order.find(c.id))
		c.turn = c.get("turn", {})
		c.turn.dashes = 1
	if rng.randf() < 0.08 and int(c.get("fly", 0)) > 0:
		c.alt = 15
	if rng.randf() < 0.06:
		c.effects.append({"name": "Enemies Abound", "tag": "enemies_abound"})
	if rng.randf() < 0.1:
		# Down in a dug pit: the first step out costs the climb.
		eng.set_cell(c.pos, EngineBase.PIT)
		var dug := MapObjects.make("dug", c.pos)
		dug.depth = [5, 10, 15][rng.randi_range(0, 2)]
		dug.id = eng.new_id("o")
		eng.s.objects.append(dug)

func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	print("== reachable() gives what the old search gave, entry for entry")
	for seed_ in 70:
		world(1000 + seed_)
		var movers: Array = eng.all_combatants()
		for c in movers:
			var undo: Dictionary = c.duplicate(true)
			dress(c)
			var w: int = eng.s.w
			var h: int = eng.s.h
			for fight in [true, false]:
				eng.s.in_combat = fight
				for budget in ([0, 5, 30, 60, 120] if fight else [30, 9999]):
					compare(c, budget, null, "world %d, %s, %s, %d ft" % [seed_, c.name, "fight" if fight else "exploring", budget])
				# Goals: somewhere random (often a wall or out of reach), and squares it can reach.
				var b: int = 60 if fight else 9999
				var reach: Dictionary = eng.reachable(c, b)
				var goals: Array = [rnd_cell(w, h), rnd_cell(w, h), c.pos]
				var keys: Array = reach.keys()
				for i in 3:
					if not keys.is_empty():
						goals.append(keys[rng.randi_range(0, keys.size() - 1)])
				for g in goals:
					compare(c, b, g, "world %d, %s, %s, goal %s" % [seed_, c.name, "fight" if fight else "exploring", str(g)])
			# Put the creature back as it was for the next mover.
			for k in undo:
				c[k] = undo[k]
	print("  %d comparisons in %.1f s" % [checks, (Time.get_ticks_msec() - t0) / 1000.0])
	print("== every rule was in play")
	for k in ["rider", "squeeze", "occupied", "door opened on the way", "known trap", "npc", "thorns", "difficult zone",
			"wall of force", "forcecage", "aura", "fear", "crawl", "mobile dash", "climb out of a pit", "high flier",
			"water only", "pass walls", "pass creatures", "flying", "winter boots", "Gargantuan"]:
		var n: int = int(seen.get(k, 0))
		print("  %-24s %d searches" % [k, n])
		if n == 0:
			fail("no search had %s in play" % k)
	print("FLOOD DONE errors=%d" % errors)
	get_tree().quit(1 if errors > 0 else 0)
