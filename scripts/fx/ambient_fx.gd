extends Node3D
## Atmosphere, all made in code: cloud shadows drifting by day (a global shader value
## the ground and building shaders read), bird flocks by day and fireflies over the
## yards at night, smoking chimneys on some houses, spinning roof fans on some flat
## roofs, blinking red aviation lights on tall buildings at night, a waving flag (red, the
## logo's helmet on it) on the station's hose tower and leaves blowing along the streets. Scenery only: never in tests.

const D = preload("res://scripts/core/game_data.gd")
const UnitKit = preload("res://scripts/world/unit_kit.gd")
const BuildingKit = preload("res://scripts/world/building_kit.gd")
const HELMET := preload("res://assets/ui/flag_helmet.svg")  # the logo's helmet, on the station flag

const CLOUD_WIND := Vector2(0.9, 0.35)  # m/s
const CHIMNEY_SHARE := 0.3
const FAN_SHARE := 0.12
const FLOCKS := 2
const BIRDS := 7

var game: Node
var grid
var rng := RandomNumberGenerator.new()
var chimneys: Array = []     # {smoke: GPUParticles3D, i: tile index}
var fans: Array[Node3D] = []
var av_lights: Array[MeshInstance3D] = []
var av_on: StandardMaterial3D
var av_off: StandardMaterial3D
var fireflies: Array[GPUParticles3D] = []
var birds: MultiMeshInstance3D
var flocks: Array = []       # {centre: Vector3, r: float, speed: float, a: float}
var leaves: GPUParticles3D
var _cloud := Vector2.ZERO
var _t := 0.0


func setup(g: Node) -> void:
	game = g
	grid = g.grid
	rng.seed = int(grid.rng.seed) ^ 0xa7b
	_build_chimneys()
	_build_fans()
	_build_aviation_lights()
	_build_flag()
	_build_birds()
	_build_fireflies()
	_build_leaves()


# ---------------------------------------------------------------- build

static var _smoke_material: StandardMaterial3D = null


## Soft round puff: a radial gradient texture (dense middle, feathered edge), lit so
## it shades with the sun, drawn as particle billboards. Shared by the chimneys and the
## station BBQ (station_deco.gd).
static func smoke_mat() -> StandardMaterial3D:
	if _smoke_material:
		return _smoke_material
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1))
	grad.add_point(0.35, Color(1, 1, 1, 0.75))
	grad.add_point(0.7, Color(1, 1, 1, 0.25))
	grad.set_color(grad.get_point_count() - 1, Color(1, 1, 1, 0))
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 128
	tex.height = 128
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = tex
	m.albedo_color = Color(0.82, 0.82, 0.84, 0.55)
	m.roughness = 1.0
	m.disable_receive_shadows = true
	_smoke_material = m
	return m


func _build_chimneys() -> void:
	var seen := {}
	var brick: Material = game.make_mat(Color(0.5, 0.22, 0.17))
	for c in game.house_roofs:
		var i: int = grid.idx(c)
		var b: int = grid.bld[i]
		if seen.has(b):
			continue
		seen[b] = true
		if rng.randf() > CHIMNEY_SHARE:
			continue
		var blk: Node3D = game.block_meshes[i]
		var roof: Dictionary = game.house_roofs[c]
		var along := Vector3(1, 0, 0) if roof.ridge_x else Vector3(0, 0, 1)
		var top: float = game.tile_tops[i]
		var base: Vector3 = blk.position + along * 0.45
		var ch := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.26, 0.9, 0.26)
		ch.mesh = bm
		ch.material_override = brick
		ch.position = base + Vector3(0, top - 0.1, 0)
		add_child(ch)
		var p := GPUParticles3D.new()
		p.amount = 28
		p.lifetime = 5.0
		p.preprocess = 5.0
		var pm := ParticleProcessMaterial.new()
		pm.direction = Vector3(0.3, 1, 0.1)
		pm.spread = 12.0
		pm.initial_velocity_min = 0.35
		pm.initial_velocity_max = 0.55
		pm.gravity = Vector3(0.12, 0.02, 0.05)
		pm.scale_min = 0.7
		pm.scale_max = 1.1
		pm.angle_min = -180.0
		pm.angle_max = 180.0
		pm.angular_velocity_min = -12.0
		pm.angular_velocity_max = 12.0
		var curve := Curve.new()
		curve.add_point(Vector2(0, 0.25))
		curve.add_point(Vector2(0.4, 0.9))
		curve.add_point(Vector2(1, 1.7))
		var ct := CurveTexture.new()
		ct.curve = curve
		pm.scale_curve = ct
		var grad := Gradient.new()
		grad.set_color(0, Color(1, 1, 1, 0.0))
		grad.add_point(0.12, Color(1, 1, 1, 0.6))
		grad.set_color(grad.get_point_count() - 1, Color(1, 1, 1, 0.0))
		var gt := GradientTexture1D.new()
		gt.gradient = grad
		pm.color_ramp = gt
		p.process_material = pm
		var q := QuadMesh.new()
		q.size = Vector2(0.5, 0.5)
		q.material = smoke_mat()
		p.draw_pass_1 = q
		p.position = base + Vector3(0, top + 0.4, 0)
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(p)
		chimneys.append({"smoke": p, "i": i, "chimney": ch})


