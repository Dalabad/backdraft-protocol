extends Node3D
## Ambient traffic: private cars making trips between front doors (kerbs) and the edges
## of the map. How many are on the road follows the clock (D.TRAFFIC_CURVE): heavy at
## rush hour, a handful at night. Cars take part in the traffic hitboxes, so they slow
## the fire service down a little, but they pull over for beacons (see car.gd).

const D = preload("res://scripts/core/game_data.gd")
const CarScript = preload("res://scripts/units/car.gd")

const COLORS := [Color(0.75, 0.75, 0.78), Color(0.15, 0.15, 0.17), Color(0.93, 0.93, 0.92),
	Color(0.55, 0.12, 0.12), Color(0.15, 0.3, 0.55), Color(0.3, 0.45, 0.35), Color(0.82, 0.65, 0.25),
	Color(0.45, 0.47, 0.5), Color(0.6, 0.35, 0.2)]

var game: Node
var grid
var cars: Array = []
var kerbs: Array = []    # [{road: Vector2i, side: Vector2i (toward the sidewalk), point: int}]
var entries: Array[Vector2i] = []  # map edge tiles where a lane comes in
var exits := {}                    # map edge tiles where a lane goes out
var rng := RandomNumberGenerator.new()
var _spawn_left := 0.0
var _populated := false


func setup(g: Node) -> void:
	game = g
	grid = g.grid
	rng.seed = int(grid.rng.seed) ^ 0xca75
	var ped = g.pedestrians
	for nid in ped.homes:
		var t: Vector2i = ped.node_cell[nid]
		var d: Vector2i = grid.DIRS[ped.node_side[nid]]
		var r: Vector2i = t + d
		if grid.is_street(r) and grid.crossing(r) == 0 and not grid.water_at.has(r) \
				and grid.lane_x[r.y] * grid.lane_y[r.x] == 0:
			kerbs.append({"road": r, "side": -d, "point": nid})
	for y in grid.h:
		for x in grid.w:
			var c := Vector2i(x, y)
			if not grid.is_street(c):
				continue
			var lx: int = grid.lane_x[y]
			var ly: int = grid.lane_y[x]
			if (x == 0 and lx > 0) or (x == grid.w - 1 and lx < 0) or (y == 0 and ly > 0) or (y == grid.h - 1 and ly < 0):
				entries.append(c)
			if (x == 0 and lx < 0) or (x == grid.w - 1 and lx > 0) or (y == 0 and ly < 0) or (y == grid.h - 1 and ly > 0):
				exits[c] = true


func target_count() -> int:
	return int(round(game.busy(D.TRAFFIC_CURVE) * D.MAX_CARS))


func advance(dt: float) -> void:
	if not _populated:
		_populated = true
		for n in target_count():
			_spawn(true)
	_spawn_left -= dt
	if _spawn_left <= 0.0 and cars.size() < target_count():
		_spawn_left = D.CAR_SPAWN_GAP
		_spawn(false)
	for c in cars.duplicate():
		c.advance(dt)
		if c.done:
			cars.erase(c)
			c.queue_free()


func on_sim_tick() -> void:
	for c in cars:
		c.on_sim_tick()


func _process(delta: float) -> void:
	if game != null and not game.manual_step and game.is_playing():
		advance(delta)
	if game != null:
		update_lights()


## Headlight beams only where they can be seen: at night, on cars in (or just outside)
## the view, at most D.MAX_LIT_CARS of them (nearest the middle of the screen first).
## The rest keep just their glowing lamps.
func update_lights() -> void:
	var night: float = game.daylight.night if game.daylight else 0.0
	var cam: Camera3D = game.camera
	var lit := {}
	if night > 0.01 and cam != null and cam.is_inside_tree():
		var rect := get_viewport().get_visible_rect()
		var mid := rect.get_center()
		var view := rect.grow(rect.size.x * D.CAR_LIGHT_MARGIN)
		var near: Array = []
		for car in cars:
			if car.leaving or car.headlights == null:
				continue
			var p := cam.unproject_position(car.global_position)
			if view.has_point(p):
				near.append([p.distance_squared_to(mid), car])
		near.sort_custom(func(a, b): return a[0] < b[0])
		for i in mini(near.size(), D.MAX_LIT_CARS):
			lit[near[i][1]] = true
	for car in cars:
		if car.headlights != null:
			car.headlights.set_on(lit.has(car), night)


## Fire on or next to road tile c: cars keep away.
func fire_near(c: Vector2i) -> bool:
	for y in range(c.y - 1, c.y + 2):
		for x in range(c.x - 1, c.x + 2):
			var n := Vector2i(x, y)
			if grid.in_bounds(n) and grid.intensity[grid.idx(n)] > 0.0:
				return true
	return false


## A fire service vehicle with its beacons on is close and on the move: pull over.
func emergency_near(car: Node3D) -> bool:
	for n in game.units + game.ambulances + game.transports:
		if not is_instance_valid(n) or not n.alive or not n.drives() or n.path.is_empty():
			continue
		var lb = n.get("light_bar")
		if lb == null or not lb.active:
			continue
		var d: Vector2i = n.cell - car.cell
		if absi(d.x) + absi(d.y) <= D.CAR_YIELD_DIST:
			return true
	return false


## A car stands on (or is driving into) road tile c.
func car_on(c: Vector2i) -> bool:
	for car in cars:
		if not car.leaving and (car.cell == c or car.stepping_to == c):
			return true
	return false


## A car in traffic holds road tile c (stands on it or is stepping into it).
func car_blocks(c: Vector2i) -> bool:
	for car in cars:
		if car.in_traffic() and (car.cell == c or (car.stepping_to == c and not car.path.is_empty())):
			return true
	return false


## Parked at the kerb: the driver gets out and walks to a door.
func driver_gets_out(car: Node3D) -> void:
	for k in kerbs:
		if k.road == car.cell:
			game.pedestrians.spawn_from(k.point)
			return


func _kerb_goal() -> Dictionary:
	var k: Dictionary = kerbs[rng.randi() % kerbs.size()]
	return k


func _spawn(mid_trip: bool) -> void:
	if kerbs.is_empty():
		return
	var start: Vector2i
	if mid_trip:
		var k: Dictionary = kerbs[rng.randi() % kerbs.size()]
		start = k.road
	elif rng.randf() < 0.5 or entries.is_empty():
		start = (kerbs[rng.randi() % kerbs.size()] as Dictionary).road  # pulls out from a house
	else:
		start = entries[rng.randi() % entries.size()]
	if game.tile_taken(start, null) or car_on(start) or fire_near(start):
		return
	var to_kerb := rng.randf() < 0.6
	var goals := {}
	if to_kerb:
		for t in 4:
			goals[(kerbs[rng.randi() % kerbs.size()] as Dictionary).road] = true
	else:
		goals = exits
	goals.erase(start)
	var p: Array[Vector2i] = grid.road_path(start, goals, func(c: Vector2i) -> bool:
		return grid.is_street(c) and not fire_near(c))
	if p.size() < 6:
		return
	p.remove_at(0)
	var car := CarScript.new()
	car.mgr = self
	car.model_name = "car_hatch" if rng.randf() < 0.4 else "car_sedan"
	car.body_mat = game.make_mat(COLORS[rng.randi() % COLORS.size()])
	add_child(car)
	car.setup(game, start)
	car.start_trip(p, to_kerb, mid_trip)
	cars.append(car)
