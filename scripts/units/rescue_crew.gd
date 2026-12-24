extends "res://scripts/units/mobile_unit.gd"
## Rescue crew: two rescuers on foot. They only enter the building their victim
## is in, and only through its door; inside they search for D.RESCUE_SEARCH_TIME
## seconds, then pick up trapped or cut-off victims, carry them out the door on a stretcher to
## the nearest safe kerb, and put them down there for the ambulance from the
## fire station to pick up. Standing free next to a burning wheelie bin (bin_fire.gd)
## they put it out with their fire extinguisher (a powder cloud, D.EXTINGUISHER_FLOW). Sent to a grass fire
## (grass_fire.gd), or idle within D.GRASS_CREW_NEAR tiles of one, they beat the flames out with fire
## beaters tile by tile, walking along the edge of the fire on grass that is not burning.
## A crew just switched to rescue goes for the people close by without being told (`eager`), any other crew
## once it has stood idle for D.CREW_SEEK_TIME. Someone only the ladder truck reaches they leave where they
## are, and show the ladder truck above them (_ladder_needed).
## They have no hose: idle at a burning building that nobody fights, they ask to be switched to attack
## (_check_unfought).

const ASK_AGAIN := 15.0  # seconds at least between two requests to be switched to attack
const HELP_NEAR := 9.0  # tiles from a fire within which a hose standing or heading there counts as fighting it
const BADGE := "st_rescue"  # the rescue crew's badge on its status picture (crew_status)

var target_victim: Node3D = null:
	set(v):
		if v != null and v != target_victim:
			scene = game.victim_scene(v)
		target_victim = v
var carrying: Node3D = null
var model_name := ""
var cutting: Node3D = null  # victim being cut free from a wreck (they work on the spot)
var searching: Node3D = null  # victim they are searching the building for (D.RESCUE_SEARCH_TIME)
var search_left := 0.0
var searched: Node3D = null  # victim found by the search: picked up next
## Where the victim they were last sent for or carry was (main.victim_scene): on to the next one there, also
## when that victim is out or lost before they get to them.
var scene := {}
var extinguisher: MeshInstance3D = null  # the red extinguisher in their hands while they use it
var ext_fx: Node3D = null  # its powder cloud (spray_fx, null in tests)
var eager := false  # just switched to rescue: takes on anyone within D.CREW_JOB_NEAR tiles until the next order
var idle_for := 0.0  # seconds stood on foot with nothing to do
var beating: Node3D = null  # the grass fire they are beating out
var beaters: Array[Node3D] = []  # the fire beaters in their hands while they use them
var _beat_t := 0.0
var wants_attack := false  # idle at a burning building nobody fights: its chip shows as long
var _asked := -100.0  # mission_time of the last request
var ride_dest := Vector2i(-1, -1)  # where to go once the transport drops them off  # rescue_crew, or rescue_carry while carrying the stretcher


func _init() -> void:
	kind = Kind.CREW
	speed = D.CREW_WALK_SPEED


func _make_model() -> Node3D:
	model_name = "rescue_crew"
	return UnitKit.make_rigged(model_name, game.make_mat(Color(0.95, 0.95, 0.95)))


## Walks like the other crews (training); slower with a stretcher, less so once trained.
func _move_speed() -> float:
	return speed * game.career.mult("walk") * (D.STRETCHER_PACE * game.career.mult("stretcher") if carrying else 1.0)


func _setup_extra() -> void:
	refresh_status()


