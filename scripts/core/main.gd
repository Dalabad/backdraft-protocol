extends Node3D
## Backdraft Protocol prototype: mission controller, world view and input.

const D = preload("res://scripts/core/game_data.gd")
const FireGrid = preload("res://scripts/core/fire_grid.gd")
const HoseCrewScript = preload("res://scripts/units/hose_crew.gd")
const MobileUnitScript = preload("res://scripts/units/mobile_unit.gd")
const FireEngineScript = preload("res://scripts/units/fire_engine.gd")
const RescueCrewScript = preload("res://scripts/units/rescue_crew.gd")
const VictimScript = preload("res://scripts/units/victim.gd")
const HudScript = preload("res://scripts/ui/hud.gd")
const SprayFxScript = preload("res://scripts/fx/spray_fx.gd")
const VegetationScript = preload("res://scripts/world/vegetation.gd")
const PedestriansScript = preload("res://scripts/world/pedestrians.gd")
const TrafficScript = preload("res://scripts/world/traffic.gd")
const WaterPointScript = preload("res://scripts/world/water_point.gd")
const HoseLineScript = preload("res://scripts/fx/hose_line.gd")
const BuildingKit = preload("res://scripts/world/building_kit.gd")
const AmbulanceScript = preload("res://scripts/units/ambulance.gd")
const CrewTransportScript = preload("res://scripts/units/crew_transport.gd")
const UnitKit = preload("res://scripts/world/unit_kit.gd")
const DaylightScript = preload("res://scripts/world/daylight.gd")
const OutskirtsScript = preload("res://scripts/world/outskirts.gd")
const FireStationScript = preload("res://scripts/world/fire_station.gd")
const AttackCrewScript = preload("res://scripts/units/attack_crew.gd")
const FireFxScript = preload("res://scripts/fx/fire_fx.gd")
const FireSoundScript = preload("res://scripts/fx/fire_sound.gd")
const AudioScript = preload("res://scripts/audio/audio.gd")
const GroundLayerScript = preload("res://scripts/world/ground_layer.gd")
const SignalsScript = preload("res://scripts/world/signals.gd")
const RoadStyle = preload("res://scripts/world/road_style.gd")
const StreetPropsScript = preload("res://scripts/world/street_props.gd")
const PracticeYardScript = preload("res://scripts/world/practice_yard.gd")
const HelicopterScript = preload("res://scripts/world/helicopter.gd")
const AmbientFxScript = preload("res://scripts/fx/ambient_fx.gd")
const StationDecoScript = preload("res://scripts/world/station_deco.gd")
const NoiseTex = preload("res://scripts/fx/noise_tex.gd")
const WreckScript = preload("res://scripts/world/wreck.gd")
const CarFireScript = preload("res://scripts/world/car_fire.gd")
const Autopilot = preload("res://scripts/core/autopilot.gd")
const SavesScript = preload("res://scripts/core/saves.gd")
const CareerScript = preload("res://scripts/core/career.gd")
const Districts = preload("res://scripts/core/districts.gd")
const SettingsScript = preload("res://scripts/core/settings.gd")

const TILE := D.TILE_M
const SIM_TICK := 0.5
const SLOW_SCALE := 0.3
const FAST_SCALE := 4.0
## Building heights are whole storeys so the window rows always fit.
const FLOOR_HEIGHT := 0.9

enum State { MENU, PLAYING, ENDED }

var tile_size := TILE
var state: int = State.MENU
var grid: FireGrid
var difficulty := 1
var money := 0.0
var mission_time := 0.0
var sim_accum := 0.0
var manual_slow := false
var fast_forward := false  # speeds up the quiet time between alarms; drops back on a new alarm
var paused := false
var speed_mult := 1.0
## Test runner mode: no per-frame updates, the runner calls step(dt) itself.
var manual_step := false
var verbose_callouts := false
var fx_enabled := true  # particle effects; off in tests
## Ultra low quality (settings.gd): each burning tile is one plain glowing cone, no
## particles, no fire lights, no wall flames, no steam puffs.
var simple_fire := false
var selected: Node3D = null
var crews: Array = []
var units: Array = []
var victims: Array = []
var accidents: Array = []   # open car accidents (wreck.gd), until the tow trucks have cleared them
var accidents_cleared := 0
var car_fires: Array = []   # parked cars on fire in a lot (car_fire.gd), until towed away
var ambulances: Array = []
var transports: Array = []  # crew transport vans (CrewTransportScript)
var _parked := {}         # tile -> vehicles standing still there (vehicle_parked_at)
var _parked_key := ""
## The fire station (persistent between missions, in the active save slot): the bank
## and what stands in each built bay ("engine", "carrier" or "" for empty), in bay order.
var bank := D.START_BANK
var station_vehicles: Array[String] = []
var station: Node3D = null  # FireStationScript on the map (doors, construction)
var next_ambulance_bay := 0  # hospital bays take turns sending ambulances out
var water_points: Array = []  # hydrants and ponds (WaterPointScript)
var schedule: Array = []
## Endless mode (picked in the main menu, remembered in the save file): alarms
## never run out; the shift ends only on losses or when the player ends it.
var endless := false
## Where the shift is played (districts.gd): "elm", "maple" or "random"; city_seed picks
## the random city's streets (a new one each time the New card opens or the dice is tapped).
## Practice shift (Help, Try it): a new station on an Easy day in Elm Park; nothing of it
## is saved, and the player's own station comes back in the menu.
var practice := false
## The practice shift opens with a guide (hud: a hand points at what to tap, a banner
## says it): a small fire in a house near the station, nothing else until it is out.
##   1 tap the engine, 2 tap the fire, 3 wait for water, 4 put it out, 5 well done.
const PRACTICE_STEPS := ["", "Tap the fire engine.", "Now tap the fire.",
	"The crew gets water. Wait a moment...", "Spraying! Keep going until the fire is out.",
	"Well done! You put out the fire."]
var practice_step := 0
var practice_fire: Array = []      # the tiles of the guided fire
var practice_engine: Node3D = null
var _practice_done_left := 0.0
var district := "elm"
var city_seed := 1
var settings := SettingsScript.new()  # volumes, fullscreen, quality, UI size (settings.gd)
var saves := SavesScript.new()  # save slots and global settings (saves.gd)
var career := CareerScript.new()  # the active slot's stars (career.gd)
## Stars the last shift earned: goal ids (normal shift) or one "clock" per endless star.
var last_stars: Array[String] = []
## The city behind the main menu: an Easy shift run by the autopilot (alarms never stop),
## the camera drifting between the action. Never saves, never ends, takes no input.
var demo := false
var _demo_think := 0.0
var _demo_focus := Vector3.ZERO
var _demo_focus_left := 0.0
var _demo_restart := false
const DEMO_ZOOM := 22.0
const DEMO_FOCUS_SECS := 14.0   # pick something new to look at this often
const DEMO_PAN_RATE := 0.35     # how quickly the view glides to it (1/s)
const DEMO_TURN_RATE := 0.025   # slow orbit (rad/s)
## The menu city is for watching: fires burn a while, crews take their time.
const DEMO_SPRAY_MULT := 0.35   # streams knock fires down this much slower
const DEMO_RESPONSE_DELAY := 20.0  # seconds after an alarm before the station reacts
var _demo_alarms_seen := 0
var _demo_hold := 0.0
var alarms_run := 0      # alarms that have gone off this mission
var endless_wave := 0    # alarms generated beyond D.SCHEDULE
var victims_saved := 0
var victims_lost := 0
var buildings_lost := 0
var tiles_extinguished := 0
var won := false
var last_score := -1
var score_lines: Array[String] = []
var hover := Vector2i(-1, -1)
var alarm_waiting := false  # next alarm is held back because the fire cap is reached
var rng := RandomNumberGenerator.new()
var warn_cooldown := {}
## Tile -> mission_time it was put out: flare-ups only relight recent ones.
var out_at := {}

var camera: Camera3D
var cam_target := Vector3.ZERO
var _last_bay_tap := -1      # bay card last pressed (select_bay: a double tap moves the camera there)
var _last_bay_tap_ms := 0
var cam_orbiting := false  # middle mouse held: horizontal drag turns the camera
## Touch (tablets): finger index -> screen position. One finger taps or drags the
## view; two fingers pinch to zoom and drag to pan.
var touches := {}
var _touch_start := Vector2.ZERO
var _touch_dragged := false
const TOUCH_DRAG_PX := 14.0     # a finger moving further than this pans instead of tapping
const CAM_TURN_STEP := PI / 6.0  # rotate buttons turn the view this much
const CAM_TURN_SPEED := 0.005  # radians per pixel dragged
## View angle below the horizon, in degrees. -35.264 is true isometric; steeper
## (towards -90) looks more top-down, so buildings hide less of the streets behind them.
const CAM_PITCH := -35.264
const CAM_SIZE := 30.0       # starting zoom: metres of map visible top to bottom
const CAM_ZOOM_MIN := 12.0
const CAM_ZOOM_MAX := 80.0
const CAM_ZOOM_STEP := 3.0
## Zoom is metres visible per this many pixels of window height: a bigger window
## shows more of the map at the same scale (the HUD keeps its size too).
const CAM_BASE_HEIGHT := 900.0
const WINDOW_MIN_SIZE := Vector2i(1280, 720)
var cam_zoom := CAM_SIZE
var cam_distance := 80.0  # camera stands this far back from the view centre (see _apply_zoom)
var world: Node3D
var hud: CanvasLayer
var ground: Node3D  # ground_layer.gd: the whole town ground, a few meshes plus per-tile data
var block_meshes: Array = []
var block_intact: Array = []  # intact kit mesh per building tile (swapped for rubble on collapse)
var block_rubble := PackedByteArray()  # 1 once a building tile has collapsed to rubble
var fire_lights: Array = []   # OmniLight3D per tile: flickering glow while it burns
var fire_fx: Array = []       # fire_fx.gd effect per burning tile (or null)
var fire_fx_keys: Array[String] = []
var side_fx: Array = []       # flames on exterior walls: 4 slots per tile (one per DIRS face)
var side_fx_keys: Array[String] = []
var audio: Node  # audio.gd: every sound but the fire (synthesised), mute
var fire_sound: AudioStreamPlayer  # fire_sound.gd: the roar and crackle of the fires in view
var fire_labels: Array = []
var building_labels: Array = []
var building_heights: Array[float] = []  # highest point of each building (labels)
var tile_storeys := PackedInt32Array()   # storeys per building tile (garages: 1)
var tile_tops := PackedFloat32Array()    # roof height at the centre of each intact building tile
var pick_heights: Array[float] = []      # distinct roof heights, highest first (mouse picking)
var house_roofs := {}    # Vector2i -> pitched roof of a house tile {ridge_x, a0, a1, half}
var house_tiles := {}    # Vector2i -> true: house tile under a pitched roof (not its garage)
var garage_doors := {}   # Vector2i garage tile -> direction its door faces
var building_mats: Array = []  # per-building base colour (fed to the building shader)
var ground_mats: Array = []    # ShaderMaterial per Mat (road, yard, lot)
var building_mat: ShaderMaterial
var vegetation: Node3D
var pedestrians: Node3D  # people out walking (pedestrians.gd)
var traffic: Node3D      # ambient cars (traffic.gd)
var traffic_lights: Node3D  # signals.gd: every junction's kind, lights and signs
var street_props: Node3D  # street_props.gd: shops, bus stops, benches, letterboxes
var practice_yard: Node3D  # practice_yard.gd: crews drilling in front of the bays; the drill meter
var road_style := {}  # road_style.gd: look per road tile (city, suburb, old town) and lane arrows
var helicopter: Node3D = null  # helicopter.gd: the EMS helicopter while one is about
var heli_left := 0.0           # game seconds until the next one comes
var hospital_center := Vector3.ZERO
var doors := {}  # building id -> [tile, face]
var hover_mesh: MeshInstance3D
var range_mesh: MeshInstance3D
var hose_preview: MeshInstance3D  # planned supply line while placing a hose crew
var preview_supply := ""          # info-panel text for the planned supply line
var visuals_dirty := true
var _mat_cache := {}
var _last_real_ms := 0


func _ready() -> void:
	if "--perf-log" in OS.get_cmdline_args():
		add_child(preload("res://scripts/debug/perf_probe.gd").new())
	saves.setup(self)
	career.setup(saves)
	load_station()
	district = load_district()
	new_city_seed()
	_setup_input()
	_setup_scene()
	audio = AudioScript.new()
	add_child(audio)
	audio.setup(self)
	settings.setup(self)
	hud = HudScript.new()
	add_child(hud)
	hud.setup(self)
	if not manual_step:
		hud.show_menu()
		fire_sound = FireSoundScript.new()
		fire_sound.bus = AudioScript.BUS
		add_child(fire_sound)
	_last_real_ms = Time.get_ticks_msec()


# ---------------------------------------------------------------- setup

