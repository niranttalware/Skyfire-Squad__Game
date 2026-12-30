shader_type canvas_item;
// Fills the letters of the title from top to bottom with three colours; a shine runs over them now and then.
uniform vec4 top : source_color;
uniform vec4 mid : source_color;
uniform vec4 low : source_color;
uniform float from_y = 16.0;
uniform float to_y = 104.0;
varying vec2 at;

void vertex() {
	at = VERTEX;
}

void fragment() {
	float k = clamp((at.y - from_y) / (to_y - from_y), 0.0, 1.0);
	vec3 c = k < 0.5 ? mix(top.rgb, mid.rgb, k * 2.0) : mix(mid.rgb, low.rgb, k * 2.0 - 1.0);
	float shine = at.x + at.y * 0.35 - mod(TIME, 5.0) * 700.0 + 100.0;
	c += vec3(0.55) * smoothstep(34.0, 0.0, abs(shine));
	COLOR.rgb = min(c, vec3(1.0));
}
