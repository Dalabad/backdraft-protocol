extends Node3D
## Day to night over one mission: late afternoon, golden hour, sunset, dusk, night.
## Owns the sun, the moon, the sky colour and ambient light, and switches the
## night lights on as it gets dark (street lamps, the fire station, headlights,
## lit windows). Driven by mission time, so fast-forward speeds it up too.
##
## Other scripts register what should follow the dark:
##   add_night_light(light, energy)   light energy goes 0 -> energy as night falls
##                                    (times the light's "power" meta, 0 during a power cut)
##   add_night_material(mat)          emission goes off -> on (StandardMaterial3D)
##   add_night_shader(mat)            sets the shader's `night` uniform 0..1
##   add_dark_shader(mat)             sets the shader's `dark` uniform 0..1: night or an
##                                    overcast storm sky, whichever is darker (warning lamps)
## Freed nodes and materials drop out of the lists on their own.

## Keyframes over mission seconds: sun elevation/azimuth (degrees), sun colour and
## energy, ambient colour and energy, background (sky) colour.
const KEYS := [
	{"t": 0.0, "elev": 48.0, "az": -30.0, "sun": Color(1.0, 0.95, 0.86), "e": 1.15,
		"amb": Color(0.55, 0.6, 0.7), "ae": 0.6, "sky": Color(0.42, 0.55, 0.72)},
	{"t": 120.0, "elev": 26.0, "az": -45.0, "sun": Color(1.0, 0.82, 0.58), "e": 1.05,
		"amb": Color(0.6, 0.56, 0.58), "ae": 0.52, "sky": Color(0.6, 0.55, 0.55)},
	{"t": 200.0, "elev": 6.0, "az": -62.0, "sun": Color(1.0, 0.5, 0.28), "e": 0.7,
		"amb": Color(0.5, 0.42, 0.5), "ae": 0.42, "sky": Color(0.55, 0.32, 0.3)},
	{"t": 240.0, "elev": -2.0, "az": -70.0, "sun": Color(0.9, 0.35, 0.25), "e": 0.0,
		"amb": Color(0.32, 0.32, 0.48), "ae": 0.36, "sky": Color(0.16, 0.13, 0.25)},
	{"t": 290.0, "elev": -10.0, "az": -75.0, "sun": Color(0.9, 0.35, 0.25), "e": 0.0,
		"amb": Color(0.24, 0.3, 0.46), "ae": 0.34, "sky": Color(0.04, 0.05, 0.1)},
]
const NIGHT_START := 170.0  # night lights start to come on
const NIGHT_FULL := 260.0   # fully dark
const MOON_ENERGY := 0.28
## Overcast sky (cloud_fx.gd): how much a full overcast takes from the light, and the
## grey the ambient light and the sky turn towards.
const OVERCAST_SUN := 0.55
const OVERCAST_AMBIENT := 0.2
const OVERCAST_GREY := Color(0.5, 0.55, 0.62)
const OVERCAST_SKY := Color(0.3, 0.33, 0.38)
## Lightning flash (set_flash): ambient energy added at a full flash, and the sky colour it turns to.
const FLASH_AMBIENT := 1.6
const FLASH_SKY := Color(0.78, 0.82, 0.95)

var sun: DirectionalLight3D
var moon: DirectionalLight3D
var env: Environment
var night := 0.0       # 0 = day, 1 = full night
var overcast := 0.0    # 0 = clear, 1 = overcast storm sky (set_overcast)
var dark := 0.0        # 0 = bright, 1 = dark: the larger of night and overcast
var flash := 0.0       # 0..1: a lightning flash brightens the ambient light and the sky (set_flash)
var _base_ae := 0.0    # ambient energy and sky colour before the flash
var _base_sky := Color.BLACK
var _t := 0.0          # mission time of the last update
var _lights: Array = []    # [Light3D, energy]
var _mats: Array = []      # [StandardMaterial3D, emission energy]
var _shaders: Array = []   # ShaderMaterial with a `night` uniform
var _dark_shaders: Array = []  # ShaderMaterial with a `dark` uniform


## Shadows reach this far from the camera (main.gd sets it from the zoom).
func set_shadow_distance(d: float) -> void:
	sun.directional_shadow_max_distance = d
	moon.directional_shadow_max_distance = d


func setup() -> void:
	var we := WorldEnvironment.new()
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.glow_enabled = true
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 180.0  # the whole (large) map stays shadowed when zoomed out
	add_child(sun)
	# Moonlight: cool, faint, from the other side; takes over after sunset.
	moon = DirectionalLight3D.new()
	moon.rotation_degrees = Vector3(-50, 140, 0)
	moon.light_color = Color(0.6, 0.7, 1.0)
	moon.shadow_enabled = true
	moon.directional_shadow_max_distance = 180.0
	moon.light_energy = 0.0
	add_child(moon)
	update(0.0)


