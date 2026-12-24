extends Node3D
## Ambient traffic: private cars making trips between garages, kerbside parking spots
## and the edges of the map. How many are on the move follows the clock
## (D.TRAFFIC_CURVE): heavy at rush hour, a handful at night; the rest stand parked at
## the kerb or sit in their garages. Cars never pop in or out of view: they back out
## of a garage, pull away from the kerb or drive in over the map edge, and end a trip
## the same ways. They take part in the traffic hitboxes and pull over for beacons
## (see car.gd).
## Parking lots at the shops (fire_grid park_lots): a car turns in at the mouth from the
## lane in front, drives along the aisle and noses into a free spot, stays a while, then
## backs out onto the aisle and leaves the way it came. One car moves in a lot at a time
## (lot_user), so nobody meets head-on in the aisle; while a car burns in a lot (a car
## fire, car_fire.gd) nobody moves in it but the tow truck.

const D = preload("res://scripts/core/game_data.gd")
const CarScript = preload("res://scripts/units/car.gd")
const GarageDoorScript = preload("res://scripts/world/garage_door.gd")
const BuildingKit = preload("res://scripts/world/building_kit.gd")

const COLORS := [Color(0.75, 0.75, 0.78), Color(0.15, 0.15, 0.17), Color(0.93, 0.93, 0.92),
	Color(0.55, 0.12, 0.12), Color(0.15, 0.3, 0.55), Color(0.3, 0.45, 0.35), Color(0.82, 0.65, 0.25),
	Color(0.45, 0.47, 0.5), Color(0.6, 0.35, 0.2)]

var game: Node
var grid
var cars: Array = []
var kerbs: Array = []    # [{road: Vector2i, side: Vector2i (toward the sidewalk), point: int}]
var kerb_at := {}        # road tile -> its kerbs entry
var garages: Array = []  # [{road: Vector2i, pts: [world points from the road into the garage], door}]
var doors: Array = []    # garage_door.gd, one per garage
var no_stop := {}        # road tiles in front of the fire station / hospital lots: never stop there
var garage_way := {}     # road tiles a car turns into or out of a garage on (and either side): no parking
var lot_user := {}       # parking lot index -> the car moving in or out of it right now
var lot_closed := {}     # parking lot index -> car_fire.gd: a car burns there, nobody moves in it
var entries: Array[Vector2i] = []  # map edge tiles where a lane comes in
var exits := {}                    # map edge tiles where a lane goes out
var rng := RandomNumberGenerator.new()
var _spawn_left := 0.0
var _populated := false


