extends SceneTree
## Victim placement check: people trapped on every ground-floor tile of shop building Q,
## from four sides, saved to the folder after "--" as <prefix>_0..3.png.
##   Godot --audio-driver Dummy --path . -s res://tools/victim_shot.gd -- <out dir> <prefix>
const MainScript = preload("res://scripts/core/main.gd")
const VictimScript = preload("res://scripts/units/victim.gd")

var game: Node


func _initialize() -> void:
	game = MainScript.new()
	root.add_child(game)
	_run.call_deferred()


func _shot(name: String, zoom: float, at: Vector3) -> void:
	game.cam_zoom = zoom
	game.view.apply_zoom()
	game.focus_camera(at)
	for i in 12:
		await process_frame
	root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0].path_join(name + ".png"))


func _run() -> void:
	root.size = Vector2i(1600, 900)
	game.district = "elm"
	game.start_mission(1, 5)
	game.manual_step = true
	game.schedule = [{"t": 99999.0, "kind": "flareup"}]
	for k in game.grid.intensity.size():
		game.grid.intensity[k] = 0.0
	game.daylight.update(60.0)
	game.step(0.5)
	var b: int = game.grid.building_names.find("Q")
	var tiles: Array = game.grid.building_tiles[b]
	var mid := Vector3.ZERO
	for t in tiles:
		for k in 2:
			game.spawn_victim(VictimScript.Kind.MOBILE if k == 0 else VictimScript.Kind.TRAPPED, t)
		mid += game.cell_to_world(t)
	mid /= tiles.size()
	game.step(0.1)
	for r in 4:
		await _shot(OS.get_cmdline_user_args()[1] + "_%d" % r, 8.0, mid)
		game.view.turn_camera(1.0)
	print("SHOT done")
	quit()
