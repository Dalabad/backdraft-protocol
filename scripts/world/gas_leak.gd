extends Node3D
## Gas leak (a "gas" alarm, Incidents node 5; see D.GAS_RISE_TIME and on). A house smells of gas: its
## residents wait inside (victim.stay_in) and a green-yellow cloud grows over it as the gas level rises
## from 0 to 1 in GAS_RISE_TIME seconds. The crews work a shared task list (site_tasks.gd):
## - "evac": a rescue crew knocks at the door and the residents walk out (rescue crews only);
## - "valve": shut the street's gas valve at the kerb: the level stops rising and thins out (any crew);
## - "cone_a" / "cone_b": cones across the road on each side of the house; once both stand the road in
##   front is closed (grid.blocked_set) and traffic goes round (any crew).
## From GAS_SPARK_FROM up a spark sets it off: any of the station's vehicles within GAS_SPARK_RANGE tiles
## of the house, or a car from traffic on the road in front before the cones stand (GAS_SPARK_RATE per
## second each). At a level of 1 it goes off by itself. Going off: the house catches fire where the pipe
## comes in, residents still inside are trapped at the far end (rescue them as at any house fire); while
## the valve is still open a gas jet burns at the pipe and every house tile put out after burning lights
## again GAS_RELIGHT_TIME seconds later. Shutting the valve
## makes it an ordinary house fire.
## Cleared without a bang (residents out, valve shut, no gas left) the call pays MONEY_GAS; the cones go
## GAS_CLEAR_DELAY seconds later. After a bang it ends once the valve is shut and the house is out.
## The call's badge tells the three stages apart: the pulsing gas sign while there is work; once every task
## is done a calm green one whose ring closes while the gas thins out (airing); a green tick when it is safe.
## advance(dt) runs it every step.

const D = preload("res://scripts/core/game_data.gd")
const UnitKit = preload("res://scripts/world/unit_kit.gd")
const SiteTasks = preload("res://scripts/world/site_tasks.gd")
const Icons = preload("res://scripts/ui/icons.gd")
const UnitHelp = preload("res://scripts/core/unit_help.gd")
const VictimScript = preload("res://scripts/units/victim.gd")

enum St { LEAKING, BURNING, CLEARED, DONE }

const VALVE_WHEEL_Y := 0.42   # the handwheel's axle on the valve post (make_units_kit.py GAS_WHEEL_Y)
const AIR_STEPS := 40         # pictures the airing badge goes through while its ring closes
const AIR_LINE_FROM := 3.0    # seconds of airing out left for the radio to announce it
const POP_TIME := 0.4         # seconds the "made safe" tick takes to jump up
const FADE_TIME := 0.8        # seconds it fades at the end of GAS_CLEAR_DELAY
const HELPER_SIDE := 1.05     # metres from the evacuation's picture to that of the unit it needs

var game: Node
var grid
var b := -1                         # the building
var house: Array[Vector2i] = []     # its tiles
var closed: Array[Vector2i] = []    # road tiles in front, closed once both cone rows stand
var cone_ends := {}                 # "cone_a" / "cone_b" -> [work tile, Array of end tiles, outward Vector3]
var valve_cell := Vector2i.ZERO
var door_cell := Vector2i.ZERO
var residents: Array = []           # victims waiting inside (victim.gd stay_in)
var tasks: SiteTasks
var st: int = St.LEAKING
var t := 0.0                        # seconds in the current state
var level := 0.0                    # gas in the house, 0 to 1
var valve_shut := false
var road_closed := false
var exploded := false
var paid := false
var _relight := {}                  # house tile -> seconds until it lights again (valve open after the bang)
var _burned := {}                   # house tiles that have burned since the bang (only those light again)

var valve: MeshInstance3D
var wheel: MeshInstance3D
var cones := {}                     # task id -> Array of cone MeshInstance3D
var cloud: CPUParticles3D
var cloud_mat: StandardMaterial3D
var jet: CPUParticles3D
var badge: Sprite3D
var leak: Node3D                    # where the pipe leaks: the hiss comes from here
var helper: Sprite3D                # the vehicle to send for the evacuation, beside its picture (needs_rescue_crew)
var _air_from := -1.0               # the gas level when the last task was done; -1 while there is work
var _top := 1.0                     # roof height over the house


