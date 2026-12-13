extends Node3D
## The ladder truck's moving parts and their animation (PLAN.md P12). Added to the truck's kit model
## ("ladder", the folded truck); it builds the other kit models around the pivots the kit places
## them at (tools/blender/make_units_kit.py, "Ladder truck (DLK)"):
##   4 outrigger beams that slide out sideways, each with a jack leg that drops out of its end
##   the turntable (turns freely, 360 degrees and more) with the control stand and the hinge
##   the lifting ram (cylinder + rod, aimed at each other every frame)
##   three telescoping ladder sections on the hinge (elevation), sliding out of each other
##   the rescue basket on the ladder tip: it stays level, its rails fold flat for travel, and its
##   one front flap folds down to a bridge
## Poses are set directly (set_beams ... set_flap) or by timed moves, which play one step after
## the other, each channel at its own gentle speed:
##   deploy()   beams out -> legs down -> basket unfolds and the ladder lifts to READY_ELEV
##   stow()     flap shut -> ladder retracts and lifts clear -> turntable back to the travelling
##              heading -> ladder down on its cradle, basket folds -> legs up -> beams in
##   move_to(turn, elevation, extension)   raise, then turn, then reach (only while deployed)
##   go_ground()      the crew's boarding pose: turn to the rear, ladder down to the ground behind
##                    the truck, flap open (signal ground_ready)
##   leave_ground()   flap shut, ladder back up (signal pose_reached)
##   spin(dir)        a full 360 degree turn (demo)
## advance(delta) drives it (the truck calls it from its own advance); signals tell the end of
## a sequence. The truck must not drive unless blocks_driving() is false.
## Angles are degrees: turn 0 = the ladder points forward over the cab, positive = clockwise
## seen from above (90 = to the truck's right, 180 = to the rear); elevation 0 = along the
## roof, positive = up. Lengths in the tables are metres of the real truck; 0.6 u per metre.

const D = preload("res://scripts/core/game_data.gd")
const UnitKit = preload("res://scripts/world/unit_kit.gd")

signal state_changed(state: int)
signal deployed
signal stowed
signal pose_reached   ## a timed move (move_to, spin, leave_ground) arrived
signal ground_ready   ## go_ground() finished: ladder on the ground, flap open

enum St { STOWED, DEPLOYING, DEPLOYED, STOWING }

const U := 0.6                  # game units per metre
const NOSE := 0.95
const LEN := 10.5
const HALF_W := 1.15            # body half width
const AXIS_A := 2.0             # turntable axis, from the tail
const TT_H := 2.4               # top of the fixed ring: the turntable's pivot height
const HINGE_H := 3.1            # ladder hinge height
const PACK := 6.4               # one section's length (all three folded)
const OFF := 3.8                # how far each further section slides out (fully extended: PACK + 2 * OFF = 14 m)
const ROOF_H := 2.35            # body roof (the rear roof the lowered ladder must clear)
const SECT_THICK := 0.6         # the outer section, which is the one that must clear the roof
const BEAM_A := [0.9, 6.1]      # outrigger beams, from the tail
const BEAM_H := 0.82            # beam pivot height
const LEG_TOP := 0.7            # top of the jack leg
const LEG_IN := 0.25            # the leg stands this far inside the end plate
const OUT_L := 2.2              # leg centre from the centre line, out
const LEG_RAISE := 0.45         # the pad hangs this high while the legs are up
const BEAM_TRAVEL := OUT_L - HALF_W + LEG_IN
const PAD_HALF := 0.3
const FLOOR := 0.35             # ladder axis above the basket floor's underside
const BASKET_A := AXIS_A + PACK # basket pivot: under the folded ladder tip
const RAILS_UP := 0.4           # the rails' pivot above the basket's
const RAILS_MID := 0.8          # ... and its distance behind the front edge, along the basket
const BASKET_MID := 0.8         # the basket's middle, along it from the ladder tip
const FLAP_A := 1.35            # the flap's hinge, along the basket
const FOLD := 0.15              # the rails' height scale when folded flat
const RAM_BASE_A := AXIS_A + 1.3   # lifting ram: anchor on the turntable
const RAM_BASE_H := 2.52
const RAM_TOP_U := 2.6          # ... and on the ladder: along it and below its axis
const RAM_TOP_BELOW := 0.3
const RAM_BODY_LEN := 0.9       # ram cylinder / rod models' lengths (see the kit)
const RAM_ROD_LEN := 1.0

const ELEV_MAX := 75.0
const ELEV_GROUND_MIN := -30.0  # lowest the ladder goes, and only behind the truck
const READY_ELEV := 20.0        # where deploy() leaves the ladder, clear of the cab at any heading
const GROUND_CLEARANCE := 0.02  # the lowered ladder's underside stays this far over the rear roof

