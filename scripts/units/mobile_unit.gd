extends Node3D
## Shared base for everything that moves on the map: fire engines (fire_engine.gd),
## rescue crews (rescue_crew.gd), hose crews (hose_crew.gd) and ambulances
## (ambulance.gd). Holds what they all do: walking/driving a tile path with
## traffic (hitboxes), facing, the selection ring and label, and being lost to
## the fire. Every unit starts in the fire station and heads out from there.

const D = preload("res://scripts/core/game_data.gd")
const UnitKit = preload("res://scripts/world/unit_kit.gd")

enum Kind { ENGINE, CREW, HOSE_CREW, AMBULANCE, TRANSPORT }

var game: Node
var kind: int = Kind.ENGINE
var cell := Vector2i.ZERO
var path: Array[Vector2i] = []
var stepping_to := Vector2i(-1, -1)  # tile being moved into (part of the hitbox)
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
## Heading back to the fire station (R): taken off the map there, part refunded.
var returning := false
var _still_for := 0.0
var _last_pos := Vector3.ZERO

var model: Node3D  # Blender kit model (crews: rigged, see UnitKit.make_rigged)
var ring: MeshInstance3D
var label: Label3D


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
	ring.mesh = rm
	ring.position.y = 0.05
	ring.material_override = game.make_mat(Color(0.3, 1.0, 0.4), true)
	ring.visible = false
	add_child(ring)
	label = Label3D.new()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.pixel_size = 0.008
	label.font_size = 44
	label.outline_size = 12
	label.position.y = 2.2
	add_child(label)
	_setup_extra()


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


## Takes part in traffic (hitboxes). Not while riding in a transport.
func in_traffic() -> bool:
	return riding == null


## Dropped off by its transport on road tile c, at world point `at`: step out and get on with the job.
func dismount(c: Vector2i, at: Vector3) -> void:
	riding = null
	cell = c
	stepping_to = Vector2i(-1, -1)
	position = at
	visible = true
	_on_dismount()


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
func ride_to(_dest: Vector2i) -> void:
	pass


## Walk or drive back into the station; game.on_unit_returned takes it off the map.
func _go_to_station() -> bool:
	var goals := {}
	for b in game.grid.station_bays:
		goals[b] = true
	if not _path_to(goals):
		return false
	returning = true
	if path.is_empty():
		game.on_unit_returned(self)
	return true


## Reached the end of a path while returning: back in the station?
func _check_home() -> bool:
	if returning and game.grid.station_set.has(cell):
		game.on_unit_returned(self)
		return true
	return false


## Drivers keep to the roads (see _route); walkers take the shortest way.
func drives() -> bool:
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


# ---------------------------------------------------------------- shared

func set_selected(v: bool) -> void:
	selected = v
	ring.visible = v


func _face(p: Vector3) -> void:
	var dir := p - position
	dir.y = 0
	if dir.length() > 0.01:
		look_at(position + dir, Vector3.UP)


## Engines keep to the roads (grass only when the detour is long); crews walk the shortest way.
func _route(goals: Dictionary) -> Array[Vector2i]:
	if drives():
		return game.grid.road_path(cell, goals, passable)
	return game.grid.bfs_path(cell, goals, passable)


func _path_to(goals: Dictionary, quiet := false) -> bool:
	path = _route(goals)
	if path.is_empty():
		if not quiet:
			game.callout("%s: no safe route there." % display_name())
		goal = Vector2i(-1, -1)
		return false
	goal = path[path.size() - 1]
	path.remove_at(0)
	return true


## Lost if the fire on its tile gets too hot. Subclasses call this first (super()).
func on_sim_tick() -> void:
	if alive and riding == null and game.grid.heat(cell) > D.CREW_DEATH_HEAT:
		game.on_unit_lost(self)


## Re-plan if the route ahead caught fire.
func _check_route_ahead() -> void:
	for c in path:
		if c != goal and not passable(c):
			path = _route(_route_goals())
			if not path.is_empty():
				path.remove_at(0)
			break


func _process(delta: float) -> void:
	if not game.manual_step:
		advance(delta)
		_frame()
		_animate_walk(delta)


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
	if path.is_empty():
		_idle(delta)
		return
	if _move_along(delta):
		_arrived()
	_after_step()


## Move one frame along `path` at _move_speed(), waiting for traffic.
## True once the path is done (also when it was already empty).
func _move_along(delta: float) -> bool:
	if path.is_empty():
		return true
	var next: Vector2i = path[0]
	if not game.traffic_gate(self, next, delta):
		return false
	var target: Vector3 = game.cell_to_world(next)
	_face(target)
	position = position.move_toward(target, _move_speed() * game.tile_size * delta)
	if position.distance_to(target) < 0.05:
		cell = next
		path.remove_at(0)
		_entered_cell()
		return path.is_empty()
	return false


func die() -> void:
	alive = false
	queue_free()
