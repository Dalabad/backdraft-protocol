extends "res://tests/test_base.gd"
## Fire station, practice yard, save slots, career stars and debug.

const Settings = preload("res://scripts/core/settings.gd")


func _station_tests() -> void:
	game.station_mgr.reset_station()
	_quiet_start()
	var g: FireGrid = game.grid
	check("station starts with 2 bays: an engine and a troop carrier", game.station_mgr.bays_built() == 2
		and game.station_vehicles == ["engine", "carrier"] and game.station.built_count() == 2)
	check("station has room for %d bays" % D.MAX_BAYS, g.station_bays.size() == D.MAX_BAYS, "%d" % g.station_bays.size())
	var eng: Node3D = game.station_mgr.bay_vehicle(0)
	var car: Node3D = game.station_mgr.bay_vehicle(1)
	check("engine parked in bay 1, carrier in bay 2, both facing out", eng != null and car != null
		and eng.at_home and eng.cell == g.station_bays[0] and car.at_home and car.cell == g.station_bays[1]
		and _facing(eng).dot(Vector3(1, 0, 0)) > 0.99 and _facing(car).dot(Vector3(1, 0, 0)) > 0.99)
	check("carrier has its crew on board", car != null and car.loaded and car.crew != null and car.crew.riding == car)
	check("unbuilt bays are closed construction sites", g.closed_set.has(g.station_bays[2]) and game.station.bays[2].site != null
		and not g.step_ok(g.bay_apron(2), g.bay_apron(2) - g.STATION_DOOR))
	check("doors shut while nothing moves", game.station.door_amount(0) == 0.0 and game.station.door_amount(1) == 0.0)
	_bay_beam_tests(eng, car)
	check("bay keys select the vehicle", (func():
		game.station_mgr.select_bay(0)
		return game.selected == eng).call())
	game.focus_camera(eng.position + Vector3(20, 0, 20))
	game.station_mgr._last_bay_tap = -1
	game.station_mgr.select_bay(0)
	var cam_before: Vector3 = game.cam_target
	game.station_mgr.select_bay(0)
	check("double tap on the vehicle's card moves the camera to it", game.selected == eng
		and Vector2(game.cam_target.x - eng.position.x, game.cam_target.z - eng.position.z).length() < 0.01
		and cam_before.distance_to(game.cam_target) > 5.0, "cam %s eng %s" % [game.cam_target, eng.position])
	game.station_mgr._last_bay_tap = -1
	check("no buying units: the old shop is gone", not game.has_method("try_spawn_unit") and not game.has_method("try_place_tower"))
	_beacon_tests()
	_audio_tests()

	# From any road tile, the way home crosses the road in front of the bay (never the yard swing),
	# and its last steps are the straight run down the near lane, then across.
	var turn: Vector2i = g.bay_turn(0)
	var keep_cell: Vector2i = eng.cell
	var bad: Array = []
	var checked := 0
	if turn.x >= 0:
		for y in g.h:
			for x in g.w:
				var t := Vector2i(x, y)
				if not g.is_street(t) or g.station_set.has(t) or g.yard_set.has(t) or t == turn \
						or maxi(absi(x - turn.x), absi(y - turn.y)) > 8:
					continue  # (near the bay: that is where the odd cases are)
				eng.cell = t
				var hp: Array[Vector2i] = eng.home_route()
				checked += 1
				var n := hp.size()
				if n < 1 or hp[n - 1] != turn or (n >= 2 and hp[n - 2] != g.bay_mouth(0)) or (n == 1 and t != g.bay_mouth(0)):
					bad.append("%s: %s" % [t, hp.slice(maxi(0, n - 3))])
	eng.cell = keep_cell
	check("from every road tile the way home ends across the road in front of the bay", turn.x >= 0 and checked > 60 and bad.is_empty(),
		"%d of %d bad, e.g. %s" % [bad.size(), checked, bad.slice(0, 3)])

	# Out of the bay: the door rolls up first, then the engine drives out.
	var dest: Vector2i = game.park_spot(Vector2i(30, 21), eng._park_ok, eng)  # (it keeps the junction there free)
	check("engine accepts a job from its bay", eng.order_move(dest) and not eng.at_home)
	var waited := [false]
	run_until(func():
		waited[0] = waited[0] or (eng.cell == g.station_bays[0] and game.station.door_amount(0) < 1.0)
		return eng.cell != g.station_bays[0], 10.0)
	check("engine waits for the roller door before leaving", waited[0] and game.station.door_amount(0) >= 1.0)
	check("engine reaches the job", run_until(func(): return eng.cell == dest and eng.path.is_empty(), 60.0), "at %s" % eng.cell)
	check("door rolls down again behind it", run_until(func(): return game.station.door_amount(0) == 0.0, 10.0))

	# Home: across the road from its bay it turns into the opposite lane, nose out, tail to
	# the door, then backs straight in (no swinging round on the yard).
	var reversed := [false]
	var deepest := [INF]  # how far back (west) its body ever goes
	var start := ["", Vector2i(-1, -1), 0.0]  # where backing started, and how it faced
	check("R: engine heads back to its bay", eng.order_return())
	var home := run_until(func():
		if eng.backing > 0 and start[0] == "":
			start[0] = "set"
			start[1] = eng.cell
			start[2] = _facing(eng).dot(Vector3(1, 0, 0))
		deepest[0] = minf(deepest[0], eng.model.global_position.x)  # (the bay axis is +X: the door is east)
		if eng.backing == 2 and not eng.path.is_empty():
			var mv: Vector3 = game.cell_to_world(eng.path[0]) - eng.position
			reversed[0] = reversed[0] or (mv.length() > 0.1 and _facing(eng).dot(mv.normalized()) < -0.9)
		return eng.at_home, 90.0)
	check("engine backs into its own bay (nose out) and stays", home and reversed[0] and eng.cell == g.station_bays[0]
		and game.units.has(eng) and _facing(eng).dot(Vector3(1, 0, 0)) > 0.99, "at %s" % eng.cell)
	run_until(func(): return false, 1.0)
	check("it backs in only as far as its parking position (no too deep, then forward)",
		eng.model.global_position.x - deepest[0] < 0.05, "%.2f u too deep" % (eng.model.global_position.x - deepest[0]))
	check("it turned through the opposite lane and faced out before backing (no swing on the yard)",
		g.bay_turn(0).x >= 0 and start[1] == g.bay_turn(0) and start[2] > 0.99, "started at %s (turn %s), facing %.2f" % [start[1], g.bay_turn(0), start[2]])
	check("no parking across the road from a bay", game.traffic.no_stop.has(g.bay_turn(0)))
	check("door rolls down once it is parked", run_until(func(): return game.station.door_amount(0) == 0.0, 10.0))
	eng.order_move(dest)
	run_until(func(): return eng.cell == dest and eng.path.is_empty(), 60.0)
	eng.order_return()
	run_until(func(): return eng.backing == 2 and g.station_set.has(eng.cell), 90.0)
	check("an order while it backs in: it drives straight out again", eng.backing == 2 and eng.order_move(dest)
		and eng.backing == 0 and run_until(func(): return eng.cell == dest and eng.path.is_empty(), 60.0), "at %s" % eng.cell)
	eng.order_return()
	run_until(func(): return eng.at_home, 90.0)
	check("engine leaves again forwards", eng.order_move(dest) and run_until(func(): return eng.cell != g.station_bays[0], 10.0)
		and _facing(eng).dot(Vector3(1, 0, 0)) > 0.9)
	eng.order_return()
	run_until(func(): return eng.at_home, 90.0)

	# Carrier: drive the crew out, crew gets back in, everyone backs into bay 2.
	var spot := Vector2i(11, 5)
	check("carrier drives its crew out", car.order_move(spot)
		and run_until(func(): return car.crew == null and car.st == car.St.PARKED, 90.0))
	var crew: Node3D = car.dropped
	run_until(func(): return crew.path.is_empty(), 20.0)
	car.sync_helmets()
	check("the crew's helmets leave the carrier's windows when they get out", car.helmets != null and not car.helmets.visible)
	check("R on the carrier calls its crew back in, then it backs into its bay", car.order_return()
		and run_until(func(): return car.at_home and car.loaded, 150.0) and car.cell == g.station_bays[1] and crew.riding == car,
		"carrier at %s st %d loaded %s" % [car.cell, car.st, car.loaded])
	car.sync_helmets()
	check("... and are back in the windows once aboard", car.helmets.visible and car.helmets.get_parent() == car.model)

	# Growing the station mid-mission: pay, wait, then buy a vehicle for it.
	game.money = 400.0
	check("can't build a bay without the money", not game.station_mgr.build_bay() and game.station_mgr.bays_built() == 2)
	game.money = 2000.0
	check("bay 3 construction starts", game.station_mgr.build_bay() and game.station_mgr.bay_building(2) and game.money == 2000.0 - D.BAY_COSTS[2])
	check("only one bay goes up at a time", game.station_mgr.next_bay_cost() < 0 and not game.station_mgr.build_bay())
	run_until(func(): return false, D.BAY_BUILD_TIME * 0.5)
	check("bay is half built", game.station_mgr.bay_building(2) and absf(game.station.bays[2].module.scale.y - 0.5) < 0.1)
	var rising_walls := 0
	var rising_ok := true
	for key in game.station.dividers:
		var dv: Dictionary = game.station.dividers[key]
		if (dv.rising as Array).has(2):
			rising_walls += 1
			rising_ok = rising_ok and dv.kind == "wall" and absf((dv.node as Node3D).scale.y - 0.5) < 0.1
	check("the bay under construction has its outside wall, rising with it", rising_walls >= 1 and rising_ok, "%d walls" % rising_walls)
	# The wall bay 3 shares with a built neighbour stays full height until bay 3 is done.
	var shared_ok := true
	var shared_walls := 0
	for sgn in [-1.0, 1.0]:
		var sp: Vector3 = game.station.bay_center(2) + Vector3(0, 0, sgn * game.TILE * 0.5)
		var dv: Dictionary = game.station.dividers.get(Vector3i(roundi(sp.x * 100.0), 0, roundi(sp.z * 100.0)), {})
		if not dv.is_empty() and (dv.rising as Array).is_empty():
			shared_walls += 1
			shared_ok = shared_ok and dv.kind == "wall" and (dv.node as Node3D).scale.is_equal_approx(Vector3.ONE)
	check("the wall shared with a built bay stands full height during construction", shared_walls >= 1 and shared_ok, "%d shared" % shared_walls)
	check("bay 3 done after the build time", run_until(func(): return game.station_mgr.bays_built() == 3, D.BAY_BUILD_TIME)
		and not g.closed_set.has(g.station_bays[2]) and game.station.bays[2].site == null and game.station.bays[2].door != null)
	var all_full := true
	for key in game.station.dividers:
		all_full = all_full and (game.station.dividers[key].node as Node3D).scale.is_equal_approx(Vector3.ONE)
	check("every side wall and column stands full height once built", all_full)
	check("new bay is empty until a vehicle is bought", game.station_vehicles[2] == "" and game.station_mgr.bay_vehicle(2) == null)
	check("buy an engine for bay 3: delivered into the bay", game.station_mgr.buy_vehicle(2, "engine") and game.station_mgr.bay_vehicle(2) != null
		and game.station_mgr.bay_vehicle(2).cell == g.station_bays[2] and game.station_mgr.bay_vehicle(2).at_home)
	check("a full bay can't take another vehicle", not game.station_mgr.buy_vehicle(2, "carrier"))
	var e3: Node3D = game.station_mgr.bay_vehicle(2)
	check("bay 3 engine rolls out through its own door", e3.order_move(dest)
		and run_until(func(): return e3.cell == g.bay_apron(2) or e3.cell == dest, 20.0))
	e3.order_return()
	check("and backs into bay 3", run_until(func(): return e3.at_home, 90.0) and e3.cell == g.station_bays[2], "at %s" % e3.cell)
	game.station_mgr.build_bay()
	check("bays 3 and 4 standing: second office storey goes up", run_until(func(): return game.station_mgr.bays_built() == 4, D.BAY_BUILD_TIME + 1.0)
		and game.station.annex != null)

	# The bank carries over: what is left at the end is there next mission.
	game.money = 1234.0
	game._end_mission(true, "test")
	check("money left goes to the bank", game.bank == 1234)
	game.start_mission(1, 5)
	check("a new shift brings the game sounds back", not game.audio.shift_over and game.audio.game_bus_muted() == game.audio.muted)
	check("next mission starts with the bank and the bigger station", int(game.money) == 1234 and game.station_mgr.bays_built() == 4
		and game.station_mgr.bay_vehicle(2) != null and game.station.annex != null)
	# Between missions: bays are built at once, vehicles bought and sold.
	game.set_menu_state()
	game.bank = 5000
	check("between missions a bay is built at once", game.station_mgr.build_bay() and game.station_mgr.bays_built() == 5 and game.bank == 5000 - D.BAY_COSTS[4])
	check("buy a carrier for it", game.station_mgr.buy_vehicle(4, "carrier") and game.station_vehicles[4] == "carrier")
	var bank0: int = game.bank
	check("sell it back for half", game.station_mgr.sell_vehicle(4) and game.bank == bank0 + int(D.VEHICLE_INFO["carrier"].cost * D.VEHICLE_RESALE))
	check("station is complete at %d bays" % D.MAX_BAYS, game.station_mgr.next_bay_cost() < 0)
	game.station_mgr.reset_station()
	check("start over: two bays again", game.station_mgr.bays_built() == 2 and game.bank == D.START_BANK)

	_crew_tests()
	_crew_job_tests()
	_engine_type_tests()
	_horse_carriage_tests()
	_carrier_type_tests()
	_bay_fit_tests()
	_alarms_left_tests()
	_ladder_test_map_reach()


## Kit-mesh vertices of the lamp parts within 3 cm of box [lo, hi]: their AABB.
func _lamp_aabb(mesh: Mesh, lo: Vector3, hi: Vector3) -> AABB:
	var out := AABB()
	var first := true
	for s in mesh.get_surface_count():
		var mat := mesh.surface_get_material(s)
		if mat == null or not (mat.resource_name in ["light", "ems", "amber"]):
			continue
		for v: Vector3 in mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
			if v.clamp(lo, hi).distance_to(v) > 0.03:
				continue
			if first:
				out = AABB(v, Vector3.ZERO)
				first = false
			else:
				out = out.expand(v)
	return out


## The ladder truck: the suite's second half (station2).
func _ladder_tests() -> void:
	_ladder_truck_tests()
	_ladder_job_tests()
	_ladder_inside_tests()
	_ladder_beside_tests()
	_ladder_spot_tests()
	_ladder_fire_tests()
	_ladder_manual_tests()
	_ladder_difficulty_tests()


## Sound: every sound has its files, nothing plays with fx off, loops follow state.
func _audio_tests() -> void:
	var Sounds = load("res://scripts/audio/sounds.gd")
	var bad: Array[String] = []
	for n in Sounds.GAIN:
		var takes: Array = Sounds.takes(n)
		if takes.size() != Sounds.VARIANTS.get(n, 1) or takes.any(func(s): return s == null or s.get_length() < 0.03 or s.loop != (n in Sounds.LOOPS)):
			bad.append(n)
	check("every sound has all its takes; the loops loop and the rest play once", bad.is_empty(), str(bad))
	var named: Array = Sounds.LOOPS + Sounds.VARIANTS.keys() + D.ERA_SIREN.values() + D.STATION_STYLES.values().map(func(s): return s.alarm)
	check("every sound named in the game data exists", named.all(func(n): return Sounds.GAIN.has(n)), str(named))
	check("old stations ring a bell for a call, modern ones sound a gong", D.STATION_STYLES.old_brick.alarm == "alarm_bell"
		and D.STATION_STYLES.village.alarm == "alarm_bell" and D.STATION_STYLES.today.alarm == "alarm_gong" and D.STATION_STYLES.modern.alarm == "alarm_gong")
	check("the rain recording loops", game.audio.RAIN.loop and game.audio.RAIN.get_length() > 30.0)
	var au = game.audio
	check("with fx off no players are made", au.pool.is_empty() and au.get_children() == [au.music]
		and au.music.get_child_count() == 0 and not au.enabled)
	var eng: Node3D = game.station_mgr.bay_vehicle(0)
	var was: bool = eng.light_bar.active
	eng.path = [eng.cell + Vector2i(1, 0)] as Array[Vector2i]
	eng.light_bar.active = true
	au.update(0.0)
	check("siren sounds while the beacons are on and it moves", "siren" in au.active_loops() and "diesel" in au.active_loops())
	eng.light_bar.active = false
	au.update(0.0)
	check("siren stops with the beacons", not ("siren" in au.active_loops()))
	# Each vehicle age has its own siren: the 1990s engine air horns, the oldtimers a bell.
	var vt0: String = eng.vtype
	eng.light_bar.active = true
	var by_age := {}
	for vt in ["engine", "engine_lf8", "engine_lf16", "carrier_mtf", "engine_horse"]:
		eng.vtype = vt
		au.update(0.0)
		var on: Array = au.active_loops().filter(func(n): return n in D.ERA_SIREN.values())
		by_age[vt] = str(on[0]) if on.size() == 1 else str(on)  # exactly one siren, the vehicle's own
	check("siren by age: electronic today, air horns on the 1990s engine, a bell on the oldtimers",
		by_age["engine"] == "siren" and by_age["engine_lf8"] == "siren_horn" and by_age["engine_lf16"] == "siren_bell"
		and by_age["carrier_mtf"] == "siren_bell" and by_age["engine_horse"] == "hand_bell", str(by_age))
	eng.vtype = vt0
	var demo0: bool = game.demo
	game.demo = true
	au.update(0.0)
	check("no siren in the city behind the main menu", au.active_loops().filter(func(n): return n in D.ERA_SIREN.values()).is_empty())
	game.demo = demo0
	eng.light_bar.active = false
	au.update(0.0)
	eng.path.clear()
	eng.light_bar.active = was
	au.update(0.0)
	check("engine quiet in its bay", not ("diesel" in au.active_loops()))
	var zoom0: float = game.cam_zoom
	game.cam_zoom = game.view.CAM_ZOOM_MIN
	var close_up: float = au.closeness()
	game.cam_zoom = game.view.CAM_ZOOM_MAX
	check("zoomed out the street and the fires are far quieter than close up", is_equal_approx(close_up, 1.0) and au.closeness() < 0.3,
		"%.2f %.2f" % [close_up, au.closeness()])
	game.cam_zoom = zoom0
	au.played.clear()  # (the log is capped: once full it does not grow)
	var out_there: Vector2i = game.grid.station_bays[0] + Vector2i(3, 0)
	game.on_victim_saved(game.spawn_victim(0, out_there), false)
	check("someone who walks out alone plays no fanfare", not "saved" in au.played, str(au.played))
	game.on_victim_saved(game.spawn_victim(0, out_there), true)
	check("someone a crew has saved plays it", "saved" in au.played, str(au.played))
	# Placed sounds: never louder than their level up close, and some carry further.
	var p3: AudioStreamPlayer3D = au._player3d()
	au._set_level(p3, "crash", -3.0)
	var reach: float = p3.unit_size
	check("a placed sound is loudest within its reach and silent far off", is_equal_approx(p3.max_db, Sounds.gain("crash") - 3.0)
		and is_equal_approx(p3.volume_db, p3.max_db) and p3.max_distance > reach)
	au._set_level(p3, "alarm_bell", 0.0)
	check("... the station's alarm carries further", p3.unit_size > reach and au.REACH_FAR.keys().all(func(n): return Sounds.GAIN.has(n)))
	check("... and so does every siren", D.ERA_SIREN.values().all(func(n): return au.REACH_FAR.get(n, 0.0) > reach))
	p3.free()
	var log_was = game.settings.get_value("radio_log")
	game.settings.set_value("radio_log", Settings.RadioLog.MENU)
	game.hud.close_log()
	for open in [false, true]:
		if open:
			game.hud.toggle_log()
		au.played.clear()
		au._radio_ms = -100000  # the blip is due
		game.callout("sound check")
		check("the radio %s with the log %s" % ["blips" if open else "is silent", "open" if open else "closed"],
			("radio" in au.played) == open, str(au.played))
	game.hud.close_log()
	game.settings.set_value("radio_log", log_was)
	var b := Button.new()
	game.hud.root.add_child(b)
	au.played.clear()
	b.pressed.emit()
	check("every button clicks", au.played == ["ui"], str(au.played))
	b.free()
	# People in danger: a call while they wait, coughs once they are hurt, one voice at a time.
	var v: Node3D = game.spawn_victim(VictimScript.Kind.TRAPPED, out_there)
	for hurt in [false, true]:
		v.hurt = hurt
		au.played.clear()
		var heard := 0
		for i in 600:  # a minute
			au._voice_left = 0.0
			v._speak(0.1)
		heard = au.played.size()
		check("someone %s %s now and then" % ["hurt" if hurt else "waiting for help", "coughs" if hurt else "calls"],
			heard >= 3 and heard <= 8 and au.played.all(func(n): return n == ("cough" if hurt else "help_call")), str(au.played))
	au.played.clear()
	au._voice_left = 0.0
	check("two people are not heard at the same moment", au.voice("cough", v.position) and not au.voice("cough", v.position))
	game.victims.erase(v)
	v.free()
	var m0: bool = au.muted
	game.toggle_mute()
	game.hud.refresh()
	check("M mutes, and the Sound button says so", au.muted != m0 and game.hud.mute_button.text.begins_with("Muted" if au.muted else "Sound"))
	game.toggle_mute()


## Light bars sit on the lamps baked into the kit models, and both lamps flash; the older vehicles'
## turning lamps sit on the kit's round domes, and every lamp lights up within one cycle or turn.
func _beacon_tests() -> void:
	var Beacons = load("res://scripts/fx/beacons.gd")
	for pair in [["engine", "engine"], ["engine", "engine_gtlf"], ["engine", "engine_lf8"], ["engine", "engine_lf16"],
			["crew_van", "carrier"], ["crew_van", "carrier_4x4"], ["crew_van", "carrier_mzf"], ["crew_van", "carrier_mtf"],
			["ambulance", "ambulance"], ["tow_truck", "tow_truck"]]:
		var name: String = pair[0]  # whose lamp boxes (Beacons.LAMPS key) the bar uses
		var sid: String = pair[1]  # the real-scale model it sits on (D.VEHICLE_STRETCH key)
		var mid: String = sid if name == "engine" else (str(D.VEHICLE_INFO[sid].model) if name == "crew_van" else name)
		var model := UnitKitScript.make(mid, StandardMaterial3D.new())
		var bar: Node3D = Beacons.new()
		bar.setup(model, name, sid)
		var domes: Array = Beacons.DOMES.get(sid, []) if bar.turn > 0.0 else []
		var worst := 0.0 if bar.beacons.size() == (domes.size() if bar.turn > 0.0 else 2) else 9.0
		for k in bar.beacons.size():
			var kit: AABB
			if domes.is_empty():
				var box: Array = Beacons.LAMPS[name]
				kit = _lamp_aabb(model.mesh, D.vehicle_point(sid, box[k * 2]), D.vehicle_point(sid, box[k * 2 + 1]))
			else:
				var dome: Array = domes[k]
				var half := Vector3(dome[1], float(dome[3]) * 0.5, dome[1])
				kit = _lamp_aabb(model.mesh, dome[0] - half, dome[0] + half)
			var d: float = (bar.beacons[k] as MeshInstance3D).position.distance_to(kit.get_center()) if kit.size != Vector3.ZERO else 9.0
			worst = maxf(worst, d)
		check("%s: every lamp within 2 cm of the kit's lamp or dome" % sid, worst <= 0.02, "%.3f m" % worst)
		var period: float = bar.turn if bar.turn > 0.0 else Beacons.CYCLE
		var seen := []
		seen.resize(bar.beacons.size())
		seen.fill(false)
		for i in 16:
			var lit: Array = bar.lit_at(i * period / 16.0)
			for k in lit.size():
				seen[k] = seen[k] or lit[k]
		check("%s: every lamp lights up within one cycle" % sid, not seen.is_empty() and not (false in seen))
		model.free()
	# Lights by vehicle age: today's LED bar flashes red and blue; the 1990s engine's two blue domes
	# turn half a turn apart; an oldtimer's one blue dome turns slower. A spot light turns with each.
	var styles := {}
	for pair in [["engine", "engine"], ["engine", "engine_lf8"], ["engine", "engine_lf16"], ["crew_van", "carrier_mtf"]]:
		var host := Node3D.new()
		root.add_child(host)
		var bar: Node3D = Beacons.new()
		bar.setup(host, pair[0], pair[1])
		var cols := []
		for m in bar.mats:
			cols.append((m[0] as StandardMaterial3D).emission)
		var spins := false
		if bar.turn > 0.0:
			bar.flash(0.0)
			var a0: float = (bar.lights[0] as SpotLight3D).rotation.y
			bar.flash(bar.turn * 0.25)
			spins = absf(angle_difference(a0, (bar.lights[0] as SpotLight3D).rotation.y)) > 1.0
		styles[pair[1]] = {"era": bar.era, "lamps": bar.beacons.size(), "turn": bar.turn, "cols": cols, "spins": spins,
			"spot": bar.lights.all(func(l): return l is SpotLight3D)}
		host.free()
	var e: Dictionary = styles["engine"]
	check("lights by age: today's engine flashes its red/blue LED bar", e.era == "modern" and e.turn == 0.0
		and e.cols == [Beacons.RED, Beacons.BLUE] and not e.spot, str(e))
	var n: Dictionary = styles["engine_lf8"]
	check("lights by age: the 1990s engine turns two blue domes with a spot beam each", n.era == "1990s" and n.lamps == 2
		and n.cols == [Beacons.BLUE, Beacons.BLUE] and n.spot and n.spins, str(n))
	var o1: Dictionary = styles["engine_lf16"]
	var o2: Dictionary = styles["carrier_mtf"]
	check("lights by age: the oldtimers turn one blue dome, slower than the 1990s pair", o1.era == "oldtimer" and o2.era == "oldtimer"
		and o1.lamps == 1 and o2.lamps == 1 and o1.cols == [Beacons.BLUE] and o1.spins and o2.spins
		and o1.turn > n.turn, "%s / %s" % [o1, o2])
	var eng: Node3D = game.station_mgr.bay_vehicle(0)
	check("engine light bar rides on the model (turns with it)", eng != null and eng.light_bar.get_parent() == eng.model)
	var tow: Node3D = game.traffic._new_car(game.grid.station_bays[0] + Vector2i(3, 0), "tow_truck")
	tow.service = true
	tow.st = tow.St.WORKING
	tow.advance(0.0)
	var amber: bool = tow.light_bar != null and (tow.light_bar.mats[0][0] as StandardMaterial3D).emission == Beacons.AMBER \
		and (tow.light_bar.mats[1][0] as StandardMaterial3D).emission == Beacons.AMBER
	check("tow truck has an amber light bar, flashing while it hooks up", amber and tow.light_bar.active)
	tow.st = tow.St.DRIVING
	tow.end_kind = "exit"
	tow.advance(0.0)
	check("tow truck beacons off when it leaves", not tow.light_bar.active)
	game.traffic.cars.erase(tow)
	tow.free()


