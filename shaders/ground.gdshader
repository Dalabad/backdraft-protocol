// Stylised ground tiles: grass yards, asphalt roads and concrete building lots.
// World-space noise so neighbouring tiles join seamlessly.
// Per-tile state comes from instance uniforms (set_instance_shader_parameter):
//   char_amount 0..1  scorched / burnt ground
//   heat        0..1  glowing embers while a fire burns on it
//   road_edges  road markings per tile edge (x=+X/east, y=-X/west, z=+Z/south, w=-Z/north):
//               0 none, 1 dashed centre line (between the two lanes), 2 solid edge line (kerb)
//   zebra       0 none, 1 crossing on a road running along X, 2 along Z
shader_type spatial;

// 0 = road, 1 = grass yard, 2 = building lot
uniform int kind = 1;
uniform sampler2D noise_texture : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform vec3 grass_a : source_color = vec3(0.26, 0.44, 0.18);
uniform vec3 grass_b : source_color = vec3(0.33, 0.5, 0.2);
uniform vec3 road_a : source_color = vec3(0.17, 0.17, 0.19);
uniform vec3 road_b : source_color = vec3(0.27, 0.27, 0.29);
uniform vec3 lot_a : source_color = vec3(0.36, 0.35, 0.33);
uniform vec3 lot_b : source_color = vec3(0.46, 0.45, 0.42);
uniform vec3 ash : source_color = vec3(0.07, 0.065, 0.06);
uniform vec3 ember : source_color = vec3(1.0, 0.35, 0.05);

instance uniform float char_amount = 0.0;
instance uniform float heat = 0.0;
instance uniform vec4 road_edges = vec4(0.0);
instance uniform float zebra = 0.0;
uniform float tile_size = 2.0;
uniform vec3 paint : source_color = vec3(0.86, 0.86, 0.82);

varying vec3 world_pos;
varying vec2 tile_centre;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	tile_centre = MODEL_MATRIX[3].xz;
}

// Paint coverage (0..1) of one tile edge's marking. d: distance from that edge
// (tile units, 0 at the edge); along: world metres along the edge.
float edge_mark(float mark, float d, float along) {
	if (mark > 1.5) {  // solid edge line, a little in from the kerb
		return smoothstep(0.045, 0.04, abs(d - 0.07));
	}
	if (mark > 0.5) {  // dashed centre line, half on each lane's tile
		float dash = step(fract(along * 0.5 + 0.25), 0.5);
		return smoothstep(0.03, 0.022, d) * dash;
	}
	return 0.0;
}

float n(vec2 p) {
	return texture(noise_texture, p).r;
}

void fragment() {
	vec2 p = world_pos.xz;
	vec3 col;
	float rough = 0.9;
	if (kind == 1) {
		// Grass: soft large-scale colour variation only; detail comes from the tufts and trees.
		float patches = n(p * 0.04);
		float mid = n(p * 0.15 + 1.7);
		col = mix(grass_a, grass_b, smoothstep(0.35, 0.65, patches));
		col *= 0.93 + 0.1 * mid;
	} else if (kind == 0) {
		// Asphalt: speckled grain, darker tyre wear, faint cracks.
		float grain = n(p * 1.6);
		float wear = n(p * 0.12);
		float crack = smoothstep(0.02, 0.0, abs(n(p * 0.35) - 0.5));
		col = mix(road_a, road_b, grain * 0.6);
		col *= 0.85 + 0.25 * wear;
		col *= 1.0 - crack * 0.4;
		rough = 0.75 - wear * 0.25;
		// Road markings, worn by the asphalt grain.
		vec2 l = (p - tile_centre) / tile_size;  // -0.5..0.5 across the tile
		float m = 0.0;
		m = max(m, edge_mark(road_edges.x, 0.5 - l.x, p.y));
		m = max(m, edge_mark(road_edges.y, 0.5 + l.x, p.y));
		m = max(m, edge_mark(road_edges.z, 0.5 - l.y, p.x));
		m = max(m, edge_mark(road_edges.w, 0.5 + l.y, p.x));
		if (zebra > 0.5) {
			// Bars run with the traffic and alternate across the road; band across the tile middle.
			bool along_x = zebra < 1.5;
			float across = along_x ? p.y : p.x;
			float band = along_x ? l.x : l.y;
			float bar = smoothstep(0.42, 0.38, abs(fract(across * 1.25) - 0.5));
			m = max(m, bar * smoothstep(0.3, 0.28, abs(band)));
		}
		m *= 0.75 + 0.25 * grain;
		col = mix(col, paint, m);
		rough = mix(rough, 0.6, m);
	} else {
		// Concrete lot: blotchy slab with a subtle 1m tile grid.
		float blot = n(p * 0.25);
		vec2 g = abs(fract(p) - 0.5);
		float seam = smoothstep(0.48, 0.5, max(g.x, g.y));
		col = mix(lot_a, lot_b, blot) * (1.0 - seam * 0.25);
	}
	// Scorch: patchy ash that spreads with char_amount.
	float scorch_noise = n(p * 0.5 + 3.1);
	float scorch = smoothstep(1.0 - char_amount * 1.2, 1.1 - char_amount * 1.2, scorch_noise) * step(0.001, char_amount);
	scorch = max(scorch, smoothstep(0.85, 1.0, char_amount));
	col = mix(col, ash, scorch);
	// Embers: flickering hot specks while burning.
	float speck = smoothstep(0.62, 0.8, n(p * 2.2 + vec2(0.0, TIME * 0.2)));
	float flicker = 0.6 + 0.4 * sin(TIME * 7.0 + scorch_noise * 20.0);
	ALBEDO = col;
	ROUGHNESS = rough;
	EMISSION = ember * speck * heat * flicker * 3.0;
}
