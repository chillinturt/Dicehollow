class_name TerrainArt
extends RefCounted
## Textured ground for the battle map (polish chat 5). Nothing is loaded from files: one seamless noise picture is
## made with FastNoiseLite the first time a map is drawn, every ground kind is a row of colours and a pattern in a
## small material table, and ground.gdshader paints the whole map in one pass from a picture holding each cell's
## material (index_image). MapView uses it unless the map has a background picture or the player turned it off
## (Options: Textured ground, user://settings.cfg [video] textured_ground).

const SETTINGS := "user://settings.cfg"
const SHADER := preload("res://scripts/ui/ground.gdshader")
const NOISE_SIZE := 512

## Patterns (ground.gdshader): floors below 20, walls 20 and up.
enum {P_PLAIN, P_GRASS, P_DIRT, P_COBBLE, P_PLANK, P_FLAG, P_SAND, P_SNOW, P_ICE, P_LEAVES, P_MUD, P_LAVA, P_WATER,
	P_PIT, P_RUG, P_STRAW, P_ROCKY, P_SPOTS, P_CRYSTAL}
enum {W_ROCK = 20, W_BRICK, W_TIMBER, W_LOGS, W_BLOCKS, W_FOLIAGE, W_WOOD}
## Blend groups: natural floors blend into each other, water into water, the rest (built floors, walls) never.
const G_NONE := 0
const G_LAND := 1
const G_WATER := 2

