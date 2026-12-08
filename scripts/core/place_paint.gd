class_name PlacePaint
extends RefCounted
## World Painter IV (armory chat 21): places & routes. The DM places the things that make a world feel lived in:
## settlements (people, size, name, walls), regions kept free of towns, roads (routed from town to town like the
## generator's, or drawn freehand), rivers (traced downhill from a spring, or forced along a drawn path), lairs (who
## holds them, or the danger picks; poll: above the land's danger is allowed, with a warning), minor sites (a shrine and
## its god, a watchtower, a roadside inn...), landmarks, caves (a gnome mine: a mouth in the rock, caves, a way on
## down), gates (a way down to the Underdark, deep stairs, a fairy ring; a grove ring comes with a giant tree, a
## moon-gate with an elf town), and new names for the land. Anything generated can be kept through later rerolls
## (Keep: it is copied into the paint as it stands). Lakes and coasts are the 🌊 Water brush's (LandPaint).
##
## Places are kept in the world spec beside the land paint (spec.paint.places = {"p<n>": record}), in planet-local
## squares (world - the spec's origin, as LandPaint's tiles), so they stay with the land when the start moves. A record
## is {"k": kind, "q": [x, y], ...}: see clean_rec. "lock": kept from the generator; "ok": its warning waved away.
## The generator asks this file first wherever it places something (Adventure._place_town through LandPaint's town
## pins, Lairs._place, Sites._place, Landmarks._place, Adventure._place_pocket, Realms / Feywild crossings, the river
## world, the road network, region names, WorldSpec.seats); a painted thing pushes generated ones of other kinds out of
## its region, as the generator's own things keep apart. Everything is worked out once per spec stamp (WorldSpec.k).
## Changes are whole-paint undo records (LandPaint.whole / put / History).
##
## Armory chat 22 (World Painter V): the realms beside the surface have places of their own, kept in their own paint
## (spec.realm[layer].paint.places, LandPaint.layer_sp): cities of the drow, duergar and deep gnomes below; satyr,
## forest gnome and fairy towns, unicorn glades and hag markets in the Feywild; lairs, regions kept free of towns and
## names in both. The readers below answer for the realm the stream is in. Crossings are one thing on both layers (poll:
## both ends move together), so gates stay in the surface's places whichever layer the DM placed them from, and so
## does a Feywild court seat (poll: placing a court stamps a surface elf town, its moon-gate between them; "court" the
## season it keeps, "cname" the court's own name).

const MAX := 600            # places in one world
const MAX_PTS := 400        # points in one drawn road or river
## Tool id -> [button, what it does]
const TOOLS := [
	["town", "🏘 Town", "Stamp a village, town or city: its people, size, name and walls"],
	["notown", "🚫 No town", "Keep the generator from putting a town in the region you click"],
	["road", "🛣 Road", "A road: from town to town (click one town, then the other), or freehand (drag it)"],
	["river", "〰 River", "A river: downhill from a spring (click high ground), or along your path (drag it)"],
	["lair", "🐉 Lair", "A lair: pick who holds it, or let the land's danger pick"],
	["site", "⛺ Site", "A minor site: a shrine and its god, a watchtower, standing stones, a roadside inn…"],
	["landmark", "🗿 Landmark", "A giant tree, a broken wizard's tower, a volcano, a waterfall or a fallen colossus"],
	["cave", "⛏ Cave", "A gnome mine: a cave mouth in the rock, the caves behind it and a way on down"],
	["gate", "🌀 Gate", "A way down to the Underdark, deep stairs, a fairy ring, a grove ring or a moon-gate"],
	["name", "🏷 Name", "Give the land you click a name of your own"],
	["pick", "👆 Pick", "Click a place: remove it, keep it through rerolls, or rename it"],
]
const KINDS := ["town", "notown", "road", "river", "lair", "site", "landmark", "cave", "gate", "name"]
const SITE_KINDS := [["shrine", "Wayside shrine"], ["watchtower", "Ruined watchtower"], ["stones", "Standing stones"], ["farmstead", "Abandoned farmstead"],
	["caravan", "Wrecked caravan"], ["campsite", "Sheltered campsite"], ["hermit", "Hermit's glade"], ["pedlar", "Pedlar's pitch"], ["den", "Monster den"],
	["toll", "Bandit toll"], ["way_inn", "Roadside inn (on a road)"], ["way_shrine", "Milestone shrine (on a road)"]]
const GATE_KINDS := [["down", "Way down (to the Upper Underdark)"], ["stairs", "Deep stairs (Upper to Lower Underdark)"], ["ring", "Fairy ring (to the Feywild)"],
	["grove", "Grove ring (a giant tree, its ring beside it)"], ["moongate", "Moon-gate (an elf town, its gate in the middle)"]]
const SIZES := [["", "Any size"], ["village", "Village"], ["town", "Town"], ["city", "City"]]
const WALLS := [["auto", "Walls as its people build them"], ["on", "A town wall"], ["off", "No wall"]]
const ROAD_MODES := [["link", "Town to town"], ["path", "Freehand"]]
const RIVER_MODES := [["trace", "Downhill from a spring"], ["path", "Along my path"]]
const ICON := {"town": "🏘", "notown": "🚫", "road": "🛣", "river": "〰", "lair": "🐉", "site": "⛺", "landmark": "🗿", "cave": "⛏", "gate": "🌀", "name": "🏷",
	"court": "🌙"}
## Armory chat 22: the place tools of the realms (ids as TOOLS; "court" stamps a court seat).
const UNDER_TOOLS := [
	["town", "🏙 City", "A city of the drow, the duergar or the deep gnomes: its people, size and name"],
	["notown", "🚫 No city", "Keep the generator from putting a city in the region you click"],
	["lair", "🐉 Lair", "A lair: pick who holds it, or let the danger pick"],
	["gate", "🌀 Stair", "A way down from the surface, or deep stairs on down: its other end opens on the same spot"],
	["name", "🏷 Name", "Give the caves you click a name of your own"],
	["pick", "👆 Pick", "Click a place: remove it, move it, keep it through rerolls, or rename it"],
]
const FEY_TOOLS := [
	["town", "🏘 Town", "A satyr, forest gnome or fairy town: its people, size and name"],
	["court", "🌙 Court", "An eladrin court and its season: an elf town stands on the same spot in the world, a moon-gate between them"],
	["notown", "🚫 No town", "Keep the generator from putting a town in the region you click"],
	["lair", "🐉 Lair", "A lair: pick who holds it, or let the danger pick"],
	["site", "🦄 Site", "A unicorn's glade, a hag's market, standing stones, a hermit…"],
	["gate", "🍄 Ring", "A fairy ring: its other end opens on the same spot in the world"],
	["name", "🏷 Name", "Give the land you click a name of your own"],
	["pick", "👆 Pick", "Click a place: remove it, move it, keep it through rerolls, or rename it"],
]
const FEY_SITE_KINDS := [["unicorn", "Unicorn's glade"], ["hag_market", "Hag's market"], ["stones", "Standing stones"], ["hermit", "Hermit's glade"],
	["campsite", "Sheltered campsite"], ["den", "Monster den"]]
