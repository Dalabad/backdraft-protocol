shader_type spatial;
// Smoke puffs for fire particles (camera-facing, spinning quads, see fire_fx.gd).
// Lit by the scene (dark at night, glowing where the fire lights it), soft round
// puffs eroded by noise as they age.
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled, specular_disabled;

uniform sampler2D noise_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec4 smoke_color : source_color = vec4(0.32, 0.31, 0.3, 1.0);
uniform vec4 glow_color : source_color = vec4(1.0, 0.45, 0.12, 1.0);
uniform float glow = 0.6;          // flame light on young puffs (from below)
uniform float opacity = 0.65;

varying float v_seed;
varying float v_life;

void vertex() {
	float a = INSTANCE_CUSTOM.x;  // particle angle
	mat4 m = mat4(normalize(INV_VIEW_MATRIX[0]), normalize(INV_VIEW_MATRIX[1]),
		normalize(INV_VIEW_MATRIX[2]), MODEL_MATRIX[3]);
	m = m * mat4(vec4(cos(a), -sin(a), 0.0, 0.0), vec4(sin(a), cos(a), 0.0, 0.0),
		vec4(0.0, 0.0, 1.0, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	m = m * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
		vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
		vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_MATRIX = VIEW_MATRIX * m;
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	v_seed = fract(float(INSTANCE_ID) * 0.61803);
	v_life = INSTANCE_CUSTOM.y;
}

void fragment() {
	vec2 uv = UV;
	float d = length(uv - 0.5) * 2.0;
	vec2 s = vec2(v_seed * 11.3, v_seed * 5.9);
	float n = texture(noise_tex, uv * 0.7 + s + vec2(0.0, TIME * 0.04)).r;
	float n2 = texture(noise_tex, uv * 1.6 - s + vec2(TIME * 0.03, 0.0)).r;
	float puff = 1.0 - smoothstep(0.35, 1.0, d + (n - 0.5) * 0.5);
	float erode = mix(0.15, 0.7, v_life);   // ragged and thin as it ages
	float dens = puff * smoothstep(erode, erode + 0.4, n * 0.7 + n2 * 0.3 + puff * 0.35);
	dens *= smoothstep(0.0, 0.15, v_life) * (1.0 - smoothstep(0.55, 1.0, v_life));
	ALBEDO = smoke_color.rgb * (0.85 + n2 * 0.3) * mix(1.0, 0.8, v_life);
	ROUGHNESS = 1.0;
	EMISSION = glow_color.rgb * glow * pow(1.0 - v_life, 3.0) * puff;
	ALPHA = clamp(dens * opacity, 0.0, 1.0);
}
