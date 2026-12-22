extends "res://scripts/units/fire_engine.gd"
## Horse carriage with a manual pump (about 1898): a fire engine drawn by two horses. It has no tank and
## no deck gun and carries water only. How it differs from the other engines:
##   - Off the road is as good as on it: it cuts across parks, grass and yards (_offroad_path), which also
##     takes it round fallen trees, wrecks and queues. It keeps off trees and out of ponds.
##   - The horses are shy of flames: it parks at least SHY_TILES tiles from them, and its hand line is
##     longer to make up for it.
##   - Two crews of two. The rear crew rides on steps at the back: it lays the supply line on foot, then
##     takes the nozzle. The bench crew works the pump, one man at each end of the rear handle
##     (hand_pump.gd; the player can help them, pump_game.gd).

const HorseTeam = preload("res://scripts/units/horse_team.gd")
const HandPump = preload("res://scripts/units/hand_pump.gd")

const Synth = preload("res://scripts/audio/synth.gd")

const PUMP_AT := Vector3(0.0, 0.92, 1.66)    # pivot of the pump's beam (make_units_kit.py HC_PUMP)
const PUMPER_AT := Vector3(0.78, 0.0, 2.22)  # beside the rear handle, facing it; the other man mirrored
const WALK_BOX := Rect2(-1.15, -1.2, 2.3, 4.6)  # x, z: horses, carriage and pumpers; crews walk round it
const DOOR_AT := Vector3(0.0, 0.0, 3.5)          # behind the rear steps: where the rear crew gets off and on
const PUMP_ROCK := 0.24                      # radians the beam rocks each way
const SHY_TILES := 3
const NERVOUS_TILES := 5                     # flames this near make the horses toss their heads
const SHY_HEAT := 0.15                       # flames smaller than this do not bother the horses
const PARK_SEARCH := 12                      # tiles round the order in which it looks for a place to stand
const SUPPLY_TRIES := 40                     # places checked for water in hose reach
const TURN_COST := 3                         # off-road route: a turn costs as much as this many tiles
const TYRE_CLEAR := 0.012                    # u above the ground, so the thin tyres show on dark asphalt
const FLOOR_CLEAR := 0.034                   # ... and on the station's floor with the stable's straw
const RISE_RATE := 0.1                       # u/s from one to the other
const CALL_GAP := Vector2(30.0, 80.0)        # seconds between two sounds of the horses
const CALLS := {"snort_a": 3.0, "snort_b": 3.0, "nicker": 2.5, "whinny": 1.0}          # sound -> how often
const CALLS_NERVOUS := {"snort_a": 2.0, "snort_b": 2.0, "whinny": 3.0}   # ... with flames close
const HOOF_GAP_MS := 22                      # hoofbeats closer together than this count as one
const HEAD_TURN := 8.0                       # u: people on the pavement this near stop and look

var pump := HandPump.new()
var team: Node3D = null
var beam: Node3D = null
var riders: Node3D = null    # the bench crew
var rear_riders: Node3D = null   # the crew on the rear steps
var pumpers: Array[Node3D] = []  # the bench crew at the pump, right and left
var nervous := false         # flames within NERVOUS_TILES
var _call_left := randf_range(CALL_GAP.x * 0.3, CALL_GAP.y)
var _paved: AudioStreamPlayer3D = null   # hoofbeats on roads and paving ...
var _soft: AudioStreamPlayer3D = null    # ... and on grass; both null while sound is off
var _hoof_ms := 0
var _brave := false          # no way round trees and flames: take the direct one
var _shy_said := -100.0
var _last_at := Vector3.INF


func _init() -> void:
	super()
	vtype = "engine_horse"


func _setup_extra() -> void:
	super()
	team = HorseTeam.new()
	model.add_child(team)
	if game.audio and game.audio.enabled:
		_paved = game.audio.make_strikes(team, Synth.HOOF_PAVED)
		_soft = game.audio.make_strikes(team, Synth.HOOF_SOFT)
		team.hoof_down.connect(_on_hoof_down)
		for n in CALLS:
			Synth.make(n)  # rendered now, not in the middle of a drive
	beam = UnitKit.make("engine_horse_pump", game.make_mat(D.GEAR_COLOR))
	beam.position = PUMP_AT
	model.add_child(beam)
	riders = UnitKit.make("engine_horse_crew", game.make_mat(D.GEAR_COLOR))
	model.add_child(riders)
	rear_riders = UnitKit.make("engine_horse_rear", game.make_mat(D.GEAR_COLOR))
	model.add_child(rear_riders)
	for s: float in [1.0, -1.0]:
		var man := UnitKit.make_rigged("ladder_hand", game.make_mat(D.GEAR_COLOR))
		man.position = PUMPER_AT * Vector3(s, 1.0, 1.0)
		man.rotation.y = PI * 0.5 * s
		model.add_child(man)
		pumpers.append(man)
	motion.raised = FLOOR_CLEAR if at_home else TYRE_CLEAR
	sync_reel()


