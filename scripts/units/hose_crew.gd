extends "res://scripts/units/mobile_unit.gd"
## Hose crew: a 3-person team with a hose cart and a hand line (Water, Foam or CO2).
## Auto-targets the hottest fire in range that its agent knocks down. It holds
## fire on anything its agent would make worse (water on oil or electrical,
## foam on electrical), so the wrong crew is wasted effort, not a disaster.
## Crews relocate: roll up the hose, walk to a new tile, lay the hose out again.
## They don't spray while relocating.
## Water: the crew first walks to the nearest free source in hose reach of its
## spot (hydrant, pond, engine, or a tap on another crew's charged line),
## couples up, then walks back to its spot laying the hose behind it.
## It only sprays once that line is charged. The stream is continuous, not bursts.
## New crews walk out of the fire station, fetch water and lay the line to their spot.
## Moving to a spot still within hose reach of the same source: the crew just
## shuts the nozzle, walks over dragging the charged line, and opens up again.

const HoseLineScript = preload("res://scripts/fx/hose_line.gd")

enum St { DEPLOYED, PACKING, MOVING, DEPLOYING, TO_SOURCE, LAYING, CHARGING }
const STATE_TXT := ["", " (packing up)", " (relocating)", " (setting up)", " (going to the water source)",
	" (laying hose back)", " (charging the line)"]

var dest := Vector2i(-1, -1)  # reserved target tile while relocating
var agent: int = D.Agent.WATER
var st: int = St.DEPLOYED
var timer := 0.0
var retarget := 0.0
var target := Vector2i(-1, -1)
var idle_time := 0.0
var holding := false  # fire in range, but only types this agent makes worse
## Water supply.
var supply: Node = null              # upstream source (water point, engine or crew)
var hose_path: Array[Vector2i] = []  # tiles from this crew's spot to the source
var laid: Array[Vector2i] = []       # tiles walked so far while laying (source first)
var dragging := false                # relocating with the existing line still coupled
var walked: Array[Vector2i] = []     # tiles walked while dragging (old spot first)
var line_done := false               # supply line laid and charged
var wet := false                     # water reaches the nozzle (set by game.update_water)
var hose_offset := 0.0
var board_pending := false  # packing up to walk to `boarding` and get in
var supply_line: MeshInstance3D

var hose: Node3D
var spray_fx: Node3D


func _init() -> void:
	kind = Kind.HOSE_CREW
	speed = D.CREW_WALK_SPEED


## Leave station bay `start` with agent a, to set up on tile c.
func dispatch(g: Node, start: Vector2i, c: Vector2i, a: int) -> void:
	agent = a
	dest = c
	setup(g, start)


## Three firefighters and a hose-reel cart (Blender kit); hose in the agent colour, helmets in the uniform (unit_kit.gd).
func _make_model() -> Node3D:
	return UnitKit.make_rigged("hose_crew", game.make_mat(D.AGENT_COLORS[agent]))


func _setup_extra() -> void:
	# Hose + nozzle pointing forward (-Z), from the reel to the branch pipe in the nozzle
	# operator's hands (kit hose_crew: hands at z = -0.82, y = 0.6); scaled to 0 when rolled up.
	hose = Node3D.new()
	hose.position = Vector3(0, 0.6, 0.08)
	add_child(hose)
	hose.add_child(UnitKit.make("hose_nozzle", game.make_mat(D.AGENT_COLORS[agent])))
	label.font_size = 48
	label.position.y = 2.0
	supply_line = HoseLineScript.new()
	add_child(supply_line)
	hose_offset = randf_range(-0.25, 0.25)
	_update_label()
	spray_fx = game.make_spray_fx(self, agent)
	if riding == null:
		_plan_route()
	else:
		st = St.MOVING  # on board the transport until it drops them off


## Where the stream leaves the nozzle (world).
func nozzle_tip() -> Vector3:
	return hose.global_transform * Vector3(0, 0, -1.0)


func _on_dismount() -> void:
	_plan_route()


## Switch the hand line to agent a (a troop carrier crew on attack).
func set_agent(a: int) -> void:
	agent = a
	var m: Material = game.make_mat(D.AGENT_COLORS[a])
	UnitKit.set_accent(model, m)
	if hose and hose.get_child_count() > 0:
		UnitKit.set_accent(hose.get_child(0), m)
	if spray_fx:
		spray_fx.queue_free()
	spray_fx = game.make_spray_fx(self, a)
	target = Vector2i(-1, -1)
	holding = false
	_update_label()


