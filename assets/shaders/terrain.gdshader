shader_type spatial;

// The terrain and the chunks of matter taken out of it. The colour comes from the vertex
// colour (the material: soil, stone, cut stone, cliff rock, bedrock), with procedural grain.
// The model-space position plus the offset in UV and UV2 is where each vertex was in the world
// when the surface was built (see SurfaceNets), so grain and floor markings stay attached to a
// chunk when it is pulled out, held and thrown: a chunk of the arena floor still carries its
// piece of the floor grid.
// The markings (2 m grid, combat ring) are painted only on the original floor surface, so a
// hole dug through it shows bare earth. Fully procedural: same look on desktop and web.

uniform vec3 grout_color : source_color = vec3(0.42, 0.35, 0.28);
uniform vec3 marking_color : source_color = vec3(0.84, 0.78, 0.66);
uniform float tile_size = 2.0;
uniform float grout_width = 0.03;
uniform float ring_radius = 13.0;
uniform float ring_width = 0.16;
uniform float arena_half_size = 30.0;
// Height of the original floor surface, where the markings are painted.
uniform float floor_level = 0.0;
uniform float grain_scale = 1.1;

varying vec3 base_position;
varying vec3 base_normal;

void vertex() {
	base_position = VERTEX + vec3(UV.x, UV2.x, UV.y);
	base_normal = NORMAL;
}

float hash13(vec3 p3) {
	p3 = fract(p3 * 0.1031);
	p3 += dot(p3, p3.zyx + 31.32);
	return fract((p3.x + p3.y) * p3.z);
}

float value_noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	float n000 = hash13(i);
	float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash13(i + vec3(1.0, 1.0, 1.0));
	return mix(
		mix(mix(n000, n100, u.x), mix(n010, n110, u.x), u.y),
		mix(mix(n001, n101, u.x), mix(n011, n111, u.x), u.y),
		u.z);
}

// 1 on a line of the given half width, 0 elsewhere, anti-aliased.
float line_mask(float distance_to_line, float half_width) {
	float aa = max(fwidth(distance_to_line), 0.0001);
	return 1.0 - smoothstep(half_width - aa, half_width + aa, distance_to_line);
}

void fragment() {
	vec3 p = base_position;
	vec3 g = p * grain_scale;
	float n = value_noise(g) * 0.55 + value_noise(g * 3.1) * 0.3 + value_noise(g * 8.7) * 0.15;
	vec3 color = COLOR.rgb * mix(0.84, 1.12, smoothstep(0.15, 0.85, n));

	// Floor markings, only on the untouched floor surface.
	float on_floor = smoothstep(0.93, 0.99, base_normal.y) * (1.0 - smoothstep(0.02, 0.06, abs(p.y - floor_level)));
	if (on_floor > 0.001) {
		vec2 q = p.xz;
		vec2 tile = fract(q / tile_size);
		vec2 edge = min(tile, 1.0 - tile) * tile_size;
		float grout = line_mask(min(edge.x, edge.y), grout_width);
		color = mix(color, grout_color, grout * 0.45 * on_floor);
		float ring = line_mask(abs(length(q) - ring_radius), ring_width);
		float center_mark = line_mask(abs(length(q) - 1.5), ring_width * 0.7);
		color = mix(color, marking_color, (ring + center_mark) * 0.4 * on_floor);
	}

	// Ground near the arena boundary is darker (upward faces only, so cliff faces keep their colour).
	float to_edge = arena_half_size - max(abs(p.x), abs(p.z));
	float edge_shade = mix(0.74, 1.0, smoothstep(0.0, 5.0, to_edge));
	color *= mix(1.0, edge_shade, smoothstep(0.6, 0.9, base_normal.y));

	// Faces turned up now catch more light (dust), faces turned down less.
	vec3 world_normal = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	color *= mix(0.8, 1.03, world_normal.y * 0.5 + 0.5);

	ALBEDO = color;
	ROUGHNESS = 0.94;
	SPECULAR = 0.2;
}
