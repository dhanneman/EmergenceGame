shader_type spatial;
// Soft glow around the globe. Drawn on a slightly larger sphere, inside faces only.
render_mode unshaded, cull_front, blend_add, depth_draw_never;

uniform vec3 glow_color : source_color = vec3(0.15, 0.55, 1.0);

void fragment() {
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float glow = pow(facing, 5.0);
	ALBEDO = glow_color * glow * 1.2;
}
