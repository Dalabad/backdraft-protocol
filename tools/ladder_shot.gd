extends SceneTree
## Model check for the ladder truck (kit model "ladder" and its moving parts, ladder_truck.gd):
## travelling, deployed, raised and extended, turned, the boarding pose behind the truck and a
## close-up of the basket, saved to the folder given after "--". Today's engine stands beside
## the folded truck for scale.
##   Godot --audio-driver Dummy --path . -s res://tools/ladder_shot.gd -- <out dir>
const UnitKitScript = preload("res://scripts/world/unit_kit.gd")
const LadderTruck = preload("res://scripts/units/ladder_truck.gd")
const D = preload("res://scripts/core/game_data.gd")
const Beacons = preload("res://scripts/fx/beacons.gd")

const U := 0.6
# [file name, pose, camera position, look-at target, field of view]
# Camera positions are in truck-model space (the truck faces -Z, its tail is at z = +5.35).
const VIEWS := [
	["side", "folded", Vector3(-12.0, 1.4, 2.2), Vector3(0, 1.0, 2.2), 38.0],
	["front34", "folded", Vector3(6.0, 3.0, -6.5), Vector3(0, 1.0, 2.2), 38.0],
	["rear34", "folded", Vector3(6.0, 3.0, 11.0), Vector3(0, 1.0, 2.2), 38.0],
	["top", "folded", Vector3(0.01, 13.0, 2.2), Vector3(0, 0, 2.2), 38.0],
	["deployed", "deployed", Vector3(-9.0, 4.5, -3.0), Vector3(0, 1.5, 2.4), 45.0],
	["deployed_front", "deployed", Vector3(7.0, 3.5, -7.5), Vector3(0, 1.5, 2.4), 45.0],
	["working_side", "working", Vector3(-22.0, 6.0, 2.5), Vector3(0, 4.0, 1.0), 45.0],
	["working_turned", "turned", Vector3(15.0, 8.0, 14.0), Vector3(0, 4.5, 0.5), 50.0],
	["working_top", "turned", Vector3(0.01, 24.0, 0.0), Vector3(0, 0, 0.0), 45.0],
	["ground_side", "ground", Vector3(-14.0, 3.0, 11.0), Vector3(0, 0.8, 9.0), 45.0],
	["ground_rear", "ground", Vector3(7.0, 4.0, 22.0), Vector3(0, 1.0, 7.0), 45.0],
	["basket", "working", Vector3(-4.6, 8.8, -7.6), Vector3(0, 7.5, -2.5), 40.0],
	["basket_ground", "ground_open", Vector3(-3.0, 1.5, 16.5), Vector3(0, 0.6, 14.0), 50.0],
	["attack_basket", "attack", Vector3(-4.6, 8.8, -7.6), Vector3(0, 7.5, -2.5), 40.0],
	["attack_side", "attack", Vector3(-22.0, 6.0, 2.5), Vector3(0, 4.0, 1.0), 45.0],
	["attack_aimed", "attack_aimed", Vector3(-3.5, 9.5, -8.5), Vector3(0, 7.5, -2.5), 40.0],
	["attack_top", "attack", Vector3(0.01, 11.5, -2.5), Vector3(0, 7.6, -2.5), 30.0],
	["crew_ground", "ground_crew", Vector3(-6.0, 3.0, 16.0), Vector3(0, 0.6, 11.0), 50.0],
	["crew_up", "crew_up", Vector3(-4.6, 8.8, -7.6), Vector3(0, 7.5, -2.5), 40.0],
	["ram", "deployed", Vector3(-3.5, 2.6, 0.5), Vector3(0, 1.5, 2.6), 40.0],
	["rear_beacons", "folded", Vector3(4.0, 3.2, 12.0), Vector3(-1.0, 1.2, 4.0), 45.0],
	["intake", "folded", Vector3(-4.5, 1.2, 6.5), Vector3(0, 0.7, 3.6), 40.0],
]

var out := ""
var n := 0
var cam: Camera3D
var truck: Node3D
var rig: Node3D
var hlf: Node3D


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
	plane.size = Vector2(80, 80)
	ground.mesh = plane
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.32, 0.33, 0.36)
	ground.material_override = gm
	root.add_child(ground)
	var gear := StandardMaterial3D.new()
	gear.albedo_color = D.GEAR_COLOR
	truck = UnitKitScript.make("ladder", gear)
	root.add_child(truck)
	truck.add_child(UnitKitScript.make("ladder_crew", gear))
	rig = LadderTruck.new()
	rig.setup(truck, gear)
	hlf = UnitKitScript.make("engine", gear)
	hlf.position = Vector3(-2.6, 0, 0)
	root.add_child(hlf)
	for pair in [[truck, "ladder"], [hlf, "engine"]]:  # rear roof beacons, the left lamp lit
		var bar := Beacons.new()
		bar.setup(pair[0], "engine", pair[1])
		bar.flash(0.0 - bar.flash_offset + 0.01)
	cam = Camera3D.new()
	root.add_child(cam)


func _pose(p: String) -> void:
	rig.mode = LadderTruck.Mode.ATTACK if p.begins_with("attack") else LadderTruck.Mode.RESCUE
	rig.aim_gun(-35.0, -12.0) if p == "attack_aimed" else rig.aim_gun(0.0, LadderTruck.GUN_PITCH_READY)
	rig.set_pose_folded()
	match p:
		"ground_crew", "crew_up":  # the crew walks from the cab into the basket on the ground
			rig.set_pose_deployed()
			rig.go_ground()
			rig.finish_now()
			if p == "crew_up":
				rig.move_to(0.0, 43.0, 1.0)
				rig.finish_now()
		"attack", "attack_aimed":  # working pose, gun up (and swung to the left, tilted down)
			rig.set_pose_deployed()
			rig.set_elevation(43.0)
			rig.set_extension(1.0)
		"deployed":
			rig.set_pose_deployed()
		"working":  # up and out at the 5th storey angle (about 43 degrees)
			rig.set_pose_deployed()
			rig.set_elevation(43.0)
			rig.set_extension(1.0)
		"turned":
			rig.set_pose_deployed()
			rig.set_elevation(43.0)
			rig.set_extension(1.0)
			rig.set_turn(90.0)
		"ground", "ground_open":
			rig.set_pose_deployed()
			var g := LadderTruck.ground_pose()
			rig.set_turn(g.turn)
			rig.set_extension(g.ext)
			rig.set_elevation(g.elev)
			rig.set_flap(1.0 if p == "ground_open" else 0.0)
	hlf.visible = false


func _process(_d: float) -> bool:
	n += 1
	var i := (n - 1) / 6
	if i >= VIEWS.size():
		quit()
		return false
	var v: Array = VIEWS[i]
	if (n - 1) % 6 == 0:
		_pose(v[1])
		hlf.visible = v[0] in ["front34", "top", "rear_beacons"]  # today's engine beside it for scale
	cam.fov = v[4]
	cam.position = v[2]
	var flat: bool = str(v[0]).ends_with("top")
	cam.look_at(v[3], Vector3.UP if not flat else Vector3(0, 0, -1))
	if n % 6 == 0:
		root.get_texture().get_image().save_png(out.path_join(v[0] + ".png"))
	return false
