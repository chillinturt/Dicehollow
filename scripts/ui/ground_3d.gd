extends Node3D
## The ground of the 3D view (MapStage3D): the map's squares as meshes, one set for each PIECE x PIECE piece of
## map. One square is one unit wide and 5 ft of height is one unit; x is east, z is south, y is up.
##
## Every square is flat at its own height (Adventure.chunk_heights; flat maps have none), with a face where the
## next one is lower. Walls are blocks, woods are trees, water is a see-through sheet over a bed, a pit is a hole.
## The surface patterns are the 2D map's own: the material table and pattern code of TerrainArt / ground.gdshader,
## so a ground code or theme added there shows here too. Grid, marks, fog and light come from small pictures
## holding one dot per square.
##
## It is built only from what the 2D map draws: a square never seen (hard fog) has no mesh at all, so nothing
## about it, not even its height, can be made out from any angle. Its neighbours fade to black towards it. (One thing
## is told of more than the squares in sight: a house or pond seen in part already stands at the height of the whole,
## see _level, or its floor would jump as more of it is seen.) Ground no longer known is taken away at once.
##
## refresh() finds the pieces whose squares changed; work() builds them, nearest first, a little each frame.
##
## The things on the map (furniture, doors, lamps, traps: Props3D, props_3d.gd) are part of their piece's meshes: one for
## the large ones, one for the clutter, which isn't drawn from far away. Door leaves are drawn apart, as they swing.
## A background picture lies on the ground as it does on the 2D map; one that is "on top" of the terrain is all there is
## to see there, so nothing is built of the terrain under it.
##
## Walls, trees and tall things open up where they would hide a creature or what is pointed at (look_past).

const PIECE := 20
const MapView2D := preload("res://scripts/ui/map_view.gd")
const FT := 0.2              # units per foot
const WALL_H := 2.0          # 10 ft
const HEDGE_H := 1.4
const PIT_DEPTH := 3.0
const NO_TOP := -9999.0      # a square never seen, or off the map
const STUMP := 0.12          # what is left of a wall with "low walls" on

const FLOOR := EngineBase.FLOOR
const WALL := EngineBase.WALL
const DIFFICULT := EngineBase.DIFFICULT
const WATER := EngineBase.WATER
const PIT := EngineBase.PIT

## What a wall square is made into.
enum {W_BLOCK, W_CRAG, W_HEDGE, W_TREE, W_RIDGE, W_THING}
## What a face is, for the shader.
enum {F_GROUND, F_SIDE, F_WALL_TOP, F_WALL_SIDE, F_BED, F_THING, F_WATER, F_PROP}
## What an F_PROP face carries in place of a material: it shows its square's marks, "low walls" squashes it.
const PROP_MARKED := 1
const PROP_TALL := 2
const Props3D := preload("res://scripts/ui/props_3d.gd")

const DX := [1, 0, -1, 0]
const DZ := [0, 1, 0, -1]
const NORMALS := [Vector3.RIGHT, Vector3.BACK, Vector3.LEFT, Vector3.FORWARD]

const TREE_PROPS := ["tree"]

var state: Dictionary = {}
var light := PackedByteArray()
var fog: Dictionary = {}
var fog_dm := false
var show_secrets := false
## Lamplight (Lights3D sets it): square -> the hues that fall on it, summed; alpha: how strong in all. And what dim and
## dark squares are drawn as at this hour.
var glow := {}
var glow_key := 0
var set_glow := Callable()         # called as the light is about to be laid out: it brings `glow` up to date
var dim_tint := Color(0.67, 0.68, 0.8)
var dark_tint := Color(0.32, 0.37, 0.53)
var low_walls := false
var plain := false             # even ground, not patterned (automatic quality on a slow device; or the Options switch)

var w := 0
var h := 0
var _ox := 0                       # the map's north-west square in the world
var _oy := 0
var _heights := PackedInt32Array() # feet, one per square; empty on a flat map
var _heights_key := 0
var _levels := PackedInt32Array()  # the same as drawn: ponds and buildings made level (see _level); empty when flat
var _levels_key := 0
var _known := PackedByteArray()    # 1 = drawn; empty = every square is
var _cov: Dictionary = {}          # props by square (MapDecor.covered), as the 2D map lays them
var _cov_piece: Dictionary = {}    # piece -> hash of the things in it and right beside it
var _props_in: Dictionary = {}     # piece -> the props whose north-west square is in it
var _wide_in: Dictionary = {}      # piece -> those of more than one square that reach into it
var glowing: Array = []            # the props that burn or glow (Props3D.GLOWS), for Lights3D
var _doors := {}                   # a door's square in the world -> {"open", "t": how far open it is drawn}
var _leaves := {}                  # the same -> [its leaves' MultiMesh, which one, where it hangs]
var _cov_key := 0
var _shining := {}                 # square -> the thing of the land that shines there (glowing fungus, a crystal, a flower)
var _cliffs: Array = []            # the great waterfalls' cliffs (Rect2i): rock, whatever wall the land around has
var _shade_key := 0
var _all_key := 0
var _kinds: Dictionary = {}        # (cell << 8 | ground) -> what the square looks like (see _look)
var _kinds_theme := ""

## piece (Vector2i) -> {"key": what it was built from, "node": Node3D}
var pieces: Dictionary = {}
var _todo: Dictionary = {}         # piece -> the key to build it with
var _filled := false               # every piece has been built once since the view opened
var pic: Texture2D                 # the background picture, or null
static var _pic_of: Texture2D     # the one _pic_far was made from
static var _pic_far: Texture2D
var pic_top := false               # it is drawn over the terrain: that isn't built
var show_hints := false            # the DM: the terrain under such a picture is tinted
var hint_tints: Array = []         # [[squares, colour]...] for it
var bars: MultiMeshInstance3D      # how whole damaged things are
var pebbles: MultiMeshInstance3D   # loose magic stones
var built := 0                     # pieces built so far, and the slowest one (tests and the speed check read them)
var slowest_usec := 0

var mat_ground: ShaderMaterial
var mat_water: ShaderMaterial
var _idx_img: Image
var _idx_tex: ImageTexture
var _idx_dirty := false
var _shade_tex: ImageTexture
var shade_img: Image               # what is in it: the light's colour / 1.3, and how well the square is in sight
var _mark_tex: ImageTexture        # tints on squares, and the colours of the frames around them
var _frame_tex: ImageTexture
var _marks_key := 0
static var _shader_ground: Shader
static var _shader_water: Shader
static var _noise: Array = []      # the two noise pictures, with smaller copies for far away
static var _trees: Array = []

func _init() -> void:
	_make_shaders()
	mat_ground = _material(_shader_ground)
	mat_water = _material(_shader_water)
	if _trees.is_empty():
		_trees = [_pine(), _oak()]
	bars = _small(BAR)
	pebbles = _small("")

# ---------------------------------------------------------------- the shader

