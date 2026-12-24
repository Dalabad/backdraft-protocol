// Building tiles assembled from the Blender kit (scripts/building_kit.gd).
// The part id of each vertex is in UV2.x (see building_kit.gd PARTS):
//   0 wall  1 trim  2 glass  3 door  4 roof  5 metal  6 rubble  7 plinth  8 tiles (house roof)
//   9 boards (wood in the wall colour)  10 beam  11 hay  12 shutter  13 flowers  14 dark tiles (barn roof)
// Per-tile instance uniforms (set_instance_shader_parameter):
//   base_color   wall colour of the building
//   char_amount  0..1 burnt (walls blacken, windows go dark)
//   heat         0..1 fire inside (windows glow orange and flicker)
//   oil          0..1 burning oil on the roof: an irregular glossy black pool
shader_type spatial;

uniform float floor_height = 0.9;
uniform float tile_size = 2.0;
uniform vec3 trim_color : source_color = vec3(0.92, 0.9, 0.85);
uniform vec3 glass_dark : source_color = vec3(0.1, 0.13, 0.18);
uniform vec3 glass_lit : source_color = vec3(1.0, 0.86, 0.58);
uniform vec3 door_color : source_color = vec3(0.3, 0.18, 0.1);
uniform vec3 roof_color : source_color = vec3(0.32, 0.31, 0.3);
uniform vec3 roof_tiles_a : source_color = vec3(0.62, 0.27, 0.18);
uniform vec3 roof_tiles_b : source_color = vec3(0.42, 0.3, 0.24);
uniform vec3 roof_tiles_c : source_color = vec3(0.3, 0.32, 0.36);
uniform vec3 beam_color : source_color = vec3(0.24, 0.15, 0.09);
uniform vec3 hay_color : source_color = vec3(0.86, 0.7, 0.28);
uniform vec3 shutter_color : source_color = vec3(0.16, 0.38, 0.22);
uniform vec3 metal_color : source_color = vec3(0.55, 0.57, 0.6);
uniform vec3 rubble_color : source_color = vec3(0.12, 0.1, 0.09);
uniform vec3 fire_glow : source_color = vec3(1.0, 0.42, 0.08);
uniform vec3 charred : source_color = vec3(0.07, 0.06, 0.055);
// 0 = day, 1 = night (set by world/daylight.gd): more windows lit, and brighter.
uniform float night = 0.0;

instance uniform vec3 base_color : source_color = vec3(0.7, 0.66, 0.58);
instance uniform float char_amount = 0.0;
instance uniform float heat = 0.0;
instance uniform float oil = 0.0;
instance uniform float power = 1.0;  // 0 = power cut by a nearby electrical fire: windows dark

varying vec3 world_pos;
varying flat int part;
varying vec3 face;  // world normal

