extends Node3D
## The ladder truck at work (PLAN.md P12 b and c; canvas Round 23, boards Ladder 4-6). A child of the
## truck (crew_transport.gd with a ladder rig, ladder_truck.gd); the truck calls advance() every frame.
##
## Water: the truck has no tank. Parked, it hooks up by itself to the nearest hydrant within
## HYDRANT_REACH tiles of one of its two intakes (the nearer side). The player can pick a source
## instead: tap the truck, then a hydrant or a parked engine (sources in reach glow, the one in use
## brightest). An engine feeds it from its own tank, which drains in about ENGINE_FEED_SECS while the
## gun sprays; it can't spray itself meanwhile. A tank run dry leaves the gun dry; an engine driving
## off takes the hose with it (it rolls back). The yellow hose snakes out in HOOK_TIME and rolls back
## in ROLL_TIME.
## Gun: in attack mode, gun up and water on, it sprays the hottest fire within JET_REACH tiles of the
## basket and REACH tiles of the turntable (the ring shown on the ground while selected) whose flames are at most a storey above the basket floor; the turntable follows a fire the
## swivel head can't turn to.
## Jobs: driven to a building, the truck parks, deploys, takes its crew aboard and reaches out: in
## attack mode toward the fire, in rescue mode to each window where someone waits high up (up, flap
## down, they step in, down to the ground, one of the basket crew carries them to the nearest open
## kerb for the ambulance and steps back into the basket). Sent to someone at a high window it parks
## on the road in front of that wall (rescue_park), so the ladder reaches them from the street. People
## inside any other building are fetched too: they come to a window the ladder reaches (_window_here),
## unless a rescue crew is already on its way to them. On Easy, in rescue mode, it needs no order for that:
## parked anywhere with people in reach (_person_here), it sets up and fetches them, nearest building first,
## and packs up once everyone it reaches is down (_done_step), ready to leave; for someone left whom it
## reaches from another place it moves there first.
## With nobody to fetch and a fire in reach the crew does not wait idle in the basket: in rescue mode too the
## gun comes up (rig.lent) and fights the fire until someone needs the basket (_gun_work).
## Set up, the truck closes the road under its body, outrigger pads, ladder and basket to traffic
## (grid.blocked_set, as at a wreck) until it has packed up again. Every turn swings at an elevation
## that clears trees and buildings (_sweep_elev), and the ladder reaches out without passing through
## the wall in front of it (ladder_truck._queue_move).
## Sent elsewhere it finishes nothing half way: the crew leaves the basket, the truck stows, the hose
## rolls back, then it drives (refused while someone rides the basket down).
## Control by difficulty (P12d): on Easy all of the above runs by itself once the truck is sent to a
## job. On Normal and harder (manual()) the truck only parks: the player deploys the legs
## (toggle_legs, key G) and boards the crew (board_crew, key B). next_step() names what it waits for, shown
## above the truck and on the buttons. From then on the crew works by itself as on Easy: people in reach
## first, then the fires; in attack mode the fires first, then the people. A tap on a tile directs the ladder
## (aim_at): the fire there comes before other fires, the person there before other people. Tiles out of
## reach are refused with a callout. With the
## legs down a tap directs the ladder instead of driving; Legs again (or R) packs up completely,
## hose included, so the truck can drive off at once.
## Fallen tree (fallen_tree.gd): sent to one (work_fallen), it sets up there like at a cat, and the basket
## lifts each piece on the road, as soon as the crew has sawn it free, off with a sling (LIFT_UP,
## LIFT_HOOK, LIFT_CARRY, LIFT_SET) and sets it on the sidewalk; on Normal it does so by itself once the
## player has set it up (legs, crew), and a tap on a tree in reach makes it that tree's truck. It cannot
## saw: an uncut tree waits for a troop carrier's crew. Once the road is open it packs up and stays.

const D = preload("res://scripts/core/game_data.gd")
const UnitKit = preload("res://scripts/world/unit_kit.gd")
const HoseLineScript = preload("res://scripts/fx/hose_line.gd")
const WaterPointScript = preload("res://scripts/world/water_point.gd")
const LT = preload("res://scripts/units/ladder_truck.gd")
const MobileUnit = preload("res://scripts/units/mobile_unit.gd")
const UnitHelp = preload("res://scripts/core/unit_help.gd")
const Icons = preload("res://scripts/ui/icons.gd")
const VictimScript = preload("res://scripts/units/victim.gd")

const HYDRANT_REACH := 6.0      # tiles from an intake
const ENGINE_REACH := 8.0       # tiles from an intake to the engine
const HOOK_TIME := 0.8
const ROLL_TIME := 1.0
const JET_REACH := 3.5          # tiles around the basket the jet carries
## Tiles from the turntable: the farthest fire the basket crew can put out, the fully extended ladder
## (basket middle) plus the jet.
const REACH := (LT.PACK + 2.0 * LT.OFF + LT.BASKET_MID) * LT.U / D.TILE_M + JET_REACH
const ENGINE_FEED_SECS := 40.0  # a full engine tank lasts this long feeding the gun
const RETARGET := 0.6
const PROBLEM_OVER := 1.5       # seconds a problem must be gone before its message is taken back (_check_problems)
const PROBLEM_LOOK := 0.25      # seconds between two looks at that
const STEP_TIME := 1.4          # a person stepping between a window and the basket
const STEP_WALK := 1.3          # m/s, the pace of their walk animation meanwhile
const CARRY_SHOULDER := 1.5     # m, the carrier's shoulder: a rescued person is carried across it ...
const CARRY_HIPS := 0.95        # m ... at their hips (their feet to the front, their head behind)
const BUILDING_MARGIN := 0.15   # units kept between the ladder and a roof it swings over
const KERB_SEARCH := 4          # tiles round the landed basket searched for an open kerb to set someone down
const LOOK_TIME := 1.0          # seconds between looks for people in reach nobody sent the truck to
const AIM_HOLD := 6.0           # seconds the ladder stays where the player pointed it while nothing burns there
const DONE_WAIT := 2.0          # seconds with nothing left to do before it packs up after a rescue
const ONE_WAY_COST := 1000.0    # rescue_park: a place the ladder reaches the window from only when facing one way
const TREE_PARK_MAX := 6.0      # tiles from a fallen tree it looks for a place to park (tree_park)
const CARRIER_TILES := 3        # tiles a troop carrier parked at a fallen tree stands on
const JUNCTION_COST := 2000.0   # tree_park: a place where it stands on or close to a junction
const CARRIER_COST := 4000.0    # tree_park: a place on the troop carrier's
const BRUSH_COST := 4000.0      # rescue_park: the same where the ladder would brush the wall on its way up
const BESIDE := 4.0             # tiles: someone this close to a truck sent to the road is who it was sent for
const HYDRANT_DETOUR := 4.0     # tiles further from a fire it parks to have a hydrant in reach
const REPOSITION := 3.0         # attack: seconds between looks for a better basket spot
const INTAKE_A := 1.6           # intakes from the tail, both sides (kit: LD_INTAKE_A)
const INTAKE_H := 1.13
const TREE_MARGIN := 0.12       # u kept between the ladder and a tree's crown
const SWEEP_STEP := 5.0         # degrees between the headings checked along a turn
const SWEEP_ELEV_STEP := 5.0    # degrees between the elevations tried for a turn
const GROUND_LIFT := 2.4        # u the basket may stop above a ground floor window sill
const SLING_CLEAR := 0.6        # u a lifted piece hangs over the ground

## The chip pictures (radio_chips.gd) of the messages _tell gives.
const PICTURES := {
	"radio.ladder.no_place": "let_go",
	"radio.ladder.no_place_crew": "let_go",
	"radio.ladder.no_water": "pipe_dry",
	"radio.ladder.not_from_here": "let_go",
	"radio.ladder.parked": "ladder_legs",
	"radio.ladder.switch_to_rescue": "mode_rescue",
	"radio.ladder.wrong_agent": "let_go",
}

enum Hose { NONE, OUT, ON, BACK }
enum Job { IDLE, SETUP, BOARD, WORK, UP, STEP_IN, DOWN, STEP_OUT, LEAVING, LIFT_UP, LIFT_HOOK, LIFT_CARRY, LIFT_SET,
	CARRY, CREW_BACK }

var van: Node3D
var game: Node
var rig: Node3D

var source = null            # WaterPoint or fire engine feeding the gun (untyped: may be freed)
var side := 1.0              # intake used: 1 right, -1 left
var hose_st: int = Hose.NONE
var hose_t := 0.0            # 0..1 of the hose laid out
var hose: MeshInstance3D
var spray_fx: Node3D = null
var agent: int = D.Agent.WATER  ## what the gun sprays: the player picks it (agent buttons, key C)
var target := Vector2i(-1, -1)
var _retarget := 0.0
var spraying := false        # the gun sprayed this frame
var _no_swing := {}         # fires the gun can't turn to from the basket's place (until it moves elsewhere)
var _brought_for := Vector2i(-1, -1)  # fire the basket was last moved round for

var job: int = Job.IDLE
var work_bld := -1           # building the truck was sent to (-1: none)
var work_victim: Node3D = null
var person: Node3D = null    # the person being brought down
var _walk: Array = []        # their path (world points) while stepping between a window and the basket
var _carrier: Node3D = null  # the basket crew member carrying them to the kerb (Job.CARRY)
var _drop: Dictionary = {}   # where they are set down: game.kerb_place's {cell, at, yaw}
var _closed := {}            # road tiles this truck put into grid.blocked_set (closed_tiles)
var _walk_t := 0.0
var _then: Callable          # after LEAVING: the drive the player ordered
var _skip := {}              # victims the ladder can't reach from here
var _repos := 0.0
var _aim_left := 0.0         # seconds left of AIM_HOLD
var _aim_burnt := false      # the tile the player pointed at has been burning
var _again := 0.0            # until the next look at the people in _skip (_try_again)
var _look := 0.0             # until the next look for people in reach (_take_person_here)
var _reach_ring: MeshInstance3D = null  # the reach shown on the ground (_show_reach)
var _glows: Array = []       # rings over the sources in reach while the truck is selected
var aim_cell := Vector2i(-1, -1)  # manual control: the tile the player pointed the ladder at
var work_fire := Vector2i(-1, -1)  # Easy, attack: the fire the truck was sent to, the first one the set-up ladder turns to
var _packed := false         # packed up after the job by itself: stays parked, no hose, until a new order
var _watch := false          # ... and still looks for people and fires in reach (packed up by itself after a rescue)
var _worked := false         # brought someone down since the last order
var _done_t := 0.0           # seconds with nothing left to do (_done_step)
var _moved_for := {}         # people it already moved to another place for since the last order
var _next_person: Node3D = null  # whom it moves for once packed up (_done_step)
var park_score := INF        # how good the place rescue_park found last is (lower is better)
var _wrong_way := {}         # kerb tiles it would come to a stop on facing the wrong way for the ladder (parks_wrong_way)
var _axis_was := Vector3.INF # the turntable's place in the last frame (_settled)
var _is_settled := false
var _gun_look := 0.0         # until the next look whether the gun is wanted in rescue mode (_lend_gun)
var _needed := false         # Normal and harder: parked where there is something to do (_say_parked)
var _told := {}              # callouts already given since the last order (_tell): key -> {over: Callable or none, secs: gone for}
var _problem_look := 0.0     # until the next look at them (_check_problems)
var work_fallen: Node3D = null  # the fallen tree it was sent to (fallen_tree.gd)
var lift = null              # the piece of a fallen tree on the sling (fallen_tree.gd Piece)
var lift_tree: Node3D = null # the tree it belongs to
var _lift_y := 0.0           # the basket floor's height for the lift (world)
var _lift_t := 0.0
var _lift_from := Vector3.ZERO
var _sling: MeshInstance3D = null
var _told_saw := false       # said once that the tree needs sawing first


func setup(v: Node3D) -> void:
	van = v
	game = v.game
	rig = v.ladder
	v.add_child(self)
	rig.sweep_elev = _sweep_elev
	hose = HoseLineScript.new()
	add_child(hose)


# ---------------------------------------------------------------- state for the UI

## "wet" (water at the gun), "dry" (hooked up, no water) or "none" (no hose).
func water_state() -> String:
	if hose_st == Hose.NONE or hose_st == Hose.BACK:
		return "none"
	return "wet" if wet() else "dry"