func setup(g: Node) -> void:
	game = g
	grid = g.grid
	rng.seed = int(grid.rng.seed) ^ 0xca75
	for i in grid.mat.size():  # the aprons: vehicles swing round and back in here
		var c: Vector2i = grid.cell_of(i)
		if not grid.is_street(c):
			continue
		for d in grid.DIRS:
			if grid.lot_set.has(c + d):
				no_stop[c] = true
	# Across the road from each bay: vehicles coming home turn into the opposite lane there
	# before backing in (mobile_unit.home_route); a parked car stands half on the next tiles.
	for k in grid.station_bays.size():
		var t: Vector2i = grid.bay_turn(k)
		if t.x >= 0:
			var ld: Vector2i = grid.lane_dir(t)
			for tt in [t, t - ld, t + ld]:
				no_stop[tt] = true
	var door_mat: Material = g.make_mat(Color(0.82, 0.84, 0.86))
	var slat_mat: Material = g.make_mat(Color(0.6, 0.62, 0.66))
	for gt in g.garage_doors:
		var dir: Vector2i = g.garage_doors[gt]
		var door := GarageDoorScript.new()
		door.tile = gt
		var blk: MeshInstance3D = g.block_meshes[grid.idx(gt)]
		var base: Transform3D = blk.transform if blk else Transform3D(Basis(), g.cell_to_world(gt))
		door.setup(base * Transform3D(Basis(Vector3.UP, BuildingKit.DIR_ROT[dir]), Vector3.ZERO), g.FLOOR_HEIGHT, door_mat, slat_mat)
		add_child(door)
		doors.append(door)
		var front: Vector2i = gt + dir
		if not grid.in_bounds(front):
			continue
		var inside: Array = [g.cell_to_world(gt)]
		if grid.garage_set.has(gt - dir):
			inside.append(g.cell_to_world(gt - dir))  # two tiles deep: the car stands in the back half
		if grid.is_street(front):
			if grid.crossing(front) == 0:
				garages.append({"road": front, "pts": inside.duplicate(), "door": door})
			continue
		if grid.bld[grid.idx(front)] >= 0:
			continue
		for dd in grid.DIRS:  # a driveway across the yard / sidewalk tile in front
			var r: Vector2i = front + dd
			if grid.in_bounds(r) and grid.is_street(r) and grid.crossing(r) == 0:
				garages.append({"road": r, "pts": [g.cell_to_world(front)] + inside, "door": door})
				break
	# No parking in a garage's way: on the road tile a car turns in and out of there,
	# nor on the tiles either side of it along the lane (a parked car is nearly a tile
	# long and stands half on them).
	for gg in garages:
		var ld: Vector2i = grid.lane_dir(gg.road)
		for t in [gg.road, gg.road - ld, gg.road + ld]:
			garage_way[t] = true
	for lot in grid.park_lots:  # nor in front of a parking lot's mouth
		var ld: Vector2i = grid.lane_dir(lot.road)
		for t in [lot.road, lot.road - ld, lot.road + ld]:
			garage_way[t] = true
	var ped = g.pedestrians
	var hydrants := {}
	for wp in g.water_points:
		hydrants[wp.cell] = true
	for nid in (ped.homes if ped != null else []):  # no pedestrians (debug test map): no kerb parking
		var t: Vector2i = ped.node_cell[nid]
		var d: Vector2i = grid.DIRS[ped.node_side[nid]]
		var r: Vector2i = t + d
		if grid.is_street(r) and grid.crossing(r) == 0 and not grid.water_at.has(r) \
				and not grid.is_junction(r) and not kerb_at.has(r) and _kerb_on_right(r, -d) \
				and not g.lamp_roads.has(r) and not hydrants.has(t) and not no_stop.has(r) \
				and not garage_way.has(r) and not _after_corner(r):  # no parking at a lamp or hydrant, or a garage
			var k := {"road": r, "side": -d, "point": nid}
			kerbs.append(k)
			kerb_at[r] = k
	for y in grid.h:
		for x in grid.w:
			var c := Vector2i(x, y)
			if not grid.is_street(c):
				continue
			var lx: int = grid.lane_h(c)
			var ly: int = grid.lane_v(c)
			if (x == 0 and lx > 0) or (x == grid.w - 1 and lx < 0) or (y == 0 and ly > 0) or (y == grid.h - 1 and ly < 0):
				entries.append(c)
			if (x == 0 and lx < 0) or (x == grid.w - 1 and lx > 0) or (y == 0 and ly < 0) or (y == grid.h - 1 and ly > 0):
				exits[c] = true


func target_count() -> int:
	return int(round(game.busy(D.TRAFFIC_CURVE) * D.MAX_CARS))


func moving_count() -> int:
	var n := 0
	for c in cars:
		if c.moving() and not c.service:
			n += 1
	return n


## Cars parked at the kerb (not in a parking lot).
func parked_count() -> int:
	var n := 0
	for c in cars:
		if c.st == c.St.PARKED and c.lot_k < 0:
			n += 1
	return n


## Cars standing in parking lot spots.
func lot_parked_count() -> int:
	var n := 0
	for c in cars:
		if c.st == c.St.PARKED and c.lot_k >= 0:
			n += 1
	return n


func advance(dt: float) -> void:
	if not _populated:
		_populated = true
		for n in int(D.MAX_PARKED * 0.6):
			_spawn_parked()
		for k in grid.park_lots.size():
			for sp: Vector2i in grid.park_lots[k].spots:
				if rng.randf() < D.LOT_START_SHARE:
					_spawn_in_lot(k, sp)
		for n in target_count():
			_spawn_mid_trip()
	_spawn_left -= dt
	if _spawn_left <= 0.0 and moving_count() < target_count():
		_spawn_left = D.CAR_SPAWN_GAP
		_start_a_trip()
	for c in cars.duplicate():
		c.advance(dt)
		if c.done:
			cars.erase(c)
			c.queue_free()
	_release_lots()
	for d in doors:
		var was: float = d.open
		d.advance(dt)
		if (was == 0.0 or was == 1.0) and d.open != was and game.audio:
			game.audio.play_at("door", d.global_position, -20.0, 1.3)
		if d.visible and grid.fuel[grid.idx(d.tile)] <= 0.0:
			d.visible = false  # the garage burnt down


