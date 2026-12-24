extends "res://scripts/units/mobile_unit.gd"
## Crew transport (troop carrier). A carrier with a home bay (`bay`) keeps its own
## crew for good: it waits in the bay with them on board (St.HOME), drives them out,
## waits parked on scene, picks them up again and backs into its bay when sent home.
## Hose crews and rescue crews no longer walk out of the fire
## station: a transport van drives them to the road tile nearest their job
## (kerbside, not on a junction or hydrant), they get out and walk the rest, and
## the van pulls over to the kerb and parks out of the traffic. It drives back to
## the station once its crew is gone (dismissed or lost).
## Never lost to the fire (it keeps out of it, like the ambulance). Beacons flash
## while it drives out and while it is parked on scene.
## The player can select a van and move it (right-click: it drives to the kerb
## nearest the spot and parks, unloading any crew on board there), put a crew back
## in by moving the crew onto the van, and send it home with R (with its crew, if
## they are on board).

const BeaconsScript = preload("res://scripts/fx/beacons.gd")
const HeadlightsScript = preload("res://scripts/fx/headlights.gd")
const LadderTruckScript = preload("res://scripts/units/ladder_truck.gd")
const LadderJobScript = preload("res://scripts/units/ladder_job.gd")

const WRONG_WAY_TRIES := 8   # parking places a ladder truck looks at (_route_right_way)
const KERB_PULL := 0.22     # tiles a parked carrier pulls over toward the kerb

enum St { TO_DROP, UNLOADING, PARKED, RETURNING, PICKUP, HOME }

var home := Vector2i.ZERO   # station bay it came out of
var crew: Node3D = null     # the crew on board (until dropped off)
var dropped: Node3D = null  # the crew it brought out (it goes home once they are gone)
var target := Vector2i(-1, -1)  # where the crew wants to go
var drop := Vector2i(-1, -1)    # road tile it unloads on
var st: int = St.TO_DROP
var timer := 0.0
var waiting: Node3D = null       # crew walking over to be picked up
var pick := Vector2i(-1, -1)    # road tile it picks the crew up on
var park_pos := Vector3.ZERO
var park_dir := Vector3.ZERO
var light_bar: Node3D
var headlights: Node3D       # headlights, and the work lamps of the vehicles that have them
var loaded := false          # a crew is on board
var helmets: MeshInstance3D  # the crew's helmets in the windows (kit <model>_crew)
var ladder: Node3D = null    # a ladder truck's moving parts (ladder_truck.gd), null on every other carrier
var job: Node3D = null       # ... and its work: water, gun, rescues (ladder_job.gd)
var supply = null            # a ladder truck's water source (hydrant or engine): counted as a used outlet
var home_after_board := false  # the crew boarding now is going back to the station
var wanted_role := ""        # crew role picked while the crew was busy ("" none): station_manager.request_role
var wanted_agent := 0        # ... and the agent for an attack crew
var pending_dest := Vector2i(-1, -1)  # player move waiting for the crew to get back in (or to set someone down first)
var pending_victim: Node3D = null      # ... and the victim that move is for (the crew goes for them)


func _init() -> void:
	kind = Kind.TRANSPORT
	vtype = "carrier"  # the player's carriers set their own type (D.VEHICLE_INFO) before setup
	speed = D.TRANSPORT_SPEED


## Leave station bay tile `bay_tile` carrying crew `c`, for tile `dest`.
func dispatch(g: Node, bay_tile: Vector2i, c: Node3D, dest: Vector2i) -> void:
	home = bay_tile
	crew = c
	dropped = c
	loaded = true
	target = dest
	c.van = self
	setup(g, bay_tile)


## Stand in bay k with crew `c` on board, waiting for orders.
func park_home(g: Node, k: int, c: Node3D) -> void:
	bay = k
	home = g.grid.station_bays[maxi(k, 0)]
	crew = c
	dropped = c
	loaded = c != null
	st = St.HOME
	at_home = true
	if c:
		c.van = self
	setup(g, home)
	light_bar.active = false


