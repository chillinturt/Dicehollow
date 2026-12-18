extends RefCounted
## Building I (armory chat 25): a breakable world. Every wall, tree and rock on the map can be damaged and broken by
## the DMG's object rules (DMG p.246-247): Armor Class by material, hit points per 5-ft section, a damage threshold for
## the sturdy ones, immune to poison and psychic damage.
##
## A plain wall square has no object until something hits it: its material comes from what the map draws there (a tree
## or a statue on it, the ground under it, else the map's theme; see material_at), and the first hit makes it a
## "wall_section" object (MapObjects) that keeps its hit points. Broken, it leaves rubble (difficult terrain; a tree
## leaves a stump), and sight, paths, fog and light follow the new square at once.
##
## Rules used:
##   * "Attack Object" (MapObjects obj_smash / obj_shoot / obj_cantrip) aims at wall squares too, up to WALL_REACH ft.
##   * Mason's tools (XGtE p.85, Demolition): a creature proficient with them deals double damage to masonry with its
##     weapon attacks.
##   * Shatter damages any section in its area; spells that ignite flammable objects (Fireball, Burning Hands...) burn
##     wood, trees and hedges. Disintegrate (cast at an object) turns a 10-ft cube of a wall to dust. Earthquake deals
##     50 bludgeoning damage to every structure in its area when cast and at the start of each of the caster's turns;
##     a structure that drops to 0 hit points collapses on whoever stands within 5 ft (DEX save: 5d6 bludgeoning, prone
##     and buried, DC 20 Strength (Athletics) to dig out; half damage and no burial on a success).
##   * Poll: natural rock can be broken, slowly (AC 17, 54 HP per section, damage threshold 10). Poll: buildings never
##     collapse from broken walls, only from Earthquake.
## Lasting changes: on an endless map every break is kept with the world's square-level edits (DetailPaint.record_broken),
## so the broken square, its rubble and a half-broken section come back the same after streaming out and in and after a
## reload. The DM's "Changeable world" switch (state.changeable, on by default) turns it all off: walls can't be
## attacked, spells leave them alone and nothing breaks for good (crates and doors still break as they always have).
## Town property: a party creature that breaks a wall, door or object in a town where a townsperson sees it pays a fine
## for the damage (there is no other crime system yet).

const FLOOR := EngineBase.FLOOR
const WALL := EngineBase.WALL
const DIFFICULT := EngineBase.DIFFICULT

## Materials of a 5-ft wall section: name, AC (DMG p.246), HP and damage threshold (DMG p.247: a Large resilient object
## is 5d10 = 27; a hedge is fragile; natural rock counts double), struct (a building's wall: Earthquake brings it down),
## mason (masonry: mason's tools double), burns (fire that ignites flammable objects damages it), left (the prop left
## when it breaks: "rubble" or "stump"), fine (cp a town charges for breaking it).
const MATS := {
	"wood": {"name": "Timber wall", "ac": 15, "hp": 27, "thr": 0, "struct": true, "burns": true, "left": "rubble", "fine": 500},
	"palisade": {"name": "Log palisade", "ac": 15, "hp": 27, "thr": 0, "struct": true, "burns": true, "left": "rubble", "fine": 500},
	"stone": {"name": "Stone wall", "ac": 17, "hp": 27, "thr": 5, "struct": true, "mason": true, "left": "rubble", "fine": 1000},
	"iron": {"name": "Iron wall", "ac": 19, "hp": 27, "thr": 10, "struct": true, "left": "rubble", "fine": 2500},
	"rock": {"name": "Solid rock", "ac": 17, "hp": 54, "thr": 10, "left": "rubble", "fine": 0},
	"tree": {"name": "Tree", "ac": 15, "hp": 27, "thr": 0, "burns": true, "left": "stump", "fine": 200},
	"hedge": {"name": "Hedge", "ac": 15, "hp": 10, "thr": 0, "burns": true, "left": "stump", "fine": 100},
	"ice": {"name": "Ice ridge", "ac": 13, "hp": 27, "thr": 0, "left": "rubble", "fine": 0},
	# Armory chat 26: banks of packed earth (the DMG lists no earth: as soft as cloth and rope, a Large resilient object).
	"earth": {"name": "Earth bank", "ac": 11, "hp": 27, "thr": 0, "left": "rubble", "fine": 0},
	# Armory chat 27: Wall of Stone (PHB: AC 15, 30 hit points per inch of thickness; a 6-in panel is two squares).
	"conjured": {"name": "Wall of stone", "ac": 15, "hp": 90, "thr": 0, "mason": true, "left": "rubble", "fine": 0},
}
## A map theme's own walls (MapView.THEMES).
const THEME_MAT := {"stone": "stone", "forest": "tree", "cave": "rock", "tavern": "wood", "snow": "ice", "swamp": "tree", "ruins": "stone",
	"badlands": "rock", "village": "hedge", "dwarfhold": "stone", "glade": "tree", "beach": "rock"}
