extends RefCounted
## Draws a town with an uneven street plan, as map rows in the fire_grid.gd MAP format: blocks of
## different sizes, streets that end at a junction, in a bend or in a turning circle, corner blocks
## left out, country roads out of town and a farm on one side.
##
## The station park's block lies near the middle. The four roads round it each run on past it at one
## end only (a pinwheel), which leaves four areas. Each area is split by streets until its blocks are
## small enough, so streets rarely line up across a junction.
##   CityPlan.new().draw(7331, Vector2i(0, 1)) -> Array[String], the farm to the south
##
## One mark is new: ':' a field of crops (a yard).

const FireGrid = preload("res://scripts/core/fire_grid.gd")

const CITY := Vector2i(50, 50)
const MARGIN := 7        # tiles of countryside round the city
const FARM_DEPTH := 22   # ... on the farm's side
const ROAD := 2
const MIN_BLOCK := Vector2i(6, 5)
const ONE_WAYS := 2      # one-way streets in a town, at most
const EDGE_HOUSES := 14  # loose houses along the outer side of the edge streets
const DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

var rng := RandomNumberGenerator.new()
var size := Vector2i.ZERO
var city := Rect2i()
var station := Rect2i()
var farm_dir := Vector2i.ZERO
var g: Array = []                  # rows of characters
var blocks: Array[Rect2i] = []
var dropped := {}                  # index in blocks -> true: left out, countryside
var hospital := -1                 # index in blocks
var lanes: Array[Rect2i] = []      # one-way streets, one tile wide
var rounds: Array[Vector2i] = []   # roundabouts: the crossing's first tile
var stamp: Array = []
var farmyard := Rect2i()


## The map rows. `park` holds the station park's rows. An empty array: no good plan in `tries` attempts.
func draw(seed_value: int, farm_side: Vector2i, park: Array, tries := 60) -> Array:
	stamp = park
	farm_dir = farm_side
	for k in tries:
		rng.seed = hash([seed_value, k])
		var rows := _attempt()
		if not rows.is_empty():
			return rows
	return []


func _attempt() -> Array:
	var before := Vector2i(MARGIN, MARGIN)
	var after := before
	if farm_dir.x < 0 or farm_dir.y < 0:
		before = Vector2i(FARM_DEPTH if farm_dir.x < 0 else MARGIN, FARM_DEPTH if farm_dir.y < 0 else MARGIN)
	else:
		after = Vector2i(FARM_DEPTH if farm_dir.x > 0 else MARGIN, FARM_DEPTH if farm_dir.y > 0 else MARGIN)
	size = before + CITY + after
	city = Rect2i(before, CITY)
	g.clear()
	for y in size.y:
		var row := []
		row.resize(size.x)
		row.fill(",")
		g.append(row)
	blocks.clear()
	dropped.clear()
	lanes.clear()
	rounds.clear()
	hospital = -1
	_streets()
	if not _pick_hospital():
		return []
	_drop_blocks()
	_trim_streets()
	_mark_streets()
	if not _street_ends():
		return []
	for k in blocks.size():
		if not dropped.has(k):
			_fill(k)
	for y in station.size.y:
		for x in station.size.x:
			_put(station.position + Vector2i(x, y), (stamp[y] as String)[x])
	_edge_houses()
	_hydrants()
	var rows: Array = []
	for row: Array in g:
		rows.append("".join(row))
	return rows if connected() else []


# ---------------------------------------------------------------- streets and blocks

func at(c: Vector2i) -> String:
	return g[c.y][c.x] if c.x >= 0 and c.y >= 0 and c.x < size.x and c.y < size.y else ""


func _put(c: Vector2i, ch: String) -> void:
	if c.x >= 0 and c.y >= 0 and c.x < size.x and c.y < size.y:
		g[c.y][c.x] = ch


func _rect(r: Rect2i, ch: String) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			_put(Vector2i(x, y), ch)