# ---------------------------------------------------------------- crew

func one_team() -> bool:
	return true


func lays_on_foot() -> bool:
	return true


func layer_model() -> String:
	return "attack_crew"


## The rear crew takes the nozzle once the supply line is charged.
func crews_ready() -> bool:
	return run == Run.NONE and wet


func hand_reach() -> int:
	return int(stat("hand_hose"))


func hand_flow() -> float:
	return pump.flow()


func hand_range() -> float:
	return pump.reach()


func say_laying(tiles: int) -> void:
	game.callout(tr("radio.horse.laying") % [tiles, _supply_name()])


func own_text(id: String) -> String:
	return id + ".horse"


func crew_door() -> Vector3:
	return _on_ground(DOOR_AT)


func keep_out(p: Vector3) -> Vector3:
	var q := _on_plan(p)
	return p if not WALK_BOX.has_point(q) else _on_ground(Vector3(_to_edge(q).x, 0.0, _to_edge(q).y))


## Past one corner of WALK_BOX or two neighbouring ones, whichever is shorter.
func way_round(a: Vector3, b: Vector3) -> PackedVector3Array:
	var out := PackedVector3Array()
	var p := _on_plan(a)
	var q := _on_plan(b)
	if WALK_BOX.grow(-0.02).has_point(p):
		p = _to_edge(p)
		out.append(_on_ground(Vector3(p.x, 0.0, p.y)))
	if WALK_BOX.grow(-0.02).has_point(q):
		q = _to_edge(q)
	if not _crosses(p, q):
		return out
	var e := WALK_BOX.end
	var o := WALK_BOX.position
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


## World point to the carriage's plan (x, z) and back to the ground.
func _on_plan(p: Vector3) -> Vector2:
	var q: Vector3 = model.global_transform.affine_inverse() * p
	return Vector2(q.x, q.z)


func _on_ground(p: Vector3) -> Vector3:
	var w: Vector3 = model.global_transform * p
	return Vector3(w.x, 0.0, w.z)


## The nearest point on the edge of WALK_BOX to p inside it.
static func _to_edge(p: Vector2) -> Vector2:
	var e := WALK_BOX.end
	var o := WALK_BOX.position
	var gaps := [p.x - o.x, e.x - p.x, p.y - o.y, e.y - p.y]
	match gaps.find(gaps.min()):
		0: return Vector2(o.x, p.y)
		1: return Vector2(e.x, p.y)
		2: return Vector2(p.x, o.y)
	return Vector2(p.x, e.y)


## Whether the straight line from a to b leads through WALK_BOX (touching its edge does not count).
static func _crosses(a: Vector2, b: Vector2) -> bool:
	var box := WALK_BOX.grow(-0.02)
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


## The crew laying the line starts and ends at the rear steps.
func _lay_spot(k: int) -> Vector3:
	return crew_door() if k == 0 else keep_out(super(k))


## Water only.
func carries(a: int) -> bool:
	return a == D.Agent.WATER


func set_agent(_a: int) -> void:
	if spray_fx == null:
		super(D.Agent.WATER)


func cycle_agent() -> void:
	game.callout(tr("radio.horse.water_only"))


func order_hint() -> String:
	return tr("hint.horse")


## The nozzle is sending water at a fire, so the pump is being worked.
func pumping() -> bool:
	return alive and wet and path.is_empty() and run == Run.NONE and _attack_ok() and attack.is_out() \
		and attack.path.is_empty() and attack.target.x >= 0


## The player's pump button: a hand_pump.gd Stroke.
func pump_stroke() -> int:
	if not pumping() or not game.is_playing():
		return HandPump.Stroke.NONE
	var r := pump.press()
	if game.audio and r != HandPump.Stroke.NONE:
		game.audio.play_at("pump_good" if r == HandPump.Stroke.GOOD else "pump_miss", global_position, -4.0)
	return r


func _idle(delta: float) -> void:
	super(delta)
	pump.step(delta, pumping())


# ---------------------------------------------------------------- looks

func sync_reel() -> void:
	super()
	if pumpers.is_empty():
		return
	var at_pump := crews_out()
	riders.visible = not at_pump
	for man in pumpers:
		man.visible = at_pump
	rear_riders.visible = not (_any_attack_out() or run == Run.CREW_LAYING or (run == Run.PACKING and rolling))