## Crews belong to vehicles: two on an engine, one flexible crew on a troop carrier.
## No vehicle leaves its crews behind.
func _crew_tests() -> void:
	game.station_mgr.reset_station()
	_quiet_start()
	var g: FireGrid = game.grid
	var eng: Node3D = game.station_mgr.bay_vehicle(0)
	var car: Node3D = game.station_mgr.bay_vehicle(1)
	check("engine carries an attack crew", eng.attack != null and eng.attack.riding == eng and not eng.attack.visible
		and game.units.has(eng.attack))
	check("engines start on Water", eng.agent == D.Agent.WATER)
	# The stream leaves a nozzle held in a firefighter's hands (kit: front hands at hip height).
	var ac: Node3D = eng.attack
	var tip_a: Vector3 = ac.to_local(ac.nozzle_tip())
	check("attack crew holds a hose with the nozzle in the front hands", ac.hose != null and ac.hose.get_child_count() > 0
		and absf(tip_a.y - 0.6) < 0.08 and tip_a.z < -0.6 and tip_a.z > -0.85, "tip %s" % tip_a)
	var hcrew: Node3D = HoseCrewScript.new()
	game.world.add_child(hcrew)
	hcrew.setup(game, Vector2i(11, 7))
	hcrew.hose.scale = Vector3.ONE  # laid out, as when spraying
	var tip_h: Vector3 = hcrew.to_local(hcrew.nozzle_tip())
	check("hose crew: nozzle tip at the operator's hands", absf(tip_h.y - 0.6) < 0.08 and tip_h.z < -0.8 and tip_h.z > -1.0, "tip %s" % tip_h)
	hcrew.queue_free()
	game.station_mgr.select_bay(0)
	game.station_mgr.cycle_agent()
	check("C switches the selected engine's agent", eng.agent == D.Agent.FOAM)
	game.station_mgr.cycle_agent()
	game.station_mgr.cycle_agent()
	check("... round to Water again", eng.agent == D.Agent.WATER)
	# A normal fire next to a spot with a hydrant in hose reach.
	var spot := Vector2i(11, 7)
	var fire_c := Vector2i(-1, -1)
	for bt in g.building_tiles[g.bld[g.idx(Vector2i(11, 4))]]:
		if fire_c.x < 0 or Vector2(bt - spot).length() < Vector2(fire_c - spot).length():
			fire_c = bt
	# The block's own hazard (random per town) decides how fire spreading back into it
	# burns: keep it a normal fire, so water stays the right agent all the way.
	g.building_hazard[g.bld[g.idx(fire_c)]] = D.Fire.NORMAL
	for bt in g.building_tiles[g.bld[g.idx(fire_c)]]:
		g.ignite(bt, D.Fire.NORMAL, 0.8, false, true, true)  # a whole house: outlasts the tank
	eng.sync_reel()
	check("engine carries its hose reel on the back while the crews are aboard", eng.reel != null and eng.reel.visible
		and eng.reel.get_parent() == eng.model)
	check("engine sent to the fire, beacons on", eng.order_move(spot) and eng.light_bar.active)
	check("parked on scene, the attack crew gets out onto the fire", run_until(func():
		return eng.cell == spot and eng.attack.is_out() and eng.attack.path.is_empty(), 60.0)
		and eng.attack.visible and eng.attack.cell != eng.cell
		and g.find_target(eng.attack.cell, D.HANDLINE_RANGE).x >= 0, "attack at %s" % eng.attack.cell)
	eng.sync_reel()
	check("... and the hose reel is gone from the engine's back", not eng.reel.visible)
	# People on foot walk round a parked vehicle; only their own is walked into (the goal).
	check("a parked engine holds its tile for people on foot, but not for its own crew",
		game.vehicle_parked_at(eng.cell) and not game.vehicle_parked_at(eng.cell, eng))
	var walker: Node3D = HoseCrewScript.new()
	game.world.add_child(walker)
	var crossed := ""
	for d in g.DIRS:
		var from: Vector2i = eng.cell - d * 2
		var to: Vector2i = eng.cell + d * 2
		if not (g.in_bounds(from) and g.in_bounds(to)):
			continue
		walker.setup(game, from)
		var plain: Array[Vector2i] = g.bfs_path(from, {to: true}, func(c): return walker.passable(c) or c == eng.cell)
		var detour: Array[Vector2i] = g.bfs_path(from, {to: true}, func(c): return walker.passable(c) and c != eng.cell)
		if plain.is_empty() or detour.is_empty() or not walker.passable(from) or not walker.passable(to):
			continue
		var r: Array[Vector2i] = walker._route({to: true})
		crossed = "through" if r.has(eng.cell) else "round"
		var into: Array[Vector2i] = walker._route({eng.cell: true})
		check("a crew on foot can still walk into a vehicle when it is where they are going",
			not into.is_empty() and into[into.size() - 1] == eng.cell)
		break
	check("a crew on foot walks round a parked engine, not through it", crossed == "round", crossed)
	walker.queue_free()
	var under := [0]  # samples with a crew inside the engine's body
	var watch := func() -> void:
		var body: Rect2 = eng.walk_box().grow(-eng.WALK_MARGIN - 0.05)
		if eng.attack.visible and body.has_point(eng._on_plan(eng.attack.position)):
			under[0] += 1
		if eng.layer != null and eng.layer.visible and body.has_point(eng._on_plan(eng.layer.global_position)):
			under[0] += 1
	check("hose crew lays the supply line from the hydrant", run_until(func():
		watch.call()
		return eng.run == FireEngineScript.Run.CREW_LAYING, 5.0) or eng.wet)
	check("hooked up: water flows", run_until(func():
		watch.call()
		return eng.wet, 60.0))
	check("the crews walk round their engine, never through it", under[0] == 0, "%d samples inside" % under[0])
	# On foot from one side of the engine to the other, straight across its tile.
	var across: Node3D = HoseCrewScript.new()
	game.world.add_child(across)
	across.setup(game, eng.cell)
	across.position = eng._on_ground(Vector3(-2.0, 0.0, 1.0))
	var goal_at: Vector3 = eng._on_ground(Vector3(2.0, 0.0, 1.0))
	var through := 0
	for i in 300:
		if not across._walk_round_vehicles(goal_at, DT):
			across._walk_to(goal_at, DT)
		if eng.walk_box().grow(-0.05).has_point(eng._on_plan(across.position)):
			through += 1
	check("another crew goes round the engine's nose or tail and gets there", through == 0
		and across.position.distance_to(goal_at) < 0.1, "%d inside, at %s" % [through, across.position])
	# A second vehicle right behind the first: round both of them, no going back and forth between the two.
	var tail: Node3D = game.station_mgr.spawn_vehicle("carrier")
	tail.path.clear()
	tail.at_home = false
	tail.global_transform = eng.global_transform
	tail.position = eng._on_ground(Vector3(0.0, 0.0, 5.0))
	tail.snap_model()
	tail._place_body(0.0, 0.0)
	across._detour_for = 0.0
	across.position = eng._on_ground(Vector3(-2.0, 0.0, 3.5))
	goal_at = eng._on_ground(Vector3(2.0, 0.0, 3.5))
	through = 0
	for i in 300:
		if not across._walk_round_vehicles(goal_at, DT):
			across._walk_to(goal_at, DT)
		for v in [eng, tail]:
			if v.walk_box().grow(-0.05).has_point(v._on_plan(across.position)):
				through += 1
	check("two vehicles nose to tail: it goes round both", through == 0 and across.position.distance_to(goal_at) < 0.1
		and across._detour_for < across.WALK_ROUND_MAX, "%d inside, at %s after %.1f s" % [through, across.position, across._detour_for])
	game.units.erase(tail.dropped)
	tail.dropped.queue_free()
	game.transports.erase(tail)
	tail.queue_free()
	across.queue_free()
	# Rounding must not leave the crew a hair short of the end of the line (they would never finish packing).
	var line0: Array = eng.hose_path.duplicate()
	if line0.size() > 1:
		var last := float(line0.size() - 1)
		check("a crew a rounding error away from the end of the line is there", eng._lay_move(last - 1e-9, last, 0.1) == last
			and eng._lay_move(1e-9, 0.0, 0.1) == 0.0)
	game.station_mgr.select_bay(0)
	var a: Node3D = eng.attack
	check("attack crew can be moved within hose reach of the engine", a.order_move(spot + Vector2i(0, -1)) or a.cell == spot + Vector2i(0, -1))
	check("... but not out of it", not a.order_move(Vector2i(40, 40)))
	# FIREGAME-21: the deck gun turret swivels toward the fire; the engine stays as it parked.
	var parked_yaw := eng.rotation.y
	var gun_on_target := func() -> bool:
		if eng.target.x < 0:
			return false
		var fwd: Vector3 = -eng.gun.global_transform.basis.z
		var to: Vector3 = game.cell_to_world(eng.target) - eng.gun.global_position
		return absf(Vector2(fwd.x, fwd.z).angle_to(Vector2(to.x, to.z))) < deg_to_rad(D.DECK_GUN_AIMED + 2.0)
	check("the deck gun turret swivels onto the fire, the engine does not turn", run_until(gun_on_target, 20.0)
		and eng.gun.get_parent() == eng.model and is_equal_approx(eng.rotation.y, parked_yaw),
		"gun yaw %.2f, engine %.2f -> %.2f" % [eng.gun_yaw, parked_yaw, eng.rotation.y])
	var lane: Vector2i = g.lane_dir(eng.cell)
	var heading: Vector3 = -eng.global_transform.basis.z
	check("parked along the road, never across it, pulled over to the kerb",
		absf(heading.dot(Vector3(lane.x, 0.0, lane.y))) > 0.99
		and (eng._kerb_sign() == 0.0 or absf(eng.pass_side) > 0.3),
		"lane %s heading %s side %.2f" % [lane, heading, eng.pass_side])
	check("deck gun and hand line put the fire out", run_until(func():
		return g.building_tiles[g.bld[g.idx(fire_c)]].all(func(bt): return not g.is_burning(bt)), 240.0))
	for i in g.intensity.size():
		g.intensity[i] = 0.0  # nothing left smouldering nearby
	check("incident clear: crews pack up and board, beacons go off", run_until(func():
		return not eng.crews_out() and a.riding == eng and not eng.light_bar.active, 60.0)
		and eng.cell == spot and eng.supply == null)
	eng.sync_reel()
	check("... and the hose reel is back on the engine", eng.reel.visible)
	g.ignite(fire_c, D.Fire.NORMAL, 0.8, false, true, true)
	check("flare-up right there: beacons back on, crews back out", run_until(func():
		return eng.light_bar.active and a.is_out(), 20.0))

	# Leaving the scene: both crews pack up first.
	var dest: Vector2i = game.park_spot(Vector2i(30, 21), eng._park_ok, eng)  # (it keeps the junction there free)
	var start: Vector2i = eng.cell
	check("moving the engine packs up first", eng.order_move(dest) and eng.run == FireEngineScript.Run.PACKING)
	var left_early := [false]
	var rolled := [false]
	check("engine waits for both crews, then drives off", run_until(func():
		if eng.cell != start and (a.is_out() or eng.rolling):
			left_early[0] = true
		rolled[0] = rolled[0] or eng.rolling
		return eng.cell == dest and eng.path.is_empty(), 90.0) and not left_early[0], "at %s" % eng.cell)
	check("the hose crew rolled up the supply line", rolled[0] and eng.supply == null and eng.hose_path.is_empty())
	check("attack crew rode along and stays aboard away from any incident", a.alive and a.riding == eng)
	check("ordered somewhere with no incident: no beacons", not eng.light_bar.active)
	check("R from the scene: crews aboard, engine backs into its bay", eng.order_return()
		and run_until(func(): return eng.at_home, 120.0) and a.riding == eng and not a.visible)

	# Troop carrier: the crew switches between rescue and attack.
	game.station_mgr.select_bay(1)
	game.station_mgr.toggle_role()
	var hc: Node3D = car.dropped
	check("T: carrier crew switches to attack (hand line)", hc is HoseCrewScript and game.crews.has(hc)
		and hc.riding == car and game.station_mgr.carrier_role(car) == "attack")
	game.station_mgr.cycle_agent()
	check("C: carrier attack crew changes agent", hc.agent == D.Agent.FOAM)
	hc.set_agent(D.Agent.WATER)
	var fire2: Vector2i = g.building_tiles[g.bld[g.idx(Vector2i(11, 4))]][0]
	var spread0: float = g.spread_mult
	g.spread_mult = 0.0  # the fire stays put: whether it reaches the crew's tile first depends on timing, not on the van
	g.ignite(fire2, D.Fire.NORMAL, 0.6, false, true, true)
	check("carrier drives its attack crew out; they set up with water", car.order_move(Vector2i(11, 5))
		and run_until(func(): return hc.riding == null and hc.wet, 120.0), "st %d wet %s" % [hc.st, hc.wet])
	var van_at: Vector2i = car.cell
	var left := [false]
	check("moving the carrier: crew packs up and gets in first", car.order_move(Vector2i(42, 46))
		and run_until(func():
			if car.cell != van_at and hc.riding != car:
				left[0] = true
			return hc.riding == car and car.cell != van_at, 60.0) and not left[0])
	check("then it drives on with them", run_until(func(): return hc.riding == null and car.st == car.St.PARKED, 120.0))
	check("switch back to rescue where they stand", (func():
		run_until(func(): return hc.is_deployed(), 30.0)
		game._set_selected(car)
		game.station_mgr.toggle_role()
		return game.station_mgr.carrier_role(car) == "rescue" and car.dropped.kind == MobileUnitScript.Kind.CREW and car.dropped.visible).call())
	# Picked while the crew has its hands full: it switches once it is free.
	var busy: Node3D = car.dropped
	busy.boarding = car
	game.station_mgr.toggle_role()
	game.station_mgr.tick(DT)
	check("T with a busy crew: the order is kept", game.station_mgr.carrier_role(car) == "rescue"
		and game.station_mgr.selection_actions().role == "attack")
	game.station_mgr.toggle_role()
	check("... T again takes it back", car.wanted_role == "")
	game.station_mgr.toggle_role()
	busy.boarding = null
	game.station_mgr.tick(DT)
	check("... and it switches once free", game.station_mgr.carrier_role(car) == "attack" and car.wanted_role == "")
	game.station_mgr.toggle_role()
	check("R: crew gets in, carrier backs into its bay", car.order_return()
		and run_until(func(): return car.at_home and car.loaded, 150.0))
	g.spread_mult = spread0


## Crews that find their own work: a switched crew starts at once, a hand line whose fire is out looks
## for the next one, crews don't share a tile and step back from fire that reaches them.
func _crew_job_tests() -> void:
	print("  --- crews find their own work")
	game.station_mgr.reset_station()
	_quiet_start()
	var sm = game.station_mgr
	var g: FireGrid = game.grid
	var spread0: float = g.spread_mult
	g.spread_mult = 0.0
	var spot := Vector2i(11, 7)
	var b: int = g.bld[g.idx(Vector2i(11, 4))]
	g.building_hazard[b] = D.Fire.NORMAL
	var car: Node3D = sm.bay_vehicle(1)
	sm.set_carrier_role(car, "attack")
	var out := func() -> bool: return car.dropped.riding == null and car.dropped.is_deployed()
	check("the carrier's hose crew sets up on scene", car.order_move(spot) and run_until(out, 120.0))
	# Switched to rescue: straight for the people close by, but not those only the ladder truck reaches.
	var high: Node3D = game.spawn_victim(VictimScript.Kind.TRAPPED, g.building_tiles[b][0])
	high.set_high(D.LADDER_STOREYS, Vector3(0, 0, -1))
	sm.request_role(car, "rescue")
	check("switched to rescue: nobody close by it can reach, it waits", car.dropped.target_victim == null)
	sm.request_role(car, "attack")
	var low: Node3D = game.spawn_victim(VictimScript.Kind.TRAPPED, g.building_tiles[b][1])
	sm.request_role(car, "rescue")
	var rc: Node3D = car.dropped
	check("switched to rescue: it goes for the person close by at once", rc.target_victim == low and not rc.path.is_empty())
	check("... and brings them out", run_until(func(): return not is_instance_valid(low) or low.is_out(), 120.0))
	game.victims.erase(high)
	high.queue_free()
	# Switched to attack while they sit in the parked carrier: they get out and spray.
	check("the crew gets back in", run_until(func(): return rc.path.is_empty() and rc.carrying == null, 30.0)
		and rc.order_board(car) and run_until(func(): return rc.riding == car, 60.0) and car.st == car.St.PARKED)
	for bt in g.building_tiles[b]:
		g.ignite(bt, D.Fire.NORMAL, 0.6, false, true, true)
	sm.request_role(car, "attack")
	var hc: Node3D = car.dropped
	check("switched to attack in the parked carrier: they get out and spray without an order",
		hc.riding == null and run_until(func(): return hc.target.x >= 0, 90.0), "st %d at %s" % [hc.st, hc.cell])
	# Fire on their own tile: they step back instead of being lost, and the carrier keeps its crew.
	var hot := Vector2i(-1, -1)
	for i in g.mat.size():
		var c := g.cell_of(i)
		if g.mat[i] == D.Mat.YARD and game.can_deploy_crew(c, hc) and Vector2(c - hc.cell).length() < 6.0 \
				and not g.bfs_path(hc.cell, {c: true}, hc.passable).is_empty():
			hot = c
			break
	hc.path.clear()
	hc.st = hc.St.DEPLOYED
	hc.dragging = false
	hc.cell = hot
	hc.position = game.cell_to_world(hot)
	g.ignite(hot, D.Fire.NORMAL, 0.4, false, true, true)
	g.fuel[g.idx(hot)] = 1000.0
	run_until(func(): return false, 20.0)
	check("fire reaches the hose crew's tile: they step back", hot.x >= 0 and is_instance_valid(hc) and car.dropped == hc
		and game.crews.has(hc) and not g.is_burning(hc.cell), "hot %s" % hot)
	check("... none are lost, and the carrier waits for them", not run_until(func():
		return not is_instance_valid(hc) or not game.crews.has(hc) or car.st == car.St.RETURNING, 60.0))
	for i in g.intensity.size():
		g.intensity[i] = 0.0
	sm.request_role(car, "rescue")
	rc = car.dropped
	rc.path.clear()
	rc.cell = hot
	rc.position = game.cell_to_world(hot)
	g.ignite(hot, D.Fire.NORMAL, 0.4, false, true, true)
	check("a rescue crew steps back too", not run_until(func(): return not is_instance_valid(rc) or not rc.alive, 60.0)
		and not g.is_burning(rc.cell))
	for i in g.intensity.size():
		g.intensity[i] = 0.0

	# An engine's crew that stood by with nothing in range goes to work once something burns in hose reach.
	_quiet_start()
	g = game.grid
	g.spread_mult = 0.0
	g.building_hazard[b] = D.Fire.NORMAL
	var eng: Node3D = sm.bay_vehicle(0)
	var far := Vector2i(-1, -1)
	for i in g.mat.size():
		var c := g.cell_of(i)
		if g.bld[i] >= 0 and g.bld[i] != b and maxi(absi(c.x - spot.x), absi(c.y - spot.y)) <= D.INCIDENT_RADIUS \
				and Vector2(c - spot).length() > D.INCIDENT_RADIUS:
			far = c
	g.ignite(far, D.Fire.NORMAL, 0.5, false, true, true)
	g.fuel[g.idx(far)] = 1000.0
	eng.order_move(spot)
	var a: Node3D = eng.attack
	check("engine crew stands by: nothing in range", run_until(func():
		return a.is_out() and a.path.is_empty() and eng.wet, 120.0) and a.target.x < 0, "far %s crew %s" % [far, a.cell])
	var fire_c: Vector2i = g.building_tiles[b][0]
	for bt in g.building_tiles[b]:
		if Vector2(bt - a.cell).length() > Vector2(fire_c - a.cell).length():
			fire_c = bt
	g.ignite(fire_c, D.Fire.NORMAL, 0.9, false, true, true)
	g.fuel[g.idx(fire_c)] = 1000.0
	eng.gun_yaw = 0.0
	check("a house in hose reach catches fire: they walk the line there and spray", Vector2(fire_c - a.cell).length() > D.HANDLINE_RANGE
		and run_until(func(): return a.target == fire_c, 20.0), "crew %s fire %s" % [a.cell, fire_c])
	var line: Node = eng.supply
	check("ordering a hooked-up engine to where it stands keeps its line", line != null and eng.order_move(eng.cell)
		and eng.supply == line and eng.run == FireEngineScript.Run.NONE)
	# Two crews on one tile look like one crew doing two things: the idle one makes room.
	var idle: Node3D = sm.bay_vehicle(1).dropped
	var v: Node3D = sm.bay_vehicle(1)
	v.order_move(spot)
	run_until(func(): return idle.riding == null, 120.0)
	run_until(func(): return a.path.is_empty() and a.target.x >= 0, 20.0)
	idle.path.clear()
	idle.cell = a.cell
	idle.position = a.position
	check("an idle rescue crew steps aside from a crew at work on the same tile", run_until(func():
		return idle.path.is_empty() and idle.cell != a.cell, 10.0), "both at %s" % a.cell)
	g.spread_mult = spread0


## Fire engine types (P11): shop locks, buy and swap, saves, and how each one works.
func _engine_type_tests() -> void:
	var sm = game.station_mgr
	var stars: int = game.career.lifetime
	game.set_menu_state()
	sm.reset_station()
	game.bank = 5000
	game.career.lifetime = 0
	check("new engines are locked until the big bar's 'New fire engines' mark", sm.vehicle_lock("engine_gtlf") == 10
		and sm.vehicle_lock("engine") == 0 and sm.vehicle_lock("carrier") == 0)
	check("a locked engine can't be swapped in", not sm.swap_vehicle(0, "engine_gtlf") and game.station_vehicles[0] == "engine")
	game.career.lifetime = 10
	var gunless_ok := true
	for t in D.VEHICLE_INFO:
		if D.VEHICLE_INFO[t].kind == "engine" and not D.VEHICLE_INFO[t].deck_gun and t != "engine_horse":  # one crew does it all
			gunless_ok = gunless_ok and int(D.VEHICLE_INFO[t].crews) >= 2  # no deck gun: one additional attack crew
	check("every engine without a deck gun carries a second attack crew", gunless_ok)
	check("10 stars: all three new engines in the shop", ["engine_gtlf", "engine_lf8", "engine_lf16"].all(func(t): return sm.vehicle_lock(t) == 0))
	check("swap costs the new price less half the old one's", sm.swap_cost(0, "engine_gtlf") == 650 - 200 and sm.swap_cost(0, "engine_lf16") == 0)
	check("swap the engine in bay 1 for the big city one", sm.swap_vehicle(0, "engine_gtlf")
		and game.station_vehicles[0] == "engine_gtlf" and game.bank == 5000 - 450)
	check("can't swap for what is already in the bay", not sm.swap_vehicle(0, "engine_gtlf"))
	check("can't swap a bay's vehicle for nothing in an empty bay", not sm.swap_vehicle(2, "engine"))
	game.station_vehicles[0] = "engine_lf16"
	game.station_vehicles[1] = "engine_gtlf"
	sm.save_station()
	_quiet_start()
	var old: Node3D = sm.bay_vehicle(0)
	var big: Node3D = sm.bay_vehicle(1)
	check("the Oldtimer: no tank, no deck gun, 2 more tiles of hose", old.vtype == "engine_lf16" and old.tank_max() == 0.0
		and not old.has_deck_gun() and game.hose_reach(old) == game.hose_reach() + 2)
	check("... and two attack crews aboard", old.attack != null and old.attack2 != null and old.attack != old.attack2
		and old.attack2.riding == old and game.units.has(old.attack2))
	check("the big city engine: bigger tank, stronger deck gun, slower", big.vtype == "engine_gtlf"
		and big.tank_max() > D.ENGINE_TANK * 1.9 and big.gun_range() > D.ENGINE_RANGE and big._move_speed() < big.speed)
	var g: FireGrid = game.grid
	var spot := Vector2i(11, 7)
	var fire_c := Vector2i(-1, -1)
	for bt in g.building_tiles[g.bld[g.idx(Vector2i(11, 4))]]:
		if fire_c.x < 0 or Vector2(bt - spot).length() < Vector2(fire_c - spot).length():
			fire_c = bt
	for bt in g.building_tiles[g.bld[g.idx(fire_c)]]:
		g.ignite(bt, D.Fire.NORMAL, 0.8, false, true, true)
	check("Oldtimer sent to the fire", old.order_move(spot))
	var both_out := func() -> bool:
		return old.cell == spot and old.attack.is_out() and old.attack2.is_out() \
			and old.attack.path.is_empty() and old.attack2.path.is_empty()
	check("parked: both crews out, on different tiles", run_until(both_out, 60.0)
		and old.attack.cell != old.attack2.cell, "at %s / %s" % [old.attack.cell, old.attack2.cell])
	check("no tank: it hooks up to the hydrant and the water flows", run_until(func(): return old.wet, 90.0))
	var gun_fired := run_until(func(): return old.target.x >= 0, 5.0)
	check("its deck gun never fires (only the hand lines)", not gun_fired)
	for i in g.intensity.size():
		g.intensity[i] = 0.0
	check("R: both crews aboard, the Oldtimer backs into its bay", old.order_return()
		and run_until(func(): return old.at_home, 150.0) and old.attack.riding == old and old.attack2.riding == old)
	# The picker (Station card Swap): first tap picks a card, the second swaps; locked ones never do.
	game.set_menu_state()
	sm.reset_station()
	game.bank = 5000
	var pk: Control = game.hud.picker
	pk.open_swap(0)
	check("picker: a card per vehicle type, today's engine marked In bay", pk.visible and pk.cards.size() == D.VEHICLE_INFO.size() - (1 if sm.vehicle_lock("ladder") > 0 else 0)
		and pk.cards["engine"].get_meta("state") == "in_bay")
	pk._tap("engine_lf8")
	check("first tap only picks the card", game.station_vehicles[0] == "engine" and pk.armed == "engine_lf8")
	pk._tap("engine_lf8")
	check("second tap swaps, and the picker closes", game.station_vehicles[0] == "engine_lf8" and not pk.visible)
	game.career.lifetime = 0
	pk.open_swap(0)
	pk._tap("engine_gtlf")
	pk._tap("engine_gtlf")
	check("a locked card never swaps", game.station_vehicles[0] == "engine_lf8" and pk.cards["engine_gtlf"].get_meta("state") == "locked")
	# What each type can do, shown on its card with a text for every symbol.
	check("jobs: every engine fights fire, only the ones with pumps clear floods", D.vehicle_jobs("engine_lf16") == ["attack", "pump"]
		and D.vehicle_jobs("engine_horse") == ["attack", "pump"])
	check("jobs: carriers rescue, the ladder truck rescues from high windows", "rescue" in D.vehicle_jobs("carrier_mtf")
		and "high_rescue" in D.vehicle_jobs("ladder") and not "rescue" in D.vehicle_jobs("engine"))
	game.career.lifetime = stars
	pk.open_swap(0)
	var jobs_ok := true
	var texts_ok := true
	for t in pk.cards:
		var symbols: Array = pk.cards[t].find_children("*", "CenterContainer", true, false)
		jobs_ok = jobs_ok and symbols.filter(func(s): return s.has_meta("job")).map(func(s): return s.get_meta("job")) == D.vehicle_jobs(t)
		for s in symbols:
			var key := str(s.get_meta("explains"))
			texts_ok = texts_ok and tr(key) != key and s.mouse_filter == Control.MOUSE_FILTER_STOP
	check("picker: each card shows its type's jobs", jobs_ok)
	check("picker: every symbol explains itself and keeps taps from the card", texts_ok)
	pk.close()
	# Everything on a card stays inside it, in every language, picked or not (FIREGAME-187).
	var lang := TranslationServer.get_locale()
	var too_big: Array = []
	for code in ["de", "en"]:
		TranslationServer.set_locale(code)
		for pick in ["", "engine_lf8", "carrier"]:
			pk.open_swap(0)
			pk.armed = pick
			pk.refresh()
			for t in pk.cards:
				var box: VBoxContainer = pk.cards[t].get_child(0)
				var need := box.get_combined_minimum_size()
				var room: Vector2 = pk.card_size - Vector2(box.offset_left - box.offset_right, box.offset_top - box.offset_bottom)
				if need.x > room.x or need.y > room.y:
					too_big.append("%s %s needs %s of %s" % [code, t, need, room])
			pk.close()
	TranslationServer.set_locale(lang)
	check("picker: nothing sticks out of a card", too_big.is_empty(), str(too_big))
	# Pages with large pictures: all of them are drawn ahead.
	var Icons = load("res://scripts/ui/icons.gd")
	Icons.finish_prepare()
	var ahead: Array = Icons._cache.keys() + Icons._drawn.keys()
	check("the pictures of the looks page, skill trees and picker are drawn ahead",
		(game.hud.looks.page_icons() + game.hud.skill_trees.page_icons() + pk.page_icons()).all(func(w): return "%s@%d" % w in ahead))
	sm.reset_station()
	game.career.lifetime = stars


## Horse carriage (P11g): lock, agents, off the road, shy horses, one crew, and the hand pump game.
func _horse_carriage_tests() -> void:
	var HandPump = load("res://scripts/units/hand_pump.gd")
	var sm = game.station_mgr
	var stars: int = game.career.lifetime
	# The pump on its own.
	var p = HandPump.new()
	var lo := 0.0
	var hi := 0.0
	for i in 400:
		p.step(0.01, true)
		lo = minf(lo, p.marker)
		hi = maxf(hi, p.marker)
	check("hand pump: the marker runs from end to end and back", hi > 0.98 and lo < -0.98 and hi <= 1.0 and lo >= -1.0, "%.2f..%.2f" % [lo, hi])
	check("hand pump: no presses, a weak steady stream", p.pressure == 0.0 and p.flow() == HandPump.FLOW_IDLE and p.flow() > 0.0)
	p.marker = 0.9
	p._used = false
	check("hand pump: a press in a marked area raises pressure, flow and reach", p.press() == HandPump.Stroke.GOOD
		and p.pressure > 0.0 and p.flow() > HandPump.FLOW_IDLE and p.reach() > 0.0)
	var after_one: float = p.pressure
	check("... once per visit", p.press() == HandPump.Stroke.NONE and p.pressure == after_one)
	p.marker = 0.0
	check("... and a press in the middle lowers it", p.press() == HandPump.Stroke.MISS and p.pressure < after_one)
	p.pressure = 1.0
	p.step(1.0, true)
	var working: float = p.pressure
	p.pressure = 1.0
	p.step(1.0, false)
	check("hand pump: pressure leaks away, faster at rest", working < 1.0 and p.pressure < working)
	# Shop.
	game.set_menu_state()
	sm.reset_station()
	game.bank = 5000
	game.career.lifetime = 69
	check("the horse carriage is locked until 70 stars", sm.vehicle_lock("engine_horse") == 1 and not sm.swap_vehicle(0, "engine_horse"))
	game.career.lifetime = 70
	check("70 stars: it can be bought", sm.vehicle_lock("engine_horse") == 0 and sm.swap_vehicle(0, "engine_horse"))
	# On a shift.
	_quiet_start()
	var g: FireGrid = game.grid
	var car: Node3D = sm.bay_vehicle(0)
	check("bay 1 holds the carriage in its stable", car.has_method("pump_stroke") and game.station.bays[0].has("stable"))
	check("no tank, no deck gun, one crew", car.tank_max() == 0.0 and not car.has_deck_gun() and car.attack != null and car.attack2 == null)
	# Agents (FIREGAME-237): the panel's buttons and key C, as on every engine.
	var nodes: Array = game.career.nodes.duplicate()
	if not game.career.nodes.has("electric"):
		game.career.nodes.append("electric")  # brings CO2
	game._set_selected(car)
	var pc = game.hud.play_controls
	pc.refresh_actions()
	check("the panel has a button for every agent", pc.agent_buttons.all(func(b): return b.is_visible_in_tree()))
	for a: int in [D.Agent.FOAM, D.Agent.CO2, D.Agent.WATER]:
		pc.agent_buttons[a].pressed.emit()
		pc.refresh_actions()
		check("... %s: picked, for the crew's stream too, and lit" % tr(D.AGENT_NAMES[a]), car.agent == a and car.attack._agent() == a
			and range(3).all(func(k): return pc.agent_buttons[k].get_meta("on", false) == (k == a)))
	var key_c := InputEventKey.new()
	key_c.physical_keycode = KEY_C
	key_c.pressed = true
	var picked := []
	for k in 3:
		game._unhandled_input(key_c)
		picked.append(car.agent)
	check("... key C goes through them", picked == [D.Agent.FOAM, D.Agent.CO2, D.Agent.WATER], str(picked))
	game.career.nodes = nodes
	var spot := Vector2i(11, 7)
	var fire_c := Vector2i(-1, -1)
	for bt in g.building_tiles[g.bld[g.idx(Vector2i(11, 4))]]:
		if fire_c.x < 0 or Vector2(bt - spot).length() < Vector2(fire_c - spot).length():
			fire_c = bt
	for bt in g.building_tiles[g.bld[g.idx(fire_c)]]:
		g.ignite(bt, D.Fire.NORMAL, 0.8, false, true, true)
	check("sent to the burning house", car.order_move(fire_c))
	var near := 99
	for bt in g.building_tiles[g.bld[g.idx(fire_c)]]:
		near = mini(near, maxi(absi(bt.x - car.park.x), absi(bt.y - car.park.y)))
	check("the horses stop at least 3 tiles from the flames", near >= car.SHY_TILES, "%d tiles, at %s" % [near, car.park])
	var dry := true
	var tidy := true
	for c in car.path:
		tidy = tidy and (g.station_set.has(c) or (not car._in_water(c) and not car._tree_on(c) and g.bld[g.idx(c)] < 0))
	check("its way keeps off trees, water and houses", tidy, str(car.path))
	var laying := [false, false]  # seen the hose being laid; the pump crew stood ready meanwhile
	var on_way_back := [false, false]  # water on while the rear crew walked back; nozzle or pump manned already then
	var inside := [0]  # samples with a crew walking through the carriage
	var props: Array = game.station.STABLE_BESIDE
	var bumped := [0]  # samples with the carriage or its riders touching the trough or the bale
	var watch := func() -> void:
		for r: Rect2 in props:
			for z in 42:  # along both sides, as wide as the men on the rear steps
				for x: float in [-0.64, 0.64]:
					var at: Vector3 = car.model.global_transform * Vector3(x, 0.0, -D.VEHICLE_NOSE + z * 0.1) - game.station.bay_center(0)
					if r.has_point(Vector2(at.x, at.z)):
						bumped[0] += 1
		var body: Rect2 = car.WALK_BOX.grow(-0.3)
		if car.attack.visible and body.has_point(car._on_plan(car.attack.position)):
			inside[0] += 1
		if car.layer != null and car.layer.visible and body.has_point(car._on_plan(car.layer.global_position)):
			inside[0] += 1
	var out_dry := func() -> bool:
		watch.call()
		if car.run == car.Run.CREW_LAYING and not laying[0]:
			car.sync_reel()
			laying[0] = true
			laying[1] = car.layer.visible and not car.rear_riders.visible and car.pumpers.all(func(m): return m.visible)
		dry = dry and not (car.attack.is_out() and not car.wet)
		if car.run == car.Run.CREW_LAYING and car.lay_phase == car.Lay.BACK and not car.wet:
			car.lay_pos = float(car.lay_end)  # held at the source till the line is charged: the line here is only a tile long
		if car.run == car.Run.CREW_LAYING and car.wet:
			on_way_back[0] = true
			on_way_back[1] = on_way_back[1] or car.attack.is_out() or car.pumping()
		return car.pumping()
	check("it hooks up and the crew pumps", run_until(out_dry, 150.0), "run %d wet %s" % [car.run, car.wet])
	check("the rear crew lays the hose while the bench crew stands at the pump", laying[0] and laying[1])
	check("water is on from the coupling, but nozzle and pump wait for the rear crew", on_way_back[0] and not on_way_back[1], str(on_way_back))
	check("the nozzle is manned only after the hose is laid", dry and car.wet and car.attack.is_out())
	car.sync_reel()  # drawn frames do this; tests have none
	check("both crews are off: two at the pump, two on the nozzle", not car.riders.visible and not car.rear_riders.visible
		and car.pumpers.size() == 2 and car.pumpers.all(func(m): return m.visible) and signf(car.pumpers[0].position.x) != signf(car.pumpers[1].position.x))
	var pg: Control = game.hud.pump_game
	pg.refresh(0.1)
	check("the pump bar shows, with a touch-size button", pg.visible and pg.carriage == car and pg.button.icon != null
		and minf(pg.button.size.x, pg.button.size.y) >= game.hud.TOUCH_MIN)
	car.pump.marker = -0.9
	car.pump._used = false
	var weak: float = car.hand_flow()
	pg.press()
	check("a well-timed press makes the stream stronger", car.hand_flow() > weak and car.hand_range() > 0.0)
	# Its key (FIREGAME-238), through the whole input path, with the carriage selected or not.
	var key_e := InputEventKey.new()
	key_e.physical_keycode = KEY_E
	key_e.pressed = true
	for sel: Node3D in [car, null]:
		game._set_selected(sel)
		pg.refresh(0.1)
		car.pump.pressure = 0.0
		car.pump.marker = 0.9
		car.pump._used = false
		game.get_viewport().push_input(key_e)
		check("key E pumps, carriage %s" % ("selected" if sel != null else "not selected"), pg.visible and car.pump.pressure > 0.0)
	game._set_selected(car)
	var cap: Label = pg.key_cap.get_child(0)
	check("the pump's button shows its key", pg.key_cap.is_visible_in_tree() and cap.text == "E", cap.text)
	var JB = game.hud.job_bar.get_script()
	JB.force_mobile = true
	pg.refresh(0.1)
	check("... not on phones and tablets, where the button stays", not pg.key_cap.visible and pg.button.is_visible_in_tree())
	JB.force_mobile = false
	pg.refresh(0.1)
	# Sounds: a hoofbeat per hoof, and a call of the horses now and then.
	var beats := [0]
	var on_beat := func() -> void: beats[0] += 1
	car.team.hoof_down.connect(on_beat)
	car.team.step(0.1, 0.0, 0.0, false)
	check("standing horses make no hoofbeats", beats[0] == 0)
	for i in 100:
		car.team.step(0.01, car.team.GALLOP_STRIDE * 4.0, 0.0, false)
	check("at a gallop every hoof lands once per stride", absi(beats[0] - 32) <= 1, "%d in 4 strides of 2 horses" % beats[0])
	car.team.hoof_down.disconnect(on_beat)
	var calls := 0
	for i in 1200:
		game.audio.played.clear()
		car._calls(0.5)
		calls += game.audio.played.size()
	check("the horses call now and then: 7 to 20 times in ten minutes", calls >= 7 and calls <= 20, str(calls))
	# A tap on another place: it goes over the grass, which an engine avoids.
	var grass := 0
	var way: Array[Vector2i] = car._offroad_path({g.station_bays[0]: true}, func(_c: Vector2i): return true)
	for c in way:
		if not g.is_street(c) and not g.station_set.has(c):
			grass += 1
	check("it drives across grass and yards", not way.is_empty() and grass > 0, "%d of %d tiles" % [grass, way.size()])
	car.attack.st = car.attack.St.TO_ENGINE
	check("its crew walks back to the carriage, not to an engine", car.attack.crew_status().has("status.back_to_truck.horse")
		and tr("status.back_to_truck.horse") != "status.back_to_truck.horse", str(car.attack.crew_status()))
	car.attack.st = car.attack.St.OUT
	for i in g.intensity.size():
		g.intensity[i] = 0.0
	check("R: crew aboard, the carriage goes back to its stable", car.order_return()
		and run_until(func():
			watch.call()
			return car.at_home, 200.0) and car.attack.riding == car)
	check("trough and hay bale leave the way out of the stable and back in free", bumped[0] == 0, "%d touches" % bumped[0])
	check("the crews walk round the carriage, never through it", inside[0] == 0, "%d samples inside" % inside[0])
	car.sync_reel()
	check("both crews ride again, on the bench and on the rear steps", car.riders.visible and car.rear_riders.visible
		and not car.pumpers.any(func(m): return m.visible))
	pg.refresh(5.0)
	check("the pump bar is gone", not pg.visible)
	game.set_menu_state()
	sm.reset_station()
	game.career.lifetime = stars