## Seconds-free speeds: units per second of each channel (beams, legs, unfold, flap, extension
## are 0..1; elevation and turn degrees). Gentle, so each step reads at game zoom.
const SPEEDS := {"beam": 0.5, "leg": 0.9, "unfold": 1.0, "flap": 1.2, "ext": 0.14, "elev": 10.0, "turn": 20.0}

var speed_scale := 1.0   ## 1.0 = the speeds above

var state: int = St.STOWED
var beam_e := 0.0     # 0 in, 1 out
var leg_d := 0.0      # 0 up, 1 down on the ground
var unfold := 0.0     # basket rails: 0 flat, 1 up
var flap := 0.0       # 0 shut, 1 folded down
var elev := 0.0
var ext := 0.0
var turn := 0.0

var beams: Array[Node3D] = []   # [front right, front left, rear right, rear left] (beam_slot)
var legs: Array[Node3D] = []    # the same order
var turntable: Node3D
var elev_node: Node3D
var sections: Array[Node3D] = []
var ram_body: Node3D
var ram_rod: Node3D
var basket: Node3D
var rails: Node3D
var flap_node: Node3D

var _steps: Array = []
var _cur: Dictionary = {}
var _goal := {}        # channel -> value of the step in progress


## Model-space point of truck metres (a from the tail, l across, h up).
static func pt(a: float, l: float, h: float) -> Vector3:
	return Vector3(l * U, h * U, -NOSE + (LEN - a) * U)


## Where child pivot c sits in the frame of parent pivot p (both metres: a, l, h).
static func rel(c: Vector3, p: Vector3) -> Vector3:
	return Vector3((c.y - p.y) * U, (c.z - p.z) * U, -(c.x - p.x) * U)


## Pivots of the kit models, in truck metres (a, l, h): the same points the kit places them at.
static func pivots() -> Dictionary:
	return {
		"ladder_beam": Vector3(BEAM_A[0], HALF_W, BEAM_H),
		"ladder_leg": Vector3(BEAM_A[0], HALF_W - LEG_IN, LEG_TOP),
		"ladder_turntable": Vector3(AXIS_A, 0.0, TT_H),
		"ladder_sec1": Vector3(AXIS_A, 0.0, HINGE_H),
		"ladder_sec2": Vector3(AXIS_A, 0.0, HINGE_H),
		"ladder_sec3": Vector3(AXIS_A, 0.0, HINGE_H),
		"ladder_basket": Vector3(BASKET_A, 0.0, HINGE_H - FLOOR),
		"ladder_rails": Vector3(BASKET_A + RAILS_MID, 0.0, HINGE_H - FLOOR + RAILS_UP),
		"ladder_flap": Vector3(BASKET_A + FLAP_A, 0.0, HINGE_H - FLOOR + RAILS_UP),
	}


## Free width (u) a parking place needs across the truck for the legs and pads (D.LADDER_OUTRIGGER_WIDTH).
static func outrigger_width() -> float:
	return 2.0 * (OUT_L + PAD_HALF) * U


## Ladder length (m) at extension e.
static func ladder_length(e: float) -> float:
	return PACK + 2.0 * OFF * clampf(e, 0.0, 1.0)


## The boarding pose behind the truck: {turn, elev, ext}. The ladder points to the rear and lies down so
## the basket floor is on the ground; the extension is the shortest that keeps the ladder's underside
## clear of the rear roof (a shorter ladder would have to dive through the tail).
static func ground_pose() -> Dictionary:
	var drop := HINGE_H - FLOOR
	for i in 101:
		var e := i / 100.0
		var l := ladder_length(e)
		if l <= drop:
			continue
		var a := asin(drop / l)
		var clear := HINGE_H - AXIS_A * tan(a) - 0.5 * SECT_THICK / cos(a)
		if clear >= ROOF_H + GROUND_CLEARANCE and rad_to_deg(a) <= -ELEV_GROUND_MIN:
			return {"turn": 180.0, "elev": -rad_to_deg(a), "ext": e}
	return {"turn": 180.0, "elev": -rad_to_deg(asin(drop / ladder_length(1.0))), "ext": 1.0}


## Horizontal distance (u) from the turntable axis to the middle of the basket on the ground, and
## from the truck's tail to there: how far behind the truck the crew boards.
static func ground_reach() -> float:
	var g := ground_pose()
	return (ladder_length(g.ext) * cos(deg_to_rad(g.elev)) + BASKET_MID) * U


