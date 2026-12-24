extends Node3D
## Low-poly vegetation on yard tiles, from the Blender kit
## (tools/blender/make_vegetation_kit.py -> assets/vegetation/vegetation_kit.glb):
## trees (round, tall round, pine, birch), bushes (some flowering), rocks, and many
## grass tufts (a MultiMesh per patch of the map, so grass out of view costs nothing). Burnt tiles swap trees and bushes for charred dead
## versions and flatten the grass to stubble. A hose crew standing on a tile hides
## that tile's tree and bushes.
## Trees are at real size: each is fitted to its spot (_fit_tree) so no part of it reaches into a
## building, the station or the hospital below that tile's height; a wide tree that doesn't fit is
## shrunk, swapped for the slim column tree, or left out for a bush.

const D = preload("res://scripts/core/game_data.gd")

const KIT_PATH := "res://assets/vegetation/vegetation_kit.glb"
const TUFTS_PER_TILE := 8  # was 14: fewer, slightly bigger tufts (43% fewer grass triangles)
const WILD_TUFTS := 4  # on open country, WILD_FROM tiles or more from any street or building
const WILD_FROM := 5
const PATCH := 12      # side of a grass patch, tiles
const CROP_ROWS := 4       # rows of crops on a field tile, two pieces of 1 unit each
const GREEN_HEIGHT := 0.55 # young green crops, of the ripe ones'
## Trees are at real height (6-9 m) with crowns wider than a tile: fewer of them than of the small
## ones they replaced, so streets, houses and incidents stay in view.
const TREE_CHANCE := 0.14
const WOOD_TREE_CHANCE := 0.5
const OPEN_TREE_CHANCE := 0.06  # open country of a map with woods
const PARK_TREE_CHANCE := 0.3  # the station park is wooded
const BUSH_CHANCE := 0.3
const ROCK_CHANCE := 0.1
const GARDEN_TREE_CHANCE := 0.15
const TREE_MODELS := ["tree_round_a", "tree_round_b", "tree_pine", "tree_birch"]
const SLIM_TREE := "tree_column"  # never rolled: the fallback where a wide tree would touch a wall
const BAND := 0.3       # height band of a tree's width profile, units
const WALL_GAP := 0.06  # space kept between a tree and a wall
const TALL := 99.0      # station and hospital tiles: nothing may overhang them
const LEAF_COLORS := [Color(0.2, 0.45, 0.18), Color(0.26, 0.52, 0.2), Color(0.18, 0.4, 0.22),
	Color(0.32, 0.5, 0.16), Color(0.55, 0.5, 0.15)]  # last one: an early-autumn tree now and then
const FLOWER_COLORS := [Color(0.95, 0.45, 0.6), Color(0.98, 0.85, 0.3), Color(0.95, 0.95, 0.92)]
const PART_COLORS := {
	"trunk": Color(0.36, 0.24, 0.15), "bark_white": Color(0.88, 0.86, 0.8), "bark_mark": Color(0.12, 0.11, 0.1),
	"rock": Color(0.55, 0.54, 0.5), "char": Color(0.08, 0.07, 0.06), "ember": Color(0.9, 0.3, 0.05),
	"wood": Color(0.86, 0.7, 0.47),
}

static var _meshes := {}  # model name -> Mesh
static var _profiles := {}  # model name -> PackedFloat32Array: widest radius from the trunk per BAND
static var _mats := {}    # key -> Material

var game: Node
var trees := {}          # Vector2i -> MeshInstance3D
var tree_state := {}     # Vector2i -> 0 healthy, 1 burnt
var bushes := {}         # Vector2i -> Array[MeshInstance3D]
var bush_state := {}     # Vector2i -> 0 healthy, 1 burnt
var rocks: Array = []
var tuft_patches := {}   # _patch_of(tile) -> MultiMesh; crops have patches of their own
var _field := {}         # field tile -> its field's number
var tuft_index := {}     # Vector2i -> [first in tuft_xforms, first in its patch, how many]
var tuft_xforms: Array[Transform3D] = []
var tuft_colors: Array[Color] = []
var felled := {}  # Vector2i -> what a fallen tree's tile needs to stand it up again (fell, replant)  # each tuft's own green (back when burnt grass grows again)
var tuft_burnt := {}     # Vector2i -> bool
var _under := {}         # tiles whose tree and bushes a crew hides now


