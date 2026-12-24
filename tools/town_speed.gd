extends SceneTree
## Frame time of whole towns side by side: each district after "--" in the start view and zoomed out,
## twice in turn, so a busy computer shows up as a difference between the rounds.
##   Godot --audio-driver Dummy --disable-vsync --gpu-index 1 --path . -s res://tools/town_speed.gd -- square elm
const MainScript = preload("res://scripts/core/main.gd")
const SECONDS := 4.0

var game: Node


func _initialize() -> void:
	game = MainScript.new()
	root.add_child(game)
	_run.call_deferred()


func _run() -> void:
	root.size = Vector2i(1920, 1080)
	for round in 2:
		for id in OS.get_cmdline_user_args():
			game.district = id
			var t := Time.get_ticks_msec()
			game.start_mission(1, 5)
			var built := Time.get_ticks_msec() - t
			game.schedule = [{"t": 99999.0, "kind": "flareup"}]
			for zoom in [30.0, 80.0]:
				game.cam_zoom = zoom
				game.view.apply_zoom()
				for k in 60:
					await process_frame
				var t0 := Time.get_ticks_usec()
				var n := 0
				while Time.get_ticks_usec() - t0 < SECONDS * 1e6:
					await process_frame
					n += 1
				print("SPEED %-7s zoom %2d: %6.1f fps, %5d draws, %5d nodes, built in %d ms" % [id, zoom, n * 1e6 / (Time.get_ticks_usec() - t0),
					Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.OBJECT_NODE_COUNT), built])
	quit()