func _make_model() -> Node3D:
	return UnitKit.make(model_name(), game.make_mat(D.GEAR_COLOR if is_ladder() else Color(0.95, 0.95, 0.95)))


## A ladder truck (kind "ladder"): a carrier-style vehicle with its own crew, plus the ladder rig.
func is_ladder() -> bool:
	return D.vehicle_kind(vtype) == "ladder"


## Kit model of this carrier's type (crew_van for today's).
func model_name() -> String:
	return str(D.vstat(vtype, "model"))


func size_id() -> String:
	return vtype if D.VEHICLE_SIZE.has(vtype) else "carrier"


func _move_speed() -> float:
	if ladder != null and (ladder.blocks_driving() or job.hose_st != job.Hose.NONE):
		return 0.0  # legs out, ladder up or hose on: the truck stands still
	return speed * float(D.vstat(vtype, "speed", 1.0)) * game.career.mult("driving")


func _setup_extra() -> void:
	light_bar = BeaconsScript.new()
	# On the model: turns with it. The lamp boxes of the base drawing; the ladder truck's bar is the engine's.
	light_bar.setup(model, "engine" if is_ladder() else "crew_van", size_id())
	headlights = HeadlightsScript.new()
	model.add_child(headlights)  # turns with the body
	headlights.setup(model as MeshInstance3D, game.daylight, size_id())
	helmets = UnitKit.make(model_name() + "_crew", game.make_mat(Color(0.95, 0.95, 0.95)))
	helmets.name = "Helmets"
	model.add_child(helmets)  # carrier space, turns with the body
	label.visible = false
	if is_ladder():
		ladder = LadderTruckScript.new()
		ladder.setup(model, game.make_mat(D.GEAR_COLOR))
		ladder.helmets = helmets
		job = LadderJobScript.new()
		job.setup(self)
	if st != St.HOME:
		_plan()


## The ladder rig moves with the truck's own step (and so stands still while the game is paused).
func advance(delta: float) -> void:
	super(delta)
	if ladder != null and game.is_playing():
		ladder.advance(delta)
		job.advance(delta)


## The crew's helmets show in the windows while a crew is aboard.
func sync_helmets() -> void:
	if helmets:
		var c = dropped
		helmets.visible = (loaded or (c != null and is_instance_valid(c) and c.alive and c.riding == self)) \
			and not (ladder != null and ladder.crew_out)  # a ladder truck's basket crew is out of the cab


func _frame() -> void:
	light_bar.flash()
	headlights.set_work(not at_home and path.is_empty())
	headlights.set_door(game.station, bay)
	# The crew on board is hidden: the carrier shows its picture (rescue, or the attack agent).
	var c = dropped
	var aboard: bool = c != null and is_instance_valid(c) and c.alive and c.riding == self
	sync_helmets()
	if pending_dest.x >= 0 and _crew_carrying():
		set_world_icon("do_carry")
		return
	if ladder != null:  # the truck's own crew keeps its kit: the picture follows the gun
		var need: String = job.next_step()
		set_world_icon(need if need != "" else ("" if not aboard else (Icons.agent(job.agent) if ladder.gun_out() else "rescue")))
		if world_icon:  # what it waits for swells and shrinks, to be noticed
			world_icon.scale = Vector3.ONE * (1.6 + 0.25 * sin(Time.get_ticks_msec() * 0.006) if need != "" else 1.0)
		return
	set_world_icon("" if not aboard else (Icons.agent(c.agent) if game.station_mgr.carrier_role(self) == "attack" else "rescue"))


