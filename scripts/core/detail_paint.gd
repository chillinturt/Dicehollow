class_name DetailPaint
extends RefCounted
## World Painter VI (armory chat 23): square-level detail. The DM edits single squares of the world: terrain (floor,
## wall, difficult, water, pit), doors, traps, lamps, furniture and other objects, whole buildings from StructureBuilder's
## kinds (their insides edited square by square after), NPCs (who may give the game's own quests, or one the DM writes:
## poll), and monster groups (poll: beaten once, gone for good, unless their "back each season" box is ticked).
##
## Edits are sparse diffs replayed over the generated ground (MapStream.chunk -> replay), kept per layer of the world
## (the surface, the Upper and Lower Underdark, the Feywild: the stream's realm picks the layer):
##   root.detail = {"u": a random id, "rev": edit count, "<layer key>": layer}, where root is the world spec (a World
##   Painter world: spec.detail, saved with the world; edits made in play go there too) or, for a stream without a spec
##   (an ordinary Adventure, the DM's endless maps), the stream itself (st.detail).
##   layer = {"c": {"x,y": [value, was]}  terrain edits; "was" is the generated terrain the edit was made over, so an edit
##            whose ground changed since (a land brush, a reroll) is flagged (poll: kept, and flagged); a third value marks
##            a square broken in play (armory chat 25, Breakable): 1 rubble, 2 a stump, drawn over it again on replay;
##            "o": {"x,y": object}  objects placed or changed, in map-file form (MapObjects.from_map) without x / y;
##            "r": {"x,y": 1}  squares whose generated objects are taken away (an object placed there replaces them);
##            "b": {"b<n>": {"k", "st" (style), "q": [x, y], "w", "h", "side", "sd", "bh"}}  buildings: north-west corner,
##            outer size, the wall with the door, their seed, and a hash of the ground they were placed on (flags);
##            "g": {"g<n>": {"q": [x, y], "m": [[mid, count]...], "name", "season"}}  monster groups;
##            "n": the next id number; "ok": ["x,y"...] chunks (planet-local, CHUNK squares) whose warning was waved away}.
## Squares are planet-local, as LandPaint's tiles and PlacePaint's places (world cell - the spec's origin; the endless
## world's origin is 0, 0; a wrapped world's x wraps), so edits stay with the land when the start moves.
## Order of replay: buildings over the generated ground, then terrain edits, then objects taken away and objects placed.
## NPCs are objects (kinds "npc" and "board") with "pid" (their id in the layer), "role" (a quest-giving role of
## Quests.ROLES: their quests come from the nearest town, as that town's own people's do) or "cq" (a quest the DM wrote).
## Monster groups come onto the map with the ground under them (MapStream._fill) the first time only, or again each new
## season while beaten (st.dgrp = {"<layer key>|g<n>": {"at": season number}}).

const CHUNK := 20
const MAX_CELLS := 30000      # terrain edits in one layer
const MAX_OBJS := 3000
const MAX_BLD := 400
const MAX_GRP := 400
const CELLS := [[EngineBase.FLOOR, "Floor"], [EngineBase.WALL, "Wall"], [EngineBase.DIFFICULT, "Difficult"], [EngineBase.WATER, "Water"], [EngineBase.PIT, "Pit / chasm"]]
## Building kinds the DM can place (StructureBuilder.SIZES): [kind, name].
const BUILDINGS := [["house", "House"], ["tavern", "Inn / tavern"], ["shop", "Shop"], ["apothecary", "Apothecary"], ["smithy", "Smithy"], ["temple", "Temple"],
	["chapel", "Chapel"], ["stable", "Stable"], ["tower", "Tower"], ["crypt", "Crypt"], ["guard", "Guardhouse"], ["barracks", "Barracks"]]
const SIDES := [["south", "Door on the south side"], ["north", "Door on the north side"], ["east", "Door on the east side"], ["west", "Door on the west side"]]
const BSIZES := [["small", "Small"], ["medium", "Medium"], ["large", "Large"]]
## What a placed NPC does: a quest-giving role of Quests.ROLES (quests from the nearest town), "custom" (a quest the DM
## writes), or "" (talks only).
const ROLES := [["", "Just talks"], ["board", "Posts bounties (a bounty board)"], ["farmer", "Has beast trouble"], ["innkeeper", "Wants things recovered"],
	["merchant", "Needs parcels carried"], ["custom", "Gives a quest I write"]]
const QUEST_GOALS := [["kill", "Defeat a monster group I placed"], ["speak", "Speak with another NPC I placed"], ["manual", "The DM says when it is done"]]
## Map objects the 🧱 Object tool places (MapObjects.PLACEABLE but NPCs, which have their own tool).
const OBJECTS := ["door", "iron_door", "secret_door", "trap", "lamp", "torch", "chest", "stash", "crate", "barrel", "weak_wall", "cracked_wall",
	"chair", "table_leg", "branch", "rock", "bottle", "pitchfork"]
const NPC_FIELDS := ["name", "title", "greet", "story", "icon", "color"]
const TOWN_REACH := 3          # regions round a placed NPC searched for the town whose quests it gives
const NOQ := -1073741824     # (no square)

static var _idx := {}          # index key -> {"c,c": chunk's edits}
static var _raw := {}          # raw chunk cells, for "was" and the flags
static var _raw_order: Array = []
static var _bstamp := {}       # building record hash -> its stamp

# ================================================================ where edits are kept

## "surface" for "", else the realm id.
static func lkey(layer: String) -> String:
	return "surface" if layer == "" else layer

## The layer stream `st` is in ("" the surface).
static func layer_of(st: Dictionary) -> String:
	return str(st.get("realm", ""))

## Where stream st keeps its detail: its world spec, or itself.
static func holder(st: Dictionary) -> Dictionary:
	return st.spec if WorldSpec.on(st) else st

## The detail of root (a spec or a stream); `create` makes it.
static func root_detail(root: Dictionary, create := false) -> Dictionary:
	var d = root.get("detail", null)
	if d is Dictionary:
		return d
	if not create:
		return {}
	d = {"u": 1 + randi() % 1000000000, "rev": 0}
	root.detail = d
	return d

