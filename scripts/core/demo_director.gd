extends RefCounted
## The city behind the main menu (main.demo): the autopilot runs the station, the view
## glides between the action (vehicles on a call, fires, crashes, else the station) and
## slowly turns. Restarts with a fresh city once too much is lost.

const D = preload("res://scripts/core/game_data.gd")
const MobileUnitScript = preload("res://scripts/units/mobile_unit.gd")
const Autopilot = preload("res://scripts/core/autopilot.gd")

const ZOOM := 22.0
const FOCUS_SECS := 14.0   # pick something new to look at this often
const PAN_RATE := 0.35     # how quickly the view glides to it (1/s)
const TURN_RATE := 0.025   # slow orbit (rad/s)
const RESPONSE_DELAY := 20.0  # seconds after an alarm before the station reacts
## The menu city stays busy: once nothing has burned for QUIET_GAP seconds, a new fire
## starts at once instead of waiting for the next alarm on the schedule (which may be
## far off, or held back while a crash is still being cleared).
const QUIET_GAP := 6.0

var game: Node  # main.gd
var _think := 0.0
var _focus := Vector3.ZERO
var _focus_left := 0.0
var _restart := false
var _alarms_seen := 0
var _hold := 0.0
var _followed: Node3D = null
var _convoy: Array = []  # [engine, spot, seconds left] still to set off
var _quiet := 0.0  # seconds with nothing burning


func _init(g: Node) -> void:
	game = g


## Fresh state for a new mission (demo or not).
func reset() -> void:
	_restart = false
	_think = 0.0
	_focus_left = 0.0
	_alarms_seen = 0
	_hold = 0.0
	_quiet = 0.0


## The world is built and the vehicles are in: frame the station, light the opening fire.
func begin() -> void:
	game.cam_zoom = ZOOM
	game.view.apply_zoom()
	game.focus_camera(game.cell_to_world(game.station_bay()))
	_focus = game.cam_target
	_opening()


func tick(dt: float) -> void:
	if _restart:
		game.start_demo()
		return
	if game.victims_lost >= 6 or game.buildings_lost >= 4:
		_restart = true  # a fresh city next frame
	think(dt)
	_focus_left -= dt
	if _focus_left <= 0.0:
		_focus_left = FOCUS_SECS
		_focus = _pick_focus()
	var follow = _followed
	if follow != null and is_instance_valid(follow) and not follow.at_home:
		_focus = follow.global_position
	game.cam_target = game.cam_target.lerp(Vector3(_focus.x, 0.0, _focus.z), 1.0 - exp(-PAN_RATE * dt))
	game.camera.rotation.y = wrapf(game.camera.rotation.y + TURN_RATE * dt, -PI, PI)
	game.view.update_camera()


## The menu city opens on a whole apartment block well alight, a few blocks from the
## station: the first engine rolls out at once, the second follows right behind it.
func _opening() -> void:
	var grid = game.grid
	game.schedule.pop_front()  # this fire is the first alarm
	for ev in game.schedule:
		ev.t = float(ev.t) + 60.0
	var st: Vector2i = game.station_gate()
	var best := -1
	var best_score := INF
	for b in grid.building_names.size():
		var tl: Array = grid.building_tiles[b]
		if tl.size() < 4:
			continue
		var d := Vector2((tl[0] as Vector2i) - st).length()
		var score := absf(d - 13.0) + (0.0 if grid.building_hazard[b] == D.Fire.NORMAL else 4.0)
		if d >= 9.0 and score < best_score:
			best_score = score
			best = b
	if best < 0:
		game.incident_dir.run_schedule()
		return
	var tiles: Array = grid.building_tiles[best]
	for c in tiles:
		grid.ignite(c, -1, 0.8, false, false, true)
	game.alarms_run += 1
	_alarms_seen = game.alarms_run
	_hold = 12.0  # the autopilot keeps out of the opening
	var engines: Array = game.units.filter(func(u): return u.kind == MobileUnitScript.Kind.ENGINE and u.at_home)
	var used: Array = []
	_convoy.clear()
	for k in mini(2, engines.size()):
		var spot := Autopilot._engine_spot(game, tiles, used)
		if spot.x < 0:
			break
		used.append(spot)
		engines[k].set_agent(Autopilot._site_agent(game, tiles))
		_convoy.append([engines[k], spot, 2.5 * k])
	if not _convoy.is_empty():
		_followed = _convoy[0][0]
		_focus_left = FOCUS_SECS * 2.0
	_send_convoy(0.0)


func _send_convoy(dt: float) -> void:
	for item in _convoy.duplicate():
		item[2] -= dt
		if item[2] <= 0.0:
			_convoy.erase(item)
			if is_instance_valid(item[0]):
				item[0].order_move(item[1])


## The autopilot, once a second, but only RESPONSE_DELAY after each new alarm
## (so the fire gets going before the trucks roll).
func think(dt: float) -> void:
	_send_convoy(dt)
	_keep_busy(dt)
	if game.alarms_run != _alarms_seen:
		_alarms_seen = game.alarms_run
		_hold = RESPONSE_DELAY
	_hold -= dt
	_think -= dt
	if _think <= 0.0 and _hold <= 0.0:
		_think = 1.0
		Autopilot.think(game, false)


## Nothing burning for QUIET_GAP seconds: a new house fire now (an alarm like any other,
## so the trucks wait RESPONSE_DELAY), and the next scheduled alarm keeps its distance.
func _keep_busy(dt: float) -> void:
	if game.grid == null or game.grid.burning_count() > 0:
		_quiet = 0.0
		return
	_quiet += dt
	if _quiet < QUIET_GAP:
		return
	_quiet = 0.0
	game.alarms_run += 1
	game.incident_dir.dispatch({"kind": "outbreak", "mobile": 0, "trapped": 0})
	if not game.schedule.is_empty():
		game.schedule[0].t = maxf(float(game.schedule[0].t), game.mission_time + D.MIN_EVENT_GAP)


## Something worth watching: a vehicle out on a call (followed while it drives),
## a fire or a crash, else the station.
func _pick_focus() -> Vector3:
	_followed = null
	var picks: Array = []
	for u in game.units + game.transports + game.ambulances:
		if is_instance_valid(u) and u.alive and not u.at_home and not u.path.is_empty():
			picks.append(u)
	var spots: Array[Vector3] = []
	var grid = game.grid
	if grid:
		for i in grid.intensity.size():
			if grid.intensity[i] > 0.3:
				spots.append(game.cell_to_world(grid.cell_of(i)))
	for w in game.accidents:
		spots.append(w.centre())
	if not picks.is_empty() and (spots.is_empty() or randf() < 0.6):
		_followed = picks[randi() % picks.size()]
		return _followed.global_position
	if not spots.is_empty():
		return spots[randi() % spots.size()]
	return game.cell_to_world(game.station_bay())
