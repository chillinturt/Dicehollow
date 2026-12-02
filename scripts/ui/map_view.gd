extends Node2D
## Draws the battle grid: floor, walls, terrain, spell zones, spawn points and interaction highlights.

const CELL := 64

const THEMES := {
	"stone": {"floor_a": Color("#3b3646"), "floor_b": Color("#37323f"), "wall": Color("#17141d"), "wall_top": Color("#5a5168"), "grid": Color(1, 1, 1, 0.06)},
	"forest": {"floor_a": Color("#2f4a2c"), "floor_b": Color("#2b4428"), "wall": Color("#16241a"), "wall_top": Color("#3f6b3a"), "grid": Color(1, 1, 1, 0.05)},
	"cave": {"floor_a": Color("#3d3328"), "floor_b": Color("#382f25"), "wall": Color("#15100c"), "wall_top": Color("#5c4a38"), "grid": Color(1, 1, 1, 0.05)},
	"tavern": {"floor_a": Color("#5a3f28"), "floor_b": Color("#543a25"), "wall": Color("#21160e"), "wall_top": Color("#7a5a3a"), "grid": Color(0, 0, 0, 0.12)},
	"snow": {"floor_a": Color("#c9d3dc"), "floor_b": Color("#c2ccd6"), "wall": Color("#56606e"), "wall_top": Color("#8f9aa8"), "grid": Color(0, 0, 0, 0.08)},
	"swamp": {"floor_a": Color("#36442c"), "floor_b": Color("#323f29"), "wall": Color("#1a2214"), "wall_top": Color("#4d5e34"), "grid": Color(1, 1, 1, 0.05)},
	"ruins": {"floor_a": Color("#3a4038"), "floor_b": Color("#363c34"), "wall": Color("#1b1e1b"), "wall_top": Color("#6a706a"), "grid": Color(1, 1, 1, 0.05)},
	"badlands": {"floor_a": Color("#6b5640"), "floor_b": Color("#65513c"), "wall": Color("#2e2218"), "wall_top": Color("#8f7556"), "grid": Color(0, 0, 0, 0.1)},
	"village": {"floor_a": Color("#4a5a36"), "floor_b": Color("#465534"), "wall": Color("#1f2a17"), "wall_top": Color("#3f5a30"), "grid": Color(1, 1, 1, 0.05)},
	"dwarfhold": {"floor_a": Color("#3e3a3c"), "floor_b": Color("#3a3638"), "wall": Color("#141214"), "wall_top": Color("#4a4448"), "grid": Color(1, 1, 1, 0.05)},
	"glade": {"floor_a": Color("#35532d"), "floor_b": Color("#324e2a"), "wall": Color("#15261a"), "wall_top": Color("#2f5a2a"), "grid": Color(1, 1, 1, 0.05)},
	"beach": {"floor_a": Color("#7a7650"), "floor_b": Color("#75714c"), "wall": Color("#3a3826"), "wall_top": Color("#8a8460"), "grid": Color(0, 0, 0, 0.08)},
}
## Theme choices for the DM's map tab: [id, label].
const THEME_CHOICES := [["stone", "Theme: Dungeon stone"], ["cave", "Theme: Cave"], ["forest", "Theme: Forest"], ["tavern", "Theme: Tavern"],
	["snow", "Theme: Snow"], ["swamp", "Theme: Swamp"], ["ruins", "Theme: Ruins / graveyard"], ["badlands", "Theme: Badlands / mountain"],
	["village", "Theme: Village"], ["dwarfhold", "Theme: Dwarven hold"], ["glade", "Theme: Elven glade"], ["beach", "Theme: Coast"]]

