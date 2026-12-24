extends Node3D
## Every crossroads gets one of four kinds, picked from where it lies (plan()):
##   LIGHTS    the D.SIGNAL_JUNCTIONS nearest the middle of the map. One axis goes at a
##             time: east-west green, all red, north-south green, all red (D.SIGNAL_CYCLE).
##             Zebra crossings on every arm; cars wait before the zebra. Walkers cross
##             while the cars over their zebra have red (walk(); a red / green man light).
##   GIVE_WAY  any other junction on a main road (the road row / column through the
##             middle): the side road waits for a gap; the main road drives on.
##   STOP      junctions among apartment blocks: every car stops at the line
##             (D.STOP_WAIT), then goes when the junction is clear.
##   QUIET     junctions with only houses around: no signs, cars just slow down.
## A junction at either end of a one-way street gets no signs on the road it meets:
## where the one-way street ends, its traffic gives way (GIVE_WAY, the one-way arm
## only); where it starts, QUIET.
## Fire service vehicles obey all of them unless their beacons are on. Nobody waits
## longer than D.JUNCTION_MAX_WAIT for a gap. Lights and signs stand on a pole at the
## kerb on the driver's right, before the junction.

const D = preload("res://scripts/core/game_data.gd")

enum Kind { LIGHTS, GIVE_WAY, STOP, QUIET }

## Sign plates and the white pictures on them (one-way, no entry): a picture is a thin
## piece of its own, clear of the plate, so the two never fight over the same depth
## (that flickered as the camera turned).
const SIGN_PLATE := 0.03
const SIGN_DECAL := 0.004
const SIGN_DECAL_GAP := 0.008
## Two signs closer than this (m) go on one pole, the second this much lower.
const SIGN_SHARE_DIST := 0.8
const SIGN_STACK := 0.62  # two plates (up to 0.29 + 0.23 m from their centres) never touch
## Sign plates stand this far in front of their pole's centre (pole half 0.03 + plate half).
const SIGN_OFF := 0.03 + SIGN_PLATE * 0.5 + 0.005
## Light and sign poles stand this far behind the kerb (m): at the outer edge of the
## sidewalk, so people walking along its middle (D.SIDEWALK_W / 2 in) pass them by
## instead of walking into them (they stood in the walk line at 0.45 m).
const POLE_IN := 0.15
## Signs on poles of their own keep at least this far apart (m).
const SIGN_CLEAR := 1.3

var game: Node
var grid
## Every crossroads: {tiles: Array[Vector2i], centre: Vector3, kind: Kind, main_h: bool
## (GIVE_WAY: the east-west road has priority; see yields()), minor: {lane tile: true}
## (GIVE_WAY at a one-way street's end: only these arms give way), entries: Array[[tile, dir]]}
var groups: Array = []
var group_at := {}  # junction tile -> index into groups
var entry_at := {}  # lane tile just before a junction, driving into it -> index into groups
## Traffic lights: {tiles, centre, t: float, heads: [{red, green, horizontal}]}
var junctions: Array = []
var at := {}  # junction tile -> index into junctions
var approach := {}  # lane tile just before a lit junction (the zebra) -> [junction index, horizontal]
## Road paint, read by main._paint_road: zebra tiles, and per road tile a Vector4 of its
## edges (shader order = grid.DIRS): 1 stop line, 2 give-way triangles.
var zebra_at := {}
var stop_edges := {}
var _mats := {}
var _row_lane := PackedInt32Array()  # per row (column): its two-way lane direction if a main road runs there
var _col_lane := PackedInt32Array()


