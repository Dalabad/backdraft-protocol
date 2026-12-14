extends SceneTree
## Debug test map check: an overview of the whole map (overview.png) and a close-up of
## the station with every bay (station.png) and the debug modal open over it (modal.png),
## saved to the folder after "--". Runs with
## manual_step, so nothing is written to the player's saves.
##   Godot --audio-driver Dummy --path . -s res://tools/test_map_shot.gd -- <out dir>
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
	for i in 12:
		await process_frame
	root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0].path_join(name + ".png"))


func _run() -> void:
	root.size = Vector2i(1600, 900)
	game.manual_step = true
	game.tmap.start()
	game.manual_step = true
	for i in 40:
		game.step(0.1)
	await process_frame
	var g = game.grid
	var mid: Vector3 = game.cell_to_world(Vector2i(g.w / 2, g.h / 2 - 1))
	await _shot("overview", 56.0, mid + Vector3(0, 0, 3.0))
	for t in 25:  # every door up, so the vehicles inside show
		for k in g.station_bays.size():
			game.station.want_door(k)
		game.step(0.1)
	await _shot("station", 12.0, game.cell_to_world(g.station_bays[2]) + Vector3(1.0, 0, 0))
	game.hud.debug_modal.open()
	await _shot("modal", 56.0, mid + Vector3(0, 0, 3.0))
	print("SHOT bays=%d burning=%d" % [g.station_bays.size(), g.burning_count()])
	quit()
