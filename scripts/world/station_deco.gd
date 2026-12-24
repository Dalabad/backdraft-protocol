extends Node3D
## Decoration tree things on the fire station:
## - Flower boxes (node "flowers"): a box of pink, yellow and purple flowers under every
##   office window facing the apron (the first office and, once built, the annex).
## - Station dog (node "dog"): a black and white, slightly chubby border collie at 1.5 times
##   real scale (0.53 u at the withers), so it reads at the game camera's distance, sitting on the apron just past the first bay, never in a truck's way. It is built
##   from the deco kit's rigid parts (tools/blender/make_deco_kit.py -> scripts/world/deco_kit.gd)
##   and posed here: when a truck leaves it stands up, walks a lap (four-beat walk, body level,
##   paws planted on the ground) and sits down again once it has stopped; when one comes back
##   it wags its tail. While sitting it now and then looks around.
## - Station BBQ (node "bbq"): a kettle grill, a picnic table under a parasol and the crews of
##   the vehicles standing in their bays grilling (one per vehicle at home, up to BBQ_COOKS).
##   On the flat office roof of today's and the modern station (a wooden deck); for the pitched
##   roofs of the old brick and the village station, on a deck in the station park.
##   The grill smokes while somebody is at it. Props from the deco kit.
## - Hydrant fountain (node "hydrant"): an old hydrant on the apron's far corner, across from
##   the dog (on the edge strip outside the trucks' lanes), sprays an arc of water out towards
##   the street; two kids splash in it by day. Now and then, instead of a stroll, the dog trots
##   over, plays at the end of the spray (clear of the kids' loop) and runs back, only while the way is clear (every door shut, no
##   vehicle on the yard). A door opening while it runs over sends it straight back; while it
##   plays it waits in the water until the way is clear again.
## Flower boxes, tubs and the kennel are made in code.
## The flag (node "flag") is the waving one on the hose tower (ambient_fx.gd).
## Built at the start of a shift: nodes bought during a shift show from the next one.
## Every station style has its own spots for these (STYLE_SPOTS), not one place shared by all.

## Per station style (today, old_brick, village, modern):
##   boxes: flower boxes, offsets from each office's centre (x out of the front face)
##   tubs: big flower tubs on the apron, offsets from the first office's centre (z is
##         along the bays, towards the later ones; always on a wall line, between lanes)
##   dog: offset from the end bay's centre on the apron (z away from the other bays; y the
##        height of the step or mat it sits on)
##   step: the dog sits on a stone front step
##   baskets: hanging flower baskets, offsets from each office's centre (optional)
##   kennel: the dog sits in front of its kennel (optional)
##   planters: long low planters on the apron, like tubs, running out to the street (optional)
##   mat: the dog sits on a mat (optional)
##   bbq: the BBQ's floor, offset from the first office's centre (z away from the hose tower),
##        and its kind: "deck" (a roof terrace) or "park" (a deck on the park grass by the
##        station, see bbq_cell; no offset)
const STYLE_SPOTS := {
	"today": {
		"boxes": [Vector3(3.94, 3.62, -1.4), Vector3(3.94, 3.62, -0.5), Vector3(3.94, 3.62, 0.5), Vector3(3.94, 3.62, 1.4)],
		"tubs": [],
		"dog": Vector3(4.7, 0, 0.93),
		"step": false,
		"bbq": {"at": Vector3(2.93, 4.94, 1.02), "kind": "deck"},
	},
	# Old brick: boxes under the arched windows (lower sills), tubs either side of the
	# doors past where the barn wings swing, the dog on a stone step past them too.
	"old_brick": {
		"boxes": [Vector3(3.94, 3.41, -1.4), Vector3(3.94, 3.41, -0.5), Vector3(3.94, 3.41, 0.5), Vector3(3.94, 3.41, 1.4)],
		"tubs": [Vector3(4.8, 0, 0.0), Vector3(4.8, 0, 2.0)],
		"dog": Vector3(5.5, 0.08, 1.0),
		"step": true,
		"bbq": {"kind": "park"},
	},
	# Village: boxes under the two front windows, baskets hanging by the doors (over the
	# barn wings' tops), the dog at its red kennel on the apron corner.
	"village": {
		"boxes": [Vector3(3.94, 3.18, -1.45), Vector3(3.94, 3.18, 1.45)],
		"baskets": [Vector3(3.99, 2.7, -1.93), Vector3(3.99, 2.7, 0.0), Vector3(3.99, 2.7, 1.93)],
		"tubs": [],
		"dog": Vector3(5.82, 0, 1.0),
		"step": false,
		"kennel": true,
		"bbq": {"kind": "park"},
	},
	# Modern glass: no boxes under the glass band; long low planters on the wall lines
	# between the lanes (the flag pole stands past the middle one), the dog on a mat.
	"modern": {
		"boxes": [],
		"tubs": [],
		"planters": [Vector3(4.6, 0, 0.0), Vector3(4.6, 0, 2.0), Vector3(4.6, 0, -2.0)],
		"dog": Vector3(5.6, 0.015, 0.93),
		"step": false,
		"mat": true,
		"bbq": {"at": Vector3(2.93, 4.94, 1.02), "kind": "deck"},
	},
}
const PETALS := [Color(1.0, 0.35, 0.62), Color(1.0, 0.81, 0.23), Color(0.69, 0.48, 1.0)]
const DecoKit = preload("res://scripts/world/deco_kit.gd")
const UnitKit = preload("res://scripts/world/unit_kit.gd")
const AmbientFx = preload("res://scripts/fx/ambient_fx.gd")
const D = preload("res://scripts/core/game_data.gd")
const NoiseTex = preload("res://scripts/fx/noise_tex.gd")
const WaterPatchShader = preload("res://shaders/water_patch.gdshader")

