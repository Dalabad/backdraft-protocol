extends Node3D
## A civilian. Mobile victims walk to the nearest exit and can be cut off.
## Trapped victims lie injured and wait for a rescue crew. Crews carry victims
## out on a stretcher and put them down at the kerb, where they wait for the
## ambulance (WAITING), get loaded (LOADING), and count as saved.
## Body: a rigged civilian (UnitKit.CIVILIANS). Walking out they walk, cough in the
## smoke and run when the fire is right next to them; trapped ones wave for help or
## lie hurt (down), and lie down on the stretcher and while waiting for the ambulance.

const D = preload("res://scripts/core/game_data.gd")
const UnitKit = preload("res://scripts/world/unit_kit.gd")

enum Kind { MOBILE, TRAPPED }
enum St { ALIVE, CARRIED, WAITING, LOADING, SAVED, LOST }
const STRETCHER_HEIGHT := 0.47  # lying on the rescue crew's stretcher

var game: Node
var kind: int = Kind.MOBILE
var st: int = St.ALIVE
var cell := Vector2i.ZERO
var path: Array[Vector2i] = []
var danger := 0.0
var carried_by: Node3D = null
var cut_off := false
var speed := 1.2  # tiles per second
var label: Label3D
var beam: MeshInstance3D          # pulsing column marking a victim who needs saving
var beam_mat: StandardMaterial3D
var marker: MeshInstance3D        # pulsing ring on the roof / ground above the victim
var body: Node3D  # rigged civilian; the shirt (accent) shows the status colour
var hurt := false  # trapped and injured: lies down instead of waving
var status_col := Color.WHITE
var shirt := Color.WHITE   # body accent colour
var shirt_glow := true     # only trapped victims wear the glowing status shirt
var scorched := false      # shirt shows the red heat warning right now
## Trapped in a crashed car: hidden inside it; a rescue crew has to cut them free for
## this many seconds before they can be lifted out.
var pinned := 0.0
## Waiting at a window this many storeys up (0: on the ground floor). From D.LADDER_STOREYS up only
## the ladder truck reaches them (PLAN.md P12 c): rescue crews leave them to it.
var storey := 0
var window := Vector3.ZERO  # world point on the window sill where they wait
var window_face := Vector3.ZERO  # outward facade direction at that window
var held := false           # stepping into or riding the ladder truck's basket: it moves them
## Waiting inside for a crew to tell them to leave (a gas leak's residents, gas_leak.gd): a mobile victim
## that stays put until this is cleared.
var stay_in := false
## Leaving by this tile first (the door a crew is at), then on to an exit; (-1, -1): straight to an exit.
var exit_via := Vector2i(-1, -1)
const RESCUED_SHIRT := Color(0.36, 0.5, 0.72)  # plain (not glowing) once a crew has them
## Everyday clothes for civilians walking out on their own (not glowing).
const CIVILIAN_SHIRTS := [Color(0.36, 0.5, 0.72), Color(0.55, 0.35, 0.3), Color(0.3, 0.45, 0.32),
	Color(0.62, 0.58, 0.48), Color(0.4, 0.4, 0.45), Color(0.6, 0.5, 0.25)]