## New mission: drop the night materials of the old world (lights drop out on their own).
func forget_materials() -> void:
	_mats.clear()


func add_night_light(l: Light3D, energy: float) -> void:
	_lights.append([l, energy])
	l.light_energy = energy * night
	l.visible = night > 0.01


func add_night_material(m: StandardMaterial3D, energy: float) -> void:
	_mats.append([m, energy])
	_apply_mat(m, energy)


func add_night_shader(m: ShaderMaterial) -> void:
	if not _shaders.has(m):
		_shaders.append(m)
	m.set_shader_parameter("night", night)


func add_dark_shader(m: ShaderMaterial) -> void:
	if not _dark_shaders.has(m):
		_dark_shaders.append(m)
	m.set_shader_parameter("dark", dark)


## How overcast the sky is (0 clear .. 1 storm): dims the sun and moon, greys the ambient
## light and the sky. Cloud shadows (cloud_fx.gd) only darken the ground and buildings;
## this dims everything else under a storm sky too.
func set_overcast(v: float) -> void:
	if not is_equal_approx(v, overcast):
		overcast = v
		update(_t)


## Set the light for mission time t (seconds).
func update(t: float) -> void:
	_t = t
	var a: Dictionary = KEYS[0]
	var b: Dictionary = KEYS[KEYS.size() - 1]
	var k := 1.0
	for i in KEYS.size() - 1:
		if t < float(KEYS[i + 1].t):
			a = KEYS[i]
			b = KEYS[i + 1]
			k = clampf((t - float(a.t)) / (float(b.t) - float(a.t)), 0.0, 1.0)
			break
	k = smoothstep(0.0, 1.0, k)
	var elev := lerpf(a.elev, b.elev, k)
	sun.rotation_degrees = Vector3(-maxf(elev, 1.0), lerpf(a.az, b.az, k), 0)
	sun.light_color = (a.sun as Color).lerp(b.sun, k)
	sun.light_energy = lerpf(a.e, b.e, k) * (1.0 - OVERCAST_SUN * overcast)
	sun.visible = sun.light_energy > 0.01
	var amb := (a.amb as Color).lerp(b.amb, k)
	env.ambient_light_color = amb.lerp(OVERCAST_GREY * amb.get_luminance() / OVERCAST_GREY.get_luminance(), overcast * 0.5)
	env.ambient_light_energy = lerpf(a.ae, b.ae, k) * (1.0 - OVERCAST_AMBIENT * overcast)
	var sky := (a.sky as Color).lerp(b.sky, k)
	env.background_color = sky.lerp(OVERCAST_SKY * minf(1.0, sky.get_luminance() / 0.5), overcast * 0.7)
	_base_ae = env.ambient_light_energy
	_base_sky = env.background_color
	_apply_flash()
	night = smoothstep(NIGHT_START, NIGHT_FULL, t)
	dark = maxf(night, overcast)
	moon.light_energy = MOON_ENERGY * smoothstep(200.0, NIGHT_FULL, t) * (1.0 - OVERCAST_SUN * overcast)
	moon.visible = moon.light_energy > 0.01
	# Glow blooms the lamps and fires more at night.
	env.glow_intensity = lerpf(0.8, 1.3, night)
	_apply_night()


## A lightning flash (storm.gd): 0 none .. 1 full. Brightens the ambient light and the sky only,
## so it is cheap to set every frame.
func set_flash(v: float) -> void:
	if not is_equal_approx(v, flash):
		flash = v
		_apply_flash()


func _apply_flash() -> void:
	env.ambient_light_energy = _base_ae + FLASH_AMBIENT * flash
	env.background_color = _base_sky.lerp(FLASH_SKY, flash * 0.7)
	# What a puddle mirrors (ground.gdshader): the sky, lightning flashes included.
	RenderingServer.global_shader_parameter_set("sky_tint", env.background_color)


func _apply_night() -> void:
	var keep: Array = []
	for e in _lights:
		var l = e[0]
		if is_instance_valid(l):
			var pw: float = (l as Light3D).get_meta("power", 1.0)
			(l as Light3D).light_energy = float(e[1]) * night * pw
			(l as Light3D).visible = night > 0.01 and pw > 0.0
			keep.append(e)
	_lights = keep
	for e in _mats:
		_apply_mat(e[0], e[1])
	for m in _shaders:
		(m as ShaderMaterial).set_shader_parameter("night", night)
	for m in _dark_shaders:
		(m as ShaderMaterial).set_shader_parameter("dark", dark)


func _apply_mat(m: StandardMaterial3D, energy: float) -> void:
	m.emission_enabled = true
	m.emission_energy_multiplier = energy * night * float(m.get_meta("power", 1.0))
