shader_type spatial;
// Ultra low quality fire: one cone per burning tile (fire_fx.gd), moved here on the GPU
// so it reads as a flame: it sways, its height pulses, tongues run round its side and
// it flickers. Each fire type has its own material: colours from base to tip, pace, and
// (electrical) jumpy stepped motion with white flashes. Phase comes from the cone's
// world position, so neighbouring fires never move in step.
render_mode unshaded, cull_disabled, shadows_disabled;

uniform vec3 base_color : source_color = vec3(1.0, 0.85, 0.25);
uniform vec3 tip_color : source_color = vec3(1.0, 0.3, 0.05);
uniform float speed = 1.0;
uniform float tongues = 3.0;   // bulges round the side
uniform float lump = 0.35;     // how far they bulge (share of the radius)
uniform float pulse = 0.22;    // height change (share of the height)
uniform float jitter = 0.0;    // 1: electrical, moves in sudden jumps and flashes

varying float v_t;
varying float v_seed;

float hash(float n) {
	return fract(sin(n) * 43758.5453);
}

void vertex() {
	vec3 wp = NODE_POSITION_WORLD;
	float seed = hash(wp.x * 12.9898 + wp.z * 78.233);
	v_seed = seed;
	float t = VERTEX.y + 0.5;  // 0 at the base, 1 at the tip
	v_t = t;
	float tm = TIME * speed + seed * 20.0;
	float step_t = floor(TIME * 12.0 + seed * 7.0);
	float tj = mix(tm, step_t * 1.3, jitter);
	float ang = atan(VERTEX.z, VERTEX.x);
	float side = 1.0 + lump * sin(ang * tongues + tj * 4.0) * sin(t * 3.14159);
	VERTEX.xz *= side;
	vec2 sway = vec2(sin(tj * 2.3), cos(tj * 1.7)) * 0.22 * t * t;
	VERTEX.xz += sway;
	float p = sin(tm * 3.1) * 0.7 + sin(tm * 7.3 + 1.0) * 0.3;
	p = mix(p, hash(step_t) * 2.0 - 1.0, jitter);
	VERTEX.y = -0.5 + t * (1.0 + pulse * p);
}

void fragment() {
	vec3 c = mix(base_color, tip_color, smoothstep(0.05, 0.95, v_t));
	float flick = 0.82 + 0.18 * sin(TIME * speed * 11.0 + v_seed * 30.0);
	float flash = step(0.8, hash(floor(TIME * 12.0 + v_seed * 7.0) + 3.0)) * jitter;
	ALBEDO = mix(c * flick, vec3(1.0), flash * 0.75);
}
