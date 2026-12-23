extends Node3D
## The fire station on the map: one bay module per built bay (station_bay from the unit
## kit), each with its own roller door, an office storey and hose tower over the first two
## bays, a second office storey once bays 3 and 4 stand, and a fenced construction site on
## every bay plot not built yet. A bay ordered during a mission grows out of its site over
## D.BAY_BUILD_TIME.
## Doors roll up when a vehicle (or crew) goes through and roll down D.DOOR_HOLD seconds
## after; vehicles wait on the apron or in the bay until their door is up.
## Which vehicle stands in which bay is main.gd's business (station_vehicles, bay_vehicle).

const D = preload("res://scripts/core/game_data.gd")
const UnitKit = preload("res://scripts/world/unit_kit.gd")

## Bay geometry (tools/blender/make_units_kit.py builds the bays to the same numbers):
## a bay's lot is 4 tiles deep, centred on bay_center().
const DOOR_X := 4.0 - D.BAY_DOOR_INSET  # door plane, from the bay centre towards +X (the apron)
const DOOR_TOP := D.BAY_DOOR_TOP        # the door hangs from here (its rolled-up box)
const DOOR_ROLLED := 0.05               # scale of a rolled-up door: D.BAY_CLEAR_HEIGHT stays free under it
const BAY_ROOF := 3.1                   # the bays' flat roof (make_units_kit.py BAY_TOP)
const OFFICE_ROOF := BAY_ROOF + 1.8     # the office storey's roof (OFFICE_TOP)
## Hose tower, from the first bay's centre: inside the office's back half (the office
## stands on the front half of the first two bays).
const TOWER_AT := Vector3(0.55, 0, -0.45)

var game: Node
var grid  # FireGrid
## Per bay index: {built, build_left, module, door, site, light, open (0 shut .. 1 up), hold,
## signal: {red, green (lamp meshes), glow (OmniLight3D)} on a post beside the door}
var bays: Array = []
var annex: Node3D = null  # second office storey over bays 3 and 4
## Bay side lines (the line between two bay plots, or a plot's outer side): a side wall
## where a built or rising bay has no such neighbour, one column where two meet.
## A line touched only by rising bays grows with them (see _pose_dividers).
var dividers := {}  # side line position (Vector3i, cm) -> {"kind": "wall"/"column", "node": Node3D, "rising": Array[int]}
var label: Label3D
var deco: Node3D = null  # station_deco.gd: flower boxes, the dog and the BBQ
var style := "today"
var look: Dictionary = D.STATION_STYLES.today  # model names for the style


func setup(g: Node, built: int) -> void:
	game = g
	grid = g.grid
	style = game.station_style()
	look = D.STATION_STYLES[style]
	var red: Material = game.make_mat(Color(0.8, 0.08, 0.06))
	for k in grid.station_bays.size():
		var b := {"built": false, "build_left": 0.0, "module": null, "door": null, "site": null,
			"light": null, "open": 0.0, "hold": 0.0, "signal": {}}
		bays.append(b)
		var site := UnitKit.make("construction_site", red)
		site.position = bay_center(k)
		add_child(site)
		b.site = site
	for k in mini(built, bays.size()):
		_finish(k)
	# Office storey and hose tower over the first two bays.
	if bays.size() >= 2:
		var office := UnitKit.make(str(look.office), red)
		office.position = (bay_center(0) + bay_center(1)) * 0.5
		add_child(office)
		if look.has("sign"):
			_add_sign(office)
		if str(look.tower) != "":
			var tower := UnitKit.make(str(look.tower), red)
			tower.position = _north_of_first_two() + TOWER_AT
			add_child(tower)
		var flood := SpotLight3D.new()
		flood.light_color = Color(1.0, 0.92, 0.75)
		flood.spot_range = 11.0
		flood.spot_angle = 50.0
		flood.position = office.position + Vector3(DOOR_X + 0.35, BAY_ROOF - 0.2, 0)
		flood.rotation_degrees = Vector3(-60, -90, 0)  # out over the apron (+X), tilted down
		add_child(flood)
		game.daylight.add_night_light(flood, 3.0)
		label = Label3D.new()
		label.layers = D.LABEL_LAYER  # hidden in the menu city
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.pixel_size = 0.012
		label.font_size = 56
		label.outline_size = 14
		label.text = "world.sign.fire_station"  # Label3D translates it, also when the language changes
		label.modulate = Color(1, 0.55, 0.45)
		label.position = office.position + Vector3(game.TILE, OFFICE_ROOF + 3.0, 0)
		add_child(label)
	_update_annex()


