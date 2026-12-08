extends RefCounted
## Building III (armory chat 27): structures. Walls, doors, windows, floors, roofs, stairs, ladders, barricades,
## bridge spans, lean-tos, storage chests and whole buildings, built from raw materials and time.
##
## Rules used:
##   * Poll: the PHB crafting rule (PHB p.187). A piece has a value; its raw materials cost half of it (seasoned timber
##     or cut stone the builder carries pays first, at full value, then coins: Crafting "raw materials"), and the work
##     makes 5 gp of progress per worker per 8-hour day. Workers are the builder and party members within 10 ft who
##     carry the piece's tools and are proficient with them (PHB: crafting needs the proficiency). Small pieces (a
##     barricade, a ladder, a lean-to) take minutes and anyone can make them. Work over a day passes whole days on the
##     calendar (8 hours of work a day). A raid or a season boss due cuts it short: nothing is lost but the time.
##   * Carpenter's tools make wooden pieces, mason's tools stone ones (both in the PHB tool list). XGtE benefits:
##     carpenter's Fortified Position (1 minute: a door or window's lock DC +5) and Temporary Shelter (a lean-to that
##     falls apart 1d3 days later); mason's Demolition (double damage to masonry) is armory chat 25's.
##   * Felling a tree (carpenter's tools or an axe, 1 hour) gives seasoned timber; quarrying natural rock (mason's
##     tools or a miner's pick, 4 hours) gives cut stone. Helpers with a fitting tool share the work.
##   * Blueprints: a hut (3x3), and StructureBuilder's house, stable and tower. Placing one pays the materials and pegs
##     out a building site; work on it a day at a time or until it's done. It rises all at once when finished.
##   * Poll: inside a town only on a plot bought from the town (a 30-ft square: 25 gp in a village, 50 in a town, 100 in a
##     city); the wilds are free.
##   * Fabricate (PHB, 10 minutes, a 4th-level slot) shapes the same pieces out of raw materials within its size limit:
##     eight connected 5-ft cubes of wood (a row of wall, a bridge, a hut's walls) or one cube of stone.
##   * Wall of Stone (PHB): a row of stone squares (ten 10-ft panels laid end to end: 20 squares) that crumbles when
##     concentration ends early and becomes permanent after 10 minutes of it (AC 15, 30 hp per inch: 90 a square).
## Built things belong to the party (o.built, o.team): its doors open for it even when locked (it has the key), and it
## can lock them again; a storage chest is the usual 📦 window. Everything is kept with the world (DetailPaint objects;
## floors and roofs are terrain edits with a mark, so they replay as plank ground and a roof), so it survives
## streaming, parking, reloads and multiplayer. Changeable world off: nothing can be built. Quiet by default: the Build
## entry shows only for a character carrying carpenter's tools, mason's tools, a miner's pick or a shovel, or with
## Fabricate prepared.

const BRK := preload("res://scripts/core/breakable.gd")
const DIG := preload("res://scripts/core/digging.gd")
const FLOOR := EngineBase.FLOOR
const WALL := EngineBase.WALL
const DIFFICULT := EngineBase.DIFFICULT
const WATER := EngineBase.WATER
const PIT := EngineBase.PIT

const DAY_WORK := 4800        # rounds: an 8-hour working day
const DAY := 14400            # rounds: 24 hours
const GP_PER_DAY := 500       # cp of progress a worker makes in a day (PHB crafting)
const HELP_FT := 10
const FAB_FT := 30
const FAB_WOOD := 8           # Fabricate: eight connected 5-ft cubes (wood), one of stone
const STONE_WALL_LEN := 20    # Wall of Stone: ten 10-ft panels laid end to end
const STONE_WALL_ROUNDS := 100
const PLOT := 6               # squares a side (30 ft: towns are tightly built)
const PLOT_GP := {"village": 2500, "town": 5000, "city": 10000}
const FORTIFY_DC := 5
const AXES := ["handaxe", "battleaxe", "greataxe"]
const CARP := "carpenters_tools"
const MASON := "masons_tools"
const MAT_ITEM := {"wood": "mat_timber", "stone": "mat_stone"}
## Marks kept with a built square (Breakable.MARK numbering goes on): 6 a plank floor, 7 a floor with a roof, 8 a roof.
const MARK_FLOOR := 6
const MARK_FLOOR_ROOF := 7
const MARK_ROOF := 8

## The pieces: name, value (cp), the tools that make it ("" anyone), its material (what pays for it), fixed work time
## (rounds; 0 = by value), where it goes, what it does.
const PIECES := {
	"wall_wood": {"name": "Timber wall", "cp": 500, "tool": CARP, "mat": "wood", "on": "ground", "desc": "A 5-ft section of timber wall (AC 15, 27 hp; fire burns it)."},
	"wall_stone": {"name": "Stone wall", "cp": 1000, "tool": MASON, "mat": "stone", "on": "ground", "desc": "A 5-ft section of mortared stone (AC 17, 27 hp, damage threshold 5)."},
	"palisade": {"name": "Palisade", "cp": 300, "tool": CARP, "mat": "wood", "on": "ground", "desc": "Sharpened logs driven into the ground (AC 15, 27 hp)."},
	"door": {"name": "Door", "cp": 500, "tool": CARP, "mat": "wood", "on": "gap", "desc": "A wooden door in a gap of a wall, with a lock (DC 15) your party has the key to."},
	"window": {"name": "Shuttered window", "cp": 300, "tool": CARP, "mat": "wood", "on": "gap", "desc": "Shutters in a gap of a wall. Closed, it blocks sight; open, you see and shoot through it, and climbing through is difficult terrain."},
	"floor": {"name": "Plank floor", "cp": 100, "tool": CARP, "mat": "wood", "on": "floor", "desc": "Boards over the ground: level, plain floor (rubble and rough ground under it no longer slow anyone)."},
	"roof": {"name": "Roof", "cp": 200, "tool": CARP, "mat": "wood", "on": "roof", "desc": "A roof over a square beside a wall or another roof. A roofed square is shelter: long rests there count as at an inn."},
	"stairs": {"name": "Stairs", "cp": 400, "tool": CARP, "mat": "wood", "on": "pit", "desc": "Steps cut down a pit 10 ft or deeper: you walk out without climbing."},
	"ladder": {"name": "Ladder", "cp": 10, "tool": "", "mat": "wood", "rounds": 100, "on": "pit", "desc": "A ladder down a pit 10 ft or deeper: climbing out costs half the extra movement."},
	"barricade": {"name": "Barricade", "cp": 100, "tool": "", "mat": "wood", "rounds": 100, "on": "ground", "desc": "Overturned planks and brush (10 minutes): difficult terrain, and half cover for whoever crouches beside it against attacks from across it."},
	"bridge": {"name": "Bridge span", "cp": 500, "tool": CARP, "mat": "wood", "on": "water", "desc": "A 5-ft span of planks over water or a chasm: walkable floor (it falls in if broken)."},
	"lean_to": {"name": "Lean-to", "cp": 50, "tool": "", "mat": "wood", "rounds": 600, "on": "ground", "desc": "A quick shelter of branches (1 hour; it falls apart 1d3 days later): whoever rests beside it is sheltered (long rests count as at an inn)."},
	"chest": {"name": "Storage chest", "cp": 500, "tool": CARP, "mat": "wood", "on": "ground", "desc": "A sturdy chest for the party's things: opens in the storage window (📦)."},
}
const PIECE_ORDER := ["wall_wood", "wall_stone", "palisade", "door", "window", "floor", "roof", "stairs", "ladder", "barricade", "bridge", "lean_to", "chest"]
## Blueprints: hut (built here), or a StructureBuilder kind with its style, size and the tools that build it.
const BLUEPRINTS := {
	"hut": {"name": "Hut (3x3: walls, door, floor and roof)", "tool": CARP, "mat": "wood"},
	"house": {"name": "House", "k": "house", "style": "human", "tool": CARP, "mat": "wood"},
	"stable": {"name": "Stable", "k": "stable", "style": "human", "tool": CARP, "mat": "wood"},
	"tower": {"name": "Stone tower", "k": "tower", "style": "dwarf", "tool": MASON, "mat": "stone"},
}
const SIDES := [["south", "Door on the south side"], ["north", "Door on the north side"], ["east", "Door on the east side"], ["west", "Door on the west side"]]
## Fabricate's shapes: [piece, label]. Wood shapes run up to FAB_WOOD squares.
const FAB_CHOICES := [["bridge", "Bridge: spans across the water or chasm, up to 40 ft"], ["wall_wood", "Timber wall: a row of up to 8 sections across"],
	["palisade", "Palisade: a row of up to 8 sections across"], ["hut", "Hut: walls and a door round the square (8 cubes)"],
	["wall_stone", "Stone wall: one 5-ft section (stone: one cube)"], ["door", "Door in a wall's gap"], ["chest", "Storage chest"]]
