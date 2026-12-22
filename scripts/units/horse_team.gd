extends Node3D
## The two horses in front of the horse carriage: kit parts (tools/blender/make_units_kit.py horse_*)
## hung on their joints and moved in code. The legs follow the distance covered, so the hooves keep
## pace with the ground: a walk when slow, a gallop when fast; hoof_down tells when one lands. Standing they nod and swish their
## tails; near flames they toss their heads and paw the ground.
## The node sits on the carriage's front axle and turns with it.

signal hoof_down

const UnitKit = preload("res://scripts/world/unit_kit.gd")

const AXLE_Z := 0.98                 # front axle of the carriage, in engine space
const HORSE_X := 0.27                # each horse's distance from the pole
const HORSE_Z := 0.06                # middle of a horse, in engine space
const COATS := [Color(0.36, 0.19, 0.1), Color(0.62, 0.6, 0.57)]  # a bay and a grey
const HEAD_AT := Vector3(0.0, 0.88, -0.38)
const TAIL_AT := Vector3(0.0, 0.93, 0.47)
const LEG_X := 0.095
const LEG_Y := 0.66
const LEG_Z := [-0.28, 0.33]         # front and hind legs
const KNEE_Y := -0.33
const WALK_STRIDE := 1.1             # u covered per leg cycle
const GALLOP_STRIDE := 2.3
const GALLOP_FROM := 2.4             # u/s
## Phase of each leg [front left, front right, hind left, hind right] (share of a cycle). At a gallop the
## hind feet land, then the front ones, then all four are in the air.
const WALK_GAIT := [0.25, 0.75, 0.0, 0.5]
const GALLOP_GAIT := [0.54, 0.68, 0.87, 1.0]
const LANDS_AT := 0.25               # a leg's phase when it is furthest forward: the hoof comes down

var horses: Array = []   # per horse: {root, body, head, tail, legs: [[thigh, shin] * 4], lag}
var phase := 0.0
var _t := 0.0


func _init() -> void:
	position.z = AXLE_Z
	for k in 2:
		horses.append(_horse(k))


func _horse(k: int) -> Dictionary:
	var coat := StandardMaterial3D.new()
	coat.albedo_color = COATS[k]
	coat.roughness = 0.6
	var top := Node3D.new()
	top.position = Vector3(HORSE_X * (-1.0 if k == 0 else 1.0), 0.0, HORSE_Z - AXLE_Z)
	add_child(top)
	var body := UnitKit.make("horse_body", coat)
	top.add_child(body)
	var head := UnitKit.make("horse_head", coat)
	head.position = HEAD_AT
	body.add_child(head)
	var tail := UnitKit.make("horse_tail", coat)
	tail.position = TAIL_AT
	body.add_child(tail)
	var legs := []
	for z in LEG_Z:
		for s in [-1.0, 1.0]:
			var thigh := UnitKit.make("horse_thigh", coat)
			thigh.position = Vector3(s * LEG_X, LEG_Y, z)
			body.add_child(thigh)
			var shin := UnitKit.make("horse_shin", coat)
			shin.position.y = KNEE_Y
			thigh.add_child(shin)
			legs.append([thigh, shin])
	return {"root": top, "body": body, "head": head, "tail": tail, "legs": legs, "lag": k * 0.17}


## Move the team on by `dt` seconds at `speed` u/s (backwards: negative); `steer`: front axle angle
## (radians), `nervous`: flames are close.
func step(dt: float, speed: float, steer: float, nervous: bool) -> void:
	_t += dt
	rotation.y = lerp_angle(rotation.y, steer * 0.6, 1.0 - exp(-6.0 * dt))
	var fast := clampf((absf(speed) - 1.2) / (GALLOP_FROM - 1.2), 0.0, 1.0)
	var was := phase
	phase += speed * dt / lerpf(WALK_STRIDE, GALLOP_STRIDE, fast)
	if speed != 0.0:
		_report_hooves(was, phase, fast)
	phase = fposmod(phase, 1.0)
	var going := clampf(absf(speed) / 0.4, 0.0, 1.0)
	var blend := 1.0 - exp(-12.0 * dt)
	for h in horses:
		_pose(h, phase + float(h.lag), going, fast, nervous, blend)


## hoof_down for every hoof that lands while the cycle runs from `a` to `b`.
func _report_hooves(a: float, b: float, fast: float) -> void:
	for h in horses:
		for k in 4:
			var at := float(h.lag) + lerpf(WALK_GAIT[k], GALLOP_GAIT[k], fast) - LANDS_AT
			if floorf(a + at) != floorf(b + at):
				hoof_down.emit()


func _pose(h: Dictionary, ph: float, going: float, fast: float, nervous: bool, blend: float) -> void:
	var t: float = _t + float(h.lag) * 9.0
	for k in 4:
		var a := TAU * (ph + lerpf(WALK_GAIT[k], GALLOP_GAIT[k], fast))
		var swing := sin(a) * lerpf(0.38, 0.75, fast) * going
		var bend := -maxf(0.0, cos(a)) * lerpf(0.6, 1.25, fast) * going  # the knee folds while the leg comes forward
		if nervous and going < 0.1 and k == (0 if float(h.lag) == 0.0 else 1):
			var paw := maxf(0.0, sin(t * 7.0))
			swing = 0.5 * paw
			bend = -0.9 * paw
		var leg: Array = h.legs[k]
		leg[0].rotation.x = lerpf(leg[0].rotation.x, swing, blend)
		leg[1].rotation.x = lerpf(leg[1].rotation.x, bend, blend)
	var beat := sin(TAU * ph)
	var body: Node3D = h.body
	body.position.y = lerpf(body.position.y, absf(beat) * lerpf(0.015, 0.07, fast) * going, blend)
	body.rotation.x = lerpf(body.rotation.x, beat * 0.07 * fast * going, blend)
	var nod := beat * lerpf(0.06, 0.14, fast) * going + (1.0 - going) * 0.05 * sin(t * 0.9) - 0.25 * fast * going
	var shake := (1.0 - going) * 0.18 * sin(t * 0.5) * maxf(0.0, sin(t * 0.23))
	if nervous:
		nod += 0.3 * sin(t * 6.0)
		shake += 0.2 * sin(t * 4.3)
	h.head.rotation.x = lerpf(h.head.rotation.x, nod, blend)
	h.head.rotation.y = lerpf(h.head.rotation.y, shake, blend)
	h.tail.rotation.x = lerpf(h.tail.rotation.x, -0.7 * fast * going, blend)
	h.tail.rotation.z = lerpf(h.tail.rotation.z, 0.25 * sin(t * (1.7 + 5.0 * fast)), blend)
