extends Node
## Shown from the start of the program until the main menu: the logo, and below it four vehicles facing
## the player while a crew rolls out a hose from one side of the picture to the other: the progress bar.
## Behind the crew hose bridges drop over the hose where the wheels will cross it: nobody drives over a bare
## hose. Once it is laid the vehicles drive off past the player and the menu fades in; a tap or key skips the
## drive once the game is ready. On the fence at the back hang the banners of the maker and the engine.
## This is the project's main scene. It loads scenes/main.tscn in the background, runs its start step by
## step (main.start_step) and removes itself. The engine's own splash (assets/ui/boot_splash.png, made by
## tools/boot_splash.gd) is a picture of this scene's first frame, so one passes into the other.

const D = preload("res://scripts/core/game_data.gd")
const UnitKit = preload("res://scripts/world/unit_kit.gd")
const BeaconsScript = preload("res://scripts/fx/beacons.gd")
const VehicleMotion = preload("res://scripts/fx/vehicle_motion.gd")
const Logo = preload("res://scripts/ui/logo.gd")
const HOSE_SHADER := preload("res://shaders/loading_hose.gdshader")
const MAKER_LOGO := preload("res://assets/ui/schosser_it.svg")
const ENGINE_LOGO := preload("res://assets/ui/godot_logo.svg")  # CC BY 4.0: godot_logo-LICENSE.txt
const SKY_SHADER := preload("res://shaders/loading_sky.gdshader")

const GAME_SCENE := "res://scenes/main.tscn"
const LOAD_SHARE := 0.5      # share of the bar for loading the files; the rest is building the game
const LOAD_PACE := 1.3       # s in which the bar covers two thirds of LOAD_SHARE
const HOSE_SECS := 2.2       # the hose never takes less than this
const MAX_DT := 0.05         # a longer frame moves the crew no further than this (no jumps)
const FADE_SECS := 0.6
const FADE_AT := 1.5         # s after the hose is laid: the menu starts to show
const HOSE_FROM := -5.25     # the hose runs along x from here ...
const HOSE_TO := 4.75        # ... to here
const HOSE_Z := 2.5
const HOSE_R := 0.075
const HYDRANT := Vector3(HOSE_FROM - 0.13, 0, HOSE_Z)
const HYDRANT_R := 0.17
## Hose bridges: a ramp up, a flat top over the hose and a ramp down, one under each side's wheels.
const BRIDGE_W := 0.6
const BRIDGE_H := 0.19
const BRIDGE_TOP := 0.2      # half the length of the flat top (covers the hose with its waves)
const BRIDGE_HALF := 0.62    # half the whole length
const BRIDGE_DROP := 0.7     # they fall from this high ...
const BRIDGE_SECS := 0.35    # ... in this time, with a little bounce
const CART_BACK := 0.7       # the crew's reel cart ends this far behind them
const FENCE_Z := -8.5
const CREW_OFF := 3.0        # u the crew walks on, out of the picture
const SKY := Color(0.07, 0.13, 0.3)
const HORIZON := Color(0.36, 0.5, 0.78)
## model: kit model; size: vehicle size id; bar: light bar; parts: what sits on the model; x, z: its nose;
## turn: inward, degrees; pass_x: where it passes the player; hold: how far it keeps its first heading (the left
## one has to clear the hydrant); wait: s after the hose is laid; axles: front and rear, z in the model;
## bridges: x of the hose bridges its wheels cross on.
const VEHICLES := [
	{"model": "crew_van", "size": "carrier", "bar": "crew_van", "parts": ["crew_van_crew"], "x": -4.3, "z": 0.35, "turn": 36.0,
		"pass_x": -4.5, "hold": 3.4, "wait": 0.25, "axles": [-0.28, 1.64], "bridges": [-4.34, -3.385]},
	{"model": "engine", "size": "engine", "bar": "engine", "parts": ["engine_gun", "engine_reel"], "x": -1.45, "z": 0.0, "turn": 24.0,
		"pass_x": -2.7, "hold": 1.6, "wait": 0.0, "axles": [0.06, 2.79], "bridges": [-2.45, -1.2]},
	{"model": "engine_gtlf", "size": "engine_gtlf", "bar": "engine", "parts": ["engine_gtlf_gun", "engine_gtlf_reel"], "x": 1.45, "z": 0.0, "turn": -24.0,
		"pass_x": 2.7, "hold": 1.6, "wait": 0.1, "axles": [0.0, 3.61], "bridges": [1.24, 2.44]},
	{"model": "carrier_mzf", "size": "carrier_mzf", "bar": "crew_van", "parts": ["carrier_mzf_crew"], "x": 4.3, "z": 0.35, "turn": -36.0,
		"pass_x": 4.5, "hold": 3.4, "wait": 0.35, "axles": [-0.23, 1.57], "bridges": [3.36, 4.365]},
]
const DRIVE_SECS := 1.9
const NOSE := 0.95           # the kit's vehicles have their nose this far in front of their origin

