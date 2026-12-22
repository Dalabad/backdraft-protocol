extends SceneTree
## Pictures for the GitHub page: stages real shifts and saves screenshots, or the frames of the
## README's animation, to the folder given after "--" (a Windows path). English, high quality, HUD hidden
## except in "play". Uses a scratch save folder (user://_promo_shot_<scene>), never the player's saves.
##   Godot --audio-driver Dummy --path . -s res://tools/promo_shot.gd -- <out dir> <scene>
## Scenes: night, crash, storm, station, play. "alarm" saves the animation's frames (a_*, b_*, c_*);
## run it with --fixed-fps 30, so the game time between two frames is always the same. docs/media/alarm.webp is those frames, a to c, at 15 a second and 960 pixels wide:
##   ffmpeg -framerate 15 -i %04d.png -vf scale=960:-1:flags=lanczos -c:v libwebp_anim -q:v 60 -loop 0 alarm.webp
const D = preload("res://scripts/core/game_data.gd")
const WreckScript = preload("res://scripts/world/wreck.gd")
const Autopilot = preload("res://scripts/core/autopilot.gd")

const SEED := 42
const SPACING := 4  # vehicles at a scene park at least this many tiles apart, so each one reads by itself
const FRAME_EVERY := 2  # save every 2nd frame: 15 pictures a second at --fixed-fps 30
## The two vehicles every player starts with, several of each.
const FLEET: Array[String] = ["engine", "carrier", "engine", "carrier", "engine"]

var game: Node
var out := ""
var save_dir := ""  # one per scene, so scenes can render at the same time


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0]
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	_run.call_deferred(args[1] if args.size() > 1 else "night")


func _run(scene: String) -> void:
	save_dir = "user://_promo_shot_" + scene
	_setup()
	await _frames(3)
	root.size = Vector2i(1600, 900)
	match scene:
		"night": await _night()
		"crash": await _crash()
		"storm": await _storm()
		"station": await _station()
		"play": await _play()
		"alarm": await _alarm()
		_: print("SHOT unknown scene ", scene)
	print("SHOT done ", scene)
	quit()


# ---------------------------------------------------------------- staging

## A career with everything unlocked, kept in the scratch folder.
func _setup() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(save_dir))
	game.saves.dir = save_dir
	game.saves.active = 1
	game.career.load_slot()
	game.career.lifetime = 100
	game.career.nodes.clear()
	for t in D.TREES:
		for nd in t.nodes:
			game.career.nodes.append(nd.id)
	game.settings.values.merge({"language": "en", "quality": 3, "fullscreen": false, "labels": false,
		"arrows": false, "read_aloud": false, "ui_size": 1}, true)
	game.settings.apply()
	game._rebuild_hud(false)


## A shift with the given vehicles in the bays, no alarms and nothing burning.
func _shift(tod: int, fleet: Array[String], hud := false) -> void:
	game.station_vehicles.assign(fleet)
	game.bank = 1250
	game.district = "elm"
	game.endless = false
	game.set_time_of_day(tod, false)
	game.start_mission(1, SEED)
	game.schedule = [{"t": 99999.0, "kind": "flareup"}]
	game.heli_left = 99999.0
	for i in game.grid.intensity.size():
		game.grid.intensity[i] = 0.0
	for v in game.victims.duplicate():
		game.victims.erase(v)
		v.queue_free()
	game.hud.visible = hud
	game.hover_mesh.layers = 0  # no tile marker under the mouse
	game.manual_step = true
	_step(4.0)


func _step(secs: float) -> void:
	for i in int(secs / 0.05):
		game.step(0.05)


func _until(cond: Callable, max_s: float) -> bool:
	var t := 0.0
	while t < max_s and not cond.call():
		game.step(0.05)
		t += 0.05
	return cond.call()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


## Let the game run by itself for n frames: particles, streams and lights fill in.
func _live(n: int) -> void:
	game.visuals_dirty = true
	game.manual_step = false
	await _frames(n)
	game.manual_step = true


