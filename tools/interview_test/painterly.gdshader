// Painterly surface for the interview test (option A, FIREGAME-146): each light's
// diffuse term is cut into soft bands whose edges wander with a brush-stroke noise,
// and the surface colour is broken up by large painted blotches. The shadow colour
// comes from the environment's (violet) ambient light.
shader_type spatial;
render_mode specular_disabled, cull_disabled;

uniform sampler2D albedo_tex : source_color, hint_default_white, filter_linear_mipmap;
uniform vec4 albedo : source_color = vec4(1.0);
uniform bool use_alpha = false;
uniform float alpha_cut = 0.4;
uniform float bands = 3.0;
uniform float band_soft = 0.16;  // width of the soft edge between two bands, in band units
uniform float wobble = 0.06;     // how far the brush noise shifts the band edges
uniform float blotch = 0.28;     // painted colour variation

varying vec3 world_pos;

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float vnoise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x),
			mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
			mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x),
			mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

float fbm(vec3 x) {
	return 0.55 * vnoise(x) + 0.3 * vnoise(x * 2.1) + 0.15 * vnoise(x * 4.3);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec4 c = texture(albedo_tex, UV) * albedo * COLOR;
	if (use_alpha && c.a < alpha_cut) {
		discard;
	}
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;  // MPFB meshes arrive with mixed winding: light whichever side faces us
	}
	float b = fbm(world_pos * 3.5);
	ALBEDO = c.rgb * (1.0 - blotch * 0.5 + blotch * b);
	ROUGHNESS = 1.0;
}

void light() {
	float ndl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	// Brush strokes: stretched noise moves the band edges a little.
	float stroke = fbm(world_pos * vec3(9.0, 3.0, 9.0)) * wobble - wobble * 0.5;
	float x = clamp(ndl * ATTENUATION + stroke, 0.0, 1.0) * bands;
	float level = (floor(x) + smoothstep(0.5 - band_soft, 0.5 + band_soft, fract(x))) / bands;
	DIFFUSE_LIGHT += LIGHT_COLOR * level / PI;
}
