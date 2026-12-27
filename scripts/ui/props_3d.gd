extends RefCounted
## The models of the 3D view's things (Ground3D puts them on the map): furniture, doors, traps, lamps, carts, all that
## MapDecor draws on the flat map. Some come from free kits (assets/models/props.res; CREDITS.md there), the rest are
## built here from boxes and drums. A model is {"v" corners, "n" normals, "c" colours, "h" height, "r" how far it
## reaches from its middle}: three corners to a triangle, one unit a square, on y = 0 about the middle of its square,
## its front to the south (+z). A colour's alpha below 1 makes that part glow.
##
## A kind missing from make() shows as a plain crate-sized block; props3d_test lists every kind the flat map draws and
## fails on one that has no model here.

const LIB := "res://assets/models/props.res"

const WOOD := Color("#7a5534")
const DARK := Color("#4a321f")
const STONE := Color("#8a8690")
const ROCK := Color("#66626c")
const IRON := Color("#4c4a55")
const STEEL := Color("#a8adb8")
const GOLD := Color("#d8ae4a")
const LEAF := Color("#4a6e34")
const EARTH := Color("#5e462c")
const SOOT := Color("#1c1a1f")
const EMBER := Color(1.0, 0.42, 0.12, 0.15)
const VIOLET := Color(0.78, 0.6, 1.0, 0.25)

## On the face of a wall, looking out: z = 0 is the wall.
const ON_WALL := ["hearth", "keg", "wallshelf", "oven", "rack", "trophy", "dartboard", "shrine", "banner", "weak_wall", "cracked_wall", "secret_door"]
## On every open side of its wall, not only one.
const ALL_SIDES := ["weak_wall", "cracked_wall", "secret_door"]
## With a back: it stands against a wall if there is one beside it.
const BACK := ["shelf", "bed", "chest", "chest_open", "armchair", "altar", "statue", "stall", "forge", "board", "signpost", "waymark", "sarcophagus", "cauldron", "camp_forge",
	"hide_rack", "ladder", "lamp", "lamp_out", "stairs", "lean_to", "unicorn", "timber_pile", "worktable", "well"]
## Turned any way about, or by quarters.
const ANY_WAY := ["barrel", "bigbarrel", "stone", "plant", "flowers", "mushroom", "glowcap", "glowflower", "bones", "eggs", "nest", "rubble", "scree", "stump", "herb_patch", "bush",
	"crystal", "stalagmite", "palm", "giant_mushroom", "bottle", "branch", "table_leg", "pitchfork", "torch", "weapon_item", "loot_pile", "dug_earth", "dirt_mound", "mud", "hoard", "blaze", "ore_vein", "clay_bank", "urn"]
const QUARTERS := ["crate", "bedroll", "hay", "tent", "dummy", "web"]
## Runs on into its like beside it: a rail, a barricade.
const IN_LINE := ["rail", "barricade", "slit", "trough", "pew", "bench"]
## Drawn the size of its ground however many squares that is; the rest grow in all directions alike.
const STRETCH := {"table_long": Vector2(2, 1), "bed": Vector2(2, 1), "stage": Vector2.ONE, "ring": Vector2.ONE, "stairs": Vector2.ONE, "altar": Vector2.ONE, "pew": Vector2.ONE,
	"bench": Vector2.ONE, "cart": Vector2.ONE, "stall": Vector2.ONE, "forge": Vector2.ONE, "counter": Vector2.ONE, "bar": Vector2.ONE, "worktable": Vector2.ONE, "sarcophagus": Vector2.ONE, "tent": Vector2.ONE}
## Squashed with the walls by "low walls".
const TALL := ["door_obj", "door_open", "door", "tent", "statue", "pillar", "gatepost", "slit", "moon_gate", "palm", "giant_mushroom", "stalagmite", "stall", "crystal", "roof",
	"siege_tower", "hearth", "keg", "wallshelf", "oven", "rack", "trophy", "dartboard", "shrine", "banner", "weak_wall", "cracked_wall", "secret_door", "lean_to"]
## You point past it, as past a tree.
const SLIM := ["palm", "giant_mushroom"]

## Small lights on the models: [where, size, colour, also by day].
const GLOWS := {
	"lamp": [Vector3(0, 0.98, 0.15), 0.8, Color(1.0, 0.72, 0.36), false], "torch": [Vector3(0, 0.1, 0.3), 0.6, Color(1.0, 0.6, 0.25), true],
	"brazier": [Vector3(0, 0.66, 0), 0.9, Color(1.0, 0.55, 0.22), true], "fire": [Vector3(0, 0.26, 0), 1.1, Color(1.0, 0.52, 0.2), true],
	"firepit": [Vector3(0, 0.26, 0), 1.1, Color(1.0, 0.52, 0.2), true], "blaze": [Vector3(0, 0.6, 0), 2.0, Color(1.0, 0.45, 0.15), true],
	"camp_forge": [Vector3(-0.22, 0.42, 0), 0.6, Color(1.0, 0.45, 0.18), true], "forge": [Vector3(0, 0.62, 0.1), 0.8, Color(1.0, 0.45, 0.18), true],
	"hearth": [Vector3(0, 0.3, 0.18), 0.8, Color(1.0, 0.5, 0.2), true], "oven": [Vector3(0, 0.45, 0.3), 0.5, Color(1.0, 0.45, 0.18), true],
	"cauldron": [Vector3(0, 0.1, 0), 0.5, Color(1.0, 0.5, 0.2), true], "shrine": [Vector3(0, 0.85, 0.27), 0.4, Color(1.0, 0.8, 0.45), true],
	"glowcap": [Vector3(0, 0.25, 0), 0.8, Color(0.3, 0.95, 0.68), false], "glowflower": [Vector3(0, 0.3, 0), 0.75, Color(0.9, 0.55, 1.0), false],
	"crystal": [Vector3(0, 0.7, 0), 2.0, Color(0.3, 0.55, 0.9), false], "fey_ring": [Vector3(0, 0.35, 0), 1.2, Color(0.8, 0.5, 0.95), false],
	"moon_gate": [Vector3(0, 1.05, 0), 2.2, Color(0.45, 0.65, 1.0), false],
}

static var _lib := {}
static var _made := {}

## The kit models by name.
static func lib() -> Dictionary:
	if _lib.is_empty():
		_lib = load(LIB).get_meta("models")
	return _lib

## The model of a kind (0 to 2: one of its variants, where it has any).
static func model(kind: String, variant := 0) -> Dictionary:
	var key := kind + str(variant) if kind in ["stone", "rubble", "flowers", "mushroom"] else kind
	if not _made.has(key):
		var m := Shape.new()
		if not make(kind, m, variant):
			m.box(-0.38, 0, -0.38, 0.38, 0.8, 0.38, Color("#6f6250"))
			m.missing = true
		_made[key] = m.done()
	return _made[key]

# ---------------------------------------------------------------- the shapes they are built of

