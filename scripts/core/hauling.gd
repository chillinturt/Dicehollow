class_name Hauling
extends RefCounted
## Armory chat 5: mounts, vehicles and hauling (PHB p.155-157, 176, 2014 rules).
##   * Animals bought at a town stable come out as the buyer's own creatures (an "owned" summon that doesn't vanish).
##     An owned animal has packs (📦 beside it): tack put in them is fitted. A pack saddle or saddlebags let it
##     carry cargo up to its carrying capacity (Strength × 15, doubled per size above Medium; a mule counts as
##     Large); barding gives it the armor's AC with its own Dexterity; a military saddle gives its rider advantage
##     on checks to stay mounted.
##   * Drawn vehicles (carriage, cart, chariot, sled, wagon) are map objects (MapObjects "vehicle") with cargo
##     (o.store). Hitch animals within 5 ft; they pull up to five times their carrying capacity between them, the
##     vehicle's own weight included (PHB p.157). The vehicle rolls along behind its lead animal, on roads,
##     bridges, plains and badlands; woods are difficult terrain (half speed: the walk takes twice the time); it
##     can't go into caves, dungeons, buildings, water or over cliffs, so the party leaves it at the entrance.
##     Monsters can break it (wood, AC 15, HP by size, DMG p.246-247), spilling the cargo.
##   * Boats and ships (rowboat, keelboat, longship, sailing ship, galley, warship) are decks on the water: a
##     footprint of walkable deck squares (MapObjects "ship" + "deck"). Walk aboard from a pier or the shore; with
##     someone aboard, a click on open water sails there at the vessel's PHB speed (crew assumed), carrying
##     everyone and everything on deck. The hold (the "ship" square) stores cargo.
##   * Tenser's Floating Disk: a disk (MapObjects "disk") holding up to 500 lb that follows its caster to stay
##     within 20 ft for an hour, can't cross a pit, and ends (dropping its load) when the hour is up or the caster
##     gets more than 100 ft away.
##   * Thieves (Adventure, danger 3+, never in towns): a vehicle with cargo left unattended (no hero, guardian
##     summon or mastiff within 60 ft) may be robbed, 1 in 6 for every 4 hours; a long rest out in the wilds with
##     the vehicle in camp risks one attempt a night. Protection, in order: Leomund's Tiny Hut over the vehicle
##     keeps ordinary thieves out (a spellcasting thief dispels it); a Glyph of Warding beside it goes off (if it
##     kills the thief, nothing is taken; else the thief runs, hurt, and the blast is heard); Alarm warns its
##     caster and the thief is caught in the act beside the vehicle; at night the watch's best passive Perception
##     against the thief's Stealth drives the thief off. A thief who gets away is a real creature out in the land
##     with the goods (c.stolen): Look for clues at the vehicle (Intelligence (Investigation), DC 12) gives the
##     way the thief went; Follow the tracks (Wisdom (Survival), DC 13) marks the hideout. Searching the thief's
##     body gets the goods back.

const FLOOR := EngineBase.FLOOR
const WALL := EngineBase.WALL
const DIFFICULT := EngineBase.DIFFICULT
const WATER := EngineBase.WATER
const PIT := EngineBase.PIT

## Drawn and waterborne vehicles. lb: the vehicle's weight (counted in what its animals pull); hp / size: object
## hit points (DMG p.247, wood AC 15); mph: a vessel's speed; foot: its deck, [across, long] in squares; river: small
## enough for rivers (any water its deck fits on).
const VEHICLES := {
	"carriage": {"name": "Carriage", "lb": 600, "hp": 27, "size": "large"},
	"cart": {"name": "Cart", "lb": 200, "hp": 18, "size": "medium"},
	"chariot": {"name": "Chariot", "lb": 100, "hp": 18, "size": "medium"},
	"sled": {"name": "Sled", "lb": 300, "hp": 18, "size": "medium"},
	"wagon": {"name": "Wagon", "lb": 400, "hp": 27, "size": "large"},
	"rowboat": {"name": "Rowboat", "water": true, "mph": 1.5, "foot": [1, 2], "river": true},
	"keelboat": {"name": "Keelboat", "water": true, "mph": 1.0, "foot": [2, 5], "river": true},
	"longship": {"name": "Longship", "water": true, "mph": 3.0, "foot": [3, 8]},
	"sailing_ship": {"name": "Sailing Ship", "water": true, "mph": 2.0, "foot": [4, 10]},
	"galley": {"name": "Galley", "water": true, "mph": 4.0, "foot": [4, 12]},
	"warship": {"name": "Warship", "water": true, "mph": 2.5, "foot": [4, 11]},
	# Quaal's Feather Token (armory chat 8): a 50-by-20-ft self-propelled swan boat for 24 hours (never sold).
	"swan_boat": {"name": "Swan Boat", "water": true, "mph": 6.0, "foot": [4, 10], "token": true},
}

## A vessel's speed now: its own, plus 5 mph while a feather token's fan fills its sails.
static func ship_mph(eng: EngineBase, ship: Dictionary) -> float:
	var mph := float(info(ship).get("mph", 1.0))
	if int(ship.get("fan_until", 0)) > int(eng.s.get("clock", 0)):
		mph += 5.0
	return mph
## PHB p.157: animals pulling a vehicle move up to five times their carrying capacity.
const PULL_MULT := 5
## Tenser's Floating Disk (PHB p.282).
const DISK_LB := 500
const DISK_FOLLOW := 4      # squares (20 ft)
const DISK_BREAK := 20      # squares (100 ft)
const DISK_ROUNDS := 600    # 1 hour
## Leomund's Tiny Hut: a 10-ft-radius dome for 8 hours. Alarm: a 20-ft cube for 8 hours.
const HUT_REACH := 2
const ALARM_REACH := 2
const WARD_ROUNDS := 4800
## Thieves.
const THEFT_DANGER := 3
const THEFT_BLOCK := 2400   # rounds: 4 hours, one roll each
const THEFT_CHANCE := 6     # 1 in 6
const GUARD_REACH := 12     # squares (60 ft): within this, the vehicle isn't unattended
const CLUE_DC := 12
const TRACK_DC := 13
## Tack (put in an owned animal's packs to fit it).
const PACK_TACK := ["saddle_pack", "saddlebags"]
const DIRS8 := ["east", "south-east", "south", "south-west", "west", "north-west", "north", "north-east"]

# ================================================================ basics

static func vehicles(s: Dictionary) -> Array:
	return MapObjects.list(s).filter(func(o): return str(o.get("k", "")) in ["vehicle", "ship", "siege"])

## A drawn vehicle, or a wheeled siege engine (armory chat 29: pushed, towed and hitched the same way).
static func is_vehicle(o: Dictionary) -> bool:
	return str(o.get("k", "")) == "vehicle" or MapObjects.SIEGE.mobile(o)

static func is_ship(o: Dictionary) -> bool:
	return str(o.get("k", "")) == "ship"

static func info(o: Dictionary) -> Dictionary:
	if str(o.get("k", "")) == "siege":
		return MapObjects.SIEGE.veh_info(o)
	return VEHICLES.get(str(o.get("veh", "")), {})

## Carrying capacity (PHB p.176), as MapObjects.carry_capacity; a beast of burden (a mule) counts as Large.
static func capacity(c: Dictionary) -> int:
	var cap := MapObjects.carry_capacity(c)
	if c.get("traits", []) is Array and c.get("traits", []).any(func(t): return t is Dictionary and str(t.get("name", "")) == "Beast of Burden") \
			and str(c.get("size", "medium")) in ["small", "medium"]:
		cap *= 2
	return cap

## The creatures pulling vehicle `o` that are still about.
static func pullers(eng: EngineBase, o: Dictionary) -> Array:
	var out: Array = []
	for cid in o.get("pullers", []):
		var c: Dictionary = eng.C(str(cid))
		if not c.is_empty() and eng.alive(c) and not c.get("dead", false) and int(c.get("hp", 0)) > 0 and c.has("pos"):
			out.append(c)
	return out

## Pounds its animals can move (five times their carrying capacities together), the vehicle included.
static func pull_cap(eng: EngineBase, o: Dictionary) -> int:
	var t := 0
	for c in pullers(eng, o):
		# A hero at a siege engine's handles pushes or drags (PHB p.176: twice the carrying capacity); animals pull.
		t += capacity(c) * (2 if str(c.get("kind", "")) == "pc" else PULL_MULT)
	return t

