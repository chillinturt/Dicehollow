extends RefCounted
## Building IV (armory chat 28): strongholds. The DMG's Building a Stronghold table (DMG p.128) as projects, their
## upkeep (DMG p.127), a treasury, a garrison, and raids.
##
## Rules used:
##   * A town's leader puts the party in touch with a builders' guild (TalkPanel, request "hold_hire"): the character
##     carries the charter (c.hold_charter), and Build › Found a Stronghold lays it out from the square picked (its gate
##     there, its walls running away from the founder) and pays the DMG cost from the party's purses. The cost covers
##     the labour (DMG: "the cost and time assume the workers"). Guildhalls stand in or by the leader's town; every other
##     kind in the wilds.
##   * It rises over calendar days, the DMG's construction time: a day of work for each day while a party character is
##     on the site (within ON_SITE squares), and (DMG: "each day spent away from the site adds 3 days") a third of a day
##     for each day away (poll: RAW). Stages: the site is cleared and a foreman waits by the gate; at a third its walls
##     stand; at two thirds its buildings and gate; when done, a steward, a storehouse and the staff.
##   * Upkeep (DMG maintenance table, staff included) is paid every day from the stronghold's treasury (the steward
##     takes deposits and pays out). An empty treasury sends the staff away: no garrison, and no safe rest until they
##     are hired again. Guildhalls and trading posts can be run as a business (DMG "Running a Business").
##   * A staffed, undamaged stronghold is a safe long-rest spot: it counts as an inn, the garrison keeps watch (a raid
##     due during the rest arrives after it), nothing is stolen from wagons and animals inside its walls, and nobody pays
##     stable fees. Its storehouse is a party chest. It is drawn on the 🌍 Map and the road-travel menu can go there.
##   * Raids (poll: at the existing rate, a stronghold counted as a town): when a raid is warned of, it picks the party or
##     one of its finished strongholds, evenly. At a stronghold with the party there, the band attacks its gate and up to
##     MUSTER of the garrison's skilled hirelings fight beside the party (MM guards); without the party, the garrison
##     holds or falls by its strength, walls and gate (raid_away): a breach loses part of the treasury, some staff, and
##     leaves damage to repair before it is safe again.
##   * Poll: built piece by piece too: Build › Claim as Stronghold turns an enclosure with a door, out of town, into a
##     stronghold (a lodge, or a fortified house with 16+ squares of stone wall).
##   * Magic: Mighty Fortress (XGtE) raises a 120-ft stone fortress at once for 7 days (permanent once cast on the same
##     spot every 7 days for a year: 52 castings); a raised Instant Fortress counts as a stronghold while it stands.
## Records: stream.holds = {"h<n>": rec}, stream.hold_n. rec = {"id", "kind", "name", "layer", "r": [x, y, w, h] (world),
## "gate": [x, y] (world) or [], "side", "need" (days), "done" (days, float), "stage" 0-3, "at" (clock of the last tick),
## "built" (clock or 0), "cp" (treasury), "staffed", "skilled", "untrained", "pay_at", "damage" (cp), "repair_at",
## "until" (Mighty Fortress), "casts", "by", "blds" (DetailPaint building ids), "owner"}.

const DAY := 14400
const ON_SITE := 20            # squares from the footprint that count as being on the site
const AWAY_RATE := 1.0 / 3.0   # DMG: each day away adds 3 days
const MUSTER := 8              # garrison guards who fight beside the party at a raid
const MAX_HOLDS := 12
const MIGHTY_DAYS := 7
const MIGHTY_CASTS := 52       # once every 7 days for a year
const RAID_NEAR := 12          # squares round a stronghold where the party counts as there for a raid

## The DMG table (cost, days) with its maintenance (gp a day, skilled and untrained hirelings), the wall that rings it,
## its size (squares, gate on the south wall) and its buildings: [kind, style, size, anchor, dx, dy, side ("" = by anchor)].
const KINDS := {
	"tower": {"name": "Fortified tower", "noun": "Tower", "gp": 15000, "days": 100, "upkeep": 25, "skilled": 10, "untrained": 0, "wall": "stone", "w": 12, "h": 12,
		"blds": [["tower", "dwarf", "large", "c", 0, 0, ""]], "desc": "A stone tower inside a ringwall."},
	"outpost": {"name": "Outpost or fort", "noun": "Fort", "gp": 15000, "days": 100, "upkeep": 50, "skilled": 20, "untrained": 40, "wall": "palisade", "w": 18, "h": 16,
		"blds": [["barracks", "human", "small", "nw", 0, 0, ""], ["tower", "dwarf", "small", "ne", 0, 0, ""], ["stable", "human", "small", "sw", 0, 0, ""]],
		"desc": "A palisade fort with barracks, a watchtower and a stable."},
	"keep": {"name": "Keep or small castle", "noun": "Keep", "gp": 50000, "days": 400, "upkeep": 100, "skilled": 50, "untrained": 50, "wall": "stone", "w": 24, "h": 24,
		"blds": [["barracks", "human", "medium", "n", 0, 0, ""], ["tower", "dwarf", "small", "nw", 0, 0, ""], ["tower", "dwarf", "small", "ne", 0, 0, ""],
			["stable", "human", "small", "sw", 0, 0, ""], ["smithy", "human", "small", "se", 0, 0, ""]],
		"desc": "A curtain wall with two towers, a hall, a stable and a smithy."},
	"palace": {"name": "Palace or large castle", "noun": "Castle", "gp": 500000, "days": 1200, "upkeep": 400, "skilled": 200, "untrained": 100, "wall": "stone", "w": 32, "h": 32,
		"blds": [["tavern", "human", "large", "n", 0, 0, ""], ["tower", "dwarf", "small", "nw", 0, 0, ""], ["tower", "dwarf", "small", "ne", 0, 0, ""],
			["barracks", "human", "small", "w", 0, 0, ""], ["barracks", "human", "small", "e", 0, 0, ""], ["stable", "human", "small", "sw", 0, 0, ""],
			["smithy", "human", "small", "se", 0, 0, ""], ["chapel", "human", "small", "c", 0, 2, ""]],
		"desc": "A great castle: a hall, towers, barracks, a chapel, a stable and a smithy."},
	"abbey": {"name": "Abbey", "noun": "Abbey", "gp": 50000, "days": 400, "upkeep": 20, "skilled": 5, "untrained": 25, "wall": "stone", "w": 22, "h": 22,
		"blds": [["temple", "human", "medium", "n", 0, 0, ""], ["house", "human", "small", "sw", 0, 0, ""], ["stable", "human", "small", "se", 0, 0, ""]],
		"desc": "A walled abbey church with a dormitory and a stable."},
	"temple": {"name": "Temple", "noun": "Temple", "gp": 50000, "days": 400, "upkeep": 25, "skilled": 10, "untrained": 10, "wall": "stone", "w": 20, "h": 20,
		"blds": [["temple", "human", "small", "n", 0, 0, ""], ["house", "human", "small", "sw", 0, 0, ""], ["house", "human", "small", "se", 0, 0, ""]],
		"desc": "A temple with priests' houses inside a low wall."},
	"estate": {"name": "Noble estate with manor", "noun": "Manor", "gp": 25000, "days": 150, "upkeep": 10, "skilled": 3, "untrained": 15, "wall": "wood", "w": 18, "h": 16,
		"blds": [["house", "human", "large", "n", 0, 0, ""], ["stable", "human", "small", "sw", 0, 0, ""], ["house", "human", "small", "se", 0, 0, ""]],
		"desc": "A manor house, a stable and a cottage behind a timber fence."},
	"guildhall": {"name": "Guildhall", "noun": "Guildhall", "gp": 5000, "days": 60, "upkeep": 5, "skilled": 5, "untrained": 3, "wall": "", "w": 10, "h": 10, "town": true, "business": true,
		"blds": [["tavern", "human", "small", "nw0", 0, 0, "south"]], "desc": "A guild's hall in a town or city."},
	"trading_post": {"name": "Trading post", "noun": "Trading Post", "gp": 5000, "days": 60, "upkeep": 10, "skilled": 4, "untrained": 2, "wall": "palisade", "w": 16, "h": 16, "business": true,
		"blds": [["shop", "human", "small", "nw", 0, 0, ""], ["stable", "human", "small", "ne", 0, 0, ""], ["house", "human", "small", "sw", 0, 0, ""]],
		"desc": "A store, a stable and a house behind a palisade."},
	# Not on the builders' list: Mighty Fortress, an Instant Fortress, and the party's own buildings claimed.
	"mighty": {"name": "Mighty fortress", "noun": "Fortress", "gp": 0, "days": 0, "upkeep": 0, "skilled": 0, "untrained": 100, "wall": "stone", "w": 24, "h": 24, "magic": true,
		"blds": [["tower", "dwarf", "small", "nw", 0, 0, ""], ["tower", "dwarf", "small", "ne", 0, 0, ""], ["tower", "dwarf", "small", "sw", 0, 0, ""],
			["tower", "dwarf", "small", "se", 0, 0, ""], ["barracks", "human", "medium", "n", 0, 0, ""]],
		"desc": "A stone fortress with four towers and a keep, kept by a hundred invisible servants."},
	"instant": {"name": "Instant fortress", "noun": "Fortress", "gp": 0, "days": 0, "upkeep": 0, "skilled": 0, "untrained": 0, "wall": "", "w": 4, "h": 4, "magic": true,
		"blds": [], "desc": "An adamantine tower, 20 feet square."},
	"lodge": {"name": "Lodge", "noun": "Lodge", "gp": 0, "days": 0, "upkeep": 1, "skilled": 1, "untrained": 0, "wall": "", "w": 0, "h": 0, "claim": true,
		"blds": [], "desc": "A building of the party's own, claimed as a home."},
	"fortified": {"name": "Fortified house", "noun": "Stronghold", "gp": 0, "days": 0, "upkeep": 25, "skilled": 10, "untrained": 0, "wall": "", "w": 0, "h": 0, "claim": true,
		"blds": [], "desc": "A stone building of the party's own, claimed and garrisoned (upkeep as a fortified tower)."},
}
## The builders' list (the DMG table), in its order.
const ORDER := ["abbey", "guildhall", "keep", "estate", "outpost", "palace", "temple", "tower", "trading_post"]
const ROT := {"south": "west", "west": "north", "north": "east", "east": "south"}
## DMG Running a Business (d100 + days, at most 30): [top, what the business does with its maintenance, profit dice].
const BUSINESS := [[20, -0.5, ""], [30, 0.0, ""], [40, 0.5, ""], [60, 1.0, ""], [80, 1.0, "1d6"], [90, 1.0, "2d8"], [999, 1.0, "3d10"]]
const BUSINESS_DAYS := 10

