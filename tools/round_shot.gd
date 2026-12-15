extends SceneTree
## Rounded edges check: a pond, a lake's corner, an outer and an inner street corner and a
## roundabout, by day, saved to the folder after "--".
##   Godot --audio-driver Dummy --path . -s res://tools/round_shot.gd -- <out dir>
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


## The first tile with a rounded kerb corner of the given kind (town_builder._round_corners):
## street (the outer side of a bend) or not (a block's corner at a junction), off turning circles.
func _corner(street: bool):
	var g = game.grid
	var mid := Vector2(g.w, g.h) * 0.5
	var best = null
	var best_d := INF
	for i in g.mat.size():
		var c: Vector2i = g.cell_of(i)
		if g.circle_set.has(c) or g.island_set.has(c) or not g.is_street(c):
			continue
		var v: Vector4 = game.ground.get_tile(i, "corners")
		for k in 4:
			if v[k] > 0.5 and (v[k] < 4.9) == street and Vector2(c).distance_to(mid) < best_d:
				best_d = Vector2(c).distance_to(mid)
				best = game.cell_to_world(c)
	return best


func _run() -> void:
	root.size = Vector2i(1600, 900)
	for i in 2:
		game.start_mission(1 + i, 5 + i)
		game.manual_step = true
		game.schedule = [{"t": 99999.0, "kind": "flareup"}]
		for k in game.grid.intensity.size():
			game.grid.intensity[k] = 0.0
		game.daylight.update(60.0)
		game.step(0.5)
		for wp in game.water_points:
			if wp.kind == D.Src.POND:
				await _shot("m%d_pond" % i, 3.0, wp.global_position + wp.pond_offset)
				break
		for wp in game.water_points:
			if wp.kind == D.Src.LAKE and wp.shore_dir.length() > 0.9 and absf(wp.shore_dir.x) > 0.3 and absf(wp.shore_dir.z) > 0.3:
				await _shot("m%d_lake" % i, 4.0, wp.global_position)
				break
		var b = _corner(true)
		if b != null:
			await _shot("m%d_bend" % i, 6.0, b)
			if i == 1:
				for o in [Vector3(2, 0, 0), Vector3(0, 0, 2), Vector3(-2, 0, 0), Vector3(0, 0, -2)]:
					await _shot("m1_close_%d_%d" % [o.x, o.z], 2.5, b + o)
		b = _corner(false)
		if b != null:
			await _shot("m%d_junction" % i, 6.0, b)
		for ci in game.grid.circles:
			if ci.roundabout:
				await _shot("m%d_round" % i, 6.0, game.cell_to_world(ci.island[0]))
				break
	print("SHOT done")
	quit()