func display_name() -> String:
	if ladder != null:
		var what: String = ["unit.ladder.en_route", "unit.ladder.parking", "unit.ladder.at_work", "unit.ladder.returning",
			"unit.ladder.parking", "unit.ladder.in_bay"][st]
		return tr("unit.with_state") % [tr("vehicle.ladder.name"), tr(what)]
	var state: String = ["unit.transport.en_route", "unit.transport.unloading", "unit.transport.parked",
		"unit.transport.returning", "unit.transport.picking_up", "unit.transport.in_bay"][st]
	# A station's own van is a troop carrier; one without a bay is a plain crew transport.
	var who := tr("vehicle.carrier.name") if bay >= 0 or st == St.HOME else tr("vehicle.crew_transport")
	var txt: String = tr("unit.with_state") % [who, tr(state)]
	if loaded and _crew_ok(crew):
		txt += tr("unit.transport.crew_on_board") % crew.display_name()
	return txt


func order_hint() -> String:
	if ladder != null:
		if job != null and job.manual():
			return tr("hint.ladder_manual")
		return tr("hint.ladder")
	return tr("hint.transport")


func drives() -> bool:
	return true


func parks_along_road() -> bool:
	return true


## On the road, not with its ladder out or a hose on.
func gives_way() -> bool:
	return ladder == null or not (ladder.blocks_driving() or job.hose_st != job.Hose.NONE)


## The ladder truck stays in the middle of its lane: its outriggers need the room both sides.
func park_shift() -> float:
	return 0.0 if is_ladder() else D.FIRE_PARK_SHIFT


## Driving units take part in traffic; once it has pulled over it is out of the way. A parked ladder
## truck is not, it stands in its lane (park_shift), nor a carrier that had to park on a junction.
func in_traffic() -> bool:
	return (st == St.TO_DROP or st == St.RETURNING or st == St.UNLOADING or st == St.PICKUP \
			or (st == St.PARKED and (is_ladder() or _on_crossing))) \
		and (backing == 0 or _body_on_road()) and not yielding


## Some of the body is still on a road (turning across it or backing off it into the bay).
func _body_on_road() -> bool:
	for t in body_tiles():
		if game.grid.is_street(t):
			return true
	return false


func passable(c: Vector2i) -> bool:
	var i: int = game.grid.idx(c)
	return game.grid.mat[i] != D.Mat.BUILDING and game.grid.intensity[i] < D.ENGINE_MAX_HEAT


func _crew_ok(c) -> bool:  # untyped: may be a freed node
	return c != null and is_instance_valid(c) and not c.is_queued_for_deletion() and c.alive


## The crew changed its order while on board: head for the new spot.
func retarget(dest: Vector2i) -> void:
	if st == St.RETURNING:
		# On its way home: turn round for the crew's new job (keeping the victim they go for).
		var v = crew.get("target_victim") if loaded and _crew_ok(crew) else null
		order_move(dest, v)
		return
	target = dest
	if st == St.TO_DROP:
		_plan()