## Distance (u) behind the truck's tail where the basket stands in the ground pose.
static func ground_behind_tail() -> float:
	return ground_reach() - AXIS_A * U


## Lowest elevation allowed at turn t: only behind the truck may the ladder point down.
static func elev_min(t: float) -> float:
	return ELEV_GROUND_MIN if absf(wrapf(t - 180.0, -180.0, 180.0)) <= 90.0 else 0.0


func setup(model: Node3D, accent: Material) -> void:
	model.add_child(self)
	var piv := pivots()
	for i in 2:
		for side in [1, -1]:
			var beam := _part("ladder_beam", accent)
			add_child(beam)
			beam.position = pt(BEAM_A[i], side * HALF_W, BEAM_H)
			if side < 0:
				beam.rotation.y = PI  # drawn for the right-hand side; the beam is symmetric along the truck
			beams.append(beam)
			var leg := _part("ladder_leg", accent)
			beam.add_child(leg)
			leg.position = rel(piv.ladder_leg, piv.ladder_beam)
			legs.append(leg)
	turntable = _part("ladder_turntable", accent)
	add_child(turntable)
	turntable.position = pt(AXIS_A, 0.0, TT_H)
	elev_node = Node3D.new()
	elev_node.name = "Elevation"
	turntable.add_child(elev_node)
	elev_node.position = rel(piv.ladder_sec1, piv.ladder_turntable)
	for k in 3:
		var s := _part("ladder_sec%d" % (k + 1), accent)
		elev_node.add_child(s)
		sections.append(s)
	ram_body = _part("ladder_ram_body", accent)
	ram_rod = _part("ladder_ram_rod", accent)
	turntable.add_child(ram_body)
	turntable.add_child(ram_rod)
	basket = _part("ladder_basket", accent)
	turntable.add_child(basket)
	rails = _part("ladder_rails", accent)
	basket.add_child(rails)
	rails.position = rel(piv.ladder_rails, piv.ladder_basket)
	flap_node = _part("ladder_flap", accent)
	rails.add_child(flap_node)
	flap_node.position = rel(piv.ladder_flap, piv.ladder_rails)
	_apply()


func _part(model_name: String, accent: Material) -> MeshInstance3D:
	var mi := UnitKit.make(model_name, accent)
	mi.name = model_name.trim_prefix("ladder_").capitalize().replace(" ", "")
	return mi


# ---------------------------------------------------------------- pose

func set_beams(v: float) -> void:
	beam_e = clampf(v, 0.0, 1.0)
	_apply()


func set_legs(v: float) -> void:
	leg_d = clampf(v, 0.0, 1.0)
	_apply()


func set_basket_open(v: float) -> void:
	unfold = clampf(v, 0.0, 1.0)
	_apply()


func set_flap(v: float) -> void:
	flap = clampf(v, 0.0, 1.0)
	_apply()


## Turntable heading in degrees, any value (360 degrees and more are fine); see the note on top.
func set_turn(deg: float) -> void:
	turn = deg
	elev = maxf(elev, elev_min(turn))
	_apply()


## Ladder elevation in degrees, limited to ELEV_MAX and (behind the truck only) ELEV_GROUND_MIN.
func set_elevation(deg: float) -> void:
	elev = clampf(deg, elev_min(turn), ELEV_MAX)
	_apply()


## Ladder extension, 0 = folded (6.4 m) .. 1 = fully out (14 m).
func set_extension(v: float) -> void:
	ext = clampf(v, 0.0, 1.0)
	_apply()


## Every channel at once, instantly: the folded travelling pose or the fully deployed one.
func set_pose_folded() -> void:
	_cancel()
	beam_e = 0.0
	leg_d = 0.0
	unfold = 0.0
	flap = 0.0
	elev = 0.0
	ext = 0.0
	turn = 0.0
	_set_state(St.STOWED)
	_apply()


func set_pose_deployed() -> void:
	_cancel()
	beam_e = 1.0
	leg_d = 1.0
	unfold = 1.0
	flap = 0.0
	elev = READY_ELEV
	ext = 0.0
	turn = 0.0
	_set_state(St.DEPLOYED)
	_apply()


