extends SceneTree
## Turning look check: an engine (beacons on) drives round a street corner; a close-up
## is saved at several points along the turn (turn_1.png ... turn_N.png) to the folder
## given after "--", so the body's way round the corner can be judged frame by frame.
##   Godot --audio-driver Dummy --path . -s res://tools/turn_shot.gd -- <out dir>

const AT := [-1.6, -0.9, -0.3, 0.3, 0.9, 1.6, 2.4]  # tiles before (-) / after (+) the corner

var game
var out := ""
var n := 0
var eng: Node3D
var corner := Vector2i(-1, -1)
var shot := 0
var wait := 0


func _initialize() -> void:
	out = OS.get_cmdline_user_args()[0]
	root.size = Vector2i(1600, 900)
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)


func _process(_d: float) -> bool:
	n += 1
	if n == 2:
		_setup()
		return false
	if n < 4 or eng == null:
		return false
	if wait > 0:
		wait -= 1
		if wait == 0:
			root.get_texture().get_image().save_png("%s/turn_%d.png" % [out, shot + 1])
			shot += 1
			if shot >= AT.size():
				quit()
		return false
	var guard := 0
	while _progress() < AT[shot] and guard < 2000:
		game.step(0.02)
		guard += 1
	game._refresh_tiles()
	wait = 3
	return false


## Signed distance (tiles) of the engine's node from the corner along its way.
func _progress() -> float:
	var d: float = eng.position.distance_to(game.cell_to_world(corner)) / game.tile_size
	return -d if eng.path.has(corner) else d


func _setup() -> void:
	game.set_time_of_day(0)
	game.manual_step = false  # build the scenery too
	game.start_mission(1, 5)
	game.manual_step = true
	game.schedule = [{"t": 99999.0, "kind": "flareup"}]
	for i in game.grid.intensity.size():
		game.grid.intensity[i] = 0.0
	for i in 20:
		game.step(0.1)
	eng = game.station_mgr.bay_vehicle(0)
	# A road route with a corner at least 4 tiles in and 3 tiles out: start 3 tiles before it.
	var g = game.grid
	var tiles: Array = []
	for y in g.h:
		for x in g.w:
			if g.is_street(Vector2i(x, y)) and not g.station_set.has(Vector2i(x, y)):
				tiles.append(Vector2i(x, y))
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for attempt in 400:
		var a: Vector2i = tiles[rng.randi() % tiles.size()]
		var b: Vector2i = tiles[rng.randi() % tiles.size()]
		var p: Array[Vector2i] = g.road_path(a, {b: true}, eng.passable, true)
		for i in range(4, p.size() - 3):
			if Vector2(p[i] - p[i - 1]).dot(Vector2(p[i + 1] - p[i])) == 0.0 and p[i - 1] - p[i - 2] == p[i] - p[i - 1] \
					and p[i - 2] - p[i - 3] == p[i] - p[i - 1] and p[i + 2] - p[i + 1] == p[i + 1] - p[i] \
					and _street_sides(p[i]) == 4:
				corner = p[i]
				eng.cell = p[i - 3]
				eng.position = game.cell_to_world(eng.cell)
				eng.path = p.slice(i - 2) as Array[Vector2i]
				eng.goal = p[p.size() - 1]
				break
		if corner.x >= 0:
			break
	eng.at_home = false
	eng.bay = -1
	eng._face(game.cell_to_world(eng.path[0]))
	eng.snap_model()
	eng.light_bar.active = true
	game.camera.size = 14.0
	game.focus_camera(game.cell_to_world(corner))
	print("corner ", corner, " from ", eng.cell)


## How many of tile c's four neighbours are road (4: a crossroads).
func _street_sides(c: Vector2i) -> int:
	var k := 0
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if game.grid.is_street(c + d):
			k += 1
	return k
