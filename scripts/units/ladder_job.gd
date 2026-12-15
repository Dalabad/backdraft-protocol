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
## down, they step in, down to the ground, they walk to the kerb for the ambulance).
## Sent elsewhere it finishes nothing half way: the crew leaves the basket, the truck stows, the hose
## rolls back, then it drives (refused while someone rides the basket down).
## Control by difficulty (P12d): on Easy all of the above runs by itself once the truck is sent to a
## job. On Normal and harder (manual()) the truck only parks: the player deploys the legs
## (toggle_legs, key G), boards the crew (board_crew, key B) and then taps a tile to direct the
## ladder (aim_at): in attack mode the gun puts out the fire on that tile, in rescue mode the basket
## fetches a person waiting high up there. Tiles out of reach are refused with a callout. With the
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
const VictimScript = preload("res://scripts/units/victim.gd")

const HYDRANT_REACH := 3.0      # tiles from an intake (board Ladder 5, rule 2)
const ENGINE_REACH := 5.0       # tiles from an intake to the engine (board Ladder 6, rule 2)
const HOOK_TIME := 0.8
const ROLL_TIME := 1.0
const JET_REACH := 3.5          # tiles around the basket the jet carries
## Tiles from the turntable: the farthest fire the basket crew can put out, the fully extended ladder
## (basket middle) plus the jet.
const REACH := (LT.PACK + 2.0 * LT.OFF + LT.BASKET_MID) * LT.U / D.TILE_M + JET_REACH
const ENGINE_FEED_SECS := 40.0  # a full engine tank lasts this long feeding the gun
const RETARGET := 0.6
const STEP_TIME := 1.4          # a person stepping between a window and the basket
const PERSON_WALK := 1.3        # m/s, a rescued person walking to the kerb
const REPOSITION := 3.0         # attack: seconds between looks for a better basket spot
const INTAKE_A := 1.6           # intakes from the tail, both sides (kit: LD_INTAKE_A)
const INTAKE_H := 1.13
const TREE_MARGIN := 0.12       # u kept between the ladder and a tree's crown
const SWEEP_STEP := 5.0         # degrees between the headings checked along a turn
const SWEEP_ELEV_STEP := 5.0    # degrees between the elevations tried for a turn
const SLING_CLEAR := 0.6        # u a lifted piece hangs over the ground

enum Hose { NONE, OUT, ON, BACK }
enum Job { IDLE, SETUP, BOARD, WORK, UP, STEP_IN, DOWN, STEP_OUT, LEAVING, LIFT_UP, LIFT_HOOK, LIFT_CARRY, LIFT_SET }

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
var _brought_for := Vector2i(-1, -1)  # fire the basket was last moved round for

var job: int = Job.IDLE
var work_bld := -1           # building the truck was sent to (-1: none)
var work_victim: Node3D = null
var person: Node3D = null    # the person being brought down
var _walk: Array = []        # their path (world points) while stepping or walking
var _walk_t := 0.0
var _then: Callable          # after LEAVING: the drive the player ordered
var _skip := {}              # victims the ladder can't reach from here
var _repos := 0.0
var _reach_ring: MeshInstance3D = null  # the reach shown on the ground (_show_reach)
var _glows: Array = []       # rings over the sources in reach while the truck is selected
var aim_cell := Vector2i(-1, -1)  # manual control: the tile the player pointed the ladder at
var _packed := false         # packed up after the job by itself: stays parked, no hose, until a new order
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


