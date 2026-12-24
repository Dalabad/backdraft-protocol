extends "res://tests/test_base.gd"
## City life: vehicle motion, clock and pedestrians, traffic flow, parking lots, junctions, one-way city, road looks, street props.


## Clock, sidewalks and people out walking.
## Fire service vehicles swing out round cars at the kerb, bodies ease round corners,
## garage doors roll up for cars, and the station's door signals show green only when open.
func _vehicle_motion_tests() -> void:
	_wheel_and_lean_tests()
	var g: FireGrid = game.grid
	var tr = game.traffic
	# A car parked at a kerb, an engine driving past it in the same lane.
	var k: Dictionary = {}
	for kk in tr.kerbs:
		var ld: Vector2i = tr.lane_dir(kk.road)
		if g.is_street(kk.road - ld) and g.is_street(kk.road + ld) and not tr.car_on(kk.road) and not tr._parked_at(kk.road):
			k = kk
			break
	var lane: Vector2i = tr.lane_dir(k.road)
	var parked: Node3D = tr._new_car(k.road)
	parked.park_now(k.road, lane)
	var eng: Node3D = game.station_mgr.spawn_vehicle("engine")
	eng.cell = k.road - lane
	eng.position = game.cell_to_world(eng.cell)
	eng.path = [k.road, k.road + lane] as Array[Vector2i]
	eng._face(game.cell_to_world(k.road))
	eng.snap_model()
	for i in 20:
		eng._pass_kerb_cars(DT)
	eng._place_body(eng.pass_side, 0.0)
	var across: Vector3 = parked.global_transform.basis.x
	var gap: float = absf((eng.model.global_position - parked.model.global_position).dot(across)) \
		- UnitKitScript.half_width(eng.model) - UnitKitScript.half_width(parked.model)
	check("engine keeps 0.4 m clear of a parked car as it passes", gap >= D.PASS_CLEARANCE - 0.01, "gap %.2f m" % gap)
	eng.path.clear()
	eng.cell = k.road + lane * 3
	for i in 20:
		eng._pass_kerb_cars(DT)
	check("and swings back into line after", absf(eng.pass_side) < 0.01, "%.2f" % eng.pass_side)
	tr.cars.erase(parked)
	parked.free()
	# Turning: the node faces the new way at once, the body follows at D.VEHICLE_TURN_RATE.
	eng._face(eng.position + Vector3(1, 0, 0))
	eng.snap_model()
	eng._face(eng.position + Vector3(0, 0, 1))
	eng._steer_model(DT)
	var body_yaw: float = eng.model.global_rotation.y
	var lag := absf(wrapf(eng.rotation.y - body_yaw, -PI, PI))
	check("node turns at once, the body eases round", absf(_facing(eng).dot(Vector3(0, 0, 1))) > 0.99 and lag > 0.9, "lag %.2f" % lag)
	for i in 10:
		eng._steer_model(DT)
	check("body catches up with the heading", absf(eng.model.rotation.y) < 0.01, "%.2f" % eng.model.rotation.y)
	# Turning on the spot, the body spins about its own middle, not about the node near its
	# nose: the tail cuts inside the circle it would sweep about the node, the body
	# never jumps, and it ends up exactly where a body in line with the node sits.
	var len: float = D.vehicle_size(eng.size_id())[0]
	var tail_at := func() -> Vector3:
		return eng.model.global_transform * Vector3(0.0, 0.0, len - D.VEHICLE_NOSE)
	eng._face(eng.position + Vector3(1, 0, 0))  # 90 degrees round, the body still in line with the old way
	var tail_near := 99.0
	var jump := 0.0
	eng._place_body(0.0, 0.0)
	var last: Vector3 = eng.model.global_position
	for i in 100:
		eng._steer_model(0.02)
		eng._place_body(0.0, 0.0)
		tail_near = minf(tail_near, (tail_at.call() - eng.position).length())
		jump = maxf(jump, eng.model.global_position.distance_to(last))
		last = eng.model.global_position
	var mid: Vector3 = eng.model.global_transform * Vector3(0.0, 0.0, len * 0.5 - D.VEHICLE_NOSE)
	var mid_want: Vector3 = eng.position + Vector3(-sin(eng.rotation.y), 0.0, -cos(eng.rotation.y)) * -(len * 0.5 - D.VEHICLE_NOSE)
	check("turning on the spot, the tail comes in closer than it would turning about the node", tail_near < len - D.VEHICLE_NOSE - 0.3,
		"tail down to %.2f u from the node (about the node: %.2f)" % [tail_near, len - D.VEHICLE_NOSE])
	check("the body does not jump while it spins", jump < 0.3, "%.2f u in one step" % jump)
	check("and ends with its middle in line behind the node", mid.distance_to(mid_want) < 0.02 and absf(eng.model.rotation.y) < 0.01,
		"%.3f u off" % mid.distance_to(mid_want))
	# Driving round a corner the body pivots about its rear axle, which keeps to the way the
	# node drove (the tail never swings out across the next lane); an axle's length past
	# the corner the body is in line with the new heading.
	var axle: float = D.rear_axle(eng.size_id())
	var corner: Vector3 = eng.position
	eng.position = corner - Vector3(4.0, 0, 0)
	eng._face(corner)
	eng.snap_model()
	var off_path := 0.0
	var pts: Array[Vector3] = []
	for i in 80:
		pts.append(corner - Vector3(4.0 - i * 0.05, 0, 0))
	for i in int(axle * 2.0 / 0.05) + 1:
		pts.append(corner + Vector3(0, 0, i * 0.05))
	for i in range(1, pts.size()):
		var ahead: Vector3 = pts[mini(i + 1, pts.size() - 1)]
		eng.position = pts[i]
		if ahead != pts[i]:
			eng._face(ahead)
		eng._steer_model(DT)
		var rear := Vector2(eng.position.x, eng.position.z) + Vector2(sin(eng.model_yaw), cos(eng.model_yaw)) * axle
		var on_in := Vector2(minf(rear.x, corner.x), corner.z)   # nearest point on the way in
		var on_out := Vector2(corner.x, maxf(rear.y, corner.z))  # and on the way out
		off_path = maxf(off_path, minf(rear.distance_to(on_in), rear.distance_to(on_out)))
	check("round a corner the rear axle keeps to the path (tail does not swing wide)", axle > 2.0 and off_path < 0.05,
		"axle %.2f, %.2f off the path" % [axle, off_path])
	check("and the body is in line with the new way once past it", absf(eng.model.rotation.y) < 0.02,
		"%.2f" % eng.model.rotation.y)
	# A jump in the yaw the rear-axle track gives (here the body is 0.8 rad off a track along the
	# heading) is followed at D.STEER_FOLLOW_RATE at most, not in one frame.
	eng.position = corner - Vector3(4.0, 0, 0)
	eng._face(corner)
	eng.snap_model()
	var steady: float = eng.model_yaw
	eng.model_yaw = steady + 0.8
	eng.position += Vector3(0.05, 0, 0)
	eng._steer_model(1.0 / 60.0)
	var yaw_step := absf(wrapf(eng.model_yaw - steady - 0.8, -PI, PI))
	check("steering body yaw changes at a bounded rate (no one-frame flip)",
		yaw_step > 0.0 and yaw_step <= D.STEER_FOLLOW_RATE / 60.0 + 0.001, "%.3f rad in one frame" % yaw_step)
	# Driving a real path round a corner, the front axle curves through it: it always moves
	# roughly the way the body points (a slip under 55 degrees, like steered wheels; it was 90), never
	# sideways (a slide), and the body ends up in line with the new way.
	var c0 := Vector2i(-1, -1)
	for y in range(1, g.h - 5):
		for x in range(1, g.w - 5):
			var ok := true
			for i in 4:
				for t in [Vector2i(x + i, y), Vector2i(x + 3, y + i)]:
					if g.is_street(t) or g.station_set.has(t) or game.tile_taken(t, eng):
						ok = false
			if ok:
				c0 = Vector2i(x, y)
				break
		if c0.x >= 0:
			break
	eng.cell = c0
	eng.position = game.cell_to_world(c0)
	eng.path = [c0 + Vector2i(1, 0), c0 + Vector2i(2, 0), c0 + Vector2i(3, 0), c0 + Vector2i(3, 1),
		c0 + Vector2i(3, 2), c0 + Vector2i(3, 3)] as Array[Vector2i]
	eng._face(game.cell_to_world(eng.path[0]))
	eng.snap_model()
	var slip := 0.0
	var front := Vector2(eng.position.x, eng.position.z)
	var frames := 0
	while not eng.path.is_empty() and frames < 600:
		frames += 1
		eng._move_along(DT)
		eng._steer_model(DT)
		var f: Vector2 = Vector2(eng.position.x, eng.position.z) + eng._front_off
		var m := f - front
		front = f
		if m.length() > 0.001:
			var fwd := Vector2(-sin(eng.model_yaw), -cos(eng.model_yaw))
			slip = maxf(slip, rad_to_deg(absf(fwd.angle_to(m))))
	for i in 30:
		eng._steer_model(DT)
	check("round a corner the front axle curves, the vehicle does not slide sideways", c0.x >= 0 and eng.path.is_empty() and slip < 55.0,
		"at %s, %d frames, slip %.0f deg" % [c0, frames, slip])
	check("and the body ends in line with the new way", absf(eng.model.rotation.y) < 0.02 and eng._front_off.length() < 0.01,
		"%.2f, front %.2f" % [eng.model.rotation.y, eng._front_off.length()])
	game.units.erase(eng)
	eng.free()
	# Garage: the door rolls up before the car drives in and down after.
	var gg: Dictionary = tr.garages[0]
	var car: Node3D = tr._new_car(gg.road)
	car.end_kind = "garage"
	car.garage = gg
	car._arrive()
	var car2: Node3D = tr._new_car(gg.road)
	car2.end_kind = "garage"
	car2.garage = gg
	car2._arrive()
	check("only one car at a time goes through a garage door", car.st == car.St.GLIDE and car2.st != car2.St.GLIDE)
	tr.cars.erase(car2)
	car2.free()
	var door: Node3D = gg.door
	var start: Vector3 = car.position
	var moved_shut := false
	var open_seen := false
	for i in 80:
		car.advance(DT)
		door.advance(DT)
		if car.position.distance_to(start) > 0.01 and not door.is_open():
			moved_shut = true
		open_seen = open_seen or door.is_open()
		if car.done:
			break
	check("garage door is up while the car drives in", car.done and open_seen and not moved_shut)
	for i in 40:
		door.advance(DT)
	check("and shut again after", door.open == 0.0)
	tr.cars.erase(car)
	car.free()
	# Station door signal: green only when the door is fully up.
	var st = game.station
	var wrong := false
	var green := false
	for i in 30:
		if i < 10:
			st.want_door(0)
		st.advance(DT)
		wrong = wrong or st.signal_green(0) != st.door_open(0)
		green = green or st.signal_green(0)
	check("station door signal: green only when the door is fully up", green and not wrong and not st.signal_green(0))


