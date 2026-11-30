shader_type spatial;
render_mode blend_mix, cull_back, depth_draw_opaque, specular_schlick_ggx;

// The water's surface (see WaterSurface). Each vertex sits on one water column: the vertex shader
// lifts it to the column's surface height, read from the field texture (red: surface height,
// green: ground height, blue: how fast the water runs), blending from the previous simulation step
// to the latest one so the water moves smoothly between steps.
//
// Depth (surface minus ground) drives the look: clear and greenish where shallow, dark blue and
// opaque where deep, fading to nothing at the shoreline, where the depth reaches zero. Small
// ripples move over it, it reflects the sky at grazing angles and the sun as a glint, and it foams
// where it runs fast (a broken wall pouring out, a stream) and along the very edge.
// No screen or depth texture is read: the same look on desktop and on the web.

uniform sampler2D field_previous : filter_nearest, repeat_disable;
uniform sampler2D field_latest : filter_nearest, repeat_disable;
// 0 shows the previous step, 1 the latest.
uniform float blend = 1.0;
// World x and z of column (0, 0), the width of a column, and the number of columns.
uniform vec2 field_origin = vec2(0.0);
uniform float cell_size = 0.3333333;
uniform ivec2 field_size = ivec2(1);

uniform vec3 shallow_color : source_color = vec3(0.16, 0.40, 0.38);
uniform vec3 deep_color : source_color = vec3(0.02, 0.10, 0.15);
uniform vec3 foam_color : source_color = vec3(0.90, 0.94, 0.95);
uniform vec3 sky_horizon : source_color = vec3(0.74, 0.77, 0.82);
uniform vec3 sky_zenith : source_color = vec3(0.30, 0.47, 0.74);
// Depth (m) over which the colour turns from shallow to deep.
uniform float color_depth = 1.2;
// Depth (m) at which the water hides about two thirds of what is under it.
uniform float clarity = 0.5;
uniform float ripple_strength = 1.0;
// How much of the sky it reflects at grazing angles.
uniform float reflection = 0.6;

varying float water_depth;
varying float water_speed;
// How steep the surface is (rise per metre): water pouring over an edge, churning.
varying float water_steepness;
varying vec3 world_position;

vec4 column_at(ivec2 c) {
	c = clamp(c, ivec2(0), field_size - ivec2(1));
	return mix(texelFetch(field_previous, c, 0), texelFetch(field_latest, c, 0), blend);
}

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	ivec2 c = ivec2(round((world.xz - field_origin) / cell_size));
	// The column and the eight around it (index: (dz + 1) * 3 + dx + 1).
	vec4 around[9];
	for (int dz = -1; dz <= 1; dz++) {
		for (int dx = -1; dx <= 1; dx++) {
			around[(dz + 1) * 3 + dx + 1] = column_at(c + ivec2(dx, dz));
		}
	}
	vec4 here = around[4];
	float raw = here.r;
	float level = raw;
	// Where the water churns, neighbouring columns can differ by a few centimetres: smooth the drawn
	// surface over the wet columns around (a still pond is unchanged).
	if (raw - here.g > 0.002) {
		float sum = 0.0;
		float weight = 0.0;
		for (int k = 0; k < 9; k++) {
			if (around[k].r - around[k].g > 0.002) {
				float w = k == 4 ? 4.0 : (k % 2 == 1 ? 2.0 : 1.0);
				sum += around[k].r * w;
				weight += w;
			}
		}
		level = sum / weight;
	}
	// The slope, averaged over the columns around (steep drops to hidden columns are clamped).
	float slope_x = 0.0;
	float slope_z = 0.0;
	for (int k = 0; k < 3; k++) {
		float w = k == 1 ? 2.0 : 1.0;
		slope_x += w * (clamp(around[k * 3 + 2].r - raw, -0.4, 0.4) - clamp(around[k * 3].r - raw, -0.4, 0.4));
		slope_z += w * (clamp(around[6 + k].r - raw, -0.4, 0.4) - clamp(around[k].r - raw, -0.4, 0.4));
	}
	slope_x *= 0.25;
	slope_z *= 0.25;
	water_depth = level - here.g;
	water_steepness = length(vec2(slope_x, slope_z)) / (2.0 * cell_size);
	// A thin sheet of water lies flat on the ground: only water with some depth shows its waves.
	vec3 waved = normalize(vec3(-slope_x, 2.0 * cell_size, -slope_z));
	NORMAL = normalize(mix(vec3(0.0, 1.0, 0.0), waved, smoothstep(0.02, 0.2, water_depth)));
	VERTEX.y = level - MODEL_MATRIX[3].y;
	water_speed = here.b;
	world_position = vec3(world.x, level, world.z);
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