## Layer `layer`'s edits in root ({} when none; `create` makes them).
static func layer_rec(root: Dictionary, layer: String, create := false) -> Dictionary:
	var d := root_detail(root, create)
	if d.is_empty():
		return {}
	var lv = d.get(lkey(layer), null)
	if lv is Dictionary:
		return lv
	if not create:
		return {}
	lv = {"c": {}, "o": {}, "r": {}, "b": {}, "g": {}, "n": 1}
	d[lkey(layer)] = lv
	return lv

## Whether stream st's world has any detail at all.
static func any(st: Dictionary) -> bool:
	var d = holder(st).get("detail", null)
	return d is Dictionary and d.size() > 2

static func _touch(root: Dictionary) -> void:
	var d := root_detail(root, true)
	d.rev = int(d.get("rev", 0)) + 1
	# Empty layers go.
	for k in d.keys():
		if d[k] is Dictionary:
			var lv: Dictionary = d[k]
			if lv.get("c", {}).is_empty() and lv.get("o", {}).is_empty() and lv.get("r", {}).is_empty() and lv.get("b", {}).is_empty() and lv.get("g", {}).is_empty():
				d.erase(k)

static func key(q: Vector2i) -> String:
	return "%d,%d" % [q.x, q.y]

static func unkey(k: String) -> Vector2i:
	var p := k.split(",")
	return Vector2i(int(p[0]), int(p[1])) if p.size() == 2 else Vector2i.ZERO

## Stream st's planet-local frame: [origin, wrap width (0: none)].
static func frame(st: Dictionary) -> Array:
	var kk := WorldSpec.k(st)
	if kk.is_empty() or not bool(kk.get("bounded", false)):
		return [Vector2i.ZERO, 0]
	return [Vector2i(int(kk.ox), int(kk.oy)), int(kk.Wi) if bool(kk.get("wrap", false)) else 0]

## World cell wc as a planet-local square of stream st's world.
static func to_local(st: Dictionary, wc: Vector2i) -> Vector2i:
	var f := frame(st)
	var q: Vector2i = wc - f[0]
	if int(f[1]) > 0:
		q.x = posmod(q.x, int(f[1]))
	return q

# ================================================================ cleaning (saves, worlds)

static func clean(v) -> Dictionary:
	if not v is Dictionary:
		return {}
	var out := {"u": int(v.get("u", 1 + randi() % 1000000000)), "rev": int(v.get("rev", 0))}
	for lay in WorldSpec.LAYERS:
		var lk := lkey(str(lay[0]))
		var lv = v.get(lk, null)
		if not lv is Dictionary:
			continue
		var rec := clean_layer(lv)
		if not rec.c.is_empty() or not rec.o.is_empty() or not rec.r.is_empty() or not rec.b.is_empty() or not rec.g.is_empty():
			out[lk] = rec
	return out if out.size() > 2 else {}

static func _okkey(k) -> bool:
	var p := str(k).split(",")
	return p.size() == 2 and p[0].is_valid_int() and p[1].is_valid_int()

static func clean_layer(lv: Dictionary) -> Dictionary:
	var out := {"c": {}, "o": {}, "r": {}, "b": {}, "g": {}, "n": maxi(1, int(lv.get("n", 1)))}
	var cv = lv.get("c", {})
	if cv is Dictionary:
		for k in cv:
			var e = cv[k]
			if _okkey(k) and e is Array and e.size() >= 2 and out.c.size() < MAX_CELLS:
				var val := int(e[0])
				if val in [EngineBase.FLOOR, EngineBase.WALL, EngineBase.DIFFICULT, EngineBase.WATER, EngineBase.PIT]:
					out.c[str(k)] = [val, clampi(int(e[1]), 0, 255)]
					if e.size() >= 3 and int(e[2]) >= 1 and int(e[2]) <= 8:
						out.c[str(k)].append(int(e[2]))   # changed in play: rubble, a stump, dug earth... (chats 25-26), a built floor or roof (27)
	var ov = lv.get("o", {})
	if ov is Dictionary:
		for k in ov:
			var o := clean_obj(ov[k])
			if _okkey(k) and not o.is_empty() and out.o.size() < MAX_OBJS:
				out.o[str(k)] = o
	var rv = lv.get("r", {})
	if rv is Dictionary:
		for k in rv:
			if _okkey(k) and out.r.size() < MAX_OBJS:
				out.r[str(k)] = 1
	var bv = lv.get("b", {})
	if bv is Dictionary:
		for id in bv:
			var b := clean_bld(bv[id])
			if not b.is_empty() and out.b.size() < MAX_BLD:
				out.b[str(id).left(12)] = b
	var gv = lv.get("g", {})
	if gv is Dictionary:
		for id in gv:
			var g := clean_grp(gv[id])
			if not g.is_empty() and out.g.size() < MAX_GRP:
				out.g[str(id).left(12)] = g
	var okv = lv.get("ok", null)
	if okv is Array:
		var ok: Array = []
		for k in okv:
			if _okkey(k) and not str(k) in ok:
				ok.append(str(k))
		if not ok.is_empty():
			out.ok = ok.slice(-400)
	return out

## Only plain values (what JSON keeps): an object's map-file form.
static func _plain(v, depth := 0):
	if depth > 6:
		return null
	if v is bool or v is int or v is float:
		return v
	if v is String or v is StringName:
		return str(v).left(3000)
	if v is Array:
		var a: Array = []
		for x in v:
			var y = _plain(x, depth + 1)
			if y != null:
				a.append(y)
		return a.slice(0, 200)
	if v is Dictionary:
		var d := {}
		for k in v:
			var y = _plain(v[k], depth + 1)
			if y != null:
				d[str(k)] = y
		return d
	return null

static func clean_obj(v) -> Dictionary:
	if not v is Dictionary or not MapObjects.KINDS.has(str(v.get("k", ""))):
		return {}
	var o: Dictionary = _plain(v)
	for k in ["id", "pos", "x", "y", "pullers", "nid", "town", "of", "of_at"]:
		o.erase(k)
	if o.has("cq"):
		o.cq = clean_cq(o.cq)
		if o.cq.is_empty():
			o.erase("cq")
	if o.has("fixnid"):
		o.fixnid = str(o.fixnid).left(80)   # a generated NPC the DM changed in play: its own nid (quests point at it) and role
		if o.has("role"):
			o.role = str(o.role).left(20)
	elif o.has("role") and not ROLES.any(func(e): return e[0] == str(o.role)):
		o.erase("role")
	return o

