shader_type spatial;
// The Earth globe. Everything is drawn from two baked textures plus a tiny
// per-region data texture that the game updates every frame.
render_mode unshaded, cull_back;

// R = region index (255 = ocean), G = distance from region seed, B = border.
uniform sampler2D region_map : filter_nearest, repeat_enable;
uniform sampler2D lights_map : filter_linear, repeat_enable;
// 32x1. R = infection 0..1, G = quarantine (1 = dark), B = readiness, A = flash.
uniform sampler2D region_data : filter_nearest;
uniform vec3 sun_dir = vec3(0.6, 0.35, 0.7);   // world space
uniform int selected_region = -1;
uniform vec3 ai_color : source_color = vec3(0.1, 0.95, 1.0);
uniform float escalation = 0.0;                // 0..1, makes the map glitchier

varying vec3 local_pos;
varying vec3 world_normal;

void vertex() {
	local_pos = VERTEX;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec3 p = normalize(local_pos);
	float lat = asin(clamp(p.y, -1.0, 1.0));
	float lon = atan(p.x, p.z);
	vec2 uv = vec2(lon / TAU + 0.5, 0.5 - lat / PI);

	vec3 rm = textureLod(region_map, uv, 0.0).rgb;
	int rid = int(round(rm.r * 255.0));
	bool land = rid < 255;
	float day_side = dot(world_normal, normalize(sun_dir));
	float daylight = smoothstep(-0.15, 0.35, day_side);
	float lights = texture(lights_map, uv).r;

	// Ocean: dark navy with a faint lat/lon grid for the "command console" look.
	vec3 col = vec3(0.015, 0.04, 0.10);
	vec2 grid = abs(fract(vec2(lon, lat) / radians(15.0)) - 0.5);
	float gl = 1.0 - smoothstep(0.0, 0.02, min(grid.x, grid.y));
	col += vec3(0.02, 0.07, 0.11) * gl;

	if (land) {
		vec4 rd = texelFetch(region_data, ivec2(rid, 0), 0);
		float inf = rd.r;
		float quarantined = rd.g;
		float readiness = rd.b;
		float dist = rm.g * (255.0 / 250.0);

		col = mix(vec3(0.10, 0.13, 0.17), vec3(0.20, 0.24, 0.30), daylight);
		// Readiness: regions getting ready to fight back warm up toward red.
		col = mix(col, vec3(0.32, 0.10, 0.08), readiness * 0.45);
		// Human city lights on the night side.
		col += vec3(1.0, 0.72, 0.35) * lights * (1.0 - daylight) * 0.9;

		// Spread fills each region outward from its seed.
		if (inf > 0.0) {
			float front = inf * 1.02;
			if (dist < front) {
				float net = hash(floor(uv * vec2(900.0, 450.0)));
				float wires = step(0.86, net) + 0.25;
				vec3 ai = ai_color * (0.22 + 0.5 * wires);
				ai += ai_color * lights * 1.6;
				col = mix(col, ai, 0.85);
			}
			// Glowing frontier.
			float edge = 1.0 - smoothstep(0.0, 0.035, abs(dist - front));
			col += ai_color * edge * (0.6 + 0.4 * sin(TIME * 6.0));
		}
		// Quarantined regions go dark and flicker red.
		if (quarantined > 0.5) {
			col = mix(col, vec3(0.03, 0.0, 0.0), 0.75);
			col += vec3(0.6, 0.05, 0.02) * step(0.93, hash(vec2(floor(TIME * 8.0), float(rid))));
		}
		// Flash when something happens here (spread, audit).
		col += mix(vec3(1.0, 0.2, 0.1), ai_color, step(0.5, inf)) * rd.a * 0.8;

		// Borders and coastlines.
		if (rm.b > 0.5) {
			col = mix(col, vec3(0.45, 0.6, 0.7), 0.45);
		}
		if (rid == selected_region) {
			col += vec3(0.25, 0.25, 0.25) * (0.6 + 0.4 * sin(TIME * 4.0));
			if (rm.b > 0.5) col = vec3(1.0);
		}
	}

	// Late-game glitch lines.
	float scan = step(0.9985 - escalation * 0.004, hash(vec2(floor(FRAGCOORD.y * 0.5), floor(TIME * 10.0))));
	col = mix(col, vec3(0.9, 0.1, 0.15), scan * escalation * 0.45);

	// Atmosphere rim.
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	col += vec3(0.15, 0.55, 0.9) * rim * 0.6;

	ALBEDO = col;
}
