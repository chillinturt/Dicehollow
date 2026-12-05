shader_type canvas_item;
// The battle map's ground in one pass (TerrainArt): every cell's material comes from idx_tex (R = material row,
// G = flags: 1 difficult, 2 under a prop), every material's colours and pattern from mat_tex (4 texels a row, see TerrainArt.MATS),
// and the texture detail from one seamless noise picture (R broad noise, G fine noise, B cellular edges, A cell value).
// Natural floors blend into each other with a ragged edge, walls get a lit top and a front face where open ground
// lies to the south, water moves. Everything outside the map is the battle screen's dark border.

uniform sampler2D noise_tex : repeat_enable, filter_linear;
uniform sampler2D noise2_tex : repeat_enable, filter_linear;
uniform sampler2D mat_tex : filter_nearest;
uniform sampler2D idx_tex : filter_nearest;
uniform vec2 map_size = vec2(1.0, 1.0);
uniform float cell = 64.0;
uniform float blend_px = 13.0;

varying vec2 wpos;

void vertex() {
	wpos = VERTEX;
}

vec4 N(vec2 p, float s) {
	return texture(noise_tex, p / (512.0 * s));
}

// The second picture: R/G round cells (distance to the nearest point, two layers), B leaf-fine noise, A broad noise.
vec4 N2(vec2 p, float s) {
	return texture(noise2_tex, p / (512.0 * s));
}

// Tree crowns: two layers of domes (1 at a crown's middle), lit from the north-west.
vec2 crowns(vec2 p, float s) {
	float h1 = 1.0 - smoothstep(0.05, 0.7, N2(p, s).r);
	float h2 = 1.0 - smoothstep(0.05, 0.7, N2(p + vec2(17.0, 29.0), s * 0.85).g);
	float h = max(h1, h2 * 0.92);
	vec2 d = vec2(3.0, 3.0);
	float g1 = 1.0 - smoothstep(0.05, 0.7, N2(p + d, s).r);
	float g2 = 1.0 - smoothstep(0.05, 0.7, N2(p + d + vec2(17.0, 29.0), s * 0.85).g);
	return vec2(h, max(g1, g2 * 0.92) - h);
}

float hash1(vec2 v) {
	return fract(sin(dot(v, vec2(127.1, 311.7))) * 43758.5453);
}

// Sparse cracks: cellular edges at a large scale, kept only where a broad noise allows.
float cracks(vec2 p, float s) {
	float e = smoothstep(0.95, 0.99, N(p, s).b);
	return e * smoothstep(0.55, 0.7, N(p + vec2(77.0, 13.0), s * 1.7).r);
}

// Raised stones: light from the north-west on cellular cells (positive on a stone's lit side).
float bevel(vec2 p, float s) {
	return N(p - vec2(2.0), s).b - N(p, s).b;
}

ivec2 clampc(ivec2 c) {
	return clamp(c, ivec2(0), ivec2(map_size) - ivec2(1));
}

int mat_at(ivec2 c) {
	return int(texelFetch(idx_tex, clampc(c), 0).r * 255.0 + 0.5);
}

int flags_at(ivec2 c) {
	return int(texelFetch(idx_tex, clampc(c), 0).g * 255.0 + 0.5);
}

vec4 M(int id, int k) {
	return texelFetch(mat_tex, ivec2(k, id), 0);
}

int pat_of(int id) { return int(M(id, 0).a * 255.0 + 0.5); }
float prio_of(int id) { return M(id, 1).a * 255.0 + float(id) * 0.001; }
int group_of(int id) { return int(M(id, 2).a * 255.0 + 0.5); }
bool is_wall(int id) { return pat_of(id) >= 20; }

