extends Node3D
## EMS helicopter, purely ambient: flies in over the map edge, lands on the hospital's
## roof pad, waits there D.HELI_WAIT_MIN..MAX s, takes off and flies out again; then
## it is gone (main.gd frees it and sends the next one a few game minutes later).
## Kit model (tools/blender/make_units_kit.py: heli, heli_rotor, heli_fan) with spinning rotors, a red
## beacon, white strobes, red and green position lights, and a landing light at night. It dips its nose
## in cruise and banks in turns. The rotor sound is a loop on the audio manager.
## It keeps clear of raised ladders (ladder_truck.gd clearance_span): in flight it climbs over
## them, it hovers instead of landing next to one, and it stays on the pad until one is gone.

const D = preload("res://scripts/core/game_data.gd")
const UnitKitScript = preload("res://scripts/world/unit_kit.gd")

enum St { IN, DESCEND, WAIT, CLIMB, OUT, DONE }

const HELI_R := 2.9      # rotor disc and tail: the helicopter's reach round its mast (game units)
const LADDER_R := 0.8    # half the width of the ladder and its basket
const CLEAR := 3.0       # gap kept between the helicopter and any part of a raised ladder
const LOOK := 10.0       # how far ahead along its course it looks for ladders

## Lamps in model space (make_units_kit.py HE_U times the drawing's metres).
const BEACON_AT := Vector3(0.0, 1.31, 0.35)
const STROBES_AT: Array[Vector3] = [Vector3(-0.49, 0.86, 2.07), Vector3(0.49, 0.86, 2.07), Vector3(0.0, 1.61, 2.69)]
const POSITION_AT := Vector3(0.44, 0.13, -0.2)  # right-hand (green) light on the step; the left one is red

const TURN_RATE := 1.4   # radians a second
const NOSE_DOWN := 0.13  # pitch at full speed, radians
const BANK := 0.16       # roll at the full turn rate, radians
const LEAN_RATE := 0.25  # how fast the body leans, radians a second
const TURN_ABOVE := 2.0  # height over the pad at which it turns to its way out, clear of the lift house

var game: Node
var st: int = St.IN
var pad := Vector3.ZERO
var exit_point := Vector3.ZERO
var wait_left := 0.0
var body: Node3D         # everything that leans with the helicopter
var heading := 0.0       # course it turns to (rotation.y)
var rotor: Node3D
var tail_rotor: Node3D
var beacon: MeshInstance3D
var strobes: Array[MeshInstance3D] = []
var landing: SpotLight3D
var _t := 0.0
var _mats := {}


func setup(g: Node, pad_pos: Vector3, from: Vector3, to: Vector3) -> void:
	game = g
	pad = pad_pos
	exit_point = to
	position = from
	wait_left = randf_range(D.HELI_WAIT_MIN, D.HELI_WAIT_MAX)
	_build()
	_face(pad)
	rotation.y = heading
	if game.audio:
		game.audio.set_loop(self, "rotor", true, 1.0, -4.0)  # -6 dB = half as loud as before


func _mat(col: Color, glow := 0.0) -> StandardMaterial3D:
	var key := "%s%f" % [col, glow]
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		if glow > 0.0:
			m.emission_enabled = true
			m.emission = col
			m.emission_energy_multiplier = glow
		_mats[key] = m
	return _mats[key]


func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	m.mesh = b
	m.material_override = mat
	m.position = pos
	parent.add_child(m)
	return m


func _build() -> void:
	# Front is -Z, like every unit model.
	body = UnitKitScript.make("heli", null)
	add_child(body)
	rotor = UnitKitScript.make("heli_rotor", null)
	rotor.position = UnitKitScript.origin("heli_rotor")
	body.add_child(rotor)
	tail_rotor = UnitKitScript.make("heli_fan", null)
	tail_rotor.position = UnitKitScript.origin("heli_fan")
	body.add_child(tail_rotor)
	beacon = _box(body, Vector3(0.09, 0.07, 0.09), BEACON_AT, _mat(Color(1.0, 0.1, 0.05)))
	for at in STROBES_AT:
		strobes.append(_box(body, Vector3(0.05, 0.05, 0.05), at, _mat(Color(1, 1, 1))))
	_box(body, Vector3(0.05, 0.04, 0.07), POSITION_AT, _mat(Color(0.1, 1.0, 0.3), 2.5))
	_box(body, Vector3(0.05, 0.04, 0.07), POSITION_AT * Vector3(-1, 1, 1), _mat(Color(1.0, 0.1, 0.05), 2.5))
	landing = SpotLight3D.new()
	landing.position = Vector3(0, 0.3, -0.8)
	landing.rotation_degrees = Vector3(-80, 0, 0)
	landing.spot_range = 18.0
	landing.spot_angle = 22.0
	landing.light_color = Color(1.0, 0.96, 0.85)
	body.add_child(landing)


## Sets the course toward `p`; _lean() turns the helicopter onto it.
func _face(p: Vector3) -> void:
	var d := p - position
	if Vector2(d.x, d.z).length() > 0.05:
		heading = atan2(-d.x, -d.z)


