class_name VttImport
extends RefCounted
## Universal VTT files (.dd2vtt from Dungeondraft, .uvtt, .df2vtt): one JSON file with the map picture (base64),
## its size in squares and pixels per square, and wall segments in square units. The picture lines up with the
## grid by itself; walls become wall cells.
##
## Walls in these files are thin lines, mostly along the edges between squares, while the game's walls fill whole
## squares, so the conversion loses a little:
##  - a wall crossing the middle of squares walls those squares;
##  - a wall along the edge between two squares walls the one on the outside: the side reachable from the edge
##    of the map without crossing a wall (doors count as closed for this). Between two rooms it walls the right
##    or lower square;
##  - doors and windows ("portals") become door objects on the square of their wall line (closed unless the file
##    says open; a window is a door too). Corners where two walls meet only at a
##    point are not filled.
##  - lights become lamp objects marked part of the picture (players see the light, not a marker): the light's range
##    in squares is how far it reaches, the first half bright, the rest dim. A light inside a wall moves to the
##    nearest open square.

const EDGE := 0.15   # this close to a grid line (in squares) counts as running along it

## {"ok", "error", "image" (bytes), "ext", "w", "h" (map squares, capped), "size" (Vector2: squares the picture
## covers), "origin" (Vector2), "ppg", "cells" (PackedByteArray of EngineBase walls/floor, w*h), "walls" (count),
## "doors" (count)}
static func parse(text: String) -> Dictionary:
	var js := JSON.new()
	var d = js.data if js.parse(text) == OK else null
	if not d is Dictionary:
		return {"ok": false, "error": "not a VTT file (it isn't JSON)"}
	var res = d.get("resolution", null)
	if not res is Dictionary or not res.get("map_size", null) is Dictionary:
		return {"ok": false, "error": "the file has no map size"}
	var size := Vector2(float(res.map_size.get("x", 0)), float(res.map_size.get("y", 0)))
	var origin := Vector2.ZERO
	if res.get("map_origin", null) is Dictionary:
		origin = Vector2(float(res.map_origin.get("x", 0)), float(res.map_origin.get("y", 0)))
	if size.x < 1 or size.y < 1:
		return {"ok": false, "error": "the map size is empty"}
	var b64 := str(d.get("image", ""))
	if b64 == "":
		return {"ok": false, "error": "the file has no picture in it"}
	var img := Marshalls.base64_to_raw(b64)
	if img.is_empty():
		return {"ok": false, "error": "the picture in the file couldn't be read"}
	var ext := "png"
	if img.size() > 12 and img[0] == 0x52 and img[1] == 0x49 and img[8] == 0x57:   # RIFF....WEBP
		ext = "webp"
	elif img.size() > 3 and img[0] == 0xFF and img[1] == 0xD8:
		ext = "jpg"
	var w := clampi(ceili(size.x - 0.01), BgAlign.MIN_MAP, BgAlign.MAX_MAP_W)
	var h := clampi(ceili(size.y - 0.01), BgAlign.MIN_MAP, BgAlign.MAX_MAP_H)
	var walls: Array = []
	for key in ["line_of_sight", "objects_line_of_sight"]:
		var lines = d.get(key, [])
		if lines is Array:
			for line in lines:
				if line is Array:
					var pts: Array = []
					for p in line:
						if p is Dictionary:
							pts.append(Vector2(float(p.get("x", 0)), float(p.get("y", 0))) - origin)
					if pts.size() >= 2:
						walls.append(pts)
	var doors: Array = []
	var shut: Array = []
	var portals = d.get("portals", [])
	if portals is Array:
		for po in portals:
			if po is Dictionary and po.get("bounds", null) is Array and po.bounds.size() >= 2:
				var a = po.bounds[0]
				var b = po.bounds[1]
				if a is Dictionary and b is Dictionary:
					doors.append([Vector2(float(a.get("x", 0)), float(a.get("y", 0))) - origin, Vector2(float(b.get("x", 0)), float(b.get("y", 0))) - origin])
					shut.append(bool(po.get("closed", true)))
	# Lights: {"position": {x, y} in squares, "range": in squares, ...}. Range is how far the light
	# reaches; the first half of it is bright, the rest dim (rounded to 5 ft).
	var lights: Array = []
	var lit = d.get("lights", [])
	if lit is Array:
		for li in lit:
			if not li is Dictionary or not li.get("position", null) is Dictionary or lights.size() >= 500:
				continue
			var lp := Vector2(float(li.position.get("x", 0)), float(li.position.get("y", 0))) - origin
			var ft := clampi(roundi(float(li.get("range", 4))) * 5, 5, MapObjects.LAMP_MAX_FT * 2)
			var bright := clampi(int(ft / 2.0 / 5.0) * 5, 0, MapObjects.LAMP_MAX_FT)
			lights.append({"pos": lp, "bright": bright, "dim": clampi(ft - bright, 0, MapObjects.LAMP_MAX_FT)})
	var spots: Array = []
	var cells := rasterise(walls, doors, w, h, spots)
	# A light's square: where it stands, or the nearest open square if that is wall (lights hang on walls).
	var lamp_spots: Array = []
	var taken := {}
	for l in lights:
		var at := Vector2i(clampi(floori(l.pos.x), 0, w - 1), clampi(floori(l.pos.y), 0, h - 1))
		if cells[at.y * w + at.x] == EngineBase.WALL:
			var best := Vector2i(-1, -1)
			var bd := 99.0
			for dx in range(-1, 2):
				for dy in range(-1, 2):
					var q := at + Vector2i(dx, dy)
					if q.x < 0 or q.y < 0 or q.x >= w or q.y >= h or cells[q.y * w + q.x] == EngineBase.WALL:
						continue
					var dd := (Vector2(q) + Vector2(0.5, 0.5)).distance_to(l.pos)
					if dd < bd:
						bd = dd
						best = q
			if best.x < 0:
				continue
			at = best
		if taken.has(at):
			continue
		taken[at] = true
		lamp_spots.append({"x": at.x, "y": at.y, "bright": l.bright, "dim": l.dim})
	var door_spots: Array = []
	for sp in spots:
		door_spots.append({"x": sp.cell.x, "y": sp.cell.y, "open": not bool(shut[int(sp.door)])})
	return {"ok": true, "image": img, "ext": ext, "w": w, "h": h, "size": size, "origin": origin,
		"ppg": int(res.get("pixels_per_grid", 0)), "cells": cells, "walls": walls.size(), "doors": doors.size(), "door_spots": door_spots,
		"lamp_spots": lamp_spots, "lights": lamp_spots.size()}

