// See-through clouds above the town (scripts/fx/cloud_fx.gd): the same cloud field whose
// shadows the ground and buildings show (clouds.gdshaderinc). Seen only when the camera is
// zoomed far out (zoom_fade); at play zoom only the shadows show. The middle of the view stays
// almost clear so the streets can always be read; the clouds thicken towards the screen
// edges, and an overcast sky (cloud_cover 1) closes in further and greys over.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

#include "res://shaders/clouds.gdshaderinc"

uniform vec3 fair_color : source_color = vec3(0.97, 0.97, 1.0);
uniform vec3 storm_color : source_color = vec3(0.3, 0.33, 0.4);
uniform vec3 night_color : source_color = vec3(0.16, 0.18, 0.27);
uniform vec3 tint : source_color = vec3(1.0);  // sunlight colour (warmer at dusk)
uniform float night = 0.0;                     // 0 = day, 1 = night (daylight.gd)
uniform float max_alpha = 0.85;                // thickest cloud at the screen edge
uniform float centre_alpha = 0.22;             // thickest cloud mid-screen under a full overcast
uniform float zoom_fade = 0.0;                 // 0 = play zoom (layer hidden) .. 1 = zoomed far out

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float d = cloud_density(world_pos.xz);
	// Fake relief: brighter where the cloud thins towards the light, darker on its far side.
	float behind = cloud_density(world_pos.xz - cloud_sun_shift * 0.06);
	float lit = clamp(0.78 + (d - behind) * 1.6, 0.55, 1.0);
	vec3 col = mix(fair_color * tint, storm_color, cloud_cover);
	col = mix(col, night_color, night) * lit;

	// Clear circle in the middle of the view; smaller as the overcast closes in.
	vec2 c = SCREEN_UV - 0.5;
	c.x *= VIEWPORT_SIZE.x / VIEWPORT_SIZE.y;
	float clear = mix(0.36, 0.2, cloud_cover);
	float edge = smoothstep(clear, clear + 0.38, length(c));
	float veil = centre_alpha * cloud_cover;
	ALBEDO = col;
	ALPHA = d * mix(veil, max_alpha, edge) * zoom_fade;
}
