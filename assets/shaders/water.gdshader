shader_type spatial;
render_mode blend_mix, cull_back, depth_draw_opaque, specular_schlick_ggx;

// The water's surface (see WaterSurface). Each vertex sits on one water column: the vertex shader
// lifts it to the column's surface height, worked out from the field textures, blending from the
// previous simulation step to the latest one so the water moves smoothly between steps.
//
// The field textures are arrays with one layer per tile of the field (16 x 16 columns) and one
// texel per column: red the height of the floor the water rests on (ground plus anything standing
// in it), green the depth, blue the flow (m3/s) to the next column in +x, alpha to the next in +z.
// Next to the water, a dry column takes the height of the water beside it, so the surface reaches
// under the bank and the bank cuts it.
//
// Depth (surface minus ground) drives the look: clear and greenish where shallow, dark blue and
// opaque where deep, fading to nothing at the shoreline, where the depth reaches zero. Small
// ripples move over it, carried along by the current where the water runs, and rings spread from
// where things land in it. It reflects the sky at grazing angles and the sun as a glint, and it
// foams where it runs fast (a broken wall pouring out, a stream) and along the very edge.
// Where the water falls off a ledge, the face from the edge down to the water below is a sheet of
// white water streaked downwards, foaming where it lands.
// No screen or depth texture is read: the same look on desktop and on the web.

uniform sampler2DArray field_previous : filter_nearest, repeat_disable;
uniform sampler2DArray field_latest : filter_nearest, repeat_disable;
// 0 shows the previous step, 1 the latest.
uniform float blend = 1.0;
// World x and z of column (0, 0), the width of a column, and the number of tiles along x and z.
// Column (0, 0) is in the ring of wall columns around the tiles.
uniform vec2 field_origin = vec2(0.0);
uniform float cell_size = 0.3333333;
uniform ivec2 tile_count = ivec2(1);

uniform vec3 shallow_color : source_color = vec3(0.16, 0.40, 0.38);
uniform vec3 deep_color : source_color = vec3(0.02, 0.10, 0.15);
uniform vec3 foam_color : source_color = vec3(0.90, 0.94, 0.95);
uniform vec3 sky_horizon : source_color = vec3(0.74, 0.77, 0.82);
uniform vec3 sky_zenith : source_color = vec3(0.30, 0.47, 0.74);
// Depth (m) over which the colour turns from shallow to deep.
uniform float color_depth = 1.2;
// Depth (m) at which the water hides about two thirds of what is under it.
uniform float clarity = 0.5;
uniform float ripple_strength = 1.0;
// How much of the sky it reflects at grazing angles.
uniform float reflection = 0.6;

// Columns along each side of a tile (WaterField.TILE).
const int TILE = 16;
// Water shallower than this (m) is not drawn (WaterSurface.DRAWN_DEPTH).
const float DRAWN_DEPTH = 0.002;
// Where a dry column has no water next to it, the surface is put this far below its ground (m, out
// of sight).
const float HIDDEN_DROP = 0.6;
// Depth (m) below zero given to dry columns (see vertex()).
const float DRY_DEPTH = 0.0005;
// Floors are drawn no higher than this (m): the walls around the field are far higher.
const float FLOOR_CAP = 60.0;
// The water is never drawn running faster than this (m/s).
const float MAX_DRAWN_SPEED = 10.0;
// The ripples and foam drift with the current: each of the two copies of the pattern drifts for
// this long (s), then jumps back while the other one shows.
const float FLOW_CYCLE = 1.0;
// Below this speed (m/s), water counts as still: one copy of the pattern, which doesn't drift.
const float STILL_SPEED = 0.005;
// At this speed (m/s) and above, the second copy of the pattern is shifted fully away from the
// first (below it, less, so still water looks just as it would without the drift).
const float SHIFT_SPEED = 0.05;
// Where the floor drops by more than this (m) from one column to the next and the water below is
// lower than the ledge, the water falls off it (WaterField.FALL_HEIGHT): the face from the lip down
// to the water below is drawn as falling water, and it foams where it lands.
const float FALL_HEIGHT = 0.2;
// How fast the streaks of falling water run down its face (m/s).
const float FALL_SPEED = 2.2;
// Water going over a ledge (m deep at the lip) is drawn falling from FALL_FILM, fully from FALL_SHEET.
const float FALL_FILM = 0.008;
const float FALL_SHEET = 0.05;
// Where things landed in the water, newest written over the oldest (WaterSurface): world x, world
// z, the impact_clock time it landed (s), and how strong it was (0..1; 0: none).
uniform vec4 impacts[8];
// How wide each landing was (m): its ring starts at this radius.
uniform float impact_radii[8];
// Time (s) on the game's clock, for the rings (WaterSurface keeps it: it stops when the game pauses).
uniform float impact_clock = 0.0;
// How much the rings bend the surface.
uniform float ring_strength = 1.0;
// How fast the rings spread (m/s), and how long they last (s; WaterSurface.RING_LIFE).
const float RING_SPEED = 0.9;
const float RING_LIFE = 1.6;
// Wavelength of the rings (m) as they start, and how much it grows each second.
const float RING_WAVELENGTH = 0.16;
const float RING_STRETCH = 0.12;
// Slope (rise per metre) of the rings of a full-strength landing as they start.
const float RING_SLOPE = 0.35;

