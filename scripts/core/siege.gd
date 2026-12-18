extends RefCounted
## Armory chat 29: siege weapons & machines (DMG p.255-256). The ballista, cannon, mangonel, trebuchet, battering ram,
## suspended cauldron and siege tower are map objects (MapObjects kind "siege", o.machine) with the DMG's AC and hit
## points (immune to poison and psychic damage, like every object).
##
## Rules used:
##   * Crew: a creature within 5 ft of a machine spends its action on the next step: load, aim, fire (DMG: a ballista or
##     cannon takes 1 / 1 / 1 actions, a mangonel 2 / 2 / 1, a trebuchet 5 / 2 / 1). Several crew members share the
##     steps, so a full crew fires every round and a short one more slowly. Aiming fixes the target (a creature, an
##     object or a wall square in range and in sight of the machine); firing makes the machine's own attack (+6 or +5)
##     from the machine's square and clears the load and the aim. The mangonel and trebuchet can't hit anything within
##     60 ft of them. Beyond normal range the attack has disadvantage, as for any ranged weapon.
##   * Battering ram: four Medium creatures beside it operate it (a Large creature counts as two); one of them spends
##     its action to swing it at an object or a wall square within 5 ft of the ram (+8, 3d10 bludgeoning).
##   * Suspended cauldron: three actions fill it, one tips it: boiling oil on a 10-ft square within 10 ft of it (DC 15
##     Dexterity save, 3d6 fire, half on a success).
##   * Siege tower: a creature standing in it has total cover from attacks outside it, and can climb out over a wall
##     beside the tower onto the ground beyond (15 ft of movement in a fight).
##   * Walls and gates: a machine's shot at a wall square or a door is an attack on an object (Breakable): wall
##     sections, stronghold walls and gates break through the object code and stay broken with the world.
##   * Moving: the wheeled machines (all but the trebuchet and the cauldron) are pushed or towed. Push / Tow puts a
##     creature at the handles (it can move 2 × its carrying capacity, PHB p.176 push and drag); animals hitch to them
##     as to a wagon (5 ×, PHB p.157). The ballista, cannon, mangonel, ram and cauldron can be taken apart (10 minutes)
##     and loaded into a wagon or cart within 15 ft, then set up again beside it: they ride as cargo.
##   * Getting one: the siege works (some cities and dwarf towns) sells them (the DMG gives no prices: ours are in
##     MACHINES); they are rolled out beside the buyer. Built by hand with the PHB crafting rule (carpenter's or smith's
##     tools and proficiency, materials half the price, 5 gp of work per worker per day) on a parts site, worked a
##     day at a time.
##   * Fabricate (poll): one casting shapes up to a 10-ft cube of raw material into finished parts. A ballista or a
##     cauldron is one casting, a mangonel, cannon or ram two, a trebuchet three, a siege tower four: each a 10-minute
##     casting with a 4th-level slot; the parts stay on the map until the last is placed. It takes proficiency with
##     the machine's tools (carpenter's, or smith's for the iron ones) and materials at the usual cost (half the price,
##     seasoned timber or iron stock first) unless the DM says they are on hand. Wagons, carts, sleds, chariots,
##     carriages and rowboats are one casting with carpenter's tools; ships go to the docks. Cannons need the firearms
##     switch (bought, built or fabricated).
##   * Poll: monsters crew machines. A creature that isn't a player's (Intelligence 6 or more, not a beast) beside a
##     machine of its own side works it on its turn (CombatAI). The DM places machines (Objects); a lair fortress may
##     have a ballista behind its gate; raiders at a stronghold from 5th level bring a ram to its gate.
## Simplifications: no ammunition is tracked; the ram's operators don't get total cover from above; a cauldron holds
## boiling oil only; every machine fits one square (as wagons do); wall height isn't modelled (a tower reaches any built
## wall); a tower's occupant can't be targeted from outside at all, by attacks or spells.

const BR := preload("res://scripts/core/breakable.gd")
const FLOOR := EngineBase.FLOOR
const WALL := EngineBase.WALL
const DIFFICULT := EngineBase.DIFFICULT
const WATER := EngineBase.WATER
const PIT := EngineBase.PIT

const CARP := "carpenters_tools"
const SMITH := "smiths_tools"
const FAB_FT := 30
const SETUP_ROUNDS := 100     # 10 minutes to take a machine apart or set it up
const WAGON_REACH := 3        # squares (15 ft) to a wagon when loading one
const RAM_CREW := 4
const CAULDRON_FT := 10
const CAULDRON_DC := 15
const CLIMB_FT := 15
const RAID_RAM_LEVEL := 5

## The machines (DMG p.255-256). load / aim: actions to load and aim; atk: its attack (min: can't hit within that many
## feet); wheels: pushed or towed; pack: can be taken apart into a wagon; casts: Fabricate castings; tool: what builds
## it; cp: price (the DMG gives none: our call); lb: weight as cargo or to push.
const MACHINES := {
	"ballista": {"name": "Ballista", "size": "large", "ac": 15, "hp": 50, "mat": "wood", "load": 1, "aim": 1, "wheels": true, "pack": true, "casts": 1, "tool": CARP, "cp": 40000, "lb": 400,
		"atk": {"name": "Ballista bolt", "to_hit": 6, "dice": "3d10", "type": "piercing", "range": 120, "long": 480, "min": 0},
		"desc": "A massive crossbow on a wheeled frame. Load (1 action), aim (1 action), fire: +6 to hit, 120/480 ft, 3d10 piercing."},
	"cannon": {"name": "Cannon", "size": "large", "ac": 19, "hp": 75, "mat": "iron", "load": 1, "aim": 1, "wheels": true, "pack": true, "casts": 2, "tool": SMITH, "cp": 100000, "lb": 1200, "firearm": true,
		"atk": {"name": "Cannon ball", "to_hit": 6, "dice": "8d10", "type": "bludgeoning", "range": 600, "long": 2400, "min": 0},
		"desc": "An iron barrel on a carriage that hurls a ball with gunpowder. Load (1 action), aim (1 action), fire: +6 to hit, 600/2,400 ft, 8d10 bludgeoning."},
	"mangonel": {"name": "Mangonel", "size": "large", "ac": 15, "hp": 100, "mat": "wood", "load": 2, "aim": 2, "wheels": true, "pack": true, "casts": 2, "tool": CARP, "cp": 50000, "lb": 1500,
		"atk": {"name": "Mangonel stone", "to_hit": 5, "dice": "5d10", "type": "bludgeoning", "range": 200, "long": 800, "min": 60},
		"desc": "A catapult that hurls heavy stones in a high arc. Load (2 actions), aim (2 actions), fire: +5 to hit, 200/800 ft (not within 60 ft), 5d10 bludgeoning."},
	"trebuchet": {"name": "Trebuchet", "size": "huge", "ac": 15, "hp": 150, "mat": "wood", "load": 5, "aim": 2, "wheels": false, "pack": false, "casts": 3, "tool": CARP, "cp": 100000, "lb": 5000,
		"atk": {"name": "Trebuchet stone", "to_hit": 5, "dice": "8d10", "type": "bludgeoning", "range": 300, "long": 1200, "min": 60},
		"desc": "A counterweighted engine that flings great stones. Load (5 actions), aim (2 actions), fire: +5 to hit, 300/1,200 ft (not within 60 ft), 8d10 bludgeoning. Built where it stands."},
	"ram": {"name": "Battering ram", "size": "large", "ac": 15, "hp": 100, "mat": "wood", "wheels": true, "pack": true, "casts": 2, "tool": CARP, "cp": 30000, "lb": 1500, "ram": true,
		"atk": {"name": "Ram", "to_hit": 8, "dice": "3d10", "type": "bludgeoning", "range": 5, "long": 5, "min": 0},
		"desc": "A roofed gallery with an iron-capped log slung inside. Four Medium creatures beside it operate it; one action swings it at an object or wall within 5 ft: +8 to hit, 3d10 bludgeoning."},
	"cauldron": {"name": "Suspended cauldron", "size": "large", "ac": 19, "hp": 20, "mat": "iron", "load": 3, "wheels": false, "pack": true, "casts": 1, "tool": SMITH, "cp": 10000, "lb": 300, "pour": true,
		"atk": {"name": "Boiling oil", "to_hit": 0, "dice": "3d6", "type": "fire", "range": 10, "long": 10, "min": 0},
		"desc": "An iron pot hung to be tipped. Three actions fill it, one tips it: boiling oil on a 10-ft square within 10 ft (DC 15 Dexterity save, 3d6 fire, half on a success)."},
	"tower": {"name": "Siege tower", "size": "gargantuan", "ac": 15, "hp": 200, "mat": "wood", "wheels": true, "pack": false, "casts": 4, "tool": CARP, "cp": 150000, "lb": 6000, "tower": true,
		"desc": "A wheeled wooden tower with slatted walls. Whoever stands in it has total cover from outside, and can climb out over a wall beside it."},
}
const ORDER := ["ballista", "cannon", "mangonel", "trebuchet", "ram", "cauldron", "tower"]
## Drawn vehicles and a rowboat Fabricate shapes in one casting (carpenter's tools): [vehicle kind, item].
const FAB_VEHICLES := {"wagon": "vehicle_wagon", "cart": "vehicle_cart", "sled": "vehicle_sled", "chariot": "vehicle_chariot", "carriage": "vehicle_carriage", "rowboat": "ship_rowboat"}
const FAB_VEH_ORDER := ["wagon", "cart", "sled", "chariot", "carriage", "rowboat"]