func on_sim_tick() -> void:
	for c in cars:
		c.on_sim_tick()


func _process(delta: float) -> void:
	if game != null and not game.manual_step and game.is_playing():
		advance(delta)
	if game != null:
		update_lights()


## Headlight beams only where they can be seen: at night, on cars on the move in (or
## just outside) the view, at most D.MAX_LIT_CARS of them (nearest the middle first).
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
			if not car.moving() or car.headlights == null:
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
## Never in front of the fire station or hospital, where it would block a bay.
## `car` is a city car or one of the fire service's own vehicles driving without beacons
## (mobile_unit._give_way). Distances run between the two bodies (head and tail tiles), so
## a long vehicle is waited for until its tail is past too.
func emergency_near(car: Node3D) -> bool:
	if no_stop.has(car.cell) or no_stop.has(car.stepping_to):
		return false
	if grid.park_set.has(car.cell) or grid.park_set.has(car.stepping_to) or car.get("end_kind") == "spot":
		return false  # in a parking lot (or turning in): off the road already
	var mine: Array[Vector2i] = car.body_tiles()
	for n in game.units + game.ambulances + game.transports:
		if n == car or not is_instance_valid(n) or not n.alive or not n.drives() or n.path.is_empty():
			continue
		var lb = n.get("light_bar")
		if lb == null or not lb.active:
			continue
		for a in n.body_tiles():
			for b in mine:
				if absi(a.x - b.x) + absi(a.y - b.y) <= D.CAR_YIELD_DIST:
					return true
	return false


## A car on the move stands on (or is driving into) road tile c.
func car_on(c: Vector2i) -> bool:
	for car in cars:
		if car.moving() and (car.covers(c) or car.stepping_to == c):
			return true
	return false


## Road tile c is the first one after a corner: cars drive into the tile behind it from the side. The tail
## of a car parked on c would stand there, in the way of the ones turning.
func _after_corner(c: Vector2i) -> bool:
	var ld: Vector2i = grid.lane_dir(c)
	var behind := c - ld
	for d in [Vector2i(ld.y, ld.x), Vector2i(-ld.y, -ld.x)]:
		var from: Vector2i = behind + d
		if grid.in_bounds(behind) and grid.is_street(behind) and grid.in_bounds(from) and grid.is_street(from) \
				and (grid.is_junction(from) or grid.lane_dir(from) == -d):
			return true
	return false


## A car in traffic holds road tile c (stands on it or is stepping into it).
func car_blocks(c: Vector2i) -> bool:
	for car in cars:
		if car.in_traffic() and (car.covers(c) or (car.stepping_to == c and not car.path.is_empty())):
			return true
	return false


## A car on tile c that is waiting to step onto `from` (head-on with whoever is there).
func car_head_on(c: Vector2i, from: Vector2i) -> bool:
	for car in cars:
		if car.in_traffic() and car.cell == c and not car.path.is_empty() and car.path[0] == from:
			return true
	return false


## A parked car on `car`'s tile or the next one on its route: swing out a little to pass.
func parked_ahead(car: Node3D) -> bool:
	var nxt: Vector2i = car.path[0] if not car.path.is_empty() else car.cell
	var mine: Array[Vector2i] = [car.cell, nxt]
	mine.append_array(car.trail)  # until its tail is past the parked car too
	for o in cars:
		if o != car and o.st == o.St.PARKED and o.lot_k < 0:
			for t in mine:
				if o.covers(t):
					return true
	return false


## Garage entry gg has a car going in or out right now (one at a time: two cars in
## the same doorway would drive into each other).
func garage_busy(gg: Dictionary) -> bool:
	var u = gg.get("user")
	return u != null and is_instance_valid(u) and not u.done and u.st == u.St.GLIDE


## A car parked or pulled over at the kerb of road tile c (fire service vehicles swing
## out to pass it), or null.
func kerb_car_near(c: Vector2i) -> Node3D:
	for car in cars:
		if car.covers(c) and (car.st == car.St.PARKED or car.st == car.St.YIELDING) and absf(car._side) > 0.1:
			return car
	return null


func _parked_at(c: Vector2i) -> bool:
	for car in cars:
		if car.st == car.St.PARKED and car.covers(c):
			return true
	return false