## What the crew is doing, most specific first (see mobile_unit.crew_status).
func crew_status() -> Array:
	if returning:
		return status("home", "status.going_home", BADGE)
	if carrying != null:
		return status("do_carry", "status.carrying_out", BADGE)
	if cutting != null:
		return status("do_cut", "status.cutting_free", BADGE)
	if searching != null:
		return status("rescue", "status.searching", BADGE)
	if not site_job.is_empty():
		return status(site_job[0], site_job[1], BADGE)
	if target_victim != null:
		return status("rescue", "status.saving_victim", BADGE)
	if not beaters.is_empty() and beaters[0].visible:
		return status("t_grass", "status.beating_fire", BADGE)
	if extinguisher != null and extinguisher.visible:
		return status("attack", "status.extinguishing", Icons.agent(D.Agent.CO2))
	if not path.is_empty():
		return status("do_walk", "status.walking", BADGE)
	if _minding_pumps():
		return status("pump", "status.pumping", BADGE)
	var over: Array = game.incident_dir.done_status(cell, BADGE)
	if not over.is_empty():
		return over
	if _ladder_needed():
		return status("ladder", "status.needs_ladder", "mode_rescue")
	return status("clock", "status.standing_by", BADGE)


## Someone close by waits for a ladder truck and none has come for them yet: the crew can only stand by, so
## its picture tells the player what to send.
func _ladder_needed() -> bool:
	for v in game.victims:
		if is_instance_valid(v) and v.needs_ladder() and not v.held \
				and Vector2(v.cell - cell).length() <= D.CREW_JOB_NEAR and not game._rescue_taken(v, self) \
				and not game.transports.any(func(t): return is_instance_valid(t) and t.get("job") != null \
					and (t.job.person == v or t.job.work_victim == v)):
			return true
	return false


## The stretcher team while carrying a victim, the plain crew otherwise.
func _set_crew_model(carry: bool) -> void:
	var want := "rescue_carry" if carry else "rescue_crew"
	if model_name == want:
		return
	model_name = want
	if model:
		model.queue_free()
	model = UnitKit.make_rigged(want, game.make_mat(Color(0.95, 0.95, 0.95)))
	add_child(model)


func display_name() -> String:
	return tr("unit.rescue_crew.name") + (tr("unit.rescue_crew.carrying") if carrying else "")


func order_hint() -> String:
	return tr("hint.rescue_crew")


func enters_scenes() -> bool:
	return true


func passable(c: Vector2i) -> bool:
	var i: int = game.grid.idx(c)
	if game.grid.mat[i] == D.Mat.BUILDING and not _may_enter(game.grid.bld[i]):
		return false
	return game.grid.intensity[i] < (D.CREW_DEATH_HEAT if _flee else D.CREW_MAX_HEAT) and not _vehicle_in_way(c)


## Rescue crews stay out of buildings unless their victim is inside
## (or they are already inside, carrying the victim out).
func _may_enter(b: int) -> bool:
	if b < 0:
		return true
	if game.grid.bld[game.grid.idx(cell)] == b:
		return true
	if target_victim and is_instance_valid(target_victim):
		return game.grid.bld[game.grid.idx(target_victim.cell)] == b
	return false


func can_stand(c: Vector2i) -> bool:
	return game.grid.in_bounds(c) and game.grid.heat(c) < D.CREW_MAX_HEAT


func order_move(c: Vector2i) -> bool:
	if game.grid.station_set.has(c):
		return order_return()  # back to the station
	eager = false
	beating = null
	returning = false
	target_victim = null
	cutting = null
	searching = null
	scene = {}
	if not _may_enter(game.grid.bld[game.grid.idx(c)]):
		game.callout(tr("radio.rescue_crew.only_for_victims"), "let_go", self)
		return false
	if riding != null:
		ride_dest = c
		riding.retarget(c)
		return true
	_stop_boarding()
	if not carrying and _ride_if_far(c):
		ride_dest = c
		return true
	return _path_to({c: true})


func order_rescue(v: Node3D) -> bool:
	if carrying:
		return false
	if v.needs_ladder():
		game.callout(tr("radio.rescue_crew.floor_too_high") % v.storey, "ladder", self)
		return false
	returning = false
	if cutting != v:
		cutting = null
	if searching != v:
		searching = null
	target_victim = v
	if riding != null:
		riding.retarget(v.cell)
		return true
	_stop_boarding()
	if _ride_if_far(v.cell):
		return true
	var ok := _path_to({v.cell: true})
	if ok and path.is_empty():
		_arrived()
	return ok


