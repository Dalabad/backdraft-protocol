extends Node3D
## Low-poly vegetation on yard tiles, from the Blender kit
## (tools/blender/make_vegetation_kit.py -> assets/vegetation/vegetation_kit.glb):
## trees (round, tall round, pine, birch), bushes (some flowering), rocks, and many
## grass tufts (one MultiMesh). Burnt tiles swap trees and bushes for charred dead
## versions and flatten the grass to stubble. A hose crew standing on a tile hides
## that tile's tree and bushes.

const D = preload("res://scripts/core/game_data.gd")

const KIT_PATH := "res://assets/vegetation/vegetation_kit.glb"
const TUFTS_PER_TILE := 8  # was 14: fewer, slightly bigger tufts (43% fewer grass triangles)
## Trees are at real height (6-9 m) with crowns wider than a tile: fewer of them than of the small
## ones they replaced, so streets, houses and incidents stay in view.
const TREE_CHANCE := 0.14
const PARK_TREE_CHANCE := 0.3  # the station park is wooded
const BUSH_CHANCE := 0.3
const ROCK_CHANCE := 0.1
const GARDEN_TREE_CHANCE := 0.15
const TREE_MODELS := ["tree_round_a", "tree_round_b", "tree_pine", "tree_birch"]
const LEAF_COLORS := [Color(0.2, 0.45, 0.18), Color(0.26, 0.52, 0.2), Color(0.18, 0.4, 0.22),
	Color(0.32, 0.5, 0.16), Color(0.55, 0.5, 0.15)]  # last one: an early-autumn tree now and then
const FLOWER_COLORS := [Color(0.95, 0.45, 0.6), Color(0.98, 0.85, 0.3), Color(0.95, 0.95, 0.92)]
const PART_COLORS := {
	"trunk": Color(0.36, 0.24, 0.15), "bark_white": Color(0.88, 0.86, 0.8), "bark_mark": Color(0.12, 0.11, 0.1),
	"rock": Color(0.55, 0.54, 0.5), "char": Color(0.08, 0.07, 0.06), "ember": Color(0.9, 0.3, 0.05),
}

static var _meshes := {}  # model name -> Mesh
static var _mats := {}    # key -> Material

var game: Node
var trees := {}          # Vector2i -> MeshInstance3D
var tree_state := {}     # Vector2i -> 0 healthy, 1 burnt
var bushes := {}         # Vector2i -> Array[MeshInstance3D]
var bush_state := {}     # Vector2i -> 0 healthy, 1 burnt
var rocks: Array = []
var tuft_mm: MultiMesh
var tuft_index := {}     # Vector2i -> first instance index
var tuft_xforms: Array[Transform3D] = []
var tuft_burnt := {}     # Vector2i -> bool


