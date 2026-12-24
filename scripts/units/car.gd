extends "res://scripts/units/mobile_unit.gd"
## Ambient car (see traffic.gd). Drives a trip on the roads keeping its lane, stops for
## people on a zebra, pulls onto the kerb for emergency vehicles with their beacons on,
## and never squeezes through other traffic (it re-routes, and parks up if stuck).
## Cars never pop in or out: a trip starts by backing out of a garage, pulling away
## from the kerb or driving in over the map edge, and ends by driving into a garage,
## parking at the kerb (the car stays there; the driver walks off) or driving off the map.
## A trip may also end in a parking lot at the shops (traffic.gd): the car turns in, noses
## into its spot, stays a while, then backs out and drives on.
## Not selectable and not part of any mission count.

const HeadlightsScript = preload("res://scripts/fx/headlights.gd")
const BeaconsScript = preload("res://scripts/fx/beacons.gd")

## GLIDE: scripted move off the tile grid (in/out of a garage, over the map edge).
## WORKING: a tow truck at a crash, hooking up a wreck.
enum St { DRIVING, YIELDING, PARKED, GLIDE, WORKING }

const TOW_BAR_WIDTH := 0.07   # u
const TOW_BUMPER := Vector3(0.0, 0.25, -0.9)  # where the bar holds a car, in that car's model space

var mgr: Node
var st: int = St.DRIVING
var model_name := "car_sedan"
var body_mat: Material
var light_bar: Node3D = null # tow truck: amber beacons, on toward a crash and while hooking up
var headlights: Node3D       # beams: switched by traffic.gd for cars on screen at night
## How the trip ends: "kerb", "garage", "exit", "lot" (at a parking lot's mouth, then
## "spot": into the spot), or "lot_out" (backing out of a spot, out to the lane).
var end_kind := "exit"
var garage: Dictionary = {}  # traffic.gd garage entry when end_kind == "garage"
var done := false            # gone (inside a garage / off the map): traffic.gd frees it
var glide: Array = []        # world points still to pass in St.GLIDE
var glide_back := false      # reversing (nose points away from the way it moves)
var glide_then := ""         # after the glide: "drive" on along `path`, or "gone"
var glide_door: Node3D = null  # garage door this glide goes through (waits for it to roll up)
var service := false         # tow truck: not ambient traffic (not counted, never parks)
var tow_wreck: Node3D = null # crash (wreck.gd) this tow truck is for, and which car of it
var tow_k := -1
var tow_goals := {}          # road tiles next to that car
var lot_k := -1                    # parking lot (grid.park_lots index) it is in or heading to
var lot_spot := Vector2i(-1, -1)   # its spot there
var park_left := 0.0               # parked in a lot: seconds until it leaves
var burning := false               # on fire in its spot (car_fire.gd): never drives again
var towed: Node3D = null      # tow truck: the wrecked car's model on its boom, and that car's size id
var towed_id := ""
var _tow_bar: MeshInstance3D = null  # from the hook to its front bumper
var towed_length := 0.0       # what it adds to the truck's length (u)
var _towed_yaw := 0.0         # its heading (world)
var _hook_at := Vector2.ZERO  # where the boom's hook was when it was last pulled along
var _work_left := 0.0
var _side := 0.0             # sideways shift toward the kerb (m), on the model
var _back := 0.0             # shift backwards (m), on the model
var _yield_left := 0.0


func _init() -> void:
	kind = Kind.CAR
	speed = D.CAR_SPEED


func _make_model() -> Node3D:
	return UnitKit.make(model_name, body_mat)


func size_id() -> String:
	return model_name


func body_length() -> float:
	return super() + towed_length


## The truck alone: the car on its boom swings round the hook, not with the body.
func _middle() -> float:
	return maxf(D.vehicle_size(size_id())[0] * 0.5 - D.VEHICLE_NOSE, 0.0)


## Tow truck: takes the wrecked car model `m` (D.VEHICLE_SIZE key `id`) on its boom, in line
## behind the truck.
func hook_up(m: Node3D, id: String) -> void:
	m.top_level = false
	if m.get_parent():
		m.get_parent().remove_child(m)
	model.add_child(m)
	_tow_bar = MeshInstance3D.new()
	var bar := BoxMesh.new()
	bar.size = Vector3(TOW_BAR_WIDTH, TOW_BAR_WIDTH, 1.0)
	_tow_bar.mesh = bar
	_tow_bar.material_override = game.make_mat(Color(0.1, 0.1, 0.11))
	model.add_child(_tow_bar)
	towed = m
	towed_id = id
	towed_length = D.TOW_GAP + D.vehicle_size(id)[0]
	_towed_yaw = rotation.y + model.rotation.y
	_hook_at = _hook_point()
	_place_towed()