func _streets() -> void:
	var sw: int = (stamp[0] as String).length()
	var sh: int = stamp.size()
	var free := city.size - Vector2i(sw, sh)
	station = Rect2i(city.position + Vector2i(rng.randi_range(free.x * 2 / 5, free.x * 3 / 5),
		rng.randi_range(free.y * 2 / 5, free.y * 3 / 5)), Vector2i(sw, sh))
	var x0 := station.position.x - ROAD
	var x1 := station.end.x + ROAD
	var y0 := station.position.y - ROAD
	var y1 := station.end.y + ROAD
	var c0 := city.position
	var c1 := city.end
	# The pinwheel: which way round the four roads run on.
	var areas: Array[Rect2i] = []
	if rng.randf() < 0.5:
		areas = [_box(x0 + ROAD, c0.y, c1.x, y0), _box(x1, y0 + ROAD, c1.x, c1.y),
			_box(c0.x, y1, x1 - ROAD, c1.y), _box(c0.x, c0.y, x0, y1 - ROAD)]
	else:
		areas = [_box(c0.x, c0.y, x1 - ROAD, y0), _box(x1, c0.y, c1.x, y1 - ROAD),
			_box(x0 + ROAD, y1, c1.x, c1.y), _box(c0.x, y0 + ROAD, x0, c1.y)]
	_rect(city, ".")
	areas.sort_custom(func(p: Rect2i, q: Rect2i) -> bool: return p.get_area() > q.get_area())
	for a in areas:
		_split(a)
	for b in blocks:
		_rect(b, ",")
	_rect(station, "p")


static func _box(x0: int, y0: int, x1: int, y1: int) -> Rect2i:
	return Rect2i(x0, y0, x1 - x0, y1 - y0)


## Split area `r` by a street, and both halves again, until the blocks are small enough. An area
## `by_lane`, beside a one-way street, is a block as it is: no street may end at a one-way street.
func _split(r: Rect2i, by_lane := false) -> void:
	if by_lane:
		blocks.append(r)
		return
	var can_x := r.size.x >= MIN_BLOCK.x * 2 + ROAD
	var can_y := r.size.y >= MIN_BLOCK.y * 2 + ROAD
	var want_x := can_x and r.size.x > rng.randi_range(8, 13)
	var want_y := can_y and r.size.y > rng.randi_range(6, 10)
	if not want_x and not want_y:
		blocks.append(r)
		return
	if rounds.is_empty() and r.size.x >= MIN_BLOCK.x * 2 + ROAD + 2 and r.size.y >= MIN_BLOCK.y * 2 + ROAD + 2:
		_split_round(r)
		return
	var along_x := want_x
	if want_x and want_y:
		along_x = rng.randf() < float(r.size.x) / (r.size.x + r.size.y * 1.25)
	# A one-way street needs a two-lane street at both ends, so neither may be the city's edge.
	var inside := r.position.y > city.position.y and r.end.y < city.end.y if along_x \
		else r.position.x > city.position.x and r.end.x < city.end.x
	var wide := ROAD
	if inside and lanes.size() < ONE_WAYS and rng.randf() < 0.6:
		wide = 1
	if along_x:
		var x := rng.randi_range(MIN_BLOCK.x, r.size.x - MIN_BLOCK.x - wide)
		if wide == 1:
			lanes.append(Rect2i(r.position + Vector2i(x, 0), Vector2i(1, r.size.y)))
		_split(Rect2i(r.position, Vector2i(x, r.size.y)), wide == 1)
		_split(Rect2i(r.position + Vector2i(x + wide, 0), Vector2i(r.size.x - x - wide, r.size.y)), wide == 1)
	else:
		var y := rng.randi_range(MIN_BLOCK.y, r.size.y - MIN_BLOCK.y - wide)
		if wide == 1:
			lanes.append(Rect2i(r.position + Vector2i(0, y), Vector2i(r.size.x, 1)))
		_split(Rect2i(r.position, Vector2i(r.size.x, y)), wide == 1)
		_split(Rect2i(r.position + Vector2i(0, y + wide), Vector2i(r.size.x, r.size.y - y - wide)), wide == 1)


