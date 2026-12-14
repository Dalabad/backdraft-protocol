extends SceneTree
## Station styles at real scale: each style with its built bays, a bay half way through
## construction and the finished station, saved to the folder after "--".
##   Godot --audio-driver Dummy --path . -s res://tools/styles_shot.gd -- <out dir>
const MainScript = preload("res://scripts/core/main.gd")
const D = preload("res://scripts/core/game_data.gd")

var game: Node


func _initialize() -> void:
	game = MainScript.new()
	root.add_child(game)
	_run.call_deferred()


func _shot(name: String, zoom: float) -> void:
	game.cam_zoom = zoom
	game.view.apply_zoom()
	game.focus_camera(game.cell_to_world(game.grid.bay_tiles(2)[0]))
	for i in 10:
		await process_frame
	var out: String = OS.get_cmdline_user_args()[0]
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))


func _wait(t: float) -> void:
	for i in int(t / 0.1):
		game.step(0.1)
	await process_frame


func _run() -> void:
	root.size = Vector2i(1600, 900)
	game.manual_step = true
	for style in D.STATION_STYLES:
		game.career.debug_style(style)
		game.station_vehicles.assign(D.START_VEHICLES)
		game.start_mission(1, 42)
		game.manual_step = true
		game.money = 5000.0
		await _wait(2.0)
		await _shot("%s_a_built" % style, 14.0)
		if game.station_mgr.build_bay():
			await _wait(D.BAY_BUILD_TIME * 0.25)
			await _shot("%s_b_quarter" % style, 11.0)
			await _wait(D.BAY_BUILD_TIME * 0.35)
			var yaw0: float = game.camera.rotation.y
			for q in 4:
				game.camera.rotation.y = yaw0 + q * PI * 0.5
				await _shot("%s_c_60_%d" % [style, q], 9.0)
			game.camera.rotation.y = yaw0
			await _wait(D.BAY_BUILD_TIME)
			await _shot("%s_d_done" % style, 11.0)
		print("SHOT %s bays=%d" % [style, game.station_mgr.bays_built()])
	quit()
