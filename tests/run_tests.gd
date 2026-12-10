extends SceneTree
## Fast headless tests. No main scene, no rendering, no frame waiting:
## the simulation is stepped directly in a loop, so a 5-minute mission runs in milliseconds.
##
## Run:   ./run_tests.sh                 (fast suites: grid, station, city, mission)
##        ./run_tests.sh all             (+ the slow balance bot)
##        ./run_tests.sh grid,mission    (pick suites)
## Exit code 0 = all pass, 1 = failures.

const D = preload("res://scripts/core/game_data.gd")
const FireGrid = preload("res://scripts/core/fire_grid.gd")
const FireFx = preload("res://scripts/fx/fire_fx.gd")
const MainScript = preload("res://scripts/core/main.gd")
const VictimScript = preload("res://scripts/units/victim.gd")
const MobileUnitScript = preload("res://scripts/units/mobile_unit.gd")
const FireEngineScript = preload("res://scripts/units/fire_engine.gd")
const HoseCrewScript = preload("res://scripts/units/hose_crew.gd")
const BuildingKitScript = preload("res://scripts/world/building_kit.gd")
const UnitKitScript = preload("res://scripts/world/unit_kit.gd")

const Autopilot = preload("res://scripts/core/autopilot.gd")
const Districts = preload("res://scripts/core/districts.gd")
const DT := 0.1

var game: Node
var passed := 0
var failed := 0


var _started := false


func _initialize() -> void:
	game = MainScript.new()
	game.manual_step = true
	game.fx_enabled = false
	root.add_child(game)


## Tests start on the first frame, once the game node is inside the tree.
func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	_run_all()
	return false


func _run_all() -> void:
	var suites: PackedStringArray = ["grid", "station", "touch", "city", "accident", "mission"]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--suite="):
			suites = a.trim_prefix("--suite=").split(",")
	var t0 := Time.get_ticks_msec()
	game.endless = false  # the menu loads the saved mode; tests start in mission mode
	game.district = "elm"  # nor the player's district: tests are written for Elm Park
	game.time_of_day = 0
	game.station_mgr.reset_station()  # tests start from a new station (never saved in test runs)
	_open_all_marks()
	if "grid" in suites:
		_suite("grid rules", _grid_tests)
	if "station" in suites:
		_suite("fire station", _station_tests)
		_suite("practice yard", _drill_tests)
		_suite("save slots", _save_tests)
		_suite("career stars and debug", _career_tests)
	if "touch" in suites:
		_suite("touch and on-screen buttons", _touch_tests)
	if "city" in suites:
		_suite("city life", _city_tests)
	if "traffic" in suites:  # only the traffic flow and parking lot checks (also part of "city")
		_suite("traffic flow", _traffic_flow_tests)
		_suite("parking lots", _parking_tests)
	if "accident" in suites:
		_suite("car accidents", _accident_tests)
	if "mission" in suites:
		_suite("mission", _mission_tests)
	if "balance" in suites:
		_suite("balance bot", _balance_tests)
	print("RESULT: %d passed, %d failed in %.1fs" % [passed, failed, (Time.get_ticks_msec() - t0) / 1000.0])
	quit(1 if failed > 0 else 0)


func _suite(name: String, fn: Callable) -> void:
	var t := Time.get_ticks_msec()
	print("=== %s ===" % name)
	fn.call()
	print("    (%.2fs)" % ((Time.get_ticks_msec() - t) / 1000.0))


var _last_check_ms := 0


func check(name: String, ok: bool, detail := "") -> void:
	if ok:
		passed += 1
	else:
		failed += 1
	var now := Time.get_ticks_msec()
	var slow := ""
	if _last_check_ms > 0 and now - _last_check_ms > 3000:
		slow = "  [slow: %.1fs]" % ((now - _last_check_ms) / 1000.0)  # time since the check before
	_last_check_ms = now
	print("%s %s %s%s" % ["PASS" if ok else "FAIL", name, detail, slow])


## Step the game until cond is true or max_seconds of game time pass.
func run_until(cond: Callable, max_seconds: float) -> bool:
	var t := 0.0
	while t < max_seconds:
		if cond.call():
			return true
		if not game.is_playing():
			return cond.call()
		game.step(DT)
		t += DT
	return cond.call()


## A fire engine with no bay of its own (rolls out of the first bay), sent to tile c.
func _engine_to(c: Vector2i) -> Node3D:
	var e: Node3D = game.station_mgr.spawn_vehicle("engine")
	if not e.order_move(c):
		game.units.erase(e)
		e.free()
		return null
	return e


## A troop carrier with no bay of its own drives its rescue crew towards tile c; the crew.
func _crew_to(c: Vector2i) -> Node3D:
	var van: Node3D = game.station_mgr.spawn_vehicle("carrier")
	van.order_move(c)
	return van.dropped


# ------------------------------------------------------------------ grid

func _building_with(g: FireGrid, hazard: int) -> int:
	for b in g.building_names.size():
		if g.building_hazard[b] == hazard and (g.building_tiles[b] as Array).size() >= 5:
			return b
	return -1


func _fresh(hazard: int) -> Array:
	var g := FireGrid.new()
	g.setup(7, 1.0)
	var b := _building_with(g, hazard)
	var c: Vector2i = g.building_tiles[b][4]
	g.ignite(c, -1, 0.5)
	return [g, c]


func _grid_tests() -> void:
	_district_tests()
	# Hydrants stand on the kerb: every one is on a road tile beside a yard or building
	# (never on a junction, where it would end up in the middle of the crossing).
	var gq := FireGrid.new()
	gq.setup(1, 1.0)
	var bad_h: Array[String] = []
	for wp_cell in gq.water_at.keys():
		if gq.water_at[wp_cell] != D.Src.HYDRANT:
			continue
		var kerb := false
		for d in FireGrid.DIRS:
			var n: Vector2i = wp_cell + d
			if gq.in_bounds(n) and gq.mat[gq.idx(n)] != D.Mat.ROAD:
				kerb = true
		if not kerb:
			bad_h.append(str(wp_cell))
	check("every hydrant stands on a kerb, none on a junction", bad_h.is_empty(), ", ".join(bad_h))
	var g := FireGrid.new()
	g.setup(7, 1.0)
	check("map is square", g.w == 50 and g.h == 50, "%dx%d" % [g.w, g.h])
	var n_blocks := 0
	for k in g.building_names.size():
		n_blocks += 0 if g.building_is_house[k] else 1
	check("map parsed", g.building_names.size() > 60 and n_blocks == 22, "%d buildings, %d blocks" % [g.building_names.size(), n_blocks])
	var n_houses := 0
	for k in g.building_names.size():
		n_houses += 1 if g.building_is_house[k] else 0
	check("map has 40-70 single houses besides the apartment blocks", n_houses >= 40 and n_houses <= 70 and n_houses < g.building_names.size(), "%d houses" % n_houses)
	var garage_ok := not g.garage_set.is_empty()
	for gc in g.garage_set:
		var gb: int = g.bld[g.idx(gc)]
		garage_ok = garage_ok and gb >= 0 and g.building_is_house[gb] and (g.building_tiles[gb] as Array).has(gc)
	check("garages belong to the house next to them", garage_ok, "%d garages" % g.garage_set.size())
	check("some houses have gardens", not g.garden_set.is_empty())
	check("map has a fire station: 2 bays and 3 plots to grow into", g.station_tiles.size() == 10 and g.station_bays.size() == 5
		and g.expansion_set.size() == 6 and g.closed_set.size() == 6)
	var st0: Vector2i = g.station_tiles[0]
	check("fire station lot never burns", not g.ignite(st0, D.Fire.OIL, 0.5, false, true, true))
	check("fire station lot is not an exit", not g.exit_set.has(g.station_tiles[g.station_tiles.size() - 1]))
	check("map has a two-bay hospital", g.hospital_tiles.size() == 4 and g.hospital_bays.size() == 2)
	check("hospital lot never burns", not g.ignite(g.hospital_tiles[0], D.Fire.OIL, 0.5, false, true, true))
	check("hospital is not a building", g.bld[g.idx(g.hospital_tiles[0])] < 0)
	# Vehicles use the garage doors (east), never the station walls.
	var through_walls := 0
	var any_tile := func(_t: Vector2i) -> bool: return true
	for bay in g.station_bays:
		var s0: Vector2i = g.station_bays[0]  # NW tile of the 2x2 station
		for target in [s0 + Vector2i(0, -1), s0 + Vector2i(-1, 0), s0 + Vector2i(-1, 1), s0 + Vector2i(1, -1)]:
			for p in [g.road_path(bay, {target: true}, any_tile), g.road_path(target, {bay: true}, any_tile), g.bfs_path(bay, {target: true}, any_tile)]:
				for k in range(1, p.size()):
					var a_in: bool = g.station_set.has(p[k - 1])
					var b_in: bool = g.station_set.has(p[k])
					if (a_in or b_in) and absi(p[k].x - p[k - 1].x) != 1:
						through_walls += 1  # a north/south step into, out of or inside the station
					elif a_in != b_in and (p[k] if a_in else p[k - 1]).x < (p[k - 1] if a_in else p[k]).x:
						through_walls += 1  # in or out through the back (west) wall
	check("units enter and leave the station only through the garage doors", through_walls == 0, "%d wall crossings" % through_walls)
	var h_walls := 0
	var h0: Vector2i = g.hospital_bays[0]  # NW tile of the 2x2 hospital
	for bay in g.hospital_bays:
		for target in [h0 + Vector2i(0, -1), h0 + Vector2i(-1, 0), h0 + Vector2i(-1, 1), h0 + Vector2i(1, -1)]:
			for p in [g.road_path(bay, {target: true}, any_tile), g.road_path(target, {bay: true}, any_tile), g.bfs_path(bay, {target: true}, any_tile)]:
				for k in range(1, p.size()):
					var a_in: bool = g.hospital_set.has(p[k - 1])
					var b_in: bool = g.hospital_set.has(p[k])
					if (a_in or b_in) and absi(p[k].x - p[k - 1].x) != 1:
						h_walls += 1
					elif a_in != b_in and (p[k] if a_in else p[k - 1]).x < (p[k - 1] if a_in else p[k]).x:
						h_walls += 1
	check("ambulances enter and leave the hospital only through its bay doors", h_walls == 0, "%d wall crossings" % h_walls)
	check("exits exist", g.exits.size() > 10, "%d exits" % g.exits.size())
	var hz := {}
	for v in g.building_hazard:
		hz[v] = true
	check("all 3 fire types present", hz.size() == 3)

	var r := _fresh(D.Fire.OIL)
	g = r[0]
	var c: Vector2i = r[1]
	check("oil building burns as oil", g.ftype[g.idx(c)] == D.Fire.OIL)
	var before := g.burning_count()
	var worse := false
	for k in 10:
		worse = g.apply_agent(c, D.Agent.WATER, 0.2).worse or worse
	check("water on oil is worse", worse and g.intensity[g.idx(c)] > 0.5)
	check("water on oil spreads it", g.burning_count() > before, "%d -> %d" % [before, g.burning_count()])

	r = _fresh(D.Fire.OIL)
	g = r[0]
	c = r[1]
	var out := false
	for k in 5:
		out = g.apply_agent(c, D.Agent.FOAM, 0.2).extinguished or out
	check("foam extinguishes oil", out and not g.is_burning(c))

	r = _fresh(D.Fire.ELECTRIC)
	g = r[0]
	c = r[1]
	g.apply_agent(c, D.Agent.WATER, 0.2)
	check("water on electrical is worse", g.intensity[g.idx(c)] > 0.5)
	out = false
	for k in 8:
		out = g.apply_agent(c, D.Agent.CO2, 0.2).extinguished or out
	check("CO2 extinguishes electrical", out and not g.is_burning(c))

	r = _fresh(D.Fire.NORMAL)
	g = r[0]
	c = r[1]
	out = false
	for k in 5:
		out = g.apply_agent(c, D.Agent.WATER, 0.2).extinguished or out
	check("water extinguishes normal", out)

	r = _fresh(D.Fire.NORMAL)
	g = r[0]
	for k in 200:
		g.tick()
	var burnt := 0
	for f in g.fuel:
		if f <= 0.0:
			burnt += 1
	check("unchecked fire spreads", g.burning_count() + burnt > 3, "%d burning, %d burnt" % [g.burning_count(), burnt])

	r = _fresh(D.Fire.NORMAL)
	g = r[0]
	g.max_burning = 5
	var peak := 0
	for k in 300:
		g.tick()
		peak = maxi(peak, g.burning_count())
	check("burning-tile cap holds", peak <= 5, "peak %d of 5" % peak)

	# Pace: seconds until half of an untouched building is burning, per difficulty.
	for diff in 3:
		var secs: Array[String] = []
		var worst := 9999.0
		for seed_value in 5:
			var pg := FireGrid.new()
			pg.setup(100 + seed_value, D.DIFFICULTY[diff].spread)
			pg.max_burning = int(D.DIFFICULTY[diff].max_tiles)
			var pb := 0  # building A, 9 tiles
			pg.building_hazard[pb] = D.Fire.NORMAL  # pace of a normal fire (oil grows ~30% faster)
			var tiles: Array = pg.building_tiles[pb]
			pg.ignite(tiles[4], -1, 0.35, false, false, true)
			var ticks := 0
			while ticks < 2000:
				pg.tick()
				ticks += 1
				var n := 0
				for tc in tiles:
					if pg.is_burning(tc) or pg.fuel[pg.idx(tc)] <= 0.0:
						n += 1
				if n * 2 >= tiles.size():
					break
			var sec := ticks * 0.5
			worst = minf(worst, sec)
			secs.append("%.0f" % sec)
		# Design: an untouched fire reaches the next tiles after about 20-30s (Easy a bit slower).
		var lo: float = [28.0, 20.0, 18.0][diff]
		var hi: float = [40.0, 30.0, 28.0][diff]
		check("%s: fire spreads through a building in %.0f-%.0fs" % [D.DIFFICULTY[diff].name, lo, hi], worst >= lo and worst <= hi, "fastest %.0fs  [%s]" % [worst, ", ".join(secs)])

	var path := g.bfs_path(Vector2i(2, 3), g.exit_set, func(_n): return true)
	check("path to exit", path.size() > 1 and g.exit_set.has(path[path.size() - 1]))

	# Vehicles keep to the roads: (6,1) yard -> (6,5) yard via the road column x=6.
	var open_tile := func(t: Vector2i) -> bool: return g.mat[g.idx(t)] != D.Mat.BUILDING
	var drive := g.road_path(Vector2i(2, 7), {Vector2i(20, 0): true}, open_tile)
	var grass := 0
	for t in drive:
		if g.mat[g.idx(t)] == D.Mat.YARD:
			grass += 1
	check("road_path stays on roads", drive.size() > 1 and grass == 0, "%d yard tiles in %s" % [grass, drive])
	# Keep right: eastbound along the lower lane (row 8) of the two-lane road at rows 7-8.
	var east := g.road_path(Vector2i(3, 7), {Vector2i(22, 7): true}, open_tile)
	var upper := 0
	for t in east:
		if t.y == 7:
			upper += 1
	check("vehicles keep to the right-hand lane", east.size() > 1 and upper == 2, "%d tiles in the westbound lane: %s" % [upper, east])
	check("every road is two lanes wide", g.lane_h(Vector2i(5, 0)) == -1 and g.lane_h(Vector2i(5, 1)) == 1
		and g.lane_h(Vector2i(5, 7)) == -1 and g.lane_h(Vector2i(5, 8)) == 1
		and g.lane_v(Vector2i(8, 4)) == 1 and g.lane_v(Vector2i(9, 4)) == -1 and g.is_junction(Vector2i(8, 7))
		and g.lane_h(Vector2i(8, 4)) == 0 and g.lane_v(Vector2i(5, 7)) == 0)
	_test_one_way(g, open_tile)
	_test_dead_ends(g, open_tile)
	_test_roundabout(g, open_tile)
	var walk := g.bfs_path(Vector2i(2, 7), {Vector2i(20, 0): true}, open_tile)
	check("road_path reaches goal", drive.size() > 1 and drive[drive.size() - 1] == Vector2i(20, 0) and drive.size() >= walk.size())

	var kinds := {}
	for wp in g.water_points:
		kinds[wp.kind] = true
	check("map has hydrants, ponds and a lake", kinds.has(D.Src.HYDRANT) and kinds.has(D.Src.POND) and kinds.has(D.Src.LAKE)
		and g.water_points.size() >= 4, "%d sources" % g.water_points.size())
	# The lake: several tiles of water in a park, never burns, nobody crosses it.
	var lake_ok := g.lake_set.size() >= 4
	for lc in g.lake_set:
		lake_ok = lake_ok and g.water_at.get(lc, -1) == D.Src.LAKE and g.fuel[g.idx(lc)] <= 0.0 \
			and not g.ignite(lc, D.Fire.NORMAL, 0.5, false, true, true)
	check("lake tiles are water sources that never burn", lake_ok, "%d lake tiles" % g.lake_set.size())
	var lk: Vector2i = g.lake_set.keys()[0]
	var lake_w := Vector2i(lk.x - 3, lk.y)
	var lake_e := Vector2i(lk.x + 4, lk.y)
	var crossed := false
	for p in [g.bfs_path(lake_w, {lake_e: true}, open_tile), g.road_path(lake_w, {lake_e: true}, open_tile)]:
		for pc in p:
			crossed = crossed or g.lake_set.has(pc)
	check("nobody walks or drives across the lake", not crossed)

	# Water on oil splashes at the same rate whether applied in small or big steps.
	var counts: Array[int] = []
	for step in [0.01, 0.1]:
		var sg := FireGrid.new()
		sg.setup(3, 1.0)
		var sc: Vector2i = sg.building_tiles[_building_with(sg, D.Fire.OIL)][4]
		var n := 0
		for k in int(20.0 / step):
			sg.ignite(sc, D.Fire.OIL, 0.5, false, true, true)
			sg.intensity[sg.idx(sc)] = 0.5
			var res := sg.apply_agent(sc, D.Agent.WATER, step)
			if (res.spread as Array).size() > 0:
				n += 1
				for d in FireGrid.DIRS:  # put the splash out so the next one can land
					var nb: Vector2i = sc + d
					sg.intensity[sg.idx(nb)] = 0.0
					sg.fuel[sg.idx(nb)] = 1.0
		counts.append(n)
	check("oil splash rate is step-size independent", absi(counts[0] - counts[1]) <= 14 and counts[0] > 10,
		"small steps %d, big steps %d splashes (expect ~32)" % [counts[0], counts[1]])