## The boom's hook on the ground plane. It moves with the body, not with the node.
func _hook_point() -> Vector2:
	var at := model.global_position
	return Vector2(at.x, at.z) + _behind(rotation.y + model.rotation.y) * D.tow_hook().z


## Pull the towed car along to where the hook is now: its rear wheels roll after the hook, so it
## lags into a turn and straightens out after it.
func _pull_towed() -> void:
	var truck_yaw := rotation.y + model.rotation.y
	var hook := _hook_point()
	var yaw := trailing_yaw(_towed_yaw, hook - _hook_at, D.tow_axle(towed_id))
	_hook_at = hook
	_towed_yaw = truck_yaw + clampf(wrapf(yaw - truck_yaw, -PI, PI), -D.TOW_MAX_TURN, D.TOW_MAX_TURN)
	_place_towed()


## Heading of something towed at `yaw` once its hitch has moved by `moved` in a straight line, its axle
## `length` behind the hitch. The exact solution, so the size of the steps makes no difference.
static func trailing_yaw(yaw: float, moved: Vector2, length: float) -> float:
	if moved.length() < 0.00001:
		return yaw
	var way := atan2(-moved.x, -moved.y)
	var off := wrapf(yaw - way, -PI, PI)
	return way + 2.0 * atan(tan(off * 0.5) * exp(-moved.length() / length))


## The towed car stands on the road: it does not dip and lean with the truck's body.
func _place_towed() -> void:
	var yaw := rotation.y + model.rotation.y
	var at := model.global_position
	at.y = global_position.y
	towed.global_transform = Transform3D(Basis(Vector3.UP, yaw), at) * D.tow_place(towed_id, wrapf(_towed_yaw - yaw, -PI, PI))
	var hook: Vector3 = model.global_transform * D.tow_hook()
	var bumper: Vector3 = towed.global_transform * TOW_BUMPER
	_tow_bar.global_transform = Transform3D(Basis.looking_at(bumper - hook).scaled_local(
		Vector3(1.0, 1.0, hook.distance_to(bumper))), (hook + bumper) * 0.5)


func _setup_extra() -> void:
	label.visible = false
	headlights = HeadlightsScript.new()
	model.add_child(headlights)  # on the model: shifts with it onto the kerb
	headlights.setup(model as MeshInstance3D, null)
	headlights.visible = false
	if model_name == "tow_truck":
		light_bar = BeaconsScript.new()
		light_bar.setup(model, "tow_truck")
		light_bar.active = false


func drives() -> bool:
	return true


## A tow truck has a job to do: held up for D.LIT_QUEUE_TIME it gets past, where a car would park up.
func can_squeeze() -> bool:
	return service and blocked_for >= D.LIT_QUEUE_TIME


func _on_grid_path() -> bool:
	return st == St.DRIVING


## Cars (tow trucks too) never drive the wrong way down a one-way street.
func may_go_wrong_way() -> bool:
	return false


## Holds its road tile while driving, while gliding out onto it (cell = that tile),
## while still on it turning into a garage or easing off over the map edge, and while
## it is still easing over to the kerb to park: nobody drives into a car that stands
## across the lane.
func in_traffic() -> bool:
	match st:
		St.DRIVING, St.WORKING:
			return true
		St.GLIDE:
			# (a tow truck leaving the map: until the car behind it is off the road too)
			return glide_then == "drive" or towed_length > 0.0 or game.world_to_cell(position) == cell
		St.PARKED:
			return lot_k < 0 and _side < D.CAR_PARK_SHIFT - 0.05  # (in a lot: its own spot)
	return false


## On the move (not parked at the kerb).
func moving() -> bool:
	return st != St.PARKED and not done


## Re-routes (fire ahead, a one-way street) keep to the lanes too (traffic.car_path); a tow truck's go past
## whoever stands in the road.
func _route(goals: Dictionary) -> Array[Vector2i]:
	if service:
		return mgr.tow_path(self, goals, passable if _keep_off.is_empty() else _open_way, end_kind, not _keep_off.is_empty())
	return mgr.car_path(cell, goals, passable)


func passable(c: Vector2i) -> bool:
	return (game.grid.is_street(c) or game.grid.park_set.has(c)) and not mgr.fire_near(c) \
		and not game.grid.blocked_set.has(c) and not game.grid.flood_set.has(c)


## In a parking lot (or turning in): the route through it is fixed, no re-routing.
func _check_route_ahead() -> void:
	if end_kind == "spot" or end_kind == "lot_out":
		return
	super()