var state: Dictionary = {}
var reach_cells: Dictionary = {}
var path_cells: Array = []
var area_cells: Array = []
var area_color := Color(1, 0.5, 0.2)
## The hovered move path leaves an enemy's reach (an opportunity attack): drawn in red.
var path_danger := false
var target_cells: Array = []
## Cells of objects (MapObjects) the aimed action can be used on: outlined in gold.
var object_cells: Array = []
var range_center := Vector2.ZERO
var range_ft := 0
var hover := Vector2i(-1, -1)
var show_spawns := false
## Place names (taverns, shops, the town) drawn over the map.
var show_labels := true
## Fog of war (a Fog.view_for result; {} = none). fog_dm: the DM sees through it, only shaded.
var fog: Dictionary = {}
var fog_dm := false
## The DM sees traps and secret doors nobody has found yet (not while previewing the party's view).
var show_secrets := false
var light := PackedByteArray()   # light level per cell (Lighting); empty when the whole map is brightly lit
## The DM's screen: with the background image on top, terrain is outlined faintly so it can be lined up.
var terrain_hint := false
## Lining up the background (BgAlignPanel): the whole picture is shown (dimmed outside the map) at bg_alpha with a
## bright grid, corner handles, and the calibration box being drawn (map pixels). bg_preview: the rect being
## dragged, drawn instead of the saved one until the DM lets go.
var aligning := false
var bg_alpha := 1.0
var bg_preview: Array = []
var align_box := Rect2()
const HANDLE := 9.0
## The ruler (R): [from, to] cells, or empty. Distances as the game moves: every square 5 ft, diagonals too.
var ruler: Array = []
## Pings on the map: [{"cell", "color", "who", "t"}], each shown for PING_TIME seconds.
var pings: Array = []
const PING_TIME := 2.4
## Other people's rulers: peer -> {"from", "to", "who", "color", "t"} (see set_shared_ruler).
var shared_rulers: Dictionary = {}
const SHARED_RULER_TIME := 4.0

## The line being drawn right now (map squares) and its colour (battle "draw" mode).
var draft := PackedVector2Array()
var draft_color := Color("#ffd166")

func _ready() -> void:
	Session.bg_arrived.connect(func(_k): queue_redraw())

## Lines drawn on the map (state.drawings, see Drawings), then the one being drawn.
func _draw_drawings() -> void:
	for l in state.get("drawings", []):
		var pts: Array = l.get("pts", [])
		if pts.size() < 4:
			continue
		var pv := PackedVector2Array()
		for i in range(0, pts.size() - 1, 2):
			pv.append(Vector2(float(pts[i]), float(pts[i + 1])) * CELL)
		var cs := str(l.get("col", "#ffd166"))
		draw_polyline(pv, Color(Color(cs) if Color.html_is_valid(cs) else Color("#ffd166"), 0.9), float(l.get("w", 3)), true)
	if draft.size() >= 2:
		var dv := PackedVector2Array()
		for p in draft:
			dv.append(p * CELL)
		draw_polyline(dv, Color(draft_color, 0.9), 3.0, true)

func add_ping(cell: Vector2i, col: Color, who: String) -> void:
	pings.append({"cell": cell, "color": col, "who": who, "t": 0.0})
	queue_redraw()

func _process(delta: float) -> void:
	if pings.is_empty() and shared_rulers.is_empty():
		return
	for p in pings:
		p.t = float(p.t) + delta
	pings = pings.filter(func(p): return float(p.t) < PING_TIME)
	for k in shared_rulers.keys():
		shared_rulers[k].t = float(shared_rulers[k].t) + delta
		if float(shared_rulers[k].t) >= SHARED_RULER_TIME:
			shared_rulers.erase(k)
	queue_redraw()

## The ruler's length in feet between two cells (5 ft a square, diagonals included).
static func ruler_feet(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y)) * 5

func _draw_ruler() -> void:
	if ruler.size() >= 2:
		_draw_one_ruler(ruler[0], ruler[1], Color("#ffd166"), "", 1.0)
	for k in shared_rulers:
		var r: Dictionary = shared_rulers[k]
		var fade := clampf((SHARED_RULER_TIME - float(r.t)) / 0.5, 0.0, 1.0)
		_draw_one_ruler(r.from, r.to, r.color, str(r.who), 0.75 * fade)

## Someone else's ruler (Session.ruler_shared): drawn faded with their name until they put it away, or until it
## hasn't moved for SHARED_RULER_TIME seconds. from = (-1, -1) takes it away.
func set_shared_ruler(peer: int, from: Vector2i, to: Vector2i, who: String, col: Color) -> void:
	if from == Vector2i(-1, -1):
		shared_rulers.erase(peer)
	else:
		shared_rulers[peer] = {"from": from, "to": to, "who": who, "color": col, "t": 0.0}
	queue_redraw()