## Get in parked van v (the player moved the crew onto it).
func order_board(v: Node3D) -> bool:
	if riding != null or carrying:
		return false
	eager = false
	returning = false
	_stop_boarding()
	if not v.call_to_board(self):
		return false
	target_victim = null
	scene = {}
	ride_dest = Vector2i(-1, -1)
	boarding = v
	if not _path_to({v.cell: true}, true):
		path.clear()
	return true


## R: back to the station, by van if it is parked and free, else on foot.
func order_return() -> bool:
	if carrying:
		game.callout(tr("radio.rescue_crew.victim_first"), "rescue", self)
		return false
	if riding != null:
		return riding.order_return()
	eager = false
	_stop_boarding()
	target_victim = null
	searching = null
	scene = {}
	ride_dest = Vector2i(-1, -1)
	if van != null and is_instance_valid(van) and van.call_to_board(self, true):
		returning = true
		boarding = van
		if not _path_to({van.cell: true}, true):
			path.clear()
		game.callout(tr("radio.rescue_crew.home_by_van"), "st_back", self)
		return true
	if _go_to_station():
		game.callout(tr("radio.rescue_crew.walking_home"), "st_back", self)
		return true
	return false


## In a van the player drives to c: head there once out (for victim v, if given).
func ride_to(c: Vector2i, victim: Node3D = null) -> void:
	returning = false
	target_victim = victim
	if victim == null:
		scene = {}
	ride_dest = c


## Walks like any crew, but into and out of buildings only through the door (main.door_step_ok).
## With the way through the door cut off (a door tile too hot), any way in or out, so a
## victim is never left behind for want of a door.
func _route(goals: Dictionary) -> Array[Vector2i]:
	var edge := Callable(game, "door_step_ok")
	var p: Array[Vector2i] = game.grid.bfs_path(cell, goals, passable, edge)
	if p.is_empty():
		_walk_round = false
		p = game.grid.bfs_path(cell, goals, passable, edge)
		_walk_round = true
	if p.is_empty():
		p = super(goals)
	if p.is_empty() and carrying and not _flee and game.grid.is_burning(cell):
		_flee = true  # cut off in the fire with a victim: out through the flames that can still be crossed
		p = super(goals)
		_flee = false
	return p


## Someone within D.CREW_JOB_NEAR tiles this crew can reach and no other crew is going for becomes
## its target, nearest first. False if there is no one.
func find_job() -> bool:
	var near: Array = game.victims.filter(func(v: Node3D) -> bool:
		return is_instance_valid(v) and v.needs_rescue() and not v.needs_ladder() and not v.held \
			and Vector2(v.cell - cell).length() <= D.CREW_JOB_NEAR and not game._rescue_taken(v, self))
	near.sort_custom(func(a: Node3D, b: Node3D) -> bool:
		return Vector2(a.cell - cell).length_squared() < Vector2(b.cell - cell).length_squared())
	for v: Node3D in near:
		target_victim = v  # (lets them into that building)
		if not _route({v.cell: true}).is_empty():
			return true
	target_victim = null
	scene = {}
	return false


## Just switched to rescue, on foot: straight to work if there is any close by.
func start_job() -> void:
	eager = true
	if find_job():
		order_rescue(target_victim)


## Nothing to do, and no site (site_tasks.gd BUSY_META, cat_call.gd, fallen_tree.gd) or burning bin has this crew at work.
func _free() -> bool:
	return not at_home and not returning and site_job.is_empty() and not has_meta(&"site_busy") \
		and not (extinguisher != null and extinguisher.visible)


func _route_goals() -> Dictionary:
	if carrying:
		return game.drop_tiles()
	if target_victim:
		return {target_victim.cell: true}
	return {goal: true}