## BBQ layouts per kind, from the floor's spot (x towards the street): where the props and the
## cooks stand ([position, yaw]; a yaw of 0 faces -Z, -PI/2 faces the street).
const BBQ_LAYOUT := {
	# The cooks stand clear of the parasol, so the camera sees them from above.
	"deck": {"floor": "bbq_deck", "grill": [Vector3(0.4, 0, 0.3), 0.0], "table": [Vector3(-0.35, 0, -0.45), 0.0],
		"cooks": [[Vector3(0.0, 0, 0.35), -PI * 0.5], [Vector3(0.38, 0, -0.45), PI * 0.5]]},
	"park": {"floor": "bbq_deck", "grill": [Vector3(0.4, 0, 0.3), 0.0], "table": [Vector3(-0.35, 0, -0.45), 0.0],
		"cooks": [[Vector3(0.0, 0, 0.35), -PI * 0.5], [Vector3(0.38, 0, -0.45), PI * 0.5]]},
}
const BBQ_COOKS := 2
## Hydrant fountain: offset from the far end bay's centre (x towards the street; z out past
## its lane, about as far as the dog sits from the near one); the spray's reach along +X.
const HYDRANT_AT := Vector3(4.5, 0, 0.9)
const SPRAY_REACH := 1.5
const KID_LOOP_CENTRE := Vector3(1.1, 0, 0)  # the kids' running loop round the spray
const KID_LOOP := Vector2(0.7, 0.3)             # its half-length (out to the street) and half-width
const KID_LAP_SPEED := 1.7                       # radians a second round the loop
const KID_HOME_NIGHT := 0.01                     # daylight.gd `night` from which the kids are gone: the night lights come on
## Seasonal lights: a garland of bulbs over the bay doors, one swag per bay.
const LIGHTS_X := 3.9                 # from the bay centre to just in front of the wall over the doors
const LIGHTS_Y := D.BAY_DOOR_TOP + 0.33
const LIGHTS_SAG := 0.16
const LIGHTS_PER_BAY := 9
const BULB_R := 0.055
## Fireworks after a 4-star shift: rockets go up from behind the station one after another
## and burst high over it.
const FIREWORKS_TIME := 5.0   # s the show lasts (the shift card waits for it)
const ROCKETS := 9
const ROCKET_CLIMB := 0.9     # s from the launch to the burst
const BURST_Y := Vector2(5.5, 7.5)
const BURST_SPREAD := 3.5     # bursts this far around the middle of the station, along and across
const BURST_COLORS := [Color(1.0, 0.2, 0.15), Color(1.0, 0.75, 0.05), Color(0.2, 0.85, 0.3),
	Color(0.2, 0.5, 1.0), Color(0.8, 0.3, 1.0), Color(1.0, 0.4, 0.7)]
const BBQ_BEHIND := 5  # tiles from the bays to the park behind the station
const STATUE_YAW := PI * 0.25  # the nozzle (+X) towards the apron, across the default camera's view
const KID_SCALE := 0.62          # a kid next to a grown-up (1.8 m)
const KIDS := [["civ_b", Color(1.0, 0.55, 0.1), 0.0], ["civ_c", Color(0.25, 0.7, 0.95), PI]]  # model, shirt, start angle on the loop
const PLAY_AT := Vector3(2.5, 0, 0)  # where the dog plays, from the hydrant: nose to the spray, past the kids' loop
const TRIP_SPEED := DOG_SPEED * 3.0  # the dog runs to the water
const TRIP_SHARE := 0.5              # share of quiet strolls that go to the water instead
const PLAY_TIME := 6.0
const BBQ_CHECK := 0.5  # seconds between looks at which vehicles are home
const WAG_TIME := 2.5

# Station dog rig. The pivots match tools/blender/make_deco_kit.py (drawn in metres, DOG_U
# units per metre: 1.5 times real scale); the dog faces -Z, x is across (its left legs at -x).
const DOG_U := 0.9
const DOG_SHOULDER := Vector3(0.075, 0.40, -0.20) * DOG_U
const DOG_HIP := Vector3(0.085, 0.40, 0.21) * DOG_U
const DOG_NECK := Vector3(0.0, 0.53, -0.27) * DOG_U
const DOG_TAIL := Vector3(0.0, 0.49, 0.29) * DOG_U
const DOG_FRONT_LEN := Vector2(0.205, 0.205) * DOG_U  # upper, lower (to the paw's sole)
const DOG_HIND_LEN := Vector2(0.21, 0.215) * DOG_U
# Four-beat walk (one paw lifts at a time: near hind, near front, far hind, far front). Each paw
# stays planted for DOG_STANCE of a cycle while the body passes over it, so the walk cycle is
# driven by the distance walked: one cycle per DOG_CYCLE units and the paws never slide.
const DOG_LEG_PHASE := {"LH": 0.0, "LF": 0.25, "RH": 0.5, "RF": 0.75}
const DOG_STEP := 0.28 * DOG_U       # paw travel along the ground per step (0.25 u)
const DOG_STANCE := 0.7              # part of a cycle each paw is on the ground
const DOG_LIFT := 0.075 * DOG_U      # how high a paw lifts as it swings forward
const DOG_CYCLE := DOG_STEP / DOG_STANCE  # distance walked per cycle (0.36 u)
const DOG_SPEED := DOG_CYCLE         # one cycle a second: 0.36 u/s
const DOG_SIT_TIME := 0.4            # sitting down once stopped
const DOG_STAND_TIME := 0.3          # standing up before it sets off
const DOG_STRIDE_EASE := 0.15        # legs settle from a step into the standing pose (s)
# Sitting: the body pitches nose-up about the hips, front legs stay upright, hind legs fold
# under it (thigh forward along the ground, hock back), the head comes level again.
const DOG_SIT_PITCH := deg_to_rad(45.0)
const DOG_SIT_HIND := Vector2(deg_to_rad(33.0), deg_to_rad(-164.0))
const DOG_SIT_HEAD := deg_to_rad(-38.0)
const DOG_SIT_TAIL := deg_to_rad(-72.0)  # lies out behind it along the ground
const DOG_WALK_TAIL := deg_to_rad(8.0)  # tail carried a little higher while walking
const DOG_HEAD_BOB := 0.035             # radians, twice a cycle while walking
# A lap: a stroll on the station's own apron, out from its spot towards the front street and back,
# walked at DOG_SPEED. The spot sits by a kerb, so the path turns on the side away from the street
# and never leaves the lot. LAP_OUT_* bound how far out it goes (it stops short of the street).
const LAP_OUT_MAX := 2.0
const LAP_OUT_MIN := 0.6
const LAP_TURN := 0.12           # radius of the turn at each end
const LAP_KERB_GAP := 0.65       # distance kept from the front street (the nose is 0.54 u ahead)
const STEP_DOWN := 0.45          # a raised spot: distance over which it steps down onto the apron
# A quiet station: no door moving for a while, then a stroll every QUIET_WAIT seconds.
const QUIET_WAIT := Vector2(20.0, 30.0)
# A truck leaving: the dog stays put until it is clear of the apron (at least LEAVE_WAIT seconds,
# and every bay door shut again), so it never walks into the truck's path.
const LEAVE_WAIT := 4.0