## Centre of the more northern of the first two bays (the hose tower stands on it).
func _north_of_first_two() -> Vector3:
	var a := bay_center(0)
	var b := bay_center(1)
	return a if a.z < b.z else b


## Centre of bay k's lot (all its tiles), on the ground.
func bay_center(k: int) -> Vector3:
	var t: Array[Vector2i] = grid.bay_lot(k)
	var c := Vector3.ZERO
	for tile in t:
		c += game.cell_to_world(tile)
	return c / float(t.size())


func built_count() -> int:
	var n := 0
	for b in bays:
		if b.built:
			n += 1
	return n


func is_built(k: int) -> bool:
	return k >= 0 and k < bays.size() and bays[k].built


func is_building(k: int) -> bool:
	return k >= 0 and k < bays.size() and float(bays[k].build_left) > 0.0


## Put a side wall on every bay side line with a built (or rising) bay on only one side, a
## column on every line with built bays on both (bay models have no side walls of their
## own). A bay counts from the start of its construction, so its outside wall is never
## missing while it is built; the wall it shares with a built neighbour stays standing
## until it is finished, so the station never shows a hole in its side. Bay plots sit side
## by side along Z, but their numbers do not run in order along the row.
func _update_dividers() -> void:
	var count := {}   # line position (cm) -> built bays touching it
	var rising := {}  # line position (cm) -> rising bays touching it
	var at := {}      # line position (cm) -> world position
	for k in bays.size():
		for sgn in [-1.0, 1.0]:
			var p: Vector3 = bay_center(k) + Vector3(0, 0, sgn * game.TILE * 0.5)
			var key := Vector3i(roundi(p.x * 100.0), 0, roundi(p.z * 100.0))
			at[key] = p
			count[key] = int(count.get(key, 0)) + (1 if bays[k].built else 0)
			if not rising.has(key):
				rising[key] = [] as Array[int]
			if is_building(k):
				rising[key].append(k)
	for key in at:
		var c: int = count[key]
		var r: int = (rising[key] as Array).size()
		var want := ""
		if c == 2 or r == 2:
			want = "column"
		elif c + r >= 1:
			want = "wall"
		# Only rising bays on this line: the piece grows with them.
		var grows: Array[int] = []
		if c == 0:
			grows.assign(rising[key])
		var have: Dictionary = dividers.get(key, {})
		if str(have.get("kind", "")) == want:
			if have.has("node"):
				have.rising = grows  # which bays still rise may have changed
			continue
		if have.has("node"):
			(have.node as Node3D).queue_free()
		dividers.erase(key)
		if want == "":
			continue
		var node := UnitKit.make(str(look[want]), game.make_mat(Color(0.8, 0.08, 0.06)))
		node.position = at[key]
		add_child(node)
		dividers[key] = {"kind": want, "node": node, "rising": grows}
	_pose_dividers()


## A wall or column touched only by rising bays grows with the tallest of them; once a
## built bay touches it, it stands full height.
func _pose_dividers() -> void:
	for key in dividers:
		var d: Dictionary = dividers[key]
		var rise := 1.0
		var grows: Array = d.rising
		if not grows.is_empty():
			rise = 0.0
			for k in grows:
				rise = maxf(rise, _rise(k))
		(d.node as Node3D).scale = Vector3(1, maxf(0.05, rise), 1)


## How far bay k's construction has come, 0..1 (1 once built).
func _rise(k: int) -> float:
	var b: Dictionary = bays[k]
	if b.built:
		return 1.0
	return clampf(1.0 - float(b.build_left) / D.BAY_BUILD_TIME, 0.0, 1.0)


## Bay whose lot holds tile c, or -1.
func bay_at(c: Vector2i) -> int:
	for k in bays.size():
		if c in grid.bay_lot(k):
			return k
	return -1


## Start building bay k (it grows out of its construction site).
func start_construction(k: int) -> void:
	var b: Dictionary = bays[k]
	if b.built or float(b.build_left) > 0.0:
		return
	b.build_left = D.BAY_BUILD_TIME
	b.module = UnitKit.make(str(look.bay), game.make_mat(Color(0.8, 0.08, 0.06)))
	b.module.position = bay_center(k)
	b.module.scale = Vector3(1, 0.05, 1)
	add_child(b.module)
	_update_dividers()