# ------------------------------------------------------------------ mission

func _quiet_building() -> int:
	for b in game.grid.building_names.size():
		var hot := false
		for t in game.grid.building_tiles[b]:
			if game.grid.is_burning(t):
				hot = true
		if not hot and not game.grid.building_destroyed[b]:
			return b
	return -1


func _yard_next_to(b: int) -> Vector2i:
	for t in game.grid.building_tiles[b]:
		for d in FireGrid.DIRS:
			var n: Vector2i = t + d
			if game.grid.in_bounds(n) and game.grid.mat[game.grid.idx(n)] == D.Mat.YARD and game.crew_at(n) == null:
				return n
	return Vector2i(-1, -1)


## Fewer fire lights (one per cluster of 3 tiles), an incident cap that grows with the
## station (crashes count), and arrows for fires behind the HUD, kept apart.
func _fire_load_tests() -> void:
	_quiet_start()
	var g: FireGrid = game.grid
	var row: Array[Vector2i] = []
	for y in g.h:
		for x in g.w - 6:
			var ok := true
			for k in 6:
				var c := Vector2i(x + k, y)
				ok = ok and g.bld[g.idx(c)] < 0 and not g.blocked_set.has(c)
			if ok:
				for k in 6:
					row.append(Vector2i(x + k, y))
				break
		if not row.is_empty():
			break
	for c in row:
		g.intensity[g.idx(c)] = 0.6
		g.ftype[g.idx(c)] = D.Fire.NORMAL
	game._refresh_tiles()
	check("6 burning tiles in a row light 2 fire lights", game.fire_light_count() == 2, "%d" % game.fire_light_count())
	for c in row:
		g.intensity[g.idx(c)] = 0.0
	game._refresh_tiles()
	check("lights go out with the fire", game.fire_light_count() == 0)
	_incident_cap_tests()
	_quiet_start()
	g = game.grid
	var before: int = game.incident_dir.incidents()
	game.incident_dir.accident(0, false)
	check("a crash counts toward the incident cap", game.incident_dir.incidents() == before + 1, "%d -> %d" % [before, game.incident_dir.incidents()])
	# Arrows: a fire hidden behind the bay bar gets one.
	_quiet_start()
	g = game.grid
	var ind = game.hud.fire_indicators
	game.hud.show_game()
	game.focus_camera(game.cell_to_world(Vector2i(g.w / 2, g.h / 2)))  # not wherever an earlier suite left it
	var bar: Rect2 = game.hud.toolbar.get_global_rect()
	var cam: Camera3D = game.camera
	var hit := Vector2i(-1, -1)
	var spots: Array[Vector2] = []
	for k in range(0, int(bar.size.x * 0.5), 50):  # across the whole bar, from the middle out
		for dx in [k, -k] if k > 0 else [0]:
			for dy in [0.0, -0.3, 0.3]:
				spots.append(bar.get_center() + Vector2(dx, dy * bar.size.y))
	for sp in spots:
		var o := cam.project_ray_origin(sp)
		var n := cam.project_ray_normal(sp)
		var w := o + n * ((1.0 - o.y) / n.y)  # where the arrow aims (1 m up)
		var c: Vector2i = game.world_to_cell(w)
		if g.in_bounds(c) and g.bld[g.idx(c)] >= 0 and bar.has_point(cam.unproject_position(game.cell_to_world(c) + Vector3(0, 1, 0))):
			hit = c
			break
	if hit.x >= 0:
		g.intensity[g.idx(hit)] = 0.5
		ind._process(0.0)
		var found := false
		for s in ind.sites:
			found = found or (s.pos as Vector3).distance_to(game.cell_to_world(hit)) < game.TILE * 3.0
		check("a fire behind the bay bar gets an arrow", found, "%d arrows" % ind.sites.size())
		g.intensity[g.idx(hit)] = 0.0
	else:
		check("a fire behind the bay bar gets an arrow (no building under the bar)", false, "bar %s" % bar)
	var list := [{"screen": Vector2(400, 300)}, {"screen": Vector2(400, 300)}, {"screen": Vector2(410, 305)}]
	ind.spread(list, Rect2(0, 0, 1600, 900), 80.0)
	var worst := 9999.0
	for a in 3:
		for b in range(a + 1, 3):
			worst = minf(worst, (list[a].screen as Vector2).distance_to(list[b].screen))
	check("overlapping arrows are pushed 2 sizes apart", worst >= 79.0, "%.1f px" % worst)


## Difficulty incident caps (user, 2026-12-08): Easy one at a time, Normal at most two
## (the second only with 3+ vehicles and one ready in its bay), Hard grows with bays.
func _incident_cap_tests() -> void:
	_quiet_start()
	var g: FireGrid = game.grid
	var saved: Array = game.station_vehicles.duplicate()
	var diff0: int = game.difficulty
	var set_out := func(out: bool) -> void:
		for k in game.station_mgr.bays_built():
			var v = game.station_mgr.bay_vehicle(k)
			if v:
				v.at_home = not out
	game.difficulty = 1
	game.incident_dir.refresh_fire_cap()
	check("Normal, start station (2 vehicles): one incident at a time", game.incident_dir.incident_cap() == 1,
		"%d (%d vehicles)" % [game.incident_dir.incident_cap(), game.incident_dir.vehicles_owned()])
	while game.station_mgr.bays_built() < D.MAX_BAYS:
		game.station_vehicles.append("")
	game.incident_dir.refresh_fire_cap()
	check("Normal, 5 bays but only 2 vehicles: still one at a time", game.incident_dir.incident_cap() == 1, "%d" % game.incident_dir.incident_cap())
	for k in game.station_mgr.bays_built():
		if game.station_vehicles[k] == "":
			game.station_vehicles[k] = "engine"
			game.station_mgr.spawn_vehicle("engine", k)
	game.incident_dir.refresh_fire_cap()
	check("Normal, full station, all ready: two at once, never more", game.incident_dir.incident_cap() == 2,
		"%d (%d ready)" % [game.incident_dir.incident_cap(), game.incident_dir.vehicles_ready()])
	check("Normal, full station: burning tiles capped for two sites", g.max_burning == int(D.DIFFICULTY[1].max_tiles_cap),
		"%d" % g.max_burning)
	set_out.call(true)
	check("Normal: every vehicle out at the first incident, no second one", game.incident_dir.incident_cap() == 1, "%d" % game.incident_dir.incident_cap())
	game.station_mgr.bay_vehicle(0).at_home = true
	check("Normal: one engine back in its bay, a second incident may come", game.incident_dir.incident_cap() == 2, "%d" % game.incident_dir.incident_cap())
	# A due alarm waits while the cap is reached.
	set_out.call(true)
	game.incident_dir.accident(0, false)
	game.schedule = [{"t": 0.0, "kind": "flareup"}]
	game.incident_dir.run_schedule()
	check("Normal: a due alarm waits while no vehicle is free", game.alarm_waiting and game.schedule.size() == 1)
	set_out.call(false)
	game.difficulty = 0
	check("Easy: a full station still means one incident at a time", game.incident_dir.incident_cap() == 1, "%d" % game.incident_dir.incident_cap())
	game.difficulty = 2
	var hard: Dictionary = D.DIFFICULTY[2]
	set_out.call(true)
	game.incident_dir.refresh_fire_cap()
	var extra: int = D.MAX_BAYS - 2
	check("Hard unchanged: grows with every bay, vehicles out or not",
		game.incident_dir.incident_cap() == int(hard.max_sites) + extra / int(hard.bays_per_site)
		and g.max_burning == int(hard.max_tiles) + extra * int(hard.tiles_per_bay), "%d / %d" % [game.incident_dir.incident_cap(), g.max_burning])
	game.difficulty = diff0
	game.station_vehicles.assign(saved)


## Flare-ups relight only a spot put out lately; otherwise a fresh fire in a building that
## has not burned yet (not the same house over and over).
func _flareup_tests() -> void:
	var g = game.grid
	var burned := {}
	for i in g.intensity.size():
		if g.ever_burned[i] == 1:
			burned[g.bld[i]] = true
		g.intensity[i] = 0.0
	game.out_at.clear()
	game.incident_dir.flareup()
	var lit := -1
	for i in g.intensity.size():
		if g.intensity[i] > 0.0:
			lit = g.bld[i]
	check("flare-up with nothing put out lately: a new fire in a building that never burned",
		lit >= 0 and not burned.has(lit), "building %d" % lit)
	for i in g.intensity.size():
		g.intensity[i] = 0.0
	var spot: Vector2i = g.building_tiles[lit][0]
	g.fuel[g.idx(spot)] = 1.0
	game.out_at[spot] = game.mission_time - 10.0
	game.incident_dir.flareup()
	check("flare-up relights a spot put out seconds ago", g.is_burning(spot))
	g.intensity[g.idx(spot)] = 0.0
	game.out_at[spot] = game.mission_time - D.FLAREUP_WINDOW - 5.0
	game.incident_dir.flareup()
	check("... but not one put out long ago", not g.is_burning(spot) and not game.out_at.has(spot))


