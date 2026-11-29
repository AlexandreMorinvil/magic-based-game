shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_opaque, specular_schlick_ggx;

// Water held in a hollow of a rock (WaterPocket). The mesh is the hollow itself, a few centimetres
// in from the rock's inner surface, so the rock hides it everywhere but through the opening. The water
// fills it up to a plane given in the rock's own space: points where dot(plane_normal, p) is below
// plane_offset are under water, the rest of the mesh is cut away. Looking down into the hollow, what
// is left is the far side of the hollow, under the water: each of its points is drawn as the
// water's surface where the line of sight crosses the plane (its colour, its waves, its reflection),
// deeper and darker the more water the line of sight goes through. Same look as the water lying on
// the terrain (water.gdshader); no screen or depth texture is read.

uniform vec3 plane_normal = vec3(0.0, 1.0, 0.0);
uniform float plane_offset = 0.0;

uniform vec3 shallow_color : source_color = vec3(0.16, 0.40, 0.38);
uniform vec3 deep_color : source_color = vec3(0.02, 0.10, 0.15);
uniform vec3 sky_horizon : source_color = vec3(0.74, 0.77, 0.82);
uniform vec3 sky_zenith : source_color = vec3(0.30, 0.47, 0.74);
// Water (m, along the line of sight) over which the colour turns from shallow to deep, and that
// hides about two thirds of what is under it.
uniform float color_depth = 1.2;
uniform float clarity = 0.5;
uniform float ripple_strength = 0.8;
uniform float reflection = 0.6;

varying vec3 local_position;

void vertex() {
	local_position = VERTEX;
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

vec2 wave(vec2 p, vec2 direction, float wavenumber, float speed, float amplitude, float t) {
	float phase = dot(direction, p) * wavenumber + t * speed;
	return direction * (amplitude * wavenumber * cos(phase));
}

// Slope of the small ripples over the surface at p (as on the water lying on the terrain).
vec2 ripples(vec2 p, float t) {
	vec2 s = wave(p, normalize(vec2(1.0, 0.35)), 1.7, 1.1, 0.02, t);
	s += wave(p, normalize(vec2(-0.6, 1.0)), 2.3, 1.4, 0.014, t);
	s += wave(p, normalize(vec2(0.2, -1.0)), 3.7, 1.9, 0.008, t);
	vec2 q = p * 2.3 + vec2(t * 0.35, -t * 0.28);
	float e = 0.08;
	float n0 = value_noise(q);
	s += vec2(value_noise(q + vec2(e, 0.0)) - n0, value_noise(q + vec2(0.0, e)) - n0) * (0.05 / e);
	return s;
}

void fragment() {
	if (dot(plane_normal, local_position) > plane_offset + 0.001) {
		discard;
	}
	// Where the line of sight (from the camera, at the origin of view space) crosses the plane.
	vec3 normal_view = normalize((VIEW_MATRIX * (MODEL_MATRIX * vec4(plane_normal, 0.0))).xyz);
	vec3 on_plane = (VIEW_MATRIX * (MODEL_MATRIX * vec4(plane_normal * plane_offset, 1.0))).xyz;
	float along = dot(normal_view, VERTEX);
	float t = abs(along) > 1e-6 ? dot(normal_view, on_plane) / along : 1.0;
	vec3 surface = VERTEX * clamp(t, 0.0, 1.0);
	float through = length(VERTEX - surface);

	vec3 up = normalize((INV_VIEW_MATRIX * vec4(normal_view, 0.0)).xyz);
	vec3 world_surface = (INV_VIEW_MATRIX * vec4(surface, 1.0)).xyz;
	vec2 slope = ripples(world_surface.xz, TIME) * ripple_strength;
	vec3 n = normalize(up + vec3(-slope.x, 0.0, -slope.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);

	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fresnel = 0.02 + 0.98 * pow(1.0 - facing, 5.0);
	vec3 to_camera = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec3 bounce = reflect(-to_camera, n);
	vec3 sky = mix(sky_horizon, sky_zenith, clamp(bounce.y * 1.4, 0.0, 1.0));

	float deep = 1.0 - exp(-through / color_depth);
	float opacity = 1.0 - exp(-through / clarity);
	ALBEDO = mix(shallow_color, deep_color, deep);
	EMISSION = sky * fresnel * reflection;
	ALPHA = clamp(mix(opacity, 1.0, fresnel * 0.8), 0.0, 1.0) * smoothstep(0.0, 0.02, through);
	ROUGHNESS = 0.05;
	SPECULAR = 0.6;
	METALLIC = 0.0;
}