class Shape:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var xf := Transform3D.IDENTITY   # what is added next is placed by this
	var missing := false

	func done() -> Dictionary:
		var h := 0.0
		var r := 0.0
		for q in v:
			h = maxf(h, q.y)
			r = maxf(r, maxf(absf(q.x), absf(q.z)))
		return {"v": v, "n": n, "c": c, "h": h, "r": r, "missing": missing}

	## A flat face; its corners run clockwise as seen from its front.
	func quad(a: Vector3, b: Vector3, d: Vector3, e: Vector3, col: Color) -> void:
		var pa := xf * a
		var pb := xf * b
		var pd := xf * d
		var pe := xf * e
		var nn := (pd - pa).cross(pb - pa).normalized()
		if nn == Vector3.ZERO:
			nn = (pe - pa).cross(pd - pa).normalized()
		v.append_array(PackedVector3Array([pa, pb, pd, pa, pd, pe]))
		n.append_array(PackedVector3Array([nn, nn, nn, nn, nn, nn]))
		c.append_array(PackedColorArray([col, col, col, col, col, col]))

	func box(x0: float, y0: float, z0: float, x1: float, y1: float, z1: float, col: Color) -> void:
		var lo := Color(col.darkened(0.18), col.a)
		quad(Vector3(x0, y1, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1), Vector3(x0, y1, z1), col)
		quad(Vector3(x0, y1, z1), Vector3(x1, y1, z1), Vector3(x1, y0, z1), Vector3(x0, y0, z1), lo)
		quad(Vector3(x1, y1, z0), Vector3(x0, y1, z0), Vector3(x0, y0, z0), Vector3(x1, y0, z0), lo)
		quad(Vector3(x1, y1, z1), Vector3(x1, y1, z0), Vector3(x1, y0, z0), Vector3(x1, y0, z1), lo)
		quad(Vector3(x0, y1, z0), Vector3(x0, y1, z1), Vector3(x0, y0, z1), Vector3(x0, y0, z0), lo)
		if y0 > 0.12:
			quad(Vector3(x0, y0, z1), Vector3(x1, y0, z1), Vector3(x1, y0, z0), Vector3(x0, y0, z0), lo)

	## A drum about the upright line through `p` (its foot): radius r0 below, r1 above, with a lid.
	func drum(p: Vector3, r0: float, r1: float, h: float, col: Color, sides := 8, lid := true) -> void:
		for k in sides:
			var a := Vector3(cos(TAU * k / sides), 0, sin(TAU * k / sides))
			var b := Vector3(cos(TAU * (k + 1) / sides), 0, sin(TAU * (k + 1) / sides))
			var up := Vector3(0, h, 0)
			quad(p + b * r1 + up, p + a * r1 + up, p + a * r0, p + b * r0, col if (k & 1) == 0 else Color(col.darkened(0.06), col.a))
			if lid and r1 > 0.0:
				var t := Color(col.lightened(0.08), col.a)
				v.append_array(PackedVector3Array([xf * (p + up), xf * (p + a * r1 + up), xf * (p + b * r1 + up)]))
				var nn := (xf.basis * Vector3.UP).normalized()
				n.append_array(PackedVector3Array([nn, nn, nn]))
				c.append_array(PackedColorArray([t, t, t]))

	## A lump: `r` across its half, `h` high.
	func ball(p: Vector3, r: float, h: float, col: Color, sides := 7) -> void:
		drum(p, r * 0.6, r, h * 0.35, Color(col.darkened(0.12), col.a), sides, false)
		drum(p + Vector3(0, h * 0.35, 0), r, r * 0.8, h * 0.35, col, sides, false)
		drum(p + Vector3(0, h * 0.7, 0), r * 0.8, r * 0.2, h * 0.3, Color(col.lightened(0.06), col.a), sides)

	## A beam from a to b, `t` thick.
	func beam(a: Vector3, b: Vector3, t: float, col: Color) -> void:
		var was := xf
		var d := b - a
		var up := Vector3.UP if absf(d.normalized().y) < 0.98 else Vector3.RIGHT
		xf = was * Transform3D(Basis.looking_at(d, up), a)
		var l := d.length()
		var g := t * 0.5
		var lo := Color(col.darkened(0.15), col.a)
		quad(Vector3(-g, g, -l), Vector3(g, g, -l), Vector3(g, g, 0), Vector3(-g, g, 0), col)
		quad(Vector3(-g, -g, 0), Vector3(g, -g, 0), Vector3(g, -g, -l), Vector3(-g, -g, -l), lo)
		quad(Vector3(g, g, 0), Vector3(g, g, -l), Vector3(g, -g, -l), Vector3(g, -g, 0), lo)
		quad(Vector3(-g, g, -l), Vector3(-g, g, 0), Vector3(-g, -g, 0), Vector3(-g, -g, -l), lo)
		quad(Vector3(-g, g, 0), Vector3(g, g, 0), Vector3(g, -g, 0), Vector3(-g, -g, 0), lo)
		quad(Vector3(g, g, -l), Vector3(-g, g, -l), Vector3(-g, -g, -l), Vector3(g, -g, -l), lo)
		xf = was

	## A wheel at p, standing across the x axis (turn: across z).
	func wheel(p: Vector3, r: float, across_z := false) -> void:
		var was := xf
		xf = was * Transform3D(Basis(Vector3.RIGHT if across_z else Vector3.BACK, PI * 0.5), p)
		drum(Vector3(0, -0.03, 0), r, r, 0.06, DARK, 10)
		drum(Vector3(0, -0.045, 0), r * 0.3, r * 0.3, 0.09, WOOD, 6)
		xf = was * Transform3D(Basis(Vector3.RIGHT if across_z else Vector3.BACK, -PI * 0.5), p)
		drum(Vector3(0, -0.03, 0), r, r, 0.06, DARK, 10)
		xf = was

	## A flat ring of boxes on the ground, or whatever stands about a middle: calls f(place on the ring, its angle).
	func around(count: int, r: float, f: Callable, from := 0.0) -> void:
		for i in count:
			var a := from + TAU * i / count
			f.call(Vector3(cos(a) * r, 0, sin(a) * r), a)

	## A kit model, placed.
	func kit(name: String, at := Vector3.ZERO, turn := 0.0, size := Vector3.ONE, tint := Color.WHITE) -> void:
		var m: Dictionary = load("res://scripts/ui/props_3d.gd").lib()[name]
		var x := xf * Transform3D(Basis(Vector3.UP, turn) * Basis.from_scale(size), at)
		v.append_array(x * (m.v as PackedVector3Array))
		n.append_array(Transform3D(x.basis.orthonormalized(), Vector3.ZERO) * (m.n as PackedVector3Array))
		if tint == Color.WHITE:
			c.append_array(m.c)
		else:
			for q: Color in m.c:
				c.append(Color(q.r * tint.r, q.g * tint.g, q.b * tint.b, tint.a))

# ---------------------------------------------------------------- the models