# ================================================================ records

static func holds(st) -> Dictionary:
	if not st is Dictionary:
		return {}
	if not st.get("holds", null) is Dictionary:
		st.holds = {}
	return st.holds

static func list(s: Dictionary) -> Array:
	var st = s.get("stream", null)
	if not st is Dictionary or not st.get("holds", null) is Dictionary:
		return []
	return st.holds.values()

static func by_id(s: Dictionary, hid: String) -> Dictionary:
	var st = s.get("stream", null)
	if not st is Dictionary or not st.get("holds", null) is Dictionary:
		return {}
	return st.holds.get(hid, {})

static func info(h: Dictionary) -> Dictionary:
	return KINDS.get(str(h.get("kind", "")), KINDS.tower)

static func rect(h: Dictionary) -> Rect2i:
	var r: Array = h.get("r", [0, 0, 0, 0])
	return Rect2i(int(r[0]), int(r[1]), int(r[2]), int(r[3]))

static func finished(h: Dictionary) -> bool:
	return int(h.get("stage", 0)) >= 3

static func full_staff(h: Dictionary) -> Array:
	var d := info(h)
	return [int(d.skilled), int(d.untrained)]

## A saved game's holds, checked.
static func clean_holds(v) -> Dictionary:
	var out := {}
	if not v is Dictionary:
		return out
	for hid in v:
		var h = v[hid]
		if not h is Dictionary or not KINDS.has(str(h.get("kind", ""))) or not h.get("r", null) is Array or (h.r as Array).size() != 4:
			continue
		var o := {"id": str(hid).left(12), "kind": str(h.kind), "name": str(h.get("name", "Stronghold")).left(60), "layer": str(h.get("layer", "surface")).left(20),
			"r": [int(h.r[0]), int(h.r[1]), clampi(int(h.r[2]), 1, 64), clampi(int(h.r[3]), 1, 64)], "side": str(h.get("side", "south")) if str(h.get("side", "")) in ROT else "south",
			"need": maxf(0.0, float(h.get("need", 0))), "done": maxf(0.0, float(h.get("done", 0))), "stage": clampi(int(h.get("stage", 0)), 0, 3),
			"at": int(h.get("at", 0)), "built": int(h.get("built", 0)), "cp": maxi(0, int(h.get("cp", 0))), "staffed": bool(h.get("staffed", false)),
			"skilled": maxi(0, int(h.get("skilled", 0))), "untrained": maxi(0, int(h.get("untrained", 0))), "pay_at": int(h.get("pay_at", 0)),
			"damage": maxi(0, int(h.get("damage", 0))), "repair_at": int(h.get("repair_at", 0)), "until": int(h.get("until", 0)),
			"casts": maxi(0, int(h.get("casts", 0))), "by": str(h.get("by", "")).left(20), "owner": str(h.get("owner", "")).left(40),
			"gate": [int(h.gate[0]), int(h.gate[1])] if h.get("gate", null) is Array and (h.gate as Array).size() == 2 else [],
			"blds": (h.get("blds", []) as Array).map(func(x): return str(x).left(12)) if h.get("blds", null) is Array else []}
		if h.get("uid", null) != null:
			o.uid = str(h.uid).left(20)
		out[o.id] = o
		if out.size() >= MAX_HOLDS * 2:
			break
	return out

# ================================================================ the plan of a stronghold

## The size of building kind k at "small" / "medium" / "large" with its door on `side` (DetailPaint.add_building's rule).
static func bsize(k: String, size: String, side: String) -> Vector2i:
	var sz: Array = StructureBuilder.SIZES[k]
	var f := {"small": 0.0, "medium": 0.5, "large": 1.0}.get(size, 0.5) as float
	var L := int(round(lerpf(float(sz[0]), float(sz[1]), f)))
	var D := int(round(lerpf(float(sz[2]), float(sz[3]), f)))
	return Vector2i(L, D) if side in ["north", "south"] else Vector2i(D, L)

## Kind `kind`'s layout, gate on the south wall: {"w", "h", "walls": [Vector2i], "gate", "steward", "store",
## "blds": [{"k", "st", "size", "side", "r": Rect2i}], "wall"}. Plan squares run from (0, 0) at the north-west corner.
static func plan(kind: String) -> Dictionary:
	var d: Dictionary = KINDS.get(kind, {})
	if d.is_empty() or int(d.w) <= 0:
		return {}
	var W := int(d.w)
	var H := int(d.h)
	var out := {"w": W, "h": H, "walls": [], "gate": Vector2i(-1, -1), "steward": Vector2i(W / 2, H - 3), "store": Vector2i(W / 2 + 1, H - 3), "blds": [], "wall": str(d.wall)}
	if str(d.wall) != "":
		out.gate = Vector2i(W / 2, H - 1)
		for x in W:
			for y in [0, H - 1]:
				if Vector2i(x, y) != out.gate:
					out.walls.append(Vector2i(x, y))
		for y in range(1, H - 1):
			out.walls.append(Vector2i(0, y))
			out.walls.append(Vector2i(W - 1, y))
	else:
		out.steward = Vector2i(W / 2, H - 1)
		out.store = Vector2i(W / 2 + 1, H - 1)
	for b in d.blds:
		var anchor := str(b[3])
		var side := str(b[6])
		if side == "":
			side = "south" if anchor in ["n", "nw", "ne", "c"] else ("north" if anchor in ["s", "sw", "se"] else ("east" if anchor == "w" else "west"))
		var sz := bsize(str(b[0]), str(b[2]), side)
		var p := Vector2i.ZERO
		match anchor:
			"nw": p = Vector2i(2, 2)
			"ne": p = Vector2i(W - 2 - sz.x, 2)
			"sw": p = Vector2i(2, H - 2 - sz.y)
			"se": p = Vector2i(W - 2 - sz.x, H - 2 - sz.y)
			"n": p = Vector2i((W - sz.x) / 2, 2)
			"s": p = Vector2i((W - sz.x) / 2, H - 2 - sz.y)
			"w": p = Vector2i(2, (H - sz.y) / 2)
			"e": p = Vector2i(W - 2 - sz.x, (H - sz.y) / 2)
			"c": p = Vector2i((W - sz.x) / 2, (H - sz.y) / 2)
			"nw0": p = Vector2i(0, 0)
		p += Vector2i(int(b[4]), int(b[5]))
		out.blds.append({"k": str(b[0]), "st": str(b[1]), "size": str(b[2]), "side": side, "r": Rect2i(p, sz)})
	return out

## The plan turned a quarter clockwise (the gate on the south wall goes to the west wall).
static func rot_cw(p: Dictionary) -> Dictionary:
	var W := int(p.w)
	var H := int(p.h)
	var f := func(v: Vector2i) -> Vector2i: return Vector2i(H - 1 - v.y, v.x) if v.x >= 0 else v
	var out := {"w": H, "h": W, "walls": (p.walls as Array).map(func(v): return f.call(v)), "gate": f.call(p.gate), "steward": f.call(p.steward),
		"store": f.call(p.store), "blds": [], "wall": p.wall}
	for b in p.blds:
		var r: Rect2i = b.r
		out.blds.append({"k": b.k, "st": b.st, "size": b.size, "side": ROT[str(b.side)], "r": Rect2i(H - r.position.y - r.size.y, r.position.x, r.size.y, r.size.x)})
	return out