## Work out every junction's kind and its road paint (before the ground is built).
func plan(g: Node) -> void:
	game = g
	grid = g.grid
	var seen := {}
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
		var centre := Vector2.ZERO
		for t in tiles:
			centre += Vector2(t)
		groups.append({"tiles": tiles, "centre": centre / tiles.size(), "kind": Kind.QUIET, "main_h": true, "entries": []})
	var mid: Vector2 = grid.middle()
	var by_mid: Array = range(groups.size())
	by_mid.sort_custom(func(a, b): return (groups[a].centre as Vector2).distance_to(mid) < (groups[b].centre as Vector2).distance_to(mid))
	# Main roads: the road row and the road column nearest the middle.
	var main_row := -1
	var main_col := -1
	_row_lane.resize(grid.h)
	_col_lane.resize(grid.w)
	for y in grid.h:
		_row_lane[y] = _main_lane(func(k: int) -> Vector2i: return Vector2i(k, y), grid.w, true)
		if _row_lane[y] != 0 and (main_row < 0 or absf(y - mid.y) < absf(main_row - mid.y)):
			main_row = y
	for x in grid.w:
		_col_lane[x] = _main_lane(func(k: int) -> Vector2i: return Vector2i(x, k), grid.h, false)
		if _col_lane[x] != 0 and (main_col < 0 or absf(x - mid.x) < absf(main_col - mid.x)):
			main_col = x
	var lights := 0
	for k in by_mid:
		var j: Dictionary = groups[k]
		var on_row := false
		var on_col := false
		for t: Vector2i in j.tiles:
			on_row = on_row or absi(t.y - main_row) <= 1 and _row_lane[t.y] != 0 and _same_road_y(t.y, main_row)
			on_col = on_col or absi(t.x - main_col) <= 1 and _col_lane[t.x] != 0 and _same_road_x(t.x, main_col)
		var out_of_one_way := _one_way_arms(j)
		if (j.tiles as Array).any(func(t: Vector2i) -> bool: return grid.DIRS.any(func(d: Vector2i) -> bool: return grid.track_set.has(t + d))):
			j.kind = Kind.QUIET  # a field path joins the road: no signs
		elif _by_station(j):
			# In front of the fire station: no lights, zebras or signs. Vehicles cross the
			# road there to turn and back into their bays (mobile_unit.home_route).
			j.kind = Kind.QUIET
		elif _touches_one_way(j):
			# A one-way street's end: no signs on the crossing road. Traffic coming out of
			# the one-way street gives way; where it starts, nothing (its blue sign says it).
			if out_of_one_way.is_empty():
				j.kind = Kind.QUIET
			else:
				j.kind = Kind.GIVE_WAY
				j.minor = out_of_one_way
		elif _arms(j).size() < 3:
			j.kind = Kind.QUIET  # a bend
		elif lights < D.SIGNAL_JUNCTIONS and (j.tiles as Array).size() >= 4:
			j.kind = Kind.LIGHTS
			lights += 1
		elif on_row != on_col:
			j.kind = Kind.GIVE_WAY
			j.main_h = on_row
		elif on_row and on_col:
			j.kind = Kind.STOP  # (both main roads but no lights left: never on the stock maps)
		elif main_row < 0 and main_col < 0 and _arms(j).size() == 3:
			# No street runs the whole map: at a T the street that ends gives way.
			j.kind = Kind.GIVE_WAY
			j.main_h = _arms(j).has(Vector2i(1, 0)) and _arms(j).has(Vector2i(-1, 0))
		elif _busy_corners(j) >= 2:
			j.kind = Kind.STOP
		else:
			j.kind = Kind.QUIET
	for k in groups.size():
		var j: Dictionary = groups[k]
		for t: Vector2i in j.tiles:
			group_at[t] = k
	for e in ring_entries():  # give-way line where traffic drives onto a roundabout
		_edge(e[0], grid.DIRS.find(e[1]), 2.0)
	for k in groups.size():
		var j: Dictionary = groups[k]
		for t: Vector2i in j.tiles:
			for di in grid.DIRS.size():
				var d: Vector2i = grid.DIRS[di]
				var a: Vector2i = t - d  # driving in along d
				if not grid.in_bounds(a) or group_at.has(a) or not grid.is_street(a) or lane_dir(a) != d:
					continue
				(j.entries as Array).append([a, d])
				entry_at[a] = k
				match j.kind:
					Kind.LIGHTS:
						# The car waits on the tile behind the zebra: its line is at the
						# front of that tile, a little before the zebra.
						if grid.in_bounds(a - d) and grid.is_street(a - d):
							_edge(a - d, di, 1.0)
					Kind.STOP:
						_edge(a, di, 1.0)
					Kind.GIVE_WAY:
						if yields(j, a, d):
							_edge(a, di, 2.0)
		if j.kind == Kind.LIGHTS:
			for t: Vector2i in j.tiles:
				for d in grid.DIRS:
					var a: Vector2i = t - d
					if grid.in_bounds(a) and not group_at.has(a) and grid.crossing(a) != 0:
						zebra_at[a] = true


## Build the lights and signs (after plan(), once traffic is set up).
func setup(g: Node) -> void:
	if groups.is_empty() and game == null:
		plan(g)
	var k := 0
	for j in groups:
		if j.kind == Kind.LIGHTS:
			j.t = k * 2.3
			k += 1
			j.heads = []
			junctions.append(j)
			for t in j.tiles:
				at[t] = junctions.size() - 1
			_build_poles(j)
			_pose(j)
		else:
			_build_signs(j)
	_build_one_way_signs()
	_build_dead_end_signs()
	_build_roundabout_signs()
	_build_islands()
	_share_poles()


## At give-way junction j, traffic driving in from lane tile a along d gives way: the
## side road (not along main_h), or, where a one-way street ends, the one-way street.
func yields(j: Dictionary, a: Vector2i, d: Vector2i) -> bool:
	if j.has("minor"):
		return (j.minor as Dictionary).has(a)
	return (d.x != 0) != j.main_h


## The directions in which streets leave junction j: {direction: true}.
func _arms(j: Dictionary) -> Dictionary:
	var out := {}
	for t: Vector2i in j.tiles:
		for d in grid.DIRS:
			if grid.is_street(t + d) and not _is_junction(t + d):
				out[d] = true
	return out


## Junction j is at an end of a one-way street.
func _touches_one_way(j: Dictionary) -> bool:
	for t: Vector2i in j.tiles:
		for d in grid.DIRS:
			if grid.one_way.has(t + d):
				return true
	return false


## The lane tiles of one-way streets that drive into junction j: {tile: true}.
func _one_way_arms(j: Dictionary) -> Dictionary:
	var out := {}
	for t: Vector2i in j.tiles:
		for d in grid.DIRS:
			var a: Vector2i = t - d
			if grid.one_way.has(a) and grid.one_way[a] == d:
				out[a] = true
	return out


