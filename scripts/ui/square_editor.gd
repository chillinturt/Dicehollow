class_name SquareEditor
extends RefCounted
## World Painter VI (armory chat 23): the painter's Squares zoom and its 🔍 Squares tools (DetailPaint). Zoomed in past
## SQ_SPP (a few screen pixels a square), the map shows the world square by square as the game will build it: each
## chunk's terrain, objects, buildings, NPCs and monster groups, with the DM's edits over it. The tools edit single
## squares: terrain, objects (doors, traps, lamps, chests, furniture...), whole buildings, NPCs (with the game's own
## quests or one the DM writes), monster groups, and Remove. Edits follow the painter's layer switch (the surface, the
## Underdark's two layers, the Feywild) and go into the world spec (spec.detail), with undo.
## The painter (WorldPainter) owns this: it passes its map input to begin / drag / finish when a "sq:" tool is picked,
## calls process() every frame and draw() from its own drawing.

const SQ_SPP := 1.0 / 5.0      # squares per pixel at which the map shows squares (5 px a square)
const MIN_SPP := 1.0 / 28.0    # the closest zoom (28 px a square)
const CHUNK := 20
const BUDGET_MS := 12          # chunk building per frame
const TOOLS := [
	["cell", "🧱 Terrain", "Paint squares: floor, wall, difficult ground, water or a pit (drag)"],
	["object", "🚪 Object", "Put a door, trap, lamp, chest, crate or other object on a square"],
	["building", "🏠 Building", "Place a house, inn, shop, temple, tower… with its rooms, furniture and door; edit its inside after"],
	["npc", "🧑 NPC", "Place someone to talk to: they may give the game's quests (from the nearest town) or one you write"],
	["group", "👹 Monsters", "Place a group of monsters: beaten once, gone for good (or back each season)"],
	["remove", "✖ Remove", "Click a building, a monster group or an object (placed, or the world's own) to take it away"],
	["erase", "⌫ Generated", "Drag over squares to give them back their generated terrain"],
]

var wp                      # the WorldPainter
var raw := {}               # "cx,cy" -> MapStream.raw_chunk result
var comp := {}              # "cx,cy" -> {"tex", "objs": [[world cell, record]], "labels": [[world point, text]]}
var _stamp := ""
var opt := {"cell": EngineBase.WALL, "brush": 1, "obj": "door", "trap": "pit", "locked": false, "dc": 15, "bkind": "house", "style": "human", "bsize": "medium",
	"side": "south", "name": "", "title": "", "greet": "", "role": "", "qtitle": "", "qintro": "", "qkind": "kill", "qto": "", "qgrp": "", "gp": 50, "xp": 100,
	"m1": "goblin", "n1": 3, "m2": "", "n2": 1, "gname": "", "season": false}
var box: VBoxContainer      # the picked tool's options
var hint_lbl: Label
var stroke := {}            # a terrain stroke: {"before": layer snapshot, "n": squares changed}
var down = null             # view point a press began at (one-click tools)
var last_sq = null

func _init(painter) -> void:
	wp = painter

## Whether the map is at the Squares zoom.
func active() -> bool:
	return wp.spp <= SQ_SPP

func clear() -> void:
	raw.clear()
	comp.clear()
	_stamp = ""

## The edits changed: chunks are put together again (their generated ground is kept).
func changed() -> void:
	comp.clear()

static func ck_key(c: Vector2i) -> String:
	return "%d,%d" % [c.x, c.y]

# ================================================================ building the chunks on screen

func _visible() -> Array:
	var va: Rect2 = wp.view_area_world()
	var c0 := Vector2i(floori(va.position.x / CHUNK), floori(va.position.y / CHUNK))
	var c1 := Vector2i(floori(va.end.x / CHUNK), floori(va.end.y / CHUNK))
	var mid := va.get_center() / CHUNK
	var out: Array = []
	for cy in range(c0.y, c1.y + 1):
		for cx in range(c0.x, c1.x + 1):
			out.append(Vector2i(cx, cy))
	out.sort_custom(func(a, b): return (Vector2(a) - mid).length_squared() < (Vector2(b) - mid).length_squared())
	return out.slice(0, 400)

