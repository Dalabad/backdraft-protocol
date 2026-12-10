extends SceneTree
## Real-scale check: the town at the starting zoom, a tall (ladder-height) block close up,
## a burning building close up and the zoomed-out overview, saved to the folder after "--".
##   Godot --audio-driver Dummy --path . -s res://tools/scale_shot.gd -- <out dir>
const MainScript = preload("res://scripts/core/main.gd")
const D = preload("res://scripts/core/game_data.gd")

var game: Node


func _initialize() -> void:
	game = MainScript.new()
	root.add_child(game)
	_run.call_deferred()


func _shot(at: Vector3, name: String, zoom: float) -> void:
	game.cam_zoom = zoom
	game.view.apply_zoom()
	game.focus_camera(at)
	for i in 8:
		await process_frame
	var out: String = OS.get_cmdline_user_args()[0]
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))


func _run() -> void:
	root.size = Vector2i(1600, 900)
	game.start_mission(1, 42)
	game.manual_step = true
	for i in 300:
		game.step(0.1)
	game._refresh_tiles()
	var g = game.grid
	var tall := -1
	var burning := -1
	for i in g.mat.size():
		if g.bld[i] >= 0 and game.tile_storeys[i] >= D.LADDER_STOREYS and tall < 0:
			tall = i
		if g.intensity[i] > 0.3 and g.bld[i] >= 0 and burning < 0:
			burning = i
	await _shot(game.cell_to_world(Vector2i(g.w / 2, g.h / 2)), "start_zoom", game.CAM_SIZE)
	if tall >= 0:
		await _shot(game.cell_to_world(g.cell_of(tall)), "tall_block", 18.0)
	if burning >= 0:
		await _shot(game.cell_to_world(g.cell_of(burning)), "fire", 16.0)
	await _shot(game.cell_to_world(Vector2i(g.w / 2, g.h / 2)), "overview", 80.0)
	print("SHOT done tall=%d burning=%d" % [tall, burning])
	quit()