const CREW_VERBS := ["sg_load", "sg_aim", "sg_fire", "sg_ram", "sg_tip", "sg_climb", "sg_push"]
const BUILD_VERBS := ["sg_build", "sg_work", "sg_fab", "sg_pack", "sg_unpack"]
const VERBS := ["sg_load", "sg_aim", "sg_fire", "sg_ram", "sg_tip", "sg_climb", "sg_push", "sg_build", "sg_work", "sg_fab", "sg_pack", "sg_unpack"]
const VERB_LABELS := {"sg_load": "Load the engine (or fill the cauldron)", "sg_aim": "Aim the engine at a target", "sg_fire": "Fire the engine",
	"sg_ram": "Swing the battering ram", "sg_tip": "Tip the cauldron", "sg_climb": "Climb out of the siege tower over the wall", "sg_push": "Push or tow the engine (or let go)",
	"sg_build": "Build a siege engine (parts site)", "sg_work": "Work on siege engine parts", "sg_fab": "Fabricate a siege engine or vehicle (4th-level slot)",
	"sg_pack": "Take a siege engine apart and load it onto a wagon", "sg_unpack": "Unload a siege engine and set it up"}

static func info(m: String) -> Dictionary:
	return MACHINES.get(m, {})

static func machine_of(o: Dictionary) -> Dictionary:
	return MACHINES.get(str(o.get("machine", "")), {})

static func is_siege(o: Dictionary) -> bool:
	return str(o.get("k", "")) == "siege"

static func is_parts(o: Dictionary) -> bool:
	return str(o.get("k", "")) == "siege_parts"

static func machines(s: Dictionary) -> Array:
	return MapObjects.list(s).filter(func(o): return is_siege(o))

## Wheeled: pushed, towed and hitched like a wagon (Hauling).
static func mobile(o: Dictionary) -> bool:
	return is_siege(o) and bool(machine_of(o).get("wheels", false))

## What Hauling needs of a machine: its name and weight.
static func veh_info(o: Dictionary) -> Dictionary:
	var d := machine_of(o)
	return {"name": str(d.get("name", "Siege engine")), "lb": int(d.get("lb", 0)), "size": str(d.get("size", "large"))}

static func item_of(m: String) -> String:
	return "siege_" + m

static func firearm_ok(m: String) -> bool:
	return not bool(info(m).get("firearm", false)) or Inventory.firearms_on

# ================================================================ making and placing

## A new machine object of kind `m` at `pos` (not on the map yet).
static func make(m: String, pos: Vector2i, team := "", owner := "", extra := {}) -> Dictionary:
	var d := info(m)
	var o := MapObjects.make("siege", pos, FLOOR, {"machine": m, "name": str(d.get("name", "Siege engine")), "ac": int(d.get("ac", 15)),
		"hp": int(d.get("hp", 50)), "max_hp": int(d.get("hp", 50)), "team": team, "owner": owner})
	if bool(d.get("wheels", false)):
		o.pullers = []
	o.merge(extra, true)
	return o

## Whether a machine can stand on local square p (open ground, nothing else there; underground is fine for a machine
## built or placed there, unlike a wagon).
static func spot_ok(eng: EngineBase, p: Vector2i) -> bool:
	if not eng.in_bounds(p) or eng.cell(p) in [WALL, WATER, PIT]:
		return false
	if not eng.creature_at(p).is_empty():
		return false
	for q in MapObjects.at(eng.s, p):
		if MapObjects.cell_of(q) >= 0 or is_siege(q) or is_parts(q) or MapObjects.is_door(q):
			return false
	return true

static func free_near(eng: EngineBase, at: Vector2i, rad := 6) -> Vector2i:
	for r in rad + 1:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var p := at + Vector2i(dx, dy)
				if spot_ok(eng, p):
					return p
	return Vector2i(-1, -1)

## Put machine `m` on the map at `at` (or the nearest free square, when `near`). Returns the placed object or {}.
static func place(eng: CombatEngine, m: String, at: Vector2i, team := "", owner := "", near := true, extra := {}) -> Dictionary:
	if info(m).is_empty():
		return {}
	var spot := at if spot_ok(eng, at) else (free_near(eng, at) if near else Vector2i(-1, -1))
	if spot.x < 0:
		return {}
	var o := make(m, spot, team, owner, extra)
	o.under = MapObjects._base_terrain(eng.cell(spot))
	var placed := MapObjects.place(eng, o)
	_note_towers(eng.s)
	return placed

## The square-level flag that tells los() to look for siege towers (kept cheap: most maps have none).
static func _note_towers(s: Dictionary) -> void:
	var n := 0
	for o in MapObjects.list(s):
		if is_siege(o) and str(o.get("machine", "")) == "tower":
			n += 1
	if n > 0:
		s.siege_towers = n
	else:
		s.erase("siege_towers")

## Server, after `c` buys a siege engine at the siege works: it's rolled out beside them (Hauling.after_buy).
static func after_buy(eng: CombatEngine, c: Dictionary, m: String) -> Dictionary:
	var o := place(eng, m, c.pos, str(c.get("team", "party")), str(c.get("id", "")))
	if o.is_empty():
		eng.log_line("[color=#888]There's no room here for the %s: it waits at the siege works (the price is returned).[/color]" % str(info(m).name).to_lower())
		Inventory.give_cp(c, int(info(m).cp))
		return {}
	eng.log_line("[color=#ffd166]The %s is rolled out for %s. Stand beside it to crew it; Push / Tow (or hitch an animal) to move it.[/color]" % [str(info(m).name).to_lower(), str(c.get("name", "you"))])
	return o

## From a map file, a saved world or a lair (MapObjects.from_map): the machine's own fields, checked.
static func clean_into(o: Dictionary, q: Dictionary) -> void:
	if is_siege(o):
		var m := str(q.get("machine", "ballista"))
		if not MACHINES.has(m):
			m = "ballista"
		var d := info(m)
		o.machine = m
		o.name = str(q.get("name", d.name)).left(60)
		o.ac = int(d.ac)
		o.max_hp = int(d.hp)
		o.hp = clampi(int(q.get("hp", d.hp)), 1, int(d.hp))
		o.team = str(q.get("team", "")).left(20)
		o.owner = str(q.get("owner", "")).left(40)
		o.loaded = clampi(int(q.get("loaded", 0)), 0, 9)
		if q.get("aim", null) is Dictionary:
			o.aim = _clean_aim(q.aim)
		if bool(d.get("wheels", false)):
			o.pullers = []
	elif is_parts(o):
		var m2 := str(q.get("machine", "ballista"))
		o.machine = m2 if MACHINES.has(m2) else "ballista"
		o.need = maxi(1, int(q.get("need", info(o.machine).cp)))
		o.done = clampi(int(q.get("done", 0)), 0, int(o.need))
		o.casts = clampi(int(q.get("casts", 0)), 0, 9)
		o.paid = bool(q.get("paid", false))
		o.team = str(q.get("team", "party")).left(20)
		o.name = "%s parts" % str(info(o.machine).name)

static func _clean_aim(a: Dictionary) -> Dictionary:
	var out := {"n": clampi(int(a.get("n", 0)), 0, 9)}
	if str(a.get("cid", "")) != "":
		out.cid = str(a.cid).left(40)
	elif a.get("at", null) is Array and a.at.size() == 2:
		out.at = [int(a.at[0]), int(a.at[1])]
	return out

# ================================================================ crew

## Machines within 5 ft of creature `c`, nearest first.
static func beside(eng: EngineBase, c: Dictionary) -> Array:
	if not c.has("pos"):
		return []
	var out: Array = machines(eng.s).filter(func(o): return eng.dist_to_cell(c, o.pos) <= 5)
	out.sort_custom(func(a, b): return eng.dist_to_cell(c, a.pos) < eng.dist_to_cell(c, b.pos))
	return out

## Creatures of team `team` that can work machine o (within 5 ft, conscious, able to act).
static func crew_of(eng: EngineBase, o: Dictionary, team: String) -> Array:
	return eng.all_combatants().filter(func(q): return q.has("pos") and str(q.get("team", "")) == team and eng.alive(q) and int(q.get("hp", 0)) > 0 \
		and not q.get("dead", false) and not eng.is_incapacitated(q) and eng.dist_to_cell(q, o.pos) <= 5 and not q.get("no_attack", false))

## How many Medium creatures a crew counts as (a Large one counts as two, Huge three, Gargantuan four; Tiny none).
static func crew_weight(cs: Array) -> int:
	var n := 0
	for q in cs:
		n += {"tiny": 0, "small": 1, "medium": 1, "large": 2, "huge": 3, "gargantuan": 4}.get(str(q.get("size", "medium")), 1)
	return n

static func needs_load(o: Dictionary) -> int:
	return int(machine_of(o).get("load", 0))

static func loaded(o: Dictionary) -> bool:
	return needs_load(o) > 0 and int(o.get("loaded", 0)) >= needs_load(o)

static func aimed(o: Dictionary) -> bool:
	var need := int(machine_of(o).get("aim", 0))
	return need > 0 and o.get("aim", null) is Dictionary and int(o.aim.get("n", 0)) >= need

## Ranged machines: ballista, cannon, mangonel, trebuchet.
static func shoots(o: Dictionary) -> bool:
	var d := machine_of(o)
	return int(d.get("aim", 0)) > 0

