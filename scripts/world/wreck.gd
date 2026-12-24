extends Node3D
## A car accident (see D.EXTRICATE_TIME and on): one or two smashed cars on road tiles
## near a junction. The wreck tiles are blocked (grid.blocked_set: traffic and units go
## round, only a crew sent to the wreck walks onto it). Trapped occupants sit inside
## until a rescue crew has cut them free. Fuel leaks onto the road around it
## (grid.spill_set): sparks or fire next to it light the spill, foam covers it. A leaking
## wreck catches fire itself after D.WRECK_FIRE_DELAY unless its own tiles are foamed.
## Once nobody is trapped, nothing burns and every spill is covered, a tow truck comes
## for each car (traffic.send_tow), hooks it up and takes it away; the road opens again.

const D = preload("res://scripts/core/game_data.gd")
const UnitKit = preload("res://scripts/world/unit_kit.gd")
const VictimScript = preload("res://scripts/units/victim.gd")

enum St { ACTIVE, TOWING, DONE }

var game: Node
var grid
var st: int = St.ACTIVE
var tiles: Array[Vector2i] = []
var models: Array = []        # one smashed car per tile (null once a tow truck has it)
var model_ids: Array[String] = []  # their models (D.VEHICLE_SIZE keys)
var victims: Array = []
var spills: Array[Vector2i] = []
var leak_left := -1.0         # seconds until the leaking wreck lights itself (-1: no)
var label: Label3D
var tape: Node3D = null       # cones and police tape round the scene, until a tow truck hooks up
var _spills_shown := -1       # spills drawn (the ground shader's oil pool) at the last check
var _charred := false
var _tow_calls := 0   # times tow trucks were called
var _tow_wait := 0.0
var _rng := RandomNumberGenerator.new()


## look: the first car's model and body material ({"model", "mat"}) when a car from traffic crashed.
func setup(g: Node, at: Array[Vector2i], trapped: int, leaking: bool, look := {}) -> void:
	game = g
	grid = g.grid
	tiles = at
	_rng.seed = int(grid.rng.seed) ^ (at[0].x * 7919 + at[0].y * 104729)
	var tr = game.traffic
	for k in tiles.size():
		var t: Vector2i = tiles[k]
		grid.blocked_set[t] = true
		if tr:
			tr.clear_tile(t)
		var m: MeshInstance3D
		if k == 0 and look.has("model"):
			model_ids.append(look.model)
			m = UnitKit.make(look.model, look.mat)
		else:
			model_ids.append("car_hatch" if _rng.randf() < 0.4 else "car_sedan")
			m = UnitKit.make(model_ids[k],
				game.make_mat((tr.COLORS[_rng.randi() % tr.COLORS.size()] as Color).darkened(0.15) if tr else Color.GRAY))
		add_child(m)
		m.top_level = true
		var lane: Vector2i = tr.lane_dir(t) if tr else Vector2i(1, 0)
		var yaw := atan2(-float(lane.x), -float(lane.y))  # models face -Z
		yaw += _rng.randf_range(0.35, 0.8) * (1.0 if k == 0 else -1.6) * (1.0 if _rng.randf() < 0.5 else -1.0)
		var p: Vector3 = game.cell_to_world(t)
		if tiles.size() > 1:  # nosed into each other
			var other: Vector3 = game.cell_to_world(tiles[1 - k])
			p += (other - p).normalized() * 0.35
		m.global_transform = Transform3D(Basis.from_euler(Vector3(0.0, yaw, _rng.randf_range(-0.06, 0.06))), p)
		models.append(m)
		grid.fuel[grid.idx(t)] = maxf(grid.fuel[grid.idx(t)], D.WRECK_FUEL)
	for k in trapped:
		var v: Node3D = game.spawn_victim(VictimScript.Kind.TRAPPED, tiles[k % tiles.size()])
		v.pin_in_wreck(game.train_time(D.EXTRICATE_TIME, "cutting"))
		victims.append(v)
	# Fuel on the road: the wreck tiles if it leaks, and a tile or two next to it.
	var near: Array[Vector2i] = []
	for t in tiles:
		for d in grid.DIRS:
			var n: Vector2i = t + d
			if grid.is_street(n) and not grid.blocked_set.has(n) and not grid.lot_set.has(n) and not near.has(n):
				near.append(n)
	near.shuffle()
	var wet: Array[Vector2i] = []
	if leaking:
		wet.append_array(tiles)
		leak_left = D.WRECK_FIRE_DELAY
	for k in mini(near.size(), _rng.randi_range(1, 2)):
		wet.append(near[k])
	for c in wet:
		grid.spill_set[c] = D.SPILL_FOAM
		grid.fuel[grid.idx(c)] = maxf(grid.fuel[grid.idx(c)], D.SPILL_FUEL)
		spills.append(c)
	game.visuals_dirty = true  # the pools are drawn by the ground shader
	label = Label3D.new()
	label.layers = D.LABEL_LAYER  # hidden in the menu city
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.pixel_size = 0.008
	label.font_size = 44
	label.outline_size = 12
	label.modulate = D.ACCIDENT_COLOR
	label.render_priority = 10  # stays readable over the smoke
	label.top_level = true
	add_child(label)
	label.global_position = centre() + Vector3(0, 2.6, 0)
	_update_label()
	_put_up_tape()


