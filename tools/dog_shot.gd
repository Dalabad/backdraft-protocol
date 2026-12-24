extends SceneTree
## Station dog check: for every station style the dog sitting at its spot (normal zoom, closest
## zoom, close up from above and from the side beside a firefighter), standing, walking and
## playing at the hydrant fountain, saved to the folder after "--". Uses a scratch save folder
## (user://_dog_shot), never the player's saves.
##   Godot --audio-driver Dummy --path . -s res://tools/dog_shot.gd -- <out dir>
const MainScript = preload("res://scripts/core/main.gd")
const D = preload("res://scripts/core/game_data.gd")
const UnitKit = preload("res://scripts/world/unit_kit.gd")

var game: Node
var cam: Camera3D


func _initialize() -> void:
	game = MainScript.new()
	root.add_child(game)
	_run.call_deferred()


func _save(name: String) -> void:
	for i in 8:
		await process_frame
	root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0].path_join(name + ".png"))


## The game's own camera at a player's zoom.
func _shot(name: String, zoom: float, at: Vector3) -> void:
	game.camera.current = true
	game.cam_zoom = zoom
	game.view.apply_zoom()
	game.focus_camera(at)
	await _save(name)


## A close-up `size` units high, looking at `at` from the direction `from`.
func _close(name: String, size: float, at: Vector3, from: Vector3) -> void:
	cam.size = size
	cam.position = at + from.normalized() * 12.0
	cam.look_at(at)
	cam.current = true
	await _save(name)


func _run() -> void:
	root.size = Vector2i(1600, 900)
	cam = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.cull_mask &= ~D.NAME_LAYER
	root.add_child(cam)
	game.manual_step = true
	var tdir := "user://_dog_shot"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(tdir))
	game.saves.dir = tdir
	game.saves.active = 1
	game.career.load_slot()
	for style in D.STATION_STYLES:
		game.career.nodes = ["flag", "paint", "flowers", "dog", "hydrant"]
		game.career.debug_style(style)
		game.start_mission(1, 42)
		game.manual_step = true
		game.step(0.1)
		game.daylight.update(0.0)
		game.hud.visible = false
		var deco: Node3D = game.station.deco
		deco.set_process(false)
		var home: Vector3 = deco.to_global(deco.dog_home)
		var above: Vector3 = game.camera.global_basis.z
		var man := UnitKit.make_rigged("ladder_hand", game.make_mat(D.GEAR_COLOR))
		man.position = home * Vector3(1, 0, 1) + Vector3(0.75, 0, -0.1)
		man.rotation.y = -PI * 0.5
		game.world.add_child(man)
		await _shot(style + "_zoom_normal", game.CAM_SIZE, home)
		await _shot(style + "_zoom_near", 12.0, home)
		await _close(style + "_sit", 2.6, home + Vector3(0.2, 0.4, 0), above)
		await _close(style + "_sit_side", 1.8, home + Vector3(0.2, 0.4, 0), Vector3(0, 0.12, deco._lap_in))
		await _close(style + "_top", 3.0, home, Vector3(0.001, 1, 0))
		deco._sit = 0.0
		deco._pose_dog()
		await _close(style + "_stand", 2.6, home + Vector3(0.2, 0.4, 0), above)
		await _close(style + "_stand_side", 1.8, home + Vector3(0.2, 0.4, 0), Vector3(0, 0.12, deco._lap_in))
		man.visible = false
		deco._lap_left = deco._lap_time
		for i in 25:
			deco._process(0.1)
		await _close(style + "_walk_side", 1.8, deco.dog.global_position + Vector3(0, 0.3, 0), Vector3(0, 0.12, deco._lap_in))
		deco._lap_left = 0.0
		deco._start_trip()
		for i in 600:
			deco._process(0.05)
			if deco._trip == 2 and deco._play_left < 4.0:
				break
		await _close(style + "_fountain", 3.0, deco.fountain.global_position + Vector3(1.4, 0.3, 0), above)
		await _close(style + "_fountain_top", 3.0, deco.fountain.global_position + Vector3(1.4, 0.3, 0), Vector3(0.001, 1, 0))
		print("SHOT %s dog z %.2f from its lane, lap %.1f s" % [style, absf(deco.dog_home.z - game.station.bay_center(0).z), deco._lap_time])
		man.queue_free()
	quit()
