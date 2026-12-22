extends RefCounted
## Small motion of a driving vehicle, read off how its model moves: the wheels roll and steer, the
## body dips when braking and leans out of a curve, brake and reversing lights follow. The wheels
## and lights live in the model's shaders (vehicle.gdshaderinc, vehicle_lights.gdshader) as
## per-instance parameters, so this costs no nodes or draw calls.

const LEAN_MAX := 0.035       # radians, pitch and roll
const DIP_MAX := 0.05         # u the nose may dip: a long vehicle pitches less, or its arches would meet the tyres
const PITCH_PER_SPEED := 0.007   # radians per u/s the vehicle has just lost or gained
const ROLL_PER_PULL := 0.0025    # radians per u/s2 of sideways pull
const SPEED_LAG := 4.0        # 1/s: how fast the smoothed speed follows the real one
const SPRING := 70.0          # the body on its springs ...
const DAMPING := 10.0         # ... a little rebound, then still
const STEER_MAX := 0.5        # radians
const STEER_RATE := 5.0       # 1/s: how fast the front wheels follow
const WHEELBASE := 0.6        # share of the vehicle's length
const STILL := 0.05           # u/s: slower counts as standing
const BRAKE_HOLD := 0.4       # s the brake lights stay on after slowing down
const MAX_STEP := 0.1         # s: longer steps (tests, a stalled frame) skip the springs
const JUMP := 3.0             # u in one step: placed there, not driven

var travel := 0.0      # distance driven, backwards counts down (u)
var steer := 0.0       # front wheels (radians, left positive)
var pitch := 0.0       # nose up positive (radians)
var roll := 0.0        # right side up positive (radians)
var raised := 0.0      # u the whole model stands above the ground plane (a floor under it)
var braking := false
var reversing := false

var _speed := 0.0      # smoothed forward speed (u/s)
var _pitch_v := 0.0
var _roll_v := 0.0
var _brake_left := 0.0
var _at := Vector3.INF
var _yaw := 0.0
var _length := 0.0
var _mid := 0.0        # z of the body's middle: it leans about this
var _sent := {}        # parameter -> value last given to the model


## Follow `model` over the last `dt` seconds. Call it each step once the model has been placed;
## `waiting`: it is under way, so standing still means standing on the brake.
func follow(model: MeshInstance3D, dt: float, waiting: bool) -> void:
	if dt <= 0.0 or not model.is_inside_tree():
		return
	if _length == 0.0:
		var box := model.mesh.get_aabb()
		_length = box.size.z
		_mid = box.get_center().z
	var yaw: float = (model.get_parent() as Node3D).global_rotation.y + model.rotation.y
	var at := model.global_position
	at.y = 0.0
	var moved := at - _at if _at != Vector3.INF else Vector3.ZERO
	var turned := wrapf(yaw - _yaw, -PI, PI) if _at != Vector3.INF else 0.0
	_at = at
	_yaw = yaw
	if moved.length() > JUMP:
		_speed = 0.0
		moved = Vector3.ZERO
		turned = 0.0
	var ahead := moved.dot(Vector3(-sin(yaw), 0.0, -cos(yaw)))
	travel += ahead
	_drive(ahead / dt, turned / dt, dt, waiting)
	model.rotation.x = pitch
	model.rotation.z = roll
	var lift := _mid * sin(pitch)  # lean about the middle, not about the origin near the nose
	model.position.y = lift + raised
	_send(model, "lean", Vector3(pitch, roll, lift))
	_send(model, "wheel_travel", travel)
	_send(model, "wheel_steer", steer)
	_send(model, "brake", 1.0 if braking else 0.0)
	_send(model, "reverse", 1.0 if reversing else 0.0)


## Update the state for forward speed `v` (u/s) and turning rate `w` (rad/s, left positive).
func _drive(v: float, w: float, dt: float, waiting: bool) -> void:
	var still := absf(v) < STILL
	reversing = v < -STILL
	var lost := _speed - v if _speed >= 0.0 else v - _speed  # speed lost against a moment ago
	if lost > 0.5:
		_brake_left = BRAKE_HOLD
	else:
		_brake_left = maxf(0.0, _brake_left - dt)
	braking = _brake_left > 0.0 or (still and waiting)
	if not still:
		var want := clampf(atan(_length * WHEELBASE * w / v), -STEER_MAX, STEER_MAX)
		steer = lerpf(steer, want, 1.0 - exp(-STEER_RATE * dt))
	var most := minf(LEAN_MAX, DIP_MAX / maxf(_length * 0.5, 0.1))
	var want_pitch := clampf((v - _speed) * PITCH_PER_SPEED, -most, most)
	var want_roll := clampf(-v * w * ROLL_PER_PULL, -LEAN_MAX, LEAN_MAX)
	_speed = lerpf(_speed, v, 1.0 - exp(-SPEED_LAG * dt))
	if dt > MAX_STEP:
		pitch = 0.0
		roll = 0.0
		_pitch_v = 0.0
		_roll_v = 0.0
		return
	_pitch_v += ((want_pitch - pitch) * SPRING - _pitch_v * DAMPING) * dt
	_roll_v += ((want_roll - roll) * SPRING - _roll_v * DAMPING) * dt
	pitch = _settle(pitch + _pitch_v * dt, _pitch_v, want_pitch)
	roll = _settle(roll + _roll_v * dt, _roll_v, want_roll)


## A body all but still and level is level: a parked vehicle then changes nothing any more.
func _settle(a: float, speed: float, want: float) -> float:
	return 0.0 if absf(want) < 0.0001 and absf(a) < 0.0002 and absf(speed) < 0.001 else a


func _send(model: MeshInstance3D, key: String, value: Variant) -> void:
	if _sent.get(key) != value:
		_sent[key] = value
		model.set_instance_shader_parameter(key, value)
