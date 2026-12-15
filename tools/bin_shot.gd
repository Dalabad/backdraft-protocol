extends SceneTree
## Bin fire check on the debug test map (nothing is saved): the bin burning at the kerb, a carrier
## crew putting it out with the extinguisher, and the burnt bin afterwards. Shots go to the folder
## after "--".
##   Godot --audio-driver Dummy --path . -s res://tools/bin_shot.gd -- <out dir>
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


func _run() -> void:
	root.size = Vector2i(1600, 900)
	game.manual_step = true
	game.tmap.start()
	game.manual_step = true
	game.schedule = [{"t": 99999.0, "kind": "flareup"}]
	for i in game.grid.intensity.size():
		game.grid.intensity[i] = 0.0
	game.step(0.5)
	if not game.incident_dir.bin_fire():
		print("SHOT no house front")
		quit()
		return
	var f: Node3D = game.bin_fires[0]
	# Look from the street side, so the house doesn't hide the bin.
	var out := Vector3(f.road.x - f.tile.x, 0.0, f.road.y - f.tile.y)
	var cam_dir: Vector3 = game.camera.global_transform.basis.z
	cam_dir.y = 0.0
	game.view.turn_camera(cam_dir.normalized().signed_angle_to(out, Vector3.UP) / game.view.CAM_TURN_STEP)
	_until(func(): return f.burn_time >= 8.0, 20.0)
	await _shot("1_burning", 7.0, f.position)
	var van: Node3D = game.station_mgr.spawn_vehicle("carrier")
	game.view.send_to_bin(van, game.camera.unproject_position(f.position + Vector3(0.0, 0.5, 0.0)))
	var crew: Node3D = van.dropped
	var got := _until(func():
		f.burn_time = minf(f.burn_time, 1.0)
		return crew.extinguisher != null and crew.extinguisher.visible, 240.0)
	game.step(1.0)
	for i in 20:
		await process_frame  # the powder cloud reaches out
	await _shot("2_extinguisher", 6.0, f.position)
	_until(func(): return f.st != f.St.BURNING, 60.0)
	await _shot("3_burnt", 7.0, f.position)
	print("SHOT done crew=%s put_out=%s" % [got, f.put_out])
	quit()