func _look(at: Vector3, zoom: float, yaw := 45.0) -> void:
	game.camera.rotation.y = deg_to_rad(yaw)
	game.cam_zoom = zoom
	game.view.apply_zoom()
	game.focus_camera(at)


func _save(name: String) -> void:
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))
	print("SHOT ", name)


## The same moment from several sides: angles is [[yaw, zoom], ...].
func _angles(name: String, at: Vector3, angles: Array) -> void:
	for k in angles.size():
		_look(at, angles[k][1], angles[k][0])
		await _live(12)
		_save("%s_%d" % [name, k + 1])


## The building nearest `dist` tiles from the station with at least `size` tiles.
func _building(size: int, dist: float, hazard: int) -> int:
	var g = game.grid
	var best := -1
	var best_score := INF
	for b in g.building_names.size():
		var tl: Array = g.building_tiles[b]
		if tl.size() < size or g.building_hazard[b] != hazard:
			continue
		var d: float = absf(Vector2(tl[0] - game.station_gate()).length() - dist)
		if d < best_score:
			best_score = d
			best = b
	return best


func _centre(b: int) -> Vector3:
	var sum := Vector3.ZERO
	for c in game.grid.building_tiles[b]:
		sum += game.cell_to_world(c)
	return sum / game.grid.building_tiles[b].size()


func _centre_cell(b: int) -> Vector2i:
	return Autopilot._engine_spot(game, game.grid.building_tiles[b])


func _burn(b: int, heat: float) -> void:
	for c in game.grid.building_tiles[b]:
		game.grid.ignite(c, -1, heat, true, false, true)
	game.visuals_dirty = true


func _bay(k: int) -> Node3D:
	return game.station_mgr.bay_vehicle(k)


## Every tile within SPACING tiles of c: no other vehicle parks there.
func _around(c: Vector2i) -> Array:
	var tiles: Array = []
	for y in range(-SPACING, SPACING + 1):
		for x in range(-SPACING, SPACING + 1):
			tiles.append(c + Vector2i(x, y))
	return tiles


## Every tile that is not a street: vehicles at a fire park on the road, never on the grass.
func _off_road() -> Array:
	var tiles: Array = []
	for i in game.grid.mat.size():
		var c: Vector2i = game.grid.cell_of(i)
		if not game.grid.is_street(c):
			tiles.append(c)
	return tiles


## Every engine to building b, each to its own spot on the road, SPACING apart.
func _send_engines(b: int) -> Array:
	var used := _off_road()
	var sent: Array = []
	for u in game.units:
		if u.kind != u.Kind.ENGINE or not u.at_home:
			continue
		var spot: Vector2i = Autopilot._engine_spot(game, game.grid.building_tiles[b], used)
		if spot.x < 0:
			break
		u.set_agent(Autopilot._site_agent(game, game.grid.building_tiles[b]))
		if u.order_move(spot):
			used.append_array(_around(u.park))
			sent.append(u)
	return sent


## Until every engine in `list` stands at its spot, the fire held at `heat` meanwhile.
func _arrive(list: Array, b: int, heat: float) -> void:
	_until(func():
		_burn(b, heat)
		return list.all(func(u): return u.path.is_empty()), 120.0)


## Until every engine in `list` has its supply line connected and a full tank, building b kept burning.
func _hook_up(list: Array, b: int) -> void:
	var ok := _until(func():
		_burn(b, 1.0)
		return list.all(func(u): return u.supply != null), 90.0)
	for u in list:
		u.tank = u.tank_max()
	print("SHOT hooked up ", ok)


# ---------------------------------------------------------------- pictures

## An apartment block ablaze at night, three engines at work.
func _night() -> void:
	_shift(2, FLEET)
	var b := _building(8, 14.0, D.Fire.NORMAL)
	_burn(b, 0.9)
	var sent := _send_engines(b)
	_arrive(sent, b, 0.9)
	_hook_up(sent, b)
	for k in 4:
		_burn(b, 1.0)
		_look(_centre(b), 17.0, 45.0 + 90.0 * k)
		await _live(45)
		for i in 4:  # a few moments, so the beacons are caught lit
			await _live(5)
			_save("night_%d_%d" % [k + 1, i])