## Build `kind` into `m`; false if there is no such model.
static func make(kind: String, m: Shape, variant := 0) -> bool:
	match kind:
		# ---- furniture
		"chair", "bench", "armchair", "table_round", "table_long", "bed", "barrel", "bigbarrel", "crate", "chest", "bedroll", "ladder", "well", "gatepost", "pillar":
			m.kit(kind, Vector3.ZERO, 0.0, Vector3.ONE, Color(0.75, 0.5, 0.42) if kind == "armchair" else Color.WHITE)
		"worktable":
			m.kit("worktable")
			m.box(-0.3, 0.52, -0.2, 0.0, 0.55, 0.05, Color("#c8b890"))
			m.beam(Vector3(0.1, 0.55, 0.1), Vector3(0.32, 0.55, -0.12), 0.04, WOOD)
			m.box(0.27, 0.52, -0.2, 0.4, 0.6, -0.1, IRON)
		"pew":
			m.kit("bench")
			m.box(-0.46, 0.15, -0.22, 0.46, 0.62, -0.17, WOOD)
		"counter", "bar":
			m.box(-0.46, 0, -0.46, 0.46, 0.52, 0.46, DARK if kind == "bar" else WOOD)
			m.box(-0.5, 0.52, -0.5, 0.5, 0.58, 0.5, WOOD if kind == "bar" else Color("#93683f"))
		"shelf":
			m.box(-0.46, 0, -0.42, 0.46, 1.2, -0.38, DARK)
			for x in [-0.46, 0.42]:
				m.box(x, 0, -0.38, x + 0.04, 1.2, -0.06, WOOD)
			for i in 4:
				var y := 0.04 + i * 0.37
				m.box(-0.42, y, -0.38, 0.42, y + 0.04, -0.06, WOOD)
				if i < 3:
					for j in 7:
						var x := -0.4 + j * 0.115
						if (i * 3 + j) % 5 != 4:
							m.box(x, y + 0.04, -0.34, x + 0.09, y + 0.22 + 0.05 * ((j * 7 + i) % 3), -0.12, [Color("#7a2f2a"), Color("#3f5a4a"), Color("#8a7040"), Color("#3a4668"), Color("#5e4632")][(j + i * 2) % 5])
		"stage":
			m.box(-0.49, 0, -0.49, 0.49, 0.07, 0.49, Color("#8a6238"))
			for i in 3:
				m.box(-0.49, 0.07, -0.33 + i * 0.33, 0.49, 0.074, -0.32 + i * 0.33, DARK)
		"rail":
			for x in [-0.42, 0.42]:
				m.box(x - 0.05, 0, -0.05, x + 0.05, 0.55, 0.05, DARK)
			m.box(-0.5, 0.46, -0.035, 0.5, 0.53, 0.035, WOOD)
			m.box(-0.5, 0.22, -0.025, 0.5, 0.27, 0.025, WOOD)
		"ring":
			for x in [-0.45, 0.45]:
				for z in [-0.45, 0.45]:
					m.box(x - 0.03, 0, z - 0.03, x + 0.03, 0.6, z + 0.03, DARK)
			for y in [0.3, 0.52]:
				for z in [-0.45, 0.45]:
					m.box(-0.45, y, z - 0.01, 0.45, y + 0.03, z + 0.01, Color("#c8a870"))
					m.box(z - 0.01, y, -0.45, z + 0.01, y + 0.03, 0.45, Color("#c8a870"))
		# ---- hearth and work
		"hearth":
			m.box(-0.45, 0, 0, -0.27, 0.95, 0.16, STONE)
			m.box(0.27, 0, 0, 0.45, 0.95, 0.16, STONE)
			m.box(-0.5, 0.78, 0, 0.5, 0.95, 0.2, Color("#77727e"))
			m.box(-0.36, 0.95, 0, 0.36, 1.98, 0.1, ROCK)
			m.box(-0.27, 0.0, 0, 0.27, 0.78, 0.01, SOOT)
			m.beam(Vector3(-0.2, 0.05, 0.1), Vector3(0.2, 0.07, 0.06), 0.07, DARK)
			m.beam(Vector3(-0.16, 0.12, 0.05), Vector3(0.18, 0.1, 0.12), 0.06, EMBER)
			m.box(-0.18, 0.13, 0.03, 0.18, 0.3, 0.05, EMBER)
		"oven":
			m.ball(Vector3(0, 0, 0.05), 0.42, 0.95, Color("#8c6a52"), 9)
			m.box(-0.17, 0.25, 0.3, 0.17, 0.55, 0.46, SOOT)
			m.box(-0.12, 0.28, 0.455, 0.12, 0.4, 0.465, EMBER)
			m.box(-0.12, 0.8, 0.0, 0.12, 1.9, 0.12, ROCK)
		"forge":
			m.box(-0.46, 0, -0.44, 0.46, 0.5, 0.36, ROCK)
			m.box(-0.34, 0.5, -0.2, 0.34, 0.56, 0.28, EMBER)
			m.box(-0.46, 0.5, -0.44, 0.46, 0.62, -0.24, STONE)
			m.drum(Vector3(0, 0.62, -0.32), 0.3, 0.14, 0.5, ROCK, 6)
			m.drum(Vector3(0, 1.1, -0.32), 0.14, 0.12, 0.7, STONE, 6)
		"anvil", "camp_forge":
			var x := 0.0
			if kind == "camp_forge":
				x = 0.2
				m.drum(Vector3(-0.22, 0, 0), 0.24, 0.24, 0.3, ROCK, 8)
				m.drum(Vector3(-0.22, 0.3, 0), 0.18, 0.12, 0.06, EMBER, 8)
			m.drum(Vector3(x, 0, 0), 0.17, 0.15, 0.26, DARK, 8)
			m.box(x - 0.09, 0.26, -0.07, x + 0.09, 0.36, 0.07, IRON)
			m.box(x - 0.2, 0.36, -0.08, x + 0.16, 0.46, 0.08, STEEL.darkened(0.3))
			m.beam(Vector3(x - 0.18, 0.42, 0), Vector3(x - 0.34, 0.43, 0), 0.07, STEEL.darkened(0.3))
		"cauldron":
			for i in 3:
				var a := TAU * i / 3.0
				m.beam(Vector3(cos(a) * 0.28, 0, sin(a) * 0.28), Vector3(cos(a) * 0.2, 0.22, sin(a) * 0.2), 0.05, IRON)
			m.drum(Vector3.ZERO, 0.2, 0.1, 0.06, EMBER, 7)
			m.drum(Vector3(0, 0.12, 0), 0.18, 0.33, 0.18, IRON, 10, false)
			m.drum(Vector3(0, 0.3, 0), 0.33, 0.28, 0.2, IRON.lightened(0.06), 10)
			m.drum(Vector3(0, 0.5, 0), 0.31, 0.31, 0.04, IRON.lightened(0.15), 10)
			m.drum(Vector3(0, 0.535, 0), 0.25, 0.25, 0.012, Color(0.45, 0.72, 0.35, 0.8), 10)
		"brazier":
			for i in 3:
				var a := TAU * i / 3.0
				m.beam(Vector3(cos(a) * 0.26, 0, sin(a) * 0.26), Vector3(cos(a) * 0.12, 0.42, sin(a) * 0.12), 0.045, IRON)
			m.drum(Vector3(0, 0.4, 0), 0.12, 0.27, 0.16, IRON.lightened(0.08), 9, false)
			m.drum(Vector3(0, 0.46, 0), 0.23, 0.12, 0.13, EMBER, 7)
		"fire", "firepit":
			m.around(8, 0.36, func(p, a): m.box(p.x - 0.08, 0, p.z - 0.07, p.x + 0.08, 0.13, p.z + 0.07, STONE if int(a * 3.0) & 1 else ROCK))
			m.drum(Vector3.ZERO, 0.28, 0.2, 0.05, SOOT, 8)
			for i in 3:
				var a := TAU * i / 3.0 + 0.4
				m.beam(Vector3(cos(a) * 0.26, 0.06, sin(a) * 0.26), Vector3(-cos(a) * 0.08, 0.26, -sin(a) * 0.08), 0.08, DARK)
			m.drum(Vector3(0, 0.04, 0), 0.14, 0.02, 0.26, EMBER, 5)
		"blaze":
			for i in 5:
				var a := TAU * i / 5.0
				m.beam(Vector3(cos(a) * 0.4, 0, sin(a) * 0.4), Vector3(cos(a + 0.8) * 0.12, 0.75 + 0.12 * (i % 3), sin(a + 0.8) * 0.12), 0.09, SOOT)
			m.drum(Vector3.ZERO, 0.36, 0.05, 0.6, EMBER, 6)
			m.drum(Vector3(0.1, 0, -0.08), 0.18, 0.0, 0.95, Color(1.0, 0.65, 0.2, 0.1), 5)
		"keg":
			m.kit("keg", Vector3(0, 0, 0.05))
		"trough":
			m.box(-0.45, 0, -0.2, 0.45, 0.1, 0.2, DARK)
			for z in [-0.22, 0.17]:
				m.box(-0.45, 0, z, 0.45, 0.32, z + 0.05, WOOD)
			for x in [-0.45, 0.4]:
				m.box(x, 0, -0.17, x + 0.05, 0.32, 0.17, WOOD)
			m.box(-0.4, 0.1, -0.17, 0.4, 0.24, 0.17, Color("#4a7c9c"))
		"dummy":
			m.box(-0.2, 0, -0.03, 0.2, 0.05, 0.03, DARK)
			m.box(-0.03, 0, -0.2, 0.03, 0.05, 0.2, DARK)
			m.box(-0.035, 0, -0.035, 0.035, 1.0, 0.035, WOOD)
			m.drum(Vector3(0, 0.42, 0), 0.13, 0.17, 0.42, Color("#b89a5a"), 8)
			m.beam(Vector3(-0.36, 0.74, 0), Vector3(0.36, 0.74, 0), 0.07, WOOD)
			m.ball(Vector3(0, 0.86, 0), 0.12, 0.25, Color("#c8ac6c"))
		"hay":
			m.box(-0.4, 0, -0.26, 0.4, 0.42, 0.26, Color("#b8974a"))
			for x in [-0.2, 0.2]:
				m.box(x - 0.02, 0, -0.27, x + 0.02, 0.43, 0.27, Color("#6e5426"))
		"chest_open":
			m.kit("chest_body")
			m.box(-0.3, 0.26, -0.2, 0.3, 0.29, 0.22, SOOT)
			var was := m.xf
			m.xf = Transform3D(Basis(Vector3.RIGHT, -1.75), Vector3(0, 0.3, -0.28)) * Transform3D(Basis.IDENTITY, Vector3(0, -0.3, 0.28))
			m.kit("chest_lid")
			m.xf = was
		"loot_pile":
			m.kit("sack", Vector3(-0.1, 0, -0.05), 0.5)
			m.kit("coins", Vector3(0.17, 0, 0.14))
		"hoard":
			m.drum(Vector3.ZERO, 0.46, 0.3, 0.12, GOLD, 9)
			m.drum(Vector3(0.03, 0.12, -0.03), 0.3, 0.06, 0.16, GOLD.lightened(0.1), 8)
			m.kit("coins", Vector3(0.24, 0.06, 0.2))
			m.drum(Vector3(-0.22, 0.1, 0.18), 0.05, 0.09, 0.14, GOLD.darkened(0.15), 6)
			m.box(-0.05, 0.2, -0.2, 0.03, 0.28, -0.12, Color("#a02c3c"))
			m.box(0.13, 0.16, -0.12, 0.2, 0.22, -0.05, Color("#2f6ea0"))
		# ---- nature
		"stone":
			m.kit(["rock_c", "rock_e", "rock_c"][variant], Vector3.ZERO, 0.0, Vector3(1, [1.5, 1.7, 1.2][variant], 1), Color(0.88, 0.85, 0.84))
		"rubble":
			m.kit("rock_e", Vector3(-0.12, 0, -0.1), variant * 1.3, Vector3(0.6, 0.55, 0.6), Color(0.85, 0.82, 0.82))
			m.kit("rock_a", Vector3(0.2, 0, 0.2), 1.0, Vector3(0.6, 0.9, 0.6), Color(0.75, 0.73, 0.74))
			m.kit("rock_a", Vector3(0.24, 0, -0.24), 2.4, Vector3(0.4, 0.7, 0.4), Color(0.9, 0.87, 0.86))
			m.kit("rock_a", Vector3(-0.26, 0, 0.26), 4.0, Vector3(0.45, 0.8, 0.45), Color(0.8, 0.78, 0.78))
		"scree":
			for i in 5:
				m.kit("rock_a", Vector3(-0.32 + (i * 37 % 64) / 100.0, 0, -0.3 + i * 0.15), i * 1.7, Vector3(0.28, 0.6, 0.28), Color(0.85, 0.82, 0.8))
		"ore_vein":
			m.kit("rock_c", Vector3(0, 0, 0), 0.0, Vector3(1.15, 1.35, 1.15), Color(0.7, 0.68, 0.72))
			for q in [Vector3(-0.2, 0.2, 0.22), Vector3(0.1, 0.34, 0.14), Vector3(0.24, 0.14, 0.2), Vector3(-0.05, 0.48, -0.02), Vector3(-0.3, 0.26, -0.12), Vector3(0.24, 0.3, -0.12)]:
				m.ball(q, 0.055, 0.1, Color(0.92, 0.72, 0.36, 0.8), 5)
		"clay_bank":
			m.drum(Vector3.ZERO, 0.45, 0.3, 0.13, Color("#9c6a48"), 9)
			m.drum(Vector3(0.05, 0.12, -0.04), 0.27, 0.12, 0.08, Color("#b07a54"), 7)
		"herb_patch":
			for i in 7:
				var a := i * 2.4
				_sprig(m, Vector3(cos(a), 0, sin(a)) * (0.08 + 0.045 * i), 0.24, Color("#5c9a48"), Color("#c9b8f0") if i % 2 else Color("#f0e6a0"))
		"plant":
			for i in 6:
				var a := i * 1.05
				m.beam(Vector3.ZERO, Vector3(cos(a) * 0.28, 0.3 + 0.08 * (i % 3), sin(a) * 0.28), 0.05, LEAF if i % 2 else LEAF.lightened(0.12))
			m.ball(Vector3.ZERO, 0.14, 0.26, LEAF.darkened(0.1), 6)
		"flowers", "glowflower":
			var cols: Array = [[Color("#e6c04a"), Color("#d86a6a")], [Color("#d8d4f0"), Color("#8a6ad8")], [Color("#e88ab0"), Color("#f0e6c0")]][variant] if kind == "flowers" else [Color(0.95, 0.65, 1.0, 0.2), Color(0.6, 0.85, 1.0, 0.2)]
			for i in 7:
				var a := i * 2.4 + variant
				_sprig(m, Vector3(cos(a), 0, sin(a)) * (0.06 + 0.05 * i), 0.18 + 0.05 * (i % 3), LEAF.lightened(0.08), cols[i % 2])
		"mushroom":
			for i in 3:
				var a := i * 2.1 + variant
				_toadstool(m, Vector3(cos(a), 0, sin(a)) * 0.2 * minf(1.0, i + 0.4), 0.16 + 0.09 * (2 - i), [Color("#a8392c"), Color("#9a7048"), Color("#c8a878")][variant], Color("#d8ccb0"))
		"glowcap":
			for i in 5:
				var a := i * 2.4
				_toadstool(m, Vector3(cos(a), 0, sin(a)) * (0.07 * i), 0.14 + 0.07 * ((i * 2) % 3), Color(0.35, 0.95, 0.72, 0.15), Color("#7fae9c"))
		"giant_mushroom":
			m.drum(Vector3.ZERO, 0.24, 0.13, 1.9, Color("#a89cae"), 8, false)
			m.drum(Vector3(0, 1.75, 0), 0.55, 0.95, 0.12, Color("#c8bccc"), 11, false)
			m.drum(Vector3(0, 1.87, 0), 0.95, 0.7, 0.35, Color("#6e4a78"), 11, false)
			m.drum(Vector3(0, 2.22, 0), 0.7, 0.2, 0.3, Color("#7c5688"), 11)
			for i in 6:
				var a := i * 1.05 + 0.3
				m.ball(Vector3(cos(a) * 0.68, 2.08, sin(a) * 0.68), 0.09, 0.14, Color(0.72, 0.62, 0.9, 0.55), 5)
			_toadstool(m, Vector3(0.3, 0, 0.26), 0.4, Color("#7c5688"), Color("#a89cae"))
		"tree":   # one that isn't on a wall square (those are Ground3D's own)
			m.drum(Vector3.ZERO, 0.16, 0.12, 1.2, DARK, 6, false)
			m.ball(Vector3(0, 1.0, 0), 0.72, 2.1, LEAF, 9)
		"palm":
			var at := Vector3.ZERO
			for i in 5:
				var to := at + Vector3(0.06 + 0.02 * i, 0.5, 0.0)
				m.beam(at, to, 0.2 - 0.022 * i, Color("#8a6a42") if i % 2 else Color("#7a5c38"))
				at = to
			for i in 8:
				var a := TAU * i / 8.0
				var d := Vector3(cos(a), 0, sin(a))
				_frond(m, at, at + d * 0.5 + Vector3(0, 0.16, 0), at + d * 0.98 - Vector3(0, 0.28, 0), 0.17, Color("#4f8a3c") if i % 2 else Color("#447a36"))
			m.ball(at + Vector3(0.08, -0.16, 0.05), 0.08, 0.14, DARK, 6)
			m.ball(at + Vector3(-0.07, -0.16, -0.05), 0.08, 0.14, DARK, 6)
		"bush":
			for q in [[Vector3(-0.16, 0, 0.08), 0.3, 0.55], [Vector3(0.2, 0, -0.1), 0.28, 0.65], [Vector3(0.1, 0, 0.24), 0.22, 0.4], [Vector3(-0.1, 0, -0.24), 0.22, 0.45]]:
				m.ball(q[0], q[1], q[2], LEAF.darkened(0.08) if q[1] > 0.25 else LEAF)
			for i in 6:
				var a := i * 1.05
				m.beam(Vector3(cos(a) * 0.2, 0.2, sin(a) * 0.2), Vector3(cos(a + 0.4) * 0.48, 0.4 + 0.1 * (i % 3), sin(a + 0.4) * 0.48), 0.03, Color("#6a4a34"))
		"crystal":
			for q in [[Vector3.ZERO, 0.2, 1.45, 0.05, 0.02], [Vector3(0.22, 0, 0.1), 0.14, 0.95, 0.3, 0.1], [Vector3(-0.22, 0, 0.06), 0.13, 0.8, -0.32, 0.08], [Vector3(0.04, 0, -0.24), 0.12, 0.7, 0.05, -0.36], [Vector3(-0.08, 0, 0.26), 0.1, 0.55, -0.1, 0.4]]:
				var was := m.xf
				m.xf = Transform3D(Basis(Vector3.BACK, -q[3]) * Basis(Vector3.RIGHT, q[4]), q[0])
				m.drum(Vector3(0, -0.05, 0), q[1] * 0.75, q[1], q[2] * 0.72, Color(0.45, 0.68, 0.95, 0.3), 6, false)
				m.drum(Vector3(0, q[2] * 0.72 - 0.05, 0), q[1], 0.01, q[2] * 0.28, Color(0.7, 0.88, 1.0, 0.2), 6, false)
				m.xf = was
		"stalagmite":
			for q in [[Vector3(-0.04, 0, -0.04), 0.34, 1.55], [Vector3(0.26, 0, 0.18), 0.17, 0.75], [Vector3(-0.26, 0, 0.24), 0.14, 0.5]]:
				m.drum(q[0], q[1], q[1] * 0.55, q[2] * 0.4, Color("#6a5a48"), 7, false)
				m.drum(q[0] + Vector3(0.02, q[2] * 0.4, 0), q[1] * 0.55, 0.0, q[2] * 0.6, Color("#7c6a54"), 7, false)
		"bones":
			m.kit("bone", Vector3(-0.12, 0.05, 0.2), 0.4)
			m.kit("bone", Vector3(0.16, 0.05, -0.1), 1.9)
			m.kit("skull", Vector3(-0.14, 0, -0.16), 0.6, Vector3.ONE * 0.85)
		"nest":
			m.around(10, 0.32, func(p, a): m.beam(p + Vector3(-sin(a) * 0.16, 0.04, cos(a) * 0.16), p + Vector3(sin(a) * 0.16, 0.16, -cos(a) * 0.16), 0.09, Color("#6a5030") if int(a * 5.0) & 1 else Color("#7a6038")))
			m.drum(Vector3.ZERO, 0.3, 0.3, 0.05, Color("#3a2c18"), 10)
		"eggs":
			for i in 5:
				var a := i * 2.4
				m.ball(Vector3(cos(a), 0, sin(a)) * (0.07 * i), 0.1, 0.27, Color("#d8d4c0") if i % 2 else Color("#c8c0a8"))
		"web":
			for i in 8:
				var a := TAU * i / 8.0
				m.beam(Vector3(0, 0.05, 0), Vector3(cos(a) * 0.5, 0.02 + 0.3 * (i % 2), sin(a) * 0.5), 0.014, Color(0.86, 0.87, 0.92, 0.85))
				for r in [0.2, 0.36]:
					m.beam(Vector3(cos(a) * r, 0.05 + 0.3 * r * (i % 2), sin(a) * r), Vector3(cos(a + TAU / 8.0) * r, 0.05 + 0.3 * r * ((i + 1) % 2), sin(a + TAU / 8.0) * r), 0.012, Color(0.86, 0.87, 0.92, 0.85))
		"spray":
			for i in 5:
				m.ball(Vector3(-0.34 + i * 0.17, 0, -0.08 + 0.16 * (i % 2)), 0.15 + 0.03 * (i % 2), 0.32 + 0.12 * (i % 3), Color(0.86, 0.93, 0.97, 0.75), 6)
		"stump":
			m.drum(Vector3.ZERO, 0.25, 0.2, 0.26, DARK, 9, false)
			m.drum(Vector3(0, 0.25, 0), 0.2, 0.2, 0.012, WOOD.lightened(0.25), 9)
			m.drum(Vector3(0, 0.255, 0), 0.1, 0.1, 0.012, WOOD, 8)
			for i in 3:
				var a := 0.6 + i * 2.1
				m.beam(Vector3(cos(a) * 0.3, 0.02, sin(a) * 0.3), Vector3(cos(a) * 0.44, 0.02, sin(a) * 0.44), 0.04, WOOD)
		"branch":
			m.beam(Vector3(-0.38, 0.04, 0.1), Vector3(0.1, 0.05, -0.04), 0.08, DARK)
			m.beam(Vector3(0.1, 0.05, -0.04), Vector3(0.4, 0.05, 0.06), 0.06, DARK)
			m.beam(Vector3(-0.02, 0.05, 0.0), Vector3(0.16, 0.1, -0.26), 0.04, DARK)
		# ---- buildings and places
		"door_obj", "door_open", "door":
			for x in [-0.5, 0.4]:
				m.box(x, 0, -0.14, x + 0.1, 2.0, 0.14, Color("#4a4550"))
			m.box(-0.4, 1.47, -0.14, 0.4, 2.0, 0.14, Color("#58535e"))
			if kind == "door":
				m.kit("door_leaf")
		"window":
			for x in [-0.5, 0.4]:
				m.box(x, 0, -0.14, x + 0.1, 2.0, 0.14, Color("#4a4550"))
			m.box(-0.4, 1.47, -0.14, 0.4, 2.0, 0.14, Color("#58535e"))
			m.box(-0.4, 0, -0.14, 0.4, 0.68, 0.14, Color("#58535e"))
			m.box(-0.44, 0.68, -0.18, 0.44, 0.73, 0.18, WOOD)
		"padlock":
			for z in [-0.1, 0.06]:
				m.box(-0.07, 0.62, z, 0.07, 0.74, z + 0.04, GOLD)
				m.box(-0.045, 0.74, z + 0.01, 0.045, 0.8, z + 0.03, STEEL)
		"secret_door":   # only on the DM's screen
			for x in [-0.4, 0.37]:
				for i in 4:
					m.box(x, 0.08 + i * 0.37, 0, x + 0.045, 0.34 + i * 0.37, 0.025, VIOLET)
			for i in 3:
				m.box(-0.37 + i * 0.26, 1.5, 0, -0.15 + i * 0.26, 1.545, 0.025, VIOLET)
		"weak_wall", "cracked_wall":
			for line in [[Vector2(-0.3, 1.9), Vector2(-0.1, 1.4), Vector2(-0.2, 1.0), Vector2(0.08, 0.5), Vector2(-0.05, 0.0)], [Vector2(-0.1, 1.4), Vector2(0.24, 1.15), Vector2(0.36, 0.8)], [Vector2(0.08, 0.5), Vector2(0.36, 0.28)], [Vector2(-0.2, 1.0), Vector2(-0.42, 0.7)]]:
				for i in line.size() - 1:
					m.beam(Vector3(line[i].x, line[i].y, 0), Vector3(line[i + 1].x, line[i + 1].y, 0), 0.045, SOOT)
			if kind == "weak_wall":
				m.beam(Vector3(-0.45, 0.55, 0.03), Vector3(0.45, 0.8, 0.03), 0.1, WOOD)
				m.beam(Vector3(-0.42, 1.5, 0.03), Vector3(0.45, 1.25, 0.03), 0.1, WOOD.darkened(0.15))
		"cracks":   # a broken wall in a picture: there is no wall to put them on
			for i in 6:
				var a := TAU * i / 6.0 + 0.3
				m.beam(Vector3(cos(a) * 0.04, 0.01, sin(a) * 0.04), Vector3(cos(a + 0.2) * 0.42, 0.01, sin(a + 0.2) * 0.42), 0.03, SOOT)
		"slit":
			for x in [-0.5, 0.08]:
				m.box(x, 0, -0.5, x + 0.42, 2.0, 0.5, STONE.darkened(0.2))
			m.box(-0.08, 0, -0.5, 0.08, 0.5, 0.5, STONE.darkened(0.28))
			m.box(-0.08, 1.6, -0.5, 0.08, 2.0, 0.5, STONE.darkened(0.28))
			m.box(-0.08, 0.5, -0.02, 0.08, 1.6, 0.02, SOOT)
		"trapdoor":
			m.box(-0.36, 0, -0.36, 0.36, 0.03, 0.36, DARK)
			for i in 4:
				m.box(-0.32 + i * 0.165, 0.03, -0.32, -0.18 + i * 0.165, 0.05, 0.32, WOOD)
			m.box(-0.34, 0.05, -0.2, 0.34, 0.06, -0.14, IRON)
			m.box(-0.06, 0.05, 0.14, 0.06, 0.09, 0.18, STEEL)
		"stairs":
			for i in 6:
				var z := 0.48 - i * 0.16
				m.box(-0.46, 0, z - 0.16, 0.46, 0.12 + i * 0.13, z, STONE if i % 2 else STONE.darkened(0.08))
			for x in [-0.5, 0.44]:
				m.box(x, 0, -0.48, x + 0.06, 0.95, -0.28, ROCK)
		"statue":
			m.box(-0.34, 0, -0.34, 0.34, 0.14, 0.34, ROCK)
			m.kit("plinth", Vector3(0, 0.12, 0), 0.0, Vector3(1.15, 0.5, 1.15))
			var g := STONE.lightened(0.1)
			m.drum(Vector3(0, 0.55, 0), 0.2, 0.12, 0.55, g, 8, false)
			m.drum(Vector3(0, 1.1, 0), 0.13, 0.17, 0.26, g, 8)
			m.ball(Vector3(0, 1.38, 0), 0.1, 0.23, g.lightened(0.06))
			m.beam(Vector3(-0.17, 1.3, 0), Vector3(-0.13, 1.0, 0.16), 0.08, g)
			m.beam(Vector3(0.17, 1.3, 0), Vector3(0.12, 1.02, 0.18), 0.08, g)
			m.box(-0.025, 0.55, 0.17, 0.025, 1.2, 0.2, g.darkened(0.15))
			m.box(-0.1, 1.08, 0.165, 0.1, 1.12, 0.205, g.darkened(0.15))
		"altar":
			m.box(-0.44, 0, -0.26, 0.44, 0.1, 0.26, ROCK)
			m.box(-0.38, 0.1, -0.2, 0.38, 0.48, 0.2, STONE)
			m.box(-0.46, 0.48, -0.28, 0.46, 0.57, 0.28, STONE.lightened(0.08))
			m.box(-0.16, 0.57, -0.285, 0.16, 0.58, 0.285, Color("#7a2630"))
			m.box(-0.16, 0.3, 0.281, 0.16, 0.58, 0.29, Color("#7a2630"))
			for x in [-0.34, 0.34]:
				m.drum(Vector3(x, 0.57, 0), 0.04, 0.035, 0.16, Color("#e6dcc0"), 6)
				m.drum(Vector3(x, 0.73, 0), 0.025, 0.0, 0.07, Color(1.0, 0.75, 0.3, 0.1), 5)
		"sarcophagus":
			m.kit("coffin", Vector3.ZERO, 0.0, Vector3.ONE, Color(0.95, 0.98, 1.05))
		"urn":
			m.drum(Vector3.ZERO, 0.12, 0.24, 0.24, Color("#a06a48"), 9, false)
			m.drum(Vector3(0, 0.24, 0), 0.24, 0.11, 0.2, Color("#b07850"), 9, false)
			m.drum(Vector3(0, 0.44, 0), 0.11, 0.15, 0.08, Color("#a06a48"), 9)
			m.drum(Vector3(0, 0.2, 0), 0.245, 0.245, 0.05, Color("#e0c890"), 9)
		"fountain":
			m.around(10, 0.43, func(p, a):
				var was := m.xf
				m.xf = Transform3D(Basis(Vector3.UP, -a), p)
				m.box(-0.05, -0.3, -0.15, 0.05, 0.2, 0.15, STONE)
				m.xf = was)
			m.drum(Vector3(0, -0.3, 0), 0.4, 0.4, 0.4, Color("#5a92b4"), 10)
			m.drum(Vector3(0, 0, 0), 0.08, 0.06, 0.45, STONE, 7)
			m.drum(Vector3(0, 0.4, 0), 0.06, 0.2, 0.08, STONE.lightened(0.08), 9)
			m.drum(Vector3(0, 0.47, 0), 0.16, 0.05, 0.05, Color("#8cc0dc"), 8)
		"stall", "tent_canopy":
			m.kit("canopy", Vector3.ZERO, 0.0, Vector3.ONE, Color(0.8, 0.72, 0.68))
			m.box(-0.42, 0, 0.1, 0.42, 0.42, 0.4, WOOD)
			m.box(-0.45, 0.42, 0.07, 0.45, 0.47, 0.43, Color("#93683f"))
			for i in 4:
				m.ball(Vector3(-0.3 + i * 0.2, 0.47, 0.25), 0.075, 0.13, [Color("#b03a30"), Color("#d8a040"), Color("#6a9a40"), Color("#a0603a")][i], 6)
		"tent":
			var cv := Color("#a08e68")
			var top := 1.5
			for s: float in [-1.0, 1.0]:   # the two slopes, inside and out
				var foot := 0.47 * s
				var a := Vector3(0, top, -0.47)
				var b := Vector3(0, top, 0.47)
				var d := Vector3(foot, 0, 0.47)
				var e := Vector3(foot, 0, -0.47)
				if s > 0:
					m.quad(b, a, e, d, cv)
					m.quad(a, b, d, e, cv.darkened(0.45))
				else:
					m.quad(a, b, d, e, cv.darkened(0.12))
					m.quad(b, a, e, d, cv.darkened(0.45))
			m.quad(Vector3(0, top, -0.46), Vector3(0, top, -0.46), Vector3(-0.47, 0, -0.46), Vector3(0.47, 0, -0.46), cv.darkened(0.2))   # its back
			m.quad(Vector3(0, top, 0.44), Vector3(0, top, 0.44), Vector3(0.47, 0, 0.44), Vector3(0.13, 0, 0.44), cv.darkened(0.08))     # the flaps
			m.quad(Vector3(0, top, 0.44), Vector3(0, top, 0.44), Vector3(-0.13, 0, 0.44), Vector3(-0.47, 0, 0.44), cv.darkened(0.08))
			m.beam(Vector3(0, top, -0.5), Vector3(0, top, 0.5), 0.05, DARK)
			m.beam(Vector3(0, 0, 0.45), Vector3(0, top + 0.08, 0.45), 0.04, DARK)
		"lean_to":
			for i in 6:
				var x := -0.42 + i * 0.168
				m.beam(Vector3(x, 0, -0.42), Vector3(x, 0.95, 0.32), 0.11, LEAF if i % 2 else LEAF.lightened(0.1))
			for x in [-0.44, 0.44]:
				m.beam(Vector3(x, 0, 0.36), Vector3(x, 1.0, 0.34), 0.06, DARK)
			m.beam(Vector3(-0.48, 0.95, 0.36), Vector3(0.48, 0.95, 0.36), 0.06, DARK)
		"roof":   # its rafters only: whoever is under it still shows
			for x in [-0.33, 0.0, 0.33]:
				m.beam(Vector3(x, 2.0, -0.5), Vector3(x, 2.0, 0.5), 0.05, Color("#8a6e3c"))
			m.beam(Vector3(-0.5, 2.05, 0), Vector3(0.5, 2.05, 0), 0.06, DARK)
		"shrine":
			m.kit("shrine", Vector3(0, 0, 0.27))
		"waymark":
			m.box(-0.42, 0, -0.18, 0.42, 0.06, 0.2, ROCK)
			m.kit("milestone", Vector3(0, 0.04, 0))
			_sprig(m, Vector3(-0.32, 0, 0.32), 0.18, LEAF, Color("#d9c25a"))
			_sprig(m, Vector3(0.32, 0, 0.3), 0.16, LEAF, Color("#c96a6a"))
		"signpost":
			m.box(-0.045, 0, -0.045, 0.045, 1.3, 0.045, DARK)
			m.box(-0.36, 1.0, 0.045, 0.26, 1.18, 0.08, WOOD)
			m.beam(Vector3(0.25, 1.09, 0.062), Vector3(0.38, 1.09, 0.062), 0.08, WOOD)
			m.box(-0.24, 0.74, 0.045, 0.34, 0.92, 0.08, WOOD.darkened(0.12))
			m.beam(Vector3(-0.23, 0.83, 0.062), Vector3(-0.36, 0.83, 0.062), 0.08, WOOD.darkened(0.12))
		"board":
			for x in [-0.4, 0.34]:
				m.box(x, 0, -0.04, x + 0.06, 1.35, 0.04, DARK)
			m.box(-0.42, 0.5, -0.03, 0.42, 1.2, 0.03, WOOD)
			m.box(-0.48, 1.2, -0.12, 0.48, 1.26, 0.14, WOOD.darkened(0.2))
			for q in [[-0.33, 0.8, 0.22, 0.3], [-0.05, 0.9, 0.18, 0.22], [0.18, 0.72, 0.2, 0.34], [-0.12, 0.58, 0.2, 0.22]]:
				m.box(q[0], q[1], 0.03, q[0] + q[2], q[1] + q[3], 0.04, Color("#e0d4b0"))
		"trophy":
			m.box(-0.16, 1.1, 0, 0.16, 1.5, 0.04, DARK)
			m.kit("skull", Vector3(0, 1.18, 0.14))
			for s: float in [-1.0, 1.0]:
				m.beam(Vector3(0.1 * s, 1.42, 0.12), Vector3(0.3 * s, 1.6, 0.14), 0.035, Color("#d8c8a0"))
				m.beam(Vector3(0.3 * s, 1.6, 0.14), Vector3(0.28 * s, 1.8, 0.16), 0.03, Color("#d8c8a0"))
				m.beam(Vector3(0.3 * s, 1.6, 0.14), Vector3(0.42 * s, 1.72, 0.16), 0.03, Color("#d8c8a0"))
		"dartboard":
			m.xf = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 1.1, 0))
			for q in [[0.28, 0.04, SOOT], [0.2, 0.05, Color("#d8c8a0")], [0.12, 0.06, Color("#a03030")], [0.04, 0.07, SOOT]]:
				m.drum(Vector3.ZERO, q[0], q[0], q[1], q[2], 12)
			m.xf = Transform3D.IDENTITY
		"banner":
			m.kit("banner", Vector3(0, 0.15, 0.1))
		"wallshelf":
			m.kit("wallshelf", Vector3(0, 0.95, 0))
		"rack":
			m.box(-0.46, 0.5, 0, 0.46, 1.4, 0.03, DARK)
			m.kit("arms", Vector3(0, 0.95, 0.05))
		# ---- small things to pick up or trip over
		"bottle":
			m.kit("bottle", Vector3(0.08, 0, 0.06))
		"table_leg":
			m.beam(Vector3(-0.28, 0.05, 0.1), Vector3(0.26, 0.05, -0.1), 0.09, WOOD)
			m.box(-0.33, 0, 0.05, -0.23, 0.12, 0.17, DARK)
		"pitchfork":
			m.beam(Vector3(-0.44, 0.03, 0.2), Vector3(0.16, 0.03, -0.08), 0.045, WOOD)
			for q in [Vector3(0.42, 0.03, -0.32), Vector3(0.46, 0.03, -0.22), Vector3(0.5, 0.03, -0.11)]:
				m.beam(Vector3(0.18, 0.03, -0.09), q, 0.025, STEEL)
		"torch":
			m.xf = Transform3D(Basis(Vector3.RIGHT, PI * 0.5 - 0.08), Vector3(0, 0.12, 0))
			m.kit("torch", Vector3(0, 0, 0))
			m.xf = Transform3D.IDENTITY
		"weapon_item":
			m.beam(Vector3(-0.12, 0.03, 0.06), Vector3(0.4, 0.03, -0.2), 0.055, STEEL)
			m.beam(Vector3(-0.17, 0.035, -0.03), Vector3(-0.08, 0.035, 0.15), 0.05, GOLD)
			m.beam(Vector3(-0.14, 0.035, 0.07), Vector3(-0.33, 0.035, 0.165), 0.05, DARK)
		"trap", "trap_hidden":
			var hid := kind == "trap_hidden"   # only on the DM's screen
			var red := Color(1.0, 0.42, 0.36, 0.35) if not hid else Color(1.0, 0.42, 0.36, 0.7)
			if hid:
				for i in 4:
					var q := -0.34 + i * 0.17
					for z in [-0.34, 0.31]:
						m.box(q, 0, z, q + 0.1, 0.02, z + 0.03, red)
						m.box(z, 0, q, z + 0.03, 0.02, q + 0.1, red)
			else:
				m.box(-0.34, 0, -0.34, 0.34, 0.03, 0.34, Color("#4a3a3c"))
				for z in [-0.34, 0.31]:
					m.box(-0.34, 0.03, z, 0.34, 0.045, z + 0.03, red)
					m.box(z, 0.03, -0.34, z + 0.03, 0.045, 0.34, red)
			for e in [[Vector3(0, 0.05, -0.22), Vector3(0.21, 0.05, 0.16)], [Vector3(0.21, 0.05, 0.16), Vector3(-0.21, 0.05, 0.16)], [Vector3(-0.21, 0.05, 0.16), Vector3(0, 0.05, -0.22)]]:
				m.beam(e[0], e[1], 0.035, red)
			m.box(-0.02, 0.03, -0.08, 0.02, 0.06, 0.05, red)
			m.box(-0.02, 0.03, 0.08, 0.02, 0.06, 0.12, red)
		"trap_off":
			m.box(-0.34, 0, -0.34, 0.34, 0.02, 0.34, Color("#4c4850"))
			m.beam(Vector3(-0.3, 0.02, -0.3), Vector3(0.3, 0.02, 0.3), 0.04, Color("#86808e"))
			m.beam(Vector3(0.3, 0.02, -0.3), Vector3(-0.3, 0.02, 0.3), 0.04, Color("#86808e"))
		# ---- lamps
		"lamp":
			m.kit("lamp")
			m.box(-0.05, 0.92, 0.1, 0.05, 1.04, 0.2, Color(1.0, 0.85, 0.5, 0.05))
		"lamp_out":
			m.kit("lamp", Vector3.ZERO, 0.0, Vector3.ONE, Color(0.7, 0.7, 0.74))
		# ---- crafting, digging and building
		"hide_rack":
			for x in [-0.4, 0.36]:
				m.box(x, 0, -0.03, x + 0.04, 1.0, 0.03, DARK)
			m.box(-0.42, 0.94, -0.03, 0.42, 1.0, 0.03, DARK)
			m.box(-0.3, 0.2, -0.015, 0.3, 0.88, 0.015, Color("#b08a5c"))
			m.box(-0.36, 0.3, -0.012, 0.36, 0.5, 0.012, Color("#a07c50"))
		"timber_pile":
			m.kit("lumber", Vector3(0, 0, 0.08))
			m.kit("lumber", Vector3(0, 0.2, -0.04), 0.0, Vector3(0.92, 1, 0.8))
		"trench":
			m.box(-0.4, 0, -0.3, 0.4, 0.012, 0.3, Color("#2e2218"))
			for z in [-0.4, 0.4]:
				m.drum(Vector3(-0.22, 0, z), 0.18, 0.08, 0.13, EARTH, 6)
				m.drum(Vector3(0.12, 0, z), 0.22, 0.1, 0.16, EARTH.lightened(0.06), 6)
				m.drum(Vector3(0.36, 0, z), 0.12, 0.05, 0.1, EARTH, 6)
		"pit_rim":
			for i in 8:
				var a := TAU * i / 8.0 + 0.4
				m.drum(Vector3(cos(a), 0, sin(a)).clamp(Vector3(-0.7, 0, -0.7), Vector3(0.7, 0, 0.7)) * 0.62, 0.12, 0.05, 0.09, EARTH if i % 2 else EARTH.lightened(0.07), 6)
		"dug_earth":
			m.drum(Vector3.ZERO, 0.38, 0.28, 0.035, EARTH.darkened(0.1), 9)
			for i in 5:
				m.ball(Vector3(cos(i * 1.3), 0.02, sin(i * 1.3)) * 0.24, 0.05, 0.07, EARTH.darkened(0.25), 5)
		"dirt_mound", "dirt_mound_hidden":
			m.drum(Vector3.ZERO, 0.32, 0.2, 0.12, EARTH, 8)
			m.drum(Vector3(-0.03, 0.12, -0.03), 0.2, 0.08, 0.07, EARTH.lightened(0.1), 7)
			if kind == "dirt_mound_hidden":
				m.around(8, 0.4, func(p, _a): m.box(p.x - 0.03, 0, p.z - 0.03, p.x + 0.03, 0.03, p.z + 0.03, VIOLET))
		"mud":
			m.drum(Vector3(0.02, 0, 0), 0.5, 0.46, 0.018, Color("#4c3822"), 9)
			m.drum(Vector3(-0.14, 0.012, 0.1), 0.16, 0.14, 0.012, Color("#5e4830"), 8)
			m.drum(Vector3(0.18, 0.012, -0.12), 0.12, 0.1, 0.012, Color("#5e4830"), 8)
		"thin_ice", "brittle_ice":
			var col := Color("#5a7f99") if kind == "thin_ice" else Color("#3e5f78")
			var t := 0.018 if kind == "thin_ice" else 0.03
			for i in (3 if kind == "thin_ice" else 7):
				var a := TAU * i / (3.0 if kind == "thin_ice" else 7.0) + 0.3
				var mid := Vector3(cos(a) * 0.24, 0, sin(a) * 0.24)
				m.beam(Vector3.ZERO, mid, t, col)
				m.beam(mid, Vector3(cos(a + 0.25) * 0.47, 0, sin(a + 0.25) * 0.47), t, col)
				if kind == "brittle_ice":
					var b := a + TAU / 7.0
					m.beam(mid, Vector3(cos(b) * 0.24, 0, sin(b) * 0.24), t * 0.7, col)
		"site_mark":
			for x in [-0.44, 0.44]:
				for z in [-0.44, 0.44]:
					m.box(x - 0.02, 0, z - 0.02, x + 0.02, 0.18, z + 0.02, WOOD)
				m.box(-0.44, 0.13, x - 0.006, 0.44, 0.145, x + 0.006, Color("#e6d8a0"))
				m.box(x - 0.006, 0.13, -0.44, x + 0.006, 0.145, 0.44, Color("#e6d8a0"))
		"barricade":
			for i in 3:
				var x := -0.32 + i * 0.32
				m.beam(Vector3(x - 0.13, 0, 0.2), Vector3(x + 0.1, 0.72, -0.16), 0.07, DARK)
				m.beam(Vector3(x + 0.13, 0, 0.2), Vector3(x - 0.1, 0.72, -0.16), 0.07, WOOD)
			m.beam(Vector3(-0.48, 0.38, 0.03), Vector3(0.48, 0.38, 0.03), 0.09, WOOD.darkened(0.1))
		"bridge_planks", "deck", "ship_hold":
			for i in 4:
				m.box(-0.5, -0.04, -0.49 + i * 0.25, 0.5, 0.025, -0.27 + i * 0.25, WOOD.lightened(0.05) if i % 2 else WOOD)
			m.box(-0.5, -0.05, -0.5, 0.5, 0.0, 0.5, DARK)
			if kind == "ship_hold":
				m.box(-0.3, 0.02, -0.2, 0.2, 0.09, 0.3, DARK)
				m.box(-0.25, 0.09, -0.15, 0.15, 0.1, 0.25, WOOD)
				m.drum(Vector3(0.34, 0, -0.34), 0.11, 0.07, 2.8, Color("#5a4028"), 8)
				m.beam(Vector3(-0.1, 2.2, -0.34), Vector3(0.5, 2.2, -0.34), 0.06, DARK)
		# ---- magic
		"fey_ring":
			m.ball(Vector3.ZERO, 0.17, 0.42, Color(0.75, 0.62, 0.95, 0.45), 6)
			m.around(9, 0.4, func(p, a): _toadstool(m, p, 0.16 + 0.05 * (int(a * 4.0) % 2), Color("#c84a5a"), Color("#e6dcc8")))
		"moon_gate":
			for i in 14:
				var a := TAU * i / 14.0
				var b := TAU * (i + 1) / 14.0
				m.beam(Vector3(cos(a) * 0.72, 1.02 + sin(a) * 0.92, 0), Vector3(cos(b) * 0.72, 1.02 + sin(b) * 0.92, 0), 0.16, Color(0.8, 0.85, 0.95, 0.55))
			m.box(-0.4, 0, -0.2, 0.4, 0.1, 0.2, STONE)
		"annihilation":
			m.ball(Vector3(0, 0.25, 0), 0.3, 0.6, Color(0.01, 0.0, 0.02), 12)
			m.around(12, 0.4, func(p, _a): m.box(p.x - 0.03, 0.53, p.z - 0.03, p.x + 0.03, 0.57, p.z + 0.03, Color(0.65, 0.35, 0.9, 0.1)))
		"force_disk":
			m.drum(Vector3(0, 0.55, 0), 0.4, 0.42, 0.035, Color(0.62, 0.78, 1.0, 0.3), 16)
		"unicorn":
			var wh := Color("#eeeaf0")
			for q in [Vector2(-0.24, -0.09), Vector2(-0.24, 0.09), Vector2(0.2, -0.09), Vector2(0.2, 0.09)]:
				m.beam(Vector3(q.x, 0, q.y), Vector3(q.x, 0.5, q.y), 0.07, wh.darkened(0.08))
			m.beam(Vector3(-0.34, 0.58, 0), Vector3(0.28, 0.6, 0), 0.26, wh)
			m.beam(Vector3(0.22, 0.6, 0), Vector3(0.38, 0.95, 0), 0.15, wh)
			m.beam(Vector3(0.34, 0.95, 0), Vector3(0.56, 0.86, 0), 0.12, wh)
			m.beam(Vector3(0.14, 0.72, 0), Vector3(0.32, 1.03, 0), 0.07, Color("#c8b0e0"))
			m.beam(Vector3(-0.34, 0.62, 0), Vector3(-0.46, 0.25, 0), 0.07, Color("#c8b0e0"))
			m.beam(Vector3(0.42, 1.0, 0), Vector3(0.52, 1.3, 0), 0.035, Color(0.95, 0.8, 0.4, 0.6))
		# ---- wheels and war machines
		"cart":
			_wagon(m, 0.64, 0.42, WOOD)
		"veh_cart", "veh_wagon", "veh_carriage", "veh_chariot", "veh_sled":
			_vehicle(m, kind.trim_prefix("veh_"))
		"siege_ballista", "siege_cannon", "siege_mangonel", "siege_trebuchet", "siege_ram", "siege_cauldron", "siege_tower", "siege_parts":
			_siege(m, kind.trim_prefix("siege_"))
		"siege_shot":
			m.ball(Vector3(0, 0.55, 0.1), 0.1, 0.2, IRON)
		"siege_foe":
			m.beam(Vector3(-0.42, 0, -0.42), Vector3(-0.42, 1.2, -0.42), 0.04, DARK)
			m.box(-0.42, 0.95, -0.43, -0.12, 1.15, -0.41, Color("#c03030"))
		_:
			return false
	return true

