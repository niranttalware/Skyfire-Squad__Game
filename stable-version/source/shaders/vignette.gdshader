shader_type canvas_item;
// Soft dark screen corners; they turn red when you are nearly dead.
uniform float danger = 0.0;

void fragment() {
	vec2 p = UV - 0.5;
	float v = smoothstep(0.16, 0.62, dot(p, p) * 1.25);
	float beat = danger * (0.65 + 0.35 * sin(TIME * 6.0));
	COLOR = vec4(mix(vec3(0.0), vec3(0.55, 0.0, 0.0), step(0.01, danger)), v * mix(0.6, 1.0, beat) + beat * 0.12);
}