const SEASON_KINDS := [["spring", "Court of Spring"], ["summer", "Court of Summer"], ["autumn", "Court of Autumn"], ["winter", "Court of Winter"]]
## The place kinds each layer keeps in its own paint (gates and courts go to the surface's).
const LAYER_KINDS := {"underdark": ["town", "notown", "lair", "name"], "deep": ["town", "notown", "lair", "name"],
	"feywild": ["town", "notown", "lair", "site", "name"]}
## The gate kinds a layer's 🌀 tool places (in the surface's places), and the far end each opens on.
const LAYER_GATES := {"": ["down", "stairs", "ring"], "underdark": ["down", "stairs"], "deep": ["stairs"], "feywild": ["ring"]}

## The place tools of layer `layer`.
static func tools_for(layer: String) -> Array:
	if Realms.is_under(layer):
		return UNDER_TOOLS
	if layer == "feywild":
		return FEY_TOOLS
	return TOOLS

## The gate kinds layer `layer`'s gate tool offers: [[kind, label]].
static func gate_kinds_for(layer: String) -> Array:
	if layer == "":
		return GATE_KINDS
	return GATE_KINDS.filter(func(e): return e[0] in LAYER_GATES.get(layer, []))

## The peoples who may build a stamped town on layer `layer`.
static func peoples_for(layer: String) -> Array:
	if layer == "":
		return peoples()
	return TownPeoples.ids_in(layer).filter(func(id): return id != "eladrin" or layer != "feywild")   # (eladrin: a court, the 🌙 tool)

static func site_kinds_for(layer: String) -> Array:
	return FEY_SITE_KINDS if layer == "feywild" else SITE_KINDS

static func tool_text(id: String) -> String:
	for t in TOOLS + UNDER_TOOLS + FEY_TOOLS:
		if t[0] == id:
			return t[1]
	return id

static func peoples() -> Array:
	return TownPeoples.ids_for(Adventure.GEN)

static func deities() -> Array:
	var out: Array = NameGen.DEITY_ALIGN.keys()
	out.sort()
	return out

# ================================================================ the stored form

static func _str(v, n := 40) -> String:
	return str(v).strip_edges().substr(0, n)

static func _pt(v):
	if v is Array and v.size() >= 2:
		return [int(round(float(v[0]))), int(round(float(v[1])))]
	return null

static func _pts(v) -> Array:
	var out: Array = []
	if v is Array:
		for p in v:
			var q = _pt(p)
			if q != null and (out.is_empty() or out[-1] != q):
				out.append(q)
			if out.size() >= MAX_PTS:
				break
	return out

## A clean copy of saved places ({} when none) of layer `layer` ("" the surface).
static func clean(v, layer := "") -> Dictionary:
	var out := {}
	if not v is Dictionary:
		return out
	var keys: Array = v.keys().map(func(x): return str(x))
	keys.sort_custom(func(a, b): return _num(a) < _num(b))
	for k in keys:
		if not v[k] is Dictionary or not k.begins_with("p") or not k.substr(1).is_valid_int():
			continue
		var r := clean_rec(v[k], layer)
		if not r.is_empty():
			out[k] = r
		if out.size() >= MAX:
			break
	return out

static func _num(id: String) -> int:
	return int(id.substr(1)) if id.substr(1).is_valid_int() else 0

## One record, checked: {} when it isn't one.
##   town: "people" ("" = the generator's pick), "size" ("" or village / town / city), "name", "walls" (auto / on / off), "seat"
##   notown; name: "name"; cave: "cw" (2 or 3 chunks wide), "name" (the clan)
##   lair: "kind" ("" = the danger picks, or a Lairs.KINDS id), "lvl" (0 = the land's danger), "name"
##   site: "kind" (SITE_KINDS), "deity" (a shrine's god, "" = random), "name", "seat"
##   landmark: "kind" (Landmarks.KINDS), "name", "seat"; gate: "kind" (down / stairs / ring)
##   road: "mode" (link: "a", "b" town middles; path: "pts"); river: "mode" (trace: from "q"; path: "pts")
##   (armory chat 22) a surface town's "court": the Feywild court seat over it (a season, people elf), "cname" its name
static func clean_rec(v, layer := "") -> Dictionary:
	if not v is Dictionary:
		return {}
	var k := str(v.get("k", ""))
	var q = _pt(v.get("q", null))
	if not k in KINDS or q == null:
		return {}
	if layer != "" and not k in LAYER_KINDS.get(layer, []):
		return {}
	var out := {"k": k, "q": q}
	if bool(v.get("lock", false)):
		out.lock = true
	if bool(v.get("ok", false)):
		out.ok = true
	match k:
		"town":
			var pp := str(v.get("people", ""))
			out.people = pp if pp in peoples_for(layer) else ""
			var sz := str(v.get("size", ""))
			out.size = sz if sz in ["village", "town", "city"] else ""
			out.name = _str(v.get("name", ""))
			var wl := str(v.get("walls", "auto"))
			out.walls = wl if wl in ["auto", "on", "off"] else "auto"
			out.seat = _seat_ok(str(v.get("seat", "")), "city") if layer == "" else ""
			if out.seat != "":
				out.size = "city"   # (a city's leader offers the artifact's questline)
			var ct := str(v.get("court", ""))
			if layer == "" and ct in Feywild.SEASONS:
				out.court = ct
				out.people = "elf"   # (poll: a court seat stands over an elf town, a moon-gate between them)
				out.cname = _str(v.get("cname", ""))
		"name":
			out.name = _str(v.get("name", ""))
			if out.name == "":
				return {}
		"cave":
			out.cw = 3 if int(v.get("cw", 2)) >= 3 else 2
			out.name = _str(v.get("name", ""), 24)
		"lair":
			var lk := str(v.get("kind", ""))
			out.kind = lk if Lairs.KINDS.has(lk) else ""
			out.lvl = clampi(int(v.get("lvl", 0)), 0, Adventure.MAX_DANGER)
			out.name = _str(v.get("name", ""))
		"site":
			var sk := str(v.get("kind", "campsite"))
			out.kind = sk if site_kinds_for(layer).any(func(e): return e[0] == sk) else "campsite"
			var dt := str(v.get("deity", ""))
			out.deity = dt if NameGen.DEITY_ALIGN.has(dt) else ""
			out.name = _str(v.get("name", ""))
			out.seat = _seat_ok(str(v.get("seat", "")), "shrine") if out.kind == "shrine" and layer == "" else ""
		"landmark":
			var mk := str(v.get("kind", "giant_tree"))
			out.kind = mk if Landmarks.KINDS.has(mk) else "giant_tree"
			out.name = _str(v.get("name", ""))
			out.seat = _seat_ok(str(v.get("seat", "")), "tower") if out.kind == "broken_tower" else ""
		"gate":
			var gk := str(v.get("kind", "down"))
			out.kind = gk if gk in ["down", "stairs", "ring"] else "down"
		"road":
			out.mode = "path" if str(v.get("mode", "")) == "path" else "link"
			if out.mode == "link":
				var a = _pt(v.get("a", null))
				var b = _pt(v.get("b", null))
				if a == null or b == null or a == b:
					return {}
				out.a = a
				out.b = b
			else:
				out.pts = _pts(v.get("pts", []))
				if out.pts.size() < 2:
					return {}
		"river":
			out.mode = "path" if str(v.get("mode", "")) == "path" else "trace"
			if out.mode == "path":
				out.pts = _pts(v.get("pts", []))
				if out.pts.size() < 2:
					return {}
	return out

