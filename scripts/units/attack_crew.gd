extends "res://scripts/units/mobile_unit.gd"
## Attack crew: two firefighters on a hand line fed by their fire engine (they ride on it).
## When the engine parks they get out, walk the line to a spot near the fire within
## D.ATTACK_HOSE_REACH tiles of hose from the engine and spray with the engine's agent,
## drawing on its tank (or its supply once hooked up). They hold fire on fire types the
## agent would make worse. With nothing left to spray at, they walk the line to another spot
## that has fire in range (on_sim_tick). The player can move them (within hose reach of the engine) or
## send them back aboard (R). When the engine has to leave, they walk back and get in first.

const HoseLineScript = preload("res://scripts/fx/hose_line.gd")

enum St { ABOARD, OUT, TO_ENGINE }

var engine: Node3D = null
var st: int = St.ABOARD
var target := Vector2i(-1, -1)
var fire_first := Vector2i(-1, -1)  # the burning tile the player picked: sprayed before any other
var retarget := 0.0
var holding := false
var spray_fx: Node3D
var hose: Node3D  # hose_nozzle: line and branch pipe in the front firefighter's hands
const HOSE_AT := Vector3(0, 0.6, 0.25)  # kit attack_crew: front hands at z = -0.67
var supply_line: MeshInstance3D
var hose_offset := 0.0
var _holding_said := -100.0
var _placed := false     # standing where the player sent them, nothing sprayed from there yet
var _idle_for := 0.0     # seconds out with nothing to spray at (see _seek)
var _beyond := Vector2i(-1, -1)  # a fire they could walk the line to, but that the agent would make worse (see _seek)


func _init() -> void:
	kind = Kind.ATTACK
	speed = D.CREW_WALK_SPEED


## On board engine e (hidden), ready to go.
func ride_with(g: Node, e: Node3D) -> void:
	engine = e
	riding = e
	visible = false
	setup(g, e.cell)


## Two firefighters on the hand line (Blender kit), line in the agent colour, helmets in the uniform (unit_kit.gd).
func _make_model() -> Node3D:
	return UnitKit.make_rigged("attack_crew", game.make_mat(D.GEAR_COLOR))


func _move_speed() -> float:
	return game.walk_speed()


func _setup_extra() -> void:
	label.font_size = 40
	label.position.y = 1.9
	supply_line = HoseLineScript.new()
	add_child(supply_line)
	hose_offset = randf_range(-0.2, 0.2)
	spray_fx = game.make_spray_fx(self, _agent())
	# The hand line: runs up from behind the pair, the branch pipe in the front firefighter's hands.
	hose = Node3D.new()
	hose.position = HOSE_AT
	add_child(hose)
	hose.add_child(UnitKit.make("hose_nozzle", game.make_mat(D.GEAR_COLOR)))
	_update_label()


## Where the stream leaves the nozzle (world).
func nozzle_tip() -> Vector3:
	return hose.global_transform * Vector3(0, 0, -1.0)


func _engine_ok() -> bool:
	return engine != null and is_instance_valid(engine) and not engine.is_queued_for_deletion() and engine.alive


func _agent() -> int:
	return engine.agent if _engine_ok() else D.Agent.WATER


## The engine's agent changed: new stream (the hose keeps its colour; the icon shows the agent).
func agent_changed() -> void:
	if spray_fx:
		spray_fx.queue_free()
	spray_fx = game.make_spray_fx(self, _agent())
	target = Vector2i(-1, -1)
	holding = false
	_beyond = Vector2i(-1, -1)
	_idle_for = D.CREW_SEEK_TIME  # another fire may be theirs now
	_update_label()


func display_name() -> String:
	var where := ""
	match st:
		St.ABOARD: where = tr("unit.attack_crew.on_engine")
		St.TO_ENGINE: where = tr(engine.own_text("unit.attack_crew.walking_back") if _engine_ok() else "unit.attack_crew.walking_back")
		_:
			if not path.is_empty():
				where = tr("unit.attack_crew.moving")
			elif _is_dry():
				where = tr("unit.attack_crew.no_water")
			elif holding:
				where = tr("unit.attack_crew.holding")
	return tr("unit.attack_crew.name") % [tr(D.AGENT_NAMES[_agent()]), where]


func order_hint() -> String:
	return tr("hint.attack_crew") % _hose_tiles()


## Length of the hand line in tiles, and how far its stream reaches from the nozzle.
func _hose_tiles() -> int:
	return engine.hand_reach() if _engine_ok() else D.ATTACK_HOSE_REACH