var game: Node
var station: Node3D
var style := "today"  # the station's style (fire_station.gd)
var flowers: Array[Node3D] = []  # one box per window
var _office_boxes := 0  # offices that have boxes (the annex comes later)
var dog: Node3D = null
var tail: Node3D = null         # tail pivot (x: carriage, y: wag)
var _dog_root: Node3D = null    # body pivot on the hip line: pitches and drops to sit
var _dog_head: Node3D = null    # neck pivot
var _legs: Array[Node3D] = []   # upper leg pivots (shoulders, hips) in DOG_LEG_PHASE order
var _knees: Array[Node3D] = []  # lower leg pivots, same order
var dog_home := Vector3.ZERO
var _lap_left := 0.0            # seconds of walking left on the current lap
var _lap_time := 0.0            # seconds a whole lap takes (set by its length)
var _lap_out := LAP_OUT_MIN     # how far out the stroll goes along the apron
var _lap_in := -1.0             # which way (local Z) the far side of the path lies: away from the kerb
var _quiet_left := 25.0         # seconds until the next stroll while nothing happens
var _leave_wait := -1.0         # >= 0: a lap is due once a leaving truck is clear (seconds left)
var _walk_phase := 0.0          # walk cycles done (from the distance walked)
var _stride := 0.0              # 0 standing still .. 1 legs stepping
var _sit := 1.0                 # 0 standing .. 1 sitting
var _sit_drop := 0.0            # how far the body drops to sit (front paws stay on the ground)
var _look := 0.0                # head turn while sitting (radians), eased towards _look_to
var _look_to := 0.0
var _look_wait := 3.0
var _dog_rng := RandomNumberGenerator.new()  # own stream: the dog never draws from the game's rng
var _wag_left := 0.0
var _doors: Array[float] = []
var _t := 0.0
var bbq: Node3D = null
var bbq_cooks: Array[Node3D] = []  # one per spot of the layout, shown while its crew is home
var _bbq_smoke: GPUParticles3D = null
var _bbq_check := 0.0
var fountain: Node3D = null
var kids: Array[Node3D] = []
var statue: Node3D = null
var lights: MultiMeshInstance3D = null
var _light_base := PackedColorArray()  # each bulb's colour
static var _spark: Texture2D = null
var _rockets: Array = []  # fireworks waiting or climbing: {wait, from, to, color, node}
var _lights_bays := 0                  # built bays the garland was strung for (it grows with the station)
var _trip := 0                 # the dog's trip to the water: 0 none, 1 going, 2 playing, 3 coming back
var _trip_path := PackedVector3Array()  # home, out onto the yard, along it, to the end of the spray
var _trip_s := 0.0             # distance along the path on the current leg
var _play_left := 0.0
const BARK_GAP := Vector2(25.0, 70.0)  # seconds between barks
const KIDS_GAP := Vector2(6.0, 14.0)   # ... between the kids' laughs
var _bark_left := randf_range(BARK_GAP.x, BARK_GAP.y)
var _kids_left := KIDS_GAP.x


func setup(g: Node, st: Node3D) -> void:
	game = g
	station = st
	style = str(st.style)
	if game.deco_on("flowers"):
		_add_office_boxes()
		_add_tubs()
	if game.deco_on("dog") and station.bays.size() > 0:
		_build_dog()
	if game.deco_on("bbq") and station.bays.size() >= 2:
		_build_bbq()
	if game.deco_on("hydrant") and station.bays.size() > 0:
		_build_fountain()
	if game.deco_on("statue") and station.bays.size() > 0:
		_build_statue()
	if game.deco_on("lights") and station.bays.size() > 0:
		_build_lights()
	for k in station.bays.size():
		_doors.append(0.0)


## Build the decoration of node id when it is bought during a shift (skill_trees.gd), the
## same as setup builds it at the start of one. Nodes built elsewhere (flag, fireworks)
## and things already standing are left alone.
func build_bought(id: String) -> void:
	if not game.deco_on(id):
		return
	match id:
		"flowers":
			if flowers.is_empty() and _office_boxes == 0:
				_add_office_boxes()
				_add_tubs()
		"dog":
			if dog == null and station.bays.size() > 0:
				_build_dog()
		"bbq":
			if bbq == null and station.bays.size() >= 2:
				_build_bbq()
		"hydrant":
			if fountain == null and station.bays.size() > 0:
				_build_fountain()
		"statue":
			if statue == null and station.bays.size() > 0:
				_build_statue()
		"lights":
			if lights == null and station.bays.size() > 0:
				_build_lights()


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


## A red kennel with its door facing the street (+X), behind the dog, high enough for it and
## clear of the first lane (the roof is 0.5 u wide).
func _build_kennel(at: Vector3) -> void:
	var kn := Node3D.new()
	kn.position = at
	add_child(kn)
	var red: Material = game.make_mat(Color(0.82, 0.13, 0.09))
	var body := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.55, 0.42, 0.42)
	body.mesh = bm
	body.material_override = red
	body.position.y = 0.21
	kn.add_child(body)
	var roof := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(0.5, 0.24, 0.6)  # triangle across Z once turned, ridge along X
	roof.mesh = pm
	roof.material_override = game.make_mat(Color(0.25, 0.2, 0.18))
	roof.rotation.y = PI * 0.5
	roof.position.y = 0.54
	kn.add_child(roof)
	var door := MeshInstance3D.new()
	var dm := BoxMesh.new()
	dm.size = Vector3(0.01, 0.32, 0.25)
	door.mesh = dm
	door.material_override = game.make_mat(Color(0.06, 0.05, 0.05))
	door.position = Vector3(0.276, 0.16, 0)
	kn.add_child(door)
	var plate := MeshInstance3D.new()
	var npm := BoxMesh.new()
	npm.size = Vector3(0.01, 0.05, 0.18)
	plate.mesh = npm
	plate.material_override = game.make_mat(Color(0.97, 0.95, 0.88))
	plate.position = Vector3(0.276, 0.375, 0)
	kn.add_child(plate)


func _spots() -> Dictionary:
	return STYLE_SPOTS.get(style, STYLE_SPOTS.today)


