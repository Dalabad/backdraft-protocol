// Flood water (scripts/world/flood.gd): one flat sheet over the flood's area, a little above the ground.
// depth_tex holds one texel per tile (0 dry .. 1 deep), filtered linearly so the water's edge runs
// smoothly across tiles; world-space noise makes the shore ragged. Muddy blue-grey water, see-through at
// the shallow edge with a pale foam line, dark blue and mirroring the sky (sky_tint) where it is deep.
// Small waves always move it; while the source still runs (flow) rings spread out from it, and
// raindrops ring it while it rains (rain_now).
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, specular_schlick_ggx;

uniform sampler2D depth_tex : hint_default_black, filter_linear, repeat_disable;
uniform sampler2D noise_texture : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec2 origin;        // world xz of the texture's corner (the outer edge of its first texel)
uniform vec2 extent;        // world size the texture covers
uniform vec2 source_pos;    // world xz where the water comes in
uniform float flow = 0.0;   // 0..1: how hard the water still pours in

global uniform float rain_now;
global uniform vec4 sky_tint;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float n(vec2 p) {
	return texture(noise_texture, p).r;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

// Raindrop rings: the slope (xy) of the surface and how bright the crests are (z).
vec3 drops(vec2 p) {
	vec2 slope = vec2(0.0);
	float crest = 0.0;
	for (int k = 0; k < 2; k++) {
		vec2 q = p / 0.6 + float(k) * vec2(0.5, 0.31);
		vec2 id = floor(q);
		float h = hash(id + float(k) * 13.7);
		float age = fract(TIME * 0.9 + h);
		vec2 d = q - (id + 0.25 + 0.5 * vec2(h, fract(h * 17.3)));
		float x = (length(d) - age * 0.45) * 30.0;
		float wave = cos(x) * exp(-x * x * 0.08) * (1.0 - age);
		slope += normalize(d + 1e-4) * wave;
		crest += max(wave, 0.0);
	}
	return vec3(slope * 0.12, crest);
}

void fragment() {
	vec2 p = world_pos.xz;
	float depth = texture(depth_tex, (p - origin) / extent).r;
	// Ragged shore: the edge wanders with the noise and creeps slowly.
	float shore = depth + (n(p * 0.09 + TIME * 0.004) - 0.5) * 0.45 + (n(p * 0.4 + 3.7) - 0.5) * 0.15;
	float wet = smoothstep(0.12, 0.26, shore);
	if (wet <= 0.001) {
		discard;
	}
	float deep = smoothstep(0.25, 1.0, depth);
	// Surface slope: two drifting wave trains, rings from the source while it runs, and the rain.
	vec2 slope = vec2(n(p * 0.5 + vec2(TIME * 0.03, 0.0)), n(p * 0.5 + vec2(0.0, TIME * 0.025) + 5.1)) - 0.5;
	slope *= 0.45;
	vec2 to_src = p - source_pos;
	float r = length(to_src);
	float ring = sin(r * 6.0 - TIME * 5.0) * flow * exp(-r * 0.35);
	slope += normalize(to_src + 1e-4) * ring * 0.18;
	float near = smoothstep(0.09, 0.04, length(fwidth(p)));
	vec3 rp = drops(p) * rain_now * near;
	slope += rp.xy;
	// Colour: muddy blue-grey at the edge, dark blue where deep, a pale foam line at the shore.
	vec3 shallow = vec3(0.09, 0.12, 0.13);
	vec3 dark = vec3(0.015, 0.035, 0.06);
	vec3 col = mix(shallow, dark, deep);
	float foam = smoothstep(0.32, 0.2, shore) * wet;
	foam *= 0.5 + 0.5 * n(p * 1.6 + TIME * 0.05);
	col = mix(col, vec3(0.6, 0.62, 0.6), foam * 0.7);
	col += vec3(0.12) * rp.z;
	col += vec3(0.2, 0.22, 0.24) * max(ring, 0.0) * 0.25;
	ALBEDO = col;
	ROUGHNESS = mix(0.18, 0.03, deep);
	SPECULAR = 0.8;
	EMISSION = sky_tint.rgb * 0.07 * (0.3 + 0.7 * deep) * (1.0 - foam);
	vec3 wn = normalize(vec3(-slope.x, 1.0, -slope.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	ALPHA = wet * mix(0.72, 0.96, deep);
}