static func clean_cq(v) -> Dictionary:
	if not v is Dictionary:
		return {}
	var out := {"title": str(v.get("title", "A quest")).strip_edges().left(80), "kind": str(v.get("kind", "manual"))}
	if out.title == "":
		out.title = "A quest"
	if not QUEST_GOALS.any(func(e): return e[0] == out.kind):
		out.kind = "manual"
	for k in ["intro", "goal", "done"]:
		if v.has(k):
			out[k] = str(v[k]).strip_edges().left(3000)
	out.gp = clampi(int(v.get("gp", 0)), 0, 1000000)
	out.xp = clampi(int(v.get("xp", 0)), 0, 1000000)
	for k in ["to", "grp"]:
		if str(v.get(k, "")) != "":
			out[k] = str(v[k]).left(12)
	return out

static func _qv(v) -> Vector2i:
	return Vector2i(int(v[0]), int(v[1])) if v is Array and v.size() >= 2 else Vector2i(NOQ, 0)

static func clean_bld(v) -> Dictionary:
	if not v is Dictionary or not BUILDINGS.any(func(e): return e[0] == str(v.get("k", ""))):
		return {}
	var q := _qv(v.get("q", null))
	if q.x == NOQ:
		return {}
	var style := str(v.get("st", "human"))
	if not StructureBuilder.STYLE_MATS.has(style):
		style = "human"
	var side := str(v.get("side", "south"))
	if not side in ["north", "south", "east", "west"]:
		side = "south"
	return {"k": str(v.k), "st": style, "q": [q.x, q.y], "w": clampi(int(v.get("w", 6)), 4, 16), "h": clampi(int(v.get("h", 6)), 4, 16), "side": side,
		"sd": int(v.get("sd", 0)), "bh": int(v.get("bh", 0))}

static func clean_grp(v) -> Dictionary:
	if not v is Dictionary:
		return {}
	var q := _qv(v.get("q", null))
	if q.x == NOQ:
		return {}
	var m: Array = []
	for e in v.get("m", []) if v.get("m", null) is Array else []:
		if e is Array and e.size() >= 2 and not Data.monster(str(e[0])).is_empty():
			m.append([str(e[0]), clampi(int(e[1]), 1, 12)])
	if m.is_empty():
		return {}
	var out := {"q": [q.x, q.y], "m": m.slice(0, 6), "season": bool(v.get("season", false))}
	if str(v.get("name", "")).strip_edges() != "":
		out.name = str(v.name).strip_edges().left(60)
	return out

# ================================================================ the ground the edits are made over

## Stream st's generated chunk (cx, cy) without any detail, its cells (cached).
static func raw_cells(st: Dictionary, cx: int, cy: int) -> PackedByteArray:
	var k := "%d|%d|%s|%d,%d|%d" % [int(st.get("spec_stamp", 0)), int(st.get("set", {}).get("seed", 0)), layer_of(st), cx, cy, int(st.get("gen", 1))]
	if _raw.has(k):
		return _raw[k]
	var cells: PackedByteArray = MapStream.raw_chunk(st, cx, cy).cells
	_raw[k] = cells
	_raw_order.append(k)
	if _raw_order.size() > 96:
		_raw.erase(_raw_order.pop_front())
	return cells

## The generated terrain under planet-local square q of stream st's world.
static func base_at(st: Dictionary, q: Vector2i) -> int:
	var wc: Vector2i = q + frame(st)[0]
	var ck := Vector2i(floori(float(wc.x) / CHUNK), floori(float(wc.y) / CHUNK))
	return int(raw_cells(st, ck.x, ck.y)[(wc.y - ck.y * CHUNK) * CHUNK + (wc.x - ck.x * CHUNK)])

static func _rect_hash(st: Dictionary, r: Rect2i) -> int:
	var vals: Array = []
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			vals.append(base_at(st, Vector2i(x, y)))
	return hash(vals)

# ================================================================ editing (the painter; play, through record_*)

## Paint terrain `v` over planet-local squares qs of layer `layer` (root: the spec or stream that keeps the edits; st:
## the stream whose generated ground they are made over). v < 0: back to generated. Returns how many changed.
static func paint_cells(root: Dictionary, st: Dictionary, layer: String, qs: Array, v: int) -> int:
	var lv := layer_rec(root, layer, v >= 0)
	if lv.is_empty():
		return 0
	var n := 0
	for q in qs:
		var k := key(q)
		if v < 0:
			if lv.c.has(k):
				lv.c.erase(k)
				n += 1
			continue
		var was := int(lv.c[k][1]) if lv.c.has(k) else base_at(st, q)
		if v == was:
			if lv.c.has(k):
				lv.c.erase(k)
				n += 1
		elif lv.c.size() < MAX_CELLS and (not lv.c.has(k) or int(lv.c[k][0]) != v):
			lv.c[k] = [v, was]
			n += 1
	if n > 0:
		_touch(root)
	return n

## Put object `rec` (map-file form: "k" and its settings) on planet-local square q, in place of whatever stood there.
static func put_object(root: Dictionary, layer: String, q: Vector2i, rec: Dictionary) -> bool:
	var o := clean_obj(rec)
	if o.is_empty():
		return false
	var lv := layer_rec(root, layer, true)
	if lv.o.size() >= MAX_OBJS and not lv.o.has(key(q)):
		return false
	if MapObjects.KINDS[str(o.k)].get("npc", false) and str(o.get("pid", "")) == "":
		o.pid = "o%d" % int(lv.n)
		lv.n = int(lv.n) + 1
	lv.o[key(q)] = o
	lv.r[key(q)] = 1
	_touch(root)
	return true

## Take away what stands on planet-local square q: a building there, a monster group within a square, an object (a
## placed one, or the generated one). Returns what went ("building", "group", "object") or "".
static func remove_at(root: Dictionary, layer: String, q: Vector2i, generated := true) -> String:
	var lv := layer_rec(root, layer, generated)
	if lv.is_empty():
		return ""
	var k := key(q)
	if lv.o.has(k):
		lv.o.erase(k)
		_touch(root)
		return "object"
	for id in lv.g:
		if Vector2(_qv(lv.g[id].q) - q).length() <= 1.5:
			lv.g.erase(id)
			_touch(root)
			return "group"
	for id in lv.b:
		if bld_rect(lv.b[id]).has_point(q):
			lv.b.erase(id)
			_touch(root)
			return "building"
	if generated and not lv.r.has(k):
		lv.r[k] = 1
		_touch(root)
		return "object"
	return ""