## `car` may park at the kerb of road tile c: no other parked car stands on c or on
## the tiles `car`'s own tail covers there.
func can_park(car: Node3D, c: Vector2i) -> bool:
	if not kerb_at.has(c) or fire_near(c):
		return false
	var mine: Array[Vector2i] = [c]
	if car.cell == c:
		mine.append_array(car.trail)
	for o in cars:
		if o == car or o.done:
			continue
		for t in mine:  # parked or still driving: nobody may stand where this car's body goes
			if o.covers(t):
				return false
	var taken: Dictionary = game.claimed_tiles(car)  # nor on a fire service vehicle or its parking spot
	return not mine.any(func(t: Vector2i) -> bool: return taken.has(t))


## Parked at the kerb: the driver gets out and walks to a door.
func driver_gets_out(car: Node3D) -> void:
	if kerb_at.has(car.cell):
		game.pedestrians.spawn_from(kerb_at[car.cell].point)


## The way the lane on road tile c runs.
func lane_dir(c: Vector2i) -> Vector2i:
	return grid.lane_dir(c)


## Cars park on the right of their lane (keep right): the sidewalk on road tile c's
## side `side` is on a driver's right there. Never on a one-way street: it is one lane
## wide, a parked car would block it.
func _kerb_on_right(c: Vector2i, side: Vector2i) -> bool:
	if grid.one_way.has(c):
		return false
	var d: Vector2i = grid.lane_dir(c)
	return d == Vector2i.ZERO or Vector2i(-d.y, d.x) == side


## Outward direction at map edge tile c.
func _out_dir(c: Vector2i) -> Vector2i:
	if c.x == 0:
		return Vector2i(-1, 0)
	if c.x == grid.w - 1:
		return Vector2i(1, 0)
	if c.y == 0:
		return Vector2i(0, -1)
	return Vector2i(0, 1)


## A point past the map edge beyond edge tile c (cars drive off to there): far enough out that a
## body of length `length` has its tail over the edge as well.
func off_map_point(c: Vector2i, length := 0.0) -> Vector3:
	var d := _out_dir(c)
	return game.cell_to_world(c) + Vector3(d.x, 0, d.y) * maxf(D.TILE_M * 1.5, D.TILE_M * 0.6 + length - D.VEHICLE_NOSE)


## Cars (other than `car`) on their way to park at a kerb.
func _heading_to_kerb(car: Node3D) -> int:
	var n := 0
	for c in cars:
		if c != car and c.st == c.St.DRIVING and c.end_kind == "kerb":
			n += 1
	return n


## Plan the rest of `car`'s trip from its tile to a kerb, a garage or the map edge.
func plan_trip(car: Node3D, allow_kerb := true) -> bool:
	var start: Vector2i = car.cell
	if not grid.park_set.has(start):
		_leave_lot_queue(car)  # a lot spot it was heading for is free again
	var roll := rng.randf()
	var how := "exit"
	var goals := {}
	var by_road := {}
	var lot_spot := Vector2i(-1, -1)
	var lot_k := -1
	if roll < 0.45 and allow_kerb and rng.randf() < D.LOT_TRIP_SHARE and not grid.park_lots.is_empty():
		lot_k = rng.randi() % grid.park_lots.size()
		var lot: Dictionary = grid.park_lots[lot_k]
		var free := free_spots(lot_k)
		if not free.is_empty() and not lot_closed.has(lot_k) and not fire_near(lot.road):
			how = "lot"
			lot_spot = free[rng.randi() % free.size()]
			goals[lot.road] = true
	if how == "lot":
		pass
	elif roll < 0.45 and allow_kerb and parked_count() + _heading_to_kerb(car) < D.MAX_PARKED and not kerbs.is_empty():
		how = "kerb"
		for t in 5:
			var k: Dictionary = kerbs[rng.randi() % kerbs.size()]
			if not _parked_at(k.road):
				goals[k.road] = true
	elif roll < 0.8 and not garages.is_empty():
		how = "garage"
		for t in 4:
			var gg: Dictionary = garages[rng.randi() % garages.size()]
			goals[gg.road] = true
			by_road[gg.road] = gg
	goals.erase(start)
	if goals.is_empty():
		how = "exit"
	if how == "exit":
		goals = exits.duplicate()
		goals.erase(start)
	# Round fire service vehicles standing in the road too, or cars would queue behind one until it leaves.
	var held: Dictionary = game.standing_tiles(car)
	var ok := func(c: Vector2i) -> bool: return grid.is_street(c) and not fire_near(c) and not grid.flood_set.has(c) and not held.has(c)
	var p: Array[Vector2i] = car_path(start, goals, ok)
	if p.is_empty() and not held.is_empty():
		held.clear()
		p = car_path(start, goals, ok)
	if p.size() < 4 and how != "exit":
		how = "exit"
		goals = exits.duplicate()
		goals.erase(start)
		p = car_path(start, goals, ok)
	if p.size() < 2:
		return false
	p.remove_at(0)
	car.start_trip(p, how, by_road.get(p[p.size() - 1], {}))
	if how == "lot":
		car.lot_k = lot_k
		car.lot_spot = lot_spot
	return true


