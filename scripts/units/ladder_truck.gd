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
##   the deck gun on the basket (Round 23, board Ladder 4): in attack mode its riser rises out of the
##   floor once the legs are down and the swivel head turns up to 50 degrees each way and tilts; in
##   rescue mode it lies folded on the floor and the flap is free. The gun is not a step of the
##   sequences: it follows the mode on its own (set_mode, aim_gun), and stow() waits for it to fold.
## Poses are set directly (set_beams ... set_flap) or by timed moves, which play one step after
## the other, each channel at its own gentle speed:
##   deploy()   beams out -> legs down -> basket unfolds and the ladder lifts to READY_ELEV
##   stow()     flap shut -> ladder retracts and lifts clear -> turntable back to the travelling
##              heading -> ladder down on its cradle, basket folds -> legs up -> beams in
##   move_to(turn, elevation, extension)   retract and raise, then turn, then reach (only while deployed)
##   go_ground()      the crew's boarding pose: turn to the rear, ladder down to the ground behind
##                    the truck, flap open; the two crew climb out of the cab, walk round the outrigger
##                    pads and step into the basket (signal ground_ready once they stand in it)
##   leave_ground()   flap shut, ladder back up (signal pose_reached)
##   crew_carry(via, to)  one of the basket crew carries a rescued person from the landed basket to
##                    the kerb and waits there (carry_arrived); crew_carry_back() walks them back in
## The basket crew stays in the basket for every move; stow() brings the basket down, lets them walk
## back into the cab and only then folds the truck.
##   spin(dir)        a full 360 degree turn (demo)
##   set_mode(m)      rescue or attack (refused while someone stands in the basket); aim_gun(yaw, pitch)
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
signal mode_changed(mode: int)
signal crew_changed   ## the basket crew boarded, or is back in the cab

enum St { STOWED, DEPLOYING, DEPLOYED, STOWING }
enum Mode { RESCUE, ATTACK }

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
const RAM_BASE_A := AXIS_A + 0.85  # lifting ram: pin of its anchor on the turntable's ring plate
const RAM_BASE_H := 2.62
const RAM_TOP_U := 2.6          # ... and on the ladder: along it and below its axis
const RAM_TOP_BELOW := 0.3
const RAM_BODY_LEN := 0.9       # ram cylinder / rod models' lengths (see the kit)
const RAM_ROD_LEN := 1.0
const GUN_A := 0.4              # deck gun riser foot: along the basket from the ladder tip ...
const GUN_L := 0.42             # ... and across, on the far side (the water pipe's side)
const GUN_FLOOR := 0.1          # basket floor thickness: the riser stands on top of it
const GUN_RISE := 1.2           # riser length when up
const GUN_DOWN := 0.03          # riser scale when folded into the floor
const GUN_YAW_MAX := 50.0       # swivel head: degrees each way (positive = clockwise from above)
const GUN_PITCH_MIN := -35.0    # barrel tilt: down to the street, up over a roof edge
const GUN_PITCH_MAX := 45.0
const GUN_PITCH_READY := 12.0   # tilt when raised: nozzle tip 1.5 m above the floor
const CREW := 2                 # firefighters who work from the basket (the two in the crew cab)
## Their pace between the cab and the basket, tiles per second: the brisk walk of every crew on foot,
## above the rescue crew's stretcher pace, both boarding and getting off (times speed_scale).
const CREW_WALK := D.CREW_WALK_SPEED
const CREW_DOOR_A := 8.3        # where they climb out: the crew door, from the tail
const CREW_PATH_L := 2.9        # they walk round the outside of the outrigger pads
const CREW_SLOTS := [Vector2(0.95, -0.3), Vector2(0.55, 0.0)]  # standing spots: along the basket from the tip, across

const ELEV_MAX := 75.0
const ELEV_GROUND_MIN := -30.0  # lowest the ladder goes, and only behind the truck
const SMALL_TURN := 20.0        # degrees: a turn this small keeps the ladder out unless trees are in the way
const READY_ELEV := 20.0        # where deploy() leaves the ladder, clear of the cab at any heading
const GROUND_CLEARANCE := 0.02  # the lowered ladder's underside stays this far over the rear roof