## Build what is on screen, a few chunks a frame. Returns whether anything is still to come.
func process() -> bool:
	var vs: Dictionary = wp.vst()
	var sk := "%d|%s|%d" % [int(vs.get("spec_stamp", 0)), str(wp.realm), int(wp.seed_n)]
	if sk != _stamp:
		clear()
		_stamp = sk
	var t0 := Time.get_ticks_msec()
	var left := false
	for c in _visible():
		var k := ck_key(c)
		if comp.has(k):
			continue
		if Time.get_ticks_msec() - t0 > BUDGET_MS:
			left = true
			break
		if not raw.has(k):
			raw[k] = MapStream.raw_chunk(vs, c.x, c.y)
			if raw.size() > 600:
				raw.clear()
		comp[k] = _compose(vs, c, raw[k])
	if not left and wp.map != null:
		wp.map.queue_redraw()
	elif left:
		wp.map.queue_redraw()
	return left

func _compose(vs: Dictionary, c: Vector2i, r: Dictionary) -> Dictionary:
	var res := DetailPaint.replay(vs, r, c.x, c.y) if DetailPaint.any(vs) else r
	var img := Image.create(CHUNK, CHUNK, false, Image.FORMAT_RGBA8)
	var furn := {}
	for pr in res.get("props", []):
		for dx in int(pr.get("w", 1)):
			for dy in int(pr.get("h", 1)):
				furn[Vector2i(int(pr.x) + dx, int(pr.y) + dy)] = true
	for y in CHUNK:
		for x in CHUNK:
			var i := y * CHUNK + x
			var col := WorldMapPanel.code_color(MapStream.atlas_code(int(res.cells[i]), int(res.ground[i])), "stone")
			if furn.has(Vector2i(x, y)) and int(res.cells[i]) != EngineBase.WALL:
				col = col.darkened(0.25)
			img.set_pixel(x, y, col)
	var objs: Array = []
	var base := c * CHUNK
	for o in res.get("objects", []):
		objs.append([base + Vector2i(int(o.x), int(o.y)), o])
	var labels: Array = []
	for l in res.get("labels", []):
		labels.append([Vector2(base) + Vector2(float(l.x), float(l.y)), str(l.get("text", ""))])
	var dg: Array = []
	for g in res.get("dgroups", []):
		dg.append([base + Vector2i(g.q), g])
	return {"tex": ImageTexture.create_from_image(img), "objs": objs, "labels": labels, "dg": dg}

# ================================================================ drawing

