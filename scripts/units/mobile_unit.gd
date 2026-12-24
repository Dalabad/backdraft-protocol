extends Node3D
## Shared base for everything that moves on the map: fire engines (fire_engine.gd),
## rescue crews (rescue_crew.gd), hose crews (hose_crew.gd) and ambulances
## (ambulance.gd). Holds what they all do: walking/driving a tile path with
## traffic (hitboxes), facing, the selection ring and label, and being lost to
## the fire. Every unit starts in the fire station and heads out from there.
## Vehicles belong to a bay (`bay`): they wait there between jobs, drive home to it,
## swing round on the apron and back in, so they always leave forwards.

const D = preload("res://scripts/core/game_data.gd")
const UnitKit = preload("res://scripts/world/unit_kit.gd")
const Icons = preload("res://scripts/ui/icons.gd")
const VehicleMotion = preload("res://scripts/fx/vehicle_motion.gd")
const RoofNumberScript = preload("res://scripts/units/roof_number.gd")

enum Kind { ENGINE, CREW, HOSE_CREW, AMBULANCE, TRANSPORT, ATTACK, CAR }

var game: Node
var kind: int = Kind.ENGINE
var vtype := ""  # the player's vehicles: their type (D.VEHICLE_INFO id)
var cell := Vector2i.ZERO
var path: Array[Vector2i] = []
var stepping_to := Vector2i(-1, -1)  # tile being moved into (part of the hitbox)
## Vehicles longer than a tile: the tiles behind `cell` the body still stands on, nearest
## first (part of the hitbox). Filled as it drives; see body_length() and D.trail_tiles.
var trail: Array[Vector2i] = []
var stop_repicks := 0  # parking spots in a row found taken on arrival (main._moves_stop)
var round_tried := Vector2i(-1, -1)  # last tile ahead found under a standing vehicle (main._goes_round)
var against: Array[Vector2i] = []    # stretch of its route in the oncoming lane it has set out on (main._waits_for_gap)
var _keep_off := {}                  # tiles the route being planned stays off (route_round)
var blocked_for := 0.0               # seconds waiting on another unit in the way
var goal := Vector2i(-1, -1)
var speed := 2.0  # tiles per second
var alive := true
var selected := false
## Crew transport carrying this crew out of the station (hidden on board), else null.
var riding: Node3D = null
## The crew's own transport van (it waits parked near them), else null.
var van: Node3D = null
## Walking to meet the van for a ride (the van), else null.
var boarding: Node3D = null
## Heading back to the fire station (R).
var returning := false
## Home bay (index into grid.station_bays), -1 for none (removed when it gets back).
var bay := -1:
	set(v):
		bay = v
		_sync_roof_number()
## Parked in its bay, waiting for a job.
var at_home := false
## Backing into the bay: 1 swinging round on the apron, 2 reversing in.
var backing := 0
var _turn_left := 0.0
var _still_for := 0.0
var motion := VehicleMotion.new()  # vehicles: rolling wheels, body lean, brake lights
var _last_pos := Vector3.ZERO
## Vehicles: the heading of the body (model). The node itself turns at once (logic and
## tests rely on that); the body steers like a real vehicle (see _steer_model). It also
## swings out sideways (model x, metres) to pass a car stopped at the kerb.
var model_yaw := NAN
## Vehicles: the points the node has driven through (XZ), newest first, corners only and
## reaching back at least as far as the rear axle (D.rear_axle).
var _track := PackedVector2Array()
## Vehicles: the node's heading the last time it drove forwards, and whether the body
## was steering along the track then (not easing round).
var _drive_yaw := NAN
var _steering := false
var _flee := false  # a crew cut off by the fire: hotter tiles are passable too (rescue_crew.passable)
var _walk_round := true  # walkers' passable() avoids parked vehicles (off for a boxed-in retry)
var pass_side := 0.0
var _spin_off := Vector2.ZERO  # the body's offset from the node while it turns on the spot (XZ, see _spin_offset)
var _spin_want := NAN  # the heading the body is turning to on the spot, where its middle and heading were when that turn began
var _spin_yaw := 0.0
var _spin_from := Vector2.ZERO
var _front_off := Vector2.ZERO  # the body's front axle, from the node (rounded corners, see _front_target)
var _turn_at := Vector2(NAN, NAN)  # last tile centre where the node turned, and the way it came in
var _turn_in := Vector2.ZERO
var _turn_r := 0.0  # how far before and after _turn_at the front axle curves
var _pull := 0.0  # body eased forward in its bay (see _bay_pull)
## Pulled over at the kerb for a vehicle with its beacons on (see _give_way).
var yielding := false
var _give_way_left := 0.0

var model: Node3D  # Blender kit model (crews: rigged, see UnitKit.make_rigged)
var roof_number: Node3D = null  # the player's vehicles: the number of their bay on the roof (roof_number.gd)
var ring: MeshInstance3D
var label: Label3D
var world_icon: Sprite3D = null  # picture above the unit (agent or crew role), for players who can't read
var world_icon_name := ""
## Crews: [icon, text] while a call's work site holds this crew at a job there (site_tasks.gd,
## fallen_tree.gd); the site sets and clears it. Shown by crew_status ahead of the crew's own work.
var site_job: Array = []


## Start at tile c (a fire station bay), facing out of the bay.
func setup(g: Node, c: Vector2i) -> void:
	game = g
	cell = c
	position = game.cell_to_world(c)
	model = _make_model()
	add_child(model)
	_face(position + Vector3(1, 0, 0))  # out of the station bay
	ring = MeshInstance3D.new()
	var rm := TorusMesh.new()
	rm.inner_radius = 0.9
	rm.outer_radius = 1.05
	rm.rings = 32
	rm.ring_segments = 4
	ring.mesh = rm
	ring.position.y = 0.05
	ring.material_override = game.make_mat(Color(0.3, 1.0, 0.4), true)
	ring.visible = false
	add_child(ring)
	label = Label3D.new()
	label.layers = D.LABEL_LAYER  # hidden in the menu city
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.pixel_size = 0.008
	label.font_size = 44
	label.outline_size = 12
	label.position.y = 2.2
	add_child(label)
	if drives() and RoofNumberScript.SPOTS.has(size_id()):
		roof_number = RoofNumberScript.new()
		roof_number.setup(size_id())
		model.add_child(roof_number)  # on the body: turns and leans with it
		_sync_roof_number()
	_setup_extra()


## The roof shows the number of this vehicle's bay; nothing without a bay of its own.
func _sync_roof_number() -> void:
	if roof_number:
		roof_number.show_number(str(bay + 1) if bay >= 0 else "")


const ICON_SIZE := 0.576  # metres: a picture above a unit
## Pictures shown larger than that: the wrong agent sign and the ladder truck a rescue crew needs ask the
## player to act, the rest only report.
const BIG_ICONS := {"cross": 2.8, "ladder": 2.0}


## Show icon `name` (scripts/ui/icons.gd) above the unit, above its label; "" hides it. With `small`
## the icon carries that icon as a round badge in its bottom-right corner (Icons.badge).
func set_world_icon(name: String, small := "") -> void:
	var key := name if small == "" or name == "" else name + "+" + small
	if key == world_icon_name:
		return
	world_icon_name = key
	if world_icon == null:
		world_icon = Sprite3D.new()
		world_icon.layers = D.LABEL_LAYER  # hidden in the menu city
		world_icon.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		world_icon.no_depth_test = true
		world_icon.render_priority = 10
		add_child(world_icon)
	if name == "":
		world_icon.texture = null
	else:
		var big: float = BIG_ICONS.get(name, 1.0)
		var px := 64 if big == 1.0 else 128  # a big sign is drawn finer, not blown up
		world_icon.texture = Icons.tex(name, px) if small == "" else Icons.badge(name, small, px)
		world_icon.pixel_size = ICON_SIZE * big / px
		# The foot of every picture stands at the same height over the label: a big one grows upward.
		world_icon.position.y = (label.position.y if label else 2.0) + 0.8 + ICON_SIZE * (big - 1.0) * 0.5
	sync_world_icon()


## Crews on foot: what the crew is doing right now, as [icon, text, badge, colour] (see show_status);
## [] keeps the label as the unit sets it itself (vehicles).
func crew_status() -> Array:
	return []


