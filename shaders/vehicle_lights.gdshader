// The red lights of a vehicle (kit part "light"): the tail lights brighten while it brakes. Faces the
// kit marks as reversing lights (UV2.y = 3, Builder.mark_motion) are white and lit only while it reverses.
shader_type spatial;

uniform vec3 colour : source_color = vec3(1.0, 0.15, 0.1);

// Set per vehicle by scripts/fx/vehicle_motion.gd; indices follow those of vehicle.gdshaderinc.
instance uniform float brake : instance_index(3) = 0.0;
instance uniform float reverse : instance_index(4) = 0.0;

const float TAIL = 1.0;
const float BRAKE = 6.0;
const float REVERSE = 4.0;

varying float rear;
varying float reversing;

void vertex() {
	rear = step(0.0, VERTEX.z);  // warning lamps at the front do not brake
	reversing = step(2.5, UV2.y);
}

void fragment() {
	vec3 red = colour * (mix(2.0, TAIL, rear) + BRAKE * brake * rear);
	ALBEDO = mix(colour, vec3(0.75), reversing);
	EMISSION = mix(red, vec3(1.0, 0.97, 0.9) * REVERSE * reverse, reversing);
	ROUGHNESS = 0.4;
}