func setup(g: Node, k: int, c: Vector2i) -> void:
	game = g
	kind = k
	cell = c
	if game.grid.bld[game.grid.idx(c)] >= 0:
		position = game.town.indoor_spot(c)  # inside the walls, never on the sidewalk strip
	else:
		position = game.cell_to_world(c) + Vector3(randf_range(-0.4, 0.4), 0, randf_range(-0.4, 0.4))
	var col := Color(0.2, 0.9, 0.4) if kind == Kind.MOBILE else Color(1.0, 0.3, 0.9)
	status_col = col
	shirt = col
	if kind == Kind.MOBILE:
		shirt = CIVILIAN_SHIRTS[randi() % CIVILIAN_SHIRTS.size()]
		shirt_glow = false
	body = UnitKit.make_rigged(UnitKit.CIVILIANS[randi() % UnitKit.CIVILIANS.size()], game.make_mat(shirt, shirt_glow))
	body.scale = Vector3.ONE * randf_range(0.92, 1.08)
	add_child(body)
	body.rotation.y = randf_range(-PI, PI)
	# Trapped: half are hurt and lie on the floor, the others wave for help.
	hurt = kind == Kind.TRAPPED and randf() < 0.5
	_animate()
	label = Label3D.new()
	label.layers = D.LABEL_LAYER  # hidden in the menu city
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.pixel_size = 0.01
	label.font_size = 48
	label.outline_size = 12
	label.position.y = 1.7
	label.modulate = col
	add_child(label)
	# Victims who need saving get a beacon that shows above roofs and through walls.
	beam_mat = StandardMaterial3D.new()
	beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam_mat.albedo_color = Color(col.r, col.g, col.b, 0.35)
	beam_mat.no_depth_test = true
	beam_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	beam = MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.05
	bm.bottom_radius = 0.18
	bm.height = 1.0
	bm.radial_segments = 8
	bm.cap_top = false
	bm.cap_bottom = false
	beam.mesh = bm
	beam.material_override = beam_mat
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.top_level = true
	add_child(beam)
	marker = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.55
	tm.outer_radius = 0.75
	tm.rings = 24
	tm.ring_segments = 4
	marker.mesh = tm
	marker.material_override = beam_mat
	marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	marker.top_level = true
	add_child(marker)
	_update_label()


## Rescued: the glowing status shirt (pink = trapped, green = walking out) has done
## its job; a plain shirt from here on, so the patient doesn't glow on the stretcher.
func _set_rescued_look() -> void:
	shirt = RESCUED_SHIRT
	shirt_glow = false
	scorched = false
	UnitKit.set_accent(body, game.make_mat(shirt))


## Pick the animation for the current state (mps: walking speed in metres per second).
func _animate(mps := 0.0) -> void:
	if held:
		return  # the ladder truck plays their walk and stand (ladder_job.gd)
	var anim := "idle"
	if st == St.CARRIED or st == St.WAITING or st == St.LOADING:
		anim = "down"
	elif st != St.ALIVE:
		return
	elif kind == Kind.TRAPPED:
		anim = "down" if hurt else "wave"
	elif cut_off:
		anim = "wave"
	elif mps > 0.0:
		var g = game.grid
		if _fire_next_to():
			anim = "run"
		elif g.intensity[g.idx(cell)] > 0.0 or (g.bld[g.idx(cell)] >= 0 and _building_burning()):
			anim = "cough"
		else:
			anim = "walk"
	if anim in ["walk", "run", "cough"]:
		UnitKit.move_anim(body, anim, mps)
	else:
		UnitKit.play(body, anim)


func _fire_next_to() -> bool:
	var g = game.grid
	for d in g.DIRS:
		var n: Vector2i = cell + d
		if g.in_bounds(n) and g.intensity[g.idx(n)] > 0.0:
			return true
	return false


func _building_burning() -> bool:
	var g = game.grid
	for t in g.building_tiles[g.bld[g.idx(cell)]]:
		if g.intensity[g.idx(t)] > 0.0:
			return true
	return false


## Stuck in a wreck: out of sight in the car until a crew has cut them free.
func pin_in_wreck(t: float) -> void:
	pinned = t
	body.visible = false
	_update_label()


## Caught inside when a gas leak goes off (gas_leak.gd): from waiting to leave to trapped, waiting for a
## rescue crew (the glowing pink shirt and the beacon, like any trapped victim).
func trap() -> void:
	stay_in = false
	exit_via = Vector2i(-1, -1)
	kind = Kind.TRAPPED
	cut_off = false
	path.clear()
	hurt = randf() < 0.5
	status_col = Color(1.0, 0.3, 0.9)
	shirt = status_col
	shirt_glow = true
	UnitKit.set_accent(body, game.make_mat(shirt, shirt_glow))
	label.modulate = status_col
	beam_mat.albedo_color = Color(status_col.r, status_col.g, status_col.b, 0.35)
	_animate()
	_update_label()


