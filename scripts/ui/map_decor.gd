class_name MapDecor
extends RefCounted
## Draws map dressing at any cell size: ground materials (planks, cobbles, flagstones, rugs... and what walls
## are built of), furniture and other props, and place-name labels. Used by the battle map (64 px cells) and
## the map generator's preview (small cells, less detail).

## Props that hang on a wall: the wall is drawn under them. Every other prop on a wall cell is free-standing
## (a forge, a tree, a tent): the floor is drawn under it instead.
const WALL_MOUNTED := ["hearth", "keg", "wallshelf", "oven", "rack", "trophy", "dartboard", "shrine", "banner", "door", "weak_wall", "cracked_wall", "secret_door"]

## Ground codes 20 and up (MapGenerator.G_BIOME + index into MapGenerator.BIOME_THEMES): another terrain's own floor
## and walls, for the changing country of an Adventure map (a snowfield or a swamp beyond a forest map's theme).
## Colours as the battle map's themes: forest, cave, snow, swamp, ruins, badlands, village, stone, beach.
const FLOORS := {
	1: Color("#6b4a2f"), 2: Color("#5d5a58"), 3: Color("#6e5a3e"), 4: Color("#55525a"), 5: Color("#3f5e34"), 6: Color("#7a2630"),
	7: Color("#a08a4a"), 8: Color("#4f5a36"), 9: Color("#c4a96e"), 11: Color("#8c7650"),
	# Seasons and landmarks (world generation 8): snow, lake ice, autumn leaves, spring flowers, mud, ash, lava.
	12: Color("#dfe6ee"), 13: Color("#a9d3ec"), 14: Color("#8a5a2a"), 15: Color("#4d6e3a"), 16: Color("#5a4a34"), 17: Color("#3a3534"), 18: Color("#c8501e"),
	# The realms below (world generation 9): fungus mat, crystal-flecked stone, the Lower Underdark's black basalt.
	19: Color("#3d2f4a"), 29: Color("#33405a"), 30: Color("#1f1d22"),
	# The Feywild (world generation 10): fey meadow, twilight moss.
	31: Color("#4f9a3e"), 32: Color("#3a4f6e"),
	20: Color("#2f4a2c"), 21: Color("#3d3328"), 22: Color("#c9d3dc"), 23: Color("#36442c"), 24: Color("#3a4038"), 25: Color("#6b5640"),
	26: Color("#4a5a36"), 27: Color("#3b3646"), 28: Color("#7a7650"),
}
const WALLS := {
	1: [Color("#3d2a1a"), Color("#5a3f27")], 2: [Color("#38363d"), Color("#67636d")], 3: [Color("#3e2c1a"), Color("#6a4c2c")],
	4: [Color("#2f2d33"), Color("#5b5862")], 5: [Color("#1d2f19"), Color("#33502b")], 8: [Color("#2e3a20"), Color("#5b6b3a")],
	20: [Color("#16241a"), Color("#3f6b3a")], 21: [Color("#15100c"), Color("#5c4a38")], 22: [Color("#56606e"), Color("#8f9aa8")],
	23: [Color("#1a2214"), Color("#4d5e34")], 24: [Color("#1b1e1b"), Color("#6a706a")], 25: [Color("#2e2218"), Color("#8f7556")],
	26: [Color("#1f2a17"), Color("#3f5a30")], 27: [Color("#17141d"), Color("#5a5168")], 9: [Color("#6e5a3a"), Color("#b39a68")],
	28: [Color("#3a3826"), Color("#8a8460")], 12: [Color("#8d98a6"), Color("#e6edf4")], 17: [Color("#151213"), Color("#4a4240")],
	19: [Color("#1e1626"), Color("#4a3a5c")], 29: [Color("#161c2a"), Color("#4f6a90")], 30: [Color("#0c0b0e"), Color("#35323a")],
	31: [Color("#1d3a1a"), Color("#5c9a48")], 32: [Color("#141c2c"), Color("#4a5a86")],
}
## Water drawn over ground code 10 (MapGenerator.G_DEEP) is deep: the open sea, the middle of a lake.
const DEEP_WATER := Color(0.07, 0.19, 0.33)
const WOOD := Color("#7a5534")
const WOOD_DARK := Color("#4a321f")
const STONE := Color("#8a8690")
const STONE_DARK := Color("#55525a")

## Cells covered by props, so terrain doodles (rubble dots) aren't drawn under furniture: Vector2i -> prop.
static func covered(props: Array) -> Dictionary:
	var out := {}
	for p in props:
		for dx in int(p.get("w", 1)):
			for dy in int(p.get("h", 1)):
				out[Vector2i(int(p.x) + dx, int(p.y) + dy)] = p
	return out

## Whether wall cell `c` should look like floor (a free-standing prop stands on it).
static func free_standing(cov: Dictionary, c: Vector2i) -> bool:
	return cov.has(c) and not str(cov[c].k) in WALL_MOUNTED

# ---------------------------------------------------------------- ground

static func draw_floor(ci: CanvasItem, r: Rect2, code: int, x: int, y: int, detail: bool, a := 1.0) -> void:
	var base: Color = FLOORS.get(code, Color("#3b3646"))
	# Another terrain's floor: checkered like the theme floors.
	if code >= 20 and (x + y) % 2 == 1:
		base = base.darkened(0.04)
	var n := float(((x * 73856093) ^ (y * 19349663)) & 0xffff) / 65536.0
	ci.draw_rect(r, Color(base.lightened(n * 0.05), a))
	if not detail:
		return
	var s := r.size.x
	var o := r.position
	match code:
		1:  # planks running across, staggered seams
			var dk := Color(base.darkened(0.35), a)
			for i in range(1, 3):
				ci.draw_line(o + Vector2(0, s * i / 3.0), o + Vector2(s, s * i / 3.0), dk, maxf(1.0, s / 40.0))
			for i in 3:
				var sx := fposmod((x * 0.37 + i * 0.41 + y * 0.13) * s, s)
				ci.draw_line(o + Vector2(sx, s * i / 3.0), o + Vector2(sx, s * (i + 1) / 3.0), dk, maxf(1.0, s / 50.0))
		2:  # cobbles
			var st := Color(base.lightened(0.15), a)
			var dk := Color(base.darkened(0.3), a)
			for i in 4:
				var cx := (0.27 + (i % 2) * 0.48 + fposmod(n * (i + 1) * 3.1, 0.1)) * s
				var cy := (0.27 + (i / 2) * 0.48) * s
				ci.draw_circle(o + Vector2(cx, cy), s * 0.2, dk)
				ci.draw_circle(o + Vector2(cx, cy) - Vector2(1, 1), s * 0.17, st)
		3:  # dirt
			var dk := Color(base.darkened(0.2), a)
			for i in 4:
				ci.draw_circle(o + Vector2(fposmod(n * 97.0 * (i + 1), 1.0), fposmod(n * 61.0 * (i + 2), 1.0)) * s, s * 0.04, dk)
		12:  # snow: soft drifts and a sparkle
			var lt := Color("#ffffff", a * 0.7)
			ci.draw_circle(o + Vector2(fposmod(n * 41.0, 0.6) + 0.2, fposmod(n * 23.0, 0.6) + 0.2) * s, s * 0.16, Color(base.lightened(0.08), a))
			ci.draw_circle(o + Vector2(fposmod(n * 67.0, 0.8) + 0.1, fposmod(n * 31.0, 0.8) + 0.1) * s, s * 0.03, lt)
		13:  # ice: pale sheen and a crack line
			ci.draw_line(o + Vector2(0.1, 0.25 + fposmod(n * 7.0, 0.5)) * s, o + Vector2(0.9, 0.2 + fposmod(n * 11.0, 0.6)) * s, Color("#ffffff", a * 0.55), maxf(1.0, s / 40.0))
			ci.draw_rect(Rect2(o + Vector2(0.15, 0.6) * s, Vector2(0.3, 0.08) * s), Color("#e8f6ff", a * 0.4))
		14:  # fallen leaves: red, orange and gold
			for i in 5:
				var lc: Color = [Color("#c0532a"), Color("#d9922e"), Color("#a8331f"), Color("#e0b040"), Color("#7a4a22")][i]
				ci.draw_circle(o + Vector2(fposmod(n * 37.0 * (i + 1), 0.8) + 0.1, fposmod(n * 59.0 * (i + 2), 0.8) + 0.1) * s, s * 0.07, Color(lc, a))
		15:  # spring flowers on the grass
			for i in 4:
				var fc: Color = [Color("#f2e14a"), Color("#ffffff"), Color("#e07ad0"), Color("#8ab4ff")][i]
				ci.draw_circle(o + Vector2(fposmod(n * 43.0 * (i + 1), 0.8) + 0.1, fposmod(n * 71.0 * (i + 2), 0.8) + 0.1) * s, s * 0.05, Color(fc, a))
		16:  # mud: a wet sheen
			ci.draw_circle(o + Vector2(0.5, 0.55) * s, s * 0.28, Color(base.darkened(0.25), a))
			ci.draw_arc(o + Vector2(0.45, 0.5) * s, s * 0.14, PI, TAU, 6, Color("#9ab0b8", a * 0.5), maxf(1.0, s / 45.0))
		19:  # fungus mat: soft pale spots and a faint glow
			for i in 4:
				ci.draw_circle(o + Vector2(fposmod(n * 31.0 * (i + 1), 0.8) + 0.1, fposmod(n * 47.0 * (i + 2), 0.8) + 0.1) * s, s * 0.06, Color("#8a6ab0", a * 0.6))
			ci.draw_circle(o + Vector2(fposmod(n * 13.0, 0.6) + 0.2, fposmod(n * 17.0, 0.6) + 0.2) * s, s * 0.03, Color("#b8f0d0", a * 0.7))
		29:  # crystal-flecked stone: a glint or two
			ci.draw_line(o + Vector2(0.2 + fposmod(n * 9.0, 0.5), 0.3) * s, o + Vector2(0.3 + fposmod(n * 9.0, 0.5), 0.15) * s, Color("#a8d8ff", a * 0.8), maxf(1.0, s / 36.0))
			ci.draw_circle(o + Vector2(fposmod(n * 23.0, 0.7) + 0.15, fposmod(n * 29.0, 0.6) + 0.3) * s, s * 0.035, Color("#d8f0ff", a * 0.8))
		31:  # fey meadow: bright flowers in the grass
			for i in 3:
				var fc: Color = [Color("#ff9ad8"), Color("#fff27a"), Color("#a8e0ff")][i]
				ci.draw_circle(o + Vector2(fposmod(n * 41.0 * (i + 1), 0.8) + 0.1, fposmod(n * 67.0 * (i + 2), 0.8) + 0.1) * s, s * 0.045, Color(fc, a))
		32:  # twilight moss: a faint glint of dew
			ci.draw_circle(o + Vector2(fposmod(n * 19.0, 0.7) + 0.15, fposmod(n * 23.0, 0.7) + 0.15) * s, s * 0.035, Color("#c8d8ff", a * 0.8))
		30:  # basalt: dark cracks
			ci.draw_line(o + Vector2(0.1, 0.2 + fposmod(n * 7.0, 0.6)) * s, o + Vector2(0.9, 0.3 + fposmod(n * 5.0, 0.5)) * s, Color("#0a090c", a), maxf(1.0, s / 40.0))
		17:  # ash and cinders
			for i in 5:
				ci.draw_circle(o + Vector2(fposmod(n * 29.0 * (i + 1), 0.8) + 0.1, fposmod(n * 53.0 * (i + 2), 0.8) + 0.1) * s, s * 0.035, Color("#6e2a18", a) if i == 0 else Color(base.lightened(0.15), a))
		18:  # lava: bright cracks in a dark crust
			ci.draw_rect(r, Color("#7a1e0a", a))
			ci.draw_line(o + Vector2(0.1, 0.3 + fposmod(n * 5.0, 0.4)) * s, o + Vector2(0.9, 0.5) * s, Color("#ffb030", a), maxf(2.0, s / 18.0))
			ci.draw_circle(o + Vector2(fposmod(n * 19.0, 0.6) + 0.2, 0.7) * s, s * 0.1, Color("#ff7a1a", a))
		11:  # a road's packed earth: pebbles and a lighter worn patch
			ci.draw_circle(o + Vector2(0.5, 0.5) * s, s * 0.32, Color(base.lightened(0.07), a))
			var dk := Color(base.darkened(0.25), a)
			for i in 5:
				ci.draw_circle(o + Vector2(fposmod(n * 83.0 * (i + 1), 1.0), fposmod(n * 47.0 * (i + 3), 1.0)) * s, s * 0.035, dk)
		4:  # big flagstones
			var dk := Color(base.darkened(0.3), a)
			var off := 0.5 if y % 2 == 0 else 0.0
			ci.draw_line(o + Vector2(0, s * 0.5), o + Vector2(s, s * 0.5), dk, maxf(1.0, s / 45.0))
			ci.draw_line(o + Vector2(s * off, 0), o + Vector2(s * off, s * 0.5), dk, maxf(1.0, s / 45.0))
			ci.draw_line(o + Vector2(s * fposmod(off + 0.5, 1.0), s * 0.5), o + Vector2(s * fposmod(off + 0.5, 1.0), s), dk, maxf(1.0, s / 45.0))
		5:  # grass tufts
			var lt := Color(base.lightened(0.18), a)
			for i in 3:
				var p := o + Vector2(fposmod(n * 53.0 * (i + 1), 0.8) + 0.1, fposmod(n * 37.0 * (i + 3), 0.8) + 0.15) * s
				ci.draw_line(p, p + Vector2(-s * 0.05, -s * 0.1), lt, maxf(1.0, s / 40.0))
				ci.draw_line(p, p + Vector2(s * 0.05, -s * 0.1), lt, maxf(1.0, s / 40.0))
		6:  # rug: a woven pattern
			ci.draw_rect(r.grow(-s * 0.08), Color("#c9a14a", a * 0.55), false, maxf(1.0, s / 32.0))
			ci.draw_circle(r.get_center(), s * 0.12, Color("#c9a14a", a * 0.45))
		7:  # straw
			var dk := Color(base.darkened(0.25), a)
			for i in 5:
				var p := o + Vector2(fposmod(n * 41.0 * (i + 1), 0.8) + 0.1, fposmod(n * 29.0 * (i + 2), 0.8) + 0.1) * s
				ci.draw_line(p, p + Vector2(s * 0.18, s * 0.05 * (1 if i % 2 == 0 else -1)), dk, maxf(1.0, s / 50.0))
		9:  # sand: wind ripples and a shell or two
			var dk := Color(base.darkened(0.12), a)
			for i in 2:
				var yy := s * (0.3 + i * 0.4 + fposmod(n * 7.0, 0.1))
				ci.draw_arc(o + Vector2(s * 0.5, yy + s * 0.6), s * 0.62, -PI * 0.68, -PI * 0.32, 8, dk, maxf(1.0, s / 48.0))
			if n > 0.85:
				ci.draw_circle(o + Vector2(fposmod(n * 31.0, 0.7) + 0.15, fposmod(n * 17.0, 0.7) + 0.15) * s, s * 0.05, Color("#efe4d0", a))
		8:  # woven leaf-wood: curved boards
			var lt := Color(base.lightened(0.12), a)
			for i in 2:
				var cy := s * (0.3 + i * 0.4)
				ci.draw_arc(o + Vector2(s * 0.5, cy + s * 0.5), s * 0.55, -PI * 0.75, -PI * 0.25, 8, lt, maxf(1.0, s / 40.0))

