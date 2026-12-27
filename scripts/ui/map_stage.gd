extends Node2D
## The map stage: the part of the battle screen that shows the map, what stands on it and what happens on it.
## The battle screen (battle.gd) knows the rules and the panels; it reaches the map only through this interface.
## MapStage2D (map_stage_2d.gd) is the flat map; a 3D view is another stage with the same functions.
##
## Units. A place on the map is in squares, never pixels: a Vector2i is a square; a Vector2 is a point, fractions
## allowed, so (3.5, 2.5) is the middle of square (3, 2) and the square a point is in is its floor. A creature's
## "spot" is the point at the top-left (north-west) corner of the space it is drawn in. A screen position is in
## viewport pixels. The battle screen may not assume north is up or that a square has a size on screen: anything
## it places over the map (menus, buttons, cards) asks to_screen() each frame.
##
## This base class does nothing and answers "nothing there", so a stage can be built up one part at a time.

const MapMarks := preload("res://scripts/ui/map_marks.gd")
const MapView2D := preload("res://scripts/ui/map_view.gd")

## Map themes the DM can pick: [id, label]. (The table lives with the 2D drawing; every stage colours by it.)
const THEME_CHOICES: Array = MapView2D.THEME_CHOICES

## What the battle screen marks on the map: range, path, area, hover, ruler, the line being drawn (see MapMarks).
## The battle screen writes to it and calls redraw_marks(); the stage draws from it.
var marks: MapMarks = MapMarks.new()

## Every floating spiritual weapon on the map: [{pos, color, caster, name}] (they are spell effects, not creatures).
static func spirit_weapons(st: Dictionary) -> Array:
	return MapView2D.spirit_weapons(st)

# ---------------------------------------------------------------- which view this is

## Whether this is the 3D view: its camera turns and tilts, and "low walls" and the quality levels mean something.
func is_3d() -> bool:
	return false

## Draw from another stage's marks (the battle screen changed from one stage to the other).
func use_marks(m: MapMarks) -> void:
	marks = m

## The battle screen has changed to another stage: draw nothing any more. (It is freed once nothing waits on it.)
func retire() -> void:
	visible = false

## Low, Medium or High (0 to 2) for a 3D view, or -1: it picks by itself how much this device can draw.
func set_quality(_q: int) -> void:
	pass

## The quality drawn now, in words (a 3D view).
func quality_word() -> String:
	return ""

## Squash walls and trees to stumps, to see past them (a 3D view).
func set_low_walls(_on: bool) -> void:
	pass

# ---------------------------------------------------------------- the map itself

## The game state to draw (Session.vstate). Follow with redraw_changed().
func set_state(_st: Dictionary) -> void:
	pass

## Light level per square (Lighting), or empty when the whole map is brightly lit.
func set_light(_grid: PackedByteArray) -> void:
	pass

## Fog of war: `view` is a Fog.view_for result ({} = none). dm_sees: the DM sees through it, only shaded.
## secrets: unfound traps and secret doors are drawn (the DM). terrain_hint: terrain is outlined faintly under a
## background picture drawn on top (the DM). A stage never shows more than these allow.
func set_fog(_view: Dictionary, _dm_sees: bool, _secrets: bool, _terrain_hint: bool) -> void:
	pass

## After a change to the state, light or fog: redraw what changed.
func redraw_changed() -> void:
	pass

## Redraw all of it (a setting changed, a tool drew something).
func redraw() -> void:
	pass

## Redraw the marks only (the map under them is unchanged).
func redraw_marks() -> void:
	pass

## The endless map grew to the west or north: every square's number went up by `d`. The camera, the pieces,
## walks and effects under way and the hovered square move with it, so nothing on screen seems to jump.
func shift(_d: Vector2i) -> void:
	pass

## A ring on `cell` with `who`'s name, for a moment (someone pinged the square).
func add_ping(_cell: Vector2i, _col: Color, _who: String) -> void:
	pass

## Someone else's ruler, faded, with their name, until it is put away (from = (-1, -1)) or goes quiet.
func set_shared_ruler(_peer: int, _from: Vector2i, _to: Vector2i, _who: String, _col: Color) -> void:
	pass

## The opening's goal: a pulsing gold ring on `cell`; (-1, -1) takes it away.
func set_goal(_cell: Vector2i) -> void:
	pass