## Normal and harder: the player runs legs, boarding and aiming; Easy (and the autopilot behind the
## main menu) leaves the whole job to the truck.
func manual() -> bool:
	return game.difficulty > 0 and not game.demo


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
	if person != null:
		game.callout("Ladder truck: someone is in the basket. Wait until they are down.")
		return false
	if lift != null:
		game.callout("Ladder truck: a piece of the tree is on the sling. Wait until it is down.")
		return false
	var aim: Vector2i = v.cell if v != null else c
	# Legs down: a tap only ever directs the ladder. Packing up is the player's call (Legs, or the crew
	# off the basket with Board); the autopilot of the demo still moves the truck on.
	if not van.at_home and van.path.is_empty() and legs_down() and job != Job.LEAVING and not game.demo:
		if manual():
			return aim_at(aim)
		if person != null or job in [Job.UP, Job.STEP_IN, Job.DOWN, Job.STEP_OUT]:
			game.callout("Ladder truck: busy with a rescue. Wait until they are down.")
			return false
		if not crew_aboard() or rig.crew_walking():
			game.callout("Ladder truck: the crew is getting into the basket. Wait a moment.")
			return false
		job = Job.WORK  # set up with the crew aboard: whatever the job was doing, the player's tap leads
		if not can_reach(aim):
			game.callout("Ladder truck: that is outside the ring it reaches. To move, pack up first (Legs).")
			return false
		return _reach_from_here(aim)
	var b: int = game.grid.bld[game.grid.idx(v.cell if v != null else c)]
	if ready_to_drive():
		_set_work(b, v)
		return drive.call(c, v)
	leave(func() -> void:
		_set_work(b, v)
		drive.call(c, v))
	game.callout("Ladder truck: packing up (crew off the basket, ladder in, hose back), then it drives.")
	return true


## Easy (the job runs by itself): a tap on tile c within reach of the set-up ladder. Rescue mode fetches
## a person waiting high up there; otherwise the basket swings toward c and the gun takes that fire first.
func _reach_from_here(c: Vector2i) -> bool:
	if rig.mode == LT.Mode.RESCUE:
		var hv := _high_victim_at(c)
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


func _set_work(b: int, v: Node3D) -> void:
	_packed = false
	_told_saw = false
	work_bld = b
	work_victim = v
	_skip.clear()
	job = Job.IDLE


## Pack up, then call `then`: crew out of the basket, ladder stowed, hose rolled back.
func leave(then: Callable) -> void:
	_then = then
	_drop_lift()
	job = Job.LEAVING
	work_bld = -1
	work_victim = null
	work_fallen = null
	aim_cell = Vector2i(-1, -1)


## The truck stopped at its job (crew_transport._arrived): set up there.
func on_parked() -> void:
	_skip.clear()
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
		game.callout("Ladder truck: park it at the job first, then put the legs down.")
		return false
	if job == Job.LEAVING or rig.busy() or rig.crew_walking():
		game.callout("Ladder truck: wait until the ladder has stopped moving.")
		return false
	if rig.is_stowed():
		rig.deploy()
		_packed = false
		job = Job.IDLE
		game.callout("Ladder truck: legs down. Now board the crew (B).")
		return true
	if person != null:
		game.callout("Ladder truck: someone is in the basket. Wait until they are down.")
		return false
	leave(Callable())
	game.callout("Ladder truck: packing up (crew off the basket, ladder in, legs up, hose back).")
	return true


## Board button / key B: the two basket crew climb out of the cab and step into the basket. Pressed with
## the crew aboard, they come off the basket and the truck packs up (the same as Legs).
func board_crew() -> bool:
	if crew_aboard() and legs_down():
		return toggle_legs()
	if not _stands() or not rig.is_deployed() or rig.busy() or job == Job.LEAVING:
		game.callout("Ladder truck: put the legs down first (G).")
		return false
	if crew_aboard():
		game.callout("Ladder truck: the crew is already in the basket.")
		return false
	if rig.crew_walking() or not rig.go_ground():
		return false
	job = Job.BOARD
	game.callout("Ladder truck: crew boarding the basket.")
	return true