func wet() -> bool:
	if hose_st != Hose.ON or not _source_ok(source):
		return false
	if source is WaterPointScript:
		return source.wet
	return source.tank > 0.0 or source.wet


## The truck may drive: folded, the crew in the cab, the hose rolled in.
func ready_to_drive() -> bool:
	return rig.is_stowed() and not rig.blocks_driving() and hose_st == Hose.NONE and person == null and lift == null


func busy_rescuing() -> bool:
	return person != null


## The callout for an order refused while someone is being brought down.
func busy_text() -> String:
	return tr("radio.ladder.busy_rescue") if job == Job.CARRY else tr("radio.ladder.basket_busy")


## Normal and harder: the player runs legs, boarding and aiming; Easy (and the autopilot behind the
## main menu) leaves the whole job to the truck.
func manual() -> bool:
	return game.difficulty > 0 and not game.demo


## The player changed the difficulty during the shift. A truck on its way decides when it parks (on_parked);
## one with its crew aboard, packing up or still deploying goes on as it is.
func difficulty_changed() -> void:
	if not _stands():
		return
	if not manual():
		# The steps it waited for come by themselves now: boarding once the legs are down, or the whole set-up.
		if job == Job.IDLE and (legs_down() or (not _packed and (work_bld >= 0 or work_victim != null or work_fallen != null))):
			job = Job.SETUP
		return
	if job == Job.SETUP and rig.is_stowed() and not rig.busy():
		job = Job.IDLE  # not begun yet: the legs are the player's part now
	if _watch:  # packed up by itself: waits like any parked truck
		_packed = false
		_watch = false
	_look = 0.0


## What the truck waits for, as the icon that shows it: "ladder_legs" and "ladder_board" (Normal and harder,
## the player's part), "pipe_dry" (set up at a fire without water), or "".
func next_step() -> String:
	if van.at_home or not van.path.is_empty() or job == Job.LEAVING:
		return ""
	if manual() and rig.is_stowed():
		return "ladder_legs" if _needed and job == Job.IDLE and not _packed and _is_settled else ""
	if manual() and rig.is_deployed() and job == Job.IDLE and not crew_aboard() and not rig.crew_walking() and not rig.busy():
		return "ladder_board"
	if job == Job.WORK and crew_aboard() and rig.gun_out() and hose_st in [Hose.NONE, Hose.ON] and not wet() \
			and _fire_to_reach().x >= 0:
		return "pipe_dry"
	return ""


## The basket crew stands in the basket: the gun may spray and the ladder may be directed.
func crew_aboard() -> bool:
	return rig.crew_in_basket >= LT.CREW and not rig.crew_walking()


## Legs out (deploying or deployed): a map tap directs the ladder instead of driving the truck.
func legs_down() -> bool:
	return not rig.is_stowed()


# ---------------------------------------------------------------- orders

## Player order (or the autopilot): go to tile c / victim v. A hydrant or parked engine in reach is
## picked as the water source instead. Returns true when the order was taken.
func order(c: Vector2i, v: Node3D, drive: Callable) -> bool:
	if not van.at_home and van.path.is_empty():
		var src = _source_at(c)
		if src != null:
			return pick_source(src)
	if person != null and is_instance_valid(person) and (v == person or (v == null and person.cell == c)):
		return true  # already fetching them
	if person != null:
		game.callout(busy_text(), "hourglass", van)
		return false
	if lift != null:
		game.callout(tr("radio.ladder.tree_on_sling"), "hourglass", van)
		return false
	if v == null or not _fetchable(v):  # sent to a building: for whoever in it can be fetched, unless it is about the fire
		var inside: Node3D = null
		if rig.mode == LT.Mode.RESCUE and not (legs_down() and game.grid.is_burning(c)) \
				or rig.mode == LT.Mode.ATTACK and not legs_down() and not _building_burns(c):  # (set up, a tap points the gun)
			inside = _person_in_building(c)
		if inside != null:
			v = inside
			c = v.cell
	if v != null and _fetchable(v) and rig.mode == LT.Mode.ATTACK:
		game.station_mgr._set_ladder_mode(van, "rescue")
	var aim: Vector2i = v.cell if v != null else c
	# Legs down: a tap only ever directs the ladder. Packing up is the player's call (Legs, or the crew
	# off the basket with Board); the autopilot of the demo still moves the truck on.
	if not van.at_home and van.path.is_empty() and legs_down() and job != Job.LEAVING and not game.demo:
		if manual():
			return aim_at(aim, v)
		if person != null or job in [Job.UP, Job.STEP_IN, Job.DOWN, Job.STEP_OUT, Job.CARRY, Job.CREW_BACK]:
			game.callout(tr("radio.ladder.busy_rescue"), "hourglass", van)
			return false
		if not crew_aboard() or rig.crew_walking():
			game.callout(tr("radio.ladder.crew_boarding_wait"), "hourglass", van)
			return false
		job = Job.WORK  # set up with the crew aboard: whatever the job was doing, the player's tap leads
		if not can_reach(aim):
			game.callout(tr("radio.ladder.outside_ring_move"), "let_go", van)
			return false
		return _reach_from_here(aim, v)
	_moved_for.clear()
	var b: int = game.grid.bld[game.grid.idx(v.cell if v != null else c)]
	var fire := c if v == null and not manual() and rig.mode == LT.Mode.ATTACK and game.grid.is_burning(c) \
		else Vector2i(-1, -1)
	var tree := _fallen_at(c) if v == null else null
	if ready_to_drive():
		_set_work(b, v, fire, tree)
		return drive.call(c, v)
	leave(func() -> void:
		_set_work(b, v, fire, tree if is_instance_valid(tree) else null)
		drive.call(c, v))
	game.callout(tr("radio.ladder.packing_then_drive"), "hourglass", van)
	return true


## Easy (the job runs by itself): a tap on tile c within reach of the set-up ladder. Rescue mode fetches
## a person waiting high up there; otherwise the basket swings toward c and the gun takes that fire first.
func _reach_from_here(c: Vector2i, v: Node3D = null) -> bool:
	if rig.mode == LT.Mode.RESCUE:
		var hv := _high_victim_at(c, v)
		if hv != null:
			return _fetch(hv)
	work_bld = game.grid.bld[game.grid.idx(c)]
	_brought_for = Vector2i(-1, -1)
	aim_cell = c  # the player's pick holds (gun and basket) while that tile burns, then the job takes over
	if game.grid.is_burning(c):
		target = c
		_retarget = RETARGET
	_reach_toward(c)
	return true


func _set_work(b: int, v: Node3D, fire := Vector2i(-1, -1), tree: Node3D = null) -> void:
	work_fire = fire
	work_fallen = tree
	_packed = false
	_watch = false
	_worked = false
	_told.clear()
	_told_saw = false
	work_bld = b
	work_victim = v
	_skip.clear()
	job = Job.IDLE


## Pack up, then call `then`: crew out of the basket, ladder stowed, hose rolled back.
func leave(then: Callable) -> void:
	_then = then
	_watch = false
	rig.lent = false
	_drop_lift()
	job = Job.LEAVING
	work_bld = -1
	work_victim = null
	work_fallen = null
	work_fire = Vector2i(-1, -1)
	aim_cell = Vector2i(-1, -1)


## On its way (crew_transport._drive_to): says so when the ladder reaches the person from no place it could park at.
func on_way() -> void:
	if work_victim != null and is_instance_valid(work_victim) and not _is_cat(work_victim) and _fetchable(work_victim) \
			and van.drop.x >= 0 and not reaches_from_tile(van.drop):
		if work_victim.needs_ladder():
			_tell("radio.ladder.no_place")
			return
		_tell("radio.ladder.no_place_crew")  # inside, not at a high window: a rescue crew gets to them
		if game.selected == van:
			game.hud.help_signal.answer_at({"ok": false, "role": false, "sent": {"type": van.vtype, "badge": "mode_rescue"},
				"helpers": [UnitHelp.helper_for(game, "rescue")]}, game.cell_to_world(work_victim.cell))


## The truck stopped at its job (crew_transport._arrived): set up there.
func on_parked() -> void:
	_skip.clear()
	_needed = false
	aim_cell = Vector2i(-1, -1)
	if manual():
		job = Job.IDLE  # the player deploys the legs and boards the crew
	elif work_bld >= 0 or work_victim != null or work_fallen != null:
		job = Job.SETUP


# ---------------------------------------------------------------- manual control (Normal and harder)

## Parked at the kerb, not driving, not backing out.
func _stands() -> bool:
	return not van.at_home and van.path.is_empty() and van.is_parked()


## Legs button / key G: deploy the outriggers, or (already down) pack up where the truck stands.
## Returns true when the order was taken.
func toggle_legs() -> bool:
	if not _stands():
		game.callout(tr("radio.ladder.park_first"), "let_go", van)
		return false
	if job == Job.LEAVING or rig.busy() or rig.crew_walking():
		game.callout(tr("radio.ladder.wait_moving"), "hourglass", van)
		return false
	if rig.is_stowed():
		rig.deploy()
		_packed = false
		_watch = false
		job = Job.IDLE
		game.callout(tr("radio.ladder.legs_down"), "ladder_board", van, null, false, _boarded)
		return true
	if person != null:
		game.callout(busy_text(), "hourglass", van)
		return false
	leave(Callable())
	game.callout(tr("radio.ladder.packing_full"), "hourglass", van)
	return true


## Board button / key B: the two basket crew climb out of the cab and step into the basket. Pressed with
## the crew aboard, they come off the basket and the truck packs up (the same as Legs).
func board_crew() -> bool:
	if crew_aboard() and legs_down():
		return toggle_legs()
	if not _stands() or not rig.is_deployed() or rig.busy() or job == Job.LEAVING:
		game.callout(tr("radio.ladder.legs_first"), "ladder_legs", van, null, false,
			func() -> bool: return not rig.is_stowed() or not _stands())
		return false
	if crew_aboard():
		game.callout(tr("radio.ladder.already_boarded"), "ladder_board", van)
		return false
	if rig.crew_walking() or not rig.go_ground():
		return false
	job = Job.BOARD
	game.callout(tr("radio.ladder.boarding"), "ladder_board", van)
	return true


## Map tap with the legs down: turn the ladder toward tile c. Attack mode: the gun puts out the fire
## there. Rescue mode: a person waiting high up on that tile is fetched. Refused (with a callout)
## before the crew is aboard, while the ladder moves on its own, or when c is out of reach.
## person_there: the person tapped, fetched before anyone else near c.
func aim_at(c: Vector2i, person_there: Node3D = null) -> bool:
	if not rig.is_deployed() or job == Job.LEAVING:
		game.callout(tr("radio.ladder.wait_legs"), "hourglass", van)
		return false
	if not crew_aboard() or job == Job.BOARD:
		game.callout(tr("radio.ladder.board_first"), "ladder_board", van, null, false, _boarded)
		return false
	if job != Job.WORK and job != Job.IDLE:
		game.callout(tr("radio.ladder.busy_rescue"), "hourglass", van)
		return false
	var v := _high_victim_at(c, person_there)
	if v != null and (rig.mode == LT.Mode.RESCUE or not game.grid.is_burning(c)):
		if rig.mode == LT.Mode.ATTACK:
			game.station_mgr._set_ladder_mode(van, "rescue")
		return _fetch(v)
	var tree := _fallen_at(c)
	if tree != null:
		work_fallen = tree
		_told_saw = false
		if _try_lift(tree):
			return true
		if tree.liftable().is_empty():
			game.callout(tr("radio.ladder.waiting_saw"), "hourglass", van)
			_told_saw = true
			return true
		game.callout(tr("radio.ladder.no_tree_piece"), "let_go", van)
		return false
	if not can_reach(c):
		game.callout(tr("radio.ladder.outside_ring"), "let_go", van)
		return false
	var g: Dictionary = _pose_toward(c)
	aim_cell = c
	_aim_left = AIM_HOLD
	target = Vector2i(-1, -1)
	_brought_for = Vector2i(-1, -1)
	_gun_look = 0.0
	job = Job.WORK
	if not g.is_empty():
		rig.move_to(g.turn, g.elev, g.ext)  # the nearest pose on that heading when it can't get all the way
	return true