varying float water_depth;
// How fast the water runs along x and z (m/s).
varying vec2 water_velocity;
// How steep the surface is (rise per metre): water pouring over an edge, churning.
varying float water_steepness;
varying vec3 world_position;
// 1 at the lip and at the foot of a ledge the water falls off (so 1 all over the face between
// them), and 1 at the foot alone for water_foot; less where the water going over is shallower than
// FALL_SHEET, none for a film thinner than FALL_FILM.
varying float water_fall;
varying float water_foot;

// Column c as stored (floor height, depth, flow to +x, flow to +z), blended between the two steps.
// Outside the tiles is dry wall.
vec4 column_at(ivec2 c) {
	ivec2 inner = c - ivec2(1);
	if (inner.x < 0 || inner.y < 0 || inner.x >= tile_count.x * TILE || inner.y >= tile_count.y * TILE) {
		return vec4(FLOOR_CAP, 0.0, 0.0, 0.0);
	}
	ivec2 tile = inner / TILE;
	ivec3 at = ivec3(inner - tile * TILE, tile.y * tile_count.x + tile.x);
	vec4 v = mix(texelFetch(field_previous, at, 0), texelFetch(field_latest, at, 0), blend);
	v.r = min(v.r, FLOOR_CAP);
	return v;
}

float wet_level(vec4 v) {
	return v.g > DRAWN_DEPTH ? v.r + v.g : -1.0e9;
}