## The person they go for (someone else at the scene if that one is out already or too high up), the edge
## of the grass fire, or the tile they were sent to, in the order of _on_dismount.
func job_goals() -> Dictionary:
	var active: bool = is_instance_valid(target_victim) and target_victim.is_active()
	if (not active or target_victim.needs_ladder()) and not scene.is_empty():
		var nxt: Node3D = game.next_victim_at(scene, self)
		if nxt != null:
			target_victim = nxt  # (lets them into that building)
			active = true
	if active:
		return {} if target_victim.needs_ladder() else {target_victim.cell: true}
	if is_instance_valid(beating) and beating.burning():
		var s: Vector2i = beating.stand_tile(cell)
		return {s: true} if s.x >= 0 else {}
	return {ride_dest: true} if ride_dest.x >= 0 else {}


## Out of the transport: carry on to the victim, or the tile they were sent to.
func _on_dismount() -> void:
	if target_victim and is_instance_valid(target_victim) and target_victim.is_active():
		if not order_rescue(target_victim) and target_victim.needs_ladder():
			target_victim = null  # too high up: they stand by
			_next_at_scene()
	elif not scene.is_empty() and _next_at_scene():
		return  # the one they came for is out already: someone else there still needs them
	elif beating != null and is_instance_valid(beating) and beating.burning():
		ride_dest = Vector2i(-1, -1)  # dropped off at a grass fire: the edge of the flames has moved on
		var s: Vector2i = beating.stand_tile(cell)
		if s.x >= 0 and s != cell:
			_path_to({s: true}, true)
	elif ride_dest.x >= 0:
		order_move(ride_dest)
	elif returning:
		_go_to_station()  # the ride home fell through: walk


## On to the next person where their victim was. False if there is no one left they can bring out.
func _next_at_scene() -> bool:
	var nxt: Node3D = game.next_victim_at(scene, self) if not scene.is_empty() else null
	return nxt != null and order_rescue(nxt)


func on_sim_tick() -> void:
	super()
	if not alive or is_queued_for_deletion() or riding != null or boarding != null:
		wants_attack = false
		return
	if target_victim and (not is_instance_valid(target_victim) or not target_victim.is_active()):
		target_victim = null
		if not carrying:
			path.clear()
			_next_at_scene()
	var idle: bool = path.is_empty() and carrying == null and target_victim == null and cutting == null \
		and beating == null and _free()
	idle_for = idle_for + game.SIM_TICK if idle else 0.0
	_check_unfought()
	# Retry stalled jobs, follow moving victims.
	if carrying and path.is_empty() and not game.is_drop_tile(cell):
		_path_to(game.drop_tiles(), true)
	elif target_victim and target_victim.cell == cell and path.is_empty():
		_arrived()
	elif target_victim and target_victim.cell != goal:
		if not _path_to({target_victim.cell: true}, true) and game.grid.heat(cell) >= D.CREW_MAX_HEAT:
			_step_clear()  # no way on: out of the flames, and try again from there
	elif not carrying and target_victim == null and cutting == null and path.is_empty() and not at_home:
		if _free() and (eager or idle_for >= D.CREW_SEEK_TIME) and find_job():
			order_rescue(target_victim)
		else:
			_walk_to_grass()
			if path.is_empty() and (game.grid.is_burning(cell) or (_free() and game.tow_room(cell))
					or (beating == null and _free() and game.crew_on(cell, self, false))):
				_step_clear()
	_check_route_ahead()


