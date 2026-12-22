extends Node3D
## People out walking: ambient life on the sidewalks. They walk from a front door (or a
## garden gate) to another one along the 1 m sidewalk strips, cross roads only on the
## zebra crossings (at traffic lights on the green man, elsewhere waiting while a vehicle is
## on or near it), and go inside at the end.
## How many are out follows the clock (D.PEDESTRIAN_CURVE): busy at rush hour, nearly
## nobody at 3 am. They keep away from fire and hurry off when it gets close.
## They never block units (not in the traffic hitboxes).
##
## The sidewalk graph: one point per (tile, road side) in the middle of the strip.
## Points along the same strip link up, the two sides of a corner tile link, and a
## zebra crossing links the strips on both sides of the road.

const D = preload("res://scripts/core/game_data.gd")
const PedestrianScript = preload("res://scripts/units/pedestrian.gd")

const SHIRTS := [Color(0.36, 0.5, 0.72), Color(0.55, 0.35, 0.3), Color(0.3, 0.45, 0.32),
	Color(0.62, 0.58, 0.48), Color(0.4, 0.4, 0.45), Color(0.6, 0.5, 0.25), Color(0.7, 0.3, 0.45),
	Color(0.85, 0.85, 0.8), Color(0.2, 0.22, 0.3)]
const SPAWN_GAP := 0.5  # seconds between new walkers while below the target

var game: Node
var grid
var astar := AStar3D.new()
var node_cell := {}   # point id -> Vector2i
var node_side := {}   # point id -> DIRS index of the road it runs along
var ids_at := {}      # Vector2i -> Array of point ids on that tile
var crossings := {}   # Vector2i(lo id, hi id) -> Array[Vector2i] road tiles of the zebra
var homes: Array[int] = []  # points in front of a door or garden: where walks start and end
var walkers: Array = []
var disabled := {}    # point id -> true: too close to fire right now
var rng := RandomNumberGenerator.new()
var _spawn_left := 0.0
var _populated := false


func setup(g: Node) -> void:
	game = g
	grid = g.grid
	rng.seed = int(grid.rng.seed) ^ 0x5eed  # own stream: the mission RNG stays untouched
	_build_graph()


func _build_graph() -> void:
	var id := 0
	var half: float = D.TILE_M * 0.5 - D.SIDEWALK_W * 0.5
	for i in grid.mat.size():
		var c: Vector2i = grid.cell_of(i)
		for k in grid.walk_sides(c):
			var d: Vector2i = grid.DIRS[k]
			astar.add_point(id, game.cell_to_world(c) + Vector3(d.x, 0, d.y) * half)
			node_cell[id] = c
			node_side[id] = k
			if not ids_at.has(c):
				ids_at[c] = []
			ids_at[c].append(id)
			id += 1
	for nid in node_cell:
		var c: Vector2i = node_cell[nid]
		var k: int = node_side[nid]
		var d: Vector2i = grid.DIRS[k]
		for other in ids_at[c]:  # round the corner
			if other > nid:
				astar.connect_points(nid, other)
		var perp := Vector2i(d.y, d.x)
		for pp in [perp, -perp]:  # along the strip
			var m := point_at(c + pp, k)
			if m > nid:
				astar.connect_points(nid, m)
		var r: Vector2i = c + d
		if grid.crossing(r) != 0:  # zebra: across to the strip opposite
			var tiles: Array[Vector2i] = []
			while grid.is_street(r):
				tiles.append(r)
				r += d
			var m := point_at(r, k ^ 1)  # DIRS come in opposite pairs
			if m >= 0 and m > nid:
				astar.connect_points(nid, m)
				crossings[Vector2i(nid, m)] = tiles
		var inner: Vector2i = c - d
		if grid.bld[grid.idx(c)] >= 0 or grid.garden_set.has(c) \
				or (grid.in_bounds(inner) and (grid.bld[grid.idx(inner)] >= 0 or grid.garden_set.has(inner))):
			homes.append(nid)


## Sidewalk point on tile c along road side k, -1 if none.
func point_at(c: Vector2i, k: int) -> int:
	if not ids_at.has(c):
		return -1
	for nid in ids_at[c]:
		if node_side[nid] == k:
			return nid
	return -1


## Road tiles of the zebra between points a and b (empty if they are not a crossing).
func crossing_tiles(a: int, b: int) -> Array:
	return crossings.get(Vector2i(mini(a, b), maxi(a, b)), [])


## The traffic light over this zebra: [junction, horizontal] (signals.zebra_light), or [].
func zebra_light(tiles: Array) -> Array:
	var tl = game.traffic_lights
	if tl == null:
		return []
	for t in tiles:
		var l: Array = tl.zebra_light(t)
		if not l.is_empty():
			return l
	return []


## May step out onto this zebra now: at a lit one only on the walkers' green, and with
## nothing on it or driving onto it; elsewhere, nothing driving on or right next to it.
func crossing_clear(tiles: Array) -> bool:
	if tiles.is_empty():
		return true
	var d: Vector2i = tiles[tiles.size() - 1] - tiles[0]
	var along := Vector2i(absi(signi(d.y)), absi(signi(d.x)))  # the road's direction
	var light := zebra_light(tiles)
	if not light.is_empty():
		var tl = game.traffic_lights
		if not tl.walk(light[0], light[1]):
			return false
		# Its cars wait at the line behind it: only what is on the zebra or about to drive
		# onto it out of the junction (still crossing, or turning) counts. Cars standing
		# in the junction going elsewhere do not.
		var others: Array = game.units + game.ambulances + game.transports
		if game.traffic:
			others += game.traffic.cars
		for n in others:
			if not is_instance_valid(n) or n.is_queued_for_deletion() or not n.drives() or n.get("alive") == false:
				continue
			if n.has_method("moving") and not n.moving():
				continue  # parked at the kerb
			if tiles.has(n.cell) or tiles.has(n.stepping_to):
				return false
			if tl.at.has(n.cell) and n.path.size() > 0 and (tiles.has(n.path[0]) or n.path.size() > 1 and tiles.has(n.path[1])):
				return false
		return true
	for t in tiles:
		for s in [-2, -1, 0, 1, 2]:
			var n: Vector2i = t + along * s
			if game.vehicle_on(n) or (game.traffic and game.traffic.car_on(n)):
				return false
	return true


