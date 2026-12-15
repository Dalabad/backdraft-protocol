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

#include "res://shaders/water.gdshaderinc"

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float n(vec2 p) {
	return texture(noise_texture, p).r;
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
	vec2 slope = water_waves(noise_texture, p, 0.45);
	vec2 to_src = p - source_pos;
	float r = length(to_src);
	float ring = sin(r * 6.0 - TIME * 5.0) * flow * exp(-r * 0.35);
	slope += normalize(to_src + 1e-4) * ring * 0.18;
	vec3 rp = water_drops(p) * rain_now * water_detail(p);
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
	NORMAL = water_normal(slope, VIEW_MATRIX);
	float fres = water_fresnel(NORMAL, VIEW);
	EMISSION = sky_tint.rgb * (0.05 + 0.5 * fres) * (0.3 + 0.7 * deep) * (1.0 - foam);
	ALPHA = wet * mix(0.72, 0.96, deep);
}
