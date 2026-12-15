extends Node3D
## Storm (a "storm" alarm, Incidents node 10; see D.STORM_RAMP and on): a storm front rolls in. The sky
## turns overcast (cloud_fx.gd), rain falls and lightning flashes; after D.STORM_TIME it clears again.
## While it rains grid.rain slows every fire (D.RAIN_*). During the storm it starts storm calls through
## incident_director.gd: lightning on a roof, lightning on a lawn (grass fire), a car skidding on the wet
## road (crash), the wind blowing a tree over (fallen tree), the rain flooding a street or a cellar
## (flood). They skip the incident cap, but at most
## D.STORM_MAX_OPEN of them are open at once. The storm counts as one incident while it lasts.
## advance(dt) runs the storm from main.gd _tick_mission (frames and test steps alike); the rain, the
## lightning bolts, the flashes and the thunder are scenery, made only with game.fx_enabled.

const D = preload("res://scripts/core/game_data.gd")
const CloudFx = preload("res://scripts/fx/cloud_fx.gd")

enum St { COMING, RAGING, CLEARING }

const RAIN_AMOUNT := 3200          # rain streaks over the view at full rain
const RAIN_TOP := 22.0             # metres above the ground the drops start
const RAIN_SPEED := 24.0           # m/s
const RAIN_SLANT := Vector3(0.12, 0.0, 0.05)  # the wind blows the rain a little sideways
const BOLT_TIME := 0.45            # seconds a bolt shows (it flickers twice)
const BOLT_TOP := 60.0             # metres up where a bolt starts
const BOLT_LIGHT := 9.0            # energy of the light at a bolt's foot
const THUNDER_DELAY := Vector2(0.4, 2.2)  # seconds between a far flash and its thunder

var game: Node
var st: int = St.COMING
var t := 0.0                       # seconds in the current state
var rain := 0.0                    # 0..1, fed to grid.rain and the rain sound
var calls_left := 0                # storm calls still to come
var next_call := D.STORM_FIRST_CALL
var calls: Array = []              # [kind, what]: each storm call started (see open_calls)
var kinds_started: Array[String] = []
var _next_flash := 2.0
var _cover0 := CloudFx.FAIR_COVER  # the cloud cover before the storm, back after it
var _fx := false
var _rain: GPUParticles3D
var _rain_pm: ParticleProcessMaterial
var _bolts: Array = []             # [MeshInstance3D, OmniLight3D, age]
var _bolt_mat: StandardMaterial3D
var _flash := 0.0
var _thunder: Array = []           # [seconds left, near]


func setup(g: Node) -> void:
	game = g
	calls_left = game.rng.randi_range(D.STORM_CALLS_MIN, D.STORM_CALLS_MAX)
	_fx = game.fx_enabled and not game.manual_step
	if is_instance_valid(game.clouds):
		_cover0 = game.clouds.cover
		game.clouds.set_cover(1.0, D.STORM_RAMP)
	if _fx:
		_make_rain()
		_bolt_mat = StandardMaterial3D.new()
		_bolt_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_bolt_mat.albedo_color = Color(2.2, 2.4, 3.0)  # past 1: the glow blooms it
		_bolt_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_bolt_mat.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	_thunder.append([1.0, false])


## Skip the build-up (Debug menu): full rain and clouds now, the first storm call and a flash at once.
func skip_ramp() -> void:
	if st != St.COMING:
		return
	st = St.RAGING
	t = 0.0
	rain = 1.0
	next_call = 0.5
	_next_flash = 0.0
	if is_instance_valid(game.clouds):
		game.clouds.set_cover(1.0, 1.0)
		game.clouds.wet = maxf(game.clouds.wet, 0.4)


## One step of the storm (game seconds).
func advance(dt: float) -> void:
	t += dt
	match st:
		St.COMING:
			rain = clampf(t / D.STORM_RAMP, 0.0, 1.0)
			if t >= D.STORM_RAMP:
				st = St.RAGING
				t = 0.0
		St.RAGING:
			rain = 1.0
			next_call -= dt
			if next_call <= 0.0 and calls_left > 0:
				if open_calls() < D.STORM_MAX_OPEN and _start_call():
					calls_left -= 1
					next_call = game.rng.randf_range(D.STORM_CALL_GAP_MIN, D.STORM_CALL_GAP_MAX)
				else:
					next_call = D.STORM_CALL_RETRY
			if t >= D.STORM_TIME:
				st = St.CLEARING
				t = 0.0
				calls_left = 0  # calls that found no place by now stay away
				if is_instance_valid(game.clouds):
					game.clouds.set_cover(_cover0, D.STORM_CLEAR)
		St.CLEARING:
			rain = 1.0 - clampf(t / D.STORM_CLEAR, 0.0, 1.0)
	game.grid.rain = rain
	game.audio.rain_level = rain
	if st != St.CLEARING or t < D.STORM_CLEAR * 0.5:
		_next_flash -= dt
		if _next_flash <= 0.0 and rain > 0.5:
			_next_flash = game.rng.randf_range(D.STORM_FLASH_MIN, D.STORM_FLASH_MAX)
			_far_flash()
	if st == St.CLEARING and t >= D.STORM_CLEAR:
		game.grid.rain = 0.0
		game.audio.rain_level = 0.0
		game.incident_dir.on_storm_over(self)