func _frame() -> void:
	super()
	var dt := get_process_delta_time()
	var at := Vector3(position.x, 0.0, position.z)
	var speed := 0.0
	if _last_at != Vector3.INF and dt > 0.0:
		var moved := at - _last_at
		if moved.length() < game.tile_size:
			speed = moved.length() / dt * (-1.0 if backing == 2 else 1.0)
	_last_at = at
	team.step(dt, speed, motion.steer, nervous)
	_calls(dt)
	motion.raised = move_toward(motion.raised, FLOOR_CLEAR if game.grid.station_set.has(cell) else TYRE_CLEAR, RISE_RATE * dt)
	var working := pumping()
	var s := pump.marker if working else 0.0
	beam.rotation.x = lerpf(beam.rotation.x, PUMP_ROCK * s, 1.0 - exp(-20.0 * dt))
	if pumpers[0].visible:
		var ph := asin(clampf(beam.rotation.x / PUMP_ROCK, -1.0, 1.0))
		for man in pumpers:
			_pose_pumper(man, ph)


## A pumper's "pump" cycle is held at the phase that puts his hands where the handle is.
func _pose_pumper(man: Node3D, ph: float) -> void:
	var ap := man.get_node("Anim") as AnimationPlayer
	ap.play("pump", 0.0)  # no blend: it would never finish while the cycle is held
	ap.speed_scale = 0.0
	ap.seek(fposmod(ph / TAU, 1.0) * ap.current_animation_length, true)


func _on_hoof_down() -> void:
	var now := Time.get_ticks_msec()
	if not game.is_playing() or now - _hoof_ms < HOOF_GAP_MS:
		return
	_hoof_ms = now
	var hard: bool = game.grid.is_street(cell) or game.grid.station_set.has(cell)
	var p := _paved if hard else _soft
	p.volume_db = -1.0 if hard else -7.0
	p.play()


## Now and then one of the horses snorts, nickers or whinnies; indoors softly.
func _calls(dt: float) -> void:
	if not game.is_playing() or game.audio == null:
		return
	_call_left -= dt
	if _call_left > 0.0:
		return
	_call_left = randf_range(CALL_GAP.x, CALL_GAP.y)
	var odds: Dictionary = CALLS_NERVOUS if nervous else CALLS
	var pick := randf() * float(odds.values().reduce(func(a, b): return a + b))
	for n in odds:
		pick -= odds[n]
		if pick <= 0.0:
			game.audio.play_at(n, team.global_position, -16.0 if at_home else -7.0, randf_range(0.92, 1.08))
			return


## On its way to a call at a gallop: people stop and look.
func turns_heads() -> bool:
	return alive and light_bar != null and light_bar.active and not path.is_empty()


# ---------------------------------------------------------------- where it goes

func on_sim_tick() -> void:
	super()
	nervous = not at_home and _flames_near(cell, NERVOUS_TILES)


func _flames_near(c: Vector2i, tiles: int) -> bool:
	var g = game.grid
	for y in range(maxi(c.y - tiles + 1, 0), mini(c.y + tiles, g.h)):
		for x in range(maxi(c.x - tiles + 1, 0), mini(c.x + tiles, g.w)):
			if g.intensity[y * g.w + x] >= SHY_HEAT:
				return true
	return false


func _in_water(c: Vector2i) -> bool:
	return game.grid.lake_set.has(c) or int(game.grid.water_at.get(c, D.Src.HYDRANT)) != D.Src.HYDRANT


func _tree_on(c: Vector2i) -> bool:
	return game.vegetation != null and is_instance_valid(game.vegetation) and game.vegetation.trees.has(c)


func passable(c: Vector2i) -> bool:
	if not super(c) or _in_water(c):
		return false
	return _brave or not (_tree_on(c) or _flames_near(c, 2))


func _park_ok(n: Vector2i) -> bool:
	return super(n) and not _in_water(n) and not _tree_on(n) and not game.grid.blocked_set.has(n) \
		and not _flames_near(n, SHY_TILES)


func order_move(c: Vector2i) -> bool:
	if not game.grid.in_bounds(c) or game.grid.station_set.has(c) or backing > 0:
		return super(c)
	var spot := _pick_park(c)
	if spot.x < 0:
		game.callout(tr("radio.engine.no_room"))
		return false
	_brave = false
	if game.grid.bfs_path(cell, {spot: true}, passable).is_empty():
		_brave = true
	if _flames_near(c, SHY_TILES) and game.mission_time - _shy_said > 15.0:
		_shy_said = game.mission_time
		game.callout(tr("radio.horse.shy"))
	return super(spot)