## Kerbside road tile nearest (on foot) to `dest`: not the station or hospital, the aisle of a
## parking lot, a hydrant or a junction, nothing burning there. One that keeps its whole body off the junction is taken over a
## nearer one if it is close by (main.junction_leeway). (-1, -1) if there is none.
func _drop_tile(dest: Vector2i) -> Vector2i:
	var g = game.grid
	var goals := {}
	var claimed: Dictionary = game.claimed_tiles(self)
	for i in g.mat.size():
		var c: Vector2i = g.cell_of(i)
		if g.mat[i] != D.Mat.ROAD or g.lot_set.has(c) or g.water_at.has(c) or g.intensity[i] >= D.ENGINE_MAX_HEAT \
				or not game.lot_ok(c, self) or not game.park_clear(c, self, claimed):
			continue
		if _kerb_of(c) != Vector2i.ZERO:
			goals[c] = true
	var free := {}
	for c in goals:
		if not game.blocks_junction(c, self):
			free[c] = true
	if ladder != null:  # a ladder truck sent to a high window parks in front of that wall
		var front: Vector2i = job.rescue_park(free, dest)
		var score: float = job.park_score
		if front.x < 0 or score >= job.BRUSH_COST:  # none, or only one right against the wall: a junction is better
			var any: Vector2i = job.rescue_park(goals, dest)
			if any.x >= 0 and (front.x < 0 or job.park_score < score):
				front = any
		if front.x >= 0:
			return front
		if job.to_tree():  # ... and one sent to a fallen tree where its sling reaches the pieces
			var by_tree: Vector2i = job.tree_park(free, goals)
			if by_tree.x >= 0:
				return by_tree
			dest = job.work_fallen.ladder_spot()
	var near := _nearest_kerb(dest, goals, free)
	if near.x >= 0 and game.vehicle_claims(near, self, claimed, true):
		# Room there only if it comes down the lane: one with room either way, if it is close by.
		var roomy := func(c: Vector2i) -> bool: return not game.vehicle_claims(c, self, claimed, true)
		var other := _nearest_kerb(dest, _only(goals, roomy), _only(free, roomy))
		if other.x >= 0 and maxi(absi(other.x - near.x), absi(other.y - near.y)) <= D.PARK_JUNCTION_SEARCH:
			near = other
	if ladder != null:  # ... and sent to a fire, where it finds water too
		for from in [free, goals]:
			var wet: Vector2i = job.water_park(from, dest, near)
			if wet.x >= 0:
				return wet
	return near


## The keys of `from` that `ok` accepts, as keys.
func _only(from: Dictionary, ok: Callable) -> Dictionary:
	var out := {}
	for c in from:
		if ok.call(c):
			out[c] = true
	return out


## Of the kerb tiles `goals` the nearest to `dest` on foot, one of `free` (off the junctions) if it is close by.
func _nearest_kerb(dest: Vector2i, goals: Dictionary, free: Dictionary) -> Vector2i:
	var g = game.grid
	var dest_b: int = g.bld[g.idx(dest)]
	var walk := func(c: Vector2i) -> bool:
		var j: int = g.idx(c)
		if g.mat[j] == D.Mat.BUILDING and g.bld[j] != dest_b:
			return false
		return g.intensity[j] < D.CREW_MAX_HEAT
	var p: Array[Vector2i] = g.bfs_path(dest, goals, walk)
	if p.is_empty():
		return Vector2i(-1, -1)
	var best: Vector2i = p.back()
	if not free.has(best):
		p = g.bfs_path(dest, free, walk)
		if not p.is_empty() and maxi(absi(p.back().x - best.x), absi(p.back().y - best.y)) <= game.junction_leeway(dest):
			return p.back()
	return best


## Direction from road tile c to the verge beside it (yard or building), or ZERO.
func _kerb_of(c: Vector2i) -> Vector2i:
	var g = game.grid
	var lane: Vector2i = g.lane_dir(c)
	var other := Vector2i.ZERO
	for d: Vector2i in g.DIRS:
		var n: Vector2i = c + d
		if g.in_bounds(n) and g.mat[g.idx(n)] != D.Mat.ROAD:
			if d.x * lane.x + d.y * lane.y == 0:
				return d
			if other == Vector2i.ZERO:
				other = d  # where the road ends or bends: only taken when nothing runs beside the lane
	return other


## Parked and waiting on its crew: free to drive them somewhere else.
func can_pick_up() -> bool:
	return st == St.PARKED and _crew_ok(dropped)


## Crew c wants a ride to `dest`: drive to the kerb nearest them. Returns the
## pick-up tile, or (-1, -1) if a ride doesn't help (no road, same kerb at both ends).
func pick_up(c: Node3D, dest: Vector2i) -> Vector2i:
	var p := _drop_tile(c.cell)
	var d := _drop_tile(dest)
	if p.x < 0 or d.x < 0 or p == d:
		return Vector2i(-1, -1)
	var route: Array[Vector2i] = game.grid.road_path(cell, {p: true}, passable)
	if route.is_empty() and cell != p:
		return Vector2i(-1, -1)
	waiting = c
	pick = p
	target = dest
	st = St.PICKUP
	light_bar.active = true
	_plan()
	return p