## A building of kind k on planet-local square q (its north-west corner), "small" / "medium" / "large" (StructureBuilder's
## size range), its door on `side`. Returns its id ("" when there is no room: buildings don't overlap).
static func add_building(root: Dictionary, st: Dictionary, layer: String, q: Vector2i, k: String, style: String, size := "medium", side := "south", sd := 0) -> String:
	if not StructureBuilder.SIZES.has(k):
		return ""
	var sz: Array = StructureBuilder.SIZES[k]
	var f := {"small": 0.0, "medium": 0.5, "large": 1.0}.get(size, 0.5) as float
	var L := int(round(lerpf(float(sz[0]), float(sz[1]), f)))
	var D := int(round(lerpf(float(sz[2]), float(sz[3]), f)))
	var across := side in ["north", "south"]
	var w := L if across else D
	var h := D if across else L
	var r := Rect2i(q, Vector2i(w, h))
	var lv := layer_rec(root, layer, true)
	if lv.b.size() >= MAX_BLD:
		return ""
	for id in lv.b:
		if bld_rect(lv.b[id]).intersects(r):
			return ""
	var id := "b%d" % int(lv.n)
	lv.n = int(lv.n) + 1
	lv.b[id] = clean_bld({"k": k, "st": style, "q": [q.x, q.y], "w": w, "h": h, "side": side, "sd": sd if sd != 0 else 1 + randi() % 1000000000,
		"bh": _rect_hash(st, r)})
	_touch(root)
	return id

static func bld_rect(b: Dictionary) -> Rect2i:
	return Rect2i(_qv(b.q), Vector2i(int(b.w), int(b.h)))

## A monster group on planet-local square q: mons = [[mid, count]...]. Returns its id.
static func add_group(root: Dictionary, layer: String, q: Vector2i, mons: Array, nm := "", season := false) -> String:
	var g := clean_grp({"q": [q.x, q.y], "m": mons, "name": nm, "season": season})
	if g.is_empty():
		return ""
	var lv := layer_rec(root, layer, true)
	if lv.g.size() >= MAX_GRP:
		return ""
	var id := "g%d" % int(lv.n)
	lv.n = int(lv.n) + 1
	lv.g[id] = g
	_touch(root)
	return id

## An NPC on planet-local square q: f = {"name", "title", "greet", "story", "icon", "color", "role", "cq", "k" ("npc" or
## "board")}. Returns its pid.
static func add_npc(root: Dictionary, layer: String, q: Vector2i, f: Dictionary) -> String:
	var rec := {"k": "board" if str(f.get("k", "")) == "board" else "npc"}
	for k in NPC_FIELDS:
		if str(f.get(k, "")) != "":
			rec[k] = str(f[k])
	var role := str(f.get("role", ""))
	if role == "custom":
		rec.cq = clean_cq(f.get("cq", {}))
	elif role != "":
		rec.role = role
	if str(rec.get("name", "")) == "":
		rec.name = "Bounty board" if rec.k == "board" else "Stranger"
	if not put_object(root, layer, q, rec):
		return ""
	return str(layer_rec(root, layer).o[key(q)].get("pid", ""))

## The placed things of a layer, for pickers: [[id, text]] of its NPCs (by pid) or monster groups.
static func npc_list(root: Dictionary, layer: String) -> Array:
	var out: Array = []
	var lv := layer_rec(root, layer)
	for k in lv.get("o", {}):
		var o: Dictionary = lv.o[k]
		if str(o.get("pid", "")) != "":
			out.append([str(o.pid), "%s (%s)" % [str(o.get("name", "?")), k]])
	return out

static func group_list(root: Dictionary, layer: String) -> Array:
	var out: Array = []
	var lv := layer_rec(root, layer)
	for id in lv.get("g", {}):
		out.append([str(id), "%s (%s)" % [group_text(lv.g[id]), key(_qv(lv.g[id].q))]])
	return out

static func group_text(g: Dictionary) -> String:
	if str(g.get("name", "")) != "":
		return str(g.name)
	var bits: Array = []
	for e in g.get("m", []):
		bits.append(("%d× " % int(e[1]) if int(e[1]) > 1 else "") + str(Data.monster(str(e[0])).get("name", e[0])))
	return ", ".join(bits)

## Every edit of chunk-sized square block bk ("x,y", planet-local CHUNK squares) of a layer taken away: terrain, objects,
## buildings anchored there, groups (a ⚠'s Fix).
static func drop_block(root: Dictionary, layer: String, bk: String) -> void:
	var lv := layer_rec(root, layer)
	if lv.is_empty():
		return
	var b := unkey(bk)
	var r := Rect2i(b * CHUNK, Vector2i(CHUNK, CHUNK))
	for part in ["c", "o", "r"]:
		for k in lv[part].keys():
			if r.has_point(unkey(k)):
				lv[part].erase(k)
	for id in lv.b.keys():
		if r.has_point(_qv(lv.b[id].q)):
			lv.b.erase(id)
	_touch(root)

static func wave_block(root: Dictionary, layer: String, bk: String) -> void:
	var lv := layer_rec(root, layer, true)
	var ok: Array = lv.get("ok", [])
	if not bk in ok:
		ok.append(bk)
	lv.ok = ok
	_touch(root)

# ================================================================ replay over the generated ground