## Two streets that cross in area `r`, with a roundabout on the crossing.
func _split_round(r: Rect2i) -> void:
	var x := rng.randi_range(MIN_BLOCK.x + 1, r.size.x - MIN_BLOCK.x - ROAD - 1)
	var y := rng.randi_range(MIN_BLOCK.y + 1, r.size.y - MIN_BLOCK.y - ROAD - 1)
	rounds.append(r.position + Vector2i(x, y))
	var right := r.size.x - x - ROAD
	var below := r.size.y - y - ROAD
	_split(Rect2i(r.position, Vector2i(x, y)))
	_split(Rect2i(r.position + Vector2i(x + ROAD, 0), Vector2i(right, y)))
	_split(Rect2i(r.position + Vector2i(0, y + ROAD), Vector2i(x, below)))
	_split(Rect2i(r.position + Vector2i(x + ROAD, y + ROAD), Vector2i(right, below)))


## The one-way marks, and the roundabouts where all four streets are still there.
func _mark_streets() -> void:
	for l in lanes:
		var c := l.get_center()
		if at(c) == ".":
			_put(c, ("^" if rng.randf() < 0.5 else "_") if l.size.y > 1 else ("<" if rng.randf() < 0.5 else ">"))
	for c in rounds:
		var whole := true
		for d in DIRS:
			for k in ROAD:
				var side := Vector2i(d.y, d.x).abs() * k
				var from := c + side + (d if d.x + d.y > 0 else Vector2i.ZERO)
				whole = whole and at(from + d * 2) == "." and at(from + d * 3) == "."
		if whole:
			_rect(Rect2i(c - Vector2i.ONE, Vector2i(4, 4)), "@")
			_rect(Rect2i(c, Vector2i(2, 2)), "*")


## The sides of the city block k lies on.
func _outer_sides(k: int) -> Array[Vector2i]:
	var b := blocks[k]
	var out: Array[Vector2i] = []
	if b.end.x == city.end.x:
		out.append(Vector2i(1, 0))
	if b.position.x == city.position.x:
		out.append(Vector2i(-1, 0))
	if b.end.y == city.end.y:
		out.append(Vector2i(0, 1))
	if b.position.y == city.position.y:
		out.append(Vector2i(0, -1))
	return out


## The hospital's bays open east onto a street, like the station's; it lies well away from the station.
func _pick_hospital() -> bool:
	var fits: Array[int] = []
	for k in blocks.size():
		var b := blocks[k]
		var mid := b.get_center() - station.get_center()
		var by_lane := false
		for l in lanes:
			by_lane = by_lane or b.grow(3).intersects(l)
		for c in rounds:
			by_lane = by_lane or b.grow(2).has_point(c)
		if not by_lane and _outer_sides(k).is_empty() and b.size.x >= 6 and b.size.y >= 5 and absi(mid.x) + absi(mid.y) >= 14:
			fits.append(k)
	if fits.is_empty():
		return false
	hospital = fits[rng.randi() % fits.size()]
	return true


## Corner blocks and a few others at the edge stay countryside, so the city has no straight outline.
func _drop_blocks() -> void:
	var corners := 0
	for k in blocks.size():
		var sides := _outer_sides(k).size()
		if sides >= 2 and (corners < 3 or rng.randf() < 0.5):
			dropped[k] = true
			corners += 1
		elif sides == 1 and rng.randf() < 0.22:
			dropped[k] = true


## Streets that no block needs any more go back to grass.
func _trim_streets() -> void:
	var need := {}
	for k in blocks.size():
		if dropped.has(k):
			continue
		var b := blocks[k].grow(ROAD)
		for y in range(b.position.y, b.end.y):
			for x in range(b.position.x, b.end.x):
				need[Vector2i(x, y)] = true
	var s := station.grow(ROAD)
	for y in range(s.position.y, s.end.y):
		for x in range(s.position.x, s.end.x):
			need[Vector2i(x, y)] = true
	for y in size.y:
		for x in size.x:
			if g[y][x] == "." and not need.has(Vector2i(x, y)):
				g[y][x] = ","


# ---------------------------------------------------------------- where streets leave the city