## What vehicle `o` weighs with its cargo.
static func load_lb(o: Dictionary) -> float:
	var lb := float(info(o).get("lb", 0))
	var st = o.get("store", null)
	if st is Dictionary:
		lb += Inventory.carried_lb(st)
	return lb

## A cargo limit in pounds for a store-holder (0 = none): a disk's 500 lb, an owned animal's carrying capacity.
## A drawn vehicle has none of its own: its animals' pull limits it (they won't move it when it's too heavy).
static func cargo_cap(eng: EngineBase, o: Dictionary) -> int:
	if str(o.get("k", "")) == "disk":
		return DISK_LB
	if o.get("owned", false) and o.has("scores"):
		return capacity(o)
	return 0

## Why `qty` of entry `e` (or `coins`) can't go into holder `o`, or "".
static func load_problem(eng: EngineBase, o: Dictionary, e: Dictionary, qty: int, coins = null) -> String:
	if o.get("owned", false) and o.has("scores"):
		if not e.is_empty() and str(Inventory.def(e).get("cat", "")) in ["tack", "barding"]:
			pass   # fitting tack is always allowed (it still counts in the load)
		elif not has_packs(o):
			return "%s has no pack saddle or saddlebags to carry that in. Put one in its packs first." % str(o.name)
	var cap := cargo_cap(eng, o)
	if cap <= 0:
		return ""
	var add := 0.0
	if coins is Dictionary:
		add = float(Inventory.coin_count(coins)) / Inventory.COINS_PER_LB
	elif not e.is_empty():
		var n: int = qty if qty > 0 else int(e.get("qty", 1))
		add = Inventory.unit_lb(e) * mini(n, int(e.get("qty", 1)))
	var now := Inventory.carried_lb(MapObjects.store_of(o))
	if now + add > float(cap) + 0.01:
		return "That's too much: the %s holds %d lb and already has %d lb." % [MapObjects.name_of(o).to_lower(), cap, int(round(now))]
	return ""

# ================================================================ buying (stables and docks)

## Server, after `c` buys item `id` at a shop: an animal, a vehicle or a vessel comes out to them instead of going
## into the pack. Returns what appeared ({} if the item is ordinary gear).
static func after_buy(eng: CombatEngine, c: Dictionary, id: String) -> Dictionary:
	var d: Dictionary = Data.item(id)
	if d.is_empty() or not (d.has("creature") or d.has("vehicle") or d.has("siege")):
		return {}
	# Out of the pack again: it isn't something to carry.
	for e in Inventory.list(c).duplicate():
		if str(e.get("id", "")) == id:
			Inventory.take(c, str(e.uid), 1)
			break
	if d.has("creature"):
		return buy_animal(eng, c, str(d.creature))
	if d.has("siege"):
		return MapObjects.SIEGE.after_buy(eng, c, str(d.siege))   # armory chat 29: rolled out of the siege works
	return place_vehicle(eng, c, str(d.vehicle), c.pos)

## A bought animal: `c`'s own creature beside them (follows them, joins their fights after them).
static func buy_animal(eng: CombatEngine, c: Dictionary, mid: String) -> Dictionary:
	if Data.monster(mid).is_empty():
		return {}
	var o: Dictionary = CombatantFactory.summoned(eng.new_id("s"), c, mid)
	var spot: Vector2i = eng._free_spot_near(c.pos, int(o.get("sz", 1)))
	if spot.x < 0:
		spot = c.pos
	o.pos = spot
	o.vanishes = false
	o.owned = true
	o.base_ac = int(o.get("ac", 10))
	o.summary = "%s, owned by %s" % [str(o.summary).get_slice(",", 0), str(c.name)]
	o.init = int(c.get("init", 0))
	eng.s.combatants[o.id] = o
	if eng.s.get("in_combat", false):
		eng.enter_initiative(c, [o])
	eng.log_line("[color=#ffd166]%s's new %s is led out (📦 beside it for its packs and tack).[/color]" % [str(c.name), str(o.name).to_lower()])
	return o

## A vehicle of kind `vk` for `c` at (or near) `at`: a drawn vehicle on open ground, a vessel on open water.
static func place_vehicle(eng: CombatEngine, c: Dictionary, vk: String, at: Vector2i) -> Dictionary:
	var v: Dictionary = VEHICLES.get(vk, {})
	if v.is_empty():
		return {}
	if v.get("water", false):
		return launch(eng, c, vk, at)
	var spot := _free_land(eng, at, 6)
	if spot.x < 0:
		eng.log_line("[color=#888]There's no room for the %s here.[/color]" % str(v.name).to_lower())
		return {}
	var o := MapObjects.make("vehicle", spot, MapObjects._base_terrain(eng.cell(spot)), {"veh": vk, "name": str(v.name), "owner": str(c.get("id", "")), "pullers": [],
		"hp": int(v.hp), "max_hp": int(v.hp), "store": {"inventory": [], "coins": {}}, "watch": int(eng.s.get("clock", 0))})
	MapObjects.place(eng, o)
	eng.log_line("[color=#ffd166]The %s is rolled out for %s. Hitch an animal to it (click it) to take it along.[/color]" % [str(v.name).to_lower(), str(c.get("name", "you"))])
	return o

static func _free_land(eng: EngineBase, at: Vector2i, rad: int) -> Vector2i:
	for r in rad + 1:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var p := at + Vector2i(dx, dy)
				if land_ok(eng, p) and eng.creature_at(p).is_empty() and MapObjects.at(eng.s, p).is_empty():
					return p
	return Vector2i(-1, -1)

# ================================================================ where a drawn vehicle may go

## Whether a drawn vehicle can stand on local cell `p`: open ground (not wall, water, pit), no door or other
## object, nowhere underground (a cave, the Underdark, a dungeon or a building's inside map).
static func land_ok(eng: EngineBase, p: Vector2i, self_obj: Dictionary = {}) -> bool:
	if not eng.in_bounds(p):
		return false
	var v := eng.cell(p)
	if not self_obj.is_empty() and self_obj.get("pos", null) == p:
		v = int(self_obj.get("under", FLOOR))
	if v in [WALL, WATER, PIT]:
		return false
	for q in MapObjects.at(eng.s, p):
		if q == self_obj:
			continue
		if MapObjects.is_door(q) or str(q.get("k", "")) in ["vehicle", "deck", "ship", "siege", "siege_parts"] or MapObjects.cell_of(q) == WALL:
			return false
	var s: Dictionary = eng.s
	if str(s.get("terrain", "")) in ["dungeon", "indoor", "cave"]:
		return false
	if s.get("stream", null) is Dictionary and Adventure.on(s):
		var st: Dictionary = s.stream
		if Realms.underground(st):
			return false
		var wp := p + Vector2i(int(st.get("ox", 0)), int(st.get("oy", 0)))
		if Adventure.cell_biome(st, wp.x, wp.y) == "cave":
			return false
	return true

## Whether local cell `p` is woods for a vehicle (difficult terrain: PHB p.182 forests), off any road.
static func woods(eng: EngineBase, p: Vector2i) -> bool:
	var s: Dictionary = eng.s
	var gr: PackedByteArray = s.get("ground", PackedByteArray())
	var i: int = p.y * int(s.w) + p.x
	if gr.size() == int(s.w) * int(s.h) and i >= 0 and i < gr.size() and gr[i] in [MapGenerator.G_ROAD, MapGenerator.G_COBBLE, MapGenerator.G_FLAG, MapGenerator.G_PLANK]:
		return false
	if s.get("stream", null) is Dictionary and Adventure.on(s):
		var st: Dictionary = s.stream
		var wp := p + Vector2i(int(st.get("ox", 0)), int(st.get("oy", 0)))
		return Adventure.cell_biome(st, wp.x, wp.y) in ["forest", "taiga"]
	return str(s.get("terrain", "")) == "forest"

## Move object `o` to `to` (its cell's terrain goes with it).
static func move_obj(eng: EngineBase, o: Dictionary, to: Vector2i) -> void:
	if o.pos == to:
		return
	var c := MapObjects.cell_of(o)
	if c >= 0:
		var others: bool = MapObjects.at(eng.s, o.pos).any(func(q): return q != o and MapObjects.cell_of(q) >= 0)
		if not others:
			eng.set_cell(o.pos, int(o.get("under", FLOOR)))
		o.under = MapObjects._base_terrain(eng.cell(to))
		eng.set_cell(to, c)
	o.pos = to

# ================================================================ hitching