static func _sprig(m: Shape, p: Vector3, h: float, stem: Color, head: Color) -> void:
	m.beam(p, p + Vector3(0.02, h, 0.01), 0.022, stem)
	m.beam(p, p + Vector3(-0.07, h * 0.5, 0.05), 0.03, stem)
	m.ball(p + Vector3(0.02, h - 0.02, 0.01), 0.05, 0.07, head, 5)

static func _toadstool(m: Shape, p: Vector3, h: float, cap: Color, stem: Color) -> void:
	m.drum(p, h * 0.16, h * 0.12, h * 0.7, stem, 6, false)
	m.drum(p + Vector3(0, h * 0.6, 0), h * 0.45, h * 0.32, h * 0.22, cap, 7, false)
	m.drum(p + Vector3(0, h * 0.82, 0), h * 0.32, h * 0.06, h * 0.18, Color(cap.lightened(0.1), cap.a), 7)

## A palm's leaf, bent over at the middle, seen from both sides.
static func _frond(m: Shape, a: Vector3, b: Vector3, d: Vector3, wide: float, col: Color) -> void:
	var side := (d - a).cross(Vector3.UP).normalized() * wide
	for s: float in [1.0, -1.0]:
		var e: Vector3 = side * s
		m.quad(a, a, b + e, b - e, col.lightened(0.05) if s > 0 else col.darkened(0.2))
		m.quad(b - e, b + e, d, d, col if s > 0 else col.darkened(0.25))

