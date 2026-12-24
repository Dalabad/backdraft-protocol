extends "res://tests/test_base.gd"
## Car accidents: crashes, trapped people, fuel spills, foam, tow trucks. Cats up trees (cat_call.gd).
## Bin fires (bin_fire.gd). Fallen trees (fallen_tree.gd). Grass fires (grass_fire.gd). Gas leaks (gas_leak.gd).
## Floods (flood.gd).

const AttackCrewScript = preload("res://scripts/units/attack_crew.gd")
const AmbulanceScript = preload("res://scripts/units/ambulance.gd")
const FloodScript = preload("res://scripts/world/flood.gd")
const UnitHelp = preload("res://scripts/core/unit_help.gd")
const HelpSignal = preload("res://scripts/ui/help_signal.gd")


# ------------------------------------------------------------------ accidents

## Street tile next to (not on) crash w, within deck gun range of its spills, that an engine can park on.
func _crash_spot(w: Node3D) -> Vector2i:
	var g: FireGrid = game.grid
	var best := Vector2i(-1, -1)
	var best_d := INF
	for i in g.mat.size():
		var c := g.cell_of(i)
		if not g.is_street(c) or g.blocked_set.has(c) or g.spill_set.has(c) or g.lot_set.has(c):
			continue
		var worst := 0.0
		for sp in w.spills:
			worst = maxf(worst, Vector2(sp - c).length())
		if worst > D.ENGINE_RANGE - 0.5:
			continue
		var d := Vector2(c - w.tiles[0]).length()
		if d >= 2.0 and d < best_d:
			best_d = d
			best = c
	return best


## Several vehicles sent to one crash each park on tiles of their own, and clear of a city car
## parked at the kerb there.
func _crash_parking_tests() -> void:
	print("  --- vehicles at a crash never park on top of each other")
	for sd in [2, 4, 5, 9, 13, 22, 31, 38]:
		game.station_mgr.reset_station()
		_quiet_start(sd)
		game.incident_dir.accident(1, true)
		if game.accidents.is_empty():
			check("a crash to park at", false)
			return
		var w: Node3D = game.accidents[0]
		var at: Vector2i = w.tiles[0]
		var spot := _crash_spot(w)
		var ld: Vector2i = game.grid.lane_dir(spot)
		var car: Node3D = game.traffic._new_car(spot)
		car.park_now(spot, ld)
		var sent: Array = []
		for id in ["engine", "ladder", "engine", "carrier"]:
			var v: Node3D = game.station_mgr.spawn_vehicle(id)
			v.order_move(at if id != "engine" else spot)
			sent.append(v)
			game.step(float(sd) * 0.3)  # they set off at different times
		run_until(func(): return sent.all(func(v): return is_instance_valid(v) and v.path.is_empty()), 120.0)
		var on := {}
		var shared: Array = []
		for v in sent + [car]:
			if not is_instance_valid(v) or (v == car and car.st != car.St.PARKED):
				continue
			for t in v.body_tiles():
				if on.has(t):
					shared.append(t)
				on[t] = true
		check("four vehicles at one crash stand on tiles of their own (%d)" % sd,
			sent.all(func(v): return is_instance_valid(v) and v.path.is_empty()) and shared.is_empty(),
			"shared %s, at %s" % [shared, sent.map(func(v): return v.body_tiles() if is_instance_valid(v) else [])])


## The body of vehicle v on the ground as drawn: [middle, unit vector along it, half length, half width].
func _body_box(v: Node3D) -> Array:
	return _box_at(v.size_id(), v.model.global_transform)


## The same for a vehicle of size `id` whose model is at `at`.
func _box_at(id: String, at: Transform3D) -> Array:
	var size := D.vehicle_size(id)
	var mid := at * Vector3(0.0, 0.0, size[0] * 0.5 - D.VEHICLE_NOSE)
	return [Vector2(mid.x, mid.z), Vector2(at.basis.z.x, at.basis.z.z).normalized(), size[0] * 0.5, size[1] * 0.5]


## How far (u) the bodies of two vehicles reach into each other; negative: the gap between them.
func _overlap(a: Node3D, b: Node3D) -> float:
	return _box_overlap(_body_box(a), _body_box(b))


## The same for two boxes of _body_box.
func _box_overlap(p: Array, q: Array) -> float:
	var off: Vector2 = q[0] - p[0]
	var least := INF
	for ax: Vector2 in [p[1], p[1].orthogonal(), q[1], q[1].orthogonal()]:
		var reach := 0.0
		for r in [p, q]:
			reach += r[2] * absf(ax.dot(r[1])) + r[3] * absf(ax.dot(r[1].orthogonal()))
		least = minf(least, reach - absf(off.dot(ax)))
	return least


const TOWNS := ["elm", "maple", "random"]
const TOUCH := 0.2  # u: less than this is mirrors and bumpers, not one vehicle inside another
const DEEP := 0.75  # u: half the width of a fire engine


## A ladder truck parked lengthwise in a street with its body over a junction that the way home of an
## airport engine (GTLF) standing out in town crosses: {gtlf, ladder}, or {} if the town has no such place.
func _truck_across_way_home(town: String) -> Dictionary:
	game.district = town
	game.station_mgr.reset_station()
	game.station_vehicles.assign(["engine_gtlf", "ladder"])
	_quiet_start()
	var g: FireGrid = game.grid
	for c in game.traffic.cars.duplicate():  # an empty town: only the vehicles under test move
		game.traffic.cars.erase(c)
		c.free()
	var gtlf: Node3D = game.station_mgr.bay_vehicle(0)
	var truck: Node3D = game.station_mgr.bay_vehicle(1)
	var run := _far_street()
	if run.x < 0 or not gtlf.order_move(run) or not run_until(func(): return gtlf.path.is_empty(), 120.0):
		return {}
	var way: Array[Vector2i] = gtlf.home_route()
	for k in range(6, way.size() - 8):
		var d := way[k] - way[k - 1]
		if not g.is_junction(way[k]) or g.is_junction(way[k - 1]):
			continue
		for p in [Vector2i(-d.y, d.x), Vector2i(d.y, -d.x)]:
			var stand: Vector2i = way[k] + p * 2
			if range(4).any(func(i): return not g.is_street(stand - p * i) or way.has(stand - p * i) != (i == 2)) \
					or g.is_junction(stand):
				continue
			truck.at_home = false
			truck.st = truck.St.PARKED
			truck.cell = stand
			truck.position = game.cell_to_world(stand)
			truck.park_pos = truck.position
			truck.look_at(truck.position + Vector3(p.x, 0.0, p.y), Vector3.UP)
			truck.reset_trail(p)
			truck.snap_model()
			return {"gtlf": gtlf, "ladder": truck}
	return {}


## The street tile between junctions furthest from the station.
func _far_street() -> Vector2i:
	var g: FireGrid = game.grid
	var best := Vector2i(-1, -1)
	var from: Vector2i = g.bay_apron(0)
	for i in g.mat.size():
		var c: Vector2i = g.cell_of(i)
		if g.is_street(c) and not g.is_junction(c) and game.park_clear(c) \
				and (best.x < 0 or (c - from).length_squared() > (best - from).length_squared()):
			best = c
	return best


## FIREGAME-194: vehicles do not drive through each other or stop inside each other, and all of them
## still get home. Measured on the bodies as drawn, not on the tiles they hold.
func _clipping_tests() -> void:
	print("  --- a vehicle on its way home goes round a ladder truck standing across the junction")
	var town: String = game.district
	var town_seed: int = game.city_seed
	game.city_seed = 3
	var tried := 0
	for d in TOWNS:
		var set_up := _truck_across_way_home(d)
		if set_up.is_empty():
			continue
		tried += 1
		var gtlf: Node3D = set_up.gtlf
		var truck: Node3D = set_up.ladder
		var worst := [-INF]
		gtlf.order_return()
		var home := run_until(func():
			worst[0] = maxf(worst[0], _overlap(gtlf, truck))
			return gtlf.at_home, 240.0)
		check("the GTLF gets home without driving through the ladder truck (%s)" % d, home and worst[0] < TOUCH,
			"home %s, deepest %.2f, truck on %s" % [home, worst[0], truck.body_tiles()])
	check("towns with a ladder truck across the way home", tried > 0, "%d" % tried)
	print("  --- no deadlock")
	# Every other street closed: no way round, so it squeezes past in the end.
	for d in TOWNS:
		var set_up := _truck_across_way_home(d)
		if set_up.is_empty():
			continue
		var gtlf: Node3D = set_up.gtlf
		var way: Array[Vector2i] = gtlf.home_route()
		var g: FireGrid = game.grid
		for i in g.mat.size():
			var c: Vector2i = g.cell_of(i)
			if g.is_street(c) and not way.has(c) and not gtlf.covers(c):
				g.blocked_set[c] = true
		gtlf.order_return()
		check("with no way round it still gets home", run_until(func(): return gtlf.at_home, 240.0),
			"at %s, waited %.1f" % [gtlf.cell, gtlf.blocked_for])
		break
	_corner_parking_tests()
	_crowd_tests()
	game.district = town
	game.city_seed = town_seed


## Sent to the first tile past a junction, a ladder truck parks clear of the junction (as a rule: there
## may be no such place close by, or it comes up the wrong lane) and holds the tiles its body stands on,
## also when it came round the corner.
func _corner_parking_tests() -> void:
	game.district = "square"
	game.station_mgr.reset_station()
	game.station_vehicles.assign(["ladder"])
	_quiet_start(5)
	var g: FireGrid = game.grid
	var truck: Node3D = game.station_mgr.bay_vehicle(0)
	var wrong := []
	var across := {}  # where it was sent -> it stands on a junction
	var sent := 0
	for i in g.mat.size():
		var c: Vector2i = g.cell_of(i)
		var d: Vector2i = g.lane_dir(c)
		if sent >= 6 or i % 5 != 0 or not g.is_street(c) or g.is_junction(c) or not g.is_junction(c - d) \
				or range(1, 6).any(func(k): return not g.is_street(c + d * k) or g.is_junction(c + d * k)):
			continue
		sent += 1
		truck.order_move(c)
		run_until(func(): return truck.path.is_empty() and truck.is_parked(), 120.0)
		run_until(func(): return false, 3.0)  # lined up with the road
		var box := _body_box(truck)
		for s in [-0.8, -0.4, 0.0, 0.4, 0.8]:
			var p: Vector2 = Vector2(truck.position.x, truck.position.z) + box[1] * (box[2] * (1.0 + s) - D.VEHICLE_NOSE)
			var t: Vector2i = game.world_to_cell(Vector3(p.x, 0.0, p.y))
			if g.is_junction(t):
				across[c] = truck.body_tiles()
			if not truck.covers(t):
				wrong.append([c, truck.body_tiles(), t])
	check("parked near a corner, the ladder truck holds the tiles under its body", sent >= 3 and wrong.is_empty(),
		"%d sent, wrong %s" % [sent, wrong])
	check("... and as a rule keeps off the junction", across.size() * 2 <= sent, "%d of %d on one: %s" % [across.size(), sent, across])


## Five vehicles sent to the same place in the middle of town, then all called home at once: nobody gets
## stuck. As the last resort they still squeeze past each other, so the time they spend deep inside one
## another is limited, not zero (4-26 s over the three towns with seeds 1-8; 41 s and more before FIREGAME-194).
func _crowd_tests() -> void:
	var inside := [0.0]
	for d in TOWNS:
		game.district = d
		game.station_mgr.reset_station()
		game.station_vehicles.assign(["engine_gtlf", "ladder", "engine", "carrier", "engine_lf8"])
		_quiet_start()
		var g: FireGrid = game.grid
		var all: Array = range(5).map(func(k): return game.station_mgr.bay_vehicle(k))
		var to := Vector2i(-1, -1)
		var mid := Vector2i(g.w / 2, g.h / 2)
		for i in g.mat.size():
			var c: Vector2i = g.cell_of(i)
			if g.is_street(c) and not g.is_junction(c) and game.park_clear(c) \
					and (to.x < 0 or (c - mid).length_squared() < (to - mid).length_squared()):
				to = c
		var look := func() -> void:
			var out: Array = all.filter(func(v): return not v.at_home and not g.lot_set.has(v.cell))
			for i in out.size():
				for j in i:
					if _overlap(out[i], out[j]) > DEEP:
						inside[0] += DT
		for v in all:
			v.order_move(to)
		var there := run_until(func():
			look.call()
			return all.all(func(v): return v.path.is_empty()), 180.0)
		for v in all:
			v.order_return()
		var home := run_until(func():
			look.call()
			return all.all(func(v): return v.at_home), 300.0)
		check("five vehicles at one corner all arrive and all get home (%s)" % d, there and home,
			"%s" % [all.filter(func(v): return not v.at_home).map(func(v): return [v.size_id(), v.cell, v.blocked_for])])
	check("... and seldom drive or stand deep inside each other on the way", inside[0] < 35.0, "%.1f s" % inside[0])


## Nobody waits for somebody who waits for them: the ambulance loads beside vehicles that stand where it
## wanted to stop, a carrier drives off when it is told to, and over a long shift no vehicle with somewhere to
## go stands still.
func _stall_tests() -> void:
	var town: String = game.district
	var town_seed: int = game.city_seed
	game.city_seed = 3
	print("  --- a carrier stands where the ambulance wants to stop")
	var late := []
	var stays := []
	var tried := 0
	for d in TOWNS:
		game.district = d
		game.station_mgr.reset_station()
		game.station_vehicles.assign(["carrier_mzf"])
		for k in 3:
			for with_order in [false, true]:
				_quiet_start(k + 1)
				var van: Node3D = game.station_mgr.bay_vehicle(0)
				var crew: Node3D = van.dropped
				var spots: Array = range(game.grid.mat.size()).map(func(i): return game.grid.cell_of(i)).filter(
					func(c): return not game.grid.is_junction(c) and game.is_drop_tile(c))
				van.order_move(spots[spots.size() * (k + 1) / 4])
				run_until(func(): return van.is_parked() and not van.loaded, 120.0)
				run_until(func(): return false, 3.0)
				var at: Vector2i = van.cell
				if not game.is_drop_tile(at) and game.sidewalk_dir(at) == Vector2i.ZERO:
					continue
				tried += 1
				var v: Node3D = game.spawn_victim(0, at)
				game.on_victim_out(v, at)
				var amb: Node3D = game.ambulances.back()
				if not with_order:
					var held := [0.0]
					var loads := run_until(func():
						held[0] = maxf(held[0], amb.blocked_for)
						return amb.st != amb.St.TO_VICTIM, 90.0)
					if not loads or held[0] > 10.0:
						late.append([d, at, amb.cell, amb.path, "held up %.0f s" % held[0]])
					continue
				# The crew stands beyond the ambulance and has to come past it to get in.
				run_until(func(): return amb.path.size() <= 1, 60.0)
				var far: Vector2i = at - van.heading() * 4
				if game.grid.in_bounds(far) and game.grid.is_street(far):
					crew.cell = far
					crew.position = game.cell_to_world(far)
				var from: Vector3 = van.position
				van.order_move(spots[spots.size() * (k + 2) / 5])
				if not run_until(func(): return van.position.distance_to(from) > 4.0, 45.0):
					stays.append([d, at, crew.cell, crew.path])
	check("the ambulance loads the patient although a carrier stands there", tried > 10 and late.is_empty(), "%d tried, late %s" % [tried, late])
	check("... and the carrier drives off when told to, its crew on the far side of the ambulance", stays.is_empty(), "%s" % [stays])

	print("  --- a tow truck behind a fire engine parked across the only way out")
	game.district = "square"
	game.station_mgr.reset_station()
	_quiet_start()
	var tow: Node3D = game.traffic._new_car(Vector2i(30, 21), "tow_truck")
	tow.service = true
	game.traffic.plan_exit(tow)
	var way: Array = tow.path.duplicate()
	for i in game.grid.mat.size():
		var c: Vector2i = game.grid.cell_of(i)
		if game.grid.is_street(c) and not way.has(c) and not tow.covers(c):
			game.grid.blocked_set[c] = true
	var parked: Node3D = game.station_mgr.bay_vehicle(0)
	parked._leave_home()
	parked.cell = way[4]
	parked.position = game.cell_to_world(way[4])
	parked.reset_trail(way[4] - way[3])
	var gone := run_until(func(): return not is_instance_valid(tow) or tow.done or not game.traffic.cars.has(tow), 120.0)
	check("a tow truck gets past it in the end", way.size() > 6 and gone, "%d tiles, at %s" % [way.size(), tow.cell if is_instance_valid(tow) else null])

	print("  --- a tow truck pulled over beside a parked fire engine")
	_quiet_start()
	tow = game.traffic._new_car(Vector2i(30, 21), "tow_truck")
	tow.service = true
	game.traffic.plan_exit(tow)
	parked = game.station_mgr.bay_vehicle(0)
	parked._leave_home()
	parked.cell = tow.cell
	parked.position = game.cell_to_world(tow.cell)
	tow.st = tow.St.YIELDING
	check("it does not wait there for good", run_until(func():
		return not is_instance_valid(tow) or tow.cell != Vector2i(30, 21), 60.0))

	print("  --- a fire engine stands where the ambulance backs into its bay from")
	_quiet_start()
	var amb: Node3D = AmbulanceScript.new()
	game.world.add_child(amb)
	amb.dispatch(game, game.hospital_bay(), null)
	game.ambulances.append(amb)
	var turn: Vector2i = amb.home_turn()
	var way_home: Vector2i = amb.home_mouth() - game.grid.lane_dir(amb.home_mouth()) * 3
	amb.cell = way_home
	amb.position = game.cell_to_world(way_home)
	amb.reset_trail()
	amb._go_home()
	parked = game.station_mgr.bay_vehicle(0)
	parked._leave_home()
	parked.cell = turn
	parked.position = game.cell_to_world(turn)
	parked.reset_trail(game.grid.lane_dir(turn))
	var held := [0.0]
	var is_home := run_until(func():
		if is_instance_valid(amb):
			held[0] = maxf(held[0], amb.blocked_for)
		return not is_instance_valid(amb) or not game.ambulances.has(amb), 60.0)
	check("the ambulance gets past it into its bay soon", is_home and held[0] > 0.0 and held[0] < 10.0,
		"home %s, held up %.1f s" % [is_home, held[0]])

	print("  --- an order while the crew carries someone")
	game.district = "square"
	game.station_mgr.reset_station()
	game.station_vehicles.assign(["carrier_mzf"])
	_quiet_start()
	var van: Node3D = game.station_mgr.bay_vehicle(0)
	van.order_move(Vector2i(30, 21))
	run_until(func(): return van.is_parked() and not van.loaded, 120.0)
	for home in [false, true]:
		var crew: Node3D = van.dropped
		run_until(func(): return van.is_parked() and not van.loaded, 120.0)
		var beside: Array = range(game.grid.mat.size()).map(func(i): return game.grid.cell_of(i)).filter(
			func(c): return (c - van.cell).length_squared() in range(9, 26) and game.outside_scene(c) and not game.is_drop_tile(c) and crew.passable(c))
		var v: Node3D = game.spawn_victim(0, beside[0])
		v.trap()
		crew.order_rescue(v)
		var carries := run_until(func(): return crew.carrying == v, 60.0)
		var from: Vector3 = van.position
		var taken: bool = van.order_return() if home else van.order_move(Vector2i(12, 21))
		van._frame()
		var shown: bool = van.world_icon_name == "do_carry"
		var left := run_until(func(): return van.position.distance_to(from) > 4.0, 60.0)
		check("%s while the crew carries someone: done once they are set down, the carrier shows why it waits" % ["home" if home else "a new place"],
			carries and taken and shown and left and (not is_instance_valid(v) or not v.is_active()),
			"carries %s taken %s icon %s left %s" % [carries, taken, van.world_icon_name, left])

	print("  --- a long shift: nobody stands still for long")
	var stalls := []
	for d in ["maple", "random"]:
		_busy_shift(d, stalls)
	check("no carrier, engine, ambulance or tow truck with somewhere to go stands still for %d s" % STALL, stalls.is_empty(), "%s" % [stalls])
	game.district = town
	game.city_seed = town_seed


const STALL := 45.0  # s: longer than any queue it may have to wait in (D.BLOCK_QUEUE_TIME) and a red light


## Ten minutes with crashes, patients and tow trucks while the carriers and the engine get order after order.
func _busy_shift(town: String, stalls: Array) -> void:
	game.district = town
	game.station_mgr.reset_station()
	game.station_vehicles.assign(["carrier_mzf", "carrier_mzf", "engine", "engine_lf8"])
	_quiet_start(1)
	var g: FireGrid = game.grid
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var ours: Array = range(4).map(func(k): return game.station_mgr.bay_vehicle(k))
	var since := {}  # vehicle id -> [where it stands, since when]
	var next_call := 5.0
	var next_order := 8.0
	var t := 0.0
	while t < 600.0 and game.is_playing():
		game.victims_lost = 0  # (the shift goes on whoever is late)
		game.step(DT)
		t += DT
		if t >= next_call:
			next_call = t + rng.randf_range(45.0, 80.0)
			if game.accidents.size() < 3:
				game.incident_dir.accident(rng.randi_range(1, 2), false)
		if t >= next_order:
			next_order = t + rng.randf_range(6.0, 22.0)
			var v: Node3D = ours[rng.randi() % ours.size()]
			var trapped: Array = game.victims.filter(func(x): return is_instance_valid(x) and x.needs_rescue())
			var near: Array = [] if game.accidents.is_empty() else range(g.mat.size()).map(func(i): return g.cell_of(i)).filter(
				func(c): return g.is_street(c) and not g.blocked_set.has(c) and (c - game.accidents.back().tiles[0]).length() < 5.0)
			var pick := rng.randf()
			if pick < 0.12:
				v.order_return()
			elif pick < 0.7 and not trapped.is_empty() and v.get("dropped") != null:
				var x: Node3D = trapped[rng.randi() % trapped.size()]
				v.order_move(x.cell, x)
			elif not near.is_empty():
				v.order_move(near[rng.randi() % near.size()])
		for v in ours + game.ambulances + game.traffic.cars:
			if not is_instance_valid(v) or (v.kind == MobileUnitScript.Kind.CAR and not v.service):
				continue
			var goes: bool = not v.path.is_empty() or v.backing > 0
			if v in game.ambulances:
				goes = goes or v.st == v.St.TO_VICTIM
			elif v.get("waiting") != null:
				goes = true  # told to go, its crew is getting in
			var id: int = v.get_instance_id()
			if not goes or not since.has(id) or v.position.distance_to(since[id][0]) > 0.3:
				since[id] = [v.position, t]
			elif t - since[id][1] > STALL:
				stalls.append([town, "%.0f s" % t, v.size_id(), v.cell, v.path.slice(0, 3)])
				since[id][1] = INF  # (reported once)