## The spatial shader around ground.gdshader's pattern code (from its first helper down to fragment()).
const SHADER_HEAD := """
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D noise2_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D mat_tex : filter_nearest;
uniform sampler2D idx_tex : filter_nearest, repeat_disable;
uniform sampler2D shade_tex : filter_nearest, repeat_disable;
uniform sampler2D mark_tex : filter_nearest, repeat_disable;
uniform sampler2D frame_tex : filter_nearest, repeat_disable;
uniform ivec4 hover = ivec4(-1, -1, 0, 0);
uniform vec2 map_size = vec2(1.0, 1.0);
uniform vec2 origin = vec2(0.0, 0.0);
uniform float cell = 64.0;
uniform float blend_px = 13.0;
uniform vec4 grid_col = vec4(1.0, 1.0, 1.0, 0.1);
uniform float squash = 0.0;
uniform sampler2D pic_tex : filter_linear_mipmap, repeat_disable;
uniform vec4 pic_rect = vec4(0.0, 0.0, 1.0, 1.0);   // where the picture lies, in squares
uniform int pic_on = 0;                             // 1: under the terrain, 2: over it
uniform int past_n = 0;                             // what is looked past walls at: a point, and how wide (at its distance)
uniform vec4 past_at[24];
uniform vec3 eye = vec3(0.0);
uniform bool plain = false;   // even colours for the ground's patterns, on slow devices

// UV: the place on its own square (0..1). UV2.x: height above the foot of its wall. UV2.y: face * 256 + material.
// COLOR: a tint (F_THING: the colour itself; UV.x < 0.5 there is a tree's trunk, UV.y > 0.5 its leaves).
// F_PROP: COLOR is the colour, less alpha the more it glows; UV: the square it takes its light from, in the piece.
varying vec3 wpos;
varying vec3 wnrm;
varying vec2 root;   // where a tree stands: it is as light as its own square, crown and all

void vertex() {
	int face_v = int(UV2.y / 256.0);
	VERTEX.y -= UV2.x * (face_v == 7 && (int(UV2.y + 0.5) & 2) == 0 ? 0.0 : squash);
	if (face_v == 5 && UV.y > 0.5 && squash > 0.0) {
		VERTEX *= 0.0;   // low walls: the crown goes, the stump stays
	}
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	root = (MODEL_MATRIX * vec4(face_v == 7 ? vec3(UV.x, 0.0, UV.y) : vec3(0.0), 1.0)).xz;
}
"""
const SHADER_TAIL := """
vec3 pattern(int id, vec2 p, vec2 loc) {
	return plain ? mix(M(id, 0).rgb, M(id, 1).rgb, 0.5) : shade(id, p, loc);
}

bool hovered(ivec2 c) {
	return c.x >= hover.x && c.y >= hover.y && c.x < hover.x + hover.z && c.y < hover.y + hover.w;
}

bool off_map(ivec2 c) {
	return c.x < 0 || c.y < 0 || c.x >= int(map_size.x) || c.y >= int(map_size.y);
}

// The light at a point of the map, eased from square to square: its colour, and (a) how well the place is in sight (1:
// now, less: remembered). Squares never seen (a = 0) are left out: they neither darken their neighbours nor tell of
// the light there.
vec4 light_at(vec2 p) {
	vec2 q = p - 0.5;
	ivec2 b = ivec2(floor(q));
	vec2 f = q - vec2(b);
	vec2 g = smoothstep(vec2(0.2), vec2(0.8), f);
	vec4 sum = vec4(0.0);
	vec2 all = vec2(0.0);
	for (int k = 0; k < 4; k++) {
		ivec2 o = ivec2(k & 1, k >> 1);
		vec4 t = texelFetch(shade_tex, clampc(b + o), 0);
		if (t.a < 0.004) continue;
		vec2 w = vec2((o.x == 1 ? f.x : 1.0 - f.x) * (o.y == 1 ? f.y : 1.0 - f.y), (o.x == 1 ? g.x : 1.0 - g.x) * (o.y == 1 ? g.y : 1.0 - g.y));
		sum += t * vec4(vec3(w.x), w.y);
		all += w;
	}
	return all.x > 0.0001 && all.y > 0.0001 ? sum / vec4(vec3(all.x), all.y) * vec4(vec3(1.3), 1.0) : vec4(0.0);
}

bool unseen(ivec2 c) {
	return !off_map(c) && texelFetch(shade_tex, c, 0).a < 0.004;
}

// The lines around framed squares: along the sides where the next square isn't framed alike.
vec4 frame_at(ivec2 c, vec2 f, vec2 fw) {
	ivec2 ox = ivec2(f.x < 0.5 ? -1 : 1, 0);
	ivec2 oy = ivec2(0, f.y < 0.5 ? -1 : 1);
	vec2 ln = 1.0 - smoothstep(vec2(0.04), vec2(0.04) + fw * 1.3, min(f, 1.0 - f));
	vec4 o = vec4(0.0);
	vec4 me = texelFetch(frame_tex, clampc(c), 0);
	if (me.a > 0.01) {
		bool ex = off_map(c + ox) || texelFetch(frame_tex, clampc(c + ox), 0) != me;
		bool ey = off_map(c + oy) || texelFetch(frame_tex, clampc(c + oy), 0) != me;
		o = vec4(me.rgb, me.a * max(ex ? ln.x : 0.0, ey ? ln.y : 0.0));
	}
	if (hovered(c)) {
		float a = 0.8 * max(hovered(c + ox) ? 0.0 : ln.x, hovered(c + oy) ? 0.0 : ln.y);
		if (a > o.a) o = vec4(1.0, 1.0, 1.0, a);
	}
	return o;
}

// Whether a point of something tall is in the way of what is looked past it at: it is left out, thinning at the edge.
bool in_the_way(vec2 at) {
	float keep = 1.0;
	for (int k = 0; k < past_n; k++) {
		vec3 d = past_at[k].xyz - eye;
		float far = length(d);
		d /= far;
		vec3 q = wpos - eye;
		float t = dot(q, d);
		if (t > 0.0 && t < far - 0.35) keep = min(keep, smoothstep(0.7, 1.15, length(q - d * t) * far / (t * past_at[k].w)));
	}
	if (keep >= 1.0) return false;
	ivec2 b = ivec2(at) & ivec2(3);
	int m = (b.x ^ b.y) & 1;   // a 4 x 4 screen of dots
	int n = ((b.x ^ b.y) >> 1) & 1;
	return keep < (float(m * 8 + (b.y & 1) * 4 + n * 2 + ((b.y >> 1) & 1)) + 0.5) / 16.0;
}

vec3 pictured(vec3 col, float terrain) {
	vec2 q = (wpos.xz - wnrm.xz * 0.02 - pic_rect.xy) / pic_rect.zw;
	bool in_it = q.x >= 0.0 && q.y >= 0.0 && q.x < 1.0 && q.y < 1.0;
	return mix(in_it ? texture(pic_tex, q).rgb : vec3(0.043, 0.035, 0.063), col, terrain);
}

void fragment() {
	int packed = int(UV2.y + 0.5);
	int face = packed / 256;
	int id = packed - face * 256;
	if (past_n > 0 && !IN_SHADOW_PASS && UV2.x > 0.2 && (face == 2 || face == 3 || face == 5 || face == 7) && in_the_way(FRAGCOORD.xy)) {
		discard;
	}
	vec3 inside = wpos - wnrm * 0.5;
	vec2 wp = (wpos.xz + origin) * cell;
	vec2 suv = inside.xz;
	vec3 col;
	float glow = 0.0;
	float edge = 1.0;      // 0: as black as what has never been seen, which is beyond it
	vec4 mk = vec4(0.0);   // the square's tint, and the frame's line here
	vec4 ln2 = vec4(0.0);
	vec2 fw2 = fwidth(wpos.xz);
	if (face == 5) {
		// Trees and stand-ins: their own colour, leafy or rough.
		float n = N(vec2(wp.x + wp.y, wpos.y * cell + wp.y * 0.5), 0.5).g;
		col = UV.x < 0.5 ? vec3(0.27, 0.19, 0.12) : COLOR.rgb;
		col *= 0.72 + 0.56 * n;
		suv = UV.x < 0.5 || UV.y > 0.5 ? root : wpos.xz;
		glow = clamp(1.0 - COLOR.a, 0.0, 1.0);
	} else if (face == 7) {
		// Furniture and the like: its own colours, a little rough.
		col = COLOR.rgb * (0.86 + 0.28 * N(vec2(wp.x + wp.y * 0.6, wpos.y * cell + wp.y * 0.4), 0.7).g);
		suv = root;
		glow = clamp(1.0 - COLOR.a, 0.0, 1.0);
		if ((id & 1) == 1) {
			// What fills its square (a door) takes on its square's marks, or it would hide them.
			ivec2 c = clampc(ivec2(floor(inside.xz)));
			mk = texelFetch(mark_tex, c, 0);
			vec4 fr = texelFetch(frame_tex, c, 0);
			mk = vec4(mix(mk.rgb, fr.rgb, step(0.01, fr.a)), max(mk.a, fr.a * 0.45));
			if (hovered(c)) mk = vec4(mix(mk.rgb, vec3(1.0), 0.4), max(mk.a, 0.25));
		}
	} else if (face == 1 || face == 3) {
		// Upright faces: the pattern runs along the face and up it.
		float along = abs(wnrm.x) > 0.5 ? wp.y : wp.x;
		vec2 q = vec2(along, -wpos.y * cell);
		col = pattern(id, q, fract(q / cell)) * COLOR.rgb;
		if (pic_on > 0) col = pictured(col, 0.8);
		if (unseen(ivec2(floor(wpos.xz + wnrm.xz * 0.5)))) edge = 0.0;
	} else {
		ivec2 c = ivec2(floor(wpos.xz - UV + 0.5));
		vec2 f = UV;
		vec2 lp = f * cell;
		col = pattern(id, wp, f);
		int grp = group_of(id);
		if (face == 0 && grp > 0) {
			// Natural floors reach into each other with a ragged edge (as on the 2D map).
			int dx = f.x < 0.5 ? -1 : 1;
			int dy = f.y < 0.5 ? -1 : 1;
			float ex = f.x < 0.5 ? lp.x : cell - lp.x;
			float ey = f.y < 0.5 ? lp.y : cell - lp.y;
			float pr = prio_of(id);
			float wob = blend_px * (0.35 + 1.3 * N(wp + vec2(5.0, 9.0), 0.35).r);
			float best = 0.0;
			int bid = id;
			for (int k = 0; k < 3; k++) {
				ivec2 o = k == 0 ? ivec2(dx, 0) : (k == 1 ? ivec2(0, dy) : ivec2(dx, dy));
				ivec2 nc = c + o;
				if (nc.x < 0 || nc.y < 0 || nc.x >= int(map_size.x) || nc.y >= int(map_size.y)) continue;
				int nid = mat_at(nc);
				if (nid == id || group_of(nid) != grp || prio_of(nid) <= pr) continue;
				float d = k == 0 ? ex : (k == 1 ? ey : length(vec2(ex, ey)));
				float wg = 1.0 - smoothstep(wob - 2.0, wob + 2.0, d);
				if (wg > best) { best = wg; bid = nid; }
			}
			if (best > 0.0) col = mix(col, pattern(bid, wp, f), best);
		}
		if (face != 4) {
			for (int k = 0; k < 4; k++) {
				ivec2 o = k == 0 ? ivec2(1, 0) : (k == 1 ? ivec2(-1, 0) : (k == 2 ? ivec2(0, 1) : ivec2(0, -1)));
				if (unseen(c + o)) edge *= smoothstep(0.0, 0.2, o.x > 0 ? 1.0 - f.x : (o.x < 0 ? f.x : (o.y > 0 ? 1.0 - f.y : f.y)));
			}
		}
		if (face == 0 || face == 6) {
			// Soft shade at the foot of a wall, foam along a shore.
			for (int k = 0; k < 4; k++) {
				ivec2 o = k == 0 ? ivec2(1, 0) : (k == 1 ? ivec2(-1, 0) : (k == 2 ? ivec2(0, 1) : ivec2(0, -1)));
				int nid = mat_at(c + o);
				float d = o.x > 0 ? cell - lp.x : (o.x < 0 ? lp.x : (o.y > 0 ? cell - lp.y : lp.y));
				if (is_wall(nid)) {
					col *= 1.0 - smoothstep(16.0, 0.0, d) * 0.3;
				} else if (face == 6 && nid > 0 && pat_of(nid) != 12) {
					float fw = 6.0 + 4.0 * N(wp + vec2(TIME * 5.0, 0.0), 0.3).r;
					col = mix(col, vec3(0.85, 0.92, 0.95), smoothstep(fw, 0.0, d) * 0.5);
				}
			}
		}
		if (face == 0 && (flags_at(c) & 1) == 1) {
			// Difficult ground: darker, with loose stones (none under furniture, none on ice).
			col *= 0.88;
			if ((flags_at(c) & 2) == 0 && pat_of(id) != 8) {
				vec4 r = N(wp + vec2(31.0, 57.0), 0.4);
				float stone = smoothstep(0.5, 0.4, r.b) * step(0.6, r.a);
				vec3 sc = mix(M(id, 1).rgb, vec3(0.55, 0.52, 0.5), 0.35) * (0.8 + clamp(bevel(wp + vec2(31.0, 57.0), 0.4) * 4.0, -0.3, 0.4));
				col = mix(col, sc, stone);
			}
		}
		if (face == 4) {
			col *= COLOR.rgb;
		}
		if (pic_on == 2) {
			col = pictured(col, 0.0);
		} else if (pic_on == 1) {
			// As much of the terrain as the 2D map lets show over a picture; plain floor not at all.
			col = pictured(col, face == 6 ? 0.45 : (face == 0 && (flags_at(c) & 4) == 4 ? 0.0 : 0.55));
		}
		if (pat_of(id) == 11 && pic_on < 2) {
			glow = 1.0;
		}
		if (face == 0 || face == 6) {
			// Grid lines, a pixel or so wide at any distance, gone where they would crowd.
			vec2 g = min(f, 1.0 - f);
			vec2 ln = 1.0 - smoothstep(vec2(0.006), vec2(0.006) + fw2 * 1.2, g);
			float line = max(ln.x, ln.y) * (1.0 - smoothstep(0.12, 0.3, max(fw2.x, fw2.y)));
			col = mix(col, grid_col.rgb, line * grid_col.a);
		}
		if (face != 4) {
			mk = texelFetch(mark_tex, clampc(c), 0);
			ln2 = frame_at(c, f, fw2);
		}
	}
	// (GL Compatibility draws colours as they are: no conversion, so a lit square matches the 2D map's.)
	// Sunlit ground is drawn a little brighter than there: snow and pale sand are held back, or they burn out to white.
	col /= 1.0 + 0.3 * smoothstep(0.45, 0.85, max(col.r, max(col.g, col.b))) * (1.0 - glow);
	vec4 lit = light_at(suv);
	// What glows needs no light to be seen by. What is only remembered has lost some of its colour.
	col *= max(lit.rgb, vec3(glow));
	float past = 1.0 - smoothstep(0.42, 0.75, lit.a);
	col = mix(col, vec3(dot(col, vec3(0.299, 0.587, 0.114))) * vec3(0.96, 0.98, 1.08), 0.5 * past);
	col *= lit.a;
	// Even the darkest square that is known can be told from one that isn't.
	col += vec3(0.024, 0.021, 0.05) * (1.0 - lit.a * min(1.0, lit.g * 0.8 + glow)) * step(0.004, lit.a);
	glow *= lit.a;
	// Marks lie over fog and darkness, as on the 2D map.
	col = mix(mix(col, mk.rgb, mk.a), ln2.rgb, ln2.a);
	glow = max(glow, max(mk.a * 0.45, ln2.a * 0.9));
	ALBEDO = col * (1.0 - 0.6 * glow) * edge;
	EMISSION = col * glow * 0.7 * edge + vec3(0.0614, 0.0548, 0.0783) * (1.0 - edge);   // (comes out as the background: this renderer darkens the darkest colours)
#ifdef SHEET
	ALPHA = 0.8;
	ROUGHNESS = 0.35;
	SPECULAR = 0.3;
#else
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
#endif
}
"""

