shader_type spatial;
// Warning lamp on a traffic cone (site_tasks.gd). By day the lens is unlit amber plastic. When it is
// dark (daylight.gd `dark`: night, or an overcast storm sky) it flashes yellow, bright enough to bloom.
// Each lamp's `phase` (share of a period) staggers the flashes so a row of cones runs in sequence.
render_mode unshaded, shadows_disabled;

uniform float dark = 0.0;           // 0 day .. 1 dark, set by daylight.gd
uniform vec3 off_color : source_color = vec3(0.6, 0.42, 0.08);
uniform vec3 on_color : source_color = vec3(1.0, 0.78, 0.15);
uniform float glow = 5.0;           // brightness of a lit flash (above 1 blooms)
uniform float period = 1.1;         // seconds per flash cycle
uniform float lit = 0.3;            // share of the cycle a lamp is on
instance uniform float phase = 0.0;

void fragment() {
	float on_now = step(fract(TIME / period - phase), lit);
	float lamps = smoothstep(0.3, 0.7, dark);
	vec3 unlit = off_color * (1.0 - 0.75 * dark);  // unshaded: dim the unlit lens by hand in the dark
	ALBEDO = mix(unlit, on_color * glow, on_now * lamps);
}
