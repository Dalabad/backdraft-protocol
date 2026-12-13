extends Node3D
## Decoration tree things on the fire station, all made in code:
## - Flower boxes (node "flowers"): a box of pink, yellow and purple flowers under every
##   office window facing the apron (the first office and, once built, the annex).
## - Station dog (node "dog"): a black and white border collie sitting on the apron just past
##   the first bay, never in a truck's way. When a truck leaves it walks a lap (standing, legs
##   stepping, body level); when one
##   comes back it wags its tail.
## The flag (node "flag") is the waving one on the hose tower (ambient_fx.gd).
## Built at the start of a shift: nodes bought during a shift show from the next one.
## Every station style has its own spots for these (STYLE_SPOTS), not one place shared by all.

## Per station style (today, old_brick, village, modern):
##   boxes: flower boxes, offsets from each office's centre (x out of the front face)
##   tubs: big flower tubs on the apron, offsets from the first office's centre (z is
##         along the bays, towards the later ones; always on a wall line, between lanes)
##   dog: offset from the end bay's centre on the apron (z away from the other bays)
##   step: the dog sits on a stone front step
##   baskets: hanging flower baskets, offsets from each office's centre (optional)
##   kennel: the dog sits in front of its kennel (optional)
##   planters: long low planters on the apron, like tubs, running out to the street (optional)
##   mat: the dog sits on a mat (optional)
const STYLE_SPOTS := {
	"today": {
		"boxes": [Vector3(3.94, 3.62, -1.4), Vector3(3.94, 3.62, -0.5), Vector3(3.94, 3.62, 0.5), Vector3(3.94, 3.62, 1.4)],
		"tubs": [],
		"dog": Vector3(4.55, 0, 0.9),
		"step": false,
	},
	# Old brick: boxes under the arched windows (lower sills), tubs either side of the
	# doors past where the barn wings swing, the dog on a stone step past them too.
	"old_brick": {
		"boxes": [Vector3(3.94, 3.41, -1.4), Vector3(3.94, 3.41, -0.5), Vector3(3.94, 3.41, 0.5), Vector3(3.94, 3.41, 1.4)],
		"tubs": [Vector3(4.8, 0, 0.0), Vector3(4.8, 0, 2.0)],
		"dog": Vector3(5.0, 0.08, 0.95),
		"step": true,
	},
	# Village: boxes under the two front windows, baskets hanging by the doors (over the
	# barn wings' tops), the dog at its red kennel on the apron corner.
	"village": {
		"boxes": [Vector3(3.94, 3.18, -1.45), Vector3(3.94, 3.18, 1.45)],
		"baskets": [Vector3(3.99, 2.7, -1.93), Vector3(3.99, 2.7, 0.0), Vector3(3.99, 2.7, 1.93)],
		"tubs": [],
		"dog": Vector3(5.4, 0, 0.88),
		"step": false,
		"kennel": true,
	},
	# Modern glass: no boxes under the glass band; long low planters on the wall lines
	# between the lanes (the flag pole stands past the middle one), the dog on a mat.
	"modern": {
		"boxes": [],
		"tubs": [],
		"planters": [Vector3(4.6, 0, 0.0), Vector3(4.6, 0, 2.0), Vector3(4.6, 0, -2.0)],
		"dog": Vector3(5.45, 0, 0.88),
		"step": false,
		"mat": true,
	},
}
const PETALS := [Color(1.0, 0.35, 0.62), Color(1.0, 0.81, 0.23), Color(0.69, 0.48, 1.0)]
const LAP_TIME := 2.2
const WAG_TIME := 2.5
const LEG_SWING := 0.6  # radians each leg swings forward and back while walking
const STRIDE := 0.16    # distance walked per radian of leg phase
const LAP_RADIUS := 0.45

var game: Node
var station: Node3D
var style := "today"  # the station's style (fire_station.gd)
var flowers: Array[Node3D] = []  # one box per window
var _office_boxes := 0  # offices that have boxes (the annex comes later)
var dog: Node3D = null
var tail: Node3D = null
var _dog_sit: Node3D = null    # the sitting pose
var _dog_stand: Node3D = null  # the standing pose, shown while walking
var _legs: Array[Node3D] = []  # hip pivots of the standing pose
var dog_home := Vector3.ZERO
var _lap_left := 0.0
var _walk_phase := 0.0
var _wag_left := 0.0
var _doors: Array[float] = []
var _t := 0.0