## Map tap with the legs down: turn the ladder toward tile c. Attack mode: the gun puts out the fire
## there. Rescue mode: a person waiting high up on that tile is fetched. Refused (with a callout)
## before the crew is aboard, while the ladder moves on its own, or when c is out of reach.
func aim_at(c: Vector2i) -> bool:
	if not rig.is_deployed() or job == Job.LEAVING:
		game.callout("Ladder truck: wait until the legs are down.")
		return false
	if not crew_aboard() or job == Job.BOARD:
		game.callout("Ladder truck: board the crew first (B).")
		return false
	if job != Job.WORK and job != Job.IDLE:
		game.callout("Ladder truck: busy with a rescue. Wait until they are down.")
		return false
	if rig.mode == LT.Mode.RESCUE:
		var v := _high_victim_at(c)
		if v != null:
			return _fetch(v)
	var tree := _fallen_at(c)
	if tree != null:
		work_fallen = tree
		_told_saw = false
		if _try_lift(tree):
			return true
		if tree.liftable().is_empty():
			game.callout("Ladder truck: waiting for a troop carrier's crew to saw the tree free.")
			_told_saw = true
			return true
		game.callout("Ladder truck: no piece of the tree in reach from here. Park closer.")
		return false
	if not can_reach(c):
		game.callout("Ladder truck: that is outside the ring it reaches. Park closer.")
		return false
	var g: Dictionary = _pose_toward(c)
	aim_cell = c
	target = Vector2i(-1, -1)
	_brought_for = Vector2i(-1, -1)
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
	return from_truck(c) <= REACH and fp.y <= top + game.FLOOR_HEIGHT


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


## A person waiting at a high window on tile c (or right next to it), or null.
func _high_victim_at(c: Vector2i) -> Node3D:
	var best: Node3D = null
	var best_d := 1.5
	for v in _high_waiting():
		if not is_instance_valid(v) or not v.needs_ladder() or _taken(v):
			continue
		var d := Vector2(v.cell - c).length()
		if d <= best_d:
			best_d = d
			best = v
	return best


## Send the basket up to victim v's window (then the usual step in, ride down, walk to the kerb).
func _fetch(v: Node3D) -> bool:
	var g: Dictionary = LT.pose_for(rig.to_local(_window_point(v)))
	if not g.ok:
		game.callout("Ladder truck: floor %d is out of reach from here. Park closer." % v.storey)
		return false
	person = v
	aim_cell = Vector2i(-1, -1)
	rig.move_to(g.turn, g.elev, g.ext)
	job = Job.UP
	return true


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
	game.callout("Ladder truck: the gun switched to %s." % D.AGENT_NAMES[a])


## Hook the hose to `src` (a WaterPoint or a parked engine) if it is in reach of an intake.
func pick_source(src) -> bool:
	if src == source and hose_st != Hose.NONE:
		return true
	var reach := _reach_of(src)
	if reach.dist > reach.max:
		game.callout("Ladder truck: that %s is too far for the hose (%d tiles at most)." % [_src_name(src), int(reach.max)])
		return false
	if src is WaterPointScript and game.outlets_used(src) >= src.max_outlets():
		game.callout("Ladder truck: every outlet of that hydrant is in use.")
		return false
	if not (src is WaterPointScript) and not _engine_can_feed(src):
		game.callout("Ladder truck: that engine can't feed it now.")
		return false
	_drop_source()
	_hook(src, reach.side)
	game.callout("Ladder truck: hose to the %s." % _src_name(src))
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
	return src.display_name().to_lower() if src is WaterPointScript else "fire engine"


# ---------------------------------------------------------------- every frame

func advance(delta: float) -> void:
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
			if not g.in_bounds(n) or not g.is_burning(n) or not g.agent_helps(n, agent):
				continue
			var dist := Vector2(n - center).length()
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
	var center: Vector2i = game.world_to_cell(rig.basket.global_position)
	if Vector2(aim_cell - center).length() > JET_REACH or from_truck(aim_cell) > REACH or flame_y(aim_cell) > basket_floor_y() + game.FLOOR_HEIGHT:
		return Vector2i(-1, -1)
	return aim_cell