## Where the call fits on building bb: {closed, ends, valve, door} or {} when it does not (no straight
## road in front to close, or no free tile at the kerb for the valve).
static func plan(g: Node, bb: int) -> Dictionary:
	var gr = g.grid
	var tiles: Array = gr.building_tiles[bb]
	var front: Array[Vector2i] = []
	var away := {}  # front tile -> direction away from the house
	var axis := Vector2i.ZERO
	for c: Vector2i in tiles:
		for d in gr.DIRS:
			var n: Vector2i = c + d  # the road in front: next to the house or across a strip of front yard
			if _ground_ok(g, n) and gr.in_bounds(n + d) and gr.is_street(n + d):
				n += d
			if front.has(n) or not _road_ok(g, n):
				continue
			var lane: Vector2i = gr.lane_dir(n)
			var ax := Vector2i(absi(lane.x), absi(lane.y))
			if ax.x * absi(d.x) + ax.y * absi(d.y) != 0:
				continue  # this road runs away from the house
			if axis == Vector2i.ZERO:
				axis = ax
			if ax != axis:
				continue
			front.append(n)
			away[n] = d
	if front.is_empty():
		return {}
	var d0: Vector2i = away[front[0]]
	var line: int = front[0].x * absi(d0.x) + front[0].y * absi(d0.y)
	# One side of the house only, one straight row of road.
	front = front.filter(func(f): return away[f] == d0 and f.x * absi(d0.x) + f.y * absi(d0.y) == line)
	var proj := func(c: Vector2i) -> int: return c.x * axis.x + c.y * axis.y
	var lo: int = proj.call(front[0])
	var hi: int = lo
	for f in front:
		lo = mini(lo, proj.call(f))
		hi = maxi(hi, proj.call(f))
	var base: Vector2i = front[0] - axis * proj.call(front[0])  # the front row at projection 0
	var out: Array[Vector2i] = []
	var row0: Array[Vector2i] = []  # the front row, low to high
	for p in range(lo - 1, hi + 2):
		var c: Vector2i = base + axis * p
		if not _road_ok(g, c) or gr.lane_dir(c) == Vector2i.ZERO:
			if p >= lo and p <= hi:
				return {}
			continue
		row0.append(c)
		out.append(c)
		var o: Vector2i = c + d0  # the other lane
		if _road_ok(g, o) and gr.lane_dir(o) != Vector2i.ZERO:
			out.append(o)
	if row0.size() < 2:
		return {}
	var a: Vector2i = row0[0]
	var z: Vector2i = row0[row0.size() - 1]
	var ends := {
		"cone_a": [a, out.filter(func(c): return proj.call(c) == proj.call(a)), -Vector3(axis.x, 0, axis.y)],
		"cone_b": [z, out.filter(func(c): return proj.call(c) == proj.call(z)), Vector3(axis.x, 0, axis.y)],
	}
	# The valve on plain ground at the kerb of the closed road, nearest the house's front.
	var mid: Vector2 = Vector2(row0[0] + row0[row0.size() - 1]) * 0.5
	var kerb: Array[Vector2i] = []
	for c in out:
		for d in gr.DIRS:
			var k: Vector2i = c + d
			if _ground_ok(g, k) and not kerb.has(k):
				kerb.append(k)
	if kerb.is_empty():
		return {}
	kerb.sort_custom(func(p, q): return Vector2(p).distance_to(mid) < Vector2(q).distance_to(mid))
	var valve_c: Vector2i = kerb[0]
	# The door: plain ground next to the house (not the valve's tile), on the street side if there is one.
	var door := Vector2i(-1, -1)
	var door_score := INF
	for c: Vector2i in tiles:
		for d in gr.DIRS:
			var n: Vector2i = c + d
			if n == valve_c or not _ground_ok(g, n):
				continue
			var score := Vector2(n).distance_to(mid) + (0.0 if out.has(n + d0) else 10.0)
			if score < door_score:
				door_score = score
				door = n
	if door.x < 0:
		return {}
	return {"closed": out, "ends": ends, "valve": valve_c, "door": door}