const VERBS := ["bld_piece", "bld_plan", "bld_work", "bld_finish", "bld_fell", "bld_quarry", "bld_plot", "bld_fab", "bld_fortify", "bld_hold", "bld_claim"]
const VERB_LABELS := {"bld_piece": "Build a piece (wall, door, floor, roof...)", "bld_plan": "Start a building from a blueprint", "bld_work": "Work on a building site (a day)",
	"bld_finish": "Work on a building site until it's done", "bld_fell": "Fell a tree (timber)", "bld_quarry": "Quarry stone", "bld_plot": "Buy a building plot here",
	"bld_fab": "Fabricate a structure (4th-level slot)", "bld_fortify": "Fortify a door or window (lock DC +5)",
	"bld_hold": "Found the stronghold (its gate on the square you pick)", "bld_claim": "Claim this building as a stronghold"}
## Wall of Stone's choice (CombatEngine spell actions: choice_key "mode").
const SPELL_CHOICES := {"wall_of_stone": [["across", "A row across your line of sight (20 squares)"], ["toward", "A row running away from you (20 squares)"]]}

static func on(s: Dictionary) -> bool:
	return BRK.on(s)

# ================================================================ tools and pay

static func has(c: Dictionary, id: String) -> bool:
	return c.get("inventory", null) is Array and Inventory.has_item(c, id)

## Proficient with tool `t` (a PC's tool list; a creature without a sheet: never).
static func proficient(c: Dictionary, t: String) -> bool:
	return t in c.get("tools", [])

## Can `c` make things that need tool `t` ("" anyone): carries it and is proficient.
static func can_work(c: Dictionary, t: String) -> bool:
	return t == "" or (has(c, t) and proficient(c, t))

## Whether `c` gets the Build entry for building at all (the Build entry may still show for a shovel: Digging).
static func builder(eng: EngineBase, c: Dictionary) -> bool:
	return has(c, CARP) or has(c, MASON) or has(c, "pick_miners") or knows_fab(eng, c) or MapObjects.HOLD.charter(c) != ""

static func knows_fab(eng: EngineBase, c: Dictionary) -> bool:
	return c.get("kind", "") == "pc" and eng.knows_spell(c, Crafting.FAB_SPELL)

## How `h` pays `cp` of raw materials of kind `mat` ("wood" / "stone"): {"stock", "coins", "mat"} (Crafting.split_cost).
static func split(h: Dictionary, mat: String, cp: int) -> Dictionary:
	var mid := str(MAT_ITEM.get(mat, ""))
	var have := Crafting.stock(h, mid)
	var n := mini(have, cp / Crafting.MAT_CP)
	var rest := cp - n * Crafting.MAT_CP
	if rest > 0 and have > n and Inventory.wealth_cp(Inventory.coins(h)) < rest:
		n += 1
		rest = 0
	return {"stock": n, "coins": rest, "mat": mid}

static func can_pay(h: Dictionary, mat: String, cp: int) -> bool:
	return Inventory.wealth_cp(Inventory.coins(h)) >= int(split(h, mat, cp).coins)

## Pay `cp` of materials; returns the split paid, or {} (nothing paid).
static func pay(h: Dictionary, mat: String, cp: int) -> Dictionary:
	if cp <= 0:
		return {"stock": 0, "coins": 0, "mat": str(MAT_ITEM.get(mat, ""))}
	var sp := split(h, mat, cp)
	if Inventory.wealth_cp(Inventory.coins(h)) < int(sp.coins):
		return {}
	Crafting._use_stock(h, str(sp.mat), int(sp.stock))
	Inventory.pay(h, int(sp.coins))
	return sp

static func materials_cp(piece: String) -> int:
	return int(ceil(int(PIECES[piece].cp) / 2.0))

static func cost_text(h: Dictionary, mat: String, cp: int) -> String:
	var sp := split(h, mat, cp)
	return "%s of materials (%s)" % [Inventory.fmt_cp(cp), Crafting.split_text(sp)]

# ================================================================ where things can go

## Plain open ground for a piece: floor or rough ground, nothing standing on it (Digging._open_ground), no hole, not
## part of a building site.
static func open_ground(eng: EngineBase, p: Vector2i) -> bool:
	return eng.in_bounds(p) and DIG._open_ground(eng, p) and DIG.depth_at(eng.s, p) == 0 and site_over(eng.s, p).is_empty() \
		and not MapObjects.at(eng.s, p).any(func(o): return str(o.get("k", "")) in ["dug", "lean_to", "build_site"])

## A gap in a wall: walls on both sides of p, east and west or north and south.
static func gap(eng: EngineBase, p: Vector2i) -> bool:
	var w := func(q: Vector2i) -> bool: return eng.in_bounds(q) and eng.cell(q) == WALL
	return (w.call(p + Vector2i(1, 0)) and w.call(p + Vector2i(-1, 0))) or (w.call(p + Vector2i(0, 1)) and w.call(p + Vector2i(0, -1)))

static func roofed(s: Dictionary, p: Vector2i) -> bool:
	for pr in s.get("props", []):
		if str(pr.get("k", "")) == "roof" and int(pr.get("x", -1)) == p.x and int(pr.get("y", -1)) == p.y:
			return true
	return false

static func floored(eng: EngineBase, p: Vector2i) -> bool:
	var s: Dictionary = eng.s
	var g: PackedByteArray = s.get("ground", PackedByteArray())
	return g.size() == int(s.w) * int(s.h) and int(g[p.y * int(s.w) + p.x]) == MapGenerator.G_PLANK

## The building site whose ground covers square p, or {}.
static func site_over(s: Dictionary, p: Vector2i) -> Dictionary:
	for o in MapObjects.list(s):
		if str(o.get("k", "")) == "build_site" and Rect2i(o.pos, Vector2i(int(o.get("w", 1)), int(o.get("h", 1)))).has_point(p):
			return o
	return {}

## Why piece `piece` can't go on square p ("" when it can). Not about tools or money: about the square.
static func square_problem(eng: EngineBase, piece: String, p: Vector2i) -> String:
	var s: Dictionary = eng.s
	if not eng.in_bounds(p):
		return "That's off the map."
	if not eng.creature_at(p, "").is_empty():
		return "Someone is standing there."
	var tp := plot_problem(eng, p)
	if tp != "":
		return tp
	match str(PIECES[piece].on):
		"ground":
			if not open_ground(eng, p):
				return "That needs open ground with nothing on it."
		"gap":
			if not open_ground(eng, p) or not gap(eng, p):
				return "A door or window goes in a 5-ft gap between two wall squares."
		"floor":
			if not eng.cell(p) in [FLOOR, DIFFICULT] or DIG.depth_at(s, p) > 0 or floored(eng, p) or not site_over(s, p).is_empty():
				return "A floor goes on open ground that isn't floored yet."
			for o in MapObjects.at(s, p):
				if MapObjects.cell_of(o) == WALL or str(o.get("k", "")) in ["dug", "cache", "build_site"]:
					return "Something stands there."
		"roof":
			if not eng.cell(p) in [FLOOR, DIFFICULT] and not MapObjects.is_door(MapObjects.door_at(s, p)):
				return "A roof goes over open floor."
			if roofed(s, p) or DIG.depth_at(s, p) > 0:
				return "That square is already roofed (or open to the sky in a pit)."
			var held := false
			for d in StructureBuilder.DIRS:
				var q: Vector2i = p + d
				if eng.in_bounds(q) and (eng.cell(q) == WALL or roofed(s, q)):
					held = true
			if not held:
				return "A roof needs a wall or another roof beside it to rest on."
		"pit":
			var dg := DIG.dug_at(s, p)
			if dg.is_empty() or int(dg.get("depth", 0)) < DIG.SOIL_FT:
				return "Stairs and ladders go down a dug pit 10 ft or deeper."
			if str(dg.get("aid", "")) != "":
				return "There's already a way out of that pit."
		"water":
			if not eng.cell(p) in [WATER, PIT] or not MapObjects.at(s, p).is_empty():
				return "A bridge span goes over open water or a chasm."
	return ""

# ================================================================ town plots (poll: bought plots only)

## Why `c` can't build on square p because of the town ("" when it can): inside a town, only on a bought plot.
static func plot_problem(eng: EngineBase, p: Vector2i) -> String:
	if BRK.town_at(eng, p) == Adventure.NO_TOWN:
		return ""
	return "" if in_plot(eng.s, p) else "This is town land: buy a plot from the town first (Build › Buy a building plot)."

static func plots(s: Dictionary) -> Array:
	var st = s.get("stream", null)
	return st.get("plots", []) if st is Dictionary and st.get("plots", null) is Array else []

