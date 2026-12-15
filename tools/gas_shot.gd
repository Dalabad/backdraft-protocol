extends SceneTree
## Gas leak check on the debug test map (nothing is saved): the house with its gas cloud and task
## pictures, a carrier crew and an engine's hand-line crew working the tasks (valve, cones), the road
## closed by cones, and the bang with the gas jet burning at the pipe. Shots go to the folder after "--".
##   Godot --audio-driver Dummy --path . -s res://tools/gas_shot.gd -- <out dir>
const MainScript = preload("res://scripts/core/main.gd")

var game: Node


func _initialize() -> void:
	game = MainScript.new()
	root.add_child(game)
	_run.call_deferred()


func _shot(name: String, zoom: float, at: Vector3) -> void:
	game.cam_zoom = zoom
	game.view.apply_zoom()
	game.focus_camera(at + game.camera.global_transform.basis.y * 1.5)  # the pictures over the roof in view
	game._refresh_tiles()
	for i in 10:
		await process_frame
	root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0].path_join(name + ".png"))


## Run until cond, the gas held between a trace and the spark mark (no random bang, not made safe).
func _until(f: Node3D, cond: Callable, max_s: float, hold := true) -> bool:
	var t := 0.0
	while t < max_s and not cond.call():
		if hold and f.st == f.St.LEAKING:
			f.level = clampf(f.level, 0.2, 0.25)
		game.step(0.1)
		t += 0.1
	return cond.call()


func _start() -> Node3D:
	for old in game.gas_leaks.duplicate():
		old._finish()  # (its road opens again)
	game.manual_step = true
	game.tmap.start()
	game.manual_step = true
	game.schedule = [{"t": 99999.0, "kind": "flareup"}]
	for i in game.grid.intensity.size():
		game.grid.intensity[i] = 0.0
	game.step(0.5)
	if not game.incident_dir.gas_leak():
		return null
	return game.gas_leaks[0]


func _run() -> void:
	root.size = Vector2i(1600, 900)
	var f := _start()
	if f == null:
		print("SHOT no house fits")
		quit()
		return
	_until(f, func(): return false, 3.0)
	await _shot("1_leak", 9.0, f.centre())
	var van: Node3D = game.station_mgr.spawn_vehicle("carrier")
	var eng: Node3D = game.station_mgr.bay_vehicle(0)
	var tap: Vector2 = game.camera.unproject_position(f.centre())
	game.view.send_to_gas(eng, tap)
	game.view.send_to_gas(van, tap)
	var two := _until(f, func(): return f.tasks.tasks.filter(func(tk): return tk.working()).size() >= 2, 300.0)
	await _shot("2_two_crews", 9.0, f.centre())
	_until(f, func(): return f.tasks.get_task("valve").working(), 120.0)
	game.step(1.0)
	await _shot("3_valve", 4.0, game.cell_to_world(f.valve_cell))
	_until(f, func(): return f.road_closed, 200.0)
	await _shot("4_closed", 8.0, f.centre())
	# The bang, with the valve still open: a new call.
	f = _start()
	if f == null:
		quit()
		return
	f.level = 1.0
	game.step(0.1)
	game.step(0.3)
	await _shot("5_bang", 9.0, f.centre())
	_until(f, func(): return false, 6.0, false)
	await _shot("6_jet", 6.0, f.centre())
	print("SHOT done two=%s closed=%s exploded=%s" % [two, f.road_closed, f.exploded])
	quit()
