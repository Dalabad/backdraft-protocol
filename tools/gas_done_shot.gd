extends "res://tools/gas_shot.gd"
## The stages of a gas leak as the player sees them, on the debug test map (nothing is saved): only an
## engine there (a carrier is asked for), airing out early and late, made safe, and a house that burns
## after the bang with every task done. Then the top bar with small and large numbers, also at 1280x720.
##   Godot --audio-driver Dummy --path . -s res://tools/gas_done_shot.gd -- <out dir>


## The badges over the roof in view, and the HUD brought up to date (it is not while stepped by hand).
func _shot(name: String, zoom: float, at: Vector3) -> void:
	game.cam_zoom = zoom
	game.view.apply_zoom()
	game.focus_camera(at + game.camera.global_transform.basis.y * 3.0)
	game._refresh_tiles()
	for i in 10:
		game.hud.refresh()
		await process_frame
	root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0].path_join(name + ".png"))


func _finish_tasks(f: Node3D, ids: Array) -> void:
	for id in ids:
		var tk = f.tasks.get_task(id)
		tk.done = true
		tk.by = null
		f._task_done(tk)


func _air_to(f: Node3D, level: float) -> void:
	while f.level > level and f.st == f.St.LEAKING:
		game.step(0.1)


func _run() -> void:
	root.size = Vector2i(1600, 900)
	var f := _start()
	if f == null:
		print("SHOT no house fits")
		quit()
		return
	var eng: Node3D = game.station_mgr.bay_vehicle(0)
	game.view.send_to_gas(eng, game.camera.unproject_position(f.centre()))
	_until(f, func(): return f.tasks.is_done("valve") and f.road_closed, 300.0)
	print("SHOT engine only: helper %s" % f.helper.visible)
	await _shot("1_needs_carrier", 13.0, f.centre())
	var van: Node3D = game.station_mgr.spawn_vehicle("carrier")
	game.view.send_to_gas(van, game.camera.unproject_position(f.centre()))
	_until(f, func(): return f.tasks.is_done("evac"), 300.0)
	f.level = 0.9
	f._air_from = 0.9
	game.step(2.0)
	await _shot("2_airing_early", 13.0, f.centre())
	_air_to(f, 0.2)
	await _shot("3_airing_late", 13.0, f.centre())
	_until(f, func(): return f.st != f.St.LEAKING, 60.0, false)
	game.step(1.0)
	await _shot("4_safe", 13.0, f.centre())
	f = _start()
	if f != null:
		f.level = 1.0
		game.step(0.1)
		_finish_tasks(f, ["valve", "cone_a", "cone_b"])
		game.step(3.0)
		await _shot("5_bang_tasks_done", 13.0, f.centre())
	for size in [Vector2i(1600, 900), Vector2i(1280, 720)]:
		root.size = size
		for m in [7, 1111, 36735, 888888]:
			game.money = m
			game.victims_saved = 1 if m < 2000 else 88
			for i in 5:
				game.hud.refresh()
				await process_frame
			var bar: Control = game.hud.play_controls.pause_button.get_parent()
			print("SHOT %s $%d row %s" % [size, m, bar.get_global_rect()])
			root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0].path_join("bar_%d_%d.png" % [size.x, m]))
	quit()