## The station dog: a black and white border collie (thin white blaze, white chin, ruff, chest,
## front legs and hind socks, brown eyes, tongue out, red collar with a tag, plume tail with a
## white tip), from the deco kit's rigid parts, sitting at its spot facing the street.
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
		bm.size = Vector3(0.95, off.y, 0.5)
		slab.mesh = bm
		slab.material_override = game.make_mat(Color(0.78, 0.74, 0.66))
		slab.position = dog_home + Vector3(-0.03, -off.y * 0.5, 0)
		add_child(slab)
	if _spots().get("mat", false):
		var mat := MeshInstance3D.new()
		var mm := BoxMesh.new()
		mm.size = Vector3(0.78, off.y, 0.42)
		mat.mesh = mm
		mat.material_override = game.make_mat(Color(0.2, 0.3, 0.55))
		mat.position = dog_home + Vector3(-0.05, -off.y * 0.5, 0)
		add_child(mat)
	if _spots().get("kennel", false):
		_build_kennel(dog_home + Vector3(-0.67, 0, 0))
	_plan_lap()
	dog = Node3D.new()
	dog.position = dog_home
	dog.rotation.y = -PI * 0.5  # faces the street (+X)
	add_child(dog)
	var hip_line := Vector3(0.0, DOG_HIP.y, DOG_HIP.z)
	_dog_root = Node3D.new()
	_dog_root.position = hip_line
	dog.add_child(_dog_root)
	var body := DecoKit.make("dog_body")
	body.position = -hip_line
	_dog_root.add_child(body)
	_dog_head = _dog_pivot(_dog_root, DOG_NECK - hip_line, "dog_head")
	tail = _dog_pivot(_dog_root, DOG_TAIL - hip_line, "dog_tail")
	_legs.clear()
	_knees.clear()
	for key in DOG_LEG_PHASE:
		var front: bool = key.ends_with("F")
		var piv: Vector3 = DOG_SHOULDER if front else DOG_HIP
		piv.x *= -1.0 if key.begins_with("L") else 1.0
		var lens: Vector2 = DOG_FRONT_LEN if front else DOG_HIND_LEN
		var up := _dog_pivot(_dog_root, piv - hip_line, "dog_fleg_up" if front else "dog_hleg_up")
		_legs.append(up)
		_knees.append(_dog_pivot(up, Vector3(0, -lens.x, 0), "dog_fleg_lo" if front else "dog_hleg_lo"))
	# Sitting, the front legs stand straight under the pitched-up shoulders: the body drops by
	# whatever keeps the front paws on the ground.
	var reach := DOG_SHOULDER.z - DOG_HIP.z  # shoulders ahead of the hips (negative: -Z is forward)
	_sit_drop = DOG_HIP.y - sin(DOG_SIT_PITCH) * reach - (DOG_FRONT_LEN.x + DOG_FRONT_LEN.y)
	_dog_rng.seed = 7
	_sit = 1.0
	_stride = 0.0
	_pose_dog()


## A pivot node under `parent` at `at`, holding the kit part `model` (drawn around its pivot).
func _dog_pivot(parent: Node3D, at: Vector3, model: String) -> Node3D:
	var piv := Node3D.new()
	piv.position = at
	parent.add_child(piv)
	piv.add_child(DecoKit.make(model))
	return piv


## Two-bone leg: the angles (radians, positive swings forward) of the upper and lower leg that
## put the paw's sole at `paw` (forward, up) from the leg's pivot, the joint bending forward.
static func _leg_ik(lens: Vector2, paw: Vector2) -> Vector2:
	var d := clampf(paw.length(), 0.001, lens.x + lens.y - 0.001)
	var base := atan2(paw.y, paw.x)
	var bend := acos(clampf((lens.x * lens.x + d * d - lens.y * lens.y) / (2.0 * lens.x * d), -1.0, 1.0))
	var j1 := Vector2.from_angle(base + bend) * lens.x
	var j2 := Vector2.from_angle(base - bend) * lens.x
	var j := j1 if j1.x > j2.x else j2
	var tip := paw.normalized() * d
	var a1 := atan2(j.x, -j.y)
	return Vector2(a1, atan2(tip.x - j.x, -(tip.y - j.y)) - a1)


## Where a paw is (forward, up from its pivot) at walk phase `cycle` (cycles): planted and moving
## back under the body for DOG_STANCE of the cycle, then lifted and swung forward.
static func _paw_at(key: String, pivot_y: float, cycle: float) -> Vector2:
	var home := 0.0 if key.ends_with("F") else -0.01 * DOG_U
	var u := fposmod(cycle - float(DOG_LEG_PHASE[key]), 1.0)
	if u < DOG_STANCE:
		return Vector2(home + DOG_STEP * (0.5 - u / DOG_STANCE), -pivot_y)
	var s := (u - DOG_STANCE) / (1.0 - DOG_STANCE)
	return Vector2(home - DOG_STEP * 0.5 + DOG_STEP * smoothstep(0.0, 1.0, s), -pivot_y + DOG_LIFT * sin(PI * s))


## Pose the dog from _walk_phase, _stride (standing .. stepping) and _sit (standing .. sitting).
func _pose_dog() -> void:
	var k := 0
	for key in DOG_LEG_PHASE:
		var front: bool = key.ends_with("F")
		var lens: Vector2 = DOG_FRONT_LEN if front else DOG_HIND_LEN
		var py: float = (DOG_SHOULDER if front else DOG_HIP).y
		var home := Vector2(0.0 if front else -0.01 * DOG_U, -py)
		var stand := _leg_ik(lens, home)
		var walk := _leg_ik(lens, _paw_at(key, py, _walk_phase)) if _stride > 0.0 else stand
		var sit := Vector2(-DOG_SIT_PITCH, 0.0) if front else DOG_SIT_HIND
		var a := stand.lerp(walk, _stride).lerp(sit, _sit)
		_legs[k].rotation.x = a.x
		_knees[k].rotation.x = a.y
		k += 1
	var hip_line := Vector3(0.0, DOG_HIP.y, DOG_HIP.z)
	var s := smoothstep(0.0, 1.0, _sit)
	_dog_root.position = hip_line - Vector3(0.0, _sit_drop * s, 0.0)
	_dog_root.rotation.x = DOG_SIT_PITCH * s
	var bob := sin(_walk_phase * TAU * 2.0) * DOG_HEAD_BOB * _stride
	_dog_head.rotation = Vector3(DOG_SIT_HEAD * s + bob, _look * s, 0.0)
	tail.rotation.x = lerpf(DOG_WALK_TAIL * _stride, DOG_SIT_TAIL, s)


## Fits the stroll to the ground around the spot: out along local +X (towards the front street)
## until LAP_KERB_GAP short of a street tile, turning on the side that has no street next to it.
func _plan_lap() -> void:
	var grid: Object = game.grid
	var street := func(p: Vector3) -> bool:
		return grid.is_street(game.world_to_cell(to_global(p)))
	var probe := LAP_TURN * 2.0 + 0.1
	_lap_in = -1.0
	if street.call(dog_home + Vector3(0, 0, -probe)) and not street.call(dog_home + Vector3(0, 0, probe)):
		_lap_in = 1.0
	_lap_out = LAP_OUT_MIN
	var d := LAP_OUT_MIN
	while d <= LAP_OUT_MAX:
		var tip := dog_home + Vector3(d + LAP_TURN + LAP_KERB_GAP, 0, 0)
		if street.call(tip) or street.call(tip + Vector3(0, 0, _lap_in * LAP_TURN * 2.0)):
			break
		_lap_out = d
		d += 0.1
	_lap_time = _lap_length() / DOG_SPEED


