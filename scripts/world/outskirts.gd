extends Node3D
## Countryside around the town, so a big window or a wide zoom never looks past the
## edge of the world: a wide grass plain, the town's roads carrying on out of town
## (a few per side, asphalt with a dashed centre line and edge lines), farm fields,
## and woods and scattered trees.
## Scenery only: not part of the tile grid, nothing here burns or can be clicked.

const MARGIN := 260.0        # metres of countryside beyond each map edge
const TREES := 1400
const FIELDS := 70
## Of the roads that reach one map edge, every ROAD_EVERY-th carries on out of town where they are
## many (the square towns); all of them where they are few.
const ROAD_EVERY := 3
const FIELD_COLORS := [Color(0.72, 0.62, 0.3), Color(0.62, 0.55, 0.28), Color(0.42, 0.31, 0.2),
	Color(0.47, 0.58, 0.24), Color(0.36, 0.48, 0.2), Color(0.8, 0.72, 0.4)]
const TREE_MODELS := ["tree_round_a", "tree_round_b", "tree_pine", "tree_pine", "tree_birch"]
const ROAD_WIDTH := 4.0      # two lanes of one tile each
const DASH := 1.2            # centre-line dash length (m), with an equal gap

var game: Node


func setup(g: Node) -> void:
	game = g
	var tile: float = g.TILE
	var size := Vector2(g.grid.w * tile, g.grid.h * tile)
	# Grass plain under and around the town (top just below the tiles' top at y = 0).
	var plain := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(size.x + MARGIN * 2.0, 0.2, size.y + MARGIN * 2.0)
	plain.mesh = pm
	plain.position = Vector3(size.x * 0.5, -0.125, size.y * 0.5)
	plain.material_override = g.ground_mats[g.D.Mat.YARD]
	add_child(plain)
	var roads := _roads_out(size, tile)
	_build_roads(roads)
	var fields := _build_fields(size, roads)
	_plant_trees(size, roads, fields)


## Strips of road leaving town: one per two-lane road that reaches a map edge,
## as Rect2 in world XZ.
func _roads_out(size: Vector2, tile: float) -> Array[Rect2]:
	var grid = game.grid
	var out: Array[Rect2] = []
	var k := 0
	var few: bool = game.traffic.entries.size() < ROAD_EVERY * 4
	for x in grid.w - 1:
		if _lane_pair(grid, Vector2i(x, 0), Vector2i(1, 0)) or _lane_pair(grid, Vector2i(x, grid.h - 1), Vector2i(1, 0)):
			k += 1
			if few or k % ROAD_EVERY == 2:
				if _lane_pair(grid, Vector2i(x, 0), Vector2i(1, 0)):
					out.append(Rect2(x * tile, -MARGIN, ROAD_WIDTH, MARGIN))      # north
				if _lane_pair(grid, Vector2i(x, grid.h - 1), Vector2i(1, 0)):
					out.append(Rect2(x * tile, size.y, ROAD_WIDTH, MARGIN))       # south
	k = 0
	for y in grid.h - 1:
		if _lane_pair(grid, Vector2i(0, y), Vector2i(0, 1)) or _lane_pair(grid, Vector2i(grid.w - 1, y), Vector2i(0, 1)):
			k += 1
			if few or k % ROAD_EVERY == 2:
				if _lane_pair(grid, Vector2i(0, y), Vector2i(0, 1)):
					out.append(Rect2(-MARGIN, y * tile, MARGIN, ROAD_WIDTH))      # west
				if _lane_pair(grid, Vector2i(grid.w - 1, y), Vector2i(0, 1)):
					out.append(Rect2(size.x, y * tile, MARGIN, ROAD_WIDTH))       # east
	return out


## Edge tile c and the one `step` further start a two-lane road leaving the map there
## (a road across the edge, its first lane at c).
static func _lane_pair(grid, c: Vector2i, step: Vector2i) -> bool:
	if step.x != 0:  # a column road crossing the north / south edge
		return grid.lane_v(c) != 0 and grid.lane_v(c + step) != 0 and grid.lane_v(c - step) == 0 and not grid.is_junction(c + Vector2i(0, 1 if c.y == 0 else -1) * 2)
	return grid.lane_h(c) != 0 and grid.lane_h(c + step) != 0 and grid.lane_h(c - step) == 0 and not grid.is_junction(c + Vector2i(1 if c.x == 0 else -1, 0) * 2)


