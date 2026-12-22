extends Node3D
## The number of a vehicle's bay on its roof: the key that selects it, readable from the game's high
## camera. White on red, in heavy slanted digits like those on the roofs of real emergency vehicles: painted
## straight onto a clear red roof, else on a thin red plate. A child of the vehicle's body, so it drives,
## turns and leans with it and takes light and shadow like the paint. Solid meshes rather than a Decal
## or a see-through label: they work in every renderer, keep their edges smooth (MSAA) and need no sorting.

const D = preload("res://scripts/core/game_data.gd")
const UnitKit = preload("res://scripts/world/unit_kit.gd")
const FONT := preload("res://assets/fonts/InterBlackItalic-Digits.ttf")  # Inter Black Italic, digits only

const INK := Color(0.1, 0.06, 0.12)   # posts
const THICK := 0.015       # plate, u
const LAYER := 0.008       # digit over the plate or the roof: far enough not to flicker at any zoom
const CORNER := 0.08       # radius of the plate's corners, u
const MARGIN := 0.07       # red left around the digit on a plate, u
const STRETCH := 1.35      # the digit is drawn at most this much taller than the font has it
const TURNABLE := ["6", "9"]  # read as each other from the front of the vehicle: underlined

## Where the numbers lie, by vehicle size id (D.VEHICLE_SIZE): [centre in model space, size (across, along),
## painted on the red roof (no plate)]. As far to the front behind the beacons as there is room, clear of
## the swing of the deck gun.
const SPOTS := {
	"engine": [[Vector3(0, 1.605, 2.4), Vector2(0.8, 1.1), false]],         # white cab under the deck gun: on the roof ladder
	"engine_gtlf": [[Vector3(0, 1.76, 0.4), Vector2(1.0, 1.15), true]],
	"engine_lf8": [[Vector3(0, 1.69, 0.0), Vector2(1.0, 1.0), true]],
	"engine_lf16": [[Vector3(0, 1.695, 0.95), Vector2(0.8, 1.05), false]],  # on the rails of the roof ladder
	"engine_horse": [[Vector3(0, 1.08, 1.69), Vector2(0.54, 0.74), false]], # no roof: a board on posts (POSTS)
	"carrier": [[Vector3(0, 1.6, 1.03), Vector2(0.8, 1.05), false]],
	"carrier_4x4": [[Vector3(0, 1.635, 0.68), Vector2(0.8, 1.05), false]],  # on the roof boxes
	"carrier_mzf": [[Vector3(0, 1.32, 1.34), Vector2(0.8, 1.05), false]],
	"carrier_mtf": [[Vector3(0, 1.475, 0.3), Vector2(0.8, 1.05), false]],
	# The ladder lies along the middle of the roof: one beside it on each side, so that it never hides both.
	"ladder": [[Vector3(-0.48, 1.56, 0.62), Vector2(0.46, 0.9), true], [Vector3(0.48, 1.56, 0.62), Vector2(0.46, 0.9), true]],
}
## Posts under a board that has no roof to lie on: from this height up to the board. The horse carriage's
## stand on the pump's deck and hold the board clear of the rocking beam.
const POSTS := {"engine_horse": 0.74}
const POST := 0.03

static var _meshes := {}  # "<key>|<size>|<painted>" -> ArrayMesh
static var _ink: StandardMaterial3D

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
		if not POSTS.has(id):
			plate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF  # it lies flat on the roof
		else:
			_add_posts(plate, s[1], s[0].y - float(POSTS[id]))
	visible = false


## Show the key character `k` (D.bay_key); "" hides it.
func show_key(k: String) -> void:
	if k == key:
		return
	key = k
	visible = k != ""
	if visible:
		for i in _spots.size():
			(get_child(i) as MeshInstance3D).mesh = _number_mesh(k, _spots[i][1], _spots[i][2])


func _add_posts(plate: Node3D, size: Vector2, height: float) -> void:
	_make_mats()
	var box := BoxMesh.new()
	box.size = Vector3(POST, height, POST)
	box.material = _ink
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			var post := MeshInstance3D.new()
			post.mesh = box
			post.position = Vector3(x * (size.x * 0.5 - POST), -height * 0.5, z * (size.y * 0.5 - POST))
			plate.add_child(post)


static func _make_mats() -> void:
	if _ink:
		return
	_ink = StandardMaterial3D.new()
	_ink.albedo_color = INK
	_ink.roughness = 0.6


## The digit, lying in the XZ plane with its top to the front (-Z), on its plate unless `painted` on the
## roof. One mesh per digit and spot, shared by every vehicle that needs it.
static func _number_mesh(k: String, size: Vector2, painted: bool) -> ArrayMesh:
	var id := "%s|%s|%s" % [k, size, painted]
	if _meshes.has(id):
		return _meshes[id]
	var mesh := ArrayMesh.new()
	var y := LAYER
	var room := size
	if not painted:
		_plate(size).commit(mesh)
		y += THICK
		room -= Vector2.ONE * MARGIN * 2.0
	# Scaled to fit, its own box centred on the spot (with its underline, if any).
	var text := TextMesh.new()
	text.font = FONT
	text.text = k
	text.font_size = 64
	text.depth = 0.0  # the front face only
	var box := text.get_aabb()
	var line := room.y * 0.07 if k in TURNABLE else 0.0
	var gap := line * 0.9
	var tall := (room.y - line - gap) / box.size.y
	var wide := minf(room.x / box.size.x, tall)
	tall = minf(tall, wide * STRETCH)
	var high := box.size.y * tall
	var top := -(high + gap + line) * 0.5
	var c := box.get_center()
	var digit := SurfaceTool.new()
	digit.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces := text.get_mesh_arrays()
	var pts: PackedVector3Array = faces[Mesh.ARRAY_VERTEX]
	for i: int in faces[Mesh.ARRAY_INDEX]:
		digit.set_normal(Vector3.UP)
		var p := pts[i] - c  # the font's up is the vehicle's front
		digit.add_vertex(Vector3(p.x * wide, y, top + high * 0.5 - p.y * tall))
	if line > 0.0:
		var half := box.size.x * wide * 0.5
		var z := top + high + gap
		_fill(digit, PackedVector2Array([Vector2(-half, z), Vector2(half, z), Vector2(half, z + line), Vector2(-half, z + line)]), y)
	digit.set_material(UnitKit.vehicle_paint("white"))
	digit.commit(mesh)
	_meshes[id] = mesh
	return mesh


## The red plate: a flat box with rounded corners.
static func _plate(size: Vector2) -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var edge := _outline(size, CORNER)
	_fill(st, edge, THICK)
	for i in edge.size():
		var a := edge[i]
		var b := edge[(i + 1) % edge.size()]
		var out := Vector3(b.y - a.y, 0.0, a.x - b.x).normalized()
		_tri(st, _at(a, THICK), _at(b, THICK), _at(b, 0.0), out)
		_tri(st, _at(a, THICK), _at(b, 0.0), _at(a, 0.0), out)
	st.set_material(UnitKit.vehicle_paint("red"))  # the same paint as the roof around it
	return st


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
