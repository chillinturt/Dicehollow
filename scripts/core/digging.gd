extends RefCounted
## Building II (armory chat 26): digging and earthworks. Holes, trenches, pits, tunnels and buried caches, dug with a
## shovel or a miner's pick, and the shaping spells that change the same squares.
##
## Rules used (the 2014 books give no digging speed, so it is a house rule: poll answer):
##   * One 5-ft cube of earth, sand or snow takes 1 hour with a shovel; stone takes 4 hours with a miner's pick (a pick
##     digs earth at the earth's pace). Helpers within 10 ft carrying a tool that works the ground divide the time.
##     Digging happens out of fights only, and like a rest it needs no enemy in sight (Adventure.rest_problem).
##   * The first cube makes a trench 5 ft deep: difficult terrain, and half cover (+2) against attacks from anyone
##     who isn't next to it or in a trench too. A second cube makes a pit (10 ft and deeper): falling in follows the
##     PHB (1d6 per 10 ft, prone), and climbing out costs 2 ft of movement a foot (PHB climbing), at most the whole
##     move. Below 10 ft lies stone: digging deeper takes the pick.
##   * A pit can be filled again (1 hour a cube), or covered over as a hidden pit trap (10 minutes, DC = the coverer's
##     Wisdom (Survival) check, at least 10): it catches anyone but the party, which knows where it is.
##   * Tunnels: a wall of rock, stone, ice or earth becomes a passage (stone 4 hours, earth 1 hour). A timber, palisade
##     or masonry wall in a town is tunnelled under at the pace of the ground; poll: the town notices on a failed group
##     Stealth check (DC 15 by day, 12 at night), and fines the party as for breaking the wall (Breakable.town_fine).
##   * Poll: a shaft dug SHAFT_FT down on the surface breaks into the Upper Underdark: it becomes a way down (a
##     crossing, Realms.crossings_from "h:" keys, kept in stream.shafts for both ends).
##   * Buried caches: bury a chest's worth of things (a hole, then the party's storage window), fill it in, dig it up
##     later. Some minor sites hide one (Sites.paint): freshly turned earth, found by passive Perception or Search.
##   * Spells (cast like any spell; their changes simply stay): Mold Earth (XGtE: dig, fill or roughen a 5-ft cube of
##     loose earth, as an action), Move Earth (a 40-ft square of soil: trench it, fill it, or level earth banks),
##     Stone Shape (a 5-ft cube of stone: open a passage, raise a stone wall, fill a pit), Transmute Rock (XGtE: a 40-ft
##     cube of rock to mud or back), Shape Water (freeze a 5-ft cube of water for 1 hour: a path across), Passwall (a
##     passage up to 20 ft deep for 1 hour; whoever is inside when it closes is pushed out).
## Lasting changes: dug squares are MapObjects "dug" objects (cell PIT or DIFFICULT by depth), tunnels and mud are
## DetailPaint terrain edits with a mark (Breakable.MARK_PROP), so they come back the same after streaming and
## reloads. The DM's "Changeable world" switch (Breakable.on) turns all of it off. Quiet by default: the Build entry
## (HotbarPlan group "build", in the More fold) appears only for a character carrying a shovel or a miner's pick.

const BRK := preload("res://scripts/core/breakable.gd")
const FLOOR := EngineBase.FLOOR
const WALL := EngineBase.WALL
const DIFFICULT := EngineBase.DIFFICULT
const WATER := EngineBase.WATER
const PIT := EngineBase.PIT

const CUBE_EARTH := 600      # rounds: 1 hour for a 5-ft cube of earth (poll)
const CUBE_STONE := 2400     # rounds: 4 hours for a 5-ft cube of stone (poll)
const COVER_ROUNDS := 100    # 10 minutes to hide a pit under branches and earth
const TRENCH_FT := 5
const SOIL_FT := 10          # earth lies this deep; stone below
const SHAFT_FT := 120        # poll: dug this deep on the surface, a shaft breaks into the Upper Underdark
const HELP_FT := 10
const SPELL_HOUR := 600
const PASSWALL_DEPTH := 4    # squares (20 ft)
const STEALTH_DC := [15, 12] # a town notices tunnelling: by day, at night
const TOOLS := {"pick_miners": ["earth", "stone"], "shovel": ["earth"]}
const SHAPING := ["mold_earth", "move_earth", "stone_shape", "transmute_rock", "shape_water", "passwall"]
const VERBS := ["bld_dig", "bld_shaft", "bld_fill", "bld_cover", "bld_bury"]
## What a press of the Build entry offers (HotbarPlan).
const VERB_LABELS := {"bld_dig": "Dig (a hole, deeper, or a tunnel)", "bld_shaft": "Dig a shaft down to the Underdark",
	"bld_fill": "Fill in", "bld_cover": "Cover a pit (a hidden trap)", "bld_bury": "Bury a cache"}
## Floors by ground byte: "earth" (a shovel digs it), "stone" (a pick), "" (no digging: planks, rugs, ice, lava).
const GROUND_SOIL := {MapGenerator.G_PLANK: "", MapGenerator.G_COBBLE: "stone", MapGenerator.G_DIRT: "earth", MapGenerator.G_FLAG: "stone",
	MapGenerator.G_GRASS: "earth", MapGenerator.G_RUG: "", MapGenerator.G_STRAW: "earth", MapGenerator.G_LEAF: "", MapGenerator.G_SAND: "earth",
	MapGenerator.G_ROAD: "earth", MapGenerator.G_SNOW: "earth", MapGenerator.G_ICE: "", MapGenerator.G_AUTUMN: "earth", MapGenerator.G_BLOOM: "earth",
	MapGenerator.G_MUD: "earth", MapGenerator.G_ASH: "earth", MapGenerator.G_LAVA: "", MapGenerator.G_FUNGUS: "stone", MapGenerator.G_CRYSTAL: "stone",
	MapGenerator.G_BASALT: "stone", MapGenerator.G_FEY: "earth", MapGenerator.G_TWILIGHT: "earth"}
## A map theme's own floor.
const THEME_SOIL := {"forest": "earth", "swamp": "earth", "village": "earth", "glade": "earth", "snow": "earth", "beach": "earth",
	"cave": "stone", "badlands": "stone", "stone": "stone", "dwarfhold": "stone", "ruins": "stone", "tavern": ""}
