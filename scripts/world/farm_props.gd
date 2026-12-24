extends Node3D
## The farm's yard: a silo and a stack of hay beside the barn, round bales, and a fenced paddock with
## a water trough and hay by the stable (models: tools/blender/make_deco_kit.py). Each town's own farm
## gets them, wherever its buildings stand (grid.farm_buildings).
## People on foot walk round everything solid (grid.blocked_set) and go in and out of the paddock by its
## gap (grid.fences). Hoses go round them too: nothing stands where it would take a building's water out of
## a hose's reach. What stands on a burnt tile is charred.

const D = preload("res://scripts/core/game_data.gd")
const FireGrid = preload("res://scripts/core/fire_grid.gd")
const DecoKit = preload("res://scripts/world/deco_kit.gd")

const PADDOCKS: Array[Vector2i] = [Vector2i(6, 4), Vector2i(4, 6), Vector2i(5, 4), Vector2i(4, 5), Vector2i(5, 3), Vector2i(3, 5),
	Vector2i(4, 3), Vector2i(3, 4), Vector2i(3, 3)]  # sizes tried, in tiles, the first that fits is taken
const PADDOCK_REACH := 9  # tiles from the stable's middle to the paddock's
const BALES := 4
const BALE_REACH := 4     # tiles from the barn
const WATER_RANGE := 20   # tiles from the barn within which the water of every building is looked after
const PADDOCK_TRIES := 6  # places tried per size
const CHAR := Color(0.08, 0.07, 0.06)
const FENCE := Color(0.62, 0.45, 0.28)

var game: Node
var grid
var props: Array = []       # [{kind: "silo", "hay_stack", "hay_round" or "trough", tile: Vector2i, node: MeshInstance3D, burnt: bool}]
var stack := Vector2i(-1, -1)  # the tile of the stack of hay beside the barn
var paddock := Rect2i()
var gate: Array[Vector2i] = []  # the paddock tile at the gap in the fence, and the tile outside it
var fence_tiles: Array[Vector2i] = []  # per panel: the paddock tile it stands on
var _fence: MultiMesh
var _near: Array = []     # [[a building's tiles], ...] within WATER_RANGE
var _water: Array[Vector2i] = []
var _wet := {}            # what water reached before anything stood here (_reached)
var _taken := {}
var _avoid := {}
var _check_left := 0.0


## `avoid`: tiles to keep free; the farm's own are added to it.
func setup(g: Node, avoid: Dictionary) -> void:
	game = g
	grid = g.grid
	_avoid = avoid
	var kinds: Dictionary = grid.farm_buildings()
	var barn: Variant = kinds.find_key("barn")
	var stable: Variant = kinds.find_key("stable")
	if barn == null or stable == null:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(int(g.city_seed)) ^ 0xFA23
	var tiles: Array = grid.building_tiles[barn]
	grid.barn = barn
	grid.building_hazard[barn] = D.Fire.NORMAL  # hay, whatever the town drew for it
	for c: Vector2i in tiles:
		grid.hay_set[c] = true
	for b: Array in grid.building_tiles:
		if not b.is_empty() and _ring_has(tiles, b[0], WATER_RANGE):
			_near.append(b)
	for c: Vector2i in grid.water_at:
		if _ring_has(tiles, c, WATER_RANGE + D.HOSE_REACH):
			_water.append(c)
	_wet = _reached()
	# At the barn's right-hand corner as the first view shows it: in sight, and hiding nothing.
	var beside := _ring(tiles, 1)
	beside.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.x - a.y > b.x - b.y if a.x - a.y != b.x - b.y else a.x < b.x)
	for c in beside:
		if _put("silo", c, 0.0):
			break
	var sides: Array = _ring(tiles, 1).filter(func(c: Vector2i) -> bool: return tiles.has(c + Vector2i.LEFT) or tiles.has(c + Vector2i.RIGHT))
	sides.reverse()
	for c: Vector2i in sides:
		if _put("hay_stack", c, PI * 0.5):
			stack = c
			break
	_fence_paddock(grid.building_tiles[stable])
	var open := _ring(tiles, BALE_REACH).filter(func(c: Vector2i) -> bool: return not _ring_has(tiles, c, 1))
	var bales := 0
	while bales < BALES and not open.is_empty():
		var c: Vector2i = open[rng.randi() % open.size()]
		if _put("hay_round", c, rng.randf() * PI):
			bales += 1
			open = open.filter(func(n: Vector2i) -> bool: return maxi(absi(n.x - c.x), absi(n.y - c.y)) > 1)
		else:
			open.erase(c)


