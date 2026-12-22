extends Node3D
## Two headlight beams at the front (-Z) of a vehicle model, slightly dipped.
## They are night lights: the daylight controller turns them up as it gets dark.
## Without a daylight controller (ambient cars) the owner switches them with set_on().
## Vehicles with fog lamps or work lamps (LAMPS) get a beam for those too: fog lamps go with the
## headlights, work lamps only while the vehicle stands at a job (set_work).
## The beams cast no shadows, so a shut bay door would not stop them: set_door() dims them instead.

const FireStation = preload("res://scripts/world/fire_station.gd")
const ENERGY := 2.5
const FOG_ENERGY := 1.2
const WORK_ENERGY := 2.0
## Further lamps by vehicle type (D.VEHICLE_SIZE key), one beam per lamp or pair, at the lamps drawn by
## tools/blender/make_units_kit.py: [work lamp, place in model space (u), turn about the up axis
## (degrees, 180 = to the back), dip (degrees)].
const LAMPS := {
	"ambulance": [[false, Vector3(0.0, 0.27, -0.98), 0.0, -8.0]],
	"carrier_mzf": [[false, Vector3(0.0, 0.43, -0.98), 0.0, -10.0]],
	"carrier_4x4": [[true, Vector3(0.0, 1.61, -0.08), 0.0, -30.0]],
	"engine_gtlf": [[true, Vector3(0.0, 1.68, 5.39), 180.0, -40.0]],
	"engine_lf8": [[true, Vector3(0.0, 1.6, 3.59), 180.0, -40.0]],
	"engine_lf16": [[true, Vector3(-0.59, 1.57, -0.33), 0.0, -25.0]],
	"ladder": [[true, Vector3(0.0, 1.39, 5.39), 180.0, -40.0]],
}

var _daylight: Node = null
var _front: Array = []       # [SpotLight3D, full energy] of the headlights and fog lamps
var _front_at := Vector3.ZERO  # middle of the headlights, model space
var _door := 1.0             # share of the front beams that gets past the bay door
var _work: Array = []        # the work lamps' SpotLight3D
var working := false         # work lamps switched on (they shine only when it is dark)


func setup(model: MeshInstance3D, daylight: Node, size_id := "") -> void:
	_daylight = daylight
	var box: AABB = model.mesh.get_aabb()
	var front := box.position.z - 0.02
	var half := box.size.x * 0.32
	_front_at = Vector3(0.0, 0.42, front)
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
			_front.append([l, ENERGY])
		else:
			l.light_energy = ENERGY
	if daylight:
		for lamp in LAMPS.get(size_id, []):
			_add_lamp(lamp)


func _add_lamp(lamp: Array) -> void:
	var l := SpotLight3D.new()
	l.light_color = Color(1.0, 0.95, 0.85)
	l.spot_range = 6.0
	l.spot_angle = 45.0
	l.position = lamp[1]
	l.rotation_degrees = Vector3(lamp[3], lamp[2], 0)
	add_child(l)
	if lamp[0]:
		_work.append(l)
		l.set_meta("power", 0.0)  # off until set_work(true)
		_daylight.add_night_light(l, WORK_ENERGY)
		_apply_work()
	else:
		_daylight.add_night_light(l, FOG_ENERGY)
		_front.append([l, FOG_ENERGY])


## Dims the front beams by how far bay k's door is up while the vehicle's front is behind it.
## Call every frame; station may be null and k -1 (no bay): full beams.
func set_door(station: Node3D, k: int) -> void:
	var share := 1.0
	if station != null and k >= 0 and station.is_built(k):
		var at: Vector3 = to_global(_front_at) - station.bay_center(k)
		if absf(at.x) < FireStation.DOOR_X and absf(at.z) < station.game.TILE * 0.5:
			share = station.door_amount(k)
	if share == _door:
		return
	_door = share
	for f in _front:
		var l: Light3D = f[0]
		l.set_meta("power", share)  # the daylight controller keeps it from then on
		l.light_energy = float(f[1]) * _daylight.night * share
		l.visible = l.light_energy > 0.01


## Work lamps on or off (the owner: on while standing at a job).
func set_work(on: bool) -> void:
	if on == working:
		return
	working = on
	for l in _work:
		l.set_meta("power", 1.0 if on else 0.0)
	_apply_work()


## Applies a switch at once; from then on the daylight controller keeps the "power" meta.
func _apply_work() -> void:
	for l in _work:
		var e: float = WORK_ENERGY * _daylight.night if working else 0.0
		(l as Light3D).light_energy = e
		(l as Light3D).visible = e > 0.01


## Beams on at `level` (0..1 of full), or off (hidden: costs nothing to render).
func set_on(on: bool, level := 1.0) -> void:
	visible = on
	if on:
		for l in get_children():
			(l as Light3D).light_energy = ENERGY * level