## Farm fields: rectangles of crops or ploughed earth with furrows, off the roads.
func _build_fields(size: Vector2, roads: Array[Rect2]) -> Array[Rect2]:
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	var town := Rect2(Vector2(-6, -6), size + Vector2(12, 12))
	var fields: Array[Rect2] = []
	var tries := 0
	while fields.size() < FIELDS and tries < FIELDS * 40:
		tries += 1
		var fs := Vector2(rng.randf_range(16, 40), rng.randf_range(16, 40))
		var fp := Vector2(rng.randf_range(-MARGIN, size.x + MARGIN - fs.x), rng.randf_range(-MARGIN, size.y + MARGIN - fs.y))
		var f := Rect2(fp, fs)
		var clash := f.intersects(town)
		for r in roads:
			clash = clash or f.intersects(r.grow(2.0))
		for o in fields:
			clash = clash or f.intersects(o.grow(3.0))
		if clash:
			continue
		fields.append(f)
		var col: Color = FIELD_COLORS[rng.randi_range(0, FIELD_COLORS.size() - 1)]
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(fs.x, 0.04, fs.y)
		mi.mesh = bm
		mi.position = Vector3(f.get_center().x, 0.0, f.get_center().y)
		mi.material_override = game.make_mat(col)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		# Furrows: darker rows along the longer side.
		var furrow: StandardMaterial3D = game.make_mat(col.darkened(0.18))
		var along_x := fs.x > fs.y
		var across := fs.y if along_x else fs.x
		var t := 1.0
		while t < across - 0.5:
			var row := MeshInstance3D.new()
			var rm := BoxMesh.new()
			rm.size = Vector3(fs.x - 1.0, 0.02, 0.35) if along_x else Vector3(0.35, 0.02, fs.y - 1.0)
			row.mesh = rm
			row.position = Vector3(f.get_center().x, 0.03, fp.y + t) if along_x else Vector3(fp.x + t, 0.03, f.get_center().y)
			row.material_override = furrow
			row.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(row)
			t += 1.6
	return fields


func _build_roads(roads: Array[Rect2]) -> void:
	var paint: StandardMaterial3D = game.make_mat(Color(0.86, 0.86, 0.82))
	var dash_mm := MultiMesh.new()
	dash_mm.transform_format = MultiMesh.TRANSFORM_3D
	var dm := BoxMesh.new()
	dm.size = Vector3(0.12, 0.01, DASH)
	dm.material = paint
	dash_mm.mesh = dm
	var dashes: Array[Transform3D] = []
	for r in roads:
		var along_z := r.size.y > r.size.x
		var road := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(r.size.x, 0.2, r.size.y)
		road.mesh = bm
		road.position = Vector3(r.get_center().x, -0.1, r.get_center().y)
		road.material_override = game.ground_mats[game.D.Mat.ROAD]
		add_child(road)
		# Solid edge lines along both kerbs.
		for side in [0.15, (r.size.x if along_z else r.size.y) - 0.15]:
			var line := MeshInstance3D.new()
			var lm := BoxMesh.new()
			lm.size = Vector3(0.1, 0.01, r.size.y) if along_z else Vector3(r.size.x, 0.01, 0.1)
			line.mesh = lm
			line.material_override = paint
			line.position = Vector3(r.position.x + side, 0.006, r.get_center().y) if along_z \
				else Vector3(r.get_center().x, 0.006, r.position.y + side)
			add_child(line)
		# Dashed centre line.
		var length := r.size.y if along_z else r.size.x
		var t := DASH
		while t < length:
			var p := Vector3(r.get_center().x, 0.006, r.position.y + t) if along_z \
				else Vector3(r.position.x + t, 0.006, r.get_center().y)
			dashes.append(Transform3D(Basis() if along_z else Basis(Vector3.UP, PI * 0.5), p))
			t += DASH * 2.0
	dash_mm.instance_count = dashes.size()
	for k in dashes.size():
		dash_mm.set_instance_transform(k, dashes[k])
	var dmi := MultiMeshInstance3D.new()
	dmi.multimesh = dash_mm
	dmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(dmi)


## Woods (clumps of trees) and single trees, kept off the roads and out of town.
func _plant_trees(size: Vector2, roads: Array[Rect2], fields: Array[Rect2]) -> void:
	var veg: Node = game.vegetation
	if veg == null:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var town := Rect2(Vector2(-4, -4), size + Vector2(8, 8))
	var spots: Array[Vector2] = []
	# Clump centres for woods; most trees grow near one.
	var clumps: Array[Vector2] = []
	while clumps.size() < 70:
		var c := Vector2(rng.randf_range(-MARGIN, size.x + MARGIN), rng.randf_range(-MARGIN, size.y + MARGIN))
		if not town.grow(10).has_point(c):
			clumps.append(c)
	var tries := 0
	while spots.size() < TREES and tries < TREES * 10:
		tries += 1
		var p: Vector2
		if rng.randf() < 0.75:
			var cc := clumps[rng.randi_range(0, clumps.size() - 1)]
			p = cc + Vector2(rng.randfn(0, 6), rng.randfn(0, 6))
		else:
			p = Vector2(rng.randf_range(-MARGIN, size.x + MARGIN), rng.randf_range(-MARGIN, size.y + MARGIN))
		if town.has_point(p) or absf(p.x - size.x * 0.5) > size.x * 0.5 + MARGIN - 2 \
				or absf(p.y - size.y * 0.5) > size.y * 0.5 + MARGIN - 2:
			continue
		var on_road := false
		for r in roads:
			if r.grow(2.2).has_point(p):  # crowns up to ~1.6 units across clear of the road
				on_road = true
				break
		for f in fields:
			if f.grow(1.0).has_point(p):
				on_road = true
				break
		if on_road:
			continue
		spots.append(p)
	for p in spots:
		var t: MeshInstance3D = veg._plant(TREE_MODELS[rng.randi_range(0, TREE_MODELS.size() - 1)], rng)
		t.position = Vector3(p.x, 0, p.y)
		var s := rng.randf_range(0.8, 1.2)  # the kit's trees are at real height (6-9 m)
		t.scale = Vector3(s, s * rng.randf_range(0.9, 1.15), s)
		add_child(t)