func setup(g: Node, st: Node3D) -> void:
	game = g
	station = st
	style = str(st.style)
	if game.deco_on("flowers"):
		_add_office_boxes()
		_add_tubs()
	if game.deco_on("dog") and station.bays.size() > 0:
		_build_dog()
	for k in station.bays.size():
		_doors.append(0.0)


## Flower boxes under the office windows; again for the annex once it stands.
func _add_office_boxes() -> void:
	var offices: Array[Vector3] = []
	if station.bays.size() >= 2:
		offices.append((station.bay_center(0) + station.bay_center(1)) * 0.5)
	if station.annex != null:
		offices.append(station.annex.position)
	for k in range(_office_boxes, offices.size()):
		for off in _spots().boxes:
			flowers.append(_flower_box(offices[k] + off))
		for off in _spots().get("baskets", []):
			flowers.append(_basket(offices[k] + off))
	_office_boxes = offices.size()


## Big round flower tubs on the apron (styles that have them).
func _add_tubs() -> void:
	if station.bays.size() < 2:
		return
	var mid: Vector3 = (station.bay_center(0) + station.bay_center(1)) * 0.5
	var side := signf(station.bay_center(0).z - station.bay_center(1).z)  # towards the southern one of the pair
	for off in _spots().get("planters", []):
		flowers.append(_planter(mid + Vector3(off.x, off.y, off.z * side)))
	for off in _spots().tubs:
		var tub := Node3D.new()
		tub.position = mid + Vector3(off.x, off.y, off.z * side)
		add_child(tub)
		var pot := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.13
		cm.bottom_radius = 0.1
		cm.height = 0.24
		cm.radial_segments = 10
		pot.mesh = cm
		pot.material_override = game.make_mat(Color(0.72, 0.38, 0.2))
		pot.position.y = 0.12
		tub.add_child(pot)
		for k in 5:
			var f := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 0.06
			sm.height = 0.11
			sm.radial_segments = 8
			sm.rings = 4
			f.mesh = sm
			f.material_override = game.make_mat(PETALS[k % PETALS.size()])
			var a := k * TAU / 5.0
			f.position = Vector3(cos(a) * 0.06, 0.27 + (k % 2) * 0.03, sin(a) * 0.06)
			tub.add_child(f)
		flowers.append(tub)


func _flower_box(at: Vector3) -> Node3D:
	var box := Node3D.new()
	box.position = at
	add_child(box)
	var wood := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.16, 0.12, 0.6)
	wood.mesh = bm
	wood.material_override = game.make_mat(Color(0.63, 0.32, 0.18))
	box.add_child(wood)
	for k in 6:
		var f := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.055
		sm.height = 0.1
		sm.radial_segments = 8
		sm.rings = 4
		f.mesh = sm
		f.material_override = game.make_mat(PETALS[k % PETALS.size()])
		f.position = Vector3(0.0, 0.09 + (k % 2) * 0.02, -0.24 + k * 0.096)
		box.add_child(f)
	return box


## A long low concrete planter running out to the street (+X): a low hedge, flowers on top.
func _planter(at: Vector3) -> Node3D:
	var pl := Node3D.new()
	pl.position = at
	add_child(pl)
	var trough := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.8, 0.18, 0.18)
	trough.mesh = bm
	trough.material_override = game.make_mat(Color(0.5, 0.52, 0.55))
	trough.position.y = 0.09
	pl.add_child(trough)
	var hedge := MeshInstance3D.new()
	var hm := BoxMesh.new()
	hm.size = Vector3(0.72, 0.1, 0.12)
	hedge.mesh = hm
	hedge.material_override = game.make_mat(Color(0.25, 0.5, 0.2))
	hedge.position.y = 0.22
	pl.add_child(hedge)
	for k in 6:
		var f := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.04
		sm.height = 0.07
		sm.radial_segments = 8
		sm.rings = 4
		f.mesh = sm
		f.material_override = game.make_mat(PETALS[k % PETALS.size()])
		f.position = Vector3(-0.3 + k * 0.12, 0.28, 0.03 * (1 - 2 * (k % 2)))
		pl.add_child(f)
	return pl


