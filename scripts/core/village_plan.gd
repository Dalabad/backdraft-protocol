extends "res://scripts/core/city_plan.gd"
## Draws several villages in open country, as map rows in the fire_grid.gd MAP format: the station's
## village in the middle, a second large one with the hospital, four or five small ones round them,
## country roads between them, a farm on a field path, a lake, woods and fields.
##
## The villages lie at the eight nodes of a ring of country roads round the station's village; four
## roads join the ring to the streets round the station park. One corner of the ring is left out.
##   VillagePlan.new().draw(7331, Vector2i.ZERO, park) -> Array[String]

const VILLAGE_LAND := Vector2i(125, 104)  # larger than a town's: open country between the villages
const CORNERS: Array[Vector2i] = [Vector2i(-1, -1), Vector2i(1, -1), Vector2i(1, 1), Vector2i(-1, 1)]
const SMALL_VILLAGES := [4, 5]
const MIDDLE_BLOCK := 2  # index in blocks: the first one of the station's village
const VILLAGE_GAP := 12  # tiles between lone houses out here, so that the villages stand apart

var nodes := {}         # Vector2i (which side or corner) -> the crossing's first tile
var cut := Vector2i.ZERO
var big := Vector2i.ZERO
var small: Array[Vector2i] = []


func _attempt() -> Array:
	size = VILLAGE_LAND
	city = Rect2i(Vector2i.ZERO, Vector2i.ZERO)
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
	nodes.clear()
	small.clear()
	hospital = -1
	_country_roads()
	if not _big_village() or not _middle_village():
		return []
	var arms := 0
	for d in small:
		arms += _arms(nodes[d])
	if arms < 3 or _crowded():
		return []
	for y in station.size.y:
		for x in station.size.x:
			_put(station.position + Vector2i(x, y), (stamp[y] as String)[x])
	if not place_farm():
		return []
	if not _big_lake():
		return []
	for k in blocks.size():
		if k >= MIDDLE_BLOCK:  # a shop beside the station park, flats where none fits
			var b := blocks[k]
			var streets: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
			if not _shops(b, streets):
				_apartments(b)
		else:
			_fill(k)
	_village_houses(Rect2i(station.position, station.size).grow(7), 16)
	_village_houses(_big_box(), 12)
	for d in small:
		_village_houses(Rect2i(nodes[d], Vector2i(2, 2)).grow_individual(9, 7, 9, 7), rng.randi_range(9, 13))
	_lone_houses(VILLAGE_GAP)
	_woods(rng.randi_range(9, 12))
	_crops(rng.randi_range(14, 19))
	return _rows() if connected() else []


# ---------------------------------------------------------------- roads

## 0, or far enough to the side for a bend each way.
func _shift(most: int) -> int:
	return 0 if rng.randf() < 0.25 else rng.randi_range(5, most) * (1 if rng.randf() < 0.5 else -1)


func _country_roads() -> void:
	var park := Vector2i((stamp[0] as String).length(), stamp.size())
	station = Rect2i(Vector2i(rng.randi_range(53, 58), rng.randi_range(40, 44)), park)
	_rect(station.grow(ROAD), ".")
	_rect(station, "p")
	var x0 := station.position.x - ROAD
	var x1 := station.end.x
	var y0 := station.position.y - ROAD
	var y1 := station.end.y
	# The pinwheel: every street round the park runs on past it at one end.
	var turn := rng.randf() < 0.5
	var from := {Vector2i(0, -1): Vector2i(x0 if turn else x1, y0), Vector2i(1, 0): Vector2i(x1, y0 if turn else y1),
		Vector2i(0, 1): Vector2i(x1 if turn else x0, y1), Vector2i(-1, 0): Vector2i(x0, y1 if turn else y0)}
	nodes[Vector2i(0, -1)] = Vector2i(from[Vector2i(0, -1)].x + _shift(8), rng.randi_range(12, 15))
	nodes[Vector2i(0, 1)] = Vector2i(from[Vector2i(0, 1)].x + _shift(8), rng.randi_range(88, 91))
	nodes[Vector2i(1, 0)] = Vector2i(rng.randi_range(101, 105), from[Vector2i(1, 0)].y + _shift(7))
	nodes[Vector2i(-1, 0)] = Vector2i(rng.randi_range(18, 22), from[Vector2i(-1, 0)].y + _shift(7))
	for c in CORNERS:
		var at_x: Vector2i = nodes[Vector2i(c.x, 0)]
		var at_y: Vector2i = nodes[Vector2i(0, c.y)]
		var x := at_x.x + _shift(8)
		var y := at_y.y + _shift(6)
		if x < 11 or x > size.x - 13:
			x = at_x.x
		if y < 10 or y > size.y - 12:
			y = at_y.y
		nodes[c] = Vector2i(x, y)
	cut = CORNERS[rng.randi() % 4]
	for d in DIRS:
		_link(from[d], nodes[d], d.x != 0)
	for c in CORNERS:
		if c != cut:
			_link(nodes[c], nodes[Vector2i(0, c.y)], true)
			_link(nodes[c], nodes[Vector2i(c.x, 0)], false)
	big = Vector2i(1 if rng.randf() < 0.5 else -1, 0)
	var others: Array = CORNERS.filter(func(c: Vector2i) -> bool: return c != cut) + DIRS.filter(func(d: Vector2i) -> bool: return d != big)
	for d: Vector2i in others:
		if d.x == 0 or d.y == 0:  # on to the map's edge
			_edge_road(nodes[d], d)
	var plain := others.size() - int(SMALL_VILLAGES[rng.randi() % SMALL_VILLAGES.size()])
	while plain > 0:
		others.remove_at(rng.randi() % others.size())
		plain -= 1
	small.assign(others)


