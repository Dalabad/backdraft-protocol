// Full-screen paint pass for the interview test (option A, FIREGAME-146): a Kuwahara
// filter (four-sector mean with the least variance) turns the frame into flat brush
// dabs, depth edges are inked in dark brown, then a light grade and a vignette.
// Drawn on a quad that covers the screen in front of the camera.
shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_disabled, fog_disabled;

uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform int radius = 4;
uniform float ink_strength = 0.85;
uniform float ink_threshold = 0.035;  // relative depth jump that counts as an edge
uniform vec3 ink_color : source_color = vec3(0.12, 0.07, 0.06);
uniform vec3 lift = vec3(0.98, 0.99, 1.02);
uniform vec3 gain = vec3(1.05, 1.0, 0.95);
uniform float vignette = 0.45;

void vertex() {
	POSITION = vec4(VERTEX.xy * 2.0, 1.0, 1.0);
}

float lin_depth(vec2 uv, mat4 inv_proj) {
	float d = texture(depth_tex, uv).r;
	vec4 v = inv_proj * vec4(uv * 2.0 - 1.0, d, 1.0);
	return -v.z / v.w;
}

void fragment() {
	vec2 px = 1.0 / VIEWPORT_SIZE;
	vec2 uv = SCREEN_UV;
	vec3 mean[4];
	vec3 sq[4];
	for (int k = 0; k < 4; k++) {
		mean[k] = vec3(0.0);
		sq[k] = vec3(0.0);
	}
	float n = float((radius + 1) * (radius + 1));
	for (int j = 0; j <= radius; j++) {
		for (int i = 0; i <= radius; i++) {
			vec3 a = texture(screen_tex, uv + vec2(-float(i), -float(j)) * px).rgb;
			vec3 b = texture(screen_tex, uv + vec2(float(i), -float(j)) * px).rgb;
			vec3 c = texture(screen_tex, uv + vec2(-float(i), float(j)) * px).rgb;
			vec3 d = texture(screen_tex, uv + vec2(float(i), float(j)) * px).rgb;
			mean[0] += a; sq[0] += a * a;
			mean[1] += b; sq[1] += b * b;
			mean[2] += c; sq[2] += c * c;
			mean[3] += d; sq[3] += d * d;
		}
	}
	vec3 col = vec3(0.0);
	float best = 1e9;
	for (int k = 0; k < 4; k++) {
		vec3 m = mean[k] / n;
		vec3 v = abs(sq[k] / n - m * m);
		float s = v.r + v.g + v.b;
		if (s < best) {
			best = s;
			col = m;
		}
	}
	// Ink: a depth jump against the four neighbours, relative to the distance.
	float dc = lin_depth(uv, INV_PROJECTION_MATRIX);
	float e = 0.0;
	e = max(e, abs(lin_depth(uv + vec2(px.x, 0.0) * 1.5, INV_PROJECTION_MATRIX) - dc));
	e = max(e, abs(lin_depth(uv - vec2(px.x, 0.0) * 1.5, INV_PROJECTION_MATRIX) - dc));
	e = max(e, abs(lin_depth(uv + vec2(0.0, px.y) * 1.5, INV_PROJECTION_MATRIX) - dc));
	e = max(e, abs(lin_depth(uv - vec2(0.0, px.y) * 1.5, INV_PROJECTION_MATRIX) - dc));
	float edge = smoothstep(ink_threshold, ink_threshold * 2.0, e / max(dc, 0.01)) * step(dc, 6.0);
	col = mix(col, ink_color, edge * ink_strength);
	// Grade: lift the shadows towards blue, warm the highlights.
	col = col * gain + (lift - 1.0) * (1.0 - col);
	// Vignette.
	vec2 q = (uv - 0.5) / vec2(0.95, 0.85);
	col *= mix(1.0, 1.0 - vignette, smoothstep(0.25, 1.0, dot(q, q)));
	ALBEDO = col;
}
