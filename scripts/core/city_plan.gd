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
const HydrantPlan = preload("res://scripts/core/hydrant_plan.gd")

const LAND := Vector2i(95, 80)
const CITY := Vector2i(50, 50)
const TOWN := Vector2i(40, 40)   # a small city with villages round it
const MARGIN := 15       # tiles of countryside round the city, more on the farm's side
const ROAD := 2
const MIN_BLOCK := Vector2i(6, 5)
const ONE_WAYS := 2      # one-way streets in a town, at most
const LONE_GAP := 7      # tiles between lone houses along a country road
## The farm, hanging below a street: the field path, its turning circle, farmhouse, barn, stable, two
## ponds and the footpath to the barn's door on the south side.
const FARM := [
	",,,,,;;;,,--,,,,,,",
	",,,,,;;;,,--,,,,,,",
	",,,,,;;;,,--,,,WW,",
	",,,,,,,,,,--,,,WW,",
	",,,,,;;;,,--,,,,,,",
	",,,,,,,,,,--,,bbbb",
	",,,,,aaa,@@@@,bbbb",
	",,,,,aaa,@**@,bbbb",
	",,,,,aaa,@**@,bbbb",
	",,,,,,,,,@@@@'bbbb",
	",,,,,,,WWW,,,'''',",
	",,,,,,,WWW,dddd,,,",
	",,,,,,,WWW,dddd,,,",
	",,,,,,,,,,,dddd,,,",
]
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
var with_villages := false         # a small city, villages on its country roads
var crossings: Array[Vector2i] = []  # their crossings' first tiles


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
	size = LAND
	var land := TOWN if with_villages else CITY
	var free := size - land
	city = Rect2i(free / 2, land)
	if not with_villages:
		city.position.x = MARGIN if farm_dir.x > 0 else free.x - MARGIN
	farmyard = Rect2i()
	crossings.clear()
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
	if not _street_ends() or _crowded():
		return []
	for k in blocks.size():
		if not dropped.has(k):
			_fill(k)
	for y in station.size.y:
		for x in station.size.x:
			_put(station.position + Vector2i(x, y), (stamp[y] as String)[x])
	if not place_farm():
		return []
	for n in crossings:
		_village_houses(Rect2i(n, Vector2i(2, 2)).grow_individual(12, 9, 12, 9), rng.randi_range(9, 12))
	_lone_houses(LONE_GAP)
	_big_lake()
	_woods(rng.randi_range(3, 5))
	_crops(rng.randi_range(8, 12))
	return _rows() if connected() else []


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
		if not by_lane and not _outer_sides(k).has(Vector2i(1, 0)) and b.size.x >= 6 and b.size.y >= 5 and absi(mid.x) + absi(mid.y) >= 14:
			fits.append(k)
	if fits.is_empty():
		return false
	hospital = fits[rng.randi() % fits.size()]
	return true


## Corner blocks and a few others at the edge stay countryside, so the city has no straight outline.
func _drop_blocks() -> void:
	var corners := 0
	for k in blocks.size():
		if k == hospital:
			continue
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


## A road from the street's end to the map's edge, with two bends on the way where there is room, and a
## village on it (with_villages; not on the farm's side).
func _country_road(along: int, d: Vector2i) -> void:
	var gap := maxi((size.x - city.size.x) if d.x != 0 else (size.y - city.size.y), 0)  # (what is off the map is not drawn)
	var shift := rng.randi_range(5, 7) * (1 if rng.randf() < 0.5 else -1)
	var a := along + shift
	if a < _along(city.position, d) or a > _along(city.end, d) - ROAD:
		a = along - shift
	if _open(d, 0, mini(a, along) - 1, 7, absi(a - along) + ROAD + 2):
		_strip(d, 0, along, 5, ROAD, ".")
		_strip(d, 3, mini(a, along), ROAD, absi(a - along) + ROAD, ".")
		_strip(d, 3, a, gap - 3, ROAD, ".")
	else:
		a = along
		_strip(d, 0, along, gap, ROAD, ".")
	if with_villages and d != farm_dir:
		var n := _past(d, 11, a)
		if _arms(n) > 0:
			crossings.append(n)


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


## The tile `o` tiles (from 1) out of crossing n in direction d, on lane k.
static func _arm_tile(n: Vector2i, d: Vector2i, o: int, k: int) -> Vector2i:
	return n + Vector2i(absi(d.y), absi(d.x)) * k + d * (o + (1 if d.x + d.y > 0 else 0))


## Side streets out of crossing n, each to a turning circle. How many.
func _arms(n: Vector2i) -> int:
	var made := 0
	var dirs := DIRS.duplicate()
	for k in 3:
		dirs.append(dirs.pop_at(rng.randi() % 4))
	for d: Vector2i in dirs:
		if at(_arm_tile(n, d, 1, 0)) != "," or (made > 0 and rng.randf() < 0.6):
			continue
		for length in [rng.randi_range(6, 8), 5]:
			var ok := true
			for o in range(1, length + 7):
				for k in range(-4, 6) if o > 3 else [0, 1]:
					ok = ok and at(_arm_tile(n, d, o, k)) == ","
			if not ok:
				continue
			for o in range(1, length + 1):
				for k in ROAD:
					_put(_arm_tile(n, d, o, k), ".")
			for o in 4:
				for k in range(-1, 3):
					_put(_arm_tile(n, d, length + 1 + o, k), "*" if o in [1, 2] and k in [0, 1] else "@")
			made += 1
			break
	return made


