shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back;

// Additive rim light drawn over an object (as a material overlay) to show that it is targeted
// or held. The rim is brightest where the surface turns away from the camera.

uniform vec3 rim_color : source_color = vec3(1.0, 0.85, 0.55);
uniform float strength = 0.9;
uniform float base_glow = 0.06;

void fragment() {
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float rim = pow(1.0 - facing, 2.0);
	ALBEDO = rim_color * (rim * strength + base_glow);
}