func display_name() -> String:
	var state_txt: String = STATE_TXT[st]
	if dragging:
		state_txt = " (moving with the hose)"
	elif st == St.DEPLOYED and not wet:
		state_txt = " (no water - out of hose reach)" if supply == null else " (no water - waiting on supply)"
	elif st == St.DEPLOYED and idle_time > 2.0:
		state_txt = " (holding - wrong agent for the fire in range)" if holding else " (idle - no fire in range)"
	return "%s Crew%s" % [D.AGENT_NAMES[agent], state_txt]


func order_hint() -> String:
	return "Tap (right-click) a road/yard tile to relocate. Within hose reach of their source they take the hose along; otherwise they fetch water again. Tap (right-click) their van to get in. R: back to the station."


func occupies(c: Vector2i) -> bool:
	return cell == c or dest == c


## Set up on its spot (spraying, charging its line, or waiting for water).
func is_deployed() -> bool:
	return st == St.DEPLOYED or st == St.CHARGING


## Standing still at its spot (can be overrun by fire there).
func is_stationary() -> bool:
	return st == St.DEPLOYED or st == St.CHARGING or st == St.DEPLOYING or st == St.PACKING


## Has a finished supply line (others may tap into it if it is charged).
func is_supply_ready() -> bool:
	return st == St.DEPLOYED and line_done and supply != null


func is_flowing() -> bool:
	return st == St.DEPLOYED and wet


func hose_anchor() -> Vector3:
	return global_position


## Head out: to the nearest source in hose reach of `dest`, then back laying hose.
## With no source in reach, go straight to `dest` and set up dry (retries later).
func _plan_route() -> void:
	if dest.x < 0:
		dest = cell
	_drop_line()
	hose.scale = Vector3.ONE * 0.01
	var r: Dictionary = game.find_supply(dest, self)
	if not r.is_empty():
		var src_tile: Vector2i = game.couple_tile(r)
		var p: Array[Vector2i] = game.grid.bfs_path(cell, {src_tile: true}, passable)
		if not p.is_empty():
			supply = r.src
			hose_path.assign(r.path)
			p.remove_at(0)
			path = p
			st = St.TO_SOURCE
			_update_label()
			return
	_walk_to_dest()


func _walk_to_dest() -> void:
	var p: Array[Vector2i] = game.grid.bfs_path(cell, {dest: true}, passable)
	if p.is_empty():
		dest = cell  # boxed in: set up where they stand
		path.clear()
	else:
		p.remove_at(0)
		path = p
	st = St.MOVING
	_update_label()


## Laying hose or walking out to the source: on the sidewalk, where the line lies
## (game.hose_spot); the last tile of the walk, their spot, in its centre.
func _step_point(c: Vector2i) -> Vector3:
	if (st == St.LAYING or st == St.TO_SOURCE) and path.size() > 1:
		return game.hose_spot(c)
	return super(c)


## Coupled up at the source: walk back to the spot, hose paying out behind.
func _start_laying() -> void:
	laid = [cell]
	path.clear()
	for k in range(hose_path.size() - 2, -1, -1):
		path.append(hose_path[k])
	st = St.LAYING
	_update_label()


## Source still there? If it was freed or moved, drop the line now
## (don't wait for the next sim tick, and never touch a freed node).
func _supply_ok() -> bool:
	# hose_path, not supply == null: a freed node compares equal to null.
	if hose_path.is_empty() or game.supply_alive(supply):
		return true
	if st == St.TO_SOURCE or st == St.LAYING:
		_plan_route()  # find another source on the way
	else:
		_drop_line()
		st = St.DEPLOYED
		_update_label()
	return false


func _drop_line() -> void:
	dragging = false
	walked.clear()
	supply = null
	hose_path.clear()
	laid.clear()
	line_done = false
	wet = false
	if supply_line:
		supply_line.clear_line()


func _draw_line() -> void:
	if dragging and supply != null and not hose_path.is_empty():
		# Old line plus the stretch dragged along behind the crew.
		var dpts: Array = [cell]
		for k in range(walked.size() - 1, -1, -1):
			dpts.append(walked[k])
		dpts.append_array(hose_path)
		supply_line.set_line(game.hose_points(global_position, dpts, supply, hose_offset), 1.0, false)
		return
	if supply == null or hose_path.is_empty() or st == St.TO_SOURCE or st == St.PACKING:
		supply_line.clear_line()
		return
	if st == St.LAYING:
		var pts: Array = [cell]
		for k in range(laid.size() - 1, -1, -1):
			pts.append(laid[k])
		supply_line.set_line(game.hose_points(global_position, pts, supply, hose_offset), 1.0, false)
		return
	supply_line.set_line(game.hose_points(global_position, hose_path, supply, hose_offset), 1.0, wet)