## Storm calls still open: a lit roof still burning, a grass fire still burning, a crash not yet
## cleared, a fallen tree still across the road, a flood not yet pumped away.
func open_calls() -> int:
	var n := 0
	for c in calls:
		match str(c[0]):
			"roof":
				var grid = game.grid
				if (grid.building_tiles[int(c[1])] as Array).any(func(x): return grid.is_burning(x)):
					n += 1
			"grass":
				if is_instance_valid(c[1]) and c[1].burning():
					n += 1
			"crash":
				if is_instance_valid(c[1]) and game.accidents.has(c[1]):
					n += 1
			"fallen":
				if is_instance_valid(c[1]) and game.fallen_trees.has(c[1]) and c[1].open():
					n += 1
			"flood":
				if is_instance_valid(c[1]) and game.floods.has(c[1]) and c[1].open():
					n += 1
	return n


## Start one storm call: the first is always lightning on a roof; then any kind the station has
## bought, not the same as the last one. False if none found a place now.
func _start_call() -> bool:
	var kinds: Array[String] = ["roof"]
	if not kinds_started.is_empty():
		if game.incident_on("grass"):
			kinds.append("grass")
		if game.incident_on("fuel_leak"):
			kinds.append("crash")
		if game.incident_on("fallen") and not game.demo:  # (the autopilot doesn't clear trees)
			kinds.append("fallen")
		if game.incident_on("flood") and not game.demo:  # (nor pump water away)
			kinds.append("flood")
		if kinds.size() > 1:
			kinds.erase(kinds_started.back())
	kinds.shuffle()
	for k in kinds:
		if _start(k):
			kinds_started.append(k)
			return true
	return false


func _start(kind: String) -> bool:
	var dir = game.incident_dir
	match kind:
		"roof":
			var b: int = dir.lightning_roof()
			if b < 0:
				return false
			calls.append(["roof", b])
			var hit := Vector3.ZERO
			for c in game.grid.building_tiles[b]:
				if game.grid.is_burning(c):
					hit = game.cell_to_world(c)
			strike(hit + Vector3(0, 3.0 * maxi(1, dir._storeys(b)), 0))
		"grass":
			if not dir.grass_fire("Dispatch: Lightning hit the grass, it is on fire! The rain slows it: send a troop carrier with fire beaters, or an engine."):
				return false
			var f: Node3D = game.grass_fires.back()
			calls.append(["grass", f])
			strike(game.cell_to_world(f.tile))
		"crash":
			if not dir.accident(1, false, "Dispatch: A car skidded on the wet road and crashed! 1 trapped: send a rescue crew to cut them free."):
				return false
			calls.append(["crash", game.accidents.back()])
		"fallen":
			if not dir.fallen_tree("Dispatch: The wind blew a tree over, it blocks the road! Send a troop carrier to saw it up."):
				return false
			calls.append(["fallen", game.fallen_trees.back()])
		"flood":
			if not dir.storm_flood():
				return false
			calls.append(["flood", game.floods.back()])
	return true


# ---------------------------------------------------------------- scenery

## A lightning bolt down to world point `at`: a jagged white line, a bright flash and a near thunder crack.
func strike(at: Vector3) -> void:
	_thunder.append([0.05, true])
	if not _fx:
		return
	var right: Vector3 = game.camera.global_basis.x if game.camera else Vector3.RIGHT
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _bolt_mat)
	var pts: Array[Vector3] = []
	var p := at + Vector3(randf_range(-4, 4), BOLT_TOP, randf_range(-4, 4))
	var steps := 24
	var side := 1.0
	for k in steps + 1:
		var f := float(k) / steps
		var q := p.lerp(at, f)
		if k > 0 and k < steps:  # zigzag: each kink to the other side of the line
			side = -side
			q += right * side * randf_range(0.5, 1.4) + Vector3(randf_range(-1.5, 1.5), 0.0, randf_range(-1.5, 1.5))
		pts.append(q)
	_strip(im, pts, right, 0.4)
	for start in [7, 14]:  # two branches off the main bolt
		var fork: Array[Vector3] = [pts[start]]
		var out := right * (1.0 if start == 7 else -1.0)
		for k in 5:
			fork.append(fork.back() + Vector3(0, -2.5, 0) + out * randf_range(0.6, 1.5) * (1.0 if k % 2 == 0 else 0.3))
		_strip(im, fork, right, 0.2)
	im.surface_end()
	var mi := MeshInstance3D.new()
	mi.mesh = im
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	var light := OmniLight3D.new()
	light.light_color = Color(0.8, 0.85, 1.0)
	light.omni_range = 30.0
	light.light_energy = BOLT_LIGHT
	add_child(light)
	light.global_position = at + Vector3(0, 4.0, 0)
	_bolts.append([mi, light, 0.0])
	_flash = 1.0