func setup(g: Node, avoid: Dictionary) -> void:
	game = g
	_load()
	var rng := RandomNumberGenerator.new()
	rng.seed = g.rng.randi()

	var grid = g.grid
	var yard: Array[Vector2i] = []
	for i in grid.mat.size():
		if grid.mat[i] == D.Mat.YARD and not grid.water_at.has(grid.cell_of(i)) and not grid.path_set.has(grid.cell_of(i)) \
				and not grid.dirt_set.has(grid.cell_of(i)):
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
		if grid.field_set.has(c):
			continue  # crops only (the tufts below)
		var planted := false
		var chance := PARK_TREE_CHANCE if grid.green_set.has(c) else TREE_CHANCE
		if grid.wood_set.has(c):
			chance = WOOD_TREE_CHANCE
		elif not grid.wood_set.is_empty() and _wild(grid, c):
			chance = OPEN_TREE_CHANCE
		if rng.randf() < chance and not _by_footpath(grid, c):
			var model: String = TREE_MODELS[rng.randi_range(0, TREE_MODELS.size() - 1)]
			var p := base + Vector3(rng.randf_range(-0.35, 0.35), 0, rng.randf_range(-0.35, 0.35))
			var s := rng.randf_range(0.85, 1.2)
			var fit := _fit_tree(c, base, model, s, rng.randf_range(0.9, 1.1), p)
			if not fit.is_empty():
				_plant_fitted(c, fit, rng)
				planted = true
		if not planted and rng.randf() < BUSH_CHANCE:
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

	_number_fields(grid)
	# Grass tufts: one MultiMesh per patch; the instance colour tints each tuft.
	var in_patch := {}  # patch -> tufts in it
	var k := 0
	for c in yard:
		var n: int = CROP_ROWS * 2 if _field.has(c) else (WILD_TUFTS if _wild(grid, c) else TUFTS_PER_TILE)
		var first: int = in_patch.get(_patch_of(c), 0)
		tuft_index[c] = [k, first, n]
		in_patch[_patch_of(c)] = first + n
		k += n
	var tuft_mesh := _tint_mesh("tuft")
	var crop_mesh := _tint_mesh("crop")
	for p: Vector3i in in_patch:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = crop_mesh if p.z == 1 else tuft_mesh
		mm.instance_count = in_patch[p]
		tuft_patches[p] = mm
	for c in yard:
		var mm: MultiMesh = tuft_patches[_patch_of(c)]
		var base: Vector3 = g.cell_to_world(c)
		for n: int in tuft_index[c][2]:
			var pos := off_walk(grid, c, base, base + Vector3(rng.randf_range(-0.95, 0.95), 0.0, rng.randf_range(-0.95, 0.95)), 0.05)
			var s := rng.randf_range(0.75, 1.45)
			var basis := Basis.from_euler(Vector3(rng.randf_range(-0.15, 0.15), rng.randf() * TAU, rng.randf_range(-0.15, 0.15)))
			var xf := Transform3D(basis.scaled(Vector3(s, s * rng.randf_range(0.8, 1.2), s)), pos)
			if g.bare_tiles.has(c):
				xf = Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), pos)  # paved in front of a door: no tufts
			var green: bool = _field.has(c) and not ripe(c)  # one field in three is not ripe yet
			if _field.has(c):  # crops stand in rows, two pieces to a row
				var row := base + Vector3(-0.75 + 0.5 * (n % CROP_ROWS), 0.0, -0.5 if n < CROP_ROWS else 0.5)
				var h := rng.randf_range(0.88, 1.12) * (GREEN_HEIGHT if green else 1.0)
				xf = Transform3D(Basis(Vector3.UP, PI if rng.randf() < 0.5 else 0.0).scaled(Vector3(1, h, 1)), row)
			tuft_xforms.append(xf)
			mm.set_instance_transform(tuft_index[c][1] + n, xf)
			var col := Color(0.25, 0.48, 0.17).lerp(Color(0.45, 0.6, 0.2), rng.randf())
			if _field.has(c):
				col = Color(0.38, 0.62, 0.2).lerp(Color(0.48, 0.7, 0.25), rng.randf()) if green \
					else Color(0.84, 0.64, 0.22).lerp(Color(0.95, 0.77, 0.33), rng.randf())
			tuft_colors.append(col)
			mm.set_instance_color(tuft_index[c][1] + n, col)
	# Trees, bushes and rocks stay off the sidewalk strips (fitted trees already are).
	for ch in get_children():
		if ch is Node3D and not ch.has_meta("fitted"):
			var cc: Vector2i = g.world_to_cell(ch.position)
			if grid.in_bounds(cc):
				ch.position = off_walk(grid, cc, g.cell_to_world(cc), ch.position, 0.3)
	for p: Vector3i in tuft_patches:
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = tuft_patches[p]
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)


