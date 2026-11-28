shader_type spatial;
render_mode blend_mix, cull_back, depth_draw_opaque, specular_schlick_ggx;

// A mass of water out of its pond (WaterBlob): a ball of the same water that wobbles and ripples,
// see-through in the middle and reflecting the sky towards its rim. The mesh is a unit sphere
// scaled to the blob's size.

uniform vec3 water_color : source_color = vec3(0.13, 0.36, 0.38);
uniform vec3 sky_horizon : source_color = vec3(0.74, 0.77, 0.82);
uniform vec3 sky_zenith : source_color = vec3(0.30, 0.47, 0.74);
// How far the surface wobbles, as a share of the radius.
uniform float wobble = 0.09;
uniform float reflection = 0.7;

void vertex() {
	// Each blob wobbles differently: the phase comes from where it is.
	float phase = dot(MODEL_MATRIX[3].xyz, vec3(1.3, 0.7, 2.1));
	vec3 p = VERTEX;
	float w = sin(p.y * 5.0 + TIME * 6.0 + phase) * 0.5
		+ sin(p.x * 4.0 - TIME * 5.0 + phase * 1.7) * 0.3
		+ sin(p.z * 6.0 + TIME * 7.3 + phase * 0.6) * 0.2;
	VERTEX += NORMAL * w * wobble;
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