## Wall materials (Breakable) a tunnel goes through, and what it digs like. Trees and iron don't take a tunnel.
const WALL_DIG := {"rock": "stone", "stone": "stone", "ice": "stone", "earth": "earth", "palisade": "earth", "wood": "earth", "hedge": "earth"}
## Shaping-spell choices (CombatEngine spell actions: choice_key "mode").
const SPELL_CHOICES := {
	"mold_earth": [["dig", "Excavate: dig the cube out (a trench, or 5 ft deeper)"], ["fill", "Fill: pour the earth back into a hole"],
		["rough", "Difficult terrain for 1 hour (or smooth rough earth)"]],
	"move_earth": [["trench", "Trench the 40-ft square (soil only)"], ["fill", "Fill every hole in it"], ["level", "Level the earth banks in it"]],
	"stone_shape": [["passage", "Open a passage through the stone"], ["wall", "Raise a stone wall on the square"], ["fill", "Fill a hole with stone"]],
	"transmute_rock": [["mud", "Rock to mud (a 40-ft cube)"], ["rock", "Mud to rock"]],
	"shape_water": [["freeze", "Freeze the water for 1 hour (walkable ice)"], ["thaw", "Thaw ice you froze"]],
}

static func on(s: Dictionary) -> bool:
	return BRK.on(s)

# ================================================================ what the ground is

## The digging tool `c` carries: "pick_miners" (works earth and stone) before "shovel" (earth only), or "".
static func tool_of(c: Dictionary) -> String:
	if not c.get("inventory", null) is Array:
		return ""
	for t in TOOLS:
		if Inventory.has_item(c, t):
			return t
	return ""

static func tool_works(t: String, soil: String) -> bool:
	return soil != "" and soil in TOOLS.get(t, [])

static func tool_name(t: String) -> String:
	return {"pick_miners": "miner's pick", "shovel": "shovel"}.get(t, "tool")

## What the floor at p is: "earth", "stone" or "" (nothing a tool digs).
static func soil_at(eng: EngineBase, p: Vector2i) -> String:
	var s: Dictionary = eng.s
	if not eng.in_bounds(p):
		return ""
	var g: PackedByteArray = s.get("ground", PackedByteArray())
	var gv := int(g[p.y * int(s.w) + p.x]) if g.size() == int(s.w) * int(s.h) else 0
	if GROUND_SOIL.has(gv):
		return str(GROUND_SOIL[gv])
	if gv >= MapGenerator.G_BIOME and gv < MapGenerator.G_BIOME + MapGenerator.BIOME_THEMES.size():
		return str(THEME_SOIL.get(MapGenerator.BIOME_THEMES[gv - MapGenerator.G_BIOME], "earth"))
	return str(THEME_SOIL.get(str(s.get("theme", "stone")), "stone"))

## What a cube at `depth` ft below floor `soil` is: earth for the first SOIL_FT, then stone.
static func layer_at(soil: String, depth: int) -> String:
	return "stone" if soil == "stone" or depth >= SOIL_FT else soil

## The dug square at p (MapObjects "dug"), or {}.
static func dug_at(s: Dictionary, p: Vector2i) -> Dictionary:
	for o in MapObjects.at(s, p):
		if str(o.get("k", "")) == "dug":
			return o
	return {}

## A sprung (open) pit trap at p, or {}.
static func open_trap_pit(s: Dictionary, p: Vector2i) -> Dictionary:
	for o in MapObjects.at(s, p):
		if MapObjects.is_trap(o) and int(o.get("fall", 0)) > 0:
			return o
	return {}

## How deep the hole at p is (ft): a dug square, an open or covered pit trap; 0 for none.
static func depth_at(s: Dictionary, p: Vector2i) -> int:
	var d := dug_at(s, p)
	if not d.is_empty():
		return int(d.get("depth", TRENCH_FT))
	var t := open_trap_pit(s, p)
	return int(t.get("fall", 0)) if not t.is_empty() else 0

static func cache_at(s: Dictionary, p: Vector2i) -> Dictionary:
	for o in MapObjects.at(s, p):
		if str(o.get("k", "")) == "cache":
			return o
	return {}

static func is_trench(o: Dictionary) -> bool:
	return str(o.get("k", "")) == "dug" and int(o.get("depth", TRENCH_FT)) < SOIL_FT

## Fill in a dug square's look from its depth: a trench is difficult terrain, a pit an open pit.
static func setup(o: Dictionary) -> Dictionary:
	var d := clampi(int(o.get("depth", TRENCH_FT)), TRENCH_FT, SHAFT_FT)
	o.depth = d
	o.cell = DIFFICULT if d < SOIL_FT else PIT
	o.name = "Trench" if d < SOIL_FT else "Pit (%d ft)" % d
	return o

static func clean_into(o: Dictionary, q: Dictionary) -> void:
	if str(o.get("k", "")) == "dug":
		o.depth = int(q.get("depth", TRENCH_FT))
		setup(o)
		if str(q.get("aid", "")) in ["stairs", "ladder"]:
			o.aid = str(q.aid)   # armory chat 27: built stairs or a ladder down it
	elif str(o.get("k", "")) == "cache":
		o.buried = bool(q.get("buried", true))
		o.found = bool(q.get("found", false))
		o.spot = clampi(int(q.get("spot", 15)), 1, 30)
		if q.get("opened", false) or not o.buried:
			o.opened = true
		if q.has("by"):
			o.by = str(q.by).left(60)

## A wall square a tunnel can go through: what it digs like ("earth" / "stone"), or "".
static func wall_dig(eng: EngineBase, p: Vector2i) -> String:
	var m := BRK.material_at(eng, p)
	return str(WALL_DIG.get(m, "")) if m != "" else ""

# ================================================================ the Build entry (object actions)

## The Build verbs for `c` (MapObjects.actions): only with a shovel or a miner's pick in the pack.
static func actions(eng: CombatEngine, c: Dictionary) -> Array:
	var out: Array = []
	var t := tool_of(c)
	if t == "" or not c.has("pos"):
		return out
	var why := ""
	if not on(eng.s):
		why = "The DM keeps this map as it is (Changeable world is off)"
	elif eng.s.get("in_combat", false):
		why = "Digging takes an hour or more: not in a fight"
	var add := func(id: String, nm: String, desc: String) -> void:
		var a: Dictionary = eng._act(id, nm, "object", "free", "object", 5, desc, {"cat": "basic", "more": true})
		if why != "":
			a.enabled = false
			a.reason = why
		out.append(a)
	add.call("bld_dig", "Dig", "With your %s: dig a 5-ft cube on a square next to you. A trench first (difficult terrain, half cover), then a pit 5 ft deeper each time; or a tunnel through a wall of rock, stone or earth; or dig up a cache. Earth takes 1 hour, stone 4 hours (a miner's pick); helpers within 10 ft with tools share the work." % tool_name(t))
	if shaft_possible(eng.s):
		add.call("bld_shaft", "Dig a Shaft", "Keep digging straight down until the shaft breaks into the Upper Underdark, %d ft below (stone needs a miner's pick: 4 hours a cube, shared by helpers). Raids and season bosses still interrupt; the depth dug so far stays." % SHAFT_FT)
	add.call("bld_fill", "Fill In", "Shovel the earth back into a trench, pit or open cache next to you (1 hour a 5-ft cube, shared by helpers). Filling an open cache buries it again.")
	add.call("bld_cover", "Cover Pit", "Hide a pit 10 ft or deeper next to you under branches and earth (10 minutes): a hidden pit that catches anyone but your party. Your Wisdom (Survival) check sets how hard it is to spot.")
	add.call("bld_bury", "Bury Cache", "Dig a hole next to you (1 hour) and leave a chest-sized cache in it: put things in through the storage window, then Fill In to bury it. Dig there later to get them back.")
	return out