## Tile c lies within the ladder's reach: no more than REACH tiles from the turntable, and its flames no
## more than a storey above the highest basket.
func can_reach(c: Vector2i) -> bool:
	if not game.grid.in_bounds(c):
		return false
	var fp := _impact(c)
	var top: float = rig.global_position.y + (LT.HINGE_H + LT.ladder_length(1.0) * sin(deg_to_rad(LT.ELEV_MAX))) * LT.U
	if from_truck(c) > REACH or fp.y > top + game.FLOOR_HEIGHT:
		return false
	# Raised to the height of the flames the ladder reaches less far out.
	var pose := _pose_toward(c)
	return pose.is_empty() or from_truck(c) <= JET_REACH \
		+ (LT.ladder_length(pose.ext) * cos(deg_to_rad(pose.elev)) + LT.BASKET_MID) * LT.U / game.TILE


## Tiles from the middle of the basket to the middle of tile c, flat: what JET_REACH is measured against.
func from_basket(c: Vector2i) -> float:
	var d: Vector3 = game.cell_to_world(c) - rig.basket.global_transform * Vector3(0.0, 0.0, -LT.BASKET_MID * LT.U)
	return Vector2(d.x, d.z).length() / game.TILE


## Tiles from the turntable to the middle of tile c, flat.
func from_truck(c: Vector2i) -> float:
	var p: Vector3 = game.cell_to_world(c)
	var axis := axis_point()
	return Vector2(p.x - axis.x, p.z - axis.z).length() / game.TILE


## The turntable's axis on the ground (world): the centre of the reach.
func axis_point() -> Vector3:
	return rig.to_global(LT.pt(LT.AXIS_A, 0.0, 0.0))


## Everyone the basket may fetch: people at high windows and cats up trees (cat_call.gd's Cat reads
## like a person waiting high up; see _is_cat).
func _high_waiting() -> Array:
	var out: Array = game.victims.duplicate()
	for k in game.cat_calls:
		if is_instance_valid(k):
			out.append(k.cat)
	return out


## Person p is a cat from a tree: it leaves the basket for the child, not the ambulance.
func _is_cat(p: Node3D) -> bool:
	return p.has_method("call_child")


## The basket can go for v: waiting at a high window or up a tree, or inside a building with no rescue
## crew (or other ladder truck) on its way to them.
func _fetchable(v: Node3D) -> bool:
	return is_instance_valid(v) and not _taken(v) and (v.needs_ladder() or _inside(v))


func _inside(v: Node3D) -> bool:
	return not _is_cat(v) and v.can_come_to_window() and not game._rescue_taken(v, van.crew)


## Someone the basket can fetch (_fetchable) on tile c (or right next to it), or null; `first`, the person
## tapped, before anyone else.
func _high_victim_at(c: Vector2i, first: Node3D = null) -> Node3D:
	if first != null and _fetchable(first):
		return first
	var best: Node3D = null
	var best_d := 1.5
	for v in _high_waiting():
		if not _fetchable(v):
			continue
		var d := Vector2(v.cell - c).length()
		if d <= best_d:
			best_d = d
			best = v
	return best


## Something burns in the building on tile c.
func _building_burns(c: Vector2i) -> bool:
	var g = game.grid
	var b: int = g.bld[g.idx(c)] if g.in_bounds(c) else -1
	return b >= 0 and g.building_tiles[b].any(func(t: Vector2i) -> bool: return g.is_burning(t))


## The person nearest tile c in the building there whom the basket can fetch, or null.
func _person_in_building(c: Vector2i) -> Node3D:
	var g = game.grid
	var b: int = g.bld[g.idx(c)] if g.in_bounds(c) else -1
	var best: Node3D = null
	var best_d := INF
	for v in game.victims:
		if b < 0 or g.bld[g.idx(v.cell)] != b or not _fetchable(v):
			continue
		var d := Vector2(v.cell - c).length()
		if d < best_d:
			best_d = d
			best = v
	return best


## Send the basket up to victim v's window (then the usual step in, ride down, walk to the kerb).
func _fetch(v: Node3D) -> bool:
	if not _bring_to_window(v):
		game.callout(tr("radio.ladder.outside_ring" if manual() else "radio.ladder.outside_ring_move"), "let_go", van)
		return false
	var g: Dictionary = LT.pose_for(rig.to_local(_window_point(v)))
	if not g.ok:
		game.callout(tr("radio.ladder.floor_out_of_reach") % v.storey, "let_go", van)
		return false
	person = v
	rig.lent = false  # the gun folds away on the way up: the flap opens for them
	aim_cell = Vector2i(-1, -1)
	rig.move_to(g.turn, g.elev, g.ext)
	job = Job.UP
	return true


## Someone inside a building comes to the window the ladder reaches best from here; true for anyone
## already at one. False when it reaches none of their building's windows.
func _bring_to_window(v: Node3D) -> bool:
	if v.needs_ladder():
		return true
	var w := _window_here(v)
	if w.is_empty():
		if van.crew != null and is_instance_valid(van.crew) and van.crew.target_victim == v:
			van.crew.target_victim = null  # left to the rescue crews
		return false
	v.go_to_window(w.cell, w.storey, w.face)
	return true


## The outside walls of v's building where they could come to a window: [{cell, face}]. Burning tiles are
## left out, except the one they are on.
func _walls_of(v: Node3D) -> Array:
	var g = game.grid
	var out: Array = []
	for c: Vector2i in g.building_tiles[g.bld[g.idx(v.cell)]]:
		if c != v.cell and g.is_burning(c):
			continue
		for d: Vector2i in g.DIRS:
			var n := c + d
			if g.in_bounds(n) and g.mat[g.idx(n)] != D.Mat.BUILDING:
				out.append({"cell": c, "face": Vector3(d.x, 0, d.y)})
	return out


## The highest floor of tile c someone inside comes to a window on: people above it are at a window
## from the start (incident_director._place_high).
func _top_window(c: Vector2i) -> int:
	return clampi(game.tile_storeys[game.grid.idx(c)], 1, D.LADDER_STOREYS - 1)


## The rig's transform with the truck parked on kerb tile c facing `fwd` (crew_transport.park_point).
func _rig_at(c: Vector2i, fwd: Vector3) -> Transform3D:
	return Transform3D(Basis.looking_at(fwd, Vector3.UP), van.park_point(c))


## The window of v's building the ladder reaches best from where the truck stands: {cell, face, storey},
## or {}. The ladder comes from in front of the wall with nothing in between; then clear of trees, near
## to where they are, and high up.
func _window_here(v: Node3D) -> Dictionary:
	var trees := _trees_near()
	var best := {}
	var best_score := INF
	for w in _walls_of(v):
		var top := _top_window(w.cell)
		for s in range(top, 0, -1):
			var win: Vector3 = v.window_at(w.cell, s, w.face)
			if not _faces_window(win, w.face, w.cell, rig.global_transform):
				break  # the same on every floor
			var pose: Dictionary = LT.pose_for(rig.to_local(_basket_at(win, w.face, s, rig.global_transform)))
			if not pose.ok:
				continue
			var score: float = _ladder_hits(trees, pose.turn, pose.elev, pose.ext) * 100.0 \
				+ Vector2(w.cell - v.cell).length() + (top - s) * 2.0
			if score < best_score:
				best_score = score
				best = {"cell": w.cell, "face": w.face, "storey": s}
	return best


## With the rig at `at` (its transform), the turntable stands out in front of the wall of the window at
## `win` (tile `own`, facing `face`), with nothing built in between.
func _faces_window(win: Vector3, face: Vector3, own: Vector2i, at: Transform3D) -> bool:
	var a := at * LT.pt(LT.AXIS_A, 0.0, 0.0)
	var axis := Vector2(a.x, a.z)
	var flat := Vector2(win.x, win.z)
	return (axis - flat).dot(Vector2(face.x, face.z)) >= game.TILE * 0.5 and _clear_line(axis, flat, own)


## Where the basket floor stops for a window at `win` (world), `s` storeys up in a wall facing `face`, with
## the rig at `at` (its transform). The ground floor is below the lowest basket: there it stops as low as the ladder gets, up to GROUND_LIFT
## higher, and they climb up.
func _basket_at(win: Vector3, face: Vector3, s: int, at: Transform3D) -> Vector3:
	var p := win + face * 0.6 * LT.U - Vector3(0.0, LT.GUN_FLOOR * LT.U, 0.0)
	if s > 1:
		return p
	var up := 0.0
	var local := at.affine_inverse()
	while up <= GROUND_LIFT:
		var q := p + Vector3(0.0, up, 0.0)
		if LT.pose_for(local * q).ok:
			return q
		up += 0.1
	return p


## The player picks the gun's agent (the hose still brings the water it is mixed with or replaced by).
func set_agent(a: int) -> void:
	if a == agent:
		return
	agent = a
	if spray_fx:
		spray_fx.queue_free()
		spray_fx = null  # made again in the new agent's colour on the next spray
	target = Vector2i(-1, -1)
	_retarget = 0.0
	_told.erase("radio.ladder.wrong_agent")
	game.callout(tr("radio.ladder.gun_agent") % tr(D.AGENT_NAMES[a]), Icons.agent(a), van)


## Hook the hose to `src` (a WaterPoint or a parked engine) if it is in reach of an intake.
func pick_source(src) -> bool:
	if src == source and hose_st != Hose.NONE:
		return true
	var reach := _reach_of(src)
	if reach.dist > reach.max:
		game.callout(tr("radio.ladder.source_too_far") % [_src_name(src), int(reach.max)], "let_go", van)
		return false
	if src is WaterPointScript and game.outlets_used(src) >= src.max_outlets():
		game.callout(tr("radio.ladder.hydrant_full"), "pipe_dry", van)
		return false
	if not (src is WaterPointScript) and not _engine_can_feed(src):
		game.callout(tr("radio.ladder.engine_cannot_feed"), "pipe_dry", van)
		return false
	_drop_source()
	_hook(src, reach.side)
	game.callout(tr("radio.ladder.hose_to") % _src_name(src), "pipe", van)
	return true


## Source src (a hydrant or an engine) could feed the truck now: parked out, within the hose's reach.
func in_reach(src) -> bool:
	if van.at_home or not van.path.is_empty() or src == null:
		return false
	if not (src is WaterPointScript) and not _engine_can_feed(src):
		return false
	var r := _reach_of(src)
	return r.dist <= r.max


func _src_name(src) -> String:
	return src.supply_name() if src is WaterPointScript else tr("supply.engine")


# ---------------------------------------------------------------- every frame

func advance(delta: float) -> void:
	_sync_closed()
	var axis := axis_point()
	_is_settled = _stands() and van.position.distance_to(van.park_pos) <= 0.05 and axis.distance_to(_axis_was) < 0.002
	_axis_was = axis
	_check_problems(delta)
	if van.at_home:
		_show_glows(false)
		_show_reach(false)
		return
	_hose_step(delta)
	_auto_hook()
	_job_step(delta)
	_spray(delta)
	_show_glows(game.selected == van and van.path.is_empty())
	_show_reach(game.selected == van and van.path.is_empty() and van.is_parked())


# ---------------------------------------------------------------- water

## World point of the intake on side s (1 right, -1 left).
func intake(s: float) -> Vector3:
	return rig.to_global(LT.pt(INTAKE_A, s * (LT.HALF_W + 0.1), INTAKE_H))


## Where the hose couples at the source: the hydrant's anchor, or the engine's side facing the truck.
func _anchor(src) -> Vector3:
	if src is WaterPointScript:
		return src.hose_anchor()
	var p: Vector3 = src.global_position
	var to: Vector3 = van.global_position - p
	to.y = 0.0
	return p + to.normalized() * 0.55 + Vector3(0.0, 0.35, 0.0) if to.length() > 0.01 else p


## {dist, max, side}: tiles from the nearer intake to source src, the hose's reach for that kind.
func _reach_of(src) -> Dictionary:
	var a: Vector3 = _anchor(src)
	var best := INF
	var s := 1.0
	for k in [1.0, -1.0]:
		var d: float = Vector2(intake(k).x - a.x, intake(k).z - a.z).length() / game.TILE
		if d < best:
			best = d
			s = k
	return {"dist": best, "max": HYDRANT_REACH if src is WaterPointScript else ENGINE_REACH, "side": s}