## Turns toward the course and leans the body: nose down with the speed over ground, banked in a turn.
func _lean(from: Vector3, dt: float) -> void:
	if dt <= 0.0:
		return
	var before := rotation.y
	if st != St.WAIT:
		rotation.y = rotate_toward(rotation.y, heading, TURN_RATE * dt)
	var turn := angle_difference(before, rotation.y) / dt
	var speed := Vector2(position.x - from.x, position.z - from.z).length() / dt
	var on_pad := st == St.WAIT
	var pitch := 0.0 if on_pad else -NOSE_DOWN * clampf(speed / D.HELI_SPEED, 0.0, 1.0)
	var roll := 0.0 if on_pad else BANK * clampf(turn / TURN_RATE, -1.0, 1.0)
	body.rotation.x = move_toward(body.rotation.x, pitch, LEAN_RATE * dt)
	body.rotation.z = move_toward(body.rotation.z, roll, LEAN_RATE * dt)


func _process(delta: float) -> void:
	if game != null and not game.manual_step and game.is_playing():
		advance(delta)


func advance(dt: float) -> void:
	_t += dt
	var spin := 0.0 if st == St.DONE else (0.55 if st == St.WAIT else 1.0)
	rotor.rotation.y += dt * 28.0 * spin
	tail_rotor.rotation.x += dt * 40.0 * spin
	# Red beacon once a second, white strobes double-flash.
	var ph := fmod(_t, 1.0)
	beacon.material_override = _mat(Color(1.0, 0.1, 0.05), 6.0 if ph < 0.15 else 0.0)
	var on := ph > 0.5 and (ph < 0.56 or (ph > 0.64 and ph < 0.7))
	for s in strobes:
		s.material_override = _mat(Color(1, 1, 1), 8.0 if on else 0.0)
	var night: float = game.daylight.night if game.daylight else 0.0
	landing.light_energy = 5.0 * night if st != St.WAIT and st != St.OUT else 0.0
	landing.visible = landing.light_energy > 0.01
	var spans := _ladder_spans()
	var from := position
	match st:
		St.IN:
			if _cruise(pad, spans, dt):
				st = St.DESCEND
		St.DESCEND:
			# Down to the pad, but no lower than a ladder beside it allows: it hovers until it is gone.
			var floor_y := maxf(pad.y, _clear_alt(pad, spans))
			# It lands along the roof (world X), whichever way is nearer: the lift house is beside the pad.
			heading = PI * 0.5 if sin(rotation.y) >= 0.0 else -PI * 0.5
			position = position.move_toward(Vector3(pad.x, floor_y, pad.z), D.HELI_CLIMB * dt)
			if position.distance_to(pad) < 0.02:
				position = pad
				st = St.WAIT
		St.WAIT:
			wait_left -= dt
			if wait_left <= 0.0 and _clear_alt(pad, spans) <= pad.y:
				st = St.CLIMB
		St.CLIMB:
			var up := maxf(D.HELI_ALTITUDE, _clear_alt(pad, spans))
			position = position.move_toward(Vector3(pad.x, up, pad.z), D.HELI_CLIMB * dt)
			if position.y > pad.y + TURN_ABOVE:
				_face(exit_point)
			if absf(position.y - up) < 0.05:
				st = St.OUT
		St.OUT:
			if _cruise(exit_point, spans, dt):
				st = St.DONE
				if game.audio:
					game.audio.set_loop(self, "rotor", false)
	_lean(from, dt)


## Flies level toward `to` (only its x and z count) at cruise height, or higher where a ladder near
## the course asks for it: it climbs ahead of the ladder and only goes on once it is high enough.
## True once it is over `to`.
func _cruise(to: Vector3, spans: Array, dt: float) -> bool:
	var flat := Vector3(to.x - position.x, 0.0, to.z - position.z)
	var dist := flat.length()
	var dir := flat / dist if dist > 0.001 else Vector3.ZERO
	var need := D.HELI_ALTITUDE
	var look := minf(LOOK, dist)
	var s := 0.0
	while s <= look:
		need = maxf(need, _clear_alt(position + dir * s, spans))
		s += 1.0
	position.y = move_toward(position.y, need, D.HELI_CLIMB * dt)
	if dist < 0.05:
		position.x = to.x
		position.z = to.z
		return absf(position.y - need) < 0.05
	_face(to)
	var nxt := position + dir * minf(D.HELI_SPEED * dt, dist)
	if position.y >= _clear_alt(nxt, spans) - 0.01:
		position = nxt
	return false


## The raised ladders about, as world segments (see ladder_truck.gd clearance_span).
func _ladder_spans() -> Array:
	var out := []
	if game == null or not ("transports" in game):
		return out
	for u in game.transports:  # ladder trucks are crew transports (crew_transport.gd)
		if not is_instance_valid(u):
			continue
		var rig = u.get("ladder")
		if rig != null and is_instance_valid(rig):
			var span: PackedVector3Array = rig.clearance_span()
			if span.size() == 2:
				out.append(span)
	return out


## Lowest height (the skids) the helicopter may be at with its mast over `p` and still keep CLEAR
## from every ladder within reach sideways; -INF where none is.
func _clear_alt(p: Vector3, spans: Array) -> float:
	var alt := -INF
	for span in spans:
		var a: Vector3 = span[0]
		var b: Vector3 = span[1]
		var a2 := Vector2(a.x, a.z)
		var b2 := Vector2(b.x, b.z)
		var near := Geometry2D.get_closest_point_to_segment(Vector2(p.x, p.z), a2, b2)
		if near.distance_to(Vector2(p.x, p.z)) < HELI_R + LADDER_R + CLEAR:
			alt = maxf(alt, maxf(a.y, b.y) + CLEAR)
	return alt

func landed() -> bool:
	return st == St.WAIT


func done() -> bool:
	return st == St.DONE