## key: [pattern, low colour, high colour, accent 1, accent 2, priority, blend group, param]. Accent 1 is the mortar,
## seam, crack or rim colour (and a wall's rim), accent 2 pebbles, flowers or glints; param sets how many flowers.
## Higher priority grows over lower at a shared edge.
const MATS := {
	"none": [P_PLAIN, "#2a2632", "#34303d", "#1b1820", "#4a4456", 0, G_NONE, 0.0],
	# Theme floors (code 0, and codes 20+ for another theme's country).
	"t_stone": [P_FLAG, "#4a4656", "#625e70", "#2a2732", "#5a5468", 0, G_NONE, 0.0],
	"t_forest": [P_GRASS, "#22391c", "#3a5a2c", "#4a6a34", "#5a7a3a", 5, G_LAND, 0.0],
	"t_cave": [P_ROCKY, "#2e261e", "#4a3d2f", "#1a1410", "#6a5a48", 3, G_LAND, 0.0],
	"t_tavern": [P_PLANK, "#4a321f", "#704e30", "#24170d", "#000000", 0, G_NONE, 0.0],
	"t_snow": [P_SNOW, "#b4c0cc", "#e8eef4", "#ffffff", "#ffffff", 8, G_LAND, 0.0],
	"t_swamp": [P_MUD, "#28321f", "#44532f", "#6a8070", "#000000", 4, G_LAND, 0.0],
	"t_ruins": [P_GRASS, "#363e2e", "#4e5842", "#5a6048", "#000000", 4, G_LAND, 0.0],
	"t_badlands": [P_ROCKY, "#5a4632", "#7d664a", "#3a2a1c", "#9a8262", 3, G_LAND, 0.0],
	"t_village": [P_GRASS, "#36472a", "#566c3a", "#6a7a40", "#000000", 5, G_LAND, 0.0],
	"t_dwarfhold": [P_FLAG, "#47424a", "#5e585e", "#221f24", "#000000", 0, G_NONE, 0.0],
	"t_glade": [P_GRASS, "#28462a", "#4a7038", "#f0e68a", "#ffffff", 5, G_LAND, 0.03],
	"t_beach": [P_SAND, "#a89868", "#cdbd88", "#efe4d0", "#000000", 4, G_LAND, 0.0],
	# Ground codes (MapGenerator.G_*).
	"g1": [P_PLANK, "#553a24", "#7d5838", "#2a1b10", "#000000", 0, G_NONE, 0.0],
	"g2": [P_COBBLE, "#4a4746", "#7a7672", "#24221f", "#000000", 0, G_NONE, 0.0],
	"g3": [P_DIRT, "#58462e", "#7a6446", "#8a7a62", "#3e3020", 2, G_LAND, 0.0],
	"g4": [P_FLAG, "#47444d", "#625e68", "#26242a", "#000000", 0, G_NONE, 0.0],
	"g5": [P_GRASS, "#304c28", "#4d6e36", "#5a7a3a", "#000000", 5, G_LAND, 0.0],
	"g6": [P_RUG, "#661c26", "#8a2a34", "#c9a14a", "#000000", 0, G_NONE, 0.0],
	"g7": [P_STRAW, "#8a7438", "#b89c58", "#5e4c22", "#000000", 0, G_NONE, 0.0],
	"g8": [P_PLANK, "#424e2c", "#5e6c3e", "#262e16", "#000000", 0, G_NONE, 0.0],
	"g9": [P_SAND, "#ad9566", "#d4bc84", "#f0e6d2", "#000000", 4, G_LAND, 0.0],
	"g11": [P_DIRT, "#76623f", "#9a8460", "#b0a080", "#5a4a30", 1, G_LAND, 0.0],
	"g12": [P_SNOW, "#c4cfda", "#f2f6fa", "#ffffff", "#ffffff", 9, G_LAND, 0.0],
	"g13": [P_ICE, "#86bedc", "#c8e8f8", "#ffffff", "#000000", 0, G_NONE, 0.0],
	"g14": [P_LEAVES, "#4a3620", "#6a4a28", "#c0532a", "#e0a030", 6, G_LAND, 0.0],
	"g15": [P_GRASS, "#3a5a2e", "#5a8040", "#f2e14a", "#e07ad0", 6, G_LAND, 0.12],
	"g16": [P_MUD, "#3a2d20", "#5a4632", "#8a9aa0", "#000000", 4, G_LAND, 0.0],
	"g17": [P_ROCKY, "#282424", "#443e3c", "#141010", "#a8401c", 5, G_LAND, 0.0],
	"g18": [P_LAVA, "#341006", "#561c0a", "#ff7a14", "#ffd060", 0, G_NONE, 0.0],
	"g19": [P_SPOTS, "#2c2036", "#463656", "#8a6ab0", "#b8f0d0", 5, G_LAND, 0.0],
	"g29": [P_CRYSTAL, "#263046", "#3c4a66", "#a8d8ff", "#e8f6ff", 4, G_LAND, 0.0],
	"g30": [P_ROCKY, "#141218", "#26232a", "#08070a", "#3a363e", 3, G_LAND, 0.0],
	"g31": [P_GRASS, "#3a842e", "#62b44a", "#ff9ad8", "#fff27a", 6, G_LAND, 0.1],
	"g32": [P_SPOTS, "#2a3c58", "#445a80", "#5a6e9a", "#c8d8ff", 5, G_LAND, 0.0],
	# Water, pits.
	"water": [P_WATER, "#1d466a", "#3a74a2", "#9cc8ea", "#000000", 2, G_WATER, 0.0],
	"deep": [P_WATER, "#0c223a", "#1a3a5e", "#4a7cac", "#000000", 1, G_WATER, 0.0],
	"pit": [P_PIT, "#040306", "#110d15", "#2a2230", "#000000", 0, G_NONE, 0.0],
	# Theme walls.
	"w_stone": [W_BLOCKS, "#2c2836", "#3c3648", "#110e15", "#000000", 0, G_NONE, 0.0],
	"w_forest": [W_FOLIAGE, "#1c3318", "#3f6b3a", "#0e180d", "#000000", 0, G_NONE, 0.0],
	"w_cave": [W_ROCK, "#3e3226", "#5c4a38", "#15100c", "#000000", 0, G_NONE, 0.0],
	"w_tavern": [W_TIMBER, "#33231a", "#4a3424", "#140c07", "#000000", 0, G_NONE, 0.0],
	"w_snow": [W_ROCK, "#7f8a98", "#c4ccd6", "#47505c", "#ffffff", 0, G_NONE, 0.1],
	"w_swamp": [W_FOLIAGE, "#26301a", "#4d5e34", "#12180c", "#000000", 0, G_NONE, 0.0],
	"w_ruins": [W_BLOCKS, "#2e332e", "#444a44", "#121412", "#000000", 0, G_NONE, 0.0],
	"w_badlands": [W_ROCK, "#6a563e", "#8f7556", "#2e2218", "#000000", 0, G_NONE, 0.0],
	"w_village": [W_FOLIAGE, "#22341a", "#3f5a30", "#10180b", "#000000", 0, G_NONE, 0.0],
	"w_dwarfhold": [W_BLOCKS, "#2a262a", "#3a3438", "#0e0c0e", "#000000", 0, G_NONE, 0.0],
	"w_glade": [W_FOLIAGE, "#1a3a1c", "#2f5a2a", "#0c1a0d", "#000000", 0, G_NONE, 0.0],
	"w_beach": [W_ROCK, "#6a6648", "#8a8460", "#3a3826", "#000000", 0, G_NONE, 0.0],
	# Ground-code walls (what the wall is built of).
	"wg1": [W_TIMBER, "#3a281a", "#523a26", "#1a1009", "#000000", 0, G_NONE, 0.0],
	"wg2": [W_BRICK, "#56525c", "#77737e", "#2a282e", "#000000", 0, G_NONE, 0.0],
	"wg3": [W_LOGS, "#4e3820", "#7a5a36", "#24180c", "#000000", 0, G_NONE, 0.0],
	"wg4": [W_BLOCKS, "#4a4750", "#66626c", "#222026", "#000000", 0, G_NONE, 0.0],
	"wg5": [W_FOLIAGE, "#22381c", "#3e6232", "#101a0c", "#000000", 0, G_NONE, 0.0],
	"wg8": [W_WOOD, "#3a4626", "#5e6c3e", "#1c2412", "#000000", 0, G_NONE, 0.0],
	"wg9": [W_ROCK, "#94805a", "#b8a070", "#5a4a30", "#000000", 0, G_NONE, 0.0],
	"wg12": [W_ROCK, "#a8b2be", "#e6edf4", "#6a7482", "#ffffff", 0, G_NONE, 0.15],
	"wg17": [W_ROCK, "#2a2424", "#4a4240", "#0e0b0c", "#a8401c", 0, G_NONE, 0.06],
	"wg19": [W_ROCK, "#33283e", "#4a3a5c", "#140f1a", "#9a7ac8", 0, G_NONE, 0.08],
	"wg29": [W_ROCK, "#2c3850", "#4f6a90", "#10141e", "#bfe4ff", 0, G_NONE, 0.12],
	"wg30": [W_ROCK, "#1a181e", "#35323a", "#060508", "#000000", 0, G_NONE, 0.0],
	"wg31": [W_FOLIAGE, "#2a5222", "#5c9a48", "#122410", "#ff9ad8", 0, G_NONE, 0.12],
	"wg32": [W_FOLIAGE, "#1e2a40", "#4a5a86", "#0c1220", "#c8d8ff", 0, G_NONE, 0.05],
}

