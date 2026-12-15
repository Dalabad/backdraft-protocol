extends Node3D
## The town's ground as one mesh per ground kind (road, yard, lot) instead of one
## box per tile: thousands of separate models cost a slow tablet more than their
## triangles do. Each tile's look (scorch, heat, oil, road paint, sidewalks) lives
## in small data textures, one texel per tile, that ground.gdshader reads.

## Data texture per value group, and the channels each value takes.
const LAYOUT := {
	"char_amount": ["dyn", 0], "heat": ["dyn", 1], "oil": ["dyn", 2], "zebra": ["dyn", 3],
	"road_edges": ["road", -1], "stop_edges": ["stop", -1], "deco": ["deco", -1], "walk_edges": ["walk", -1],
	"corners": ["corner", -1], "circle": ["circle", -1], "street": ["mask", 0],
}
const TEXTURES := ["dyn", "road", "stop", "deco", "walk", "corner", "circle", "mask"]
## Shader uniform per data texture.
const UNIFORM := {"dyn": "tile_dyn", "road": "tile_road", "stop": "tile_stop", "deco": "tile_deco", "walk": "tile_walk",
		"corner": "tile_corner", "circle": "tile_circle", "mask": "tile_mask"}

var w := 0
var h := 0
var meshes: Array[MeshInstance3D] = []  # one per ground kind that occurs
var _img := {}   # name -> Image (RGBAH)
var _tex := {}   # name -> ImageTexture
var _dirty := {}


## kinds[i]: the ground kind of tile i (0 road, 1 yard, 2 lot; = index into mats).
func build(grid_w: int, grid_h: int, tile: float, kinds: PackedInt32Array, mats: Array) -> void:
	w = grid_w
	h = grid_h
	for t in TEXTURES:
		_img[t] = Image.create(w, h, false, Image.FORMAT_RGBAH)
		_tex[t] = ImageTexture.create_from_image(_img[t])
	for k in mats.size():
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_normal(Vector3.UP)
		var any := false
		for i in kinds.size():
			if kinds[i] != k:
				continue
			any = true
			var x0 := (i % w) * tile
			var z0 := (i / w) * tile
			var a := Vector3(x0, 0.0, z0)
			var b := Vector3(x0 + tile, 0.0, z0)
			var c := Vector3(x0 + tile, 0.0, z0 + tile)
			var d := Vector3(x0, 0.0, z0 + tile)
			for v in [a, b, c, a, c, d]:  # clockwise seen from above: faces up
				st.add_vertex(v)
		if not any:
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		mi.material_override = mats[k]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF  # flat: shades nothing
		add_child(mi)
		meshes.append(mi)
	for m: ShaderMaterial in mats:
		m.set_shader_parameter("map_tiles", Vector2(w, h))
		for t in TEXTURES:
			m.set_shader_parameter(UNIFORM[t], _tex[t])


## Sets one tile value (names as in ground.gdshader). Call commit() to show it.
func set_tile(i: int, key: String, value: Variant) -> void:
	var spec: Array = LAYOUT[key]
	var img: Image = _img[spec[0]]
	var x := i % w
	var y := i / w
	var col := img.get_pixel(x, y)
	if spec[1] < 0:
		var v: Vector4 = value
		col = Color(v.x, v.y, v.z, v.w)
	else:
		col[spec[1]] = float(value)
	if img.get_pixel(x, y) != col:
		img.set_pixel(x, y, col)
		_dirty[spec[0]] = true


func get_tile(i: int, key: String) -> Variant:
	var spec: Array = LAYOUT[key]
	var col: Color = (_img[spec[0]] as Image).get_pixel(i % w, i / w)
	if spec[1] < 0:
		return Vector4(col.r, col.g, col.b, col.a)
	return col[spec[1]]


## Uploads the data textures that changed since the last commit.
func commit() -> void:
	for t in _dirty:
		(_tex[t] as ImageTexture).update(_img[t])
	_dirty.clear()