## Show crew_status above the crew: the picture first (with the crew's badge), the short text under it.
func refresh_status() -> void:
	var s := crew_status()
	if s.is_empty() or label == null:
		return
	set_world_icon(s[0], s[2])
	var text := tr(s[1])
	if label.text != text:
		label.text = text
	label.modulate = s[3]


## Status entry for crew_status: icon, short text (a translation key), the crew's badge icon and the text colour.
static func status(icon: String, text: String, badge := "", col := Color(1, 1, 1)) -> Array:
	return [icon, text, badge, col]


## Translation key of "Spraying water", "Spraying foam" or "Spraying CO2".
static func spray_text(a: int) -> String:
	return ["status.spraying_water", "status.spraying_foam", "status.spraying_co2"][clampi(a, 0, 2)]


## Standing at a flood whose pumps run: the crew minds the pumps.
func _minding_pumps() -> bool:
	for f in game.floods:
		if is_instance_valid(f) and f.open() and f.pumps_running() > 0 and f.near(cell):
			return true
	return false


## The icon floats over units out on the map; parked in a bay it would poke out of the roof.
func sync_world_icon() -> void:
	if world_icon:
		world_icon.visible = world_icon_name != "" and not at_home


# ---------------------------------------------------------------- overridden per unit

func _make_model() -> Node3D:
	return null


func _setup_extra() -> void:
	pass


func display_name() -> String:
	return ""


func order_hint() -> String:
	return ""


func passable(_c: Vector2i) -> bool:
	return false


## Vehicle size id (D.VEHICLE_SIZE key); "" for people on foot.
func size_id() -> String:
	return ""


## Length of the body in game units (0 on foot).
func body_length() -> float:
	return D.vehicle_size(size_id())[0]


## The body stands on tile c: its own tile or one its tail still covers.
func covers(c: Vector2i) -> bool:
	return cell == c or trail.has(c)


## Every tile the body stands on, own tile first.
func body_tiles() -> Array[Vector2i]:
	var out: Array[Vector2i] = [cell]
	out.append_array(trail)
	return out


## Placed (not driven) on `cell` facing `fwd`: the tail covers the road tiles straight
## behind it, as far as the body reaches and the road (or a parking lot) goes.
func reset_trail(fwd := Vector2i.ZERO) -> void:
	trail.clear()
	if fwd == Vector2i.ZERO:
		return
	var g = game.grid
	var c := cell
	for k in D.trail_tiles(body_length()):
		c -= fwd
		if not g.in_bounds(c) or not (g.is_street(c) or g.park_set.has(c)):
			break
		trail.append(c)


## Just moved from tile `from` onto `cell`: the tail follows into the tiles it left.
## Reversing, the tail leads: it holds the road or lot tiles ahead of it the way it backs.
func _shift_trail(from: Vector2i) -> void:
	var n := D.trail_tiles(body_length())
	if n == 0:
		trail.clear()
		return
	if backing > 0:
		trail = reverse_tail(cell, cell - from)
		return
	trail.push_front(from)
	trail.erase(cell)  # turned back onto a tile the tail still held
	while trail.size() > n:
		trail.pop_back()
	# Turning here: once round, the body lies straight behind it down the new road, so the
	# tail also holds those tiles (until it has driven on).
	var ahead: Vector2i = cell
	for p in path:
		if p != cell:
			ahead = p
			break
	if ahead != cell and ahead - cell != cell - from:
		var g = game.grid
		var out: Vector2i = ahead - cell
		var c := cell
		for k in n:
			c -= out
			if not g.in_bounds(c) or not (g.is_street(c) or g.park_set.has(c)):
				break
			if not trail.has(c):
				trail.append(c)