func _range() -> float:
	return D.HANDLINE_RANGE + (engine.hand_range() if _engine_ok() else 0.0)


func passable(c: Vector2i) -> bool:
	var i: int = game.grid.idx(c)
	return game.crew_may_cross(c) and game.grid.intensity[i] < D.CREW_MAX_HEAT \
		and not game.grid.lake_set.has(c) and not game.grid.lot_set.has(c) and not _vehicle_in_way(c)


func is_out() -> bool:
	return st != St.ABOARD


func _has_water() -> bool:
	return _engine_ok() and (engine.wet or engine.tank > 0.0)


## Without water where they need some: at a flood the pumps run on their own.
func _is_dry() -> bool:
	return not _has_water() and not (_engine_ok() and engine.flood_only(engine.cell))


## Tiles in hose reach of the engine (walked round buildings and fire): tile -> hose length.
func _reach() -> Dictionary:
	var out := {engine.cell: 0}
	var frontier: Array[Vector2i] = [engine.cell]
	var g = game.grid
	while not frontier.is_empty():
		var c: Vector2i = frontier.pop_front()
		var d: int = out[c]
		if d >= _hose_tiles():
			continue
		for dir in g.DIRS:
			var n: Vector2i = c + dir
			if g.in_bounds(n) and not out.has(n) and passable(n):
				out[n] = d + 1
				frontier.append(n)
	return out


## Best spot for the hand line: in reach of the engine, as close as is safe to the fire
## the agent knocks down (not on it), the shortest hose to get there.
func _pick_spot() -> Vector2i:
	var reach := _reach()
	var best := Vector2i(-1, -1) if engine.pumps_first(engine.cell) else _fire_spot(reach)
	if best.x < 0:
		# Nothing to hit from here, or a flood's pumps to set up first: stand by beside the engine.
		var taken := _sibling_spots()
		for dir in game.grid.DIRS:
			var n: Vector2i = engine.cell + dir
			if reach.has(n) and not game.vehicle_on(n) and not taken.has(n) and not game.crew_on(n, self):
				return n
	return best


## The best tile of `reach` to spray from (see _pick_spot), no more than `limit` tiles from where they
## stand; (-1, -1) if no fire can be hit. `a`: the agent that has to help there, -1 for any fire.
func _fire_spot(reach: Dictionary, limit := INF, a := _agent()) -> Vector2i:
	var taken := _sibling_spots()
	var best := Vector2i(-1, -1)
	var best_score := INF
	var g = game.grid
	for c in reach:
		if c == engine.cell or taken.has(c) or Vector2(c - cell).length() > limit \
				or game.fire_close(c) or game.vehicle_on(c) or game.crew_on(c, self):
			continue
		var t: Vector2i = g.find_target(c, D.HANDLINE_RANGE - 0.5, a, fire_first)
		if t.x < 0:
			continue
		var score := Vector2(t - c).length() * 2.0 + float(reach[c]) * 0.5
		if t == fire_first:
			score -= 100.0  # any spot that reaches the picked fire beats those that don't
		if score < best_score:
			best_score = score
			best = c
	return best


## Where the engine's other hand-line crew stands or is heading (two lines never share a tile).
func _sibling_spots() -> Dictionary:
	var out := {}
	if not _engine_ok() or not engine.has_method("attack_crews"):
		return out
	for a in engine.attack_crews():
		if a != self and a.is_out():
			out[a.cell] = true
			if not a.path.is_empty():
				out[a.path.back()] = true
	return out


## The engine has parked: out and onto the fire.
func deploy() -> void:
	if not _engine_ok() or st != St.ABOARD:
		return
	var spot := _pick_spot()
	if spot.x < 0:
		return
	_get_out()
	_path_to({spot: true}, true)


func _get_out() -> void:
	riding = null
	visible = true
	cell = engine.cell
	position = engine.crew_door()
	stepping_to = Vector2i(-1, -1)
	st = St.OUT
	_placed = false
	_idle_for = 0.0
	_update_label()


## The fire the player sent them or their engine to ((-1, -1): none). Out with the line and not in range of
## it, they walk to a spot that is, if their hose allows.
func fight_first(fire: Vector2i) -> bool:
	fire_first = fire
	if fire.x < 0:
		return false
	target = Vector2i(-1, -1)
	retarget = 0.0
	if st != St.OUT or not _engine_ok():
		return false
	if path.is_empty() and Vector2(fire - cell).length() <= _range() and not game.grid.is_burning(cell):
		return true
	var spot := _fire_spot(_reach())
	if spot.x < 0 or game.grid.find_target(spot, D.HANDLINE_RANGE - 0.5, _agent(), fire) != fire:
		return false
	_placed = false
	return spot == cell or _path_to({spot: true}, true)


