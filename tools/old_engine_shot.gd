extends SceneTree
## Model check for one of the older engines (engine_lf8 or engine_lf16, with its roof reel): side, front
## and rear three-quarter views and the top view, saved to the folder given after "--". Today's engine
## (HLF) stands beside it for scale. Prints the model's bounding box (model units, nose at z = -0.95).
##   Godot --audio-driver Dummy --path . -s res://tools/old_engine_shot.gd -- <out dir> <engine_lf8|engine_lf16>
const UnitKitScript = preload("res://scripts/world/unit_kit.gd")
const D = preload("res://scripts/core/game_data.gd")

# [file name, camera position, look-at target, field of view]
const VIEWS := [
	["side", Vector3(-8.0, 1.4, 0.0), Vector3(0, 0.95, 0.0), 38.0],
	["front34", Vector3(4.6, 2.6, -5.0), Vector3(0, 0.9, 0.0), 38.0],
	["rear34", Vector3(4.6, 2.8, 7.4), Vector3(0, 0.9, 0.0), 38.0],
	["top", Vector3(0.01, 10.0, 0.0), Vector3(0, 0, 0.0), 38.0],
]

var out := ""
var model_name := "engine_lf8"
var n := 0
var cam: Camera3D
var hlf: Node3D


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0]
	if args.size() > 1:
		model_name = args[1]
	root.size = Vector2i(1600, 800)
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
	var eng := UnitKitScript.make(model_name, gear)
	eng.position = Vector3(0, 0, -D.vehicle_size(model_name)[0] * 0.5 + D.VEHICLE_NOSE)  # the middle of the body at z = 0
	root.add_child(eng)
	var reel := UnitKitScript.make(model_name + "_reel", gear)
	eng.add_child(reel)
	var bb: AABB = eng.mesh.get_aabb()
	print("%s size %s (VEHICLE_SIZE %s) from %s" % [model_name, bb.size, D.vehicle_size(model_name), bb.position])
	for k in 2:  # where the beacon lamps land: D.vehicle_point of the base lamp boxes
		var lo := D.vehicle_point(model_name, [Vector3(-0.34, 1.01, -0.84), Vector3(0.04, 1.01, -0.84)][k])
		print("lamp %d starts at %s; rear axle %.3f" % [k, lo, D.rear_axle(model_name)])
	hlf = UnitKitScript.make("engine", gear)
	hlf.position = Vector3(-2.2, 0, -1.6)  # same middle as the model beside it
	root.add_child(hlf)
	var hlf_reel := UnitKitScript.make("engine_reel", gear)
	hlf.add_child(hlf_reel)
	cam = Camera3D.new()
	root.add_child(cam)


func _process(_d: float) -> bool:
	n += 1
	var i := (n - 1) / 6
	if i >= VIEWS.size():
		quit()
		return false
	var v: Array = VIEWS[i]
	cam.fov = v[3]
	hlf.visible = v[0] != "side"  # the side view is the new engine alone
	cam.position = v[1]
	cam.look_at(v[2], Vector3.UP if v[0] != "top" else Vector3(0, 0, -1))
	if n % 6 == 0:
		root.get_texture().get_image().save_png(out.path_join(v[0] + ".png"))
	return false
