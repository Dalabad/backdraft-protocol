extends SceneTree
## Horse carriage check on the test map, saved to the folder given after "--" (a Windows path): the
## carriage in its stable bay, crossing the grass, parked and pumping with the pump bar, and close views
## from both sides.
##   Godot --audio-driver Dummy --path . -s res://tools/horse_shot.gd -- <out dir>

const D = preload("res://scripts/core/game_data.gd")

var out := ""
var game: Node
var car: Node3D
var n := 0
var stage := 0
var wait := 0
var saved := 0


func _initialize() -> void:
	out = OS.get_cmdline_user_args()[0]
	root.size = Vector2i(1600, 900)
	game = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(game)


func _shot(name: String) -> void:
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))
	saved += 1


func _look(at: Vector3, size: float) -> void:
	game.cam_target = at
	game.camera.size = size


func _process(_d: float) -> bool:
	n += 1
	if n < 20:
		return false
	wait -= 1
	if car != null and is_instance_valid(car) and stage >= 2:
		game.focus_camera(car.global_position + -car.global_basis.z * -0.6)
	if wait > 0:
		return false
	Engine.time_scale = 5.0 if stage == 4 else 1.0
	match stage:
		0:
			game.tmap.start()
			for u in game.units:
				if u.has_method("pump_stroke"):
					car = u
			print("carriage: ", car, " bay ", car.bay)
			game.focus_camera(car.global_position)
			game.camera.size = 9.0
			wait = 60
		1:
			_shot("1_bay")
			var b: int = game.grid.building_at(Vector2i(15, game.tmap.road_row() + 5)) if game.grid.has_method("building_at") else -1
			var house := Vector2i(15, game.tmap.road_row() - 5)
			print("order: ", car.order_move(house), " to ", car.park, " path ", car.path, " bld ", b)
			game._set_selected(car)
			game.camera.size = 8.0
			wait = 330
		2:
			print("at ", car.cell, " lit ", car.light_bar.active)
			_shot("2_drive")
			wait = 90
		3:
			print("at ", car.cell)
			_shot("3_drive")
			game.camera.size = 14.0
			wait = 1
		4:
			if not car.pumping():
				wait = 10
				if n < 5000:
					return false
			print("pumping ", car.pumping(), " cell ", car.cell, " attack ", car.attack.cell, " frame ", n)
			wait = 40
		5:
			_shot("4_pump")
			for k in 5:
				car.pump.marker = 0.9
				car.pump._used = false
				game.hud.pump_game.press()
			game.camera.size = 7.0
			wait = 25
		6:
			_shot("5_pump_close")
			print("pressure ", car.pump.pressure, " flow ", car.hand_flow())
			print("return ", car.order_return())
			wait = 100
		7:
			_shot("6_packing")
			print("SHOT done ", saved)
			quit()
	stage += 1
	return false