## A short line on how the machine stands ("Loaded · aimed at the goblin").
static func status(eng: EngineBase, o: Dictionary) -> String:
	var d := machine_of(o)
	if d.get("pour", false):
		return "Full of boiling oil" if loaded(o) else "Filled %d / %d" % [int(o.get("loaded", 0)), int(d.load)]
	if not shoots(o):
		return ""
	var bits: PackedStringArray = []
	bits.append("Loaded" if loaded(o) else "Loading %d / %d" % [int(o.get("loaded", 0)), int(d.load)])
	if o.get("aim", null) is Dictionary:
		var tn := aim_name(eng, o)
		bits.append(("aimed at %s" % tn) if aimed(o) else "aiming %d / %d at %s" % [int(o.aim.get("n", 0)), int(d.aim), tn])
	return " · ".join(bits)

static func aim_name(eng: EngineBase, o: Dictionary) -> String:
	var a = o.get("aim", null)
	if not a is Dictionary:
		return ""
	if str(a.get("cid", "")) != "":
		var t := eng.C(str(a.cid))
		return str(t.get("name", "someone")) if not t.is_empty() else "someone"
	var p := _aim_pos(a)
	for q in MapObjects.at(eng.s, p):
		if MapObjects.destructible(q):
			return "the " + MapObjects.name_of(q).to_lower()
	return "the wall"

static func _aim_pos(a: Dictionary) -> Vector2i:
	var at = a.get("at", [])
	return Vector2i(int(at[0]), int(at[1])) if at is Array and at.size() == 2 else Vector2i(-1, -1)

## Feet from machine o to square p (5e grid: every square 5 ft, diagonals too).
static func ft_to(eng: EngineBase, o: Dictionary, p: Vector2i) -> int:
	return eng.cheb(o.pos, p) * 5

static func ft_to_c(eng: EngineBase, o: Dictionary, t: Dictionary) -> int:
	var best := 99999
	for q in eng.occupied_cells(t):
		best = mini(best, eng.cheb(o.pos, q) * 5)
	return best

## Whether machine o can shoot at square p: within long range, past its least range, in its line of sight.
static func can_reach(eng: EngineBase, o: Dictionary, p: Vector2i) -> bool:
	var a: Dictionary = machine_of(o).get("atk", {})
	var ft := ft_to(eng, o, p)
	return ft <= int(a.get("long", 0)) and ft >= maxi(5, int(a.get("min", 0))) and eng.los_cells(o.pos, p)

static func can_reach_c(eng: EngineBase, o: Dictionary, t: Dictionary) -> bool:
	if t.is_empty() or not t.has("pos") or not eng.alive(t) or t.get("dead", false):
		return false
	var a: Dictionary = machine_of(o).get("atk", {})
	var ft := ft_to_c(eng, o, t)
	if ft > int(a.get("long", 0)) or ft < maxi(5, int(a.get("min", 0))):
		return false
	if tower_hides(eng, o.pos, t):
		return false
	return eng.occupied_cells(t).any(func(q): return eng.los_cells(o.pos, q))

## The machine's attack, as an engine attack (ranged; never a spell; no rider of the crew's own applies).
static func attack(o: Dictionary) -> Dictionary:
	var a: Dictionary = machine_of(o).get("atk", {})
	return {"name": str(a.get("name", "Siege engine")), "melee": bool(machine_of(o).get("ram", false)), "to_hit": int(a.get("to_hit", 0)),
		"damage": [{"dice": str(a.get("dice", "1d10")), "type": str(a.get("type", "bludgeoning"))}], "range": int(a.get("range", 5)),
		"long_range": int(a.get("long", 5)), "reach": 5, "siege": true}

## Stand-in targets machine o could be aimed at: creatures, breakable objects and wall squares in range and in sight.
## {"k": "siege_aim", "pos", "name", "cid"?}.
static func aim_targets(eng: EngineBase, o: Dictionary) -> Array:
	var out: Array = []
	if not shoots(o):
		return out
	for t in eng.all_combatants():
		if t.has("pos") and can_reach_c(eng, o, t) and not t.get("hidden", false):
			out.append({"k": "siege_aim", "pos": t.pos, "name": str(t.get("name", "Creature")), "cid": str(t.id)})
	for q in MapObjects.list(eng.s):
		if q == o or not MapObjects.destructible(q) or MapObjects.hidden(q) or BR.is_section(q):
			continue
		if can_reach(eng, o, q.pos):
			out.append({"k": "siege_aim", "pos": q.pos, "name": MapObjects.name_of(q)})
	# Wall squares facing open ground (Breakable), within normal range (and at most 200 ft: a far wall is picked by its square).
	if BR.on(eng.s):
		var a: Dictionary = machine_of(o).get("atk", {})
		var sq := mini(int(a.get("range", 60)), 200) / 5
		for y in range(o.pos.y - sq, o.pos.y + sq + 1):
			for x in range(o.pos.x - sq, o.pos.x + sq + 1):
				var p := Vector2i(x, y)
				if not eng.in_bounds(p) or eng.cell(p) != WALL or not BR.exposed(eng, p) or not can_reach(eng, o, p):
					continue
				if BR.material_at(eng, p) == "" and not MapObjects.at(eng.s, p).any(func(q): return MapObjects.destructible(q)):
					continue
				out.append({"k": "siege_aim", "pos": p, "name": "Wall"})
	return out

## The machine `c` would work with verb `aid` now ({} when none fits): the nearest one beside it that the verb suits.
static func machine_for(eng: EngineBase, c: Dictionary, aid: String) -> Dictionary:
	for o in beside(eng, c):
		if fits(eng, c, aid, o):
			return o
	return {}

static func fits(eng: EngineBase, c: Dictionary, aid: String, o: Dictionary) -> bool:
	var d := machine_of(o)
	match aid:
		"sg_load": return needs_load(o) > 0 and not loaded(o)
		"sg_aim": return shoots(o) and loaded(o) and not aimed(o)
		"sg_fire": return shoots(o) and loaded(o) and aimed(o)
		"sg_ram": return bool(d.get("ram", false))
		"sg_tip": return bool(d.get("pour", false)) and loaded(o)
		"sg_push": return mobile(o)
		"sg_pack": return bool(d.get("pack", false))
		"sg_climb": return bool(d.get("tower", false)) and c.get("pos", null) == o.pos
	return false

# ================================================================ actions

## The siege actions `c` has right now (MapObjects.actions): crew verbs only beside a machine; building verbs only
## with the tools or Fabricate (they join the ⛏ Build entry).
static func actions(eng: CombatEngine, c: Dictionary) -> Array:
	var out: Array = []
	if not c.has("pos"):
		return out
	var fight: bool = eng.s.get("in_combat", false)
	var cost := "action" if fight else "free"
	var near := beside(eng, c)
	if not near.is_empty() and not c.get("no_attack", false):
		var add := func(id: String, nm: String, desc: String, target: String, rng: int, extra := {}) -> void:
			var a: Dictionary = eng._act(id, nm, "object", cost if id != "sg_climb" else "free", target, rng, desc, {"cat": "basic"})
			a.merge(extra, true)
			if fight and id != "sg_climb" and id != "sg_push" and not eng.can_pay(c, "action"):
				a.enabled = false
				a.reason = "No action left this turn"
			out.append(a)
		var fits_any := func(aid: String) -> bool: return near.any(func(o): return fits(eng, c, aid, o))
		if near.any(func(o): return needs_load(o) > 0):
			add.call("sg_load", "Load Siege Engine", "Your action: the next step of loading the engine beside you (a ballista or cannon takes 1 action, a mangonel 2, a trebuchet 5; a cauldron takes 3 to fill). Crew members share the steps.", "object", 5)
			if not fits_any.call("sg_load"):
				out[-1].enabled = false
				out[-1].reason = "It's already loaded"
		if near.any(func(o): return shoots(o)):
			add.call("sg_aim", "Aim Siege Engine", "Your action: aim the loaded engine beside you at a creature, an object or a wall square in its range and sight (a mangonel or trebuchet takes 2 actions to aim and can't hit within 60 ft).", "object", 2400)
			if not fits_any.call("sg_aim"):
				out[-1].enabled = false
				out[-1].reason = "Load it first" if not near.any(func(o): return loaded(o)) else "It's already aimed: fire"
			add.call("sg_fire", "Fire Siege Engine", "Your action: fire the loaded, aimed engine beside you. It makes its own attack from its square (+6 for a ballista or cannon, +5 for a mangonel or trebuchet). Then it must be loaded and aimed again.", "object", 5)
			if not fits_any.call("sg_fire"):
				out[-1].enabled = false
				out[-1].reason = "Load and aim it first"
		if fits_any.call("sg_ram"):
			add.call("sg_ram", "Swing Battering Ram", "Your action: swing the ram beside you at an object or wall within 5 ft of it (+8, 3d10 bludgeoning). It takes four Medium creatures beside the ram (a Large one counts as two).", "object", 10)
			var rm := machine_for(eng, c, "sg_ram")
			if crew_weight(crew_of(eng, rm, str(c.get("team", "")))) < RAM_CREW:
				out[-1].enabled = false
				out[-1].reason = "It takes four Medium creatures beside the ram"
		if near.any(func(o): return bool(machine_of(o).get("pour", false))):
			add.call("sg_tip", "Tip Cauldron", "Your action: tip the full cauldron beside you onto a 10-ft square within 10 ft of it: DC 15 Dexterity save, 3d6 fire damage, half on a success.", "object", 15)
			if not fits_any.call("sg_tip"):
				out[-1].enabled = false
				out[-1].reason = "Fill it first (3 actions)"
		if fits_any.call("sg_climb"):
			var cl: Dictionary = eng._act("sg_climb", "Climb Over the Wall", "object", "free", "object", 25, "Climb out of the siege tower over the wall beside it onto the ground beyond (15 ft of your movement in a fight).", {"cat": "basic"})
			if fight and eng.move_budget(c) < CLIMB_FT:
				cl.enabled = false
				cl.reason = "Takes 15 ft of movement"
			out.append(cl)
		if fits_any.call("sg_push") and str(c.get("kind", "")) == "pc":
			var holding := near.any(func(o): return str(c.id) in o.get("pullers", []))
			add.call("sg_push", "Let Go" if holding else "Push / Tow Engine", "Take hold of the wheeled engine beside you to push or tow it as you walk (you move up to twice your carrying capacity, PHB p.176), or let go of it.", "object", 5)
	out.append_array(build_actions(eng, c))
	return out

