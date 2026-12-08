extends Node
## Logs where frame time goes, every 2 s. Only added when the game starts
## with --perf-log (see main.gd), e.g. a tablet test build.
## --perf-ablate: once a mission has run 10 s, switches each script's _process
## off for a few seconds and logs the frame time without it.
## --perf-bench: starts mission 1 (seed 42) by itself, keeps the camera still, and
## logs the average frame time over 3 x 10 s, then quits. Same scene every run.

const PHASE_S := 4.0

var _t := 0.0
var _playing_s := 0.0
var _ablate := false
var _phases := []  # [label, nodes to switch off, hide world]
var _phase := -1
var _phase_t := 0.0
var _frames := 0
var _usec := 0
var _last_us := 0


var _bench := false
var _bench_t := 0.0
var _bench_frames := 0
var _bench_usec := 0
var _bench_round := 0


func _ready() -> void:
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	_ablate = "--perf-ablate" in OS.get_cmdline_args()
	_bench = "--perf-bench" in OS.get_cmdline_args()
	_last_us = Time.get_ticks_usec()
	if _bench:
		get_parent().start_mission.call_deferred(1, 42)
	for a in OS.get_cmdline_args():
		if a.begins_with("--perf-shadow="):
			_shadow_mode = a.get_slice("=", 1)
	if _shadow_mode != "":
		_apply_shadow.call_deferred()


var _shadow_mode := ""


## Bench variant: sun/moon shadow cascades (off, 1, 2, 4).
func _apply_shadow() -> void:
	var d = get_parent().daylight
	for l: DirectionalLight3D in [d.sun, d.moon]:
		match _shadow_mode:
			"off": l.shadow_enabled = false
			"1": l.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
			"2": l.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
			"4": l.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	print("PERF shadow mode ", _shadow_mode)


## Bench rounds: each hides one kind of thing in the world for its 10 s.
const BENCH := ["baseline", "shadows", "baseline"]
var _bench_hidden := []


func _bench_step(real: float, frame_us: int) -> void:
	var game := get_parent()
	if game.state != game.State.PLAYING:
		return
	_bench_t += real
	if _bench_t < 3.0:  # let it settle
		return
	_bench_frames += 1
	_bench_usec += frame_us
	if _bench_t < 10.0:
		return
	print("PERF bench %-10s hidden %5d: frame=%.1fms (%d frames) drawn=%d" % [BENCH[_bench_round], _bench_hidden.size(),
		_bench_usec / 1000.0 / _bench_frames, _bench_frames, Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)])
	for n in _bench_hidden:
		if is_instance_valid(n):
			if n is Light3D and BENCH[_bench_round] == "shadows":
				n.shadow_enabled = true
			else:
				n.visible = true
	_bench_hidden.clear()
	_bench_round += 1
	_bench_t = 0.0
	_bench_frames = 0
	_bench_usec = 0
	if _bench_round >= BENCH.size():
		print("PERF bench done")
		_bench = false
		return
	var kind: String = BENCH[_bench_round]
	if kind == "world":
		_bench_hidden.append(_world())
	elif kind == "heavy" or kind == "light":
		_split_by_tris(kind == "heavy", _bench_hidden)
	elif kind == "shadows":
		_bench_pick(get_tree().root, kind)
	elif kind == "buildings":
		for b in game.block_meshes:
			if b and b.visible:
				_bench_hidden.append(b)
	elif kind == "vegetation" or kind == "signals":
		var f := "vegetation.gd" if kind == "vegetation" else "signals.gd"
		for c in _world().get_children():
			if c.get_script() and c.get_script().resource_path.get_file() == f:
				_bench_hidden.append(c)
	elif kind != "baseline":
		_bench_pick(_world(), kind)
	for n in _bench_hidden:
		if n is Light3D and kind == "shadows":
			n.shadow_enabled = false
		else:
			n.visible = false


func _bench_pick(n: Node, kind: String) -> void:
	var hit := false
	match kind:
		"labels": hit = n is Label3D and n.visible
		"meshes": hit = n is MeshInstance3D and n.visible
		"particles": hit = (n is GPUParticles3D or n is CPUParticles3D) and n.visible
		"shadows": hit = n is Light3D and n.shadow_enabled
		"lights": hit = (n is OmniLight3D or n is SpotLight3D) and n.visible
	if hit:
		_bench_hidden.append(n)
	for c in n.get_children():
		_bench_pick(c, kind)


func _process(delta: float) -> void:
	var now := Time.get_ticks_usec()
	var frame_us := now - _last_us
	_last_us = now
	var real := delta / maxf(Engine.time_scale, 0.001)
	if _bench:
		_bench_step(real, frame_us)
		return
	if _ablate:
		_ablate_step(real, frame_us)
		return
	_t += real
	if _t < 2.0:
		return
	_t = 0.0
	var vp := get_viewport().get_viewport_rid()
	print("PERF fps=%d process=%.1fms physics=%.1fms render_cpu=%.1fms render_gpu=%.1fms draws=%d prims=%d objs=%d nodes=%d size=%s" % [
		Engine.get_frames_per_second(),
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		RenderingServer.viewport_get_measured_render_time_cpu(vp),
		RenderingServer.viewport_get_measured_render_time_gpu(vp),
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
		Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		get_viewport().get_visible_rect().size])


