extends Node3D
## The fire on one burning tile, all made here (no imported effects): flame sheets
## (shaders/fire.gdshader), rising embers, smoke (shaders/smoke.gdshader) and, for
## electrical fires, spark bursts. set_heat() sizes it smoothly with the tile's
## intensity. The look tells the fire type apart:
##   normal: orange flames, grey smoke     oil: sooty flames, thick black smoke
##   electrical: blue-white flames and sparks, pale smoke
## Variants: "roof" (a burning building tile), "ground" (yard, road, a car), "side"
## (flames out of an exterior wall: no smoke, smaller), "car" (a burning wreck: flames
## from inside the body, set at its centre), "bin" (a burning wheelie bin: a small fire
## out of its open top).
## Ultra low quality (simple): one glowing cone instead (shared mesh, one shared material
## per fire type, unshaded, no particles, no lights), sized by the heat and stretched over
## linked tiles. shaders/fire_cone.gdshader makes it sway, pulse and flicker; CONE_LOOK
## keeps the types apart (colour, shape and motion).

const D = preload("res://scripts/core/game_data.gd")
const NoiseTex = preload("res://scripts/fx/noise_tex.gd")
const FIRE_SHADER = preload("res://shaders/fire.gdshader")
const SMOKE_SHADER = preload("res://shaders/smoke.gdshader")
const CONE_SHADER = preload("res://shaders/fire_cone.gdshader")

## Particles outside the view are not simulated: a fire the camera pans to would
## start from nothing (no smoke column for seconds). A box this big keeps them going.
const ALWAYS_SIMULATE := AABB(Vector3(-150, -10, -150), Vector3(300, 60, 300))
## Neighbour order for set_links (grid offsets: +x, -x, +z, -z).
const LINK_DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const HALF_TILE := 1.0
## Flames are made for the largest area (a whole tile linked on all sides) and thinned
## by amount_ratio, so the density stays the same however far the area stretches.
const MAX_AREA := 3.0
## Gentle breeze: smoke leans this way (world, m/s^2 on the particles).
const WIND := Vector3(0.35, 0.0, 0.15)

const LOOK := {
	D.Fire.NORMAL: {"core": Color(1.0, 0.93, 0.7), "mid": Color(1.0, 0.48, 0.1), "edge": Color(0.6, 0.08, 0.02),
		"soot": 0.0, "smoke": Color(0.36, 0.35, 0.34), "smoke_op": 0.72, "ember": Color(1.0, 0.55, 0.15)},
	D.Fire.OIL: {"core": Color(1.0, 0.75, 0.35), "mid": Color(0.95, 0.32, 0.04), "edge": Color(0.35, 0.05, 0.02),
		"soot": 0.8, "smoke": Color(0.05, 0.045, 0.045), "smoke_op": 0.92, "ember": Color(1.0, 0.45, 0.1)},
	D.Fire.ELECTRIC: {"core": Color(0.7, 0.85, 1.0), "mid": Color(0.3, 0.5, 1.0), "edge": Color(0.15, 0.1, 0.5),
		"soot": 0.0, "smoke": Color(0.3, 0.31, 0.34), "smoke_op": 0.45, "ember": Color(0.6, 0.8, 1.0)},
}
## Ultra low cones, per fire type: colour base -> tip, pace, side tongues, and shape
## (wide / tall: times the normal cone).
##   normal: yellow to orange, lively     oil: orange into a black sooty tip, squat, slow
##   electrical: white to blue, thin and tall, jumps about and flashes
const CONE_LOOK := {
	D.Fire.NORMAL: {"base": Color(1.0, 0.85, 0.2), "tip": Color(1.0, 0.25, 0.03), "speed": 1.0,
		"tongues": 3.0, "lump": 0.35, "pulse": 0.22, "jitter": 0.0, "wide": 1.0, "tall": 1.0},
	D.Fire.OIL: {"base": Color(1.0, 0.4, 0.03), "tip": Color(0.06, 0.04, 0.04), "speed": 0.6,
		"tongues": 2.0, "lump": 0.25, "pulse": 0.15, "jitter": 0.0, "wide": 1.3, "tall": 0.85},
	D.Fire.ELECTRIC: {"base": Color(0.85, 0.95, 1.0), "tip": Color(0.1, 0.3, 1.0), "speed": 1.6,
		"tongues": 5.0, "lump": 0.5, "pulse": 0.35, "jitter": 1.0, "wide": 0.75, "tall": 1.2},
}
## Per variant: flame count, flame size (m), base spread (m), smoke count.
const SHAPE := {
	"roof": {"flames": 16, "size": 1.7, "spread": 0.6, "smoke": 16, "embers": 10},
	"ground": {"flames": 12, "size": 1.3, "spread": 0.55, "smoke": 12, "embers": 6},
	"car": {"flames": 12, "size": 1.6, "spread": 0.45, "smoke": 12, "embers": 6, "lift": 0.45},
	"side": {"flames": 6, "size": 0.9, "spread": 0.25, "smoke": 0, "embers": 3},
	"bin": {"flames": 8, "size": 1.0, "spread": 0.22, "smoke": 10, "embers": 5},  # raised by grid.bin_spot
}

