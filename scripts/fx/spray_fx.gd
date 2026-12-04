extends Node3D
## Visual hose stream for one crew or engine: a solid core arc from the nozzle
## to the target wrapped in a ballistic jet of agent particles, plus a
## splash/cloud at impact. Call aim(from, to) every frame the owner sprays;
## the stream reaches out over a moment and stops shortly after the last call.

const D = preload("res://scripts/core/game_data.gd")
const SHADER = preload("res://shaders/agent_spray.gdshader")
const NOISE = preload("res://Vefects/Free Fire VFX/Textures/T_VFX_Noise_03.tga")

const GRAVITY := 9.8
const LAUNCH_ANGLE := 0.5236  # 30 degrees
const LINGER := 0.3  # seconds the stream keeps flowing after the last aim()
const REACH_TIME := 0.35  # seconds for a new stream to reach its target
const CORE_SEGMENTS := 18
const CORE_SIDES := 6

## Look per agent. Water: fast blue jet. Foam: thick white stream.
## CO2: pale gas that barely falls and billows out.
const STYLE := {
	D.Agent.WATER: {"core": Color(0.8, 0.95, 1.0), "edge": Color(0.1, 0.45, 1.0), "emission": 2.2,
		"size": 0.35, "grow": 1.6, "gravity": 1.0, "amount": 60, "splash": Color(0.7, 0.9, 1.0),
		"speed": Vector2(0.0, -2.0), "soft": 0.15, "opacity": 0.9, "core_r": 0.07, "core_end": 1.6, "core_a": 0.75},
	D.Agent.FOAM: {"core": Color(1.0, 1.0, 0.97), "edge": Color(0.75, 0.8, 0.85), "emission": 1.4,
		"size": 0.5, "grow": 2.2, "gravity": 1.0, "amount": 50, "splash": Color(1.0, 1.0, 0.95),
		"speed": Vector2(0.0, -0.8), "soft": 0.3, "opacity": 0.95, "core_r": 0.1, "core_end": 1.8, "core_a": 0.85},
	D.Agent.CO2: {"core": Color(0.95, 0.97, 1.0), "edge": Color(0.55, 0.62, 0.7), "emission": 1.2,
		"size": 0.45, "grow": 4.0, "gravity": 0.25, "amount": 45, "splash": Color(0.85, 0.9, 0.95),
		"speed": Vector2(0.3, -0.6), "soft": 0.4, "opacity": 0.6, "core_r": 0.1, "core_end": 4.0, "core_a": 0.35},
}

var agent: int = D.Agent.WATER
var jet: GPUParticles3D
var jet_pm: ParticleProcessMaterial
var splash: GPUParticles3D
var core: MeshInstance3D
var _core_mesh: ImmediateMesh
var _core_mat: StandardMaterial3D
var _from := Vector3.INF
var _to := Vector3.INF
var _reach := 0.0  # 0..1, how far along the arc the stream has reached
var _linger := 0.0
var _angle := LAUNCH_ANGLE
var _speed := 1.0
var _g := GRAVITY
var _flat_dist := 0.5


func setup(a: int) -> void:
	agent = a
	top_level = true  # owner turns to face targets; the stream aims itself
	var st: Dictionary = STYLE[a]
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	mat.set_shader_parameter("noise_texture", NOISE)
	mat.set_shader_parameter("color_core", st.core)
	mat.set_shader_parameter("color_edge", st.edge)
	mat.set_shader_parameter("emission_intensity", st.emission)
	mat.set_shader_parameter("noise_speed", st.speed)
	mat.set_shader_parameter("erosion_softness", st.soft)
	mat.set_shader_parameter("opacity", st.opacity)

	jet = GPUParticles3D.new()
	jet.amount = int(st.amount) * 2  # dense enough to read as one stream
	jet.local_coords = false
	jet.emitting = false
	jet.draw_pass_1 = _quad(float(st.size), mat)
	jet_pm = ParticleProcessMaterial.new()
	jet_pm.direction = Vector3(0, sin(LAUNCH_ANGLE), -cos(LAUNCH_ANGLE))
	jet_pm.spread = 3.0
	jet_pm.gravity = Vector3(0, -GRAVITY * float(st.gravity), 0)
	jet_pm.scale_curve = _grow_curve(float(st.grow))
	jet_pm.angle_min = -180.0
	jet_pm.angle_max = 180.0
	jet.process_material = jet_pm
	jet.visibility_aabb = AABB(Vector3(-12, -6, -12), Vector3(24, 14, 24))
	add_child(jet)

	var smat := mat.duplicate() as ShaderMaterial
	smat.set_shader_parameter("color_core", st.splash)
	splash = GPUParticles3D.new()
	splash.amount = 24
	splash.lifetime = 0.6
	splash.local_coords = false
	splash.emitting = false
	splash.draw_pass_1 = _quad(float(st.size) * 1.2, smat)
	var spm := ParticleProcessMaterial.new()
	spm.direction = Vector3.UP
	spm.spread = 70.0
	spm.initial_velocity_min = 1.0
	spm.initial_velocity_max = 2.5
	spm.gravity = Vector3(0, -GRAVITY * float(st.gravity), 0)
	spm.scale_curve = _grow_curve(float(st.grow) * 1.3)
	spm.angle_min = -180.0
	spm.angle_max = 180.0
	splash.process_material = spm
	splash.top_level = true
	add_child(splash)

	# Solid core of the stream, rebuilt in world space whenever the aim changes.
	_core_mesh = ImmediateMesh.new()
	core = MeshInstance3D.new()
	core.mesh = _core_mesh
	core.top_level = true
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_core_mat = StandardMaterial3D.new()
	_core_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_core_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_core_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_core_mat.vertex_color_use_as_albedo = true
	var cc: Color = st.core.lerp(st.edge, 0.35)
	_core_mat.albedo_color = Color(cc.r, cc.g, cc.b, float(st.core_a))
	core.material_override = _core_mat
	add_child(core)


