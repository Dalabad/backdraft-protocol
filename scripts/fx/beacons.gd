extends Node3D
## Emergency light bar: two flashing lamps laid exactly over the light bar baked into the kit
## model (tools/blender/make_units_kit.py), left on in slots 0 and 2, right on in slots 4 and 6
## of a 0.8 s cycle, each with a coloured glow. Added as a child of the model, so it turns with it.
## The big engines (HLF, GTLF) and the ladder truck also carry a pair of round beacons on the rear
## corners of the roof, and the ambulance blue lights on the corners of its box (CORNERS), flashing
## with the bar's lamp on the same side.
## Older vehicles (D.vehicle_era) carry turning beacons instead of the LED bar, laid over the kit's
## round domes (DOMES): the 1990s engine's two blue domes each sweep a beam round, half a turn apart;
## an oldtimer's one blue dome turns slower. A turning lamp glows while on and flares once a turn, as its
## mirror faces the front; a spot light turns with it and sweeps the street.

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
## Rear roof beacons by vehicle type (D.VEHICLE_STRETCH key): the right-hand lamp's base centre in model
## space (u); the left one is its mirror. From the kit drawings: the HLF's rear roof corner (base drawing
## x 0.42, y 0.96, z 0.93), the GTLF's and the ladder truck's at a 0.25 m from the tail, 0.95 m off centre,
## on the 3.0 m / 2.35 m roof (rear_beacons in the script).
const REAR := {
	"engine": Vector3(0.543, 1.507, 3.586),
	"engine_gtlf": Vector3(0.57, 1.765, 5.2),
	"ladder": Vector3(0.57, 1.41, 5.2),
}
const REAR_BAKED := ["engine_gtlf", "ladder"]  # these models carry the base and dome themselves
const REAR_R := 0.08      # dome radius (u)
const REAR_H := 0.11      # dome height
const REAR_BASE_H := 0.03 # dark base under it
const REAR_GLOW_RANGE := 3.0
## Further blue lights baked into a model, as boxes on its right side in the base drawing [min, max]; the
## left ones mirror them. Each flashes with the bar's lamp on its side.
const CORNERS := {
	"ambulance": [[Vector3(0.39, 1.22, -0.4), Vector3(0.49, 1.28, -0.32)],
		[Vector3(0.39, 1.22, 0.9), Vector3(0.49, 1.28, 0.98)]],
}
## Seconds per turn of a turning beacon, by era (D.VEHICLE_ERA); the modern LED bar does not turn.
const TURN := {"1990s": 0.5, "oldtimer": 1.1}
## The round turning beacons of the older vehicles, copied from the kit (model space, already real
## size), left before right: centre, the radius at the foot, the radius at the top (-1: a squashed
## sphere, not a cone) and the height.
## engine_lf8: two big blue glasses at the front corners of the cab roof (a 7.15 m, 0.9 m off centre,
## h 2.88..3.12 m, r 0.15 m to 0.14 m; LF8_DOME_* in the script); engine_lf16: the tall blue glass on
## the cab roof (a 5.07 m, h 2.77..3.01 m); carrier_mtf: the blue glass over the cab (a 5.085 m,
## h 2.44..2.68 m); both the LF 8/6's size.
const DOMES := {
	"engine_lf8": [[Vector3(-0.54, 1.8, -0.74), 0.09, 0.084, 0.144],
		[Vector3(0.54, 1.8, -0.74), 0.09, 0.084, 0.144]],
	"engine_lf16": [[Vector3(0.0, 1.734, 0.208), 0.09, 0.084, 0.144]],
	"carrier_mtf": [[Vector3(0.0, 1.536, -0.521), 0.09, 0.084, 0.144]],
}
const TURN_GLOW := 1.5      # emission of a turning lamp that is on, between flares
const TURN_FLARE := 7.0     # extra emission at the flare, when the mirror faces the front
const TURN_LIT := 0.7       # cos of the half-arc around the front in which a turning lamp counts as lit
const SPOT_RANGE := 6.0
const SPOT_ANGLE := 22.0    # degrees, half the beam's width
const SPOT_DIP := -0.12     # the beam dips this much (radians) toward the street
const RED := Color(1.0, 0.08, 0.05)
const BLUE := Color(0.1, 0.3, 1.0)
const AMBER := Color(1.0, 0.55, 0.05)
const CYCLE := 0.8
const GROW := 0.01  # the flashing box covers the baked lamp by this much on every side

