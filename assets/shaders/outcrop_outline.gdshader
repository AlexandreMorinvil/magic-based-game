shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never, shadows_disabled;

// Outline around a piece of terrain that earth magic can cut free whole: the back of a copy of
// its surface, pushed out from its centre, shows as a band around its silhouette. The ground in
// front hides it, so it follows the piece's edges only where they can be seen. Its width grows
// with distance, so it stays readable far away.
// The mesh is in world coordinates (its node sits at the origin).

uniform vec4 line_color : source_color = vec4(1.0, 0.72, 0.3, 0.9);
uniform vec3 center = vec3(0.0);
// Width (m) per metre of distance from the camera, and its limits (m).
uniform float width_per_meter = 0.005;
uniform float min_width = 0.03;
uniform float max_width = 0.25;
uniform float tremble = 0.0;

void vertex() {
	float distance_to_camera = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	float width = clamp(distance_to_camera * width_per_meter, min_width, max_width);
	VERTEX += normalize(VERTEX - center + vec3(0.0, 0.0001, 0.0)) * width;
	VERTEX += vec3(sin(TIME * 53.0 + VERTEX.y * 7.0), 0.0, cos(TIME * 47.0 + VERTEX.y * 5.0)) * tremble;
}

void fragment() {
	ALBEDO = line_color.rgb;
	ALPHA = line_color.a;
}
