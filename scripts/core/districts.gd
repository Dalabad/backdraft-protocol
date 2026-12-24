extends RefCounted
## Districts to play in: Elm Park (elm_park.gd), Maple Hill (a generated city that is always
## the same) and a random city (new streets every shift).
## Generated cities reuse the square town (FireGrid.MAP): the same street grid, every other
## block shuffled and mirrored, the fire station and the hospital in central blocks, and a
## hydrant on the kerb beside most blocks (never inside a junction).
## They then get their station park (station_park): the station's block merges with
## the blocks above, below and behind it into one big block with a park inside. Last come the
## hydrants still missing for every building to have water (hydrant_plan.gd).
##   Districts.layout("random", 48213) -> Array[String] in the fire_grid MAP format

const FireGrid = preload("res://scripts/core/fire_grid.gd")
const HydrantPlan = preload("res://scripts/core/hydrant_plan.gd")
const ElmPark = preload("res://scripts/core/elm_park.gd")

const LIST := [
	{"id": "elm", "name": "district.elm", "icon": "map"},
	{"id": "maple", "name": "district.maple", "icon": "map", "seed": 7331},
	{"id": "random", "name": "district.random", "icon": "dice"},
]
## Block grid of the MAP: 6 x 6 tile blocks between two-lane roads.
const BLOCK_X := [2, 10, 18, 26, 34, 42]
const BLOCK_Y := [2, 9, 16, 23, 30, 37, 44]
const BLOCK_W := 6
const HYDRANT_CHANCE := 0.75
## The station and hospital keep this many tiles from a one-way mark (their blocks).
const ONE_WAY_LOT_GAP := 3


static func info(id: String) -> Dictionary:
	for d in LIST:
		if d.id == id:
			return d
	return LIST[0]


static func block_h(by: int) -> int:
	return 4 if by == BLOCK_Y.size() - 1 else 5


static var _fixed := {}  # id -> map rows of the towns that never change, once built


## The map rows for district `id`; `seed_value` picks the random city's streets.
## "square" is the square town itself: most tests are written for it, nobody can pick it.
static func layout(id: String, seed_value := 0) -> Array:
	if _fixed.has(id):
		return _fixed[id]
	if id == "elm":
		return ElmPark.MAP
	var rows: Array = FireGrid.MAP
	match id:
		"maple":
			rows = generate(int(info("maple").seed))
		"random":
			rows = generate(seed_value)
	rows = HydrantPlan.complete(station_park(FireGrid.deepen_garages(FireGrid.widen_narrow_houses(rows))))
	if id != "random":
		rows.make_read_only()
		_fixed[id] = rows
	return rows


static func _block(rows: Array, bx: int, by: int) -> Array[String]:
	var out: Array[String] = []
	for y in range(BLOCK_Y[by], BLOCK_Y[by] + block_h(by)):
		out.append((rows[y] as String).substr(BLOCK_X[bx], BLOCK_W))
	return out