// The height the surface is drawn at over a column, from the column and its eight neighbours: its
// own surface if it is wet; if it is dry, the highest wet neighbour's surface, but no higher than
// its own floor (so the bank cuts it), or out of sight below its floor if no neighbour is wet.
// (The diagonal neighbours count too: the mesh joins them. A dry column touching the water only at
// a corner, hidden below its own floor, would pull a thin sliver of water up to it: up the side of
// a wall, a needle of water as tall as the wall.)
float drawn_level(vec4 here, vec4 a, vec4 b, vec4 c, vec4 d, vec4 e, vec4 f, vec4 g, vec4 h) {
	if (here.g > DRAWN_DEPTH) {
		return here.r + here.g;
	}
	float beside = max(max(max(wet_level(a), wet_level(b)), max(wet_level(c), wet_level(d))),
			max(max(wet_level(e), wet_level(f)), max(wet_level(g), wet_level(h))));
	return beside > -1.0e8 ? min(beside, here.r) : here.r - HIDDEN_DROP;
}

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	ivec2 c = ivec2(round((world.xz - field_origin) / cell_size));
	// The columns up to two away (index: (dz + 2) * 5 + dx + 2): the column, the eight around it,
	// and theirs.
	vec4 raw[25];
	for (int dz = -2; dz <= 2; dz++) {
		for (int dx = -2; dx <= 2; dx++) {
			raw[(dz + 2) * 5 + dx + 2] = column_at(c + ivec2(dx, dz));
		}
	}
	// The column and the eight around it (index: (dz + 1) * 3 + dx + 1): drawn surface height, floor.
	vec2 around[9];
	for (int dz = -1; dz <= 1; dz++) {
		for (int dx = -1; dx <= 1; dx++) {
			int i = (dz + 2) * 5 + dx + 2;
			float drawn = drawn_level(raw[i], raw[i - 1], raw[i + 1], raw[i - 5], raw[i + 5], raw[i - 6], raw[i - 4], raw[i + 4], raw[i + 6]);
			around[(dz + 1) * 3 + dx + 1] = vec2(drawn, raw[i].r);
		}
	}
	vec2 here = around[4];
	float raw_level = here.x;
	float level = raw_level;
	// The columns around that are across a ledge the water falls off: this column is its lip (the
	// floor there is far below this one's, and so is the water on it) or its foot (the other way
	// round). Nothing is smoothed across a ledge, so the water stays level up to its edge and the
	// falling face stays sharp.
	// A lip's vertex is moved out to the edge of its column, so the water stays level right up to the
	// edge and falls from there, rather than from the middle of the column through the ledge.
	bool across[9];
	water_fall = 0.0;
	water_foot = 0.0;
	vec2 to_edge = vec2(0.0);
	bool wet_here = raw_level - here.y > DRAWN_DEPTH;
	for (int k = 0; k < 9; k++) {
		vec2 n = around[k];
		bool lip = wet_here && n.y < here.y - FALL_HEIGHT && n.x < here.y;
		bool foot = n.x - n.y > DRAWN_DEPTH && here.y < n.y - FALL_HEIGHT && raw_level < n.y;
		across[k] = lip || foot;
		if (k % 2 == 1 && (lip || foot)) {
			// As strong as the water going over is deep: a film over an edge (water thrown on top of a
			// boulder) only wets the face, it isn't a curtain of white water.
			float sheet = smoothstep(FALL_FILM, FALL_SHEET, lip ? raw_level - here.y : n.x - n.y);
			water_fall = max(water_fall, sheet);
			water_foot = foot ? max(water_foot, sheet) : water_foot;
			if (lip) {
				to_edge += vec2(float(k % 3 - 1), float(k / 3 - 1));
			}
		}
	}
	to_edge = clamp(to_edge, vec2(-1.0), vec2(1.0)) * (0.5 * cell_size);
	VERTEX.xz += to_edge;
	world.xz += to_edge;
	// Where the water churns, neighbouring columns can differ by a few centimetres: smooth the drawn
	// surface over the wet columns around (a still pond is unchanged).
	if (wet_here) {
		float sum = 0.0;
		float weight = 0.0;
		for (int k = 0; k < 9; k++) {
			if (around[k].x - around[k].y > DRAWN_DEPTH && !across[k]) {
				float w = k == 4 ? 4.0 : (k % 2 == 1 ? 2.0 : 1.0);
				sum += around[k].x * w;
				weight += w;
			}
		}
		level = sum / weight;
	}
	// The slope, averaged over the columns around (steep drops to hidden columns are clamped, and
	// drops across a ledge left out: the falling face takes its own slope in the fragment).
	float slope_x = 0.0;
	float slope_z = 0.0;
	for (int k = 0; k < 3; k++) {
		float w = k == 1 ? 2.0 : 1.0;
		float right = across[k * 3 + 2] ? raw_level : around[k * 3 + 2].x;
		float left = across[k * 3] ? raw_level : around[k * 3].x;
		float back = across[6 + k] ? raw_level : around[6 + k].x;
		float front = across[k] ? raw_level : around[k].x;
		slope_x += w * (clamp(right - raw_level, -0.4, 0.4) - clamp(left - raw_level, -0.4, 0.4));
		slope_z += w * (clamp(back - raw_level, -0.4, 0.4) - clamp(front - raw_level, -0.4, 0.4));
	}
	slope_x *= 0.25;
	slope_z *= 0.25;
	// A dry column's depth is at most -DRY_DEPTH, not 0: a triangle with no wet corner is then below
	// zero all over, not zero along an edge, where rounding let thin slivers of it through (a tall
	// triangle up the side of a wall drew a dotted line up into the sky).
	water_depth = wet_here ? level - here.y : min(level - here.y, 0.0) - DRY_DEPTH;
	water_steepness = length(vec2(slope_x, slope_z)) / (2.0 * cell_size);
	// A thin sheet of water lies flat on the ground: only water with some depth shows its waves.
	vec3 waved = normalize(vec3(-slope_x, 2.0 * cell_size, -slope_z));
	NORMAL = normalize(mix(vec3(0.0, 1.0, 0.0), waved, smoothstep(0.02, 0.2, water_depth)));
	VERTEX.y = level - MODEL_MATRIX[3].y;
	// The water's velocity: the mean of the flows through the pipes on either side, over the
	// column's cross-section (as deep as at least 4 cm, so films don't count as rushing).
	vec4 centre = raw[12];
	water_velocity = vec2(0.0);
	if (centre.g > DRAWN_DEPTH) {
		vec2 through = vec2(centre.b + raw[11].b, centre.a + raw[7].a) * 0.5;
		water_velocity = through / (cell_size * max(centre.g, 0.04));
		float speed = length(water_velocity);
		if (speed > MAX_DRAWN_SPEED) {
			water_velocity *= MAX_DRAWN_SPEED / speed;
		}
	}
	world_position = vec3(world.x, level, world.z);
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