## Swivel head angles toward world point p: {yaw (clockwise, as the rig counts it), pitch}. Measured
## from where the barrel points now, so the result holds whatever the basket's own frame.
func _aim_angles(p: Vector3) -> Dictionary:
	var noz: Dictionary = rig.nozzle()
	var f: Vector3 = noz.dir
	f.y = 0.0
	var d: Vector3 = p - noz.pos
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
		target = Vector2i(-1, -1)  # the gun stays locked until the basket crew is aboard
		return
	_retarget -= delta
	var g = game.grid
	if target.x < 0 or not g.is_burning(target) or _retarget <= 0.0:
		_retarget = RETARGET
		# The player's tile first (Normal: only that one); Easy falls back to the hottest fire in reach.
		target = _manual_target() if manual() or aim_cell.x >= 0 else Vector2i(-1, -1)
		if target.x < 0 and not manual():
			target = find_gun_target()
	if target.x < 0:
		return
	var p := _impact(target)
	var a := _aim_angles(p)
	if absf(a.yaw) > LT.GUN_YAW_MAX:
		# Out of the swivel head's swing: bring the basket round to face the fire from the turntable.
		if not rig.busy() and job != Job.LEAVING and person == null and not rig.crew_walking():
			if _brought_for == target:
				target = Vector2i(-1, -1)  # moved round once already and still out of the swing: look again later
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
		Job.LEAVING:
			_leaving()
		Job.SETUP:
			if not van.is_parked() or van.position.distance_to(van.park_pos) > 0.05:
				return  # still pulling over to the kerb
			if rig.is_stowed() and not rig.busy():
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
			if not rig.busy():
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
			if _is_cat(person):
				if person.picked_up():  # the child came to the basket and took it
					_person_out()
			elif _walk_person(delta):
				_person_out()


func _work(delta: float) -> void:
	if manual():
		# The player picks every reach (aim_at); the gun keeps to the tile they pointed at. Sent to a fallen
		# tree, the sling clears it by itself once the player has set the truck up.
		if work_fallen != null and rig.is_deployed() and not rig.busy() and crew_aboard():
			_fallen_work()
		return
	if not rig.is_deployed() or rig.busy() or rig.crew_walking() or rig.crew_in_basket < LT.CREW:
		return
	if rig.mode == LT.Mode.RESCUE:
		var v := _next_high_victim()
		if v != null:
			var g: Dictionary = LT.pose_for(rig.to_local(_window_point(v)))
			if not g.ok:
				_skip[v] = true
				game.callout("Ladder truck: floor %d is out of reach from here. Park closer." % v.storey)
				return
			person = v
			rig.move_to(g.turn, g.elev, g.ext)
			job = Job.UP
			return
		_fallen_work()
		return
	# Attack: the player's tapped fire holds the basket while it burns.
	if aim_cell.x >= 0:
		if game.grid.is_burning(aim_cell):
			return
		aim_cell = Vector2i(-1, -1)
	if find_gun_target().x < 0 and _fallen_work():
		return
	# No fire in the gun's reach: move the basket toward the nearest one (now and then).
	_repos -= delta
	if _repos > 0.0 or not rig.gun_ready() or find_gun_target().x >= 0:
		return
	_repos = REPOSITION
	var fire := _fire_to_reach()
	if fire.x < 0:
		return
	_reach_toward(fire)


