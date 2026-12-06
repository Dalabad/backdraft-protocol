extends Node3D
## EMS helicopter, purely ambient: flies in over the map edge, lands on the hospital's
## roof pad, waits there D.HELI_WAIT_MIN..MAX s, takes off and flies out again; then
## it is gone (main.gd frees it and sends the next one a few game minutes later).
## Built from boxes; spinning rotors, a red beacon and white strobes, and a landing
## light at night. The rotor sound is a loop on the audio manager.

const D = preload("res://scripts/core/game_data.gd")

enum St { IN, DESCEND, WAIT, CLIMB, OUT, DONE }

var game: Node
var st: int = St.IN
var pad := Vector3.ZERO
var exit_point := Vector3.ZERO
var wait_left := 0.0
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
	var white := _mat(Color(0.95, 0.95, 0.95))
	var red := _mat(Color(0.85, 0.1, 0.08))
	var dark := _mat(Color(0.12, 0.12, 0.14))
	# Front is -Z, like every unit model.
	_box(self, Vector3(0.9, 0.8, 1.8), Vector3(0, 0.75, 0), white)            # cabin
	_box(self, Vector3(0.92, 0.12, 1.82), Vector3(0, 0.62, 0), red)           # stripe
	_box(self, Vector3(0.8, 0.45, 0.5), Vector3(0, 0.85, -0.95), _mat(Color(0.25, 0.4, 0.55)))  # cockpit glass
	_box(self, Vector3(0.22, 0.22, 2.0), Vector3(0, 0.9, 1.8), white)         # tail boom
	_box(self, Vector3(0.06, 0.6, 0.35), Vector3(0, 1.15, 2.7), red)          # tail fin
	for sx in [-0.4, 0.4]:
		_box(self, Vector3(0.06, 0.06, 1.9), Vector3(sx, 0.05, 0), dark)      # skids
		_box(self, Vector3(0.05, 0.3, 0.05), Vector3(sx, 0.22, -0.5), dark)
		_box(self, Vector3(0.05, 0.3, 0.05), Vector3(sx, 0.22, 0.5), dark)
	_box(self, Vector3(0.12, 0.25, 0.12), Vector3(0, 1.27, 0), dark)          # mast
	rotor = Node3D.new()
	rotor.position = Vector3(0, 1.42, 0)
	add_child(rotor)
	for k in 2:
		var blade := _box(rotor, Vector3(4.2, 0.03, 0.18), Vector3.ZERO, dark)
		blade.rotation.y = k * PI * 0.5
		blade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	tail_rotor = Node3D.new()
	tail_rotor.position = Vector3(0.1, 1.15, 2.75)
	add_child(tail_rotor)
	_box(tail_rotor, Vector3(0.02, 0.7, 0.08), Vector3.ZERO, dark)
	beacon = _box(self, Vector3(0.1, 0.08, 0.1), Vector3(0, 1.22, 0.6), red)
	for sx in [-0.47, 0.47]:
		strobes.append(_box(self, Vector3(0.05, 0.05, 0.05), Vector3(sx, 0.75, -0.2), _mat(Color(1, 1, 1))))
	landing = SpotLight3D.new()
	landing.position = Vector3(0, 0.3, -0.8)
	landing.rotation_degrees = Vector3(-80, 0, 0)
	landing.spot_range = 18.0
	landing.spot_angle = 22.0
	landing.light_color = Color(1.0, 0.96, 0.85)
	add_child(landing)


func _face(p: Vector3) -> void:
	var d := p - position
	d.y = 0.0
	if d.length() > 0.05:
		look_at(position + d, Vector3.UP)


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
	var above := Vector3(pad.x, D.HELI_ALTITUDE, pad.z)
	match st:
		St.IN:
			_face(above)
			position = position.move_toward(above, D.HELI_SPEED * dt)
			if position.distance_to(above) < 0.05:
				st = St.DESCEND
		St.DESCEND:
			position = position.move_toward(pad, D.HELI_CLIMB * dt)
			if position.distance_to(pad) < 0.02:
				st = St.WAIT
		St.WAIT:
			wait_left -= dt
			if wait_left <= 0.0:
				st = St.CLIMB
		St.CLIMB:
			position = position.move_toward(above, D.HELI_CLIMB * dt)
			if position.distance_to(above) < 0.05:
				st = St.OUT
		St.OUT:
			_face(exit_point)
			position = position.move_toward(exit_point, D.HELI_SPEED * dt)
			if position.distance_to(exit_point) < 0.05:
				st = St.DONE
				if game.audio:
					game.audio.set_loop(self, "rotor", false)


func landed() -> bool:
	return st == St.WAIT


func done() -> bool:
	return st == St.DONE