## Length of the stroll: out, half a turn, back, half a turn home.
func _lap_length() -> float:
	return 2.0 * _lap_out + TAU * LAP_TURN


## Point and heading (local yaw, 0 = facing +X) at distance s along the stroll.
func _lap_at(s: float) -> Array:
	var r := LAP_TURN
	var turn := PI * r
	var z_far := _lap_in * 2.0 * r
	if s < _lap_out:
		return [Vector3(s, 0, 0), 0.0]
	s -= _lap_out
	if s < turn:
		var a := s / r
		return [Vector3(_lap_out + sin(a) * r, 0, _lap_in * (1.0 - cos(a)) * r), -a * _lap_in]
	s -= turn
	if s < _lap_out:
		return [Vector3(_lap_out - s, 0, z_far), -PI * _lap_in]
	s -= _lap_out
	var b := minf(s / r, PI)
	return [Vector3(-sin(b) * r, 0, z_far - _lap_in * (1.0 - cos(b)) * r), -(PI + b) * _lap_in]


func _start_lap() -> void:
	if _lap_left == 0.0 and _trip == 0:
		_lap_left = _lap_time


## A door started to open: a truck leaving for a job (lap) or coming back (wag). A truck counts
## as away from home from the moment it is sent, so leaving and coming back differ by `returning`.
func _door_moved(k: int) -> void:
	_quiet_left = _dog_rng.randf_range(QUIET_WAIT.x, QUIET_WAIT.y)
	var v: Node3D = game.station_mgr.bay_vehicle(k)
	if v == null or v.get("returning"):
		_wag_left = WAG_TIME
		_bark_left = minf(_bark_left, 1.0)  # welcome back
	elif _lap_left == 0.0:
		_leave_wait = LEAVE_WAIT


func _process(dt: float) -> void:
	_t += dt
	if game.deco_on("flowers") and station.annex != null and _office_boxes < 2:
		_add_office_boxes()
	if bbq != null:
		_update_bbq(dt)
	if fountain != null:
		_update_fountain()
		_fountain_sound(dt)
	if not _rockets.is_empty():
		_update_fireworks(dt)
	if lights != null:
		if _lights_bays != _built_bays():
			_build_lights()
		_update_lights()
	if dog == null:
		return
	_bark(dt)
	for k in station.bays.size():
		var o: float = station.door_amount(k)
		if _doors[k] == 0.0 and o > 0.0:
			_door_moved(k)
		_doors[k] = o
	if _leave_wait >= 0.0:
		_leave_wait = maxf(0.0, _leave_wait - dt)
		if _leave_wait == 0.0 and not _doors.any(func(o: float) -> bool: return o > 0.0):
			_leave_wait = -1.0
			_start_lap()
	elif _lap_left == 0.0 and _sit >= 1.0:
		_quiet_left -= dt
		if _quiet_left <= 0.0:
			_quiet_left = _dog_rng.randf_range(QUIET_WAIT.x, QUIET_WAIT.y)
			if fountain != null and _dog_rng.randf() < TRIP_SHARE and _way_clear():
				_start_trip()
			else:
				_start_lap()
	# A lap: it stands up, strolls out along the apron and back at an even pace (the legs step
	# with the distance walked, so the paws stay planted), then sits down at its spot.
	if _lap_left > 0.0:
		if _sit > 0.0:
			_sit = maxf(0.0, _sit - dt / DOG_STAND_TIME)
		else:
			_lap_left = maxf(0.0, _lap_left - dt)
			var at: Array = _lap_at((1.0 - _lap_left / _lap_time) * _lap_length())
			var was := dog.position
			var p: Vector3 = at[0]
			dog.position = _on_ground(dog_home + p)
			dog.rotation.y = -PI * 0.5 + float(at[1])  # nose along the path
			_walk_phase += Vector2(was.x, was.z).distance_to(Vector2(dog.position.x, dog.position.z)) / DOG_CYCLE
			_stride = minf(1.0, _stride + dt / DOG_STRIDE_EASE)
			if _lap_left == 0.0:
				dog.position = dog_home
				dog.rotation.y = -PI * 0.5
				_wag_left = WAG_TIME * 0.5
	elif _trip > 0:
		_trip_step(dt)
	elif _stride > 0.0:
		_stride = maxf(0.0, _stride - dt / DOG_STRIDE_EASE)  # stops: legs settle, then it sits
	elif _sit < 1.0:
		_sit = minf(1.0, _sit + dt / DOG_SIT_TIME)
	else:
		_look_around(dt)
	_pose_dog()
	var wag := 0.15
	if _wag_left > 0.0:
		_wag_left = maxf(0.0, _wag_left - dt)
		wag = 0.7
	tail.rotation.y = sin(_t * (14.0 if wag > 0.5 else 3.0)) * wag


func _bark(dt: float) -> void:
	_bark_left -= dt
	if _bark_left <= 0.0:
		_bark_left = randf_range(BARK_GAP.x, BARK_GAP.y)
		if game.is_playing():
			game.audio.play_at("bark", dog.global_position, 0.0, randf_range(0.96, 1.04))


## The water splashes; the kids laugh while they are out.
func _fountain_sound(dt: float) -> void:
	game.audio.set_loop(fountain, "fountain", game.is_playing())
	_kids_left -= dt
	if _kids_left <= 0.0:
		_kids_left = randf_range(KIDS_GAP.x, KIDS_GAP.y)
		if game.is_playing() and kids[0].visible:
			game.audio.play_at("kids", kids.pick_random().global_position)


## The point p of a walk at the height of the ground there: from a raised spot (a step, a mat)
## the dog steps down onto the apron within its first STEP_DOWN units.
func _on_ground(p: Vector3) -> Vector3:
	var away := Vector2(p.x - dog_home.x, p.z - dog_home.z).length()
	return Vector3(p.x, dog_home.y * clampf(1.0 - away / STEP_DOWN, 0.0, 1.0), p.z)


## While it sits the dog now and then turns its head to one side, holds it, and looks back ahead.
func _look_around(dt: float) -> void:
	_look_wait -= dt
	if _look_wait <= 0.0:
		_look_to = 0.0 if absf(_look_to) > 0.0 else _dog_rng.randf_range(0.3, 0.6) * (1.0 if _dog_rng.randf() < 0.5 else -1.0)
		_look_wait = _dog_rng.randf_range(1.5, 2.5) if absf(_look_to) > 0.0 else _dog_rng.randf_range(4.0, 7.0)
	_look = move_toward(_look, _look_to, dt * 1.6)


