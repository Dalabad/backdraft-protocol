extends SceneTree
## Tow truck look check: a sedan and a hatchback hooked up, each from the side, from behind and with
## the game camera, then the sedan on its way round a corner (turn_*.png, with the game
## camera and from above) and off the map edge (edge_*.png), saved to the folder given after "--".
##   Godot --audio-driver Dummy --path . -s res://tools/tow_shot.gd -- <out dir>
const UnitKit = preload("res://scripts/world/unit_kit.gd")

const WAIT := 6  # frames before a shot

var game
var out := ""
var n := 0
var shots: Array = []  # [name, Callable that sets the scene up]
var cam: Camera3D
var tow: Node3D
var last_cell := Vector2i.ZERO


func _initialize() -> void:
	out = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	root.size = Vector2i(1280, 720)
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	cam = Camera3D.new()
	cam.fov = 60.0
	root.add_child(cam)


## An empty town by day with a tow truck on a straight road, car `id` on its boom.
func _hooked(id: String) -> void:
	game.set_time_of_day(0)
	game.manual_step = false  # build the scenery too
	game.start_mission(1, 5)
	game.manual_step = true
	game.schedule = [{"t": 99999.0, "kind": "flareup"}]
	for c in game.find_children("*", "CanvasLayer", true, false):
		c.visible = false
	var tr = game.traffic
	for c in tr.cars.duplicate():
		tr.cars.erase(c)
		c.free()
	tr.set_process(false)
	var g = game.grid
	for i in g.mat.size():
		var c: Vector2i = g.cell_of(i)
		var d: Vector2i = g.lane_dir(c)
		if d != Vector2i.ZERO and range(-3, 2).all(func(k): return _straight(c + d * k, d)):
			tow = tr._new_car(c, "tow_truck")
			tow.service = true
			tow._face(game.cell_to_world(c + d))
			tow.snap_model()
			tr.plan_exit(tow)
			if _corner_in(tow.path):
				break
			tr.cars.erase(tow)
			tow.free()
	tow.hook_up(UnitKit.make(id, game.make_mat(Color(0.2, 0.42, 0.75))), id)
	tow.reset_trail(tow.heading())
	last_cell = tow.path[-1]


## Tile c is a plain road tile whose lane runs along d.
func _straight(c: Vector2i, d: Vector2i) -> bool:
	var g = game.grid
	return g.in_bounds(c) and g.is_street(c) and not g.is_junction(c) and g.lane_dir(c) == d


## The way p turns a corner with a few tiles of road before and after it.
func _corner_in(p: Array) -> bool:
	return range(3, p.size() - 5).any(func(k): return p[k] - p[k - 1] != p[k + 1] - p[k])


func _look(from: Vector3) -> void:
	var at: Vector3 = tow.model.global_transform * Vector3(0.0, 0.5, 2.4)
	cam.current = true
	cam.global_position = at + tow.model.global_basis * from
	cam.look_at(at, Vector3.UP)


func _game_look() -> void:
	game.camera.current = true
	game.camera.size = 9.0
	game.focus_camera(tow.model.global_transform * Vector3(0.0, 0.0, 2.4))


## Drive on until `cond` holds; the shot is taken with the game camera or from `above`.
func _drive_until(cond: Callable, above := false) -> void:
	for i in 6000:
		if tow.done or cond.call():
			break
		tow.advance(1.0 / 30.0)
	if above:
		_look(Vector3(0.0, 11.0, 3.0))
	else:
		_game_look()


func _process(_d: float) -> bool:
	n += 1
	if n == 2:
		for id in ["car_sedan", "car_hatch"]:
			shots.append([id + "_side", func():
				_hooked(id)
				_look(Vector3(-4.3, 1.0, 0.0))])
			shots.append([id + "_rear", _look.bind(Vector3(-3.0, 2.2, 5.0))])
			shots.append([id + "_game", _game_look])
		for view in [["game", false], ["above", true]]:
			shots.append(["turn_%s_0_before" % view[0], func():
				_hooked("car_sedan")
				_turn_from = tow.model_yaw
				_drive_until(func(): return _bent(0.05), view[1])])
			for k in 4:
				shots.append(["turn_%s_%d" % [view[0], k + 1], _drive_until.bind(func(): return _bent([0.35, 0.7, 0.97, 0.97][k]) and (k < 3 or _swing() < 0.06), view[1])])
		shots.append(["edge_0", _drive_until.bind(func(): return tow.cell == last_cell)])
		shots.append(["edge_1", _drive_until.bind(func(): return tow.st == tow.St.GLIDE and tow.position.distance_to(tow.glide[0]) < 2.0)])
		shots.append(["edge_2", _drive_until.bind(func(): return tow.st == tow.St.GLIDE and tow.position.distance_to(tow.glide[0]) < 0.2)])
	var k := (n - 2) / WAIT
	if n < 2:
		return false
	if k >= shots.size():
		quit()
		return false
	if (n - 2) % WAIT == 0:
		shots[k][1].call()
	elif (n - 2) % WAIT == WAIT - 1:
		root.get_texture().get_image().save_png(out.path_join(shots[k][0] + ".png"))
	return false


var _turn_from := 0.0


## The truck has come round by this share of a corner.
func _bent(share: float) -> bool:
	return absf(wrapf(tow.model_yaw - _turn_from, -PI, PI)) >= PI * 0.5 * share


## How far the towed car is out of line with the truck (radians).
func _swing() -> float:
	return absf(angle_difference(tow.model.global_rotation.y, tow.towed.global_rotation.y))
