extends "res://scripts/units/mobile_unit.gd"
## Ambient car (see traffic.gd). Drives a trip on the roads keeping its lane, stops for
## people on a zebra, pulls onto the kerb for emergency vehicles with their beacons on,
## and never squeezes through other traffic (it re-routes, and gives up after a while).
## At the end it parks at the kerb (the driver walks off) or drives off the map.
## Not selectable and not part of any mission count.

const HeadlightsScript = preload("res://scripts/fx/headlights.gd")

enum St { DRIVING, YIELDING, PARKED }

var mgr: Node
var st: int = St.DRIVING
var model_name := "car_sedan"
var body_mat: Material
var headlights: Node3D       # beams: switched by traffic.gd for cars on screen at night
var park_at_end := false     # trip ends at a kerb (else off the map edge)
var leaving := false         # fading out
var done := false
var _fade := 0.0
var _side := 0.0             # sideways shift toward the kerb (m), on the model
var _yield_left := 0.0
var _park_left := 0.0


func _init() -> void:
	kind = Kind.CAR
	speed = D.CAR_SPEED


func _make_model() -> Node3D:
	return UnitKit.make(model_name, body_mat)


func _setup_extra() -> void:
	label.visible = false
	scale = Vector3.ONE * 0.01
	headlights = HeadlightsScript.new()
	model.add_child(headlights)  # on the model: shifts with it onto the kerb
	headlights.setup(model as MeshInstance3D, null)
	headlights.visible = false


func drives() -> bool:
	return true


func can_squeeze() -> bool:
	return false


func in_traffic() -> bool:
	return st == St.DRIVING and not leaving


func passable(c: Vector2i) -> bool:
	return game.grid.is_street(c) and not mgr.fire_near(c)


func display_name() -> String:
	return "Car"


## Start a trip at tile c along `p` (tiles after c), facing along the lane.
func start_trip(p: Array[Vector2i], kerb_end: bool, instant := false) -> void:
	path = p
	goal = p[p.size() - 1] if not p.is_empty() else cell
	park_at_end = kerb_end
	if not p.is_empty():
		_face(game.cell_to_world(p[0]))
	if instant:
		_fade = 1.0
		scale = Vector3.ONE


func _process(_delta: float) -> void:
	pass  # driven by traffic.gd


func advance(dt: float) -> void:
	_fade = move_toward(_fade, 0.0 if leaving else 1.0, dt / 0.6)
	scale = Vector3.ONE * maxf(_fade, 0.01)
	if leaving:
		if _fade <= 0.0:
			done = true
		return
	var want_side: float = D.CAR_KERB_SHIFT if st != St.DRIVING else 0.0
	_side = move_toward(_side, want_side, dt * 2.0)
	model.position.x = _side  # local +X: the kerb side of the lane (keep right)
	match st:
		St.PARKED:
			_park_left -= dt
			if _park_left <= 0.0:
				leaving = true
			return
		St.YIELDING:
			_yield_left -= dt
			if mgr.emergency_near(self):
				_yield_left = D.CAR_YIELD_HOLD
			if _yield_left <= 0.0:
				st = St.DRIVING
			return
	if mgr.emergency_near(self):
		st = St.YIELDING
		_yield_left = D.CAR_YIELD_HOLD
		stepping_to = Vector2i(-1, -1)
		return
	if path.is_empty():
		_arrive()
		return
	if _side > 0.05:
		return  # back out into the lane first
	var next: Vector2i = path[0]
	if next != stepping_to and game.pedestrians and game.pedestrians.walker_on(next):
		return  # someone on the zebra
	if _move_along(dt):
		_arrive()
		return
	if blocked_for > D.CAR_GIVE_UP:
		leaving = true


func _arrive() -> void:
	if park_at_end:
		st = St.PARKED
		_park_left = mgr.rng.randf_range(2.0, 5.0)
		mgr.driver_gets_out(self)
	else:
		leaving = true


func on_sim_tick() -> void:
	if st == St.DRIVING and not leaving:
		_check_route_ahead()
		if not path.is_empty() and not passable(path[0]) and path[0] != stepping_to:
			leaving = true  # nowhere to go: turns off out of view