## The wall a ground byte draws (MapGenerator G_*: "wall: ..." in its comments).
const GROUND_MAT := {MapGenerator.G_PLANK: "wood", MapGenerator.G_COBBLE: "stone", MapGenerator.G_DIRT: "palisade", MapGenerator.G_FLAG: "stone",
	MapGenerator.G_GRASS: "hedge", MapGenerator.G_LEAF: "tree", MapGenerator.G_SAND: "rock", MapGenerator.G_ASH: "rock", MapGenerator.G_FUNGUS: "rock",
	MapGenerator.G_CRYSTAL: "rock", MapGenerator.G_BASALT: "rock", MapGenerator.G_FEY: "hedge", MapGenerator.G_TWILIGHT: "hedge",
	MapGenerator.G_SNOW: "ice", MapGenerator.G_ICE: "ice", MapGenerator.G_MUD: "earth"}
## A drawn prop standing on a wall square says what it is.
const PROP_MAT := {"tree": "tree", "palm": "tree", "stalagmite": "rock", "statue": "stone", "pillar": "stone", "well": "stone", "fountain": "stone"}
## How far a wall square can be aimed at (the highlight would light up every wall in a bow's range otherwise).
const WALL_REACH := 60
## Spells whose fire ignites flammable objects (PHB): their damage burns wood, trees and hedges.
const IGNITES := ["fireball", "burning_hands", "delayed_blast_fireball", "fire_storm", "meteor_swarm"]
## Spells that damage any object in their area (Shatter: "a nonmagical object that isn't being worn or carried also
## takes the damage").
const SHATTERS := ["shatter"]
const QUAKE_DMG := 50
const BURY_DC := 20
## Marks kept with a changed square (DetailPaint): 1 rubble, 2 a stump; armory chat 26 (Digging): 3 a filled hole's
## fresh earth, 4 a dug tunnel's floor, 5 mud (Transmute Rock).
const MARK := {"rubble": 1, "stump": 2, "dug_earth": 3, "tunnel": 4, "mud": 5}
## Armory chat 27 (Building): 6 a plank floor, 7 a floor with a roof, 8 a roof (Building.MARK_*).
const MARK_PROP := {1: "rubble", 2: "stump", 3: "dug_earth", 4: "scree", 5: "mud", 6: "", 7: "roof", 8: "roof"}

## The DM's "Changeable world" switch (on by default).
static func on(s: Dictionary) -> bool:
	return bool(s.get("changeable", true))

static func mat(o: Dictionary) -> Dictionary:
	return MATS.get(str(o.get("mat", "stone")), MATS.stone)

static func is_section(o: Dictionary) -> bool:
	return str(o.get("k", "")) == "wall_section"