## A car's route: keeping to its lanes (no U-turn across the centre line in the middle
## of a block, where it would stand across the road; no driving up the wrong lane),
## or, only when there is no such way, any way the one-way streets allow.
func car_path(from: Vector2i, goals: Dictionary, ok: Callable) -> Array[Vector2i]:
	var p: Array[Vector2i] = grid.road_path(from, goals, ok, true, true)
	if p.is_empty():
		p = grid.road_path(from, goals, ok, true)
	return p


## A tow truck's route to a crash: the short way, like the fire service without beacons (it may turn round in
## the street); with `passing`, one past a vehicle standing in the road. On its way out it drives like any car.
func tow_path(car: Node3D, goals: Dictionary, ok: Callable, how: String, passing := false) -> Array[Vector2i]:
	if how != "tow" and not passing:
		return car_path(car.cell, goals, ok)
	return grid.road_path(car.cell, goals, ok, true, false, passing)


## Re-plan after the planned end fell through (kerb taken): anywhere but a kerb.
func new_goal(car: Node3D) -> void:
	if not plan_trip(car, false):
		stuck(car)


## Stuck in traffic (or cut off by fire): park up here if there is a kerb, else try
## another way; failing both it keeps waiting.
func stuck(car: Node3D) -> void:
	if grid.park_set.has(car.cell):
		car.blocked_for = 0.0  # in a parking lot: wait (the way out clears)
		return
	if car.end_kind == "spot":  # turning into a lot and the way in stays blocked: drive on
		_leave_lot_queue(car)
		car.blocked_for = 0.0
		plan_trip(car, false)
		return
	_leave_lot_queue(car)  # (it was heading for a lot: that spot is free again)
	if car.service:  # tow trucks keep trying
		car.blocked_for = 0.0
		if car.tow_wreck != null and is_instance_valid(car.tow_wreck):
			_route_service(car, car.tow_goals, "tow")
		else:
			plan_exit(car)
		return
	if can_park(car, car.cell):
		car.park_here()
		car.stepping_to = Vector2i(-1, -1)
		return
	car.blocked_for = 0.0
	plan_trip(car, false)


## Off the map from here (tow trucks done at a crash, or with nowhere else to go).
func plan_exit(car: Node3D) -> void:
	var goals := exits.duplicate()
	goals.erase(car.cell)
	_route_service(car, goals, "exit")


func _route_service(car: Node3D, goals: Dictionary, how: String) -> bool:
	# Round the fire service vehicles standing in the road, if there is a way (see plan_trip).
	# Crews standing on the road count too: it stops where nobody stands, if it can.
	var held: Dictionary = game.standing_tiles(car)
	for n in game.units + game.crews:
		if is_instance_valid(n) and n.alive and not n.drives() and n.riding == null and not n.at_home and n.path.is_empty():
			held[n.cell] = true
	held.erase(car.cell)
	var ok := func(c: Vector2i) -> bool: return (grid.is_street(c) or grid.park_set.has(c)) and not fire_near(c) \
		and not grid.blocked_set.has(c) and not grid.flood_set.has(c) and not held.has(c)
	var free := {}
	for c: Vector2i in goals:
		if not held.has(c) and not game.vehicle_parked_at(c, car, true):
			free[c] = true
	var p: Array[Vector2i] = []
	if not free.is_empty():
		p = tow_path(car, free, ok, how)
	if p.is_empty() and how == "tow" and not car.tow_wreck.has_method("tow_goals"):
		p = tow_path(car, _tow_further_off(car, held), ok, how)
	if p.is_empty() and not held.is_empty():
		held.clear()
		p = tow_path(car, goals, ok, how)
	if p.is_empty():
		return false
	p.remove_at(0)
	car.start_trip(p, how)
	return true


