shader_type spatial;
render_mode blend_mix, cull_back, depth_draw_opaque, specular_schlick_ggx;

// The surface of the water held in a hollow of a rock (WaterPocket, its water simulated as a small
// height field fixed to the rock: TankWater). The mesh is a grid with a vertex per column, in the
// rock's own space (its columns stand along the rock's y): the vertex shader lifts each vertex to
// its column's surface, from the textures of the columns' depth and floor. A wall column next to the
// water takes the height of the water beside it, so the surface reaches into the stone and the
// stone cuts it: a clean waterline where it meets the walls.
//
// The look is the water lying on the terrain's (water.gdshader): clear and greenish where shallow,
// dark where deep, reflecting the sky at grazing angles and the sun as a glint, small ripples (in the
// rock's space: they ride along with it), drifting with the water where it runs, rings where water
// falls in, white where it runs fast or a slosh steepens its surface, and a broken line of foam
// along the walls. No screen or depth texture is read.

#include "res://assets/shaders/water_common.gdshaderinc"

// The columns (TankWater): the water per column (m, over a whole column; where a body stands in it,
// plus the room the body takes, so the surface meets the body at the water's level), its floor
// (rock space y) and open share (the water stands depth / open deep), the flows between them along
// x and along z (m/s), the number of columns along x and z, their width (m), and where the middle
// of column (0, 0) is (rock space x, z).
uniform sampler2D tank_depth : filter_nearest, repeat_disable;
uniform sampler2D tank_floor : filter_nearest, repeat_disable;
uniform sampler2D tank_open : filter_nearest, repeat_disable;
uniform sampler2D tank_flow_x : filter_nearest, repeat_disable;
uniform sampler2D tank_flow_z : filter_nearest, repeat_disable;
uniform ivec2 tank_cells = ivec2(1);
uniform float tank_cell = 0.2;
uniform vec2 tank_origin = vec2(0.0);
// Where water fell in (rock space x, z), when (impact_clock time, s), how hard (0..1; 0: none), and
// how wide (m) (WaterPocket.RING_SLOTS).
uniform vec4 impacts[4];
uniform float impact_radii[4];
uniform float impact_clock = 0.0;

uniform vec3 shallow_color : source_color = vec3(0.16, 0.40, 0.38);
uniform vec3 deep_color : source_color = vec3(0.02, 0.10, 0.15);
uniform vec3 foam_color : source_color = vec3(0.90, 0.94, 0.95);
uniform vec3 sky_horizon : source_color = vec3(0.74, 0.77, 0.82);
uniform vec3 sky_zenith : source_color = vec3(0.30, 0.47, 0.74);
// Depth (m) over which the colour turns from shallow to deep, and at which the water hides about
// two thirds of what is under it.
uniform float color_depth = 1.2;
uniform float clarity = 0.5;
uniform float ripple_strength = 1.0;
uniform float ring_strength = 1.0;
// How much of the sky it reflects at grazing angles.
uniform float reflection = 0.6;

// A column whose floor is at least this high is a wall (TankWater.WALL).
const float WALL = 999.0;
// Water shallower than this (m) is not drawn.
const float DRAWN_DEPTH = 0.002;
// A dry column (in the hollow) with no water next to it is put this far below its floor (m, out of
// sight).
const float HIDDEN_DROP = 0.6;
// Depth (m) below zero given to dry columns, so that a triangle with no wet corner is below zero all
// over, and drawn nowhere.
const float DRY_DEPTH = 0.0005;
// How far a wall column next to the water is drawn: the surface reaches right to its middle (and
// a little way on towards the next, inside the stone).
const float WALL_REACH = 0.02;
// The water is never drawn running faster than this (m/s).
const float MAX_DRAWN_SPEED = 6.0;
// The ripples and foam drift with the current (see water.gdshader).
const float FLOW_CYCLE = 1.0;
const float STILL_SPEED = 0.005;
const float SHIFT_SPEED = 0.05;

// Depth of the water under the surface (m), for its colour; how far inside the drawn water this
// point is (drawn where above 0); how fast the water runs (m/s, rock space x and z); how steep the
// surface is (rise per metre); 1 at a wall's column, 0 in the water; the point and the surface's
// normal (rock space).
varying float water_depth;
varying float drawn;
varying vec2 water_velocity;
varying float water_steepness;
varying float wall_near;
varying vec3 local_position;
varying vec3 local_normal;

// Column c (floor, how deep its water stands). Outside the grid is wall.
vec2 column_at(ivec2 c) {
	if (c.x < 0 || c.y < 0 || c.x >= tank_cells.x || c.y >= tank_cells.y) {
		return vec2(WALL, 0.0);
	}
	float open = texelFetch(tank_open, c, 0).r;
	float held = texelFetch(tank_depth, c, 0).r;
	return vec2(texelFetch(tank_floor, c, 0).r, open > 0.0 ? held / open : 0.0);
}