## Onlookers, traffic lights, crash tape and the EMS helicopter.
func _atmosphere_tests() -> void:
	var g: FireGrid = game.grid
	var ped = game.pedestrians
	# Onlooker: a walker on the sidewalk 4-5 tiles from a fire stops there and watches.
	var spot := -1
	var fire := Vector2i(-1, -1)
	for nid in ped.node_cell:
		var c: Vector2i = ped.node_cell[nid]
		for b in g.building_names.size():
			var t: Vector2i = g.building_tiles[b][0]
			var dd := maxi(absi(t.x - c.x), absi(t.y - c.y))
			if dd == D.ONLOOK_MIN + 1 and not ped.disabled.has(nid):
				spot = nid
				fire = t
				break
		if spot >= 0:
			break
	var ids: PackedInt64Array = ped.route_from(spot)
	var w: Node3D = ped._add_walker(ids)
	w.curious = true
	w.films = true
	g.intensity[g.idx(fire)] = 0.6
	ped.on_sim_tick()
	var watched: bool = w.watching.x >= 0
	var d_fire: int = maxi(absi(w.cell().x - fire.x), absi(w.cell().y - fire.y))
	var at: Vector3 = w.position
	for i in 20:
		w.advance(DT)
	check("onlooker stops outside the flee radius to watch the fire", watched and d_fire > D.PED_FIRE_FLEE
		and w.position.distance_to(at) < 0.01 and w.phone != null and w.phone.visible, "dist %d" % d_fire)
	g.intensity[g.idx(fire)] = 0.0
	ped.on_sim_tick()
	check("and walks on once it is out", w.watching.x < 0 and not w.phone.visible)
	ped.walkers.erase(w)
	w.free()
	# Traffic lights: a car waits at red; an engine with beacons on goes through.
	var tl = game.traffic_lights
	check("traffic lights at %d crossroads" % D.SIGNAL_JUNCTIONS, tl.junctions.size() >= 4, "%d" % tl.junctions.size())
	var j: Dictionary = tl.junctions[0]
	var into := Vector2i(-1, -1)
	var from := Vector2i(-1, -1)
	for t in j.tiles:
		var lx: int = g.lane_h(t)
		var a: Vector2i = t - Vector2i(lx, 0)
		if not tl.at.has(a) and g.is_street(a):
			into = t
			from = a
			break
	j.t = D.SIGNAL_CYCLE * 0.5 + 1.0  # north-south green: east-west red
	var tr = game.traffic
	var car: Node3D = tr._new_car(from)
	car._face(game.cell_to_world(into))
	car.start_trip([into] as Array[Vector2i], "exit")
	for i in 10:
		car.advance(DT)
	check("a car waits at a red light", car.cell == from and car.position.distance_to(game.cell_to_world(from)) < 0.05)
	j.t = 0.5  # east-west green
	var went := false
	for i in 20:
		car.advance(DT)
		went = went or car.cell == into
	check("and goes on green", went)
	tr.cars.erase(car)
	car.free()
	j.t = D.SIGNAL_CYCLE * 0.5 + 1.0
	var eng: Node3D = game.station_mgr.spawn_vehicle("engine")
	eng.cell = from
	eng.light_bar.active = false
	check("an engine with beacons off stops at red", eng.stops_at_junction(into))
	eng.light_bar.active = true
	check("an engine with beacons on goes through", not eng.stops_at_junction(into))
	game.units.erase(eng)
	eng.free()
	# Each lane coming in has its own light beside it: the nearest one shows its axis.
	var wrong_pole := 0
	var approaches := 0
	for jj in tl.junctions:
		for t in jj.tiles:
			for d in g.DIRS:
				var a: Vector2i = t - d
				if tl.at.has(a) or not g.is_street(a) or tr.lane_dir(a) != d:
					continue
				approaches += 1
				var best = null
				var best_d := INF
				for h in jj.heads:
					var dd: float = (h.red as Node3D).position.distance_to(game.cell_to_world(a))
					if dd < best_d:
						best_d = dd
						best = h
				if best == null or best.horizontal != (d.x != 0):
					wrong_pole += 1
	check("the light beside each lane is that lane's light", approaches > 0 and wrong_pole == 0,
		"%d of %d wrong" % [wrong_pole, approaches])
	_test_junction_kinds(g, tl, tr)
	_test_road_looks(g, tl)
	_test_one_way_city(g, tl)
	_test_street_props(g, tl)
	_test_practice_yard(g, tl)
	_test_poles_off_walk("Elm Park")
	# Crash: cones and tape until the tow truck hooks up.
	game.incident_dir.accident(0, false)
	var wr: Node3D = game.accidents[game.accidents.size() - 1]
	check("crash scene taped off", wr.tape != null and wr.tape.get_child_count() >= 8)
	# The ambulance never routes through the wreck, and victims are put down clear of it.
	var next_to := false
	for t in wr.tiles:
		for d in g.DIRS:
			next_to = next_to or game.is_drop_tile(t + d)
	check("no victim is put down right next to a crash", not next_to)
	var far_side := Vector2i(-1, -1)
	var t0: Vector2i = wr.tiles[0]
	var ld: Vector2i = tr.lane_dir(t0)
	for k in range(2, 6):
		if game.is_drop_tile(t0 + ld * k):
			far_side = t0 + ld * k
			break
	if far_side.x >= 0:
		var v: Node3D = game.spawn_victim(0, far_side)
		v.put_down(far_side)
		var amb: Node3D = load("res://scripts/units/ambulance.gd").new()
		game.world.add_child(amb)
		amb.dispatch(game, game.hospital_bay(), v)
		game.ambulances.append(amb)
		var through := false
		for c in amb.path:
			through = through or g.blocked_set.has(c)
		check("ambulance routes round a crash to its patient", not amb.path.is_empty() and not through)
		game.ambulances.erase(amb)
		amb.free()
		game.victims.erase(v)
		v.free()
	var tow: Node3D = tr._new_car(from, "tow_truck")
	wr.hook(0, tow)
	check("tape comes down when the tow truck hooks up", wr.tape == null)
	tr.cars.erase(tow)
	tow.free()
	# EMS helicopter: lands on the hospital pad, waits, flies off and is gone.
	var h: Node3D = game.spawn_helicopter()
	check("helicopter comes in", h != null)
	var landed := run_until(func(): return h.landed(), 60.0)
	check("helicopter lands on the hospital pad", landed and h.position.distance_to(game.helipad()) < 0.1,
		"%s vs %s" % [h.position, game.helipad()])
	check("helicopter takes off and is gone", run_until(func(): return game.helicopter == null, 120.0))
	# A ladder raised beside the pad: the helicopter keeps clear, hovers, and lands once it is stowed.
	var lad: Node3D = game.station_mgr.spawn_vehicle("ladder")
	check("a ladder truck for the helicopter test", lad != null and lad.ladder != null)
	if lad != null and lad.ladder != null:
		var pad: Vector3 = game.helipad()
		lad.global_position = Vector3(pad.x + 5.0, 0.0, pad.z)
		lad.ladder.set_pose_deployed()
		lad.ladder.set_elevation(75.0)
		lad.ladder.set_extension(1.0)
		var span: PackedVector3Array = lad.ladder.clearance_span()
		check("... its raised ladder has a clearance span", span.size() == 2)
		var h2: Node3D = game.spawn_helicopter()
		var gap := [INF]
		var near_ladder := func() -> float:
			var c := h2.position + Vector3(0.0, 0.7, 0.0)
			return c.distance_to(Geometry3D.get_closest_point_to_segment(c, span[0], span[1]))
		var landed2 := run_until(func():
			gap[0] = minf(gap[0], near_ladder.call())
			return h2.landed(), 120.0)
		check("... it does not land beside the raised ladder: it hovers over the pad", not landed2 and h2.st == h2.St.DESCEND,
			"state %d at %s, pad %s" % [h2.st, h2.position, pad])
		check("... and keeps clear of it", gap[0] > 2.5, "closest %.2f" % gap[0])
		lad.ladder.set_pose_folded()
		check("... it lands once the ladder is stowed", run_until(func(): return h2.landed(), 60.0))
		check("... and is gone again", run_until(func(): return game.helicopter == null, 120.0))
		game.transports.erase(lad)
		lad.queue_free()