func _open_box(r: Rect2i) -> bool:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if at(Vector2i(x, y)) != ",":
				return false
	return true


# ---------------------------------------------------------------- farm, lake, woods, fields

## The farm below a straight piece of country road, its field path away from every junction.
func place_farm() -> bool:
	var spots: Array = []
	for mirrored in [false, true]:
		var w: int = (FARM[0] as String).length()
		var path := w - 12 if mirrored else 10
		for y in range(3, size.y - FARM.size() - 2):
			for x in range(2, size.x - w - 2):
				if at(Vector2i(x + path, y - 1)) != ".":
					continue
				var ok := true
				for k in range(-5, 7):  # a straight road over the path's end
					ok = ok and at(Vector2i(x + path + k, y - 1)) == "." and at(Vector2i(x + path + k, y - 2)) == "." \
						and at(Vector2i(x + path + k, y - 3)) != "." and at(Vector2i(x + path + k, y)) != "."
				if ok and _open_box(Rect2i(x, y, w, 1)) and _open_box(Rect2i(x - 1, y + 1, w + 2, FARM.size())):
					spots.append([Vector2i(x, y), mirrored])
	if spots.is_empty():
		return false
	var s: Array = spots[rng.randi() % spots.size()]
	for y in FARM.size():
		var row: String = FARM[y]
		if s[1]:
			row = row.reverse()
		for x in row.length():
			_put(s[0] + Vector2i(x, y), row[x])
	farmyard = Rect2i(s[0], Vector2i((FARM[0] as String).length(), FARM.size()))
	return true


## Open land for something `r` big, `gap` tiles from everything else.
func _find_land(r: Vector2i, gap: int, near_road: int) -> Rect2i:
	for k in 300:
		var box := Rect2i(Vector2i(rng.randi_range(1, size.x - r.x - 1), rng.randi_range(1, size.y - r.y - 1)), r)
		if box.intersects(farmyard.grow(1)) or not _open_box(box.grow(gap).intersection(Rect2i(Vector2i.ZERO, size))):
			continue
		if near_road > 0:
			var near := false
			var a := box.grow(near_road)
			for x in range(a.position.x, a.end.x):
				near = near or at(Vector2i(x, a.position.y)) == "." or at(Vector2i(x, a.end.y - 1)) == "."
			for y in range(a.position.y, a.end.y):
				near = near or at(Vector2i(a.position.x, y)) == "." or at(Vector2i(a.end.x - 1, y)) == "."
			if not near:
				continue
		return box
	return Rect2i()


## `ch` over box, its outline worn round.
func _blob(box: Rect2i, ch: String) -> void:
	var mid := Vector2(box.position) + Vector2(box.size) * 0.5
	var bump := rng.randf() * TAU
	for y in range(box.position.y, box.end.y):
		for x in range(box.position.x, box.end.x):
			var p := (Vector2(x + 0.5, y + 0.5) - mid) / (Vector2(box.size) * 0.5)
			if p.length() < 0.95 + 0.14 * sin(p.angle() * 3.0 + bump):
				_put(Vector2i(x, y), ch)


## The lake lies beside a country road.
func _big_lake() -> bool:
	for k in 4:
		var box := _find_land(Vector2i(rng.randi_range(12, 16) - k, rng.randi_range(9, 11) - k), 2, 4)
		if box.has_area():
			_blob(box, "~")
			return true
	return false


func _woods(n: int) -> void:
	for k in n:
		var box := _find_land(Vector2i(rng.randi_range(8, 14), rng.randi_range(7, 11)), 1, 0)
		if box.has_area():
			_blob(box, "&")


func _crops(n: int) -> void:
	for k in n:
		var box := _find_land(Vector2i(rng.randi_range(5, 11), rng.randi_range(4, 9)), 1, 0)
		if box.has_area():
			_rect(box, ":")


# ---------------------------------------------------------------- houses

## Up to n houses along the streets in box, some with a garage.
func _village_houses(box: Rect2i, n: int) -> void:
	for k in n * 60:
		if n <= 0:
			return
		var c := Vector2i(rng.randi_range(box.position.x, box.end.x - 2), rng.randi_range(box.position.y, box.end.y - 2))
		n -= int(_house_at(c, 1))


## Lone houses along the country roads, `gap` tiles from every other building.
func _lone_houses(gap: int) -> void:
	for k in 2500:
		_house_at(Vector2i(rng.randi_range(2, size.x - 5), rng.randi_range(2, size.y - 5)), gap)