## Where the basket floor stops in front of victim v's window. A cat may sit lower than the basket
## gets (the trees are lower than the ladder's hinge): the basket stops at the lowest height it can
## reach over it, and the cat hops up.
func _window_point(v: Node3D) -> Vector3:
	if _is_cat(v):
		return _cat_point(v)
	return v.window + v.window_face * 0.6 * LT.U - Vector3(0.0, LT.GUN_FLOOR * LT.U, 0.0)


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
		if not game.demo and work_bld < 0 and _next_high_victim() == null and _fire_to_reach().x < 0:
			leave(Callable())
			game.callout("Ladder truck: the road is clear. Packing up; it stays here.")
			return true
		return false
	if work_fallen.liftable().is_empty() and work_fallen.st == work_fallen.St.DOWN and not _told_saw:
		_told_saw = true
		game.callout("Ladder truck: waiting for a troop carrier's crew to saw the tree free.")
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
	var y := maxf(LT.HINGE_H * LT.U * 0.6, SLING_CLEAR + 0.4)
	for k in 30:
		if LT.pose_for(rig.to_local(Vector3(pc.at.x, y, pc.at.z))).ok \
				and LT.pose_for(rig.to_local(Vector3(pc.drop.x, y, pc.drop.z))).ok:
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
				var tr := lift_tree
				lift = null
				lift_tree = null
				_show_sling(false)
				job = Job.WORK
				tr.set_down(pc)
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
		var tr = veg.trees[c]
		if not is_instance_valid(tr) or not tr.visible:
			continue
		var lp: Vector3 = rig.to_local(tr.global_position)
		var h := 4.0
		var r := 1.0
		var mi := tr as MeshInstance3D
		if mi != null and mi.mesh != null:
			var box: AABB = mi.mesh.get_aabb()
			h = box.end.y * tr.scale.y
			r = maxf(box.size.x, box.size.z) * 0.5 * tr.scale.x
		if Vector2(lp.x - axis.x, lp.z - axis.z).length() > reach + r:
			continue
		out.append({"c": lp + Vector3(0.0, h * 0.65, 0.0), "r": r, "h": h * 0.35})
	return out


## How many of the points along the ladder and the basket (at heading t, elevation el, extension e;
## rig space) lie inside a tree crown.
func _ladder_hits(trees: Array, t: float, el: float, e: float) -> int:
	if trees.is_empty():
		return 0
	var tr := deg_to_rad(t)
	var er := deg_to_rad(el)
	var dir := Vector3(sin(tr), 0.0, -cos(tr))
	var hinge := LT.pt(LT.AXIS_A, 0.0, LT.HINGE_H)
	var tip := hinge + (dir * cos(er) + Vector3.UP * sin(er)) * LT.ladder_length(e) * LT.U
	var pts: Array = []
	for i in range(2, 9):
		pts.append(hinge.lerp(tip, i / 8.0))
	pts.append(tip + dir * LT.BASKET_MID * LT.U - Vector3(0.0, LT.FLOOR * LT.U, 0.0))  # the basket's middle
	var n := 0
	for p: Vector3 in pts:
		for k in trees:
			var d: Vector3 = p - k.c
			var a: float = Vector2(d.x, d.z).length() / (k.r + TREE_MARGIN)
			var b: float = d.y / (k.h + TREE_MARGIN)
			if a * a + b * b < 1.0:
				n += 1
	return n


## rig.sweep_elev: the lowest elevation (READY_ELEV and up) at which the retracted ladder swings from
## heading `from` to `to` (dir: 1 clockwise, -1 anticlockwise, 0 the short way) through the fewest
## tree crowns: READY_ELEV when none is in the way.
func _sweep_elev(from: float, to: float, dir: int) -> float:
	var trees := _trees_near()
	if trees.is_empty():
		return LT.READY_ELEV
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
## when c lies on the turntable axis.
func _pose_toward(c: Vector2i) -> Dictionary:
	var fp := _impact(c)
	var axis := rig.to_global(LT.pt(LT.AXIS_A, 0.0, LT.TT_H))
	var dir := Vector3(fp.x - axis.x, 0.0, fp.z - axis.z)
	var dist := dir.length()
	if dist < 0.01:
		return {}
	var p := fp - dir / dist * minf(JET_REACH * 0.5 * game.TILE, dist * 0.5)  # well inside the jet's reach
	p.y = maxf(fp.y - game.FLOOR_HEIGHT * 0.5, LT.HINGE_H * LT.U * 0.6)
	return LT.pose_for(rig.to_local(p))


## The nearest fire (the gun's agent helps) within the reach: the job's building first.
func _fire_to_reach() -> Vector2i:
	var g = game.grid
	var best := Vector2i(-1, -1)
	var best_d := INF
	var r := int(ceil(REACH)) + 1
	for y in range(van.cell.y - r, van.cell.y + r + 1):
		for x in range(van.cell.x - r, van.cell.x + r + 1):
			var n := Vector2i(x, y)
			if not g.in_bounds(n) or not g.is_burning(n) or not g.agent_helps(n, agent) or not can_reach(n):
				continue
			var d := Vector2(n - van.cell).length() - (5.0 if g.bld[g.idx(n)] == work_bld and work_bld >= 0 else 0.0)
			if d < best_d:
				best_d = d
				best = n
	return best