## What the wall square p is made of, or "" when it can't be broken (not a wall, a finite world's rim, an object stands
## there, the switch is off).
static func material_at(eng: EngineBase, p: Vector2i) -> String:
	var s: Dictionary = eng.s
	if not on(s) or not eng.in_bounds(p) or eng.cell(p) != WALL:
		return ""
	for o in MapObjects.at(s, p):
		if is_section(o):
			return str(o.get("mat", "stone"))
		if MapObjects.cell_of(o) >= 0:
			return ""   # a door, a crate, a signpost: that object is what's there
	var st = s.get("stream", null)
	if st is Dictionary and MapStream.enabled(s) and WorldSpec.on(st):
		var kk := WorldSpec.k(st)
		if not kk.is_empty() and bool(kk.get("finite", false)) and WorldSpec._rim(kk, p + Vector2i(int(st.get("ox", 0)), int(st.get("oy", 0)))):
			return ""   # the edge of a finite world: nothing crosses it
	for pr in s.get("props", []):
		var k := str(pr.get("k", ""))
		if PROP_MAT.has(k) and Rect2i(int(pr.get("x", 0)), int(pr.get("y", 0)), int(pr.get("w", 1)), int(pr.get("h", 1))).has_point(p):
			return str(PROP_MAT[k])
	var g: PackedByteArray = s.get("ground", PackedByteArray())
	var gv := int(g[p.y * int(s.w) + p.x]) if g.size() == int(s.w) * int(s.h) else 0
	if GROUND_MAT.has(gv):
		return str(GROUND_MAT[gv])
	if gv >= MapGenerator.G_BIOME and gv < MapGenerator.G_BIOME + MapGenerator.BIOME_THEMES.size():
		return str(THEME_MAT.get(MapGenerator.BIOME_THEMES[gv - MapGenerator.G_BIOME], "rock"))
	return str(THEME_MAT.get(str(s.get("theme", "stone")), "stone"))

## Fill in a wall section's numbers from its material (keeping hit points it already lost when `keep`).
static func setup(o: Dictionary, m: String, keep := false) -> Dictionary:
	if not MATS.has(m):
		m = "stone"
	var d: Dictionary = MATS[m]
	o.mat = m
	o.ac = int(d.ac)
	o.threshold = int(d.thr)
	o.max_hp = int(d.hp)
	o.hp = clampi(int(o.get("hp", d.hp)), 1, int(d.hp)) if keep else int(d.hp)
	o.cell = WALL
	return o

## The section at wall square p: the object if it was hit before, else a stand-in not on the map yet ("virtual": the
## first hit places it). {} when the square can't be broken.
static func section_at(eng: EngineBase, p: Vector2i) -> Dictionary:
	for o in MapObjects.at(eng.s, p):
		if is_section(o):
			return o if on(eng.s) else {}
	var m := material_at(eng, p)
	if m == "":
		return {}
	var o := {"k": "wall_section", "pos": p, "under": FLOOR, "virtual": true}
	return setup(o, m)

## Put a stand-in section on the map (server): it gets an id and keeps its hit points from now on.
static func materialize(eng: CombatEngine, o: Dictionary) -> Dictionary:
	if not o.get("virtual", false):
		return o
	o.erase("virtual")
	o.erase("id")
	var placed := MapObjects.place(eng, o)
	if not placed.is_empty():
		placed.under = FLOOR
	return placed

## A wall square at p that faces open ground (some side of it isn't wall): what an attack can reach.
static func exposed(eng: EngineBase, p: Vector2i) -> bool:
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var q: Vector2i = p + d
		if eng.in_bounds(q) and eng.cell(q) != WALL:
			return true
	return false

## Wall sections creature c could aim an attack at within rng ft (capped at WALL_REACH) and in line of sight.
static func wall_targets(eng: CombatEngine, c: Dictionary, rng: int) -> Array:
	var out: Array = []
	if not on(eng.s) or not c.has("pos"):
		return out
	var ft := mini(rng if rng > 0 else 5, WALL_REACH)
	var sq := ft / 5 + 1
	var cells: Array = eng.occupied_cells(c)
	for y in range(c.pos.y - sq, c.pos.y + sq + 1):
		for x in range(c.pos.x - sq, c.pos.x + sq + 1):
			var p := Vector2i(x, y)
			if not eng.in_bounds(p) or eng.cell(p) != WALL or not exposed(eng, p) or eng.dist_to_cell(c, p) > ft:
				continue
			if not cells.any(func(q): return eng.los_cells(q, p)):
				continue
			var o := section_at(eng, p)
			if not o.is_empty():
				out.append(o)
	return out