func _setup_input() -> void:
	var binds := {
		"cam_left": [KEY_A, KEY_LEFT], "cam_right": [KEY_D, KEY_RIGHT],
		"cam_up": [KEY_W, KEY_UP], "cam_down": [KEY_S, KEY_DOWN],
		"zoom_in": [KEY_EQUAL, KEY_KP_ADD], "zoom_out": [KEY_MINUS, KEY_KP_SUBTRACT],
		"bay_1": [KEY_1], "bay_2": [KEY_2], "bay_3": [KEY_3], "bay_4": [KEY_4], "bay_5": [KEY_5],
		"slowmo": [KEY_SPACE], "fast_forward": [KEY_F], "pause": [KEY_P], "cancel": [KEY_ESCAPE],
		"help": [KEY_F1], "info": [KEY_I], "agent": [KEY_C], "role": [KEY_T], "log": [KEY_L], "return_unit": [KEY_R],
		"mute": [KEY_M], "debug": [KEY_F12],
	}
	for action in binds:
		if InputMap.has_action(action):
			continue  # respect bindings defined in Project Settings
		InputMap.add_action(action)
		for k in binds[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = k
			InputMap.action_add_event(action, ev)


var daylight: Node3D  # sun, moon, sky and night lights (late afternoon -> night)


func _setup_scene() -> void:
	daylight = DaylightScript.new()
	add_child(daylight)
	daylight.setup()
	daylight.update(light_time())
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam_zoom = CAM_SIZE
	_apply_zoom()
	get_viewport().size_changed.connect(_apply_zoom)
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_min_size(WINDOW_MIN_SIZE)
	camera.far = 300.0
	camera.rotation = Vector3(deg_to_rad(CAM_PITCH), deg_to_rad(45.0), 0)
	add_child(camera)
	camera.current = true
	cam_target = Vector3(FireGrid.MAP[0].length() * TILE * 0.5, 0, FireGrid.MAP.size() * TILE * 0.5)
	_update_camera()


## Centre the view on a world position (fire indicator clicks).
func focus_camera(p: Vector3) -> void:
	cam_target = Vector3(p.x, 0.0, p.z)
	_update_camera()


func _zoom(step_size: float) -> void:
	cam_zoom = clampf(cam_zoom + step_size, CAM_ZOOM_MIN, CAM_ZOOM_MAX)
	_apply_zoom()


## Orthographic size follows the window height, so resizing shows more (or less) map.
## The camera backs off as the view grows, so the near edge of the view is never
## clipped, and the shadows reach across everything in view.
func _apply_zoom() -> void:
	var h := get_viewport().get_visible_rect().size.y
	camera.size = cam_zoom * maxf(h, 1.0) / CAM_BASE_HEIGHT
	cam_distance = 60.0 + camera.size
	camera.far = cam_distance * 2.0 + 200.0
	if daylight:
		daylight.set_shadow_distance(cam_distance + camera.size)
	_update_camera()


func make_mat(c: Color, emissive := false, alpha := 1.0) -> StandardMaterial3D:
	var key := "%s|%s|%s" % [c.to_html(), emissive, alpha]
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(c.r, c.g, c.b, alpha)
	if emissive:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = 1.5
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_cache[key] = m
	return m


func cell_to_world(c: Vector2i) -> Vector3:
	return Vector3((c.x + 0.5) * TILE, 0.0, (c.y + 0.5) * TILE)


func world_to_cell(p: Vector3) -> Vector2i:
	return Vector2i(int(floor(p.x / TILE)), int(floor(p.z / TILE)))


func is_in_menu() -> bool:
	return state == State.MENU or demo


## A real shift is on (not the city behind the menu).
func in_mission() -> bool:
	return state == State.PLAYING and not demo


func set_menu_state() -> void:
	_end_practice()
	_clear_mission()
	grid = null
	demo = false
	state = State.MENU
	if audio:
		audio.refresh_mute()


## Main menu: the city runs on behind it (tests and fx-off runs get the empty menu).
func enter_menu() -> void:
	_end_practice()
	if manual_step or not fx_enabled:
		set_menu_state()
	else:
		start_demo()


func start_practice() -> void:
	practice = true
	bank = D.START_BANK
	station_vehicles.assign(D.START_VEHICLES)
	district = "elm"
	time_of_day = 0
	endless = false
	start_mission(0, -1)
	_practice_opening()


## A small fire in a house 6 to 12 tiles from the station; the first alarm waits.
func _practice_opening() -> void:
	callout("Dispatch: Practice! A small fire near the station.")
	for ev in schedule:
		ev.t = float(ev.t) + 30.0  # and the guide keeps pushing them back while it runs
	var st := station_gate()
	var best := -1
	var best_score := INF
	for b in grid.building_names.size():
		if not grid.building_is_house[b]:
			continue
		var tl: Array = grid.building_tiles[b]
		var d := Vector2((tl[0] as Vector2i) - st).length()
		var score := absf(d - 9.0) + (0.0 if grid.building_hazard[b] == D.Fire.NORMAL else 20.0)
		if d >= 6.0 and score < best_score:
			best_score = score
			best = b
	practice_engine = bay_vehicle(0)
	if best < 0 or practice_engine == null:
		practice_step = 0
		return
	grid.building_hazard[best] = D.Fire.NORMAL  # water works on it
	var tiles: Array = grid.building_tiles[best]
	practice_fire = [tiles[0]]
	grid.ignite(tiles[0], D.Fire.NORMAL, 0.4, true, true, true)
	alarms_run += 1
	_set_practice_step(1)
	focus_camera((cell_to_world(st) + cell_to_world(tiles[0])) * 0.5)


func _set_practice_step(k: int) -> void:
	practice_step = k
	if k > 0:
		settings.speak(PRACTICE_STEPS[k])
	if hud:
		hud.refresh_guide()


## Moves the guide on as the player does each step; other alarms wait meanwhile.
func _practice_tick(dt: float) -> void:
	if not practice or practice_step == 0:
		return
	for ev in schedule:
		ev.t = float(ev.t) + dt
	var eng := practice_engine
	if eng == null or not is_instance_valid(eng):
		_set_practice_step(0)
		return
	match practice_step:
		1:
			if selected == eng:
				_set_practice_step(2)
		2:
			if not eng.at_home:
				_set_practice_step(3)
			elif selected != eng:
				_set_practice_step(1)
		3:
			if eng.wet or eng.tank < eng.tank_max() - 0.3:
				_set_practice_step(4)
	if practice_step in [2, 3, 4] and practice_fire_out():
		_practice_done_left = 6.0
		_set_practice_step(5)
	elif practice_step == 5:
		_practice_done_left -= dt
		if _practice_done_left <= 0.0:
			_set_practice_step(0)


func practice_fire_out() -> bool:
	for c in practice_fire:
		if grid.intensity[grid.idx(c)] > 0.0:
			return false
	return true


## Where the guide's hand points (world), or null: the engine, then the fire.
func practice_target() -> Variant:
	if not practice or practice_engine == null or not is_instance_valid(practice_engine):
		return null
	match practice_step:
		1:
			return practice_engine.global_position
		2:
			return cell_to_world(practice_fire[0])
	return null


func _end_practice() -> void:
	practice_step = 0
	practice_fire.clear()
	practice_engine = null
	if hud:
		hud.refresh_guide()
	if not practice:
		return
	practice = false
	load_station()
	restore_picks()


func start_demo() -> void:
	start_mission(0, -1, true)


func is_playing() -> bool:
	return state == State.PLAYING


# ---------------------------------------------------------------- mission

## Index into D.TIME_OF_DAY, chosen in the main menu and remembered in the save file.
var time_of_day := 0


## Daylight time for the current mission moment.
func light_time() -> float:
	var tod: Dictionary = D.TIME_OF_DAY[time_of_day]
	return float(tod.t) + (0.0 if tod.fixed else mission_time)


## Hour of the day (0..24, fractional) right now: follows the light (D.CLOCK_KEYS).
func clock_hour() -> float:
	var tod: Dictionary = D.TIME_OF_DAY[time_of_day]
	var hr := hour_at_light(light_time())
	if tod.fixed:
		hr += mission_time * D.CLOCK_RATE_FIXED
	return fposmod(hr, 24.0)


## Clock hour (unwrapped) for daylight time t.
static func hour_at_light(t: float) -> float:
	var keys: Array = D.CLOCK_KEYS
	if t <= float(keys[0][0]):
		return float(keys[0][1])
	for i in keys.size() - 1:
		var a: Array = keys[i]
		var b: Array = keys[i + 1]
		if t <= float(b[0]):
			return lerpf(float(a[1]), float(b[1]), (t - float(a[0])) / (float(b[0]) - float(a[0])))
	var last: Array = keys[keys.size() - 1]
	return float(last[1]) + (t - float(last[0])) * D.CLOCK_RATE_LATE


## "21:35"
func clock_text() -> String:
	var m := int(clock_hour() * 60.0) % (24 * 60)
	return "%02d:%02d" % [m / 60, m % 60]


## A 24-value hourly curve (D.TRAFFIC_CURVE, D.PEDESTRIAN_CURVE) at the current hour, interpolated.
func busy(curve: Array) -> float:
	var hr := clock_hour()
	var a := int(floor(hr)) % 24
	return lerpf(float(curve[a]), float(curve[(a + 1) % 24]), hr - floor(hr))


## The setters store the pick in the active slot unless `save` is false (the New card
## only saves its picks once Start is pressed).
func set_time_of_day(k: int, save := true) -> void:
	time_of_day = clampi(k, 0, D.TIME_OF_DAY.size() - 1)
	if save:
		saves.set_value("settings", "time_of_day", time_of_day)
	daylight.update(light_time())


## Difficulty picked in the menu (Play starts with it), remembered in the save file.
func set_difficulty(k: int, save := true) -> void:
	difficulty = clampi(k, 0, D.DIFFICULTY.size() - 1)
	if save:
		saves.set_value("settings", "difficulty", difficulty)


func load_difficulty() -> int:
	return clampi(int(saves.get_value("settings", "difficulty", 1)), 0, D.DIFFICULTY.size() - 1)


func set_district(id: String, save := true) -> void:
	district = Districts.info(id).id
	if save:
		saves.set_value("settings", "district", district)


func load_district() -> String:
	var id: String = Districts.info(str(saves.get_value("settings", "district", "elm"))).id
	return "elm" if district_lock(id) > 0 else id  # (a locked town falls back to Elm Park)


func new_city_seed() -> void:
	city_seed = randi_range(1, 99999)


func load_time_of_day() -> int:
	return clampi(int(saves.get_value("settings", "time_of_day", 0)), 0, D.TIME_OF_DAY.size() - 1)


func start_mission(diff: int, seed_value := -1, demo_run := false) -> void:
	_clear_mission()
	practice_step = 0  # the practice guide only runs from start_practice
	practice_fire.clear()
	demo = demo_run
	if demo:
		diff = 0  # the menu city is always an Easy shift
	_demo_restart = false
	_demo_think = 0.0
	_demo_focus_left = 0.0
	_demo_alarms_seen = 0
	_demo_hold = 0.0
	difficulty = diff
	var cfg: Dictionary = D.DIFFICULTY[diff]
	if seed_value < 0:
		seed_value = randi()
	rng.seed = seed_value
	grid = FireGrid.new()
	grid.map = Districts.layout(district, city_seed)
	grid.electric = incident_on("electric")
	grid.setup(seed_value, cfg.spread)
	grid.max_burning = int(cfg.max_tiles)  # raised by built bays in refresh_fire_cap()
	money = bank
	mission_time = 0.0
	helicopter = null
	heli_left = randf_range(D.HELI_GAP_MIN * 0.25, D.HELI_GAP_MIN)
	sim_accum = 0.0
	victims_saved = 0
	victims_lost = 0
	accidents_cleared = 0
	buildings_lost = 0
	tiles_extinguished = 0
	out_at.clear()
	career.start_shift()
	last_stars.clear()
	won = false
	last_score = -1
	manual_slow = false
	fast_forward = false
	paused = false
	schedule = D.SCHEDULE.duplicate(true)
	alarms_run = 0
	endless_wave = 0
	_extend_endless()
	alarm_waiting = false
	daylight.update(light_time())
	_build_world()
	_roll_in_vehicles()
	state = State.PLAYING
	hud.clear_callouts()
	apply_label_layer()
	audio.refresh_mute()
	if demo:
		cam_zoom = DEMO_ZOOM
		_apply_zoom()
		focus_camera(cell_to_world(station_bay()))
		_demo_focus = cam_target
		_demo_opening()
		visuals_dirty = true
		return
	cam_zoom = CAM_SIZE
	_apply_zoom()
	hud.show_game()
	if practice:
		visuals_dirty = true
		return  # _practice_opening sets the scene; the alarms wait for the guide
	callout("Dispatch: Fire reported on the block. Read the fire: %sheavy black smoke = oil, clean flames = normal."
		% ("blue sparks = electrical, " if incident_on("electric") else ""))
	_run_schedule()
	visuals_dirty = true


func _clear_mission() -> void:
	if audio:
		audio.stop_all()
	for n in crews + units + victims + ambulances + transports:
		if is_instance_valid(n):
			n.queue_free()
	transports.clear()
	crews.clear()
	units.clear()
	victims.clear()
	accidents.clear()  # their nodes go with the world
	car_fires.clear()
	ambulances.clear()
	next_ambulance_bay = 0
	station = null
	water_points.clear()
	selected = null
	if daylight:
		daylight.forget_materials()
	if world:
		world.queue_free()
		world = null


func set_endless(v: bool, save := true) -> void:
	endless = v
	if save:
		saves.set_value("settings", "endless", endless)


func load_endless() -> bool:
	return bool(saves.get_value("settings", "endless", false))


## Endless mode: keep at least two alarms queued, each a little sooner and
## (outbreaks) with a few more people inside than the last.
func _extend_endless() -> void:
	if not (endless or demo):
		return
	while schedule.size() < 2:
		endless_wave += 1
		var last_t: float = float(schedule.back().t) if not schedule.is_empty() else mission_time
		var gap := maxf(D.ENDLESS_MIN_GAP, D.ENDLESS_START_GAP - endless_wave * D.ENDLESS_GAP_STEP)
		var ev := {"t": last_t + gap, "gap": gap}  # gap: as planned (t may be pushed later)
		if endless_wave % D.ENDLESS_FLAREUP_EVERY == 0:
			ev.kind = "flareup"
		elif endless_wave % D.ENDLESS_ACCIDENT_EVERY == 0 and incident_on("fuel_leak"):
			ev.kind = "accident"
			ev.trapped = mini(3, 1 + endless_wave / 8)
			ev.fire = endless_wave % 2 == 0
		elif endless_wave % D.ENDLESS_CAR_FIRE_EVERY == 0 and incident_on("car_fire"):
			ev.kind = "car_fire"
		else:
			ev.kind = "outbreak"
			ev.mobile = mini(D.ENDLESS_MAX_MOBILE, rng.randi_range(0, 1) + endless_wave / 6)
			ev.trapped = mini(D.ENDLESS_MAX_TRAPPED, (endless_wave % 2) + endless_wave / 10)
		schedule.append(ev)


## Incidents tree: kind id ("electric", "car_fire", "fuel_leak") happens in this save.
## The menu's demo city shows everything.
func incident_on(id: String) -> bool:
	return demo or career.has(id)


## The station style this save builds (today's until Station styles is bought).
func station_style() -> String:
	var s: String = career.style
	if demo or not career.has("paint") or not D.STATION_STYLES.has(s):
		return "today"
	return s


## Decoration tree: thing id ("flag", "flowers", "dog") is on the station in this save.
## The menu's demo city shows everything.
func deco_on(id: String) -> bool:
	return demo or career.has(id)


## The agent after a (C key): CO2 only once electrical fires are unlocked.
func next_agent(a: int) -> int:
	var n := (a + 1) % D.AGENT_NAMES.size()
	if n == D.Agent.CO2 and not incident_on("electric"):
		n = D.Agent.WATER
	return n


## Endless mode: the player calls it a day; scored like a finished shift.
func end_shift() -> void:
	if state == State.PLAYING and endless:
		_end_mission(true, "Shift ended. %d alarms answered." % alarms_run)


## Incidents going on now: fire sites plus car crashes plus car fires (until towed).
func incidents() -> int:
	return grid.fire_sites() + accidents.size() + car_fires.size()


## How many incidents may run at once: the difficulty's base, plus one for every
## `bays_per_site` bays past the first two (a bigger station takes on more; not on Easy),
## never above `max_sites_cap`. With `extra_site_vehicles` set (Normal) a second incident
## only comes while the station owns that many vehicles and `extra_site_ready` of them
## stand ready in their bay; otherwise it is one at a time. Easy: always 1. Normal: 1 or 2.
func incident_cap() -> int:
	var cfg: Dictionary = D.DIFFICULTY[difficulty]
	var per: int = int(cfg.bays_per_site)
	var cap: int = int(cfg.max_sites) + (maxi(0, bays_built() - 2) / per if per > 0 else 0)
	var top: int = int(cfg.get("max_sites_cap", 0))
	if top > 0:
		cap = mini(cap, top)
	var need: int = int(cfg.get("extra_site_vehicles", 0))
	if cap > 1 and need > 0 and (vehicles_owned() < need or vehicles_ready() < int(cfg.get("extra_site_ready", 0))):
		cap = 1
	return cap


## Bays with a vehicle bought for them.
func vehicles_owned() -> int:
	return bays_built() - station_vehicles.count("")


## Vehicles standing in their bay ready to go out (a carrier with its crew aboard).
func vehicles_ready() -> int:
	var n := 0
	for k in bays_built():
		var v := bay_vehicle(k)
		if v and v.at_home and (v.kind != MobileUnitScript.Kind.TRANSPORT or v.loaded):
			n += 1
	return n


## The burning-tile cap grows with the station too (up to `max_tiles_cap`, if set).
func refresh_fire_cap() -> void:
	if grid == null:
		return
	var cfg: Dictionary = D.DIFFICULTY[difficulty]
	var tiles: int = int(cfg.max_tiles) + int(cfg.tiles_per_bay) * maxi(0, bays_built() - 2)
	var top: int = int(cfg.get("max_tiles_cap", 0))
	grid.max_burning = mini(tiles, top) if top > 0 else tiles


## Runs due alarms, but never more fire sites at once than the difficulty allows:
## a due alarm waits until a site is put out. Keeps the fire load affordable.
func _run_schedule() -> void:
	alarm_waiting = false
	if schedule.is_empty() or mission_time < float(schedule[0].t):
		return
	var cfg: Dictionary = D.DIFFICULTY[difficulty]
	refresh_fire_cap()
	if incidents() >= incident_cap() or grid.burning_count() >= grid.max_burning:
		alarm_waiting = true
		return
	var ev: Dictionary = schedule.pop_front()
	if fast_forward:
		fast_forward = false
		callout("New alarm: back to normal speed.")
	alarms_run += 1
	audio.play_ui("alarm", -2.0)
	_dispatch(ev)
	_extend_endless()
	if not schedule.is_empty():
		schedule[0].t = maxf(float(schedule[0].t), mission_time + D.MIN_EVENT_GAP)


## Start alarm ev (a SCHEDULE entry). Locked incidents (Incidents tree) are swapped.
func _dispatch(ev: Dictionary) -> void:
	if ev.kind == "outbreak":
		_outbreak(int(ev.mobile), int(ev.trapped))
	elif ev.kind == "accident":
		if incident_on("fuel_leak"):
			_accident(int(ev.trapped), bool(ev.get("fire", false)))
		else:
			_outbreak(0, int(ev.trapped))  # crashes locked (Incidents tree): a house fire instead
	elif ev.kind == "car_fire":
		if not incident_on("car_fire") or not _car_fire():
			_flareup()  # no car parked in a lot right now
	else:
		_flareup()


func _outbreak(mobile: int, trapped: int) -> void:
	var fresh: Array[int] = []       # never burned: the first choice
	var candidates: Array[int] = []  # not burning now
	var fallback: Array[int] = []
	for b in grid.building_names.size():
		if grid.building_destroyed[b]:
			continue
		fallback.append(b)
		var burning := false
		var burned := false
		for c in grid.building_tiles[b]:
			if grid.is_burning(c):
				burning = true
			if grid.ever_burned[grid.idx(c)] == 1:
				burned = true
		if not burning:
			candidates.append(b)
			if not burned:
				fresh.append(b)
	if not fresh.is_empty():
		candidates = fresh
	if candidates.is_empty():
		candidates = fallback
	if candidates.is_empty():
		return
	var b := candidates[rng.randi_range(0, candidates.size() - 1)]
	var tiles: Array = grid.building_tiles[b]
	var origin: Vector2i = tiles[rng.randi_range(0, tiles.size() - 1)]
	grid.ignite(origin, -1, 0.35, false, false, true)
	var extra := ""
	for k in mobile:
		spawn_victim(VictimScript.Kind.MOBILE, tiles[rng.randi_range(0, tiles.size() - 1)])
	if trapped > 0:
		# Trapped victims sit in the tile farthest from the fire's origin.
		var far: Vector2i = tiles[0]
		for c in tiles:
			if Vector2(c - origin).length() > Vector2(far - origin).length():
				far = c
		for k in trapped:
			spawn_victim(VictimScript.Kind.TRAPPED, far)
		extra = " %d trapped inside. Send a rescue crew." % trapped
	callout("Dispatch: New outbreak at Building %s.%s" % [grid.building_names[b], extra])
	visuals_dirty = true


## A crash near a junction: one or two cars, `trapped` occupants to cut free, fuel on the
## road, and (fire) a leak that lights the wreck unless it is foamed in time.
func _accident(trapped: int, fire: bool) -> void:
	var at := _accident_tiles()
	if at.is_empty():
		return
	var w := WreckScript.new()
	world.add_child(w)
	audio.play_at("crash", cell_to_world(at[0]))
	w.setup(self, at, trapped, fire)
	accidents.append(w)
	var what := "Two cars" if at.size() > 1 else "A car"
	var msg := "Dispatch: Car crash! %s, road blocked." % what
	if trapped > 0:
		msg += " %d trapped: send a rescue crew to cut them free." % trapped
	msg += " Fuel on the road: foam it before it lights."
	callout(msg)
	visuals_dirty = true


## Road tiles for a crash: a stretch of lane near a junction, clear of the station and
## hospital, of fire and of other crashes. Sometimes two cars (two tiles along the lane).
func _accident_tiles() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var cands: Array[Vector2i] = []
	for i in grid.mat.size():
		var c := grid.cell_of(i)
		if _crash_ok(c):
			cands.append(c)
	if cands.is_empty():
		return out
	var c: Vector2i = cands[rng.randi_range(0, cands.size() - 1)]
	out.append(c)
	if rng.randf() < 0.6:
		var lane: Vector2i = traffic.lane_dir(c) if traffic else Vector2i(1, 0)
		for n in [c + lane, c - lane]:
			if _crash_ok(n):
				out.append(n)
				break
	return out


func _crash_ok(c: Vector2i) -> bool:
	if not grid.is_street(c) or grid.crossing(c) != 0 or grid.blocked_set.has(c) or grid.water_at.has(c):
		return false
	if grid.is_junction(c) or grid.lane_dir(c) == Vector2i.ZERO:
		return false  # on a junction, or not a lane
	if vehicle_on(c) or (traffic and traffic.no_stop.has(c)):
		return false
	var near_junction := false
	for y in range(c.y - 3, c.y + 4):
		for x in range(c.x - 3, c.x + 4):
			var n := Vector2i(x, y)
			if not grid.in_bounds(n):
				continue
			if grid.lot_set.has(n) or grid.is_burning(n) or grid.blocked_set.has(n):
				return false
			if absi(n.x - c.x) + absi(n.y - c.y) <= 2 and grid.is_street(n) and grid.is_junction(n):
				near_junction = true
	return near_junction


## A car parked in a shop's lot catches fire (a small call: one engine with water).
## False if no car stands in a lot right now.
func _car_fire() -> bool:
	if traffic == null:
		return false
	var cands: Array = traffic.fire_candidates()
	if cands.is_empty():
		return false
	var car: Node3D = cands[rng.randi_range(0, cands.size() - 1)]
	var f := CarFireScript.new()
	world.add_child(f)
	f.setup(self, car)
	car_fires.append(f)
	callout("Dispatch: A parked car is on fire at the shops! Send an engine with water.")
	visuals_dirty = true
	return true


## Car fire f is out: put out by the crews (pays), or burnt out by itself.
func on_car_fire_out(f: Node3D) -> void:
	if f.put_out:
		money += D.MONEY_CAR_FIRE
		callout("Car fire out. +$%s. A tow truck comes for the car." % D.num(D.MONEY_CAR_FIRE))
	else:
		callout("The car burnt out. A tow truck comes for it.")
	visuals_dirty = true


## The tow truck took the burnt car away: its spot is free again.
func on_car_fire_cleared(f: Node3D) -> void:
	car_fires.erase(f)
	f.queue_free()
	visuals_dirty = true


## A vehicle may stand on tile n as far as parking lots go: off the lots, or in a lot
## spot nobody else has (never on the aisle or in the mouth: that would shut the lot).
func lot_ok(n: Vector2i, who: Node = null) -> bool:
	if not grid.park_set.has(n):
		return true
	return grid.spot_front.has(n) and (traffic == null or not traffic.spot_taken(n, who))


## The free lot spot nearest tile c in c's parking lot (-1, -1 if it is full).
func free_spot_near(c: Vector2i, who: Node = null) -> Vector2i:
	var lot: Dictionary = grid.lot_at(c)
	var best := Vector2i(-1, -1)
	var best_d := INF
	if lot.is_empty():
		return best
	for sp: Vector2i in lot.spots:
		if lot_ok(sp, who) and not grid.is_burning(sp):
			var d := Vector2(sp - c).length()
			if d < best_d:
				best_d = d
				best = sp
	return best


## The tow trucks took the last car of crash w away: the road is open.
func on_accident_cleared(w: Node3D) -> void:
	accidents.erase(w)
	accidents_cleared += 1
	money += D.MONEY_ACCIDENT_CLEARED
	callout("Road open again: crash cleared. +$%s" % D.num(D.MONEY_ACCIDENT_CLEARED))
	w.queue_free()
	visuals_dirty = true


func _flareup() -> void:
	var cand: Array[Vector2i] = []
	for t: Vector2i in out_at.keys():
		var i := grid.idx(t)
		var ob := grid.bld[i]
		if mission_time - float(out_at[t]) > D.FLAREUP_WINDOW or (ob >= 0 and grid.building_destroyed[ob]):
			out_at.erase(t)
		elif grid.intensity[i] <= 0.0 and grid.fuel[i] > 0.2:
			cand.append(t)
	if cand.is_empty():
		_outbreak(0, 0)  # nothing put out lately: a new fire somewhere else
		return
	var c: Vector2i = cand[rng.randi_range(0, cand.size() - 1)]
	out_at.erase(c)
	grid.ignite(c, grid.ftype[grid.idx(c)], 0.4, false, false, true)
	var b := grid.bld[grid.idx(c)]
	var where := ("Building %s" % grid.building_names[b]) if b >= 0 else "tile %s" % c
	callout("Radio: Flare-up at %s! Hot spot re-ignited." % where)
	visuals_dirty = true


func spawn_victim(kind: int, c: Vector2i) -> Node3D:
	var v := VictimScript.new()
	world.add_child(v)
	v.setup(self, kind, c)
	victims.append(v)
	return v


func on_victim_saved(v: Node3D, rescued: bool) -> void:
	if v.st == VictimScript.St.SAVED or v.st == VictimScript.St.LOST:
		return
	v.st = VictimScript.St.SAVED
	victims_saved += 1
	audio.play_ui("saved")
	var reward := D.MONEY_RESCUE if rescued else D.MONEY_ESCAPE
	money += reward
	callout("%s Victim safe. +$%s" % ["Crew:" if rescued else "Civilian reached an exit.", D.num(int(reward))])
	victims.erase(v)
	v.queue_free()


## A rescue crew put victim v down at the kerb: the hospital sends an ambulance.
func on_victim_out(v: Node3D) -> void:
	# The crew's own kerb tile (the stretcher can hang over the next tile, maybe a junction).
	var by = v.carried_by
	var c: Vector2i = by.cell if by != null and is_instance_valid(by) else world_to_cell(v.position)
	v.put_down(c, sidewalk_spot(c))
	var a := AmbulanceScript.new()
	world.add_child(a)
	a.dispatch(self, hospital_bay(), v)
	ambulances.append(a)
	callout("Crew: victim is out. Ambulance dispatched from the hospital.")


## Hitboxes: every crew, engine and ambulance takes up its tile and the tile it is
## stepping into; no other unit moves in there. The station and hospital lots are exempt (garages).
func tile_taken(c: Vector2i, who: Node) -> bool:
	if grid.blocked_set.has(c):
		# A wreck: only a crew on foot gets onto it, at the end of its walk (the victim inside).
		return who == null or who.drives() or who.path.size() != 1 or who.path[0] != c
	if grid.lot_set.has(c):
		return false
	var others: Array = crews + units + ambulances + transports
	if traffic:
		others += traffic.cars
	for n in others:
		if n == who or not is_instance_valid(n) or n.is_queued_for_deletion() or not n.in_traffic():
			continue
		if n.cell == c or (n.stepping_to == c and not n.path.is_empty()):
			return true
	return false


## May `who` step into `next` this frame? Blocked units wait, re-route around the
## unit in the way after BLOCK_REPLAN_TIME, and squeeze past after BLOCK_SQUEEZE_TIME.
func traffic_gate(who: Node, next: Vector2i, delta: float) -> bool:
	if who.stepping_to == next:
		return true
	# Never park on top of another vehicle: the last step waits while one stands there,
	# and after a while the vehicle looks for another spot.
	if who.drives() and who.path.size() == 1 and not grid.lot_set.has(next) and who.get("returning") != true \
			and vehicle_parked_at(next, who):
		who.blocked_for += delta
		if who.blocked_for >= D.BLOCK_REPLAN_TIME and who.has_method("repick_stop"):
			who.blocked_for = 0.0
			who.repick_stop()
		return false
	if not tile_taken(next, who) or (who.blocked_for >= D.BLOCK_SQUEEZE_TIME and may_squeeze(who, next)):
		who.stepping_to = next
		who.blocked_for = 0.0
		return true
	var before: float = who.blocked_for
	who.blocked_for += delta
	if before < D.BLOCK_REPLAN_TIME and who.blocked_for >= D.BLOCK_REPLAN_TIME:
		_route_around(who)
	return false


## After waiting, `who` may push past whatever holds `next`. Ambient cars never do, and
## a fire service vehicle with its beacons off queues behind cars like everyone else,
## unless the car is waiting head-on for its own tile (then neither would ever move).
func may_squeeze(who: Node, next: Vector2i) -> bool:
	if not who.can_squeeze() or grid.blocked_set.has(next):
		return false
	var lb = who.get("light_bar")
	if lb != null and not lb.active and traffic and traffic.car_blocks(next) and not traffic.car_head_on(next, who.cell):
		return false
	return true


## Something to deal with (fire) within D.INCIDENT_RADIUS tiles of c.
func incident_near(c: Vector2i) -> bool:
	var r: int = D.INCIDENT_RADIUS
	for y in range(maxi(c.y - r, 0), mini(c.y + r + 1, grid.h)):
		for x in range(maxi(c.x - r, 0), mini(c.x + r + 1, grid.w)):
			if grid.intensity[y * grid.w + x] > 0.0:
				return true
	for w in accidents:
		for t in w.tiles + w.spills:
			if maxi(absi(t.x - c.x), absi(t.y - c.y)) <= r:
				return true
	return false


## New route to the same destination that avoids tiles other units hold.
## Keeps the old route (and keeps waiting) when there is no way around. A vehicle
## without its beacons on never goes round by the oncoming lane: it waits in the queue
## (otherwise cars queueing at a stop sign swing sideways to overtake).
func _route_around(who: Node) -> void:
	var dest: Vector2i = who.path[who.path.size() - 1]
	var ok := func(c: Vector2i) -> bool: return who.passable(c) and not tile_taken(c, who)
	var p: Array[Vector2i]
	if who.drives():
		p = grid.road_path(who.cell, {dest: true}, ok, not who.may_go_wrong_way())
		var lb = who.get("light_bar")
		if lb == null or not lb.active:
			for i in range(1, p.size()):
				if _against_traffic(p[i - 1], p[i]):
					return
	else:
		p = grid.bfs_path(who.cell, {dest: true}, ok)
	if p.size() > 1 and p[1] != who.path[0]:
		p.remove_at(0)
		who.path = p


## Driving from a to b goes against the lanes: up the wrong lane, or sideways across the
## centre line between junctions (a U-turn or an overtake).
func _against_traffic(a: Vector2i, b: Vector2i) -> bool:
	return grid.is_street(b) and (grid.wrong_lane(b, b - a) or grid.crosses_centre(a, b))


## A crew transport is back in the station: a carrier parks in its bay, a van
## without a bay leaves the map.
func on_transport_home(t: Node3D) -> void:
	if t.bay >= 0:
		on_unit_returned(t)
		return
	if selected == t:
		_set_selected(null)
	transports.erase(t)
	t.queue_free()


## Hose and rescue crews ride out in a transport van; `crew.riding` must be set
## before the crew's own setup (see make_transport), then this sends the van off.
func make_transport() -> Node3D:
	var van := CrewTransportScript.new()
	world.add_child(van)
	transports.append(van)
	return van


func on_ambulance_home(a: Node3D) -> void:
	ambulances.erase(a)
	a.queue_free()


func on_victim_lost(v: Node3D, why: String) -> void:
	if v.st == VictimScript.St.SAVED or v.st == VictimScript.St.LOST:
		return
	v.st = VictimScript.St.LOST
	victims_lost += 1
	audio.play_ui("lost")
	callout("Radio: Victim lost. They %s." % why)
	victims.erase(v)
	v.queue_free()


func on_unit_lost(u: Node3D) -> void:
	callout("Radio: %s caught in the flames and lost!" % u.display_name())
	units.erase(u)
	if selected == u:
		selected = null
	u.die()


# ---------------------------------------------------------------- fire station

## Station bay tile a vehicle with no bay of its own drives out of (the first bay).
func station_bay() -> Vector2i:
	return grid.station_bays[0]


## Road tile where the trucks from the first bay reach the street (past the practice
## yard): distances "from the station" are measured from here.
func station_gate() -> Vector2i:
	var yard: Array[Vector2i] = grid.bay_yard(0)
	if yard.is_empty():
		return grid.bay_apron(0)
	return yard[yard.size() - 1] + grid.STATION_DOOR


## Hospital bay the next ambulance drives out of (the station's if the map has no hospital).
func hospital_bay() -> Vector2i:
	var bays: Array[Vector2i] = grid.hospital_bays
	if bays.is_empty():
		return station_bay()
	var b := bays[next_ambulance_bay % bays.size()]
	next_ambulance_bay += 1
	return b


## Tiles walked/driven from the station to c, avoiding buildings and fire (-1: no route).
func station_distance(c: Vector2i) -> int:
	var p := grid.bfs_path(grid.station_bays[0], {c: true}, _street_passable)
	return p.size() - 1


func _street_passable(c: Vector2i) -> bool:
	var i := grid.idx(c)
	return grid.mat[i] != D.Mat.BUILDING and grid.intensity[i] < D.ENGINE_MAX_HEAT


## Safe kerbside drop-off for rescued victims: a road tile (not the station or hospital),
## nothing burning on it or within DROP_CLEAR_RADIUS tiles.
func is_drop_tile(c: Vector2i) -> bool:
	if not grid.in_bounds(c) or grid.lot_set.has(c) or grid.park_set.has(c) or grid.mat[grid.idx(c)] != D.Mat.ROAD \
			or grid.blocked_set.has(c) or grid.spill_set.has(c):
		return false
	if vehicle_on(c) or sidewalk_dir(c) == Vector2i.ZERO:
		return false  # victims are laid on the sidewalk beside the kerb, never in the road
	for d in FireGrid.DIRS:  # not right at a crash: the ambulance would park in the tow trucks' way
		if grid.blocked_set.has(c + d):
			return false
	var r := D.DROP_CLEAR_RADIUS
	for y in range(c.y - r, c.y + r + 1):
		for x in range(c.x - r, c.x + r + 1):
			if grid.is_burning(Vector2i(x, y)):
				return false
	return true


## Direction from road tile c to a sidewalk strip beside it (a yard rather than a
## building when there is a choice), or ZERO if it has none (junctions, lots).
func sidewalk_dir(c: Vector2i) -> Vector2i:
	var out := Vector2i.ZERO
	for d in FireGrid.DIRS:
		var n: Vector2i = c + d
		if grid.walk_sides(n).is_empty():
			continue
		if grid.bld[grid.idx(n)] < 0:
			return d
		if out == Vector2i.ZERO:
			out = d
	return out


## A spot on the sidewalk strip beside road tile c, where a rescued victim lies waiting
## for the ambulance (the tile centre if c has no sidewalk).
func sidewalk_spot(c: Vector2i) -> Vector3:
	var d := sidewalk_dir(c)
	if d == Vector2i.ZERO:
		# No sidewalk right here (a junction): the nearest road tile next to one.
		for r in 3:
			for n in [c + Vector2i(r + 1, 0), c - Vector2i(r + 1, 0), c + Vector2i(0, r + 1), c - Vector2i(0, r + 1)]:
				if grid.is_street(n) and sidewalk_dir(n) != Vector2i.ZERO:
					return sidewalk_spot(n)
		return cell_to_world(c)
	var at := cell_to_world(c)
	var side := Vector3(d.x, 0, d.y)
	var along := Vector3(d.y, 0, -d.x)
	return at + side * (TILE * 0.5 + D.SIDEWALK_W * 0.5) + along * randf_range(-0.5, 0.5)


## Where victim v is: their crash ({"wreck": w}) or building / tile ({"bld": b, "cell": c}).
func victim_scene(v: Node3D) -> Dictionary:
	for w in accidents:
		if is_instance_valid(w) and w.victims.has(v):
			return {"wreck": w}
	return {"bld": grid.bld[grid.idx(v.cell)], "cell": v.cell}


## The nearest person at `scene` (see victim_scene) still waiting for a rescue crew that
## no other crew is already going for, or null once everyone there is out.
func next_victim_at(scene: Dictionary, who: Node3D) -> Node3D:
	var cands: Array = []
	if scene.has("wreck"):
		var w = scene["wreck"]
		if not is_instance_valid(w):
			return null
		cands = w.victims
	else:
		var b: int = scene.get("bld", -1)
		for v in victims:
			if (b >= 0 and grid.bld[grid.idx(v.cell)] == b) or (b < 0 and v.cell == scene.get("cell")):
				cands.append(v)
	var best: Node3D = null
	var best_d := INF
	for v in cands:
		if not is_instance_valid(v) or not v.needs_rescue() or _rescue_taken(v, who):
			continue
		var d := Vector2(v.cell - who.cell).length()
		if d < best_d:
			best_d = d
			best = v
	return best


## Another crew is already on its way to, or cutting free, victim v.
func _rescue_taken(v: Node3D, who: Node3D) -> bool:
	for n in units + crews:
		if n != who and is_instance_valid(n) and n.alive and (n.get("target_victim") == v or n.get("cutting") == v):
			return true
	return false


## An engine, crew van or ambulance stands on tile c (parked ones included).
func vehicle_on(c: Vector2i) -> bool:
	for n in units + ambulances + transports:
		if is_instance_valid(n) and not n.is_queued_for_deletion() and n.alive and n.drives() and n.cell == c:
			return true
	return false


func drop_tiles() -> Dictionary:
	var out := {}
	for i in grid.mat.size():
		var c := grid.cell_of(i)
		if is_drop_tile(c):
			out[c] = true
	return out


## Names over buildings, vehicles and people: never behind the menu, else as in Settings.
func apply_label_layer() -> void:
	if camera == null:
		return
	var show := not demo and bool(settings.get_value("labels"))
	camera.cull_mask = 0xFFFFF if show else 0xFFFFF & ~D.LABEL_LAYER


func callout(text: String) -> void:
	var stamp := "%02d:%02d" % [int(mission_time) / 60, int(mission_time) % 60]
	if hud:
		hud.add_callout("[%s] %s" % [stamp, text])
	if audio and in_mission():
		audio.radio()
		settings.speak(text)
	if manual_step and verbose_callouts:
		print("  callout [%s] %s" % [stamp, text])


## Called by crews and engines.
func spray(from: Vector3, target: Vector2i, agent: int, power: float) -> void:
	if demo:
		power *= DEMO_SPRAY_MULT
	var r := grid.apply_agent(target, agent, power)
	if not r.hit:
		return
	if r.extinguished:
		tiles_extinguished += 1
		out_at[target] = mission_time
		money += D.MONEY_EXTINGUISH
		visuals_dirty = true
	if (r.spread as Array).size() > 0:
		visuals_dirty = true
	if r.worse:
		var key := "%d" % agent
		if mission_time >= float(warn_cooldown.get(key, -100.0)):
			warn_cooldown[key] = mission_time + 8.0
			var b := grid.bld[grid.idx(target)]
			var where := ("Building %s" % grid.building_names[b]) if b >= 0 else "the yard"
			var msg := "Radio: %s is making the fire at %s WORSE!" % [D.AGENT_NAMES[agent], where]
			if (r.spread as Array).size() > 0:
				msg += " Burning liquid is splashing."
			callout(msg)


## Where a stream aimed at tile c lands. For a building tile seen from outside,
## the stream hits the facing wall (where the window flames are), else the roof.
func impact_point(c: Vector2i, from := Vector2i(-1, -1)) -> Vector3:
	var i := grid.idx(c)
	var top := _tile_top(i)
	if grid.bld[i] >= 0 and grid.fuel[i] > 0.0 and from.x >= 0:
		var d := from - c
		var face := Vector2i(signi(d.x), 0) if absi(d.x) >= absi(d.y) else Vector2i(0, signi(d.y))
		var n := c + face
		if face != Vector2i.ZERO and (not grid.in_bounds(n) or grid.bld[grid.idx(n)] != grid.bld[i]):
			return cell_to_world(c) + Vector3(face.x, 0, face.y) * (TILE * 0.5) + Vector3(0, top * 0.55, 0)
	return cell_to_world(c) + Vector3(0, top + 0.3, 0)


# ---------------------------------------------------------------- water supply

## Every engine and hose crew needs a charged supply line before it can spray.
## Sources: hydrants and ponds, a hooked-up engine, or a tap (wye) on a charged
## crew's line. Lines are walked around buildings and burning tiles.

func hose_passable(c: Vector2i) -> bool:
	var i := grid.idx(c)
	return grid.mat[i] != D.Mat.BUILDING and grid.intensity[i] <= 0.0 and not grid.lot_set.has(c)


## What a hose tile costs when routing a supply line: sidewalk strips are cheapest, then
## yards; a road only to cross it (cars drive over a hose lying in the road).
func hose_cost(c: Vector2i) -> int:
	if grid.is_street(c):
		return 6
	return 2 if not grid.walk_sides(c).is_empty() else 3


## Where on tile c a hose lies (and the crew laying it walks): on the sidewalk strip of a
## tile that fronts a road, at the kerb edge of a road tile, else the tile's centre.
func hose_spot(c: Vector2i) -> Vector3:
	var at := cell_to_world(c)
	if not grid.in_bounds(c):
		return at
	var sides: Array[Vector2i] = []
	if grid.is_street(c):
		for d in FireGrid.DIRS:
			var n: Vector2i = c + d
			if grid.in_bounds(n) and not grid.is_street(n) and not grid.lot_set.has(n) and grid.mat[grid.idx(n)] != D.Mat.ROAD:
				sides.append(d)
				break  # the first kerb in DIRS order: the same side all along a road
		if sides.is_empty():
			return at  # a junction: cross in the middle
		var dk: Vector2i = sides[0]
		return at + Vector3(dk.x, 0, dk.y) * (TILE * 0.5 - 0.25)
	for k in grid.walk_sides(c):
		sides.append(FireGrid.DIRS[k])
	if sides.is_empty():
		return at
	var sum := Vector2i.ZERO
	for d in sides:
		sum += d
	if sum == Vector2i.ZERO:
		sum = sides[0]  # roads on opposite sides: keep to one strip
	return at + Vector3(signi(sum.x), 0, signi(sum.y)) * (TILE * 0.5 - D.SIDEWALK_W * 0.5)


## Where a crew on foot can lay hose: as hose_passable, and round parked vehicles.
func hose_walkable(c: Vector2i) -> bool:
	return hose_passable(c) and not vehicle_parked_at(c)


## A vehicle stands still on tile c (parked on a job, waiting, or in its bay), other than
## `own`: people on foot walk round it, and only climb into their own (their path's goal).
func vehicle_parked_at(c: Vector2i, own: Node = null) -> bool:
	var key := "%d|%f" % [Engine.get_process_frames(), mission_time]
	if key != _parked_key:
		_parked_key = key
		_parked.clear()
		for v in units + transports + ambulances:
			if is_instance_valid(v) and not v.is_queued_for_deletion() and v.alive and v.drives() \
					and v.path.is_empty():
				if not _parked.has(v.cell):
					_parked[v.cell] = []
				_parked[v.cell].append(v)
	if not _parked.has(c):
		return false
	for v in _parked[c]:
		if v != own:
			return true
	return false


func outlets_used(src) -> int:
	var n := 0
	for x in crews + units:  # rescue crews have no supply line
		if is_instance_valid(x) and x.get("supply") == src:
			n += 1
	return n


## True if `node` draws its water through `root` (directly or down a chain).
func depends_on(node, root) -> bool:  # untyped: either may be freed
	if root == null or not is_instance_valid(root):
		return false
	var cur = node
	for k in 64:
		if cur == null or not is_instance_valid(cur):
			return false
		if cur == root:
			return true
		cur = cur.get("supply")
	return false


## A supply's line is still physically there: hydrant/pond, a parked engine,
## or a crew that is still set up (it may itself be waiting for water).
func supply_alive(src) -> bool:  # untyped: may be a freed node
	if src == null or not is_instance_valid(src) or src.is_queued_for_deletion():
		return false
	if src is WaterPointScript:
		return true
	if src is HoseCrewScript:
		return src.is_deployed()
	return src.alive and src.path.is_empty()


## Nearest source a supply line from tile c can reach: {"src", "path"} or {}.
## path runs from c to the source tile. Sources: hydrants and ponds, a hooked-up
## engine (relay), or a tap on a charged crew's line. for_engine: an engine is
## asking, so no line taps (it relays from hydrants, ponds or other engines only).
func find_supply(c: Vector2i, requester = null, for_engine := false) -> Dictionary:
	if grid == null or not grid.in_bounds(c):
		return {}
	var goals := {}
	for wp in water_points:
		if outlets_used(wp) < wp.max_outlets():
			goals[wp.cell] = wp
	for u in units:
		if u != requester and u.kind == MobileUnitScript.Kind.ENGINE and u.wet and u.is_supply_ready() \
				and outlets_used(u) < D.OUTLETS_ENGINE and not depends_on(u, requester) and not goals.has(u.cell):
			goals[u.cell] = u
	if not for_engine:
		for t in crews:
			if t != requester and t.wet and t.is_supply_ready() and outlets_used(t) < D.OUTLETS_LINE \
					and not depends_on(t, requester):
				for hc in t.hose_path:
					if not goals.has(hc):
						goals[hc] = t
	if goals.is_empty():
		return {}
	# Along the sidewalks where the hose reaches (cars don't drive over it there), round
	# parked vehicles; else the shortest way the hose reaches.
	var path: Array[Vector2i] = []
	for ok in [hose_walkable, hose_passable]:
		path = grid.cheap_path(c, goals, ok, hose_cost)
		if path.is_empty() or path.size() - 1 > hose_reach():
			path = grid.bfs_path(c, goals, ok)
		if not path.is_empty() and path.size() - 1 <= hose_reach():
			break
	if path.is_empty() or path.size() - 1 > hose_reach():
		return {}
	var out := {"src": goals[path[path.size() - 1]], "path": path}
	if for_engine:
		# An engine that drives its line back lays it along the road: that route in
		# "drive" (for that, see drive_supply), the crew's sidewalk route in "path".
		var drive := grid.road_path(c, goals, hose_passable)
		if not drive.is_empty() and drive.size() - 1 <= hose_reach():
			out["drive"] = {"src": goals[drive[drive.size() - 1]], "path": drive}
	return out


## The supply r (from find_supply) for an engine that drives to the source and lays the
## line back itself: the road route when there is one, else the crew's route.
func drive_supply(r: Dictionary) -> Dictionary:
	return r.get("drive", r)


## Tile to couple up at for supply r (from find_supply): the source tile, or the
## tile next to it when the source is an engine (stand beside it, not under it).
func couple_tile(r: Dictionary) -> Vector2i:
	var p: Array = r.path
	if r.src is FireEngineScript and p.size() >= 2:
		return p[p.size() - 2]
	return p[p.size() - 1]


## A line laid back from beside an engine: finish it at the engine's own tile.
func close_line(hose_path: Array, src) -> void:
	if src is FireEngineScript and is_instance_valid(src) and not hose_path.is_empty() \
			and hose_path[hose_path.size() - 1] != src.cell:
		hose_path.append(src.cell)


## World points of a supply line from `start` along `path` to `src`, laid from the source end.
func hose_points(start: Vector3, path: Array, src, offset: float) -> PackedVector3Array:
	var pts := PackedVector3Array([start])
	if src != null and not is_instance_valid(src):
		return pts
	var off := Vector3(offset, 0, offset)
	for k in range(1, path.size() - 1):
		pts.append(hose_spot(path[k]) + off * 0.5)
	if src is WaterPointScript and path.size() > 0 and path[path.size() - 1] == src.cell:
		pts.append(src.hose_anchor())
	elif src != null and is_instance_valid(src) and not (src is HoseCrewScript):
		pts.append(src.position)
	elif path.size() > 0:
		pts.append(cell_to_world(path[path.size() - 1]))
	pts.reverse()
	return pts


## Recompute which lines carry water, from the sources outwards.
func update_water() -> void:
	var nodes: Array = []
	var was := {}
	for u in units:
		if u.kind == MobileUnitScript.Kind.ENGINE:
			nodes.append(u)
	nodes.append_array(crews)
	for n in nodes:
		was[n] = n.wet
		n.wet = false
	var changed := true
	var guard := 0
	while changed and guard < 64:
		changed = false
		guard += 1
		for n in nodes:
			if n.wet or not n.is_supply_ready() or not supply_alive(n.supply):
				continue
			if n.supply.wet:
				n.wet = true
				changed = true
	for n in nodes:
		if was[n] and not n.wet and n is HoseCrewScript and n.is_deployed():
			if mission_time >= float(warn_cooldown.get("dry", -100.0)):
				warn_cooldown["dry"] = mission_time + 6.0
				callout("Radio: %s lost water. Reconnecting to the nearest source." % n.display_name())


## Hose stream for a crew or engine (null in tests, where effects are off).
func make_spray_fx(owner_node: Node3D, agent: int) -> Node3D:
	if not fx_enabled:
		return null
	var fx: Node3D = SprayFxScript.new()
	owner_node.add_child(fx)
	fx.setup(agent)
	return fx




# ---------------------------------------------------------------- player actions

func toggle_fast_forward() -> void:
	if state != State.PLAYING:
		return
	fast_forward = not fast_forward
	if fast_forward:
		manual_slow = false


func crew_at(c: Vector2i) -> Node3D:
	for t in crews:
		if t.occupies(c):
			return t
	return null


func can_deploy_crew(c: Vector2i, ignore: Node3D = null) -> bool:
	if not grid.in_bounds(c) or grid.mat[grid.idx(c)] == D.Mat.BUILDING or grid.is_burning(c):
		return false
	if grid.water_at.has(c) or grid.lot_set.has(c):
		return false
	var t := crew_at(c)
	return t == null or t == ignore


## A hose crew (agent a) rides out of the station in a van to set up at tile c.
## Not a player action (crews belong to vehicles); used by the tests.
func deploy_hose_crew(c: Vector2i, a: int) -> Node3D:
	if not can_deploy_crew(c) or find_supply(c).is_empty() or station_distance(c) < 0:
		return null
	var tw := HoseCrewScript.new()
	world.add_child(tw)
	var van := make_transport()
	var bay_tile := station_bay()
	tw.riding = van
	tw.visible = false
	tw.dispatch(self, bay_tile, c, a)
	crews.append(tw)
	van.dispatch(self, bay_tile, tw, c)
	return tw


## Take a hose crew off the map (tests).
func dismiss_crew(t: Node3D) -> void:
	if selected == t:
		_set_selected(null)
	crews.erase(t)
	t.queue_free()


# ---------------------------------------------------------------- fire station bays

## Number of bays standing (built), from the saved station.
func bays_built() -> int:
	return station_vehicles.size()


## Bay k is under construction (mid-mission).
func bay_building(k: int) -> bool:
	return station != null and station.is_building(k)


func bay_build_left(k: int) -> float:
	return float(station.bays[k].build_left) if station != null and k < station.bays.size() else 0.0


## Cost of the next bay, or -1 when the station is complete (or a bay is already going up).
func next_bay_cost() -> int:
	var k := bays_built()
	if k >= mini(D.MAX_BAYS, _bay_slots()) or (in_mission() and bay_building(k)) or bay_lock(k) > 0:
		return -1
	return int(D.BAY_COSTS[k])


## Stars the big bar needs before bay k (0-based) can be built; 0 = open.
func bay_lock(k: int) -> int:
	if not D.BAY_MARKS.has(k) or career.has_mark(D.BAY_MARKS[k]):
		return 0
	return int(D.bar_mark(D.BAY_MARKS[k]).stars)


## Stars the big bar needs before district id can be played; 0 = open. A town is picked
## on New game (a new career), so it opens for every slot once any slot's bar passed its
## mark (or a slot from before stars already played it).
func district_lock(id: String) -> int:
	if not D.DISTRICT_MARKS.has(id) or career.has_mark(D.DISTRICT_MARKS[id]):
		return 0
	var mid: String = D.DISTRICT_MARKS[id]
	var need := int(D.bar_mark(mid).stars)
	for k in range(1, saves.SLOTS + 1):
		if k == saves.active or not saves.slot_used(k):
			continue
		var shifts := int(saves.get_slot_value(k, "meta", "shifts", 0))
		var lt := int(saves.get_slot_value(k, "career", "lifetime", -1))
		if lt < 0:  # from before stars: it keeps the town it plays
			if str(saves.get_slot_value(k, "settings", "district", "elm")) == id or shifts >= need:
				return 0
		elif lt >= need or mid in Array(saves.get_slot_value(k, "career", "kept", [])):
			return 0
	return need


func _bay_slots() -> int:
	return grid.station_bays.size() if grid else D.MAX_BAYS


## Build the next bay. Between missions it stands at once; during a mission it goes
## up over D.BAY_BUILD_TIME (empty until a vehicle is bought for it).
func build_bay() -> bool:
	var cost := next_bay_cost()
	if cost < 0:
		return false
	if _cash() < cost:
		callout("Not enough money for a new bay ($%s)." % D.num(cost))
		return false
	_spend(cost)
	var k := bays_built()
	if in_mission() and station:
		station.start_construction(k)
		callout("Construction of bay %d started: ready in %ds." % [k + 1, int(D.BAY_BUILD_TIME)])
	else:
		station_vehicles.append("")
		save_station()
	return true


## A bay finished building during the mission.
func _on_bay_built(k: int) -> void:
	while station_vehicles.size() <= k:
		station_vehicles.append("")
	refresh_fire_cap()
	callout("Bay %d is ready. Buy a vehicle for it." % (k + 1))


## Buy vehicle `kind` ("engine" or "carrier") for empty bay k. During a mission it is
## delivered straight into the bay.
func buy_vehicle(k: int, kind: String) -> bool:
	if k < 0 or k >= bays_built() or station_vehicles[k] != "" or not D.VEHICLE_INFO.has(kind):
		return false
	var cost := int(D.VEHICLE_INFO[kind].cost)
	if _cash() < cost:
		callout("Not enough money for a %s ($%s)." % [D.VEHICLE_INFO[kind].name, D.num(cost)])
		return false
	_spend(cost)
	station_vehicles[k] = kind
	if in_mission():
		spawn_vehicle(kind, k)
		callout("New %s delivered to bay %d." % [D.VEHICLE_INFO[kind].name, k + 1])
	else:
		save_station()
	return true


## Sell the vehicle in bay k (between missions only) for part of its price.
func sell_vehicle(k: int) -> bool:
	if in_mission() or k < 0 or k >= bays_built() or station_vehicles[k] == "":
		return false
	bank += int(int(D.VEHICLE_INFO[station_vehicles[k]].cost) * D.VEHICLE_RESALE)
	station_vehicles[k] = ""
	save_station()
	return true


## Money to spend: the mission's purse while playing, else the bank.
func _cash() -> int:
	return int(money) if in_mission() else bank


func _spend(cost: int) -> void:
	if in_mission():
		money -= cost
	else:
		bank -= cost


func load_station() -> void:
	bank = int(saves.get_value("station", "bank", D.START_BANK))
	var v: Array = saves.get_value("station", "bays", D.START_VEHICLES)
	station_vehicles.clear()
	for x in v:
		station_vehicles.append(str(x))
	while station_vehicles.size() < D.STATION_START_BAYS:
		station_vehicles.append("")


func save_station() -> void:
	if practice:
		return
	saves.set_values({"station/bank": bank, "station/bays": station_vehicles})  # never from a test run


## A brand-new station: two bays (an engine and a troop carrier) and the starting bank.
func reset_station() -> void:
	bank = D.START_BANK
	station_vehicles.assign(D.START_VEHICLES)
	save_station()


## What stands in each bay this run: the player's station; the menu city shows at
## least two engines and a carrier (extra bays only on the map, never saved).
func fleet() -> Array[String]:
	var f: Array[String] = station_vehicles.duplicate()
	if not demo:
		return f
	for want in ["engine", "engine", "carrier"]:
		var have := f.count(want)
		var need := (2 if want == "engine" else 1) - have
		if need <= 0:
			continue
		var k := f.find("")
		if k >= 0:
			f[k] = want
		elif f.size() < D.MAX_BAYS:
			f.append(want)
	return f


## Mission start: every vehicle stands in its bay.
func _roll_in_vehicles() -> void:
	var f := fleet()
	for k in f.size():
		if f[k] != "":
			spawn_vehicle(f[k], k)


## A vehicle of `kind` parked in bay k (-1: no bay of its own; it stands in the first
## bay and leaves the map when it gets back). Carriers come with their crew aboard.
func spawn_vehicle(kind: String, k := -1) -> Node3D:
	var tile: Vector2i = grid.station_bays[maxi(k, 0)]
	if kind == "engine":
		var e: Node3D = FireEngineScript.new()
		e.bay = k
		world.add_child(e)
		e.setup(self, tile)
		e.at_home = true
		e.light_bar.active = false
		e._update_label()
		units.append(e)
		var a: Node3D = AttackCrewScript.new()
		a.bay = k
		world.add_child(a)
		a.ride_with(self, e)
		e.attack = a
		units.append(a)
		return e
	var crew: Node3D = RescueCrewScript.new()
	crew.bay = k
	world.add_child(crew)
	var van: Node3D = make_transport()
	crew.riding = van
	crew.visible = false
	crew.setup(self, tile)
	units.append(crew)
	van.park_home(self, k, crew)
	if k < 0:
		van.bay = -1  # leaves the map when it gets back, like a van without a bay
	return van


## The vehicle standing in (or belonging to) bay k, or null.
func bay_vehicle(k: int) -> Node3D:
	for n in units + transports:
		if is_instance_valid(n) and n.bay == k and n.drives():
			return n
	return null


## What bay k's vehicle is set to: the engine's agent, the carrier crew's job.
func bay_setting(k: int) -> String:
	var v := bay_vehicle(k)
	if v == null:
		return ""
	if v.kind == MobileUnitScript.Kind.ENGINE:
		return D.AGENT_NAMES[v.agent]
	if carrier_role(v) == "attack":
		return "Attack, " + D.AGENT_NAMES[v.dropped.agent]
	return "Rescue"


## Short status of bay k for the HUD.
func bay_status(k: int) -> String:
	if bay_building(k):
		return "building %ds" % ceili(bay_build_left(k))
	if k >= bays_built():
		return "not built"
	var v := bay_vehicle(k)
	if v == null:
		return "empty" if station_vehicles[k] == "" else "lost"
	if v.at_home:
		if v.kind == MobileUnitScript.Kind.TRANSPORT and not v.loaded:
			return "in bay, no crew"
		return "in bay"
	if v.returning or v.backing > 0:
		return "returning"
	return "out"


## Keys 1-5 / bay cards: select the vehicle of bay k (and look at it).
## Bottom-bar card (or number key) for bay k: select its vehicle; a second press
## within D.DOUBLE_TAP_TIME moves the camera to it.
func select_bay(k: int) -> void:
	var v := bay_vehicle(k)
	if v == null:
		return
	var now := Time.get_ticks_msec()
	if k == _last_bay_tap and v == selected and now - _last_bay_tap_ms <= int(D.DOUBLE_TAP_TIME * 1000.0):
		focus_camera(v.position)
		_last_bay_tap = -1
		return
	_last_bay_tap = k
	_last_bay_tap_ms = now
	_set_selected(v)


## C: next agent for the selected engine (or its attack crew), or the selected carrier's
## crew when it is on attack.
func cycle_agent() -> void:
	var s := selected
	if s == null or not is_instance_valid(s):
		return
	if s.kind == MobileUnitScript.Kind.ATTACK and s._engine_ok():
		s = s.engine
	if s.kind == MobileUnitScript.Kind.ENGINE:
		s.cycle_agent()
		return
	var crew := _carrier_crew(s)
	if crew is HoseCrewScript:
		crew.set_agent(next_agent(crew.agent))
		callout("Carrier crew switched to %s." % D.AGENT_NAMES[crew.agent])


## What the action bar offers for the selection: {kind: "engine" | "carrier" | "crew" | "",
## agent: current agent (-1 none), role: "rescue" / "attack" (carriers)}.
func selection_actions() -> Dictionary:
	var out := {"kind": "", "agent": -1, "role": ""}
	var s := selected
	if s == null or not is_instance_valid(s):
		return out
	if s.kind == MobileUnitScript.Kind.ATTACK and s._engine_ok():
		s = s.engine
	if s.kind == MobileUnitScript.Kind.ENGINE:
		out.kind = "engine"
		out.agent = s.agent
		return out
	var crew := _carrier_crew(s)
	if crew != null:
		out.kind = "carrier"
		out.role = carrier_role(crew.van)
		out.agent = crew.agent if crew is HoseCrewScript else -1
		return out
	out.kind = "crew"
	return out


## Action bar: pick agent a for the selected engine (or the carrier crew's hand line;
## a carrier on rescue switches to attack with that agent).
func set_selected_agent(a: int) -> void:
	if a == D.Agent.CO2 and not incident_on("electric"):
		return
	var s := selected
	if s == null or not is_instance_valid(s):
		return
	if s.kind == MobileUnitScript.Kind.ATTACK and s._engine_ok():
		s = s.engine
	if s.kind == MobileUnitScript.Kind.ENGINE:
		if s.agent != a:
			s.set_agent(a)
			callout("Engine switched to %s." % D.AGENT_NAMES[a])
		return
	var crew := _carrier_crew(s)
	if crew == null:
		return
	if crew is HoseCrewScript:
		if crew.agent != a:
			crew.set_agent(a)
			callout("Carrier crew switched to %s." % D.AGENT_NAMES[a])
	else:
		set_carrier_role(crew.van, "attack", a)


## Action bar: "rescue" or "attack" for the selected carrier's crew.
func set_selected_role(role: String) -> void:
	if selected == null or not is_instance_valid(selected):
		return
	var crew := _carrier_crew(selected)
	if crew != null:
		set_carrier_role(crew.van, role)


## The crew of a troop carrier, from the carrier or the crew itself (null otherwise).
func _carrier_crew(s: Node3D) -> Node3D:
	if s.kind == MobileUnitScript.Kind.TRANSPORT:
		var c = s.dropped
		return c if c != null and is_instance_valid(c) and c.alive else null
	if (s.kind == MobileUnitScript.Kind.CREW or s is HoseCrewScript) and s.van != null and is_instance_valid(s.van):
		return s
	return null


## T: the selected carrier's crew switches between rescue and attack (hand line).
func toggle_role() -> void:
	if selected == null or not is_instance_valid(selected):
		return
	var crew := _carrier_crew(selected)
	if crew == null:
		return
	set_carrier_role(crew.van, "rescue" if crew is HoseCrewScript else "attack")


## "rescue" or "attack" for a carrier's crew.
func carrier_role(van: Node3D) -> String:
	var c = van.dropped
	if c != null and is_instance_valid(c) and c is HoseCrewScript:
		return "attack"
	return "rescue"


## Switch carrier `van`'s crew to `role` ("rescue" or "attack" with agent a). They change
## kit on board, in the bay, or where they stand (not while carrying a victim).
func set_carrier_role(van: Node3D, role: String, a := D.Agent.WATER) -> bool:
	var old: Node3D = van.dropped
	if old == null or not is_instance_valid(old) or not old.alive or carrier_role(van) == role:
		return false
	if old.get("carrying") != null:
		callout("Carrier crew: get the victim out first.")
		return false
	if old.boarding != null or (old.riding == null and not old.path.is_empty()):
		callout("Carrier crew: wait until they stand still.")
		return false
	var aboard: bool = old.riding == van
	var home_wait: bool = old.at_home
	var c: Vector2i = old.cell
	var n: Node3D
	if role == "attack":
		n = HoseCrewScript.new()
		n.bay = old.bay
		n.van = van
		if aboard or home_wait:
			n.riding = van
			n.visible = false
		world.add_child(n)
		n.dispatch(self, c, Vector2i(-1, -1) if (aboard or home_wait) else c, a)
		crews.append(n)
	else:
		n = RescueCrewScript.new()
		n.bay = old.bay
		n.van = van
		if aboard or home_wait:
			n.riding = van
			n.visible = false
		world.add_child(n)
		n.setup(self, c)
		units.append(n)
	n.position = old.position
	if van.crew == old:
		van.crew = n
	van.dropped = n
	if home_wait and not van.at_home:
		n.riding = null
		n.at_home = true
	units.erase(old)
	crews.erase(old)
	if selected == old:
		_set_selected(n)
	old.alive = false
	old.queue_free()
	callout("Carrier crew: %s." % ("on the hand line with %s" % D.AGENT_NAMES[a] if role == "attack" else "on rescue"))
	return true


## Tick construction and doors.
func _tick_station(dt: float) -> void:
	if station == null:
		return
	for k in station.advance(dt):
		_on_bay_built(k)
	if practice_yard:
		practice_yard.advance(dt)


## Crew walking speed (tiles/s), with training.
func walk_speed() -> float:
	return D.CREW_WALK_SPEED * career.mult("walk")


## Seconds to charge a freshly laid line (practice drills and Quick hook-up).
func charge_time() -> float:
	return D.HOSE_CHARGE_TIME / hose_speed_mult() / career.mult("hookup")


## Longest supply line in tiles (Longer hose).
func hose_reach() -> int:
	return D.HOSE_REACH + career.extra_hose()


## A time shortened by a training stat (Faster turnout: train_time(D.DOOR_TIME, "turnout")).
func train_time(t: float, stat: String) -> float:
	return t / career.mult(stat)


## Hose laying / charging speed factor: crews drilled on the practice yard are quicker.
func hose_speed_mult() -> float:
	return practice_yard.hose_speed_mult() if practice_yard else 1.0


func _set_selected(u: Node3D) -> void:
	if selected and is_instance_valid(selected):
		selected.set_selected(false)
	selected = u
	if u:
		u.set_selected(true)


## Parked or driving crew van at world point p (not one heading home).
func van_near(p: Vector3) -> Node3D:
	var best: Node3D = null
	var best_d := TILE * 0.8
	for v in transports:
		if not is_instance_valid(v) or v.st == CrewTransportScript.St.RETURNING:
			continue
		var d := Vector2(v.position.x - p.x, v.position.z - p.z).length()
		if d < best_d:
			best_d = d
			best = v
	return best


## A unit sent back with R reached the station. A vehicle backed into its bay parks
## there, ready to roll out again (a carrier's crew stays aboard); a carrier's crew who
## walked home gets back in. Anything without a bay leaves the map.
func on_unit_returned(u: Node3D) -> void:
	if not is_instance_valid(u) or u.is_queued_for_deletion():
		return
	if u.bay >= 0 and u.drives():
		u.at_home = true
		u.returning = false
		u.backing = 0
		u.path.clear()
		u.position = cell_to_world(u.cell)
		if u.get("light_bar"):
			u.light_bar.active = false
		if u.kind == MobileUnitScript.Kind.TRANSPORT:
			u.st = CrewTransportScript.St.HOME
			var c = u.dropped
			if not u.loaded and c != null and is_instance_valid(c) and c.alive and c.at_home:
				_board_at_home(c, u)
		else:
			u._update_label()
		callout("%s back in bay %d." % [D.VEHICLE_INFO["engine" if u.kind == MobileUnitScript.Kind.ENGINE else "carrier"].name, u.bay + 1])
		return
	if u.bay >= 0:
		# A carrier's crew on foot: wait in the station for their carrier (or get straight in).
		u.at_home = true
		u.returning = false
		u.path.clear()
		u.visible = false
		var van: Node3D = u.van
		if van != null and is_instance_valid(van) and van.at_home:
			_board_at_home(u, van)
		return
	crews.erase(u)
	units.erase(u)
	if selected == u:
		_set_selected(null)
	u.alive = false
	u.queue_free()
	callout("%s back at the station." % u.display_name())


func _board_at_home(c: Node3D, van: Node3D) -> void:
	c.board(van)
	c.at_home = false
	c.position = van.position
	c.cell = van.cell
	van.crew = c
	van.loaded = true


func unit_near(p: Vector3) -> Node3D:
	var best: Node3D = null
	var best_d := TILE * 0.8
	for u in units:
		if not u.visible:
			continue  # riding in a van
		var d := Vector2(u.position.x - p.x, u.position.z - p.z).length()
		if d < best_d:
			best_d = d
			best = u
	return best


func crew_near(p: Vector3) -> Node3D:
	var best: Node3D = null
	var best_d := TILE * 0.8
	for t in crews:
		if not t.visible:
			continue  # riding in a van
		var d := Vector2(t.position.x - p.x, t.position.z - p.z).length()
		if d < best_d:
			best_d = d
			best = t
	return best


## Victim for a rescue click on tile c: on that tile, else anywhere in the same
## building (closest to the click), else on a neighbouring tile.
## Fire vehicles keep a bit away from people and wrecks (D.PARK_CLEARANCE tiles), so a
## victim is never hidden under one (and stays easy to right-click), and off supply lines.
func park_clear(c: Vector2i, who: Node = null) -> bool:
	if grid.blocked_set.has(c) or grid.spill_set.has(c):
		return false
	if who != null and vehicle_claims(c, who):
		return false  # another vehicle stands there or is on its way to park there
	if fire_close(c):
		return false
	var r: int = D.PARK_CLEARANCE
	for v in victims:
		if (v.is_active() or v.st == VictimScript.St.WAITING) and maxi(absi(v.cell.x - c.x), absi(v.cell.y - c.y)) < r:
			return false
	for w in accidents:
		for t in w.tiles:
			if maxi(absi(t.x - c.x), absi(t.y - c.y)) < r:
				return false
	# Not on another engine's supply line: its crew walks that line out and back.
	for u in units:
		if is_instance_valid(u) and u.kind == MobileUnitScript.Kind.ENGINE and u.supply != null \
				and u.cell != c and u.hose_path.has(c):
			return false
	return true


## Fire burns on tile c or closer to it than D.FIRE_KEEP_OFF tiles (also diagonally):
## no vehicle parks and no hose or attack crew sets up there.
func fire_close(c: Vector2i) -> bool:
	var r: int = D.FIRE_KEEP_OFF - 1
	for y in range(maxi(c.y - r, 0), mini(c.y + r + 1, grid.h)):
		for x in range(maxi(c.x - r, 0), mini(c.x + r + 1, grid.w)):
			if grid.intensity[y * grid.w + x] > 0.0:
				return true
	return false


## The nearest tile to c (within a few tiles) that `ok` accepts and that is far enough
## from the fire; c itself if it already is; (-1, -1) if there is none.
func safe_spot(c: Vector2i, ok: Callable) -> Vector2i:
	if ok.call(c) and not fire_close(c):
		return c
	var seen := {c: true}
	var q: Array[Vector2i] = [c]
	var head := 0
	while head < q.size():
		var cur := q[head]
		head += 1
		for d in FireGrid.DIRS:
			var n: Vector2i = cur + d
			if seen.has(n) or not grid.in_bounds(n) or maxi(absi(n.x - c.x), absi(n.y - c.y)) > 4:
				continue
			seen[n] = true
			if ok.call(n) and not fire_close(n):
				return n
			q.append(n)
	return Vector2i(-1, -1)


## Another engine, crew van or ambulance than `who` stands still on tile c, or is on
## its way to park there (the end of its route, an engine's parking spot, a van's
## drop-off tile). Two vehicles never park on the same tile.
func vehicle_claims(c: Vector2i, who: Node) -> bool:
	for n in units + ambulances + transports:
		if n == who or not is_instance_valid(n) or n.is_queued_for_deletion() or not n.alive or not n.drives():
			continue
		if grid.lot_set.has(n.cell) and n.path.is_empty():
			continue  # in its bay or a lot: off the street
		if n.path.is_empty() and n.cell == c:
			return true
		if not n.path.is_empty() and n.path.back() == c:
			return true
		if n.get("returning") != true and n.get("at_home") != true and n.get("park") == c:
			return true
		if n.get("drop") == c and n.get("st") == 0:  # crew van on its way to drop off (St.TO_DROP)
			return true
	return false


## Where a vehicle told to park at c actually parks: c if it is clear, else the
## nearest clear tile `ok` accepts (within a few tiles), else c. With `who`, tiles other
## vehicles stand on or are heading for don't count as clear.
func park_spot(c: Vector2i, ok: Callable, who: Node = null) -> Vector2i:
	if park_clear(c, who):
		return c
	var seen := {c: true}
	var q: Array[Vector2i] = [c]
	var head := 0
	while head < q.size():
		var cur := q[head]
		head += 1
		for d in FireGrid.DIRS:
			var n: Vector2i = cur + d
			if seen.has(n) or not grid.in_bounds(n) or maxi(absi(n.x - c.x), absi(n.y - c.y)) > 4:
				continue
			seen[n] = true
			if not ok.call(n):
				continue
			if park_clear(n, who):
				return n
			q.append(n)
	return c


func victim_near(c: Vector2i) -> Node3D:
	var v := victim_at(c)
	if v or not grid.in_bounds(c):
		return v
	var b := grid.bld[grid.idx(c)]
	var best: Node3D = null
	var best_d := 1.5
	if b >= 0:
		best_d = 999.0
	for cand in victims:
		if not cand.is_active():
			continue
		var same: bool = b >= 0 and grid.bld[grid.idx(cand.cell)] == b
		var d := Vector2(cand.cell - c).length()
		if (same or b < 0) and d <= best_d:
			best_d = d
			best = cand
	return best


func victim_at(c: Vector2i) -> Node3D:
	for v in victims:
		if v.is_active() and v.cell == c:
			return v
	return null


# ---------------------------------------------------------------- input

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("debug") and debug_available():
		hud.toggle_debug()
		return
	if hud.debug_open():  # the debug modal takes every key while it is open
		if event.is_action_pressed("cancel"):
			hud.toggle_debug()
		return
	if event.is_action_pressed("help"):
		hud.toggle_help()
	if state != State.PLAYING or demo:
		cam_orbiting = false
		touches.clear()
		return
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		_touch_input(event)
		return
	if event is InputEventMagnifyGesture:  # trackpad / touch pinch
		_zoom_by((event as InputEventMagnifyGesture).factor)
		return
	if event is InputEventPanGesture:
		pan_screen((event as InputEventPanGesture).delta * 8.0)
		return
	if event is InputEventMouse and event.device == InputEvent.DEVICE_ID_EMULATION:
		return  # a mouse event made from a touch: the touch itself was handled
	# Hold the middle mouse button and drag sideways to turn around the view centre.
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_MIDDLE:
		cam_orbiting = event.pressed
		return
	if event is InputEventMouseMotion and cam_orbiting:
		camera.rotation.y = wrapf(camera.rotation.y - (event as InputEventMouseMotion).relative.x * CAM_TURN_SPEED, -PI, PI)
		_update_camera()
		return
	if event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				_zoom(-CAM_ZOOM_STEP)
			MOUSE_BUTTON_WHEEL_DOWN:
				_zoom(CAM_ZOOM_STEP)
			MOUSE_BUTTON_LEFT:
				tap(mb.position)  # same as a tap: select, or order the selected unit
			MOUSE_BUTTON_RIGHT:
				_right_click(mb.position)
		return
	for k in D.MAX_BAYS:
		if event.is_action_pressed("bay_%d" % (k + 1)):
			select_bay(k)
	if event.is_action_pressed("log"):
		hud.toggle_log()
	if event.is_action_pressed("mute"):
		toggle_mute()
	if event.is_action_pressed("info"):
		hud.toggle_info()
	if event.is_action_pressed("fast_forward"):
		toggle_fast_forward()
	elif event.is_action_pressed("slowmo"):
		toggle_slowmo()
	elif event.is_action_pressed("pause"):
		toggle_pause()
	elif event.is_action_pressed("cancel"):
		_set_selected(null)
	elif event.is_action_pressed("agent"):
		cycle_agent()
	elif event.is_action_pressed("role"):
		toggle_role()
	elif event.is_action_pressed("return_unit"):
		return_selected()
	elif event.is_action_pressed("zoom_in"):
		_zoom(-CAM_ZOOM_STEP)
	elif event.is_action_pressed("zoom_out"):
		_zoom(CAM_ZOOM_STEP)


func _left_click(screen: Vector2) -> void:
	var pick := _unit_under(screen)
	if pick == null:
		pick = _bay_vehicle_under(screen)  # click a bay: its vehicle
	_set_selected(pick)


## A vehicle or crew of ours at screen point (null if none).
func _unit_under(screen: Vector2) -> Node3D:
	var c := pick_cell(screen)
	var gp := _ground_point(screen)
	var pick := unit_near(gp)
	if pick == null:
		pick = crew_near(gp)
	if pick == null:
		pick = crew_at(c)
	if pick == null:
		pick = van_near(gp)
	return pick


## The vehicle of the station bay at screen point (null if none).
func _bay_vehicle_under(screen: Vector2) -> Node3D:
	var c := pick_cell(screen)
	if station and grid.in_bounds(c) and grid.station_set.has(c):
		var k: int = station.bay_at(c)
		if k >= 0:
			return bay_vehicle(k)
	return null


## Touch: one tap does what a left- or right-click does. Nothing selected: select what
## is under the finger. Something selected: tapping another unit selects it (a crew
## tapping a parked van gets in), tapping the selected unit again deselects it, and
## tapping anything else (a tile, a victim, a fire, the station) gives the order a
## right-click would give.
func tap(screen: Vector2) -> void:
	if grid == null:
		return
	hover = pick_cell(screen)  # no hover on touch: the tapped tile fills the info panel
	var sel := selected if selected != null and is_instance_valid(selected) else null
	if _send_to_wreck(sel, screen):
		return
	var pick := _unit_under(screen)
	if sel == null:
		_set_selected(pick if pick != null else _bay_vehicle_under(screen))
		return
	if pick == sel:
		_set_selected(null)
		return
	if pick != null:
		var crew_on_foot: bool = sel is HoseCrewScript or sel.kind == MobileUnitScript.Kind.CREW
		if crew_on_foot and pick.kind == MobileUnitScript.Kind.TRANSPORT and pick.st == CrewTransportScript.St.PARKED:
			_right_click(screen)  # get in
		else:
			_set_selected(pick)
		return
	_right_click(screen)


## Fingers on the map: one finger taps (on release, if it did not move) or drags the
## view; two fingers pinch to zoom, twist to turn and move together to pan.
func _touch_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed:
			touches[t.index] = t.position
			if touches.size() == 1:
				_touch_start = t.position
				_touch_dragged = false
			else:
				_touch_dragged = true  # a second finger: no tap from this gesture
		else:
			var was_single := touches.size() == 1
			touches.erase(t.index)
			if was_single and not _touch_dragged:
				tap(t.position)
		return
	var d := event as InputEventScreenDrag
	if not touches.has(d.index):
		touches[d.index] = d.position
	if touches.size() >= 2:
		var keys := touches.keys()
		var other: Vector2 = touches[keys[0] if keys[0] != d.index else keys[1]]
		var before: Vector2 = touches[d.index]
		var d0 := before.distance_to(other)
		var d1 := d.position.distance_to(other)
		if d0 > 1.0 and d1 > 1.0:
			_zoom_by(d1 / d0)
			# Twist: the view turns with the fingers.
			var da := wrapf((d.position - other).angle() - (before - other).angle(), -PI, PI)
			if absf(da) > 0.0005:
				turn_camera(da / CAM_TURN_STEP)
		pan_screen((d.position - before) * 0.5)  # the midpoint moves half as far
	else:
		if not _touch_dragged and d.position.distance_to(_touch_start) > TOUCH_DRAG_PX:
			_touch_dragged = true
		if _touch_dragged:
			pan_screen(d.relative)
	touches[d.index] = d.position


## Drag the map by `delta` screen pixels (the ground under the finger follows it).
func pan_screen(delta: Vector2) -> void:
	var mid := get_viewport().get_visible_rect().size * 0.5
	var a := _ground_point(mid)
	var b := _ground_point(mid + delta)
	if a.x < -900.0 or b.x < -900.0:
		return
	cam_target -= Vector3(b.x - a.x, 0.0, b.z - a.z)
	_clamp_camera()
	_update_camera()


## Pinch: factor > 1 spreads the fingers (zoom in).
func _zoom_by(factor: float) -> void:
	if factor <= 0.0:
		return
	cam_zoom = clampf(cam_zoom / factor, CAM_ZOOM_MIN, CAM_ZOOM_MAX)
	_apply_zoom()


## Turn the view around its centre (rotate buttons; middle mouse on PC).
func turn_camera(steps: float) -> void:
	camera.rotation.y = wrapf(camera.rotation.y + steps * CAM_TURN_STEP, -PI, PI)
	_update_camera()


func zoom_step(dir: int) -> void:
	_zoom(CAM_ZOOM_STEP * dir)


func toggle_mute() -> void:
	audio.toggle_mute()


func toggle_pause() -> void:
	paused = not paused


func toggle_slowmo() -> void:
	manual_slow = not manual_slow
	if manual_slow:
		fast_forward = false


func return_selected() -> void:
	if selected and is_instance_valid(selected):
		selected.order_return()


func deselect() -> void:
	_set_selected(null)


func _right_click(screen: Vector2) -> void:
	if selected == null or not is_instance_valid(selected):
		return
	if _send_to_wreck(selected, screen):
		return
	var c := pick_cell(screen)
	if not grid.in_bounds(c):
		return
	# A rescue crew right-clicking a victim's own tile always goes for the victim,
	# even with a van next to them.
	if selected.kind == MobileUnitScript.Kind.CREW and victim_at(c) != null:
		if selected.order_rescue(victim_at(c)):
			callout("Crew moving to rescue the victim.")
		return
	# A crew moved onto a parked van gets in.
	if selected is HoseCrewScript or selected.kind == MobileUnitScript.Kind.CREW:
		var v := van_near(_ground_point(screen))
		if v == null:
			for t in transports:
				if t.cell == c:
					v = t
		if v and v.st == CrewTransportScript.St.PARKED:
			if selected.order_board(v):
				callout("%s walking over to get in the van." % selected.display_name())
			else:
				callout("That van can't take them now (someone is on board or getting in).")
			return
	if grid.hospital_set.has(c):
		callout("The hospital lot is for ambulances only.")
		return
	if selected is HoseCrewScript:
		if selected.order_move(c):
			callout("%s crew relocating." % D.AGENT_NAMES[selected.agent])
		return
	if selected.kind == MobileUnitScript.Kind.TRANSPORT:
		var tv := victim_near(c)
		if tv and _van_rescue_crew(selected) != null:
			# Out at the kerb, they go straight for the victim (a crew out on foot gets back in first).
			if selected.order_move(tv.cell, tv):
				callout("Troop carrier taking its crew to the victim.")
			return
		selected.order_move(c)
		return
	var v := victim_near(c) if selected.kind == MobileUnitScript.Kind.CREW else null
	if v:
		if selected.order_rescue(v):
			callout("Crew moving to rescue the victim.")
	else:
		selected.order_move(c)


## A rescue crew (or a carrier bringing one) and a tap on a crashed car with someone
## still trapped: go for them. Checked before anything else, as the car stands up off
## the road (a tap on it can land a tile off) and other crews often stand next to it.
func _send_to_wreck(sel: Node3D, screen: Vector2) -> bool:
	if sel == null:
		return false
	var crew_sel: bool = sel.kind == MobileUnitScript.Kind.CREW
	var van_sel: bool = sel.kind == MobileUnitScript.Kind.TRANSPORT and _van_rescue_crew(sel) != null
	if not crew_sel and not van_sel:
		return false
	var w := wreck_under(screen)
	if w == null:
		return false
	# The trapped person nearest to whoever goes.
	var v: Node3D = null
	var best := INF
	for cand in w.victims:
		if is_instance_valid(cand) and cand.is_active():
			var d := Vector2(cand.cell - sel.cell).length()
			if d < best:
				best = d
				v = cand
	if v == null:
		return false
	if crew_sel:
		if sel.order_rescue(v):
			callout("Crew moving to the crash to free the people trapped.")
		return true
	if sel.order_move(v.cell, v):
		callout("Troop carrier taking its crew to the crash.")
	return true


## Transport van's rescue crew: on board, or out on foot (a carrier's own crew), else null.
func _van_rescue_crew(van: Node3D) -> Node3D:
	var c = van.crew if van.loaded else van.dropped
	if c != null and is_instance_valid(c) and c.alive and c.kind == MobileUnitScript.Kind.CREW:
		return c
	return null


## The crash with someone still trapped under screen point `screen`, or null. Each wreck
## tile counts at the road and at the car's height, about a tile across on screen.
func wreck_under(screen: Vector2) -> Node3D:
	var best: Node3D = null
	var best_d := INF
	var side := camera.global_transform.basis.x
	for w in accidents:
		if not is_instance_valid(w) or w.trapped_left() == 0:
			continue
		for t in w.tiles:
			for h in [0.0, 0.6]:
				var p: Vector3 = cell_to_world(t) + Vector3(0, h, 0)
				if camera.is_position_behind(p):
					continue
				var sp := camera.unproject_position(p)
				var r := (camera.unproject_position(p + side * TILE * 0.75) - sp).length()
				var d := sp.distance_to(screen)
				if d < r and d < best_d:
					best_d = d
					best = w
	return best


func _ground_point(screen: Vector2) -> Vector3:
	var o := camera.project_ray_origin(screen)
	var n := camera.project_ray_normal(screen)
	var hit = Plane(Vector3.UP, 0.0).intersects_ray(o, n)
	return hit if hit != null else Vector3(-999, 0, -999)


## Picks the tile under the mouse, checking building roofs before the ground.
func pick_cell(screen: Vector2) -> Vector2i:
	if grid == null:
		return Vector2i(-1, -1)
	var o := camera.project_ray_origin(screen)
	var n := camera.project_ray_normal(screen)
	for hgt in pick_heights:
		var hit = Plane(Vector3.UP, hgt).intersects_ray(o, n)
		if hit == null:
			continue
		var c := world_to_cell(hit)
		if grid.in_bounds(c):
			var i := grid.idx(c)
			if grid.bld[i] >= 0 and absf(_tile_top(i) - hgt) < 0.01:
				return c
	return world_to_cell(_ground_point(screen))


# ---------------------------------------------------------------- frame

## Advance the whole simulation by dt without rendering (test runner).
func step(dt: float) -> void:
	if state != State.PLAYING:
		return
	_tick_mission(dt)
	_tick_station(dt)
	for n in crews + units + victims + ambulances + transports:
		if is_instance_valid(n) and not n.is_queued_for_deletion():
			n.advance(dt)
	if pedestrians:
		pedestrians.advance(dt)
	if traffic:
		traffic.advance(dt)
	if traffic_lights:
		traffic_lights.advance(dt)
	audio.update(dt)


func _process(delta: float) -> void:
	if manual_step:
		return
	var now := Time.get_ticks_msec()
	var real_dt := minf((now - _last_real_ms) / 1000.0, 0.1)
	_last_real_ms = now
	if demo:
		_demo_tick(real_dt)
	else:
		_update_camera_input(real_dt)
	var slow := manual_slow
	if state != State.PLAYING:
		Engine.time_scale = 1.0
	else:
		var scale := SLOW_SCALE if slow else (FAST_SCALE if fast_forward else 1.0)
		Engine.time_scale = 0.0 if paused else scale * speed_mult
	if state == State.PLAYING:
		_tick_mission(delta)
		_tick_station(delta)
	_update_hover()
	_flicker_sparks()
	audio.update(delta)
	if fire_sound and grid:
		fire_sound.set_level(_fire_loudness() if state == State.PLAYING else 0.0)
	if visuals_dirty and grid:
		_refresh_tiles()
		visuals_dirty = false
	hud.refresh()


func _tick_mission(delta: float) -> void:
	_practice_tick(delta)
	mission_time += delta
	_tick_helicopter(delta)
	_tick_power(delta)
	daylight.update(light_time())
	money += D.MONEY_TRICKLE * delta
	if endless and not demo and not practice:
		var got := career.endless_tick(mission_time, victims_lost, buildings_lost)
		if not got.is_empty():
			hud.star_toast(int(got[0]), bool(got[1]))
	_run_schedule()
	sim_accum += delta
	while sim_accum >= SIM_TICK:
		sim_accum -= SIM_TICK
		var r := grid.tick()
		for b in r.destroyed:
			buildings_lost += 1
			callout("Radio: Building %s has collapsed!" % grid.building_names[b])
		for v in victims.duplicate():
			if is_instance_valid(v):
				v.on_sim_tick()
		_update_power()
		if pedestrians:
			pedestrians.on_sim_tick()
		if traffic:
			traffic.on_sim_tick()
		for w in accidents.duplicate():
			w.on_sim_tick(SIM_TICK)
		for f in car_fires.duplicate():
			f.on_sim_tick(SIM_TICK)
		for u in units.duplicate():
			if is_instance_valid(u):
				u.on_sim_tick()
		for a in ambulances.duplicate() + transports.duplicate():
			if is_instance_valid(a):
				a.on_sim_tick()
		for t in crews.duplicate():
			t.on_sim_tick()
			if t.is_stationary() and grid.heat(t.cell) > D.CREW_DEATH_HEAT:
				if selected == t:
					_set_selected(null)
				crews.erase(t)
				t.queue_free()
				callout("Radio: A hose crew was overrun by fire!")
		update_water()
		visuals_dirty = true
	_check_end()


func _check_end() -> void:
	if demo:
		return
	var cfg: Dictionary = D.DIFFICULTY[difficulty]
	if victims_lost >= int(cfg.max_victims_lost):
		_end_mission(false, "Too many victims lost.")
	elif buildings_lost >= int(cfg.max_buildings_lost):
		_end_mission(false, "Too many buildings destroyed.")
	elif not endless and schedule.is_empty() and grid.burning_count() == 0 and accidents.is_empty():
		# All clear: anyone still inside walks out, anyone outside gets to hospital.
		for v in victims.duplicate():
			if v.st != VictimScript.St.SAVED and v.st != VictimScript.St.LOST:
				victims_saved += 1
				victims.erase(v)
				v.queue_free()
		_end_mission(true, "All fires out. Block secured.")


func _end_mission(victory: bool, reason: String) -> void:
	state = State.ENDED
	won = victory
	var intact := grid.building_names.size() - buildings_lost
	score_lines.clear()
	var score := 0
	var parts := [
		["Victims saved", victims_saved, 250],
		["Victims lost", victims_lost, -300],
		["Buildings intact", intact, 300],
		["Tiles extinguished", tiles_extinguished, 5],
	]
	for p in parts:
		score += int(p[1]) * int(p[2])
		score_lines.append("%s: %d x %d = %d" % [p[0], p[1], p[2], int(p[1]) * int(p[2])])
	if endless:
		var mins := int(mission_time / 60.0)
		score += mins * D.SCORE_PER_MINUTE + alarms_run * D.SCORE_PER_ALARM
		score_lines.append("Minutes on shift: %d x %d = %d" % [mins, D.SCORE_PER_MINUTE, mins * D.SCORE_PER_MINUTE])
		score_lines.append("Alarms answered: %d x %d = %d" % [alarms_run, D.SCORE_PER_ALARM, alarms_run * D.SCORE_PER_ALARM])
	elif victory:
		var bonus := 1000 + maxi(0, int((480.0 - mission_time) * 2.0))
		score += bonus
		score_lines.append("Victory + time bonus: %d" % bonus)
	last_score = maxi(0, score)
	# Whatever was earned (and bought) carries over to the next mission.
	bank = int(money)
	_bank_built_bays()
	save_station()
	var best := _save_best(last_score)
	_earn_stars(victory)
	Engine.time_scale = 1.0
	callout(reason)
	hud.show_end(victory, reason, last_score, best, score_lines)


## Stars for the shift that just ended (none in practice or the menu city). Endless
## stars were already earned block by block during play.
func _earn_stars(victory: bool) -> void:
	last_stars.clear()
	if practice or demo:
		return
	if endless:
		for k in career.shift_stars:
			last_stars.append("clock")
		return
	last_stars = CareerScript.shift_goals(victory, victims_lost, buildings_lost, mission_time)
	career.add(last_stars.size())


## The debug modal (F12): always in editor / debug builds; in an exported game only once
## it was switched on (7 taps on the Settings logo).
func debug_available() -> bool:
	return OS.is_debug_build() or bool(saves.get_global("debug", "on", false))


## Bays still going up when the mission ends are finished off (they are paid for).
func _bank_built_bays() -> void:
	if station == null:
		return
	for k in station.bays.size():
		if station.is_building(k):
			while station_vehicles.size() <= k:
				station_vehicles.append("")


func _save_best(score: int) -> int:
	if practice:
		return 0
	var key := _best_key(difficulty, endless)
	var best := int(saves.get_value("best", key, 0))
	if score > best and not career.debug_used:  # a debug-changed slot keeps no best scores
		best = score
		saves.set_value("best", key, best)  # never from a test run
	saves.count_shift()
	return best


func best_score(diff: int, endless_mode := false) -> int:
	return int(saves.get_value("best", _best_key(diff, endless_mode), 0))


## Switch to save slot k (1..3): its station and settings. An empty slot is a new station.
func use_slot(k: int) -> void:
	saves.set_active(k)
	career.load_slot()
	load_station()
	time_of_day = load_time_of_day()
	difficulty = load_difficulty()
	endless = load_endless()
	district = load_district()


## Back to the active slot's saved picks (the New card was closed without starting).
func restore_picks() -> void:
	time_of_day = load_time_of_day()
	difficulty = load_difficulty()
	endless = load_endless()
	district = load_district()
	daylight.update(light_time())


## A new career in slot k (emptied first if it was used) with the picks made on the
## New card; it is only now that anything is written.
func new_game(k: int) -> void:
	var picks := [time_of_day, difficulty, endless, district]
	if saves.slot_used(k):
		saves.delete_slot(k)
	use_slot(k)
	# A new career: nothing kept, no tree nodes (an empty slot looks like a save from
	# before stars to load_slot, which hands those their old things for free).
	career.kept.clear()
	career.nodes.clear()
	career.save()
	set_time_of_day(picks[0])
	set_difficulty(picks[1])
	set_endless(picks[2])
	set_district(picks[3])
	save_station()
	start_mission(difficulty, -1)


## Wipe slot k; if it was the active one, that slot starts over as a new station.
func delete_slot(k: int) -> void:
	saves.delete_slot(k)
	if k == saves.active:
		use_slot(k)


## Endless runs keep their own best scores, apart from the standard missions.
func _best_key(diff: int, endless_mode: bool) -> String:
	return str(D.DIFFICULTY[diff].name) + (" Endless" if endless_mode else "")


# ---------------------------------------------------------------- view

## Menu city: the autopilot runs the station; the view glides between the action
## (vehicles on a call, fires, crashes, else the station) and slowly turns.
func _demo_tick(dt: float) -> void:
	if _demo_restart:
		start_demo()
		return
	if victims_lost >= 6 or buildings_lost >= 4:
		_demo_restart = true  # a fresh city next frame
	demo_think(dt)
	_demo_focus_left -= dt
	if _demo_focus_left <= 0.0:
		_demo_focus_left = DEMO_FOCUS_SECS
		_demo_focus = _demo_pick_focus()
	var follow = _demo_followed
	if follow != null and is_instance_valid(follow) and not follow.at_home:
		_demo_focus = follow.global_position
	cam_target = cam_target.lerp(Vector3(_demo_focus.x, 0.0, _demo_focus.z), 1.0 - exp(-DEMO_PAN_RATE * dt))
	camera.rotation.y = wrapf(camera.rotation.y + DEMO_TURN_RATE * dt, -PI, PI)
	_update_camera()


var _demo_followed: Node3D = null
var _demo_convoy: Array = []  # [engine, spot, seconds left] still to set off


## The menu city opens on a whole apartment block well alight, a few blocks from the
## station: the first engine rolls out at once, the second follows right behind it.
func _demo_opening() -> void:
	schedule.pop_front()  # this fire is the first alarm
	for ev in schedule:
		ev.t = float(ev.t) + 60.0
	var st := station_gate()
	var best := -1
	var best_score := INF
	for b in grid.building_names.size():
		var tl: Array = grid.building_tiles[b]
		if tl.size() < 4:
			continue
		var d := Vector2((tl[0] as Vector2i) - st).length()
		var score := absf(d - 13.0) + (0.0 if grid.building_hazard[b] == D.Fire.NORMAL else 4.0)
		if d >= 9.0 and score < best_score:
			best_score = score
			best = b
	if best < 0:
		_run_schedule()
		return
	var tiles: Array = grid.building_tiles[best]
	for c in tiles:
		grid.ignite(c, -1, 0.8, false, false, true)
	alarms_run += 1
	_demo_alarms_seen = alarms_run
	_demo_hold = 12.0  # the autopilot keeps out of the opening
	var engines: Array = units.filter(func(u): return u.kind == MobileUnitScript.Kind.ENGINE and u.at_home)
	var used: Array = []
	_demo_convoy.clear()
	for k in mini(2, engines.size()):
		var spot := Autopilot._engine_spot(self, tiles, used)
		if spot.x < 0:
			break
		used.append(spot)
		engines[k].set_agent(Autopilot._site_agent(self, tiles))
		_demo_convoy.append([engines[k], spot, 2.5 * k])
	if not _demo_convoy.is_empty():
		_demo_followed = _demo_convoy[0][0]
		_demo_focus_left = DEMO_FOCUS_SECS * 2.0
	_demo_send_convoy(0.0)


func _demo_send_convoy(dt: float) -> void:
	for item in _demo_convoy.duplicate():
		item[2] -= dt
		if item[2] <= 0.0:
			_demo_convoy.erase(item)
			if is_instance_valid(item[0]):
				item[0].order_move(item[1])


## The autopilot, once a second, but only DEMO_RESPONSE_DELAY after each new alarm
## (so the fire gets going before the trucks roll).
func demo_think(dt: float) -> void:
	_demo_send_convoy(dt)
	if alarms_run != _demo_alarms_seen:
		_demo_alarms_seen = alarms_run
		_demo_hold = DEMO_RESPONSE_DELAY
	_demo_hold -= dt
	_demo_think -= dt
	if _demo_think <= 0.0 and _demo_hold <= 0.0:
		_demo_think = 1.0
		Autopilot.think(self, false)


## Something worth watching: a vehicle out on a call (followed while it drives),
## a fire or a crash, else the station.
func _demo_pick_focus() -> Vector3:
	_demo_followed = null
	var picks: Array = []
	for u in units + transports + ambulances:
		if is_instance_valid(u) and u.alive and not u.at_home and not u.path.is_empty():
			picks.append(u)
	var spots: Array[Vector3] = []
	if grid:
		for i in grid.intensity.size():
			if grid.intensity[i] > 0.3:
				spots.append(cell_to_world(grid.cell_of(i)))
	for w in accidents:
		spots.append(w.centre())
	if not picks.is_empty() and (spots.is_empty() or randf() < 0.6):
		_demo_followed = picks[randi() % picks.size()]
		return _demo_followed.global_position
	if not spots.is_empty():
		return spots[randi() % spots.size()]
	return cell_to_world(station_bay())


func _update_camera_input(dt: float) -> void:
	var v := Vector2.ZERO
	if Input.is_action_pressed("cam_left"): v.x -= 1
	if Input.is_action_pressed("cam_right"): v.x += 1
	if Input.is_action_pressed("cam_up"): v.y -= 1
	if Input.is_action_pressed("cam_down"): v.y += 1
	if v == Vector2.ZERO:
		return
	var right := camera.global_basis.x
	var fwd := -camera.global_basis.z
	right.y = 0
	fwd.y = 0
	var move := (right.normalized() * v.x - fwd.normalized() * v.y) * camera.size * 0.8 * dt
	cam_target += move
	_clamp_camera()
	_update_camera()


func _clamp_camera() -> void:
	cam_target.x = clampf(cam_target.x, 0, FireGrid.MAP[0].length() * TILE)
	cam_target.z = clampf(cam_target.z, 0, FireGrid.MAP.size() * TILE)


func _update_camera() -> void:
	camera.position = cam_target + camera.basis.z * cam_distance


func _build_world() -> void:
	world = Node3D.new()
	add_child(world)
	block_meshes.clear()
	fire_fx.clear()
	fire_lights.clear()
	fire_fx_keys.clear()
	side_fx.clear()
	side_fx_keys.clear()
	fire_labels.clear()
	building_labels.clear()
	building_heights.clear()
	building_mats.clear()
	var palette := [Color(0.84, 0.76, 0.62), Color(0.7, 0.77, 0.84), Color(0.86, 0.64, 0.52),
		Color(0.74, 0.82, 0.7), Color(0.9, 0.86, 0.74), Color(0.78, 0.7, 0.82),
		Color(0.93, 0.92, 0.88), Color(0.8, 0.84, 0.88), Color(0.88, 0.8, 0.66)]
	palette.shuffle()
	for b in grid.building_names.size():
		var col: Color = palette[b % palette.size()]
		building_mats.append(col.lightened(rng.randf_range(-0.06, 0.06)))
	_plan_building_heights()
	_make_world_materials()
	traffic_lights = SignalsScript.new()
	traffic_lights.plan(self)  # junction kinds decide the road paint
	road_style = RoadStyle.plan(self)
	var road_mat: ShaderMaterial = ground_mats[D.Mat.ROAD]
	road_mat.set_shader_parameter("style_map", road_style.map)
	ground = GroundLayerScript.new()
	world.add_child(ground)
	ground.build(grid.w, grid.h, TILE, PackedInt32Array(grid.mat), ground_mats)
	for i in grid.mat.size():
		var c := grid.cell_of(i)
		var pos := cell_to_world(c)
		_paint_road(i, c)
		var blk: MeshInstance3D = null
		var b := grid.bld[i]
		if b >= 0:
			blk = MeshInstance3D.new()  # mesh assigned in _build_building_meshes (needs doors)
			blk.material_override = building_mat
			blk.set_instance_shader_parameter("base_color", building_mats[b])
			blk.position = pos
			_behind_sidewalk(blk, c)
			world.add_child(blk)
		block_meshes.append(blk)
		fire_fx.append(null)
		var fl := OmniLight3D.new()
		fl.light_color = Color(1.0, 0.55, 0.22)
		fl.visible = false
		world.add_child(fl)
		fire_lights.append(fl)
		fire_fx_keys.append("")
		for k in 4:
			side_fx.append(null)
			side_fx_keys.append("")
		var l := Label3D.new()
		l.layers = D.LABEL_LAYER  # hidden in the menu city
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.no_depth_test = true
		l.pixel_size = 0.01
		l.font_size = 56
		l.outline_size = 14
		l.visible = false
		world.add_child(l)
		fire_labels.append(l)
	for b in grid.building_names.size():
		var center := Vector3.ZERO
		for c in grid.building_tiles[b]:
			center += cell_to_world(c)
		center /= float((grid.building_tiles[b] as Array).size())
		var l := Label3D.new()
		l.layers = D.LABEL_LAYER  # hidden in the menu city
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.no_depth_test = true
		l.pixel_size = 0.012
		l.font_size = 64
		l.outline_size = 16
		l.position = center + Vector3(0, building_heights[b] + (1.6 if grid.building_is_house[b] else 2.6), 0)
		world.add_child(l)
		building_labels.append(l)
	var avoid := _place_doors()
	_build_building_meshes()
	_build_station()
	_build_hospital()
	_build_street_lamps()
	for wp_info in grid.water_points:
		var wp := WaterPointScript.new()
		world.add_child(wp)
		wp.setup(self, wp_info.cell, wp_info.kind)
		water_points.append(wp)
		avoid[wp_info.cell] = true
	vegetation = VegetationScript.new()
	world.add_child(vegetation)
	vegetation.setup(self, avoid)
	pedestrians = PedestriansScript.new()
	world.add_child(pedestrians)
	pedestrians.setup(self)
	traffic = TrafficScript.new()
	world.add_child(traffic)
	traffic.setup(self)
	world.add_child(traffic_lights)
	traffic_lights.setup(self)
	street_props = StreetPropsScript.new()
	world.add_child(street_props)
	street_props.setup(self, avoid)
	practice_yard = PracticeYardScript.new()
	world.add_child(practice_yard)
	practice_yard.setup(self)
	if not manual_step:  # scenery only: tests skip it
		var outskirts := OutskirtsScript.new()
		world.add_child(outskirts)
		outskirts.setup(self)
		if fx_enabled:
			var ambient := AmbientFxScript.new()
			world.add_child(ambient)
			ambient.setup(self)
	hover_mesh = MeshInstance3D.new()
	var hb := BoxMesh.new()
	hb.size = Vector3(TILE, 0.15, TILE)
	hover_mesh.mesh = hb
	world.add_child(hover_mesh)
	range_mesh = MeshInstance3D.new()
	var rc := CylinderMesh.new()
	rc.height = 0.05
	range_mesh.mesh = rc
	range_mesh.material_override = make_mat(Color(1, 1, 1), false, 0.12)
	world.add_child(range_mesh)
	hose_preview = HoseLineScript.new()
	world.add_child(hose_preview)
	_refresh_tiles()


## The fire station: one module per built bay, construction sites on the rest.
func _build_station() -> void:
	if grid.station_tiles.is_empty():
		return
	station = FireStationScript.new()
	world.add_child(station)
	station.setup(self, fleet().size())
	var deco := StationDecoScript.new()
	world.add_child(deco)
	deco.setup(self, station)
	station.deco = deco


## Middle of the H on the hospital's roof pad.
func helipad() -> Vector3:
	return hospital_center + Vector3(-0.4, 3.52, 0)


## Send the EMS helicopter in now (none if one is about already). Purely ambient.
func spawn_helicopter() -> Node3D:
	if helicopter != null or grid == null or grid.hospital_tiles.is_empty():
		return null
	var mid: Vector3 = cell_to_world(Vector2i(grid.w / 2, grid.h / 2))
	var r := grid.w * TILE * 0.75
	var a := randf() * TAU
	var b := a + PI + randf_range(-1.0, 1.0)
	var from := mid + Vector3(cos(a), 0, sin(a)) * r + Vector3(0, D.HELI_ALTITUDE, 0)
	var to := mid + Vector3(cos(b), 0, sin(b)) * r + Vector3(0, D.HELI_ALTITUDE, 0)
	helicopter = HelicopterScript.new()
	world.add_child(helicopter)
	helicopter.setup(self, helipad(), from, to)
	return helicopter


func _tick_helicopter(dt: float) -> void:
	if helicopter != null:
		if manual_step:
			helicopter.advance(dt)
		if helicopter.done():
			helicopter.queue_free()
			helicopter = null
			heli_left = randf_range(D.HELI_GAP_MIN, D.HELI_GAP_MAX)
		return
	heli_left -= dt
	if heli_left <= 0.0:
		spawn_helicopter()


## The hospital model on its lot (ambulance bays open east), with a sign and
## lights in the bays at night.
func _build_hospital() -> void:
	if grid.hospital_tiles.is_empty():
		return
	var center := Vector3.ZERO
	for c in grid.hospital_tiles:
		center += cell_to_world(c)
	center /= float(grid.hospital_tiles.size())
	var hs := UnitKit.make("hospital", make_mat(Color(0.93, 0.93, 0.92)))
	hs.position = center
	world.add_child(hs)
	hospital_center = center
	for bay in grid.hospital_bays:
		var inside := OmniLight3D.new()
		inside.light_color = Color(0.85, 0.92, 1.0)
		inside.omni_range = 3.0
		inside.position = Vector3(center.x, 1.2, cell_to_world(bay).z)
		world.add_child(inside)
		daylight.add_night_light(inside, 1.6)
	var l := Label3D.new()
	l.layers = D.LABEL_LAYER  # hidden in the menu city
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.pixel_size = 0.012
	l.font_size = 56
	l.outline_size = 14
	l.text = "HOSPITAL"
	l.modulate = Color(0.6, 0.8, 1.0)
	l.position = center + Vector3(0, 4.8, 0)
	world.add_child(l)


## Lamp posts on the kerb, spread along the roads (at least LAMP_SPACING tiles apart),
## the arm reaching over the road. They come on at dusk.
const LAMP_SPACING := 4
var street_lamps: Array = []
var lamp_roads := {}        # Vector2i road tile -> true: a street lamp stands at its kerb
## Power cuts from electrical fires.
var power_out := {}         # Vector2i -> true: tile without power
var lamp_flicker := {}      # OmniLight3D -> seconds of flicker left
var outage_buildings := {}  # building id -> true while its electrical fire cuts the power


## Road tile c is a junction or touches one.
func _by_junction(c: Vector2i) -> bool:
	for d in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if grid.is_junction(c + d):
			return true
	return false


func _build_street_lamps() -> void:
	street_lamps.clear()
	lamp_roads.clear()
	power_out.clear()
	lamp_flicker.clear()
	outage_buildings.clear()
	var picked: Array[Vector2i] = []
	for i in grid.mat.size():
		var c := grid.cell_of(i)
		if grid.mat[i] != D.Mat.ROAD or grid.lot_set.has(c) or grid.park_set.has(c) or grid.water_at.has(c):
			continue
		if _by_junction(c):
			continue  # the corners belong to the signs
		# Kerb side: a yard or building next to it (prefer the side facing the camera's view).
		var kerb := Vector2i.ZERO
		for d in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0)]:
			var n: Vector2i = c + d
			if grid.in_bounds(n) and grid.mat[grid.idx(n)] != D.Mat.ROAD and not grid.island_set.has(n):
				kerb = d
				break
		if kerb == Vector2i.ZERO:
			continue
		var near := false
		for p in picked:
			if maxi(absi(p.x - c.x), absi(p.y - c.y)) < LAMP_SPACING:
				near = true
				break
		if near:
			continue
		picked.append(c)
		lamp_roads[c] = true
		var bulb := StandardMaterial3D.new()
		bulb.albedo_color = Color(1.0, 0.92, 0.7)
		bulb.emission = Color(1.0, 0.85, 0.55)
		var lamp := UnitKit.make("street_lamp", bulb)
		# Stand at the kerb edge; the arm (-Z) points back over the road.
		# On the sidewalk, just behind the kerb.
		lamp.position = cell_to_world(c) + Vector3(kerb.x, 0, kerb.y) * (TILE * 0.5 + 0.18)
		lamp.rotation.y = atan2(float(kerb.x), float(kerb.y))
		world.add_child(lamp)
		daylight.add_night_material(bulb, 4.0)
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.85, 0.6)
		l.omni_range = 5.5
		l.omni_attenuation = 1.2
		l.position = lamp.position - Vector3(kerb.x, 0, kerb.y) * 0.55 + Vector3(0, 2.0, 0)
		world.add_child(l)
		l.set_meta("cell", c)
		l.set_meta("power", 1.0)
		l.set_meta("power_target", 1.0)
		l.set_meta("bulb", bulb)
		daylight.add_night_light(l, 1.8)
		street_lamps.append(l)