## Every street that reaches the city's edge goes on as a country road, turns along the edge to the
## next street, or ends in a turning circle.
func _street_ends() -> bool:
	var exits := 0
	for d in DIRS:
		var ends := _ends(d)
		if ends.is_empty():
			if d == farm_dir:
				return false
			continue
		# One country road a side, the farm's near the middle of its side.
		var out := rng.randi() % ends.size()
		if d == farm_dir:
			var mid := _along(city.get_center(), d)
			for k in ends.size():
				if absi(ends[k] - mid) < absi(ends[out] - mid):
					out = k
			if not _farm(ends[out]):
				return false
		else:
			_country_road(ends[out], d)
		exits += 1
		var used := {out: true}
		for k in ends.size():
			if used.has(k):
				continue
			var gap := ends[k + 1] - ends[k] if k + 1 < ends.size() else 0
			if k + 1 < ends.size() and not used.has(k + 1) and gap <= 16 and rng.randf() < 0.65:
				_strip(d, 0, ends[k], ROAD, gap + ROAD, ".")
				used[k + 1] = true
			elif not _circle(d, ends[k]):
				return false
			used[k] = true
	return exits >= 3


## The position of c along the city's side d.
static func _along(c: Vector2i, d: Vector2i) -> int:
	return c.y if d.x != 0 else c.x


## The tile `out` tiles past the city's edge on side d, at `along`.
func _past(d: Vector2i, out: int, along: int) -> Vector2i:
	if d.x > 0:
		return Vector2i(city.end.x + out, along)
	if d.x < 0:
		return Vector2i(city.position.x - 1 - out, along)
	if d.y > 0:
		return Vector2i(along, city.end.y + out)
	return Vector2i(along, city.position.y - 1 - out)


## Fill `depth` x `length` tiles past side d, from `out` outward and from `along` on.
func _strip(d: Vector2i, out: int, along: int, depth: int, length: int, ch: String) -> void:
	for o in depth:
		for a in length:
			_put(_past(d, out + o, along + a), ch)


## Where streets (two tiles wide) reach the city's edge on side d: their first tile's place along it.
func _ends(d: Vector2i) -> Array[int]:
	var out: Array[int] = []
	var from := _along(city.position, d)
	var to := _along(city.end, d)
	var a := from
	while a < to - 1:
		if at(_past(d, -1, a)) == "." and at(_past(d, -1, a + 1)) == ".":
			out.append(a)
			a += ROAD
		a += 1
	return out


## Side d is countryside from `along` - `pad` on, `length` tiles, `depth` deep.
func _open(d: Vector2i, out: int, along: int, depth: int, length: int) -> bool:
	for o in depth:
		for a in length:
			if at(_past(d, out + o, along + a)) != ",":
				return false
	return true


func _circle(d: Vector2i, along: int) -> bool:
	if not _open(d, 0, along - 2, 5, ROAD + 4):
		return false
	_strip(d, 0, along - 1, 4, 4, "@")
	_strip(d, 1, along, 2, 2, "*")
	return true


## A road from the street's end to the map's edge, with two bends on the way where there is room.
func _country_road(along: int, d: Vector2i) -> void:
	var shift := rng.randi_range(4, 7) * (1 if rng.randf() < 0.5 else -1)
	var a := along + shift
	if a < _along(city.position, d) or a > _along(city.end, d) - ROAD:
		a = along - shift
	if not _open(d, 0, mini(a, along) - 1, MARGIN, absi(a - along) + ROAD + 2):
		_strip(d, 0, along, MARGIN, ROAD, ".")
		return
	_strip(d, 0, along, 3, ROAD, ".")
	_strip(d, 2, mini(a, along), ROAD, absi(a - along) + ROAD, ".")
	_strip(d, 2, a, MARGIN - 2, ROAD, ".")


# ---------------------------------------------------------------- the farm

