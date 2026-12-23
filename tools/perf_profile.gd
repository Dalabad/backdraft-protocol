extends "res://tools/promo_shot.gd"
## Measures staged scenes: frame time, script time, render CPU and GPU time. Uses the staging and the
## scratch save folder of promo_shot.gd, never the player's saves.
##   Godot --audio-driver Dummy --disable-vsync [--gpu-index 1] --path . -s res://tools/perf_profile.gd -- <scene> <quality 0..3> [mode] [zoom]
## Scenes: calm (day, nothing on), fire (night, three engines at a block), storm (fire under a storm), menu.
## Modes: frame (default); gpu (the scene frozen, one render setting changed at a time, each next to a fresh baseline);
##   script (time of each script's _process, and of some functions called on their own);
##   hold (runs on for 8 s, for a profiler attached with --remote-debug).

const WARM_S := 1.0
const RUN_S := 3.0

var quality := 2
var mode := "frame"
var zoom := 30.0
var scene_name := ""
var fire_b := -1


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	scene_name = args[0]
	quality = int(args[1])
	if args.size() > 2:
		mode = args[2]
	if args.size() > 3:
		zoom = float(args[3])
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	_run.call_deferred(scene_name)


func _run(scene: String) -> void:
	save_dir = "user://_perf_" + scene
	_setup()
	game.settings.values.merge({"quality": quality, "labels": true, "arrows": true}, true)
	game.settings.apply()
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	await _frames(3)
	var t0 := Time.get_ticks_usec()
	match scene:
		"calm": _shift(0, FLEET, true)
		"fire", "storm": _stage_fire(scene == "storm")
		"menu": game.start_demo()
	print("PERF gpu=%s api=%s size=%s quality=%d scene=%s zoom=%.0f staged in %.1f s" % [RenderingServer.get_video_adapter_name(),
		RenderingServer.get_current_rendering_driver_name(), DisplayServer.window_get_size(), quality, scene, zoom, (Time.get_ticks_usec() - t0) / 1e6])
	if scene != "menu":
		_look(_centre(fire_b) if fire_b >= 0 else game.station.bay_center(2), zoom)
	game.visuals_dirty = true
	game.manual_step = false
	await _seconds(WARM_S)
	match mode:
		"frame": await _measure("all")
		"gpu": await _gpu_variants(args_after_mode())
		"script": await _script_times()
		"hold": await _seconds(8.0)
	print("PERF done")
	quit()


func _stage_fire(with_storm: bool) -> void:
	_shift(0 if with_storm else 2, FLEET, true)
	fire_b = _building(8, 14.0, D.Fire.NORMAL)
	_burn(fire_b, 0.9)
	var sent := _send_engines(fire_b)
	_arrive(sent, fire_b, 0.9)
	_hook_up(sent, fire_b)
	if with_storm:
		game.manual_step = false
		game.incident_dir.storm()
		game.manual_step = true
		game.storm.skip_ramp()
		game.storm.next_call = 99999.0
		game.clouds.set_cover(1.0, 0.0)
		_step(2.0)
		game.clouds.wet = 1.0


func _seconds(s: float) -> void:
	var until := Time.get_ticks_msec() + int(s * 1000.0)
	while Time.get_ticks_msec() < until:
		if fire_b >= 0:
			_burn_quietly()
		await process_frame


## Keep the staged block burning without forcing a visual refresh.
func _burn_quietly() -> void:
	for c in game.grid.building_tiles[fire_b]:
		var i: int = game.grid.idx(c)
		game.grid.fuel[i] = maxf(game.grid.fuel[i], 1.0)
		game.grid.intensity[i] = 0.9