static func _make_shaders() -> void:
	if _shader_ground != null:
		return
	var src: String = TerrainArt.SHADER.code
	var a := src.find("vec4 N(")
	var b := src.find("void fragment()")
	var body := src.substr(a, b - a)
	_shader_ground = Shader.new()
	_shader_ground.code = "shader_type spatial;\nrender_mode cull_back;\n" + SHADER_HEAD + body + SHADER_TAIL
	_shader_water = Shader.new()
	_shader_water.code = "shader_type spatial;\nrender_mode blend_mix, depth_draw_never, cull_back, shadows_disabled;\n#define SHEET\n" + SHADER_HEAD + body + SHADER_TAIL
	for img: Image in [TerrainArt.noise_image().duplicate(), TerrainArt.noise2_image().duplicate()]:
		img.generate_mipmaps()
		_noise.append(ImageTexture.create_from_image(img))

func _material(sh: Shader) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("noise_tex", _noise[0])
	m.set_shader_parameter("noise2_tex", _noise[1])
	m.set_shader_parameter("mat_tex", TerrainArt.mat_texture())
	return m

func _param(what: String, v) -> void:
	mat_ground.set_shader_parameter(what, v)
	mat_water.set_shader_parameter(what, v)

# ---------------------------------------------------------------- what changed

## Bring everything up to date with the state, light and fog: find the pieces to build again (work() builds them)
## and redo the light-and-fog picture.
func refresh() -> void:
	if state.is_empty():
		return
	var nw: int = state.w
	var nh: int = state.h
	var strm = state.get("stream", null)
	var nox := int(strm.get("ox", 0)) if strm is Dictionary else 0
	var noy := int(strm.get("oy", 0)) if strm is Dictionary else 0
	if not _known.is_empty() and (nw != w or nh != h):
		_known = _refit(_known, Vector2i(nw, nh), Vector2i(_ox - nox, _oy - noy))
	if nw != w or nh != h or _idx_img == null or _idx_img.get_size() != Vector2i(nw, nh):
		w = nw
		h = nh
		_size_pictures()
	_ox = nox
	_oy = noy
	_param("map_size", Vector2(w, h))
	_param("origin", Vector2(posmod(_ox, 4096), posmod(_oy, 4096)))
	_param("squash", 1.0 - STUMP if low_walls else 0.0)
	_param("grid_col", _grid_color())
	_param("plain", plain or not TerrainArt.enabled())
	pic = CharacterStore.bg_texture(str(state.get("bg", "")))
	pic_top = pic != null and bool(state.get("bg_top", false))
	_param("pic_on", 0 if pic == null else (2 if pic_top else 1))
	if pic != null:
		if pic != _pic_of:
			_pic_of = pic
			var img := pic.get_image()
			img.generate_mipmaps()   # it is seen from far off here
			_pic_far = ImageTexture.create_from_image(img)
		var pr := BgAlign.effective_rect(state)
		_param("pic_tex", _pic_far)
		_param("pic_rect", Vector4(pr.position.x, pr.position.y, pr.size.x, pr.size.y))
	_read_heights(strm)
	_read_cliffs(strm)
	_read_things()
	_level()
	_hints()
	# Never-seen squares (hard fog, not the DM's own screen) aren't built. A fog that doesn't fit the map shows nothing.
	var knew := _known
	_known = PackedByteArray()
	if not fog.is_empty() and not fog_dm and str(fog.mode) == "hard":
		_known = fog.explored
		if _known.size() != w * h:
			_known = PackedByteArray()
			_known.resize(w * h)
	_forget(knew)
	if set_glow.is_valid():
		set_glow.call()
	_shade()
	_sync_small()
	var ground: PackedByteArray = state.get("ground", PackedByteArray())
	var all := hash([w, h, _ox, _oy, state.cells, ground, _known, _cov_key, _levels_key, state.get("theme", "stone"), pic_top])
	if all == _all_key:
		return
	_all_key = all
	_find_changed(ground)

func _find_changed(ground: PackedByteArray) -> void:
	var cells: PackedByteArray = state.cells
	var theme := str(state.get("theme", "stone"))
	var pw := ceili(float(w) / PIECE)
	var ph := ceili(float(h) / PIECE)
	for ck: Vector2i in pieces.keys():
		if ck.x < 0 or ck.y < 0 or ck.x >= pw or ck.y >= ph:
			pieces[ck].node.queue_free()
			pieces.erase(ck)
	for ck: Vector2i in _todo.keys():
		if ck.x < 0 or ck.y < 0 or ck.x >= pw or ck.y >= ph:
			_todo.erase(ck)
	for py in ph:
		for px in pw:
			var ck := Vector2i(px, py)
			# A piece depends on its own squares and the ring around them.
			var x0 := maxi(0, px * PIECE - 1)
			var x1 := mini(w, (px + 1) * PIECE + 1)
			var parts: Array = [theme, x1 - x0, w - px * PIECE < PIECE + 1, h - py * PIECE < PIECE + 1, px == 0, py == 0,
				_heights.is_empty(), _ox + px * PIECE, _oy + py * PIECE, _cov_piece.get(ck, 0), pic_top]
			if not _known.is_empty():
				for p in _wide_in.get(ck, []):
					for y in range(int(p.y), int(p.y) + int(p.get("h", 1))):
						for x in range(int(p.x), int(p.x) + int(p.get("w", 1))):
							parts.append(seen(x, y))
			for y in range(maxi(0, py * PIECE - 1), mini(h, (py + 1) * PIECE + 1)):
				var a := y * w + x0
				var b := y * w + x1
				parts.append(cells.slice(a, b))
				if not _levels.is_empty():
					parts.append(_levels.slice(a, b))
				if ground.size() == w * h:
					parts.append(ground.slice(a, b))
				if not _known.is_empty():
					parts.append(_known.slice(a, b))
			var key := hash(parts)
			if pieces.has(ck) and pieces[ck].key == key:
				_todo.erase(ck)
			else:
				_todo[ck] = key
	if _todo.size() > 4 and _todo.size() * 2 > pw * ph:
		_filled = false   # another map, or all of it changed: not one piece a frame, or it would show in patches

## A picture of the map's squares (a byte each) for the map grown to `size`, `by` squares of it to the west and north.
func _refit(what: PackedByteArray, size: Vector2i, by: Vector2i) -> PackedByteArray:
	var img := Image.create_from_data(w, h, false, Image.FORMAT_L8, what)
	var out := Image.create(size.x, size.y, false, Image.FORMAT_L8)
	out.blit_rect(img, Rect2i(0, 0, w, h), by)
	return out.get_data()

## Take away at once the pieces that show ground no longer known (another map, the DM's fog painted back, the DM looking
## as the players do): they are built again without it when their turn comes.
func _forget(knew: PackedByteArray) -> void:
	if _known.is_empty() or _known == knew:
		return
	var all := knew.size() != _known.size()
	for ck: Vector2i in pieces.keys():
		var lost := all
		if not lost:
			var x0 := ck.x * PIECE
			var x1 := mini(w, x0 + PIECE)
			if x0 >= w or ck.x < 0 or ck.y < 0:
				continue   # a piece past the edge of a map that has just lost ground there: _find_changed takes it away
			for y in range(ck.y * PIECE, mini(h, (ck.y + 1) * PIECE)):
				var a := knew.slice(y * w + x0, y * w + x1)
				var b := _known.slice(y * w + x0, y * w + x1)
				if a == b:
					continue
				for i in a.size():
					if a[i] and not b[i]:
						lost = true
						break
				if lost:
					break
		if lost:
			pieces[ck].node.visible = false
			pieces[ck].node.queue_free()
			pieces.erase(ck)
			_idx_img.fill_rect(Rect2i(ck * PIECE, Vector2i(PIECE, PIECE)).intersection(Rect2i(0, 0, w, h)), Color(0, 0, 0))
			_idx_dirty = true
			_all_key = 0
			_filled = false

## The map grew to the west or north by `d` squares: the pieces keep their place in the world.
func shift(d: Vector2i) -> void:
	if posmod(d.x, PIECE) != 0 or posmod(d.y, PIECE) != 0:
		for ck in pieces:
			pieces[ck].node.queue_free()
		pieces.clear()
		return
	var by := d / PIECE
	var moved := {}
	for ck: Vector2i in pieces:
		var nk := ck + by
		pieces[ck].node.position = Vector3(nk.x * PIECE, 0, nk.y * PIECE)
		moved[nk] = pieces[ck]
	pieces = moved
	_todo.clear()
	bars.position += Vector3(d.x, 0, d.y)
	pebbles.position += Vector3(d.x, 0, d.y)
	# The picture of materials moves too; its new edge is filled in as the new pieces are built.
	var img := Image.create(w + maxi(0, d.x), h + maxi(0, d.y), false, Image.FORMAT_RG8)
	if _idx_img != null:
		img.blit_rect(_idx_img, Rect2i(Vector2i.ZERO, _idx_img.get_size()), d)
		_idx_img = img
		_idx_dirty = true

## Build pieces for up to `usec`, the ones nearest `near` first: at least one, and just one once the first fill of
## the map is over (a growing map or fresh ground seen on a walk never costs a frame more than one piece).
func work(near: Vector2, usec: int) -> void:
	if _todo.is_empty():
		_filled = _filled or not pieces.is_empty()
	else:
		var t0 := Time.get_ticks_usec()
		while not _todo.is_empty():
			var best := Vector2i.ZERO
			var bd := INF
			for ck: Vector2i in _todo:
				var d := (Vector2(ck * PIECE) + Vector2.ONE * PIECE * 0.5).distance_squared_to(near)
				if d < bd:
					bd = d
					best = ck
			var t1 := Time.get_ticks_usec()
			_build(best, _todo[best])
			slowest_usec = maxi(slowest_usec, Time.get_ticks_usec() - t1)
			built += 1
			_todo.erase(best)
			if _filled or Time.get_ticks_usec() - t0 >= usec:
				break
		_filled = _filled or _todo.is_empty()
	if _idx_dirty:
		_idx_dirty = false
		if _idx_tex != null and Vector2i(_idx_tex.get_size()) == _idx_img.get_size():
			_idx_tex.update(_idx_img)
		else:
			_idx_tex = ImageTexture.create_from_image(_idx_img)
			_param("idx_tex", _idx_tex)

func set_plain(on: bool) -> void:
	plain = on
	_param("plain", plain or not TerrainArt.enabled())

func busy() -> bool:
	return not _todo.is_empty()

func _size_pictures() -> void:
	var img := Image.create(w, h, false, Image.FORMAT_RG8)
	if _idx_img != null:
		img.blit_rect(_idx_img, Rect2i(0, 0, mini(w, _idx_img.get_width()), mini(h, _idx_img.get_height())), Vector2i.ZERO)
	_idx_img = img
	_idx_dirty = true
	_mark_tex = ImageTexture.create_from_image(Image.create(w, h, false, Image.FORMAT_RGBA8))
	_param("mark_tex", _mark_tex)
	_frame_tex = ImageTexture.create_from_image(Image.create(w, h, false, Image.FORMAT_RGBA8))
	_param("frame_tex", _frame_tex)
	_marks_key = 0
	_shade_tex = null
	_shade_key = 0

