extends SceneTree
## Incident badges and the wrong agent sign in the city (nothing is saved): a house fire and a bin fire
## behind a building, a crash, a car fire, and an engine crew holding the wrong agent at an oil fire, each
## at the normal zoom and zoomed out. Shots go to the folder after "--"; the word after it goes in front
## of the file names.
##   Godot --audio-driver Dummy --path . -s res://tools/marker_shot.gd -- <out dir> [prefix]
const MainScript = preload("res://scripts/core/main.gd")
const D = preload("res://scripts/core/game_data.gd")

var game: Node
var ahead: Vector2i  # one tile toward the camera


func _initialize() -> void:
	game = MainScript.new()
	root.add_child(game)
	_run.call_deferred()


func _shot(name: String, zoom: float, at: Vector3) -> void:
	game.cam_zoom = zoom
	game.view.apply_zoom()
	game.focus_camera(at)
	game._refresh_tiles()
	for i in 45:
		await process_frame
	var args := OS.get_cmdline_user_args()
	root.get_texture().get_image().save_png(args[0].path_join((args[1] + "_" if args.size() > 1 else "") + name + ".png"))


func _both(name: String, at: Vector3) -> void:
	await _shot(name, game.CAM_SIZE, at)
	await _shot(name + "_far", 60.0, at)


func _clear() -> void:
	for i in game.grid.intensity.size():
		game.grid.intensity[i] = 0.0


## Tile c lies behind a building as the camera looks now, its flames well below the edge in front.
func _covered(c: Vector2i) -> bool:
	var m = game.site_markers
	return m.behind_building(m._flame_foot(c) + Vector3(0.0, 1.6, 0.0))


func _run() -> void:
	root.size = Vector2i(1600, 900)
	game.manual_step = true
	game.district = "elm"
	game.career.nodes = ["bin", "grass", "car_fire", "fuel_leak", "electric"]
	game.start_mission(1, 5)
	game.schedule = [{"t": 99999.0, "kind": "flareup"}]
	game.step(0.5)
	_clear()
	game.hud.clear_callouts()
	var g = game.grid
	var z: Vector3 = game.camera.global_transform.basis.z
	ahead = Vector2i(int(signf(z.x)), int(signf(z.z)))
	# A fire on a roof that a higher one hides.
	var hot := Vector2i(-1, -1)
	for i in g.mat.size():
		var c: Vector2i = g.cell_of(i)
		if g.bld[i] >= 0 and game.site_markers._hidden([c]):
			hot = c
			break
	if hot.x >= 0:
		g.ignite(hot, D.Fire.NORMAL, 0.8, true, true, true)
		await _both("1_house_hidden", game.cell_to_world(hot))
	else:
		print("SHOT no hidden house")
	_clear()
	# Bin fires until one stands behind a building.
	var bin: Node3D = null
	for k in 60:
		if not game.incident_dir.bin_fire("house"):
			break
		var f: Node3D = game.bin_fires.back()
		if _covered(f.tile):
			bin = f
			break
		_clear()
		f.clear()
	if bin != null:
		await _both("2_bin_hidden", bin.position)
	else:
		print("SHOT no hidden bin")
	_clear()
	# A lawn burning behind a building.
	for k in 60:
		if not game.incident_dir.grass_fire():
			break
		var f: Node3D = game.grass_fires.back()
		if _covered(f.tile):
			await _both("6_grass_hidden", f.position)
			break
		_clear()
		game.step(0.3)
	_clear()
	game.incident_dir.accident(1, false)
	if not game.accidents.is_empty():
		await _both("3_crash", game.accidents.back().centre())
	if game.incident_dir.car_fire():
		await _both("4_car", game.car_fires.back().centre())
	_clear()
	# Water on an oil fire: the engine's crew holds it.
	var e: Node3D = game.station_mgr.spawn_vehicle("engine")
	var oil := Vector2i(-1, -1)
	for i in g.mat.size():
		var c: Vector2i = g.cell_of(i)
		if g.bld[i] >= 0 and g.building_is_house[g.bld[i]] and Vector2(c - e.cell).length() < 14.0 \
				and g.in_bounds(c + ahead * 2) and g.bld[g.idx(c + ahead)] < 0 and g.bld[g.idx(c + ahead * 2)] < 0:
			oil = c
			break
	g.spread_mult = 0.0
	g.ignite(oil, D.Fire.OIL, 0.8, true, true, true)
	e.order_move(oil)
	var t := 0.0
	while t < 120.0 and not e.attack.holding:
		g.fuel[g.idx(oil)] = 1.0
		game.step(0.1)
		t += 0.1
	await _shot("5_wrong_agent", game.CAM_SIZE, e.attack.position)
	await _shot("5_wrong_agent_far", 60.0, e.attack.position)
	await _shot("5_wrong_agent_near", 14.0, e.attack.position)
	print("SHOT done holding=%s" % e.attack.holding)
	quit()
