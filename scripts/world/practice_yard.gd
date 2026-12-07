extends Node3D
## The fire station's practice yard (the '=' tiles in front of the bays, see fire_grid.gd).
## Now and then (by day, at random: every bay waits D.DRILL_GAP_MIN..MAX seconds between
## drills) a two-person hose team (the attack_crew model) comes out of a bay whose vehicle
## is home: its gate goes up, the team walks out onto the yard, sets out its gear and
## drills for D.DRILL_SECS_MIN..MAX, then packs the gear away and walks back in. The gate
## stays up the whole time a team is outside. At most MAX_DRILLS teams are out at once.
## Exercises (picked at random, never two of a kind at once): cone slalom with the line,
## hosing the yard down, running a hose out and rolling it back up, raising and lowering
## a ladder, dragging a rescue dummy.
## Called out mid-drill: the door goes up at once, but the vehicle waits in the bay
## (crew_out(), checked in mobile_unit._door_ready) until its team has walked back in.
## Drill meter (0..1): rises while any team drills (full after D.DRILL_TIME seconds of
## drilling), sinks while every vehicle is out (empty after D.DRILL_FADE). Hose crews and
## engine crews lay and charge their hose up to D.DRILL_BONUS faster (hose_speed_mult()).
## A star over the drilling team shows it (only while someone drills): an outline that
## fills with gold from the middle out; full, it glows and spins.
## Nothing here stands in the vehicles' way: drills happen on the lane of a bay whose
## vehicle is in, and that vehicle does not move until the team is back.

const D = preload("res://scripts/core/game_data.gd")
const UnitKit = preload("res://scripts/world/unit_kit.gd")

const CONES := 3
const WASH_SECS := 6.0  # one sweep of the hose, then turn round
const MAX_DRILLS := 2
enum Ex { SLALOM, HOSE_DOWN, HOSE_ROLL, LADDER, DUMMY }
const EX_COUNT := 5

var game: Node
var grid
var drill := 0.0
var drills := {}  # bay -> {node, crew: [Node3D], kind (Ex), t, left, out, back, a, b, door, gear}
var wait := {}    # bay -> seconds until its next drill
var rng := RandomNumberGenerator.new()
var star: Node3D
var _star_fill: MeshInstance3D
var _star_gold: StandardMaterial3D
var _star_frame: StandardMaterial3D
var _star_shown := 0.0  # 0..1, fades in and out with the drills


func setup(g: Node) -> void:
	game = g
	grid = g.grid
	drill = 0.0
	rng.seed = hash(int(g.city_seed)) ^ 0xd1
	if grid.yard_set.is_empty():
		return
	_build_star()


## Called every step (main._tick_station): the drill meter, and drills on or off per bay.
func advance(dt: float) -> void:
	if grid == null or grid.yard_set.is_empty():
		return
	var home := 0
	var drilling := 0
	var day: bool = game.daylight == null or game.daylight.night < 0.5
	for k in grid.station_bays.size():
		var v: Node3D = game.bay_vehicle(k)
		var in_bay: bool = v != null and v.at_home and game.station != null and game.station.is_built(k)
		if in_bay:
			home += 1
		if drills.has(k):
			var d: Dictionary = drills[k]
			if game.station:
				game.station.want_door(k)  # the gate stays up while the team is outside
			if d.out:
				if not in_bay or not day:
					_call_back(k)
			elif not d.back:
				d.left = float(d.left) - dt
				if d.left <= 0.0 or not in_bay or not day:
					_call_back(k)
				else:
					drilling += 1
		elif in_bay and day:
			if not wait.has(k):
				wait[k] = _gap() * 0.5
			wait[k] = float(wait[k]) - dt
			if wait[k] <= 0.0:
				if drills.size() >= MAX_DRILLS:
					wait[k] = rng.randf_range(8.0, 20.0)  # yard busy: try again soon
				else:
					start_drill(k)
					wait[k] = _gap()
	if drilling > 0:
		drill = minf(drill + dt / D.DRILL_TIME, 1.0)
	elif home == 0:
		drill = maxf(drill - dt / D.DRILL_FADE, 0.0)
	for k in drills.keys():
		_animate(drills[k], dt)
	_update_star(dt)


func _gap() -> float:
	return rng.randf_range(D.DRILL_GAP_MIN, D.DRILL_GAP_MAX)