static func in_plot(s: Dictionary, p: Vector2i) -> bool:
	var st = s.get("stream", null)
	if not st is Dictionary:
		return false
	var wc := p + Vector2i(int(st.get("ox", 0)), int(st.get("oy", 0)))
	for r in plots(s):
		if Rect2i(int(r[0]), int(r[1]), int(r[2]), int(r[3])).has_point(wc):
			return true
	return false

## The plot a purchase at square p would take: a 6x6 rect around it (local squares).
static func plot_rect(p: Vector2i) -> Rect2i:
	return Rect2i(p - Vector2i(PLOT / 2, PLOT / 2), Vector2i(PLOT, PLOT))

static func plot_price(eng: EngineBase, p: Vector2i) -> int:
	var t := BRK.town_at(eng, p)
	if t == Adventure.NO_TOWN:
		return 0
	return int(PLOT_GP.get(Adventure.town_size(eng.s.stream, t), PLOT_GP.town))

## Why a plot can't be bought around square p ("" when it can).
static func plot_buy_problem(eng: EngineBase, p: Vector2i) -> String:
	if BRK.town_at(eng, p) == Adventure.NO_TOWN:
		return "That isn't town land: build in the wilds freely."
	var r := plot_rect(p)
	var st: Dictionary = eng.s.stream
	var wr := Rect2i(r.position + Vector2i(int(st.get("ox", 0)), int(st.get("oy", 0))), r.size)
	for pr in plots(eng.s):
		if Rect2i(int(pr[0]), int(pr[1]), int(pr[2]), int(pr[3])).intersects(wr):
			return "That runs into a plot the party already owns."
	for y in r.size.y:
		for x in r.size.x:
			var q := r.position + Vector2i(x, y)
			if not eng.in_bounds(q):
				return "The plot would run off the map."
			# Trees, hedges and rocks may stand on a plot (fell them, or build round them); buildings may not.
			if eng.cell(q) == WALL and BRK.MATS.get(BRK.material_at(eng, q), {}).get("struct", true):
				return "The town has no free 30-ft square there (buildings in the way)."
			if eng.cell(q) in [WATER, PIT] and q == p:
				return "That's no place for a plot."
			for o in MapObjects.at(eng.s, q):
				if MapObjects.is_door(o) or MapObjects.kind(o).get("npc", false) or MapObjects.is_storage(o) or str(o.get("k", "")) in ["board", "signpost", "shrine"]:
					return "The town has no free 30-ft square there (%s in the way)." % MapObjects.name_of(o).to_lower()
	return ""

static func clean_plots(v) -> Array:
	var out: Array = []
	if not v is Array:
		return out
	for r in v:
		if r is Array and r.size() == 4:
			out.append([int(r[0]), int(r[1]), clampi(int(r[2]), 1, 40), clampi(int(r[3]), 1, 40)])
		if out.size() >= 60:
			break
	return out

# ================================================================ the Build entry (object actions)

## The Build verbs for `c` (MapObjects.actions): only with carpenter's or mason's tools, a miner's pick, or Fabricate.
static func actions(eng: CombatEngine, c: Dictionary) -> Array:
	var out: Array = []
	if not c.has("pos") or not builder(eng, c):
		return out
	var why := ""
	if not on(eng.s):
		why = "The DM keeps this map as it is (Changeable world is off)"
	elif eng.s.get("in_combat", false):
		why = "Building takes minutes or days: not in a fight"
	var add := func(id: String, nm: String, desc: String, extra := {}) -> void:
		var a: Dictionary = eng._act(id, nm, "object", "free", "object", 5, desc, {"cat": "basic", "more": true})
		a.merge(extra, true)
		if why != "":
			a.enabled = false
			a.reason = why
		out.append(a)
	var carp := has(c, CARP)
	var mason := has(c, MASON)
	if carp or mason:
		var ch: Array = []
		for pid in PIECE_ORDER:
			var d: Dictionary = PIECES[pid]
			if str(d.tool) != "" and not has(c, str(d.tool)):
				continue
			ch.append([pid, "%s: %s, %s" % [d.name, Inventory.fmt_cp(materials_cp(pid)) + " of materials", _time_label(eng, c, pid)]])
		add.call("bld_piece", "Build", "Build a piece on a square next to you: walls, doors, windows, floors, roofs, stairs, a bridge span, a barricade, a lean-to or a storage chest. Materials cost half the piece's value (seasoned timber or cut stone you carry pays first); the work makes 5 gp of progress a day for each worker (helpers within 10 ft with the same tools share it). Inside a town, only on a plot you bought.",
			{"choices": ch, "choice_key": "piece", "choice_title": "Build what?"})
		var bp: Array = []
		for k in BLUEPRINTS:
			if has(c, str(BLUEPRINTS[k].tool)):
				bp.append([k, "%s: %s of materials, %s of work" % [BLUEPRINTS[k].name, Inventory.fmt_cp(int(ceil(blueprint_value(k) / 2.0))), Inventory.fmt_cp(blueprint_value(k))]])
		if not bp.is_empty():
			add.call("bld_plan", "Building Site", "Peg out a building site from a blueprint with the square you pick as its north-west corner, and pay for all its materials. Then Work on it, a day at a time or until it's done: 5 gp of progress a day per worker. It rises all at once when finished.",
				{"choices": bp, "choice_key": "bp", "choice_title": "Which blueprint?", "choices2": SIDES.duplicate(true), "choice_key2": "side", "choice_title2": "Which way does the door face?"})
	if MapObjects.list(eng.s).any(func(o): return str(o.get("k", "")) == "build_site"):
		add.call("bld_work", "Work on Site", "Put in a day's work (8 hours) on a building site within 5 ft. Helpers within 10 ft with the right tools work too.")
		add.call("bld_finish", "Finish Site", "Work on a building site within 5 ft until it's done (8 hours of work a day; raids and season bosses still interrupt).")
	if carp or AXES.any(func(t): return has(c, t)):
		add.call("bld_fell", "Fell Tree", "Fell a tree next to you (1 hour; helpers with axes or carpenter's tools share it): 5-8 pieces of seasoned timber, and a stump. Town trees belong to the town.")
	if mason or has(c, "pick_miners"):
		add.call("bld_quarry", "Quarry Stone", "Cut blocks out of natural rock next to you (4 hours; helpers with mason's tools or a miner's pick share it): 4 pieces of cut stone, and a passage where the rock was.")
	if BRK.town_at(eng, c.pos) != Adventure.NO_TOWN:
		add.call("bld_plot", "Buy Plot", "Buy a 30-ft square of town land around the square you pick (%s here): the party may build on it." % Inventory.fmt_cp(plot_price(eng, c.pos)))
	if knows_fab(eng, c):
		var fa: Dictionary = {"choices": FAB_CHOICES.duplicate(true), "choice_key": "piece", "choice_title": "Fabricate what?", "range": FAB_FT}
		add.call("bld_fab", "Fabricate Structure", "Cast Fabricate (a 4th-level slot, 10 minutes) to shape raw materials into a structure within %d ft: up to eight 5-ft cubes of wood (a row of wall, a bridge, a hut's walls) or one of stone. Materials cost half the value, as for building, unless the DM says they're on hand." % FAB_FT, fa)
	if carp and proficient(c, CARP):
		add.call("bld_fortify", "Fortify Door", "Carpenter's tools (XGtE, Fortified Position): 1 minute of work makes a door or window within 5 ft harder to force or pick (DC +5, once).")
	# Armory chat 28 (Strongholds): a chartered stronghold, and a building of the party's own claimed as one.
	var ck := MapObjects.HOLD.charter(c)
	if ck != "":
		var kd: Dictionary = MapObjects.HOLD.KINDS[ck]
		add.call("bld_hold", "Found a Stronghold", "Lay out the %s you hired builders for: its gate on the square you pick next to you, its walls (%d by %d squares) running away from you. The builders want %s up front, from the party's purses; %d days of work, a third as fast while nobody is on the site (DMG)." % [
			str(kd.name).to_lower(), int(kd.w), int(kd.h), Inventory.fmt_cp(int(kd.gp) * 100), int(kd.days)])
	if (carp or mason) and not MapObjects.HOLD.enclosure(eng, c.pos).get("doors", []).is_empty():
		add.call("bld_claim", "Claim as Stronghold", "Make the building you stand in (walls all round and a door, out of town) the party's stronghold: a lodge, or a fortified house with 16 or more squares of stone wall. Its steward keeps a treasury and hires a garrison.")
	return out

static func _time_label(eng: EngineBase, c: Dictionary, pid: String) -> String:
	var d: Dictionary = PIECES[pid]
	return DIG._span(int(d.get("rounds", 0))) if int(d.get("rounds", 0)) > 0 else DIG._span(work_rounds(int(d.cp), 1))