## Troop carrier types (P11): shop locks, buy and swap, saves, kit models and how each drives.
func _carrier_type_tests() -> void:
	var UK = load("res://scripts/world/unit_kit.gd")
	var Icons = load("res://scripts/ui/icons.gd")
	var sm = game.station_mgr
	var stars: int = game.career.lifetime
	UK._load()
	var carriers: Array = D.VEHICLE_INFO.keys().filter(func(t): return D.vehicle_kind(t) == "carrier")
	var others: Array = ["carrier_4x4", "carrier_mzf", "carrier_mtf"]
	check("four carrier types: today's and three more", carriers.size() == 4 and carriers[0] == "carrier" and others.all(func(t): return carriers.has(t)))
	check("the oldtimer bus is the last carrier", carriers[carriers.size() - 1] == "carrier_mtf")
	var incomplete := []
	for t in carriers:
		var info: Dictionary = D.VEHICLE_INFO[t]
		var mesh_ok: bool = UK._meshes.has(str(info.get("model", ""))) and UK._meshes.has(str(info.get("model", "")) + "_crew")
		if not (["name", "short", "tag", "cost", "speed"].all(func(k): return info.has(k)) and D.VEHICLE_SIZE.has(t)
				and D.VEHICLE_STRETCH.has(t) and D.VEHICLE_REAR_AXLE.has(t) and mesh_ok and D.fits_bay(t)
				and Icons.tex(t, 32) != null):
			incomplete.append(t)
	check("every carrier has stats, size, fit, rear axle, kit models (and crew helmets), an icon and fits a bay", incomplete.is_empty(), str(incomplete))
	var off := []
	for t in carriers:  # the kit meshes are drawn at the real size of D.VEHICLE_SIZE
		var mi = UK.make(str(D.VEHICLE_INFO[t].model), StandardMaterial3D.new())
		var bb: AABB = mi.mesh.get_aabb()
		var want := D.vehicle_size(t)
		if absf(bb.size.z - want[0]) > 0.03 or absf(bb.size.x - want[1]) > 0.03 or absf(bb.size.y - want[2]) > 0.03 \
				or absf(bb.position.z + D.VEHICLE_NOSE) > 0.03 and t != "carrier":
			off.append("%s %s" % [t, bb])
		mi.free()
	check("each carrier's model is as long, wide and high as its size, nose %.2f ahead" % D.VEHICLE_NOSE, off.is_empty(), str(off))
	check("price and speed: off-road 350 normal, pickup 200 faster, oldtimer bus 150 slower",
		D.VEHICLE_INFO.carrier_4x4.cost == 350 and is_equal_approx(float(D.VEHICLE_INFO.carrier_4x4.speed), 1.0)
		and D.VEHICLE_INFO.carrier_mzf.cost == 200 and float(D.VEHICLE_INFO.carrier_mzf.speed) > 1.0
		and D.VEHICLE_INFO.carrier_mtf.cost == 150 and float(D.VEHICLE_INFO.carrier_mtf.speed) < 1.0 and D.VEHICLE_INFO.carrier.cost == 250)
	# Locks: the big bar's "Carrier models" mark (35 stars) opens all three at once.
	game.set_menu_state()
	sm.reset_station()
	game.bank = 5000
	game.career.lifetime = 0
	check("carrier models are locked until the 'Carrier models' mark (35 stars)",
		others.all(func(t): return sm.vehicle_lock(t) == 35) and sm.vehicle_lock("carrier") == 0 and not D.bar_mark("carrier_models").has("soon"))
	check("a locked carrier can't be swapped in", not sm.swap_vehicle(1, "carrier_mzf") and game.station_vehicles[1] == "carrier")
	game.career.lifetime = 35
	check("35 stars: all three carriers in the shop", others.all(func(t): return sm.vehicle_lock(t) == 0))
	check("swap costs the new price less half the old one's", sm.swap_cost(1, "carrier_4x4") == 350 - 125 and sm.swap_cost(1, "carrier_mtf") == 150 - 125)
	var bank0: int = game.bank
	check("swap today's carrier for the pickup", sm.swap_vehicle(1, "carrier_mzf") and game.station_vehicles[1] == "carrier_mzf"
		and game.bank == bank0 - (200 - 125))
	check("can't swap for what is already in the bay", not sm.swap_vehicle(1, "carrier_mzf"))
	check("a filled bay can't buy another vehicle", not sm.buy_vehicle(1, "carrier_mtf"))
	game.station_vehicles[1] = ""
	bank0 = game.bank
	check("buy the oldtimer bus for the empty bay", sm.buy_vehicle(1, "carrier_mtf") and game.station_vehicles[1] == "carrier_mtf" and game.bank == bank0 - 150)
	check("sell it for half", sm.sell_vehicle(1) and game.bank == bank0 - 150 + 75)
	# Each carrier: its own model, size and speed; the crew's helmets match it; the light bar sits on it.
	var speeds := {}
	for t in carriers:
		game.station_vehicles[0] = "engine"
		game.station_vehicles[1] = t
		sm.save_station()
		_quiet_start()
		var van: Node3D = sm.bay_vehicle(1)
		var ok: bool = van != null and van.vtype == t and van.size_id() == t and van.at_home and van.loaded \
			and van.helmets != null and van.helmets.mesh == UK._meshes[str(D.VEHICLE_INFO[t].model) + "_crew"] \
			and van.light_bar.get_parent() == van.model
		check("%s: stands in its bay with its own model, crew helmets and light bar" % t, ok)
		speeds[t] = van._move_speed()
	check("the pickup drives faster, the oldtimer bus slower than today's carrier",
		speeds.carrier_mzf > speeds.carrier and speeds.carrier_mtf < speeds.carrier and is_equal_approx(speeds.carrier_4x4, speeds.carrier))
	# The picker: a locked carrier card says so, an unlocked one buys on the second tap.
	game.set_menu_state()
	sm.reset_station()
	game.bank = 5000
	game.career.lifetime = 0
	game.station_vehicles[1] = ""
	var pk: Control = game.hud.picker
	pk.open_buy(1)
	check("picker: all four carriers on the carrier row, the new ones locked",
		carriers.all(func(t): return pk.cards.has(t)) and others.all(func(t): return pk.cards[t].get_meta("state") == "locked")
		and pk.cards["carrier"].get_meta("state") == "ok")
	game.career.lifetime = 35
	pk.open_buy(1)
	pk._tap("carrier_4x4")
	check("first tap only picks the card", game.station_vehicles[1] == "" and pk.armed == "carrier_4x4")
	pk._tap("carrier_4x4")
	check("second tap buys the off-road carrier, and the picker closes", game.station_vehicles[1] == "carrier_4x4" and game.bank == 5000 - 350 and not pk.visible)
	pk.close()
	sm.reset_station()
	game.career.lifetime = stars


## Real scale: the kit's bays and doors have the sizes of the bay rule (D.BAY_*) in every
## station style, and every vehicle stands wholly inside its bay with the door shut.
func _bay_fit_tests() -> void:
	var UK = load("res://scripts/world/unit_kit.gd")
	var St = load("res://scripts/world/fire_station.gd")
	var sm = game.station_mgr
	var c = game.career
	var size_of := func(model: String) -> AABB:
		var mi = UK.make(model, StandardMaterial3D.new())
		var bb: AABB = mi.mesh.get_aabb()
		mi.free()
		return bb
	var kit_ok := true
	var bad := []
	for sid in D.STATION_STYLES:
		var look: Dictionary = D.STATION_STYLES[sid]
		var bay: AABB = size_of.call(str(look.bay))
		# 4 tiles deep, the door opening D.BAY_DOOR_TOP high under the roof.
		if absf(bay.position.x + 4.0) > 0.02 or bay.end.x < St.DOOR_X or bay.end.y < D.BAY_DOOR_TOP + 0.3:
			bad.append("%s bay %s" % [sid, bay])
		if look.door == "barn":
			var wing: AABB = size_of.call(str(look.wing))
			if absf(wing.size.y - D.BAY_DOOR_TOP) > 0.02 or wing.size.z * 2.0 < D.BAY_DOOR_WIDTH - 0.01:
				bad.append("%s wing %s" % [sid, wing])
		else:
			var door: AABB = size_of.call(str(look.get("door_model", "roller_door")))
			# Hung from the opening's top; rolled up, its lowest edge stays over the clear height.
			if absf(door.position.y + D.BAY_DOOR_TOP) > 0.03 or door.size.z < D.BAY_DOOR_WIDTH \
					or St.DOOR_TOP + door.position.y * St.DOOR_ROLLED < D.BAY_CLEAR_HEIGHT:
				bad.append("%s door %s" % [sid, door])
	kit_ok = bad.is_empty()
	check("every style's bay is 4 tiles deep, its door %.2f high and %.1f wide; rolled up %.1f stays clear"
		% [D.BAY_DOOR_TOP, D.BAY_DOOR_WIDTH, D.BAY_CLEAR_HEIGHT], kit_ok, str(bad))
	# Every vehicle type parked in bays 1 and 2: inside the back wall and the shut door,
	# narrower than the opening and lower than the clear height.
	game.set_menu_state()
	sm.reset_station()
	var stars: int = c.lifetime
	c.lifetime = 999
	var ids: Array = D.VEHICLE_INFO.keys()
	var fit_bad := []
	for pair in range(0, ids.size(), 2):
		game.station_vehicles[0] = ids[pair]
		game.station_vehicles[1] = ids[pair + 1] if pair + 1 < ids.size() else ids[0]
		sm.save_station()
		_quiet_start()
		run_until(func(): return false, 0.5)
		for k in 2:
			var v: Node3D = sm.bay_vehicle(k)
			var mi = UK.mesh_of(v.model)
			var bb: AABB = mi.global_transform * mi.mesh.get_aabb()
			var at: Vector3 = game.station.bay_center(k)
			var back: float = at.x - 4.0 + D.BAY_BACK_INSET
			var door: float = at.x + St.DOOR_X
			var half_w := maxf(absf(bb.position.z - at.z), absf(bb.end.z - at.z))
			if bb.position.x < back + 0.1 or bb.end.x > door - 0.1 or half_w > D.BAY_DOOR_WIDTH * 0.5 \
					or bb.end.y > D.BAY_MAX_VEHICLE_HEIGHT + 0.01 or not v.at_home:
				fit_bad.append("%s: x %.2f..%.2f (wall %.2f, door %.2f) half width %.2f top %.2f"
					% [v.get("vtype") if v.get("vtype") else "carrier", bb.position.x, bb.end.x, back, door, half_w, bb.end.y])
	check("every vehicle type fits wholly inside its bay with the door shut", fit_bad.is_empty(), str(fit_bad))
	c.lifetime = stars
	game.set_menu_state()
	sm.reset_station()


# ------------------------------------------------------------------ saves

## Saves card: every used slot shows its difficulty in the header band, an empty one none.
func _slot_difficulty_tests() -> void:
	var sv = game.saves
	var tdir := "user://_test_menu209"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(tdir))
	for f in DirAccess.get_files_at(tdir):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tdir.path_join(f)))
	var was_dir: String = sv.dir
	var was_active: int = sv.active
	var was_difficulty: int = game.difficulty
	sv.dir = tdir
	sv.active = 1
	var Icons = load("res://scripts/ui/icons.gd")
	var card = game.hud.saves_card
	# [picture, name] of each slot card's difficulty, [] on a card without one.
	var shown := func() -> Array:
		var out := []
		for c: Control in card.row.get_children():
			if c.is_queued_for_deletion():
				continue
			var found := []
			for pic: TextureRect in c.find_children("*", "TextureRect", true, false):
				for n in ["diff_1", "diff_2", "diff_3"]:
					if pic.texture == Icons.tex(n, 56):
						found += [n, (pic.get_parent().get_child(pic.get_index() + 1) as Label).text]
			out.append(found)
		return out
	# Slot 1 as saved before the difficulty was kept, slot 2 Hard, slot 3 empty.
	var cfg := ConfigFile.new()
	cfg.set_value("station", "bank", 100)
	cfg.save(sv.slot_path(1))
	cfg.set_value("settings", "difficulty", 2)
	cfg.save(sv.slot_path(2))
	card.open()
	var got: Array = shown.call()
	check("Saves card: an old save shows Normal, a Hard one Hard, an empty slot no difficulty",
		got == [["diff_2", "Normal"], ["diff_3", "Hard"], []], str(got))
	game.set_difficulty(0)
	card.refresh()
	got = shown.call()
	check("... a changed difficulty shows at once", got[0] == ["diff_1", "Easy"] and got[1] == ["diff_3", "Hard"], str(got))
	cfg.set_value("settings", "difficulty", 99)
	cfg.save(sv.slot_path(2))
	card.refresh()
	got = shown.call()
	check("... a value this build doesn't know shows the nearest one", got[1] == ["diff_3", "Hard"], str(got))
	_slot_map_tests()
	await _difficulty_picker_tests()
	game.hud.close_cards()
	for f in DirAccess.get_files_at(tdir):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tdir.path_join(f)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tdir))
	sv.dir = was_dir
	sv.active = was_active
	game.difficulty = was_difficulty


## No engine or no carrier in the bays: the card before a shift and the Station card warn with a picture of
## the missing kind. The shift can be started all the same; practice, tutorial and test map never warn.
func _fleet_warning_tests() -> void:
	var sv = game.saves
	var sm = game.station_mgr
	var hud = game.hud
	var Icons = load("res://scripts/ui/icons.gd")
	var was_dir: String = sv.dir
	var was_active: int = sv.active
	var tdir := "user://_test_fleet_warning"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(tdir))
	for f in DirAccess.get_files_at(tdir):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tdir.path_join(f)))
	sv.dir = tdir
	sv.active = 1
	hud.show_menu()
	# What a strip shows: [] while hidden, else "warning" and the vehicle pictures.
	var shown := func(strip: Control) -> Array:
		var out := []
		if strip.is_visible_in_tree():
			for pic: TextureRect in strip.find_children("*", "TextureRect", true, false):
				for n in [["warning", 48], ["engine", 56], ["carrier", 56]]:
					if pic.texture == Icons.tex(n[0], n[1]):
						out.append(n[0])
		return out
	for c in [[["engine", "carrier"], []], [["engine_horse", "carrier_mtf", ""], []], [["ladder", "carrier"], ["engine"]],
			[["engine_lf8", ""], ["carrier"]], [["", "ladder"], ["engine", "carrier"]], [["", ""], ["engine", "carrier"]]]:
		game.station_vehicles.assign(c[0])
		sm.save_station()
		var want: Array = [] if c[1].is_empty() else ["warning"] + c[1]
		hud.saves_card.ask_mode(1)
		var before: Array = shown.call(hud.saves_card.mode_warning)
		hud._open_station()
		var station: Array = shown.call(hud.bay_shop.station_warning)
		hud.close_cards()
		check("bays %s: missing %s, shown before the shift and in the Station card" % [c[0], c[1]],
			sm.missing_kinds() == c[1] and before == want and station == want, "%s %s %s" % [sm.missing_kinds(), before, station])
	# Selling, buying and swapping with the Station card open.
	game.bank = 5000
	game.station_vehicles.assign(["engine", "carrier"])
	sm.save_station()
	hud._open_station()
	var strip_now := func() -> Array:
		hud.bay_shop.refresh_station()
		return shown.call(hud.bay_shop.station_warning)
	var steps := [strip_now.call()]
	sm.sell_vehicle(0)
	steps.append(strip_now.call())
	sm.buy_vehicle(0, "engine")
	steps.append(strip_now.call())
	sm.swap_vehicle(1, "engine")
	steps.append(strip_now.call())
	check("the Station card's warning comes with the last one sold or swapped and goes with a new one",
		steps == [[], ["warning", "engine"], [], ["warning", "carrier"]], str(steps))
	# The card before a shift: its button leads to the Station card, Play starts anyway.
	hud.saves_card.ask_mode(1)
	var to_station: Array = hud.saves_card.mode_warning.find_children("*", "Button", true, false)
	check("the warning before a shift has a button to the Station card, touch size", to_station.size() == 1
		and to_station[0].custom_minimum_size.y >= hud.TOUCH_MIN)
	to_station[0].pressed.emit()
	check("... it opens that card", hud.station_panel.visible and not hud.saves_card.mode_panel.visible)
	hud.saves_card.ask_mode(1)
	hud.saves_card.mode_play.pressed.emit()
	check("... and Play starts the shift all the same", game.is_playing() and sm.missing_kinds() == ["carrier"])
	game.set_menu_state()
	# Shifts that bring their own vehicles.
	game.practice = true
	game.station_vehicles.assign(["", ""])
	check("nothing is missing in practice", sm.missing_kinds().is_empty())
	game.set_menu_state()
	game.tutorial.start()
	check("... nor in the tutorial", game.practice and sm.missing_kinds().is_empty()
		and not hud.saves_card.mode_warning.is_visible_in_tree() and not hud.bay_shop.station_warning.is_visible_in_tree())
	game.tutorial.stop()
	game.set_menu_state()
	game.tmap.start()
	check("... nor on the test map", game.test_map and sm.missing_kinds().is_empty())
	game.set_menu_state()
	check("... and the save's own station counts again afterwards", sm.missing_kinds() == ["carrier"])
	for f in DirAccess.get_files_at(tdir):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tdir.path_join(f)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tdir))
	sv.dir = was_dir
	sv.active = was_active
	sm.reset_station()
	_open_all_marks()  # (the test map loaded the scratch slot's career)


## The map on the slot cards (FIREGAME-234), in _slot_difficulty_tests' scratch folder: slots 1 and 2 used
## (no district stored), slot 3 empty. Leaves the slots' files as they were.
func _slot_map_tests() -> void:
	var sv = game.saves
	var career = game.career
	var Icons = load("res://scripts/ui/icons.gd")
	var card = game.hud.saves_card
	var was_lifetime: int = career.lifetime
	var was_kept: Array = career.kept.duplicate()
	var was_district: String = game.district
	var files := {}
	for k in [1, 2]:
		files[k] = FileAccess.get_file_as_string(sv.slot_path(k))
	# [picture, name] of each slot card's map, [] on a card without one.
	var shown := func() -> Array:
		var out := []
		for c: Control in card.row.get_children():
			if c.is_queued_for_deletion():
				continue
			var found := []
			for pic: TextureRect in c.find_children("*", "TextureRect", true, false):
				for n in ["map", "dice"]:
					if pic.texture == Icons.tex(n, 32):
						found += [n, (pic.get_parent().get_child(pic.get_index() + 1) as Label).text]
			out.append(found)
		return out
	var store := func(k: int, values: Dictionary) -> void:
		var cfg := ConfigFile.new()
		cfg.load(sv.slot_path(k))
		for key: String in values:
			cfg.set_value(key.get_slice("/", 0), key.get_slice("/", 1), values[key])
		cfg.save(sv.slot_path(k))
	career.kept.clear()
	career.lifetime = 0
	card.open()
	var got: Array = shown.call()
	check("Saves card: a save without a map shows Elm Park, an empty slot no map",
		got == [["map", "Elm Park"], ["map", "Elm Park"], []], str(got))
	store.call(2, {"settings/district": "maple", "career/lifetime": 0})
	card.open()
	got = shown.call()
	check("... a locked town shows Elm Park, where the slot would start", got[1] == ["map", "Elm Park"], str(got))
	store.call(2, {"settings/district": "random", "career/lifetime": 60})
	game.set_district("maple")
	card.open()
	got = shown.call()
	check("... each slot shows its own map, a changed one when the card opens again",
		got == [["map", "Maple Hill"], ["dice", "Random map"], []], str(got))
	check("... and it is the one the slot starts in", game.load_district() == "maple" and game.slot_district(2) == "random")
	store.call(2, {"settings/district": "atlantis"})
	card.refresh()
	got = shown.call()
	check("... a map this build doesn't know shows Elm Park", got[1] == ["map", "Elm Park"], str(got))
	# A full station and every line: the slot cards still fit the Saves card.
	for k in [1, 2]:  # (the active slot's thicker border leaves less width)
		store.call(k, {"station/bays": ["engine", "carrier", "engine", "carrier", "engine"], "settings/district": "random"})
	card.open()
	# The menu is not laid out here: compare the vehicle row's width with the room inside its slot card.
	var one_row := true
	var widths := []
	for r: HFlowContainer in card.row.find_children("*", "HFlowContainer", true, false):
		var margin := r.get_parent().get_parent() as MarginContainer
		var slot := margin.get_parent().get_parent() as PanelContainer
		if slot.is_queued_for_deletion():
			continue
		var room: float = slot.custom_minimum_size.x - slot.get_theme_stylebox("panel").get_minimum_size().x \
			- margin.get_theme_constant("margin_left") - margin.get_theme_constant("margin_right")
		var wide: float = r.get_theme_constant("h_separation") * (r.get_child_count() - 1)
		for pic: Control in r.get_children():
			wide += pic.get_combined_minimum_size().x
		widths.append("%d of %d" % [int(wide), int(room)])
		one_row = one_row and r.get_child_count() == 5 and wide <= room
	var need: float = game.hud.saves_panel.get_combined_minimum_size().y
	check("... five vehicles stand in one row and all lines fit the card's height",
		one_row and widths.size() == 2 and need <= 620.0, "%s, %d px" % [widths, int(need)])
	for k in files:
		var f := FileAccess.open(sv.slot_path(k), FileAccess.WRITE)
		f.store_string(files[k])
		f.close()
	career.lifetime = was_lifetime
	career.kept = was_kept
	game.district = was_district


## The Settings card's difficulty picker (FIREGAME-228), in _slot_difficulty_tests' scratch folder: slot 1
## Easy, slot 2 Hard, slot 3 empty.
func _difficulty_picker_tests() -> void:
	var sv = game.saves
	var hud = game.hud
	var sc = hud.settings_card
	var picked := func() -> Array:  # the tiles that look picked
		return range(3).filter(func(k): return (game.hud.settings_card.difficulty_tiles[k] as Button).button_pressed)
	game.set_menu_state()
	sc.open()
	check("Settings in the menu: three difficulty tiles with picture and word, touch size, the save's one picked",
		sc.difficulty_box.visible and not sc.save_note.visible and picked.call() == [0]
		and sc.difficulty_tiles.map(func(b): return b.text) == ["Easy", "Normal", "Hard"]
		and sc.difficulty_tiles.all(func(b): return b.icon != null and b.custom_minimum_size.y >= hud.TOUCH_MIN))
	(sc.difficulty_tiles[2] as Button).pressed.emit()
	check("... a pick is saved in the active slot only, and the next shift starts with it",
		int(sv.get_slot_value(1, "settings", "difficulty", -1)) == 2 and game.load_difficulty() == 2)
	sv.active = 3
	sc.open()
	game.change_difficulty(0)
	check("... an empty slot has no picker and gets no file", not sc.difficulty_box.visible and sc.save_note.visible
		and not sv.slot_used(3))
	sv.active = 1
	game.set_difficulty(1)  # picked elsewhere
	sc.open()
	check("... it shows what was picked elsewhere", picked.call() == [1])
	game.demo = true
	game.difficulty = 0
	game.change_difficulty(2)
	check("... the city behind the menu stays on Easy", game.difficulty == 0 and game.load_difficulty() == 2)
	game.demo = false
	hud.close_cards()

	# A running shift.
	game.endless = false
	game.start_mission(0, 5)
	var g: FireGrid = game.grid
	sc.open()
	check("Settings in a shift: the shift's difficulty is picked", sc.difficulty_box.visible and picked.call() == [0])
	game.victims_lost = 4
	game.buildings_lost = 2
	var money: float = game.money
	(sc.difficulty_tiles[2] as Button).pressed.emit()
	var hard: Dictionary = D.DIFFICULTY[2]
	check("... Hard acts at once: spread, burning tiles, saved", game.difficulty == 2 and g.spread_mult == float(hard.spread)
		and g.max_burning >= int(hard.max_tiles) and game.load_difficulty() == 2 and game.money == money)
	game._check_end()
	check("... losses over Hard's limit don't fail the shift", game.in_mission() and game.loss_limits() == Vector2i(5, 3))
	game._rebuild_hud()
	check("... another language keeps the pick", game.difficulty == 2 and picked.call() == [2])
	hud = game.hud
	hud.close_cards()
	var hard_best: int = game.best_score(2)
	game.victims_lost = 5
	game._check_end()
	check("... the next loss does, and the fail card shows that limit", game.state == game.State.ENDED and hud.fail_panel.visible
		and hud.fail_card.tiles.get_child(0).get_meta("full") and not hud.fail_card.tiles.get_child(1).get_meta("full"))
	game.start_mission(2, 5)
	check("a new shift starts with the plain limits", game.loss_limits() == Vector2i(int(hard.max_victims_lost), int(hard.max_buildings_lost)))
	game.change_difficulty(0)
	game.change_difficulty(2)
	var easy_best: int = game.best_score(0)
	var debug_was: bool = game.career.debug_used
	game.career.debug_used = false
	game._save_best(easy_best + 1000)
	check("a Hard shift played on Easy for a while counts as Easy's best", game.best_score(0) == easy_best + 1000
		and game.best_score(2) == hard_best)
	game.career.debug_used = debug_was
	# Practice is always Easy.
	game.practice = true
	hud.settings_card.open()
	game.change_difficulty(1)
	check("practice: no picker, nothing changes", not hud.settings_card.difficulty_box.visible and game.difficulty == 2
		and game.load_difficulty() == 2)
	hud.close_cards()
	game.difficulty = 0
	game._rebuild_hud(false)
	check("... and another language leaves it on Easy", game.difficulty == 0)
	game.practice = false
	game.set_menu_state()


