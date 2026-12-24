extends MultiMeshInstance3D
## Rain over the view (shaders/rain.gdshader): streaks that fall to the ground and splash there. The town is
## split into squares of TILE m; every square in view holds the same mesh of drops, shuffled by its place. The
## drops belong to their square, not to the camera: panning, turning or zooming, also while the game is
## paused, shows other squares but moves no drop. Zoomed out, fewer drops per square fall and the splashes go.
## storm.gd calls follow() each frame.

const RainShader = preload("res://shaders/rain.gdshader")

const TILE := 16.0                 # m, side of a square
const DROPS := 256                 # drops of a square at most
const TOP := 22.0                  # m above the ground the drops start
const SPEED := 24.0                # m/s
const WIND := Vector2(0.2, 0.08)   # m the drops drift along x and z per metre they fall
const STEP := 4.0                  # m the view moves before the squares are laid out anew
const FULL_ZOOM := 16.0            # camera size up to which every drop falls ...
const MIN_SHARE := 0.2             # ... and the least share of them further out
const SPLASH_ZOOM := Vector2(32.0, 50.0)  # camera size where the splashes start to shrink, and are gone
const SIMPLE_SHARE := 0.6          # share of the drops at the lowest quality (it has no splashes)
const FADE := 0.15                 # FADE in rain.gdshader
const DAY := Color(0.8, 0.87, 0.97, 0.45)
const NIGHT := Color(0.5, 0.62, 0.85, 0.34)
const FLASH := Color(1.0, 1.0, 1.0, 0.6)

var tiles: Array[Vector2i] = []    # the squares covered now
var amount := 0.0                  # share of the drops that fall
var _mat: ShaderMaterial
var _meshes: Array[ArrayMesh] = [] # the first quarter, half and all of the drops
var _laid := []                    # the view the squares were laid out for


func _init() -> void:
	_mat = ShaderMaterial.new()
	_mat.shader = RainShader
	_mat.set_shader_parameter("tile", TILE)
	_mat.set_shader_parameter("top", TOP)
	_mat.set_shader_parameter("speed", SPEED)
	_mat.set_shader_parameter("wind", WIND)
	for part in [4, 2, 1]:
		_meshes.append(_make_mesh(DROPS / part))
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = _meshes[0]
	material_override = _mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sorting_offset = 500.0  # drawn over the fires, the smoke and the water it falls in front of
	visible = false


## Rain of strength `rain` (0..1) over the view of camera `cam` centred on ground point `target`.
func follow(cam: Camera3D, target: Vector3, aspect: float, rain: float, night: float, flash: float, simple: bool) -> void:
	visible = rain > 0.01
	if not visible:
		return
	amount = rain * share(cam.size) * (SIMPLE_SHARE if simple else 1.0)
	var falling := amount * (1.0 + FADE)
	multimesh.mesh = _meshes[0 if falling <= 0.25 else (1 if falling <= 0.5 else 2)]
	_mat.set_shader_parameter("amount", amount)
	_mat.set_shader_parameter("streak", lerpf(0.7, 1.25, rain))
	_mat.set_shader_parameter("splash", 0.0 if simple else 1.0 - smoothstep(SPLASH_ZOOM.x, SPLASH_ZOOM.y, cam.size))
	var tint := DAY.lerp(NIGHT, night).lerp(FLASH, flash * 0.5)
	tint.a *= lerpf(0.7, 1.0, rain)
	_mat.set_shader_parameter("tint", tint)
	var near := target.snappedf(STEP)
	var view := [near, cam.size, aspect, cam.global_rotation]
	if view != _laid:
		_laid = view
		_lay_out(near, cam.size, aspect, cam.global_rotation)


## The share of a square's drops that falls in full rain at camera size `size`: fewer the further out, or
## the picture would fill up with them.
static func share(size: float) -> float:
	return clampf(FULL_ZOOM / size, MIN_SHARE, 1.0)


## Cover the view with squares. A drop TOP up shows where the ground TOP / tan(pitch) further away lies, so
## the squares reach that much past the near edge of the view.
func _lay_out(target: Vector3, size: float, aspect: float, turn: Vector3) -> void:
	var tilt := absf(turn.x)
	var lift := TOP / tan(tilt)
	var yaw := Basis(Vector3.UP, turn.y)
	var right := Vector2(yaw.x.x, yaw.x.z)
	var ahead := Vector2(-yaw.z.x, -yaw.z.z)
	var mid := Vector2(target.x, target.z) - ahead * lift * 0.5
	# Past the edges: half a turned square, the wind's drift and the way to the next layout.
	var spare := TILE * 0.5 * (absf(right.x) + absf(right.y)) + WIND.length() * TOP + STEP
	var half := Vector2(size * aspect * 0.5, size * 0.5 / sin(tilt) + lift * 0.5) + Vector2(spare, spare)
	var reach := right.abs() * half.x + ahead.abs() * half.y
	var a := Vector2i(((mid - reach) / TILE).floor())
	var b := Vector2i(((mid + reach) / TILE).ceil())
	tiles.clear()
	var buffer := PackedFloat32Array()
	for y in range(a.y, b.y):
		for x in range(a.x, b.x):
			var d := (Vector2(x, y) + Vector2(0.5, 0.5)) * TILE - mid
			if absf(d.dot(right)) <= half.x and absf(d.dot(ahead)) <= half.y:
				tiles.append(Vector2i(x, y))
				buffer.append_array([1.0, 0.0, 0.0, x * TILE, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0, y * TILE])
	if multimesh.instance_count != tiles.size():
		multimesh.instance_count = tiles.size()
	multimesh.buffer = buffer
	custom_aabb = AABB(Vector3(mid.x - reach.x, -1.0, mid.y - reach.y), Vector3(reach.x * 2.0, TOP + 2.0, reach.y * 2.0))


## The first `count` drops of a square: a kite for the streak (thick near its foot) and three small triangles
## for the splash. The same drops, whatever the count.
func _make_mesh(count: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var pos := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	for k in count:
		var drop := Vector3(rng.randf(), rng.randf(), rng.randf())
		var rank := float(k) / DROPS
		for c in [Vector2(0, 0), Vector2(1, 0.15), Vector2(-1, 0.15), Vector2(1, 0.15), Vector2(0, 1), Vector2(-1, 0.15)]:
			pos.append(drop)
			uv.append(c)
			uv2.append(Vector2(rank, 0))
		for shard in [1, 2, 3]:
			for c in [Vector2(0, 1), Vector2(-0.8, -0.6), Vector2(0.8, -0.6)]:
				pos.append(drop)
				uv.append(c)
				uv2.append(Vector2(rank, shard))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pos
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