## Party creatures (not heroes) within 5 ft of vehicle `o` that could be hitched to it.
static func hitchable(eng: EngineBase, o: Dictionary, team := "party") -> Array:
	return eng.all_combatants().filter(func(c): return c.has("pos") and eng.alive(c) and not c.get("dead", false) and str(c.get("kind", "")) != "pc" \
		and str(c.get("team", "")) == team and not str(c.id) in o.get("pullers", []) and eng.dist_to_cell(c, o.pos) <= 5 \
		and str(c.get("type", "beast")) != "construct" and not c.get("servant", false) and not c.get("dancing", false))

## Hitch `animal` to vehicle `o`. Returns "" or why not.
static func hitch(eng: EngineBase, o: Dictionary, animal: Dictionary) -> String:
	if animal.is_empty():
		return "No animal within 5 ft of the %s to hitch." % MapObjects.name_of(o).to_lower()
	if str(animal.id) in o.get("pullers", []):
		return "%s is already hitched." % str(animal.name)
	for v in vehicles(eng.s):
		if str(animal.id) in v.get("pullers", []):
			return "%s is already hitched to the %s." % [str(animal.name), MapObjects.name_of(v).to_lower()]
	if eng.dist_to_cell(animal, o.pos) > 5:
		return "%s has to stand next to the %s." % [str(animal.name), MapObjects.name_of(o).to_lower()]
	var p: Array = o.get("pullers", [])
	p.append(str(animal.id))
	o.pullers = p
	animal.erase("stay")
	eng.log_line("%s is hitched to the %s (pulls %d lb in all, the %s %s with its cargo)." % [str(animal.name), MapObjects.name_of(o).to_lower(),
		pull_cap(eng, o), MapObjects.name_of(o).to_lower(), "%d lb" % int(load_lb(o))])
	return ""

static func unhitch(eng: EngineBase, o: Dictionary) -> void:
	var names: Array = pullers(eng, o).map(func(c): return str(c.name))
	o.pullers = []
	if not names.is_empty():
		eng.log_line("%s %s unhitched from the %s." % [", ".join(names), "is" if names.size() == 1 else "are", MapObjects.name_of(o).to_lower()])

## The vehicle `c` pulls ({} when none).
static func pulled_by(eng: EngineBase, c: Dictionary) -> Dictionary:
	for v in vehicles(eng.s):
		if str(c.get("id", "")) in v.get("pullers", []):
			return v
	return {}

# ================================================================ moving along

## Server, after creatures walked (the move events from index `from` on): vehicles roll after their lead animal,
## floating disks keep up with their casters. Returns extra feet for the walking clock ({"all": feet}, added to
## everyone who walked): a vehicle dragged through woods is difficult terrain, so those squares take twice the time.
static func after_moves(eng: CombatEngine, from: int) -> Dictionary:
	var extra := {}
	var walked := {}
	for i in range(from, eng.events.size()):
		var e: Dictionary = eng.events[i]
		if str(e.get("t", "")) != "move":
			continue
		var p: Array = e.get("path", [])
		if p.size() < 2:
			continue
		var cid := str(e.get("cid", ""))
		if walked.has(cid):
			walked[cid].append_array(p.slice(1))
		else:
			walked[cid] = p.duplicate()
	if walked.is_empty():
		return extra
	for o in vehicles(eng.s):
		if not is_vehicle(o):
			continue
		var pl := pullers(eng, o)
		if pl.is_empty():
			continue
		var lead: Dictionary = pl[0]
		# A rider's mount moves the pair: whichever of them walked.
		var trail: Array = walked.get(str(lead.id), [])
		if trail.is_empty() and lead.has("rider"):
			trail = walked.get(str(lead.rider), [])
		if trail.is_empty():
			continue
		var steps := _roll_after(eng, o, lead, trail)
		if steps > 0:
			extra.all = maxf(float(extra.get("all", 0.0)), float(steps) * 5.0)
	for o in MapObjects.list(eng.s).duplicate():
		if str(o.get("k", "")) == "disk":
			var caster: Dictionary = eng.C(str(o.get("by", "")))
			if not caster.is_empty() and walked.has(str(caster.id)):
				_disk_follow(eng, o, caster, walked[str(caster.id)])
	return extra

## Vehicle `o` rolls after `lead`, who walked `trail` (old cell first). Returns how many woods squares it crossed.
static func _roll_after(eng: CombatEngine, o: Dictionary, lead: Dictionary, trail: Array) -> int:
	var nm := MapObjects.name_of(o).to_lower()
	var pl := pullers(eng, o)
	if load_lb(o) > float(pull_cap(eng, o)):
		_pull_back(eng, o, lead, trail[0], "The %s is too heavy for %s to move: %d lb with its cargo, and %s pull%s %d lb." % [nm,
			_names(pl), int(load_lb(o)), "they" if pl.size() > 1 else "it", "" if pl.size() > 1 else "s", pull_cap(eng, o)])
		return 0
	# Where it wants to be: one square behind the lead, on the lead's own track (trail[0] is where the lead
	# stood before), as far along it as wheels can go.
	var best := -1
	for i in range(0, trail.size() - 1):
		if not land_ok(eng, trail[i], o):
			break
		best = i
	if best < 0:
		_pull_back(eng, o, lead, trail[0], "The %s can't go that way (%s): %s stays with it. Unhitch to go on without it." % [nm, _why_not(eng, trail[0]), _names(pl)])
		return 0
	var to: Vector2i = trail[best]
	var woods_n := 0
	for i in range(0, best + 1):
		if trail[i] != o.pos and woods(eng, trail[i]):
			woods_n += 1
	move_obj(eng, o, to)
	if best < trail.size() - 2:
		# It could only get part of the way: the lead waits for it at the first square wheels can't take.
		_pull_back(eng, o, lead, trail[best + 1], "The %s can't go on (%s): %s waits with it. Unhitch to go on without it." % [nm, _why_not(eng, trail[best + 1]), _names(pl)])
	else:
		o.erase("stuck_note")
	return woods_n

static func _names(cs: Array) -> String:
	return " and ".join(cs.map(func(c): return str(c.name)))

static func _why_not(eng: EngineBase, p: Vector2i) -> String:
	if not eng.in_bounds(p):
		return "the edge of the map"
	var v := eng.cell(p)
	if v == WATER:
		return "water"
	if v == WALL:
		return "no way through"
	if v == PIT:
		return "a drop"
	if MapObjects.at(eng.s, p).any(func(q): return MapObjects.is_door(q)):
		return "a doorway"
	return "no road for wheels underground"

## The lead (and its rider) go back to square `back`, next to the vehicle: the vehicle held them up.
static func _pull_back(eng: CombatEngine, o: Dictionary, lead: Dictionary, back: Vector2i, why: String) -> void:
	var there: Dictionary = eng.creature_at(back, str(lead.id))
	if not there.is_empty() and str(there.get("id", "")) != str(lead.get("rider", "")):
		back = lead.pos   # someone stands there now: it stays where it got to
	if lead.pos != back:
		var was: Vector2i = lead.pos
		lead.pos = back
		var r: Dictionary = eng.rider_of(lead) if lead.has("rider") else {}
		if not r.is_empty():
			r.pos = back
		eng.events.append({"t": "move", "cid": str(lead.id), "path": [was, back], "haul": true})
	if str(o.get("stuck_note", "")) != why:
		o.stuck_note = why
		eng.log_line("[color=#e8b84a]🛒 %s[/color]" % why)

# ================================================================ owned animals: packs and tack

static func is_owned(c: Dictionary) -> bool:
	return c.get("owned", false) and c.has("scores")

static func tack_ids(c: Dictionary) -> Array:
	var out: Array = []
	var st = c.get("store", null)
	if st is Dictionary:
		for e in st.get("inventory", []):
			out.append(str(e.get("id", "")))
	return out

static func has_packs(c: Dictionary) -> bool:
	if not is_owned(c):
		return false
	return tack_ids(c).any(func(id): return id in PACK_TACK)

## Owned animals `c` (a hero) can reach to open their packs, nearest first.
static func packs_near(eng: CombatEngine, c: Dictionary) -> Array:
	if c.is_empty() or not c.has("pos"):
		return []
	var out: Array = eng.all_combatants().filter(func(o): return is_owned(o) and eng.alive(o) and not o.get("dead", false) and o.has("pos") \
		and str(o.get("team", "")) == str(c.get("team", "")) and eng.dist(c, o) <= 5)
	out.sort_custom(func(a, b): return eng.dist(c, a) < eng.dist(c, b))
	return out