// Slope (along x and z) of one train of small waves.
vec2 wave(vec2 p, vec2 direction, float wavenumber, float speed, float amplitude, float t) {
	float phase = dot(direction, p) * wavenumber + t * speed;
	return direction * (amplitude * wavenumber * cos(phase));
}

// Slope of the ripples moving over the surface at p.
vec2 ripples(vec2 p, float t) {
	vec2 s = wave(p, normalize(vec2(1.0, 0.35)), 1.7, 1.1, 0.02, t);
	s += wave(p, normalize(vec2(-0.6, 1.0)), 2.3, 1.4, 0.014, t);
	s += wave(p, normalize(vec2(0.2, -1.0)), 3.7, 1.9, 0.008, t);
	s += wave(p, normalize(vec2(-1.0, -0.4)), 5.3, 2.4, 0.005, t);
	vec2 q = p * 2.3 + vec2(t * 0.35, -t * 0.28);
	float e = 0.08;
	float n0 = value_noise(q);
	s += vec2(value_noise(q + vec2(e, 0.0)) - n0, value_noise(q + vec2(0.0, e)) - n0) * (0.05 / e);
	return s;
}

// The slope of value_noise() at p, worked out rather than measured (one noise lookup instead of
// three; within a few percent of the measured slope ripples() uses).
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

// ripples(), a little cheaper, for running water (two copies of it are drawn there).
vec2 running_ripples(vec2 p, float t) {
	vec2 s = wave(p, normalize(vec2(1.0, 0.35)), 1.7, 1.1, 0.02, t);
	s += wave(p, normalize(vec2(-0.6, 1.0)), 2.3, 1.4, 0.014, t);
	s += wave(p, normalize(vec2(0.2, -1.0)), 3.7, 1.9, 0.008, t);
	s += wave(p, normalize(vec2(-1.0, -0.4)), 5.3, 2.4, 0.005, t);
	return s + value_noise_slope(p * 2.3 + vec2(t * 0.35, -t * 0.28)) * 0.05;
}

// The grain of the foam at p (0..1).
float foam_grain(vec2 p, float t) {
	return value_noise(p * 3.0 + vec2(0.0, t * 0.7)) * 0.6 + value_noise(p * 7.0 - vec2(t * 0.9)) * 0.4;
}

// Slope of the rings spreading from where things landed, at p. Each landing sends out a few
// crests behind a leading one; they spread, grow longer and fade.
vec2 rings(vec2 p) {
	vec2 s = vec2(0.0);
	for (int i = 0; i < 8; i++) {
		vec4 impact = impacts[i];
		float age = impact_clock - impact.z;
		if (impact.w <= 0.0 || age < 0.0 || age > RING_LIFE) {
			continue;
		}
		vec2 to = p - impact.xy;
		float r = length(to);
		// How far outside the leading crest p is: the crests trail behind it, in a band that
		// widens as they spread.
		float front = r - impact_radii[i] - RING_SPEED * age;
		float width = 0.1 + 0.3 * age;
		float x = front / width + 1.0;
		if (abs(x) > 3.0) {
			continue;
		}
		float k = 6.2831853 / (RING_WAVELENGTH + RING_STRETCH * age);
		float fade = 1.0 - age / RING_LIFE;
		// The crests' height is sin(k * front) times the band; their slope along the radius (the
		// band's own slope is small next to the crests').
		float along = impact.w * fade * fade * exp(-x * x) * cos(k * front) * RING_SLOPE;
		s += to / max(r, 0.001) * along;
	}
	return s;
}