func display_name() -> String:
	return tr("unit.car")


## Drive `p` (tiles after the current one), ending as end_kind says.
func start_trip(p: Array[Vector2i], how: String, g := {}) -> void:
	path = p
	goal = p[p.size() - 1] if not p.is_empty() else cell
	end_kind = how
	garage = g
	blocked_for = 0.0
	if st != St.GLIDE:
		var was_driving := st == St.DRIVING
		st = St.DRIVING
		if not p.is_empty() and _side < 0.05:
			_face(game.cell_to_world(p[0]))
			# Standing on the road and turned to the new way: the body now lies behind it
			# down that way, so the tail holds those tiles instead of the ones it came from.
			var fwd: Vector2i = p[0] - cell
			if was_driving and absi(fwd.x) + absi(fwd.y) == 1 and game.grid.is_street(cell):
				reset_trail(fwd)


## Parked at the kerb of road tile c, facing along its lane (no driver: spawned so). Not
## `kerb`: in a parking lot spot, facing `lane_dir` (nose in), in the middle of it.
func park_now(c: Vector2i, lane_dir: Vector2i, kerb := true) -> void:
	cell = c
	position = game.cell_to_world(c)
	_face(position + Vector3(lane_dir.x, 0, lane_dir.y))
	st = St.PARKED
	_side = D.CAR_PARK_SHIFT if kerb else 0.0
	_back = 0.0 if kerb else D.LOT_PARK_BACK
	snap_model()
	_place_body(_side, _back)
	if kerb:
		reset_trail(lane_dir)
	else:
		trail.clear()  # nose in, in its own spot


## Pull in at the kerb of this tile, facing along its lane (never left standing the
## way it turned in).
func park_here() -> void:
	path.clear()
	st = St.PARKED
	var ld: Vector2i = mgr.lane_dir(cell)
	_face(position + Vector3(ld.x, 0, ld.y))


## Move through world points `pts` off the grid, then "drive" on or be "gone".
## Through a garage `door`: it rolls up first.
func start_glide(pts: Array, backwards: bool, then: String, door: Node3D = null) -> void:
	st = St.GLIDE
	glide = pts
	glide_back = backwards
	glide_then = then
	glide_door = door
	if then == "drive":
		reset_trail(mgr.lane_dir(cell))  # coming onto the lane: its body's room is held already


func _process(_delta: float) -> void:
	pass  # driven by traffic.gd


func advance(dt: float) -> void:
	if done:
		return
	if light_bar:
		light_bar.active = service and (st == St.WORKING or (end_kind == "tow" and is_instance_valid(tow_wreck)))
		light_bar.flash()
	var want_side := 0.0
	if st == St.YIELDING:
		# Onto the kerb, unless a car is parked there: then it waits in its lane.
		want_side = 0.0 if mgr.parked_ahead(self) else D.CAR_KERB_SHIFT
	elif st == St.PARKED and lot_k < 0:
		want_side = D.CAR_PARK_SHIFT
	elif st == St.DRIVING and mgr.parked_ahead(self):
		want_side = -D.CAR_PASS_SHIFT  # toward the centre line, round a parked car
	_side = move_toward(_side, want_side, dt * 2.0)
	# In a lot spot it stops a little short of the end (clear of the shop's awning).
	_back = move_toward(_back, D.LOT_PARK_BACK if st == St.PARKED and lot_k >= 0 else 0.0, dt * 1.0)
	_drive(dt)
	# The body follows once the node has moved (and maybe turned) this frame.
	_steer_model(dt)
	_place_body(_side, _back)  # body +X: the kerb side of the lane (keep right)
	motion.follow(model, dt, st == St.DRIVING or st == St.YIELDING)
	if towed != null:
		_pull_towed()


func _drive(dt: float) -> void:
	match st:
		St.PARKED:
			if lot_k >= 0 and not burning:
				park_left -= dt
				if park_left <= 0.0:
					mgr.leave_lot(self)
			return
		St.GLIDE:
			_glide_step(dt)
			return
		St.WORKING:
			_work_left -= dt
			if _work_left <= 0.0:
				if is_instance_valid(tow_wreck):
					tow_wreck.hook(tow_k, self)
				tow_wreck = null
				st = St.DRIVING
				mgr.plan_exit(self)
			return
		St.YIELDING:
			_yield_left -= dt
			if mgr.emergency_near(self):
				_yield_left = D.CAR_YIELD_HOLD
			# Back into the lane once nobody is passing on it. A vehicle parked there or a crew at work may
			# not leave: a tow truck waits only so long for those.
			if _yield_left <= 0.0 and (lane_free() or (service and _yield_left <= -D.LIT_QUEUE_TIME)):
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
	if _walker_ahead():
		return  # someone crossing: wait before the junction, not turned inside it
	if _move_along(dt):
		_arrive()
		return
	if blocked_for > D.CAR_GIVE_UP:
		mgr.stuck(self)