## Stand-in targets for Build verb `aid` within reach of `c`: {"k": "dig_spot", "pos", "name", "what"}.
static func spots(eng: CombatEngine, c: Dictionary, aid: String) -> Array:
	var out: Array = []
	if not c.has("pos"):
		return out
	var seen := {}
	for q in eng.occupied_cells(c):
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var p: Vector2i = q + Vector2i(dx, dy)
				if seen.has(p):
					continue
				seen[p] = true
				var sp := spot_info(eng, c, aid, p)
				if not sp.is_empty():
					out.append(sp)
	return out

## The stand-in target for verb `aid` at square p, or {} when it can't be used there.
static func spot_info(eng: CombatEngine, c: Dictionary, aid: String, p: Vector2i) -> Dictionary:
	if not eng.in_bounds(p) or eng.dist_to_cell(c, p) > 5:
		return {}
	var s: Dictionary = eng.s
	var occupant := eng.creature_at(p, "")
	var mine: bool = p in eng.occupied_cells(c)
	var cache := cache_at(s, p)
	var dug := dug_at(s, p)
	var depth := depth_at(s, p)
	var v := eng.cell(p)
	var sp := {"k": "dig_spot", "pos": p, "aid": aid}
	match aid:
		"bld_dig":
			if not cache.is_empty() and cache.get("buried", false):
				sp.name = "Disturbed earth" if cache.get("found", false) else "Earth"
				sp.what = "Dig up what is buried here"
				sp.mode = "unbury"
				return sp
			if v == WALL:
				var wd := wall_dig(eng, p)
				if wd == "" or not eng.occupied_cells(c).any(func(q): return eng.los_cells(q, p)):
					return {}
				sp.name = MapObjects.name_of(BRK.section_at(eng, p))
				sp.what = "Tunnel through (%s)" % ("4 hours a cube: stone" if wd == "stone" else "1 hour: earth")
				sp.mode = "tunnel"
				sp.layer = wd
				return sp
			if not occupant.is_empty() or mine:
				return {}
			if not dug.is_empty() or depth > 0:
				if depth >= SHAFT_FT:
					return {}
				sp.name = "Pit (%d ft)" % depth if depth >= SOIL_FT else "Trench"
				sp.what = "Dig 5 ft deeper (%s)" % layer_at(soil_at(eng, p), depth)
				sp.mode = "deeper"
				return sp
			if not _open_ground(eng, p):
				return {}
			var soil := soil_at(eng, p)
			if soil == "":
				return {}
			sp.name = "Ground (%s)" % soil
			sp.what = "Dig a trench (5 ft)"
			sp.mode = "new"
			return sp
		"bld_shaft":
			if not shaft_possible(s) or not occupant.is_empty() or mine or v == WALL:
				return {}
			if dug.is_empty() and not _open_ground(eng, p):
				return {}
			if soil_at(eng, p) == "" or depth >= SHAFT_FT or not cache.is_empty():
				return {}
			sp.name = "Pit (%d ft)" % depth if depth > 0 else "Ground"
			sp.what = "Dig down %d ft more to the Underdark" % (SHAFT_FT - depth)
			return sp
		"bld_fill":
			if not cache.is_empty() and not cache.get("buried", false):
				sp.name = "Open cache"
				sp.what = "Bury it (%s)" % MapObjects.store_text(cache)
				sp.mode = "rebury"
				return sp
			if depth <= 0 or not occupant.is_empty():
				return {}
			var tp := open_trap_pit(s, p)
			if not tp.is_empty() and tp.get("armed", true):
				return {}
			sp.name = "Pit (%d ft)" % depth if depth >= SOIL_FT else "Trench"
			sp.what = "Fill it in (%d hour%s)" % [depth / 5, "" if depth / 5 == 1 else "s"]
			return sp
		"bld_cover":
			if depth < SOIL_FT or not occupant.is_empty():
				return {}
			var tp2 := open_trap_pit(s, p)
			if not tp2.is_empty() and tp2.get("armed", true):
				return {}
			sp.name = "Pit (%d ft)" % depth
			sp.what = "Cover it over (10 minutes)"
			return sp
		"bld_bury":
			if not occupant.is_empty() or mine or not cache.is_empty() or depth > 0 or not _open_ground(eng, p) or soil_at(eng, p) == "":
				return {}
			sp.name = "Ground (%s)" % soil_at(eng, p)
			sp.what = "Bury a cache here (1 hour)"
			return sp
	return {}

## Plain ground with nothing standing on it (objects that leave the floor alone: a lamp, a dropped rock... are fine).
static func _open_ground(eng: EngineBase, p: Vector2i) -> bool:
	var v := eng.cell(p)
	if not v in [FLOOR, DIFFICULT]:
		return false
	for o in MapObjects.at(eng.s, p):
		if MapObjects.cell_of(o) >= 0 or MapObjects.is_trap(o) or MapObjects.kind(o).get("npc", false) or MapObjects.is_storage(o) or str(o.get("k", "")) == "cache":
			return false
	# Rough ground left by broken walls and spells (rubble) is still diggable; water and lava never are.
	return true

static func spot_at(eng: CombatEngine, c: Dictionary, aid: String, cell: Vector2i) -> Dictionary:
	return spot_info(eng, c, aid, cell)

## Party creatures within HELP_FT of square p carrying a tool that works `layer` (c first).
static func helpers(eng: CombatEngine, c: Dictionary, p: Vector2i, layer: String) -> Array:
	var out: Array = [c]
	for o in eng.all_combatants():
		if o == c or str(o.get("team", "")) != str(c.get("team", "party")) or not o.has("pos") or not eng.alive(o) or int(o.get("hp", 0)) <= 0:
			continue
		if eng.is_incapacitated(o) or eng.dist_to_cell(o, p) > HELP_FT or not tool_works(tool_of(o), layer):
			continue
		out.append(o)
	return out