## The station BBQ at its style's spot: the deck, the grill, the table
## under its parasol, the cooks and the grill's smoke.
func _build_bbq() -> void:
	var spot: Dictionary = _spots().bbq
	var lay: Dictionary = BBQ_LAYOUT[spot.kind]
	var at: Vector3 = (station.bay_center(0) + station.bay_center(1)) * 0.5 + spot.get("at", Vector3.ZERO)
	if spot.kind == "park":
		var cell := bbq_cell(game)
		if cell.x < 0:
			return
		at = game.cell_to_world(cell)
	bbq = Node3D.new()
	bbq.name = "BBQ"
	bbq.position = at
	add_child(bbq)
	bbq.add_child(DecoKit.make(lay.floor))
	var grill := _bbq_prop("bbq_grill", lay.grill)
	if lay.has("table"):
		_bbq_prop("bbq_table", lay.table)
		_bbq_prop("bbq_parasol", lay.table)
	var gear: Material = game.make_mat(D.GEAR_COLOR)
	for c in lay.cooks.slice(0, BBQ_COOKS):
		var cook := UnitKit.make_rigged("ladder_hand", gear)
		cook.position = c[0]
		cook.rotation.y = c[1]
		cook.set_meta("yaw", c[1])
		cook.visible = false
		bbq.add_child(cook)
		bbq_cooks.append(cook)
	_bbq_smoke = _grill_smoke()
	_bbq_smoke.position = grill.position + Vector3(0, 0.6, 0)
	bbq.add_child(_bbq_smoke)
	_update_bbq(BBQ_CHECK)


func _bbq_prop(model: String, at: Array) -> Node3D:
	var mi := DecoKit.make(model)
	mi.position = at[0]
	mi.rotation.y = at[1]
	bbq.add_child(mi)
	return mi


## Thin grey smoke drifting up off the grate.
func _grill_smoke() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 12
	p.lifetime = 3.0
	p.preprocess = 3.0
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.08
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 10.0
	pm.initial_velocity_min = 0.25
	pm.initial_velocity_max = 0.4
	pm.gravity = Vector3(0.06, 0.02, 0.03)
	pm.scale_min = 0.5
	pm.scale_max = 0.8
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.3))
	curve.add_point(Vector2(1, 1.6))
	var ct := CurveTexture.new()
	ct.curve = curve
	pm.scale_curve = ct
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 0.0))
	grad.add_point(0.15, Color(1, 1, 1, 0.5))
	grad.set_color(grad.get_point_count() - 1, Color(1, 1, 1, 0.0))
	var gt := GradientTexture1D.new()
	gt.gradient = grad
	pm.color_ramp = gt
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.3, 0.3)
	q.material = AmbientFx.smoke_mat()
	p.draw_pass_1 = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p


## One cook per vehicle standing in its bay (the others are out on calls); the grill smokes
## while anybody is at it. The cooks shift their weight and turn a little now and then.
func _update_bbq(dt: float) -> void:
	_bbq_check -= dt
	if _bbq_check <= 0.0:
		_bbq_check = BBQ_CHECK
		var home := 0
		for k in station.bays.size():
			var v: Node3D = game.station_mgr.bay_vehicle(k)
			if v != null and v.get("at_home"):
				home += 1
		for i in bbq_cooks.size():
			bbq_cooks[i].visible = i < home
		_bbq_smoke.emitting = home > 0
		game.audio.set_loop(bbq, "grill", home > 0 and game.is_playing())
	for i in bbq_cooks.size():
		var c := bbq_cooks[i]
		c.rotation.y = float(c.get_meta("yaw")) + sin(_t * 0.7 + i * 2.1) * 0.25


## The fountain: the old hydrant on the far corner of the apron, its water arcing out towards
## the street onto a puddle, and two kids (grown-ups' models at kid size) splashing in it.
func _build_fountain() -> void:
	var n: int = station.bays.size()
	var b0: Vector3 = station.bay_center(0)
	var side := 1.0
	if n > 1:
		side = signf(station.bay_center(n - 1).z - b0.z)
	var far: Vector3 = station.bay_center(n - 1)
	fountain = Node3D.new()
	fountain.name = "Fountain"
	fountain.position = Vector3(b0.x + HYDRANT_AT.x, 0, far.z + side * HYDRANT_AT.z)
	add_child(fountain)
	fountain.add_child(DecoKit.make("hydrant_old"))
	var puddle := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.42
	cm.bottom_radius = 0.42
	cm.height = 0.01
	cm.radial_segments = 20
	puddle.mesh = cm
	var wet := ShaderMaterial.new()
	wet.shader = WaterPatchShader
	wet.set_shader_parameter("noise_texture", NoiseTex.get_tex(43, 6.0))
	wet.set_shader_parameter("radius", cm.top_radius)
	puddle.material_override = wet
	puddle.scale = Vector3(2.9, 1, 0.55)  # a long wet patch under the arc and out to the dog, kept off the lane
	puddle.position = Vector3(PLAY_AT.x * 0.5, 0.03, 0)  # (just above the paving)
	puddle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fountain.add_child(puddle)
	var spray := _spray()
	spray.position = Vector3(0.12, 0.25, 0)
	fountain.add_child(spray)
	for k in KIDS:
		var kid := UnitKit.make_rigged(k[0], game.make_mat(k[1]))
		kid.scale = Vector3.ONE * KID_SCALE
		kid.set_meta("phase", k[2])
		UnitKit.play(kid, "run", 0.8)
		fountain.add_child(kid)
		kids.append(kid)
	_update_fountain()


## The firefighter statue in the station park: on the grass tile by the path nearest the
## station's first bay (the dog's end), the group facing the apron and seen from the side by
## the default camera. No park, no statue.
func _build_statue() -> void:
	var at := statue_cell(game)
	if at.x < 0:
		return
	statue = DecoKit.make("statue")
	statue.name = "Statue"
	statue.position = game.cell_to_world(at)
	statue.rotation.y = STATUE_YAW
	add_child(statue)