## Only the ladder truck can reach them.
func needs_ladder() -> bool:
	return storey > 0 and st == St.ALIVE


## Put this trapped person at a window `s` storeys up: they stand on the sill of tile `cell`'s
## outside wall facing `face` (a unit vector), waving.
func set_high(s: int, face: Vector3) -> void:
	storey = s
	hurt = false
	window_face = face
	var inset: float = game.town.wall_inset(cell, Vector2i(roundi(face.x), roundi(face.z)))
	window = game.cell_to_world(cell) + face * (game.TILE * 0.5 - inset - 0.12) + Vector3(0.0, (s - 1) * game.FLOOR_HEIGHT, 0.0)
	position = window
	body.rotation.y = atan2(-face.x, -face.z)  # models face -Z
	_animate()
	_update_label()


func is_active() -> bool:
	return st == St.ALIVE


## Out of the building and alive: no longer at risk of the fire spreading to them inside.
func is_out() -> bool:
	return st == St.WAITING or st == St.LOADING


func pick_up(by: Node3D) -> void:
	st = St.CARRIED
	carried_by = by
	label.text = ""
	_update_label()
	# Onto the stretcher, lying along the carry direction.
	pinned = 0.0
	body.visible = true
	_set_rescued_look()
	body.rotation = Vector3.ZERO
	body.position = Vector3.ZERO
	_animate()
	advance(0.0)


## The ambulance has them: no longer at risk, label off.
func begin_loading() -> void:
	st = St.LOADING
	_update_label()


## The crew put the victim down outside, on tile c: wait there for the ambulance.
## Laid down on tile c (at world point `at`, the sidewalk beside it, if given), lying
## along heading `yaw` (main.kerb_place: along the kerb) or at random.
func put_down(c: Vector2i, at = null, yaw = null) -> void:
	st = St.WAITING
	carried_by = null
	cell = c
	danger = 0.0
	position = at if at is Vector3 else game.cell_to_world(c) + Vector3(randf_range(-0.35, 0.35), 0, randf_range(-0.35, 0.35))
	if yaw is float:
		rotation.y = yaw
		body.rotation.y = 0.0
	else:
		rotation.y = randf_range(-PI, PI)
	_animate()
	_update_label()


func passable(c: Vector2i) -> bool:
	return game.grid.heat(c) < D.VICTIM_MAX_HEAT


func on_sim_tick() -> void:
	if st != St.ALIVE:
		return
	var b: int = game.grid.bld[game.grid.idx(cell)]
	if b >= 0 and game.grid.building_destroyed[b]:
		game.on_victim_lost(self, tr("radio.victim_lost.collapse") % game.grid.building_names[b])
		return
	if stay_in:
		path.clear()
		_update_label()
		return
	if kind == Kind.MOBILE:
		if game.grid.exit_set.has(cell):
			game.on_victim_saved(self, false)
			return
		if exit_via == cell:
			exit_via = Vector2i(-1, -1)  # out of the door: on to safety
		var goals: Dictionary = {exit_via: true} if exit_via.x >= 0 else game.grid.exit_set
		path = game.grid.bfs_path(cell, goals, passable)
		if path.is_empty() and exit_via.x >= 0:
			exit_via = Vector2i(-1, -1)  # the door is cut off: any way out
			path = game.grid.bfs_path(cell, game.grid.exit_set, passable)
		cut_off = path.is_empty()
		if not path.is_empty():
			path.remove_at(0)
	_update_label()


func needs_rescue() -> bool:
	return st == St.ALIVE and (kind == Kind.TRAPPED or cut_off)


