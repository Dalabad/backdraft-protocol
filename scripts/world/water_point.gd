extends Node3D
## Static water source on the map: a hydrant on a road tile or a pond in a yard.
## Always charged; feeds a limited number of supply lines (outlets).

const D = preload("res://scripts/core/game_data.gd")
const NoiseTex = preload("res://scripts/fx/noise_tex.gd")
const WaterShader = preload("res://shaders/water_body.gdshader")

var game: Node
var cell := Vector2i.ZERO
var kind: int = D.Src.HYDRANT
var wet := true
## A hydrant knocked open (flood.gd): it gushes water and feeds no supply line until a crew shuts it.
var broken := false
## Hydrants stand on the kerb: offset from the tile centre toward the verge.
var kerb_offset := Vector3.ZERO
var pond_offset := Vector3.ZERO  # pond centre: moved off the sidewalk strip of its tile
## Lake tiles: direction toward the nearest shore (hose lines dip in from there).
var shore_dir := Vector3.ZERO


func setup(g: Node, c: Vector2i, k: int) -> void:
	game = g
	cell = c
	kind = k
	position = game.cell_to_world(c)
	if kind == D.Src.HYDRANT:
		kerb_offset = _kerb_side() * (game.TILE * 0.4)
		_build_hydrant()
	elif kind == D.Src.LAKE:
		_build_lake()
	else:
		_build_pond()


func display_name() -> String:
	return tr(D.SRC_NAMES[kind])


## The source's name inside a sentence ("driving to the hydrant"): lower case in English.
func supply_name() -> String:
	return tr(["supply.hydrant", "supply.pond", "supply.lake"][kind])


func max_outlets() -> int:
	if broken:
		return 0
	match kind:
		D.Src.HYDRANT: return D.OUTLETS_HYDRANT
		D.Src.LAKE: return D.OUTLETS_LAKE
	return D.OUTLETS_POND


## Unit vector from the tile centre toward the neighbouring verge (yard/building),
## or toward the map edge when the road runs along it.
func _kerb_side() -> Vector3:
	var g = game.grid
	for d in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0)]:
		var n: Vector2i = cell + d
		if g.in_bounds(n) and g.mat[g.idx(n)] != D.Mat.ROAD:
			return Vector3(d.x, 0, d.y)
	for d in [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(1, 0)]:
		if not g.in_bounds(cell + d):
			return Vector3(d.x, 0, d.y)
	return Vector3(0.55, 0, 0.55) / 0.8


## World point where supply lines attach.
func hose_anchor() -> Vector3:
	if kind == D.Src.LAKE:
		return global_position + shore_dir * (game.TILE * 0.35) + Vector3(0, 0.05, 0)
	return global_position + (kerb_offset + Vector3(0, 0.25, 0) if kind == D.Src.HYDRANT else pond_offset + Vector3(0, 0.05, 0))


func _build_hydrant() -> void:
	# Stands on the kerb at the road side, not in the lane.
	var root := Node3D.new()
	root.position = kerb_offset
	add_child(root)
	var red: StandardMaterial3D = game.make_mat(Color(0.85, 0.12, 0.1))
	var body := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.14
	cm.bottom_radius = 0.17
	cm.height = 0.55
	cm.radial_segments = 8
	body.mesh = cm
	body.position.y = 0.275
	body.material_override = red
	root.add_child(body)
	var cap := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.16
	sm.height = 0.22
	sm.radial_segments = 8
	sm.rings = 3
	cap.mesh = sm
	cap.position.y = 0.56
	cap.material_override = red
	root.add_child(cap)
	for sx in [-1.0, 1.0]:
		var n := MeshInstance3D.new()
		var nm := CylinderMesh.new()
		nm.top_radius = 0.06
		nm.bottom_radius = 0.06
		nm.height = 0.16
		nm.radial_segments = 6
		n.mesh = nm
		n.rotation_degrees.z = 90
		n.position = Vector3(sx * 0.18, 0.36, 0)
		n.material_override = game.make_mat(Color(0.85, 0.8, 0.75))
		root.add_child(n)


