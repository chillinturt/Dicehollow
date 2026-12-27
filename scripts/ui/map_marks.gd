extends RefCounted
## What the battle screen marks on the map: movement range, the path and area being aimed, targets, the hovered
## square, the ruler, the line being drawn. One of these belongs to the map stage (MapStage.marks); the battle
## screen fills it in and the stage's map draws from it, in 2D or 3D alike.
## Everything here is in squares, never pixels: a Vector2i is a square, a Vector2 a point on the map in squares
## ((3.5, 2.5) is the middle of square (3, 2)). After changing any of it, call MapStage.redraw_marks().

const NO_CORNER := Vector2i(-99999, -99999)

var reach_cells: Array = []   # squares tinted as in reach (where the mover can stop; a Spiritual Weapon's flight)
var path_cells: Array = []    # the hovered move path, square by square
## The hovered move path leaves an enemy's reach (an opportunity attack): drawn in red.
var path_danger := false
var area_cells: Array = []    # the area being aimed (a spell's template, a brush)
var area_color := Color(1, 0.5, 0.2)
## A point-aimed sphere's grid intersection (the top-left corner of this square), marked while aiming.
var aim_corner := NO_CORNER
var target_cells: Array = []
## Cells of objects (MapObjects) the aimed action can be used on: outlined in gold.
var object_cells: Array = []
## Things the creature being played can use from where it stands: a soft gold frame (polish chat 5). use_hover: the
## one under the pointer, framed brighter.
var usable_cells: Array = []
var use_hover := Vector2i(-1, -1)
## The range of the action being aimed: a square range_ft feet out from a creature range_side squares across whose
## middle is at range_center (a point, in squares). range_ft 0 = none.
var range_center := Vector2.ZERO
var range_ft := 0
var range_side := 1
var hover := Vector2i(-1, -1)   # the square under the pointer
var piece := ""                 # the creature whose standing piece the pointer is on (3D; "" on the flat map)
var show_spawns := false        # the start squares (the DM, before a fight)
## Place names (taverns, shops, the town) drawn over the map.
var show_labels := true
## The ruler (R): [from, to] cells, or empty. Distances as the game moves: every square 5 ft, diagonals too.
var ruler: Array = []
## The line being drawn right now (points on the map, in squares) and its colour (battle "draw" mode).
var draft := PackedVector2Array()
var draft_color := Color("#ffd166")