## The farm's road runs on from the street's end past the farm to the map's edge. A lane off it ends in
## the farmyard's turning circle, with the farm buildings round it and two ponds: there are no
## hydrants out here. Fields lie round the farm.
func _farm(along: int) -> bool:
	var lo := _along(city.position, farm_dir)
	var hi := _along(city.end, farm_dir)
	# The road bends away from the side the farm is on, which leaves room for the farmyard.
	var up := along - lo > hi - along
	var side := -1 if up else 1           # the farm lies this way along the city's edge
	var road := along - side * 5
	_strip(farm_dir, 0, along, 4, ROAD, ".")
	_strip(farm_dir, 2, mini(road, along), ROAD, absi(road - along) + ROAD, ".")
	_strip(farm_dir, 2, road, FARM_DEPTH - 2, ROAD, ".")
	var lane := 11                         # how far out the farm lane leaves the road
	var first := road + ROAD if side > 0 else road - 1
	for k in 5:
		_put(_past(farm_dir, lane, first + side * k), ".")
		_put(_past(farm_dir, lane + 1, first + side * k), ".")
	var ring := first + side * 5
	_side_box(lane - 1, ring, side, 4, 4, "@")
	_side_box(lane, ring + side, side, 2, 2, "*")
	_side_box(lane + 4, ring - side, side, 4, 5, "B")      # barn, beside the ring
	_side_box(lane + 5, first + side, side, 2, 2, "W")     # fire pond, between the road and the barn
	_side_box(lane + 1, ring + side * 5, side, 4, 3, "A")  # stable, past the ring
	_side_box(lane - 5, ring, side, 3, 3, "a")             # farmhouse
	_side_box(lane - 3, ring + side * 4, side, 3, 3, "W")  # pond
	_side_box(lane - 5, ring - side * 3, side, 3, 2, ";")  # kitchen garden
	var p := _past(farm_dir, lane - 5, road)
	farmyard = Rect2i(p, Vector2i.ONE).expand(_past(farm_dir, lane + 7, ring + side * 8))
	var ok := true
	for a in [ring + side * 8, road]:
		ok = ok and a > 2 and a < (size.y if farm_dir.x != 0 else size.x) - 3
	_fields()
	return ok


## `depth` tiles outward from `out`, `length` tiles from `along` on in direction `side`.
func _side_box(out: int, along: int, side: int, depth: int, length: int, ch: String) -> void:
	for o in depth:
		for a in length:
			_put(_past(farm_dir, out + o, along + side * a), ch)


## Crops in patches of different sizes over the farm's land, a strip of grass between them.
func _fields() -> void:
	var total := size.y if farm_dir.x != 0 else size.x
	for k in 400:
		var depth := rng.randi_range(4, 9)
		var length := rng.randi_range(5, 12)
		var out := rng.randi_range(3, FARM_DEPTH - depth - 1)
		var along := rng.randi_range(1, total - length - 1)
		if _open(farm_dir, out - 1, along - 1, depth + 2, length + 2):
			_strip(farm_dir, out, along, depth, length, ":")


# ---------------------------------------------------------------- what stands on a block

func _fill(k: int) -> void:
	var b := blocks[k]
	var streets: Array[Vector2i] = []
	for d in DIRS:
		if _street_side(b, d):
			streets.append(d)
	if k == hospital:
		var y := b.position.y + (b.size.y - 4) / 2
		_rect(Rect2i(b.end.x - 3, y, 3, 4), "+")
		_houses(Rect2i(b.position, Vector2i(b.size.x - 4, b.size.y)), streets.filter(func(d: Vector2i) -> bool: return d.x <= 0))
		return
	var kind := rng.randf()
	var roomy := b.size.x >= 7 and b.size.y >= 6
	if roomy and not _has("~"):
		_lake(b)
	elif kind < 0.2 and _shops(b, streets):
		pass
	elif kind < 0.42 and b.size.x >= 6:
		_apartments(b)
	else:
		_houses(b, streets)
	var built := false
	for y in range(b.position.y, b.end.y):
		for x in range(b.position.x, b.end.x):
			built = built or not g[y][x] in [",", ";", "@"]
	if not built:
		_apartments(b)
	for y in range(b.position.y, b.end.y):
		for x in range(b.position.x, b.end.x):
			if g[y][x] == "," and rng.randf() < 0.3:
				g[y][x] = ";"


func _has(ch: String) -> bool:
	for row: Array in g:
		if row.has(ch):
			return true
	return false


## A street runs along all of block b's side d.
func _street_side(b: Rect2i, d: Vector2i) -> bool:
	for t in (b.size.y if d.x != 0 else b.size.x):
		if not at(_edge(b, d, t, -1)) in [".", "@", "<", ">", "^", "_"]:
			return false
	return true


## ... and has two lanes, no roundabout.
func _two_lanes(b: Rect2i, d: Vector2i) -> bool:
	for t in (b.size.y if d.x != 0 else b.size.x):
		if at(_edge(b, d, t, -1)) != "." or at(_edge(b, d, t, -2)) != ".":
			return false
	return true