## Crew c took another order before getting in: stay parked where it is.
func release(c: Node3D) -> void:
	if st == St.PICKUP and waiting == c:
		waiting = null
		home_after_board = false
		pending_dest = Vector2i(-1, -1)
		pending_victim = null
		st = St.PARKED
		park_pos = position
		path.clear()


## Crew within a step of the van at the pick-up: they get in, off it goes.
func _try_board() -> void:
	var d: Vector2i = waiting.cell - cell
	if absi(d.x) + absi(d.y) > 1:
		return
	# Van parked on the pick-up and the crew there or just stepping up to it,
	# or the crew waiting on the pick-up and the van right beside it.
	var van_there: bool = cell == pick and path.is_empty() \
		and (waiting.cell == pick or waiting.path.is_empty() or waiting.path[0] == pick)
	if not van_there and waiting.cell != pick:
		return
	var c := waiting
	waiting = null
	c.board(self)
	c.position = position
	c.cell = cell
	crew = c
	dropped = c
	loaded = true
	c.van = self
	if home_after_board:
		home_after_board = false
		_go_home(true)  # crew rides back to the station
	elif pending_dest.x >= 0:
		var next_dest := pending_dest
		var next_victim: Node3D = pending_victim if is_instance_valid(pending_victim) else null
		pending_dest = Vector2i(-1, -1)
		pending_victim = null
		st = St.PARKED
		order_move(next_dest, next_victim)
	elif target.x < 0:
		st = St.PARKED  # loaded by the player: wait here for orders
		park_pos = position
		path.clear()
	else:
		st = St.TO_DROP
		_plan()


func _cancel_pickup() -> void:
	var c := waiting
	waiting = null
	home_after_board = false
	pending_dest = Vector2i(-1, -1)
	pending_victim = null
	if _crew_ok(c):
		st = St.PARKED
		park_pos = position
		path.clear()
		c.ride_cancelled()
	else:
		_go_home()


func _plan() -> void:
	var goals := {home: true}
	if st == St.RETURNING and bay >= 0:
		path = home_route()  # round to its back-in spot (mobile_unit.home_route)
		goal = path[path.size() - 1] if not path.is_empty() else cell
		if path.is_empty() and at_back_in_spot():
			_arrived()
		return
	if st == St.PICKUP:
		var pp: Array[Vector2i] = _route({pick: true})
		path.clear()
		if pp.is_empty():
			if cell != pick:
				_cancel_pickup()
			return
		goal = pp[pp.size() - 1]
		pp.remove_at(0)
		path = pp
		return
	if st == St.TO_DROP:
		drop = _drop_tile(target)
		if drop.x < 0:
			_unload()  # no road near the job: the crew walks from here
			return
		goals = {drop: true}
	var p: Array[Vector2i] = _route(goals)
	if st == St.TO_DROP and ladder != null:
		p = _route_right_way(p)
	path.clear()
	if p.is_empty():
		if st == St.TO_DROP:
			_unload()
		else:
			goal = Vector2i(-1, -1)  # no way home yet: retried every sim tick
		return
	goal = p[p.size() - 1]
	p.remove_at(0)
	path = p
	if path.is_empty():
		_arrived()


## A ladder truck's route `p` to its drop tile, or to the next best one while it would stop there facing the
## wrong way for its ladder. `p` again when no other place reaches the person.
func _route_right_way(p: Array[Vector2i]) -> Array[Vector2i]:
	var first := drop
	job.forget_wrong_ways()
	var q := p
	for i in WRONG_WAY_TRIES:
		var dir: Vector2i = q[-1] - q[-2] if q.size() > 1 else heading()
		if q.is_empty() or not job.parks_wrong_way(drop, dir):
			break
		drop = _drop_tile(target)
		q = _route({drop: true})
	var ok: bool = not q.is_empty() and (drop == first or job.reaches_from_tile(drop))
	job.forget_wrong_ways()
	if ok:
		return q
	drop = first
	return p