func passable(c: Vector2i) -> bool:
	var i: int = game.grid.idx(c)
	return game.grid.mat[i] != D.Mat.BUILDING and game.grid.intensity[i] < D.ENGINE_MAX_HEAT and not _vehicle_in_way(c)


## Relocate to tile c. Free, but the crew is out of action meanwhile.
func order_move(c: Vector2i) -> bool:
	if game.grid.station_set.has(c):
		return order_return()  # into the fire station
	returning = false
	board_pending = false
	if riding != null:
		# Still on board: the transport takes them nearer the new spot instead.
		if not game.can_deploy_crew(c, self) or game.find_supply(c, self).is_empty():
			game.callout("Hose crews set up on a free road or yard tile with a water source in hose reach.")
			return false
		dest = c
		riding.retarget(c)
		return true
	_stop_boarding()
	# Never set up right next to the fire: the nearest tile 2 away instead.
	var safe: Vector2i = game.safe_spot(c, func(n: Vector2i) -> bool: return game.can_deploy_crew(n, self))
	if safe.x >= 0:
		c = safe
	if c == cell and st == St.DEPLOYED:
		return false
	if not game.can_deploy_crew(c, self):
		game.callout("Hose crews set up on a free road or yard tile that isn't burning.")
		return false
	if game.grid.bfs_path(cell, {c: true}, passable).is_empty():
		game.callout("%s: no safe route there." % display_name())
		return false
	if _can_drag_to(c):
		dest = c
		dragging = true
		walked = [cell]
		path.clear()
		st = St.PACKING
		timer = game.train_time(D.CREW_PACK_TIME, "turnout") * 0.5  # just shut the nozzle, the line stays coupled
		_update_label()
		return true
	if game.find_supply(c, self).is_empty():
		game.callout("No free water source within %d tiles of hose there." % game.hose_reach())
		return false
	dest = c
	_drop_line()
	path.clear()
	if st == St.DEPLOYED or st == St.DEPLOYING or st == St.CHARGING:
		st = St.PACKING
		timer = game.train_time(D.CREW_PACK_TIME, "turnout")
	else:
		_head_out()
	_update_label()
	return true


## Packed up for a new spot: far away, walk to the van and ride; else walk there.
## (Packed up to get in a van, or to go back to the station: do that instead.)
func _head_out() -> void:
	if board_pending and boarding != null and is_instance_valid(boarding):
		board_pending = false
		st = St.MOVING
		dest = Vector2i(-1, -1)
		if not _path_to({boarding.cell: true}, true):
			path.clear()  # the van is right here
		_update_label()
		return
	board_pending = false
	if returning:
		st = St.MOVING
		dest = Vector2i(-1, -1)
		if not _go_to_station():
			returning = false
			dest = cell
			_plan_route()
			game.callout("%s: no route back to the station." % display_name())
		_update_label()
		return
	if _ride_if_far(dest):
		st = St.MOVING
		_update_label()
		return
	_plan_route()


## Get in parked van v (the player moved the crew onto it): pack up, walk over, board.
func order_board(v: Node3D) -> bool:
	if riding != null:
		return false
	returning = false
	_stop_boarding()
	if not v.call_to_board(self):
		return false
	_pack_and_go(v)
	return true


## R: back to the station, by van if it is parked and free, else on foot.
func order_return() -> bool:
	if riding != null:
		return riding.order_return()
	_stop_boarding()
	returning = true
	var v: Node3D = van if van != null and is_instance_valid(van) and van.call_to_board(self, true) else null
	_pack_and_go(v)
	game.callout("%s crew packing up and heading back to the station%s." % [D.AGENT_NAMES[agent], " by van" if v else ""])
	return true


## Roll up and leave: to van v if given (they get in), otherwise see _head_out.
func _pack_and_go(v: Node3D) -> void:
	boarding = v
	board_pending = v != null
	dragging = false
	_drop_line()
	path.clear()
	if st == St.DEPLOYED or st == St.DEPLOYING or st == St.CHARGING:
		st = St.PACKING
		timer = game.train_time(D.CREW_PACK_TIME, "turnout")
	else:
		_head_out()
	_update_label()