## FIREGAME-257: the car on a tow truck's boom hangs behind the truck, not inside it, with its nose up and
## its rear wheels on the road; the pair holds the road under it and leaves the map as a whole.
func _tow_tests() -> void:
	print("  --- a wrecked car on the tow truck's boom")
	_quiet_start()
	var tr = game.traffic
	var g: FireGrid = game.grid
	for id in ["car_sedan", "car_hatch"]:
		game.incident_dir.accident(0, false)
		var w: Node3D = game.accidents.back()
		w.models[0].free()
		w.models[0] = UnitKitScript.make(id, game.make_mat(Color.GRAY))
		w.model_ids[0] = id
		w.add_child(w.models[0])
		var car: MeshInstance3D = w.models[0]
		var tow: Node3D = tr._new_car(tr.entries[0], "tow_truck")
		tow.service = true
		var alone: int = D.trail_tiles(tow.body_length())
		w.hook(0, tow)
		check("the tow truck takes the %s, its tile is free" % id, tow.is_ancestor_of(car) and not g.blocked_set.has(w.tiles[0]))
		var truck_tail: float = (tow.model as MeshInstance3D).mesh.get_aabb().end.z
		var place: Transform3D = tow.model.global_transform.affine_inverse() * car.global_transform
		var box: AABB = place * car.mesh.get_aabb()
		check("... it hangs behind the truck, not inside it", box.position.z >= truck_tail and box.position.z < truck_tail + 0.2,
			"truck ends at %.2f, car starts at %.2f" % [truck_tail, box.position.z])
		var rear: Vector3 = place * Vector3(0.0, 0.0, D.rear_axle(id))
		var nose: Vector3 = place * Vector3(0.0, 0.0, -D.VEHICLE_NOSE)
		check("... nose up, rear wheels on the road", nose.z < rear.z and nose.y > 0.3 and absf(rear.y) < 0.02,
			"nose %s, rear axle %s" % [nose, rear])
		check("... and the truck holds the road under it", D.trail_tiles(tow.body_length()) > alone
			and absf(tow.body_length() - D.VEHICLE_NOSE - box.end.z) < 0.25, "%.2f u long, car ends at %.2f" % [tow.body_length(), box.end.z])
		tr.plan_exit(tow)
		var last := [Vector3.ZERO, true]
		var gone := run_until(func():
			if not is_instance_valid(tow) or not tr.cars.has(tow):
				return true
			last[0] = tow.model.global_transform * Vector3(0.0, 0.0, tow.body_length() - D.VEHICLE_NOSE)
			last[1] = tow.in_traffic()
			return false, 120.0)
		var at: Vector3 = last[0]
		check("... it is off the map, tail and all, before it goes", gone and last[1] and not g.in_bounds(game.world_to_cell(at)),
			"gone %s, tail last at %s, in traffic %s" % [gone, at, last[1]])
		_tow_turn_test(id)
	var script := preload("res://scripts/units/car.gd")
	var once: float = script.trailing_yaw(0.8, Vector2(0.0, -2.0), 2.4)
	var many := 0.8
	for k in 40:
		many = script.trailing_yaw(many, Vector2(0.0, -0.05), 2.4)
	check("the towed car turns as far in one long step as in many short ones", absf(once - many) < 0.001 and once > 0.0 and once < 0.8,
		"%.4f, %.4f" % [once, many])


## Path p turns at index k and then runs straight for five tiles.
func _corner_then_straight(p: Array, k: int) -> bool:
	return p[k] - p[k - 1] != p[k + 1] - p[k] and range(k + 1, k + 5).all(func(j): return p[j + 1] - p[j] == p[k + 1] - p[k])


## Round a corner the car `id` on the boom swings out of line with the truck, then falls back into line,
## and never touches the truck.
func _tow_turn_test(id: String) -> void:
	var tr = game.traffic
	for c in tr.cars.duplicate():  # an empty town: only the tow truck moves
		tr.cars.erase(c)
		c.free()
	var g: FireGrid = game.grid
	var tow: Node3D = null
	for i in g.mat.size():
		var c: Vector2i = g.cell_of(i)
		if not g.is_street(c) or g.is_junction(c) or g.blocked_set.has(c):
			continue
		tow = tr._new_car(c, "tow_truck")
		tow.service = true
		tr.plan_exit(tow)
		var p: Array = tow.path
		if range(3, p.size() - 6).any(func(k): return _corner_then_straight(p, k)):
			break
		tr.cars.erase(tow)
		tow.free()
		tow = null
	check("the town has a way out round a corner", tow != null)
	if tow == null:
		return
	tow.snap_model()
	var car: MeshInstance3D = UnitKitScript.make(id, game.make_mat(Color.GRAY))
	tow.hook_up(car, id)
	var most := [0.0]    # the furthest out of line (radians)
	var after := [INF]   # the closest to in line after that
	var worst := [-INF]  # the deepest the bodies reach into each other (u)
	run_until(func():
		if not is_instance_valid(tow) or not tr.cars.has(tow):
			return true
		var turn := absf(angle_difference(tow.model.global_rotation.y, car.global_rotation.y))
		if turn > most[0]:
			most[0] = turn
			after[0] = INF
		after[0] = minf(after[0], turn)
		worst[0] = maxf(worst[0], _box_overlap(_body_box(tow), _box_at(id, car.global_transform)))
		return false, 120.0)
	check("in a turn the towed %s does not keep the truck's angle" % id, most[0] > 0.25 and most[0] <= D.TOW_MAX_TURN + 0.001,
		"%.0f degrees at most" % rad_to_deg(most[0]))
	check("... it is back in line on the straight after it", after[0] < 0.05, "%.1f degrees" % rad_to_deg(after[0]))
	check("... and never reaches into the truck", worst[0] <= 0.01, "%.2f u at most" % worst[0])


func _accident_tests() -> void:
	_tow_tests()
	game.station_mgr.reset_station()
	print("  --- a crash blocks the road")
	_quiet_start()
	var g: FireGrid = game.grid
	game.incident_dir.accident(2, true)
	check("a crash happens near a junction", game.accidents.size() == 1)
	if game.accidents.is_empty():
		return
	var w: Node3D = game.accidents[0]
	check("wreck tiles are blocked", w.tiles.all(func(t): return g.blocked_set.has(t)), "%s" % [w.tiles])
	check("two people trapped, hidden in the car until cut free", w.victims.size() == 2
		and w.victims.all(func(v): return v.pinned > 0.0 and not v.body.visible and v.needs_rescue()))
	check("fuel on the road around it", w.spills.size() >= 2 and w.spills.all(func(c): return g.spill_set.has(c)))
	check("the crash shows as an incident (beacons, stand-down)", game.incident_near(w.tiles[0]))
	var side: Vector2i = w.tiles[0] - game.traffic.lane_dir(w.tiles[0]) * 3
	var other: Vector2i = w.tiles[w.tiles.size() - 1] + game.traffic.lane_dir(w.tiles[0]) * 3
	var around: Array[Vector2i] = g.road_path(side, {other: true}, func(c): return g.is_street(c))
	check("routes go round the wreck", not around.is_empty() and not around.any(func(c): return g.blocked_set.has(c)),
		"%d tiles" % around.size())
	var on_wreck := [0]
	run_until(func():
		for c in game.traffic.cars:
			if g.blocked_set.has(c.cell) and not c.service:
				on_wreck[0] += 1
		return false, 15.0)
	check("traffic never drives into the wreck", on_wreck[0] == 0, "%d" % on_wreck[0])
	var e_wreck: Node3D = game.station_mgr.bay_vehicle(0)
	check("an engine in its bay sent to the wreck leaves for a spot beside it", e_wreck.at_home and e_wreck.order_move(w.tiles[0])
		and not e_wreck.at_home and not g.blocked_set.has(e_wreck.park) and not g.spill_set.has(e_wreck.park)
		and g.spill_set.keys().any(func(c): return Vector2(c - e_wreck.park).length() <= e_wreck.gun_range()), "park %s" % e_wreck.park)
	game.focus_camera(w.centre())
	check("a tap on the crashed car counts as one on the wreck", game.view.wreck_under(
		game.camera.unproject_position(game.cell_to_world(w.tiles[0]) + Vector3(0, 0.6, 0)), false) == w)
	# Only rescue crews go onto a crash or into a building; extinguishing crews stay outside.
	var hand: Node3D = game.station_mgr.bay_vehicle(0).attack
	var wt: Vector2i = w.tiles[0]
	var bt: Vector2i = g.building_tiles[0][0]
	hand.path = [wt] as Array[Vector2i]
	check("an attack crew never steps onto the wreck, not even at the end of its walk",
		hand != null and not hand.passable(wt) and game.tile_taken(wt, hand) and hand._route({wt: true}).is_empty())
	hand.path.clear()
	check("... nor into a building", not hand.passable(bt) and hand._route({bt: true}).is_empty())
	check("no hose crew sets up on the wreck", not game.can_deploy_crew(wt))
	var next_to: Vector2i = w.tiles[0] - game.traffic.lane_dir(w.tiles[0])
	if g.blocked_set.has(next_to):
		next_to = w.tiles[0] + game.traffic.lane_dir(w.tiles[0]) * 2
	var e_test: Node3D = game.station_mgr.bay_vehicle(0)
	e_test.order_move(next_to)
	var pk: Vector2i = e_test.park
	check("an engine told to park right by the wreck stops a bit away", game.park_clear(pk)
		and w.tiles.all(func(t): return maxi(absi(t.x - pk.x), absi(t.y - pk.y)) >= D.PARK_CLEARANCE), "at %s" % pk)
	e_test.order_return()
	run_until(func(): return e_test.at_home, 90.0)
	# Water does nothing to a spill; foam covers it.
	var sp: Vector2i = w.spills[w.spills.size() - 1]
	g.apply_agent(sp, D.Agent.WATER, 5.0)
	check("water doesn't wash a spill away", g.spill_set.has(sp))
	var eng: Node3D = game.station_mgr.bay_vehicle(0)
	eng.set_agent(D.Agent.FOAM)
	var spot := _crash_spot(w)
	check("engine sent to the crash with foam, beacons on", spot.x >= 0 and eng.order_move(spot) and eng.light_bar.active,
		"spot %s" % spot)
	# (Waits for the leak too: it can outlast the last spill by a few seconds.)
	check("foam covers the spills and the leak", run_until(func(): return w.spills_left() == 0 and w.leak_left < 0.0, 160.0)
		and not w.burning(), "left %d leak %.0f" % [w.spills_left(), w.leak_left])
	# Extrication: the carrier's crew cuts each person free, then carries them out.
	var van: Node3D = game.station_mgr.bay_vehicle(1)
	var crew: Node3D = van.dropped
	var cut_time := [0.0]
	var first: Node3D = w.victims[0]
	check("carrier brings its crew to the first person trapped", van.order_move(first.cell))
	crew.target_victim = first  # what the player does: right-click the victim with the carrier selected
	run_until(func(): return van.drop.x >= 0 and van.st == van.St.PARKED, 90.0)
	var gap: int = maxi(absi(van.drop.x - first.cell.x), absi(van.drop.y - first.cell.y))
	check("carrier parks a bit away from the victim (never on top of them)", gap >= D.PARK_CLEARANCE,
		"%d tiles" % gap)
	var said := {}  # status pictures shown above the crew (mobile_unit.crew_status)
	check("crew cuts them free before lifting them out", run_until(func():
		if crew.cutting != null:
			cut_time[0] += DT
		said[crew.crew_status()[0]] = true
		return first.st != first.St.ALIVE, 150.0) and first.st == first.St.CARRIED and cut_time[0] >= D.EXTRICATE_TIME - 0.6,
		"cut for %.1fs, st %d" % [cut_time[0], first.st])
	check("the stretcher shows them", first.body.visible)
	run_until(func():
		said[crew.crew_status()[0]] = true
		return crew.carrying == null, 60.0)
	check("the crew's picture shows the cutter, then the stretcher", said.has("do_cut") and said.has("do_carry"),
		"%s" % [said.keys()])
	var laid: Vector2i = game.world_to_cell(first.position)
	check("the rescued person lies on the sidewalk, not in the road", first.is_out()
		and not g.is_street(laid) and not g.walk_sides(laid).is_empty(), "at %s (crew %s)" % [laid, crew.cell])
	var second: Node3D = w.victims[1]
	check("crew goes back for the second person by itself", crew.target_victim == second or crew.cutting == second,
		"target %s" % crew.target_victim)
	check("second person cut free and carried out", run_until(func(): return second.is_out() or second.st == second.St.SAVED, 150.0),
		"st %d" % second.st)
	# Clear-up: tow trucks take the wreck away, the road opens, money paid.
	var money0: float = game.money
	var tow_seen := [false]
	check("tow trucks clear the crash", run_until(func():
		for c in game.traffic.cars:
			if c.service:
				tow_seen[0] = true
		return game.accidents.is_empty(), 150.0) and tow_seen[0], "st %d" % w.st if is_instance_valid(w) else "")
	check("road open again", w == null or not is_instance_valid(w) or w.tiles.all(func(t): return not g.blocked_set.has(t)))
	check("clearing the crash pays", game.money >= money0 + D.MONEY_ACCIDENT_CLEARED - 0.01,
		"$%.0f -> $%.0f" % [money0, game.money])

	print("  --- leaks, sparks and spreading")
	_quiet_start()
	g = game.grid
	game.incident_dir.accident(0, true)
	w = game.accidents[0]
	w.leak_left = 1.0
	run_until(func(): return w.burning(), 5.0)
	check("an unfoamed leak lights the wreck", g.is_burning(w.tiles[0]) and g.ftype[g.idx(w.tiles[0])] == D.Fire.OIL)
	var lit_spill := [false]
	run_until(func():
		for c in w.spills:
			if c != w.tiles[0] and g.is_burning(c) and not w.tiles.has(c):
				lit_spill[0] = true
		return lit_spill[0], 40.0)
	check("fire next to a spill lights it", lit_spill[0])
	_quiet_start()
	g = game.grid
	game.incident_dir.accident(0, false)
	w = game.accidents[0]
	var spill_c: Vector2i = w.spills[0]
	check("a crash without a leak still spills fuel next to it", g.spill_set.has(spill_c) and w.leak_left < 0.0)
	var sparks := 0
	var parked_eng: Node3D = game.station_mgr.bay_vehicle(0)
	var keep_cell: Vector2i = parked_eng.cell
	parked_eng.cell = spill_c  # a vehicle on the spill: sooner or later a spark
	for k in 200:
		w.on_sim_tick(0.5)
		if g.is_burning(spill_c):
			sparks += 1
			break
	parked_eng.cell = keep_cell
	check("a vehicle driving through spilt fuel can spark it", sparks > 0)

	print("  --- icons over parked vehicles")
	_quiet_start()
	var parked_ok := true
	for k in 2:
		var pv: Node3D = game.station_mgr.bay_vehicle(k)
		pv.sync_world_icon()
		if pv.world_icon and pv.world_icon.visible:
			parked_ok = false
	check("vehicles in their bays show no icon over the roof", parked_ok)
	var out_v: Node3D = game.station_mgr.bay_vehicle(0)
	out_v.order_move(game.station_bay() + Vector2i(3, 0))
	run_until(func(): return not out_v.at_home, 20.0)
	out_v.sync_world_icon()
	check("... out on the map it shows again", out_v.world_icon != null and out_v.world_icon.visible)

	print("  --- tapping the crashed car sends the rescue crew")
	_quiet_start()
	g = game.grid
	game.incident_dir.accident(2, false)
	w = game.accidents[0]
	var van2: Node3D = game.station_mgr.bay_vehicle(1)
	var crew2: Node3D = van2.dropped
	van2.order_move(_crash_spot(w))
	run_until(func(): return van2.st == van2.St.PARKED, 90.0)
	var centre: Vector3 = w.centre() if w.has_method("centre") else game.cell_to_world(w.tiles[0])
	game.focus_camera(centre)
	var hits: Array[String] = []
	var misses: Array[String] = []
	for h in [0.2, 0.5, 0.8]:
		for off in [Vector3.ZERO, Vector3(0.35, 0, 0), Vector3(-0.35, 0, 0), Vector3(0, 0, 0.35), Vector3(0, 0, -0.35)]:
			for t in w.tiles:
				var p: Vector3 = game.cell_to_world(t) + off * game.TILE + Vector3(0, h, 0)
				var tap_at: Vector2 = game.camera.unproject_position(p)
				crew2.target_victim = null
				game._set_selected(crew2)
				game.tap(tap_at)
				var tag := "%s h%.1f %s" % [t, h, off]
				if crew2.target_victim != null and w.victims.has(crew2.target_victim):
					hits.append(tag)
				else:
					misses.append(tag)
	check("a tap anywhere on the crashed car sends the crew to the trapped people", misses.is_empty(),
		"%d/%d missed: %s" % [misses.size(), hits.size() + misses.size(), ", ".join(misses.slice(0, 4))])
	game._set_selected(crew2)
	game.tap(game.camera.unproject_position(centre + Vector3(0, 0.5, 0)))
	check("... and they start cutting", run_until(func(): return crew2.cutting != null, 90.0),
		"crew at %s, target %s" % [crew2.cell, crew2.target_victim.cell if crew2.target_victim else "none"])

	# From the station: the carrier selected, a tap on the car.
	_quiet_start()
	game.incident_dir.accident(2, false)
	w = game.accidents[0]
	var van3: Node3D = game.station_mgr.bay_vehicle(1)
	var crew3: Node3D = van3.dropped if van3.dropped else van3.crew
	game.focus_camera(w.centre())
	game._set_selected(van3)
	game.tap(game.camera.unproject_position(w.centre() + Vector3(0, 0.5, 0)))
	check("carrier selected at the station, tap the car: it sets off with its crew", not van3.at_home or van3.st != van3.St.HOME,
		"st %d" % van3.st)
	check("... and its crew ends up cutting", run_until(func():
		var cr = van3.crew if van3.crew else van3.dropped
		return cr != null and is_instance_valid(cr) and cr.cutting != null, 150.0), "van st %d" % van3.st)
	# A crew on foot far away taps the car.
	_quiet_start()
	game.incident_dir.accident(2, false)
	w = game.accidents[0]
	var van4: Node3D = game.station_mgr.bay_vehicle(1)
	var far: Vector2i = game.station_bay() + Vector2i(2, 0)
	van4.order_move(far)
	run_until(func(): return van4.st == van4.St.PARKED, 60.0)
	var crew4: Node3D = van4.dropped
	if crew4 == null:
		crew4 = van4.crew
	game.focus_camera(w.centre())
	game._set_selected(crew4)
	game.tap(game.camera.unproject_position(w.centre() + Vector3(0, 0.5, 0)))
	check("a crew far away taps the car: they get there and cut", run_until(func(): return crew4.cutting != null, 150.0),
		"crew at %s target %s boarding %s" % [crew4.cell, crew4.target_victim, crew4.boarding])
	# The carrier parked away with its crew out on foot: carrier selected, tap the car.
	# The crew gets back in, rides over and still goes for the trapped person (they used to stand there).
	_quiet_start()
	game.incident_dir.accident(2, false)
	w = game.accidents[0]
	var van5: Node3D = game.station_mgr.bay_vehicle(1)
	van5.order_move(game.station_bay() + Vector2i(2, 0))
	run_until(func(): return van5.st == van5.St.PARKED and not van5.loaded, 60.0)
	var crew5: Node3D = van5.dropped
	check("carrier parked away, its crew out on foot", crew5 != null and crew5.riding == null and not van5.loaded)
	game.focus_camera(w.centre())
	game._set_selected(van5)
	game.tap(game.camera.unproject_position(w.centre() + Vector3(0, 0.5, 0)))
	check("... carrier tapped onto the car: the crew gets back in, rides over and cuts", run_until(
		func(): return crew5.cutting != null, 180.0),
		"crew at %s target %s van st %d" % [crew5.cell, crew5.target_victim, van5.st])
	# A carrier sent home takes a new job on the way: while its crew walks over to get in,
	# and once it is driving home with them.
	_quiet_start()
	var van6: Node3D = game.station_mgr.bay_vehicle(1)
	var crew6: Node3D = van6.dropped if van6.dropped else van6.crew
	var sb: Vector2i = game.station_bay()
	var spots: Array[Vector2i] = []
	for i in game.grid.mat.size():
		var sc: Vector2i = game.grid.cell_of(i)
		var dd: int = absi(sc.x - sb.x) + absi(sc.y - sb.y)
		if game.grid.is_street(sc) and dd >= 14 and dd <= 22 and van6._drop_tile(sc).x >= 0:
			if spots.is_empty() or absi(sc.x - spots[0].x) + absi(sc.y - spots[0].y) >= 10:
				spots.append(sc)
		if spots.size() >= 2:
			break
	check("two kerb spots away from the station", spots.size() == 2)
	if spots.size() == 2:
		van6.order_move(spots[0])
		run_until(func(): return van6.st == van6.St.PARKED and not van6.loaded, 90.0)
		van6.order_return()  # crew walks over to get in, then home
		check("carrier sent home while its crew gets in: a new target wins", van6.order_move(spots[1])
			and not van6.home_after_board, "st %d" % van6.st)
		check("... it drives the crew to the new spot instead of home", run_until(func():
			return van6.st == van6.St.PARKED and not van6.loaded, 120.0) and crew6.riding == null
			and absi(van6.cell.x - spots[1].x) + absi(van6.cell.y - spots[1].y) <= 6,
			"van at %s st %d, spot %s" % [van6.cell, van6.st, spots[1]])
		van6.order_return()
		run_until(func(): return van6.st == van6.St.RETURNING and van6.loaded and van6.path.size() > 3, 60.0)
		check("carrier on its way home", van6.st == van6.St.RETURNING, "st %d" % van6.st)
		check("... turns round for a new target", van6.order_move(spots[0]) and van6.st == van6.St.TO_DROP,
			"st %d" % van6.st)
		check("... and drops its crew there", run_until(func(): return van6.st == van6.St.PARKED and crew6.riding == null, 120.0)
			and not crew6.returning and absi(van6.cell.x - spots[0].x) + absi(van6.cell.y - spots[0].y) <= 6,
			"van at %s st %d" % [van6.cell, van6.st])
		van6.order_return()
		run_until(func(): return van6.st == van6.St.RETURNING and van6.loaded and van6.path.size() > 3, 60.0)
		check("selecting the crew on board of a carrier going home and giving a target works too",
			crew6.order_move(spots[1]) and van6.st == van6.St.TO_DROP, "st %d" % van6.st)
		run_until(func(): return van6.st == van6.St.PARKED and crew6.riding == null, 120.0)
		van6.order_return()  # crew walks over to get in
		van6.order_return()  # sent home again before they are in
		check("carrier sent home twice while its crew gets in: it waits for them",
			van6.st == van6.St.PICKUP and van6.waiting == crew6 and van6.home_after_board, "st %d" % van6.st)
		check("... and drives them home", run_until(func(): return van6.at_home and van6.loaded, 150.0)
			and crew6.riding == van6, "van at %s st %d, crew at %s" % [van6.cell, van6.st, crew6.cell])
		van6.order_move(spots[0])
		run_until(func(): return van6.st == van6.St.PARKED and crew6.riding == null, 120.0)
		van6._go_home()  # back without its crew (it should never happen; the crew must not be stranded)
		check("a carrier back in its bay without its crew: the crew walks home and gets in", run_until(func():
			return van6.at_home and van6.loaded and crew6.riding == van6, 200.0),
			"van st %d, crew at %s returning %s" % [van6.st, crew6.cell, crew6.returning])

	print("  --- a parked car on fire (car fire call)")
	_quiet_start()
	g = game.grid
	var cf_tr = game.traffic
	game.step(0.5)  # the lots fill up
	var cf_ok: bool = game.incident_dir.car_fire()
	check("a car fire starts on a car parked in a lot", cf_ok and game.car_fires.size() == 1)
	if cf_ok:
		var cf: Node3D = game.car_fires[0]
		var cf_car: Node3D = cf.car
		check("... the car burns in its spot (flames out of the car)", g.is_burning(cf.tile) and g.park_set.has(cf.tile)
			and cf_car.cell == cf.tile and game._fire_variant(g.idx(cf.tile)) == "car")
		check("... it is an incident of its own", game.incident_dir.incidents() >= 1 and game.incident_near(cf.tile))
		var cf_jobs: Array = game.hud.job_bar._find_jobs() if game.hud and game.hud.get("job_bar") else []
		var cf_pic := false
		for j in cf_jobs:
			if j.icon == "car_fire":
				cf_pic = true
		check("... the job bar shows it with the car fire picture", cf_pic or cf_jobs.is_empty(), "%d jobs" % cf_jobs.size())
		check("... nobody drives into or out of that lot while it burns", cf_tr.lot_busy(cf.lot_k) and cf_tr.free_spots(cf.lot_k).is_empty())
		game.step(3.0)
		check("... the car goes soot black", (cf_car.model as MeshInstance3D).material_override != null)
		var cf_eng: Node3D = game.station_mgr.bay_vehicle(0)
		cf_eng.set_agent(D.Agent.WATER)
		var cf_spot: Vector2i = Autopilot._engine_spot(game, [cf.tile])
		check("engine sent to the car fire", cf_spot.x >= 0 and cf_eng.order_move(cf_spot) and cf_eng.light_bar.active, "spot %s" % cf_spot)
		var cf_money0: float = game.money
		check("the engine puts the car fire out", run_until(func(): return cf.st != cf.St.BURNING, 150.0) and cf.put_out,
			"st %d put out %s, engine at %s" % [cf.st, cf.put_out, cf_eng.cell])
		check("... and that pays", game.money >= cf_money0 + D.MONEY_CAR_FIRE - 0.01)
		check("... no shop caught fire from it", g.building_names.size() > 0 and g.fire_sites() == 0)
		var cf_tow := [false]
		check("a tow truck takes the burnt car away", run_until(func():
			for c in cf_tr.cars:
				if c.service:
					cf_tow[0] = true
			return game.car_fires.is_empty(), 150.0) and cf_tow[0], "st %d" % cf.st if is_instance_valid(cf) else "")
		check("... and the cf_spot is free again", not g.blocked_set.has(cf.tile) and not g.car_fire_set.has(cf.tile)
			and not cf_tr.lot_closed.has(cf.lot_k))
		cf_eng.order_return()

	print("  --- the shift waits for the crash")
	_quiet_start()
	game.schedule = []
	game.incident_dir.accident(1, false)
	game.step(1.0)
	check("no victory while a crash is open", game.is_playing())