// A material's colour at map pixel p (loc = position inside its cell, 0..1).
vec3 shade(int id, vec2 p, vec2 loc) {
	vec4 m0 = M(id, 0);
	vec4 m1 = M(id, 1);
	vec4 m2 = M(id, 2);
	vec4 m3 = M(id, 3);
	int pat = int(m0.a * 255.0 + 0.5);
	vec3 lo = m0.rgb;
	vec3 hi = m1.rgb;
	vec3 a1 = m2.rgb;
	vec3 a2 = m3.rgb;
	float param = m3.a;
	float big = N(p, 2.0).r;
	vec4 md = N(p, 0.5);
	float t = smoothstep(0.2, 0.8, big * 0.6 + md.g * 0.4);
	vec3 col = mix(lo, hi, t);
	if (pat == 1) {
		// Grass: blades as short vertical streaks, darker hollows, flowers where param > 0.
		float streak = N(vec2(p.x * 2.2, p.y * 0.7), 0.25).g;
		col = mix(col, hi * 1.18, smoothstep(0.6, 0.82, streak) * 0.55);
		col = mix(col, lo * 0.78, smoothstep(0.45, 0.2, streak) * 0.35);
		if (param > 0.0) {
			vec4 f = N(p + vec2(91.0, 37.0), 0.22);
			float dot_ = smoothstep(0.62, 0.5, f.b) * step(1.0 - param * 2.5, f.a);
			col = mix(col, f.a > 1.0 - param * 1.25 ? a1 : a2, dot_);
		}
	} else if (pat == 2) {
		// Dirt and roads: grains and a few pebbles.
		vec4 c = N(p + vec2(13.0, 71.0), 0.3);
		col = mix(col, a2, smoothstep(0.62, 0.85, N(p, 0.12).g) * 0.5);
		float peb = smoothstep(0.55, 0.45, c.b) * step(0.72, c.a);
		col = mix(col, a1 * (0.85 + 0.3 * c.a), peb);
	} else if (pat == 3) {
		// Cobbles: stones from the cellular noise, dark mortar between them.
		vec4 c = N(p, 0.8);
		vec3 stone = mix(lo, hi, c.a * 0.7 + md.g * 0.3);
		stone *= 1.0 + clamp(bevel(p, 0.8) * 2.5, -0.25, 0.25);
		float edge = smoothstep(0.8, 0.95, c.b);
		col = mix(stone, a1, edge * 0.8);
	} else if (pat == 4) {
		// Planks: three boards a cell, staggered end seams, grain along the board.
		float by = p.y / (cell / 3.0);
		float row = floor(by);
		float h = hash1(vec2(row, 3.0));
		float grain = N(vec2(p.x * 0.35, p.y * 5.0), 0.5).g;
		col = mix(lo, hi, grain) * (0.86 + 0.24 * h);
		float seam = step(fract(by), 0.06);
		float endx = fract(p.x / (cell * 2.0) + h);
		seam = max(seam, step(endx, 0.012));
		col = mix(col, a1, seam);
	} else if (pat == 5) {
		// Flagstones: two big slabs a cell each way, rows offset by half, a tint per slab.
		float bs = cell * 0.5;
		float ry = floor(p.y / bs);
		vec2 q = vec2(p.x / bs + 0.5 * mod(ry, 2.0), p.y / bs);
		vec2 f = fract(q);
		float h = hash1(floor(q));
		col = mix(lo, hi, h * 0.6 + md.g * 0.4);
		float e = min(min(f.x, f.y), min(1.0 - f.x, 1.0 - f.y));
		col = mix(col, a1, smoothstep(0.05, 0.02, e));
		col *= 1.0 - cracks(p, 3.0) * 0.35;
	} else if (pat == 6) {
		// Sand: wind ripples and the odd shell.
		float r = sin((p.y + p.x * 0.3 + big * 90.0) * 0.32);
		col *= 0.96 + 0.05 * r;
		vec4 c = N(p + vec2(40.0, 11.0), 0.3);
		col = mix(col, a1, smoothstep(0.35, 0.25, c.b) * step(0.93, c.a));
	} else if (pat == 7) {
		// Snow: soft drifts tinted blue in the hollows, sparkles.
		col = mix(col, lo * vec3(0.94, 0.97, 1.04), smoothstep(0.55, 0.25, big) * 0.3);
		col = mix(col, a1, step(0.9, N(p, 0.15).g) * 0.8);
	} else if (pat == 8) {
		// Ice: a pale sheen and white cracks.
		col = mix(col, a1, smoothstep(0.86, 0.95, N(p, 1.4).b) * 0.7);
		col = mix(col, a1, smoothstep(0.7, 0.9, N(vec2(p.x + p.y, p.y - p.x) * 0.7, 1.0).r) * 0.25);
	} else if (pat == 9) {
		// Fallen leaves over earth.
		vec4 c = N(p + vec2(7.0, 19.0), 0.2);
		float leaf = smoothstep(0.75, 0.6, c.b);
		vec3 lc = c.a < 0.33 ? a1 : (c.a < 0.66 ? a2 : mix(a1, a2, 0.5) * 0.8);
		col = mix(col, lc * (0.85 + 0.3 * md.g), leaf * step(0.25, c.a + md.g * 0.3));
	} else if (pat == 10) {
		// Mud: dark wet patches with a sky sheen.
		col = mix(col, lo * 0.8, smoothstep(0.5, 0.7, big));
		col = mix(col, a1, smoothstep(0.7, 0.85, N(p + vec2(30.0, 0.0), 0.6).r) * 0.12);
	} else if (pat == 11) {
		// Lava: a dark crust with glowing cracks that breathe.
		vec4 c = N(p, 1.1);
		float crack = smoothstep(0.7, 0.92, c.b);
		float glow = 0.7 + 0.3 * sin(TIME * 1.7 + c.a * 6.28);
		col = mix(col, mix(a1, a2, crack * glow), crack * glow);
		col = mix(col, a1, smoothstep(0.75, 0.9, N(p + vec2(TIME * 3.0, 0.0), 0.8).r) * 0.25);
	} else if (pat == 12) {
		// Water: two drifting wave fields, bright crests.
		float w1 = N(p + vec2(TIME * 9.0, TIME * 4.0), 0.7).r;
		float w2 = N(p - vec2(TIME * 6.0, -TIME * 7.0), 0.45).g;
		col = mix(lo, hi, smoothstep(0.3, 0.75, w1 * 0.6 + w2 * 0.4));
		float crest = smoothstep(0.035, 0.0, abs(w1 - w2 - 0.05));
		col = mix(col, a1, crest * 0.45);
	} else if (pat == 13) {
		// A pit: near black.
		col = mix(lo, hi, md.g * 0.6);
	} else if (pat == 14) {
		// A rug: woven red with a gold border round each square.
		col = mix(lo, hi, N(vec2(p.x * 3.0, p.y * 3.0), 0.5).g);
		float e = min(min(loc.x, loc.y), min(1.0 - loc.x, 1.0 - loc.y));
		col = mix(col, a1, step(0.07, e) * step(e, 0.12));
		col = mix(col, a1 * 0.9, smoothstep(0.14, 0.12, length(loc - 0.5)));
	} else if (pat == 15) {
		// Straw: crossing stalks.
		float s1 = N(vec2(p.x * 0.5 + p.y * 1.5, p.y * 0.4 - p.x * 1.2), 0.3).g;
		col = mix(col, a1, smoothstep(0.6, 0.75, s1) * 0.6);
		col = mix(col, hi * 1.1, smoothstep(0.3, 0.15, s1) * 0.4);
	} else if (pat == 16) {
		// Rocky ground (caves, badlands, ash, basalt): cracks and pebbles.
		float k = cracks(p, 2.6);
		col = mix(col, a1, k * 0.6);
		vec4 g = N(p + vec2(53.0, 29.0), 0.3);
		col = mix(col, a2, smoothstep(0.38, 0.28, g.b) * step(0.9, g.a));
	} else if (pat == 17) {
		// Moss and fungus mats: soft spots and tiny glowing points.
		vec4 c = N(p + vec2(17.0, 5.0), 0.35);
		col = mix(col, a1, smoothstep(0.55, 0.35, c.b) * step(0.55, c.a) * 0.8);
		col = mix(col, a2, smoothstep(0.3, 0.2, c.b) * step(0.9, c.a));
	} else if (pat == 18) {
		// Crystal-flecked stone: rock with glints.
		vec4 c = N(p, 0.6);
		col *= 1.0 - cracks(p, 2.4) * 0.35;
		col = mix(col, a1, smoothstep(0.9, 0.98, c.b) * step(0.85, c.a));
		col = mix(col, a2, smoothstep(0.35, 0.25, c.b) * step(0.95, c.a));
	} else if (pat == 20) {
		// Rough rock: lumpy, cracked.
		vec4 c = N(p, 1.2);
		vec2 bl = crowns(p, 1.1);
		col = mix(lo, hi, clamp(0.2 + bl.x * 0.35 + bl.y * 3.0 + md.g * 0.3, 0.0, 1.0));
		col *= 1.0 - cracks(p, 2.0) * 0.35;
		if (param > 0.0) {
			col = mix(col, a2, smoothstep(0.9, 0.97, c.b) * step(1.0 - param, c.a));
		}
	} else if (pat == 21) {
		// Bricks: four courses a cell, offset by half.
		float bh = cell / 4.0;
		float ry = floor(p.y / bh);
		vec2 q = vec2(p.x / (bh * 2.0) + 0.5 * mod(ry, 2.0), p.y / bh);
		vec2 f = fract(q);
		col = mix(lo, hi, hash1(floor(q)) * 0.7 + md.g * 0.3);
		float e = min(min(f.x * 2.0, f.y), min((1.0 - f.x) * 2.0, 1.0 - f.y));
		col = mix(col, a1, smoothstep(0.1, 0.05, e));
	} else if (pat == 22) {
		// Timber: boards running across.
		float by = p.y / (cell / 4.0);
		float grain = N(vec2(p.x * 0.3, p.y * 5.0), 0.5).g;
		col = mix(lo, hi, grain) * (0.86 + 0.24 * hash1(vec2(floor(by), 9.0)));
		col = mix(col, a1, step(fract(by), 0.08));
	} else if (pat == 23) {
		// Palisade logs: three rounded uprights a cell.
		float lx = fract(p.x / (cell / 3.0));
		float round_ = sin(lx * 3.14159);
		float grain = N(vec2(p.x * 3.0, p.y * 0.4), 0.5).g;
		col = mix(lo, hi, grain * 0.5 + 0.5) * (0.55 + 0.5 * round_);
		col = mix(col, a1, smoothstep(0.08, 0.0, min(lx, 1.0 - lx)));
	} else if (pat == 24) {
		// Dressed stone blocks: two courses a cell.
		float bh = cell / 2.0;
		float ry = floor(p.y / bh);
		vec2 q = vec2(p.x / (bh * 1.5) + 0.5 * mod(ry, 2.0), p.y / bh);
		vec2 f = fract(q);
		col = mix(lo, hi, hash1(floor(q)) * 0.6 + md.g * 0.4);
		float e = min(min(f.x * 1.5, f.y), min((1.0 - f.x) * 1.5, 1.0 - f.y));
		col = mix(col, a1, smoothstep(0.06, 0.03, e));
	} else if (pat == 25) {
		// Foliage: leafy clumps, each brighter towards its middle; flowers where param > 0.
		// Tree crowns: rounded domes lit from the north-west, leafy speckle, dark gaps between them.
		vec2 cr = crowns(p, 1.5);
		float leaf = N2(p, 0.35).b;
		col = mix(lo, hi, clamp(0.25 + cr.x * 0.45 + cr.y * 5.0, 0.0, 1.0)) * (0.78 + 0.44 * leaf);
		col = mix(a1, col, smoothstep(0.02, 0.22, cr.x));
		if (param > 0.0) {
			vec4 f = N(p + vec2(23.0, 61.0), 0.18);
			col = mix(col, a2, smoothstep(0.4, 0.3, f.b) * step(1.0 - param, f.a));
		}
	} else if (pat == 26) {
		// Living wood: bark grain running up and down.
		float grain = N(vec2(p.x * 4.0, p.y * 0.3), 0.5).g;
		col = mix(lo, hi, grain);
		col = mix(col, a1, smoothstep(0.25, 0.1, grain) * 0.6);
	}
	return col;
}