// Slope (along x and z) of one train of small waves.
vec2 wave(vec2 p, vec2 direction, float wavenumber, float speed, float amplitude, float t) {
	float phase = dot(direction, p) * wavenumber + t * speed;
	return direction * (amplitude * wavenumber * cos(phase));
}

// Slope of the ripples moving over the surface at p.
vec2 ripples(vec2 p, float t) {
	vec2 s = wave(p, normalize(vec2(1.0, 0.35)), 1.7, 1.1, 0.02, t);
	s += wave(p, normalize(vec2(-0.6, 1.0)), 2.3, 1.4, 0.014, t);
	s += wave(p, normalize(vec2(0.2, -1.0)), 3.7, 1.9, 0.008, t);
	s += wave(p, normalize(vec2(-1.0, -0.4)), 5.3, 2.4, 0.005, t);
	vec2 q = p * 2.3 + vec2(t * 0.35, -t * 0.28);
	float e = 0.08;
	float n0 = value_noise(q);
	s += vec2(value_noise(q + vec2(e, 0.0)) - n0, value_noise(q + vec2(0.0, e)) - n0) * (0.05 / e);
	return s;
}

void fragment() {
	float d = water_depth;
	if (d <= 0.0) {
		discard;
	}
	vec3 base_normal = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	// Running water streaks rather than ripples.
	float rush = smoothstep(0.6, 2.4, water_speed);
	vec2 slope = ripples(world_position.xz, TIME) * ripple_strength * mix(1.0, 0.5, rush);
	vec3 n = normalize(base_normal + vec3(-slope.x, 0.0, -slope.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);

	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fresnel = 0.02 + 0.98 * pow(1.0 - facing, 5.0);
	vec3 to_camera = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec3 bounce = reflect(-to_camera, n);
	vec3 sky = mix(sky_horizon, sky_zenith, clamp(bounce.y * 1.4, 0.0, 1.0));

	float deep = 1.0 - exp(-d / color_depth);
	vec3 body = mix(shallow_color, deep_color, deep);
	float opacity = 1.0 - exp(-d / clarity);

	// Foam where the water runs fast or pours down a slope (white water), and a broken line of it
	// along the shore. A film of a few millimetres (drops landed on dry ground) has no foam: it is
	// just wet ground.
	vec2 p = world_position.xz;
	float grain = value_noise(p * 3.0 + vec2(0.0, TIME * 0.7)) * 0.6 + value_noise(p * 7.0 - vec2(TIME * 0.9)) * 0.4;
	float churn = smoothstep(0.3, 1.1, water_steepness) * smoothstep(0.02, 0.08, d);
	float white = max(rush, churn);
	float shore = (1.0 - smoothstep(0.0, 0.045, d)) * smoothstep(0.003, 0.012, d);
	float foam = clamp(white * mix(0.55, 1.0, smoothstep(0.25, 0.7, grain)) + shore * smoothstep(0.5, 0.85, grain) * 0.45, 0.0, 1.0);

	// Foam is lit evenly (it is bubbles, not a smooth surface).
	NORMAL = normalize(mix(NORMAL, (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz, foam * 0.6));
	ALBEDO = mix(body, foam_color, foam);
	EMISSION = sky * fresnel * reflection * (1.0 - foam);
	ALPHA = clamp(mix(opacity, 1.0, fresnel * 0.8) + foam * 0.7, 0.0, 1.0) * smoothstep(0.0, 0.012, d);
	ROUGHNESS = mix(0.05, 0.55, foam);
	SPECULAR = 0.6;
	METALLIC = 0.0;
}
