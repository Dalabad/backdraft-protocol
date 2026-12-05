extends Node3D
## Two headlight beams at the front (-Z) of a vehicle model, slightly dipped.
## They are night lights: the daylight controller turns them up as it gets dark.
## Without a daylight controller (ambient cars) the owner switches them with set_on().

const ENERGY := 2.5


func setup(model: MeshInstance3D, daylight: Node) -> void:
	var box: AABB = model.mesh.get_aabb()
	var front := box.position.z - 0.02
	var half := box.size.x * 0.32
	for sx in [-1.0, 1.0]:
		var l := SpotLight3D.new()
		l.light_color = Color(1.0, 0.93, 0.8)
		l.spot_range = 7.0
		l.spot_angle = 28.0
		l.spot_attenuation = 0.8
		l.position = Vector3(sx * half, 0.42, front)
		l.rotation_degrees = Vector3(-12, 0, 0)  # SpotLight3D shines along -Z: forward, dipped
		add_child(l)
		if daylight:
			daylight.add_night_light(l, ENERGY)
		else:
			l.light_energy = ENERGY


## Beams on at `level` (0..1 of full), or off (hidden: costs nothing to render).
func set_on(on: bool, level := 1.0) -> void:
	visible = on
	if on:
		for l in get_children():
			(l as Light3D).light_energy = ENERGY * level