static func _seat_ok(art: String, seat: String) -> String:
	return art if Inventory.AF.SEATS.has(art) and str(Inventory.AF.SEATS[art].seat) == seat else ""

## The artifacts place kind `seat` ("city", "tower", "shrine") may offer, that fit `people` (a city's) or `align`
## (a shrine god's "good" / "evil"): [[id, name]].
static func seat_choices(seat: String, people := "", align := "") -> Array:
	var out: Array = [["", "No artifact"]]
	for id in Inventory.AF.SEATS:
		var row: Dictionary = Inventory.AF.SEATS[id]
		if str(row.seat) != seat:
			continue
		if seat == "city" and not people in row.get("people", []):
			continue
		if seat == "shrine" and str(row.get("align", "")) != align:
			continue
		out.append([id, "Artifact quest: " + str(id).replace("_", " ").capitalize()])
	return out

static func deity_kind(deity: String) -> String:
	return Inventory.AF._kind_of(str(NameGen.DEITY_ALIGN.get(deity, ""))) if deity != "" else ""

# ================================================================ editing (the World Painter)

static func places_of(sp: Dictionary) -> Dictionary:
	var pv = sp.get("paint", null)
	return pv.get("places", {}) if pv is Dictionary else {}

## The paint of spec sp with record `rec` added (others in the same slot taken away: one town, lair, cave or gate of
## a kind a region, one landmark a landmark cell, one site a chunk, one name a spot). Returns [new paint, new id].
static func with_added(sp: Dictionary, rec: Dictionary) -> Array:
	var pv: Dictionary = (sp.get("paint", {}) as Dictionary).duplicate(true) if sp.get("paint", null) is Dictionary else {}
	var pl: Dictionary = pv.get("places", {})
	var r := clean_rec(rec, str(sp.get("layer", "")))
	if r.is_empty():
		return [pv, ""]
	for id in pl.keys():
		if _same_slot(pl[id], r):
			pl.erase(id)
		elif str(r.get("seat", "")) != "" and str(pl[id].get("seat", "")) == str(r.seat):
			pl[id].seat = ""   # (each artifact is offered from one place a world)
	var n := 0
	for id in pl:
		n = maxi(n, _num(str(id)))
	n = maxi(n, int(pv.get("pn", 0)))
	var nid := "p%d" % (n + 1)
	pl[nid] = r
	pv.places = pl
	pv.pn = n + 1
	return [pv, nid]

static func _same_slot(a: Dictionary, b: Dictionary) -> bool:
	var ka := str(a.k)
	var kb := str(b.k)
	var qa := Vector2(a.q[0], a.q[1])
	var qb := Vector2(b.q[0], b.q[1])
	var R := float(WorldSpec.REGION_SQ)
	var ra := Vector2i((qa / R).floor())
	var rb := Vector2i((qb / R).floor())
	if ka in ["town", "notown"] and kb in ["town", "notown"]:
		return ra == rb
	if ka != kb:
		return false
	match ka:
		"lair", "cave":
			return ra == rb
		"gate":
			return ra == rb and str(a.kind) == str(b.kind)
		"landmark":
			return Landmarks.cell_of_region(ra) == Landmarks.cell_of_region(rb)
		"site":
			return Vector2i((qa / MapStream.CHUNK).floor()) == Vector2i((qb / MapStream.CHUNK).floor())
		"name":
			return qa.distance_to(qb) < 40.0
	return false

## The paint of spec sp without place `id`.
static func with_removed(sp: Dictionary, id: String) -> Dictionary:
	var pv: Dictionary = (sp.get("paint", {}) as Dictionary).duplicate(true) if sp.get("paint", null) is Dictionary else {}
	var pl: Dictionary = pv.get("places", {})
	pl.erase(id)
	if pl.is_empty():
		pv.erase("places")
	else:
		pv.places = pl
	return pv

## The paint of spec sp with field `key` of place `id` set to `val`.
static func with_field(sp: Dictionary, id: String, key: String, val) -> Dictionary:
	var pv: Dictionary = (sp.get("paint", {}) as Dictionary).duplicate(true) if sp.get("paint", null) is Dictionary else {}
	var pl: Dictionary = pv.get("places", {})
	if pl.has(id):
		var r: Dictionary = pl[id]
		r[key] = val
		var c := clean_rec(r, str(sp.get("layer", "")))
		if not c.is_empty():
			pl[id] = c
	return pv

## Make spec sp's paint `after` as one undoable change: the record for LandPaint.History (already applied).
static func commit(sp: Dictionary, after: Dictionary) -> Dictionary:
	var rec := LandPaint.whole(sp, after)
	LandPaint.put(rec, sp, "new")
	return rec

# ================================================================ worked out once per spec (LandPaint.build)

## The places' worked-out form ({} without places): {"wrap", "W", "ox", "oy", "town": {region: pin}, "lair": {region:
## rec}, "cave", "gate": {region: [recs]}, "landmark": {region: rec}, "site": {chunk: rec}, "way": {chunk: rec},
## "river": [recs], "road": [recs], "name": [recs], "all": [recs]}; each rec carries "id" and "w" (its world point,
## in the canonical copy of a wrapped world).
static func build(places, ox: int, oy: int, W: float, wraps: bool) -> Dictionary:
	if not places is Dictionary or places.is_empty():
		return {}
	var out := {"wrap": wraps and W > 0.0, "W": W, "ox": ox, "oy": oy, "town": {}, "lair": {}, "cave": {}, "gate": {}, "landmark": {}, "site": {}, "way": {},
		"river": [], "road": [], "name": [], "all": []}
	var o := Vector2(ox, oy)
	var C := MapStream.CHUNK
	var R := Adventure.REGION
	var ids: Array = places.keys()
	ids.sort_custom(func(a, b): return _num(str(a)) < _num(str(b)))
	for id in ids:
		var r: Dictionary = (places[id] as Dictionary).duplicate(true)
		r.id = str(id)
		var q := Vector2(r.q[0], r.q[1])
		if out.wrap:
			q.x = fposmod(q.x, W)
		var w := q + o
		r.w = w
		out.all.append(r)
		var reg := Adventure._region_of(Adventure._chunk_of(w))
		match str(r.k):
			"town", "notown":
				var pin := {"stamped": true, "id": r.id, "land": "", "people": "", "size": "", "name": "", "walls": "auto", "seat": ""}
				if r.k == "notown":
					pin.t = Adventure.NO_TOWN
				else:
					# The 2 × 2 chunks whose middle is nearest the click, kept inside the region (as the generator's are).
					var c := Vector2i(roundi((w.x - C) / C), roundi((w.y - C) / C))
					c.x = clampi(c.x, reg.x * R, reg.x * R + R - 2)
					c.y = clampi(c.y, reg.y * R, reg.y * R + R - 2)
					pin.t = c
					for f in ["people", "size", "name", "walls", "seat", "court", "cname"]:
						pin[f] = r.get(f, pin.get(f, ""))
				out.town[reg] = pin
			"lair", "cave", "landmark":
				out[r.k][reg] = r
			"gate":
				if not out.gate.has(reg):
					out.gate[reg] = []
				out.gate[reg] = out.gate[reg].filter(func(x): return str(x.kind) != str(r.kind))
				out.gate[reg].append(r)
			"site":
				out["way" if str(r.kind).begins_with("way_") else "site"][Adventure._chunk_of(w)] = r
			"river", "road":
				for key in ["pts", "a", "b"]:
					if r.has(key):
						r["w" + key] = _world_pts(r[key] if key == "pts" else [r[key]], o, out.wrap, W)
				out[r.k].append(r)
			"name":
				out.name.append(r)
	return out

