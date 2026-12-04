extends MeshInstance3D
## Supply line drawn on the ground as a flat ribbon through a list of world points.
## progress (0..1) draws only the first part (hose being laid out);
## charged lines are fatter and brighter than dry ones.

const DRY_COLOR := Color(0.55, 0.5, 0.38)
const CHARGED_COLOR := Color(0.95, 0.78, 0.25)

var points: PackedVector3Array = PackedVector3Array()
var progress := 1.0
var charged := false
var _im: ImmediateMesh
var _mat_dry: StandardMaterial3D
var _mat_wet: StandardMaterial3D


func _init() -> void:
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_im = ImmediateMesh.new()
	mesh = _im
	_mat_dry = _flat(DRY_COLOR)
	_mat_wet = _flat(CHARGED_COLOR)


func set_line(pts: PackedVector3Array, prog: float, is_charged: bool) -> void:
	var same := pts == points and absf(prog - progress) < 0.001 and is_charged == charged
	if same and _im.get_surface_count() > 0:
		return
	points = pts
	progress = clampf(prog, 0.0, 1.0)
	charged = is_charged
	_rebuild()


func clear_line() -> void:
	points = PackedVector3Array()
	_im.clear_surfaces()


func _rebuild() -> void:
	_im.clear_surfaces()
	if points.size() < 2 or progress <= 0.0:
		return
	# Total length, then cut at progress.
	var total := 0.0
	for k in range(1, points.size()):
		total += points[k - 1].distance_to(points[k])
	var left := total * progress
	var pts := PackedVector3Array([points[0]])
	for k in range(1, points.size()):
		var seg := points[k - 1].distance_to(points[k])
		if seg >= left:
			pts.append(points[k - 1].lerp(points[k], left / maxf(seg, 0.001)))
			break
		pts.append(points[k])
		left -= seg
	if pts.size() < 2:
		return
	var half := 0.09 if charged else 0.06
	var verts := PackedVector3Array()
	for k in range(1, pts.size()):
		var a: Vector3 = pts[k - 1]
		var b: Vector3 = pts[k]
		var dir := b - a
		dir.y = 0.0
		if dir.length() < 0.001:
			continue
		var side := Vector3(-dir.z, 0.0, dir.x).normalized() * half
		var y := Vector3(0, 0.06, 0)
		verts.append_array([a - side + y, b - side + y, b + side + y, a - side + y, b + side + y, a + side + y])
	if verts.is_empty():
		return
	_im.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _mat_wet if charged else _mat_dry)
	for v in verts:
		_im.surface_add_vertex(v)
	_im.surface_end()


static func _flat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.7
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m