## A flat band of `width` metres along `pts`, facing the camera (its right vector `right`).
func _strip(im: ImmediateMesh, pts: Array[Vector3], right: Vector3, width: float) -> void:
	for k in pts.size() - 1:
		var w0 := right * width * 0.5 * (1.0 - 0.4 * k / pts.size())
		var w1 := right * width * 0.5 * (1.0 - 0.4 * (k + 1) / pts.size())
		var a := pts[k]
		var b := pts[k + 1]
		for v in [a - w0, a + w0, b + w1, a - w0, b + w1, b - w1]:
			im.surface_add_vertex(v)


## Lightning somewhere in the clouds: the sky lights up, thunder follows.
func _far_flash() -> void:
	_flash = maxf(_flash, randf_range(0.45, 0.8))
	_thunder.append([randf_range(THUNDER_DELAY.x, THUNDER_DELAY.y), false])


func _make_rain() -> void:
	_rain_pm = ParticleProcessMaterial.new()
	_rain_pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_rain_pm.emission_box_extents = Vector3(30, 0.5, 30)
	_rain_pm.direction = (Vector3.DOWN + RAIN_SLANT).normalized()
	_rain_pm.spread = 2.0
	_rain_pm.initial_velocity_min = RAIN_SPEED * 0.9
	_rain_pm.initial_velocity_max = RAIN_SPEED * 1.1
	_rain_pm.gravity = Vector3.ZERO
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.78, 0.84, 0.95, 0.32)
	m.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	m.billboard_keep_scale = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	var q := QuadMesh.new()
	q.size = Vector2(0.05, 1.1)
	q.material = m
	_rain = GPUParticles3D.new()
	_rain.amount = RAIN_AMOUNT
	_rain.lifetime = RAIN_TOP / RAIN_SPEED
	_rain.process_material = _rain_pm
	_rain.draw_pass_1 = q
	_rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rain.amount_ratio = 0.0
	_rain.local_coords = true  # the drops move with the camera
	add_child(_rain)


func _process(delta: float) -> void:
	if game == null or not _fx:
		return
	# Rain over the view: the drops live in the emitter's space (local_coords), so they move with
	# the camera; the box is turned with the camera and covers the screen at any zoom. A drop
	# RAIN_TOP up shows on screen where the ground RAIN_TOP / tan(pitch) further away lies, so the
	# box reaches that much past the near edge of the view (towards the camera) to fill the top too.
	if game.camera:
		var s: float = game.camera.size
		var aspect: float = get_viewport().get_visible_rect().size.aspect() if get_viewport() else 16.0 / 9.0
		var tilt: float = absf(game.camera.global_rotation.x)
		var depth: float = s * 0.5 / sin(tilt)       # half the view's depth on the ground
		var lift: float = RAIN_TOP / tan(tilt)       # how far a falling drop sweeps over the ground
		var yaw := Basis(Vector3.UP, game.camera.global_rotation.y)
		var fwd: Vector3 = -yaw.z                    # on the ground, away from the camera
		_rain.global_transform = Transform3D(yaw, game.cam_target - fwd * lift * 0.5 + Vector3(0, RAIN_TOP, 0))
		_rain_pm.emission_box_extents = Vector3(s * aspect * 0.55, 0.5, depth * 1.1 + lift * 0.5)
		var r: float = s * aspect + depth + lift
		_rain.visibility_aabb = AABB(Vector3(-r, -RAIN_TOP - 4.0, -r), Vector3(r * 2.0, RAIN_TOP + 8.0, r * 2.0))
	# Zoomed in, fewer drops: the same count over a small patch of ground would look too dense.
	_rain.amount_ratio = rain * (clampf(game.camera.size / 40.0, 0.4, 1.0) if game.camera else 1.0)
	_rain.emitting = rain > 0.01
	# Bolts flicker twice, then go.
	for b in _bolts.duplicate():
		b[2] += delta
		var age: float = b[2]
		var on := age < 0.08 or (age > 0.14 and age < 0.3)
		(b[0] as Node3D).visible = on
		(b[1] as OmniLight3D).light_energy = BOLT_LIGHT * (1.0 if on else 0.25) * (1.0 - age / BOLT_TIME)
		if age >= BOLT_TIME:
			(b[0] as Node).queue_free()
			(b[1] as Node).queue_free()
			_bolts.erase(b)
	_flash = maxf(0.0, _flash - delta * 3.0)
	var fl := _flash
	if _flash > 0.3 and fmod(_flash, 0.25) < 0.08:
		fl *= 0.4  # a short flicker in the flash
	if game.daylight:
		game.daylight.set_flash(fl)
	for th in _thunder.duplicate():
		th[0] -= delta
		if th[0] <= 0.0:
			_thunder.erase(th)
			game.audio.play_ui("thunder_near" if th[1] else "thunder", -2.0 if th[1] else randf_range(-12.0, -6.0))


func _exit_tree() -> void:
	if game and game.daylight:
		game.daylight.set_flash(0.0)