## Save slots, in a scratch folder (the player's own saves are never touched).
func _save_tests() -> void:
	var sv = game.saves
	var tdir := "user://_test_saves"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(tdir))
	for f in DirAccess.get_files_at(tdir):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tdir.path_join(f)))
	sv.dir = tdir
	# A save from before slots: station, best scores and picks in save.cfg.
	var old := ConfigFile.new()
	old.set_value("station", "bank", 777)
	old.set_value("station", "bays", ["engine", "carrier", "engine"])
	old.set_value("best", "Normal", 123)
	old.set_value("settings", "time_of_day", 2)
	old.set_value("settings", "mute", true)
	old.save(sv.global_path())
	sv.setup(game)
	var g := ConfigFile.new()
	g.load(sv.global_path())
	check("old save moves into slot 1", sv.slot_used(1) and not sv.slot_used(2) and sv.active == 1
		and not g.has_section("station") and not g.has_section("best") and bool(g.get_value("settings", "mute", false)))
	game.use_slot(1)
	check("slot 1 has the old station, picks and best score", game.bank == 777 and game.station_mgr.bays_built() == 3
		and game.time_of_day == 2 and game.best_score(1) == 123)
	game.use_slot(2)
	check("an empty slot is a new station", game.bank == D.START_BANK and game.station_mgr.bays_built() == D.STATION_START_BAYS
		and game.best_score(1) == 0 and not sv.slot_used(2))
	game.bank = 500
	game.station_mgr.save_station()
	check("saving fills that slot only", sv.slot_used(2) and int(sv.slot_info(2).bank) == 500 and int(sv.slot_info(1).bank) == 777)
	game.use_slot(1)
	check("switching back brings slot 1's station", game.bank == 777)
	check("the active slot is remembered", sv.active == 1 and int(sv.get_global("slots", "active", 0)) == 1)
	# Engine types (P11) are saved by id; one this build doesn't know comes back as today's.
	game.station_vehicles[0] = "engine_lf16"
	game.station_mgr.save_station()
	game.use_slot(2)
	game.use_slot(1)
	check("a bay's engine type is kept in the save", game.station_vehicles[0] == "engine_lf16")
	var s1cfg := ConfigFile.new()
	s1cfg.load(sv.slot_path(1))
	s1cfg.set_value("station", "bays", ["engine_future", "carrier", "engine"])
	s1cfg.save(sv.slot_path(1))
	game.use_slot(2)
	game.use_slot(1)
	check("a type this build doesn't know loads as today's engine", game.station_vehicles[0] == "engine")
	# Carrier types (P11): the id is kept, an old "carrier" is today's, an unknown carrier id is too.
	game.station_vehicles[1] = "carrier_4x4"
	game.station_mgr.save_station()
	game.use_slot(2)
	game.use_slot(1)
	check("a bay's carrier type is kept in the save", game.station_vehicles[1] == "carrier_4x4")
	s1cfg.load(sv.slot_path(1))
	s1cfg.set_value("station", "bays", ["carrier", "carrier_future", "engine_future"])
	s1cfg.save(sv.slot_path(1))
	game.use_slot(2)
	game.use_slot(1)
	check("an old 'carrier' stays today's; an unknown carrier id loads as today's carrier, an unknown engine as today's engine",
		game.station_vehicles.slice(0, 3) == ["carrier", "carrier", "engine"], str(game.station_vehicles))
	# The Saves card: one card per slot, Play on used ones, New on the empty one.
	game.hud.saves_card.open()
	var cards: Array = game.hud.saves_card.row.get_children().filter(func(c): return not c.is_queued_for_deletion())
	var texts: Array[String] = []
	for b in game.hud.saves_panel.find_children("*", "Button", true, false):
		if not b.is_queued_for_deletion():
			texts.append((b as Button).text.strip_edges())
	check("Saves card: three slots, two to play, one new", cards.size() == 3 and texts.count("Play") == 2 and texts.count("New") == 1, ", ".join(texts))
	var bins: Array = game.hud.saves_panel.find_children("*", "Button", true, false).filter(
		func(b): return not b.is_queued_for_deletion() and (b as Button).icon == load("res://scripts/ui/icons.gd").tex("trash", 32))
	var new_b: Button = game.hud.saves_panel.find_children("*", "Button", true, false).filter(
		func(b): return not b.is_queued_for_deletion() and (b as Button).text.strip_edges() == "New")[0]
	check("... the Delete bin sits centred on its button; the New tile has the plus above the word",
		bins.size() == 2 and bins.all(func(b: Button): return b.icon_alignment == HORIZONTAL_ALIGNMENT_CENTER and b.text == "")
		and new_b.icon_alignment == HORIZONTAL_ALIGNMENT_CENTER and new_b.vertical_icon_alignment == VERTICAL_ALIGNMENT_TOP)
	var star_rows: Array = (cards[0] as Control).find_children("*", "TextureRect", true, false).filter(
		func(t): return (t as TextureRect).texture == load("res://scripts/ui/icons.gd").tex("star", 32))
	check("... a slot card shows the stars that slot earned (the big bar total)",
		int(sv.slot_info(1).stars) == game.career.lifetime and star_rows.size() == 1
		and (star_rows[0] as Control).get_parent().get_child(1).text == load("res://scripts/core/game_data.gd").num(game.career.lifetime),
		"slot %d, career %d" % [int(sv.slot_info(1).stars), game.career.lifetime])
	# Play on a save asks Mission or Endless first, every time; the pick is kept for the slot.
	var was_endless: bool = game.load_endless()
	game.set_menu_state()
	var play_b: Button = (cards[0] as Control).find_children("*", "Button", true, false).filter(
		func(b): return (b as Button).text.strip_edges() == "Play")[0]
	play_b.pressed.emit()
	var mc = game.hud.saves_card
	check("Play on a save: the Mission / Endless card, no shift yet", mc.mode_panel.visible and not game.hud.saves_panel.visible
		and not game.is_playing() and mc.mode_buttons.size() == 2 and mc.mode_buttons.all(
			func(b: Button): return b.icon != null and b.custom_minimum_size.y >= game.hud.TOUCH_MIN), "playing %s" % game.is_playing())
	var was_tod: int = game.load_time_of_day()
	var n_tod: int = load("res://scripts/core/game_data.gd").TIME_OF_DAY.size()
	check("... it offers every time of day, the slot's pick pressed", mc.time_buttons.size() == n_tod
		and mc.time_buttons[was_tod].button_pressed and mc.time_buttons.all(
			func(b: Button): return b.icon != null and b.custom_minimum_size.y >= game.hud.TOUCH_MIN))
	var other_tod: int = (was_tod + 1) % n_tod
	mc.time_buttons[other_tod].pressed.emit()
	check("... a time tap only selects: nothing is saved yet and the card stays open", game.time_of_day == other_tod
		and game.load_time_of_day() == was_tod and mc.mode_panel.visible and not game.is_playing())
	var mode_shown := func(k: int) -> bool:
		return mc.mode_buttons[k].button_pressed and mc.mode_ticks[k].visible \
			and not mc.mode_buttons[1 - k].button_pressed and not mc.mode_ticks[1 - k].visible
	var ok_modes := true
	for k in [1, 0, 1]:
		mc.mode_buttons[k].pressed.emit()
		ok_modes = ok_modes and mode_shown.call(k) and game.endless == (k == 1)
	check("... a mode tap only selects it: no shift, nothing saved", ok_modes and mc.mode_panel.visible
		and not game.is_playing() and game.load_endless() == was_endless)
	game.hud.close_cards()
	check("... closed without Play the slot's own picks are back", game.time_of_day == was_tod and game.endless == was_endless)
	mc.ask_mode(1)
	check("... and shown the next time", mc.time_buttons[was_tod].button_pressed and mode_shown.call(int(was_endless)))
	mc.time_buttons[other_tod].pressed.emit()
	mc.mode_buttons[1].pressed.emit()
	mc.mode_play.pressed.emit()
	check("... Endless and Play: an endless shift starts and the pick is kept", game.is_playing() and game.endless
		and game.load_endless() and not mc.mode_panel.visible)
	game.set_menu_state()
	game.hud.saves_card.ask_mode(1)
	mc.mode_buttons[0].pressed.emit()
	mc.mode_play.pressed.emit()
	check("... next time it asks again; Mission starts a mission", game.is_playing() and not game.endless and not game.load_endless())
	check("... the shift runs at the time picked", game.time_of_day == other_tod and game.load_time_of_day() == other_tod)
	game.set_time_of_day(was_tod)
	game.set_menu_state()
	var nav_play: Button = game.hud.menu_nav.find_children("*", "Button", true, false)[2]  # Tutorial, New, Play
	nav_play.pressed.emit()
	check("the main menu's Play asks Mission or Endless too", mc.mode_panel.visible and not game.is_playing())
	game.hud.close_cards()
	# Station and Looks belong to the active save: they sit with its slot in one panel,
	# and their page headers show the slot's picture with "this save only".
	var hd = game.hud
	hd._refresh_menu()
	var nav_btns: Array = hd.menu_nav.find_children("*", "Button", true, false)
	var save_box: Control = hd.menu_pill.get_parent().get_parent()
	check("one panel holds the save slot, Station, Looks and Skill trees", save_box.get_parent() == hd.menu_nav
		and nav_btns.size() == 7 and nav_btns.slice(3).all(func(b: Button): return save_box.is_ancestor_of(b))
		and hd.menu_pill.icon == load("res://scripts/ui/icons.gd").tex("slot_%d" % game.saves.active, 44))
	var on_slot := func(t: TextureRect) -> bool:
		return t.texture == load("res://scripts/ui/icons.gd").tex("slot_%d" % game.saves.active, int(t.get_meta("size")))
	check("the Station card and the Looks page show the active slot, \"this save only\"",
		hd.slot_badges.any(func(t: TextureRect): return hd.station_panel.is_ancestor_of(t))
		and hd.slot_badges.any(func(t: TextureRect): return hd.looks.is_ancestor_of(t))
		and hd.slot_badges.all(on_slot))
	game.set_endless(was_endless)
	game.set_menu_state()
	game.hud.saves_card.open()
	# New card: a new career. Nothing is saved while choosing; Start goes into a free
	# slot, and replaces a used one only on a second tap.
	game.hud.close_cards()
	# Slot 2 has reached Maple Hill's mark: the town is open on the New card.
	var s2cfg := ConfigFile.new()
	s2cfg.load(sv.slot_path(2))
	s2cfg.set_value("career", "lifetime", 30)
	s2cfg.save(sv.slot_path(2))
	game.set_difficulty(2)
	var slot1_before := FileAccess.get_file_as_string(sv.slot_path(1))
	game.hud.setup_card.open_setup()
	check("New card: Easy is picked, whatever the active save is on", game.difficulty == 0 and game.load_difficulty() == 2)
	check("... and Day to night, while that save keeps its own time of day", game.time_of_day == 3 and game.load_time_of_day() == 2)
	var db: Dictionary = game.hud.setup_card.district_buttons
	check("New card: a picture button per district", db.size() == 3 and (db["elm"] as Button).find_children("*", "TextureRect", true, false).size() > 0
		and (db["elm"] as Button).custom_minimum_size.y >= 48)
	check("New card picks the free slot", game.hud.setup_card.new_slot == 3)
	(db["maple"] as Button).pressed.emit()
	game.set_time_of_day(2, false)
	check("choosing saves nothing", game.district == "maple" and game.load_district() == game.home_town
		and FileAccess.get_file_as_string(sv.slot_path(1)) == slot1_before and not sv.slot_used(3))
	game.hud.close_cards()
	check("closing the New card forgets the picks", game.district == game.home_town and game.time_of_day == 2 and game.difficulty == 2)
	game.hud.setup_card.open_setup()
	(game.hud.setup_card.district_buttons["maple"] as Button).pressed.emit()
	game.hud.setup_card.press_start()
	check("Start: a new career in the free slot, in that district", sv.active == 3 and sv.slot_used(3)
		and game.load_district() == "maple" and game.grid.map == Districts.layout("maple") and game.bank == D.START_BANK)
	check("... on Easy, and that is saved", game.difficulty == 0 and game.load_difficulty() == 0)
	check("... and with Day to night, saved too", game.time_of_day == 3 and game.load_time_of_day() == 3)
	check("the other saves are untouched", FileAccess.get_file_as_string(sv.slot_path(1)) == slot1_before)
	game.set_menu_state()
	# Help: Show me how, and its practice shift that is never saved.
	game.use_slot(1)
	var slot1_now := FileAccess.get_file_as_string(sv.slot_path(1))
	var hp = game.hud.help_panel
	game.hud.menu_panel.visible = true
	game.hud.toggle_help()
	check("Help opens on the first lesson, with Try it in the menu", hp.visible and hp.lesson == 0
		and hp.try_button.visible and hp.lesson_buttons.size() == 5)
	hp.play(2)
	var p0: Vector2 = hp.actors[0].position
	hp._process(3.0)
	check("a lesson plays: the carrier drives to the person", hp.actors[0].position.distance_to(p0) > 100.0)
	hp._process(5.0)
	check("a lesson watched to the end gets its tick", hp.watched.has(2))
	hp.show_keys()
	check("All keys shows the keyboard in place of the lessons", hp.keys_page.visible and not hp.body.visible and hp.back_button.visible)
	var km = hp.key_map
	var c_key: Dictionary = km.keys.filter(func(k): return k.label == "C")[0]
	km._gui_input(_click_at(c_key.rect.get_center()))
	check("tapping C picks the agent switch and says what it does", km.selected == "agent"
		and hp.key_title.text == tr("keys.agent.title") and hp.key_text.text == tr("keys.agent.text"))
	var umlaut: bool = km.keys.any(func(k): return k.label == "Ü")
	check("the keyboard follows the language (German QWERTZ, else US), + zooms",
		umlaut == TranslationServer.get_locale().begins_with("de")
		and km.labels_for("zoom").has("+") and km.labels_for("pan").has("W"))
	var bare: Dictionary = km.keys.filter(func(k): return k.label == "Q")[0]
	km._gui_input(_click_at(bare.rect.get_center()))
	check("a key with no job changes nothing", km.selected == "agent")
	hp.back_button.pressed.emit()
	check("back returns to the lessons", hp.body.visible and not hp.keys_page.visible)
	hp.show_keys()
	hp.try_button.pressed.emit()
	check("Try it: a practice shift on a new station", game.practice and game.in_mission() and not hp.visible
		and game.bank == D.START_BANK and game.district == "elm")
	check("practice opens with a small fire and the guide: tap the engine", game.practice_step == 1
		and game.practice_fire.size() == 1 and game.hud.guide_panel.visible and game.coach.practice_target() != null)
	var peng: Node3D = game.practice_engine
	game._set_selected(peng)
	game.step(0.1)
	check("guide: engine picked, now tap the fire", game.practice_step == 2)
	peng.order_move(game.practice_fire[0])
	game.step(0.1)
	check("guide: on its way, the crew gets water", game.practice_step >= 3)
	for i in 1200:
		game.step(0.1)
		if game.practice_step >= 5 or game.practice_step == 0:
			break
	check("guide: the engine puts the fire out, well done", game.practice_step >= 4 and game.coach.practice_fire_out(),
		"step %d" % game.practice_step)
	check("no other alarm while the guide runs", game.alarms_run == 1, "alarms %d" % game.alarms_run)
	game.money += 900
	game.bank = int(game.money)
	game.station_mgr.save_station()
	game._save_best(99999)
	check("practice is never saved", FileAccess.get_file_as_string(sv.slot_path(1)) == slot1_now)
	game.set_menu_state()
	check("back in the menu, the player's own station returns", not game.practice and game.bank == 777)
	game.hud.setup_card.open_setup(1)
	game.hud.setup_card.press_start()
	check("Start on a used slot asks first", game.hud.setup_card.setup_start_title.text == "Replace?"
		and not game.in_mission() and FileAccess.get_file_as_string(sv.slot_path(1)) == slot1_before)
	game.hud.close_cards()
	game.use_slot(2)
	check("another slot has its own district", game.district == game.home_town)
	game.use_slot(1)
	game.delete_slot(2)
	check("deleting a slot empties it", not sv.slot_used(2) and sv.slot_used(1))
	game.delete_slot(1)
	check("deleting the active slot starts it over", not sv.slot_used(1) and game.bank == D.START_BANK)
	hd = game.hud
	hd._refresh_menu()
	check("no save in the slot: Play, the slot, Station, Looks and Skill trees are greyed out", hd.menu_play.disabled
		and hd.menu_save_buttons.size() == 4 and hd.menu_save_buttons.all(func(b): return b.disabled))
	sv.set_value("station", "bank", D.START_BANK)
	hd._refresh_menu()
	check("with a save they work again", not hd.menu_play.disabled and not hd.menu_save_buttons.any(func(b): return b.disabled))
	sv.delete_slot(1)
	# Settings: shared by every slot, applied at once, kept for next time.
	var st = game.settings
	st.set_value("labels", true)  # (the player's own choice was read at the start)
	game.hud.close_cards()
	game.hud.settings_card.open()
	check("Settings card opens with four volume sliders", game.hud.settings_panel.visible and game.hud.settings_card.sliders.size() == 4)
	(game.hud.settings_card.sliders["vol_fx"] as HSlider).value = 0.5
	check("a volume slider sets its bus", absf(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Master")) - linear_to_db(float(st.get_value("vol_all")))) < 0.01
		and absf(float(st.get_value("vol_fx")) - 0.5) < 0.01 and absf(float(sv.get_global("settings", "vol_fx", 1.0)) - 0.5) < 0.01)
	check("... the one for the surroundings leaves the sirens alone, also after a restart",
		is_equal_approx(float(sv.get_global("settings", "vol_siren", -1.0)), float(st.get_value("vol_siren"))))
	var own_dir: String = sv.dir
	sv.dir = "user://_no_settings_yet"
	var fresh = Settings.new()
	fresh.setup(game)
	sv.dir = own_dir
	st.apply()
	check("a fresh install starts with the default volumes", ["vol_all", "vol_siren", "vol_fx", "vol_music"].all(func(k):
		return is_equal_approx(float(fresh.get_value(k)), float(Settings.DEFAULTS[k]))))
	(game.hud.settings_card.sliders["vol_siren"] as HSlider).value = 0.25
	check("the sirens have a slider of their own", absf(float(sv.get_global("settings", "vol_siren", 1.0)) - 0.25) < 0.01
		and absf(float(st.get_value("vol_fx")) - 0.5) < 0.01)
	check("... every siren plays on its bus, the rest does not", D.ERA_SIREN.values().all(func(n): return game.audio.bus_of(n) == "Siren")
		and game.audio.bus_of("diesel") == "Game")
	st.set_value("quality", 1)
	check("Low quality: no shadows, no anti-aliasing", not game.daylight.sun.shadow_enabled and game.get_viewport().msaa_3d == Viewport.MSAA_DISABLED)
	st.set_value("quality", 0)
	check("Ultra low quality: no shadows, simple fires", not game.daylight.sun.shadow_enabled and game.simple_fire)
	check("Look row: four choices, each with an icon", st.QUALITY.size() == 4 and load("res://scripts/ui/icons.gd").tex("quality_0", 34) != null)
	st.set_value("quality", 3)
	check("High quality: shadows, 4x anti-aliasing", game.daylight.sun.shadow_enabled and game.get_viewport().msaa_3d == Viewport.MSAA_4X)
	game.use_slot(2)
	st.setup(game)
	st.values.language = "en"  # a fresh slot dir starts German; the suites read English text
	st.apply()
	check("settings are the same in every slot and come back", int(st.get_value("quality")) == 3)
	check("no quality picked yet: Low on a built-in graphics chip, Medium on a graphics card",
		st.default_quality(RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU) == 1
		and st.default_quality(RenderingDevice.DEVICE_TYPE_DISCRETE_GPU) == 2)
	var sw: Dictionary = game.hud.settings_card.switches
	check("Helpers: a switch per helper, big enough to tap", sw.size() >= 3 and (sw["labels"] as Button).custom_minimum_size.y >= 48)
	(sw["labels"] as Button).button_pressed = false
	game.start_mission(0, 3)
	check("names on the map can be switched off", not bool(st.get_value("labels")) and (game.camera.cull_mask & D.NAME_LAYER) == 0)
	var seen := func(n: VisualInstance3D) -> bool: return n.layers & game.camera.cull_mask != 0
	check("... that takes the names off every building", not game.building_labels.any(seen) and not seen.call(game.station.label))
	var car: Node3D = game.station_mgr.bay_vehicle(0)
	check("... and leaves the texts and pictures on units", seen.call(car.label)
		and (car.get("nickname_tag") == null or seen.call(car.nickname_tag)))
	check("... and on crashes", game.incident_dir.accident(0, false) and seen.call(game.accidents.back().label))
	st.set_value("labels", true)
	check("and on again", (game.camera.cull_mask & D.NAME_LAYER) != 0)
	game.grid.ignite(game.grid.building_tiles[0][0], D.Fire.NORMAL, 0.9)
	game.camera.global_position += Vector3(500, 0, 500)
	game.hud.fire_indicators._process(0.1)
	var arrows_on: int = game.hud.fire_indicators.sites.size()
	await _radio_log_tests(st)
	st.set_value("arrows", false)
	game.hud.fire_indicators._process(0.1)
	check("arrows to fires can be switched off", arrows_on > 0 and game.hud.fire_indicators.sites.is_empty(), "on: %d" % arrows_on)
	game.set_menu_state()
	game.use_slot(1)
	for k in st.DEFAULTS:
		sv.set_global("settings", k, st.DEFAULTS[k])
	st.setup(game)
	st.values.language = "en"  # defaults start German; the suites read English text
	st.apply()
	game.hud.close_cards()
	for f in DirAccess.get_files_at(tdir):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tdir.path_join(f)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tdir))
	sv.dir = sv.DEFAULT_DIR
	sv.active = 1
	game.district = "square"
	sv.set_global("settings", "quality", 0)
	check("test runs never write the player's settings", not FileAccess.file_exists(sv.global_path())
		or int(sv.get_global("settings", "quality", -1)) != 0)
	game.station_mgr.reset_station()


## Endless stars count real playing time: the same in fast forward and slow motion, still while paused.
func _real_time_star_tests(c) -> void:
	game.endless = true
	game.start_mission(0, 4245)
	var frame := func(delta: float) -> void:  # one frame, 50 ms after the last one
		game._last_real_ms = Time.get_ticks_msec() - 50
		game._process(delta)
	game.manual_step = false
	var got := {}
	for speed in ["normal", "fast", "slow", "paused"]:
		game.fast_forward = speed == "fast"
		game.manual_slow = speed == "slow"
		game.paused = speed == "paused"
		var p0: float = game.play_time
		var m0: float = game.mission_time
		for k in 10:
			frame.call(0.05 * {"normal": 1.0, "fast": game.FAST_SCALE, "slow": game.SLOW_SCALE, "paused": 0.0}[speed])
		got[speed] = [game.play_time - p0, game.mission_time - m0]
	game.fast_forward = false
	game.manual_slow = false
	game.paused = false
	check("playing time runs in real seconds at every speed", ["normal", "fast", "slow"].all(func(s): return got[s][0] >= 0.49 and got[s][0] < 0.8)
		and got.fast[1] > 1.9 and got.slow[1] < 0.2, str(got))
	check("... and stands still while paused", got.paused[0] == 0.0, str(got.paused))
	# The next star's block ends by playing time, not by the shift's clock.
	game.mission_time = D.ENDLESS_STAR_BLOCK * 3
	frame.call(0.05)
	var early: int = c.shift_stars
	var pc = game.hud.play_controls
	game.play_time = D.ENDLESS_STAR_BLOCK * 0.5
	game.hud.refresh()
	check("endless: the pill beside the alarms shows the stars and the way to the next one", pc.star_chip.visible
		and pc.star_label.text == "0 / 8" and absf(pc.star_bar.value - 0.5) < 0.01, "%s %.2f" % [pc.star_label.text, pc.star_bar.value])
	game.play_time = D.ENDLESS_STAR_BLOCK - 0.01
	game.fast_forward = true
	frame.call(0.2)
	check("the block's stars come after five minutes of playing", early == 0 and c.shift_stars == 2, "%d, %d" % [early, c.shift_stars])
	check("... shown in fast forward, on the toast and on the pill", game.hud.star_toast_panel.visible
		and pc.star_label.text == "2 / 8")
	game.manual_step = true
	game.fast_forward = false
	Engine.time_scale = 1.0
	game.step(0.1)
	c.shift_stars = D.ENDLESS_STAR_CAP
	game.hud.refresh()
	check("... at the cap the pill stays, without the bar", pc.star_chip.visible and pc.star_label.text == "8 / 8" and not pc.star_bar.visible)
	game.endless = false
	game.start_mission(1, 4245)
	game.hud.refresh()
	check("no star pill on a normal shift", not pc.star_chip.visible)


## The badge on the way to the skill trees shows only when a node can really be bought.
func _star_badge_tests(c) -> void:
	var was := [c.lifetime, c.spent, c.nodes.duplicate()]
	var hd = game.hud
	var badges: Array = [hd.menu_button, hd.menu_trees_button, hd.nav_trees_button].map(
		func(b): return b.get_children().filter(func(n): return n.get_script() == hd.StarBadgeScript)[0])
	var all_show := func(want: bool) -> bool:
		for b in badges:
			b.refresh()
		return badges.all(func(b): return b.visible == want)
	c.nodes = []
	c.lifetime = 0
	c.spent = 0
	check("no stars: no badge", all_show.call(false))
	c.lifetime = 3
	check("stars to spend: a badge on the menu button, its skill trees row and the main menu's Skill trees", all_show.call(true)
		and badges[0].count.text == "3")
	var parts := badges.duplicate()
	for b in badges:
		parts.append_array(b.find_children("*", "Control", true, false))
	check("... and taps go through it to the button", parts.all(func(n): return n.mouse_filter == Control.MOUSE_FILTER_IGNORE))
	c.spent = 3
	check("all spent: the badge goes", all_show.call(false))
	# One star, but every node next in line costs more.
	for t in D.TREES:
		for k in 2:
			c.nodes.append(t.nodes[k].id)
	c.spent = 2
	check("too few stars for any open node: no badge", c.wallet() == 1 and int(D.TREE_COSTS[2]) > 1 and all_show.call(false))
	c.spent = 1
	check("... enough for one: badge", all_show.call(true))
	c.nodes = D.TREES.map(func(t): return t.nodes.map(func(nd): return nd.id)).reduce(func(a, b): return a + b, [])
	c.spent = 0
	c.lifetime = 90
	check("everything owned: no badge", all_show.call(false))
	check("past the last mark: the big bar is full, its last mark is the horse carriage", c.next_mark().is_empty()
		and D.BAR_MARKS.back().id == "horse" and D.BAR_MARKS.all(func(m): return not m.has("soon")))
	c.lifetime = was[0]
	c.spent = was[1]
	c.nodes = was[2]


## The radio log setting, in a running shift: hidden, in the menu only, new messages only.
func _radio_log_tests(st) -> void:
	var L = Settings.RadioLog
	var hud = game.hud
	check("radio log: a fresh install shows only problems as chips", st.DEFAULTS.radio_log == L.PROBLEMS)
	var tiles: Array = hud.settings_card.log_tiles
	check("... Settings has a picture tile per way, big enough to tap", tiles.size() == L.size()
		and tiles.all(func(b: Button) -> bool: return b.icon != null and b.text != "" and b.custom_minimum_size.y >= hud.TOUCH_MIN))
	(tiles[L.MENU] as Button).pressed.emit()
	hud.clear_callouts()
	hud.add_callout("radio check")
	check("... in the menu: a new message stays off the screen", not hud.log_panel.visible and hud.log_button.visible)
	hud.log_button.pressed.emit()
	check("... the menu row opens it", hud.log_panel.visible and hud.log_label.text.contains("radio check"))
	hud.toggle_log()
	check("... key L closes it again", not hud.log_panel.visible)
	(tiles[L.NEW] as Button).pressed.emit()
	hud.add_callout("fresh news")
	hud.radio_chips.advance(0.0)
	check("... only new: the new message is a chip at the edge, the old one is not, and no bubble opens", not hud.log_panel.visible
		and hud.radio_chips.visible and hud.radio_chips.items.map(func(i): return i.text) == ["fresh news"])
	hud.toggle_log()
	check("... only new: the whole log still opens by hand", hud.log_label.text.contains("radio check"))
	hud.radio_chips.advance(0.0)
	check("... only new: the open log takes the chips' place", not hud.radio_chips.visible)
	var sheet_h: float = hud.hud_menu.size.y
	(tiles[L.HIDDEN] as Button).pressed.emit()
	check("... hidden: an open log closes and its menu row goes, without a gap", not hud.log_panel.visible
		and not hud.log_button.visible and hud.hud_menu.size.y < sheet_h, "%.0f / %.0f" % [hud.hud_menu.size.y, sheet_h])
	hud.add_callout("while hidden")
	hud.toggle_log()
	hud.refresh()
	check("... hidden: neither a new message nor key L shows anything", not hud.log_panel.visible and not hud.log_expanded
		and hud.radio_chips.items.is_empty())
	# Saved for the next start; a language switch in the middle of the shift keeps it.
	st.set_value("language", "en")
	var again := Settings.new()
	again.setup(game)
	check("... the pick is saved", again.get_value("radio_log") == L.HIDDEN, str(again.get_value("radio_log")))
	game.set_language("de")
	for i in 2:
		await runner.process_frame
	hud = game.hud
	hud.refresh()
	check("... hidden stays hidden in another language", not hud.log_button.visible and not hud.log_panel.visible
		and (hud.settings_card.log_tiles[L.HIDDEN] as Button).button_pressed
		and hud.settings_card.log_tiles[L.HIDDEN].text == "Aus" and hud.callouts.has("while hidden"))
	game.set_language("en")
	for i in 2:
		await runner.process_frame
	hud = game.hud
	hud.close_cards()
	(hud.settings_card.log_tiles[L.MENU] as Button).pressed.emit()
	hud.toggle_log()
	check("... out of hiding: the row is back and the log holds what came in meanwhile", hud.log_button.visible
		and hud.log_label.text.contains("while hidden"))
	hud.close_log()
	# Saves from before the three ways hold a bool.
	for old in [[true, L.NEW], [false, L.MENU]]:
		game.saves.set_global("settings", "radio_log", old[0])
		again.setup(game)
		check("... an older save's %s is carried over" % old[0], again.get_value("radio_log") == old[1], str(again.get_value("radio_log")))
	st.set_value("radio_log", L.PROBLEMS)
	again.setup(game)
	check("... problems only is saved", again.get_value("radio_log") == L.PROBLEMS, str(again.get_value("radio_log")))
	st.set_value("radio_log", L.MENU)