## Seasonal lights: bulbs strung in a swag over every bay door, coloured for the time of
## year (season_colors). They twinkle by day and glow at night.
func _build_lights() -> void:
	if lights != null:
		lights.queue_free()
	var n: int = _built_bays()
	var half := 1.0
	if station.bays.size() > 1:
		half = absf(station.bay_center(1).z - station.bay_center(0).z) * 0.5
	var cols := season_colors(Time.get_date_dict_from_system().month)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var bulb := SphereMesh.new()
	bulb.radius = BULB_R
	bulb.height = BULB_R * 2.4
	bulb.radial_segments = 8
	bulb.rings = 4
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	bulb.material = mat
	mm.mesh = bulb
	mm.instance_count = n * LIGHTS_PER_BAY
	_light_base.resize(mm.instance_count)
	var j := 0
	for k in station.bays.size():
		if not station.is_built(k):
			continue
		var c: Vector3 = station.bay_center(k)
		for i in LIGHTS_PER_BAY:
			var t := (i + 0.5) / LIGHTS_PER_BAY
			var at := Vector3(c.x + LIGHTS_X, LIGHTS_Y - LIGHTS_SAG * sin(PI * t), c.z - half + 2.0 * half * t)
			mm.set_instance_transform(j, Transform3D(Basis(), at))
			_light_base[j] = cols[j % cols.size()]
			j += 1
	lights = MultiMeshInstance3D.new()
	lights.name = "Lights"
	lights.multimesh = mm
	lights.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lights)
	_lights_bays = n
	_update_lights()


## Bays standing now (the garland is strung again when another one is built).
func _built_bays() -> int:
	var n := 0
	for k in station.bays.size():
		if station.is_built(k):
			n += 1
	return n


## Bulbs twinkle one after another; at night they shine brighter (past white, so they glow).
func _update_lights() -> void:
	var night: float = game.daylight.night if game.daylight != null else 0.0
	var mm := lights.multimesh
	for j in mm.instance_count:
		var tw := 0.7 + 0.3 * sin(_t * 2.6 - j * 0.9)
		var c: Color = _light_base[j] * (tw * (1.0 + 1.4 * night))
		c.a = 1.0
		mm.set_instance_color(j, c)


## Bulb colours for the month: red, green and gold round Christmas and New Year, orange
## and purple for Halloween, spring pastels, and every colour the rest of the year.
static func season_colors(month: int) -> Array[Color]:
	if month == 12 or month == 1:
		return [Color(1.0, 0.15, 0.1), Color(0.15, 0.9, 0.25), Color(1.0, 0.8, 0.2), Color(1.0, 0.97, 0.9)]
	if month == 10:
		return [Color(1.0, 0.5, 0.05), Color(0.65, 0.25, 1.0)]
	if month >= 3 and month <= 5:
		return [Color(1.0, 0.6, 0.8), Color(0.6, 0.9, 1.0), Color(1.0, 0.95, 0.55), Color(0.7, 1.0, 0.7)]
	return [Color(1.0, 0.2, 0.2), Color(1.0, 0.75, 0.1), Color(0.2, 0.85, 0.3), Color(0.2, 0.55, 1.0), Color(0.8, 0.35, 1.0)]


## Where the camera looks during the fireworks: on the ground under the bursts as the
## default camera sees them (it looks down from +X+Z, so they show above the station).
func fireworks_at() -> Vector3:
	return _station_mid() - Vector3(1, 0, 1) * (BURST_Y.x + BURST_Y.y) * 0.35


func _station_mid() -> Vector3:
	var a: Vector3 = station.bay_center(0)
	var b: Vector3 = station.bay_center(station.bays.size() - 1)
	return Vector3((a.x + b.x) * 0.5, 0, (a.z + b.z) * 0.5)


## Starts the show: ROCKETS rockets at random moments, all burst before it ends.
func fireworks_show() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = game.rng.randi()
	var mid := _station_mid()
	for i in ROCKETS:
		var to := mid + Vector3(rng.randf_range(-BURST_SPREAD, BURST_SPREAD) * 0.5,
			rng.randf_range(BURST_Y.x, BURST_Y.y), rng.randf_range(-BURST_SPREAD, BURST_SPREAD))
		var wait := (FIREWORKS_TIME - ROCKET_CLIMB - 1.2) * float(i) / float(ROCKETS - 1) + rng.randf_range(0.0, 0.25)
		_rockets.append({"wait": wait, "from": Vector3(to.x - 2.0, 3.0, to.z), "to": to,
			"color": BURST_COLORS[rng.randi_range(0, BURST_COLORS.size() - 1)], "node": null, "t": 0.0})


## Rockets still to burst (waiting or climbing).
func rockets_left() -> int:
	return _rockets.size()


func _update_fireworks(dt: float) -> void:
	for r in _rockets.duplicate():
		if r.wait > 0.0:
			r.wait -= dt
			continue
		if r.node == null:
			r.node = _spark_mesh(r.color, 0.12)
			add_child(r.node)
			game.audio.play_at("rocket", to_global(r.from), 0.0, randf_range(0.92, 1.12))
		r.t += dt / ROCKET_CLIMB
		var e := 1.0 - pow(1.0 - minf(r.t, 1.0), 2.0)  # slows towards the top
		r.node.position = r.from.lerp(r.to, e)
		if r.t >= 1.0:
			r.node.queue_free()
			_burst(r.to, r.color)
			game.audio.play_at("burst", to_global(r.to), 0.0, randf_range(0.92, 1.08))
			_rockets.erase(r)


## One burst: sparks flying out in a ball, falling and fading; frees itself when done.
func _burst(at: Vector3, col: Color) -> void:
	var p := GPUParticles3D.new()
	p.amount = 110
	p.lifetime = 1.4
	p.one_shot = true
	p.explosiveness = 1.0
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 180.0
	pm.initial_velocity_min = 2.4
	pm.initial_velocity_max = 3.0
	pm.gravity = Vector3(0, -2.2, 0)
	pm.damping_min = 1.5
	pm.damping_max = 2.0
	var grad := Gradient.new()
	grad.set_color(0, col.lerp(Color.WHITE, 0.5))
	grad.add_point(0.08, col)
	grad.add_point(0.7, col)
	grad.set_color(grad.get_point_count() - 1, Color(col.r, col.g, col.b, 0.0))
	var gt := GradientTexture1D.new()
	gt.gradient = grad
	pm.color_ramp = gt
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.22, 0.22)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _spark_tex()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA  # mixed, not added: reads in daylight too
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	q.material = m
	p.draw_pass_1 = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.position = at
	p.finished.connect(p.queue_free)
	add_child(p)
	p.emitting = true


## Round spark with a soft edge, shared by all bursts.
static func _spark_tex() -> Texture2D:
	if _spark == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.add_point(0.45, Color(1, 1, 1, 1))
		g.set_color(g.get_point_count() - 1, Color(1, 1, 1, 0))
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(1.0, 0.5)
		t.width = 32
		t.height = 32
		_spark = t
	return _spark