## Everything a polyline touches: {"cells": {Vector2i: true} crossed through the middle, "edges": {[cell, cell]: true}
## run along (the key is "x,y,dx,dy" for the edge on cell (x,y)'s right (dx=1) or bottom (dy=1)).
static func _touch(pts: Array, w: int, h: int, cells: Dictionary, edges: Dictionary) -> void:
	for i in pts.size() - 1:
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var n := maxi(1, ceili(a.distance_to(b) / 0.1))
		# Only a wall running along a grid line lies on it (one crossing a line just passes through).
		var dv := (b - a).abs()
		var along_v := dv.y >= dv.x * 2.0
		var along_h := dv.x >= dv.y * 2.0
		for s in n + 1:
			var p := a.lerp(b, float(s) / n)
			var on_v := along_v and absf(p.x - roundf(p.x)) < EDGE
			var on_h := along_h and absf(p.y - roundf(p.y)) < EDGE
			if absf(p.x - roundf(p.x)) < EDGE and absf(p.y - roundf(p.y)) < EDGE:
				continue
			if on_v and on_h:
				continue
			if on_v:
				var x := roundi(p.x)
				var y := floori(p.y)
				if x >= 1 and x < w and y >= 0 and y < h:
					edges["%d,%d,1,0" % [x - 1, y]] = true
			elif on_h:
				var y2 := roundi(p.y)
				var x2 := floori(p.x)
				if y2 >= 1 and y2 < h and x2 >= 0 and x2 < w:
					edges["%d,%d,0,1" % [x2, y2 - 1]] = true
			else:
				var c := Vector2i(floori(p.x), floori(p.y))
				if c.x >= 0 and c.y >= 0 and c.x < w and c.y < h:
					cells[c] = true

