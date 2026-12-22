extends SceneTree
## Model check for the horse carriage: carriage, horses, reel, riders, pump and pumper, in side, front,
## rear and top views, and its stable fittings, saved to the folder given after "--" (a Windows path).
##   Godot --audio-driver Dummy --path . -s res://tools/horse_model_shot.gd -- <out dir>
const UnitKit = preload("res://scripts/world/unit_kit.gd")
const HorseTeam = preload("res://scripts/units/horse_team.gd")
const Carriage = preload("res://scripts/units/horse_carriage.gd")
const D = preload("res://scripts/core/game_data.gd")

const VIEWS := [  # [name, camera, target, pump beam at (-1..1; NAN: riding at a gallop)]
	["side", Vector3(-5.0, 1.3, 0.9), Vector3(0, 0.7, 0.9), NAN],
	["front", Vector3(3.2, 2.0, -3.0), Vector3(0, 0.6, 0.7), NAN],
	["pump_down", Vector3(2.6, 1.7, 5.2), Vector3(0.2, 0.7, 1.6), 1.0],
	["pump_up", Vector3(2.6, 1.7, 5.2), Vector3(0.2, 0.7, 1.6), -1.0],
	["rear", Vector3(-2.4, 1.5, 5.4), Vector3(0, 0.7, 2.4), NAN],
	["stable", Vector3(6.0, 5.5, 4.5), Vector3(8.6, 0.2, 0.0), NAN],
]

var out := ""
var n := 0
var cam: Camera3D
var team: Node3D
var beam: Node3D
var riders: Node3D
var rear: Node3D
var pumpers: Array[Node3D] = []


func _initialize() -> void:
	out = OS.get_cmdline_user_args()[0]
	root.size = Vector2i(1200, 750)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.62, 0.7, 0.8)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.75, 0.78, 0.85)
	env.environment.ambient_light_energy = 0.7
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.shadow_enabled = true
	root.add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(60, 60)
	ground.mesh = plane
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.32, 0.33, 0.36)
	ground.material_override = gm
	root.add_child(ground)
	var gear := StandardMaterial3D.new()
	gear.albedo_color = D.GEAR_COLOR
	var car := UnitKit.make("engine_horse", gear)
	root.add_child(car)
	print("engine_horse ", car.mesh.get_aabb())
	team = HorseTeam.new()
	car.add_child(team)
	car.add_child(UnitKit.make("engine_horse_reel", gear))
	riders = UnitKit.make("engine_horse_crew", gear)
	car.add_child(riders)
	rear = UnitKit.make("engine_horse_rear", gear)
	car.add_child(rear)
	beam = UnitKit.make("engine_horse_pump", gear)
	beam.position = Carriage.PUMP_AT
	car.add_child(beam)
	for s: float in [1.0, -1.0]:
		var man := UnitKit.make_rigged("ladder_hand", gear)
		man.position = Carriage.PUMPER_AT * Vector3(s, 1.0, 1.0)
		man.rotation.y = PI * 0.5 * s
		car.add_child(man)
		pumpers.append(man)
	var st := UnitKit.make("stable", gear)
	st.position = Vector3(10.5, 0, 0)
	root.add_child(st)
	cam = Camera3D.new()
	cam.fov = 45.0
	root.add_child(cam)


func _process(_d: float) -> bool:
	n += 1
	var i := (n - 1) / 40
	if i >= VIEWS.size():
		quit()
		return false
	var v: Array = VIEWS[i]
	var riding := is_nan(v[3])
	riders.visible = riding
	rear.visible = riding
	beam.rotation.x = 0.0 if riding else Carriage.PUMP_ROCK * float(v[3])
	team.step(0.016, 4.2 if riding else 0.0, 0.0, false)
	for man in pumpers:
		man.visible = not riding
		if riding:
			continue
		var ap := man.get_node("Anim") as AnimationPlayer
		ap.play("pump", 0.0)
		ap.speed_scale = 0.0
		ap.seek(fposmod(asin(float(v[3])) / TAU, 1.0) * ap.current_animation_length, true)
	cam.position = v[1]
	cam.look_at(v[2], Vector3.UP)
	if n % 40 == 0:
		root.get_texture().get_image().save_png(out.path_join("m_" + v[0] + ".png"))
	return false