## Reversing onto tile c in direction `back`: the road or lot tiles past c that the
## leading tail covers.
func reverse_tail(c: Vector2i, back: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var g = game.grid
	var t := c
	for k in D.trail_tiles(body_length()):
		t += back
		if not g.in_bounds(t) or not (g.is_street(t) or g.park_set.has(t)):
			break
		out.append(t)
	return out


## May push past a unit in its way after waiting D.BLOCK_SQUEEZE_TIME (ambient cars don't).
func can_squeeze() -> bool:
	return true


## Takes part in traffic (hitboxes). Not while riding in a transport, nor while pulled over
## for a vehicle with its beacons on (like a city car, it lets that vehicle by).
func in_traffic() -> bool:
	return riding == null and not yielding


## Pulls over for a vehicle with its beacons on while it drives without its own (fire
## service vehicles on the road, see _give_way). Off for vehicles at work.
func gives_way() -> bool:
	return false


## Every tile its body stands on is clear of other traffic (back into the lane after
## pulling over: a long body waits until the whole gap is free).
func lane_free() -> bool:
	for t in body_tiles():
		if game.tile_taken(t, self):
			return false
	return true


## Its whole body is in one lane, off the junctions: pulling over to the kerb makes room.
func _can_pull_over() -> bool:
	var tiles := body_tiles()
	return not tiles.any(func(t: Vector2i) -> bool: return game.grid.is_junction(t)) \
		and (tiles.all(func(t: Vector2i) -> bool: return t.x == cell.x) or tiles.all(func(t: Vector2i) -> bool: return t.y == cell.y))


## Driving with its beacons off, a vehicle that gives_way() pulls over to the kerb for one
## with its beacons on (traffic.emergency_near), like a city car: it holds there until that
## vehicle is D.CAR_YIELD_DIST away, then D.CAR_YIELD_HOLD more, and drives on once its lane
## is free again (or has not been for D.BLOCK_QUEUE_TIME). Its own beacons on (both on an emergency), it never pulls over. True
## while it holds.
func _give_way(delta: float) -> bool:
	var traffic = game.traffic
	if traffic == null or not gives_way() or not drives() or path.is_empty() or backing > 0 or at_home \
			or may_go_wrong_way() or game.grid.station_set.has(cell):
		yielding = false
		return false
	if traffic.emergency_near(self):
		if not yielding and not _can_pull_over():
			return false  # on a junction or round a bend it would stand across the road: clear it first
		if not yielding:
			stepping_to = Vector2i(-1, -1)  # stays where it is: the tile ahead is free for the vehicle passing
			blocked_for = 0.0
		yielding = true
		_give_way_left = D.CAR_YIELD_HOLD
		return true
	if not yielding:
		return false
	_give_way_left -= delta
	if _give_way_left <= 0.0 and (lane_free() or _give_way_left < -D.BLOCK_QUEUE_TIME):
		yielding = false
		return false
	return true


## Dropped off by its transport on road tile c, at world point `at`: step out and get on with the job.
func dismount(c: Vector2i, at: Vector3) -> void:
	riding = null
	cell = c
	stepping_to = Vector2i(-1, -1)
	position = at
	visible = true
	_on_dismount()


## On board, about to get out: settle what the crew does next and return the tiles its walk there may end
## on ({}: nowhere to go).
func job_goals() -> Dictionary:
	return {}


## Steps of the walk to `goals` for a crew on board that gets out on tile c; -1 if there is no way
## round their vehicle.
func walk_from(c: Vector2i, goals: Dictionary) -> int:
	var was_cell := cell
	var was_riding := riding
	cell = c
	riding = null  # on foot its own vehicle is in the way like any other
	var way := _route(goals)
	cell = was_cell
	riding = was_riding
	return -1 if way.has(riding.cell) else way.size() - 1


## Just got out of the transport (also: a ride fell through, carry on on foot).
func _on_dismount() -> void:
	pass


## Long way to `dest` on foot: call the crew's van to pick them up and drive them
## near it. True if the van is coming (the crew then walks to meet it).
func _ride_if_far(dest: Vector2i) -> bool:
	if van == null or not is_instance_valid(van) or not van.can_pick_up():
		return false
	var walk: Array[Vector2i] = game.grid.bfs_path(cell, {dest: true}, passable)
	if not walk.is_empty() and walk.size() - 1 < D.CREW_RIDE_MIN_TILES:
		return false
	var pick: Vector2i = van.pick_up(self, dest)
	if pick.x < 0:
		return false
	boarding = van
	if not _path_to({pick: true}, true):
		path.clear()  # can't walk to the kerb: the van comes right here
	return true


## A new order: no longer waiting on the van.
func _stop_boarding() -> void:
	if boarding != null and is_instance_valid(boarding):
		boarding.release(self)
	boarding = null


## The van could not make it: walk the rest.
func ride_cancelled() -> void:
	boarding = null
	path.clear()
	_on_dismount()


## Get in the van (hidden on board until it drops them off).
func board(v: Node3D) -> void:
	boarding = null
	riding = v
	path.clear()
	stepping_to = Vector2i(-1, -1)
	visible = false


## Player sent this unit back to the station (R). False if it can't go now.
func order_return() -> bool:
	return false


## Player moved this crew onto a parked van: walk over and get in.
func order_board(_v: Node3D) -> bool:
	return false


## On board a van the player is driving to `dest`: head there once dropped off.
func ride_to(_dest: Vector2i, _victim: Node3D = null) -> void:
	pass


## Walk or drive back to the station: vehicles round to the tile they back in from
## (home_route, then _start_back_in), walkers straight into it. game.on_unit_returned
## parks it there (or takes it off the map if it has no bay).
func _go_to_station() -> bool:
	if bay >= 0 and drives():
		path = home_route()
		if path.is_empty() and not at_back_in_spot():
			game.callout(tr("radio.no_safe_route") % display_name(), "let_go", self)
			goal = Vector2i(-1, -1)
			return false
		goal = path[path.size() - 1] if not path.is_empty() else cell
	else:
		var goals := {}
		if bay >= 0:
			goals[game.grid.station_bays[bay]] = true
		else:
			for b in game.grid.station_bays:
				if not game.grid.closed_set.has(b):
					goals[b] = true
		if not _path_to(goals):
			return false
	returning = true
	at_home = false
	if path.is_empty():
		_check_home()
	return true


## A vehicle's way home to its bay (tiles after the current one; empty if there is none,
## or if it is already there). Like a real crew: along the near lane to the road in front
## of the bay's yard, then across into the opposite lane (grid.bay_turn), so it stands nose
## away from the station with its tail to the door and backs straight in, never swinging
## its tail round on the yard. The last stretch is a straight run along the near lane, built here
## (the pathfinder knows no lanes): down it, or for a vehicle that comes from the other side against
## it, after pulling over from the opposite lane just before the run. The shorter way counts, so
## nobody drives round the block only to come from the right side. Where there is no opposite lane,
## or no such way, it drives up to the apron and swings round there.
func home_route() -> Array[Vector2i]:
	var g = game.grid
	if at_back_in_spot():
		return [] as Array[Vector2i]
	var turn: Vector2i = home_turn()
	if turn.x >= 0:
		var p := _route_via_turn(turn)
		if not p.is_empty():
			return p
	var q := _route({home_apron(): true})
	if not q.is_empty():
		q.remove_at(0)
	return q


## On its way back to a bay of its own.
func homing() -> bool:
	return returning and bay >= 0


## A tile the route being planned may use (see route_round).
func _open_way(c: Vector2i) -> bool:
	return not _keep_off.has(c) and passable(c)


## A new way to where it is heading (home to its bay, else the end of its route) that stays off the
## tiles in `off`: the tiles after the current one, empty if there is none.
func route_round(off: Dictionary) -> Array[Vector2i]:
	var p: Array[Vector2i] = []
	_keep_off = off
	if homing():
		p = home_route()
	elif not path.is_empty():
		p = _route({path.back(): true})
		p = p.slice(1)
	_keep_off = {}
	return p


## Tiles straight along the near lane before the mouth of the yard, and the least when a street joins there.
const HOME_RUN := 3
const HOME_RUN_SHORT := 2


## home_route across the road: [] where that is not possible from here.
func _route_via_turn(turn: Vector2i) -> Array[Vector2i]:
	var ld: Vector2i = game.grid.lane_dir(home_mouth())
	if ld == Vector2i.ZERO or Vector2(turn - home_mouth()).dot(Vector2(ld)) != 0.0 or _keep_off.has(turn):
		return [] as Array[Vector2i]
	var best := _route_by_run(turn, ld, HOME_RUN)
	var line := absi(turn.x - cell.x) + absi(turn.y - cell.y)
	if best.is_empty() or best.size() > line + HOME_RUN * 2:  # much longer than need be
		var short := _route_by_run(turn, ld, HOME_RUN_SHORT)
		if not short.is_empty() and (best.is_empty() or short.size() < best.size()):
			return short
	return best


## _route_via_turn with the last `length` tiles straight along the near lane (which runs in direction `ld`):
## down the lane or up it, whichever start of the two is the shorter drive. For the short run the length
## counts and the lane hardly does (fire_grid.road_path, `passing`).
func _route_by_run(turn: Vector2i, ld: Vector2i, length: int) -> Array[Vector2i]:
	var g = game.grid
	var mouth: Vector2i = home_mouth()
	var out: Array[Vector2i] = []
	var runs := {}  # first tile of a run -> its tiles, the mouth last
	var strip := {}  # the opposite lane beside the run down the lane and the yard's mouth
	var no := {}  # not to be driven along: the opposite lane, and the runs apart from their first tiles
	for way: Vector2i in [ld, -ld]:
		var run: Array[Vector2i] = []
		for i in range(length, -1, -1):
			var t: Vector2i = mouth - way * i
			if g.in_bounds(t) and g.is_street(t):
				run.append(t)
			else:
				run.clear()  # a shorter run (the road ends early)
		if run.is_empty() or run.any(func(t: Vector2i) -> bool:
				return (_keep_off.has(t) and t != cell) or (way != ld and g.one_way.has(t))):
			continue
		# Already on the run, or coming up beside it in the opposite lane: straight on.
		var at := run.find(cell)
		var beside := run.find(cell + mouth - turn) if way != ld else -1
		if at >= 0 or beside >= 0:
			out.assign(run.slice(at + 1 if at >= 0 else beside))
			out.append(turn)
			return out
		runs[run[0]] = run
		for t in run.slice(1):
			no[t] = true
		# Down the lane the strip reaches further, so that a vehicle turning round there has the whole run
		# ahead of it. Coming out of a street that joins there it may cross at the start of the run.
		for i in range(-1, length + (3 if way == ld else 1)):
			var t: Vector2i = turn - way * i
			if i < length or not g.is_junction(t):
				no[t] = true
				if way == ld:
					strip[t] = true
	if runs.is_empty():
		return out
	# In the opposite lane past the mouth (heading the way that lane goes): on out of that strip first.
	var from := cell
	while strip.has(from):
		from -= ld
		if not g.in_bounds(from) or not g.is_street(from) or _keep_off.has(from):
			out.clear()
			return out
		out.append(from)
	var ok := func(c: Vector2i) -> bool: return not no.has(c) and _open_way(c)
	var p: Array[Vector2i] = g.road_path(from, runs, ok, not may_go_wrong_way(), false,
		length < HOME_RUN or not _keep_off.is_empty())
	if p.is_empty():
		out.clear()
		return out
	out.append_array(p.slice(1))
	out.append_array(runs[p.back()].slice(1))
	out.append(turn)
	return out


## On a tile a vehicle backs into its bay from: across the road from it (see home_route)
## or on its apron.
func at_back_in_spot() -> bool:
	return has_bay() and (cell == home_turn() or cell == home_apron())


## The bay this vehicle backs into, and the road tiles round it (the ambulance overrides
## these for its hospital bay): the road in front of the bay's yard, the tile across the road
## from it, and the tile in front of the bay's door.
func has_bay() -> bool:
	return bay >= 0


func home_mouth() -> Vector2i:
	return game.grid.bay_mouth(bay)


func home_turn() -> Vector2i:
	return game.grid.bay_turn(bay)


func home_apron() -> Vector2i:
	return game.grid.bay_apron(bay)


## Reached the end of a path while returning: at the back-in spot (back in now) or home?
func _check_home() -> bool:
	if not returning:
		return false
	if has_bay() and drives() and at_back_in_spot():
		_start_back_in()
		return true
	if game.grid.station_set.has(cell):
		game.on_unit_returned(self)
		return true
	return false


## In line with the bay, facing out (+X) already when it came round through the
## opposite lane; else (on the apron) swing round first. Then reverse straight in.
func _start_back_in() -> void:
	backing = 1
	var out := Vector3(game.grid.STATION_DOOR.x, 0, game.grid.STATION_DOOR.y)
	_turn_left = 0.0 if (-global_transform.basis.z).dot(out) > 0.99 else D.BACK_IN_TURN_TIME
	path.clear()


## Leaving the bay for a job, or taking one while still backing in: it faces out already and
## drives straight off from where it is.
func _leave_home() -> void:
	at_home = false
	backing = 0
	returning = false


## Face out (swinging round if needed), wait for the door, then reverse into the bay.
func _back_in(delta: float) -> void:
	if game.station:
		game.station.want_door(bay)  # up until the tail is through, while still on the road too
	if backing == 1:
		_turn_left -= delta
		var want := basis.looking_at(Vector3(1, 0, 0), Vector3.UP)
		basis = basis.slerp(want, clampf(delta / maxf(_turn_left + delta, 0.001), 0.0, 1.0)).orthonormalized()
		if _turn_left <= 0.0 and (game.station == null or game.station.door_open(bay)):
			basis = want
			backing = 2
			path = _back_in_path()
		return
	if path.is_empty() or _move_along(delta):
		backing = 0
		_pull = -D.BAY_PULL_FORWARD  # parked: the body is exactly in its parking position
		returning = true
		game.on_unit_returned(self)


## Straight back from here into bay `bay`, to its deepest tile.
func _back_in_path() -> Array[Vector2i]:
	var g = game.grid
	var deep: Vector2i = g.station_bays[bay]
	var out: Array[Vector2i] = []
	var c: Vector2i = cell - g.STATION_DOOR
	while g.in_bounds(c) and c.y == deep.y and c.x >= deep.x:
		out.append(c)
		if c == deep:
			return out
		c -= g.STATION_DOOR
	out.clear()  # not in line with the bay (never expected): its bay tiles, door first
	var tiles: Array[Vector2i] = g.bay_tiles(bay)
	for k in range(tiles.size() - 1, -1, -1):
		out.append(tiles[k])
	return out


## Drivers keep to the roads (see _route); walkers take the shortest way.
func drives() -> bool:
	return false


## May this unit on foot walk into a building or onto a crash (main.outside_scene)? Only
## rescue crews do; everyone else stays outside, even when sent to such a tile.
func enters_scenes() -> bool:
	return false


func order_move(_c: Vector2i) -> bool:
	return false


## Reached the end of the path.
func _arrived() -> void:
	pass


## Where to go if the route ahead catches fire.
func _route_goals() -> Dictionary:
	return {goal: true}


## Movement speed right now, in tiles per second.
func _move_speed() -> float:
	return speed


## The point on tile c to walk or drive to: the tile's centre, on foot beside a vehicle standing there.
func _step_point(c: Vector2i) -> Vector3:
	var p: Vector3 = game.cell_to_world(c)
	return p if drives() else _beside_vehicles(p)


## Just stepped onto `cell`.
func _entered_cell() -> void:
	pass


## After each movement step (e.g. redraw a hose being laid).
func _after_step() -> void:
	pass


## Not moving this frame.
func _idle(_delta: float) -> void:
	pass


## Every rendered frame (not in tests).
func _frame() -> void:
	pass


# ---------------------------------------------------------------- people on foot round vehicles

const WALK_MARGIN := 0.25      # u kept clear of a standing vehicle's body
const WALK_ROUND_NEAR := 12.0  # u: vehicles further off are not checked
const WALK_ROUND_MAX := 12.0   # seconds of detour per tile, then straight on (boxed in between vehicles)
const WALK_SIDE_PULL := 0.5    # u toward where they are heading, to pick the side of a vehicle to stand on
var _detour_for := 0.0


## The body as seen from above, in the model's x and z, plus WALK_MARGIN: people walk round it.
func walk_box() -> Rect2:
	var s: Array = D.vehicle_size(size_id())
	return Rect2(-s[1] * 0.5, -D.VEHICLE_NOSE, s[1], s[0]).grow(WALK_MARGIN)


## Point p, moved beside this vehicle if it lies under it.
func keep_out(p: Vector3) -> Vector3:
	var q := _on_plan(p)
	return p if not walk_box().has_point(q) else _on_ground(Vector3(_to_edge(q).x, 0.0, _to_edge(q).y))


## The corners to walk by so that the way from a to b does not lead through this vehicle (one corner of
## walk_box or two neighbouring ones, whichever is shorter); empty: go straight.
func way_round(a: Vector3, b: Vector3) -> PackedVector3Array:
	var out := PackedVector3Array()
	var p := _on_plan(a)
	var q := _on_plan(b)
	if walk_box().grow(-0.02).has_point(p):
		p = _to_edge(p)
		out.append(_on_ground(Vector3(p.x, 0.0, p.y)))
	if walk_box().grow(-0.02).has_point(q):
		q = _to_edge(q)
	if not _crosses(p, q):
		return out
	var e := walk_box().end
	var o := walk_box().position
	var corners: Array[Vector2] = [o, Vector2(e.x, o.y), e, Vector2(o.x, e.y)]
	var best: Array[Vector2] = []
	var best_len := INF
	for k in 4:
		for next in [[], [corners[(k + 1) % 4]], [corners[(k + 3) % 4]]]:
			var way: Array[Vector2] = [corners[k]]
			way.append_array(next)
			var at := p
			var sum := 0.0
			for w in way + [q]:
				sum += INF if _crosses(at, w) else at.distance_to(w)
				at = w
			if sum < best_len:
				best_len = sum
				best = way
	for w in best:
		if w.distance_to(p) > 0.02:  # not the corner they stand on
			out.append(_on_ground(Vector3(w.x, 0.0, w.y)))
	return out


## World point to the vehicle's plan (x, z) and back to the ground.
func _on_plan(p: Vector3) -> Vector2:
	var q: Vector3 = model.global_transform.affine_inverse() * p
	return Vector2(q.x, q.z)


func _on_ground(p: Vector3) -> Vector3:
	var w: Vector3 = model.global_transform * p
	return Vector3(w.x, 0.0, w.z)


## The nearest point on the edge of walk_box to p inside it.
func _to_edge(p: Vector2) -> Vector2:
	var e := walk_box().end
	var o := walk_box().position
	var gaps := [p.x - o.x, e.x - p.x, p.y - o.y, e.y - p.y]
	match gaps.find(gaps.min()):
		0: return Vector2(o.x, p.y)
		1: return Vector2(e.x, p.y)
		2: return Vector2(p.x, o.y)
	return Vector2(p.x, e.y)


## Whether the straight line from a to b leads through walk_box (touching its edge does not count).
func _crosses(a: Vector2, b: Vector2) -> bool:
	var box := walk_box().grow(-0.02)
	var t0 := 0.0
	var t1 := 1.0
	for k in 2:
		var d := b[k] - a[k]
		if absf(d) < 0.00001:
			if a[k] <= box.position[k] or a[k] >= box.end[k]:
				return false
			continue
		var u := (box.position[k] - a[k]) / d
		var v := (box.end[k] - a[k]) / d
		t0 = maxf(t0, minf(u, v))
		t1 = minf(t1, maxf(u, v))
	return t0 < t1


## Ground point p lies under this vehicle (or within WALK_MARGIN of it).
func stands_over(p: Vector3) -> bool:
	return walk_box().grow(-0.02).has_point(_on_plan(p))


## The straight way from a to b leads through this vehicle.
func in_way(a: Vector3, b: Vector3) -> bool:
	return _crosses(_on_plan(a), _on_plan(b))


## The corners of walk_box on the ground.
func walk_corners() -> Array[Vector3]:
	var o := walk_box().position
	var e := walk_box().end
	var out: Array[Vector3] = []
	for c: Vector2 in [o, Vector2(e.x, o.y), e, Vector2(o.x, e.y)]:
		out.append(_on_ground(Vector3(c.x, 0.0, c.y)))
	return out


## The vehicles standing out on the map near this unit, nearest first (not those in a bay).
func _standing_vehicles() -> Array:
	var out: Array = []
	for v in game.units + game.transports + game.ambulances:
		if is_instance_valid(v) and not v.is_queued_for_deletion() and v.alive and v.drives() and v.model != null \
				and not v.at_home and v.backing == 0 and v.path.is_empty() \
				and position.distance_to(v.position) < WALK_ROUND_NEAR:
			out.append(v)
	out.sort_custom(func(a, b): return position.distance_squared_to(a.position) < position.distance_squared_to(b.position))
	return out


## Point p on foot: beside any vehicle standing on it, on the side they walk on to next, or (at the end
## of the way) the side they come from.
func _beside_vehicles(p: Vector3) -> Vector3:
	var toward: Vector3 = game.cell_to_world(path[1]) if path.size() > 1 else position
	for v in _standing_vehicles():
		if v.keep_out(p) != p:
			p = v.keep_out(p.move_toward(toward, WALK_SIDE_PULL))
	return p


## On foot: walk round the vehicles standing between here and `to`. True while on such a detour.
func _walk_round_vehicles(to: Vector3, delta: float) -> bool:
	if _detour_for > WALK_ROUND_MAX:
		return false
	var next := _detour_point(to)
	if next == Vector3.INF:
		return false
	_detour_for += delta
	_walk_to(next, delta)
	return true


## Where to head now to get to `to` past every vehicle standing near: the first corner of the shortest way
## round them, or the way out from under one; Vector3.INF: straight on (nothing in the way, or no way round).
func _detour_point(to: Vector3) -> Vector3:
	var from := Vector3(position.x, 0.0, position.z)
	var around: Array = []
	for v in _standing_vehicles():
		if v.stands_over(from):
			var out: Vector3 = v.keep_out(from)
			if not _standing_vehicles().any(func(o): return o != v and o.stands_over(out)):
				return out
		elif not v.stands_over(to):  # (one parked over the start or the end can't be walked round)
			around.append(v)
	var free := func(a: Vector3, b: Vector3) -> bool:
		return not around.any(func(v): return v.in_way(a, b))
	if free.call(from, to):
		return Vector3.INF
	var pts: Array[Vector3] = [from, to]
	for v in around:
		for c: Vector3 in v.walk_corners():
			if not around.any(func(o): return o.stands_over(c)):
				pts.append(c)
	# Dijkstra over the corners, from the end back to the start.
	var dist: Array[float] = []
	var next: Array[int] = []
	var left: Array[int] = []
	for i in pts.size():
		dist.append(INF)
		next.append(-1)
		left.append(i)
	dist[1] = 0.0
	while not left.is_empty():
		var i: int = left[0]
		for k in left:
			if dist[k] < dist[i]:
				i = k
		if i == 0 or dist[i] == INF:
			break
		left.erase(i)
		for k in left:
			var d := dist[i] + pts[i].distance_to(pts[k])
			if d < dist[k] and pts[i].distance_to(pts[k]) > 0.02 and free.call(pts[k], pts[i]):
				dist[k] = d
				next[k] = i
	return pts[next[0]] if next[0] >= 0 else Vector3.INF


func _walk_to(p: Vector3, delta: float) -> void:
	_face(p)
	position = position.move_toward(p, _move_speed() * game.tile_size * delta)


# ---------------------------------------------------------------- shared

func set_selected(v: bool) -> void:
	selected = v
	ring.visible = v


func _face(p: Vector3) -> void:
	var dir := p - position
	dir.y = 0
	if dir.length() > 0.01:
		look_at(position + dir, Vector3.UP)


## Engines keep to the roads (grass only when the detour is long); crews walk the shortest way,
## round parked vehicles (only the path's goal, their own, can be walked into), or straight
## past them when boxed in.
func _route(goals: Dictionary) -> Array[Vector2i]:
	if drives():
		var passing := not _keep_off.is_empty()
		var way: Array[Vector2i] = game.grid.road_path(cell, goals, _open_way if passing else passable, not may_go_wrong_way(), false, passing)
		if passing or way.is_empty() \
				or way.size() - 1 <= absi(way.back().x - cell.x) + absi(way.back().y - cell.y) + D.LANE_DETOUR:
			return way
		# Longer than the straight line: see if that is only for the sake of the lanes.
		var short: Array[Vector2i] = game.grid.road_path(cell, goals, passable, not may_go_wrong_way(), false, true)
		return short if not short.is_empty() and short.size() + D.LANE_DETOUR <= way.size() else way
	if not enters_scenes():
		goals = goals.duplicate()
		for c: Vector2i in goals.keys():
			if not game.outside_scene(c):
				goals.erase(c)
	var p: Array[Vector2i] = game.grid.bfs_path(cell, goals, passable)
	if p.is_empty():
		_walk_round = false
		p = game.grid.bfs_path(cell, goals, passable)
		_walk_round = true
	return p


## People on foot: another vehicle stands still on tile c (see main.vehicle_parked_at).
func _vehicle_in_way(c: Vector2i) -> bool:
	return _walk_round and game.vehicle_parked_at(c, riding)


func _path_to(goals: Dictionary, quiet := false) -> bool:
	path = _route(goals)
	if path.is_empty():
		if not quiet:
			game.callout(tr("radio.no_safe_route") % display_name(), "let_go", self)
		goal = Vector2i(-1, -1)
		return false
	goal = path[path.size() - 1]
	path.remove_at(0)
	return true


## Lost if the fire on its tile gets too hot. Subclasses call this first (super()).
func on_sim_tick() -> void:
	if alive and riding == null and game.grid.heat(cell) > D.CREW_DEATH_HEAT:
		game.on_unit_lost(self)


## On foot, standing where the crew should not stay (fire on the tile, another crew on it, or a tow truck
## coming there, main.tow_room): walk to
## the nearest free tile outdoors, away from the fire if that is what they leave. False if there is none.
func _step_clear() -> bool:
	var g = game.grid
	var hot: bool = g.is_burning(cell)
	_flee = hot
	var seen := {cell: true}
	var q: Array[Vector2i] = [cell]
	var head := 0
	var found := false
	while head < q.size() and not found:
		var c := q[head]
		head += 1
		for d in g.DIRS:
			var n: Vector2i = c + d
			if not g.in_bounds(n) or seen.has(n) or g.lake_set.has(n) or not passable(n) \
					or maxi(absi(n.x - cell.x), absi(n.y - cell.y)) > D.CREW_JOB_NEAR:
				continue
			seen[n] = true
			q.append(n)
			if game.outside_scene(n) and not g.is_burning(n) and not g.lot_set.has(n) and not g.water_at.has(n) \
					and not (hot and game.fire_close(n)) and not game.vehicle_on(n) and not game.crew_on(n, self) \
					and not game.tow_room(n) \
					and _path_to({n: true}, true):
				found = true
				break
	_flee = false
	return found


## Re-plan if the route ahead caught fire.
func _check_route_ahead() -> void:
	for c in path:
		if c != goal and (not passable(c) or game.grid.closed_to(c, not drives())):
			path = _route(_route_goals())
			if not path.is_empty():
				path.remove_at(0)
			break


func _process(delta: float) -> void:
	if not game.manual_step:
		advance(delta)
		_frame()
		_animate_walk(delta)
	refresh_status()
	sync_world_icon()


## Walkers play their walk cycle in step with how fast they move, idle otherwise.
func _animate_walk(delta: float) -> void:
	if model == null or drives() or delta <= 0.0:
		return
	var moved := Vector2(position.x - _last_pos.x, position.z - _last_pos.z).length()
	_last_pos = position
	if moved > 0.0005 and moved < game.tile_size:
		_still_for = 0.0
		UnitKit.play(model, "walk", moved / delta / UnitKit.WALK_CYCLE_M)
	else:
		_still_for += delta
		if _still_for > 0.1:  # don't flicker to idle on a single waiting frame
			UnitKit.play(model, "idle")


## One simulation step. Called per frame, or directly by the test runner.
func advance(delta: float) -> void:
	if not alive or not game.is_playing() or riding != null:
		return
	if backing > 0:
		_back_in(delta)
	elif path.is_empty():
		if parks_along_road() and not at_home:
			_line_up_with_road()
		_idle(delta)
	elif not _give_way(delta):
		if _move_along(delta):
			_arrived()
		_after_step()
	# The body follows once the node has moved (and maybe turned) this frame.
	if drives() and model != null and is_instance_valid(model):
		_steer_model(delta)
		_hold_parked_body()
		_pass_kerb_cars(delta)
		_bay_pull(delta)
		_place_body(pass_side, _pull)
		motion.follow(model, delta, not path.is_empty())


## Point the body the way a real vehicle would. Driving forwards, the front axle follows
## the node, rounding its corners (_front_target), and the rear axle runs along the way the
## front axle came (`_track`), so in a turn the body pivots near its rear axle: the tail
## follows the path round the corner instead of swinging out across the next lane. Reversing, turned on the spot or parked, the
## body eases round to the node's heading at no more than D.VEHICLE_TURN_RATE; turning on the
## spot it spins about its own middle, not about the node near its nose (_spin_target).
## Stopped in traffic part way round a corner, it stays as it is until it drives on.
func _steer_model(delta: float) -> void:
	var want := rotation.y
	if is_nan(model_yaw):
		model_yaw = want
	var node := Vector2(position.x, position.z)
	var axle := D.rear_axle(size_id())
	# The front axle rounds the node's corners; eased so a change of route never jumps it.
	var moved_node := node - _track[0] + _front_off if not _track.is_empty() else Vector2.ZERO
	var ease := moved_node.length() * 1.5 + delta * 1.0
	_front_off = _front_off.move_toward(_front_target(node) if axle > 0.0 else Vector2.ZERO, ease)
	var p := node + _front_off
	var moved := p - _track[0] if not _track.is_empty() else Vector2.ZERO
	var step := moved.length()
	# Forwards: along the node's heading, or still along the way it came (the node has
	# just turned for the next tile).
	var ahead := moved.dot(Vector2(-sin(want), -cos(want))) > step * 0.5
	var on := _steering and moved.dot(Vector2(-sin(_drive_yaw), -cos(_drive_yaw))) > step * 0.5
	var round_now := absf(wrapf(want - model_yaw, -PI, PI)) < D.STEER_MAX_LAG
	var spin := false
	if axle > 0.0 and step > 0.0005 and step < game.tile_size and (ahead or on) and round_now:
		if ahead:
			_drive_yaw = want
		_steering = true
		_add_track(p, axle)
		var dir := p - _track_point(axle)
		if dir.length() > 0.01:
			# The yaw the track gives can jump (a stale bend in it leaves the rear axle's reach,
			# or the body takes up steering after swinging round): follow it at a bounded rate.
			var diff := wrapf(atan2(-dir.x, -dir.y) - model_yaw, -PI, PI)
			var max_turn: float = D.STEER_FOLLOW_RATE * delta
			model_yaw = wrapf(model_yaw + clampf(diff, -max_turn, max_turn), -PI, PI)
	elif step > 0.0005 or _track.is_empty() or path.is_empty() or not _steering \
			or absf(wrapf(want - _drive_yaw, -PI, PI)) > 0.001:
		_steering = false
		var diff := wrapf(want - model_yaw, -PI, PI)
		spin = step <= 0.0005 and backing == 0
		if spin and (is_nan(_spin_want) or absf(wrapf(want - _spin_want, -PI, PI)) > 0.001):
			_spin_start(node, want)
		model_yaw = wrapf(model_yaw + clampf(diff, -D.VEHICLE_TURN_RATE * delta, D.VEHICLE_TURN_RATE * delta), -PI, PI)
		if diff != 0.0 or step > 0.0005 or _track.is_empty():
			_reset_track(p, axle)
	if spin:
		_spin_off = _spin_offset(node, want)
	else:
		_spin_want = NAN
		_spin_off = _spin_off.move_toward(Vector2.ZERO, D.SPIN_SHIFT_SPEED * delta)
	model.rotation.y = wrapf(model_yaw - want, -PI, PI)


## A turn on the spot begins: remember where the body's middle and heading are.
func _spin_start(node: Vector2, want: float) -> void:
	_spin_want = want
	_spin_yaw = model_yaw
	_spin_from = node + _spin_off + _behind(model_yaw) * _middle()


## Where the body sits, from the node, while it turns on the spot. The node (near the
## nose) stays on its tile and turns at once, so the body would swing its whole length
## round it. Instead the body spins about its own middle, which slides from where it was to
## where it will end up (in line behind the node) in step with the turn; the tail then
## sweeps a circle of about half the body's length.
func _spin_offset(node: Vector2, want: float) -> Vector2:
	var total := wrapf(want - _spin_yaw, -PI, PI)
	var done := clampf(wrapf(model_yaw - _spin_yaw, -PI, PI) / total, 0.0, 1.0) if absf(total) > 0.001 else 1.0
	var middle := _spin_from.lerp(node + _behind(want) * _middle(), done)
	return middle - node - _behind(model_yaw) * _middle()


## Unit vector on the ground plane from a vehicle heading `yaw` to the tail.
static func _behind(yaw: float) -> Vector2:
	return Vector2(sin(yaw), cos(yaw))


## How far behind the node the body's middle is.
func _middle() -> float:
	return maxf(body_length() * 0.5 - D.VEHICLE_NOSE, 0.0)


## Where the front axle should be, from the node at `node`. The node runs tile centre to
## tile centre and turns sharply on a corner's centre; the front axle instead follows a
## curve (a quadratic Bezier with the corner as its control point) from D.TURN_ROUND
## tiles before the corner to as far after it, so it always moves roughly the way the
## body points and never slides sideways. Driving forwards on a turn only (not reversing,
## not a U-turn); otherwise it is on the node.
func _front_target(node: Vector2) -> Vector2:
	if backing > 0 or not drives() or not _on_grid_path():
		return Vector2.ZERO
	# Coming up to a corner: the tile ahead is a corner if the way turns there.
	if path.size() >= 2 and _turns_at(0):
		var k := _centre(path[0])
		var e := node.distance_to(k)
		var d_in := Vector2(path[0] - cell).normalized()
		var d_out := Vector2(path[1] - path[0]).normalized()
		var r := _corner_round(k, _turn_at, _centre(path[1]) if _turns_at(1) else Vector2(NAN, NAN), d_in, d_out)
		if e < r and e > 0.001:
			return _round_corner(k, (k - node) / e, d_out, r, (r - e) / (2.0 * r)) - node
	# Just past a corner: the node turned on _turn_at.
	if not is_nan(_turn_at.x) and not path.is_empty():
		var e := node.distance_to(_turn_at)
		var d_out := (_centre(path[0]) - _turn_at).normalized()
		if e < _turn_r and absf(_turn_in.dot(d_out)) < 0.5:
			return _round_corner(_turn_at, _turn_in, d_out, _turn_r, (_turn_r + e) / (2.0 * _turn_r)) - node
	return Vector2.ZERO


## Moving tile to tile along `path` (not on a scripted move off the grid).
func _on_grid_path() -> bool:
	return true


## The way turns (90 degrees, not back) on path[i]: coming from the tile before it.
func _turns_at(i: int) -> bool:
	if i + 1 >= path.size():
		return false
	var from: Vector2i = cell if i == 0 else path[i - 1]
	return Vector2(path[i] - from).dot(Vector2(path[i + 1] - path[i])) == 0.0


## Centre of tile c on the ground plane.
func _centre(c: Vector2i) -> Vector2:
	var p: Vector3 = _step_point(c)
	return Vector2(p.x, p.z)


## How far before and after corner k the front axle curves: D.TURN_ROUND, but no more than
## half way to the corner before (`prev`) or after (`next`), so two curves never overlap.
## The curve cuts the corner on its inside: where that is road too (turning inside a
## junction, e.g. left), only D.TURN_ROUND_JUNCTION, so it stays clear of a vehicle turning
## the other way round the same junction.
func _corner_round(k: Vector2, prev: Vector2, next: Vector2, d_in: Vector2, d_out: Vector2) -> float:
	var r: float = D.TURN_ROUND * game.tile_size
	var inside: Vector2i = game.world_to_cell(Vector3(k.x, 0.0, k.y) + Vector3(d_out.x - d_in.x, 0.0, d_out.y - d_in.y) * game.tile_size)
	if game.grid.in_bounds(inside) and game.grid.is_street(inside):
		r = D.TURN_ROUND_JUNCTION * game.tile_size
	if not is_nan(prev.x):
		r = minf(r, k.distance_to(prev) * 0.5)
	if not is_nan(next.x):
		r = minf(r, k.distance_to(next) * 0.5)
	return r


## The point t (0..1) along the curve round corner k, from k - d_in r to k + d_out r.
static func _round_corner(k: Vector2, d_in: Vector2, d_out: Vector2, r: float, t: float) -> Vector2:
	var a := k - d_in * r
	var b := k + d_out * r
	var u := 1.0 - t
	return a * u * u + k * 2.0 * u * t + b * t * t


## The node drove on to p: extend the track (one point per straight run) and drop the
## part of it the rear axle (`axle` behind p) has left.
func _add_track(p: Vector2, axle: float) -> void:
	if _track.size() >= 2 and (_track[0] - _track[1]).normalized().dot((p - _track[0]).normalized()) > 0.9999:
		_track[0] = p
	else:
		_track.insert(0, p)
	for i in range(1, _track.size()):
		if _track[i].distance_to(p) >= axle:
			_track.resize(i + 1)
			return


## Where the rear axle is: the first point back along the track `dist` from its head
## (the body is a straight line from there to the node). Past the track's end it carries
## on straight in the last direction.
func _track_point(dist: float) -> Vector2:
	var p := _track[0]
	var a := p
	var d := Vector2(sin(model_yaw), cos(model_yaw))
	for i in range(1, _track.size()):
		if _track[i] == a:
			continue
		d = (_track[i] - a).normalized()
		if _track[i].distance_to(p) >= dist:
			break
		a = _track[i]
	# On the ray a + t d (a no further than dist from p): |a + t d - p| = dist.
	var b := d.dot(a - p)
	var c := (a - p).length_squared() - dist * dist
	return a + d * (-b + sqrt(maxf(b * b - c, 0.0)))


## The track as if the vehicle had driven straight in along the body's heading.
func _reset_track(p: Vector2, axle: float) -> void:
	_track = PackedVector2Array([p, p + Vector2(sin(model_yaw), cos(model_yaw)) * maxf(axle, 0.01)])


## In its bay the vehicle sits on the back tile's centre, which would put its tail
## through the back wall: ease the body forward (towards the door) while it is on a bay
## tile, back into line once it is out on the apron.
func _bay_pull(delta: float) -> void:
	if backing == 2 and bay >= 0:
		# Reversing in: the body takes up its parked offset in step with the node's way
		# from the door to the parking tile, so it stops exactly in its parking position
		# instead of backing too deep and creeping forward afterwards.
		var g = game.grid
		var door: Vector2 = Vector2(g.STATION_DOOR)
		var tiles: Array[Vector2i] = g.bay_tiles(bay)
		var park: Vector3 = game.cell_to_world(tiles[0])
		var edge: Vector3 = game.cell_to_world(tiles[tiles.size() - 1]) + Vector3(door.x, 0.0, door.y) * game.tile_size * 0.5
		var span: float = (edge - park).dot(Vector3(door.x, 0.0, door.y))
		# (it counts as arrived 0.05 u short of the tile centre: the offset is complete by then)
		var done: float = (position - park).dot(Vector3(door.x, 0.0, door.y)) - 0.05
		_pull = -D.BAY_PULL_FORWARD * (1.0 - clampf(done / maxf(span - 0.05, 0.01), 0.0, 1.0))
		return
	var in_garage: bool = (bay >= 0 and game.grid.station_set.has(cell)) or game.grid.hospital_set.has(cell)
	var want := -D.BAY_PULL_FORWARD if in_garage else 0.0
	_pull = move_toward(_pull, want, delta * 1.2)


## Shift the body `side` sideways and `along` backwards, in its own frame (it may still
## be turning to the node's heading).
func _place_body(side: float, along: float) -> void:
	var front := Basis(Vector3.UP, -rotation.y) * Vector3(_front_off.x + _spin_off.x, 0.0, _front_off.y + _spin_off.y)
	model.position = front + Basis(Vector3.UP, model.rotation.y) * Vector3(side, 0.0, along)


## Snap the body to the node's heading (placed, not driven there).
func snap_model() -> void:
	model_yaw = rotation.y
	_drive_yaw = rotation.y
	_steering = false
	_front_off = Vector2.ZERO
	_spin_off = Vector2.ZERO
	_spin_want = NAN
	_turn_at = Vector2(NAN, NAN)
	_reset_track(Vector2(position.x, position.z), D.rear_axle(size_id()))
	if model:
		model.rotation.y = 0.0


## Fire service vehicles park along the road, pulled over to its kerb, never across it
## (user, 2026-12-14): their guns and ladders turn toward the fire instead.
func parks_along_road() -> bool:
	return false


## How far (u) a vehicle parked on a road eases its body sideways toward the kerb.
func park_shift() -> float:
	return D.FIRE_PARK_SHIFT


## Parked on a road tile between junctions: turn the node to run along the road (whichever
## way along it is nearer its heading); the body eases round after it (_steer_model).
func _line_up_with_road() -> void:
	var g = game.grid
	if backing > 0 or not g.in_bounds(cell) or g.mat[g.idx(cell)] != D.Mat.ROAD or g.is_junction(cell):
		return
	var ax: Vector2i = g.lane_dir(cell)
	if ax == Vector2i.ZERO:
		return
	var along := Vector3(ax.x, 0.0, ax.y)
	var fwd := -global_transform.basis.z
	if fwd.dot(along) < 0.0:
		along = -along
	if fwd.dot(along) < 0.999:
		look_at(position + along, Vector3.UP)


var _held_dir := Vector2i.ZERO  # the way it faced when _hold_parked_body last set the trail
var _on_crossing := false  # parked with some of the body on a junction


## The tile direction it faces (the nearest of the four).
func heading() -> Vector2i:
	var ahead := -global_transform.basis.z
	return Vector2i(int(signf(ahead.x)), 0) if absf(ahead.x) > absf(ahead.z) else Vector2i(0, int(signf(ahead.z)))


## Parked along the road: it holds the tiles its body stands on once it has lined up with the road,
## straight behind it. The trail it drove in with may still run round the corner it came by.
func _hold_parked_body() -> void:
	if not path.is_empty() or backing > 0 or at_home or not parks_along_road():
		_held_dir = Vector2i.ZERO
		return
	var g = game.grid
	var fwd := heading()
	if fwd == _held_dir or g.lot_set.has(cell):
		return
	_held_dir = fwd
	trail.clear()
	for k in D.trail_tiles(body_length()):
		var c: Vector2i = cell - fwd * (k + 1)
		if not g.in_bounds(c) or g.lot_set.has(c):
			break
		trail.append(c)  # (also off the road, where that ends or bends before the body does)
	_on_crossing = body_tiles().any(func(t: Vector2i) -> bool: return g.is_junction(t))


## Which way the kerb lies from a vehicle parked on its road tile, along its body's +X: 1 or
## -1 toward the side where the road ends (verge, yard or map edge); on a road with no other
## lane beside it, its right (+X), or when `parked` the kerb away from an incident nearby
## (_far_kerb); 0 off the road, on a junction or between two lanes.
func _kerb_sign(parked := false) -> float:
	var g = game.grid
	if not g.in_bounds(cell) or g.mat[g.idx(cell)] != D.Mat.ROAD or g.is_junction(cell):
		return 0.0
	var ax: Vector2i = g.lane_dir(cell)
	if ax == Vector2i.ZERO:
		return 0.0
	var across := Vector2i(-ax.y, ax.x)
	var road_a: bool = g.in_bounds(cell + across) and g.mat[g.idx(cell + across)] == D.Mat.ROAD
	var road_b: bool = g.in_bounds(cell - across) and g.mat[g.idx(cell - across)] == D.Mat.ROAD
	if road_a and road_b:
		return 0.0
	var kerb := across if not road_a else -across
	if not road_a and not road_b:
		kerb = _far_kerb(across) if parked else Vector2i.ZERO
		if kerb == Vector2i.ZERO:
			return 1.0
	return signf(Vector3(kerb.x, 0.0, kerb.y).dot(global_transform.basis.x))


var _far_kerb_cell := Vector2i(-1, -1)
var _far_kerb_dir := Vector2i.ZERO


## The kerb of this one-lane road tile (across or -across) on the side away from the incidents
## within D.PARK_AWAY_RADIUS tiles, so the vehicle parks on the far side of the road from a
## burning building, crash or fallen tree; ZERO if none is nearer one side. Picked once per
## stop (a spreading fire does not swing the parked vehicle across the road).
func _far_kerb(across: Vector2i) -> Vector2i:
	if _far_kerb_cell != cell:
		_far_kerb_cell = cell
		var off: Vector2 = game.incident_offset(cell, D.PARK_AWAY_RADIUS)
		var side := off.dot(Vector2(across))
		_far_kerb_dir = Vector2i.ZERO if absf(side) < 0.01 else (-across if side > 0.0 else across)
	return _far_kerb_dir


## A car parked or pulled over at the kerb on this tile or the next: ease the body
## sideways, away from it, far enough to keep D.PASS_CLEARANCE; back into line after.
func _pass_kerb_cars(delta: float) -> void:
	var want := 0.0
	var traffic = game.traffic
	if not path.is_empty():
		_far_kerb_cell = Vector2i(-1, -1)  # a new stop picks its kerb afresh
	if path.is_empty() and parks_along_road() and not at_home and backing == 0:
		want = _kerb_sign(true) * park_shift()  # parked: pulled over to the kerb (the far one from an incident)
	elif yielding:
		var s := _kerb_sign()
		want = (s if s != 0.0 else 1.0) * D.CAR_KERB_SHIFT  # pulled over for beacons, like a city car
	elif traffic != null and (not path.is_empty() or pass_side != 0.0):
		var car: Node3D = _kerb_vehicle_near(cell)
		if car == null and not path.is_empty():
			car = _kerb_vehicle_near(path[0])
		for t in trail:  # keeps clear until its tail is past the car too
			if car == null:
				car = _kerb_vehicle_near(t)
		if car != null:
			var kerb: Vector3 = car.global_transform.basis.x  # the car's kerb side
			var side := global_transform.basis.x
			var off = car.get("_side")  # a city car's shift; a fire service vehicle's is pass_side
			if off == null or car.yielding:
				off = car.pass_side
				kerb *= signf(off)
			var away := -signf(kerb.dot(side))
			if away == 0.0:
				away = -1.0
			var need: float = UnitKit.half_width(model) + UnitKit.half_width(car.model) + D.PASS_CLEARANCE - absf(off)
			want = away * clampf(need, 0.0, D.PASS_SHIFT_MAX)
			var gap := _gap_to_standing(away)
			if absf(want) > gap - D.PASS_CLEARANCE:
				want = away * maxf((need - D.PASS_CLEARANCE + gap) * 0.5, 0.0)  # one on either side: down the middle
		elif not path.is_empty():
			want = _shift_past_standing()
	pass_side = move_toward(pass_side, want, delta * 1.5)


## How far to swing out past a fire service vehicle standing along this lane (a carrier at the kerb,
## or one it has to squeeze past), to the side it leaves free; 0 if there is none.
func _shift_past_standing() -> float:
	var near: Array[Vector2i] = body_tiles()
	near.append_array(path.slice(0, 2))
	var side := global_transform.basis.x
	for c in near:
		for n in game.standing_on(c, self):
			if absf(n.global_transform.basis.x.dot(side)) < 0.9:
				continue  # across its way: no side to pass it on
			var off: float = (n.global_position + n.global_transform.basis.x * n.pass_side - global_position).dot(side)
			var need: float = UnitKit.half_width(model) + UnitKit.half_width(n.model) + D.PASS_CLEARANCE - absf(off)
			return (-1.0 if off >= -0.05 else 1.0) * clampf(need, 0.0, D.PASS_SHIFT_MAX)
	return 0.0


## How far it can shift to its side `to` (1 right, -1 left) before it touches a fire service vehicle standing
## along the road there; INF if there is none.
func _gap_to_standing(to: float) -> float:
	var near: Array[Vector2i] = body_tiles()
	near.append_array(path.slice(0, 2))
	var side := global_transform.basis.x
	var beside := Vector2i(roundi(side.x * to), roundi(side.z * to))
	var gap := INF
	for c in near:
		for n in game.standing_on(c + beside, self):
			if absf(n.global_transform.basis.x.dot(side)) < 0.9:
				continue
			var off: float = (n.global_position + n.global_transform.basis.x * n.pass_side - global_position).dot(side) * to
			gap = minf(gap, off - UnitKit.half_width(model) - UnitKit.half_width(n.model))
	return gap


## A car parked or pulled over at the kerb on road tile c (traffic.kerb_car_near), or a fire
## service vehicle pulled over there for beacons; null if none.
func _kerb_vehicle_near(c: Vector2i) -> Node3D:
	var car: Node3D = game.traffic.kerb_car_near(c)
	if car != null:
		return car
	for n in game.units + game.transports:
		if n != self and is_instance_valid(n) and n.yielding and n.covers(c) and absf(n.pass_side) > 0.1:
			return n
	return null


## Move one frame along `path` at _move_speed(), waiting for traffic.
## True once the path is done (also when it was already empty).
func _move_along(delta: float) -> bool:
	if path.is_empty():
		return true
	var next: Vector2i = path[0]
	if not _door_ready(next):
		return false
	if stops_at_junction(next, delta):
		return false
	if not game.traffic_gate(self, next, delta):
		return false
	var target: Vector3 = _step_point(next)
	if not drives() and _walk_round_vehicles(target, delta):
		return false
	if backing == 2:
		_face(position - (target - position))  # reversing: nose stays pointing out
	else:
		_face(target)
	position = position.move_toward(target, _move_speed() * _junction_speed(next) * game.tile_size * delta)
	if position.distance_to(target) < 0.05:
		var from := cell
		cell = next
		_detour_for = 0.0
		_shift_trail(from)
		path.remove_at(0)
		if backing == 0 and not path.is_empty() and Vector2(next - from).dot(Vector2(path[0] - next)) == 0.0:
			# Turning here: the front axle rounds it (as far as it did coming up to it).
			var k := Vector2(target.x, target.z)
			_turn_r = _corner_round(k, _turn_at, _centre(path[0]) if _turns_at(0) else Vector2(NAN, NAN),
					Vector2(next - from).normalized(), Vector2(path[0] - next).normalized())
			_turn_at = k
			_turn_in = Vector2(next - from).normalized()
		else:
			_turn_at = Vector2(NAN, NAN)
		_entered_cell()
		if drives() and not path.is_empty() and not may_go_wrong_way() \
				and game.grid.against_one_way(cell, path[0]):
			_reroute_one_way()  # beacons went off on the way: round the block instead
		return path.is_empty()
	return false


func _reroute_one_way() -> void:
	var p := _route({path[path.size() - 1]: true})
	if p.size() > 1:
		p.remove_at(0)
		path = p


## May drive the wrong way down a one-way street: a fire service vehicle with its
## beacons on.
func may_go_wrong_way() -> bool:
	var lb = get("light_bar")
	return lb != null and lb.active


## A vehicle about to drive into a junction waits at a red light, a stop line or a
## give-way with no gap (signals.gd), unless its beacons are on.
func stops_at_junction(next: Vector2i, delta := 0.0) -> bool:
	if not drives() or next == stepping_to or game.traffic_lights == null:
		return false
	var lb = get("light_bar")
	if lb != null and lb.active:
		return false
	return game.traffic_lights.must_wait(self, cell, next, delta)


## Speed factor at junctions: slow through a quiet corner (beacons on: no).
func _junction_speed(next: Vector2i) -> float:
	if not drives() or game.traffic_lights == null:
		return 1.0
	var lb = get("light_bar")
	if lb != null and lb.active:
		return 1.0
	return game.traffic_lights.speed_mult(cell, next)


## Going through a station door (in or out): it has to be rolled up first.
func _door_ready(next: Vector2i) -> bool:
	var st = game.station
	if st == null:
		return true
	var k: int = -1
	if game.grid.station_set.has(next):
		k = st.bay_at(next)
	elif game.grid.station_set.has(cell):
		k = st.bay_at(cell)
	if k < 0:
		return true
	st.want_door(k)
	# Driving out while the crew is drilling on the yard: the door goes up now, but
	# nobody leaves before the team has walked back in.
	var py = game.practice_yard
	if py and game.grid.station_set.has(cell) and next - cell == game.grid.STATION_DOOR and py.crew_out(k):
		py.recall(k)
		return false
	# Backing deeper into the bay, under an open door: carry on. Driving out waits
	# at the back of the bay until the door is all the way up.
	if game.grid.station_set.has(cell) and game.grid.station_set.has(next) and next - cell == -game.grid.STATION_DOOR:
		return true
	return st.door_open(k)


func die() -> void:
	alive = false
	queue_free()