## The ⛏ Build verbs for siege engines: build by hand, work on parts, Fabricate, take apart and set up.
static func build_actions(eng: CombatEngine, c: Dictionary) -> Array:
	var out: Array = []
	if str(c.get("kind", "")) != "pc":
		return out
	var why := ""
	if not BR.on(eng.s):
		why = "The DM keeps this map as it is (Changeable world is off)"
	elif eng.s.get("in_combat", false):
		why = "That takes minutes or days: not in a fight"
	var add := func(id: String, nm: String, desc: String, extra := {}) -> void:
		var a: Dictionary = eng._act(id, nm, "object", "free", "object", int(extra.get("range", 5)), desc, {"cat": "basic", "more": true})
		a.merge(extra, true)
		if why != "":
			a.enabled = false
			a.reason = why
		out.append(a)
	var hand: Array = []
	for m in ORDER:
		var d := info(m)
		if MapObjects.BLD.can_work(c, str(d.tool)) and firearm_ok(m):
			hand.append([m, "%s: %s of materials, %s of work" % [d.name, Inventory.fmt_cp(int(d.cp) / 2), Inventory.fmt_cp(int(d.cp))]])
	if not hand.is_empty():
		add.call("sg_build", "Siege Engine Parts", "Lay out the parts of a siege engine on a square next to you and pay for all its materials (half its price; seasoned timber or iron stock you carry pays first). Then work on it a day at a time (5 gp of progress a day per worker, PHB crafting; helpers within 10 ft with the same tools share it).",
			{"choices": hand, "choice_key": "machine", "choice_title": "Which siege engine?"})
	if MapObjects.list(eng.s).any(func(o): return is_parts(o)):
		add.call("sg_work", "Work on Engine", "Work on the siege engine parts within 5 ft: a day (8 hours), or until it's done.",
			{"choices": [["day", "A day's work (8 hours)"], ["all", "Until it's finished"]], "choice_key": "how", "choice_title": "How long?"})
	if MapObjects.BLD.knows_fab(eng, c):
		var fab: Array = []
		for m in ORDER:
			var d2 := info(m)
			if firearm_ok(m) and MapObjects.BLD.proficient(c, str(d2.tool)):
				fab.append([m, "%s: %d casting%s, %s of materials each" % [d2.name, int(d2.casts), "" if int(d2.casts) == 1 else "s", Inventory.fmt_cp(stage_cp(m))]])
		if MapObjects.BLD.proficient(c, CARP):
			for vk in FAB_VEH_ORDER:
				var it := Data.item(str(FAB_VEHICLES[vk]))
				if not it.is_empty():
					fab.append([vk, "%s: 1 casting, %s of materials" % [it.name, Inventory.fmt_cp(int(ceil(int(it.price) / 2.0)))]])
		if not fab.is_empty():
			add.call("sg_fab", "Fabricate Engine", "Cast Fabricate (a 4th-level slot, 10 minutes) to shape up to a 10-ft cube of raw material into a siege engine's parts, or a whole wagon, cart, sled, chariot, carriage or rowboat, within 30 ft. Bigger engines take several castings on the same parts. Takes proficiency with the engine's tools; materials cost half the price unless the DM says they're on hand.",
				{"choices": fab, "choice_key": "what", "choice_title": "Fabricate what?", "range": FAB_FT})
	var packable := beside(eng, c).filter(func(o): return bool(machine_of(o).get("pack", false)))
	if not packable.is_empty() and not wagons_near(eng, c.pos, WAGON_REACH).is_empty():
		add.call("sg_pack", "Load onto Wagon", "Take the siege engine beside you apart (10 minutes) and load it onto a wagon or cart within 15 ft: it rides as cargo.")
	var have := cargo_near(eng, c)
	if not have.is_empty():
		var ch: Array = []
		for m in have:
			ch.append([m, str(info(m).name)])
		add.call("sg_unpack", "Set Up Engine", "Unload a siege engine from a wagon or cart within 5 ft (or your pack) and set it up on a square next to you (10 minutes).",
			{"choices": ch, "choice_key": "machine", "choice_title": "Set up which engine?"})
	return out

## Materials (cp) for one Fabricate casting of machine `m`: half its price shared over its castings.
static func stage_cp(m: String) -> int:
	var d := info(m)
	return int(ceil(int(d.cp) / 2.0 / maxf(1.0, float(d.casts))))

## Wagons and carts within `r` squares of p.
static func wagons_near(eng: EngineBase, p: Vector2i, r: int) -> Array:
	return MapObjects.list(eng.s).filter(func(o): return str(o.get("k", "")) == "vehicle" and eng.cheb(o.pos, p) <= r)

## Machines `c` could set up: in a wagon or cart within 5 ft, or in its own pack.
static func cargo_near(eng: EngineBase, c: Dictionary) -> Array:
	var seen := {}
	var holders: Array = wagons_near(eng, c.pos, 1).map(func(o): return MapObjects.store_of(o))
	holders.append(c)
	for h in holders:
		for e in Inventory.list(h):
			var m := str(Inventory.def(e).get("siege", ""))
			if MACHINES.has(m):
				seen[m] = true
	return seen.keys()

# ================================================================ targets (MapObjects.valid_targets / target_at)

static func targets(eng: CombatEngine, c: Dictionary, a: Dictionary) -> Array:
	var aid := str(a.get("id", ""))
	var picked: Dictionary = a.get("picked", {})
	match aid:
		"sg_load", "sg_fire", "sg_push", "sg_pack":
			return beside(eng, c).filter(func(o): return fits(eng, c, aid, o))
		"sg_aim":
			var o := machine_for(eng, c, "sg_aim")
			return aim_targets(eng, o) if not o.is_empty() else []
		"sg_ram":
			var r := machine_for(eng, c, "sg_ram")
			return ram_targets(eng, r) if not r.is_empty() else []
		"sg_tip":
			var k := machine_for(eng, c, "sg_tip")
			return pour_spots(eng, k) if not k.is_empty() else []
		"sg_climb":
			var tw := machine_for(eng, c, "sg_climb")
			return climb_spots(eng, tw) if not tw.is_empty() else []
	return build_spots(eng, c, aid, picked)

static func target_at(eng: CombatEngine, c: Dictionary, a: Dictionary, cell: Vector2i) -> Dictionary:
	for o in targets(eng, c, a):
		if o.pos == cell:
			return o
	return {}

## Objects and wall squares within 5 ft of ram r.
static func ram_targets(eng: EngineBase, r: Dictionary) -> Array:
	var out: Array = []
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var p: Vector2i = r.pos + Vector2i(dx, dy)
			if p == r.pos or not eng.in_bounds(p):
				continue
			var done := false
			for q in MapObjects.at(eng.s, p):
				if MapObjects.destructible(q) and not BR.is_section(q) and not MapObjects.hidden(q):
					out.append({"k": "siege_aim", "pos": p, "name": MapObjects.name_of(q)})
					done = true
					break
			if not done and eng.cell(p) == WALL and BR.on(eng.s) and not BR.section_at(eng, p).is_empty():
				out.append({"k": "siege_aim", "pos": p, "name": "Wall"})
	return out

## Squares a cauldron can pour onto: within 10 ft of it (not its own), the corner of a 10-ft square.
static func pour_spots(eng: EngineBase, k: Dictionary) -> Array:
	var out: Array = []
	var r := CAULDRON_FT / 5
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var p: Vector2i = k.pos + Vector2i(dx, dy)
			if p != k.pos and eng.in_bounds(p) and eng.cell(p) != WALL:
				out.append({"k": "siege_aim", "pos": p, "name": "Square"})
	return out

## The four squares of the 10-ft square poured at p (it reaches away from the cauldron at k).
static func pour_area(k: Vector2i, p: Vector2i) -> Array:
	var dx := 1 if p.x >= k.x else -1
	var dy := 1 if p.y >= k.y else -1
	return [p, p + Vector2i(dx, 0), p + Vector2i(0, dy), p + Vector2i(dx, dy)]

## Walls a siege tower reaches: built walls (not natural rock or trees) and closed doors.
static func climbable(eng: EngineBase, p: Vector2i) -> bool:
	if not eng.in_bounds(p) or eng.cell(p) != WALL:
		return false
	if MapObjects.at(eng.s, p).any(func(q): return MapObjects.is_door(q)):
		return true
	var mt := BR.material_at(eng, p)
	return mt in ["wood", "palisade", "stone", "iron", "conjured", "ice", "earth"] or (mt == "" and str(eng.s.get("terrain", "")) != "cave")