## In a van the player drives to c: set up there (if they can) once out.
func ride_to(c: Vector2i, _victim: Node3D = null) -> void:
	returning = false
	dest = c if game.can_deploy_crew(c, self) else Vector2i(-1, -1)


## The crew has a laid line and spot c is still within hose reach of its source.
func _can_drag_to(c: Vector2i) -> bool:
	if hose_path.is_empty() or not line_done or not game.supply_alive(supply):
		return false
	if st != St.DEPLOYED:
		return false
	var src_tile: Vector2i = hose_path[hose_path.size() - 1]
	var p: Array[Vector2i] = game.grid.bfs_path(c, {src_tile: true}, game.hose_passable)
	return not p.is_empty() and p.size() - 1 <= game.hose_reach()


func _update_label() -> void:
	if van != null:
		set_world_icon(Icons.agent(agent))  # a troop carrier's attack crew (engine crews: the engine shows it)
	var txt: String = D.AGENT_NAMES[agent]
	if dragging:
		label.text = txt + "\nmoving with hose"
		label.modulate = Color(1, 0.85, 0.3)
		return
	match st:
		St.PACKING: txt += "\nrolling up"
		St.MOVING: txt += "\nmoving"
		St.DEPLOYING: txt += "\nsetting up"
		St.TO_SOURCE: txt += "\nfetching water"
		St.LAYING: txt += "\nlaying hose"
		St.CHARGING: txt += "\ncharging"
		_:
			if not wet:
				txt += "\nNO WATER"
			elif holding:
				txt += "\nwrong agent"
			elif idle_time > 2.0:
				txt += "\nidle"
	label.text = txt
	if st == St.DEPLOYED and not wet:
		label.modulate = Color(1, 0.4, 0.3)
	elif st != St.DEPLOYED or idle_time > 2.0:
		label.modulate = Color(1, 0.85, 0.3)
	else:
		label.modulate = Color(1, 1, 1)


## No super(): a crew overrun by fire is handled by the game (it drops the crew).
func on_sim_tick() -> void:
	if riding != null or boarding != null or at_home:
		return
	if is_deployed():
		# Upstream line gone (engine drove off, relay crew moved or was lost): drop it.
		if not hose_path.is_empty() and not game.supply_alive(supply):
			_drop_line()
			st = St.DEPLOYED
		# Dry: go fetch water from the nearest source in reach, then come back.
		if st == St.DEPLOYED and supply == null and not game.find_supply(cell, self).is_empty():
			dest = cell
			_plan_route()
		_update_label()
		return
	if st != St.MOVING and st != St.TO_SOURCE and st != St.LAYING:
		return
	# Re-plan if the route ahead caught fire (a hose can't be laid through flames either).
	for c in path:
		var blocked: bool = not passable(c) or (st == St.LAYING and game.grid.is_burning(c))
		if blocked and c != dest:
			if dragging:
				var dp: Array[Vector2i] = game.grid.bfs_path(cell, {dest: true}, passable)
				if not dp.is_empty():
					dp.remove_at(0)
					path = dp
					break
			_plan_route()
			if path.is_empty() and st == St.MOVING:
				game.callout("Crew route blocked. Setting up where they stand.")
			break


