class_name WorldMapPanel
extends VBoxContainer
## The world map window: every square the party has seen, in world coordinates. On an endless map the battle map
## only keeps the ground near the party (MapStream drops the far side past its size limit); the host's atlas
## (MapStream "the atlas") remembers the rest, and this window draws it with the map in play now on top (from
## this screen's own fog of war). Marked: the world origin (0, 0), where an adventure set out, towns seen, the
## party, and the part of the world loaded as the battle map now.
## Hover a square for its coordinates (X east, Y south, one per 5 ft square); click to drop a pin there,
## right-click to lift it. Drag to pan, mouse wheel or − / + to zoom.

const CHUNK := MapStream.CHUNK
const THEMES = preload("res://scripts/ui/map_view.gd").THEMES
const WATER_COL := Color("#2d5f8c")
const PIT_COL := Color("#0d0b10")
const ZOOMS := [0.5, 1.0, 2.0, 3.0, 4.0, 6.0, 8.0, 12.0, 16.0, 24.0]

var _get_fog: Callable   # -> this screen's Fog.view_for result ({} = sees everything)
var _get_cid: Callable   # -> the viewer's character id ("" when none)

var map: Control          # the drawing area
var info: Label           # where the viewer's character is
var hover_lbl: Label      # the square under the mouse / the pin
var zoom := 4.0           # screen pixels per square
var centre := Vector2.ZERO   # world point at the middle of the drawing area
var pin = null            # Vector2i world square, or null
var hover = null          # Vector2i world square under the mouse, or null

var data := {}            # the last world_map_view from the host
var _tex := {}            # "cx,cy" -> ImageTexture of an atlas chunk
var _cur_tex: ImageTexture   # the map in play now (known squares only)
var _cur_key := -1
var _data_key := ""
var _palette := PackedByteArray()   # RGBA per atlas code
var _palette_theme := ""
var _drag_from = null
var _dragged := false
var _centred := false

func _init(get_fog: Callable, get_cid: Callable) -> void:
	_get_fog = get_fog
	_get_cid = get_cid
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 6)
	var top := UIKit.hbox(6)
	info = UIKit.lbl("", 14)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UIKit.expand(info)
	top.add_child(info)
	top.add_child(UIKit.btn("◎ Me", func(): centre_on_me(), "Centre the map on your character"))
	top.add_child(UIKit.btn("✚ Origin", func(): centre_on(Vector2.ZERO), "Centre the map on the world origin, (0, 0)"))
	top.add_child(UIKit.btn("−", func(): zoom_step(-1), "Zoom out (mouse wheel)"))
	top.add_child(UIKit.btn("+", func(): zoom_step(1), "Zoom in (mouse wheel)"))
	add_child(top)
	map = Control.new()
	map.clip_contents = true
	map.custom_minimum_size = Vector2(300, 240)
	map.mouse_filter = Control.MOUSE_FILTER_STOP
	map.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	map.focus_mode = Control.FOCUS_NONE
	UIKit.expand(map, true, true)
	map.draw.connect(_draw_map)
	map.gui_input.connect(_map_input)
	map.mouse_exited.connect(func():
		hover = null
		_update_hover()
		map.queue_redraw())
	map.resized.connect(func(): map.queue_redraw())
	add_child(map)
	hover_lbl = UIKit.lbl("", 14, UIKit.MUTED)
	hover_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(hover_lbl)
	var legend := UIKit.lbl("X counts squares east of the origin and Y squares south (one square = 5 ft). Hover for a square's coordinates; click to pin one, right-click to lift the pin. Drag to move the map.", 12, UIKit.MUTED)
	legend.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(legend)
	Session.world_map_arrived.connect(set_data)
	refresh(true)

# ================================================================ data

## Keep up with the game: re-ask the host for the atlas when the endless map has grown or moved; redraw the
## map in play and the party's markers.
func refresh(force := false) -> void:
	var st: Dictionary = Session.vstate
	var strm: Dictionary = st.get("stream", {}) if st.get("stream", null) is Dictionary else {}
	var dk := "%s|%d|%d|%d" % [str(st.get("name", "")), int(strm.get("grown", 0)), int(strm.get("ox", 0)), int(strm.get("oy", 0))]
	if force or dk != _data_key:
		_data_key = dk
		Session.request_world_map()
	_build_current()
	if not _centred:
		_centred = true
		centre_on_me()
	_update_info()
	_update_hover()
	map.queue_redraw()