## Seconds-free speeds: units per second of each channel (beams, legs, unfold, flap, extension
## are 0..1; elevation and turn degrees). Gentle, so each step reads at game zoom.
const SPEEDS := {"beam": 0.5, "leg": 0.9, "unfold": 1.0, "flap": 1.2, "ext": 0.14, "elev": 10.0, "turn": 20.0}
## The deck gun's channels (riser 0..1, head yaw and pitch in degrees), driven apart from the sequences.
const GUN_SPEEDS := {"gun": 0.8, "gun_yaw": 45.0, "gun_pitch": 30.0}

## Multiplies SPEEDS and the crew's walk between cab and basket; the gun and the carry to the kerb
## (crew_carry) keep their own pace.
var speed_scale := D.LADDER_SETUP_SPEED
## Lowest elevation (degrees) at which the retracted ladder may turn from heading `from` to `to` (dir as
## in move_to) clear of the trees round the truck: func(from, to, dir) -> float. Set by the truck's job
## (ladder_job.gd); unset, every turn happens at READY_ELEV.
var sweep_elev: Callable

var state: int = St.STOWED
var beam_e := 0.0     # 0 in, 1 out
var leg_d := 0.0      # 0 up, 1 down on the ground
var unfold := 0.0     # basket rails: 0 flat, 1 up
var flap := 0.0       # 0 shut, 1 folded down
var elev := 0.0
var ext := 0.0
var turn := 0.0
var mode: int = Mode.RESCUE
var lent := false     ## rescue mode with nobody to fetch: the gun is up for a fire all the same (ladder_job.gd)
var gun := 0.0        # riser: 0 folded into the floor, 1 up
var gun_yaw := 0.0
var gun_pitch := 0.0
var aim_yaw := 0.0    # where aim_gun() wants the head (it gets there once the riser is up)
var aim_pitch := GUN_PITCH_READY
var persons_aboard := 0  ## rescued people standing in the basket: the mode is locked while there are any
var crew_in_basket := 0  ## of the CREW firefighters, how many stand in the basket
var crew_out := false    ## someone of the crew is out of the cab (walking or in the basket)
var helmets: Node3D = null  ## the crew's helmets in the cab windows (hidden while they are out)
var _walkers: Array = []    # {node, path: Array[Vector3] (rig space), i, slot, home: bool}
var _crew_nodes: Array = [] # the figures standing in the basket
var _basket_landed := true  # false while go_ground brings the basket down: boarding crew wait behind the truck
var _carrier: Dictionary = {}  # the walker carrying a rescued person to the kerb (crew_carry), or {}
var _accent: Material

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
var gun_riser: Node3D
var gun_head: Node3D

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
		"ladder_gun_riser": Vector3(BASKET_A + GUN_A, GUN_L, HINGE_H - FLOOR + GUN_FLOOR),
		"ladder_gun_head": Vector3(BASKET_A + GUN_A, GUN_L, HINGE_H - FLOOR + GUN_FLOOR + GUN_RISE),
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


## Where someone stands to take a thing from the basket once it is down in the ground pose: on the
## ground just past the open flap (rig space).
static func ground_flap_spot() -> Vector3:
	var p := pt(AXIS_A, 0.0, 0.0) + Vector3(0.0, 0.0, ground_reach() + (FLAP_A + 0.7 - BASKET_MID) * U)
	p.y = 0.0
	return p


## Distance (u) behind the truck's tail where the basket stands in the ground pose.
static func ground_behind_tail() -> float:
	return ground_reach() - AXIS_A * U


## Lowest elevation allowed at turn t: only behind the truck may the ladder point down.
static func elev_min(t: float) -> float:
	return ELEV_GROUND_MIN if absf(wrapf(t - 180.0, -180.0, 180.0)) <= 90.0 else 0.0