func _mission_tests() -> void:
	_fire_load_tests()
	# Time of day picked in the menu: fixed options hold, "Day to night" moves on.
	var saved_tod: int = game.load_time_of_day()
	game.set_time_of_day(2)  # Night
	game.start_mission(1, 42)
	check("night mission starts dark", game.daylight.night > 0.95, "night %.2f" % game.daylight.night)
	game.set_time_of_day(0)  # Day
	game.start_mission(1, 42)
	run_until(func(): return false, 30.0)
	game.mission_time = 280.0
	game.step(DT)
	check("day mission stays light", game.daylight.night < 0.01, "night %.2f" % game.daylight.night)
	game.set_time_of_day(3)  # Day to night
	game.start_mission(1, 42)
	var light0: float = game.daylight.night
	game.mission_time = 280.0
	game.step(DT)
	check("day-to-night mission gets dark", light0 < 0.01 and game.daylight.night > 0.95, "%.2f -> %.2f" % [light0, game.daylight.night])
	game.set_time_of_day(saved_tod)
	game.start_mission(1, 42)
	check("initial outbreak burning", game.grid.burning_count() >= 1)
	check("initial victims spawned", game.victims.size() >= 2, "%d victims" % game.victims.size())
	_flareup_tests()
	game.start_mission(1, 42)

	# Fire-type cues come from the effect itself (fire_fx.gd).
	game.fx_enabled = true
	var cues := {}
	for hz in [D.Fire.OIL, D.Fire.ELECTRIC, D.Fire.NORMAL]:
		var bb := _building_with(game.grid, hz)
		var tc: Vector2i = game.grid.building_tiles[bb][0]
		game.grid.ignite(tc, -1, 0.9, false, false, true)
		game._refresh_tiles()
		cues[hz] = game.fire_fx[game.grid.idx(tc)]
	check("fire effect: flames, embers and smoke particles", cues[D.Fire.NORMAL] != null
		and (cues[D.Fire.NORMAL] as Node).find_children("*", "GPUParticles3D", true, false).size() >= 3)
	var fx_n: Node3D = cues[D.Fire.NORMAL]
	if fx_n != null:
		fx_n.set_heat(0.1)
		var small: float = fx_n.flames.amount_ratio
		fx_n.set_heat(1.0)
		check("fire effect grows with the heat", fx_n.flames.amount_ratio > small and fx_n.heat == 1.0)
	check("no imported effects: nothing refers to the old Vefects pack", _no_vefects())
	check("oil fire = black smoke column", cues[D.Fire.OIL] != null and cues[D.Fire.OIL].get_node_or_null("BlackSmoke") != null)
	check("electrical fire = sparks", cues[D.Fire.ELECTRIC] != null and cues[D.Fire.ELECTRIC].get_node_or_null("ElectricSparks") != null)
	check("normal fire = plain flames", cues[D.Fire.NORMAL] != null and cues[D.Fire.NORMAL].get_node_or_null("BlackSmoke") == null \
		and cues[D.Fire.NORMAL].get_node_or_null("ElectricSparks") == null)
	# Ultra low quality: one plain cone per burning tile, nothing costly; swapped live.
	var q0: int = game.settings.get_value("quality")
	var lights0: int = game.fire_light_count()
	game.settings.values.quality = 0  # not set_value: tests never save settings
	game.settings.apply()
	var heavy := func(n: Node) -> int:
		return n.find_children("*", "GPUParticles3D", true, false).size() + n.find_children("*", "CPUParticles3D", true, false).size() \
			+ n.find_children("*", "OmniLight3D", true, false).size()
	var all_cones := true
	var all_light := true
	for hz in cues:
		var tc: Vector2i = game.grid.building_tiles[_building_with(game.grid, hz)][0]
		var fx_s: Node3D = game.fire_fx[game.grid.idx(tc)]
		all_cones = all_cones and fx_s != null and fx_s.cone != null and fx_s.get_child_count() == 1
		all_light = all_light and fx_s != null and heavy.call(fx_s) == 0
	check("ultra low: each burning tile is one glowing cone", all_cones)
	check("ultra low: no particles, no lights in the fire", all_light)
	check("ultra low: no fire glow lights, no wall flames", game.fire_light_count() == 0 and game.side_fx.all(func(f): return f == null))
	var fx_c: Node3D = game.fire_fx[game.grid.idx(game.grid.building_tiles[_building_with(game.grid, D.Fire.NORMAL)][0])]
	if fx_c != null and fx_c.cone != null:
		fx_c.set_heat(0.1)
		var low_h: float = fx_c.cone.scale.y
		fx_c.set_heat(1.0)
		check("ultra low: the cone grows with the heat", fx_c.cone.scale.y > low_h)
		check("ultra low: cones share one mesh and an animated material", fx_c.cone.mesh == fx_c._cone_mesh
			and fx_c.cone.material_override is ShaderMaterial
			and (fx_c.cone.material_override as ShaderMaterial).shader == FireFx.CONE_SHADER)
		var tips := {}
		for t in [D.Fire.NORMAL, D.Fire.OIL, D.Fire.ELECTRIC]:
			tips[str(FireFx.CONE_LOOK[t].base) + str(FireFx.CONE_LOOK[t].tip)] = true
		check("ultra low: each fire type has its own cone colours", tips.size() == 3)
	game.settings.values.quality = q0
	game.settings.apply()
	var back: Node3D = game.fire_fx[game.grid.idx(game.grid.building_tiles[_building_with(game.grid, D.Fire.NORMAL)][0])]
	check("back from ultra low: flames, embers and smoke again", back != null and back.cone == null
		and back.find_children("*", "GPUParticles3D", true, false).size() >= 3 and game.fire_light_count() == lights0, "lights %d / %d" % [game.fire_light_count(), lights0])
	# Agent spray shader (water / foam / CO2) on hose crews.
	game.money = 5000.0
	for ag in 3:
		var spot := _yard_next_to(_building_with(game.grid, ag))
		check("%s crew deployed with fx" % D.AGENT_NAMES[ag], game.deploy_hose_crew(spot, ag) != null)
		var tw: Node3D = game.crews[game.crews.size() - 1]
		var fx: Node3D = tw.spray_fx
		var ok_fx: bool = fx != null and fx.jet != null and fx.jet.draw_pass_1.surface_get_material(0) is ShaderMaterial
		check("%s crew has spray particles with shader" % D.AGENT_NAMES[ag], ok_fx)
		if ok_fx:
			fx.aim(Vector3(0, 1, 0), Vector3(6, 0, 0))
			check("%s stream emits and arcs to target" % D.AGENT_NAMES[ag], fx.jet.emitting and fx.jet_pm.initial_velocity_min > 0.0 and fx.splash.emitting,
				"v=%.1f life=%.2f" % [fx.jet_pm.initial_velocity_min, fx.jet.lifetime])
	for sp in [["agent_spray", "color_core"], ["ground", "grass_a"], ["building", "glass_lit"]]:
		var sh: Shader = load("res://shaders/%s.gdshader" % sp[0])
		var names: Array[String] = []
		for u in sh.get_shader_uniform_list():
			names.append(String(u.name))
		check("%s shader compiles" % sp[0], names.has(sp[1]), "%d uniforms" % names.size())
	var blk: MeshInstance3D = null
	for bm in game.block_meshes:
		if bm != null:
			blk = bm
			break
	check("buildings use the building shader", blk != null and blk.material_override is ShaderMaterial)
	check("ground uses the ground shader", game.ground.meshes.size() > 0 and game.ground.meshes[0].material_override is ShaderMaterial)
	check("the ground is a few meshes, not one per tile", game.ground.meshes.size() <= 3, "%d meshes" % game.ground.meshes.size())
	game.fx_enabled = false
	game._refresh_tiles()

	# Wall fires: a well-alight building tile burns out through its exterior walls only.
	game.fx_enabled = true
	var wb := 0
	var wt: Vector2i = game.grid.building_tiles[wb][4]  # centre of a 3x3 building: no exterior face
	var we: Vector2i = game.grid.building_tiles[wb][0]  # corner: two exterior faces
	game.grid.ignite(wt, -1, 0.9, false, false, true)
	game.grid.ignite(we, -1, 0.9, false, false, true)
	game._refresh_tiles()
	var faces := func(c: Vector2i) -> int:
		var n := 0
		for k in 4:
			if game.side_fx[game.grid.idx(c) * 4 + k] != null:
				n += 1
		return n
	check("burning corner tile has flames on its 2 outer walls", faces.call(we) == 2, "%d faces" % faces.call(we))
	check("inner building tile has no wall flames", faces.call(wt) == 0)
	game.fx_enabled = false
	game._refresh_tiles()

	# Rescue: trapped victim via crew, mobile victim walks out.
	game.start_mission(1, 42)
	game.money = 5000.0
	var b := _quiet_building()
	var tiles: Array = game.grid.building_tiles[b]
	var trapped: Node3D = game.spawn_victim(VictimScript.Kind.TRAPPED, tiles[tiles.size() - 1])
	var mobile: Node3D = game.spawn_victim(VictimScript.Kind.MOBILE, tiles[0])
	var trapped2: Node3D = game.spawn_victim(VictimScript.Kind.TRAPPED, tiles[tiles.size() - 1])  # same room
	check("trapped victim shows a beacon above the roof", trapped.beam.visible and trapped.label.position.y > game._tile_top(game.grid.idx(trapped.cell)),
		"label y %.1f" % trapped.label.position.y)
	check("right-click anywhere on the building finds the trapped victim", game.victim_near(tiles[0]) != null
		and game.victim_near(tiles[1]) != null and game.victim_near(tiles[1]).is_active())
	check("trapped victim waves for help or lies injured", UnitKitScript.playing(trapped.body) in ["wave", "down"])
	var crew: Node3D = _crew_to(_yard_next_to(b))
	check("rescue crew dispatched", crew != null)
	check("rescue crew starts at the fire station", crew != null and game.grid.station_set.has(crew.cell), "at %s" % crew.cell)
	check("crew accepts rescue order", crew != null and crew.order_rescue(trapped))
	var on_stretcher := [false]
	var out := run_until(func():
		on_stretcher[0] = on_stretcher[0] or (crew.carrying == trapped and crew.model_name == "rescue_carry" \
			and absf(trapped.position.y - VictimScript.STRETCHER_HEIGHT) < 0.01)
		return trapped.st == VictimScript.St.WAITING, 120.0)
	check("crew carries the victim out on a stretcher", out and on_stretcher[0])
	var drop: Vector2i = trapped.cell
	check("victim put down at a safe kerb outside", game.is_drop_tile(drop) and game.grid.bld[game.grid.idx(drop)] < 0, "at %s" % drop)
	var lies: Vector2i = game.world_to_cell(trapped.position)
	check("... lying on the sidewalk beside it, not in the road", not game.grid.is_street(lies)
		and not game.grid.walk_sides(lies).is_empty() and (lies - drop).length() == 1.0, "at %s, kerb %s" % [lies, drop])
	check("crew heads back in for the other person in the building", crew.target_victim == trapped2, "target %s" % crew.target_victim)
	check("victim not put down on a vehicle's tile (crew van parked at the kerb)", (game.transports + game.units).all(
		func(n): return not is_instance_valid(n) or not n.drives() or n.cell != drop),
		"at %s, van at %s" % [drop, crew.van.cell if crew.van and is_instance_valid(crew.van) else Vector2i(-1, -1)])
	if crew.van and is_instance_valid(crew.van):
		var van_at: Vector2i = crew.van.cell
		crew.van.cell = drop
		check("a kerb with a parked vehicle on it is no drop-off spot", not game.is_drop_tile(drop))
		crew.van.cell = van_at
	check("crew puts the stretcher away", crew.model_name == "rescue_crew" and crew.carrying == null)
	check("ambulance leaves the hospital", game.ambulances.size() == 1 and game.grid.hospital_set.has(game.ambulances[0].cell))
	var amb: Node3D = game.ambulances[0] if game.ambulances.size() > 0 else null
	check("ambulance picks up the victim: rescued", run_until(func(): return trapped.st == VictimScript.St.SAVED, 60.0))
	check("ambulance parked next to the victim", amb != null and Vector2(amb.cell - drop).length() <= 1.0)
	check("ambulance drives back into the hospital", amb != null and run_until(func(): return not game.ambulances.has(amb), 60.0)
		and amb.cell == amb.home)
	check("mobile victim reached an exit", run_until(func(): return mobile.st == VictimScript.St.SAVED, 60.0))
	check("... and the second trapped person is carried out too", run_until(func(): return trapped2.is_out() or trapped2.st == VictimScript.St.SAVED, 120.0), "st %d crew at %s" % [trapped2.st, crew.cell])

	# Rescue crews stay out of buildings that hold no victim.
	var rc2: Node3D = _crew_to(Vector2i(1, 3))  # west of building A
	check("crew won't walk into an empty building", rc2 != null and not rc2.order_move(game.grid.building_tiles[0][4]))
	check("crew routes around buildings", rc2 != null and rc2.order_move(Vector2i(6, 3)))
	var through := false
	if rc2:
		for pc in rc2.path:
			if game.grid.bld[game.grid.idx(pc)] >= 0:
				through = true
	check("crew route avoids building tiles", rc2 != null and not through)

	# Hose crew: deploy, relocate, set up again.
	var oil_b := _building_with(game.grid, D.Fire.OIL)
	check("hose crew deployed", game.deploy_hose_crew(_yard_next_to(oil_b), D.Agent.FOAM) != null)
	var hc: Node3D = game.crews[game.crews.size() - 1]
	var other := -1  # nearest other building (the map is big: the last one may be far away)
	var oil_c: Vector2i = game.grid.building_tiles[oil_b][0]
	var best_d := INF
	for k in game.grid.building_names.size():
		var dk := Vector2(game.grid.building_tiles[k][0] - oil_c).length()
		if k != oil_b and k != b and dk < best_d:
			best_d = dk
			other = k
	var newc := _yard_next_to(other)
	check("hose crew accepts relocation", hc.order_move(newc), "to %s" % newc)
	check("hose crew relocated and set up", run_until(func(): return hc.is_deployed() and hc.cell == newc, 60.0))

	_water_tests()

	# Middle mouse drag turns the camera around the view centre.
	var yaw0: float = game.camera.rotation.y
	var centre0: Vector3 = game.cam_target
	var mmb := InputEventMouseButton.new()
	mmb.button_index = MOUSE_BUTTON_MIDDLE
	mmb.pressed = true
	game._unhandled_input(mmb)
	var drag := InputEventMouseMotion.new()
	drag.relative = Vector2(200, 0)
	game._unhandled_input(drag)
	mmb.pressed = false
	game._unhandled_input(mmb)
	game._unhandled_input(drag)  # released: no more turning
	var turned: float = absf(angle_difference(game.camera.rotation.y, yaw0))
	var looks_at_centre: bool = (game.camera.position - game.cam_distance * game.camera.basis.z).distance_to(centre0) < 0.01
	check("middle mouse drag turns the camera (and only while held)", absf(turned - 1.0) < 0.01 and looks_at_centre, "turned %.2f rad" % turned)
	game.camera.rotation.y = yaw0
	game.view.update_camera()

	# Day to night: afternoon sun at the start, dark with night lights on later.
	game.time_of_day = 3  # "Day to night" (not saved; restored below)
	game.start_mission(1, 42)
	var dl: Node3D = game.daylight
	var lamp: OmniLight3D = game.street_lamps[0] if game.street_lamps.size() > 0 else null
	check("mission starts in afternoon sun", dl.night == 0.0 and dl.sun.visible and dl.sun.light_energy > 1.0)
	check("street lamps along the roads, off by day", game.street_lamps.size() >= 8 and not lamp.visible,
		"%d lamps" % game.street_lamps.size())
	var fc: Vector2i = game.grid.building_tiles[0][0]
	game.grid.ignite(fc, -1, 0.8, false, false, true)
	game._refresh_tiles()
	var fl: OmniLight3D = game.fire_lights[game.grid.idx(fc)]
	check("burning tile glows (fire light)", fl.visible and fl.light_energy > 1.0 and fl.omni_range > 5.0)
	game.money = 5000.0
	var neng: Node3D = _engine_to(_yard_next_to(1))
	var spots: Array = neng.find_children("*", "SpotLight3D", true, false)
	dl.update(120.0)
	check("golden hour: sun lower and warmer, lamps still off", dl.sun.rotation_degrees.x > -30.0 and dl.night == 0.0 and not lamp.visible)
	dl.update(300.0)
	check("night: sun down, moon up", not dl.sun.visible and dl.moon.visible and dl.night == 1.0)
	check("night: street lamps on", lamp.visible and lamp.light_energy > 1.0)
	check("night: engine headlights on", spots.size() == 2 and (spots[0] as SpotLight3D).light_energy > 1.0)
	check("night: building windows lit (shader)", is_equal_approx(float(game.building_mat.get_shader_parameter("night")), 1.0))

	# Electrical fire cuts the power nearby: lamps and windows go dark, then come back.
	game.start_mission(1, 42)
	for i in game.grid.intensity.size():
		game.grid.intensity[i] = 0.0
	game.schedule = [{"t": 99999.0, "kind": "flareup"}]
	game.mission_time = 300.0  # night
	var elec_b := _building_with(game.grid, D.Fire.ELECTRIC)
	var elec_c: Vector2i = game.grid.building_tiles[elec_b][0]
	var near_lamp: OmniLight3D = null
	var far_lamp: OmniLight3D = null
	for l in game.street_lamps:
		var dist := Vector2((l.get_meta("cell") as Vector2i) - elec_c).length()
		if dist <= D.POWER_OUTAGE_RADIUS - 1.0 and near_lamp == null:
			near_lamp = l
		elif dist > D.POWER_OUTAGE_RADIUS + 3.0 and far_lamp == null:
			far_lamp = l
	game.grid.ignite(elec_c, -1, 0.6, false, false, true)
	for k in 20:
		game.step(0.1)
	var eblk: MeshInstance3D = game.block_meshes[game.grid.idx(elec_c)]
	check("electrical fire: lamps nearby go dark", near_lamp != null and not near_lamp.visible and near_lamp.light_energy == 0.0,
		"lamp %s" % (near_lamp.get_meta("cell") if near_lamp else "none"))
	check("electrical fire: lamps far away stay on", far_lamp != null and far_lamp.visible)
	check("electrical fire: windows nearby go dark", float(eblk.get_instance_shader_parameter("power")) == 0.0 and not game.has_power(elec_c))
	for i in game.grid.intensity.size():
		game.grid.intensity[i] = 0.0
	for k in 20:
		game.step(0.1)
	check("fire out: power back, lamps and windows on again", near_lamp.visible and near_lamp.light_energy > 1.0
		and float(eblk.get_instance_shader_parameter("power")) == 1.0 and game.has_power(elec_c))
	game.time_of_day = game.load_time_of_day()

	# Fast-forward drops back to 1x when the next alarm fires.
	game.start_mission(1, 11)
	for i in game.grid.intensity.size():
		game.grid.intensity[i] = 0.0  # first fire out: on Normal a 2-vehicle station takes one at a time
	game.toggle_fast_forward()
	var alarms_before: int = game.schedule.size()
	run_until(func(): return game.schedule.size() < alarms_before, 400.0)
	check("fast-forward turns off on new alarm", game.schedule.size() < alarms_before and not game.fast_forward)

	# Buildings: whole storeys, one door each; vegetation on yards.
	var whole := true
	for bk in game.grid.building_names.size():
		var hgt: float = game.building_heights[bk]
		if not game.grid.building_is_house[bk] and absf(hgt / game.FLOOR_HEIGHT - roundf(hgt / game.FLOOR_HEIGHT)) > 0.001:
			whole = false
	check("apartment heights are whole storeys", whole, str(game.building_heights))
	var pitched := true
	for c in game.house_roofs:
		var ti: int = game.grid.idx(c)
		pitched = pitched and game._tile_top(ti) > game.tile_storeys[ti] * game.FLOOR_HEIGHT
	for c in game.grid.garage_set:
		pitched = pitched and game.tile_storeys[game.grid.idx(c)] == 1 and game.garage_doors.has(c)
	check("houses have pitched roofs, garages one storey with a door", pitched and not game.house_roofs.is_empty())
	check("every building has a door facing out", game.doors.size() == game.grid.building_names.size())
	var kit_ok := true
	var roof_ok := true
	for i in game.block_meshes.size():
		var bm: MeshInstance3D = game.block_meshes[i]
		if bm == null:
			continue
		if bm.mesh == null or bm.mesh.get_surface_count() == 0:
			kit_ok = false
			continue
		var top: float = game._tile_top(i)
		# Roof slab top sits at the building height; parapets and props may stick out above.
		var aabb: AABB = bm.mesh.get_aabb()
		if game.grid.fuel[i] > 0.0 and aabb.end.y < top - 0.01:
			roof_ok = false
	check("building tiles use kit meshes", kit_ok)
	check("kit roofs reach the building height", roof_ok)
	check("trees and grass tufts on yards", game.vegetation.trees.size() > 5 and game.vegetation.tuft_mm.instance_count > 100,
		"%d trees, %d tufts" % [game.vegetation.trees.size(), game.vegetation.tuft_mm.instance_count])
	var tc: Vector2i = game.vegetation.trees.keys()[0]
	var tree_mi: MeshInstance3D = game.vegetation.trees[tc]
	var healthy_mesh: Mesh = tree_mi.mesh
	game.grid.fuel[game.grid.idx(tc)] = 0.0
	game.vegetation.refresh()
	check("burnt yard swaps the tree for a dead one", tree_mi.mesh != healthy_mesh and tree_mi.mesh.get_surface_count() > 0)

	# A tile collapsing mid-building turns to rubble and its neighbours grow walls on that side.
	game.start_mission(1, 42)
	var mid: Vector2i = game.grid.building_tiles[0][4]  # centre of the 3x3 building A
	var mi: int = game.grid.idx(mid)
	game.grid.fuel[mi] = 0.0
	game._refresh_tiles()
	check("collapsed tile shows rubble", (game.block_meshes[mi] as MeshInstance3D).mesh == BuildingKitScript.rubble_mesh())
	var closed := true
	for d in game.grid.DIRS:
		var nb: MeshInstance3D = game.block_meshes[game.grid.idx(mid + d)]
		if nb.mesh.get_aabb().position.y > 0.01:
			closed = false
	check("neighbours of a collapsed tile get walls down to the ground", closed)

	# Unit models come from the Blender kit; the engine's accent part follows its agent.
	game.money = 5000.0
	var keng: Node3D = _engine_to(_yard_next_to(1))
	keng.set_agent(D.Agent.FOAM)
	var accent_ok := false
	for s in keng.model.mesh.get_surface_count():
		var am := keng.model.get_surface_override_material(s) as StandardMaterial3D
		if am and am.albedo_color.is_equal_approx(D.AGENT_COLORS[D.Agent.FOAM]):
			accent_ok = true
	check("engine uses the kit model with agent-coloured accents", accent_ok)
	var models_ok := true
	for mname in ["victim_down", "rescue_carry", "ambulance", "station_bay", "roller_door", "station_office", "station_tower", "construction_site", "hospital"]:
		var kmi: MeshInstance3D = UnitKitScript.make(mname, game.make_mat(Color.WHITE))
		models_ok = models_ok and kmi.mesh != null and kmi.mesh.get_surface_count() > 0
		kmi.free()
	check("kit has victim, stretcher team, ambulance, fire station modules and hospital models", models_ok)
	# Crews are rigged: skeleton, skinned mesh, looping idle + walk that swing the legs.
	var rig_ok := true
	for rname in ["hose_crew", "rescue_crew", "rescue_carry"]:
		var rm: Node3D = UnitKitScript.make_rigged(rname, game.make_mat(Color.WHITE))
		root.add_child(rm)
		var sk: Skeleton3D = rm.find_children("*", "Skeleton3D", true, false)[0]
		var ap: AnimationPlayer = rm.get_node("Anim")
		var leg := sk.find_bone(rname + ".f0.leg.L")
		var has_anims: bool = ap.has_animation("idle") and ap.has_animation("walk") \
			and ap.get_animation("walk").loop_mode == Animation.LOOP_LINEAR
		ap.play("walk")
		ap.seek(0.25, true)  # quarter cycle: legs at full swing
		ap.advance(0.0)
		var swing := sk.get_bone_pose_rotation(leg).get_angle() if leg >= 0 else 0.0
		var skinned := UnitKitScript.mesh_of(rm).skin != null or UnitKitScript.mesh_of(rm).get_parent() == sk
		rig_ok = rig_ok and has_anims and leg >= 0 and swing > 0.3 and skinned
		if not rig_ok:
			print("  rig %s: anims %s leg %d swing %.2f" % [rname, has_anims, leg, swing])
		rm.free()
	check("crews are rigged with idle and walk cycles", rig_ok)
	var wcrew: Node3D = _crew_to(_yard_next_to(1))
	wcrew.dismount(wcrew.cell, wcrew.position)
	wcrew._last_pos = wcrew.position
	wcrew.position += Vector3(0.05, 0, 0)
	wcrew._animate_walk(1.0 / 60.0)
	var wap: AnimationPlayer = wcrew.model.get_node("Anim")
	check("walking crew plays its walk cycle, faster when moving faster", wap.current_animation == "walk" and wap.speed_scale > 1.0,
		"%s x%.2f" % [wap.current_animation, wap.speed_scale])
	wcrew._animate_walk(0.2)
	check("standing crew goes back to idle", wap.current_animation == "idle")

	check("engine reaches further than a hose crew", D.ENGINE_RANGE > D.HANDLINE_RANGE)
	# The player picks the engine's agent; the wrong one holds fire instead of feeding it.
	game.start_mission(1, 7)
	game.money = 5000.0
	for ft in [D.Fire.OIL, D.Fire.ELECTRIC, D.Fire.NORMAL]:
		var eb := _building_with(game.grid, ft)
		var etiles: Array = game.grid.building_tiles[eb]
		var ec: Vector2i = etiles[0]
		game.grid.ignite(ec, -1, 0.6, false, false, true)
		var eng: Node3D = _engine_to(_yard_next_to(eb))
		if ft != D.Fire.NORMAL:
			# Water on oil / electrical: the engine and its attack crew hold fire.
			run_until(func(): return eng.path.is_empty() and eng.attack.is_out() and eng.attack.path.is_empty(), 30.0)
			var burning0: int = game.grid.burning_count()
			for k in 30:
				eng.advance(0.1)
				eng.attack.advance(0.1)
			check("engine on Water holds fire on %s (no splash, no spread)" % D.FIRE_NAMES[ft], eng.target.x < 0
				and eng.attack.holding and game.grid.burning_count() == burning0, "target %s holding %s" % [eng.target, eng.attack.holding])
		eng.set_agent(ft)
		check("engine's attack crew follows its agent", eng.attack._agent() == ft)
		var put_out := run_until(func(): return not game.grid.is_burning(ec), 30.0)
		check("engine set to %s puts out the %s fire" % [D.AGENT_NAMES[ft], D.FIRE_NAMES[ft]], eng != null and eng.agent == ft and put_out)

	# Tank: an engine parked out of hose reach sprays from its tank, runs dry, refills at a source, comes back.
	game.start_mission(1, 7)
	game.money = 5000.0
	var dry := Vector2i(-1, -1)
	var dry_b := -1
	for bi in game.grid.building_tiles.size():
		var yc := _yard_next_to(bi)
		if yc.x >= 0 and game.find_supply(yc, null, true).is_empty():
			dry = yc
			dry_b = bi
			break
	check("map has a yard out of hose reach", dry.x >= 0)
	if dry.x >= 0:
		var tank_tile: Vector2i = game.grid.building_tiles[dry_b][0]
		game.grid.ignite(tank_tile, -1, 1.0, false, false, true)
		var teng: Node3D = _engine_to(dry)
		teng.set_agent(game.grid.ftype[game.grid.idx(tank_tile)])
		check("dry engine starts with a full tank", teng.tank == D.ENGINE_TANK)
		check("dry engine sprays from its tank", run_until(func(): return teng.cell == teng.park and teng.tank < D.ENGINE_TANK, 60.0),
			"at %s tank %.1f" % [teng.cell, teng.tank])
		var near_fire := false
		for y in range(teng.cell.y - 1, teng.cell.y + 2):
			for x in range(teng.cell.x - 1, teng.cell.x + 2):
				near_fire = near_fire or (Vector2i(x, y) == tank_tile)
		check("engine parks at least 2 tiles from the fire", not near_fire, "asked %s, parked %s" % [dry, teng.cell])
		check("a parked engine's tile is taken for every other vehicle", game.vehicle_claims(teng.cell, null)
			and not game.vehicle_claims(teng.cell, teng))
		game.grid.ignite(tank_tile, -1, 1.0, false, false, true)
		teng.tank = 0.3
		check("empty engine drives off to refill", run_until(func(): return teng.run == FireEngineScript.Run.TO_REFILL \
			or teng.run == FireEngineScript.Run.FILLING, 10.0), "run %d tank %.2f" % [teng.run, teng.tank])
		check("engine refills and returns to its spot", run_until(func(): return teng.run == FireEngineScript.Run.NONE \
			and teng.cell == teng.park and teng.path.is_empty() and teng.tank > D.ENGINE_TANK * 0.5, 90.0),
			"at %s run %d tank %.1f" % [teng.cell, teng.run, teng.tank])

	# Unattended: must end, cap must hold, alarms must queue.
	game.start_mission(1, 42)
	game.money = 0.0
	var cap: int = D.DIFFICULTY[1].max_tiles
	var peak := 0
	var held := false
	var t := 0.0
	while game.is_playing() and t < 1200.0:
		game.step(DT)
		t += DT
		peak = maxi(peak, game.grid.burning_count())
		held = held or game.alarm_waiting
	check("fire load never exceeds cap", peak <= cap, "peak %d of %d tiles" % [peak, cap])
	check("alarms held back at capacity", held)
	check("unattended mission ends", not game.is_playing(), "won=%s t=%.0fs lost=%d bld=%d" % [game.won, game.mission_time, game.victims_lost, game.buildings_lost])
	check("score computed", game.last_score >= 0, "score %d" % game.last_score)

	game.start_mission(0, 99)
	game.schedule.clear()
	for i in game.grid.intensity.size():
		game.grid.intensity[i] = 0.0
	game.step(DT)
	check("all fires out after last alarm = victory", game.won and not game.is_playing())

	# Endless mode: alarms never run out, all fires out doesn't end it, only losses or End shift.
	game.endless = true
	game.start_mission(0, 99)
	game.money = 99999.0
	var queued_ok := true
	var alarms_seen := 0
	var gap_last := 0.0
	var t_end := 0.0
	while t_end < 1500.0 and game.is_playing():
		# Keep the block safe so only the alarm queue matters.
		for i in game.grid.intensity.size():
			game.grid.intensity[i] = 0.0
		for v in game.victims.duplicate():
			game.on_victim_saved(v, false)
		for w in game.accidents.duplicate():
			game.incident_dir.on_accident_cleared(w)  # crashes count toward the incident cap too
		game.step(1.0)
		t_end += 1.0
		queued_ok = queued_ok and game.schedule.size() >= 1
	alarms_seen = game.alarms_run
	check("endless: still on shift after 25 minutes with every fire out", game.is_playing() and queued_ok,
		"%d alarms, playing %s" % [alarms_seen, game.is_playing()])
	check("endless: alarms keep coming past the mission schedule", alarms_seen > D.SCHEDULE.size() + 10, "%d alarms" % alarms_seen)
	# The newest alarm's planned gap (an alarm that has to wait is pushed later, which
	# would shorten the gap measured between queued times).
	if not game.schedule.is_empty():
		gap_last = float(game.schedule.back().get("gap", 0.0))
	check("endless: alarms come faster as the shift goes on", gap_last < D.ENDLESS_START_GAP and gap_last >= D.ENDLESS_MIN_GAP, "gap %.1fs" % gap_last)
	game.end_shift()
	check("endless: End shift scores the run", not game.is_playing() and game.last_score > 0
		and game.score_lines.any(func(l): return l.begins_with("Alarms answered")), "score %d" % game.last_score)
	game.endless = true
	game.start_mission(1, 7)
	game.victims_lost = 99
	game.step(DT)
	check("endless: losses still end the shift", not game.is_playing() and not game.won)
	game.endless = false

	# The city behind the main menu: the autopilot runs an endless Easy shift.
	var bank0: int = game.bank
	var vehicles0: Array = game.station_vehicles.duplicate()
	game.start_mission(1, 7, true)
	check("menu city: counts as the menu, not a mission", game.is_in_menu() and not game.in_mission() and game.difficulty == 0)
	var engines0: Array = game.units.filter(func(u): return u.kind == MobileUnitScript.Kind.ENGINE)
	check("menu city: shows at least two engines and a carrier", engines0.size() >= 2 and game.transports.size() >= 1,
		"%d engines, %d carriers" % [engines0.size(), game.transports.size()])
	check("menu city: opens on a block already well alight", game.grid.burning_count() >= 4, "%d tiles" % game.grid.burning_count())
	var left: Array = [-1.0, -1.0]
	var burn_secs := 0.0
	var dt_run := 0.0
	while dt_run < 400.0:
		game.demo_think(DT)
		game.step(DT)
		dt_run += DT
		if game.grid.burning_count() > 0:
			burn_secs += DT
		for k in mini(2, engines0.size()):
			if left[k] < 0.0 and not engines0[k].at_home:
				left[k] = dt_run
	check("menu city: the first engine rolls out at once", left[0] >= 0.0 and left[0] < 2.0, "at %.1fs" % left[0])
	check("menu city: the second follows right behind", left[1] > left[0] + 1.5 and left[1] < left[0] + 6.0, "at %.1fs" % left[1])
	check("menu city: something is burning at least half the time", burn_secs > 0.5 * dt_run, "%.0f of %.0fs, %d lost" % [burn_secs, dt_run, game.buildings_lost])
	check("menu city: alarms keep coming and it never ends", game.alarms_run >= 3 and game.is_playing(), "%d alarms" % game.alarms_run)
	check("menu city: the station is left alone", game.bank == bank0 and game.station_vehicles == vehicles0)
	# The tune: full behind the menu, soft under a shift; game sounds stay off in the menu.
	var au = game.audio
	var menu_db: float = au.music_target_db()
	game.demo = false
	var shift_db: float = au.music_target_db()
	check("menu music: background in the menu, softer under a shift", menu_db < 0.0 and shift_db < menu_db - 6.0, "%.0f / %.0f dB" % [menu_db, shift_db])
	var AudioS = load("res://scripts/audio/audio.gd")
	check("music: calm song in the menu and a quiet city, alarm song during an incident",
		AudioS.mood_for(true, true, 3) == "anthem" and AudioS.mood_for(false, true, 0) == "anthem"
		and AudioS.mood_for(false, true, 1) == "drive" and AudioS.mood_for(false, false, 2) == "anthem")
	var Music = load("res://scripts/audio/music.gd")
	for id in [Music.CALM_SONG, Music.ALARM_SONG]:
		var tune: AudioStreamWAV = Music.render(id)
		var loud := 0
		for i in range(0, tune.data.size(), 2000):
			loud += 1 if absi(tune.data.decode_s16(i)) > 1500 else 0
		var seam := absi(tune.data.decode_s16(tune.data.size() - 2) - tune.data.decode_s16(0))
		check("music %s: a 16-bar loop, not silent, no click where it starts over" % id,
			tune.loop_mode == AudioStreamWAV.LOOP_FORWARD and loud > 100 and seam < 2500
			and absf(tune.data.size() / 2.0 / Music.RATE - Music.length(id)) < 0.01, "%d loud, seam %d" % [loud, seam])


