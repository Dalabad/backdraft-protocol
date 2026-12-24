extends RefCounted
## Enough hydrants for every building, and none that is not needed for that. Wherever a building burns, an
## engine parked where autopilot.gd _engine_spot puts it and a hose crew close enough to spray have a water
## source in reach of a hose without upgrades (D.HOSE_REACH). Water a town already has counts: only what is
## missing is added. districts.gd runs this over every town.

const D = preload("res://scripts/core/game_data.gd")
const FireGrid = preload("res://scripts/core/fire_grid.gd")
const Autopilot = preload("res://scripts/core/autopilot.gd")


## `rows` (fire_grid.gd's MAP format) with the missing hydrants added.
static func complete(rows: Array) -> Array:
	var g := FireGrid.new()
	g.map = rows
	g.setup(1, 1.0)
	var dry := dry_fires(g)
	if dry.is_empty():
		return rows
	var helps := {}  # a place for a hydrant -> {index in dry: true}, the fires it brings water to
	var ok := {}  # tile -> a hydrant can go on it
	var brings: Array = []  # index in dry -> the places that bring water to it
	var known := {}  # fires fought from the same places -> those places in brings
	for k in dry.size():
		var from: Array = (dry[k] as Array).duplicate()
		from.sort()
		if not known.has(from):
			var places: Array[Vector2i] = []
			for c: Vector2i in in_reach(g, dry[k]):
				if not ok.has(c):
					ok[c] = _place_ok(g, c)
				if ok[c]:
					places.append(c)
			known[from] = places
		brings.append(known[from])
		for c: Vector2i in known[from]:
			if not helps.has(c):
				helps[c] = {}
			helps[c][k] = true
	var added: Array[Vector2i] = []
	var left := {}
	for k in dry.size():
		left[k] = true
	var count := {}  # place -> how many of the fires left it brings water to
	for c: Vector2i in helps:
		count[c] = helps[c].size()
	while not left.is_empty():
		var best := Vector2i(-1, -1)
		var most := 0
		for c: Vector2i in count:
			var n: int = count[c]
			if n > most and not added.any(func(a: Vector2i) -> bool: return absi(a.x - c.x) + absi(a.y - c.y) <= 1):
				best = c
				most = n
		if most == 0:
			break  # nowhere left to put one that helps
		added.append(best)
		for k: int in helps[best]:
			if left.erase(k):
				for c: Vector2i in brings[k]:
					count[c] -= 1
	# One put down early may have become needless through the later ones.
	for c: Vector2i in added.duplicate():
		if helps[c].keys().all(func(k: int) -> bool:
				return added.any(func(o: Vector2i) -> bool: return o != c and helps[o].has(k))):
			added.erase(c)
	var out := rows.duplicate()
	for c in added:
		var row: String = out[c.y]
		out[c.y] = row.substr(0, c.x) + "H" + row.substr(c.x + 1)
	return out


## Every tile a hose of the basic length reaches from one of `sources`, walked round buildings
## (as main.gd find_supply does).
static func in_reach(g: FireGrid, sources: Array) -> Dictionary:
	var steps := {}
	var q: Array[Vector2i] = []
	for s: Vector2i in sources:
		steps[s] = 0
		q.append(s)
	var head := 0
	while head < q.size():
		var c := q[head]
		head += 1
		if steps[c] >= D.HOSE_REACH:
			continue
		for d: Vector2i in FireGrid.DIRS:
			var n := c + d
			if g.in_bounds(n) and not steps.has(n) and g.mat[g.idx(n)] != D.Mat.BUILDING \
					and not g.lot_set.has(n) and not g.lake_set.has(n):
				steps[n] = steps[c] + 1
				q.append(n)
	return steps