void fragment() {
	vec2 cf = wpos / cell;
	ivec2 c = ivec2(floor(cf));
	if (c.x < 0 || c.y < 0 || c.x >= int(map_size.x) || c.y >= int(map_size.y)) {
		COLOR = vec4(0.043, 0.035, 0.063, 1.0);
	} else {
		vec2 f = fract(cf);
		vec2 lp = f * cell;
		int id = mat_at(c);
		vec3 col;
		if (is_wall(id)) {
			// A wall: a lit top, a dark rim on sides open to the floor, and a front face to the south.
			bool wn = is_wall(mat_at(c + ivec2(0, -1)));
			bool ws = is_wall(mat_at(c + ivec2(0, 1)));
			bool ww = is_wall(mat_at(c + ivec2(-1, 0)));
			bool we = is_wall(mat_at(c + ivec2(1, 0)));
			vec3 rim = M(id, 2).rgb;
			float face = cell * 0.2;
			// Deep inside a wall mass (no open ground on any side or corner): darker and quieter, so rooms read.
			bool inner = wn && ws && ww && we && is_wall(mat_at(c + ivec2(-1, -1))) && is_wall(mat_at(c + ivec2(1, -1)))
				&& is_wall(mat_at(c + ivec2(-1, 1))) && is_wall(mat_at(c + ivec2(1, 1)));
			bool leafy = pat_of(id) == 25;
			if (leafy) {
				col = shade(id, wpos, f);
				if (inner) col *= 0.75;
				// Open sides: crowns end raggedly and the floor beside shows through, with a shadow under the canopy.
				float wob = 7.0 + 9.0 * N(wpos + vec2(3.0, 41.0), 0.4).r;
				float best = 99.0;
				ivec2 open_c = c;
				if (!wn && lp.y < best) { best = lp.y; open_c = c + ivec2(0, -1); }
				if (!ws && cell - lp.y < best) { best = cell - lp.y; open_c = c + ivec2(0, 1); }
				if (!ww && lp.x < best) { best = lp.x; open_c = c + ivec2(-1, 0); }
				if (!we && cell - lp.x < best) { best = cell - lp.x; open_c = c + ivec2(1, 0); }
				if (best < wob + 2.0) {
					float cut = 1.0 - smoothstep(wob - 2.0, wob + 2.0, best);
					cut *= 1.0 - smoothstep(0.35, 0.6, crowns(wpos, 1.5).x);
					vec3 floor_c = shade(mat_at(open_c), wpos, f) * 0.62;
					col = mix(col, floor_c, cut);
				}
			} else if (!ws && lp.y > cell - face) {
				// Front face: the material darkened, a lighter lip at the top, a dark foot.
				vec3 fc = shade(id, vec2(wpos.x, wpos.y * 0.5), f) * 0.55;
				float k = (lp.y - (cell - face)) / face;
				col = mix(fc * 1.25, fc * 0.7, k);
				col = mix(col, rim * 0.6, step(cell - 2.5, lp.y));
			} else {
				col = shade(id, wpos, f) * 1.05;
				if (inner) {
					col = pat_of(id) == 25 ? col * 0.72 : mix(rim, M(id, 0).rgb, 0.45 + 0.25 * N(wpos, 2.0).r);
				}
				float r = 3.0;
				float e = 1.0;
				if (!wn) e = min(e, lp.y / r);
				if (!ww) e = min(e, lp.x / r);
				if (!we) e = min(e, (cell - lp.x) / r);
				col = mix(rim, col, clamp(e, 0.0, 1.0));
				// Light from the north-west: the top's edges catch it.
				if (!wn) col *= 1.0 + 0.12 * smoothstep(8.0, 0.0, lp.y);
			}
		} else {
			col = shade(id, wpos, f);
			int grp = group_of(id);
			// Blending: the nearest side, the other nearest side and the corner between them. A neighbour of the
			// same group with a higher priority reaches in with a ragged edge.
			if (grp > 0) {
				int dx = f.x < 0.5 ? -1 : 1;
				int dy = f.y < 0.5 ? -1 : 1;
				float ex = f.x < 0.5 ? lp.x : cell - lp.x;
				float ey = f.y < 0.5 ? lp.y : cell - lp.y;
				float pr = prio_of(id);
				float wob = blend_px * (0.35 + 1.3 * N(wpos + vec2(5.0, 9.0), 0.35).r);
				float best = 0.0;
				int bid = id;
				for (int k = 0; k < 3; k++) {
					ivec2 o = k == 0 ? ivec2(dx, 0) : (k == 1 ? ivec2(0, dy) : ivec2(dx, dy));
					ivec2 nc = c + o;
					if (nc.x < 0 || nc.y < 0 || nc.x >= int(map_size.x) || nc.y >= int(map_size.y)) continue;
					int nid = mat_at(nc);
					if (nid == id || group_of(nid) != grp || prio_of(nid) <= pr) continue;
					float d = k == 0 ? ex : (k == 1 ? ey : length(vec2(ex, ey)));
					float w = 1.0 - smoothstep(wob - 2.0, wob + 2.0, d);
					if (w > best) { best = w; bid = nid; }
				}
				if (best > 0.0) col = mix(col, shade(bid, wpos, f), best);
			}
			// Water: foam along the shore. Dry land: a damp edge beside water.
			bool water = pat_of(id) == 12;
			for (int k = 0; k < 4; k++) {
				ivec2 o = k == 0 ? ivec2(1, 0) : (k == 1 ? ivec2(-1, 0) : (k == 2 ? ivec2(0, 1) : ivec2(0, -1)));
				int nid = mat_at(c + o);
				bool nwater = pat_of(nid) == 12;
				float d = o.x > 0 ? cell - lp.x : (o.x < 0 ? lp.x : (o.y > 0 ? cell - lp.y : lp.y));
				if (water && !nwater && !is_wall(nid)) {
					float fw = 5.0 + 4.0 * N(wpos + vec2(TIME * 5.0, 0.0), 0.3).r;
					col = mix(col, vec3(0.85, 0.92, 0.95), smoothstep(fw, 0.0, d) * 0.5);
				} else if (!water && nwater) {
					col *= 1.0 - smoothstep(10.0, 0.0, d) * 0.25;
				}
			}
			// Floors next to walls: a soft shadow under the wall's face (north) and beside it (west).
			if (is_wall(mat_at(c + ivec2(0, -1)))) col *= 1.0 - smoothstep(14.0, 0.0, lp.y) * 0.35;
			if (is_wall(mat_at(c + ivec2(-1, 0)))) col *= 1.0 - smoothstep(9.0, 0.0, lp.x) * 0.2;
			if (pat_of(id) == 13) {
				// A pit's rim.
				col = mix(col, M(id, 2).rgb, smoothstep(4.0, 0.0, min(min(lp.x, lp.y), min(cell - lp.x, cell - lp.y))));
			}
			int fl = flags_at(c);
			if ((fl & 1) == 1) {
				// Difficult ground: darker, with loose stones (none under furniture, none on ice).
				col *= 0.88;
				if ((fl & 2) == 0 && pat_of(id) != 8) {
					vec4 r = N(wpos + vec2(31.0, 57.0), 0.4);
					float stone = smoothstep(0.5, 0.4, r.b) * step(0.6, r.a);
					vec3 sc = mix(M(id, 1).rgb, vec3(0.55, 0.52, 0.5), 0.35) * (0.8 + clamp(bevel(wpos + vec2(31.0, 57.0), 0.4) * 4.0, -0.3, 0.4));
					float shadow = smoothstep(0.55, 0.45, N(wpos + vec2(29.0, 54.0), 0.4).b) * step(0.6, N(wpos + vec2(29.0, 54.0), 0.4).a);
					col *= 1.0 - shadow * 0.35;
					col = mix(col, sc, stone);
				}
			}
		}
		COLOR = vec4(col, 1.0);
	}
}