func _city_tests() -> void:
	var M = game.get_script()
	check("clock: Day light is 13:00", is_equal_approx(M.hour_at_light(0.0), 13.0))
	check("clock: sunset light is 20:30", is_equal_approx(M.hour_at_light(205.0), 20.5))
	check("clock: full dark is past midnight", fposmod(M.hour_at_light(300.0), 24.0) < 2.0)
	check("clock runs on after the last key", M.hour_at_light(360.0) > M.hour_at_light(300.0))
	game.time_of_day = 0
	_quiet_start()
	var g: FireGrid = game.grid
	check("clock text reads 13:00 at the start of a day shift", game.clock_text() == "13:00", game.clock_text())
	_vehicle_motion_tests()
	_atmosphere_tests()
	# Sidewalks run along the roads on the block side only.
	var sides := g.walk_sides(Vector2i(2, 2))
	check("block corner tile has sidewalks on both road sides", sides.size() == 2, str(sides))
	check("roads, lots and inner yards have no sidewalk", g.walk_sides(Vector2i(0, 0)).is_empty()
		and g.walk_sides(g.station_bays[0]).is_empty() and g.walk_sides(Vector2i(4, 4)).is_empty())
	var house_tile := Vector2i(26, 2)  # house tile fronting the road to its north
	var blk: Node3D = game.block_meshes[g.idx(house_tile)]
	check("houses on the road step back behind the sidewalk", blk != null and blk.scale.z < 1.0
		and blk.position.z > game.cell_to_world(house_tile).z, "scale %s" % blk.scale)
	var ped = game.pedestrians
	check("sidewalk graph built", ped.node_cell.size() > 500 and ped.homes.size() > 100 and ped.crossings.size() > 50,
		"%d points, %d homes, %d crossings" % [ped.node_cell.size(), ped.homes.size(), ped.crossings.size()])
	# People out walking, on sidewalks and zebras only.
	var off_walk := [0]
	var crossed := [false]
	run_until(func():
		for w in ped.walkers:
			var c: Vector2i = w.cell()
			if g.is_street(c) and w.crossing.is_empty() and not w.leaving and w.k > 0:
				var a: Vector3 = ped.astar.get_point_position(w.ids[w.k - 1])
				var b: Vector3 = ped.astar.get_point_position(w.ids[mini(w.k, w.ids.size() - 1)])
				if game.world_to_cell(a) == c or game.world_to_cell(b) == c:
					continue
				off_walk[0] += 1
			if not w.crossing.is_empty():
				crossed[0] = true
		return false, 40.0)
	var day_count: int = ped.walkers.size()
	check("afternoon: plenty of people out (%d)" % day_count, day_count >= int(D.MAX_PEDESTRIANS * 0.4))
	check("walkers keep to the sidewalks (road only on zebras)", off_walk[0] == 0, "%d off" % off_walk[0])
	check("walkers cross on the zebras", crossed[0])
	# A vehicle on the zebra: nobody steps out.
	# (A zebra with no car near it: traffic is random, any one zebra may have a car on it.)
	var tiles: Array = []
	for key in ped.crossings:
		if ped.crossing_clear(ped.crossings[key]):
			tiles = ped.crossings[key]
			break
	check("zebra clear with no traffic", not tiles.is_empty(), "%d zebras" % ped.crossings.size())
	var e: Node3D = game.station_mgr.bay_vehicle(0)
	var keep: Vector2i = e.cell
	e.cell = tiles[0]
	check("walkers wait while a vehicle is on the zebra", not ped.crossing_clear(tiles))
	e.cell = keep
	# Fire: the sidewalk next to it closes, people hurry away and no one walks into it.
	var fb: int = g.bld[g.idx(house_tile)]
	for t in g.building_tiles[fb]:
		g.ignite(t, D.Fire.NORMAL, 0.9, false, true, true)
	game.step(0.6)
	var near_fire := 0
	for nid in ped.ids_at.get(house_tile, []):
		if ped.disabled.has(nid):
			near_fire += 1
	check("sidewalk in front of a burning house is closed", near_fire > 0)
	var into := [0]
	run_until(func():
		for w in ped.walkers:
			if not w.leaving and g.intensity[g.idx(w.cell())] > 0.0:
				into[0] += 1
		return false, 10.0)
	check("nobody walks into the fire", into[0] == 0, "%d" % into[0])
	for i in g.intensity.size():
		g.intensity[i] = 0.0
	# Rigged civilians: every look has every action, and the walkers act on it.
	var all_anims := true
	for look in UnitKitScript.CIVILIANS:
		var m: Node3D = UnitKitScript.make_rigged(look, game.make_mat(Color.WHITE))
		var ap: AnimationPlayer = m.get_node("Anim")
		for an in ["idle", "walk", "run", "wait", "wave", "cough", "down"]:
			if not ap.has_animation(an):
				all_anims = false
		m.free()
	check("civilian rigs (3 looks) have idle/walk/run/wait/wave/cough/down", all_anims)
	for i in g.intensity.size():
		g.intensity[i] = 0.0
	game.step(0.6)
	var walking := [false]
	run_until(func():
		for w in ped.walkers:
			if not w.leaving and w._fade >= 1.0 and UnitKitScript.playing(w.model) == "walk":
				walking[0] = true
		return walking[0], 10.0)
	check("pedestrians play the walk cycle while walking", walking[0])
	var waiting := [false]
	run_until(func():
		for w in ped.walkers:
			if w.leaving or not w.crossing.is_empty() or w.k <= 0 or w.k >= w.ids.size():
				continue
			var ct: Array = ped.crossing_tiles(w.ids[w.k - 1], w.ids[w.k])
			if not ct.is_empty():
				e.cell = ct[0]  # park the engine on the zebra they are heading for
			if UnitKitScript.playing(w.model) == "wait":
				waiting[0] = true
		return waiting[0], 60.0)
	e.cell = keep
	check("a pedestrian waits at the kerb (wait) while the zebra is blocked", waiting[0])
	# Victims act out their state.
	var vb: int = g.bld[g.idx(Vector2i(4, 4))]
	var trapped: Node3D = game.spawn_victim(VictimScript.Kind.TRAPPED, Vector2i(4, 4))
	trapped.hurt = false
	trapped._animate()
	check("trapped victim waves for help", UnitKitScript.playing(trapped.body) == "wave")
	trapped.hurt = true
	trapped._animate()
	check("hurt victim lies down", UnitKitScript.playing(trapped.body) == "down")
	var walker: Node3D = game.spawn_victim(VictimScript.Kind.MOBILE, Vector2i(4, 4))
	walker.on_sim_tick()
	walker.advance(0.05)
	check("victim walking out of a quiet building walks", UnitKitScript.playing(walker.body) == "walk",
		UnitKitScript.playing(walker.body))
	g.ignite(g.building_tiles[vb][g.building_tiles[vb].size() - 1], D.Fire.NORMAL, 0.3, false, true, true)
	walker.advance(0.05)
	check("... coughs once the building is on fire", UnitKitScript.playing(walker.body) in ["cough", "run"],
		UnitKitScript.playing(walker.body))
	for v in [trapped, walker]:
		game.victims.erase(v)
		v.queue_free()
	for i in g.intensity.size():
		g.intensity[i] = 0.0
	# Traffic: cars on the streets, keeping to the road and never sharing a tile.
	var tr = game.traffic
	check("traffic has kerbs to park at and map edges to come and go", tr.kerbs.size() > 50
		and tr.entries.size() >= 4 and tr.exits.size() >= 4, "%d kerbs" % tr.kerbs.size())
	check("houses have garages for cars to use", tr.garages.size() >= 5, "%d" % tr.garages.size())
	var off_road := [0]
	var shared := [0]
	var parked := [false]
	var was_moving := {}
	var shrunk := [0]
	var into_garage := [false]
	var out_of_garage := [false]
	run_until(func():
		var seen := {}
		for c in tr.cars:
			if not c.scale.is_equal_approx(Vector3.ONE):
				shrunk[0] += 1
			if c.st == c.St.GLIDE and c.glide_then == "gone" and c.end_kind == "garage":
				into_garage[0] = true
			if c.st == c.St.GLIDE and c.glide_then == "drive" and c.glide_back:
				out_of_garage[0] = true
			if c.st == c.St.GLIDE:
				continue
			if not g.is_street(c.cell) and not g.park_set.has(c.cell):  # (or in a parking lot)
				off_road[0] += 1
			if c.in_traffic():
				if seen.has(c.cell):
					shared[0] += 1
				seen[c.cell] = true
			if c.st == c.St.DRIVING:
				was_moving[c] = true
			if c.st == c.St.PARKED and was_moving.has(c):
				parked[0] = true
		return false, 40.0)
	var day_cars: int = tr.moving_count()
	check("afternoon traffic: %d cars (target %d)" % [day_cars, tr.target_count()], day_cars >= int(tr.target_count() * 0.6))
	check("cars stay on the road (or in the parking lots)", off_road[0] == 0, "%d" % off_road[0])
	check("cars never drive through each other", shared[0] == 0, "%d" % shared[0])
	check("cars park at the kerb at the end of a trip", parked[0])
	check("cars never shrink in or out of view", shrunk[0] == 0, "%d" % shrunk[0])
	check("cars back out of garages and drive into them", out_of_garage[0] and into_garage[0])
	check("parked cars stay at the kerb (%d)" % tr.parked_count(), tr.parked_count() > 0
		and tr.parked_count() <= D.MAX_PARKED)
	# Zebra: a car waits while someone is on it.
	var car: Node3D = null
	for c in tr.cars:
		if c.st == c.St.DRIVING and c.path.size() > 2:
			car = c
			break
	check("a car on the move to test with", car != null)
	if car != null:
		car.position = game.cell_to_world(car.cell)  # at the start of its next step
		car.stepping_to = Vector2i(-1, -1)
		var nxt: Vector2i = car.path[0]
		var ids: PackedInt64Array = ped.route_from(ped.homes[0])
		ped._add_walker(ids)
		var fake = ped.walkers[ped.walkers.size() - 1]
		fake.crossing = [nxt]
		fake.leaving = true
		fake._fade = 1.0
		var start_cell: Vector2i = car.cell
		for i in 10:
			car.advance(0.1)
		check("car stops for a person on the zebra", car.cell == start_cell and car.stepping_to != nxt)
		fake.crossing = []
	# Beacons: cars pull onto the kerb and let the engine through.
	var eng2: Node3D = game.station_mgr.bay_vehicle(0)
	var yc: Node3D = null
	for c in tr.cars:
		if c.st == c.St.DRIVING and c.lot_k < 0 and g.is_street(c.cell) \
				and not tr.no_stop.has(c.cell) and not tr.no_stop.has(c.stepping_to):  # not in a lot; may stop here
			yc = c
			break
	if yc != null:
		var keep_cell: Vector2i = eng2.cell
		var keep_path: Array[Vector2i] = eng2.path.duplicate()
		eng2.cell = yc.cell + Vector2i(2, 0)
		eng2.path.assign([eng2.cell + Vector2i(-1, 0)])
		eng2.light_bar.active = true
		yc.advance(0.1)
		check("car pulls over for an engine with its beacons on", yc.st == yc.St.YIELDING and not yc.in_traffic())
		eng2.light_bar.active = false
		eng2.cell = keep_cell
		eng2.path = keep_path
		for i in 30:
			yc.advance(0.1)
		# Back in traffic: driving, or already on to whatever comes next (a light, its stop).
		check("... and drives on once it has passed", yc.st != yc.St.YIELDING, "state %d" % yc.st)
	_test_engine_gives_way(g, tr)
	# In front of the fire station: drive on, never pull over and block a bay. The road
	# tile past the practice yard (or at the door, where there is no yard).
	var apron: Vector2i = game.grid.bay_apron(0)
	var yard0: Array[Vector2i] = game.grid.bay_yard(0)
	if not yard0.is_empty():
		apron = yard0[yard0.size() - 1] + game.grid.STATION_DOOR
	if yc != null and tr.no_stop.has(apron):
		yc.st = yc.St.DRIVING
		yc.cell = apron
		yc.stepping_to = Vector2i(-1, -1)
		eng2.cell = apron + Vector2i(0, 2)
		eng2.path.assign([apron + Vector2i(0, 1)])
		eng2.light_bar.active = true
		check("no pulling over on the fire station apron", not tr.emergency_near(yc))
		eng2.light_bar.active = false
		eng2.cell = game.grid.station_bays[0]
		eng2.path.clear()
	check("the aprons are never a parking spot", tr.no_stop.has(apron) and not tr.kerb_at.has(apron))
	check("units still squeeze past, cars don't", game.station_mgr.bay_vehicle(0).can_squeeze() and not tr.cars.is_empty()
		and not tr.cars[0].can_squeeze())
	var qc: Node3D = null
	for c in tr.cars:
		if c.in_traffic():
			qc = c
			break
	if qc != null:
		var eng3: Node3D = game.station_mgr.bay_vehicle(0)
		eng3.light_bar.active = false
		check("engine without beacons queues behind a car", not game.may_squeeze(eng3, qc.cell))
		eng3.light_bar.active = true
		check("... with beacons on it may push past", game.may_squeeze(eng3, qc.cell))
		eng3.light_bar.active = false
	# Beacons own the empty road: a vehicle without them keeps out of a tile one with them drives onto.
	var lit_v: Node3D = game.station_mgr.bay_vehicle(0)
	var dark_v: Node3D = eng2
	if lit_v != null and dark_v != null and lit_v != dark_v and lit_v.light_bar != null:
		var road: Vector2i = apron + Vector2i(0, 1)
		var keep_cell: Vector2i = lit_v.cell
		var keep_path: Array[Vector2i] = lit_v.path.duplicate()
		var keep_lit: bool = lit_v.light_bar.active
		var keep_dark: bool = dark_v.light_bar.active
		lit_v.cell = road + Vector2i(0, 2)
		lit_v.path.assign([road + Vector2i(0, 1), road])
		lit_v.light_bar.active = true
		dark_v.light_bar.active = false
		dark_v.stepping_to = Vector2i(-1, -1)
		check("a vehicle without beacons does not enter a tile one with beacons is about to drive onto",
			game.is_lit(lit_v) and not game.is_lit(dark_v) and game._lit_claims(road, dark_v) and not game.traffic_gate(dark_v, road, 0.0))
		dark_v.light_bar.active = true
		check("... two vehicles with beacons are left to the usual rules", not game._lit_claims(road, lit_v))
		lit_v.cell = keep_cell
		lit_v.path.assign(keep_path)
		lit_v.light_bar.active = keep_lit
		dark_v.light_bar.active = keep_dark
		dark_v.blocked_for = 0.0
	# Headlight beams: only at night, only on cars in view, capped.
	tr.update_lights()
	var beams_day: int = tr.cars.filter(func(c): return c.headlights.visible).size()
	check("no headlight beams by day", beams_day == 0, "%d" % beams_day)
	var keep_night: float = game.daylight.night
	game.daylight.night = 1.0
	var cam: Camera3D = game.camera
	var keep_cam := cam.global_position
	var mid := game.get_viewport().get_visible_rect().get_center()
	var o := cam.project_ray_origin(mid)
	var nrm := cam.project_ray_normal(mid)
	var ground := o + nrm * (-o.y / nrm.y)
	var mover: Node3D = tr.cars.filter(func(c): return c.moving())[0]
	cam.global_position += mover.global_position - ground  # one car in the middle of the view
	tr.update_lights()
	var lit: Array = tr.cars.filter(func(c): return c.headlights.visible)
	var rect := game.get_viewport().get_visible_rect().grow(game.get_viewport().get_visible_rect().size.x * D.CAR_LIGHT_MARGIN)
	var off_screen_lit := lit.filter(func(c): return not rect.has_point(game.camera.unproject_position(c.global_position)))
	check("night: beams on cars in view (%d lit of %d)" % [lit.size(), tr.cars.size()], lit.size() > 0
		and lit.size() <= D.MAX_LIT_CARS and off_screen_lit.is_empty())
	game.daylight.night = keep_night
	cam.global_position = keep_cam
	tr.update_lights()
	# Night: the streets empty out.
	game.time_of_day = 2
	_quiet_start()
	check("night clock is in the small hours", game.clock_hour() < 4.0, game.clock_text())
	run_until(func(): return false, 30.0)
	var night_count: int = game.pedestrians.walkers.size()
	check("night: hardly anyone out (%d vs %d by day)" % [night_count, day_count], night_count <= 3 and night_count < day_count)
	var night_cars: int = game.traffic.moving_count()
	check("night: few cars (%d vs %d by day)" % [night_cars, day_cars], night_cars <= 3 and night_cars < day_cars)
	game.time_of_day = 0
	# A generated city: its poles stand clear of the walk line too.
	game.district = "random"
	game.city_seed = 11
	_quiet_start()
	_test_poles_off_walk("random city 11")
	game.district = "square"
	_quiet_start()
	_traffic_flow_tests()
	_parking_tests()
	_vehicle_length_tests()
	_building_height_tests()