## The plan with its gate on wall `side`.
static func plan_facing(kind: String, side: String) -> Dictionary:
	var p := plan(kind)
	if p.is_empty():
		return p
	var turns: int = {"south": 0, "west": 1, "north": 2, "east": 3}.get(side, 0)
	for i in turns:
		p = rot_cw(p)
	return p

## Founding from square `at` (the gate's square) picked next to the founder at `from` (local squares): the plan, its
## gate side and its north-west corner (local): {"plan", "side", "nw"}. The walls run away from the founder.
static func layout_from(kind: String, from: Vector2i, at: Vector2i) -> Dictionary:
	var d := at - from
	var side := "south"
	if absi(d.x) > absi(d.y):
		side = "west" if d.x > 0 else "east"
	elif d.y > 0:
		side = "north"
	var p := plan_facing(kind, side)
	if p.is_empty():
		return {}
	var anchor: Vector2i = p.gate if p.gate.x >= 0 else p.steward
	return {"plan": p, "side": side, "nw": at - anchor}

# ================================================================ where it can stand

static func _st(eng: EngineBase) -> Dictionary:
	var st = eng.s.get("stream", null)
	return st if st is Dictionary else {}

static func on(s: Dictionary) -> bool:
	return Adventure.on(s) and MapStream.enabled(s) and MapObjects.BLD.on(s)

static func _origin(st: Dictionary) -> Vector2i:
	return Vector2i(int(st.get("ox", 0)), int(st.get("oy", 0)))

static func _here(eng: EngineBase, h: Dictionary) -> bool:
	var st := _st(eng)
	return not st.is_empty() and str(h.get("layer", "surface")) == DetailPaint.layer_of(st)

## Local square of world cell wc when it is on the map now (and the hold is on this layer), else (-1, -1).
static func _live(eng: EngineBase, h: Dictionary, wc: Vector2i) -> Vector2i:
	if not _here(eng, h):
		return Vector2i(-1, -1)
	var p := wc - _origin(_st(eng))
	return p if eng.in_bounds(p) else Vector2i(-1, -1)

## Why kind `kind` can't be laid out with plan p at local corner nw ("" when it can). Squares off the map are read
## from the generated ground.
static func site_problem(eng: EngineBase, kind: String, p: Dictionary, nw: Vector2i, town := Vector2i(-99999, -99999)) -> String:
	var st := _st(eng)
	if st.is_empty():
		return "Strongholds stand in an Adventure world."
	var d: Dictionary = KINDS[kind]
	var o := _origin(st)
	var r := Rect2i(nw + o, Vector2i(int(p.w), int(p.h)))
	for h in list(eng.s):
		if str(h.get("layer", "")) == DetailPaint.layer_of(st) and rect(h).grow(2).intersects(r):
			return "That runs into %s." % str(h.name)
	var lv := DetailPaint.layer_rec(DetailPaint.holder(st), DetailPaint.layer_of(st))
	if not lv.is_empty():
		for id in lv.b:
			var br := DetailPaint.bld_rect(lv.b[id])
			if Rect2i(br.position + DetailPaint.frame(st)[0], br.size).intersects(r):
				return "A building stands in the way."
	var near_town := false
	for y in int(p.h):
		for x in int(p.w):
			var lp := nw + Vector2i(x, y)
			var wc := lp + o
			var v := -1
			if eng.in_bounds(lp):
				v = eng.cell(lp)
				var mat := str(MapObjects.BRK.material_at(eng, lp))
				if v == EngineBase.WALL and mat != "tree" and MapObjects.BRK.MATS.get(mat, {}).get("struct", true):
					return "Buildings or rock stand in the way: the %s needs %d by %d squares of open land." % [str(d.name).to_lower(), int(p.w), int(p.h)]
				for ob in MapObjects.at(eng.s, lp):
					if MapObjects.is_door(ob) or MapObjects.kind(ob).get("npc", false) or MapObjects.is_storage(ob) or str(ob.get("k", "")) in ["build_site", "dug", "cache", "vehicle", "ship"]:
						return "%s is in the way." % MapObjects.name_of(ob)
			else:
				v = DetailPaint.base_at(st, DetailPaint.to_local(st, wc))
			if v in [EngineBase.WATER, EngineBase.PIT]:
				return "The %s needs dry, solid ground: there is water or a drop in the way." % str(d.name).to_lower()
			var t := Adventure.town_of(st, Adventure._chunk_of(Vector2(wc)))
			if t != Adventure.NO_TOWN:
				if not d.get("town", false):
					return "That's town land: a %s stands out in the wilds (a guildhall belongs in a town)." % str(d.name).to_lower()
				near_town = near_town or town == Adventure.NO_TOWN or t == town
	if d.get("town", false):
		var ok := near_town
		if not ok:
			# In or beside the town (within half a chunk of its land).
			for dy in [-10, 0, 10]:
				for dx in [-10, 0, 10]:
					var t2 := Adventure.town_of(st, Adventure._chunk_of(Vector2(r.get_center() + Vector2i(dx, dy))))
					if t2 != Adventure.NO_TOWN and (town.x == -99999 or t2 == town):
						ok = true
		if not ok:
			return "A guildhall stands in or beside the town whose leader chartered it."
	return ""


# ================================================================ putting it on the world (and the map, if it's here)

static func _root(eng: EngineBase) -> Dictionary:
	return DetailPaint.holder(_st(eng))

## Object `rec` (map-file form) at world cell wc: kept with the world, and placed on the map if it is here.
static func _put(eng: CombatEngine, h: Dictionary, wc: Vector2i, rec: Dictionary, nid := "") -> Dictionary:
	var st := _st(eng)
	DetailPaint.put_object(_root(eng), str(h.layer), DetailPaint.to_local(st, wc), rec)
	var p := _live(eng, h, wc)
	if p.x < 0:
		return {}
	for ob in MapObjects.at(eng.s, p).duplicate():
		MapObjects.list(eng.s).erase(ob)
	var o := MapObjects.from_map(rec, p)
	if nid != "":
		o.nid = nid
	var placed := MapObjects.place(eng, o)
	if str(rec.k) == "wall_section":
		MapObjects.BLD.set_wall_ground(eng.s, p, str(rec.get("mat", "stone")))
	return placed

## Clear the whole footprint: trees felled, the ground levelled, whatever lay about taken away.
static func _clear(eng: CombatEngine, h: Dictionary) -> void:
	var st := _st(eng)
	var root := _root(eng)
	var layer := str(h.layer)
	var r := rect(h)
	var qs: Array = []
	var lv := DetailPaint.layer_rec(root, layer, true)
	for y in r.size.y:
		for x in r.size.x:
			var wc := r.position + Vector2i(x, y)
			var q := DetailPaint.to_local(st, wc)
			var base := DetailPaint.base_at(st, q)
			if base == EngineBase.WALL:
				qs.append(q)
			lv.r[DetailPaint.key(q)] = 1
			var p := _live(eng, h, wc)
			if p.x >= 0:
				for ob in MapObjects.at(eng.s, p).duplicate():
					if not ob.get("built", false) or str(ob.get("k", "")) != "stash":
						MapObjects.list(eng.s).erase(ob)
				if eng.cell(p) == EngineBase.WALL:
					eng.set_cell(p, EngineBase.FLOOR)
	DetailPaint.paint_cells(root, st, layer, qs, EngineBase.FLOOR)
	DetailPaint._touch(root)
	if _here(eng, h):
		var lr := Rect2i(r.position - _origin(st), r.size)
		eng.s.props = eng.s.get("props", []).filter(func(pr): return not lr.has_point(Vector2i(int(pr.get("x", -999)), int(pr.get("y", -999)))))

static func _plan_of(h: Dictionary) -> Dictionary:
	if str(h.kind) == "instant" or info(h).get("claim", false):
		return {}
	return plan_facing(str(h.kind), str(h.get("side", "south")))

static func _wc(h: Dictionary, lp: Vector2i) -> Vector2i:
	return rect(h).position + lp

static func _foreman(eng: CombatEngine, h: Dictionary, title: String) -> void:
	var p := _plan_of(h)
	if p.is_empty():
		return
	var steward := title == "Steward"
	var rec := {"k": "hold_steward", "name": NameGen.first_name(_rng(h, "steward"), "human") if steward else "Foreman " + NameGen.first_name(_rng(h, "foreman"), "dwarf"),
		"title": title, "icon": "👑" if steward else "🔨", "fixnid": "hs:" + str(h.id),
		"greet": ("Welcome home. The %s is in good order." % str(info(h).noun).to_lower()) if steward else "The work goes on. Ask me how it stands."}
	_put(eng, h, _wc(h, p.steward), rec, "hs:" + str(h.id))

static func _rng(h: Dictionary, salt: String) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([str(h.get("id", "")), str(h.get("uid", "")), salt])
	return rng

## The walls (the gate left open).
static func _walls(eng: CombatEngine, h: Dictionary) -> void:
	var p := _plan_of(h)
	if p.is_empty() or str(p.wall) == "":
		return
	var team := "party"
	for lp in p.walls:
		_put(eng, h, _wc(h, lp), MapObjects.BRK.setup({"k": "wall_section", "built": true, "team": team, "under": EngineBase.FLOOR, "hold": str(h.id)}, str(p.wall)))