func setup(model: Node3D, accent: Material) -> void:
	model.add_child(self)
	_accent = accent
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
	gun_riser = _part("ladder_gun_riser", accent)
	basket.add_child(gun_riser)  # not on the rails: they squash flat for travel
	gun_riser.position = rel(piv.ladder_gun_riser, piv.ladder_basket)
	gun_head = _part("ladder_gun_head", accent)
	basket.add_child(gun_head)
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
	gun = 0.0
	gun_yaw = 0.0
	gun_pitch = 0.0
	_clear_crew()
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
	gun = _gun_goal("gun")
	gun_yaw = _gun_goal("gun_yaw")
	gun_pitch = _gun_goal("gun_pitch")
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
	var g := lerpf(GUN_DOWN, 1.0, gun)
	gun_riser.scale.y = g
	gun_riser.visible = gun > 0.0
	gun_head.position = gun_riser.position + Vector3(0.0, GUN_RISE * g * U, 0.0)
	gun_head.rotation = Vector3(deg_to_rad(gun_pitch), -deg_to_rad(gun_yaw), 0.0)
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


## The ladder as a segment for anything that must keep clear of it (the EMS helicopter): from the
## hinge to the far end of the basket at rail height, in world space. Empty in the travelling pose.
func clearance_span() -> PackedVector3Array:
	if turntable == null or not blocks_driving():
		return PackedVector3Array()
	var far := basket.global_transform * Vector3(0.0, (FLOOR + 1.1) * U, -2.0 * BASKET_MID * U)
	return PackedVector3Array([elev_node.global_position, far])


## Whether the truck must stand still: anything but the folded travelling pose.
func blocks_driving() -> bool:
	return state != St.STOWED or beam_e > 0.0 or leg_d > 0.0 or absf(elev) > 0.01 or ext > 0.0 or absf(turn) > 0.01 \
		or unfold > 0.0 or flap > 0.0 or gun > 0.0 or crew_out


func is_stowed() -> bool:
	return state == St.STOWED


func is_deployed() -> bool:
	return state == St.DEPLOYED


## A timed move or sequence is running.
func busy() -> bool:
	return not _cur.is_empty() or not _steps.is_empty()


## A part is on the move (not only waiting for someone or something).
func moving() -> bool:
	return not _goal.is_empty()


# ---------------------------------------------------------------- deck gun

## Rescue or attack. Refused while someone stands in the basket. Attack raises the gun once the legs
## are down and keeps the flap latched; rescue folds the gun onto the floor.
func set_mode(m: int) -> bool:
	if m == mode:
		return true
	if persons_aboard > 0:
		return false
	mode = m
	if mode == Mode.ATTACK and flap > 0.0 and not busy():
		_steps.append({"flap": 0.0})
	mode_changed.emit(mode)
	return true


func can_switch_mode() -> bool:
	return persons_aboard == 0


## The gun is up and still: it may spray.
func gun_ready() -> bool:
	return gun_out() and gun >= 0.999


## The gun is in use: attack mode, or lent to a fire in rescue mode.
func gun_out() -> bool:
	return mode == Mode.ATTACK or lent


## Point the swivel head: yaw degrees from straight ahead along the basket (clamped to 50 each way),
## pitch up from level. The head moves there once the riser is up.
func aim_gun(yaw_deg: float, pitch_deg: float) -> void:
	aim_yaw = clampf(yaw_deg, -GUN_YAW_MAX, GUN_YAW_MAX)
	aim_pitch = clampf(pitch_deg, GUN_PITCH_MIN, GUN_PITCH_MAX)


## World position of the nozzle tip and the barrel's direction (for the jet).
func nozzle() -> Dictionary:
	var xf := gun_head.global_transform
	return {"pos": xf * Vector3(0.0, 0.15 * U, -0.85 * U), "dir": (-xf.basis.z).normalized()}


## Where the gun's channels head now: up and aimed while it is in use (gun_out) with the legs down (not while
## stowing), otherwise folded and level.
func _gun_goal(ch: String) -> float:
	var up := gun_out() and leg_d >= 0.999 and state != St.STOWING and state != St.STOWED
	match ch:
		"gun":
			return 1.0 if up else 0.0
		"gun_yaw":
			return aim_yaw if up and gun >= 0.999 else 0.0
		_:
			return aim_pitch if up and gun >= 0.999 else (GUN_PITCH_READY * gun if up else 0.0)


func gun_settled() -> bool:
	for ch in GUN_SPEEDS:
		if not is_equal_approx(_gun_value(ch), _gun_goal(ch)):
			return false
	return true


func _gun_value(ch: String) -> float:
	match ch:
		"gun": return gun
		"gun_yaw": return gun_yaw
		_: return gun_pitch