## Player move: anywhere within hose reach of the engine; sent to a burning tile, they take that fire on.
func order_move(c: Vector2i) -> bool:
	if not _engine_ok():
		return _path_to({c: true})
	if engine.is_packing() or engine.path.size() > 0:
		game.callout(tr("radio.attack_crew.engine_moving"), "hourglass", self)
		return false
	if game.grid.is_burning(c):
		if st == St.ABOARD:
			fire_first = c
			engine.attack_held = false
			deploy()
			return st == St.OUT
		var was := st
		st = St.OUT
		if fight_first(c):
			engine.attack_held = false
			return true
		st = was
		game.callout(tr("radio.attack_crew.hose_reach") % _hose_tiles(), "t_hose", self)
		return false
	fire_first = Vector2i(-1, -1)
	var reach := _reach()
	if not reach.has(c):
		game.callout(tr("radio.attack_crew.hose_reach") % _hose_tiles(), "t_hose", self)
		return false
	if st == St.ABOARD:
		_get_out()
	st = St.OUT
	_placed = true
	engine.attack_held = false
	return _path_to({c: true}, true) or c == cell


## R: back on the engine (it stays where it is).
func order_return() -> bool:
	if not _engine_ok():
		return _go_to_station()
	if st == St.ABOARD:
		return false
	engine.attack_held = true
	recall()
	return true


## Walk the hand line back to the engine and get in.
func recall() -> void:
	if st == St.ABOARD:
		return
	st = St.TO_ENGINE
	target = Vector2i(-1, -1)
	if _next_to_engine():
		_reach_engine()
		return
	if not _path_to({engine.cell: true}, true):
		_board_engine()  # can't walk back (boxed in): they climb aboard anyway
	_update_label()


func _next_to_engine() -> bool:
	var d: Vector2i = cell - engine.cell
	return absi(d.x) + absi(d.y) <= 1


## Beside the engine: walk round it to its door, where they get on (_idle).
func _reach_engine() -> void:
	path.clear()


func _board_engine() -> void:
	st = St.ABOARD
	riding = engine
	visible = false
	path.clear()
	supply_line.clear_line()
	if selected:
		game._set_selected(engine)
	_update_label()


func _entered_cell() -> void:
	if st == St.TO_ENGINE and _engine_ok() and _next_to_engine():
		_reach_engine()


func _arrived() -> void:
	if _check_home():
		return
	if st == St.TO_ENGINE and _engine_ok():
		_reach_engine()


func on_sim_tick() -> void:
	super()
	if not alive or is_queued_for_deletion() or riding != null:
		return
	if not _engine_ok():
		return
	if fire_first.x >= 0 and not game.grid.is_burning(fire_first):
		fire_first = Vector2i(-1, -1)  # it is out: on with the hottest fire in range
	_check_route_ahead()
	_seek()
	_update_label()


## Out with nothing to spray at for D.CREW_SEEK_TIME, or fire on their tile: on to a spot in hose reach
## that has fire in range. Where the player put them, only a few tiles' shift, until they have sprayed there.
## With only fire in reach that the agent would make worse they stay and hold (_beyond).
func _seek() -> void:
	if st != St.OUT or not path.is_empty() or engine.is_packing() or not engine.path.is_empty():
		_idle_for = 0.0
		_beyond = Vector2i(-1, -1)
		return
	var hot: bool = game.grid.is_burning(cell)
	if not hot:
		if target.x >= 0 or not _has_water() or engine.pumps_first(engine.cell) or not site_job.is_empty():
			_idle_for = 0.0
			return
		_idle_for += game.SIM_TICK
		if _idle_for < D.CREW_SEEK_TIME:
			return
		_idle_for = 0.0
	var reach := _reach()
	var limit := float(D.CREW_ADJUST_TILES) if _placed and not hot else INF
	var spot := _fire_spot(reach, limit)
	_beyond = Vector2i(-1, -1)
	if spot.x < 0 and not hot:
		var near := _fire_spot(reach, limit, -1)
		if near.x < 0:
			near = _fire_spot(reach, limit, D.Agent.FOAM)  # no fire, but spilt fuel
		if near.x >= 0:
			_beyond = game.grid.find_any_target(near, D.HANDLINE_RANGE - 0.5, fire_first)
	if (spot.x < 0 or not _path_to({spot: true}, true)) and hot:
		_step_clear()