func _engine_can_feed(e) -> bool:
	return e != null and is_instance_valid(e) and e.alive and e.kind == MobileUnit.Kind.ENGINE and not e.at_home \
		and e.path.is_empty() and e.backing == 0 and e.tank_max() > 0.0 \
		and (e.feeding == null or e.feeding == van or not is_instance_valid(e.feeding))


func _source_ok(src) -> bool:
	if src == null or not is_instance_valid(src) or src.is_queued_for_deletion():
		return false
	if src is WaterPointScript:
		return true
	return src.alive and src.path.is_empty() and not src.at_home and not src.is_packing()  # packing: about to drive off


## A hydrant on tile c, or a parked engine standing there (null otherwise).
func _source_at(c: Vector2i):
	for wp in game.water_points:
		if wp.cell == c and wp.kind == D.Src.HYDRANT and not wp.broken:
			return wp
	for u in game.units:
		if is_instance_valid(u) and u.kind == MobileUnit.Kind.ENGINE and u.alive and (u.cell == c or u.covers(c)) and u.path.is_empty():
			return u
	return null


## Sources in reach of an intake: [{src, dist}], nearest first.
func sources_in_reach() -> Array:
	var out: Array = []
	for wp in game.water_points:
		if wp.kind != D.Src.HYDRANT or wp.broken:
			continue
		var r := _reach_of(wp)
		if r.dist <= r.max and (wp == source or game.outlets_used(wp) < wp.max_outlets()):
			out.append({"src": wp, "dist": r.dist})
	for u in game.units:
		if is_instance_valid(u) and _engine_can_feed(u):
			var r := _reach_of(u)
			if r.dist <= r.max:
				out.append({"src": u, "dist": r.dist})
	out.sort_custom(func(x, y): return x.dist < y.dist)
	return out


## Parked with no hose: the nearest hydrant in reach hooks up by itself. Under manual control only
## while the legs are down, so a truck packed up with Legs stays ready to drive off at once.
## With no hydrant in reach, an engine beside it that has water feeds it, but only once the gun is
## ready at a fire: until then the engine keeps its water to itself.
func _auto_hook() -> void:
	if hose_st != Hose.NONE or not van.path.is_empty() or van.backing > 0 or job == Job.LEAVING:
		return
	if manual() and not legs_down():
		return
	if _packed or not van.is_parked():
		return
	for s in sources_in_reach():
		if s.src is WaterPointScript:
			_hook(s.src, _reach_of(s.src).side)
			return
	for s in sources_in_reach():
		if not (s.src is WaterPointScript) and _source_ok(s.src) and (s.src.wet or s.src.tank > 0.0):
			if next_step() == "pipe_dry":
				_hook(s.src, _reach_of(s.src).side)
			return


func _hook(src, s: float) -> void:
	source = src
	side = s
	hose_st = Hose.OUT
	hose_t = 0.0
	van.supply = src
	if not (src is WaterPointScript):
		src.feeding = van


## Let go of the current source (the hose rolls back).
func _drop_source() -> void:
	if hose_st == Hose.NONE:
		return
	hose_st = Hose.BACK


func _hose_step(delta: float) -> void:
	if hose_st != Hose.NONE and hose_st != Hose.BACK and not _source_ok(source):
		hose_st = Hose.BACK  # the engine drove off (or is gone): the hose rolls back
	match hose_st:
		Hose.OUT:
			hose_t = minf(1.0, hose_t + delta / HOOK_TIME)
			if hose_t >= 1.0:
				hose_st = Hose.ON
		Hose.BACK:
			hose_t = maxf(0.0, hose_t - delta / ROLL_TIME)
			if hose_t <= 0.0:
				_release()
	_draw_hose()


func _release() -> void:
	if source != null and is_instance_valid(source) and not (source is WaterPointScript) and source.feeding == van:
		source.feeding = null
	source = null
	van.supply = null
	hose_st = Hose.NONE
	hose.clear_line()


func _draw_hose() -> void:
	if hose_st == Hose.NONE or source == null or not is_instance_valid(source):
		hose.clear_line()
		return
	var a := intake(side)
	var b: Vector3 = _anchor(source)
	var out := a + rig.global_basis.x * side * 0.35
	out.y = 0.05
	var pts := PackedVector3Array([a, out, b])
	if hose_st == Hose.BACK:
		pts = PackedVector3Array([a, out, out.lerp(b, hose_t)])
	hose.set_line(pts, hose_t if hose_st == Hose.OUT else 1.0, wet())


# ---------------------------------------------------------------- gun

## Height (world) of the flames on tile c: the top storey's windows of a building, else low.
func flame_y(c: Vector2i) -> float:
	var i: int = game.grid.idx(c)
	if game.grid.bld[i] < 0:
		return 0.3
	var top: float = game._tile_top(i)
	var storeys: int = maxi(1, game.tile_storeys[i]) if i < game.tile_storeys.size() else 1
	return minf(top, (storeys - 1) * game.FLOOR_HEIGHT + game.FLOOR_HEIGHT * 0.55)


func basket_floor_y() -> float:
	return rig.basket.global_position.y + LT.GUN_FLOOR * LT.U


## The hottest fire water helps within JET_REACH tiles of the basket, no more than a storey above it.
func find_gun_target() -> Vector2i:
	var g = game.grid
	var center: Vector2i = game.world_to_cell(rig.basket.global_position)
	var top: float = basket_floor_y() + game.FLOOR_HEIGHT
	var best := Vector2i(-1, -1)
	var best_score := -INF
	var r := int(ceil(JET_REACH))
	for y in range(center.y - r, center.y + r + 1):
		for x in range(center.x - r, center.x + r + 1):
			var n := Vector2i(x, y)
			if not g.in_bounds(n) or not g.is_burning(n) or not g.agent_helps(n, agent) or _no_swing.has(n):
				continue
			var dist := from_basket(n)
			if dist > JET_REACH or flame_y(n) > top or from_truck(n) > REACH:
				continue
			var score: float = g.intensity[g.idx(n)] * 10.0 - dist
			if score > best_score:
				best_score = score
				best = n
	return best


## Manual control: the tile the player pointed at, while it burns, water helps and the jet reaches it.
func _manual_target() -> Vector2i:
	var g = game.grid
	if aim_cell.x < 0 or not g.in_bounds(aim_cell) or not g.is_burning(aim_cell) or not g.agent_helps(aim_cell, agent):
		return Vector2i(-1, -1)
	if from_basket(aim_cell) > JET_REACH or from_truck(aim_cell) > REACH or flame_y(aim_cell) > basket_floor_y() + game.FLOOR_HEIGHT:
		return Vector2i(-1, -1)
	return aim_cell


## Swivel head angles toward world point p: {yaw (clockwise, as the rig counts it), pitch}. Measured
## from where the barrel points now, so the result holds whatever the basket's own frame, and at the head's
## pivot: the nozzle moves as the head turns, and close to a fire the angle from there would never settle.
func _aim_angles(p: Vector3) -> Dictionary:
	var f: Vector3 = rig.nozzle().dir
	f.y = 0.0
	var d: Vector3 = p - rig.gun_head.global_position
	var flat := Vector3(d.x, 0.0, d.z)
	if f.length() < 0.001 or flat.length() < 0.001:
		return {"yaw": rig.gun_yaw, "pitch": 0.0}
	var ccw := atan2(f.normalized().cross(flat.normalized()).y, f.normalized().dot(flat.normalized()))
	return {"yaw": rig.gun_yaw - rad_to_deg(ccw), "pitch": rad_to_deg(atan2(d.y, flat.length()))}


func _impact(c: Vector2i) -> Vector3:
	var p: Vector3 = game.cell_to_world(c)
	p.y = flame_y(c)
	return p


func _spray(delta: float) -> void:
	spraying = false
	if not rig.gun_ready() or not wet() or not crew_aboard():
		if rig.gun_ready() and crew_aboard() and hose_st in [Hose.NONE, Hose.ON] and job == Job.WORK \
				and not _told.has("radio.ladder.no_water") and _fire_to_reach().x >= 0:
			_tell("radio.ladder.no_water")
		target = Vector2i(-1, -1)  # the gun stays locked until the basket crew is aboard
		return
	_retarget -= delta
	var g = game.grid
	if target.x < 0 or not g.is_burning(target) or _retarget <= 0.0:
		_retarget = RETARGET
		# The player's tile first, else the hottest fire in reach.
		target = _manual_target()
		if target.x < 0:
			target = find_gun_target()
	if target.x < 0:
		return
	var p := _impact(target)
	var a := _aim_angles(p)
	if absf(a.yaw) > LT.GUN_YAW_MAX:
		if manual() and aim_cell.x >= 0 and target != aim_cell:
			target = Vector2i(-1, -1)  # the player holds the ladder on another tile
			return
		# Out of the swivel head's swing: bring the basket round to face the fire from the turntable.
		if not rig.busy() and job != Job.LEAVING and person == null and not rig.crew_walking():
			if _brought_for == target:
				_no_swing[target] = true  # moved round once already and still out of the swing: another fire first
				target = Vector2i(-1, -1)
				_brought_for = Vector2i(-1, -1)
				return
			_brought_for = target
			_reach_toward(target)
		return
	rig.aim_gun(a.yaw, a.pitch)
	if absf(rig.gun_yaw - a.yaw) > 6.0:
		return  # still swinging round
	var noz: Dictionary = rig.nozzle()
	if spray_fx == null:
		spray_fx = game.make_spray_fx(self, agent)
	if spray_fx:
		spray_fx.aim(noz.pos, p)
	game.spray(noz.pos, target, agent, D.ENGINE_FLOW * game.career.mult("pump") * delta)
	spraying = true
	if not (source is WaterPointScript) and not source.wet:
		source.tank = maxf(0.0, source.tank - delta * source.tank_max() / ENGINE_FEED_SECS)


# ---------------------------------------------------------------- the job

func _job_step(delta: float) -> void:
	match job:
		Job.IDLE:
			# Parked without a job, e.g. sent to a road tile: people in reach are one, then a building on fire.
			if not _is_settled or (_packed and not _watch) or not rig.is_stowed():
				return
			if manual():
				_say_parked(delta)
			elif _take_person_here(delta) or _take_fire_here():
				_packed = false
				job = Job.SETUP
			elif work_victim == null and _look == LOOK_TIME and not game.demo and _someone_beside():
				_tell("radio.ladder.not_from_here" if rig.mode == LT.Mode.RESCUE else "radio.ladder.switch_to_rescue")
		Job.LEAVING:
			_leaving()
		Job.SETUP:
			if not _is_settled:
				return  # still pulling over to the kerb and lining up with the road
			if rig.is_stowed() and not rig.busy():
				if _nobody_in_reach():
					if not _said_no_place():
						_tell("radio.ladder.not_from_here")
					work_victim = null
					work_bld = -1
					job = Job.IDLE
					return
				rig.deploy()
			elif rig.is_deployed() and not rig.busy():
				job = Job.BOARD
				if rig.crew_in_basket < LT.CREW:
					rig.go_ground()
		Job.BOARD:
			if not rig.busy() and not rig.crew_walking() and rig.crew_in_basket >= LT.CREW:
				job = Job.WORK
				_repos = 0.0
				if manual():
					rig.leave_ground()  # basket up off the ground, ready for the player's first tap
		Job.WORK:
			_work(delta)
		Job.UP:
			if person == null or not is_instance_valid(person) or not person.needs_ladder():
				person = null  # lost while the basket was on its way up
				job = Job.WORK
			elif not rig.busy() and rig.gun <= 0.0:
				rig.set_flap_open(true)
				_start_step_in()
		Job.STEP_IN:
			if rig.busy():
				return
			if _walk_person(delta):
				_board_person()
		Job.DOWN:
			if not rig.busy() and not rig.crew_walking():
				_start_step_out()
		Job.LIFT_UP, Job.LIFT_HOOK, Job.LIFT_CARRY, Job.LIFT_SET:
			_lift_step(delta)
		Job.STEP_OUT:
			if person == null or not is_instance_valid(person):
				person = null
				job = Job.WORK
			elif person.picked_up():  # the child came to the basket and took the cat
				_person_out()
		Job.CARRY:
			if person == null or not is_instance_valid(person):
				person = null
				_carrier = null
				rig.crew_carry_back()
				job = Job.CREW_BACK
			elif _carrier == null or not is_instance_valid(_carrier) or rig.carry_arrived():
				if _carrier != null and is_instance_valid(_carrier):
					_on_shoulder()
				_person_out()
			else:
				_on_shoulder()
		Job.CREW_BACK:
			if crew_aboard():
				rig.set_flap_open(false)
				job = Job.WORK