## Run Build verb `aid` at square `cell` (MapObjects.execute). The work passes time on the calendar.
static func execute(eng: CombatEngine, c: Dictionary, aid: String, cell: Vector2i) -> bool:
	var s: Dictionary = eng.s
	if not on(s):
		eng.log_line("[color=#888]The DM keeps this map as it is (Changeable world is off).[/color]")
		return false
	if s.get("in_combat", false):
		eng.log_line("[color=#888]Digging takes an hour or more: not in the middle of a fight.[/color]")
		return false
	if Adventure.on(s):
		var why := Adventure.rest_problem(eng, false)
		if why != "":
			eng.log_line("[color=#888]%s[/color]" % why.replace("rest", "dig"))
			return false
	var sp := spot_info(eng, c, aid, cell)
	if sp.is_empty():
		eng.log_line("[color=#888]%s can't do that there.[/color]" % eng.nm(c))
		return false
	var t := tool_of(c)
	match aid:
		"bld_dig":
			match str(sp.get("mode", "")):
				"unbury": return _unbury(eng, c, cell)
				"tunnel": return _tunnel(eng, c, cell, str(sp.layer))
				_: return _deeper(eng, c, cell, 1)
		"bld_shaft":
			return _deeper(eng, c, cell, (SHAFT_FT - depth_at(s, cell)) / 5)
		"bld_fill":
			if str(sp.get("mode", "")) == "rebury":
				return _rebury(eng, c, cell)
			return _fill(eng, c, cell)
		"bld_cover":
			return _cover(eng, c, cell)
		"bld_bury":
			if not tool_works(t, "earth"):
				return false
			var hs := helpers(eng, c, cell, "earth")
			if not _work(eng, c, CUBE_EARTH / hs.size(), "bury a cache", hs):
				return false
			var o := MapObjects.make("cache", cell, FLOOR, {"buried": false, "opened": true, "found": true, "by": str(c.get("name", "")), "store": {}})
			MapObjects.place(eng, o)
			_record(eng, o)
			eng.log_line("%s digs a hole for a cache. Put things in through the storage window (📦), then Fill In to bury it." % eng.nm(c))
			return true
	return false

## Pass `rounds` of work on the calendar (cut short by a raid or a season boss due on the way). Returns false (and
## logs it) when the work was cut short.
static func _work(eng: CombatEngine, c: Dictionary, rounds: int, what: String, hs: Array) -> bool:
	rounds = maxi(1, rounds)
	var cut := GameCalendar.due_within(eng.s, rounds)
	var from := GameCalendar.time_text(eng.s)
	eng.pass_time(rounds if cut < 0 else cut)
	var who := eng.nm(c) if hs.size() <= 1 else "%s and %d helper%s" % [eng.nm(c), hs.size() - 1, "" if hs.size() == 2 else "s"]
	eng.log_line("[color=#a59cb5]⛏ %s %s (%s, %s → %s).[/color]" % [who, "set to work to " + what, _span(rounds), from, GameCalendar.time_text(eng.s)])
	if cut >= 0:
		eng.log_line("[color=#ff9c8f][b]The work is cut short![/b] Something is coming.[/color]")
		return false
	return true

static func _span(rounds: int) -> String:
	if rounds >= 600:
		var h := float(rounds) / 600.0
		return ("%d hour%s" % [int(h), "" if int(h) == 1 else "s"]) if is_equal_approx(h, roundf(h)) else "%.1f hours" % h
	return "%d minute%s" % [maxi(1, rounds / 10), "" if rounds / 10 == 1 else "s"]

## Dig `cubes` 5-ft cubes down at p (a new trench, or deeper). Each cube takes its layer's time, shared by helpers;
## work cut short keeps the cubes finished so far.
static func _deeper(eng: CombatEngine, c: Dictionary, p: Vector2i, cubes: int) -> bool:
	var s: Dictionary = eng.s
	var soil := soil_at(eng, p)
	var depth := depth_at(s, p)
	var t := tool_of(c)
	var plan: Array = []   # [layer, rounds per cube]
	for i in maxi(1, cubes):
		var d := depth + 5 * i
		if d >= SHAFT_FT + 5:
			break
		var layer := layer_at(soil, depth + 5 * i)
		plan.append(layer)
	if plan.is_empty():
		return false
	if not tool_works(t, str(plan[0])):
		eng.log_line("[color=#888]%s is too hard for a %s: it takes a miner's pick.[/color]" % ["Stone" if plan[0] == "stone" else "That ground", tool_name(t)])
		return false
	# Only as many cubes as the tool can dig (a shovel stops at the stone).
	var ok_n := 0
	for l in plan:
		if not tool_works(t, str(l)):
			break
		ok_n += 1
	plan = plan.slice(0, ok_n)
	var total := 0
	var per: Array = []
	for l in plan:
		var hs := helpers(eng, c, p, str(l))
		var r: int = maxi(1, (CUBE_STONE if l == "stone" else CUBE_EARTH) / hs.size())
		per.append(r)
		total += r
	var hs0 := helpers(eng, c, p, str(plan[0]))
	var cut := GameCalendar.due_within(s, total)
	var done := plan.size()
	if cut >= 0:
		done = 0
		var acc := 0
		for r in per:
			if acc + int(r) > cut:
				break
			acc += int(r)
			done += 1
	_work(eng, c, total, "dig %s" % ("a trench" if depth == 0 and plan.size() == 1 else "%d ft down" % (5 * plan.size())), hs0)
	if done <= 0:
		return false
	var nd := depth + 5 * done
	_set_depth(eng, p, nd)
	if nd >= SHAFT_FT and shaft_possible(s):
		_break_through(eng, c, p)
	else:
		eng.log_line("%s %s." % ["The hole is now", "a trench, 5 ft deep (half cover for whoever stands in it)" if nd < SOIL_FT else "a pit %d ft deep" % nd])
	return true

## Make square p a hole `nd` ft deep (0: filled in), recorded with the world.
static func _set_depth(eng: CombatEngine, p: Vector2i, nd: int) -> void:
	var s: Dictionary = eng.s
	var tp := open_trap_pit(s, p)
	if not tp.is_empty():
		MapObjects.remove(eng, tp, FLOOR)
	var o := dug_at(s, p)
	if nd <= 0:
		if not o.is_empty():
			MapObjects.remove(eng, o, FLOOR)
		eng.set_cell(p, FLOOR)
		var props: Array = s.get("props", [])
		props = props.filter(func(pr): return not (str(pr.get("k", "")) in ["rubble", "dug_earth"] and int(pr.get("x", -1)) == p.x and int(pr.get("y", -1)) == p.y))
		props.append({"k": "dug_earth", "x": p.x, "y": p.y})
		s.props = props
		if MapStream.enabled(s):
			DetailPaint.record_broken(eng, p, FLOOR, BRK.MARK.dug_earth)
		return
	if o.is_empty():
		o = MapObjects.make("dug", p, FLOOR, {"depth": nd})
		setup(o)
		MapObjects.place(eng, o)
	else:
		o.depth = nd
		setup(o)
		eng.set_cell(p, MapObjects.cell_of(o))
	_record(eng, o)

