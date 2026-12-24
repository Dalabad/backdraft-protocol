// Shared water surface: small wind waves, raindrop rings and the colour of water, for every water in town
// (flood_water.gdshader, water_body.gdshader, water_patch.gdshader, the rain puddles in ground.gdshader),
// and the splashes on the roofs (building.gdshader).
// Slopes are the surface's tilt along world x and z; turn them into a normal with water_normal.

float water_hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

// Small wind waves at world point p (m): two noise layers drifting different ways. `noise` is a tileable
// noise texture; strength ~0.3 for open water, less for puddles.
vec2 water_waves(sampler2D noise, vec2 p, float strength) {
	vec2 a = vec2(texture(noise, p * 0.5 + vec2(TIME * 0.03, 0.0)).r, texture(noise, p * 0.5 + vec2(0.0, TIME * 0.025) + 5.1).r);
	vec2 b = vec2(texture(noise, p * 1.3 - vec2(TIME * 0.05, TIME * 0.02) + 2.7).r, texture(noise, p * 1.3 + vec2(TIME * 0.04, -TIME * 0.03) + 8.3).r);
	return ((a - 0.5) * 0.65 + (b - 0.5) * 0.35) * strength;
}

// Raindrop rings at p (m): a drop lands in each 0.6 m cell now and then, its ring grows and fades.
// xy: the slope of the surface; z: how bright the ring crests are.
vec3 water_drops(vec2 p) {
	vec2 slope = vec2(0.0);
	float crest = 0.0;
	for (int k = 0; k < 2; k++) {  // two layers of drops, offset, so the rings overlap
		vec2 q = p / 0.6 + float(k) * vec2(0.5, 0.31);
		vec2 id = floor(q);
		float h = water_hash(id + float(k) * 13.7);
		float age = fract(TIME * 0.9 + h);
		vec2 d = q - (id + 0.25 + 0.5 * vec2(h, fract(h * 17.3)));
		float x = (length(d) - age * 0.45) * 30.0;
		float wave = cos(x) * exp(-x * x * 0.08) * (1.0 - age);
		slope += normalize(d + 1e-4) * wave;
		crest += max(wave, 0.0);
	}
	return vec3(slope * 0.12, crest);
}

// Small splashes on a hard wet surface (roofs) at p (m), 0..1: a drop lands in each 0.8 m cell now and then and
// leaves a ring that grows and fades within a third of a second.
float water_splashes(vec2 p) {
	vec2 q = p / 0.8;
	vec2 id = floor(q);
	float h = water_hash(id);
	float cycle = TIME * 1.1 + h * 7.0;
	float age = fract(cycle) * 3.0;
	float spot = water_hash(id + mod(floor(cycle), 61.0));  // elsewhere in the cell each time
	float d = length(q - id - 0.25 - 0.5 * vec2(spot, fract(spot * 17.3)));
	return smoothstep(0.06, 0.02, abs(d - 0.04 - age * 0.16)) * max(1.0 - age, 0.0);
}

// How much the drops show at this pixel: none when zoomed so far out that a pixel covers a whole ring.
float water_detail(vec2 p) {
	return smoothstep(0.09, 0.04, length(fwidth(p)));
}

// The view-space normal for a world slope (call in fragment()).
vec3 water_normal(vec2 slope, mat4 view) {
	return normalize((view * vec4(normalize(vec3(-slope.x, 1.0, -slope.y)), 0.0)).xyz);
}

// Fresnel: how much of the sky a surface with view-space normal n mirrors toward the eye (view: VIEW).
float water_fresnel(vec3 n, vec3 view) {
	return 0.04 + 0.96 * pow(1.0 - clamp(dot(n, view), 0.0, 1.0), 5.0);
}