## One line: frame time (mean, median, 99th percentile, worst), then the means of its parts, in ms.
func _measure(label: String, secs := RUN_S) -> float:
	var vp := root.get_viewport_rid()
	var ft: Array[float] = []
	var cpu := 0.0
	var gpu := 0.0
	var proc := 0.0
	var until := Time.get_ticks_msec() + int(secs * 1000.0)
	var last := Time.get_ticks_usec()
	while Time.get_ticks_msec() < until:
		if fire_b >= 0:
			_burn_quietly()
		await process_frame
		var now := Time.get_ticks_usec()
		ft.append((now - last) / 1000.0)
		last = now
		cpu += RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu()
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp)
		proc += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	var n := ft.size()
	var mean: float = ft.reduce(func(a, b): return a + b, 0.0) / n
	ft.sort()
	print("PERF %-22s frame %6.2f  p50 %6.2f  p99 %6.2f  max %6.2f | script %5.2f  rcpu %5.2f  gpu %6.2f | draws %5d objs %5d prims %8d" % [
		label, mean, ft[n / 2], ft[int(n * 0.99)], ft[-1], proc / n, cpu / n, gpu / n,
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])
	return mean


func _all(hit: Callable) -> Array:
	var out: Array = []
	var stack: Array[Node] = [game]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if hit.call(n):
			out.append(n)
		stack.append_array(n.get_children())
	return out


var _took := {}   # script file -> [usec in all, calls, worst usec]
var _driven := {}  # Node -> script file, for every node whose _process this tool calls itself


## Calls every node's _process from here and clocks it, so no profiler slows the scripts down.
func _script_times() -> void:
	for n in _all(func(n): return n.is_processing() and n.get_script() != null and n.has_method("_process")):
		_drive(n)
	var added := func(n: Node) -> void: _pick_up.call_deferred(n)
	node_added.connect(added)
	var frames := 0
	var until := Time.get_ticks_msec() + 4000
	var worst: Array = []
	var last := Time.get_ticks_usec()
	var span := last
	while Time.get_ticks_msec() < until:
		if fire_b >= 0:
			_burn_quietly()
		await process_frame
		frames += 1
		var now := Time.get_ticks_usec()
		var dt := minf((now - last) / 1e6, 0.1) * Engine.time_scale
		last = now
		var sum := 0
		for n in _driven.keys():
			if not is_instance_valid(n) or not n.is_inside_tree():
				_driven.erase(n)
				continue
			var key: String = _driven[n]
			n.set_process(true)
			var a := Time.get_ticks_usec()
			n._process(dt)
			var us := Time.get_ticks_usec() - a
			if not n.is_processing():
				_driven.erase(n)
			n.set_process(false)
			var row: Array = _took.get_or_add(key, [0, 0, 0])
			row[0] += us
			row[1] += 1
			row[2] = maxi(row[2], us)
			sum += us
		worst.append(sum)
	node_added.disconnect(added)
	var secs := (Time.get_ticks_usec() - span) / 1e6
	worst.sort()
	var all_us: int = worst.reduce(func(a, b): return a + b, 0)
	print("PERF script: %d frames in %.1f s, all _process %.2f ms a frame, p99 %.2f, worst %.2f" % [frames, secs,
		all_us / 1000.0 / frames, worst[int(frames * 0.99)] / 1000.0, worst[-1] / 1000.0])
	var keys := _took.keys()
	keys.sort_custom(func(a, b): return _took[a][0] > _took[b][0])
	for k in keys.slice(0, 16):
		print("PERF   %6.3f ms a frame  %5.1f ms a second  worst call %6.2f ms  %5.1f calls  %s" % [_took[k][0] / 1000.0 / frames,
			_took[k][0] / 1000.0 / secs, _took[k][2] / 1000.0, float(_took[k][1]) / frames, k])
	var Fi = load("res://scripts/ui/fire_indicators.gd")
	var g = game
	var calls := {
		"fire_vis.refresh (each sim tick)": func(): g.fire_vis.refresh(),
		"grid.tick (each sim tick)": func(): g.grid.tick(),
		"vegetation.refresh (each sim tick)": func(): g.vegetation.refresh(),
		"pedestrians.on_sim_tick (each sim tick)": func(): g.pedestrians.on_sim_tick(),
		"fire_vis.flicker_sparks": func(): g.fire_vis.flicker_sparks(),
		"fire_vis.loudness": func(): g.fire_vis.loudness(),
		"fire_indicators.group_fires": func(): Fi.group_fires(g),
		"grid.burning_count": func(): g.grid.burning_count(),
		"grid.fire_sites": func(): g.grid.fire_sites(),
		"incident_dir.run_schedule": func(): g.incident_dir.run_schedule(),
		"view.update_hover": func(): g.view.update_hover(),
		"daylight.update": func(): g.daylight.update(g.light_time()),
		"hud.refresh": func(): g.hud.refresh(),
		"play_controls.refresh_top": func(): g.hud.play_controls.refresh_top(),
		"job_bar.refresh": func(): g.hud.job_bar.refresh(),
		"bay_shop.refresh_shop": func(): g.hud.bay_shop.refresh_shop(),
		"play_controls.refresh_actions": func(): g.hud.play_controls.refresh_actions(),
		"audio.update": func(): g.audio.update(0.016),
		"career.can_unlock_any": func(): g.career.can_unlock_any(),
		"saves.get_value (reads the file)": func(): g.saves.get_value("settings", "quality", 0),
	}
	var n_tiles: int = g.grid.mat.size()
	calls.merge({
		"  part: ground.set_tile x3 per tile": func():
			for i in n_tiles:
				g.ground.set_tile(i, "char_amount", 0.0)
				g.ground.set_tile(i, "heat", g.grid.intensity[i])
				g.ground.set_tile(i, "oil", 0.0),
		"  part: ground texture upload": func():
			g.ground._dirty["dyn"] = true
			g.ground.commit(),
		"  part: 3 shader parameters per block": func():
			for b in g.block_meshes:
				if b:
					b.set_instance_shader_parameter("char_amount", 0.0)
					b.set_instance_shader_parameter("heat", 0.0)
					b.set_instance_shader_parameter("oil", 0.0),
		"  part: put out unlit tiles": func():
			for i in n_tiles:
				if g.grid.intensity[i] <= 0.0:
					g.fire_labels[i].visible = false
					g.fire_vis._set_fire_fx(i, "", Vector3.ZERO)
					g.fire_lights[i].visible = false
					for k in 4:
						g.fire_vis._set_fx_slot(g.side_fx, g.side_fx_keys, i * 4 + k, "", Vector3.ZERO),
		"  part: building labels": func():
			for b in g.grid.building_names.size():
				g.building_labels[b].modulate = Color(1, 1, 1)
				g.building_labels[b].text = g.grid.building_names[b],
	})
	print("PERF tiles %d, blocks %d, fire lights %d, nodes %d, street lamps %d" % [n_tiles, g.block_meshes.filter(func(b): return b != null).size(),
		g.fire_lights.size(), Performance.get_monitor(Performance.OBJECT_NODE_COUNT), g.street_lamps.size()])
	for name in calls:
		var a := Time.get_ticks_usec()
		for k in 10:
			calls[name].call()
		print("PERF call %7.3f ms  %s" % [(Time.get_ticks_usec() - a) / 10000.0, name])