static func _record(eng: EngineBase, o: Dictionary) -> void:
	if MapStream.enabled(eng.s) and on(eng.s):
		DetailPaint.record_object(eng, o)

static func _fill(eng: CombatEngine, c: Dictionary, p: Vector2i) -> bool:
	var depth := depth_at(eng.s, p)
	if depth <= 0:
		return false
	if not tool_works(tool_of(c), "earth"):
		return false
	var hs := helpers(eng, c, p, "earth")
	if not _work(eng, c, CUBE_EARTH * (depth / 5) / hs.size(), "fill in the %s" % ("trench" if depth < SOIL_FT else "pit"), hs):
		return false
	_set_depth(eng, p, 0)
	eng.log_line("The hole is filled in: level ground again.")
	return true

## Hide pit p under branches and earth: a hidden pit trap that catches anyone but the party.
static func _cover(eng: CombatEngine, c: Dictionary, p: Vector2i) -> bool:
	var depth := depth_at(eng.s, p)
	if depth < SOIL_FT:
		return false
	if not _work(eng, c, COVER_ROUNDS, "cover the pit", [c]):
		return false
	var r: Dictionary = eng.ability_check(c, {"skill": "survival", "label": "Survival (hide the pit)", "log": false})
	var dc := maxi(10, int(r.total))
	var o := dug_at(eng.s, p)
	if not o.is_empty():
		MapObjects.remove(eng, o, FLOOR)
	var old := open_trap_pit(eng.s, p)
	if not old.is_empty():
		MapObjects.remove(eng, old, FLOOR)
	eng.set_cell(p, FLOOR)
	var trp := MapObjects.make_trap("pit", p)
	trp.fall = depth
	trp.spot = dc
	trp.any = true
	trp.safe_team = str(c.get("team", "party"))
	trp.found = true
	trp.name = "Covered pit (%d ft)" % depth
	MapObjects.place(eng, trp)
	_record(eng, trp)
	eng.log_line("%s covers the pit with branches and loose earth (Survival %d: DC %d to spot it). Your party knows where it is; anyone else who steps on it falls %d ft." % [eng.nm(c), int(r.total), dc, depth])
	return true

static func _tunnel(eng: CombatEngine, c: Dictionary, p: Vector2i, layer: String) -> bool:
	var t := tool_of(c)
	if not tool_works(t, layer):
		eng.log_line("[color=#888]%s is too hard for a %s: it takes a miner's pick.[/color]" % [MapObjects.name_of(BRK.section_at(eng, p)), tool_name(t)])
		return false
	var mat := BRK.material_at(eng, p)
	var hs := helpers(eng, c, p, layer)
	if not _work(eng, c, (CUBE_STONE if layer == "stone" else CUBE_EARTH) / hs.size(), "tunnel through the %s" % MapObjects.name_of(BRK.section_at(eng, p)).to_lower(), hs):
		return false
	open_passage(eng, p, BRK.MARK.tunnel)
	eng.log_line("%s breaks through: a 5-ft tunnel where the %s stood." % [eng.nm(c), BRK.MATS.get(mat, {}).get("name", "wall").to_lower()])
	# Poll: under a town's wall, the town notices on a failed group Stealth check.
	if BRK.town_at(eng, p) != Adventure.NO_TOWN and BRK.MATS.get(mat, {}).get("struct", false):
		_town_check(eng, c, p, mat, hs)
	return true

## A wall square at p becomes a passage (floor) with mark `mark`, kept with the world.
static func open_passage(eng: CombatEngine, p: Vector2i, mark: int) -> void:
	var s: Dictionary = eng.s
	for o in MapObjects.at(s, p).duplicate():
		if BRK.is_section(o):
			MapObjects.remove(eng, o, FLOOR)
	eng.set_cell(p, FLOOR)
	s.props = s.get("props", []).filter(func(pr): return not Rect2i(int(pr.get("x", 0)), int(pr.get("y", 0)), int(pr.get("w", 1)), int(pr.get("h", 1))).has_point(p))
	var pk := str(BRK.MARK_PROP.get(mark, ""))
	if pk != "":
		s.props.append({"k": pk, "x": p.x, "y": p.y})
	if MapStream.enabled(s) and on(s):
		DetailPaint.record_broken(eng, p, FLOOR, mark)

## Poll: group Stealth (half the diggers must make it) against DC 15 by day, 12 at night; a failure brings the fine.
static func _town_check(eng: CombatEngine, c: Dictionary, p: Vector2i, mat: String, hs: Array) -> bool:
	var h := GameCalendar.hour(eng.s)
	var dc: int = STEALTH_DC[0] if h >= 6 and h < 20 else STEALTH_DC[1]
	var ok := 0
	var bits: PackedStringArray = []
	for o in hs:
		var r: Dictionary = eng.ability_check(o, {"skill": "stealth", "label": "Stealth (tunnelling)", "log": false})
		bits.append("%s %d" % [str(o.get("name", "?")), int(r.total)])
		if int(r.total) >= dc:
			ok += 1
	var quiet := ok * 2 >= hs.size()
	eng.log_line("  Group Stealth to tunnel unseen (DC %d): %s: %s." % [dc, ", ".join(bits), "nobody in town notices" if quiet else "[color=#ffb347]the town hears the digging[/color]"])
	if quiet:
		return true
	var o := {"k": "wall_section", "pos": p, "mat": mat, "last_by": str(c.get("id", ""))}
	BRK.town_fine(eng, o, true)
	return false

static func _unbury(eng: CombatEngine, c: Dictionary, p: Vector2i) -> bool:
	var o := cache_at(eng.s, p)
	if o.is_empty() or not tool_works(tool_of(c), "earth"):
		return false
	var hs := helpers(eng, c, p, "earth")
	if not _work(eng, c, CUBE_EARTH / hs.size(), "dig up the cache", hs):
		return false
	o.buried = false
	o.found = true
	o.opened = true
	MapObjects.store_of(o)
	_record(eng, o)
	eng.log_line("[color=#ffd166]%s digs up a buried cache: %s.[/color] Open it through the storage window (📦)." % [eng.nm(c), MapObjects.store_text(o)])
	eng.sfx("pickup", c.id)
	return true

static func _rebury(eng: CombatEngine, c: Dictionary, p: Vector2i) -> bool:
	var o := cache_at(eng.s, p)
	if o.is_empty() or not tool_works(tool_of(c), "earth"):
		return false
	var hs := helpers(eng, c, p, "earth")
	if not _work(eng, c, CUBE_EARTH / hs.size(), "bury the cache", hs):
		return false
	o.buried = true
	o.found = true   # the party knows where it is (players see a mound; nobody can open it until it is dug up)
	o.erase("opened")
	if str(o.get("by", "")) == "":
		o.by = str(c.get("name", ""))
	_record(eng, o)
	eng.log_line("%s buries the cache (%s). Dig there to get it back." % [eng.nm(c), MapObjects.store_text(o)])
	return true