## Bay k is finished: the bay module, its roller door (shut), a light inside; the lot opens.
func _finish(k: int) -> void:
	var b: Dictionary = bays[k]
	b.built = true
	b.build_left = 0.0
	if b.module == null:
		b.module = UnitKit.make(str(look.bay), game.make_mat(Color(0.8, 0.08, 0.06)))
		b.module.position = bay_center(k)
		add_child(b.module)
	b.module.scale = Vector3.ONE
	if b.site:
		b.site.queue_free()
		b.site = null
	_update_dividers()
	var door: Node3D
	if look.door == "barn":
		# Two wings on hinges at the sides of the opening; they swing out over the apron.
		door = Node3D.new()
		door.position = bay_center(k) + Vector3(DOOR_X, 0, 0)
		for side in [-1.0, 1.0]:
			var wing := UnitKit.make(str(look.get("wing", "barn_wing")), game.make_mat(Color.WHITE))
			wing.position = Vector3(0, 0, side * D.BAY_DOOR_WIDTH * 0.5)
			wing.set_meta("side", side)
			door.add_child(wing)
	else:
		door = UnitKit.make(str(look.get("door_model", "roller_door")), game.make_mat(Color.WHITE))
		door.position = bay_center(k) + Vector3(DOOR_X, DOOR_TOP, 0)
	add_child(door)
	b.door = door
	b.open = 0.0
	_pose_door(k)
	var inside := OmniLight3D.new()
	inside.light_color = Color(1.0, 0.9, 0.7)
	inside.omni_range = 5.5
	inside.position = bay_center(k) + Vector3(0, D.BAY_DOOR_TOP - 0.3, 0)
	add_child(inside)
	game.daylight.add_night_light(inside, 1.6)
	b.light = inside
	_add_signal(k)
	grid.open_bay(k)
	_update_annex()


## Door signal: a post on the apron beside bay k's door, red over green. Green only
## while the door is all the way up; brighter at night (a small glow light).
func _add_signal(k: int) -> void:
	# Barn wings swing out half the door width: their signal stands past them.
	var at := bay_center(k) + Vector3(DOOR_X + (1.0 if look.door == "barn" else 0.25), 0, game.TILE * 0.5 - 0.12)
	var post := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(0.06, 1.3, 0.06)
	post.mesh = pm
	post.material_override = game.make_mat(Color(0.2, 0.2, 0.22))
	post.position = at + Vector3(0, 0.65, 0)
	add_child(post)
	var head := MeshInstance3D.new()
	var hm := BoxMesh.new()
	hm.size = Vector3(0.14, 0.32, 0.14)
	head.mesh = hm
	head.material_override = game.make_mat(Color(0.08, 0.08, 0.09))
	head.position = at + Vector3(0, 1.38, 0)
	add_child(head)
	var sig := {}
	for name in ["red", "green"]:
		var col := Color(1.0, 0.12, 0.08) if name == "red" else Color(0.15, 1.0, 0.3)
		var lamp := MeshInstance3D.new()
		var lm := SphereMesh.new()
		lm.radius = 0.05
		lm.height = 0.1
		lm.radial_segments = 8  # tiny lamp: the default 64 x 32 costs 4k triangles
		lm.rings = 4
		lamp.mesh = lm
		var on := StandardMaterial3D.new()
		on.albedo_color = col
		on.emission_enabled = true
		on.emission = col
		on.emission_energy_multiplier = 4.0
		var off := StandardMaterial3D.new()
		off.albedo_color = col.darkened(0.8)
		lamp.set_meta("mats", [on, off])
		lamp.material_override = off
		lamp.position = at + Vector3(0.07, 1.46 if name == "red" else 1.3, 0)
		add_child(lamp)
		sig[name] = lamp
	var glow := OmniLight3D.new()
	glow.omni_range = 1.6
	glow.position = at + Vector3(0.3, 1.38, 0)
	add_child(glow)
	game.daylight.add_night_light(glow, 0.8)
	sig.glow = glow
	bays[k].signal = sig
	_pose_signal(k)


## Bay k's signal shows green: the door is all the way up.
func signal_green(k: int) -> bool:
	return is_built(k) and not (bays[k].signal as Dictionary).is_empty() and (bays[k].signal.green as MeshInstance3D).material_override == bays[k].signal.green.get_meta("mats")[0]