func _build_fans() -> void:
	var grey: Material = game.make_mat(Color(0.62, 0.64, 0.66))
	var dark: Material = game.make_mat(Color(0.15, 0.15, 0.17))
	for i in grid.mat.size():
		var c: Vector2i = grid.cell_of(i)
		if grid.bld[i] < 0 or game.house_tiles.has(c) or grid.garage_set.has(c) or game.tile_storeys[i] < 2:
			continue
		if BuildingKit._h(c, 5) % 100 < 45 or rng.randf() > FAN_SHARE:
			continue  # a rooftop prop sits there already
		var blk: Node3D = game.block_meshes[i]
		var at: Vector3 = blk.position + Vector3(0.4, game.tile_tops[i], -0.4)
		var box := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.42, 0.24, 0.42)
		box.mesh = bm
		box.material_override = grey
		box.position = at + Vector3(0, 0.12, 0)
		add_child(box)
		var fan := Node3D.new()
		fan.position = at + Vector3(0, 0.255, 0)
		add_child(fan)
		for k in 3:
			var blade := MeshInstance3D.new()
			var blm := BoxMesh.new()
			blm.size = Vector3(0.34, 0.012, 0.07)
			blade.mesh = blm
			blade.material_override = dark
			blade.rotation.y = k * TAU / 3.0
			fan.add_child(blade)
		fan.set_meta("i", i)
		fan.set_meta("speed", rng.randf_range(6.0, 10.0))
		fans.append(fan)


func _build_aviation_lights() -> void:
	av_on = StandardMaterial3D.new()
	av_on.albedo_color = Color(1.0, 0.1, 0.05)
	av_on.emission_enabled = true
	av_on.emission = Color(1.0, 0.1, 0.05)
	av_on.emission_energy_multiplier = 6.0
	av_off = StandardMaterial3D.new()
	av_off.albedo_color = Color(0.3, 0.05, 0.04)
	var best := {}  # building -> tallest tile index
	for i in grid.mat.size():
		var b: int = grid.bld[i]
		if b < 0 or game.tile_storeys[i] < 4:
			continue
		if not best.has(b) or game.tile_tops[i] > game.tile_tops[best[b]]:
			best[b] = i
	for b in best:
		var i: int = best[b]
		var l := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.07
		sm.height = 0.14
		sm.radial_segments = 8  # tiny: the default 64 x 32 costs 4k triangles each
		sm.rings = 4
		l.mesh = sm
		l.material_override = av_off
		l.position = (game.block_meshes[i] as Node3D).position + Vector3(-0.6, game.tile_tops[i] + 0.3, 0.6)
		l.set_meta("i", i)
		add_child(l)
		av_lights.append(l)