## Electrical fires cut the power within POWER_OUTAGE_RADIUS tiles: street lamps
## there flicker and go dark, building windows go dark. When no electrical fire
## is left nearby, the power comes back (lamps flicker on again). Every sim tick.
func _update_power() -> void:
	var out := {}
	var hit := {}
	var r := D.POWER_OUTAGE_RADIUS
	var ri := int(ceil(r))
	for i in grid.intensity.size():
		if grid.intensity[i] <= 0.0 or grid.ftype[i] != D.Fire.ELECTRIC:
			continue
		var c := grid.cell_of(i)
		if grid.bld[i] >= 0:
			hit[grid.bld[i]] = true
		for y in range(c.y - ri, c.y + ri + 1):
			for x in range(c.x - ri, c.x + ri + 1):
				var n := Vector2i(x, y)
				if grid.in_bounds(n) and Vector2(n - c).length() <= r:
					out[n] = true
	for b in hit:
		if not outage_buildings.has(b):
			callout("Radio: Electrical fire at Building %s has knocked out the power nearby." % grid.building_names[b])
	for b in outage_buildings:
		if not hit.has(b):
			callout("Radio: Power is back around Building %s." % grid.building_names[b])
	outage_buildings = hit
	# Windows: only touch tiles whose state changed.
	for i in block_meshes.size():
		var blk: MeshInstance3D = block_meshes[i]
		if blk == null:
			continue
		var c := grid.cell_of(i)
		if out.has(c) != power_out.has(c):
			blk.set_instance_shader_parameter("power", 0.0 if out.has(c) else 1.0)
	power_out = out
	# Lamps: flicker into the new state.
	for l in street_lamps:
		var want := 0.0 if out.has(l.get_meta("cell")) else 1.0
		if want != float(l.get_meta("power_target")):
			l.set_meta("power_target", want)
			lamp_flicker[l] = D.POWER_FLICKER_TIME