## Two road tiles for a crash of two cars, the pair with the fewest buildings around it.
func _crash_tiles() -> Array[Vector2i]:
	var g = game.grid
	var best: Array[Vector2i] = []
	var best_n := 999
	for i in g.mat.size():
		var c: Vector2i = g.cell_of(i)
		if not game.incident_dir._crash_ok(c):
			continue
		var n: Vector2i = c + game.traffic.lane_dir(c)
		if not game.incident_dir._crash_ok(n):
			continue
		var walls := 0
		for t in _around(c):
			if g.in_bounds(t) and g.mat[g.idx(t)] == D.Mat.BUILDING:
				walls += 1
		if walls < best_n:
			best_n = walls
			best = [c, n]
	return best


## Two crashed cars: a crew cuts people free, an engine foams the fuel, traffic waits.
func _crash() -> void:
	_shift(0, FLEET)
	var w := WreckScript.new()
	game.world.add_child(w)
	w.setup(game, _crash_tiles(), 3, false)
	game.accidents.append(w)
	var van := _bay(1)
	van.order_move(w.victims[0].cell, w.victims[0])
	var used: Array = _around(van.path.back())
	for bay in [0, 2]:
		var e := _bay(bay)
		e.set_agent(D.Agent.FOAM)
		e.order_move(Autopilot._engine_spot(game, w.tiles, used))
		used.append_array(_around(e.park))
	_until(func(): return [van, _bay(0), _bay(2)].all(func(v): return not v.at_home and v.path.is_empty()), 60.0)
	_step(2.5)
	var at: Vector3 = w.centre()
	for k in 2:
		print("SHOT crash: ", w.st if is_instance_valid(w) else -1, " tiles ", w.tiles if is_instance_valid(w) else [], " trapped ", w.trapped_left() if is_instance_valid(w) else -1, " van ", van.cell, " engines ", _bay(0).cell, _bay(2).cell)
		await _angles("crash_t%d" % k, at, [[45.0, 12.0], [60.0, 12.0], [30.0, 13.0], [225.0, 12.0]])
		_step(3.0)


## Rain and lightning over the town, engines out at a fire.
func _storm() -> void:
	_shift(0, FLEET)
	var b := _building(6, 12.0, D.Fire.NORMAL)
	_burn(b, 0.8)
	var sent := _send_engines(b)
	_arrive(sent, b, 0.8)
	game.manual_step = false  # rain and bolts are only built for a running game
	game.incident_dir.storm()
	game.manual_step = true
	var s: Node3D = game.storm
	s.skip_ramp()
	s.next_call = 99999.0
	game.clouds.set_cover(1.0, 0.0)
	_burn(b, 0.9)
	_step(2.0)
	game.clouds.wet = 1.0
	var k := 0
	for view in [[45.0, 26.0], [135.0, 26.0], [225.0, 26.0], [315.0, 26.0]]:
		k += 1
		_look(_centre(b), view[1], view[0])
		_burn(b, 0.9)
		await _live(40)
		var back: Vector3 = game.camera.global_basis.z
		var side: Vector3 = game.camera.global_basis.x
		s.strike(_centre(b) + side * 13.0 - Vector3(back.x, 0, back.z).normalized() * 3.0 + Vector3(0, 5, 0))
		s._bolts.back()[2] = -0.4  # it is lit until 0.08 s old: a slow frame would step past that
		s._flash = 0.25  # the full flash washes the picture out
		await _live(2)
		_save("storm_%d" % k)