func draw(font: Font) -> void:
	var map: Control = wp.map
	var px: float = 1.0 / wp.spp
	var built := 0
	for c in _visible():
		var e = comp.get(ck_key(c), null)
		if e == null:
			continue
		built += 1
		map.draw_texture_rect(e.tex, wp.world_rect_screen(Rect2(Vector2(c * CHUNK), Vector2(CHUNK, CHUNK))), false)
	# A grid once squares are big enough to see.
	var va: Rect2 = wp.view_area_world()
	if px >= 10.0:
		var gc := Color(0, 0, 0, 0.22)
		for x in range(floori(va.position.x), ceili(va.end.x) + 1):
			var sx: float = wp.to_screen(Vector2(x, 0) - wp.origin()).x
			map.draw_line(Vector2(sx, 0), Vector2(sx, map.size.y), gc, 1.0)
		for y in range(floori(va.position.y), ceili(va.end.y) + 1):
			var sy: float = wp.to_screen(Vector2(0, y) - wp.origin()).y
			map.draw_line(Vector2(0, sy), Vector2(map.size.x, sy), gc, 1.0)
	# Objects, NPCs, groups, names.
	for c in _visible():
		var e = comp.get(ck_key(c), null)
		if e == null:
			continue
		if px >= 6.0:
			for ob in e.objs:
				_glyph(map, font, ob[0], ob[1], px)
		for g in e.dg:
			var p: Vector2 = wp.to_screen(Vector2(g[0]) + Vector2(0.5, 0.5) - wp.origin())
			var n := 0
			for m in g[1].m:
				n += int(m[1])
			map.draw_circle(p, maxf(6.0, px * 0.7) + 2.0, Color.BLACK)
			map.draw_circle(p, maxf(6.0, px * 0.7), Color("#c0392b"))
			wp._label(font, p + Vector2(-4, 5), str(n), Color.WHITE, 12)
			if px >= 8.0:
				wp._label(font, p + Vector2(maxf(8.0, px * 0.8), 5), DetailPaint.group_text(g[1]), Color("#ffb3a8"), 12)
		if px >= 8.0:
			for l in e.labels:
				var lp: Vector2 = wp.to_screen(l[0] - wp.origin())
				wp._label(font, lp - Vector2(font.get_string_size(str(l[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x * 0.5, -4), str(l[1]), Color("#ffe1a0"), 12)
	# The DM's buildings, outlined.
	var lv := DetailPaint.layer_rec(wp.spec, wp.realm)
	for id in lv.get("b", {}):
		var r := DetailPaint.bld_rect(lv.b[id])
		var sr: Rect2 = wp.world_rect_screen(Rect2(Vector2(r.position) + wp.origin(), Vector2(r.size)))
		map.draw_rect(sr, Color(UIKit.GOLD, 0.8), false, 2.0)
	# Where the tool would act.
	if str(wp.tool).begins_with("sq:") and wp.hover != null:
		var sq := square_at(wp.hover)
		var n: int = int(opt.brush) if wp.tool in ["sq:cell", "sq:erase"] else 1
		var a := sq - Vector2i(n / 2, n / 2)
		if wp.tool == "sq:building":
			var bs := building_size()
			a = sq - bs / 2
			n = 0
			map.draw_rect(wp.world_rect_screen(Rect2(Vector2(a) + wp.origin(), Vector2(bs))), Color(1, 1, 1, 0.9), false, 1.5)
		if n > 0:
			map.draw_rect(wp.world_rect_screen(Rect2(Vector2(a) + wp.origin(), Vector2(n, n))), Color(1, 1, 1, 0.9), false, 1.5)
	if built < _visible().size():
		wp._label(font, Vector2(8, 36), "Building the squares… %d / %d" % [built, _visible().size()], UIKit.GOLD, 13)

func _glyph(map: Control, font: Font, wc: Vector2i, o: Dictionary, px: float) -> void:
	var r: Rect2 = wp.world_rect_screen(Rect2(Vector2(wc), Vector2.ONE))
	var c := r.get_center()
	var k := str(o.get("k", ""))
	var kd: Dictionary = MapObjects.KINDS.get(k, {})
	var rad := maxf(2.5, px * 0.32)
	if kd.get("npc", false):
		map.draw_circle(c, rad + 1.5, Color.BLACK)
		map.draw_circle(c, rad, Color("#e8c37a"))
		if px >= 12.0:
			wp._label(font, c + Vector2(rad + 3, 4), str(o.get("name", "")), Color("#ffe1a0"), 12)
	elif kd.get("door", false):
		map.draw_rect(r.grow(-px * 0.18), Color("#a0662e") if not kd.get("secret", false) else Color("#a0662e", 0.45))
		map.draw_rect(r.grow(-px * 0.18), Color.BLACK, false, 1.0)
	elif k == "trap":
		map.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -rad), c + Vector2(rad, rad * 0.8), c + Vector2(-rad, rad * 0.8)]), Color("#ff6b5a"))
	elif kd.get("light", false) or k == "torch":
		map.draw_circle(c, rad, Color("#ffd166"))
	elif k in ["chest", "stash"]:
		map.draw_rect(r.grow(-px * 0.25), Color("#c9a14a"))
	else:
		map.draw_rect(r.grow(-px * 0.32), Color(0.75, 0.72, 0.65, 0.8))

# ================================================================ the 🔍 Squares section

func build_section(parent: Control) -> void:
	var ss := UIKit.section(parent, "🔍 Squares" if wp.realm == "" else "🔍 Squares of %s" % Realms.name_of(wp.realm), "painter.squares", true,
		"Zoom right in and edit single squares: terrain, doors, traps, lamps, buildings, NPCs and monsters")
	var zb := UIKit.btn("🔍 Zoom to squares", zoom_in, "Zoom the map in to the Squares zoom at its middle")
	zb.name = "ZoomSquares"
	ss.add_child(zb)
	var grid := HFlowContainer.new()
	grid.name = "SquareTools"
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	for t in TOOLS:
		var id: String = "sq:" + str(t[0])
		var b := UIKit.btn(str(t[1]), func(): wp.set_tool(id), str(t[2]))
		b.toggle_mode = true
		b.name = "Tool_sq_" + str(t[0])
		grid.add_child(b)
		wp.tool_btns[id] = b
	ss.add_child(grid)
	box = UIKit.vbox(4)
	box.name = "SquareOptions"
	ss.add_child(box)
	hint_lbl = UIKit.lbl("", 12, UIKit.MUTED)
	hint_lbl.name = "SquareHint"
	hint_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ss.add_child(hint_lbl)
	options()