# ================================================================ trenches, pits and climbing

## Half cover (+2) for `t` standing in a trench against attacker `a` that isn't next to it or in a trench itself.
static func trench_cover(eng: EngineBase, a: Dictionary, t: Dictionary) -> int:
	if not t.has("pos") or not a.has("pos"):
		return 0
	var trp := dug_at(eng.s, t.pos)
	if trp.is_empty() or not is_trench(trp) or eng.cheb(a.pos, t.pos) <= 1:
		return 0
	var at := dug_at(eng.s, a.pos)
	if not at.is_empty() and is_trench(at):
		return 0
	return 2

## Extra movement `c` spends to climb out of the pit it stands in (PHB: climbing costs 1 extra foot a foot), at most
## its whole move less the step out; a climbing speed climbs at full pace. 0 when not in a pit.
static func climb_cost(eng: EngineBase, c: Dictionary) -> int:
	if not c.has("pos") or eng.cell(c.pos) != PIT:
		return 0
	var d := depth_at(eng.s, c.pos)
	if d <= 0:
		return 0   # a chasm or lava the map was made with: nobody stands in one
	var cost := d if int(c.get("climb", 0)) > 0 else d * 2
	# Armory chat 27: stairs walk you out, a ladder halves the extra climbing.
	cost = int(round(float(cost - 5) * MapObjects.BLD.climb_factor(dug_at(eng.s, c.pos)))) + 5
	return clampi(cost - 5, 0, maxi(0, eng.eff_speed(c) - 5))

# ================================================================ the shaft down (poll: yes)

## Whether a shaft can break through to the Upper Underdark here: the surface of an Adventure world that has one.
static func shaft_possible(s: Dictionary) -> bool:
	var st = s.get("stream", null)
	if not st is Dictionary or not MapStream.enabled(s) or not Adventure.on(s) or not bool(st.get("adv", false)):
		return false
	if not Realms.on(st) or Realms.realm_of(st) != "" or not WorldSpec.underdark_on(st):
		return false
	return true

## The shaft at local square p is SHAFT_FT deep: it breaks into the Upper Underdark and becomes a way down, kept in
## stream.shafts (world cells) so both ends come back as a crossing (Realms.crossings_from).
static func _break_through(eng: CombatEngine, c: Dictionary, p: Vector2i) -> void:
	var s: Dictionary = eng.s
	var st: Dictionary = s.stream
	var wc := p + Vector2i(int(st.get("ox", 0)), int(st.get("oy", 0)))
	var shafts: Dictionary = st.get("shafts", {})
	var key := "%d,%d" % [wc.x, wc.y]
	shafts[key] = true
	st.shafts = shafts
	Realms.clear_cache()
	# The pit becomes the crossing: the dug square is forgotten, so the world's own crossing object takes its place.
	var o := dug_at(s, p)
	if not o.is_empty():
		MapObjects.remove(eng, o, FLOOR)
	_forget(eng, p)
	var x := {"key": "h:" + key, "cell": wc, "upper": "", "lower": "underdark", "name": "A dug shaft", "here": "upper", "band": Realms.band(st, "underdark")}
	var rec := Realms.crossing_object(x, p)
	var ob := MapObjects.from_map(rec, p)
	MapObjects.place(eng, ob)
	eng.log_line("[color=#c9b8ff][b]🕳 The shaft breaks through![/b] Cold air rushes up from the Upper Underdark, %d ft below. %s rigs a rope and climbing pegs: a way down (use it like any stair down).[/color]" % [SHAFT_FT, eng.nm(c)])

## Drop every square-level record at local square p (the world's own ground there comes back).
static func _forget(eng: CombatEngine, p: Vector2i) -> void:
	var st = eng.s.get("stream", {})
	if not st is Dictionary or not MapStream.enabled(eng.s):
		return
	var root := DetailPaint.holder(st)
	var lv := DetailPaint.layer_rec(root, DetailPaint.layer_of(st))
	if lv.is_empty():
		return
	var k := DetailPaint.key(DetailPaint.to_local(st, p + Vector2i(int(st.get("ox", 0)), int(st.get("oy", 0)))))
	for part in ["c", "o", "r"]:
		if lv.get(part, null) is Dictionary:
			lv[part].erase(k)
	DetailPaint._touch(root)

## The dug shafts whose top lies in surface region r, as crossings ("h:" keys).
static func shaft_crossings(st: Dictionary, r: Vector2i, low: String) -> Array:
	var out: Array = []
	var sh = st.get("shafts", null)
	if not sh is Dictionary:
		return out
	for k in sh:
		var parts := str(k).split(",")
		if parts.size() != 2:
			continue
		var wc := Vector2i(int(parts[0]), int(parts[1]))
		if Adventure._region_of(Adventure._chunk_of(Vector2(wc))) != r:
			continue
		out.append({"key": "h:" + str(k), "cell": wc, "upper": "", "lower": low, "name": "A dug shaft", "dug": true})
	return out

static func clean_shafts(v) -> Dictionary:
	var out := {}
	if not v is Dictionary:
		return out
	for k in v:
		var parts := str(k).split(",")
		if parts.size() == 2 and parts[0].is_valid_int() and parts[1].is_valid_int():
			out["%d,%d" % [int(parts[0]), int(parts[1])]] = true
		if out.size() >= 400:
			break
	return out

# ================================================================ shaping spells

## Cast shaping spell `sid` at ctx.cell (CombatEngine._sp_earthwork). opts.mode picks what it does.
static func cast(eng: CombatEngine, c: Dictionary, sid: String, ctx: Dictionary) -> void:
	var s: Dictionary = eng.s
	var p: Vector2i = ctx.get("cell", c.pos) if ctx.get("cell", null) is Vector2i else c.pos
	var mode := str(ctx.get("opts", {}).get("mode", ""))
	if mode == "" and SPELL_CHOICES.has(sid):
		mode = str(SPELL_CHOICES[sid][0][0])
	if not on(s):
		eng.log_line("  [color=#888]The ground stirs, then settles back as it was (the DM keeps this map as it is).[/color]")
		return
	match sid:
		"mold_earth": _mold_earth(eng, c, p, mode)
		"move_earth": _move_earth(eng, c, p, mode)
		"stone_shape": _stone_shape(eng, c, p, mode)
		"transmute_rock": _transmute_rock(eng, c, p, mode, int(ctx.get("dc", 13)))
		"shape_water": _shape_water(eng, c, p, mode)
		"passwall": _passwall(eng, c, p)