## Lamp flicker while the power drops or returns (sim time, so tests see it too).
func _tick_power(delta: float) -> void:
	for l in lamp_flicker.keys():
		var left: float = lamp_flicker[l] - delta
		var pw: float
		if left <= 0.0:
			lamp_flicker.erase(l)
			pw = l.get_meta("power_target")
		else:
			lamp_flicker[l] = left
			pw = 1.0 if randf() < 0.5 else 0.0
		l.set_meta("power", pw)
		(l.get_meta("bulb") as Material).set_meta("power", pw)


## Is tile c without power right now?
func has_power(c: Vector2i) -> bool:
	return not power_out.has(c)


## Storeys and roof shapes. Apartment blocks: 2-3 storeys (big ones 3-4), flat roofs.
## Houses: 1-2 storeys under a pitched roof, ridge along the longer side; garages: 1 storey.
func _plan_building_heights() -> void:
	tile_storeys = PackedInt32Array()
	tile_storeys.resize(grid.mat.size())
	tile_tops = PackedFloat32Array()
	tile_tops.resize(grid.mat.size())
	house_roofs.clear()
	house_tiles.clear()
	for b in grid.building_names.size():
		var tiles: Array = grid.building_tiles[b]
		var storeys: int
		if grid.building_is_house[b]:
			storeys = rng.randi_range(1, 2)
		elif tiles.size() >= 12:
			storeys = rng.randi_range(3, 4)
		else:
			storeys = rng.randi_range(2, 3)
		var top := FLOOR_HEIGHT * storeys
		var highest := top
		var body: Array[Vector2i] = []
		for c in tiles:
			if grid.garage_set.has(c):
				tile_storeys[grid.idx(c)] = 1
				tile_tops[grid.idx(c)] = FLOOR_HEIGHT
			else:
				tile_storeys[grid.idx(c)] = storeys
				tile_tops[grid.idx(c)] = top
				body.append(c)
		if grid.building_is_house[b]:
			var lo := body[0]
			var hi := body[0]
			for c in body:
				lo = Vector2i(mini(lo.x, c.x), mini(lo.y, c.y))
				hi = Vector2i(maxi(hi.x, c.x), maxi(hi.y, c.y))
			var size := hi - lo + Vector2i.ONE
			var ridge_x := size.x > size.y or (size.x == size.y and BuildingKit._h(lo, 31) % 2 == 0)
			var across := size.y if ridge_x else size.x
			var half := across * TILE * 0.5
			var mid := (Vector2(lo + hi) * 0.5)
			for c in body:
				var a := ((c.y - mid.y) if ridge_x else (c.x - mid.x)) * TILE
				house_roofs[c] = {"ridge_x": ridge_x, "a0": a - TILE * 0.5, "a1": a + TILE * 0.5, "half": half}
				house_tiles[c] = true
				tile_tops[grid.idx(c)] = BuildingKit.roof_height(top, half, a)
			highest = BuildingKit.roof_height(top, half, 0.0)
		building_heights.append(highest)
	var seen := {}
	pick_heights.clear()
	for i in grid.mat.size():
		if grid.bld[i] >= 0 and not seen.has(tile_tops[i]):
			seen[tile_tops[i]] = true
			pick_heights.append(tile_tops[i])
	pick_heights.append(0.3)  # rubble
	pick_heights.sort()
	pick_heights.reverse()