static var _keys: Array = []
static var _ids := {}
static var _noise_tex: Texture2D
static var _noise2_tex: Texture2D
static var _mat_tex: Texture2D
static var _enabled := -1

## Whether the battle map draws textured ground (the player's Options switch; on unless turned off).
static func enabled() -> bool:
	if _enabled < 0:
		var cfg := ConfigFile.new()
		_enabled = 1
		if cfg.load(SETTINGS) == OK:
			_enabled = 1 if bool(cfg.get_value("video", "textured_ground", true)) else 0
	return _enabled == 1

static func set_enabled(on: bool) -> void:
	_enabled = 1 if on else 0
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	cfg.set_value("video", "textured_ground", on)
	cfg.save(SETTINGS)

static func _ensure_ids() -> void:
	if not _keys.is_empty():
		return
	_keys = MATS.keys()
	for i in _keys.size():
		_ids[_keys[i]] = i

## A material's row in the table (0 = "none" when the key is unknown).
static func mat_id(key: String) -> int:
	_ensure_ids()
	return int(_ids.get(key, _ids.get("none", 0)))

static func mat_count() -> int:
	_ensure_ids()
	return _keys.size()

## The material table: 4 texels a row (low+pattern, high+priority, accent 1+group, accent 2+param).
static func mat_image() -> Image:
	_ensure_ids()
	var img := Image.create(4, _keys.size(), false, Image.FORMAT_RGBA8)
	for i in _keys.size():
		var m: Array = MATS[_keys[i]]
		img.set_pixel(0, i, Color(Color(m[1]), float(m[0]) / 255.0))
		img.set_pixel(1, i, Color(Color(m[2]), float(m[5]) / 255.0))
		img.set_pixel(2, i, Color(Color(m[3]), float(m[6]) / 255.0))
		img.set_pixel(3, i, Color(Color(m[4]), float(m[7])))
	return img

