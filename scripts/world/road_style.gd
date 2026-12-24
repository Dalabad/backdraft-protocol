extends RefCounted
## Road looks across the town (ground.gdshader reads them per tile):
##   CITY    dark smooth asphalt, bright paint, lane arrows before the junctions.
##   SUBURB  warmer, paler asphalt with tar patches and cracks, faded paint, fallen leaves.
##   OLD     cobblestones, no lane paint (stop lines and give-way marks stay).
## Each district mixes them: downtown (round the middle) is CITY, one corner quarter away
## from the fire station and hospital is the OLD town, the rest is SUBURB. Elm Park has
## a big downtown, Maple Hill a small one (it is mostly leafy suburb), and a random city
## rolls the size and picks the old town's corner from its seed.
##   var rs := RoadStyle.plan(game)  ->  {"style": PackedByteArray per tile, "arrows": {tile: dir},
##                                        "map": ImageTexture (blurred looks for the shader)}
## The shader blends the looks from "map", so they fade into each other over a few
## tiles instead of switching at a tile edge.

const D = preload("res://scripts/core/game_data.gd")

enum Style { CITY, SUBURB, OLD }

## One-way arrows: one on each lane every this many tiles.
const ONE_WAY_ARROW_EVERY := 3

## Per district: downtown radius (tiles from the middle), old-town quarter size in blocks
## from its corner (along x and y). The quarter ends just before the next road, so its
## edge runs along whole streets and never through a junction.
const LOOK := {
	"elm": {"core": 13.0, "old": Vector2i(2, 2)},
	"square": {"core": 13.0, "old": Vector2i(2, 2)},
	"maple": {"core": 7.0, "old": Vector2i(2, 3)},
	"random": {"core": 10.0, "old": Vector2i(2, 2)},
}


static func plan(game: Node) -> Dictionary:
	var grid = game.grid
	var look: Dictionary = LOOK.get(game.district, LOOK.elm).duplicate()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(int(game.city_seed)) ^ 0x5eed  # the same random city always gets the same look
	if game.district == "random":
		look.core = rng.randf_range(7.0, 14.0)
	# No old-town quarter on the debug test map: it has too few streets to hold one.
	# Where no streets run the whole map there are no quarters: the old town is the streets round a
	# one-way street instead.
	var quarters := _road_runs(_axis_lanes(grid, false, 0.9)).size() > 3 and _road_runs(_axis_lanes(grid, true, 0.9)).size() > 3
	var old_streets := {} if quarters or game.test_map else _old_streets(game)
	var corner := Vector2i(-1, -1) if game.test_map or not quarters else _old_corner(grid, look.old, rng, game.district == "random")
	var box := Rect2i() if corner.x < 0 and corner.y < 0 else _quarter_box(grid, corner, look.old)
	var mid: Vector2 = grid.middle()
	var style := PackedByteArray()
	style.resize(grid.w * grid.h)
	for i in style.size():
		var c: Vector2i = grid.cell_of(i)
		if corner.x >= 0 and box.has_point(c) or old_streets.has(c):
			style[i] = Style.OLD
		elif Vector2(c).distance_to(mid) <= look.core:
			style[i] = Style.CITY
		else:
			style[i] = Style.SUBURB
	# Lane arrows: straight ahead, two tiles before each junction a car can be held at,
	# on CITY and SUBURB roads (never on cobbles).
	var arrows := {}
	var tl = game.traffic_lights
	if tl != null:
		for j in tl.groups:
			if j.kind == tl.Kind.QUIET:
				continue
			for e in j.entries:
				var d: Vector2i = e[1]
				var t: Vector2i = e[0] - d * 2
				if grid.is_street(t) and not tl.group_at.has(t) and not tl.entry_at.has(t) \
						and grid.crossing(t) == 0 and style[grid.idx(t)] != Style.OLD:
					arrows[t] = d
	# One-way streets: an arrow on both lanes every few tiles, cobbles too (kids read
	# the arrows, not the signs).
	for ow in grid.one_ways:
		var d: Vector2i = ow.dir
		for t: Vector2i in ow.tiles:
			var along: int = t.x if d.x != 0 else t.y
			if posmod(along, ONE_WAY_ARROW_EVERY) == 1 and grid.crossing(t) == 0 \
					and (tl == null or not tl.entry_at.has(t)):
				arrows[t] = d
	return {"style": style, "arrows": arrows, "map": bake(grid, style)}