var variant := "roof"
var type: int = D.Fire.NORMAL
var heat := -1.0
var flames: GPUParticles3D
var embers: GPUParticles3D
var smoke: GPUParticles3D
var _flame_pm: ParticleProcessMaterial
var _smoke_pm: ParticleProcessMaterial
var _ember_pm: ParticleProcessMaterial
var _area := 1.0      # flame area relative to an isolated fire
var _links_key := ""
var cone: MeshInstance3D  # ultra low: the only node
var _cone_centre := Vector3.ZERO
var _cone_ext := Vector2.ONE  # half-width x / z of the cone's footprint (m)

static var _cone_mesh: CylinderMesh
static var _cone_mats := {}  # fire type -> StandardMaterial3D, shared by every cone


func setup(v: String, t: int, simple := false) -> void:
	variant = v
	type = t
	var look: Dictionary = LOOK[t]
	var shape: Dictionary = SHAPE[v]
	if simple:
		_make_cone(look, shape)
		set_heat(0.5)
		return
	flames = _flames(look, shape)
	flames.position.y = float(shape.get("lift", 0.0))
	add_child(flames)
	embers = _embers(look, shape)
	add_child(embers)
	if int(shape.smoke) > 0:
		smoke = _smoke(look, shape)
		smoke.name = "BlackSmoke" if t == D.Fire.OIL else "Smoke"
		add_child(smoke)
	if t == D.Fire.ELECTRIC and v != "side":
		add_child(_sparks())
	set_heat(0.5)


## Size with the tile's heat (0..1): more, bigger, taller flames and more smoke.
func set_heat(h: float) -> void:
	if absf(h - heat) < 0.04:
		return
	heat = h
	_apply()


## Join up with burning neighbours on the same surface: the flames spread to the tile
## edge on each linked side, so a row of burning tiles reads as one fire front.
## linked[k] / dy[k]: neighbour LINK_DIRS[k] burns, and its surface height minus ours
## (on a pitched roof the flames follow the slope towards it).
func set_links(linked: Array[bool], dy: Array[float]) -> void:
	var key := str(linked) + str(dy)
	if key == _links_key:
		return
	_links_key = key
	var sp: float = SHAPE[variant].spread
	var xmax := HALF_TILE if linked[0] else sp
	var xmin := -HALF_TILE if linked[1] else -sp
	var zmax := HALF_TILE if linked[2] else sp
	var zmin := -HALF_TILE if linked[3] else -sp
	var ymin := 0.0
	var ymax := 0.0
	for k in 4:
		if linked[k]:
			ymin = minf(ymin, dy[k] * 0.5)  # the shared edge sits halfway between
			ymax = maxf(ymax, dy[k] * 0.5)
	var centre := Vector3((xmin + xmax) * 0.5, (ymin + ymax) * 0.5, (zmin + zmax) * 0.5)
	var ext := Vector3((xmax - xmin) * 0.5, (ymax - ymin) * 0.5, (zmax - zmin) * 0.5)
	if cone:
		_cone_centre = Vector3(centre.x, float(SHAPE[variant].get("lift", 0.0)) + centre.y, centre.z)
		_cone_ext = Vector2(ext.x, ext.z)
		_apply()
		return
	_flame_pm.emission_shape_offset = centre
	_flame_pm.emission_box_extents = ext + Vector3(0, 0.05, 0)
	_ember_pm.emission_shape_offset = centre
	_ember_pm.emission_box_extents = ext + Vector3(0, 0.3, 0)
	_area = minf(ext.x * ext.z / (sp * sp), MAX_AREA)
	_apply()