## The host's answer (Session.world_map_arrived).
func set_data(v: Dictionary) -> void:
	data = v
	_ensure_palette()
	_tex.clear()
	var chunks: Dictionary = v.get("chunks", {}) if v.get("chunks", null) is Dictionary else {}
	for k in chunks:
		var b = chunks[k]
		if b is PackedByteArray and b.size() == CHUNK * CHUNK:
			_tex[str(k)] = ImageTexture.create_from_image(_image(b, CHUNK, CHUNK))
	if is_instance_valid(map):
		map.queue_redraw()

func _origin() -> Vector2i:
	var strm = Session.vstate.get("stream", null)
	if strm is Dictionary and MapStream.enabled(Session.vstate):
		return Vector2i(int(strm.get("ox", 0)), int(strm.get("oy", 0)))
	return Vector2i.ZERO

func _theme() -> String:
	var t := str(data.get("theme", Session.vstate.get("theme", "stone")))
	return t if THEMES.has(t) else "stone"

## The map in play now, as an image (squares this screen hasn't seen are left clear).
func _build_current() -> void:
	var st: Dictionary = Session.vstate
	var w: int = int(st.get("w", 0))
	var h: int = int(st.get("h", 0))
	var cells: PackedByteArray = st.get("cells", PackedByteArray())
	if w <= 0 or h <= 0 or cells.size() != w * h:
		_cur_tex = null
		return
	_ensure_palette()
	var fog: Dictionary = _get_fog.call()
	var known: PackedByteArray = fog.get("explored", PackedByteArray()) if not fog.is_empty() else PackedByteArray()
	var ground: PackedByteArray = st.get("ground", PackedByteArray())
	var key := hash([w, h, cells, ground, known, _palette_theme])
	if key == _cur_key and _cur_tex != null:
		return
	_cur_key = key
	var codes := PackedByteArray()
	codes.resize(w * h)
	var has_ground := ground.size() == w * h
	var all := known.size() != w * h
	for i in w * h:
		if all or known[i]:
			codes[i] = MapStream.atlas_code(cells[i], ground[i] if has_ground else 0)
	_cur_tex = ImageTexture.create_from_image(_image(codes, w, h))

func _image(codes: PackedByteArray, w: int, h: int) -> Image:
	var rgba := PackedByteArray()
	rgba.resize(w * h * 4)
	for i in w * h:
		var c: int = codes[i]
		if c == 0:
			continue
		var p: int = c * 4
		rgba[i * 4] = _palette[p]
		rgba[i * 4 + 1] = _palette[p + 1]
		rgba[i * 4 + 2] = _palette[p + 2]
		rgba[i * 4 + 3] = 255
	return Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, rgba)

func _ensure_palette() -> void:
	var t := _theme()
	if t == _palette_theme and not _palette.is_empty():
		return
	_palette_theme = t
	_palette = PackedByteArray()
	_palette.resize(256 * 4)
	for code in range(1, 201):
		var col := code_color(code, t)
		_palette[code * 4] = col.r8
		_palette[code * 4 + 1] = col.g8
		_palette[code * 4 + 2] = col.b8
		_palette[code * 4 + 3] = 255
	_cur_key = -1

## The colour of an atlas code (MapStream.atlas_code) on the world map.
static func code_color(code: int, theme_id: String) -> Color:
	var th: Dictionary = THEMES.get(theme_id, THEMES.stone)
	var kg := MapStream.atlas_decode(code)
	var g: int = kg[1]
	var floor_col: Color = MapDecor.FLOORS.get(g, th.floor_a) if g > 0 else th.floor_a
	match int(kg[0]):
		EngineBase.WALL:
			if g > 0 and MapDecor.WALLS.has(g):
				return MapDecor.WALLS[g][0].lerp(MapDecor.WALLS[g][1], 0.4)
			return th.wall.lerp(th.wall_top, 0.4)
		EngineBase.DIFFICULT:
			return floor_col.darkened(0.18)
		EngineBase.WATER:
			return WATER_COL.darkened(0.3) if g == MapGenerator.G_DEEP else WATER_COL
		EngineBase.PIT:
			return PIT_COL
	return floor_col

# ================================================================ where things are