## One texel per tile: r = suburb share, g = old-town share (city is the rest). Tiles
## that are not road take their road neighbours' look, then everything is blurred
## BLUR_PASSES times, so the shader's linear filter blends looks over a few tiles.
const BLUR_PASSES := 2


static func bake(grid, style: PackedByteArray) -> ImageTexture:
	var n: int = grid.w * grid.h
	var sub := PackedFloat32Array()
	var old := PackedFloat32Array()
	var known := PackedByteArray()
	sub.resize(n)
	old.resize(n)
	known.resize(n)
	for i in n:
		if grid.mat[i] == D.Mat.ROAD:
			sub[i] = 1.0 if style[i] == Style.SUBURB else 0.0
			old[i] = 1.0 if style[i] == Style.OLD else 0.0
			known[i] = 1
	for _r in 3:  # grow the road looks into the blocks beside them
		var next := known.duplicate()
		for i in n:
			if known[i]:
				continue
			var c: Vector2i = grid.cell_of(i)
			var s_sum := 0.0
			var o_sum := 0.0
			var k := 0
			for d in grid.DIRS:
				var nb: Vector2i = c + d
				if grid.in_bounds(nb) and known[grid.idx(nb)]:
					s_sum += sub[grid.idx(nb)]
					o_sum += old[grid.idx(nb)]
					k += 1
			if k > 0:
				sub[i] = s_sum / k
				old[i] = o_sum / k
				next[i] = 1
		known = next
	for _b in BLUR_PASSES:
		sub = _blur(grid, sub)
		old = _blur(grid, old)
	var img := Image.create(grid.w, grid.h, false, Image.FORMAT_RGBA8)
	for i in n:
		var c: Vector2i = grid.cell_of(i)
		img.set_pixel(c.x, c.y, Color(sub[i], old[i], 0.0, 1.0))
	return ImageTexture.create_from_image(img)


static func _blur(grid, v: PackedFloat32Array) -> PackedFloat32Array:
	var out := v.duplicate()
	for y in grid.h:
		for x in grid.w:
			var sum := 0.0
			var k := 0
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var nx: int = x + dx
					var ny: int = y + dy
					if nx >= 0 and ny >= 0 and nx < grid.w and ny < grid.h:
						sum += v[ny * grid.w + nx]
						k += 1
			out[y * grid.w + x] = sum / k
	return out


## The old town of a town without quarters: whole stretches of street (junction to junction) round
## its first one-way street away from the station and hospital, {tile: true}. A junction belongs to
## it when every street at it does.
const OLD_RADIUS := 9.0


static func _old_streets(game: Node) -> Dictionary:
	var grid = game.grid
	var tl = game.traffic_lights
	var by_lot := func(c: Vector2i) -> bool:
		for y in range(-2, 3):
			for x in range(-2, 3):
				if grid.lot_set.has(c + Vector2i(x, y)):
					return true
		return false
	var middle := Vector2(-1, -1)
	for ow in grid.one_ways:
		if middle.x < 0 and not (ow.tiles as Array).any(by_lot):
			for t: Vector2i in ow.tiles:
				middle += Vector2(t) / (ow.tiles as Array).size()
			middle += Vector2.ONE
	if middle.x < 0:
		return {}
	var old := {}
	var seen := {}
	for i in grid.mat.size():
		var c: Vector2i = grid.cell_of(i)
		if seen.has(c) or not grid.is_street(c) or tl.group_at.has(c):
			continue
		var part: Array[Vector2i] = [c]
		seen[c] = true
		var k := 0
		var sum := Vector2.ZERO
		while k < part.size():
			sum += Vector2(part[k])
			for d in grid.DIRS:
				var n: Vector2i = part[k] + d
				if grid.is_street(n) and not seen.has(n) and not tl.group_at.has(n):
					seen[n] = true
					part.append(n)
			k += 1
		if (sum / part.size()).distance_to(middle) <= OLD_RADIUS and not part.any(by_lot):
			for t in part:
				old[t] = true
	for j in tl.groups:
		var all := true
		for t: Vector2i in j.tiles:
			for d in grid.DIRS:
				all = all and (not grid.is_street(t + d) or tl.group_at.has(t + d) or old.has(t + d))
		if all:
			for t in j.tiles:
				old[t] = true
	return old