## Rounds of work for `cp` of progress by `n` workers (PHB: 5 gp a worker a day).
static func work_rounds(cp: int, n: int) -> int:
	return maxi(1, int(ceil(float(cp) * DAY_WORK / float(GP_PER_DAY * maxi(1, n)))))

## Calendar rounds for `work` rounds of work: 8 hours of work a day, whole days between.
static func calendar_rounds(work: int) -> int:
	if work <= DAY_WORK:
		return work
	var days := int(ceil(float(work) / DAY_WORK))
	return (days - 1) * DAY + (work - (days - 1) * DAY_WORK)

## Stand-in targets for Build verb `aid` within reach of `c`: {"k": "build_spot", "pos", "name", "what"}.
static func spots(eng: CombatEngine, c: Dictionary, aid: String) -> Array:
	var out: Array = []
	if not c.has("pos"):
		return out
	var r := 1 if aid != "bld_fab" else FAB_FT / 5
	var seen := {}
	for q in eng.occupied_cells(c):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var p: Vector2i = q + Vector2i(dx, dy)
				if seen.has(p):
					continue
				seen[p] = true
				var sp := spot_info(eng, c, aid, p, {})
				if not sp.is_empty():
					out.append(sp)
	return out

## The stand-in target for verb `aid` at square p (picked: the player's choices), or {}.
static func spot_info(eng: CombatEngine, c: Dictionary, aid: String, p: Vector2i, picked: Dictionary) -> Dictionary:
	if not eng.in_bounds(p):
		return {}
	var reach := FAB_FT if aid == "bld_fab" else 5
	if eng.dist_to_cell(c, p) > reach:
		return {}
	var s: Dictionary = eng.s
	var sp := {"k": "build_spot", "pos": p, "aid": aid, "name": "Square"}
	match aid:
		"bld_piece":
			var piece := str(picked.get("piece", ""))
			var list: Array = [piece] if PIECES.has(piece) else PIECE_ORDER
			for pid in list:
				if square_problem(eng, str(pid), p) == "":
					sp.what = "Build here"
					return sp
			return {}
		"bld_plan":
			if not open_ground(eng, p) or plot_problem(eng, p) != "":
				return {}
			sp.what = "North-west corner of the site"
			return sp
		"bld_work", "bld_finish":
			for o in MapObjects.at(s, p):
				if str(o.get("k", "")) == "build_site":
					sp.name = MapObjects.name_of(o)
					sp.what = site_text(o)
					return sp
			return {}
		"bld_fell":
			if BRK.material_at(eng, p) != "tree" or not eng.occupied_cells(c).any(func(q): return eng.los_cells(q, p)):
				return {}
			sp.name = "Tree"
			sp.what = "Fell it (1 hour)"
			return sp
		"bld_quarry":
			if BRK.material_at(eng, p) != "rock" or not eng.occupied_cells(c).any(func(q): return eng.los_cells(q, p)):
				return {}
			sp.name = "Solid rock"
			sp.what = "Quarry stone (4 hours)"
			return sp
		"bld_plot":
			if plot_buy_problem(eng, p) != "":
				return {}
			sp.what = "Buy the 30-ft square around here"
			return sp
		"bld_fab":
			if not eng.occupied_cells(c).any(func(q): return eng.los_cells(q, p)):
				return {}
			var fpiece := str(picked.get("piece", ""))
			if fpiece != "":
				return sp if not fab_squares(eng, c, fpiece, p).is_empty() else {}
			for e in FAB_CHOICES:
				if not fab_squares(eng, c, str(e[0]), p).is_empty():
					sp.what = "Fabricate here"
					return sp
			return {}
		"bld_fortify":
			var d := MapObjects.door_at(s, p)
			if d.is_empty() or d.get("fortified", false) or MapObjects.is_secret(d):
				return {}
			sp.name = MapObjects.name_of(d)
			sp.what = "Fortify it (lock DC +5)"
			return sp
		"bld_hold":
			var kind := MapObjects.HOLD.charter(c)
			var dd: Vector2i = p - c.pos
			if kind == "" or absi(dd.x) + absi(dd.y) != 1:
				return {}
			var lay := MapObjects.HOLD.layout_from(kind, c.pos, p)
			if lay.is_empty() or MapObjects.HOLD.site_problem(eng, kind, lay.plan, lay.nw, MapObjects.HOLD._charter_town(c)) != "":
				return {}
			sp.what = "The gate here, the walls beyond"
			return sp
		"bld_claim":
			if p != c.pos:
				return {}
			sp.name = "This building"
			sp.what = "Claim it as the party's stronghold"
			return sp
	return {}

## Party creatures within HELP_FT of square p who can work with tool `t` (c first); `alt`: other tools that do too.
static func helpers(eng: CombatEngine, c: Dictionary, p: Vector2i, t: String, alt: Array = []) -> Array:
	var out: Array = [c]
	for o in eng.all_combatants():
		if o == c or str(o.get("team", "")) != str(c.get("team", "party")) or not o.has("pos") or not eng.alive(o) or int(o.get("hp", 0)) <= 0:
			continue
		if eng.is_incapacitated(o) or eng.dist_to_cell(o, p) > HELP_FT:
			continue
		if t == "" and alt.is_empty():
			if o.get("kind", "") == "pc":
				out.append(o)
			continue
		if (t != "" and can_work(o, t)) or alt.any(func(a): return has(o, str(a))):
			out.append(o)
	return out

## Pass `work` rounds of work (as calendar time), cut short by a raid or a season boss due. Returns the rounds of work
## actually done.
static func _work(eng: CombatEngine, c: Dictionary, work: int, what: String, hs: Array) -> int:
	work = maxi(1, work)
	var cal := calendar_rounds(work)
	var cut := GameCalendar.due_within(eng.s, cal)
	var from := GameCalendar.time_text(eng.s)
	var ran := cal if cut < 0 else cut
	eng.pass_time(ran)
	var who := eng.nm(c) if hs.size() <= 1 else "%s and %d helper%s" % [eng.nm(c), hs.size() - 1, "" if hs.size() == 2 else "s"]
	eng.log_line("[color=#a59cb5]🔨 %s %s (%s, %s → %s).[/color]" % [who, "set to work to " + what, _days(cal), from, GameCalendar.time_text(eng.s)])
	if cut >= 0:
		eng.log_line("[color=#ff9c8f][b]The work is cut short![/b] Something is coming.[/color]")
		# Work done in the time that passed: whole days of 8 hours, plus the part of the last.
		var days := ran / DAY
		return days * DAY_WORK + mini(DAY_WORK, ran - days * DAY)
	return work

static func _days(cal: int) -> String:
	if cal > DAY:
		var d := int(ceil(float(cal) / DAY))
		return "%d days" % d
	return DIG._span(cal)

## Run Build verb `aid` (a: the action, with the player's picks in a.picked) at square `cell` (MapObjects.execute).
static func execute(eng: CombatEngine, c: Dictionary, a: Dictionary, cell: Vector2i) -> bool:
	var aid := str(a.id)
	var picked: Dictionary = a.get("picked", {})
	var s: Dictionary = eng.s
	if not on(s):
		eng.log_line("[color=#888]The DM keeps this map as it is (Changeable world is off).[/color]")
		return false
	if s.get("in_combat", false):
		eng.log_line("[color=#888]Building takes minutes or days: not in the middle of a fight.[/color]")
		return false
	if Adventure.on(s):
		var why := Adventure.rest_problem(eng, false)
		if why != "":
			eng.log_line("[color=#888]%s[/color]" % why.replace("rest", "build"))
			return false
	var sp := spot_info(eng, c, aid, cell, picked)
	if sp.is_empty():
		var piece := str(picked.get("piece", ""))
		if aid == "bld_piece" and PIECES.has(piece):
			var why2 := square_problem(eng, piece, cell)
			eng.log_line("[color=#888]%s[/color]" % (why2 if why2 != "" else "%s can't build that there." % eng.nm(c)))
		elif aid == "bld_hold" and MapObjects.HOLD.charter(c) != "":
			var lay := MapObjects.HOLD.layout_from(MapObjects.HOLD.charter(c), c.pos, cell)
			var why3 := "" if lay.is_empty() else MapObjects.HOLD.site_problem(eng, MapObjects.HOLD.charter(c), lay.plan, lay.nw, MapObjects.HOLD._charter_town(c))
			eng.log_line("[color=#888]%s[/color]" % (why3 if why3 != "" else "Pick a square right next to you (not across a corner) for the gate."))
		elif aid == "bld_claim":
			eng.log_line("[color=#888]%s[/color]" % MapObjects.HOLD.claim_problem(eng, c))
		else:
			eng.log_line("[color=#888]%s can't do that there.[/color]" % eng.nm(c))
		return false
	match aid:
		"bld_piece": return build_piece(eng, c, str(picked.get("piece", "")), cell)
		"bld_plan": return start_site(eng, c, str(picked.get("bp", "")), str(picked.get("side", "south")), cell)
		"bld_work": return work_site(eng, c, cell, false)
		"bld_finish": return work_site(eng, c, cell, true)
		"bld_fell": return fell(eng, c, cell)
		"bld_quarry": return quarry(eng, c, cell)
		"bld_plot": return buy_plot(eng, c, cell)
		"bld_fab": return fabricate(eng, c, str(picked.get("piece", "")), cell)
		"bld_fortify": return fortify(eng, c, cell)
		"bld_hold": return MapObjects.HOLD.found(eng, c, cell)
		"bld_claim": return MapObjects.HOLD.claim(eng, c)
	return false

