extends SceneTree
## Storm check (storm.gd): rain over the town by day and by night, a lightning bolt on a roof and
## a far flash; a shot just after a pan (the rain moves with the view). Shots go to the folder after "--".
##   Godot --audio-driver Dummy --path . -s res://tools/storm_shot.gd -- <out dir>
const MainScript = preload("res://scripts/core/main.gd")

var game: Node


func _initialize() -> void:
	game = MainScript.new()
	root.add_child(game)
	_run.call_deferred()


func _save(name: String) -> void:
	root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0].path_join(name + ".png"))


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	root.size = Vector2i(1600, 900)
	game.start_mission(1, 42)
	game.schedule = [{"t": 99999.0, "kind": "flareup"}]
	for i in game.grid.intensity.size():
		game.grid.intensity[i] = 0.0
	game.incident_dir.storm()
	var s: Node3D = game.storm
	game.manual_step = true
	game.clouds.set_cover(1.0, 0.0)
	for i in 30:
		game.step(0.5)  # full rain
	game.clouds.wet = 1.0  # (it soaks in over WET_RISE real seconds)
	game.daylight.update(60.0)
	var mid: float = (game.view.CAM_ZOOM_MIN + game.view.CAM_ZOOM_MAX) * 0.5
	game.cam_zoom = mid
	game.view.apply_zoom()
	game.focus_camera(game.cell_to_world(Vector2i(game.grid.w / 2, game.grid.h / 2)))
	await _frames(40)
	s._flash = 0.0
	await _frames(2)
	_save("1_rain_day")
	game.focus_camera(game.cell_to_world(Vector2i(game.grid.w / 2 + 12, game.grid.h / 2 - 8)))
	await _frames(3)  # right after a pan: the rain has come along
	_save("1b_rain_panned")
	game.focus_camera(game.cell_to_world(Vector2i(game.grid.w / 2, game.grid.h / 2)))
	await _frames(20)
	s.strike(game.cell_to_world(Vector2i(game.grid.w / 2, game.grid.h / 2)) + Vector3(0, 6, 0))
	await _frames(2)
	_save("2_bolt_day")
	await _frames(40)
	game.daylight.update(300.0)
	s._flash = 0.0
	await _frames(5)
	_save("3_rain_night")
	s.strike(game.cell_to_world(Vector2i(game.grid.w / 2 + 3, game.grid.h / 2)) + Vector3(0, 6, 0))
	await _frames(2)
	_save("4_bolt_night")
	await _frames(40)
	game.cam_zoom = game.view.CAM_ZOOM_MIN
	game.view.apply_zoom()
	await _frames(20)
	_save("5_rain_near_night")
	print("SHOT done")
	quit()
