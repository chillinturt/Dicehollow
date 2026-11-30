class_name Drawings
extends RefCounted
## Lines drawn on the map (state.drawings): plans, arrows, the shape of a spell. Everyone at the table may draw;
## each person can erase their own lines and the DM anyone's (the DM's choice, 2026-11-29). They are kept with the
## map (Session.map_snapshot), so a scene keeps its drawings while the party is away.
## A line: {"id": int, "who": player name ("DM" for the DM), "col": "#rrggbb", "w": width in px at 1x,
##          "pts": [x0, y0, x1, y1, ...] in squares (floats; 0,0 is the map's top-left corner)}.

const MAX_LINES := 300
const MAX_POINTS := 400
const COLORS := ["#ffd166", "#ff6b6b", "#5cc8ff", "#7fdc7f", "#c8a0ff", "#ffffff"]
const COLOR_NAMES := ["gold", "red", "blue", "green", "violet", "white"]

static func list(s: Dictionary) -> Array:
	if not s.get("drawings", null) is Array:
		s.drawings = []
	return s.drawings

## A flat point list from a request or a file, checked: numbers inside the map, at most MAX_POINTS points,
## points closer than a tenth of a square to the one before dropped. Empty if fewer than two points are left.
static func clean_points(raw, w: int, h: int) -> Array:
	var out: Array = []
	if not raw is Array or raw.size() < 4:
		return out
	var last := Vector2(-999, -999)
	for i in range(0, raw.size() - 1, 2):
		var x = raw[i]
		var y = raw[i + 1]
		if not (x is int or x is float) or not (y is int or y is float):
			return []
		var p := Vector2(clampf(float(x), 0.0, float(w)), clampf(float(y), 0.0, float(h)))
		if p.distance_to(last) < 0.1:
			continue
		last = p
		out.append(snappedf(p.x, 0.01))
		out.append(snappedf(p.y, 0.01))
		if out.size() >= MAX_POINTS * 2:
			break
	return out if out.size() >= 4 else []

static func clean_color(c) -> String:
	var t := str(c).strip_edges()
	if not t.begins_with("#"):
		t = "#" + t
	return t if (t.length() == 7 and t.substr(1).is_valid_hex_number()) else COLORS[0]

## Add a line for `who`; the oldest go when there are more than MAX_LINES. Returns the new line ({} if refused).
static func add(s: Dictionary, who: String, raw_pts, col, width) -> Dictionary:
	var pts := clean_points(raw_pts, int(s.w), int(s.h))
	if pts.is_empty():
		return {}
	var l := list(s)
	var nid := int(s.get("draw_seq", 0)) + 1
	s.draw_seq = nid
	var line := {"id": nid, "who": who.left(40), "col": clean_color(col), "w": clampi(int(width) if (width is int or width is float) else 3, 1, 12), "pts": pts}
	l.append(line)
	while l.size() > MAX_LINES:
		l.pop_front()
	return line

## Lines from a map file, checked.
static func load_from(raw, w: int, h: int) -> Array:
	var out: Array = []
	if not raw is Array:
		return out
	var n := 0
	for r in raw:
		if not r is Dictionary:
			continue
		var pts := clean_points(r.get("pts", []), w, h)
		if pts.is_empty():
			continue
		n += 1
		out.append({"id": n, "who": str(r.get("who", "DM")).left(40), "col": clean_color(r.get("col", "")), "w": clampi(int(r.get("w", 3)), 1, 12), "pts": pts})
		if out.size() >= MAX_LINES:
			break
	return out

static func find(s: Dictionary, id: int) -> Dictionary:
	for l in list(s):
		if int(l.id) == id:
			return l
	return {}

## May `who` (a player's name, or "DM" with dm = true) erase line `l`?
static func can_erase(l: Dictionary, who: String, dm: bool) -> bool:
	return dm or str(l.get("who", "")) == who

static func erase(s: Dictionary, id: int) -> bool:
	var l := find(s, id)
	if l.is_empty():
		return false
	list(s).erase(l)
	return true

## Erase every line by `who` ("" = every line). Returns how many went.
static func clear(s: Dictionary, who := "") -> int:
	var before := list(s).size()
	s.drawings = list(s).filter(func(l): return who != "" and str(l.get("who", "")) != who)
	return before - list(s).size()

## The line nearest point `p` (in squares) within `reach` squares that `who` may erase ({} if none).
static func nearest(s: Dictionary, p: Vector2, reach: float, who: String, dm: bool) -> Dictionary:
	var best := {}
	var bd := reach
	for l in list(s):
		if not can_erase(l, who, dm):
			continue
		var pts: Array = l.pts
		for i in range(0, pts.size() - 3, 2):
			var a := Vector2(float(pts[i]), float(pts[i + 1]))
			var b := Vector2(float(pts[i + 2]), float(pts[i + 3]))
			var d := p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))
			if d <= bd:
				bd = d
				best = l
	return best

## Move every line by `d` squares (an endless map growing up or left, MapStream).
static func shift(s: Dictionary, d: Vector2i) -> void:
	for l in list(s):
		var pts: Array = l.pts
		for i in range(0, pts.size() - 1, 2):
			pts[i] = float(pts[i]) + d.x
			pts[i + 1] = float(pts[i + 1]) + d.y