## A round pond, kept off the 1 m sidewalk strip its tile has along any road side:
## it fills what is left of the tile (an oval when one side is sidewalk).
func _build_pond() -> void:
	var half: float = game.TILE * 0.5
	var lo := Vector2(-half, -half)
	var hi := Vector2(half, half)
	# Pond tiles side by side make one pool, built by the group's first tile (top left).
	var group := _pond_group()
	if group.size() > 1:
		var first := group[0]
		var last := group[0]
		for t in group:
			first = Vector2i(mini(first.x, t.x), mini(first.y, t.y))
			last = Vector2i(maxi(last.x, t.x), maxi(last.y, t.y))
		lo = Vector2(first - cell) * game.TILE - Vector2(half, half)
		hi = Vector2(last - cell) * game.TILE + Vector2(half, half)
		if cell != first:
			pond_offset = Vector3((lo.x + hi.x) * 0.5, 0, (lo.y + hi.y) * 0.5)
			return  # (its water point stays: engines hook up at any of its tiles)
	var walk := D.SIDEWALK_W + 0.08
	for k in (game.grid.walk_sides(cell) if group.size() == 1 else []):
		var d: Vector2i = game.grid.DIRS[k]
		if d.x > 0: hi.x = half - walk
		if d.x < 0: lo.x = -half + walk
		if d.y > 0: hi.y = half - walk
		if d.y < 0: lo.y = -half + walk
	var mid := (lo + hi) * 0.5
	var fit := Vector2((hi.x - lo.x) * 0.5 / 0.98, (hi.y - lo.y) * 0.5 / 0.98)  # rim outer radius 0.98
	fit = fit.clamp(Vector2(0.3, 0.3), Vector2(1.0, 1.0) * maxf(1.0, (hi - lo).length() / game.TILE))
	pond_offset = Vector3(mid.x, 0, mid.y)
	var pond := Node3D.new()
	pond.position = pond_offset
	pond.scale = Vector3(fit.x, 1.0, fit.y)
	add_child(pond)
	var water := MeshInstance3D.new()
	var wm := CylinderMesh.new()
	wm.top_radius = 0.85
	wm.bottom_radius = 0.85
	wm.height = 0.04
	wm.radial_segments = 48
	water.mesh = wm
	water.position.y = 0.03
	water.material_override = _get_water_mat()
	water.set_instance_shader_parameter("disc", 1.0)
	water.set_instance_shader_parameter("radius", wm.top_radius)
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pond.add_child(water)
	var rim := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.82
	tm.outer_radius = 0.98
	tm.rings = 48
	tm.ring_segments = 5
	rim.mesh = tm
	rim.position.y = 0.04
	rim.material_override = game.make_mat(Color(0.55, 0.55, 0.52))
	pond.add_child(rim)


static var _water_mat: ShaderMaterial


## The open water of every pond and lake (water_body.gdshader); each mesh gives its own shore through
## instance parameters.
static func _get_water_mat() -> ShaderMaterial:
	if _water_mat == null:
		_water_mat = ShaderMaterial.new()
		_water_mat.shader = WaterShader
		_water_mat.set_shader_parameter("noise_texture", NoiseTex.get_tex(43, 6.0))
	return _water_mat