## Work out an owned animal's AC from the barding in its packs (the armor's base, plus its Dexterity up to the
## armor's limit, PHB p.155), never below its natural armor; and its tack tags (military saddle).
static func refresh_beast(c: Dictionary) -> void:
	if not is_owned(c):
		return
	var base: int = int(c.get("base_ac", c.get("ac", 10)))
	c.base_ac = base
	var best := base
	var dexm: int = int(floor((int(c.get("scores", {}).get("dex", 10)) - 10) / 2.0))
	var mil := false
	var cav := false   # Saddle of the Cavalier (armory chat 17)
	for id in tack_ids(c):
		if id.begins_with("barding_"):
			var a: Dictionary = Data.item(id.trim_prefix("barding_"))
			if not a.is_empty():
				best = maxi(best, int(a.get("base", 10)) + mini(dexm, int(a.get("dex_max", 99))))
		if id == "saddle_military":
			mil = true
		if id == "saddle_of_the_cavalier":
			cav = true
	c.ac = best
	# Horseshoes of Speed (+30 ft) and of a Zephyr (it floats over any ground), armory chat 12.
	if not c.has("base_speed"):
		c.base_speed = int(c.get("speed", 30))
		c.base_fly = int(c.get("fly", 0))
	var shoes: String = Inventory.WT.shoe_kind(c)
	c.speed = int(c.base_speed) + (30 if shoes == "speed" else 0)
	c.fly = maxi(int(c.base_fly), int(c.speed) if shoes == "zephyr" else 0)
	if not c.get("tags", null) is Dictionary:
		c.tags = {}
	if mil:
		c.tags["military_saddle"] = true
	else:
		c.tags.erase("military_saddle")
	if cav:
		c.tags["cavalier_saddle"] = true
	else:
		c.tags.erase("cavalier_saddle")

# ================================================================ boats and ships

## The deck squares of a vessel of kind `vk` with its corner at `at`, lying along x (horizontal) or y.
static func footprint(vk: String, at: Vector2i, horizontal: bool) -> Array:
	var f: Array = VEHICLES.get(vk, {}).get("foot", [1, 1])
	var across: int = int(f[0])
	var long: int = int(f[1])
	var out: Array = []
	for a in long:
		for b in across:
			out.append(at + (Vector2i(a, b) if horizontal else Vector2i(b, a)))
	return out

## Every deck square object of vessel `ship` (the hold square included).
static func decks(s: Dictionary, ship: Dictionary) -> Array:
	var sid := str(ship.get("id", ""))
	return MapObjects.list(s).filter(func(o): return o == ship or (str(o.get("k", "")) == "deck" and str(o.get("of", "")) == sid))

## The vessel whose deck is at local cell `p` ({} if none).
static func ship_at(s: Dictionary, p: Vector2i) -> Dictionary:
	for o in MapObjects.at(s, p):
		if is_ship(o):
			return o
		if str(o.get("k", "")) == "deck":
			return MapObjects.by_id(s, str(o.get("of", "")))
	return {}

## Whether the vessel's deck can lie on `cells`: open water, or its own deck already.
static func _water_fits(eng: EngineBase, cells: Array, ship: Dictionary) -> bool:
	var sid := str(ship.get("id", "-"))
	for q in cells:
		if not eng.in_bounds(q):
			return false
		var own := false
		for o in MapObjects.at(eng.s, q):
			if str(o.get("id", "")) == sid or str(o.get("of", "")) == sid:
				own = true
			elif str(o.get("k", "")) in ["deck", "ship", "vehicle"] or MapObjects.cell_of(o) >= 0:
				return false
		if not own and eng.cell(q) != WATER:
			return false
		if not own:
			var cr: Dictionary = eng.creature_at(q)
			if not cr.is_empty():
				return false
	return true

## Put a new vessel of kind `vk` for `c` on open water near `at` (the pier). Returns its hold square object.
static func launch(eng: CombatEngine, c: Dictionary, vk: String, at: Vector2i) -> Dictionary:
	var v: Dictionary = VEHICLES.get(vk, {})
	for r in 16:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				for horiz in [true, false]:
					var corner := at + Vector2i(dx, dy)
					var cells := footprint(vk, corner, horiz)
					if _water_fits(eng, cells, {}):
						return _lay(eng, c, vk, cells, horiz)
	eng.log_line("[color=#888]There's no open water near enough to put the %s in.[/color]" % str(v.get("name", "boat")).to_lower())
	return {}

static func _lay(eng: CombatEngine, c: Dictionary, vk: String, cells: Array, horiz: bool) -> Dictionary:
	var v: Dictionary = VEHICLES[vk]
	var hold := MapObjects.make("ship", cells[0], WATER, {"veh": vk, "name": str(v.name), "owner": str(c.get("id", "")), "horiz": horiz,
		"store": {"inventory": [], "coins": {}}, "watch": int(eng.s.get("clock", 0))})
	MapObjects.place(eng, hold)
	for i in range(1, cells.size()):
		MapObjects.place(eng, MapObjects.make("deck", cells[i], WATER, {"of": str(hold.id), "name": "Deck of the %s" % str(v.name)}))
	eng.log_line("[color=#ffd166]The %s is made ready at the pier for %s. Walk aboard, then click open water to %s.[/color]" % [str(v.name).to_lower(),
		str(c.get("name", "you")), "row" if vk == "rowboat" else "sail"])
	return hold

## The vessel `c` stands on ({} if none).
static func aboard(eng: EngineBase, c: Dictionary) -> Dictionary:
	if not c.has("pos"):
		return {}
	for q in eng.occupied_cells(c):
		var sh := ship_at(eng.s, q)
		if not sh.is_empty():
			return sh
	return {}

## Squares a vessel moves in one round: its mph is 88 ft a minute per mph, 8.8 ft a round (at least 1 square).
static func round_squares(vk: String) -> int:
	return maxi(1, int(floor(float(VEHICLES.get(vk, {}).get("mph", 1.0)) * 8.8 / 5.0)))

## Server: `c` aboard a vessel asked to move to open water `to`: the vessel sails there (as near as it fits).
## Out of a fight it goes all the way and time passes at its PHB speed; in a fight it moves up to a round's worth
## and takes the steerer's action. Returns true if this was a sailing request (even one that couldn't be done).
static func sail_request(eng: CombatEngine, c: Dictionary, to: Vector2i) -> bool:
	var ship := aboard(eng, c)
	if ship.is_empty() or not eng.in_bounds(to) or eng.cell(to) != WATER or not ship_at(eng.s, to).is_empty():
		return false
	# A feather token's anchor holds it for 24 hours (armory chat 8).
	if int(ship.get("anchored", 0)) > int(eng.s.get("clock", 0)):
		eng.log_line("[color=#888]The %s is held fast by a feather token's anchor: it won't move.[/color]" % MapObjects.name_of(ship).to_lower())
		return true
	var fighting: bool = eng.s.get("in_combat", false)
	if fighting:
		if not eng.is_turn_of(c):
			eng.log_line("[color=#888]Wait for %s's turn to steer.[/color]" % str(c.name))
			return true
		if not eng.can_pay(c, "action"):
			eng.log_line("[color=#888]Steering the %s takes an action, and %s has none left.[/color]" % [MapObjects.name_of(ship).to_lower(), str(c.name)])
			return true
	var route := _sea_route(eng, ship, to, (round_squares(str(ship.veh)) + (8 if int(ship.get("fan_until", 0)) > int(eng.s.get("clock", 0)) else 0)) if fighting else 400)
	if route.is_empty():
		eng.log_line("[color=#888]The %s can't get there: not enough open water.[/color]" % MapObjects.name_of(ship).to_lower())
		return true
	if fighting:
		eng.pay(c, "action")
	var dist := sail_to(eng, ship, route[-1][0], route[-1][1])
	if not fighting and dist > 0:
		var rounds := int(ceil(float(dist) * 5.0 / (ship_mph(eng, ship) * 8.8)))
		var from_t: String = GameCalendar.time_text(eng.s)
		eng.pass_time(rounds)
		eng.log_line("[color=#9fd3e8]⛵ %s %s the %s %d ft (%s → %s).[/color]" % [str(c.name), "rows" if str(ship.veh) == "rowboat" else "sails",
			MapObjects.name_of(ship).to_lower(), dist * 5, from_t, GameCalendar.time_text(eng.s)])
	return true