## Party creatures on the map this screen can see: [{"name", "at": Vector2 world centre, "me": bool}].
func party_marks() -> Array:
	var st: Dictionary = Session.vstate
	var o := _origin()
	var fog: Dictionary = _get_fog.call()
	var me := str(_get_cid.call())
	var out: Array = []
	for c in st.get("combatants", {}).values():
		if str(c.get("team", "")) != "party" or not c.get("pos", null) is Vector2i:
			continue
		if c.get("dead", false):
			continue
		if not fog.is_empty() and Session.vengine != null and not Fog.sees(fog, Session.vengine, c):
			continue
		var sz := float(maxi(1, int(c.get("sz", 1))))
		out.append({"name": str(c.get("name", "")), "at": Vector2(c.pos + o) + Vector2(sz, sz) * 0.5, "me": str(c.get("id", "")) == me,
			"pc": str(c.get("kind", "")) == "pc"})
	return out

## The viewer's character in world squares, or null.
func my_square():
	var me := str(_get_cid.call())
	if me == "":
		return null
	var c = Session.vstate.get("combatants", {}).get(me, null)
	if not c is Dictionary or not c.get("pos", null) is Vector2i:
		return null
	return c.pos + _origin()

func centre_on_me() -> void:
	var p = my_square()
	if p != null:
		centre_on(Vector2(p) + Vector2(0.5, 0.5))
		return
	var marks := party_marks()
	if not marks.is_empty():
		var sum := Vector2.ZERO
		for m in marks:
			sum += m.at
		centre_on(sum / marks.size())
		return
	var st: Dictionary = Session.vstate
	centre_on(Vector2(_origin()) + Vector2(int(st.get("w", 0)), int(st.get("h", 0))) * 0.5)

func centre_on(p: Vector2) -> void:
	centre = p
	if is_instance_valid(map):
		map.queue_redraw()

func zoom_step(dir: int, at = null) -> void:
	var i := ZOOMS.find(zoom)
	if i < 0:
		i = 4
	var ni := clampi(i + dir, 0, ZOOMS.size() - 1)
	if ni == i:
		return
	# Keep the point under the mouse where it is.
	if at != null:
		var before := to_world(at)
		zoom = ZOOMS[ni]
		centre += before - to_world(at)
	else:
		zoom = ZOOMS[ni]
	map.queue_redraw()

func to_world(screen: Vector2) -> Vector2:
	return (screen - map.size * 0.5) / zoom + centre

func to_screen(world: Vector2) -> Vector2:
	return (world - centre) * zoom + map.size * 0.5

## "(12, -30)".
static func coord_text(p: Vector2i) -> String:
	return "(%d, %d)" % [p.x, p.y]

## "60 ft east and 150 ft north of the origin" (squares are 5 ft).
static func from_origin_text(p: Vector2i) -> String:
	var parts: Array = []
	if p.x != 0:
		parts.append("%d ft %s" % [absi(p.x) * 5, "east" if p.x > 0 else "west"])
	if p.y != 0:
		parts.append("%d ft %s" % [absi(p.y) * 5, "south" if p.y > 0 else "north"])
	if parts.is_empty():
		return "at the origin"
	return " and ".join(parts) + " of the origin"

func _update_info() -> void:
	var p = my_square()
	var st: Dictionary = Session.vstate
	var endless := MapStream.enabled(st)
	if p != null:
		info.text = "You are at %s: %s." % [coord_text(p), from_origin_text(p)]
	else:
		info.text = "Select one of your characters to see where they are."
	if not endless:
		info.text += "  This map doesn't grow, so it is the whole world."

func _update_hover() -> void:
	if hover_lbl == null:
		return
	var lines: Array = []
	if hover != null:
		lines.append("Square %s: %s.%s" % [coord_text(hover), from_origin_text(hover), _square_note(hover)])
	if pin != null:
		var t := "📍 Pin at %s: %s." % [coord_text(pin), from_origin_text(pin)]
		var me = my_square()
		if me != null and me != pin:
			var d: Vector2i = pin - me
			t += "  From you: %d ft (%s)." % [maxi(absi(d.x), absi(d.y)) * 5, _compass(d)]
		lines.append(t)
	hover_lbl.text = "\n".join(lines) if not lines.is_empty() else "Hover over the map for coordinates."

