extends SceneTree
## Look check for the EMS helicopter (scripts/world/helicopter.gd) from several sides, saved to
## <out dir>/heli_<view>.png.
##   Godot --audio-driver Dummy --path . -s res://tools/heli_shot.gd -- <out dir>
const HelicopterScript = preload("res://scripts/world/helicopter.gd")

## [view name, camera direction from the helicopter's centre (it faces -Z), distance]
const VIEWS := [["side", Vector3(1.0, 0.05, -0.1), 9.0], ["front", Vector3(0.75, 0.4, -1.0), 8.0],
	["rear", Vector3(-0.75, 0.45, 1.0), 8.0], ["game", Vector3(1.0, 1.1, 1.0), 14.0]]
const FRAMES_PER_SHOT := 6

var out := ""
var n := 0
var cam: Camera3D


func _initialize() -> void:
	out = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.45, 0.62, 0.8)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.75, 0.78, 0.85)
	env.environment.ambient_light_energy = 0.7
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 125, 0)
	sun.shadow_enabled = true
	root.add_child(sun)
	var heli: Node3D = HelicopterScript.new()
	root.add_child(heli)
	heli._build()
	heli.rotor.rotation.y = 0.3
	cam = Camera3D.new()
	cam.fov = 35.0
	root.add_child(cam)


func _process(_d: float) -> bool:
	var shot := n / FRAMES_PER_SHOT
	if shot >= VIEWS.size():
		print("SHOT done")
		quit()
		return false
	var view: Array = VIEWS[shot]
	var centre := Vector3(0.0, 0.8, 0.7)
	cam.position = centre + (view[1] as Vector3).normalized() * float(view[2])
	cam.look_at(centre, Vector3.UP)
	n += 1
	if n % FRAMES_PER_SHOT == 0:
		root.get_texture().get_image().save_png(out.path_join("heli_%s.png" % view[0]))
	return false
