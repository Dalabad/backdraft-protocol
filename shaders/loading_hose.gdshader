// The hose of the loading screen: drawn from its start (UV.x = 0) as far as it is laid.
shader_type spatial;

uniform vec3 colour : source_color;
uniform float laid = 0.0;

void fragment() {
	if (UV.x > laid) {
		discard;
	}
	// A darker ring every so often, like the weave of a real hose.
	ALBEDO = colour * mix(0.72, 1.0, step(0.3, fract(UV.x * 60.0)));
	EMISSION = ALBEDO * 0.25;
	ROUGHNESS = 0.7;
}