var beacons: Array = []        # [MeshInstance3D left, MeshInstance3D right]; [dome] on an oldtimer
var lights: Array = []         # one per lamp: OmniLight3D on the LED bar, a turning SpotLight3D otherwise
var mats: Array = []           # [[on, off] left, [on, off] right]
var era := "modern"            # D.vehicle_era of the vehicle: "modern", "1990s", "oldtimer" or "horse"
var turn := 0.0                # seconds per turn of a turning lamp (0: the LED bar flashes)
var rear: Array = []           # rear roof beacon domes [left, right] (empty when the vehicle has none)
var rear_lights: Array = []    # the glow over each rear dome
var corners: Array = []        # [MeshInstance3D, side 0 left / 1 right] of every CORNERS light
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
	era = D.vehicle_era(size_id) if model_name in ["engine", "crew_van"] else "modern"
	turn = TURN.get(era, 0.0)
	if era == "horse":
		return  # no lights: `active` alone (its bell)
	if DOMES.has(size_id) and turn > 0.0:
		for d in DOMES[size_id]:
			_add_dome(d)
		return
	var cols := [AMBER, AMBER] if model_name == "tow_truck" else ([BLUE, BLUE] if turn > 0.0 or model_name == "ambulance" else [RED, BLUE])
	var box: Array = LAMPS[model_name]
	for k in 2:
		var lo: Vector3 = D.vehicle_point(size_id, box[k * 2]) - Vector3.ONE * GROW
		var hi: Vector3 = D.vehicle_point(size_id, box[k * 2 + 1]) + Vector3.ONE * GROW
		var bm := BoxMesh.new()
		bm.size = hi - lo
		_add_lamp(bm, (lo + hi) * 0.5, cols[k])
	if REAR.has(size_id):
		_add_rear(REAR[size_id], size_id in REAR_BAKED)
	for c in CORNERS.get(size_id, []):
		_add_corner(D.vehicle_point(size_id, c[0]), D.vehicle_point(size_id, c[1]))


## One lamp: `mesh` at `at`, an on and an off material in colour `col`, and its light (a glow
## over the LED bar, a spot light that turns with a turning lamp).
func _add_lamp(mesh: Mesh, at: Vector3, col: Color) -> void:
	var on := StandardMaterial3D.new()
	on.albedo_color = col
	on.emission_enabled = true
	on.emission = col
	on.emission_energy_multiplier = 6.0 if turn <= 0.0 else TURN_GLOW
	var off := StandardMaterial3D.new()
	off.albedo_color = col.darkened(0.85)  # near-black when off: a dimmer colour still reads as "lit"
	mats.append([on, off])
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.position = at
	m.material_override = off
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(m)
	beacons.append(m)
	if turn > 0.0:
		var s := SpotLight3D.new()
		s.light_color = col
		s.spot_range = SPOT_RANGE
		s.spot_angle = SPOT_ANGLE
		s.light_energy = 0.0
		s.position = at
		add_child(s)
		lights.append(s)
		return
	var l := OmniLight3D.new()
	l.light_color = col
	l.omni_range = 4.5
	l.light_energy = 0.0
	l.position = at + Vector3(0, 0.2, 0)
	add_child(l)
	lights.append(l)


## A turning dome laid over the kit's (`d`: one dome of a DOMES entry), GROW bigger all round.
func _add_dome(d: Array) -> void:
	var mesh: Mesh
	if float(d[2]) < 0.0:
		var sm := SphereMesh.new()
		sm.radius = float(d[1]) + GROW
		sm.height = float(d[3]) + GROW * 2.0
		mesh = sm
	else:
		var cm := CylinderMesh.new()
		cm.bottom_radius = float(d[1]) + GROW
		cm.top_radius = float(d[2]) + GROW
		cm.height = float(d[3]) + GROW * 2.0
		mesh = cm
	_add_lamp(mesh, d[0], BLUE)


## A pair of baked box lights (`lo`..`hi` on the right, its mirror on the left), GROW bigger all round.
func _add_corner(lo: Vector3, hi: Vector3) -> void:
	var bm := BoxMesh.new()
	bm.size = hi - lo + Vector3.ONE * GROW * 2.0
	var mid := (lo + hi) * 0.5
	for k in 2:
		var m := MeshInstance3D.new()
		m.mesh = bm
		m.position = Vector3(-mid.x if k == 0 else mid.x, mid.y, mid.z)
		m.material_override = mats[k][1]
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(m)
		corners.append([m, k])


