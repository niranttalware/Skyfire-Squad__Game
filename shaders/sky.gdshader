shader_type canvas_item;
// Parallax backdrop: sky, sun or moon, clouds and four layers of distant scenery.
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec2 cam = vec2(0.0);
uniform float aspect = 1.78;
uniform vec3 sky_top : source_color;
uniform vec3 sky_low : source_color;
uniform vec3 far_col : source_color;
uniform vec3 near_col : source_color;
uniform vec3 sun_col : source_color;
uniform int style = 0;   // 0 jungle, 1 cavern, 2 snow, 3 desert, 4 city, 5 volcanoes, 6 stone pillars in the mist, 7 neon city
uniform bool night = false;

float n(vec2 p) { return texture(noise_tex, p).r; }
float n1(float x, float s) { return textureLod(noise_tex, vec2(x, s), 0.0).r; }

float ridge(float x, float i) {
	float h = 0.55 * n1(x * 0.11, 0.13 + i * 0.21) + 0.2 * n1(x * 0.41, 0.4 + i * 0.17);
	if (style == 0) {
		h += 0.05 * n1(x * 2.3, 0.1 + i * 0.2) + (0.018 + 0.008 * i) * n1(x * 9.0, 0.7 + i * 0.1) + 0.012 * n1(x * 23.0, 0.35);
	} else if (style == 2) {
		h += 0.16 * abs(fract(x * 0.9 + n1(x * 0.1, 0.8)) - 0.5);
		float c = x * (17.0 + i * 2.0);
		if (i > 1.5) h += 0.075 * n1(floor(c) * 0.171, 0.6) * (1.0 - 2.0 * abs(fract(c) - 0.5));
	} else if (style == 3) {
		h = 0.18 + 0.3 * smoothstep(0.47, 0.53, n1(x * 0.23, 0.2 + i * 0.23)) + 0.06 * n1(x * 0.5, i * 0.4);
	} else if (style == 5) {
		float w = abs(fract(x * 0.42 + i * 0.31) - 0.5) * 2.0;      // one cone after the other, with a flat top
		h = 0.1 + 0.62 * pow(1.0 - max(w, 0.09), 2.4) + 0.05 * n1(x * 1.9, 0.3 + i * 0.2);
	} else if (style == 6) {
		h = 0.1 + 0.52 * smoothstep(0.52, 0.6, n1(x * 0.62, 0.2 + i * 0.23)) * (0.6 + 0.6 * n1(x * 0.2, 0.5)) + 0.05 * n1(x * 2.1, 0.4);
	} else if (style == 4 || style == 7) {
		float c = floor(x * (3.6 + i));
		h = 0.18 + 0.42 * n1(c * 0.173, 0.31 + i * 0.19);
	}
	return h;
}

void fragment() {
	vec2 uv = UV;
	float x0 = (uv.x - 0.5) * aspect;
	vec3 c = mix(sky_top, sky_low, pow(clamp(uv.y * 1.25, 0.0, 1.0), 1.2));
	vec2 sp = vec2(0.42 - cam.x * 0.00001, 0.2 + cam.y * 0.00001);
	float sd = length(vec2(x0 - sp.x, uv.y - sp.y));
	c += sun_col * (0.55 * exp(-sd * 5.0) + smoothstep(0.05, 0.03, sd) * 0.8);
	if (night) {
		vec2 g = vec2(x0, uv.y) * 46.0;
		vec2 id = floor(g);
		float s = fract(sin(dot(id, vec2(12.98, 78.23))) * 43758.5);
		c += vec3(0.8) * step(0.93, s) * smoothstep(0.09, 0.0, length(fract(g) - 0.5)) * (1.0 - uv.y);
	} else {
		float cl = n(vec2(x0 * 0.16 + TIME * 0.0016 + cam.x * 0.00001, uv.y * 0.55)) * 0.7 + n(vec2(x0 * 0.5 + TIME * 0.003, uv.y * 1.6)) * 0.3;
		c = mix(c, style == 5 ? vec3(0.2, 0.07, 0.08) : vec3(1.0), 0.6 * smoothstep(0.5, 0.72, cl) * smoothstep(0.62, 0.1, uv.y));
	}
	for (int k = 0; k < 4; k++) {
		float i = float(k);
		float x = x0 * (1.25 - i * 0.12) + cam.x * (0.00004 + 0.00008 * i) + i * 3.7;
		float base = 0.47 + i * 0.13 - (cam.y - 1300.0) * (0.00003 + 0.00005 * i);
		float top = base + 0.16 - ridge(x, i) * 0.6;
		float a = smoothstep(top - 0.0015, top + 0.0015, uv.y);
		vec3 rc = mix(far_col, near_col, i / 3.0);
		if (style == 2) rc = mix(rc, vec3(0.94, 0.97, 1.0), 0.75 * smoothstep(0.09, 0.0, uv.y - top + 0.05 * n(vec2(x * 0.7, uv.y * 2.0))) * step(i, 1.5));
		rc *= 0.9 + 0.25 * n(vec2(x * 0.6, uv.y * 1.3));
		if (style == 5) {       // glowing top and streams of lava
			float w = fract(x * 0.42 + i * 0.31) - 0.5;
			float down = uv.y - top;
			float s = abs(w + 0.03 * (n1(uv.y * 1.7, 0.2 + i * 0.3) - 0.5) - 0.02 * sin(i * 2.0));
			rc += vec3(1.0, 0.36, 0.08) * (0.9 * exp(-down * 30.0) * smoothstep(0.1, 0.02, abs(w)) + 0.8 * smoothstep(0.011, 0.002, s) * smoothstep(0.26, 0.0, down));
		}
		if (style == 4 || style == 7) {
			vec2 w = vec2(x * (3.6 + i) * 7.0, uv.y * 62.0);
			float lit = step(0.63, fract(sin(dot(floor(w), vec2(41.3, 17.7))) * 9341.7));
			vec2 q = abs(fract(w) - 0.5);
			vec3 lamp = style == 4 ? vec3(1.0, 0.72, 0.35) : mix(vec3(1.0, 0.25, 0.7), vec3(0.25, 0.85, 1.0), step(0.5, fract(floor(w.x) * 0.37 + i * 0.5)));
			rc += lamp * 0.4 * lit * step(q.x, 0.24) * step(q.y, 0.28) * step(top + 0.012, uv.y);
		}
		rc = mix(rc, sky_low, 0.5 * smoothstep(0.02, 0.42, uv.y - top));   // haze in the valleys
		c = mix(c, rc, a);
	}
	COLOR = vec4(c, 1.0);
}
