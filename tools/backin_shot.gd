extends SceneTree
## Back-in look check: the bay 1 engine is sent home from a few streets away; close-ups
## are saved as it turns across the road in front of its bay, backs over the yard and
## through the door, and stands home (backin_1.png ... backin_5.png in the folder given
## after "--").
##   Godot --audio-driver Dummy --path . -s res://tools/backin_shot.gd -- <out dir>

var game
var out := ""
var n := 0
var eng: Node3D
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
			root.get_texture().get_image().save_png("%s/backin_%d.png" % [out, shot + 1])
			shot += 1
			if shot >= 5:
				quit()
		return false
	var guard := 0
	while not _ready_for(shot) and guard < 6000:
		game.step(0.02)
		guard += 1
	game._refresh_tiles()
	wait = 3
	return false


## The moment for each shot: coming up to the bay's road tile, turned into the opposite
## lane, backing over the road, on the yard, home.
func _ready_for(k: int) -> bool:
	var g = game.grid
	var mouth: Vector2i = g.bay_mouth(0)
	match k:
		0:
			return eng.path.size() <= 2 and eng.position.distance_to(game.cell_to_world(mouth)) < game.tile_size * 0.6
		1:
			return eng.backing >= 1
		2:
			return eng.backing == 2 and eng.position.distance_to(game.cell_to_world(mouth)) < game.tile_size * 0.3
		3:
			return eng.backing == 2 and g.station_set.has(eng.cell)
	return eng.at_home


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
	var g = game.grid
	var dest: Vector2i = g.bay_turn(0) + g.STATION_DOOR * 6  # a few streets out
	for r in 12:
		if g.in_bounds(dest) and g.is_street(dest):
			break
		dest += Vector2i(0, 1)
	eng.order_move(dest)
	for i in 1200:
		game.step(0.05)
		if eng.cell == dest and eng.path.is_empty():
			break
	eng.order_return()
	game.camera.size = 14.0
	game.focus_camera(game.cell_to_world(g.bay_mouth(0)))
	print("turn ", g.bay_turn(0), " mouth ", g.bay_mouth(0), " engine at ", eng.cell, " path ", eng.path)