## Tile c is part of a field of ripe crops, dry enough to burn as one.
func ripe(c: Vector2i) -> bool:
	return _field.has(c) and int(_field[c]) % 3 != 1


## The patch tile c's grass belongs to; z is 1 for crops.
func _patch_of(c: Vector2i) -> Vector3i:
	return Vector3i(c.x / PATCH, c.y / PATCH, 1 if _field.has(c) else 0)


## Numbers the fields: tiles side by side are one field.
func _number_fields(grid) -> void:
	var count := 0
	for c: Vector2i in grid.field_set:
		if _field.has(c):
			continue
		var queue: Array[Vector2i] = [c]
		_field[c] = count
		while not queue.is_empty():
			var t: Vector2i = queue.pop_back()
			for d: Vector2i in grid.DIRS:
				if grid.field_set.has(t + d) and not _field.has(t + d):
					_field[t + d] = count
					queue.append(t + d)
		count += 1


## Within OPEN_BY_PATH tiles of a footpath: no trees there, so that it stays in view.
const OPEN_BY_PATH := 4


static func _by_footpath(grid, c: Vector2i) -> bool:
	return grid.dirt_set.keys().any(func(t: Vector2i) -> bool: return maxi(absi(t.x - c.x), absi(t.y - c.y)) <= OPEN_BY_PATH)


## Open country: no street and no building within WILD_FROM tiles of c.
static func _wild(grid, c: Vector2i) -> bool:
	for y in range(1 - WILD_FROM, WILD_FROM):
		for x in range(1 - WILD_FROM, WILD_FROM):
			var n := c + Vector2i(x, y)
			if grid.in_bounds(n) and grid.mat[grid.idx(n)] != D.Mat.YARD:
				return false
	return true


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


## Sync with the fire grid: burnt yard tiles get dead trees, charred bushes and stubble. Burnt grass that
## grows again (grass_fire.gd) gets its tufts back; dead trees and bushes stay dead. `changed`: the tiles
## (indices) that may have changed since the last time, null for the whole map.
func refresh(changed: Variant = null) -> void:
	_hide_under_crews(changed == null)
	var grid = game.grid
	if changed == null:
		for c in trees:
			_refresh_tree(c)
		for c in bushes:
			_refresh_bushes(c)
		for c in tuft_index:
			_refresh_tufts(c)
		return
	for i: int in changed:
		var c: Vector2i = grid.cell_of(i)
		if trees.has(c):
			_refresh_tree(c)
		if bushes.has(c):
			_refresh_bushes(c)
		if tuft_index.has(c):
			_refresh_tufts(c)


## The tree and bushes on a tile where a crew stands are hidden.
func _hide_under_crews(everywhere: bool) -> void:
	var under := {}
	for t in game.crews:
		for c: Vector2i in [t.cell, t.dest] if "dest" in t else [t.cell]:
			if (trees.has(c) or bushes.has(c)) and game.crew_at(c) != null:
				under[c] = true
	var look: Dictionary = under.merged(_under)
	if everywhere:
		look.merge(trees)
		look.merge(bushes)
	for c: Vector2i in look:
		if trees.has(c):
			(trees[c] as MeshInstance3D).visible = not under.has(c)
		for b in bushes.get(c, []):
			(b as MeshInstance3D).visible = not under.has(c)
	_under = under


func _refresh_tree(c: Vector2i) -> void:
	if tree_state[c] == 0 and game.grid.fuel[game.grid.idx(c)] <= 0.0:
		tree_state[c] = 1
		_swap(trees[c], _dead_of(str(trees[c].get_meta("model"))))


func _refresh_bushes(c: Vector2i) -> void:
	if bush_state[c] == 0 and game.grid.fuel[game.grid.idx(c)] <= 0.0:
		bush_state[c] = 1
		for b in bushes[c]:
			_swap(b, "bush_dead")