func _draw_one_ruler(fc: Vector2i, tc: Vector2i, col: Color, who: String, alpha: float) -> void:
	var a := Vector2(fc) * CELL + Vector2(CELL, CELL) * 0.5
	var b := Vector2(tc) * CELL + Vector2(CELL, CELL) * 0.5
	col = Color(col, alpha)
	draw_line(a, b, Color(0, 0, 0, 0.55 * alpha), 6, true)
	draw_line(a, b, col, 3, true)
	draw_circle(a, 7, col)
	draw_circle(b, 7, col)
	var ft := ruler_feet(fc, tc)
	var txt := ("%s: %d ft" % [who, ft]) if who != "" else "%d ft" % ft
	var font := ThemeDB.fallback_font
	var sz := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 22)
	var at := b + Vector2(14, -14)
	draw_rect(Rect2(at - Vector2(6, sz.y - 2), sz + Vector2(12, 6)), Color(0.08, 0.06, 0.1, 0.85 * alpha))
	draw_string(font, at, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, col)

func _draw_pings() -> void:
	for p in pings:
		var c := Vector2(p.cell) * CELL + Vector2(CELL, CELL) * 0.5
		var f := float(p.t) / PING_TIME
		var col: Color = p.color
		for k in 3:
			var g := fmod(f * 2.0 + k / 3.0, 1.0)
			draw_arc(c, CELL * (0.2 + g * 1.1), 0, TAU, 40, Color(col, (1.0 - g) * (1.0 - f) * 0.95), 4)
		draw_circle(c, CELL * 0.14, Color(col, 1.0 - f))
		draw_string(ThemeDB.fallback_font, c + Vector2(CELL * 0.4, -CELL * 0.4), str(p.who), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1, 1, 1, 1.0 - f))

func set_state(st: Dictionary) -> void:
	state = st
	queue_redraw()

func cell_rect(p: Vector2i) -> Rect2:
	return Rect2(Vector2(p) * CELL, Vector2(CELL, CELL))

## Where the background picture is drawn, in map pixels.
func bg_pixel_rect() -> Rect2:
	var r := BgAlign.clean_rect(bg_preview)
	var cr: Rect2 = Rect2(r[0], r[1], r[2], r[3]) if not r.is_empty() else BgAlign.effective_rect(state)
	return Rect2(cr.position * CELL, cr.size * CELL)

func _draw_background(tex: Texture2D, w: int, h: int) -> void:
	var r := bg_pixel_rect()
	var map_r := Rect2(0, 0, w * CELL, h * CELL)
	var ts := tex.get_size()
	if aligning:
		# The whole picture, so the DM sees what lies off the map; the part on the map at full chosen opacity.
		draw_texture_rect(tex, r, false, Color(1, 1, 1, bg_alpha * 0.45))
	var inter := r.intersection(map_r)
	if inter.size.x <= 0 or inter.size.y <= 0:
		return
	var src := Rect2((inter.position - r.position) / r.size * ts, inter.size / r.size * ts)
	draw_texture_rect_region(tex, inter, src, Color(1, 1, 1, bg_alpha if aligning else 1.0))

## The grid lines: the map's grid_style when the DM set one, else the theme's (brighter over a picture). While
## lining a picture up they are always drawn, bright.
func _grid_color(th: Dictionary, has_bg: bool) -> Color:
	if aligning:
		return Color(0.35, 1.0, 0.85, 0.85)
	var gs := BgAlign.clean_style(state.get("grid_style", {}))
	if not gs.is_empty():
		return Color(Color(gs.color), gs.alpha) if gs.show else Color(0, 0, 0, 0)
	return Color(1, 1, 1, 0.22) if has_bg else th.grid

