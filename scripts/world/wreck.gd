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
var victims: Array = []
var spills: Array[Vector2i] = []
var leak_left := -1.0         # seconds until the leaking wreck lights itself (-1: no)
var label: Label3D
var _spill_marks := {}        # Vector2i -> MeshInstance3D (the dark puddle)
var _charred := false
var _tows_sent := false
var _tow_wait := 0.0
var _rng := RandomNumberGenerator.new()


func setup(g: Node, at: Array[Vector2i], trapped: int, leaking: bool) -> void:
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
		var m: MeshInstance3D = UnitKit.make("car_hatch" if _rng.randf() < 0.4 else "car_sedan",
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
		v.pin_in_wreck(D.EXTRICATE_TIME)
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
		_mark_spill(c)
	label = Label3D.new()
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
			game.callout("Crew: the leaking car is foamed. No more risk of it lighting up.")
		else:
			leak_left -= dt
			if leak_left <= 0.0:
				leak_left = -1.0
				grid.ignite(tiles[0], D.Fire.OIL, 0.3, true, true, true)
				game.callout("Radio: the crashed car has caught fire! Foam it (C to switch agent).")
				game.visuals_dirty = true
	# Sparks: anything driving through spilt fuel may light it.
	for c in spills:
		if grid.spill_set.has(c) and not grid.is_burning(c) and _vehicle_on(c) and _rng.randf() < D.SPILL_SPARK_CHANCE:
			grid.ignite(c, D.Fire.OIL, 0.3, true, true, true)
			game.callout("Radio: a spark lit the fuel spill at the crash!")
			game.visuals_dirty = true
	for c in _spill_marks.keys():
		if not grid.spill_set.has(c):
			(_spill_marks[c] as Node).queue_free()
			_spill_marks.erase(c)
	if not _charred:
		for t in tiles:
			if grid.ever_burned[grid.idx(t)] == 1:
				_char()
				break
	if st == St.ACTIVE and trapped_left() == 0 and not burning() and spills_left() == 0:
		st = St.TOWING
		game.callout("Crash scene safe. Tow trucks on their way to clear the road.")
	if st == St.TOWING:
		if not _tows_sent and game.traffic:
			_tows_sent = true
			for k in tiles.size():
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
	m.top_level = false
	m.get_parent().remove_child(m)
	tow.add_child(m)
	m.transform = Transform3D(Basis.from_euler(Vector3(0.22, 0.0, 0.0)), Vector3(0, 0.12, 1.95))
	hook_free(k)


func hook_free(k: int) -> void:
	models[k] = null
	grid.blocked_set.erase(tiles[k])
	for m in models:
		if m != null:
			return
	st = St.DONE
	game.on_accident_cleared(self)


## Tile of car k (where its tow truck has to get to).
func tile_of(k: int) -> Vector2i:
	return tiles[k]


func _mark_spill(c: Vector2i) -> void:
	var mi := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = _rng.randf_range(0.55, 0.85)
	disc.bottom_radius = disc.top_radius
	disc.height = 0.01
	disc.radial_segments = 18
	mi.mesh = disc
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.05, 0.05, 0.07, 0.85)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.metallic = 0.6
	mat.roughness = 0.05  # oily sheen
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.top_level = true
	add_child(mi)
	mi.global_position = game.cell_to_world(c) + Vector3(_rng.randf_range(-0.3, 0.3), 0.025, _rng.randf_range(-0.3, 0.3))
	mi.scale = Vector3(1.0, 1.0, _rng.randf_range(0.6, 1.0))
	_spill_marks[c] = mi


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
	var lines: Array[String] = ["CRASH"]
	var n := trapped_left()
	if n > 0:
		lines.append("%d trapped" % n)
	if burning():
		lines.append("on fire")
	elif leak_left > 0.0:
		lines.append("fuel leak %ds" % int(ceil(leak_left)))
	elif spills_left() > 0:
		lines.append("fuel spill: foam")
	elif st == St.TOWING:
		lines.append("tow on the way")
	label.text = "\n".join(lines)