## The road tiles within D.TOW_ROOM tiles of its wreck that tow truck `car` can hook up from when the ones right
## beside it are all taken (`held`).
func _tow_further_off(car: Node3D, held: Dictionary) -> Dictionary:
	var out := {}
	var t: Vector2i = car.tow_wreck.tile_of(car.tow_k)
	for y in range(-D.TOW_ROOM, D.TOW_ROOM + 1):
		for x in range(-D.TOW_ROOM, D.TOW_ROOM + 1):
			var c := t + Vector2i(x, y)
			if grid.in_bounds(c) and grid.is_street(c) and not grid.blocked_set.has(c) and not grid.lot_set.has(c) \
					and not held.has(c) and not game.vehicle_parked_at(c, car, true) and c != car.cell:
				out[c] = true
	return out


## Fallen tree f left too long: the nearest ambient car on the move within FALLEN_CAR_REACH tiles of road
## tile c (just short of the tree in its lane) drives there and runs into the tree (crashed_into_tree).
## The car, or null when no car can get there now.
func send_into_tree(f: Node3D, c: Vector2i) -> Node3D:
	var best: Node3D = null
	var best_p: Array[Vector2i] = []
	var best_n := 999999
	for car in cars:
		if car.service or car.done or car.st != car.St.DRIVING or car.lot_k >= 0 or car.burning \
				or car.end_kind in ["spot", "lot", "lot_out", "crash"] or grid.park_set.has(car.cell):
			continue
		if maxi(absi(car.cell.x - c.x), absi(car.cell.y - c.y)) > D.FALLEN_CAR_REACH or car.cell == c:
			continue
		var p: Array[Vector2i] = car_path(car.cell, {c: true}, car.passable)
		if p.size() >= 2 and p.size() < best_n:
			best = car
			best_p = p
			best_n = p.size()
	if best == null:
		return null
	_leave_lot_queue(best)
	best_p.remove_at(0)
	best.set_meta("tree", f)
	best.start_trip(best_p, "crash")
	return best


## Car `car` got to the tile in front of its fallen tree: it hits the tree (a crash call there).
func crashed_into_tree(car: Node3D) -> void:
	var f: Node3D = car.get_meta("tree", null)
	if f == null or not is_instance_valid(f) or not f.open() or not game.incident_dir.crash_at_tree(f, car):
		plan_trip(car, false)  # the road is clear again (or no room): it drives on


## Ambient cars on road tile c are moved off it (a crash is about to happen there).
func clear_tile(c: Vector2i) -> void:
	for car in cars.duplicate():
		if not car.service and (car.covers(c) or car.stepping_to == c):
			cars.erase(car)
			car.queue_free()


## A tow truck is on its way to car k of crash w, or at work on it.
func tow_coming(w: Node3D, k: int) -> bool:
	return cars.any(func(c) -> bool: return c.service and c.tow_wreck == w and c.tow_k == k)


## A tow truck drives in over the map edge for car k of crash w, by the nearest road that is free there.
func send_tow(w: Node3D, k: int) -> void:
	var t: Vector2i = w.tile_of(k)
	var goals := {}
	if w.has_method("tow_goals"):
		goals = w.tow_goals(k)  # (a burnt-out car in a parking lot: from its aisle tile)
	for d in grid.DIRS:
		var n: Vector2i = t + d
		if goals.is_empty() and grid.is_street(n) and not grid.blocked_set.has(n) and not grid.lot_set.has(n):
			goals[n] = true
	if goals.is_empty() or entries.is_empty():
		return
	var order := entries.duplicate()
	order.shuffle()
	order.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return absi(a.x - t.x) + absi(a.y - t.y) < absi(b.x - t.x) + absi(b.y - t.y))
	for e in order:
		if not _free_road(e):
			continue
		var car := _new_car(e, "tow_truck")
		car.service = true
		car.tow_wreck = w
		car.tow_k = k
		car.tow_goals = goals
		if grid.park_lot_of.has(t):
			lot_user[grid.park_lot_of[t]] = car  # the tow truck has the lot to itself
		car.position = off_map_point(e)
		car._face(game.cell_to_world(e))
		car.start_glide([game.cell_to_world(e)], false, "drive")
		if not _route_service(car, goals, "tow"):
			cars.erase(car)
			car.free()
			continue
		return


func _new_car(at: Vector2i, model := "") -> Node3D:
	var car := CarScript.new()
	car.mgr = self
	car.model_name = model if model != "" else ("car_hatch" if rng.randf() < 0.4 else "car_sedan")
	car.body_mat = game.make_mat(COLORS[rng.randi() % COLORS.size()])
	add_child(car)
	car.setup(game, at)
	cars.append(car)
	return car