## A breadth-first search over the vessel's corner squares (keeping or turning its lie) toward `to`, at most `cap`
## steps. Returns [[corner, horizontal], ...] ending as near to `to` as it gets ([] if it can't move).
static func _sea_route(eng: EngineBase, ship: Dictionary, to: Vector2i, cap: int) -> Array:
	var vk := str(ship.veh)
	var start := [ship.pos, bool(ship.get("horiz", true))]
	var key := func(n: Array) -> String: return "%d,%d,%s" % [n[0].x, n[0].y, n[1]]
	var prev := {key.call(start): null}
	var depth := {key.call(start): 0}
	var q: Array = [start]
	var best: Array = start
	var best_d := _foot_dist(vk, start, to)
	var head := 0
	while head < q.size():
		var n: Array = q[head]
		head += 1
		var dn: int = depth[key.call(n)]
		if dn >= cap:
			continue
		var nexts: Array = []
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]:
			nexts.append([n[0] + d, n[1]])
		nexts.append([n[0], not n[1]])
		for m in nexts:
			var k: String = key.call(m)
			if prev.has(k):
				continue
			if absi(m[0].x - ship.pos.x) > 160 or absi(m[0].y - ship.pos.y) > 160:
				continue
			if not _water_fits(eng, footprint(vk, m[0], m[1]), ship):
				continue
			prev[k] = n
			depth[k] = dn + 1
			q.append(m)
			var fd := _foot_dist(vk, m, to)
			if fd < best_d:
				best_d = fd
				best = m
				if fd == 0:
					head = q.size()
					break
	if best == start:
		return []
	var out: Array = []
	var at = best
	while at != null:
		out.push_front(at)
		at = prev[key.call(at)]
	return out.slice(1)

static func _foot_dist(vk: String, n: Array, to: Vector2i) -> int:
	var best := 1 << 20
	for q in footprint(vk, n[0], n[1]):
		best = mini(best, maxi(absi(q.x - to.x), absi(q.y - to.y)))
	return best

## Move vessel `ship` so its corner is at `corner` lying `horiz`: its deck, everyone and everything on it come
## along. Returns how many squares its corner moved.
static func sail_to(eng: EngineBase, ship: Dictionary, corner: Vector2i, horiz: bool) -> int:
	var vk := str(ship.veh)
	var old_cells := footprint(vk, ship.pos, bool(ship.get("horiz", true)))
	var new_cells := footprint(vk, corner, horiz)
	var map := {}
	for i in old_cells.size():
		map[old_cells[i]] = new_cells[i]
	var moved := maxi(absi(corner.x - ship.pos.x), absi(corner.y - ship.pos.y))
	# Riders on deck: whoever stands on it (a mount carries its rider with it).
	var riders: Array = []
	for c in eng.all_combatants():
		if not c.has("pos") or str(c.get("mount", "")) != "" and not eng.C(str(c.mount)).is_empty():
			continue
		if map.has(c.pos):
			riders.append([c, map[c.pos]])
	var cargo: Array = []
	for o in MapObjects.list(eng.s):
		if map.has(o.get("pos", Vector2i(-9, -9))) and not (o == ship or str(o.get("of", "")) == str(ship.id)):
			cargo.append([o, map[o.pos]])
	var dk := decks(eng.s, ship)
	# Lift every deck square (the water comes back), then lay them down at their new squares.
	for o in dk:
		eng.set_cell(o.pos, WATER)
	for o in cargo:
		o[0].pos = Vector2i(-100000, -100000)
	for o in dk:
		o.pos = map.get(o.pos, o.pos)
	for o in dk:
		o.under = WATER
		eng.set_cell(o.pos, FLOOR)
	ship.horiz = horiz
	for o in cargo:
		o[0].pos = o[1]
	for pair in riders:
		var c: Dictionary = pair[0]
		var was: Vector2i = c.pos
		c.pos = pair[1]
		var r: Dictionary = eng.rider_of(c) if c.has("rider") else {}
		if not r.is_empty():
			r.pos = c.pos
		eng.events.append({"t": "move", "cid": str(c.id), "path": [was, c.pos], "haul": true})
	return moved

# ================================================================ Tenser's Floating Disk

static func cast_disk(eng: CombatEngine, c: Dictionary, at: Vector2i) -> Dictionary:
	for o in MapObjects.list(eng.s).duplicate():
		if str(o.get("k", "")) == "disk" and str(o.get("by", "")) == str(c.id):
			end_disk(eng, o, "%s's old disk winks out as the new one forms." % str(c.name))
	var spot := at
	if not eng.in_bounds(spot) or eng.cell(spot) in [WALL, PIT] or eng.cheb(spot, c.pos) > 6:
		spot = c.pos
	var o := MapObjects.make("disk", spot, FLOOR, {"by": str(c.id), "name": "%s's floating disk" % str(c.name),
		"until": int(eng.s.get("clock", 0)) + DISK_ROUNDS, "store": {"inventory": [], "coins": {}}})
	MapObjects.place(eng, o)
	eng.fx("burst", spot, spot, "#a8c8ff", [spot], "buff")
	eng.log_line("  A circular plane of force 3 ft across floats waist-high: it carries up to %d lb and follows %s for an hour (📦 beside it to load it)." % [DISK_LB, str(c.name)])
	return o

static func _disk_follow(eng: EngineBase, o: Dictionary, caster: Dictionary, trail: Array) -> void:
	if eng.cheb(o.pos, caster.pos) <= DISK_FOLLOW:
		return
	# Along the caster's track to the square 20 ft behind them; it can't cross a pit or a wall.
	var to: Vector2i = o.pos
	for i in range(trail.size() - 1, -1, -1):
		var q: Vector2i = trail[i]
		if eng.cheb(q, caster.pos) > DISK_FOLLOW:
			break
		to = q
	var ok := true
	for q in trail:
		if eng.cell(q) in [WALL, PIT]:
			ok = false
			break
	if ok:
		move_obj(eng, o, to)
	elif str(o.get("stuck_note", "")) == "":
		o.stuck_note = "x"
		eng.log_line("[color=#e8b84a]The floating disk can't cross that and hangs where it is.[/color]")

static func end_disk(eng: CombatEngine, o: Dictionary, why: String) -> void:
	var l := MapObjects.store_as_loot(o)
	MapObjects.remove(eng, o)
	eng.log_line("[color=#a8c8ff]%s[/color]" % why)
	if MapObjects.has_loot(l):
		MapObjects.place(eng, MapObjects.make("pile", o.pos, FLOOR, {"loot": l}))
		eng.log_line("  Its load drops to the ground.")

# ================================================================ Alarm and Leomund's Tiny Hut

## Wards on the map: state.wards = [{"k": "alarm" | "hut", "pos", "by", "until", "reach"}].
static func wards(s: Dictionary) -> Array:
	if not s.get("wards", null) is Array:
		s.wards = []
	return s.wards

static func cast_alarm(eng: CombatEngine, c: Dictionary, at: Vector2i) -> void:
	wards(eng.s).append({"k": "alarm", "pos": at, "by": str(c.id), "until": int(eng.s.get("clock", 0)) + WARD_ROUNDS, "reach": ALARM_REACH})
	eng.fx("burst", at, at, "#e8d8a0", [at], "buff")
	eng.log_line("  %s wards a 20-ft cube for 8 hours: an alarm sounds in %s's mind when anyone else comes into it." % [str(c.name), str(c.name)])

static func cast_hut(eng: CombatEngine, c: Dictionary) -> void:
	wards(eng.s).append({"k": "hut", "pos": c.pos, "by": str(c.id), "until": int(eng.s.get("clock", 0)) + WARD_ROUNDS, "reach": HUT_REACH})
	eng.fx("burst", c.pos, c.pos, "#d8c8a0", [c.pos], "buff")
	eng.log_line("  A dome of force 10 ft in radius rises around %s for 8 hours: creatures %s doesn't allow can't pass it. It ends if %s leaves it." % [str(c.name), str(c.name), str(c.name)])

## The ward of kind `k` covering local cell `p` ({} if none).
static func ward_at(s: Dictionary, k: String, p: Vector2i) -> Dictionary:
	for w in wards(s):
		if str(w.get("k", "")) == k and w.get("pos", null) is Vector2i and maxi(absi(w.pos.x - p.x), absi(w.pos.y - p.y)) <= int(w.get("reach", 2)):
			return w
	return {}

# ================================================================ the passing of time