## One tile of a lake: open water that joins its lake neighbours seamlessly,
## a sandy bank with stones along the shore sides (drawn by the water's shader, with
## rounded corners), reeds here and there.
func _build_lake() -> void:
	var g = game.grid
	var half: float = game.TILE * 0.5
	var bank := 0.22
	var shore: Array[Vector2i] = []
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if not g.lake_set.has(cell + d):
			shore.append(d)
			shore_dir += Vector3(d.x, 0, d.y)
	if shore_dir.length() > 0.01:
		shore_dir = shore_dir.normalized()
	# Corners with land only across them (both sides lake): a round tip of bank there.
	var inner := Vector4.ZERO
	var corner := 0
	for dz in [1, -1]:
		for dx in [1, -1]:
			if g.lake_set.has(cell + Vector2i(dx, 0)) and g.lake_set.has(cell + Vector2i(0, dz)) \
					and not g.lake_set.has(cell + Vector2i(dx, dz)):
				inner[corner] = 1.0
			corner += 1
	# Water and bank: one tile-sized sheet; the shader draws the bank on the shore sides.
	var water := MeshInstance3D.new()
	var wm := BoxMesh.new()
	var grow := 1.0 if inner != Vector4.ZERO else 0.0  # room for the bank's fillets round inner corners
	wm.size = Vector3(game.TILE + grow, 0.04, game.TILE + grow)
	water.mesh = wm
	water.position = Vector3(0, 0.02, 0)
	water.material_override = _get_water_mat()
	water.set_instance_shader_parameter("half_size", Vector2(half, half))
	water.set_instance_shader_parameter("bank", bank)
	water.set_instance_shader_parameter("inner", inner)
	water.set_instance_shader_parameter("shore", Vector4(
		1.0 if shore.has(Vector2i(1, 0)) else 0.0, 1.0 if shore.has(Vector2i(-1, 0)) else 0.0,
		1.0 if shore.has(Vector2i(0, 1)) else 0.0, 1.0 if shore.has(Vector2i(0, -1)) else 0.0))
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water)
	var stone: StandardMaterial3D = game.make_mat(Color(0.55, 0.55, 0.52))
	var rng := RandomNumberGenerator.new()
	rng.seed = cell.x * 7919 + cell.y * 104729
	for d in shore:
		var along_x := d.y != 0
		var strip_at := Vector3(d.x, 0, d.y) * (half - bank * 0.5) + Vector3(0, 0.025, 0)
		# A few stones along the bank.
		for k in rng.randi_range(1, 3):
			var st := MeshInstance3D.new()
			var sp := SphereMesh.new()
			sp.radius = rng.randf_range(0.07, 0.13)
			sp.height = sp.radius * 1.2
			sp.radial_segments = 6
			sp.rings = 3
			st.mesh = sp
			var t := rng.randf_range(-0.85, 0.85) * half
			st.position = strip_at + (Vector3(t, 0.03, 0) if along_x else Vector3(0, 0.03, t))
			st.material_override = stone
			add_child(st)
		# Reeds on some banks.
		if rng.randf() < 0.5:
			var reed_mat: StandardMaterial3D = game.make_mat(Color(0.35, 0.5, 0.2))
			var t0 := rng.randf_range(-0.6, 0.6) * half
			for k in 5:
				var r := MeshInstance3D.new()
				var cm := CylinderMesh.new()
				cm.top_radius = 0.0
				cm.bottom_radius = 0.025
				cm.height = rng.randf_range(0.35, 0.6)
				cm.radial_segments = 4
				r.mesh = cm
				var t := t0 + rng.randf_range(-0.2, 0.2)
				var inward := half - bank - rng.randf_range(0.0, 0.12)
				r.position = Vector3(d.x, 0, d.y) * inward + (Vector3(t, 0, 0) if along_x else Vector3(0, 0, t)) + Vector3(0, cm.height * 0.5, 0)
				r.rotation = Vector3(rng.randf_range(-0.15, 0.15), 0, rng.randf_range(-0.15, 0.15))
				r.material_override = reed_mat
				add_child(r)


## The pond tiles joined to this one (4-neighbours), this one included.
func _pond_group() -> Array[Vector2i]:
	var grid = game.grid
	var out: Array[Vector2i] = [cell]
	var k := 0
	while k < out.size():
		var c := out[k]
		k += 1
		for d: Vector2i in grid.DIRS:
			var n: Vector2i = c + d
			if not out.has(n) and grid.water_at.get(n, -1) == D.Src.POND:
				out.append(n)
	return out
