extends Node3D
## The number of a vehicle's bay on its roof: the key that selects it, readable from the game's high
## camera. A thin plate of plain geometry lying on the roof, a child of the vehicle's body, so it drives,
## turns and leans with it and takes light and shadow like the paint. Solid meshes rather than a Decal
## or a see-through label: they work in every renderer, keep their edges smooth (MSAA) and need no sorting.
## Ink on gold with an ink rim, like the number on the bay's card, stands out on red, white and dark roofs.

const D = preload("res://scripts/core/game_data.gd")
const FONT := preload("res://assets/fonts/LilitaOne-Regular.ttf")

const GOLD := Color(1.0, 0.81, 0.23)  # hud.gd HUD_GOLD and HUD_INK
const INK := Color(0.1, 0.06, 0.12)
const THICK := 0.015       # plate, u
const LAYER := 0.006       # gold over ink over gold: far enough apart not to flicker at any zoom
const RIM := 0.05          # width of the ink rim, u
const CORNER := 0.12       # radius of the plate's corners, u
const DIGIT := Vector2(0.86, 0.8)  # the digit fills at most this share of the plate's gold area
const STRETCH := 1.6       # ... drawn at most this much taller than the font has it, to fill a narrow plate
const TURNABLE := ["6", "9"]  # read as each other from the front of the vehicle: underlined

## Where the plates lie, by vehicle size id (D.VEHICLE_SIZE): [centre in model space, size (across, along)].
## Each on the biggest clear area of the roof, away from beacons and the swing of the deck gun.
const SPOTS := {
	"engine": [[Vector3(0, 1.605, 2.4), Vector2(0.8, 1.1)]],          # on the rails of the roof ladder
	"engine_gtlf": [[Vector3(0, 1.76, 0.9), Vector2(0.9, 1.2)]],
	"engine_lf8": [[Vector3(0, 1.79, 2.55), Vector2(0.9, 1.2)]],
	"engine_lf16": [[Vector3(0, 1.695, 1.3), Vector2(0.75, 1.05)]],   # on the rails of the roof ladder
	"engine_horse": [[Vector3(0, 1.08, 1.69), Vector2(0.54, 0.74)]],  # no roof: a board on posts (POSTS)
	"carrier": [[Vector3(0, 1.6, 1.2), Vector2(0.75, 1.05)]],
	"carrier_4x4": [[Vector3(0, 1.635, 1.05), Vector2(0.75, 1.05)]],
	"carrier_mzf": [[Vector3(0, 1.32, 1.35), Vector2(0.8, 1.1)]],
	"carrier_mtf": [[Vector3(0, 1.475, 1.1), Vector2(0.75, 1.05)]],
	# The ladder lies along the middle of the roof: one beside it on each side, so that it never hides both.
	"ladder": [[Vector3(-0.455, 1.56, 0.68), Vector2(0.44, 0.84)], [Vector3(0.455, 1.56, 0.68), Vector2(0.44, 0.84)]],
}
## Posts under a board that has no roof to lie on: from this height up to the board. The horse carriage's
## stand on the pump's deck and hold the board clear of the rocking beam.
const POSTS := {"engine_horse": 0.74}
const POST := 0.03

static var _meshes := {}  # "<key>|<size>" -> ArrayMesh
static var _ink: StandardMaterial3D
static var _gold: StandardMaterial3D

var key := ""  # the digit shown, "" for none
var _spots: Array = []


## Lie on the roof of a vehicle of size `id`; blank until show_key.
func setup(id: String) -> void:
	name = "RoofNumber"
	_spots = SPOTS.get(id, [])
	for s: Array in _spots:
		var plate := MeshInstance3D.new()
		plate.position = s[0]
		add_child(plate)
		if POSTS.has(id):
			_add_posts(plate, s[1], s[0].y - float(POSTS[id]))
	visible = false


## Show the key character `k` (D.bay_key); "" hides the plates.
func show_key(k: String) -> void:
	if k == key:
		return
	key = k
	visible = k != ""
	if visible:
		for i in _spots.size():
			(get_child(i) as MeshInstance3D).mesh = _plate_mesh(k, _spots[i][1])


func _add_posts(plate: Node3D, size: Vector2, height: float) -> void:
	_make_mats()
	var box := BoxMesh.new()
	box.size = Vector3(POST, height, POST)
	box.material = _ink
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			var post := MeshInstance3D.new()
			post.mesh = box
			post.position = Vector3(x * (size.x * 0.5 - RIM), -height * 0.5, z * (size.y * 0.5 - RIM))
			plate.add_child(post)