# ================================================================ pieces

## Build piece `piece` on square p (problems with the square already checked by the caller or here).
static func build_piece(eng: CombatEngine, c: Dictionary, piece: String, p: Vector2i) -> bool:
	if not PIECES.has(piece):
		eng.log_line("[color=#888]Build what? Pick a piece.[/color]")
		return false
	var d: Dictionary = PIECES[piece]
	var why := square_problem(eng, piece, p)
	if why != "":
		eng.log_line("[color=#888]%s[/color]" % why)
		return false
	var t := str(d.tool)
	if not can_work(c, t):
		eng.log_line("[color=#888]%s takes %s and proficiency with them.[/color]" % [d.name, Crafting.tool_name(t)])
		return false
	var mcp := materials_cp(piece)
	if not can_pay(c, str(d.mat), mcp):
		eng.log_line("[color=#888]%s needs %s.[/color]" % [d.name, cost_text(c, str(d.mat), mcp)])
		return false
	var hs := helpers(eng, c, p, t)
	var work: int = maxi(1, int(d.rounds) / hs.size()) if int(d.get("rounds", 0)) > 0 else work_rounds(int(d.cp), hs.size())
	var done := _work(eng, c, work, "build a %s" % str(d.name).to_lower(), hs)
	if done < work:
		eng.log_line("[color=#888]The %s isn't finished: no materials were used.[/color]" % str(d.name).to_lower())
		return false
	# The square may have changed while the work went on (rare): check again before paying.
	if square_problem(eng, piece, p) != "":
		eng.log_line("[color=#888]Something got in the way: the %s isn't built (no materials were used).[/color]" % str(d.name).to_lower())
		return false
	var paid := pay(c, str(d.mat), mcp)
	place_piece(eng, c, piece, p)
	eng.log_line("%s builds a %s (%s). %s" % [eng.nm(c), str(d.name).to_lower(), Crafting.split_text(paid), str(d.desc)])
	eng.sfx("pickup", c.id)
	return true

## Put piece `piece` on square p (no checks, no pay): the object or terrain it makes, kept with the world.
static func place_piece(eng: CombatEngine, c: Dictionary, piece: String, p: Vector2i) -> void:
	var s: Dictionary = eng.s
	var team := str(c.get("team", "party"))
	match piece:
		"wall_wood", "wall_stone", "palisade":
			var m: String = {"wall_wood": "wood", "wall_stone": "stone", "palisade": "palisade"}[piece]
			var w := BRK.setup({"k": "wall_section", "pos": p, "under": _under(eng, p), "built": true, "team": team}, m)
			MapObjects.place(eng, w)
			set_wall_ground(eng.s, p, m)
			_record(eng, w)
		"door", "window":
			var o := MapObjects.make("door" if piece == "door" else "window", p, _under(eng, p), {"built": true, "team": team, "dc": 15})
			MapObjects.place(eng, o)
			_record(eng, o)
		"barricade", "lean_to", "chest":
			var k: String = {"barricade": "barricade", "lean_to": "lean_to", "chest": "stash"}[piece]
			var ex := {"built": true, "team": team}
			if piece == "lean_to":
				# XGtE Temporary Shelter: it falls apart 1d3 days after it's made.
				ex.until = int(s.get("clock", 0)) + Dice.d(3) * DAY
			if piece == "chest":
				ex.name = "Party chest"
			var o2 := MapObjects.make(k, p, _under(eng, p), ex)
			MapObjects.place(eng, o2)
			_record(eng, o2)
		"bridge":
			var o3 := MapObjects.make("bridge_span", p, eng.cell(p), {"built": true, "team": team, "under": eng.cell(p)})
			MapObjects.place(eng, o3)
			_record(eng, o3)
		"stairs", "ladder":
			var dg := DIG.dug_at(s, p)
			dg.aid = piece
			_record(eng, dg)
		"floor":
			set_floor(eng, p, roofed(s, p))
		"roof":
			set_roof(eng, p)

## The ground byte a wall of material `mat` stands on: the map draws a wall's look from it (timber frame, dressed
## stone, log palisade), so a built wall in the woods isn't drawn as a hedge. -1: leave the ground alone.
static func wall_ground(mat: String) -> int:
	match mat:
		"wood":
			return MapGenerator.G_PLANK
		"stone", "conjured":
			return MapGenerator.G_FLAG
		"palisade":
			return MapGenerator.G_DIRT
	return -1

static func set_wall_ground(s: Dictionary, p: Vector2i, mat: String) -> void:
	var gv := wall_ground(mat)
	if gv < 0:
		return
	var g: PackedByteArray = s.get("ground", PackedByteArray())
	if g.size() != int(s.w) * int(s.h):
		g = PackedByteArray()
		g.resize(int(s.w) * int(s.h))
	g[p.y * int(s.w) + p.x] = gv
	s.ground = g

static func _under(eng: EngineBase, p: Vector2i) -> int:
	var v := eng.cell(p)
	return v if v in [FLOOR, DIFFICULT] else FLOOR

static func _record(eng: EngineBase, o: Dictionary) -> void:
	if MapStream.enabled(eng.s) and on(eng.s):
		DetailPaint.record_object(eng, o)

## Square p gets a plank floor (and keeps its roof when `roof`): level floor, kept with the world.
static func set_floor(eng: CombatEngine, p: Vector2i, roof: bool) -> void:
	var s: Dictionary = eng.s
	if eng.cell(p) == DIFFICULT and MapObjects.at(s, p).all(func(o): return MapObjects.cell_of(o) < 0):
		eng.set_cell(p, FLOOR)
	var g: PackedByteArray = s.get("ground", PackedByteArray())
	if g.size() != int(s.w) * int(s.h):
		g = PackedByteArray()
		g.resize(int(s.w) * int(s.h))
	g[p.y * int(s.w) + p.x] = MapGenerator.G_PLANK
	s.ground = g
	# Rubble, stumps, mud and the like are under the boards now.
	s.props = s.get("props", []).filter(func(pr): return not (int(pr.get("x", -1)) == p.x and int(pr.get("y", -1)) == p.y and int(pr.get("w", 1)) == 1 and int(pr.get("h", 1)) == 1 and str(pr.get("k", "")) != "roof"))
	record_finish(eng, p, MARK_FLOOR_ROOF if roof else MARK_FLOOR)

## A roof over square p, kept with the world.
static func set_roof(eng: CombatEngine, p: Vector2i) -> void:
	var s: Dictionary = eng.s
	if not roofed(s, p):
		s.props = s.get("props", []) + [{"k": "roof", "x": p.x, "y": p.y}]
	record_finish(eng, p, MARK_FLOOR_ROOF if floored(eng, p) else MARK_ROOF)

## Keep a built floor or roof on local square p with the world (a terrain edit with mark `mark`; unlike a break, the
## objects placed there stay).
static func record_finish(eng: EngineBase, p: Vector2i, mark: int) -> void:
	var st = eng.s.get("stream", {})
	if not st is Dictionary or not MapStream.enabled(eng.s) or not on(eng.s):
		return
	var root := DetailPaint.holder(st)
	var q := DetailPaint.to_local(st, p + Vector2i(int(st.ox), int(st.oy)))
	var k := DetailPaint.key(q)
	var lv := DetailPaint.layer_rec(root, DetailPaint.layer_of(st), true)
	var was := int(lv.c[k][1]) if lv.c.has(k) else DetailPaint.base_at(st, q)
	var v := eng.cell(p)
	# A door or a wall placed on the square keeps the cell it needs (its object sets it on replay).
	var base := v if v in [FLOOR, DIFFICULT] else FLOOR
	for o in MapObjects.at(eng.s, p):
		if MapObjects.cell_of(o) >= 0:
			base = int(o.get("under", FLOOR))
	if lv.c.size() < DetailPaint.MAX_CELLS or lv.c.has(k):
		lv.c[k] = [base, was, mark]
	DetailPaint._touch(root)

## Shelter for a rest (Adventure "inn" rests): under a roof, or beside a lean-to.
static func sheltered(eng: EngineBase, p: Vector2i) -> bool:
	if roofed(eng.s, p):
		return true
	for o in MapObjects.list(eng.s):
		if str(o.get("k", "")) == "lean_to" and eng.cheb(o.pos, p) <= 1:
			return true
	return false

