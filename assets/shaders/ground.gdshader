shader_type spatial;

// Arena floor: packed-earth tiles with grout lines, value-noise variation, a combat ring
// marking and darkening near the boundary. Fully procedural (no textures), so it looks the
// same on desktop and web. The 2 m tile grid also helps judge distances and speeds.

uniform vec3 color_light : source_color = vec3(0.66, 0.57, 0.45);
uniform vec3 color_dark : source_color = vec3(0.54, 0.46, 0.36);
uniform vec3 grout_color : source_color = vec3(0.40, 0.33, 0.26);
uniform vec3 marking_color : source_color = vec3(0.80, 0.74, 0.62);
uniform float tile_size = 2.0;
uniform float grout_width = 0.035;
uniform float ring_radius = 13.0;
uniform float ring_width = 0.16;
uniform float arena_half_size = 30.0;

varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash12(i);
	float b = hash12(i + vec2(1.0, 0.0));
	float c = hash12(i + vec2(0.0, 1.0));
	float d = hash12(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// 1 on a line of the given half width, 0 elsewhere, anti-aliased.
float line_mask(float distance_to_line, float half_width) {
	float aa = max(fwidth(distance_to_line), 0.0001);
	return 1.0 - smoothstep(half_width - aa, half_width + aa, distance_to_line);
}

void fragment() {
	vec2 p = world_position.xz;
	vec2 cell = floor(p / tile_size);
	vec2 local_uv = fract(p / tile_size);
	float tile_tint = hash12(cell * 1.7 + 3.1);

	float n = value_noise(p * 0.25) * 0.45 + value_noise(p * 1.3) * 0.3 + value_noise(p * 5.0) * 0.25;
	vec3 color = mix(color_dark, color_light, smoothstep(0.2, 0.8, n));
	color *= 0.94 + tile_tint * 0.08;

	vec2 edge = min(local_uv, 1.0 - local_uv) * tile_size;
	float grout = line_mask(min(edge.x, edge.y), grout_width);
	color = mix(color, grout_color, grout * 0.55);

	float ring = line_mask(abs(length(p) - ring_radius), ring_width);
	float center_mark = line_mask(abs(length(p) - 1.5), ring_width * 0.7);
	color = mix(color, marking_color, (ring + center_mark) * 0.4);

	float to_edge = arena_half_size - max(abs(p.x), abs(p.y));
	color *= mix(0.72, 1.0, smoothstep(0.0, 5.0, to_edge));

	ALBEDO = color;
	ROUGHNESS = 0.95;
	SPECULAR = 0.2;
}
