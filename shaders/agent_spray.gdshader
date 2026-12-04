// Extinguishing-agent particles (water / foam / CO2) in the style of the
// Vefects fire: scrolling noise, erosion over the particle's lifetime,
// unshaded emissive look and soft depth fade where it meets surfaces.
// Use on a QuadMesh drawn by GPUParticles3D with a ParticleProcessMaterial.
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;

uniform sampler2D noise_texture : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_texture : hint_depth_texture, filter_linear_mipmap;

uniform vec4 color_core : source_color = vec4(0.85, 0.95, 1.0, 1.0);
uniform vec4 color_edge : source_color = vec4(0.1, 0.4, 1.0, 1.0);
uniform float emission_intensity = 2.0;
uniform vec2 noise_scale = vec2(1.2, 1.2);
uniform vec2 noise_speed = vec2(0.0, -1.5);
// How soft the eroding edge is; lower = crisper, more "liquid" breakup.
uniform float erosion_softness = 0.2;
// Erosion only starts after this fraction of the lifetime.
uniform float erosion_start = 0.25;
uniform float opacity = 1.0;
uniform float depth_fade = 0.6;

varying float v_age;   // particle lifetime fraction, 0 at birth, 1 at death
varying float v_seed;  // per-particle random offset for the noise

void vertex() {
	v_age = INSTANCE_CUSTOM.y;
	v_seed = fract(float(INSTANCE_ID) * 0.6180339);
	// Camera-facing billboard keeping particle scale and spin (same as BILLBOARD_PARTICLES).
	mat4 mat_world = mat4(
		normalize(INV_VIEW_MATRIX[0]),
		normalize(INV_VIEW_MATRIX[1]),
		normalize(INV_VIEW_MATRIX[2]),
		MODEL_MATRIX[3]);
	mat_world = mat_world * mat4(
		vec4(cos(INSTANCE_CUSTOM.x), -sin(INSTANCE_CUSTOM.x), 0.0, 0.0),
		vec4(sin(INSTANCE_CUSTOM.x), cos(INSTANCE_CUSTOM.x), 0.0, 0.0),
		vec4(0.0, 0.0, 1.0, 0.0),
		vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_MATRIX = VIEW_MATRIX * mat_world;
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
		vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
		vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
		vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
		vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	float age = v_age;
	float seed = v_seed;
	vec2 uv = UV;

	// Two noise layers panning against each other, offset per particle.
	float n1 = texture(noise_texture, uv * noise_scale + noise_speed * TIME + seed).r;
	float n2 = texture(noise_texture, uv * noise_scale * 0.7 - noise_speed * 0.6 * TIME + seed * 1.7).r;
	float noise = clamp(n1 * n2 * 2.2, 0.0, 1.0);

	// Soft round blob so quads never show their edges.
	float blob = 1.0 - smoothstep(0.15, 0.5, length(uv - vec2(0.5)));
	float shape = blob * noise;

	// Erosion: as the particle ages, the threshold rises and the shape breaks apart.
	float threshold = max(0.0, (age - erosion_start) / (1.0 - erosion_start));
	float eroded = smoothstep(threshold, threshold + erosion_softness, shape);

	// Soft intersection with the ground / buildings.
	float scene_depth = texture(depth_texture, SCREEN_UV).r;
	vec4 scene_pos = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, scene_depth, 1.0);
	scene_pos.xyz /= scene_pos.w;
	float df = clamp((VERTEX.z - scene_pos.z) / max(depth_fade, 0.001), 0.0, 1.0);

	vec3 col = mix(color_edge.rgb, color_core.rgb, smoothstep(0.25, 0.85, shape));
	ALBEDO = col * emission_intensity * COLOR.rgb;
	ALPHA = clamp(eroded * blob * opacity * COLOR.a * df, 0.0, 1.0);
}