func _refresh_tufts(c: Vector2i) -> void:
	var burnt: bool = game.grid.fuel[game.grid.idx(c)] <= 0.0
	if tuft_burnt.get(c, false) == burnt:
		return
	tuft_burnt[c] = burnt
	var start: int = tuft_index[c][0]
	var mm: MultiMesh = tuft_patches[_patch_of(c)]
	var first: int = tuft_index[c][1]
	for n: int in tuft_index[c][2]:
		var xf: Transform3D = tuft_xforms[start + n]
		if burnt:
			xf = Transform3D(xf.basis.scaled(Vector3(1, 0.3, 1)), xf.origin)
			mm.set_instance_color(first + n, Color(0.08, 0.07, 0.06))
		else:
			mm.set_instance_color(first + n, tuft_colors[start + n])
		mm.set_instance_transform(first + n, xf)


## Garden tile: flower beds (a row of flowering bushes) and now and then a small fruit tree.
func _plant_garden(c: Vector2i, base: Vector3, rng: RandomNumberGenerator) -> void:
	if rng.randf() < GARDEN_TREE_CHANCE:
		var model := "tree_round_b" if rng.randf() < 0.5 else "tree_birch"
		var p := base + Vector3(rng.randf_range(-0.4, 0.4), 0, rng.randf_range(-0.4, 0.4))
		var fit := _fit_tree(c, base, model, rng.randf_range(0.6, 0.8), 1.0, p)
		if not fit.is_empty():
			_plant_fitted(c, fit, rng)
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


# ---------------------------------------------------------------- fitting trees to their spot

## The burnt version of tree model `model`.
static func _dead_of(model: String) -> String:
	match model:
		"tree_pine":
			return "pine_dead"
		SLIM_TREE:
			return "column_dead"
	return "tree_dead"


## Plant the tree _fit_tree picked on tile c.
func _plant_fitted(c: Vector2i, fit: Dictionary, rng: RandomNumberGenerator) -> void:
	var t := _plant(fit.model, rng)
	t.position = fit.pos
	t.scale = Vector3(fit.s, fit.s * fit.sy, fit.s)
	t.set_meta("fitted", true)
	add_child(t)
	trees[c] = t
	tree_state[c] = 0


## A tree for yard tile c (centre `base`) that touches no building: {model, pos, s, sy}, or {} if even
## the slim tree doesn't fit. Tries the rolled model at scale s (height s * sy) at point p, then other
## points pushed away from the walls, then the model at 0.8 s, then the slim column tree.
func _fit_tree(c: Vector2i, base: Vector3, model: String, s: float, sy: float, p: Vector3) -> Dictionary:
	var obs := obstacles(c)
	var grid = game.grid
	var spots: Array[Vector3] = [off_walk(grid, c, base, p, 0.3)]
	var away := Vector3.ZERO
	for o in obs:
		var q := _closest(o.rect, base)
		var d := Vector3(base.x - q.x, 0.0, base.z - q.y)
		if d.length() > 0.001:
			away += d.normalized() / maxf(d.length(), 0.2)
	if away.length() > 0.001:
		for k in [0.4, 0.65, 0.85]:
			spots.append(off_walk(grid, c, base, base + away.normalized() * k, 0.3))
	for tryit in [[model, s], [model, s * 0.8], [SLIM_TREE, s], [SLIM_TREE, s * 0.8]]:
		for q in spots:
			if fits(tryit[0], tryit[1], sy, q, obs):
				return {"model": tryit[0], "pos": q, "s": tryit[1], "sy": sy}
	return {}


## Building, station and hospital tiles within 2 tiles of c: [{rect (Rect2 in x/z), h (height)}].
func obstacles(c: Vector2i) -> Array:
	var grid = game.grid
	var out: Array = []
	var half: float = D.TILE_M * 0.5
	for y in range(c.y - 2, c.y + 3):
		for x in range(c.x - 2, c.x + 3):
			var n := Vector2i(x, y)
			if not grid.in_bounds(n):
				continue
			var i: int = grid.idx(n)
			var h := -1.0
			if grid.station_set.has(n) or grid.hospital_set.has(n):
				h = TALL
			elif grid.bld[i] >= 0:
				h = game.tile_tops[i] if i < game.tile_tops.size() else TALL
			if h > 0.0:
				var w: Vector3 = game.cell_to_world(n)
				out.append({"rect": Rect2(w.x - half, w.z - half, 2.0 * half, 2.0 * half), "h": h})
	return out


## Model `model` at scale s (height s * sy) with its trunk at p stays WALL_GAP clear of every obstacle
## below that obstacle's height (it may reach over lower roofs).
static func fits(model: String, s: float, sy: float, p: Vector3, obs: Array) -> bool:
	var prof := profile(model)
	for o in obs:
		var q := _closest(o.rect, p)
		var d := Vector2(p.x - q.x, p.z - q.y).length() - WALL_GAP
		for b in prof.size():
			if b * BAND * s * sy >= float(o.h):
				break
			if prof[b] * s > d:
				return false
	return true