## Where a creature in siege tower tw can climb down: the first open square past a wall beside the tower (up to
## three squares of wall), straight out on each side.
static func climb_spots(eng: EngineBase, tw: Dictionary) -> Array:
	var out: Array = []
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var p: Vector2i = tw.pos + d
		if not climbable(eng, p):
			continue
		var n := 0
		while n < 3 and climbable(eng, p):
			p += d
			n += 1
		if eng.in_bounds(p) and not eng.cell(p) in [WALL, WATER, PIT] and eng.creature_at(p).is_empty():
			out.append({"k": "siege_aim", "pos": p, "name": "Beyond the wall"})
	return out

# ================================================================ running the verbs

## Run siege verb `a` at `cell` (MapObjects.execute). Returns false (and logs why) when it can't be done.
static func execute(eng: CombatEngine, c: Dictionary, a: Dictionary, cell: Vector2i) -> bool:
	var aid := str(a.id)
	var picked: Dictionary = a.get("picked", {})
	if aid in BUILD_VERBS:
		return build_execute(eng, c, aid, picked, cell)
	var fight: bool = eng.s.get("in_combat", false)
	if fight and aid != "sg_climb" and aid != "sg_push" and not eng.can_pay(c, "action"):
		eng.log_line("[color=#888]%s has no action left.[/color]" % eng.nm(c))
		return false
	match aid:
		"sg_load":
			var o := _picked_machine(eng, c, aid, cell)
			if o.is_empty():
				eng.log_line("[color=#888]There's no engine beside %s to load.[/color]" % eng.nm(c))
				return false
			eng.pay(c, "action")
			load_step(eng, c, o)
			return true
		"sg_aim":
			var o2 := machine_for(eng, c, "sg_aim")
			if o2.is_empty():
				eng.log_line("[color=#888]Load the engine before aiming it.[/color]")
				return false
			var t := target_at(eng, c, a, cell)
			if t.is_empty():
				eng.log_line("[color=#888]The %s can't reach that (range, line of sight, or too close).[/color]" % MapObjects.name_of(o2).to_lower())
				return false
			eng.pay(c, "action")
			aim_step(eng, c, o2, t)
			return true
		"sg_fire":
			var o3 := _picked_machine(eng, c, aid, cell)
			if o3.is_empty():
				eng.log_line("[color=#888]Load and aim the engine first.[/color]")
				return false
			eng.pay(c, "action")
			fire(eng, c, o3)
			return true
		"sg_ram":
			var r := machine_for(eng, c, "sg_ram")
			if r.is_empty():
				return false
			if crew_weight(crew_of(eng, r, str(c.get("team", "")))) < RAM_CREW:
				eng.log_line("[color=#888]It takes four Medium creatures beside the ram to swing it.[/color]")
				return false
			if target_at(eng, c, a, cell).is_empty():
				eng.log_line("[color=#888]The ram can only strike an object or a wall within 5 ft of it.[/color]")
				return false
			eng.pay(c, "action")
			ram(eng, c, r, cell)
			return true
		"sg_tip":
			var k := machine_for(eng, c, "sg_tip")
			if k.is_empty() or eng.cheb(k.pos, cell) > CAULDRON_FT / 5 or cell == k.pos:
				eng.log_line("[color=#888]The cauldron pours onto a square within 10 ft of it.[/color]")
				return false
			eng.pay(c, "action")
			tip(eng, c, k, cell)
			return true
		"sg_climb":
			var tw := machine_for(eng, c, "sg_climb")
			if tw.is_empty() or target_at(eng, c, a, cell).is_empty():
				eng.log_line("[color=#888]Climb out over a wall beside the tower, onto open ground beyond it.[/color]")
				return false
			return climb(eng, c, tw, cell)
		"sg_push":
			var o4 := _picked_machine(eng, c, aid, cell)
			if o4.is_empty():
				return false
			return push(eng, c, o4)
	return false

static func _picked_machine(eng: EngineBase, c: Dictionary, aid: String, cell: Vector2i) -> Dictionary:
	for o in beside(eng, c):
		if o.pos == cell and fits(eng, c, aid, o):
			return o
	return machine_for(eng, c, aid)

## One action toward loading machine o (filling a cauldron).
static func load_step(eng: CombatEngine, c: Dictionary, o: Dictionary) -> void:
	var need := needs_load(o)
	o.loaded = mini(need, int(o.get("loaded", 0)) + 1)
	var nm := MapObjects.name_of(o).to_lower()
	if bool(machine_of(o).get("pour", false)):
		eng.log_line(("%s fills the %s with oil and stokes the fire under it: it's full and boiling." if loaded(o) else "%s hauls oil up to the %s (%d / %d).") % ([eng.nm(c), nm] if loaded(o) else [eng.nm(c), nm, int(o.loaded), need]))
	else:
		eng.log_line(("%s finishes loading the %s." if loaded(o) else "%s works at loading the %s (%d / %d).") % ([eng.nm(c), nm] if loaded(o) else [eng.nm(c), nm, int(o.loaded), need]))
	eng.sfx("pickup", str(c.get("id", "")))

## One action aiming machine o at stand-in target t (a new target starts the aim over).
static func aim_step(eng: CombatEngine, c: Dictionary, o: Dictionary, t: Dictionary) -> void:
	var key := {"cid": str(t.cid)} if str(t.get("cid", "")) != "" else {"at": [t.pos.x, t.pos.y]}
	var cur = o.get("aim", null)
	var same: bool = cur is Dictionary and ((key.has("cid") and str(cur.get("cid", "")) == key.cid) or (key.has("at") and cur.get("at", null) is Array and _aim_pos(cur) == t.pos))
	var n := (int(cur.get("n", 0)) if same else 0) + 1
	key.n = mini(n, int(machine_of(o).aim))
	o.aim = key
	var nm := MapObjects.name_of(o).to_lower()
	eng.log_line(("%s swings the %s round onto %s: aimed." if aimed(o) else "%s works the %s round toward %s (%d / %d).") % ([eng.nm(c), nm, aim_name(eng, o)] if aimed(o) else [eng.nm(c), nm, aim_name(eng, o), int(key.n), int(machine_of(o).aim)]))

## Whether machine o's aim still holds (its creature alive, in range and sight; its square still standing).
static func aim_ok(eng: EngineBase, o: Dictionary) -> bool:
	var a = o.get("aim", null)
	if not a is Dictionary:
		return false
	if str(a.get("cid", "")) != "":
		return can_reach_c(eng, o, eng.C(str(a.cid)))
	return can_reach(eng, o, _aim_pos(a))

## Fire machine o (loaded and aimed) at its target, then it needs loading and aiming again.
static func fire(eng: CombatEngine, c: Dictionary, o: Dictionary) -> void:
	var nm := MapObjects.name_of(o)
	var atk := attack(o)
	var a: Dictionary = o.aim
	o.loaded = 0
	o.erase("aim")
	eng.sfx("cannon" if str(o.machine) == "cannon" else "bow", str(c.get("id", "")))
	if str(a.get("cid", "")) != "":
		var t := eng.C(str(a.cid))
		if not can_reach_c(eng, o, t):
			eng.log_line("%s fires the %s, but %s is out of its reach now: the shot goes wide." % [eng.nm(c), nm.to_lower(), str(t.get("name", "the target"))])
			eng.fx("bolt", o.pos, t.get("pos", o.pos), "#ffffff", [], "bow")
			return
		shoot_creature(eng, c, o, t, atk)
		return
	var p := _aim_pos(a)
	if not can_reach(eng, o, p):
		eng.log_line("%s fires the %s, but the target can't be reached any more: the shot goes wide." % [eng.nm(c), nm.to_lower()])
		return
	shoot_square(eng, c, o, p, atk)

## The machine's attack on creature t (rolled from the machine's square): its own bonus, the target's AC and cover.
static func shoot_creature(eng: CombatEngine, c: Dictionary, o: Dictionary, t: Dictionary, atk: Dictionary) -> Dictionary:
	var home: Vector2i = c.pos
	c.pos = o.pos
	var res: Dictionary = eng.roll_attack(c, t, atk, {"melee": bool(atk.get("melee", false))})
	c.pos = home
	t = res.get("target", t)
	eng.fx("slash" if atk.get("melee", false) else "bolt", o.pos, t.get("pos", o.pos), "#ffffff", [], "blunt" if atk.get("melee", false) else "bow")
	if not res.get("hit", false):
		eng.log_line("%s fires the %s at %s and misses (%d vs AC %d)." % [eng.nm(c), MapObjects.name_of(o).to_lower(), eng.nm(t), int(res.get("total", 0)), int(res.get("ac", 0))])
		return res
	var parts: Array = []
	for d in atk.damage:
		parts.append({"amount": int(Dice.roll(str(d.dice), {"crit": bool(res.get("crit", false))}).total), "type": str(d.type)})
	eng.log_line("%s fires the %s: %s %s (%d vs AC %d)." % [eng.nm(c), MapObjects.name_of(o).to_lower(), str(atk.name).to_lower(), "crits " + eng.nm(t) if res.get("crit", false) else "hits " + eng.nm(t), int(res.get("total", 0)), int(res.get("ac", 0))])
	eng.apply_damage(t, parts, c, {})
	return res