## Water supply, hose crews, engines and transports: one self-contained scenario each,
## on a fresh map with no fire, so one scenario's crews never meddle with the next.
func _water_tests() -> void:
	_water_reach()
	_water_hose_crew()
	_water_tap()
	_water_engine()
	_water_refill_on_source()
	_water_head_on()
	_water_rides()
	_water_vans()


## Fresh map, no fire, money to spare; prints the scenario name so failures are easy to place.
func _scenario(name: String) -> FireGrid:
	print("  --- %s" % name)
	_quiet_start()
	game.money = 9000.0
	return game.grid


## A hose crew deployed at tile c, dropped off and charged (wet).
func _wet_crew_at(c: Vector2i) -> Node3D:
	game.deploy_hose_crew(c, D.Agent.WATER)
	var a: Node3D = game.crews[game.crews.size() - 1]
	run_until(func(): return a.wet and a.cell == c, 150.0)
	return a


func _water_reach() -> void:
	var g := _scenario("every building can be fought")
	# Every building can be fought: a placeable tile within crew range and hose reach.
	var bad: Array[String] = []
	var supplied := {}  # tile -> a crew there can be placed and supplied (find_supply is slow: once per tile)
	for b in g.building_names.size():
		var ok := false
		for i in g.mat.size():
			var c := g.cell_of(i)
			var near := false
			for bt in g.building_tiles[b]:
				if Vector2(c - (bt as Vector2i)).length() <= D.HANDLINE_RANGE - 0.5:
					near = true
					break
			if not near:
				continue
			if not supplied.has(c):
				supplied[c] = game.can_deploy_crew(c) and not game.find_supply(c).is_empty()
			if supplied[c]:
				ok = true
				break
		if not ok:
			bad.append(g.building_names[b])
	check("every building reachable by a supplied crew", bad.is_empty(), "unreachable: %s" % ", ".join(bad))

	# Supply lines keep to the sidewalks: no more road tiles than the shortest line, fewer
	# where a sidewalk way is in reach, and the hose lies on the paved strip.
	var more_road := 0
	var fewer_road := 0
	var lines := 0
	var road_of := func(p: Array) -> int:
		var n := 0
		for k in range(1, p.size() - 1):
			n += 1 if g.is_street(p[k]) else 0
		return n
	for i in range(0, g.mat.size(), 3):
		var c := g.cell_of(i)
		if not g.is_street(c):
			continue
		var r: Dictionary = game.find_supply(c, null, true)
		if r.is_empty() or r.path.size() < 4:
			continue
		var goal: Vector2i = r.path[r.path.size() - 1]
		var short: Array[Vector2i] = g.bfs_path(c, {goal: true}, game.hose_passable)
		lines += 1
		var a: int = road_of.call(r.path)
		var b: int = road_of.call(short)
		if a > b:
			more_road += 1
		elif a < b:
			fewer_road += 1
	check("supply lines never take more road than the shortest line", lines > 20 and more_road == 0,
		"%d lines, %d with more road" % [lines, more_road])
	check("... and keep off the road where a sidewalk way is in reach", fewer_road > 0, "%d of %d lines" % [fewer_road, lines])
	var off_strip := 0
	var strips := 0
	for i in g.mat.size():
		var c := g.cell_of(i)
		var sides: Array[int] = g.walk_sides(c)
		if sides.size() != 1:
			continue
		strips += 1
		var d: Vector2i = g.DIRS[sides[0]]
		var rel: Vector3 = game.hose_spot(c) - game.cell_to_world(c)
		var out := rel.x * d.x + rel.z * d.y  # towards the road
		if out < game.TILE * 0.5 - D.SIDEWALK_W - 0.01:
			off_strip += 1
	check("a hose on a sidewalk tile lies on its paved strip", strips > 0 and off_strip == 0, "%d of %d off the strip" % [off_strip, strips])

	# No source in reach: can't set up.
	var saved_points: Array = game.water_points.duplicate()
	game.water_points.clear()
	check("no source in reach = can't place a hose crew", game.deploy_hose_crew(Vector2i(5, 3), D.Agent.WATER) == null)
	game.water_points = saved_points


