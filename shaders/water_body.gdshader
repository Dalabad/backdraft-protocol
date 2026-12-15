// Open water: ponds and lakes (water_point.gd). Clear blue-green at the shore, deep blue in the middle,
// wind waves that catch the light, the sky mirrored more at a glancing view, a pale band where it laps
// at the shore, and raindrop rings while it rains (rain_now). Opaque: it covers what lies under it.
// Shore distance per mesh (instance uniforms): a round pond (disc = 1, the mesh's local xz radius
// `radius`), or a lake tile's box (half_size) with a shore on the sides flagged in `shore` (+X, -X, +Z,
// -Z); lake tiles side by side join seamlessly (world-space waves, no shore between them).
shader_type spatial;
render_mode blend_mix, cull_back, specular_schlick_ggx;

#include "res://shaders/water.gdshaderinc"

uniform sampler2D noise_texture : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec3 shallow_col : source_color = vec3(0.2, 0.46, 0.5);
uniform vec3 deep_col : source_color = vec3(0.04, 0.17, 0.32);
uniform float shore_width = 0.45;  // metres from the shore to full depth

instance uniform float disc = 0.0;
instance uniform float radius = 1.0;
instance uniform vec2 half_size = vec2(1.0);
instance uniform vec4 shore = vec4(0.0);

global uniform float rain_now;
global uniform vec4 sky_tint;

varying vec3 world_pos;
varying vec3 local_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	local_pos = VERTEX;
}

// Metres (in mesh units) from this point to the nearest shore.
float shore_dist() {
	if (disc > 0.5) {
		return max(radius - length(local_pos.xz), 0.0);
	}
	vec4 e = vec4(half_size.x - local_pos.x, half_size.x + local_pos.x, half_size.y - local_pos.z, half_size.y + local_pos.z);
	float d = 1e3;
	for (int k = 0; k < 4; k++) {
		if (shore[k] > 0.5) d = min(d, e[k]);
	}
	return d;
}

void fragment() {
	vec2 p = world_pos.xz;
	float sd = shore_dist();
	float wander = (texture(noise_texture, p * 0.6 + 1.3).r - 0.5) * 0.12;
	float deep = smoothstep(0.0, shore_width, sd + wander);
	vec2 slope = water_waves(noise_texture, p, 0.3);
	vec3 rp = water_drops(p) * rain_now * water_detail(p);
	slope += rp.xy;
	NORMAL = water_normal(slope, VIEW_MATRIX);
	float fres = water_fresnel(NORMAL, VIEW);
	vec3 col = mix(shallow_col, deep_col, deep);
	// Lapping at the shore: a pale band that comes and goes.
	float lap = smoothstep(0.1, 0.0, sd + wander * 0.5 - 0.03 * sin(TIME * 1.3 + p.x * 2.0 + p.y));
	col = mix(col, vec3(0.7, 0.78, 0.8), lap * 0.55);
	col += vec3(0.1) * rp.z;
	ALBEDO = col;
	ROUGHNESS = mix(0.12, 0.03, deep);
	SPECULAR = 0.7;
	EMISSION = sky_tint.rgb * (0.06 + 0.6 * fres) * (1.0 - lap);
}