## Bay k's drill team is out on the yard (its vehicle must wait for them).
func crew_out(k: int) -> bool:
	return drills.has(k)


## The vehicle needs its crew: pack up and walk back in (the door is going up).
func recall(k: int) -> void:
	if drills.has(k) and not drills[k].back:
		_call_back(k)


func _call_back(k: int) -> void:
	var d: Dictionary = drills[k]
	d.back = true
	d.out = false
	for n in (d.node as Node3D).get_children():
		if not (n in d.crew):
			n.visible = false  # cones and hose packed away
	if game.station:
		game.station.want_door(k)


## Hose laying and charging speed factor from the drill meter.
func hose_speed_mult() -> float:
	return 1.0 + D.DRILL_BONUS * drill


func trained() -> bool:
	return drill >= 1.0


## Send bay k's team out to drill now; kind is an Ex, or -1 for a random one that no
## other team is doing (also used by tests).
func start_drill(k: int, kind := -1) -> void:
	var tiles: Array[Vector2i] = grid.bay_yard(k)
	if tiles.is_empty() or drills.has(k):
		return
	if kind < 0:
		var busy := {}
		for o in drills.values():
			busy[o.kind] = true
		var free: Array[int] = []
		for e in EX_COUNT:
			if not busy.has(e):
				free.append(e)
		kind = free[rng.randi() % free.size()]
	var a: Vector3 = game.cell_to_world(tiles[0])
	var b: Vector3 = game.cell_to_world(tiles[tiles.size() - 1])
	var node := Node3D.new()
	node.name = "Drill%d" % k
	add_child(node)
	var bt: Array[Vector2i] = grid.bay_tiles(k)
	var door: Vector3 = game.cell_to_world(bt[bt.size() - 1]) + Vector3(game.TILE * 0.5, 0, 0)
	var d := {"node": node, "crew": [], "kind": kind, "t": 0.0, "a": a, "b": b, "door": door,
		"left": rng.randf_range(D.DRILL_SECS_MIN, D.DRILL_SECS_MAX), "back": false, "bay": k,
		"out": true, "gear": {}}  # out: walking out of the bay (once the gate is up) to their spot
	# The ladder needs free hands: the same pair without the hose line.
	var model := "drill_crew" if kind == Ex.LADDER else "attack_crew"
	var team := UnitKit.make_rigged(model, game.make_mat(D.AGENT_COLORS[D.Agent.WATER]))
	node.add_child(team)
	(d.crew as Array).append(team)
	match kind:
		Ex.SLALOM:
			for i in CONES:
				_cone(node, a.lerp(b, (i + 0.5) / CONES))
		Ex.HOSE_DOWN:
			var hose := _hose(node)
			hose.scale.x = a.distance_to(b) + game.TILE * 0.5
			hose.position = (a + b) * 0.5 + Vector3(-game.TILE * 0.25, 0.02, 0.0)
			team.add_child(_spray())
		Ex.HOSE_ROLL:
			d.gear.hose = _hose(node)
			_cone(node, b + Vector3(game.TILE * 0.3, 0, 0))  # the turning mark
		Ex.LADDER:
			d.gear.ladder = _ladder(node, a.lerp(b, 0.15))
		Ex.DUMMY:
			d.gear.dummy = _dummy(node)
	drills[k] = d
	# They start just inside the gate, gear still stowed.
	for n in node.get_children():
		n.visible = false
	team.position = door - Vector3(game.TILE * 0.3, 0, 0)
	if game.station:
		game.station.want_door(k)


func _stop(k: int) -> void:
	var d: Dictionary = drills[k]
	(d.node as Node3D).queue_free()
	drills.erase(k)


# --- gear ----------------------------------------------------------------------------