func _grid_color() -> Color:
	var gs := BgAlign.clean_style(state.get("grid_style", {}))
	if not gs.is_empty():
		return Color(Color(gs.color), gs.alpha) if gs.show else Color(0, 0, 0, 0)
	var th: Dictionary = MapView2D.THEMES.get(state.get("theme", "stone"), {})
	if pic != null:
		return Color(1, 1, 1, 0.22)
	var g: Color = th.get("grid", Color(1, 1, 1, 0.06))
	return Color(g, minf(1.0, g.a * 2.0))

## Each square's height in feet, row by row (a flat map has none).
func _read_heights(strm) -> void:
	if not strm is Dictionary or not Adventure.landforms_on(strm):
		_heights = PackedInt32Array()
		_heights_key = 0
		return
	var key := hash([_ox, _oy, w, h, strm.get("set", {}).get("seed", 0), strm.get("home", null), strm.get("start", null), Adventure.gen(strm)])
	if key == _heights_key:
		return
	_heights_key = key
	var out := PackedInt32Array()
	var cx0 := floori(float(_ox) / PIECE)
	var cx1 := floori(float(_ox + w - 1) / PIECE)
	for y in h:
		var wy := _oy + y
		var cy := floori(float(wy) / PIECE)
		var row := PackedInt32Array()
		for cx in range(cx0, cx1 + 1):
			var hs: PackedInt32Array = Adventure.chunk_heights(strm, Vector2i(cx, cy))
			var r0 := (wy - cy * PIECE) * PIECE
			row.append_array(hs.slice(r0, r0 + PIECE))
		var a := _ox - cx0 * PIECE
		out.append_array(row.slice(a, a + w))
	_heights = out

## A waterfall's cliff is rock in any land; in the woods its walls would be trees.
func _read_cliffs(strm) -> void:
	_cliffs = []
	if not strm is Dictionary or not Landmarks.on(strm):
		return
	for l in Landmarks.near(strm, Vector2i(floori((_ox + w * 0.5) / PIECE), floori((_oy + h * 0.5) / PIECE)), 1):
		if str(l.kind) == "waterfall":
			_cliffs.append(Rect2i(int(l.ck[0]) * PIECE - _ox, int(l.ck[1]) * PIECE + 1 - _oy, PIECE * 2, 10))

## Heights as drawn. The land rises in 5 ft steps straight through its ponds and houses; drawn like that they would
## be stairs of water and floors broken in two. So a stretch of water standing across one step lies level, at its
## lowest bank (a river that drops further keeps its steps, as rapids), and a building stands level, at the height
## most of it is on. Only the picture: the land's heights are the same for everyone.
const LEVEL_WATER := 5     # feet of difference still drawn level
const LEVEL_BUILT := 20
func _level() -> void:
	if _heights.is_empty():
		_levels = PackedInt32Array()
		_levels_key = 0
		return
	var ground: PackedByteArray = state.get("ground", PackedByteArray())
	var key := hash([_heights_key, _cov_key, state.cells, ground, state.get("theme", "stone")])
	if key == _levels_key:
		return
	_levels_key = key
	_levels = _heights.duplicate()
	var cells: PackedByteArray = state.cells
	var n := w * h
	var kind := PackedByteArray()   # 1 water, 2 part of a building
	kind.resize(n)
	var built_as := {}
	for i in n:
		var v: int = cells[i]
		if v == WATER:
			kind[i] = 1
			continue
		var gc: int = ground[i] if ground.size() == n else 0
		var k := v << 8 | gc
		if not built_as.has(k):
			var look := _look(v, gc)
			var pat: int = TerrainArt.MATS[TerrainArt.cell_key(v, gc, _kinds_theme, false)][0]
			built_as[k] = look[1] == W_BLOCK if v == WALL else v != PIT and pat in [TerrainArt.P_PLANK, TerrainArt.P_RUG, TerrainArt.P_STRAW, TerrainArt.P_FLAG]
		if built_as[k]:
			kind[i] = 2
	for c: Vector2i in _cov:
		if str(_cov[c].k) in ["door_obj", "door_open", "weak_wall", "cracked_wall", "secret_door"] and c.x >= 0 and c.y >= 0 and c.x < w and c.y < h:
			kind[c.y * w + c.x] = 2
	for start in n:
		var k: int = kind[start]
		if k == 0:
			continue
		var part := PackedInt32Array([start])
		kind[start] = 0
		var at := 0
		var lo := 1 << 20
		var hi := -(1 << 20)
		var count := {}
		while at < part.size():
			var i := part[at]
			at += 1
			var ft := _heights[i]
			lo = mini(lo, ft)
			hi = maxi(hi, ft)
			count[ft] = count.get(ft, 0) + 1
			var x := i % w
			if x > 0 and kind[i - 1] == k:
				kind[i - 1] = 0
				part.append(i - 1)
			if x < w - 1 and kind[i + 1] == k:
				kind[i + 1] = 0
				part.append(i + 1)
			if i >= w and kind[i - w] == k:
				kind[i - w] = 0
				part.append(i - w)
			if i < n - w and kind[i + w] == k:
				kind[i + w] = 0
				part.append(i + w)
		if k == 1:
			var flat_ := hi - lo <= LEVEL_WATER
			var low := 1 << 20
			for i in part:
				var b := _bank_ft(i % w, i / w)
				_levels[i] = b
				low = mini(low, b)
			if flat_:
				for i in part:
					_levels[i] = low
		elif hi > lo and hi - lo <= LEVEL_BUILT:
			var best := lo
			for ft in count:
				if count[ft] > count[best]:
					best = ft
			for i in part:
				_levels[i] = best

## The lowest ground on and around a square: water never stands above a bank beside it.
func _bank_ft(x: int, y: int) -> int:
	var lo := 1 << 20
	for ny in range(maxi(0, y - 1), mini(h, y + 2)):
		for nx in range(maxi(0, x - 1), mini(w, x + 2)):
			lo = mini(lo, _heights[ny * w + nx])
	return lo

const SHINING := ["glowcap", "crystal", "glowflower"]
## The things on the map, laid out as the 2D map does (a secret door nobody has found is a plain wall there too).
func _read_things() -> void:
	var props: Array = MapObjects.as_props(state.get("objects", []), show_secrets, state)
	if not pic_top:
		props = state.get("props", []) + props
	var key := hash([props, w, h, hash(state.cells)])
	if key == _cov_key:
		return
	_cov_key = key
	_shining = {}
	for p: Dictionary in state.get("props", []):
		if str(p.k) in SHINING:
			_shining[Vector2i(int(p.x), int(p.y))] = str(p.k)
	if not _shining.is_empty():   # their light is a lamp to the rules: here the thing itself shines
		props = props.filter(func(p): return str(p.k) != "lamp" or not _shining.has(Vector2i(int(p.x), int(p.y))))
	_cov = MapDecor.covered(props) if not props.is_empty() else {}
	_cov_piece = {}
	_props_in = {}
	_wide_in = {}
	glowing = []
	for p: Dictionary in props:
		var at := Vector2i(int(p.x), int(p.y))
		var size := Vector2i(int(p.get("w", 1)), int(p.get("h", 1)))
		if not Rect2i(0, 0, w, h).intersects(Rect2i(at, size)):
			continue
		var k := str(p.k)
		if Props3D.GLOWS.has(k):
			glowing.append(p)
		# Known by its place in the world, so a map that grows west or north doesn't build it all again.
		var it := hash([at + Vector2i(_ox, _oy), size, k, p.get("vert"), p.get("iron"), p.get("window"), p.get("locked"), p.get("hidden"), p.get("color"), p.get("loaded"), p.get("foe")])
		var home := at.clamp(Vector2i.ZERO, Vector2i(w - 1, h - 1)) / PIECE
		if not _props_in.has(home):
			_props_in[home] = []
		_props_in[home].append(p)
		# It counts for the squares around it too: they turn to face it, or show a wall's face behind it.
		var a := (at - Vector2i.ONE).clamp(Vector2i.ZERO, Vector2i(w - 1, h - 1)) / PIECE
		var b := (at + size).clamp(Vector2i.ZERO, Vector2i(w - 1, h - 1)) / PIECE
		for cy in range(a.y, b.y + 1):
			for cx in range(a.x, b.x + 1):
				var ck := Vector2i(cx, cy)
				_cov_piece[ck] = hash([_cov_piece.get(ck, 0), it])
				if size != Vector2i.ONE:
					if not _wide_in.has(ck):
						_wide_in[ck] = []
					_wide_in[ck].append(p)

## The terrain under a picture that is drawn over it, for the DM's eyes: tints on its squares (as on the 2D map).
func _hints() -> void:
	hint_tints = []
	if not pic_top or not show_hints:
		return
	var by := {}
	for i in state.cells.size():
		var v: int = state.cells[i]
		if v != FLOOR:
			if not by.has(v):
				by[v] = []
			by[v].append(Vector2i(i % w, i / w))
	for v in by:
		if MapView2D.HINT_COLORS.has(v):
			hint_tints.append([by[v], Color(MapView2D.HINT_COLORS[v], 0.3)])

## The light-and-fog picture: what colour the light on each square is, and how well it is in sight. As bright as the 2D
## map's layers draw it; dim and dark squares in the hour's colours, those near a lamp in the lamp's.
func _shade() -> void:
	var key := hash([w, h, fog, fog_dm, light, glow_key, dim_tint, dark_tint])
	if key == _shade_key:
		return
	_shade_key = key
	var n := w * h
	var px := PackedInt32Array()
	px.resize(n)
	var lit := light.size() == n
	var lut: Array = []   # by light level, then in sight, out of sight, never seen
	for lv in 3:
		var t: Color = [dark_tint, dim_tint, Color.WHITE][lv]
		for sight in SIGHTS[1 if fog_dm else 0]:
			lut.append(_dot(t, sight))
	if fog.is_empty():
		px.fill(lut[6])
		if lit:
			for i in n:
				px[i] = lut[light[i] * 3]
	else:
		var vis: PackedByteArray = fog.visible
		var known: PackedByteArray = fog.explored
		var hard := str(fog.mode) == "hard"
		if vis.size() != n:
			px.fill(lut[6] if fog_dm else 0)
		else:
			for i in n:
				px[i] = lut[(light[i] * 3 if lit else 6) + (0 if vis[i] else (2 if hard and not known[i] else 1))]
	if lit:
		for i: int in glow:
			var a := px[i] >> 24 & 255
			if a == 0 or light[i] == 0:
				continue
			var g: Color = glow[i]
			var base := dim_tint if light[i] == 1 else Color.WHITE
			var k := minf(1.0, g.a * 1.4)
			var hue := Color(g.r / g.a, g.g / g.a, g.b / g.a)
			px[i] = _dot(base.lerp(hue * (0.78 + 0.22 * k) if light[i] == 1 else hue, k), a / 255.0)
	shade_img = Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, px.to_byte_array())
	if _shade_tex == null:
		_shade_tex = ImageTexture.create_from_image(shade_img)
		_param("shade_tex", _shade_tex)
	else:
		_shade_tex.update(shade_img)

## How bright squares in sight, out of sight and never seen are drawn: the players' screens, the DM's.
const SIGHTS := [[1.0, 0.42, 0.0], [1.0, 0.78, 0.55]]

static func _dot(c: Color, a: float) -> int:
	if a <= 0.0:
		return 0   # never seen: not even its light is told
	return clampi(roundi(c.r / 1.3 * 255.0), 0, 255) | clampi(roundi(c.g / 1.3 * 255.0), 0, 255) << 8 | clampi(roundi(c.b / 1.3 * 255.0), 0, 255) << 16 | clampi(roundi(a * 255.0), 0, 255) << 24

func shade_key() -> int:
	return _shade_key

