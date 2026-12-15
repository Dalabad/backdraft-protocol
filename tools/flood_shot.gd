extends SceneTree
## Flooding check (flood.gd) in a shift's town (nothing is saved): a burst pipe's water spreading from the
## house door, the stopcock and the task pictures, an engine's crew setting up the pumps and their hoses
## to the drain, the water going down; a broken hydrant's fountain; a street flooded in the rain; a crew
## shutting the water off with the wrench (test map, houses hidden).
## Shots go to the folder after "--".
##   Godot --audio-driver Dummy --path . -s res://tools/flood_shot.gd -- <out dir>
const MainScript = preload("res://scripts/core/main.gd")
const FloodScript = preload("res://scripts/world/flood.gd")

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


func _start(kind: int) -> Node3D:
	game.manual_step = true
	game.start_mission(1, 5)
	game.manual_step = true
	game.schedule = [{"t": 99999.0, "kind": "flareup"}]
	for i in game.grid.intensity.size():
		game.grid.intensity[i] = 0.0
	game.step(0.5)
	if not game.incident_dir._start_flood(kind):
		return null
	return game.floods.back()


func _run() -> void:
	root.size = Vector2i(1600, 900)
	var f := _start(FloodScript.Kind.PIPE)
	if f == null:
		print("SHOT no house fits")
		quit()
		return
	_until(func(): return false, 3.0)
	await _shot("1_start", 8.0, f.centre())
	_until(func(): return f.vol >= f.cap, 200.0)
	await _shot("2_full", 9.0, f.centre())
	await _shot("3_close", 4.0, game.cell_to_world(f.source))
	var eng: Node3D = game.station_mgr.bay_vehicle(0)
	var tap: Vector2 = game.camera.unproject_position(game.cell_to_world(f.source))
	for c in f.order:  # a wet tile no roof hides on screen
		var sp: Vector2 = game.camera.unproject_position(game.cell_to_world(c))
		if game.view.pick_cell(sp) == c:
			tap = sp
			break
	game.view.send_to_flood(eng, tap)
	var two := _until(func(): return f.pumps_running() == 2, 300.0)
	game.step(1.0)
	await _shot("4_pumps", 7.0, f.centre())
	_until(func(): return f.vol < f.cap * 0.4 or f.st != f.St.FLOODING, 200.0)
	await _shot("5_draining", 7.0, f.centre())
	f = _start(FloodScript.Kind.HYDRANT)
	if f:
		_until(func(): return false, 30.0)
		await _shot("6_hydrant", 6.0, game.cell_to_world(f.source))
	f = _start(FloodScript.Kind.DIP)
	if f:
		game.incident_dir.storm()
		game.storm.skip_ramp()
		_until(func(): return false, 3.0)
		await _shot("7_rain_dip", 7.0, f.centre())
	# The pumps close up, on the open test map.
	game.manual_step = true
	game.tmap.start()
	game.manual_step = true
	game.schedule = [{"t": 99999.0, "kind": "flareup"}]
	game.step(0.5)
	if game.incident_dir._start_flood(FloodScript.Kind.DIP):
		f = game.floods.back()
		for id in ["pump_a", "pump_b"]:
			f.tasks.get_task(id).done = true
		_until(func(): return false, 2.0)
		await _shot("8_pump_close", 2.5, game.cell_to_world(f.tasks.get_task("pump_a").cell))
	# A carrier's crew shutting the water off with the wrench, at a hydrant and at a stopcock.
	for k in [FloodScript.Kind.HYDRANT, FloodScript.Kind.PIPE]:
		game.tmap.start()
		game.manual_step = true
		game.schedule = [{"t": 99999.0, "kind": "flareup"}]
		game.step(0.5)
		if not game.incident_dir._start_flood(k):
			print("SHOT no place for kind %d" % k)
			continue
		f = game.floods.back()
		var van: Node3D = game.station_mgr.spawn_vehicle("carrier")
		var at: Vector3 = game.cell_to_world(f.tasks.get_task("shut").cell)
		game.view.send_to_flood(van, game.camera.unproject_position(at))
		var on := _until(func(): return f.tasks.get_task("shut").working(), 200.0)
		game.step(0.6)
		for blk in game.block_meshes:  # (no house hides the crew in this close-up)
			if blk:
				blk.visible = false
		await _shot("9_wrench_%d" % k, 2.2, f.tasks.get_task("shut").work_at - Vector3(0.0, 0.5, 0.0))
		game.step(0.4)
		await _shot("9_wrench_%d_b" % k, 2.2, f.tasks.get_task("shut").work_at - Vector3(0.0, 0.5, 0.0))
		print("SHOT wrench kind %d working=%s" % [k, on])
	print("SHOT done two=%s" % two)
	quit()
