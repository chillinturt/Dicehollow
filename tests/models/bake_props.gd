extends SceneTree
## Makes assets/models/props.res, the kit models of the 3D view (scripts/ui/props_3d.gd), from the KayKit kits
## (CC0; see assets/models/CREDITS.md for where they come from). Needed only to add or change a kit model:
##   Godot --headless --path . --script res://tests/models/bake_props.gd -- <folder with the cloned kits>
## The result is a plain resource, so nothing has to be imported: name -> {"v" corners, "n" normals, "c" colours}, three
## corners to a triangle, one unit a square, standing on y = 0. The colour of each corner is read off the kit's palette.

const Kit := preload("res://tests/models/kit_reader.gd")
const OUT := "res://assets/models/props.res"

## name -> [[kit model, scale (or one for each axis), turn about y in degrees, moved by, parts to leave out]...]
const MODELS := {
	"chair": [["D:chair", 0.5]],
	"bench": [["H:bench", 0.46]],
	"armchair": [["F:armchair", 0.42]],
	"table_round": [["R:table_round_A", Vector3(0.29, 0.5, 0.29)]],
	"table_long": [["D:table_long", Vector3(0.44, 0.5, 0.48), 90]],
	"worktable": [["D:table_medium", Vector3(0.47, 0.52, 0.42)]],
	"wallshelf": [["F:shelf_B_large_decorated", 0.44]],
	"arms": [["D:sword_shield", 0.38]],
	"bed": [["D:bed_frame", Vector3(0.56, 0.5, 0.62), 90]],
	"bedroll": [["D:bed_floor", Vector3(0.42, 0.42, 0.31)]],
	"barrel": [["D:barrel_small", 0.7]],
	"bigbarrel": [["D:barrel_large", 0.49]],
	"keg": [["D:keg", 0.4]],
	"crate": [["D:box_small", 0.62]],
	"chest": [["D:chest", 0.46]],
	"chest_body": [["D:chest", 0.46, 0, Vector3.ZERO, ["chest_lid"]]],
	"chest_lid": [["D:chest", 0.46, 0, Vector3.ZERO, ["chest"]]],
	"coins": [["D:coin_stack_small", 0.4]],
	"sack": [["M:sack", 3.4]],
	"bottle": [["D:bottle_A_brown", 0.36]],
	"torch": [["D:torch", 0.6]],
	"ladder": [["M:ladder", 2.0]],
	"lumber": [["M:resource_lumber", 1.3]],
	"rock_a": [["M:rock_single_A", 2.0]],
	"rock_c": [["M:rock_single_C", 2.1]],
	"rock_e": [["M:rock_single_E", 1.7]],
	"pillar": [["D:pillar", 0.5]],
	"plinth": [["D:column", 0.62]],
	"coffin": [["H:coffin", Vector3(0.42, 0.45, 0.32)]],
	"skull": [["H:skull", 0.32]],
	"bone": [["H:bone_A", 0.6]],
	"shrine": [["H:shrine_candles", 0.5]],
	"milestone": [["H:gravestone", 0.52]],
	"lamp": [["H:post_lantern", 0.38, 0, Vector3(0, 0, -0.2)]],
	"gatepost": [["H:fence_pillar", 0.76]],
	"canopy": [["M:tent", Vector3(1.85, 2.5, 1.85)]],
	"well": [["M:building_well_red", 1.22]],
	"banner": [["D:banner_white", 0.44, 0, Vector3(0, 0, -0.17)]],
	"door_leaf": [["D:wall_doorway", Vector3(0.4, 0.53, 0.16), 0, Vector3.ZERO, ["wall_doorway"]]],
}

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	Kit.scan(args[0])
	var out := {}
	var all := 0
	for name in MODELS:
		var v := PackedVector3Array()
		var n := PackedVector3Array()
		var c := PackedColorArray()
		for e in MODELS[name]:
			var sc: Vector3 = e[1] if e[1] is Vector3 else Vector3.ONE * float(e[1])
			var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(e[2] if e.size() > 2 else 0.0)) * Basis.from_scale(sc), e[3] if e.size() > 3 else Vector3.ZERO)
			for p in Kit.parts(e[0]):
				if e.size() > 4 and p.name in e[4]:
					continue
				_add(p.mesh, xf * p.xf, v, n, c)
		var lo := Vector3.INF
		var hi := -Vector3.INF
		for q in v:
			lo = lo.min(q)
			hi = hi.max(q)
		out[name] = {"v": v, "n": n, "c": c}
		all += v.size()
		print("%s: %d corners, from %.2v to %.2v" % [name, v.size(), lo, hi])
	var res := Resource.new()
	res.set_meta("models", out)
	print("%d models, %d corners: %s" % [out.size(), all, error_string(ResourceSaver.save(res, OUT, ResourceSaver.FLAG_COMPRESS))])
	quit()

func _add(mesh: Mesh, xf: Transform3D, v: PackedVector3Array, n: PackedVector3Array, c: PackedColorArray) -> void:
	var nb := xf.basis.inverse().transposed()
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		var mat := mesh.surface_get_material(s) as BaseMaterial3D
		var img: Image = null
		if mat != null and mat.albedo_texture != null:
			img = mat.albedo_texture.get_image()
			if img.is_compressed():
				img.decompress()
		var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		for i in ix:
			v.append(xf * arr[Mesh.ARRAY_VERTEX][i])
			n.append((nb * arr[Mesh.ARRAY_NORMAL][i]).normalized())
			var col := mat.albedo_color if mat != null else Color.WHITE
			if img != null:
				var uv: Vector2 = arr[Mesh.ARRAY_TEX_UV][i].posmod(1.0)
				col *= img.get_pixel(mini(int(uv.x * img.get_width()), img.get_width() - 1), mini(int(uv.y * img.get_height()), img.get_height() - 1))
			c.append(_tone(col))

## The kits' bright reds and blues, brought to the map's own browns and greys.
static func _tone(col: Color) -> Color:
	var h := col.h
	var s := col.s
	var val := col.v
	if s > 0.2 and (h < 0.1 or h > 0.94):   # red-brown wood
		return Color.from_hsv(0.08, minf(0.56, s * 0.85), val * 0.74)
	if h > 0.5 and h < 0.7:
		return Color.from_hsv(h, s * 0.45, val * 0.88)
	return Color.from_hsv(h, s * 0.85, val * (0.78 if s < 0.2 and val < 0.9 else 0.92))