static func party_sheltered(eng: EngineBase) -> bool:
	for c in eng.all_combatants():
		if str(c.get("kind", "")) == "pc" and str(c.get("team", "")) == "party" and c.has("pos") and sheltered(eng, c.pos):
			return true
	return false

## Half cover (+2) for `t` crouching beside a barricade against attacker `a` across it (not beside `t`, and farther
## from `t` than from the barricade).
static func barricade_cover(eng: EngineBase, a: Dictionary, t: Dictionary) -> int:
	if not t.has("pos") or not a.has("pos") or eng.cheb(a.pos, t.pos) <= 1:
		return 0
	for o in MapObjects.list(eng.s):
		if str(o.get("k", "")) != "barricade" or eng.cheb(o.pos, t.pos) > 1:
			continue
		if Vector2(a.pos - o.pos).length() < Vector2(a.pos - t.pos).length():
			return 2
	return 0

## The extra climbing movement a stairs (none) or ladder (half) leaves in a dug pit (Digging.climb_cost).
static func climb_factor(o: Dictionary) -> float:
	match str(o.get("aid", "")):
		"stairs": return 0.0
		"ladder": return 0.5
	return 1.0

## A built door `c`'s party has the key to.
static func own_door(c: Dictionary, o: Dictionary) -> bool:
	return MapObjects.is_door(o) and o.get("built", false) and str(o.get("team", "")) == str(c.get("team", "party"))

# ================================================================ felling and quarrying

static func fell(eng: CombatEngine, c: Dictionary, p: Vector2i) -> bool:
	if not (has(c, CARP) or AXES.any(func(t): return has(c, t))):
		eng.log_line("[color=#888]Felling a tree takes an axe or carpenter's tools.[/color]")
		return false
	var hs := helpers(eng, c, p, "", [CARP] + AXES)
	if _work(eng, c, 600 / hs.size(), "fell the tree", hs) < 600 / hs.size():
		return false
	for o in MapObjects.at(eng.s, p).duplicate():
		if BRK.is_section(o):
			MapObjects.remove(eng, o, DIFFICULT)
	eng.set_cell(p, DIFFICULT)
	eng.s.props = eng.s.get("props", []).filter(func(pr): return not Rect2i(int(pr.get("x", 0)), int(pr.get("y", 0)), int(pr.get("w", 1)), int(pr.get("h", 1))).has_point(p))
	eng.s.props.append({"k": "stump", "x": p.x, "y": p.y})
	if MapStream.enabled(eng.s):
		DetailPaint.record_broken(eng, p, DIFFICULT, BRK.MARK.stump)
	var n := Dice.d(4) + 4
	Inventory.add(c, "mat_timber", n)
	eng.log_line("%s fells the tree: %d pieces of seasoned timber (%d gp of materials)." % [eng.nm(c), n, n])
	# Town trees belong to the town.
	if BRK.town_at(eng, p) != Adventure.NO_TOWN and not in_plot(eng.s, p):
		BRK.town_fine(eng, {"k": "wall_section", "mat": "tree", "pos": p, "last_by": str(c.get("id", ""))})
	return true

static func quarry(eng: CombatEngine, c: Dictionary, p: Vector2i) -> bool:
	if not (has(c, MASON) or has(c, "pick_miners")):
		eng.log_line("[color=#888]Quarrying takes mason's tools or a miner's pick.[/color]")
		return false
	var hs := helpers(eng, c, p, "", [MASON, "pick_miners"])
	var w := DIG.CUBE_STONE / hs.size()
	if _work(eng, c, w, "quarry the rock", hs) < w:
		return false
	DIG.open_passage(eng, p, BRK.MARK.tunnel)
	Inventory.add(c, "mat_stone", 4)
	eng.log_line("%s cuts 4 blocks of stone from the rock (4 gp of materials), leaving a passage." % eng.nm(c))
	return true

# ================================================================ plots

static func buy_plot(eng: CombatEngine, c: Dictionary, p: Vector2i) -> bool:
	var why := plot_buy_problem(eng, p)
	if why != "":
		eng.log_line("[color=#888]%s[/color]" % why)
		return false
	var cp := plot_price(eng, p)
	if Inventory.wealth_cp(Inventory.coins(c)) < cp:
		eng.log_line("[color=#888]The plot costs %s: %s can't pay.[/color]" % [Inventory.fmt_cp(cp), eng.nm(c)])
		return false
	Inventory.pay(c, cp)
	var st: Dictionary = eng.s.stream
	var r := plot_rect(p)
	var list: Array = plots(eng.s)
	list.append([r.position.x + int(st.get("ox", 0)), r.position.y + int(st.get("oy", 0)), r.size.x, r.size.y])
	st.plots = list
	eng.log_line("[color=#ffd166]%s buys a 30-ft plot of town land for %s. The party may build on it.[/color]" % [eng.nm(c), Inventory.fmt_cp(cp)])
	return true

# ================================================================ blueprints and building sites

## A blueprint's footprint: [w, h] for a door on `side`.
static func blueprint_size(bp: String, side: String) -> Vector2i:
	var d: Dictionary = BLUEPRINTS.get(bp, {})
	if not d.has("k"):
		return Vector2i(3, 3)
	var sz: Array = StructureBuilder.SIZES[str(d.k)]
	var L := int(sz[0])
	var D := int(sz[2])
	return Vector2i(L, D) if side in ["north", "south"] else Vector2i(D, L)

## What a blueprint is worth (cp): its pieces (walls, doors, floors and roofs).
static func blueprint_value(bp: String) -> int:
	var d: Dictionary = BLUEPRINTS.get(bp, {})
	if not d.has("k"):
		return 7 * int(PIECES.wall_wood.cp) + int(PIECES.door.cp) + int(PIECES.floor.cp) + int(PIECES.roof.cp)
	var st := _stamp(bp, "south", 1)
	var walls := 0
	var floors := 0
	for v in st.cells:
		if int(v) == WALL:
			walls += 1
		else:
			floors += 1
	var wcp := int(PIECES.wall_stone.cp if str(d.mat) == "stone" else PIECES.wall_wood.cp)
	return walls * wcp + st.doors.size() * int(PIECES.door.cp) + floors * (int(PIECES.floor.cp) + int(PIECES.roof.cp))

static func _brec(bp: String, side: String, sd: int, q: Vector2i) -> Dictionary:
	var d: Dictionary = BLUEPRINTS[bp]
	var sz := blueprint_size(bp, side)
	return {"k": str(d.k), "st": str(d.style), "q": [q.x, q.y], "w": sz.x, "h": sz.y, "side": side, "sd": sd}

static func _stamp(bp: String, side: String, sd: int) -> Dictionary:
	return DetailPaint.building_stamp(_brec(bp, side, sd, Vector2i.ZERO))

## Why blueprint `bp` can't be pegged out with its north-west corner on p ("" when it can).
static func site_problem(eng: EngineBase, bp: String, side: String, p: Vector2i) -> String:
	var sz := blueprint_size(bp, side)
	for y in sz.y:
		for x in sz.x:
			var q := p + Vector2i(x, y)
			if not eng.in_bounds(q):
				return "The site runs off the map."
			if not open_ground(eng, q):
				return "A %dx%d site needs open ground (nothing built, dug or standing there)." % [sz.x, sz.y]
			var tp := plot_problem(eng, q)
			if tp != "":
				return "The whole site has to be on your plot: " + tp
	return ""

static func start_site(eng: CombatEngine, c: Dictionary, bp: String, side: String, p: Vector2i) -> bool:
	if not BLUEPRINTS.has(bp):
		eng.log_line("[color=#888]Pick a blueprint.[/color]")
		return false
	if not side in ["north", "south", "east", "west"]:
		side = "south"
	var d: Dictionary = BLUEPRINTS[bp]
	if not can_work(c, str(d.tool)):
		eng.log_line("[color=#888]A %s takes %s and proficiency with them.[/color]" % [str(d.name).to_lower(), Crafting.tool_name(str(d.tool))])
		return false
	var why := site_problem(eng, bp, side, p)
	if why != "":
		eng.log_line("[color=#888]%s[/color]" % why)
		return false
	var value := blueprint_value(bp)
	var mcp := int(ceil(value / 2.0))
	var paid := pay(c, str(d.mat), mcp)
	if paid.is_empty():
		eng.log_line("[color=#888]The %s needs %s.[/color]" % [str(d.name).to_lower(), cost_text(c, str(d.mat), mcp)])
		return false
	var sz := blueprint_size(bp, side)
	var o := MapObjects.make("build_site", p, FLOOR, {"bp": bp, "side": side, "sd": 1 + randi() % 1000000000, "w": sz.x, "h": sz.y,
		"need": value, "done": 0, "team": str(c.get("team", "party")), "name": "Building site: %s" % str(d.name).get_slice(" (", 0).to_lower()})
	MapObjects.place(eng, o)
	_record(eng, o)
	eng.log_line("%s pegs out a %dx%d building site for a %s and lays in the materials (%s). %s of work to go: Work on Site to build it." % [eng.nm(c), sz.x, sz.y,
		str(d.name).get_slice(" (", 0).to_lower(), Crafting.split_text(paid), Inventory.fmt_cp(value)])
	return true

