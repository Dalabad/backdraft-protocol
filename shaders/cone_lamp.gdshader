shader_type spatial;
// Lens of a traffic cone's warning lamp (scripts/fx/cone_lamp.gd). By day it is unlit amber plastic.
// The lamp script sets `on` (0..1) while it flashes in the dark: the lens then shines far above 1, so
// the glow blooms it.
render_mode unshaded, shadows_disabled;

uniform float dark = 0.0;           // 0 day .. 1 dark, set by daylight.gd
uniform vec3 off_color : source_color = vec3(0.6, 0.42, 0.08);
uniform vec3 on_color : source_color = vec3(1.0, 0.78, 0.2);
uniform float glow = 12.0;          // brightness of a lit flash (above 1 blooms)
instance uniform float on = 0.0;

void fragment() {
	vec3 unlit = off_color * (1.0 - 0.75 * dark);  // unshaded: dim the unlit lens by hand in the dark
	ALBEDO = mix(unlit, on_color * glow, on);
}
