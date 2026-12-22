extends SceneTree
## Roof number check (scripts/units/roof_number.gd): every vehicle of the test map in the open, in four
## headings from the game's camera (game_<heading>.png), closer in (close_<heading>.png) and from
## straight above (above.png), and the horse carriage pumping and the ladder truck on their own. Saved to the
## folder after "--".
##   Godot --audio-driver Dummy --path . -s res://tools/roof_number_shot.gd -- <out dir>
const MainScript = preload("res://scripts/core/main.gd")
const D = preload("res://scripts/core/game_data.gd")

const COLUMNS := 5
const GAP := Vector2(7.5, 8.5)
const LIFT := 30.0  # above the town, so nothing stands in the way

var game: Node
var middle := Vector3.ZERO
var fleet: Array[Node3D] = []


func _initialize() -> void:
	game = MainScript.new()
	root.add_child(game)
	_run.call_deferred()


func _shot(name: String, zoom: float, at := middle) -> void:
	game.cam_zoom = zoom
	game.view.apply_zoom()
	game.camera.position = at + game.camera.global_transform.basis.z * game.cam_distance
	for i in 10:
		await process_frame
	root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0].path_join(name + ".png"))


func _run() -> void:
	root.size = Vector2i(1600, 900)
	game.manual_step = true
	game.tmap.start()
	game.manual_step = true
	await process_frame
	game.hud.visible = false
	middle = game.cell_to_world(Vector2i(game.grid.w / 2, game.grid.h / 2)) + Vector3(0, LIFT, 0)
	var floor := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(120, 120)
	floor.mesh = plane
	floor.material_override = game.make_mat(Color(0.32, 0.33, 0.36))
	floor.position = middle
	root.add_child(floor)
	# Rows across the view (the camera looks along the map's diagonal).
	var right: Vector3 = game.camera.global_transform.basis.x
	var back := Vector3(-right.z, 0.0, right.x)
	for k in D.BAY_KEYS:
		var v: Node3D = game.station_mgr.bay_vehicle(k)
		v.process_mode = Node.PROCESS_MODE_DISABLED
		var at := Vector2(k % COLUMNS - (COLUMNS - 1) * 0.5, k / COLUMNS - 0.5) * GAP
		v.global_position = middle + right * at.x + back * at.y
		v.label.visible = false
		fleet.append(v)
	var carriage := fleet[4]  # at the pump, the handles at the end of a stroke
	carriage.beam.rotation.x = carriage.PUMP_ROCK
	for man: Node3D in carriage.pumpers:
		man.visible = true
	carriage.riders.visible = false
	for q in 4:
		for v in fleet:
			v.model.global_rotation = Vector3(0.0, q * PI * 0.5, 0.0)
		await _shot("game_%d" % (q * 90), 30.0)
		await _shot("close_%d" % (q * 90), 21.0)
		for k: int in [4, 9]:  # the carriage and the ladder truck have the least room
			await _shot("%s_%d" % [fleet[k].vtype, q * 90], 6.0, fleet[k].global_position)
	var tilt: Vector3 = game.camera.rotation
	game.camera.rotation.x = -PI * 0.5
	for v in fleet:
		v.model.global_rotation = Vector3(0.0, PI * 0.25, 0.0)
	await _shot("above", 22.0)
	game.camera.rotation = tilt
	quit()
