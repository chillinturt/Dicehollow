shader_type canvas_item;
// The World Painter's map look: one planet picture (PlanetView.image) drawn with relief, shallows, wandering borders
// and a texture for each kind of land whose grain stays the same size on screen at every zoom.
// aux (PlanetView.aux_image): R height, G water, B the land's texture (KIND x 25).

uniform sampler2D col_tex : filter_nearest, repeat_disable;
uniform sampler2D aux_near : filter_nearest, repeat_disable;
uniform sampler2D aux_lin : filter_linear, repeat_disable;
uniform vec2 tex_px = vec2(360.0, 180.0);           // the picture's size in texels
uniform vec4 world = vec4(0.0, 0.0, 1000.0, 1000.0); // its area in world cells, from a shared reference point
uniform float spp = 100.0;                           // world cells per screen pixel
uniform int mode = 0;                                // 0 the lands; 1 an overlay (height, temperature...): relief only
uniform bool has_aux = true;

float hash12(vec2 p) {
	p = mod(p, 1024.0);
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash12(i);
	float b = hash12(i + vec2(1.0, 0.0));
	float c = hash12(i + vec2(0.0, 1.0));
	float d = hash12(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	return vnoise(p) * 0.62 + vnoise(p * 2.07 + 7.1) * 0.38;
}

// One octave of world-space noise at 2^k cells, its own pattern per level so a level looks the same whichever
// zoom shows it.
float lvl(vec2 w, float k) {
	float s = exp2(k);
	float km = mod(k + 64.0, 64.0);
	return fbm(w / s + vec2(km * 17.13, km * 5.71));
}

// Texture about `px` screen pixels across at any zoom: the two levels round that size, blended by the zoom.
float grain(vec2 w, float px) {
	float L = log2(max(spp * px, 0.0001));
	float k = floor(L);
	return mix(lvl(w, k), lvl(w, k + 1.0), L - k);
}

void fragment() {
	vec2 texel = 1.0 / tex_px;
	vec2 w = world.xy + UV * world.zw;
	float tw = world.z / tex_px.x;      // world cells per texel
	float tex_screen = tw / spp;        // screen pixels per texel
	// Wandering borders: when a texel is bigger than a couple of screen pixels, look the land up a little off so
	// coasts and the edges between lands wind like real ones instead of stair-stepping.
	vec2 uv = UV;
	float wf = clamp((tex_screen - 1.5) / 2.0, 0.0, 1.0);
	if (wf > 0.0) {
		vec2 q = w / tw;
		vec2 warp = vec2(fbm(q * 0.55), fbm(q * 0.55 + 31.4)) - 0.5;
		warp += (vec2(vnoise(q * 2.3 + 5.0), vnoise(q * 2.3 + 11.0)) - 0.5) * 0.5;
		uv += warp * 1.5 * texel * wf;
	}
	uv = clamp(uv, texel * 0.5, 1.0 - texel * 0.5);
	// (never wander onto the world's edge from inside it: that flecks the polar ice with black)
	if (has_aux && texture(aux_near, uv).b < 0.02 && texture(aux_near, UV).b >= 0.02) {
		uv = UV;
	}
	vec4 col = texture(col_tex, uv);
	vec3 c = col.rgb;
	if (has_aux) {
		vec4 ax = texture(aux_near, uv);
		int kind = int(round(ax.b * 255.0 / 25.0));
		bool water = ax.g > 0.5;
		float hgt = texture(aux_lin, uv).r;
		// Relief: the (smoothed) height, lit from the north-west.
		vec2 e = texel * 1.25;
		float hx = texture(aux_lin, uv + vec2(e.x, 0.0)).r - texture(aux_lin, uv - vec2(e.x, 0.0)).r;
		float hy = texture(aux_lin, uv + vec2(0.0, e.y)).r - texture(aux_lin, uv - vec2(0.0, e.y)).r;
		vec3 n = vec3(-hx * 5.0, -hy * 5.0, 1.0);
		if (mode == 0 && !water && kind != 0) {
			// Fine relief from the grain: mountains rough, woods and dunes rolling, plains gentle.
			float rough = 0.3;
			if (kind == 8) { rough = 1.1; }
			else if (kind == 3) { rough = 0.5; }
			else if (kind == 4) { rough = 0.55; }
			else if (kind == 6) { rough = 0.35; }
			float d = spp * 2.0;
			float g0 = grain(w, 7.0);
			float gx = grain(w + vec2(d, 0.0), 7.0) - g0;
			float gy = grain(w + vec2(0.0, d), 7.0) - g0;
			n += vec3(-gx, -gy, 0.0) * rough * 2.6;
		}
		n = normalize(n);
		vec3 L = normalize(vec3(-0.6, -0.75, 0.9));
		float lit = clamp(dot(n, L) / L.z, 0.0, 1.8);
		if (mode == 0 && water) {
			// Shallows near land, a little surf at the shore, and a slow swell.
			float landish = 0.0;
			for (int i = 0; i < 8; i++) {
				float a = float(i) * 0.785398 + 0.39;
				vec2 o = vec2(cos(a), sin(a)) * texel;
				landish += 1.0 - texture(aux_lin, uv + o * 1.3).g;
				landish += 1.0 - texture(aux_lin, uv + o * 2.8).g;
			}
			landish /= 16.0;
			c = mix(c, vec3(0.27, 0.58, 0.66), clamp(landish * 1.5, 0.0, 0.7));
			float edge = 1.0 - texture(aux_lin, uv).g;
			c = mix(c, vec3(0.82, 0.9, 0.92), smoothstep(0.3, 0.5, edge) * 0.45);
			float swell = grain(w, 10.0);
			c *= 0.93 + 0.13 * swell;
		} else if (mode == 0 && kind != 0) {
			// Lowlands richer, highlands paler; then each land's own texture.
			c *= 0.84 + 0.3 * hgt;
			float g = grain(w, 4.0);
			if (kind == 3) {
				float t = smoothstep(0.5, 0.66, grain(w + vec2(3.3, 9.1), 2.5));
				c = mix(c, c * 0.6, t * 0.75);
				c = mix(c, c * 1.15, smoothstep(0.72, 0.88, g) * 0.5);
			} else if (kind == 4) {
				float s = sin((w.x * 0.8 + w.y * 0.35) / (spp * 4.0) + g * 7.0);
				c *= 0.95 + 0.07 * s;
			} else if (kind == 5) {
				c = mix(c, vec3(0.2, 0.31, 0.3), smoothstep(0.6, 0.7, g) * 0.6);
				c = mix(c, c * 0.75, smoothstep(0.55, 0.7, grain(w + vec2(7.7, 1.3), 2.5)) * 0.4);
			} else if (kind == 6) {
				c *= 0.96 + 0.07 * g;
			} else if (kind == 8) {
				c = mix(c, vec3(0.93, 0.94, 0.97), smoothstep(0.82, 0.92, hgt + (g - 0.5) * 0.1));
			} else if (kind == 9) {
				c = mix(c, vec3(1.0, 0.72, 0.28), smoothstep(0.6, 0.78, g) * 0.6);
			} else if (kind == 7) {
				c *= 0.9 + 0.16 * g;
			} else {
				c *= 0.95 + 0.1 * g;
			}
			c *= mix(1.0, lit, 0.75);
		} else if (kind != 0) {
			c *= mix(1.0, lit, 0.4);
		}
	}
	COLOR = vec4(c, col.a);
}