## FIREGAME-239: spilt fuel that is not covered keeps a crash open for good. The horse carriage parks where it
## can cover it, and a crew with an agent that does nothing to fuel says so.
func _crash_fuel_tests() -> void:
	print("  --- the horse carriage at a crash has water in hose reach")
	game.station_mgr.reset_station()
	game.station_vehicles.assign(["engine_horse"])
	var dry := []
	var far := []
	var left := []
	var sent := 0
	for sd in range(1, 9):
		_quiet_start(sd)
		if not game.incident_dir.accident(0, false):
			continue
		sent += 1
		var w: Node3D = game.accidents[0]
		var car: Node3D = game.station_mgr.bay_vehicle(0)
		car.set_agent(D.Agent.FOAM)
		car.order_move(w.tiles[0])
		if game.find_supply(car.park, car, true).is_empty():
			dry.append([sd, w.tiles[0], car.park])
		if not w.spills.any(func(c): return absi(c.x - car.park.x) + absi(c.y - car.park.y) <= car.hand_reach() + 1):
			far.append([sd, w.spills, car.park])
		if sd in [1, 6] and not run_until(func(): return game.accidents.is_empty(), 200.0):
			left.append([sd, w.spills, car.cell, car.wet])
	check("sent to a crash, it parks with water in hose reach", sent >= 6 and dry.is_empty(), "%d sent, dry %s" % [sent, dry])
	check("... and the fuel in reach of its hand line", far.is_empty(), "%s" % [far])
	check("... foams the fuel, and the crash is cleared", left.is_empty(), "%s" % [left])

	print("  --- the horse carriage finds its spot taken")
	_quiet_start(5)
	var horse: Node3D = game.station_mgr.bay_vehicle(0)
	var asked := 0
	var no_water := []
	for b in game.grid.building_names.size():
		var c: Vector2i = game.grid.building_tiles[b][0]
		if game.grid.station_set.has(c):
			continue
		_put_out()
		game.grid.ignite(c, D.Fire.NORMAL, 0.8, false, true, true)
		if not horse.order_move(c) or not game.grid.is_street(horse.park):
			continue
		var was: Vector2i = horse.park
		var parked: Node3D = game.traffic._new_car(was)
		parked.park_now(was, game.grid.lane_dir(was))
		asked += 1
		var other: Vector2i = horse._free_spot(was)
		if other == was or game.find_supply(other, horse, true).is_empty():
			no_water.append([c, was, other])
		game.traffic.cars.erase(parked)
		parked.free()
	check("the spot it takes instead has water in hose reach too", asked >= 10 and no_water.is_empty(), "%d asked, %s" % [asked, no_water])

	print("  --- crews and a tow truck")
	for sd in [0, 8, 16, 26]:
		game.station_mgr.reset_station()
		_quiet_start(sd)
		game.incident_dir.accident(1, true)
		var w: Node3D = game.accidents[0]
		for id in ["engine", "carrier"]:
			var v: Node3D = game.station_mgr.spawn_vehicle(id)
			if id == "engine":
				v.set_agent(D.Agent.FOAM)
			v.order_move(w.tiles[0])
		check("crash %d is made safe" % sd, run_until(func(): return w.st == w.St.TOWING, 200.0))
		var from: float = game.mission_time
		check("... and towed away, not just gone", run_until(func(): return game.accidents.is_empty(), D.TOW_GIVE_UP - 5.0),
			"%.0f s, crews at %s" % [game.mission_time - from, (game.units + game.crews).filter(func(u): return is_instance_valid(u) \
				and not u.drives() and not u.at_home).map(func(u): return u.cell)])
	game.station_mgr.reset_station()

	print("  --- the wrong agent at spilt fuel")
	var log_was = game.settings.get_value("radio_log")
	game.settings.set_value("radio_log", 2)  # only problems as chips
	game.hud.show_game()
	var chips = game.hud.radio_chips
	var wrong := func() -> Array:
		return chips.items.filter(func(it): return it.problem and it.pic == "foam")
	for type: String in ["engine_horse", "carrier"]:
		for a: int in [D.Agent.WATER, D.Agent.CO2]:
			var what := "%s with %s" % [type, D.AGENT_NAMES[a]]
			game.station_mgr.reset_station()
			game.station_vehicles.assign([type])
			_quiet_start(6)
			game.incident_dir.accident(0, false)
			var w: Node3D = game.accidents[0]
			var v: Node3D = game.station_mgr.bay_vehicle(0)
			if type == "carrier":
				game.station_mgr.set_carrier_role(v, "attack")
			var hose: Node3D = v if type != "carrier" else v.dropped
			hose.set_agent(a)
			chips.clear()
			v.order_move(w.tiles[0] if type != "carrier" else _crash_spot(w))
			check(what + " at unlit fuel: a chip asks for foam", run_until(func(): return not wrong.call().is_empty(), 150.0),
				"at %s, spills %s" % [v.cell, w.spills])
			hose.set_agent(D.Agent.FOAM)
			chips.advance(3.0)
			check("... it goes with foam", wrong.call().is_empty())
			check("... which covers the fuel, and the crash is cleared", run_until(func(): return game.accidents.is_empty(), 200.0),
				"left %s" % [w.spills_left() if is_instance_valid(w) else 0])
	game.settings.set_value("radio_log", log_was)
	game.hud.show_game()
	game.station_mgr.reset_station()


# ------------------------------------------------------------------ cat in a tree

## A cat call started now (Incidents node 1 on), or null.
func _new_cat() -> Node3D:
	if not game.incident_dir.cat_call():
		return null
	return game.cat_calls.back()


func _cat_tests() -> void:
	game.station_mgr.reset_station()
	var nodes0: Array = game.career.nodes.duplicate()
	print("  --- only with Incidents node 1")
	game.career.nodes.erase("cat")
	game.start_mission(1, 5)
	check("the shift schedule has no cat without node 1", not game.schedule.any(func(ev): return ev.kind == "cat")
		and D.SCHEDULE.any(func(ev): return ev.kind == "cat"))
	game.career.nodes.append("cat")
	game.start_mission(1, 5)
	check("... and one with it", game.schedule.any(func(ev): return ev.kind == "cat"))
	var cat_ev := [false]
	for i in 40:
		game.endless_wave = i
		game.schedule.clear()
		game.endless = true
		game.incident_dir.extend_endless()
		cat_ev[0] = cat_ev[0] or game.schedule.any(func(ev): return ev.kind == "cat")
	game.endless = false
	check("... endless shifts bring cats too", cat_ev[0])

	print("  --- the call")
	_quiet_start()
	var k := _new_cat()
	check("a cat gets stuck up a tree", k != null and game.cat_calls.size() == 1)
	if k == null:
		game.career.nodes = nodes0
		return
	var meows := {}
	var count := 0
	for i in 600:  # a minute
		game.audio.played.clear()
		k._meow(0.1)
		for n in game.audio.played:
			meows[n] = true
			count += 1
	check("... it meows now and then, always the same cat", meows.keys() == [k.voice] and count >= 4 and count <= 10, "%s %d" % [meows.keys(), count])
	var veg = game.vegetation
	check("... a healthy tree beside a road", veg.trees.get(k.tile) == k.tree and int(veg.tree_state[k.tile]) == 0
		and game.incident_dir._road_beside(k.tile).x >= 0)
	check("... sitting high in it, a child waiting under it", k.cat.position.y > k.height * 0.6 and k.child != null
		and UnitKitScript.playing(k.child) == "wave", "cat y %.2f tree %.2f" % [k.cat.position.y, k.height])
	check("... the tree wears the victims' beacon: light column, ring and a big cat badge on top",
		k.beam.visible and k.marker.visible and k.badge.visible
		and k.badge.position.y > k.height + 2.0 and k.badge.pixel_size * k.badge.texture.get_width() >= 1.0,
		"badge y %.2f tree %.2f" % [k.badge.position.y, k.height])
	check("... it is an incident (the cap, beacons)", game.incident_dir.incidents() >= 1 and game.incident_near(k.tile))
	var jobs: Array = game.hud.job_bar._find_jobs() if game.hud and game.hud.get("job_bar") else []
	check("... the job bar shows it with the cat picture", jobs.is_empty() or jobs.any(func(j): return j.icon == "t_cat"),
		"%d jobs" % jobs.size())
	check("... a second cat goes up another tree", game.incident_dir.cat_call() and game.cat_calls[1].tile != k.tile)
	var k2: Node3D = game.cat_calls[1]

	print("  --- who can fetch it")
	var e: Node3D = game.station_mgr.bay_vehicle(0)
	var tap: Vector2 = game.camera.unproject_position(k.cat.global_position)
	check("a tap on the cat finds the call", game.view.cat_under(tap) == k)
	var e_cell: Vector2i = e.cell
	check("an engine is not sent (a callout says who can)", game.view.send_to_cat(e, tap) and e.path.is_empty() and e.cell == e_cell)

	print("  --- a carrier's crew and a ladder")
	var van: Node3D = game.station_mgr.spawn_vehicle("carrier")
	check("tapping the cat with a carrier sends it with its crew", game.view.send_to_cat(van, tap) and van.target == k.van_spot()
		and van.dropped.ride_dest == k.tile)
	var crew: Node3D = van.dropped
	var ok := run_until(func(): return k.st == k.St.CREW, 240.0)
	check("the crew gets out, walks to the tree and puts up a ladder", ok and k.ladder != null and not crew.model.visible,
		"st %d crew at %s tree %s" % [k.st, crew.cell, k.tile])
	var money0: float = game.money
	var up := [0.0]
	ok = run_until(func():
		if k.climber != null and is_instance_valid(k.climber):
			up[0] = maxf(up[0], k.climber.position.y)
		return k.st == k.St.LEAVING, 60.0)
	check("one climbs up, brings the cat down to the child", ok and up[0] > 0.3 and k.paid, "top %.2f st %d" % [up[0], k.st])
	check("... that pays", game.money >= money0 + D.MONEY_CAT - 0.01)
	check("... the ladder is gone and the crew shows again", k.ladder == null and crew.model.visible)
	ok = run_until(func(): return not game.cat_calls.has(k), 30.0)
	check("the child walks off with the cat, the call is over", ok)

	print("  --- left alone")
	var waited0: float = k2.waited
	ok = run_until(func(): return k2.st != k2.St.WAITING, D.CAT_GIVE_UP + 5.0)
	check("after a while the cat climbs down by itself", ok and k2.st == k2.St.CLIMB_DOWN, "waited %.0f" % (k2.waited - waited0))
	money0 = game.money
	ok = run_until(func(): return not game.cat_calls.has(k2), 30.0)
	check("... unpaid, no penalty, and the call ends", ok and not k2.paid and game.money < money0 + D.MONEY_CAT
		and game.victims_lost == 0)

	print("  --- the ladder truck")
	game.career.lifetime = 16
	_quiet_start()
	game.difficulty = 0  # Easy: the truck runs the job by itself
	game.bank = 5000
	var k3 := _new_cat()
	var lad: Node3D = game.station_mgr.spawn_vehicle("ladder")
	check("a ladder truck can be sent to the cat", k3 != null and lad != null and lad.ladder != null)
	if k3 != null and lad != null:
		lad.ladder.set_mode(lad.ladder.Mode.ATTACK)
		var tap3: Vector2 = game.camera.unproject_position(k3.cat.global_position)
		check("... tapping the cat sends it in rescue mode", game.view.send_to_cat(lad, tap3)
			and lad.ladder.mode == lad.ladder.Mode.RESCUE and lad.job.work_victim == k3.cat)
		ok = run_until(func(): return k3.st == k3.St.BASKET, 300.0)
		var LTS = load("res://scripts/units/ladder_truck.gd")
		check("... the basket fetches the cat", ok and k3.cat.held, "st %d job %d skip %s dist %.1f pose %s mode %d" % [k3.st, lad.job.job,
			lad.job._skip.has(k3.cat), lad.job.from_truck(k3.tile), LTS.pose_for(lad.ladder.to_local(lad.job._window_point(k3.cat))), lad.ladder.mode])
		var rig3: Node3D = lad.ladder
		check("... the ladder reaches it clear of the tree crowns", lad.job._ladder_hits(lad.job._trees_near(), rig3.turn,
			rig3.elev, rig3.ext) == 0, "turn %.0f elev %.0f ext %.2f" % [rig3.turn, rig3.elev, rig3.ext])
		money0 = game.money
		ok = run_until(func(): return k3.st == k3.St.LEAVING, 240.0)
		var flap3: Vector3 = rig3.flap_spot()
		check("... the child takes it from the basket on the ground (paid)", ok and k3.paid
			and game.money >= money0 + D.MONEY_CAT - 0.01 and k3.cat.position.distance_to(k3.child.position) < 1.0
			and Vector2(k3.child.position.x - flap3.x, k3.child.position.z - flap3.z).length() < 1.0, "st %d" % k3.st)
		check("... and the basket's flap shuts again", run_until(func(): return rig3.flap <= 0.0, 5.0), "flap %.2f" % rig3.flap)
		var at3: Vector3 = lad.position
		ok = run_until(func(): return (rig3.is_stowed() and lad.job.job == lad.job.Job.IDLE
			and lad.job.hose_st == lad.job.Hose.NONE), 120.0)
		game.step(3.0)
		check("... then the truck packs up and stays where it is", ok and lad.is_parked() and lad.position.distance_to(at3) < 0.05
			and lad.job.hose_st == lad.job.Hose.NONE, "job %d stowed %s" % [lad.job.job, rig3.is_stowed()])

	print("  --- the ladder truck on Normal (the player runs legs, crew and aim)")
	_quiet_start()
	game.difficulty = 1
	game.bank = 5000
	var k4 := _new_cat()
	var lad4: Node3D = game.station_mgr.spawn_vehicle("ladder")
	if k4 != null and lad4 != null:
		var tap4: Vector2 = game.camera.unproject_position(k4.cat.global_position)
		game.view.send_to_cat(lad4, tap4)
		ok = run_until(func(): return lad4.path.is_empty() and not lad4.at_home and lad4.is_parked(), 300.0)
		ok = ok and lad4.job.toggle_legs()
		ok = ok and run_until(func(): return lad4.ladder.is_deployed() and not lad4.ladder.busy(), 60.0)
		ok = ok and lad4.job.board_crew()
		ok = ok and run_until(func(): return lad4.job.crew_aboard() and not lad4.ladder.busy(), 60.0)
		ok = ok and run_until(func(): return k4.st == k4.St.BASKET, 120.0)
		check("... with the crew aboard the basket goes for the cat", ok, "st %d job %d" % [k4.st, lad4.job.job])
		ok = run_until(func(): return k4.st == k4.St.LEAVING, 240.0)
		check("... and the child takes it from the basket", ok and k4.paid, "st %d job %d busy %s walking %s person %s" % [k4.st,
			lad4.job.job, lad4.ladder.busy(), lad4.ladder.crew_walking(), lad4.job.person])
		ok = run_until(func(): return lad4.ladder.is_stowed() and lad4.job.job == lad4.job.Job.IDLE, 120.0)
		check("... then the truck packs up by itself", ok and lad4.is_parked(), "job %d" % lad4.job.job)

	print("  --- the shift waits for the cat")
	_quiet_start()
	game.schedule = []
	_new_cat()
	game.step(1.0)
	check("no victory while a cat is up a tree", game.is_playing())
	game.career.nodes = nodes0


# ------------------------------------------------------------------ bin fire

## A bin fire started now (Incidents node 2 on): a wheelie bin by a house, or with `where` =
## "street" a bench's or bus stop's litter bin; null if there is no spot.
func _new_bin(where := "house") -> Node3D:
	if not game.incident_dir.bin_fire(where):
		return null
	return game.bin_fires.back()


## Run until cond, holding bin f's clock under BIN_SPREAD_TIME (the drive there doesn't count).
func _run_held(f: Node3D, cond: Callable, max_seconds: float) -> bool:
	return run_until(func():
		if is_instance_valid(f):
			f.burn_time = minf(f.burn_time, 1.0)
		return cond.call(), max_seconds)