func zoom_in() -> void:
	wp.spp = minf(wp.spp, 1.0 / 12.0)
	wp._view_changed()

func _add_opt(nm: String, items: Array, key: String, tip: String, rebuild := false) -> OptionButton:
	var o := UIKit.option(items, opt[key], func(id):
		opt[key] = id
		if rebuild:
			options.call_deferred())
	o.name = nm
	o.tooltip_text = tip
	box.add_child(o)
	return o

func _add_line(nm: String, key: String, ph: String) -> LineEdit:
	var ln := UIKit.line(str(opt[key]), ph, func(t): opt[key] = str(t))
	ln.name = nm
	box.add_child(ln)
	return ln

func _add_spin(nm: String, key: String, label: String, mn: float, mx: float) -> void:
	var row := UIKit.hbox(4)
	row.add_child(UIKit.lbl(label, 13))
	var sp := UIKit.spin(mn, mx, float(opt[key]), func(v): opt[key] = int(v))
	sp.name = nm
	UIKit.expand(sp)
	row.add_child(sp)
	box.add_child(row)

static func _monsters(none := false) -> Array:
	var out: Array = [["", "(none)"]] if none else []
	var ms: Array = Data.monsters.values()
	ms.sort_custom(func(a, b): return str(a.name) < str(b.name))
	for m in ms:
		out.append([str(m.id), "%s (CR %s)" % [str(m.name), str(m.get("cr", "?"))]])
	return out

static func _styles() -> Array:
	var out: Array = []
	for id in StructureBuilder.STYLE_MATS:
		out.append([id, TownPeoples.name_of(id) if TownPeoples.has(id) else str(id).capitalize()])
	return out

## The picked tool's options.
func options() -> void:
	if box == null:
		return
	UIKit.clear(box)
	var t := str(wp.tool)
	box.visible = t.begins_with("sq:")
	var hint := "Zoom right in (🔍) and pick a tool to edit single squares."
	match t:
		"sq:cell":
			_add_opt("SqCell", DetailPaint.CELLS, "cell", "What the squares become")
			_add_opt("SqBrush", [[1, "1 square"], [2, "2 × 2 squares"], [3, "3 × 3 squares"]], "brush", "How many squares a dab paints")
			hint = "Drag on the map to paint squares. Paint a square back to what the world made and the edit goes."
		"sq:erase":
			_add_opt("SqBrush", [[1, "1 square"], [2, "2 × 2 squares"], [3, "3 × 3 squares"]], "brush", "How many squares a dab rubs out")
			hint = "Drag over squares to give them back the terrain the world made."
		"sq:object":
			var items: Array = []
			for k in DetailPaint.OBJECTS:
				items.append([k, str(MapObjects.KINDS[k].name)])
			_add_opt("SqObject", items, "obj", "What to put down", true)
			if str(opt.obj) == "trap":
				var tr: Array = []
				for k in MapObjects.TRAPS:
					tr.append([k, str(MapObjects.TRAPS[k].name)])
				_add_opt("SqTrap", tr, "trap", "Which trap")
			if str(opt.obj) in ["door", "iron_door", "chest"]:
				var lc := UIKit.check("Locked", bool(opt.locked), func(on): opt.locked = on)
				lc.name = "SqLocked"
				box.add_child(lc)
				_add_spin("SqDC", "dc", "Lock DC", 5, 30)
			hint = "Click a square to put it there (it replaces what the world put on that square)."
		"sq:building":
			_add_opt("SqBuilding", DetailPaint.BUILDINGS, "bkind", "What kind of building")
			_add_opt("SqStyle", _styles(), "style", "Who built it: walls, floors and furnishings in their style")
			_add_opt("SqSize", DetailPaint.BSIZES, "bsize", "How big it is")
			_add_opt("SqSide", DetailPaint.SIDES, "side", "The wall with the door in it")
			hint = "Click where it stands. Buildings don't overlap; edit the inside with the other tools after."
		"sq:npc":
			_add_line("SqName", "name", "Name")
			_add_line("SqTitle", "title", "Title (Hermit, Captain…)")
			_add_line("SqGreet", "greet", "What they say first")
			_add_opt("SqRole", DetailPaint.ROLES, "role", "The quests they give: the game's own (from the nearest town), one you write, or none", true)
			if str(opt.role) == "custom":
				_add_line("SqQuestTitle", "qtitle", "The quest's title")
				_add_line("SqQuestIntro", "qintro", "What they ask of the party")
				_add_opt("SqQuestGoal", DetailPaint.QUEST_GOALS, "qkind", "What finishes it", true)
				if str(opt.qkind) == "speak":
					var nl := DetailPaint.npc_list(wp.spec, wp.realm)
					if nl.is_empty():
						box.add_child(UIKit.lbl("Place the NPC to speak with first.", 12, UIKit.MUTED))
					else:
						if not nl.any(func(e): return e[0] == str(opt.qto)):
							opt.qto = str(nl[0][0])
						_add_opt("SqQuestTo", nl, "qto", "Who the party must speak with")
				elif str(opt.qkind) == "kill":
					var gl := DetailPaint.group_list(wp.spec, wp.realm)
					if gl.is_empty():
						box.add_child(UIKit.lbl("Place the monster group first.", 12, UIKit.MUTED))
					else:
						if not gl.any(func(e): return e[0] == str(opt.qgrp)):
							opt.qgrp = str(gl[0][0])
						_add_opt("SqQuestGroup", gl, "qgrp", "Which of your monster groups to defeat")
				_add_spin("SqGold", "gp", "Reward gp", 0, 100000)
				_add_spin("SqXP", "xp", "Bonus XP", 0, 100000)
			hint = "Click where they stand. Quest givers take their work from the nearest town, as its own people do."
		"sq:group":
			var ms := _monsters()
			_add_opt("SqMonster1", ms, "m1", "Who is in the group")
			_add_spin("SqCount1", "n1", "How many", 1, 12)
			_add_opt("SqMonster2", _monsters(true), "m2", "Someone else with them (optional)")
			_add_spin("SqCount2", "n2", "How many", 1, 12)
			_add_line("SqGroupName", "gname", "The group's name (its leader takes it)")
			var sc := UIKit.check("Back each season while beaten", bool(opt.season), func(on): opt.season = on)
			sc.name = "SqSeason"
			box.add_child(sc)
			hint = "Click where they wait. They come when the party first comes near; beaten, they are gone for good unless ticked."
		"sq:remove":
			hint = "Click a building, a monster group or an object to take it away (the world's own objects too)."
	if hint_lbl != null:
		hint_lbl.text = hint if active() or not t.begins_with("sq:") else hint + " (Zoom in to the Squares zoom first: 🔍)"