## Road tile c may be closed for the call: a plain lane tile (no junction, crossing, turning circle, lot,
## hydrant, station apron, edge road, closed tile or no-stop strip).
static func _road_ok(g: Node, c: Vector2i) -> bool:
	var gr = g.grid
	if not gr.in_bounds(c) or not gr.is_street(c) or gr.is_junction(c) or gr.crossing(c) != 0:
		return false
	if gr.circle_set.has(c) or gr.lot_set.has(c) or gr.water_at.has(c) or gr.station_set.has(c) or gr.blocked_set.has(c):
		return false
	if c.x < 3 or c.y < 3 or c.x >= gr.w - 3 or c.y >= gr.h - 3:
		return false  # the edge road: traffic and tow trucks come in over it
	return not (g.traffic and g.traffic.no_stop.has(c))


## Tile c is plain ground a crew can stand on: no building, road, water, lot or station.
static func _ground_ok(g: Node, c: Vector2i) -> bool:
	var gr = g.grid
	if not gr.in_bounds(c) or gr.is_street(c) or gr.bld[gr.idx(c)] >= 0:
		return false
	return not (gr.water_at.has(c) or gr.lake_set.has(c) or gr.lot_set.has(c) or gr.station_set.has(c))


func setup(g: Node, bb: int, where: Dictionary, people: Array) -> void:
	game = g
	grid = g.grid
	b = bb
	house.assign(grid.building_tiles[bb])
	closed.assign(where.closed)
	cone_ends = where.ends
	valve_cell = where.valve
	door_cell = where.door
	residents = people
	for v in residents:
		v.stay_in = true
	for c in house:
		_top = maxf(_top, game._tile_top(grid.idx(c)))
	tasks = SiteTasks.new(game)
	tasks.add("evac", "person", door_cell, D.GAS_EVAC_TIME, false)
	tasks.add("valve", "valve", valve_cell, game.train_time(D.GAS_VALVE_TIME, "hookup"))
	tasks.add("cone_a", "cone", cone_ends.cone_a[0], D.GAS_CONE_TIME)
	tasks.add("cone_b", "cone", cone_ends.cone_b[0], D.GAS_CONE_TIME)
	_make_valve()
	_make_cones()
	_make_cloud()
	leak = Node3D.new()
	add_child(leak)
	leak.global_position = game.cell_to_world(pipe_tile())
	badge = SiteTasks.call_badge("t_gas")
	add_child(badge)
	helper = SiteTasks.call_badge("t_gas")
	helper.visible = false
	add_child(helper)
	tasks.make_icons(self, centre() + Vector3(0.0, _top + 0.75, 0.0))
	_place_badge()


## The middle of the house, on the ground (job bar, edge arrows).
func centre() -> Vector3:
	var s := Vector3.ZERO
	for c in house:
		s += game.cell_to_world(c)
	s /= maxf(1.0, house.size())
	return Vector3(s.x, 0.0, s.z)


## The call still needs the crews (job bar, tap target).
func open() -> bool:
	return st == St.LEAKING or st == St.BURNING


## 0 = just called, 1 = done (the job bar): the share of the task list done.
func progress() -> float:
	return tasks.progress() if open() else 1.0


## Every task is done and the gas only has to thin out: nothing is left for the player to do. Not while a
## vehicle stands close enough to set the rest of the gas off: moving it away is still work.
func airing() -> bool:
	return st == St.LEAKING and tasks.all_done() and not _spark_danger()


## Share of the gas gone since the last task was done, 0 to 1 (badge, job bar).
func aired() -> float:
	if st == St.CLEARED or _air_from <= 0.0:
		return 1.0
	return clampf(1.0 - level / _air_from, 0.0, 1.0)


## The residents still wait to be told to leave, the crews have begun on the rest, and no rescue crew, the
## only one that can do it, is at the house or on its way.
func needs_rescue_crew() -> bool:
	var evac: SiteTasks.Task = tasks.get_task("evac")
	if st != St.LEAKING or not evac.open() or evac.by != null:
		return false
	if not tasks.tasks.any(func(tk): return tk.done):
		return false
	for u in game.units:
		if not is_instance_valid(u) or not u.alive or not tasks.can_do(u, evac) or u.returning:
			continue
		var to: Vector2i = u.cell
		if u.riding != null:
			to = u.ride_dest
		elif not u.path.is_empty():
			to = u.path.back()
		if to.x >= 0 and near(to):
			return false
	return true


## Tile c is the house, the kerb tiles of the call or the closed road (a tap on the call).
func covers(c: Vector2i) -> bool:
	return house.has(c) or closed.has(c) or c == valve_cell or c == door_cell