var still := false           # tools: only the first frame, nothing loads
var before_start := Callable()  # tests: called with the game before it starts
var game: Node = null
var shown := 0.0             # how much of the hose is laid, 0..1
var goal := 0.0              # how much of the start is done
var ready_to_go := false     # the game stands behind the screen, waiting
var leaving := -1.0          # seconds since the hose was laid (-1: not yet)

var _layer: CanvasLayer
var _view: Control
var _picture: SubViewportContainer  # everything but the logo, which stays: the menu's own lies right under it
var _logo: Control
var _camera: Camera3D
var _crew: Node3D
var _hose: ShaderMaterial
var _cars: Array = []        # [Node3D, model, beacons, VehicleMotion, VEHICLES entry]
var _bridges: Array = []     # [MeshInstance3D, seconds since it was let go (-1: not yet)]
var _loading_files := false
var _age := 0.0
var _fade := 0.0
var _frames_shown := 0       # frames the city has been drawn behind the screen


func _ready() -> void:
	if Array(OS.get_cmdline_args()).any(func(a: String) -> bool: return a.begins_with("--perf-")):
		get_tree().change_scene_to_file.call_deferred(GAME_SCENE)  # perf_probe.gd measures the game alone
		set_process(false)
		set_process_input(false)
		return
	if not still:
		_apply_window_settings()
	_build_screen()
	_place()
	if still:
		return
	get_viewport().disable_3d = true  # nothing to see behind the screen yet
	# Loading holds up the drawing of new materials, so the picture has to stand first.
	for i in 4:
		await get_tree().process_frame
	ResourceLoader.load_threaded_request(GAME_SCENE)
	_loading_files = true


## The window mode picked in the settings, before the game reads it itself: no switch halfway.
func _apply_window_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load("user://save.cfg")
	if bool(cfg.get_value("settings", "fullscreen", false)) and DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)


# ---------------------------------------------------------------- the picture

func _build_screen() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 120  # above every panel of the game
	add_child(_layer)
	_view = Control.new()
	_view.mouse_filter = Control.MOUSE_FILTER_STOP  # no click reaches the menu below
	_layer.add_child(_view)
	_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_picture = SubViewportContainer.new()
	_picture.stretch = true
	_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view.add_child(_picture)
	_picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.handle_input_locally = false
	_picture.add_child(vp)
	var stage := Node3D.new()
	vp.add_child(stage)
	_build_stage(stage)
	_logo = Logo.build(_view)
	get_viewport().size_changed.connect(_fit)
	_fit()


## Always as much of the scene as 16:9 shows: a wider window adds to the sides, a taller one above and below.
func _fit() -> void:
	var s := get_viewport().get_visible_rect().size
	var wide := s.x / maxf(s.y, 1.0) >= 16.0 / 9.0
	_camera.keep_aspect = Camera3D.KEEP_HEIGHT if wide else Camera3D.KEEP_WIDTH
	var fov := 34.0
	_camera.fov = fov if wide else rad_to_deg(2.0 * atan(tan(deg_to_rad(fov) * 0.5) * 16.0 / 9.0))