## Moves the gun's channels toward their goals; the head straightens before the riser folds.
func _move_gun(delta: float) -> void:
	if gun_settled():
		return
	var folding := _gun_goal("gun") < gun
	for ch in GUN_SPEEDS:
		if ch == "gun" and folding and not (is_zero_approx(gun_yaw) and is_zero_approx(gun_pitch)):
			continue  # straighten the head first
		var goal := _gun_goal(ch)
		var v := move_toward(_gun_value(ch), goal, float(GUN_SPEEDS[ch]) * delta)
		if is_equal_approx(v, goal):
			v = goal
		match ch:
			"gun": gun = v
			"gun_yaw": gun_yaw = v
			_: gun_pitch = v
	_apply()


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
	if crew_in_basket > 0:  # basket down, the crew walks back into the cab, then fold
		_steps.append_array(_ground_steps())
		_steps.append({"then": _crew_leave})
		_steps.append({"until": func() -> bool: return not crew_out})
	if gun > 0.0:
		_steps.append({"until": func() -> bool: return gun <= 0.0})  # the gun folds first (it follows the state)
	_steps.append({"flap": 0.0})  # always: the crew's ground steps above may have opened it
	var from: float = ground_pose().turn if crew_in_basket > 0 else turn
	var lift := READY_ELEV if crew_in_basket > 0 else maxf(elev, READY_ELEV)
	_steps.append({"ext": 0.0, "elev": maxf(lift, _turn_elev(from, 0.0, 0))})
	_steps.append({"turn": 0.0})
	_steps.append({"elev": 0.0, "unfold": 0.0})
	_steps.append({"leg": 0.0})
	_steps.append({"beam": 0.0})
	_steps.append({"then": _finish_stow})
	return true


## Raise clear if needed, turn to `turn_deg` (shortest way, or dir = 1 clockwise / -1 anticlockwise),
## then reach out to the extension and elevation. Only while deployed.
func move_to(turn_deg: float, elev_deg: float, ext_v: float, dir := 0) -> bool:
	if state != St.DEPLOYED or crew_walking():
		return false
	_steps.clear()
	_cur = {}
	if flap > 0.0:
		_steps.append({"flap": 0.0})  # shut before the basket leaves the ground
	_queue_move(turn_deg, elev_deg, ext_v, dir)
	_steps.append({"then": _reached})
	return true


## Reaching out, the tip never passes beyond the line of the final pose, so it stays out of the wall it
## reaches for: an extension at a lower final elevation runs out at the higher one, then lowers; one at
## a higher elevation rises first, then runs out along the final line. A retraction moves both at once.
func _queue_move(turn_deg: float, elev_deg: float, ext_v: float, dir: int) -> void:
	var turns := absf(wrapf(turn_deg - turn, -180.0, 180.0)) > 0.5 or dir != 0
	var e_from := elev
	var x_from := ext
	if turns:
		var ts := _turn_steps(turn_deg, dir)
		for st: Dictionary in ts:
			e_from = float(st.get("elev", e_from))
			x_from = float(st.get("ext", x_from))
		_steps.append_array(ts)
	var to_ext := clampf(ext_v, 0.0, 1.0)
	var to_elev := clampf(elev_deg, elev_min(turn_deg), ELEV_MAX)
	if to_ext > x_from + 0.001 and e_from >= READY_ELEV:
		if to_elev < e_from:
			_steps.append({"ext": to_ext})
			_steps.append({"elev": to_elev})
		else:
			_steps.append({"elev": to_elev})
			_steps.append({"ext": to_ext})
		return
	_steps.append({"ext": to_ext, "elev": to_elev})


## Steps that turn the ladder to heading `turn_deg` (dir as in move_to): first off the cab or the
## ground, then retracted (not for a turn of SMALL_TURN or less) and raised to where the swing clears
## the trees (sweep_elev), then the turn.
## Only as long as needed is out while the ladder swings; the reach that follows extends it again.
func _turn_steps(turn_deg: float, dir: int) -> Array:
	var out: Array = []
	if elev < READY_ELEV:
		out.append({"elev": READY_ELEV})  # never turn with the ladder down on the cab or the ground
	var lift := maxf(maxf(elev, READY_ELEV), _turn_elev(turn, turn_deg, dir))
	var small := absf(wrapf(turn_deg - turn, -180.0, 180.0)) <= SMALL_TURN and dir == 0
	if not is_equal_approx(lift, maxf(elev, READY_ELEV)) or (ext > 0.001 and not small):
		out.append({"ext": 0.0, "elev": lift})
	out.append({"turn": turn_deg, "turn_dir": dir})
	return out


