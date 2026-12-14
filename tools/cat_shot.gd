extends SceneTree
## Cat-in-a-tree check on the debug test map (nothing is saved): the cat waiting with the child
## under the tree, a carrier crew's ladder with the climber up and the hand-over, then the ladder
## truck's basket fetching a second cat. Shots go to the folder after "--".
##   Godot --audio-driver Dummy --path . -s res://tools/cat_shot.gd -- <out dir>
const MainScript = preload("res://scripts/core/main.gd")

var game: Node


func _initialize() -> void:
	game = MainScript.new()
	root.add_child(game)
	_run.call_deferred()


func _shot(name: String, zoom: float, at: Vector3) -> void:
	game.cam_zoom = zoom
	game.view.apply_zoom()
	game.focus_camera(at)
	game._refresh_tiles()
	for i in 10:
		await process_frame
	root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0].path_join(name + ".png"))


func _until(cond: Callable, max_s: float) -> bool:
	var t := 0.0
	while t < max_s and not cond.call():
		game.step(0.1)
		t += 0.1
	return cond.call()


func _run() -> void:
	root.size = Vector2i(1600, 900)
	game.manual_step = true
	game.tmap.start()
	game.manual_step = true
	game.schedule = [{"t": 99999.0, "kind": "flareup"}]
	for i in game.grid.intensity.size():
		game.grid.intensity[i] = 0.0
	game.step(0.5)
	if not game.incident_dir.cat_call():
		print("SHOT no tree")
		quit()
		return
	var k: Node3D = game.cat_calls[0]
	await _shot("1_waiting", 9.0, k.trunk)
	var van: Node3D = game.station_mgr.spawn_vehicle("carrier")
	game.view.send_to_cat(van, game.camera.unproject_position(k.cat.global_position))
	_until(func(): return k.st == k.St.CREW, 240.0)
	_until(func(): return k.t >= k.T_RAISE + k._t_climb + 0.2, 20.0)
	await _shot("2_climber_up", 7.0, k.trunk)
	_until(func(): return k.t >= k.T_RAISE + 2.0 * k._t_climb + k.T_GRAB + k.T_WALK + k.T_HAND, 20.0)
	await _shot("3_handed_over", 7.0, k.trunk)
	_until(func(): return not game.cat_calls.has(k), 60.0)
	game.difficulty = 0
	if not game.incident_dir.cat_call():
		quit()
		return
	var k2: Node3D = game.cat_calls.back()
	var lad: Node3D = game.station_mgr.spawn_vehicle("ladder")
	lad.ladder.set_mode(lad.ladder.Mode.RESCUE)
	lad.order_move(k2.tile, k2.cat)
	var got := _until(func(): return k2.st == k2.St.BASKET, 300.0)
	await _shot("4_basket", 11.0, k2.trunk)
	_until(func(): return k2.st == k2.St.LEAVING, 200.0)
	await _shot("5_basket_down", 11.0, k2.trunk)
	print("SHOT done basket=%s st=%d" % [got, k2.st])
	quit()
