extends RefCounted
## Reads a kit model: [{"name", "mesh", "xf", "mat"}] of its parts.
const DIRS := {"D": "KayKit-Dungeon-Remastered-1.0", "H": "KayKit-Halloween-Bits-1.0", "M": "KayKit-Medieval-Hexagon-Pack-1.0", "F": "KayKit-Furniture-Bits-1.0", "R": "KayKit-Restaurant-Bits-1.0"}
static var files := {}
static func scan(root: String) -> void:
	for k in DIRS:
		_walk(root + "/" + DIRS[k], k)
static func _walk(d: String, k: String) -> void:
	for f in DirAccess.get_files_at(d):
		if f.ends_with(".gltf") or f.ends_with(".glb"):
			var key: String = k + ":" + f.get_slice(".", 0)
			if not files.has(key):
				files[key] = d + "/" + f
	for s in DirAccess.get_directories_at(d):
		if s != ".git":
			_walk(d + "/" + s, k)
static func parts(key: String) -> Array:
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	if not files.has(key) or doc.append_from_file(files[key], st) != OK:
		print("MISSING ", key)
		return []
	var n := doc.generate_scene(st)
	var out: Array = []
	_collect(n, Transform3D.IDENTITY, out)
	n.free()
	return out
static func _collect(n: Node, xf: Transform3D, out: Array) -> void:
	if n is Node3D:
		xf = xf * n.transform
	if n is ImporterMeshInstance3D:
		out.append({"name": str(n.name), "mesh": n.mesh.get_mesh(), "xf": xf})
	elif n is MeshInstance3D:
		out.append({"name": str(n.name), "mesh": n.mesh, "xf": xf})
	for c in n.get_children():
		_collect(c, xf, out)