## A hanging basket: a bracket from the wall, a short chain, a round basket of flowers.
func _basket(at: Vector3) -> Node3D:
	var hb := Node3D.new()
	hb.position = at
	add_child(hb)
	var dark: Material = game.make_mat(Color(0.12, 0.12, 0.13))
	var arm := MeshInstance3D.new()
	var am := BoxMesh.new()
	am.size = Vector3(0.14, 0.02, 0.02)
	arm.mesh = am
	arm.material_override = dark
	arm.position = Vector3(-0.07, 0.2, 0)
	hb.add_child(arm)
	var chain := MeshInstance3D.new()
	var cm := BoxMesh.new()
	cm.size = Vector3(0.01, 0.12, 0.01)
	chain.mesh = cm
	chain.material_override = dark
	chain.position = Vector3(0, 0.14, 0)
	hb.add_child(chain)
	var moss := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.09
	sm.height = 0.12
	sm.radial_segments = 10
	sm.rings = 5
	moss.mesh = sm
	moss.material_override = game.make_mat(Color(0.33, 0.24, 0.14))
	hb.add_child(moss)
	for k in 5:
		var f := MeshInstance3D.new()
		var fm := SphereMesh.new()
		fm.radius = 0.045
		fm.height = 0.08
		fm.radial_segments = 8
		fm.rings = 4
		f.mesh = fm
		f.material_override = game.make_mat(PETALS[k % PETALS.size()])
		var a := k * TAU / 5.0
		f.position = Vector3(cos(a) * 0.06, 0.04 - (k % 2) * 0.05, sin(a) * 0.06)
		hb.add_child(f)
	return hb


## A little red kennel with its door facing the street (+X), behind the dog.
func _build_kennel(at: Vector3) -> void:
	var kn := Node3D.new()
	kn.position = at
	add_child(kn)
	var red: Material = game.make_mat(Color(0.82, 0.13, 0.09))
	var body := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.42, 0.26, 0.32)
	body.mesh = bm
	body.material_override = red
	body.position.y = 0.13
	kn.add_child(body)
	var roof := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(0.4, 0.18, 0.48)  # triangle across Z once turned, ridge along X
	roof.mesh = pm
	roof.material_override = game.make_mat(Color(0.25, 0.2, 0.18))
	roof.rotation.y = PI * 0.5
	roof.position.y = 0.35
	kn.add_child(roof)
	var door := MeshInstance3D.new()
	var dm := BoxMesh.new()
	dm.size = Vector3(0.01, 0.17, 0.14)
	door.mesh = dm
	door.material_override = game.make_mat(Color(0.06, 0.05, 0.05))
	door.position = Vector3(0.211, 0.1, 0)
	kn.add_child(door)
	var plate := MeshInstance3D.new()
	var npm := BoxMesh.new()
	npm.size = Vector3(0.01, 0.04, 0.12)
	plate.mesh = npm
	plate.material_override = game.make_mat(Color(0.97, 0.95, 0.88))
	plate.position = Vector3(0.211, 0.225, 0)
	kn.add_child(plate)


func _spots() -> Dictionary:
	return STYLE_SPOTS.get(style, STYLE_SPOTS.today)