func _on_map(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < w and c.y < h

## How well a square is in sight as drawn: 1 now, less when only remembered, 0 never seen.
func sight_at(c: Vector2i) -> float:
	if fog.is_empty() or not _on_map(c):
		return 1.0
	if fog.visible.size() != w * h:
		return 1.0 if fog_dm else 0.0
	var i := c.y * w + c.x
	return SIGHTS[1 if fog_dm else 0][0 if fog.visible[i] else (2 if str(fog.mode) == "hard" and not fog.explored[i] else 1)]

## How bright a square is drawn (0 to 1).
func shade_at(c: Vector2i) -> float:
	return sight_at(c) * lamp_at(c)

## The light on it alone.
func lamp_at(c: Vector2i) -> float:
	return [0.38, 0.7, 1.0][light[c.y * w + c.x]] if light.size() == w * h and _on_map(c) else 1.0

## Whether what is going on in a square is shown (MapView._shown).
func in_sight(c: Vector2i) -> bool:
	if fog.is_empty() or fog_dm:
		return true
	return _on_map(c) and fog.visible.size() == w * h and fog.visible[c.y * w + c.x] == 1

## The squares under the pointer: framed in white.
func set_hover(r: Rect2i) -> void:
	_param("hover", Vector4i(r.position.x, r.position.y, r.size.x, r.size.y))

## Tints on squares: `tints` = [[squares, Color]...], later ones over earlier ones. `frames` = [[squares, Color,
## each]...]: a line around the squares, or (each) around every one of them.
func set_marks(tints: Array, frames: Array = []) -> void:
	if _mark_tex == null:
		return
	var key := hash([tints, frames, w, h])
	if key == _marks_key:
		return
	_marks_key = key
	var fr := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for t in frames:
		var fc: Color = t[1]
		for p in t[0]:
			var x := int(p.x)
			var y := int(p.y)
			if x >= 0 and y >= 0 and x < w and y < h:
				# Neighbours framed on their own differ by a hair, so the shader draws the line between them.
				fr.set_pixel(x, y, Color(fc, fc.a - (0.008 if t[2] and (x + y) & 1 else 0.0)))
	_frame_tex.update(fr)
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for t in tints:
		var col: Color = t[1]
		for p in t[0]:
			var x := int(p.x)
			var y := int(p.y)
			if x >= 0 and y >= 0 and x < w and y < h:
				img.set_pixel(x, y, img.get_pixel(x, y).blend(col))
	_mark_tex.update(img)

# ---------------------------------------------------------------- heights and pointing

func _ground_ft(x: int, y: int) -> int:
	if _levels.is_empty():
		return 0
	return _levels[clampi(y, 0, h - 1) * w + clampi(x, 0, w - 1)]

func seen(x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < w and y < h and (_known.is_empty() or _known[y * w + x] != 0)

## The height a creature on square (x, y) stands at (the water's surface for a swimmer, a pit's rim).
func stand_y(x: int, y: int) -> float:
	if w == 0 or not seen(x, y):
		return 0.0
	if state.cells[y * w + x] == WATER and not pic_top:
		return _ground_ft(x, y) * FT - 0.12
	return _ground_ft(x, y) * FT

## The top of what is built on a square: a wall's top, the ground where there is none.
func top_y(x: int, y: int) -> float:
	var t := tops(x, y)
	return t.x + (t.y - t.x) * (STUMP if low_walls else 1.0) if t.y > NO_TOP else stand_y(x, y)

## The top of all that is built on a square, the thing that fills it included.
func reach_y(x: int, y: int) -> float:
	if not seen(x, y):
		return 0.0
	var th := _thing(x, y)
	return stand_y(x, y) + th[0] if not th.is_empty() else top_y(x, y)

## Changes whenever the lie of the land as drawn does.
func shape_key() -> int:
	return hash([_all_key, low_walls])

## The same for a creature `n` squares wide whose north-west square is `c`: it stands on the highest of them (on top
## of a wall only if it is all wall). NAN: none of them has been seen.
func stand_on(c: Vector2i, n: int) -> float:
	var top := -INF
	var walls := INF
	for y in range(c.y, c.y + n):
		for x in range(c.x, c.x + n):
			if not seen(x, y):
				continue
			top = maxf(top, stand_y(x, y))
			var t := tops(x, y) if state.cells[y * w + x] == WALL else Vector2(NO_TOP, NO_TOP)
			walls = minf(walls, t.x + (t.y - t.x) * (STUMP if low_walls else 1.0) if t.y > NO_TOP else -INF)
	if top == -INF:
		return NAN
	return maxf(top, walls) if walls < INF else top

## A square's ground and what stands on it: Vector2(top of the ground, top of the wall, or NO_TOP without one).
func tops(x: int, y: int) -> Vector2:
	if not seen(x, y):
		return Vector2(NO_TOP, NO_TOP)
	var i := y * w + x
	var v: int = state.cells[i]
	var g := _ground_ft(x, y) * FT
	if pic_top:
		return Vector2(g, NO_TOP)   # the picture shows what is there
	if v == WATER:
		return Vector2(g - (1.5 if _code(i) == MapGenerator.G_DEEP else 0.6), NO_TOP)
	if v == PIT:
		return Vector2(g - (0.25 if _code(i) == MapGenerator.G_LAVA else PIT_DEPTH), NO_TOP)
	if v == WALL:
		match _wall_kind(x, y, i):
			W_BLOCK:
				return Vector2(g, g + WALL_H)
			W_HEDGE:
				return Vector2(g, g + HEDGE_H)
			W_CRAG:
				return Vector2(g, g + WALL_H * (0.85 + 0.4 * _rand(x, y)))
	return Vector2(g, NO_TOP)

func _code(i: int) -> int:
	var ground = state.get("ground", null)
	var gc: int = ground[i] if ground is PackedByteArray and ground.size() == w * h else 0
	if not _cliffs.is_empty() and gc == 0 and state.cells[i] == WALL:
		for r: Rect2i in _cliffs:
			if r.has_point(Vector2i(i % w, i / w)):
				return MapGenerator.G_BIOME + MapGenerator.BIOME_THEMES.find("badlands")
	return gc

## A steady number (0..1) for a square of the world: it stays the same as the map grows.
func _rand(x: int, y: int) -> float:
	return float(hash(Vector2i(x + _ox, y + _oy)) & 0xffff) / 65535.0

## What a wall square is: a thing standing on floor, a ridge of the land, a tree, a hedge, a crag, or a built wall.
func _wall_kind(x: int, y: int, i: int) -> int:
	var c := Vector2i(x, y)
	if not _cov.is_empty() and MapDecor.free_standing(_cov, c):
		return W_TREE if str(_cov[c].k) in TREE_PROPS else W_THING
	var look: Array = _look(WALL, _code(i))
	if not _heights.is_empty() and look[1] == W_CRAG:
		var ck := Vector2i(floori(float(x + _ox) / PIECE), floori(float(y + _oy) / PIECE))
		var m: PackedByteArray = Adventure.ridge_mask(state.stream, ck)
		if not m.is_empty() and m[(y + _oy - ck.y * PIECE) * PIECE + x + _ox - ck.x * PIECE]:
			return W_RIDGE   # its height is in the land's own already
	if look[1] == W_TREE and _cov.has(c):
		return W_BLOCK       # a hearth, a door frame: part of a building
	return look[1]

## How a square of kind `v` with ground code `gc` looks: [material, wall kind, side material, floor material].
func _look(v: int, gc: int) -> Array:
	var theme := str(state.get("theme", "stone"))
	if theme != _kinds_theme:
		_kinds_theme = theme
		_kinds = {}
	var k := v << 8 | gc
	if _kinds.has(k):
		return _kinds[k]
	var fkey := TerrainArt.floor_key(gc, theme)
	var key := TerrainArt.cell_key(v, gc, theme, false)
	var kind := W_BLOCK
	if v == WALL:
		match int(TerrainArt.MATS[key][0]):
			TerrainArt.W_ROCK:
				kind = W_CRAG
			TerrainArt.W_FOLIAGE:
				kind = W_TREE if key.begins_with("w_") else W_HEDGE
	var out := [TerrainArt.mat_id(key), kind, TerrainArt.mat_id(_side_key(key if v == WALL and kind == W_CRAG else fkey)), TerrainArt.mat_id(fkey)]
	_kinds[k] = out
	return out

## What the face under a floor's edge is made of.
static func _side_key(key: String) -> String:
	var m: Array = TerrainArt.MATS[key]
	if int(m[0]) >= TerrainArt.W_ROCK:
		return key
	match int(m[0]):
		TerrainArt.P_SNOW, TerrainArt.P_ICE:
			return "w_snow"
		TerrainArt.P_PLANK, TerrainArt.P_COBBLE, TerrainArt.P_FLAG, TerrainArt.P_RUG, TerrainArt.P_STRAW:
			return "wg4"
		TerrainArt.P_SAND:
			return "wg9"
	match key:
		"t_cave":
			return "w_cave"
		"g17", "g18":
			return "wg17"
		"g19":
			return "wg19"
		"g29":
			return "wg29"
		"g30":
			return "wg30"
		"g32":
			return "wg32"
	return "w_badlands"

## What fills a square that is no wall itself (a door, a statue), to point at: [height, inset], or [] without one.
func _thing(x: int, y: int) -> Array:
	var c := Vector2i(x, y)
	if _cov.is_empty() or state.cells[y * w + x] != WALL or not MapDecor.free_standing(_cov, c):
		return []
	var p: Dictionary = _cov[c]
	var k := str(p.k)
	if k in TREE_PROPS or k in Props3D.SLIM:
		return []
	var m := Props3D.model(k)
	var one: bool = int(p.get("w", 1)) == 1 and int(p.get("h", 1)) == 1
	return [m.h * (STUMP if low_walls and k in Props3D.TALL else 1.0), clampf(0.5 - m.r, 0.0, 0.4) if one else 0.0]

## How far along its ray the last pick() met the map, and whether that was a wall (not ground, not a thing).
var pick_t := INF
var pick_wall := false
var pick_past := Vector2i(-1, -1)   # past_walls: the first wall it went through

## The point on the map a ray meets first (its square is the point's floor): the ground, a wall's top or side, or a
## thing that fills its square. `level` stands in for the ground where there is none (off the map, never seen).
## past_walls: the ray goes on through walls to the ground behind, if that is known and open; if not, the wall it is.
func pick(from: Vector3, dir: Vector3, level: float, past_walls := false) -> Vector2:
	var wall_at := Vector2.INF
	var wall_t := INF
	var cx := floori(from.x)
	var cz := floori(from.z)
	var sx := 1 if dir.x > 0.0 else -1
	var sz := 1 if dir.z > 0.0 else -1
	var dtx := absf(1.0 / dir.x) if absf(dir.x) > 1e-7 else INF
	var dtz := absf(1.0 / dir.z) if absf(dir.z) > 1e-7 else INF
	var tx := ((cx + (1 if sx > 0 else 0)) - from.x) / dir.x if dtx != INF else INF
	var tz := ((cz + (1 if sz > 0 else 0)) - from.z) / dir.z if dtz != INF else INF
	var t := 0.0
	var plane := (level - from.y) / dir.y if dir.y < -1e-4 else INF
	pick_t = INF
	pick_wall = false
	pick_past = Vector2i(-1, -1)
	for i in 1200:
		var t2 := minf(tx, tz)
		if cx >= 0 and cz >= 0 and cx < w and cz < h:
			var tp := tops(cx, cz)
			var top := tp.x if tp.x > NO_TOP else level
			if tp.x > NO_TOP and state.cells[cz * w + cx] == WATER and not pic_top:
				top = _ground_ft(cx, cz) * FT - 0.12
			if tp.y > NO_TOP:
				top = tp.x + (tp.y - tp.x) * (STUMP if low_walls else 1.0)
			var th := _thing(cx, cz) if tp.x > NO_TOP else []
			if not th.is_empty():
				var met = AABB(Vector3(cx + th[1], tp.x, cz + th[1]), Vector3(1.0 - 2.0 * th[1], th[0], 1.0 - 2.0 * th[1])).intersects_ray(from, dir)
				if met != null:
					pick_t = (met - from).dot(dir)
					return Vector2(clampf(met.x, cx + 0.001, cx + 0.999), clampf(met.z, cz + 0.001, cz + 0.999))
			if past_walls and tp.y > NO_TOP and from.y + dir.y * minf(t2, 1e6) <= top:
				if wall_t == INF:
					pick_past = Vector2i(cx, cz)
					wall_t = maxf(t, (top - from.y) / dir.y) if dir.y < -1e-7 else t
					var q := from + dir * wall_t
					wall_at = Vector2(clampf(q.x, cx + 0.001, cx + 0.999), clampf(q.z, cz + 0.001, cz + 0.999))
				if from.y + dir.y * minf(t2, 1e6) <= tp.x:
					break   # it ends inside the wall: that is what is pointed at
				top = -INF
			if wall_t != INF and tp.x <= NO_TOP and from.y + dir.y * minf(t2, 1e6) <= top:
				break       # behind the wall is nothing known
			if from.y + dir.y * minf(t2, 1e6) <= top:
				# Through the top of the square, or (coming in under it) its side.
				var at := maxf(t, (top - from.y) / dir.y) if dir.y < -1e-7 else t
				var p := from + dir * at
				pick_t = at
				pick_wall = tp.y > NO_TOP
				return Vector2(clampf(p.x, cx + 0.001, cx + 0.999), clampf(p.z, cz + 0.001, cz + 0.999))
		elif t > plane:
			break
		if t2 == INF:
			break
		t = t2
		if tx < tz:
			cx += sx
			tx += dtx
		else:
			cz += sz
			tz += dtz
	if wall_t != INF:
		pick_t = wall_t
		pick_wall = true
		return wall_at
	if plane == INF:
		return Vector2(-9999, -9999)   # the sky
	pick_t = plane
	return Vector2(from.x + dir.x * plane, from.z + dir.z * plane)

# ---------------------------------------------------------------- building a piece

class MB:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var ix := PackedInt32Array()

	func _tail(nn: Vector3, face: float) -> void:
		var s := v.size() - 4
		n.append_array(PackedVector3Array([nn, nn, nn, nn]))
		ix.append_array(PackedInt32Array([s, s + 1, s + 2, s, s + 2, s + 3]))

	## A flat square at height y (x, z: its corner in the piece); `up`: how far above the foot of its wall.
	func flat(x: float, y: float, z: float, face: float, col: Color, up := 0.0, inset := 0.0) -> void:
		var a := x + inset
		var b := x + 1.0 - inset
		var e := z + inset
		var f := z + 1.0 - inset
		v.append_array(PackedVector3Array([Vector3(a, y, e), Vector3(b, y, e), Vector3(b, y, f), Vector3(a, y, f)]))
		uv.append_array(PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]) if face < 1280.0 or face >= 1536.0 else PackedVector2Array([Vector2(1, 0), Vector2(1, 0), Vector2(1, 0), Vector2(1, 0)]))
		var q := Vector2(up, face)
		uv2.append_array(PackedVector2Array([q, q, q, q]))
		c.append_array(PackedColorArray([col, col, col, col]))
		_tail(Vector3.UP, face)

	## The upright face on side d (0 east, 1 south, 2 west, 3 north) of a square, from y1 down to y0.
	func side(x: float, z: float, d: int, y1: float, y0: float, face: float, top_col: Color, low_col: Color, foot := 0.0, inset := 0.0) -> void:
		var l := x + inset
		var r := x + 1.0 - inset
		var t := z + inset
		var b := z + 1.0 - inset
		var p: Vector3
		var q: Vector3
		match d:   # p to q runs so the face looks outward
			0:
				p = Vector3(r, 0, b)
				q = Vector3(r, 0, t)
			1:
				p = Vector3(l, 0, b)
				q = Vector3(r, 0, b)
			2:
				p = Vector3(l, 0, t)
				q = Vector3(l, 0, b)
			_:
				p = Vector3(r, 0, t)
				q = Vector3(l, 0, t)
		var hi := Vector3(0, y1, 0)
		var lo := Vector3(0, y0, 0)
		v.append_array(PackedVector3Array([p + hi, q + hi, q + lo, p + lo]))
		uv.append_array(PackedVector2Array([Vector2(1, 0), Vector2(1, 0), Vector2(1, 0), Vector2(1, 0)]))
		uv2.append_array(PackedVector2Array([Vector2(y1 - foot, face), Vector2(y1 - foot, face), Vector2(y0 - foot, face), Vector2(y0 - foot, face)]) if foot > NO_TOP else PackedVector2Array([Vector2(0, face), Vector2(0, face), Vector2(0, face), Vector2(0, face)]))
		c.append_array(PackedColorArray([top_col, top_col, low_col, low_col]))
		_tail(NORMALS[d], face)

	## A round, tapering drum (trees).
	func drum(y0: float, y1: float, r0: float, r1: float, sides: int, col: Color, leaves: bool) -> void:
		var f := F_THING * 256.0
		for k in sides:
			var a0 := TAU * k / sides
			var a1 := TAU * (k + 1) / sides
			var am := (a0 + a1) * 0.5
			v.append_array(PackedVector3Array([Vector3(cos(a1) * r1, y1, sin(a1) * r1), Vector3(cos(a0) * r1, y1, sin(a0) * r1),
				Vector3(cos(a0) * r0, y0, sin(a0) * r0), Vector3(cos(a1) * r0, y0, sin(a1) * r0)]))
			var u := Vector2(1, 1) if leaves else Vector2(0, 0)
			uv.append_array(PackedVector2Array([u, u, u, u]))
			uv2.append_array(PackedVector2Array([Vector2(y1, f), Vector2(y1, f), Vector2(y0, f), Vector2(y0, f)]))
			c.append_array(PackedColorArray([col, col, col, col]))
			_tail(Vector3(cos(am), (r0 - r1) / (y1 - y0), sin(am)).normalized(), f)

	## A model (Props3D), placed by `xf`; lit as the point `from` of the piece is.
	func model(m: Dictionary, xf: Transform3D, from: Vector2, flags: int, tint := Color.WHITE) -> void:
		var was := v.size()
		v.append_array(xf * (m.v as PackedVector3Array))
		n.append_array(Transform3D(xf.basis.orthonormalized(), Vector3.ZERO) * (m.n as PackedVector3Array))
		if tint == Color.WHITE:
			c.append_array(m.c)
		else:
			for q: Color in m.c:
				c.append(Color(q.r * tint.r, q.g * tint.g, q.b * tint.b, q.a))
		var count: int = v.size() - was
		var a := PackedVector2Array()
		a.resize(count)
		a.fill(from)
		uv.append_array(a)
		var face := F_PROP * 256.0 + flags
		if m.h * xf.basis.y.length() > 0.4:
			for i in count:
				a[i] = Vector2(v[was + i].y - xf.origin.y, face)
		else:
			a.fill(Vector2(0, face))
		uv2.append_array(a)

	## Of the triangles added since corner `was` keep only what lies in one of `rects`, cut off at its edges.
	func trim(was: int, rects: Array) -> void:
		var o := [v.slice(was), n.slice(was), c.slice(was), uv.slice(was), uv2.slice(was)]
		v.resize(was)
		n.resize(was)
		c.resize(was)
		uv.resize(was)
		uv2.resize(was)
		for i in range(0, o[0].size(), 3):
			for r: Rect2 in rects:
				var poly := []
				for j in 3:
					poly.append([o[0][i + j], o[2][i + j], o[4][i + j]])
				for e in [[0, r.position.x, 1.0], [0, r.end.x, -1.0], [2, r.position.y, 1.0], [2, r.end.y, -1.0]]:
					var cut := []
					for j in poly.size():
						var p: Array = poly[j]
						var q: Array = poly[(j + 1) % poly.size()]
						var dp: float = (p[0][e[0]] - e[1]) * e[2]
						var dq: float = (q[0][e[0]] - e[1]) * e[2]
						if dp >= 0.0:
							cut.append(p)
						if dp * dq < 0.0:
							var f := dp / (dp - dq)
							cut.append([p[0].lerp(q[0], f), p[1].lerp(q[1], f), p[2].lerp(q[2], f)])
					poly = cut
				for j in range(1, poly.size() - 1):
					for q in [poly[0], poly[j], poly[j + 1]]:
						v.append(q[0])
						n.append(o[1][i])
						c.append(q[1])
						uv.append(o[3][i])
						uv2.append(q[2])

	func mesh() -> ArrayMesh:
		if v.is_empty():
			return null
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_NORMAL] = n
		arr[Mesh.ARRAY_COLOR] = c
		arr[Mesh.ARRAY_TEX_UV] = uv
		arr[Mesh.ARRAY_TEX_UV2] = uv2
		if not ix.is_empty():
			arr[Mesh.ARRAY_INDEX] = ix
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		return m