static func draw_wall(ci: CanvasItem, r: Rect2, code: int, x: int, y: int, detail: bool, a := 1.0) -> void:
	var cols: Array = WALLS.get(code, WALLS[2])
	var dark: Color = cols[0]
	var top: Color = cols[1]
	var s := r.size.x
	var o := r.position
	ci.draw_rect(r, Color(dark, a))
	if not detail:
		ci.draw_rect(r.grow(-s * 0.12), Color(top, a))
		return
	var inset := Rect2(o + Vector2(3, 3) * s / 64.0, r.size - Vector2(6, 12) * s / 64.0)
	ci.draw_rect(inset, Color(top, a))
	var line := Color(dark.darkened(0.2), a)
	var lw := maxf(1.0, s / 40.0)
	match code:
		1:  # timber frame: beams and a diagonal brace
			ci.draw_rect(Rect2(inset.position, Vector2(inset.size.x, inset.size.y * 0.18)), Color(top.darkened(0.3), a))
			ci.draw_line(inset.position + Vector2(0, inset.size.y), inset.position + Vector2(inset.size.x, inset.size.y * 0.18), line, lw * 1.5)
		2:  # bricks
			for i in range(1, 4):
				ci.draw_line(inset.position + Vector2(0, inset.size.y * i / 4.0), inset.position + Vector2(inset.size.x, inset.size.y * i / 4.0), line, lw)
			for i in 4:
				var bx := inset.size.x * (0.5 if i % 2 == 0 else 0.25)
				ci.draw_line(inset.position + Vector2(bx, inset.size.y * i / 4.0), inset.position + Vector2(bx, inset.size.y * (i + 1) / 4.0), line, lw)
				if i % 2 == 1:
					ci.draw_line(inset.position + Vector2(inset.size.x * 0.75, inset.size.y * i / 4.0), inset.position + Vector2(inset.size.x * 0.75, inset.size.y * (i + 1) / 4.0), line, lw)
		3:  # palisade: upright logs with points
			for i in 3:
				var lx := inset.position.x + inset.size.x * (i + 0.5) / 3.0
				ci.draw_line(Vector2(lx - inset.size.x / 6.0, inset.position.y + s * 0.1), Vector2(lx - inset.size.x / 6.0, inset.end.y), line, lw)
				ci.draw_colored_polygon(PackedVector2Array([Vector2(lx - inset.size.x / 6.0, inset.position.y + s * 0.1), Vector2(lx, inset.position.y - s * 0.02), Vector2(lx + inset.size.x / 6.0, inset.position.y + s * 0.1)]), Color(top.lightened(0.15), a))
		4:  # dressed stone blocks
			ci.draw_line(inset.position + Vector2(0, inset.size.y * 0.5), inset.position + Vector2(inset.size.x, inset.size.y * 0.5), line, lw)
			var off := 0.33 if (x + y) % 2 == 0 else 0.66
			ci.draw_line(inset.position + Vector2(inset.size.x * off, 0), inset.position + Vector2(inset.size.x * off, inset.size.y * 0.5), line, lw)
			ci.draw_line(inset.position + Vector2(inset.size.x * (1.0 - off), inset.size.y * 0.5), inset.position + Vector2(inset.size.x * (1.0 - off), inset.size.y), line, lw)
		5:  # hedge
			for i in 4:
				ci.draw_circle(inset.position + Vector2(inset.size.x * (0.25 + (i % 2) * 0.5), inset.size.y * (0.3 + (i / 2) * 0.45)), s * 0.17, Color(top.lightened(0.08 * (i % 2)), a))
		8:  # living wood: bark grain
			for i in 3:
				var lx := inset.position.x + inset.size.x * (0.2 + i * 0.3)
				ci.draw_line(Vector2(lx, inset.position.y), Vector2(lx + s * 0.05 * sin(x + i), inset.end.y), Color(top.darkened(0.3), a), lw)
	ci.draw_rect(Rect2(o + Vector2(3, s - 9 * s / 64.0), Vector2(s - 6 * s / 64.0, 6 * s / 64.0)), Color(dark.darkened(0.3), a))

# ---------------------------------------------------------------- props

static func draw_props(ci: CanvasItem, props: Array, off: Vector2, cs: float, shown: Callable = Callable()) -> void:
	# Shadows first, so no prop's shadow falls over its neighbour (polish chat 5; only at a readable size).
	if cs >= 20.0:
		for p in props:
			if shown.is_valid() and not shown.call(Vector2i(int(p.x), int(p.y))):
				continue
			draw_shadow(ci, p, off, cs)
	for p in props:
		if shown.is_valid() and not shown.call(Vector2i(int(p.x), int(p.y))):
			continue
		draw_prop(ci, p, off, cs)

## Props that stand up off the ground, with how tall they look (a cell is 1): a soft shadow falls south-east of them.
const SHADOW_HEIGHT := {"tree": 1.0, "palm": 0.9, "giant_mushroom": 0.8, "statue": 0.7, "pillar": 0.7, "stalagmite": 0.6,
	"tent": 0.6, "well": 0.4, "fountain": 0.35, "stall": 0.5, "cart": 0.4, "veh_cart": 0.4, "veh_wagon": 0.5, "veh_carriage": 0.55, "veh_chariot": 0.35, "veh_sled": 0.25, "force_disk": 0.3, "annihilation": 0.3, "barrel": 0.35, "bigbarrel": 0.45, "crate": 0.35,
	"keg": 0.3, "table_round": 0.3, "table_long": 0.3, "worktable": 0.3, "bench": 0.2, "chair": 0.25, "armchair": 0.3,
	"bar": 0.35, "counter": 0.35, "shelf": 0.45, "bed": 0.25, "anvil": 0.25, "altar": 0.35, "pew": 0.25, "bush": 0.4,
	"crystal": 0.5, "sarcophagus": 0.3, "urn": 0.3, "hay": 0.35, "trough": 0.2, "cauldron": 0.3, "signpost": 0.6,
	"waymark": 0.5, "dummy": 0.5, "chest": 0.25, "chest_open": 0.25, "timber_pile": 0.3, "ore_vein": 0.3, "board": 0.5,
	"brazier": 0.35, "lamp": 0.6, "lamp_out": 0.6, "camp_forge": 0.3, "forge": 0.4, "gatepost": 0.6, "moon_gate": 0.8,
	"unicorn": 0.5, "rubble": 0.15, "stump": 0.15, "stone": 0.2, "hoard": 0.2, "glowcap": 0.3, "mushroom": 0.2, "plant": 0.3}

static func draw_shadow(ci: CanvasItem, p: Dictionary, off: Vector2, cs: float) -> void:
	var ht: float = SHADOW_HEIGHT.get(str(p.get("k", "")), 0.0)
	if ht <= 0.0:
		return
	var pw := int(p.get("w", 1))
	var ph := int(p.get("h", 1))
	var r := Rect2(off + Vector2(int(p.x), int(p.y)) * cs, Vector2(pw, ph) * cs)
	var c := r.get_center() + Vector2(cs * 0.12, cs * 0.16) * ht
	var rx := r.size.x * 0.42
	var ry := r.size.y * 0.3
	ci.draw_set_transform(c, 0.0, Vector2(1.0, ry / rx))
	ci.draw_circle(Vector2.ZERO, rx * 1.05, Color(0, 0, 0, 0.12))
	ci.draw_circle(Vector2.ZERO, rx * 0.85, Color(0, 0, 0, 0.16))
	ci.draw_set_transform(Vector2.ZERO)