func _ablate_step(real: float, frame_us: int) -> void:
	var game := get_parent()
	if _phase < 0:
		if game.state == game.State.PLAYING:
			_playing_s += real
		if _playing_s < 10.0:
			return
		_build_phases()
		_start_phase(0)
		return
	_phase_t += real
	if _phase_t > 1.0:  # skip the first second of each phase
		_frames += 1
		_usec += frame_us
	if _phase_t < PHASE_S:
		return
	print("PERF ablate %-28s frame=%.1fms (%d frames)" % [_phases[_phase][0], _usec / 1000.0 / maxi(_frames, 1), _frames])
	_end_phase(_phase)
	if _phase + 1 < _phases.size():
		_start_phase(_phase + 1)
	else:
		print("PERF ablate done")
		_ablate = false


func _build_phases() -> void:
	var groups := {}
	_collect(get_tree().root, groups)
	var everything := []
	for k in groups:
		everything.append_array(groups[k])
	_phases.append(["baseline", [], false])
	_phases.append(["all _process off", everything, false])
	_phases.append(["world hidden", [], true])
	var kinds := {}
	_count_kinds(get_tree().root, kinds)
	print("PERF kinds ", kinds)
	_phases.append(["heavy half of models hidden", "heavy", false])
	_phases.append(["light half of models hidden", "light", false])
	_phases.append(["cars hidden", "cars", false])
	_phases.append(["pedestrians hidden", "people", false])
	_phases.append(["cars + pedestrians hidden", "cars_people", false])
	_phases.append(["baseline again", [], false])


func _collect(n: Node, out: Dictionary) -> void:
	if n != self and n.is_processing() and n.get_script() != null:
		var key: String = n.get_script().resource_path.get_file()
		if not out.has(key):
			out[key] = []
		out[key].append(n)
	for c in n.get_children():
		_collect(c, out)


func _world() -> Node3D:
	for c in get_parent().get_children():
		if c is Node3D and c.get_child_count() > 1000:
			return c
	return null


var _toggled := []


func _count_kinds(n: Node, out: Dictionary) -> void:
	for k in ["MeshInstance3D", "MultiMeshInstance3D", "OmniLight3D", "SpotLight3D", "DirectionalLight3D", "GPUParticles3D", "CPUParticles3D", "Label3D", "Sprite3D", "CSGShape3D"]:
		if n.is_class(k):
			out[k] = out.get(k, 0) + 1
	if n is GeometryInstance3D and n.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
		out["casts_shadow"] = out.get("casts_shadow", 0) + 1
	for c in n.get_children():
		_count_kinds(c, out)


func _find(n: Node, kind: String, out: Array) -> void:
	match kind:
		"shadows":
			if n is Light3D and n.shadow_enabled:
				out.append(n)
		"lights":
			if (n is OmniLight3D or n is SpotLight3D) and n.visible:
				out.append(n)
		"particles":
			if (n is GPUParticles3D or n is CPUParticles3D) and n.visible:
				out.append(n)
		"heavy", "light":
			if n == get_tree().root:
				_split_by_tris(kind == "heavy", out)
				return
		"cars", "people", "cars_people":
			var f := ""
			if n.get_script() != null:
				f = n.get_script().resource_path.get_file()
			var want := (f == "traffic.gd" and kind != "people") or (f == "pedestrians.gd" and kind != "cars")
			if want and n is Node3D and n.visible:
				out.append(n)
				return
		"far":
			if n is GeometryInstance3D and n.visible:
				var cam := get_viewport().get_camera_3d()
				if cam and cam.global_position.distance_to(n.global_position) > 40.0:
					out.append(n)
	for c in n.get_children():
		_find(c, kind, out)


func _start_phase(i: int) -> void:
	_phase = i
	_phase_t = 0.0
	_frames = 0
	_usec = 0
	_toggled = []
	if _phases[i][1] is String:
		_find(get_tree().root, _phases[i][1], _toggled)
		for n in _toggled:
			if n is Light3D and _phases[i][1] == "shadows":
				n.shadow_enabled = false
			else:
				n.visible = false
		print("PERF phase %s: %d nodes" % [_phases[i][0], _toggled.size()])
		return
	for n in _phases[i][1]:
		if is_instance_valid(n):
			n.set_process(false)
	if _phases[i][2] and _world():
		_world().visible = false


func _end_phase(i: int) -> void:
	for n in _toggled:
		if is_instance_valid(n):
			if n is Light3D and _phases[i][1] == "shadows":
				n.shadow_enabled = true
			else:
				n.visible = true
	if _phases[i][1] is String:
		return
	for n in _phases[i][1]:
		if is_instance_valid(n):
			n.set_process(true)
	if _phases[i][2] and _world():
		_world().visible = true


var _tri_cache := {}


func _tris(gi: GeometryInstance3D) -> int:
	var m: Mesh = gi.mesh if gi is MeshInstance3D else null
	if m == null:
		return 0
	if not _tri_cache.has(m):
		_tri_cache[m] = m.get_faces().size() / 3
	return _tri_cache[m]


func _visible_meshes(n: Node, out: Array) -> void:
	if n is Node3D and not n.visible:
		return
	if n is MeshInstance3D and n.mesh != null:
		out.append(n)
	for c in n.get_children():
		_visible_meshes(c, out)


## Hides half of the visible models: the half with the most triangles
## (heavy) or the fewest (light). Same object count, very different triangles.
func _split_by_tris(heavy: bool, out: Array) -> void:
	var all := []
	_visible_meshes(_world(), all)
	var rows := []
	var total := 0
	for gi in all:
		var t := _tris(gi)
		total += t
		rows.append([t, gi])
	rows.sort_custom(func(a, b): return a[0] > b[0])
	var half := rows.size() / 2
	var part := rows.slice(0, half) if heavy else rows.slice(half)
	var hidden := 0
	for r in part:
		hidden += r[0]
		out.append(r[1])
	print("PERF split %s: hides %d of %d models, %d of %d triangles" % ["heavy" if heavy else "light", part.size(), rows.size(), hidden, total])