## One door per building, on the outside face whose yard tile is closest to a road
## (never on a garage). Garages get their door on the face nearest a road.
## Returns the tiles in front of doors and garage doors (kept free of trees).
func _place_doors() -> Dictionary:
	doors.clear()
	garage_doors.clear()
	var avoid := {}
	var face_of := {Vector2i(1, 0): 0, Vector2i(-1, 0): 1, Vector2i(0, 1): 2, Vector2i(0, -1): 3}
	# Distance of every tile to the nearest road (steps, ignoring obstacles).
	var road_dist := PackedInt32Array()
	road_dist.resize(grid.mat.size())
	road_dist.fill(-1)
	var queue: Array[Vector2i] = []
	for i in grid.mat.size():
		if grid.mat[i] == D.Mat.ROAD:
			road_dist[i] = 0
			queue.append(grid.cell_of(i))
	var head := 0
	while head < queue.size():
		var c := queue[head]
		head += 1
		for d in FireGrid.DIRS:
			var n: Vector2i = c + d
			if grid.in_bounds(n) and road_dist[grid.idx(n)] < 0:
				road_dist[grid.idx(n)] = road_dist[grid.idx(c)] + 1
				queue.append(n)
	for b in grid.building_names.size():
		var best_d := 9999
		var best: Array = []
		for c in grid.building_tiles[b]:
			var garage: bool = grid.garage_set.has(c)
			var g_best := 9999
			for d in FireGrid.DIRS:
				var n: Vector2i = c + d
				if not grid.in_bounds(n) or grid.mat[grid.idx(n)] == D.Mat.BUILDING:
					continue
				var dist := road_dist[grid.idx(n)]
				if grid.park_set.has(n) and not garage:
					dist = -1  # a shop opens onto its parking lot
				if garage:
					if dist < g_best:
						g_best = dist
						garage_doors[c] = d
				elif dist < best_d:
					best_d = dist
					best = [c, face_of[d], n]
			if garage and garage_doors.has(c):
				avoid[c + garage_doors[c]] = true
		if best.is_empty():
			continue
		doors[b] = [best[0], best[1]]
		avoid[best[2]] = true
	return avoid