func _bin_tests() -> void:
	game.station_mgr.reset_station()
	var nodes0: Array = game.career.nodes.duplicate()
	var g: FireGrid
	print("  --- only with Incidents node 2")
	game.career.nodes.erase("bin")
	game.start_mission(1, 5)
	check("the shift schedule has no bin fire without node 2", not game.schedule.any(func(ev): return ev.kind == "bin")
		and D.SCHEDULE.any(func(ev): return ev.kind == "bin"))
	game.career.nodes.append("bin")
	game.start_mission(1, 5)
	check("... and one with it", game.schedule.any(func(ev): return ev.kind == "bin"))
	var bin_ev := [false]
	for i in 40:
		game.endless_wave = i
		game.schedule.clear()
		game.endless = true
		game.incident_dir.extend_endless()
		bin_ev[0] = bin_ev[0] or game.schedule.any(func(ev): return ev.kind == "bin")
	game.endless = false
	check("... endless shifts bring bin fires too", bin_ev[0])

	print("  --- the call")
	_quiet_start()
	g = game.grid
	var f := _new_bin()
	check("a bin catches fire", f != null and game.bin_fires.size() == 1 and f.burning())
	if f == null:
		game.career.nodes = nodes0
		return
	check("... on the sidewalk between a street and a house", g.is_street(f.road) and g.mat[g.idx(f.tile)] == D.Mat.YARD
		and g.bld[g.idx(f.house)] >= 0 and f.house - f.tile == f.tile - f.road
		and Vector2(f.position.x, f.position.z).distance_to(Vector2(game.cell_to_world(f.road).x, game.cell_to_world(f.road).z)) < game.TILE)
	check("... it is an incident (the cap, beacons)", game.incident_dir.incidents() >= 1 and game.incident_near(f.tile))
	var jobs: Array = game.hud.job_bar._find_jobs() if game.hud and game.hud.get("job_bar") else []
	check("... the job bar shows it with the bin picture", jobs.is_empty() or jobs.any(func(j): return j.icon == "t_bin"),
		"%d jobs" % jobs.size())

	print("  --- a carrier's crew and the extinguisher")
	var e: Node3D = game.station_mgr.bay_vehicle(0)
	var tap: Vector2 = game.camera.unproject_position(f.position + Vector3(0.0, 0.5, 0.0))
	check("a tap on the bin finds it", game.view.bin_under(tap) == f)
	check("... an engine's tap is an ordinary order on the fire", not game.view.send_to_bin(e, tap))
	var van: Node3D = game.station_mgr.spawn_vehicle("carrier")
	check("tapping the bin with a carrier sends it with its crew", game.view.send_to_bin(van, tap) and van.target == f.van_spot()
		and van.dropped.ride_dest == f.stand_tile())
	var crew: Node3D = van.dropped
	var money0: float = game.money
	var t0: float = game.mission_time
	var seen := [false]
	var ok := _run_held(f, func():
		seen[0] = seen[0] or (crew.extinguisher != null and crew.extinguisher.visible)
		return f.st != f.St.BURNING, 240.0)
	check("the crew gets out and puts it out with the extinguisher", ok and seen[0] and f.put_out
		and Vector2(f.tile - crew.cell).length() <= D.EXTINGUISHER_RANGE,
		"%.0f s, crew at %s bin %s seen %s out %s" % [game.mission_time - t0, crew.cell, f.tile, seen[0], f.put_out])
	check("... before it reached the house", not f.spread and not g.is_burning(f.house))
	check("... that pays", game.money >= money0 + D.MONEY_BIN - 0.01)
	game.step(1.0)
	check("... and the crew puts the extinguisher away", not crew.extinguisher.visible)
	var tile: Vector2i = f.tile
	ok = run_until(func(): return not game.bin_fires.has(f), D.BIN_CLEAR_DELAY + 3.0)
	check("the burnt bin is cleared and the call is over", ok and not g.bin_fire_set.has(tile) and not g.bin_spot.has(tile))

	print("  --- left alone")
	_quiet_start()
	g = game.grid
	var f2 := _new_bin()
	if f2 != null:
		var house: Vector2i = f2.house
		var t2: Vector2i = f2.tile
		ok = run_until(func(): return f2.spread, D.BIN_SPREAD_TIME + 2.0)
		check("left burning, it lights the house behind it", ok and g.is_burning(house))
		var side := Vector2i(house.y - t2.y, t2.x - house.x)
		check("... but nothing else: the tiles beside it stay unlit", not g.is_burning(t2 + side) and not g.is_burning(t2 - side))
		ok = run_until(func(): return f2.st != f2.St.BURNING, 200.0)
		check("... it burns out by itself, unpaid", ok and not f2.put_out,
			"st %d fuel %.2f heat %.2f" % [f2.st, g.fuel[g.idx(t2)], g.intensity[g.idx(t2)]])

	print("  --- an engine's water")
	_quiet_start()
	g = game.grid
	var f3 := _new_bin()
	if f3 != null:
		var e3: Node3D = _engine_to(f3.road)
		ok = e3 != null and _run_held(f3, func(): return f3.st != f3.St.BURNING, 240.0)
		check("an engine puts it out too", ok and f3.put_out and not f3.spread, "engine %s at %s bin %s heat %.2f" % [e3 != null,
			e3.cell if e3 else Vector2i.ZERO, f3.tile, game.grid.intensity[game.grid.idx(f3.tile)]])

	print("  --- a street bin by a bench or bus stop")
	_quiet_start()
	g = game.grid
	check("bus stops and benches have a litter bin", game.street_props.props.any(func(p): return p.kind == "bus_stop")
		and game.street_props.props.all(func(p): return (p.bin != null) == (p.kind in ["bus_stop", "bench"])))
	var f5 := _new_bin("street")
	check("a street bin catches fire", f5 != null and f5.street and f5.bin.get_meta("prop", "") in ["bench", "bus_stop"])
	if f5 != null:
		var bin5: Node3D = f5.bin
		var part: MeshInstance3D = bin5.get_child(0)
		var mat0: Material = part.material_override
		var at5: Vector3 = bin5.global_position
		check("... the flames stand on that bin", Vector2(f5.position.x - at5.x, f5.position.z - at5.z).length() < 0.01
			and is_equal_approx(g.bin_spot[f5.tile].y, f5.STREET_TOP) and f5.house == f5.tile - (f5.road - f5.tile))
		var van5: Node3D = game.station_mgr.spawn_vehicle("carrier")
		var tap5: Vector2 = game.camera.unproject_position(f5.top())
		check("... a carrier tapped on it is sent with its crew", game.view.send_to_bin(van5, tap5))
		ok = _run_held(f5, func(): return f5.st != f5.St.BURNING, 240.0)
		check("... the crew puts it out", ok and f5.put_out)
		check("... the bin is soot black", part.material_override != mat0)
		ok = run_until(func(): return not game.bin_fires.has(f5), D.BIN_CLEAR_DELAY + 3.0)
		check("... then a new one stands there (the prop stays, its colours back)", ok and is_instance_valid(bin5)
			and part.material_override == mat0)
	_quiet_start()
	g = game.grid
	var f6 := _new_bin("street")
	if f6 != null:
		var behind: Vector2i = f6.house
		ok = run_until(func(): return f6.spread, D.BIN_SPREAD_TIME + 2.0)
		check("a street bin left burning lights what is behind it", ok and g.is_burning(behind))

	print("  --- the shift waits for the bin")
	_quiet_start()
	game.schedule = []
	var f4 := _new_bin()
	if f4 != null:
		game.grid.intensity[game.grid.idx(f4.tile)] = 0.0
		game.step(1.0)
		check("no victory while the burnt bin still stands", game.is_playing() and game.bin_fires.has(f4))
	game.career.nodes = nodes0


## A bin burns in front of a burning house (its tile `depth` tiles behind the front one, fire type `hazard`, it
## neither spreads nor burns down) and a vehicle of type `type` is sent to the bin. Once the bin is out:
## {v: the vehicle, house: the tile, out: the bin was put out}; {} if there is no such spot.
func _bin_then_house(type: String, hazard: int, depth: int, role := "attack", place := -1) -> Dictionary:
	_quiet_start()
	if place >= 0:
		game.rng.seed = place  # another house
	var g: FireGrid = game.grid
	var f := _new_bin()
	if f == null:
		return {}
	var house: Vector2i = f.house + (f.house - f.tile) * depth
	var b: int = g.bld[g.idx(f.house)]
	if g.bld[g.idx(house)] != b:
		return {}
	g.spread_mult = 0.0
	g.building_hazard[b] = hazard
	g.pinned[house] = true
	g.ignite(house, -1, 0.6, false, false, true)
	var v: Node3D = game.station_mgr.spawn_vehicle(type)
	if type == "carrier":
		game.station_mgr.set_carrier_role(v, role)
	game.hud.radio_chips.clear()
	if role == "rescue":
		game.focus_camera(game.cell_to_world(f.tile))
		game.view.send_to_bin(v, game.camera.unproject_position(game.cell_to_world(f.tile)))
	else:
		v.order_move(f.tile)
	_run_held(f, func(): return f.st != f.St.BURNING, 240.0)
	return {"v": v, "house": house, "out": f.put_out}


## FIREGAME-233: with the bin out, every crew with a hose goes on to the house behind it, or says that its
## agent does not help there.
func _bin_house_tests() -> void:
	game.station_mgr.reset_station()
	var nodes0: Array = game.career.nodes.duplicate()
	game.career.nodes.append("bin")
	var log_was = game.settings.get_value("radio_log")
	game.settings.set_value("radio_log", 2)  # only problems as chips
	game.hud.show_game()
	var chips = game.hud.radio_chips
	var wrong := func() -> Array:
		return chips.items.filter(func(it): return it.problem and it.pic == "co2")
	for type: String in ["engine", "engine_lf8", "engine_lf16", "engine_horse", "carrier"]:
		for depth in 2:
			var what := "%s, house fire %s" % [type, "right behind the bin" if depth == 0 else "further in"]
			var s := _bin_then_house(type, D.Fire.NORMAL, depth)
			var ok: bool = not s.is_empty() and s.out
			check(what + ": the bin is put out", ok)
			if not ok:
				continue
			var crews: Array = s.v.attack_crews() if type != "carrier" else [s.v.dropped]
			check("... then its hand line takes on the house by itself", run_until(func():
				return crews.any(func(c): return c.target == s.house), 40.0),
				"house %s crews at %s" % [s.house, crews.map(func(c): return c.cell)])
			check("... without a wrong-agent chip", wrong.call().is_empty())
			s = _bin_then_house(type, D.Fire.ELECTRIC, depth)
			if s.is_empty():
				continue
			check("... an electrical fire there: water makes a wrong-agent chip", run_until(func():
				return not wrong.call().is_empty(), 40.0))
			run_until(func(): return false, 40.0)
			chips.advance(40.0)
			check("... one that stays, said once", wrong.call().size() == 1 and wrong.call()[0].count == 1,
				str(wrong.call().map(func(it): return it.count)))
			(s.v if type != "carrier" else s.v.dropped).set_agent(D.Agent.CO2)
			chips.advance(3.0)
			check("... and goes with the right agent", wrong.call().is_empty())
			var streams: Array = ([s.v] + s.v.attack_crews()) if type != "carrier" else [s.v.dropped]
			check("... which is then used on the house", run_until(func():
				return streams.any(func(u): return u.target == s.house), 40.0))

	print("  --- a crew sent back aboard stays there")
	var held := _bin_then_house("engine_lf8", D.Fire.NORMAL, 0)
	if not held.is_empty():
		for a in held.v.attack_crews():
			a.order_return()
		check("held back by the player, they leave the house alone", not run_until(func():
			return held.v.attack_crews().any(func(a): return a.target.x >= 0), 40.0)
			and not held.v.attack_crews().any(func(a): return a.is_out()))

	print("  --- a rescue crew has no hose for the house")
	var asks := func() -> Array:
		return chips.items.filter(func(it): return it.problem and it.text == game.tr("radio.rescue_crew.switch_to_attack"))
	var r := _bin_then_house("carrier", D.Fire.NORMAL, 0, "rescue")
	check("a rescue crew puts the bin out", not r.is_empty() and r.out)
	if not r.is_empty():
		check("... then a chip asks to switch it to attack", run_until(func(): return asks.call().size() == 1, 40.0),
			"idle %.1f at %s, house %s" % [r.v.dropped.idle_for, r.v.dropped.cell, r.house])
		run_until(func(): return false, 40.0)
		chips.advance(40.0)
		check("... one that stays, said once, and the crew does not switch by itself", asks.call().size() == 1
			and asks.call()[0].count == 1 and game.station_mgr.carrier_role(r.v) == "rescue")
		var eng: Node3D = game.station_mgr.spawn_vehicle("engine")
		eng.order_move(r.house)
		run_until(func(): return false, 2.0)
		chips.advance(3.0)
		check("... it goes while an engine is on its way there", asks.call().is_empty())
		eng.order_return()
		check("... and comes back when the engine is sent home", run_until(func(): return asks.call().size() == 1, 60.0))
		game.station_mgr.request_role(r.v, "attack")
		chips.advance(3.0)
		check("... switched to attack the chip is gone", asks.call().is_empty())
		check("... and the crew fights the house", run_until(func(): return r.v.dropped.target == r.house, 60.0))

	game.settings.set_value("radio_log", log_was)
	game.hud.show_game()
	game.career.nodes = nodes0


## The same for the ladder truck's gun. A suite of its own ("bin_ladder"), away from the side effects of
## other tests: the outcome used to change from run to run.
func _bin_ladder_tests() -> void:
	game.station_mgr.reset_station()
	var nodes0: Array = game.career.nodes.duplicate()
	game.career.nodes.append("bin")
	var log_was = game.settings.get_value("radio_log")
	game.settings.set_value("radio_log", 2)  # only problems as chips
	game.hud.show_game()
	var chips = game.hud.radio_chips
	var level: int = game.difficulty
	var says_wrong := func() -> bool:
		return chips.items.any(func(it): return it.problem and it.text == game.tr("radio.ladder.wrong_agent"))
	for easy in [true, false]:
		var s := _bin_then_house("ladder", D.Fire.ELECTRIC, 0)
		if s.is_empty():
			continue
		game.difficulty = 0 if easy else 1  # (a new shift sets it)
		s.v.ladder.set_mode(s.v.ladder.Mode.ATTACK)
		run_until(func(): return s.v.is_parked() and s.v.job._is_settled, 240.0)  # the bin may burn out before it is there
		var hydrant = load("res://scripts/world/water_point.gd").new()
		game.world.add_child(hydrant)
		hydrant.setup(game, s.v.cell, D.Src.HYDRANT)
		game.water_points.append(hydrant)
		check("%s, an electrical fire: water makes its wrong-agent chip" % ("Easy" if easy else "Normal"),
			run_until(says_wrong, 60.0), "job %d, %.1f tiles off" % [s.v.job.job, s.v.job.from_truck(s.house)])
		s.v.job.set_agent(D.Agent.CO2)
		game.step(3.0)
		chips.advance(3.0)
		check("... it goes with the right agent", not says_wrong.call())
		if easy:
			check("... and the gun takes on the house", run_until(func(): return s.v.job.target == s.house, 240.0),
				"job %d water %s target %s" % [s.v.job.job, s.v.job.water_state(), s.v.job.target])
	# A house the jet just reaches from the fully extended ladder, though its tile is further than JET_REACH
	# from the tile the basket is over.
	var far := _bin_then_house("ladder", D.Fire.NORMAL, 0, "attack", 16 * 7717)
	game.difficulty = 0  # (a new shift sets it)
	check("a house at the edge of the gun's reach to test with", not far.is_empty())
	if not far.is_empty():
		var job: Node3D = far.v.job
		far.v.ladder.set_mode(far.v.ladder.Mode.ATTACK)
		run_until(func(): return far.v.is_parked() and job._is_settled, 240.0)
		var tap = load("res://scripts/world/water_point.gd").new()
		game.world.add_child(tap)
		tap.setup(game, far.v.cell, D.Src.HYDRANT)
		game.water_points.append(tap)
		check("... the gun puts water on it", run_until(func(): return job.target == far.house and job.spraying, 120.0),
			"%.2f tiles from the truck, %.2f from the basket" % [job.from_truck(far.house), job.from_basket(far.house)])
	game.difficulty = level
	game.settings.set_value("radio_log", log_was)
	game.hud.show_game()
	game.career.nodes = nodes0


# ------------------------------------------------------------------ fallen tree

## A fallen tree call started now (Incidents node 3 on), already lying across the road; null if no tree fits.
## A fallen tree at a random roadside tree, or at the one nearest `near` when given.
func _new_fallen(near := Vector2i(-1, -1)) -> Node3D:
	if not game.incident_dir.fallen_tree("", near):
		return null
	var f: Node3D = game.fallen_trees.back()
	run_until(func(): return f.st != f.St.FALLING, D.FALLEN_FALL_TIME + 1.0)
	return f


## Run until cond, holding fallen tree f's crash clock (the drive there doesn't count).
func _run_fallen(f: Node3D, cond: Callable, max_seconds: float) -> bool:
	return run_until(func():
		if is_instance_valid(f):
			f.waited = 0.0
		return cond.call(), max_seconds)


## Wherever a tree falls, the ladder truck is sent to a place from which its sling reaches every piece on the
## road: at the map edge, beside a hydrant, with one lane or both closed.
func _tree_park_tests() -> void:
	print("  --- where the ladder truck parks at a tree")
	var bad: Array[String] = []
	var seen := 0
	for at: Vector2i in [Vector2i(3, 13), Vector2i(12, 34), Vector2i(28, 23), Vector2i(29, 37), Vector2i(10, 39), Vector2i(43, 23)]:
		_quiet_start()
		var f := _new_fallen(at)
		var lad: Node3D = game.station_mgr.spawn_vehicle("ladder")
		if f == null or lad == null:
			continue
		seen += 1
		lad.job.work_fallen = f
		var spot: Vector2i = lad._drop_tile(f.tile)
		var lane: Vector2i = game.grid.lane_dir(spot)
		var rig_at: Transform3D = lad.job._rig_at(spot, Vector3(lane.x, 0, lane.y))
		var planned: Array = f.road_pieces()
		f.saw_through()
		if planned.is_empty() or f.road_pieces() != planned:
			bad.append("%s: pieces %s, planned %s" % [f.tile, f.road_pieces(), planned])
		if planned.any(func(m: Array) -> bool: return lad.job._lift_height_at(rig_at, m[0], m[1]) < 0.0):
			bad.append("%s: out of reach from %s" % [f.tile, spot])
		for k in D.trail_tiles(lad.body_length()) + 1:
			if f.blocked.has(spot - lane * k):
				bad.append("%s: stands on the tree at %s" % [f.tile, spot])
	check("wherever a tree falls, the ladder truck parks where it reaches every piece on the road", seen >= 5 and bad.is_empty(),
		"%d trees; %s" % [seen, bad])


## A carrier's crew climbs over the tree to get from one side to the other, however the houses stand: here
## they line the road, and the way round the tree leads round the block.
func _fallen_walk_tests() -> void:
	print("  --- the crew's walk to a tree between houses")
	_quiet_start(7)
	var g: FireGrid = game.grid
	var f := _new_fallen(Vector2i(39, 46))
	check("the tree between the houses falls", f != null and f.tile == Vector2i(39, 46), "%s" % [f.tile if f else null])
	if f == null:
		return
	check("its closed tiles are open to people on foot, not to vehicles",
		f.blocked.all(func(c): return not g.closed_to(c, true) and g.closed_to(c, false)))
	var van: Node3D = game.station_mgr.spawn_vehicle("carrier")
	game.view.send_to_fallen(van, game.camera.unproject_position(f.centre()))
	var crew: Node3D = van.dropped
	var walk: Array[Vector2i] = []  # the tiles the crew stood on, from where it got out
	var ok := _run_fallen(f, func():
		if crew.riding == null and (walk.is_empty() or walk.back() != crew.cell):
			walk.append(crew.cell)
		return f.crew != null, 240.0)
	check("the crew gets out beside the tree, not on it", ok and not f.blocked.has(walk[0]), "%s" % [walk])
	check("... and puts both cone rows out without walking round the block", ok and f.coned() and walk.size() <= 13,
		"%d tiles: %s" % [walk.size(), walk])
	f.saw_through()
	ok = _run_fallen(f, func(): return f.st == f.St.OPEN, 120.0)
	check("... once the road is open nothing of it stays closed", ok and f.blocked.all(func(c):
		return not g.blocked_set.has(c) and not g.foot_set.has(c)))


