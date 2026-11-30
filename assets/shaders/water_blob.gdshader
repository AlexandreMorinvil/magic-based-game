shader_type spatial;
render_mode blend_mix, cull_back, depth_draw_opaque, specular_schlick_ggx;

// Water out of its pond: a mass of water (WaterBlob, the mesh is a unit sphere scaled to its size),
// the stream running out of a rock's hollow (WaterStream) and drops in the air (WaterDrops). The
// same water: see-through in the middle and reflecting the sky towards its rim.
//
// A mass of water (`deform`) changes shape as WaterBlob tells it (instance uniforms, set every
// physics frame from how it moves): longer or flatter along an axis as it sways (`squash`), a
// tail behind it as it flies (`trail`), and ripples that grow when it is shaken (`agitation`).

uniform vec3 water_color : source_color = vec3(0.13, 0.36, 0.38);
uniform vec3 sky_horizon : source_color = vec3(0.74, 0.77, 0.82);
uniform vec3 sky_zenith : source_color = vec3(0.30, 0.47, 0.74);
// How far the surface ripples at rest, along its normal (in mesh units: a share of the radius for
// a mass of water), and how many ripples fit in a mesh unit.
uniform float wobble = 0.05;
uniform float wobble_frequency = 1.0;
uniform float reflection = 0.7;
// The mesh is the unit sphere of a mass of water: it takes the shape below. Off for other meshes.
uniform bool deform = true;

// xyz: the axis it sways along (mesh space, unit length); w: how much longer it is along it (0.2:
// 20% longer, -0.2: flatter), its volume kept.
instance uniform vec4 squash = vec4(0.0, 1.0, 0.0, 0.0);
// xyz: the way its tail points (behind its motion; mesh space, unit length); w: the tail's length,
// in radii.
instance uniform vec4 trail = vec4(0.0, -1.0, 0.0, 0.0);
// How stirred up it is, from 0 (calm) to 1 (shaken hard): bigger, faster and finer ripples.
instance uniform float agitation = 0.0;

void vertex() {
	// Each mass of water ripples differently: the phase comes from where it is.
	float phase = dot(MODEL_MATRIX[3].xyz, vec3(1.3, 0.7, 2.1));
	vec3 p = VERTEX;
	vec3 n = NORMAL;
	vec3 q = p * wobble_frequency;
	float pace = 1.0 + agitation;
	float w = sin(q.y * 5.0 + TIME * 6.0 * pace + phase) * 0.5
		+ sin(q.x * 4.0 - TIME * 5.0 * pace + phase * 1.7) * 0.3
		+ sin(q.z * 6.0 + TIME * 7.3 * pace + phase * 0.6) * 0.2
		+ sin(q.x * 9.0 + q.z * 7.0 + TIME * 13.0 + phase * 2.3) * 0.6 * agitation;
	p += n * w * wobble * (1.0 + agitation * 2.5);
	if (deform) {
		// The tail: the back of it drawn out behind, narrower towards the tip; the front a little
		// flattened by the air.
		vec3 back = trail.xyz;
		float tail = trail.w;
		float behind = max(dot(n, back), 0.0);
		float ahead = max(-dot(n, back), 0.0);
		float pull = tail * behind * behind * behind;
		float along = dot(p, back);
		vec3 side = p - back * along;
		p = back * (along + pull + ahead * 0.15 * min(tail, 1.0)) + side * (1.0 - 0.45 * pull / (1.0 + pull));
		// The tail is drawn from the rest of it: a little smaller all over.
		p *= pow(1.0 + 0.3 * tail, -1.0 / 3.0);
		// Longer along the axis, thinner across it (or the other way), the same volume.
		float s = max(1.0 + squash.w, 0.3);
		vec3 axis = squash.xyz;
		float pa = dot(p, axis);
		p = axis * pa * s + (p - axis * pa) / sqrt(s);
		float na = dot(n, axis);
		n = normalize(axis * na / s + (n - axis * na) * sqrt(s));
	}
	VERTEX = p;
	NORMAL = n;
}

void fragment() {
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fresnel = 0.04 + 0.96 * pow(1.0 - facing, 3.0);
	vec3 to_camera = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 bounce = reflect(-to_camera, n);
	vec3 sky = mix(sky_horizon, sky_zenith, clamp(bounce.y * 1.4, 0.0, 1.0));
	ALBEDO = water_color;
	EMISSION = sky * fresnel * reflection;
	ALPHA = clamp(0.5 + 0.5 * fresnel, 0.0, 0.95);
	ROUGHNESS = 0.05;
	SPECULAR = 0.6;
}