# ---------------------------------------------------------------- pointing

## The point on the map under the mouse, as last drawn. pieces: where pieces stand up from the map (3D), one under the
## mouse counts as the ground it stands on (a point inside its space); without, only the ground itself does.
func pointer_point(_pieces := false) -> Vector2:
	return Vector2.ZERO

## The point on the map under a screen position, by where the camera is now (a finger; right after a camera move).
func point_at(_screen: Vector2, _pieces := false) -> Vector2:
	return Vector2.ZERO

## The creature whose standing piece is under a screen position, the nearest one: "" when there is none, and always on
## the flat map, where a piece is its square.
func creature_at(_screen: Vector2) -> String:
	return ""

## The same for the mouse.
func pointer_creature() -> String:
	return ""

## Whether a screen position is on creature `cid`'s own piece, by where the camera is now (a finger).
func on_creature(_cid: String, _screen: Vector2) -> bool:
	return false

## The same for the mouse, as last drawn (to pick a rider off its mount, or someone up a rope).
func pointer_on_creature(_cid: String) -> bool:
	return false

## Where a point on the map is on screen, by where the camera is now. Ask every frame for things that follow the map.
func to_screen(_point: Vector2) -> Vector2:
	return Vector2.ZERO

## Where a point on the map is in the picture last drawn (what the player is looking at as they click).
func shown_at(point: Vector2) -> Vector2:
	return to_screen(point)

## The part of the screen a square takes up, with what stands on it: creature `cid`'s piece, if given. A menu about
## the square opens beside this. shown: in the picture last drawn (as shown_at).
func square_rect(cell: Vector2i, _cid := "", shown := false) -> Rect2:
	var a := shown_at(Vector2(cell)) if shown else to_screen(Vector2(cell))
	var b := shown_at(Vector2(cell) + Vector2.ONE) if shown else to_screen(Vector2(cell) + Vector2.ONE)
	return Rect2(a, b - a)

# ---------------------------------------------------------------- the camera

## The point the view looks at, and how close it is (as center_on and set_zoom take them), so another stage can
## take over the same view.
func view_point() -> Vector2:
	return Vector2.ZERO

func view_zoom() -> float:
	return 1.0

## Look straight at a point on the map, at once.
func center_on(_point: Vector2) -> void:
	pass

## How close the view is: 1 shows a square about 64 screen pixels across.
func set_zoom(_z: float) -> void:
	pass

## Glide over `time` seconds to look at `point`; `screen_shift` (pixels) is added so the point ends up that far
## up and left of the middle of the screen (out from under the side panels). Replaces a glide under way.
func glide_to(_point: Vector2, _screen_shift := Vector2.ZERO, _time := 0.3) -> void:
	pass

## Slide the view by this many screen pixels (dragging the map passes minus the drag).
func pan(_screen_delta: Vector2) -> void:
	pass

## Slide the view so that the ground that was under screen position `from` is under `to`.
func drag(from: Vector2, to: Vector2) -> void:
	pan(from - to)

## Whether the camera has moved since this was last asked, so that the mouse may be over another square without having
## moved itself (a 3D view; the flat map always says no).
func view_moved() -> bool:
	return false

## Zoom by factor `f`, keeping what is under the mouse where it is (the wheel).
func zoom_at_pointer(_f: float) -> void:
	pass

## Zoom by factor `f`, keeping the map point under `screen` where it is (a pinch).
func zoom_about(_f: float, _screen: Vector2) -> void:
	pass

## Shake the view for a moment (a critical hit, a big blast).
func shake(_strength: float) -> void:
	pass

## Nudge the camera so creature `cid` stays in the middle part of the screen (called each frame while it walks).
func keep_in_view(_cid: String, _delta: float) -> void:
	pass

## Turn the view about the point it looks at, and tilt it (radians; more = nearer to straight down). The flat map
## ignores both.
func turn(_by: float) -> void:
	pass

## Turn it about the place under a screen position instead, which stays where it is (two fingers).
func turn_about(_by: float, _screen: Vector2) -> void:
	pass

func tilt(_by: float) -> void:
	pass

## Back to north up. A second call, with north up already, looks straight down (and a third tilts back).
func north_up() -> void:
	pass

