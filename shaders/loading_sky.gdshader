// Evening sky of the loading screen: one colour at the horizon, where the ground's fog ends in the
// same one, into a darker one above.
shader_type sky;

uniform vec3 top : source_color;
uniform vec3 horizon : source_color;

void sky() {
	COLOR = mix(horizon, top, smoothstep(0.0, 0.3, EYEDIR.y));
}