func _fallen_tests() -> void:
	game.station_mgr.reset_station()
	var nodes0: Array = game.career.nodes.duplicate()
	print("  --- only with Incidents node 3")
	game.career.nodes.erase("fallen")
	game.start_mission(1, 5)
	check("the shift schedule has no fallen tree without node 3", not game.schedule.any(func(ev): return ev.kind == "fallen")
		and D.SCHEDULE.any(func(ev): return ev.kind == "fallen"))
	game.career.nodes.append("fallen")
	game.start_mission(1, 5)
	check("... and one with it", game.schedule.any(func(ev): return ev.kind == "fallen"))
	var ev_seen := [false]
	for i in 60:
		game.endless_wave = i
		game.schedule.clear()
		game.endless = true
		game.incident_dir.extend_endless()
		ev_seen[0] = ev_seen[0] or game.schedule.any(func(ev): return ev.kind == "fallen")
	game.endless = false
	check("... endless shifts bring fallen trees too", ev_seen[0])

	print("  --- the call")
	_quiet_start()
	var g: FireGrid = game.grid
	var veg = game.vegetation
	var f := _new_fallen()
	check("a tree falls across a road", f != null and game.fallen_trees.size() == 1)
	if f == null:
		game.career.nodes = nodes0
		return
	var closed_ok: bool = f.blocked.all(func(c): return g.blocked_set.has(c) and g.is_street(c))
	check("... the road under it is closed", not f.blocked.is_empty() and closed_ok, "%s" % [f.blocked])
	check("... the tree left the vegetation, lying down", not veg.trees.has(f.tile) and f.tree != null
		and absf(f.tree.basis.y.normalized().dot(Vector3.UP)) < 0.2)
	check("... it is an incident (the cap, beacons)", game.incident_dir.incidents() >= 1 and game.incident_near(f.tile))
	var jobs: Array = game.hud.job_bar._find_jobs() if game.hud and game.hud.get("job_bar") else []
	check("... the job bar shows it with the fallen tree picture", jobs.is_empty() or jobs.any(func(j): return j.icon == "t_fallen"),
		"%d jobs" % jobs.size())
	var on_tree := [0]
	run_until(func():
		for car in game.traffic.cars:
			if f.blocked.has(car.cell) and not car.service:
				on_tree[0] += 1
		f.waited = 0.0
		return false, 10.0)
	check("traffic never drives into the tree", on_tree[0] == 0, "%d" % on_tree[0])

	print("  --- who can clear it")
	var e: Node3D = game.station_mgr.bay_vehicle(0)
	var tap: Vector2 = game.camera.unproject_position(f.centre())
	check("a tap on the tree finds the call", game.view.fallen_under(tap) == f)
	var e_cell: Vector2i = e.cell
	check("an engine is not sent (a callout says who can)", game.view.send_to_fallen(e, tap) and e.path.is_empty() and e.cell == e_cell)

	print("  --- a carrier's crew saws it up and carries it off")
	var van: Node3D = game.station_mgr.spawn_vehicle("carrier")
	check("tapping the tree with a carrier sends it with its crew", game.view.send_to_fallen(van, tap)
		and van.target == f.van_spot() and van.dropped.ride_dest == f.tile)
	var crew: Node3D = van.dropped
	check("... two cone rows to put out, none out yet", f.tasks.tasks.size() == 2 and not f.coned()
		and f.tasks.tasks.all(func(tk): return tk.props.size() >= 2 and tk.props.all(func(c): return not c.visible)))
	var said := {}  # status texts shown above the crew (mobile_unit.crew_status)
	var ok := _run_fallen(f, func():
		said[tr(crew.crew_status()[1])] = true
		return f.crew != null, 240.0)
	check("the crew's status says it walks there and sets cones", said.has("Walking") and said.has("Setting cones"),
		"%s" % [said.keys()])
	check("a crew alone puts both cone rows out before it saws", ok and f.coned() and f.sawn == 0.0
		and f.tasks.tasks.all(func(tk): return tk.props.all(func(c): return c.visible)),
		"sawn %.1f tasks %s crew at %s blocked %s" % [f.sawn, f.tasks.tasks.map(func(tk): return "%s %s t%.1f done %s" % [tk.id, tk.cell, tk.t, tk.done]),
		crew.cell, f.blocked])
	check("the crew gets out, walks to the tree and gets to work", ok and not crew.model.visible and f.sawyer != null,
		"st %d crew at %s tree %s" % [f.st, crew.cell, f.tile])
	var sawing := [false]
	var heard := [false]
	ok = _run_fallen(f, func():
		if f.saw != null and is_instance_valid(f.saw) and f.saw.visible:
			sawing[0] = true
			game.audio.update(0.0)
			heard[0] = heard[0] or "chainsaw" in game.audio.active_loops()
		return f.st == f.St.CUT, 60.0)
	check("... its status shows the saw", crew.crew_status()[0] == "do_saw", "%s" % [crew.crew_status()])
	check("one saws it through, the tree turns into logs and brush", ok and sawing[0] and f.tree == null
		and f.pieces.size() == f.PIECES.size() and f.pieces.any(func(p): return p.road), "st %d sawn %.1f" % [f.st, f.sawn])
	var money0: float = game.money
	var carried := [false]
	ok = _run_fallen(f, func():
		if f._carry != null and f._phase == 2:
			carried[0] = true
		return f.st == f.St.OPEN, 120.0)
	game.audio.update(0.0)
	check("... the chainsaw is heard while it cuts and stops after", heard[0] and not "chainsaw" in game.audio.active_loops())
	check("both carry the pieces to the sidewalk, the road opens", ok and carried[0]
		and f.blocked.all(func(c): return not g.blocked_set.has(c)), "st %d" % f.st)
	check("... the pieces lie off the road", f.pieces.all(func(p): return not g.is_street(game.world_to_cell(p.node.global_position))))
	check("... that pays", game.money >= money0 + D.MONEY_FALLEN - 0.01)
	check("... the crew shows again", crew.model.visible and f.sawyer == null)
	check("... and its status is its own again", crew.site_job.is_empty() and crew.crew_status()[1] != "Clearing road",
		"%s" % [crew.crew_status()])
	check("... the cones are packed up", f.tasks.tasks.all(func(tk): return tk.props.is_empty()))
	ok = run_until(func(): return not game.fallen_trees.has(f), D.FALLEN_CLEAR_DELAY + 3.0)
	check("a moment later the pieces are gone, the call is over", ok)

	print("  --- two crews: one saws while the other puts the cones out")
	_quiet_start()
	g = game.grid
	var f7 := _new_fallen()
	var van_a: Node3D = game.station_mgr.spawn_vehicle("carrier")
	if f7 != null and van_a != null:
		var tap7: Vector2 = game.camera.unproject_position(f7.centre())
		game.view.send_to_fallen(van_a, tap7)
		var c_a: Node3D = van_a.dropped
		ok = _run_fallen(f7, func(): return f7.tasks.workers().has(c_a), 240.0)
		f7.tasks.get_task("cone_a").need = 9999.0  # (the first crew stays on its cone row)
		var van_b: Node3D = game.station_mgr.spawn_vehicle("carrier")
		game.view.send_to_fallen(van_b, tap7)
		var parallel := [false]
		ok = _run_fallen(f7, func():
			if f7.crew != null and f7.crew != c_a and f7.tasks.workers().has(c_a):
				parallel[0] = true
			return parallel[0], 240.0)
		check("the second crew saws while the first puts out cones", parallel[0])
	_quiet_start()
	var f8 := _new_fallen()
	if f8 != null:
		for tk in f8.tasks.tasks:
			tk.done = true
		run_until(func(): return f8.crashed or f8.crash_car != null, D.FALLEN_CRASH_TIME + 20.0)
		check("with both cone rows out no car drives into the tree", not f8.crashed and f8.crash_car == null)

	print("  --- left alone")
	_quiet_start()
	g = game.grid
	var f2 := _new_fallen()
	if f2 != null:
		var crashes: int = game.accidents.size()
		game.career.nodes.erase("fuel_leak")
		run_until(func(): return f2.crashed, D.FALLEN_CRASH_TIME + 15.0)
		check("without the Car crash node no car drives into it", not f2.crashed and game.accidents.size() == crashes
			and f2.crash_car == null)
		game.career.nodes.append("fuel_leak")
		var sent := [null, null]  # the car, its body material
		ok = run_until(func():
			if sent[0] == null and f2.crash_car != null:
				sent[0] = f2.crash_car
				sent[1] = f2.crash_car.body_mat
			return f2.crashed, 120.0)
		check("with it, a car from traffic drives into the tree", ok and sent[0] != null and game.accidents.size() == crashes + 1)
		if game.accidents.size() > crashes:
			var w: Node3D = game.accidents.back()
			var next_to: bool = f2.blocked.any(func(b): return Vector2(b - w.tiles[0]).length() <= 1.01)
			check("... the crash is right in front of it, someone trapped", next_to and w.victims.size() == 1,
				"%s vs %s" % [w.tiles, f2.blocked])
			var m0: MeshInstance3D = w.models[0]
			# Car bodies are drawn with the vehicle paint shader in the car's colour (UnitKit.make).
			var colour: Color = (sent[1] as StandardMaterial3D).albedo_color
			var same: bool = range(m0.mesh.get_surface_count()).any(func(i):
				var mat := m0.get_surface_override_material(i) as ShaderMaterial
				return mat != null and mat.get_shader_parameter("colour") == colour)
			check("... the wreck is that car (its colour), the car left traffic", same and not game.traffic.cars.has(sent[0]))
		check("... the tree still closes the road", f2.open() and f2.blocked.all(func(c): return g.blocked_set.has(c)))

	print("  --- the ladder truck")
	game.career.lifetime = 16
	_quiet_start()
	g = game.grid
	game.difficulty = 0  # Easy: the truck runs the job by itself
	game.bank = 5000
	var f3 := _new_fallen()
	var lad: Node3D = game.station_mgr.spawn_vehicle("ladder")
	if f3 != null and lad != null:
		var tap3: Vector2 = game.camera.unproject_position(f3.centre())
		check("a ladder truck can be sent to the tree", game.view.send_to_fallen(lad, tap3) and lad.job.work_fallen == f3)
		ok = _run_fallen(f3, func(): return lad.job.crew_aboard() and not lad.ladder.busy() and lad.job.job == lad.job.Job.WORK, 300.0)
		_run_fallen(f3, func(): return false, 10.0)
		check("... on its own it can't saw: the tree stays as it is", ok and f3.st == f3.St.DOWN, "st %d job %d" % [f3.st, lad.job.job])
		f3.saw_through()  # a carrier's crew has sawn it
		var slung := [false]
		ok = _run_fallen(f3, func():
			if lad.job.job == lad.job.Job.LIFT_CARRY:
				slung[0] = true
			return f3.st == f3.St.OPEN, 300.0)
		check("... its sling lifts the pieces onto the sidewalk, the road opens", ok and slung[0]
			and f3.blocked.all(func(c): return not g.blocked_set.has(c)), "st %d job %d mode %d aboard %s deployed %s busy %s liftable %d heights %s" % [f3.st,
			lad.job.job, lad.ladder.mode, lad.job.crew_aboard(), lad.ladder.is_deployed(), lad.ladder.busy(), f3.liftable().size(),
			f3.liftable().map(func(p): return lad.job._lift_height(p))])
		check("... the pieces lie off the road", f3.pieces.all(func(p): return not g.is_street(game.world_to_cell(p.node.global_position))))
		var at3: Vector3 = lad.position
		ok = run_until(func(): return lad.ladder.is_stowed() and lad.job.job == lad.job.Job.IDLE, 120.0)
		check("... then the truck packs up and stays where it is", ok and lad.is_parked() and lad.position.distance_to(at3) < 0.05,
			"job %d" % lad.job.job)

	_tree_park_tests()

	print("  --- the ladder truck and a carrier together (Normal: the player sets the truck up)")
	_quiet_start()
	g = game.grid
	game.difficulty = 1
	game.bank = 5000
	var f5 := _new_fallen(Vector2i(28, 27))  # room beside the tree for the truck and the carrier
	var lad5: Node3D = game.station_mgr.spawn_vehicle("ladder")
	if f5 != null and lad5 != null:
		var tap5: Vector2 = game.camera.unproject_position(f5.centre())
		game.view.send_to_fallen(lad5, tap5)
		ok = _run_fallen(f5, func(): return lad5.path.is_empty() and not lad5.at_home and lad5.is_parked(), 300.0)
		ok = ok and lad5.job.toggle_legs()
		ok = ok and _run_fallen(f5, func(): return lad5.ladder.is_deployed() and not lad5.ladder.busy(), 60.0)
		ok = ok and lad5.job.board_crew()
		ok = ok and _run_fallen(f5, func(): return lad5.job.crew_aboard() and not lad5.ladder.busy(), 60.0)
		check("the player sets the truck up at the tree", ok, "job %d" % lad5.job.job)
		var van5: Node3D = game.station_mgr.spawn_vehicle("carrier")
		game.view.send_to_fallen(van5, tap5)
		var early := [false]
		var crew_logs := [0]
		var sling_brush := [false]
		ok = _run_fallen(f5, func():
			if lad5.job.lift != null and f5.sawn < f5.saw_need:
				early[0] = true
			if lad5.job.lift != null and lad5.job.lift.model == "brush" and f5.crew != null:
				sling_brush[0] = true
			if f5._carry != null and f5._carry.model == "log":
				crew_logs[0] += 1
			return f5.st == f5.St.OPEN, 400.0)
		var by_sling: int = f5.pieces.filter(func(p): return p.model == "log" and p.road).size()
		check("... it lifts pieces by itself while the crew still saws", ok and early[0], "st %d" % f5.st)
		check("... the crew leaves the logs to it", crew_logs[0] == 0 and by_sling > 0, "crew carried logs %d frames" % crew_logs[0])
		check("... and carries the brush itself (the sling takes no brush while they are here)", not sling_brush[0])

	print("  --- a ladder truck with its legs down nearby takes the logs over")
	_quiet_start()
	game.difficulty = 1
	var f6 := _new_fallen()
	var lad6: Node3D = game.station_mgr.spawn_vehicle("ladder")
	if f6 != null and lad6 != null:
		lad6.order_move(f6.ladder_spot())  # driven there, not sent to the tree
		ok = _run_fallen(f6, func(): return lad6.path.is_empty() and not lad6.at_home and lad6.is_parked(), 300.0)
		ok = ok and lad6.job.toggle_legs()
		var van6: Node3D = game.station_mgr.spawn_vehicle("carrier")
		game.view.send_to_fallen(van6, game.camera.unproject_position(f6.centre()))
		var crew_logs6 := [0]
		_run_fallen(f6, func():
			if f6._carry != null and f6._carry.model == "log":
				crew_logs6[0] += 1
			return lad6.ladder.is_deployed() and not lad6.ladder.busy(), 60.0)
		check("... the truck takes the tree on, the crew leaves the logs", ok and lad6.job.work_fallen == f6
			and crew_logs6[0] == 0, "work %s logs %d" % [lad6.job.work_fallen, crew_logs6[0]])
		ok = ok and lad6.job.board_crew()
		ok = ok and _run_fallen(f6, func(): return f6.st == f6.St.OPEN, 400.0)
		check("... and lifts them once its crew is aboard", ok, "st %d" % f6.st)

	_fallen_walk_tests()

	print("  --- the shift waits for the tree")
	_quiet_start()
	game.schedule = []
	var f4 := _new_fallen()
	if f4 != null:
		game.step(1.0)
		check("no victory while a fallen tree closes a road", game.is_playing())
	game.career.nodes = nodes0


# ---------------------------------------------------------------- grass fire

## A grass fire on a random open lawn, or on the one nearest `near` when given.
func _new_grass(near := Vector2i(-1, -1)) -> Node3D:
	if not game.incident_dir.grass_fire("", near):
		return null
	return game.grass_fires.back()


func _grass_tests() -> void:
	game.station_mgr.reset_station()
	var nodes0: Array = game.career.nodes.duplicate()
	print("  --- only with Incidents node 4")
	game.career.nodes.erase("grass")
	game.start_mission(1, 5)
	check("the shift schedule has no grass fire without node 4", not game.schedule.any(func(ev): return ev.kind == "grass")
		and D.SCHEDULE.any(func(ev): return ev.kind == "grass"))
	game.career.nodes.append("grass")
	game.start_mission(1, 5)
	check("... and one with it", game.schedule.any(func(ev): return ev.kind == "grass"))
	var ev_seen := [false]
	for i in 60:
		game.endless_wave = i
		game.schedule.clear()
		game.endless = true
		game.incident_dir.extend_endless()
		ev_seen[0] = ev_seen[0] or game.schedule.any(func(ev): return ev.kind == "grass")
	game.endless = false
	check("... endless shifts bring grass fires too", ev_seen[0])

	print("  --- the call")
	_quiet_start()
	var g: FireGrid = game.grid
	var f := _new_grass()
	check("an open lawn catches fire", f != null and game.grass_fires.size() == 1 and f.burning())
	if f == null:
		game.career.nodes = nodes0
		return
	var lawn_ok: bool = f.lawn.all(func(c): return g.mat[g.idx(c)] == D.Mat.YARD and g.bld[g.idx(c)] < 0 and g.lawn_set.get(c) == f)
	check("... its lawn is grass round where it started", f.lawn.size() >= 9 and f.lawn.size() <= D.GRASS_LAWN_TILES
		and lawn_ok and f.lawn.has(f.tile), "%d tiles" % f.lawn.size())
	check("... it is an incident (the cap, beacons)", game.incident_dir.incidents() >= 1 and game.incident_near(f.tile))
	var jobs: Array = game.hud.job_bar._find_jobs() if game.hud and game.hud.get("job_bar") else []
	check("... the job bar shows it with the grass fire picture", jobs.is_empty() or jobs.any(func(j): return j.icon == "t_grass"),
		"%d jobs" % jobs.size())
	game.step(40.0)
	var burnt: int = f.lawn.filter(func(c): return g.fuel[g.idx(c)] <= 0.0).size()
	var lit: int = f.burning_tiles().size()
	check("left alone it spreads fast as a ring: burnt out behind, burning at the edge", burnt >= 1 and lit >= 3
		and g.is_burning(f.tile) == false, "%d burnt, %d burning" % [burnt, lit])

	print("  --- a carrier's crew and fire beaters")
	_quiet_start()
	g = game.grid
	f = _new_grass()
	var e: Node3D = game.station_mgr.bay_vehicle(0)
	var tap: Vector2 = game.camera.unproject_position(game.cell_to_world(f.tile))
	check("a tap on the burning grass finds it", game.view.grass_under(tap) == f)
	check("... an engine's tap is an ordinary order on the fire", not game.view.send_to_grass(e, tap))
	var van: Node3D = game.station_mgr.spawn_vehicle("carrier")
	check("tapping it with a carrier sends it with its crew", game.view.send_to_grass(van, tap) and van.target == f.van_spot()
		and van.dropped.beating == f)
	var crew: Node3D = van.dropped
	var money0: float = game.money
	var seen := [false]
	var ok := run_until(func():
		seen[0] = seen[0] or (not crew.beaters.is_empty() and crew.beaters[0].visible)
		return f.st != f.St.BURNING, 300.0)
	var left: int = f.lawn.filter(func(c): return g.fuel[g.idx(c)] > 0.0).size()
	check("the crew gets out and beats the flames out", ok and seen[0], "seen %s, st %d" % [seen[0], f.st])
	check("... grass is left unburnt", left >= 1, "%d of %d" % [left, f.lawn.size()])
	check("... that pays", game.money >= money0 + D.MONEY_GRASS - 0.01)
	check("... the lawn is ordinary grass again", f.lawn.all(func(c): return not g.lawn_set.has(c)))
	game.step(1.0)
	check("... and the crew puts the beaters away", not crew.beaters[0].visible)
	var burnt_c := Vector2i(-1, -1)
	for c in f.lawn:
		if g.ever_burned[g.idx(c)] == 1:
			burnt_c = c
	check("the shift may end with the burnt grass still black", not f.burning() and game.grass_fires.has(f))
	game.step(D.GRASS_REGROW_TIME + 1.0)
	check("after a while the burnt grass is green again, the call is gone", game.grass_fires.is_empty() and burnt_c.x >= 0
		and is_equal_approx(g.fuel[g.idx(burnt_c)], D.START_FUEL[D.Mat.YARD]) and g.ever_burned[g.idx(burnt_c)] == 0)
	if game.vegetation and game.vegetation.tuft_index.has(burnt_c):
		game.vegetation.refresh()
		check("... its grass tufts too", not game.vegetation.tuft_burnt.get(burnt_c, false))

	print("  --- an engine")
	_quiet_start()
	g = game.grid
	f = _new_grass(Vector2i(15, 20))  # a compact lawn near the station: the deck gun reaches all of it
	game.step(15.0)  # the alarm, then it sets off
	var eng: Node3D = game.station_mgr.bay_vehicle(0)
	eng.order_move(f.van_spot())
	var t1: float = game.mission_time
	ok = run_until(func(): return f.st != f.St.BURNING, 120.0)
	left = f.lawn.filter(func(c): return g.fuel[g.idx(c)] > 0.0).size()
	check("an engine parked by it puts it out in good time, most of the grass saved", ok and left * 2 > f.lawn.size(),
		"%.0f s, %d of %d left" % [game.mission_time - t1, left, f.lawn.size()])
	game.career.nodes = nodes0


# ---------------------------------------------------------------- fires at the farm

## Barn, hay and field fires (D.HAY_GROWTH, D.FIELD_SHARE), in Elm Park.
func _farm_fire_tests() -> void:
	var nodes0: Array = game.career.nodes.duplicate()
	if not game.career.nodes.has("grass"):
		game.career.nodes.append("grass")
	var dir = game.incident_dir
	_quiet_start()
	check("a town without a farm has no barn fire and no field fire", game.grid.barn < 0 and not dir.outbreak(0, 0, false, true)
		and not dir.field_fire() and game.grid.burning_count() == 0)
	game.district = "elm"
	print("  --- the barn")
	# Left alone, both ways it can start.
	var first := {}  # "barn", "hay" -> seconds until a second barn tile (barn) or the barn (hay) burns
	var stable_at := {}
	var words := {}
	for k in 12:
		if first.size() == 2:
			break
		_quiet_start(k + 1)
		var g: FireGrid = game.grid
		var kinds: Dictionary = g.farm_buildings()
		var stable: Array = g.building_tiles[kinds.find_key("stable")]
		var people: int = game.victims.size()
		var ok: bool = dir.outbreak(1, 1, false, true)
		var hay: bool = g.is_burning(game.farm_props.stack)
		var way := "hay" if hay else "barn"
		if not ok or first.has(way):
			continue
		var jobs: Array = game.hud.job_bar._find_jobs()
		words[way] = [jobs[0].name, jobs[0].icon, game.victims.size() - people]
		var barn: Array = g.building_tiles[g.barn]
		var t := 0.0
		while t < 400.0 and not stable_at.has(way):
			game.step(1.0)
			t += 1.0
			if not first.has(way) and barn.filter(func(c: Vector2i) -> bool: return g.is_burning(c)).size() >= (1 if hay else 2):
				first[way] = t
			if stable.any(func(c: Vector2i) -> bool: return g.is_burning(c)):
				stable_at[way] = t
	check("the barn burns, or the hay beside it first", first.size() == 2, str(first))
	if first.size() == 2:
		check("... burning hay leaves time to save the barn", first.hay >= 25.0 and first.hay > first.barn, str(first))
		check("... left alone, the fire reaches the stable", not stable_at.is_empty(), str(stable_at))
		check("... the job bar names them, the hay with its own picture", words.barn[0] == tr("job.barn") and words.hay[0] == tr("job.hay")
			and words.hay[1] == "t_hay", str(words))
		check("... people are caught in a burning barn, nobody while only the hay burns", words.barn[2] == 2 and words.hay[2] == 0, str(words))
	print("  --- a field")
	_quiet_start()
	var g2: FireGrid = game.grid
	check("a field of ripe crops catches fire", dir.field_fire() and game.grass_fires.size() == 1 and game.grass_fires[0].field)
	var f: Node3D = game.grass_fires.back()
	check("... only ripe crops belong to it", f.lawn.size() >= 9 and f.lawn.size() <= D.FIELD_TILES and f.lawn.has(f.tile)
		and f.lawn.all(func(c: Vector2i) -> bool: return g2.field_set.has(c) and game.vegetation.ripe(c)), "%d tiles" % f.lawn.size())
	var jobs2: Array = game.hud.job_bar._find_jobs()
	check("... the job bar shows it with a picture of its own",
		jobs2.any(func(j: Dictionary) -> bool: return j.icon == "t_field" and j.name == tr("job.field")))
	check("... a carrier can park on a street near it", g2.is_street(f.van_spot()))
	var van: Node3D = game.station_mgr.spawn_vehicle("carrier")
	var tap: Vector2 = game.camera.unproject_position(game.cell_to_world(f.tile))
	check("... a tap with a carrier sends its crew with fire beaters", game.view.send_to_grass(van, tap) and van.dropped.beating == f)
	var money0: float = game.money
	var ok2 := run_until(func(): return f.st != f.St.BURNING, 300.0)
	var left: int = f.lawn.filter(func(c: Vector2i) -> bool: return g2.fuel[g2.idx(c)] > 0.0).size()
	check("... the crew puts it out, part of the crops saved, and that pays", ok2 and left >= 1 and game.money >= money0 + D.MONEY_FIELD - 0.01,
		"%d of %d left" % [left, f.lawn.size()])
	var burnt: Array = f.lawn.filter(func(c: Vector2i) -> bool: return g2.fuel[g2.idx(c)] <= 0.0)
	game.step(D.GRASS_REGROW_TIME + 1.0)
	check("... the burnt crops stay black", not burnt.is_empty() and burnt.all(func(c: Vector2i) -> bool: return g2.fuel[g2.idx(c)] <= 0.0))
	print("  --- the clock star")
	var near: Vector2i = g2.station_bays[0]
	var far := near
	for c: Vector2i in g2.track_set:
		if game.station_distance(c) > game.station_distance(far):
			far = c
	var p0: float = game.par_time
	dir.add_par("outbreak", 0, near)
	var p1: float = game.par_time
	dir.add_par("outbreak", 0, far)
	var more: float = (game.par_time - p1) - (p1 - p0)
	var want: float = maxi(0, game.station_distance(far) - D.PAR_DRIVE) / D.ENGINE_SPEED * float(D.DIFFICULTY[game.difficulty].par_scale)
	check("a call far out adds the longer drive to the clock star's time", is_equal_approx(more, want), "%.1f s, %d tiles" % [more, game.station_distance(far)])
	game.district = "square"
	game.career.nodes = nodes0
	_quiet_start()


# ------------------------------------------------------------------ gas leak

## A gas leak call started now (Incidents node 5 on); null if no house fits.
func _new_gas() -> Node3D:
	if not game.incident_dir.gas_leak():
		return null
	return game.gas_leaks.back()