## The buildings and the gate.
static func _buildings(eng: CombatEngine, h: Dictionary) -> void:
	var p := _plan_of(h)
	if p.is_empty():
		return
	var st := _st(eng)
	var root := _root(eng)
	var ids: Array = h.get("blds", [])
	for b in p.blds:
		var r: Rect2i = b.r
		var wq := _wc(h, r.position)
		var sd := 1 + int(_rng(h, "b%d" % ids.size()).randi() % 1000000000)
		var id := DetailPaint.add_building(root, st, str(h.layer), DetailPaint.to_local(st, wq), str(b.k), str(b.st), str(b.size), str(b.side), sd)
		if id == "":
			continue
		ids.append(id)
		if _here(eng, h):
			var rec: Dictionary = DetailPaint.layer_rec(root, str(h.layer)).b[id].duplicate()
			rec.q = [wq.x - int(st.ox), wq.y - int(st.oy)]
			MapObjects.BLD.stamp_building(eng, rec)
	h.blds = ids
	if p.gate.x >= 0:
		var stone := str(p.wall) == "stone"
		_put(eng, h, _wc(h, p.gate), {"k": "iron_door" if stone else "door", "built": true, "team": "party", "dc": 20 if stone else 15, "name": "Gate", "hold": str(h.id)})

## Done: the steward, the storehouse and the staff.
static func _finish(eng: CombatEngine, h: Dictionary) -> void:
	var p := _plan_of(h)
	var now := int(eng.s.get("clock", 0))
	h.stage = 3
	h.built = maxi(1, now)
	h.done = maxf(float(h.get("done", 0.0)), float(h.get("need", 0.0)))
	if not p.is_empty():
		_foreman(eng, h, "Steward")
		var lp: Vector2i = p.store
		_put(eng, h, _wc(h, lp), {"k": "stash", "built": true, "team": "party", "name": "%s storehouse" % str(info(h).noun)})
	var fs := full_staff(h)
	h.skilled = fs[0]
	h.untrained = fs[1]
	# The builders' own crews hand over to the staff, paid from the first day on.
	h.staffed = int(info(h).upkeep) == 0 or int(h.get("cp", 0)) >= int(info(h).upkeep) * 100 or str(h.kind) in ["mighty", "instant"]
	h.pay_at = now + DAY

## Move the stronghold to stage n (and every stage before it not yet reached).
static func advance(eng: CombatEngine, h: Dictionary, n: int) -> Array:
	var lines: Array = []
	while int(h.get("stage", 0)) < n:
		var nx := int(h.stage) + 1
		match nx:
			1:
				_clear(eng, h)
				_foreman(eng, h, "Foreman")
			2:
				_walls(eng, h)
				if str(info(h).wall) != "":
					lines.append("[color=#d9c08a]🏗 The walls of %s stand.[/color]" % str(h.name))
			3:
				_buildings(eng, h)
				_finish(eng, h)
				var up := int(info(h).upkeep)
				lines.append("[color=#ffd166][b]🏰 %s is finished![/b]%s[/color]" % [str(h.name),
					(" Deposit coin with its steward and hire the staff (upkeep %d gp a day)." % up) if up > 0 and not h.get("staffed", false) else ""])
		h.stage = nx
	return lines

## Which stage `done` of `need` days has reached: 1 at the start, 2 at a third, 3 when done.
static func stage_for(done: float, need: float) -> int:
	if need <= 0.0 or done >= need - 0.0001:
		return 3
	if done >= need / 3.0:
		return 2
	return 1

# ================================================================ founding (Build › Found a Stronghold)

static func charter(c: Dictionary) -> String:
	var k := str(c.get("hold_charter", ""))
	return k if k in ORDER else ""

## The party characters on the map whose purses pay (the founder first).
static func payers(eng: EngineBase, c: Dictionary) -> Array:
	var out: Array = [c]
	for o in eng.all_combatants():
		if o != c and str(o.get("kind", "")) == "pc" and str(o.get("team", "")) == "party" and o.has("pos"):
			out.append(o)
	return out

static func party_wealth(eng: EngineBase, c: Dictionary) -> int:
	var t := 0
	for o in payers(eng, c):
		t += Inventory.wealth_cp(Inventory.coins(o))
	return t

static func pay_party(eng: EngineBase, c: Dictionary, cp: int) -> bool:
	if party_wealth(eng, c) < cp:
		return false
	var left := cp
	for o in payers(eng, c):
		var have := Inventory.wealth_cp(Inventory.coins(o))
		var take := mini(have, left)
		if take > 0:
			Inventory.pay(o, take)
			o.gear_dirty = true
			left -= take
		if left <= 0:
			break
	return true

## A new record (not placed yet).
static func make(eng: EngineBase, kind: String, nw: Vector2i, p: Dictionary, side: String, owner: Dictionary) -> Dictionary:
	var st := _st(eng)
	var hs := holds(st)
	var n := int(st.get("hold_n", 0)) + 1
	st.hold_n = n
	var hid := "h%d" % n
	var o := _origin(st)
	var d: Dictionary = KINDS[kind]
	var nm := str(d.name)
	if not owner.is_empty():
		nm = "%s's %s" % [str(owner.get("name", "")).get_slice(" ", 0), str(d.noun)]
	var h := {"id": hid, "uid": str(randi() % 1000000000), "kind": kind, "name": nm, "layer": DetailPaint.layer_of(st), "r": [nw.x + o.x, nw.y + o.y, int(p.w), int(p.h)],
		"side": side, "need": float(d.days), "done": 0.0, "stage": 0, "at": int(eng.s.get("clock", 0)), "built": 0, "cp": 0, "staffed": false,
		"skilled": 0, "untrained": 0, "pay_at": 0, "damage": 0, "repair_at": 0, "until": 0, "casts": 0, "by": str(owner.get("id", "")),
		"owner": str(owner.get("name", "")), "blds": [], "gate": []}
	var g: Vector2i = p.gate if p.gate.x >= 0 else Vector2i(-1, -1)
	if g.x >= 0:
		h.gate = [nw.x + o.x + g.x, nw.y + o.y + g.y]
	hs[hid] = h
	return h

## Found the chartered stronghold with its gate on local square `at` (picked next to c).
static func found(eng: CombatEngine, c: Dictionary, at: Vector2i) -> bool:
	var kind := charter(c)
	if kind == "":
		eng.log_line("[color=#888]Hire builders from a town's leader first.[/color]")
		return false
	if list(eng.s).size() >= MAX_HOLDS:
		eng.log_line("[color=#888]The party can't keep more strongholds than it has.[/color]")
		return false
	var lay := layout_from(kind, c.pos, at)
	var why := site_problem(eng, kind, lay.plan, lay.nw, _charter_town(c))
	if why != "":
		eng.log_line("[color=#888]%s[/color]" % why)
		return false
	var d: Dictionary = KINDS[kind]
	var cp := int(d.gp) * 100
	if not pay_party(eng, c, cp):
		eng.log_line("[color=#888]The builders want %s for a %s, paid up front: the party has %s.[/color]" % [Inventory.fmt_cp(cp), str(d.name).to_lower(), Inventory.fmt_cp(party_wealth(eng, c))])
		return false
	c.erase("hold_charter")
	c.erase("hold_town")
	var h := make(eng, kind, lay.nw, lay.plan, lay.side, c)
	advance(eng, h, 1)
	eng.log_line("[color=#ffd166]🏰 %s pays the builders %s and pegs out %s: %d by %d squares, its gate here. %d days of work, done faster while one of you is on the site (a day is a third of a day's work while you're away, DMG).[/color]" % [
		eng.nm(c), Inventory.fmt_cp(cp), str(h.name), int(lay.plan.w), int(lay.plan.h), int(d.days)])
	return true

static func _charter_town(c: Dictionary) -> Vector2i:
	var t = c.get("hold_town", null)
	if t is Array and (t as Array).size() == 2:
		return Vector2i(int(t[0]), int(t[1]))
	return Vector2i(-99999, -99999)

## A town's leader: hire a builders' guild for kind `kind` (TalkPanel, request "hold_hire").
static func hire_problem(eng: EngineBase, c: Dictionary, o: Dictionary, kind: String) -> String:
	if not on(eng.s):
		return "Strongholds are built in an Adventure world (with Changeable world on)."
	if str(o.get("role", "")) != "leader":
		return "Only a town's leader can charter a stronghold."
	if not kind in ORDER:
		return "Pick a kind of stronghold."
	if c.is_empty() or str(c.get("kind", "")) != "pc":
		return "Pick one of your characters first."
	if list(eng.s).size() >= MAX_HOLDS:
		return "The party can't keep more strongholds than it has."
	return ""