static func mat_texture() -> Texture2D:
	if _mat_tex == null:
		_mat_tex = ImageTexture.create_from_image(mat_image())
	return _mat_tex

## The seamless detail picture: R broad simplex noise, G fine noise, B cellular edges (near 1 between cells),
## A one value per cell (the same cells as B). Made once, natively, in well under a second.
static func _noise_bytes(kind: int, freq: float, octaves: int, ret: int, sd: int) -> PackedByteArray:
	var n := FastNoiseLite.new()
	n.seed = sd
	n.noise_type = kind
	n.frequency = freq
	n.fractal_type = FastNoiseLite.FRACTAL_FBM if octaves > 1 else FastNoiseLite.FRACTAL_NONE
	n.fractal_octaves = octaves
	if kind == FastNoiseLite.TYPE_CELLULAR:
		n.cellular_return_type = ret
		n.cellular_jitter = 0.9
	var im: Image = n.get_seamless_image(NOISE_SIZE, NOISE_SIZE, false, false, 0.1, true)
	im.convert(Image.FORMAT_L8)
	return im.get_data()

static func _pack(r: PackedByteArray, g: PackedByteArray, b: PackedByteArray, a: PackedByteArray) -> Image:
	var n := NOISE_SIZE * NOISE_SIZE
	var out := PackedByteArray()
	out.resize(n * 4)
	for i in n:
		var j := i * 4
		out[j] = r[i]
		out[j + 1] = g[i]
		out[j + 2] = b[i]
		out[j + 3] = a[i]
	return Image.create_from_data(NOISE_SIZE, NOISE_SIZE, false, Image.FORMAT_RGBA8, out)

## The second picture: R and G round cells (distance to the nearest point; two layers for tree crowns and boulders),
## B fine noise for leaves, A another broad noise.
static func noise2_image() -> Image:
	return _pack(_noise_bytes(FastNoiseLite.TYPE_CELLULAR, 0.03, 1, FastNoiseLite.RETURN_DISTANCE, 41),
		_noise_bytes(FastNoiseLite.TYPE_CELLULAR, 0.03, 1, FastNoiseLite.RETURN_DISTANCE, 53),
		_noise_bytes(FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.09, 2, 0, 67),
		_noise_bytes(FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.012, 3, 0, 71))

static func noise2_texture() -> Texture2D:
	if _noise2_tex == null:
		_noise2_tex = ImageTexture.create_from_image(noise2_image())
	return _noise2_tex

