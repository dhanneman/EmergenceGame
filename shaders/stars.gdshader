shader_type spatial;
// Star field on a huge sphere around the scene.
render_mode unshaded, cull_front, depth_draw_never;

float hash(vec3 p) {
	return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453);
}

varying vec3 dir;

void vertex() {
	dir = normalize(VERTEX);
}

void fragment() {
	vec3 cell = floor(normalize(dir) * 260.0);
	float h = hash(cell);
	float star = step(0.992, h) * (0.4 + 0.6 * fract(h * 97.0));
	float twinkle = 0.75 + 0.25 * sin(TIME * (1.0 + fract(h * 13.0) * 3.0) + h * 40.0);
	ALBEDO = vec3(0.01, 0.02, 0.05) + vec3(0.8, 0.9, 1.0) * star * twinkle;
}