## Server, after each request: disks run out or lose their casters, wards run out (a hut whose caster left it
## ends), and vehicles left alone may be robbed.
static func tick(eng: CombatEngine) -> void:
	var s: Dictionary = eng.s
	var clock := int(s.get("clock", 0))
	# Quaal's Feather Tokens (armory chat 8): the swan boat goes after 24 hours (once nobody is aboard), the roc
	# after a day or at 0 hit points.
	for o in MapObjects.list(s).duplicate():
		if str(o.get("k", "")) == "ship" and o.get("swan", false) and clock >= int(o.get("until", 0)):
			if eng.all_combatants().any(func(q): return eng.alive(q) and aboard(eng, q) == o):
				continue
			for dk in MapObjects.list(s).duplicate():
				if str(dk.get("k", "")) == "deck" and str(dk.get("of", "")) == str(o.id):
					MapObjects.remove(eng, dk)
			MapObjects.remove(eng, o)
			eng.log_line("[color=#a59cb5]The swan boat's day is over: it fades back into a single feather, and that fades too.[/color]")
	var roc_gone := false
	for c in eng.all_combatants():
		if int(c.get("quaal_until", 0)) > 0 and (clock >= int(c.quaal_until) or int(c.get("hp", 1)) <= 0):
			eng.log_line("[color=#a59cb5]The great feather-token bird vanishes.[/color]")
			c.gone = true
			roc_gone = true
	if roc_gone:
		eng.purge_gone(true)
	for o in MapObjects.list(s).duplicate():
		if str(o.get("k", "")) != "disk":
			continue
		var caster: Dictionary = eng.C(str(o.get("by", "")))
		if clock >= int(o.get("until", 0)):
			end_disk(eng, o, "The floating disk's hour is up: it vanishes.")
		elif caster.is_empty() or not caster.has("pos") or eng.cheb(caster.pos, o.pos) > DISK_BREAK:
			end_disk(eng, o, "%s is more than 100 ft from the floating disk: it vanishes." % (str(caster.name) if not caster.is_empty() else "Its caster"))
	var keep: Array = []
	for w in wards(s):
		if clock >= int(w.get("until", 0)):
			continue
		if str(w.get("k", "")) == "hut":
			var by: Dictionary = eng.C(str(w.get("by", "")))
			if by.is_empty() or not by.has("pos") or eng.cheb(by.pos, w.pos) > int(w.reach):
				eng.log_line("[color=#a59cb5]The tiny hut fades: its caster has left it.[/color]")
				continue
		keep.append(w)
	s.wards = keep
	if not Adventure.on(s):
		return
	for o in vehicles(s):
		_watch(eng, o, clock)

## Whether a party member who can mind the vehicle (a hero, a summoned guardian, a dog) is within 60 ft of `p`.
static func attended(eng: EngineBase, p: Vector2i) -> bool:
	for c in eng.all_combatants():
		if not c.has("pos") or str(c.get("team", "")) != "party" or not eng.alive(c) or c.get("dead", false) or int(c.get("hp", 0)) <= 0:
			continue
		var guard: bool = str(c.get("kind", "")) == "pc" or (str(c.get("summoner", "")) != "" and not c.get("owned", false)) \
			or str(c.get("mid", c.get("monster_id", ""))) == "mastiff" or str(c.get("name", "")).to_lower().contains("mastiff")
		if guard and eng.dist_to_cell(c, p) <= GUARD_REACH * 5:
			return true
	return false

## The danger where local cell `p` lies (0 in a town, where thieves don't work).
static func danger_at(s: Dictionary, p: Vector2i) -> int:
	if not s.get("stream", null) is Dictionary:
		return 0
	var st: Dictionary = s.stream
	var wp := p + Vector2i(int(st.get("ox", 0)), int(st.get("oy", 0)))
	var ck := Vector2i(floori(wp.x / float(MapStream.CHUNK)), floori(wp.y / float(MapStream.CHUNK)))
	if Adventure.town_of(st, ck) != Adventure.NO_TOWN:
		return 0
	return Adventure.danger_world(st, Vector2(wp))

static func _watch(eng: CombatEngine, o: Dictionary, clock: int) -> void:
	if attended(eng, o.pos):
		o.watch = clock
		# Back at a vehicle that was robbed while you were away: you see it now.
		var rb = o.get("robbed", null)
		if rb is Dictionary and not rb.get("seen", false):
			rb.seen = true
			eng.log_line("[color=#ff9c8f]🛒 Someone has been at the %s while you were away: %s gone. (Look for clues: click it.)[/color]" % [MapObjects.name_of(o).to_lower(), str(rb.get("what", "some cargo"))])
		return
	var since := int(o.get("watch", clock))
	if clock - since < THEFT_BLOCK:
		return
	var blocks := (clock - since) / THEFT_BLOCK
	o.watch = since + blocks * THEFT_BLOCK
	if MapObjects.store_empty(o) or danger_at(eng.s, o.pos) < THEFT_DANGER or MapObjects.HOLD.guarded(eng, o.pos):
		return
	var rng := _rng(eng, o, "watch")
	for i in blocks:
		if rng.randi() % THEFT_CHANCE == 0:
			attempt(eng, o, false, rng)
			return

static func _rng(eng: EngineBase, o: Dictionary, salt: String) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([str(o.get("id", "")), int(eng.s.get("clock", 0)), salt, eng.s.get("haul_seed", 0)])
	return rng

## Server, at a long rest on an Adventure map (out of town, danger 3+): one try at a vehicle with cargo in camp.
static func night_watch(eng: CombatEngine) -> void:
	if not Adventure.on(eng.s):
		return
	for o in vehicles(eng.s):
		if MapObjects.store_empty(o) or not attended(eng, o.pos) or danger_at(eng.s, o.pos) < THEFT_DANGER or MapObjects.HOLD.guarded(eng, o.pos):
			continue
		var rng := _rng(eng, o, "night")
		if rng.randi() % THEFT_CHANCE == 0:
			attempt(eng, o, true, rng)

## The thief that fits the danger: a bandit, a spy from danger 6, a mage (who can dispel a hut) from danger 9.
static func thief_kind(danger: int) -> String:
	if danger >= 9 and not Data.monster("mage").is_empty():
		return "mage"
	if danger >= 6 and not Data.monster("spy").is_empty():
		return "spy"
	return "bandit"

