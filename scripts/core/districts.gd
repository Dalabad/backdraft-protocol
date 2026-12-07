extends RefCounted
## Districts to play in: Elm Park (the hand-made map in fire_grid.gd), Maple Hill (a
## generated city that is always the same) and a random city (new streets every shift).
## Generated cities reuse Elm Park's blocks: the same street grid, every other block
## shuffled and mirrored, the fire station and the hospital in central blocks, and a
## hydrant on the kerb beside most blocks (never inside a junction).
##   Districts.layout("random", 48213) -> Array[String] in the fire_grid MAP format

const FireGrid = preload("res://scripts/core/fire_grid.gd")

const LIST := [
	{"id": "elm", "name": "Elm Park"},
	{"id": "maple", "name": "Maple Hill", "seed": 7331},
	{"id": "random", "name": "Random city"},
]
## Block grid of the MAP: 6 x 6 tile blocks between two-lane roads.
const BLOCK_X := [2, 10, 18, 26, 34, 42]
const BLOCK_Y := [2, 9, 16, 23, 30, 37, 44]
const BLOCK_W := 6
const HYDRANT_CHANCE := 0.75
## A one-way mark this close (tiles) to the station or hospital is dropped.
const ONE_WAY_LOT_GAP := 8


static func info(id: String) -> Dictionary:
	for d in LIST:
		if d.id == id:
			return d
	return LIST[0]


static func block_h(by: int) -> int:
	return 4 if by == BLOCK_Y.size() - 1 else 5


## The map rows for district `id`; `seed_value` picks the random city's streets.
static func layout(id: String, seed_value := 0) -> Array:
	match id:
		"maple":
			return generate(int(info("maple").seed))
		"random":
			return generate(seed_value)
	return FireGrid.MAP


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
	# Station and hospital in different central blocks, at least two blocks apart.
	var central: Array[Vector2i] = []
	for by in range(1, BLOCK_Y.size() - 2):
		for bx in range(1, BLOCK_X.size() - 1):
			central.append(Vector2i(bx, by))
	var st: Vector2i = central[rng.randi_range(0, central.size() - 1)]
	var hs := st
	while hs == st or absi(hs.x - st.x) + absi(hs.y - st.y) < 2:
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
				b = _mirror(pool5[n5 % pool5.size()], rng)
				n5 += 1
			else:
				b = _mirror(pool4[n4 % pool4.size()], rng)
				n4 += 1
			for y in b.size():
				for x in BLOCK_W:
					grid[BLOCK_Y[by] + y][BLOCK_X[bx] + x] = b[y][x]
			if rng.randf() < HYDRANT_CHANCE:
				_hydrant(grid, bx, by, rng)
	_drop_one_ways_near_lots(grid)
	var out: Array = []
	for r: PackedStringArray in grid:
		out.append("".join(r))
	return out


## One-way streets come with Elm Park's street grid. None beside the fire station or the
## hospital: their bays need the road both ways.
static func _drop_one_ways_near_lots(grid: Array) -> void:
	var lots: Array[Vector2i] = []
	for y in grid.size():
		for x in (grid[y] as PackedStringArray).size():
			if grid[y][x] in ["S", "+", "#"]:
				lots.append(Vector2i(x, y))
	for y in grid.size():
		for x in (grid[y] as PackedStringArray).size():
			if not FireGrid.ONE_WAY_MARKS.has(grid[y][x]):
				continue
			for t in lots:
				if maxi(absi(t.x - x), absi(t.y - y)) <= ONE_WAY_LOT_GAP:
					grid[y][x] = "."
					break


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
					and grid[nb.y][nb.x] in ["S", "+", "#", "H"]:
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
			if ch == "." or FireGrid.ONE_WAY_MARKS.has(ch):
				c = Color(0.36, 0.36, 0.4)
			elif ch == "H":
				c = Color(0.9, 0.15, 0.1)
			elif ch == ";":
				c = Color(0.62, 0.82, 0.45)
			elif ch == "W" or ch == "~":
				c = Color(0.25, 0.55, 0.9)
			elif ch == "S" or ch == "#":
				c = Color(0.85, 0.12, 0.08)
			elif ch == "+":
				c = Color(0.98, 0.98, 0.98)
			elif ch == "G":
				c = Color(0.6, 0.55, 0.5)
			elif ch != ",":
				c = Color(0.93, 0.85, 0.72) if ch == ch.to_upper() and not ch.is_valid_int() else Color(0.78, 0.38, 0.28)
			img.set_pixel(x, y, c)
	img.resize(w * scale, h * scale, Image.INTERPOLATE_NEAREST)
	return ImageTexture.create_from_image(img)
