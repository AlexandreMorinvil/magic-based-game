shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back;

// Glow drawn over a piece of terrain that earth magic can cut free whole (an outcrop), on a copy
// of its surface pushed out a little: a rim where it turns away from the camera, a bright line
// where it will be cut, and, while it is being cut free, a glow that climbs from the cut to its
// top as the charge fills, with the piece trembling more and more.
// The mesh is in world coordinates (its node sits at the origin).

uniform vec3 glow_color : source_color = vec3(1.0, 0.72, 0.3);
uniform float strength = 0.5;
// How far (m) the copy is pushed out, away from the piece's centre.
uniform float grow = 0.025;
uniform vec3 center = vec3(0.0);
uniform float cut_height = 0.0;
uniform float top_height = 1.0;
// Progress of the cut (0..1), or below 0 when it isn't being cut.
uniform float charge = -1.0;
// How far (m) it trembles.
uniform float tremble = 0.0;

varying vec3 world_position;

void vertex() {
	vec3 away = VERTEX - center;
	VERTEX += normalize(away + vec3(0.0, 0.0001, 0.0)) * grow;
	VERTEX += vec3(sin(TIME * 53.0 + VERTEX.y * 7.0), 0.0, cos(TIME * 47.0 + VERTEX.y * 5.0)) * tremble;
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float rim = pow(1.0 - facing, 2.0);
	float cut_line = 1.0 - smoothstep(0.02, 0.09, abs(world_position.y - cut_height - 0.03));
	float glow = rim * 0.8 + 0.06 + cut_line * 1.6;
	if (charge >= 0.0) {
		float level = mix(cut_height, top_height, charge);
		float filled = 1.0 - smoothstep(level - 0.2, level + 0.02, world_position.y);
		float front = 1.0 - smoothstep(0.0, 0.1, abs(world_position.y - level));
		glow += filled * 0.3 + front * 0.9;
	}
	ALBEDO = glow_color * glow * strength;
}