func _build_stage(stage: Node3D) -> void:
	var env := Environment.new()
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = SKY_SHADER
	sky_mat.set_shader_parameter("top", SKY)
	sky_mat.set_shader_parameter("horizon", HORIZON)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED  # the sky would tint the red paint pink
	env.ambient_light_color = Color(0.8, 0.85, 1.0)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.fog_enabled = true  # the ground runs into the horizon
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = 18.0
	env.fog_depth_end = 60.0
	env.fog_density = 1.0
	env.fog_light_color = HORIZON
	env.fog_sky_affect = 0.0
	var we := WorldEnvironment.new()
	we.environment = env
	stage.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, 28, 0)  # from the front left, over the player's shoulder
	sun.light_color = Color(1.0, 0.93, 0.82)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 40.0
	stage.add_child(sun)
	_camera = Camera3D.new()
	_camera.position = Vector3(0, 2.5, 13.0)
	_camera.rotation_degrees = Vector3(0.5, 0, 0)
	stage.add_child(_camera)
	_camera.current = true

	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(160, 120)
	ground.mesh = plane
	ground.material_override = _flat(Color(0.2, 0.22, 0.27))
	stage.add_child(ground)
	_build_fence(stage)
	_build_track(stage)
	for v in VEHICLES:
		_add_vehicle(stage, v)
	_crew = UnitKit.make_rigged("hose_crew", _flat(D.GEAR_COLOR))
	_crew.rotation.y = -PI / 2  # walks to the right
	stage.add_child(_crew)


## The hose, uncovered from the left as far as it is laid; the hydrant it comes from; and a painted
## line where it will lie, to show how far it still has to go.
func _build_track(stage: Node3D) -> void:
	var dash := BoxMesh.new()
	dash.size = Vector3(0.32, 0.004, 0.1)
	var white := _flat(Color(0.8, 0.83, 0.9))
	var n := 17
	for k in n:
		var m := MeshInstance3D.new()
		m.mesh = dash
		m.material_override = white
		m.position = Vector3(lerpf(HOSE_FROM + 0.5, HOSE_TO, float(k) / (n - 1)), 0.003, HOSE_Z)
		stage.add_child(m)
	var red := _flat(Color(0.8, 0.1, 0.07))
	for part in [[0.13, 0.5, 0.25], [HYDRANT_R, 0.06, 0.03], [HYDRANT_R, 0.06, 0.5], [0.09, 0.1, 0.57]]:  # radius, height, middle
		var c := CylinderMesh.new()
		c.top_radius = part[0]
		c.bottom_radius = part[0]
		c.height = part[1]
		var m := MeshInstance3D.new()
		m.mesh = c
		m.material_override = red
		m.position = HYDRANT + Vector3(0, part[2], 0)
		stage.add_child(m)
	var hose := MeshInstance3D.new()
	hose.mesh = _hose_mesh()
	_hose = ShaderMaterial.new()
	_hose.shader = HOSE_SHADER
	_hose.set_shader_parameter("colour", D.GEAR_COLOR)
	hose.material_override = _hose
	stage.add_child(hose)
	var mesh := _bridge_mesh()
	var mat := _flat(Color.WHITE)
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	for v in VEHICLES:
		for x: float in v.bridges:
			var m := MeshInstance3D.new()
			m.mesh = mesh
			m.material_override = mat
			m.position = Vector3(x, 0, HOSE_Z)
			m.visible = false
			stage.add_child(m)
			_bridges.append([m, -1.0])


## Height of a hose bridge `dz` in front of or behind the hose's middle.
static func bridge_height(dz: float) -> float:
	return BRIDGE_H * clampf((BRIDGE_HALF - absf(dz)) / (BRIDGE_HALF - BRIDGE_TOP), 0.0, 1.0)


