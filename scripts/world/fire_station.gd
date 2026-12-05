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

const DOOR_X := 1.75       # door plane, from the bay centre towards +X (the apron)
const DOOR_TOP := 1.45     # the door hangs from here (its rolled-up box)
const DOOR_ROLLED := 0.06  # scale of a rolled-up door

var game: Node
var grid  # FireGrid
## Per bay index: {built, build_left, module, door, site, light, open (0 shut .. 1 up), hold}
var bays: Array = []
var annex: Node3D = null  # second office storey over bays 3 and 4
var label: Label3D


func setup(g: Node, built: int) -> void:
	game = g
	grid = g.grid
	var red: Material = game.make_mat(Color(0.8, 0.08, 0.06))
	for k in grid.station_bays.size():
		var b := {"built": false, "build_left": 0.0, "module": null, "door": null, "site": null,
			"light": null, "open": 0.0, "hold": 0.0}
		bays.append(b)
		var site := UnitKit.make("construction_site", red)
		site.position = bay_center(k)
		add_child(site)
		b.site = site
	for k in mini(built, bays.size()):
		_finish(k)
	# Office storey and hose tower over the first two bays.
	if bays.size() >= 2:
		var office := UnitKit.make("station_office", red)
		office.position = (bay_center(0) + bay_center(1)) * 0.5
		add_child(office)
		var tower := UnitKit.make("station_tower", red)
		tower.position = bay_center(0) + Vector3(-1.45, 0, -0.45)
		add_child(tower)
		var flood := SpotLight3D.new()
		flood.light_color = Color(1.0, 0.92, 0.75)
		flood.spot_range = 8.0
		flood.spot_angle = 50.0
		flood.position = office.position + Vector3(game.TILE + 0.1, 2.0, 0)
		flood.rotation_degrees = Vector3(-60, -90, 0)  # out over the apron (+X), tilted down
		add_child(flood)
		game.daylight.add_night_light(flood, 3.0)
		label = Label3D.new()
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.pixel_size = 0.012
		label.font_size = 56
		label.outline_size = 14
		label.text = "FIRE STATION"
		label.modulate = Color(1, 0.55, 0.45)
		label.position = office.position + Vector3(0, 4.8, 0)
		add_child(label)
	_update_annex()


## Centre of bay k's lot (both tiles), on the ground.
func bay_center(k: int) -> Vector3:
	var t: Array[Vector2i] = grid.bay_tiles(k)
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


## Bay whose lot holds tile c, or -1.
func bay_at(c: Vector2i) -> int:
	for k in bays.size():
		if c in grid.bay_tiles(k):
			return k
	return -1


## Start building bay k (it grows out of its construction site).
func start_construction(k: int) -> void:
	var b: Dictionary = bays[k]
	if b.built or float(b.build_left) > 0.0:
		return
	b.build_left = D.BAY_BUILD_TIME
	b.module = UnitKit.make("station_bay", game.make_mat(Color(0.8, 0.08, 0.06)))
	b.module.position = bay_center(k)
	b.module.scale = Vector3(1, 0.05, 1)
	add_child(b.module)


## Bay k is finished: the bay module, its roller door (shut), a light inside; the lot opens.
func _finish(k: int) -> void:
	var b: Dictionary = bays[k]
	b.built = true
	b.build_left = 0.0
	if b.module == null:
		b.module = UnitKit.make("station_bay", game.make_mat(Color(0.8, 0.08, 0.06)))
		b.module.position = bay_center(k)
		add_child(b.module)
	b.module.scale = Vector3.ONE
	if b.site:
		b.site.queue_free()
		b.site = null
	var door := UnitKit.make("roller_door", game.make_mat(Color.WHITE))
	door.position = bay_center(k) + Vector3(DOOR_X, DOOR_TOP, 0)
	add_child(door)
	b.door = door
	b.open = 0.0
	_pose_door(k)
	var inside := OmniLight3D.new()
	inside.light_color = Color(1.0, 0.9, 0.7)
	inside.omni_range = 3.0
	inside.position = bay_center(k) + Vector3(-0.5, 1.2, 0)
	add_child(inside)
	game.daylight.add_night_light(inside, 1.6)
	b.light = inside
	grid.open_bay(k)
	_update_annex()


## The second office storey goes up once bays 3 and 4 both stand.
func _update_annex() -> void:
	if annex != null or bays.size() < 4 or not bays[2].built or not bays[3].built:
		return
	annex = UnitKit.make("station_office", game.make_mat(Color(0.8, 0.08, 0.06)))
	annex.position = (bay_center(2) + bay_center(3)) * 0.5
	add_child(annex)


## Keep bay k's door up (a vehicle is about to go through, or is going through).
func want_door(k: int) -> void:
	if is_built(k):
		bays[k].hold = D.DOOR_HOLD


## Bay k's door is all the way up.
func door_open(k: int) -> bool:
	return is_built(k) and float(bays[k].open) >= 1.0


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
				b.module.scale = Vector3(1, maxf(0.05, 1.0 - float(b.build_left) / D.BAY_BUILD_TIME), 1)
			if float(b.build_left) <= 0.0:
				_finish(k)
				done.append(k)
			continue
		if not b.built:
			continue
		b.hold = maxf(0.0, float(b.hold) - dt)
		var want := 1.0 if float(b.hold) > 0.0 else 0.0
		var before: float = b.open
		b.open = move_toward(float(b.open), want, dt / D.DOOR_TIME)
		if b.open != before:
			_pose_door(k)
	return done


## Rolled up: the panel shrinks into its box at the top of the opening.
func _pose_door(k: int) -> void:
	var b: Dictionary = bays[k]
	if b.door == null:
		return
	(b.door as Node3D).scale = Vector3(1, lerpf(1.0, DOOR_ROLLED, float(b.open)), 1)