// Cloud shadows drifting over the town (scripts/fx/cloud_fx.gd moves them).
#include "res://shaders/clouds.gdshaderinc"
// Rain (globals set by scripts/fx/cloud_fx.gd): ground_wet 0..1 darkens the roofs and makes them glossy,
// rain_now 0..1: drops splash on them while it falls.
#include "res://shaders/water.gdshaderinc"
global uniform float rain_now;
global uniform float ground_wet;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	part = int(UV2.x + 0.5);
	face = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	vec3 col;
	vec3 emit = vec3(0.0);
	float rough = 0.85;
	float metal = 0.0;
	float level = floor(world_pos.y / floor_height);
	float fv = fract(world_pos.y / floor_height);

	if (part == 2) {
		// Glass: each window lit or dark at random; fire inside makes it glow and flicker.
		vec2 cell = floor(world_pos.xz);
		float lit = step(mix(0.6, 0.35, night), hash(cell * 3.1 + vec2(level * 7.0, level))) * power;
		float flick = 0.65 + 0.35 * sin(TIME * 9.0 + hash(cell) * 30.0);
		col = mix(glass_dark, glass_lit * 0.8, lit);
		emit = glass_lit * lit * mix(0.5, 2.2, night);
		// A few lit windows at night: a TV flickering blue-white.
		float tvh = hash(cell * 1.7 + vec2(level * 3.0, 9.0));
		float tv = step(0.9, tvh) * lit * night;
		float tvf = 0.45 + 0.55 * abs(sin(TIME * 7.0 + tvh * 40.0) * sin(TIME * 2.3 + tvh * 17.0));
		emit = mix(emit, vec3(0.55, 0.7, 1.0) * 1.6 * tvf, tv);
		col = mix(col, vec3(0.5, 0.62, 0.9), tv);
		col = mix(col, fire_glow, heat);
		emit = mix(emit, fire_glow * 3.0 * flick, heat);
		rough = 0.15;
	} else if (part == 1) {
		col = trim_color;
	} else if (part == 3) {
		col = door_color;
	} else if (part == 4) {
		col = roof_color;
	} else if (part == 5) {
		col = metal_color;
		rough = 0.45;
		metal = 0.5;
	} else if (part == 6) {
		col = rubble_color;
	} else if (part == 7) {
		col = base_color * 0.62;
	} else if (part == 9) {
		// Upright boards, each its own shade, with a dark gap between them.
		float along = (abs(face.x) > 0.5 ? world_pos.z : world_pos.x) * 5.0;
		col = base_color * (0.86 + 0.2 * hash(vec2(floor(along), 3.0)));
		col *= 1.0 - 0.45 * smoothstep(0.42, 0.48, abs(fract(along) - 0.5));
		col *= 1.0 - 0.35 * heat * smoothstep(0.75, 1.0, fv);
		rough = 0.95;
	} else if (part == 10) {
		col = beam_color;
	} else if (part == 11) {
		col = hay_color * (0.8 + 0.35 * vnoise(world_pos.xy * vec2(14.0, 40.0) + world_pos.z * 14.0));
		rough = 1.0;
	} else if (part == 12) {
		col = shutter_color;
	} else if (part == 13) {
		float bloom = vnoise(world_pos.xz * 22.0 + world_pos.y * 9.0);
		col = bloom > 0.5 ? vec3(0.62, 0.03, 0.06) : vec3(0.07, 0.2, 0.05);
	} else if (part == 14) {
		col = roof_tiles_c * 0.8;
		col *= 0.88 + 0.12 * step(0.5, fract(world_pos.y * 9.0));
		rough = 0.8;
	} else if (part == 8) {
		// Pitched house roof: terracotta, brown or slate, picked per house from its wall colour.
		float pick = hash(base_color.rg * 17.0);
		col = pick < 0.45 ? roof_tiles_a : (pick < 0.75 ? roof_tiles_b : roof_tiles_c);
		// Courses of tiles down the slope.
		col *= 0.88 + 0.12 * step(0.5, fract(world_pos.y * 9.0));
		rough = 0.75;
	} else {
		col = base_color;
		// Light soot streaks above the windows while burning.
		col *= 1.0 - 0.35 * heat * smoothstep(0.75, 1.0, fv);
	}
	// Burnt: blacken and kill the window light (unless still burning).
	float burnt = smoothstep(0.1, 0.8, char_amount);
	col = mix(col, charred, burnt);
	emit *= 1.0 - burnt * (1.0 - heat);
	// Burning oil on the roof (flat or pitched): a lobed pool, shape from world-space noise.
	if (oil > 0.0 && (part == 4 || part == 8 || part == 14)) {
		vec2 c = (floor(world_pos.xz / tile_size) + 0.5) * tile_size;
		vec2 d = (world_pos.xz - c) / (tile_size * 0.5);
		float lobes = vnoise(world_pos.xz * 0.9 + 7.3) * 0.7 + vnoise(world_pos.xz * 2.8 + 2.1) * 0.3;
		float edge = mix(0.3, 1.05, lobes);
		float pool = smoothstep(edge, edge - 0.06, length(d)) * oil;
		float flick = 0.7 + 0.3 * sin(TIME * 8.0 + lobes * 25.0);
		col = mix(col, vec3(0.012, 0.011, 0.012), pool * 0.96);
		rough = mix(rough, 0.06, pool);
		metal = max(metal, 0.35 * pool);
		emit += fire_glow * pool * heat * 0.5 * flick;
	}
	if (ground_wet > 0.001 && face.y > 0.4 && (part == 4 || part == 5 || part == 8 || part == 14)) {
		col *= mix(1.0, 0.78, ground_wet);
		rough = mix(rough, 0.4, ground_wet);
		float near = water_detail(world_pos.xz) * rain_now;
		if (near > 0.0) {
			col += vec3(0.3, 0.33, 0.38) * water_splashes(world_pos.xz) * near;
		}
	}
	ALBEDO = (col) * cloud_shade(world_pos.xz);
	ROUGHNESS = rough;
	METALLIC = metal;
	EMISSION = emit;
}
