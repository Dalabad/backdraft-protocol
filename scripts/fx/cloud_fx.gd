extends Node3D
## Clouds: one drifting cloud field (shaders/clouds.gdshaderinc), seen twice: as shadows on
## the ground and the buildings, and as a see-through layer above the town that stays thin
## over the middle of the view (shaders/cloud_layer.gdshader). The layer shows only when the
## camera is zoomed far out; at play zoom the shadows alone show the clouds. `cover` runs from 0 (fair
## sky, scattered clouds) to 1 (overcast storm sky: more and darker clouds, faster wind);
## set_cover eases to a new value. Scenery only: never built in tests.

const LayerShader = preload("res://shaders/cloud_layer.gdshader")
const NoiseTex = preload("res://scripts/fx/noise_tex.gd")

const WIND := Vector2(0.9, 0.35)   # m/s at fair weather
const STORM_WIND := 2.5            # wind speed factor at cover 1
const HEIGHT := 16.0               # cloud layer height (m), above the tallest roofs
const LAYER_SIZE := 600.0          # the layer follows the camera; wide enough for the largest zoom
const MAX_SHIFT := 40.0            # caps the shadow offset when the sun is low
const PERIOD := 512.0              # metres per noise tile; keep equal to clouds.gdshaderinc CLOUD_PERIOD
const NOISE_CELLS := 24.0          # cloud blobs across one tile
const FAIR_COVER := 0.3
const LAYER_ZOOM_IN := 45.0       # camera zoom where the layer starts to fade in (play zoom 30)
const LAYER_ZOOM_FULL := 65.0     # ... and is fully seen (max zoom 80)
const SHADOW_DAY := 0.4            # cloud_dark under a full cloud, fair sky by day
const SHADOW_STORM := 0.5          # ... under an overcast sky
const SHADOW_NIGHT := 0.3          # share left at night (moonlight only)
const OVERCAST_FROM := 0.45        # cover where the sky starts to dim the light (daylight.gd)
## Wet ground (ground.gdshader): `wet` follows the rain (grid.rain, storm.gd) up over WET_RISE
## seconds and dries off over WET_DRY once it stops, so the puddles outlast the shower.
const WET_RISE := 20.0
const WET_DRY := 60.0

var game: Node
var cover := FAIR_COVER
var layer: MeshInstance3D
var _mat: ShaderMaterial
var _offset := Vector2.ZERO
var _target := FAIR_COVER
var _rate := 0.0                   # cover change per second while easing
var wet := 0.0                     # 0 dry .. 1 soaked: darker, glossy ground and puddles


func setup(g: Node) -> void:
	game = g
	_mat = ShaderMaterial.new()
	_mat.shader = LayerShader
	_mat.render_priority = 10  # drawn after smoke and fire, which sit below the layer
	var plane := PlaneMesh.new()
	plane.size = Vector2(LAYER_SIZE, LAYER_SIZE)
	layer = MeshInstance3D.new()
	layer.mesh = plane
	layer.material_override = _mat
	layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(layer)
	_apply(0.0)


## Bind the cloud noise before any ground or building material is made: a global texture
## set later does not reach materials that already exist.
static func init_globals() -> void:
	RenderingServer.global_shader_parameter_set("cloud_noise_tex", NoiseTex.get_tex(0xc10d, NOISE_CELLS, 512, 5))


## Ease the cover to `target` (0 fair .. 1 overcast) over `secs` seconds; 0 sets it at once.
func set_cover(target: float, secs := 4.0) -> void:
	_target = clampf(target, 0.0, 1.0)
	if secs <= 0.0:
		cover = _target
		_rate = 0.0
	else:
		_rate = absf(_target - cover) / secs


func _process(delta: float) -> void:
	if game == null:
		return
	cover = move_toward(cover, _target, _rate * delta)
	_apply(delta)


func _apply(delta: float) -> void:
	_offset += WIND * lerpf(1.0, STORM_WIND, cover) * delta
	_offset = Vector2(fposmod(_offset.x, PERIOD), fposmod(_offset.y, PERIOD))  # the noise tiles
	if game.daylight:
		game.daylight.set_overcast(smoothstep(OVERCAST_FROM, 1.0, cover))
	var night: float = game.daylight.night if game.daylight else 0.0
	var dark := lerpf(SHADOW_DAY, SHADOW_STORM, cover) * lerpf(1.0, SHADOW_NIGHT, night)
	RenderingServer.global_shader_parameter_set("cloud_offset", _offset)
	RenderingServer.global_shader_parameter_set("cloud_cover", cover)
	RenderingServer.global_shader_parameter_set("cloud_dark", dark)
	RenderingServer.global_shader_parameter_set("cloud_sun_shift", _sun_shift())
	var rain: float = game.grid.rain if game.grid else 0.0
	wet = move_toward(wet, rain, delta / (WET_RISE if rain > wet else WET_DRY))
	RenderingServer.global_shader_parameter_set("rain_now", rain)
	RenderingServer.global_shader_parameter_set("ground_wet", wet)
	var c: Vector3 = game.cam_target
	layer.global_position = Vector3(c.x, HEIGHT, c.z)
	_mat.set_shader_parameter("night", night)
	var fade := smoothstep(LAYER_ZOOM_IN, LAYER_ZOOM_FULL, float(game.cam_zoom))
	_mat.set_shader_parameter("zoom_fade", fade)
	layer.visible = fade > 0.0
	var tint := Color.WHITE
	if game.daylight and game.daylight.sun.visible:
		tint = (game.daylight.sun.light_color as Color).lerp(Color.WHITE, 0.5)
	_mat.set_shader_parameter("tint", tint)


## Ground-to-cloud offset along the light (sun by day, moon at night): a cloud HEIGHT
## metres up shades the ground this far away from the point straight below it.
func _sun_shift() -> Vector2:
	if game.daylight == null:
		return Vector2.ZERO
	var light: DirectionalLight3D = game.daylight.sun if game.daylight.sun.visible else game.daylight.moon
	var to_light := light.global_transform.basis.z
	if to_light.y < 0.05:
		return Vector2.ZERO
	var shift := Vector2(to_light.x, to_light.z) * HEIGHT / to_light.y
	return shift.limit_length(MAX_SHIFT)