## The grown station with its decoration: an engine and a carrier roll out of their bays.
func _station() -> void:
	for style in ["today", "old_brick"]:
		game.career.style = style
		_shift(0, FLEET)
		var b := _building(6, 14.0, D.Fire.NORMAL)
		_burn(b, 0.5)
		_step(6.0)
		for bay in [0, 3]:
			_bay(bay).order_move(_centre_cell(b))
		for k in 3:
			for bay in 5:
				game.station.want_door(bay)
			_step(1.2)
			await _angles("station_%s_%d" % [style, k], game.station.bay_center(2) + Vector3(5, 0, 0), [[45.0, 13.0], [75.0, 13.0], [110.0, 13.0]])


## A shift as the player sees it: HUD on, an engine picked, two incidents open.
func _play() -> void:
	game.settings.values.labels = true
	game.settings.values.arrows = true
	_shift(0, FLEET, true)
	game.apply_label_layer()
	var b := _building(8, 14.0, D.Fire.NORMAL)
	_burn(b, 0.7)
	var sent := _send_engines(b)
	_arrive(sent, b, 0.7)
	game.incident_dir.cat_call()
	_step(4.0)
	game._set_selected(sent[0])
	for k in 4:
		_burn(b, 0.7)
		_look(_centre(b), 22.0, 45.0 + 90.0 * k)
		await _live(30)
		_save("play_%d" % (k + 1))


# ---------------------------------------------------------------- animation

## Save `secs` of play as <name>_000.png ...; each: called every frame.
func _record(name: String, secs: float, each := Callable()) -> void:
	game.visuals_dirty = true
	game.manual_step = false
	var k := 0
	for i in int(secs * 30.0):
		if each.is_valid():
			each.call()
		await process_frame
		if i % FRAME_EVERY == 0:
			root.get_texture().get_image().save_png(out.path_join("%s_%03d.png" % [name, k]))
			k += 1
	game.manual_step = true
	print("SHOT ", name, " ", k, " frames")


## The smallest clear distance between two of `list` that are out of their bays, each taken as a row of
## circles along its body (model space: the nose looks to -Z). Below 0 they touch.
func _gap(list: Array) -> float:
	var rows: Array = []
	for v in list:
		if v.at_home:
			continue
		var size: Array = D.vehicle_size(v.vtype)
		var row: Array = []
		for k in 9:
			row.append(v.model.global_transform * Vector3(0, 0, lerpf(-D.VEHICLE_NOSE, size[0] - D.VEHICLE_NOSE, k / 8.0)))
		rows.append([row, size[1] * 0.5])
	var best := INF
	for i in rows.size():
		for j in range(i + 1, rows.size()):
			for p in rows[i][0]:
				for q in rows[j][0]:
					best = minf(best, p.distance_to(q) - rows[i][1] - rows[j][1])
	return best


## Put vehicle v on the road `far` tiles before `spot` in that lane's own direction and send it there, so it
## arrives facing the way it parks (from the other side it would have to turn round on the spot).
func _drive_in(v: Node3D, spot: Vector2i, far: int) -> void:
	var lane: Vector2i = game.traffic.lane_dir(spot)
	var from := spot
	for k in far:
		if not game.grid.is_street(from - lane):
			break
		from -= lane
	v.path.clear()
	v.cell = from
	v.position = game.cell_to_world(from)
	v._face(game.cell_to_world(from + lane))
	v.snap_model()
	v.order_move(spot)
	print("SHOT c drive in from ", from, " lane ", lane, " path ", v.path)