## A sitting border collie: black head and body,
## a thin white blaze from the forehead down the side of the nose, black muzzle with a
## white chin, a full white ruff round the neck, white chest and front legs, black ears
## half up with the tips folding over, brown eyes, pink tongue out, a green tag on its
## collar (hidden in the ruff), a black tail with a white tip that wags.
func _build_dog() -> void:
	# The station grows along Z towards its later bays: the dog sits at the other end,
	# on the apron just past the corner of the end bay (never where a bay will be built).
	var b0: Vector3 = station.bay_center(0)
	var n: int = station.bays.size()
	var side := 1.0
	if n > 1:
		side = signf(station.bay_center(n - 1).z - b0.z)
	var end_z := b0.z
	for k in mini(2, n):
		end_z = minf(end_z * side, station.bay_center(k).z * side) * side
	var off: Vector3 = _spots().dog
	dog_home = Vector3(b0.x + off.x, off.y, end_z - side * off.z)
	if _spots().step:
		var slab := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.6, off.y, 0.5)
		slab.mesh = bm
		slab.material_override = game.make_mat(Color(0.78, 0.74, 0.66))
		slab.position = dog_home - Vector3(0, off.y * 0.5, 0)
		add_child(slab)
	if _spots().get("mat", false):
		var mat := MeshInstance3D.new()
		var mm := BoxMesh.new()
		mm.size = Vector3(0.5, 0.015, 0.36)
		mat.mesh = mm
		mat.material_override = game.make_mat(Color(0.2, 0.3, 0.55))
		mat.position = dog_home + Vector3(-0.03, 0.008, 0)
		add_child(mat)
	if _spots().get("kennel", false):
		_build_kennel(dog_home + Vector3(-0.45, 0, 0))
	dog = Node3D.new()
	dog.position = dog_home
	dog.rotation.y = -PI * 0.5  # faces the street (+X)
	dog.scale = Vector3.ONE * 1.2
	add_child(dog)
	var white: Material = game.make_mat(Color(0.97, 0.97, 0.95))
	var coat: Material = game.make_mat(Color(0.07, 0.07, 0.09))
	var tan: Material = game.make_mat(Color(0.55, 0.27, 0.1))
	var pink: Material = game.make_mat(Color(0.93, 0.52, 0.62))
	_dog_sit = Node3D.new()
	dog.add_child(_dog_sit)
	var sit := _dog_sit
	_ball(sit, Vector3(0, 0.16, 0.06), Vector3(0.13, 0.16, 0.16), coat)       # body, sitting up
	_ball(sit, Vector3(0, 0.29, -0.03), Vector3(0.115, 0.06, 0.11), white)    # white ruff round the neck
	_ball(sit, Vector3(0, 0.19, -0.07), Vector3(0.09, 0.12, 0.07), white)     # white chest
	_ball(sit, Vector3(0, 0.39, -0.06), Vector3(0.105, 0.095, 0.105), coat)   # head
	_ball(sit, Vector3(0.012, 0.42, -0.155), Vector3(0.011, 0.065, 0.02), white)  # thin blaze
	_ball(sit, Vector3(0, 0.36, -0.16), Vector3(0.048, 0.04, 0.06), coat)     # black muzzle
	_ball(sit, Vector3(0, 0.335, -0.155), Vector3(0.04, 0.02, 0.05), white)   # white chin
	_ball(sit, Vector3(0, 0.37, -0.215), Vector3(0.022, 0.019, 0.02), coat)   # nose
	_ball(sit, Vector3(0, 0.315, -0.19), Vector3(0.018, 0.01, 0.03), pink)    # tongue out
	_ball(sit, Vector3(0.04, 0.27, -0.12), Vector3(0.012, 0.016, 0.006), game.make_mat(Color(0.3, 0.55, 0.35)))  # green tag
	for x in [-0.07, 0.07]:
		_ball(sit, Vector3(x, 0.47, -0.04), Vector3(0.032, 0.05, 0.02), coat)   # ears, half up
		_ball(sit, Vector3(x * 1.15, 0.5, -0.075), Vector3(0.025, 0.018, 0.02), coat)  # tips folding over
		_ball(sit, Vector3(x * 0.6, 0.415, -0.145), Vector3(0.016, 0.016, 0.016), tan)  # brown eyes
		_ball(sit, Vector3(x * 0.8, 0.09, -0.08), Vector3(0.035, 0.09, 0.035), white)  # white front legs
		_ball(sit, Vector3(x * 0.8, 0.02, -0.11), Vector3(0.04, 0.025, 0.05), white)   # paws
	_build_dog_standing(coat, white, tan, pink)
	tail = Node3D.new()
	dog.add_child(tail)
	_ball(tail, Vector3(0, 0.0, 0.08), Vector3(0.03, 0.03, 0.1), coat)     # bushy tail
	_ball(tail, Vector3(0, 0.0, 0.17), Vector3(0.028, 0.028, 0.03), white)  # white tip
	_pose_dog(0.0)