func _work(delta: float) -> void:
	if not rig.is_deployed() or rig.busy() or rig.crew_walking() or rig.crew_in_basket < LT.CREW:
		return
	if manual() and work_fallen != null and _fallen_work():
		return
	_try_again(delta)
	if rig.mode == LT.Mode.ATTACK and _people_after_fire():
		game.station_mgr._set_ladder_mode(van, "rescue")
	if rig.mode == LT.Mode.RESCUE:
		var v := _next_high_victim()
		if v != null:
			if not _bring_to_window(v):
				_skip[v] = true
				_tell("radio.ladder.not_from_here")
				return
			var g: Dictionary = LT.pose_for(rig.to_local(_window_point(v)))
			if not g.ok:
				_skip[v] = true
				game.callout(tr("radio.ladder.floor_out_of_reach") % v.storey, "let_go", van)
				return
			_done_t = 0.0
			rig.lent = false
			person = v
			rig.move_to(g.turn, g.elev, g.ext)
			job = Job.UP
			return
		if _take_person_here(delta) or _fallen_work():
			_done_t = 0.0
			return
	elif find_gun_target().x < 0 and work_fire.x < 0 and aim_cell.x < 0 and _fallen_work():
		return
	_gun_work(delta)
	_done_step(delta)


## Now and then: people the ladder did not get to (_skip) but does by now, e.g. because the fire at their
## window is out, count again.
func _try_again(delta: float) -> void:
	_again -= delta
	if _again > 0.0:
		return
	_again = LOOK_TIME
	for v in _skip.keys():
		if not is_instance_valid(v) or (_fetchable(v) and _reaches_person(v) \
				and (_is_cat(v) or not v.needs_ladder() or LT.pose_for(rig.to_local(_window_point(v))).ok)):
			_skip.erase(v)


## Attack mode: no fire in reach that the crew could fight (none left, wrong agent, no water), but someone the
## basket can fetch. Checked with _try_again's look.
func _people_after_fire() -> bool:
	if _again < LOOK_TIME or game.demo or rig.lent or hose_st == Hose.OUT:
		return false
	if wet() and _fire_to_reach().x >= 0:
		return false
	return _nearest_in_reach() != null


## The crew in the basket fights fires in reach: first the one the truck was sent to, then the player's
## tapped one, else the nearest. In rescue mode the gun is only lent for it (_lend_gun).
func _gun_work(delta: float) -> void:
	_lend_gun(delta)
	if not rig.gun_ready():
		return
	if work_fire.x >= 0:
		var sent_to := work_fire
		work_fire = Vector2i(-1, -1)
		if game.grid.is_burning(sent_to) and game.grid.agent_helps(sent_to, agent) and can_reach(sent_to):
			_reach_from_here(sent_to)
			return
	# The player's tapped fire holds the basket while it burns; on Normal any other tile tapped does for AIM_HOLD.
	if aim_cell.x >= 0:
		if game.grid.is_burning(aim_cell):
			_aim_burnt = true
			if not _told.has("radio.ladder.wrong_agent") and not game.grid.agent_helps(aim_cell, agent) \
					and _fire_to_reach().x < 0:
				_tell("radio.ladder.wrong_agent")
			return
		_aim_left -= delta
		if manual() and not _aim_burnt and _aim_left > 0.0:
			return
		aim_cell = Vector2i(-1, -1)
	_aim_burnt = false
	# No fire in the gun's reach: move the basket toward the nearest one (now and then).
	_repos -= delta
	if _repos > 0.0 or find_gun_target().x >= 0:
		return
	_repos = REPOSITION
	var fire := _fire_to_reach()
	if fire.x >= 0:
		_no_swing.clear()
		_reach_toward(fire)
	elif _fire_to_reach(true).x >= 0:
		_tell("radio.ladder.wrong_agent")


## Rescue mode: the gun comes up while a fire burns in reach and nobody there needs the basket.
func _lend_gun(delta: float) -> void:
	if rig.mode != LT.Mode.RESCUE:
		rig.lent = false
		return
	_gun_look -= delta
	if _gun_look > 0.0:
		return
	_gun_look = LOOK_TIME
	rig.lent = _nearest_in_reach() == null and _fire_to_reach(true).x >= 0


## Easy, rescue mode, after bringing someone down: with nothing left to do here for DONE_WAIT the truck
## packs up and stays, ready to leave. For someone it could not reach it moves to where it can.
func _done_step(delta: float) -> void:
	if manual() or not _worked or rig.mode != LT.Mode.RESCUE or rig.lent or game.demo or work_fallen != null:
		_done_t = 0.0
		return
	_done_t += delta
	if _done_t < DONE_WAIT:
		return
	_done_t = 0.0
	var left := _left_behind()
	if left != null:
		_moved_for[left] = true
		_next_person = left
		leave(_go_to_next_person)
		game.callout(tr("radio.ladder.next_place"), "rescue", van)
		return
	var all: bool = not _skip.keys().any(func(v) -> bool: return is_instance_valid(v) and _fetchable(v))
	leave(Callable())
	_watch = true
	game.callout(tr("radio.ladder.all_down" if all else "radio.ladder.rest_not_from_here"), "st_ready" if all else "let_go", van)


## Packed up (_done_step): off to the place from which the ladder reaches _next_person.
func _go_to_next_person() -> void:
	var v: Node3D = _next_person if is_instance_valid(_next_person) else null
	_next_person = null
	if v == null or not _fetchable(v):
		_packed = true  # out by another way meanwhile: it stays where it is
		_watch = true
		return
	_set_work(game.grid.bld[game.grid.idx(v.cell)], v)
	van._drive_to(v.cell, v)


## Someone the ladder does not reach from here but does from another place (rescue_park), whom the truck
## has not moved for yet, or null.
func _left_behind() -> Node3D:
	for v in _skip:
		if not is_instance_valid(v) or _is_cat(v) or not _fetchable(v) or _moved_for.has(v):
			continue
		var was := work_victim
		work_victim = v
		var spot: Vector2i = van._drop_tile(v.cell)
		var ok: bool = spot.x >= 0 and spot != van.cell and reaches_from_tile(spot)
		work_victim = was
		if ok:
			return v
	return null


## Someone the basket could fetch waits in a building within BESIDE tiles of the truck.
func _someone_beside() -> bool:
	return game.victims.any(func(v: Node3D) -> bool:
		return _fetchable(v) and Vector2(v.cell - van.cell).length() <= BESIDE)


## Already said on the way that the ladder reaches the person from nowhere (on_way).
func _said_no_place() -> bool:
	return _told.has("radio.ladder.no_place") or _told.has("radio.ladder.no_place_crew")


## Callout `key`, once per order; one about a problem once each time the problem comes up. Its chip stays
## exactly as long as the message counts as given, so a problem that is back always has one.
func _tell(key: String) -> void:
	if _told.has(key):
		return
	var over := Callable()
	match key:
		"radio.ladder.parked":
			over = func() -> bool: return next_step() != "ladder_legs"
		"radio.ladder.no_water":
			over = _needs_no_water
		"radio.ladder.wrong_agent":
			over = _agent_fits.bind(agent)
	_told[key] = {"over": over, "secs": 0.0}
	game.callout(tr(key), PICTURES.get(key, ""), van, null, false,
		(func() -> bool: return not _told.has(key)) if over.is_valid() else Callable())


## Takes back the messages whose problem has been gone for PROBLEM_OVER: their chips go, and the problem is
## news when it returns. A shorter gap (trying the agents, a feeding engine's last drops) changes nothing.
func _check_problems(delta: float) -> void:
	_problem_look -= delta
	if _problem_look > 0.0:
		return
	var since := PROBLEM_LOOK - _problem_look
	_problem_look = PROBLEM_LOOK
	for key: String in _told.keys():
		var t: Dictionary = _told[key]
		if not t.over.is_valid():
			continue
		t.secs = t.secs + since if t.over.call() else 0.0
		if t.secs >= PROBLEM_OVER:
			_told.erase(key)


## The crew is aboard or on its way there, or the truck packs up: nobody waits for the Board button.
func _boarded() -> bool:
	return crew_aboard() or job != Job.IDLE


## The gun's agent is no longer `was`, or helps against a fire in reach, or none burns there.
func _agent_fits(was: int) -> bool:
	return agent != was or not _stands() or job == Job.LEAVING or _fire_to_reach().x >= 0 or _fire_to_reach(true).x < 0


## The gun has water, or nothing to use it on from here.
func _needs_no_water() -> bool:
	return wet() or not _stands() or job == Job.LEAVING or _fire_to_reach().x < 0


## Normal and harder: parked with something to do here, a callout says that the truck waits for its legs, that
## the ladder does not reach the person from here, or that the agent does not help on the fire here.
func _say_parked(delta: float) -> void:
	_look -= delta
	if _look > 0.0:
		return
	_look = LOOK_TIME
	_needed = false
	var rescue: bool = rig.mode == LT.Mode.RESCUE
	if _nobody_in_reach() or (work_victim == null and rescue and _nearest_in_reach() == null and _someone_beside()):
		if not _said_no_place():
			_tell("radio.ladder.not_from_here")
	elif work_bld >= 0 or work_victim != null or work_fallen != null or _fire_to_reach().x >= 0 \
			or _nearest_in_reach() != null:
		_needed = true
		_tell("radio.ladder.parked")
	elif _fire_to_reach(true).x >= 0:
		_tell("radio.ladder.wrong_agent")


## Sent to a person whom the ladder does not reach from here, with nobody else and no fire in reach either.
func _nobody_in_reach() -> bool:
	if work_victim == null or not is_instance_valid(work_victim) or not _fetchable(work_victim) or _is_cat(work_victim):
		return false
	if work_victim.needs_ladder() and LT.pose_for(rig.to_local(_window_point(work_victim))).ok:
		return false
	return not _reaches_person(work_victim) and _nearest_in_reach() == null and _fire_to_reach().x < 0


## Where the basket floor stops in front of victim v's window. A cat may sit lower than the basket
## gets (the trees are lower than the ladder's hinge): the basket stops at the lowest height it can
## reach over it, and the cat hops up.
func _window_point(v: Node3D) -> Vector3:
	if _is_cat(v):
		return _cat_point(v)
	return _basket_at(v.window, v.window_face, v.storey, rig.global_transform)


## Where the basket stops for cat v: in front of it as seen from the turntable (the flap facing it),
## shifted a little to the side if that keeps the ladder out of the tree crowns, at the lowest height
## the ladder reaches. Of the poses that reach, the one through the fewest crowns, then the shortest.
func _cat_point(v: Node3D) -> Vector3:
	var trees := _trees_near()
	var axis := axis_point()
	var to := Vector3(v.window.x - axis.x, 0.0, v.window.z - axis.z)
	to = to.normalized() if to.length() > 0.01 else v.window_face
	var across := to.cross(Vector3.UP)
	var floor_drop := Vector3(0.0, LT.GUN_FLOOR * LT.U, 0.0)
	var best: Vector3 = v.window + v.window_face * 0.6 * LT.U - floor_drop
	var best_score := INF
	for back in [0.6, 1.0]:
		for off in [0.0, -0.5, 0.5, -1.0, 1.0]:
			var p: Vector3 = v.window - to * back * LT.U + across * off * LT.U - floor_drop
			for k in 30:
				var g := LT.pose_for(rig.to_local(p))
				if g.ok:
					var score: float = _ladder_hits(trees, g.turn, g.elev, g.ext) * 100.0 + g.ext + absf(off) * 0.3 \
						+ back * 0.1 + k * 0.02
					if score < best_score:
						best_score = score
						best = p
					break
				p.y += 0.1
	return best


# ---------------------------------------------------------------- fallen tree: the sling