## A door object (MapObjects "doors"): a slab across the doorway when closed, swung against the frame when open.
## Secret doors nobody has found are only drawn on the DM's screen: a dashed outline over the wall.
static func _draw_door(ci: CanvasItem, p: Dictionary, r: Rect2, s: float, lw: float) -> void:
	var vert: bool = p.get("vert", false)
	var c := r.get_center()
	var wood := Color("#7a7e86") if p.get("iron", false) else Color("#7a4f2a")
	var dark := Color("#2b2d33") if p.get("iron", false) else Color("#2e1d0f")
	if str(p.k) == "secret_door":
		var col := Color(0.78, 0.6, 1.0, 0.9)
		var g := r.grow(-s * 0.1)
		var corners := [g.position, Vector2(g.end.x, g.position.y), g.end, Vector2(g.position.x, g.end.y), g.position]
		for i in 4:
			var a: Vector2 = corners[i]
			var b: Vector2 = corners[i + 1]
			for k in 4:
				ci.draw_line(a.lerp(b, k / 4.0), a.lerp(b, k / 4.0 + 0.14), col, lw * 2.0)
		ci.draw_string(ThemeDB.fallback_font, c + Vector2(-s * 0.09, s * 0.12), "S", HORIZONTAL_ALIGNMENT_LEFT, -1, int(s * 0.34), col)
		return
	# Door posts at both ends of the doorway.
	var post := s * 0.12
	var posts := [Rect2(r.position, Vector2(post, s)), Rect2(Vector2(r.end.x - post, r.position.y), Vector2(post, s))] if not vert \
		else [Rect2(r.position, Vector2(s, post)), Rect2(Vector2(r.position.x, r.end.y - post), Vector2(s, post))]
	if p.has("swing"):
		# Part way through swinging (MapView): the leaf turns about its hinge on the left (or top) post.
		var sw := float(p.swing)
		var ang := sw * PI * 0.5
		var hinge2 := Vector2(r.position.x + post, c.y) if not vert else Vector2(c.x, r.position.y + post)
		var d := Vector2(cos(ang), sin(ang)) if not vert else Vector2(sin(ang), cos(ang))
		var nrm := Vector2(-d.y, d.x)
		var ln := lerpf(s - post * 2.0, s * 0.46, sw)
		var th := lerpf(s * 0.3, s * 0.12, sw)
		var quad := PackedVector2Array([hinge2 - nrm * th * 0.5, hinge2 + d * ln - nrm * th * 0.5, hinge2 + d * ln + nrm * th * 0.5, hinge2 + nrm * th * 0.5])
		var shq := PackedVector2Array()
		for v in quad:
			shq.append(v + Vector2(s * 0.03, s * 0.03))
		ci.draw_colored_polygon(shq, Color(0, 0, 0, 0.3))
		ci.draw_colored_polygon(quad, wood)
		quad.append(quad[0])
		ci.draw_polyline(quad, dark, lw * 1.5)
	elif str(p.k) == "door_obj":
		var slab := Rect2(Vector2(r.position.x, c.y - s * 0.15), Vector2(s, s * 0.3)) if not vert else Rect2(Vector2(c.x - s * 0.15, r.position.y), Vector2(s * 0.3, s))
		ci.draw_rect(Rect2(slab.position + Vector2(s * 0.03, s * 0.03), slab.size), Color(0, 0, 0, 0.35))
		ci.draw_rect(slab, wood)
		ci.draw_rect(slab, dark, false, lw * 1.5)
		if p.get("window", false):
			# Armory chat 27: shutters with a pane of light between them.
			ci.draw_rect(slab.grow(-s * 0.06), Color(0.62, 0.78, 0.92, 0.85))
		# Planks (or rivets on an iron door).
		for i in range(1, 4):
			var f := i / 4.0
			if p.get("iron", false):
				ci.draw_circle(slab.position + (Vector2(slab.size.x * f, slab.size.y * 0.5) if not vert else Vector2(slab.size.x * 0.5, slab.size.y * f)), s * 0.025, dark)
			elif not vert:
				ci.draw_line(Vector2(slab.position.x + slab.size.x * f, slab.position.y), Vector2(slab.position.x + slab.size.x * f, slab.end.y), dark, lw)
			else:
				ci.draw_line(Vector2(slab.position.x, slab.position.y + slab.size.y * f), Vector2(slab.end.x, slab.position.y + slab.size.y * f), dark, lw)
		if p.get("locked", false):
			# A padlock on the door.
			ci.draw_arc(c + Vector2(0, -s * 0.05), s * 0.07, PI, TAU, 12, Color("#e8c25a"), lw * 1.5)
			ci.draw_rect(Rect2(c + Vector2(-s * 0.09, -s * 0.04), Vector2(s * 0.18, s * 0.14)), Color("#e8c25a"))
			ci.draw_circle(c + Vector2(0, s * 0.02), s * 0.025, dark)
		else:
			ci.draw_circle(c + (Vector2(s * 0.3, 0) if not vert else Vector2(0, s * 0.3)), s * 0.035, Color("#c9a14a"))
	else:
		# Open: swung back against the left (or top) post, with a faint arc for its swing.
		var hinge := Vector2(r.position.x + post, c.y) if not vert else Vector2(c.x, r.position.y + post)
		var leaf := Rect2(hinge, Vector2(s * 0.12, s * 0.46)) if not vert else Rect2(hinge, Vector2(s * 0.46, s * 0.12))
		ci.draw_arc(hinge, s * 0.7, 0.0 if not vert else -PI * 0.5, PI * 0.5 if not vert else 0.0, 12, Color(1, 1, 1, 0.18), lw)
		ci.draw_rect(leaf, wood)
		ci.draw_rect(leaf, dark, false, lw)
	for q in posts:
		ci.draw_rect(q, Color("#3a3640"))

## A trap: a pressure plate with a warning mark once it is found (the DM also sees hidden ones, dashed),
## crossed out once it has gone off or been disarmed.
static func _draw_trap(ci: CanvasItem, p: Dictionary, r: Rect2, s: float, lw: float) -> void:
	var c := r.get_center()
	var g := r.grow(-s * 0.16)
	if str(p.k) == "trap_off":
		ci.draw_rect(g, Color(0.4, 0.38, 0.42, 0.5), false, lw * 1.5)
		ci.draw_line(g.position, g.end, Color(0.55, 0.52, 0.58, 0.8), lw * 2)
		ci.draw_line(Vector2(g.end.x, g.position.y), Vector2(g.position.x, g.end.y), Color(0.55, 0.52, 0.58, 0.8), lw * 2)
		return
	var col := Color("#ff6b5b")
	if p.get("hidden", false):
		col.a = 0.75
		var corners := [g.position, Vector2(g.end.x, g.position.y), g.end, Vector2(g.position.x, g.end.y), g.position]
		for i in 4:
			for k in 4:
				ci.draw_line(corners[i].lerp(corners[i + 1], k / 4.0), corners[i].lerp(corners[i + 1], k / 4.0 + 0.14), col, lw * 2.0)
	else:
		ci.draw_rect(g, Color(0.35, 0.08, 0.06, 0.45))
		ci.draw_rect(g, col, false, lw * 2.0)
	# A warning triangle with "!".
	var tri := PackedVector2Array([c + Vector2(0, -s * 0.22), c + Vector2(s * 0.22, s * 0.17), c + Vector2(-s * 0.22, s * 0.17)])
	ci.draw_colored_polygon(tri, Color(col, 0.85 if not p.get("hidden", false) else 0.4))
	ci.draw_string(ThemeDB.fallback_font, c + Vector2(-s * 0.04, s * 0.14), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, int(s * 0.3), Color("#1a0d0b"))