float wet_level(vec2 v) {
	return v.y > DRAWN_DEPTH ? v.x + v.y : -1.0e9;
}

// How a column is drawn, from it and its eight neighbours: its surface height, the depth for its
// colour, and how far inside the drawn water it is (see `drawn`). A wet column: its own surface. A
// wall next to water: the highest water beside it, as deep as that. A dry column of the hollow next
// to water: that water, but no higher than its floor (so the floor cuts it). With no water beside
// it: hidden (a wall at -1.0e9: the caller puts it at the water's height).
vec3 drawn_column(vec2 here, vec2 a, vec2 b, vec2 c, vec2 d, vec2 e, vec2 f, vec2 g, vec2 h) {
	if (here.y > DRAWN_DEPTH) {
		return vec3(here.x + here.y, here.y, here.y);
	}
	float beside = max(max(max(wet_level(a), wet_level(b)), max(wet_level(c), wet_level(d))),
			max(max(wet_level(e), wet_level(f)), max(wet_level(g), wet_level(h))));
	if (here.x >= WALL) {
		if (beside < -1.0e8) {
			return vec3(-1.0e9, 0.0, -1.0);
		}
		float deepest = max(max(max(a.y, b.y), max(c.y, d.y)), max(max(e.y, f.y), max(g.y, h.y)));
		return vec3(beside, deepest, WALL_REACH);
	}
	if (beside < -1.0e8) {
		return vec3(here.x - HIDDEN_DROP, 0.0, -1.0);
	}
	float level = min(beside, here.x);
	return vec3(level, 0.0, min(level - here.x, 0.0) - DRY_DEPTH);
}

void vertex() {
	ivec2 c = ivec2(round(VERTEX.xz));
	// The columns up to two away (index: (dz + 2) * 5 + dx + 2).
	vec2 raw[25];
	for (int dz = -2; dz <= 2; dz++) {
		for (int dx = -2; dx <= 2; dx++) {
			raw[(dz + 2) * 5 + dx + 2] = column_at(c + ivec2(dx, dz));
		}
	}
	// The column and the eight around it (index: (dz + 1) * 3 + dx + 1), drawn.
	vec3 around[9];
	float highest = -1.0e9;
	for (int dz = -1; dz <= 1; dz++) {
		for (int dx = -1; dx <= 1; dx++) {
			int i = (dz + 2) * 5 + dx + 2;
			vec3 v = drawn_column(raw[i], raw[i - 1], raw[i + 1], raw[i - 5], raw[i + 5], raw[i - 6], raw[i - 4], raw[i + 4], raw[i + 6]);
			around[(dz + 1) * 3 + dx + 1] = v;
			highest = max(highest, v.x);
		}
	}
	// A hidden wall takes the height of the highest water drawn around it, so no triangle reaches up
	// or down the stone (with none around, it isn't drawn at all).
	for (int k = 0; k < 9; k++) {
		if (around[k].x < -1.0e8) {
			around[k].x = highest > -1.0e8 ? highest : 0.0;
		}
	}
	vec3 here = around[4];
	float level = here.x;
	bool wet_here = raw[12].y > DRAWN_DEPTH;
	// Where the water sloshes, neighbouring columns can differ by a few centimetres: smooth the
	// drawn surface over the wet columns around (still water is unchanged).
	if (wet_here) {
		float sum = 0.0;
		float weight = 0.0;
		for (int k = 0; k < 9; k++) {
			if (around[k].z > 0.0) {
				float w = k == 4 ? 4.0 : (k % 2 == 1 ? 2.0 : 1.0);
				sum += around[k].x * w;
				weight += w;
			}
		}
		level = sum / weight;
	}
	// The slope, averaged over the columns around (steep drops clamped).
	float slope_x = 0.0;
	float slope_z = 0.0;
	for (int k = 0; k < 3; k++) {
		float w = k == 1 ? 2.0 : 1.0;
		slope_x += w * (clamp(around[k * 3 + 2].x - here.x, -0.4, 0.4) - clamp(around[k * 3].x - here.x, -0.4, 0.4));
		slope_z += w * (clamp(around[6 + k].x - here.x, -0.4, 0.4) - clamp(around[k].x - here.x, -0.4, 0.4));
	}
	slope_x *= 0.25;
	slope_z *= 0.25;
	water_depth = here.y;
	drawn = here.z;
	wall_near = raw[12].x >= WALL ? 1.0 : 0.0;
	water_steepness = length(vec2(slope_x, slope_z)) / (2.0 * tank_cell);
	// A thin sheet of water lies flat on the floor: only water with some depth shows its waves.
	vec3 waved = normalize(vec3(-slope_x, 2.0 * tank_cell, -slope_z));
	local_normal = normalize(mix(vec3(0.0, 1.0, 0.0), waved, smoothstep(0.02, 0.2, here.y)));
	NORMAL = local_normal;
	VERTEX = vec3(tank_origin.x + float(c.x) * tank_cell, level, tank_origin.y + float(c.y) * tank_cell);
	local_position = VERTEX;
	// The water's velocity: the mean of the flows through the faces on either side.
	water_velocity = vec2(0.0);
	if (wet_here) {
		vec2 through = vec2(texelFetch(tank_flow_x, c, 0).r + texelFetch(tank_flow_x, c + ivec2(1, 0), 0).r,
				texelFetch(tank_flow_z, c, 0).r + texelFetch(tank_flow_z, c + ivec2(0, 1), 0).r) * 0.5;
		float speed = length(through);
		water_velocity = speed > MAX_DRAWN_SPEED ? through * (MAX_DRAWN_SPEED / speed) : through;
	}
}