func _draw_align_overlay(w: int, h: int) -> void:
	var r := bg_pixel_rect()
	draw_rect(Rect2(0, 0, w * CELL, h * CELL), Color(1, 0.85, 0.3, 0.9), false, 2.0)
	draw_rect(r, Color(1, 1, 1, 0.7), false, 1.5)
	for c in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
		draw_rect(Rect2(c - Vector2(HANDLE, HANDLE), Vector2(HANDLE, HANDLE) * 2), Color("#e8b84a"))
		draw_rect(Rect2(c - Vector2(HANDLE, HANDLE), Vector2(HANDLE, HANDLE) * 2), Color(0, 0, 0, 0.8), false, 1.5)
	if align_box.size.x > 0 and align_box.size.y > 0:
		draw_rect(align_box, Color(1, 0.3, 0.8, 0.18))
		draw_rect(align_box, Color(1, 0.3, 0.8, 0.95), false, 2.0)

## Hidden terrain under a background image drawn on top: a light tint and outline per terrain cell (DM only).
const HINT_COLORS := {EngineBase.WALL: Color(1.0, 0.35, 0.3), EngineBase.DIFFICULT: Color(0.95, 0.8, 0.3),
	EngineBase.WATER: Color(0.35, 0.7, 1.0), EngineBase.PIT: Color(0.75, 0.45, 1.0)}

func _draw_terrain_hint(cells: PackedByteArray, w: int, h: int) -> void:
	for y in h:
		for x in w:
			var col: Variant = HINT_COLORS.get(int(cells[y * w + x]))
			if col == null:
				continue
			var r := cell_rect(Vector2i(x, y))
			draw_rect(r, Color(col, 0.14))
			draw_rect(r.grow(-2), Color(col, 0.45), false, 1.5)