## Tile c is within the call's work area: GAS_SITE_NEAR tiles of a house tile.
func near(c: Vector2i) -> bool:
	return _dist_to_house(c) <= D.GAS_SITE_NEAR


func _dist_to_house(c: Vector2i) -> int:
	var best := 1 << 20
	for h in house:
		best = mini(best, maxi(absi(c.x - h.x), absi(c.y - h.y)))
	return best


## The n-th best free road tile (from 1) far enough from the house for an engine's pump or any engine
## to spark nothing: GAS_PARK_MIN to GAS_PARK_MIN + 4 tiles off, nearest the valve and cone tasks first
## (so its hand-line crew can reach them); (-1, -1) if there is none.
func park_spot(n: int) -> Vector2i:
	var found: Array = []
	var mid: Vector2i = game.world_to_cell(centre())
	var r := D.GAS_PARK_MIN + 6
	for y in range(mid.y - r, mid.y + r + 1):
		for x in range(mid.x - r, mid.x + r + 1):
			var c := Vector2i(x, y)
			if not grid.in_bounds(c) or closed.has(c) or not _road_ok(game, c):
				continue
			var d := _dist_to_house(c)
			if d < D.GAS_PARK_MIN or d > D.GAS_PARK_MIN + 4:
				continue
			var work := 1 << 20  # the walk to the nearest valve or cone task: in an engine crew's hose reach
			for tk: SiteTasks.Task in tasks.tasks:
				if tk.any_crew:
					work = mini(work, absi(c.x - tk.cell.x) + absi(c.y - tk.cell.y))
			found.append([work * 4 + d, c])
	if found.is_empty():
		return Vector2i(-1, -1)
	found.sort_custom(func(p, q): return p[0] < q[0])
	return found[mini(n, found.size()) - 1][1]


## The task whose tile is c, still open, or null (a crew sent there takes it).
func task_at(c: Vector2i) -> SiteTasks.Task:
	for tk: SiteTasks.Task in tasks.tasks:
		if tk.open() and tk.cell == c:
			return tk
	return null


func _process(delta: float) -> void:
	if not game.manual_step and game.is_playing():
		advance(delta)


## One step of the call. Called per frame, or directly by the test runner (main.step).
func advance(dt: float) -> void:
	t += dt
	match st:
		St.LEAKING, St.BURNING:
			for tk in tasks.step(dt, near):
				_task_done(tk)
			if tasks.all_done() and _air_from < 0.0:
				_all_done()
			_work_looks(dt)
			if st == St.LEAKING:
				_leak_step(dt)
			else:
				_burn_step(dt)
		St.CLEARED:
			if t >= D.GAS_CLEAR_DELAY:
				_finish()
	_place_badge()


## Gas rises with the valve open and thins out once it is shut; sparks set it off.
func _leak_step(dt: float) -> void:
	if valve_shut:
		level = maxf(0.0, level - dt / D.GAS_FALL_TIME)
	else:
		level = minf(1.0, level + dt / D.GAS_RISE_TIME)
	if level >= 1.0:
		explode(tr("radio.gas.exploded_house"))
		return
	if level >= D.GAS_SPARK_FROM and _spark(dt):
		return
	if valve_shut and level <= 0.0 and tasks.is_done("evac") and _nobody_inside():
		_clear()


## Vehicles near the house: each may spark it (GAS_SPARK_RATE per second). True if it went off.
func _spark(dt: float) -> bool:
	var p := 1.0 - exp(-D.GAS_SPARK_RATE * dt)
	for n in game.units + game.ambulances + game.transports:
		if _can_spark(n) and game.rng.randf() < p:
			explode(tr("radio.gas.exploded_vehicle"))
			return true
	if game.traffic and not road_closed:
		for car in game.traffic.cars:
			if is_instance_valid(car) and closed.has(car.cell) and game.rng.randf() < p:
				explode(tr("radio.gas.exploded_car"))
				return true
	return false


## Unit n is a vehicle out on the road close enough to the house to set the gas off.
func _can_spark(n) -> bool:
	if not is_instance_valid(n) or n.is_queued_for_deletion() or not n.alive or not n.drives() or n.at_home:
		return false
	return _dist_to_house(n.cell) <= D.GAS_SPARK_RANGE