static func site_text(o: Dictionary) -> String:
	return "%s of %s done" % [Inventory.fmt_cp(int(o.get("done", 0))), Inventory.fmt_cp(int(o.get("need", 0)))]

## Work on the site at p: a day (`all` false) or until it's done.
static func work_site(eng: CombatEngine, c: Dictionary, p: Vector2i, all: bool) -> bool:
	var o: Dictionary = {}
	for q in MapObjects.at(eng.s, p):
		if str(q.get("k", "")) == "build_site":
			o = q
	if o.is_empty():
		return false
	var bp := str(o.get("bp", "hut"))
	var t := str(BLUEPRINTS.get(bp, BLUEPRINTS.hut).tool)
	if not can_work(c, t):
		eng.log_line("[color=#888]This site takes %s and proficiency with them.[/color]" % Crafting.tool_name(t))
		return false
	var hs := helpers(eng, c, p, t)
	var left := maxi(0, int(o.need) - int(o.done))
	var work := work_rounds(left, hs.size())
	if not all:
		work = mini(work, DAY_WORK)
	var done := _work(eng, c, work, "build the %s" % str(o.get("name", "site")).trim_prefix("Building site: "), hs)
	o.done = mini(int(o.need), int(o.done) + int(floor(float(done) * GP_PER_DAY * hs.size() / DAY_WORK)))
	if int(o.done) >= int(o.need) - 1:
		finish_site(eng, c, o)
		return true
	_record(eng, o)
	eng.log_line("The %s: %s." % [str(o.get("name", "site")).to_lower(), site_text(o)])
	return true

## The site is done: the building rises (on a stream map it is kept as a building of the world; a hut as its pieces).
static func finish_site(eng: CombatEngine, c: Dictionary, o: Dictionary) -> void:
	var s: Dictionary = eng.s
	var p: Vector2i = o.pos
	var bp := str(o.get("bp", "hut"))
	var side := str(o.get("side", "south"))
	MapObjects.remove(eng, o, FLOOR)
	if MapStream.enabled(s):
		DetailPaint.record_removed(eng, p)
	if bp == "hut":
		build_hut(eng, c, p + Vector2i(1, 1), side)
	else:
		var b := _brec(bp, side, int(o.get("sd", 1)), p)
		stamp_building(eng, b)
		var st = s.get("stream", null)
		if st is Dictionary and MapStream.enabled(s):
			var q := DetailPaint.to_local(st, p + Vector2i(int(st.ox), int(st.oy)))
			var d: Dictionary = BLUEPRINTS[bp]
			DetailPaint.add_building(DetailPaint.holder(st), st, DetailPaint.layer_of(st), q, str(d.k), str(d.style), "small", side, int(o.get("sd", 1)))
		# Its rooms are roofed: shelter.
		var stp := DetailPaint.building_stamp(b)
		for y in int(stp.h):
			for x in int(stp.w):
				if int(stp.cells[y * int(stp.w) + x]) != WALL:
					var q2 := p + Vector2i(x, y)
					if not roofed(s, q2):
						s.props.append({"k": "roof", "x": q2.x, "y": q2.y})
					record_finish(eng, q2, MARK_ROOF)
	eng.log_line("[color=#ffd166][b]🏠 The %s is finished![/b][/color]" % str(BLUEPRINTS.get(bp, {}).get("name", "building")).get_slice(" (", 0).to_lower())

## Draw building record b on the live map (the replay of a world building does the same when its ground streams in).
static func stamp_building(eng: CombatEngine, b: Dictionary) -> void:
	var s: Dictionary = eng.s
	var stp := DetailPaint.building_stamp(b)
	var r0 := Vector2i(int(b.q[0]), int(b.q[1]))
	var g: PackedByteArray = s.get("ground", PackedByteArray())
	if g.size() != int(s.w) * int(s.h):
		g = PackedByteArray()
		g.resize(int(s.w) * int(s.h))
	var sq := {}
	for y in int(stp.h):
		for x in int(stp.w):
			var p := r0 + Vector2i(x, y)
			if not eng.in_bounds(p):
				continue
			eng.set_cell(p, int(stp.cells[y * int(stp.w) + x]))
			g[p.y * int(s.w) + p.x] = int(stp.ground[y * int(stp.w) + x])
			sq[p] = true
	s.ground = g
	s.props = s.get("props", []).filter(func(pr): return not sq.has(Vector2i(int(pr.get("x", -9)), int(pr.get("y", -9)))))
	for pr in stp.props:
		var np: Dictionary = pr.duplicate()
		np.x = r0.x + int(pr.x)
		np.y = r0.y + int(pr.y)
		s.props.append(np)
	for dq in stp.doors:
		var dp := r0 + Vector2i(int(dq.x), int(dq.y))
		if eng.in_bounds(dp):
			MapObjects.place(eng, MapObjects.make("door", dp, FLOOR, {"bld": true}))

## A hut: a ring of timber walls round centre square m, a door on `side`, a plank floor and a roof in the middle.
static func build_hut(eng: CombatEngine, c: Dictionary, m: Vector2i, side: String) -> void:
	var dd := {"south": Vector2i(0, 1), "north": Vector2i(0, -1), "east": Vector2i(1, 0), "west": Vector2i(-1, 0)}.get(side, Vector2i(0, 1)) as Vector2i
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var q := m + Vector2i(dx, dy)
			if q == m or not eng.in_bounds(q):
				continue
			if Vector2i(dx, dy) == dd:
				continue
			place_piece(eng, c, "wall_wood", q)
	place_piece(eng, c, "door", m + dd)
	set_floor(eng, m, false)
	set_roof(eng, m)

# ================================================================ Fabricate

## The squares Fabricate's shape `piece` would fill when aimed at p (empty: it can't go there).
static func fab_squares(eng: CombatEngine, c: Dictionary, piece: String, p: Vector2i) -> Array:
	var out: Array = []
	var d: Vector2i = p - c.pos
	var step := Vector2i(signi(d.x), 0) if absi(d.x) >= absi(d.y) else Vector2i(0, signi(d.y))
	if step == Vector2i.ZERO:
		step = Vector2i(0, 1)
	match piece:
		"bridge":
			var q := p
			for i in FAB_WOOD:
				if square_problem(eng, "bridge", q) != "":
					break
				out.append(q)
				q += step
		"wall_wood", "palisade":
			if square_problem(eng, piece, p) != "":
				return []
			out.append(p)
			var across := Vector2i(step.y, step.x)
			for sgn in [1, -1]:
				var q2: Vector2i = p
				for i in FAB_WOOD:
					q2 += across * sgn
					if out.size() >= FAB_WOOD or square_problem(eng, piece, q2) != "":
						break
					out.append(q2)
		"hut":
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var q3 := p + Vector2i(dx, dy)
					if not open_ground(eng, q3) or not eng.creature_at(q3, "").is_empty() or plot_problem(eng, q3) != "":
						return []
					out.append(q3)
		"wall_stone", "door", "chest":
			if square_problem(eng, piece, p) == "":
				out.append(p)
	return out

## The materials (cp) Fabricate's shape costs over `n` squares.
static func fab_cost(eng: EngineBase, piece: String, n: int) -> int:
	if bool(eng.s.get("fabricate_free", false)):
		return 0
	if piece == "hut":
		return int(ceil((7 * int(PIECES.wall_wood.cp) + int(PIECES.door.cp)) / 2.0))
	return materials_cp(piece) * n