## The machine's attack on whatever stands at square p: an object, a door or a wall section (Breakable).
static func shoot_square(eng: CombatEngine, c: Dictionary, o: Dictionary, p: Vector2i, atk: Dictionary) -> void:
	var tgt: Dictionary = {}
	for q in MapObjects.at(eng.s, p):
		if MapObjects.destructible(q) and not BR.is_section(q) and q != o:
			tgt = q
			break
	if tgt.is_empty():
		tgt = BR.section_at(eng, p)
		if not tgt.is_empty():
			tgt = BR.materialize(eng, tgt)
	if tgt.is_empty():
		eng.log_line("%s fires the %s: the shot crashes into the ground." % [eng.nm(c), MapObjects.name_of(o).to_lower()])
		eng.fx("burst", p, p, "#c8a070", [p], "smash")
		return
	var home: Vector2i = c.pos
	c.pos = o.pos
	var a2 := atk.duplicate(true)
	a2.name = "the %s (%s)" % [MapObjects.name_of(o).to_lower(), str(atk.name).to_lower()]
	MapObjects._attack_object(eng, c, tgt, a2)
	c.pos = home

## Swing ram r at what stands at square p.
static func ram(eng: CombatEngine, c: Dictionary, r: Dictionary, p: Vector2i) -> void:
	eng.log_line("%s and the crew drive the battering ram forward!" % eng.nm(c))
	shoot_square(eng, c, r, p, attack(r))
	eng.sfx("smash", str(c.get("id", "")))

## Tip cauldron k onto the 10-ft square at p.
static func tip(eng: CombatEngine, c: Dictionary, k: Dictionary, p: Vector2i) -> void:
	k.loaded = 0
	var area := pour_area(k.pos, p)
	eng.log_line("[color=#ffb347]%s tips the cauldron: boiling oil pours down![/color]" % eng.nm(c))
	eng.fx("burst", p, p, "#e8a040", area, "splash")
	var hit: Array = []
	for q in area:
		var t: Dictionary = eng.creature_at(q)
		if not t.is_empty() and not t in hit and eng.alive(t):
			hit.append(t)
	if hit.is_empty():
		eng.log_line("  The oil spatters on empty ground.")
	for t in hit:
		var saved: bool = eng.saving_throw(t, "dex", CAULDRON_DC, c, {})
		var dmg := int(Dice.roll("3d6").total)
		eng.log_line("  %s %s." % [eng.nm(t), "leaps aside from most of it (DEX save)" if saved else "is scalded"])
		eng.apply_damage(t, [{"amount": eng.save_dmg(t, "dex", saved, dmg, true, false), "type": "fire"}], c, {})

## Climb from siege tower tw over the wall onto square p.
static func climb(eng: CombatEngine, c: Dictionary, tw: Dictionary, p: Vector2i) -> bool:
	if eng.s.get("in_combat", false):
		if eng.move_budget(c) < CLIMB_FT:
			eng.log_line("[color=#888]Climbing over takes 15 ft of movement.[/color]")
			return false
		c.turn.moved = int(c.turn.get("moved", 0)) + CLIMB_FT
	var was: Vector2i = c.pos
	c.pos = p
	eng.events.append({"t": "move", "cid": str(c.id), "path": [was, p], "climb": true})
	eng.log_line("%s climbs out of the siege tower, over the wall and down the far side." % eng.nm(c))
	return true

## Take hold of wheeled machine o to push or tow it (or let go).
static func push(eng: CombatEngine, c: Dictionary, o: Dictionary) -> bool:
	var pl: Array = o.get("pullers", [])
	if str(c.id) in pl:
		pl.erase(str(c.id))
		o.pullers = pl
		eng.log_line("%s lets go of the %s." % [eng.nm(c), MapObjects.name_of(o).to_lower()])
		return true
	for v in Hauling.vehicles(eng.s):
		if str(c.id) in v.get("pullers", []):
			eng.log_line("[color=#888]%s already has hold of the %s.[/color]" % [eng.nm(c), MapObjects.name_of(v).to_lower()])
			return false
	if eng.s.get("in_combat", false):
		eng.pay(c, "action")
	pl.push_front(str(c.id))
	o.pullers = pl
	eng.log_line("%s takes hold of the %s (can move %d lb; it weighs %d lb). It rolls along behind as %s walks." % [eng.nm(c), MapObjects.name_of(o).to_lower(),
		Hauling.pull_cap(eng, o), int(veh_info(o).lb), eng.nm(c)])
	return true

# ================================================================ total cover in a siege tower

## Whether creature t stands in a siege tower and `from` (a square) is outside it: total cover (no line of sight for
## attacks or spells aimed at t). Cheap when the map has no towers.
static func tower_hides(eng: EngineBase, from: Vector2i, t: Dictionary) -> bool:
	if int(eng.s.get("siege_towers", 0)) <= 0 or not t.has("pos"):
		return false
	for o in MapObjects.list(eng.s):
		if is_siege(o) and str(o.get("machine", "")) == "tower" and o.pos == t.pos:
			return from != o.pos
	return false

# ================================================================ building, Fabricate, wagons

static func build_spots(eng: CombatEngine, c: Dictionary, aid: String, picked: Dictionary) -> Array:
	var out: Array = []
	if not c.has("pos"):
		return out
	var r := FAB_FT / 5 if aid == "sg_fab" else 1
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var p: Vector2i = c.pos + Vector2i(dx, dy)
			var sp := build_spot(eng, c, aid, picked, p)
			if not sp.is_empty():
				out.append(sp)
	return out

## The stand-in target for build verb `aid` at square p, or {}.
static func build_spot(eng: CombatEngine, c: Dictionary, aid: String, picked: Dictionary, p: Vector2i) -> Dictionary:
	if not eng.in_bounds(p):
		return {}
	var reach := FAB_FT if aid == "sg_fab" else 5
	if eng.dist_to_cell(c, p) > reach:
		return {}
	var sp := {"k": "build_spot", "pos": p, "aid": aid, "name": "Square"}
	match aid:
		"sg_build", "sg_unpack":
			if p == c.pos or not spot_ok(eng, p) or MapObjects.BLD.plot_problem(eng, p) != "":
				return {}
			sp.what = "Set it here" if aid == "sg_unpack" else "Lay out the parts here"
			return sp
		"sg_work":
			for o in MapObjects.at(eng.s, p):
				if is_parts(o):
					sp.name = MapObjects.name_of(o)
					sp.what = parts_text(o)
					return sp
			return {}
		"sg_pack":
			for o in MapObjects.at(eng.s, p):
				if is_siege(o) and bool(machine_of(o).get("pack", false)):
					sp.name = MapObjects.name_of(o)
					sp.what = "Take it apart and load it"
					return sp
			return {}
		"sg_fab":
			if not eng.occupied_cells(c).any(func(q): return eng.los_cells(q, p)):
				return {}
			var what := str(picked.get("what", ""))
			if FAB_VEHICLES.has(what):
				if what == "rowboat":
					return sp if eng.cell(p) == WATER and MapObjects.at(eng.s, p).is_empty() else {}
				return sp if spot_ok(eng, p) and MapObjects.BLD.plot_problem(eng, p) == "" else {}
			for o in MapObjects.at(eng.s, p):
				if is_parts(o) and (what == "" or str(o.machine) == what):
					sp.name = MapObjects.name_of(o)
					sp.what = parts_text(o)
					return sp
			if p != c.pos and spot_ok(eng, p) and MapObjects.BLD.plot_problem(eng, p) == "":
				sp.what = "Fabricate here"
				return sp
			return {}
	return {}

static func parts_text(o: Dictionary) -> String:
	return "%s of %s done (%d of %d castings' worth)" % [Inventory.fmt_cp(int(o.get("done", 0))), Inventory.fmt_cp(int(o.get("need", 1))),
		int(floor(float(o.get("done", 0)) * int(info(str(o.machine)).casts) / maxf(1.0, float(o.get("need", 1))))), int(info(str(o.machine)).casts)]

static func build_execute(eng: CombatEngine, c: Dictionary, aid: String, picked: Dictionary, cell: Vector2i) -> bool:
	if not BR.on(eng.s):
		eng.log_line("[color=#888]The DM keeps this map as it is (Changeable world is off).[/color]")
		return false
	if eng.s.get("in_combat", false):
		eng.log_line("[color=#888]That takes minutes or days: not in the middle of a fight.[/color]")
		return false
	if build_spot(eng, c, aid, picked, cell).is_empty():
		eng.log_line("[color=#888]%s can't do that there.[/color]" % eng.nm(c))
		return false
	match aid:
		"sg_build": return start_parts(eng, c, str(picked.get("machine", "")), cell)
		"sg_work": return work_parts(eng, c, cell, str(picked.get("how", "day")) == "all")
		"sg_fab": return fabricate(eng, c, str(picked.get("what", "")), cell)
		"sg_pack": return pack(eng, c, cell)
		"sg_unpack": return unpack(eng, c, str(picked.get("machine", "")), cell)
	return false

## Materials for siege work: seasoned timber (wooden engines) or iron stock (iron ones) the builder carries pays first.
static func mat_of(m: String) -> String:
	return "mat_iron" if str(info(m).get("mat", "wood")) == "iron" else "mat_timber"

static func _split(h: Dictionary, mid: String, cp: int) -> Dictionary:
	var have := Crafting.stock(h, mid)
	var n := mini(have, cp / Crafting.MAT_CP)
	return {"stock": n, "coins": cp - n * Crafting.MAT_CP, "mat": mid}