## Someone is walking across road tile c right now (drivers wait for them).
func walker_on(c: Vector2i) -> bool:
	for w in walkers:
		if w.crossing.has(c):
			return true
	return false


## How many should be out right now.
func target_count() -> int:
	return int(round(game.busy(D.PEDESTRIAN_CURVE) * D.MAX_PEDESTRIANS))


## The horse carriage on its way to a call near world point p (null if none).
func horses_near(p: Vector3) -> Node3D:
	for u in game.units:
		if is_instance_valid(u) and u.has_method("turns_heads") and u.turns_heads() \
				and u.global_position.distance_to(p) < u.HEAD_TURN:
			return u
	return null


func _process(delta: float) -> void:
	if game != null and not game.manual_step and game.is_playing():
		advance(delta)


func advance(dt: float) -> void:
	if not _populated:
		_populated = true
		for n in target_count():
			_spawn(true)  # the streets are already busy when the shift starts
	_spawn_left -= dt
	if _spawn_left <= 0.0 and walkers.size() < target_count():
		_spawn_left = SPAWN_GAP
		_spawn(false)
	for w in walkers.duplicate():
		w.advance(dt)
		if w.done:
			walkers.erase(w)
			w.queue_free()


## Every sim tick: close the sidewalk near fire, walkers re-plan or hurry off.
func on_sim_tick() -> void:
	var bad := {}
	var r: int = D.PED_FIRE_AVOID
	for i in grid.intensity.size():
		if grid.intensity[i] <= 0.0:
			continue
		var c: Vector2i = grid.cell_of(i)
		for y in range(c.y - r, c.y + r + 1):
			for x in range(c.x - r, c.x + r + 1):
				var n := Vector2i(x, y)
				if ids_at.has(n):
					for nid in ids_at[n]:
						bad[nid] = true
	for nid in disabled:
		if not bad.has(nid):
			astar.set_point_disabled(nid, false)
	for nid in bad:
		if not disabled.has(nid):
			astar.set_point_disabled(nid, true)
	disabled = bad
	for w in walkers:
		w.on_sim_tick()


## Fire within r tiles of c.
func fire_near(c: Vector2i, r: int) -> bool:
	for y in range(c.y - r, c.y + r + 1):
		for x in range(c.x - r, c.x + r + 1):
			var n := Vector2i(x, y)
			if grid.in_bounds(n) and grid.intensity[grid.idx(n)] > 0.0:
				return true
	return false


## Chebyshev distance from c to the nearest burning tile within r, or -1.
func fire_dist(c: Vector2i, r: int) -> int:
	var f := nearest_fire(c, r)
	return -1 if f.x < 0 else maxi(absi(f.x - c.x), absi(f.y - c.y))


## The nearest burning tile within r of c (Chebyshev), or (-1, -1).
func nearest_fire(c: Vector2i, r: int) -> Vector2i:
	for d in r + 1:
		for y in range(c.y - d, c.y + d + 1):
			for x in range(c.x - d, c.x + d + 1):
				if maxi(absi(x - c.x), absi(y - c.y)) != d:
					continue
				var n := Vector2i(x, y)
				if grid.in_bounds(n) and grid.intensity[grid.idx(n)] > 0.0:
					return n
	return Vector2i(-1, -1)


## A route from point `from` to a home, preferring ones far from `away` (when given).
func route_from(from: int, away := Vector2i(-1, -1)) -> PackedInt64Array:
	var best := PackedInt64Array()
	var best_score := -INF
	for t in 6:
		var to: int = homes[rng.randi() % homes.size()]
		if to == from or disabled.has(to):
			continue
		var ids := astar.get_id_path(from, to)
		if ids.size() < 4:
			continue
		if away.x < 0:
			return ids
		var score := Vector2(node_cell[to] - away).length()
		if score > best_score:
			best_score = score
			best = ids
	return best


## Someone steps out at sidewalk point `from` (a driver who just parked) and walks to a door.
func spawn_from(from: int) -> void:
	if disabled.has(from) or walkers.size() >= D.MAX_PEDESTRIANS + 5:
		return
	var ids := route_from(from)
	if ids.is_empty():
		return
	_add_walker(ids)


func _spawn(mid_walk: bool) -> void:
	if homes.is_empty():
		return
	var from: int
	if mid_walk:
		from = node_cell.keys()[rng.randi() % node_cell.size()]
	else:
		from = homes[rng.randi() % homes.size()]
	if disabled.has(from):
		return
	var ids := route_from(from)
	if ids.is_empty():
		return
	_add_walker(ids)


func _add_walker(ids: PackedInt64Array) -> Node3D:
	var w := PedestrianScript.new()
	add_child(w)
	var shirt: Color = SHIRTS[rng.randi() % SHIRTS.size()]
	w.setup(self, ids, game.make_mat(shirt), rng.randf_range(0.85, 1.15), rng.randi(), rng.randf_range(0.92, 1.08))
	w.curious = rng.randf() < D.ONLOOK_SHARE
	w.films = rng.randf() < D.ONLOOK_PHONE
	walkers.append(w)
	return w
