shader_type canvas_item;
render_mode blend_disabled;
// Paints rock, cave walls, the grass/snow/sand crust and lamp light into a picture, ONCE when
// the map loads (much too slow to do every frame on a phone). terrain.gdshader shows the picture.
// Alpha = how much crust there is (the outline is softer there).
uniform vec2 tile_pos;
uniform vec2 tile_size;
uniform sampler2D field : filter_linear, repeat_disable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec2 world = vec2(4224.0, 2432.0);
uniform vec2 dims = vec2(265.0, 153.0);
uniform float cell = 16.0;
uniform vec3 rock_a : source_color;
uniform vec3 rock_b : source_color;
uniform vec3 top_a : source_color;
uniform vec3 top_b : source_color;
uniform float top_size = 14.0;
uniform float back_light = 0.34;
uniform bool metal = false;
uniform float lava = 0.0;       // 1 = the big cracks glow
uniform vec4 lights[32];        // x, y, radius, strength
uniform vec4 light_cols[32];
uniform int light_count = 0;

vec4 fld(vec2 p) { return texture(field, (p / cell + 0.5) / dims); }
float n(vec2 p) { return texture(noise_tex, p).r; }

vec3 rock(vec2 p) {
	if (metal) {
		vec2 g = mod(p, vec2(128.0, 96.0));
		vec2 e = min(g, vec2(128.0, 96.0) - g);
		float m = min(e.x, e.y);
		float tone = 0.45 + 0.3 * n(floor(p / vec2(128.0, 96.0)) * 0.37) + 0.35 * (n(p / 700.0) - 0.5);
		vec3 c = mix(rock_b, rock_a, tone);
		c *= mix(0.55, 1.0, smoothstep(0.5, 3.0, m));
		c += 0.06 * (1.0 - smoothstep(3.0, 5.0, m)) * step(3.0, m);
		float rivet = 1.0 - smoothstep(2.0, 3.2, length(e - vec2(11.0)));
		c += rivet * 0.12;
		c = mix(c, vec3(0.33, 0.17, 0.09), 0.45 * smoothstep(0.56, 0.75, n(p / vec2(260.0, 620.0))));
		return c;
	}
	// cracked stone: g = distance to the nearest crack, b = tone of each block
	vec2 q = p + 60.0 * (vec2(n(p / 700.0), n(p / 700.0 + 0.5)) - 0.5);
	vec3 s1 = texture(noise_tex, q / vec2(760.0, 560.0)).rgb;
	float s2 = texture(noise_tex, (q + vec2(-6.0, 7.0)) / vec2(760.0, 560.0)).g;
	vec3 s3 = texture(noise_tex, q / vec2(290.0, 230.0) + 0.3).rgb;
	float mid = n(q / 330.0) - n((q + vec2(-7.0, 9.0)) / 330.0);
	vec3 c = mix(rock_b, rock_a, clamp(0.2 + 0.45 * n(q / 1100.0) + 0.45 * s1.b, 0.0, 1.0));
	c *= mix(0.42, 1.0, smoothstep(0.02, 0.2, s1.g));                // big cracks
	c *= mix(0.78, 1.0, smoothstep(0.02, 0.22, s3.g));               // small cracks
	c *= 1.0 + 1.5 * clamp(s1.g - s2, -0.25, 0.25) + 0.9 * mid + 0.16 * (s3.b - 0.5);
	return c;
}

vec3 lamp_light(vec2 p, float depth) {
	vec2 h = vec2(n((p + vec2(8.0, 0.0)) / 330.0) - n((p - vec2(8.0, 0.0)) / 330.0), n((p + vec2(0.0, 8.0)) / 330.0) - n((p - vec2(0.0, 8.0)) / 330.0));
	vec3 sum = vec3(0.0);
	for (int i = 0; i < light_count; i++) {
		vec2 to = lights[i].xy - p;
		float dist = length(to);
		float a = max(0.0, 1.0 - dist / lights[i].z);
		if (a > 0.0) {
			float bump = clamp(0.75 - dot(h, to / max(dist, 1.0)) * 2.6, 0.3, 1.6);
			sum += light_cols[i].rgb * a * a * bump * lights[i].w;
		}
	}
	return sum * (1.0 - smoothstep(15.0, 110.0, depth));
}

