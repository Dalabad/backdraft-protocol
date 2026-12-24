// Stylised ground tiles: grass yards, asphalt roads and concrete building lots.
// World-space noise so neighbouring tiles join seamlessly.
// The town ground is a few big meshes (ground_layer.gd), so per-tile state comes from
// data textures with one texel per tile (tile_dyn, tile_road, ...; outside the map: 0):
//   char_amount 0..1  scorched / burnt ground
//   heat        0..1  glowing embers while a fire burns on it
//   oil         0..1  a pool of spilt fuel / burning oil (irregular, glossy black)
//   road_edges  road markings per tile edge (x=+X/east, y=-X/west, z=+Z/south, w=-Z/north):
//               0 none, 1 dashed centre line (between the two lanes), 2 solid edge line (kerb),
//               3 a parking lot's spot line (half on each tile, right on the edge)
//   zebra       0 none, 1 crossing on a road running along X, 2 along Z
//   stop_edges  junction paint per tile edge (same order): 1 stop line, 2 give-way triangles
//   deco        w: 1 the fire station's practice yard (concrete slabs), 2 the same with a
//               yellow-and-black keep-clear band on its +X edge (where it meets the road).
//               3 a parking lot at the shops: plain asphalt, a little paler, spot lines.
//               4 a field path, and the grass round it: dirt with a strip of grass down the middle.
//               x on a yard tile: a path from a front door, 10 (slabs) or 30 (dirt) plus the
//               sides it runs to (1 +X, 2 -X, 4 +Z, 8 -Z).
//               yz: a lane arrow's direction (0,0 none). The road looks come from
//               style_map (road_style.gd), so they blend across tiles.
// Rain (globals set by scripts/fx/cloud_fx.gd): ground_wet 0..1 darkens the ground and makes
// roads, sidewalks and lots glossy; puddles open up in the dips as it grows (bigger along the
// kerbs) and dry off after the rain; they mirror the sky (sky_tint). rain_now 0..1: raindrops ripple the puddles while it falls.
//   walk_edges  1 on each edge (same order as road_edges) where a 1 m sidewalk runs
//               along the road this yard / building tile fronts (or, on the path round
//               the station, along the station's lot); 2 on two edges: only their corner
//   corners     rounded kerbs, one code per tile corner (x=+X+Z, y=-X+Z, z=+X-Z, w=-X-Z;
//               town_builder.gd _round_corners): whole part 1..4 where the street is the one
//               tile of the four round that point (a sidewalk rounds the road's corner), 5..8
//               where it takes three (the road rounds into a block's corner);
//               minus 1 or 5 it is that odd tile's quadrant, in the same order. Fraction x 4:
//               the kerb's radius in metres.
//   circle      a turning circle's oval kerb (town_builder.gd _round_circles), on its ring and
//               the tiles round it: xy its centre from the tile's centre, zw its radii (metres;
//               z = 0: none). The road is the oval and the streets, joined smoothly. Only w
//               negative: a street leading in (its kerbs: its own edges marked 2, and the oval).
//               Both negative, on the island's tiles: the island's own oval, road outside it.
//   street      (tile_mask r) 1 on every street tile but a turning circle's ring: round a
//               circle every tile takes its kerb from the same street shape (street_dist).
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

// r char_amount, g heat, b oil, a zebra
uniform sampler2D tile_dyn : hint_default_black, filter_nearest;
uniform sampler2D tile_road : hint_default_black, filter_nearest;
uniform sampler2D tile_stop : hint_default_black, filter_nearest;
uniform sampler2D tile_deco : hint_default_black, filter_nearest;
uniform sampler2D tile_walk : hint_default_black, filter_nearest;
uniform sampler2D tile_corner : hint_default_black, filter_nearest;
uniform sampler2D tile_circle : hint_default_black, filter_nearest;
uniform sampler2D tile_mask : hint_default_black, filter_nearest;
// Road looks per tile, blurred (road_style.gd): r suburb share, g old-town share; city is
// the rest. One texel per tile; map_tiles = the map's size in tiles.
uniform sampler2D style_map : hint_default_black, filter_linear, repeat_disable;
uniform vec2 map_tiles = vec2(1.0);
uniform float sidewalk_w = 1.0;
uniform vec3 pave_a : source_color = vec3(0.6, 0.59, 0.56);
uniform vec3 pave_b : source_color = vec3(0.7, 0.69, 0.66);
uniform vec3 kerb : source_color = vec3(0.8, 0.79, 0.76);
uniform float tile_size = 2.0;
uniform vec3 paint : source_color = vec3(0.86, 0.86, 0.82);