func setup(g: Node, avoid: Dictionary) -> void:
	game = g
	_load()
	var rng := RandomNumberGenerator.new()
	rng.seed = g.rng.randi()

	var grid = g.grid
	var yard: Array[Vector2i] = []
	for i in grid.mat.size():
		if grid.mat[i] == D.Mat.YARD and not grid.water_at.has(grid.cell_of(i)) and not grid.path_set.has(grid.cell_of(i)):
			yard.append(grid.cell_of(i))

	for c in yard:
		var base: Vector3 = g.cell_to_world(c)
		if avoid.has(c):
			continue  # keep door and garage approaches clear
		if grid.island_set.has(c):
			_plant_island(grid, c, rng)
			continue
		if grid.garden_set.has(c):
			_plant_garden(c, base, rng)
			continue
		if rng.randf() < (PARK_TREE_CHANCE if grid.green_set.has(c) else TREE_CHANCE):
			var model: String = TREE_MODELS[rng.randi_range(0, TREE_MODELS.size() - 1)]
			var t := _plant(model, rng)
			t.position = base + Vector3(rng.randf_range(-0.35, 0.35), 0, rng.randf_range(-0.35, 0.35))
			var s := rng.randf_range(0.85, 1.2)
			t.scale = Vector3(s, s * rng.randf_range(0.9, 1.1), s)
			add_child(t)
			trees[c] = t
			tree_state[c] = 0
		elif rng.randf() < BUSH_CHANCE:
			var list: Array = []
			for n in rng.randi_range(1, 2):
				var model := "bush_flower" if rng.randf() < 0.35 else "bush_a"
				var b := _plant(model, rng)
				b.position = base + Vector3(rng.randf_range(-0.6, 0.6), 0, rng.randf_range(-0.6, 0.6))
				var s := rng.randf_range(0.8, 1.25)
				b.scale = Vector3(s, s, s)
				add_child(b)
				list.append(b)
			bushes[c] = list
			bush_state[c] = 0
		if rng.randf() < ROCK_CHANCE:
			var r := _plant("rock_a" if rng.randf() < 0.5 else "rock_b", rng)
			r.position = base + Vector3(rng.randf_range(-0.75, 0.75), 0, rng.randf_range(-0.75, 0.75))
			var s := rng.randf_range(0.7, 1.4)
			r.scale = Vector3(s, s, s)
			add_child(r)
			rocks.append(r)

	# Grass tufts: one MultiMesh for the whole block; the instance colour tints each tuft.
	tuft_mm = MultiMesh.new()
	tuft_mm.transform_format = MultiMesh.TRANSFORM_3D
	tuft_mm.use_colors = true
	tuft_mm.mesh = _tuft_mesh()
	tuft_mm.instance_count = yard.size() * TUFTS_PER_TILE
	var k := 0
	for c in yard:
		tuft_index[c] = k
		var base: Vector3 = g.cell_to_world(c)
		for n in TUFTS_PER_TILE:
			var pos := off_walk(grid, c, base, base + Vector3(rng.randf_range(-0.95, 0.95), 0.0, rng.randf_range(-0.95, 0.95)), 0.05)
			var s := rng.randf_range(0.75, 1.45)
			var basis := Basis.from_euler(Vector3(rng.randf_range(-0.15, 0.15), rng.randf() * TAU, rng.randf_range(-0.15, 0.15)))
			var xf := Transform3D(basis.scaled(Vector3(s, s * rng.randf_range(0.8, 1.2), s)), pos)
			if g.bare_tiles.has(c):
				xf = Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), pos)  # paved in front of a door: no tufts
			tuft_xforms.append(xf)
			tuft_mm.set_instance_transform(k, xf)
			tuft_mm.set_instance_color(k, Color(0.25, 0.48, 0.17).lerp(Color(0.45, 0.6, 0.2), rng.randf()))
			k += 1
	# Trees, bushes and rocks stay off the sidewalk strips.
	for ch in get_children():
		if ch is Node3D:
			var cc: Vector2i = g.world_to_cell(ch.position)
			if grid.in_bounds(cc):
				ch.position = off_walk(grid, cc, g.cell_to_world(cc), ch.position, 0.3)
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = tuft_mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


## Point `pos` on tile c (centre `base`) moved into the part of the tile behind its
## sidewalks, keeping `margin` metres clear of them.
static func off_walk(grid, c: Vector2i, base: Vector3, pos: Vector3, margin: float) -> Vector3:
	var sides: Array[int] = grid.walk_sides(c)
	if sides.is_empty():
		return pos
	var half: float = D.TILE_M * 0.5
	var lim: float = half - D.SIDEWALK_W - margin  # furthest out from the centre towards the road
	var rel := pos - base
	for k in sides:
		var d: Vector2i = grid.DIRS[k]
		var dv := Vector3(d.x, 0, d.y)
		var u := rel.dot(dv)  # -half .. half
		var u2 := -half + (u + half) * (lim + half) / (2.0 * half)
		rel += dv * (u2 - u)
	return base + rel


## Sync with the fire grid: burnt yard tiles get dead trees, charred bushes and stubble.
func refresh() -> void:
	var grid = game.grid
	for c in trees:
		var t: MeshInstance3D = trees[c]
		t.visible = game.crew_at(c) == null
		var burnt: int = 1 if grid.fuel[grid.idx(c)] <= 0.0 else 0
		if burnt != tree_state[c]:
			tree_state[c] = burnt
			_swap(t, "pine_dead" if t.get_meta("model") == "tree_pine" else "tree_dead")
	for c in bushes:
		var hidden: bool = game.crew_at(c) != null
		var burnt: int = 1 if grid.fuel[grid.idx(c)] <= 0.0 else 0
		for b in bushes[c]:
			(b as MeshInstance3D).visible = not hidden
			if burnt != bush_state[c]:
				_swap(b, "bush_dead")
		bush_state[c] = burnt
	for c in tuft_index:
		var burnt: bool = grid.fuel[grid.idx(c)] <= 0.0
		if tuft_burnt.get(c, false) == burnt:
			continue
		tuft_burnt[c] = burnt
		var start: int = tuft_index[c]
		for n in TUFTS_PER_TILE:
			var xf: Transform3D = tuft_xforms[start + n]
			if burnt:
				xf = Transform3D(xf.basis.scaled(Vector3(1, 0.3, 1)), xf.origin)
				tuft_mm.set_instance_color(start + n, Color(0.08, 0.07, 0.06))
			tuft_mm.set_instance_transform(start + n, xf)