func _draw() -> void:
	if state.is_empty():
		return
	var w: int = state.w
	var h: int = state.h
	var th: Dictionary = THEMES.get(state.get("theme", "stone"), THEMES.stone)
	var cells: PackedByteArray = state.cells
	draw_rect(Rect2(-CELL * 0.25, -CELL * 0.25, w * CELL + CELL * 0.5, h * CELL + CELL * 0.5), Color("#0b0910"))
	var bg_tex: Texture2D = CharacterStore.bg_texture(str(state.get("bg", "")))
	var wa := 0.55 if bg_tex else 1.0   # terrain is see-through over a background image
	if bg_tex:
		_draw_background(bg_tex, w, h)
	# Map dressing: ground materials per cell, furniture and props (see MapDecor).
	var ground: PackedByteArray = state.get("ground", PackedByteArray())
	var has_ground := ground.size() == w * h
	var props: Array = state.get("props", []) + MapObjects.as_props(state.get("objects", []), show_secrets, state)
	var cov: Dictionary = MapDecor.covered(props) if not props.is_empty() else {}
	var fa := 0.55 if bg_tex else 1.0
	# Image on top: the background already shows the walls, water and so on, so the terrain still sets the
	# rules but isn't painted (nor are the generator's ground and decor). Placed objects stay visible. The DM
	# gets a faint outline of the terrain to line it up with the picture.
	var img_top: bool = bg_tex != null and bool(state.get("bg_top", false))
	if img_top:
		props = MapObjects.as_props(state.get("objects", []), show_secrets, state)
		cov = MapDecor.covered(props) if not props.is_empty() else {}
		if terrain_hint:
			_draw_terrain_hint(cells, w, h)
	for y in (0 if img_top else h):
		for x in w:
			var v = cells[y * w + x]
			var r = cell_rect(Vector2i(x, y))
			var gc: int = ground[y * w + x] if has_ground else 0
			var base: Color = th.floor_a if (x + y) % 2 == 0 else th.floor_b
			# Deterministic speckle so floors don't look flat.
			var n = float((x * 73856093) ^ (y * 19349663)) / 4294967296.0
			base = base.lightened(fposmod(n, 0.04))
			match v:
				EngineBase.WALL:
					if MapDecor.free_standing(cov, Vector2i(x, y)):
						# A tree, forge or tent stands here: floor under it, the prop is drawn on top.
						if gc > 0:
							MapDecor.draw_floor(self, r, gc, x, y, true, fa)
						elif not bg_tex:
							draw_rect(r, base)
					elif gc > 0:
						MapDecor.draw_wall(self, r, gc, x, y, true, wa)
					else:
						draw_rect(r, Color(th.wall, wa))
						draw_rect(Rect2(r.position + Vector2(3, 3), r.size - Vector2(6, 12)), Color(th.wall_top, wa))
						draw_rect(Rect2(r.position + Vector2(3, r.size.y - 9), Vector2(r.size.x - 6, 6)), th.wall.darkened(0.3))
				EngineBase.DIFFICULT:
					if gc > 0:
						MapDecor.draw_floor(self, r, gc, x, y, true, fa)
					else:
						draw_rect(r, Color(base.darkened(0.12), 0.3 if bg_tex else 1.0))
					if not cov.has(Vector2i(x, y)):
						var b2: Color = MapDecor.FLOORS.get(gc, base) if gc > 0 else base
						for i in 5:
							var p = r.position + Vector2(10 + (i * 23) % 44, 12 + (i * 17) % 40)
							draw_circle(p, 4.0, b2.darkened(0.45))
							draw_circle(p + Vector2(-1, -1), 2.5, b2.lightened(0.1))
				EngineBase.WATER:
					# Deep water (the open sea, a lake's middle) is darker than the shallows.
					var deep: bool = gc == MapGenerator.G_DEEP
					draw_rect(r, Color(MapDecor.DEEP_WATER if deep else Color(0.14, 0.32, 0.48), 0.45 if bg_tex else 1.0))
					var wave := Color("#2f6290") if deep else Color("#4a86b8")
					draw_line(r.position + Vector2(8, 22), r.position + Vector2(28, 18), wave, 2)
					draw_line(r.position + Vector2(30, 44), r.position + Vector2(54, 40), wave, 2)
				EngineBase.PIT:
					draw_rect(r, Color(0.02, 0.016, 0.03, 0.6 if bg_tex else 1.0))
					draw_rect(r, Color("#2a2230"), false, 2)
				_:
					if gc > 0:
						MapDecor.draw_floor(self, r, gc, x, y, true, fa)
					elif not bg_tex:
						draw_rect(r, base)
	if not props.is_empty():
		MapDecor.draw_props(self, props, Vector2.ZERO, CELL)
	# Damaged objects: a small health bar along the bottom of the cell.
	for o in state.get("objects", []):
		if int(o.get("max_hp", 0)) > 0 and int(o.hp) < int(o.max_hp) and not MapObjects.kind(o).get("fixed", false):
			var rr := cell_rect(o.pos)
			var bar := Rect2(rr.position + Vector2(8, CELL - 9), Vector2(CELL - 16, 5))
			draw_rect(bar, Color(0, 0, 0, 0.6))
			draw_rect(Rect2(bar.position, Vector2(bar.size.x * clampf(float(o.hp) / float(o.max_hp), 0, 1), bar.size.y)), Color("#e8b84a"))
	# Grid lines.
	var gcol := _grid_color(th, bg_tex != null)
	if gcol.a > 0.0:
		var gw := 1.5 if aligning else 1.0
		for x in w + 1:
			draw_line(Vector2(x * CELL, 0), Vector2(x * CELL, h * CELL), gcol, gw)
		for y in h + 1:
			draw_line(Vector2(0, y * CELL), Vector2(w * CELL, y * CELL), gcol, gw)
	if aligning and bg_tex:
		_draw_align_overlay(w, h)
	# Spell zones.
	for z in state.get("zones", []):
		if z.get("hidden", false) or not z.cells.any(_shown):
			continue
		var col = Color(z.get("color", "#c8a0ff"))
		col.a = 0.28
		for p in z.cells:
			draw_rect(cell_rect(p), col)
		if z.cells.size() > 0:
			draw_string(ThemeDB.fallback_font, Vector2(z.cells[0]) * CELL + Vector2(4, 14), z.name, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.8))
	# Loose items on the ground (magic stones): small glowing pebbles, several per cell fanned out.
	var per_cell = {}
	for it in state.get("items", []):
		var k: Vector2i = it.pos
		if not _shown(k):
			continue
		var i: int = per_cell.get(k, 0)
		per_cell[k] = i + 1
		var cen2 = Vector2(k) * CELL + Vector2(CELL * 0.5, CELL * 0.72) + Vector2((i % 3 - 1) * 11, -(i / 3) * 10)
		draw_circle(cen2, 9.0, Color(0.75, 0.6, 1.0, 0.25))
		draw_circle(cen2, 5.0, Color("#8c7fa8"))
		draw_circle(cen2 + Vector2(-1.5, -1.5), 2.2, Color("#e6dcff"))
	# Invoke Duplicity: the cleric's illusory duplicates, drawn as faint copies of its token.
	for cc in state.get("combatants", {}).values():
		for e in cc.get("effects", []):
			if str(e.get("tag", "")) != "duplicity":
				continue
			for q in e.get("dups", []):
				if not q is Vector2i or not _shown(q):
					continue
				var dr := cell_rect(q)
				var dcol := Color(str(cc.get("color", "#7a5cff")))
				dcol.a = 0.35
				draw_circle(dr.get_center(), CELL * 0.38, dcol)
				draw_arc(dr.get_center(), CELL * 0.38, 0, TAU, 32, Color(0.85, 0.75, 1.0, 0.8), 2)
				draw_string(ThemeDB.fallback_font, dr.position + Vector2(3, CELL - 5), "Duplicate", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(1, 1, 1, 0.75))
	# Manifest Mind (Order of Scribes): the spellbook's spectral mind, a pale glowing shape in its space.
	for cc in state.get("combatants", {}).values():
		for e in cc.get("effects", []):
			if str(e.get("tag", "")) != "manifest_mind" or not e.get("pos", null) is Vector2i or not _shown(e.pos):
				continue
			var mr := cell_rect(e.pos)
			draw_circle(mr.get_center(), CELL * 0.34, Color(0.62, 0.85, 1.0, 0.22))
			draw_arc(mr.get_center(), CELL * 0.34, 0, TAU, 32, Color(0.75, 0.92, 1.0, 0.85), 2)
			draw_circle(mr.get_center(), CELL * 0.12, Color(0.9, 0.97, 1.0, 0.8))
			draw_string(ThemeDB.fallback_font, mr.position + Vector2(3, CELL - 5), "Mind", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(1, 1, 1, 0.75))
	# Rope Tricks: a rope hanging from the shimmer of the entrance overhead.
	for rp in state.get("ropes", []):
		if not _shown(rp.pos):
			continue
		var rr = cell_rect(rp.pos)
		var top = rr.position + Vector2(CELL * 0.5, 9)
		var rope_pts = PackedVector2Array()
		for i in 9:
			var f = i / 8.0
			rope_pts.append(top + Vector2(sin(f * TAU * 1.5) * 3.0, 4 + f * (CELL - 30)))
		draw_polyline(rope_pts, Color("#3a2c1a"), 5, true)
		draw_polyline(rope_pts, Color("#d9b77a"), 2.5, true)
		draw_set_transform(top, 0.0, Vector2(1.0, 0.45))
		draw_circle(Vector2.ZERO, 15, Color(0.75, 0.6, 1.0, 0.22))
		draw_arc(Vector2.ZERO, 15, 0, TAU, 32, Color(0.85, 0.75, 1.0, 0.9), 2)
		draw_set_transform(Vector2.ZERO)
		draw_string(ThemeDB.fallback_font, rr.position + Vector2(3, CELL - 5), str(rp.get("name", "Rope Trick")), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(1, 1, 1, 0.8))
	# Auras around casters.
	for c in state.get("combatants", {}).values():
		if c.get("dead", false) or not (fog.is_empty() or fog_dm or Fog.sees(fog, Session.vengine, c)):
			continue
		for e in c.effects:
			var a: Dictionary = e.get("aura", {})
			if not a.is_empty():
				var cen = (Vector2(c.pos) + Vector2(c.sz, c.sz) * 0.5) * CELL
				var rad = (float(a.get("radius", 10)) / 5.0 + c.sz * 0.5) * CELL
				var col2 = Color("#fff2a8") if a.has("temp_hp") else Color("#c8a0ff")
				draw_circle(cen, rad, Color(col2, 0.07))
				draw_arc(cen, rad, 0, TAU, 64, Color(col2, 0.5), 2)
	_draw_npcs()
	if show_labels:
		MapDecor.draw_labels(self, state.get("labels", []), Vector2.ZERO, CELL)
	_draw_light(w, h)
	_draw_fog(w, h)
	if show_spawns:
		for p in state.get("spawns", []):
			var r2 = cell_rect(p)
			draw_rect(r2.grow(-6), Color(0.3, 0.7, 1, 0.25))
			draw_string(ThemeDB.fallback_font, r2.position + Vector2(10, 38), "START", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.6, 0.85, 1))
	# Movement range.
	for p in reach_cells:
		if not reach_cells[p].get("occupied", false):
			draw_rect(cell_rect(p).grow(-2), Color(0.35, 0.65, 1.0, 0.13))
	# Weapon/spell range ring.
	if range_ft > 0:
		draw_arc(range_center, (range_ft / 5.0 + 0.5) * CELL, 0, TAU, 96, Color(1, 0.85, 0.4, 0.45), 2)
	for p in target_cells:
		draw_rect(cell_rect(p).grow(-3), Color(1, 0.3, 0.25, 0.22))
	# Objects the action being aimed can be used on.
	for p in object_cells:
		draw_rect(cell_rect(p).grow(-4), Color(1, 0.82, 0.4, 0.85), false, 3)
	for p in area_cells:
		draw_rect(cell_rect(p), Color(area_color, 0.32))
		draw_rect(cell_rect(p), Color(area_color, 0.6), false, 1)
	if path_cells.size() > 1:
		var pts = PackedVector2Array()
		for p in path_cells:
			pts.append(Vector2(p) * CELL + Vector2(CELL, CELL) * 0.5)
		var pc := Color(1, 0.4, 0.35) if path_danger else Color(1, 0.9, 0.5)
		draw_polyline(pts, Color(pc, 0.85), 4, true)
		draw_circle(pts[pts.size() - 1], 8, pc)
	if hover.x >= 0 and hover.x < w and hover.y >= 0 and hover.y < h:
		draw_rect(cell_rect(hover), Color(1, 1, 1, 0.5), false, 2)
	_draw_drawings()
	_draw_ruler()
	_draw_pings()

