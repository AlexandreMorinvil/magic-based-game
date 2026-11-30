shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_opaque, specular_schlick_ggx, shadows_disabled;

// A body of water in the air (LiquidBody) drawn as one smooth surface: the parcels it is made of,
// spheres blended into each other with a smooth minimum (metaballs). Two parcels at their rest
// distance read as one surface, a stretched link as a thin neck, and two bodies touching flow into
// one. The mesh is only a box around the body: each pixel of it follows its line of sight into the
// box (sphere tracing) until it meets the surface, or is dropped if it misses.
//
// Kept cheap for the web (compatibility renderer, no screen or depth texture read, DEPTH not
// written): each pixel first picks out the few parcels its line of sight passes near, and marches
// only through those, from where it first nears one to where it leaves the last, in at most
// MAX_STEPS steps. Bodies far away or small on screen are drawn as spheres instead (LiquidBody).
//
// The same water as elsewhere: its colour, the sky reflected towards its rim, see-through in the
// middle.

// The parcels: xyz where each is from the middle of the box (m, world axes), w its radius (m).
// Moving fast, a parcel is drawn out along its motion: a capsule from its point less to its
// point plus `stretches` (xyz, m; zero when still).
uniform vec4 parcels[32];
uniform vec4 stretches[32];
uniform int parcel_count = 0;
// How far apart (m) two parcels' surfaces can be and still blend into one.
uniform float blend = 0.1;
// Ripples on the surface (m), and how many fit in a metre.
uniform float wobble = 0.006;
uniform float wobble_frequency = 9.0;

uniform vec3 water_color : source_color = vec3(0.13, 0.36, 0.38);
uniform vec3 deep_color : source_color = vec3(0.04, 0.16, 0.20);
uniform vec3 sky_horizon : source_color = vec3(0.74, 0.77, 0.82);
uniform vec3 sky_zenith : source_color = vec3(0.30, 0.47, 0.74);
uniform float reflection = 0.6;
// Water (m) through which the colour turns deep.
uniform float color_depth = 0.8;

const int MAX_STEPS = 28;
const int MAX_PARCELS = 32;

varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// The smooth minimum of two distances: the same as min() further apart than k, blended closer.
float smooth_min(float a, float b, float k) {
	float h = max(k - abs(a - b), 0.0) / k;
	return min(a, b) - h * h * k * 0.25;
}

// Distance (m) from p to the surface made of the parcels picked out (negative inside), plus the
// ripples. A macro, so the picked parcels (a local array) need not be passed to a function.
#define SURFACE(p, result) { \
	result = 1e5; \
	for (int m = 0; m < picked_count; m++) { \
		vec4 s = picked[m]; \
		vec3 h = picked_stretch[m]; \
		vec3 from_middle = p - s.xyz; \
		float u = clamp(dot(from_middle, h) / max(dot(h, h), 1e-8), -1.0, 1.0); \
		result = smooth_min(result, length(from_middle - h * u) - s.w, blend); \
	} \
	result += wobble * sin(p.x * wobble_frequency + TIME * 5.0) * sin(p.y * wobble_frequency * 1.3 - TIME * 4.3) * sin(p.z * wobble_frequency * 0.9 + TIME * 3.7); \
}

void fragment() {
	vec3 center = NODE_POSITION_WORLD;
	vec3 origin = CAMERA_POSITION_WORLD - center;
	vec3 ray = normalize(world_position - CAMERA_POSITION_WORLD);
	// One face of the box per pixel: the near ones, or the far ones with the camera inside it. (The
	// mesh is a cube from -1 to 1, scaled to half the box's size.)
	vec3 half_size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	bool inside = all(lessThan(abs(origin), half_size));
	if (FRONT_FACING == inside) {
		discard;
	}
	// The parcels this line of sight passes near, and the stretch of it where it does.
	vec4 picked[MAX_PARCELS];
	vec3 picked_stretch[MAX_PARCELS];
	int picked_count = 0;
	float near = 1e5;
	float far = 0.0;
	for (int i = 0; i < MAX_PARCELS; i++) {
		if (i >= parcel_count) {
			break;
		}
		vec4 s = parcels[i];
		vec3 h = stretches[i].xyz;
		vec3 to_parcel = s.xyz - origin;
		float along = dot(to_parcel, ray);
		float reach = s.w + length(h) + blend + wobble;
		float aside = dot(to_parcel, to_parcel) - along * along;
		if (aside < reach * reach) {
			picked[picked_count] = s;
			picked_stretch[picked_count] = h;
			picked_count++;
			float half_chord = sqrt(reach * reach - aside);
			near = min(near, along - half_chord);
			far = max(far, along + half_chord);
		}
	}
	if (picked_count == 0) {
		discard;
	}
	// Sphere tracing from where it nears the first parcel.
	float t = max(near, 0.0);
	float d = 1e5;
	bool hit = false;
	for (int step = 0; step < MAX_STEPS; step++) {
		vec3 p = origin + ray * t;
		SURFACE(p, d)
		if (d < 0.001 + t * 0.0015) {
			hit = true;
			break;
		}
		t += max(d, 0.004);
		if (t > far) {
			break;
		}
	}
	if (!hit) {
		discard;
	}
	vec3 at = origin + ray * t;
	// The surface's normal, from its slope (four samples around the point).
	const vec2 e = vec2(1.0, -1.0) * 0.004;
	float a0;
	float a1;
	float a2;
	float a3;
	vec3 q0 = at + e.xyy;
	vec3 q1 = at + e.yyx;
	vec3 q2 = at + e.yxy;
	vec3 q3 = at + e.xxx;
	SURFACE(q0, a0)
	SURFACE(q1, a1)
	SURFACE(q2, a2)
	SURFACE(q3, a3)
	vec3 n = normalize(e.xyy * a0 + e.yyx * a1 + e.yxy * a2 + e.xxx * a3);
	// How much water the line of sight goes through, roughly: from the surface to the far side of
	// the parcels it passes.
	float thickness = clamp(far - t, 0.0, color_depth * 2.0);
	float facing = clamp(dot(n, -ray), 0.0, 1.0);
	float fresnel = 0.04 + 0.96 * pow(1.0 - facing, 3.0);
	vec3 bounce = reflect(ray, n);
	vec3 sky = mix(sky_horizon, sky_zenith, clamp(bounce.y * 1.4, 0.0, 1.0));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	// Lit where the surface is, not where the box's face is (the light would jump at its edges).
	LIGHT_VERTEX = (VIEW_MATRIX * vec4(center + at, 1.0)).xyz;
	ALBEDO = mix(water_color, deep_color, clamp(thickness / color_depth, 0.0, 1.0) * 0.6);
	EMISSION = sky * fresnel * reflection;
	ALPHA = clamp(0.55 + 0.45 * fresnel + thickness * 0.15, 0.0, 0.95);
	ROUGHNESS = 0.05;
	SPECULAR = 0.6;
}