## The tile `into` deep in block b from side d (-1: just outside it), `t` along that side.
static func _edge(b: Rect2i, d: Vector2i, t: int, into: int) -> Vector2i:
	if d.x > 0:
		return Vector2i(b.end.x - 1 - into, b.position.y + t)
	if d.x < 0:
		return Vector2i(b.position.x + into, b.position.y + t)
	if d.y > 0:
		return Vector2i(b.position.x + t, b.end.y - 1 - into)
	return Vector2i(b.position.x + t, b.position.y + into)


func _lake(b: Rect2i) -> void:
	var r := b.grow(-1)
	r = r.grow_individual(-rng.randi_range(0, 1), -rng.randi_range(0, 1), 0, 0)
	r.size = Vector2i(mini(r.size.x, 7), mini(r.size.y, 5))
	_rect(r, "~")
	for c: Vector2i in [r.position, r.end - Vector2i.ONE, Vector2i(r.position.x, r.end.y - 1), Vector2i(r.end.x - 1, r.position.y)]:
		if rng.randf() < 0.75:
			_put(c, ";")


## A shop with its parking lot on the street; houses along the other side of a deep block.
func _shops(b: Rect2i, streets: Array[Vector2i]) -> bool:
	var fronts := streets.filter(func(d: Vector2i) -> bool: return d.y != 0 and _two_lanes(b, d))
	if fronts.is_empty() or b.size.y < 5:
		return false
	var d: Vector2i = fronts[rng.randi() % fronts.size()]
	var x := rng.randi_range(1, b.size.x - 5)
	var deep := 3 if b.size.y >= 6 else 2
	for t in 4:
		for o in b.size.y:
			if at(_edge(b, d, x + t, o)) != ",":
				return false
	for t in 4:
		for o in 3:
			_put(_edge(b, d, x + t, o), "%")
		for o in deep:
			_put(_edge(b, d, x + t, 3 + o), "Q")
	_name(_edge(b, d, x, 3), true)
	if b.size.y >= 9 and streets.has(-d):
		_row(b, -d, 0, b.size.x, 2)
	return true


func _apartments(b: Rect2i) -> void:
	var x := b.position.x + 1
	while x + 3 < b.end.x + 1:
		var w := rng.randi_range(3, 4)
		if x + w > b.end.x:
			break
		var hgt := mini(b.size.y - 2, rng.randi_range(3, 4))
		var y := b.position.y + rng.randi_range(1, b.size.y - hgt - 1)
		var box := Rect2i(x, y, w, hgt)
		if _clear(box):
			_rect(box, "Q")
			_name(Vector2i(x, y), true)
		x += w + rng.randi_range(2, 3)


func _clear(r: Rect2i) -> bool:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if not at(Vector2i(x, y)) in [",", ";"]:
				return false
	return true


## Loose houses facing the city from the outer side of its edge streets and along the country roads.
func _edge_houses() -> void:
	var land := Rect2i(Vector2i.ONE, size - Vector2i(2, 2))
	var n := 0
	for k in 3000:
		if n >= EDGE_HOUSES:
			return
		var c := Vector2i(rng.randi_range(2, size.x - 5), rng.randi_range(2, size.y - 5))
		var r := Rect2i(c, Vector2i(rng.randi_range(2, 3), 2) if rng.randf() < 0.5 else Vector2i(2, rng.randi_range(2, 3)))
		if city.has_point(r.get_center()) and _in_block(r) or not land.encloses(r) or not _clear(r) or near_farm(r):
			continue
		var fronts := 0
		var ok := true
		for d in DIRS:
			var len := r.size.y if d.x != 0 else r.size.x
			var road := 0
			for t in len:
				road += int(at(_edge(r, d, t, -1)) == ".")
				ok = ok and (at(_edge(r, d, t, -1)) == "." or at(_edge(r, d, t, -1)) == ",")
			ok = ok and (road == 0 or road == len)
			fronts += int(road == len)
		for y in range(r.position.y - 2, r.end.y + 2):
			for x in range(r.position.x - 2, r.end.x + 2):
				ok = ok and at(Vector2i(x, y)) in [",", ";", ".", ":", ""]
		if ok and fronts == 1:
			_rect(r, "Q")
			_name(r.position, false)
			n += 1