func _build_flag() -> void:
	if game.station == null or not game.deco_on("flag"):  # Decoration tree, node 1
		return
	var st: Node3D = game.station
	var tower_at: Vector3 = st._north_of_first_two() + st.TOWER_AT
	var top := 0.0
	var pole_h := 1.4
	if st.look.has("flag_at") and st.bays.size() >= 2:
		# Its own tall pole standing in the yard (styles without a hose tower).
		var off: Vector3 = st.look.flag_at
		var side := signf(st.bay_center(0).z - st.bay_center(1).z)  # towards the southern one of the pair
		tower_at = (st.bay_center(0) + st.bay_center(1)) * 0.5 + Vector3(off.x, off.y, off.z * side)
		pole_h = 6.0  # well over the bay roofs (3.1), near the office roof
		top = pole_h - 1.4
	else:
		var probe := UnitKit.make(str(st.look.tower), StandardMaterial3D.new())
		top = probe.mesh.get_aabb().end.y
		probe.free()
	var pole := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.025
	pm.bottom_radius = 0.03
	pm.height = pole_h
	pole.mesh = pm
	pole.material_override = game.make_mat(Color(0.8, 0.8, 0.82))
	pole.position = tower_at + Vector3(0, top + 1.4 - pole_h * 0.5, 0)
	add_child(pole)
	if pole_h > 1.4:
		var foot := MeshInstance3D.new()
		var fm := CylinderMesh.new()
		fm.top_radius = 0.07
		fm.bottom_radius = 0.09
		fm.height = 0.1
		foot.mesh = fm
		foot.material_override = game.make_mat(Color(0.78, 0.74, 0.66))
		foot.position = tower_at + Vector3(0, 0.05, 0)
		add_child(foot)
	var flag := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.8, 0.5)
	q.subdivide_width = 10
	q.center_offset = Vector3(0.4, 0, 0)  # hangs off the pole
	flag.mesh = q
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode cull_disabled;
uniform vec3 colour : source_color = vec3(0.8, 0.08, 0.06);
uniform sampler2D helmet : source_color, filter_linear_mipmap;
void vertex() {
	float k = VERTEX.x / 0.8;
	VERTEX.z += sin(VERTEX.x * 7.0 - TIME * 6.0) * 0.09 * k;
	VERTEX.y += sin(VERTEX.x * 5.0 - TIME * 4.0) * 0.03 * k;
}
void fragment() {
	// The logo's helmet in the middle (a square 0.9 of the flag's height; the flag is
	// 0.8 x 0.5), the right way round from behind too.
	float u = FRONT_FACING ? UV.x : 1.0 - UV.x;
	vec2 h = vec2((u - 0.5) * 1.6, UV.y - 0.5) / 0.9 + 0.5;
	vec4 t = texture(helmet, clamp(h, 0.0, 1.0));
	float inside = step(0.0, h.x) * step(h.x, 1.0) * step(0.0, h.y) * step(h.y, 1.0);
	ALBEDO = mix(colour, t.rgb, t.a * inside);
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("helmet", HELMET)
	flag.material_override = mat
	flag.position = tower_at + Vector3(0.03, top + 1.15, 0)
	flag.rotation.y = 0.5
	add_child(flag)


func _bird_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pts := [Vector3(0, 0, -0.15), Vector3(-0.45, 0.12, 0.1), Vector3(0, 0, 0.1),
		Vector3(0, 0, -0.15), Vector3(0, 0, 0.1), Vector3(0.45, 0.12, 0.1)]
	for p in pts:
		st.set_normal(Vector3.UP)
		st.add_vertex(p)
	var m := st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.12, 0.12, 0.14)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.surface_set_material(0, mat)
	return m


func _build_birds() -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _bird_mesh()
	mm.instance_count = FLOCKS * BIRDS
	birds = MultiMeshInstance3D.new()
	birds.multimesh = mm
	birds.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(birds)
	var mid: Vector3 = game.cell_to_world(Vector2i(grid.w / 2, grid.h / 2))
	for f in FLOCKS:
		flocks.append({"centre": mid + Vector3(rng.randf_range(-25, 25), rng.randf_range(15, 20), rng.randf_range(-25, 25)),
			"r": rng.randf_range(14, 26), "speed": rng.randf_range(0.18, 0.28) * (1.0 if f % 2 == 0 else -1.0),
			"a": rng.randf() * TAU})


func _build_fireflies() -> void:
	var yards: Array[Vector2i] = []
	for i in grid.mat.size():
		var c: Vector2i = grid.cell_of(i)
		if grid.mat[i] == D.Mat.YARD and grid.bld[i] < 0 and grid.walk_sides(c).is_empty() and not grid.lot_set.has(c):
			yards.append(c)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(0.85, 1.0, 0.35)
	for k in mini(8, yards.size()):
		var c: Vector2i = yards[rng.randi() % yards.size()]
		var p := GPUParticles3D.new()
		p.amount = 7
		p.lifetime = 3.0
		p.preprocess = 3.0
		var pm := ParticleProcessMaterial.new()
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		pm.emission_box_extents = Vector3(1.6, 0.4, 1.6)
		pm.direction = Vector3(0, 1, 0)
		pm.spread = 180.0
		pm.initial_velocity_min = 0.05
		pm.initial_velocity_max = 0.2
		pm.gravity = Vector3.ZERO
		pm.turbulence_enabled = true
		pm.turbulence_noise_strength = 0.6
		var grad := Gradient.new()
		grad.set_color(0, Color(1, 1, 1, 0.0))
		grad.add_point(0.5, Color(1, 1, 1, 1.0))
		grad.set_color(grad.get_point_count() - 1, Color(1, 1, 1, 0.0))
		var gt := GradientTexture1D.new()
		gt.gradient = grad
		pm.color_ramp = gt
		p.process_material = pm
		var q := QuadMesh.new()
		q.size = Vector2(0.07, 0.07)
		q.material = mat
		p.draw_pass_1 = q
		p.position = game.cell_to_world(c) + Vector3(0, 0.6, 0)
		p.emitting = false
		p.visible = false
		add_child(p)
		fireflies.append(p)


