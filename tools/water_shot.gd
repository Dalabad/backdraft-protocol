extends SceneTree
## Water check (water.gdshaderinc): a pond and a lake (water_body.gdshader) by day, the hydrant fountain's
## puddle at the station (water_patch.gdshader), then rain: puddles on the streets (ground.gdshader) and
## rain on the pond, by day and at night. Shots go to the folder after "--".
##   Godot --audio-driver Dummy --path . -s res://tools/water_shot.gd -- <out dir>
const MainScript = preload("res://scripts/core/main.gd")
const D = preload("res://scripts/core/game_data.gd")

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


## The middle of the first water source of kind k (a pond or a lake tile), or null.
func _water(k: int):
	for wp in game.water_points:
		if wp.kind == k:
			return wp.global_position + wp.pond_offset
	return null


func _run() -> void:
	root.size = Vector2i(1600, 900)
	if not game.career.nodes.has("hydrant"):
		game.career.nodes.append("hydrant")  # (the fountain; nothing is saved)
	game.start_mission(1, 5)  # (manual_step only after it: before, the scenery and clouds are skipped)
	game.manual_step = true
	game.schedule = [{"t": 99999.0, "kind": "flareup"}]
	for i in game.grid.intensity.size():
		game.grid.intensity[i] = 0.0
	game.daylight.update(60.0)
	game.step(0.5)
	var pond = _water(D.Src.POND)
	var lake = _water(D.Src.LAKE)
	if pond != null:
		await _shot("1_pond", 4.0, pond)
	if lake != null:
		await _shot("2_lake", 7.0, lake)
	var fountain: Node3D = game.station.deco.fountain if game.station and game.station.get("deco") and game.station.deco.fountain else null
	if fountain:
		await _shot("3_fountain", 2.0, fountain.to_global(Vector3(0.9, 0.0, 0.0)))
	# Rain: soaked streets with puddles.
	game.incident_dir.storm()
	game.storm.skip_ramp()
	game.clouds.set_cover(1.0, 0.0)
	for i in 10:
		game.step(0.5)
	game.clouds.wet = 1.0
	var mid := Vector3(game.grid.w * game.TILE * 0.5, 0.0, game.grid.h * game.TILE * 0.5)
	await _shot("4_puddles", 4.0, mid)
	await _shot("5_puddles_near", 2.0, mid)
	if pond != null:
		await _shot("6_pond_rain", 3.0, pond)
	game.daylight.update(300.0)
	await _shot("7_puddles_night", 3.0, mid)
	print("SHOT done pond=%s lake=%s fountain=%s" % [pond != null, lake != null, fountain != null])
	quit()