## " Danger 3." on an Adventure map, " Not explored." where nothing is known.
func _square_note(p: Vector2i) -> String:
	var note := ""
	if not _known(p):
		note += "  Not explored."
	var strm = Session.vstate.get("stream", null)
	if strm is Dictionary and strm.get("adv", false):
		note += "  Danger %d." % Adventure.danger_world(strm, Vector2(p) + Vector2(0.5, 0.5))
	return note

func _known(p: Vector2i) -> bool:
	var st: Dictionary = Session.vstate
	var lp: Vector2i = p - _origin()
	var w: int = int(st.get("w", 0))
	if lp.x >= 0 and lp.y >= 0 and lp.x < w and lp.y < int(st.get("h", 0)):
		var fog: Dictionary = _get_fog.call()
		var known: PackedByteArray = fog.get("explored", PackedByteArray()) if not fog.is_empty() else PackedByteArray()
		if known.size() != w * int(st.h) or known[lp.y * w + lp.x]:
			return true
	var cx := floori(float(p.x) / CHUNK)
	var cy := floori(float(p.y) / CHUNK)
	var b = data.get("chunks", {}).get(MapStream.atlas_key(cx, cy), null)
	return b is PackedByteArray and b.size() == CHUNK * CHUNK and b[(p.y - cy * CHUNK) * CHUNK + p.x - cx * CHUNK] != 0

static func _compass(d: Vector2i) -> String:
	var dirs := ["east", "south-east", "south", "south-west", "west", "north-west", "north", "north-east"]
	var a := fposmod(Vector2(d).angle(), TAU)
	return dirs[int(round(a / (TAU / 8.0))) % 8]

# ================================================================ input

func _map_input(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		var mb := e as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom_step(1, mb.position)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom_step(-1, mb.position)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_drag_from = mb.position
				_dragged = false
			else:
				if not _dragged:
					pin = Vector2i(to_world(mb.position).floor())
					_update_hover()
					map.queue_redraw()
				_drag_from = null
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
			pin = null
			_update_hover()
			map.queue_redraw()
		map.accept_event()
	elif e is InputEventMouseMotion:
		var mm := e as InputEventMouseMotion
		if _drag_from != null and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT):
			if _dragged or mm.position.distance_to(_drag_from) > 4.0:
				_dragged = true
				centre -= mm.relative / zoom
		var hv := Vector2i(to_world(mm.position).floor())
		if hv != hover:
			hover = hv
			_update_hover()
		map.queue_redraw()
		map.accept_event()

# ================================================================ drawing