## Garden tile: flower beds (a row of flowering bushes) and now and then a small fruit tree.
func _plant_garden(c: Vector2i, base: Vector3, rng: RandomNumberGenerator) -> void:
	if rng.randf() < GARDEN_TREE_CHANCE:
		var t := _plant("tree_round_b" if rng.randf() < 0.5 else "tree_birch", rng)
		t.position = base + Vector3(rng.randf_range(-0.4, 0.4), 0, rng.randf_range(-0.4, 0.4))
		var s := rng.randf_range(0.6, 0.8)
		t.scale = Vector3(s, s, s)
		add_child(t)
		trees[c] = t
		tree_state[c] = 0
	var list: Array = []
	var along_x := rng.randf() < 0.5
	var side := rng.randf_range(-0.6, 0.6)
	for n in 3:
		var b := _plant("bush_flower" if rng.randf() < 0.8 else "bush_a", rng)
		var u := -0.6 + n * 0.6 + rng.randf_range(-0.08, 0.08)
		b.position = base + (Vector3(u, 0, side) if along_x else Vector3(side, 0, u))
		var s := rng.randf_range(0.55, 0.8)
		b.scale = Vector3(s, s, s)
		add_child(b)
		list.append(b)
	bushes[c] = list
	bush_state[c] = 0


# ---------------------------------------------------------------- kit

static func _load() -> void:
	if not _meshes.is_empty():
		return
	var root := (load(KIT_PATH) as PackedScene).instantiate()
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		_meshes[String(mi.name)] = (mi as MeshInstance3D).mesh
	root.free()


static func _mat(key: String, c: Color, emissive := false) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.85
	if emissive:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = 2.5
	_mats[key] = m
	return m


## New plant instance with its foliage and flowers coloured from the palettes.
## A turning circle's island: one tree in its middle (planted from its first tile).
func _plant_island(grid, c: Vector2i, rng: RandomNumberGenerator) -> void:
	for ci in grid.circles:
		var isl: Array = ci.island
		if isl.is_empty() or isl[0] != c:
			continue
		var mid := Vector3.ZERO
		for t: Vector2i in isl:
			mid += game.cell_to_world(t)
		var t := _plant(TREE_MODELS[0], rng)
		t.position = mid / isl.size()
		t.scale = Vector3.ONE * 0.7  # a young tree: its crown stays over the island
		add_child(t)
		trees[c] = t
		tree_state[c] = 0


func _plant(model: String, rng: RandomNumberGenerator) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.set_meta("model", model)
	var autumn := rng.randf() < 0.08
	mi.set_meta("leaf", LEAF_COLORS.size() - 1 if autumn else rng.randi_range(0, LEAF_COLORS.size() - 2))
	mi.set_meta("flower", rng.randi_range(0, FLOWER_COLORS.size() - 1))
	mi.rotation.y = rng.randf() * TAU
	_swap(mi, model)
	return mi


func _swap(mi: MeshInstance3D, model: String) -> void:
	mi.mesh = _meshes[model]
	var leaf: Color = LEAF_COLORS[mi.get_meta("leaf")]
	for s in mi.mesh.get_surface_count():
		var src := mi.mesh.surface_get_material(s)
		var part: String = src.resource_name if src else ""
		var m: Material
		match part:
			"leaf":
				m = _mat("leaf%d" % mi.get_meta("leaf"), leaf)
			"leaf_hi":
				m = _mat("leaf_hi%d" % mi.get_meta("leaf"), leaf.lightened(0.2))
			"flower":
				m = _mat("flower%d" % mi.get_meta("flower"), FLOWER_COLORS[mi.get_meta("flower")])
			"ember":
				m = _mat("ember", PART_COLORS.ember, true)
			_:
				m = _mat(part, PART_COLORS.get(part, Color(1, 0, 1)))
		mi.set_surface_override_material(s, m)


## The tuft model merged into one surface, tinted by the MultiMesh instance colour.
static func _tuft_mesh() -> ArrayMesh:
	var src: Mesh = _meshes["tuft"]
	var mesh := ArrayMesh.new()
	for s in src.get_surface_count():
		var arr := src.surface_get_arrays(s)
		var clean := []
		clean.resize(Mesh.ARRAY_MAX)
		clean[Mesh.ARRAY_VERTEX] = arr[Mesh.ARRAY_VERTEX]
		clean[Mesh.ARRAY_NORMAL] = arr[Mesh.ARRAY_NORMAL]
		clean[Mesh.ARRAY_INDEX] = arr[Mesh.ARRAY_INDEX]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, clean)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.9
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED  # blades are open spikes
	for s in mesh.get_surface_count():
		mesh.surface_set_material(s, mat)
	return mesh