## Damage multiplier for creature c's weapon attack `atk` on object o: mason's tools (XGtE) double it against masonry.
static func mult(c: Dictionary, o: Dictionary, atk: Dictionary) -> int:
	if atk.get("spell_attack", false) or atk.get("siege", false) or not is_section(o) or not mat(o).get("mason", false):
		return 1
	return 2 if "masons_tools" in c.get("tools", []) else 1

# ================================================================ spells

## Wall squares an area's effect reaches: those in `cells` (an area's squares; spells leave out what a wall shields) or
## beside one of its open squares (the wall faces the blast hits).
static func area_walls(eng: EngineBase, cells: Array) -> Array:
	var seen := {}
	var out: Array = []
	for p in cells:
		if not eng.in_bounds(p):
			continue
		if eng.cell(p) == WALL:
			if not seen.has(p):
				seen[p] = true
				out.append(p)
			continue
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var q: Vector2i = p + d
			if not seen.has(q) and eng.in_bounds(q) and eng.cell(q) == WALL:
				seen[q] = true
				out.append(q)
	return out

## Every wall square within ft of square `center` (Earthquake shakes the ground under walls the caster can't see).
## corner: centre is the grid intersection on that square's top-left corner (a point-aimed sphere, DMG p.251).
static func radius_walls(eng: EngineBase, center: Vector2i, ft: int, corner := false) -> Array:
	var out: Array = []
	# Squares within ft the grid way (diagonals 5 ft), so the shaken ground is a square.
	var n := ft / 5
	var hi := n - 1 if corner else n
	for y in range(center.y - n, center.y + hi + 1):
		for x in range(center.x - n, center.x + hi + 1):
			var p := Vector2i(x, y)
			if eng.in_bounds(p) and eng.cell(p) == WALL:
				out.append(p)
	return out

## A damaging area spell `sp` (its rolled damage `parts`) over `cells`: Shatter damages every wall section it reaches,
## fire that ignites flammable objects burns wood, trees and hedges.
static func spell_walls(eng: CombatEngine, c: Dictionary, sp: Dictionary, cells: Array, parts: Array) -> void:
	if not on(eng.s):
		return
	var sid := str(sp.get("id", ""))
	var all := sid in SHATTERS
	if not all and not sid in IGNITES:
		return
	var fire: Array = parts.filter(func(p): return str(p.get("type", "")) == "fire")
	for p in area_walls(eng, cells):
		var o := section_at(eng, p)
		if o.is_empty() or (not all and not mat(o).get("burns", false)):
			continue
		var use: Array = parts if all else fire
		if use.is_empty():
			continue
		o = materialize(eng, o)
		if not o.is_empty():
			MapObjects.damage(eng, o, use, c)

