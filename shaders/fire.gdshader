shader_type spatial;
// Flame sheet for fire particles (camera-facing quads, see fire_fx.gd).
// A teardrop of scrolling, domain-warped noise; colour from a temperature ramp
// (white-yellow core -> orange -> deep red -> gone). Additive and HDR, so the
// world environment's glow blooms it. Each particle gets its own noise offset.
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform sampler2D noise_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec4 core_color : source_color = vec4(1.0, 0.92, 0.65, 1.0);
uniform vec4 mid_color : source_color = vec4(1.0, 0.45, 0.08, 1.0);
uniform vec4 edge_color : source_color = vec4(0.55, 0.06, 0.02, 1.0);
uniform float emission = 3.0;      // HDR brightness
uniform float rise_speed = 1.1;    // noise scroll (uv/s)
uniform float turbulence = 0.35;   // sideways warp of the tongues
uniform float soot = 0.0;          // 0 clean flames, 1 dark sooty (oil)

varying float v_seed;
varying float v_life;

void vertex() {
	// Particle billboard: face the camera, keep the particle's scale.
	mat4 m = mat4(normalize(INV_VIEW_MATRIX[0]), normalize(INV_VIEW_MATRIX[1]),
		normalize(INV_VIEW_MATRIX[2]), MODEL_MATRIX[3]);
	m = m * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
		vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
		vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_MATRIX = VIEW_MATRIX * m;
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	v_seed = fract(float(INSTANCE_ID) * 0.61803);
	v_life = INSTANCE_CUSTOM.y;  // 0 at birth -> 1 at death
}

vec3 ramp(float t) {
	vec3 c = mix(vec3(0.0), edge_color.rgb, smoothstep(0.0, 0.25, t));
	c = mix(c, mid_color.rgb, smoothstep(0.25, 0.6, t));
	c = mix(c, core_color.rgb, smoothstep(0.6, 0.95, t));
	return c;
}

void fragment() {
	vec2 uv = UV;
	float h = 1.0 - uv.y;                 // 0 at the base, 1 at the tip
	float x = (uv.x - 0.5) * 2.0;
	float t = TIME * rise_speed;
	vec2 s = vec2(v_seed * 13.7, v_seed * 7.3);
	// Domain warp: a slow noise bends the sample point of a faster one.
	float w = texture(noise_tex, vec2(uv.x * 0.35, uv.y * 0.3 + t * 0.35) + s).r - 0.5;
	float n1 = texture(noise_tex, vec2(uv.x * 0.6 + w * 0.3, uv.y * 0.5 + t) + s).r;
	float n2 = texture(noise_tex, vec2(uv.x * 1.3 - w * 0.2, uv.y * 1.1 + t * 1.7) + s * 1.7).r;
	float n = n1 * 0.65 + n2 * 0.35;
	// Teardrop: full width low down, pinched to a flickering tip.
	float xs = x + w * turbulence * (0.4 + h);
	float width = mix(0.95, 0.12, pow(h, 0.8));
	float body = 1.0 - smoothstep(width * 0.45, width, abs(xs));
	body *= smoothstep(0.0, 0.1, uv.y) * smoothstep(0.0, 0.18, 1.0 - uv.y + 0.05);
	// Temperature: hottest low in the middle, eaten away by noise towards the top.
	float temp = body * (0.55 + n * 0.9 - h * 0.85 - abs(xs) * 0.35);
	temp -= v_life * 0.35;                // cools as it rises
	temp *= smoothstep(0.0, 0.12, v_life); // fade in
	temp = clamp(temp, 0.0, 1.0);
	vec3 col = ramp(temp);
	col = mix(col, col * vec3(0.55, 0.4, 0.3), soot * (1.0 - temp));
	ALBEDO = col * emission;
	ALPHA = smoothstep(0.02, 0.35, temp);
}