## The elevation a turn from `from` to `to` should happen at: READY_ELEV, or higher where that clears
## trees (sweep_elev).
func _turn_elev(from: float, to: float, dir: int) -> float:
	if not sweep_elev.is_valid():
		return READY_ELEV
	return clampf(float(sweep_elev.call(from, to, dir)), READY_ELEV, ELEV_MAX)


## Boarding pose: turn to the rear, ladder down to the ground behind the truck, flap open. Only while
## deployed. ground_ready follows.
func go_ground() -> bool:
	if state != St.DEPLOYED or crew_walking():
		return false
	_steps.clear()
	_cur = {}
	_basket_landed = false
	if crew_in_basket < CREW:
		_crew_board()  # they set off now and wait behind the truck until the basket is down
	_steps.append_array(_ground_steps())
	_steps.append({"then": func() -> void: _basket_landed = true})
	if crew_in_basket < CREW:
		_steps.append({"until": func() -> bool: return crew_in_basket >= CREW})
	_steps.append({"then": _ground_done})
	return true


## Steps that bring the basket down onto the ground behind the truck, flap open in rescue mode.
func _ground_steps() -> Array:
	var g := ground_pose()
	var out: Array = []
	if flap > 0.0:
		out.append({"flap": 0.0})  # shut while the basket moves (someone may ride it down)
	if not is_equal_approx(fposmod(turn, 360.0), g.turn):
		out.append_array(_turn_steps(g.turn, 0))
	out.append({"ext": g.ext})
	out.append({"elev": g.elev})
	if mode == Mode.RESCUE:
		out.append({"flap": 1.0})  # latched shut in attack mode: the crew uses the side gate
	return out


## Crew aboard: flap shut, the ladder rises clear of the ground; the next move_to turns it.
func leave_ground() -> bool:
	if state != St.DEPLOYED or crew_walking():
		return false
	_steps.clear()
	_cur = {}
	_steps.append({"flap": 0.0})
	_steps.append({"elev": READY_ELEV})
	_steps.append({"then": _reached})
	return true


## One full turn (360 degrees) clockwise (dir 1) or anticlockwise (-1) at the current ladder pose.
func spin(dir := 1) -> bool:
	if state != St.DEPLOYED or crew_walking():
		return false
	_steps.clear()
	_cur = {}
	if flap > 0.0:
		_steps.append({"flap": 0.0})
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
	_move_gun(delta)
	_move_walkers(delta)
	var budget := delta * speed_scale
	while budget > 0.0:
		if _cur.is_empty():
			if _steps.is_empty():
				return
			_begin(_steps.pop_front())
		if _cur.has("until"):
			if not _cur.until.call():
				return  # waiting (for the gun to fold)
			_end_step()
			continue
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
			_store(ch, _goal[ch])  # exactly on the goal: no float residue left to block driving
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
	while (busy() or not gun_settled() or crew_walking()) and guard < 20000:
		advance(0.2)
		guard += 1


# ---------------------------------------------------------------- basket crew

## Someone of the crew is on foot between the cab and the basket.
func crew_walking() -> bool:
	return not _walkers.is_empty()


## The crew in the cab climbs out and walks to the basket (which stands on the ground).
func _crew_board() -> void:
	crew_out = true
	_sync_helmets()
	for i in range(crew_in_basket, CREW):
		var side := 1.0 if i % 2 == 0 else -1.0
		var fig := UnitKit.make_rigged("ladder_hand", _accent)
		fig.name = "BasketCrew%d" % i
		add_child(fig)
		var path: Array = [pt(CREW_DOOR_A, side * (HALF_W + 0.35), 0.0), pt(CREW_DOOR_A - 1.2, side * CREW_PATH_L, 0.0),
			pt(-0.6, side * CREW_PATH_L, 0.0)]
		fig.position = path[0]
		# The way into the basket is added once it has landed (its spot is only known then).
		_walkers.append({"node": fig, "path": path, "i": 1, "slot": i, "home": false, "gate": true})