## The gas is thick enough for a spark and one of the station's vehicles stands within reach.
func _spark_danger() -> bool:
	return level >= D.GAS_SPARK_FROM and (game.units + game.ambulances + game.transports).any(_can_spark)


## Everyone waiting inside has gone out (or was lost).
func _nobody_inside() -> bool:
	for v in residents:
		if is_instance_valid(v) and v.st == v.St.ALIVE and (v.stay_in or house.has(v.cell)):
			return false
	return true


## The gas goes off: the house burns, anyone still inside is trapped.
func explode(why: String) -> void:
	if st != St.LEAKING:
		return
	st = St.BURNING
	t = 0.0
	exploded = true
	level = 0.0
	var pipe := pipe_tile()
	grid.ignite(pipe, -1, D.GAS_BANG_HEAT, false, false, true)
	_burned[pipe] = true
	var far: Vector2i = pipe  # trapped residents wait in the room farthest from the bang, as at a house fire
	for c in house:
		if Vector2(c - pipe).length() > Vector2(far - pipe).length():
			far = c
	var trapped := 0
	for v in residents:
		if is_instance_valid(v) and v.st == v.St.ALIVE and v.stay_in:
			v.cell = far
			v.position = game.cell_to_world(far) + Vector3(game.rng.randf_range(-0.4, 0.4), 0.0, game.rng.randf_range(-0.4, 0.4))
			v.trap()
			trapped += 1
	tasks.cancel("evac")
	game.audio.play_at("gas_boom", game.cell_to_world(pipe))
	_flash()
	var msg := tr("radio.gas.fire") % [why, grid.building_names[b]]
	if trapped > 0:
		msg += tr("radio.gas.fire_trapped") % trapped
	if not valve_shut:
		msg += tr("radio.gas.shut_valve")
	game.callout(msg, "fire_normal", null, centre(), true)
	game.visuals_dirty = true


## After the bang: with the valve open the gas keeps feeding the fire (put-out tiles light again); the call
## ends once the valve is shut and the house is out.
func _burn_step(dt: float) -> void:
	if grid.building_destroyed[b]:
		_finish()
		return
	var burning := false
	for c in house:
		var i: int = grid.idx(c)
		if grid.intensity[i] > 0.0:
			burning = true
			_burned[c] = true
			_relight.erase(c)
		elif not valve_shut and _burned.has(c) and grid.fuel[i] > 0.0:
			_relight[c] = float(_relight.get(c, D.GAS_RELIGHT_TIME)) - dt
			if _relight[c] <= 0.0:
				_relight.erase(c)
				if grid.ignite(c, -1, D.GAS_RELIGHT_HEAT, false, false, true):
					burning = true
					game.visuals_dirty = true
	if valve_shut and not burning and t > 1.0:
		game.callout(tr("radio.gas.fire_out") % grid.building_names[b], "fires_out", null, centre())
		_finish()


## The last task is done. After a bang the ticked row goes: the house still burns, so the call must not look
## finished. Otherwise the gas airs out from here, and the radio says so unless it is over in a moment.
func _all_done() -> void:
	_air_from = level
	if st == St.BURNING:
		tasks.show_icons(false)
	elif level * D.GAS_FALL_TIME >= AIR_LINE_FROM:
		game.callout(tr("radio.gas.airing"), "hourglass", null, centre())


func _task_done(tk: SiteTasks.Task) -> void:
	match tk.id:
		"evac":
			for v in residents:
				if is_instance_valid(v) and v.st == v.St.ALIVE and v.stay_in:
					v.stay_in = false  # they walk out through the door the crew is at, then on to safety (victim.gd)
					v.exit_via = tk.cell
			game.callout(tr("radio.gas.residents_leaving"), "saved", null, centre())
		"valve":
			valve_shut = true
			_relight.clear()
			game.callout(tr("radio.gas.valve_shut") % grid.building_names[b], "valve", null, tk.cell)
		"cone_a", "cone_b":
			if tasks.is_done("cone_a") and tasks.is_done("cone_b"):
				_close_road()
			else:
				game.callout(tr("radio.gas.cones_one_side"), "cone", null, centre())