static func hire(eng: EngineBase, c: Dictionary, o: Dictionary, kind: String) -> String:
	var why := hire_problem(eng, c, o, kind)
	if why != "":
		return why
	c.hold_charter = kind
	var t := Quests._town_of_npc(o)
	c.hold_town = [t.x, t.y]
	var d: Dictionary = KINDS[kind]
	eng.log_line("[color=#ffd166]📜 %s puts %s in touch with a builders' guild: a %s, %s and %d days of work (upkeep %d gp a day once it stands). Pick its place: ⛏ Build › Found a Stronghold.[/color]" % [
		Quests.npc_name(o), eng.nm(c), str(d.name).to_lower(), Inventory.fmt_cp(int(d.gp) * 100), int(d.days), int(d.upkeep)])
	return ""

# ================================================================ claiming a building of the party's own (poll)

## The enclosure round square p (local): {"inside": [squares], "edge": [wall squares], "doors": [door squares]}, or {}
## when the way runs off (not enclosed, or more than 200 squares).
static func enclosure(eng: EngineBase, p: Vector2i) -> Dictionary:
	if not eng.in_bounds(p) or eng.cell(p) == EngineBase.WALL:
		return {}
	var seen := {p: true}
	var todo: Array = [p]
	var inside: Array = []
	var edge := {}
	var doors := {}
	while not todo.is_empty():
		var q: Vector2i = todo.pop_back()
		inside.append(q)
		if inside.size() > 200:
			return {}
		for dd in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = q + dd
			if seen.has(n):
				continue
			seen[n] = true
			if not eng.in_bounds(n):
				return {}
			var dr := MapObjects.door_at(eng.s, n)
			if not dr.is_empty():
				doors[n] = true
				edge[n] = true
				continue
			if eng.cell(n) == EngineBase.WALL:
				edge[n] = true
				continue
			todo.append(n)
	return {"inside": inside, "edge": edge.keys(), "doors": doors.keys()}

## The smallest rect holding every square of `pts`.
static func bounds(pts: Array) -> Rect2i:
	var lo: Vector2i = pts[0]
	var hi: Vector2i = pts[0]
	for q in pts:
		lo = Vector2i(mini(lo.x, q.x), mini(lo.y, q.y))
		hi = Vector2i(maxi(hi.x, q.x), maxi(hi.y, q.y))
	return Rect2i(lo, hi - lo + Vector2i.ONE)

static func claim_problem(eng: EngineBase, c: Dictionary) -> String:
	if not on(eng.s):
		return "Strongholds are kept in an Adventure world (with Changeable world on)."
	var e := enclosure(eng, c.pos)
	if e.is_empty() or e.doors.is_empty():
		return "Stand inside a building with walls all round and a door."
	if MapObjects.BRK.town_at(eng, c.pos) != Adventure.NO_TOWN:
		return "That's town land: a stronghold of your own stands out in the wilds."
	for h in list(eng.s):
		var lr := Rect2i(rect(h).position - _origin(_st(eng)), rect(h).size)
		if _here(eng, h) and lr.has_point(c.pos):
			return "%s is already the party's." % str(h.name)
	for q in e.inside:
		for ob in MapObjects.at(eng.s, q):
			if MapObjects.kind(ob).get("npc", false):
				return "Someone lives here already."
	if list(eng.s).size() >= MAX_HOLDS:
		return "The party can't keep more strongholds than it has."
	return ""

static func claim(eng: CombatEngine, c: Dictionary) -> bool:
	var why := claim_problem(eng, c)
	if why != "":
		eng.log_line("[color=#888]%s[/color]" % why)
		return false
	var e := enclosure(eng, c.pos)
	var stone := 0
	for q in e.edge:
		if MapObjects.BRK.material_at(eng, q) in ["stone", "iron", "conjured"]:
			stone += 1
	var box := bounds(e.edge + [c.pos])
	var kind := "fortified" if stone >= 16 else "lodge"
	var p := {"w": box.size.x, "h": box.size.y, "gate": Vector2i(-1, -1)}
	var h := make(eng, kind, box.position, p, "south", c)
	var dq: Vector2i = e.doors[0]
	h.gate = [dq.x + _origin(_st(eng)).x, dq.y + _origin(_st(eng)).y]
	h.stage = 3
	h.need = 0.0
	h.built = maxi(1, int(eng.s.get("clock", 0)))
	h.skilled = 0
	h.untrained = 0
	h.staffed = false
	h.pay_at = int(eng.s.get("clock", 0)) + DAY
	# A steward of its own, by the door inside.
	var spot := Vector2i(-1, -1)
	for q in e.inside:
		if MapObjects.at(eng.s, q).is_empty() and eng.creature_at(q).is_empty() and eng.cell(q) == EngineBase.FLOOR:
			if spot.x < 0 or eng.cheb(q, dq) < eng.cheb(spot, dq):
				spot = q
	# (No room inside, as in a one-room hut: by the door outside.)
	if spot.x < 0:
		for rr in range(1, 4):
			for dy in range(-rr, rr + 1):
				for dx in range(-rr, rr + 1):
					var q2: Vector2i = dq + Vector2i(dx, dy)
					if spot.x < 0 and maxi(absi(dx), absi(dy)) == rr and not q2 in e.inside and not q2 in e.edge and eng.in_bounds(q2) and eng.cell(q2) in [EngineBase.FLOOR, EngineBase.DIFFICULT] \
							and MapObjects.at(eng.s, q2).is_empty() and eng.creature_at(q2).is_empty():
						spot = q2
	if spot.x >= 0:
		var rec := {"k": "hold_steward", "name": NameGen.first_name(_rng(h, "steward"), "human"), "title": "Steward", "icon": "👑", "fixnid": "hs:" + str(h.id),
			"greet": "Yours, and kept in good order."}
		_put(eng, h, spot + _origin(_st(eng)), rec, "hs:" + str(h.id))
	eng.log_line("[color=#ffd166]🏰 %s claims the building as %s: a %s (upkeep %d gp a day: %d skilled hireling%s once hired through the steward).[/color]" % [
		eng.nm(c), str(h.name), str(info(h).name).to_lower(), int(info(h).upkeep), int(info(h).skilled), "" if int(info(h).skilled) == 1 else "s"])
	return true

# ================================================================ the days passing (Session._adventure_tick)

## The party is on the site of hold h (a character within ON_SITE squares of it, on its layer).
static func on_site(eng: EngineBase, h: Dictionary, reach := ON_SITE) -> bool:
	if not _here(eng, h):
		return false
	var lr := Rect2i(rect(h).position - _origin(_st(eng)), rect(h).size).grow(reach)
	for c in eng.all_combatants():
		if str(c.get("kind", "")) == "pc" and str(c.get("team", "")) == "party" and c.has("pos") and lr.has_point(c.pos):
			return true
	return false

static func tick(eng: CombatEngine) -> Array:
	var lines: Array = []
	var s: Dictionary = eng.s
	if not Adventure.on(s):
		return lines
	var now := int(s.get("clock", 0))
	if not s.get("in_combat", false):
		lines.append_array(after_fight(eng))
	for h in list(s).duplicate():
		var dt := now - int(h.get("at", now))
		if dt <= 0:
			h.at = now
			continue
		h.at = now
		if not finished(h):
			var rate := 1.0 if on_site(eng, h) else AWAY_RATE
			h.done = float(h.done) + float(dt) / DAY * rate
			var want := stage_for(float(h.done), float(h.need))
			if want > int(h.stage):
				lines.append_array(advance(eng, h, want))
			continue
		if str(h.kind) == "mighty" and int(h.get("until", 0)) > 0 and now >= int(h.until):
			lines.append("[color=#c9b8ff]✨ The mighty fortress fades: %s is gone.[/color]" % str(h.name))
			unbuild(eng, h)
			continue
		if int(h.get("repair_at", 0)) > 0 and now >= int(h.repair_at):
			h.damage = 0
			h.repair_at = 0
			lines.append("[color=#d9c08a]🔨 The masons are done: %s is whole again.[/color]" % str(h.name))
		var up := int(info(h).upkeep) * 100
		if up <= 0 or not h.get("staffed", false):
			h.pay_at = maxi(int(h.get("pay_at", 0)), now)
			continue
		var n := 0
		while now >= int(h.pay_at) and n < 4000:
			n += 1
			if int(h.cp) >= up:
				h.cp = int(h.cp) - up
				h.pay_at = int(h.pay_at) + DAY
			else:
				h.staffed = false
				lines.append("[color=#ff9c8f]💸 The treasury of %s can't meet the day's upkeep (%d gp): its staff pack up and leave. Hire them again through the steward.[/color]" % [str(h.name), up / 100])
				break
	return lines

## The garrison goes back to its posts after a fight: guards who fell are lost to the staff.
static func after_fight(eng: CombatEngine) -> Array:
	var lines: Array = []
	var lost := {}
	for c in eng.all_combatants().duplicate():
		var hid := str(c.get("hold_guard", ""))
		if hid == "":
			continue
		if not eng.alive(c) or int(c.get("hp", 0)) <= 0 or c.get("dead", false):
			lost[hid] = int(lost.get(hid, 0)) + 1
		eng.s.combatants.erase(c.id)
		eng.s.order.erase(c.id)
	for hid in lost:
		var h := by_id(eng.s, hid)
		if not h.is_empty():
			h.skilled = maxi(0, int(h.skilled) - int(lost[hid]))
			lines.append("[color=#ff9c8f]%d of the garrison of %s fell. The steward can hire replacements.[/color]" % [int(lost[hid]), str(h.name)])
	return lines

