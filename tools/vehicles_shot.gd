extends SceneTree
## Look check for every vehicle of the units kit: a front and a rear three-quarter view of each,
## one at a time, saved to <out dir>/<label>/<vehicle>_<view>.png. Run it once with the label
## "old" before a look change and once with "new" after it: the "new" run also writes
## <out dir>/compare/<vehicle>.png, the old views on the left and the new ones on the right.
##   Godot --audio-driver Dummy --path . -s res://tools/vehicles_shot.gd -- <out dir> <label>
const UnitKitScript = preload("res://scripts/world/unit_kit.gd")
const LadderTruck = preload("res://scripts/units/ladder_truck.gd")
const D = preload("res://scripts/core/game_data.gd")

const VEHICLES := ["engine", "engine_gtlf", "engine_lf8", "engine_lf16", "ladder", "crew_van",
	"carrier_4x4", "carrier_mzf", "carrier_mtf", "ambulance", "tow_truck", "car_sedan", "car_hatch"]
## [view name, camera direction from the vehicle centre (the vehicle faces -Z)]
const VIEWS := [["front", Vector3(0.75, 0.45, -1.0)], ["rear", Vector3(-0.75, 0.45, 1.0)]]
const SHOT := Vector2i(1200, 675)  # one view on the comparison sheet
const FRAMES_PER_SHOT := 6

var out := ""
var label := ""
var n := 0
var cam: Camera3D
var holder: Node3D
var current := -1


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0]
	label = args[1] if args.size() > 1 else "new"
	DirAccess.make_dir_recursive_absolute(out.path_join(label))
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.62, 0.7, 0.8)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.75, 0.78, 0.85)
	env.environment.ambient_light_energy = 0.7
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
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
	cam = Camera3D.new()
	cam.fov = 35.0
	root.add_child(cam)


## The vehicle as the game shows it parked: body with its reel and deck gun, the ladder truck
## with its folded ladder.
func _build(model: String) -> Node3D:
	var gear := StandardMaterial3D.new()
	gear.albedo_color = D.GEAR_COLOR
	var paint := gear
	if model.begins_with("car_"):
		paint = StandardMaterial3D.new()
		paint.albedo_color = Color(0.2, 0.42, 0.75)
	var body := UnitKitScript.make(model, paint)
	if model == "ladder":
		body.add_child(UnitKitScript.make("ladder_crew", gear))
		var rig: Node3D = LadderTruck.new()
		rig.setup(body, gear)
		return body
	for extra in [model + "_reel", model + "_gun"]:
		if UnitKitScript.has(extra):
			var part := UnitKitScript.make(extra, gear)
			part.position = UnitKitScript.origin(extra)
			body.add_child(part)
	return body


func _process(_d: float) -> bool:
	var shot := n / FRAMES_PER_SHOT
	var vi := shot / VIEWS.size()
	if vi >= VEHICLES.size():
		if label == "new":
			_compare()
		quit()
		return false
	var model: String = VEHICLES[vi]
	if vi != current:
		current = vi
		if holder:
			holder.queue_free()
		holder = _build(model)
		root.add_child(holder)
	var box := UnitKitScript.mesh_of(holder).get_aabb()
	var centre := box.get_center()
	var reach := box.size.length()
	var view: Array = VIEWS[shot % VIEWS.size()]
	cam.position = centre + (view[1] as Vector3).normalized() * reach * 1.25
	cam.look_at(centre, Vector3.UP)
	n += 1
	if n % FRAMES_PER_SHOT == 0:
		var path := out.path_join(label).path_join("%s_%s.png" % [model, view[0]])
		root.get_texture().get_image().save_png(path)
	return false


## compare/<vehicle>.png: one row per view, the "old" shot left of the "new" one.
func _compare() -> void:
	DirAccess.make_dir_recursive_absolute(out.path_join("compare"))
	for model in VEHICLES:
		var sheet := Image.create(SHOT.x * 2, SHOT.y * VIEWS.size(), false, Image.FORMAT_RGBA8)
		sheet.fill(Color.WHITE)
		for r in VIEWS.size():
			for c in 2:
				var file := out.path_join(["old", "new"][c]).path_join("%s_%s.png" % [model, VIEWS[r][0]])
				if not FileAccess.file_exists(file):
					continue
				var img := Image.load_from_file(file)
				img.convert(Image.FORMAT_RGBA8)
				img.resize(SHOT.x, SHOT.y, Image.INTERPOLATE_LANCZOS)
				sheet.blit_rect(img, Rect2i(Vector2i.ZERO, SHOT), Vector2i(c * SHOT.x, r * SHOT.y))
		sheet.fill_rect(Rect2i(SHOT.x - 2, 0, 4, sheet.get_height()), Color.WHITE)  # divider
		sheet.save_png(out.path_join("compare").path_join(model + ".png"))
	print("SHOT done")