static func _mold_earth(eng: CombatEngine, c: Dictionary, p: Vector2i, mode: String) -> void:
	var s: Dictionary = eng.s
	var depth := depth_at(s, p)
	var soil := soil_at(eng, p)
	match mode:
		"dig":
			if eng.cell(p) == WALL or soil != "earth" or layer_at(soil, depth) != "earth" or not eng.creature_at(p, "").is_empty() or (depth == 0 and not _open_ground(eng, p)):
				eng.log_line("  [color=#888]Mold Earth moves only loose earth (dirt, sand, snow) with nobody standing on it.[/color]")
				return
			_set_depth(eng, p, depth + 5)
			eng.log_line("  The earth heaves aside: %s." % ("a trench 5 ft deep" if depth + 5 < SOIL_FT else "the hole is now %d ft deep" % (depth + 5)))
		"fill":
			if depth <= 0:
				eng.log_line("  [color=#888]There's no hole there to fill.[/color]")
				return
			if depth - 5 <= 0:
				_set_depth(eng, p, 0)
				eng.log_line("  Loose earth pours back in: the hole is filled.")
			else:
				_set_depth(eng, p, depth - 5)
				eng.log_line("  Loose earth pours back in: the hole is %d ft deep now." % (depth - 5))
		"rough":
			if soil != "earth" or not eng.cell(p) in [FLOOR, DIFFICULT] or depth > 0:
				eng.log_line("  [color=#888]Mold Earth works only loose earth.[/color]")
				return
			var was := eng.cell(p)
			set_temp(eng, p, DIFFICULT if was == FLOOR else FLOOR, SPELL_HOUR, "mold_earth", "rubble" if was == FLOOR else "")
			eng.log_line("  The earth %s for an hour." % ("churns into hard going" if was == FLOOR else "smooths flat"))

## The squares of a cube or square `ft` across centred on p.
static func _block(eng: EngineBase, p: Vector2i, ft: int) -> Array:
	var n := maxi(1, ft / 5)
	var o := p - Vector2i(n / 2, n / 2)
	var out: Array = []
	for y in n:
		for x in n:
			var q := o + Vector2i(x, y)
			if eng.in_bounds(q):
				out.append(q)
	return out

static func _move_earth(eng: CombatEngine, c: Dictionary, p: Vector2i, mode: String) -> void:
	var n := 0
	for q in _block(eng, p, 40):
		match mode:
			"trench":
				if soil_at(eng, q) == "earth" and depth_at(eng.s, q) == 0 and _open_ground(eng, q) and eng.creature_at(q, "").is_empty():
					_set_depth(eng, q, TRENCH_FT)
					n += 1
			"fill":
				var d := depth_at(eng.s, q)
				var tp := open_trap_pit(eng.s, q)
				if d > 0 and (tp.is_empty() or not tp.get("armed", true)) and eng.creature_at(q, "").is_empty():
					_set_depth(eng, q, 0)
					n += 1
			"level":
				if eng.cell(q) == WALL and BRK.material_at(eng, q) == "earth":
					open_passage(eng, q, BRK.MARK.dug_earth)
					n += 1
	var what := {"trench": "trenched", "fill": "filled", "level": "levelled"}.get(mode, "reshaped")
	eng.log_line("  The ground flows like slow water: %d square%s %s.%s" % [n, "" if n == 1 else "s", what,
		" (In a fight the earth takes 10 minutes to settle: done by the time it matters.)" if eng.s.get("in_combat", false) else ""])

static func _stone_shape(eng: CombatEngine, c: Dictionary, p: Vector2i, mode: String) -> void:
	var s: Dictionary = eng.s
	match mode:
		"passage":
			var m := BRK.material_at(eng, p)
			if not m in ["rock", "stone"]:
				eng.log_line("  [color=#888]Stone Shape needs a wall of stone there.[/color]")
				return
			open_passage(eng, p, BRK.MARK.tunnel)
			eng.log_line("  The stone flows aside: a 5-ft passage.")
		"wall":
			if not eng.cell(p) in [FLOOR, DIFFICULT] or not eng.creature_at(p, "").is_empty() or not MapObjects.at(s, p).is_empty():
				eng.log_line("  [color=#888]Stone Shape needs an empty square with stone to shape (nobody, nothing on it).[/color]")
				return
			var w := BRK.setup({"k": "wall_section", "pos": p, "under": FLOOR}, "stone")
			MapObjects.place(eng, w)
			_record(eng, w)
			eng.log_line("  Stone rises into a solid 5-ft wall.")
		"fill":
			var d := depth_at(s, p)
			if d <= 0 or not eng.creature_at(p, "").is_empty():
				eng.log_line("  [color=#888]There's no empty hole there to fill.[/color]")
				return
			_set_depth(eng, p, 0)
			eng.log_line("  The stone of the hole's walls flows in: level ground again.")

static func _transmute_rock(eng: CombatEngine, c: Dictionary, p: Vector2i, mode: String, dc: int) -> void:
	var cells: Array = []
	for q in _block(eng, p, 40):
		var v := eng.cell(q)
		if mode == "mud":
			var rocky := (v == WALL and BRK.material_at(eng, q) == "rock") or (v in [FLOOR, DIFFICULT] and soil_at(eng, q) == "stone" and depth_at(eng.s, q) == 0 and MapObjects.at(eng.s, q).is_empty())
			if rocky:
				if v == WALL:
					for o in MapObjects.at(eng.s, q).duplicate():
						if BRK.is_section(o):
							MapObjects.remove(eng, o, DIFFICULT)
				eng.set_cell(q, DIFFICULT)
				_mark(eng, q, BRK.MARK.mud, DIFFICULT)
				cells.append(q)
		else:
			if _has_prop(eng.s, q, "mud"):
				eng.set_cell(q, FLOOR)
				_mark(eng, q, 0, FLOOR)
				cells.append(q)
	eng.log_line("  %d square%s of %s." % [cells.size(), "" if cells.size() == 1 else "s", "rock slump into thick mud" if mode == "mud" else "mud set hard as stone"])
	# Whoever stands in it: rock to mud mires them (Strength save), mud to rock encases them (Dexterity save).
	for t in eng.creatures_in_cells(cells, ""):
		if not eng.alive(t) or eng._flies_clear(t):
			continue
		var save := "str" if mode == "mud" else "dex"
		if eng.saving_throw(t, save, dc, c, {"spell": true, "cond": "restrained"}):
			eng.log_line("  %s keeps clear (%s save)." % [eng.nm(t), save.to_upper()])
			continue
		eng.add_effect(t, {"name": "Mired in mud" if mode == "mud" else "Encased in rock", "cond": "restrained", "src": c.get("id", ""), "rounds": 9999,
			"escape_dc": dc, "escape_with": ["str"]})
		eng.log_line("  [color=#ffb347]%s is %s (restrained; Strength check DC %d to break free).[/color]" % [eng.nm(t), "mired" if mode == "mud" else "encased", dc])

