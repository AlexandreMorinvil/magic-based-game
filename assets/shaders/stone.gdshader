shader_type spatial;

// Generic procedural stone: 3D value noise in object space (so moving rocks keep their
// pattern), multiplied by the mesh vertex colour (per-face shading of low-poly rocks),
// with a little dust settling on upward-facing surfaces.

uniform vec3 color_dark : source_color = vec3(0.42, 0.36, 0.31);
uniform vec3 color_light : source_color = vec3(0.66, 0.58, 0.50);
uniform vec3 dust_color : source_color = vec3(0.74, 0.65, 0.52);
uniform float noise_scale = 0.9;
uniform float dust_amount = 0.35;
uniform float roughness_value = 0.92;

varying vec3 object_position;

void vertex() {
	object_position = VERTEX;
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

void fragment() {
	vec3 p = object_position * noise_scale;
	float n = value_noise(p) * 0.55 + value_noise(p * 2.9) * 0.3 + value_noise(p * 8.3) * 0.15;
	vec3 color = mix(color_dark, color_light, smoothstep(0.2, 0.8, n));

	vec3 world_normal = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	float up = world_normal.y;
	color *= mix(0.78, 1.04, up * 0.5 + 0.5);
	color = mix(color, dust_color, smoothstep(0.55, 0.95, up) * dust_amount * (0.6 + 0.4 * n));

	ALBEDO = color * COLOR.rgb;
	ROUGHNESS = roughness_value;
	SPECULAR = 0.25;
}