## Two round beacons on the rear roof corners: a dark base (unless the model has it) and a dome that
## flashes like the bar, with a glow.
func _add_rear(right: Vector3, baked: bool) -> void:
	var base_mat := StandardMaterial3D.new()
	base_mat.albedo_color = Color(0.1, 0.1, 0.11)
	for k in 2:
		var p := Vector3(-right.x if k == 0 else right.x, right.y, right.z)
		if not baked:
			var base := MeshInstance3D.new()
			var bc := CylinderMesh.new()
			bc.top_radius = REAR_R * 1.25
			bc.bottom_radius = REAR_R * 1.25
			bc.height = REAR_BASE_H
			base.mesh = bc
			base.material_override = base_mat
			base.position = p + Vector3(0.0, REAR_BASE_H * 0.5, 0.0)
			add_child(base)
		var dome := MeshInstance3D.new()
		var dc := CylinderMesh.new()
		dc.top_radius = REAR_R * 0.8 + GROW
		dc.bottom_radius = REAR_R + GROW
		dc.height = REAR_H + GROW
		dome.mesh = dc
		dome.material_override = mats[k][1]
		dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		dome.position = p + Vector3(0.0, REAR_BASE_H + (REAR_H + GROW) * 0.5, 0.0)
		add_child(dome)
		rear.append(dome)
		var l := OmniLight3D.new()
		l.light_color = (mats[k][0] as StandardMaterial3D).emission
		l.omni_range = REAR_GLOW_RANGE
		l.light_energy = 0.0
		l.position = dome.position + Vector3(0.0, 0.2, 0.0)
		add_child(l)
		rear_lights.append(l)


## Which lamps are lit at time t (s), one entry per lamp: [left, right] on a bar or a 1990s engine,
## [dome] on an oldtimer. A turning lamp counts as lit while its beam faces the front.
func lit_at(t: float) -> Array:
	if turn > 0.0:
		var out := []
		for k in beacons.size():
			out.append(active and cos(beam_angle(k, t)) > TURN_LIT)
		return out
	var slot := int(fmod(t + flash_offset, CYCLE) / CYCLE * 8.0)  # left on 0,2 / right on 4,6
	return [active and (slot == 0 or slot == 2), active and (slot == 4 or slot == 6)]


## Where turning lamp k's beam points at time t: radians about the model's up axis, 0 = to the
## front (-Z). A pair turns half a turn apart, so their flares alternate.
func beam_angle(k: int, t: float) -> float:
	if turn <= 0.0:
		return 0.0
	return fposmod(TAU * (t + flash_offset) / turn + PI * k, TAU)


func flash(t := -1.0) -> void:
	if t < 0.0:
		t = Time.get_ticks_msec() / 1000.0
	if turn > 0.0:
		_turn(t)
		return
	var lit := lit_at(t)
	for k in beacons.size():
		var on: bool = lit[k]
		(beacons[k] as MeshInstance3D).material_override = mats[k][0] if on else mats[k][1]
		(lights[k] as OmniLight3D).light_energy = 3.0 if on else 0.0
		if k < rear.size():
			(rear[k] as MeshInstance3D).material_override = mats[k][0] if on else mats[k][1]
			(rear_lights[k] as OmniLight3D).light_energy = 2.0 if on else 0.0
	for c in corners:
		(c[0] as MeshInstance3D).material_override = mats[c[1]][0] if lit[c[1]] else mats[c[1]][1]


## Turning lamps: each glows while on, flares as its beam passes the front, and its spot light
## points along the beam.
func _turn(t: float) -> void:
	for k in beacons.size():
		var a := beam_angle(k, t)
		var on: StandardMaterial3D = mats[k][0]
		on.emission_energy_multiplier = TURN_GLOW + TURN_FLARE * pow(maxf(0.0, cos(a)), 4.0)
		(beacons[k] as MeshInstance3D).material_override = on if active else mats[k][1]
		var s := lights[k] as SpotLight3D
		s.rotation = Vector3(SPOT_DIP, a, 0.0)
		s.light_energy = 4.0 if active else 0.0