## A small bright ball: the climbing rocket.
func _spark_mesh(col: Color, r: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r * 0.5
	sm.height = r
	sm.radial_segments = 6
	sm.rings = 3
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = col.lerp(Color.WHITE, 0.5)
	sm.material = m
	mi.mesh = sm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## The park tile the statue stands on, or (-1, -1) without a park. Read before the trees are
## planted, so that tile stays clear.
static func statue_cell(g: Node) -> Vector2i:
	if g.grid.station_bays.is_empty():
		return Vector2i(-1, -1)
	return _park_cell(g, g.grid.station_bays[0], Vector2i(-1, -1))


## The park tile of the BBQ for the pitched-roof styles: behind the station's office (the
## station faces +X), clear of the statue, or (-1, -1) without a park or without a second bay.
static func bbq_cell(g: Node) -> Vector2i:
	var bays: Array[Vector2i] = g.grid.station_bays
	if bays.size() < 2:
		return Vector2i(-1, -1)
	return _park_cell(g, (bays[0] + bays[1]) / 2 - Vector2i(BBQ_BEHIND, 0), statue_cell(g))


## Park grass (no pond, no path) beside the path round the station, nearest to the tile near,
## not on or next to the tile skip.
static func _park_cell(g: Node, near: Vector2i, skip: Vector2i) -> Vector2i:
	var grid = g.grid
	var best := Vector2i(-1, -1)
	var best_d := INF
	for c: Vector2i in grid.green_set:
		if maxi(absi(c.x - skip.x), absi(c.y - skip.y)) < 2 or grid.water_at.has(c) or grid.path_set.has(c):
			continue
		var by_path := false
		for d: Vector2i in grid.DIRS:
			by_path = by_path or grid.path_set.has(c + d)
		var dist := Vector2(c - near).length()
		if by_path and dist < best_d:
			best_d = dist
			best = c
	return best


## Water drops leaving the open nozzle in an arc that lands SPRAY_REACH out.
func _spray() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 90
	p.lifetime = 0.7
	p.preprocess = 1.0
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(1, 1.1, 0)
	pm.spread = 4.0
	pm.initial_velocity_min = 2.9
	pm.initial_velocity_max = 3.2
	pm.gravity = Vector3(0, -7.0, 0)
	pm.scale_min = 0.6
	pm.scale_max = 1.0
	var grad := Gradient.new()
	grad.set_color(0, Color(0.55, 0.8, 1.0, 1.0))
	grad.set_color(grad.get_point_count() - 1, Color(0.7, 0.88, 1.0, 0.4))
	var gt := GradientTexture1D.new()
	gt.gradient = grad
	pm.color_ramp = gt
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.12, 0.12)
	q.material = AmbientFx.smoke_mat()
	p.draw_pass_1 = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p


## The kids are out by day only, gone from dusk on (KID_HOME_NIGHT); they chase each other
## round a loop through the spray, half a lap apart, and skip as they run.
func _update_fountain() -> void:
	var day: bool = game.daylight == null or game.daylight.night < KID_HOME_NIGHT
	for i in kids.size():
		var kid := kids[i]
		kid.visible = day
		var a: float = _t * KID_LAP_SPEED + float(kid.get_meta("phase"))
		var at := KID_LOOP_CENTRE + Vector3(cos(a) * KID_LOOP.x, 0, sin(a) * KID_LOOP.y)
		at.y = absf(sin(_t * 9.0 + i * 1.3)) * 0.04
		kid.position = at
		var v := Vector3(-sin(a) * KID_LOOP.x, 0, cos(a) * KID_LOOP.y)  # direction of travel
		kid.rotation.y = atan2(v.x, v.z)


## Nothing in the dog's way across the yard: every door shut and no vehicle on the yard.
func _way_clear() -> bool:
	if _doors.any(func(o: float) -> bool: return o > 0.0):
		return false
	for v in game.units + game.transports:
		if is_instance_valid(v) and v.get("at_home") == false and game.grid.yard_set.has(game.world_to_cell(v.global_position)):
			return false
	return true


## Off to the water: out onto the yard, along it to the far corner, to the end of the spray.
func _start_trip() -> void:
	if _lap_left > 0.0 or _trip > 0 or fountain == null:
		return
	var play := fountain.position + PLAY_AT
	var lane_x := play.x
	_trip_path = PackedVector3Array([dog_home, Vector3(lane_x, 0, dog_home.z), Vector3(lane_x, 0, play.z - 0.01), play])
	_trip = 1
	_trip_s = 0.0


func _trip_length() -> float:
	var l := 0.0
	for i in _trip_path.size() - 1:
		l += _trip_path[i].distance_to(_trip_path[i + 1])
	return l


## Point and heading (local yaw, 0 = facing +X) at distance s along the trip path, from
## home (back = false) or from the water (back = true).
func _trip_at(s: float, back: bool) -> Array:
	var pts := _trip_path.duplicate()
	if back:
		pts.reverse()
	for i in pts.size() - 1:
		var seg := pts[i + 1] - pts[i]
		var l := seg.length()
		if s <= l or i == pts.size() - 2:
			return [pts[i] + seg * clampf(s / maxf(l, 0.001), 0.0, 1.0), -atan2(seg.z, seg.x)]
		s -= l
	return [pts[-1], 0.0]


## One step of the trip: stand up, trot there, hop about at the water, trot home, sit.
func _trip_step(dt: float) -> void:
	if _sit > 0.0:
		_sit = maxf(0.0, _sit - dt / DOG_STAND_TIME)
		return
	if _trip == 2:
		_play_left -= dt
		_stride = maxf(0.0, _stride - dt / DOG_STRIDE_EASE)
		dog.position.y = absf(sin(_t * 7.0)) * 0.07
		dog.rotation.y = PI * 0.5 + sin(_t * 2.5) * 0.7  # towards the hydrant (-X), swinging about
		_wag_left = maxf(_wag_left, 0.3)
		if _play_left <= 0.0 and _way_clear():
			_trip = 3
			_trip_s = 0.0
			dog.position.y = 0.0
		return
	var length := _trip_length()
	if _trip == 1 and not _way_clear():  # a truck is coming out: back home at once
		_trip = 3
		_trip_s = length - _trip_s
	_trip_s = minf(length, _trip_s + dt * TRIP_SPEED)
	var at: Array = _trip_at(_trip_s, _trip == 3)
	var was := dog.position
	var p := _on_ground(at[0])
	dog.position = p
	dog.rotation.y = -PI * 0.5 + float(at[1])
	_walk_phase += Vector2(was.x, was.z).distance_to(Vector2(p.x, p.z)) / DOG_CYCLE
	_stride = minf(1.0, _stride + dt / DOG_STRIDE_EASE)
	if _trip_s >= length:
		if _trip == 1:
			_trip = 2
			_play_left = PLAY_TIME
		else:
			_trip = 0
			dog.position = dog_home
			dog.rotation.y = -PI * 0.5
			_wag_left = WAG_TIME * 0.5