## The old-town quarter at `corner`: `blocks` blocks along each side, up to (not
## including) the road after them.
static func _quarter_box(grid, corner: Vector2i, blocks: Vector2i) -> Rect2i:
	var xs := _road_runs(_axis_lanes(grid, false))
	var ys := _road_runs(_axis_lanes(grid, true))
	var x0 := 0
	var x1: int = grid.w
	var y0 := 0
	var y1: int = grid.h
	if corner.x == 0:
		x1 = xs[mini(blocks.x, xs.size() - 1)].x
	else:
		x0 = xs[maxi(xs.size() - 1 - blocks.x, 0)].y + 1
	if corner.y == 0:
		y1 = ys[mini(blocks.y, ys.size() - 1)].x
	else:
		y0 = ys[maxi(ys.size() - 1 - blocks.y, 0)].y + 1
	return Rect2i(x0, y0, x1 - x0, y1 - y0)


## Per row (along_x) or column: 1 where a road runs along at least `share` of it, else 0.
static func _axis_lanes(grid, along_x: bool, share := 0.5) -> PackedInt32Array:
	var n: int = grid.h if along_x else grid.w
	var m: int = grid.w if along_x else grid.h
	var out := PackedInt32Array()
	out.resize(n)
	for a in n:
		var k := 0
		for b in m:
			var c := Vector2i(b, a) if along_x else Vector2i(a, b)
			if (grid.lane_h(c) if along_x else grid.lane_v(c)) != 0:
				k += 1
		out[a] = 1 if k >= m * share else 0
	return out


## Roads along one axis as [first, last] index pairs (two-lane runs in the lane array).
static func _road_runs(lanes: PackedInt32Array) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var i := 0
	while i < lanes.size():
		if lanes[i] != 0:
			var j := i
			while j + 1 < lanes.size() and lanes[j + 1] != 0:
				j += 1
			out.append(Vector2i(i, j))
			i = j + 1
		else:
			i += 1
	return out


## The map corner for the old town: one whose quarter holds neither the fire station nor
## the hospital: the one with the one-way streets, else the farthest from the station
## (random cities pick any free one).
static func _old_corner(grid, size: Vector2i, rng: RandomNumberGenerator, random: bool) -> Vector2i:
	var free: Array[Vector2i] = []
	for corner in [Vector2i(0, 0), Vector2i(grid.w - 1, 0), Vector2i(0, grid.h - 1), Vector2i(grid.w - 1, grid.h - 1)]:
		var ok := true
		var box := _quarter_box(grid, corner, size)
		for t in grid.station_tiles + grid.hospital_tiles:
			if box.grow(1).has_point(t):
				ok = false
				break
		if ok:
			free.append(corner)
	if free.is_empty():
		return Vector2i(-1, -1)
	for corner in free:  # the narrow one-way streets belong to the old town
		var box := _quarter_box(grid, corner, size)
		for ow in grid.one_ways:  # the streets (circles are one-way too, but not narrow)
			for t: Vector2i in ow.tiles:
				if box.has_point(t):
					return corner
	if random:
		return free[rng.randi() % free.size()]
	var st: Vector2 = Vector2(grid.station_tiles[0]) if not grid.station_tiles.is_empty() else Vector2.ZERO
	free.sort_custom(func(a, b): return Vector2(a).distance_to(st) > Vector2(b).distance_to(st))
	return free[0]
