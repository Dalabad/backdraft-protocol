extends SceneTree
## Grass fire check on the debug test map (nothing is saved): the ring of flames moving over the lawn, a
## carrier crew beating it out with fire beaters, and the burnt lawn grown green again. Shots go to the
## folder after "--".
##   Godot --audio-driver Dummy --path . -s res://tools/grass_shot.gd -- <out dir>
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
	if not game.incident_dir.grass_fire():
		print("SHOT no open lawn")
		quit()
		return
	var f: Node3D = game.grass_fires[0]
	game.step(30.0)
	await _shot("1_ring", 9.0, f.centre())
	var van: Node3D = game.station_mgr.spawn_vehicle("carrier")
	game.view.send_to_grass(van, game.camera.unproject_position(f.centre()))
	var crew: Node3D = van.dropped
	_until(func(): return not crew.beaters.is_empty() and crew.beaters[0].visible, 300.0)
	game.step(0.3)
	await _shot("2_beating", 4.0, crew.global_position)
	_until(func(): return f.st != f.St.BURNING, 300.0)
	await _shot("3_out", 9.0, game.cell_to_world(f.tile))
	game.step(D_REGROW())
	await _shot("4_green", 9.0, game.cell_to_world(f.tile))
	print("SHOT done")
	quit()


func D_REGROW() -> float:
	return preload("res://scripts/core/game_data.gd").GRASS_REGROW_TIME + 1.0
