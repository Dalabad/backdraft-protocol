extends Node3D
## The number of a vehicle's bay on its roof (1-9 also select it on the keyboard), readable from the game's high
## camera. White on red, in the seven segments of a digital display: painted
## straight onto a clear red roof, else on a thin red plate. A child of the vehicle's body, so it drives,
## turns and leans with it and takes light and shadow like the paint. Solid meshes rather than a Decal
## or a see-through label: they work in every renderer, keep their edges smooth (MSAA) and need no sorting.

const D = preload("res://scripts/core/game_data.gd")
const UnitKit = preload("res://scripts/world/unit_kit.gd")

const INK := Color(0.1, 0.06, 0.12)   # posts
const THICK := 0.015       # plate, u
const LAYER := 0.008       # digit over the plate or the roof: far enough not to flicker at any zoom
const CORNER := 0.08       # radius of the plate's corners, u
const PLATE := Vector2(0.54, 0.74)  # across, along: what the horse carriage has room for
const DIGIT := Vector2(0.38, 0.6)  # across, along: the same on every vehicle
const STROKE := 0.1        # width of a segment, u: heavy, to read from far away
const GAP := 0.018         # between the tips of two segments, u
const SPACE := 0.09        # between two digits, u
## A digit's segments from corner to corner: x 0 left, 1 right; y 0 top, 1 middle, 2 bottom.
const SEGMENTS := {
	"a": [Vector2(0, 0), Vector2(1, 0)], "b": [Vector2(1, 0), Vector2(1, 1)], "c": [Vector2(1, 1), Vector2(1, 2)],
	"d": [Vector2(0, 2), Vector2(1, 2)], "e": [Vector2(0, 1), Vector2(0, 2)], "f": [Vector2(0, 0), Vector2(0, 1)],
	"g": [Vector2(0, 1), Vector2(1, 1)],
}
const LIT := {"0": "abcdef", "1": "bc", "2": "abged", "3": "abgcd", "4": "fgbc", "5": "afgcd", "6": "afgedc",
	"7": "abc", "8": "abcdefg", "9": "abcdfg"}
const TURNABLE := ["6", "9"]  # read as each other from the front of the vehicle: underlined

## Where the numbers lie, by vehicle size id (D.VEHICLE_SIZE): [centre in model space, painted on the red
## roof (no plate)]. As far to the front behind the beacons as there is room.
const SPOTS := {
	"engine": [[Vector3(0, 1.55, 0.08), false]],          # white cab, under the barrel of the deck gun
	"engine_gtlf": [[Vector3(0, 1.76, 0.15), true]],
	"engine_lf8": [[Vector3(0, 1.69, -0.15), true]],
	"engine_lf16": [[Vector3(0, 1.695, 0.75), false]],   # on the rails of the roof ladder
	"engine_horse": [[Vector3(0, 1.08, 1.69), false]],   # no roof: a board on posts (POSTS)
	"carrier": [[Vector3(0, 1.6, 0.87), false]],
	"carrier_4x4": [[Vector3(0, 1.635, 0.55), false]],   # on the roof boxes
	"carrier_mzf": [[Vector3(0, 1.32, 1.2), false]],
	"carrier_mtf": [[Vector3(0, 1.475, 0.12), false]],
	# The ladder lies along the middle of the roof: a two-digit number stands on both sides of it, "1 | 0",
	# a single digit on the right.
	"ladder": [[Vector3(-0.48, 1.56, 0.62), true], [Vector3(0.48, 1.56, 0.62), true]],
}
## Posts under a board that has no roof to lie on: from this height up to the board. The horse carriage's
## stand on the pump's deck and hold the board clear of the rocking beam.
const POSTS := {"engine_horse": 0.74}
const POST := 0.03

static var _meshes := {}  # "<number>|<painted>" -> ArrayMesh
static var _ink: StandardMaterial3D

var number := ""  # shown on the roof, "" for none
var _spots: Array = []


## Lie on the roof of a vehicle of size `id`; blank until show_number.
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
			_add_posts(plate, s[0].y - float(POSTS[id]))
	visible = false


## Show bay number `n`; "" hides it.
func show_number(n: String) -> void:
	if n == number:
		return
	number = n
	visible = n != ""
	if not visible:
		return
	var parts := [n]
	if _spots.size() == 2:
		parts = [n.left(-1), n.right(1)]
	for i in _spots.size():
		(get_child(i) as MeshInstance3D).mesh = _number_mesh(parts[i], _spots[i][1]) if parts[i] != "" else null


func _add_posts(plate: Node3D, height: float) -> void:
	_make_mats()
	var box := BoxMesh.new()
	box.size = Vector3(POST, height, POST)
	box.material = _ink
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			var post := MeshInstance3D.new()
			post.mesh = box
			post.position = Vector3(x * (PLATE.x * 0.5 - POST), -height * 0.5, z * (PLATE.y * 0.5 - POST))
			plate.add_child(post)


static func _make_mats() -> void:
	if _ink:
		return
	_ink = StandardMaterial3D.new()
	_ink.albedo_color = INK
	_ink.roughness = 0.6


## Number `k`, lying in the XZ plane with its top to the front (-Z), on its plate unless `painted` on the
## roof. One mesh per number and kind, shared by every vehicle that needs it.
static func _number_mesh(k: String, painted: bool) -> ArrayMesh:
	var id := "%s|%s" % [k, painted]
	if _meshes.has(id):
		return _meshes[id]
	var wide := -SPACE
	for ch in k:
		wide += (STROKE if ch == "1" else DIGIT.x) + SPACE  # the 1 is a single stroke
	var line := DIGIT.y * 0.07 if k in TURNABLE else 0.0
	var top := -(DIGIT.y + line * 1.9) * 0.5
	var mesh := ArrayMesh.new()
	var y := LAYER
	if not painted:  # a longer number gets a wider plate
		_plate(Vector2(maxf(PLATE.x, wide + PLATE.x - DIGIT.x), PLATE.y)).commit(mesh)
		y += THICK
	var digit := SurfaceTool.new()
	digit.begin(Mesh.PRIMITIVE_TRIANGLES)
	var left := -wide * 0.5
	var step := Vector2(DIGIT.x - STROKE, (DIGIT.y - STROKE) * 0.5)  # between the corners, along the segments' middles
	for ch in k:
		var shift := step.x if ch == "1" else 0.0  # its stroke is the right-hand one
		var corner := Vector2(left - shift, top) + Vector2.ONE * STROKE * 0.5
		for seg: String in LIT[ch]:
			var ends: Array = SEGMENTS[seg]
			_fill(digit, _segment(corner + ends[0] * step, corner + ends[1] * step), y)
		left += DIGIT.x - shift + SPACE
	if line > 0.0:
		var z := top + DIGIT.y + line * 0.9
		_fill(digit, PackedVector2Array([Vector2(-wide * 0.5, z), Vector2(wide * 0.5, z),
			Vector2(wide * 0.5, z + line), Vector2(-wide * 0.5, z + line)]), y)
	digit.set_material(UnitKit.vehicle_paint("white"))
	digit.commit(mesh)
	_meshes[id] = mesh
	return mesh


## One segment from corner a to corner b: a bar with pointed ends.
static func _segment(a: Vector2, b: Vector2) -> PackedVector2Array:
	var d := (b - a).normalized()
	var n := Vector2(d.y, -d.x) * STROKE * 0.5
	a += d * GAP * 0.5
	b -= d * GAP * 0.5
	var tip := d * STROKE * 0.5
	return PackedVector2Array([a, a + tip + n, b - tip + n, b, b - tip - n, a + tip - n])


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