## Take everything of hold h off the world and the map (Mighty Fortress ending).
static func unbuild(eng: CombatEngine, h: Dictionary) -> void:
	var st := _st(eng)
	var root := _root(eng)
	var lv := DetailPaint.layer_rec(root, str(h.layer), true)
	var r := rect(h)
	for id in h.get("blds", []):
		lv.b.erase(str(id))
	for y in r.size.y:
		for x in r.size.x:
			var wc := r.position + Vector2i(x, y)
			var k := DetailPaint.key(DetailPaint.to_local(st, wc))
			lv.o.erase(k)
			lv.c.erase(k)
			lv.r.erase(k)
	DetailPaint._touch(root)
	if _here(eng, h):
		# The ground on the map goes back to what the world has there now (the generated land, other edits kept).
		var o := _origin(st)
		var lr := Rect2i(r.position - o, r.size)
		var props: Array = eng.s.get("props", []).filter(func(pr): return not lr.has_point(Vector2i(int(pr.get("x", -999)), int(pr.get("y", -999)))))
		var g: PackedByteArray = eng.s.get("ground", PackedByteArray())
		var C := DetailPaint.CHUNK
		var c0 := Vector2i(floori(float(r.position.x) / C), floori(float(r.position.y) / C))
		var c1 := Vector2i(floori(float(r.end.x - 1) / C), floori(float(r.end.y - 1) / C))
		for cy in range(c0.y, c1.y + 1):
			for cx in range(c0.x, c1.x + 1):
				var res := MapStream.chunk(st, cx, cy)
				for yy in C:
					for xx in C:
						var wc2 := Vector2i(cx * C + xx, cy * C + yy)
						var p := wc2 - o
						if not r.has_point(wc2) or not eng.in_bounds(p):
							continue
						for ob in MapObjects.at(eng.s, p).duplicate():
							MapObjects.list(eng.s).erase(ob)
						eng.set_cell(p, int(res.cells[yy * C + xx]))
						if g.size() == int(eng.s.w) * int(eng.s.h) and (res.get("ground", PackedByteArray()) as PackedByteArray).size() == C * C:
							g[p.y * int(eng.s.w) + p.x] = int(res.ground[yy * C + xx])
				for pr in res.get("props", []):
					var pw := Vector2i(cx * C + int(pr.x), cy * C + int(pr.y))
					if r.has_point(pw) and eng.in_bounds(pw - o):
						var np: Dictionary = pr.duplicate()
						np.x = pw.x - o.x
						np.y = pw.y - o.y
						props.append(np)
		eng.s.ground = g
		eng.s.props = props
	holds(st).erase(str(h.id))

# ================================================================ a home: rests, storage, wagons

## Hold h is a safe home now: finished, undamaged, and kept by its staff (or needing none).
static func safe(h: Dictionary) -> bool:
	if not finished(h) or int(h.get("damage", 0)) > 0:
		return false
	return h.get("staffed", false) or int(info(h).skilled) + int(info(h).untrained) == 0 or str(h.kind) in ["mighty", "instant"]

## The hold whose walls hold local square p (on this layer), or {}.
static func hold_at(eng: EngineBase, p: Vector2i) -> Dictionary:
	var st := _st(eng)
	if st.is_empty():
		return {}
	var wc := p + _origin(st)
	for h in list(eng.s):
		if _here(eng, h) and rect(h).has_point(wc):
			return h
	return {}

## The safe stronghold the party is in (a character inside its walls), or {}.
static func party_home(eng: EngineBase) -> Dictionary:
	for c in eng.all_combatants():
		if str(c.get("kind", "")) == "pc" and str(c.get("team", "")) == "party" and c.has("pos"):
			var h := hold_at(eng, c.pos)
			if not h.is_empty() and safe(h):
				return h
	return {}

## Wagons and animals inside a safe stronghold's walls are guarded (Hauling thieves stay away).
static func guarded(eng: EngineBase, p: Vector2i) -> bool:
	var h := hold_at(eng, p)
	return not h.is_empty() and safe(h)

# ================================================================ raids (poll: a stronghold counts as a town)

## At a raid's warning: the target is the party or one of its finished strongholds, evenly. Sets ev.hold (and the
## band and the warning) for a stronghold.
static func raid_aim(eng: EngineBase, ev: Dictionary, rng: RandomNumberGenerator) -> void:
	var cands: Array = list(eng.s).filter(func(h): return finished(h) and not str(h.kind) in ["instant", "mighty"])
	if cands.is_empty():
		return
	var i := rng.randi() % (cands.size() + 1)
	if i == 0:
		return
	var h: Dictionary = cands[i - 1]
	if party_near(eng, h):
		return   # the party is there: it is the party's raid, at the gate
	ev.hold = str(h.id)
	var st := _st(eng)
	if _here(eng, h):
		var where := Adventure.chunk_habitat(st, Adventure._chunk_of(Vector2(rect(h).get_center())))
		var opts := GameCalendar.raid_options(where, GameCalendar.party_of(eng))
		if not opts.is_empty():
			var r: Dictionary = opts[rng.randi() % opts.size()]
			ev.theme = str(r.id)
			ev.name = str(r.name)
			ev.land = where
	ev.warn = "A rider from %s brings word: %s are gathering to strike at it." % [str(h.name), str(ev.get("name", "raiders")).to_lower()]
	ev.arrive = "%s attack %s!" % [str(ev.get("name", "Raiders")), str(h.name)]

## The party is at hold h for a raid there (within RAID_NEAR squares of its walls).
static func party_near(eng: EngineBase, h: Dictionary) -> bool:
	return on_site(eng, h, RAID_NEAR)

## How strong the garrison stands: its fighters, its walls (stone x2, wood x1.5) and the party's renown (level).
static func defence(eng: EngineBase, h: Dictionary) -> float:
	var lvl := GameCalendar.party_level(eng)
	var men := 0
	if h.get("staffed", false):
		men = int(h.skilled) * 25 + int(h.untrained) * 5
	var mult: float = {"stone": 2.0, "wood": 1.5, "palisade": 1.5}.get(str(info(h).wall), 1.0)
	if str(info(h).wall) == "" and str(h.kind) == "fortified":
		mult = 2.0
	if int(h.get("damage", 0)) > 0:
		mult *= 0.5
	# Armory chat 29: the party's own siege engines inside the walls help hold them.
	return (float(men + 200 * lvl) + MapObjects.SIEGE.hold_defence(eng, h)) * mult

## A raid on hold h with the party away: the garrison holds, or the raiders break in. Returns log lines.
static func raid_away(eng: EngineBase, h: Dictionary, picks: Array, rng: RandomNumberGenerator) -> Array:
	var lines: Array = []
	var strength := 0
	for pk in picks:
		strength += EncounterBuilder.monster_xp(Data.monster(str(pk.mid))) * int(pk.count)
	strength = maxi(strength, 100)
	var dfc := defence(eng, h)
	var chance := clampf(dfc / (dfc + float(strength)), 0.1, 0.95)
	var held := rng.randf() < chance
	h.last_raid = {"at": int(eng.s.get("clock", 0)), "held": held, "chance": int(round(chance * 100))}
	if held:
		var hurt := rng.randi_range(0, int(h.skilled) / 10) if h.get("staffed", false) else 0
		h.skilled = maxi(0, int(h.skilled) - hurt)
		lines.append("[color=#ffd166][b]⚔ Word from %s:[/b] raiders came for it and the garrison drove them off (%s).[/color]" % [str(h.name),
			"no one lost" if hurt == 0 else "%d of the garrison fell" % hurt])
	else:
		var stolen := int(int(h.cp) * rng.randf_range(0.25, 0.5))
		h.cp = int(h.cp) - stolen
		var dmg := maxi(5000, int(info(h).gp) * 100 / 50)
		h.damage = int(h.get("damage", 0)) + dmg
		var lost := rng.randi_range(1, maxi(1, int(h.skilled) / 4)) if int(h.skilled) > 0 else 0
		h.skilled = maxi(0, int(h.skilled) - lost)
		lines.append("[color=#ff9c8f][b]🔥 Word from %s:[/b] raiders broke in. They carried off %s from the treasury%s and left %s of damage: no safe rest there until the steward has it repaired.[/color]" % [
			str(h.name), Inventory.fmt_cp(stolen), "" if lost == 0 else ", %d of the garrison fell" % lost, Inventory.fmt_cp(dmg)])
	return lines

## Local squares round hold h's gate outside its walls for raiders to come from (centre), and inside for the guards.
static func gate_out(eng: EngineBase, h: Dictionary) -> Vector2i:
	var st := _st(eng)
	var r := rect(h)
	var c := r.get_center()
	var g: Vector2i = Vector2i(int(h.gate[0]), int(h.gate[1])) if (h.get("gate", []) as Array).size() == 2 else Vector2i(c.x, r.end.y)
	var out := g + (g - c).sign() * 10
	return out - _origin(st)

