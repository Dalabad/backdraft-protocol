extends "res://scripts/units/mobile_unit.gd"
## Ambulance. Leaves the hospital when a rescue crew has put a victim down
## outside, drives up next to them (rear doors facing the patient), loads them
## (the victim counts as saved), then drives back into its hospital bay and parks.
## Not player-controlled: the hospital dispatches one per waiting victim.
## Ambulances keep out of the fire, so unlike other units they are never lost to it.

const BeaconsScript = preload("res://scripts/fx/beacons.gd")
const HeadlightsScript = preload("res://scripts/fx/headlights.gd")

enum St { TO_VICTIM, LOADING, RETURNING }

var home := Vector2i.ZERO  # hospital bay it came out of
var victim: Node3D = null
var st: int = St.TO_VICTIM
var timer := 0.0
var load_from := Vector3.ZERO
var light_bar: Node3D


func _init() -> void:
	kind = Kind.AMBULANCE
	speed = D.AMBULANCE_SPEED


## Leave hospital bay `bay` for victim v.
func dispatch(g: Node, bay: Vector2i, v: Node3D) -> void:
	home = bay
	victim = v
	setup(g, bay)
	_pull = -D.BAY_PULL_FORWARD  # standing in its bay, pulled forward like the station's vehicles


func _make_model() -> Node3D:
	return UnitKit.make("ambulance", game.make_mat(Color(0.95, 0.95, 0.95)))


func size_id() -> String:
	return "ambulance"


func _setup_extra() -> void:
	light_bar = BeaconsScript.new()
	light_bar.setup(model, "ambulance")  # on the model: turns with it
	# Headlights, on as it gets dark.
	var hl := HeadlightsScript.new()
	model.add_child(hl)  # turns with the body
	hl.setup(model as MeshInstance3D, game.daylight, size_id())
	label.font_size = 40
	label.position.y = 2.0
	label.text = "label.ambulance"  # Label3D translates it, also when the language changes
	_plan()


func _frame() -> void:
	light_bar.flash()


func display_name() -> String:
	return [tr("unit.ambulance.responding"), tr("unit.ambulance.loading"), tr("unit.ambulance.to_hospital")][st]


func drives() -> bool:
	return true


## Never through a crash: wreck tiles are blocked (grid.blocked_set) until towed away.
func passable(c: Vector2i) -> bool:
	var i: int = game.grid.idx(c)
	return game.grid.mat[i] != D.Mat.BUILDING and game.grid.intensity[i] < D.ENGINE_MAX_HEAT \
		and not game.grid.blocked_set.has(c)


func _victim_ok() -> bool:
	return victim != null and is_instance_valid(victim) and not victim.is_queued_for_deletion() and victim.is_out()


## Park next to the patient (or on their tile if nothing next to it is free). Where vehicles stand on all of
## that, on the nearest free road tile within D.AMBULANCE_REACH tiles: the carrier that brought the crew often
## stands right there, and may not leave before the patient has.
func _pickup_goals() -> Dictionary:
	var goals := {}
	var taken: Dictionary = game.claimed_tiles(self, true)
	for r in range(1, D.AMBULANCE_REACH + 1):
		for y in range(-r, r + 1):
			for x in range(absi(y) - r, r - absi(y) + 1):
				var c: Vector2i = victim.cell + Vector2i(x, y)
				if game.grid.in_bounds(c) and passable(c) and (r == 1 or game.grid.is_street(c)) \
						and not game.vehicle_claims(c, self, taken):
					goals[c] = true
		if not goals.is_empty() and not _route(goals).is_empty():
			return goals
	# Boxed in: right beside the patient after all, as soon as whoever stands there lets it in.
	goals.clear()
	if passable(victim.cell):
		goals[victim.cell] = true
	for d in game.grid.DIRS:
		var n: Vector2i = victim.cell + d
		if game.grid.in_bounds(n) and passable(n):
			goals[n] = true
	return goals


func _plan() -> void:
	var goals := {home: true}
	if st == St.TO_VICTIM:
		if not _victim_ok():
			_go_home()
			return
		goals = _pickup_goals()
	else:
		# Home: like the fire engines, round to the tile across the road from the bay and back in.
		if at_back_in_spot():
			path.clear()
			goal = cell
			_start_back_in()
			return
		var hp := home_route()
		if not hp.is_empty():
			goal = hp[hp.size() - 1]
			path = hp
			return
	var p: Array[Vector2i] = _route(goals)
	path.clear()
	if p.is_empty():
		goal = Vector2i(-1, -1)  # no safe route yet: retried every sim tick
		return
	goal = p[p.size() - 1]
	p.remove_at(0)
	path = p
	if path.is_empty():
		_arrived()


