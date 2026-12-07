// Stylised ground tiles: grass yards, asphalt roads and concrete building lots.
// World-space noise so neighbouring tiles join seamlessly.
// Per-tile state comes from instance uniforms (set_instance_shader_parameter):
//   char_amount 0..1  scorched / burnt ground
//   heat        0..1  glowing embers while a fire burns on it
//   oil         0..1  a pool of spilt fuel / burning oil (irregular, glossy black)
//   road_edges  road markings per tile edge (x=+X/east, y=-X/west, z=+Z/south, w=-Z/north):
//               0 none, 1 dashed centre line (between the two lanes), 2 solid edge line (kerb)
//   zebra       0 none, 1 crossing on a road running along X, 2 along Z
//   stop_edges  junction paint per tile edge (same order): 1 stop line, 2 give-way triangles
//   walk_edges  1 on each edge (same order as road_edges) where a 1 m sidewalk runs
//               along the road this yard / building tile fronts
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
instance uniform float oil = 0.0;
instance uniform vec4 road_edges = vec4(0.0);
instance uniform float zebra = 0.0;
instance uniform vec4 stop_edges = vec4(0.0);
instance uniform vec4 walk_edges = vec4(0.0);
uniform float sidewalk_w = 1.0;
uniform vec3 pave_a : source_color = vec3(0.6, 0.59, 0.56);
uniform vec3 pave_b : source_color = vec3(0.7, 0.69, 0.66);
uniform vec3 kerb : source_color = vec3(0.8, 0.79, 0.76);
uniform float tile_size = 2.0;
uniform vec3 paint : source_color = vec3(0.86, 0.86, 0.82);

varying vec3 world_pos;
varying vec2 tile_centre;

// Cloud shadows drifting over the city by day (ambient_fx.gd moves them).
global uniform vec2 cloud_offset;
global uniform float cloud_amount;
float cloud_hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float cloud_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(cloud_hash(i), cloud_hash(i + vec2(1.0, 0.0)), f.x),
		mix(cloud_hash(i + vec2(0.0, 1.0)), cloud_hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float cloud_shade(vec2 p) {
	vec2 q = (p + cloud_offset) / 13.0;
	float n = cloud_noise(q) * 0.65 + cloud_noise(q * 2.3 + 5.1) * 0.35;
	return 1.0 - cloud_amount * smoothstep(0.42, 0.72, n);
}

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

// Paint coverage of a junction mark along one tile edge: a thick stop line, or a row
// of give-way triangles whose points face the driver coming in.
float stop_mark(float mark, float d, float along) {
	if (mark > 1.5) {
		float dd = (d - 0.05) / 0.17;
		float tooth = step(abs(fract(along * 2.0) - 0.5), 0.4 * (1.0 - dd));
		return tooth * step(0.0, dd) * step(dd, 1.0);
	}
	if (mark > 0.5) {
		return smoothstep(0.062, 0.05, abs(d - 0.11));
	}
	return 0.0;
}

float n(vec2 p) {
	return texture(noise_texture, p).r;
}

// Distance (metres) from the nearest road edge that carries a sidewalk; large if none.
float walk_dist(vec2 l) {
	float d = 1e3;
	float half_t = tile_size * 0.5;
	if (walk_edges.x > 0.5) d = min(d, half_t - l.x);
	if (walk_edges.y > 0.5) d = min(d, half_t + l.x);
	if (walk_edges.z > 0.5) d = min(d, half_t - l.y);
	if (walk_edges.w > 0.5) d = min(d, half_t + l.y);
	return d;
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
		m = max(m, stop_mark(stop_edges.x, 0.5 - l.x, p.y));
		m = max(m, stop_mark(stop_edges.y, 0.5 + l.x, p.y));
		m = max(m, stop_mark(stop_edges.z, 0.5 - l.y, p.x));
		m = max(m, stop_mark(stop_edges.w, 0.5 + l.y, p.x));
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
	// Sidewalk: square paving slabs, a pale kerb stone at the road and a soft edge to the yard.
	float on_walk = 0.0;
	if (kind != 0 && dot(walk_edges, vec4(1.0)) > 0.5) {
		float wd = walk_dist(p - tile_centre);
		on_walk = 1.0 - smoothstep(sidewalk_w, sidewalk_w + 0.08, wd);  // kerb up: oil stays off it
		if (wd < sidewalk_w) {
			vec2 slab = abs(fract(p * 1.0) - 0.5);
			float joint = smoothstep(0.46, 0.5, max(slab.x, slab.y));
			vec3 pc = mix(pave_a, pave_b, n(floor(p) * 0.37 + 0.5));
			pc *= 0.95 + 0.08 * n(p * 1.3);
			pc *= 1.0 - joint * 0.22;
			pc = mix(pc, kerb, smoothstep(0.16, 0.12, wd));          // kerb stone
			pc *= 1.0 - smoothstep(0.03, 0.0, wd) * 0.45;             // kerb face shadow
			pc *= 1.0 - smoothstep(sidewalk_w - 0.06, sidewalk_w, wd) * 0.3;  // inner edging
			col = pc;
			rough = 0.85;
		}
	}
	// Scorch: patchy ash that spreads with char_amount.
	float scorch_noise = n(p * 0.5 + 3.1);
	float scorch = smoothstep(1.0 - char_amount * 1.2, 1.1 - char_amount * 1.2, scorch_noise) * step(0.001, char_amount);
	scorch = max(scorch, smoothstep(0.85, 1.0, char_amount));
	col = mix(col, ash, scorch);
	// Embers: flickering hot specks while burning.
	float speck = smoothstep(0.62, 0.8, n(p * 2.2 + vec2(0.0, TIME * 0.2)));
	float flicker = 0.6 + 0.4 * sin(TIME * 7.0 + scorch_noise * 20.0);
	vec3 emit = ember * speck * heat * flicker * 3.0;
	// Oil pool: a lobed puddle whose outline comes from world-space noise, so every
	// tile's pool has its own shape. Black and glossy; it glows while it burns.
	float metal = 0.0;
	if (oil > 0.0) {
		vec2 d = (p - tile_centre) / (tile_size * 0.5);
		float lobes = n(p * 0.45 + 7.3) * 0.7 + n(p * 1.4 + 2.1) * 0.3;
		float edge = mix(0.25, 1.05, lobes);
		float pool = smoothstep(edge, edge - 0.06, length(d)) * oil * (1.0 - on_walk);
		col = mix(col, vec3(0.012, 0.011, 0.012), pool * 0.96);
		rough = mix(rough, 0.06, pool);
		metal = 0.35 * pool;
		emit += ember * pool * heat * (0.35 + 0.25 * flicker);
	}
	ALBEDO = (col) * cloud_shade(world_pos.xz);
	ROUGHNESS = rough;
	METALLIC = metal;
	EMISSION = emit;
}