## Junction j is next to the fire station: a tile of it within two tiles of the station,
## its practice yard, or the road in front of a bay and across from it.
func _by_station(j: Dictionary) -> bool:
	var near := {}
	for k in grid.station_bays.size():
		near[grid.bay_mouth(k)] = true
		var tt: Vector2i = grid.bay_turn(k)
		if tt.x >= 0:
			near[tt] = true
	for t: Vector2i in j.tiles:
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				var c := t + Vector2i(dx, dy)
				if near.has(c) or grid.station_set.has(c) or grid.yard_set.has(c):
					return true
	return false


func _is_junction(c: Vector2i) -> bool:
	return grid.is_street(c) and grid.is_junction(c)


## A main road runs the whole map: the two-way lane direction along a row (column) when
## most of it is road, else 0. at.call(k) is the k-th tile along it.
func _main_lane(at: Callable, n: int, along_x: bool) -> int:
	var lanes := 0
	var dir := 0
	for k in n:
		var c: Vector2i = at.call(k)
		var v: int = grid.lane_h(c) if along_x else grid.lane_v(c)
		if v != 0:
			lanes += 1
			if dir == 0 and not grid.one_way.has(c):
				dir = v
	return dir if lanes * 4 >= n * 3 else 0


## Rows y and r belong to the same two-lane road.
func _same_road_y(y: int, r: int) -> bool:
	return y == r or (y == r + 1 and _row_lane[r] < 0) or (y == r - 1 and _row_lane[r] > 0)


func _same_road_x(x: int, r: int) -> bool:
	return x == r or (x == r + 1 and _col_lane[r] > 0) or (x == r - 1 and _col_lane[r] < 0)


## Corners of junction j (the four blocks diagonal to it) with an apartment block on
## them, counted within a few tiles.
func _busy_corners(j: Dictionary) -> int:
	var c: Vector2 = j.centre
	var n_busy := 0
	for q in [Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(1, 1)]:
		var found := false
		for r in range(1, 6):
			for s2 in range(1, 6):
				var n := Vector2i(roundi(c.x + q.x * (r + 0.5)), roundi(c.y + q.y * (s2 + 0.5)))
				if not grid.in_bounds(n):
					continue
				var b: int = grid.bld[grid.idx(n)]
				if b >= 0 and not grid.building_is_house[b] and not grid.garage_set.has(n):
					found = true
		if found:
			n_busy += 1
	return n_busy


func _edge(c: Vector2i, k: int, v: float) -> void:
	var e: Vector4 = stop_edges.get(c, Vector4.ZERO)
	e[k] = v
	stop_edges[c] = e


## The way the lane on road tile c runs.
func lane_dir(c: Vector2i) -> Vector2i:
	return grid.lane_dir(c)


## Lane tile a, driving along d, runs along the kerb (on the driver's right): poles and
## signs stand there. On a one-way street the other lane has the road on its right.
func _at_kerb(a: Vector2i, d: Vector2i) -> bool:
	return not grid.is_street(a + Vector2i(-d.y, d.x))


func kind_at(c: Vector2i) -> int:
	return groups[group_at[c]].kind if group_at.has(c) else -1


## Traffic along this axis may go into junction j now.
func green(j: Dictionary, horizontal: bool) -> bool:
	var t := fmod(float(j.t), D.SIGNAL_CYCLE)
	var half := D.SIGNAL_CYCLE * 0.5
	var g := half - D.SIGNAL_ALL_RED
	return t < g if horizontal else (t >= half and t < half + g)


## Seconds of green left for traffic along this axis at junction j (0 on red).
func green_left(j: Dictionary, horizontal: bool) -> float:
	var since := fposmod(float(j.t) - (0.0 if horizontal else D.SIGNAL_CYCLE * 0.5), D.SIGNAL_CYCLE)
	return maxf(D.SIGNAL_CYCLE * 0.5 - D.SIGNAL_ALL_RED - since, 0.0)


## Walkers may step onto a zebra of junction j that cars along this axis drive over: those
## cars have red, and keep it at least D.PED_CLEAR more (time to get across). The cars of
## the other axis turning over the zebra wait for anyone on it (car.gd _walker_ahead).
func walk(j: Dictionary, horizontal: bool) -> bool:
	var since := fposmod(float(j.t) - (0.0 if horizontal else D.SIGNAL_CYCLE * 0.5), D.SIGNAL_CYCLE)
	return since >= D.SIGNAL_CYCLE * 0.5 - D.SIGNAL_ALL_RED and since < D.SIGNAL_CYCLE - D.PED_CLEAR


## The lit junction next to zebra tile c and the axis of the cars driving over it:
## [junction, horizontal], or [] if c is no lit zebra.
func zebra_light(c: Vector2i) -> Array:
	if not zebra_at.has(c):
		return []
	for d in grid.DIRS:
		if at.has(c + d):
			return [junctions[at[c + d]], d.x != 0]
	return []


## Moving from tile `from` into tile `to` runs a red light. The stop line is before the
## zebra in front of the junction, so waiting cars leave the crossing free for walkers;
## a car already on the zebra when it turns red waits there.
func red_for(from: Vector2i, to: Vector2i) -> bool:
	if at.has(to) and not at.has(from):
		return not green(junctions[at[to]], to.x != from.x)
	if approach.has(to) and not approach.has(from) and not at.has(from):
		# Onto the zebra only with time to get off it again before red (SIGNAL_AMBER).
		var a: Array = approach[to]
		return green_left(junctions[a[0]], a[1]) < D.SIGNAL_AMBER
	return false


