extends SceneTree
## Cone warning lamps on the debug test map (nothing is saved): a gas leak's road closed by cones, seen
## by day, at night (two shots apart in time, so the flashes differ; then from higher up, every lamp lit) and under a storm sky by day. Shots go to the folder
## after "--".
##   Godot --audio-driver Dummy --path . -s res://tools/cone_lamp_shot.gd -- <out dir>
const MainScript = preload("res://scripts/core/main.gd")
const ConeLamp = preload("res://scripts/fx/cone_lamp.gd")

var game: Node


func _initialize() -> void:
	game = MainScript.new()
	root.add_child(game)
	_run.call_deferred()


## A view from a camera of its own (a close-up, or `high` over the site), low over the road beside the cone row (no trees in the way).
func _shot(name: String, at: Vector3, wait := 10, high := false) -> void:
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.fov = 40.0
	cam.look_at_from_position(at + (Vector3(5.0, 7.0, 5.0) if high else Vector3(1.4, 1.3, 1.4)), at + Vector3(0, 0.2, 0))
	cam.make_current()
	game._refresh_tiles()
	for i in wait:
		await process_frame
	root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0].path_join(name + ".png"))
	cam.queue_free()


## Line every cone lamp's flash up to start now, so a shot catches them all lit.
func _flash_all_now() -> void:
	var t := Time.get_ticks_msec() / 1000.0 / ConeLamp.PERIOD
	for n in game.find_children("*", "Node3D", true, false):
		if n.get_script() == ConeLamp:
			n.phase = t - floorf(t)


func _run() -> void:
	root.size = Vector2i(1600, 900)
	game.manual_step = true
	game.tmap.start()
	game.manual_step = true
	game.schedule = [{"t": 99999.0, "kind": "flareup"}]
	for i in game.grid.intensity.size():
		game.grid.intensity[i] = 0.0
	game.step(0.5)
	if not game.incident_dir.gas_leak():
		print("SHOT no house fits")
		quit()
		return
	var f: Node3D = game.gas_leaks[0]
	var van: Node3D = game.station_mgr.spawn_vehicle("carrier")
	game.view.send_to_gas(van, game.camera.unproject_position(f.centre()))
	var t := 0.0
	while t < 300.0 and not f.road_closed:
		if f.st == f.St.LEAKING:
			f.level = clampf(f.level, 0.2, 0.25)
		game.step(0.1)
		t += 0.1
	var cones: Array = f.tasks.get_task("cone_a").props if f.tasks.get_task("cone_a") else []
	var at: Vector3 = cones[0].global_position if not cones.is_empty() else f.centre()
	game.daylight.update(0.0)
	await _shot("1_day", at)
	game.daylight.update(300.0)
	await _shot("2_night_a", at)
	await _shot("3_night_b", at, 12)
	_flash_all_now()
	await _shot("3_night_high", at, 3, true)
	game.daylight.update(0.0)
	game.daylight.set_overcast(1.0)  # (the test map has no cloud layer: the storm sky alone)
	await _shot("4_storm", at)
	print("SHOT done closed=%s dark=%.2f cones=%d" % [f.road_closed, game.daylight.dark, cones.size()])
	quit()
