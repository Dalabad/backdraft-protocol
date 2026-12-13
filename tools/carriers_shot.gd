extends SceneTree
## Model check for the troop carriers (carrier_4x4, carrier_mzf, carrier_mtf): side, front and
## rear three-quarter views of each, saved to the folder given after "--", with today's
## carrier (crew_van) beside it for scale. Both carry their crew helmets, as in the game.
##   Godot --audio-driver Dummy --path . -s res://tools/carriers_shot.gd -- <out dir>
const UnitKitScript = preload("res://scripts/world/unit_kit.gd")
const D = preload("res://scripts/core/game_data.gd")

const MODELS := ["carrier_4x4", "carrier_mzf", "carrier_mtf"]
# [file name, camera position, look-at target, field of view, today's carrier position]
const VIEWS := [
	["side", Vector3(9.5, 1.3, 2.4), Vector3(0, 0.8, 2.4), 44.0, Vector3(0, 0, 4.6)],
	["front34", Vector3(4.6, 2.3, -4.6), Vector3(-1.1, 0.8, 0.8), 42.0, Vector3(-2.4, 0, 0)],
	["rear34", Vector3(4.6, 2.3, 6.6), Vector3(-1.1, 0.8, 0.8), 42.0, Vector3(-2.4, 0, 0)],
]

var out := ""
var n := 0
var cam: Camera3D
var mine: Dictionary = {}
var today: Node3D


func _initialize() -> void:
	out = OS.get_cmdline_user_args()[0]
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
	var white := StandardMaterial3D.new()
	white.albedo_color = Color(0.95, 0.95, 0.95)
	for m in MODELS:
		var v := UnitKitScript.make(m, white)
		v.add_child(UnitKitScript.make(m + "_crew", white))
		root.add_child(v)
		mine[m] = v
	today = UnitKitScript.make("crew_van", white)
	today.add_child(UnitKitScript.make("crew_van_crew", white))
	root.add_child(today)
	cam = Camera3D.new()
	root.add_child(cam)


func _process(_d: float) -> bool:
	n += 1
	var i := (n - 1) / 6
	if i >= MODELS.size() * VIEWS.size():
		quit()
		return false
	var model: String = MODELS[i / VIEWS.size()]
	var v: Array = VIEWS[i % VIEWS.size()]
	for m in MODELS:
		(mine[m] as Node3D).visible = m == model
	today.position = v[4]
	cam.fov = v[3]
	cam.position = v[1]
	cam.look_at(v[2], Vector3.UP)
	if n % 6 == 0:
		root.get_texture().get_image().save_png(out.path_join("%s_%s.png" % [model, v[0]]))
	return false