## Vehicle `u` on `from` wants to drive into `to`: it has to wait this frame (red light,
## stop line, or no gap at a give-way). dt counts its time waiting at the line.
func must_wait(u: Node, from: Vector2i, to: Vector2i, dt: float) -> bool:
	if red_for(from, to):
		return true
	if grid.circle_set.has(to) and not grid.circle_set.has(from):
		return _ring_coming(u, from, to, dt)
	if not group_at.has(to) or group_at.has(from):
		return false
	var j: Dictionary = groups[group_at[to]]
	if j.kind != Kind.STOP and j.kind != Kind.GIVE_WAY:
		return false
	if j.kind == Kind.GIVE_WAY and not yields(j, from, to - from):
		return false  # on the main road
	if u.get_meta("jw_cell", Vector2i(-1, -1)) != from:
		u.set_meta("jw_cell", from)
		u.set_meta("jw", 0.0)
	var w: float = u.get_meta("jw", 0.0) + dt
	u.set_meta("jw", w)
	if j.kind == Kind.STOP and w < D.STOP_WAIT:
		return true
	if w >= D.JUNCTION_MAX_WAIT:
		return false
	return _busy(j, u) or (j.kind == Kind.GIVE_WAY and _main_coming(j, u))


## Driving onto a circle's ring at tile `to`: wait while someone is on it or on the two
## ring tiles before it (they have right of way). Not for ever (JUNCTION_MAX_WAIT).
func _ring_coming(u: Node, from: Vector2i, to: Vector2i, dt: float) -> bool:
	if u.get_meta("jw_cell", Vector2i(-1, -1)) != from:
		u.set_meta("jw_cell", from)
		u.set_meta("jw", 0.0)
	var w: float = u.get_meta("jw", 0.0) + dt
	u.set_meta("jw", w)
	if w >= D.JUNCTION_MAX_WAIT:
		return false
	var c := to
	for k in 3:
		if c.x < 0:
			break
		if game.tile_taken(c, u):
			return true
		c = grid.ring_upstream(c)
	return false


## Roundabout entries: lane tile a drives into the ring along d.
func ring_entries() -> Array:
	var out: Array = []
	for ci in grid.circles:
		if not ci.get("roundabout", false):
			continue
		for t: Vector2i in ci.tiles:
			for d in grid.DIRS:
				var a: Vector2i = t - d
				if grid.is_street(a) and not grid.circle_set.has(a) and lane_dir(a) == d:
					out.append([a, d])
	return out


## Someone else is driving through junction j.
func _busy(j: Dictionary, u: Node) -> bool:
	for t in j.tiles:
		if game.tile_taken(t, u):
			return true
	return false


## A vehicle on the main road is about to come into give-way junction j.
func _main_coming(j: Dictionary, u: Node) -> bool:
	for e in j.entries:
		var d: Vector2i = e[1]
		if yields(j, e[0], d):
			continue
		for back in 2:
			var c: Vector2i = e[0] - d * back
			if grid.in_bounds(c) and game.tile_taken(c, u):
				return true
	return false


## Speed factor for driving from `from` into `to`: slow through a quiet corner.
func speed_mult(from: Vector2i, to: Vector2i) -> float:
	for c in [from, to]:
		if group_at.has(c) and groups[group_at[c]].kind == Kind.QUIET:
			return D.QUIET_SLOW
	return 1.0


func advance(dt: float) -> void:
	for j in junctions:
		var was_h := green(j, true)
		var was_v := green(j, false)
		var was_w := walk(j, true)
		var was_wv := walk(j, false)
		j.t = float(j.t) + dt
		if green(j, true) != was_h or green(j, false) != was_v \
				or walk(j, true) != was_w or walk(j, false) != was_wv:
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


func _box(size: Vector3, pos: Vector3, mat: Material, parent: Node3D = self) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


## One light per lane coming into junction j: on a pole at the kerb on the driver's
## right, at the stop line before the zebra, so each driver's light is the one beside them.
func _build_poles(j: Dictionary) -> void:
	var dark: Material = game.make_mat(Color(0.15, 0.15, 0.17))
	var half: float = game.TILE * 0.5
	for e in j.entries:
		var a: Vector2i = e[0]
		var d: Vector2i = e[1]
		approach[a] = [junctions.find(j), d.x != 0]
		if not _at_kerb(a, d):
			continue
		var fwd := Vector3(d.x, 0, d.y)
		var right := Vector3(-d.y, 0, d.x)  # keep right: the kerb side of the lane
		# Just behind the kerb (POLE_IN), clear of the walk line; on the fire station's
		# practice yard (no sidewalk, vehicles cross it) that is just inside its edge.
		var base: Vector3 = game.cell_to_world(a) + right * (half + POLE_IN) - fwd * (half - 0.15)  # at the stop line
		_box(Vector3(0.07, 1.6, 0.07), base + Vector3(0, 0.8, 0), dark).set_meta("pole", true)
		_box(Vector3(0.16, 0.36, 0.16), base + Vector3(0, 1.7, 0), dark)
		var head := {"horizontal": d.x != 0}
		for name in ["red", "green"]:
			var lamp := MeshInstance3D.new()
			var lm := SphereMesh.new()
			lm.radius = 0.06
			lm.height = 0.12
			lm.radial_segments = 8  # tiny lamp: the default 64 x 32 costs 4k triangles
			lm.rings = 4
			lamp.mesh = lm
			# Faces the oncoming driver (toward -fwd), poking out of the box.
			lamp.position = base + Vector3(0, 1.79 if name == "red" else 1.61, 0) - fwd * 0.07
			add_child(lamp)
			head[name] = lamp
		(j.heads as Array).append(head)
		if zebra_at.has(a):
			_walker_head(j, base, fwd, right, d.x != 0)