func _glide_step(dt: float) -> void:
	if glide_door != null:
		glide_door.want()
		if not glide_door.is_open():
			return
		if glide.is_empty():
			glide_door = null  # through: it rolls down D.DOOR_HOLD after
	if glide.is_empty():
		if glide_then == "gone":
			done = true
		else:
			st = St.DRIVING
			if not path.is_empty():
				_face(game.cell_to_world(path[0]))
				reset_trail(path[0] - cell)  # on the road now: the body lies behind it
		return
	var target: Vector3 = glide[0]
	if glide_back and glide.size() == 1 and glide_then == "drive" and not path.is_empty():
		# Last stretch out onto the road: it steers while reversing, so the body comes round
		# to point down its lane with the tail on the lane behind (held, see start_glide),
		# never across the far lane.
		var t := clampf(1.0 - position.distance_to(target) / game.tile_size, 0.0, 1.0)
		var away := position - target
		var lane: Vector3 = game.cell_to_world(path[0]) - target
		var yaw := lerp_angle(atan2(-away.x, -away.z), atan2(-lane.x, -lane.z), t)
		_face(position + Vector3(-sin(yaw), 0.0, -cos(yaw)))
	elif glide_back:
		_face(position - (target - position))
	else:
		_face(target)
	position = position.move_toward(target, D.CAR_SPEED * D.CAR_GLIDE_PACE * game.tile_size * dt)
	if position.distance_to(target) < 0.03:
		glide.remove_at(0)


func _arrive() -> void:
	match end_kind:
		"lot":
			if not mgr.enter_lot(self):
				mgr._leave_lot_queue(self)
				mgr.new_goal(self)  # someone moving in the lot, or the spot went: drive on
		"spot":
			mgr.parked_in_lot(self)
		"lot_out":
			mgr.left_lot(self)
		"kerb":
			if mgr.can_park(self, cell):
				park_here()
				stepping_to = Vector2i(-1, -1)
				mgr.driver_gets_out(self)
			else:
				mgr.new_goal(self)
		"garage":
			if mgr.garage_busy(garage):
				mgr.new_goal(self)  # someone is going in or out there: drive on somewhere else
				return
			garage.user = self
			start_glide(garage.pts.duplicate(), false, "gone", garage.get("door"))
			stepping_to = Vector2i(-1, -1)
		"crash":  # sent into a fallen tree (traffic.send_into_tree): it hits it here
			stepping_to = Vector2i(-1, -1)
			mgr.crashed_into_tree(self)
		"tow":
			if not is_instance_valid(tow_wreck):
				mgr.plan_exit(self)
				return
			# Back to the wreck: the boom swings over it and lifts it by the front.
			_face(position - (game.cell_to_world(tow_wreck.tile_of(tow_k)) - position))
			st = St.WORKING
			_work_left = D.TOW_HOOK_TIME
			stepping_to = Vector2i(-1, -1)
		_:
			start_glide([mgr.off_map_point(cell, body_length())], false, "gone")
			stepping_to = Vector2i(-1, -1)


## Reversed out of the spot and over its apron onto the aisle: drive on forwards.
func _entered_cell() -> void:
	if backing == 2 and not game.grid.spot_front.has(cell) and not game.grid.apron_of.has(cell):
		backing = 0


func on_sim_tick() -> void:
	if st == St.DRIVING:
		_check_route_ahead()
		if not path.is_empty() and not passable(path[0]) and path[0] != stepping_to:
			mgr.stuck(self)  # fire ahead and no way round


## Someone is crossing the next tile, or the tile just past the junction ahead: the car
## waits at its line, facing along its lane, instead of turning in and stopping inside. At a light the
## line is before the zebra: it stays off that too, or it would stand there through the walkers' green.
## Already rolling onto the zebra it goes on: it would stop halfway, maybe in a turn.
func _walker_ahead() -> bool:
	var peds = game.pedestrians
	if peds == null:
		return false
	var tl = game.traffic_lights
	for i in path.size():
		var c: Vector2i = path[i]
		if not (i == 0 and c == stepping_to) and peds.walker_on(c):
			return true
		if tl == null or not (tl.group_at.has(c) or i == 0 and c != stepping_to and tl.approach.has(c)):
			return false
	return false