func _update_label() -> void:
	if st == St.WAITING:
		label.text = tr("label.victim.waiting_ambulance")
		label.modulate = Color(1, 1, 1, 0.85)
	elif st != St.ALIVE:
		label.text = ""
	elif storey > 0:
		label.text = tr("label.victim.help_floor") % storey  # up high: the ladder truck's job
	elif kind == Kind.TRAPPED:
		label.text = "" if pinned > 0.0 else tr("label.victim.help")  # in a wreck: its CRASH label says it
	elif cut_off:
		label.text = tr("label.victim.cut_off")
	elif stay_in:
		label.text = tr("label.victim.help")  # waiting inside a house full of gas (gas_leak.gd)
	else:
		label.text = ""
	_place_marker()


## Label, beam and ring sit above the roof when the victim is inside a building,
## so they can be seen and right-clicked from the isometric camera.
func _place_marker() -> void:
	if beam == null or not is_inside_tree():
		return
	var show := needs_rescue() or (stay_in and st == St.ALIVE)  # (gas leak residents waiting inside too)
	beam.visible = show
	marker.visible = show
	var top := 0.0
	if game.grid.bld[game.grid.idx(cell)] >= 0:
		top = game._tile_top(game.grid.idx(cell))
	# Waiting victims are safe: small quiet label that units and vehicles can cover.
	# Alerts (HELP!, CUT OFF!) stay big and show through roofs.
	var waiting := st == St.WAITING
	label.pixel_size = 0.0045 if waiting else 0.01
	label.outline_size = 8 if waiting else 12
	label.no_depth_test = not waiting
	label.position.y = top + (1.3 if waiting else 1.7)
	if not show:
		return
	var h := top + 2.4
	beam.scale = Vector3(1, h, 1)
	beam.global_position = Vector3(global_position.x, h * 0.5, global_position.z)
	marker.global_position = Vector3(global_position.x, top + 0.08, global_position.z)


func _pulse() -> void:
	if beam == null or not beam.visible:
		return
	var p := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 1000.0 * 5.0)
	beam_mat.albedo_color.a = 0.2 + 0.35 * p
	marker.scale = Vector3.ONE * (0.85 + 0.35 * p)
	label.scale = Vector3.ONE * (1.0 + 0.15 * p)


func _process(delta: float) -> void:
	if not game.manual_step:
		advance(delta)
		_place_marker()
		_pulse()


## One simulation step. Called per frame, or directly by the test runner.
func advance(delta: float) -> void:
	if held:
		return  # the ladder truck moves them (ladder_job.gd)
	if st == St.CARRIED and is_instance_valid(carried_by):
		position = carried_by.position + Vector3(0, STRETCHER_HEIGHT, 0)
		rotation.y = carried_by.rotation.y
		return
	if (st != St.ALIVE and st != St.WAITING) or not game.is_playing():
		return
	if game.grid.heat(cell) > D.VICTIM_HARM_HEAT:
		danger += delta
		if not scorched:
			scorched = true
			UnitKit.set_accent(body, game.make_mat(Color(1, 0.2, 0.1), true))
	else:
		danger = maxf(0.0, danger - delta * 0.5)
		if scorched:
			scorched = false
			UnitKit.set_accent(body, game.make_mat(shirt, shirt_glow))
	if kind == Kind.TRAPPED and danger > 0.0 and not hurt:
		hurt = true  # the heat got them: down on the floor
	if danger > D.VICTIM_DEATH_TIME:
		game.on_victim_lost(self, tr("radio.victim_lost.fire"))
		return
	if st != St.ALIVE or kind != Kind.MOBILE or path.is_empty():
		_animate()
		return
	var next: Vector2i = path[0]
	var target: Vector3 = game.cell_to_world(next)
	var step := target - position
	if Vector2(step.x, step.z).length() > 0.01:
		body.rotation.y = atan2(-step.x, -step.z)  # models face -Z
	position = position.move_toward(target, speed * game.tile_size * delta)
	_animate(speed * game.tile_size)
	if position.distance_to(target) < 0.05:
		cell = next
		path.remove_at(0)
		if game.grid.exit_set.has(cell):
			game.on_victim_saved(self, false)