func _apply() -> void:
	if turntable == null:
		return
	for i in beams.size():
		var side := 1.0 if i % 2 == 0 else -1.0  # right, left, right, left
		beams[i].position.x = side * (HALF_W + beam_e * BEAM_TRAVEL) * U
		legs[i].position.y = (LEG_TOP - BEAM_H) * U + (1.0 - leg_d) * LEG_RAISE * U
		legs[i].visible = beam_e >= 0.999
	turntable.rotation.y = -deg_to_rad(turn)
	elev_node.rotation.x = deg_to_rad(elev)
	for k in 3:
		sections[k].position.z = -k * OFF * ext * U
	rails.scale.y = lerpf(FOLD, 1.0, unfold)
	flap_node.rotation.x = -deg_to_rad(90.0 * flap)
	var hinge: Vector3 = elev_node.position
	var l := ladder_length(ext)
	var tip := hinge + Vector3(0.0, l * sin(deg_to_rad(elev)) * U, -l * cos(deg_to_rad(elev)) * U)
	basket.position = tip + Vector3(0.0, -FLOOR * U, 0.0)  # level: no pitch, whatever the ladder does
	_aim_ram()


## The ram's cylinder starts on the turntable stand, its rod on the ladder; they point at each other
## and the rod stretches over the gap.
func _aim_ram() -> void:
	var base := rel(Vector3(RAM_BASE_A, 0.0, RAM_BASE_H), Vector3(AXIS_A, 0.0, TT_H))
	var top := elev_node.position + elev_node.basis * Vector3(0.0, -RAM_TOP_BELOW * U, -RAM_TOP_U * U)
	var dir := top - base
	var d := dir.length()
	if d < 0.001:
		return
	ram_body.position = base
	ram_body.basis = Basis.looking_at(dir, Vector3.RIGHT)
	ram_rod.position = top
	ram_rod.basis = Basis.looking_at(-dir, Vector3.RIGHT) * Basis.from_scale(Vector3(1.0, 1.0, d / (RAM_ROD_LEN * U)))


## Basket floor centre in the truck model's space (the ladder tip, level, in front of the tip).
func basket_point() -> Vector3:
	var tip := basket.global_transform * Vector3(0.0, 0.0, -BASKET_MID * U)
	return get_parent().to_local(tip)


## Whether the truck must stand still: anything but the folded travelling pose.
func blocks_driving() -> bool:
	return state != St.STOWED or beam_e > 0.0 or leg_d > 0.0 or absf(elev) > 0.01 or ext > 0.0 or absf(turn) > 0.01 \
		or unfold > 0.0 or flap > 0.0


func is_stowed() -> bool:
	return state == St.STOWED


func is_deployed() -> bool:
	return state == St.DEPLOYED


## A timed move or sequence is running.
func busy() -> bool:
	return not _cur.is_empty() or not _steps.is_empty()


# ---------------------------------------------------------------- timed moves

## Park at the job: beams out, legs down, basket unfolds while the ladder lifts to READY_ELEV.
func deploy() -> bool:
	if state != St.STOWED or busy():
		return false
	_set_state(St.DEPLOYING)
	_steps = [
		{"beam": 1.0},
		{"leg": 1.0},
		{"unfold": 1.0, "elev": READY_ELEV},
		{"then": _finish_deploy},
	]
	return true


## Fold everything away again, the turntable first back to the travelling heading (see the note on top).
func stow() -> bool:
	if state != St.DEPLOYED or busy():
		return false
	_set_state(St.STOWING)
	_steps = []
	if flap > 0.0:
		_steps.append({"flap": 0.0})
	_steps.append({"ext": 0.0, "elev": maxf(elev, READY_ELEV)})
	_steps.append({"turn": 0.0})
	_steps.append({"elev": 0.0, "unfold": 0.0})
	_steps.append({"leg": 0.0})
	_steps.append({"beam": 0.0})
	_steps.append({"then": _finish_stow})
	return true


## Raise clear if needed, turn to `turn_deg` (shortest way, or dir = 1 clockwise / -1 anticlockwise),
## then reach out to the extension and elevation. Only while deployed.
func move_to(turn_deg: float, elev_deg: float, ext_v: float, dir := 0) -> bool:
	if state != St.DEPLOYED:
		return false
	_steps.clear()
	_cur = {}
	_queue_move(turn_deg, elev_deg, ext_v, dir)
	_steps.append({"then": _reached})
	return true


func _queue_move(turn_deg: float, elev_deg: float, ext_v: float, dir: int) -> void:
	var turns := absf(wrapf(turn_deg - turn, -180.0, 180.0)) > 0.5 or dir != 0
	if turns and elev < READY_ELEV:
		_steps.append({"elev": READY_ELEV})  # never turn with the ladder down on the cab or the ground
	if turns:
		_steps.append({"turn": turn_deg, "turn_dir": dir})
	_steps.append({"ext": clampf(ext_v, 0.0, 1.0), "elev": clampf(elev_deg, elev_min(turn_deg), ELEV_MAX)})


