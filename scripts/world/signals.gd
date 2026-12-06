extends Node3D
## Traffic lights at the busiest junctions (the D.SIGNAL_JUNCTIONS nearest the middle of
## the map). Each junction lets one axis go at a time: east-west green, all red, north-
## south green, all red (D.SIGNAL_CYCLE). Ambient cars wait at a red light before they
## enter the junction; fire service vehicles do too unless their beacons are on.
## One pole per lane coming in, at the kerb on the driver's right before the junction,
## showing that lane's light.

const D = preload("res://scripts/core/game_data.gd")

var game: Node
var grid
## {tiles: Array[Vector2i], centre: Vector3, t: float, heads: [{red, green, horizontal}]}
var junctions: Array = []
var at := {}  # junction tile -> index into junctions
var approach := {}  # lane tile just before a junction (the zebra) -> [junction index, horizontal]
var _mats := {}


func setup(g: Node) -> void:
	game = g
	grid = g.grid
	var seen := {}
	var groups: Array = []
	for i in grid.mat.size():
		var c: Vector2i = grid.cell_of(i)
		if seen.has(c) or not _is_junction(c):
			continue
		var tiles: Array[Vector2i] = []
		var q: Array[Vector2i] = [c]
		seen[c] = true
		while not q.is_empty():
			var t: Vector2i = q.pop_back()
			tiles.append(t)
			for d in grid.DIRS:
				var n: Vector2i = t + d
				if grid.in_bounds(n) and not seen.has(n) and _is_junction(n):
					seen[n] = true
					q.append(n)
		var centre := Vector3.ZERO
		for t in tiles:
			centre += game.cell_to_world(t)
		groups.append({"tiles": tiles, "centre": centre / tiles.size()})
	var mid: Vector3 = game.cell_to_world(Vector2i(grid.w / 2, grid.h / 2))
	groups.sort_custom(func(a, b): return (a.centre as Vector3).distance_to(mid) < (b.centre as Vector3).distance_to(mid))
	for k in mini(D.SIGNAL_JUNCTIONS, groups.size()):
		var j: Dictionary = groups[k]
		if (j.tiles as Array).size() < 4:
			continue  # only proper crossroads
		j.t = k * 2.3
		j.heads = []
		junctions.append(j)
		for t in j.tiles:
			at[t] = junctions.size() - 1
		_build_poles(j)
		_pose(j)


func _is_junction(c: Vector2i) -> bool:
	return grid.is_street(c) and not grid.lot_set.has(c) and grid.lane_x[c.y] != 0 and grid.lane_y[c.x] != 0


## Traffic along this axis may go into junction j now.
func green(j: Dictionary, horizontal: bool) -> bool:
	var t := fmod(float(j.t), D.SIGNAL_CYCLE)
	var half := D.SIGNAL_CYCLE * 0.5
	var g := half - D.SIGNAL_ALL_RED
	return t < g if horizontal else (t >= half and t < half + g)


## Moving from tile `from` into tile `to` runs a red light. The stop line is before the
## zebra in front of the junction, so waiting cars leave the crossing free for walkers;
## a car already on the zebra when it turns red waits there.
func red_for(from: Vector2i, to: Vector2i) -> bool:
	if at.has(to) and not at.has(from):
		return not green(junctions[at[to]], to.x != from.x)
	if approach.has(to) and not approach.has(from) and not at.has(from):
		var a: Array = approach[to]
		return not green(junctions[a[0]], a[1])
	return false


func advance(dt: float) -> void:
	for j in junctions:
		var was_h := green(j, true)
		var was_v := green(j, false)
		j.t = float(j.t) + dt
		if green(j, true) != was_h or green(j, false) != was_v:
			_pose(j)


func _process(delta: float) -> void:
	if game != null and not game.manual_step and game.is_playing():
		advance(delta)


func _mat(name: String, col: Color, on: bool) -> Material:
	var key := "%s%s" % [name, on]
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = col if on else col.darkened(0.8)
		if on:
			m.emission_enabled = true
			m.emission = col
			m.emission_energy_multiplier = 4.0
		_mats[key] = m
	return _mats[key]


## One light per lane coming into junction j: on a pole at the kerb on the driver's
## right, at the stop line before the zebra, so each driver's light is the one beside them.
func _build_poles(j: Dictionary) -> void:
	var dark: Material = game.make_mat(Color(0.15, 0.15, 0.17))
	var half: float = game.TILE * 0.5
	for t: Vector2i in j.tiles:
		for d: Vector2i in grid.DIRS:
			var a: Vector2i = t - d  # the approach tile, driving in along d
			if not grid.in_bounds(a) or at.has(a) or not grid.is_street(a) or game.traffic.lane_dir(a) != d:
				continue
			approach[a] = [junctions.find(j), d.x != 0]
			var fwd := Vector3(d.x, 0, d.y)
			var right := Vector3(-d.y, 0, d.x)  # keep right: the kerb side of the lane
			var base: Vector3 = game.cell_to_world(a) + right * (half + 0.45) - fwd * (half - 0.15)  # at the stop line
			var pole := MeshInstance3D.new()
			var pm := BoxMesh.new()
			pm.size = Vector3(0.07, 1.6, 0.07)
			pole.mesh = pm
			pole.material_override = dark
			pole.position = base + Vector3(0, 0.8, 0)
			add_child(pole)
			var box := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(0.16, 0.36, 0.16)
			box.mesh = bm
			box.material_override = dark
			box.position = base + Vector3(0, 1.7, 0)
			add_child(box)
			var head := {"horizontal": d.x != 0}
			for name in ["red", "green"]:
				var lamp := MeshInstance3D.new()
				var lm := SphereMesh.new()
				lm.radius = 0.06
				lm.height = 0.12
				lamp.mesh = lm
				# Faces the oncoming driver (toward -fwd), poking out of the box.
				lamp.position = base + Vector3(0, 1.79 if name == "red" else 1.61, 0) - fwd * 0.07
				add_child(lamp)
				head[name] = lamp
			(j.heads as Array).append(head)


func _pose(j: Dictionary) -> void:
	for h in j.heads:
		var go := green(j, h.horizontal)
		(h.red as MeshInstance3D).material_override = _mat("red", Color(1.0, 0.12, 0.08), not go)
		(h.green as MeshInstance3D).material_override = _mat("green", Color(0.15, 1.0, 0.35), go)