static func _pine() -> ArrayMesh:
	var m := MB.new()
	m.drum(0.0, 1.0, 0.13, 0.1, 6, Color.WHITE, false)
	m.drum(0.7, 1.9, 0.68, 0.28, 9, Color(0.86, 0.86, 0.86), true)
	m.drum(1.7, 2.8, 0.52, 0.18, 9, Color(0.95, 0.95, 0.95), true)
	m.drum(2.6, 3.7, 0.36, 0.0, 9, Color(1.06, 1.06, 1.06), true)
	return m.mesh()

static func _oak() -> ArrayMesh:
	var m := MB.new()
	m.drum(0.0, 1.2, 0.16, 0.12, 6, Color.WHITE, false)
	m.drum(1.0, 1.5, 0.3, 0.7, 9, Color(0.8, 0.8, 0.8), true)
	m.drum(1.5, 2.3, 0.7, 0.72, 9, Color(0.92, 0.92, 0.92), true)
	m.drum(2.3, 2.9, 0.72, 0.4, 9, Color(1.02, 1.02, 1.02), true)
	m.drum(2.9, 3.15, 0.4, 0.0, 9, Color(1.1, 1.1, 1.1), true)
	return m.mesh()

const AUTUMN := [Color("#b0481c"), Color("#c07a24"), Color("#8a6a2a")]
## Snow or fallen leaves on the ground right beside a square (as far as it is known), or 0.
func _season_by(x: int, y: int) -> int:
	for d in 4:
		var nx: int = x + DX[d]
		var ny: int = y + DZ[d]
		if seen(nx, ny) and state.cells[ny * w + nx] != WALL:
			var gc := _code(ny * w + nx)
			if gc == MapGenerator.G_SNOW or gc == MapGenerator.G_AUTUMN:
				return gc
	return 0

