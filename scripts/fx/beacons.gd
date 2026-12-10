extends Node3D
## Emergency light bar: two flashing lamps laid exactly over the light bar baked into the kit
## model (tools/blender/make_units_kit.py), left on in slots 0 and 2, right on in slots 4 and 6
## of a 0.8 s cycle, each with a coloured glow. Added as a child of the model, so it turns with it.

const D = preload("res://scripts/core/game_data.gd")

## Lamp boxes in the kit's base drawing (front = -Z), copied from the kit: [left min,
## left max, right min, right max]. Placed on the real-scale model through D.vehicle_point.
const LAMPS := {
	"engine": [Vector3(-0.34, 1.01, -0.84), Vector3(-0.04, 1.07, -0.76),
		Vector3(0.04, 1.01, -0.84), Vector3(0.34, 1.07, -0.76)],
	"crew_van": [Vector3(-0.34, 1.16, -0.65), Vector3(-0.03, 1.22, -0.55),
		Vector3(0.03, 1.16, -0.65), Vector3(0.34, 1.22, -0.55)],
	"ambulance": [Vector3(-0.32, 1.0, -0.69), Vector3(-0.03, 1.06, -0.61),
		Vector3(0.03, 1.0, -0.69), Vector3(0.32, 1.06, -0.61)],
	"tow_truck": [Vector3(-0.32, 1.1, -0.48), Vector3(-0.08, 1.18, -0.34),
		Vector3(0.08, 1.1, -0.48), Vector3(0.32, 1.18, -0.34)],
}
const RED := Color(1.0, 0.08, 0.05)
const BLUE := Color(0.1, 0.3, 1.0)
const AMBER := Color(1.0, 0.55, 0.05)
const CYCLE := 0.8
const GROW := 0.01  # the flashing box covers the baked lamp by this much on every side

var beacons: Array = []        # [MeshInstance3D left, MeshInstance3D right]
var lights: Array = []         # [OmniLight3D left, OmniLight3D right]
var mats: Array = []           # [[on, off] left, [on, off] right]
var flash_offset := 0.0
var active := true


## Lay the lamps over the baked light bar of kit model `model_name` (a key of LAMPS),
## stretched like vehicle `size_id` (D.VEHICLE_STRETCH key; defaults to model_name).
## Add this node to the model before or after; it places itself at the model's origin.
func setup(model: Node3D, model_name: String, size_id := "") -> void:
	if size_id == "":
		size_id = model_name
	if get_parent() != model:
		if get_parent():
			get_parent().remove_child(self)
		model.add_child(self)
	transform = Transform3D.IDENTITY
	flash_offset = randf() * 2.0
	var cols := [AMBER, AMBER] if model_name == "tow_truck" else [RED, BLUE]
	var box: Array = LAMPS[model_name]
	for k in 2:
		var lo: Vector3 = D.vehicle_point(size_id, box[k * 2]) - Vector3.ONE * GROW
		var hi: Vector3 = D.vehicle_point(size_id, box[k * 2 + 1]) + Vector3.ONE * GROW
		var on := StandardMaterial3D.new()
		on.albedo_color = cols[k]
		on.emission_enabled = true
		on.emission = cols[k]
		on.emission_energy_multiplier = 6.0
		var off := StandardMaterial3D.new()
		off.albedo_color = (cols[k] as Color).darkened(0.85)  # near-black when off: a dimmer colour still reads as "lit"
		mats.append([on, off])
		var m := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = hi - lo
		m.mesh = bm
		m.position = (lo + hi) * 0.5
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


## Which lamps are lit at time t (s): [left, right].
func lit_at(t: float) -> Array:
	var slot := int(fmod(t + flash_offset, CYCLE) / CYCLE * 8.0)  # left on 0,2 / right on 4,6
	return [active and (slot == 0 or slot == 2), active and (slot == 4 or slot == 6)]


func flash(t := -1.0) -> void:
	if t < 0.0:
		t = Time.get_ticks_msec() / 1000.0
	var lit := lit_at(t)
	for k in beacons.size():
		var on: bool = lit[k]
		(beacons[k] as MeshInstance3D).material_override = mats[k][0] if on else mats[k][1]
		(lights[k] as OmniLight3D).light_energy = 3.0 if on else 0.0