## The edits of stream st's layer indexed by world chunk: {"cx,cy": {"c": [[i, v]], "o": [[i, rec, q]], "r": [i],
## "b": [ids], "g": [ids]}} (cached until the next edit).
static func _index(st: Dictionary, lv: Dictionary) -> Dictionary:
	var d := root_detail(holder(st))
	var f := frame(st)
	var ik := "%d|%s|%d|%s|%d" % [int(d.get("u", 0)), lkey(layer_of(st)), int(d.get("rev", 0)), str(f[0]), int(f[1])]
	if _idx.has(ik):
		return _idx[ik]
	var o: Vector2i = f[0]
	var out := {}
	var slot := func(q: Vector2i) -> Array:
		var wc: Vector2i = q + o
		var ck := Vector2i(floori(float(wc.x) / CHUNK), floori(float(wc.y) / CHUNK))
		var ks := key(ck)
		if not out.has(ks):
			out[ks] = {"c": [], "o": [], "r": [], "b": [], "g": []}
		return [out[ks], (wc.y - ck.y * CHUNK) * CHUNK + (wc.x - ck.x * CHUNK)]
	for k in lv.get("c", {}):
		var s: Array = slot.call(unkey(k))
		s[0].c.append([s[1], int(lv.c[k][0]), int(lv.c[k][2]) if lv.c[k].size() >= 3 else 0])
	for k in lv.get("r", {}):
		var s: Array = slot.call(unkey(k))
		s[0].r.append(s[1])
	for k in lv.get("o", {}):
		var s: Array = slot.call(unkey(k))
		s[0].o.append([s[1], lv.o[k], unkey(k)])
	for id in lv.get("g", {}):
		var s: Array = slot.call(_qv(lv.g[id].q))
		s[0].g.append(str(id))
	var ids: Array = lv.get("b", {}).keys()
	ids.sort()
	for id in ids:
		var r := bld_rect(lv.b[id])
		var c0 := Vector2i(floori(float(r.position.x + o.x) / CHUNK), floori(float(r.position.y + o.y) / CHUNK))
		var c1 := Vector2i(floori(float(r.end.x - 1 + o.x) / CHUNK), floori(float(r.end.y - 1 + o.y) / CHUNK))
		for cy in range(c0.y, c1.y + 1):
			for cx in range(c0.x, c1.x + 1):
				var ks := key(Vector2i(cx, cy))
				if not out.has(ks):
					out[ks] = {"c": [], "o": [], "r": [], "b": [], "g": []}
				out[ks].b.append(str(id))
	if _idx.size() > 8:
		_idx.clear()
	_idx[ik] = out
	return out

## The canonical chunk of (cx, cy) in a wrapped world (chunks line up across the date line: the world's width is whole
## regions).
static func _canon_ck(st: Dictionary, cx: int, cy: int) -> Vector2i:
	var f := frame(st)
	if int(f[1]) <= 0:
		return Vector2i(cx, cy)
	var wx := WorldSpec.canonical(st, Vector2i(cx * CHUNK, cy * CHUNK)).x
	return Vector2i(floori(float(wx) / CHUNK), cy)

## Chunk (cx, cy) of stream st (MapStream.raw_chunk's result `res`) with the layer's edits over it.
static func replay(st: Dictionary, res: Dictionary, cx: int, cy: int) -> Dictionary:
	var lv := layer_rec(holder(st), layer_of(st))
	if lv.is_empty():
		return res
	var e: Dictionary = _index(st, lv).get(key(_canon_ck(st, cx, cy)), {})
	if e.is_empty():
		return res
	var out := res.duplicate()
	var cells: PackedByteArray = (res.cells as PackedByteArray).duplicate()
	var ground: PackedByteArray = (res.ground as PackedByteArray).duplicate()
	var props: Array = res.get("props", []).duplicate()
	var labels: Array = res.get("labels", []).duplicate()
	var objs: Array = res.get("objects", []).duplicate()
	var base := Vector2i(cx, cy) * CHUNK
	var cr := Rect2i(base, Vector2i(CHUNK, CHUNK))
	var o: Vector2i = frame(st)[0]
	var wshift := Vector2i(cx, cy) - _canon_ck(st, cx, cy)   # (whole worlds' widths, in chunks)
	var cleared := {}   # chunk-local squares whose generated props and objects go
	# Buildings, over the generated ground.
	for id in e.b:
		var b: Dictionary = lv.b[id]
		var stamp := building_stamp(b)
		var r0: Vector2i = _qv(b.q) + o + wshift * CHUNK - base   # chunk-local corner
		var bw: int = int(stamp.w)
		var bh: int = int(stamp.h)
		for y in bh:
			for x in bw:
				var p := r0 + Vector2i(x, y)
				if p.x < 0 or p.y < 0 or p.x >= CHUNK or p.y >= CHUNK:
					continue
				cells[p.y * CHUNK + p.x] = stamp.cells[y * bw + x]
				ground[p.y * CHUNK + p.x] = stamp.ground[y * bw + x]
				cleared[p] = true
		props = _without(props, cleared)
		for pr in stamp.props:
			var pq := r0 + Vector2i(int(pr.x), int(pr.y))
			if pq.x >= 0 and pq.y >= 0 and pq.x < CHUNK and pq.y < CHUNK:
				var np: Dictionary = pr.duplicate()
				np.x = pq.x
				np.y = pq.y
				props.append(np)
		for l in stamp.labels:
			var lq := Vector2(r0) + Vector2(float(l.x), float(l.y))
			if lq.x >= 0.0 and lq.y >= 0.0 and lq.x < CHUNK and lq.y < CHUNK:
				var nl: Dictionary = l.duplicate()
				nl.x = lq.x
				nl.y = lq.y
				labels.append(nl)
		for dq in stamp.doors:
			var dp := r0 + Vector2i(int(dq.x), int(dq.y))
			if dp.x >= 0 and dp.y >= 0 and dp.x < CHUNK and dp.y < CHUNK:
				objs.append({"k": "door", "x": dp.x, "y": dp.y, "under": EngineBase.FLOOR, "bld": true})
	# Terrain edits.
	var painted := {}
	for c in e.c:
		cells[int(c[0])] = int(c[1])
		var p := Vector2i(int(c[0]) % CHUNK, int(c[0]) / CHUNK)
		painted[p] = true
		cleared[p] = true
	if not painted.is_empty():
		props = _without(props, painted)
	# Squares broken in play keep their rubble or stump (armory chat 25); built floors are planks and roofs show (27).
	for c in e.c:
		if c.size() >= 3 and int(c[2]) > 0:
			var mk := int(c[2])
			if mk in [MapObjects.BLD.MARK_FLOOR, MapObjects.BLD.MARK_FLOOR_ROOF]:
				ground[int(c[0])] = MapGenerator.G_PLANK
			var pk := str(MapObjects.BRK.MARK_PROP.get(mk, "rubble"))
			if pk != "":
				props.append({"k": pk, "x": int(c[0]) % CHUNK, "y": int(c[0]) / CHUNK})
	for i in e.r:
		cleared[Vector2i(int(i) % CHUNK, int(i) / CHUNK)] = true
	objs = objs.filter(func(ob): return bool(ob.get("bld", false)) and not painted.has(Vector2i(int(ob.x), int(ob.y))) \
		or not cleared.has(Vector2i(int(ob.x), int(ob.y))))
	# Objects placed (in place of whatever stood there).
	for oe in e.o:
		var i := int(oe[0])
		var p := Vector2i(i % CHUNK, i / CHUNK)
		var rec: Dictionary = (oe[1] as Dictionary).duplicate(true)
		objs = objs.filter(func(ob): return Vector2i(int(ob.x), int(ob.y)) != p)
		rec.x = p.x
		rec.y = p.y
		rec.dt = true
		var probe := MapObjects.from_map(rec, p)
		var cv := MapObjects.cell_of(probe)
		if cv >= 0:
			if not rec.has("under"):
				rec.under = MapObjects._base_terrain(cells[i])
			cells[i] = cv
		elif MapObjects.KINDS[str(rec.k)].get("npc", false) or MapObjects.is_trap(probe):
			if cells[i] in [EngineBase.WALL, EngineBase.WATER, EngineBase.PIT]:
				cells[i] = EngineBase.FLOOR
		if MapObjects.KINDS[str(rec.k)].get("npc", false):
			_npc_fields(st, rec, oe[2])
		if str(rec.k) == "wall_section" and bool(rec.get("built", false)):
			var wg: int = MapObjects.BLD.wall_ground(str(rec.get("mat", "")))
			if wg >= 0:
				ground[i] = wg
		objs.append(rec)
	# Monster groups (MapStream._fill brings them when their ground comes onto the map).
	if not e.g.is_empty():
		var dg: Array = []
		for id in e.g:
			var g: Dictionary = lv.g[id]
			var wq: Vector2i = _qv(g.q) + o + wshift * CHUNK
			dg.append({"key": "%s|%s" % [lkey(layer_of(st)), id], "q": wq - base, "m": g.m, "name": str(g.get("name", "")), "season": bool(g.get("season", false))})
		out.dgroups = dg
	out.cells = cells
	out.ground = ground
	out.props = props
	out.labels = labels
	out.objects = objs
	return out