## Traffic cones on the corners round the wreck tiles, police tape strung between them.
func _put_up_tape() -> void:
	tape = Node3D.new()
	tape.top_level = true
	add_child(tape)
	var lo := Vector3(INF, 0, INF)
	var hi := Vector3(-INF, 0, -INF)
	for t in tiles:
		var p: Vector3 = game.cell_to_world(t)
		lo = Vector3(minf(lo.x, p.x), 0, minf(lo.z, p.z))
		hi = Vector3(maxf(hi.x, p.x), 0, maxf(hi.z, p.z))
	var m: float = game.TILE * 0.5 + 0.15
	var corners := [Vector3(lo.x - m, 0, lo.z - m), Vector3(hi.x + m, 0, lo.z - m),
		Vector3(hi.x + m, 0, hi.z + m), Vector3(lo.x - m, 0, hi.z + m)]
	var orange: Material = game.make_mat(Color(1.0, 0.42, 0.05))
	var white: Material = game.make_mat(Color(0.95, 0.95, 0.95))
	var yellow := StandardMaterial3D.new()
	yellow.albedo_color = Color(1.0, 0.85, 0.1)
	yellow.emission_enabled = true
	yellow.emission = Color(1.0, 0.85, 0.1)
	yellow.emission_energy_multiplier = 0.3
	for k in 4:
		var c: Vector3 = corners[k]
		var cone := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.02
		cm.bottom_radius = 0.12
		cm.height = 0.42
		cone.mesh = cm
		cone.material_override = orange
		cone.position = c + Vector3(0, 0.21, 0)
		tape.add_child(cone)
		var band := MeshInstance3D.new()
		var bnd := CylinderMesh.new()
		bnd.top_radius = 0.06
		bnd.bottom_radius = 0.08
		bnd.height = 0.07
		band.mesh = bnd
		band.material_override = white
		band.position = c + Vector3(0, 0.24, 0)
		tape.add_child(band)
		var n: Vector3 = corners[(k + 1) % 4]
		var strip := MeshInstance3D.new()
		var sm := BoxMesh.new()
		sm.size = Vector3(0.015, 0.06, c.distance_to(n))
		strip.mesh = sm
		strip.material_override = yellow
		strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		tape.add_child(strip)
		strip.look_at_from_position((c + n) * 0.5 + Vector3(0, 0.4, 0), n + Vector3(0, 0.4, 0), Vector3.UP)


func _take_down_tape() -> void:
	if tape != null and is_instance_valid(tape):
		tape.queue_free()
	tape = null


## Middle of the wreck (world).
func centre() -> Vector3:
	var p := Vector3.ZERO
	for t in tiles:
		p += game.cell_to_world(t)
	return p / maxf(tiles.size(), 1.0)


## Anyone still trapped (pinned or not yet picked up).
func trapped_left() -> int:
	var n := 0
	for v in victims:
		if is_instance_valid(v) and v.is_active():
			n += 1
	return n


