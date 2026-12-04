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
// - a body (height_field off): through an ellipsoid round it (body_center, body_axes_inverse:
//   world to its unit sphere), from the surface to where the line of sight leaves it;
// - a wave (height_field on): from the depth of water under the point, along the line of sight down
//   to the ground.
//
// A body's mesh is its points' triangles, each cut into smaller ones: a vertex holds its weights on
// its triangle's three points (VERTEX) and their indices (UV, UV2.x). vertex() puts it on a curved
// patch through the three points and their normals (a PN triangle: patches that share an edge meet
// along it), so the surface is drawn smooth between the points. The points come from shell_points,
// uploaded by LiquidShell after each physics step.
//
// A wave's mesh is a grid with a vertex per cell of its window, at (i, 0, j) in cells (i along the
// way it runs: the mesh's x axis). Its vertices don't move on the CPU: after each physics step,
// WaterWave uploads its cells (depth, ground, velocity) as float textures, and vertex() lifts each
// vertex to its cell's surface. Vertices outside wave_box (the wet cells and two around) are
// clamped onto its edge, so the triangles out there have no area and draw nothing.

uniform bool height_field = false;
uniform vec3 body_center = vec3(0.0);
uniform mat3 body_axes_inverse = mat3(1.0);

// A body's points, one per texel: row 0 where they were at the previous physics step, row 1 at the
// latest, row 2 their normals (not unit length). Drawn shell_blend of the way from row 0 to row 1.
uniform sampler2D shell_points : filter_nearest, repeat_disable;
uniform float shell_blend = 1.0;

// A wave's cells: water depth (m), the ground's top (m), and the velocity (m/s) along its window's
// way on the faces between cells (texel i between cells i - 1 and i). One texel per cell (i, j).
uniform sampler2D wave_depth : filter_nearest, repeat_disable;
uniform sampler2D wave_floor : filter_nearest, repeat_disable;
uniform sampler2D wave_flow : filter_nearest, repeat_disable;
// The velocity (m/s) across, on the faces between cells across (texel (i, j) between cells (i, j - 1)
// and (i, j)): one more row than cells.
uniform sampler2D wave_flow_across : filter_nearest, repeat_disable;
// Its window's size in cells (along, across), the cells drawn (first i, j, last i, j), and the
// size of a cell (m).
uniform ivec2 wave_cells = ivec2(1);
uniform ivec4 wave_box = ivec4(0);
uniform float wave_cell = 0.4;
// A steep front leans forward by wave_lean of its drop to the cell ahead, at most wave_max_lean
// cells, in full once it runs at wave_speed (m/s) (WaterWave's SPEED, LEAN, MAX_LEAN).
uniform float wave_speed = 7.0;
uniform float wave_lean = 0.35;
uniform float wave_max_lean = 0.6;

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

// Depth of water (m) below which a wave's cell is dry (WaterWave.DRY); highest ground (m) a dry cell
// is drawn up to; how far (m) under the ground (or the water beside it) a dry cell is drawn.
const float WAVE_DRY = 0.004;
const float WAVE_FLOOR_CAP = 500.0;
const float WAVE_HIDDEN = 0.05;

varying vec3 world_position;
// A wave's: depth of water drawn (m), foam (0 to 1), unused, and how much its thin edges show.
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

vec3 shell_point(int i) {
	return mix(texelFetch(shell_points, ivec2(i, 0), 0).xyz, texelFetch(shell_points, ivec2(i, 1), 0).xyz, shell_blend);
}

vec3 shell_normal(int i) {
	vec3 g = texelFetch(shell_points, ivec2(i, 2), 0).xyz;
	return dot(g, g) > 1.0e-12 ? normalize(g) : vec3(0.0, 1.0, 0.0);
}

// The control point of a PN triangle's edge from p1 (normal n1) a third of the way to p2: on p1's
// tangent plane.
vec3 pn_edge(vec3 p1, vec3 p2, vec3 n1) {
	return (2.0 * p1 + p2 - dot(p2 - p1, n1) * n1) / 3.0;
}

// The normal halfway along a PN triangle's edge (the mean of its ends' normals, mirrored in the
// plane across the edge's middle).
vec3 pn_edge_normal(vec3 p1, vec3 p2, vec3 n1, vec3 n2) {
	vec3 d = p2 - p1;
	float v = 2.0 * dot(d, n1 + n2) / max(dot(d, d), 1.0e-12);
	return normalize(n1 + n2 - v * d);
}