func _cyl(parent: Node3D, r_top: float, r_bot: float, h: float, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = 10
	cm.rings = 0
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _cone(node: Node3D, p: Vector3) -> void:
	_cyl(node, 0.01, 0.11, 0.3, p + Vector3(0, 0.15, 0), game.make_mat(Color(1.0, 0.45, 0.05)))
	_cyl(node, 0.06, 0.075, 0.05, p + Vector3(0, 0.17, 0), game.make_mat(Color(0.96, 0.96, 0.94)))


## A flat hose 1 m long along X (scale.x sets the length), centred on its position.
func _hose(node: Node3D) -> MeshInstance3D:
	return _box(node, Vector3(1.0, 0.04, 0.06), Vector3.ZERO, game.make_mat(Color(0.85, 0.82, 0.7)))


func _spray() -> CPUParticles3D:
	var spray := CPUParticles3D.new()
	spray.amount = 40
	spray.lifetime = 0.6
	spray.direction = Vector3(1, 0.2, 0)
	spray.spread = 8.0
	spray.initial_velocity_min = 3.0
	spray.initial_velocity_max = 3.6
	spray.gravity = Vector3(0, -6, 0)
	spray.scale_amount_min = 0.5
	spray.scale_amount_max = 0.9
	var sm := SphereMesh.new()
	sm.radius = 0.03
	sm.height = 0.06
	sm.radial_segments = 6
	sm.rings = 3
	var wm := StandardMaterial3D.new()
	wm.albedo_color = Color(0.75, 0.88, 1.0, 0.7)
	wm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.material = wm
	spray.mesh = sm
	spray.name = "Spray"
	spray.emitting = false  # turned on once they are in place
	spray.position = Vector3(0, 0.5, -0.75)  # at the nozzle, in front of the team
	spray.rotation.y = PI * 0.5  # local +X of the particles -> the team's -Z (its front)
	return spray


## A 2.4 m ladder, its foot at `foot`, lying along +X; rotation.z raises it.
func _ladder(node: Node3D, foot: Vector3) -> Node3D:
	var lad := Node3D.new()
	lad.position = foot + Vector3(0, 0.05, 0)
	node.add_child(lad)
	var alu: Material = game.make_mat(Color(0.78, 0.8, 0.84))
	for z in [-0.2, 0.2]:
		_box(lad, Vector3(2.4, 0.05, 0.05), Vector3(1.2, 0, z), alu)
	for i in 8:
		_box(lad, Vector3(0.04, 0.04, 0.4), Vector3(0.15 + i * 0.3, 0, 0), alu)
	return lad


## The orange rescue dummy, lying on its back along X, head toward +X.
func _dummy(node: Node3D) -> Node3D:
	var dm := Node3D.new()
	node.add_child(dm)
	var orange: Material = game.make_mat(Color(1.0, 0.5, 0.1))
	var strap: Material = game.make_mat(Color(0.2, 0.2, 0.22))
	_box(dm, Vector3(0.55, 0.16, 0.34), Vector3(0, 0.09, 0), orange)
	_box(dm, Vector3(0.6, 0.12, 0.1), Vector3(-0.55, 0.07, -0.09), orange)
	_box(dm, Vector3(0.6, 0.12, 0.1), Vector3(-0.55, 0.07, 0.09), orange)
	_box(dm, Vector3(0.08, 0.17, 0.36), Vector3(0.12, 0.09, 0), strap)
	var head := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.11
	sm.height = 0.22
	head.mesh = sm
	head.material_override = orange
	head.position = Vector3(0.4, 0.1, 0)
	dm.add_child(head)
	return dm


# --- moves ---------------------------------------------------------------------------

## Where the team stands when the drill begins.
func _spot(d: Dictionary) -> Vector3:
	var a: Vector3 = d.a
	var b: Vector3 = d.b
	match int(d.kind):
		Ex.HOSE_DOWN:
			return a.lerp(b, 0.15)
		Ex.LADDER:
			return a.lerp(b, 0.15) + Vector3(0, 0, 0.45)
		Ex.DUMMY:
			return a.lerp(b, 0.1)
	return a


func _walk_to(runner: Node3D, anim: AnimationPlayer, target: Vector3, dt: float) -> bool:
	var to := target - runner.position
	to.y = 0.0
	var go: float = D.CREW_WALK_SPEED * game.TILE * 0.6 * dt  # a brisk walk
	if to.length() <= maxf(go, 0.05):
		runner.position = Vector3(target.x, runner.position.y, target.z)
		return true
	runner.position += to.normalized() * go
	runner.basis = Basis.looking_at(to.normalized(), Vector3.UP)
	_play(anim, "walk", 1.2)
	return false


func _play(anim: AnimationPlayer, name: String, speed: float) -> void:
	if anim.current_animation != name:
		anim.play(name)
	anim.speed_scale = speed


func _animate(d: Dictionary, dt: float) -> void:
	d.t = float(d.t) + dt
	var runner: Node3D = d.crew[0]
	var anim: AnimationPlayer = runner.get_node("Anim")
	if d.out:
		# Out through the gate (once it is up) to where the drill starts.
		if game.station and not game.station.door_open(int(d.bay)):
			return
		runner.visible = true
		if not _walk_to(runner, anim, _spot(d), dt):
			return
		d.out = false
		d.t = 0.0
		for n in (d.node as Node3D).get_children():
			n.visible = true  # gear set out
		var jet: Node = runner.get_node_or_null("Spray")
		if jet:
			jet.emitting = true
	if d.back:
		# Walking back in through the gate; inside, they are on board.
		var spray: Node = runner.get_node_or_null("Spray")
		if spray:
			spray.emitting = false
		if _walk_to(runner, anim, d.door, dt):
			_stop(int(d.bay))
		return
	var a: Vector3 = d.a
	var b: Vector3 = d.b
	var t: float = d.t
	var along := Vector3(b.x - a.x, 0, 0).normalized()
	match int(d.kind):
		Ex.SLALOM:
			# Weaving between the cones, out and back.
			var s := fmod(t, 6.0) / 6.0
			var u := s * 2.0 if s < 0.5 else (1.0 - s) * 2.0
			var weave := sin(u * PI * CONES * 2.0) * 0.28
			runner.position = a.lerp(b, u) + Vector3(0, 0, weave)
			var dir := along * (1.0 if s < 0.5 else -1.0)
			dir.z = cos(u * PI * CONES * 2.0) * 0.6
			runner.basis = Basis.looking_at(dir.normalized(), Vector3.UP)
			_play(anim, "walk", 1.6)
		Ex.HOSE_DOWN:
			# Walking slowly along the lane, sweeping the jet over the concrete.
			var s := fmod(t, WASH_SECS * 2.0) / WASH_SECS
			var u := s if s < 1.0 else 2.0 - s
			runner.position = a.lerp(b, 0.15 + 0.6 * u)
			runner.basis = Basis.looking_at(Vector3(0, 0, 1), Vector3.UP)
			runner.rotate_y(sin(t * 1.5) * 0.6)
			_play(anim, "walk", 0.35)
		Ex.HOSE_ROLL:
			# Run the line out to the cone (paying it out behind), then roll it back up.
			var s := fmod(t, 10.0) / 10.0
			var u := s * 2.0 if s < 0.5 else (1.0 - s) * 2.0
			var end: Vector3 = b + along * game.TILE * 0.25
			runner.position = a.lerp(end, u)
			runner.basis = Basis.looking_at(along if s < 0.5 else -along, Vector3.UP)
			_play(anim, "walk", 1.0 if s < 0.5 else 0.6)
			var hose: MeshInstance3D = d.gear.hose
			var start: Vector3 = a - along * game.TILE * 0.4
			var len := maxf(start.distance_to(runner.position), 0.05)
			hose.scale.x = len
			hose.position = (start + runner.position) * 0.5 + Vector3(0, 0.02, 0.0)
		Ex.LADDER:
			# Raise the ladder upright, hold, lower it, rest (8 s round).
			var s := fmod(t, 8.0)
			var up := 0.0
			if s < 2.5:
				up = smoothstep(0.0, 2.5, s)
			elif s < 4.5:
				up = 1.0
			elif s < 7.0:
				up = 1.0 - smoothstep(4.5, 7.0, s)
			var lad: Node3D = d.gear.ladder
			lad.rotation.z = up * deg_to_rad(80.0)
			runner.position = _spot(d)
			runner.basis = Basis.looking_at(Vector3(0.3, 0, -1).normalized(), Vector3.UP)
			_play(anim, "idle", 1.0)
		Ex.DUMMY:
			# Dragging the dummy along the lane by its shoulders, walking backwards.
			var s := fmod(t, 9.0) / 9.0
			var u := s * 2.0 if s < 0.5 else (1.0 - s) * 2.0
			var dir := along if s < 0.5 else -along
			runner.position = a.lerp(b, 0.1 + 0.8 * u)
			runner.basis = Basis.looking_at(-dir, Vector3.UP)  # facing the dummy
			_play(anim, "walk", -0.7)
			var dm: Node3D = d.gear.dummy
			dm.position = runner.position - dir * 0.95
			dm.basis = Basis.looking_at(Vector3(dir.z, 0, -dir.x), Vector3.UP)  # local +X (head) along dir: toward the team


# --- the star ------------------------------------------------------------------------

func _build_star() -> void:
	star = Node3D.new()
	star.name = "DrillStar"
	add_child(star)
	_star_frame = StandardMaterial3D.new()
	_star_frame.albedo_color = Color(1.0, 0.97, 0.88)
	_star_frame.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_star_frame.cull_mode = BaseMaterial3D.CULL_DISABLED
	_star_gold = StandardMaterial3D.new()
	_star_gold.albedo_color = Color(1.0, 0.8, 0.1)
	_star_gold.emission_enabled = true
	_star_gold.emission = Color(1.0, 0.75, 0.1)
	_star_gold.emission_energy_multiplier = 1.4
	_star_gold.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_star_gold.cull_mode = BaseMaterial3D.CULL_DISABLED
	var hollow := StandardMaterial3D.new()
	hollow.albedo_color = Color(0.1, 0.12, 0.2, 0.45)
	hollow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hollow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hollow.cull_mode = BaseMaterial3D.CULL_DISABLED
	var back := MeshInstance3D.new()
	back.mesh = _star_mesh(0.4, 0.0)
	back.material_override = hollow
	back.name = "Back"
	star.add_child(back)
	_star_fill = MeshInstance3D.new()
	_star_fill.mesh = _star_mesh(0.4, 0.0)
	_star_fill.material_override = _star_gold
	_star_fill.position = Vector3(0, 0, 0.01)
	_star_fill.name = "Fill"
	star.add_child(_star_fill)
	var frame := MeshInstance3D.new()
	frame.mesh = _star_mesh(0.46, 0.38)
	frame.material_override = _star_frame
	frame.position = Vector3(0, 0, 0.02)
	frame.name = "Frame"
	star.add_child(frame)
	star.visible = false


## A flat five-pointed star in the XY plane, radius r; with `hole` > 0 only its outline
## (the band between radius r and hole).
func _star_mesh(r: float, hole: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var outer: Array[Vector3] = []
	var inner: Array[Vector3] = []
	for i in 10:
		var ang := PI * 0.5 + i * TAU / 10.0
		var k := 1.0 if i % 2 == 0 else 0.45
		outer.append(Vector3(cos(ang), sin(ang), 0) * r * k)
		inner.append(Vector3(cos(ang), sin(ang), 0) * hole * k)
	for i in 10:
		var j := (i + 1) % 10
		if hole <= 0.0:
			st.add_vertex(Vector3.ZERO)
			st.add_vertex(outer[j])
			st.add_vertex(outer[i])
		else:
			st.add_vertex(inner[i])
			st.add_vertex(outer[j])
			st.add_vertex(outer[i])
			st.add_vertex(inner[i])
			st.add_vertex(inner[j])
			st.add_vertex(outer[j])
	return st.commit()


## Shown only while a team drills, over that team: the gold grows from the middle out
## as the meter fills; full, it glows bigger and spins.
func _update_star(dt := 0.0) -> void:
	if star == null:
		return
	var over: Variant = null
	for d in drills.values():
		if not d.out and not d.back:
			over = d
			break
	var want := 1.0 if over != null and game.state == game.State.PLAYING and not game.is_in_menu() else 0.0
	_star_shown = move_toward(_star_shown, want, dt * 2.5) if dt > 0.0 else want
	star.visible = _star_shown > 0.01
	if over != null:
		var at: Vector3 = (over.a + over.b) * 0.5 + Vector3(0, 2.2, 0)
		star.position = at if dt <= 0.0 or star.position == Vector3.ZERO else star.position.lerp(at, minf(dt * 3.0, 1.0))
	var f := clampf(drill, 0.0, 1.0)
	_star_fill.visible = f > 0.02
	_star_fill.scale = Vector3(f, f, 1.0)
	var size := _star_shown * (1.15 if f >= 1.0 else 1.0)
	if game.camera:
		star.global_basis = game.camera.global_basis.orthonormalized()
	star.scale = Vector3.ONE * maxf(size, 0.001)
	if f >= 1.0:
		star.rotate_object_local(Vector3.FORWARD, fmod(Time.get_ticks_msec() / 1500.0, TAU))
