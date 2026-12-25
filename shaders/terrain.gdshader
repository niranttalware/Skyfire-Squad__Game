shader_type canvas_item;
// Shows the rock picture made by terrain_bake.gdshader, with sharp edges from the map's
// distance field and light from gunfire and explosions.
uniform sampler2D field : filter_linear, repeat_disable;
uniform sampler2D baked : filter_linear, repeat_disable;
uniform vec2 dims = vec2(265.0, 153.0);
uniform float cell = 16.0;
uniform vec2 tile_pos;
uniform vec2 tile_size;
uniform vec4 lights[4];        // x, y, radius, strength
uniform vec4 light_cols[4];
uniform int light_count = 0;

void fragment() {
	vec2 p = tile_pos + UV * tile_size;
	vec2 f = texture(field, (p / cell + 0.5) / dims).rg;
	float aa = max(fwidth(f.r), 0.6);
	float solid = smoothstep(-aa, aa, f.r);
	float a = max(solid, smoothstep(-2.0, 14.0, f.g));
	if (a <= 0.0) {
		discard;
	}
	vec4 b = texture(baked, UV);
	vec3 sum = vec3(0.0);
	for (int i = 0; i < light_count; i++) {
		float k = max(0.0, 1.0 - length(lights[i].xy - p) / lights[i].z);
		sum += light_cols[i].rgb * k * k * lights[i].w;
	}
	vec3 col = b.rgb * (1.0 + sum * (1.0 - smoothstep(15.0, 110.0, f.r)));
	float inside = mix(0.35, 1.0, smoothstep(0.5, 3.2, f.r + b.a * 2.0));
	float outside = mix(0.35, 1.0, smoothstep(0.3, 2.6, -f.r + b.a * 2.0));
	col *= mix(outside, inside, solid);   // dark outline
	COLOR = vec4(col, a);
}