## `spots` (optional) gets where each door goes as a door object: [{"cell", "door" (its index)}], on the square of the
## wall line it is set in.
static func rasterise(walls: Array, doors: Array, w: int, h: int, spots: Array = []) -> PackedByteArray:
	var wall_cells := {}
	var wall_edges := {}
	for pts in walls:
		_touch(pts, w, h, wall_cells, wall_edges)
	var door_cells := {}
	var door_edges := {}
	for dd in doors:
		_touch(dd, w, h, door_cells, door_edges)
	var out := PackedByteArray()
	out.resize(w * h)
	out.fill(EngineBase.FLOOR)
	for c in wall_cells:
		if not door_cells.has(c):
			out[c.y * w + c.x] = EngineBase.WALL
	# Outside: reachable from the map's edge without crossing a wall (doors closed).
	var blocked := wall_edges.duplicate()
	blocked.merge(door_edges)
	var outside := PackedByteArray()
	outside.resize(w * h)
	var q: Array = []
	for y in h:
		for x in w:
			if (x == 0 or y == 0 or x == w - 1 or y == h - 1) and out[y * w + x] != EngineBase.WALL:
				outside[y * w + x] = 1
				q.append(Vector2i(x, y))
	var head := 0
	while head < q.size():
		var c: Vector2i = q[head]
		head += 1
		for dv in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + dv
			if n.x < 0 or n.y < 0 or n.x >= w or n.y >= h or outside[n.y * w + n.x] == 1 or out[n.y * w + n.x] == EngineBase.WALL:
				continue
			var lo := c if (dv.x > 0 or dv.y > 0) else n
			if blocked.has("%d,%d,%d,%d" % [lo.x, lo.y, absi(dv.x), absi(dv.y)]):
				continue
			outside[n.y * w + n.x] = 1
			q.append(n)
	for e in wall_edges:
		if door_edges.has(e):
			continue
		var p: PackedStringArray = str(e).split(",")
		var a := Vector2i(int(p[0]), int(p[1]))
		var b := a + Vector2i(int(p[2]), int(p[3]))
		var ao := outside[a.y * w + a.x] == 1
		var bo := outside[b.y * w + b.x] == 1
		var pick := a if (ao and not bo) else b
		out[pick.y * w + pick.x] = EngineBase.WALL
	# A door on the outside square of its wall: open that square again.
	for e in door_edges:
		var p2: PackedStringArray = str(e).split(",")
		var a2 := Vector2i(int(p2[0]), int(p2[1]))
		var b2 := a2 + Vector2i(int(p2[2]), int(p2[3]))
		out[a2.y * w + a2.x] = EngineBase.FLOOR if not wall_cells.has(a2) or door_cells.has(a2) else out[a2.y * w + a2.x]
		out[b2.y * w + b2.x] = EngineBase.FLOOR if not wall_cells.has(b2) or door_cells.has(b2) else out[b2.y * w + b2.x]
	# Each door's squares: those it crosses, and for a door along an edge the side whose neighbours along the edge
	# are walls (the wall line it is set in).
	var wall_at := func(q: Vector2i) -> int:
		return 1 if q.x < 0 or q.y < 0 or q.x >= w or q.y >= h or out[q.y * w + q.x] == EngineBase.WALL else 0
	for i in doors.size():
		var dc := {}
		var de := {}
		_touch(doors[i], w, h, dc, de)
		var picks := {}
		for c in dc:
			picks[c] = true
		for e in de:
			var p3: PackedStringArray = str(e).split(",")
			var a3 := Vector2i(int(p3[0]), int(p3[1]))
			var step := Vector2i(int(p3[2]), int(p3[3]))
			var b3 := a3 + step
			var side := Vector2i(step.y, step.x)
			var sa: int = wall_at.call(a3 - side) + wall_at.call(a3 + side)
			var sb: int = wall_at.call(b3 - side) + wall_at.call(b3 + side)
			picks[a3 if sa >= sb else b3] = true
		for c in picks:
			spots.append({"cell": c, "door": i})
	return out

## A map (as a map file / snapshot) from a parsed file and the background key its picture was imported under.
static func to_map(p: Dictionary, bg_key: String, map_name: String) -> Dictionary:
	var size: Vector2 = p.size
	var objs: Array = []
	for ds in p.get("door_spots", []):
		objs.append({"k": "door", "x": int(ds.x), "y": int(ds.y), "open": bool(ds.get("open", false)), "under": EngineBase.FLOOR})
	for ls in p.get("lamp_spots", []):
		objs.append({"k": "lamp", "x": int(ls.x), "y": int(ls.y), "bright": int(ls.bright), "dim": int(ls.dim), "on_picture": true})
	return {"name": map_name, "w": p.w, "h": p.h, "cells": Array(p.cells), "monsters": [], "spawns": [], "theme": "stone",
		"bg": bg_key, "bg_top": true, "bg_rect": [0.0, 0.0, size.x, size.y], "objects": objs}