## Stop signs (red octagon, white rim, STOP) on every arm; give-way signs (white triangle,
## red rim, point down) on the side road. Pictures; STOP is the one word, read as part
## of the picture (it is how everyone knows the sign).
func _build_signs(j: Dictionary) -> void:
	if j.kind != Kind.STOP and j.kind != Kind.GIVE_WAY:
		return
	var pole_mat: Material = game.make_mat(Color(0.55, 0.57, 0.6))
	var red: Material = game.make_mat(Color(0.82, 0.1, 0.08))
	var white: Material = game.make_mat(Color(0.96, 0.96, 0.94))
	var half: float = game.TILE * 0.5
	for e in j.entries:
		var a: Vector2i = e[0]
		var d: Vector2i = e[1]
		if j.kind == Kind.GIVE_WAY and not yields(j, a, d) or not _at_kerb(a, d):
			continue
		var fwd := Vector3(d.x, 0, d.y)
		var right := Vector3(-d.y, 0, d.x)
		var base: Vector3 = game.cell_to_world(a) + right * (half + POLE_IN) + fwd * (half - 0.35)
		var post := Node3D.new()
		post.set_meta("sign", j.kind)
		add_child(post)
		post.transform = Transform3D(Basis.looking_at(fwd, Vector3.UP), base)  # +Z faces the driver
		post.set_meta("along", fwd)  # the kerb line: moved along it to keep clear of others
		_pole(post, pole_mat)
		if j.kind == Kind.STOP:
			# Like the real thing, so nobody takes it for no entry (a round disc with a
			# bar): grey back plate, white rim, red octagon, STOP in white letters.
			var front := SIGN_PLATE * 0.5
			_octagon(post, 0.29, SIGN_PLATE, 0.0, pole_mat)
			_octagon(post, 0.29, SIGN_DECAL, front + SIGN_DECAL_GAP, white)
			_octagon(post, 0.255, SIGN_DECAL, front + SIGN_DECAL_GAP * 2.0, red)
			var word := Label3D.new()
			word.text = "STOP"
			word.font_size = 64
			word.outline_size = 0
			word.pixel_size = 0.0021
			word.modulate = Color(0.98, 0.98, 0.96)
			word.alpha_cut = Label3D.ALPHA_CUT_DISCARD
			word.double_sided = false
			word.uppercase = true
			word.position = Vector3(0, 1.62, front + SIGN_DECAL_GAP * 3.0)
			post.add_child(word)
		else:
			_give_way_plate(post, red, white)


## Give-way sign picture: white triangle, red rim, point down.
func _give_way_plate(post: Node3D, red: Material, white: Material) -> void:
	var outer := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(0.52, 0.45, 0.03)
	outer.mesh = pm
	outer.material_override = red
	outer.transform = Transform3D(Basis(Vector3.FORWARD, PI), Vector3(0, 1.62, 0))
	post.add_child(outer)
	var inner := MeshInstance3D.new()
	var pi := PrismMesh.new()
	pi.size = Vector3(0.3, 0.26, SIGN_DECAL)
	inner.mesh = pi
	inner.material_override = white
	# Same centroid as the rim: a point-down triangle's centroid sits h/6 above its box centre.
	inner.transform = Transform3D(Basis(Vector3.FORWARD, PI), Vector3(0, 1.62 + (0.45 - 0.26) / 6.0, SIGN_PLATE * 0.5 + SIGN_DECAL_GAP))
	post.add_child(inner)