func _pose_signal(k: int) -> void:
	var sig: Dictionary = bays[k].signal
	if sig.is_empty():
		return
	var go := door_open(k)
	sig.red.material_override = sig.red.get_meta("mats")[1 if go else 0]
	sig.green.material_override = sig.green.get_meta("mats")[0 if go else 1]
	(sig.glow as OmniLight3D).light_color = Color(0.2, 1.0, 0.35) if go else Color(1.0, 0.15, 0.1)


## White letters on the office's red roof edge, facing the street (+X).
func _add_sign(office: Node3D) -> void:
	var sign := Label3D.new()
	sign.text = str(look.sign)  # Label3D translates it
	sign.font_size = 64
	sign.pixel_size = 0.0042
	sign.outline_size = 0
	sign.modulate = Color(1.0, 0.97, 0.92)
	sign.shaded = false
	sign.double_sided = false
	sign.rotation.y = PI * 0.5
	sign.position = Vector3(DOOR_X + 0.1 + 0.056, OFFICE_ROOF + 0.07, 0.0)  # office roof edge, over the bay fronts
	office.add_child(sign)


## The second office storey goes up once bays 3 and 4 both stand.
func _update_annex() -> void:
	if annex != null or bays.size() < 4 or not bays[2].built or not bays[3].built:
		return
	annex = UnitKit.make(str(look.office), game.make_mat(Color(0.8, 0.08, 0.06)))
	annex.position = (bay_center(2) + bay_center(3)) * 0.5
	add_child(annex)


## Keep bay k's door up (a vehicle is about to go through, or is going through).
func want_door(k: int) -> void:
	if is_built(k):
		bays[k].hold = D.DOOR_HOLD


## Bay k's door is all the way up.
func door_open(k: int) -> bool:
	return is_built(k) and float(bays[k].open) >= 1.0


## What stands beside the horses in their bay: the trough and the bale (x and z from the bay's centre;
## tools/blender/make_units_kit.py stable). The carriage passes between them.
const STABLE_BESIDE := [Rect2(2.2, 0.69, 1.0, 0.26), Rect2(2.3, -0.96, 0.7, 0.26)]


## Bay k houses the horse carriage: straw, hay bales and a trough.
func add_stable(k: int) -> void:
	if not is_built(k) or bays[k].has("stable"):
		return
	var s := UnitKit.make("stable", game.make_mat(Color.WHITE))
	s.position = bay_center(k)
	add_child(s)
	bays[k].stable = s


func door_amount(k: int) -> float:
	return float(bays[k].open) if is_built(k) else 0.0


## Doors and construction. Called every frame (and by the test runner's step).
## Returns the bays finished this step.
func advance(dt: float) -> Array[int]:
	var done: Array[int] = []
	for k in bays.size():
		var b: Dictionary = bays[k]
		if float(b.build_left) > 0.0:
			b.build_left = maxf(0.0, float(b.build_left) - dt)
			if b.module:
				b.module.scale = Vector3(1, maxf(0.05, _rise(k)), 1)
				_pose_dividers()
			if float(b.build_left) <= 0.0:
				_finish(k)
				done.append(k)
			continue
		if not b.built:
			continue
		b.hold = maxf(0.0, float(b.hold) - dt)
		var want := 1.0 if float(b.hold) > 0.0 else 0.0
		var before: float = b.open
		b.open = move_toward(float(b.open), want, dt / game.train_time(D.DOOR_TIME, "turnout"))
		if (before == 0.0 or before == 1.0) and b.open != before and game.audio:
			game.audio.play_at("door", bay_center(k) + Vector3(DOOR_X, 1.0, 0), -6.0)
		if b.open != before:
			_pose_door(k)
			_pose_signal(k)
	return done


## Rolled up: the panel shrinks into its box at the top of the opening.
func _pose_door(k: int) -> void:
	var b: Dictionary = bays[k]
	if b.door == null:
		return
	if look.door == "barn":
		# Left wing (hinge at -Z) turns +Z towards +X; the right one (hinge at +Z) the mirror.
		var a := float(b.open) * PI * 0.5
		for wing in (b.door as Node3D).get_children():
			wing.rotation.y = a if float(wing.get_meta("side")) < 0.0 else PI - a
		return
	(b.door as Node3D).scale = Vector3(1, lerpf(1.0, DOOR_ROLLED, float(b.open)), 1)