## Back to the station bay; with_crew: the crew on board rides along and is
## taken off the map there too (game.on_unit_returned).
func _go_home(with_crew := false) -> void:
	if not with_crew:
		crew = null
		loaded = false
	pending_dest = Vector2i(-1, -1)
	pending_victim = null
	st = St.RETURNING
	returning = true
	light_bar.active = false
	_plan()


## Player crew (or a crew going home) wants in: wait right here for them.
## Only a parked van with nobody on board and nobody else coming.
func call_to_board(c: Node3D, going_home := false) -> bool:
	if st != St.PARKED or loaded or waiting != null:
		return false
	waiting = c
	pick = cell
	target = Vector2i(-1, -1)
	home_after_board = going_home
	st = St.PICKUP
	path.clear()
	return true


## Player order: drive to the kerb nearest tile c and park (unloading a crew on board).
## victim: the person at c the crew goes for once out (kept if the crew has to get back in first).
func order_move(c: Vector2i, victim: Node3D = null) -> bool:
	if ladder != null:
		if game.grid.station_set.has(c):
			return order_return()
		return job.order(c, victim, _drive_to)
	return _drive_to(c, victim)


## Parked at the kerb (pulled over, or pulling over).
func is_parked() -> bool:
	return st == St.PARKED


func _drive_to(c: Vector2i, victim: Node3D = null) -> bool:
	if game.grid.station_set.has(c):
		return order_return()  # back into its bay
	# On its way home it takes a new job, also while it backs into its bay (it drives straight out again).
	var stop := _drop_tile(c)
	if stop.x < 0:
		game.callout(tr("radio.transport.no_kerb"), "let_go", self)
		return false
	# Stopped with the doors just opening: the crew gets out here for the new job if this is the place for it,
	# else it stays on board and the carrier drives on. Refusing the order would drop it without the player noticing.
	if st == St.UNLOADING and stop == cell and loaded and _crew_ok(crew):
		target = c
		crew.ride_to(c, victim)
		return true
	# Never drive off without its own crew: they get back in first, then it goes.
	if not loaded and _crew_ok(dropped) and bay >= 0:
		if waiting == dropped:
			pending_dest = c
			pending_victim = victim
			if home_after_board:  # they were getting in to go home: the new job comes first
				home_after_board = false
				dropped.returning = false
			return true
		if st == St.PARKED and dropped.order_board(self):
			pending_dest = c
			pending_victim = victim
			game.callout(tr("radio.carrier.crew_getting_in"), "hourglass", self)
			return true
		if _crew_carrying():
			_after_carrying(c, victim)
			return true
		game.callout(tr("radio.carrier.crew_cannot_get_in"), "let_go", self)
		return false
	if waiting != null:
		game.callout(tr("radio.transport.wait_crew"), "hourglass", self)
		return false
	target = c
	if loaded and _crew_ok(crew):
		crew.ride_to(c, victim)
	if st == St.RETURNING:
		game.callout(tr("radio.carrier.turning"), "hourglass", self)
	_leave_home()
	st = St.TO_DROP
	light_bar.active = true
	_plan()
	if ladder != null:
		job.on_way()
	return true


## Parked, with its crew out carrying someone on the stretcher: they can't get in before they have set
## them down.
func _crew_carrying() -> bool:
	return st == St.PARKED and bay >= 0 and not loaded and _crew_ok(dropped) and dropped.get("carrying") != null


## An order given meanwhile (tile c, its bay: home) is carried out as soon as the stretcher is down
## (on_sim_tick). Until then the carrier shows the stretcher above it.
func _after_carrying(c: Vector2i, victim: Node3D = null) -> void:
	pending_dest = c
	pending_victim = victim
	game.callout(tr("radio.carrier.crew_carrying"), "hourglass", self)