## The garrison turns out: up to MUSTER guards (MM) inside the walls, fighting beside the party. Returns their ids.
static func muster(eng: CombatEngine, h: Dictionary) -> Array:
	var ids: Array = []
	if not h.get("staffed", false) or Data.monster("guard").is_empty():
		return ids
	var n := mini(MUSTER, int(h.skilled))
	var st := _st(eng)
	var r := rect(h)
	var lr := Rect2i(r.position - _origin(st), r.size)
	var g := Vector2i(int(h.gate[0]), int(h.gate[1])) - _origin(st) if (h.get("gate", []) as Array).size() == 2 else lr.get_center()
	var spots: Array = []
	for y in range(lr.position.y + 1, lr.end.y - 1):
		for x in range(lr.position.x + 1, lr.end.x - 1):
			var p := Vector2i(x, y)
			if eng.in_bounds(p) and eng.cell(p) == EngineBase.FLOOR and eng.creature_at(p).is_empty() and MapObjects.at(eng.s, p).is_empty():
				spots.append(p)
	spots.sort_custom(func(a, b): return eng.cheb(a, g) < eng.cheb(b, g))
	for i in mini(n, spots.size()):
		var gd: Dictionary = CombatantFactory.from_monster(eng.new_id("m"), "guard")
		gd.pos = spots[i]
		gd.team = "party"
		gd.ai = true
		gd.hold_guard = str(h.id)
		gd.name = "%s guard %d" % [str(info(h).noun), i + 1]
		eng.s.combatants[gd.id] = gd
		ids.append(str(gd.id))
	return ids

# ================================================================ the steward (TalkPanel "Here", request site_use)

static func hold_of_npc(s: Dictionary, o: Dictionary) -> Dictionary:
	var nid := str(o.get("nid", ""))
	if str(o.get("k", "")) != "hold_steward" or not nid.begins_with("hs:"):
		return {}
	return by_id(s, nid.substr(3))

static func status(s: Dictionary, h: Dictionary) -> String:
	var d := info(h)
	var bits: Array = []
	bits.append("%s, a %s." % [str(h.name), str(d.name).to_lower()])
	if not finished(h):
		bits.append("Under construction: %d of %d days of work done (%s)." % [int(floor(float(h.done))), int(ceil(float(h.need))),
			"the site cleared" if int(h.stage) <= 1 else "the walls stand"])
		return " ".join(bits)
	bits.append("Treasury: %s." % Inventory.fmt_cp(int(h.cp)))
	if int(d.upkeep) > 0:
		var fs := full_staff(h)
		if h.get("staffed", false):
			bits.append("Upkeep %d gp a day: %d of %d skilled and %d untrained hirelings at their posts." % [int(d.upkeep), int(h.skilled), int(fs[0]), int(h.untrained)])
			var days := int(h.cp) / (int(d.upkeep) * 100)
			bits.append("Paid up for %d more day%s." % [days, "" if days == 1 else "s"])
		else:
			bits.append("No staff (upkeep %d gp a day once hired)." % int(d.upkeep))
	if str(h.kind) == "mighty" and int(h.get("until", 0)) > 0:
		bits.append("The magic holds until %s (%d of %d castings to make it permanent)." % [GameCalendar.clock_text(int(h.until) + int(GameCalendar.cal_of(s).get("offset", 0))),
			int(h.casts), MIGHTY_CASTS])
	if int(h.get("damage", 0)) > 0:
		bits.append("Damaged by raiders (%s to repair)%s." % [Inventory.fmt_cp(int(h.damage)), ": the masons are at work" if int(h.get("repair_at", 0)) > 0 else ""])
	elif safe(h):
		bits.append("A safe place to rest.")
	return " ".join(bits)

## What the steward offers: [{"id", "label", "why", "tip"}].
static func actions(eng: EngineBase, c: Dictionary, o: Dictionary) -> Array:
	var h := hold_of_npc(eng.s, o)
	if h.is_empty():
		return []
	var out: Array = []
	var base := "" if not c.is_empty() else "Pick one of your characters first."
	if base == "" and eng.s.get("in_combat", false):
		base = "Not in the middle of a fight."
	out.append({"id": "status", "label": "How do things stand?", "why": base, "tip": status(eng.s, h)})
	if not finished(h):
		return out
	var purse := Inventory.wealth_cp(Inventory.coins(c)) if not c.is_empty() else 0
	for amt in [100, 1000]:
		out.append({"id": "dep%d" % amt, "label": "Deposit %s gp" % Inventory._thousands(amt), "why": base if base != "" else ("" if purse >= amt * 100 else "Not enough coin."),
			"tip": "Into the treasury, for upkeep and repairs."})
	out.append({"id": "depall", "label": "Deposit all your coins", "why": base if base != "" else ("" if purse > 0 else "No coin to deposit."), "tip": "Every coin %s carries goes into the treasury." % str(c.get("name", "you"))})
	out.append({"id": "wd100", "label": "Withdraw 100 gp", "why": base if base != "" else ("" if int(h.cp) >= 10000 else "The treasury holds less."), "tip": "From the treasury."})
	out.append({"id": "wdall", "label": "Withdraw everything", "why": base if base != "" else ("" if int(h.cp) > 0 else "The treasury is empty."), "tip": "The whole treasury."})
	var d := info(h)
	if int(d.upkeep) > 0:
		var fs := full_staff(h)
		if not h.get("staffed", false) or int(h.skilled) < int(fs[0]) or int(h.untrained) < int(fs[1]):
			var w := base
			if w == "" and int(h.cp) < int(d.upkeep) * 100:
				w = "The treasury needs a day's upkeep (%d gp) first." % int(d.upkeep)
			out.append({"id": "hire", "label": "Hire the staff (%d skilled, %d untrained)" % [int(fs[0]), int(fs[1])], "why": w,
				"tip": "Upkeep %d gp a day from the treasury, from tomorrow (DMG maintenance)." % int(d.upkeep)})
		elif h.get("staffed", false):
			out.append({"id": "dismiss", "label": "Let the staff go", "why": base, "tip": "No upkeep, but no garrison and no safe rest."})
	if int(h.get("damage", 0)) > 0 and int(h.get("repair_at", 0)) == 0:
		var rw := base
		if rw == "" and int(h.cp) + purse < int(h.damage):
			rw = "Repairs cost %s (treasury first, then your purse)." % Inventory.fmt_cp(int(h.damage))
		out.append({"id": "repair", "label": "Repair the damage (%s, %d days)" % [Inventory.fmt_cp(int(h.damage)), repair_days(h)], "why": rw,
			"tip": "Masons mend the breach. Until they are done the stronghold isn't safe to rest in."})
	if d.get("business", false):
		var bw := base
		if bw == "" and not h.get("staffed", false):
			bw = "Hire the staff first."
		out.append({"id": "business", "label": "Run the business (%d days)" % BUSINESS_DAYS, "why": bw,
			"tip": "Downtime (DMG Running a Business): d100 + the days decides whether it covers its upkeep, and any profit, paid into the treasury. A raid due cuts it short."})
	return out

static func repair_days(h: Dictionary) -> int:
	return clampi(int(ceil(float(h.get("damage", 0)) / 5000.0)), 1, 60)

## Do steward act `act` for c. "" when done, else why not.
static func use(eng: CombatEngine, c: Dictionary, o: Dictionary, act: String) -> String:
	var h := hold_of_npc(eng.s, o)
	if h.is_empty():
		return "That can't be done here."
	var hit := {}
	for a in actions(eng, c, o):
		if str(a.id) == act:
			hit = a
	if hit.is_empty():
		return "That can't be done here."
	if str(hit.why) != "":
		return str(hit.why)
	var d := info(h)
	match act:
		"status":
			eng.log_line("[color=#d9c08a]📜 %s[/color]" % status(eng.s, h))
		"dep100", "dep1000", "depall":
			var cp := Inventory.wealth_cp(Inventory.coins(c)) if act == "depall" else int(act.substr(3)) * 100
			Inventory.pay(c, cp)
			c.gear_dirty = true
			h.cp = int(h.cp) + cp
			eng.log_line("[color=#ffd166]%s puts %s into the treasury of %s (now %s).[/color]" % [eng.nm(c), Inventory.fmt_cp(cp), str(h.name), Inventory.fmt_cp(int(h.cp))])
		"wd100", "wdall":
			var cp2 := int(h.cp) if act == "wdall" else 10000
			h.cp = int(h.cp) - cp2
			Inventory.give_cp(c, cp2)
			c.gear_dirty = true
			eng.log_line("[color=#ffd166]%s takes %s from the treasury of %s (%s left).[/color]" % [eng.nm(c), Inventory.fmt_cp(cp2), str(h.name), Inventory.fmt_cp(int(h.cp))])
		"hire":
			var fs := full_staff(h)
			h.skilled = fs[0]
			h.untrained = fs[1]
			if not h.get("staffed", false):
				h.pay_at = int(eng.s.get("clock", 0)) + DAY
			h.staffed = true
			eng.log_line("[color=#ffd166]The steward hires %d skilled and %d untrained hirelings for %s (upkeep %d gp a day).[/color]" % [int(fs[0]), int(fs[1]), str(h.name), int(d.upkeep)])
		"dismiss":
			h.staffed = false
			eng.log_line("The staff of %s are paid off and go home." % str(h.name))
		"repair":
			var cost := int(h.damage)
			var from_t := mini(cost, int(h.cp))
			h.cp = int(h.cp) - from_t
			if cost - from_t > 0:
				Inventory.pay(c, cost - from_t)
				c.gear_dirty = true
			h.repair_at = int(eng.s.get("clock", 0)) + repair_days(h) * DAY
			eng.log_line("[color=#d9c08a]🔨 Masons start on %s: %s, done in %d days.[/color]" % [str(h.name), Inventory.fmt_cp(cost), repair_days(h)])
		"business":
			run_business(eng, c, h)
	return ""

