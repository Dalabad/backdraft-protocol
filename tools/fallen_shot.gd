extends SceneTree
## Fallen tree check on the debug test map (nothing is saved): the tree falling and lying across the
## road, a carrier crew sawing it and carrying the pieces off, and a ladder truck lifting a piece with
## its sling. Shots go to the folder after "--".
##   Godot --audio-driver Dummy --path . -s res://tools/fallen_shot.gd -- <out dir>
const MainScript = preload("res://scripts/core/main.gd")

var game: Node


func _initialize() -> void:
	game = MainScript.new()
	root.add_child(game)
	_run.call_deferred()


func _shot(name: String, zoom: float, at: Vector3) -> void:
	game.cam_zoom = zoom
	game.view.apply_zoom()
	game.focus_camera(at)
	game._refresh_tiles()
	for i in 10:
		await process_frame
	root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0].path_join(name + ".png"))


func _until(cond: Callable, max_s: float) -> bool:
	var t := 0.0
	while t < max_s and not cond.call():
		game.step(0.1)
		t += 0.1
	return cond.call()


## Run until cond, holding tree f's crash clock.
func _held(f: Node3D, cond: Callable, max_s: float) -> bool:
	return _until(func():
		f.waited = 0.0
		return cond.call(), max_s)


func _start() -> Node3D:
	game.manual_step = true
	game.tmap.start()
	game.manual_step = true
	game.schedule = [{"t": 99999.0, "kind": "flareup"}]
	for i in game.grid.intensity.size():
		game.grid.intensity[i] = 0.0
	game.step(0.5)
	if not game.incident_dir.fallen_tree():
		return null
	var f: Node3D = game.fallen_trees[0]
	# Look along the road, so the tree lies across the view.
	var cam_dir: Vector3 = game.camera.global_transform.basis.z
	cam_dir.y = 0.0
	var want: Vector3 = (f.along - f.fall * 0.6).normalized()
	game.view.turn_camera(cam_dir.normalized().signed_angle_to(want, Vector3.UP) / game.view.CAM_TURN_STEP)
	return f


func _run() -> void:
	root.size = Vector2i(1600, 900)
	var f := _start()
	if f == null:
		print("SHOT no tree beside a street")
		quit()
		return
	_until(func(): return f.t >= 0.8, 2.0)
	await _shot("1_falling", 7.0, f.centre())
	_until(func(): return f.st != f.St.FALLING, 3.0)
	await _shot("2_down", 7.0, f.centre())
	var van: Node3D = game.station_mgr.spawn_vehicle("carrier")
	game.view.send_to_fallen(van, game.camera.unproject_position(f.centre()))
	var got := _held(f, func(): return f.saw != null and f.saw.visible, 300.0)
	game.step(1.0)
	await _shot("3_sawing", 5.0, f._cuts[0])
	_held(f, func(): return f.st == f.St.CUT, 60.0)
	await _shot("4_cut", 6.0, f.centre())
	_held(f, func(): return f._carry != null and f._phase == 2, 60.0)
	game.step(0.6)
	await _shot("5_carrying", 5.0, f.centre())
	_held(f, func(): return f.st == f.St.OPEN, 120.0)
	await _shot("6_open", 7.0, f.centre())
	# The ladder truck's sling, on a new tree (Easy: the truck works by itself).
	game.difficulty = 0
	game.career.lifetime = 16
	f = _start()
	if f == null:
		quit()
		return
	_until(func(): return f.st != f.St.FALLING, 3.0)
	var lad: Node3D = game.station_mgr.spawn_vehicle("ladder")
	game.view.send_to_fallen(lad, game.camera.unproject_position(f.centre()))
	_held(f, func(): return lad.job.crew_aboard() and not lad.ladder.busy(), 300.0)
	f.saw_through()
	var lifted := _held(f, func(): return lad.job.job == lad.job.Job.LIFT_CARRY, 120.0)
	game.step(0.8)
	await _shot("7_sling", 8.0, f.centre())
	print("SHOT done crew=%s lifted=%s open=%s" % [got, lifted, f.st])
	quit()
