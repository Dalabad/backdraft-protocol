// A thin sheet of water on the ground (the hydrant fountain's puddle, station_deco.gd): see-through,
// fading out towards its rim (a round mesh, local xz radius `radius`), with wind waves and raindrop
// rings, mirroring the sky.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, specular_schlick_ggx;

#include "res://shaders/water.gdshaderinc"

uniform sampler2D noise_texture : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec3 water_col : source_color = vec3(0.2, 0.38, 0.55);
uniform float radius = 1.0;
uniform float opacity = 0.95;

global uniform float rain_now;
global uniform vec4 sky_tint;

varying vec3 world_pos;
varying vec3 local_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	local_pos = VERTEX;
}

void fragment() {
	vec2 p = world_pos.xz;
	float r = length(local_pos.xz) / radius + (texture(noise_texture, p * 0.9 + 4.1).r - 0.5) * 0.35;
	float wet = smoothstep(1.0, 0.6, r);
	if (wet <= 0.001) {
		discard;
	}
	vec2 slope = water_waves(noise_texture, p, 0.2);
	vec3 rp = water_drops(p) * rain_now * water_detail(p);
	NORMAL = water_normal(slope + rp.xy, VIEW_MATRIX);
	float fres = water_fresnel(NORMAL, VIEW);
	ALBEDO = water_col + vec3(0.1) * rp.z;
	ROUGHNESS = 0.08;
	SPECULAR = 0.5;
	EMISSION = sky_tint.rgb * (0.03 + 0.4 * fres) * wet;
	ALPHA = wet * opacity;
}
