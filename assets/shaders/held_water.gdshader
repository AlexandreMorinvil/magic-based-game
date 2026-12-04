shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_opaque, specular_schlick_ggx;

// Water held in a hollow of a rock (WaterPocket). The mesh is the hollow itself, a few centimetres
// in from the rock's inner surface, so the rock hides it everywhere but through the opening. The water
// fills it up to its surface: a plane given in the rock's own space (points where
// dot(plane_normal, p) is below plane_offset are under water), raised and lowered by the waves
// sloshing in the hollow. The rest of the mesh is cut away. Looking down into the hollow, what is
// left is the far side of the hollow, under the water: each of its points is drawn as the water's
// surface where the line of sight crosses it, lit there (so the sun glints off it and shadows fall
// on it, not on the walls behind it), deeper and darker the more water the line of sight goes
// through. The waves: the hollow's two lowest sloshing modes along each of its two axes across
// (WaterPocket works out how far each is swinging), small ripples that move with the rock, rings
// where water falls in, and a broken line of foam where the water meets the walls. Same look as the
// water lying on the terrain (water.gdshader); no screen or depth texture is read.

uniform vec3 plane_normal = vec3(0.0, 1.0, 0.0);
uniform float plane_offset = 0.0;
// The hollow's two axes across (rock space, along the surface), its middle, and half its width
// along each (m).
uniform vec3 axis_u = vec3(1.0, 0.0, 0.0);
uniform vec3 axis_v = vec3(0.0, 0.0, 1.0);
uniform vec3 slosh_center = vec3(0.0);
uniform vec2 half_size = vec2(1.0);
// How high (m) each sloshing mode lifts the water at the walls: the lowest along u and v (the water
// swings from one side to the other), then the next (it rises at both sides and falls in the middle).
uniform vec4 slosh = vec4(0.0);
// 0..1: how hard the water is sloshing (more ripples, more foam along the walls).
uniform float agitation = 0.0;
// Where water last fell in (u, v, m along the axes from slosh_center), how long ago (s), and how
// hard (0..1; 0: none); how wide it was (m).
uniform vec4 ring = vec4(0.0);
uniform float ring_radius = 0.2;

uniform vec3 shallow_color : source_color = vec3(0.16, 0.40, 0.38);
uniform vec3 deep_color : source_color = vec3(0.02, 0.10, 0.15);
uniform vec3 foam_color : source_color = vec3(0.90, 0.94, 0.95);
uniform vec3 sky_horizon : source_color = vec3(0.74, 0.77, 0.82);
uniform vec3 sky_zenith : source_color = vec3(0.30, 0.47, 0.74);
// Water (m, along the line of sight) over which the colour turns from shallow to deep, and that
// hides about two thirds of what is under it.
uniform float color_depth = 1.2;
uniform float clarity = 0.5;
uniform float ripple_strength = 1.0;
uniform float reflection = 0.6;

// The rings (as on the water lying on the terrain, water.gdshader).
const float RING_SPEED = 0.9;
const float RING_LIFE = 1.6;
const float RING_WAVELENGTH = 0.16;
const float RING_STRETCH = 0.12;
const float RING_SLOPE = 0.35;
// Foam along the walls: how far (m) under the surface it reaches, still and sloshing hard.
const float SHORE_BAND = 0.035;
const float SHORE_BAND_AGITATED = 0.09;
const float HALF_PI = 1.5707963;
const float PI_ = 3.1415927;

varying vec3 local_position;
// The camera, in the rock's space.
varying vec3 camera_local;