void fragment() {
	vec2 p = tile_pos + UV * tile_size;
	vec4 f = fld(p);
	float d = f.r;
	// wall behind caves
	float back_a = smoothstep(-2.0, 14.0, f.g);
	float solid = step(back_a > 0.0 ? 0.0 : -10.0, d);     // rock colour reaches a bit past the edge
	float crust = 0.0;
	vec3 light = lamp_light(p, d);
	vec3 wall = vec3(0.0);
	if (solid < 1.0) {
		wall = rock(p * 0.8 + 300.0);
		wall = metal ? rock(p) : mix(rock_b * 1.15, wall, 0.6);
		wall = mix(vec3(dot(wall, vec3(0.3, 0.59, 0.11))), wall, 0.5) * vec3(0.8, 0.9, 1.08);   // cooler and greyer than the ground
	}
	vec3 back = wall * back_light;
	back *= mix(0.3, 1.0, smoothstep(0.0, 70.0, -d));
	back += wall * light * 0.45;
	vec3 col = back;
	if (solid > 0.0) {
		vec2 g = vec2(fld(p + vec2(9.0, 0.0)).r - fld(p - vec2(9.0, 0.0)).r,
				fld(p + vec2(0.0, 9.0)).r - fld(p - vec2(0.0, 9.0)).r);
		vec2 nr = g / max(length(g), 0.001);
		vec3 r = rock(p);
		vec3 raw = r;
		float edge = 1.0 - smoothstep(0.0, 34.0, d);
		r *= mix(1.0, 0.3, smoothstep(20.0, 230.0, d));
		r *= 1.12 + edge * (0.7 * nr.y + 0.12 * nr.x + 0.28);          // light from above
		float t = top_size * (0.65 + 0.9 * n(p / vec2(95.0, 400.0)));
		float up = smoothstep(0.45, 0.72, nr.y);
		crust = up * (1.0 - smoothstep(t - 1.5, t + 1.5, d));
		vec3 tc = mix(top_a, top_b, clamp(d / t + 0.5 * (n(p / 60.0) - 0.5), 0.0, 1.0));
		r *= 1.0 - 0.45 * up * (1.0 - crust) * (1.0 - smoothstep(t, t + 14.0, d));
		r = mix(r, tc, crust);
		raw = mix(raw, tc, crust);
		r *= mix(1.0, 0.62, smoothstep(0.0, 30.0, f.g) * smoothstep(40.0, 200.0, f.g));   // darker underground
		r += raw * light;
		col = mix(back, r, solid);
	}
	if (lava > 0.0) {
		vec2 q = solid > 0.0 ? p : p * 0.8 + 300.0;
		q += 60.0 * (vec2(n(q / 700.0), n(q / 700.0 + 0.5)) - 0.5);
		float crack = texture(noise_tex, q / vec2(760.0, 560.0)).g;
		float hot = smoothstep(0.47, 0.66, n(p / 1500.0 + 0.2) + 0.1 * smoothstep(1300.0, 3000.0, p.y));      // not everywhere, more below
		float near = solid > 0.0 ? (1.0 - smoothstep(60.0, 260.0, d)) * (1.0 - crust) : 0.13;
		col += lava * hot * near * (vec3(1.0, 0.24, 0.04) * 0.55 * (1.0 - smoothstep(0.0, 0.2, crack)) + vec3(1.0, 0.62, 0.2) * (1.0 - smoothstep(0.02, 0.07, crack)));
	}
	COLOR = vec4(col, crust);
}