## A valve behind its house (FIREGAME-210): its picture over the call is in view and takes the tap.
## A suite of its own ("gas_valve"), away from the side effects of other tests.
func _hidden_valve_tests() -> void:
	game.station_mgr.reset_station()
	game.career.nodes.append("gas")
	var f: Node3D = null
	for sd in range(1, 41):
		_quiet_start(sd)
		f = _new_gas()
		if f != null and game.view.pick_cell(_tap_at(f.valve_cell)) != f.valve_cell:
			break
		f = null
	check("a gas leak with its valve hidden", f != null)
	var van: Node3D = game.station_mgr.spawn_vehicle("carrier")
	if f == null or van == null:
		return
	for tk in f.tasks.tasks:
		check("a tap on the picture of %s means its place" % tk.id,
			game.view.pick_cell(game.camera.unproject_position(tk.sprite.global_position)) == tk.cell)
	game.view.send_to_gas(van, _tap_at(f.house[0]))
	var crew: Node3D = van.dropped
	var there := _run_gas(f, func(): return crew.riding == null and crew.path.is_empty() and f.near(crew.cell), 300.0)
	var vt = f.tasks.get_task("valve")
	game.focus_camera(f.centre())
	f.tasks.step(0.0, f.near)  # the pictures turn with the camera
	check("... the crew tapped onto the valve's picture goes to the valve", there
		and game.view.send_to_gas(crew, game.camera.unproject_position(vt.sprite.global_position)) and vt.by == crew)
	check("... the gas hisses", "gas_hiss" in game.audio.active_loops())
	check("... and shuts it", _run_gas(f, func(): return vt.done, 60.0))
	game.step(0.1)
	check("... no more hiss", not "gas_hiss" in game.audio.active_loops())


## Run until cond, keeping gas leak f's level under the spark mark while its valve is open (no random
## bang from passing traffic while the crews are on their way).
func _run_gas(f: Node3D, cond: Callable, max_seconds: float) -> bool:
	return run_until(func():
		if is_instance_valid(f) and not f.valve_shut and f.st == f.St.LEAKING:
			f.level = minf(f.level, D.GAS_SPARK_FROM - 0.05)
		return cond.call(), max_seconds)


## Screen point over tile c (a tap on it).
func _tap_at(c: Vector2i) -> Vector2:
	return game.camera.unproject_position(game.cell_to_world(c))


## Gas leak f's entry in the job bar, or null.
func _gas_job(f: Node3D):
	for j in game.hud.job_bar._find_jobs():
		if j.get("gas") == f:
			return j
	return null


## Every task of gas leak f is just done, some gas is left (FIREGAME-201): a calm badge and job bar that count
## down, crews that do not look as if they waited for an order.
func _gas_airing_tests(f: Node3D, crew: Node3D) -> void:
	print("  --- only the gas has to thin out")
	f.level = 0.9
	f._air_from = 0.9
	game.step(0.1)
	check("all tasks done: the call is airing out", f.airing() and f.badge.visible and not f.helper.visible)
	check("... the badge is the calm one, without pulse or tint", f.badge.texture == f._air_texture(int(f.aired() * f.AIR_STEPS))
		and f.badge.scale == Vector3.ONE and f.badge.modulate == Color.WHITE)
	var bar = game.hud.job_bar
	check("... the job bar knows it only waits", bar._waiting_only(_gas_job(f)) and f.aired() < 0.05, "%.2f" % f.aired())
	crew.path.clear()
	check("... the crew shows a tick, not the waiting clock", game.incident_dir.done_status(f.door_cell, "rescue")[0] == "st_ready"
		and crew.crew_status()[0] != "clock", str(crew.crew_status()))
	var eng: Node3D = game.station_mgr.bay_vehicle(0)
	var was: Vector2i = eng.cell
	eng.cell = f.closed[0]
	check("... an engine that can still spark the gas is not \"done\"", not f.airing())
	eng.cell = was
	f.level = D.GAS_SPARK_FROM - 0.05
	check("... thin gas: the crew may go home", game.incident_dir.done_status(f.door_cell, "rescue")[0] == "home")
	check("... nothing of it far from the house", game.incident_dir.done_status(Vector2i(-50, -50), "rescue").is_empty())
	game.step(0.1)
	check("... the countdown goes on", f.aired() > 0.6 and f.aired() < 1.0, "%.2f" % f.aired())


## Only an engine at the leak: the picture of a carrier on rescue shows who is missing.
func _gas_helper_tests() -> void:
	print("  --- the evacuation needs a rescue crew")
	_quiet_start()
	var f := _new_gas()
	if f == null:
		check("a second house fits a gas leak", false)
		return
	game.step(0.1)
	check("a new call asks for nothing but the call itself", not f.helper.visible and not f.airing())
	for id in ["valve", "cone_a", "cone_b"]:
		var tk = f.tasks.get_task(id)
		tk.done = true
		f._task_done(tk)
	game.step(0.1)
	check("all but the evacuation done: not finished, a carrier is asked for", not f.airing() and f.needs_rescue_crew()
		and f.helper.visible)
	var who: Dictionary = UnitHelp.helper_for(game, "evac")
	check("... with the rescue role", D.vehicle_kind(who.type) == "carrier" and who.badge == "rescue", str(who))
	var van: Node3D = game.station_mgr.spawn_vehicle("carrier")
	game.view.send_to_gas(van, _tap_at(f.house[0]))
	game.step(0.1)
	check("... no longer once one is on its way", not f.needs_rescue_crew() and not f.helper.visible)


func _gas_tests() -> void:
	game.station_mgr.reset_station()
	var nodes0: Array = game.career.nodes.duplicate()
	print("  --- only with Incidents node 5")
	game.career.nodes.erase("gas")
	game.start_mission(1, 5)
	check("the shift schedule has no gas leak without node 5", not game.schedule.any(func(ev): return ev.kind == "gas")
		and D.SCHEDULE.any(func(ev): return ev.kind == "gas"))
	game.career.nodes.append("gas")
	game.start_mission(1, 5)
	check("... and one with it", game.schedule.any(func(ev): return ev.kind == "gas"))
	var ev_seen := [false]
	for i in 80:
		game.endless_wave = i
		game.schedule.clear()
		game.endless = true
		game.incident_dir.extend_endless()
		ev_seen[0] = ev_seen[0] or game.schedule.any(func(ev): return ev.kind == "gas")
	game.endless = false
	check("... endless shifts bring gas leaks too", ev_seen[0])

	print("  --- the call")
	_quiet_start()
	var g: FireGrid = game.grid
	var f := _new_gas()
	check("a house smells of gas", f != null and game.gas_leaks.size() == 1)
	if f == null:
		game.career.nodes = nodes0
		return
	check("... a low house, people inside", f.residents.size() >= D.GAS_RESIDENTS_MIN
		and f.house.all(func(c): return game.tile_storeys[g.idx(c)] < D.LADDER_STOREYS))
	check("... four tasks: evacuate, valve, two cone rows", f.tasks.tasks.map(func(tk): return tk.id) == ["evac", "valve", "cone_a", "cone_b"])
	check("... the road in front is a straight stretch, still open", f.closed.size() >= 2
		and f.closed.all(func(c): return g.is_street(c) and not g.blocked_set.has(c)))
	check("... the valve stands at the kerb, the door is beside the house", not g.is_street(f.valve_cell)
		and g.bld[g.idx(f.valve_cell)] < 0 and g.bld[g.idx(f.door_cell)] < 0 and f.valve != null)
	check("... it is an incident", game.incident_dir.incidents() >= 1 and game.incident_near(f.house[0]))
	var jobs: Array = game.hud.job_bar._find_jobs() if game.hud and game.hud.get("job_bar") else []
	check("... the job bar shows it with the gas sign", jobs.is_empty() or jobs.any(func(j): return j.icon == "t_gas"),
		"%d jobs" % jobs.size())
	_run_gas(f, func(): return false, 8.0)
	check("the residents wait inside", f.residents.all(func(v): return is_instance_valid(v) and v.stay_in and f.house.has(v.cell)))
	check("... marked like victims: beacon and badge over the roof", f.residents.all(func(v): return v.beam.visible and v.badge.visible))
	var site := {"b": f.b, "n": 1}
	check("... the edge arrow counts them", game.hud.fire_indicators._trapped_at(site, f.centre()) == f.residents.size()
		if game.hud and game.hud.get("fire_indicators") else true)
	game.step(5.0)
	check("the gas level rises", f.level > 0.0)

	print("  --- a carrier and an engine share the tasks")
	var van: Node3D = game.station_mgr.spawn_vehicle("carrier")
	var eng: Node3D = game.station_mgr.bay_vehicle(0)
	var tap: Vector2 = _tap_at(f.house[0])
	check("a tap on the house finds the call", game.view.gas_under(tap) == f)
	check("an engine sent to it parks well away", game.view.send_to_gas(eng, tap) and eng.goal.x >= 0
		and f._dist_to_house(eng.goal) >= D.GAS_PARK_MIN, "goal %s" % [eng.goal])
	check("a carrier sent to it parks well away, its crew walks to the door", game.view.send_to_gas(van, tap)
		and f._dist_to_house(van.target) >= D.GAS_PARK_MIN and van.dropped.ride_dest == f.door_cell,
		"target %s" % [van.target])
	var crew: Node3D = van.dropped
	var both := [false]
	var twice := [false]
	var via_door := {}  # resident -> walked over the crew's door tile
	var taken := {}
	var ok := _run_gas(f, func():
		f.level = maxf(f.level, 0.05)  # (not made safe before every task is seen done)
		var ws: Array = f.tasks.workers()
		for v in f.residents:
			if is_instance_valid(v) and v.cell == f.door_cell:
				via_door[v] = true
		var ids := {}
		for tk in f.tasks.tasks:
			if tk.by != null:
				if ids.has(tk.by):
					twice[0] = true
				ids[tk.by] = true
				taken[tk.by.get_instance_id()] = tk.by
		if ws.has(crew) and ws.any(func(u): return u != crew):
			both[0] = true
		if not both[0]:  # whoever arrives first does not finish before the other crew is there
			for tk in f.tasks.tasks:
				tk.t = minf(tk.t, tk.need * 0.5)
		return f.tasks.is_done("evac") and f.tasks.is_done("valve") and f.road_closed, 300.0)
	check("both crews take tasks at the same time", both[0], "workers seen %s" % [taken.values()])
	check("... never two tasks for one crew", not twice[0])
	check("... the engine's hand-line crew is one of them", taken.values().any(func(u): return u is AttackCrewScript))
	check("evacuated, the valve shut and both cone rows out", ok, "evac %s valve %s closed %s level %.2f" % [
		f.tasks.is_done("evac"), f.valve_shut, f.road_closed, f.level])
	check("... the residents left the house", f.residents.all(func(v): return not is_instance_valid(v) or not v.stay_in))
	check("... the road in front is closed", f.closed.all(func(c): return g.blocked_set.has(c)))
	check("... to vehicles, crews on foot walk through", f.closed.all(func(c):
		return g.closed_to(c, false) and not g.closed_to(c, true)))
	check("... the cones stand", f.cones.cone_a.all(func(c): return c.visible) and f.cones.cone_b.all(func(c): return c.visible))
	check("no victory while the gas leak is open", game.is_playing())
	_gas_airing_tests(f, crew)
	var money0: float = game.money
	ok = run_until(func():
		for v in f.residents:
			if is_instance_valid(v) and v.cell == f.door_cell:
				via_door[v] = true
		return f.st != f.St.LEAKING, D.GAS_FALL_TIME + 60.0)
	check("... the residents went out through the door the crew was at", via_door.size() == f.residents.size(),
		"%d of %d" % [via_door.size(), f.residents.size()])
	check("the gas thins out and the call is made safe, no bang", ok and f.st == f.St.CLEARED and not f.exploded,
		"st %d level %.2f" % [f.st, f.level])
	check("... that pays", game.money >= money0 + D.MONEY_GAS - 0.01)
	game.step(0.5)
	check("... the badge is a tick now, the job bar still shows the call as done", f.badge.visible and not f.airing()
		and f.badge.texture == f._safe_texture() and is_equal_approx(f.aired(), 1.0) and _gas_job(f) != null
		and game.hud.job_bar._waiting_only(_gas_job(f)))
	ok = run_until(func(): return not game.gas_leaks.has(f), D.GAS_CLEAR_DELAY + 3.0)
	check("a moment later the cones are gone and the road opens", ok and f.closed.all(func(c): return not g.blocked_set.has(c)))

	_gas_helper_tests()

	print("  --- a crew sent onto a task takes it")
	# A leak whose valve is in view: a tap on one behind its house lands on the house (see _hidden_valve_tests).
	var f2: Node3D = null
	for k in 20:
		_quiet_start(5 + k)
		g = game.grid
		f2 = _new_gas()
		if f2 != null and game.view.pick_cell(_tap_at(f2.valve_cell)) == f2.valve_cell:
			break
		f2 = null
	check("a gas leak with its valve in view to test with", f2 != null)
	var van2: Node3D = game.station_mgr.spawn_vehicle("carrier")
	if f2 != null and van2 != null:
		game.view.send_to_gas(van2, _tap_at(f2.house[0]))
		var c2: Node3D = van2.dropped
		ok = _run_gas(f2, func(): return c2.riding == null and c2.path.is_empty() and f2.near(c2.cell), 300.0)
		var vt = f2.tasks.get_task("valve")
		check("tapping the valve with the crew sends it to the valve", ok and game.view.send_to_gas(c2, _tap_at(f2.valve_cell))
			and vt.by == c2)
		ok = _run_gas(f2, func(): return vt.done or f2.tasks.is_done("evac"), 60.0)
		check("... it shuts the valve before anything else", ok and vt.done and not f2.tasks.is_done("evac"))


	print("  --- sparks and the bang")
	_quiet_start()
	g = game.grid
	var f3 := _new_gas()
	if f3 != null:
		var e3: Node3D = game.station_mgr.bay_vehicle(0)
		var near_road: Vector2i = f3.closed[0]
		e3.order_move(near_road)  # an engine driven right up to the house
		ok = run_until(func():
			f3.level = maxf(f3.level, 0.5)
			return f3.exploded, 300.0)
		check("an engine parked at the house sets the gas off", ok, "engine at %s" % [e3.cell])
		check("... the house burns", f3.house.any(func(c): return g.is_burning(c)))
		var trapped_all: bool = f3.residents.all(func(v): return not is_instance_valid(v) or v.kind == VictimScript.Kind.TRAPPED)
		check("... the residents still inside are trapped", trapped_all)
		check("... a bang is never shown as done", not f3.airing() and not f3.badge.visible and not f3.helper.visible)
		check("... no evacuation task now, the valve still to shut", f3.tasks.get_task("evac").cancelled
			and f3.tasks.get_task("valve").open())
		for c in f3.house:
			g.intensity[g.idx(c)] = 0.0
		ok = run_until(func(): return f3.house.any(func(c): return g.is_burning(c)), D.GAS_RELIGHT_TIME + 2.0)
		check("with the valve open the put-out house lights again", ok)
		var vt3 = f3.tasks.get_task("valve")
		vt3.done = true
		f3._task_done(vt3)
		for id in ["cone_a", "cone_b"]:
			f3.tasks.cancel(id)
		game.step(0.1)
		check("... with every task done the ticks go while the house burns", not f3.airing() and not f3.badge.visible
			and f3.tasks.icon_spots().is_empty() and _gas_job(f3) == null)
		for c in f3.house:
			g.intensity[g.idx(c)] = 0.0
		ok = run_until(func(): return not game.gas_leaks.has(f3), D.GAS_RELIGHT_TIME + 3.0)
		check("valve shut and the fire out: it stays out, the call is over", ok and not f3.house.any(func(c): return g.is_burning(c)))
	game.career.nodes = nodes0


# ------------------------------------------------------------------ storm

func _storm_tests() -> void:
	game.station_mgr.reset_station()
	var nodes0: Array = game.career.nodes.duplicate()
	print("  --- only with Incidents node 10")
	game.career.nodes.erase("storm")
	game.start_mission(1, 5)
	check("the shift schedule has no storm without node 10", not game.schedule.any(func(ev): return ev.kind == "storm")
		and D.SCHEDULE.any(func(ev): return ev.kind == "storm"))
	game.career.nodes.append_array(["storm", "grass", "fallen"])
	game.start_mission(1, 5)
	check("... and one with it", game.schedule.any(func(ev): return ev.kind == "storm"))
	var ev_seen := [false]
	for i in 60:
		game.endless_wave = i
		game.schedule.clear()
		game.endless = true
		game.incident_dir.extend_endless()
		ev_seen[0] = ev_seen[0] or game.schedule.any(func(ev): return ev.kind == "storm")
	game.endless = false
	check("... endless shifts bring storms too", ev_seen[0])

	print("  --- rain slows the fire")
	var heat := [0.0, 0.0]
	for k in 2:
		_quiet_start()
		var g: FireGrid = game.grid
		var b := _building_with(g, D.Fire.NORMAL)
		var c: Vector2i = g.building_tiles[b][0]
		g.rain = float(k)
		g.ignite(c, D.Fire.NORMAL, 1.0, false, false, true)
		for n in 40:
			g.tick()
		for d in FireGrid.DIRS:
			if g.in_bounds(c + d):
				heat[k] += g.exposure[g.idx(c + d)] + (1.0 if g.is_burning(c + d) else 0.0)
	check("in the rain a fire heats its neighbours about half as fast", heat[1] < heat[0] * 0.75 and heat[1] > 0.0,
		"dry %.2f, rain %.2f" % [heat[0], heat[1]])

	print("  --- the storm")
	_quiet_start()
	var dir = game.incident_dir
	check("a storm rolls in", dir.storm() and game.storm != null)
	var s: Node3D = game.storm
	check("... it is an incident while it lasts", dir.incidents() >= 1)
	check("... only one storm at a time", not dir.storm())
	game.step(0.5)
	check("... the rain starts light", game.grid.rain > 0.0 and game.grid.rain < 0.5, "%.2f" % game.grid.rain)
	var most := [0]
	var ok := run_until(func():
		most[0] = maxi(most[0], s.open_calls())
		return not s.calls.is_empty(), D.STORM_RAMP + D.STORM_FIRST_CALL + 2.0)
	check("... full rain, then lightning hits a roof first", ok and is_equal_approx(game.grid.rain, 1.0) and s.calls[0][0] == "roof"
		and (game.grid.building_tiles[s.calls[0][1]] as Array).any(func(c): return game.grid.is_burning(c)))
	var made := [0, []]
	ok = run_until(func():
		if game.storm == null:
			return true
		most[0] = maxi(most[0], s.open_calls())
		made[0] = s.calls.size()
		made[1] = s.kinds_started.duplicate()
		return false, D.STORM_TIME + D.STORM_CLEAR + 5.0)
	check("the storm passes, the rain stops", ok and game.grid.rain == 0.0)
	check("... it brought up to %d storm calls" % D.STORM_CALLS_MAX, made[0] >= 2 and made[0] <= D.STORM_CALLS_MAX,
		"%d: %s" % [made[0], made[1]])
	check("... never more than %d open at once" % D.STORM_MAX_OPEN, most[0] <= D.STORM_MAX_OPEN, "most %d" % most[0])
	_rain_view_tests()
	_paused_flash_tests()
	game.career.nodes = nodes0


## The rain (rain_fx.gd) fills the view at every zoom, turn and window shape, and its squares keep their
## place in the town: the camera moves over them, also while the game is paused.
func _rain_view_tests() -> void:
	print("  --- the rain in the view")
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	root.add_child(cam)
	var fx := RainFx.new()
	root.add_child(fx)
	var gaps: Array[String] = []
	for size in [12.0, 30.0, 80.0, 140.0]:
		for turn in [45.0, 100.0, 225.0]:
			for aspect in [0.6, 1.78, 2.4]:
				cam.size = size
				cam.rotation = Vector3(deg_to_rad(game.CAM_PITCH), deg_to_rad(turn), 0)
				var mid := Vector3(41.0, 0, 63.0)
				fx.follow(cam, mid + Vector3(30, 0, 5), aspect, 1.0, 0.0, 0.0, false)
				fx.follow(cam, mid, aspect, 1.0, 0.0, 0.0, false)
				if not _rain_fills(fx, cam, mid, aspect):
					gaps.append("size %d, turn %d, aspect %.2f" % [size, turn, aspect])
	check("rain fills the whole view, from the ground up to where it starts", gaps.is_empty(), "; ".join(gaps))
	cam.size = 30.0
	fx.follow(cam, Vector3(40, 0, 60), 1.78, 1.0, 0.0, 0.0, false)
	var there := fx.tiles.duplicate()
	var falling := fx.amount
	fx.follow(cam, Vector3(52, 0, 60), 1.78, 1.0, 0.0, 0.0, false)
	check("... a pan keeps the squares still in view where they are", there.filter(func(q): return q in fx.tiles).size() > there.size() / 2)
	cam.size = 80.0
	fx.follow(cam, Vector3(52, 0, 60), 1.78, 1.0, 0.0, 0.0, false)
	check("... zoomed out, more squares and fewer drops in each", there.all(func(q): return q in fx.tiles) and fx.amount < falling)
	cam.size = 30.0
	fx.follow(cam, Vector3(40, 0, 60), 1.78, 1.0, 0.0, 0.0, false)
	check("... back at the first view, the same rain", fx.tiles == there and fx.amount == falling)
	fx.follow(cam, Vector3(40, 0, 60), 1.78, 0.0, 0.0, 0.0, false)
	check("... none once it is dry", not fx.visible)
	fx.free()
	cam.free()


## True if every drop that can show on screen belongs to a square laid out now: points across the screen,
## each on the ground, half way up and where the drops start.
func _rain_fills(fx: RainFx, cam: Camera3D, mid: Vector3, aspect: float) -> bool:
	var tilt := absf(cam.rotation.x)
	var right := cam.basis.x
	var ahead := Vector3(-cam.basis.z.x, 0, -cam.basis.z.z).normalized()
	for u in range(-4, 5):
		for v in range(-4, 5):
			for h in [0.0, RainFx.TOP * 0.5, RainFx.TOP]:
				var at: Vector3 = mid + right * (u / 8.0 * cam.size * aspect) + ahead * (v / 8.0 * cam.size / sin(tilt) - h / tan(tilt))
				var foot: Vector2 = Vector2(at.x, at.z) + RainFx.WIND * h
				if not Vector2i((foot / RainFx.TILE).floor()) in fx.tiles:
					return false
	return true


## Lightning that has struck when the game is paused fades away in real time; the storm itself waits.
func _paused_flash_tests() -> void:
	print("  --- paused in a lightning flash")
	_quiet_start()
	game.incident_dir.storm()
	var s: Node3D = game.storm
	s._fx = true
	s._bolt_mat = StandardMaterial3D.new()
	s.skip_ramp()
	s.strike(Vector3(20, 3, 20))
	var t0: float = s.t
	s._process(0.0)
	var lit: float = s._flash
	game.paused = true
	for k in 12:
		OS.delay_msec(100)
		s._process(0.0)
	check("a flash ends while the game is paused", lit > 0.9 and s._flash == 0.0 and game.daylight.flash == 0.0, "%.2f -> %.2f" % [lit, s._flash])
	check("... so do its bolt and its thunder", s._bolts.is_empty() and s._thunder.is_empty())
	check("... the storm does not go on", s.t == t0 and s.rain == 1.0)
	game.paused = false
	s._fx = false