## Roundabouts: at every way in, on the driver's right, a blue disc with white arrows
## going round (the picture of the roundabout) over a give-way sign.
func _build_roundabout_signs() -> void:
	var pole_mat: Material = game.make_mat(Color(0.55, 0.57, 0.6))
	var red: Material = game.make_mat(Color(0.82, 0.1, 0.08))
	var white: Material = game.make_mat(Color(0.96, 0.96, 0.94))
	var blue: Material = game.make_mat(Color(0.12, 0.37, 0.75))
	var half: float = game.TILE * 0.5
	for e in ring_entries():
		var a: Vector2i = e[0]
		var d: Vector2i = e[1]
		var fwd := Vector3(d.x, 0, d.y)
		var right := Vector3(-d.y, 0, d.x)
		var base: Vector3 = game.cell_to_world(a) + right * (half + POLE_IN) + fwd * (half - 0.35)
		for kind in ["roundabout", "roundabout_give_way"]:
			var post := Node3D.new()
			post.set_meta("sign", kind)
			add_child(post)
			post.transform = Transform3D(Basis.looking_at(fwd, Vector3.UP), base)  # +Z faces the driver
			post.set_meta("along", fwd)
			_pole(post, pole_mat)
			if kind == "roundabout_give_way":
				_give_way_plate(post, red, white)
				continue
			var disc := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.24
			cm.bottom_radius = 0.24
			cm.height = SIGN_PLATE
			cm.radial_segments = 24
			cm.rings = 0
			disc.mesh = cm
			disc.material_override = blue
			disc.transform = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 1.62, 0))
			post.add_child(disc)
			var z := SIGN_PLATE * 0.5 + SIGN_DECAL_GAP
			var ring := MeshInstance3D.new()
			var tm := TorusMesh.new()
			tm.inner_radius = 0.1
			tm.outer_radius = 0.14
			tm.rings = 24
			tm.ring_segments = 4
			ring.mesh = tm
			ring.material_override = white
			ring.transform = Transform3D(Basis(Vector3.RIGHT, PI * 0.5).scaled(Vector3(1, 1, 0.05)), Vector3(0, 1.62, z))
			post.add_child(ring)
			# Three arrowheads on the ring, pointing round it (anticlockwise as seen: the
			# way traffic goes round, island on the left).
			for k in 3:
				var ang := TAU * k / 3.0 + PI * 0.5
				var head := MeshInstance3D.new()
				var pm := PrismMesh.new()
				pm.size = Vector3(0.12, 0.1, SIGN_DECAL)
				head.mesh = pm
				head.material_override = white
				var at := Vector3(cos(ang), sin(ang), 0) * 0.12
				# A prism points +Y; turn it to point along the anticlockwise tangent.
				head.transform = Transform3D(Basis(Vector3.BACK, ang), Vector3(0, 1.62, z) + at)
				post.add_child(head)


## One-way streets: a blue sign with a white arrow where the street starts (on the
## driver's right, side-on so the arrow points the way to go), and a no-entry sign (red
## disc, white bar) at its far end, facing anyone about to drive in the wrong way.
func _build_one_way_signs() -> void:
	var pole_mat: Material = game.make_mat(Color(0.55, 0.57, 0.6))
	var red: Material = game.make_mat(Color(0.82, 0.1, 0.08))
	var white: Material = game.make_mat(Color(0.96, 0.96, 0.94))
	var blue: Material = game.make_mat(Color(0.12, 0.37, 0.75))
	var half: float = game.TILE * 0.5
	for ow in grid.one_ways:
		var d: Vector2i = ow.dir
		var first := _stretch_end(ow.tiles, d, -1)
		var last := _stretch_end(ow.tiles, d, 1)
		var fwd := Vector3(d.x, 0, d.y)
		# Start: on the kerb to the right of the way in.
		var a := _kerb_tile(first, d)
		var right := Vector3(-d.y, 0, d.x)
		var post := Node3D.new()
		post.set_meta("sign", "one_way")
		post.set_meta("dir", d)
		add_child(post)
		var base: Vector3 = game.cell_to_world(a) + right * (half + POLE_IN) - fwd * (half - 0.35)
		post.transform = Transform3D(Basis.looking_at(right, Vector3.UP), base)  # +Z faces the road
		post.set_meta("along", fwd)  # the kerb line: moved along it to keep clear of others
		_pole(post, pole_mat)
		_box(Vector3(0.56, 0.22, SIGN_PLATE), Vector3(0, 1.6, 0), blue, post)
		var s := signf(post.transform.basis.x.dot(fwd))  # local +X along the street, or back
		for face in [1.0, -1.0]:  # seen from both sides of the street: an arrow on each face
			var z: float = face * (SIGN_PLATE * 0.5 + SIGN_DECAL_GAP)
			_box(Vector3(0.3, 0.05, SIGN_DECAL), Vector3(-0.05 * s, 1.6, z), white, post)
			var head := MeshInstance3D.new()
			var pm := PrismMesh.new()
			pm.size = Vector3(0.14, 0.12, SIGN_DECAL)
			head.mesh = pm
			head.material_override = white
			head.transform = Transform3D(Basis(Vector3.FORWARD, PI * 0.5 * s), Vector3(0.15 * s, 1.6, z))
			post.add_child(head)
		# Far end: no entry for drivers coming the other way (they drive along -d).
		var back := -d
		var b := _kerb_tile(last, back)
		var bf := Vector3(back.x, 0, back.y)
		var br := Vector3(-back.y, 0, back.x)
		var no := Node3D.new()
		no.set_meta("sign", "no_entry")
		no.set_meta("dir", back)
		add_child(no)
		no.transform = Transform3D(Basis.looking_at(bf, Vector3.UP), game.cell_to_world(b) + br * (half + POLE_IN) - bf * (half - 0.35))
		no.set_meta("along", bf)
		_pole(no, pole_mat)
		var disc := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.24
		cm.bottom_radius = 0.24
		cm.height = SIGN_PLATE
		cm.radial_segments = 20
		cm.rings = 0
		disc.mesh = cm
		disc.material_override = red
		disc.transform = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 1.62, 0))
		no.add_child(disc)
		_box(Vector3(0.32, 0.08, SIGN_DECAL), Vector3(0, 1.62, SIGN_PLATE * 0.5 + SIGN_DECAL_GAP), white, no)