## DMG Running a Business: BUSINESS_DAYS days of downtime, then d100 + days.
static func run_business(eng: CombatEngine, c: Dictionary, h: Dictionary, roll := -1) -> Dictionary:
	var span := BUSINESS_DAYS * DAY
	var cut := GameCalendar.due_within(eng.s, span)
	var ran := span if cut < 0 else cut
	eng.pass_time(ran)
	tick(eng)   # the days' upkeep is paid first
	var days := mini(30, ran / DAY)
	if days <= 0:
		eng.log_line("[color=#ff9c8f]The business barely opens before something comes.[/color]")
		return {}
	var r := (roll if roll > 0 else Dice.d(100)) + days
	var up := int(info(h).upkeep) * 100 * days
	var row: Array = BUSINESS[BUSINESS.size() - 1]
	for e in BUSINESS:
		if r <= int(e[0]):
			row = e
			break
	var back := int(round(up * float(row[1])))
	var profit := 0
	if str(row[2]) != "":
		profit = int(Dice.roll(str(row[2])).total) * 5 * 100
	h.cp = maxi(0, int(h.cp) + back + profit)
	var what := ""
	if float(row[1]) < 0.0:
		what = "a bad stretch: it costs half its upkeep again (%s)" % Inventory.fmt_cp(-back)
	elif float(row[1]) == 0.0:
		what = "it doesn't cover its upkeep"
	elif float(row[1]) < 1.0:
		what = "it covers half its upkeep (%s back)" % Inventory.fmt_cp(back)
	else:
		what = "it covers its upkeep (%s back)%s" % [Inventory.fmt_cp(back), (" and makes %s" % Inventory.fmt_cp(profit)) if profit > 0 else ""]
	eng.log_line("[color=#ffd166]📒 %s runs %s for %d days (d100 + days = %d): %s. Treasury %s.[/color]" % [eng.nm(c), str(h.name), days, r, what, Inventory.fmt_cp(int(h.cp))])
	return {"roll": r, "back": back, "profit": profit, "days": days}

# ================================================================ magic: Mighty Fortress, the Instant Fortress

## Mighty Fortress (XGtE, 8th level): a 120-ft fortress centred on local square `at`, at once, for 7 days; cast on the
## same fortress again before it fades, it holds 7 days more; the 52nd casting makes it permanent.
## Why Mighty Fortress can't rise at `at` ("" = it can); checked before the slot and the 500 gp are spent.
static func mighty_problem(eng: CombatEngine, at: Vector2i) -> String:
	if not on(eng.s):
		return "The fortress needs an Adventure world to stand in (with Changeable world on)."
	var old := hold_at(eng, at)
	if not old.is_empty():
		return "" if str(old.kind) == "mighty" else "%s already stands there." % str(old.name)
	var p := plan("mighty")
	var nw := at - Vector2i(int(p.w) / 2, int(p.h) / 2)
	var why := site_problem(eng, "mighty", p, nw)
	if why != "":
		return why
	for y in int(p.h):
		for x in int(p.w):
			var q := nw + Vector2i(x, y)
			if eng.in_bounds(q) and not eng.creature_at(q).is_empty():
				return "Creatures stand where the fortress would rise."
	return ""

static func cast_mighty(eng: CombatEngine, c: Dictionary, at: Vector2i) -> bool:
	if not on(eng.s):
		eng.log_line("[color=#888]The fortress needs an Adventure world to stand in (with Changeable world on).[/color]")
		return false
	var now := int(eng.s.get("clock", 0))
	var old := hold_at(eng, at)
	if not old.is_empty() and str(old.kind) == "mighty":
		if int(old.until) == 0:
			eng.log_line("The fortress already stands for good.")
			return true
		old.casts = int(old.casts) + 1
		if int(old.casts) >= MIGHTY_CASTS:
			old.until = 0
			eng.log_line("[color=#ffd166][b]✨ %s stands for good![/b] A year of castings has made it permanent.[/color]" % str(old.name))
		else:
			old.until = now + MIGHTY_DAYS * DAY
			eng.log_line("[color=#c9b8ff]✨ %s renews the fortress for 7 more days (%d of %d castings).[/color]" % [eng.nm(c), int(old.casts), MIGHTY_CASTS])
		return true
	var p := plan("mighty")
	var nw := at - Vector2i(int(p.w) / 2, int(p.h) / 2)
	var why := mighty_problem(eng, at)
	if why != "":
		eng.log_line("[color=#888]%s[/color]" % why)
		return false
	var h := make(eng, "mighty", nw, p, "south", c)
	h.name = "%s's fortress" % eng.nm(c).get_slice(" ", 0)
	h.need = 0.0
	h.casts = 1
	h.until = now + MIGHTY_DAYS * DAY
	advance(eng, h, 3)
	eng.log_line("[color=#c9b8ff]✨ %s speaks the last word: the ground groans and a fortress of stone rises, 120 feet on a side, with four towers and a keep. A hundred invisible servants wait on its guests. It lasts 7 days.[/color]" % eng.nm(c))
	return true

## An Instant Fortress raised (armory chat 12): a stronghold while it stands.
static func instant_raised(eng: CombatEngine, c: Dictionary, uid: String, cells: Array, door: Vector2i) -> void:
	var st := _st(eng)
	if st.is_empty() or not Adventure.on(eng.s):
		return
	var box := bounds(cells)
	var p := {"w": box.size.x, "h": box.size.y, "gate": Vector2i(-1, -1)}
	var h := make(eng, "instant", box.position, p, "south", c)
	h.name = "Instant fortress"
	h.uid = uid
	h.stage = 3
	h.built = maxi(1, int(eng.s.get("clock", 0)))
	h.staffed = true
	h.gate = [door.x + _origin(st).x, door.y + _origin(st).y]

static func instant_folded(eng: CombatEngine, uid: String) -> void:
	var st := _st(eng)
	for h in list(eng.s).duplicate():
		if str(h.kind) == "instant" and str(h.get("uid", "")) == uid:
			holds(st).erase(str(h.id))

# ================================================================ the 🌍 Map and the road

## The party's strongholds on this layer, for the world map: [{"name", "x", "y", "done", "kind"}].
static func atlas(st: Dictionary) -> Array:
	var out: Array = []
	if not st.get("holds", null) is Dictionary:
		return out
	for h in st.holds.values():
		if str(h.get("layer", "surface")) != DetailPaint.layer_of(st) or str(h.kind) == "instant":
			continue
		var c := rect(h).get_center()
		out.append({"name": str(h.name), "x": c.x, "y": c.y, "done": finished(h), "kind": str(h.kind)})
	return out

## Strongholds the party can travel to from a town by road and track (its finished holds on this layer, not the one
## it is at): [{"key": "hold:<id>", "name", "dist", "hours", "at": world cell}].
static func travel_options(eng: EngineBase) -> Array:
	var out: Array = []
	var st := _st(eng)
	if st.is_empty():
		return out
	var lead := Vector2(-1, -1)
	for c in eng.all_combatants():
		if str(c.get("kind", "")) == "pc" and str(c.get("team", "")) == "party" and c.has("pos"):
			lead = Vector2(c.pos + _origin(st))
			break
	if lead.x < -0.5 and lead.y < -0.5:
		return out
	for h in list(eng.s):
		if not _here(eng, h) or not finished(h) or str(h.kind) == "instant" or on_site(eng, h, 0):
			continue
		var g := rect(h).get_center()
		if (h.get("gate", []) as Array).size() == 2:
			g = Vector2i(int(h.gate[0]), int(h.gate[1]))
		var dist := lead.distance_to(Vector2(g))
		out.append({"key": "hold:" + str(h.id), "name": str(h.name), "dist": dist, "hours": Adventure.travel_hours(dist), "at": g})
	out.sort_custom(func(a, b): return float(a.dist) < float(b.dist))
	return out

## Where the party arrives at hold h: a square just outside its gate (world cell).
static func arrival(h: Dictionary) -> Vector2i:
	var r := rect(h)
	var c := r.get_center()
	if (h.get("gate", []) as Array).size() == 2:
		var g := Vector2i(int(h.gate[0]), int(h.gate[1]))
		return g + (g - c).sign() * 2
	return Vector2i(c.x, r.end.y + 1)