## Assemble each building tile from the Blender kit: facades on exposed faces, roof, parapets.
func _build_building_meshes() -> void:
	block_intact.clear()
	block_rubble = PackedByteArray()
	block_rubble.resize(grid.mat.size())
	for i in grid.mat.size():
		var blk: MeshInstance3D = block_meshes[i]
		block_intact.append(_kit_mesh(i) if blk else null)
		if blk:
			blk.mesh = block_intact[i]


## Intact mesh for building tile i. A face is exposed if the neighbour is not part of the
## same building, or has burnt out (so the wall behind a collapsed tile is closed).
func _kit_mesh(i: int) -> Mesh:
	var dir_of_face := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var b := grid.bld[i]
	var c := grid.cell_of(i)
	var storeys := tile_storeys[i]
	var exposed: Array = []
	var upper := {}  # faces onto a lower intact part of the same building (a garage)
	for d in FireGrid.DIRS:
		var n: Vector2i = c + d
		if not grid.in_bounds(n) or grid.bld[grid.idx(n)] != b or grid.fuel[grid.idx(n)] <= 0.0:
			exposed.append(d)
		elif tile_storeys[grid.idx(n)] < storeys:
			upper[d] = tile_storeys[grid.idx(n)]
	var door_dir := Vector2i.ZERO
	if doors.has(b) and doors[b][0] == c:
		door_dir = dir_of_face[doors[b][1]]
	var opts := {}
	if not upper.is_empty():
		opts.upper = upper
	if grid.garage_set.has(c):
		opts.garage = garage_doors.get(c, Vector2i.ZERO)
	elif house_roofs.has(c):
		# Gable ends where the house stops along the ridge (or a tile there has collapsed).
		var roof: Dictionary = house_roofs[c].duplicate()
		var along := Vector2i(1, 0) if roof.ridge_x else Vector2i(0, 1)
		roof.ends = []
		for d in [along, -along]:
			var n: Vector2i = c + d
			if not house_tiles.has(n) or grid.fuel[grid.idx(n)] <= 0.0:
				roof.ends.append(d)
		opts.roof = roof
	return BuildingKit.tile_mesh(c, exposed, storeys, FLOOR_HEIGHT, door_dir, opts)


