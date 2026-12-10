extends SceneTree
## Screenshots of the ground (fire scorch, junction paint, lane arrows) for a visual check.
## Run (not headless): godot --audio-driver Dummy -s res://tools/ground_shot.gd -- <out_dir>
const MainScript = preload("res://scripts/core/main.gd")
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
	for i in 400:
		game.step(0.1)
	game._refresh_tiles()
	var burning := -1
	var burnt := -1
	for i in game.grid.intensity.size():
		if game.grid.intensity[i] > 0.0 and burning < 0:
			burning = i
		if game.grid.ever_burned[i] and game.grid.bld[i] < 0 and burnt < 0:
			burnt = i
	if burning >= 0:
		await _shot(game.cell_to_world(game.grid.cell_of(burning)), "fire", game.CAM_ZOOM_MIN + 6.0)
	if burnt >= 0:
		await _shot(game.cell_to_world(game.grid.cell_of(burnt)), "scorch", game.CAM_ZOOM_MIN)
	var z: Vector2i = game.traffic_lights.zebra_at.keys()[0]
	await _shot(game.cell_to_world(z), "junction", game.CAM_ZOOM_MIN)
	var a: Vector2i = game.road_style.arrows.keys()[0]
	await _shot(game.cell_to_world(a), "arrow", game.CAM_ZOOM_MIN)
	await _shot(game.cell_to_world(Vector2i(game.grid.w / 2, game.grid.h / 2)), "overview", game.CAM_ZOOM_MAX)
	print("SHOT done burning=%d burnt=%d" % [burning, burnt])
	quit()