## A two-lane road from crossing a to crossing b, along x (or y) with two bends half way.
func _link(a: Vector2i, b: Vector2i, along_x: bool) -> void:
	if (a.x > b.x) if along_x else (a.y > b.y):
		var t := a
		a = b
		b = t
	if along_x:
		var m := a.x + int((b.x - a.x) * rng.randf_range(0.4, 0.6))
		_rect(_box(a.x, a.y, m + ROAD, a.y + ROAD), ".")
		_rect(_box(m, mini(a.y, b.y), m + ROAD, maxi(a.y, b.y) + ROAD), ".")
		_rect(_box(m, b.y, b.x + ROAD, b.y + ROAD), ".")
	else:
		var m := a.y + int((b.y - a.y) * rng.randf_range(0.4, 0.6))
		_rect(_box(a.x, a.y, a.x + ROAD, m + ROAD), ".")
		_rect(_box(mini(a.x, b.x), m, maxi(a.x, b.x) + ROAD, m + ROAD), ".")
		_rect(_box(b.x, m, b.x + ROAD, b.y + ROAD), ".")


func _edge_road(n: Vector2i, d: Vector2i) -> void:
	for o in range(1, maxi(size.x, size.y)):
		for k in ROAD:
			_put(_arm_tile(n, d, o, k), ".")


# ---------------------------------------------------------------- the two large villages

## Two blocks of different width beside the country road, streets round them; the hospital is in one.
func _big_village() -> bool:
	var n: Vector2i = nodes[big]
	var wide := rng.randi_range(12, 13)
	var narrow := rng.randi_range(6, 7)
	var low := rng.randi_range(6, 8)
	var high := rng.randi_range(6, 7)
	var widths := [wide, narrow] if rng.randf() < 0.5 else [narrow, wide]
	for k in 2:
		var w: int = widths[k]
		var hgt := low if k == 0 else high
		var x := n.x + ROAD if big.x > 0 else n.x - w
		var y := n.y + ROAD if k == 0 else n.y - hgt
		var b := Rect2i(x, y, w, hgt)
		if x < 3 or b.end.x > size.x - 3:
			return false
		var outer := b.grow(ROAD)
		for y1 in range(outer.position.y, outer.end.y):
			for x1 in range(outer.position.x, outer.end.x):
				if not at(Vector2i(x1, y1)) in [",", "."]:
					return false
		_rect(outer, ".")
		blocks.append(b)
		_rect(b, ",")
	hospital = widths.find(wide)
	return true


func sound(grid: FireGrid) -> bool:
	return super(grid) and villages(grid).size() >= small.size() + 2


## Groups of buildings no more than VILLAGE_NEAR tiles from one to the next, with VILLAGE_HOUSES or
## more in it: how many buildings in each.
const VILLAGE_NEAR := 6
const VILLAGE_HOUSES := 5


static func villages(grid: FireGrid) -> Array[int]:
	var out: Array[int] = []
	var seen := {}
	for b in grid.building_tiles.size():
		if seen.has(b):
			continue
		seen[b] = true
		var part: Array[int] = [b]
		var k := 0
		while k < part.size():
			for t: Vector2i in grid.building_tiles[part[k]]:
				for y in range(maxi(t.y - VILLAGE_NEAR, 0), mini(t.y + VILLAGE_NEAR + 1, grid.h)):
					for x in range(maxi(t.x - VILLAGE_NEAR, 0), mini(t.x + VILLAGE_NEAR + 1, grid.w)):
						var other: int = grid.bld[grid.idx(Vector2i(x, y))]
						if other >= 0 and not seen.has(other):
							seen[other] = true
							part.append(other)
			k += 1
		if part.size() >= VILLAGE_HOUSES:
			out.append(part.size())
	return out


func _big_box() -> Rect2i:
	return blocks[0].merge(blocks[1]).grow(6)


## The station's village: one or two blocks behind the park and below or above it.
func _middle_village() -> bool:
	var w := rng.randi_range(6, 8)
	var hgt := rng.randi_range(6, 8)
	var b := Rect2i(station.position.x - ROAD - w, station.position.y + rng.randi_range(4, 6), w, hgt)
	if not _open_box(b.grow_individual(ROAD + 2, ROAD + 2, 0, ROAD + 2)):
		return false
	_rect(b.grow_individual(ROAD, ROAD, 0, ROAD), ".")
	_rect(b, ",")
	blocks.append(b)
	var up := rng.randf() < 0.5
	for k in 2:
		# Three tiles of grass at least between its streets and the country road at one end of the park.
		var beyond := station.position.y - ROAD - 1 if up else station.end.y + ROAD
		var road_left := at(Vector2i(station.position.x - 1, beyond)) == "."
		b = Rect2i(station.position.x + (5 if road_left else 3), station.position.y - ROAD - 5 if up else station.end.y + ROAD, 6, 5)
		if _open_box(b.grow_individual(ROAD + 1, ROAD + 2 if up else 0, ROAD + 1, 0 if up else ROAD + 2)):
			_rect(b.grow_individual(ROAD, ROAD if up else 0, ROAD, 0 if up else ROAD), ".")
			_rect(b, ",")
			blocks.append(b)
			break
		up = not up
	return true