func _pick_up(n) -> void:
	if is_instance_valid(n) and n.is_inside_tree() and n.is_processing() and n.get_script() != null and n.has_method("_process"):
		_drive(n)


func _drive(n: Node) -> void:
	if n is Window:
		return
	_driven[n] = n.get_script().resource_path.get_file()
	n.set_process(false)


## Variant names after the zoom argument limit the "gpu" mode to those.
func args_after_mode() -> PackedStringArray:
	return OS.get_cmdline_user_args().slice(4)


## Mean GPU, render CPU and frame time (ms) over `secs`.
func _sample(secs: float) -> Array:
	var vp := root.get_viewport_rid()
	var gpu := 0.0
	var cpu := 0.0
	var n := 0
	var a := Time.get_ticks_usec()
	var until := a + int(secs * 1e6)
	while Time.get_ticks_usec() < until:
		await process_frame
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp)
		cpu += RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu()
		n += 1
	return [gpu / n, cpu / n, (Time.get_ticks_usec() - a) / 1000.0 / n]


func _plain(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	return m


func _gpu_variants(only: PackedStringArray) -> void:
	var g = game
	g.paused = true
	await _seconds(1.0)
	var suns: Array = [g.daylight.sun, g.daylight.moon]
	var casters: Array = _all(func(n): return n is MeshInstance3D and n.is_visible_in_tree() and n.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	var small: Array = casters.filter(func(m): return m.get_aabb().get_longest_axis_size() < 1.0)
	var lamps: Array = _all(func(n): return (n is OmniLight3D or n is SpotLight3D) and n.is_visible_in_tree())
	var labels: Array = _all(func(n): return n is Label3D and n.is_visible_in_tree())
	var parts: Array = _all(func(n): return (n is GPUParticles3D or n is CPUParticles3D) and n.is_visible_in_tree())
	var atlas: int = g.settings.QUALITY[quality].atlas
	var msaa := root.msaa_3d
	var scale := root.scaling_3d_scale
	var ground_mats: Array = g.ground.meshes.map(func(m): return m.material_override)
	var grey := _plain(Color(0.4, 0.42, 0.38))
	var shadow_mode: int = g.daylight.sun.directional_shadow_mode
	print("PERF gpu mode: %d shadow casters (%d under 1 m), %d lamps, %d labels, %d particle systems, shadow mode %d" % [
		casters.size(), small.size(), lamps.size(), labels.size(), parts.size(), shadow_mode])
	var show := func(list: Array, on: bool) -> void:
		for n in list:
			n.visible = on
	var variants := {
		"shadows off": [func(): for l in suns: l.shadow_enabled = false,
			func(): for l in suns: l.shadow_enabled = quality >= 2],
		"shadow 1 split": [func(): for l in suns: l.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL,
			func(): for l in suns: l.directional_shadow_mode = shadow_mode],
		"shadow 2 splits": [func(): for l in suns: l.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS,
			func(): for l in suns: l.directional_shadow_mode = shadow_mode],
		"shadow atlas half": [func(): RenderingServer.directional_shadow_atlas_set_size(atlas / 2, true),
			func(): RenderingServer.directional_shadow_atlas_set_size(atlas, true)],
		"small things cast none": [func(): for m in small: m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
			func(): for m in small: m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON],
		"msaa off": [func(): root.msaa_3d = Viewport.MSAA_DISABLED, func(): root.msaa_3d = msaa],
		"glow off": [func(): g.daylight.env.glow_enabled = false, func(): g.daylight.env.glow_enabled = quality >= 2],
		"render scale 0.75": [func(): root.scaling_3d_scale = 0.75, func(): root.scaling_3d_scale = scale],
		"render scale 0.5": [func(): root.scaling_3d_scale = 0.5, func(): root.scaling_3d_scale = scale],
		"plain ground shader": [func(): for m in g.ground.meshes: m.material_override = grey,
			func(): for k in ground_mats.size(): g.ground.meshes[k].material_override = ground_mats[k]],
		"plain building shader": [func(): for b in g.block_meshes: if b: b.material_override = grey,
			func(): for b in g.block_meshes: if b: b.material_override = g.building_mat],
		"lamps off": [func(): show.call(lamps, false), func(): show.call(lamps, true)],
		"labels off": [func(): show.call(labels, false), func(): show.call(labels, true)],
		"particles off": [func(): show.call(parts, false), func(): show.call(parts, true)],
		"vegetation off": [func(): g.vegetation.visible = false, func(): g.vegetation.visible = true],
		"props and signs off": [func(): show.call([g.street_props, g.traffic_lights], false), func(): show.call([g.street_props, g.traffic_lights], true)],
		"hud off": [func(): g.hud.visible = false, func(): g.hud.visible = true],
		"world off": [func(): g.world.visible = false, func(): g.world.visible = true],
	}
	var before: Array = await _sample(1.2)
	print("PERF baseline gpu %.2f rcpu %.2f frame %.2f ms" % before)
	for name in variants:
		if not only.is_empty() and not name.replace(" ", "_") in only:
			continue
		variants[name][0].call()
		await _seconds(0.3)
		var at: Array = await _sample(0.8)
		var draws := Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		variants[name][1].call()
		await _seconds(0.3)
		var after: Array = await _sample(0.8)
		print("PERF %-24s gpu %6.2f (saves %6.2f)  rcpu %5.2f (saves %5.2f)  frame %6.2f (saves %6.2f)  draws %5d" % [name,
			at[0], (before[0] + after[0]) * 0.5 - at[0], at[1], (before[1] + after[1]) * 0.5 - at[1],
			at[2], (before[2] + after[2]) * 0.5 - at[2], draws])
		before = after
	print("PERF baseline gpu %.2f rcpu %.2f frame %.2f ms" % before)