## A thief tries vehicle `o` (night: the party sleeps in camp beside it, someone on watch). Returns what happened:
## "hut", "glyph_kill", "alarm", "spotted", "stolen", or "" (nothing to take).
static func attempt(eng: CombatEngine, o: Dictionary, night: bool, rng: RandomNumberGenerator) -> String:
	var nm := MapObjects.name_of(o).to_lower()
	var danger := maxi(THEFT_DANGER, danger_at(eng.s, o.pos))
	var mid := thief_kind(danger)
	var thief: Dictionary = CombatantFactory.from_monster(eng.new_id("m"), mid)
	thief.team = "enemy"
	thief.name = "Thief" if mid == "bandit" else str(thief.name)
	# Leomund's Tiny Hut: ordinary thieves can't get through the dome; one who casts spells dispels it.
	var hut := ward_at(eng.s, "hut", o.pos)
	if not hut.is_empty():
		if mid != "mage":
			eng.log_line("[color=#9fe39f]🛖 In the %s someone tried the dome of the tiny hut around the %s, and couldn't get in.[/color]" % ["night" if night else "while", nm])
			return "hut"
		wards(eng.s).erase(hut)
		eng.log_line("[color=#ff9c8f]🛖 A spellcaster dispels the tiny hut around the %s![/color]" % nm)
	# A Glyph of Warding beside the vehicle (one the party drew, still armed): it goes off on the thief.
	var alerted := false
	for g in MapObjects.list(eng.s):
		if MapObjects.is_trap(g) and str(g.get("k", "")) == "trap" and str(g.get("trap", g.get("tid", ""))) in ["glyph", ""] and g.get("armed", true) \
				and str(g.get("safe_team", "")) == "party" and int(g.get("fall", 0)) == 0 and str(g.get("name", "")).begins_with("Glyph") \
				and maxi(absi(g.pos.x - o.pos.x), absi(g.pos.y - o.pos.y)) <= 1:
			g.armed = false
			var dmg := int(Dice.roll(str(g.get("dmg", "5d8"))).total)
			var save := rng.randi_range(1, 20) + int(floor((int(thief.get("scores", {}).get("dex", 10)) - 10) / 2.0))
			if save >= int(g.get("dc", 13)):
				dmg /= 2
			eng.log_line("[color=#ffb347]💥 The glyph of warding by the %s goes off on a thief: %d %s damage.[/color]" % [nm, dmg, str(g.get("dtype", "thunder"))])
			if dmg >= int(thief.hp):
				eng.log_line("[color=#9fe39f]  The thief is blasted apart before laying a hand on the cargo. Everything is still there.[/color]")
				return "glyph_kill"
			thief.hp = int(thief.hp) - dmg
			alerted = true
			break
	# Alarm on the vehicle: its caster is warned, and the thief is caught at it, goods in hand.
	var alarm := ward_at(eng.s, "alarm", o.pos)
	if not alarm.is_empty():
		alerted = true
	# At night the watch may spot the thief (the party's best passive Perception against the thief's Stealth).
	if night and not alerted:
		var watch := 0
		for c in eng.all_combatants():
			if str(c.get("kind", "")) == "pc" and str(c.get("team", "")) == "party" and c.has("pos") and eng.alive(c):
				watch = maxi(watch, eng.passive_score(c, "perception"))
		var sneak := rng.randi_range(1, 20) + eng.skill_bonus(thief, "stealth")
		if watch >= sneak:
			eng.log_line("[color=#9fe39f]🔦 In the night the watch spots a thief creeping up to the %s (passive Perception %d against Stealth %d) and drives them off empty-handed.[/color]" % [nm, watch, sneak])
			return "spotted"
	var took := _take(o, rng)
	if took.is_empty():
		return ""
	thief.stolen = took.goods
	var what := str(took.text)
	if alerted:
		var at := _free_by(eng, o.pos, 1, 3)
		if at.x >= 0:
			thief.pos = at
			eng.s.combatants[thief.id] = thief
			o.robbed = {"by": str(thief.id), "what": what, "seen": true, "clue": true}
			var who: Dictionary = eng.C(str(alarm.get("by", ""))) if not alarm.is_empty() else {}
			eng.log_line("[color=#ff9c8f][b]🔔 %s![/b] A %s is at the %s with %s. Catch them before they get away![/color]" % [
				("Alarm in %s's mind" % str(who.name)) if not who.is_empty() else "A blast at the wagon", str(thief.name).to_lower(), nm, what])
			eng.fx("burst", at, at, "#ff9c8f", [at], "")
			return "alarm"
	# Away into the land: a hideout 120 to 240 ft off, where there's room on the map.
	var dir := Vector2(1, 0).rotated(rng.randf() * TAU)
	var hide := Vector2i(-1, -1)
	for tries in 12:
		var far := rng.randi_range(24, 48)
		var q: Vector2i = o.pos + Vector2i((dir * far).round())
		hide = _free_by(eng, q, 0, 4)
		if hide.x >= 0:
			break
		dir = dir.rotated(0.6)
	if hide.x < 0:
		hide = _free_by(eng, o.pos, 6, 12)
	if hide.x < 0:
		return ""
	thief.pos = hide
	thief.hiding = true
	eng.s.combatants[thief.id] = thief
	o.robbed = {"by": str(thief.id), "what": what, "seen": alerted or night, "clue": false}
	if night:
		eng.log_line("[color=#ff9c8f]🛒 In the morning the %s has been rifled: %s gone. (Look for clues: click it.)[/color]" % [nm, what])
	elif alerted:
		eng.log_line("[color=#ff9c8f]💥 A blast from the %s: a thief got away with %s.[/color]" % [nm, what])
	return "stolen"