func _close_road() -> void:
	road_closed = true
	for c in closed:
		grid.blocked_set[c] = true
		grid.foot_set[c] = true  # only cones: crews on foot walk through
		if game.traffic:
			game.traffic.clear_tile(c)
	game.callout(tr("radio.gas.cones_done"), "cone", null, centre())
	game.visuals_dirty = true


func _open_road() -> void:
	if not road_closed:
		return
	road_closed = false
	for c in closed:
		grid.blocked_set.erase(c)
		grid.foot_set.erase(c)


## No bang: the call pays; the cones go a few seconds later.
func _clear() -> void:
	st = St.CLEARED
	t = 0.0
	paid = true
	tasks.show_icons(false)
	game.incident_dir.on_gas_cleared(self)


func _finish() -> void:
	st = St.DONE
	game.audio.set_loop(leak, "gas_hiss", false)
	_open_road()
	tasks.show_icons(false)
	for v in residents:
		if is_instance_valid(v):
			v.stay_in = false
	game.incident_dir.on_gas_done(self)


# ---------------------------------------------------------------- looks

func _make_valve() -> void:
	var accent: Material = game.make_mat(Color(1.0, 0.78, 0.08))
	valve = UnitKit.make("gas_valve", accent)
	add_child(valve)
	var at: Vector3 = game.cell_to_world(valve_cell)
	valve.global_position = Vector3(at.x, 0.0, at.z)
	var road: Vector3 = game.cell_to_world(cone_ends.cone_a[0]) - at  # the sign faces the road
	var face := _nearest_axis(Vector3(road.x, 0.0, road.z))
	valve.basis = Basis.looking_at(face)
	wheel = UnitKit.make("gas_valve_handle", accent)
	valve.add_child(wheel)
	wheel.position = Vector3(0.0, VALVE_WHEEL_Y, 0.0)


static func _nearest_axis(v: Vector3) -> Vector3:
	if v.length() < 0.001:
		return Vector3.FORWARD
	return Vector3(signf(v.x), 0.0, 0.0) if absf(v.x) >= absf(v.z) else Vector3(0.0, 0.0, signf(v.z))


func _make_cones() -> void:
	for id in ["cone_a", "cone_b"]:
		var tk: SiteTasks.Task = tasks.get_task(id)
		tasks.add_cones(tk, self, cone_ends[id][1], cone_ends[id][2])
		cones[id] = tk.props


func _make_cloud() -> void:
	cloud = CPUParticles3D.new()
	cloud.amount = 36
	cloud.lifetime = 5.0
	cloud.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for c in house:
		var p: Vector3 = game.cell_to_world(c)
		lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.z))
		hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.z))
	var half: float = game.TILE * 0.5
	cloud.emission_box_extents = Vector3((hi.x - lo.x) * 0.5 + half * 0.6, 0.4, (hi.y - lo.y) * 0.5 + half * 0.6)
	cloud.direction = Vector3.UP
	cloud.spread = 70.0
	cloud.gravity = Vector3(0.0, 0.08, 0.0)
	cloud.initial_velocity_min = 0.15
	cloud.initial_velocity_max = 0.35
	cloud.scale_amount_min = 0.7
	cloud.scale_amount_max = 1.4
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.3))
	curve.add_point(Vector2(0.4, 1.0))
	curve.add_point(Vector2(1.0, 0.0))
	cloud.scale_amount_curve = curve
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 0.7
	sm.radial_segments = 10
	sm.rings = 5
	cloud.mesh = sm
	cloud_mat = StandardMaterial3D.new()
	cloud_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cloud_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cloud_mat.albedo_color = Color(0.72, 0.86, 0.35, 0.0)
	cloud_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	cloud.material_override = cloud_mat
	cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cloud.emitting = false
	add_child(cloud)
	cloud.global_position = Vector3((lo.x + hi.x) * 0.5, _top + 0.6, (lo.y + hi.y) * 0.5)


## The house tile where the gas pipe comes in: the one nearest the valve (the bang starts there).
func pipe_tile() -> Vector2i:
	var pipe: Vector2i = house[0]
	for c in house:
		if Vector2(c - valve_cell).length() < Vector2(pipe - valve_cell).length():
			pipe = c
	return pipe