func _water_hose_crew() -> void:
	var g := _scenario("hose crew lays its line and sprays")
	# Crew A lays a line to the nearest source (the pond); it doesn't spray until charged.
	game.deploy_hose_crew(Vector2i(11, 5), D.Agent.WATER)
	var a: Node3D = game.crews[game.crews.size() - 1]
	var van: Node3D = a.riding
	check("hose crew rides out of the fire station in a transport", van != null and g.station_set.has(a.cell)
		and a.dest == Vector2i(11, 5) and not a.visible and not a.in_traffic())
	check("no hose crew on the station lot", not game.can_deploy_crew(g.station_tiles[0]))
	check("transport drops the crew off at the kerb", run_until(func(): return a.riding == null, 90.0)
		and g.mat[g.idx(van.cell)] == D.Mat.ROAD and not g.station_set.has(van.cell) and a.visible,
		"van at %s" % [van.cell])
	var drop_d := absi(van.cell.x - 11) + absi(van.cell.y - 5)
	check("drop-off is the kerb nearest the crew's spot", drop_d <= 3, "%d tiles away" % drop_d)
	check("crew lays a supply line to the nearest source", a.supply in game.water_points and a.st == HoseCrewScript.St.TO_SOURCE, "path %s" % [a.hose_path])
	run_until(func(): return a.cell != van.cell, 10.0)
	check("transport parks out of the traffic", van.st == van.St.PARKED and not van.in_traffic() and not game.tile_taken(van.cell, null))
	var fire_c: Vector2i = g.building_tiles[1][4]
	g.ignite(fire_c, D.Fire.NORMAL, 0.6, false, true, true)
	var heat0: float = g.intensity[g.idx(fire_c)]
	game.step(0.5)
	check("no spraying while the line is being laid", g.intensity[g.idx(fire_c)] >= heat0)
	var src_tile: Vector2i = a.hose_path[a.hose_path.size() - 1]
	check("crew walks to the water source before laying hose",
		run_until(func(): return a.st == HoseCrewScript.St.LAYING, 20.0) and a.cell == src_tile, "at %s, source %s" % [a.cell, src_tile])
	check("crew lays the hose walking back to its spot", run_until(func(): return a.is_deployed(), 20.0) and a.cell == Vector2i(11, 5))
	check("crew walks to the source, lays hose back, gets water", run_until(func(): return a.wet, 40.0), "st %d" % a.st)
	check("continuous stream knocks the fire down", run_until(func(): return not g.is_burning(fire_c), 20.0))

	# Wrong agent: a charged water crew next to an oil fire holds its fire.
	var oil_c := Vector2i(-1, -1)
	for bt in g.building_tiles[1]:
		if Vector2(bt - a.cell).length() <= D.HANDLINE_RANGE - 0.5:
			oil_c = bt
	g.ignite(oil_c, D.Fire.OIL, 0.5, false, true, true)
	var oil0: float = g.intensity[g.idx(oil_c)]
	var burning0: int = g.burning_count()
	for k in 20:
		a.advance(0.1)  # spray logic only; no fire growth in between
	check("water crew holds fire on oil instead of making it worse", a.target.x < 0 and a.holding
		and g.intensity[g.idx(oil_c)] <= oil0 and g.burning_count() == burning0, "target %s holding %s" % [a.target, a.holding])
	g.intensity[g.idx(oil_c)] = 0.0

	# Moving within hose reach of the same source: take the line along, no new trip.
	run_until(func(): return a.wet, 40.0)
	var src0: Node = a.supply
	check("crew moves within reach dragging its hose", a.order_move(Vector2i(11, 7)) and a.dragging and a.supply == src0)
	var fetched := [false]
	var moved_wet := run_until(func():
		fetched[0] = fetched[0] or a.st == HoseCrewScript.St.TO_SOURCE
		return a.wet and a.cell == Vector2i(11, 7), 10.0)
	check("dragged hose: water again without a new trip to the source", moved_wet and not fetched[0] and a.supply == src0,
		"st %d wet %s fetched %s" % [a.st, a.wet, fetched[0]])
	check("moving out of hose reach fetches water again", a.order_move(Vector2i(2, 13)) and not a.dragging)
	run_until(func(): return a.st == HoseCrewScript.St.TO_SOURCE, 5.0)



func _water_tap() -> void:
	var g := _scenario("second crew taps a charged line")
	var a: Node3D = _wet_crew_at(Vector2i(11, 5))
	check("first crew charged at its spot", a.wet and a.cell == Vector2i(11, 5))
	# Crew B taps into A's charged line (wye) instead of running back to the hydrant.
	var tap_tile := Vector2i(-1, -1)
	for i in g.mat.size():
		var n := g.cell_of(i)
		if game.can_deploy_crew(n) and not a.hose_path.has(n):
			var fs: Dictionary = game.find_supply(n)
			if not fs.is_empty() and fs.src == a:
				tap_tile = n
				break
	game.deploy_hose_crew(tap_tile, D.Agent.FOAM)
	var b: Node3D = game.crews[game.crews.size() - 1]
	run_until(func(): return b.riding == null, 90.0)  # rides out in a transport first
	check("second crew taps the charged line", b.supply == a, "at %s, src %s" % [tap_tile, b.supply])
	check("tapped crew gets water", run_until(func(): return b.wet, 40.0))
	game.dismiss_crew(a)
	a.free()  # the harness never reaches the end of a frame, so free it now like the real game would
	game.step(0.05)
	check("dismissing the relay crew cuts the tapped crew's water at once", not b.wet, "st=%d supply=%s line=%s" % [b.st, b.supply, b.line_done])
	check("tapped crew reconnects elsewhere", run_until(func(): return b.wet, 40.0), "src %s" % b.supply)


## Driven straight onto a hydrant (no fire there): the engine fills its tank on the spot.
func _water_refill_on_source() -> void:
	_scenario("engine parked on a hydrant refills")
	var hyd = null
	var best := 1.0e9
	for wp in game.water_points:  # nearest hydrant to the station
		if wp.kind == D.Src.HYDRANT:
			var d: float = Vector2(wp.cell - Vector2i(24, 26)).length()
			if d < best:
				best = d
				hyd = wp
	check("map has a hydrant", hyd != null)
	if hyd == null:
		return
	var eng: Node3D = _engine_to(hyd.cell)
	check("engine can be sent onto the hydrant", eng != null)
	if eng == null:
		return
	eng.tank = D.ENGINE_TANK * 0.3
	check("engine stops on the hydrant and fills up there", run_until(func(): return eng.cell == hyd.cell and eng.run == FireEngineScript.Run.FILLING, 60.0),
		"at %s run %d (hydrant %s)" % [eng.cell, eng.run, hyd.cell])
	check("tank full, filling done", run_until(func(): return eng.tank >= D.ENGINE_TANK and eng.run == FireEngineScript.Run.NONE, 60.0),
		"tank %.1f" % eng.tank)
	check("it stays where it was parked", eng.cell == hyd.cell and eng.path.is_empty())


func _water_engine() -> void:
	var g := _scenario("engine lays a line, feeds crews, relays")
	# Engine with water aboard parks at its spot; a crew member lays the line from the hydrant.
	# An incident nearby (just out of deck gun reach) keeps it on scene working.
	for i in g.mat.size():
		var n := g.cell_of(i)
		var dd: Vector2i = n - Vector2i(16, 9)
		if g.mat[i] != D.Mat.ROAD and not g.water_at.has(n) and dd.x == D.INCIDENT_RADIUS - 1 and absi(dd.y) <= 3 \
				and Vector2(dd).length() > D.ENGINE_RANGE + 1.0:
			g.ignite(n, D.Fire.NORMAL, 0.5, false, true, true)
			g.fuel[i] = 1000.0  # burns on for the rest of the test
			check("a fire nearby keeps the engine on scene", g.is_burning(n))
			break
	var eng: Node3D = _engine_to(Vector2i(16, 9))
	check("engine rolls out of the fire station", eng != null and g.station_set.has(eng.cell))
	check("engine with a full tank parks first, crew walks the hose", run_until(func(): return eng.run == FireEngineScript.Run.CREW_LAYING, 30.0)
		and eng.cell == Vector2i(16, 9) and eng.layer != null and eng.layer.visible, "at %s run %d" % [eng.cell, eng.run])
	check("crew reaches the hydrant and lays back", run_until(func(): return eng.lay_phase == FireEngineScript.Lay.BACK, 30.0)
		and eng.cell == Vector2i(16, 9), "pos %.1f of %d" % [eng.lay_pos, eng.lay_end])
	check("crew climbs back aboard once the line is laid", run_until(func(): return eng.run == FireEngineScript.Run.NONE, 30.0)
		and not eng.layer.visible)
	check("engine has red and blue roof beacons", eng.beacons.size() == 2 and eng.beacon_lights.size() == 2)
	check("engine fetches water from a hydrant", run_until(func(): return eng.wet, 40.0), "src %s" % eng.supply)
	var feed: Dictionary = game.find_supply(Vector2i(15, 9))
	check("engine is a water source for nearby crews", not feed.is_empty() and feed.src == eng)
	# A second engine with no hydrant or pond in reach relays from the hooked-up one,
	# coupling up beside it (not under it).
	var relay_spot := Vector2i(-1, -1)
	for i in g.mat.size():
		var rc: Vector2i = g.cell_of(i)
		if g.mat[i] != D.Mat.ROAD or g.station_set.has(rc) or g.is_burning(rc) or rc == eng.cell:
			continue
		var only_eng: Dictionary = game.find_supply(rc, null, true)
		if only_eng.is_empty() or only_eng.src != eng:
			continue
		relay_spot = rc
		break
	check("a spot exists where the nearest engine supply is the hooked-up engine", relay_spot.x >= 0)
	if relay_spot.x >= 0:
		game.money = 5000.0
		var eng2: Node3D = _engine_to(relay_spot)
		eng2.tank = 0.0  # empty tank: the engine drives to the source itself
		eng2.order_move(relay_spot)
		var beside := [false]  # array: lambdas capture locals by value
		var couple_at := [Vector2i(-1, -1)]
		check("second engine drives beside the first to couple up", run_until(func():
			if eng2.run == FireEngineScript.Run.LAYING and couple_at[0].x < 0:
				couple_at[0] = eng2.cell
				beside[0] = eng2.cell != eng.cell and absi(eng2.cell.x - eng.cell.x) + absi(eng2.cell.y - eng.cell.y) == 1
			return eng2.run == FireEngineScript.Run.LAYING, 60.0) and beside[0], "coupled at %s, eng at %s" % [couple_at[0], eng.cell])
		check("coupling up doesn't fill the tank at once", eng2.tank < D.ENGINE_TANK * 0.5, "tank %.1f" % eng2.tank)
		check("second engine relays water from the first", run_until(func(): return eng2.wet, 60.0) and eng2.supply == eng,
			"src %s" % eng2.supply)
		check("relay line ends at the source engine", eng2.hose_path[eng2.hose_path.size() - 1] == eng.cell)
		var t_wet: float = eng2.tank
		run_until(func(): return false, 1.0)
		check("... hooked up, the tank climbs back up bit by bit", eng2.tank > t_wet and eng2.tank < D.ENGINE_TANK,
			"%.1f -> %.1f" % [t_wet, eng2.tank])
		check("... and the label shows it filling", "filling tank" in eng2.label.text, eng2.label.text.replace("\n", " / "))
		check("tank full in the end", run_until(func(): return eng2.tank >= D.ENGINE_TANK, 30.0), "tank %.1f" % eng2.tank)
		eng2.order_return()
		run_until(func(): return not game.units.has(eng2), 60.0)
	eng.order_move(Vector2i(24, 7))
	check("engine that drives off loses its hookup", not eng.wet and not eng.is_supply_ready())


func _water_head_on() -> void:
	_scenario("engines meeting head-on")
	# Hitboxes: two engines meeting head-on along a road never share a tile.
	game.money = 5000.0
	var e1: Node3D = _engine_to(Vector2i(3, 8))
	var e2: Node3D = _engine_to(Vector2i(22, 7))
	var settled := func(): return e1.path.is_empty() and e2.path.is_empty() and e1.run == FireEngineScript.Run.NONE and e2.run == FireEngineScript.Run.NONE
	run_until(settled, 60.0)
	e1.order_move(Vector2i(21, 8))
	e2.order_move(Vector2i(4, 7))
	var overlaps := 0
	var t := 0.0
	while t < 60.0 and not (settled.call() and e1.cell == Vector2i(21, 8)):
		var was := [e1.cell, e2.cell]
		game.step(DT)
		t += DT
		if e1.cell == e2.cell or (e1.cell == was[1] and e2.cell == was[0] and e1.cell != e2.cell):
			overlaps += 1  # same tile, or swapped tiles (drove through each other)
	check("units never drive through each other", overlaps == 0, "%d overlapping steps" % overlaps)
	check("head-on engines get past each other", e1.cell == Vector2i(21, 8) and e2.cell == Vector2i(4, 7),
		"e1 %s  e2 %s after %.0fs" % [e1.cell, e2.cell, t])



func _water_rides() -> void:
	_scenario("crews ride out, relocate and go home")
	# Transport goes back to the station once its crew is dismissed.
	game.deploy_hose_crew(Vector2i(11, 5), D.Agent.WATER)
	var dc: Node3D = game.crews[game.crews.size() - 1]
	var dvan: Node3D = dc.riding
	run_until(func(): return dc.riding == null and dc.cell != dvan.cell, 90.0)
	game.dismiss_crew(dc)
	check("transport drives home when its crew is dismissed",
		run_until(func(): return not game.transports.has(dvan), 90.0), "van at %s st %d" % [dvan.cell, dvan.st])
	# Rescue crews ride out too.
	var rcrew: Node3D = _crew_to(Vector2i(11, 5))
	check("rescue crew rides out in a transport and walks on from the kerb",
		rcrew != null and rcrew.riding != null and run_until(func(): return rcrew.riding == null and rcrew.cell == Vector2i(11, 5), 90.0),
		"crew at %s" % [rcrew.cell if rcrew else Vector2i(-1, -1)])
	# Short moves are walked; long ones the crew rides its van.
	var rvan: Node3D = rcrew.van if rcrew else null
	check("rescue crew walks a short move, van stays parked", rcrew != null and rcrew.order_move(Vector2i(11, 6))
		and rcrew.boarding == null and rvan != null and rvan.st == rvan.St.PARKED)
	run_until(func(): return rcrew.cell == Vector2i(11, 6), 10.0)
	var far := Vector2i(44, 47)
	check("rescue crew calls its van for a long move", rcrew.order_move(far) and rcrew.boarding == rvan
		and rvan.st == rvan.St.PICKUP)
	check("crew gets back into the van", run_until(func(): return rcrew.riding == rvan, 30.0),
		"crew at %s, van at %s st %d" % [rcrew.cell, rvan.cell, rvan.st])
	check("van drops the crew near the far spot and they walk on",
		run_until(func(): return rcrew.riding == null and rcrew.cell == far, 120.0),
		"crew at %s, van at %s" % [rcrew.cell, rvan.cell])
	var rdrop := absi(rvan.cell.x - far.x) + absi(rvan.cell.y - far.y)
	check("van parked near the new spot", rdrop <= 4, "%d tiles away" % rdrop)
	# Hose crews too: pack up, ride, set up again far away.
	game.deploy_hose_crew(Vector2i(11, 6), D.Agent.WATER)
	var hcr: Node3D = game.crews[game.crews.size() - 1]
	run_until(func(): return hcr.is_deployed(), 120.0)
	var hfar := Vector2i(42, 46)
	check("hose crew relocating far rides its van", hcr.order_move(hfar)
		and run_until(func(): return hcr.riding != null, 30.0), "st %d" % hcr.st)
	check("hose crew sets up at the far spot", run_until(func(): return hcr.is_deployed() and hcr.cell == hfar, 150.0),
		"at %s st %d" % [hcr.cell, hcr.st])