func building_size() -> Vector2i:
	var sz: Array = StructureBuilder.SIZES.get(str(opt.bkind), [6, 6, 6, 6])
	var f: float = {"small": 0.0, "medium": 0.5, "large": 1.0}.get(str(opt.bsize), 0.5)
	var L := int(round(lerpf(float(sz[0]), float(sz[1]), f)))
	var D := int(round(lerpf(float(sz[2]), float(sz[3]), f)))
	return Vector2i(L, D) if str(opt.side) in ["north", "south"] else Vector2i(D, L)

# ================================================================ using the tools

## The planet-local square under view point q.
func square_at(q: Vector2) -> Vector2i:
	return DetailPaint.to_local(wp.vst(), Vector2i((q + wp.origin()).floor()))

func _brush_squares(q: Vector2) -> Array:
	var n := int(opt.brush)
	var a := square_at(q) - Vector2i(n / 2, n / 2)
	var out: Array = []
	for dy in n:
		for dx in n:
			out.append(a + Vector2i(dx, dy))
	return out

func begin(q: Vector2) -> void:
	if not active():
		wp.status_lbl.text = "Zoom in to the Squares zoom first (🔍 Zoom to squares)."
		return
	if wp.tool in ["sq:cell", "sq:erase"]:
		stroke = {"before": DetailPaint.snapshot(wp.spec, wp.realm), "n": 0}
		last_sq = null
		drag(q)
	else:
		down = q

func drag(q: Vector2) -> void:
	if stroke.is_empty():
		return
	var sq := square_at(q)
	if last_sq != null and last_sq == sq:
		return
	last_sq = sq
	var n := DetailPaint.paint_cells(wp.spec, wp.vst_detail(), wp.realm, _brush_squares(q), int(opt.cell) if wp.tool == "sq:cell" else -1)
	if n > 0:
		stroke.n = int(stroke.n) + n
		wp._after_detail(false)