func _build(ck: Vector2i, key: int) -> void:
	var x0 := ck.x * PIECE
	var z0 := ck.y * PIECE
	var x1 := mini(x0 + PIECE, w)
	var z1 := mini(z0 + PIECE, h)
	var cells: PackedByteArray = state.cells
	# The ground and wall tops of the piece and the ring around it.
	var rw := x1 - x0 + 2
	var gt := PackedFloat32Array()
	var wt := PackedFloat32Array()
	gt.resize(rw * (z1 - z0 + 2))
	wt.resize(gt.size())
	var j := 0
	for z in range(z0 - 1, z1 + 1):
		for x in range(x0 - 1, x1 + 1):
			var t := tops(x, z)
			gt[j] = t.x
			wt[j] = t.y
			j += 1
	var off := [1, rw, -1, -rw]
	var g := MB.new()
	var sheet := MB.new()
	var trees := [[], []]
	var white := Color.WHITE
	for z in range(z0, z1):
		for x in range(x0, x1):
			j = (z - z0 + 1) * rw + x - x0 + 1
			var top := gt[j]
			if top <= NO_TOP:
				_idx_img.set_pixel(x, z, Color(0, 0, 0))
				continue
			var i := z * w + x
			var v: int = cells[i] if not pic_top else FLOOR
			var gc := _code(i)
			var look: Array = _look(v, gc)
			var lx := float(x - x0)
			var lz := float(z - z0)
			var mat: int = look[0]
			var side_mat: int = look[2]
			var wall := wt[j]
			var wk := _wall_kind(x, z, i) if v == WALL else -1
			if wk == W_TREE or wk == W_THING:
				mat = look[3]
			var fl := (1 if v == DIFFICULT else 0) | (2 if _cov.has(Vector2i(x, z)) else 0) | (4 if gc == 0 else 0)
			_idx_img.set_pixel(x, z, Color(mat / 255.0, fl / 255.0, 0))
			# The ground (or the bed under water).
			if v == WATER:
				var deep := gc == MapGenerator.G_DEEP
				g.flat(lx, top, lz, F_BED * 256.0 + TerrainArt.mat_id("g9"), Color(0.3, 0.36, 0.4) if deep else Color(0.55, 0.58, 0.55))
				var wy := top + (1.5 if deep else 0.6) - 0.12
				sheet.flat(lx, wy, lz, F_WATER * 256.0 + mat, white)
				for d in 4:
					# Where the water steps down (a river's rapids) or ends at the edge of what is drawn.
					var nx: int = x + DX[d]
					var nz: int = z + DZ[d]
					var nt := gt[j + off[d]]
					var low := wy
					if nt <= NO_TOP:
						low = top
					elif cells[nz * w + nx] == WATER:
						low = minf(wy, _ground_ft(nx, nz) * FT - 0.12)
					elif nt < wy:
						low = nt
					if low < wy - 0.01:
						g.side(lx, lz, d, wy, low, F_SIDE * 256.0 + mat, white, white, NO_TOP)
			elif wall <= NO_TOP:
				g.flat(lx, top, lz, (F_WALL_TOP if wk == W_RIDGE else F_GROUND) * 256.0 + mat, white)
			else:
				g.flat(lx, wall, lz, F_WALL_TOP * 256.0 + mat, white, wall - top)
				if wt[j + 1] <= NO_TOP or wt[j - 1] <= NO_TOP or wt[j + rw] <= NO_TOP or wt[j - rw] <= NO_TOP:
					g.flat(lx, top, lz, F_BED * 256.0 + look[3], Color(0.6, 0.6, 0.6))   # what shows when the wall opens up
			for d in 4:
				var nt := gt[j + off[d]]
				var nw := wt[j + off[d]]
				var out_low := nt <= NO_TOP
				if out_low:
					nt = top - 0.8   # the edge of what is known: a short lip, telling nothing of what lies beyond
				if nt < top - 0.001:
					# A step down. It gets darker with depth, down a pit to black.
					var drop := top - nt
					g.side(lx, lz, d, top, nt, F_SIDE * 256.0 + side_mat, Color(0.92, 0.92, 0.92), white * maxf(0.12 if drop >= PIT_DEPTH else 0.5, 0.92 - drop * 0.12), NO_TOP)
				if wall > NO_TOP and (nw < wall - 0.001 or nt < top - 0.001):
					g.side(lx, lz, d, wall, top, F_WALL_SIDE * 256.0 + mat, white, Color(0.68, 0.68, 0.68), top)
			if wk == W_TREE:
				var key2 := _look(WALL, gc)
				var m: Array = TerrainArt.MATS[TerrainArt.wall_key(gc, _kinds_theme)]
				var leaf := Color(str(m[1])).lerp(Color(str(m[2])), 0.45 + 0.55 * _rand(x + 7, z)) if key2[1] == W_TREE else Color("#3a5f34").lerp(Color("#4f7a3e"), _rand(x + 7, z))
				var r := _rand(x, z)
				var sc := 0.85 + 0.3 * r
				match _season_by(x, z):
					MapGenerator.G_SNOW:
						leaf = leaf.lerp(Color(0.86, 0.91, 0.96), 0.45 + 0.3 * r)
					MapGenerator.G_AUTUMN:
						leaf = AUTUMN[int(_rand(x + 1, z + 6) * 2.99)].lerp(leaf, 0.5 * _rand(x + 2, z + 8))
				var at := Vector3(lx + 0.4 + 0.2 * _rand(x, z + 11), top, lz + 0.4 + 0.2 * _rand(x + 5, z + 3))
				trees[0 if _rand(x + 3, z + 9) < 0.45 else 1].append([Transform3D(Basis(Vector3.UP, r * TAU).scaled(Vector3(sc, sc, sc)), at), leaf * 1.15])
	_idx_dirty = true
	var node := Node3D.new()
	node.position = Vector3(x0, 0, z0)
	_add_mesh(node, g.mesh(), mat_ground, true)
	_add_mesh(node, sheet.mesh(), mat_water, false)
	_furnish(ck, node)
	for k in 2:
		if trees[k].is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = _trees[k]
		mm.instance_count = trees[k].size()
		var stand := PackedVector3Array()   # where they stand (the tests ask: without a window a MultiMesh can't be read back)
		for t in trees[k].size():
			stand.append(trees[k][t][0].origin)
			mm.set_instance_transform(t, trees[k][t][0])
			mm.set_instance_color(t, trees[k][t][1])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = mat_ground
		mmi.set_meta("stand", stand)
		node.add_child(mmi)
	add_child(node)
	if pieces.has(ck):
		pieces[ck].node.queue_free()
		pieces[ck].node.visible = false
	pieces[ck] = {"key": key, "node": node}

func _add_mesh(node: Node3D, m: ArrayMesh, mat: Material, shadows: bool, seen_to := 0.0) -> void:
	if m == null:
		return
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = seen_to
	node.add_child(mi)

# ---------------------------------------------------------------- the things

const CLUTTER_H := 0.45      # lower than this is clutter, not drawn from CLUTTER_FAR squares away
const CLUTTER_FAR := 75.0
const DOOR_TIME := 0.32      # seconds a door takes to swing, as on the 2D map

func _furnish(ck: Vector2i, node: Node3D) -> void:
	if not _props_in.has(ck):
		return
	var big := MB.new()
	var small := MB.new()
	var leaves := {}   # "wood", "iron", "window" -> [[where it hangs, its square in the world, open], ...]
	var o := Vector2i(_ox, _oy)
	var corner := Vector2(ck * PIECE)
	for p: Dictionary in _props_in[ck]:
		var at := Vector2i(int(p.x), int(p.y))
		var size := Vector2i(int(p.get("w", 1)), int(p.get("h", 1)))
		var k := str(p.k)
		if k in TREE_PROPS and _on_map(at) and state.cells[at.y * w + at.x] == WALL:
			continue   # with the other trees
		var known := 0
		for y in range(at.y, at.y + size.y):
			for x in range(at.x, at.x + size.x):
				known += int(seen(x, y))
		if known == 0:
			continue
		var kind := _kind_of(p, at)
		var m := Props3D.model(kind, int(_rand(at.x + 13, at.y + 5) * 2.99))
		var to: MB = big if m.h > CLUTTER_H or k in Props3D.ON_WALL else small
		var flags := (PROP_TALL if k in Props3D.TALL else 0) | (PROP_MARKED if _on_map(at) and state.cells[at.y * w + at.x] == WALL and not k in Props3D.ON_WALL else 0)
		var tint := Color(str(p.color)) if p.has("color") else (Color("#7a2630") if k == "banner" else Color.WHITE)
		if k == "banner":
			tint = tint.lightened(0.2) * 1.25
		var was := to.v.size()
		for xf: Transform3D in places(p):
			var spot := Vector2(xf.origin.x, xf.origin.z) - corner
			if known < size.x * size.y and not seen(floori(xf.origin.x), floori(xf.origin.z)):
				spot = Vector2(_seen_part(at, size)) + Vector2(0.5, 0.5) - corner
			if k in Props3D.ON_WALL:
				spot += Vector2(xf.basis.z.x, xf.basis.z.z).normalized() * 0.2   # lit from the room it faces
			xf.origin -= Vector3(corner.x, 0, corner.y)
			to.model(m, xf, spot, flags, tint)
			if p.get("loaded", false):
				to.model(Props3D.model("siege_shot"), xf, spot, flags)
			if p.get("foe", false):
				to.model(Props3D.model("siege_foe"), xf, spot, flags)
			if k == "door_obj" or k == "door_open":
				var kind2 := "window" if p.get("window", false) else ("iron" if p.get("iron", false) else "wood")
				if not leaves.has(kind2):
					leaves[kind2] = []
				leaves[kind2].append([xf, at + o, k == "door_open"])
				if p.get("locked", false) and k == "door_obj":
					to.model(Props3D.model("padlock"), xf, spot, flags)
		if known < size.x * size.y:
			var parts := []   # the squares of it that are known, and what overhangs them outwards
			for y in range(at.y, at.y + size.y):
				for x in range(at.x, at.x + size.x):
					if seen(x, y):
						var lo := Vector2(x - (1 if x == at.x else 0), y - (1 if y == at.y else 0))
						var hi := Vector2(x + (2 if x == at.x + size.x - 1 else 1), y + (2 if y == at.y + size.y - 1 else 1))
						parts.append(Rect2(lo - corner, hi - lo))
			to.trim(was, parts)
	_add_mesh(node, big.mesh(), mat_ground, true)
	_add_mesh(node, small.mesh(), mat_ground, false, CLUTTER_FAR)
	for kind in leaves:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _leaf(kind)
		mm.instance_count = leaves[kind].size()
		var mmi := MultiMeshInstance3D.new()
		var stand := []   # what is in it (the tests ask)
		for i in mm.instance_count:
			var e: Array = leaves[kind][i]
			var d: Dictionary = _doors.get(e[1], {})
			if d.is_empty():
				d = {"t": float(e[2])}   # not seen until now: as it is
			d.open = e[2]
			_doors[e[1]] = d
			_leaves[e[1]] = [mm, i, e[0]]
			stand.append([e[1], e[2]])
			mm.set_instance_transform(i, _hung(e[0], d.t))
		mmi.multimesh = mm
		mmi.material_override = mat_ground
		mmi.set_meta("stand", stand)
		node.add_child(mmi)

## Which model a prop is drawn with.
func _kind_of(p: Dictionary, at: Vector2i) -> String:
	var k := str(p.k)
	match k:
		"door_obj", "door_open":
			return "window" if p.get("window", false) else k
		"trap", "dirt_mound":
			return k + "_hidden" if p.get("hidden", false) else k
		"weak_wall", "cracked_wall":
			return k if _on_map(at) and state.cells[at.y * w + at.x] == WALL and not pic_top else "cracks"
	return k