func _apply() -> void:
	var h := heat
	var shape: Dictionary = SHAPE[variant]
	if cone:
		var cl: Dictionary = CONE_LOOK[type]
		var tall := float(shape.size) * lerpf(0.8, 1.6, h) * float(cl.tall)
		var wide := lerpf(1.1, 1.4, h) * float(cl.wide)  # a bit past the emission box, like the flames
		cone.scale = Vector3(_cone_ext.x * wide, tall, _cone_ext.y * wide)
		cone.position = _cone_centre + Vector3(0, tall * 0.5, 0)
		return
	var k := lerpf(0.55, 1.25, h)
	flames.amount_ratio = lerpf(0.4, 1.0, h) * _area / MAX_AREA
	_flame_pm.scale_min = float(shape.size) * k * 0.8
	_flame_pm.scale_max = float(shape.size) * k * 1.15
	_flame_pm.initial_velocity_min = lerpf(0.6, 1.2, h)
	_flame_pm.initial_velocity_max = lerpf(1.0, 2.0, h)
	embers.amount_ratio = lerpf(0.2, 1.0, h) * _area / MAX_AREA
	if smoke:
		smoke.amount_ratio = lerpf(0.35, 1.0, h)
		_smoke_pm.scale_min = lerpf(1.0, 1.6, h)
		_smoke_pm.scale_max = lerpf(1.4, 2.4, h)


## Ultra low: the shared unit cone (1 m tall, radius 1, centred; rings so its side can
## bulge) and its fire type's shared material.
func _make_cone(look: Dictionary, shape: Dictionary) -> void:
	if _cone_mesh == null:
		_cone_mesh = CylinderMesh.new()
		_cone_mesh.top_radius = 0.0
		_cone_mesh.bottom_radius = 1.0
		_cone_mesh.height = 1.0
		_cone_mesh.radial_segments = 12
		_cone_mesh.rings = 3
		_cone_mesh.cap_bottom = false
	if not _cone_mats.has(type):
		var cl: Dictionary = CONE_LOOK[type]
		var m := ShaderMaterial.new()
		m.shader = CONE_SHADER
		m.set_shader_parameter("base_color", cl.base)
		m.set_shader_parameter("tip_color", cl.tip)
		for k in ["speed", "tongues", "lump", "pulse", "jitter"]:
			m.set_shader_parameter(k, cl[k])
		_cone_mats[type] = m
	cone = MeshInstance3D.new()
	cone.name = "Cone"
	cone.mesh = _cone_mesh
	cone.material_override = _cone_mats[type]
	cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var sp: float = shape.spread
	_cone_ext = Vector2(sp, sp)
	_cone_centre = Vector3(0, float(shape.get("lift", 0.0)), 0)
	add_child(cone)


func _flame_material(look: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = FIRE_SHADER
	m.set_shader_parameter("noise_tex", NoiseTex.get_tex(11, 5.0))
	m.set_shader_parameter("core_color", look.core)
	m.set_shader_parameter("mid_color", look.mid)
	m.set_shader_parameter("edge_color", look.edge)
	m.set_shader_parameter("soot", look.soot)
	m.set_shader_parameter("emission", 3.2 if type != D.Fire.ELECTRIC else 1.5)
	return m


func _flames(look: Dictionary, shape: Dictionary) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "Flames"
	p.amount = int(shape.flames * MAX_AREA)
	p.lifetime = 0.85
	p.randomness = 0.4
	p.local_coords = false
	p.visibility_aabb = ALWAYS_SIMULATE
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	var sp: float = shape.spread
	pm.emission_box_extents = Vector3(sp, 0.05, sp)
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 8.0
	pm.gravity = Vector3(0, 1.5, 0)  # hot gas rises faster and faster
	pm.damping_min = 0.5
	pm.damping_max = 1.0
	var sc := Curve.new()  # swell, then shrink to a tip
	sc.add_point(Vector2(0.0, 0.55))
	sc.add_point(Vector2(0.3, 1.0))
	sc.add_point(Vector2(1.0, 0.25))
	var ct := CurveTexture.new()
	ct.curve = sc
	pm.scale_curve = ct
	p.process_material = pm
	_flame_pm = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.75, 1.0)
	q.center_offset = Vector3(0, 0.45, 0)  # grows up from where it is born
	q.material = _flame_material(look)
	p.draw_pass_1 = q
	return p


func _embers(look: Dictionary, shape: Dictionary) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "Embers"
	p.amount = int(shape.embers * MAX_AREA)
	p.lifetime = 2.2
	p.randomness = 0.6
	p.local_coords = false
	p.visibility_aabb = ALWAYS_SIMULATE
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	var sp: float = shape.spread
	pm.emission_box_extents = Vector3(sp, 0.3, sp)
	_ember_pm = pm
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 25.0
	pm.initial_velocity_min = 1.5
	pm.initial_velocity_max = 3.2
	pm.gravity = WIND + Vector3(0, 0.4, 0)
	pm.damping_min = 0.4
	pm.damping_max = 0.9
	pm.turbulence_enabled = true  # curl-noise drift
	pm.turbulence_noise_strength = 1.2
	pm.turbulence_noise_scale = 2.5
	pm.turbulence_influence_min = 0.05
	pm.turbulence_influence_max = 0.15
	pm.scale_min = 0.5
	pm.scale_max = 1.2
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 1))
	fade.set_color(1, Color(1, 1, 1, 0))
	var gt := GradientTexture1D.new()
	gt.gradient = fade
	pm.color_ramp = gt
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.06, 0.06)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.vertex_color_use_as_albedo = true
	m.albedo_color = (look.ember as Color) * 4.0
	q.material = m
	p.draw_pass_1 = q
	return p