## A bed on two wheels, its shafts to the east.
static func _wagon(m: Shape, long: float, high: float, col: Color, four := false) -> void:
	var l := long * 0.5
	m.box(-l, high - 0.12, -0.27, l, high - 0.06, 0.27, col.darkened(0.15))
	for z in [-0.29, 0.25]:
		m.box(-l, high - 0.1, z, l, high + 0.16, z + 0.04, col)
	for x in [-l, l - 0.04]:
		m.box(x, high - 0.1, -0.25, x + 0.04, high + 0.16, 0.25, col)
	for x in ([-l * 0.6, l * 0.6] if four else [-l * 0.15]):
		for z in [-0.34, 0.34]:
			m.wheel(Vector3(x, 0.22, z), 0.22, true)
	for z in [-0.12, 0.12]:
		m.beam(Vector3(l, high - 0.1, z), Vector3(l + 0.4 * long, high - 0.16, z), 0.04, DARK)

static func _vehicle(m: Shape, what: String) -> void:
	match what:
		"cart":
			_wagon(m, 0.66, 0.38, WOOD)
		"wagon":
			_wagon(m, 0.72, 0.38, WOOD, true)
			_hoops(m, 0.33, 0.52, Color("#e0d4b8"))
		"carriage":
			_wagon(m, 0.66, 0.36, Color("#5a2a3a"), true)
			m.box(-0.26, 0.4, -0.25, 0.26, 0.9, 0.25, Color("#6a3040"))
			m.box(-0.3, 0.9, -0.29, 0.3, 0.96, 0.29, Color("#4a2230"))
			for z in [-0.262, 0.252]:
				m.box(-0.12, 0.6, z, 0.12, 0.82, z + 0.01, Color("#9ab8c8"))
		"chariot":
			m.box(-0.22, 0.2, -0.2, 0.2, 0.25, 0.2, DARK)
			m.box(0.16, 0.25, -0.2, 0.2, 0.62, 0.2, Color("#8a4a32"))
			for z in [-0.22, 0.18]:
				m.box(-0.18, 0.25, z, 0.2, 0.52, z + 0.04, Color("#8a4a32"))
				m.wheel(Vector3(-0.04, 0.2, z * 1.45), 0.2, true)
			m.beam(Vector3(0.2, 0.24, 0), Vector3(0.5, 0.3, 0), 0.04, DARK)
		"sled":
			for z in [-0.22, 0.22]:
				m.beam(Vector3(-0.42, 0.03, z), Vector3(0.36, 0.03, z), 0.05, STEEL)
				m.beam(Vector3(0.36, 0.03, z), Vector3(0.48, 0.2, z), 0.05, STEEL)
				m.beam(Vector3(-0.3, 0.03, z), Vector3(-0.3, 0.2, z), 0.04, DARK)
				m.beam(Vector3(0.2, 0.03, z), Vector3(0.2, 0.2, z), 0.04, DARK)
			m.box(-0.4, 0.18, -0.27, 0.32, 0.24, 0.27, WOOD)

