// Rain (scripts/fx/rain_fx.gd): every drop falls to its own spot on the ground and splashes there. One mesh
// holds the drops of a TILE x TILE m square of ground; a MultiMesh lays it over the squares in view. The drops
// move with TIME only, never with the camera: a paused game (TIME stands still) shows them hanging in place.
// Mesh: VERTEX.xz landing spot in the square (0..1), VERTEX.y start of the drop's cycle (0..1), UV.x across,
//   UV.y along the streak, UV2.x rank (0..1: the drops with a rank under `amount` fall), UV2.y 0 the streak,
//   1..3 the splash's three shards.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform;

uniform float tile = 16.0;             // m, side of a square; TILE in rain_fx.gd
uniform float top = 22.0;              // m above the ground the drops start; TOP in rain_fx.gd
uniform float speed = 24.0;            // m/s
uniform vec2 wind = vec2(0.2, 0.08);   // m along world x and z per metre fallen
uniform vec4 tint : source_color = vec4(0.8, 0.87, 0.97, 0.45);
uniform float amount = 0.0;            // 0..1 share of the drops that fall
uniform float streak = 1.0;            // m, length of a middle-sized streak
uniform float splash = 1.0;            // 0..1 size of the splashes

const float FALL = 0.82;    // share of a drop's cycle it falls; it splashes during the rest
const float WIDTH = 0.032;  // m, half the width of a middle-sized streak
const float FADE = 0.15;    // the last drops to join, this share of `amount`, are still growing: none pops in or out

varying float v_alpha;

void vertex() {
	vec2 origin = MODEL_MATRIX[3].xz;
	float seed = fract(sin(dot(mod(origin / tile, 64.0), vec2(12.9898, 78.233))) * 43758.5453);
	float show = clamp((amount * (1.0 + FADE) - UV2.x) / max(FADE * amount, 1e-4), 0.0, 1.0);
	float size = mix(0.65, 1.35, fract(UV2.x * 57.31 + seed));
	float cycle = VERTEX.y + seed + TIME * speed * FALL / top;
	float n = floor(cycle);
	float t = cycle - n;
	// A new landing spot each time round.
	vec2 land = origin + fract(VERTEX.xz + seed * vec2(3.7, 7.9) + n * vec2(0.7548777, 0.5698403)) * tile;
	float px = 2.0 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);  // m per pixel
	vec3 p;
	if (UV2.y < 0.5) {
		float h = top * (1.0 - t / FALL);
		show *= step(0.0, h) * smoothstep(top, top * 0.85, h);
		vec3 back = normalize(vec3(-wind.x, 1.0, -wind.y));  // against the fall
		vec3 up = (VIEW_MATRIX * vec4(back, 0.0)).xyz;
		p = (VIEW_MATRIX * vec4(land.x - wind.x * h, h, land.y - wind.y * h, 1.0)).xyz;
		p += up * streak * size * show * UV.y;
		vec2 along = normalize(up.xy);
		float w = WIDTH * size;
		float wide = max(w, px * 0.6);  // never thinner than a pixel: fainter instead, so it does not flicker
		p.xy += vec2(-along.y, along.x) * wide * show * UV.x;
		v_alpha = mix(1.0, 0.1, UV.y) * mix(0.6, 1.0, fract(UV2.x * 91.7)) * mix(1.0, w / wide, 0.6);
	} else {
		float k = (t - FALL) / (1.0 - FALL);
		float s = show * splash * size * step(0.0, k);
		vec2 dir = UV2.y < 1.5 ? vec2(-0.8, 0.55) : (UV2.y < 2.5 ? vec2(0.8, 0.5) : vec2(0.12, 0.95));
		p = (VIEW_MATRIX * vec4(land.x, 0.04, land.y, 1.0)).xyz;
		p.z += 0.1;  // in front of the ground it lies on
		p.xy += dir * s * 0.34 * k * (1.6 - 0.6 * k);
		p.xy += (dir * UV.y * 0.11 + vec2(-dir.y, dir.x) * UV.x * 0.045) * s * (1.0 - k * k);  // a pointed drop flying off
		v_alpha = 0.9 - k * 0.5;
	}
	VERTEX = p;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	ALBEDO = tint.rgb;
	ALPHA = v_alpha * tint.a;
}