## Boarding pose: turn to the rear, ladder down to the ground behind the truck, flap open. Only while
## deployed. ground_ready follows.
func go_ground() -> bool:
	if state != St.DEPLOYED:
		return false
	var g := ground_pose()
	_steps.clear()
	_cur = {}
	if elev < READY_ELEV:
		_steps.append({"elev": READY_ELEV})
	_steps.append({"turn": g.turn, "turn_dir": 0, "ext": g.ext})
	_steps.append({"elev": g.elev})
	_steps.append({"flap": 1.0})
	_steps.append({"then": _ground_done})
	return true


## Crew aboard: flap shut, the ladder rises clear of the ground; the next move_to turns it.
func leave_ground() -> bool:
	if state != St.DEPLOYED:
		return false
	_steps.clear()
	_cur = {}
	_steps.append({"flap": 0.0})
	_steps.append({"elev": READY_ELEV})
	_steps.append({"then": _reached})
	return true


## One full turn (360 degrees) clockwise (dir 1) or anticlockwise (-1) at the current ladder pose.
func spin(dir := 1) -> bool:
	if state != St.DEPLOYED:
		return false
	_steps.clear()
	_cur = {}
	if elev < READY_ELEV:
		_steps.append({"elev": READY_ELEV})
	_steps.append({"turn": turn + 360.0 * dir, "turn_abs": true})
	_steps.append({"then": _reached})
	return true


func _cancel() -> void:
	_steps.clear()
	_cur = {}
	_goal = {}


func _set_state(s: int) -> void:
	if s != state:
		state = s
		state_changed.emit(s)


## Advance the running sequence by `delta` seconds (the truck calls this every frame; tests call it directly).
func advance(delta: float) -> void:
	if delta <= 0.0 or turntable == null:
		return
	var budget := delta * speed_scale
	while budget > 0.0:
		if _cur.is_empty():
			if _steps.is_empty():
				return
			_begin(_steps.pop_front())
		budget = _move_channels(budget)
		if _goal.is_empty():
			_end_step()
		else:
			return  # still moving: the whole budget went into it


func _begin(step: Dictionary) -> void:
	_cur = step
	_goal = {}
	for ch in SPEEDS:
		if step.has(ch):
			var v: float = step[ch]
			if ch == "turn":
				if step.get("turn_abs", false):
					_goal[ch] = v
				else:
					var dir := int(step.get("turn_dir", 0))
					var d := wrapf(v - turn, -180.0, 180.0)
					if dir > 0 and d < 0.0:
						d += 360.0
					elif dir < 0 and d > 0.0:
						d -= 360.0
					elif dir != 0 and absf(d) < 0.001:
						d = 360.0 * dir
					_goal[ch] = turn + d
			else:
				_goal[ch] = v
	if step.has("then"):
		step["then"].call()
		_goal = {}


## Move every channel of the step toward its goal for `budget` seconds; returns the unused seconds.
func _move_channels(budget: float) -> float:
	if _goal.is_empty():
		return budget
	var need := 0.0  # seconds the slowest channel still needs
	for ch in _goal:
		need = maxf(need, absf(_goal[ch] - _value(ch)) / float(SPEEDS[ch]))
	var used := minf(need, budget)
	for ch in _goal.keys():
		var cur := _value(ch)
		var nv := move_toward(cur, _goal[ch], float(SPEEDS[ch]) * used)
		_store(ch, nv)
		if is_equal_approx(nv, _goal[ch]):
			_goal.erase(ch)
	_apply()
	return budget - used


func _end_step() -> void:
	if _cur.has("turn"):
		turn = fposmod(turn, 360.0)  # 360 is the travelling heading again
		_apply()
	_cur = {}
	_goal = {}


func _finish_deploy() -> void:
	_set_state(St.DEPLOYED)
	deployed.emit()


func _finish_stow() -> void:
	_set_state(St.STOWED)
	stowed.emit()


func _reached() -> void:
	pose_reached.emit()


func _ground_done() -> void:
	ground_ready.emit()


func _value(ch: String) -> float:
	match ch:
		"beam": return beam_e
		"leg": return leg_d
		"unfold": return unfold
		"flap": return flap
		"ext": return ext
		"elev": return elev
		_: return turn


func _store(ch: String, v: float) -> void:
	match ch:
		"beam": beam_e = v
		"leg": leg_d = v
		"unfold": unfold = v
		"flap": flap = v
		"ext": ext = v
		"elev": elev = clampf(v, ELEV_GROUND_MIN, ELEV_MAX)
		_: turn = v


## Run the running sequence to its end at once (tests, demos that skip ahead).
func finish_now() -> void:
	var guard := 0
	while busy() and guard < 20000:
		advance(0.2)
		guard += 1