## The crew in the basket steps out over the flap and walks back to the cab doors.
func _crew_leave() -> void:
	for fig in _crew_nodes:
		var i := int(fig.get_meta("slot"))
		var side := 1.0 if i % 2 == 0 else -1.0
		var from: Vector3 = to_local(fig.global_position)
		basket.remove_child(fig)
		add_child(fig)
		fig.position = from
		var path: Array = _basket_way_in(i)
		path.reverse()
		path.append_array([pt(-0.6, side * CREW_PATH_L, 0.0), pt(CREW_DOOR_A - 1.2, side * CREW_PATH_L, 0.0),
			pt(CREW_DOOR_A, side * (HALF_W + 0.35), 0.0)])
		_walkers.append({"node": fig, "path": path, "i": 1, "slot": i, "home": true})
	_crew_nodes.clear()
	crew_in_basket = 0


## One of the basket crew steps out of the landed basket over the flap and walks by way of the world
## points `via` to `to` (world, on the ground), carrying the rescued person (ladder_job.gd moves them
## along); they wait there until crew_carry_back(). Returns the figure, or null when nobody stands in
## the basket.
func crew_carry(via: Array, to: Vector3) -> Node3D:
	if _crew_nodes.is_empty() or not _carrier.is_empty():
		return null
	var fig: Node3D = _crew_nodes.pop_back()
	var i := int(fig.get_meta("slot"))
	var from: Vector3 = to_local(fig.global_position)
	basket.remove_child(fig)
	add_child(fig)
	fig.position = from
	var path: Array = _basket_way_in(i)
	path.reverse()  # from the standing spot to the ground in front of the flap
	for p: Vector3 in via:
		path.append(to_local(p))
	path.append(to_local(to))
	_carrier = {"node": fig, "path": path, "i": 1, "slot": i, "home": false, "hold": true}
	_walkers.append(_carrier)
	crew_in_basket -= 1
	return fig


## The crew member carrying someone (crew_carry) stands at the end of their way.
func carry_arrived() -> bool:
	return not _carrier.is_empty() and int(_carrier.i) >= (_carrier.path as Array).size()


## Their load set down, the carrier walks back the way they came and steps into the basket again.
func crew_carry_back() -> void:
	if _carrier.is_empty():
		return
	var back: Array = (_carrier.path as Array).duplicate()
	back.reverse()
	_carrier.path = back
	_carrier.i = 1
	_carrier.hold = false
	_carrier = {}


## In front of the basket's flap on the ground, then the standing spot inside (rig space).
func _basket_way_in(slot: int) -> Array:
	var sp: Vector2 = CREW_SLOTS[slot]
	var in_front := to_local(basket.global_transform * Vector3(sp.y * U, 0.0, -(FLAP_A + 0.7) * U))
	in_front.y = 0.0
	return [in_front, _slot_point(slot)]


func _slot_point(slot: int) -> Vector3:
	var sp: Vector2 = CREW_SLOTS[slot]
	return to_local(basket.global_transform * Vector3(sp.y * U, GUN_FLOOR * U, -sp.x * U))


func _move_walkers(delta: float) -> void:
	for w in _walkers.duplicate():
		var fig: Node3D = w.node
		if w.get("hold", false) and w.i >= w.path.size():
			UnitKit.play(fig, "idle")  # at the kerb with their load: crew_carry_back sends them back
			continue
		if w.get("gate", false) and w.i >= w.path.size():
			if not _basket_landed:
				UnitKit.play(fig, "idle")  # behind the truck, waiting for the basket to touch down
				continue
			w.gate = false
			w.path.append_array(_basket_way_in(w.slot))
		var mps := CREW_WALK * D.TILE_M
		if not w.has("hold"):  # boarding or getting off, not carrying someone (crew_carry)
			mps *= speed_scale
		var step := mps * delta
		while step > 0.0 and w.i < w.path.size():
			var to: Vector3 = w.path[w.i]
			var d := fig.position.distance_to(to)
			var flat := Vector3(to.x - fig.position.x, 0.0, to.z - fig.position.z)
			if flat.length() > 0.01:
				fig.basis = Basis.looking_at(flat, Vector3.UP)
			if d <= step:
				fig.position = to
				step -= d
				w.i += 1
			else:
				fig.position += (to - fig.position) / d * step
				step = 0.0
		UnitKit.move_anim(fig, "walk", mps)
		if w.i >= w.path.size() and not w.get("gate", false) and not w.get("hold", false):
			_walkers.erase(w)
			_arrive(w)