static func _without(props: Array, sq: Dictionary) -> Array:
	return props.filter(func(pr):
		for dx in int(pr.get("w", 1)):
			for dy in int(pr.get("h", 1)):
				if sq.has(Vector2i(int(pr.x) + dx, int(pr.y) + dy)):
					return false
		return true)

## A building record drawn on its own: {"w", "h", "cells", "ground", "props", "labels", "doors": [{"x", "y"}]} (cached).
static func building_stamp(b: Dictionary) -> Dictionary:
	var hk := hash(b)
	if _bstamp.has(hk):
		return _bstamp[hk]
	var w := int(b.w)
	var h := int(b.h)
	var g := MapGenerator.new()
	g.s = MapGenerator.defaults_for("town")
	g.s.style = str(b.st)
	g.w = w
	g.h = h
	g.rng.seed = int(b.sd)
	g.cells = PackedByteArray()
	g.cells.resize(w * h)
	g.ground = PackedByteArray()
	g.ground.resize(w * h)
	var mats: Dictionary = StructureBuilder.STYLE_MATS.get(str(b.st), StructureBuilder.STYLE_MATS.human)
	StructureBuilder.building(g, Rect2i(0, 0, w, h), str(b.side), str(b.k), str(b.st), mats)
	var doors: Array = []
	for d in MapObjects.doors_from_props(g):
		doors.append({"x": int(d.x), "y": int(d.y)})
	var out := {"w": w, "h": h, "cells": g.cells, "ground": g.ground, "props": g.props, "labels": g.labels, "doors": doors}
	if _bstamp.size() > 200:
		_bstamp.clear()
	_bstamp[hk] = out
	return out

## A placed NPC's fields that depend on where it stands: its nid (a quest giver's names its town, so its quests come
## from there, as Quests' town people's do), its role and town.
static func _npc_fields(st: Dictionary, rec: Dictionary, q: Vector2i) -> void:
	rec.nid = npc_nid(st, rec, q)
	var town := Quests._town_of_npc({"nid": rec.nid})
	if town != Adventure.NO_TOWN and bool(st.get("adv", false)):
		rec.town = Adventure.town_name(st, town)

static func npc_nid(st: Dictionary, rec: Dictionary, q: Vector2i) -> String:
	if str(rec.get("fixnid", "")) != "":
		return str(rec.fixnid)
	var pid := str(rec.get("pid", "x"))
	var role := str(rec.get("role", ""))
	if role != "" and bool(st.get("adv", false)):
		var town := near_town(st, q + frame(st)[0])
		if town != Adventure.NO_TOWN:
			return "t%d,%d:%s:%s" % [town.x, town.y, role, pid]
	return "pn:%s:%s" % [lkey(layer_of(st)), pid]

## The nearest town (its north-west chunk) to world cell wc, within TOWN_REACH regions, or NO_TOWN.
static func near_town(st: Dictionary, wc: Vector2i) -> Vector2i:
	var best := Adventure.NO_TOWN
	var bd := INF
	var rs := Adventure.REGION * CHUNK
	var r := Vector2i(floori(float(wc.x) / rs), floori(float(wc.y) / rs))
	var cands: Array = [Adventure.first_town(st)] if layer_of(st) == "" else []
	for rx in range(r.x - TOWN_REACH, r.x + TOWN_REACH + 1):
		for ry in range(r.y - TOWN_REACH, r.y + TOWN_REACH + 1):
			cands.append(Adventure.region_town(st, Vector2i(rx, ry)))
	for t in cands:
		if t == Adventure.NO_TOWN:
			continue
		var d := (Quests._town_center(t) - Vector2(wc)).length()
		if d < bd:
			bd = d
			best = t
	return best

## The nid NPC `pid` of stream st's layer answers to ("" when there is none).
static func nid_of(st: Dictionary, pid: String) -> String:
	var lv := layer_rec(holder(st), layer_of(st))
	for k in lv.get("o", {}):
		if str(lv.o[k].get("pid", "")) == pid:
			return npc_nid(st, lv.o[k], unkey(k))
	return ""

static func npc_name_of(st: Dictionary, pid: String) -> String:
	var lv := layer_rec(holder(st), layer_of(st))
	for k in lv.get("o", {}):
		if str(lv.o[k].get("pid", "")) == pid:
			return str(lv.o[k].get("name", ""))
	return ""

# ================================================================ monster groups in play

## The season number of game s (0, 1, 2 ... from the first day: a year has four).
static func season_no(s: Dictionary) -> int:
	return int((GameCalendar.day(s) - 1) / GameCalendar.season_days(s))

