extends SceneTree
## Kerb check: three rescued people put down on the same road tile, seen from above,
## saved to the folder after "--" as <prefix>_0..1.png.
##   Godot --audio-driver Dummy --path . -s res://tools/kerb_shot.gd -- <out dir> <prefix>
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
	var drop := Vector2i(-1, -1)
	var st: Vector2i = game.grid.station_bays[0]
	for r in range(4, 30):
		for i in game.grid.mat.size():
			var c: Vector2i = game.grid.cell_of(i)
			if drop.x < 0 and Vector2(c - st).length() < r and game.is_drop_tile(c) and not game.grid.is_junction(c):
				drop = c
	for i in 3:
		var v: Node3D = game.spawn_victim(VictimScript.Kind.TRAPPED, drop)
		v.position = game.cell_to_world(drop)
		game.on_victim_out(v)
	game.step(0.1)
	for r in 2:
		await _shot(OS.get_cmdline_user_args()[1] + "_%d" % r, 6.0, game.cell_to_world(drop))
		game.view.turn_camera(1.0)
	print("SHOT done ", drop)
	quit()