# ---------------------------------------------------------------- creatures

func has_creature(_cid: String) -> bool:
	return false

func creature_ids() -> Array:
	return []

## The creature Dictionary a piece was last given (put_creature).
func creature_data(_cid: String) -> Dictionary:
	return {}

## Add creature `c` to the map, or bring its piece up to date. look: {"squeeze": drawn a size smaller,
## "ghost": a faint piece only the DM sees (a hidden monster), "visible": shown at all, "place": stand it on
## `spot` now (false while it is walking there; a new piece always starts on `spot`), "seat": {} for the ground,
## {"mount": id} for a rider, whose piece stays on its mount's wherever that goes, or {"rope": i} for the i-th
## creature up in the Rope Trick space over `spot`}.
func put_creature(_c: Dictionary, _spot: Vector2, _look: Dictionary) -> void:
	pass

func remove_creature(_cid: String) -> void:
	pass

## Which pieces are drawn over which where they share a square: rank_of(creature) gives a number, the higher on
## top; pieces of one rank keep the order they had. Call after adding or changing pieces.
func restack(_rank_of: Callable) -> void:
	pass

## Stand a piece on `spot` now.
func place_creature(_cid: String, _spot: Vector2) -> void:
	pass

## Whether the piece is being drawn (it exists and is not hidden from this screen).
func creature_shown(_cid: String) -> bool:
	return false

## Where the piece is right now (mid-walk included): its spot, and its middle.
func creature_spot(_cid: String) -> Vector2:
	return Vector2.ZERO

func creature_center(_cid: String) -> Vector2:
	return Vector2.ZERO

## The turn ring (current), the selection ring (selected); also clears the piece's "can be targeted" glow.
func mark_creature(_cid: String, _current: bool, _selected: bool) -> void:
	pass

## The glow on a creature the action being aimed can target.
func set_targetable(_cid: String, _on: bool) -> void:
	pass

## Start (or extend) the walk of a piece along `path` (squares), `step` seconds a square. step_walks moves it.
func walk(_cid: String, _path: Array, _step: float) -> void:
	pass

## Whether any piece is still walking / this one is.
func walking() -> bool:
	return false

func is_walking(_cid: String) -> bool:
	return false

## Move the walking pieces along, and riders with their mounts (the battle screen calls this once a frame).
func step_walks(_delta: float) -> void:
	pass

## Teleport: the piece fades out, appears on `spot` and fades in. Await it.
func blink_to(_cid: String, _spot: Vector2) -> void:
	pass

## The attacker steps into its swing and back; `dir` points at the target (any length, map squares).
func lunge(_cid: String, _dir: Vector2) -> void:
	pass

## Flash a colour over the piece and shake it (strength about 1 for a hit, 2 for a critical).
func hit_react(_cid: String, _col: Color, _strength: float) -> void:
	pass

# ---------------------------------------------------------------- effects, numbers and notes over the map

## A damage number or a word ("Miss", "Down!") that pops up at `spot` (a creature's spot or a square), drifts
## up and fades. Numbers ("-7", "+4") pop in; crit: bigger, with a "!".
func float_text(_spot: Vector2, _text: String, _col: Color, _crit: bool) -> void:
	pass

## Put a small panel (a roll's one-line result) just above creature `cid`'s piece, above any other still showing
## for it. The stage owns where it sits; the caller fades and frees it.
func add_toast(_panel: Control, _cid: String) -> void:
	pass

## Attack and spell effects between points on the map. style: a sound name ("sword", "bow", "fire"...) that
## picks the look (see Vfx). fx_projectile returns its flight time in seconds.
func fx_melee(_from: Vector2, _to: Vector2, _style: String, _col: Color) -> void:
	pass

func fx_projectile(_from: Vector2, _to: Vector2, _style: String, _col: Color) -> float:
	return 0.0

func fx_area(_at: Vector2, _cells: Array, _col: Color, _style: String) -> void:
	pass

func fx_burst(_at: Vector2, _col: Color, _style: String) -> void:
	pass

func fx_cast_circle(_at: Vector2, _col: Color) -> void:
	pass

func fx_hit(_at: Vector2, _col: Color, _crit: bool) -> void:
	pass

func fx_death(_at: Vector2) -> void:
	pass