## Whether painted group dg (a chunk's "dgroups" entry) comes onto the map now: never before, or (ticked "back each
## season") a new season since it last came and none of it still about.
static func group_due(eng: EngineBase, st: Dictionary, dg: Dictionary) -> bool:
	var rec = st.get("dgrp", {}).get(str(dg.key), null) if st.get("dgrp", null) is Dictionary else null
	if not rec is Dictionary:
		return true
	if not bool(dg.get("season", false)):
		return false
	return season_no(eng.s) > int(rec.get("at", 0)) and not _alive(eng, st, str(dg.key))

static func mark_spawned(st: Dictionary, k: String, season: int) -> void:
	if not st.get("dgrp", null) is Dictionary:
		st.dgrp = {}
	st.dgrp[k] = {"at": season}

## Whether any of painted group `k` is still alive: on the map, or left behind on dropped ground (parked).
static func _alive(eng: EngineBase, st: Dictionary, k: String) -> bool:
	for c in eng.all_combatants():
		if str(c.get("dgrp", "")) == k and not c.get("dead", false) and int(c.get("hp", 0)) > 0:
			return true
	var lists: Array = [st.get("parked", [])]
	if st.get("realms", null) is Dictionary:
		for rv in st.realms.values():
			if rv is Dictionary:
				lists.append(rv.get("parked", []))
	for arr in lists:
		for pe in arr:
			if pe is Dictionary and pe.get("c", null) is Dictionary and str(pe.c.get("dgrp", "")) == k and int(pe.c.get("hp", 0)) > 0 and not pe.c.get("dead", false):
				return true
	return false

## Whether painted group `k` has come and been beaten (a custom quest's "defeat a group I placed").
static func group_cleared(eng: EngineBase, k: String) -> bool:
	var st: Dictionary = eng.s.get("stream", {})
	if not st is Dictionary or not st.get("dgrp", {}).has(k):
		return false
	return not _alive(eng, st, k)

## The members of painted group dg, placed round local square `at` of map s: [{"mid", "pos", "group", "dgrp", "name"?}].
static func group_foes(s: Dictionary, dg: Dictionary, at: Vector2i) -> Array:
	var out: Array = []
	var w := int(s.w)
	var h := int(s.h)
	var taken := {}
	var spots: Array = []
	for dy in range(-5, 6):
		for dx in range(-5, 6):
			var p := at + Vector2i(dx, dy)
			if p.x >= 1 and p.y >= 1 and p.x < w - 1 and p.y < h - 1 and s.cells[p.y * w + p.x] in [EngineBase.FLOOR, EngineBase.DIFFICULT]:
				spots.append(p)
	spots.sort_custom(func(a, b): return Vector2(a - at).length_squared() < Vector2(b - at).length_squared())
	var first := true
	for e in dg.m:
		for n in int(e[1]):
			var m: Dictionary = Data.monster(str(e[0]))
			var sz := maxi(1, int({"large": 2, "huge": 3, "gargantuan": 4}.get(str(m.get("size", "medium")).to_lower(), 1)))
			for p in spots:
				var ok := true
				for ax in sz:
					for ay in sz:
						var pp: Vector2i = p + Vector2i(ax, ay)
						if taken.has(pp) or pp.x >= w or pp.y >= h or not s.cells[pp.y * w + pp.x] in [EngineBase.FLOOR, EngineBase.DIFFICULT]:
							ok = false
				if not ok:
					continue
				for ax in sz:
					for ay in sz:
						taken[p + Vector2i(ax, ay)] = true
				var f := {"mid": str(e[0]), "pos": p, "group": "d:" + str(dg.key), "dgrp": str(dg.key)}
				if first and str(dg.get("name", "")) != "":
					f.name = str(dg.name)
				first = false
				out.append(f)
				break
	return out

# ================================================================ a quest the DM wrote (poll: auto + custom)

## Server: NPC o, placed with a quest the DM wrote, offers it the first time someone talks to it. Returns the quest ({}
## when it has none, or already gave it).
static func custom_offer(s: Dictionary, o: Dictionary) -> Dictionary:
	var cq = o.get("cq", null)
	if not cq is Dictionary or cq.is_empty():
		return {}
	var nid := str(o.get("nid", ""))
	if nid == "" or Quests.list(s).any(func(q): return str(q.get("giver", "")) == nid and bool(q.get("pq", false))):
		return {}
	var st: Dictionary = s.get("stream", {}) if s.get("stream", null) is Dictionary else {}
	var q := {"id": Quests.next_id(s), "kind": "custom", "status": "offered", "giver": nid, "giver_name": Quests.npc_name(o), "pq": true,
		"title": str(cq.get("title", "A quest")), "intro": str(cq.get("intro", "")), "goal": str(cq.get("goal", "")), "done_text": str(cq.get("done", "")),
		"reward": Quests.clean_reward({"gp": int(cq.get("gp", 0)), "xp": int(cq.get("xp", 0)), "items": []}), "town": str(o.get("town", ""))}
	var t := {"kind": "manual"}
	match str(cq.get("kind", "manual")):
		"speak":
			var to := nid_of(st, str(cq.get("to", ""))) if not st.is_empty() else ""
			if to != "":
				t = {"kind": "speak", "to": to, "to_name": npc_name_of(st, str(cq.to))}
		"kill":
			if str(cq.get("grp", "")) != "" and not st.is_empty():
				t = {"kind": "kill", "dgrp": "%s|%s" % [lkey(layer_of(st)), str(cq.grp)]}
	q.target = t
	if str(q.goal) == "":
		q.goal = {"speak": "Speak with %s." % str(t.get("to_name", "them")), "kill": "Defeat them."}.get(str(t.kind), "Do what was asked.")
	return q

# ================================================================ recording the DM's edits in play (poll: both)

## Server: the DM painted terrain `v` over local squares `cells` of an endless map: kept with the world, so the ground
## comes back the same when it streams out and in again.
static func record_cells(eng: EngineBase, cells: Array, v: int) -> void:
	var st = eng.s.get("stream", {})
	if not st is Dictionary or not MapStream.enabled(eng.s):
		return
	var o := Vector2i(int(st.ox), int(st.oy))
	var qs: Array = []
	for p in cells:
		if p is Vector2i:
			qs.append(to_local(st, p + o))
	var root := holder(st)
	paint_cells(root, st, layer_of(st), qs, v)
	# Objects on repainted squares went with the old terrain (Session dm_cells): the placed ones too.
	var lv := layer_rec(root, layer_of(st), true)
	for q in qs:
		lv.o.erase(key(q))
		lv.r[key(q)] = 1
	_touch(root)