func _career_tests() -> void:
	var sv = game.saves
	var c = game.career
	var CareerS = load("res://scripts/core/career.gd")
	var tdir := "user://_test_career"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(tdir))
	for f in DirAccess.get_files_at(tdir):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tdir.path_join(f)))
	sv.dir = tdir
	sv.active = 1
	# Star goals of a normal shift.
	var all4: Array = CareerS.shift_goals(true, 0, 0, 299.0, 300.0)
	check("a perfect quick win earns all four stars", all4 == ["heart", "house", "clock", "shift"], str(all4))
	var slow: Array = CareerS.shift_goals(true, 1, 0, 301.0, 300.0)
	check("a slow win with a victim lost: house + shift", slow == ["house", "shift"], str(slow))
	var lost: Array = CareerS.shift_goals(false, 0, 3, 10.0, 300.0)
	check("a lost shift still earns the shift star (no clock)", lost == ["heart", "shift"], str(lost))
	# A slot from before stars starts with one star per shift played.
	var old := ConfigFile.new()
	old.set_value("meta", "shifts", 6)
	old.save(sv.slot_path(1))
	c.load_slot()
	check("old save: one star per shift already played", c.lifetime == 6 and c.wallet() == 6, str(c.lifetime))
	c.spent = 2
	c.save()
	c.lifetime = 0
	c.spent = 0
	c.load_slot()
	check("stars round-trip through the slot", c.lifetime == 6 and c.spent == 2 and c.wallet() == 4)
	# Endless blocks: 1 star per 5 minutes, +1 when clean, at most 8 per shift.
	c.start_shift()
	var before: int = c.lifetime
	check("no star before the first block ends", c.endless_tick(D.ENDLESS_STAR_BLOCK - 1.0, 0, 0).is_empty())
	var b1: Array = c.endless_tick(D.ENDLESS_STAR_BLOCK, 0, 0)
	check("a clean block earns 2 stars at once", b1 == [2, true] and c.lifetime == before + 2, str(b1))
	var b2: Array = c.endless_tick(D.ENDLESS_STAR_BLOCK * 2, 1, 0)
	check("a block with someone lost earns 1", b2 == [1, false], str(b2))
	var got := 3
	for k in range(3, 12):
		var r: Array = c.endless_tick(D.ENDLESS_STAR_BLOCK * k, 1, 0)
		if not r.is_empty():
			got += int(r[0])
	check("endless stars stop at the cap", got == D.ENDLESS_STAR_CAP and c.shift_stars == D.ENDLESS_STAR_CAP, str(got))
	# A real normal shift ends: its stars go onto the career and the end card.
	game.endless = false
	game.practice = false
	game.start_mission(1, 4242)
	before = c.lifetime
	game._end_mission(false, "test")
	check("a lost shift: stars added and shown", game.last_stars.size() >= 1 and c.lifetime == before + game.last_stars.size()
		and game.hud.fail_card.star_row.get_child_count() == D.STAR_GOALS.size(), str(game.last_stars))
	# Debug modal (F12).
	check("F12 is bound to the debug modal", InputMap.has_action("debug"))
	check("debug works in a debug build (editor)", game.debug_available())
	# A release build: no debug modal, no test map, the logo taps do nothing.
	game.debug_build = false
	game.hud.toggle_debug()
	var rel_modal: bool = game.hud.debug_open()
	var rel_map: bool = game.test_map
	game.tmap.start()
	rel_map = rel_map or game.test_map
	var sv_on: bool = game.saves.get_global("debug", "on", false)
	game.saves.set_global("debug", "on", true)
	game.hud.refresh_debug_bits()
	var rel_bug: bool = game.hud.debug_button.visible
	game.saves.set_global("debug", "on", sv_on)
	var rel_avail: bool = game.debug_available()
	game.debug_build = true
	check("a release build has no debug modal, test map or bug button", not rel_avail and not rel_modal
		and not rel_map and not rel_bug, "modal %s map %s bug %s" % [rel_modal, rel_map, rel_bug])
	game.start_mission(1, 4243)
	c.debug_used = false
	var best_before: int = game.best_score(1)
	game.paused = false
	game.hud.toggle_debug()
	var m = game.hud.debug_modal
	check("debug modal opens and pauses the shift", m.visible and game.paused and game.hud.debug_open())
	before = c.lifetime
	var plus5: Button = null
	for b in m.find_children("*", "Button", true, false):
		if (b as Button).text == "+5":
			plus5 = b
	plus5.pressed.emit()
	check("+5 adds five stars and marks the slot debug", c.lifetime == before + 5 and c.debug_used)
	var plus1000: Button = null
	for b in m.find_children("*", "Button", true, false):
		if (b as Button).text == "+$%s" % D.num(1000):
			plus1000 = b
	var purse: float = game.money
	var bank_before: int = game.bank
	plus1000.pressed.emit()
	check("+$1000 during a shift goes into its purse", game.money == purse + 1000.0 and game.bank == bank_before)
	m._act(c.debug_empty_wallet)
	check("wallet to 0 keeps the lifetime stars", c.wallet() == 0 and c.lifetime == before + 5)
	m.set_field.value = 3
	m._act(func(): c.debug_set(int(m.set_field.value)))
	check("set total", c.lifetime == 3 and c.wallet() == 0)
	var t0: float = game.play_time
	m._act(m._skip_block)
	check("+5 min jumps to the next block", game.play_time > t0 and fmod(game.play_time, D.ENDLESS_STAR_BLOCK) == 0.0)
	game.bank = 1234
	m.reset_button.pressed.emit()
	check("reset career asks first", m.reset_confirm.visible and c.lifetime == 3)
	m.reset_confirm.pressed.emit()
	check("reset career: no stars, station and money kept", c.lifetime == 0 and c.spent == 0 and game.bank == 1234)
	game.hud.toggle_debug()
	check("debug modal closes and the shift runs again", not m.visible and not game.paused)
	game.hud.toggle_debug()
	m._end(true)
	check("win now ends the shift with stars", game.state == game.State.ENDED and game.won and not m.visible
		and c.lifetime == game.last_stars.size())
	check("a debug slot keeps no best scores", game.best_score(1) == best_before)
	bank_before = game.bank
	plus1000.pressed.emit()
	check("+$1000 outside a shift goes into the bank and is saved", game.bank == bank_before + 1000
		and int(game.saves.get_value("station", "bank", 0)) == game.bank)
	# Shift done card: goal tiles, stars, big bar.
	var sd = game.hud.end_panel
	sd.finish()
	var tl: Array = sd.tiles.get_children()
	var met: Array = tl.filter(func(t): return bool(t.get_meta("met", false)))
	check("shift done card: four goal tiles, one gold per star earned", sd.visible and tl.size() == 4
		and met.size() == game.last_stars.size(), "%d tiles, %d met" % [tl.size(), met.size()])
	var clock_tile: Array = tl.filter(func(t): return t.get_meta("goal", "") == "clock")
	check("the Fast tile shows time taken against the target", clock_tile.size() == 1
		and str(clock_tile[0].get_meta("time", "")).ends_with(" / " + sd.clock_text(game.par_time)), str(clock_tile[0].get_meta("time", "")) if clock_tile.size() == 1 else "")
	check("the big bar fills from where the shift began", is_equal_approx(sd.bar.shown, float(c.lifetime))
		and is_equal_approx(sd.bar.before, float(c.lifetime_at_start)))
	var bb = sd.bar
	bb.setup(16, 10)
	check("big bar marks: reached, next glows, later ones locked",
		bb.mark_state(2) == "reached" and bb.mark_state(3) == "next" and bb.mark_state(4) == "locked")
	# Endless shift done: one tile per block plus the unfinished one.
	game.endless = true
	game.start_mission(0, 4245)
	c.endless_tick(D.ENDLESS_STAR_BLOCK, 0, 0)
	c.endless_tick(D.ENDLESS_STAR_BLOCK * 2, 1, 0)
	game.play_time = D.ENDLESS_STAR_BLOCK * 2 + 60.0
	game.mission_time = 4000.0  # fast forward: the card counts the time really played
	game.end_shift()
	sd.finish()
	tl = sd.tiles.get_children()
	check("endless shift done: two blocks and the unfinished one", sd.visible and tl.size() == 3
		and int(tl[0].get_meta("stars")) == 2 and int(tl[1].get_meta("stars")) == 1 and int(tl[2].get_meta("block")) == -1,
		"%d tiles" % tl.size())
	check("endless shift done: minutes in the title, +3, how stars are earned", sd.title.text == "11 minutes on shift!"
		and sd.plus_label.text == "+3" and sd.legend.visible and not sd.cap_label.visible, sd.title.text + " " + sd.plus_label.text)
	check("endless: the unfinished block shows how far it got", str(tl[2].get_meta("progress", "")) == "1 / 5 min",
		str(tl[2].get_meta("progress", "")))
	check("... three blocks fit on full tiles, no arrows", not sd.more_button.visible and not sd.prev_button.visible
		and tl[0].custom_minimum_size.x == sd.TILE_W)
	# A long shift: every block has its tile, on pages of ten.
	for n in [8, 13]:
		game.start_mission(0, 4245)
		for k in range(1, n + 1):
			c.endless_tick(D.ENDLESS_STAR_BLOCK * k, 0 if k < 3 else 1, 0)
		game.play_time = D.ENDLESS_STAR_BLOCK * n + 60.0
		game.end_shift()
		sd.finish()
		tl = sd.tiles.get_children()
		var shown := func() -> Array: return tl.filter(func(t): return t.visible).map(func(t): return int(t.get_meta("block")))
		var first: Array = shown.call()
		check("a shift of %d blocks shows them from the first minutes on" % n, tl.size() == n and first.size() == mini(n, 10)
			and first[0] == 0, str(first))
		check("... with arrows only when a page is full", sd.more_button.visible == (n > 10) and sd.prev_button.visible == (n > 10))
		if n > 10:
			sd.more_button.pressed.emit()
			var second: Array = shown.call()
			sd.more_button.pressed.emit()  # already on the last page
			check("... the arrow leads to the rest", second == [10, 11, 12] and sd.page == 1, str(second))
			sd.prev_button.pressed.emit()
			check("... and back", shown.call() == first)
	_real_time_star_tests(c)
	_star_badge_tests(c)
	check("numbers get thousands points", D.num(26804) == "26.804" and D.num(999) == "999" and D.num(1234567) == "1.234.567"
		and D.num(-4200) == "-4.200")
	game.endless = false
	game.hud.refresh_debug_bits()
	check("the DEBUG tag shows on a debug slot", game.hud.debug_tag.visible)
	# Big bar unlocks: bays 3-5 and the towns need their mark.
	game.start_mission(1, 4246)
	game.set_menu_state()
	game.station_mgr.reset_station()
	c.lifetime = 4
	c.kept.clear()
	check("bay 3 is locked below 5 stars", game.station_mgr.bay_lock(2) == 1 and game.station_mgr.next_bay_cost() == -1 and not game.station_mgr.build_bay())
	game.hud.station_panel.visible = true
	game.hud.bay_shop.station_sig = ""
	game.hud.bay_shop.refresh_station()
	var locked_btn: Array = game.hud.bay_shop.station_box.get_children().filter(func(n): return n is Button and n.has_meta("lock"))
	check("the station shows bay 3 locked with the one star still missing", locked_btn.size() == 1
		and int(locked_btn[0].get_meta("lock")) == 1 and locked_btn[0].text == "Bay 3: 1 more star", str(locked_btn))
	c.lifetime = 2
	game.hud.bay_shop.refresh_station()
	locked_btn = game.hud.bay_shop.station_box.get_children().filter(func(n): return n is Button and n.has_meta("lock") and not n.is_queued_for_deletion())
	check("... and counts again when the stars change", locked_btn.size() == 1 and locked_btn[0].text == "Bay 3: 3 more stars", str(locked_btn))
	game.hud.station_panel.visible = false
	c.lifetime = 5
	check("5 stars open bay 3 for money", game.station_mgr.bay_lock(2) == 0 and game.station_mgr.next_bay_cost() == int(D.BAY_COSTS[2]))
	check("bay 4 needs 17 more on the way to 22", game.station_mgr.bay_lock(3) == 17)
	check("Maple Hill needs 23 more on the way to 28", game.station_mgr.district_lock("maple") == 23 and game.station_mgr.district_lock("elm") == 0)
	game.hud.setup_card.fill()
	var town_words: Array = game.hud.setup_card.district_buttons["maple"].find_children("*", "Label", true, false).map(func(l): return l.text)
	check("the New game card shows the stars to go, not the mark", "23 to go" in town_words, str(town_words))
	var other := ConfigFile.new()
	other.set_value("career", "lifetime", 20)
	other.save(sv.slot_path(2))
	check("the slot closest to a town's mark counts", game.station_mgr.district_lock("maple") == 8)
	other.set_value("career", "lifetime", 30)
	other.save(sv.slot_path(2))
	check("a town opens for every slot once one slot reached it", game.station_mgr.district_lock("maple") == 0
		and game.station_mgr.district_lock("random") == 25)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(sv.slot_path(2)))
	var crossed: Array = CareerS.marks_between(4, 16)
	check("marks passed between 4 and 16 stars: three", crossed.size() == 3 and crossed[0].id == "bay_3" and crossed[2].id == "ladder")
	# An old slot keeps the bays and town it already has.
	var old2 := ConfigFile.new()
	old2.set_value("station", "bays", ["engine", "carrier", "engine"])
	old2.set_value("settings", "district", "maple")
	old2.set_value("meta", "shifts", 2)
	old2.save(sv.slot_path(1))
	c.load_slot()
	check("old save keeps bay 3 and Maple Hill, not bay 4", c.has_mark("bay_3") and c.has_mark("maple")
		and not c.has_mark("bay_4") and c.lifetime == 2, str(c.kept))
	var keep_nodes: Array = c.nodes.duplicate()
	var prev_slot: int = sv.active
	if sv.slot_used(3):
		sv.delete_slot(3)
	sv.set_active(3)  # an empty slot, as New game starts from
	c.load_slot()
	check("an empty slot gets no incident nodes and keeps nothing", c.nodes.is_empty() and c.kept.is_empty()
		and not game.incident_on("electric"), str(c.nodes))
	sv.set_active(prev_slot)
	c.load_slot()
	c.nodes = keep_nodes
	check("old save keeps electrical fires, car fires and fuel leaks", c.has("electric") and c.has("car_fire")
		and c.has("fuel_leak") and c.wallet() == 2)
	# A shift passing marks shows their NEW! cards one after another.
	c.kept.clear()
	c.lifetime = 3
	game.endless = false
	game.start_mission(1, 4247)
	game._end_mission(true, "test")  # +4 at most: passes 5
	game.hud.end_panel.finish()
	var uc = game.hud.unlock_card
	check("passing a mark shows its NEW! card", uc.visible and uc.mark.get("id", "") == "bay_3", str(uc.mark.get("id", "")))
	var shop_chip: Array = uc.chips.get_children().filter(func(n): return str(n.get_meta("text", "")).begins_with("in the shop"))
	check("the card says where to get it", shop_chip.size() == 1)
	uc.great.pressed.emit()
	check("Great! closes the card", not uc.visible)
	# Debug: jump to a mark.
	game.hud.toggle_debug()
	game.hud.debug_modal._jump(D.bar_mark("maple"))
	check("debug: jump to a bar mark shows its card", c.lifetime == 28 and uc.visible and uc.mark.id == "maple"
		and not game.hud.debug_modal.visible)
	uc.next()
	# Skill trees: buy left to right with stars; "Soon!" nodes can't be bought.
	c.nodes.clear()
	c.lifetime = 3
	c.spent = 0
	c.ready_override = {"flood": false}  # (as if it were not built yet)
	check("a node not in the game yet can't be bought", c.unlock_block("flood") == "soon" and not c.unlock("flood"))
	c.ready_override = {"walk": true, "hookup": true, "hose": true}  # (as if they were built)
	check("a node needs the one before it", c.unlock_block("hookup") == "before")
	check("buying a node spends its stars", c.unlock("walk") and c.has("walk") and c.wallet() == 2)
	check("then the next one opens", c.unlock_block("hookup") == "" and c.unlock("hookup") and c.wallet() == 1)
	check("not enough stars", c.unlock_block("hose") == "stars" and not c.unlock("hose"))
	var page = game.hud.skill_trees
	page.open()
	page.select("hose")
	check("tree page: 30 nodes, owned ones ticked, the card says why it's locked", page.buttons.size() == 30
		and str(page.buttons["walk"].get_meta("state")) == "owned" and str(page.unlock_button.get_meta("block")) == "stars"
		and page.unlock_button.disabled)
	check("tree page: Next up shows the first mark not reached and the stars to go, the bar names every mark",
		page.next_name.text == tr(str(D.BAR_MARKS[0].name)) and page.next_to_go.text == tr("trees.to_go") % (int(D.BAR_MARKS[0].stars) - 3)
		and page.bar.labelled and page.collected_label.text == tr("trees.collected") % 3)
	var prices := func() -> Array:
		return page.trees_box.find_children("*", "PanelContainer", true, false).filter(func(p): return p.has_meta("price")).map(func(p): return p.get_meta("price"))
	check("a node too dear says how many stars are missing", c.node_left("hose") == 1 and page.unlock_button.text == "1 to go"
		and page.detail_desc.text.ends_with("Earn 1 more star on your shifts.") and "1 to go" in prices.call(), page.detail_desc.text)
	c.lifetime = 10
	page.refresh()
	check("... and its price again once the stars are there", c.node_left("hose") == 0 and page.unlock_button.text == tr("trees.unlock") % 2
		and not prices.call().any(func(t): return "to go" in t), str(prices.call()))
	page.unlock_button.pressed.emit()
	check("Unlock on the page buys the node", c.has("hose") and c.wallet() == 10 - 4)
	check("after Unlock the next node is picked, its Unlock button ready", page.selected == "tank"
		and page.unlock_button.visible and not page.unlock_button.disabled)
	page.unlock_button.pressed.emit()
	check("tapping Unlock again buys that one too", c.has("tank") and page.selected == "cutting")
	page.close()
	m = game.hud.debug_modal
	m.node_buttons["storm"].pressed.emit()
	check("debug: any node on for free, in any order", c.has("storm") and c.wallet() == 4 and c.debug_used)
	m._act(func(): c.debug_tree_reset("crew"))
	check("debug: reset a tree gives its stars back", not c.has("walk") and not c.has("tank") and c.wallet() == 10 and c.has("storm"))
	m._act(func(): c.debug_tree_all("decoration"))
	check("debug: unlock a whole tree", c.tree_count("decoration") == 10)
	c.ready_override = {}
	# Station styles: the picked style only once Station styles is bought; every model exists.
	var UK = load("res://scripts/world/unit_kit.gd")
	c.nodes.clear()
	c.style = "old_brick"
	check("station style: today's until Station styles is bought", game.station_style() == "today")
	c.nodes = ["paint"]
	check("... then the picked one", game.station_style() == "old_brick")
	var models_ok := true
	for sid in D.STATION_STYLES:
		for part in ["bay", "office", "tower", "wing", "wall", "column", "door_model"]:
			var model_name := str(D.STATION_STYLES[sid].get(part, ""))
			if model_name == "":
				continue  # no hose tower (village), no wings (roller doors)
			var mi = UK.make(model_name, StandardMaterial3D.new())
			models_ok = models_ok and mi.mesh != null
			mi.free()
	var wing = UK.make("barn_wing", StandardMaterial3D.new())
	models_ok = models_ok and wing.mesh != null
	wing.free()
	check("every station style's models are in the kit (and the barn door wing)", models_ok)
	c.style = "today"
	c.nodes.clear()
	# Looks: uniforms and station styles picked on the Looks page.
	c.uniform = "red"
	check("uniform: black + yellow until Uniforms is bought", c.uniform_worn() == "black"
		and not c.can_pick("uniform", "navy") and not c.pick("uniform", "navy") and c.can_pick("uniform", "black"))
	var crew = UK.make_rigged("hose_crew", StandardMaterial3D.new())
	game.world.add_child(crew)
	var cmi = UK.mesh_of(crew)
	var suit_mat: StandardMaterial3D = null
	for si in cmi.mesh.get_surface_count():
		if UK._part_of(cmi.mesh, si) == "suit":
			suit_mat = cmi.get_surface_override_material(si)
	crew.queue_free()
	var resc = UK.make_rigged("rescue_crew", StandardMaterial3D.new())
	game.world.add_child(resc)
	var rmi = UK.mesh_of(resc)
	var rparts := []
	var helmet_mat: StandardMaterial3D = null
	for si in rmi.mesh.get_surface_count():
		rparts.append(UK._part_of(rmi.mesh, si))
		if rparts.back() == "helmet":
			helmet_mat = rmi.get_surface_override_material(si)
	resc.queue_free()
	game.apply_looks()
	check("crews have a suit part, in black", suit_mat != null and suit_mat.albedo_color.is_equal_approx(D.UNIFORMS.black.suit))
	check("rescuers wear the same uniform and helmet (no hi-vis)", "suit" in rparts and not "hivis" in rparts
		and helmet_mat != null and helmet_mat.albedo_color.is_equal_approx(D.UNIFORMS.black.helmet), str(rparts))
	c.nodes = ["uniforms"]
	game.apply_looks()
	check("... the pick once Uniforms is bought, on every crew at once", c.uniform_worn() == "red"
		and suit_mat.albedo_color.is_equal_approx(D.UNIFORMS.red.suit) and helmet_mat.albedo_color.is_equal_approx(D.UNIFORMS.red.helmet))
	var lp = game.hud.looks
	lp.open()
	check("Looks page: 4 uniforms + 4 stations, worn one ticked, station styles locked", lp.tiles.size() == 8
		and str(lp.tiles["uniform/red"].get_meta("state")) == "picked" and str(lp.tiles["style/village"].get_meta("state")) == "locked"
		and str(lp.tiles["style/today"].get_meta("state")) == "picked")
	lp.tiles["uniform/navy"].pressed.emit()
	check("tapping a uniform picks it and dresses the crews", c.uniform == "navy" and suit_mat.albedo_color.is_equal_approx(D.UNIFORMS.navy.suit)
		and str(lp.tiles["uniform/navy"].get_meta("state")) == "picked")
	lp.tiles["style/village"].pressed.emit()
	check("tapping a locked look goes to its skill tree node", not lp.visible and page.visible and page.selected == "paint" and c.style == "today")
	page._sig = ""
	page.refresh()
	check("an owned Uniforms node's card has Pick (opens Looks)", (func():
		page.select("uniforms")
		page.unlock_button.pressed.emit()
		return lp.visible and not page.unlock_button.disabled).call())
	lp.close()
	page.close()
	m._act(func(): c.debug_uniform("beige"))
	check("debug: any uniform (Uniforms switched on)", c.uniform_worn() == "beige" and m.uniform_buttons["beige"].button_pressed)
	c.uniform = "red"
	c.load_slot()
	check("the uniform pick is saved with the slot", c.uniform == "beige")
	m._act(func(): c.debug_style("modern"))
	check("debug: any station style", c.style_built() == "modern" and m.style_buttons["modern"].button_pressed)
	c.uniform = "black"
	c.style = "today"
	c.nodes.clear()
	game.apply_looks()
	# Decoration tree: flower boxes and the dog on the station only once bought.
	if game.station:
		var DecoScript = load("res://scripts/world/station_deco.gd")
		c.nodes.clear()
		var d0 = DecoScript.new()
		game.world.add_child(d0)
		d0.setup(game, game.station)
		check("no flower boxes or dog without their nodes", d0.flowers.is_empty() and d0.dog == null)
		d0.queue_free()
		c.nodes = ["flag", "flowers", "dog"]
		var d1 = DecoScript.new()
		game.world.add_child(d1)
		d1.setup(game, game.station)
		check("flower boxes under the office windows, and the dog", d1.flowers.size() >= 4 and d1.dog != null, str(d1.flowers.size()))
		var lane: float = game.station.bay_center(0).z
		check("the dog sits at the outer edge, out of the trucks' lanes", absf(d1.dog_home.z - lane) >= 0.85 and absf(d1.dog_home.z - game.station.bay_center(1).z) >= 0.85)
		d1._wag_left = 0.0
		d1._door_moved(99)  # no truck in that bay: one coming back
		check("a truck coming back: the dog wags its tail", d1._wag_left > 0.0 and d1._lap_left == 0.0)
		var v0: Node3D = game.station_mgr.bay_vehicle(0)
		if v0 != null:
			var was_returning: bool = v0.returning
			v0.returning = false
			d1._door_moved(0)
			d1._process(0.1)
			check("a truck leaving: the dog waits at its spot first", d1._lap_left == 0.0 and d1._leave_wait > 0.0)
			d1._leave_wait = 0.05
			d1._process(0.1)
			check("... then, once the truck is clear, it sets off on a lap", d1._lap_left > 0.0)
			v0.returning = was_returning
		var on_street := 0
		for i in 40:
			var at: Array = d1._lap_at(d1._lap_length() * i / 39.0)
			var p: Vector3 = d1.to_global(d1.dog_home + at[0])
			if game.grid.is_street(game.world_to_cell(p)):
				on_street += 1
		var end: Array = d1._lap_at(d1._lap_length())
		check("the lap stays on the station's pavement and ends at its spot", on_street == 0
			and (end[0] as Vector3).length() < 0.01, "%d points on the street" % on_street)
		d1._lap_left = d1._lap_time * 0.5
		d1._process(0.1)
		check("leaving for a lap: the dog stands up first, in place", d1._sit < 1.0 and d1.dog.position.is_equal_approx(d1.dog_home))
		for i in 5:
			d1._process(0.1)
		check("a lap: the dog walks with its body level and its legs stepping", d1._sit == 0.0 and d1._stride > 0.0
			and absf(d1._legs[0].rotation.x - d1._legs[2].rotation.x) > 0.01 and d1._dog_root.rotation.x == 0.0
			and d1.dog.position.y == d1.dog_home.y and not d1.dog.position.is_equal_approx(d1.dog_home))
		d1._lap_left = 0.01
		for i in 10:
			d1._process(0.1)
		check("... and sits again at its spot once it has stopped", d1._sit == 1.0 and d1._stride == 0.0
			and d1.dog.position.is_equal_approx(d1.dog_home))
		d1._quiet_left = 0.5
		for i in 6:
			d1._process(0.1)
		check("a quiet station: the dog goes for a stroll by itself", d1._lap_left > 0.0)
		check("no BBQ without its node", d1.bbq == null)
		d1.queue_free()
		# Station BBQ: one cook per vehicle at home; the grill smokes only while somebody grills.
		c.nodes = ["bbq"]
		var d2 = DecoScript.new()
		game.world.add_child(d2)
		d2.setup(game, game.station)
		var home := 0
		for k in game.station.bays.size():
			var v: Node3D = game.station_mgr.bay_vehicle(k)
			if v != null and v.at_home:
				home += 1
		d2._update_bbq(1.0)
		var shown: int = d2.bbq_cooks.filter(func(n: Node3D) -> bool: return n.visible).size()
		check("BBQ on the office roof with one cook per vehicle at home", d2.bbq != null
			and d2.bbq.position.y > game.station.BAY_ROOF and shown == mini(home, d2.bbq_cooks.size())
			and d2._bbq_smoke.emitting == (shown > 0), "%d home, %d cooks" % [home, shown])
		var away: Array = []
		for k in game.station.bays.size():
			var v: Node3D = game.station_mgr.bay_vehicle(k)
			if v != null and v.at_home:
				v.at_home = false
				away.append(v)
		d2._update_bbq(1.0)
		check("everybody out on calls: nobody at the BBQ, no smoke", d2.bbq_cooks.all(func(n: Node3D) -> bool: return not n.visible)
			and not d2._bbq_smoke.emitting)
		for v in away:
			v.at_home = true
		d2.queue_free()
		# Pitched roofs (old brick, village): the BBQ stands on a deck in the park behind the station.
		var was_style: String = game.station.style
		game.station.style = "old_brick"
		var d2b = DecoScript.new()
		game.world.add_child(d2b)
		d2b.setup(game, game.station)
		var bc: Vector2i = game.world_to_cell(d2b.bbq.position) if d2b.bbq != null else Vector2i(-1, -1)
		check("old brick: BBQ in the park behind the station, on a tile kept clear of trees", d2b.bbq != null
			and d2b.bbq.position.y == 0.0 and game.grid.green_set.has(bc) and bc == DecoScript.bbq_cell(game)
			and not game.vegetation.trees.has(bc) and bc.x < game.grid.station_bays[0].x
			and bc != DecoScript.statue_cell(game))
		d2b.queue_free()
		game.station.style = was_style
		# Hydrant fountain: across the apron from the dog; the dog runs over only while the way is clear.
		c.nodes = ["dog", "hydrant"]
		var d3 = DecoScript.new()
		game.world.add_child(d3)
		d3.setup(game, game.station)
		var lanes_ok := true
		for k in game.station.bays.size():
			if absf(d3.fountain.position.z - game.station.bay_center(k).z) < 0.85:
				lanes_ok = false
		check("hydrant fountain on the other end of the apron from the dog, out of the lanes", d3.fountain != null
			and lanes_ok and absf(d3.fountain.position.z - d3.dog_home.z) > 1.5)
		d3._start_trip()
		for i in 600:
			d3._process(0.1)
			if d3._trip == 2:
				break
		var from_hydrant: Vector3 = d3.dog.position - d3.fountain.position
		var loop_end: float = d3.KID_LOOP_CENTRE.x + d3.KID_LOOP.x
		check("the dog runs to the end of the spray and plays there, its nose clear of the kids' loop", d3._trip == 2
			and from_hydrant.x < 2.7 and absf(from_hydrant.z) < 0.1 and from_hydrant.x - 0.54 > loop_end + 0.1, str(from_hydrant))
		d3._play_left = 0.0
		for i in 600:
			d3._process(0.1)
			if d3._trip == 0:
				break
		check("... and goes back to its spot", d3._trip == 0 and d3.dog.position.is_equal_approx(d3.dog_home))
		d3._start_trip()
		d3._process(0.5)
		var was_open: float = game.station.bays[0].open
		game.station.bays[0].open = 1.0  # a door goes up while it runs over
		d3._process(0.1)
		check("a door opening sends the dog straight back", d3._trip == 3)
		game.station.bays[0].open = was_open
		var kid_at: Array[Vector3] = []
		for k in d3.kids:
			kid_at.append(k.position)
		d3._process(0.5)
		check("the kids run round the spray", d3.kids.size() == 2 and not d3.kids[0].position.is_equal_approx(kid_at[0])
			and d3.kids[0].position.distance_to(d3.kids[1].position) > 0.5)
		# Every time of day of the menu, then a whole day-to-night shift and back to day.
		var kids_out := func(t: float) -> int:
			game.daylight.update(t)
			d3._process(0.1)
			return d3.kids.filter(func(n: Node3D) -> bool: return n.is_visible_in_tree()).size()
		for tod: Dictionary in D.TIME_OF_DAY:
			var want := 2 if tod.t == 0.0 else 0
			var out: int = kids_out.call(tod.t)
			check("kids at the fountain, %s: %s" % [tod.name, "both" if want else "none"], out == want, "%d out" % out)
		var kids_wrong: Array[float] = []
		for t in range(0, 321, 10):
			var out: int = kids_out.call(float(t))
			# 170 s: the last daylight; 180 s: the night lights are on.
			if (t <= 170 and out != 2) or (t >= 180 and out != 0):
				kids_wrong.append(float(t))
		check("day to night: the kids play all day and are gone once the night lights are on", kids_wrong.is_empty(), str(kids_wrong))
		check("the kids are back by day", kids_out.call(0.0) == 2)
		game.daylight.update(game.light_time())
		d3.queue_free()
		# Firefighter statue: in the station park by the path, on a tile kept clear of trees.
		c.nodes = ["statue"]
		var d4 = DecoScript.new()
		game.world.add_child(d4)
		d4.setup(game, game.station)
		var sc: Vector2i = DecoScript.statue_cell(game)
		var by_path := false
		for d: Vector2i in game.grid.DIRS:
			by_path = by_path or game.grid.path_set.has(sc + d)
		check("statue on park grass by the path, nearest the station, no tree on it", d4.statue != null
			and game.grid.green_set.has(sc) and by_path and not game.vegetation.trees.has(sc)
			and game.world_to_cell(d4.statue.position) == sc
			and Vector2(sc - game.grid.station_bays[0]).length() < 4.0)
		d4.queue_free()
		# Seasonal lights: a swag of bulbs over every built bay, coloured for the month.
		c.nodes = ["lights", "fireworks"]
		var d5 = DecoScript.new()
		game.world.add_child(d5)
		d5.setup(game, game.station)
		var built := 0
		for k in game.station.bays.size():
			if game.station.is_built(k):
				built += 1
		check("seasonal lights over every built bay", d5.lights != null
			and d5.lights.multimesh.instance_count == built * DecoScript.LIGHTS_PER_BAY)
		check("light colours change with the season", DecoScript.season_colors(12) != DecoScript.season_colors(7)
			and DecoScript.season_colors(10) != DecoScript.season_colors(4))
		# Fireworks: all rockets burst within the show.
		d5.fireworks_show()
		var started: int = d5.rockets_left()
		var bangs := {"rocket": 0, "burst": 0}
		for i in int(DecoScript.FIREWORKS_TIME / 0.1):
			game.audio.played.clear()
			d5._process(0.1)
			for n in game.audio.played:
				if bangs.has(n):
					bangs[n] += 1
		check("... each rocket whistles and bangs", bangs.rocket == started and bangs.burst == started, str(bangs))
		check("fireworks: every rocket goes up and bursts within the show", started == DecoScript.ROCKETS
			and d5.rockets_left() == 0)
		d5.queue_free()
		var was_stars: Array[String] = game.last_stars.duplicate()
		var was_endless: bool = game.endless
		game.endless = false
		game.last_stars.assign(D.STAR_GOALS)
		var due_all: bool = game._fireworks_due(true)
		game.last_stars.assign(["shift", "heart", "house"])
		var due_three: bool = game._fireworks_due(true)
		c.nodes.clear()
		game.last_stars.assign(D.STAR_GOALS)
		var due_locked: bool = game._fireworks_due(true)
		check("fireworks only after a 4-star win, and only once bought", due_all and not due_three
			and not due_locked and not game._fireworks_due(false))
		game.last_stars = was_stars
		game.endless = was_endless
		c.nodes.clear()
	# Crew training: every Crew node changes its number.
	c.nodes.clear()
	var base_walk: float = game.walk_speed()
	var base_charge: float = game.charge_time()
	var base_reach: int = game.hose_reach()
	var eng0 = null
	for u in game.units:
		if u.get("kind") == u.Kind.ENGINE:
			eng0 = u
	var base_drive: float = eng0._move_speed() if eng0 else 0.0
	c.nodes = ["walk", "hookup", "hose", "tank", "cutting", "stretcher", "pump", "turnout", "driving"]
	check("training: faster walking", is_equal_approx(game.walk_speed(), base_walk * 1.15))
	check("training: quicker hook-up", is_equal_approx(game.charge_time(), base_charge * 0.7))
	check("training: longer hose", game.hose_reach() == base_reach + 2)
	check("training: faster cutting and turnout", is_equal_approx(game.train_time(D.EXTRICATE_TIME, "cutting"), D.EXTRICATE_TIME * 0.75)
		and is_equal_approx(game.train_time(D.DOOR_TIME, "turnout"), D.DOOR_TIME * 0.6))
	check("training: bigger tank and faster driving on an engine", eng0 != null and is_equal_approx(eng0.tank_max(), D.ENGINE_TANK * 1.3)
		and is_equal_approx(eng0._move_speed(), base_drive * 1.1))
	c.nodes.append("veteran")
	check("training: veteran crews add 5% on top", is_equal_approx(game.walk_speed(), base_walk * 1.15 * 1.05)
		and is_equal_approx(c.mult("pump"), 1.2 * 1.05))
	check("crew nodes are in the game now (no Soon!)", c.unlock_block("walk") != "soon")
	c.nodes.clear()
	# Incidents tree: electrical + CO2, car fire and fuel leak only once bought.
	check("incidents off without their nodes", not game.incident_on("electric") and not game.incident_on("car_fire")
		and not game.incident_on("fuel_leak"))
	var acc_before: int = game.accidents.size()
	game.incident_dir.dispatch({"kind": "accident", "trapped": 0, "fire": false})
	check("no car crash while Car crash is locked", game.accidents.size() == acc_before)
	var cf_before: int = game.car_fires.size()
	var b_before: int = game.last_fire_b
	game.incident_dir.dispatch({"kind": "car_fire"})
	check("a car fire alarm while car fires are locked: a house fire instead", game.car_fires.size() == cf_before
		and game.last_fire_b >= 0 and game.last_fire_b != b_before, "building %d -> %d" % [b_before, game.last_fire_b])
	check("no CO2 on C while electrical is locked", game.next_agent(D.Agent.FOAM) == D.Agent.WATER)
	check("electric node waits for the one before it", c.unlock_block("electric") == "before")
	var gq := FireGrid.new()
	gq.map = game.grid.map
	gq.electric = false
	gq.setup(7, 1.0)
	check("no electrical buildings while locked", not D.Fire.ELECTRIC in gq.building_hazard)
	var gq2 := FireGrid.new()
	gq2.map = game.grid.map
	gq2.setup(7, 1.0)
	check("... and there are some once unlocked", D.Fire.ELECTRIC in gq2.building_hazard)
	c.nodes = ["electric"]
	check("electric node on: CO2 back on C", game.incident_on("electric") and game.next_agent(D.Agent.FOAM) == D.Agent.CO2)
	c.nodes.clear()
	c.nodes.clear()
	# During a shift: the menu sheet opens the skill trees, the shift pauses while they are
	# open, and a decoration bought there stands on the station at once.
	c.nodes = ["flag", "paint", "flowers"]
	c.lifetime = 10
	c.spent = 0
	game.start_mission(0, 4248)
	game.paused = false
	var trees_page = game.hud.skill_trees
	var sheet_rows: Array = game.hud.hud_menu.find_children("*", "Button", true, false) \
		.filter(func(b): return b.text == tr("shift_done.skill_trees"))
	check("shift: the menu sheet has a Skill trees row", sheet_rows.size() == 1)
	if sheet_rows.size() == 1:
		sheet_rows[0].pressed.emit()
	check("... it opens the skill trees and pauses the shift", trees_page.visible and game.paused)
	trees_page.select("dog")
	trees_page.unlock_button.pressed.emit()
	check("a decoration bought mid-shift stands on the station at once", c.has("dog") and game.station.deco.dog != null)
	trees_page.close()
	check("closing the skill trees goes on with the shift", not trees_page.visible and not game.paused)
	await _shift_settings_tests()
	c.nodes.clear()
	# Practice earns nothing.
	game.practice = true
	game.start_mission(0, 4244)
	before = c.lifetime
	game._end_mission(true, "test")
	check("practice earns no stars", c.lifetime == before and game.last_stars.is_empty())
	game.practice = false
	# Clean up: back to the player's save dir (never written by tests).
	for f in DirAccess.get_files_at(tdir):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tdir.path_join(f)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tdir))
	sv.dir = sv.DEFAULT_DIR
	sv.active = 1
	_open_all_marks()
	game.set_menu_state()
	game.station_mgr.reset_station()


## Now and then (by day) a crew drills on the practice yard in front of its bay; drilling
## fills the meter that makes hose laying faster; a vehicle called out mid-drill opens
## its door at once but waits for its team to walk back in.
func _drill_tests() -> void:
	game.station_mgr.reset_station()
	_quiet_start()
	var py = game.practice_yard
	var g: FireGrid = game.grid
	game.step(DT)
	check("no drill the moment a shift starts", py.drills.is_empty(), "%d" % py.drills.size())
	check("drill meter starts empty: hoses at normal speed", py.drill < 0.05 and absf(game.hose_speed_mult() - 1.0) < 0.02)
	var t := 0.0
	while py.drills.is_empty() and t < D.DRILL_GAP_MAX:
		game.step(1.0)
		t += 1.0
	check("... but a crew comes out to drill before long", not py.drills.is_empty(), "after %.0fs" % t)
	var k0: int = py.drills.keys()[0]
	var d0: Dictionary = py.drills[k0]
	var left: float = d0.left
	check("a drill lasts %d-%ds" % [int(D.DRILL_SECS_MIN), int(D.DRILL_SECS_MAX)], left >= D.DRILL_SECS_MIN - 1.0 and left <= D.DRILL_SECS_MAX)
	var t2 := 0.0
	while py.drills.has(k0) and t2 < D.DRILL_SECS_MAX + 15.0:
		game.step(0.5)
		t2 += 0.5
	check("then they pack up and walk back in", not py.drills.has(k0), "still out after %.0fs" % t2)
	for i in int((D.DOOR_HOLD + 4.0) / 0.5):
		game.step(0.5)
	check("... and their gate comes down behind them", game.station.door_amount(k0) < 0.1 or py.drills.has(k0), "%.2f" % game.station.door_amount(k0))
	# Night: no new drills.
	for k in py.drills.keys():
		py._stop(k)
	var night0: float = game.daylight.night
	game.daylight.night = 1.0
	for k in g.station_bays.size():
		py.wait[k] = 0.0
	for i in 4:
		py.advance(0.5)
	check("nobody drills at night", py.drills.is_empty())
	check("no drill, no star", not py.star.visible)
	game.daylight.night = night0
	# Every exercise: out, gear set, the team stays on its lane.
	var ex_ok := []
	for kind in py.EX_COUNT:
		py.start_drill(0, kind)
		var tt := 0.0
		while py.drills[0].out and tt < 15.0:
			game.step(DT)
			tt += DT
		var on_lane := true
		for i in 60:
			game.step(DT)
			var c: Vector2i = game.world_to_cell((py.drills[0].crew[0] as Node3D).global_position)
			on_lane = on_lane and (c in g.bay_yard(0))
		var gear := 0
		for n in (py.drills[0].node as Node3D).get_children():
			gear += 1 if (n as Node3D).visible else 0
		if py.drills[0].out or not on_lane or gear < 2:
			ex_ok.append("%d: out %s, lane %s, gear %d" % [kind, py.drills[0].out, on_lane, gear])
		py._stop(0)
	check("all %d exercises run on their own lane with their gear" % py.EX_COUNT, ex_ok.is_empty(), "%s" % [ex_ok])
	# Never more than two teams out at once, even with four vehicles home.
	game.station_vehicles.assign(["engine", "carrier", "engine", "carrier"])
	_quiet_start()
	g = game.grid
	py = game.practice_yard
	var most := 0
	for k in g.station_bays.size():
		py.wait[k] = 0.0
	for i in 200:
		game.step(1.0)
		most = maxi(most, py.drills.size())
	check("at most %d teams drill at once (4 vehicles home)" % py.MAX_DRILLS, most == py.MAX_DRILLS, "%d" % most)
	game.station_mgr.reset_station()
	_quiet_start()
	g = game.grid
	py = game.practice_yard
	# Both teams out: the gates go up, they walk out, then drill.
	py.start_drill(0)
	py.start_drill(1)
	check("a drill starts behind the gate, not out on the yard", py.drills[0].out and not (py.drills[0].crew[0] as Node3D).visible)
	var t_out := 0.0
	var gate_up_first := true
	while (py.drills[0].out or py.drills[1].out) and t_out < 15.0:
		game.step(DT)
		t_out += DT
		if (py.drills[0].crew[0] as Node3D).visible and game.station.door_amount(0) < 1.0:
			gate_up_first = false
	check("the gate goes up, then the team walks out to its spot", not py.drills[0].out and not py.drills[1].out and gate_up_first and t_out > 0.5, "%.1fs" % t_out)
	var gate_open := true
	for i in 40:
		game.step(DT)
		gate_open = gate_open and game.station.door_open(0) and game.station.door_open(1)
	check("the gates stay up while the teams are outside", gate_open)
	var lanes_clear := true
	for k in py.drills:
		for f in py.drills[k].crew:
			if not (game.world_to_cell((f as Node3D).global_position) in g.bay_yard(k)):
				lanes_clear = false
	check("drill teams stay on their own bay's yard", lanes_clear and py.drills.size() == 2)
	for k in py.drills:
		py.drills[k].left = 9999.0
	py.drill = 0.0
	var t3 := 0.0
	while t3 < D.DRILL_TIME + 1.0:
		py.advance(1.0)
		t3 += 1.0
	check("after a long drill the crews are trained: hoses %d%% faster" % int(D.DRILL_BONUS * 100), py.trained() and absf(game.hose_speed_mult() - (1.0 + D.DRILL_BONUS)) < 0.01)
	check("a full gold star over the drilling team says so", py.star != null and py.star.visible and py._star_fill.visible and py._star_fill.scale.x >= 0.99)
	# Called out mid-drill: door up at once, the engine waits for its team.
	var e = game.station_mgr.bay_vehicle(0)
	var road: Vector2i = game.park_spot(game.station_gate() + Vector2i(1, 0), e._park_ok, e)
	e.order_move(road)
	for i in 4:
		game.step(DT)
	check("called out mid-drill: the engine waits in the bay", py.crew_out(0) and g.station_set.has(e.cell), "at %s" % e.cell)
	check("... its team packs up and heads in", py.drills[0].back)
	var door_seen := false
	var left_bay := -1.0
	var crew_in := -1.0
	var t4 := 0.0
	while t4 < 40.0 and left_bay < 0.0:
		game.step(DT)
		t4 += DT
		door_seen = door_seen or (game.station.door_amount(0) > 0.5 and py.crew_out(0))
		if crew_in < 0.0 and not py.crew_out(0):
			crew_in = t4
		if left_bay < 0.0 and not g.station_set.has(e.cell):
			left_bay = t4
	check("... the door goes up while they walk back", door_seen)
	check("... and the engine leaves once they are in", crew_in >= 0.0 and left_bay >= crew_in, "in %.1fs, out %.1fs" % [crew_in, left_bay])
	check("the other bay's drill carries on", py.drills.has(1) and not py.drills[1].back)
	run_until(func(): return e.cell == road, 60.0)
	check("the engine drives out across the yard to the road", e.cell == road, "at %s" % e.cell)
	# All out: the meter sinks.
	for k in g.station_bays.size():
		var v = game.station_mgr.bay_vehicle(k)
		if v != null:
			v.at_home = false
	var before: float = py.drill
	for i in 20:
		game.step(1.0)
	check("with every vehicle out the drill meter sinks", py.drill < before, "%.2f -> %.2f" % [before, py.drill])
	game.station_mgr.reset_station()