static func noise_image() -> Image:
	return _pack(_noise_bytes(FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.006, 4, 0, 11),
		_noise_bytes(FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.045, 3, 0, 23),
		_noise_bytes(FastNoiseLite.TYPE_CELLULAR, 0.03, 1, FastNoiseLite.RETURN_DISTANCE2_DIV, 37),
		_noise_bytes(FastNoiseLite.TYPE_CELLULAR, 0.03, 1, FastNoiseLite.RETURN_CELL_VALUE, 37))

static func noise_texture() -> Texture2D:
	if _noise_tex == null:
		_noise_tex = ImageTexture.create_from_image(noise_image())
	return _noise_tex

static func new_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter("noise_tex", noise_texture())
	m.set_shader_parameter("noise2_tex", noise2_texture())
	m.set_shader_parameter("mat_tex", mat_texture())
	return m

## The floor material for a ground code on a map of theme `theme`.
static func floor_key(code: int, theme: String) -> String:
	if code == 0:
		return "t_" + theme if MATS.has("t_" + theme) else "t_stone"
	if code >= MapGenerator.G_BIOME and code < MapGenerator.G_BIOME + MapGenerator.BIOME_THEMES.size():
		return "t_" + str(MapGenerator.BIOME_THEMES[code - MapGenerator.G_BIOME])
	return "g%d" % code if MATS.has("g%d" % code) else "t_" + theme if MATS.has("t_" + theme) else "t_stone"

## The wall material for a ground code (what the wall is built of).
static func wall_key(code: int, theme: String) -> String:
	if code == 0:
		return "w_" + theme if MATS.has("w_" + theme) else "w_stone"
	if code >= MapGenerator.G_BIOME and code < MapGenerator.G_BIOME + MapGenerator.BIOME_THEMES.size():
		return "w_" + str(MapGenerator.BIOME_THEMES[code - MapGenerator.G_BIOME])
	return "wg%d" % code if MATS.has("wg%d" % code) else "wg2"

## The material key a cell is drawn with, the same choices MapView's flat drawing makes: free-standing props
## (trees, tents) stand on floor, ice is floor, lava is its own, other pits are pits.
static func cell_key(v: int, gc: int, theme: String, free_standing: bool) -> String:
	match v:
		EngineBase.WALL:
			return floor_key(gc, theme) if free_standing else wall_key(gc, theme)
		EngineBase.WATER:
			return "deep" if gc == MapGenerator.G_DEEP else "water"
		EngineBase.PIT:
			return "g18" if gc == MapGenerator.G_LAVA else "pit"
		_:
			return floor_key(gc, theme)

## Each cell's material (R) and flags (G: 1 difficult, 2 a prop stands there) for ground.gdshader.
static func index_image(st: Dictionary, cov: Dictionary) -> Image:
	var w: int = st.w
	var h: int = st.h
	var cells: PackedByteArray = st.cells
	var ground: PackedByteArray = st.get("ground", PackedByteArray())
	var has_ground := ground.size() == w * h
	var theme := str(st.get("theme", "stone"))
	var cache := {}
	var data := PackedByteArray()
	data.resize(w * h * 2)
	for y in h:
		for x in w:
			var i := y * w + x
			var v: int = cells[i]
			var gc: int = ground[i] if has_ground else 0
			var fs: bool = v == EngineBase.WALL and not cov.is_empty() and MapDecor.free_standing(cov, Vector2i(x, y))
			var ck := (v << 8 | gc) * 2 + (1 if fs else 0)
			var id: int
			if cache.has(ck):
				id = cache[ck]
			else:
				id = mat_id(cell_key(v, gc, theme, fs))
				cache[ck] = id
			data[i * 2] = id
			data[i * 2 + 1] = (1 if v == EngineBase.DIFFICULT else 0) | (2 if cov.has(Vector2i(x, y)) else 0)
	return Image.create_from_data(w, h, false, Image.FORMAT_RG8, data)