## NPCs (Quests): a portrait disc with a gold rim and their name, a bounty board's notices are a prop. Over
## their heads a ! (work on offer) or ? (a quest to hand in). Then the goals of quests under way that lie on this
## map: a gold ring with a scroll.
func _draw_npcs() -> void:
	var font := ThemeDB.fallback_font
	for o in state.get("objects", []):
		if not o is Dictionary or not Quests.is_npc(o) or not o.get("pos", null) is Vector2i:
			continue
		var secret := Quests.secret_npc(o)
		if secret and not show_secrets:
			continue
		var r := cell_rect(o.pos)
		var cen := r.get_center()
		var a := 0.5 if secret else 1.0
		if str(o.get("k", "")) == "npc":
			var col := Color(str(o.get("color", "#5f6b73")))
			draw_circle(cen + Vector2(2, 3), CELL * 0.4, Color(0, 0, 0, 0.35 * a))
			var tex: Texture2D = PortraitTemplates.preview(str(o.get("icon", "hood")), col, 64)
			if tex:
				draw_texture_rect(tex, Rect2(cen - Vector2(CELL, CELL) * 0.4, Vector2(CELL, CELL) * 0.8), false, Color(1, 1, 1, a))
			else:
				draw_circle(cen, CELL * 0.38, Color(col, a))
			draw_arc(cen, CELL * 0.4, 0, TAU, 40, Color(UIKit.GOLD, 0.95 * a), 3)
			var nm := str(o.get("name", "")).split(" ")[0]
			var tw := font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			var tp := Vector2(cen.x - tw * 0.5, r.end.y + 9)
			draw_rect(Rect2(tp + Vector2(-3, -11), Vector2(tw + 6, 14)), Color(0, 0, 0, 0.55 * a))
			draw_string(font, tp, nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 0.93, 0.75, a))
		if secret:
			draw_string(font, r.position + Vector2(3, 12), "hidden", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("#c8a0ff"))
		var mark := Quests.npc_mark(state, o)
		if mark != "":
			var mc := r.position + Vector2(CELL * 0.82, CELL * 0.08)
			draw_circle(mc, 11, Color("#2a1f10"))
			draw_circle(mc, 9, Color("#ffd166") if mark == "!" else Color("#8fd0ff"))
			draw_string(font, mc + Vector2(-4 if mark == "!" else -5, 6), mark, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color("#2a1f10"))
	for q in state.get("quests", []):
		if not q is Dictionary or str(q.get("status", "")) != "active" or not str(q.get("target", {}).get("kind", "")) in ["kill", "fetch"]:
			continue
		var p := Quests.target_cell(state, q)
		if p.x < 0:
			continue
		var c2 := cell_rect(p).get_center()
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 400.0)
		draw_arc(c2, CELL * (1.6 + 0.15 * pulse), 0, TAU, 48, Color(1, 0.82, 0.4, 0.55), 3)
		draw_arc(c2, CELL * 2.4, 0, TAU, 48, Color(1, 0.82, 0.4, 0.2), 2)
		draw_string(font, c2 + Vector2(-CELL * 0.9, -CELL * 1.7), "Quest: " + str(q.get("title", "")), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1, 0.88, 0.55, 0.9))