## Someone waiting high up that the ladder can try for: the job's victim first, then the
## job's building, then anyone near the truck.
func _next_high_victim() -> Node3D:
	if work_victim != null and is_instance_valid(work_victim) and work_victim.needs_ladder() and not _skip.has(work_victim):
		return work_victim
	var best: Node3D = null
	var best_d := INF
	for v in _high_waiting():
		if not is_instance_valid(v) or not v.needs_ladder() or _skip.has(v) or _taken(v):
			continue
		var d := Vector2(v.cell - van.cell).length()
		if work_bld >= 0 and game.grid.bld[game.grid.idx(v.cell)] == work_bld:
			d -= 100.0
		if d < best_d and d < 12.0:
			best_d = d
			best = v
	return best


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


## Move the person along _walk (spread over STEP_TIME, or at walking pace on the ground); true at the end.
func _walk_person(delta: float) -> bool:
	if person == null or not is_instance_valid(person):
		person = null
		job = Job.WORK
		return false
	var step := PERSON_WALK * LT.U * delta if job == Job.STEP_OUT else 0.0
	var seg_time := STEP_TIME / maxf(1.0, float(_walk.size() - 1))
	while _walk.size() >= 2:
		var a: Vector3 = person.position
		var b: Vector3 = _walk[1]
		var d := a.distance_to(b)
		var move := step if job == Job.STEP_OUT else d * minf(1.0, delta / maxf(seg_time - _walk_t, 0.001))
		var flat := Vector3(b.x - a.x, 0.0, b.z - a.z)
		if flat.length() > 0.01:
			person.body.rotation.y = atan2(-flat.x, -flat.z)
		UnitKit.move_anim(person.body, "walk", PERSON_WALK)
		if job == Job.STEP_IN:
			_walk_t += delta
		if d <= move + 0.001:
			person.position = b
			_walk.remove_at(0)
			_walk_t = 0.0
			if job == Job.STEP_OUT:
				step -= d
				if step <= 0.0:
					break
			else:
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


func _start_step_out() -> void:
	job = Job.STEP_OUT
	var out: Vector3 = rig.flap_spot()
	out.y = 0.0
	if _is_cat(person):  # the cat stays in the basket: its child, waiting there, takes it
		person.hand_over()
		_walk = []
		return
	_walk = [person.position, rig.flap_spot(), out, game.sidewalk_spot(van.cell)]
	rig.persons_aboard = 0


func _process(_delta: float) -> void:
	if person != null and is_instance_valid(person) and job == Job.DOWN:
		person.position = rig.person_spot()  # riding the basket down


## On the kerb: the ambulance comes for them (a cat is already with its child); back up for the next one.
func _person_out() -> void:
	var v := person
	person = null
	rig.persons_aboard = 0
	if work_victim == v:
		work_victim = null
	var cat := _is_cat(v)
	if not cat:
		v.held = false
		game.on_victim_out(v)
	rig.set_flap_open(false)  # out of the basket: the flap shuts again
	job = Job.WORK
	if _done_here(cat):
		leave(Callable())
		game.callout("Ladder truck: all down. Packing up; it stays here.")


## After a cat rescue: nothing is left for the basket here (nobody else waiting high up nearby, no fire
## in reach), so the truck packs up and stays parked. A fire job's rescues leave it set up.
func _done_here(after_cat: bool) -> bool:
	if not after_cat or rig.mode != LT.Mode.RESCUE or game.demo:
		return false
	return _next_high_victim() == null and _fire_to_reach().x < 0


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
	var then := _then
	_then = Callable()
	if then.is_valid():
		then.call()
	else:
		_packed = true  # packed up where it stands: no hose until the next order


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
