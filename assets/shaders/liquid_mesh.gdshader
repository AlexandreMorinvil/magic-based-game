shader_type spatial;
render_mode blend_mix, cull_back, depth_draw_opaque, specular_schlick_ggx, shadows_disabled;

// PROTOTYPE (branch prototype/mesh-water). Big water drawn as a mesh: a body held or thrown as one
// closed surface (LiquidShell), or a wave running over the ground (WaterWave, a height field). The
// same look as the water in the air drawn from its parcels (liquid_body.gdshader): its colour, deeper
// where the line of sight goes through more water, the sky reflected towards its rim, see-through in
// the middle. Big water needs more life than a small blob: a slow swell moves its surface, ripples
// catch the light, and inside it light and bubbles churn.
//
// How much water the line of sight goes through (no depth or screen texture on the web):
// - a body (depth_from_vertex off): through an ellipsoid round it (body_center, body_axes_inverse:
//   world to its unit sphere), from the surface to where the line of sight leaves it;
// - a wave (depth_from_vertex on): from the depth of water under the point (COLOR.r, m), along the
//   line of sight down to the ground. COLOR.g is foam (0 to 1), COLOR.a fades its thin edges out.

uniform bool depth_from_vertex = false;
uniform vec3 body_center = vec3(0.0);
uniform mat3 body_axes_inverse = mat3(1.0);

uniform vec3 water_color : source_color = vec3(0.13, 0.36, 0.38);
uniform vec3 deep_color : source_color = vec3(0.04, 0.16, 0.20);
uniform vec3 sky_horizon : source_color = vec3(0.74, 0.77, 0.82);
uniform vec3 sky_zenith : source_color = vec3(0.30, 0.47, 0.74);
uniform vec3 foam_color : source_color = vec3(0.86, 0.91, 0.93);
uniform vec3 glow_color : source_color = vec3(0.35, 0.66, 0.66);
uniform float reflection = 0.6;
// Water (m) through which the colour turns deep.
uniform float color_depth = 0.8;
// The swell: how far (m) it moves the surface out and in, and how many fit in a metre.
uniform float swell = 0.06;
uniform float swell_frequency = 0.9;
// Ripples: how far they tilt the surface, and how many fit in a metre (two sizes).
uniform float ripple = 0.12;
uniform float ripple_frequency = 1.8;
uniform float fine_ripple = 0.05;
uniform float fine_frequency = 6.0;
// Inside: light churning (how bright) and bubbles (how many, how bright).
uniform float churn = 0.35;
uniform float bubbles = 0.4;

varying vec3 world_position;
varying vec4 vertex_color;

float hash(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

// Smooth value noise, 0 to 1.
float noise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1.0, 0.0, 0.0)), f.x),
			mix(hash(i + vec3(0.0, 1.0, 0.0)), hash(i + vec3(1.0, 1.0, 0.0)), f.x), f.y),
		mix(mix(hash(i + vec3(0.0, 0.0, 1.0)), hash(i + vec3(1.0, 0.0, 1.0)), f.x),
			mix(hash(i + vec3(0.0, 1.0, 1.0)), hash(i + vec3(1.0, 1.0, 1.0)), f.x), f.y), f.z);
}

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// The swell (less where a wave's edge thins out to nothing).
	float edge = depth_from_vertex ? clamp(COLOR.r / 0.4, 0.0, 1.0) : 1.0;
	float s = noise(world * swell_frequency + vec3(TIME * 0.35, -TIME * 0.5, TIME * 0.28)) - 0.5;
	VERTEX += NORMAL * s * 2.0 * swell * edge;
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vertex_color = COLOR;
}

// The slope of a field of moving ripples at p (its gradient), `f` ripples a metre, at time t.
vec3 ripple_slope(vec3 p, float f, float t) {
	vec3 a = p * f * vec3(1.0, 1.3, 0.9) + vec3(t * 1.7, -t * 1.4, t * 1.2);
	vec3 s = sin(a);
	vec3 c = cos(a);
	return f * vec3(1.0, 1.3, 0.9) * vec3(c.x * s.y * s.z, s.x * c.y * s.z, s.x * s.y * c.z);
}

void fragment() {
	vec3 ray = normalize(world_position - CAMERA_POSITION_WORLD);
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	// Ripples: the normal tilted by the slope of two fields of them, along the surface.
	vec3 slope = ripple * ripple_slope(world_position, ripple_frequency, TIME) / ripple_frequency
		+ fine_ripple * ripple_slope(world_position * 1.07 + 3.1, fine_frequency, TIME * 1.6) / fine_frequency;
	slope -= n * dot(slope, n);
	n = normalize(n - slope);
	float thickness;
	float foam = 0.0;
	float edge = 1.0;
	if (depth_from_vertex) {
		thickness = vertex_color.r / max(-ray.y, 0.25);
		foam = vertex_color.g;
		edge = vertex_color.a;
	} else {
		// Where the line of sight leaves the ellipsoid round the body.
		vec3 o = body_axes_inverse * (CAMERA_POSITION_WORLD - body_center);
		vec3 r = body_axes_inverse * ray;
		float a = dot(r, r);
		float b = dot(o, r);
		float c = dot(o, o) - 1.0;
		float disc = max(b * b - a * c, 0.0);
		float leave = (-b + sqrt(disc)) / a;
		thickness = max(leave - length(world_position - CAMERA_POSITION_WORLD), 0.0);
	}
	float through = thickness;
	thickness = clamp(thickness, 0.0, color_depth * 2.0);
	float facing = clamp(dot(n, -ray), 0.0, 1.0);
	float fresnel = 0.04 + 0.96 * pow(1.0 - facing, 3.0);
	vec3 bounce = reflect(ray, n);
	vec3 sky = mix(sky_horizon, sky_zenith, clamp(bounce.y * 1.4, 0.0, 1.0));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	vec3 albedo = mix(water_color, deep_color, clamp(thickness / color_depth, 0.0, 1.0) * 0.6);
	// Inside: light churning in the water just under the surface, and bubbles carried round, seen
	// through the surface (less towards its rim, where it reflects).
	float inside = 1.0 - fresnel;
	float depth_in = min(through, 1.5);
	vec3 drift = vec3(TIME * 0.25, TIME * 0.6, -TIME * 0.2);
	float glow = noise((world_position + ray * depth_in * 0.35) * 1.3 + drift) * noise((world_position + ray * depth_in * 0.7) * 0.7 - drift * 0.6);
	vec3 emission = glow_color * smoothstep(0.15, 0.6, glow) * churn * inside * clamp(through, 0.0, 1.0);
	float specks = noise((world_position + ray * depth_in * 0.5) * 9.0 + drift * 3.0);
	float bubble = smoothstep(0.82, 0.94, specks) * bubbles * inside * clamp(through * 2.0, 0.0, 1.0);
	albedo = mix(albedo, foam_color, bubble * 0.5);
	float alpha = clamp(0.55 + 0.45 * fresnel + thickness * 0.15, 0.0, 0.95);
	if (foam > 0.0) {
		// Broken white water, streaky and moving.
		float grain = 0.55 + 0.45 * noise(world_position * vec3(5.0, 9.0, 5.0) + drift * 4.0);
		float amount = clamp(foam * grain * 1.4, 0.0, 1.0);
		albedo = mix(albedo, foam_color, amount);
		alpha = mix(alpha, 0.97, amount);
		emission *= 1.0 - amount;
	}
	ALBEDO = albedo;
	EMISSION = sky * fresnel * reflection + emission;
	ALPHA = alpha * edge;
	ROUGHNESS = 0.05;
	SPECULAR = 0.6;
}
