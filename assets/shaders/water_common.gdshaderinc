// What the water lying on the terrain (water.gdshader) and the water held in a rock
// (held_water.gdshader) share: the small ripples moving over the surface, the grain of the foam,
// and the rings spreading from where things land in the water.

// How fast the rings spread (m/s), and how long they last (s; WaterSurface.RING_LIFE).
const float RING_SPEED = 0.9;
const float RING_LIFE = 1.6;
// Wavelength of the rings (m) as they start, and how much it grows each second.
const float RING_WAVELENGTH = 0.16;
const float RING_STRETCH = 0.12;
// Slope (rise per metre) of the rings of a full-strength landing as they start.
const float RING_SLOPE = 0.35;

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

// Slope at p of the rings spreading from one landing: at impact.xy, at time impact.z on `clock`
// (s), as strong as impact.w (0..1; 0: none), `radius` m wide. It sends out a few crests behind a
// leading one; they spread, grow longer and fade.
vec2 ring_slope(vec2 p, vec4 impact, float radius, float clock) {
	float age = clock - impact.z;
	if (impact.w <= 0.0 || age < 0.0 || age > RING_LIFE) {
		return vec2(0.0);
	}
	vec2 to = p - impact.xy;
	float r = length(to);
	// How far outside the leading crest p is: the crests trail behind it, in a band that widens
	// as they spread.
	float front = r - radius - RING_SPEED * age;
	float width = 0.1 + 0.3 * age;
	float x = front / width + 1.0;
	if (abs(x) > 3.0) {
		return vec2(0.0);
	}
	float k = 6.2831853 / (RING_WAVELENGTH + RING_STRETCH * age);
	float fade = 1.0 - age / RING_LIFE;
	// The crests' height is sin(k * front) times the band; their slope along the radius (the band's
	// own slope is small next to the crests').
	float along = impact.w * fade * fade * exp(-x * x) * cos(k * front) * RING_SLOPE;
	return to / max(r, 0.001) * along;
}