## Traffic-light and sign poles stand at the kerb edge, clear of the line people walk along
## (R10a: they stood in it at the corners, so walkers went into them and seemed stuck there).
## Every visible pole is at least WALK_CLEAR from every sidewalk segment of the walk graph
## (zebras included).
func _test_poles_off_walk(label: String) -> void:
	const WALK_CLEAR := 0.3  # m: walker half width (~0.2) + pole half width + a little air
	var ped = game.pedestrians
	var tl = game.traffic_lights
	var segs: Array = []
	for id in ped.node_cell:
		for o in ped.astar.get_point_connections(id):
			if o > id:
				var a: Vector3 = ped.astar.get_point_position(id)
				var b: Vector3 = ped.astar.get_point_position(o)
				segs.append([Vector2(a.x, a.z), Vector2(b.x, b.z)])
	var poles: Array[Vector3] = []
	for n in tl.get_children():
		if n.has_meta("pole"):
			poles.append((n as Node3D).global_position)  # traffic lights
		elif n.has_meta("sign"):
			for c in n.get_children():
				if c.has_meta("pole") and c.visible:
					poles.append((n as Node3D).global_position)
	var bad: Array[String] = []
	for p in poles:
		var q := Vector2(p.x, p.z)
		for sg in segs:
			var ab: Vector2 = sg[1] - sg[0]
			var t := clampf((q - sg[0]).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
			var dd := q.distance_to(sg[0] + ab * t)
			if dd < WALK_CLEAR:
				bad.append("%s %.2fm" % [game.world_to_cell(p), dd])
				break
	check("%s: every light and sign pole stands clear of the walk line (%d poles)" % [label, poles.size()],
		poles.size() > 20 and bad.is_empty(), "%d in the way: %s" % [bad.size(), ", ".join(bad.slice(0, 6))])


## The street is louder the more cars drive in view; parked cars make no sound.
func _traffic_sound_check(tr: Node3D) -> void:
	var car: Node3D = tr._new_car(tr.kerbs[0].road)
	if not tr.cars.has(car):
		tr.cars.append(car)
	var cam0: Vector3 = game.cam_target
	game.cam_target = car.global_position
	car.st = car.St.DRIVING
	var on_move: Dictionary = game.audio.traffic_near()
	car.st = car.St.PARKED
	var parked: Dictionary = game.audio.traffic_near()
	check("a driving car in view is heard, a parked one is not", on_move.level > parked.level and on_move.car == car and parked.car != car,
		"%s %s" % [on_move, parked])
	tr.cars.erase(car)
	car.queue_free()
	game.cam_target = cam0


## Traffic over a few minutes in Elm Park, Maple Hill and a random city: no kerb spot
## in a garage's way, no car standing crosswise on a road for long, no two cars inside
## each other on the road.
func _traffic_flow_tests() -> void:
	# Fire service vehicles and the ambulance outpace the cars, the slowest type included.
	var slowest := D.AMBULANCE_SPEED
	for t in D.VEHICLE_INFO:
		var base: float = D.ENGINE_SPEED if D.vehicle_kind(t) == "engine" else D.TRANSPORT_SPEED
		slowest = minf(slowest, base * float(D.VEHICLE_INFO[t].speed))
	check("every emergency vehicle drives faster than the cars", slowest >= D.CAR_SPEED * D.EMERGENCY_PACE,
		"slowest %.2f, cars %.2f tiles/s" % [slowest, D.CAR_SPEED])
	for r in [["elm", 1], ["maple", 0], ["random", 11]]:
		game.district = r[0]
		game.city_seed = r[1]
		game.time_of_day = 0
		_quiet_start()
		var g: FireGrid = game.grid
		var tr = game.traffic
		if r[0] == "elm":
			_traffic_sound_check(tr)
		var bad := []
		for gg in tr.garages:
			var ld: Vector2i = g.lane_dir(gg.road)
			for t in [gg.road, gg.road - ld, gg.road + ld]:
				if tr.kerb_at.has(t):
					bad.append(t)
		check("%s: no kerb parking in front of a garage or on its approach" % r[0],
			bad.is_empty() and tr.garages.size() >= 5, "%d garages, %s" % [tr.garages.size(), bad])
		var still := {}    # car -> seconds standing crosswise on a road tile
		var last_pos := {}
		var worst := [0.0, ""]
		var overlaps := {}
		var into_garage := [false]
		var lot_in := [0]
		var lot_out := [0]
		var was_parked := {}
		run_until(func():
			for c in tr.cars:
				if c.done:
					continue
				if c.st == c.St.GLIDE and c.glide_then == "gone" and c.end_kind == "garage":
					into_garage[0] = true
				var in_spot: bool = c.st == c.St.PARKED and c.lot_k >= 0
				if in_spot and was_parked.get(c, true) == false:
					lot_in[0] += 1
				if c.end_kind == "lot_out" and was_parked.get(c, false):
					lot_out[0] += 1
				was_parked[c] = in_spot
				var at: Vector2i = game.world_to_cell(c.position)
				var ld: Vector2i = g.lane_dir(at) if g.in_bounds(at) else Vector2i.ZERO
				var moved: float = c.model.global_position.distance_to(last_pos.get(c, c.position + Vector3.ONE))
				last_pos[c] = c.model.global_position
				var cross := false
				if g.in_bounds(at) and g.is_street(at) and not g.is_junction(at) and ld != Vector2i.ZERO:
					var h: Vector3 = -c.model.global_basis.z
					h.y = 0.0
					cross = absf(h.normalized().dot(Vector3(ld.x, 0, ld.y))) < cos(deg_to_rad(30.0))
				if cross and moved < 0.02:
					still[c] = still.get(c, 0.0) + DT
					if still[c] > worst[0]:
						worst[0] = still[c]
						worst[1] = "%s st %d then %s end %s path %s" % [at, c.st, c.glide_then, c.end_kind, c.path.slice(0, 3)]
				else:
					still.erase(c)
			for i in tr.cars.size():
				var a: Node3D = tr.cars[i]
				var at_a: Vector2i = game.world_to_cell(a.position)
				if a.done or not (g.is_street(at_a) or g.park_set.has(at_a)):
					continue
				for j in range(i + 1, tr.cars.size()):
					var b: Node3D = tr.cars[j]
					var at_b: Vector2i = game.world_to_cell(b.position)
					if b.done or (a.st == a.St.PARKED and b.st == b.St.PARKED) or not (g.is_street(at_b) or g.park_set.has(at_b)):
						continue
					if _cars_overlap(a, b):
						overlaps[[a, b]] = "%s/%s st %d/%d %s/%s side %.1f/%.1f yaw %.0f/%.0f" % [game.world_to_cell(a.position), game.world_to_cell(b.position), a.st, b.st, a.glide_then, b.glide_then, a._side, b._side, rad_to_deg(a.model.global_rotation.y), rad_to_deg(b.model.global_rotation.y)]
			return false, 240.0)
		check("%s: no car stands crosswise on a road for more than 3 s" % r[0], worst[0] <= 3.0,
			"%.1f s (%s)" % worst)
		check("%s: cars on the road and in the parking lots never drive through each other" % r[0], overlaps.is_empty(),
			"%d pairs, e.g. %s" % [overlaps.size(), overlaps.values().slice(0, 4)])
		check("%s: cars still drive into garages" % r[0], into_garage[0])
		if not g.park_lots.is_empty():
			check("%s: cars drive into the parking lots, park and leave again" % r[0], lot_in[0] >= 1 and lot_out[0] >= 1,
				"%d parked, %d left" % [lot_in[0], lot_out[0]])
	game.district = "square"
	game.city_seed = 1


## Parking lots at the shops: every town has a few, each beside a shop and opening
## onto a lane that runs with the lot on its right; a car drives in, parks inside its spot
## facing into it, backs out and drives off, never through another car; a fire engine
## can park in a free spot.
func _parking_tests() -> void:
	# A shift that starts with roads closed (a crash, a fallen tree): no car is parked there.
	_quiet_start()
	var closed := {}
	for k in range(0, game.traffic.kerbs.size(), 2):
		closed[game.traffic.kerbs[k].road] = true
	game.grid.blocked_set.merge(closed)
	game.step(DT)
	var on_closed: int = game.traffic.cars.filter(func(car): return car.st == car.St.PARKED and closed.keys().any(func(c): return car.covers(c))).size()
	check("no car starts parked on a closed road tile", game.traffic.parked_count() > 0 and on_closed == 0,
		"%d parked, %d on closed tiles" % [game.traffic.parked_count(), on_closed])
	for r in [["elm", 1], ["maple", 0], ["random", 11]]:
		game.district = r[0]
		game.city_seed = r[1]
		game.time_of_day = 0
		_quiet_start()
		var g: FireGrid = game.grid
		var on_grass: Array = []  # doors from which no path, street or lot leads on
		var ways := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
		for b: int in game.doors:
			var at: Vector2i = game.doors[b][0] + ways[game.doors[b][1]]
			var seen := {}
			while game.town.front_walks.has(at) and not seen.has(at):
				seen[at] = true
				for k in 4:
					var to: Vector2i = at + g.DIRS[k]
					if game.town.front_walks[at] & (1 << k) and not seen.has(to) and g.bld[g.idx(to)] < 0:
						at = to
						break
			if not game.town._leads_on(at):
				on_grass.append(g.building_names[b])
		check("%s: a path leads from every front door to a street, a lot or a path" % r[0], on_grass.is_empty(), "%s" % [on_grass])
		check("%s: parking lots at the shops (%d)" % [r[0], g.park_lots.size()], g.park_lots.size() >= (1 if r[0] == "random" else 2))
		var no_shop: Array = []
		var bad_mouth: Array = []
		var unreachable: Array = []
		for lot in g.park_lots:
			var shop := false
			for sh in game.street_props.shops:
				var d: Vector2i = g.DIRS[game.doors[sh.building][1]]
				if (lot.tiles as Array).has((sh.door as Vector2i) + d):
					shop = true
			if not shop:
				no_shop.append(lot.mouth)
			var ld: Vector2i = g.lane_dir(lot.road)
			if not g.is_street(lot.road) or g.is_junction(lot.road) or Vector2i(-ld.y, ld.x) != -(lot.out as Vector2i) \
					or not g.park_step_ok(lot.road, lot.mouth) or not g.park_step_ok(lot.mouth, lot.road):
				bad_mouth.append(lot.mouth)
			# Reachable keeping to the lanes from the map edge, and out again to an exit.
			var ok := func(c: Vector2i) -> bool: return g.is_street(c)
			var e: Vector2i = game.traffic.entries[0]
			var p_in: Array[Vector2i] = g.road_path(e, {lot.road: true}, ok, true, true)
			var p_out: Array[Vector2i] = g.road_path(lot.road, game.traffic.exits, ok, true, true)
			if p_in.is_empty() or p_out.is_empty():
				unreachable.append(lot.mouth)
		check("%s: every lot is beside a shop's door" % r[0], no_shop.is_empty(), str(no_shop))
		check("%s: every lot's mouth opens onto a lane with the lot on its right" % r[0], bad_mouth.is_empty(), str(bad_mouth))
		check("%s: every lot can be reached from the map edge keeping to the lanes, and left again" % r[0],
			unreachable.is_empty(), str(unreachable))
	game.district = "square"
	game.city_seed = 1
	_quiet_start()
	var g: FireGrid = game.grid
	var tr = game.traffic
	var lot: Dictionary = g.park_lots[0]
	var k: int = 0
	# Nobody cuts across a lot: in and out only at the mouth, a spot only from its aisle tile.
	var corner: Vector2i = lot.spots[0]
	var side_ok := true
	for d in g.DIRS:
		var n: Vector2i = corner + d
		if g.is_street(n) and g.park_step_ok(n, corner):
			side_ok = false
	check("a lot is entered only at its mouth, a spot only from its aisle", side_ok
		and g.park_step_ok(g.spot_front[corner], corner) and not g.park_step_ok(lot.aisle[2], corner))
	# Empty the lot (and keep it quiet) so one car's visit can be watched.
	for c in tr.cars.duplicate():
		if c.lot_k == k:
			tr.cars.erase(c)
			c.free()
	var spot: Vector2i = lot.spots[lot.spots.size() - 1]
	var start: Vector2i = lot.road - g.lane_dir(lot.road) * 6
	var car: Node3D = tr._new_car(start)
	var okf := func(c: Vector2i) -> bool: return g.is_street(c)
	var pth: Array[Vector2i] = tr.car_path(start, {lot.road: true}, okf)
	pth.remove_at(0)
	car.start_trip(pth, "lot")
	car.lot_k = k
	car.lot_spot = spot
	var overlaps := {}
	var parked := run_until(func():
		for o in tr.cars:
			if o != car and not o.done and _cars_overlap(car, o):
				overlaps[o] = "%s st %d" % [o.cell, o.st]
		return car.st == car.St.PARKED and car.cell == spot, 90.0)
	check("a car drives into the lot and parks in its spot", parked, "at %s st %d end %s" % [car.cell, car.st, car.end_kind])
	var p: Vector3 = car.model.global_position
	var mid: Vector3 = game.cell_to_world(spot)
	var into: Vector2i = spot - g.spot_front[spot]
	var fwd: Vector3 = -car.model.global_basis.z
	check("... inside the spot's lines, facing into it", absf(p.x - mid.x) < 0.3 and absf(p.z - mid.z) < 0.3
		and Vector2(fwd.x, fwd.z).normalized().dot(Vector2(into.x, into.y)) > 0.95,
		"off %.2f,%.2f facing %s" % [p.x - mid.x, p.z - mid.z, fwd])
	var aabb: AABB = UnitKitScript.mesh_of(car.model).mesh.get_aabb()
	check("... the car fits in its bay, spot and apron (%.1f x %.1f u)" % [aabb.size.x, aabb.size.z],
		aabb.size.x < game.TILE * 0.95 and aabb.size.z + D.LOT_PARK_BACK < game.TILE * 2.0)
	check("... and no longer holds the lot", not tr.lot_busy(k) and not car.in_traffic())
	car.park_left = 0.0
	var crosswise := [0.0]
	var reversed := [false]
	var left := run_until(func():
		for o in tr.cars:
			if o != car and not o.done and _cars_overlap(car, o):
				overlaps[o] = "%s st %d" % [o.cell, o.st]
		if car.backing == 2 and not car.path.is_empty():
			reversed[0] = true
		var at: Vector2i = game.world_to_cell(car.position)
		if g.is_street(at) and not g.is_junction(at) and g.lane_dir(at) != Vector2i.ZERO and car.blocked_for > 0.0:
			var h: Vector3 = -car.model.global_basis.z
			var ld: Vector2i = g.lane_dir(at)
			if absf(Vector2(h.x, h.z).normalized().dot(Vector2(ld.x, ld.y))) < cos(deg_to_rad(30.0)):
				crosswise[0] += DT
		return car.lot_k < 0 and not g.park_set.has(car.cell) and car.cell != lot.road, 60.0)
	check("the car backs out of its spot and drives off", left and reversed[0], "at %s st %d end %s" % [car.cell, car.st, car.end_kind])
	check("... without standing across the road", crosswise[0] <= 3.0, "%.1f s" % crosswise[0])
	check("... and never through another car", overlaps.is_empty(), str(overlaps.values().slice(0, 4)))
	check("its spot is free again", not tr.spot_taken(spot) and not tr.lot_busy(k))
	# A fire engine parks in a free spot (off the road) and keeps it.
	var free: Array[Vector2i] = tr.free_spots(k)
	var e: Node3D = game.station_mgr.bay_vehicle(0)
	var target: Vector2i = free[0] if not free.is_empty() else Vector2i(-1, -1)
	check("a fire engine can be sent to a lot spot", target.x >= 0 and e.order_move(target), "spot %s" % target)
	check("... it parks in that spot", run_until(func(): return e.cell == target and e.path.is_empty(), 120.0),
		"at %s path %d" % [e.cell, e.path.size()])
	check("... and no car takes that spot meanwhile", tr.spot_taken(target) and not tr.free_spots(k).has(target))
	var aisle_tap: Vector2i = lot.aisle[0]
	var e2: Node3D = game.station_mgr.bay_vehicle(0)
	e2.order_move(aisle_tap)
	check("an engine told to park on the aisle takes a free spot instead", g.spot_front.has(e2.park), "park %s" % e2.park)
	e.order_return()


## The bodies of cars a and b (80 % of their size: mirrors and bumpers may brush) overlap.
func _cars_overlap(a: Node3D, b: Node3D) -> bool:
	if a.model.global_position.distance_to(b.model.global_position) > 6.0:
		return false
	var boxes := []
	for c in [a, b]:
		var aabb: AABB = UnitKitScript.mesh_of(c.model).mesh.get_aabb()
		var bs: Basis = c.model.global_basis
		var x := Vector2(bs.x.x, bs.x.z).normalized()
		var z := Vector2(bs.z.x, bs.z.z).normalized()
		var mid := aabb.get_center()
		var p := Vector2(c.model.global_position.x, c.model.global_position.z) + x * mid.x + z * mid.z
		boxes.append([p, x, z, aabb.size.x * 0.4, aabb.size.z * 0.4])
	var d: Vector2 = boxes[1][0] - boxes[0][0]
	for k in 2:
		for ax in [boxes[k][1], boxes[k][2]]:
			var ra: float = boxes[0][3] * absf(ax.dot(boxes[0][1])) + boxes[0][4] * absf(ax.dot(boxes[0][2]))
			var rb: float = boxes[1][3] * absf(ax.dot(boxes[1][1])) + boxes[1][4] * absf(ax.dot(boxes[1][2]))
			if absf(d.dot(ax)) > ra + rb:
				return false
	return true


## _test_walk_lights in a few different traffic situations. A suite of its own ("walk_lights"), away from the
## side effects of other tests: how long someone waits depends on every car around.
const WALK_LIGHT_SEEDS := [1, 2, 3]
func _walk_light_tests() -> void:
	for k in WALK_LIGHT_SEEDS:
		game.time_of_day = 0
		seed(k)
		_quiet_start(k + 1)
		run_until(func(): return false, 60.0)
		_test_walk_lights(game.grid, game.traffic, game.pedestrians)


## Zebras at traffic lights: walkers step out only while the cars over the zebra have red,
## never wait much longer than a light cycle, and no car drives into someone crossing.
func _test_walk_lights(g, tr, ped) -> void:
	var tl = game.traffic_lights
	var heads := 0
	for j in tl.junctions:
		heads += (j.get("walk_heads", []) as Array).size()
	check("walkers' lights (red / green man) at the lit zebras", heads >= tl.junctions.size(), "%d" % heads)
	var stats := {"steps": 0, "on_green": 0, "max_wait": 0.0, "overlap": 0}
	var was_crossing := {}
	var waits := {}  # walker -> [zebra key, seconds]
	var half: float = game.TILE * 0.5
	run_until(func():
		for w in ped.walkers:
			if w.leaving or w.k <= 0 or w.k >= w.ids.size():
				waits.erase(w)
				was_crossing[w] = not w.crossing.is_empty()
				continue
			var light: Array = ped.zebra_light(w.crossing)
			if not w.crossing.is_empty() and not was_crossing.get(w, false) and not light.is_empty():
				stats.steps += 1
				if tl.green(light[0], light[1]):
					stats.on_green += 1
			was_crossing[w] = not w.crossing.is_empty()
			# Waiting at the kerb of a lit zebra.
			var tiles: Array = ped.crossing_tiles(w.ids[w.k - 1], w.ids[w.k])
			var at_kerb: bool = w.crossing.is_empty() and w.watching.x < 0 and not tiles.is_empty() \
				and not ped.zebra_light(tiles).is_empty() \
				and w.position.distance_to(ped.astar.get_point_position(w.ids[w.k - 1])) < 0.05
			if at_kerb:
				var key := Vector2i(w.ids[w.k - 1], w.ids[w.k])
				var wt: Array = waits.get(w, [key, 0.0])
				if wt[0] != key:
					wt = [key, 0.0]
				wt[1] += DT
				waits[w] = wt
				stats.max_wait = maxf(stats.max_wait, wt[1])
			else:
				waits.erase(w)
			# Nobody drives into someone on a zebra.
			if not w.crossing.is_empty() and g.is_street(w.cell()):
				for c in tr.cars:
					if not c.in_traffic():
						continue
					var dv: Vector3 = c.global_position - w.global_position
					if Vector2(dv.x, dv.z).length() < half:
						stats.overlap += 1
		return false, 180.0)
	check("walkers step onto lit zebras (%d times in 3 min)" % stats.steps, stats.steps >= 10)
	check("never while the cars over the zebra have green", stats.on_green == 0, "%d" % stats.on_green)
	check("no one waits at a lit zebra much longer than a light cycle (%.1f s)" % stats.max_wait,
		stats.max_wait <= D.SIGNAL_CYCLE + 2.0)
	check("no car drives into someone on a zebra", stats.overlap == 0, "%d" % stats.overlap)
	# The walkers' light shows it: green man exactly while walk() says go.
	var j: Dictionary = tl.junctions[0]
	var h: Dictionary = j.walk_heads[0]
	var shows := true
	var keep_t: float = j.t
	for t in [0.5, D.SIGNAL_CYCLE * 0.5 + 0.5, D.SIGNAL_CYCLE - 0.5]:
		j.t = t
		tl._pose(j)
		var go: bool = tl.walk(j, h.horizontal)
		var lit_green: bool = (h.green[0] as MeshInstance3D).material_override == tl._mat("green", Color(0.15, 1.0, 0.35), true)
		shows = shows and lit_green == go
	j.t = keep_t
	tl._pose(j)
	check("the green man is lit just while walkers may go", shows)


## Junction kinds (signals.gd): every kind appears; stop signs hold a car at the line,
## a give-way side road waits for main-road traffic, quiet corners slow cars down.
func _test_junction_kinds(g, tl, tr) -> void:
	var count := [0, 0, 0, 0]
	for j in tl.groups:
		count[j.kind] += 1
	check("every junction kind is on the map (lights, give way, stop, quiet)",
		count[0] > 0 and count[1] > 0 and count[2] > 0 and count[3] > 0, "%s" % [count])
	var signs := 0
	for ch in tl.get_children():
		if ch.has_meta("sign") and ch.get_meta("sign") is int:  # (one-way signs are strings)
			signs += 1
	var want := 0
	for j in tl.groups:
		for e in j.entries:
			if (j.kind == tl.Kind.STOP or (j.kind == tl.Kind.GIVE_WAY and tl.yields(j, e[0], e[1]))) and tl._at_kerb(e[0], e[1]):
				want += 1
	check("a sign on every stop and give-way arm", signs == want and want > 0, "%d of %d" % [signs, want])
	var painted := 0
	for c in tl.stop_edges:
		painted += 1
	check("stop lines and give-way triangles are painted", painted > 0)
	var zebra_off := 0
	for j in tl.groups:
		if j.kind != tl.Kind.LIGHTS:
			for e in j.entries:
				if tl.zebra_at.has(e[0]):
					zebra_off += 1
	check("zebra crossings only at traffic lights", zebra_off == 0, "%d" % zebra_off)
	# Stop sign: the car waits at the line, then goes.
	var stop_e = _entry_of(tl, tl.Kind.STOP, false)
	if stop_e != null:
		var a: Vector2i = stop_e[0]
		var into: Vector2i = a + stop_e[1]
		var car: Node3D = tr._new_car(a)
		car._face(game.cell_to_world(into))
		car.start_trip([into] as Array[Vector2i], "exit")
		var t := 0.0
		while car.cell == a and t < 4.0:
			car.advance(DT)
			t += DT
		check("a car stops at a stop sign, then goes", t >= D.STOP_WAIT and car.cell == into, "%.2f s" % t)
		tr.cars.erase(car)
		car.free()
		# A queue at the stop sign: the car behind waits in its lane, never swings out
		# into the oncoming lane to overtake.
		var back: Vector2i = a - stop_e[1]
		if g.is_street(back) and not game.tile_taken(back, null):
			var front: Node3D = tr._new_car(a)
			front.path.clear()  # stands at the line
			var rear: Node3D = tr._new_car(back)
			rear._face(game.cell_to_world(a))
			rear.start_trip([a, into] as Array[Vector2i], "exit")
			var left_lane := false
			for i in 40:
				rear.advance(DT)
				left_lane = left_lane or (rear.path.size() > 0 and rear.path[0] != a and rear.cell == back)
			check("a car queueing behind a stop sign waits in its lane", not left_lane and rear.cell == back,
				"path %s" % [rear.path])
			for x in [front, rear]:
				tr.cars.erase(x)
				x.free()
		var eng: Node3D = game.station_mgr.spawn_vehicle("engine")
		eng.cell = a
		eng.light_bar.active = true
		check("an engine with beacons on drives through a stop sign", not eng.stops_at_junction(into, DT))
		eng.light_bar.active = false
		check("and stops at it with beacons off", eng.stops_at_junction(into, DT))
		game.units.erase(eng)
		eng.free()
	# Give way: the side road waits while a car comes along the main road.
	var side = _entry_of(tl, tl.Kind.GIVE_WAY, true)
	if side != null:
		var j: Dictionary = tl.groups[tl.entry_at[side[0]]]
		var main_e = null
		for e in j.entries:
			if not tl.yields(j, e[0], e[1]):
				main_e = e
				break
		var a: Vector2i = side[0]
		var into: Vector2i = a + side[1]
		var other: Node3D = tr._new_car(main_e[0])
		var car: Node3D = tr._new_car(a)
		check("a give-way car waits for main-road traffic", car.stops_at_junction(into, DT),
			"other in traffic: %s" % other.in_traffic())
		tr.cars.erase(other)
		other.free()
		check("and goes when the main road is clear", not car.stops_at_junction(into, DT))
		tr.cars.erase(car)
		car.free()
	var quiet = _entry_of(tl, tl.Kind.QUIET, false)
	if quiet != null:
		check("cars slow down at a quiet corner", tl.speed_mult(quiet[0], quiet[0] + quiet[1]) < 1.0)
		# Someone crossing just past the junction: the car waits before it, still facing
		# along its lane, instead of driving in and stopping sideways in the middle.
		var a: Vector2i = quiet[0]
		var d: Vector2i = quiet[1]
		var trip: Array[Vector2i] = []
		var c: Vector2i = a + d
		while tl.group_at.has(c):
			trip.append(c)
			c += d
		trip.append(c)
		var car: Node3D = tr._new_car(a)
		car._face(game.cell_to_world(a + d))
		car.start_trip(trip, "exit")
		var fake := {"crossing": [c]}
		game.pedestrians.walkers.append(fake)
		for i in 30:
			car.advance(DT)
		check("a car waits before a junction while someone crosses past it", car.cell == a,
			"at %s" % car.cell)
		game.pedestrians.walkers.erase(fake)
		tr.cars.erase(car)
		car.free()


## An entry [tile, dir] into a junction of this kind (side road only, for give way).
func _entry_of(tl, kind: int, side_road: bool):
	for j in tl.groups:
		if j.kind != kind:
			continue
		for e in j.entries:
			if side_road and not tl.yields(j, e[0], e[1]):
				continue
			if not game.tile_taken(e[0], null) and not game.tile_taken(e[0] + e[1], null):
				return e
	return null


## One-way streets in the running city: signs at both ends, no kerb parking (one lane),
## cobbles (they are the old town's narrow streets), and ambient trips that never
## go the wrong way.
func _test_one_way_city(g, tl) -> void:
	var signs := {}
	for n in tl.get_children():
		if n.has_meta("sign") and n.get_meta("sign") is String:
			signs[n.get_meta("sign")] = int(signs.get(n.get_meta("sign"), 0)) + 1
	check("a one-way sign and a no-entry sign on every one-way street", signs.get("one_way", 0) == g.one_ways.size() and signs.get("no_entry", 0) == g.one_ways.size(), "%s" % signs)
	var tr = game.traffic
	var bad := []
	for k in tr.kerbs:
		if g.one_way.has(k.road):
			bad.append(k.road)
	check("one-way streets: no parking (it would block the one lane)", bad.is_empty(), "%s" % [bad])
	var dead_ends: Array = g.circles.filter(func(ci): return not ci.roundabout)
	check("a dead-end sign at the start of every dead-end street", signs.get("dead_end", 0) == dead_ends.size(), "%s" % signs)
	var entries: Array = tl.ring_entries()
	var lines := 0
	for e in entries:
		var edge: Vector4 = tl.stop_edges.get(e[0], Vector4.ZERO)
		if edge[g.DIRS.find(e[1])] == 2.0:
			lines += 1
	check("roundabout: four ways in, each with a give-way line, a roundabout sign and a give-way sign",
		entries.size() == 4 and lines == 4 and signs.get("roundabout", 0) == 4 and signs.get("roundabout_give_way", 0) == 4, "%d entries, %d lines, %s" % [entries.size(), lines, signs])
	# Give way to the ring: a car on the ring tile before the way in holds the car waiting.
	var waiting: Node3D = tr._new_car(Vector2i(16, 5))
	var ringer: Node3D = tr._new_car(Vector2i(17, 6))
	var held: bool = tl.must_wait(waiting, Vector2i(16, 5), Vector2i(16, 6), 0.1)
	tr.cars.erase(ringer)
	ringer.free()
	var free_go: bool = not tl.must_wait(waiting, Vector2i(16, 5), Vector2i(16, 6), 0.1)
	tr.cars.erase(waiting)
	waiting.free()
	check("coming onto the roundabout: wait for the car on the ring, go when it is clear", held and free_go, "held %s, then go %s" % [held, free_go])
	# Their junctions: no signs on the road they meet. Coming out of a one-way street you
	# give way (a sign on the one-way arm only); where it starts, no signs at all.
	var sign_bad := []
	for n in tl.get_children():
		if not n.has_meta("sign") or not (n.get_meta("sign") is int):
			continue
		var p: Vector3 = n.global_position
		for ow in g.one_ways:
			for t: Vector2i in ow.tiles:
				var tp: Vector3 = game.cell_to_world(t)
				if Vector2(p.x - tp.x, p.z - tp.z).length() < game.TILE * 2.5 and not (n.get_meta("sign") == tl.Kind.GIVE_WAY and _near_one_way_exit(g, p)):
					sign_bad.append(game.world_to_cell(p))
	check("one-way ends: only a give-way sign on the one-way arm, none on the crossing road", sign_bad.is_empty(), "%s" % [sign_bad])
	var minor_ok := true
	for j in tl.groups:
		if j.has("minor"):
			for a in j.minor:
				minor_ok = minor_ok and g.one_way.has(a)
	check("give way at a one-way street's end is for traffic coming out of it", minor_ok)
	# Signs at the same spot share one pole (the second hangs lower on it).
	var poles: Array[Vector3] = []
	var shared := 0
	for n in tl.get_children():
		if not n.has_meta("sign"):
			continue
		if n.has_meta("shares_pole"):
			shared += 1
		for c in n.get_children():
			if c.has_meta("pole") and c.visible:
				poles.append(n.global_position)
	var close := 0
	for a in poles.size():
		for b in range(a + 1, poles.size()):
			if Vector2(poles[a].x - poles[b].x, poles[a].z - poles[b].z).length() < tl.SIGN_CLEAR - 0.01:
				close += 1
	check("no two sign poles side by side: they share one or stand %.1f m apart" % tl.SIGN_CLEAR, close == 0 and shared > 0, "%d close, %d shared" % [close, shared])
	check("the one-way streets are in the old town", game.road_style.style[g.idx(Vector2i(40, 4))] == 2)  # RoadStyle.Style.OLD
	var arrows := 0
	for t in g.one_way:
		if game.road_style.arrows.get(t, Vector2i.ZERO) == g.one_way[t]:
			arrows += 1
	check("one-way arrows painted on the street", arrows >= 4, "%d" % arrows)
	var wrong := 0
	var trips := 0
	for car in tr.cars:
		var prev: Vector2i = car.cell
		for t in car.path:
			if g.against_one_way(prev, t):
				wrong += 1
			prev = t
		trips += 1
	for n in 40:
		var c: Vector2i = (tr.kerbs[(n * 7) % tr.kerbs.size()] as Dictionary).road
		var car: Node3D = tr._new_car(c)
		if tr.plan_trip(car):
			trips += 1
			var prev: Vector2i = car.cell
			for t in car.path:
				if g.against_one_way(prev, t):
					wrong += 1
				prev = t
		tr.cars.erase(car)
		car.free()
	check("ambient cars never plan the wrong way down a one-way street", trips > 20 and wrong == 0, "%d wrong in %d trips" % [wrong, trips])


## A point near the last tile of a one-way street (where its traffic comes out).
func _near_one_way_exit(g, p: Vector3) -> bool:
	for ow in g.one_ways:
		var d: Vector2i = ow.dir
		for t: Vector2i in ow.tiles:
			if g.one_way.has(t + d):
				continue  # not the last tile
			var tp: Vector3 = game.cell_to_world(t)
			if Vector2(p.x - tp.x, p.z - tp.z).length() < game.TILE * 1.2:
				return true
	return false


func _test_road_looks(g, tl) -> void:
	var rs: Dictionary = game.road_style
	var n := [0, 0, 0]
	for i in g.mat.size():
		if g.is_street(g.cell_of(i)):
			n[rs.style[i]] += 1
	check("roads in all three looks (city, suburb, old town)", n[0] > 0 and n[1] > 0 and n[2] > 0, "%s" % [n])
	var bad := 0
	for t in g.station_tiles + g.hospital_tiles:
		for d in g.DIRS:
			if g.is_street(t + d) and rs.style[g.idx(t + d)] == 2:
				bad += 1
	check("no cobbles in front of the station or hospital", bad == 0, "%d" % bad)
	var split := 0
	for j in tl.groups:
		var looks := {}
		for t in j.tiles:
			looks[rs.style[g.idx(t)]] = true
		if looks.size() > 1 and looks.has(2):
			split += 1
	check("the old town's edge never cuts through a junction", split == 0, "%d" % split)
	var wrong := 0
	for t in rs.arrows:
		var d: Vector2i = rs.arrows[t]
		if (rs.style[g.idx(t)] == 2 and not g.one_way.has(t)) or tl.lane_dir(t) != d:
			wrong += 1
	check("lane arrows point along their lane, never on cobbles", rs.arrows.size() > 10 and wrong == 0,
		"%d arrows, %d wrong" % [rs.arrows.size(), wrong])
	var deco: Vector4 = game.ground.get_tile(g.idx(rs.arrows.keys()[0]), "deco")
	check("the ground shader gets each road's look and arrow", Vector2(deco.y, deco.z).length() > 0.5)


## Street props and shops (street_props.gd): each road look gets its own props, never at
## corners, junctions, zebras or lamps; shops on blocks of flats (mostly downtown and old town); a
## shop disappears when its building burns down.
func _test_street_props(g, tl) -> void:
	var sp = game.street_props
	var kinds := {}
	for p in sp.props:
		kinds[p.kind] = kinds.get(p.kind, 0) + 1
	check("street props: bus stops, benches, letterboxes and flower tubs", kinds.has("bus_stop") and kinds.has("bench") and kinds.has("letterbox") and kinds.has("planter"), "%s" % kinds)
	var bad := []
	var by_look := {"bus_stop": 0, "letterbox": 1, "planter": 2}
	for p in sp.props:
		var t: Vector2i = p.tile
		if g.walk_sides(t).size() != 1:
			bad.append("corner %s" % t)
			continue
		var r: Vector2i = t + g.DIRS[g.walk_sides(t)[0]]
		if tl.group_at.has(r) or tl.entry_at.has(r) or g.crossing(r) != 0 or game.lamp_roads.has(r):
			bad.append("%s at %s" % [p.kind, r])
		if by_look.has(p.kind) and game.road_style.style[g.idx(r)] != by_look[p.kind]:
			bad.append("%s on look %d" % [p.kind, game.road_style.style[g.idx(r)]])
	check("props stand mid-block, in the right look, clear of junctions, zebras and lamps", bad.is_empty(), "%s" % [bad])
	var spaced := true
	for a in sp.props.size():
		for b in range(a + 1, sp.props.size()):
			var d: Vector2i = sp.props[a].tile - sp.props[b].tile
			if maxi(absi(d.x), absi(d.y)) < sp.PROP_SPACING:
				spaced = false
	check("props keep their spacing", spaced)
	var by_sign := []
	for n in tl.get_children():
		if not n.has_meta("sign"):
			continue
		for p in sp.props:
			var w: Vector3 = (p.node as Node3D).global_position
			if Vector2(w.x - n.global_position.x, w.z - n.global_position.z).length() < game.TILE:
				by_sign.append("%s by %s" % [p.kind, n.get_meta("sign")])
	check("no prop stands at a sign post (junction or one-way)", by_sign.is_empty(), "%s" % [by_sign])
	var shop_bad := []
	var kinds_seen := {}
	for s in sp.shops:
		kinds_seen[s.kind] = true
		if g.building_is_house[s.building] or s.door != game.doors[s.building][0]:
			shop_bad.append(s.building)
		elif (s.node as Node3D).get_child_count() == 0:
			shop_bad.append(s.building)
	check("shops: on blocks of flats at their door, all four kinds", sp.shops.size() >= 4 and shop_bad.is_empty() and kinds_seen.size() == 4, "%d shops, bad %s" % [sp.shops.size(), shop_bad])
	if sp.shops.is_empty():
		return
	var s0 = sp.shops[0]
	var i0: int = g.idx(s0.door)
	var fuel: float = g.fuel[i0]
	g.fuel[i0] = 0.0
	sp.update_burnt()
	var hidden := not (s0.node as Node3D).visible
	g.fuel[i0] = fuel
	sp.update_burnt()
	check("a shop disappears once its building burns down", hidden and s0.node.visible)


## The station's practice yard: concrete in front of every bay, crossed straight in
## and out; nothing stands in the vehicles' way on it.
func _test_practice_yard(g, tl) -> void:
	var lanes_ok := true
	for k in g.station_bays.size():
		var y: Array[Vector2i] = g.bay_yard(k)
		if y.size() < 2 or not g.is_street(y[y.size() - 1] + g.STATION_DOOR):
			lanes_ok = false
	check("practice yard: two tiles of concrete in front of every bay, then the road", lanes_ok)
	var on_yard := []
	var things: Array = []
	for n in tl.get_children():
		things.append(n)
	for n in game.world.get_children():
		if n is OmniLight3D or (n is Node3D and n.has_meta("cell")):
			things.append(n)
	for n in things:
		if n is Node3D:
			var w: Vector3 = (n as Node3D).global_position
			var c: Vector2i = game.world_to_cell(w)
			# A vehicle crosses a yard tile along its middle (along X): keep 0.7 m clear of it.
			if g.yard_set.has(c) and absf(w.z - game.cell_to_world(c).z) < 0.7:
				on_yard.append("%s %s at %s" % [n.name, n.get_meta("sign", ""), c])
	check("nothing stands in the vehicles' way across the practice yard", on_yard.is_empty(), "%s" % [on_yard])


## A straight run of `n` lane tiles (no junctions), all with the same lane direction:
## [first tile, direction], or [] if the town has none.
## FIREGAME-47: one of our vehicles driving with its beacons off (coming home) pulls over
## for an ambulance with its beacons on and drives on once it has passed; with its own
## beacons on (an alarm) it never stops for it.
func _test_engine_gives_way(g, tr) -> void:
	var eng: Node3D = game.station_mgr.bay_vehicle(0)
	var lane: Array = _straight_lane(g, 7)
	check("an engine and a straight road to test giving way with", eng != null and not lane.is_empty())
	if eng == null or lane.is_empty():
		return
	var c0: Vector2i = lane[0]
	var d: Vector2i = lane[1]
	var keep := {"cell": eng.cell, "pos": eng.position, "path": eng.path.duplicate(), "trail": eng.trail.duplicate(),
		"returning": eng.returning, "home": eng.at_home, "lit": eng.light_bar.active, "rot": eng.rotation}
	var start: Vector2i = c0 + d * 2
	var place := func(lit: bool) -> void:
		eng.at_home = false
		eng.returning = not lit
		eng.light_bar.active = lit
		eng.yielding = false
		eng.cell = start
		eng.stepping_to = Vector2i(-1, -1)
		eng.blocked_for = 0.0
		eng.position = game.cell_to_world(start)
		eng.look_at(eng.position + Vector3(d.x, 0.0, d.y), Vector3.UP)
		eng.reset_trail(d)
		var p: Array[Vector2i] = []
		for k in range(3, 7):
			p.append(c0 + d * k)
		eng.path = p
	# City cars are set aside: the engine is put straight onto the lane, and one that happens to be there
	# would rightly hold it up.
	var cars: Array = tr.cars
	tr.cars = []
	# The ambulance on its run, close ahead in the same lane.
	var amb: Node3D = load("res://scripts/units/ambulance.gd").new()
	game.world.add_child(amb)
	amb.dispatch(game, game.hospital_bay(), null)
	game.ambulances.append(amb)
	amb.cell = start + d * 3
	amb.trail.clear()
	amb.path.assign([start + d * 4])
	amb.light_bar.active = true
	place.call(false)
	for i in 5:
		eng.advance(0.1)
	check("a returning engine pulls over for an ambulance with its beacons on",
		eng.yielding and not eng.in_traffic() and eng.cell == start and tr.emergency_near(eng))
	amb.light_bar.active = false  # past and gone
	var held: Vector3 = eng.position
	for i in 20:
		eng.advance(0.1)
	check("... and drives on once it has passed", not eng.yielding and eng.position.distance_to(held) > 0.1,
		"yielding %s, moved %.2f" % [eng.yielding, eng.position.distance_to(held)])
	amb.light_bar.active = true
	place.call(true)
	for i in 5:
		eng.advance(0.1)
	check("an engine on an alarm does not stop for an ambulance with beacons",
		not eng.yielding and (eng.cell != start or eng.position.distance_to(game.cell_to_world(start)) > 0.05))
	game.ambulances.erase(amb)
	amb.free()
	tr.cars = cars
	eng.cell = keep["cell"]
	eng.position = keep["pos"]
	eng.rotation = keep["rot"]
	eng.path.assign(keep["path"])
	eng.trail.assign(keep["trail"])
	eng.returning = keep["returning"]
	eng.at_home = keep["home"]
	eng.light_bar.active = keep["lit"]
	eng.yielding = false
	eng.stepping_to = Vector2i(-1, -1)
	eng.blocked_for = 0.0
	eng.snap_model()


func _straight_lane(g: FireGrid, n: int) -> Array:
	for i in g.mat.size():
		var c: Vector2i = g.cell_of(i)
		if not g.is_street(c) or g.is_junction(c):
			continue
		var d: Vector2i = g.lane_dir(c)
		if d == Vector2i.ZERO:
			continue
		var ok := true
		for k in n:
			var t: Vector2i = c + d * k
			if not g.in_bounds(t) or not g.is_street(t) or g.is_junction(t) or g.lane_dir(t) != d \
					or g.lot_set.has(t) or game.traffic.kerb_at.has(t):
				ok = false
				break
		if ok:
			return [c, d]
	return []


## Real scale (S2): every vehicle has a length; a vehicle longer than a tile also holds the
## tiles its tail covers, so nothing drives or parks into them; people on foot still pass
## its tail; every vehicle fits a station bay, under the door too.
func _vehicle_length_tests() -> void:
	var missing := []
	for t in D.VEHICLE_INFO:
		if not D.VEHICLE_SIZE.has(t):
			missing.append(t)
	check("every vehicle type has a real-scale size", missing.is_empty(), str(missing))
	var no_fit := []
	for id in D.VEHICLE_SIZE:
		if not D.fits_bay(id):
			no_fit.append(id)
	check("every vehicle fits a bay (7.5 deep) and under its door (3.5 m vehicle = 2.1 u)", no_fit.is_empty(), str(no_fit))
	var wide := []
	for id in D.VEHICLE_SIZE:
		if D.VEHICLE_SIZE[id][1] + 0.2 > D.BAY_DOOR_WIDTH and D.fits_bay(id):
			wide.append(id)
	check("every vehicle that fits a bay leaves 0.1 u at each side in the 1.8 u door", wide.is_empty(), str(wide))
	var amb_size := D.vehicle_size("ambulance")
	check("the ambulance fits a hospital bay: 3 tiles deep, under the door (2.55 u)",
		amb_size[0] + 2.0 * D.BAY_MARGIN <= 3.0 * game.TILE - 0.4 and amb_size[2] <= D.BAY_MAX_VEHICLE_HEIGHT)
	var hosp: Node3D = UnitKitScript.make("hospital", game.make_mat(Color.WHITE))
	var hbb: AABB = UnitKitScript.mesh_of(hosp).mesh.get_aabb()
	check("the hospital model is 6 x 8 u (3 x 4 tiles) and reaches its roof height, the lift house above it",
		hbb.size.x >= 6.0 and hbb.size.x < 7.2 and hbb.size.z >= 8.0 and hbb.size.z < 9.6 and hbb.end.y >= D.HOSPITAL_TOP + 1.8 and hbb.end.y < D.HOSPITAL_TOP + 3.2,
		"%s" % hbb)
	hosp.free()
	var tails := {}
	for id in ["engine", "engine_gtlf", "ladder", "engine_lf8", "engine_lf16", "carrier", "carrier_4x4", "carrier_mzf", "carrier_mtf", "ambulance", "car_sedan", "car_hatch"]:
		tails[id] = D.trail_tiles(D.vehicle_size(id)[0])
	check("tail tiles follow the length: GTLF and ladder truck 3, engines 2 (oldtimer 1), carrier, ambulance and cars 1",
		tails == {"engine": 2, "engine_gtlf": 3, "ladder": 3, "engine_lf8": 2, "engine_lf16": 1, "carrier": 1, "carrier_4x4": 1, "carrier_mzf": 1, "carrier_mtf": 1, "ambulance": 1,
			"car_sedan": 1, "car_hatch": 1}, str(tails))
	check("a person on foot holds no tail", D.trail_tiles(0.0) == 0)
	game.district = "square"
	game.city_seed = 1
	_quiet_start()
	var g: FireGrid = game.grid
	var tr = game.traffic
	for c in tr.cars.duplicate():  # an empty town: only the vehicles under test move
		tr.cars.erase(c)
		c.free()
	var run := _straight_lane(g, 6)
	check("the town has a straight lane of 6 tiles", not run.is_empty())
	if run.is_empty():
		return
	var start: Vector2i = run[0]
	var d: Vector2i = run[1]
	# An engine drives 4 tiles down the lane: its tail follows, two tiles behind it.
	var eng: Node3D = game.station_mgr.spawn_vehicle("engine")
	eng.at_home = false
	eng.cell = start
	eng.position = game.cell_to_world(start)
	eng.trail.clear()
	eng.path = [start + d, start + d * 2, start + d * 3, start + d * 4] as Array[Vector2i]
	run_until(func(): return eng.path.is_empty(), 10.0)
	check("a driven engine holds its tile and the two behind it",
		eng.cell == start + d * 4 and eng.trail == ([start + d * 3, start + d * 2] as Array[Vector2i]),
		"at %s trail %s" % [eng.cell, eng.trail])
	var car: Node3D = tr._new_car(start)
	check("a car may not drive into the engine's tail", game.tile_taken(start + d * 2, car))
	var van: Node3D = game.station_mgr.spawn_vehicle("carrier")
	var walker: Node3D = van.dropped
	check("a person on foot passes the engine's tail (sidewalk), but not the engine",
		walker != null and not game.tile_taken(start + d * 2, walker) and game.tile_taken(start + d * 4, walker))
	# A car following the engine stops behind its tail, not on it.
	car.cell = start
	car.position = game.cell_to_world(start)
	car.trail.clear()
	car._face(game.cell_to_world(start + d))
	car.start_trip([start + d, start + d * 2, start + d * 3, start + d * 4, start + d * 5] as Array[Vector2i], "exit")
	run_until(func(): return false, 6.0)
	check("a car queueing behind the engine stops short of its tail",
		not eng.covers(car.cell) and car.cell == start + d, "car at %s, engine %s" % [car.cell, eng.body_tiles()])
	tr.cars.erase(car)
	car.free()
	# Parked vehicles: another vehicle won't park on a parked engine's tail.
	eng.path.clear()
	check("another vehicle can't park on a parked engine's tail",
		game.vehicle_parked_at(start + d * 2, null, true) and not game.vehicle_parked_at(start + d * 2),
		"body %s" % [eng.body_tiles()])
	game.units.erase(eng)
	eng.free()
	# A car parked at the kerb covers the tile behind it: no second car parks there.
	var k: Dictionary = {}
	for kk in tr.kerbs:
		var ld: Vector2i = tr.lane_dir(kk.road)
		if tr.kerb_at.has(kk.road - ld) and g.is_street(kk.road - ld):
			k = kk
			break
	if not k.is_empty():
		var ld: Vector2i = tr.lane_dir(k.road)
		var a: Node3D = tr._new_car(k.road)
		a.park_now(k.road, ld)
		var b: Node3D = tr._new_car(k.road - ld)
		check("a car parked at the kerb covers the tile behind it", a.trail == ([k.road - ld] as Array[Vector2i]), str(a.trail))
		check("no second car parks on its tail", not tr.can_park(b, k.road - ld))
		for c in [a, b]:
			tr.cars.erase(c)
			c.free()
	# Back in its bay a vehicle holds no road.
	var e2: Node3D = game.station_mgr.spawn_vehicle("engine", 0)
	e2.trail = [Vector2i(1, 1)] as Array[Vector2i]
	game.on_unit_returned(e2)
	check("home in its bay, a vehicle's tail holds no road", e2.trail.is_empty())


## The farm's yard (farm_props.gd): what stands there, and that people still get everywhere on foot.
func _farm_yard_tests(town: String) -> void:
	var g: FireGrid = game.grid
	var yard: Node3D = game.farm_props
	var kinds: Array = yard.props.map(func(p: Dictionary) -> String: return p.kind)
	check("%s: the farm has a silo, a stack of hay, round bales and a trough" % town, ["silo", "hay_stack", "hay_round", "trough"].all(
		func(k: String) -> bool: return kinds.has(k)), str(kinds))
	var misplaced: Array = yard.props.filter(func(p: Dictionary) -> bool:
		var c: Vector2i = p.tile
		return g.mat[g.idx(c)] != D.Mat.YARD or not g.blocked_set.has(c) or g.water_at.has(c) or g.dirt_set.has(c) or game.vegetation.trees.has(c))
	check("%s: ... on open grass, closed to people walking" % town, misplaced.is_empty(), str(misplaced))
	var from: Vector2i = g.track_set.keys()[0]
	var open := func(c: Vector2i) -> bool: return g.bld[g.idx(c)] < 0 and not g.water_at.has(c)
	var cut_off := []
	for b: int in g.farm_buildings():
		if g.bfs_path(from, {game.doors[b][0]: true}, open).is_empty():
			cut_off.append(b)
	check("%s: ... and every farm door is reached on foot" % town, cut_off.is_empty(), str(cut_off))
	check("%s: ... and hoses reach every street tile and building they reached without it" % town,
		yard._reached().size() == yard._wet.size() and not yard._wet.is_empty(), "%d of %d" % [yard._reached().size(), yard._wet.size()])
	var box: Rect2i = yard.paddock
	check("%s: a paddock is fenced, with a gap" % town, box.size.x >= 3 and box.size.y >= 3
		and yard.fence_tiles.size() == 2 * (box.size.x + box.size.y) - 1, str(box))
	if yard.gate.is_empty():
		return
	var way: Array[Vector2i] = g.bfs_path(from, {box.position + box.size / 2: true}, open)
	var at := way.find(yard.gate[0])
	check("%s: ... people go in by the gap, not over the fence" % town, at > 0 and way[at - 1] == yard.gate[1]
		and way.filter(func(c: Vector2i) -> bool: return box.has_point(c))[0] == yard.gate[0], str(way.slice(-6)))
	var hay: Dictionary = yard.props[kinds.find("hay_round")]
	var i := g.idx(hay.tile)
	var fuel: float = g.fuel[i]
	g.fuel[i] = 0.0
	yard.update_burnt()
	check("%s: ... hay on a burnt tile is charred" % town, hay.burnt and hay.node.material_override != null and yard.props.filter(
		func(p: Dictionary) -> bool: return p.burnt).size() == 1)
	g.fuel[i] = fuel


## Real scale (S3): storeys are 3 m (1.8 u), taller than a person; only a few apartment
## blocks are tall enough to need the ladder truck, standing apart round the town; flames
## burst from the top storey's windows.
func _building_height_tests() -> void:
	check("a storey (1.8 u = 3 m) is taller than a person (1.08 u)", game.FLOOR_HEIGHT == 1.8 and game.FLOOR_HEIGHT > 1.08 + 0.5)
	for r in [["elm", 1], ["maple", 0], ["random", 11], ["random", 3], ["random", 8]]:
		game.district = r[0]
		game.city_seed = r[1]
		_quiet_start()
		var g: FireGrid = game.grid
		_farm_yard_tests("%s %d" % r)
		var tall: Array = []
		var blocks := 0
		var too_high := []
		for b in g.building_names.size():
			var tiles: Array = g.building_tiles[b]
			var st := 0
			for c in tiles:
				if not g.garage_set.has(c):
					st = game.tile_storeys[g.idx(c)]
			if g.building_is_house[b]:
				if st > 2:
					too_high.append(b)
				continue
			blocks += 1
			if st >= D.LADDER_STOREYS:
				var mid := Vector2.ZERO
				for c in tiles:
					mid += Vector2(c)
				tall.append(mid / tiles.size())
		if Districts.is_villages(r[0], r[1]):
			var high: Array = range(g.mat.size()).filter(func(i: int) -> bool: return g.bld[i] >= 0 and game.tile_storeys[i] > 2)
			check("%s %d: no building in a village has more than two floors" % r, high.is_empty() and blocks > 0, "%d tiles" % high.size())
			continue
		var cap := maxi(1, int(round(blocks * D.TALL_SHARE)))
		check("%s %d: only a few ladder-height blocks (%d of %d, at most %d)" % [r[0], r[1], tall.size(), blocks, cap],
			tall.size() >= 1 and tall.size() <= cap)
		var close := []
		for i in tall.size():
			for j in range(i + 1, tall.size()):
				var dd: Vector2 = tall[i] - tall[j]
				if maxf(absf(dd.x), absf(dd.y)) < D.TALL_MIN_GAP:
					close.append([tall[i], tall[j]])
		check("%s %d: tall blocks stand apart (%d tiles or more)" % [r[0], r[1], int(D.TALL_MIN_GAP)], close.is_empty(), str(close))
		check("%s %d: houses stay at 1-2 storeys" % [r[0], r[1]], too_high.is_empty(), str(too_high))
	# Flames out of the walls sit in the top storey's windows.
	var fv = game.fire_vis
	var bad := []
	for i in game.grid.mat.size():
		if game.grid.bld[i] < 0 or game.grid.garage_set.has(game.grid.cell_of(i)):
			continue
		var st: int = game.tile_storeys[i]
		var y: float = fv._window_y(i, game.tile_tops[i])
		if y < (st - 1) * game.FLOOR_HEIGHT or y > st * game.FLOOR_HEIGHT:
			bad.append([game.grid.cell_of(i), st, y])
	check("side flames come out of the top storey", bad.is_empty(), str(bad.slice(0, 4)))
	game.district = "square"
	game.city_seed = 1


## Rolling, steering wheels, body lean, brake and reversing lights (vehicle_motion.gd), and the
## wheel marks the shaders need on every vehicle model of the kit.
func _wheel_and_lean_tests() -> void:
	for id in ["engine", "engine_gtlf", "engine_lf8", "engine_lf16", "ladder", "crew_van", "carrier_4x4",
			"carrier_mzf", "carrier_mtf", "ambulance", "tow_truck", "car_sedan", "car_hatch"]:
		var m := UnitKitScript.make(id, StandardMaterial3D.new())
		var hubs := {}     # rounded hub place -> steers
		var reverse := 0
		var on_road := true
		for s in m.mesh.get_surface_count():
			var arr: Array = m.mesh.surface_get_arrays(s)
			if arr[Mesh.ARRAY_TEX_UV2] == null:
				continue
			for i in arr[Mesh.ARRAY_VERTEX].size():
				var uv: Vector2 = arr[Mesh.ARRAY_TEX_UV][i]
				var uv2: Vector2 = arr[Mesh.ARRAY_TEX_UV2][i]
				if uv2.y > 2.5:
					reverse += 1
				elif uv2.y > 0.5:
					hubs[Vector2(snappedf(uv2.x, 0.05), snappedf(uv.x, 0.05))] = uv2.y > 1.5
					var v: Vector3 = arr[Mesh.ARRAY_VERTEX][i]
					on_road = on_road and Vector2(v.z - uv.x, v.y - uv.y).length() <= uv.y + 0.02
		var wheels: int = 6 if id in ["engine", "engine_gtlf", "ladder", "tow_truck"] else 4
		check("%s: every wheel rolls, the front pair steers, it has reversing lights" % id,
			hubs.size() == wheels and hubs.values().count(true) == 2 and reverse > 0 and on_road,
			"%d wheels, %d steer" % [hubs.size(), hubs.values().count(true)])
		m.free()
	var holder := Node3D.new()
	root.add_child(holder)
	var body := UnitKitScript.make("car_sedan", StandardMaterial3D.new())
	holder.add_child(body)
	var mo = load("res://scripts/fx/vehicle_motion.gd").new()
	var go := func(speed: float, turn: float, secs: float, waiting: bool) -> Vector2:
		var low := Vector2.ZERO  # lowest pitch, lowest roll on the way
		for i in int(secs / DT):
			holder.rotation.y += turn * DT
			holder.position += -holder.global_transform.basis.z * speed * DT
			body.position.y = 0.0
			mo.follow(body, DT, waiting)
			low = low.min(Vector2(mo.pitch, mo.roll))
		return low
	go.call(0.0, 0.0, 0.2, true)
	go.call(5.0, 0.0, 2.0, true)
	check("driving straight: wheels roll as far as it drives, body level, no brake lights", absf(mo.travel - 10.0) < 0.3
		and absf(mo.steer) < 0.01 and absf(mo.pitch) < 0.002 and not mo.braking and not mo.reversing, "travel %.2f" % mo.travel)
	var low: Vector2 = go.call(5.0, 1.5, 0.8, true)
	check("a left turn: front wheels to the left, body leans out to the right", mo.steer > 0.1 and low.y < -0.005,
		"steer %.2f roll %.3f" % [mo.steer, low.y])
	go.call(5.0, 0.0, 1.5, true)
	low = go.call(0.0, 0.0, 0.3, true)
	check("braking: the nose dips and the brake lights come on", low.x < -0.005 and mo.braking, "pitch %.3f" % low.x)
	go.call(0.0, 0.0, 3.0, true)
	check("waiting in traffic: brake lights stay on, body level again", mo.braking and mo.pitch == 0.0 and mo.roll == 0.0)
	go.call(0.0, 0.0, 1.0, false)
	check("parked: brake lights off", not mo.braking)
	go.call(-2.0, 0.0, 0.5, true)
	check("reversing: the reversing lights are on", mo.reversing and mo._sent.reverse == 1.0)
	holder.free()

