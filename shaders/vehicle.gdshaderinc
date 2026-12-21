// Surface look of the vehicle kit parts (scripts/world/unit_kit.gd sets one material per part).
// Works in object space: the kit has no UVs, and vehicles move, so a world-space pattern would
// slide across the body. Model units: 1 u = 1.67 m, origin on the ground.
//   kind 0 paint: clearcoat, a faint orange-peel ripple, road grime rising from the sills,
//               `fluor` lifts fluorescent livery colours so they stay bright in shade
//   kind 1 metal: brushed streaks along the vehicle and a sky / ground reflection gradient
//   kind 2 glass: dark tint with a sky reflection and a soft band that grows at grazing angles
//   kind 3 tyre:  tread blocks on the running face, matt sidewalls
//   kind 4 retro-reflective tape (hi-vis): fine glitter that lights up facing the camera
//   kind 5 plastic / rubber trim: matt, slightly mottled
// Included by vehicle.gdshader and, with WHEELS defined, by vehicle_wheels.gdshader for the parts
// wheels are made of: there the wheels roll, steer and stay on the road while the body leans.
uniform int kind = 0;
uniform vec3 colour : source_color = vec3(0.8, 0.1, 0.1);
uniform float roughness = 0.4;
uniform float dirt = 0.35;
uniform float fluor = 0.0;

const vec3 SKY = vec3(0.62, 0.72, 0.86);
const vec3 HORIZON = vec3(0.86, 0.88, 0.9);
const vec3 GROUND = vec3(0.24, 0.24, 0.26);
const vec3 GRIME = vec3(0.32, 0.29, 0.25);

varying vec3 opos;
varying vec3 onrm;

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float noise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x),
			mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x),
			mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

// What a mirror-like surface would show in world direction r: sky above, ground below.
vec3 environment(vec3 r) {
	vec3 up = mix(HORIZON, SKY, smoothstep(0.0, 0.6, r.y));
	return mix(GROUND, up, smoothstep(-0.12, 0.05, r.y));
}

#ifdef WHEELS
// Set per vehicle by scripts/fx/vehicle_motion.gd. The kit marks each wheel's vertices
// (Builder.mark_motion): UV = the wheel centre's z and y, UV2 = its x and 1 (rolls) or 2 (also steers).
instance uniform vec3 lean : instance_index(0) = vec3(0.0);            // the model's pitch, roll and lift
instance uniform float wheel_travel : instance_index(1) = 0.0;         // distance driven (u)
instance uniform float wheel_steer : instance_index(2) = 0.0;          // front wheels, radians, left positive

mat3 turn_x(float a) {
	float c = cos(a), s = sin(a);
	return mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, c, s), vec3(0.0, -s, c));
}

mat3 turn_y(float a) {
	float c = cos(a), s = sin(a);
	return mat3(vec3(c, 0.0, -s), vec3(0.0, 1.0, 0.0), vec3(s, 0.0, c));
}

mat3 turn_z(float a) {
	float c = cos(a), s = sin(a);
	return mat3(vec3(c, s, 0.0), vec3(-s, c, 0.0), vec3(0.0, 0.0, 1.0));
}
#endif

void vertex() {
	opos = VERTEX;
	onrm = NORMAL;
#ifdef WHEELS
	if (UV2.y > 0.5) {
		vec3 hub = vec3(UV2.x, UV.y, UV.x);
		mat3 turn = turn_x(-wheel_travel / max(hub.y, 0.01));  // the hub is one radius above the road
		if (UV2.y > 1.5) {
			turn = turn_y(wheel_steer) * turn;
		}
		mat3 upright = turn_z(-lean.y) * turn_x(-lean.x);  // undoes the model's lean
		VERTEX = upright * (hub + turn * (VERTEX - hub) - vec3(0.0, lean.z, 0.0));
		NORMAL = upright * turn * NORMAL;
	}
#endif
}

void fragment() {
	vec3 world_n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 world_v = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec3 refl = reflect(-world_v, world_n);
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fres = pow(1.0 - facing, 4.0);
	vec3 an = abs(onrm);
	vec3 c = colour;
	float rough = roughness;

	if (kind == 0) {
		float side = 1.0 - smoothstep(0.5, 0.8, an.y);  // side faces: grime and sky tint
		float g = (1.0 - smoothstep(0.12, 0.42, opos.y)) * side;
		g *= 0.55 + 0.45 * noise(opos * vec3(9.0, 22.0, 9.0));
		c = mix(c, c * GRIME * 1.6, clamp(g * dirt, 0.0, 1.0));
		c *= 0.985 + 0.03 * noise(opos * 140.0);
		c = mix(c, environment(refl) * c * 1.4, fres * 0.3 * side);  // sky tint on the sides only
		CLEARCOAT = 0.45 * (1.0 - g * dirt);
		CLEARCOAT_ROUGHNESS = 0.2;
		rough = mix(rough, 0.8, g * dirt);
		EMISSION = colour * fluor * (0.35 + 0.65 * facing);
	} else if (kind == 1) {
		float along = an.z > 0.6 ? opos.x : opos.z;  // streaks run along the face
		float streak = noise(vec3(along * 3.0, opos.y * 260.0, (an.z > 0.6 ? opos.z : opos.x) * 260.0));
		vec3 env = environment(refl);
		c = mix(c * (0.9 + 0.2 * streak), env * c * 1.25, 0.45);
		rough = clamp(rough + (streak - 0.5) * 0.18, 0.05, 1.0);
		METALLIC = 0.75;
	} else if (kind == 2) {
		vec3 env = environment(refl);
		float band = smoothstep(0.35, 0.5, fract(dot(opos, vec3(0.9, 0.6, 0.7)) * 0.9)) *
			(1.0 - smoothstep(0.5, 0.75, fract(dot(opos, vec3(0.9, 0.6, 0.7)) * 0.9)));
		c = mix(c, env, 0.06 + 0.4 * fres) + vec3(0.05) * band;
		rough = 0.04;
		SPECULAR = 0.8;
	} else if (kind == 3) {
		float running = 1.0 - smoothstep(0.4, 0.7, an.x);
		float blocks = step(0.5, fract(opos.z * 26.0 + opos.y * 26.0)) * step(0.22, fract(opos.x * 18.0));
		float groove = running * (1.0 - blocks);
		c = mix(c * 2.6, c * 0.4, groove);
		c = mix(c, c * 0.8, (1.0 - running) * noise(opos * 60.0));
		rough = mix(0.92, 0.75, running);
	} else if (kind == 4) {
		vec3 cell = floor(opos * 220.0);
		float glint = step(0.96, hash(cell));
		float retro = pow(facing, 6.0);
		c *= 0.94 + 0.12 * hash(cell * 1.7);
		EMISSION = colour * (0.12 + 0.35 * retro) + vec3(0.12) * glint * retro;
		rough = 0.45;
	} else {
		c *= 0.9 + 0.18 * noise(opos * 35.0);
		c = mix(c, environment(refl) * 0.35, fres * 0.3);
		rough = clamp(rough, 0.55, 1.0);
	}
	ALBEDO = c;
	ROUGHNESS = rough;
}