## Whether things on cell p (zones, items, ropes) are drawn: in sight, or the DM is looking.
func _shown(p: Vector2i) -> bool:
	if fog.is_empty() or fog_dm:
		return true
	var w: int = state.w
	return p.x >= 0 and p.y >= 0 and p.x < w and p.y < int(state.h) and fog.visible[p.y * w + p.x] == 1

## Fog of war over the map. Out of sight: dimmed. Never seen, with hard fog: black. The DM gets the
## same picture, only faint, so they can tell what the party can and can't see.
func _draw_fog(w: int, h: int) -> void:
	if fog.is_empty():
		return
	var hard: bool = fog.mode == "hard"
	var vis: PackedByteArray = fog.visible
	var known: PackedByteArray = fog.explored
	var dim := Color(0.03, 0.02, 0.06, 0.22 if fog_dm else 0.58)
	var black := Color(0.04, 0.035, 0.06, 0.45) if fog_dm else Color("#0b0910")
	for y in h:
		# Runs of same-shaded cells in a row are drawn as one rectangle.
		var x := 0
		while x < w:
			var i := y * w + x
			var shade := 0 if vis[i] else (2 if hard and not known[i] else 1)
			var x2 := x + 1
			while x2 < w:
				var j := y * w + x2
				if (0 if vis[j] else (2 if hard and not known[j] else 1)) != shade:
					break
				x2 += 1
			if shade > 0:
				draw_rect(Rect2(x * CELL, y * CELL, (x2 - x) * CELL, CELL), black if shade == 2 else dim)
			x = x2
	# A soft edge where sight ends, so the boundary doesn't look like a grid of tiles.
	if not fog_dm:
		var edge := Color(dim, dim.a * 0.45)
		for y in h:
			for x in w:
				if not vis[y * w + x]:
					continue
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var q: Vector2i = Vector2i(x, y) + d
					if q.x < 0 or q.y < 0 or q.x >= w or q.y >= h or vis[q.y * w + q.x]:
						continue
					var r := cell_rect(Vector2i(x, y))
					var band := 10.0
					var br := Rect2(r.position + Vector2(maxf(0, d.x) * (CELL - band), maxf(0, d.y) * (CELL - band)), Vector2(float(CELL) if d.x == 0 else band, float(CELL) if d.y == 0 else band))
					draw_rect(br, edge)

## Darkness and dim light (Lighting): dark cells deep shadow, dim cells a lighter one. Drawn under the fog.
func _draw_light(w: int, h: int) -> void:
	if light.size() != w * h:
		return
	var shades := [Color(0.02, 0.02, 0.07, 0.62), Color(0.04, 0.03, 0.10, 0.30)]
	for y in h:
		var x := 0
		while x < w:
			var lv: int = light[y * w + x]
			var x2 := x + 1
			while x2 < w and light[y * w + x2] == lv:
				x2 += 1
			if lv < 2:
				draw_rect(Rect2(x * CELL, y * CELL, (x2 - x) * CELL, CELL), shades[lv])
			x = x2