## Yellow and black stripes side by side, each the outline of the ramps drawn out along x.
static func _bridge_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var side: Array[Vector2] = [Vector2(-BRIDGE_HALF, 0), Vector2(-BRIDGE_TOP, BRIDGE_H), Vector2(BRIDGE_TOP, BRIDGE_H), Vector2(BRIDGE_HALF, 0)]
	var stripes := 5
	for k in stripes:
		st.set_color(Color(1.0, 0.8, 0.1) if k % 2 == 0 else Color(0.1, 0.1, 0.12))
		var x0 := BRIDGE_W * (float(k) / stripes - 0.5)
		var x1 := BRIDGE_W * (float(k + 1) / stripes - 0.5)
		for i in 3:
			var a := side[i]
			var b := side[i + 1]
			st.set_normal(Vector3(0, b.x - a.x, a.y - b.y).normalized())
			_quad(st, Vector3(x0, a.y, a.x), Vector3(x1, a.y, a.x), Vector3(x1, b.y, b.x), Vector3(x0, b.y, b.x))
		if k == 0 or k == stripes - 1:
			var x := x0 if k == 0 else x1
			var c: Array[Vector3] = []
			for q in side:
				c.append(Vector3(x, q.y, q.x))
			st.set_normal(Vector3(signf(x), 0, 0))
			if k == 0:
				_quad(st, c[0], c[1], c[2], c[3])
			else:
				_quad(st, c[3], c[2], c[1], c[0])
	return st.commit()


## Two triangles, seen from the side where a, b, c, d run counter-clockwise.
static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	for p in [a, b, c, a, c, d]:
		st.add_vertex(p)


## A site fence across the back with two banners on it: whose game this is, and the engine it runs on.
func _build_fence(stage: Node3D) -> void:
	var steel := _flat(Color(0.5, 0.54, 0.6))
	var width := 40.0
	for y in [0.12, 1.3]:
		_box(stage, Vector3(width, 0.05, 0.05), Vector3(0, y, FENCE_Z), steel)
	var posts := 17
	for k in posts:
		_box(stage, Vector3(0.07, 1.4, 0.07), Vector3(lerpf(-width, width, float(k) / (posts - 1)) * 0.5, 0.7, FENCE_Z), steel)
	var bar := BoxMesh.new()
	bar.size = Vector3(0.022, 1.2, 0.022)
	var bars := MultiMesh.new()
	bars.transform_format = MultiMesh.TRANSFORM_3D
	bars.mesh = bar
	bars.instance_count = int(width / 0.16)
	for k in bars.instance_count:
		bars.set_instance_transform(k, Transform3D(Basis.IDENTITY, Vector3(k * 0.16 - width * 0.5, 0.7, FENCE_Z)))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = bars
	mi.material_override = steel
	stage.add_child(mi)
	_banner(stage, -4.7, MAKER_LOGO, steel)
	_banner(stage, 4.7, ENGINE_LOGO, steel)


func _banner(stage: Node3D, x: float, logo: Texture2D, steel: Material) -> void:
	var size := Vector2(5.2, 1.75)
	var mid := Vector3(x, 2.62, FENCE_Z + 0.06)
	for sx in [-0.5, 0.5]:
		_box(stage, Vector3(0.1, 3.6, 0.1), Vector3(x + size.x * sx, 1.8, FENCE_Z), steel)
	_box(stage, Vector3(size.x, size.y, 0.03), mid, _bright(Color(0.97, 0.97, 0.98), null))
	var room := size - Vector2(0.6, 0.35)
	var scale := minf(room.x / logo.get_width(), room.y / logo.get_height())
	var quad := QuadMesh.new()
	quad.size = Vector2(logo.get_size()) * scale
	var m := MeshInstance3D.new()
	m.mesh = quad
	m.material_override = _bright(Color(0.87, 0.87, 0.87), logo)  # the film tone mapping brightens it again
	m.position = mid + Vector3(0, 0, 0.03)
	stage.add_child(m)