void vertex() {
	local_position = VERTEX;
	camera_local = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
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

vec2 value_noise_slope(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	vec2 du = 6.0 * f * (1.0 - f);
	float a = hash12(i);
	float b = hash12(i + vec2(1.0, 0.0));
	float c = hash12(i + vec2(0.0, 1.0));
	float d = hash12(i + vec2(1.0, 1.0));
	float twist = a - b - c + d;
	return du * vec2(b - a + twist * u.y, c - a + twist * u.x);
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
	s += wave(p, normalize(vec2(-1.0, -0.4)), 5.3, 2.4, 0.005, t);
	return s + value_noise_slope(p * 2.3 + vec2(t * 0.35, -t * 0.28)) * 0.05;
}

float foam_grain(vec2 p, float t) {
	return value_noise(p * 3.0 + vec2(0.0, t * 0.7)) * 0.6 + value_noise(p * 7.0 - vec2(t * 0.9)) * 0.4;
}

// Where p (rock space) is across the hollow: u and v from its middle (m).
vec2 across(vec3 p) {
	vec3 d = p - slosh_center;
	return vec2(dot(d, axis_u), dot(d, axis_v));
}

// How far the sloshing lifts the water at uv (m), and its slope (rise per metre along u and v).
float slosh_height(vec2 uv, out vec2 slope) {
	vec2 x = clamp(uv / half_size, -1.0, 1.0);
	vec2 k1 = HALF_PI / half_size;
	vec2 k2 = PI_ / half_size;
	float h = slosh.x * sin(HALF_PI * x.x) + slosh.y * sin(HALF_PI * x.y)
		- slosh.z * cos(PI_ * x.x) - slosh.w * cos(PI_ * x.y);
	slope = vec2(slosh.x * k1.x * cos(HALF_PI * x.x) + slosh.z * k2.x * sin(PI_ * x.x),
		slosh.y * k1.y * cos(HALF_PI * x.y) + slosh.w * k2.y * sin(PI_ * x.y));
	return h;
}

// Slope of the ring spreading from where water last fell in, at uv.
vec2 ring_slope(vec2 uv) {
	float age = ring.z;
	if (ring.w <= 0.0 || age > RING_LIFE) {
		return vec2(0.0);
	}
	vec2 to = uv - ring.xy;
	float r = length(to);
	float front = r - ring_radius - RING_SPEED * age;
	float width = 0.1 + 0.3 * age;
	float x = front / width + 1.0;
	if (abs(x) > 3.0) {
		return vec2(0.0);
	}
	float k = 6.2831853 / (RING_WAVELENGTH + RING_STRETCH * age);
	float fade = 1.0 - age / RING_LIFE;
	float along = ring.w * fade * fade * exp(-x * x) * cos(k * front) * RING_SLOPE;
	return to / max(r, 0.001) * along;
}

void fragment() {
	vec2 unused;
	float wall_height = dot(plane_normal, local_position) - plane_offset;
	float lifted = slosh_height(across(local_position), unused);
	// How far under the surface this point of the hollow is (m).
	float under = lifted - wall_height;
	if (under < -0.001) {
		discard;
	}
	// Where the line of sight crosses the surface, worked out in the rock's space: the plane first,
	// then moved along the line of sight to where the waves have lifted it (a few steps).
	vec3 camera = camera_local;
	vec3 sight = local_position - camera;
	float along = dot(plane_normal, sight);
	float start = dot(plane_normal, camera) - plane_offset;
	float s = 1.0;
	vec2 slope = vec2(0.0);
	if (abs(along) > 1e-6) {
		s = clamp(-start / along, 0.0, 1.0);
		for (int i = 0; i < 3; i++) {
			float h = slosh_height(across(camera + sight * s), slope);
			s = clamp((h - start) / along, 0.0, 1.0);
		}
	}
	vec3 surface = camera + sight * s;
	vec2 uv = across(surface);
	slosh_height(uv, slope);
	float through = length(local_position - surface);

	vec2 ripple = ripples(uv, TIME) * ripple_strength * (1.0 + agitation * 1.5) + ring_slope(uv);
	slope += ripple;
	vec3 n_local = normalize(plane_normal - axis_u * slope.x - axis_v * slope.y);
	vec3 n = normalize((MODEL_MATRIX * vec4(n_local, 0.0)).xyz);
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	vec3 surface_view = (VIEW_MATRIX * (MODEL_MATRIX * vec4(surface, 1.0))).xyz;
	LIGHT_VERTEX = surface_view;

	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fresnel = 0.02 + 0.98 * pow(1.0 - facing, 5.0);
	vec3 to_camera = normalize(CAMERA_POSITION_WORLD - (MODEL_MATRIX * vec4(surface, 1.0)).xyz);
	vec3 bounce = reflect(-to_camera, n);
	vec3 sky = mix(sky_horizon, sky_zenith, clamp(bounce.y * 1.4, 0.0, 1.0));

	float deep = 1.0 - exp(-through / color_depth);
	float opacity = 1.0 - exp(-through / clarity);
	vec3 body = mix(shallow_color, deep_color, deep);

	// A broken line of foam where the water meets the walls (this point of the hollow is just under
	// the surface), wider and whiter as it sloshes.
	float grain = foam_grain(uv, TIME);
	float band = mix(SHORE_BAND, SHORE_BAND_AGITATED, agitation);
	float shore = 1.0 - smoothstep(0.0, band, under);
	float foam = clamp(shore * mix(smoothstep(0.45, 0.8, grain) * 0.6, smoothstep(0.25, 0.65, grain) * 0.9, agitation), 0.0, 1.0);

	NORMAL = normalize(mix(NORMAL, normalize((VIEW_MATRIX * (MODEL_MATRIX * vec4(plane_normal, 0.0))).xyz), foam * 0.6));
	ALBEDO = mix(body, foam_color, foam);
	EMISSION = sky * fresnel * reflection * (1.0 - foam);
	ALPHA = clamp(mix(opacity, 1.0, fresnel * 0.8) + foam * 0.7, 0.0, 1.0) * smoothstep(0.0, 0.01, through + foam * 0.02);
	ROUGHNESS = mix(0.05, 0.55, foam);
	SPECULAR = 0.6;
	METALLIC = 0.0;
}
