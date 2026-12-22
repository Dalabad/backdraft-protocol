extends Node3D
## Interview look test, option A (FIREGAME-146): Jana's interview shot rendered live with
## painterly shaders. Loads the glTF from tools/blender/make_interview_jana.py, swaps every
## material for painterly.gdshader, lights the set like an interview (warm key, faint fill,
## cool rim, dim bay) and draws paint_post.gdshader over the frame. Steps through the
## five-second take frame by frame, saves each frame as f_0001.png ... into the folder
## after "--" (a Windows folder, e.g. E:\\tmp_interview\\godot) and quits:
##
##   "$GODOT" --path "$(wslpath -w .)" --audio-driver Dummy \
##       res://tools/interview_test/interview_test.tscn -- "E:\\tmp_interview\\godot"

const SCENE := "res://tools/interview_test/jana_interview.glb"
const SURFACE := preload("res://tools/interview_test/painterly.gdshader")
const POST := preload("res://tools/interview_test/paint_post.gdshader")
const FRAMES := 120
const FPS := 24.0
const SIZE := Vector2i(1920, 1080)
const HAIR_TINT := Color(0.85, 0.75, 0.7)


func _ready() -> void:
	var shot: Node3D = (load(SCENE) as PackedScene).instantiate()
	add_child(shot)
	for m in shot.find_children("*", "MeshInstance3D", true, false):
		_paint(m as MeshInstance3D)
	_environment()
	_lights()
	var cam := shot.find_children("*", "Camera3D", true, false)[0] as Camera3D
	cam.current = true
	var attrs := CameraAttributesPractical.new()
	attrs.dof_blur_far_enabled = true
	attrs.dof_blur_far_distance = 4.2
	attrs.dof_blur_far_transition = 5.0
	attrs.dof_blur_amount = 0.12
	cam.attributes = attrs
	_post(cam)
	var players := shot.find_children("*", "AnimationPlayer", true, false)
	_record(players[0] as AnimationPlayer if not players.is_empty() else null)


func _record(ap: AnimationPlayer) -> void:
	var out: String = OS.get_cmdline_user_args()[0] if not OS.get_cmdline_user_args().is_empty() else "E:/tmp_interview/godot"
	get_window().size = SIZE
	get_viewport().size = SIZE
	if ap:
		ap.play(ap.get_animation_list()[0])
		ap.pause()
	for i in 4:  # let shaders compile and the window settle
		await RenderingServer.frame_post_draw
	for f in FRAMES:
		if ap:
			ap.seek(f / FPS, true)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(out.path_join("f_%04d.png" % (f + 1)))
	get_tree().quit()


## Painterly material from the imported one: same texture and colour; glowing street
## materials stay as they are (they only need to read as a blurred background).
func _paint(mi: MeshInstance3D) -> void:
	var hair := mi.name.contains("short03")
	for s in mi.mesh.get_surface_count():
		var std := mi.get_active_material(s) as StandardMaterial3D
		if std == null or std.emission_enabled:
			continue
		var sm := ShaderMaterial.new()
		sm.shader = SURFACE
		sm.set_shader_parameter("albedo", std.albedo_color * (HAIR_TINT if hair else Color.WHITE))
		if std.albedo_texture:
			sm.set_shader_parameter("albedo_tex", std.albedo_texture)
		sm.set_shader_parameter("use_alpha", std.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED)
		if hair:
			sm.set_shader_parameter("alpha_cut", 0.05)  # thin strand cards
		mi.set_surface_override_material(s, sm)


func _environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.02, 0.02, 0.03)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.42, 0.36, 0.55)  # violet shade
	env.ambient_light_energy = 0.35
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 0.4
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)


## Blender (x, y, z) to Godot (x, z, -y).
func _g(x: float, y: float, z: float) -> Vector3:
	return Vector3(x, z, -y)


func _spot(pos: Vector3, at: Vector3, color: Color, energy: float, angle: float, shadows := true) -> void:
	var l := SpotLight3D.new()
	add_child(l)
	l.position = pos
	l.look_at(at)
	l.light_color = color
	l.light_energy = energy
	l.spot_angle = angle
	l.spot_range = 12.0
	l.shadow_enabled = shadows


func _lights() -> void:
	var head := _g(0.0, 0.05, 1.25)
	_spot(_g(-1.5, -1.9, 1.9), head, Color(1.0, 0.84, 0.66), 3.0, 35.0)       # key
	_spot(_g(1.8, -2.4, 1.3), head, Color(0.75, 0.85, 1.0), 0.3, 45.0, false)  # fill
	_spot(_g(1.1, 1.4, 2.1), head, Color(0.65, 0.8, 1.0), 2.0, 30.0)          # rim
	var bay := OmniLight3D.new()
	add_child(bay)
	bay.position = _g(0.0, 4.5, 4.6)
	bay.light_energy = 0.4
	bay.omni_range = 9.0
	bay.light_color = Color(1.0, 0.96, 0.88)


func _post(cam: Camera3D) -> void:
	var quad := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(1, 1)
	quad.mesh = qm
	var pm := ShaderMaterial.new()
	pm.shader = POST
	quad.material_override = pm
	quad.extra_cull_margin = 16384.0
	cam.add_child(quad)
	quad.position = Vector3(0, 0, -0.5)