## A wagon's canvas over its hoops.
static func _hoops(m: Shape, l: float, y: float, col: Color) -> void:
	var arc := [Vector2(-0.28, 0.0), Vector2(-0.25, 0.26), Vector2(-0.12, 0.4), Vector2(0.12, 0.4), Vector2(0.25, 0.26), Vector2(0.28, 0.0)]
	for i in 5:
		var a: Vector2 = arc[i]
		var b: Vector2 = arc[i + 1]
		m.quad(Vector3(-l, y + a.y, a.x), Vector3(l, y + a.y, a.x), Vector3(l, y + b.y, b.x), Vector3(-l, y + b.y, b.x), col.darkened(0.5))
		m.quad(Vector3(l, y + a.y, a.x), Vector3(-l, y + a.y, a.x), Vector3(-l, y + b.y, b.x), Vector3(l, y + b.y, b.x), col if i % 2 else col.darkened(0.06))

static func _siege(m: Shape, what: String) -> void:
	var frame := func(l: float, w: float, y: float) -> void:
		for z in [-w, w]:
			m.beam(Vector3(-l, y, z), Vector3(l, y, z), 0.09, WOOD)
		for x in [-l, l]:
			m.beam(Vector3(x, y, -w), Vector3(x, y, w), 0.09, DARK)
	match what:
		"ballista":
			frame.call(0.3, 0.22, 0.12)
			m.box(-0.06, 0.12, -0.06, 0.06, 0.5, 0.06, DARK)
			m.beam(Vector3(0, 0.5, 0.42), Vector3(0, 0.56, -0.44), 0.1, WOOD)
			for s: float in [-1.0, 1.0]:
				m.beam(Vector3(0, 0.56, -0.3), Vector3(0.44 * s, 0.56, -0.16), 0.06, DARK)
				m.beam(Vector3(0.44 * s, 0.56, -0.16), Vector3(0, 0.58, 0.18), 0.018, Color("#d8cca8"))
			m.beam(Vector3(0, 0.6, 0.18), Vector3(0, 0.62, -0.48), 0.03, STEEL)
		"cannon":
			m.box(-0.18, 0.14, -0.2, 0.18, 0.3, 0.36, WOOD)
			for z in [-0.1, 0.26]:
				for x in [-0.23, 0.23]:
					m.wheel(Vector3(x, 0.12, z), 0.12)
			m.xf = Transform3D(Basis(Vector3.RIGHT, -PI * 0.5 + 0.12), Vector3(0, 0.38, 0.34))
			m.drum(Vector3.ZERO, 0.15, 0.1, 0.8, IRON, 10)
			m.xf = Transform3D.IDENTITY
		"mangonel", "trebuchet":
			var tall := 0.95 if what == "trebuchet" else 0.5
			frame.call(0.24, 0.4, 0.12)
			for x in [-0.24, 0.24]:
				m.beam(Vector3(x, 0.12, 0.3), Vector3(x, tall, 0), 0.07, WOOD)
				m.beam(Vector3(x, 0.12, -0.3), Vector3(x, tall, 0), 0.07, WOOD)
				for z in [-0.34, 0.34]:
					m.wheel(Vector3(x * 1.3, 0.12, z), 0.12)
			m.beam(Vector3(-0.28, tall, 0), Vector3(0.28, tall, 0), 0.07, DARK)
			m.beam(Vector3(0, 0.22, 0.42), Vector3(0, tall * 1.5, -0.24), 0.07, DARK)
			if what == "trebuchet":
				m.box(-0.13, 1.05, -0.36, 0.13, 1.3, -0.12, ROCK)
			else:
				m.drum(Vector3(0, 0.22, 0.4), 0.06, 0.11, 0.08, WOOD, 7)
		"ram":
			frame.call(0.3, 0.44, 0.14)
			for x in [-0.3, 0.3]:
				for z in [-0.36, 0.36]:
					m.beam(Vector3(x, 0.14, z), Vector3(0, 0.9, z), 0.07, WOOD)
					m.wheel(Vector3(x * 1.2, 0.13, z), 0.13)
			m.beam(Vector3(0, 0.9, -0.44), Vector3(0, 0.9, 0.44), 0.07, DARK)
			m.beam(Vector3(0, 0.42, 0.42), Vector3(0, 0.42, -0.5), 0.17, WOOD.darkened(0.15))
			m.beam(Vector3(0, 0.42, -0.42), Vector3(0, 0.42, -0.62), 0.2, IRON)
		"cauldron":
			for x in [-0.36, 0.36]:
				m.beam(Vector3(x, 0, 0.2), Vector3(x, 0.85, 0), 0.07, DARK)
				m.beam(Vector3(x, 0, -0.2), Vector3(x, 0.85, 0), 0.07, DARK)
			m.beam(Vector3(-0.42, 0.85, 0), Vector3(0.42, 0.85, 0), 0.06, DARK)
			m.drum(Vector3(0, 0.36, 0), 0.14, 0.27, 0.16, IRON, 10, false)
			m.drum(Vector3(0, 0.52, 0), 0.27, 0.25, 0.14, IRON.lightened(0.08), 10)
			m.drum(Vector3(0, 0.655, 0), 0.2, 0.2, 0.012, Color(1.0, 0.55, 0.2, 0.3), 10)
		"tower":
			for x in [-0.4, 0.4]:
				for z in [-0.4, 0.4]:
					m.beam(Vector3(x, 0.1, z), Vector3(x * 0.85, 3.0, z * 0.85), 0.09, DARK)
					m.wheel(Vector3(x * 1.12, 0.15, z), 0.15)
			for i in 9:
				var y := 0.3 + i * 0.3
				var g := 0.42 - 0.006 * i
				m.box(-g, y, -g, g, y + 0.27, -g + 0.04, WOOD if i % 2 else WOOD.darkened(0.1))
				for x in [-g, g - 0.04]:
					m.box(x, y, -g, x + 0.04, y + 0.27, g, WOOD.darkened(0.06) if i % 2 else WOOD)
			for y in [1.0, 2.0, 2.95]:
				m.box(-0.38, y, -0.38, 0.38, y + 0.05, 0.38, DARK)
			for i in 9:
				m.box(-0.12, 0.25 + i * 0.3, 0.38, 0.12, 0.29 + i * 0.3, 0.42, WOOD.lightened(0.1))
		"parts":
			for i in 3:
				m.beam(Vector3(-0.4, 0.06 + 0.02 * i, -0.24 + 0.17 * i), Vector3(0.38, 0.07 + 0.02 * i, -0.3 + 0.2 * i), 0.1, WOOD if i % 2 else DARK)
			m.xf = Transform3D(Basis.IDENTITY, Vector3(0.18, 0.0, 0.32))
			m.drum(Vector3.ZERO, 0.15, 0.15, 0.06, DARK, 10)
			m.xf = Transform3D.IDENTITY