func _water_vans() -> void:
	_scenario("vans: move, load, send home")
	# Vans: beacons on while parked; the player moves them, loads a crew, sends units home.
	game.deploy_hose_crew(Vector2i(11, 5), D.Agent.WATER)
	var mc: Node3D = game.crews[game.crews.size() - 1]
	var mv: Node3D = mc.riding
	run_until(func(): return mv.st == mv.St.PARKED and mc.cell != mv.cell, 90.0)
	check("parked van keeps its beacons flashing", mv.st == mv.St.PARKED and mv.light_bar.active)
	var far_spot := Vector2i(27, 23)
	var start_cell: Vector2i = mv.cell
	check("player can move a parked van", mv.order_move(far_spot)
		and run_until(func(): return mv.st == mv.St.PARKED and mv.cell != start_cell, 90.0)
		and absi(mv.cell.x - far_spot.x) + absi(mv.cell.y - far_spot.y) <= 4, "van at %s" % [mv.cell])
	check("moved van parks out of traffic with beacons on", not mv.in_traffic() and mv.light_bar.active)
	run_until(func(): return mc.is_deployed(), 30.0)
	check("crew moved onto the van gets in", mc.order_board(mv)
		and run_until(func(): return mc.riding == mv, 90.0) and mv.loaded and mv.st == mv.St.PARKED and not mc.visible,
		"riding %s st %d" % [mc.riding != null, mv.st])
	var spot2 := Vector2i(11, 5)
	check("van carries the loaded crew and drops them at the new spot", mv.order_move(spot2)
		and run_until(func(): return mc.riding == null and mc.visible and mc.is_deployed() and mc.cell == spot2, 120.0),
		"crew at %s st %d" % [mc.cell, mc.st])
	check("R: hose crew packs up, rides home in its van", mc.order_return()
		and run_until(func(): return not game.crews.has(mc) and not game.transports.has(mv), 150.0))
	var reng: Node3D = _engine_to(Vector2i(11, 7))
	run_until(func(): return reng.path.is_empty() and reng.cell == Vector2i(11, 7), 60.0)
	check("R: engine drives back into the station", reng.order_return()
		and run_until(func(): return not game.units.has(reng), 90.0))
	var rc3: Node3D = _crew_to(Vector2i(11, 5))
	run_until(func(): return rc3.riding == null and rc3.path.is_empty(), 90.0)
	var rvan3: Node3D = rc3.van
	check("R: rescue crew goes home (by van) and the van with it", rc3.order_return()
		and run_until(func(): return not game.units.has(rc3) and not game.transports.has(rvan3), 150.0))


# ------------------------------------------------------------------ station

## Facing of a unit on the map (models face -Z).
func _facing(u: Node3D) -> Vector3:
	var f := -u.global_basis.z
	f.y = 0.0
	return f.normalized()


## Clock, sidewalks and people out walking.
## Fire service vehicles swing out round cars at the kerb, bodies ease round corners,
## garage doors roll up for cars, and the station's door signals show green only when open.
func _vehicle_motion_tests() -> void:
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
	eng._ease_model(DT)
	var body_yaw: float = eng.model.global_rotation.y
	var lag := absf(wrapf(eng.rotation.y - body_yaw, -PI, PI))
	check("node turns at once, the body eases round", absf(_facing(eng).dot(Vector3(0, 0, 1))) > 0.99 and lag > 0.9, "lag %.2f" % lag)
	for i in 10:
		eng._ease_model(DT)
	check("body catches up with the heading", absf(eng.model.rotation.y) < 0.01, "%.2f" % eng.model.rotation.y)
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
	_test_walk_lights(g, tr, ped)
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
	game.district = "elm"
	_quiet_start()
	_traffic_flow_tests()
	_parking_tests()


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


## Traffic over a few minutes in Elm Park, Maple Hill and a random city: no kerb spot
## in a garage's way, no car standing crosswise on a road for long, no two cars inside
## each other on the road.
func _traffic_flow_tests() -> void:
	for r in [["elm", 1], ["maple", 0], ["random", 11]]:
		game.district = r[0]
		game.city_seed = r[1]
		game.time_of_day = 0
		_quiet_start()
		var g: FireGrid = game.grid
		var tr = game.traffic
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
	game.district = "elm"
	game.city_seed = 1


## Parking lots at the shops (R6): every town has a few, each beside a shop and opening
## onto a lane that runs with the lot on its right; a car drives in, parks inside its spot
## facing into it, backs out and drives off, never through another car; a fire engine
## can park in a free spot.
func _parking_tests() -> void:
	for r in [["elm", 1], ["maple", 0], ["random", 11]]:
		game.district = r[0]
		game.city_seed = r[1]
		game.time_of_day = 0
		_quiet_start()
		var g: FireGrid = game.grid
		var need := 3 if r[0] == "elm" else 2
		check("%s: parking lots at the shops (%d)" % [r[0], g.park_lots.size()], g.park_lots.size() >= need)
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
	game.district = "elm"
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
	check("... the car fits in the spot (%.1f x %.1f m)" % [aabb.size.x, aabb.size.z],
		aabb.size.x < game.TILE * 0.95 and aabb.size.z < game.TILE * 1.05)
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


func _accident_tests() -> void:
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
	check("an engine can't park on the wreck", not game.station_mgr.bay_vehicle(0).order_move(w.tiles[0]))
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
	check("crew cuts them free before lifting them out", run_until(func():
		if crew.cutting != null:
			cut_time[0] += DT
		return first.st != first.St.ALIVE, 150.0) and first.st == first.St.CARRIED and cut_time[0] >= D.EXTRICATE_TIME - 0.6,
		"cut for %.1fs, st %d" % [cut_time[0], first.st])
	check("the stretcher shows them", first.body.visible)
	run_until(func(): return crew.carrying == null, 60.0)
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


## True if no script or shader of the game mentions the old Vefects asset pack.
func _no_vefects() -> bool:
	for dir in ["res://scripts", "res://shaders"]:
		for f in _files_in(dir):
			if FileAccess.get_file_as_string(f).contains("Vefects"):
				print("  Vefects mentioned in ", f)
				return false
	return not FileAccess.get_file_as_string("res://project.godot").contains("Vefects")


func _files_in(dir: String) -> Array[String]:
	var out: Array[String] = []
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd") or f.ends_with(".gdshader") or f.ends_with(".gdshaderinc"):
			out.append(dir + "/" + f)
	for d in DirAccess.get_directories_at(dir):
		out.append_array(_files_in(dir + "/" + d))
	return out


func _quiet_start(seed_value := 5) -> void:
	game.start_mission(1, seed_value)
	game.schedule = [{"t": 99999.0, "kind": "flareup"}]  # keeps the mission running with no fire
	for i in game.grid.intensity.size():
		game.grid.intensity[i] = 0.0


## One finger down and up at screen point p (a tap), or dragged by `drag` pixels first.
func _touch(p: Vector2, drag := Vector2.ZERO) -> void:
	var down := InputEventScreenTouch.new()
	down.index = 0
	down.position = p
	down.pressed = true
	game._unhandled_input(down)
	var at := p
	if drag != Vector2.ZERO:
		for k in 6:
			var mv := InputEventScreenDrag.new()
			mv.index = 0
			mv.relative = drag / 6.0
			at += drag / 6.0
			mv.position = at
			game._unhandled_input(mv)
	var up := InputEventScreenTouch.new()
	up.index = 0
	up.position = at
	up.pressed = false
	game._unhandled_input(up)


func _screen_of(p: Vector3) -> Vector2:
	return game.camera.unproject_position(p)


## Tablets: every action works by touch (taps, drags, on-screen buttons), no keys or right-click.
## Pictures for players who can't read: every choice has an icon.
func _icon_tests(eng: Node3D) -> void:
	var Icons = load("res://scripts/ui/icons.gd")
	var missing: Array[String] = []
	for n in Icons.AGENTS + Icons.ROLES + Icons.VEHICLES + Icons.VEHICLE_STATES + Icons.STATUS + Icons.FIRES:
		var t: Texture2D = Icons.tex(n, 32)
		if t == null or t.get_width() != 32:
			missing.append(n)
	check("every agent, role, vehicle and fire icon draws", missing.is_empty(), str(missing))
	var hud = game.hud
	var all_icons := true
	for b: Button in hud.agent_buttons + hud.role_buttons:
		all_icons = all_icons and b.icon != null
	check("agent and role buttons carry a picture", all_icons)
	hud._bay_sig = ""
	hud.refresh()
	var cards := 0
	var iconed := 0
	for b in hud.bar_buttons():
		if b is Button and not b.is_queued_for_deletion():
			cards += 1
			var pictured: bool = b.icon != null
			for ch in b.get_children():
				pictured = pictured or (ch is TextureRect and ch.texture != null)
			iconed += 1 if pictured else 0
	check("every bay card carries a vehicle picture", cards >= 2 and iconed == cards, "%d of %d" % [iconed, cards])
	check("engine shows its agent above it", eng.world_icon != null and eng.world_icon.visible
		and eng.world_icon_name == Icons.agent(eng.agent), eng.world_icon_name)
	var before: Texture2D = eng.world_icon.texture
	eng.set_agent((eng.agent + 1) % 3)
	check("switching the agent changes the engine's picture", eng.world_icon.texture != before
		and eng.world_icon_name == Icons.agent(eng.agent))
	eng.set_agent(D.Agent.WATER)


func _touch_tests() -> void:
	game.station_mgr.reset_station()
	_quiet_start()
	game.money = 9000.0
	var g: FireGrid = game.grid
	var hud = game.hud
	var eng: Node3D = game.station_mgr.bay_vehicle(0)
	var car: Node3D = game.station_mgr.bay_vehicle(1)
	game.focus_camera(eng.position)
	game._set_selected(null)
	_touch(_screen_of(eng.position))
	check("tap on an engine selects it", game.selected == eng, "selected %s" % game.selected)
	hud.refresh()
	check("action panel shows for the selection", hud.action_panel.visible)
	_icon_tests(eng)
	var dest := Vector2i(30, 21)  # a street near the station (as in the station tests)
	game.focus_camera(game.cell_to_world(dest))
	var before_cam: Vector3 = game.cam_target
	_touch(_screen_of(game.cell_to_world(dest)), Vector2(60, 30))
	check("a drag pans the view and gives no order", game.cam_target.distance_to(before_cam) > 0.5
		and eng.at_home and game.selected == eng, "cam moved %.2f" % game.cam_target.distance_to(before_cam))
	_touch(_screen_of(game.cell_to_world(dest)))
	check("with a unit selected, a tap on a tile sends it there", run_until(func(): return not eng.at_home, 15.0),
		"dest %s at_home %s" % [dest, eng.at_home])
	# Mouse: a left-click orders the selected unit too (same as a tap).
	var car2: Node3D = game.station_mgr.bay_vehicle(1)
	game._set_selected(car2)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = _screen_of(game.cell_to_world(dest + Vector2i(0, 2)))
	game._unhandled_input(click)
	check("a left-click on a tile sends the selected vehicle", run_until(func(): return not car2.at_home, 15.0))
	game._set_selected(eng)
	# Action bar: agents, pause, slow-mo, back to the station.
	hud.refresh()
	hud.agent_buttons[D.Agent.FOAM].pressed.emit()
	check("action bar Foam button switches the engine's agent", eng.agent == D.Agent.FOAM)
	hud.agent_buttons[D.Agent.CO2].pressed.emit()
	check("action bar CO2 button", eng.agent == D.Agent.CO2)
	hud.pause_button.pressed.emit()
	check("Pause button pauses", game.paused)
	hud.pause_button.pressed.emit()
	check("Pause button resumes", not game.paused)
	hud.slow_button.pressed.emit()
	check("Slow-mo button", game.manual_slow)
	hud.slow_button.pressed.emit()
	game._set_selected(eng)
	var zoom_before: float = game.cam_zoom
	game.view.zoom_by(1.5)
	check("pinch zooms in", game.cam_zoom < zoom_before)
	# Carrier: crew type by button.
	game._set_selected(car)
	hud.refresh()
	check("carrier: crew type buttons show", hud.role_buttons[0].get_parent().visible)
	check("info box is short by default (I for details)", hud._info_text().count("\n") <= 3 and not hud.info_expanded)
	hud.role_buttons[1].pressed.emit()
	check("Attack button switches the carrier crew to a hand line", game.station_mgr.carrier_role(car) == "attack")
	hud.refresh()
	hud.agent_buttons[D.Agent.FOAM].pressed.emit()
	check("carrier attack crew takes the agent from the buttons", car.dropped.agent == D.Agent.FOAM)
	hud.role_buttons[0].pressed.emit()
	check("Rescue button switches back", game.station_mgr.carrier_role(car) == "rescue")
	# Tap the selected unit again: let go.
	game.focus_camera(car.position)
	_touch(_screen_of(car.position))
	check("tap on the selected unit lets it go", game.selected == null, "selected %s" % game.selected)
	# Buying needs a second tap.
	hud._bay_sig = ""
	hud.refresh()
	var build_btn: Button = null
	for b in hud.bar_buttons():
		if b is Button and (b as Button).text.begins_with("Build bay"):
			build_btn = b
	check("bay bar offers a new bay", build_btn != null)
	if build_btn:
		build_btn.pressed.emit()
		check("first tap on Build only asks to confirm", not game.station_mgr.bay_building(2))
		hud.refresh()
		var again: Button = null
		for b in hud.bar_buttons():
			if b is Button and (b as Button).text.begins_with("Tap again"):
				again = b
		check("button now says tap again to confirm", again != null)
		if again:
			again.pressed.emit()
		check("second tap builds the bay", game.station_mgr.bay_building(2))
	# Touch-sized buttons everywhere.
	var small: Array[String] = []
	for b in hud.find_children("*", "Button", true, false):
		if (b as Button).custom_minimum_size.y < 48.0:
			small.append((b as Button).text.replace("\n", " "))
	check("every HUD button is at least 48 px tall", small.is_empty(), ", ".join(small))
	_mobile_bar_tests()
	_fail_card_tests()


## PLAN item 6: mission failed card (fail A): limits as picture tiles, big Again / Menu.
func _fail_card_tests() -> void:
	var hud = game.hud
	var cfg: Dictionary = D.DIFFICULTY[game.difficulty]
	game.victims_lost = int(cfg.max_victims_lost)
	game.buildings_lost = 0
	game._check_end()
	check("failed: the fail card shows, not the old end panel", hud.fail_panel.visible and not hud.end_panel.visible)
	var tiles: Array = hud.fail_tiles.get_children()
	check("fail card: two limit tiles, people full, buildings not", tiles.size() == 2
		and tiles[0].get_meta("full") and not tiles[1].get_meta("full"))
	var pics := 0
	for t in tiles:
		pics += t.find_children("*", "TextureRect", true, false).size()
	check("fail card: one picture per allowed loss", pics == int(cfg.max_victims_lost) + int(cfg.max_buildings_lost), "%d" % pics)
	check("fail card: saved, fires out and score with icons", hud.fail_stats.get_child_count() == 3)
	check("fail card: Again and Menu are big picture buttons", hud.fail_again.icon != null and hud.fail_menu.icon != null
		and hud.fail_again.custom_minimum_size.y >= hud.TOUCH_MIN and hud.fail_menu.custom_minimum_size.y >= hud.TOUCH_MIN)
	hud.fail_again.pressed.emit()
	check("Again starts a new mission and hides the card", not hud.fail_panel.visible and game.state == game.State.PLAYING
		and game.victims_lost == 0)
	game.victims_lost = int(cfg.max_victims_lost)
	game._check_end()
	hud.fail_menu.pressed.emit()
	check("Menu goes to the main menu", not hud.fail_panel.visible and hud.menu_panel.visible)