func finish() -> void:
	if not stroke.is_empty():
		var rec := DetailPaint.undo_rec(wp.spec, wp.realm, stroke.before)
		stroke = {}
		if not rec.is_empty():
			wp.history.push(rec)
			wp._after_detail(true)
		return
	if down != null:
		var q: Vector2 = down
		down = null
		use_at(q)

func drawing() -> bool:
	return not stroke.is_empty() or down != null

## Use the picked one-click tool at view point q. Returns what happened ("" nothing).
func use_at(q: Vector2) -> String:
	var sq := square_at(q)
	var before := DetailPaint.snapshot(wp.spec, wp.realm)
	var said := ""
	match str(wp.tool):
		"sq:object":
			var rec := {"k": str(opt.obj)}
			if str(opt.obj) == "trap":
				rec = MapObjects.make_trap(str(opt.trap), Vector2i.ZERO)
			if str(opt.obj) in ["door", "iron_door", "chest"] and bool(opt.locked):
				rec.locked = true
				rec.dc = int(opt.dc)
			if DetailPaint.put_object(wp.spec, wp.realm, sq, rec):
				said = "%s put down." % str(MapObjects.KINDS[str(opt.obj)].name)
		"sq:building":
			var bs := building_size()
			var id := DetailPaint.add_building(wp.spec, wp.vst_detail(), wp.realm, sq - bs / 2, str(opt.bkind), str(opt.style), str(opt.bsize), str(opt.side))
			said = "%s placed." % DetailPaint._bname(str(opt.bkind)).capitalize() if id != "" else "No room there: buildings don't overlap."
		"sq:npc":
			var f := {"name": opt.name, "title": opt.title, "greet": opt.greet, "role": opt.role}
			if str(opt.role) == "custom":
				f.cq = {"title": opt.qtitle, "intro": opt.qintro, "kind": opt.qkind, "to": opt.qto, "grp": opt.qgrp, "gp": opt.gp, "xp": opt.xp}
			if DetailPaint.add_npc(wp.spec, wp.realm, sq, f) != "":
				said = "%s placed." % (str(opt.name) if str(opt.name) != "" else "Someone")
		"sq:group":
			var mons: Array = [[str(opt.m1), int(opt.n1)]]
			if str(opt.m2) != "":
				mons.append([str(opt.m2), int(opt.n2)])
			if DetailPaint.add_group(wp.spec, wp.realm, sq, mons, str(opt.gname), bool(opt.season)) != "":
				said = "Monsters placed."
		"sq:remove":
			var what := DetailPaint.remove_at(wp.spec, wp.realm, sq)
			said = "The %s is gone." % what if what != "" else "Nothing to take away there."
	var rec2 := DetailPaint.undo_rec(wp.spec, wp.realm, before)
	if not rec2.is_empty():
		wp.history.push(rec2)
		wp._after_detail(true)
		if str(wp.tool) == "sq:group" or str(wp.tool) == "sq:npc":
			options()   # (the quest pickers list the new one)
	if said != "":
		wp.status_lbl.text = said
	return said

## What is on square q at the Squares zoom: "Wall · a door".
func info_at(q: Vector2) -> String:
	var wc := Vector2i((q + wp.origin()).floor())
	var c := Vector2i(floori(float(wc.x) / CHUNK), floori(float(wc.y) / CHUNK))
	var e = comp.get(ck_key(c), null)
	if e == null:
		return ""
	var r: Dictionary = raw.get(ck_key(c), {})
	var res := DetailPaint.replay(wp.vst(), r, c.x, c.y) if not r.is_empty() and DetailPaint.any(wp.vst()) else r
	if res.is_empty():
		return ""
	var v := int(res.cells[(wc.y - c.y * CHUNK) * CHUNK + (wc.x - c.x * CHUNK)])
	var bits: Array = [["Floor", "Wall", "Difficult ground", "Water", "Pit"][clampi(v, 0, 4)]]
	for ob in e.objs:
		if ob[0] == wc:
			bits.append(str(ob[1].get("name", MapObjects.KINDS.get(str(ob[1].get("k", "")), {}).get("name", ""))))
	var lv := DetailPaint.layer_rec(wp.spec, wp.realm)
	if lv.get("c", {}).has(DetailPaint.key(square_at(q))):
		bits.append("(your edit)")
	return "  ·  ".join(bits) + "  ·  square %s" % DetailPaint.key(square_at(q))