## Earthquake (PHB): 50 bludgeoning damage to every structure in contact with the ground in its area (`cells`); one that
## drops to 0 hit points collapses on whoever is within 5 ft of it.
static func quake(eng: CombatEngine, c: Dictionary, cells: Array, dc: int) -> void:
	if not on(eng.s):
		return
	var fallen: Array = []
	var area := {}
	for p in cells:
		area[p] = true
	for p in cells:
		if not eng.in_bounds(p) or eng.cell(p) != WALL:
			continue
		var o := section_at(eng, p)
		if o.is_empty() or not mat(o).get("struct", false):
			continue
		o = materialize(eng, o)
		if o.is_empty():
			continue
		MapObjects.damage(eng, o, [{"amount": QUAKE_DMG, "type": "bludgeoning"}], c)
		if not o in MapObjects.list(eng.s):
			fallen.append(p)
	# Doors and other built objects in the area shake apart too.
	for o in MapObjects.list(eng.s).duplicate():
		if area.has(o.pos) and MapObjects.destructible(o) and not is_section(o) and int(MapObjects.kind(o).get("cell", -1)) == WALL:
			MapObjects.damage(eng, o, [{"amount": QUAKE_DMG, "type": "bludgeoning"}], c)
			if not o in MapObjects.list(eng.s):
				fallen.append(o.pos)
	if fallen.is_empty():
		return
	eng.log_line("  [color=#ffb347]The quake brings down %d section%s of wall![/color]" % [fallen.size(), "" if fallen.size() == 1 else "s"])
	var hit: Array = []
	for t in eng.all_combatants():
		if not t.has("pos") or not eng.alive(t) or t.get("dead", false) or t in hit:
			continue
		var near := false
		for q in eng.occupied_cells(t):
			for p in fallen:
				if absi(q.x - p.x) <= 1 and absi(q.y - p.y) <= 1:
					near = true
		if near:
			hit.append(t)
	for t in hit:
		var saved: bool = eng.saving_throw(t, "dex", dc, c, {"spell": true})
		var dmg := int(Dice.roll("5d6").total)
		if saved:
			eng.log_line("  %s dodges the falling masonry (DEX save)." % eng.nm(t))
			eng.apply_damage(t, [{"amount": eng.save_dmg(t, "dex", true, dmg), "type": "bludgeoning"}], c, {"spell": true})
			continue
		eng.log_line("  [color=#ffb347]%s is caught under the collapse: knocked prone and buried in rubble.[/color]" % eng.nm(t))
		eng.apply_damage(t, [{"amount": eng.save_dmg(t, "dex", false, dmg), "type": "bludgeoning"}], c, {"spell": true})
		if eng.alive(t) and int(t.get("hp", 0)) > 0:
			if not eng.has_cond(t, "prone"):
				eng.add_effect(t, {"name": "Prone", "cond": "prone", "src": t.id, "rounds": 99, "tick_cid": t.id})
			eng.add_effect(t, {"name": "Buried in rubble", "cond": "restrained", "src": c.get("id", ""), "rounds": 9999, "escape_dc": BURY_DC, "escape_with": ["str"]})

## Disintegrate cast at an object (PHB): a Large or smaller object is gone; a wall loses a 10-ft cube (the 2 × 2 squares
## at p, reaching away from the caster), turned to fine dust (floor, no rubble).
static func disintegrate(eng: CombatEngine, c: Dictionary, o: Dictionary) -> void:
	var p: Vector2i = o.pos
	if not is_section(o):
		var nm := MapObjects.name_of(o)
		eng.log_line("  [color=#9fffb0]The %s turns to a pile of fine grey dust.[/color]" % nm.to_lower())
		o.hp = 0
		MapObjects.destroy(eng, o)
		return
	var dx := 1 if p.x >= c.pos.x else -1
	var dy := 1 if p.y >= c.pos.y else -1
	var n := 0
	for q in [p, p + Vector2i(dx, 0), p + Vector2i(0, dy), p + Vector2i(dx, dy)]:
		var w := section_at(eng, q)
		if w.is_empty():
			continue
		w = materialize(eng, w)
		if w.is_empty():
			continue
		w.dust = true
		w.last_by = str(c.get("id", ""))
		MapObjects.destroy(eng, w)
		n += 1
	eng.log_line("  [color=#9fffb0]%d square%s of wall crumble%s to fine grey dust.[/color]" % [n, "" if n == 1 else "s", "s" if n == 1 else ""])

# ================================================================ lasting changes

## Server: object o broke and its square became `left` (-1: unchanged): kept with the world on an endless map.
static func lasting_break(eng: CombatEngine, o: Dictionary, left: int, mark: int) -> void:
	if not on(eng.s) or not MapStream.enabled(eng.s):
		return
	DetailPaint.record_broken(eng, o.pos, left, mark)