static func _world_pts(pts: Array, o: Vector2, wraps: bool, W: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in pts:
		var q := Vector2(p[0], p[1])
		if wraps and not out.is_empty():
			# (A drawn line keeps going the short way round a wrapped world.)
			var prev: Vector2 = out[out.size() - 1] - o
			q.x += round((prev.x - q.x) / W) * W
		elif wraps:
			q.x = fposmod(q.x, W)
		out.append(q + o)
	return out

# ================================================================ reading the places (the generator calls these)

## The places' worked-out form for the layer stream st is in ({} when it has none): armory chat 22.
static func _pp(st: Dictionary) -> Dictionary:
	var realm := str(st.get("realm", ""))
	if realm == "":
		return _ps(st)
	var pd := WorldSpec.layer_paint(st, realm)
	if pd.is_empty():
		return pd
	return pd.get("places", {})

## The surface's places, whatever layer stream st is in (gates, court seats and the river world live there).
static func _ps(st: Dictionary) -> Dictionary:
	var kk := WorldSpec.k(st)
	if kk.is_empty():
		return kk
	var pd: Dictionary = kk.get("paint", {})
	if pd.is_empty():
		return pd
	return pd.get("places", {})

## Whether stream st has any places.
static func any(st: Dictionary) -> bool:
	return not _pp(st).is_empty()

## [the canonical copy of region r, how far (squares) r lies east of it]: a wrapped world's places are kept in one
## copy of the world, and found again in every other.
static func _canon(pp: Dictionary, r: Vector2i) -> Array:
	if not bool(pp.wrap):
		return [r, 0]
	var Wi := int(pp.W)
	var R := WorldSpec.REGION_SQ
	var k := floori(float(r.x * R + R / 2 - int(pp.ox)) / Wi)
	return [Vector2i(r.x - k * (Wi / R), r.y), k * Wi]

static func _shifted(rec: Dictionary, dx: int) -> Dictionary:
	if dx == 0:
		return rec
	var out := rec.duplicate()
	out.w = Vector2(rec.w) + Vector2(dx, 0)
	return out

## The painted place of `kind` ("lair", "cave", "landmark") in region r of stream st's layer, or {}.
static func in_region(st: Dictionary, kind: String, r: Vector2i) -> Dictionary:
	var pp := _pp(st)
	if pp.is_empty():
		return {}
	var cr: Array = _canon(pp, r)
	var rec = pp[kind].get(cr[0], null)
	return {} if rec == null else _shifted(rec, int(cr[1]))

## The stamped town of region r (a pin as LandPaint keeps them: {"t", "people", "size", "name", "walls", "stamped"};
## "t" NO_TOWN for a region kept free of towns), or {}.
static func town(st: Dictionary, r: Vector2i) -> Dictionary:
	var pp := _pp(st)
	if pp.is_empty():
		return {}
	var cr: Array = _canon(pp, r)
	var pin = pp.town.get(cr[0], null)
	if pin == null:
		return {}
	if int(cr[1]) == 0 or pin.t == Adventure.NO_TOWN:
		return pin
	var out: Dictionary = pin.duplicate()
	out.t = Vector2i(pin.t) + Vector2i(int(cr[1]) / MapStream.CHUNK, 0)
	return out

## The stamped town whose corner chunk is t, or {}.
static func town_at(st: Dictionary, t: Vector2i) -> Dictionary:
	if t == Adventure.NO_TOWN:
		return {}
	var pin := town(st, Adventure._region_of(t))
	return pin if not pin.is_empty() and pin.t == t else {}

## Whether a painted thing of another kind than `me` holds region r (a town, lair, landmark or cave): the generator's
## own things of kind `me` keep out of it then.
static func blocks(st: Dictionary, r: Vector2i, me: String) -> bool:
	var pp := _pp(st)
	if pp.is_empty():
		return false
	var cr: Array = _canon(pp, r)
	var rc: Vector2i = cr[0]
	if me != "town" and pp.town.has(rc) and pp.town[rc].t != Adventure.NO_TOWN:
		return true
	for k in ["lair", "landmark", "cave"]:
		if k != me and pp[k].has(rc):
			return true
	return false

## The painted gate of `kind` ("down", "stairs", "ring") in region r, or {}.
static func gate(st: Dictionary, r: Vector2i, kind: String) -> Dictionary:
	var pp := _ps(st)
	if pp.is_empty():
		return {}
	var cr: Array = _canon(pp, r)
	for g in pp.gate.get(cr[0], []):
		if str(g.kind) == kind:
			return _shifted(g, int(cr[1]))
	return {}

## The world cell of painted gate g: its square, kept off its chunk's edges (the stair needs open ground round it).
static func gate_cell(g: Dictionary) -> Vector2i:
	var w := Vector2i(Vector2(g.w).floor())
	var ck := Adventure._chunk_of(Vector2(w))
	var lc := w - ck * MapStream.CHUNK
	return ck * MapStream.CHUNK + Vector2i(clampi(lc.x, 4, 15), clampi(lc.y, 4, 15))

## The painted site of chunk ck (not a waystation), or {}.
static func site(st: Dictionary, ck: Vector2i) -> Dictionary:
	return _chunk_rec(st, ck, "site")

## The painted waystation of chunk ck ({"kind": "way_inn" / "way_shrine"...}), or {}.
static func way(st: Dictionary, ck: Vector2i) -> Dictionary:
	return _chunk_rec(st, ck, "way")

static func _chunk_rec(st: Dictionary, ck: Vector2i, kind: String) -> Dictionary:
	var pp := _pp(st)
	if pp.is_empty() or (pp[kind] as Dictionary).is_empty():
		return {}
	var cr: Array = _canon(pp, Adventure._region_of(ck))
	var c := ck - Vector2i(int(cr[1]) / MapStream.CHUNK, 0)
	var rec = pp[kind].get(c, null)
	return {} if rec == null else _shifted(rec, int(cr[1]))

## The painted landmark in landmark cell gc ({} when none): the first of its regions that has one.
static func landmark_in_cell(st: Dictionary, gc: Vector2i) -> Dictionary:
	var pp := _pp(st)
	if pp.is_empty() or (pp.landmark as Dictionary).is_empty():
		return {}
	var G := Landmarks.GRID
	for dy in G:
		for dx in G:
			var l := in_region(st, "landmark", gc * G + Vector2i(dx, dy))
			if not l.is_empty():
				return l
	return {}

## The painted rivers of stream st: [{"id", "mode", "w" spring, "wpts" (path)}].
static func rivers(st: Dictionary) -> Array:
	var pp := _ps(st)
	return [] if pp.is_empty() else pp.river   # (the river world is shared by every view of a world: Adventure._river_world)

## The painted roads of stream st (surface only).
static func roads(st: Dictionary) -> Array:
	var pp := _ps(st)
	return [] if pp.is_empty() or str(st.get("realm", "")) != "" else pp.road

## Every painted place of stream st's layer (for the painter's map and its warnings).
static func all(st: Dictionary) -> Array:
	var pp := _pp(st)
	return [] if pp.is_empty() else pp.all

## The surface's gates and court seats that open into the layer stream st is in (armory chat 22): drawn, picked and
## warned about from that layer too, though they are kept with the surface's places. [] on the surface.
static func shared(st: Dictionary) -> Array:
	var realm := str(st.get("realm", ""))
	if realm == "":
		return []
	var pp := _ps(st)
	if pp.is_empty():
		return []
	var kinds: Array = LAYER_GATES.get(realm, [])
	return (pp.all as Array).filter(func(r): return (str(r.k) == "gate" and str(r.kind) in kinds) or (realm == "feywild" and str(r.k) == "town" and str(r.get("court", "")) != ""))

# ---------------------------------------------------------------- the roads

static var _cache_stamp := 0
static var _cache := {}

static func _cached(st: Dictionary, key: String) -> Dictionary:
	var s := int(st.get("spec_stamp", 0))
	if s != _cache_stamp:
		_cache_stamp = s
		_cache.clear()
	var k := key + "|" + str(st.get("realm", ""))
	if not _cache.has(k):
		_cache[k] = {}
	return _cache[k]

## The town at (or right by) world point p, or NO_TOWN: the town over its chunk, else the nearest within about 2
## chunks of it.
static func town_near(st: Dictionary, p: Vector2) -> Vector2i:
	var ck := Adventure._chunk_of(p)
	var t := Adventure.town_of(st, ck)
	if t != Adventure.NO_TOWN:
		return t
	var r := Adventure._region_of(ck)
	var best := Adventure.NO_TOWN
	var bd := 44.0
	for t2 in Adventure.towns_in(st, r - Vector2i.ONE, r + Vector2i.ONE):
		var d := Adventure._town_centre(st, t2).distance_to(p)
		if d < bd:
			bd = d
			best = t2
	return best

## The towns at the two ends of painted road rec ([a, b], NO_TOWN where an end is out in the wilds).
static func road_ends(st: Dictionary, rec: Dictionary) -> Array:
	var c := _cached(st, "ends")
	if c.has(rec.id):
		return c[rec.id]
	var a := Vector2.ZERO
	var b := Vector2.ZERO
	if str(rec.mode) == "link":
		a = (rec.wa as PackedVector2Array)[0]
		b = (rec.wb as PackedVector2Array)[0]
	else:
		var pts: PackedVector2Array = rec.wpts
		a = pts[0]
		b = pts[pts.size() - 1]
	var out: Array = [town_near(st, a), town_near(st, b)]
	if out[0] == out[1]:
		out[1] = Adventure.NO_TOWN
	c[rec.id] = out
	return out

## The towns painted roads join town t to.
static func road_links(st: Dictionary, t: Vector2i) -> Array:
	var out: Array = []
	for rec in roads(st):
		var e: Array = road_ends(st, rec)
		if e[0] == Adventure.NO_TOWN or e[1] == Adventure.NO_TOWN:
			continue
		if e[0] == t and not e[1] in out:
			out.append(e[1])
		elif e[1] == t and not e[0] in out:
			out.append(e[0])
	return out

## A freehand road's way, set on road edge e (as Adventure._edge_path would): e.nodes, e.way, e.amp, e.cum, e.pts.
static func set_path(st: Dictionary, e: Dictionary, wpts: PackedVector2Array) -> void:
	# Points about every 6 squares along the drawn line.
	var pts := PackedVector2Array()
	for i in wpts.size():
		var p := wpts[i]
		if pts.is_empty():
			pts.append(p)
			continue
		var last := pts[pts.size() - 1]
		var d := last.distance_to(p)
		var n := maxi(1, ceili(d / 6.0))
		for j in range(1, n + 1):
			pts.append(last.lerp(p, float(j) / n))
	var nodes: Array = []
	var way := PackedVector2Array()
	for p in pts:
		var c := Adventure._chunk_of(p)
		if nodes.is_empty() or nodes[-1] != c:
			nodes.append(c)
			way.append(p)
	pts = Adventure._chaikin(pts)
	var straight: Array = []
	for c in nodes:
		if Adventure._road_straight(st, c):
			straight.append(Rect2(Vector2(c * MapStream.CHUNK), Vector2.ONE * MapStream.CHUNK))
	var amp := PackedFloat32Array()
	var cum := PackedFloat32Array()
	var run := 0.0
	for k in pts.size():
		var dmin := INF
		for r in straight:
			dmin = minf(dmin, Adventure._rect_dist(r, pts[k]))
		amp.append(clampf((dmin - 3.0) / 15.0, 0.0, 1.0) * Adventure.ROAD_BEND * 0.5)
		if k > 0:
			run += pts[k - 1].distance_to(pts[k])
		cum.append(run)
	e.nodes = nodes
	e.way = way
	e.amp = amp
	e.cum = cum
	e.pts = pts
	e.painted = true

## The painted freehand road that joins towns a and b, or {}.
static func path_between(st: Dictionary, a: Vector2i, b: Vector2i) -> Dictionary:
	for rec in roads(st):
		if str(rec.mode) != "path":
			continue
		var e: Array = road_ends(st, rec)
		if (e[0] == a and e[1] == b) or (e[0] == b and e[1] == a):
			return rec
	return {}

## Give road edge e (Adventure._edge, towns a before b) a painted freehand way when one joins its towns.
static func preset_edge(st: Dictionary, e: Dictionary) -> void:
	var rec := path_between(st, e.a, e.b)
	if rec.is_empty():
		return
	var pts: PackedVector2Array = rec.wpts
	var ends: Array = road_ends(st, rec)
	if ends[0] != e.a:
		pts = pts.duplicate()
		pts.reverse()
	set_path(st, e, pts)
	var lo := Vector2i(1 << 29, 1 << 29)
	var hi := -lo
	for c in e.nodes:
		lo = Vector2i(mini(lo.x, c.x), mini(lo.y, c.y))
		hi = Vector2i(maxi(hi.x, c.x), maxi(hi.y, c.y))
	e.box = Rect2i(lo, hi - lo + Vector2i.ONE).merge(e.box)
	e.cbox = e.box.grow(1)

## Every painted road as a road edge (Adventure's form; `w`: the world's road caches, Adventure._roads_of), freehand
## roads with an end out in the wilds keyed "p:<id>" with NO_TOWN there.
static func edges(st: Dictionary, w: Dictionary) -> Array:
	var out: Array = []
	for rec in roads(st):
		var ends: Array = road_ends(st, rec)
		if ends[0] != Adventure.NO_TOWN and ends[1] != Adventure.NO_TOWN:
			out.append(Adventure._edge(st, ends[0], ends[1]))
			continue
		if str(rec.mode) != "path":
			continue
		var key := "p:" + str(rec.id)
		if not w.edges.has(key):
			var e := {"key": key, "a": ends[0], "b": ends[1]}
			set_path(st, e, rec.wpts)
			var lo := Vector2i(1 << 29, 1 << 29)
			var hi := -lo
			for c in e.nodes:
				lo = Vector2i(mini(lo.x, c.x), mini(lo.y, c.y))
				hi = Vector2i(maxi(hi.x, c.x), maxi(hi.y, c.y))
			e.box = Rect2i(lo, hi - lo + Vector2i.ONE)
			e.cbox = e.box.grow(1)
			w.edges[key] = e
		out.append(w.edges[key])
	return out

# ---------------------------------------------------------------- the rivers

## Painted river rec's course in world squares ({"pts", "lake"} as Adventure._trace gives one).
static func river_course(st: Dictionary, rec: Dictionary) -> Dictionary:
	if str(rec.mode) == "trace":
		return Adventure._trace(st, Vector2(rec.w))
	var src: PackedVector2Array = rec.wpts
	var pts := PackedVector2Array([src[0]])
	for i in range(1, src.size()):
		var last := pts[pts.size() - 1]
		var d := last.distance_to(src[i])
		var n := maxi(1, roundi(d / Adventure.RIVER_STEP))
		for j in range(1, n + 1):
			pts.append(last.lerp(src[i], float(j) / n))
	return {"pts": pts, "lake": false}

# ---------------------------------------------------------------- names and artifact seats

## The name the DM gave the land of name key `key` (Adventure._name_key), or "": a name renames the whole of the named
## land its point falls in (its name cell), whatever its kind of land.
static func name_for(st: Dictionary, key: Array) -> String:
	if key.is_empty():
		return ""
	var pp := _pp(st)
	if pp.is_empty() or (pp.name as Array).is_empty():
		return ""
	var c := _cached(st, "names")
	if not c.has("_built"):
		c._built = true
		for r in pp.name:
			var k := Adventure._name_key(st, Vector2(r.w))
			if not k.is_empty():
				c["%d,%d" % [k[1].x, k[1].y]] = str(r.name)
	return str(c.get("%d,%d" % [key[1].x, key[1].y], ""))

## The artifact seats painted places give ({artifact id: place}, as WorldSpec.seats keeps them).
static func seats(st: Dictionary) -> Dictionary:
	var out := {}
	if str(st.get("realm", "")) != "":
		return out
	for r in all(st):
		var art := str(r.get("seat", ""))
		if art == "":
			continue
		var w: Vector2 = r.w
		match str(r.k):
			"town":
				var pin := town(st, Adventure._region_of(Adventure._chunk_of(w)))
				if not pin.is_empty() and pin.t != Adventure.NO_TOWN:
					out[art] = "t:%d,%d" % [pin.t.x, pin.t.y]
			"landmark":
				var l := Landmarks.in_cell(st, Landmarks.cell_of_region(Adventure._region_of(Adventure._chunk_of(w))))
				if not l.is_empty():
					out[art] = "l:%s" % str(l.key)
			"site":
				var s := Sites.at_chunk(st, Adventure._chunk_of(w))
				if not s.is_empty():
					out[art] = "s:%s" % str(s.key)
	return out

# ================================================================ where a place may go, and warnings

## Why a place of `kind` can't go at world point wp of stream st ("" when it can).
static func refuse(st: Dictionary, kind: String, wp: Vector2) -> String:
	var b := WorldSpec.bounds(st)
	if b.size != Vector2i.ZERO and not WorldSpec.wraps(st) and not Rect2(b).has_point(wp):
		return "That is past the edge of the world."
	if kind in ["name", "road", "river", "pick"]:
		return ""
	var r := Adventure._region_of(Adventure._chunk_of(wp))
	if WorldSpec.quiet_region(st, r):
		return "Nothing stands this close to the edge of the world (or where it meets itself)."
	if Realms.underground(st):
		return ""   # (armory chat 22: the realms below have no start and no first town to keep clear)
	if r == Adventure._region_of(Adventure._chunk_of(Adventure._home(st))):
		return "That is where the party sets out: it is kept clear."
	if kind != "gate" and r == Adventure._region_of(Adventure.first_town(st)):
		return "That is the first town's region: it is kept for the first town."
	if Rect2(Vector2((Adventure.first_town(st) - Vector2i.ONE) * MapStream.CHUNK), Vector2.ONE * (4 * MapStream.CHUNK)).has_point(wp):
		return "That is too close to the first town."
	return ""

## What is wrong with the painted places of stream st: [{"kind": "place", "id", "name", "why", "serious", "at"}],
## serious ones first. A place whose warning the DM waved away ("ok") says nothing.
static func flags(st: Dictionary) -> Array:
	var out: Array = []
	for r in all(st):
		if bool(r.get("ok", false)):
			continue
		var w: Vector2 = r.w
		var why := ""
		var serious := true
		var nm := label(st, r)
		var reg := Adventure._region_of(Adventure._chunk_of(w))
		var no := refuse(st, str(r.k), w)
		if no != "":
			why = "%s: %s" % [nm, no]
		else:
			match str(r.k):
				"town":
					var pin := town(st, reg)
					if Adventure.region_town(st, reg) != pin.get("t", Adventure.NO_TOWN):
						why = "%s won't stand there." % nm
						if Realms.fey(st) and Feywild.court_under(st, reg) != Adventure.NO_TOWN:
							why = "%s won't stand there: an eladrin court holds this region." % nm
					elif Realms.underground(st):
						# (Armory chat 22: a city below stands on whatever the caves are; lava and black water under it are worth a look.)
						for d in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
							var cb := Adventure.chunk_biome(st, Vector2i(pin.t) + d)
							if cb in ["lava", "dark_lake"]:
								why = "%s stands over %s." % [nm, "a lava chasm" if cb == "lava" else "a dark lake"]
								serious = false
								break
					else:
						for d in [Vector2i(0, 0), Vector2i(2, 0), Vector2i(0, 2), Vector2i(2, 2), Vector2i(1, 1)]:
							if Adventure.sea_value(st, Vector2((Vector2i(pin.t) + d) * MapStream.CHUNK)) < Adventure.BEACH_TOP:
								why = "%s stands in the sea." % nm
								break
				"lair":
					var l := Lairs.in_region(st, reg)
					if l.is_empty() or str(l.get("painted", "")) != str(r.id):
						why = "%s won't stand there: a town holds this region." % nm if Adventure.region_town(st, reg) != Adventure.NO_TOWN else "%s won't fit there." % nm
					else:
						var sea := Adventure.sea_value(st, Vector2(Rect2i(l.rect).get_center())) < Adventure.SEA_LEVEL
						if sea and str(l.kind) != "wreck":
							why = "%s stands in the sea (only a wreck belongs there)." % nm
						elif int(l.danger) > int(l.region_danger):
							# The poll: allowed, with a warning.
							why = "%s is a danger-%d lair in danger-%d land: deadlier than the land round it." % [nm, int(l.danger), int(l.region_danger)]
							serious = false
				"site":
					if str(r.kind).begins_with("way_"):
						if str(Adventure.road_way(st, Adventure._chunk_of(w)).get("painted", "")) != str(r.id):
							why = "%s needs a road through its chunk (and no town, lair or site there)." % nm
					elif str(Sites.at_chunk(st, Adventure._chunk_of(w)).get("painted", "")) != str(r.id):
						why = "%s won't fit there (it needs dry, open ground away from towns, lairs and landmarks)." % nm
				"landmark":
					var lm := Landmarks.in_cell(st, Landmarks.cell_of_region(reg))
					if lm.is_empty() or str(lm.get("painted", "")) != str(r.id):
						why = "%s won't fit there." % nm
					elif Adventure.sea_value(st, Vector2(Rect2i(lm.rect).get_center())) < Adventure.BEACH_TOP:
						why = "%s stands in the sea." % nm
				"cave":
					var pk := Adventure.pocket_in_region(st, reg)
					if pk.is_empty() or str(pk.get("painted", "")) != str(r.id):
						why = "%s won't fit there." % nm
					elif Adventure.sea_value(st, Vector2(Rect2i(pk.rect).get_center())) < Adventure.BEACH_TOP:
						why = "%s lies under the sea." % nm
				"gate":
					var gk := str(r.kind)
					if gk in ["down", "stairs"] and not WorldSpec.underdark_on(st):
						why = "%s leads nowhere: the Underdark is switched off." % nm
					elif gk == "ring" and not WorldSpec.feywild_on(st):
						why = "%s leads nowhere: the Feywild is switched off." % nm
					elif gk != "stairs":
						var gc := Adventure._chunk_of(Vector2(gate_cell(r)))
						if Adventure.town_of(st, gc) != Adventure.NO_TOWN or not Lairs.at_chunk(st, gc).is_empty() or not Landmarks.at_chunk(st, gc).is_empty():
							why = "%s stands in a town, a lair or a landmark." % nm
				"road":
					var ends := road_ends(st, r)
					if str(r.mode) == "link":
						if ends[0] == Adventure.NO_TOWN or ends[1] == Adventure.NO_TOWN:
							why = "%s needs a town at each end." % nm
						else:
							var e := Adventure._edge(st, ends[0], ends[1])
							Adventure._edge_path(st, e)
							if (e.pts as PackedVector2Array).is_empty():
								why = "No road can get from %s to %s." % [Adventure.town_name(st, ends[0]), Adventure.town_name(st, ends[1])]
				"river":
					if str(r.mode) == "trace" and (river_course(st, r).pts as PackedVector2Array).size() < 6:
						why = "%s runs nowhere: start it on higher ground." % nm
		if why != "":
			out.append({"kind": "place", "id": str(r.id), "name": nm, "why": why, "serious": serious, "at": w, "layer": str(st.get("realm", ""))})
	out.sort_custom(func(a, b): return bool(a.serious) and not bool(b.serious))
	return out

## Armory chat 22: what is wrong at the far ends of the DM's crossings, and with the realms' danger bands. Each
## crossing is one thing on both layers (poll), so a stair placed on the surface may come out in a city, a lava chasm
## or a dark lake below, and a fairy ring in a Feywild town or lair: [{"kind": "place", "id", "layer": "" (the surface's
## record), "name", "why", "serious", "at"}], like flags. Bands (poll: free, with a warning): {"kind": "band"}.
static func cross_flags(st: Dictionary) -> Array:
	var out: Array = []
	var sv := Realms.view(st, "")
	var pp := _ps(sv)
	if not pp.is_empty():
		for r in pp.all:
			if bool(r.get("ok", false)):
				continue
			var why := ""
			var nm := label(sv, r)
			if str(r.k) == "gate":
				var cell := gate_cell(r)
				var ck := Adventure._chunk_of(Vector2(cell))
				var gk := str(r.kind)
				if (gk == "ring" and not WorldSpec.feywild_on(sv)) or (gk != "ring" and not WorldSpec.underdark_on(sv)):
					continue   # (flags already says it leads nowhere)
				# (Deep stairs have both ends below: the Upper Underdark's and the Lower's.)
				for fr in (["feywild"] if gk == "ring" else (["underdark", "deep"] if gk == "stairs" else ["underdark"])):
					var far := Realms.view(st, str(fr))
					var ft := Adventure.town_of(far, ck)
					if ft != Adventure.NO_TOWN:
						why = "%s comes out in %s, in %s." % [nm, Adventure.town_name(far, ft), Realms.name_of(str(fr))]
					elif not Lairs.at_chunk(far, ck).is_empty():
						why = "%s comes out in a lair in %s." % [nm, Realms.name_of(str(fr))]
					elif Realms.is_under(str(fr)) and Adventure.chunk_biome(far, ck) in ["lava", "dark_lake"]:
						why = "%s comes out over %s in %s." % [nm, "a lava chasm" if Adventure.chunk_biome(far, ck) == "lava" else "a dark lake", Realms.name_of(str(fr))]
					if why != "":
						break
			elif str(r.k) == "town" and str(r.get("court", "")) != "":
				var reg := Adventure._region_of(Adventure._chunk_of(Vector2(r.w)))
				var pin := town(sv, reg)
				if not pin.is_empty() and Adventure.region_town(sv, reg) == pin.t and Feywild.court_under(st, reg) == Adventure.NO_TOWN:
					why = ("%s has no moon-gate: the Feywild is switched off." % nm) if not WorldSpec.feywild_on(sv) else ("%s has no moon-gate." % nm)
			if why != "":
				out.append({"kind": "place", "id": str(r.id), "layer": "", "name": nm, "why": why, "serious": false, "at": r.w})
	var ub: Array = Realms.band(st, "underdark")
	var db: Array = Realms.band(st, "deep")
	if int(ub[1]) >= int(db[0]):
		out.append({"kind": "band", "id": "", "layer": "deep", "name": "Danger", "why": "The Upper Underdark's danger (%d to %d) reaches the Lower Underdark's (%d to %d)." % [ub[0], ub[1], db[0], db[1]],
			"serious": false, "at": Vector2(WorldSpec.ANCHOR)})
	return out

## What to call painted place r: "Thornby", "the Silken Webs", "a fairy ring"...
static func label(st: Dictionary, r: Dictionary) -> String:
	var nm := str(r.get("name", ""))
	match str(r.k):
		"town":
			if str(r.get("court", "")) != "":
				var cn := str(r.get("cname", ""))
				return cn if cn != "" else str(Feywild.COURTS[str(r.court)].name).substr(0, 1).to_upper() + str(Feywild.COURTS[str(r.court)].name).substr(1)
			if nm != "":
				return nm
			var pin := town(st, Adventure._region_of(Adventure._chunk_of(Vector2(r.w))))
			return Adventure.town_name(st, pin.t) if not pin.is_empty() and pin.t != Adventure.NO_TOWN else ("The city" if Realms.underground(st) else "The town")
		"notown":
			return "A region kept free of towns"
		"lair":
			return nm if nm != "" else ("The %s" % str(Lairs.KINDS[str(r.kind)].name).to_lower() if str(r.kind) != "" else "The lair")
		"site":
			if nm != "":
				return nm
			for e in SITE_KINDS:
				if e[0] == str(r.kind):
					return "The " + str(e[1]).to_lower().split(" (")[0]
			return "The site"
		"landmark":
			return nm if nm != "" else "The " + str(Landmarks.KINDS[str(r.kind)].name).to_lower()
		"cave":
			return ("the %s Mines" % nm) if nm != "" else "The mine"
		"gate":
			return {"down": "The way down", "stairs": "The deep stairs", "ring": "The fairy ring"}.get(str(r.kind), "The gate")
		"road":
			return "The road"
		"river":
			return "The river"
		"name":
			return nm
	return "The place"

# ================================================================ picking things on the map, and keeping them

## What is near world point wp of stream st, within `reach` squares: painted places first, then the generator's
## towns, lairs, landmarks, mines, gates and sites. {"painted": id or "", "kind", "name", "at" (world point), "what"
## (the generator's own record)}, or {}.
static func pick(st: Dictionary, wp: Vector2, reach: float) -> Dictionary:
	var best := {}
	var bd := reach
	var me := str(st.get("realm", ""))
	for r in all(st) + shared(st):
		var d := Vector2(r.w).distance_to(wp)
		if r.has("wpts"):
			d = _line_dist(r.wpts, wp)
		elif r.has("wa"):
			d = minf(Vector2((r.wa as PackedVector2Array)[0]).distance_to(wp), Vector2((r.wb as PackedVector2Array)[0]).distance_to(wp))
		if d <= bd:
			bd = d
			# ("layer": whose places hold it: a gate or court seen from a realm is the surface's)
			var lay := me if all(st).has(r) else ""
			best = {"painted": str(r.id), "kind": str(r.k), "name": label(st, r), "at": Vector2(r.w), "layer": lay}
	if not best.is_empty():
		return best
	var C := MapStream.CHUNK
	var rad := maxi(1, ceili(reach / WorldSpec.REGION_SQ))
	var r0 := Adventure._region_of(Adventure._chunk_of(wp))
	var acc := {"bd": bd, "best": {}}   # (a lambda gets copies of locals: it fills this in)
	var consider := func(kind: String, at: Vector2, nm: String, what) -> void:
		var d := at.distance_to(wp)
		if d <= float(acc.bd):
			acc.bd = d
			acc.best = {"painted": "", "kind": kind, "name": nm, "at": at, "what": what}
	for t in Adventure.towns_in(st, r0 - Vector2i.ONE * rad, r0 + Vector2i.ONE * rad):
		consider.call("town", Adventure._town_centre(st, t), Adventure.town_name(st, t), t)
	for l in Lairs.near(st, wp, rad):
		consider.call("lair", Vector2(Rect2i(l.rect).get_center()), str(l.name), l)
	for lm in Landmarks.near(st, Adventure._chunk_of(wp), 1):
		consider.call("landmark", Vector2(Rect2i(lm.rect).get_center()), str(lm.name).substr(0, 1).to_upper() + str(lm.name).substr(1), lm)
	for pk in Adventure.pockets_near(st, Adventure._chunk_of(wp), rad):
		consider.call("cave", Vector2(Adventure._vec(pk.mouth)), str(pk.name).substr(0, 1).to_upper() + str(pk.name).substr(1), pk)
	for x in Realms.crossings_near(st, wp, rad):
		consider.call("gate", Vector2(x.cell), str(x.name), x)
	if reach <= C * 3:
		for s in Sites.near(st, wp, 1):
			consider.call("site", Sites.center(s), str(s.name), s)
	return acc.best

static func _line_dist(pts: PackedVector2Array, p: Vector2) -> float:
	var bd := INF
	for i in pts.size() - 1:
		bd = minf(bd, p.distance_to(Geometry2D.get_closest_point_to_segment(p, pts[i], pts[i + 1])))
	if pts.size() == 1:
		bd = p.distance_to(pts[0])
	return bd

## A record that keeps generated thing `p` (from pick) as it stands, in planet-local squares (`o`: the spec's
## origin), so later rerolls keep it; {} for what can't be kept.
static func keep_rec(st: Dictionary, p: Dictionary, o: Vector2) -> Dictionary:
	var what = p.get("what", null)
	var q := func(v: Vector2) -> Array: return [roundi(v.x - o.x), roundi(v.y - o.y)]
	match str(p.get("kind", "")):
		"town":
			var t: Vector2i = what
			if Realms.fey(st) and Feywild.court_under(st, Adventure._region_of(t)) == t:
				return {}   # (a court stands over a surface elf town: keep that town, from the surface)
			return {"k": "town", "q": q.call(Adventure._town_centre(st, t)), "people": Adventure.town_people(st, t), "size": Adventure.town_size(st, t),
				"name": Adventure.town_name(st, t), "walls": "auto", "lock": true}
		"lair":
			return {"k": "lair", "q": q.call(Vector2(Rect2i(what.rect).get_center())), "kind": str(what.kind), "name": str(what.name), "lock": true}
		"landmark":
			return {"k": "landmark", "q": q.call(Vector2(Rect2i(what.rect).get_center())), "kind": str(what.kind), "name": str(what.name), "lock": true}
		"cave":
			var mouth := Adventure._vec(what.ck) - Vector2i(1, 0)
			return {"k": "cave", "q": q.call(Vector2(mouth * MapStream.CHUNK) + Vector2(10, 10)), "cw": Adventure._vec(what.n).x, "name": str(what.get("clan", "")),
				"lock": true}
		"gate":
			var key := str(what.key)
			var gk := "down" if key.begins_with("d:") else ("stairs" if key.begins_with("s:") else ("ring" if key.begins_with("f:") else ""))
			if gk == "":
				return {}
			return {"k": "gate", "q": q.call(Vector2(what.cell)), "kind": gk, "lock": true}
		"site":
			var sk := str(what.kind)
			if not site_kinds_for(str(st.get("realm", ""))).any(func(e): return e[0] == sk):
				return {}
			return {"k": "site", "q": q.call(Vector2(Adventure._vec(what.ck) * MapStream.CHUNK) + Vector2(10, 10)), "kind": sk, "deity": str(what.get("deity", "")),
				"name": str(what.name), "lock": true}
	return {}

## Records that keep every generated river and road course in world rect `area` of stream st as drawn lines.
static func keep_lines(st: Dictionary, area: Rect2, o: Vector2) -> Array:
	var out: Array = []
	var f = PlanetView.features(st, area, ["towns", "roads", "rivers"])
	for kind in ["river", "road"]:
		for pts in f[kind + "s"]:
			var arr: Array = []
			var step := maxi(1, (pts as PackedVector2Array).size() / MAX_PTS + 1)
			for i in range(0, pts.size(), step):
				arr.append([roundi(pts[i].x - o.x), roundi(pts[i].y - o.y)])
			if arr.size() >= 2:
				out.append({"k": kind, "mode": "path", "q": arr[0], "pts": arr, "lock": true})
	return out