func _after_step() -> void:
	_draw_line()


func _idle(delta: float) -> void:
	if st == St.TO_ENGINE and _engine_ok():
		var door: Vector3 = engine.crew_door()
		if not _walk_round_vehicles(door, delta):
			_walk_to(door, delta)
		_draw_line()
		if position.distance_to(door) < 0.05:
			_board_engine()
		return
	if st != St.OUT or not _engine_ok():
		return
	_draw_line()
	if _has_water():
		_fire(delta)


func _draw_line() -> void:
	if not _engine_ok() or st == St.ABOARD:
		supply_line.clear_line()
		return
	var p: Array[Vector2i] = game.grid.bfs_path(cell, {engine.cell: true}, func(c: Vector2i) -> bool:
		return c == engine.cell or passable(c))
	if p.is_empty():
		p = [cell, engine.cell]
	supply_line.set_line(game.hose_points(global_position, p, engine, hose_offset), 1.0, _has_water())


## Continuous stream on the hottest tile in range that the engine's agent knocks down.
func _fire(delta: float) -> void:
	if engine.pumps_first(engine.cell):
		target = Vector2i(-1, -1)  # free for the flood's tasks (site_tasks.gd)
		return
	retarget -= delta
	var a := _agent()
	var locked: bool = target.x >= 0 and game.grid.is_target(target) \
		and Vector2(target - cell).length() <= _range() and game.grid.agent_helps(target, a)
	if not locked:
		target = Vector2i(-1, -1)
		if retarget > 0.0:
			return
		retarget = D.RETARGET_TIME
		target = game.grid.find_target(cell, _range(), a, fire_first)
		if target.x < 0:
			_set_holding(_wrong_fire().x >= 0)
			return
	_set_holding(false)
	_placed = false
	_face(game.cell_to_world(target))
	var nozzle := nozzle_tip()
	if spray_fx:
		spray_fx.aim(nozzle, game.impact_point(target, cell))
	game.spray(nozzle, target, a, D.HANDLINE_FLOW * engine.hand_flow() * game.career.mult("pump") * delta)
	if not engine.wet:
		engine.tank = maxf(engine.tank - delta, 0.0)


## With nothing to spray at: a fire or spilt fuel in range, or where they could walk the line to, that the
## agent does not help against; (-1, -1) if there is none.
func _wrong_fire() -> Vector2i:
	var near: Vector2i = game.grid.find_any_target(cell, D.HANDLINE_RANGE)
	if near.x >= 0:
		return near
	if _beyond.x >= 0 and game.grid.is_target(_beyond) and not game.grid.agent_helps(_beyond, _agent()):
		return _beyond
	return Vector2i(-1, -1)


## The fire they hold back from because of the agent, for the engine's message; (-1, -1) if there is none.
func held_fire() -> Vector2i:
	if st != St.OUT or not path.is_empty() or not holding or target.x >= 0:
		return Vector2i(-1, -1)
	return _wrong_fire()


func _set_holding(v: bool) -> void:
	if v == holding:
		return
	holding = v
	_update_label()


func _update_label() -> void:
	refresh_status()


## What the crew is doing, most specific first (see mobile_unit.crew_status); the engine's agent is the
## badge.
func crew_status() -> Array:
	var ag := Icons.agent(_agent())
	var warn := Color(1, 0.85, 0.3)
	if st == St.TO_ENGINE:
		return status("engine_horse" if _engine_ok() and engine.one_team() else "engine", engine.own_text("status.back_to_truck") if _engine_ok() else "status.back_to_truck", ag)
	if st != St.OUT:
		return status("engine", "status.on_truck", ag)
	if not path.is_empty():
		return status("do_walk", "status.walking", ag)
	if not site_job.is_empty():
		return status(site_job[0], site_job[1], ag)
	if _is_dry():
		return status("pipe_dry", "status.no_water", ag, warn)
	if holding:
		return status("cross", "status.wrong_agent", ag, warn)
	if target.x >= 0:
		return status("attack", spray_text(_agent()), ag)
	if _minding_pumps():
		return status("pump", "status.pumping", ag)
	var over: Array = game.incident_dir.done_status(cell, ag)
	if not over.is_empty():
		return over
	return status("clock", "status.standing_by", ag)


func die() -> void:
	if supply_line:
		supply_line.clear_line()
	super()