## The goods a thief carries off: one to three of the cargo's stacks (dearest first, by chance) and half its coins.
static func _take(o: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var st := MapObjects.store_of(o)
	var stacks: Array = st.inventory.duplicate()
	stacks.sort_custom(func(a, b): return Inventory.unit_price(a) * int(a.get("qty", 1)) > Inventory.unit_price(b) * int(b.get("qty", 1)))
	var goods := {"inventory": [], "coins": {}}
	var names: Array = []
	var n := mini(stacks.size(), rng.randi_range(1, 3))
	for i in n:
		var e: Dictionary = stacks[mini(i + (1 if rng.randf() < 0.3 and i + 1 < stacks.size() else 0), stacks.size() - 1)]
		if not st.inventory.has(e):
			continue
		var moved := Inventory.transfer(st, goods, str(e.uid), 0)
		if not moved.is_empty():
			names.append(("%d× " % int(moved.get("qty", 1)) if int(moved.get("qty", 1)) > 1 else "") + Inventory.display_name(moved))
	var half := {}
	for k in Inventory.COINS:
		var v := int(st.coins.get(k, 0)) / 2
		if v > 0:
			half[k] = v
	if not half.is_empty():
		var got := Inventory.transfer_coins(st, goods, half)
		if not got.is_empty():
			names.append(Inventory.fmt_coins(got))
	if names.is_empty():
		return {}
	return {"goods": goods, "text": ", ".join(names)}

static func _free_by(eng: EngineBase, at: Vector2i, r0: int, r1: int) -> Vector2i:
	for r in range(r0, r1 + 1):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var p := at + Vector2i(dx, dy)
				if eng.in_bounds(p) and not eng.blocks_move(p) and eng.cell(p) in [FLOOR, DIFFICULT] and eng.creature_at(p).is_empty() and ship_at(eng.s, p).is_empty():
					return p
	return Vector2i(-1, -1)

## The thief who robbed vehicle `o`, if still about ({} otherwise).
static func thief_of(eng: EngineBase, o: Dictionary) -> Dictionary:
	var rb = o.get("robbed", null)
	if not rb is Dictionary:
		return {}
	var t: Dictionary = eng.C(str(rb.get("by", "")))
	if t.is_empty() or not eng.alive(t) or t.get("dead", false) or int(t.get("hp", 0)) <= 0:
		return {}
	return t

static func dir_word(v: Vector2i) -> String:
	if v == Vector2i.ZERO:
		return "nowhere"
	var a := Vector2(v).angle()
	return DIRS8[posmod(int(round(a / (TAU / 8.0))), 8)]

## Look for clues at robbed vehicle `o`: Intelligence (Investigation) DC 12 gives the way the thief went.
static func clues(eng: CombatEngine, c: Dictionary, o: Dictionary) -> bool:
	var t := thief_of(eng, o)
	if t.is_empty():
		eng.log_line("[color=#888]There's nothing more to learn here.[/color]")
		return false
	var r: Dictionary = eng.ability_check(c, {"skill": "investigation", "dc": CLUE_DC, "label": "Investigation"})
	if r.get("ok", false):
		o.robbed.clue = true
		eng.log_line("%s studies the %s (Investigation %d vs DC %d): a cut strap, scuffed earth and a dropped coin. The thief went %s, about %d ft. Follow the tracks to find them." % [
			str(c.name), MapObjects.name_of(o).to_lower(), int(r.total), CLUE_DC, dir_word(t.pos - o.pos), eng.cheb(t.pos, o.pos) * 5])
	else:
		eng.log_line("%s looks the %s over (Investigation %d vs DC %d) but can't make out which way the thief went." % [str(c.name), MapObjects.name_of(o).to_lower(), int(r.total), CLUE_DC])
	return true

## Follow the tracks from robbed vehicle `o`: Wisdom (Survival) DC 13 (PHB p.178: following tracks) marks the hideout.
static func track(eng: CombatEngine, c: Dictionary, o: Dictionary) -> bool:
	var t := thief_of(eng, o)
	if t.is_empty():
		eng.log_line("[color=#888]The trail has gone cold.[/color]")
		return false
	var r: Dictionary = eng.ability_check(c, {"skill": "survival", "dc": TRACK_DC, "label": "Survival"})
	if r.get("ok", false):
		t.erase("hiding")
		var labels: Array = eng.s.get("labels", [])
		labels.append({"text": "👣 Thief's hideout", "x": float(t.pos.x) + 0.5, "y": float(t.pos.y) - 0.3, "kind": "place", "color": "#ff9c8f"})
		eng.s.labels = labels
		eng.fx("burst", t.pos, t.pos, "#ff9c8f", [t.pos], "")
		eng.log_line("%s follows the tracks (Survival %d vs DC %d) to where the thief lies low, %d ft %s: marked on the map." % [str(c.name), int(r.total), TRACK_DC,
			eng.cheb(t.pos, o.pos) * 5, dir_word(t.pos - o.pos)])
	else:
		eng.log_line("%s loses the trail (Survival %d vs DC %d)." % [str(c.name), int(r.total), TRACK_DC])
	return true

# ================================================================ object verbs (MapObjects)

## The vehicle actions `c` has right now (they live in the map's verb menu, not on the hotbar).
static func actions(eng: CombatEngine, c: Dictionary) -> Array:
	var out: Array = []
	if str(c.get("team", "")) != "party" or str(c.get("kind", "")) != "pc":
		return out
	var vs := vehicles(eng.s).filter(func(o): return is_vehicle(o))
	if vs.is_empty():
		return out
	var free := "free" if not eng.s.get("in_combat", false) else "action"
	out.append(eng._act("veh_hitch", "Hitch Animal", "object", free, "object", 5, "Hitch an animal standing next to a cart or wagon to it. Animals pull up to five times their carrying capacity, the vehicle included (PHB p.157).", {"cat": "basic"}))
	out.append(eng._act("veh_unhitch", "Unhitch", "object", free, "object", 5, "Unhitch the animals from a cart or wagon.", {"cat": "basic"}))
	if vs.any(func(o): return not thief_of(eng, o).is_empty()):
		out.append(eng._act("veh_clues", "Look for Clues", "object", free, "object", 5, "An Intelligence (Investigation) check (DC %d) at a robbed vehicle: which way did the thief go?" % CLUE_DC, {"cat": "basic"}))
		out.append(eng._act("veh_track", "Follow the Tracks", "object", free, "object", 5, "A Wisdom (Survival) check (DC %d): follow the thief's trail to the hideout." % TRACK_DC, {"cat": "basic"}))
	return out

static func fits(aid: String, eng: EngineBase, o: Dictionary) -> bool:
	if not is_vehicle(o):
		return false
	match aid:
		"veh_hitch": return true
		"veh_unhitch": return not o.get("pullers", []).is_empty()
		"veh_clues": return not thief_of(eng, o).is_empty()
		"veh_track": return not thief_of(eng, o).is_empty() and o.robbed.get("clue", false)
	return false

static func execute(eng: CombatEngine, c: Dictionary, aid: String, o: Dictionary) -> bool:
	match aid:
		"veh_hitch":
			var cands := hitchable(eng, o, str(c.get("team", "party")))
			cands.sort_custom(func(a, b): return int(str(a.get("summoner", "")) == str(c.id)) > int(str(b.get("summoner", "")) == str(c.id)))
			var why := hitch(eng, o, cands[0] if not cands.is_empty() else {})
			if why != "":
				eng.log_line("[color=#888]%s[/color]" % why)
				return false
			return true
		"veh_unhitch":
			unhitch(eng, o)
			return true
		"veh_clues":
			return clues(eng, c, o)
		"veh_track":
			return track(eng, c, o)
	return false

# ================================================================ keeping vehicles across the endless map

## Vehicles (and the animals hitched to them) on ground the map is about to drop: they're stored with the map's
## origin and come back with their ground, as parked monsters do (MapStream._park / _unpark).
static func park_strip(eng: EngineBase, st: Dictionary, strip: Rect2i) -> void:
	var s: Dictionary = eng.s
	for o in vehicles(s).duplicate():
		if not strip.has_point(o.pos):
			continue
		_park_obj(eng, st, o)

static func _park_obj(eng: EngineBase, st: Dictionary, o: Dictionary) -> void:
	var s: Dictionary = eng.s
	var rec := {"o": o.duplicate(true), "parts": [], "beasts": [], "org": [int(st.get("ox", 0)), int(st.get("oy", 0))]}
	if is_ship(o):
		for d in decks(s, o):
			if d != o:
				rec.parts.append(d.duplicate(true))
				MapObjects.list(s).erase(d)
				eng.set_cell(d.pos, WATER)
		eng.set_cell(o.pos, WATER)
	else:
		for b in pullers(eng, o):
			if str(b.get("team", "")) == "party" and str(b.get("kind", "")) != "pc" and not (b.has("rider") and not eng.rider_of(b).is_empty()):
				rec.beasts.append(b)
				s.combatants.erase(b.id)
		MapObjects.remove(eng, o)
	MapObjects.list(s).erase(o)
	if not st.get("parked_veh", null) is Array:
		st.parked_veh = []
	st.parked_veh.append(rec)

## New ground in local rect `r`: parked vehicles that stood there come back.
static func unpark(eng: EngineBase, st: Dictionary, r: Rect2i) -> void:
	var parked = st.get("parked_veh", null)
	if not parked is Array or parked.is_empty():
		return
	var keep: Array = []
	for rec in parked:
		var d := Vector2i(int(rec.org[0]) - int(st.get("ox", 0)), int(rec.org[1]) - int(st.get("oy", 0)))
		var o: Dictionary = rec.o
		var at: Vector2i = o.pos + d
		var parts_ok := true
		for p in rec.parts:
			if not r.has_point(p.pos + d):
				parts_ok = false
		if not r.has_point(at) or not parts_ok:
			keep.append(rec)
			continue
		o.pos = at
		MapObjects.list(eng.s).append(o)
		if MapObjects.cell_of(o) >= 0:
			o.under = MapObjects._base_terrain(eng.cell(at)) if not is_ship(o) else WATER
			eng.set_cell(at, MapObjects.cell_of(o))
		for p in rec.parts:
			p.pos = p.pos + d
			p.under = WATER
			MapObjects.list(eng.s).append(p)
			eng.set_cell(p.pos, FLOOR)
		var ids: Array = []
		for b in rec.beasts:
			MapStream.shift_in_place(b, d)
			var spot := _free_by(eng, at, 1, 4)
			b.pos = spot if spot.x >= 0 else at
			if eng.s.combatants.has(b.id):
				b.id = eng.new_id("s")
			eng.s.combatants[b.id] = b
			ids.append(str(b.id))
		if is_vehicle(o):
			o.pullers = ids
	st.parked_veh = keep
	MapObjects.SIEGE._note_towers(eng.s)

## Road travel and other long trips (MapStream.relocate): what the party takes along. A drawn vehicle comes if
## its lead animal is in the party and it isn't left behind unattended (it rolls with them); a floating disk comes
## with its caster. Returns [{o, beasts?}] taken off the map, for arrive() to put down at the far end; the rest
## stay behind, parked. `carry` false (down a stair between realms): every vehicle stays behind; only a disk comes.
static func pack_for_trip(eng: EngineBase, st: Dictionary, carry := true) -> Array:
	var out: Array = []
	for o in MapObjects.list(eng.s).duplicate():
		var k := str(o.get("k", ""))
		if k == "disk":
			var caster: Dictionary = eng.C(str(o.get("by", "")))
			if not caster.is_empty() and str(caster.get("team", "")) == "party":
				MapObjects.list(eng.s).erase(o)
				out.append({"o": o})
		elif is_vehicle(o) and carry and not pullers(eng, o).is_empty() and attended(eng, o.pos):
			MapObjects.remove(eng, o)
			out.append({"o": o})
		elif k in ["vehicle", "ship", "siege"]:
			_park_obj(eng, st, o)
	return out

## Put the vehicles from pack_for_trip down beside the party at the far end.
static func arrive(eng: EngineBase, taken: Array, at: Vector2i) -> void:
	for t in taken:
		var o: Dictionary = t.o
		var spot := Vector2i(-1, -1)
		if is_vehicle(o):
			var lead: Array = pullers(eng, o)
			spot = _free_land(eng, lead[0].pos if not lead.is_empty() else at, 6)
		else:
			var caster: Dictionary = eng.C(str(o.get("by", "")))
			spot = _free_by(eng, caster.pos if not caster.is_empty() else at, 1, 4)
		if spot.x < 0:
			continue
		o.pos = spot
		o.erase("under")
		MapObjects.list(eng.s).append(o)
		if MapObjects.cell_of(o) >= 0:
			o.under = MapObjects._base_terrain(eng.cell(spot))
			eng.set_cell(spot, MapObjects.cell_of(o))

# ================================================================ stabling (PHB p.157: 5 sp a day)

const STABLE_CP := 50

## Server, at a long rest at an inn: each owned animal in town is stabled for the night at 5 sp, paid by its owner
## (what they can't pay, they don't). Returns the copper paid.
static func stable_fees(eng: CombatEngine) -> int:
	var paid := 0
	var n := 0
	for b in eng.all_combatants():
		if not is_owned(b) or not eng.alive(b) or b.get("dead", false):
			continue
		var owner: Dictionary = eng.C(str(b.get("summoner", "")))
		if owner.is_empty() or not owner.get("coins", null) is Dictionary:
			continue
		if Inventory.pay(owner, STABLE_CP):
			paid += STABLE_CP
			n += 1
	if n > 0:
		eng.log_line("[color=#ffd166]🐴 %d animal%s stabled for the night: %s.[/color]" % [n, "" if n == 1 else "s", "%d sp" % (paid / 10)])
	return paid
