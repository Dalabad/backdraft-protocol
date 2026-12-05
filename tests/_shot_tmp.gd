extends SceneTree
var game: Node
var frame := 0
var out_dir := ""


func _initialize() -> void:
	out_dir = OS.get_cmdline_user_args()[0]
	game = load("res://scripts/core/main.gd").new()
	root.add_child(game)


func _process(_d: float) -> bool:
	frame += 1
	if frame == 2:
		game.station_vehicles.assign(["engine", "carrier"])
		game.time_of_day = 0
		game.start_mission(0, 3)
		game.schedule = [{"t": 99999.0, "kind": "flareup"}]
		for i in game.grid.intensity.size():
			game.grid.intensity[i] = 0.0
		game.camera.rotation.y = deg_to_rad(20.0)
		game.cam_zoom = 24.0
		game._apply_zoom()
		game.focus_camera(game.cell_to_world(Vector2i(22, 20)))
		game.bay_vehicle(0).order_move(Vector2i(14, 7))
	if frame == 160:
		root.get_viewport().get_texture().get_image().save_png(out_dir + "/cars_a.png")
	if frame == 230:
		game.cam_zoom = 11.0
		game._apply_zoom()
		game.focus_camera(game.bay_vehicle(0).position)
	if frame == 260:
		root.get_viewport().get_texture().get_image().save_png(out_dir + "/cars_b.png")
		return true
	return false