static func can_pay(h: Dictionary, mid: String, cp: int) -> bool:
	return Inventory.wealth_cp(Inventory.coins(h)) >= int(_split(h, mid, cp).coins)

static func pay(h: Dictionary, mid: String, cp: int) -> Dictionary:
	var sp := _split(h, mid, cp)
	if cp <= 0:
		return {"stock": 0, "coins": 0, "mat": mid}
	if Inventory.wealth_cp(Inventory.coins(h)) < int(sp.coins):
		return {}
	Crafting._use_stock(h, mid, int(sp.stock))
	Inventory.pay(h, int(sp.coins))
	return sp

## Lay out the parts of machine `m` on square p, paying all its materials (PHB crafting: half the price).
static func start_parts(eng: CombatEngine, c: Dictionary, m: String, p: Vector2i) -> bool:
	var d := info(m)
	if d.is_empty():
		eng.log_line("[color=#888]Build which engine? Pick one.[/color]")
		return false
	if not firearm_ok(m):
		eng.log_line("[color=#888]Cannons need gunpowder, and the DM has firearms switched off.[/color]")
		return false
	if not MapObjects.BLD.can_work(c, str(d.tool)):
		eng.log_line("[color=#888]A %s takes %s and proficiency with them.[/color]" % [str(d.name).to_lower(), Crafting.tool_name(str(d.tool))])
		return false
	var cp := int(d.cp) / 2
	if not can_pay(c, mat_of(m), cp):
		eng.log_line("[color=#888]The %s needs %s of materials.[/color]" % [str(d.name).to_lower(), Inventory.fmt_cp(cp)])
		return false
	var paid := pay(c, mat_of(m), cp)
	var o := MapObjects.place(eng, MapObjects.make("siege_parts", p, FLOOR, {"machine": m, "need": int(d.cp), "done": 0, "casts": 0, "paid": true,
		"team": str(c.get("team", "party")), "name": "%s parts" % str(d.name)}))
	eng.log_line("%s lays out the parts of a %s (%s). Work on it to finish it: %s of work (5 gp a day per worker)." % [eng.nm(c), str(d.name).to_lower(), Crafting.split_text(paid), Inventory.fmt_cp(int(d.cp))])
	return not o.is_empty()

## Work on the parts at p: a day, or until it's done (PHB crafting, helpers with the same tools share it).
static func work_parts(eng: CombatEngine, c: Dictionary, p: Vector2i, all: bool) -> bool:
	var o: Dictionary = {}
	for q in MapObjects.at(eng.s, p):
		if is_parts(q):
			o = q
	if o.is_empty():
		return false
	var m := str(o.machine)
	var d := info(m)
	if not MapObjects.BLD.can_work(c, str(d.tool)):
		eng.log_line("[color=#888]Work on a %s takes %s and proficiency with them.[/color]" % [str(d.name).to_lower(), Crafting.tool_name(str(d.tool))])
		return false
	if not bool(o.get("paid", false)):
		# Parts begun with Fabricate: the rest of the materials are paid now.
		var rest := maxi(0, int(d.cp) / 2 - stage_cp(m) * int(o.get("casts", 0)))
		if not can_pay(c, mat_of(m), rest):
			eng.log_line("[color=#888]Finishing it by hand needs the rest of its materials: %s.[/color]" % Inventory.fmt_cp(rest))
			return false
		pay(c, mat_of(m), rest)
		o.paid = true
	var hs: Array = MapObjects.BLD.helpers(eng, c, p, str(d.tool))
	var left := int(o.need) - int(o.done)
	var work_all := MapObjects.BLD.work_rounds(left, hs.size())
	var work := mini(work_all, MapObjects.BLD.DAY_WORK) if not all else work_all
	var done: int = MapObjects.BLD._work(eng, c, work, "work on the %s" % str(d.name).to_lower(), hs)
	var cp := int(floor(float(done) * MapObjects.BLD.GP_PER_DAY * hs.size() / MapObjects.BLD.DAY_WORK))
	o.done = mini(int(o.need), int(o.done) + maxi(1, cp))
	if int(o.done) >= int(o.need):
		finish_parts(eng, c, o)
	else:
		eng.log_line("The %s: %s." % [MapObjects.name_of(o).to_lower(), parts_text(o)])
	return true

## The last part is in place: the parts become the machine.
static func finish_parts(eng: CombatEngine, c: Dictionary, o: Dictionary) -> Dictionary:
	var m := str(o.machine)
	var at: Vector2i = o.pos
	var team := str(o.get("team", c.get("team", "party")))
	MapObjects.remove(eng, o)
	var made := place(eng, m, at, team, str(c.get("id", "")), true)
	eng.log_line("[color=#ffd166]The %s is finished and ready to crew.[/color]" % str(info(m).name).to_lower())
	return made

## Fabricate (poll: one 10-ft cube of material per casting): a vehicle whole, or the next casting of a machine's parts.
static func fabricate(eng: CombatEngine, c: Dictionary, what: String, p: Vector2i) -> bool:
	if not MapObjects.BLD.knows_fab(eng, c):
		eng.log_line("[color=#888]%s doesn't have Fabricate prepared.[/color]" % eng.nm(c))
		return false
	var slot: int = eng.lowest_slot(c, Crafting.FAB_LEVEL)
	if slot <= 0:
		eng.log_line("[color=#888]No spell slot of 4th level or higher left.[/color]")
		return false
	var free := bool(eng.s.get("fabricate_free", false))
	if FAB_VEHICLES.has(what):
		if not MapObjects.BLD.proficient(c, CARP):
			eng.log_line("[color=#888]Shaping a %s takes proficiency with carpenter's tools.[/color]" % what)
			return false
		var it := Data.item(str(FAB_VEHICLES[what]))
		var vcp := 0 if free else int(ceil(int(it.price) / 2.0))
		if not can_pay(c, "mat_timber", vcp):
			eng.log_line("[color=#888]Fabricate needs %s of materials for the %s.[/color]" % [Inventory.fmt_cp(vcp), str(it.name).to_lower()])
			return false
		if MapObjects.BLD._work(eng, c, 100, "cast Fabricate", [c]) < 100:
			return false
		var vpaid := pay(c, "mat_timber", vcp)
		eng.spend_slot(c, slot)
		var v: Dictionary = Hauling.place_vehicle(eng, c, what, p)
		eng.log_line("%s casts Fabricate (level %d slot): timber flows and sets into a %s (%s)." % [eng.nm(c), slot, str(it.name).to_lower(), Crafting.split_text(vpaid)])
		return not v.is_empty()
	var d := info(what)
	if d.is_empty():
		eng.log_line("[color=#888]Fabricate what? Pick an engine or a vehicle.[/color]")
		return false
	if not firearm_ok(what):
		eng.log_line("[color=#888]Cannons need gunpowder, and the DM has firearms switched off.[/color]")
		return false
	if not MapObjects.BLD.proficient(c, str(d.tool)):
		eng.log_line("[color=#888]A %s is fine work: Fabricate takes proficiency with %s.[/color]" % [str(d.name).to_lower(), Crafting.tool_name(str(d.tool))])
		return false
	var site: Dictionary = {}
	for q in MapObjects.at(eng.s, p):
		if is_parts(q) and str(q.machine) == what:
			site = q
	var cp := 0 if free or bool(site.get("paid", false)) else stage_cp(what)
	if not can_pay(c, mat_of(what), cp):
		eng.log_line("[color=#888]Fabricate needs %s of materials for this casting.[/color]" % Inventory.fmt_cp(cp))
		return false
	if MapObjects.BLD._work(eng, c, 100, "cast Fabricate", [c]) < 100:
		return false
	var paid := pay(c, mat_of(what), cp)
	eng.spend_slot(c, slot)
	var n := int(d.casts)
	if site.is_empty():
		if n <= 1:
			place(eng, what, p, str(c.get("team", "party")), str(c.get("id", "")), false)
			eng.log_line("%s casts Fabricate (level %d slot): the materials flow and lock together into a %s (%s)." % [eng.nm(c), slot, str(d.name).to_lower(), Crafting.split_text(paid)])
			return true
		site = MapObjects.place(eng, MapObjects.make("siege_parts", p, FLOOR, {"machine": what, "need": int(d.cp), "done": 0, "casts": 0, "paid": free,
			"team": str(c.get("team", "party")), "name": "%s parts" % str(d.name)}))
		if site.is_empty():
			return false
	site.casts = int(site.get("casts", 0)) + 1
	site.done = mini(int(site.need), int(site.done) + int(ceil(float(site.need) / n)))
	eng.log_line("%s casts Fabricate (level %d slot): a 10-ft cube of %s shapes into %s parts (%s)." % [eng.nm(c), slot, "iron" if mat_of(what) == "mat_iron" else "timber",
		str(d.name).to_lower(), Crafting.split_text(paid)])
	if int(site.done) >= int(site.need):
		finish_parts(eng, c, site)
	else:
		eng.log_line("  The %s: %s." % [MapObjects.name_of(site).to_lower(), parts_text(site)])
	return true