## The standing pose, shown while the dog walks: level body on four legs (a hip pivot each,
## so they can swing), head up in front, tail carried out behind.
func _build_dog_standing(coat: Material, white: Material, tan: Material, pink: Material) -> void:
	_dog_stand = Node3D.new()
	dog.add_child(_dog_stand)
	var st := _dog_stand
	_ball(st, Vector3(0, 0.27, 0.06), Vector3(0.095, 0.1, 0.23), coat)        # body, level
	_ball(st, Vector3(0, 0.3, -0.13), Vector3(0.1, 0.09, 0.09), white)        # white chest and ruff
	_ball(st, Vector3(0, 0.4, -0.2), Vector3(0.1, 0.095, 0.1), coat)          # head, carried up
	_ball(st, Vector3(0.012, 0.43, -0.29), Vector3(0.011, 0.065, 0.02), white)  # thin blaze
	_ball(st, Vector3(0, 0.37, -0.3), Vector3(0.048, 0.04, 0.06), coat)       # black muzzle
	_ball(st, Vector3(0, 0.345, -0.295), Vector3(0.04, 0.02, 0.05), white)    # white chin
	_ball(st, Vector3(0, 0.38, -0.355), Vector3(0.022, 0.019, 0.02), coat)    # nose
	_ball(st, Vector3(0, 0.325, -0.33), Vector3(0.018, 0.01, 0.03), pink)     # tongue out
	for x in [-0.07, 0.07]:
		_ball(st, Vector3(x, 0.48, -0.18), Vector3(0.032, 0.05, 0.02), coat)  # ears
		_ball(st, Vector3(x * 0.6, 0.425, -0.285), Vector3(0.016, 0.016, 0.016), tan)  # brown eyes
	# Legs: front pair white, hind pair black. Each hangs from a hip pivot; diagonal legs
	# swing together (see _pose_dog).
	_legs.clear()
	for front in [true, false]:
		for x in [-0.065, 0.065]:
			var hip := Node3D.new()
			hip.position = Vector3(x, 0.24, -0.09 if front else 0.2)
			st.add_child(hip)
			_ball(hip, Vector3(0, -0.11, 0), Vector3(0.032, 0.12, 0.034), white if front else coat)
			_ball(hip, Vector3(0, -0.225, -0.015), Vector3(0.038, 0.022, 0.05), white if front else coat)  # paw
			hip.set_meta("phase", 0.0 if (front == (x < 0.0)) else PI)
			_legs.append(hip)


## Pose the dog: sitting (walk_phase < 0) or standing with legs at the given stride phase.
func _pose_dog(walk_phase: float, walking := false) -> void:
	_dog_sit.visible = not walking
	_dog_stand.visible = walking
	tail.position = Vector3(0, 0.3, 0.27) if walking else Vector3(0, 0.06, 0.18)
	tail.scale = Vector3.ONE
	for hip in _legs:
		hip.rotation.x = sin(walk_phase + float(hip.get_meta("phase"))) * LEG_SWING if walking else 0.0


func _ball(parent: Node3D, at: Vector3, radii: Vector3, mat: Material) -> void:
	var m := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 10
	sm.rings = 6
	m.mesh = sm
	m.material_override = mat
	m.position = at
	m.scale = radii
	parent.add_child(m)


## A door started to open: its truck is leaving (lap) or coming back (wag).
func _door_moved(k: int) -> void:
	var v: Node3D = game.station_mgr.bay_vehicle(k)
	if v != null and v.at_home:
		_lap_left = LAP_TIME
	else:
		_wag_left = WAG_TIME


func _process(dt: float) -> void:
	_t += dt
	if game.deco_on("flowers") and station.annex != null and _office_boxes < 2:
		_add_office_boxes()
	if dog == null:
		return
	for k in station.bays.size():
		var o: float = station.door_amount(k)
		if _doors[k] == 0.0 and o > 0.0:
			_door_moved(k)
		_doors[k] = o
	# A lap: a small circle on the apron next to its spot, walked at an even pace with the
	# body level and the legs stepping; the dog sits again when it is back.
	if _lap_left > 0.0:
		_lap_left = maxf(0.0, _lap_left - dt)
		var a := (1.0 - _lap_left / LAP_TIME) * TAU
		var side := signf(dog_home.z - station.bay_center(0).z)
		dog.position = dog_home + Vector3(sin(a) * LAP_RADIUS, 0, (1.0 - cos(a)) * LAP_RADIUS * side)
		dog.rotation.y = -PI * 0.5 - a * side  # nose along the path
		_walk_phase += TAU * LAP_RADIUS / LAP_TIME / STRIDE * dt
		_pose_dog(_walk_phase, true)
		if _lap_left == 0.0:
			dog.position = dog_home
			dog.rotation.y = -PI * 0.5
			_pose_dog(0.0)
			_wag_left = WAG_TIME * 0.5
	var wag := 0.15
	if _wag_left > 0.0:
		_wag_left = maxf(0.0, _wag_left - dt)
		wag = 0.7
	tail.rotation.y = sin(_t * (14.0 if wag > 0.5 else 3.0)) * wag