## Banner cloth: unlit, so the logos keep their own colours whatever the light does.
static func _bright(c: Color, tex: Texture2D) -> StandardMaterial3D:
	var m := _flat(c)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.disable_fog = true
	if tex:
		m.albedo_texture = tex
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


static func _box(stage: Node3D, size: Vector3, at: Vector3, mat: Material) -> void:
	var b := BoxMesh.new()
	b.size = size
	var m := MeshInstance3D.new()
	m.mesh = b
	m.material_override = mat
	m.position = at
	stage.add_child(m)


## Middle of the hose at `s` (0 the hydrant .. 1 the far end): down from the outlet, then along in easy waves.
static func hose_at(s: float) -> Vector3:
	var x := lerpf(HOSE_FROM, HOSE_TO, s)
	var drop := smoothstep(0.0, 0.05, s)
	return Vector3(x, lerpf(0.36, HOSE_R, drop), HOSE_Z + sin(s * 21.0) * 0.09 * drop)


static func _hose_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := 140
	var sides := 10
	for r in rings + 1:
		var s := float(r) / rings
		var along := (hose_at(s + 0.002) - hose_at(s - 0.002)).normalized()
		var side := along.cross(Vector3.UP).normalized()
		var up := side.cross(along)
		for k in sides + 1:
			var a := TAU * k / sides
			var nrm := side * cos(a) + up * sin(a)
			st.set_normal(nrm)
			st.set_uv(Vector2(s, float(k) / sides))
			st.add_vertex(hose_at(s) + nrm * HOSE_R)
	for r in rings:
		for k in sides:
			var a := r * (sides + 1) + k
			var b := a + sides + 1
			for i in [a, b, a + 1, a + 1, b, b + 1]:
				st.add_index(i)
	return st.commit()


func _add_vehicle(stage: Node3D, v: Dictionary) -> void:
	var node := Node3D.new()
	stage.add_child(node)
	var big: bool = v.bar == "engine"
	var accent := _flat(D.GEAR_COLOR if big else Color(0.95, 0.95, 0.95))
	var model := UnitKit.make(v.model, accent)
	node.add_child(model)
	for part in v.parts:
		var p := UnitKit.make(part, accent)
		if str(part).ends_with("_gun"):
			p.position = UnitKit.origin(part)
		model.add_child(p)
	var bar: Node3D = BeaconsScript.new()
	bar.setup(model, v.bar, v.size)
	bar.active = false
	bar.flash()
	_cars.append([node, model, bar, VehicleMotion.new(), v])


static func _flat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.8
	return m


# ---------------------------------------------------------------- the start

## Called by main.gd between the steps of its start; `done` 0..1. Returns once a frame has been drawn.
func step(done: float) -> void:
	goal = maxf(goal, lerpf(LOAD_SHARE, 0.97, done))
	await get_tree().process_frame


## Called by main.gd: the menu and its city are complete.
func game_ready() -> void:
	ready_to_go = true
	get_viewport().disable_3d = false


func _process(delta: float) -> void:
	if still:
		return
	var dt := minf(delta, MAX_DT)
	_age += dt
	Logo.bob(_logo, Time.get_ticks_msec() / 1000.0, minf(_age, 1.0))
	if _loading_files:
		_watch_files()
	if ready_to_go:
		# Its first frames are slow, drawn as well as running: they pass while the hose is still laid.
		_frames_shown += 1
		if _frames_shown == 4:
			game.loading = null
			game.process_mode = Node.PROCESS_MODE_INHERIT
			get_tree().current_scene = game
		elif _frames_shown > 7:
			goal = 1.0
	var before := shown
	shown = move_toward(shown, goal, dt / HOSE_SECS)
	UnitKit.move_anim(_crew, "walk" if shown > before or leaving >= 0.0 else "idle", (HOSE_TO - HOSE_FROM) / HOSE_SECS * 0.6)
	if leaving < 0.0 and shown >= 1.0:
		_leave()
	elif leaving >= 0.0:
		leaving += dt
		if leaving >= FADE_AT:
			_fade += dt / FADE_SECS
			_picture.modulate.a = 1.0 - smoothstep(0.0, 1.0, _fade)
	_place(dt)
	if _fade >= 1.0:
		queue_free()