func _build_leaves() -> void:
	leaves = GPUParticles3D.new()
	leaves.amount = 36
	leaves.lifetime = 7.0
	leaves.preprocess = 7.0
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(22, 0.1, 22)
	pm.direction = Vector3(1, 0.15, 0.4)
	pm.spread = 15.0
	pm.initial_velocity_min = 0.8
	pm.initial_velocity_max = 1.8
	pm.gravity = Vector3(0, -0.05, 0)
	pm.angular_velocity_min = -200.0
	pm.angular_velocity_max = 200.0
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.4
	var grad := Gradient.new()
	grad.set_color(0, Color(0.75, 0.45, 0.15, 0.0))
	grad.add_point(0.15, Color(0.7, 0.42, 0.12, 1.0))
	grad.add_point(0.85, Color(0.55, 0.5, 0.15, 1.0))
	grad.set_color(grad.get_point_count() - 1, Color(0.55, 0.5, 0.15, 0.0))
	var gt := GradientTexture1D.new()
	gt.gradient = grad
	pm.color_ramp = gt
	leaves.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.12, 0.08)
	var mat := StandardMaterial3D.new()
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	q.material = mat
	leaves.draw_pass_1 = q
	leaves.position = Vector3(0, 0.25, 0)
	leaves.local_coords = false
	leaves.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	leaves.visibility_aabb = AABB(Vector3(-40, -2, -40), Vector3(80, 6, 80))
	add_child(leaves)


# ---------------------------------------------------------------- frame

func _process(delta: float) -> void:
	if game == null or game.grid != grid:
		return
	_t += delta
	var night: float = game.daylight.night if game.daylight else 0.0
	_cloud += CLOUD_WIND * delta
	RenderingServer.global_shader_parameter_set("cloud_offset", _cloud)
	RenderingServer.global_shader_parameter_set("cloud_amount", 0.42 * clampf(1.0 - night * 1.5, 0.0, 1.0))
	for ch in chimneys:
		var ok: bool = grid.fuel[ch.i] > 0.0 and grid.intensity[ch.i] <= 0.0
		(ch.smoke as GPUParticles3D).emitting = ok
		(ch.chimney as Node3D).visible = grid.fuel[ch.i] > 0.0
	for f in fans:
		var alive: bool = grid.fuel[f.get_meta("i")] > 0.0
		f.visible = alive
		if alive:
			f.rotation.y += delta * float(f.get_meta("speed"))
	var blink := fmod(_t, 1.5) < 0.5
	for l in av_lights:
		l.visible = grid.fuel[l.get_meta("i")] > 0.0
		l.material_override = av_on if night > 0.3 and blink else av_off
	var dark := night > 0.5
	for p in fireflies:
		p.visible = dark
		p.emitting = dark
	birds.visible = night < 0.5
	if birds.visible:
		_move_birds(delta)
	leaves.global_position = game.cam_target + Vector3(-8, 0.25, -4)
	leaves.amount_ratio = 1.0 - night * 0.7


func _move_birds(delta: float) -> void:
	var mm := birds.multimesh
	for f in flocks.size():
		var fl: Dictionary = flocks[f]
		fl.a = float(fl.a) + float(fl.speed) * delta
		var a: float = fl.a
		var lead: Vector3 = fl.centre + Vector3(cos(a), 0.0, sin(a)) * float(fl.r)
		var heading := Vector3(-sin(a), 0.0, cos(a)) * signf(fl.speed)
		var side := heading.cross(Vector3.UP)
		for k in BIRDS:
			var row := (k + 1) / 2
			var lr := 0.0 if k == 0 else (1.0 if k % 2 == 1 else -1.0)
			var p := lead - heading * row * 0.9 + side * lr * row * 0.7 + Vector3(0, sin(_t * 0.7 + k) * 0.2, 0)
			var flap := 0.55 + 0.45 * sin(_t * 9.0 + k * 1.3)
			var basis := Basis.looking_at(heading, Vector3.UP).scaled(Vector3(1.0, flap * 1.6, 1.0))
			mm.set_instance_transform(f * BIRDS + k, Transform3D(basis, p))