## Dead ends: a blue square with a white post and a red bar across its top (the road
## stops) where the street to a turning circle starts, on the right of drivers going in.
func _build_dead_end_signs() -> void:
	var pole_mat: Material = game.make_mat(Color(0.55, 0.57, 0.6))
	var red: Material = game.make_mat(Color(0.82, 0.1, 0.08))
	var white: Material = game.make_mat(Color(0.96, 0.96, 0.94))
	var blue: Material = game.make_mat(Color(0.12, 0.37, 0.75))
	var half: float = game.TILE * 0.5
	for ci in grid.circles:
		if grid.track_set.has(ci.tiles[0]):
			continue
		var d: Vector2i = ci.dir
		# The street's first tile: back from the circle along it, to the junction.
		var a := Vector2i(-1, -1)
		for m: Vector2i in ci.mouth:
			if grid.lane_dir(m) == d:
				a = m
		if a.x < 0:
			continue
		while grid.is_street(a - d) and not grid.is_junction(a - d) and grid.lane_dir(a - d) == d:
			a -= d
		var fwd := Vector3(d.x, 0, d.y)
		var right := Vector3(-d.y, 0, d.x)
		var post := Node3D.new()
		post.set_meta("sign", "dead_end")
		add_child(post)
		post.transform = Transform3D(Basis.looking_at(fwd, Vector3.UP), game.cell_to_world(a) + right * (half + POLE_IN) - fwd * (half - 0.35))
		post.set_meta("along", fwd)  # the kerb line: moved along it to keep clear of others
		_pole(post, pole_mat)
		var z := SIGN_PLATE * 0.5 + SIGN_DECAL_GAP
		_box(Vector3(0.46, 0.46, SIGN_PLATE), Vector3(0, 1.62, 0), blue, post)
		_box(Vector3(0.1, 0.24, SIGN_DECAL), Vector3(0, 1.55, z), white, post)
		_box(Vector3(0.3, 0.09, SIGN_DECAL), Vector3(0, 1.71, z), red, post)


## Turning circles: a round (oval) white kerb on each island, so the road reads as a
## circle round it rather than a square.
func _build_islands() -> void:
	var kerb: Material = game.make_mat(Color(0.86, 0.85, 0.82))
	for ci in grid.circles:
		var isl: Array = ci.island
		if isl.is_empty() or grid.track_set.has(ci.tiles[0]):
			continue
		var lo: Vector2i = isl[0]
		var hi: Vector2i = isl[0]
		for t: Vector2i in isl:
			lo = Vector2i(mini(lo.x, t.x), mini(lo.y, t.y))
			hi = Vector2i(maxi(hi.x, t.x), maxi(hi.y, t.y))
		var mid: Vector3 = (game.cell_to_world(lo) + game.cell_to_world(hi)) * 0.5
		var ring := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.88
		tm.outer_radius = 1.0
		tm.rings = 48  # scaled up to the roundabout: keep it round
		tm.ring_segments = 4
		ring.mesh = tm
		ring.material_override = kerb
		ring.set_meta("island", true)
		var half: Vector2 = Vector2(hi - lo + Vector2i.ONE) * game.TILE * 0.5 - Vector2(0.06, 0.06)
		ring.transform = Transform3D(Basis.from_scale(Vector3(half.x, 1.6, half.y)), mid + Vector3(0, 0.02, 0))
		add_child(ring)


## The tiles at one end of a one-way stretch (sign -1: where it starts, +1: where it ends).
func _stretch_end(tiles: Array, d: Vector2i, sgn: int) -> Array[Vector2i]:
	var best := 0
	var first := true
	for t: Vector2i in tiles:
		var v: int = (t.x * d.x + t.y * d.y) * sgn
		if first or v > best:
			best = v
			first = false
	var out: Array[Vector2i] = []
	for t: Vector2i in tiles:
		if (t.x * d.x + t.y * d.y) * sgn == best:
			out.append(t)
	return out


## Of the end tiles, the one along the kerb on the right of a driver going along d.
func _kerb_tile(ends: Array[Vector2i], d: Vector2i) -> Vector2i:
	for t in ends:
		if _at_kerb(t, d):
			return t
	return ends[0]


## A sign's pole on `post` (tagged, so a shared pole can drop it).
func _pole(post: Node3D, mat: Material) -> void:
	# At the post's centre; _share_poles moves the plates forward off it (SIGN_OFF).
	_box(Vector3(0.06, 1.5, 0.06), Vector3(0, 0.75, 0), mat, post).set_meta("pole", true)


## Signs standing at (nearly) the same spot share one pole: the first keeps its pole and
## height, each next one moves onto it, drops its own pole and hangs SIGN_STACK lower
## (still facing its own drivers).
func _share_poles() -> void:
	var posts: Array[Node3D] = []
	for n in get_children():
		if n.has_meta("sign"):
			posts.append(n)
			# Plates in front of the pole, so a pole shared by signs facing different
			# ways is behind every one of them.
			for c in n.get_children():
				if not c.has_meta("pole"):
					(c as Node3D).position.z += SIGN_OFF
	var taken := {}
	for i in posts.size():
		if taken.has(i):
			continue
		var keep: Node3D = posts[i]
		var below := 0
		for k in range(i + 1, posts.size()):
			if taken.has(k):
				continue
			var o: Node3D = posts[k]
			var gap := Vector2(o.position.x - keep.position.x, o.position.z - keep.position.z).length()
			if gap > SIGN_SHARE_DIST:
				continue
			taken[k] = true
			below += 1
			o.position = keep.position
			o.set_meta("shares_pole", true)
			for c in o.get_children():
				if c.has_meta("pole"):
					c.visible = false
				else:
					(c as Node3D).position.y -= SIGN_STACK * below
	_keep_signs_apart(posts, taken)