static func fabricate(eng: CombatEngine, c: Dictionary, piece: String, p: Vector2i) -> bool:
	if not knows_fab(eng, c):
		eng.log_line("[color=#888]%s doesn't have Fabricate prepared.[/color]" % eng.nm(c))
		return false
	var slot: int = eng.lowest_slot(c, Crafting.FAB_LEVEL)
	if slot <= 0:
		eng.log_line("[color=#888]No spell slot of 4th level or higher left.[/color]")
		return false
	var sq := fab_squares(eng, c, piece, p)
	if sq.is_empty():
		eng.log_line("[color=#888]Fabricate can't shape that there.[/color]")
		return false
	var mat := "stone" if piece == "wall_stone" else "wood"
	var cp := fab_cost(eng, piece, sq.size())
	if not can_pay(c, mat, cp):
		eng.log_line("[color=#888]Fabricate needs %s.[/color]" % cost_text(c, mat, cp))
		return false
	if _work(eng, c, 100, "cast Fabricate", [c]) < 100:
		return false
	var paid := pay(c, mat, cp)
	eng.spend_slot(c, slot)
	if piece == "hut":
		var dd: Vector2i = c.pos - p
		var side := ("east" if dd.x > 0 else "west") if absi(dd.x) >= absi(dd.y) else ("south" if dd.y > 0 else "north")
		build_hut_walls(eng, c, p, side)
	else:
		for q in sq:
			place_piece(eng, c, piece, q)
	var pname := "hut" if piece == "hut" else str(PIECES[piece].name).to_lower()
	eng.log_line("%s casts Fabricate (level %d slot): raw materials flow and set into %s%s (%s)." % [eng.nm(c), slot,
		("a " + pname) if sq.size() == 1 or piece == "hut" else "%d squares of %s" % [sq.size(), pname], "" if piece != "hut" else " round the square", Crafting.split_text(paid)])
	return true

## Fabricate's hut: the walls and door only (8 cubes; the floor and roof would be a ninth and tenth).
static func build_hut_walls(eng: CombatEngine, c: Dictionary, m: Vector2i, side: String) -> void:
	var dd := {"south": Vector2i(0, 1), "north": Vector2i(0, -1), "east": Vector2i(1, 0), "west": Vector2i(-1, 0)}.get(side, Vector2i(0, 1)) as Vector2i
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var q := m + Vector2i(dx, dy)
			if q == m or Vector2i(dx, dy) == dd:
				continue
			place_piece(eng, c, "wall_wood", q)
	place_piece(eng, c, "door", m + dd)

# ================================================================ doors: keys and Fortified Position

static func fortify(eng: CombatEngine, c: Dictionary, p: Vector2i) -> bool:
	var d := MapObjects.door_at(eng.s, p)
	if d.is_empty() or d.get("fortified", false):
		return false
	if not can_work(c, CARP):
		eng.log_line("[color=#888]Fortifying takes carpenter's tools and proficiency with them.[/color]")
		return false
	if _work(eng, c, 10, "fortify the %s" % MapObjects.name_of(d).to_lower(), [c]) < 10:
		return false
	d.fortified = true
	d.dc = int(d.get("dc", 15)) + FORTIFY_DC
	_record(eng, d)
	eng.log_line("%s braces the %s and reinforces its lock: DC %d to pick or force now." % [eng.nm(c), MapObjects.name_of(d).to_lower(), int(d.dc)])
	return true

## Lock or unlock a built door of `c`'s party (it has the key): the free object interaction.
static func toggle_lock(eng: CombatEngine, c: Dictionary, d: Dictionary) -> bool:
	if not own_door(c, d):
		return false
	if d.get("open", false):
		eng.log_line("[color=#888]Close the %s first.[/color]" % MapObjects.name_of(d).to_lower())
		return false
	d.locked = not d.get("locked", false)
	if not d.has("dc"):
		d.dc = 15
	_record(eng, d)
	eng.log_line("%s %s the %s with the party's key." % [eng.nm(c), "locks" if d.locked else "unlocks", MapObjects.name_of(d).to_lower()])
	return true

# ================================================================ Wall of Stone

## Cast Wall of Stone at ctx.cell (CombatEngine._sp_stone_wall): a row of stone squares, held by concentration.
static func cast_stone_wall(eng: CombatEngine, c: Dictionary, ctx: Dictionary) -> void:
	var p: Vector2i = ctx.get("cell", c.pos) if ctx.get("cell", null) is Vector2i else c.pos
	var mode := str(ctx.get("opts", {}).get("mode", "across"))
	if not on(eng.s):
		eng.log_line("  [color=#888]Stone rises, shudders and sinks back (the DM keeps this map as it is).[/color]")
		return
	var d: Vector2i = p - c.pos
	var step := Vector2i(signi(d.x), 0) if absi(d.x) >= absi(d.y) else Vector2i(0, signi(d.y))
	if step == Vector2i.ZERO:
		step = Vector2i(0, 1)
	var dirv := step if mode == "toward" else Vector2i(step.y, step.x)
	var cells: Array = []
	var start := p - dirv * (STONE_WALL_LEN / 2) if mode != "toward" else p
	for i in STONE_WALL_LEN:
		var q := start + dirv * i
		if not eng.in_bounds(q) or not eng.cell(q) in [FLOOR, DIFFICULT] or not eng.creature_at(q, "").is_empty() or not MapObjects.at(eng.s, q).is_empty():
			continue
		cells.append(q)
	for q in cells:
		var w := BRK.setup({"k": "wall_section", "pos": q, "under": eng.cell(q), "conc_by": str(c.id), "made": int(eng.s.get("clock", 0))}, "conjured")
		MapObjects.place(eng, w)
		set_wall_ground(eng.s, q, "conjured")
	eng.log_line("  A wall of stone grinds up out of the ground: %d squares (it becomes permanent if %s holds concentration for 10 minutes)." % [cells.size(), eng.nm(c)])

## Wall of Stone's concentration ended (CombatEngine._on_spell_end): permanent after 10 minutes of it, else it crumbles.
static func stone_wall_end(eng: CombatEngine, c: Dictionary) -> void:
	var now := int(eng.s.get("clock", 0))
	var gone := 0
	var kept := 0
	for o in MapObjects.list(eng.s).duplicate():
		if not BRK.is_section(o) or str(o.get("conc_by", "")) != str(c.id):
			continue
		if now - int(o.get("made", now)) >= STONE_WALL_ROUNDS:
			o.erase("conc_by")
			o.erase("made")
			kept += 1
			_record(eng, o)
		else:
			MapObjects.remove(eng, o)
			gone += 1
	if kept > 0:
		eng.log_line("  The wall of stone is permanent now (%d squares)." % kept)
	elif gone > 0:
		eng.log_line("  The wall of stone crumbles away.")

## Changes that run out: Wall of Stone held for its whole duration, lean-tos that fall apart.
static func tick(eng: CombatEngine) -> void:
	var s: Dictionary = eng.s
	var objs = s.get("objects", null)
	if not objs is Array or objs.is_empty():
		return
	var now := int(s.get("clock", 0))
	var ended := {}
	for o in objs.duplicate():
		if str(o.get("k", "")) == "lean_to" and int(o.get("until", 0)) > 0 and now >= int(o.until):
			MapObjects.remove(eng, o)
			if MapStream.enabled(s):
				DetailPaint.record_removed(eng, o.pos)
			eng.log_line("[color=#888]The lean-to falls apart.[/color]")
			continue
		var cid := str(o.get("conc_by", ""))
		if cid == "" or ended.has(cid):
			continue
		var cc := eng.C(cid)
		if cc.is_empty() or str(cc.get("conc", {}).get("spell", "")) != "wall_of_stone":
			ended[cid] = true
			if not cc.is_empty():
				stone_wall_end(eng, cc)
			else:
				for w in objs.duplicate():
					if str(w.get("conc_by", "")) == cid:
						MapObjects.remove(eng, w)
		elif now - int(o.get("made", now)) >= STONE_WALL_ROUNDS:
			ended[cid] = true
			eng.end_concentration(cc, true)   # it ran its whole course: _on_spell_end makes it permanent

# ================================================================ keeping things checked

## A built thing's fields from a map file or the world's square-level edits (MapObjects.from_map).
static func clean_into(o: Dictionary, q: Dictionary) -> void:
	if q.get("built", false):
		o.built = true
	if q.has("team"):
		o.team = str(q.team).left(20)
	if q.get("fortified", false):
		o.fortified = true
	if q.has("dc"):
		o.dc = clampi(int(q.dc), 5, 35)
	match str(o.get("k", "")):
		"lean_to":
			if q.has("until"):
				o.until = int(q.until)
		"build_site":
			o.bp = str(q.get("bp", "hut")) if BLUEPRINTS.has(str(q.get("bp", ""))) else "hut"
			o.side = str(q.get("side", "south")) if str(q.get("side", "")) in ["north", "south", "east", "west"] else "south"
			o.sd = int(q.get("sd", 1))
			var sz := blueprint_size(str(o.bp), str(o.side))
			o.w = sz.x
			o.h = sz.y
			o.need = clampi(int(q.get("need", blueprint_value(str(o.bp)))), 1, 10000000)
			o.done = clampi(int(q.get("done", 0)), 0, int(o.need))
			o.name = str(q.get("name", "Building site")).left(60)
		"stash":
			if q.has("name"):
				o.name = str(q.name).left(40)
		"bridge_span":
			o.under = int(q.get("under", WATER)) if int(q.get("under", WATER)) in [WATER, PIT, FLOOR] else WATER