## A vehicle stands where it was going to stop: another place near the patient.
func repick_stop() -> void:
	if st == St.TO_VICTIM and _victim_ok():
		_plan()


func _go_home() -> void:
	victim = null
	st = St.RETURNING
	_plan()


## No super(): ambulances route around the fire and are never lost to it.
func on_sim_tick() -> void:
	if st == St.LOADING or backing > 0 or (st == St.RETURNING and cell == home):
		return
	if st == St.TO_VICTIM and not _victim_ok():
		_go_home()
		return
	if path.is_empty():
		if goal.x < 0 or cell != goal:
			_plan()  # stalled (no route earlier): try again
		return
	for c in path:
		if c != goal and not passable(c):
			_plan()  # the road ahead caught fire
			return


func _idle(delta: float) -> void:
	if st == St.LOADING:
		_load(delta)
	elif st == St.RETURNING and cell == home and _pull <= -D.BAY_PULL_FORWARD + 0.02:
		game.on_ambulance_home(self)  # parked: the bay's standing model takes over


func _arrived() -> void:
	if st == St.RETURNING:
		if at_back_in_spot() and cell != home:
			_start_back_in()  # parks once its body has eased into the bay (_idle)
		return
	if not _victim_ok():
		_go_home()
		return
	# Back up to the patient: rear doors (+Z) toward them.
	var away := position - victim.position
	away.y = 0
	if away.length() > 0.05:
		_face(position + away)
	st = St.LOADING
	timer = D.AMBULANCE_LOAD_TIME
	load_from = victim.position
	victim.begin_loading()
	light_bar.active = false
	game.callout(tr("radio.ambulance.on_scene"), "do_carry", self)


## The patient is carried to the rear doors and in; then they count as saved.
func _load(delta: float) -> void:
	timer -= delta
	if victim != null and is_instance_valid(victim):
		var rear := to_global(D.vehicle_point("ambulance", Vector3(0, 0.3, 1.05)))  # at the back doors
		var k := clampf((1.0 - timer / D.AMBULANCE_LOAD_TIME) * 1.3, 0.0, 1.0)
		victim.position = load_from.lerp(rear, k)
	if timer > 0.0:
		return
	if victim != null and is_instance_valid(victim):
		game.on_victim_saved(victim, true)
	victim = null
	st = St.RETURNING
	light_bar.active = true
	_plan()



## The hospital bay's road tiles: no yard, so the apron is the road in front of the door; the
## turn tile is across the road from it (none where there is no opposite lane).
func home_mouth() -> Vector2i:
	var door: Vector2i = game.grid.STATION_DOOR
	var c := home
	while game.grid.hospital_set.has(c):
		c += door
	return c


func home_apron() -> Vector2i:
	return home_mouth()


func home_turn() -> Vector2i:
	var m := home_mouth()
	var t: Vector2i = m + game.grid.STATION_DOOR
	return t if game.grid.in_bounds(t) and game.grid.is_street(m) and game.grid.is_street(t) else Vector2i(-1, -1)


func has_bay() -> bool:
	return true


func homing() -> bool:
	return st == St.RETURNING


## Beacons on: the short way wins. The engines' careful run along the near lane can mean a
## long way round the block, so past D.HOME_DETOUR_MAX extra tiles the ambulance goes straight
## to the tile across the road from its bay (against the lanes if need be) and swings round there.
func home_route() -> Array[Vector2i]:
	var via := super.home_route()
	var turn := home_turn()
	if turn.x < 0 or at_back_in_spot():
		return via
	var direct: Array[Vector2i] = _route({turn: true})
	if direct.is_empty():
		return via
	direct.remove_at(0)
	if via.is_empty() or via.size() > direct.size() + D.HOME_DETOUR_MAX:
		return direct
	return via


## Reverse straight in (nose out, like the station's vehicles); no door to wait for.
func _back_in(delta: float) -> void:
	if backing == 1:
		_turn_left -= delta
		var want := basis.looking_at(Vector3(1, 0, 0), Vector3.UP)
		basis = basis.slerp(want, clampf(delta / maxf(_turn_left + delta, 0.001), 0.0, 1.0)).orthonormalized()
		if _turn_left <= 0.0:
			basis = want
			backing = 2
			path = _back_in_path()
		return
	if path.is_empty() or _move_along(delta):
		backing = 0  # parked on its bay's tile (_idle takes it off once its body has eased in)


## Straight back from here to its bay's parking tile.
func _back_in_path() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var door: Vector2i = game.grid.STATION_DOOR
	var c: Vector2i = cell - door
	while game.grid.in_bounds(c) and c.y == home.y and c.x >= home.x:
		out.append(c)
		if c == home:
			return out
		c -= door
	out.clear()
	return out