## Room for a car to come onto lane tile c (out of a garage, away from the kerb, in over
## the map edge): c is free, and so is the lane behind it that its body will cover.
func _free_road(c: Vector2i) -> bool:
	if game.tile_taken(c, null) or car_on(c) or fire_near(c):
		return false
	var back: Vector2i = -lane_dir(c)
	for k in D.trail_tiles(D.vehicle_size("tow_truck")[0]):  # the longest car on the road
		var t: Vector2i = c + back * (k + 1)
		if grid.in_bounds(t) and (car_on(t) or game.tile_taken(t, null)):
			return false
	return true


## Start of the shift: a car already parked at a free kerb.
func _spawn_parked() -> void:
	if kerbs.is_empty():
		return
	var k: Dictionary = kerbs[rng.randi() % kerbs.size()]
	# Its tail stands on the tile behind: no parked car may be there either, and neither tile closed.
	var back: Vector2i = k.road - lane_dir(k.road)
	if _parked_at(k.road) or _parked_at(back) or fire_near(k.road) or grid.blocked_set.has(k.road) or grid.blocked_set.has(back):
		return
	var car := _new_car(k.road)
	car.park_now(k.road, lane_dir(k.road))


## Start of the shift: a car already out on the road.
func _spawn_mid_trip() -> void:
	if kerbs.is_empty():
		return
	var c: Vector2i = (kerbs[rng.randi() % kerbs.size()] as Dictionary).road
	if not _free_road(c) or _parked_at(c):
		return
	var car := _new_car(c)
	if not plan_trip(car):
		cars.erase(car)
		car.free()


## One more car sets off: pulls away from the kerb, backs out of a garage or drives
## in over the map edge.
func _start_a_trip() -> void:
	var roll := rng.randf()
	if roll < 0.35 and parked_count() > int(D.MAX_PARKED * D.MIN_PARKED_SHARE):
		var parked: Array = cars.filter(func(c): return c.st == c.St.PARKED and c.lot_k < 0 and not fire_near(c.cell))
		if not parked.is_empty():
			var car: Node3D = parked[rng.randi() % parked.size()]
			if _free_road(car.cell):
				plan_trip(car, false)
			return
	if roll < 0.75 and not garages.is_empty():
		var gg: Dictionary = garages[rng.randi() % garages.size()]
		if not _free_road(gg.road) or garage_busy(gg):
			return
		var car := _new_car(gg.road)
		gg.user = car
		var pts: Array = gg.pts.duplicate()
		pts.reverse()
		car.position = pts[0]  # inside the garage, out of sight
		pts.remove_at(0)
		pts.append(game.cell_to_world(gg.road))
		car.start_glide(pts, true, "drive", gg.door)
		if not plan_trip(car):
			car.path.clear()
			car.end_kind = "garage"
			car.garage = gg  # nowhere to go after all: back in again
		return
	if entries.is_empty():
		return
	var e: Vector2i = entries[rng.randi() % entries.size()]
	if not _free_road(e):
		return
	var car := _new_car(e)
	car.position = off_map_point(e)
	car._face(game.cell_to_world(e))
	car.start_glide([game.cell_to_world(e)], false, "drive")
	if not plan_trip(car):
		car.path.clear()


# ---------------------------------------------------------------- parking lots

## Spot s of a parking lot is taken: a car parked or heading there, a fire service
## vehicle on it or on its way to it, or a burnt-out car (blocked). `me` doesn't count.
func spot_taken(s: Vector2i, me: Node = null) -> bool:
	if grid.blocked_set.has(s):
		return true
	for c in cars:
		if c != me and not c.done and (c.lot_spot == s or c.cell == s):
			return true
	for u in game.units + game.transports + game.ambulances:
		if u != me and is_instance_valid(u) and u.alive and u.drives() \
				and (u.cell == s or u.goal == s or u.stepping_to == s or u.get("park") == s):
			return true
	return false