## Where to stand for an order to tile c (or the building there): the nearest place that suits the
## horses, has water in hose reach and, with a fire there, the fire in reach of the hand line.
## Without such a place, the nearest one the horses accept; (-1, -1) if there is none.
func _pick_park(c: Vector2i) -> Vector2i:
	var g = game.grid
	var b: int = g.bld[g.idx(c)]
	var fires: Array[Vector2i] = []
	for i in g.intensity.size():
		if g.intensity[i] > 0.0:
			var f: Vector2i = g.cell_of(i)
			if (b >= 0 and g.bld[i] == b) or maxi(absi(f.x - c.x), absi(f.y - c.y)) <= D.ATTACK_HOSE_REACH:
				fires.append(f)
	var near: Array[Vector2i] = []
	for y in range(maxi(c.y - PARK_SEARCH, 0), mini(c.y + PARK_SEARCH + 1, g.h)):
		for x in range(maxi(c.x - PARK_SEARCH, 0), mini(c.x + PARK_SEARCH + 1, g.w)):
			near.append(Vector2i(x, y))
	near.sort_custom(func(p: Vector2i, q: Vector2i) -> bool: return (p - c).length_squared() < (q - c).length_squared())
	var fallback := Vector2i(-1, -1)
	var tries := 0
	for n in near:
		if not _park_ok(n) or not game.park_clear(n, self):
			continue
		if fallback.x < 0:
			fallback = n
			if fires.is_empty():
				return n
		if not fires.any(func(f: Vector2i) -> bool: return absi(f.x - n.x) + absi(f.y - n.y) <= hand_reach() + 1):
			continue
		tries += 1
		if tries > SUPPLY_TRIES:
			break
		if not game.find_supply(n, self, true).is_empty():
			return n
	return fallback


func _route(goals: Dictionary) -> Array[Vector2i]:
	var p := _offroad_path(goals, passable)
	if p.is_empty() and not _brave:
		_brave = true
		p = _offroad_path(goals, passable)
	return p


## A way round whatever holds it up (main._route_around): over the grass as well.
func detour(dest: Vector2i, ok: Callable) -> Array[Vector2i]:
	return _offroad_path({dest: true}, ok)


## Cheapest way to a goal (same contract as fire_grid.road_path): grass costs the same as road, driving
## against a lane more, and every turn TURN_COST, so it crosses a park in long straight runs.
func _offroad_path(goals: Dictionary, ok: Callable) -> Array[Vector2i]:
	var g = game.grid
	var path_out: Array[Vector2i] = []
	if goals.has(cell):
		path_out.append(cell)
		return path_out
	var wrong_way := may_go_wrong_way()
	var start: int = g.idx(cell) * 5 + 4  # state: tile * 5 + direction it was entered in (4: none yet)
	var dist := {start: 0}
	var prev := {}
	var open_at := {}  # tile -> ok(tile), asked once
	var buckets: Array = [[start]]
	var d := 0
	while d < buckets.size():
		var bucket: Array = buckets[d]
		var k := 0
		while k < bucket.size():
			var s: int = bucket[k]
			k += 1
			if dist[s] != d:
				continue
			var c: Vector2i = g.cell_of(s / 5)
			if goals.has(c):
				while s != start:
					path_out.push_front(g.cell_of(s / 5))
					s = prev[s]
				path_out.push_front(cell)
				return path_out
			for di in g.DIRS.size():
				var n: Vector2i = c + g.DIRS[di]
				if not g.in_bounds(n) or not g.step_ok(c, n) or not g.park_step_ok(c, n) or g.island_set.has(n):
					continue
				if not goals.has(n):
					if not open_at.has(n):
						open_at[n] = not g.blocked_set.has(n) and ok.call(n)
					if not open_at[n]:
						continue
				var nd := d + 1
				if g.is_street(n):
					if g.against_one_way(c, n):
						nd += D.ONE_WAY_RUSH_COST if wrong_way else D.YARD_DRIVE_COST
					elif g.wrong_lane(n, g.DIRS[di]) or g.crosses_centre(c, n):
						nd += 1
				if s % 5 != 4 and s % 5 != di:
					nd += TURN_COST
				var ns: int = g.idx(n) * 5 + di
				if dist.has(ns) and dist[ns] <= nd:
					continue
				dist[ns] = nd
				prev[ns] = s
				while buckets.size() <= nd:
					buckets.append([])
				buckets[nd].append(ns)
		d += 1
	return path_out