func _watch_files() -> void:
	if ResourceLoader.load_threaded_get_status(GAME_SCENE) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		# The engine counts the scene's one script as a single file: no use as progress. By the clock instead,
		# ever slower toward the share, so the crew never has to stop.
		goal = LOAD_SHARE * (1.0 - exp(-_age / LOAD_PACE))
		return
	_loading_files = false
	goal = maxf(goal, LOAD_SHARE)
	game = (ResourceLoader.load_threaded_get(GAME_SCENE) as PackedScene).instantiate()
	game.loading = self
	if before_start.is_valid():
		before_start.call(game)
	game.process_mode = Node.PROCESS_MODE_DISABLED  # half built: it starts running in _process()
	get_tree().root.add_child.call_deferred(game)


## The hose is laid: the vehicles set off.
func _leave() -> void:
	leaving = 0.0
	for c in _cars:
		c[2].active = true


func _input(event: InputEvent) -> void:
	if still or _fade > 0.0:
		return
	get_viewport().set_input_as_handled()
	var press: bool = (event is InputEventKey or event is InputEventMouseButton or event is InputEventScreenTouch) and event.is_pressed()
	if press and leaving >= 0.0:
		leaving = maxf(leaving, FADE_AT)


## Puts everything where it belongs at this moment.
func _place(dt := 0.0) -> void:
	_hose.set_shader_parameter("laid", shown)
	var on := maxf(leaving, 0.0) * (HOSE_TO - HOSE_FROM) / HOSE_SECS
	_crew.position = Vector3(hose_at(shown).x + 0.75 + minf(on, CREW_OFF * 2.0), 0.0, HOSE_Z)
	for b in _bridges:
		var m: MeshInstance3D = b[0]
		if b[1] < 0.0 and _crew.position.x - CART_BACK > m.position.x + BRIDGE_W * 0.5:
			b[1] = 0.0
			m.visible = true
		if b[1] >= 0.0:
			b[1] += dt
			m.position.y = BRIDGE_DROP * (1.0 - _bounce(minf(b[1] / BRIDGE_SECS, 1.0)))
	for c in _cars:
		var v: Dictionary = c[4]
		var t := clampf((leaving - float(v.wait)) / DRIVE_SECS, 0.0, 1.0)
		drive(c[0], v, t * t)
		c[3].follow(c[1], dt, false)
		if leaving >= 0.0:
			c[2].flash()


## 0 to 1 as a thing falls and settles: down, one small hop, still.
static func _bounce(t: float) -> float:
	if t < 0.6:
		return t * t / 0.36
	var hop := (t - 0.8) / 0.2
	return 1.0 - 0.12 * (1.0 - hop * hop)


## Vehicle `v` at share `t` of its way: from its place, nose turned in, in a bend out past the player, up and
## down over its hose bridges.
static func drive(node: Node3D, v: Dictionary, t: float) -> void:
	var yaw := deg_to_rad(v.turn)
	var ahead := Vector3(sin(yaw), 0, cos(yaw))
	var a := Vector3(v.x, 0, v.z) - ahead * NOSE
	var d := Vector3(v.pass_x, 0, 17.0)
	var b := a + ahead * float(v.hold)
	var c := Vector3(d.x, 0, 6.0)
	var way := a.bezier_derivative(b, c, d, t).normalized()
	var at := a.bezier_interpolate(b, c, d, t)
	var front: float = v.axles[0]
	var rear: float = v.axles[1]
	var up_front := bridge_height(at.z - way.z * front - HOSE_Z)
	var up_rear := bridge_height(at.z - way.z * rear - HOSE_Z)
	var pitch := asin((up_front - up_rear) / (rear - front))
	node.position = at + Vector3(0, up_front + sin(pitch) * front, 0)
	node.rotation = Vector3(pitch, atan2(-way.x, -way.z), 0)