## One simulation step: the crew's own state machine (packing, walking, laying hose,
## setting up, charging, spraying). Called per frame, or directly by the test runner.
func advance(delta: float) -> void:
	if not game.is_playing() or riding != null or at_home:
		return
	match st:
		St.PACKING:
			timer -= delta
			hose.scale = Vector3.ONE * clampf(timer / game.train_time(D.CREW_PACK_TIME, "turnout"), 0.01, 1.0)
			if timer <= 0.0:
				if dragging:
					_walk_to_dest()
				else:
					_head_out()
		St.MOVING:
			if boarding != null:
				_move_along(delta)  # to the van; it picks them up
				return
			if dragging and not _drag_ok():
				return
			if _move_along(delta):
				if _check_home():
					return
				_begin_deploy()
			if dragging:
				_draw_line()
		St.TO_SOURCE:
			if not _supply_ok():
				return
			if _move_along(delta):
				_start_laying()
		St.LAYING:
			if not _supply_ok():
				return
			if _move_along(delta):
				# The hose follows where they actually walked.
				hose_path.clear()
				for k in range(laid.size() - 1, -1, -1):
					hose_path.append(laid[k])
				game.close_line(hose_path, supply)
				_begin_deploy()
			_draw_line()
		St.DEPLOYING:
			timer -= delta
			hose.scale = Vector3.ONE * clampf(1.0 - timer / game.train_time(D.CREW_DEPLOY_TIME, "turnout"), 0.01, 1.0)
			if timer <= 0.0:
				dest = Vector2i(-1, -1)
				idle_time = 0.0
				if dragging and _drag_ok():
					_finish_drag()
				elif supply != null and not hose_path.is_empty():
					st = St.CHARGING
					timer = game.charge_time()
				else:
					st = St.DEPLOYED
				_update_label()
			_draw_line()
		St.CHARGING:
			if not _supply_ok():
				return
			timer -= delta
			if timer <= 0.0:
				st = St.DEPLOYED
				line_done = true
				wet = game.supply_alive(supply) and supply.wet
				_update_label()
			_draw_line()
		St.DEPLOYED:
			if not _supply_ok():
				return
			if wet:
				_fire(delta)
			_draw_line()


## Dragged line's source still there? If not, go fetch water the normal way.
func _drag_ok() -> bool:
	if game.supply_alive(supply):
		return true
	_plan_route()
	return false


## Arrived with the line: the hose now runs from here to the same source.
func _finish_drag() -> void:
	var src_tile: Vector2i = hose_path[hose_path.size() - 1]
	var p: Array[Vector2i] = game.grid.bfs_path(cell, {src_tile: true}, game.hose_passable)
	if p.is_empty():  # route got cut while moving: keep the line as dragged
		p = [cell]
		for k in range(walked.size() - 1, -1, -1):
			p.append(walked[k])
		p.append_array(hose_path)
	hose_path = p
	dragging = false
	walked.clear()
	st = St.DEPLOYED
	line_done = true
	wet = game.supply_alive(supply) and supply.wet


func _begin_deploy() -> void:
	st = St.DEPLOYING
	timer = game.train_time(D.CREW_DEPLOY_TIME, "turnout")
	_update_label()


func _move_speed() -> float:
	return D.HOSE_LAY_SPEED * game.hose_speed_mult() if st == St.LAYING else game.walk_speed()


## The hose follows where they actually walk.
func _entered_cell() -> void:
	if st == St.LAYING:
		laid.append(cell)
	elif dragging:
		walked.append(cell)


## Continuous stream: lock on a burning tile and pour agent on it every frame
## until it is out or out of range, then pick the hottest tile in range.
func _fire(delta: float) -> void:
	retarget -= delta
	var locked: bool = target.x >= 0 and game.grid.is_target(target) \
		and Vector2(target - cell).length() <= D.HANDLINE_RANGE and game.grid.agent_helps(target, agent)
	if not locked:
		target = Vector2i(-1, -1)
		if retarget > 0.0:
			_idle(delta)
			return
		retarget = D.RETARGET_TIME
		target = game.grid.find_target(cell, D.HANDLINE_RANGE, agent)
		if target.x < 0:
			_set_holding(game.grid.find_target(cell, D.HANDLINE_RANGE).x >= 0)
			_idle(delta)
			return
	_set_holding(false)
	if idle_time > 2.0:
		idle_time = 0.0
		_update_label()
	idle_time = 0.0
	_face(game.cell_to_world(target))
	var nozzle := nozzle_tip()
	if spray_fx:
		spray_fx.aim(nozzle, game.impact_point(target, cell))
	game.spray(nozzle, target, agent, D.HANDLINE_FLOW * game.career.mult("pump") * delta)


## Fire in range that this agent would make worse: hold, and say so once.
func _set_holding(v: bool) -> void:
	if v == holding:
		return
	holding = v
	if v:
		var ft: int = game.grid.ftype[game.grid.idx(game.grid.find_target(cell, D.HANDLINE_RANGE))]
		game.callout("%s crew holding: %s would make the %s fire worse. Send %s." % [
			D.AGENT_NAMES[agent], D.AGENT_NAMES[agent], D.FIRE_NAMES[ft].to_lower(), D.AGENT_NAMES[ft]])
	_update_label()


func _idle(delta: float) -> void:
	var was_idle := idle_time > 2.0
	idle_time += delta
	if not was_idle and idle_time > 2.0:
		_update_label()