// A body's vertex: on the cubic patch (PN triangle) through points a, b, c and their normals, at
// weights w (summing to 1); its normal from their quadratic blend.
void shell_vertex(vec3 w, int a, int b, int c, out vec3 vertex, out vec3 normal) {
	vec3 p1 = shell_point(a);
	vec3 p2 = shell_point(b);
	vec3 p3 = shell_point(c);
	vec3 n1 = shell_normal(a);
	vec3 n2 = shell_normal(b);
	vec3 n3 = shell_normal(c);
	vec3 b210 = pn_edge(p1, p2, n1);
	vec3 b120 = pn_edge(p2, p1, n2);
	vec3 b021 = pn_edge(p2, p3, n2);
	vec3 b012 = pn_edge(p3, p2, n3);
	vec3 b102 = pn_edge(p3, p1, n3);
	vec3 b201 = pn_edge(p1, p3, n1);
	vec3 e = (b210 + b120 + b021 + b012 + b102 + b201) / 6.0;
	vec3 b111 = e + (e - (p1 + p2 + p3) / 3.0) * 0.5;
	vec3 w2 = w * w;
	vertex = p1 * w2.x * w.x + p2 * w2.y * w.y + p3 * w2.z * w.z
		+ 3.0 * (b210 * w2.x * w.y + b120 * w.x * w2.y + b201 * w2.x * w.z
			+ b021 * w2.y * w.z + b102 * w.x * w2.z + b012 * w.y * w2.z)
		+ 6.0 * b111 * w.x * w.y * w.z;
	normal = normalize(n1 * w2.x + n2 * w2.y + n3 * w2.z
		+ pn_edge_normal(p1, p2, n1, n2) * w.x * w.y
		+ pn_edge_normal(p2, p3, n2, n3) * w.y * w.z
		+ pn_edge_normal(p3, p1, n3, n1) * w.z * w.x);
}

float wave_depth_at(ivec2 c) {
	if (c.x < 0 || c.y < 0 || c.x >= wave_cells.x || c.y >= wave_cells.y) {
		return 0.0;
	}
	return texelFetch(wave_depth, c, 0).r;
}

float wave_floor_at(ivec2 c) {
	if (c.x < 0 || c.y < 0 || c.x >= wave_cells.x || c.y >= wave_cells.y) {
		return WAVE_FLOOR_CAP;
	}
	return texelFetch(wave_floor, c, 0).r;
}

bool wave_drawn(ivec2 c) {
	return c.x >= wave_box.x && c.y >= wave_box.y && c.x <= wave_box.z && c.y <= wave_box.w;
}