func _smoke(look: Dictionary, shape: Dictionary) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	var oil := type == D.Fire.OIL
	p.amount = int(shape.smoke) + (12 if oil else 0)
	p.lifetime = 6.0 if oil else 5.0
	p.randomness = 0.3
	p.local_coords = false
	p.draw_order = GPUParticles3D.DRAW_ORDER_VIEW_DEPTH
	p.visibility_aabb = ALWAYS_SIMULATE
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.position.y = 0.6
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = float(shape.spread)
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 10.0
	pm.initial_velocity_min = 1.2 if not oil else 1.6
	pm.initial_velocity_max = 2.0 if not oil else 2.6
	pm.gravity = WIND + Vector3(0, 0.25, 0)
	pm.damping_min = 0.25
	pm.damping_max = 0.5
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.angular_velocity_min = -25.0
	pm.angular_velocity_max = 25.0
	var sc := Curve.new()  # billows out as it rises
	sc.max_value = 4.0
	sc.add_point(Vector2(0.0, 0.7))
	sc.add_point(Vector2(1.0, 3.2 if oil else 2.6))
	var ct := CurveTexture.new()
	ct.curve = sc
	pm.scale_curve = ct
	p.process_material = pm
	_smoke_pm = pm
	var q := QuadMesh.new()
	q.size = Vector2(1.6, 1.6)
	var m := ShaderMaterial.new()
	m.shader = SMOKE_SHADER
	m.set_shader_parameter("noise_tex", NoiseTex.get_tex(23, 4.0))
	m.set_shader_parameter("smoke_color", look.smoke)
	m.set_shader_parameter("glow_color", look.mid)
	m.set_shader_parameter("opacity", look.smoke_op)
	m.set_shader_parameter("glow", 0.06 if oil else 0.18)
	q.material = m
	p.draw_pass_1 = q
	return p


## Electrical fire: bursts of blue-white sparks and a flickering blue light.
func _sparks() -> Node3D:
	var root := Node3D.new()
	root.name = "ElectricSparks"
	root.position.y = 0.6
	var p := GPUParticles3D.new()
	p.amount = 48
	p.lifetime = 0.6
	p.explosiveness = 0.85
	p.randomness = 0.5
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.6
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 180.0
	pm.initial_velocity_min = 2.5
	pm.initial_velocity_max = 6.0
	pm.gravity = Vector3(0, -12, 0)
	pm.scale_min = 0.6
	pm.scale_max = 1.4
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.09, 0.09)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.albedo_color = Color(0.75, 0.9, 1.0)
	m.emission_enabled = true
	m.emission = Color(0.4, 0.7, 1.0)
	m.emission_energy_multiplier = 8.0
	q.material = m
	p.draw_pass_1 = q
	root.add_child(p)
	var light := OmniLight3D.new()
	light.light_color = Color(0.45, 0.65, 1.0)
	light.omni_range = 4.0
	light.light_energy = 0.7
	light.add_to_group("spark_lights")
	root.add_child(light)
	return root


## A short white burst of steam where an agent knocked a fire out (frees itself).
static func steam_puff(parent: Node, pos: Vector3) -> void:
	var p := GPUParticles3D.new()
	p.amount = 14
	p.lifetime = 2.2
	p.one_shot = true
	p.explosiveness = 0.7
	p.local_coords = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.5
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 30.0
	pm.initial_velocity_min = 1.0
	pm.initial_velocity_max = 2.2
	pm.gravity = WIND + Vector3(0, 0.3, 0)
	pm.damping_min = 0.8
	pm.damping_max = 1.2
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	var sc := Curve.new()
	sc.max_value = 4.0
	sc.add_point(Vector2(0.0, 0.5))
	sc.add_point(Vector2(1.0, 2.0))
	var ct := CurveTexture.new()
	ct.curve = sc
	pm.scale_curve = ct
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(1.0, 1.0)
	var m := ShaderMaterial.new()
	m.shader = SMOKE_SHADER
	m.set_shader_parameter("noise_tex", NoiseTex.get_tex(23, 4.0))
	m.set_shader_parameter("smoke_color", Color(0.92, 0.93, 0.95))
	m.set_shader_parameter("glow", 0.0)
	m.set_shader_parameter("opacity", 0.55)
	q.material = m
	p.draw_pass_1 = q
	parent.add_child(p)
	p.global_position = pos
	p.emitting = true
	p.finished.connect(p.queue_free)