## PLAN item 7: on phones/tablets the job bar's buttons sit in the middle, inside the safe area.
func _mobile_bar_tests() -> void:
	var hud = game.hud
	var bar = hud.job_bar
	var JB = bar.get_script()
	hud.refresh()
	_settle_bar(bar)
	var vp: Vector2 = bar.get_viewport_rect().size
	var desk: Rect2 = bar.content_rect()
	check("desktop: bar contents run the full width", desk.position.x <= 20.0 and desk.end.x >= vp.x - 20.0,
		"%s of %s" % [desk, vp])
	# A phone with a camera hole on the left (60 px) and a home strip at the bottom (30 px).
	var safe := Rect2(60, 0, vp.x - 60 - 10, vp.y - 30)
	JB.force_mobile = true
	JB.fake_safe_area = safe
	bar.apply_layout()
	hud.refresh()
	_settle_bar(bar)
	var r: Rect2 = bar.content_rect()
	var mid: float = r.get_center().x - vp.x / 2.0
	check("mobile: bar contents are centred", absf(mid) < 2.0, "off by %.1f, %s" % [mid, r])
	check("mobile: bar contents keep clear of the sides and inside the safe area",
		r.position.x >= safe.position.x + JB.MOBILE_SIDE - 1.0 and r.end.x <= safe.end.x - JB.MOBILE_SIDE + 1.0
		and r.end.y <= safe.end.y + 0.5, "%s safe %s" % [r, safe])
	var outside: Array[String] = []
	for b in bar.buttons():
		var br: Rect2 = b.get_global_rect()
		var view: Rect2 = bar._scroll.get_global_rect()
		if bar._scroll.is_ancestor_of(b):  # cards scrolled out of view are clipped
			br = br.intersection(view)
		if b.is_visible_in_tree() and br.has_area() and not safe.encloses(br):
			outside.append("%s" % br)
	check("mobile: every bar button is inside the safe area", outside.is_empty(), ", ".join(outside))
	var lift: float = hud.BAR_H + 14 + 30
	check("mobile: log and action panels move up with the bar",
		absf(hud.log_panel.offset_bottom + lift) < 0.5 and absf(hud.action_panel.offset_bottom + lift) < 0.5,
		"%.1f / %.1f, want %.1f" % [hud.log_panel.offset_bottom, hud.action_panel.offset_bottom, -lift])
	JB.force_mobile = false
	JB.fake_safe_area = Rect2()
	bar.apply_layout()
	hud.refresh()
	_settle_bar(bar)
	var back: Rect2 = bar.content_rect()
	check("desktop: panels back on the bar", absf(hud.log_panel.offset_bottom + hud.BAR_H + 14) < 0.5,
		"%.1f" % hud.log_panel.offset_bottom)
	check("desktop layout comes back", absf(back.position.x - desk.position.x) < 1.0
		and absf(back.size.x - desk.size.x) < 1.0, "%s vs %s" % [back, desk])


## Containers lay out on the next frame; tests run inside one, so do it now: the bar grows
## upward to its new height (as GROW_DIRECTION_BEGIN would), then every container sorts.
func _settle_bar(bar: Control) -> void:
	bar.offset_top = -bar.get_combined_minimum_size().y
	bar.offset_bottom = 0
	bar.propagate_notification(Container.NOTIFICATION_SORT_CHILDREN)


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

	# Out of the bay: the door rolls up first, then the engine drives out.
	var dest := Vector2i(30, 21)
	check("engine accepts a job from its bay", eng.order_move(dest) and not eng.at_home)
	var waited := [false]
	run_until(func():
		waited[0] = waited[0] or (eng.cell == g.station_bays[0] and game.station.door_amount(0) < 1.0)
		return eng.cell != g.station_bays[0], 10.0)
	check("engine waits for the roller door before leaving", waited[0] and game.station.door_amount(0) >= 1.0)
	check("engine reaches the job", run_until(func(): return eng.cell == dest and eng.path.is_empty(), 60.0), "at %s" % eng.cell)
	check("door rolls down again behind it", run_until(func(): return game.station.door_amount(0) == 0.0, 10.0))

	# Home: to the apron of its own bay, swing round, back in, face out.
	var reversed := [false]
	check("R: engine heads back to its bay", eng.order_return())
	var home := run_until(func():
		if eng.backing == 2 and not eng.path.is_empty():
			var mv: Vector3 = game.cell_to_world(eng.path[0]) - eng.position
			reversed[0] = reversed[0] or (mv.length() > 0.1 and _facing(eng).dot(mv.normalized()) < -0.9)
		return eng.at_home, 90.0)
	check("engine backs into its own bay (nose out) and stays", home and reversed[0] and eng.cell == g.station_bays[0]
		and game.units.has(eng) and _facing(eng).dot(Vector3(1, 0, 0)) > 0.99, "at %s" % eng.cell)
	check("door rolls down once it is parked", run_until(func(): return game.station.door_amount(0) == 0.0, 10.0))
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
	check("bay 3 done after the build time", run_until(func(): return game.station_mgr.bays_built() == 3, D.BAY_BUILD_TIME)
		and not g.closed_set.has(g.station_bays[2]) and game.station.bays[2].site == null and game.station.bays[2].door != null)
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


## Synthesised sound: every sound renders, nothing plays with fx off, loops follow state.
func _audio_tests() -> void:
	var Synth = load("res://scripts/audio/synth.gd")
	var bad: Array[String] = []
	for n in Synth.NAMES:
		var w: AudioStreamWAV = Synth.make(n)
		if w == null or w.data.size() < 200:
			bad.append(n)
	check("every synthesised sound renders", bad.is_empty(), str(bad))
	check("loops loop", Synth.make("siren").loop_mode == AudioStreamWAV.LOOP_FORWARD and Synth.make("crash").loop_mode == AudioStreamWAV.LOOP_DISABLED)
	var au = game.audio
	check("with fx off no players are made", au.pool.is_empty() and au.get_child_count() == 0 and not au.enabled)
	var eng: Node3D = game.station_mgr.bay_vehicle(0)
	var was: bool = eng.light_bar.active
	eng.path = [eng.cell + Vector2i(1, 0)] as Array[Vector2i]
	eng.light_bar.active = true
	au.update(0.0)
	check("siren sounds while the beacons are on and it moves", "siren" in au.active_loops() and "diesel" in au.active_loops())
	eng.light_bar.active = false
	au.update(0.0)
	check("siren stops with the beacons", not ("siren" in au.active_loops()))
	eng.path.clear()
	eng.light_bar.active = was
	au.update(0.0)
	check("engine quiet in its bay", not ("diesel" in au.active_loops()))
	var n_before: int = au.played.size()
	game.on_victim_saved(game.spawn_victim(0, game.grid.station_bays[0] + Vector2i(3, 0)), false)
	check("a saved victim plays the chime", au.played.size() > n_before and au.played[au.played.size() - 1] == "saved")
	var m0: bool = au.muted
	game.toggle_mute()
	game.hud.refresh()
	check("M mutes, and the Sound button says so", au.muted != m0 and game.hud.mute_button.text.begins_with("Muted" if au.muted else "Sound"))
	game.toggle_mute()


## Light bars sit on the lamps baked into the kit models, and both lamps flash.
func _beacon_tests() -> void:
	var Beacons = load("res://scripts/fx/beacons.gd")
	for name in ["engine", "crew_van", "ambulance", "tow_truck"]:
		var model := UnitKitScript.make(name, StandardMaterial3D.new())
		var bar: Node3D = Beacons.new()
		bar.setup(model, name)
		var worst := 0.0
		for k in 2:
			var box: Array = Beacons.LAMPS[name]
			var kit := _lamp_aabb(model.mesh, box[k * 2], box[k * 2 + 1])
			var d: float = (bar.beacons[k] as MeshInstance3D).position.distance_to(kit.get_center()) if kit.size != Vector3.ZERO else 9.0
			worst = maxf(worst, d)
		check("%s: both beacons within 2 cm of the kit's lamps" % name, worst <= 0.02, "%.3f m" % worst)
		var seen := [false, false]
		for i in 16:
			var lit: Array = bar.lit_at(i * Beacons.CYCLE / 16.0)
			seen[0] = seen[0] or lit[0]
			seen[1] = seen[1] or lit[1]
		check("%s: both lamps light up within one cycle" % name, seen[0] and seen[1])
		model.free()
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
	check("hose crew lays the supply line from the hydrant", run_until(func(): return eng.run == FireEngineScript.Run.CREW_LAYING, 5.0)
		or eng.wet)
	check("hooked up: water flows", run_until(func(): return eng.wet, 60.0))
	game.station_mgr.select_bay(0)
	var a: Node3D = eng.attack
	check("attack crew can be moved within hose reach of the engine", a.order_move(spot + Vector2i(0, -1)) or a.cell == spot + Vector2i(0, -1))
	check("... but not out of it", not a.order_move(Vector2i(40, 40)))
	check("deck gun and hand line put the fire out", run_until(func():
		return g.building_tiles[g.bld[g.idx(fire_c)]].all(func(bt): return not g.is_burning(bt)), 90.0))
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
	var dest := Vector2i(30, 21)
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
	check("R: crew gets in, carrier backs into its bay", car.order_return()
		and run_until(func(): return car.at_home and car.loaded, 150.0))


# ------------------------------------------------------------------ districts

## Generated cities: same street grid and size as Elm Park, a working station and
## hospital, hydrants on kerbs only, every building next to something you can walk on.
func _district_tests() -> void:
	var elm := FireGrid.new()
	elm.setup(1, 1.0)
	check("same seed, same city", Districts.layout("random", 42) == Districts.layout("random", 42))
	check("other seed, other city", Districts.layout("random", 42) != Districts.layout("random", 43))
	check("Maple Hill is not Elm Park", Districts.layout("maple") != FireGrid.MAP)
	var bad: Array[String] = []
	for sd in [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 1234, 99999]:
		var g := FireGrid.new()
		g.map = Districts.layout("random", sd)
		g.setup(1, 1.0)
		if g.w != elm.w or g.h != elm.h:
			bad.append("%d size" % sd)
		if g.station_bays.size() != elm.station_bays.size() or g.hospital_bays.size() != elm.hospital_bays.size():
			bad.append("%d bays" % sd)
		for i in g.lane_x.size():  # same roads (a one-way may be dropped near the station)
			if (g.lane_x[i] != 0) != (elm.lane_x[i] != 0) or (g.lane_y[i] != 0) != (elm.lane_y[i] != 0):
				bad.append("%d lanes" % sd)
				break
		var hyd := 0
		for c in g.water_at:
			if g.water_at[c] != D.Src.HYDRANT:
				continue
			hyd += 1
			if g.is_junction(c):
				bad.append("%d hydrant in a junction %s" % [sd, c])
		if g.one_ways.size() != elm.one_ways.size():
			bad.append("%d one-ways %d" % [sd, g.one_ways.size()])
		for c in g.one_way:
			for t in g.station_tiles + g.hospital_tiles:
				if maxi(absi(t.x - c.x), absi(t.y - c.y)) <= 2:
					bad.append("%d one-way beside a lot %s" % [sd, c])
		if hyd < 20:
			bad.append("%d only %d hydrants" % [sd, hyd])
		if g.building_names.size() < elm.building_names.size() - 12:
			bad.append("%d only %d buildings" % [sd, g.building_names.size()])
		for b in g.building_names.size():
			var open := false
			for c: Vector2i in g.building_tiles[b]:
				for d in FireGrid.DIRS:
					var n: Vector2i = c + d
					if g.in_bounds(n) and g.mat[g.idx(n)] != D.Mat.BUILDING and not g.lake_set.has(n) and not g.lot_set.has(n):
						open = true
			if not open:
				bad.append("%d building %s walled in" % [sd, g.building_names[b]])
	check("random cities are playable (12 seeds)", bad.is_empty(), ", ".join(bad.slice(0, 5)))


# ------------------------------------------------------------------ saves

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
	# The Saves card: one card per slot, Play on used ones, New on the empty one.
	game.hud._open_saves()
	var cards: Array = game.hud.saves_row.get_children().filter(func(c): return not c.is_queued_for_deletion())
	var texts: Array[String] = []
	for b in game.hud.saves_panel.find_children("*", "Button", true, false):
		if not b.is_queued_for_deletion():
			texts.append((b as Button).text.strip_edges())
	check("Saves card: three slots, two to play, one new", cards.size() == 3 and texts.count("Play") == 2 and texts.count("New") == 1, ", ".join(texts))
	# New card: a new career. Nothing is saved while choosing; Start goes into a free
	# slot, and replaces a used one only on a second tap.
	game.hud._close_cards()
	# Slot 2 has reached Maple Hill's mark: the town is open on the New card.
	var s2cfg := ConfigFile.new()
	s2cfg.load(sv.slot_path(2))
	s2cfg.set_value("career", "lifetime", 30)
	s2cfg.save(sv.slot_path(2))
	var slot1_before := FileAccess.get_file_as_string(sv.slot_path(1))
	game.hud._open_setup()
	var db: Dictionary = game.hud.district_buttons
	check("New card: a picture button per district", db.size() == 3 and (db["elm"] as Button).find_children("*", "TextureRect", true, false).size() > 0
		and (db["elm"] as Button).custom_minimum_size.y >= 48)
	check("New card picks the free slot", game.hud.new_slot == 3)
	(db["maple"] as Button).pressed.emit()
	game.set_time_of_day(2, false)
	check("choosing saves nothing", game.district == "maple" and game.load_district() == "elm"
		and FileAccess.get_file_as_string(sv.slot_path(1)) == slot1_before and not sv.slot_used(3))
	game.hud._close_cards()
	check("closing the New card forgets the picks", game.district == "elm" and game.time_of_day == 2)
	game.hud._open_setup()
	(game.hud.district_buttons["maple"] as Button).pressed.emit()
	game.hud._press_start()
	check("Start: a new career in the free slot, in that district", sv.active == 3 and sv.slot_used(3)
		and game.load_district() == "maple" and game.grid.map == Districts.layout("maple") and game.bank == D.START_BANK)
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
	check("All keys shows the key list", hp.keys_view.visible and not hp.stage_box.visible)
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
	game.hud._open_setup(1)
	game.hud._press_start()
	check("Start on a used slot asks first", game.hud.setup_start_title.text == "Replace?"
		and not game.in_mission() and FileAccess.get_file_as_string(sv.slot_path(1)) == slot1_before)
	game.hud._close_cards()
	game.use_slot(2)
	check("another slot has its own district", game.district == "elm")
	game.use_slot(1)
	game.delete_slot(2)
	check("deleting a slot empties it", not sv.slot_used(2) and sv.slot_used(1))
	game.delete_slot(1)
	check("deleting the active slot starts it over", not sv.slot_used(1) and game.bank == D.START_BANK)
	# Settings: shared by every slot, applied at once, kept for next time.
	var st = game.settings
	game.hud._close_cards()
	game.hud._open_settings()
	check("Settings card opens with three volume sliders", game.hud.settings_panel.visible and game.hud.settings_sliders.size() == 3)
	(game.hud.settings_sliders["vol_fx"] as HSlider).value = 0.5
	check("a volume slider sets its bus", absf(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Master")) - linear_to_db(float(st.get_value("vol_all")))) < 0.01
		and absf(float(st.get_value("vol_fx")) - 0.5) < 0.01 and absf(float(sv.get_global("settings", "vol_fx", 1.0)) - 0.5) < 0.01)
	st.set_value("quality", 1)
	check("Low quality: no shadows, no anti-aliasing", not game.daylight.sun.shadow_enabled and game.get_viewport().msaa_3d == Viewport.MSAA_DISABLED)
	st.set_value("quality", 0)
	check("Ultra low quality: no shadows, simple fires", not game.daylight.sun.shadow_enabled and game.simple_fire)
	check("Look row: four choices, each with an icon", st.QUALITY.size() == 4 and load("res://scripts/ui/icons.gd").tex("quality_0", 34) != null)
	st.set_value("quality", 3)
	check("High quality: shadows, 4x anti-aliasing", game.daylight.sun.shadow_enabled and game.get_viewport().msaa_3d == Viewport.MSAA_4X)
	st.set_value("ui_size", 2)
	check("Big UI scales the controls", is_equal_approx(game.get_window().content_scale_factor, 1.1))
	game.use_slot(2)
	st.setup(game)
	check("settings are the same in every slot and come back", int(st.get_value("quality")) == 3 and int(st.get_value("ui_size")) == 2)
	var sw: Dictionary = game.hud.settings_switches
	check("Helpers: a switch per helper, big enough to tap", sw.size() >= 3 and (sw["labels"] as Button).custom_minimum_size.y >= 48)
	(sw["labels"] as Button).button_pressed = false
	game.start_mission(0, 3)
	check("names on the map can be switched off", not bool(st.get_value("labels")) and (game.camera.cull_mask & D.LABEL_LAYER) == 0)
	st.set_value("labels", true)
	check("and on again", (game.camera.cull_mask & D.LABEL_LAYER) != 0)
	game.grid.ignite(game.grid.building_tiles[0][0], D.Fire.NORMAL, 0.9)
	game.camera.global_position += Vector3(500, 0, 500)
	game.hud.fire_indicators._process(0.1)
	var arrows_on: int = game.hud.fire_indicators.sites.size()
	st.set_value("arrows", false)
	game.hud.fire_indicators._process(0.1)
	check("arrows to fires can be switched off", arrows_on > 0 and game.hud.fire_indicators.sites.is_empty(), "on: %d" % arrows_on)
	game.set_menu_state()
	game.use_slot(1)
	for k in st.DEFAULTS:
		sv.set_global("settings", k, st.DEFAULTS[k])
	st.setup(game)
	game.hud._close_cards()
	for f in DirAccess.get_files_at(tdir):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tdir.path_join(f)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tdir))
	sv.dir = sv.DEFAULT_DIR
	sv.active = 1
	game.district = "elm"
	sv.set_global("settings", "quality", 0)
	check("test runs never write the player's settings", not FileAccess.file_exists(sv.global_path())
		or int(sv.get_global("settings", "quality", -1)) != 0)
	game.station_mgr.reset_station()