## The fires with no water: for each the places it is fought from, none of them in reach of a source. A whole
## building on fire counts, and each of its tiles for itself; an engine's places and a hose crew's separately.
static func dry_fires(g: FireGrid) -> Array:
	var wet := in_reach(g, g.water_at.keys())
	var gun := D.ENGINE_RANGE - 1.0
	var out: Array = []
	for tiles: Array in g.building_tiles:
		var close := {}  # too close to the flames to stand there (main.gd fire_close)
		var box := Rect2i(tiles[0], Vector2i.ONE)
		for t: Vector2i in tiles:
			box = box.expand(t).expand(t + Vector2i.ONE)
			for y in range(1 - D.FIRE_KEEP_OFF, D.FIRE_KEEP_OFF):
				for x in range(1 - D.FIRE_KEEP_OFF, D.FIRE_KEEP_OFF):
					close[t + Vector2i(x, y)] = true
		box = box.grow(int(gun))
		var spots: Array[Vector2i] = []
		for y in range(box.position.y, box.end.y):
			for x in range(box.position.x, box.end.x):
				var c := Vector2i(x, y)
				if g.in_bounds(c) and not close.has(c) and g.mat[g.idx(c)] != D.Mat.BUILDING and not g.lot_set.has(c) \
						and not g.lake_set.has(c) and (not g.park_set.has(c) or g.spot_front.has(c)):
					spots.append(c)
		var parched := spots.filter(func(c: Vector2i) -> bool: return not wet.has(c))
		var suspect := false  # a spot without water is in range (most tiles have none: a quick way out)
		for t: Vector2i in tiles:
			if not parched.any(func(c: Vector2i) -> bool: return Vector2(c - t).length() <= gun):
				continue
			suspect = true
			var engine := {}  # spot -> score, as in autopilot.gd _engine_spot
			var crew: Array[Vector2i] = []
			for c in spots:
				var dist := Vector2(c - t).length()
				if dist <= gun:
					engine[c] = _road(g, c) - dist
				if dist <= D.HANDLINE_RANGE - 0.5 and not g.water_at.has(c):
					crew.append(c)
			_note(out, _best(engine), wet)
			_note(out, crew, wet)
		if not suspect:
			continue
		var whole := {}  # the same for the whole building: the more of its tiles in range, the better
		for c in spots:
			var n := 0
			var near := INF
			for t: Vector2i in tiles:
				var dist := Vector2(c - t).length()
				near = minf(near, dist)
				n += int(dist <= gun)
			if n > 0:
				whole[c] = n * 10.0 + _road(g, c) - near
		_note(out, _best(whole), wet)
	return out


## Adds `spots` to the dry fires `out` unless one of them is in `wet`. (None at all: water would not help.)
static func _note(out: Array, spots: Array, wet: Dictionary) -> void:
	if not spots.is_empty() and not spots.any(func(c: Vector2i) -> bool: return wet.has(c)):
		out.append(spots)


static func _road(g: FireGrid, c: Vector2i) -> float:
	return 2.0 if g.mat[g.idx(c)] == D.Mat.ROAD else 0.0


## The spots the autopilot looks at for water: the ones with the highest score.
static func _best(score: Dictionary) -> Array:
	var spots := score.keys()
	spots.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return score[a] > score[b])
	return spots.slice(0, Autopilot.WATER_TRIES)


## A hydrant can go on tile c: at the kerb of a two-lane road, clear of junctions and zebra crossings, not
## beside another hydrant, a garage, a parking lot or the station's and the hospital's doors.
static func _place_ok(g: FireGrid, c: Vector2i) -> bool:
	if not g.is_street(c) or g.water_at.has(c) or g.is_junction(c) or g.crossing(c) != 0 or g.circle_set.has(c) \
			or g.one_way.has(c):
		return false
	var kerb := false
	for d: Vector2i in FireGrid.DIRS:
		var n := c + d
		if not g.in_bounds(n):
			continue
		if g.water_at.get(n, -1) == D.Src.HYDRANT or g.garage_set.has(n) or g.lot_set.has(n) or g.park_set.has(n):
			return false
		kerb = kerb or g.mat[g.idx(n)] != D.Mat.ROAD
	return kerb