void fragment() {
	// How the surface runs across the screen, for the slope of a falling face (below). Taken here,
	// before any pixel is discarded or branches off: inside a branch, at its edge, they would be
	// undefined (a dotted line along the edge of the falling water).
	vec3 face_x = dFdx(world_position);
	vec3 face_y = dFdy(world_position);
	float d = water_depth;
	if (d <= 0.0) {
		discard;
	}
	vec3 base_normal = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec2 p = world_position.xz;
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
		// The ripples and the foam drift with the current (a flow map): two copies of the pattern
		// drift half a cycle apart, and each jumps back to where it started while it is faded out,
		// so the pattern never stretches far. Shown in equal parts, the two copies would look
		// fainter than one, so the mix is scaled back up.
		float phase_a = fract(TIME / FLOW_CYCLE);
		float phase_b = fract(phase_a + 0.5);
		float weight_a = 1.0 - abs(2.0 * phase_a - 1.0);
		float weight_b = 1.0 - weight_a;
		float boost = inversesqrt(weight_a * weight_a + weight_b * weight_b);
		vec2 shift = vec2(3.7, 1.9) * smoothstep(STILL_SPEED, SHIFT_SPEED, speed);
		vec2 at_a = p - velocity * ((phase_a - 0.5) * FLOW_CYCLE);
		vec2 at_b = p - velocity * ((phase_b - 0.5) * FLOW_CYCLE) + shift;
		slope = (running_ripples(at_a, TIME) * weight_a + running_ripples(at_b, TIME) * weight_b) * boost;
		// The foam's grain only where there may be foam (white water, the shore, a fall's foot).
		grain = 0.5;
		if (rush > 0.0 || water_steepness > 0.3 || d < 0.045 || water_foot > 0.0) {
			grain += (foam_grain(at_a, TIME) * weight_a + foam_grain(at_b, TIME) * weight_b - 0.5) * boost;
		}
	}
	slope *= ripple_strength * mix(1.0, 0.5, rush);
	slope += rings(p) * ring_strength;
	vec3 n = normalize(base_normal + vec3(-slope.x, 0.0, -slope.y));
	// Water falling off a ledge: the steep face between its lip and its foot (its own slope, from
	// the triangle drawn) is a sheet of white water, streaked downwards and running down.
	float falling = 0.0;
	float streaks = 0.0;
	if (water_fall > 0.0) {
		vec3 face = normalize(cross(face_y, face_x));
		face *= face.y < 0.0 ? -1.0 : 1.0;
		falling = water_fall * (1.0 - smoothstep(0.7, 0.88, face.y));
		if (falling > 0.0) {
			vec2 outward = normalize(face.xz + vec2(1.0e-5, 0.0));
			float along = dot(p, vec2(-outward.y, outward.x));
			float down = world_position.y + TIME * FALL_SPEED;
			streaks = value_noise(vec2(along * 11.0, down * 1.3)) * 0.6 + value_noise(vec2(along * 29.0, down * 2.6 + 7.0)) * 0.4;
			n = normalize(mix(n, normalize(face + vec3(outward.x, 0.0, outward.y) * (streaks - 0.5) * 0.6), falling));
		}
	}
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);

	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fresnel = 0.02 + 0.98 * pow(1.0 - facing, 5.0);
	vec3 to_camera = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec3 bounce = reflect(-to_camera, n);
	vec3 sky = mix(sky_horizon, sky_zenith, clamp(bounce.y * 1.4, 0.0, 1.0));

	float deep = 1.0 - exp(-d / color_depth);
	vec3 body = mix(shallow_color, deep_color, deep);
	float opacity = 1.0 - exp(-d / clarity);

	// Foam where the water runs fast or pours down a slope (white water), and a broken line of it
	// along the shore. A film of a few millimetres (drops landed on dry ground) has no foam: it is
	// just wet ground.
	float churn = smoothstep(0.3, 1.1, water_steepness) * smoothstep(0.02, 0.08, d);
	float white = max(rush, churn);
	float shore = (1.0 - smoothstep(0.0, 0.045, d)) * smoothstep(0.003, 0.012, d);
	float foam = clamp(white * mix(0.55, 1.0, smoothstep(0.25, 0.7, grain)) + shore * smoothstep(0.5, 0.85, grain) * 0.45, 0.0, 1.0);
	// A fall foams where it lands, and its face is streaks of white water over clear water.
	foam = max(foam, water_foot * mix(0.35, 0.95, smoothstep(0.3, 0.75, grain)) * smoothstep(0.02, 0.08, d));
	foam = max(foam, falling * mix(0.25, 0.95, smoothstep(0.35, 0.75, streaks)));

	// Foam is lit evenly (it is bubbles, not a smooth surface).
	NORMAL = normalize(mix(NORMAL, (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz, foam * 0.6));
	ALBEDO = mix(body, foam_color, foam);
	EMISSION = sky * fresnel * reflection * (1.0 - foam);
	ALPHA = clamp(mix(opacity, 1.0, fresnel * 0.8) + foam * 0.7, 0.0, 1.0) * smoothstep(0.0, 0.012, d);
	ROUGHNESS = mix(0.05, 0.55, foam);
	SPECULAR = 0.6;
	METALLIC = 0.0;
}