## Who drives to which of `spots` (three engines, then the carrier), in starting order: [[vehicle, spot], ...].
## Vehicles turning towards the last bay leave from the bays on that side, the outermost first, and the
## same towards the first bay, so nobody drives across another one's front.
func _roll_out(spots: Array) -> Array:
	var up: Array = []    # towards the last bay
	var down: Array = []  # towards the first bay
	var from := _bay(2)
	var way := signf(_bay(4).global_position.z - _bay(0).global_position.z)
	for k in spots.size():
		var path: Array = game.grid.road_path(from.cell, {spots[k]: true}, from.passable, true)
		var turn := 0.0
		for c in path:
			if absi(c.y - from.cell.y) >= 3:
				turn = signf(c.y - from.cell.y) * way
				break
		(up if turn > 0.0 else down).append([spots[k], k == 3])
	var out_up: Array = []
	var out_down: Array = []
	var bays := [4, 2, 0]
	for x in up:
		out_up.append([3 if x[1] else bays.pop_front(), x[0]])
	for x in down:
		out_down.append([1 if x[1] else bays.pop_back(), x[0]])
	out_up.sort_custom(func(a, b): return a[0] > b[0])
	out_down.sort_custom(func(a, b): return a[0] < b[0])
	print("SHOT a up ", out_up, " down ", out_down)
	var order: Array = []  # by turns, so two going the same way keep their distance
	for k in maxi(out_up.size(), out_down.size()):
		order.append_array(out_up.slice(k, k + 1) + out_down.slice(k, k + 1))
	return order.map(func(x): return [_bay(x[0]), x[1]])


## a: all doors open together and the vehicles roll out one by one, the bay nearest the way out first, so nobody drives across
## another one's front. b: the first engine on the road.
## c: three engines put the fire out.
func _alarm() -> void:
	_shift(2, FLEET)
	var b := _building(8, 14.0, D.Fire.NORMAL)
	_burn(b, 0.9)
	var yaw := 45.0
	_look(game.station.bay_center(2) + Vector3(5, 0, 0), 13.0, 75.0)
	await _live(20)
	var used := _off_road()
	var spots: Array = []  # three engines, then the carrier
	for k in 4:
		spots.append(Autopilot._engine_spot(game, game.grid.building_tiles[b], used))
		used.append_array(_around(spots[k]))
	var starts := _roll_out(spots)
	var lead: Node3D = starts[0][0]
	var engines: Array = starts.map(func(x): return x[0]).filter(func(v): return v != _bay(1) and v != _bay(3))
	var state := {"frame": 0, "gap": INF}  # (a dictionary: the callback changes it)
	for bay in 5:  # shut, whatever the drill crew in the yard had open
		game.station.bays[bay].hold = 0.0
		game.station.bays[bay].open = 0.0
		game.station._pose_door(bay)
	await _record("a", 7.0, func():
		for bay in 5:
			game.station.want_door(bay)
		var k: int = (state.frame - 45) / 30
		if state.frame >= 45 and state.frame % 30 == 15 and k < starts.size():
			starts[k][0].order_move(starts[k][1])
		state.frame += 1
		state.gap = minf(state.gap, _gap(starts.map(func(x): return x[0]))))
	print("SHOT a gap %.2f m" % state.gap)
	state.frame = 0
	_until(func():
		_burn(b, 0.9)
		return lead.path.size() <= 6, 60.0)
	_drive_in(lead, starts[0][1], 8)
	_look(lead.global_position, 14.0, yaw)
	var into: float = lead.model.global_rotation.y
	state.turn = 0.0
	await _record("b", 3.2, func():
		state.turn = maxf(state.turn, absf(angle_difference(into, lead.model.global_rotation.y)))
		game.cam_target = game.cam_target.lerp(Vector3(lead.global_position.x, 0, lead.global_position.z), 0.15)
		game.view.update_camera())
	print("SHOT c (b) largest turn %.1f degrees, at %s going to %s" % [rad_to_deg(state.turn), lead.cell, starts[0][1]])
	_arrive(engines, b, 0.9)
	_hook_up(engines, b)
	_look(_centre(b), 17.0, yaw)
	for i in 3:
		_burn(b, 1.0)
		await _live(15)
	var headings: Array = starts.map(func(x): return x[0].model.global_rotation.y)
	state.turn = 0.0
	state.out = -1
	await _record("c", 10.0, func():
		state.frame += 1
		for k in starts.size():
			state.turn = maxf(state.turn, absf(angle_difference(headings[k], starts[k][0].model.global_rotation.y)))
		if state.out < 0 and game.grid.burning_count() == 0:
			state.out = state.frame)
	print("SHOT c largest turn %.1f degrees, fire out at frame %d" % [rad_to_deg(state.turn), state.out])