static func draw_prop(ci: CanvasItem, p: Dictionary, off: Vector2, cs: float) -> void:
	var pw := int(p.get("w", 1))
	var ph := int(p.get("h", 1))
	var r := Rect2(off + Vector2(int(p.x), int(p.y)) * cs, Vector2(pw, ph) * cs)
	var c := r.get_center()
	var s := cs
	var lw := maxf(1.0, s / 32.0)
	var detail := s >= 20.0
	match str(p.k):
		"door_obj", "door_open", "secret_door":
			_draw_door(ci, p, r, s, lw)
		"trap", "trap_off":
			_draw_trap(ci, p, r, s, lw)
		"door":
			ci.draw_rect(r.grow(-s * 0.14), Color("#6b4423"))
			ci.draw_rect(r.grow(-s * 0.14), Color("#2e1d0f"), false, lw)
			if detail:
				ci.draw_circle(c + Vector2(s * 0.18, 0), s * 0.05, Color("#c9a14a"))
		"table_round":
			ci.draw_circle(c + Vector2(s * 0.03, s * 0.04), s * 0.34, Color(0, 0, 0, 0.3))
			ci.draw_circle(c, s * 0.33, WOOD_DARK)
			ci.draw_circle(c, s * 0.28, WOOD)
			if detail:
				ci.draw_circle(c + Vector2(-s * 0.1, -s * 0.06), s * 0.06, Color("#d9c9a0"))
				ci.draw_circle(c + Vector2(s * 0.09, s * 0.08), s * 0.05, Color("#b08a4a"))
		"table_long", "worktable":
			var tb := r.grow(-s * 0.16)
			ci.draw_rect(Rect2(tb.position + Vector2(s * 0.04, s * 0.05), tb.size), Color(0, 0, 0, 0.3))
			ci.draw_rect(tb, WOOD_DARK)
			ci.draw_rect(tb.grow(-s * 0.04), WOOD)
			if detail:
				var horiz := pw >= ph
				var n := maxi(pw, ph)
				for i in n:
					var q := Vector2(r.position.x + (i + 0.5) * s, c.y) if horiz else Vector2(c.x, r.position.y + (i + 0.5) * s)
					ci.draw_circle(q, s * 0.06, Color("#d9c9a0") if i % 2 == 0 else Color("#8c5a3a"))
		"chair", "bench":
			var k := 0.26 if str(p.k) == "chair" else 0.2
			ci.draw_rect(r.grow(-s * k), WOOD_DARK)
			if detail:
				ci.draw_rect(r.grow(-s * (k + 0.06)), WOOD.darkened(0.1))
		"armchair":
			ci.draw_rect(r.grow(-s * 0.18), Color("#5a2028"))
			ci.draw_rect(r.grow(-s * 0.28), Color("#8a3440"))
		"bar", "counter":
			ci.draw_rect(r.grow(-s * 0.06), Color("#3a2414"))
			ci.draw_rect(r.grow(-s * 0.12), Color("#6e4526"))
			if detail:
				ci.draw_line(r.position + Vector2(s * 0.12, s * 0.3), r.position + Vector2(s * 0.88, s * 0.3), Color("#9a6a3c"), lw)
		"keg", "barrel":
			ci.draw_circle(c, s * 0.3, Color("#4a2e18"))
			ci.draw_circle(c, s * 0.25, Color("#7a5030"))
			ci.draw_arc(c, s * 0.25, 0, TAU, 16, Color("#2a1a0e"), lw)
			if detail:
				ci.draw_arc(c, s * 0.15, 0, TAU, 12, Color("#2a1a0e"), lw)
		"bigbarrel":
			ci.draw_circle(c, s * 0.85, Color("#4a2e18"))
			ci.draw_circle(c, s * 0.75, Color("#7a5030"))
			for i in 3:
				ci.draw_arc(c, s * (0.25 + i * 0.22), 0, TAU, 24, Color("#2a1a0e"), lw)
		"crate":
			var q := r.grow(-s * 0.18)
			ci.draw_rect(q, Color("#8a6a3e"))
			ci.draw_rect(q, Color("#4a3418"), false, lw)
			if detail:
				ci.draw_line(q.position, q.end, Color("#4a3418"), lw)
				ci.draw_line(Vector2(q.end.x, q.position.y), Vector2(q.position.x, q.end.y), Color("#4a3418"), lw)
		"shelf", "wallshelf":
			var q := r.grow(-s * 0.1)
			ci.draw_rect(q, Color("#4a321f"))
			if detail:
				var cols := [Color("#a33"), Color("#36a"), Color("#c9a14a"), Color("#4a8")]
				for i in 4:
					ci.draw_rect(Rect2(q.position + Vector2(q.size.x * (0.08 + i * 0.23), q.size.y * 0.2), Vector2(q.size.x * 0.16, q.size.y * 0.6)), cols[(i + int(p.x) + int(p.y)) % 4])
		"rack":
			ci.draw_rect(r.grow(-s * 0.15), Color("#4a321f"))
			if detail:
				for i in 3:
					var lx := r.position.x + s * (0.3 + i * 0.2)
					ci.draw_line(Vector2(lx, r.position.y + s * 0.2), Vector2(lx, r.end.y - s * 0.2), Color("#b8b8c0"), lw * 1.5)
		"bed":
			var q := r.grow(-s * 0.1)
			ci.draw_rect(q, Color("#4a321f"))
			ci.draw_rect(q.grow(-s * 0.05), Color("#6a5a8a") if (int(p.x) + int(p.y)) % 2 == 0 else Color("#7a3a3a"))
			var pil := Rect2(q.position + Vector2(s * 0.08, s * 0.08), Vector2(q.size.x - s * 0.16, s * 0.25)) if ph >= pw else Rect2(q.position + Vector2(s * 0.08, s * 0.08), Vector2(s * 0.25, q.size.y - s * 0.16))
			ci.draw_rect(pil, Color("#e8e0d0"))
		"hearth", "oven", "forge":
			var q := r.grow(-s * 0.08)
			ci.draw_rect(q, Color("#3a3438"))
			ci.draw_rect(q.grow(-s * 0.1), Color("#1a1214"))
			var fc := q.get_center() + Vector2(0, s * 0.06)
			ci.draw_circle(fc, s * 0.2 * (1.4 if str(p.k) == "forge" else 1.0), Color("#c0401a"))
			ci.draw_circle(fc, s * 0.12 * (1.4 if str(p.k) == "forge" else 1.0), Color("#ffb040"))
			ci.draw_circle(fc, s * 0.05, Color("#fff0a0"))
		"anvil":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.32, -0.12) * s, c + Vector2(0.32, -0.12) * s, c + Vector2(0.18, 0.04) * s, c + Vector2(0.14, 0.2) * s, c + Vector2(-0.14, 0.2) * s, c + Vector2(-0.18, 0.04) * s]), Color("#2a2a30"))
			ci.draw_line(c + Vector2(-0.3, -0.11) * s, c + Vector2(0.3, -0.11) * s, Color("#8a8a96"), lw)
		"camp_forge":
			# A ring of stones round glowing coals, an anvil and a heap of bar iron.
			var fc := c + Vector2(-0.18, -0.16) * s
			ci.draw_circle(fc, s * 0.22, STONE_DARK)
			ci.draw_circle(fc, s * 0.15, Color("#c0401a"))
			ci.draw_circle(fc, s * 0.08, Color("#ffb040"))
			var ac := c + Vector2(0.12, 0.2) * s
			ci.draw_colored_polygon(PackedVector2Array([ac + Vector2(-0.24, -0.08) * s, ac + Vector2(0.24, -0.08) * s, ac + Vector2(0.13, 0.03) * s, ac + Vector2(0.1, 0.14) * s, ac + Vector2(-0.1, 0.14) * s, ac + Vector2(-0.13, 0.03) * s]), Color("#2a2a30"))
			ci.draw_line(ac + Vector2(-0.22, -0.07) * s, ac + Vector2(0.22, -0.07) * s, Color("#8a8a96"), lw)
			for i in 3:
				ci.draw_rect(Rect2(c + Vector2(0.14, -0.36 + i * 0.07) * s, Vector2(0.24, 0.05) * s), Color("#6a6a74"))
		"hide_rack":
			# Two poles and a crossbar with stretched hides.
			ci.draw_line(c + Vector2(-0.34, -0.3) * s, c + Vector2(-0.34, 0.34) * s, WOOD_DARK, lw * 2)
			ci.draw_line(c + Vector2(0.34, -0.3) * s, c + Vector2(0.34, 0.34) * s, WOOD_DARK, lw * 2)
			ci.draw_line(c + Vector2(-0.38, -0.26) * s, c + Vector2(0.38, -0.26) * s, WOOD_DARK, lw * 2)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.28, -0.22) * s, c + Vector2(-0.02, -0.22) * s, c + Vector2(0.0, 0.08) * s, c + Vector2(-0.14, 0.26) * s, c + Vector2(-0.3, 0.06) * s]), Color("#a07850"))
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0.04, -0.22) * s, c + Vector2(0.28, -0.22) * s, c + Vector2(0.3, 0.12) * s, c + Vector2(0.16, 0.22) * s, c + Vector2(0.02, 0.04) * s]), Color("#7a5a3a"))
		"ore_vein":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.36, 0.3) * s, c + Vector2(-0.4, -0.06) * s, c + Vector2(-0.16, -0.38) * s, c + Vector2(0.22, -0.34) * s, c + Vector2(0.4, 0.0) * s, c + Vector2(0.28, 0.34) * s]), STONE_DARK)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.28, 0.2) * s, c + Vector2(-0.3, -0.04) * s, c + Vector2(-0.12, -0.28) * s, c + Vector2(0.16, -0.24) * s, c + Vector2(0.3, 0.02) * s, c + Vector2(0.2, 0.24) * s]), STONE)
			for v in [Vector2(-0.14, -0.08), Vector2(0.06, 0.06), Vector2(0.16, -0.14), Vector2(-0.04, 0.16)]:
				ci.draw_circle(c + v * s, s * 0.05, Color("#b0502a"))
				ci.draw_circle(c + v * s, s * 0.022, Color("#e8a070"))
		"timber_pile":
			for i in 3:
				var y := (i - 1) * 0.2
				ci.draw_rect(Rect2(c + Vector2(-0.38, y - 0.08) * s, Vector2(0.76, 0.16) * s), Color("#5a3e24"))
				ci.draw_rect(Rect2(c + Vector2(-0.36, y - 0.06) * s, Vector2(0.72, 0.12) * s), WOOD)
				ci.draw_circle(c + Vector2(0.36, y) * s, s * 0.07, Color("#c8a070"))
				ci.draw_arc(c + Vector2(0.36, y) * s, s * 0.04, 0, TAU, 8, Color("#8a6a3e"), lw * 0.6)
		"herb_patch":
			for i in 6:
				var ang := TAU * i / 6.0 + 0.3
				var q := c + Vector2(cos(ang), sin(ang)) * s * 0.2
				ci.draw_circle(q, s * 0.11, Color("#3f7a3a"))
				ci.draw_circle(q, s * 0.05, Color("#7ac06a"))
			ci.draw_circle(c, s * 0.06, Color("#e8d070"))
			ci.draw_circle(c + Vector2(0.18, -0.2) * s, s * 0.04, Color("#c070c0"))
		"clay_bank":
			ci.draw_circle(c, s * 0.34, Color("#6a6258"))
			ci.draw_circle(c + Vector2(-0.04, -0.03) * s, s * 0.26, Color("#9a9286"))
			if detail:
				ci.draw_arc(c, s * 0.16, 0.4, 2.6, 8, Color("#5a5248"), lw)
		"altar":
			ci.draw_rect(r.grow(-s * 0.12), Color("#d8d2c4"))
			ci.draw_rect(r.grow(-s * 0.12), Color("#8a8478"), false, lw)
			if detail:
				ci.draw_circle(r.position + Vector2(s * 0.3, s * 0.3), s * 0.06, Color("#ffd27a"))
				ci.draw_circle(r.end - Vector2(s * 0.3, s * 0.3), s * 0.06, Color("#ffd27a"))
		"pew":
			ci.draw_rect(r.grow(-s * 0.22), Color("#5a3a22"))
			ci.draw_rect(Rect2(r.position + Vector2(s * 0.18, s * 0.18), Vector2(r.size.x - s * 0.36, s * 0.1)), Color("#3a2414"))
		"stage":
			ci.draw_rect(r.grow(-s * 0.04), Color("#8a6238"))
			if detail:
				for i in range(1, int(r.size.y / s * 3)):
					ci.draw_line(r.position + Vector2(s * 0.04, i * s / 3.0), r.position + Vector2(r.size.x - s * 0.04, i * s / 3.0), Color("#6a4628"), lw)
			ci.draw_rect(r.grow(-s * 0.04), Color("#c9a14a"), false, lw)
		"stairs":
			ci.draw_rect(r.grow(-s * 0.06), Color("#5a4632"))
			var steps := 6
			var vert := ph >= pw
			for i in steps:
				var f := float(i) / steps
				if vert:
					ci.draw_line(r.position + Vector2(s * 0.06, r.size.y * f + s * 0.06), r.position + Vector2(r.size.x - s * 0.06, r.size.y * f + s * 0.06), Color("#2e2216"), lw)
				else:
					ci.draw_line(r.position + Vector2(r.size.x * f + s * 0.06, s * 0.06), r.position + Vector2(r.size.x * f + s * 0.06, r.size.y - s * 0.06), Color("#2e2216"), lw)
		"trapdoor":
			ci.draw_rect(r.grow(-s * 0.18), Color("#5a3a22"))
			ci.draw_rect(r.grow(-s * 0.18), Color("#2a1a0e"), false, lw)
			ci.draw_arc(c, s * 0.08, 0, TAU, 10, Color("#a0a0a8"), lw)
		"tree":
			var rad := s * 0.46 * pw
			ci.draw_circle(c + Vector2(s * 0.06, s * 0.08), rad, Color(0, 0, 0, 0.3))
			ci.draw_circle(c, rad, Color("#1f3a1c"))
			ci.draw_circle(c + Vector2(-rad * 0.25, -rad * 0.2), rad * 0.62, Color("#2f5a2a"))
			ci.draw_circle(c + Vector2(rad * 0.28, rad * 0.1), rad * 0.5, Color("#3a6a32"))
			if detail:
				ci.draw_circle(c + Vector2(-rad * 0.3, -rad * 0.3), rad * 0.22, Color("#4f7d40"))
		"palm":
			# A palm seen from above: fronds fanning out from the crown.
			ci.draw_circle(c + Vector2(s * 0.08, s * 0.1), s * 0.36, Color(0, 0, 0, 0.25))
			for i in 7:
				var ang := TAU * i / 7.0 + 0.3
				var tip := c + Vector2(cos(ang), sin(ang)) * s * 0.46
				ci.draw_line(c, tip, Color("#2f6a2a"), maxf(2.0, s / 9.0))
				if detail:
					ci.draw_line(c, c + (tip - c) * 0.7, Color("#4f9a3e"), maxf(1.0, s / 22.0))
			ci.draw_circle(c, s * 0.1, Color("#6b4a2a"))
		"plant", "flowers":
			ci.draw_circle(c, s * 0.18, Color("#2f5a2a"))
			ci.draw_circle(c + Vector2(-s * 0.08, -s * 0.05), s * 0.1, Color("#4f8a40"))
			if str(p.k) == "flowers":
				for i in 4:
					ci.draw_circle(c + Vector2(cos(i * 1.7), sin(i * 1.7)) * s * 0.16, s * 0.05, [Color("#e85a8a"), Color("#f0d050"), Color("#a070e0"), Color("#ffffff")][i])
		"well":
			ci.draw_circle(c, s * 0.42, STONE_DARK)
			ci.draw_circle(c, s * 0.34, STONE)
			ci.draw_circle(c, s * 0.22, Color("#12263a"))
			ci.draw_line(c + Vector2(-s * 0.42, 0), c + Vector2(s * 0.42, 0), WOOD_DARK, lw * 2)
		"fountain":
			ci.draw_circle(c, s * 0.95, STONE_DARK)
			ci.draw_circle(c, s * 0.85, Color("#2a5a80"))
			ci.draw_circle(c, s * 0.3, STONE)
			ci.draw_circle(c, s * 0.12, Color("#9ad0ff"))
		"statue":
			ci.draw_rect(r.grow(-s * 0.08), STONE_DARK)
			ci.draw_circle(c, s * 0.26, STONE)
			ci.draw_circle(c + Vector2(0, -s * 0.06), s * 0.12, STONE.lightened(0.2))
		"stall":
			var q := r.grow(-s * 0.08)
			ci.draw_rect(q, Color("#d8d0c0"))
			var n := int(q.size.x / (s * 0.25))
			for i in n:
				if i % 2 == 0:
					ci.draw_rect(Rect2(q.position + Vector2(i * s * 0.25, 0), Vector2(s * 0.25, q.size.y)), Color("#b03a3a") if (int(p.x) / 3) % 2 == 0 else Color("#3a6ab0"))
			ci.draw_rect(q, Color("#5a4632"), false, lw)
		"web":
			# Strands from the corners and a spiral between them.
			var wc := Color(0.92, 0.92, 0.95, 0.75)
			for k in 4:
				var cq: Vector2 = [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)][k]
				ci.draw_line(c, cq, wc, lw)
			for k in 3:
				ci.draw_arc(c, s * (0.12 + 0.12 * k), 0, TAU, 8, wc, lw * 0.8)
		"eggs":
			for k in 3:
				ci.draw_circle(c + Vector2(cos(k * 2.1), sin(k * 2.1)) * s * 0.16, s * 0.15, Color("#d8d4c0"))
				ci.draw_circle(c + Vector2(cos(k * 2.1), sin(k * 2.1)) * s * 0.16 + Vector2(-s * 0.04, -s * 0.04), s * 0.05, Color("#f4f2e8"))
		"bones":
			var bc := Color("#e0d8c0")
			ci.draw_line(c + Vector2(-0.3, -0.15) * s, c + Vector2(0.25, 0.2) * s, bc, lw * 2.5)
			ci.draw_line(c + Vector2(-0.2, 0.25) * s, c + Vector2(0.3, -0.2) * s, bc, lw * 2.0)
			ci.draw_circle(c + Vector2(0.05, -0.28) * s, s * 0.1, bc)
		"giant_mushroom":  # a fungus tree of the Underdark (an obstacle, like a tree)
			ci.draw_rect(Rect2(c + Vector2(-0.08, -0.05) * s, Vector2(0.16, 0.45) * s), Color("#c8bca8"))
			ci.draw_circle(c + Vector2(0, -0.1) * s, s * 0.46, Color("#4a2a6a"))
			ci.draw_circle(c + Vector2(0, -0.12) * s, s * 0.4, Color("#7a4aa8"))
			for k in 4:
				ci.draw_circle(c + Vector2(cos(k * 1.7) * 0.22, -0.12 + sin(k * 1.7) * 0.18) * s, s * 0.05, Color("#d6b0f0"))
		"glowcap":  # little glowing toadstools
			for k in 3:
				var gp := c + Vector2(-0.2 + k * 0.2, 0.1 - (k % 2) * 0.2) * s
				ci.draw_circle(gp, s * 0.12, Color("#7af0c0", 0.25))
				ci.draw_circle(gp, s * 0.06, Color("#b8ffe0"))
		"crystal":  # a cluster of glowing crystal
			for k in 3:
				var ang := -PI / 2 + (k - 1) * 0.55
				var base := c + Vector2(0, 0.3) * s
				var tip := base + Vector2(cos(ang), sin(ang)) * s * (0.6 - 0.1 * absf(k - 1))
				var side := Vector2(cos(ang + PI / 2), sin(ang + PI / 2)) * s * 0.09
				ci.draw_colored_polygon(PackedVector2Array([base - side, tip, base + side]), Color("#6ab0f0") if k != 1 else Color("#a8e0ff"))
			ci.draw_circle(c, s * 0.42, Color("#a8e0ff", 0.12))
		"stalagmite":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.3, 0.32) * s, c + Vector2(0, -0.38) * s, c + Vector2(0.3, 0.32) * s]), STONE_DARK)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.16, 0.3) * s, c + Vector2(0, -0.24) * s, c + Vector2(0.12, 0.3) * s]), STONE)
		"bush":  # brambles: a thorny tangle
			ci.draw_circle(c, s * 0.34, Color("#2e5a26"))
			for k in 5:
				var ang := k * TAU / 5.0
				ci.draw_line(c, c + Vector2(cos(ang), sin(ang)) * s * 0.4, Color("#5a3a22"), lw)
				ci.draw_circle(c + Vector2(cos(ang + 0.5), sin(ang + 0.5)) * s * 0.2, s * 0.05, Color("#c02a4a"))
		"glowflower":  # glowing Feywild flowers
			for k in 3:
				var gp := c + Vector2(-0.22 + k * 0.22, 0.12 - (k % 2) * 0.24) * s
				ci.draw_circle(gp, s * 0.16, Color("#f0b8ff", 0.22))
				ci.draw_circle(gp, s * 0.07, Color("#ffe8ff"))
		"fey_ring":  # a fairy ring's heart: a glowing stone among the mushrooms
			ci.draw_circle(c, s * 0.44, Color("#c48ad8", 0.25))
			ci.draw_circle(c, s * 0.26, Color("#e8d8f0"))
			ci.draw_arc(c, s * 0.34, 0, TAU, 20, Color("#ffd8ff"), lw)
		"moon_gate":  # a ring of pale stone, moonlight within
			ci.draw_circle(c, s * 0.46, Color("#d8e0f0"))
			ci.draw_circle(c, s * 0.34, Color("#7ab0ff", 0.85))
			ci.draw_circle(c + Vector2(-0.08, -0.1) * s, s * 0.1, Color("#f0f8ff", 0.9))
		"unicorn":  # a white horse with a golden horn
			ci.draw_circle(c + Vector2(0.02, 0.08) * s, s * 0.32, Color("#f4f4ff"))
			ci.draw_circle(c + Vector2(-0.18, -0.16) * s, s * 0.16, Color("#ffffff"))
			ci.draw_line(c + Vector2(-0.26, -0.26) * s, c + Vector2(-0.42, -0.46) * s, Color("#f0c850"), maxf(2.0, lw * 1.5))
			ci.draw_arc(c + Vector2(0.02, 0.08) * s, s * 0.32, 0, TAU, 16, Color("#b8c0d8"), lw)
		"mushroom":
			ci.draw_rect(Rect2(c + Vector2(-0.06, -0.02) * s, Vector2(0.12, 0.3) * s), Color("#d8ccb8"))
			ci.draw_circle(c + Vector2(0, -0.08) * s, s * 0.3, Color("#8a4ab0"))
			ci.draw_circle(c + Vector2(-0.1, -0.14) * s, s * 0.06, Color("#d6b0f0"))
			ci.draw_circle(c + Vector2(0.12, -0.04) * s, s * 0.05, Color("#d6b0f0"))
		"hoard":
			for k in 5:
				ci.draw_circle(c + Vector2(cos(k * 1.3) * 0.22, sin(k * 1.7) * 0.2) * s, s * 0.11, Color("#b08a20"))
				ci.draw_circle(c + Vector2(cos(k * 1.3) * 0.22, sin(k * 1.7) * 0.2) * s, s * 0.07, Color("#f0c850"))
		"slit":
			# An arrow slit through the wall: stone either side of a dark, narrow gap.
			ci.draw_rect(r, STONE_DARK)
			ci.draw_rect(r.grow(-s * 0.06), STONE)
			ci.draw_rect(Rect2(c - Vector2(s * 0.08, s * 0.4), Vector2(s * 0.16, s * 0.8)), Color("#101014"))
			ci.draw_rect(Rect2(c - Vector2(s * 0.4, s * 0.08), Vector2(s * 0.8, s * 0.16)), Color("#101014"))
		"nest":
			ci.draw_circle(c, s * 0.42, Color("#5a4428"))
			ci.draw_circle(c, s * 0.3, Color("#7a6038"))
			ci.draw_circle(c, s * 0.18, Color("#3a2c18"))
		"tent":
			var q := r.grow(-s * 0.08)
			ci.draw_rect(q, Color("#8a7a58"))
			ci.draw_colored_polygon(PackedVector2Array([q.position, Vector2(q.end.x, q.position.y), Vector2(q.get_center().x, q.get_center().y)]), Color("#9c8b66"))
			ci.draw_colored_polygon(PackedVector2Array([Vector2(q.position.x, q.end.y), q.end, Vector2(q.get_center().x, q.get_center().y)]), Color("#6e6046"))
			ci.draw_line(Vector2(q.position.x, q.get_center().y), Vector2(q.end.x, q.get_center().y), Color("#4a3e2a"), lw * 1.5)
		"blaze":
			# A building on fire (a town under attack, Adventure): smoke drifting off, flames licking up.
			ci.draw_circle(c + Vector2(s * 0.18, -s * 0.34), s * 0.36, Color(0.12, 0.11, 0.12, 0.5))
			ci.draw_circle(c + Vector2(-s * 0.1, -s * 0.48), s * 0.24, Color(0.2, 0.18, 0.18, 0.35))
			ci.draw_circle(c + Vector2(0, s * 0.12), s * 0.38, Color("#7a2410"))
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-s * 0.36, s * 0.3), c + Vector2(-s * 0.2, -s * 0.2), c + Vector2(-s * 0.04, s * 0.05), c + Vector2(s * 0.08, -s * 0.42), c + Vector2(s * 0.22, -s * 0.05), c + Vector2(s * 0.36, s * 0.3)]), Color("#e8501a"))
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-s * 0.2, s * 0.3), c + Vector2(-s * 0.06, -s * 0.06), c + Vector2(s * 0.06, -s * 0.22), c + Vector2(s * 0.2, s * 0.3)]), Color("#ffb040"))
			ci.draw_circle(c + Vector2(0, s * 0.18), s * 0.09, Color("#fff0a0"))
		"fire", "firepit":
			var k := float(pw)
			for i in 7:
				var ang := TAU * i / 7.0
				ci.draw_circle(c + Vector2(cos(ang), sin(ang)) * s * 0.3 * k, s * 0.08 * k, STONE_DARK)
			ci.draw_circle(c, s * 0.22 * k, Color("#c0401a"))
			ci.draw_circle(c, s * 0.13 * k, Color("#ffb040"))
			ci.draw_circle(c, s * 0.05 * k, Color("#fff0a0"))
		"brazier", "lamp":
			if str(p.k) == "brazier":
				ci.draw_circle(c, s * 0.2, Color("#2a2a30"))
				ci.draw_circle(c, s * 0.13, Color("#ff8a30"))
			else:
				# A lamp that is part of the background picture: the DM's faint marker only.
				var la := 0.45 if p.get("hidden", false) else 1.0
				ci.draw_circle(c, s * 0.3, Color(1, 0.85, 0.5, 0.12 * la))
				ci.draw_circle(c, s * 0.1, Color(0.16, 0.16, 0.19, la))
				ci.draw_circle(c, s * 0.06, Color(1, 0.88, 0.54, la))
		"lamp_out":
			var la := 0.45 if p.get("hidden", false) else 1.0
			ci.draw_circle(c, s * 0.1, Color(0.16, 0.16, 0.19, la))
			ci.draw_circle(c, s * 0.05, Color(0.35, 0.33, 0.3, la))
		"bedroll":
			ci.draw_rect(Rect2(r.position + Vector2(s * 0.3, s * 0.12), Vector2(s * 0.4, s * 0.76)), Color("#5a6a4a"))
			ci.draw_rect(Rect2(r.position + Vector2(s * 0.3, s * 0.12), Vector2(s * 0.4, s * 0.18)), Color("#c8c0a8"))
		"stone":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.22, 0.3) * s, c + Vector2(-0.28, -0.1) * s, c + Vector2(-0.08, -0.36) * s, c + Vector2(0.2, -0.3) * s, c + Vector2(0.28, 0.05) * s, c + Vector2(0.2, 0.32) * s]), STONE_DARK)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.16, 0.2) * s, c + Vector2(-0.2, -0.08) * s, c + Vector2(-0.05, -0.27) * s, c + Vector2(0.14, -0.22) * s, c + Vector2(0.18, 0.04) * s]), STONE)
		"spray":  # a waterfall's spray (world generation 8 landmark)
			for i in 4:
				ci.draw_circle(c + Vector2(-0.25 + i * 0.17, -0.1 + (i % 2) * 0.18) * s, s * (0.14 + 0.03 * (i % 2)), Color(1, 1, 1, 0.35))
		"thin_ice":  # thin lake ice: a few cracks over the ice ground
			ci.draw_line(c + Vector2(-0.3, -0.1) * s, c + Vector2(0.05, 0.05) * s, Color("#5a7f99", 0.8), lw)
			ci.draw_line(c + Vector2(0.05, 0.05) * s, c + Vector2(0.3, -0.2) * s, Color("#5a7f99", 0.8), lw)
			ci.draw_line(c + Vector2(0.05, 0.05) * s, c + Vector2(0.1, 0.32) * s, Color("#5a7f99", 0.8), lw)
		"brittle_ice":  # cracked ice: webbed with cracks, breaks in a chain
			for i in 6:
				var ang := TAU * i / 6.0 + 0.3
				ci.draw_line(c, c + Vector2(cos(ang), sin(ang)) * s * 0.42, Color("#3e5f78", 0.9), lw * 1.3)
			ci.draw_arc(c, s * 0.22, 0, TAU, 10, Color("#3e5f78", 0.8), lw)
		"pillar":
			ci.draw_circle(c, s * 0.36, STONE_DARK)
			ci.draw_circle(c, s * 0.3, STONE)
		"sarcophagus":
			ci.draw_rect(r.grow(-s * 0.14), STONE_DARK)
			ci.draw_rect(r.grow(-s * 0.2), Color("#a8a29a"))
			if detail:
				ci.draw_line(Vector2(c.x, r.position.y + s * 0.25), Vector2(c.x, r.end.y - s * 0.25), STONE_DARK, lw)
				ci.draw_line(c + Vector2(-s * 0.15, -s * 0.2), c + Vector2(s * 0.15, -s * 0.2), STONE_DARK, lw)
		"urn":
			ci.draw_circle(c, s * 0.18, Color("#6a5a4a"))
			ci.draw_circle(c, s * 0.1, Color("#2a2220"))
		"hay":
			ci.draw_circle(c, s * 0.34, Color("#8a7430"))
			ci.draw_circle(c + Vector2(-s * 0.05, -s * 0.05), s * 0.26, Color("#c8a850"))
		"trough":
			ci.draw_rect(r.grow(-s * 0.2), WOOD_DARK)
			ci.draw_rect(r.grow(-s * 0.28), Color("#2a5a80"))
		"cauldron":
			ci.draw_circle(c, s * 0.32, Color("#1a1a1e"))
			ci.draw_circle(c, s * 0.24, Color("#4aa050"))
			ci.draw_circle(c + Vector2(s * 0.06, -s * 0.04), s * 0.05, Color("#9ae09a"))
		# Armory chat 5 (Hauling): drawn vehicles, a vessel's deck and hold, Tenser's Floating Disk.
		"veh_cart", "veh_wagon", "veh_carriage", "veh_chariot", "veh_sled":
			var vk := str(p.k).trim_prefix("veh_")
			var body := Color("#8a5a32") if vk != "carriage" else Color("#5a2a3a")
			var bx := Rect2(r.position + Vector2(s * 0.12, s * 0.16), Vector2(s * 0.76, s * 0.56))
			if vk == "chariot":
				bx = Rect2(r.position + Vector2(s * 0.24, s * 0.22), Vector2(s * 0.52, s * 0.44))
			ci.draw_rect(bx, body)
			ci.draw_rect(bx, WOOD_DARK, false, lw * 1.5)
			if vk == "wagon" or vk == "carriage":
				# A canvas or a roof over the bed.
				ci.draw_rect(bx.grow(-s * 0.08), Color("#e8dcc0") if vk == "wagon" else Color("#7a3a4a"))
				if detail:
					for i in 3:
						var xx := bx.position.x + bx.size.x * (0.25 + 0.25 * i)
						ci.draw_line(Vector2(xx, bx.position.y + s * 0.08), Vector2(xx, bx.end.y - s * 0.08), Color("#b8a888"), lw)
			if vk == "sled":
				ci.draw_line(Vector2(bx.position.x - s * 0.04, bx.end.y + s * 0.06), Vector2(bx.end.x + s * 0.06, bx.end.y + s * 0.06), Color("#c8c8d0"), lw * 2)
			else:
				ci.draw_circle(Vector2(bx.position.x + s * 0.12, bx.end.y + s * 0.04), s * 0.11, WOOD_DARK)
				ci.draw_circle(Vector2(bx.end.x - s * 0.12, bx.end.y + s * 0.04), s * 0.11, WOOD_DARK)
				if detail:
					ci.draw_circle(Vector2(bx.position.x + s * 0.12, bx.end.y + s * 0.04), s * 0.04, Color("#c8a870"))
					ci.draw_circle(Vector2(bx.end.x - s * 0.12, bx.end.y + s * 0.04), s * 0.04, Color("#c8a870"))
			# The shafts the animals are hitched to.
			ci.draw_line(Vector2(bx.end.x, c.y - s * 0.08), Vector2(r.end.x, c.y - s * 0.12), WOOD_DARK, lw * 1.5)
			ci.draw_line(Vector2(bx.end.x, c.y + s * 0.08), Vector2(r.end.x, c.y + s * 0.12), WOOD_DARK, lw * 1.5)
		# Armory chat 29 (Siege): siege engines and a heap of engine parts. A foe's engine has a red pennant.
		"siege_ballista", "siege_cannon", "siege_mangonel", "siege_trebuchet", "siege_ram", "siege_cauldron", "siege_tower", "siege_parts":
			var sk := str(p.k).trim_prefix("siege_")
			var wood := Color("#8a5a32")
			match sk:
				"ballista":
					ci.draw_rect(Rect2(c - Vector2(s * 0.08, s * 0.36), Vector2(s * 0.16, s * 0.72)), wood)
					ci.draw_arc(c + Vector2(0, s * 0.12), s * 0.36, PI * 1.15, PI * 1.85, 14, WOOD_DARK, lw * 2.2)
					ci.draw_line(c + Vector2(-s * 0.34, -s * 0.06), c + Vector2(s * 0.34, -s * 0.06), Color("#d8d0b8"), lw)
					if p.get("loaded", false):
						ci.draw_line(c + Vector2(0, s * 0.3), c + Vector2(0, -s * 0.42), Color("#c8c8d0"), lw * 1.6)
				"cannon":
					ci.draw_rect(Rect2(c - Vector2(s * 0.3, s * 0.18), Vector2(s * 0.6, s * 0.36)), wood)
					ci.draw_line(c + Vector2(-s * 0.2, 0), c + Vector2(s * 0.42, -s * 0.02), Color("#2a2a30"), s * 0.2)
					ci.draw_circle(c + Vector2(-s * 0.24, s * 0.22), s * 0.1, WOOD_DARK)
					ci.draw_circle(c + Vector2(s * 0.12, s * 0.22), s * 0.1, WOOD_DARK)
					if p.get("loaded", false):
						ci.draw_circle(c + Vector2(s * 0.42, -s * 0.02), s * 0.05, Color("#e8a040"))
				"mangonel", "trebuchet":
					var base := Rect2(r.position + Vector2(s * 0.12, s * 0.5), Vector2(s * 0.76, s * 0.3))
					ci.draw_rect(base, wood)
					ci.draw_rect(base, WOOD_DARK, false, lw)
					var tip := c + Vector2(s * 0.32, -s * 0.36)
					ci.draw_line(c + Vector2(-s * 0.3, s * 0.42), tip, WOOD_DARK, lw * 2.2)
					if sk == "trebuchet":
						ci.draw_line(c + Vector2(-s * 0.1, s * 0.5), c + Vector2(-s * 0.1, -s * 0.1), WOOD_DARK, lw * 1.6)
						ci.draw_rect(Rect2(c + Vector2(-s * 0.36, s * 0.12), Vector2(s * 0.18, s * 0.18)), STONE_DARK)
					ci.draw_circle(tip, s * 0.08, Color("#8a8a90") if p.get("loaded", false) else WOOD_DARK)
				"ram":
					var gal := Rect2(r.position + Vector2(s * 0.1, s * 0.2), Vector2(s * 0.8, s * 0.6))
					ci.draw_rect(gal, Color("#6a4628"))
					ci.draw_rect(gal, WOOD_DARK, false, lw * 1.5)
					ci.draw_line(Vector2(gal.position.x, c.y), Vector2(r.end.x, c.y), Color("#4a3018"), s * 0.14)
					ci.draw_circle(Vector2(r.end.x - s * 0.04, c.y), s * 0.08, Color("#5a5a60"))
				"cauldron":
					ci.draw_line(c + Vector2(-s * 0.38, s * 0.4), c + Vector2(0, -s * 0.36), WOOD_DARK, lw * 1.5)
					ci.draw_line(c + Vector2(s * 0.38, s * 0.4), c + Vector2(0, -s * 0.36), WOOD_DARK, lw * 1.5)
					ci.draw_circle(c + Vector2(0, s * 0.06), s * 0.24, Color("#1a1a1e"))
					ci.draw_circle(c + Vector2(0, s * 0.06), s * 0.17, Color("#e8a040") if p.get("loaded", false) else Color("#3a3a40"))
				"tower":
					ci.draw_rect(r.grow(-s * 0.06), Color("#7a5030"))
					if detail:
						for i in 4:
							var yy := r.position.y + s * (0.18 + 0.2 * i)
							ci.draw_line(Vector2(r.position.x + s * 0.08, yy), Vector2(r.end.x - s * 0.08, yy), Color("#5a3820"), lw)
					ci.draw_rect(r.grow(-s * 0.06), WOOD_DARK, false, lw * 2)
					ci.draw_rect(r.grow(-s * 0.3), Color("#3a2414"))
				"parts":
					for i in 3:
						var yy2 := r.position.y + s * (0.3 + 0.18 * i)
						ci.draw_line(Vector2(r.position.x + s * 0.14, yy2), Vector2(r.end.x - s * 0.14, yy2 - s * 0.08), wood, s * 0.1)
					ci.draw_circle(c + Vector2(s * 0.22, s * 0.24), s * 0.12, WOOD_DARK)
			if p.get("foe", false):
				ci.draw_line(r.position + Vector2(s * 0.12, s * 0.08), r.position + Vector2(s * 0.12, s * 0.42), WOOD_DARK, lw)
				ci.draw_colored_polygon(PackedVector2Array([r.position + Vector2(s * 0.12, s * 0.08), r.position + Vector2(s * 0.34, s * 0.15), r.position + Vector2(s * 0.12, s * 0.22)]), Color("#c03030"))
		"deck", "ship_hold":
			ci.draw_rect(r, Color("#8a6038"))
			if detail:
				for i in 4:
					var yy := r.position.y + s * (0.125 + 0.25 * i)
					ci.draw_line(Vector2(r.position.x, yy), Vector2(r.end.x, yy), Color("#6a4628"), lw)
			ci.draw_rect(r, Color("#4a2e18"), false, lw)
			if str(p.k) == "ship_hold":
				# The hatch to the hold and the mast beside it.
				ci.draw_rect(r.grow(-s * 0.2), Color("#4a2e18"))
				ci.draw_rect(r.grow(-s * 0.26), Color("#6a4628"))
				ci.draw_circle(r.position + Vector2(s * 0.78, s * 0.22), s * 0.12, Color("#3a2414"))
		"annihilation":
			ci.draw_circle(c, s * 0.42, Color(0.35, 0.1, 0.45, 0.35))
			ci.draw_circle(c, s * 0.3, Color(0.02, 0.0, 0.03, 1.0))
			if detail:
				ci.draw_arc(c, s * 0.36, 0.0, TAU, 28, Color(0.6, 0.3, 0.8, 0.6), lw)
		"force_disk":
			ci.draw_circle(c, s * 0.4, Color(0.62, 0.78, 1.0, 0.35))
			ci.draw_arc(c, s * 0.4, 0.0, TAU, 28, Color(0.75, 0.88, 1.0, 0.9), lw * 1.5)
			if detail:
				ci.draw_arc(c, s * 0.26, 0.0, TAU, 20, Color(0.75, 0.88, 1.0, 0.5), lw)
		"cart":
			ci.draw_rect(Rect2(r.position + Vector2(s * 0.14, s * 0.2), Vector2(s * 0.72, s * 0.5)), WOOD)
			ci.draw_rect(Rect2(r.position + Vector2(s * 0.14, s * 0.2), Vector2(s * 0.72, s * 0.5)), WOOD_DARK, false, lw)
			ci.draw_circle(r.position + Vector2(s * 0.28, s * 0.76), s * 0.1, WOOD_DARK)
			ci.draw_circle(r.position + Vector2(s * 0.72, s * 0.76), s * 0.1, WOOD_DARK)
		"trophy":
			ci.draw_circle(c, s * 0.2, Color("#6a4a2a"))
			ci.draw_line(c + Vector2(-s * 0.12, -s * 0.1), c + Vector2(-s * 0.32, -s * 0.32), Color("#d8c8a0"), lw * 1.5)
			ci.draw_line(c + Vector2(s * 0.12, -s * 0.1), c + Vector2(s * 0.32, -s * 0.32), Color("#d8c8a0"), lw * 1.5)
		"dartboard":
			ci.draw_circle(c, s * 0.28, Color("#1a1a1a"))
			ci.draw_circle(c, s * 0.2, Color("#d8c8a0"))
			ci.draw_circle(c, s * 0.1, Color("#a03030"))
			ci.draw_circle(c, s * 0.04, Color("#1a1a1a"))
		"shrine":
			ci.draw_rect(r.grow(-s * 0.25), Color("#c9a14a"))
			ci.draw_circle(c, s * 0.06, Color("#fff0a0"))
		"banner":
			ci.draw_rect(Rect2(r.position + Vector2(s * 0.3, s * 0.1), Vector2(s * 0.4, s * 0.7)), Color(str(p.get("color", "#7a2630"))))   # a dragonborn clan flies its own colour
			ci.draw_circle(c, s * 0.08, Color("#c9a14a"))
		"ring":
			ci.draw_rect(r.grow(-s * 0.15), Color("#c8a870"), false, lw * 2)
			for q in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
				ci.draw_circle(q + (c - q).normalized() * s * 0.2, s * 0.07, WOOD_DARK)
		"rubble":
			for i in 4:
				ci.draw_circle(r.position + Vector2(0.25 + (i % 2) * 0.45, 0.3 + (i / 2) * 0.4) * s, s * (0.1 + 0.03 * (i % 3)), STONE_DARK.lightened(0.1 * (i % 2)))
		"stump":
			# A felled tree or hacked-down hedge (armory chat 25): a cut stump, its rings, and splinters round it.
			ci.draw_circle(c, s * 0.24, WOOD_DARK)
			ci.draw_circle(c, s * 0.19, WOOD.lightened(0.15))
			ci.draw_arc(c, s * 0.12, 0.0, TAU, 14, WOOD_DARK, lw)
			ci.draw_arc(c, s * 0.05, 0.0, TAU, 10, WOOD_DARK, lw)
			for i in 3:
				var a := 0.6 + i * 2.1
				ci.draw_line(c + Vector2(cos(a), sin(a)) * s * 0.3, c + Vector2(cos(a), sin(a)) * s * 0.42, WOOD, lw * 2)
		# Armory chat 27 (Building): a barricade, a bridge span, a lean-to, a roof, a building site's pegs, a ladder.
		"barricade":
			for i in 3:
				var y0 := r.position.y + s * (0.28 + 0.2 * i)
				ci.draw_line(Vector2(r.position.x + s * 0.1, y0 + s * 0.06 * (i % 2)), Vector2(r.end.x - s * 0.1, y0 - s * 0.06 * (i % 2)), WOOD_DARK, lw * 4)
				ci.draw_line(Vector2(r.position.x + s * 0.1, y0 + s * 0.06 * (i % 2)), Vector2(r.end.x - s * 0.1, y0 - s * 0.06 * (i % 2)), WOOD, lw * 2.5)
		"bridge_planks":
			ci.draw_rect(r.grow(-s * 0.02), WOOD.darkened(0.1))
			for i in range(1, 5):
				ci.draw_line(Vector2(r.position.x, r.position.y + s * i / 5.0), Vector2(r.end.x, r.position.y + s * i / 5.0), WOOD_DARK, lw)
			ci.draw_line(r.position + Vector2(s * 0.06, 0), Vector2(r.position.x + s * 0.06, r.end.y), WOOD_DARK, lw * 2)
			ci.draw_line(Vector2(r.end.x - s * 0.06, r.position.y), r.end - Vector2(s * 0.06, 0), WOOD_DARK, lw * 2)
		"lean_to":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.42, 0.34) * s, c + Vector2(0.0, -0.36) * s, c + Vector2(0.42, 0.34) * s]), Color("#5e7a3c"))
			ci.draw_polyline(PackedVector2Array([c + Vector2(-0.42, 0.34) * s, c + Vector2(0.0, -0.36) * s, c + Vector2(0.42, 0.34) * s]), WOOD_DARK, lw * 2)
		"roof":
			# A thatched roof, drawn light so whoever is under it still shows.
			ci.draw_rect(r, Color(0.66, 0.52, 0.28, 0.22))
			if detail:
				for i in 3:
					var x0 := r.position.x + s * (0.15 + 0.35 * i)
					ci.draw_line(Vector2(x0, r.position.y), Vector2(x0 - s * 0.15, r.end.y), Color(0.45, 0.33, 0.16, 0.35), lw)
		"site_mark":
			ci.draw_rect(r.grow(-s * 0.04), Color(0.95, 0.85, 0.55, 0.12))
			ci.draw_rect(r.grow(-s * 0.04), Color(0.9, 0.78, 0.45, 0.5), false, lw)
		"ladder":
			for x0 in [0.3, 0.7]:
				ci.draw_line(Vector2(r.position.x + s * x0, r.position.y + s * 0.1), Vector2(r.position.x + s * x0, r.end.y - s * 0.1), WOOD, lw * 2.5)
			for i in 4:
				var yy := r.position.y + s * (0.22 + 0.19 * i)
				ci.draw_line(Vector2(r.position.x + s * 0.3, yy), Vector2(r.position.x + s * 0.7, yy), WOOD, lw * 2)
		# Armory chat 26 (Digging): a trench, a dug pit's rim, fresh earth, a tunnel's floor, mud, a buried cache.
		"trench":
			ci.draw_rect(r.grow(-s * 0.08), Color(0.18, 0.13, 0.09, 0.75))
			ci.draw_rect(r.grow(-s * 0.08), Color("#6a5236"), false, lw * 1.5)
			ci.draw_line(r.position + Vector2(s * 0.14, s * 0.2), Vector2(r.end.x - s * 0.14, r.position.y + s * 0.2), Color("#8a6e4a"), lw)
		"pit_rim":
			ci.draw_rect(r.grow(-s * 0.04), Color("#6a5236"), false, lw * 2)
			if detail:
				for i in 4:
					ci.draw_circle(r.position + Vector2(0.15 + 0.7 * (i % 2), 0.15 + 0.7 * (i / 2)) * s, s * 0.05, Color("#8a6e4a"))
		"dug_earth":
			ci.draw_circle(c, s * 0.36, Color(0.36, 0.26, 0.16, 0.55))
			if detail:
				for i in 5:
					var a2 := i * 1.3
					ci.draw_circle(c + Vector2(cos(a2), sin(a2)) * s * 0.2, s * 0.04, Color("#4a3622"))
		"scree":
			for i in 3:
				ci.draw_circle(r.position + Vector2(0.22 + 0.28 * i, 0.3 + 0.2 * (i % 2)) * s, s * 0.05, STONE_DARK.lightened(0.15))
		"mud":
			ci.draw_rect(r, Color(0.32, 0.24, 0.14, 0.7))
			if detail:
				ci.draw_arc(c + Vector2(-0.12, -0.08) * s, s * 0.1, 0.3, 2.8, 8, Color("#5a4428"), lw)
				ci.draw_arc(c + Vector2(0.15, 0.12) * s, s * 0.08, 3.3, 5.9, 8, Color("#5a4428"), lw)
		"dirt_mound":
			var mc := Color(0.42, 0.3, 0.18, 0.5 if p.get("hidden", false) else 0.9)
			ci.draw_circle(c, s * 0.3, mc)
			ci.draw_circle(c + Vector2(-0.05, -0.06) * s, s * 0.18, mc.lightened(0.15))
			if p.get("hidden", false):
				ci.draw_arc(c, s * 0.36, 0, TAU, 16, Color("#c8a0ff"), lw)
		"signpost":
			# A road sign: a post with two arms pointing opposite ways.
			ci.draw_rect(Rect2(c + Vector2(-s * 0.05, -s * 0.38), Vector2(s * 0.1, s * 0.78)), WOOD_DARK)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-s * 0.3, -s * 0.34), c + Vector2(s * 0.24, -s * 0.34), c + Vector2(s * 0.38, -s * 0.24),
				c + Vector2(s * 0.24, -s * 0.14), c + Vector2(-s * 0.3, -s * 0.14)]), WOOD)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(s * 0.3, -s * 0.06), c + Vector2(-s * 0.24, -s * 0.06), c + Vector2(-s * 0.38, s * 0.04),
				c + Vector2(-s * 0.24, s * 0.14), c + Vector2(s * 0.3, s * 0.14)]), WOOD.darkened(0.12))
			ci.draw_line(c + Vector2(-s * 0.22, -s * 0.24), c + Vector2(s * 0.16, -s * 0.24), WOOD_DARK, lw)
			ci.draw_line(c + Vector2(-s * 0.16, s * 0.04), c + Vector2(s * 0.22, s * 0.04), WOOD_DARK, lw)
		"waymark":
			# A milestone shrine: a rounded standing stone with the miles carved on it.
			ci.draw_rect(Rect2(c + Vector2(-s * 0.24, -s * 0.2), Vector2(s * 0.48, s * 0.56)), STONE_DARK)
			ci.draw_circle(c + Vector2(0, -s * 0.2), s * 0.24, STONE_DARK)
			ci.draw_rect(Rect2(c + Vector2(-s * 0.19, -s * 0.2), Vector2(s * 0.38, s * 0.52)), STONE)
			ci.draw_circle(c + Vector2(0, -s * 0.2), s * 0.19, STONE)
			for i in 3:
				ci.draw_line(c + Vector2(-s * 0.1, -s * (0.14 - i * 0.1)), c + Vector2(s * 0.1, -s * (0.14 - i * 0.1)), STONE_DARK, lw)
			ci.draw_circle(c + Vector2(-s * 0.3, s * 0.3), s * 0.06, Color("#d9c25a"))
			ci.draw_circle(c + Vector2(s * 0.3, s * 0.32), s * 0.05, Color("#c96a6a"))
		"rail":
			# A bridge railing over the water: a post and its rail.
			ci.draw_circle(c, s * 0.15, WOOD_DARK)
			ci.draw_circle(c, s * 0.1, WOOD)
			ci.draw_arc(c, s * 0.32, 0, TAU, 12, Color(WOOD, 0.55), lw)
		"gatepost":
			ci.draw_circle(c, s * 0.38, Color("#3e2c1a"))
			ci.draw_circle(c, s * 0.3, Color("#6a4c2c"))
		"board":
			# A bounty board: two posts, a plank face and notices nailed to it.
			ci.draw_rect(Rect2(r.position + Vector2(s * 0.16, s * 0.22), Vector2(s * 0.09, s * 0.7)), WOOD_DARK)
			ci.draw_rect(Rect2(r.position + Vector2(s * 0.75, s * 0.22), Vector2(s * 0.09, s * 0.7)), WOOD_DARK)
			var face := Rect2(r.position + Vector2(s * 0.08, s * 0.14), Vector2(s * 0.84, s * 0.52))
			ci.draw_rect(face, WOOD)
			ci.draw_rect(face, WOOD_DARK, false, lw * 1.5)
			if detail:
				for i in 4:
					var nr := Rect2(face.position + Vector2(s * (0.06 + 0.2 * i), s * (0.07 + 0.08 * (i % 2))), Vector2(s * 0.15, s * 0.22))
					ci.draw_rect(nr, Color("#e8dcb8"))
					ci.draw_line(nr.position + Vector2(s * 0.03, s * 0.07), nr.position + Vector2(s * 0.12, s * 0.07), Color("#6a5a40"), lw)
					ci.draw_line(nr.position + Vector2(s * 0.03, s * 0.12), nr.position + Vector2(s * 0.1, s * 0.12), Color("#6a5a40"), lw)
					ci.draw_circle(nr.position + Vector2(s * 0.075, s * 0.02), s * 0.015, Color("#b33"))
		"dummy":
			ci.draw_line(c + Vector2(0, -s * 0.3), c + Vector2(0, s * 0.3), WOOD_DARK, lw * 2)
			ci.draw_line(c + Vector2(-s * 0.25, -s * 0.1), c + Vector2(s * 0.25, -s * 0.1), WOOD_DARK, lw * 2)
			ci.draw_circle(c + Vector2(0, -s * 0.3), s * 0.12, Color("#c8b080"))
		# ---- interactable objects (MapObjects)
		"chest", "chest_open":
			var q := Rect2(r.position + Vector2(s * 0.14, s * 0.26), Vector2(s * 0.72, s * 0.5))
			ci.draw_rect(q, Color("#6b4423"))
			ci.draw_rect(Rect2(q.position, Vector2(q.size.x, s * 0.16)), Color("#3a2414") if str(p.k) == "chest_open" else Color("#8a5a30"))
			ci.draw_rect(q, Color("#2e1d0f"), false, lw)
			if detail:
				ci.draw_line(Vector2(q.position.x + s * 0.18, q.position.y), Vector2(q.position.x + s * 0.18, q.end.y), Color("#c9a14a"), lw)
				ci.draw_line(Vector2(q.end.x - s * 0.18, q.position.y), Vector2(q.end.x - s * 0.18, q.end.y), Color("#c9a14a"), lw)
				ci.draw_rect(Rect2(c + Vector2(-s * 0.05, -s * 0.06), Vector2(s * 0.1, s * 0.1)), Color("#e8c45a"))
		"bottle":
			ci.draw_circle(c + Vector2(0, s * 0.08), s * 0.11, Color("#3f7a4a"))
			ci.draw_rect(Rect2(c + Vector2(-s * 0.035, -s * 0.2), Vector2(s * 0.07, s * 0.2)), Color("#3f7a4a"))
			if detail:
				ci.draw_circle(c + Vector2(-s * 0.04, s * 0.05), s * 0.03, Color(1, 1, 1, 0.5))
		"table_leg", "branch":
			var col := WOOD if str(p.k) == "table_leg" else Color("#5a4028")
			var a := c + Vector2(-s * 0.28, s * 0.22)
			var b := c + Vector2(s * 0.28, -s * 0.22)
			ci.draw_line(a, b, WOOD_DARK, lw * (5.0 if str(p.k) == "branch" else 4.0))
			ci.draw_line(a, b, col, lw * (3.0 if str(p.k) == "branch" else 2.5))
			if str(p.k) == "branch" and detail:
				ci.draw_line(c, c + Vector2(s * 0.08, s * 0.2), col, lw * 2)
				ci.draw_circle(c + Vector2(s * 0.08, s * 0.22), s * 0.06, Color("#3f6b3a"))
		"pitchfork":
			ci.draw_line(c + Vector2(-s * 0.3, s * 0.3), c + Vector2(s * 0.15, -s * 0.15), WOOD, lw * 2.5)
			for i in 3:
				var base := c + Vector2(s * 0.1 + i * s * 0.06, -s * 0.2 + i * s * 0.06)
				ci.draw_line(base, base + Vector2(s * 0.14, -s * 0.14), Color("#9a9aa2"), lw * 1.5)
		"torch":
			ci.draw_line(c + Vector2(-s * 0.2, s * 0.25), c + Vector2(s * 0.1, -s * 0.05), WOOD_DARK, lw * 3)
			ci.draw_circle(c + Vector2(s * 0.14, -s * 0.1), s * 0.12, Color("#ff8c2a"))
			ci.draw_circle(c + Vector2(s * 0.14, -s * 0.12), s * 0.06, Color("#ffe27a"))
		"weapon_item":
			ci.draw_line(c + Vector2(-s * 0.3, s * 0.3), c + Vector2(s * 0.28, -s * 0.28), Color("#3a3a42"), lw * 4)
			ci.draw_line(c + Vector2(-s * 0.3, s * 0.3), c + Vector2(s * 0.28, -s * 0.28), Color("#c8c8d2"), lw * 2)
			ci.draw_line(c + Vector2(-s * 0.2, s * 0.06), c + Vector2(-s * 0.06, s * 0.2), Color("#8a6a3e"), lw * 3)
		"loot_pile":
			for i in 5:
				ci.draw_circle(c + Vector2((i % 3 - 1) * s * 0.12, (i / 3) * s * 0.1 - s * 0.02), s * 0.08, Color("#c9a14a"))
				ci.draw_circle(c + Vector2((i % 3 - 1) * s * 0.12, (i / 3) * s * 0.1 - s * 0.04), s * 0.05, Color("#ffe27a"))
		"weak_wall", "cracked_wall":
			# Cracks over the wall cell: this one can be broken through.
			var cc := Color("#1a1008") if str(p.k) == "weak_wall" else Color("#141218")
			var w2 := lw * 1.6
			ci.draw_polyline(PackedVector2Array([r.position + Vector2(0.2, 0.1) * s, r.position + Vector2(0.38, 0.4) * s, r.position + Vector2(0.3, 0.6) * s, r.position + Vector2(0.48, 0.9) * s]), cc, w2)
			ci.draw_polyline(PackedVector2Array([r.position + Vector2(0.38, 0.4) * s, r.position + Vector2(0.62, 0.48) * s, r.position + Vector2(0.8, 0.3) * s]), cc, w2)
			if detail:
				ci.draw_line(r.position + Vector2(0.62, 0.48) * s, r.position + Vector2(0.7, 0.75) * s, cc, lw)

# ---------------------------------------------------------------- labels

static func draw_labels(ci: CanvasItem, labels: Array, off: Vector2, cs: float, shown: Callable = Callable()) -> void:
	var font := ThemeDB.fallback_font
	var fs := clampi(int(cs * 0.3), 9, 20)
	for l in labels:
		var at := off + Vector2(float(l.x), float(l.y)) * cs
		if shown.is_valid() and not shown.call(Vector2i(floori(float(l.x)), floori(float(l.y)))):
			continue
		var text := str(l.text)
		var kind := str(l.get("kind", ""))
		var size := fs + (4 if kind == "town" else (2 if kind == "tavern" else 0))
		var col := Color("#ffd27a") if kind in ["tavern", "town"] else Color("#ece6d8")
		var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var pos := at + Vector2(-tw * 0.5, size * 0.35)
		ci.draw_rect(Rect2(pos + Vector2(-5, -size * 0.95), Vector2(tw + 10, size * 1.3)), Color(0.05, 0.04, 0.07, 0.72))
		ci.draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, maxi(2, size / 5), Color(0, 0, 0, 0.85))
		ci.draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