func _arrived() -> void:
	if _check_home():
		return
	if carrying and not game.is_drop_tile(cell):
		_path_to(game.drop_tiles(), true)  # a vehicle pulled in here meanwhile: find another kerb
		return
	if carrying:
		var v := carrying
		carrying = null
		_set_crew_model(false)
		game.on_victim_out(v)
		# More people at the same crash or building: straight back in for the next one.
		if _next_at_scene():
			game.callout(tr("radio.crew.next_person"), "rescue", self)
		else:
			scene = {}
		return
	if cutting or searching:
		return  # still cutting them free or searching the building (see _idle)
	if target_victim and is_instance_valid(target_victim) and target_victim.is_active() and target_victim.cell == cell:
		if target_victim.pinned > 0.0:
			cutting = target_victim
			game.callout(tr("radio.crew.cutting_free") % int(ceil(target_victim.pinned)), "do_cut", self)
			return
		if game.grid.bld[game.grid.idx(cell)] >= 0 and searched != target_victim:
			searching = target_victim  # inside: find them first
			search_left = D.RESCUE_SEARCH_TIME
			return
		searched = null
		carrying = target_victim
		scene = game.victim_scene(carrying)
		target_victim = null
		_set_crew_model(true)
		carrying.pick_up(self)
		game.callout(tr("radio.crew.stretcher"), "do_carry", self)
		if not _path_to(game.drop_tiles()):
			game.callout(tr("radio.crew.boxed_in"), "let_go", self, null, true,
				func() -> bool: return carrying == null or not path.is_empty())


## Cutting a victim free from a wreck: work on the spot until they come loose, then lift them out.
## Searching a building: once the search time is up, they have found the victim and lift them.
## With nothing else to do, a burning bin in reach gets the extinguisher.
func _idle(delta: float) -> void:
	if searching != null:
		if not is_instance_valid(searching) or not searching.is_active() or searching.cell != cell or target_victim != searching:
			searching = null
			return
		search_left -= delta
		if search_left <= 0.0:
			searched = searching
			searching = null
			_arrived()
		return
	if cutting == null:
		if carrying == null and target_victim == null and not _beat(delta):
			_extinguish(delta)
		return
	if not is_instance_valid(cutting) or not cutting.is_active() or cutting.cell != cell:
		cutting = null
		return
	cutting.pinned -= delta
	if cutting.pinned <= 0.0:
		target_victim = cutting
		cutting = null
		_arrived()


## A burning bin within D.EXTINGUISHER_RANGE tiles: aim the extinguisher at it, else put it away.
func _extinguish(delta: float) -> void:
	var f := _bin_in_reach()
	if f == null:
		if extinguisher and extinguisher.visible:
			extinguisher.visible = false
		return
	_face(f.position)
	if extinguisher == null:
		extinguisher = MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.07
		cyl.bottom_radius = 0.07
		cyl.height = 0.3
		cyl.radial_segments = 8
		extinguisher.mesh = cyl
		extinguisher.material_override = game.make_mat(Color(0.85, 0.08, 0.06))
		extinguisher.position = Vector3(0.12, 0.5, -0.22)  # held in front at hip height
		add_child(extinguisher)
		ext_fx = game.make_spray_fx(self, D.Agent.CO2)
	extinguisher.visible = true
	var nozzle: Vector3 = to_global(Vector3(0.12, 0.62, -0.35))
	if ext_fx:
		ext_fx.aim(nozzle, f.top())
	game.spray(nozzle, f.tile, D.Agent.CO2, D.EXTINGUISHER_FLOW * delta)


## Sent to a grass fire, or idle near one: the grass fire to work on (null if none burns).
func _grass_job() -> Node3D:
	if beating != null and (not is_instance_valid(beating) or not beating.burning()):
		beating = null
	if beating == null and not returning:
		for f in game.grass_fires:
			if not f.burning():
				continue
			for c in f.burning_tiles():
				if Vector2(c - cell).length() <= D.GRASS_CREW_NEAR:
					beating = f
					break
			if beating != null:
				break
	return beating


## Grass fire job, nothing burning in beater reach: walk to the next spot along the fire's edge.
func _walk_to_grass() -> void:
	var f := _grass_job()
	if f == null or (f.beat_target(cell).x >= 0 and not game.grid.is_burning(cell)):
		return
	var tries := 0
	for s: Vector2i in f.stand_tiles(cell):
		if s == cell or tries >= 6:
			return
		tries += 1
		if _path_to({s: true}, true):
			return  # (the next best when this one is cut off by the flames)