func _draw_map() -> void:
	var sz: Vector2 = map.size
	map.draw_rect(Rect2(Vector2.ZERO, sz), Color("#0b0910"))
	var font: Font = map.get_theme_default_font()
	var w0 := to_world(Vector2.ZERO)
	var w1 := to_world(sz)
	# What the party remembers (the atlas), chunk by chunk.
	for cy in range(floori(w0.y / CHUNK), floori(w1.y / CHUNK) + 1):
		for cx in range(floori(w0.x / CHUNK), floori(w1.x / CHUNK) + 1):
			var t: ImageTexture = _tex.get(MapStream.atlas_key(cx, cy), null)
			if t != null:
				map.draw_texture_rect(t, Rect2(to_screen(Vector2(cx * CHUNK, cy * CHUNK)), Vector2(CHUNK, CHUNK) * zoom), false)
	# The map in play now, on top, and its outline.
	var st: Dictionary = Session.vstate
	var o := Vector2(_origin())
	var cur := Rect2(to_screen(o), Vector2(int(st.get("w", 0)), int(st.get("h", 0))) * zoom)
	if _cur_tex != null:
		map.draw_texture_rect(_cur_tex, cur, false)
	if MapStream.enabled(st):
		map.draw_rect(cur, Color(UIKit.GOLD_SOFT, 0.7), false, 1.0)
	_draw_grid(font, w0, w1, sz)
	# Towns, where the adventure set out, the origin.
	for t in data.get("towns", []):
		var p := to_screen(Vector2(int(t.x), int(t.y)) + Vector2(0.5, 0.5))
		_house(p, Color("#e8c37a"))
		_label(font, p + Vector2(9, 5), str(t.name), Color("#ffe1a0"))
	var home = data.get("home", null)
	if home is Array and home.size() >= 2 and Vector2i(int(home[0]), int(home[1])) != Vector2i.ZERO:
		var hp := to_screen(Vector2(int(home[0]), int(home[1])) + Vector2(0.5, 0.5))
		map.draw_circle(hp, 5.0, Color("#5cc892"))
		map.draw_arc(hp, 5.0, 0, TAU, 16, Color.BLACK, 1.5)
		_label(font, hp + Vector2(8, 5), "Start", Color("#a6f0c6"))
	var op := to_screen(Vector2(0.5, 0.5))
	var gold := Color("#ffd166")
	map.draw_arc(op, 9.0, 0, TAU, 24, Color.BLACK, 4.0)
	map.draw_arc(op, 9.0, 0, TAU, 24, gold, 2.0)
	map.draw_line(op - Vector2(14, 0), op + Vector2(14, 0), gold, 2.0)
	map.draw_line(op - Vector2(0, 14), op + Vector2(0, 14), gold, 2.0)
	_label(font, op + Vector2(12, -10), "Origin (0, 0)", gold)
	# The party.
	var r := clampf(zoom * 0.6, 4.0, 10.0)
	for m in party_marks():
		var p := to_screen(m.at)
		map.draw_circle(p, r + 1.5, Color.BLACK)
		map.draw_circle(p, r, UIKit.PARTY if m.pc else UIKit.PARTY.darkened(0.3))
		if m.me:
			map.draw_arc(p, r + 3.5, 0, TAU, 24, Color.WHITE, 2.0)
		if m.me or zoom >= 6.0:
			_label(font, p + Vector2(r + 4, 5), str(m.name), Color.WHITE)
	# The pin and the hovered square.
	if hover != null and zoom >= 3.0:
		map.draw_rect(Rect2(to_screen(Vector2(hover)), Vector2(zoom, zoom)), Color(1, 1, 1, 0.8), false, 1.0)
	if pin != null:
		var pp := to_screen(Vector2(pin) + Vector2(0.5, 0.5))
		map.draw_line(pp, pp - Vector2(0, 16), Color.BLACK, 3.0)
		map.draw_line(pp, pp - Vector2(0, 16), Color("#ff6b5b"), 1.5)
		map.draw_circle(pp - Vector2(0, 18), 5.0, Color("#ff6b5b"))
		map.draw_arc(pp - Vector2(0, 18), 5.0, 0, TAU, 16, Color.BLACK, 1.5)
		_label(font, pp + Vector2(8, -14), coord_text(pin), Color("#ffc2bb"))

## Grid lines every 100 squares (every chunk, 20, when zoomed in), numbered along the top and left edges; the
## two lines through the origin brighter.
func _draw_grid(font: Font, w0: Vector2, w1: Vector2, sz: Vector2) -> void:
	var step := 20 if zoom >= 3.0 else (100 if zoom >= 0.75 else 200)
	var x := floori(w0.x / step) * step
	while x <= w1.x:
		var sx := to_screen(Vector2(x, 0)).x
		map.draw_line(Vector2(sx, 0), Vector2(sx, sz.y), Color(1, 1, 1, 0.22 if x == 0 else 0.07), 1.0)
		_label(font, Vector2(sx + 3, 14), str(x), Color(1, 1, 1, 0.55), 11)
		x += step
	var y := floori(w0.y / step) * step
	while y <= w1.y:
		var sy := to_screen(Vector2(0, y)).y
		map.draw_line(Vector2(0, sy), Vector2(sz.x, sy), Color(1, 1, 1, 0.22 if y == 0 else 0.07), 1.0)
		_label(font, Vector2(3, sy - 3), str(y), Color(1, 1, 1, 0.55), 11)
		y += step

func _house(p: Vector2, col: Color) -> void:
	var body := Rect2(p + Vector2(-5, -2), Vector2(10, 7))
	map.draw_rect(body.grow(1.5), Color.BLACK)
	map.draw_rect(body, col)
	var roof := PackedVector2Array([p + Vector2(-7, -2), p + Vector2(7, -2), p + Vector2(0, -9)])
	map.draw_colored_polygon(roof, col.darkened(0.35))
	map.draw_polyline(PackedVector2Array([roof[0], roof[1], roof[2], roof[0]]), Color.BLACK, 1.5)

func _label(font: Font, at: Vector2, text: String, col: Color, fsize := 13) -> void:
	map.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, 4, Color(0, 0, 0, 0.85))
	map.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, col)
