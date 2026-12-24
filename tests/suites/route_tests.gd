extends "res://tests/test_base.gd"
## The fire service takes the short way: home to the bay, over free roads, past a vehicle standing in the
## road, and a tow truck to its crash. Measured against the fewest tiles the streets allow.

const TOWNS := ["elm", "maple", "random"]
const LONGER := 8  # tiles: changing lanes and back costs a few, a way round the block at least twice as many


func _route_tests() -> void:
	var town: String = game.district
	var town_seed: int = game.city_seed
	game.city_seed = 3
	for d in TOWNS:
		game.district = d
		game.station_mgr.reset_station()
		game.station_vehicles.assign(["engine", "ladder"])
		_quiet_start()
		for c in game.traffic.cars.duplicate():
			game.traffic.cars.erase(c)
			c.free()
		_short_ways(d)
	game.district = "square"
	game.station_mgr.reset_station()
	_quiet_start()
	_gap_tests()
	game.district = town
	game.city_seed = town_seed


## Fewest tiles from a to b over the streets, one-way streets obeyed (`obey`), none of the tiles in `off`; -1: no way.
func _fewest(a: Vector2i, b: Vector2i, obey: bool, off := {}) -> int:
	var g: FireGrid = game.grid
	var dist := {a: 0}
	var todo: Array[Vector2i] = [a]
	var head := 0
	while head < todo.size():
		var c := todo[head]
		head += 1
		if c == b:
			return dist[c]
		for d: Vector2i in FireGrid.DIRS:
			var n: Vector2i = c + d
			if dist.has(n) or not g.is_street(n) or g.blocked_set.has(n) or (off.has(n) and n != b):
				continue
			if obey and (g.against_one_way(c, n) or (g.dead_end_set.has(c) and (g.crosses_centre(c, n) or g.wrong_lane(n, d))) \
					or ((g.circle_set.has(c) or g.circle_set.has(n)) and g.wrong_lane(n, d))):
				continue
			dist[n] = dist[c] + 1
			todo.append(n)
	return -1


func _short_ways(town: String) -> void:
	var g: FireGrid = game.grid
	var streets: Array = range(g.mat.size()).map(func(i): return g.cell_of(i)).filter(func(c): return g.is_street(c))
	var eng: Node3D = game.station_mgr.bay_vehicle(0)
	var truck: Node3D = game.station_mgr.bay_vehicle(1)
	eng._leave_home()
	eng.light_bar.active = false
	var long := []
	var tried := 0
	for bay in [0, D.MAX_BAYS - 1]:
		eng.bay = bay
		for k in range(bay, streets.size(), 23):
			var least := _fewest(streets[k], eng.home_turn(), true)
			if least <= 2:  # (no way, or just past the turn: it has to come round)
				continue
			eng.cell = streets[k]
			tried += 1
			var way: Array[Vector2i] = eng.home_route()
			if way.is_empty() or way.back() != eng.home_turn() or way.size() > least + LONGER:
				long.append([streets[k], way.size(), least])
	eng.bay = 0
	check("the way home is the short one, from either side of the station (%s)" % town, tried > 40 and long.is_empty(),
		"%d of %d long: %s" % [long.size(), tried, long.slice(0, 3)])

	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for lit in [true, false]:
		eng.light_bar.active = lit
		long = []
		tried = 0
		var past := []
		var passed := 0
		for k in 60:
			var a: Vector2i = streets[rng.randi() % streets.size()]
			var b: Vector2i = streets[rng.randi() % streets.size()]
			var least := _fewest(a, b, not lit)
			if a == b or g.is_junction(b) or least < 0:
				continue
			eng.cell = a
			eng.trail.clear()
			truck.at_home = true
			var way: Array[Vector2i] = eng._route({b: true})
			tried += 1
			if way.is_empty() or way.size() - 1 > least + LONGER:
				long.append([a, b, way.size() - 1, least])
			# The ladder truck parked along its way, clear of the junctions.
			var at := -1
			for i in range(8, way.size() - 6):
				var ld: Vector2i = g.lane_dir(way[i])
				if at < 0 and ld != Vector2i.ZERO and range(-1, 4).all(func(j): return way[i - j] == way[i] - ld * j \
						and g.is_street(way[i - j]) and not g.is_junction(way[i - j])):
					at = i
			if at < 0:
				continue
			truck.at_home = false
			truck.st = truck.St.PARKED
			truck.path.clear()
			truck.cell = way[at]
			truck.reset_trail(g.lane_dir(way[at]))
			game._standing_frame = -1
			eng.cell = way[at - 6]
			eng.trail.assign([way[at - 7]])
			eng.path.assign(way.slice(at - 5))
			eng.goal = b
			eng.round_tried = Vector2i(-1, -1)
			var off := {}
			for t in truck.body_tiles():
				off[t] = true
			least = _fewest(eng.cell, b, not lit, off)
			if least < 0:
				continue
			passed += 1
			if not game._goes_round(eng) or eng.path.size() > least + LONGER or eng.path.any(func(t): return off.has(t)):
				past.append([eng.cell, b, truck.body_tiles(), eng.path.size(), least])
		var how := "beacons %s, %s" % ["on" if lit else "off", town]
		check("the way over free roads is the short one (%s)" % how, tried > 40 and long.is_empty(),
			"%d of %d long: %s" % [long.size(), tried, long.slice(0, 3)])
		# (Now and then the oncoming lane is no way out: a junction right behind the truck.)
		check("... and past a parked ladder truck by the other lane, not round the block (%s)" % how,
			passed > 15 and past.size() * 20 <= passed, "%d of %d long: %s" % [past.size(), passed, past.slice(0, 3)])
	truck.at_home = true
	eng.path.clear()

	var tow: Node3D = game.traffic._new_car(streets[0], "tow_truck")
	tow.service = true
	long = []
	tried = 0
	for k in 40:
		var a: Vector2i = game.traffic.entries[rng.randi() % game.traffic.entries.size()]
		var b: Vector2i = streets[rng.randi() % streets.size()]
		var least := _fewest(a, b, true)
		if a == b or least < 0:
			continue
		tow.cell = a
		tried += 1
		var way: Array[Vector2i] = game.traffic.tow_path(tow, {b: true}, func(c): return g.is_street(c), "tow")
		if way.is_empty() or way.size() - 1 > least + LONGER:
			long.append([a, b, way.size() - 1, least])
	check("a tow truck takes the short way to a crash (%s)" % town, tried > 25 and long.is_empty(),
		"%d of %d long: %s" % [long.size(), tried, long.slice(0, 3)])
	game.traffic.cars.erase(tow)
	tow.free()


