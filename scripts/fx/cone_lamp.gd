extends Node3D
## Warning lamp clipped on a traffic cone's tip (site_tasks.gd add_cones): a dark housing with a round
## amber lens on top. While it is dark (daylight.gd `dark`: night, or an overcast storm sky) it flashes
## yellow: the lens blooms (shaders/cone_lamp.gdshader) and a small light lights the road round the cone.
## By day it stays unlit. Each lamp's phase (share of a flash cycle) staggers the flashes, so they run
## along a row of cones. Flashes follow real time, like a vehicle's beacons.

const LampShader = preload("res://shaders/cone_lamp.gdshader")

const Y := 0.32                          # top of the kit's cone (~0.34 tall), where the housing sits
const HOUSING := Vector2(0.034, 0.035)   # radius, height
const LENS := Vector2(0.038, 0.05)       # radius, height (a squashed sphere on the housing)
const PERIOD := 1.1                      # seconds per flash cycle
const LIT := 0.3                         # share of the cycle a lamp is on
const COLOR := Color(1.0, 0.78, 0.2)
const ENERGY := 3.0                      # light energy of a flash in full dark
const RANGE := 2.2                       # metres the flash lights round the cone
const DARK_FROM := 0.3                   # `dark` where the lamps start to flash ..
const DARK_FULL := 0.7                   # .. and where they flash at full strength

static var _mat: ShaderMaterial
static var _housing_mesh: CylinderMesh
static var _lens_mesh: SphereMesh

var game: Node
var phase := 0.0
var _lens: MeshInstance3D
var _light: OmniLight3D


## A lamp on `cone`, flashing `phase` (share of a cycle) after the first lamp of its row.
static func add(g: Node, cone: Node3D, phase_: float) -> Node3D:
	var lamp := new()
	lamp.game = g
	lamp.phase = fmod(phase_, 1.0)
	cone.add_child(lamp)
	return lamp


func _ready() -> void:
	_make_parts()
	var housing := MeshInstance3D.new()
	housing.mesh = _housing_mesh
	housing.material_override = game.make_mat(Color(0.08, 0.08, 0.09))
	housing.position = Vector3(0.0, Y + HOUSING.y * 0.5, 0.0)
	housing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(housing)
	_lens = MeshInstance3D.new()
	_lens.mesh = _lens_mesh
	_lens.material_override = _mat
	_lens.position = Vector3(0.0, Y + HOUSING.y, 0.0)
	_lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_lens)
	_light = OmniLight3D.new()
	_light.light_color = COLOR
	_light.omni_range = RANGE
	_light.omni_attenuation = 1.5
	_light.shadow_enabled = false
	_light.position = Vector3(0.0, Y + HOUSING.y + LENS.y + 0.1, 0.0)
	_light.visible = false
	add_child(_light)
	_flash()


func _process(_delta: float) -> void:
	_flash()


## Lens and light for this moment: on for LIT of each cycle, as strong as it is dark.
func _flash() -> void:
	var dark: float = game.daylight.dark if game and game.daylight else 0.0
	var strength := smoothstep(DARK_FROM, DARK_FULL, dark)
	var t := Time.get_ticks_msec() / 1000.0 / PERIOD - phase
	var on := strength if t - floorf(t) < LIT and is_visible_in_tree() else 0.0
	_lens.set_instance_shader_parameter("on", on)
	_light.visible = on > 0.0
	_light.light_energy = ENERGY * on


## The shared meshes and the one lens material (its `dark` uniform kept by daylight.gd).
func _make_parts() -> void:
	if _mat == null:
		_mat = ShaderMaterial.new()
		_mat.shader = LampShader
		_housing_mesh = CylinderMesh.new()
		_housing_mesh.top_radius = HOUSING.x
		_housing_mesh.bottom_radius = HOUSING.x
		_housing_mesh.height = HOUSING.y
		_housing_mesh.radial_segments = 10
		_housing_mesh.rings = 1
		_lens_mesh = SphereMesh.new()
		_lens_mesh.radius = LENS.x
		_lens_mesh.height = LENS.y
		_lens_mesh.radial_segments = 10
		_lens_mesh.rings = 5
	if game and game.daylight:
		game.daylight.add_dark_shader(_mat)
