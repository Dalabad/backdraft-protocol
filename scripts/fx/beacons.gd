extends Node3D
## Emergency light bar (engines, ambulances): red and blue roof beacons flashing
## in turn (red, red, blue, blue), each with a coloured glow.

var beacons: Array = []        # [MeshInstance3D red, MeshInstance3D blue]
var lights: Array = []         # [OmniLight3D red, OmniLight3D blue]
var mats: Array = []           # [[on, off] red, [on, off] blue]
var flash_offset := 0.0
var active := true


## Put the bar on top of `model` (front = -Z), `front` = 0..1 along the model from the front.
func setup(model: MeshInstance3D, front := 0.2, spread := 0.17) -> void:
	var box: AABB = model.mesh.get_aabb()
	var top := box.end.y
	var front_z := box.position.z + box.size.z * front
	flash_offset = randf() * 2.0
	var cols := [Color(1.0, 0.08, 0.05), Color(0.1, 0.3, 1.0)]
	for k in 2:
		var on := StandardMaterial3D.new()
		on.albedo_color = cols[k]
		on.emission_enabled = true
		on.emission = cols[k]
		on.emission_energy_multiplier = 6.0
		var off := StandardMaterial3D.new()
		off.albedo_color = (cols[k] as Color).darkened(0.85)  # near-black when off: a dimmer red still reads as "lit"
		mats.append([on, off])
		var m := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.26, 0.12, 0.16)
		m.mesh = bm
		m.position = Vector3(-spread if k == 0 else spread, top + 0.06, front_z)
		m.material_override = off
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(m)
		beacons.append(m)
		var l := OmniLight3D.new()
		l.light_color = cols[k]
		l.omni_range = 4.5
		l.light_energy = 0.0
		l.position = m.position + Vector3(0, 0.2, 0)
		add_child(l)
		lights.append(l)


func flash() -> void:
	var t := fmod(Time.get_ticks_msec() / 1000.0 + flash_offset, 0.8) / 0.8  # 0..1 per cycle
	var slot := int(t * 8.0)  # 8 slots: red on 0,2 / blue on 4,6
	var red_on := active and (slot == 0 or slot == 2)
	var blue_on := active and (slot == 4 or slot == 6)
	for k in beacons.size():
		var on: bool = red_on if k == 0 else blue_on
		(beacons[k] as MeshInstance3D).material_override = mats[k][0] if on else mats[k][1]
		(lights[k] as OmniLight3D).light_energy = 3.0 if on else 0.0