## Real time played per save slot, in a scratch folder of its own.
func _play_time_tests() -> void:
	var sv = game.saves
	var tdir := "user://_test_playtime"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(tdir))
	for f in DirAccess.get_files_at(tdir):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tdir.path_join(f)))
	sv.dir = tdir
	sv.set_active(1)
	var stored := func(k: int) -> float: return float(sv.slot_info(k).play_time)
	var near := func(a: float, b: float) -> bool: return absf(a - b) < 0.1
	# A save from before play time: everything else in it stays as it is.
	var old := ConfigFile.new()
	old.set_value("station", "bank", 777)
	old.set_value("station", "bays", ["engine", "carrier", "engine"])
	old.set_value("best", "Normal", 123)
	old.set_value("career", "lifetime", 12)
	old.set_value("meta", "shifts", 4)
	old.set_value("meta", "last_played", 1000)
	old.save(sv.slot_path(1))
	game.use_slot(1)
	check("a save without play time loads as 0", stored.call(1) == 0.0 and game.bank == 777)
	sv.add_play_time(0.4)
	check("play time is not written every frame", stored.call(1) == 0.0 and near.call(sv.play_unsaved, 0.4))
	sv.save_play_time()
	var now := ConfigFile.new()
	now.load(sv.slot_path(1))
	var kept := near.call(float(now.get_value("meta", "play_time", 0.0)), 0.4) as bool
	now.erase_section_key("meta", "play_time")
	check("writing it changes nothing else in the save, last played included", kept
		and now.encode_to_text() == old.encode_to_text())
	for i in 121:
		sv.add_play_time(0.5)
	check("a long shift writes it now and then", stored.call(1) >= 60.0 and sv.play_unsaved < 1.0)
	sv.save_play_time()
	var before: float = stored.call(1)
	sv.add_play_time(7200.0)
	sv.add_play_time(-5.0)
	sv.save_play_time()
	check("hours asleep in one step add half a second at most", near.call(stored.call(1), before + 0.5))
	# Real frames of a shift: 0.4 s each on the wall clock, whatever the game does with it.
	_quiet_start()
	var frame := func() -> float:
		var had: float = sv.play_unsaved
		game.manual_step = false
		game._last_real_ms = Time.get_ticks_msec() - 400
		game._process(0.0)
		game.manual_step = true
		return sv.play_unsaved - had
	var normal: float = frame.call()
	game.fast_forward = true
	var fast: float = frame.call()
	game.fast_forward = false
	game.manual_slow = true
	var slow: float = frame.call()
	game.manual_slow = false
	game.paused = true
	var held: float = frame.call()
	game.paused = false
	Engine.time_scale = 1.0
	check("a frame counts its real time at normal, fast and slow speed and in the pause",
		[normal, fast, slow, held].all(func(v: float): return near.call(v, 0.4)), str([normal, fast, slow, held]))
	game.practice = true
	var practising: float = frame.call()
	game.practice = false
	game.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	var asleep: float = frame.call()
	var flushed: bool = sv.play_unsaved == 0.0
	game.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	game.demo = true
	var counts_demo: bool = game._slot_time_runs()
	game.demo = false
	check("practice, test map, menu city and a sleeping app don't count", practising == 0.0 and asleep == 0.0 and not counts_demo)
	check("a tablet putting the app away saves the time", flushed)
	before = stored.call(1)
	frame.call()
	game.set_menu_state()
	check("leaving to the menu saves it", sv.play_unsaved == 0.0 and near.call(stored.call(1), before + 0.4))
	check("the menu doesn't count", frame.call() == 0.0)
	_quiet_start()
	before = stored.call(1)
	frame.call()
	game._end_mission(true, "test")
	check("the end of a shift saves it", sv.play_unsaved == 0.0 and near.call(stored.call(1), before + 0.4))
	check("the shift done card doesn't count", frame.call() == 0.0)
	_quiet_start()
	before = stored.call(1)
	frame.call()
	game.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	check("closing the window saves it", near.call(stored.call(1), before + 0.4))
	# Slots: the time goes to the slot it was played in; an unused one stays unused.
	before = stored.call(1)
	sv.add_play_time(0.5)
	game.use_slot(2)
	check("switching slots books the time to the slot left", near.call(stored.call(1), before + 0.5) and sv.play_unsaved == 0.0)
	sv.add_play_time(0.5)
	sv.save_play_time()
	check("play time alone doesn't make a slot used", not sv.slot_used(2))
	game.use_slot(1)
	check("... nor does it move to another slot", near.call(stored.call(1), before + 0.5) and sv.play_unsaved == 0.0)
	sv.set_active(2)
	sv.set_value("station", "bank", 500)
	sv.set_active(1)
	check("each slot has its own time", stored.call(2) == 0.0 and stored.call(1) > 60.0)
	# The Saves card shows it, and seconds alone don't rebuild the card.
	var card = game.hud.saves_card
	game.set_menu_state()
	sv.set_value("meta", "play_time", 3 * 3600 + 20 * 60 + 5)
	card.open()
	var cards: Array = card.row.get_children().filter(func(c): return not c.is_queued_for_deletion())
	var shown: Array = []
	for c: Control in cards:
		for pic: TextureRect in c.find_children("*", "TextureRect", true, false):
			if pic.texture == load("res://scripts/ui/icons.gd").tex("hourglass", 32):
				shown.append((pic.get_parent().get_child(1) as Label).text)
	check("the Saves card shows it on every used slot, with its own picture", shown == ["3 h 20 min", "0 min"], str(shown))
	var first: Node = cards[0]
	var cfg := ConfigFile.new()
	cfg.load(sv.slot_path(1))
	cfg.set_value("meta", "play_time", 3 * 3600 + 20 * 60 + 40)
	cfg.save(sv.slot_path(1))
	card.refresh()
	var same: bool = not first.is_queued_for_deletion()
	cfg.set_value("meta", "play_time", 3 * 3600 + 21 * 60)
	cfg.save(sv.slot_path(1))
	card.refresh()
	check("the card is rebuilt for a new minute, not for a second", same and first.is_queued_for_deletion())
	game.hud.close_cards()
	check("text: minutes under an hour, then hours and minutes", sv.play_text(0.0) == "0 min" and sv.play_text(59.9) == "0 min"
		and sv.play_text(3599.0) == "59 min" and sv.play_text(3600.0) == "1 h 0 min" and sv.play_text(12000.0) == "3 h 20 min")
	TranslationServer.set_locale("de")
	var german: String = "%s / %s" % [sv.play_text(3599.0), sv.play_text(12000.0)]
	TranslationServer.set_locale("en")
	check("... in German too", german == "59 Min. / 3 Std. 20 Min.", german)
	# Deleting starts the slot at 0 again, unsaved time included.
	sv.add_play_time(0.5)
	game.delete_slot(1)
	sv.set_value("station", "bank", D.START_BANK)
	check("a deleted slot starts at 0 again", sv.slot_used(1) and stored.call(1) == 0.0)
	for f in DirAccess.get_files_at(tdir):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tdir.path_join(f)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tdir))
	sv.dir = sv.DEFAULT_DIR
	sv.active = 1
	sv.play_unsaved = 0.0
	sv.unattended = true
	game.manual_step = false
	sv.add_play_time(0.5)
	game.manual_step = true
	check("shifts run by a tool add nothing to the player's own slots", sv.play_unsaved == 0.0)
	game.use_slot(1)
	game.station_mgr.reset_station()
	_open_all_marks()


# ------------------------------------------------------------------ debug test map

## The debug modal's test map (test_map.gd): one bay per vehicle type with its vehicle in,
## a burning house per fire type that neither spreads nor goes out, a road loop with traffic,
## a hospital and a shop's lot, no alarms, the debug modal's incident buttons, the save slot
## untouched, and the way back to the menu.
func _test_map_tests() -> void:
	var sv = game.saves
	var old_dir: String = sv.dir
	var tdir := "user://_test_testmap"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(tdir))
	for f in DirAccess.get_files_at(tdir):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tdir.path_join(f)))
	sv.dir = tdir
	sv.active = 1
	game.career.load_slot()
	game.bank = 777
	game.station_vehicles.assign(["engine", "carrier"])
	game.station_mgr.save_station()
	game.career.lifetime = 12
	game.career.save()
	var slot_before := FileAccess.get_file_as_string(sv.slot_path(1))
	var stars_before: int = game.career.lifetime
	# Opened from the debug modal: a labelled button with a picture, big enough to tap.
	game.set_menu_state()
	var dm = game.hud.debug_modal
	dm.open()
	var btn: Button = dm.test_map_button
	check("debug modal: a Test map button with an icon, touch size", btn.visible and btn.text.contains("Test map") and btn.icon != null
		and btn.custom_minimum_size.y >= game.hud.TOUCH_MIN and not dm.test_map_leave.visible)
	btn.pressed.emit()
	var g: FireGrid = game.grid
	var kinds: Array[String] = game.tmap.vehicle_types()
	var vp: Vector2 = game.get_viewport().get_visible_rect().size
	check("it starts with all its bays in the middle of the view", absf(_station_on_screen(kinds.size()).get_center().x - vp.x * 0.5) < 2.0)
	check("the button starts the test map as a practice shift", game.test_map and game.practice and game.in_mission() and not dm.visible)
	check("the map is the fixed layout", g.map == game.tmap.layout() and game.tmap.layout() == game.tmap.layout())
	check("one bay per vehicle type", g.station_bays.size() == kinds.size() and kinds.size() == D.VEHICLE_INFO.size()
		and game.station_vehicles == kinds, "%d bays" % g.station_bays.size())
	var all_in := true
	for k in kinds.size():
		var v: Node3D = game.station_mgr.bay_vehicle(k)
		var right: bool = v != null and v.at_home and g.station_set.has(v.cell) and (kinds[k] != "carrier" or v.kind == MobileUnitScript.Kind.TRANSPORT) \
			and (D.vehicle_kind(kinds[k]) != "engine" or v.vtype == kinds[k])
		all_in = all_in and right
	check("each bay holds its vehicle, parked inside", all_in)
	check("traffic, but no pedestrians, alarms or victims", game.traffic != null and game.pedestrians == null and game.schedule.is_empty()
		and game.victims.is_empty() and game.accidents.is_empty())
	check("a hospital with four ambulance bays and a shop's parking lot", g.hospital_bays.size() == 4 and g.park_lots.size() == 1)
	check("tow trucks can come in over the map edge", not game.traffic.entries.is_empty() and not game.traffic.exits.is_empty())
	# The roads make a loop: from the top road to the branch without the road past the bays.
	var hy: int = game.tmap.road_row()
	var west: int = game.tmap.ROAD_X + 1
	var loop := g.bfs_path(Vector2i(west + 1, game.tmap.TOP_Y), {Vector2i(west + 1, hy): true},
		func(n: Vector2i): return n.x > west and g.is_street(n))
	check("the roads make a loop round the station's block", not loop.is_empty() and g.circle_set.is_empty())
	# A car coming in over the map edge and leaving there again drives round the loop: it does
	# not turn back at the junction beside the hospital.
	var tr = game.traffic
	var through: Array[Vector2i] = tr.car_path(tr.entries[0], tr.exits, func(c: Vector2i): return g.is_street(c))
	check("traffic leaving the way it came drives round the loop, no U-turn by the hospital",
		through.has(Vector2i(game.tmap.EAST_X, hy)) and through[through.size() - 1] == tr.exits.keys()[0],
		"%d tiles" % through.size())
	var types: Dictionary = game.tmap.house_types()
	check("a house per fire type", types.size() == 3 and types.values().has(D.Fire.NORMAL) and types.values().has(D.Fire.OIL)
		and types.values().has(D.Fire.ELECTRIC))
	var burning := 0
	var fires_ok := true
	for b: int in types:
		for c: Vector2i in g.building_tiles[b]:
			burning += 1
			fires_ok = fires_ok and g.is_burning(c) and g.ftype[g.idx(c)] == types[b] and g.pinned.has(c) and g.known[g.idx(c)] == 1
	check("every house burns with its type from the start", fires_ok and g.burning_count() == burning, "%d tiles" % burning)
	# Every burning tile can be reached on foot from the road in front of the bays.
	var reach := true
	for b: int in types:
		var goals := {}
		for c: Vector2i in g.building_tiles[b]:
			for d in FireGrid.DIRS:
				var n: Vector2i = c + d
				if g.in_bounds(n) and g.mat[g.idx(n)] != D.Mat.BUILDING:
					goals[n] = true
		var path := g.bfs_path(g.bay_mouth(0), goals, func(n: Vector2i): return g.mat[g.idx(n)] != D.Mat.BUILDING)
		reach = reach and not path.is_empty() and path.size() >= 4
	check("hose and attack crews can walk from the road to every house", reach)
	# Left alone it burns on: no spread, no burn-out, no alarm, no end card.
	for i in 400:
		game.step(1.0)
	check("ten minutes on: still the same fires, nothing spread or lost", g.burning_count() == burning and game.buildings_lost == 0
		and game.alarms_run == 0 and game.state == game.State.PLAYING and game.last_stars.is_empty(), "%d burning" % g.burning_count())
	# Every agent on every fire: it is knocked back, never out, never to the next tile.
	var knocked := true
	var stays := true
	for b: int in types:
		var c: Vector2i = g.building_tiles[b][0]
		var t: int = types[b]
		for agent in [D.Agent.WATER, D.Agent.FOAM, D.Agent.CO2]:
			for i in 40:
				g.apply_agent(c, agent, 1.0)
			stays = stays and g.is_burning(c)
			if D.EFFECT[agent][t] < 0.0:
				knocked = knocked and g.intensity[g.idx(c)] <= g.PIN_FLOOR + 0.001
	check("a helpful agent knocks the fire right down", knocked)
	check("... but it stays lit", stays and g.burning_count() == burning, "%d burning" % g.burning_count())
	for i in 60:
		game.step(1.0)
	var back := true
	for b: int in types:
		back = back and g.intensity[g.idx(g.building_tiles[b][0])] > 0.5
	check("... and it grows back", back and g.burning_count() == burning)
	# Bays are numbered left to right on screen, and the keys 1-5 pick them in that order.
	check("bays run left to right on screen", _bays_left_to_right(), "")
	var keys_ok := true
	var roofs := ""
	var roofs_ok := true
	for k in kinds.size():
		game._set_selected(null)
		var ev := InputEventKey.new()
		ev.physical_keycode = (KEY_1 + k if k < 9 else KEY_0)
		ev.pressed = true
		game.view.handle(ev)
		keys_ok = keys_ok and game.selected != null and game.selected == game.station_mgr.bay_vehicle(k)
		# The number on its roof is that of its bay (FIREGAME-192).
		var roof: Node3D = game.station_mgr.bay_vehicle(k).roof_number
		roofs += roof.number + " "
		roofs_ok = roofs_ok and roof.number == str(k + 1) and roof.visible \
			and roof.get_children().any(func(m: Node) -> bool: return m.mesh != null)
	check("keys 1-%d each select their bay's vehicle" % kinds.size(), keys_ok)
	check("every vehicle has the number of its bay on its roof", roofs_ok and roofs == "1 2 3 4 5 6 7 8 9 10 ", roofs)
	var moved: Node3D = game.station_mgr.bay_vehicle(0)
	moved.bay = 3
	check("... it follows a change of bay", moved.roof_number.number == "4")
	moved.bay = -1
	check("... and is gone without a bay", moved.roof_number.number == "" and not moved.roof_number.visible)
	moved.bay = 0
	_test_map_incidents()
	# Nothing of it reaches the save.
	game.money += 900
	game.bank = int(game.money)
	game.station_mgr.save_station()
	game._save_best(99999)
	check("the player's slot is untouched, no stars", FileAccess.get_file_as_string(sv.slot_path(1)) == slot_before
		and game.career.lifetime == stars_before)
	# Back to the menu: End shift, no result card; the player's own station returns.
	dm.open()
	check("debug modal in the test map: a way back instead of the opener", dm.test_map_leave.visible and not btn.visible)
	check("End shift is on the menu sheet", game.hud.end_shift_button.visible)
	dm.close()
	game.end_shift()
	check("End shift leaves the test map for the menu", not game.test_map and not game.practice and game.state == game.State.MENU
		and game.bank == 777 and game.station_vehicles.size() == 2)
	# A normal shift: End shift is on the menu sheet too and leaves for the menu.
	var was_endless: bool = game.endless
	game.endless = false
	game.start_mission(1, 5)
	check("End shift is on the menu sheet in a normal shift", game.hud.end_shift_button.visible)
	game.end_shift()
	check("End shift leaves a normal shift for the menu", game.state == game.State.MENU)
	game.endless = was_endless
	game.station_vehicles.assign(["engine", "carrier", "engine_gtlf", "engine_lf8", "engine_lf16"])
	game.start_mission(1, 5)
	var real_keys := true
	for k in 5:
		game._set_selected(null)
		var rk := InputEventKey.new()
		rk.physical_keycode = KEY_1 + k
		rk.pressed = true
		game.view.handle(rk)
		real_keys = real_keys and game.selected != null and game.selected == game.station_mgr.bay_vehicle(k)
	check("real town with five bays: keys 1-5 pick bays 1-5", real_keys)
	check("in the real town too, bays run left to right", _bays_left_to_right() and game.grid.station_bays.size() == D.MAX_BAYS)
	check("a normal shift afterwards has the town back", not game.test_map and game.grid.map == Districts.layout(game.home_town)
		and game.traffic != null)
	game.set_menu_state()
	sv.dir = old_dir
	game.station_mgr.reset_station()  # (never saved in a test run) back to the starting station
	_open_all_marks()  # (the slot loaded above reset the career the other suites rely on)


## Bay k stands further right on screen than bay k-1 (default view), for every bay.
func _bays_left_to_right() -> bool:
	var g: FireGrid = game.grid
	var last := -INF
	for c in g.station_bays:
		var x: float = game.camera.unproject_position(game.cell_to_world(c)).x
		if x <= last:
			return false
		last = x
	return true


## Ladder truck (DLK): data, the star lock, buy and swap, the kit model, and the rig's states and poses.
func _ladder_truck_tests() -> void:
	var LT = load("res://scripts/units/ladder_truck.gd")
	var UK = load("res://scripts/world/unit_kit.gd")
	var IC = load("res://scripts/ui/icons.gd")
	var sm = game.station_mgr
	var stars: int = game.career.lifetime
	var info: Dictionary = D.VEHICLE_INFO.get("ladder", {})
	check("ladder: stats, size, beacon fit and rear axle are all there", not info.is_empty() and D.vehicle_kind("ladder") == "ladder"
		and info.cost == 900 and is_equal_approx(float(info.speed), 0.85) and not info.deck_gun and info.tank == 0.0
		and D.VEHICLE_SIZE.has("ladder") and D.VEHICLE_STRETCH.has("ladder") and D.VEHICLE_REAR_AXLE.has("ladder")
		and D.fits_bay("ladder"))
	check("ladder: outrigger width is data for placing it", is_equal_approx(D.LADDER_OUTRIGGER_WIDTH, 3.0) and is_equal_approx(LT.outrigger_width(), 3.0)
		and D.LADDER_OUTRIGGER_LENGTH > 0.0)
	var mark: Dictionary = D.bar_mark("ladder")
	check("ladder: the 16 star bar mark is a real unlock", int(mark.get("stars", 0)) == 16 and not mark.has("soon") and mark.where == "vehicles")
	var icons_ok: bool = IC.tex("ladder") != null and IC.tex("reach") != null and IC.tex("no_tank") != null
	check("ladder: truck, reach and no-tank icons exist", icons_ok)
	var parts_ok := true
	for m in ["ladder", "ladder_crew", "ladder_beam", "ladder_leg", "ladder_turntable", "ladder_sec1", "ladder_sec2", "ladder_sec3",
			"ladder_ram_body", "ladder_ram_rod", "ladder_basket", "ladder_rails", "ladder_flap", "ladder_gun_riser", "ladder_gun_head"]:
		var mi = UK.make(m, StandardMaterial3D.new())
		parts_ok = parts_ok and mi != null and mi.mesh != null
		if mi:
			mi.free()
	check("ladder: every kit part exists", parts_ok)
	# The pivot table of the rig matches the kit's node origins.
	var piv: Dictionary = LT.pivots()
	var piv_ok := not piv.is_empty()
	for m in piv:
		piv_ok = piv_ok and UK.origin(m).distance_to(LT.pt(piv[m].x, piv[m].y, piv[m].z)) < 0.02
	check("ladder: the rig's pivot table matches the kit", piv_ok)
	# Folded, the whole model fits the stated size.
	var holder := Node3D.new()
	root.add_child(holder)
	var body = UK.make("ladder", StandardMaterial3D.new())
	holder.add_child(body)
	var rig0 = LT.new()
	rig0.setup(body, StandardMaterial3D.new())
	rig0.set_pose_folded()
	var box := AABB()
	var first := true
	var stack: Array = [body]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		if n is MeshInstance3D and n.visible and n.mesh != null:
			var bb: AABB = (n as MeshInstance3D).global_transform * n.mesh.get_aabb()
			box = bb if first else box.merge(bb)
			first = false
	var sz: Array = D.VEHICLE_SIZE["ladder"]
	check("ladder: folded, the model stays inside its stated size", box.size.x <= sz[1] + 0.05 and box.size.z <= sz[0] + 0.05
		and box.end.y <= D.BAY_MAX_VEHICLE_HEIGHT + 0.02, "%s" % box.size)
	holder.free()
	# Star lock, buy and swap.
	game.set_menu_state()
	sm.reset_station()
	game.bank = 5000
	game.career.lifetime = 0
	check("ladder: locked below 16 stars, not for sale or swap", sm.vehicle_lock("ladder") == 16 and not sm.buy_vehicle(2, "ladder")
		and not sm.swap_vehicle(0, "ladder"))
	var pk: Control = game.hud.picker
	pk.open_swap(0)
	check("ladder: the picker hides it while locked", not pk.cards.has("ladder"))
	pk.close()
	game.career.lifetime = 16
	check("ladder: at 16 stars it is in the shop", sm.vehicle_lock("ladder") == 0)
	pk.open_swap(0)
	check("ladder: its card shows", pk.cards.has("ladder"))
	pk._tap("ladder")
	pk._tap("ladder")
	check("ladder: two taps swap it into the bay", game.station_vehicles[0] == "ladder")
	var save_ok: bool = sm._fallback_vehicle("ladder_future") == "ladder" and sm._fallback_vehicle("zzz") == "engine"
	check("ladder: unknown ids from a newer save fall back sensibly", save_ok)
	sm.reset_station()
	game.career.lifetime = stars
	# The vehicle in a bay and the rig states.
	game.career.lifetime = 16
	_quiet_start()
	game.bank = 5000
	var van: Node3D = sm.spawn_vehicle("ladder")
	check("ladder: spawns as a van with a rig, folded", van != null and van.ladder != null and van.ladder.is_stowed() and van.vtype == "ladder")
	var rig = van.ladder
	check("ladder: its crew sit aboard as helmets of the ladder model", van.helmets != null)
	var cl: Callable = func(a: float, b: float) -> bool: return absf(a - b) < 0.01
	check("ladder: deploy starts a move, the truck can't drive", rig.deploy() and rig.blocks_driving() and van._move_speed() == 0.0)
	var got := run_until(func(): return rig.is_deployed(), 120.0)
	check("ladder: deploy ends deployed, legs down, ladder at the ready angle", got and cl.call(rig.beam_e, 1.0) and cl.call(rig.leg_d, 1.0)
		and cl.call(rig.elev, LT.READY_ELEV) and rig.blocks_driving(), "elev %f" % rig.elev)
	var level := true
	for pose in [[0.0, 30.0, 0.5], [90.0, 50.0, 1.0], [-170.0, 10.0, 0.7], [200.0, 70.0, 0.2]]:
		rig.move_to(pose[0], pose[1], pose[2])
		rig.finish_now()
		level = level and rig.basket.global_basis.y.dot(Vector3.UP) > 0.999 and cl.call(rig.elev, pose[1]) and cl.call(rig.ext, pose[2])
	check("ladder: move_to reaches poses (full 360 turn range), the basket stays level", level)
	rig.move_to(0.0, LT.READY_ELEV, 0.0)
	_fin(rig)
	check("ladder: spin(360) returns to the heading and frees the legs for stowing", rig.spin(1) and _fin(rig) and cl.call(fposmod(rig.turn, 360.0), 0.0)
		and not rig.busy())
	var g: Dictionary = LT.ground_pose()
	check("ladder: go_ground puts the basket floor on the ground behind the truck", rig.go_ground() and _fin(rig)
		and absf(rig.basket_point().y) < 0.15 and rig.basket_point().z > 0.0 and cl.call(fposmod(rig.turn, 360.0), 180.0) and cl.call(rig.ext, g.ext),
		"%s" % rig.basket_point())
	var crew_ok: bool = rig.crew_in_basket == LT.CREW and rig.crew_out and not van.helmets.visible
	for fig in rig._crew_nodes:
		crew_ok = crew_ok and fig.get_parent() == rig.basket
	check("ladder: boarding, the cab crew walks into the basket (helmets gone from the cab)", crew_ok, "%d" % rig.crew_in_basket)
	check("ladder: leave_ground lifts it back to the ready angle", rig.leave_ground() and _fin(rig) and rig.is_deployed()
		and cl.call(rig.flap, 0.0))
	rig.go_ground()
	_fin(rig)
	check("ladder: a second boarding finds the crew already aboard", rig.crew_in_basket == LT.CREW and rig._crew_nodes.size() == LT.CREW)
	check("ladder: moving the ladder straight from the ground shuts the flap first", rig.move_to(90.0, 30.0, 0.3) and _fin(rig)
		and cl.call(rig.flap, 0.0) and rig.crew_in_basket == LT.CREW)
	var ram_flat := Vector2(rig.ram_body.position.x, rig.ram_body.position.z)
	check("ladder: the lifting ram is pinned on the turntable's ring plate", ram_flat.length() < 1.0 * LT.U
		and rig.ram_body.position.y > 0.0 and rig.ram_body.position.y < 0.3 * LT.U, "%s" % rig.ram_body.position)
	check("ladder: stow folds back to the exact travelling pose", rig.stow() and _fin(rig) and rig.is_stowed()
		and cl.call(rig.turn, 0.0) and cl.call(rig.elev, 0.0) and cl.call(rig.ext, 0.0) and cl.call(rig.beam_e, 0.0) and cl.call(rig.leg_d, 0.0)
		and not rig.blocks_driving() and van._move_speed() > 0.0)
	# Deck gun (Round 23): attack mode raises it once the legs are down; it aims within its limits.
	check("ladder: mode icons exist", IC.tex("mode_rescue") != null and IC.tex("mode_attack") != null)
	check("ladder: attack mode while folded keeps the gun down", rig.set_mode(LT.Mode.ATTACK) and _fin(rig) and cl.call(rig.gun, 0.0)
		and not rig.blocks_driving())
	rig.deploy()
	_fin(rig)
	var floor_y: float = rig.basket.global_position.y + LT.GUN_FLOOR * LT.U
	var tip_h: float = (rig.nozzle().pos.y - floor_y) / LT.U
	check("ladder: deployed in attack mode the gun is up, nozzle about 1.5 m over the floor", rig.gun_ready() and absf(tip_h - 1.5) < 0.12,
		"tip %.2f m" % tip_h)
	rig.aim_gun(80.0, 90.0)
	_fin(rig)
	check("ladder: the swivel head stops at 50 degrees each way and its tilt limit", cl.call(rig.gun_yaw, LT.GUN_YAW_MAX)
		and cl.call(rig.gun_pitch, LT.GUN_PITCH_MAX))
	rig.persons_aboard = 1
	check("ladder: the mode is locked while someone stands in the basket", not rig.set_mode(LT.Mode.RESCUE) and rig.mode == LT.Mode.ATTACK)
	rig.persons_aboard = 0
	check("ladder: rescue mode folds the gun onto the floor", rig.set_mode(LT.Mode.RESCUE) and _fin(rig) and cl.call(rig.gun, 0.0)
		and cl.call(rig.gun_yaw, 0.0) and not rig.gun_ready())
	rig.set_mode(LT.Mode.ATTACK)
	_fin(rig)
	check("ladder: stow folds the gun first, then everything else", rig.stow() and _fin(rig) and rig.is_stowed() and cl.call(rig.gun, 0.0)
		and not rig.blocks_driving())
	check("ladder: stowing, the basket crew walked back into the cab", rig.crew_in_basket == 0 and not rig.crew_out
		and rig._crew_nodes.is_empty() and not rig.crew_walking())
	_ladder_speed_tests(rig)
	van.sync_helmets()
	check("ladder: ... and their helmets show in the cab again", van.helmets.visible)
	check("ladder: rear roof beacons on the ladder truck, flashing with the bar", van.light_bar.rear.size() == 2)
	for vt in ["engine", "engine_gtlf"]:
		var bar = load("res://scripts/fx/beacons.gd").new()
		var host := Node3D.new()
		root.add_child(host)
		bar.setup(host, "engine", vt)
		bar.flash(0.0)
		var same: bool = bar.rear.size() == 2 and bar.rear[0].material_override == bar.beacons[0].material_override
		check("ladder: %s has rear roof beacons in step with its bar" % vt, same)
		host.free()
	_added_lamp_tests()
	game.career.lifetime = stars
	game.station_mgr.reset_station()


## The baked rear beacons and the ambulance's corner lights lie under lamps that flash, and the work
## and fog lamps shine at night (work lamps only while switched on).
func _added_lamp_tests() -> void:
	var Beacons = load("res://scripts/fx/beacons.gd")
	for pair in [["engine", "engine_gtlf"], ["engine", "ladder"], ["ambulance", "ambulance"]]:
		var id: String = pair[1]
		var model := UnitKitScript.make(id, StandardMaterial3D.new())
		root.add_child(model)
		var bar: Node3D = Beacons.new()
		bar.setup(model, pair[0], id)
		var lamps: Array = bar.rear + bar.corners.map(func(c): return c[0])
		var on_kit := true
		var seen := {}
		for m in lamps:
			var half: Vector3 = m.mesh.get_aabb().size * 0.5
			var kit := _lamp_aabb(model.mesh, m.position - half, m.position + half)
			on_kit = on_kit and kit.size != Vector3.ZERO and kit.get_center().distance_to(m.position) <= 0.02
		for i in 16:
			bar.flash(i * Beacons.CYCLE / 16.0)
			for m in lamps:
				if m.material_override.emission_enabled:
					seen[m] = true
		check("%s: every rear or corner light sits on the kit's and flashes" % id,
			lamps.size() == (4 if id == "ambulance" else 2) and on_kit and seen.size() == lamps.size())
		model.free()
	var dl: Node3D = load("res://scripts/world/daylight.gd").new()
	root.add_child(dl)
	dl.setup()
	var Headlights = load("res://scripts/fx/headlights.gd")
	for id in Headlights.LAMPS:
		var mid: String = D.VEHICLE_INFO[id].model if D.VEHICLE_INFO.has(id) else id
		var model := UnitKitScript.make(mid, StandardMaterial3D.new())
		root.add_child(model)
		var hl: Node3D = Headlights.new()
		model.add_child(hl)
		dl.update(0.0)
		hl.setup(model, dl, id)
		var lamp: SpotLight3D = hl.get_child(2)
		hl.set_work(true)
		var day: bool = lamp.visible
		dl.update(300.0)
		var night: bool = lamp.visible and lamp.light_energy > 1.0
		hl.set_work(false)
		var off: bool = lamp.visible != bool(Headlights.LAMPS[id][0][0])  # a fog lamp stays on
		check("%s: added lamps dark by day, lit at night, work lamps switch off" % id, not day and night and off)
		model.free()
	dl.free()


## At night the headlights of a vehicle in its bay do not shine through the shut door.
func _bay_beam_tests(eng: Node3D, car: Node3D) -> void:
	var dl: Node3D = game.daylight
	dl.update(300.0)  # night
	for v in [eng, car]:
		var beam: SpotLight3D = v.headlights.get_child(0)
		var bay: Dictionary = game.station.bays[v.bay]
		v._frame()
		var shut: bool = not beam.visible
		dl.update(300.0)  # the daylight controller must not switch it back on
		shut = shut and not beam.visible
		bay.open = 0.5
		v._frame()
		var half: float = beam.light_energy
		bay.open = 1.0
		v._frame()
		var full: float = beam.light_energy
		bay.open = 0.0
		v.model.position.x += 8.0  # out on the apron, the door shut behind it
		v._frame()
		var outside: bool = beam.visible and is_equal_approx(beam.light_energy, full)
		v.model.position.x -= 8.0
		v._frame()
		check("%s: headlights stop at the shut bay door, come through as it opens" % v.vtype,
			shut and half > 0.0 and half < full and full > 1.0 and outside and not beam.visible,
			"shut %s, half %.2f, full %.2f, outside %s" % [shut, half, full, outside])
	dl.update(game.mission_time)