static func _shape_water(eng: CombatEngine, c: Dictionary, p: Vector2i, mode: String) -> void:
	if mode == "thaw":
		for e in eng.s.get("temp_cells", []):
			if e.get("pos", null) == p and str(e.get("why", "")) == "shape_water":
				e.until = 0
		tick(eng)
		eng.log_line("  The ice melts back into water.")
		return
	if eng.cell(p) != WATER:
		eng.log_line("  [color=#888]Shape Water needs a 5-ft cube of water there.[/color]")
		return
	set_temp(eng, p, DIFFICULT, SPELL_HOUR, "shape_water", "thin_ice")
	eng.log_line("  The water freezes solid for an hour: ice you can walk on (difficult terrain).")

## Passwall: a passage up to 20 ft deep into the wall at p, away from the caster, for an hour (not through iron).
static func _passwall(eng: CombatEngine, c: Dictionary, p: Vector2i) -> void:
	var d: Vector2i = p - c.pos
	var step := Vector2i(signi(d.x), 0) if absi(d.x) >= absi(d.y) else Vector2i(0, signi(d.y))
	if step == Vector2i.ZERO:
		step = Vector2i(1, 0)
	var n := 0
	var q := p
	for i in PASSWALL_DEPTH:
		if not eng.in_bounds(q) or eng.cell(q) != WALL:
			break
		var m := BRK.material_at(eng, q)
		if m == "" or m == "iron":
			break
		set_temp(eng, q, FLOOR, SPELL_HOUR, "passwall", "")
		n += 1
		q += step
	if n == 0:
		eng.log_line("  [color=#888]Passwall needs a wall of wood, plaster or stone there.[/color]")
		return
	eng.log_line("  A passage %d ft deep opens through the wall for an hour." % (n * 5))

static func _has_prop(s: Dictionary, p: Vector2i, k: String) -> bool:
	for pr in s.get("props", []):
		if str(pr.get("k", "")) == k and int(pr.get("x", -1)) == p.x and int(pr.get("y", -1)) == p.y:
			return true
	return false

## Draw mark `mark` (Breakable.MARK_PROP; 0 none) on square p, terrain v, and keep it with the world.
static func _mark(eng: CombatEngine, p: Vector2i, mark: int, v: int) -> void:
	var s: Dictionary = eng.s
	s.props = s.get("props", []).filter(func(pr): return not (int(pr.get("x", -1)) == p.x and int(pr.get("y", -1)) == p.y and int(pr.get("w", 1)) == 1 and int(pr.get("h", 1)) == 1))
	var pk := str(BRK.MARK_PROP.get(mark, ""))
	if pk != "":
		s.props.append({"k": pk, "x": p.x, "y": p.y})
	if MapStream.enabled(s) and on(s):
		DetailPaint.record_broken(eng, p, v, mark)

# ================================================================ changes that wear off

## Square p becomes terrain v for `rounds` (an hour of ice, a Passwall passage), then goes back.
static func set_temp(eng: EngineBase, p: Vector2i, v: int, rounds: int, why: String, prop: String) -> void:
	var s: Dictionary = eng.s
	var list: Array = s.get("temp_cells", [])
	var was := eng.cell(p)
	for e in list:
		if e.get("pos", null) == p:
			was = int(e.was)   # (already changed: it still goes back to what it first was)
			list.erase(e)
			break
	list.append({"pos": p, "was": was, "until": int(s.get("clock", 0)) + rounds, "why": why, "prop": prop})
	s.temp_cells = list
	eng.set_cell(p, v)
	if prop != "":
		s.props = s.get("props", []) + [{"k": prop, "x": p.x, "y": p.y, "temp": true}]

## Changes whose time is up go back (called at each turn's start and when time passes).
static func tick(eng: EngineBase) -> void:
	var s: Dictionary = eng.s
	var list = s.get("temp_cells", null)
	if not list is Array or list.is_empty():
		return
	var now := int(s.get("clock", 0))
	var keep: Array = []
	for e in list:
		if not e is Dictionary or not e.get("pos", null) is Vector2i:
			continue
		if int(e.get("until", 0)) > now:
			keep.append(e)
			continue
		var p: Vector2i = e.pos
		if not eng.in_bounds(p):
			continue
		eng.set_cell(p, int(e.was))
		if str(e.get("prop", "")) != "":
			s.props = s.get("props", []).filter(func(pr): return not (pr.get("temp", false) and int(pr.get("x", -1)) == p.x and int(pr.get("y", -1)) == p.y))
		var who: Dictionary = eng.creature_at(p, "")
		match str(e.get("why", "")):
			"passwall":
				# Whoever is still inside is pushed out into the nearest open space.
				if not who.is_empty() and eng.has_method("_free_spot_near"):
					var q: Vector2i = eng._free_spot_near(p, 1)
					if q.x >= 0:
						who.pos = q
						eng.sync_move(who)
						eng.log_line("  The passage closes: %s is pushed out of the wall." % eng.nm(who))
			"shape_water":
				if not who.is_empty():
					eng.log_line("  The ice melts under %s." % eng.nm(who))
	s.temp_cells = keep

## Whether any temporary change is still running (Session saves them with the map).
static func any_temp(s: Dictionary) -> bool:
	return s.get("temp_cells", []) is Array and not s.get("temp_cells", []).is_empty()

# ================================================================ caches hidden at sites

## A buried cache for a minor site's ground (Sites.paint): map-form object near square `near` of chunk generator g,
## or {} (2 sites in 5 have one). Coins by the site's danger, seeded so the same ground hides the same cache.
static func site_cache(g, seed_key: Array, near: Vector2i, danger: int) -> Dictionary:
	var h := absi(hash(seed_key + ["buried cache"]))
	if h % 5 >= 2:
		return {}
	var rng := RandomNumberGenerator.new()
	rng.seed = h
	for i in 3:
		rng.randi()
	for i in 24:
		var q := near + Vector2i(rng.randi_range(-4, 4), rng.randi_range(-4, 4))
		if not g._in(q) or q.x < 1 or q.y < 1 or q.x > 18 or q.y > 18 or g._at(q) != FLOOR or g.keep_clear.has(q) or (q - near).length() < 2.0:
			continue
		var gp := (rng.randi_range(1, 6) + rng.randi_range(1, 6)) * 3 * maxi(1, danger)
		var inv: Array = []
		if rng.randf() < 0.35:
			inv.append({"id": "potion_healing", "qty": 1})
		return {"k": "cache", "x": q.x, "y": q.y, "buried": true, "found": false, "spot": 15, "store": {"inventory": inv, "coins": {"gp": gp}}}
	return {}