## Signs near each other but not sharing a pole (closer than SIGN_CLEAR, so their plates
## could touch): the later one moves along its kerb, away from the other.
func _keep_signs_apart(posts: Array[Node3D], shared: Dictionary) -> void:
	for i in posts.size():
		if shared.has(i):
			continue
		for k in range(i + 1, posts.size()):
			if shared.has(k):
				continue
			var a: Node3D = posts[i]
			var b: Node3D = posts[k]
			var gap := Vector3(b.position.x - a.position.x, 0, b.position.z - a.position.z)
			if gap.length() >= SIGN_CLEAR:
				continue
			var along: Vector3 = b.get_meta("along", Vector3.ZERO)
			if along == Vector3.ZERO:
				continue
			if along.dot(gap) < 0.0:
				along = -along
			# Move b along its kerb until it is SIGN_CLEAR from a.
			var p := gap.dot(along)
			var q := (gap - along * p).length()
			var want := sqrt(maxf(SIGN_CLEAR * SIGN_CLEAR - q * q, 0.0))
			b.position += along * (want - p)


## A flat octagon (flat top and bottom) facing the post's +Z, `depth` thick, at `z`.
func _octagon(post: Node3D, radius: float, depth: float, z: float, mat: Material) -> void:
	var oct := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = depth
	cm.radial_segments = 8
	cm.rings = 0
	oct.mesh = cm
	oct.material_override = mat
	oct.transform = Transform3D(Basis(Vector3.FORWARD, PI / 8.0) * Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 1.62, z))
	post.add_child(oct)


func _pose(j: Dictionary) -> void:
	for h in j.heads:
		var go := green(j, h.horizontal)
		(h.red as MeshInstance3D).material_override = _mat("red", Color(1.0, 0.12, 0.08), not go)
		(h.green as MeshInstance3D).material_override = _mat("green", Color(0.15, 1.0, 0.35), go)
	for h in j.get("walk_heads", []):
		var go := walk(j, h.horizontal)
		for mi: MeshInstance3D in h.red:
			mi.material_override = _mat("red", Color(1.0, 0.12, 0.08), not go)
		for mi: MeshInstance3D in h.green:
			mi.material_override = _mat("green", Color(0.15, 1.0, 0.35), go)


## The walkers' light on the same pole, lower down, seen from both sides of the zebra:
## a red man standing still over a green man walking (a picture: no words to read).
func _walker_head(j: Dictionary, base: Vector3, fwd: Vector3, right: Vector3, horizontal: bool) -> void:
	var head := Node3D.new()
	head.set_meta("walk_light", true)
	head.transform = Transform3D(Basis(fwd, Vector3.UP, right), base + Vector3(0, 1.18, 0))
	add_child(head)
	var housing := _part(head, Vector3(0.15, 0.36, 0.08), Vector3.ZERO)
	housing.material_override = game.make_mat(Color(0.15, 0.15, 0.17))
	var h := {"horizontal": horizontal}
	for name in ["red", "green"]:
		var fig := Node3D.new()
		fig.position = Vector3(0, 0.085 if name == "red" else -0.085, 0)
		head.add_child(fig)
		var parts: Array[MeshInstance3D] = []
		# Local x along the kerb, z across the road: 0.1 deep, out of both faces of the box.
		parts.append(_part(fig, Vector3(0.03, 0.03, 0.1), Vector3(0, 0.055, 0)))  # head
		parts.append(_part(fig, Vector3(0.04, 0.055, 0.1), Vector3(0, 0.01, 0)))  # body
		if name == "red":  # standing still: legs together, arms out
			parts.append(_part(fig, Vector3(0.034, 0.05, 0.1), Vector3(0, -0.04, 0)))
			parts.append(_part(fig, Vector3(0.07, 0.014, 0.1), Vector3(0, 0.025, 0)))
		else:  # walking: legs apart
			for sgn in [-1.0, 1.0]:
				var leg := _part(fig, Vector3(0.016, 0.055, 0.1), Vector3(0.014 * sgn, -0.04, 0))
				leg.rotation.z = 0.45 * sgn
				parts.append(leg)
		h[name] = parts
	if not j.has("walk_heads"):
		j.walk_heads = []
	(j.walk_heads as Array).append(h)


## One piece of a walker light (one shared mesh per size; _pose sets its material).
func _part(parent: Node3D, size: Vector3, pos: Vector3) -> MeshInstance3D:
	var key := "box%s" % size
	if not _mats.has(key):
		var bm := BoxMesh.new()
		bm.size = size
		_mats[key] = bm
	var mi := MeshInstance3D.new()
	mi.mesh = _mats[key]
	mi.position = pos
	parent.add_child(mi)
	return mi
