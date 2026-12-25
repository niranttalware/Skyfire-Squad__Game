shader_type canvas_item;
// The sky behind the menus: night above, a burning horizon, a big planet and a sea of clouds.
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float aspect = 1.78;

float n(vec2 p) { return textureLod(noise_tex, p, 0.0).r; }

void fragment() {
	vec2 uv = UV;
	vec2 p = vec2((uv.x - 0.5) * aspect, uv.y);
	vec3 c = mix(vec3(0.02, 0.045, 0.12), vec3(0.06, 0.17, 0.36), smoothstep(0.0, 0.5, uv.y));
	c = mix(c, vec3(0.95, 0.42, 0.16), 0.85 * smoothstep(0.38, 0.72, uv.y));
	c = mix(c, vec3(1.0, 0.72, 0.38), 0.6 * smoothstep(0.62, 0.74, uv.y));
	// stars
	vec2 g = p * 60.0;
	float s = fract(sin(dot(floor(g), vec2(12.98, 78.23))) * 43758.5);
	float tw = 0.6 + 0.4 * sin(TIME * 1.5 + s * 90.0);
	c += step(0.95, s) * smoothstep(0.12, 0.0, length(fract(g) - 0.5)) * tw * smoothstep(0.5, 0.1, uv.y);
	// planet
	vec2 d = p - vec2(0.42, 0.3);
	float r = length(d);
	float disc = smoothstep(0.232, 0.228, r);
	float lit = clamp(dot(d / 0.23, normalize(vec2(-0.5, 0.75))) * 0.6 + 0.4, 0.05, 1.0);
	vec3 pc = mix(vec3(0.1, 0.2, 0.42), vec3(0.5, 0.75, 0.95), lit) * (0.75 + 0.5 * n(vec2(d.x * 0.5 + d.y * 0.4, d.y * 2.4)));
	c = mix(c, pc, disc * 0.8);
	c += vec3(0.2, 0.55, 0.9) * 0.35 * exp(-max(r - 0.23, 0.0) * 16.0) * (1.0 - disc);
	// high thin clouds
	float hi = n(vec2(p.x * 0.35 + TIME * 0.003, uv.y * 1.5));
	c = mix(c, vec3(0.75, 0.5, 0.55), 0.35 * smoothstep(0.52, 0.8, hi) * smoothstep(0.15, 0.5, uv.y));
	// sea of clouds
	for (int k = 0; k < 4; k++) {
		float i = float(k);
		float x = p.x * (0.75 - i * 0.12) + TIME * (0.003 + 0.004 * i) + i * 2.3;
		float top = 0.7 + i * 0.075 - 0.15 * (n(vec2(x * 0.5, i * 0.31)) - 0.4) - 0.045 * n(vec2(x * 2.2, i * 0.17 + 0.5));
		float a = smoothstep(top, top + 0.035, uv.y);
		vec3 cc = mix(vec3(1.0, 0.63, 0.4), vec3(0.09, 0.15, 0.32), clamp(i * 0.3 + (uv.y - top) * 3.0, 0.0, 1.0));
		c = mix(c, cc, a * 0.92);
	}
	COLOR = vec4(c, 1.0);
}
