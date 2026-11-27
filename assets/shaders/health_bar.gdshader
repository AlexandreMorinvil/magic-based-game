shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;

// Health bar on a quad that always faces the camera. `ratio` is the current health; `trail`
// lags behind it to show the damage just taken.

uniform float ratio : hint_range(0.0, 1.0) = 1.0;
uniform float trail : hint_range(0.0, 1.0) = 1.0;
uniform vec3 fill_color : source_color = vec3(0.86, 0.26, 0.2);
uniform vec3 trail_color : source_color = vec3(1.0, 0.86, 0.6);
uniform vec3 back_color : source_color = vec3(0.08, 0.08, 0.1);

void vertex() {
	// Billboard: keep the quad's position and size, but face the camera.
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

void fragment() {
	vec2 inner = step(vec2(0.012, 0.14), UV) * step(UV, vec2(0.988, 0.86));
	vec3 color = back_color;
	if (UV.x <= trail) {
		color = trail_color;
	}
	if (UV.x <= ratio) {
		color = fill_color;
	}
	ALBEDO = mix(vec3(0.0), color, inner.x * inner.y);
	ALPHA = 0.9;
}