## The gas jet at the pipe where it enters the house (burns after the bang while the valve is open).
func _make_jet() -> void:
	jet = CPUParticles3D.new()
	jet.amount = 40
	jet.lifetime = 0.5
	jet.direction = Vector3.UP
	jet.spread = 12.0
	jet.gravity = Vector3(0.0, 1.5, 0.0)
	jet.initial_velocity_min = 1.4
	jet.initial_velocity_max = 2.0
	jet.scale_amount_min = 0.08
	jet.scale_amount_max = 0.16
	var grad := Gradient.new()
	grad.set_color(0, Color(0.35, 0.55, 1.0))
	grad.set_color(1, Color(1.0, 0.55, 0.1, 0.0))
	jet.color_ramp = grad
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.radial_segments = 6
	sm.rings = 3
	jet.mesh = sm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	jet.material_override = m
	jet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(jet)
	var pipe := pipe_tile()
	var a: Vector3 = game.cell_to_world(pipe)
	var v: Vector3 = game.cell_to_world(valve_cell)
	var p: Vector3 = a + (v - a).normalized() * game.TILE * 0.45
	jet.global_position = Vector3(p.x, 0.1, p.z)


## A one-off burst of fire when the gas goes off.
func _flash() -> void:
	var f := CPUParticles3D.new()
	f.one_shot = true
	f.explosiveness = 1.0
	f.amount = 48
	f.lifetime = 0.9
	f.direction = Vector3.UP
	f.spread = 80.0
	f.initial_velocity_min = 2.0
	f.initial_velocity_max = 4.5
	f.gravity = Vector3(0.0, -2.0, 0.0)
	f.scale_amount_min = 0.2
	f.scale_amount_max = 0.45
	var grad := Gradient.new()
	grad.set_color(0, Color(1.0, 0.9, 0.5))
	grad.set_color(1, Color(0.9, 0.25, 0.05, 0.0))
	f.color_ramp = grad
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.radial_segments = 8
	sm.rings = 4
	f.mesh = sm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	f.material_override = m
	f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(f)
	f.global_position = centre() + Vector3(0.0, _top * 0.6, 0.0)
	f.emitting = true
	f.finished.connect(f.queue_free)


## The cloud thickens with the gas (the cones go out one by one in site_tasks.gd); the valve's wheel
## turns while a crew shuts it; the gas hisses, and burns as a jet after a bang, until the valve is shut.
func _work_looks(dt: float) -> void:
	cloud.emitting = st == St.LEAKING and level > 0.02
	# A thin haze from the start, thick near a bang. With the valve shut the last of it fades with the gas.
	var haze := minf(1.0, level / D.GAS_SPARK_FROM) if valve_shut else 1.0
	cloud_mat.albedo_color.a = 0.18 * haze + clampf(level, 0.0, 1.0) * 0.4
	var vt: SiteTasks.Task = tasks.get_task("valve")
	if vt.working():
		wheel.rotation.y += dt * 2.5
	game.audio.set_loop(leak, "gas_hiss", not valve_shut)
	var burn := exploded and not valve_shut and st == St.BURNING
	if burn and jet == null:
		_make_jet()
	if jet:
		jet.emitting = burn


func _place_badge() -> void:
	badge.visible = st == St.LEAKING or st == St.CLEARED
	helper.visible = needs_rescue_crew()
	if not badge.visible:
		return
	badge.global_position = tasks.badge_at(residents)
	badge.modulate = Color.WHITE
	if st == St.CLEARED:
		badge.texture = _safe_texture()
		var pop := clampf(t / POP_TIME, 0.0, 1.0)
		badge.scale = Vector3.ONE * maxf(0.01, 1.25 * (pop + 0.35 * sin(pop * PI)))
		badge.modulate.a = clampf((D.GAS_CLEAR_DELAY - t) / FADE_TIME, 0.0, 1.0)
		return
	if airing():
		badge.texture = _air_texture(int(aired() * AIR_STEPS))
		badge.scale = Vector3.ONE
		return
	badge.texture = SiteTasks.badge_texture("t_gas")
	var beat := sin(Time.get_ticks_msec() / 1000.0 * (4.0 + 6.0 * level))
	badge.scale = Vector3.ONE * (1.0 + (0.1 + 0.15 * level) * beat)
	badge.modulate = Color(1.0, 1.0 - level * 0.6, 1.0 - level * 0.6)
	if helper.visible:
		helper.texture = _helper_texture()
		var side: Vector3 = game.camera.global_transform.basis.x if game.camera else Vector3.RIGHT
		helper.global_position = tasks.get_task("evac").sprite.global_position - side * HELPER_SIDE
		helper.scale = Vector3.ONE * (1.0 + 0.12 * sin(Time.get_ticks_msec() / 1000.0 * 5.0))