# ------------------------------------------------------------------ flooding

## A flood of kind k (FloodScript.Kind) started now; null if it found no place.
func _new_flood(k: int) -> Node3D:
	var n: int = game.floods.size()
	if not game.incident_dir._start_flood(k):
		return null
	return game.floods.back() if game.floods.size() > n else null


func _flood_tests() -> void:
	game.station_mgr.reset_station()
	var nodes0: Array = game.career.nodes.duplicate()
	print("  --- only with Incidents node 9")
	game.career.nodes.erase("flood")
	game.start_mission(1, 5)
	check("the shift schedule has no flood without node 9", not game.schedule.any(func(ev): return ev.kind == "flood")
		and D.SCHEDULE.any(func(ev): return ev.kind == "flood"))
	game.career.nodes.append("flood")
	game.start_mission(1, 5)
	check("... and one with it", game.schedule.any(func(ev): return ev.kind == "flood"))
	var ev_seen := [false]
	for i in 80:
		game.endless_wave = i
		game.schedule.clear()
		game.endless = true
		game.incident_dir.extend_endless()
		ev_seen[0] = ev_seen[0] or game.schedule.any(func(ev): return ev.kind == "flood")
	game.endless = false
	check("... endless shifts bring floods too", ev_seen[0])

	print("  --- a burst pipe")
	_quiet_start()
	var g: FireGrid = game.grid
	var f := _new_flood(FloodScript.Kind.PIPE)
	check("water pours out of a house", f != null and game.floods.size() == 1 and f.b >= 0)
	if f == null:
		game.career.nodes = nodes0
		return
	check("... three tasks: shut off, two pumps", f.tasks.tasks.map(func(tk): return tk.id) == ["shut", "pump_a", "pump_b"])
	check("... the pumps are engine work, the stopcock anyone's", f.tasks.tasks.all(func(tk): return tk.engine_only == tk.id.begins_with("pump")))
	check("... the stopcock stands at the kerb", f.valve != null and g.bld[g.idx(f.tasks.get_task("shut").cell)] < 0
		and not g.is_street(f.tasks.get_task("shut").cell))
	check("... the water starts at the door, beside the house", f.order[0] == f.source and g.building_tiles[f.b].any(
		func(c): return absi(c.x - f.source.x) + absi(c.y - f.source.y) == 1))
	check("... it is an incident", game.incident_dir.incidents() >= 1 and game.incident_near(f.source))
	var jobs: Array = game.hud.job_bar._find_jobs() if game.hud and game.hud.get("job_bar") else []
	check("... the job bar shows it with the flood sign", jobs.is_empty() or jobs.any(func(j): return j.icon == "t_flood"),
		"%d jobs" % jobs.size())
	var v0: float = f.vol
	game.step(10.0)
	check("the water rises", f.vol > v0 + 0.5, "%.2f -> %.2f" % [v0, f.vol])
	run_until(func(): return f.vol >= f.cap, f.cap / D.FLOOD_INFLOW + 5.0)
	check("... up to its most and no further", is_equal_approx(f.vol, f.cap) and f.order.size() == D.FLOOD_MAX_TILES)
	var roads: Array = f.order.filter(func(c): return g.is_street(c) and f.depth_at(f.order.find(c)) >= D.FLOOD_CLOSE_DEPTH)
	check("... deep road tiles are closed to traffic", roads.all(func(c): return g.flood_set.has(c)), "%d roads" % roads.size())
	check("... but not to the station's vehicles", roads.all(func(c): return not g.blocked_set.has(c)))
	check("no victory while the street is flooded", game.is_playing())

	print("  --- a carrier shuts it off, only an engine pumps")
	var van: Node3D = game.station_mgr.spawn_vehicle("carrier")
	var tap: Vector2 = _tap_at(f.source)
	for c in f.order:  # a wet tile no roof hides on screen
		if game.view.pick_cell(_tap_at(c)) == c:
			tap = _tap_at(c)
			break
	check("a tap on the water finds the call", game.view.flood_under(tap) == f)
	var seen: Array = g.building_tiles[f.b].filter(func(c): return game.view.pick_cell(_tap_at(c)) == c)
	check("... so does a tap on the flooded house (on any tile no other roof hides)",
		seen.all(func(c): return game.view.flood_under(_tap_at(c)) == f), "%d tiles seen" % seen.size())
	check("a carrier sent to it takes its crew to the stopcock", game.view.send_to_flood(van, tap)
		and van.dropped != null and van.dropped.ride_dest == f.tasks.get_task("shut").cell)
	var crew: Node3D = van.dropped
	var pumped_by_rescue := [false]
	var shown := [false, false, false]  # work figures seen, the crew's model hidden meanwhile, worker facing the nut
	var ok := run_until(func():
		for id in ["pump_a", "pump_b"]:
			if f.tasks.get_task(id).by == crew:
				pumped_by_rescue[0] = true
		var sh = f.tasks.get_task("shut")
		if sh.working() and sh.figures.size() == 3:
			shown[0] = true
			shown[1] = not crew.model.visible
			var w: Node3D = sh.figures[0]
			var to: Vector3 = sh.work_at - w.global_position
			shown[2] = (-w.global_basis.z).dot(Vector3(to.x, 0.0, to.z).normalized()) > 0.95
		return f.shut, 200.0)
	check("the carrier's crew shuts the water off", ok and f.tasks.is_done("shut"))
	check("... a crew member turns the valve with a wrench, facing it", shown[0] and shown[2])
	check("... the crew's own model hides meanwhile and shows again after", shown[1] and crew.model.visible
		and f.tasks.get_task("shut").figures.is_empty())
	check("... it never takes a pump", not pumped_by_rescue[0])
	var v1: float = f.vol
	game.step(10.0)
	check("shut off, the water stays without pumps", is_equal_approx(f.vol, v1))
	var eng: Node3D = game.station_mgr.bay_vehicle(0)
	check("no vehicle parks where a pump goes", ["pump_a", "pump_b"].all(func(id):
		var at: Vector2i = f.tasks.get_task(id).cell
		return not game.park_clear(at, eng) and game.park_spot(at, eng._park_ok, eng) != at))
	check("an engine sent to it parks near the water", game.view.send_to_flood(eng, tap) and eng.goal.x >= 0
		and f.dist_to_water(eng.goal) <= D.FLOOD_PARK_MAX, "goal %s" % [eng.goal])
	ok = run_until(func(): return f.pumps_running() == D.FLOOD_PUMPS, 300.0)
	check("its hand-line crew sets up both pumps", ok, "%d running" % f.pumps_running())
	check("... the pumps stand in the water", f.pumps.values().all(func(p): return p.model.visible))
	var money0: float = game.money
	ok = run_until(func(): return f.st != f.St.FLOODING, f.cap / (D.FLOOD_PUMP_RATE * D.FLOOD_PUMPS) + 10.0)
	check("the pumps take the water away", ok and f.st == f.St.CLEARED and f.vol == 0.0, "vol %.2f" % f.vol)
	check("... that pays", game.money >= money0 + D.MONEY_FLOOD_MIN - 0.01, "+%.0f" % (game.money - money0))
	check("... the road is open again", roads.all(func(c): return not g.flood_set.has(c)))
	ok = run_until(func(): return not game.floods.has(f), D.FLOOD_CLEAR_DELAY + 3.0)
	check("a moment later the pumps are packed up and the call is over", ok)

	print("  --- a broken hydrant: pumps only hold it while it runs")
	_quiet_start()
	g = game.grid
	f = _new_flood(FloodScript.Kind.HYDRANT)
	check("a hydrant floods the street", f != null and f.hydrant != null)
	if f == null:
		game.career.nodes = nodes0
		return
	check("... it feeds no supply line while broken", f.hydrant.broken and f.hydrant.max_outlets() == 0
		and game.find_supply(f.source).get("src") != f.hydrant)
	check("... it is shut at the hydrant", f.tasks.get_task("shut").cell == f.hydrant.cell)
	game.step(20.0)
	for id in ["pump_a", "pump_b"]:
		var tk = f.tasks.get_task(id)
		tk.done = true
	var v2: float = f.vol
	game.step(15.0)
	var loops: Array = game.audio.active_loops()
	check("the gushing water and both pumps are heard", loops.count("gush") == 1 and loops.count("flood_pump") == 2, str(loops))
	check("pumps running, water still pouring in: it holds", f.vol >= v2 - 0.001 and f.vol > 0.0, "%.2f -> %.2f" % [v2, f.vol])
	f.tasks.get_task("shut").done = true
	f._task_done(f.tasks.get_task("shut"))
	check("shut off: the hydrant works again", not f.hydrant.broken and f.hydrant.max_outlets() > 0)
	var v3: float = f.vol
	game.step(5.0)
	check("... the water no longer gushes", not "gush" in game.audio.active_loops())
	check("... and now the water goes down", f.vol < v3 - 0.3, "%.2f -> %.2f" % [v3, f.vol])

	print("  --- storm floods")
	for k in [FloodScript.Kind.DIP, FloodScript.Kind.CELLAR]:
		_quiet_start()
		g = game.grid
		g.rain = 1.0
		f = _new_flood(k)
		var nm: String = FloodScript.KIND_NAMES[k]
		check("%s: it starts" % nm, f != null)
		if f == null:
			continue
		check("... nothing to shut off, two pumps", f.tasks.tasks.map(func(tk): return tk.id) == ["pump_a", "pump_b"])
		var v4: float = f.vol
		game.step(10.0)
		check("... the rain feeds it", f.vol > v4)
		f.tasks.get_task("pump_a").done = true
		var v5: float = f.vol
		game.step(10.0)
		check("... one pump beats the rain", f.vol < v5, "%.2f -> %.2f" % [v5, f.vol])
	print("  --- a storm call")
	_quiet_start()
	game.grid.rain = 1.0
	var n0: int = game.floods.size()
	check("the storm can flood a street or a cellar", game.incident_dir.storm_flood() and game.floods.size() == n0 + 1
		and game.floods.back().storm_fed())
	game.career.nodes = nodes0


## Vehicles sent to a flood pump at once: no supply line first, no trip to fill the tank (FIREGAME-220).
func _flood_supply_tests() -> void:
	var nodes0: Array = game.career.nodes.duplicate()
	game.station_mgr.reset_station()
	game.career.nodes.append("flood")
	var types: Array = D.VEHICLE_INFO.keys().filter(func(id): return "pump" in D.vehicle_jobs(id))
	check("five vehicle types can pump, the horse carriage among them", types.size() == 5 and "engine_horse" in types, str(types))
	for id: String in types:
		print("  --- %s at a flood" % id)
		var f := _flood_with_supply(FloodScript.Kind.PIPE)
		var u: Node3D = game.station_mgr.spawn_vehicle(id)
		var fetched := [false]
		check("sent to the flood", _send_to_flood(u, f))
		var ok := run_until(func():
			if u.path.is_empty() and not u.at_home:
				u.tank = 0.0  # an empty tank is no reason to fill up either
			fetched[0] = fetched[0] or _fetches_water(u)
			return f.pumps_running() == D.FLOOD_PUMPS, 200.0)
		check("... its crew sets up both pumps", ok, "%d running" % f.pumps_running())
		check("... with no supply line and no trip for water", not fetched[0] and u.supply == null)
		check("... its texts don't ask for a hydrant", not u.display_name().contains(tr("unit.engine.no_tank_no_supply") % game.hose_reach(u))
			and not u.label.text.contains(tr("label.engine.no_tank")) and u.attack.crew_status()[1] != "status.no_water", u.display_name())
		if f.open():
			run_until(func():
				fetched[0] = fetched[0] or _fetches_water(u)
				return not f.open(), 100.0)
		check("... nor later, until the water is gone", not f.open() and not fetched[0])
		print("  --- %s on to a fire" % id)
		var fire := _burning_house(u.cell, 12, 40)
		check("sent on to a fire it lays its supply line", fire.x >= 0 and u.order_move(fire)
			and run_until(func(): return u.wet, 200.0), "fire %s, run %d" % [fire, u.run])

	for id: String in ["engine", "engine_horse"]:
		print("  --- %s: a line laid already" % id)
		var f := _flood_with_supply(FloodScript.Kind.HYDRANT)
		var u: Node3D = game.station_mgr.spawn_vehicle(id)
		var fire := _burning_house(f.source, 14, 60)
		check("it hooks up at a fire", fire.x >= 0 and u.order_move(fire) and run_until(func(): return u.wet, 200.0))
		_put_out()
		var fetched := [false]
		check("sent to a broken hydrant, it packs the line up first", _send_to_flood(u, f) and u.run == u.Run.PACKING)
		var ok := run_until(func():
			fetched[0] = fetched[0] or _fetches_water(u)
			return f.pumps_running() == D.FLOOD_PUMPS, 300.0)
		check("... and then pumps without a new one", ok and not fetched[0] and u.supply == null, "%d running" % f.pumps_running())
		ok = run_until(func():
			fetched[0] = fetched[0] or _fetches_water(u)
			return not f.open(), 100.0)
		check("... nor from the hydrant once that is shut", ok and not fetched[0])

		print("  --- %s: a fire near the flood" % id)
		f = _flood_with_supply(FloodScript.Kind.PIPE, true)
		u = game.station_mgr.spawn_vehicle(id)
		fire = _burning_house(f.park_spot(1), 5, 7)
		var early := [false]
		check("sent to the flood", fire.x >= 0 and _send_to_flood(u, f))
		ok = run_until(func():
			_keep_burning(fire)
			if f.pumps_running() < D.FLOOD_PUMPS:
				early[0] = early[0] or _fetches_water(u)
			return f.pumps_running() == D.FLOOD_PUMPS, 200.0)
		check("... it pumps first", ok and not early[0], "%d running" % f.pumps_running())
		check("... and then lays its supply line for the fire", run_until(func():
			_keep_burning(fire)
			return u.wet, 200.0), "run %d" % u.run)
	game.career.nodes = nodes0


## A quiet shift with one flood of kind k whose best parking place has a water source in hose reach (with
## `house`, also a house 5 to 7 tiles from that place that a fire could be in).
func _flood_with_supply(k: int, house := false) -> Node3D:
	for s in range(5, 45):
		_quiet_start(s)
		var f := _new_flood(k)
		if f == null:
			continue
		var spot: Vector2i = f.park_spot(1)
		if spot.x >= 0 and not game.find_supply(spot, null, true).is_empty() \
				and (not house or _house_tile(spot, 5, 7).x >= 0):
			return f
	return null


func _send_to_flood(u: Node3D, f: Node3D) -> bool:
	game.focus_camera(f.centre())
	for c in f.order:
		if f.covers(game.view.pick_cell(_tap_at(c))):  # (a roof may hide the water: the flooded house's own counts)
			return game.view.send_to_flood(u, _tap_at(c)) and not u.at_home
	return false


## Vehicle u lays a supply line or is off to fill its tank.
func _fetches_water(u: Node3D) -> bool:
	return u.run in [u.Run.TO_SOURCE, u.Run.LAYING, u.Run.TO_REFILL, u.Run.FILLING, u.Run.CREW_LAYING]


## A tile of a low house `lo` to `hi` tiles (Chebyshev) from c, the nearest one; (-1, -1) if there is none.
func _house_tile(c: Vector2i, lo: int, hi: int) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d := hi + 1
	for tiles in game.grid.building_tiles:
		var d := 1 << 20
		for t: Vector2i in tiles:
			d = mini(d, maxi(absi(t.x - c.x), absi(t.y - c.y)))
		if d < lo or d >= best_d:
			continue
		for t: Vector2i in tiles:
			if maxi(absi(t.x - c.x), absi(t.y - c.y)) == d:
				best = t
		best_d = d
	return best


## Set the tile _house_tile finds on fire; the tile.
func _burning_house(c: Vector2i, lo: int, hi: int) -> Vector2i:
	var t := _house_tile(c, lo, hi)
	if t.x >= 0:
		game.grid.ignite(t, D.Fire.NORMAL, 0.8, false, true, true)
	return t


## Only tile t burns, whatever is sprayed on it.
func _keep_burning(t: Vector2i) -> void:
	_put_out()
	game.grid.ignite(t, D.Fire.NORMAL, 0.8, false, true, true)


func _put_out() -> void:
	for i in game.grid.intensity.size():
		game.grid.intensity[i] = 0.0


# ------------------------------------------------------------------ who can help where

## Tap world point p with unit u selected, like the player; the signal's answer ({} for none).
func _tap_with(u: Node3D, p: Vector3) -> Dictionary:
	game.focus_camera(p)
	game._set_selected(u)
	game.view.right_click(game.camera.unproject_position(p))
	return game.hud.help_signal.answer


## "carrier+rescue, ladder+mode_rescue": who answer a says can help ("" when the unit helps).
func _who(a: Dictionary) -> String:
	return ", ".join(a.get("helpers", []).map(func(h): return h.type + ("+" + h.badge if h.badge != "" else "")))


## The middle of tile c at roof height, where a tap on a building lands on it.
func _top_of(c: Vector2i) -> Vector3:
	return game.cell_to_world(c) + Vector3(0.0, game._tile_top(game.grid.idx(c)), 0.0)


## A carrier crew sent to someone starts the rescue by itself, however the order came about (FIREGAME-204).
func _start_rescue_tests() -> void:
	print("  --- the crew starts the rescue")
	var g: FireGrid
	var van: Node3D
	var v: Node3D
	var houses: Array = [4, 14, 24]
	var hit := 0
	for b: int in houses:
		_quiet_start()
		g = game.grid
		van = game.station_mgr.bay_vehicle(1)
		v = game.spawn_victim(VictimScript.Kind.TRAPPED, g.building_tiles[b][0])
		_tap_with(van, v.badge.global_position)
		hit += int(van.dropped.target_victim == v)
	check("a tap on the badge over a roof goes for the person it marks", hit == houses.size(), "%d of %d" % [hit, houses.size()])
	check("... and the crew brings them out", _lifts(van, v))

	_quiet_start()
	g = game.grid
	van = game.station_mgr.bay_vehicle(1)
	var tiles: Array = g.building_tiles[houses[0]]
	v = game.spawn_victim(VictimScript.Kind.TRAPPED, tiles[0])
	_tap_with(van, _top_of(g.building_tiles[houses[1]][0]))
	run_until(func(): return van.st == van.St.UNLOADING, 90.0)
	_tap_with(van, _top_of(v.cell))
	check("sent to someone just as the doors open: the carrier takes the order", van.dropped.target_victim == v)
	check("... and the crew brings them out", _lifts(van, v))

	for aboard in [true, false]:
		_quiet_start()
		g = game.grid
		van = game.station_mgr.bay_vehicle(1)
		var first: Node3D = game.spawn_victim(VictimScript.Kind.TRAPPED, tiles[0])
		v = game.spawn_victim(VictimScript.Kind.TRAPPED, tiles[tiles.size() - 1])
		van.order_move(first.cell, first)
		if not aboard:
			run_until(func(): return van.st == van.St.PARKED, 90.0)
		game.on_victim_saved(first, false)
		check("their person is out before they get there (%s): on to the next one" % ("on the way" if aboard else "on foot"),
			_lifts(van, v))

	_quiet_start()
	g = game.grid
	van = game.station_mgr.bay_vehicle(1)
	van.order_move(tiles[0])
	run_until(func(): return van.st == van.St.PARKED, 90.0)
	game.step(2.0)
	v = game.spawn_victim(VictimScript.Kind.TRAPPED, tiles[0])
	check("someone gets trapped next to a crew standing by: it goes for them", _lifts(van, v))

	_quiet_start()
	g = game.grid
	van = game.station_mgr.bay_vehicle(1)
	var lad: Node3D = game.station_mgr.spawn_vehicle("ladder")
	v = game.spawn_victim(VictimScript.Kind.TRAPPED, tiles[0])
	v.set_high(D.LADDER_STOREYS, Vector3(0, 0, 1))
	_tap_with(van, v.badge.global_position)
	run_until(func(): return van.st == van.St.PARKED, 90.0)
	game.step(10.0)
	var shown: Array = van.dropped.crew_status()
	check("only the ladder truck reaches them: the crew shows it above them instead of just standing by",
		van.dropped.target_victim == null and shown[0] == "ladder" and shown[1] == "status.needs_ladder", str(shown))
	lad.order_move(v.cell, v)
	shown = van.dropped.crew_status()
	check("... until one is on its way", shown[0] != "ladder", str(shown))


## The carrier's crew has v on the stretcher in good time.
func _lifts(van: Node3D, v: Node3D) -> bool:
	return run_until(func(): return van.dropped.carrying == v, 150.0)