## Free spots of parking lot k (none while a car burns there).
func free_spots(k: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if lot_closed.has(k):
		return out
	for sp: Vector2i in grid.park_lots[k].spots:
		if not spot_taken(sp) and not fire_near(sp):
			out.append(sp)
	return out


## Someone other than `me` is moving in parking lot k (or a car burns there).
func lot_busy(k: int, me: Node = null) -> bool:
	var f = lot_closed.get(k)
	if f != null and is_instance_valid(f):
		return me == null or not me.service
	var u = lot_user.get(k)
	return u != null and is_instance_valid(u) and u != me and not u.done


## `car` is on the lane tile in front of its lot's mouth: turn in and drive to its spot.
## False if it can't now (someone moving in the lot, its spot gone): it drives on.
func enter_lot(car: Node3D) -> bool:
	var k: int = car.lot_k
	if k < 0 or car.lot_spot.x < 0:
		return false
	var lot: Dictionary = grid.park_lots[k]
	if car.cell != lot.road or lot_busy(k, car) or spot_taken(car.lot_spot, car) or fire_near(car.lot_spot):
		return false
	lot_user[k] = car
	car.path = grid.lot_route(lot, lot.road, car.lot_spot)
	car.goal = car.lot_spot
	car.end_kind = "spot"
	car.blocked_for = 0.0
	return true


## Nosed into its spot: parked for a while (the lot is free again).
func parked_in_lot(car: Node3D) -> void:
	car.st = car.St.PARKED
	car.path.clear()
	car.stepping_to = Vector2i(-1, -1)
	car.trail.clear()  # in its own spot: holds no aisle or road
	car.park_left = rng.randf_range(D.LOT_STAY_MIN, D.LOT_STAY_MAX)
	if lot_user.get(car.lot_k) == car:
		lot_user.erase(car.lot_k)


## Time to go: back out of the spot onto the aisle, then out through the mouth. Waits
## (tries again a second later) while someone else moves in the lot.
func leave_lot(car: Node3D) -> void:
	var k: int = car.lot_k
	if car.cell != car.lot_spot or not grid.spot_front.has(car.cell):
		_leave_lot_queue(car)  # (not in its spot after all: an ordinary parked car)
		return
	var lot: Dictionary = grid.park_lots[k]
	var p: Array[Vector2i] = grid.lot_route(lot, car.cell, lot.road)
	if lot_busy(k, car) or game.tile_taken(p[0], car) or fire_near(car.cell):
		car.park_left = 1.0
		return
	lot_user[k] = car
	car.path = p
	car.goal = lot.road
	car.end_kind = "lot_out"
	car.st = car.St.DRIVING
	car.backing = 2  # reversing out: the nose stays pointing into the spot
	car.blocked_for = 0.0


## Out on the lane in front of the lot: the lot is free again; on with the trip.
func left_lot(car: Node3D) -> void:
	_leave_lot_queue(car)
	car.backing = 0
	if not plan_trip(car, false):
		car.end_kind = "lot_out"  # nowhere to go from here yet: tries again next frame


## `car` no longer holds a lot or a spot.
func _leave_lot_queue(car: Node3D) -> void:
	if car.lot_k >= 0 and lot_user.get(car.lot_k) == car:
		lot_user.erase(car.lot_k)
	car.lot_k = -1
	car.lot_spot = Vector2i(-1, -1)


## A lot whose user is gone, or a tow truck that has driven out of it: free again.
func _release_lots() -> void:
	for k in lot_user.keys():
		var u = lot_user[k]
		if u == null or not is_instance_valid(u) or u.done:
			lot_user.erase(k)
		elif u.service and u.tow_wreck == null and not grid.park_set.has(u.cell) \
				and not grid.park_set.has(u.stepping_to):
			lot_user.erase(k)  # the tow truck is out with the burnt car


## Start of the shift: a car already parked in spot `sp` of lot k, nose in.
func _spawn_in_lot(k: int, sp: Vector2i) -> void:
	if spot_taken(sp):
		return
	var car := _new_car(sp)
	car.lot_k = k
	car.lot_spot = sp
	var d: Vector2i = sp - grid.spot_front[sp]
	car.park_now(sp, d, false)
	car.park_left = rng.randf_range(0.2, 1.0) * D.LOT_STAY_MAX


## Parked cars in lots that could catch fire (a car fire alarm): standing still in their
## spot, in a lot where nothing else is going on.
func fire_candidates() -> Array:
	var out: Array = []
	for c in cars:
		if c.st == c.St.PARKED and c.lot_k >= 0 and not c.burning and c.cell == c.lot_spot \
				and not lot_closed.has(c.lot_k) and lot_user.get(c.lot_k) == null and not fire_near(c.cell):
			out.append(c)
	return out