## A spill of this accident still needs foam.
func spills_left() -> int:
	var n := 0
	for c in spills:
		if grid.spill_set.has(c):
			n += 1
	return n


func burning() -> bool:
	for c in tiles + spills:
		if grid.is_burning(c):
			return true
	return false


## Every sim tick (main.gd).
func on_sim_tick(dt: float) -> void:
	if st == St.DONE:
		return
	if leak_left > 0.0:
		var covered := true
		for t in tiles:
			if grid.spill_set.has(t):
				covered = false
		if covered:
			leak_left = -1.0
			game.callout(tr("radio.crash.foamed"), "foam", null, centre())
		else:
			leak_left -= dt
			if leak_left <= 0.0:
				leak_left = -1.0
				grid.ignite(tiles[0], D.Fire.OIL, 0.3, true, true, true)
				game.callout(tr("radio.crash.car_on_fire"), "car_fire", null, centre(), true)
				game.visuals_dirty = true
	# Sparks: anything driving through spilt fuel may light it.
	for c in spills:
		if grid.spill_set.has(c) and not grid.is_burning(c) and _vehicle_on(c) and _rng.randf() < D.SPILL_SPARK_CHANCE:
			grid.ignite(c, D.Fire.OIL, 0.3, true, true, true)
			game.callout(tr("radio.crash.spill_lit"), "fire_oil", null, c, true)
			game.visuals_dirty = true
	var left := spills_left()
	if left != _spills_shown:  # a spill was foamed or burnt off: redraw the pools
		_spills_shown = left
		game.visuals_dirty = true
	if not _charred:
		for t in tiles:
			if grid.ever_burned[grid.idx(t)] == 1:
				_char()
				break
	if st == St.ACTIVE and trapped_left() == 0 and not burning() and spills_left() == 0:
		st = St.TOWING
		game.callout(tr("radio.crash.safe"), "tow_truck", null, centre())
	if st == St.TOWING:
		if game.traffic and int(_tow_wait / D.TOW_RETRY) >= _tow_calls:  # again while none could set off
			_tow_calls += 1
			for k in tiles.size():
				if models[k] != null and not game.traffic.tow_coming(self, k):
					game.traffic.send_tow(self, k)
		_tow_wait += dt
		if _tow_wait > D.TOW_GIVE_UP:
			for k in models.size():  # no tow got through: the council clears it
				if models[k] != null:
					(models[k] as Node).queue_free()
					hook_free(k)
	_update_label()


func _vehicle_on(c: Vector2i) -> bool:
	if game.vehicle_on(c):
		return true
	return game.traffic != null and game.traffic.car_on(c)


## Tow truck `tow` has car k: it hangs off the boom behind the truck; its tile opens.
func hook(k: int, tow: Node3D) -> void:
	var m: Node3D = models[k]
	if m == null:
		return
	_take_down_tape()
	tow.hook_up(m, model_ids[k])
	hook_free(k)


func hook_free(k: int) -> void:
	models[k] = null
	grid.blocked_set.erase(tiles[k])
	for m in models:
		if m != null:
			return
	st = St.DONE
	game.incident_dir.on_accident_cleared(self)


## Tile of car k (where its tow truck has to get to).
func tile_of(k: int) -> Vector2i:
	return tiles[k]


## Burnt out: soot black.
func _char() -> void:
	_charred = true
	var soot: Material = game.make_mat(Color(0.09, 0.08, 0.08))
	for m in models:
		if m != null:
			(m as MeshInstance3D).material_override = soot


func _update_label() -> void:
	if label == null:
		return
	var lines: Array[String] = [tr("label.crash")]
	var n := trapped_left()
	if n > 0:
		lines.append(tr("label.crash.trapped") % n)
	if burning():
		lines.append(tr("label.crash.on_fire"))
	elif leak_left > 0.0:
		lines.append(tr("label.crash.leak") % int(ceil(leak_left)))
	elif spills_left() > 0:
		lines.append(tr("label.crash.spill"))
	elif st == St.TOWING:
		lines.append(tr("label.crash.tow"))
	label.text = "\n".join(lines)