## A house with its corner at c, if one side lies along a street and `gap` tiles round it hold no building.
func _house_at(c: Vector2i, gap: int) -> bool:
	var long := rng.randi_range(2, 3)
	var r := Rect2i(c, Vector2i(long, 2) if rng.randf() < 0.5 else Vector2i(2, long))
	var land := Rect2i(Vector2i(2, 2), size - Vector2i(4, 4))
	if not land.encloses(r) or not _clear(r) or r.intersects(farmyard.grow(2)):
		return false
	var front := Vector2i.ZERO
	for d in DIRS:
		var length := r.size.y if d.x != 0 else r.size.x
		var road := 0
		for t in length:
			road += int(at(_edge(r, d, t, -1)) == ".")
		if road != 0 and road != length or road > 0 and front != Vector2i.ZERO:
			return false
		if road > 0:
			front = d
	if front == Vector2i.ZERO:
		return false
	for y in range(r.position.y - gap, r.end.y + gap):
		for x in range(r.position.x - gap, r.end.x + gap):
			var ch := at(Vector2i(x, y))
			if gap <= 2 and ch in ["@", "*", "~", "%"] or not ch in ["", ",", ";", ".", ":", "&", "@", "*", "~", "-", "'", "W", "H", "p", "k", "%"]:
				return false
	_rect(r, "Q")
	_name(r.position, false)
	# A garage two deep beside it, its door to the street.
	if gap == 1 and rng.randf() < 0.35:
		var length := r.size.y if front.x != 0 else r.size.x
		var g0 := _edge(r, front, length, 0)
		var g1 := _edge(r, front, length, 1)
		if _clear(Rect2i(g0, Vector2i.ONE).merge(Rect2i(g1, Vector2i.ONE))) and at(_edge(r, front, length, -1)) == "." \
				and _free_round(g0, r) and _free_round(g1, r):
			_put(g0, "G")
			_put(g1, "G")
	return true


## Only r's house, yard and street touch tile c.
func _free_round(c: Vector2i, r: Rect2i) -> bool:
	for y in range(-1, 2):
		for x in range(-1, 2):
			var n := c + Vector2i(x, y)
			if not r.has_point(n) and not at(n) in [",", ";", ".", "G"]:
				return false
	return true


# ---------------------------------------------------------------- checks

## The drawn town with a house on every stretch of street that has none and the hydrants it needs. An
## empty array: something is wrong with the town that this cannot mend.
func finish() -> Array:
	var grid: FireGrid
	for tries in 3:
		grid = FireGrid.new()
		grid.map = _rows()
		grid.setup(1, 1.0)
		var bare := bare_streets(grid)
		if bare.is_empty():
			break
		if tries == 2:
			return []
		for part: Array in bare:
			var built := false
			for k in 400:
				var c: Vector2i = part[rng.randi() % part.size()]
				if _house_at(c + Vector2i(rng.randi_range(-3, 2), rng.randi_range(-3, 2)), 1):
					built = true
					break
			if not built:
				return []
	if not sound(grid):
		return []
	var rows := HydrantPlan.complete(grid.map)
	grid = FireGrid.new()
	grid.map = rows
	grid.setup(1, 1.0)
	return rows if HydrantPlan.dry_fires(grid).is_empty() else []


## Every street has a lane, the station and the hospital have all their bays, the farm its three
## buildings, and no street joins opposite the station's bays (vehicles back in from there).
func sound(grid: FireGrid) -> bool:
	for i in grid.mat.size():
		var c := grid.cell_of(i)
		if grid.is_street(c) and grid.lane_h(c) == 0 and grid.lane_v(c) == 0:
			return false
	for y in range(station.position.y + 1, station.end.y - 1):
		if at(Vector2i(station.end.x - 1, y)) == "=" and at(Vector2i(station.end.x + ROAD, y)) \
				in [".", "@", "<", ">", "%"]:
			return false
	if grid.park_lots.is_empty():
		return false  # no shop
	return grid.station_bays.size() == 5 and grid.hospital_bays.size() == 4 and grid.farm_buildings().size() == 3


## Two roads lie side by side, or run along each other with only one or two tiles between them.
const CLOSE_TILES := 6


func _crowded() -> bool:
	var strips := 0
	for y in range(1, size.y - 3):
		for x in range(1, size.x - 3):
			if g[y][x] == ".":
				if g[y][x + 1] == "." and g[y][x + 2] == "." and g[y + 1][x] == "." and g[y + 2][x] == "." and g[y + 1][x + 1] == "." \
						and g[y + 1][x + 2] == "." and g[y + 2][x + 1] == "." and g[y + 2][x + 2] == ".":
					return true
				continue
			strips += int(g[y][x - 1] == "." and (g[y][x + 1] == "." or g[y][x + 2] == "."))
			strips += int(g[y - 1][x] == "." and (g[y + 1][x] == "." or g[y + 2][x] == "."))
	return strips > CLOSE_TILES


func _rows() -> Array:
	return g.map(func(row: Array) -> String: return "".join(row))


## All streets form one network.
func connected() -> bool:
	var streets := {}
	for y in size.y:
		for x in size.x:
			if g[y][x] in [".", "H", "@", "-"]:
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