## Player order (R): drive back to the station, with the crew if they are on board.
func order_return() -> bool:
	if ladder != null and not job.ready_to_drive():
		if st == St.RETURNING or st == St.HOME:
			return false
		if job.busy_rescuing():
			game.callout(job.busy_text(), "hourglass", self)
			return false
		job.leave(func() -> void: _return_now())
		game.callout(tr("radio.ladder.packing_home"), "st_back", self)
		return true
	return _return_now()


func _return_now() -> bool:
	if st == St.RETURNING or st == St.HOME:
		return false
	pending_dest = Vector2i(-1, -1)
	pending_victim = null
	# Its own crew is already walking over to get in: they ride home once on board
	# (driving off now would leave them on foot, waiting for a carrier that is gone).
	if bay >= 0 and waiting == dropped and _crew_ok(dropped):
		if home_after_board:
			return false
		home_after_board = true
		dropped.returning = true
		game.callout(tr("radio.carrier.crew_getting_in"), "hourglass", self)
		return true
	# A carrier never leaves its own crew behind: they walk over and get in first.
	if bay >= 0 and not loaded and _crew_ok(dropped) and waiting == null:
		if _crew_carrying():
			_after_carrying(home)
			return true
		if st == St.PARKED and dropped.order_return():
			return true
		game.callout(tr("radio.carrier.crew_first"), "hourglass", self)
		return false
	if waiting != null:
		var w := waiting
		release(w)
		if _crew_ok(w):
			w.ride_cancelled()
	game.callout(tr("radio.transport.heading_home") % (tr("radio.transport.with_crew") if loaded else ""), "st_back", self)
	_go_home(loaded and _crew_ok(crew))
	return true


func on_sim_tick() -> void:
	if st == St.HOME or backing > 0:
		return
	if st == St.RETURNING:
		if bay >= 0:
			if path.is_empty() and not at_back_in_spot():
				_plan()
			elif _route_blocked():
				_plan()
			return
		if path.is_empty() and cell != home:
			_plan()
		elif _route_blocked():
			_plan()
		return
	if st == St.PARKED:
		if loaded:
			if not _crew_ok(crew):
				_go_home()
		elif not _crew_ok(dropped):
			_go_home()
		elif pending_dest.x >= 0 and not _crew_carrying():
			var c := pending_dest
			var v: Node3D = pending_victim if is_instance_valid(pending_victim) else null
			pending_dest = Vector2i(-1, -1)
			pending_victim = null
			order_move(c, v)
		return
	if st == St.PICKUP:
		if not _crew_ok(waiting):
			waiting = null
			_go_home()
		elif _route_blocked() or (path.is_empty() and cell != pick):
			_plan()
		if st == St.PICKUP:
			_try_board()
		if st == St.PICKUP and waiting.path.is_empty() and waiting.cell != pick:
			waiting._path_to({pick: true}, true)  # there was no way to it when they were called
		return
	if (loaded and not _crew_ok(crew)) or (not loaded and not _crew_ok(dropped)):
		_go_home()  # crew dismissed or lost
		return
	if st == St.TO_DROP and (_route_blocked() or (path.is_empty() and cell != drop)):
		_plan()


## Its drop-off tile turned out taken (another vehicle stands there): pick another.
func repick_stop() -> void:
	if st == St.TO_DROP:
		_plan()


func _route_blocked() -> bool:
	for c in path:
		if c != goal and not passable(c):
			return true
	return false


func _after_step() -> void:
	if crew != null and is_instance_valid(crew) and crew.riding == self:
		crew.position = position
		crew.cell = cell