## Coming home up the oncoming lane, an engine lets the car in it go by first, and a car waits for an engine
## that is on its way up that lane.
func _gap_tests() -> void:
	var g: FireGrid = game.grid
	for c in game.traffic.cars.duplicate():
		game.traffic.cars.erase(c)
		c.free()
	var eng: Node3D = game.station_mgr.bay_vehicle(0)
	var mouth: Vector2i = eng.home_mouth()
	var turn: Vector2i = eng.home_turn()
	var ld: Vector2i = g.lane_dir(mouth)
	var from: Vector2i = turn + ld * 7  # coming up to the bay in the opposite lane
	for car_first in [true, false]:
		eng._leave_home()
		eng.light_bar.active = false
		eng.cell = from
		eng.position = game.cell_to_world(from)
		eng._face(eng.position - Vector3(ld.x, 0, ld.y))
		eng.reset_trail(-ld)
		eng.snap_model()
		eng.against.clear()
		eng.order_return()
		var up: bool = eng.path.has(mouth + ld)
		var start: Vector2i = mouth - ld * (0 if car_first else 7)
		var car: Node3D = game.traffic._new_car(start)
		car._face(game.cell_to_world(start + ld))
		var trip: Array[Vector2i] = []
		for i in range(1, 16):
			if g.is_street(start + ld * i):
				trip.append(start + ld * i)
		car.start_trip(trip, "exit")
		var met := [0.0]  # seconds they stood nose to nose, each wanting the other's tile
		var home := run_until(func():
			if is_instance_valid(car) and not car.path.is_empty() and not eng.path.is_empty() \
					and car.path[0] == eng.cell and eng.path[0] == car.cell:
				met[0] += DT
			return eng.at_home, 60.0)
		check("an engine comes home up the oncoming lane without meeting a car head-on (%s)" % ("the car first" if car_first else "the engine first"),
			up and home and met[0] < 0.5, "up the lane %s, home %s, head-on for %.1f s" % [up, home, met[0]])
		if is_instance_valid(car):
			game.traffic.cars.erase(car)
			car.free()