## The setup multiplier (D.LADDER_SETUP_SPEED, the rig's speed_scale) scales legs, boarding and ladder
## moves alike, and leaves the deck gun and the carry to the kerb alone. Takes a stowed rig.
func _ladder_speed_tests(rig: Node3D) -> void:
	var LT = load("res://scripts/units/ladder_truck.gd")
	check("ladder speed: the rig takes the multiplier from the game data", is_equal_approx(rig.speed_scale, D.LADDER_SETUP_SPEED))
	var times := {}
	for s: float in [1.0, 0.5, 3.0]:
		rig.speed_scale = s
		rig.set_mode(LT.Mode.RESCUE)
		_fin(rig)
		var t := {}
		rig.deploy()
		t["legs"] = _rig_secs(rig, func() -> bool: return rig.leg_d >= 1.0)
		_fin(rig)
		rig.move_to(90.0, LT.READY_ELEV, 0.0)
		t["turn"] = _rig_secs(rig, func() -> bool: return not rig.busy())
		rig.go_ground()
		t["board"] = _rig_secs(rig, func() -> bool: return not rig.busy())
		rig.crew_carry([], rig.to_global(LT.ground_flap_spot() + Vector3(0.0, 0.0, 3.0)))
		t["carry"] = _rig_secs(rig, func() -> bool: return rig.carry_arrived())
		rig.crew_carry_back()
		t["carry back"] = _rig_secs(rig, func() -> bool: return not rig.crew_walking())
		rig.stow()
		t["stow"] = _rig_secs(rig, func() -> bool: return rig.is_stowed())
		rig.set_mode(LT.Mode.ATTACK)
		rig.deploy()
		_rig_secs(rig, func() -> bool: return rig.leg_d >= 1.0)
		t["gun"] = _rig_secs(rig, func() -> bool: return rig.gun_ready())
		_fin(rig)
		rig.stow()
		_fin(rig)
		times[s] = t
	for s: float in [0.5, 3.0]:
		var ok := true
		for k: String in times[s]:
			var want: float = times[1.0][k] / (1.0 if k in ["carry", "carry back", "gun"] else s)
			ok = ok and absf(times[s][k] - want) < 0.15
		check("ladder speed: x%.1f scales legs, turn, boarding and stowing, not the carry or the gun" % s, ok,
			"%s, normal %s" % [times[s], times[1.0]])
	rig.speed_scale = D.LADDER_SETUP_SPEED


## Seconds a rig runs until `done` holds (at most 300).
func _rig_secs(rig: Node3D, done: Callable) -> float:
	var t := 0.0
	while t < 300.0 and not done.call():
		rig.advance(0.02)
		t += 0.02
	return t


## Runs a rig's queued moves to their end; true so it can sit inside a check.
func _fin(rig: Node3D) -> bool:
	rig.finish_now()
	return true


## Ladder truck at work (PLAN.md P12 b, c): hydrant hook-up, the gun on a fire, an engine feeding it,
## a rescue from a high window, packing up to drive.
func _ladder_job_tests() -> void:
	var LT = load("res://scripts/units/ladder_truck.gd")
	var LJ = load("res://scripts/units/ladder_job.gd")
	var WPS = load("res://scripts/world/water_point.gd")
	var stars: int = game.career.lifetime
	game.career.lifetime = 16
	# A town with a tall building that has a road-side wall.
	var spot := {}
	for sd in [5, 3, 7, 11, 13, 17, 19, 23]:
		_quiet_start(sd)
		spot = _tall_window()
		if not spot.is_empty():
			break
	check("ladder job: a town with a tall building on a road", not spot.is_empty())
	if spot.is_empty():
		game.career.lifetime = stars
		return
	game.station_vehicles.append("ladder")  # high rescues only come with a ladder truck in the station
	var g = game.grid
	game.bank = 5000
	var van: Node3D = game.station_mgr.spawn_vehicle("ladder")
	var job: Node3D = van.job
	var rig: Node3D = van.ladder
	game.difficulty = 0  # Easy: the truck runs the whole job by itself (P12d)
	check("ladder job: on Easy the truck works by itself (no Legs / Board buttons)", not job.manual())
	# High victim: rescue crews leave them to the ladder truck.
	var v: Node3D = game.spawn_victim(VictimScript.Kind.TRAPPED, spot.cell)
	v.set_high(D.LADDER_STOREYS, spot.face)
	check("ladder job: someone waits at a 4th floor window", v.needs_ladder() and v.position.y > 3.0 * game.FLOOR_HEIGHT - 0.01)
	var crew_van: Node3D = game.station_mgr.spawn_vehicle("carrier")
	check("ladder job: a rescue crew won't go for them", not crew_van.dropped.order_rescue(v))
	# Sent to the person: drives, parks, sets up, the crew boards, the basket goes up to the window,
	# they step in, ride down and walk to the kerb.
	check("ladder job: tapping the person sends the truck", van.order_move(v.cell, v))
	# FIREGAME-138: the ladder never passes through a building on its way to the window.
	var clips := [0]
	var count_clips := func() -> void:
		if not rig.is_deployed():
			return
		var hinge: Vector3 = rig.elev_node.global_position
		var tip: Vector3 = rig.basket.global_position
		for i in range(1, 8):
			if job._in_building(hinge.lerp(tip, i / 10.0)):
				clips[0] += 1
	var ok := run_until(func():
		count_clips.call()
		return job.job == LJ.Job.UP or job.job == LJ.Job.STEP_IN, 300.0)
	check("ladder job: parked, deployed, crew aboard, the basket goes up for them", ok and rig.is_deployed()
		and rig.crew_in_basket == LT.CREW, "job %d st %d" % [job.job, van.st])
	var to_axis: Vector3 = job.axis_point() - v.window
	check("ladder job: it parked on the road in front of the person's wall", Vector2(to_axis.x, to_axis.z).dot(
		Vector2(v.window_face.x, v.window_face.z)) > game.TILE * 0.5, "ahead %.2f" % Vector2(to_axis.x, to_axis.z).dot(
		Vector2(v.window_face.x, v.window_face.z)))
	var closed: Dictionary = job.closed_tiles()
	check("ladder job: set up, it closes the road under the truck, pads and ladder to traffic", closed.has(van.cell)
		and closed.keys().all(func(c): return g.blocked_set.has(c) and game.tile_taken(c, null)), "%d tiles" % closed.size())
	ok = run_until(func():
		count_clips.call()
		return rig.persons_aboard > 0, 120.0)
	check("ladder job: the person stepped into the basket (mode locked)", ok and not rig.can_switch_mode())
	check("ladder job: on its way up the ladder stayed out of the buildings", clips[0] == 0, "%d points inside" % clips[0])
	ok = run_until(func(): return job.job == LJ.Job.CARRY, 240.0)
	check("ladder job: down on the ground, one of the basket crew carries them out of the basket", ok and v.held
		and rig.crew_in_basket == LT.CREW - 1 and rig.persons_aboard == 0 and v.position.y > 0.5 * LT.U,
		"job %d crew %d" % [job.job, rig.crew_in_basket])
	check("... an order meanwhile is refused with 'busy with a rescue'", job.busy_text() == tr("radio.ladder.busy_rescue"))
	var landed: Vector2i = game.world_to_cell(rig.flap_spot())
	ok = run_until(func(): return v.st == VictimScript.St.WAITING, 120.0)
	check("ladder job: set down at an open kerb near the truck, they wait for the ambulance", ok and not v.held
		and rig.persons_aboard == 0 and not g.blocked_set.has(v.cell) and Vector2(v.cell - landed).length() <= LJ.KERB_SEARCH + 2
		and is_zero_approx(v.rotation.x) and is_zero_approx(v.rotation.z), "st %d cell %s landed %s" % [v.st, v.cell, landed])
	ok = run_until(func(): return job.job == LJ.Job.WORK and job.crew_aboard(), 60.0)
	check("ladder job: the carrier walks back into the basket", ok and rig.crew_in_basket == LT.CREW and job.person == null,
		"job %d crew %d" % [job.job, rig.crew_in_basket])
	rig.set_mode(LT.Mode.ATTACK)  # (in rescue mode it would pack up now: _ladder_spot_tests)
	# Water: a hydrant within reach hooks up by itself, else none.
	var in_reach: Array = job.sources_in_reach()
	var hyd = null
	for s in in_reach:
		if s.src.get_script() == WPS:
			hyd = s.src
			break  # nearest first
	check("ladder job: a hydrant in reach is hooked up by itself", hyd == null or (job.source == hyd and job.hose_st != LJ.Hose.NONE))
	if hyd == null:
		# None close by: bring one along the kerb next to the truck for the water tests.
		var wp = WPS.new()
		game.world.add_child(wp)
		wp.setup(game, van.cell, D.Src.HYDRANT)
		game.water_points.append(wp)
		hyd = wp
		job.pick_source(wp)
	run_until(func(): return job.hose_st == LJ.Hose.ON, 5.0)
	check("ladder job: the hose snakes out and the pipe shows water", job.water_state() == "wet"
		and game.outlets_used(hyd) >= 1)
	# Attack: a fire in the gun's reach gets the jet.
	check("ladder job: attack mode raises the gun", rig.set_mode(LT.Mode.ATTACK) and run_until(func(): return rig.gun_ready(), 20.0))
	var fire := _fire_in_reach(job)
	check("ladder job: a burning tile in the ladder's reach", fire.x >= 0)
	if fire.x >= 0:
		g.ignite(fire, D.Fire.NORMAL, 0.6, false, true, true)  # water helps: a normal fire, whatever the building stores
		ok = run_until(func(): return job.spraying, 60.0)
		var before: float = g.intensity[g.idx(fire)]
		run_until(func(): return false, 3.0)
		check("ladder job: the gun sprays it and knocks it down", ok and g.intensity[g.idx(fire)] < before + 0.001,
			"%f -> %f job %d mode %d gun %s wet %s tgt %s find %s basket %.2f flame %.2f turn %.0f elev %.0f busy %s" % [before,
			g.intensity[g.idx(fire)], job.job, rig.mode, rig.gun_ready(), job.wet(), job.target, job.find_gun_target(),
			job.basket_floor_y(), job.flame_y(fire), rig.turn, rig.elev, rig.busy()])
	# An engine parked nearby feeds the gun from its tank; it can't spray meanwhile.
	var eng: Node3D = _engine_to(van.cell)
	run_until(func(): return eng != null and eng.path.is_empty() and eng.backing == 0, 120.0)
	var fed: bool = eng != null and job.in_reach(eng)
	# FIREGAME-230: with no hydrant in reach the hose goes to the engine by itself.
	if fed and fire.x >= 0:
		check("ladder job: with a hydrant in reach an engine beside it stays free", job.source == hyd and eng.feeding == null)
		var points: Array = game.water_points.duplicate()
		for s in job.sources_in_reach():
			game.water_points.erase(s.src)
		job._drop_source()
		eng.tank = eng.tank_max()
		g.pinned[fire] = true
		g.ignite(fire, D.Fire.NORMAL, 0.8, false, true, true)
		ok = run_until(func(): return job.source == eng and job.wet(), 60.0)
		check("ladder job: with no hydrant in reach it hooks up to the engine by itself", ok and eng.feeding == van,
			"hose %d source %s step '%s' tank %.1f" % [job.hose_st, job.source, job.next_step(), eng.tank])
		g.pinned.erase(fire)
		game.water_points.assign(points)
	fed = fed and job.pick_source(eng)
	run_until(func(): return job.hose_st == LJ.Hose.ON and job.source == eng, 10.0)
	check("ladder job: an engine in reach feeds it (its own gun held)", fed and job.source == eng and eng.feeding == van
		and not eng._fire(0.1), "reach %s" % (job.in_reach(eng) if eng else false))
	if fed and fire.x >= 0:
		g.ignite(fire, D.Fire.NORMAL, 0.6, false, true, true)
		run_until(func(): return eng.attack.is_out() and eng.attack.path.is_empty(), 20.0)  # its crew is in place
		eng._unhook()  # on its tank alone, until its crew has laid a new line
		eng.tank = eng.tank_max()
		g.ignite(fire, D.Fire.NORMAL, 0.6, false, true, true)
		var t0: float = eng.tank
		var used := [false]
		run_until(func():
			used[0] = used[0] or (not eng.wet and eng.tank < t0)
			return used[0], 20.0)
		check("ladder job: with no line to a hydrant the feeding engine's tank drains at the fire", used[0])
		var sent: bool = eng.order_return()
		ok = run_until(func(): return job.source != eng, 60.0)
		check("ladder job: the engine drives off, the hose rolls back (the hydrant hooks up again)", ok and eng.feeding == null
			and van.supply != eng,
			"sent %s hose %d path %d packing %s feeding %s" % [sent, job.hose_st, eng.path.size(), eng.is_packing(), eng.feeding])
	# A tap on a burning tile in reach turns the ladder there instead of packing up.
	if fire.x >= 0:
		run_until(func(): return not rig.busy(), 30.0)
		g.ignite(fire, D.Fire.NORMAL, 0.6, false, true, true)
		var turn0: float = rig.turn
		check("ladder job: a tap on a fire in reach keeps it set up and swings the ladder there",
			van.order_move(fire) and job.job == LJ.Job.WORK and job.target == fire and rig.is_deployed()
			and van.path.is_empty() and (rig.busy() or absf(rig.turn - turn0) < 0.5),
			"job %d tgt %s busy %s" % [job.job, job.target, rig.busy()])
		run_until(func(): return not rig.busy(), 30.0)
		g.pinned[fire] = true  # keeps burning, so the hold can be seen
		g.ignite(fire, D.Fire.NORMAL, 0.8, false, true, true)
		run_until(func(): return false, LJ.REPOSITION + 2.0)
		check("ladder job: the tapped fire holds the basket (the job does not swing it away)", job.aim_cell == fire
			and job.target == fire, "aim %s tgt %s" % [job.aim_cell, job.target])
		g.pinned.erase(fire)
	# Set up, a tap never packs it up: out of reach it is refused and the crew stays in the basket.
	job.pick_source(hyd)
	run_until(func(): return job.hose_st == LJ.Hose.ON, 5.0)
	var away: Vector2i = game.grid.station_bays[0] + Vector2i(6, 2)
	check("ladder job: set up, a tap outside the reach is refused (no pack-up)", not job.can_reach(away)
		and not van.order_move(away) and job.job != LJ.Job.LEAVING and job.crew_aboard() and rig.is_deployed())
	game._set_selected(van)
	check("ladder job: on Easy the Legs and Board buttons show once set up (to pack up)",
		game.station_mgr.selection_actions().get("legs", false) and game.station_mgr.selection_actions().get("crew", false))
	# Crew off the basket (Board): the truck packs up, then it can be sent elsewhere.
	run_until(func(): return not rig.busy(), 30.0)  # a moving ladder must stop first
	game.station_mgr.ladder_board()
	check("ladder job: Board with the crew aboard packs up", job.job == LJ.Job.LEAVING and not job.ready_to_drive())
	ok = run_until(func(): return job.ready_to_drive(), 240.0)
	check("ladder job: packed up, the road it closed is open again", ok and job._closed.is_empty()
		and closed.keys().all(func(c): return not g.blocked_set.has(c)))
	check("ladder job: packed up, it drives off", ok and van.order_move(away))
	ok = run_until(func(): return not van.path.is_empty() or van.st == van.St.RETURNING, 240.0)
	check("ladder job: packed up (stowed, crew in the cab, hose in) and on its way", ok and rig.is_stowed() and not rig.crew_out
		and job.hose_st == LJ.Hose.NONE and game.outlets_used(hyd) == 0)
	game.station_vehicles.erase("ladder")
	game.career.lifetime = stars


## The debug modal's Incidents row on the test map: a button with a picture per kind, each
## starts its incident; the hospital's ambulance fetches a person put down at the kerb.
func _test_map_incidents() -> void:
	var g: FireGrid = game.grid
	var dm = game.hud.debug_modal
	for i in 30:
		game.step(1.0)  # the cars park in the lot
	dm.open()
	var ib: Dictionary = dm.incident_buttons
	check("debug modal: a button with a picture for each incident kind", ib.size() == 13 and ib.values().all(
		func(b: Button): return b.icon != null and not b.disabled and b.custom_minimum_size.y >= game.hud.TOUCH_MIN))
	ib.fallen.pressed.emit()  # first: a tree only falls with no other incident near
	check("Fallen tree: a tree falls across a road", game.fallen_trees.size() == 1)
	ib.car_fire.pressed.emit()  # before the fires: a fire at the shop would keep the lot's cars from burning
	check("Car fire: a car in the shop's lot burns", game.car_fires.size() == 1, "%d cars in the lot" % game.traffic.lot_parked_count())
	ib.bin.pressed.emit()
	check("Bin fire: a bin burns by a house", game.bin_fires.size() == 1)
	var burning := g.burning_count()
	ib.house_fire.pressed.emit()
	check("House fire: a building alight, one person trapped", not dm.visible and g.burning_count() > burning
		and game.victims.size() == 1 and game.victims[0].kind == VictimScript.Kind.TRAPPED)
	ib.crash.pressed.emit()
	check("Crash: a wreck on the loop", game.accidents.size() == 1)
	ib.cat.pressed.emit()
	check("Cat: a cat up a tree", game.cat_calls.size() == 1)
	ib.grass.pressed.emit()
	check("Grass fire: an open lawn burns", game.grass_fires.size() == 1 and game.grass_fires[0].burning())
	ib.flood.pressed.emit()
	check("Flooding: water pours out of a house or a hydrant", game.floods.size() == 1 and not game.floods[0].storm_fed())
	burning = g.burning_count()
	ib.flareup.pressed.emit()
	check("Flare-up: a fire starts", g.burning_count() > burning)
	ib.storm.pressed.emit()
	check("Storm: a storm rolls in, the rain starts", game.storm != null and run_until(func(): return g.rain > 0.0, 2.0))
	# EMS: a person put down at the kerb by the branch road is fetched by an ambulance.
	var drop := Vector2i(-1, -1)
	for x in range(game.tmap.ROAD_X + 3, game.tmap.EAST_X - 1):
		var c := Vector2i(x, game.tmap.road_row() + 1)
		if drop.x < 0 and game.is_drop_tile(c):
			drop = c
	var saved: int = game.victims_saved
	# Three people brought out on the same tile lie apart along the kerb (FIREGAME-135).
	var out: Array[Node3D] = []
	for i in 3:
		var v: Node3D = game.spawn_victim(VictimScript.Kind.MOBILE, drop)
		v.position = game.cell_to_world(drop)
		game.on_victim_out(v)
		out.append(v)
	var closest := 99.0
	for i in out.size():
		for j in range(i + 1, out.size()):
			closest = minf(closest, out[i].position.distance_to(out[j].position))
	check("EMS: people put down on one tile lie a body length apart", closest >= D.VICTIM_KERB_SPACING - 0.01, "closest %.2f m" % closest)
	check("... each on the sidewalk of a road tile", out.all(func(o): return game.grid.is_street(o.cell) and game.sidewalk_dir(o.cell) != Vector2i.ZERO))
	check("EMS: the test map's hospital sends an ambulance each", game.ambulances.size() == 3)
	check("... which takes the person away", run_until(func(): return game.victims_saved > saved, 90.0), "drop %s" % drop)
	_test_map_repeat()


## Test map: a fallen tree or a grass fire can be started again and again (the tree stands up again once
## its call is over, burnt lawns grow back when the next grass fire starts).
func _test_map_repeat() -> void:
	game.tmap.start()
	var dir = game.incident_dir
	var veg = game.vegetation
	for round in 3:
		var ok: bool = dir.fallen_tree()
		check("test map: a tree falls (%d)" % (round + 1), ok)
		if not ok:
			break
		var f: Node3D = game.fallen_trees.back()
		run_until(func(): return f.st != f.St.FALLING, 5.0)
		f.saw_through()
		for pc in f.pieces:
			if pc.road:
				f.set_down(pc)
		run_until(func(): return not game.fallen_trees.has(f), D.FALLEN_CLEAR_DELAY + 5.0)
		check("... once it is cleared the tree stands again", game.fallen_trees.is_empty() and veg.trees.has(f.tile)
			and not veg.felled.has(f.tile))
	for round in 3:
		var ok2: bool = dir.grass_fire()
		check("test map: a lawn burns (%d)" % (round + 1), ok2)
		if not ok2:
			break
		var gf: Node3D = game.grass_fires.back()
		game.step(20.0)
		for c in gf.lawn:
			game.grid.intensity[game.grid.idx(c)] = 0.0
		game.step(1.0)
		check("... and is put out", gf.st == gf.St.OUT)


## Test map: parked on the road between the two near houses, the ladder reaches every burning tile
## of both.
func _ladder_test_map_reach() -> void:
	game.tmap.start()
	var van: Node3D = null
	for k in D.BAY_KEYS:
		var b = game.station_mgr.bay_vehicle(k)
		if b != null and b.get("ladder") != null:
			van = b
	if van == null:
		return
	var hy: int = game.tmap.road_row()
	van.order_move(Vector2i(15, hy))
	var ok := run_until(func(): return van.is_parked() and van.path.is_empty() and not van.at_home, 120.0)
	var reached := {}
	var missed: Array = []
	for c in game.grid.pinned:
		var b: int = game.grid.bld[game.grid.idx(c)]
		if van.job.from_truck(c) > 10.0:
			continue  # the far house down the branch
		reached[b] = true
		if not van.job.can_reach(c):
			missed.append(c)
	check("ladder: on the test map both near houses are fully in reach", ok and reached.size() == 2 and missed.is_empty(),
		"houses %d missed %s" % [reached.size(), missed])
	game.coach.end_practice()  # back to the player's own station


## The alarm counter at the top includes the alarms going on: 0 only once the shift is won (FIREGAME-186).
func _alarms_left_tests() -> void:
	game.endless = false  # not the mode of the player's save
	_quiet_start()
	var g = game.grid
	var fire: Vector2i = g.building_tiles[_building_with(g, D.Fire.NORMAL)][0]
	check("alarms left: one to come, none running", game.incident_dir.alarms_left() == 1, str(game.incident_dir.alarms_left()))
	g.ignite(fire, D.Fire.NORMAL, 0.5, true, true, true)
	check("alarms left: one to come and one running", game.incident_dir.alarms_left() == 2, str(game.incident_dir.alarms_left()))
	game.schedule.clear()
	game.hud.play_controls.refresh_top()
	check("alarms left: the last one running still counts", game.incident_dir.alarms_left() == 1
		and game.hud.play_controls.alarm_label.text == tr("top.alarms_left") % 1, game.hud.play_controls.alarm_label.text)
	g.intensity[g.idx(fire)] = 0.0
	check("alarms left: 0 once it is out, and the shift is won", game.incident_dir.alarms_left() == 0)
	game._check_end()
	check("... right then", game.state == game.State.ENDED and game.won)


## People inside buildings of any height come to a window the ladder reaches (FIREGAME-188).
func _ladder_inside_tests() -> void:
	var LJ = load("res://scripts/units/ladder_job.gd")
	var stars: int = game.career.lifetime
	game.career.lifetime = 16
	for storeys in [1, 2, 3]:
		_quiet_start()
		game.difficulty = 0
		game.bank = 5000
		var g = game.grid
		var van: Node3D = game.station_mgr.spawn_vehicle("ladder")
		var job: Node3D = van.job
		var spots: Array = []
		var houses := 0
		for b in g.building_tiles.size():
			var tiles: Array = g.building_tiles[b]
			if tiles.is_empty() or g.station_set.has(tiles[0]) or g.hospital_set.has(tiles[0]) \
					or game.tile_storeys[g.idx(tiles[0])] != storeys:
				continue
			houses += 1
			var probe: Node3D = game.spawn_victim(VictimScript.Kind.TRAPPED, tiles[0])
			job._set_work(b, probe)
			if van._drop_tile(tiles[0]).x >= 0 and job.rescue_park(_kerbs(van), tiles[0]).x >= 0:
				spots.append(tiles[0])
			game.victims.erase(probe)
			probe.free()
		job._set_work(-1, null)
		print("  %d storeys: a parking place for the ladder at %d of %d buildings" % [storeys, spots.size(), houses])
		check("ladder inside: %d storeys, the ladder finds a place at every building" % storeys, houses > 0 and spots.size() == houses,
			"%d of %d" % [spots.size(), houses])
		if spots.is_empty():
			continue
		var v: Node3D = game.spawn_victim(VictimScript.Kind.TRAPPED, spots[0])
		var b0: int = g.bld[g.idx(v.cell)]
		van.ladder.set_mode(van.ladder.Mode.ATTACK)
		game._set_selected(van)
		game.view._ladder_to_rescue(van, v.cell)
		check("... Easy: a tap on them puts the truck in rescue mode", van.ladder.mode == van.ladder.Mode.RESCUE)
		check("... and sends it", van.order_move(v.cell, v))
		var ok := run_until(func(): return job.job == LJ.Job.UP, 300.0)
		check("... they come to a window of their building for the basket", ok and v.storey >= 1 and v.storey <= storeys
			and g.bld[g.idx(v.cell)] == b0 and v.needs_ladder(), "job %d storey %d" % [job.job, v.storey])
		ok = run_until(func(): return v.st == VictimScript.St.WAITING, 400.0)
		check("... and are brought down to the kerb for the ambulance", ok, "job %d st %d" % [job.job, v.st])
	# A rescue crew already on its way keeps its job.
	_quiet_start()
	var lad: Node3D = game.station_mgr.spawn_vehicle("ladder")
	var crew: Node3D = game.station_mgr.spawn_vehicle("carrier").dropped
	var inside: Node3D = game.spawn_victim(VictimScript.Kind.TRAPPED, game.grid.building_tiles[_building_with(game.grid, D.Fire.NORMAL)][0])
	var free: bool = lad.job._fetchable(inside)
	crew.target_victim = inside
	check("ladder inside: someone a rescue crew is going for is left to them", free and not lad.job._fetchable(inside))
	crew.target_victim = null
	game.career.lifetime = stars


## Sent to a road tile beside a building with people inside, the truck starts fetching them without a tap on
## anyone (FIREGAME-193). It stays folded in attack mode, on Normal, and for someone a rescue crew goes for.
func _ladder_beside_tests() -> void:
	var LJ = load("res://scripts/units/ladder_job.gd")
	var stars: int = game.career.lifetime
	game.career.lifetime = 16
	# Two people inside, only a road tile tapped.
	var s := _ladder_beside(2)
	check("ladder beside: a 3-storey building with a road the ladder reaches it from", not s.is_empty())
	if s.is_empty():
		game.career.lifetime = stars
		return
	var van: Node3D = s.van
	var job: Node3D = van.job
	check("ladder beside: Easy, sent to the road tile", van.order_move(s.road) and job.work_bld < 0 and job.work_victim == null)
	var folded_on_the_way := true
	while not van.is_parked() and game.is_playing():
		game.step(DT)
		folded_on_the_way = folded_on_the_way and van.ladder.is_stowed()
	check("... it stays folded while it drives", folded_on_the_way)
	var ok := run_until(func(): return s.people.all(func(v): return v.is_out() or v.st == VictimScript.St.SAVED), 600.0)
	check("... and brings both people down without another tap", ok, "job %d st %s" % [job.job, s.people.map(func(v): return v.st)])

	# Set up at one building, it goes on with the next one it reaches; parked first, people later.
	s = _ladder_beside(0)
	van = s.van
	job = van.job
	van.order_move(s.road)
	run_until(func(): return van.is_parked(), 300.0)
	run_until(func(): return false, 5.0)
	check("ladder beside: nobody inside, it stays folded", van.ladder.is_stowed() and job.job == LJ.Job.IDLE)
	var late: Node3D = game.spawn_victim(VictimScript.Kind.TRAPPED, s.cell)
	ok = run_until(func(): return late.is_out(), 400.0)
	check("... until someone there needs it", ok, "job %d st %d" % [job.job, late.st])
	job.work_bld = -1  # as after a job at another building
	var next: Node3D = game.spawn_victim(VictimScript.Kind.TRAPPED, s.cell)
	ok = run_until(func(): return next.is_out(), 400.0)
	check("... and set up already, it takes the next building in reach", ok, "job %d st %d" % [job.job, next.st])

	# Where it must not start: attack mode, Normal, someone a rescue crew is going for, packed up by the player.
	for what in ["attack mode", "Normal", "a rescue crew on its way", "packed up by the player"]:
		s = _ladder_beside(1)
		van = s.van
		job = van.job
		var crew: Node3D = null
		match what:
			"attack mode":
				van.ladder.set_mode(van.ladder.Mode.ATTACK)
			"Normal":
				game.difficulty = 1
			"a rescue crew on its way":
				crew = game.station_mgr.spawn_vehicle("carrier").dropped
				crew.target_victim = s.people[0]
		van.order_move(s.road)
		run_until(func(): return van.is_parked(), 300.0)
		if what == "packed up by the player":
			run_until(func(): return van.ladder.is_deployed(), 60.0)
			job.leave(Callable())
			run_until(func(): return job.job == LJ.Job.IDLE, 120.0)
		run_until(func(): return false, 5.0)
		check("ladder beside: %s, it stays folded" % what, van.is_parked() and van.ladder.is_stowed() and job.job == LJ.Job.IDLE
			and s.people[0].storey == 0, "job %d" % job.job)
	game.career.lifetime = stars


## A new Easy shift with a ladder truck and `n` people inside a 3-storey building it reaches from a road tile:
## {van, cell (theirs), road, people}, or {}.
func _ladder_beside(n: int) -> Dictionary:
	_quiet_start()
	game.difficulty = 0
	var g = game.grid
	var van: Node3D = game.station_mgr.spawn_vehicle("ladder")
	for tiles: Array in g.building_tiles:
		if tiles.is_empty() or g.station_set.has(tiles[0]) or g.hospital_set.has(tiles[0]) \
				or game.tile_storeys[g.idx(tiles[0])] != 3:
			continue
		var v: Node3D = game.spawn_victim(VictimScript.Kind.TRAPPED, tiles[0])
		van.job._set_work(-1, v)
		var road: Vector2i = van.job.rescue_park(_kerbs(van), tiles[0])
		van.job._set_work(-1, null)
		var people: Array = [v]
		if road.x < 0 or n == 0:
			game.victims.erase(v)
			v.free()
			people.clear()
		if road.x < 0:
			continue
		while people.size() < n:
			people.append(game.spawn_victim(VictimScript.Kind.TRAPPED, tiles[0]))
		return {"van": van, "cell": tiles[0], "road": road, "people": people}
	return {}


## Every road tile with a kerb, as crew_transport._drop_tile offers them to the ladder's job.
func _kerbs(van: Node3D) -> Dictionary:
	var out := {}
	for i in game.grid.mat.size():
		var c: Vector2i = game.grid.cell_of(i)
		if game.grid.mat[i] == D.Mat.ROAD and not game.grid.lot_set.has(c) and van._kerb_of(c) != Vector2i.ZERO:
			out[c] = true
	return out


## FIREGAME-217: the truck stops where the ladder does reach the person (on their side of the house if need be),
## brings everyone in reach down, packs up and is ready to leave; it says so when there is no such place.
func _ladder_spot_tests() -> void:
	var LT = load("res://scripts/units/ladder_truck.gd")
	var LJ = load("res://scripts/units/ladder_job.gd")
	var stars: int = game.career.lifetime
	game.career.lifetime = 16
	# Corner houses, where the kerb it pulls over to decides the reach, and (the last two, FIREGAME-190) houses
	# set back from the road that the ladder reaches only while the truck faces one way.
	for c: Vector2i in [Vector2i(35, 33), Vector2i(2, 30), Vector2i(39, 45), Vector2i(31, 2),
			Vector2i(42, 9), Vector2i(46, 9)]:
		_quiet_start()
		game.difficulty = 0
		var van: Node3D = game.station_mgr.spawn_vehicle("ladder")
		var job: Node3D = van.job
		var v: Node3D = game.spawn_victim(VictimScript.Kind.TRAPPED, c)
		van.order_move(c, v)
		run_until(func(): return van.is_parked() and job._is_settled, 300.0)
		check("ladder spot: parked for the person at %s, the ladder reaches them" % c, van.is_parked() and job._reaches_person(v),
			"van %s" % van.cell)
		var ok := run_until(func(): return not is_instance_valid(v) or v.is_out(), 300.0)
		check("... brings them down", ok, "job %d" % job.job)
		ok = run_until(func(): return job.ready_to_drive() and job.job == LJ.Job.IDLE, 240.0)
		check("... then packs up, ready to leave", ok and van.is_parked(), "job %d" % job.job)
	# Set to attack: it switches to rescue for the person in the house, on every difficulty.
	for manual: bool in [false, true]:
		var a := _ladder_beside(1)
		if a.is_empty():
			break
		game.difficulty = 1 if manual else 0
		a.van.ladder.set_mode(LT.Mode.ATTACK)
		game.hud.callouts.clear()
		a.van.order_move(a.cell)
		check("ladder spot: set to attack and sent to a house where nothing burns, %s: it switches to rescue" % ("Normal" if manual
			else "Easy"), a.van.ladder.mode == LT.Mode.RESCUE and a.van.job.work_victim != null, str(game.hud.callouts))
	# Several people in one house, the order given on another tile of it.
	var s := _ladder_beside(3)
	if not s.is_empty():
		var van: Node3D = s.van
		var job: Node3D = van.job
		var tiles: Array = game.grid.building_tiles[game.grid.bld[game.grid.idx(s.cell)]]
		check("ladder spot: a tap on the building is an order for the people in it", van.order_move(tiles[tiles.size() - 1])
			and s.people.has(job.work_victim))
		var ok := run_until(func(): return s.people.all(func(v): return not is_instance_valid(v) or v.is_out() or v.st == VictimScript.St.SAVED), 900.0)
		check("... all three are brought down one after another", ok, "job %d" % job.job)
		ok = run_until(func(): return job.ready_to_drive() and job.job == LJ.Job.IDLE, 240.0)
		check("... and only then it packs up", ok)
	# Nowhere to reach them from: every road tile the ladder would do it from is closed.
	_quiet_start()
	game.difficulty = 0
	var g = game.grid
	var van2: Node3D = game.station_mgr.spawn_vehicle("ladder")
	var hidden: Node3D = game.spawn_victim(VictimScript.Kind.TRAPPED, Vector2i(35, 33))
	van2.job._set_work(g.bld[g.idx(hidden.cell)], hidden)
	var kerbs := _kerbs(van2)
	var spot: Vector2i = van2.job.rescue_park(kerbs, hidden.cell)
	while spot.x >= 0:
		g.blocked_set[spot] = true
		kerbs.erase(spot)
		spot = van2.job.rescue_park(kerbs, hidden.cell)
	game.hud.callouts.clear()
	game._set_selected(van2)
	van2.order_move(hidden.cell, hidden)
	check("ladder spot: with no place to reach them from the radio and a picture ask for a rescue crew",
		_said("radio.ladder.no_place_crew") and game.hud.help_signal.showing(), str(game.hud.callouts))
	run_until(func(): return van2.is_parked(), 300.0)
	run_until(func(): return false, 6.0)
	check("... and it does not set up for nothing", van2.is_parked() and van2.ladder.is_stowed() and van2.job.job == LJ.Job.IDLE,
		"job %d st %d" % [van2.job.job, van2.st])
	game.hud.help_signal.clear()
	game._set_selected(null)
	game.career.lifetime = stars