void fragment() {
	if (drawn <= 0.0) {
		discard;
	}
	float d = max(water_depth, 0.0);
	vec2 p = local_position.xz;
	vec2 velocity = water_velocity;
	float speed = length(velocity);
	// Running water streaks rather than ripples.
	float rush = smoothstep(0.6, 2.4, speed);
	vec2 slope;
	float grain;
	if (speed < STILL_SPEED) {
		slope = ripples(p, TIME);
		grain = foam_grain(p, TIME);
	} else {
		// The ripples and the foam drift with the water (a flow map: see water.gdshader).
		float phase_a = fract(TIME / FLOW_CYCLE);
		float phase_b = fract(phase_a + 0.5);
		float weight_a = 1.0 - abs(2.0 * phase_a - 1.0);
		float weight_b = 1.0 - weight_a;
		float boost = inversesqrt(weight_a * weight_a + weight_b * weight_b);
		vec2 shift = vec2(3.7, 1.9) * smoothstep(STILL_SPEED, SHIFT_SPEED, speed);
		vec2 at_a = p - velocity * ((phase_a - 0.5) * FLOW_CYCLE);
		vec2 at_b = p - velocity * ((phase_b - 0.5) * FLOW_CYCLE) + shift;
		slope = (running_ripples(at_a, TIME) * weight_a + running_ripples(at_b, TIME) * weight_b) * boost;
		grain = 0.5 + (foam_grain(at_a, TIME) * weight_a + foam_grain(at_b, TIME) * weight_b - 0.5) * boost;
	}
	slope *= ripple_strength * mix(1.0, 0.5, rush);
	for (int i = 0; i < 4; i++) {
		slope += ring_slope(p, impacts[i], impact_radii[i], impact_clock) * ring_strength;
	}
	vec3 n_local = normalize(normalize(local_normal) + vec3(-slope.x, 0.0, -slope.y));
	vec3 n = normalize((MODEL_MATRIX * vec4(n_local, 0.0)).xyz);
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);

	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fresnel = 0.02 + 0.98 * pow(1.0 - facing, 5.0);
	vec3 to_camera = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec3 bounce = reflect(-to_camera, n);
	vec3 sky = mix(sky_horizon, sky_zenith, clamp(bounce.y * 1.4, 0.0, 1.0));

	float deep = 1.0 - exp(-d / color_depth);
	vec3 body = mix(shallow_color, deep_color, deep);
	float opacity = 1.0 - exp(-d / clarity);

	// Foam where the water runs fast or a slosh steepens it (white water), a broken line of it along
	// the walls (the stone cuts the surface about half way to a wall column's middle), and along a
	// shore where the floor comes out of the water (tipped).
	float churn = smoothstep(0.3, 1.1, water_steepness) * smoothstep(0.02, 0.08, d);
	float white = max(rush, churn);
	float wall = smoothstep(0.12, 0.45, wall_near);
	float shore = max(wall, (1.0 - smoothstep(0.0, 0.045, d)) * smoothstep(0.003, 0.012, d));
	float foam = clamp(white * mix(0.55, 1.0, smoothstep(0.25, 0.7, grain)) + shore * smoothstep(0.5, 0.85, grain) * 0.45, 0.0, 1.0);

	// Foam is lit evenly (it is bubbles, not a smooth surface).
	vec3 up = normalize((MODEL_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	NORMAL = normalize(mix(NORMAL, (VIEW_MATRIX * vec4(up, 0.0)).xyz, foam * 0.6));
	ALBEDO = mix(body, foam_color, foam);
	EMISSION = sky * fresnel * reflection * (1.0 - foam);
	ALPHA = clamp(mix(opacity, 1.0, fresnel * 0.8) + foam * 0.7, 0.0, 1.0) * smoothstep(0.0, 0.012, drawn);
	ROUGHNESS = mix(0.05, 0.55, foam);
	SPECULAR = 0.6;
	METALLIC = 0.0;
}
