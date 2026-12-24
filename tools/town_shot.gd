extends SceneTree
## Town check: a whole town from straight above, then close views in the default view, saved to
## the folder after "--" as <district>_<view>.png.
##   Godot --audio-driver Dummy --path . -s res://tools/town_shot.gd -- <out dir> <district> [seed] [x,y ...]
## Each x,y (tiles) adds a close view of that place.
const MainScript = preload("res://scripts/core/main.gd")

var game: Node


func _initialize() -> void:
	game = MainScript.new()
	root.add_child(game)
	_run.call_deferred()


func _shot(name: String) -> void:
	for i in 12:
		await process_frame
	var args := OS.get_cmdline_user_args()
	root.get_texture().get_image().save_png(args[0].path_join("%s_%s.png" % [args[1], name]))


func _run() -> void:
	root.size = Vector2i(1600, 1000)
	var args := OS.get_cmdline_user_args()
	game.district = args[1]
	game.city_seed = int(args[2]) if args.size() > 2 else 1
	game.start_mission(1, 5)
	game.schedule = [{"t": 99999.0, "kind": "flareup"}]
	game.daylight.update(60.0)
	for k in 20:
		await process_frame
	game.hud.root.visible = false
	var size: Vector2 = game.map_size()
	for v in [["station", 30.0, game.cam_target], ["wide", 80.0, Vector3(size.x * 0.5, 0, size.y * 0.5)]]:
		game.cam_zoom = v[1]
		game.view.apply_zoom()
		game.cam_target = v[2]
		game.view.update_camera()
		await _shot(v[0])
	for k in range(3, args.size()):
		var p := args[k].split(",")
		game.cam_zoom = 36.0
		game.view.apply_zoom()
		game.cam_target = Vector3(int(p[0]) + 0.5, 0, int(p[1]) + 0.5) * game.TILE
		game.view.update_camera()
		await _shot("at_%s_%s" % [p[0], p[1]])
	var cam: Camera3D = game.camera
	cam.rotation = Vector3(-PI * 0.5, 0, 0)
	cam.size = size.y * 1.35
	cam.position = Vector3(size.x * 0.5, 150, size.y * 0.5)
	cam.far = 400.0
	await _shot("above")
	quit()