## Radio message `key` is on the list.
func _said(key: String) -> bool:
	return game.hud.callouts.any(func(t: String) -> bool: return t.ends_with(game.tr(key)))


## FIREGAME-217: the crew in the basket fights a fire in reach instead of waiting: beside it, in rescue mode
## with nobody to fetch, and on Normal once the player has set it up. Its picture follows the gun.
func _ladder_fire_tests() -> void:
	var LJ = load("res://scripts/units/ladder_job.gd")
	var stars: int = game.career.lifetime
	game.career.lifetime = 16
	for how in ["Easy, attack", "Easy, rescue", "Normal, attack", "Normal, rescue"]:
		var s := _ladder_beside(1)
		if s.is_empty():
			break
		var van: Node3D = s.van
		var job: Node3D = van.job
		var rig: Node3D = van.ladder
		var g = game.grid
		var v: Node3D = s.people[0]
		game.victims.erase(v)  # nobody inside for now
		v.free()
		var easy: bool = how.begins_with("Easy")
		game.difficulty = 0 if easy else 1
		rig.set_mode(rig.Mode.ATTACK if how.ends_with("attack") else rig.Mode.RESCUE)
		var wp = load("res://scripts/world/water_point.gd").new()
		game.world.add_child(wp)
		wp.setup(game, s.road, D.Src.HYDRANT)
		game.water_points.append(wp)
		var fire: Vector2i = s.cell
		van.order_move(s.road)
		run_until(func(): return van.is_parked() and job._is_settled, 300.0)
		g.ignite(fire, D.Fire.NORMAL, 0.6, false, true, true)
		g.pinned[fire] = true
		game._set_selected(van)
		game.hud.callouts.clear()
		if not easy:
			run_until(func(): return false, 5.0)
			check("ladder fire: %s, beside it the truck waits for the player and says what for" % how, rig.is_stowed()
				and _said("radio.ladder.parked"), str(game.hud.callouts))
			_set_up_by_hand(van)
		var ok := run_until(func(): return job.spraying, 240.0)
		check("ladder fire: %s, the crew in the basket sprays it" % how, ok, "job %d mode %d water %s target %s" % [job.job,
			rig.mode, job.water_state(), job.target])
		van._frame()
		check("... with the gun's agent as its picture and to pick", van.world_icon_name.begins_with(load("res://scripts/ui/icons.gd").agent(job.agent))
			and game.station_mgr.selection_actions().get("gun", false), van.world_icon_name)
		if how.ends_with("attack"):
			continue
		check("... still in rescue mode", rig.mode == rig.Mode.RESCUE)
		var late: Node3D = null
		for c: Vector2i in g.building_tiles[g.bld[g.idx(fire)]]:
			if late == null and c != fire and not g.is_burning(c):
				late = game.spawn_victim(VictimScript.Kind.TRAPPED, c)
				if not job._reaches_person(late):
					game.victims.erase(late)
					late.free()
					late = null
		if late == null:
			continue
		ok = run_until(func(): return job.person == late, 60.0)
		check("... and the basket goes for them", ok and not rig.lent)
		ok = run_until(func(): return not is_instance_valid(late) or late.is_out(), 200.0)
		check("... and brings them down", ok, "job %d" % job.job)
		check("... then it is back at the fire", run_until(func(): return job.spraying, 120.0), "job %d" % job.job)
	_ladder_both_tests()
	# No water: the radio says what is missing.
	var dry := _ladder_beside(0)
	if not dry.is_empty():
		var van: Node3D = dry.van
		game.water_points.clear()
		van.ladder.set_mode(van.ladder.Mode.ATTACK)
		game.grid.ignite(dry.cell, D.Fire.NORMAL, 0.6, false, true, true)
		game.grid.pinned[dry.cell] = true
		game.hud.callouts.clear()
		van.order_move(dry.cell)
		check("ladder fire: without water the radio asks for a hydrant or an engine", run_until(func():
			return _said("radio.ladder.no_water"), 400.0) and van.job.crew_aboard(), str(game.hud.callouts))
		van._frame()
		check("... and the dry pipe shows above the truck", van.world_icon_name.begins_with("pipe_dry"), van.world_icon_name)
		check("... its chip waits for water", not van.job._needs_no_water())
		_ladder_dry_again_tests(van)
		var hydrant = load("res://scripts/world/water_point.gd").new()
		game.world.add_child(hydrant)
		hydrant.setup(game, van.cell, D.Src.HYDRANT)
		game.water_points.append(hydrant)
		van.job.pick_source(hydrant)
		check("... and goes once the gun has it", run_until(func(): return van.job.wet(), 60.0) and van.job._needs_no_water())
		# The wrong agent: its chip stays until the player picks one that helps.
		var log_was = game.settings.get_value("radio_log")
		game.settings.set_value("radio_log", 2)
		game.hud.show_game()
		var chips = game.hud.radio_chips
		chips.clear()
		var wrong := func() -> bool: return chips.items.any(func(it): return it.text == game.tr("radio.ladder.wrong_agent"))
		for i in game.grid.intensity.size():  # water on burning oil
			if game.grid.intensity[i] > 0.0:
				game.grid.ftype[i] = D.Fire.OIL
		check("ladder fire: the wrong agent makes a chip", run_until(wrong, 60.0), "job %d agent %d" % [van.job.job, van.job.agent])
		chips.advance(60.0)
		check("... that stays while it is the wrong one", wrong.call())
		van.job.set_agent(D.Agent.FOAM)
		chips.advance(3.0)
		check("... and goes with the right one", not wrong.call())
		game.settings.set_value("radio_log", log_was)
	game.career.lifetime = stars


## FIREGAME-227: `van`, set up at a fire without water, has its chip each time water is what it waits for, not
## only the first time since the order: another agent in between, the fire out and back.
func _ladder_dry_again_tests(van: Node3D) -> void:
	var g = game.grid
	var job: Node3D = van.job
	var log_was = game.settings.get_value("radio_log")
	game.settings.set_value("radio_log", Settings.RadioLog.NEW)
	game.hud.show_game()
	var chips = game.hud.radio_chips
	chips.clear()
	var text: String = game.tr("radio.ladder.no_water")
	# Whether its chip shows after `secs` of the shift.
	var chip := func(secs: float) -> bool:
		for i in int(secs * 4.0):
			run_until(func(): return false, 0.25)
			chips.advance(0.25)
		return chips.items.any(func(it): return it.text == text)
	var fire: Vector2i = job._fire_to_reach()
	var burn := func(kind: int, heat: float) -> void:
		for i in g.intensity.size():
			if g.intensity[i] > 0.0 or i == g.idx(fire):
				g.ftype[i] = kind
				g.intensity[i] = heat
	# An electrical fire: water does not help, CO2 does.
	burn.call(D.Fire.ELECTRIC, 0.6)
	chip.call(4.0)
	job.set_agent(D.Agent.CO2)
	check("ladder dry: the agent that helps has no water, a chip says so", chip.call(4.0), str(game.hud.callouts))
	check("... for as long as it lasts", chip.call(30.0))
	game.hud.callouts.clear()
	for a in [D.Agent.WATER, D.Agent.CO2, D.Agent.WATER, D.Agent.CO2]:
		job.set_agent(a)
		chip.call(0.5)
	check("... trying the agents quickly neither drops nor repeats it", chip.call(0.25) and not _said("radio.ladder.no_water"),
		str(game.hud.callouts))
	burn.call(D.Fire.ELECTRIC, 0.0)
	check("... with the fire out it goes", not chip.call(5.0))
	burn.call(D.Fire.ELECTRIC, 0.6)
	check("... and comes back with the next fire", chip.call(5.0), "next %s" % job.next_step())
	burn.call(D.Fire.NORMAL, 0.6)
	job.set_agent(D.Agent.WATER)
	check("... the same with water picked again", chip.call(5.0), "next %s" % job.next_step())
	game.settings.set_value("radio_log", log_was)
	game.hud.show_game()


## Legs, then crew, each once the picture above the parked truck and the button ask for it.
func _set_up_by_hand(van: Node3D) -> void:
	var controls = game.hud.play_controls
	var job: Node3D = van.job
	var log_was = game.settings.get_value("radio_log")
	game.settings.set_value("radio_log", 2)  # new messages as chips
	game._set_selected(van)
	for step in ["ladder_legs", "ladder_board"]:
		var ok := run_until(func(): return job.next_step() == step, 60.0)
		van._frame()
		controls.pulse_next_step()
		var b: Button = controls.legs_button if step == "ladder_legs" else controls.board_button
		var other: Button = controls.board_button if step == "ladder_legs" else controls.legs_button
		check("ladder by hand: %s shows above the truck and its button moves" % step, ok
			and van.world_icon_name.begins_with(step) and b.scale.x != 1.0 and other.scale.x == 1.0, van.world_icon_name)
		if step == "ladder_legs":
			job.toggle_legs()
		else:
			job.board_crew()
	run_until(func(): return job.crew_aboard(), 60.0)
	var said: Array = game.hud.radio_chips.items.filter(func(it): return it.pic in ["ladder_legs", "ladder_board"])
	check("ladder by hand: its chips show the step and the truck", not said.is_empty()
		and said.all(func(it): return it.who != ""), str(said.map(func(it): return [it.pic, it.who])))
	game.settings.set_value("radio_log", log_was)
	game.hud.show_game()
	game.hud.radio_chips.advance(3.0)
	check("ladder by hand: once done, the chips asking for legs and crew are gone", not game.hud.radio_chips.items.any(func(it):
		return it.solved != null and it.pic in ["ladder_legs", "ladder_board"]), str(game.hud.radio_chips.items.map(func(it): return it.text)))
	check("ladder by hand: set up, it asks for neither", not job.next_step().begins_with("ladder"), job.next_step())


## FIREGAME-226: a person and a fire in reach at once on Normal, with and without water: once set up the crew does
## the one, then the other, without a tap. Rescue mode: the person first; attack mode: the fire first.
func _ladder_both_tests() -> void:
	for how in ["rescue, water", "rescue, dry", "attack, water", "attack, dry"]:
		var s := _ladder_beside(1)
		if s.is_empty():
			return
		var van: Node3D = s.van
		var job: Node3D = van.job
		var rig: Node3D = van.ladder
		var g = game.grid
		var v: Node3D = s.people[0]
		var wet: bool = how.ends_with("water")
		var rescue: bool = how.begins_with("rescue")
		game.difficulty = 1
		game.water_points.clear()
		if wet:
			var wp = load("res://scripts/world/water_point.gd").new()
			game.world.add_child(wp)
			wp.setup(game, s.road, D.Src.HYDRANT)
			game.water_points.append(wp)
		van.order_move(s.road)
		run_until(func(): return van.is_parked() and job._is_settled, 300.0)
		rig.set_mode(rig.Mode.RESCUE if rescue else rig.Mode.ATTACK)
		var fire := Vector2i(-1, -1)
		for c: Vector2i in g.building_tiles[g.bld[g.idx(s.cell)]]:
			if c != v.cell and job.can_reach(c):
				fire = c
		check("ladder both: %s, a fire in reach beside the person" % how, fire.x >= 0)
		if fire.x < 0:
			continue
		g.ignite(fire, D.Fire.NORMAL, 0.6, false, true, true)
		g.pinned[fire] = true
		_set_up_by_hand(van)
		var saved := func() -> bool: return not is_instance_valid(v) or v.is_out() or v.st == VictimScript.St.SAVED
		if rescue or not wet:
			var early := [false]
			var ok := run_until(func():
				early[0] = early[0] or job.spraying
				return saved.call(), 300.0)
			check("ladder both: %s, the person comes down first, without a tap" % how, ok and not early[0],
				"job %d mode %d sprayed %s" % [job.job, rig.mode, early[0]])
			if wet:
				check("... then the crew sprays the fire", run_until(func(): return job.spraying, 120.0), "job %d" % job.job)
		else:
			check("ladder both: %s, the fire first" % how, run_until(func(): return job.spraying, 120.0) and job.person == null
				and not saved.call(), "job %d" % job.job)
			g.pinned.erase(fire)
			for i in g.intensity.size():
				if g.intensity[i] > 0.0:
					g.intensity[i] = 0.0
			check("... and once it is out, the person", run_until(saved, 300.0), "job %d mode %d" % [job.job, rig.mode])


## FIREGAME-228: the difficulty changes while a ladder truck is at a job. Whatever step it is at, it goes on:
## by itself on Easy, with the player's Legs and Board on Normal.
func _ladder_difficulty_tests() -> void:
	var LJ = load("res://scripts/units/ladder_job.gd")
	var stars: int = game.career.lifetime
	game.career.lifetime = 16
	for step in ["parked", "legs going down", "legs down"]:
		var s := _ladder_beside(1)
		if s.is_empty():
			continue
		var van: Node3D = s.van
		var job: Node3D = van.job
		var v: Node3D = s.people[0]
		game.change_difficulty(1)
		van.order_move(s.cell, v)
		run_until(func(): return van.is_parked() and job._is_settled, 300.0)
		if step != "parked":
			job.toggle_legs()
			run_until(func(): return van.ladder.is_deployed() and not van.ladder.busy(), 60.0 if step == "legs down" else 0.2)
		game.change_difficulty(0)
		var ok := run_until(func(): return not is_instance_valid(v) or v.is_out() or v.st == VictimScript.St.SAVED, 300.0)
		check("ladder, Normal to Easy, %s: it goes on by itself and fetches the person" % step, ok, "job %d" % job.job)
	var s := _ladder_beside(1)
	if not s.is_empty():
		var van: Node3D = s.van
		var job: Node3D = van.job
		van.order_move(s.cell, s.people[0])
		run_until(func(): return job.job == LJ.Job.SETUP, 300.0)
		game.change_difficulty(1)
		run_until(func(): return false, 5.0)
		check("ladder, Easy to Normal before the legs: it waits for the player", van.ladder.is_stowed()
			and job.next_step() == "ladder_legs", "job %d" % job.job)
		_set_up_by_hand(van)
	s = _ladder_beside(1)
	if not s.is_empty():
		var van: Node3D = s.van
		var job: Node3D = van.job
		var v: Node3D = s.people[0]
		van.order_move(s.cell, v)
		run_until(func(): return job.legs_down(), 300.0)
		game.change_difficulty(1)
		var ok := run_until(func(): return not is_instance_valid(v) or v.is_out() or v.st == VictimScript.St.SAVED, 300.0)
		check("ladder, Easy to Normal with the legs going down: the job begun is finished", ok, "job %d" % job.job)
	game.career.lifetime = stars


## Normal and harder (P12d): the truck only parks; the player puts the legs down, boards the crew and
## taps a tile to direct the ladder. Out-of-reach taps are refused; Legs again packs up in place.
func _ladder_manual_tests() -> void:
	var IC = load("res://scripts/ui/icons.gd")
	var LT = load("res://scripts/units/ladder_truck.gd")
	var LJ = load("res://scripts/units/ladder_job.gd")
	var WPS = load("res://scripts/world/water_point.gd")
	var stars: int = game.career.lifetime
	game.career.lifetime = 16
	var spot := {}
	for sd in [5, 3, 7, 11, 13, 17, 19, 23]:
		_quiet_start(sd)  # a Normal shift
		spot = _tall_window()
		if not spot.is_empty():
			break
	if spot.is_empty():
		game.career.lifetime = stars
		return
	game.station_vehicles.append("ladder")
	var g = game.grid
	game.bank = 5000
	var sm = game.station_mgr
	var van: Node3D = sm.spawn_vehicle("ladder")
	var job: Node3D = van.job
	var rig: Node3D = van.ladder
	var v: Node3D = game.spawn_victim(VictimScript.Kind.TRAPPED, spot.cell)
	v.set_high(D.LADDER_STOREYS, spot.face)
	game._set_selected(van)
	check("ladder manual: Normal shows the Legs and Board buttons", job.manual() and sm.selection_actions().get("manual", false)
		and IC.tex("ladder_legs") != null and IC.tex("ladder_board") != null)
	check("ladder manual: tapping the person drives the truck there", van.order_move(v.cell, v))
	var ok := run_until(func(): return van.is_parked() and van.path.is_empty(), 300.0)
	run_until(func(): return false, 3.0)
	check("ladder manual: parked, it waits for the player (legs up, no job running)", ok and rig.is_stowed()
		and job.job == LJ.Job.IDLE, "job %d st %d" % [job.job, van.st])
	check("ladder manual: Board before the legs is refused", not job.board_crew() and rig.crew_in_basket == 0)
	sm.ladder_legs()
	var humming := [false]
	ok = run_until(func():
		humming[0] = humming[0] or "ladder" in game.audio.active_loops()
		return rig.is_deployed() and not rig.busy(), 60.0)
	game.audio.update(0.0)
	check("ladder manual: its hydraulics hum while it moves and stop after", humming[0] and not "ladder" in game.audio.active_loops())
	check("ladder manual: Legs (G) puts the legs down", ok and job.legs_down() and sm.selection_actions().get("legs", false))
	# Reach: REACH tiles from the turntable, shown as a ring on the ground while selected.
	var beyond := false
	var near_edge := false
	for y in range(van.cell.y - 9, van.cell.y + 10):
		for x in range(van.cell.x - 9, van.cell.x + 10):
			var n := Vector2i(x, y)
			if not g.in_bounds(n):
				continue
			var d: float = job.from_truck(n)
			if job.can_reach(n) and d > LJ.REACH:
				beyond = true
			if d > LJ.REACH - 1.0 and d <= LJ.REACH and g.bld[g.idx(n)] < 0 and job.can_reach(n):
				near_edge = true
	check("ladder manual: it reaches %d tiles from the truck and no further" % int(LJ.REACH), near_edge and not beyond)
	run_until(func(): return false, 0.2)
	check("ladder manual: selected and parked, the reach ring shows on the ground", job._reach_ring != null
		and job._reach_ring.visible and absf((job._reach_ring.mesh as TorusMesh).outer_radius - LJ.REACH * game.TILE) < 0.01)
	check("ladder manual: a tap before the crew boards is refused (gun locked)", not van.order_move(v.cell, v)
		and job.person == null and van.path.is_empty())
	sm.ladder_board()
	ok = run_until(func(): return job.crew_aboard() and job.job in [LJ.Job.WORK, LJ.Job.UP], 120.0)
	check("ladder manual: Board (B) takes the crew into the basket", ok and rig.crew_in_basket == LT.CREW
		and sm.selection_actions().get("crew", false), "job %d crew %d" % [job.job, rig.crew_in_basket])
	# Rescue mode: the crew fetches the person by itself; a tap on them meanwhile is no mistake.
	ok = run_until(func(): return job.person == v, 30.0)
	check("ladder manual: the basket goes up for the person, tapped again or not", ok and van.order_move(v.cell, v)
		and van.order_move(v.cell) and job.person == v and v.st != VictimScript.St.WAITING)
	ok = run_until(func(): return v.st == VictimScript.St.WAITING, 240.0)
	check("ladder manual: brought down to the kerb", ok and not v.held, "st %d job %d" % [v.st, job.job])
	ok = run_until(func(): return job.job == LJ.Job.WORK and job.crew_aboard(), 60.0)
	check("ladder manual: the carrier is back in the basket, ready for the next tap", ok, "job %d" % job.job)
	# Water for the gun: the nearest hydrant, or one brought to the kerb.
	if job.hose_st == LJ.Hose.NONE:
		var wp = WPS.new()
		game.world.add_child(wp)
		wp.setup(game, van.cell, D.Src.HYDRANT)
		game.water_points.append(wp)
		job.pick_source(wp)
	run_until(func(): return job.hose_st == LJ.Hose.ON, 5.0)
	# The mode switch stays on every difficulty.
	sm.set_selected_role("attack")
	check("ladder manual: the mode switch still works (attack)", rig.mode == LT.Mode.ATTACK
		and run_until(func(): return rig.gun_ready(), 20.0))
	sm.set_selected_agent(D.Agent.FOAM)
	check("ladder manual: the player picks the gun's agent (foam)", job.agent == D.Agent.FOAM
		and sm.selection_actions().agent == D.Agent.FOAM)
	sm.cycle_agent()
	check("ladder manual: C cycles the gun's agent", job.agent == game.next_agent(D.Agent.FOAM))
	sm.set_selected_agent(D.Agent.WATER)
	var fire := _fire_in_reach(job)
	check("ladder manual: a burning tile in the ladder's reach", fire.x >= 0)
	if fire.x >= 0:
		g.ignite(fire, D.Fire.NORMAL, 0.6, false, true, true)  # water helps: a normal fire, whatever the building stores
		run_until(func(): return false, 3.0)
		check("ladder manual: until the player points the gun it takes the fire in reach", run_until(func(): return job.spraying, 60.0)
			and job.aim_cell.x < 0, "tgt %s wet %s" % [job.target, job.wet()])
		var reach: bool = job.can_reach(fire)
		check("ladder manual: tapping the fire directs the ladder there", van.order_move(fire) and job.aim_cell == fire
			and van.path.is_empty(), "reach %s job %d busy %s crew %s" % [reach, job.job, rig.busy(), job.crew_aboard()])
		ok = run_until(func(): return job.spraying and job.target == fire, 60.0)
		var before: float = g.intensity[g.idx(fire)]
		run_until(func(): return false, 3.0)
		check("ladder manual: the gun puts out the tapped fire", ok and g.intensity[g.idx(fire)] < before + 0.001,
			"%f -> %f tgt %s wet %s" % [before, g.intensity[g.idx(fire)], job.target, job.wet()])
	# Out of reach: refused, the truck stays and keeps its aim.
	var far := Vector2i(-1, -1)
	for c in [van.cell + Vector2i(30, 0), van.cell - Vector2i(30, 0), van.cell + Vector2i(0, 30), van.cell - Vector2i(0, 30)]:
		if g.in_bounds(c):
			far = c
			break
	if far.x >= 0:
		var aim: Vector2i = job.aim_cell
		check("ladder manual: a tile out of reach is refused", not van.order_move(far) and job.aim_cell == aim
			and van.path.is_empty() and rig.is_deployed())
	# Legs again: a full pack-up where it stands, the hose uncoupled and rolled back too.
	var hooked: bool = job.hose_st != LJ.Hose.NONE
	run_until(func(): return not rig.busy(), 30.0)  # Legs waits for the ladder to stop moving
	sm.ladder_legs()
	var legs_taken: bool = job.job == LJ.Job.LEAVING
	ok = run_until(func(): return rig.is_stowed() and not rig.crew_out and job.job == LJ.Job.IDLE and job.hose_st == LJ.Hose.NONE, 240.0)
	run_until(func(): return false, 2.0)  # the hydrant must not hook up again by itself
	check("ladder manual: Legs again packs up in place (legs up, crew out, ladder stowed, no hose)", ok and hooked
		and van.path.is_empty() and not job.legs_down() and rig.crew_in_basket == 0 and job.hose_st == LJ.Hose.NONE
		and job.source == null and van.supply == null, "hooked %s hose %d taken %s job %d busy %s stowed %s" % [hooked, job.hose_st,
		legs_taken, job.job, rig.busy(), rig.is_stowed()])
	check("ladder manual: packed up, it can leave at once", job.ready_to_drive() and not rig.blocks_driving()
		and van.order_move(van.cell + Vector2i(0, 3)) and job.job != LJ.Job.LEAVING)
	game.station_vehicles.erase("ladder")
	game.career.lifetime = stars


## A building tile of D.LADDER_STOREYS or more with a wall on a road: {cell, face} or {}.
func _tall_window() -> Dictionary:
	var g = game.grid
	for i in g.mat.size():
		if g.bld[i] < 0 or game.tile_storeys[i] < D.LADDER_STOREYS:
			continue
		var c: Vector2i = g.cell_of(i)
		for d in g.DIRS:
			var n: Vector2i = c + d
			# Off the edge road (an engine must find room nearby), with a low building close by:
			# the ladder's gun tests need a fire in reach.
			if g.in_bounds(n) and g.mat[g.idx(n)] == D.Mat.ROAD and not g.station_set.has(n) \
					and n.x >= 3 and n.y >= 3 and n.x < g.w - 3 and n.y < g.h - 3 \
					and _fire_near(game.cell_to_world(c), 5) != Vector2i(-1, -1):
				return {"cell": c, "face": Vector3(d.x, 0, d.y)}
	return {}


## The building tile nearest ladder job `job`'s turntable that its gun can put out (can_reach), or (-1, -1).
func _fire_in_reach(job: Node3D) -> Vector2i:
	var g = game.grid
	var c: Vector2i = game.world_to_cell(job.axis_point())
	var r := int(ceil(job.REACH))
	var best := Vector2i(-1, -1)
	var bd := INF
	for y in range(c.y - r, c.y + r + 1):
		for x in range(c.x - r, c.x + r + 1):
			var n := Vector2i(x, y)
			if not g.in_bounds(n) or g.bld[g.idx(n)] < 0 or not job.can_reach(n):
				continue
			var d := Vector2(n - c).length()
			if d < bd:
				bd = d
				best = n
	return best


## A one-storey building tile (the gun reaches its flames from a basket at the kerb) within r tiles
## (round) of world point p, nearest first; (-1, -1) if none.
func _fire_near(p: Vector3, r: int) -> Vector2i:
	var g = game.grid
	var c: Vector2i = game.world_to_cell(p)
	var best := Vector2i(-1, -1)
	var bd := INF
	for y in range(c.y - r, c.y + r + 1):
		for x in range(c.x - r, c.x + r + 1):
			var n := Vector2i(x, y)
			if not g.in_bounds(n) or g.bld[g.idx(n)] < 0 or game.tile_storeys[g.idx(n)] > 1:
				continue
			var d := Vector2(n - c).length()
			if d <= r and d < bd:
				bd = d
				best = n
	return best


## A left mouse press at `p` (local to the control it is sent to).
func _click_at(p: Vector2) -> InputEventMouseButton:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = p
	return ev


## Settings from the menu sheet: the shift pauses under the card, every pick acts at once,
## and another language keeps the shift going.
func _shift_settings_tests() -> void:
	var st = game.settings
	var kept: Dictionary = st.values.duplicate()
	game._rebuild_hud(false)  # its switches show the settings as they are now
	var fx_were: bool = game.fx_enabled
	game.fx_enabled = true
	var rows: Array = game.hud.hud_menu.find_children("*", "Button", true, false) \
		.filter(func(b): return b.text == tr("settings.title"))
	check("shift: the menu sheet has a Settings row", rows.size() == 1)
	rows[0].pressed.emit()
	var sc = game.hud.settings_card
	check("... it shows the card over the dimmed shift, paused", game.hud.settings_panel.is_visible_in_tree()
		and sc.dim.is_visible_in_tree() and game.paused and game.hud.full_card_open())
	(sc.sliders["vol_music"] as HSlider).value = 0.3
	check("... the music slider sets its bus", absf(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Music")) - linear_to_db(0.3)) < 0.01)
	game.grid.ignite(game.grid.building_tiles[0][0], D.Fire.NORMAL, 0.9)
	game.fire_vis.refresh()
	st.set_value("quality", 0)
	check("... Fastest: burning fires turn simple at once, no shadows", game.simple_fire and not game.daylight.sun.shadow_enabled
		and Array(game.fire_fx_keys).any(func(k): return str(k).ends_with("|s")))
	st.set_value("quality", 3)
	check("... Pretty: full fires and shadows again", not game.simple_fire and game.daylight.sun.shadow_enabled
		and not Array(game.fire_fx_keys).any(func(k): return str(k).ends_with("|s")))
	game.fx_enabled = fx_were
	game.fire_vis.refresh()
	(sc.switches["labels"] as Button).button_pressed = false
	check("... names over the map go", (game.camera.cull_mask & D.NAME_LAYER) == 0)
	(sc.switches["labels"] as Button).button_pressed = true
	(sc.switches["info"] as Button).button_pressed = true
	check("... Info shows the full details", game.hud.info_text().contains(tr("info.hide_details")))
	game.hud.toggle_info()
	sc.open()
	check("... key I turns them off, and the switch follows", not game.hud.info_expanded
		and not (sc.switches["info"] as Button).button_pressed)
	check("... Info and Help are no longer in the menu sheet", game.hud.hud_menu.find_children("*", "Button", true, false).size() == 5)
	sc.help_button.pressed.emit()
	check("... the help button opens the help card in its place", game.hud.help_panel.is_visible_in_tree()
		and not game.hud.settings_panel.visible and not game.paused)
	game.hud.toggle_help()
	sc.open()
	game.hud.add_callout("before the switch")
	var units: Array = game.units.duplicate()
	var money: float = game.money
	var grid = game.grid
	(sc.language_buttons[0] as Button).pressed.emit()
	await runner.process_frame
	await runner.process_frame
	check("another language: the same shift goes on, Settings still open", game.in_mission() and game.grid == grid
		and game.units == units and game.money == money and game.hud.settings_panel.is_visible_in_tree() and game.paused
		and not game.hud.menu_panel.visible and game.hud.top_bar.visible)
	check("... its menu is in that language and the radio log is kept", game.hud.end_shift_button.text == "Schicht beenden"
		and game.hud.callouts.has("before the switch"), game.hud.end_shift_button.text)
	var esc := InputEventAction.new()
	esc.action = "cancel"
	esc.pressed = true
	game.view.handle(esc)
	check("Esc closes Settings and the shift goes on", not game.hud.settings_panel.visible and not game.hud.settings_card.dim.visible
		and not game.paused and game.in_mission())
	game.paused = true
	game.hud.settings_card.open()
	game.hud.close_cards()
	check("a shift paused before stays paused", game.paused)
	game.paused = false
	for k in kept:
		st.set_value(k, kept[k])
	game._rebuild_hud(false)


## Every shift starts with the station building in the middle of the area the HUD leaves
## free, at the default zoom and turn, whatever the last view was.
func _start_view_tests() -> void:
	var district: String = game.district
	var city: int = game.city_seed
	var fleet: Array = game.station_vehicles.duplicate()
	var vp: Vector2 = game.get_viewport().get_visible_rect().size
	var free_mid := Vector2(vp.x * 0.5, (game.hud.top_cover() + vp.y - game.hud.bottom_cover()) * 0.5)
	var off: Array = []
	var pushed: Array = []
	for town in [["elm", 0], ["maple", 0], ["random", 1], ["random", 74], ["random", 4711]]:
		for bays in [2, D.MAX_BAYS]:
			game.district = town[0]
			game.city_seed = town[1]
			game.station_vehicles.assign(["engine", "carrier"])
			while game.station_vehicles.size() < bays:
				game.station_vehicles.append("")
			_leave_view_turned()
			game.start_mission(1, 5)
			var miss := _station_on_screen(bays).get_center().distance_to(free_mid)
			if miss > 2.0 or game.cam_zoom != game.CAM_SIZE or not is_equal_approx(game.camera.rotation.y, deg_to_rad(game.CAM_YAW)):
				off.append("%s, %d bays: %.1f px off" % [town, bays, miss])
			var at: Vector3 = game.cam_target
			game.view.clamp_camera()
			if not at.is_equal_approx(game.cam_target):
				pushed.append(town)
	check("a shift starts with the whole station in the middle of the free view, in every district", off.is_empty(), str(off))
	check("... well inside the map: the first pan does not jump", pushed.is_empty(), str(pushed))
	game.district = district
	game.city_seed = city
	game.station_vehicles.assign(fleet)
	game.endless = true
	_leave_view_turned()
	game.start_mission(1, 5)
	check("... an endless shift too", _station_on_screen(fleet.size()).get_center().distance_to(free_mid) < 2.0)
	game.endless = false
	var before: Vector3 = game.cam_target
	game.view.pan_screen(Vector2(80, 0))
	game.step(DT)
	check("... and the player can move the view at once", game.cam_target.distance_to(before) > 0.5)


func _leave_view_turned() -> void:
	game.view.turn_camera(2.0)
	game.view.zoom(9.0)
	game.focus_camera(Vector3.ZERO)


## Screen rect around the centres of the first `bays` bays, from the ground up to the office roof.
func _station_on_screen(bays: int) -> Rect2:
	var box := AABB(game.station.bay_center(0), Vector3(0, game.station.OFFICE_ROOF, 0))
	for k in bays:
		box = box.merge(AABB(game.station.bay_center(k), Vector3.ZERO))
	var out := Rect2(game.camera.unproject_position(box.get_endpoint(0)), Vector2.ZERO)
	for k in range(1, 8):
		out = out.expand(game.camera.unproject_position(box.get_endpoint(k)))
	return out