func _arrived() -> void:
	if st == St.RETURNING and bay >= 0:
		_check_home()  # on the apron: back in (game.on_unit_returned once in)
		return
	if st == St.RETURNING:
		if cell == home:
			if loaded and _crew_ok(crew):
				game.on_unit_returned(crew)
			crew = null
			loaded = false
			game.on_transport_home(self)
		return
	if st == St.TO_DROP:
		if ladder != null:  # its crew works from the basket: it parks and sets up
			_park()
			job.on_parked()
			return
		st = St.UNLOADING
		timer = D.TRANSPORT_UNLOAD_TIME


func _idle(delta: float) -> void:
	match st:
		St.PICKUP:
			if _crew_ok(waiting):
				_try_board()
		St.UNLOADING:
			timer -= delta
			if timer <= 0.0:
				_unload()
		St.PARKED:
			# Pull over to the kerb, along the road.
			position = position.move_toward(park_pos, delta * 1.5)
			if park_dir != Vector3.ZERO:
				var want := position + park_dir
				var cur := position - basis.z
				_face(cur.lerp(want, minf(1.0, delta * 4.0)))


## The crew gets out on the side nearer its job and goes about it; the van pulls over.
func _unload() -> void:
	if ladder != null:  # no road near the job: it sets up where it stands
		_park()
		job.on_parked()
		return
	if not loaded:
		_park()  # moved empty by the player
		return
	if not _crew_ok(crew):
		_go_home()
		return
	var c := crew
	crew = null
	loaded = false
	var out := _step_out_tile(c)
	c.dismount(out, game.cell_to_world(out))
	_park()


## Tile next to the van where crew c gets out: of its two sides the one with the shorter walk to their
## job, round the van as it stands here. As far from both, or with no job or no way there: the kerb side
## first, then any free neighbour they can stand on. The van's own tile only if boxed in.
func _step_out_tile(c: Node3D) -> Vector2i:
	var g = game.grid
	var kerb := _kerb_of(cell)
	var dirs: Array = [kerb] if kerb != Vector2i.ZERO else []
	for d in g.DIRS:
		if d != kerb:
			dirs.append(d)
	var free: Array = dirs.map(func(d: Vector2i) -> Vector2i: return cell + d).filter(func(n: Vector2i) -> bool:
		return g.in_bounds(n) and not g.lot_set.has(n) and not g.blocked_set.has(n) and not covers(n) \
			and c.passable(n) and not game.tile_taken(n, c))
	if free.is_empty():
		return cell
	var ahead := heading()
	var sides: Array = free.filter(func(n: Vector2i) -> bool: return n - cell != ahead and n - cell != -ahead)
	var goals: Dictionary = c.job_goals() if free.size() > 1 else {}
	if goals.is_empty():
		return free[0]
	var best: Vector2i = free[0]
	var least: int = c.walk_from(best, goals)
	for n: Vector2i in sides:
		var steps: int = c.walk_from(n, goals)
		if steps >= 0 and (least < 0 or steps < least):
			best = n
			least = steps
	return best


## Where the vehicle's own point stands parked on kerb tile c.
func park_point(c: Vector2i) -> Vector3:
	var kerb := _kerb_of(c)
	return game.cell_to_world(c) + Vector3(kerb.x, 0, kerb.y) * (game.TILE * KERB_PULL)


## The two ways it may face parked on kerb tile c, along the kerb.
func park_ways(c: Vector2i) -> Array[Vector3]:
	var kerb := _kerb_of(c)
	var along := Vector3(kerb.y, 0, -kerb.x) if kerb != Vector2i.ZERO else Vector3.FORWARD
	return [along, -along]


## Pull over to the kerb, along the road; beacons keep flashing while parked on scene.
func _park() -> void:
	var kerb := _kerb_of(cell)
	st = St.PARKED
	light_bar.active = true
	path.clear()
	park_pos = park_point(cell)
	# Face along the road, keeping the way it came in (or any way along the kerb).
	park_dir = Vector3.ZERO
	if kerb != Vector2i.ZERO:
		var along := Vector3(kerb.y, 0, -kerb.x)
		park_dir = along if along.dot(-basis.z) >= 0.0 else -along