## Easy: the next piece of a fallen tree in reach goes on the sling. The tree it was sent to: says once
## that it needs sawing first, and packs up (staying parked) once the road is open. True when busy with it.
func _fallen_work() -> bool:
	if _try_lift(work_fallen if manual() else null):
		return true
	if work_fallen == null:
		return false
	if not is_instance_valid(work_fallen) or not work_fallen.open():
		work_fallen = null
		# Packs up only with nothing else here (a truck that took the tree on at a fire stays set up).
		if not game.demo and work_bld < 0 and _next_high_victim() == null and _person_here() == null \
				and _fire_to_reach().x < 0:
			leave(Callable())
			game.callout(tr("radio.ladder.road_clear"), "st_ready", van)
			return true
		return false
	if work_fallen.liftable().is_empty() and work_fallen.st == work_fallen.St.DOWN and not _told_saw:
		_told_saw = true
		game.callout(tr("radio.ladder.waiting_saw"), "hourglass", van)
	return false


## The open fallen tree on (or closing) tile c, or null.
func _fallen_at(c: Vector2i) -> Node3D:
	for f in game.fallen_trees:
		if is_instance_valid(f) and f.open() and (f.tile == c or f.blocked.has(c)):
			return f
	return null


## Put the nearest cut piece on the road in reach (of `only`, else of any fallen tree) on the sling: the
## basket swings over it. False if there is none.
func _try_lift(only: Node3D) -> bool:
	if lift != null or not rig.is_deployed() or rig.busy() or rig.crew_walking() or rig.crew_in_basket < LT.CREW:
		return false
	var best = null
	var best_tree: Node3D = null
	var best_y := 0.0
	var best_d := INF
	for f in game.fallen_trees:
		if not is_instance_valid(f) or (only != null and f != only):
			continue
		for pc in f.liftable():
			var y := _lift_height(pc)
			if y < 0.0:
				continue
			var d: float = axis_point().distance_to(pc.at)
			if d < best_d:
				best_d = d
				best = pc
				best_tree = f
				best_y = y
	if best == null or not best_tree.take(best, van):
		return false
	lift = best
	lift_tree = best_tree
	_lift_y = best_y
	var g: Dictionary = LT.pose_for(rig.to_local(Vector3(best.at.x, best_y, best.at.z)))
	rig.move_to(g.turn, g.elev, g.ext)
	aim_cell = Vector2i(-1, -1)
	job = Job.LIFT_UP
	return true


## The lowest basket floor height (world) from which the sling reaches piece pc where it lies and its spot
## on the sidewalk, or -1 when either is out of reach.
func _lift_height(pc) -> float:
	return _lift_height_at(rig.global_transform, pc.at, pc.drop)


## _lift_height with the rig at `at`, for a piece lying at `from` that goes to `to`.
func _lift_height_at(at: Transform3D, from: Vector3, to: Vector3) -> float:
	var inv := at.affine_inverse()
	var y := maxf(LT.HINGE_H * LT.U * 0.6, SLING_CLEAR + 0.4)
	for k in 30:
		if LT.pose_for(inv * Vector3(from.x, y, from.z)).ok and LT.pose_for(inv * Vector3(to.x, y, to.z)).ok:
			return y
		y += 0.1
	return -1.0


## The basket floor's middle (world): where the sling hangs from.
func _basket_world() -> Vector3:
	return rig.get_parent().to_global(rig.basket_point())


func _lift_step(delta: float) -> void:
	if lift == null or lift_tree == null or not is_instance_valid(lift_tree) or lift.st != lift_tree.P.LIFTED:
		_drop_lift()
		job = Job.WORK
		return
	var node: Node3D = lift.node
	match job:
		Job.LIFT_UP:  # the basket swings over the piece; then the sling goes down
			if rig.busy():
				return
			job = Job.LIFT_HOOK
			_lift_t = 0.0
			_lift_from = node.global_position
		Job.LIFT_HOOK:  # the piece comes up off the road
			_lift_t += delta
			var k := clampf(_lift_t / D.FALLEN_LIFT_TIME, 0.0, 1.0)
			node.global_position = _lift_from.lerp(_hang_point(), smoothstep(0.0, 1.0, k))
			if k >= 1.0:
				var g: Dictionary = LT.pose_for(rig.to_local(Vector3(lift.drop.x, _lift_y, lift.drop.z)))
				rig.move_to(g.turn, g.elev, g.ext)
				job = Job.LIFT_CARRY
		Job.LIFT_CARRY:  # swinging over to the sidewalk, the piece hanging under the basket
			node.global_position = _hang_point()
			if not rig.busy():
				job = Job.LIFT_SET
				_lift_t = 0.0
				_lift_from = node.global_position
		Job.LIFT_SET:  # set down on the sidewalk, along the kerb
			_lift_t += delta
			var k := clampf(_lift_t / D.FALLEN_LIFT_TIME, 0.0, 1.0)
			node.global_position = _lift_from.lerp(lift.drop, smoothstep(0.0, 1.0, k))
			if k >= 1.0:
				node.basis = lift.drop_basis.scaled(node.scale)
				var pc = lift
				var tree_node := lift_tree
				lift = null
				lift_tree = null
				_show_sling(false)
				job = Job.WORK
				tree_node.set_down(pc)
				return
	_show_sling(true)


## Where a lifted piece hangs: under the basket, SLING_CLEAR over the ground once it is up.
func _hang_point() -> Vector3:
	var b := _basket_world()
	return Vector3(b.x, SLING_CLEAR, b.z)


## The sling: a dark strap from the basket floor down to the piece.
func _show_sling(on: bool) -> void:
	if not on or lift == null:
		if _sling != null:
			_sling.visible = false
		return
	if _sling == null:
		_sling = MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.04, 1.0, 0.04)
		_sling.mesh = bm
		_sling.material_override = game.make_mat(Color(0.15, 0.15, 0.17))
		_sling.top_level = true
		add_child(_sling)
	var top := _basket_world()
	var bot: Vector3 = (lift.node as Node3D).global_position + Vector3(0.0, 0.25, 0.0)
	var h := maxf(0.05, top.y - bot.y)
	_sling.visible = true
	_sling.global_transform = Transform3D(Basis.from_scale(Vector3(1.0, h, 1.0)), Vector3(bot.x, bot.y + h * 0.5, bot.z))


## Let go of a piece on the sling (the job was dropped): it lands where it hangs.
func _drop_lift() -> void:
	if lift != null and lift_tree != null and is_instance_valid(lift_tree):
		lift_tree.release(lift)
	lift = null
	lift_tree = null
	_show_sling(false)


# ---------------------------------------------------------------- trees in the ladder's way

## Trees the ladder could swing into, in the rig's space: [{c: crown centre, r: crown radius, h: crown
## half height}]. A crown counts as an upright ellipsoid over the trunk's top two thirds.
func _trees_near() -> Array:
	var out: Array = []
	var veg = game.get("vegetation")
	if veg == null or not is_instance_valid(veg):
		return out
	var axis := LT.pt(LT.AXIS_A, 0.0, 0.0)
	var reach := (LT.ladder_length(1.0) + LT.BASKET_MID + 1.0) * LT.U
	for c in veg.trees:
		var tree_node = veg.trees[c]
		if not is_instance_valid(tree_node) or not tree_node.visible:
			continue
		var lp: Vector3 = rig.to_local(tree_node.global_position)
		var h := 4.0
		var r := 1.0
		var mi := tree_node as MeshInstance3D
		if mi != null and mi.mesh != null:
			var box: AABB = mi.mesh.get_aabb()
			h = box.end.y * tree_node.scale.y
			r = maxf(box.size.x, box.size.z) * 0.5 * tree_node.scale.x
		if Vector2(lp.x - axis.x, lp.z - axis.z).length() > reach + r:
			continue
		out.append({"c": lp + Vector3(0.0, h * 0.65, 0.0), "r": r, "h": h * 0.35})
	return out


## How many of the points along the ladder and the basket (at heading t, elevation el, extension e;
## rig space, the rig at `at`) lie inside a tree crown or a building.
func _ladder_hits(trees: Array, t: float, el: float, e: float, at := rig.global_transform) -> int:
	var turn_rad := deg_to_rad(t)
	var er := deg_to_rad(el)
	var dir := Vector3(sin(turn_rad), 0.0, -cos(turn_rad))
	var hinge := LT.pt(LT.AXIS_A, 0.0, LT.HINGE_H)
	var tip := hinge + (dir * cos(er) + Vector3.UP * sin(er)) * LT.ladder_length(e) * LT.U
	var pts: Array = []
	for i in range(2, 9):
		pts.append(hinge.lerp(tip, i / 8.0))
	pts.append(tip + dir * LT.BASKET_MID * LT.U - Vector3(0.0, LT.FLOOR * LT.U, 0.0))  # the basket's middle
	var n := 0
	for p: Vector3 in pts:
		if _in_building(at * p):
			n += 1
		for k in trees:
			var d: Vector3 = p - k.c
			var a: float = Vector2(d.x, d.z).length() / (k.r + TREE_MARGIN)
			var b: float = d.y / (k.h + TREE_MARGIN)
			if a * a + b * b < 1.0:
				n += 1
	return n


## World point p lies inside a building: over a building tile, below its roof (and BUILDING_MARGIN).
func _in_building(p: Vector3) -> bool:
	var c: Vector2i = game.world_to_cell(p)
	if not game.grid.in_bounds(c):
		return false
	var i: int = game.grid.idx(c)
	return game.grid.bld[i] >= 0 and p.y < game._tile_top(i) + BUILDING_MARGIN


## rig.sweep_elev: the lowest elevation (READY_ELEV and up) at which the retracted ladder swings from
## heading `from` to `to` (dir: 1 clockwise, -1 anticlockwise, 0 the short way) through the fewest
## tree crowns and buildings: READY_ELEV when none is in the way.
func _sweep_elev(from: float, to: float, dir: int) -> float:
	var trees := _trees_near()
	var d := wrapf(to - from, -180.0, 180.0)
	if dir > 0 and d < 0.0:
		d += 360.0
	elif dir < 0 and d > 0.0:
		d -= 360.0
	var steps := maxi(1, ceili(absf(d) / SWEEP_STEP))
	var best := LT.READY_ELEV
	var best_hits := 1 << 30
	var el := LT.READY_ELEV
	while el <= LT.ELEV_MAX + 0.01:
		var hits := 0
		for i in steps + 1:
			hits += _ladder_hits(trees, from + d * i / steps, el, 0.0)
			if hits >= best_hits:
				break
		if hits < best_hits:
			best_hits = hits
			best = el
			if hits == 0:
				break
		el += SWEEP_ELEV_STEP
	return best


## Move the basket onto the line from the turntable to fire c, a little short of it and about level
## with its flames, so the gun faces it.
func _reach_toward(c: Vector2i) -> void:
	var g: Dictionary = _pose_toward(c)
	if not g.is_empty():
		rig.move_to(g.turn, g.elev, g.ext)


## The ladder pose for _reach_toward(c) (pose_for's dictionary; ok false when out of reach), or {}
## when c lies on the turntable axis. For a fire closer than the folded ladder is long it stands steeper,
## so the basket stays short of the flames instead of over or behind them.
func _pose_toward(c: Vector2i) -> Dictionary:
	var fp := _impact(c)
	var axis := rig.to_global(LT.pt(LT.AXIS_A, 0.0, LT.TT_H))
	var dir := Vector3(fp.x - axis.x, 0.0, fp.z - axis.z)
	var dist := dir.length()
	if dist < 0.01:
		return {}
	var p := fp - dir / dist * minf(JET_REACH * 0.5 * game.TILE, dist * 0.5)  # well inside the jet's reach
	p.y = maxf(fp.y - game.FLOOR_HEIGHT * 0.5, LT.HINGE_H * LT.U * 0.6)
	var g: Dictionary = LT.pose_for(rig.to_local(p))
	var run := Vector2(p.x - axis.x, p.z - axis.z).length() - LT.BASKET_MID * LT.U  # flat, from the hinge to the tip
	var folded := LT.PACK * LT.U
	if g.ext <= 0.0 and run < folded * cos(deg_to_rad(g.elev)):
		g.elev = clampf(rad_to_deg(acos(clampf(run / folded, 0.0, 1.0))), g.elev, LT.ELEV_MAX)
	return g


## The nearest fire (the gun's agent helps, or `any_agent`) within the reach: the job's building first.
func _fire_to_reach(any_agent := false) -> Vector2i:
	var g = game.grid
	var best := Vector2i(-1, -1)
	var best_d := INF
	var r := int(ceil(REACH)) + 1
	for y in range(van.cell.y - r, van.cell.y + r + 1):
		for x in range(van.cell.x - r, van.cell.x + r + 1):
			var n := Vector2i(x, y)
			if not g.in_bounds(n) or not g.is_burning(n) or not (any_agent or g.agent_helps(n, agent)) or not can_reach(n):
				continue
			var d := Vector2(n - van.cell).length() - (5.0 if g.bld[g.idx(n)] == work_bld and work_bld >= 0 else 0.0)
			if d < best_d:
				best_d = d
				best = n
	return best