func _in_block(r: Rect2i) -> bool:
	for k in blocks.size():
		if not dropped.has(k) and blocks[k].intersects(r):
			return true
	return station.intersects(r)


## Within a few tiles of the farmyard.
func near_farm(r: Rect2i) -> bool:
	return farmyard.grow(3).intersects(r)


## Houses with their fronts to the block's streets, gardens behind them.
func _houses(b: Rect2i, streets: Array) -> void:
	var top := streets.has(Vector2i(0, -1))
	var bottom := streets.has(Vector2i(0, 1))
	if top:
		_row(b, Vector2i(0, -1), 0, b.size.x, 3 if b.size.y >= 8 else 2)
	if bottom and (not top or b.size.y >= 5):
		_row(b, Vector2i(0, 1), 0, b.size.x, 2)
	var from := 4 if top else 0
	var to := b.size.y - (3 if bottom else 0)
	if to - from >= 2:
		for d in [Vector2i(-1, 0), Vector2i(1, 0)]:
			if streets.has(d):
				_row(b, d, from, to, 2)


## A row of houses along side d of block b, between `from` and `to` along it.
func _row(b: Rect2i, d: Vector2i, from: int, to: int, max_deep: int) -> void:
	var t := from + rng.randi_range(0, 1)
	while t + 2 <= to:
		var w := 3 if t + 3 <= to and rng.randf() < 0.4 else 2
		var deep := rng.randi_range(2, max_deep)
		var clear := true
		for a in range(-1, w + 1):
			for o in deep + 1:
				var c := _edge(b, d, t + a, o)
				clear = clear and (at(c) in [",", ";"] or not b.has_point(c))
		if not clear:
			t += 1
			continue
		for a in w:
			for o in deep:
				_put(_edge(b, d, t + a, o), "Q")
		_name(_edge(b, d, t, 0), false)
		t += w
		if t + 1 <= to and rng.randf() < 0.45:
			var g0 := _edge(b, d, t, 0)
			var g1 := _edge(b, d, t, 1)
			if at(g0) in [",", ";"] and at(g1) in [",", ";"]:
				_put(g0, "G")
				_put(g1, "G")
				t += 1
		t += 1


## Give the building of 'Q' tiles at c a letter that none of the buildings round it has.
func _name(c: Vector2i, big: bool) -> void:
	var part: Array[Vector2i] = [c]
	var seen := {c: true}
	var near := {}
	var k := 0
	while k < part.size():
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				var n := part[k] + Vector2i(dx, dy)
				if at(n) != "Q":
					near[at(n)] = true
				elif absi(dx) + absi(dy) == 1 and not seen.has(n):
					seen[n] = true
					part.append(n)
		k += 1
	var letters := "ABCDEFIJKLMNOPRTUVXYZ" if big else "abcdefghijlmnoqrstuvwxyz123456789"
	var first := rng.randi() % letters.length()
	for l in letters.length():
		var ch := letters[(first + l) % letters.length()]
		if not near.has(ch):
			for t in part:
				_put(t, ch)
			return


# ---------------------------------------------------------------- hydrants and checks

## A hydrant on the street beside most blocks, never in a junction. (None at the farm.)
func _hydrants() -> void:
	for k in blocks.size():
		if dropped.has(k) or rng.randf() > 0.75:
			continue
		var b := blocks[k]
		var d := DIRS[rng.randi() % 4]
		var t := rng.randi_range(1, (b.size.y if d.x != 0 else b.size.x) - 2)
		var c := _edge(b, d, t, -1)
		var ok := at(c) == "."
		for n in DIRS:
			ok = ok and not at(c + n) in ["H", "S", "+", "#", "=", "%", "@", "G"]
		if ok and _street_side(b, d):
			_put(c, "H")


## All streets form one network.
func connected() -> bool:
	var streets := {}
	for y in size.y:
		for x in size.x:
			if g[y][x] in [".", "H", "@"]:
				streets[Vector2i(x, y)] = true
	var q: Array[Vector2i] = [streets.keys()[0]]
	var seen := {q[0]: true}
	while not q.is_empty():
		var c: Vector2i = q.pop_back()
		for d in DIRS:
			if streets.has(c + d) and not seen.has(c + d):
				seen[c + d] = true
				q.append(c + d)
	return seen.size() == streets.size()