## Server: object `obj` (on the map) was placed or changed by the DM: kept with the world.
static func record_object(eng: EngineBase, obj: Dictionary) -> void:
	var st = eng.s.get("stream", {})
	if not st is Dictionary or not MapStream.enabled(eng.s) or not obj.get("pos", null) is Vector2i:
		return
	var rec: Dictionary = MapObjects.to_map([obj])[0]
	# A placed NPC keeps its pid; a generated one (the town's) becomes a placed one with its own.
	var lv := layer_rec(holder(st), layer_of(st))
	var q := to_local(st, obj.pos + Vector2i(int(st.ox), int(st.oy)))
	if not lv.is_empty() and lv.o.has(key(q)) and str(lv.o[key(q)].get("pid", "")) != "":
		rec.pid = lv.o[key(q)].pid
		for k in ["role", "cq"]:
			if lv.o[key(q)].has(k):
				rec[k] = lv.o[key(q)][k]
	elif MapObjects.kind(obj).get("npc", false) and str(obj.get("nid", "")) != "" and not str(obj.nid).begins_with("pn:"):
		rec.fixnid = str(obj.nid)
	elif not lv.is_empty() and lv.o.has(key(q)) and lv.o[key(q)].has("fixnid"):
		rec.fixnid = lv.o[key(q)].fixnid
	put_object(holder(st), layer_of(st), q, rec)

## Server: something on local square p broke in play (armory chat 25, Breakable): the square became terrain v (-1: as it
## was) with mark 1 (rubble) or 2 (a stump) drawn on it, and whatever stood there (a wall section, a crate, a door) is
## gone: kept with the world, so it is the same when the ground streams back in and after a reload.
static func record_broken(eng: EngineBase, p: Vector2i, v: int, mark := 0) -> void:
	var st = eng.s.get("stream", {})
	if not st is Dictionary or not MapStream.enabled(eng.s):
		return
	var root := holder(st)
	var layer := layer_of(st)
	var q := to_local(st, p + Vector2i(int(st.ox), int(st.oy)))
	var k := key(q)
	var lv := layer_rec(root, layer, true)
	if v >= 0:
		var was := int(lv.c[k][1]) if lv.c.has(k) else base_at(st, q)
		if lv.c.size() < MAX_CELLS or lv.c.has(k):
			lv.c[k] = [v, was, mark] if mark > 0 else [v, was]
	lv.o.erase(k)
	lv.r[k] = 1
	_touch(root)

## Server: the DM took away the object on local square p.
static func record_removed(eng: EngineBase, p: Vector2i) -> void:
	var st = eng.s.get("stream", {})
	if not st is Dictionary or not MapStream.enabled(eng.s):
		return
	var root := holder(st)
	var q := to_local(st, p + Vector2i(int(st.ox), int(st.oy)))
	var lv := layer_rec(root, layer_of(st), true)
	lv.o.erase(key(q))
	lv.r[key(q)] = 1
	_touch(root)

# ================================================================ the painter's warnings (poll: kept, and flagged)

## ⚠ for every chunk-sized block of stream st's layer whose generated ground changed under its edits since they were
## made: [{"kind": "detail", "at": Vector2 world, "why", "serious": false, "layer", "bk", "name"}] (at most `cap` blocks
## looked at).
static func flags(st: Dictionary, cap := 80) -> Array:
	var out: Array = []
	var lv := layer_rec(holder(st), layer_of(st))
	if lv.is_empty():
		return out
	var ok: Array = lv.get("ok", [])
	var o: Vector2i = frame(st)[0]
	var blocks := {}
	for k in lv.get("c", {}):
		var q := unkey(k)
		var bk := key(Vector2i(floori(float(q.x) / CHUNK), floori(float(q.y) / CHUNK)))
		if not blocks.has(bk):
			blocks[bk] = []
		blocks[bk].append(k)
	var seen := 0
	for bk in blocks:
		if bk in ok:
			continue
		seen += 1
		if seen > cap:
			break
		var moved := 0
		for k in blocks[bk]:
			if base_at(st, unkey(k)) != int(lv.c[k][1]):
				moved += 1
		if moved > 0:
			out.append({"kind": "detail", "at": Vector2(unkey(bk) * CHUNK + o) + Vector2(CHUNK, CHUNK) * 0.5, "serious": false, "layer": layer_of(st), "bk": bk,
				"name": "your square edits", "why": "The ground under %d of your square edits here has changed since you made them (they still apply over it)." % moved})
	for id in lv.get("b", {}):
		var b: Dictionary = lv.b[id]
		var r := bld_rect(b)
		var bq: Vector2i = _qv(b.q)
		var bk := key(Vector2i(floori(float(bq.x) / CHUNK), floori(float(bq.y) / CHUNK)))
		if bk in ok or seen > cap:
			continue
		seen += 1
		if int(b.get("bh", 0)) != 0 and _rect_hash(st, r) != int(b.bh):
			out.append({"kind": "detail", "at": Vector2(r.get_center() + o), "serious": false, "layer": layer_of(st), "bk": bk, "name": "the %s" % _bname(str(b.k)),
				"why": "The ground under your %s has changed since you placed it (it still stands)." % _bname(str(b.k))})
	return out

static func _bname(k: String) -> String:
	for e in BUILDINGS:
		if e[0] == k:
			return str(e[1]).to_lower()
	return k

## Undo records (LandPaint.History): the whole layer's detail before and after.
static func snapshot(root: Dictionary, layer: String) -> Dictionary:
	return (layer_rec(root, layer) as Dictionary).duplicate(true)

static func undo_rec(root: Dictionary, layer: String, before: Dictionary) -> Dictionary:
	var after := snapshot(root, layer)
	if hash(after) == hash(before):
		return {}
	return {"tool": "detail", "layer": layer, "old": before, "new": after}

## Put an undo record's side `which` ("old" / "new") back.
static func put(rec: Dictionary, root: Dictionary, which: String) -> void:
	var d := root_detail(root, true)
	var v: Dictionary = rec[which]
	if v.is_empty():
		d.erase(lkey(str(rec.get("layer", ""))))
	else:
		d[lkey(str(rec.get("layer", "")))] = v.duplicate(true)
	_touch(root)
	if d.size() <= 2:
		root.erase("detail")