static func generate(seed_value: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var src: Array = FireGrid.MAP
	# Elm Park's blocks by kind: the station's, the hospital's and the rest (5 and 4 rows).
	var station: Array[String] = []
	var hospital: Array[String] = []
	var pool5: Array = []
	var pool4: Array = []
	for by in BLOCK_Y.size():
		for bx in BLOCK_X.size():
			var b := _block(src, bx, by)
			for y in b.size():  # turning circles stay where the streets have them
				b[y] = b[y].replace("@", ",")
			var joined := "".join(b)
			if "S" in joined:
				station = b
			elif "+" in joined:
				hospital = b
			elif b.size() == 5:
				pool5.append(b)
			else:
				pool4.append(b)
	# Streets only: every block cleared, no hydrants yet.
	var grid: Array = []
	for row: String in src:
		grid.append(row.replace("H", ".").split(""))
	for by in BLOCK_Y.size():
		for bx in BLOCK_X.size():
			for y in block_h(by):
				for x in BLOCK_W:
					grid[BLOCK_Y[by] + y][BLOCK_X[bx] + x] = ","
	# Station and hospital in different central blocks, at least two blocks apart, not
	# beside a one-way street or a turning circle.
	# The station's park block (its own block, the blocks above, below and behind) keeps clear
	# of one-way streets and turning circles too, and the hospital stays outside it.
	var central: Array[Vector2i] = []
	for by in range(1, BLOCK_Y.size() - 2):
		for bx in range(1, BLOCK_X.size() - 1):
			if not _by_one_way(src, bx, by):
				central.append(Vector2i(bx, by))
	var sites: Array[Vector2i] = central.filter(func(b: Vector2i) -> bool:
		for p in park_blocks(b):
			if _by_one_way(src, p.x, p.y) or not _circle_cells(src, p.x, p.y).is_empty():
				return false
		return true)
	var st: Vector2i = sites[rng.randi_range(0, sites.size() - 1)]
	var hs := st
	while park_blocks(st).has(hs) or absi(hs.x - st.x) + absi(hs.y - st.y) < 2:
		hs = central[rng.randi_range(0, central.size() - 1)]
	_shuffle(pool5, rng)
	_shuffle(pool4, rng)
	var n5 := 0
	var n4 := 0
	for by in BLOCK_Y.size():
		for bx in BLOCK_X.size():
			var at := Vector2i(bx, by)
			var b: Array[String]
			if at == st:
				b = station  # never mirrored: its bays open east onto the road
			elif at == hs:
				b = hospital
			elif block_h(by) == 5:
				b = _fit(pool5, n5, _circle_cells(src, bx, by), rng)
				n5 += 1
			else:
				b = _fit(pool4, n4, _circle_cells(src, bx, by), rng)
				n4 += 1
			for y in b.size():
				for x in BLOCK_W:
					grid[BLOCK_Y[by] + y][BLOCK_X[bx] + x] = b[y][x]
			for c in _circle_cells(src, bx, by):
				grid[BLOCK_Y[by] + c.y][BLOCK_X[bx] + c.x] = "@"
			if rng.randf() < HYDRANT_CHANCE:
				_hydrant(grid, bx, by, rng)
	var out: Array = []
	for r: PackedStringArray in grid:
		out.append("".join(r))
	return out


## Block (bx, by) borders one of Elm Park's one-way streets (one lane wide: no room for
## the station's or hospital's bays) or a turning circle (it takes part of the block).
static func _by_one_way(src: Array, bx: int, by: int) -> bool:
	var box := Rect2i(BLOCK_X[bx], BLOCK_Y[by], BLOCK_W, block_h(by)).grow(ONE_WAY_LOT_GAP)
	for y in src.size():
		var row: String = src[y]
		for x in row.length():
			if (FireGrid.ONE_WAY_MARKS.has(row[x]) or row[x] == "@") and box.has_point(Vector2i(x, y)):
				return true
	return false


## Cells of block (bx, by), block-local, that belong to a turning circle in `src`.
static func _circle_cells(src: Array, bx: int, by: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for y in block_h(by):
		for x in BLOCK_W:
			if (src[BLOCK_Y[by] + y] as String)[BLOCK_X[bx] + x] == "@":
				out.append(Vector2i(x, y))
	return out


## The next block from `pool` (from index n on), mirrored at random; beside a turning
## circle the first one (in any mirroring) with only yard where the circle's road goes.
static func _fit(pool: Array, n: int, keep: Array[Vector2i], rng: RandomNumberGenerator) -> Array[String]:
	var first := _mirror(pool[n % pool.size()], rng)
	if keep.is_empty():
		return first
	for k in pool.size():
		var b: Array[String] = pool[(n + k) % pool.size()]
		for v in [first if k == 0 else b, _flip(b, true, false), _flip(b, false, true), _flip(b, true, true), b]:
			var ok := true
			for c in keep:
				ok = ok and (v[c.y] as String)[c.x] in [",", ";"]
			if ok:
				return v
	var empty: Array[String] = []  # (never on the stock map: some block always fits)
	for row: String in first:
		empty.append(",".repeat(row.length()))
	return empty


static func _flip(b: Array[String], lr: bool, tb: bool) -> Array[String]:
	var out: Array[String] = b.duplicate()
	if lr:
		for k in out.size():
			out[k] = out[k].reverse()
	if tb:
		out.reverse()
	return out


static func _shuffle(a: Array, rng: RandomNumberGenerator) -> void:
	for k in range(a.size() - 1, 0, -1):
		var j := rng.randi_range(0, k)
		var t = a[k]
		a[k] = a[j]
		a[j] = t


## Flip a block left-right and/or top-bottom (houses keep their garages beside them).
static func _mirror(b: Array[String], rng: RandomNumberGenerator) -> Array[String]:
	var out: Array[String] = b.duplicate()
	if rng.randf() < 0.5:
		for k in out.size():
			out[k] = out[k].reverse()
	if rng.randf() < 0.5:
		out.reverse()
	return out


## A hydrant on the kerb beside block (bx, by): a road tile touching the block, never
## in a junction (where a road row crosses a road column).
static func _hydrant(grid: Array, bx: int, by: int, rng: RandomNumberGenerator) -> void:
	var x0: int = BLOCK_X[bx]
	var y0: int = BLOCK_Y[by]
	var hgt := block_h(by)
	var cands: Array[Vector2i] = []
	for x in range(x0, x0 + BLOCK_W):
		cands.append(Vector2i(x, y0 - 1))
		cands.append(Vector2i(x, y0 + hgt))
	for y in range(y0, y0 + hgt):
		cands.append(Vector2i(x0 - 1, y))
		cands.append(Vector2i(x0 + BLOCK_W, y))
	_shuffle(cands, rng)
	for c in cands:
		if c.y < 0 or c.y >= grid.size() or c.x < 0 or c.x >= (grid[0] as PackedStringArray).size():
			continue
		if grid[c.y][c.x] != ".":
			continue
		# Not beside the station's or hospital's doors, nor next to another hydrant.
		var bad := false
		for d in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]:
			var nb: Vector2i = c + d
			if nb.y >= 0 and nb.y < grid.size() and nb.x >= 0 and nb.x < (grid[0] as PackedStringArray).size() \
					and grid[nb.y][nb.x] in ["S", "+", "#", "H", "=", "%"]:
				bad = true
		if not bad:
			grid[c.y][c.x] = "H"
			return


## Small top-down picture of a layout (for the district cards): one pixel per tile.
static func preview(rows: Array, scale := 3) -> ImageTexture:
	var h := rows.size()
	var w := (rows[0] as String).length()
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		var row: String = rows[y]
		for x in w:
			var ch := row[x]
			var c := Color(0.55, 0.78, 0.4)  # yard / houses' lots
			if ch == "." or ch == "@" or FireGrid.ONE_WAY_MARKS.has(ch):
				c = Color(0.36, 0.36, 0.4)
			elif ch == "H":
				c = Color(0.9, 0.15, 0.1)
			elif ch == ";":
				c = Color(0.62, 0.82, 0.45)
			elif ch == ":":
				c = Color(0.87, 0.77, 0.4)  # a field of crops
			elif ch == "-" or ch == "'":
				c = Color(0.6, 0.47, 0.32)  # a field path
			elif ch == "W" or ch == "~":
				c = Color(0.25, 0.55, 0.9)
			elif ch == "S" or ch == "#":
				c = Color(0.85, 0.12, 0.08)
			elif ch == "+":
				c = Color(0.98, 0.98, 0.98)
			elif ch == "=":
				c = Color(0.78, 0.76, 0.72)  # the station's concrete yard
			elif ch == "%":
				c = Color(0.46, 0.46, 0.5)  # a parking lot at the shops
			elif ch == "G":
				c = Color(0.6, 0.55, 0.5)
			elif ch == "p":
				c = Color(0.42, 0.72, 0.33)  # the station park
			elif ch == "k":
				c = Color(0.88, 0.85, 0.78)  # the paved path round the station
			elif ch != ",":
				c = Color(0.93, 0.85, 0.72) if ch == ch.to_upper() and not ch.is_valid_int() else Color(0.78, 0.38, 0.28)
			img.set_pixel(x, y, c)
	img.resize(w * scale, h * scale, Image.INTERPOLATE_NEAREST)
	return ImageTexture.create_from_image(img)


## The blocks that make up the station park round the station's block st: st, the blocks
## above and below it, and the three behind them (towards -X).
static func park_blocks(st: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for dx in [-1, 0]:
		for dy in [-1, 0, 1]:
			out.append(st + Vector2i(dx, dy))
	return out


## The station park: the station's block merges with the blocks above, below and behind it
## (park_blocks) into one big block. The roads between them go and, with every building
## that does not front one of the outer roads, become park ('p'); front yards along the
## outer roads stay. The station moves one tile in from its road: its lot one tile back,
## its yard one tile deeper, so a sidewalk runs across the yard's mouth. A paved path ('k')
## runs round the station's other three sides. A pond sits in the park. A station too near
## the map's edge for the park keeps its block as it is.
static func station_park(rows: Array) -> Array:
	var sx0 := -1
	var sy0 := -1
	var sy1 := -1
	for y in rows.size():
		var row: String = rows[y]
		for x in row.length():
			if row[x] == "S" or row[x] == "#":
				if sx0 < 0 or x < sx0:
					sx0 = x
				if sy0 < 0:
					sy0 = y
				sy1 = y
	var bx := BLOCK_X.find(sx0)
	var by := -1
	for k in BLOCK_Y.size():
		if sy0 >= BLOCK_Y[k] and sy0 < BLOCK_Y[k] + block_h(k):
			by = k
	if bx < 1 or by < 1 or by + 1 >= BLOCK_Y.size():
		return rows
	var x0: int = BLOCK_X[bx - 1]
	var x1: int = BLOCK_X[bx] + BLOCK_W - 1
	var y0: int = BLOCK_Y[by - 1]
	var y1: int = BLOCK_Y[by + 1] + block_h(by + 1) - 1
	var g: Array = []
	for row: String in rows:
		g.append(row.split(""))
	var on_ring := func(c: Vector2i) -> bool:
		return c.x == x0 or c.x == x1 or c.y == y0 or c.y == y1
	var in_station := func(c: Vector2i) -> bool:
		return c.x >= BLOCK_X[bx] and c.y >= BLOCK_Y[by] and c.y < BLOCK_Y[by] + block_h(by)
	# Buildings (a run of one letter or digit) stay when one of their tiles is on the outer
	# ring; their garages stay with them.
	var keep := {}
	var seen := {}
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var c := Vector2i(x, y)
			var ch: String = g[y][x]
			if seen.has(c) or not _is_building(ch) or in_station.call(c):
				continue
			var part: Array[Vector2i] = [c]
			seen[c] = true
			var stays := false
			var k := 0
			while k < part.size():
				var t: Vector2i = part[k]
				k += 1
				stays = stays or on_ring.call(t)
				for d in FireGrid.DIRS:
					var n: Vector2i = t + d
					if n.x >= x0 and n.x <= x1 and n.y >= y0 and n.y <= y1 and not seen.has(n) and g[n.y][n.x] == ch:
						seen[n] = true
						part.append(n)
			if stays:
				for t in part:
					keep[t] = true
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var c := Vector2i(x, y)
			if in_station.call(c):
				continue
			var ch: String = g[y][x]
			var ring_d := mini(mini(x - x0, x1 - x), mini(y - y0, y1 - y))
			if ch == "G":
				# A garage stays by its kept house only on the outer ring (or two deep, behind
				# the half on it), its door to the road; one further in would open onto the park.
				var by_kept := false
				var to_road: bool = on_ring.call(c)
				for d in FireGrid.DIRS:
					by_kept = by_kept or keep.has(c + d)
					to_road = to_road or (on_ring.call(c + d) and g[y + d.y][x + d.x] == "G")
				if not (by_kept and to_road):
					g[y][x] = "p"
			elif _is_building(ch):
				if not keep.has(c):
					g[y][x] = "p"
			elif ch in [",", ";", "W"]:
				if ring_d > 1:
					g[y][x] = "p"
			else:
				g[y][x] = "p"  # the roads between the old blocks
	# The station one tile in: lot one tile back, yard one tile deeper.
	for y in range(sy0, sy1 + 1):
		var lot: Array = g[y].slice(sx0, sx0 + 4)
		for k in 4:
			g[y][sx0 - 1 + k] = lot[k]
		for k in 3:
			g[y][sx0 + 3 + k] = "="
	for x in range(sx0 - 2, sx0 + 6):
		g[sy0 - 1][x] = "k"
		g[sy1 + 1][x] = "k"
	for y in range(sy0 - 1, sy1 + 2):
		g[y][sx0 - 2] = "k"
	_fill_ring(g, x0, x1, y0, y1)
	# A pond (2 x 2 tiles, one pool) in the park behind the station.
	var pond := Vector2i(x0 + 3, (sy0 + sy1) / 2 - 1)
	var quad: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]
	if quad.all(func(t: Vector2i) -> bool: return g[pond.y + t.y][pond.x + t.x] == "p"):
		for t in quad:
			g[pond.y + t.y][pond.x + t.x] = "W"
	var out: Array = []
	for r: PackedStringArray in g:
		out.append("".join(r))
	return out


## Houses (2 x 2 tiles) in the gaps along the station park's outer roads, so the streets
## round it keep their row of houses: one wherever two tiles of yard or park side by side,
## two deep from the road, are clear and a tile clear of the next building either side.
static func _fill_ring(g: Array, x0: int, x1: int, y0: int, y1: int) -> void:
	# [first edge tile, along the edge, into the block, edge length]
	var sides := [
		[Vector2i(x0, y0), Vector2i(1, 0), Vector2i(0, 1), x1 - x0 + 1],
		[Vector2i(x0, y1), Vector2i(1, 0), Vector2i(0, -1), x1 - x0 + 1],
		[Vector2i(x0, y0), Vector2i(0, 1), Vector2i(1, 0), y1 - y0 + 1],
		[Vector2i(x1, y0), Vector2i(0, 1), Vector2i(-1, 0), y1 - y0 + 1],
	]
	var at := func(c: Vector2i) -> String:
		if c.y < 0 or c.y >= g.size() or c.x < 0 or c.x >= (g[c.y] as PackedStringArray).size():
			return "."
		return g[c.y][c.x]
	var open := func(c: Vector2i) -> bool:
		return c.x >= x0 and c.x <= x1 and c.y >= y0 and c.y <= y1 and at.call(c) in [",", ";", "p"]
	var solid := func(c: Vector2i) -> bool:
		var ch: String = at.call(c)
		return _is_building(ch) or ch == "G"
	for sd: Array in sides:
		var o: Vector2i = sd[0]
		var a: Vector2i = sd[1]
		var inw: Vector2i = sd[2]
		var t := 0
		while t + 1 < int(sd[3]):
			var c: Vector2i = o + a * t
			var foot: Array[Vector2i] = [c, c + a, c + inw, c + a + inw]
			var fits: bool = not solid.call(c - a) and not solid.call(c + a * 2) \
				and not solid.call(c - a + inw) and not solid.call(c + a * 2 + inw)
			for f in foot:
				fits = fits and open.call(f)
			if not fits:
				t += 1
				continue
			var used := {}
			for f in foot:
				for d in FireGrid.DIRS:
					used[at.call(f + d)] = true
			var letter := ""
			for l in "abcdefghijlmnoqrstuvwxyz":
				if not used.has(l):
					letter = l
					break
			for f in foot:
				g[f.y][f.x] = letter
			t += 3


## A building tile in the MAP format: a letter or digit that is not one of the map's marks.
static func _is_building(ch: String) -> bool:
	return ch.length() == 1 and (ch.is_valid_int() or (ch.to_upper() != ch.to_lower())) \
		and not ch in ["G", "H", "S", "W", "p", "k"]