## Server: a wall section took damage but stands: its hit points are kept with the world too.
static func lasting_damage(eng: CombatEngine, o: Dictionary) -> void:
	if not on(eng.s) or not MapStream.enabled(eng.s) or not is_section(o):
		return
	DetailPaint.record_object(eng, o)

# ================================================================ town property

## The town a square of an Adventure map lies in, or Adventure.NO_TOWN.
static func town_at(eng: EngineBase, p: Vector2i) -> Vector2i:
	var s: Dictionary = eng.s
	var st = s.get("stream", null)
	if not st is Dictionary or not MapStream.enabled(s) or not Adventure.on(s):
		return Adventure.NO_TOWN
	var wc := p + Vector2i(int(st.get("ox", 0)), int(st.get("oy", 0)))
	var ck := Vector2i(floori(float(wc.x) / MapStream.CHUNK), floori(float(wc.y) / MapStream.CHUNK))
	return Adventure.town_of(st, ck)

## How far a townsperson notices damage: 60 ft by day, 30 ft at night.
static func notice_ft(s: Dictionary) -> int:
	var h := GameCalendar.hour(s)
	return 60 if h >= 6 and h < 20 else 30

## A townsperson who sees square p, or {}.
static func witness(eng: EngineBase, p: Vector2i) -> Dictionary:
	var ft := notice_ft(eng.s)
	for o in MapObjects.list(eng.s):
		if str(o.get("k", "")) != "npc" or o.get("hidden", false) or Quests.secret_npc(o):
			continue
		if Vector2(o.pos - p).length() * 5.0 > float(ft):
			continue
		if eng.los_cells(o.pos, p):
			return o
	return {}

## A party creature broke o (in a town, in sight of a townsperson): the town fines them the damage, paid from their purse
## (all they have if it isn't enough). Returns the fine in cp (0: nobody saw, or not town property). `noticed`: the town
## already knows (armory chat 26: tunnellers heard at work), so no townsperson has to be in sight.
static func town_fine(eng: CombatEngine, o: Dictionary, noticed := false) -> int:
	var by := eng.C(str(o.get("last_by", "")))
	if by.is_empty() or str(by.get("team", "")) != "party" or o.get("built", false):   # (the party's own building is its own business)
		return 0
	if town_at(eng, o.pos) == Adventure.NO_TOWN:
		return 0
	var cp := int(mat(o).fine) if is_section(o) else (1000 if MapObjects.is_door(o) else 100)
	if cp <= 0:
		return 0
	var who := witness(eng, o.pos) if not noticed else {}
	if who.is_empty() and not noticed:
		return 0
	# A summon or companion's damage is its master's to pay.
	var payer: Dictionary = by
	if str(by.get("kind", "")) != "pc":
		var m := eng.C(str(by.get("summoner", by.get("owner", ""))))
		if not m.is_empty():
			payer = m
	var have := Inventory.wealth_cp(Inventory.coins(payer))
	var paid := mini(have, cp)
	if paid > 0:
		Inventory.pay(payer, paid)
	var fines: Array = eng.s.get("town_fines", [])
	fines.append({"who": str(payer.get("name", "")), "cp": cp, "paid": paid, "what": MapObjects.name_of(o)})
	eng.s.town_fines = fines.slice(-40)
	var nm := Quests.npc_name(who) if not who.is_empty() else ""
	if nm == "":
		nm = "The town watch" if noticed else "A townsperson"
	eng.log_line(("[color=#ffb347]%s heard the digging: %s is fined %s for the damage%s.[/color]" if noticed else "[color=#ffb347]%s saw that and calls the watch: %s is fined %s for the damage%s.[/color]") % [nm, eng.nm(payer), Inventory.fmt_cp(cp),
		"" if paid >= cp else " (and can only pay %s)" % Inventory.fmt_cp(paid)])
	return cp