## A building tile just collapsed: close the walls of its intact neighbours.
func _on_tile_collapsed(i: int) -> void:
	var c := grid.cell_of(i)
	audio.play_at("collapse", cell_to_world(c))
	for d in FireGrid.DIRS:
		var n: Vector2i = c + d
		if not grid.in_bounds(n):
			continue
		var j := grid.idx(n)
		if block_meshes[j] != null and grid.bld[j] == grid.bld[i] and grid.fuel[j] > 0.0:
			block_intact[j] = _kit_mesh(j)
			(block_meshes[j] as MeshInstance3D).mesh = block_intact[j]


func _tile_top(i: int) -> float:
	var b := grid.bld[i]
	if b < 0:
		return 0.0
	if grid.fuel[i] <= 0.0:
		return 0.3
	return tile_tops[i]


func _refresh_tiles() -> void:
	if world == null:
		return
	var lit_pos := {}  # burning tile -> flame base position (fire lights)
	for i in grid.mat.size():
		var m := grid.mat[i]
		var burnt := grid.fuel[i] <= 0.0
		var charv := 1.0 - clampf(grid.fuel[i] / maxf(0.01, D.START_FUEL[m]), 0.0, 1.0)
		if not grid.ever_burned[i]:
			charv = 0.0
		ground.set_tile(i, "char_amount", charv)
		ground.set_tile(i, "heat", grid.intensity[i])
		var top := _tile_top(i)
		# Oil: a glossy pool (ground/building shaders) under a burning oil fire, on the
		# roof or the ground, and wherever fuel was spilt.
		var oily := grid.intensity[i] > 0.0 and grid.ftype[i] == D.Fire.OIL
		var roof_oil := oily and grid.bld[i] >= 0 and not burnt
		ground.set_tile(i, "oil", 1.0 if grid.spill_set.has(grid.cell_of(i)) or (oily and not roof_oil) else 0.0)
		var blk: MeshInstance3D = block_meshes[i]
		if blk:
			if burnt and block_rubble[i] == 0:
				block_rubble[i] = 1
				_on_tile_collapsed(i)
			var want: Mesh = BuildingKit.rubble_mesh() if burnt else block_intact[i]
			if blk.mesh != want:
				blk.mesh = want
			blk.set_instance_shader_parameter("char_amount", charv)
			blk.set_instance_shader_parameter("heat", grid.intensity[i])
			blk.set_instance_shader_parameter("oil", 1.0 if roof_oil else 0.0)
		var l: Label3D = fire_labels[i]
		var heat := grid.intensity[i]
		if heat <= 0.0:
			l.visible = false
			if fire_fx_keys[i] != "" and fx_enabled and grid.fuel[i] > 0.0:
				if not simple_fire:
					FireFxScript.steam_puff(world, (fire_fx[i] as Node3D).position)  # put out: a puff of steam
				audio.play_at("steam", (fire_fx[i] as Node3D).position, -4.0)
			_set_fire_fx(i, "", Vector3.ZERO)
			(fire_lights[i] as OmniLight3D).visible = false
			for k in 4:
				_set_fx_slot(side_fx, side_fx_keys, i * 4 + k, "", Vector3.ZERO)
			continue
		var t := grid.ftype[i]
		var base_pos := cell_to_world(grid.cell_of(i)) + Vector3(0, top, 0)
		# The fire type is read from the effect itself, no labels:
		#   normal = clean flames, oil = heavy black smoke, electrical = blue sparks.
		var on_roof := grid.bld[i] >= 0 and not burnt
		var variant := _fire_variant(i)
		_set_fire_fx(i, "%s|%d" % [variant, t], base_pos, heat)
		_link_fire(i, variant, top)
		(fire_lights[i] as OmniLight3D).visible = false
		lit_pos[i] = base_pos
		_refresh_side_fire(i, heat, top, on_roof)
		l.visible = false
	ground.commit()
	_place_fire_lights(lit_pos)
	if vegetation:
		vegetation.refresh()
	for b in grid.building_names.size():
		var l: Label3D = building_labels[b]
		var txt: String = grid.building_names[b]
		if grid.building_destroyed[b]:
			txt += " (collapsed)"
			l.modulate = Color(0.6, 0.6, 0.6)
		else:
			l.modulate = Color(1, 1, 1)
		l.text = txt