static var _pictures := {}  # key -> Texture2D, the badges drawn here so far

## The disc every on-map badge shares, without the red ring that stands for "help needed".
const CALM_FRAME := """<svg xmlns="http://www.w3.org/2000/svg" width="128" height="128" viewBox="0 0 128 128">
<circle cx="64" cy="64" r="58" fill="%s" stroke="#1a1020" stroke-width="8"/>
"""
const TICK := """<path d="M%s" fill="none" stroke="%s" stroke-width="%d" stroke-linecap="round" stroke-linejoin="round"/>"""


static func _svg_image(svg: String) -> Image:
	var img := Image.new()
	img.load_svg_from_string(svg, 1.0)
	img.convert(Image.FORMAT_RGBA8)
	return img


static func _keep(key: String, img: Image) -> Texture2D:
	img.generate_mipmaps()
	_pictures[key] = ImageTexture.create_from_image(img)
	return _pictures[key]


## Airing out, step `k` of AIR_STEPS: a green ring closes round a gas cloud that shrinks, with a green tick.
static func _air_texture(k: int) -> Texture2D:
	var key := "air%d" % k
	if _pictures.has(key):
		return _pictures[key]
	var share := float(k) / AIR_STEPS
	var svg := CALM_FRAME % "#fff8ec"
	svg += """<circle cx="64" cy="64" r="45" fill="none" stroke="#d5dfa0" stroke-width="13"/>"""
	if k >= AIR_STEPS:
		svg += """<circle cx="64" cy="64" r="45" fill="none" stroke="#2a9e40" stroke-width="13"/>"""
	elif k > 0:
		var to := Vector2(64, 64) + Vector2.UP.rotated(TAU * share) * 45.0
		svg += """<path d="M64 19 A45 45 0 %d 1 %.2f %.2f" fill="none" stroke="#2a9e40" stroke-width="13"/>""" \
			% [1 if share > 0.5 else 0, to.x, to.y]
	svg += """<g transform="translate(64 60) scale(%.3f)" fill="#b5d334" stroke="#1a1020" stroke-width="3.5">
<path d="M-20 16 A12 12 0 0 1 -22 -7 A15 15 0 0 1 5 -17 A13 13 0 0 1 23 -3 A10 10 0 0 1 19 16 Z"/></g>""" % (1.15 - 0.75 * share)
	svg += """<circle cx="94" cy="94" r="25" fill="#2a9e40" stroke="#1a1020" stroke-width="5"/>"""
	svg += TICK % ["82 95 L91 104 L107 85", "#ffffff", 8]
	return _keep(key, _svg_image(svg + "</svg>"))


## Made safe: a big white tick on green.
static func _safe_texture() -> Texture2D:
	if _pictures.has("safe"):
		return _pictures["safe"]
	var svg := CALM_FRAME % "#2a9e40"
	svg += """<circle cx="64" cy="64" r="49" fill="none" stroke="#ffffff" stroke-width="5"/>"""
	svg += TICK % ["40 66 L57 83 L89 46", "#ffffff", 14]
	return _keep("safe", _svg_image(svg + "</svg>"))


## The vehicle whose crew gets the residents out, with its rescue badge, on the call badge's disc: the
## same pictures as the card that answers a unit that cannot help (ui/help_signal.gd).
func _helper_texture() -> Texture2D:
	var who: Dictionary = UnitHelp.helper_for(game, "evac")
	var key := "%s+%s" % [who.type, who.badge]
	if _pictures.has(key):
		return _pictures[key]
	var img := _svg_image(VictimScript.BADGE_FRAME
		+ """<circle cx="98" cy="98" r="25" fill="#ffffff" stroke="#1a1020" stroke-width="5"/></svg>""")
	var car := Icons.image(who.type, 92)
	var role := Icons.image(who.badge, 38)
	img.blend_rect(car, Rect2i(Vector2i.ZERO, car.get_size()), Vector2i(18, 10))
	img.blend_rect(role, Rect2i(Vector2i.ZERO, role.get_size()), Vector2i(79, 79))
	return _keep(key, img)
