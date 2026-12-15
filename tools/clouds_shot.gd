extends SceneTree
## Clouds check (cloud_fx.gd): the cloud layer and its shadows on a fair day, an overcast
## storm sky by day and by night, close up and zoomed out. Shots go to the folder after "--".
##   Godot --audio-driver Dummy --path . -s res://tools/clouds_shot.gd -- <out dir>
const MainScript = preload("res://scripts/core/main.gd")

var game: Node


func _initialize() -> void:
	game = MainScript.new()
	root.add_child(game)
	_run.call_deferred()


func _shot(name: String, zoom: float, cover: float, t: float) -> void:
	game.clouds.set_cover(cover, 0.0)
	game.daylight.update(t)
	game.cam_zoom = zoom
	game.view.apply_zoom()
	game.focus_camera(game.cell_to_world(Vector2i(game.grid.w / 2, game.grid.h / 2)))
	for i in 10:
		await process_frame
	root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0].path_join(name + ".png"))


func _run() -> void:
	root.size = Vector2i(1600, 900)
	game.start_mission(1, 42)
	game.manual_step = true
	game.step(1.0)
	var mid: float = (game.view.CAM_ZOOM_MIN + game.view.CAM_ZOOM_MAX) * 0.5
	await _shot("1_fair", mid, game.clouds.FAIR_COVER, 60.0)
	await _shot("2_cloudy", mid, 0.65, 60.0)
	await _shot("3_storm", mid, 1.0, 60.0)
	await _shot("4_storm_night", mid, 1.0, 300.0)
	await _shot("5_fair_far", game.view.CAM_ZOOM_MAX, game.clouds.FAIR_COVER, 60.0)
	await _shot("6_storm_far", game.view.CAM_ZOOM_MAX, 1.0, 60.0)
	await _shot("7_fair_near", game.view.CAM_ZOOM_MIN, game.clouds.FAIR_COVER, 60.0)
	await _shot("8_dusk", mid, game.clouds.FAIR_COVER, 200.0)
	print("SHOT done")
	quit()