## The point of rect r (x/z) closest to p.
static func _closest(r: Rect2, p: Vector3) -> Vector2:
	return Vector2(clampf(p.x, r.position.x, r.end.x), clampf(p.z, r.position.y, r.end.y))


## Widest radius of model `model` from its trunk axis in each BAND of height (unscaled).
static func profile(model: String) -> PackedFloat32Array:
	if _profiles.has(model):
		return _profiles[model]
	_load()
	var out := PackedFloat32Array()
	var mesh: Mesh = _meshes[model]
	for k in mesh.get_surface_count():
		var verts: PackedVector3Array = mesh.surface_get_arrays(k)[Mesh.ARRAY_VERTEX]
		for v in verts:
			var b := maxi(0, int(v.y / BAND))
			if b >= out.size():
				out.resize(b + 1)
			out[b] = maxf(out[b], Vector2(v.x, v.z).length())
	_profiles[model] = out
	return out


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
			"trunk":
				var bark: String = mi.get_meta("bark", "trunk")  # (a piece cut from a birch is white)
				m = _mat(bark, PART_COLORS[bark])
			_:
				m = _mat(part, PART_COLORS.get(part, Color(1, 0, 1)))
		mi.set_surface_override_material(s, m)


## Fallen tree (fallen_tree.gd): tree c snaps in a storm. It leaves the vegetation (no more burnt swap,
## no hiding under crews) and is handed over, still in this node, for the caller to reparent; a stump
## stands where it grew (felled[c] keeps what replant needs). Null if there is no tree on c.
func fell(c: Vector2i) -> MeshInstance3D:
	var t: MeshInstance3D = trees.get(c)
	if t == null:
		return null
	trees.erase(c)
	tree_state.erase(c)
	var st := piece("stump", t)
	st.position = t.position
	st.rotation.y = t.rotation.y
	st.scale = Vector3.ONE * clampf(t.scale.x, 0.8, 1.2)
	add_child(st)
	felled[c] = {"stump": st, "xf": t.transform, "model": t.get_meta("model"), "leaf": t.get_meta("leaf", 0),
		"flower": t.get_meta("flower", 0), "fitted": t.get_meta("fitted", false)}
	return t


## The tree felled on c stands again as it grew, its stump gone (the debug test map: a fallen tree call
## there can come again). False if no tree was felled on c.
func replant(c: Vector2i) -> bool:
	if not felled.has(c):
		return false
	var info: Dictionary = felled[c]
	felled.erase(c)
	if is_instance_valid(info.stump):
		info.stump.queue_free()
	var mi := MeshInstance3D.new()
	mi.set_meta("model", info.model)
	mi.set_meta("leaf", info.leaf)
	mi.set_meta("flower", info.flower)
	if info.fitted:
		mi.set_meta("fitted", true)
	_swap(mi, info.model)
	mi.transform = info.xf
	add_child(mi)
	trees[c] = mi
	tree_state[c] = 0
	return true


## A new instance of kit model `model` (log, brush, stump) with the leaf colours and bark of tree `like`.
func piece(model: String, like: Node3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.set_meta("model", model)
	mi.set_meta("leaf", like.get_meta("leaf", 0) if like else 0)
	mi.set_meta("flower", 0)
	mi.set_meta("bark", _bark_of(like))
	_swap(mi, model)
	return mi


## The bark part of tree `like` ("bark_white" for a birch, else "trunk"): a log or stump cut from it
## keeps that bark.
static func _bark_of(like: Node3D) -> String:
	var mesh: Mesh = like.mesh if like is MeshInstance3D else null
	if mesh:
		for s in mesh.get_surface_count():
			var m := mesh.surface_get_material(s)
			if m and m.resource_name == "bark_white":
				return "bark_white"
	return "trunk"


## A grass or crop model without its own colours, tinted by the MultiMesh instance colour; the stalks of
## crops are a shade darker than the ears.
static func _tint_mesh(model: String) -> ArrayMesh:
	var src: Mesh = _meshes[model]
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
	var stalks: StandardMaterial3D = mat.duplicate()
	stalks.albedo_color = Color(0.74, 0.74, 0.66)
	for s in mesh.get_surface_count():
		var part := src.surface_get_material(s)
		mesh.surface_set_material(s, stalks if part and part.resource_name == "stalks" else mat)
	return mesh