## Someone the ladder can try for (_fetchable): the job's victim first, then the job's building,
## then anyone waiting high up near the truck.
func _next_high_victim() -> Node3D:
	if work_victim != null and _fetchable(work_victim) and not _skip.has(work_victim):
		return work_victim
	var best: Node3D = null
	var best_d := INF
	for v in _high_waiting():
		if not _fetchable(v) or _skip.has(v):
			continue
		var d := Vector2(v.cell - van.cell).length()
		if work_bld >= 0 and game.grid.bld[game.grid.idx(v.cell)] == work_bld:
			d -= 100.0
		elif not v.needs_ladder():
			continue  # inside another building: only if the ladder reaches them (_person_here)
		if d < best_d and d < 12.0:
			best_d = d
			best = v
	return best


## Now and then: the building of someone in reach (_person_here) becomes the job's. True when there is one.
func _take_person_here(delta: float) -> bool:
	_look -= delta
	if _look > 0.0:
		return false
	_look = LOOK_TIME
	var v := _person_here()
	if v == null:
		return false
	work_bld = game.grid.bld[game.grid.idx(v.cell)]
	return true


## Easy: a building on fire in reach with water at the truck is a job too, also when it was sent to the road
## beside it. True when there is one. Without water, or with an agent that does not help there, it says so and
## stays folded, free to move.
func _take_fire_here() -> bool:
	if game.demo or _look < LOOK_TIME:  # once per look (_take_person_here)
		return false
	var fire := _fire_to_reach()
	if fire.x < 0:
		var other := _fire_to_reach(true)
		if other.x >= 0 and game.grid.bld[game.grid.idx(other)] >= 0:
			_tell("radio.ladder.wrong_agent")
		return false
	if game.grid.bld[game.grid.idx(fire)] < 0:
		return false
	if hose_st == Hose.OUT:
		return false
	if not wet():
		_tell("radio.ladder.no_water")
		return false
	work_bld = game.grid.bld[game.grid.idx(fire)]
	return true


## Rescue mode: the nearest person in a building the ladder can fetch from where the truck stands, or null.
## In attack mode the fires come first (_people_after_fire).
func _person_here() -> Node3D:
	return null if rig.mode != LT.Mode.RESCUE else _nearest_in_reach()


## The nearest person the ladder can fetch from where the truck stands, or null.
func _nearest_in_reach() -> Node3D:
	var best: Node3D = null
	var best_d := INF
	for v in game.victims:
		if not _fetchable(v) or _skip.has(v):
			continue
		var d := Vector2(v.cell - van.cell).length()
		if d < best_d and _reaches_person(v):
			best_d = d
			best = v
	return best


## The ladder gets to v's window from here (to one of their building's, for someone inside), from in front
## of the wall and with nothing in between.
func _reaches_person(v: Node3D) -> bool:
	if not v.needs_ladder():
		return not _window_here(v).is_empty()
	return _faces_window(v.window, v.window_face, v.cell, rig.global_transform) and LT.pose_for(rig.to_local(_window_point(v))).ok


## Another ladder truck is already bringing them down.
func _taken(v: Node3D) -> bool:
	for t in game.transports:
		if t != van and is_instance_valid(t) and t.get("job") != null and t.job.person == v:
			return true
	return false


func _start_step_in() -> void:
	job = Job.STEP_IN
	_walk = [person.position, rig.flap_spot(), rig.person_spot()]
	_walk_t = 0.0
	person.held = true
	person.st = VictimScript.St.CARRIED
	person.carried_by = van
	person._update_label()


## Move the person along _walk (spread over STEP_TIME); true at the end.
func _walk_person(delta: float) -> bool:
	if person == null or not is_instance_valid(person):
		person = null
		job = Job.WORK
		return false
	var seg_time := STEP_TIME / maxf(1.0, float(_walk.size() - 1))
	while _walk.size() >= 2:
		var a: Vector3 = person.position
		var b: Vector3 = _walk[1]
		var d := a.distance_to(b)
		var move := d * minf(1.0, delta / maxf(seg_time - _walk_t, 0.001))
		var flat := Vector3(b.x - a.x, 0.0, b.z - a.z)
		if flat.length() > 0.01:
			person.body.rotation.y = atan2(-flat.x, -flat.z)
		UnitKit.move_anim(person.body, "walk", STEP_WALK)
		_walk_t += delta
		if d <= move + 0.001:
			person.position = b
			_walk.remove_at(0)
			_walk_t = 0.0
			break
		else:
			person.position = a + (b - a) / d * move
			break
	if _walk.size() < 2:
		UnitKit.play(person.body, "idle")
		return true
	return false


## In the basket: flap shut, down to the ground behind the truck (the crew stays aboard).
func _board_person() -> void:
	rig.persons_aboard = 1
	if _is_cat(person):  # its child runs to where the basket lands
		person.call_child(rig.to_global(LT.ground_flap_spot()))
	job = Job.DOWN
	rig.go_ground()


## The basket is down. A cat stays in it for its child, waiting there; a person is carried by one of
## the basket crew to the nearest open kerb (_kerb_drop), round the outrigger pads on that side.
func _start_step_out() -> void:
	if _is_cat(person):
		job = Job.STEP_OUT
		person.hand_over()
		return
	_drop = _kerb_drop()
	var to: Vector3 = _drop.at
	var local: Vector3 = rig.to_local(to)
	var via: Array = []
	if local.z < LT.pt(0.0, 0.0, 0.0).z:  # beside the truck, not behind it: round the pads
		via.append(rig.to_global(LT.pt(-0.6, signf(local.x if absf(local.x) > 0.01 else 1.0) * LT.CREW_PATH_L, 0.0)))
	_carrier = rig.crew_carry(via, to)
	if _carrier == null:  # nobody in the basket to carry them: set down at the kerb straight away
		_person_out()
		return
	rig.persons_aboard = 0
	person.body.rotation = Vector3.ZERO
	UnitKit.play(person.body, "idle")
	job = Job.CARRY


## Where the carrier sets a rescued person down: game.kerb_place's {cell, at, yaw} for the road tile
## with a kerb nearest the landed basket that is open to traffic (so the ambulance can stop there) and
## not hot; the truck's own tile when there is none.
func _kerb_drop() -> Dictionary:
	var g = game.grid
	var from: Vector2i = game.world_to_cell(rig.flap_spot())
	var best: Vector2i = van.cell
	var best_d := INF
	for y in range(from.y - KERB_SEARCH, from.y + KERB_SEARCH + 1):
		for x in range(from.x - KERB_SEARCH, from.x + KERB_SEARCH + 1):
			var c := Vector2i(x, y)
			if not g.in_bounds(c) or not g.is_street(c) or g.lot_set.has(c) or g.blocked_set.has(c) \
					or game.sidewalk_dir(c) == Vector2i.ZERO or g.heat(c) >= D.VICTIM_HARM_HEAT:
				continue
			var d := Vector2(c - from).length()
			if d < best_d:
				best_d = d
				best = c
	return game.kerb_place(best, person)


## The person rides across the carrier's shoulder: lying level along the way the carrier walks, face
## down, feet to the front and head behind.
func _on_shoulder() -> void:
	var f: Transform3D = _carrier.global_transform
	var back := Vector3(f.basis.z.x, 0.0, f.basis.z.z)
	back = back.normalized() if back.length() > 0.001 else Vector3.BACK
	var b := Basis(back.cross(Vector3.UP), back, Vector3.UP)
	var hips := f.origin + Vector3.UP * CARRY_SHOULDER * LT.U
	person.global_transform = Transform3D(b, hips - back * CARRY_HIPS * LT.U)


func _process(_delta: float) -> void:
	if person != null and is_instance_valid(person) and job == Job.DOWN:
		person.position = rig.person_spot()  # riding the basket down


func _exit_tree() -> void:
	_release_closed()


## On the kerb: the ambulance comes for them (a cat is already with its child); the carrier walks back
## into the basket, then it goes up for the next one.
func _person_out() -> void:
	var v := person
	person = null
	rig.persons_aboard = 0
	if work_victim == v:
		work_victim = null
	_worked = true
	var cat := _is_cat(v)
	if not cat:
		v.held = false
		v.rotation = Vector3.ZERO  # level again after the carry
		game.on_victim_out(v, _drop.get("cell", Vector2i(-1, -1)))
		_drop = {}
	var carried := _carrier != null
	if carried:
		_carrier = null
		rig.crew_carry_back()
	if not carried:
		rig.set_flap_open(false)  # out of the basket: the flap shuts again (after a carry, once the carrier is back)
	job = Job.CREW_BACK if carried else Job.WORK
	if _done_here(cat):
		leave(Callable())
		game.callout(tr("radio.ladder.all_down"), "st_ready", van)


## After a cat rescue: nothing is left for the basket here (nobody else waiting high up nearby, no fire
## in reach), so the truck packs up and stays parked. A fire job's rescues leave it set up.
func _done_here(after_cat: bool) -> bool:
	if not after_cat or rig.mode != LT.Mode.RESCUE or game.demo:
		return false
	return _next_high_victim() == null and _person_here() == null and _fire_to_reach().x < 0


func _leaving() -> void:
	if person != null:
		return  # bring them down first (order() refuses while someone is aboard)
	if rig.busy() or rig.crew_walking():
		return
	if rig.is_deployed():
		rig.stow()
		return
	if not rig.is_stowed() or rig.blocks_driving():
		return
	if hose_st == Hose.ON or hose_st == Hose.OUT:
		_drop_source()
		return
	if hose_st != Hose.NONE:
		return
	job = Job.IDLE
	_sync_closed()  # packed up: the road opens before the truck drives off
	var then := _then
	_then = Callable()
	if then.is_valid():
		then.call()
	else:
		_packed = true  # packed up where it stands: no hose until the next order


# ---------------------------------------------------------------- road closed, parking for a rescue

## Road tiles the truck closes to traffic while it is set up (anything but packed for the road): its
## body, the outrigger pads and the ground under the ladder and the basket. Empty once packed up.
func closed_tiles() -> Dictionary:
	var out := {}
	if van.at_home or not rig.blocks_driving():
		return out
	var pts: Array[Vector3] = []
	if rig.beam_e > 0.0:
		var l: float = LT.HALF_W - LT.LEG_IN + LT.BEAM_TRAVEL * rig.beam_e
		for a: float in LT.BEAM_A:
			for sd: float in [1.0, -1.0]:
				pts.append(rig.to_global(LT.pt(a, sd * l, 0.0)))
	var span: PackedVector3Array = rig.clearance_span()
	if span.size() == 2:
		var n := maxi(2, ceili(span[0].distance_to(span[1]) / (game.TILE * 0.25)))
		for i in n + 1:
			pts.append(span[0].lerp(span[1], float(i) / n))
	var cells: Array = van.body_tiles()
	for p in pts:
		cells.append(game.world_to_cell(p))
	var g = game.grid
	for c: Vector2i in cells:
		if g.in_bounds(c) and g.is_street(c) and not g.lot_set.has(c):
			out[c] = true
	return out


## Bring grid.blocked_set in line with closed_tiles: open what the truck no longer covers, close what
## it now covers. A tile something else already closed (a wreck, a fallen tree) is left to that.
func _sync_closed() -> void:
	var want := closed_tiles()
	var bs: Dictionary = game.grid.blocked_set
	for c in _closed.keys():
		if not want.has(c):
			bs.erase(c)
			_closed.erase(c)
	for c in want:
		if not _closed.has(c) and not bs.has(c):
			bs[c] = true
			_closed[c] = true


## This truck closed road tile c (closed_tiles).
func closes(c: Vector2i) -> bool:
	return _closed.has(c)


func _release_closed() -> void:
	if game == null or not is_instance_valid(game) or game.grid == null:
		return
	for c in _closed:
		game.grid.blocked_set.erase(c)
	_closed.clear()