varying vec3 world_pos;

global uniform float rain_now;
global uniform float ground_wet;
global uniform vec4 sky_tint;  // the sky colour (daylight.gd): what a puddle mirrors

// Cloud shadows drifting over the town (scripts/fx/cloud_fx.gd moves them).
#include "res://shaders/clouds.gdshaderinc"
// Water surface (waves, raindrop rings): the puddles look like the town's other water.
#include "res://shaders/water.gdshaderinc"

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// Paint coverage (0..1) of one tile edge's marking. d: distance from that edge
// (tile units, 0 at the edge); along: world metres along the edge.
float edge_mark(float mark, float d, float along) {
	if (mark > 2.5) {  // spot line between two parking spots
		return smoothstep(0.034, 0.024, d);
	}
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

// sRGB colour written in code -> the linear colour the shader works in (uniforms marked
// source_color are converted already; literals are not).
vec3 srgb(vec3 c) {
	return pow(c, vec3(2.2));
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

// Straight-ahead lane arrow; u along the lane, v across (tile units, -0.5..0.5).
float arrow_mark(float u, float v) {
	float shaft = step(abs(v), 0.045) * step(-0.36, u) * step(u, 0.02);
	float head = step(0.0, u) * step(u, 0.28) * step(abs(v), 0.16 * (0.28 - u) / 0.28);
	return max(shaft, head);
}

// Old-town cobbles: rows of small stones in a running bond, each its own shade.
vec3 cobbles(vec2 p, out float joint, out vec2 centre) {
	vec2 sz = vec2(0.2, 0.15);
	float row = floor(p.y / sz.y);
	vec2 q = vec2(p.x / sz.x + 0.5 * mod(row, 2.0), p.y / sz.y);
	vec2 id = floor(q);
	centre = vec2((id.x + 0.5 - 0.5 * mod(row, 2.0)) * sz.x, (id.y + 0.5) * sz.y);
	vec2 f = abs(fract(q) - 0.5);
	joint = smoothstep(0.36, 0.46, max(f.x, f.y * 1.1));
	float h = hash(id + row * 7.1);
	vec3 c = srgb(mix(vec3(0.36, 0.33, 0.3), vec3(0.52, 0.47, 0.41), h));
	c *= 1.0 - 0.5 * dot(f, f);  // domed: darker towards the edges
	return mix(c, srgb(vec3(0.2, 0.19, 0.17)), joint);
}

float n(vec2 p) {
	return texture(noise_texture, p).r;
}

// Distance (metres) from the nearest road edge that carries a sidewalk; large if none.
// Edges marked 2 pave only the corner where they meet (the inside bend of a path).
float walk_dist(vec2 l, vec4 walk_edges) {
	float half_t = tile_size * 0.5;
	vec4 e = vec4(half_t - l.x, half_t + l.x, half_t - l.y, half_t + l.y);
	if (max(max(walk_edges.x, walk_edges.y), max(walk_edges.z, walk_edges.w)) > 1.5) {
		float c = 0.0;
		for (int k = 0; k < 4; k++) {
			if (walk_edges[k] > 0.5) c = max(c, e[k]);
		}
		return c;
	}
	float d = 1e3;
	for (int k = 0; k < 4; k++) {
		if (walk_edges[k] > 0.5) d = min(d, e[k]);
	}
	return d;
}

// Kerb distance (metres, + on the sidewalk side) set by corner k's rounded kerb (code: see
// "corners" above), or 1e3 outside its bend, where the straight kerb holds. street_odd: the
// street is the one tile of the four (the sidewalk side is outside the street's rounded corner).
float round_kerb(vec2 p, vec2 tile_centre, int k, float code, out bool street_odd, out bool on_odd) {
	street_odd = false;
	on_odd = false;
	if (code < 0.5) {
		return 1e3;
	}
	float base = floor(code);
	float r = fract(code) * 4.0;
	int q = (int(base) - 1) % 4;
	street_odd = base < 4.5;
	vec2 at = tile_centre + vec2(k % 2 == 0 ? 1.0 : -1.0, k < 2 ? 1.0 : -1.0) * tile_size * 0.5;
	vec2 u = (p - at) * vec2(q % 2 == 0 ? 1.0 : -1.0, q < 2 ? 1.0 : -1.0);  // + into the odd tile
	if (u.x >= r || u.y >= r) {
		return 1e3;
	}
	on_odd = u.x > 0.0 && u.y > 0.0;
	float d = length(vec2(r) - u) - r;  // + outside the odd tile's rounded corner
	return street_odd ? d : -d;
}

// Signed distance (approximate, metres) from an ellipse with radii r round the origin.
float ellipse_dist(vec2 q, vec2 r) {
	float k0 = length(q / r);
	float k1 = length(q / (r * r));
	return k0 * (k0 - 1.0) / max(k1, 1e-4);
}

// Signed distance (metres) from the streets' edges, below zero on a street: from the street
// mask of this tile and its eight neighbours (enough for the kerbs within a tile).
float street_dist(vec2 p) {
	ivec2 c = ivec2(floor(p / tile_size));
	float to_street = 1e3;
	float to_other = 1e3;
	bool on_street = false;
	for (int dy = -1; dy <= 1; dy++) {
		for (int dx = -1; dx <= 1; dx++) {
			ivec2 n = c + ivec2(dx, dy);
			bool in_map = n.x >= 0 && n.y >= 0 && n.x < int(map_tiles.x) && n.y < int(map_tiles.y);
			bool st = in_map && texelFetch(tile_mask, n, 0).r > 0.5;
			vec2 lo = vec2(n) * tile_size;
			float d = length(max(max(lo - p, p - lo - tile_size), 0.0));
			if (st) {
				to_street = min(to_street, d);
				on_street = on_street || (dx == 0 && dy == 0);
			} else {
				to_other = min(to_other, d);
			}
		}
	}
	return on_street ? -to_other : to_street;
}

// Smooth minimum: a round fillet of about k where the two shapes meet.
float smin(float a, float b, float k) {
	float h = max(k - abs(a - b), 0.0) / k;
	return min(a, b) - h * h * k * 0.25;
}

void fragment() {
	vec2 p = world_pos.xz;
	// This point's tile, and its data (zero off the map, e.g. the outskirts' roads).
	ivec2 cell = ivec2(floor(p / tile_size));
	vec2 tile_centre = (vec2(cell) + 0.5) * tile_size;
	bool on_map = cell.x >= 0 && cell.y >= 0 && cell.x < int(map_tiles.x) && cell.y < int(map_tiles.y);
	vec4 dyn = on_map ? texelFetch(tile_dyn, cell, 0) : vec4(0.0);
	float char_amount = dyn.r;
	float heat = dyn.g;
	float oil = dyn.b;
	float zebra = dyn.a;
	vec4 road_edges = on_map ? texelFetch(tile_road, cell, 0) : vec4(0.0);
	vec4 stop_edges = on_map ? texelFetch(tile_stop, cell, 0) : vec4(0.0);
	vec4 deco = on_map ? texelFetch(tile_deco, cell, 0) : vec4(0.0);
	vec4 walk_edges = on_map ? texelFetch(tile_walk, cell, 0) : vec4(0.0);
	vec4 corners = on_map ? texelFetch(tile_corner, cell, 0) : vec4(0.0);
	// Distance from the kerb (metres, + on the sidewalk side): the straight sidewalk edges, then
	// the rounded corners. Below zero on a yard or lot tile: the road rounds into its corner.
	bool walks = dot(walk_edges, vec4(1.0)) > 0.5;
	float wd = walks ? walk_dist(p - tile_centre, walk_edges) : 1e3;
	bool round_walk = false;  // the sidewalk round a bend's outer side reaches in here
	bool in_bend = false;     // near a rounded kerb: its edge line follows the curve
	vec4 drop_lines = vec4(0.0);  // this tile's straight edge lines the curve replaces
	for (int k = 0; k < 4; k++) {
		bool so;
		bool oo;
		float c = round_kerb(p, tile_centre, k, corners[k], so, oo);
		if (c < 1e2) {
			in_bend = true;
			drop_lines[k % 2 == 0 ? 0 : 1] = 1.0;
			drop_lines[k < 2 ? 2 : 3] = 1.0;
			if (so) {
				wd = round_walk ? min(wd, c) : c;
				round_walk = true;
			}
		}
	}
	// A turning circle's oval kerb, joined smoothly to the straight kerbs of the streets leading in.
	vec4 circ = on_map ? texelFetch(tile_circle, cell, 0) : vec4(0.0);
	if (circ.z < 0.0) {
		wd = min(wd, -ellipse_dist(p - tile_centre - circ.xy, -circ.zw));
	} else if (circ.z > 0.0) {
		// Round a turning circle: the streets and the oval, joined smoothly; the same shape on every
		// tile, so the kerb and its edge line run on across them. (No sidewalk on a street leading in.)
		wd = smin(street_dist(p), ellipse_dist(p - tile_centre - circ.xy, abs(circ.zw)), 1.2);
		round_walk = circ.w > 0.0;
		in_bend = true;
		if (kind == 0) {
			drop_lines = vec4(1.0);
		}
	}
	for (int k = 0; k < 4; k++) {
		bool so;
		bool oo;
		float c = round_kerb(p, tile_centre, k, corners[k], so, oo);
		// (Where a bend's sidewalk reaches in, a block's corner rounds only its own tile.)
		if (c < 1e2 && !so && (oo || !round_walk)) {
			wd = min(wd, c);
		}
	}
	// How fast wd changes per metre: below 1 in a smooth join's fillet, where a line drawn by wd
	// alone would spread out (screen derivatives, taken here outside any branch).
	float wd_rate = clamp(length(vec2(dFdx(wd), dFdy(wd))) / max(length(vec2(length(dFdx(p)), length(dFdy(p)))) * 0.7071, 1e-5), 0.2, 1.0);
	int look = (wd < 0.0) ? 0 : kind;
	float path_in = 0.0;  // metres into a field path from its ragged edge
	if (deco.w > 3.5) {
		float td = street_dist(p);
		if (circ.z < 0.0) {
			td = -ellipse_dist(p - tile_centre - circ.xy, -circ.zw);
		} else if (circ.z > 0.0) {
			td = smin(td, ellipse_dist(p - tile_centre - circ.xy, abs(circ.zw)), 1.2);
		}
		path_in = -td - 0.35 + (n(p * 0.5) - 0.5) * 0.7;
		look = path_in > 0.0 ? 3 : 1;
		wd = 1e3;  // no sidewalk
		walks = false;
		round_walk = false;
	}
	vec3 col;
	float rough = 0.9;
	if (look == 1) {
		// Grass: soft large-scale colour variation only; detail comes from the tufts and trees.
		float patches = n(p * 0.04);
		float mid = n(p * 0.15 + 1.7);
		col = mix(grass_a, grass_b, smoothstep(0.35, 0.65, patches));
		col *= 0.93 + 0.1 * mid;
	} else if (look == 3) {
		// Field path: packed earth, two darker wheel ruts and a strip of grass between them.
		float grain = n(p * 1.8);
		col = srgb(mix(vec3(0.5, 0.38, 0.25), vec3(0.62, 0.49, 0.33), grain * 0.6 + 0.4 * n(p * 0.3)));
		col *= 1.0 - 0.18 * smoothstep(0.35, 0.0, abs(path_in - 0.75));
		col *= 1.0 - 0.2 * step(0.965, hash(floor(p * 6.0)));  // pebbles
		vec3 green = mix(grass_a, grass_b, smoothstep(0.35, 0.65, n(p * 0.04)));
		col = mix(col, green, smoothstep(1.2, 1.35, path_in + (grain - 0.5) * 0.3) * step(abs(circ.z), 0.01));
		col = mix(green, col, smoothstep(0.0, 0.12, path_in));
		rough = 0.95;
	} else if (look == 0 && deco.w > 0.5 && deco.w < 2.5) {
		// The station's practice yard: pale concrete slabs (1 m), hosed-down damp patches.
		vec2 l = (p - tile_centre) / tile_size;
		float grain = n(p * 2.2);
		col = srgb(vec3(0.66, 0.65, 0.62)) * (0.92 + 0.1 * grain);
		col *= 0.9 + 0.1 * n(p * 0.25 + 3.1);
		vec2 f = abs(fract(p) - 0.5);
		float joint = smoothstep(0.47, 0.49, max(f.x, f.y));
		col *= 1.0 - 0.22 * joint;
		float damp = smoothstep(0.55, 0.7, n(p * 0.45 + 7.7));
		col *= 1.0 - 0.18 * damp;
		rough = mix(0.85, 0.45, damp);
		if (deco.w > 1.5) {
			// Keep-clear band just inside the sidewalk that runs across the yard's mouth:
			// diagonal yellow and black stripes.
			float band = smoothstep(-0.16, -0.14, l.x) * step(l.x, -0.01);
			float stripe = step(0.5, fract((p.x + p.y) * 2.0));
			vec3 hatch = mix(srgb(vec3(0.12)), srgb(vec3(0.95, 0.75, 0.1)), stripe);
			col = mix(col, hatch, band * (0.85 + 0.15 * grain));
		}
	} else if (look == 0) {
		// Road looks blend into each other: style_map (road_style.gd, blurred, one texel per
		// tile) gives each point its suburb (r) and old-town (g) share. City is dark and
		// crisp; suburb warmer with patches, cracks, faded paint and leaves; old town is
		// cobbles, which end in a ragged edge with a tar seam where asphalt was laid over them.
		float park = step(2.5, deco.w);  // a parking lot: plain city asphalt
		vec2 sw = texture(style_map, p / (tile_size * map_tiles)).rg * (1.0 - park);
		float ragged = sw.g + (n(p * 0.7 + 2.3) - 0.5) * 0.55 - park;
		// Whole stones only: each cobble is in or out by the edge at its centre.
		float joint;
		vec2 sc;
		vec3 cob = cobbles(p, joint, sc);
		float ragged_c = texture(style_map, sc / (tile_size * map_tiles)).g * (1.0 - park) + (n(sc * 0.7 + 2.3) - 0.5) * 0.55 - park;
		float ob = step(0.5, ragged_c);  // on the cobbles
		float sub = clamp(sw.r, 0.0, 1.0);
		float grain = n(p * 1.6);
		float wear = n(p * 0.12);
		float crack = smoothstep(mix(0.02, 0.026, sub), 0.0, abs(n(p * 0.35) - 0.5));
		vec2 l = (p - tile_centre) / tile_size;  // -0.5..0.5 across the tile
		float th = hash(floor(tile_centre * 0.5 + 0.25));
		float th2 = hash(floor(tile_centre * 0.5 + 0.25) + 17.3);
		col = mix(road_a, road_b, grain * 0.6);
		col *= 0.85 + 0.25 * wear;
		col *= mix(vec3(1.0), vec3(1.35, 1.25, 1.12), sub);
		col *= 1.0 + 0.22 * park;
		// Tar patches: darker, smoother rectangles where the road was dug up.
		if (th > 0.55) {
			vec2 pc = vec2(th2 - 0.5, fract(th2 * 7.0) - 0.5) * 0.35;
			vec2 ps = vec2(0.14 + 0.16 * fract(th * 13.0), 0.12 + 0.14 * fract(th2 * 5.0));
			vec2 dd = abs(l - pc) - ps;
			float tar = 1.0 - smoothstep(-0.01, 0.01, max(dd.x, dd.y));
			col = mix(col, col * 0.72, tar * smoothstep(0.3, 0.7, sub));
		}
		col *= 1.0 - crack * mix(0.4, 0.45, sub);
		rough = 0.75 - wear * 0.25;
		// Asphalt just outside the stones: a dark tar seam where it was laid against them.
		col *= 1.0 - 0.25 * (1.0 - ob) * smoothstep(0.455, 0.5, ragged);
		if (ob > 0.0) {
			col = mix(col, cob * (0.92 + 0.12 * wear), ob);
			rough = mix(rough, 0.8 + joint * 0.15, ob);
		}
		// Manhole cover now and then, in the middle of the lane.
		if (th2 < 0.07 && park < 0.5) {
			float r = length(l - vec2(th - 0.5, 0.0) * 0.3) * tile_size;
			float cover = smoothstep(0.31, 0.29, r);
			float rim = smoothstep(0.03, 0.0, abs(r - 0.28));
			float grid_l = step(0.5, fract((p.x + p.y) * 6.0)) * 0.12;
			col = mix(col, srgb(vec3(0.17, 0.165, 0.16)) * (0.9 + grid_l), cover);
			col = mix(col, srgb(vec3(0.3, 0.3, 0.3)), rim * cover);
			rough = mix(rough, 0.9, cover);
		}
		// Road markings, worn by the asphalt grain (old town: only the junction marks).
		float m = 0.0;
		// Round a rounded kerb the edge line follows the curve instead of the tile's edges.
		vec4 re = road_edges * (vec4(1.0) - drop_lines * step(1.5, road_edges) * step(road_edges, vec4(2.5)));
		m = max(m, edge_mark(re.x, 0.5 - l.x, p.y));
		m = max(m, edge_mark(re.y, 0.5 + l.x, p.y));
		m = max(m, edge_mark(re.z, 0.5 - l.y, p.x));
		m = max(m, edge_mark(re.w, 0.5 + l.y, p.x));
		if (in_bend && park < 0.5) {
			m = max(m, smoothstep(0.09, 0.08, abs(wd + 0.14) / wd_rate));
		}
		m *= 1.0 - ob;  // no lane paint on cobbles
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
		if (dot(deco.yz, deco.yz) > 0.5) {
			vec2 ad = deco.yz;
			m = max(m, arrow_mark(dot(l, ad), dot(l, vec2(-ad.y, ad.x))));
		}
		float fade = mix(1.0, 0.6 * smoothstep(0.15, 0.6, n(p * 0.9 + 4.0)) + 0.25, sub) * mix(1.0, 0.8, ob);
		m *= (0.75 + 0.25 * grain) * fade;
		col = mix(col, paint, m);
		rough = mix(rough, 0.6, m);
		// Fallen leaves on suburb roads, gathered towards the kerbs.
		if (sub > 0.05) {
			float lf = hash(floor(p * 7.0));
			float kerb_d = min(0.5 - abs(l.x), 0.5 - abs(l.y));
			float leaf = step(0.994 - 0.02 * smoothstep(0.12, 0.0, kerb_d), lf) * step(0.5, n(p * 0.3 + 9.0));
			vec3 lc = srgb(mix(vec3(0.75, 0.38, 0.1), vec3(0.85, 0.62, 0.15), fract(lf * 31.0)));
			col = mix(col, lc, leaf * 0.9 * smoothstep(0.2, 0.8, sub) * (1.0 - ob));
		}
	} else {
		// Concrete lot: blotchy slab with a subtle 1m tile grid.
		float blot = n(p * 0.25);
		vec2 g = abs(fract(p) - 0.5);
		float seam = smoothstep(0.48, 0.5, max(g.x, g.y));
		col = mix(lot_a, lot_b, blot) * (1.0 - seam * 0.25);
	}
	// Sidewalk: square paving slabs, a pale kerb stone at the road and a soft edge to the yard.
	float on_walk = 0.0;
	// (The station's practice yard has one too, across its mouth.)
	if ((((look != 0 || (deco.w > 0.5 && deco.w < 2.5)) && walks) || round_walk) && wd >= 0.0) {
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
	if (kind == 1 && look == 1 && deco.x > 49.5) {
		// Field: earth, darker in the furrows between the rows of crops (vegetation.gd).
		float ridge = abs(fract((p.x - tile_centre.x) * 2.0) - 0.5) * 2.0;  // 1 in the furrow
		vec3 soil = srgb(mix(vec3(0.42, 0.3, 0.19), vec3(0.52, 0.39, 0.25), n(p * 1.4)));
		col = soil * (1.0 - 0.35 * smoothstep(0.45, 0.95, ridge));
		rough = 0.95;
	} else if (kind == 1 && look == 1 && deco.x > 9.5 && on_walk < 0.5) {
		// Path from a front door: from the tile's middle to the sides it runs to.
		int bits = int(deco.x + 0.5);
		bool earth = bits >= 30;
		bits -= earth ? 30 : 10;
		vec2 l = p - tile_centre;
		float d = 1e3;
		if ((bits & 1) != 0) d = min(d, max(abs(l.y), -l.x));
		if ((bits & 2) != 0) d = min(d, max(abs(l.y), l.x));
		if ((bits & 4) != 0) d = min(d, max(abs(l.x), -l.y));
		if ((bits & 8) != 0) d = min(d, max(abs(l.x), l.y));
		if (earth) {
			d += (n(p * 0.9) - 0.5) * 0.25;
			vec3 soil = srgb(mix(vec3(0.5, 0.38, 0.25), vec3(0.62, 0.49, 0.33), n(p * 1.8)));
			col = mix(col, soil, smoothstep(0.5, 0.4, d));
			rough = 0.95;
		} else if (d < 0.45) {
			vec2 slab = abs(fract(p * 2.0) - 0.5);
			vec3 pc = mix(pave_a, pave_b, n(floor(p * 2.0) * 0.37 + 0.5)) * (0.95 + 0.08 * n(p * 1.3));
			pc *= 1.0 - 0.25 * smoothstep(0.44, 0.49, max(slab.x, slab.y));
			col = pc * (1.0 - 0.3 * smoothstep(0.4, 0.45, d));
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
	// Rain: soaked ground is darker; hard ground turns glossy and holds puddles.
	if (ground_wet > 0.001) {
		bool hard = look != 1 || on_walk > 0.5;
		col *= mix(1.0, hard ? 0.62 : 0.8, ground_wet);
		if (hard) {
			rough = mix(rough, 0.32, ground_wet);
			// Puddles in the dips: world-space noise, more along the kerbs, growing with the wetness.
			vec2 l = (p - tile_centre) / tile_size;
			float kerb_d = min(0.5 - abs(l.x), 0.5 - abs(l.y));
			float dip = n(p * 0.06 + 5.3) * 0.9 + n(p * 0.3 + 1.9) * 0.1;
			dip += (look == 0 && on_walk < 0.5) ? 0.08 * smoothstep(0.25, 0.0, kerb_d) : -0.1;
			float th = mix(1.0, 0.74, smoothstep(0.15, 1.0, ground_wet));
			// Water depth 0..1: no hard edge; the road just gets wetter towards the middle, where the
			// water is deep enough to mirror the sky. The road (and its paint) shows through it.
			float puddle = smoothstep(th - 0.05, th + 0.1, dip) * (1.0 - scorch);
			if (puddle > 0.0) {
				float deep = puddle * puddle;
				// Where it is deep the water's own colour (dark blue-grey) takes over from the road.
				col *= mix(1.0, 0.6, puddle);
				col = mix(col, srgb(vec3(0.16, 0.2, 0.25)) * 0.5, deep * 0.55);
				rough = mix(rough, 0.04, smoothstep(0.0, 0.6, puddle));
				metal = max(metal, 0.12 * deep);
				// Small wind waves on the water and raindrop rings while it rains (the rings fade out
				// when zoomed far out, where a pixel would cover a whole ring).
				vec2 slope = water_waves(noise_texture, p, 0.12) * smoothstep(0.2, 0.7, puddle);
				vec3 rp = water_drops(p) * rain_now * smoothstep(0.3, 0.8, puddle) * water_detail(p);
				slope += rp.xy;
				NORMAL = water_normal(slope, VIEW_MATRIX);
				float fres = water_fresnel(NORMAL, VIEW);
				emit += (sky_tint.rgb * (0.12 + 0.6 * fres) + vec3(0.01, 0.012, 0.015)) * deep * (1.0 + 1.5 * rp.z);
				col += srgb(vec3(0.35, 0.38, 0.42)) * 0.2 * rp.z;  // the rings catch the light
			}
		}
	}
	ALBEDO = (col) * cloud_shade(world_pos.xz);
	ROUGHNESS = rough;
	METALLIC = metal;
	EMISSION = emit;
}