## Point the stream from `from` (nozzle, world space) at `to` (impact, world space).
func aim(from: Vector3, to: Vector3) -> void:
	if jet == null:
		return
	var flat := Vector3(to.x - from.x, 0.0, to.z - from.z)
	global_position = from
	if flat.length() > 0.01:
		look_at(from + flat, Vector3.UP)
	var aim_changed := from.distance_to(_from) > 0.05 or to.distance_to(_to) > 0.05
	if aim_changed:
		_from = from
		_to = to
		_solve_launch()
	# Particles fly the same ballistic arc as the core, so the two read as one stream.
	jet_pm.direction = Vector3(0, sin(_angle), -cos(_angle))
	jet_pm.initial_velocity_min = _speed * 0.97
	jet_pm.initial_velocity_max = _speed * 1.03
	var life := maxf(0.2, _flat_dist / (_speed * cos(_angle)))
	if absf(life - jet.lifetime) > jet.lifetime * 0.1:  # changing lifetime restarts the system
		jet.lifetime = life
	jet.emitting = true
	splash.global_position = to
	splash.emitting = true
	if _linger <= 0.0:
		_reach = 0.0  # fresh stream: reaches out from the nozzle
	_linger = LINGER
	if aim_changed:
		_build_core()


## Launch angle and speed that land the arc on _to, height difference included.
## 30 degrees normally; steeper when the target is high above the nozzle.
func _solve_launch() -> void:
	_g = GRAVITY * float(STYLE[agent].gravity)
	_flat_dist = maxf(Vector2(_to.x - _from.x, _to.z - _from.z).length(), 0.5)
	var h := _to.y - _from.y
	_angle = clampf(maxf(LAUNCH_ANGLE, atan2(h, _flat_dist) + 0.35), LAUNCH_ANGLE, 1.3)
	var c := cos(_angle)
	var denom := maxf(2.0 * c * c * (_flat_dist * tan(_angle) - h), 0.05)
	_speed = sqrt(_g * _flat_dist * _flat_dist / denom)


func _process(delta: float) -> void:
	if _linger <= 0.0:
		return
	_linger -= delta
	if _reach < 1.0:
		_reach = minf(1.0, _reach + delta / REACH_TIME)
		_build_core()
	if _linger <= 0.0:
		jet.emitting = false
		splash.emitting = false
		_core_mesh.clear_surfaces()
		_reach = 0.0


## Point on the stream's ballistic arc, s in 0..1 (lands on the target).
func _arc(s: float) -> Vector3:
	var dir := Vector3(_to.x - _from.x, 0.0, _to.z - _from.z)
	dir = dir.normalized() if dir.length() > 0.001 else Vector3.FORWARD
	var x := s * _flat_dist
	var c := _speed * cos(_angle)
	var y := x * tan(_angle) - _g * x * x / (2.0 * c * c)
	return _from + dir * x + Vector3(0, y, 0)


func _build_core() -> void:
	_core_mesh.clear_surfaces()
	if _from == Vector3.INF or _reach <= 0.0:
		return
	var st: Dictionary = STYLE[agent]
	var r0: float = st.core_r
	var r1: float = r0 * float(st.core_end)
	var segs := maxi(2, int(CORE_SEGMENTS * _reach))
	var rings: Array = []
	for k in segs + 1:
		var s := _reach * float(k) / float(segs)
		var p := _arc(s)
		var t := (_arc(minf(1.0, s + 0.02)) - _arc(maxf(0.0, s - 0.02))).normalized()
		var side := t.cross(Vector3.UP)
		if side.length() < 0.01:
			side = Vector3.RIGHT
		side = side.normalized()
		var up := side.cross(t).normalized()
		var r := lerpf(r0, r1, s)
		var ring := PackedVector3Array()
		for j in CORE_SIDES:
			var a := TAU * float(j) / float(CORE_SIDES)
			ring.append(p + (side * cos(a) + up * sin(a)) * r)
		rings.append(ring)
	_core_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _core_mat)
	for k in segs:
		var ra: PackedVector3Array = rings[k]
		var rb: PackedVector3Array = rings[k + 1]
		# Fade towards the tip so the stream breaks up into the splash.
		var ca := Color(1, 1, 1, 1.0 - 0.6 * float(k) / float(segs))
		var cb := Color(1, 1, 1, 1.0 - 0.6 * float(k + 1) / float(segs))
		for j in CORE_SIDES:
			var j2 := (j + 1) % CORE_SIDES
			for v in [[ra[j], ca], [rb[j], cb], [rb[j2], cb], [ra[j], ca], [rb[j2], cb], [ra[j2], ca]]:
				_core_mesh.surface_set_color(v[1])
				_core_mesh.surface_add_vertex(v[0])
	_core_mesh.surface_end()


static func _quad(size: float, mat: Material) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	q.material = mat
	return q


static func _grow_curve(end_scale: float) -> CurveTexture:
	var c := Curve.new()
	c.max_value = maxf(end_scale, 1.0)
	c.add_point(Vector2(0.0, 0.6))
	c.add_point(Vector2(1.0, end_scale))
	var ct := CurveTexture.new()
	ct.curve = c
	return ct
