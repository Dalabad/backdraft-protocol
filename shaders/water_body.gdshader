// Open water: ponds and lakes (water_point.gd). Clear blue-green at the shore, deep blue in the middle,
// wind waves that catch the light, the sky mirrored more at a glancing view, a pale band where it laps
// at the shore, and raindrop rings while it rains (rain_now). Opaque: it covers what lies under it.
// Shore distance per mesh (instance uniforms): a round pond (disc = 1, the mesh's local xz radius
// `radius`), or a lake tile's box (half_size) with a shore on the sides flagged in `shore` (+X, -X, +Z,
// -Z); lake tiles side by side join seamlessly (world-space waves, no shore between them). A lake
// tile draws its own sandy bank (`bank` wide) along its shore sides. Where two shore sides meet the
// water's corner is rounded (corner_r) and the bank's outer edge with it, the grass showing where
// the tile's corner is cut off. A corner flagged in `inner` (+X+Z, -X+Z, +X-Z, -X-Z: land only
// across the corner) gets a round tip of bank, so the banks of its neighbours join smoothly, and
// the bank reaches round it into the land across the corner (the mesh is bigger by inner_fillet
// on every side; outside its own tile only those fillets are drawn).
shader_type spatial;
render_mode blend_mix, cull_back, specular_schlick_ggx;

#include "res://shaders/water.gdshaderinc"

uniform sampler2D noise_texture : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec3 shallow_col : source_color = vec3(0.2, 0.46, 0.5);
uniform vec3 deep_col : source_color = vec3(0.04, 0.17, 0.32);
uniform float shore_width = 0.45;  // metres from the shore to full depth
uniform vec3 sand_col : source_color = vec3(0.78, 0.7, 0.52);
uniform float corner_r = 0.9;      // radius of a lake's outer corner (metres)
uniform float inner_fillet = 0.5;  // radius the bank rounds an inner corner's land with (metres)

instance uniform float disc = 0.0;
instance uniform float radius = 1.0;
instance uniform vec2 half_size = vec2(1.0);
instance uniform vec4 shore = vec4(0.0);
instance uniform float bank = 0.0;
instance uniform vec4 inner = vec4(0.0);

global uniform float rain_now;
global uniform vec4 sky_tint;

varying vec3 world_pos;
varying vec3 local_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	local_pos = VERTEX;
}

// Metres (in mesh units) from this point to the nearest shore; below zero on a lake's bank.
float shore_dist() {
	if (disc > 0.5) {
		return max(radius - length(local_pos.xz), 0.0);
	}
	vec4 e = vec4(half_size.x - local_pos.x, half_size.x + local_pos.x, half_size.y - local_pos.z, half_size.y + local_pos.z) - bank;
	float d = 1e3;
	for (int k = 0; k < 4; k++) {
		if (shore[k] > 0.5) d = min(d, e[k]);
	}
	for (int k = 0; k < 4; k++) {
		int kx = k % 2;      // the corner's X side: 0 = +X, 1 = -X
		int kz = 2 + k / 2;  // its Z side: 2 = +Z, 3 = -Z
		if (shore[kx] > 0.5 && shore[kz] > 0.5) {
			vec2 v = vec2(corner_r) - vec2(e[kx], e[kz]);
			if (v.x > 0.0 && v.y > 0.0) d = min(d, corner_r - length(v));
		}
		if (inner[k] > 0.5) {
			vec2 at = vec2(kx == 0 ? half_size.x : -half_size.x, kz == 2 ? half_size.y : -half_size.y);
			d = min(d, length(local_pos.xz - at) - bank);
		}
	}
	return d;
}

// A lake tile's own shape: below zero outside its rounded outer corners (and off the tile, but
// in a fillet round an inner corner's land, where it returns 0).
float bank_shape() {
	vec2 l = local_pos.xz;
	vec2 off = abs(l) - half_size;
	// No seam to the next lake tile: with anti-aliasing a pixel on the tile's edge is shaded for its middle,
	// which may lie up to half a pixel past the edge. Dropping it would let the ground show through.
	vec2 joins = vec2(1.0 - (l.x > 0.0 ? shore.x : shore.y), 1.0 - (l.y > 0.0 ? shore.z : shore.w));
	vec2 slack = max(joins * 0.5 * fwidth(l), vec2(0.01));
	if (off.x > slack.x || off.y > slack.y) {
		for (int k = 0; k < 4; k++) {
			if (inner[k] > 0.5) {
				vec2 dir = vec2(k % 2 == 0 ? 1.0 : -1.0, k < 2 ? 1.0 : -1.0);
				vec2 u = (l - dir * half_size) * dir;  // + into the land across the corner
				if (u.x > 0.0 && u.y > 0.0 && u.x < inner_fillet && u.y < inner_fillet
						&& length(vec2(inner_fillet) - u) > inner_fillet) {
					return 0.0;
				}
			}
		}
		return -1.0;
	}
	vec4 e = vec4(half_size.x - l.x, half_size.x + l.x, half_size.y - l.y, half_size.y + l.y);
	float r = corner_r + bank;
	for (int k = 0; k < 4; k++) {
		int kx = k % 2;
		int kz = 2 + k / 2;
		if (shore[kx] > 0.5 && shore[kz] > 0.5) {
			vec2 v = vec2(r) - vec2(e[kx], e[kz]);
			if (v.x > 0.0 && v.y > 0.0 && length(v) > r) return -1.0;
		}
	}
	return 1.0;
}

void fragment() {
	vec2 p = world_pos.xz;
	float sd = shore_dist();
	// Taken before a fillet sets sd below: pixels are shaded in 2 x 2 blocks, and one just across the tile's
	// edge (only there for the derivatives) would make the step huge and mix sand into the water at the seam.
	float edge = max(fwidth(sd), 1e-4);
	if (disc < 0.5) {
		float shape = bank_shape();
		if (shape < 0.0) {
			discard;  // the grass under the lake tile shows
		}
		if (shape < 0.5) {
			sd = -1.0;  // dry bank round an inner corner's land
		}
	}
	float wet = smoothstep(-edge, edge, sd);  // 0 on the bank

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
	// The bank: sand, darker where the water wets it.
	vec3 sand = sand_col * (0.9 + 0.15 * texture(noise_texture, p * 1.7).r) * mix(1.0, 0.72, smoothstep(-0.08, 0.0, sd));
	ALBEDO = mix(sand, col, wet);
	ROUGHNESS = mix(0.95, mix(0.12, 0.03, deep), wet);
	SPECULAR = mix(0.3, 0.7, wet);
	NORMAL = normalize(mix(VIEW_MATRIX[1].xyz, NORMAL, wet));
	EMISSION = sky_tint.rgb * (0.06 + 0.6 * fres) * (1.0 - lap) * wet;
}