## Stretches of street (junction to junction, or to a dead end or the map's edge) without a building
## of their own within FRONT tiles: a street like that leads to nothing. A building counts for one
## stretch only, and a shop only for the street its parking lot opens onto. [tiles] per stretch.
## Bends and turning circles belong to their street; a roundabout is a junction.
const FRONT := 3


static func bare_streets(grid) -> Array:
	var crossing := {}
	for part: Dictionary in _groups(grid, func(c: Vector2i) -> bool: return grid.circle_set.has(c) or grid.is_junction(c)):
		if part.arms >= 3:
			crossing.merge(part.tiles)
	var shop_road := {}  # building at a parking lot -> the street tile before the lot's mouth
	for lot: Dictionary in grid.park_lots:
		for c: Vector2i in grid.park_set:
			if grid.lot_at(c) == lot:
				for d: Vector2i in grid.DIRS:
					if grid.in_bounds(c + d) and grid.bld[grid.idx(c + d)] >= 0:
						shop_road[grid.bld[grid.idx(c + d)]] = lot.road
	var streets: Array = _groups(grid, func(c: Vector2i) -> bool: return not crossing.has(c)).filter(
		func(part: Dictionary) -> bool: return part.tiles.size() >= 6)
	var fronts: Array = streets.map(func(part: Dictionary) -> Array:
		var on := {}
		for c: Vector2i in part.tiles:
			for b: int in _fronted(grid, c):
				if not shop_road.has(b) or part.tiles.has(shop_road[b]):
					on[b] = true
		return on.keys())
	var owner := {}  # building -> the stretch it counts for
	var out: Array = []
	for k in streets.size():
		if not _claim(k, fronts, owner, {}):
			out.append(streets[k].tiles.keys())
	return out


## Stretch k gets a building of its own, if need be one whose stretch can take another.
static func _claim(k: int, fronts: Array, owner: Dictionary, asked: Dictionary) -> bool:
	for b: int in fronts[k]:
		if asked.has(b):
			continue
		asked[b] = true
		if not owner.has(b) or _claim(owner[b], fronts, owner, asked):
			owner[b] = k
			return true
	return false


## The connected groups of street tiles for which `want` holds: {tiles, arms}, arms being the
## number of streets that leave the group.
static func _groups(grid, want: Callable) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seen := {}
	for i in grid.mat.size():
		var c: Vector2i = grid.cell_of(i)
		if seen.has(c) or not grid.is_street(c) or not want.call(c):
			continue
		var tiles := {c: true}
		var queue: Array[Vector2i] = [c]
		var leave := {}
		while not queue.is_empty():
			var t: Vector2i = queue.pop_back()
			for d: Vector2i in grid.DIRS:
				var n := t + d
				if not grid.is_street(n) or tiles.has(n):
					continue
				if want.call(n):
					tiles[n] = true
					queue.append(n)
				else:
					leave[n] = true
		seen.merge(tiles)
		var arms := 0
		while not leave.is_empty():  # the two lanes of a street are one arm
			arms += 1
			var lanes: Array = [leave.keys()[0]]
			while not lanes.is_empty():
				var n: Vector2i = lanes.pop_back()
				if leave.erase(n):
					for d: Vector2i in grid.DIRS:
						lanes.append(n + d)
		out.append({"tiles": tiles, "arms": arms})
	return out


## The buildings beside street tile c with only yard between (the station is -2, the hospital -3).
static func _fronted(grid, c: Vector2i) -> Array[int]:
	var out: Array[int] = []
	for d: Vector2i in grid.DIRS:
		for k in range(1, FRONT + 1):
			var n := c + d * k
			if not grid.in_bounds(n) or grid.is_street(n):
				break
			var b: int = grid.bld[grid.idx(n)]
			if b < 0:
				b = -2 if grid.station_set.has(n) else (-3 if grid.hospital_set.has(n) else -1)
			if b != -1:
				out.append(b)
				break
	return out