// A wave's vertex (given at its cell, in cells) moved to the surface drawn over its cell, with its
// normal and what it carries to the fragments (vertex_color).
// - The depth drawn is each cell's blurred with its neighbours' (3 x 3), so the edge of the water is
//   a ramp over a cell, not a cliff following the cells' steps.
// - The top is the water's surface, or, dry, just under the ground (under the water next to it where
//   the ground is higher: a wall it lies against).
// - A steep front running fast leans forward (the way its water flows, which a steered wave turns
//   across its cells) and is white: worked out per cell, then blurred with its neighbours' (as the
//   depth), so a front leans and foams as one, not cell by cell.
void wave_vertex(inout vec3 vertex, out vec3 normal, out vec4 color) {
	ivec2 c = clamp(ivec2(round(vertex.xz)), wave_box.xy, wave_box.zw);
	// The cells round it, (di, dj) from it for di and dj -3 to 3 (index (dj + 3) * 7 + di + 3): depth
	// and ground.
	float h[49];
	float g[49];
	for (int dj = -3; dj <= 3; dj++) {
		for (int di = -3; di <= 3; di++) {
			ivec2 q = c + ivec2(di, dj);
			h[(dj + 3) * 7 + di + 3] = wave_depth_at(q);
			g[(dj + 3) * 7 + di + 3] = wave_floor_at(q);
		}
	}
	// The depth and top drawn at the cells di and dj -2 to 2 (index (dj + 2) * 5 + di + 2).
	float d[25];
	float t[25];
	for (int dj = -2; dj <= 2; dj++) {
		for (int di = -2; di <= 2; di++) {
			int k = (dj + 3) * 7 + di + 3;
			float drawn = (4.0 * h[k] + 2.0 * (h[k - 1] + h[k + 1] + h[k - 7] + h[k + 7])
					+ h[k - 8] + h[k - 6] + h[k + 6] + h[k + 8]) / 16.0;
			float top;
			if (drawn > WAVE_DRY) {
				top = g[k] + drawn;
			} else {
				float near = -1.0e9;
				near = h[k - 1] > WAVE_DRY ? max(near, g[k - 1] + h[k - 1]) : near;
				near = h[k + 1] > WAVE_DRY ? max(near, g[k + 1] + h[k + 1]) : near;
				near = h[k - 7] > WAVE_DRY ? max(near, g[k - 7] + h[k - 7]) : near;
				near = h[k + 7] > WAVE_DRY ? max(near, g[k + 7] + h[k + 7]) : near;
				top = (near > -1.0e8 ? min(g[k], near) : min(g[k], WAVE_FLOOR_CAP)) - WAVE_HIDDEN;
			}
			d[(dj + 2) * 5 + di + 2] = drawn;
			t[(dj + 2) * 5 + di + 2] = top;
		}
	}
	// The lean (along and across, m) and foam, blurred over the drawn cells round it. Each cell's front
	// is its drop to the cells ahead the way its water flows (the one ahead along, and the one ahead
	// across, by how much of the flow goes each way).
	vec2 lean = vec2(0.0);
	float foam = 0.0;
	if (d[12] > WAVE_DRY) {
		float weight = 0.0;
		for (int dj = -1; dj <= 1; dj++) {
			for (int di = -1; di <= 1; di++) {
				ivec2 p = c + ivec2(di, dj);
				if (!wave_drawn(p)) {
					continue;
				}
				float w = (di == 0 && dj == 0) ? 4.0 : ((di == 0 || dj == 0) ? 2.0 : 1.0);
				weight += w;
				int m = (dj + 2) * 5 + di + 2;
				if (d[m] <= 0.1) {
					continue;
				}
				vec2 flow = vec2(texelFetch(wave_flow, ivec2(p.x + 1, p.y), 0).r + texelFetch(wave_flow, p, 0).r,
						texelFetch(wave_flow_across, ivec2(p.x, p.y + 1), 0).r + texelFetch(wave_flow_across, p, 0).r) * 0.5;
				float speed = length(flow);
				if (speed < 0.01) {
					continue;
				}
				vec2 way = flow / speed;
				int sx = way.x >= 0.0 ? 1 : -1;
				int sy = way.y >= 0.0 ? 1 : -1;
				float drop = 0.0;
				if (wave_drawn(p + ivec2(sx, 0)) && d[m + sx] > 0.05) {
					drop += abs(way.x) * (t[m] - t[m + sx]);
				}
				if (wave_drawn(p + ivec2(0, sy)) && d[m + 5 * sy] > 0.05) {
					drop += abs(way.y) * (t[m] - t[m + 5 * sy]);
				}
				if (drop > 0.15) {
					lean += w * way * min(wave_lean * drop, wave_max_lean * wave_cell) * clamp(speed / wave_speed, 0.0, 1.0);
					foam += w * clamp((drop - 0.2) / 0.6, 0.0, 1.0) * clamp(speed / 5.0, 0.0, 1.0);
				}
			}
		}
		lean /= weight;
		foam /= weight;
	}
	// The normal, from the tops beside it (on one side only at the edge of the cells drawn).
	float top = t[12];
	float along = (c.x > wave_box.x && c.x < wave_box.z) ? t[13] - t[11]
			: (c.x < wave_box.z ? (t[13] - top) * 2.0 : (top - t[11]) * 2.0);
	float across = (c.y > wave_box.y && c.y < wave_box.w) ? t[17] - t[7]
			: (c.y < wave_box.w ? (t[17] - top) * 2.0 : (top - t[7]) * 2.0);
	normal = normalize(vec3(-along, 2.0 * wave_cell, -across));
	vertex = vec3(float(c.x) * wave_cell + lean.x, top, float(c.y) * wave_cell + lean.y);
	color = vec4(d[12], foam, 0.0, clamp(d[12] / 0.05, 0.0, 1.0));
}

void vertex() {
	vec4 color = COLOR;
	vec3 at = VERTEX;
	vec3 normal;
	if (height_field) {
		wave_vertex(at, normal, color);
	} else {
		shell_vertex(VERTEX, int(UV.x + 0.5), int(UV.y + 0.5), int(UV2.x + 0.5), at, normal);
	}
	VERTEX = at;
	NORMAL = normal;
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// The swell (less where a wave's edge thins out to nothing).
	float edge = height_field ? clamp(color.r / 0.4, 0.0, 1.0) : 1.0;
	float s = noise(world * swell_frequency + vec3(TIME * 0.35, -TIME * 0.5, TIME * 0.28)) - 0.5;
	VERTEX += NORMAL * s * 2.0 * swell * edge;
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vertex_color = color;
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
	if (height_field) {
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