## Take the machine at p apart and load it onto the nearest wagon or cart within 15 ft (10 minutes).
static func pack(eng: CombatEngine, c: Dictionary, p: Vector2i) -> bool:
	var o: Dictionary = {}
	for q in MapObjects.at(eng.s, p):
		if is_siege(q):
			o = q
	if o.is_empty() or not bool(machine_of(o).get("pack", false)):
		return false
	var ws := wagons_near(eng, c.pos, WAGON_REACH)
	if ws.is_empty():
		eng.log_line("[color=#888]Bring a wagon or cart within 15 ft to load it onto.[/color]")
		return false
	ws.sort_custom(func(a, b): return eng.cheb(a.pos, o.pos) < eng.cheb(b.pos, o.pos))
	var w: Dictionary = ws[0]
	if MapObjects.BLD._work(eng, c, SETUP_ROUNDS, "take the %s apart" % MapObjects.name_of(o).to_lower(), [c]) < SETUP_ROUNDS:
		return false
	var m := str(o.machine)
	Hauling.unhitch(eng, o)
	MapObjects.remove(eng, o)
	_note_towers(eng.s)
	Inventory.add(MapObjects.store_of(w), item_of(m), 1, {"siege_hp": int(o.hp)} if int(o.hp) < int(o.max_hp) else {})
	eng.log_line("%s takes the %s apart and loads it onto the %s (%d lb of cargo)." % [eng.nm(c), MapObjects.name_of(o).to_lower(), MapObjects.name_of(w).to_lower(), int(info(m).lb)])
	return true

## Unload machine `m` from a wagon or cart within 5 ft (or `c`'s own pack) and set it up on square p (10 minutes).
static func unpack(eng: CombatEngine, c: Dictionary, m: String, p: Vector2i) -> bool:
	var holders: Array = wagons_near(eng, c.pos, 1).map(func(o): return MapObjects.store_of(o))
	holders.append(c)
	var from: Dictionary = {}
	var entry: Dictionary = {}
	for h in holders:
		for e in Inventory.list(h):
			if str(Inventory.def(e).get("siege", "")) == m:
				from = h
				entry = e
				break
		if not entry.is_empty():
			break
	if entry.is_empty():
		eng.log_line("[color=#888]There's no %s in a wagon beside you.[/color]" % str(info(m).get("name", "siege engine")).to_lower())
		return false
	if MapObjects.BLD._work(eng, c, SETUP_ROUNDS, "set up the %s" % str(info(m).name).to_lower(), [c]) < SETUP_ROUNDS:
		return false
	var hp := int(entry.get("siege_hp", info(m).hp))
	Inventory.take(from, str(entry.uid), 1)
	var o := place(eng, m, p, str(c.get("team", "party")), str(c.get("id", "")), true, {"hp": clampi(hp, 1, int(info(m).hp))})
	if o.is_empty():
		Inventory.add(from, item_of(m), 1)
		eng.log_line("[color=#888]There's no room to set it up there.[/color]")
		return false
	eng.log_line("%s sets up the %s." % [eng.nm(c), MapObjects.name_of(o).to_lower()])
	return true

# ================================================================ monsters crew machines (poll)

## Whether creature c (not a player's) could work a siege engine: Intelligence 6 or more, hands for it (not a beast,
## ooze or plant), not a familiar.
static func crew_able(c: Dictionary) -> bool:
	if c.get("no_attack", false) or str(c.get("kind", "")) == "pc":
		return false
	if str(c.get("type", "humanoid")) in ["beast", "ooze", "plant"]:
		return false
	return int(c.get("scores", {}).get("int", 10)) >= 6

## CombatAI: c's turn at a machine of its own side. Returns true when it spent its action on the machine (the rest of
## its turn is skipped: it stays at its post).
static func ai_turn(eng: CombatEngine, c: Dictionary) -> bool:
	if not crew_able(c) or not eng.can_pay(c, "action") or not c.has("pos"):
		return false
	var team := str(c.get("team", ""))
	var near := beside(eng, c).filter(func(o): return str(o.get("team", "")) == team)
	if near.is_empty():
		return false
	# A machine already part loaded or aimed first.
	near.sort_custom(func(a, b): return int(a.get("loaded", 0)) + (3 if a.get("aim", null) is Dictionary else 0) > int(b.get("loaded", 0)) + (3 if b.get("aim", null) is Dictionary else 0))
	for o in near:
		var d := machine_of(o)
		if d.get("ram", false):
			if crew_weight(crew_of(eng, o, team)) < RAM_CREW:
				continue
			var best := Vector2i(-1, -1)
			for t in ram_targets(eng, o):
				var door := MapObjects.at(eng.s, t.pos).any(func(q): return MapObjects.is_door(q))
				if door or best.x < 0:
					best = t.pos
				if door:
					break
			if best.x >= 0:
				return eng.execute(str(c.id), "sg_ram", {"cell": best})
			continue
		if d.get("pour", false):
			if not loaded(o):
				return eng.execute(str(c.id), "sg_load", {"cell": o.pos})
			var spot := Vector2i(-1, -1)
			var most := 0
			for sq in pour_spots(eng, o):
				var n := 0
				var bad := false
				for q in pour_area(o.pos, sq.pos):
					var t2: Dictionary = eng.creature_at(q)
					if t2.is_empty():
						continue
					if eng.hostile(c, t2):
						n += 1
					else:
						bad = true
				if n > most and not bad:
					most = n
					spot = sq.pos
			if spot.x >= 0:
				return eng.execute(str(c.id), "sg_tip", {"cell": spot})
			continue
		if not shoots(o):
			continue
		var foes: Array = eng.enemies_of(c).filter(func(t): return eng.alive(t) and int(t.get("hp", 0)) > 0 and can_reach_c(eng, o, t))
		if foes.is_empty() and not aim_ok(eng, o):
			continue
		if not loaded(o):
			return eng.execute(str(c.id), "sg_load", {"cell": o.pos})
		if aimed(o) and aim_ok(eng, o):
			return eng.execute(str(c.id), "sg_fire", {"cell": o.pos})
		var cur := eng.C(str(o.get("aim", {}).get("cid", ""))) if o.get("aim", null) is Dictionary else {}
		var tgt: Dictionary = cur if not cur.is_empty() and cur in foes else {}
		if tgt.is_empty():
			foes.sort_custom(func(a, b): return int(a.get("hp", 0)) > int(b.get("hp", 0)))
			tgt = foes[0]
		return eng.execute(str(c.id), "sg_aim", {"cell": tgt.pos})
	return false

# ================================================================ raids, lairs and strongholds

## Raiders at a stronghold's gate (party level 5+): they bring a battering ram, set right outside the gate, and up to
## four of them stand at it. Returns the ram ({} when there's no room or the hold has no gate).
static func raid_ram(eng: CombatEngine, hold: Dictionary, ids: Array, level: int) -> Dictionary:
	if level < RAID_RAM_LEVEL or (hold.get("gate", []) as Array).size() != 2:
		return {}
	var st = eng.s.get("stream", {})
	var org := Vector2i(int(st.get("ox", 0)), int(st.get("oy", 0))) if st is Dictionary else Vector2i.ZERO
	var gate := Vector2i(int(hold.gate[0]), int(hold.gate[1])) - org
	var out: Vector2i = MapObjects.HOLD.gate_out(eng, hold)
	var dir := (out - gate).sign()
	if absi(dir.x) + absi(dir.y) > 1:
		dir = Vector2i(dir.x, 0) if dir.x != 0 else Vector2i(0, dir.y)
	var at := gate + dir
	if not spot_ok(eng, at):
		return {}
	var r := place(eng, "ram", at, "enemy", "", false)
	if r.is_empty():
		return {}
	var crew := 0
	for id in ids:
		if crew >= RAM_CREW:
			break
		var m := eng.C(str(id))
		if m.is_empty() or not crew_able(m) or int(m.get("sz", 1)) > 1:
			continue
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var q: Vector2i = at + Vector2i(dx, dy)
				if q != at and eng.in_bounds(q) and eng.cell(q) in [FLOOR, DIFFICULT] and eng.creature_at(q).is_empty() and m.pos != q and eng.cheb(m.pos, at) > 1:
					m.pos = q
		if eng.cheb(m.pos, at) <= 1:
			crew += 1
	eng.log_line("[color=#ff9c8f]The raiders roll a battering ram up to the gate![/color]")
	return r

## A lair fortress (Lairs): a ballista behind its gate, crewed by the gate guards (map-file form for p.objects).
static func lair_ballista(at: Vector2i) -> Dictionary:
	return {"k": "siege", "machine": "ballista", "team": "enemy", "x": at.x, "y": at.y, "under": FLOOR}

## The party's own machines standing inside stronghold h's walls (on the map, or parked off it): they add to its
## defence against raids while the party is away (Strongholds.defence).
static func hold_defence(eng: EngineBase, h: Dictionary) -> float:
	var st = eng.s.get("stream", null)
	if not st is Dictionary:
		return 0.0
	var r: Rect2i = MapObjects.HOLD.rect(h)
	var org := Vector2i(int(st.get("ox", 0)), int(st.get("oy", 0)))
	var add := 0.0
	var found: Array = []   # [object, world square]
	for o in MapObjects.list(eng.s):
		found.append([o, o.pos + org])
	for rec in st.get("parked_veh", []):
		if rec is Dictionary and rec.get("o", null) is Dictionary and (rec.get("org", []) as Array).size() == 2:
			found.append([rec.o, rec.o.pos + Vector2i(int(rec.org[0]), int(rec.org[1]))])
	for pair in found:
		var o: Dictionary = pair[0]
		if is_siege(o) and str(o.get("team", "")) == "party" and r.has_point(pair[1]):
			add += 50.0 if str(o.get("machine", "")) in ["cauldron", "ram", "tower"] else 150.0
	return minf(add, 600.0)
