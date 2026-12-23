extends "res://tests/test_base.gd"
## The loading screen: starts a second game through it, from the first frame to the menu.

const SAVE_DIR := "user://_test_loading"


func _loading_tests() -> void:
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	check("the game starts with the loading screen",
		ProjectSettings.get_setting("application/run/main_scene") == "res://scenes/loading.tscn")
	check("the splash picture exists", FileAccess.file_exists(ProjectSettings.get_setting("application/boot_splash/image")))
	var tree := Engine.get_main_loop() as SceneTree
	var screen: Node = load("res://scenes/loading.tscn").instantiate()
	screen.before_start = func(g: Node) -> void: g.saves.dir = SAVE_DIR
	tree.root.add_child(screen)
	check("four vehicles wait below the logo", screen._cars.size() == 4)
	check("nothing of the hose is laid at first", screen.shown == 0.0)
	var bare := _bare_crossings(screen)
	var bridges_down := true
	var began := Time.get_ticks_msec()
	var back := false        # the hose got shorter
	var early := false       # the vehicles left before the hose was laid and the game was up
	var half_running := false  # the game ran before it was complete
	var closest := INF
	var hydrant := INF       # smallest distance of a vehicle to it
	var laid_ms := 0
	var last := 0.0
	var started: Node = null
	while is_instance_valid(screen) and Time.get_ticks_msec() - began < 60000:
		await tree.process_frame
		if not is_instance_valid(screen) or screen.is_queued_for_deletion():
			continue
		started = screen.game
		back = back or screen.shown < last
		last = screen.shown
		if started and not screen.ready_to_go and started.can_process():
			half_running = true
		if screen.leaving >= 0.0:
			if laid_ms == 0:
				laid_ms = Time.get_ticks_msec() - began
			early = early or last < 1.0 or not started.can_process()
			for k in screen._cars.size():
				var car: Node3D = screen._cars[k][0]
				if car.position.z > screen.HOSE_Z - screen.BRIDGE_HALF - 0.4:
					for b in 2:
						bridges_down = bridges_down and screen._bridges[k * 2 + b][1] >= screen.BRIDGE_SECS
			var shapes := _outlines(screen._cars)
			closest = minf(closest, _gap(shapes))
			hydrant = minf(hydrant, _to_hydrant(shapes, Vector2(screen.HYDRANT.x, screen.HYDRANT.z)) - screen.HYDRANT_R)
	check("the loading screen takes itself away", not is_instance_valid(screen))
	check("the hose only ever grows", not back)
	check("the hose takes its two seconds", laid_ms >= 2000, str(laid_ms))
	check("the vehicles leave once the hose is laid and the game runs", not early and laid_ms > 0)
	check("a half-built game does not run", not half_running)
	check("the vehicles keep clear of each other on their way out", closest > 0.0, "%.2f" % closest)
	check("and of the hydrant", hydrant > 0.0, "%.2f" % hydrant)
	check("every wheel crosses the hose on a hose bridge", bare == "", bare)
	check("the bridges lie before the first wheel comes", bridges_down)
	check("the menu is up, with its city behind it", started != null and started.demo and started.hud.menu_panel.visible \
		and started.world != null and started.block_meshes.size() == started.grid.mat.size())
	check("the game no longer waits for the screen", started != null and started.loading == null and not tree.root.disable_3d)
	tree.current_scene = null
	started.free()
	Engine.time_scale = 1.0
	await tree.process_frame
	game.settings.apply()  # the second game applied its own language
	for f in DirAccess.get_files_at(SAVE_DIR):
		DirAccess.remove_absolute(SAVE_DIR.path_join(f))
	DirAccess.remove_absolute(SAVE_DIR)


## Wheels that would roll over the bare hose ("" if none): every tyre of the kit's models followed over it.
func _bare_crossings(screen: Node) -> String:
	var node := Node3D.new()
	var bad := ""
	for k in screen.VEHICLES.size():
		var v: Dictionary = screen.VEHICLES[k]
		var mesh: Mesh = (screen._cars[k][1] as MeshInstance3D).mesh
		var feet := {}  # points where tyres touch the ground, thinned out
		for i in mesh.get_surface_count():
			if UnitKitScript._part_of(mesh, i) == "tire":
				for p: Vector3 in mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]:
					if p.y < 0.06:
						feet[p.snapped(Vector3(0.02, 1.0, 0.1))] = true
		var before := {}
		for n in 1201:
			screen.drive(node, v, n / 1200.0)
			for f: Vector3 in feet:
				var at := node.transform * f
				if before.get(f, INF) < screen.HOSE_Z and at.z >= screen.HOSE_Z:
					var on: bool = v.bridges.any(func(x: float) -> bool: return absf(at.x - x) < screen.BRIDGE_W * 0.5)
					if not on:
						bad = "%s at %.2f" % [v.model, at.x]
				before[f] = at.z
		if feet.is_empty():
			bad = "%s has no tyres" % v.model
	node.free()
	return bad


## The vehicles' outlines seen from above.
func _outlines(cars: Array) -> Array:
	var shapes: Array = []
	for c in cars:
		var box: AABB = (c[1] as MeshInstance3D).mesh.get_aabb()
		var pts := PackedVector2Array()
		for q in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
			var p: Vector3 = (c[0] as Node3D).transform * (box.position + Vector3(box.size.x * q.x, 0, box.size.z * q.y))
			pts.append(Vector2(p.x, p.z))
		shapes.append(pts)
	return shapes


func _to_hydrant(shapes: Array, at: Vector2) -> float:
	var best := INF
	for s: PackedVector2Array in shapes:
		if Geometry2D.is_point_in_polygon(at, s):
			return -1.0
		for i in 4:
			best = minf(best, at.distance_to(Geometry2D.get_closest_point_to_segment(at, s[i], s[(i + 1) % 4])))
	return best


## Smallest distance between two outlines (below 0: they overlap).
func _gap(shapes: Array) -> float:
	var best := INF
	for a in shapes.size():
		for b in range(a + 1, shapes.size()):
			if not Geometry2D.intersect_polygons(shapes[a], shapes[b]).is_empty():
				return -1.0
			for i in 4:
				for j in 4:
					var near := Geometry2D.get_closest_points_between_segments(shapes[a][i], shapes[a][(i + 1) % 4],
						shapes[b][j], shapes[b][(j + 1) % 4])
					best = minf(best, near[0].distance_to(near[1]))
	return best