func _process(delta: float) -> void:
	_check_left -= delta
	if _check_left <= 0.0:
		_check_left = 1.0
		update_burnt()


## Chars what stands on burnt tiles.
func update_burnt() -> void:
	for p in props:
		if not p.burnt and grid.fuel[grid.idx(p.tile)] <= 0.0:
			p.burnt = true
			var node: MeshInstance3D = p.node
			node.material_override = game.make_mat(CHAR)
			if p.kind.begins_with("hay"):
				node.scale.y = 0.3
	for k in fence_tiles.size():
		if grid.fuel[grid.idx(fence_tiles[k])] <= 0.0:
			_fence.set_instance_color(k, CHAR)


## Free tiles within `reach` of a building's tiles.
func _ring(tiles: Array, reach: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var box := Rect2i(tiles[0], Vector2i.ONE)
	for c: Vector2i in tiles:
		box = box.merge(Rect2i(c, Vector2i.ONE))
	box = box.grow(reach)
	for y in range(box.position.y, box.end.y):
		for x in range(box.position.x, box.end.x):
			if _free(Vector2i(x, y)):
				out.append(Vector2i(x, y))
	return out


static func _ring_has(tiles: Array, c: Vector2i, reach: int) -> bool:
	return tiles.any(func(t: Vector2i) -> bool: return maxi(absi(t.x - c.x), absi(t.y - c.y)) <= reach)


## Plain grass with nothing on it.
func _free(c: Vector2i) -> bool:
	return grid.in_bounds(c) and grid.mat[grid.idx(c)] == D.Mat.YARD and not _avoid.has(c) and not _taken.has(c) \
		and not grid.water_at.has(c) and not grid.garden_set.has(c) and not grid.field_set.has(c) and not grid.wood_set.has(c) \
		and not grid.path_set.has(c) and not grid.dirt_set.has(c) and not grid.island_set.has(c) and not grid.green_set.has(c) \
		and grid.walk_sides(c).is_empty()


## What hoses reach from the water near the farm: the street tiles (engines park there), and the building
## tiles that a hose crew can spray at from a tile in reach, clear of that building's fire.
func _reached() -> Dictionary:
	var seen := {}
	var ring: Array[Vector2i] = _water.duplicate()
	for c in ring:
		seen[c] = true
	for k in D.HOSE_REACH:
		var next: Array[Vector2i] = []
		for c in ring:
			for d: Vector2i in FireGrid.DIRS:
				var n := c + d
				if grid.in_bounds(n) and not seen.has(n) and grid.step_ok(n, c) and not grid.closed_to(n, true) \
						and not grid.lake_set.has(n) and game.hose_passable(n):
					seen[n] = true
					next.append(n)
		ring = next
	var out := {}
	for c: Vector2i in seen:
		if grid.is_street(c):
			out[c] = true
	var reach := ceili(D.HANDLINE_RANGE)
	for b: Array in _near:
		var hot := {}
		for t: Vector2i in b:
			for y in range(1 - D.FIRE_KEEP_OFF, D.FIRE_KEEP_OFF):
				for x in range(1 - D.FIRE_KEEP_OFF, D.FIRE_KEEP_OFF):
					hot[t + Vector2i(x, y)] = true
		for t: Vector2i in b:
			for y in range(-reach, reach + 1):
				for x in range(-reach, reach + 1):
					var c := t + Vector2i(x, y)
					if not out.has(t) and seen.has(c) and not hot.has(c) and not grid.water_at.has(c) \
							and Vector2(x, y).length() <= D.HANDLINE_RANGE - 0.5:
						out[t] = true
	return out


## Everything that had water before still has it.
func _still_wet() -> bool:
	return _reached().size() >= _wet.size()


## Stands a model on tile c; false if a building would lose its water by it.
func _put(kind: String, c: Vector2i, yaw: float) -> bool:
	grid.blocked_set[c] = true
	if not _still_wet():
		grid.blocked_set.erase(c)
		return false
	var node := DecoKit.make(kind)
	node.position = game.cell_to_world(c)
	node.rotation.y = yaw
	add_child(node)
	props.append({"kind": kind, "tile": c, "node": node, "burnt": false})
	_taken[c] = true
	_avoid[c] = true
	if kind.begins_with("hay"):
		grid.hay_set[c] = true
	return true


## The paddock: the largest free box near the stable, with a free tile all round it.
func _fence_paddock(stable: Array) -> void:
	var mid := Vector2.ZERO
	for c: Vector2i in stable:
		mid += (Vector2(c) + Vector2(0.5, 0.5)) / stable.size()
	for s in PADDOCKS:
		var boxes: Array = []  # [distance, box]
		for y in range(int(mid.y) - PADDOCK_REACH - s.y, int(mid.y) + PADDOCK_REACH + 1):
			for x in range(int(mid.x) - PADDOCK_REACH - s.x, int(mid.x) + PADDOCK_REACH + 1):
				var box := Rect2i(x, y, s.x, s.y)
				var off := (Vector2(box.position) + Vector2(s) * 0.5).distance_to(mid)
				if off <= PADDOCK_REACH and _box_free(box):
					boxes.append([off, box])
		boxes.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		for k in mini(PADDOCK_TRIES, boxes.size()):
			paddock = boxes[k][1]
			gate = _gate_towards(mid)
			for e in _edges():
				grid.fences[e] = true
				grid.fences[[e[1], e[0]]] = true
			if _still_wet():
				break
			grid.fences.clear()
			paddock = Rect2i()
			gate = []
		if paddock.size != Vector2i.ZERO:
			break
	if paddock.size == Vector2i.ZERO:
		return
	var places: Array[Transform3D] = []
	for e in _edges():
		var d: Vector2i = e[1] - e[0]
		var at: Vector3 = game.cell_to_world(e[0]) + Vector3(d.x, 0, d.y) * D.TILE_M * 0.5
		places.append(Transform3D(Basis(Vector3.UP, 0.0 if d.x == 0 else PI * 0.5), at))
		fence_tiles.append(e[0])
	_fence = MultiMesh.new()
	_fence.transform_format = MultiMesh.TRANSFORM_3D
	_fence.use_colors = true
	_fence.mesh = DecoKit.tinted_mesh("fence")
	_fence.instance_count = places.size()
	for k in places.size():
		_fence.set_instance_transform(k, places[k])
		_fence.set_instance_color(k, FENCE)
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = _fence
	add_child(mmi)
	# Trough and hay in the corners away from the gap.
	var corners: Array[Vector2i] = [paddock.position, Vector2i(paddock.end.x - 1, paddock.position.y),
		Vector2i(paddock.position.x, paddock.end.y - 1), paddock.end - Vector2i.ONE]
	corners.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return (a - gate[0]).length_squared() > (b - gate[0]).length_squared())
	for kind: String in ["trough", "hay_round"]:
		for c in corners:
			if not _taken.has(c) and c != gate[0] and _put(kind, c, 0.6 if kind == "hay_round" else 0.0):
				break
	for y in range(paddock.position.y, paddock.end.y):
		for x in range(paddock.position.x, paddock.end.x):
			_taken[Vector2i(x, y)] = true
			_avoid[Vector2i(x, y)] = true  # a meadow: no trees or bushes


## The gap in the paddock's fence, in the middle of the side that faces `mid`: the tile inside and the one outside.
func _gate_towards(mid: Vector2) -> Array[Vector2i]:
	var c := paddock.position + paddock.size / 2
	var to := mid - Vector2(paddock.position) - Vector2(paddock.size) * 0.5
	var out := Vector2i(int(signf(to.x)), 0) if absf(to.x) > absf(to.y) else Vector2i(0, int(signf(to.y)))
	while paddock.has_point(c + out):
		c += out
	return [c, c + out]


## The paddock's outer edges without the gap: [tile inside, tile outside].
func _edges() -> Array:
	var out: Array = []
	for y in range(paddock.position.y, paddock.end.y):
		for x in range(paddock.position.x, paddock.end.x):
			var t := Vector2i(x, y)
			for d: Vector2i in FireGrid.DIRS:
				if not paddock.has_point(t + d) and t + d != gate[1]:
					out.append([t, t + d])
	return out


func _box_free(box: Rect2i) -> bool:
	for y in range(box.position.y - 1, box.end.y + 1):
		for x in range(box.position.x - 1, box.end.x + 1):
			if not _free(Vector2i(x, y)):
				return false
	return true