## Sent to someone in a building (the job's victim, in the building of `dest`): of the kerb tiles `goals`
## (crew_transport._drop_tile), the one in front of their window's wall (or, for someone inside, of any
## outside wall of the building), with nothing built between it and the window, from which the ladder
## reaches the window; one where it does so whichever way the truck faces before any other, then the
## nearest and most square-on. (-1, -1) when there is none (crew_transport then parks as for any job).
func rescue_park(goals: Dictionary, dest: Vector2i) -> Vector2i:
	var v := work_victim
	var g = game.grid
	if v == null or not is_instance_valid(v) or _is_cat(v) \
			or (v.cell != dest and (g.bld[g.idx(dest)] < 0 or g.bld[g.idx(v.cell)] != g.bld[g.idx(dest)])):
		return Vector2i(-1, -1)
	if v.needs_ladder():
		if v.window_face.length() < 0.01:
			return Vector2i(-1, -1)
		var there := _park_for(goals, v.window, v.window_face, v.cell, v.storey, INF)
		park_score = there.score
		return there.cell
	if not v.can_come_to_window():
		return Vector2i(-1, -1)
	var best := Vector2i(-1, -1)
	var best_score := INF
	for w in _walls_of(v):
		var top := _top_window(w.cell)
		for s in range(top, 0, -1):
			var extra: float = (Vector2(w.cell - v.cell).length() * 0.5 + (top - s)) * game.TILE
			var spot := _park_for(goals, v.window_at(w.cell, s, w.face), w.face, w.cell, s, best_score - extra)
			if spot.cell.x >= 0:
				best_score = spot.score + extra
				best = spot.cell
	park_score = best_score
	return best


## Parked on kerb tile c, the ladder reaches the job's victim, whichever way the truck faces or at least one way.
func reaches_from_tile(c: Vector2i) -> bool:
	return is_instance_valid(work_victim) and rescue_park({c: true}, work_victim.cell).x >= 0


## The best of the kerb tiles `goals` for a window at `win`, `s` storeys up in tile `own`'s wall facing
## `out` (rescue_park), with a score below `limit`: {cell, score}, cell (-1, -1) when there is none.
func _park_for(goals: Dictionary, win: Vector3, out: Vector3, own: Vector2i, s: int, limit: float) -> Dictionary:
	var face := Vector2(out.x, out.z).normalized()
	var across := Vector2(-face.y, face.x)
	var max_d: float = (LT.ladder_length(1.0) + LT.BASKET_MID) * LT.U + LT.pt(LT.AXIS_A, 0.0, 0.0).length() + game.TILE
	var best := Vector2i(-1, -1)
	var best_score := limit
	for c: Vector2i in goals:
		var w3: Vector3 = game.cell_to_world(c)
		var off := Vector2(w3.x - win.x, w3.z - win.z)
		var score := off.length() + absf(off.dot(across)) * 0.5
		if score >= best_score or off.length() > max_d or off.dot(face) < 0.0 or _wrong_way.has(c):
			continue
		var lane: Vector2i = game.grid.lane_dir(c)
		var found := false
		for fwd: Vector3 in van.park_ways(c):
			var at := _rig_at(c, fwd)
			if _faces_and_reaches(win, out, own, s, at):
				found = true
				var pose: Dictionary = LT.pose_for(at.affine_inverse() * _basket_at(win, out, s, at))
				if _ladder_hits([], pose.turn, pose.elev, pose.ext, at) > 2:  # (the tip and the basket are at the window)
					score += BRUSH_COST  # so close to the wall that the ladder would brush it
			else:  # it mostly comes to a stop the way its lane runs
				score += ONE_WAY_COST * (2.0 if fwd.dot(Vector3(lane.x, 0, lane.y)) > 0.5 else 1.0)
		if found and score < best_score:
			best = c
			best_score = score
	return {"cell": best, "score": best_score}


## With the rig at `at`, the ladder reaches the window at `win` (_park_for) from in front of its wall.
func _faces_and_reaches(win: Vector3, out: Vector3, own: Vector2i, s: int, at: Transform3D) -> bool:
	return _faces_window(win, out, own, at) and LT.pose_for(at.affine_inverse() * _basket_at(win, out, s, at)).ok


## Would park on kerb tile c for the job's victim, coming in heading `dir`: true when the ladder does not reach
## them that way round. The tile is left out of rescue_park from then on, until forget_wrong_ways.
func parks_wrong_way(c: Vector2i, dir: Vector2i) -> bool:
	if work_victim == null or not is_instance_valid(work_victim) or _is_cat(work_victim) or not reaches_from_tile(c):
		return false
	var along: Vector3 = van.park_ways(c)[0]
	var side := along.dot(Vector3(dir.x, 0, dir.y))
	var ways: Array = van.park_ways(c) if absf(side) < 0.5 else [along * signf(side)]
	if ways.all(func(fwd: Vector3) -> bool: return _reaches_victim_at(_rig_at(c, fwd))):
		return false
	_wrong_way[c] = true
	return true


func forget_wrong_ways() -> void:
	_wrong_way.clear()


## With the rig at `at`, the ladder reaches the job's victim at their window, or at one of their building's.
func _reaches_victim_at(at: Transform3D) -> bool:
	var v := work_victim
	if v.needs_ladder():
		return _faces_and_reaches(v.window, v.window_face, v.cell, v.storey, at)
	for w in _walls_of(v):
		for s in range(_top_window(w.cell), 0, -1):
			if _faces_and_reaches(v.window_at(w.cell, s, w.face), w.face, w.cell, s, at):
				return true
	return false


## Sent to a fire on tile `dest`: of the kerb tiles `goals`, the nearest from which the gun reaches it and
## the hose a hydrant, whichever way the truck faces, at most HYDRANT_DETOUR tiles further from the fire
## than `near`, where it would park otherwise. (-1, -1) when there is none.
func water_park(goals: Dictionary, dest: Vector2i, near: Vector2i) -> Vector2i:
	var g = game.grid
	if near.x < 0 or not g.is_burning(dest):
		return Vector2i(-1, -1)
	var taps: Array = game.water_points.filter(func(wp) -> bool:
		return wp.kind == D.Src.HYDRANT and not wp.broken and game.outlets_used(wp) < wp.max_outlets())
	var best := Vector2i(-1, -1)
	var best_d: float = Vector2(near - dest).length() + HYDRANT_DETOUR
	for c: Vector2i in goals:
		var d := Vector2(c - dest).length()
		if d >= best_d:
			continue
		if van.park_ways(c).all(func(fwd: Vector3) -> bool: return _fire_and_water_at(_rig_at(c, fwd), dest, taps)):
			best = c
			best_d = d
	return best


## On its way to a fallen tree that still closes the road.
func to_tree() -> bool:
	return work_fallen != null and is_instance_valid(work_fallen) and work_fallen.open()


## Sent to a fallen tree: the tree's ladder_spot if it is one of the kerb tiles `goals` and the sling reaches
## every piece on the road from there, else the nearest tile from which it does, by preference one of `free`
## (off the junctions). (-1, -1) when there is none.
func tree_park(free: Dictionary, goals: Dictionary) -> Vector2i:
	var first: Vector2i = work_fallen.ladder_spot()
	if goals.has(first) and _tree_cost(first) < CARRIER_COST:
		return first
	var best := Vector2i(-1, -1)
	var best_score := INF
	for c: Vector2i in goals:
		var score := Vector2(c - work_fallen.road).length()
		if score > TREE_PARK_MAX:
			continue
		if not free.has(c):
			score += JUNCTION_COST
		if score >= best_score:
			continue
		score += _tree_cost(c)
		if score < best_score:
			best = c
			best_score = score
	return best


## What speaks against parking on kerb tile c for the fallen tree, facing the way its lane runs: INF when the
## truck would stand on the closed road or the sling would not reach every piece on the road, CARRIER_COST when
## it would take the carrier's place, ONE_WAY_COST when it reaches the pieces only that way round.
func _tree_cost(c: Vector2i) -> float:
	var lane: Vector2i = game.grid.lane_dir(c)
	if lane == Vector2i.ZERO:
		return INF
	var cost := 0.0
	var spot: Vector2i = work_fallen.van_spot()
	var spot_lane: Vector2i = game.grid.lane_dir(spot)
	for k in D.trail_tiles(van.body_length()) + 1:
		var t := c - lane * k
		if work_fallen.blocked.has(t):
			return INF
		for n in CARRIER_TILES:
			if t == spot - spot_lane * n:
				cost = CARRIER_COST
	var moves: Array = work_fallen.road_pieces()
	for fwd: Vector3 in van.park_ways(c):
		var at := _rig_at(c, fwd)
		if moves.any(func(m: Array) -> bool: return _lift_height_at(at, m[0], m[1]) < 0.0):
			if fwd.dot(Vector3(lane.x, 0, lane.y)) > 0.5:
				return INF
			cost += ONE_WAY_COST
	return cost


## With the rig at `at`, the gun reaches a fire on tile c and an intake one of the hydrants `taps`.
func _fire_and_water_at(at: Transform3D, c: Vector2i, taps: Array) -> bool:
	var axis := at * LT.pt(LT.AXIS_A, 0.0, 0.0)
	var to: Vector3 = game.cell_to_world(c) - axis
	if Vector2(to.x, to.z).length() > (REACH - 1.0) * game.TILE:
		return false
	for wp in taps:
		var a: Vector3 = wp.hose_anchor()
		for sd: float in [1.0, -1.0]:
			var i := at * LT.pt(INTAKE_A, sd * (LT.HALF_W + 0.1), INTAKE_H)
			if Vector2(i.x - a.x, i.z - a.z).length() <= (HYDRANT_REACH - 0.1) * game.TILE:
				return true
	return false


## Nothing built stands on the line from `a` to `b` (world, flat), apart from tile `own` (the wall
## the window is in).
func _clear_line(a: Vector2, b: Vector2, own: Vector2i) -> bool:
	var n := maxi(2, ceili(a.distance_to(b) / (game.TILE * 0.25)))
	for i in n + 1:
		var p := a.lerp(b, float(i) / n)
		var c: Vector2i = game.world_to_cell(Vector3(p.x, 0.0, p.y))
		if c != own and game.grid.in_bounds(c) and game.grid.mat[game.grid.idx(c)] == D.Mat.BUILDING:
			return false
	return true


# ---------------------------------------------------------------- source glows

func _show_glows(on: bool) -> void:
	var list: Array = sources_in_reach() if on else []
	while _glows.size() < list.size():
		var ring := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.42
		tm.outer_radius = 0.55
		ring.mesh = tm
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(1.0, 0.82, 0.2)
		m.no_depth_test = true
		ring.material_override = m
		ring.top_level = true
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(ring)
		_glows.append(ring)
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 1000.0 * 5.0)
	for i in _glows.size():
		var ring: MeshInstance3D = _glows[i]
		ring.visible = i < list.size()
		if not ring.visible:
			continue
		var src = list[i].src
		var chosen: bool = src == source and hose_st != Hose.NONE
		var p: Vector3 = src.global_position
		ring.global_position = Vector3(p.x, 0.08, p.z)
		var k := (1.25 if chosen else 1.0) * (0.92 + 0.12 * pulse)
		ring.scale = Vector3(k, 1.0, k) * (1.6 if not (src is WaterPointScript) else 1.0)
		(ring.material_override as StandardMaterial3D).albedo_color = Color(0.25, 0.7, 1.0) if chosen else Color(1.0, 0.82, 0.2)


## The reach on the ground while the truck is selected and parked: a ring REACH tiles round the
## turntable. A tap inside it directs the ladder; outside it the truck drives (Easy) or refuses (Normal+).
func _show_reach(on: bool) -> void:
	if not on:
		if _reach_ring != null:
			_reach_ring.visible = false
		return
	if _reach_ring == null:
		_reach_ring = MeshInstance3D.new()
		var tm := TorusMesh.new()
		var r: float = REACH * game.TILE
		tm.inner_radius = r - 0.18
		tm.outer_radius = r
		tm.rings = 96
		_reach_ring.mesh = tm
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(1.0, 1.0, 1.0, 0.85)
		m.no_depth_test = true
		_reach_ring.material_override = m
		_reach_ring.top_level = true
		_reach_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_reach_ring)
	var p := axis_point()
	_reach_ring.global_position = Vector3(p.x, 0.08, p.z)
	_reach_ring.scale = Vector3(1.0, 0.25, 1.0)  # a flat band on the ground
	_reach_ring.visible = true