static func _make_mats() -> void:
	if _ink:
		return
	_ink = StandardMaterial3D.new()
	_ink.albedo_color = INK
	_ink.roughness = 0.6
	_gold = StandardMaterial3D.new()
	_gold.albedo_color = GOLD
	_gold.roughness = 0.6


## The plate with its digit, lying in the XZ plane, the digit's top to the front (-Z). One mesh per
## digit and size, shared by every vehicle that needs it.
static func _plate_mesh(k: String, size: Vector2) -> ArrayMesh:
	var id := "%s|%s" % [k, size]
	if _meshes.has(id):
		return _meshes[id]
	_make_mats()
	var ink := SurfaceTool.new()
	ink.begin(Mesh.PRIMITIVE_TRIANGLES)
	var edge := _outline(size, CORNER)
	_fill(ink, edge, THICK)
	for i in edge.size():
		var a := edge[i]
		var b := edge[(i + 1) % edge.size()]
		var out := Vector3(b.y - a.y, 0.0, a.x - b.x).normalized()
		_tri(ink, _at(a, THICK), _at(b, THICK), _at(b, 0.0), out)
		_tri(ink, _at(a, THICK), _at(b, 0.0), _at(a, 0.0), out)
	var inner := size - Vector2.ONE * RIM * 2.0
	var gold := SurfaceTool.new()
	gold.begin(Mesh.PRIMITIVE_TRIANGLES)
	_fill(gold, _outline(inner, CORNER - RIM), THICK + LAYER)
	# The digit, scaled to fit, its own box centred on the plate (with its underline, if any).
	var text := TextMesh.new()
	text.font = FONT
	text.text = k
	text.font_size = 64
	text.depth = 0.0  # the front face only
	var box := text.get_aabb()
	var room := inner * DIGIT
	var line := inner.y * 0.07 if k in TURNABLE else 0.0
	var gap := line * 0.9
	var tall := (room.y - line - gap) / box.size.y
	var wide := minf(room.x / box.size.x, tall)
	tall = minf(tall, wide * STRETCH)
	var high := box.size.y * tall
	var top := -(high + gap + line) * 0.5
	var c := box.get_center()
	var y := THICK + LAYER * 2.0
	var faces := text.get_mesh_arrays()
	var pts: PackedVector3Array = faces[Mesh.ARRAY_VERTEX]
	for i: int in faces[Mesh.ARRAY_INDEX]:
		ink.set_normal(Vector3.UP)
		var p := pts[i] - c  # the font's up is the plate's front
		ink.add_vertex(Vector3(p.x * wide, y, top + high * 0.5 - p.y * tall))
	if line > 0.0:
		var half := box.size.x * wide * 0.5
		var z := top + high + gap
		_fill(ink, PackedVector2Array([Vector2(-half, z), Vector2(half, z), Vector2(half, z + line), Vector2(-half, z + line)]), y)
	ink.set_material(_ink)
	gold.set_material(_gold)
	var mesh := ink.commit()
	gold.commit(mesh)
	_meshes[id] = mesh
	return mesh


## Outline of a rectangle with rounded corners, clockwise seen from above (x right, y = the model's z).
static func _outline(size: Vector2, r: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var h := size * 0.5 - Vector2.ONE * r
	var corners: Array[Vector2] = [Vector2(-h.x, -h.y), Vector2(h.x, -h.y), Vector2(h.x, h.y), Vector2(-h.x, h.y)]
	for q in 4:
		for i in 5:
			out.append(corners[q] + Vector2.from_angle(PI + (q + i / 4.0) * PI * 0.5) * r)
	return out


static func _at(p: Vector2, y: float) -> Vector3:
	return Vector3(p.x, y, p.y)


## A flat convex shape facing up at height y.
static func _fill(st: SurfaceTool, edge: PackedVector2Array, y: float) -> void:
	for i in range(1, edge.size() - 1):
		_tri(st, _at(edge[0], y), _at(edge[i], y), _at(edge[i + 1], y), Vector3.UP)


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, normal: Vector3) -> void:
	for p: Vector3 in [a, b, c]:
		st.set_normal(normal)
		st.add_vertex(p)
