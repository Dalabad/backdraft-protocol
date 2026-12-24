extends RefCounted
## Districts to play in: Elm Park (elm_park.gd), Maple Hill (villages, maple_hill.gd)
## and a random map (new streets with every throw of the dice: a city, villages or both).
## Generated towns come from city_plan.gd and village_plan.gd. The square town (FireGrid.MAP) lends
## them its station park (station_park): the station's block merges with the blocks above, below and
## behind it into one big block with a park inside.
##   Districts.layout("random", 48213) -> Array[String] in the fire_grid MAP format

const FireGrid = preload("res://scripts/core/fire_grid.gd")
const HydrantPlan = preload("res://scripts/core/hydrant_plan.gd")
const ElmPark = preload("res://scripts/core/elm_park.gd")
const MapleHill = preload("res://scripts/core/maple_hill.gd")
const CityPlan = preload("res://scripts/core/city_plan.gd")
const VillagePlan = preload("res://scripts/core/village_plan.gd")

const LIST := [
	{"id": "elm", "name": "district.elm", "icon": "map"},
	{"id": "maple", "name": "district.maple", "icon": "map"},
	{"id": "random", "name": "district.random", "icon": "dice"},
]
## Block grid of the MAP: 6 x 6 tile blocks between two-lane roads.
const BLOCK_X := [2, 10, 18, 26, 34, 42]
const BLOCK_Y := [2, 9, 16, 23, 30, 37, 44]
const BLOCK_W := 6
## The station park in the square town, which every generated town gets.
const PARK := Rect2i(10, 16, 14, 19)


static func info(id: String) -> Dictionary:
	for d in LIST:
		if d.id == id:
			return d
	return LIST[0]


static func block_h(by: int) -> int:
	return 4 if by == BLOCK_Y.size() - 1 else 5


static var _fixed := {}  # id -> map rows of the square town, once built
static var _made := {}   # seed -> map rows of the last random maps (the card shows one, then the shift starts)
static var _tasks := {}  # seed -> worker thread task drawing it
static var _lock := Mutex.new()
const KEEP_MADE := 4


## The map rows for district `id`; `seed_value` picks the random city's streets.
## "square" is the square town itself: most tests are written for it, nobody can pick it.
static func layout(id: String, seed_value := 0) -> Array:
	if _fixed.has(id):
		return _fixed[id]
	if id == "elm":
		return ElmPark.MAP
	if id == "maple":
		return MapleHill.MAP
	if id == "random":
		if not ready(seed_value):
			prepare(seed_value)
			WorkerThreadPool.wait_for_task_completion(_tasks[seed_value])
			_tasks.erase(seed_value)
		_lock.lock()
		var made: Array = _made[seed_value]
		_lock.unlock()
		return made
	var rows: Array = HydrantPlan.complete(station_park(FireGrid.deepen_garages(FireGrid.widen_narrow_houses(FireGrid.MAP))))
	rows.make_read_only()
	_fixed[id] = rows
	return rows


## The random map of this seed is drawn: layout() returns at once.
static func ready(seed_value: int) -> bool:
	_lock.lock()
	var there := _made.has(seed_value)
	_lock.unlock()
	return there


## Draws the random map of this seed on another thread; ready() tells when it is there.
static func prepare(seed_value: int) -> void:
	if ready(seed_value) or _tasks.has(seed_value):
		return
	for s: int in _tasks.keys():
		if WorkerThreadPool.is_task_completed(_tasks[s]):
			WorkerThreadPool.wait_for_task_completion(_tasks[s])
			_tasks.erase(s)
	layout("square")  # (the station park comes from it: built here, not on two threads)
	_tasks[seed_value] = WorkerThreadPool.add_task(_make.bind(seed_value))


static func _make(seed_value: int) -> void:
	var rows := draw(kind_of(seed_value), seed_value)
	rows.make_read_only()
	_lock.lock()
	while _made.size() >= KEEP_MADE:
		_made.erase(_made.keys()[0])
	_made[seed_value] = rows
	_lock.unlock()


## How a generated town is built: one city, a small city with villages round it, or villages only.
const KINDS := ["city", "mixed", "villages"]
const DRAW_TRIES := 40

static var last_try := 0  # how many drawings the last town took


## The town is made of villages only: nothing in it is built higher than two floors.
static func is_villages(id: String, seed_value: int) -> bool:
	return id == "maple" or id == "random" and kind_of(seed_value) == "villages"


## The dice of a random map: every kind equally often.
static func kind_of(seed_value: int) -> String:
	return KINDS[posmod(hash([seed_value, "kind"]), KINDS.size())]


## The map rows of a generated town; the first drawing that passes every check (city_plan.gd finish).
static func draw(kind: String, seed_value: int) -> Array:
	var park: Array = []
	for row: String in layout("square").slice(PARK.position.y, PARK.end.y):
		park.append(row.substr(PARK.position.x, PARK.size.x))
	for k in DRAW_TRIES:
		last_try = k
		var plan: CityPlan = VillagePlan.new() if kind == "villages" else CityPlan.new()
		plan.with_villages = kind == "mixed"
		var side := Vector2i(1, 0) if posmod(hash([seed_value, k, "farm"]), 2) == 0 else Vector2i(-1, 0)
		if plan.draw(hash([seed_value, k]), side, park).is_empty():
			continue
		var rows := plan.finish()
		if not rows.is_empty():
			return rows
	push_warning("no %s for seed %d" % [kind, seed_value])
	return ElmPark.MAP.duplicate()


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
			elif ch == "&":
				c = Color(0.3, 0.55, 0.28)  # woods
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