# ------------------------------------------------------------------ career

## Tests don't depend on the player's stars: every big bar unlock is open.
func _open_all_marks() -> void:
	game.career.lifetime = 999
	game.career.spent = 0
	game.career.kept.clear()
	game.career.debug_used = false
	game.career.nodes = ["electric", "car_fire", "fuel_leak"]  # every incident on for the old tests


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
	var all4: Array = CareerS.shift_goals(true, 0, 0, D.STAR_PAR_TIME - 1.0)
	check("a perfect quick win earns all four stars", all4 == ["heart", "house", "clock", "shift"], str(all4))
	var slow: Array = CareerS.shift_goals(true, 1, 0, D.STAR_PAR_TIME + 1.0)
	check("a slow win with a victim lost: house + shift", slow == ["house", "shift"], str(slow))
	var lost: Array = CareerS.shift_goals(false, 0, 3, 10.0)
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
		and game.hud.fail_star_row.get_child_count() == D.STAR_GOALS.size(), str(game.last_stars))
	# Debug modal (F12).
	check("F12 is bound to the debug modal", InputMap.has_action("debug"))
	check("debug works in a debug build (editor)", game.debug_available())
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
	m._act(c.debug_empty_wallet)
	check("wallet to 0 keeps the lifetime stars", c.wallet() == 0 and c.lifetime == before + 5)
	m.set_field.value = 3
	m._act(func(): c.debug_set(int(m.set_field.value)))
	check("set total", c.lifetime == 3 and c.wallet() == 0)
	var t0: float = game.mission_time
	m._act(m._skip_block)
	check("+5 min jumps to the next block", game.mission_time >= t0 and fmod(game.mission_time, D.ENDLESS_STAR_BLOCK) == 0.0)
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
	# Shift done card: goal tiles, stars, big bar.
	var sd = game.hud.end_panel
	sd.finish()
	var tl: Array = sd.tiles.get_children()
	var met: Array = tl.filter(func(t): return bool(t.get_meta("met", false)))
	check("shift done card: four goal tiles, one gold per star earned", sd.visible and tl.size() == 4
		and met.size() == game.last_stars.size(), "%d tiles, %d met" % [tl.size(), met.size()])
	var clock_tile: Array = tl.filter(func(t): return t.get_meta("goal", "") == "clock")
	check("the Fast tile shows time taken against the target", clock_tile.size() == 1
		and str(clock_tile[0].get_meta("time", "")).ends_with(" / 6:00"), str(clock_tile[0].get_meta("time", "")) if clock_tile.size() == 1 else "")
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
	game.mission_time = D.ENDLESS_STAR_BLOCK * 2 + 60.0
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
	check("numbers get thousands points", D.num(26804) == "26.804" and D.num(999) == "999" and D.num(1234567) == "1.234.567"
		and D.num(-4200) == "-4.200")
	game.endless = false
	game.hud._refresh_debug_bits()
	check("the DEBUG tag shows on a debug slot", game.hud.debug_tag.visible)
	# Big bar unlocks: bays 3-5 and the towns need their mark.
	game.start_mission(1, 4246)
	game.set_menu_state()
	game.station_mgr.reset_station()
	c.lifetime = 4
	c.kept.clear()
	check("bay 3 is locked below 5 stars", game.station_mgr.bay_lock(2) == 5 and game.station_mgr.next_bay_cost() == -1 and not game.station_mgr.build_bay())
	game.hud.station_panel.visible = true
	game.hud._station_sig = ""
	game.hud._refresh_station_panel()
	var locked_btn: Array = game.hud.station_box.get_children().filter(func(n): return n is Button and n.has_meta("lock"))
	check("the station shows bay 3 locked with its stars", locked_btn.size() == 1 and int(locked_btn[0].get_meta("lock")) == 5)
	game.hud.station_panel.visible = false
	c.lifetime = 5
	check("5 stars open bay 3 for money", game.station_mgr.bay_lock(2) == 0 and game.station_mgr.next_bay_cost() == int(D.BAY_COSTS[2]))
	check("bay 4 still needs 22", game.station_mgr.bay_lock(3) == 22)
	check("Maple Hill locked until 28 stars", game.station_mgr.district_lock("maple") == 28 and game.station_mgr.district_lock("elm") == 0)
	var other := ConfigFile.new()
	other.set_value("career", "lifetime", 30)
	other.save(sv.slot_path(2))
	check("a town opens for every slot once one slot reached it", game.station_mgr.district_lock("maple") == 0
		and game.station_mgr.district_lock("random") == 55)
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
	check("a node not in the game yet can't be bought", c.unlock_block("cat") == "soon" and not c.unlock("cat"))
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
	c.lifetime = 10
	page._sig = ""
	page.refresh()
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
		d1.queue_free()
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
	# Incidents tree (P7): electrical + CO2, car fire and fuel leak only once bought.
	check("incidents off without their nodes", not game.incident_on("electric") and not game.incident_on("car_fire")
		and not game.incident_on("fuel_leak"))
	var acc_before: int = game.accidents.size()
	game.incident_dir.dispatch({"kind": "accident", "trapped": 0, "fire": false})
	check("no car crash while Car crash is locked", game.accidents.size() == acc_before)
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


# ------------------------------------------------------------------ balance

func _balance_tests() -> void:
	for diff in [0, 1, 2]:
		var wins := 0
		var runs := 5
		var notes: Array[String] = []
		for seed_value in range(runs):
			game.start_mission(diff, 1000 + seed_value)
			var t := 0.0
			var next_think := 0.0
			while game.is_playing() and t < 1500.0:
				if t >= next_think:
					next_think = t + 1.0
					_bot_step()
				game.step(DT)
				t += DT
			if game.won:
				wins += 1
			notes.append("%s %.0fs v-%d b-%d c%d" % ["W" if game.won else "L", game.mission_time, game.victims_lost, game.buildings_lost, game.accidents_cleared])
		var name: String = D.DIFFICULTY[diff].name
		var txt := "%d/%d  [%s]" % [wins, runs, ", ".join(notes)]
		if diff == 0:
			check("bot wins every Easy run", wins == runs, txt)
		elif diff == 1:
			check("bot wins most Normal runs", wins >= runs - 1, txt)
		else:
			print("INFO Hard: " + txt)
	# Other districts: the bot wins Easy in Maple Hill and in random cities too.
	var dnotes: Array[String] = []
	var dwins := 0
	var runs_d := [["maple", 0], ["random", 11], ["random", 22], ["random", 33]]
	for r in runs_d:
		game.district = r[0]
		game.city_seed = r[1]
		game.start_mission(0, 2000 + int(r[1]))
		var t := 0.0
		var next_think := 0.0
		while game.is_playing() and t < 1500.0:
			if t >= next_think:
				next_think = t + 1.0
				_bot_step()
			game.step(DT)
			t += DT
		if game.won:
			dwins += 1
		dnotes.append("%s/%d %s v-%d b-%d" % [r[0], r[1], "W" if game.won else "L", game.victims_lost, game.buildings_lost])
	game.district = "elm"
	check("bot wins Easy in other districts", dwins == runs_d.size(), ", ".join(dnotes))


func _bot_step() -> void:
	Autopilot.think(game)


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


## Road looks (road_style.gd): Elm Park mixes downtown, suburb and an old-town quarter;
## the old town keeps clear of the station and hospital and runs along whole streets;
## lane arrows point into a junction and never lie on cobbles.
## One-way streets (R7): both lanes run the marked way; cars and fire service vehicles
## without beacons go round the block, with beacons they may take the short way in.
func _test_one_way(g, open_tile: Callable) -> void:
	check("Elm Park has three one-way streets", g.one_ways.size() == 3, "%d" % g.one_ways.size())
	var same := true
	for ow in g.one_ways:
		for t: Vector2i in ow.tiles:
			if g.lane_dir(t) != ow.dir or g.is_junction(t):
				same = false
	check("a one-way street's lane runs its way", same)
	check("the one-way street down column 40 is one lane wide and runs south", g.one_way.get(Vector2i(40, 4)) == Vector2i(0, 1)
		and not g.is_street(Vector2i(41, 4)) and not g.is_street(Vector2i(39, 4)))
	check("its ends are junctions with the roads it meets", g.is_junction(Vector2i(40, 1)) and g.is_junction(Vector2i(40, 7))
		and g.lane_v(Vector2i(40, 0)) == 1 and g.lane_v(Vector2i(41, 1)) == 0)
	var from := Vector2i(40, 8)
	var to := {Vector2i(40, 2): true}
	var obey: Array[Vector2i] = g.road_path(from, to, open_tile, true)
	var wrong := 0
	for i in range(1, obey.size()):
		if g.against_one_way(obey[i - 1], obey[i]):
			wrong += 1
	check("without beacons: never the wrong way down a one-way street", obey.size() > 1 and wrong == 0, "%s" % [obey])
	var rush: Array[Vector2i] = g.road_path(from, to, open_tile, false)
	check("with beacons: straight up the one-way street, much shorter", rush.size() > 1 and rush.size() + 6 < obey.size() and rush.has(Vector2i(40, 5)), "%d vs %d" % [rush.size(), obey.size()])


## Dead ends (R8): a street ends in a turning circle round a grass island; traffic goes
## round it keeping right and drives back out.
func _test_dead_ends(g, open_tile: Callable) -> void:
	var dead_ends: Array = g.circles.filter(func(ci): return not ci.roundabout)
	check("Elm Park has two dead ends with a turning circle", dead_ends.size() == 2, "%d" % dead_ends.size())
	var shape_ok := true
	var flow_ok := true
	for ci in dead_ends:
		shape_ok = shape_ok and (ci.tiles as Array).size() == 10 and (ci.island as Array).size() == 2 and (ci.mouth as Array).size() == 2
		for t: Vector2i in ci.tiles:
			var n: Vector2i = t + (g.one_way[t] as Vector2i)
			flow_ok = flow_ok and g.circle_set.has(n)
		for t: Vector2i in ci.island:
			shape_ok = shape_ok and g.walk_sides(t).is_empty() and not g.is_street(t)
	check("turning circles: ten road tiles round a two-tile island without sidewalk, two-lane mouth", shape_ok)
	check("the way round leads from circle tile to circle tile", flow_ok)
	check("column 32 is cut below the circle", not g.is_street(Vector2i(32, 13)) and not g.is_street(Vector2i(33, 13)))
	var round_trip: Array[Vector2i] = g.road_path(Vector2i(32, 9), {Vector2i(33, 9): true}, open_tile, true)
	check("turning: all the way round the island, keeping right", round_trip.size() == 12 and round_trip.has(Vector2i(31, 11))
		and round_trip.has(Vector2i(34, 11)) and round_trip.find(Vector2i(31, 11)) < round_trip.find(Vector2i(34, 11)), "%s" % [round_trip])
	var on_road := func(c: Vector2i) -> bool: return g.is_street(c)
	var through: Array[Vector2i] = g.road_path(Vector2i(32, 9), {Vector2i(32, 14): true}, on_road, true)
	check("no way through a dead end: back out and round the block", through.size() > 12, "%d" % through.size())


## Roundabout (R9): the crossing at (16, 7) is a ring of 12 road tiles round a 2 x 2
## island; traffic goes round anticlockwise (keeping right) and leaves by any arm.
func _test_roundabout(g, open_tile: Callable) -> void:
	var rs: Array = g.circles.filter(func(ci): return ci.roundabout)
	check("Elm Park has a roundabout", rs.size() == 1, "%d" % rs.size())
	if rs.is_empty():
		return
	var ra: Dictionary = rs[0]
	var flow_ok := true
	for t: Vector2i in ra.tiles:
		flow_ok = flow_ok and g.circle_set.has(t + (g.one_way[t] as Vector2i))
	check("roundabout: 12 ring tiles round a 2 x 2 island, the way round stays on the ring",
		(ra.tiles as Array).size() == 12 and (ra.island as Array).size() == 4 and flow_ok)
	check("roundabout: anticlockwise (top row west, left side south)",
		g.one_way[Vector2i(16, 6)] == Vector2i(-1, 0) and g.one_way[Vector2i(15, 7)] == Vector2i(0, 1)
		and g.one_way[Vector2i(17, 9)] == Vector2i(1, 0) and g.one_way[Vector2i(18, 8)] == Vector2i(0, -1))
	check("roundabout: its streets are no dead ends", not g.dead_end_set.has(Vector2i(16, 5)) and not g.dead_end_set.has(Vector2i(19, 8)))
	# From the north arm (southbound lane, column 16).
	var right_turn: Array[Vector2i] = g.road_path(Vector2i(16, 3), {Vector2i(12, 7): true}, open_tile, true)
	check("right turn (north to west): a quarter round", right_turn.has(Vector2i(15, 6)) and right_turn.has(Vector2i(15, 7))
		and not right_turn.has(Vector2i(16, 9)), "%s" % [right_turn])
	var left_turn: Array[Vector2i] = g.road_path(Vector2i(16, 3), {Vector2i(22, 8): true}, open_tile, true)
	var on_island := false
	var wrong := 0
	for i in range(1, left_turn.size()):
		on_island = on_island or g.island_set.has(left_turn[i])
		if g.against_one_way(left_turn[i - 1], left_turn[i]):
			wrong += 1
	check("left turn (north to east): three quarters round, never over the island or against the flow",
		left_turn.has(Vector2i(15, 8)) and left_turn.has(Vector2i(17, 9)) and left_turn.has(Vector2i(18, 8))
		and not on_island and wrong == 0, "%s" % [left_turn])
	check("out of the ring by the right lane (east arm: eastbound row 8)", left_turn.has(Vector2i(19, 8)) and not left_turn.has(Vector2i(19, 7)))
	var rush: Array[Vector2i] = g.road_path(Vector2i(16, 3), {Vector2i(22, 8): true}, open_tile, false)
	var rush_island := false
	for t in rush:
		rush_island = rush_island or g.island_set.has(t)
	check("with beacons: never across the island either", rush.size() > 1 and not rush_island, "%s" % [rush])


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


## The station's practice yard (R5): concrete in front of every bay, crossed straight in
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
	var road: Vector2i = game.station_gate() + Vector2i(1, 0)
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