## Beat out the burning grass next to them (the two rescuers each a tile, the front first); false (beaters
## put away) when there is none in reach.
func _beat(delta: float) -> bool:
	var f := _grass_job()
	var ts: Array[Vector2i] = []
	if f != null:
		ts.assign(f.beat_targets(cell))
	if ts.is_empty():
		for b in beaters:
			b.visible = false
		return false
	if beaters.is_empty():
		var mat: Material = game.make_mat(Color(0.2, 0.2, 0.2))
		for x in [-0.24, 0.24]:
			var bt: Node3D = UnitKit.make("fire_beater", mat)
			bt.position = Vector3(x + 0.08, 0.9, -0.1)  # held in both hands at chest height
			add_child(bt)
			beaters.append(bt)
	_face(game.cell_to_world(ts[0]))
	_beat_t += delta
	for k in beaters.size():
		var b: Node3D = beaters[k]
		b.visible = true
		b.rotation = Vector3(-0.5 - 0.45 * (0.5 + 0.5 * sin(_beat_t * 7.0 + k * PI)), 0.0, 0.0)  # flap up, slap down
	for k in mini(2, ts.size()):  # each of the two beats a tile of their own
		game.spray(global_position + Vector3(0.0, 0.3, 0.0), ts[k], D.Agent.WATER, D.GRASS_BEATER_FLOW * delta, false)
	return true


## Idle with a burning building close by that nobody fights: only the player can switch the crew to attack,
## so it asks for that once, until it is switched, has something to do or the fire is taken care of.
func _check_unfought() -> void:
	var was := wants_attack
	wants_attack = idle_for >= D.CREW_SEEK_TIME and van != null and is_instance_valid(van) and _unfought_fire()
	if wants_attack and not was:
		if game.mission_time - _asked < ASK_AGAIN:
			wants_attack = false
			return
		_asked = game.mission_time
		game.callout(tr("radio.rescue_crew.switch_to_attack"), "attack", self, null, false,
			func() -> bool: return not alive or not wants_attack)  # (switched: another crew takes its place)


## A building burns within D.CREW_JOB_NEAR tiles, as near as an attack crew takes on a fire by itself, and no
## hose is at it or on its way.
func _unfought_fire() -> bool:
	var g = game.grid
	for y in range(cell.y - D.CREW_JOB_NEAR, cell.y + D.CREW_JOB_NEAR + 1):
		for x in range(cell.x - D.CREW_JOB_NEAR, cell.x + D.CREW_JOB_NEAR + 1):
			var c := Vector2i(x, y)
			if g.in_bounds(c) and g.bld[g.idx(c)] >= 0 and g.is_burning(c) \
					and Vector2(c - cell).length() <= D.CREW_JOB_NEAR:
				return not _hose_near(c)
	return false


## An engine, an attack crew or a ladder truck in attack mode stands near tile c or is heading there.
func _hose_near(c: Vector2i) -> bool:
	for u in game.units + game.crews + game.transports:
		if not is_instance_valid(u) or not u.alive or u.at_home or u.returning or u.kind == Kind.CREW:
			continue
		if u.kind == Kind.TRANSPORT and (u.ladder == null or u.ladder.mode != u.ladder.Mode.ATTACK):
			continue
		var by: Node3D = u if u.riding == null or not is_instance_valid(u.riding) else u.riding
		var to: Vector2i = by.cell if by.path.is_empty() else by.path.back()
		if Vector2(to - c).length() <= HELP_NEAR:
			return true
	return false


## The nearest burning bin in the extinguisher's reach, or null.
func _bin_in_reach() -> Node3D:
	for f in game.bin_fires:
		if is_instance_valid(f) and f.burning() and Vector2(f.tile - cell).length() <= D.EXTINGUISHER_RANGE:
			return f
	return null


func die() -> void:
	if carrying and is_instance_valid(carrying):
		game.on_victim_lost(carrying, tr("radio.victim_lost.with_crew"))
	carrying = null
	super()