## A building tile that fronts a road gives up the outer metre to the sidewalk:
## squeeze its mesh back from those edges (the back edge stays put).
func _behind_sidewalk(blk: Node3D, c: Vector2i) -> void:
	var sc := Vector3.ONE
	var off := Vector3.ZERO
	var k := D.SIDEWALK_W / TILE  # share of the tile given up per side
	for i in grid.walk_sides(c):
		var d: Vector2i = FireGrid.DIRS[i]
		if d.x != 0:
			sc.x -= k
			off.x -= d.x * D.SIDEWALK_W * 0.5
		else:
			sc.z -= k
			off.z -= d.y * D.SIDEWALK_W * 0.5
	blk.scale = sc
	blk.position += off


## Road markings for tile c (drawn by ground.gdshader): a dashed centre line
## between the two lanes, solid edge lines along the kerb, and zebra crossings
## on the road tiles that lead into a junction. Junctions stay plain.
func _paint_road(i: int, c: Vector2i) -> void:
	var sides := grid.walk_sides(c)
	if not sides.is_empty():
		var we := Vector4.ZERO
		for k in sides:
			we[k] = 1.0
		ground.set_tile(i, "walk_edges", we)
	if grid.yard_set.has(c):
		# The station's practice yard: concrete, with a keep-clear band where it meets the road.
		var at_road: bool = grid.is_street(c + grid.STATION_DOOR)
		ground.set_tile(i, "deco", Vector4(0, 0, 0, 2.0 if at_road else 1.0))
		return
	if grid.park_set.has(c):
		_paint_park(i, c)
		return
	if grid.mat[grid.idx(c)] != D.Mat.ROAD or grid.lot_set.has(c):
		return
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var edges := [0.0, 0.0, 0.0, 0.0]
	var lx: int = grid.lane_h(c)
	var ly: int = grid.lane_v(c)
	var junction := lx != 0 and ly != 0
	var zebra := float(grid.crossing(c)) if traffic_lights.zebra_at.has(c) else 0.0
	if zebra == 0.0 and not junction and not grid.circle_set.has(c):
		# The line between the two lanes: on the edge toward the other lane of the road
		# (a one-way street has one lane: both its edges are kerbs, painted below).
		if lx != 0:
			edges[2 if grid.lane_h(c + Vector2i(0, 1)) != 0 else 3] = 1.0
		elif ly != 0:
			edges[0 if grid.lane_v(c + Vector2i(1, 0)) != 0 else 1] = 1.0
	for k in 4:
		var n: Vector2i = c + dirs[k]
		if grid.in_bounds(n) and (grid.mat[grid.idx(n)] != D.Mat.ROAD
				or (grid.park_set.has(n) and grid.lot_at(n).mouth != n)):
			edges[k] = 2.0  # the kerb (a parking lot's edge too, but for its mouth)
	ground.set_tile(i, "road_edges", Vector4(edges[0], edges[1], edges[2], edges[3]))
	ground.set_tile(i, "zebra", zebra)
	if traffic_lights.stop_edges.has(c):
		ground.set_tile(i, "stop_edges", traffic_lights.stop_edges[c])
	var arrow: Vector2i = road_style.arrows.get(c, Vector2i.ZERO)
	ground.set_tile(i, "deco", Vector4(road_style.style[grid.idx(c)], arrow.x, arrow.y, 0.0))


## Parking lot tile c (deco w = 3: plain asphalt): white lines between the spots, an edge
## line round the lot (open at the mouth and toward the aisle).
func _paint_park(i: int, c: Vector2i) -> void:
	var lot: Dictionary = grid.lot_at(c)
	var edges := Vector4.ZERO
	for k in 4:
		var n: Vector2i = c + FireGrid.DIRS[k]
		if grid.park_set.has(n):
			if grid.spot_front.has(c) and grid.spot_front.has(n) and grid.spot_front[c] != n:
				edges[k] = 3.0  # between two spots
			elif grid.spot_front.has(c) and not grid.spot_front.has(n) and grid.spot_front[c] != n:
				edges[k] = 3.0  # spot beside the mouth
			elif grid.spot_front.has(n) and not grid.spot_front.has(c) and grid.spot_front[n] != c:
				edges[k] = 3.0  # the mouth beside a spot
		elif not (c == lot.mouth and n == lot.road):
			edges[k] = 2.0
	ground.set_tile(i, "road_edges", edges)
	ground.set_tile(i, "deco", Vector4(0, 0, 0, 3.0))


func _make_world_materials() -> void:
	if building_mat:
		return
	var noise: Texture2D = NoiseTex.get_tex(1, 6.0)
	var gsh: Shader = load("res://shaders/ground.gdshader")
	ground_mats.clear()
	for k in 3:  # Mat.ROAD, Mat.YARD, Mat.BUILDING (lot)
		var m := ShaderMaterial.new()
		m.shader = gsh
		m.set_shader_parameter("kind", [0, 1, 2][k])
		m.set_shader_parameter("noise_texture", noise)
		m.set_shader_parameter("tile_size", TILE)
		m.set_shader_parameter("sidewalk_w", D.SIDEWALK_W)
		ground_mats.append(m)
	building_mat = ShaderMaterial.new()
	building_mat.shader = load("res://shaders/building.gdshader")
	building_mat.set_shader_parameter("floor_height", FLOOR_HEIGHT)
	building_mat.set_shader_parameter("tile_size", TILE)
	daylight.add_night_shader(building_mat)  # more windows lit, and brighter, at night


func _flicker_sparks() -> void:
	for l in get_tree().get_nodes_in_group("spark_lights"):
		(l as OmniLight3D).light_energy = 0.15 if randf() < 0.6 else randf_range(0.8, 2.2)
	# Fire glow flickers around its base energy.
	var now := Time.get_ticks_msec() / 1000.0
	for k in fire_lights.size():
		var fl: OmniLight3D = fire_lights[k]
		if fl.visible:
			var base: float = fl.get_meta("base", 1.0)
			fl.light_energy = base * (0.8 + 0.12 * sin(now * 13.0 + k) + 0.08 * sin(now * 31.0 + k * 2.3))


## One glow per cluster of up to D.FIRE_LIGHT_TILES burning tiles on the same surface
## (as _link_fire joins flames): at the cluster's centre, sized by its summed heat,
## coloured by the type most of its heat burns with. Keeps the light count down.
func _place_fire_lights(lit_pos: Dictionary) -> void:
	if simple_fire:
		return  # ultra low: the cones glow on their own
	var taken := {}
	for i: int in lit_pos:
		if taken.has(i):
			continue
		var variant := _fire_variant(i)
		var group: Array[int] = [i]
		taken[i] = true
		var k := 0
		while k < group.size() and group.size() < D.FIRE_LIGHT_TILES:
			var c := grid.cell_of(group[k])
			for d in FireGrid.DIRS:
				var n: Vector2i = c + d
				if group.size() >= D.FIRE_LIGHT_TILES or not grid.in_bounds(n):
					continue
				var j := grid.idx(n)
				if taken.has(j) or not lit_pos.has(j) or _fire_variant(j) != variant \
						or (variant == "roof" and grid.bld[j] != grid.bld[i]):
					continue
				group.append(j)
				taken[j] = true
			k += 1
		var heat := 0.0
		var pos := Vector3.ZERO
		var votes := [0.0, 0.0, 0.0]
		for j in group:
			heat += grid.intensity[j]
			pos += lit_pos[j]
			votes[grid.ftype[j]] += grid.intensity[j]
		var t := 0
		for f in 3:
			if votes[f] > votes[t]:
				t = f
		_set_fire_light(i, minf(heat, D.FIRE_LIGHT_HEAT_CAP), pos / group.size(), t)


## Visible fire lights (one per cluster of burning tiles).
func fire_light_count() -> int:
	var n := 0
	for fl in fire_lights:
		if (fl as OmniLight3D).visible:
			n += 1
	return n


## Glow of a burning tile: bigger and brighter the hotter it is, lighting the walls,
## the street and units around it. Electrical fires glow blue-white.
func _set_fire_light(i: int, heat: float, base_pos: Vector3, type: int) -> void:
	var fl: OmniLight3D = fire_lights[i]
	fl.visible = true
	fl.position = base_pos + Vector3(0, 0.9, 0)
	fl.omni_range = 3.5 + heat * 3.5
	fl.light_color = Color(0.6, 0.75, 1.0) if type == D.Fire.ELECTRIC else Color(1.0, 0.55, 0.22)
	var base := 0.8 + heat * 2.4
	fl.set_meta("base", base)
	fl.light_energy = base


## A burning building tile also burns out through its exterior walls: flames at
## window height on each face that borders the outside (not on interior faces).
## Small fires stay on the roof; walls light up once the tile is well alight.
func _refresh_side_fire(i: int, heat: float, top: float, on_roof: bool) -> void:
	var c := grid.cell_of(i)
	for k in 4:
		var key := ""
		var pos := Vector3.ZERO
		if on_roof and heat >= D.SIDE_FIRE_MIN_HEAT and not simple_fire:
			var d: Vector2i = FireGrid.DIRS[k]
			var n := c + d
			if not grid.in_bounds(n) or grid.bld[grid.idx(n)] != grid.bld[i]:
				key = "side|%d" % grid.ftype[i]
				pos = cell_to_world(c) + Vector3(d.x, 0, d.y) * (TILE * 0.5 + 0.2) + Vector3(0, maxf(0.2, top * 0.35), 0)
		_set_fx_slot(side_fx, side_fx_keys, i * 4 + k, key, pos, heat)


## Which fire effect tile i burns with: "roof", "car" (a wreck) or "ground".
func _fire_variant(i: int) -> String:
	if grid.bld[i] >= 0 and grid.fuel[i] > 0.0:
		return "roof"
	return "car" if grid.blocked_set.has(grid.cell_of(i)) else "ground"


## Let tile i's flames reach over to burning neighbours on the same surface (same
## building roof, or both on the ground), so neighbouring fires join up.
func _link_fire(i: int, variant: String, top: float) -> void:
	var fx = fire_fx[i]
	if fx == null or variant == "car":
		return
	var c := grid.cell_of(i)
	var linked: Array[bool] = []
	var dy: Array[float] = []
	for d in FireFxScript.LINK_DIRS:
		var n: Vector2i = c + d
		var ok := false
		var h := 0.0
		if grid.in_bounds(n):
			var j := grid.idx(n)
			ok = grid.intensity[j] > 0.0 and _fire_variant(j) == variant \
				and (variant != "roof" or grid.bld[j] == grid.bld[i])
			if ok:
				h = _tile_top(j) - top
		linked.append(ok)
		dy.append(h)
	fx.set_links(linked, dy)


## The fire effect on tile i (fire_fx.gd): made when the tile lights or changes
## variant / fire type, sized with its heat every refresh, removed when it goes out.
func _set_fire_fx(i: int, key: String, pos: Vector3, heat := 0.0) -> void:
	_set_fx_slot(fire_fx, fire_fx_keys, i, key, pos, heat)


## key: "<variant>|<fire type>" ("" = none); "|s" is added for the ultra-low cone, so
## a quality change rebuilds every effect.
func _set_fx_slot(fx_list: Array, keys: Array[String], i: int, key: String, pos: Vector3, heat := 0.0) -> void:
	if not fx_enabled:
		key = ""
	elif key != "" and simple_fire:
		key += "|s"
	if keys[i] == key:
		if key != "":
			(fx_list[i] as Node3D).position = pos
			fx_list[i].set_heat(heat)
		return
	if fx_list[i] != null and is_instance_valid(fx_list[i]):
		(fx_list[i] as Node).queue_free()
	fx_list[i] = null
	keys[i] = key
	if key == "":
		return
	var fx: Node3D = FireFxScript.new()
	fx.setup(key.get_slice("|", 0), int(key.get_slice("|", 1)), key.ends_with("|s"))
	world.add_child(fx)
	fx.position = pos
	fx.set_heat(heat)
	fx_list[i] = fx


## Ultra low quality on/off (settings.gd apply): swaps the effects of fires already
## burning, and puts the fire lights out.
func set_simple_fire(on: bool) -> void:
	if on == simple_fire:
		return
	simple_fire = on
	if grid == null or fire_fx_keys.size() != grid.intensity.size():
		return
	for fl in fire_lights:
		(fl as OmniLight3D).visible = false
	_refresh_tiles()


## How loud the fires should sound: the heat burning near the middle of the view.
func _fire_loudness() -> float:
	var sum := 0.0
	var mid := Vector2(cam_target.x, cam_target.z)
	var reach := 18.0 + camera.size * 0.6
	for i in grid.intensity.size():
		var h := grid.intensity[i]
		if h > 0.0:
			var p := cell_to_world(grid.cell_of(i))
			var d := Vector2(p.x, p.z).distance_to(mid)
			sum += h * clampf(1.0 - d / reach, 0.0, 1.0)
	return clampf(sum / 5.0, 0.0, 1.0)


func _update_hover() -> void:
	if world == null or grid == null:
		return
	hover = pick_cell(get_viewport().get_mouse_position())
	var valid := grid.in_bounds(hover)
	hover_mesh.visible = valid and in_mission()
	range_mesh.visible = false
	preview_supply = ""
	hose_preview.clear_line()
	if not valid:
		return
	var i := grid.idx(hover)
	hover_mesh.position = cell_to_world(hover) + Vector3(0, _tile_top(i) + 0.08, 0)
	var ok := true
	# With an engine selected: where it would park, and its deck-gun reach.
	if selected and is_instance_valid(selected) and selected.kind == MobileUnitScript.Kind.ENGINE:
		ok = grid.mat[i] != D.Mat.BUILDING and not grid.is_burning(hover) and not grid.lot_set.has(hover)
		var ecyl := range_mesh.mesh as CylinderMesh
		ecyl.top_radius = (D.ENGINE_RANGE + 0.5) * TILE
		ecyl.bottom_radius = ecyl.top_radius
		range_mesh.position = cell_to_world(hover) + Vector3(0, 0.05, 0)
		range_mesh.visible = ok
	hover_mesh.material_override = make_mat(Color(0.3, 1.0, 0.4) if ok else Color(1.0, 0.25, 0.2), true, 0.35)