## Where a prop stands and how it is turned: one place, or (what shows on each open side of its wall) several.
func places(p: Dictionary) -> Array:
	var k := str(p.k)
	var at := Vector2i(int(p.x), int(p.y))
	var size := Vector2(int(p.get("w", 1)), int(p.get("h", 1)))
	var c := _seen_part(at, Vector2i(size))
	var foot := Vector3(at.x + size.x * 0.5, _ground_ft(c.x, c.y) * FT, at.y + size.y * 0.5)
	if k in Props3D.ON_WALL and _on_map(at) and state.cells[at.y * w + at.x] == WALL and not pic_top:
		var out := []
		var sides := [1, 0, 2, 3].filter(func(d): return _open_side(at, d))
		if not k in Props3D.ALL_SIDES:   # a hearth is in the house, not on the outside of it
			sides = sides.filter(func(d): return _indoors(at + Vector2i(DX[d], DZ[d]))) + sides
		for d in sides:
			out.append(Transform3D(Basis(Vector3.UP, _yaw(d)), foot + (NORMALS[d] as Vector3) * 0.502))
			if not k in Props3D.ALL_SIDES:
				break
		if out.is_empty() and not k in Props3D.ALL_SIDES:
			out.append(Transform3D(Basis.IDENTITY, foot + Vector3(0, 0, 0.502)))
		return out
	var r := _rand(at.x, at.y)
	var turn := 0.0
	if k in ["door_obj", "door_open"]:
		turn = PI * 0.5 if p.get("vert", false) else 0.0
	elif k in Props3D.ANY_WAY:
		turn = r * TAU
	elif k in Props3D.QUARTERS:
		turn = floorf(r * 4.0) * PI * 0.5 + ((r * 4.0 - floorf(r * 4.0)) - 0.5) * (0.5 if k == "crate" else 0.0)
	elif k == "chair":
		turn = _yaw(_beside(at, func(q: Vector2i) -> bool: return _cov.has(q) and str(_cov[q].k) in ["table_round", "table_long", "worktable", "bar", "counter"], int(r * 3.99)))
	elif k in Props3D.IN_LINE:
		var like := func(q: Vector2i) -> bool: return _cov.has(q) and str(_cov[q].k) == k
		var walled := func(q: Vector2i) -> bool: return state.cells[q.y * w + q.x] == WALL
		var d := _beside(at, like, -1)
		if d < 0 and k == "slit":
			d = _beside(at, walled, -1)
		turn = PI * 0.5 if d in [1, 3] else 0.0
	elif k in Props3D.BACK:
		var d := _beside(at, _walled, -1)
		turn = _yaw((d + 2) % 4) if d >= 0 and size == Vector2.ONE else 0.0
	var grow := Vector3.ONE
	if size != Vector2.ONE or Props3D.STRETCH.has(k):
		var n: Vector2 = Props3D.STRETCH.get(k, Vector2.ZERO)
		if n == Vector2.ZERO:
			grow = Vector3.ONE * minf(size.x, size.y)
		else:
			var side := size.y > size.x
			if n.x > n.y and size == Vector2.ONE:
				side = absf(sin(turn)) > 0.5
				turn = PI * 0.5 if side else 0.0
			elif size != Vector2.ONE:
				turn = PI * 0.5 if side else 0.0
				if k in Props3D.BACK:   # its back to the wall
					var there := Vector2i(1, 0) if side else Vector2i(0, 1)
					if _walled(at + there * int(size.x if side else size.y)) and not _walled(at - there):
						turn += PI
			var sz := Vector2(size.y, size.x) if side else size
			grow = Vector3(sz.x / n.x, 1.0 if maxf(size.x, size.y) < 3.0 or k in ["stage", "ring"] else 1.15, sz.y / n.y)
	return [Transform3D(Basis(Vector3.UP, turn) * Basis.from_scale(grow), foot)]

## The first square of a prop's ground that is known (or just the first).
func _seen_part(at: Vector2i, size: Vector2i) -> Vector2i:
	for y in range(at.y, at.y + size.y):
		for x in range(at.x, at.x + size.x):
			if seen(x, y):
				return Vector2i(x, y)
	return at.clamp(Vector2i.ZERO, Vector2i(w - 1, h - 1))

## The turn that faces side d (0 east, 1 south, 2 west, 3 north).
static func _yaw(d: int) -> float:
	return [PI * 0.5, 0.0, -PI * 0.5, PI][d]

## The side of a square whose neighbour (one that is known) `is_it` says yes to, or `other`.
func _beside(at: Vector2i, is_it: Callable, other: int) -> int:
	for d in [3, 0, 2, 1]:
		var q := Vector2i(at.x + DX[d], at.y + DZ[d])
		if seen(q.x, q.y) and is_it.call(q):
			return d
	return other

func _walled(q: Vector2i) -> bool:
	return seen(q.x, q.y) and state.cells[q.y * w + q.x] == WALL and not MapDecor.free_standing(_cov, q)

## The floors a building has: planks, packed earth, flagstones, a rug, straw.
func _indoors(q: Vector2i) -> bool:
	return _code(q.y * w + q.x) in [1, 3, 4, 6, 7]

## Whether a wall can be seen from the square on its side d.
func _open_side(at: Vector2i, d: int) -> bool:
	var q := Vector2i(at.x + DX[d], at.y + DZ[d])
	return seen(q.x, q.y) and (state.cells[q.y * w + q.x] != WALL or MapDecor.free_standing(_cov, q))

static var _leaf_of := {}
## A door's leaf, hanging from its left edge.
static func _leaf(kind: String) -> ArrayMesh:
	if not _leaf_of.has(kind):
		var m := Props3D.Shape.new()
		if kind == "window":
			for x in [0.02, 0.41]:
				m.box(x, 0.75, -0.03, x + 0.37, 1.45, 0.03, Color("#7a5534"))
				m.box(x + 0.07, 0.83, -0.035, x + 0.3, 1.37, 0.035, Color(0.62, 0.78, 0.92, 0.75))
		else:
			m.kit("door_leaf", Vector3(0.4, 0, 0))
			if kind == "iron":
				for i in m.c.size():
					var l := m.c[i].get_luminance()
					m.c[i] = Color(l * 1.0, l * 1.03, l * 1.12)
		var mb := MB.new()
		mb.model(m.done(), Transform3D.IDENTITY, Vector2.ZERO, PROP_TALL | PROP_MARKED)
		_leaf_of[kind] = mb.mesh()
	return _leaf_of[kind]

## How a leaf stands, `t` of the way open, in the doorway `xf`.
static func _hung(xf: Transform3D, t: float) -> Transform3D:
	return xf * Transform3D(Basis(Vector3.UP, -t * PI * 0.5 * 0.94), Vector3(-0.4, 0, 0))

## Swing the doors that were opened or shut (called each frame).
func swing_doors(delta: float) -> void:
	for at in _doors:
		var d: Dictionary = _doors[at]
		if d.t != float(d.open) and _leaves.has(at):
			d.t = move_toward(d.t, float(d.open), delta / DOOR_TIME)
			var e: Array = _leaves[at]
			e[0].set_instance_transform(e[1], _hung(e[2], 1.0 - pow(1.0 - d.t, 3.0) if d.open else pow(d.t, 3.0)))

# ---------------------------------------------------------------- health bars and pebbles

const BAR := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform;
void vertex() {
	vec3 at = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	VERTEX = at * 0.97 + vec3(VERTEX.x * 0.76, VERTEX.y * 0.1, 0.0);
	NORMAL = vec3(0.0, 0.0, 1.0);
}
void fragment() {
	bool in_it = UV.x > 0.03 && UV.x < 0.97 && UV.y > 0.18 && UV.y < 0.82;
	ALBEDO = in_it && (UV.x - 0.03) / 0.94 < COLOR.a ? COLOR.rgb : vec3(0.0);
	ALPHA = in_it ? 1.0 : 0.6;
}
"""

func _small(code: String) -> MultiMeshInstance3D:
	var it := MultiMeshInstance3D.new()
	it.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	it.set_meta("stand", [])
	if code != "":
		var sh := Shader.new()
		sh.code = code
		var m := ShaderMaterial.new()
		m.shader = sh
		it.material_override = m
	add_child(it)
	return it

## The bars over damaged things (on ground that is known) and the loose stones (in sight), where the 2D map draws them.
func _sync_small() -> void:
	var hurt := []
	for o in state.get("objects", []):
		if o is Dictionary and int(o.get("max_hp", 0)) > 0 and int(o.hp) < int(o.max_hp) and o.get("pos", null) is Vector2i and seen(o.pos.x, o.pos.y) \
				and not MapObjects.kind(o).get("fixed", false) and (show_secrets or not MapObjects.hidden(o)):
			hurt.append([Vector3(o.pos.x + 0.5, reach_y(o.pos.x, o.pos.y) + (0.18 if state.cells[o.pos.y * w + o.pos.x] == WALL else 0.75), o.pos.y + 0.5), Color(0.91, 0.72, 0.29, clampf(float(o.hp) / float(o.max_hp), 0.0, 1.0))])
	_lay(bars, hurt, func() -> Mesh: return QuadMesh.new())
	var stones := []
	var per := {}
	for it in state.get("items", []):
		if it.get("pos", null) is Vector2i and seen(it.pos.x, it.pos.y) and in_sight(it.pos):
			var i: int = per.get(it.pos, 0)
			per[it.pos] = i + 1
			stones.append([Vector3(it.pos.x + 0.5 + (i % 3 - 1) * 0.17, stand_y(it.pos.x, it.pos.y), it.pos.y + 0.72 - (i / 3) * 0.16), Color(0.72, 0.62, 0.95)])
	_lay(pebbles, stones, _pebble)

func _lay(what: MultiMeshInstance3D, list: Array, mesh: Callable) -> void:
	if list == what.get_meta("stand") and what.position == Vector3.ZERO:
		return
	what.set_meta("stand", list)
	what.position = Vector3.ZERO
	what.multimesh = null
	if list.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh.call()
	mm.instance_count = list.size()
	for i in list.size():
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, list[i][0]))
		mm.set_instance_color(i, list[i][1])
	what.multimesh = mm

static func _pebble() -> Mesh:
	var s := SphereMesh.new()
	s.radius = 0.075
	s.height = 0.13
	s.radial_segments = 8
	s.rings = 4
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.emission_enabled = true
	m.emission = Color(0.45, 0.36, 0.62)
	s.material = m
	return s

# ---------------------------------------------------------------- seeing past walls

const PAST_MAX := 24
var past := PackedVector4Array()     # what is looked at past walls: a point, and how wide a hole it needs
var _eye := Vector3.ZERO

func look_past(eye: Vector3, spots: PackedVector4Array) -> void:
	if eye == _eye and spots == past:
		return
	_eye = eye
	past = spots
	var all := spots.duplicate()
	all.resize(PAST_MAX)
	mat_ground.set_shader_parameter("past_n", mini(spots.size(), PAST_MAX))
	mat_ground.set_shader_parameter("past_at", all)
	mat_ground.set_shader_parameter("eye", eye)

## Whether something tall at point `p` is left out so as to see what is behind it (the shader's in_the_way, without
## its soft edge).
func opened_at(p: Vector3) -> bool:
	for q in past:
		var d := Vector3(q.x, q.y, q.z) - _eye
		var far := d.length()
		d /= far
		var t := (p - _eye).dot(d)
		if t > 0.0 and t < far - 0.35 and (p - _eye - d * t).length() * far / (t * q.w) < 0.7:
			return true
	return false