func _arrive(w: Dictionary) -> void:
	var fig: Node3D = w.node
	if w.home:
		fig.queue_free()
		if _walkers.is_empty():
			crew_out = false
			_sync_helmets()
			crew_changed.emit()
		return
	remove_child(fig)
	basket.add_child(fig)
	var sp: Vector2 = CREW_SLOTS[w.slot]
	fig.position = Vector3(sp.y * U, GUN_FLOOR * U, -sp.x * U)
	fig.basis = Basis.IDENTITY  # facing the front of the basket
	fig.set_meta("slot", w.slot)
	UnitKit.play(fig, "idle")
	_crew_nodes.append(fig)
	crew_in_basket += 1
	if crew_in_basket >= CREW:
		crew_changed.emit()


func _clear_crew() -> void:
	for w in _walkers:
		(w.node as Node).queue_free()
	for fig in _crew_nodes:
		(fig as Node).queue_free()
	_walkers.clear()
	_crew_nodes.clear()
	_carrier = {}
	crew_in_basket = 0
	crew_out = false
	_basket_landed = true
	_sync_helmets()


func _sync_helmets() -> void:
	if helmets != null and is_instance_valid(helmets):
		helmets.visible = not crew_out


# ---------------------------------------------------------------- reaching a point

## Turntable heading, elevation and extension that put the middle of the basket floor (its
## underside, as basket_point() gives it) at point p of the truck model's space. ok is false when
## the ladder can't get there (too far, too high, or below what that heading allows); the pose is
## then the nearest one along that heading.
static func pose_for(p: Vector3) -> Dictionary:
	var axis := pt(AXIS_A, 0.0, TT_H)
	var hinge_y := HINGE_H * U
	var dx := p.x - axis.x
	var dz := p.z - axis.z
	var t := rad_to_deg(atan2(dx, -dz))
	var th := sqrt(dx * dx + dz * dz) - BASKET_MID * U  # horizontal hinge-to-tip
	var vy := p.y + FLOOR * U - hinge_y               # vertical hinge-to-tip
	var l := sqrt(th * th + vy * vy) / U
	var ok := true
	var e := (l - PACK) / (2.0 * OFF)
	var el := rad_to_deg(atan2(vy, th))
	if e < 0.0:
		e = 0.0  # shorter than the folded ladder: keep the height, the basket ends further out
		el = rad_to_deg(asin(clampf(vy / (PACK * U), -1.0, 1.0)))
		ok = absf(PACK * cos(deg_to_rad(el)) * U - th) < 1.5 * U
	elif e > 1.0:
		e = 1.0
		ok = false
	if el > ELEV_MAX or el < elev_min(t):
		ok = false
	return {"turn": fposmod(t, 360.0), "elev": clampf(el, elev_min(t), ELEV_MAX), "ext": e, "ok": ok}


## Move so the basket floor stands at point p (truck model space); false if out of reach.
func reach_point(p: Vector3) -> bool:
	var g := pose_for(p)
	if not g.ok:
		return false
	return move_to(g.turn, g.elev, g.ext)


## Where a rescued person stands in the basket: beside the crew, away from the gun.
func person_spot() -> Vector3:
	return basket.global_transform * Vector3(0.25 * U, GUN_FLOOR * U, -1.0 * U)


## In front of the open flap, at floor height: where people step between a window and the basket.
func flap_spot() -> Vector3:
	return basket.global_transform * Vector3(0.0, GUN_FLOOR * U, -(FLAP_A + 0.35) * U)


## Open or shut the front flap as a step of its own (queued after anything running).
func set_flap_open(open: bool) -> void:
	if state != St.DEPLOYED:
		return
	_steps.append({"flap": 1.0 if open and mode == Mode.RESCUE else 0.0})
	_steps.append({"then": _reached})