func _help_tests() -> void:
	game.station_mgr.reset_station()
	_open_all_marks()
	var mgr = game.station_mgr
	var sig: Control = game.hud.help_signal

	print("  --- cat, fallen tree, bin, grass")
	_quiet_start()
	var k := _new_cat()
	var eng: Node3D = mgr.bay_vehicle(0)
	var van: Node3D = mgr.bay_vehicle(1)
	var lad: Node3D = mgr.spawn_vehicle("ladder")
	var a := _tap_with(eng, k.trunk)
	check("an engine sent to a cat: the carrier in the station can help", _who(a) == "carrier+rescue" and a.sent.type == "engine"
		and not a.role and sig.showing(), str(a))
	check("... and it stays in its bay", eng.at_home)
	game.station_vehicles.append("ladder")
	check("... with a ladder truck in the station, that too", _who(_tap_with(eng, k.trunk)) == "carrier+rescue, ladder+mode_rescue")
	game.station_vehicles.erase("ladder")
	mgr.set_carrier_role(van, "attack")
	a = _tap_with(van, k.trunk)
	check("a carrier on attack changes its role for a cat by itself: no signal, and the engine's is gone",
		a.is_empty() and mgr.carrier_role(van) == "rescue", str(a))
	check("a ladder truck sent to a cat: no signal", _tap_with(lad, k.trunk).is_empty())
	_quiet_start()
	eng = mgr.bay_vehicle(0)
	van = mgr.bay_vehicle(1)
	lad = mgr.spawn_vehicle("ladder")
	var tree := _new_fallen()
	check("an engine sent to a fallen tree: the carrier", _who(_tap_with(eng, tree.centre())) == "carrier+rescue")
	check("a carrier or a ladder truck: no signal", _tap_with(van, tree.centre()).is_empty()
		and _tap_with(lad, tree.centre()).is_empty())
	_quiet_start()
	var bin := _new_bin()
	eng = mgr.bay_vehicle(0)
	van = mgr.bay_vehicle(1)
	check("a burning bin: engine and carrier both help", _tap_with(eng, bin.centre()).is_empty()
		and _tap_with(van, bin.centre()).is_empty())
	_quiet_start()
	var lawn := _new_grass()
	eng = mgr.bay_vehicle(0)
	van = mgr.bay_vehicle(1)
	check("a grass fire: engine and carrier both help", _tap_with(eng, lawn.centre()).is_empty()
		and _tap_with(van, lawn.centre()).is_empty())

	print("  --- a crash")
	_quiet_start()
	var g: FireGrid = game.grid
	game.incident_dir.accident(2, true)
	var w: Node3D = game.accidents[0]
	eng = mgr.bay_vehicle(0)
	van = mgr.bay_vehicle(1)
	var horse: Node3D = mgr.spawn_vehicle("engine_horse")
	var car_at: Vector3 = game.cell_to_world(w.tiles[0]) + Vector3(0, 0.6, 0)
	check("people trapped and fuel leaking: engine and carrier both help", _tap_with(eng, car_at).is_empty()
		and _tap_with(van, car_at).is_empty())
	check("... the horse carriage too: it has foam", _tap_with(horse, car_at).is_empty())
	for c in w.spills:
		g.spill_set.erase(c)
	check("fuel covered, people still trapped: an engine can't help", _who(_tap_with(eng, car_at)) == "carrier+rescue")
	a = _tap_with(horse, car_at)
	check("... nor the horse carriage", _who(a) == "carrier+rescue" and a.sent.type == "engine_horse", str(a))
	mgr.set_carrier_role(van, "attack")
	a = _tap_with(van, car_at)
	check("... a carrier on attack needs the rescue role", a.role and _who(a) == "carrier+rescue" and a.sent.badge == "attack", str(a))
	for v in w.victims:
		v.st = v.St.SAVED
	check("nothing left to do but tow: no signal", _tap_with(eng, car_at).is_empty())

	print("  --- a house")
	_quiet_start()
	g = game.grid
	eng = mgr.bay_vehicle(0)
	van = mgr.bay_vehicle(1)
	lad = mgr.spawn_vehicle("ladder")
	horse = mgr.spawn_vehicle("engine_horse")
	var tiles: Array = g.building_tiles[_building_with(g, D.Fire.NORMAL)]
	var fire: Vector2i = tiles[0]
	var home := _top_of(fire)
	check("a house where nothing is wrong: no signal", _tap_with(van, home).is_empty())
	g.ignite(fire, D.Fire.NORMAL, 0.5, true, true, true)
	check("a house on fire: engines help", _tap_with(eng, home).is_empty() and _tap_with(horse, home).is_empty())
	a = _tap_with(van, home)
	check("... a carrier on rescue needs the attack role", a.role and _who(a) == "carrier+attack" and a.sent.badge == "rescue", str(a))
	var foot: Node3D = van.dropped
	a = UnitHelp.check(game, foot, UnitHelp.site_at(game, game.view, game.camera.unproject_position(home)))
	check("... and so does its crew on foot", a.role and _who(a) == "carrier+attack", str(a))
	lad.ladder.mode = lad.ladder.Mode.RESCUE
	a = _tap_with(lad, home)
	check("... a ladder truck in rescue mode the attack mode", a.role and _who(a) == "ladder+mode_attack", str(a))
	sig._process(0.0)
	check("... shown right after the order", sig.showing())
	game._set_selected(null)
	sig._process(0.0)
	check("... gone once the truck is deselected", not sig.showing())
	_tap_with(lad, home)
	game._set_selected(eng)
	sig._process(0.0)
	check("... gone once another unit is selected", not sig.showing())
	_tap_with(lad, home)
	mgr.set_selected_role("attack")
	sig._process(0.0)
	check("... gone once the truck is in attack mode", lad.ladder.mode == lad.ladder.Mode.ATTACK and not sig.showing())
	lad.ladder.mode = lad.ladder.Mode.RESCUE
	_tap_with(van, home)
	mgr.set_selected_role("attack")
	sig._process(0.0)
	check("... gone once the carrier's crew is on attack", mgr.wanted_role(van) == "attack" and not sig.showing())
	mgr.set_selected_role("rescue")
	foot = van.dropped  # the change of kit made a new crew
	game._set_selected(foot)
	sig.answer_at(UnitHelp.check(game, foot, UnitHelp.site_at(game, game.view, game.camera.unproject_position(home))), home)
	game._set_selected(van)  # as when a selected crew gets back on board
	sig._process(0.0)
	check("... still there when the selection passes from a crew to its own vehicle", sig.showing())
	var inside: Node3D = game.spawn_victim(VictimScript.Kind.TRAPPED, tiles[tiles.size() - 1])
	check("... with someone trapped in it the carrier on rescue helps", _tap_with(van, home).is_empty())
	check("... and the ladder truck on rescue", _tap_with(lad, home).is_empty())
	g.ftype[g.idx(fire)] = D.Fire.OIL
	check("an oil fire: every engine has foam, the horse carriage too", _tap_with(eng, home).is_empty() and _tap_with(horse, home).is_empty())
	a = {"helpers": UnitHelp._helpers(game, UnitHelp.site_at(game, game.view, game.camera.unproject_position(home)))}
	check("... shown as helpers: people first, then foam", _who(a) == "carrier+rescue, engine+foam", str(a))
	g.intensity[g.idx(fire)] = 0.0
	check("fire out, someone inside: an engine can't help", _who(_tap_with(eng, home)) == "carrier+rescue")

	print("  --- someone too high up")
	inside.set_high(D.LADDER_STOREYS, Vector3(0, 0, 1))
	check("a carrier can't reach them: the ladder truck", _who(_tap_with(van, home)) == "ladder+mode_rescue")
	run_until(func(): return van.st == van.St.PARKED and foot.riding == null, 90.0)
	game.step(20.0)
	check("... its crew gets out and leaves them where they are", foot.riding == null and foot.target_victim == null
		and inside.st == inside.St.ALIVE, "st %d" % inside.st)
	check("... the ladder truck helps", _tap_with(lad, home).is_empty())
	var low: Node3D = game.spawn_victim(VictimScript.Kind.TRAPPED, tiles[1])
	check("... with someone else on the ground floor the crew goes for them", _tap_with(foot, _top_of(inside.cell)).is_empty()
		and foot.target_victim == low)

	_start_rescue_tests()

	print("  --- gas and floods")
	_quiet_start()
	var gas := _new_gas()
	eng = mgr.bay_vehicle(0)
	van = mgr.bay_vehicle(1)
	lad = mgr.spawn_vehicle("ladder")
	var gas_at := _top_of(gas.house[0])
	check("a gas leak: engine and carrier help", _tap_with(eng, gas_at).is_empty() and _tap_with(van, gas_at).is_empty())
	check("... a ladder truck can't", _who(_tap_with(lad, gas_at)) == "carrier+rescue, engine")
	for kind in [FloodScript.Kind.HYDRANT, FloodScript.Kind.DIP]:
		var wet := Vector3.INF  # a tile of it that no roof hides on screen
		for sd in range(5, 11):  # (a flood may lie behind the roofs altogether: then another one)
			_quiet_start(sd)
			game.grid.rain = 1.0 if kind == FloodScript.Kind.DIP else 0.0
			var f := _new_flood(kind)
			eng = mgr.bay_vehicle(0)
			van = mgr.bay_vehicle(1)
			lad = mgr.spawn_vehicle("ladder")
			for c in f.order.filter(f.covers):
				game.focus_camera(game.cell_to_world(c))
				if wet == Vector3.INF and game.view.pick_cell(_tap_at(c)) == c:
					wet = game.cell_to_world(c)
			if wet != Vector3.INF:
				break
		check("%s: some of the water is in view" % FloodScript.KIND_NAMES[kind], wet != Vector3.INF)
		if wet == Vector3.INF:
			continue
		check("... an engine helps", _tap_with(eng, wet).is_empty())
		a = _tap_with(van, wet)
		if kind == FloodScript.Kind.HYDRANT:
			check("... a carrier can shut the water off", a.is_empty(), str(a))
			check("... a ladder truck can't help", _who(_tap_with(lad, wet)) == "engine, carrier+rescue")
		else:
			check("... only pumps help: not a carrier", _who(a) == "engine" and van.at_home, str(a))

	print("  --- the card")
	sig._process(0.0)
	check("it shows until its time is up", sig.showing())
	mgr.set_selected_role("attack")
	sig._process(0.0)
	check("... also after a change of role that doesn't help", mgr.wanted_role(van) == "attack" and sig.showing())
	sig._since = Time.get_ticks_msec() - HelpSignal.SHOW_MS
	sig._process(0.0)
	check("... and goes after its time", not sig.showing())
	check("no signal for an ordinary drive", _tap_with(eng, game.cell_to_world(Vector2i(30, 21))).is_empty())
	game._set_selected(van)
	sig.answer_at(a, Vector3.ZERO)
	await game.get_tree().process_frame
	await game.get_tree().process_frame  # drawn, and no redraw left waiting
	var shown: bool = sig.showing()
	var draws := [0]
	var count := func(): draws[0] += 1
	sig.draw.connect(count)
	_tap_with(eng, game.cell_to_world(Vector2i(30, 21)))
	await game.get_tree().process_frame
	await game.get_tree().process_frame
	sig.draw.disconnect(count)
	check("an order that helps wipes the card off the screen", shown and not sig.showing() and draws[0] > 0, "%d draws" % draws[0])
	var ends := {
		"won": func(): game._end_mission(true, "test"),
		"lost": func(): game._end_mission(false, "test"),
		"left for the menu": func(): game.hud.show_menu(),
		"started over": func(): _quiet_start(),
	}
	for how: String in ends:
		_quiet_start()
		var put_up := not _tap_with(mgr.bay_vehicle(0), _new_cat().trunk).is_empty()
		await game.get_tree().process_frame
		await game.get_tree().process_frame
		put_up = put_up and sig.showing() and sig.visible
		draws[0] = 0
		sig.draw.connect(count)
		ends[how].call()
		await game.get_tree().process_frame
		await game.get_tree().process_frame
		check("shift %s: the card is off the screen" % how, put_up and not sig.showing()
			and (draws[0] > 0 or not sig.visible), "%d draws" % draws[0])
		sig.draw.disconnect(count)
		_quiet_start()
		await game.get_tree().process_frame
		await game.get_tree().process_frame
		check("... and not back in the next shift", not sig.showing())
	var bounds := Rect2(0, 0, 1600, 900)
	var box := Vector2(330, 104)
	var none: Array[Rect2] = []
	var r := HelpSignal.place(Vector2(800, 500), box, bounds, none)
	check("the card stands over the incident", r.end.y < 500.0 and absf(r.get_center().x - 800.0) < 1.0)
	var panels: Array[Rect2] = [Rect2(0, 0, 1600, 80), Rect2(500, 200, 500, 280)]
	r = HelpSignal.place(Vector2(800, 500), box, bounds, panels)
	check("... clear of panels", not panels.any(func(p): return p.intersects(r)) and bounds.encloses(r), str(r))
	r = HelpSignal.place(Vector2(-300, 2000), box, bounds, panels)
	check("... and inside the window for one out of view", bounds.encloses(r), str(r))
	_quiet_start()


# ------------------------------------------------------------------ incident badges

## The badges site_markers.gd shows now, by site key, brought up to date first.
func _marks() -> Dictionary:
	game.site_markers.refresh()
	return game.site_markers.badges


## Marks whose key starts with `kind`.
func _marks_of(kind: String) -> int:
	return _marks().keys().filter(func(k): return str(k).begins_with(kind)).size()


## The building with the most tiles the camera cannot see for what stands in front (`hidden`), or sees: those tiles.
func _tiles_seen(hidden: bool) -> Array:
	var best: Array = []
	for tiles in game.grid.building_tiles:
		var t: Array = tiles.filter(func(c): return game.site_markers._hidden([c]) == hidden)
		if t.size() > best.size():
			best = t
	return best


## No two badges on the map (victims' and calls' own included) cover each other on screen.
func _marks_apart() -> bool:
	var m = game.site_markers
	var right: Vector3 = game.camera.global_transform.basis.x
	var up: Vector3 = game.camera.global_transform.basis.y
	var mine: Array = m._goal.values()
	for i in mine.size():
		for p in m._taken() + mine.slice(i + 1):
			var d: Vector3 = p - mine[i]
			if absf(right.dot(d)) < m.CLEAR_ACROSS - 0.01 and absf(up.dot(d)) < m.CLEAR_ABOVE - 0.01:
				return false
	return true


## Move the view until world point `pos` lies at screen point `to`.
func _view_at(pos: Vector3, to: Vector2) -> void:
	game.focus_camera(pos)
	game.view.pan_screen(to - game.camera.unproject_position(pos))


## A site of this kind, new on a quiet map: its middle and its own badge (null: site_markers.gd marks it).
## [] if it found no place.
func _site_of(kind: String) -> Array:
	var dir = game.incident_dir
	var f: Node3D = null
	match kind:
		"crash", "spilt fuel":
			if dir.accident(0 if kind == "spilt fuel" else 1, false):
				return [game.accidents.back().centre(), null]
		"car fire":
			game.step(0.5)  # the lots fill up
			if dir.car_fire():
				return [game.car_fires.back().centre(), null]
		"bin":
			f = _new_bin()
			return [f.centre(), null] if f else []
		"grass":
			f = _new_grass()
			return [f.centre(), null] if f else []
		"cat":
			f = _new_cat()
		"fallen tree":
			f = _new_fallen()
		"gas leak":
			f = _new_gas()
		"flood":
			f = _new_flood(FloodScript.Kind.HYDRANT)
		_:
			var c: Vector2i = _tiles_seen(true)[0]
			if kind.begins_with("person"):
				var v: Node3D = game.spawn_victim(VictimScript.Kind.TRAPPED, c)
				if kind == "person at a high window":
					v.set_high(D.LADDER_STOREYS, Vector3.RIGHT)
				return [v.position, v.badge]
			game.grid.ignite(c, D.Fire.NORMAL, 0.5, true, true, true)
			if kind == "electrical fire":
				game.grid.ftype[game.grid.idx(c)] = D.Fire.ELECTRIC
			return [game.cell_to_world(c), null]
	return [f.centre(), f.badge] if f else []


## The same behind a building: other towns and headings are tried until one hides it.
func _hidden_site(kind: String) -> Array:
	for sd in range(5, 25):
		_quiet_start(sd)
		game.hud.show_game()
		for v in game.victims:  # the first alarm's people
			v.st = VictimScript.St.SAVED
			v._update_label()
		for k in 12:  # a view with roofs behind others
			if not _tiles_seen(true).is_empty():
				break
			game.view.turn_camera(1.0)
		var s := _site_of(kind)
		if s.is_empty():
			continue
		if kind in ["building", "electrical fire", "person", "person at a high window"]:
			return s
		for k in 12:
			if kind == "grass":
				if game.site_markers._hidden(game.grass_fires.back().burning_tiles()):
					return s
			elif game.site_markers.behind_building(Vector3(s[0].x, 0.6, s[0].z)):
				return s
			game.view.turn_camera(1.0)
	return []


## Every kind of incident has a badge on the map while a building hides it, an arrow while that badge is
## off the screen, and an arrow while the site is out of view.
func _hidden_marker_tests() -> void:
	print("  --- every kind of incident is found when it is hidden or out of view")
	var ind = game.hud.fire_indicators
	var mid: Vector2 = game.get_viewport().get_visible_rect().size * 0.5
	for kind in ["bin", "building", "electrical fire", "grass", "car fire", "crash", "spilt fuel", "cat", "fallen tree",
			"gas leak", "flood", "person", "person at a high window"]:
		var s := _hidden_site(kind)
		if s.is_empty():
			check("%s: a place behind a building" % kind, false)
			continue
		var ground := Vector3(s[0].x, 0.0, s[0].z)
		var badge: Node3D = s[1]
		var marks := _marks()
		if badge == null and marks.size() == 1:
			badge = marks.values()[0]
		check("%s: one badge, drawn through buildings and with the names off" % kind, badge != null and badge.visible
			and marks.size() == (1 if s[1] == null else 0) and badge.no_depth_test and badge.layers & D.NAME_LAYER == 0,
			str(marks.keys()))
		if badge == null:
			continue
		# In the middle of the view and at the usual zoom the badge is in view: no arrow besides it.
		game.cam_zoom = game.CAM_SIZE
		game.view.apply_zoom()
		_view_at(ground, mid)
		ind._process(0.0)
		check("%s: no arrow beside the badge" % kind, ind.sites.is_empty(), "%d arrows" % ind.sites.size())
		# Close up and high in the view, the badge is over the top edge.
		game.cam_zoom = game.view.CAM_ZOOM_MIN
		game.view.apply_zoom()
		_view_at(ground, Vector2(mid.x, ind.INSET_TOP + 90.0))
		ind._process(0.0)
		var y: float = game.camera.unproject_position(badge.global_position).y
		check("%s: hidden with its badge off the screen, it gets an arrow" % kind, y < 0.0 and ind.sites.size() == 1,
			"badge at y %.0f, %d arrows" % [y, ind.sites.size()])
		_view_at(ground, Vector2(-600.0, mid.y))
		ind._process(0.0)
		check("%s: out of view it gets one arrow" % kind, ind.sites.size() == 1, "%d arrows" % ind.sites.size())
	game.cam_zoom = game.CAM_SIZE
	game.view.apply_zoom()


func _marker_tests() -> void:
	var nodes0: Array = game.career.nodes.duplicate()
	game.career.nodes = ["cat", "bin", "fallen", "grass", "gas", "electric", "car_fire", "fuel_leak", "flood", "storm"]
	game.station_mgr.reset_station()
	print("  --- every kind of incident is marked on the map")
	_quiet_start(5)
	var g: FireGrid = game.grid
	check("a quiet town wears no badges", _marks().is_empty())
	var dir = game.incident_dir
	dir.accident(1, true)
	var w: Node3D = game.accidents.back()
	check("a crash wears one badge", _marks_of("crash") == 1 and _marks().size() == 1)
	check("... clear of the trapped person's", _marks_apart())
	g.ignite(w.tiles[0], D.Fire.OIL, 0.5, true, true, true)
	check("... and no second one when the wreck burns", _marks().size() == 1, str(_marks().keys()))
	w.st = w.St.TOWING
	g.intensity[g.idx(w.tiles[0])] = 0.0
	check("... gone once it only waits for the tow truck", _marks().is_empty())
	var bin := _new_bin()
	check("a bin fire wears one badge", bin != null and _marks_of("bin") == 1)
	g.intensity[g.idx(bin.tile)] = 0.0
	check("... gone once it is out", _marks_of("bin") == 0)
	game.step(0.5)  # the lots fill up
	check("a car fire wears one badge", dir.car_fire() and _marks_of("car") == 1)
	g.intensity[g.idx(game.car_fires.back().tile)] = 0.0
	check("... gone once it is out", _marks_of("car") == 0)
	var n0 := _marks().size()
	var cat := _new_cat()
	var tree := _new_fallen()
	var gas := _new_gas()
	var flood := _new_flood(FloodScript.Kind.HYDRANT)
	for f in [cat, tree, gas, flood]:
		check("a cat, fallen tree, gas leak and flood show their own badge", f != null and f.badge.visible and f.badge.no_depth_test)
	check("... and get no second one", _marks().size() == n0)

	print("  --- a fire is marked only while it is hidden")
	_quiet_start(5)
	g = game.grid
	for k in 12:  # a view with a building that has two hidden tiles or more
		if _tiles_seen(true).size() >= 2:
			break
		game.view.turn_camera(1.0)
	var hid := _tiles_seen(true)
	var seen := _tiles_seen(false)
	check("the town has roofs hidden behind others, and roofs in view", hid.size() >= 2 and not seen.is_empty(), "%s" % [hid])
	var hid_key := "b%d" % g.bld[g.idx(hid[0])]
	for c in seen:
		g.ignite(c, D.Fire.NORMAL, 0.5, true, true, true)
	check("a fire in plain view wears no badge", _marks().is_empty(), str(_marks().keys()))
	for c in seen:
		g.intensity[g.idx(c)] = 0.0
	for ft in [D.Fire.NORMAL, D.Fire.OIL, D.Fire.ELECTRIC]:
		for c in hid:
			g.ignite(c, ft, 0.5, true, true, true)
			g.ftype[g.idx(c)] = ft
		check("a hidden %s fire wears one badge for all its tiles" % D.FIRE_NAMES[ft], _marks().size() == 1
			and _marks().values()[0].get_meta("icon") == game.site_markers.Icons.fire(ft), str(_marks().keys()))
	game.spawn_victim(VictimScript.Kind.TRAPPED, hid[0])
	_marks()
	check("... clear of the people waiting there", _marks_apart())
	game.tutorial.active = true
	check("... in the tutorial as well", _marks().size() == 1)
	game.tutorial.active = false
	game.demo = true
	check("... none in the menu city", _marks().is_empty())
	game.demo = false
	check("... back in the shift", _marks().size() == 1)
	var turned := false
	for k in 11:
		game.view.turn_camera(1.0)
		turned = turned or not _marks().has(hid_key)
	game.view.turn_camera(1.0)
	check("turning the camera until the flames show takes it away", turned and _marks().has(hid_key))
	for c in hid:
		g.intensity[g.idx(c)] = 0.0
	check("... and so does putting the fire out", _marks().is_empty())
	var lawn := _new_grass()
	var ok := lawn != null
	var shown := 0
	for k in 12:
		game.view.turn_camera(1.0)
		var should: bool = game.site_markers._hidden(lawn.burning_tiles())
		shown += int(should)
		ok = ok and _marks_of("grass") == int(should)
	check("a grass fire wears one just when it is hidden", ok, "hidden in %d of 12 views" % shown)

	_hidden_marker_tests()

	print("  --- the wrong agent sign")
	var u: Node3D = game.station_mgr.spawn_vehicle("engine")
	var size := func(): return u.world_icon.pixel_size * u.world_icon.texture.get_width()
	var foot := func(): return u.world_icon.position.y - size.call() * 0.5
	u.set_world_icon("attack", "water")
	var s0: float = size.call()
	var foot0: float = foot.call()
	u.set_world_icon("cross", "water")
	check("it is at least twice as large as the other status pictures", size.call() >= s0 * 2.0, "%.2f m, others %.2f m" % [size.call(), s0])
	check("... growing upward, off the text below", absf(foot.call() - foot0) < 0.01)
	u.set_world_icon("clock", "water")
	check("... and the next picture is the usual size again", absf(size.call() - s0) < 0.001)
	game.career.nodes = nodes0
