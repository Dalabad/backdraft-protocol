extends Node3D
## Backdraft Protocol prototype: mission controller, world view and input.

const D = preload("res://scripts/core/game_data.gd")
const Icons = preload("res://scripts/ui/icons.gd")
const FireGrid = preload("res://scripts/core/fire_grid.gd")
const HoseCrewScript = preload("res://scripts/units/hose_crew.gd")
const MobileUnitScript = preload("res://scripts/units/mobile_unit.gd")
const FireEngineScript = preload("res://scripts/units/fire_engine.gd")
const RescueCrewScript = preload("res://scripts/units/rescue_crew.gd")
const VictimScript = preload("res://scripts/units/victim.gd")
const HudScript = preload("res://scripts/ui/hud.gd")
const SprayFxScript = preload("res://scripts/fx/spray_fx.gd")
const UnitKit = preload("res://scripts/world/unit_kit.gd")
const WaterPointScript = preload("res://scripts/world/water_point.gd")
const AmbulanceScript = preload("res://scripts/units/ambulance.gd")
const CrewTransportScript = preload("res://scripts/units/crew_transport.gd")
const DaylightScript = preload("res://scripts/world/daylight.gd")
const FireStationScript = preload("res://scripts/world/fire_station.gd")
const AttackCrewScript = preload("res://scripts/units/attack_crew.gd")
const FireSoundScript = preload("res://scripts/fx/fire_sound.gd")
const AudioScript = preload("res://scripts/audio/audio.gd")
const HelicopterScript = preload("res://scripts/world/helicopter.gd")
const WreckScript = preload("res://scripts/world/wreck.gd")
const CarFireScript = preload("res://scripts/world/car_fire.gd")
const Autopilot = preload("res://scripts/core/autopilot.gd")
const SavesScript = preload("res://scripts/core/saves.gd")
const CareerScript = preload("res://scripts/core/career.gd")
const Districts = preload("res://scripts/core/districts.gd")
const SettingsScript = preload("res://scripts/core/settings.gd")
const DemoDirector = preload("res://scripts/core/demo_director.gd")
const TownBuilder = preload("res://scripts/world/town_builder.gd")
const FireVisuals = preload("res://scripts/fx/fire_visuals.gd")
const CameraInput = preload("res://scripts/core/camera_input.gd")
const StationManager = preload("res://scripts/core/station_manager.gd")
const IncidentDirector = preload("res://scripts/core/incident_director.gd")
const PracticeCoach = preload("res://scripts/core/practice_coach.gd")
const Tutorial = preload("res://scripts/core/tutorial.gd")
const TestMap = preload("res://scripts/core/test_map.gd")

const TILE := D.TILE_M
const SIM_TICK := 0.5
const SLOW_SCALE := 0.3
const FAST_SCALE := 4.0
## Building heights are whole storeys so the window rows always fit. Real scale: a
## storey is 3 m (1 u = 1.67 m; the building kit is made for this height).
const FLOOR_HEIGHT := 1.8
## Height of the heap a burnt-out building tile leaves (building kit "rubble").
const RUBBLE_TOP := 0.45

enum State { MENU, PLAYING, ENDED }

var tile_size := TILE
var state: int = State.MENU
var grid: FireGrid
var difficulty := 1
var easiest_difficulty := 1  # the easiest level this shift was played on: its best score counts there
var spare_losses := Vector2i.ZERO  # people, buildings: lowest fail limits after a change of difficulty (_apply_difficulty)
var money := 0.0
var mission_time := 0.0
## Real seconds played this shift: the same at any game speed, and still while paused. Endless
## stars and the minutes on the end card count in it. step() has no real time: there dt counts.
var play_time := 0.0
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
var cat_calls: Array = []   # cats up trees (cat_call.gd), until the child has walked off with the cat
var bin_fires: Array = []   # wheelie bins on fire (bin_fire.gd), until the burnt bin is gone
var grass_fires: Array = []  # lawns on fire (grass_fire.gd), until the burnt grass has grown back
var fallen_trees: Array = []  # trees fallen across a road (fallen_tree.gd), until the pieces are gone
var storm: Node3D = null  # the storm going on now (storm.gd), null in fair weather
var gas_leaks: Array = []  # houses smelling of gas (gas_leak.gd), until made safe or the fire after the bang is out
var floods: Array = []  # floods (flood.gd), until the water is pumped away and the pumps are packed up
var ambulances: Array = []
var transports: Array = []  # crew transport vans (CrewTransportScript)
var _parked_body := {}    # tile -> vehicles whose body (tail included) stands still there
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
const PRACTICE_STEPS := ["", "practice.step.tap_engine", "practice.step.tap_fire",
	"practice.step.getting_water", "practice.step.spraying",
	"practice.step.done"]
var practice_step := 0
## The debug test map (test_map.gd, opened from the debug modal) is a practice shift in a
## fixed town: every vehicle in its bay, houses burning for good, no alarms, no traffic.
var test_map := false
var practice_fire: Array = []      # the tiles of the guided fire
var practice_engine: Node3D = null
var district := "elm"
var home_town := "elm"  # the district of a save slot that has none yet (the tests play in another)
var city_seed := 1
var settings := SettingsScript.new()  # volumes, fullscreen, quality (settings.gd)
var saves := SavesScript.new()  # save slots and global settings (saves.gd)
var career := CareerScript.new()  # the active slot's stars (career.gd)
## Stars the last shift earned: goal ids (normal shift) or one "clock" per endless star.
var last_stars: Array[String] = []
## The city behind the main menu: an Easy shift run by the autopilot (alarms never stop),
## the camera drifting between the action. Never saves, never ends, takes no input.
var demo := false
var demo_dir := DemoDirector.new(self)  # demo_director.gd: autopilot and drifting camera
var town := TownBuilder.new(self)  # town_builder.gd: builds the town, runs power cuts
var fire_vis := FireVisuals.new(self)  # fire_visuals.gd: flames, glow, char, rubble
var view := CameraInput.new(self)  # camera_input.gd: camera, keys, mouse, touch, picking, orders
var station_mgr := StationManager.new(self)  # station_manager.gd: bank, bays, fleet, bay status, selection actions
var incident_dir := IncidentDirector.new(self)  # incident_director.gd: alarm schedule, outbreaks, crashes, car fires, flare-ups, caps
var tmap := TestMap.new(self)  # test_map.gd: the debug test map
var coach := PracticeCoach.new(self)  # practice_coach.gd: the guided practice shift
var tutorial := Tutorial.new(self)  # tutorial.gd: the interview onboarding (Help, Tutorial)
var tutorial_fire: Array = []  # tiles of the tutorial's current house fire
var street_lamps: Array = []  # OmniLight3D per lamp post
var lamp_roads := {}          # Vector2i road tile -> true: a street lamp stands at its kerb
## The menu city is for watching: its streams run a little stronger than a shift's, so its fires come and go.
const DEMO_SPRAY_MULT := 1.2   # stream strength there (about the pace of a real shift)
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
var par_time := 0.0  # clock star: win within this many seconds (grows during the shift: D.PAR_TIMES)
var last_fire_b := -1  # building of the last fire alarm (a flare-up never hits it next)
var open_calls := 0  # incidents going on at the last schedule check
var next_call_at := 0.0  # no alarm before this mission time (D.FIRST_CALL_WAIT, then D.CALL_PAUSE_MIN..MAX after a call ends)
var rng := RandomNumberGenerator.new()
var pause_rng := RandomNumberGenerator.new()  # call pauses only, so they never shift other random picks
var warn_cooldown := {}
## Tile -> mission_time it was put out: flare-ups only relight recent ones.
var out_at := {}

var camera: Camera3D
var cam_target := Vector3.ZERO
## View angle below the horizon, in degrees. -35.264 is true isometric; steeper
## (towards -90) looks more top-down, so buildings hide less of the streets behind them.
const CAM_PITCH := -35.264
const CAM_YAW := 45.0         # starting turn, in degrees: north-west is up, the station's doors face the viewer
const CAM_SIZE := 30.0       # starting zoom: metres of map visible top to bottom
const WINDOW_MIN_SIZE := Vector2i(1280, 720)
var cam_zoom := CAM_SIZE
var cam_distance := 80.0  # camera stands this far back from the view centre (see camera_input.gd apply_zoom)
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
var audio: Node  # audio.gd: every sound but the fire, mute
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
var site_markers: Node3D  # badges over the incidents without one of their own (site_markers.gd)
var pedestrians: Node3D  # people out walking (pedestrians.gd)
var traffic: Node3D      # ambient cars (traffic.gd)
var traffic_lights: Node3D  # signals.gd: every junction's kind, lights and signs
var farm_props: Node3D  # farm_props.gd: silo, hay, paddock
var street_props: Node3D  # street_props.gd: shops, bus stops, benches, letterboxes
var practice_yard: Node3D  # practice_yard.gd: crews drilling in front of the bays; the drill meter
var road_style := {}  # road_style.gd: look per road tile (city, suburb, old town) and lane arrows
var helicopter: Node3D = null  # helicopter.gd: the EMS helicopter while one is about
var heli_left := 0.0           # game seconds until the next one comes
var hospital_center := Vector3.ZERO
var bare_tiles := {}  # tiles kept free of grass tufts too (in front of the hospital's entrance)
var hospital_parked := {}  # hospital bay tile -> the ambulance model standing in it while none is out
var doors := {}  # building id -> [tile, face]
var hover_mesh: MeshInstance3D
var range_mesh: MeshInstance3D
var hose_preview: MeshInstance3D  # planned supply line while placing a hose crew
var preview_supply := ""          # info-panel text for the planned supply line
var visuals_dirty := true
var _mat_cache := {}
var _last_real_ms := 0
var _app_paused := false  # a tablet put the app in the background


## The loading screen (loading_screen.gd) while the game starts behind it, else null. The start then
## pauses between its steps so the screen keeps moving; without it everything runs in one go.
var loading: Node = null


## A step of the start is finished: `done` (0..1) of it all. Lets the loading screen draw a frame.
func start_step(done: float) -> void:
	if loading:
		await loading.step(done)


func _ready() -> void:
	preload("res://scripts/fx/cloud_fx.gd").init_globals()
	if "--perf-log" in OS.get_cmdline_args():
		add_child(preload("res://scripts/debug/perf_probe.gd").new())
	saves.setup(self)
	if debug_available() and not saves.unattended:  # not in tests and screenshot tools
		add_child(preload("res://scripts/debug/fps_label.gd").new())
	career.setup(saves)
	apply_looks()
	station_mgr.load_station()
	district = load_district()
	new_city_seed()
	_setup_input()
	_setup_scene()
	await start_step(0.1)
	audio = AudioScript.new()
	add_child(audio)
	audio.setup(self)
	await start_step(0.25)
	settings.setup(self)
	hud = HudScript.new()
	add_child(hud)
	await hud.setup(self)  # opens the menu, with the city behind it unless the loading screen is up
	if loading:
		await start_step(0.45)
		await start_mission(0, -1, true)
	if not manual_step:
		fire_sound = FireSoundScript.new()
		fire_sound.bus = AudioScript.BUS
		add_child(fire_sound)
	_last_real_ms = Time.get_ticks_msec()
	if loading:
		loading.game_ready()


## The app may never run again after any of these: the play time goes into the save now.
func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED:
			_app_paused = true
			saves.save_play_time()
		NOTIFICATION_APPLICATION_RESUMED:
			_app_paused = false
		NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_EXIT_TREE:
			saves.save_play_time()


# ---------------------------------------------------------------- setup

func _setup_input() -> void:
	var binds := {
		"cam_left": [KEY_A, KEY_LEFT], "cam_right": [KEY_D, KEY_RIGHT],
		"cam_up": [KEY_W, KEY_UP], "cam_down": [KEY_S, KEY_DOWN],
		# Zoom: the US = and - keys, the German + and - keys (US ] and /), and the keypad.
		"zoom_in": [KEY_EQUAL, KEY_BRACKETRIGHT, KEY_KP_ADD], "zoom_out": [KEY_MINUS, KEY_SLASH, KEY_KP_SUBTRACT],
		"bay_1": [KEY_1, KEY_KP_1], "bay_2": [KEY_2, KEY_KP_2], "bay_3": [KEY_3, KEY_KP_3], "bay_4": [KEY_4, KEY_KP_4], "bay_5": [KEY_5, KEY_KP_5],
		# Bays 6-10 (the test map has up to ten): keys 6 7 8 9 and 0, and the same on the keypad.
		"bay_6": [KEY_6, KEY_KP_6], "bay_7": [KEY_7, KEY_KP_7], "bay_8": [KEY_8, KEY_KP_8], "bay_9": [KEY_9, KEY_KP_9], "bay_10": [KEY_0, KEY_KP_0],
		"slowmo": [KEY_SPACE], "fast_forward": [KEY_F], "pause": [KEY_P], "cancel": [KEY_ESCAPE],
		"help": [KEY_F1], "info": [KEY_I], "agent": [KEY_C], "role": [KEY_T], "log": [KEY_L], "return_unit": [KEY_R],
		"next_vehicle": [KEY_TAB],  # with Shift: the one before
		"mute": [KEY_M], "debug": [KEY_F12],
		# Ladder truck on Normal and harder: legs down / pack up, crew into the basket.
		"ladder_legs": [KEY_G], "ladder_board": [KEY_B],
		"pump": [KEY_E],  # horse carriage: a stroke of the hand pump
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
var clouds: Node3D  # cloud_fx.gd: cloud shadows and the cloud layer; null in tests


func _setup_scene() -> void:
	daylight = DaylightScript.new()
	add_child(daylight)
	daylight.setup()
	daylight.update(light_time())
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam_zoom = CAM_SIZE
	view.apply_zoom()
	get_viewport().size_changed.connect(view.apply_zoom)
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_min_size(WINDOW_MIN_SIZE)
	camera.far = 300.0
	camera.rotation = Vector3(deg_to_rad(CAM_PITCH), deg_to_rad(CAM_YAW), 0)
	add_child(camera)
	camera.current = true
	cam_target = Vector3(map_size().x * 0.5, 0, map_size().y * 0.5)
	view.update_camera()


## The size of the map in metres (before the first shift: the square town's).
func map_size() -> Vector2:
	return (Vector2(grid.w, grid.h) if grid else Vector2(FireGrid.MAP[0].length(), FireGrid.MAP.size())) * TILE


## Centre the view on a world position (fire indicator clicks).
func focus_camera(p: Vector3) -> void:
	view.focus_camera(p)


func _unhandled_input(event: InputEvent) -> void:
	if tutorial.note_input(event):
		get_viewport().set_input_as_handled()
		return
	view.handle(event)


## Touch: one tap does what a left- or right-click does (camera_input.gd).
func tap(screen: Vector2) -> void:
	view.tap(screen)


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
	coach.end_practice()
	_clear_mission()
	grid = null
	demo = false
	state = State.MENU
	if audio:
		audio.set_shift_over(false)


## Main menu: the city runs on behind it (tests and fx-off runs get the empty menu).
func enter_menu() -> void:
	coach.end_practice()
	if manual_step or not fx_enabled or loading:  # (_ready builds the city step by step then)
		set_menu_state()
	else:
		start_demo()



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
	return saves.difficulty_of(saves.get_value("settings", "difficulty", 1))


## The Settings card may change the difficulty: in a shift of the player's own save, or in the menu
## with a save in the active slot. Practice, tutorial and test map are always Easy.
func can_change_difficulty() -> bool:
	return not practice if in_mission() else saves.slot_used(saves.active)


## The active save's difficulty (the menu city always runs on Easy, whatever is saved).
func picked_difficulty() -> int:
	return difficulty if in_mission() else load_difficulty()


## Difficulty picked on the Settings card: saved in the active slot. A running shift goes on with it at once.
func change_difficulty(k: int) -> void:
	if not can_change_difficulty():
		return
	set_difficulty(k)
	if in_mission():
		_apply_difficulty()
	elif demo:
		difficulty = 0


## Bring what a shift took from its difficulty when it started up to date. Fires over a smaller cap keep
## burning but stop spreading. Losses already at a lower limit do not end the shift: the next one does.
func _apply_difficulty() -> void:
	easiest_difficulty = mini(easiest_difficulty, difficulty)
	spare_losses = Vector2i(victims_lost + 1, buildings_lost + 1)
	grid.spread_mult = float(D.DIFFICULTY[difficulty].spread)
	incident_dir.refresh_fire_cap()
	for t in transports:
		if is_instance_valid(t) and t.job != null:
			t.job.difficulty_changed()


## People and buildings that may be lost before the shift fails.
func loss_limits() -> Vector2i:
	var cfg: Dictionary = D.DIFFICULTY[difficulty]
	return Vector2i(int(cfg.max_victims_lost), int(cfg.max_buildings_lost)).max(spare_losses)


func set_district(id: String, save := true) -> void:
	district = Districts.info(id).id
	if save:
		saves.set_value("settings", "district", district)


func load_district() -> String:
	return slot_district(saves.active)


## The district slot k starts its shifts in (any slot: a town is open for all slots or for none).
func slot_district(k: int) -> String:
	var saved := str(saves.get_slot_value(k, "settings", "district", ""))
	if saved.is_empty():
		return home_town
	var id: String = Districts.info(saved).id
	return "elm" if station_mgr.district_lock(id) > 0 else id  # (a locked town falls back to Elm Park)


func new_city_seed() -> void:
	city_seed = randi_range(1, 99999)


func load_time_of_day() -> int:
	return clampi(int(saves.get_value("settings", "time_of_day", 0)), 0, D.TIME_OF_DAY.size() - 1)


func start_mission(diff: int, seed_value := -1, demo_run := false) -> void:
	_clear_mission()
	practice_step = 0  # the practice guide only runs from coach.start_practice
	practice_fire.clear()
	demo = demo_run
	if demo:
		diff = 0  # the menu city is always an Easy shift
	demo_dir.reset()
	difficulty = diff
	easiest_difficulty = diff
	spare_losses = Vector2i.ZERO
	var cfg: Dictionary = D.DIFFICULTY[diff]
	if seed_value < 0:
		seed_value = randi()
	rng.seed = seed_value
	pause_rng.seed = seed_value
	grid = FireGrid.new()
	grid.map = TestMap.layout() if test_map else Districts.layout(district, city_seed)
	grid.electric = incident_on("electric")
	grid.setup(seed_value, cfg.spread)
	grid.max_burning = int(cfg.max_tiles)  # raised by built bays in incident_director.gd refresh_fire_cap()
	money = bank
	mission_time = 0.0
	play_time = 0.0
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
	# A cat alarm only comes once Incidents node 1 is bought, a bin fire once node 2 is, a fallen tree
	# once node 3 is, a grass fire once node 4 is, a gas leak once node 5 is, a flood once node 9 is, a storm
	# once node 10 is.
	schedule = D.SCHEDULE.duplicate(true).filter(func(ev): return (ev.kind != "cat" or incident_on("cat")) \
		and (ev.kind != "bin" or incident_on("bin")) and (ev.kind != "fallen" or incident_on("fallen")) \
		and (ev.kind != "grass" or incident_on("grass")) and (ev.kind != "gas" or (incident_on("gas") and not demo)) \
		and (ev.kind != "flood" or (incident_on("flood") and not demo)) and (ev.kind != "storm" or incident_on("storm")))
	alarms_run = 0
	endless_wave = 0
	incident_dir.extend_endless()
	alarm_waiting = false
	open_calls = 0
	next_call_at = 0.0
	last_fire_b = -1
	par_time = 0.0
	daylight.update(light_time())
	await town.build()
	station_mgr.roll_in_vehicles()
	state = State.PLAYING
	hud.clear_callouts()
	apply_label_layer()
	audio.set_shift_over(false)
	if demo:
		demo_dir.begin()
		visuals_dirty = true
		return
	hud.show_game()
	view.frame_station()
	if practice:
		visuals_dirty = true
		return  # practice_coach.gd practice_opening sets the scene; the alarms wait for the guide
	next_call_at = D.FIRST_CALL_WAIT
	visuals_dirty = true


func _clear_mission() -> void:
	saves.save_play_time()  # the shift is left: for the menu, or for the next one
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
	cat_calls.clear()  # their nodes go with the world
	bin_fires.clear()
	fallen_trees.clear()
	grass_fires.clear()
	gas_leaks.clear()  # their nodes go with the world
	floods.clear()
	storm = null  # its node goes with the world
	ambulances.clear()
	hospital_parked.clear()  # their nodes go with the world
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



## Incidents tree: kind id ("cat", "bin", "fallen", "grass", "gas", "electric", "car_fire", "fuel_leak", "flood", "storm") happens
## in this save.
## The menu's demo city shows everything.
func incident_on(id: String) -> bool:
	return demo or test_map or career.has(id) or (tutorial.active and id in Tutorial.INCIDENTS)


## The station style this save builds (today's until Station styles is bought).
func station_style() -> String:
	return "today" if demo else career.style_built()


## Dress every crew in this save's uniform (after a slot loads or a new pick). The menu's
## demo city shows it too, so a pick on the Looks page shows at once.
func apply_looks() -> void:
	UnitKit.set_uniform(career.uniform_worn())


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


## The player calls it a day. Endless: scored like a finished shift. Any other shift
## (normal, practice, test map) has no result to show early: straight back to the menu.
func end_shift() -> void:
	if state != State.PLAYING or demo:
		return
	if endless and not test_map:
		_end_mission(true, "Shift ended. %d alarms answered." % alarms_run)
		return
	hud.show_menu()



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
	if rescued:  # not for everyone who walks out alone: at a house fire that is a fanfare every few seconds
		audio.play_at("saved", v.global_position, -4.0)
	var reward := D.MONEY_RESCUE if rescued else D.MONEY_ESCAPE
	money += reward
	callout(tr("radio.victim_safe") % [tr("radio.victim_safe.crew") if rescued else tr("radio.victim_safe.civilian"), D.num(int(reward))], "saved", null, v.position)
	victims.erase(v)
	v.queue_free()


## A rescue crew put victim v down at the kerb: the hospital sends an ambulance.
func on_victim_out(v: Node3D, at := Vector2i(-1, -1)) -> void:
	# The crew's own kerb tile (the stretcher can hang over the next tile, maybe a junction), or
	# the road tile `at` the caller set them down beside.
	var by = v.carried_by
	var c: Vector2i = at if at.x >= 0 else (by.cell if by != null and is_instance_valid(by) else world_to_cell(v.position))
	var spot := kerb_place(c, v)
	v.put_down(spot.cell, spot.at, spot.yaw)
	var a := AmbulanceScript.new()
	world.add_child(a)
	a.dispatch(self, hospital_bay(), v)
	ambulances.append(a)
	refresh_hospital_parking()
	callout(tr("radio.victim_out_ambulance"), "ambulance", null, v.position)


## Hitboxes: every crew, engine and ambulance takes up its tile and the tile it is
## stepping into, a long vehicle also the tiles its tail covers (mobile_unit.trail);
## no other unit moves in there. The station and hospital lots are exempt (garages).
func tile_taken(c: Vector2i, who: Node) -> bool:
	if grid.closed_to(c, who != null and not who.drives()):
		# A wreck: only a rescue crew gets onto it, at the end of its walk (the victim inside).
		return who == null or who.drives() or not who.enters_scenes() or who.path.size() != 1 or who.path[0] != c
	if grid.lot_set.has(c):
		return false
	var others: Array = crews + units + ambulances + transports
	if traffic:
		others += traffic.cars
	for n in others:
		if n == who or not is_instance_valid(n) or n.is_queued_for_deletion():
			continue
		if not n.in_traffic() and not (n.yielding and who != null and _waits_behind_yielding(who)):
			continue
		# People on foot only meet a vehicle's own tile (they pass its tail on the sidewalk).
		var here: bool = n.covers(c) if who == null or who.drives() else n.cell == c
		if here or (n.stepping_to == c and not n.path.is_empty()):
			return true
	return false


## A vehicle pulled over for beacons leaves room only for the one it lets by: others driving without
## beacons stay behind it. (Those pulled over too don't count, or two of them could wait for each other.)
func _waits_behind_yielding(who: Node) -> bool:
	return who.drives() and not who.yielding and not is_lit(who)


## May `who` step into `next` this frame? A vehicle goes round one standing on its route ahead of time.
## Blocked units wait, re-route around the unit in the way after BLOCK_REPLAN_TIME, and as the last
## resort squeeze past (after _patience).
func traffic_gate(who: Node, next: Vector2i, delta: float) -> bool:
	if who.stepping_to == next:
		return true
	# Never park on top of another vehicle: the last step waits while one stands there,
	# and after a while the vehicle looks for another spot. (On the way home it does not park there: it backs
	# into its bay from there.)
	if who.drives() and who.path.size() == 1 and not grid.lot_set.has(next) and not _goes_home(who) \
			and vehicle_parked_at(next, who, true):
		var waited: float = who.blocked_for
		who.blocked_for += delta
		if who.has_method("repick_stop") and int(waited / D.BLOCK_REPLAN_TIME) != int(who.blocked_for / D.BLOCK_REPLAN_TIME):
			who.repick_stop()
			if who.path.size() != 1 or who.path[0] != next:
				who.blocked_for = 0.0
				return false
		if who.blocked_for < D.BLOCK_QUEUE_TIME:
			return false  # (longer than that: nobody is going to make room, it stops there after all)
	if _moves_stop(who, next) or _goes_round(who) or _waits_for_gap(who, delta):
		return false
	# Beacons on: the empty road is theirs. Whoever has no beacons does not step into a tile a vehicle
	# with beacons is about to enter. Two vehicles with beacons (from different sides) keep to the
	# usual rules.
	var claimed: bool = not is_lit(who) and who.blocked_for < D.LIT_QUEUE_TIME and (_lit_claims(next, who) or _against_claims(next, who))
	if (not tile_taken(next, who) and not _tail_blocked(who, next) and not claimed) \
			or (not claimed and who.blocked_for >= _patience(who, next) and may_squeeze(who, next)):
		if who.blocked_for > 0.0 and who.drives():
			for n in _in_way(who, next):
				n.blocked_for = 0.0  # one at a time: whoever waits for `who` lets it get by first
		who.stepping_to = next
		if who.path.size() == 1:
			who.stop_repicks = 0
		_hold_tail(who, next)
		who.blocked_for = 0.0
		return true
	var before: float = who.blocked_for
	who.blocked_for += delta
	var longer: int = -1  # how many tiles more a way round may take now (-1: no look for one)
	if before < D.BLOCK_REPLAN_TIME and who.blocked_for >= D.BLOCK_REPLAN_TIME:
		longer = D.BLOCK_DETOUR_MAX
	elif before < D.BLOCK_DETOUR_TIME and who.blocked_for >= D.BLOCK_DETOUR_TIME and who.kind != MobileUnitScript.Kind.CAR:
		longer = D.ROUND_DETOUR_MAX
	if longer >= 0:
		# (A vehicle on its way home ends across the road from its bay to back in, which a plain detour
		# would lose: it plans its way home anew, and only if waiting would not help.)
		if who.drives() and who.backing == 0 and who.trail.has(next) and _take_way_round(who, standing_tiles(who)):
			pass  # no room to turn round on the spot: on ahead and round the block instead
		elif not who.homing():
			_route_around(who, longer)
		elif who.backing == 0:
			_home_another_way(who, next)
	return false


## `who` is on its way home: to the station, or an ambulance to its hospital bay.
func _goes_home(who: Node) -> bool:
	return who.get("returning") == true or who.homing()


## Seconds `who` waits for whatever holds `next` before it squeezes past. A vehicle that stands there
## is not going to move, nor one that waits for `who` itself; behind one that is driving on `who` queues
## (unless they stand on the same tile already: the sooner they part the better).
func _patience(who: Node, next: Vector2i) -> float:
	if not who.drives():
		return D.BLOCK_SQUEEZE_TIME
	if who.blocked_for < D.LIT_PASS_TIME:
		return INF  # too early in any case
	var lit := is_lit(who)
	var all_dark := lit
	var mutual := false
	# Free ahead, held up only by someone where its tail will lie: if they wait for each other, `who` is
	# the one that can go without touching the other (its tail follows it round, see _steer_model).
	var free_ahead: bool = not who.trail.has(next)
	for n in _in_way(who, next):
		if _waits_for(n, who):
			mutual = true
		elif n.kind != MobileUnitScript.Kind.CAR and not n.path.is_empty() \
				and not who.body_tiles().any(func(t: Vector2i) -> bool: return n.covers(t)):
			return D.LIT_QUEUE_TIME if lit else D.BLOCK_QUEUE_TIME
		if n.kind == MobileUnitScript.Kind.CAR or is_lit(n):
			all_dark = false
		if n.covers(next) or n.stepping_to == next:
			free_ahead = false
	return D.LIT_PASS_TIME if mutual and (all_dark or free_ahead) else D.BLOCK_SQUEEZE_TIME


## The vehicles that keep `who` from driving onto `next`: on that tile (see tile_taken) or where its
## tail comes to lie (see _tail_blocked).
func _in_way(who: Node, next: Vector2i) -> Array:
	var tail := _tail_tiles(who, next)
	var behind_yielding := _waits_behind_yielding(who)
	return (units + ambulances + transports + (traffic.cars if traffic else [])).filter(func(n) -> bool:
		if n == who or not is_instance_valid(n) or n.is_queued_for_deletion() or not n.alive or not n.drives():
			return false
		if (n.in_traffic() or (n.yielding and behind_yielding)) and not grid.lot_set.has(next) \
				and (n.covers(next) or (n.stepping_to == next and not n.path.is_empty())):
			return true
		return _on_tail(n, tail))


## Vehicle `n` is held up, directly or through others, by `who`: neither would ever move by waiting.
func _waits_for(n: Node, who: Node) -> bool:
	var seen := {n: true}
	var todo: Array = [n]
	while not todo.is_empty():
		var m: Node = todo.pop_back()
		if m.path.is_empty() or m.blocked_for <= 0.0:
			continue
		if not is_lit(m) and is_lit(who) and _claims(who, m.path[0], m):
			return true
		for b in _in_way(m, m.path[0]):
			if b == who:
				return true
			if not seen.has(b):
				seen[b] = true
				todo.append(b)
	return false


var _standing := {}  # tile -> fire service vehicles and ambulances standing on it (see standing_on)
var _standing_frame := -1  # the step it was filled in
var _standing_time := -1.0


## The fire service vehicles and ambulances other than `who` that stand still on road tile c, looked up
## once per step. With `holding`, only those that take up the lane: a carrier parked at the kerb
## leaves room to drive past it.
func standing_on(c: Vector2i, who: Node, holding := false) -> Array:
	if _standing_frame != Engine.get_process_frames() or _standing_time != mission_time:
		_standing_frame = Engine.get_process_frames()
		_standing_time = mission_time
		_standing.clear()
		for n in units + ambulances + transports:
			if not is_instance_valid(n) or n.is_queued_for_deletion() or not n.alive or not n.drives() \
					or not n.path.is_empty() or n.backing > 0 or n.at_home:
				continue
			for t in n.body_tiles():
				if not grid.lot_set.has(t):
					if not _standing.has(t):
						_standing[t] = []
					_standing[t].append(n)
	if not _standing.has(c):
		return []
	return _standing[c].filter(func(n) -> bool:
		return n != who and is_instance_valid(n) and n.path.is_empty() and (n.in_traffic() or not holding))


## A vehicle standing on one of the next D.ROUND_LOOK tiles of `who`'s route is not going to clear it:
## `who` takes another way round it, by the oncoming lane or by other streets. Tried once per tile found
## taken. True once it has a new route.
func _goes_round(who: Node) -> bool:
	if not who.drives() or not who.can_squeeze() or who.backing > 0:
		return false
	var hit := Vector2i(-1, -1)
	for k in mini(D.ROUND_LOOK, who.path.size() - 1):
		if not standing_on(who.path[k], who, true).is_empty():
			hit = who.path[k]
			break
	if hit == who.round_tried:
		return false
	who.round_tried = hit
	if hit.x < 0:
		return false
	return _take_way_round(who, standing_tiles(who), 2 if D.trail_tiles(who.body_length()) > 1 else 1)


## The next stretch of `who`'s route that runs against the traffic, from the tile where it enters the oncoming
## lane to the last one in it, if that begins within its next three steps; else [].
func _oncoming_stretch(who: Node) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var last := -1
	for k in who.path.size():
		var from: Vector2i = who.path[k - 1] if k > 0 else who.cell
		var c: Vector2i = who.path[k]
		if grid.is_street(c) and grid.wrong_lane(c, c - from):
			if last < 0 and k > 3:
				break
			last = k
		elif (last < 0 and k > 3) or (last >= 0 and not grid.is_junction(c)):
			break
	if last >= 0:
		for k in range(0, last + 1):
			var after: Vector2i = who.path[k + 1] if k < last else who.path[k]
			if not out.is_empty() or k == last or grid.wrong_lane(after, after - who.path[k]):
				out.append(who.path[k])
	return out


var _pulled_out: Array = []  # vehicles that have set out on a stretch against the traffic (their `against`)


## `who` (beacons off, or a tow truck: nobody pulls over for it) is about to drive into the oncoming lane
## while somebody comes towards it there: it waits in its own lane, or before the junction, until that
## stretch is free. Once it has set out, the others keep off the stretch (_against_claims).
func _waits_for_gap(who: Node, delta: float) -> bool:
	var is_car: bool = who.kind == MobileUnitScript.Kind.CAR
	if not who.drives() or who.backing > 0 or (not who.service if is_car else is_lit(who)) \
			or grid.wrong_lane(who.cell, who.path[0] - who.cell):
		return false
	var stretch := _oncoming_stretch(who)
	if stretch.is_empty():
		if not who.against.is_empty():
			who.against.clear()  # done with the last one
			_pulled_out.erase(who)
		return false
	if who.against.has(stretch.back()):
		return false  # it has set out on this one
	var coming := false
	for n in units + ambulances + transports + (traffic.cars if traffic else []):
		if n == who or not is_instance_valid(n) or not n.alive or not n.drives() or not n.in_traffic() or n.path.is_empty():
			continue
		if (stretch.any(func(t: Vector2i) -> bool: return n.covers(t)) \
				or n.path.slice(0, D.ONCOMING_LOOK).any(func(t: Vector2i) -> bool: return stretch.has(t))) \
				and not _waits_for(n, who):
			coming = true
			break
	if coming and who.blocked_for < D.ONCOMING_WAIT:
		who.blocked_for += delta
		if who.blocked_for < D.ONCOMING_WAIT:
			return true
		var off := standing_tiles(who)
		for t in stretch:
			off[t] = true
		if _take_way_round(who, off):
			who.blocked_for = 0.0
			return true
	who.against = stretch
	_pulled_out = _pulled_out.filter(func(n) -> bool: return is_instance_valid(n) and n != who)
	_pulled_out.append(who)
	return false


## A vehicle without beacons other than `who` drives through road tile c against the traffic (_waits_for_gap).
## Not while `who` stands in its way itself: driving on is how it clears the road.
func _against_claims(c: Vector2i, who: Node) -> bool:
	for n in _pulled_out:
		if not is_instance_valid(n) or n == who or not n.alive or not n.against.has(c) or not n.path.has(c):
			continue
		if not n.against.any(func(t: Vector2i) -> bool: return n.path.has(t) and who.covers(t)):
			return true
	return false


## Every road tile (as keys) a vehicle standing still holds, except the end of `who`'s own route.
func standing_tiles(who: Node) -> Dictionary:
	var off := {}
	standing_on(who.cell, who)  # brings _standing up to date
	for t: Vector2i in _standing:
		if not standing_on(t, who, true).is_empty():
			off[t] = true
	if not who.path.is_empty():
		off.erase(who.path.back())
	return off


## `who` drives on by the shortest route that keeps off the tiles in `off`, if there is one that is not much
## longer. If that costs hardly more (D.ROUND_SPARE_MAX), it leaves up to `spare` tiles free at both ends of
## whoever stands there, or at least at the far end: room to pull out and back in.
## Never back over the road under its own body: turning round on the spot it would sweep both lanes.
func _take_way_round(who: Node, off: Dictionary, spare := 0) -> bool:
	var rooms: Array[Vector2i] = [Vector2i.ZERO]  # tiles left free behind and ahead of it
	if spare > 0:
		rooms = [Vector2i(spare, spare), Vector2i(0, spare), Vector2i.ZERO]
	if spare > 1:
		rooms.insert(2, Vector2i.ONE)
	var p: Array[Vector2i] = []
	for room in rooms:
		var wide := off.duplicate()
		for t: Vector2i in off:
			for s in range(-room.x, room.y + 1):
				wide[t + grid.lane_dir(t) * s] = true
		var q := _way_keeping_off(who, wide)
		if not q.is_empty() and (p.is_empty() or q.size() + D.ROUND_SPARE_MAX < p.size()):
			p = q
		if not p.is_empty() and p.size() <= who.path.size() + D.ROUND_SPARE_MAX * 2:
			break  # just past it by the other lane: no way is shorter
	# Turning off beside whoever stands there, its tail would swing into them: rather by other streets.
	var clear := off.duplicate()
	var q := p
	for k in 5:  # (at most the length of a vehicle: each time it may turn off a tile further on)
		var beside := _turns_beside(q, off)
		if beside.is_empty():
			if not q.is_empty() and q.size() <= who.path.size() + D.ROUND_DETOUR_MAX:
				p = q
			break
		clear.merge(beside)
		q = _way_keeping_off(who, clear)
	# No other street: over the grass or a field path, a tile away from whoever stands there if it can be. A
	# long vehicle curves there, and its tail swings.
	var verge := _verge(off)
	if p.any(func(c: Vector2i) -> bool: return verge.has(c)):
		verge.merge(off)
		q = _way_keeping_off(who, verge)
		if not q.is_empty() and q.size() <= who.path.size() + D.ROUND_DETOUR_MAX and _turns_beside(q, off).is_empty():
			p = q
	if p.is_empty() or p.size() > who.path.size() + D.ROUND_DETOUR_MAX:
		return false
	who.path = p
	who.goal = p.back()
	return true


## The tiles round those in `off` that are grass or a field path: {tile: true}.
func _verge(off: Dictionary) -> Dictionary:
	var out := {}
	for t: Vector2i in off:
		for y in range(-1, 2):
			for x in range(-1, 2):
				var n := t + Vector2i(x, y)
				if not off.has(n) and (not grid.is_street(n) or grid.track_set.has(n)):
					out[n] = true
	return out


## The tiles of route p on which it turns away from a tile in `off` right beside it: {tile: true}.
func _turns_beside(p: Array[Vector2i], off: Dictionary) -> Dictionary:
	var out := {}
	for k in range(1, p.size() - 1):
		var into: Vector2i = p[k + 1] - p[k]
		if into != p[k] - p[k - 1] and off.has(p[k] - into):
			out[p[k]] = true
	return out


## The route of _take_way_round for the tiles in `off`.
func _way_keeping_off(who: Node, off: Dictionary) -> Array[Vector2i]:
	var tiles := off.duplicate()
	tiles.erase(who.cell)
	for t in who.trail:
		tiles[t] = true
	tiles.erase(who.path.back())
	return who.route_round(tiles)


## On its way home and blocked by a vehicle that waits for `who` in turn: another way home, if any.
func _home_another_way(who: Node, next: Vector2i) -> void:
	var off := {}
	for n in _in_way(who, next):
		if _waits_for(n, who):
			for t in n.body_tiles():
				off[t] = true
	if off.is_empty():
		return
	off.merge(standing_tiles(who))
	_take_way_round(who, off)


## `who` is about to take the last step of its route and would come to stand with its body over a
## vehicle or car standing there: it picks another spot (at most D.STOP_REPICKS times in a row,
## then it stops there after all). True once it has a new route.
func _moves_stop(who: Node, next: Vector2i) -> bool:
	if not who.drives() or who.path.size() != 1 or grid.lot_set.has(next) or _goes_home(who) \
			or not who.has_method("repick_stop"):
		return false
	if who.stop_repicks < D.STOP_REPICKS and vehicle_claims(next, who, claimed_tiles(who, true)):
		who.stop_repicks += 1
		who.repick_stop()
		if who.path.size() != 1 or who.path[0] != next:
			return true
		who.stop_repicks = D.STOP_REPICKS  # nothing better around: no more searching for this stop
	return false


## A fire service vehicle (or tow truck) with its beacons on.
func is_lit(n: Node) -> bool:
	var lb = n.get("light_bar")
	return lb != null and lb.active


## A vehicle with beacons on, other than `who`, drives onto road tile c within its next
## D.LIT_CLAIM_STEPS steps.
func _lit_claims(c: Vector2i, who: Node) -> bool:
	for n in units + ambulances + transports + (traffic.cars if traffic else []):
		if n == who or not is_instance_valid(n) or not n.alive or not n.drives() or not n.in_traffic() or not is_lit(n):
			continue
		if _claims(n, c, who):
			return true
	return false


## Vehicle `n` with beacons on keeps `who` off road tile c (see _lit_claims). Not while `who` stands in
## its way itself: driving on is how it clears the road. Nor while `n` is held up: it is not coming yet,
## and those it waits for may need that tile. (One that stands on c holds it: tile_taken.)
func _claims(n: Node, c: Vector2i, who: Node) -> bool:
	if n.blocked_for > D.BLOCK_REPLAN_TIME:
		return false
	var ahead: Array[Vector2i] = n.path.slice(0, D.LIT_CLAIM_STEPS)
	return ahead.has(c) and not ahead.any(func(t: Vector2i) -> bool: return who.covers(t))


## Turning or pulling out into `next`, `who` ends up pointing down the new way with its
## body straight behind it (reversing: its tail leads, past `next`): it waits while a
## vehicle (driving or queueing, not parked) has its head or tail on a tile that body would cover.
func _tail_blocked(who: Node, next: Vector2i) -> bool:
	var tail := _tail_tiles(who, next)
	if tail.is_empty():
		return false
	for n in units + ambulances + transports + (traffic.cars if traffic else []):
		if n != who and is_instance_valid(n) and n.alive and n.drives() and _on_tail(n, tail):
			return true
	return false


## Vehicle `n` (a city car: unless parked) has its head or tail on one of the tiles `tail`.
func _on_tail(n: Node, tail: Array[Vector2i]) -> bool:
	if n.kind == MobileUnitScript.Kind.CAR and (n.done or n.st == n.St.PARKED):
		return false
	return tail.any(func(t: Vector2i) -> bool: return n.cell == t or n.stepping_to == t or n.trail.has(t))


## The tiles _tail_blocked looks at: those the body of `who` covers once it is on `next`, apart from
## the ones it stands on already. Turning round on the spot, also those beside it that it sweeps.
func _tail_tiles(who: Node, next: Vector2i) -> Array[Vector2i]:
	var tiles: Array[Vector2i] = []
	if not who.drives():
		return tiles
	var h: Vector2i = next - who.cell
	if absi(h.x) + absi(h.y) != 1:
		return tiles
	if who.backing > 0:
		tiles = who.reverse_tail(next, h)  # reversing: the tail goes first
	else:
		if who.path.size() > 1 and who.path[0] == next:
			h = who.path[1] - next  # turning on `next`: the body ends up behind it along the way out
		for k in D.trail_tiles(who.body_length()):
			tiles.append(next - h * (k + 1))
		if who.trail.has(next) and grid.is_street(who.cell):
			for t in who.body_tiles():
				for s in [1, -1]:
					var beside: Vector2i = t + Vector2i(-h.y, h.x) * s
					if grid.in_bounds(beside) and grid.is_street(beside):
						tiles.append(beside)
	var in_lot := _turns_in_lot(who, next)
	return tiles.filter(func(t: Vector2i) -> bool:
		if in_lot and not grid.park_set.has(t):
			return false  # turning within a parking lot: the body stays in the lot
		return t != who.cell and not who.trail.has(t) and grid.in_bounds(t))


## `who` has just committed to turning onto `next`: its tail tiles down the way out are
## held from now on (so nobody slips in behind while it is still on its way round).
## Reversing onto `next`, the tiles its leading tail backs into are held the same way.
func _hold_tail(who: Node, next: Vector2i) -> void:
	if not who.drives():
		return
	if who.backing > 0 and absi(next.x - who.cell.x) + absi(next.y - who.cell.y) == 1:
		for t in who.reverse_tail(next, next - who.cell):  # reversing: the tail goes first
			if not who.trail.has(t):
				who.trail.append(t)
		return
	if who.path.size() < 2 or who.path[0] != next:
		return
	var h: Vector2i = who.path[1] - next
	if h == next - who.cell:
		return  # straight on: the trail follows as it drives
	for k in D.trail_tiles(who.body_length()):
		var t: Vector2i = next - h * (k + 1)
		if t == who.cell or not grid.in_bounds(t) or not grid.is_street(t) \
				or (_turns_in_lot(who, next) and not grid.park_set.has(t)):
			break
		if not who.trail.has(t):
			who.trail.append(t)


## `who` drives forwards from one parking lot tile to the next (along the aisle, into a
## spot): its body stays in the lot, so a turn there never holds the road in front of it.
func _turns_in_lot(who: Node, next: Vector2i) -> bool:
	return who.backing == 0 and grid.park_set.has(who.cell) and grid.park_set.has(next)


## After waiting, `who` may push past whatever holds `next`. Ambient cars never do, and
## a fire service vehicle with its beacons off queues behind cars like everyone else,
## unless the car is waiting for it in turn, is stuck itself (not at a red light: that is no hold-up in
## traffic) for D.LIT_QUEUE_TIME, or has not moved for D.BLOCK_QUEUE_TIME.
func may_squeeze(who: Node, next: Vector2i) -> bool:
	if not who.can_squeeze() or grid.closed_to(next, not who.drives()):
		return false
	var lb = who.get("light_bar")
	if lb != null and not lb.active and traffic and traffic.car_blocks(next) and not traffic.car_head_on(next, who.cell) \
			and who.blocked_for < D.BLOCK_QUEUE_TIME \
			and not _in_way(who, next).any(func(n) -> bool:
				return _waits_for(n, who) or (n.blocked_for > 0.0 and who.blocked_for >= D.LIT_QUEUE_TIME)):
		return false
	return true


## Something to deal with (fire) within D.INCIDENT_RADIUS tiles of c. `wet_only`: only what a vehicle may
## need its water for (fire, crashes and gas leaks, which can catch fire), not cats, fallen trees or floods.
## `to_do`: not a crash that only waits for its tow truck.
func incident_near(c: Vector2i, wet_only := false, to_do := false) -> bool:
	var r: int = D.INCIDENT_RADIUS
	for y in range(maxi(c.y - r, 0), mini(c.y + r + 1, grid.h)):
		for x in range(maxi(c.x - r, 0), mini(c.x + r + 1, grid.w)):
			if grid.intensity[y * grid.w + x] > 0.0:
				return true
	for w in accidents:
		if to_do and w.st != w.St.ACTIVE:
			continue
		for t in w.tiles + w.spills:
			if maxi(absi(t.x - c.x), absi(t.y - c.y)) <= r:
				return true
	for f in gas_leaks:
		if f.open() and f.house.any(func(h): return maxi(absi(h.x - c.x), absi(h.y - c.y)) <= r):
			return true
	if wet_only:
		return false
	for k in cat_calls:
		if k.open() and maxi(absi(k.tile.x - c.x), absi(k.tile.y - c.y)) <= r:
			return true
	for f in fallen_trees:
		if f.open() and maxi(absi(f.tile.x - c.x), absi(f.tile.y - c.y)) <= r:
			return true
	for f in floods:
		if f.open() and f.dist_to_water(c) <= r:
			return true
	return false


## The crash whose wreck stands on tile c, or null.
func wreck_at(c: Vector2i) -> Node3D:
	for w in accidents:
		if is_instance_valid(w) and w.tiles.has(c) and grid.blocked_set.has(c):
			return w
	return null


## Where the incidents within r tiles of c lie, seen from c: the mean offset of their tiles
## (burning tiles, crashes, cats, fallen trees, gas leaks, bin and car fires); ZERO if none.
func incident_offset(c: Vector2i, r: int) -> Vector2:
	var pts: Array[Vector2i] = []
	for y in range(maxi(c.y - r, 0), mini(c.y + r + 1, grid.h)):
		for x in range(maxi(c.x - r, 0), mini(c.x + r + 1, grid.w)):
			if grid.intensity[y * grid.w + x] > 0.0:
				pts.append(Vector2i(x, y))
	for w in accidents:
		if is_instance_valid(w):
			pts.append_array(w.tiles)
	for list in [cat_calls, fallen_trees]:
		for f in list:
			if is_instance_valid(f) and f.open():
				pts.append(f.tile)
	for f in gas_leaks:
		if is_instance_valid(f) and f.open():
			pts.append_array(f.house)
	for list in [bin_fires, car_fires]:
		for f in list:
			if is_instance_valid(f):
				pts.append(f.tile)
	var sum := Vector2.ZERO
	var n := 0
	for t in pts:
		if maxi(absi(t.x - c.x), absi(t.y - c.y)) <= r:
			sum += Vector2(t - c)
			n += 1
	return sum / n if n > 0 else Vector2.ZERO


## New route to the same destination that avoids tiles other units hold.
## Keeps the old route (and keeps waiting) when there is no way around, or only one more than `longer`
## tiles longer (city cars, which never push past anyone, take any). A vehicle
## without its beacons on never goes round by the oncoming lane: it waits in the queue
## (otherwise cars queueing at a stop sign swing sideways to overtake).
func _route_around(who: Node, longer: int) -> void:
	var dest: Vector2i = who.path[who.path.size() - 1]
	var ok := func(c: Vector2i) -> bool: return who.passable(c) and not tile_taken(c, who)
	var p: Array[Vector2i]
	if who.has_method("detour"):
		p = who.detour(dest, ok)
	elif who.drives():
		p = grid.road_path(who.cell, {dest: true}, ok, not who.may_go_wrong_way(), false, is_lit(who))
		var lb = who.get("light_bar")
		if lb == null or not lb.active:
			for i in range(1, p.size()):
				if _against_traffic(p[i - 1], p[i]):
					return
	else:
		p = grid.bfs_path(who.cell, {dest: true}, ok)
	if who.drives() and who.kind != MobileUnitScript.Kind.CAR and p.size() - 1 > who.path.size() + longer:
		return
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
## `vtype`: the carrier type (D.VEHICLE_INFO) a bay's own carrier is; crews sent out
## without one ride today's.
func make_transport(vtype := "carrier") -> Node3D:
	var van := CrewTransportScript.new()
	van.vtype = vtype
	world.add_child(van)
	transports.append(van)
	return van


func on_ambulance_home(a: Node3D) -> void:
	ambulances.erase(a)
	a.queue_free()
	refresh_hospital_parking()


## A parked ambulance model stands in every hospital bay whose ambulance is not out.
func refresh_hospital_parking() -> void:
	for bay: Vector2i in hospital_parked:
		var out := false
		for a in ambulances:
			if a.home == bay:
				out = true
		hospital_parked[bay].visible = not out


func on_victim_lost(v: Node3D, why: String) -> void:
	if v.st == VictimScript.St.SAVED or v.st == VictimScript.St.LOST:
		return
	v.st = VictimScript.St.LOST
	victims_lost += 1
	audio.play_at("lost", v.global_position, -4.0)
	callout(tr("radio.victim_lost") % why, "lost", null, v.position, true)
	victims.erase(v)
	v.queue_free()


func on_unit_lost(u: Node3D) -> void:
	callout(tr("radio.unit_lost") % u.display_name(), "lost", u, u.position, true)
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
## nothing burning on it or within DROP_CLEAR_RADIUS tiles, and no tile of a burning
## building within DROP_BUILDING_RADIUS tiles (victims are never laid down right beside
## the fire, not even on the facing sidewalk of a one-tile street).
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
	var hot := _burning_buildings()
	if hot.is_empty():
		return true
	r = D.DROP_BUILDING_RADIUS
	for y in range(c.y - r, c.y + r + 1):
		for x in range(c.x - r, c.x + r + 1):
			var n := Vector2i(x, y)
			if grid.in_bounds(n) and hot.has(grid.bld[grid.idx(n)]):
				return false
	return true


var _hot_blds := {}
var _hot_frame := -1


## grid.burning_buildings(), worked out once per frame (is_drop_tile runs for every tile).
func _burning_buildings() -> Dictionary:
	var f := Engine.get_process_frames()
	if f != _hot_frame:
		_hot_frame = f
		_hot_blds = grid.burning_buildings()
	return _hot_blds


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


## Where rescued victim v is laid down from road tile c: {cell, at, yaw}. Lying along the
## kerb, at least D.VICTIM_KERB_SPACING from anyone already waiting there; when c's stretch
## of sidewalk is taken, the next free one along the same kerb (up to D.VICTIM_KERB_REACH
## tiles either way), so people brought out one after another lie side by side.
func kerb_place(c: Vector2i, v: Node3D) -> Dictionary:
	var k := c
	var d := sidewalk_dir(c)
	if d == Vector2i.ZERO:
		# No sidewalk right here (a junction): the nearest road tile next to one.
		for r in 3:
			for n in [c + Vector2i(r + 1, 0), c - Vector2i(r + 1, 0), c + Vector2i(0, r + 1), c - Vector2i(0, r + 1)]:
				if k == c and grid.is_street(n) and sidewalk_dir(n) != Vector2i.ZERO:
					k = n
		d = sidewalk_dir(k)
	if d == Vector2i.ZERO:
		return {"cell": c, "at": sidewalk_spot(c), "yaw": randf_range(-PI, PI)}
	var side := Vector3(d.x, 0, d.y)
	var along := Vector3(d.y, 0, -d.x)
	var yaw := atan2(along.x, along.z)
	var step := Vector2i(d.y, -d.x)
	for i in D.VICTIM_KERB_REACH * 2 + 1:
		var off := ceili(i / 2.0) * (1 if i % 2 == 1 else -1)  # 0, +1, -1, +2, -2, ...
		var t := k + step * off
		if off != 0 and (not grid.is_street(t) or sidewalk_dir(t) != d):
			continue  # the kerb ends here (junction, driveway, lot)
		var at := cell_to_world(t) + side * (TILE * 0.5 + D.SIDEWALK_W * 0.5)
		if victims.all(func(o): return o == v or not o.is_out() or o.position.distance_to(at) >= D.VICTIM_KERB_SPACING):
			return {"cell": t, "at": at, "yaw": yaw}
	return {"cell": k, "at": sidewalk_spot(k), "yaw": yaw}


## Door faces (town_builder._place_doors: doors[b][1]) as grid directions.
const DOOR_FACE_DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]


## May a person on foot step from tile c to neighbouring tile n without passing through
## a wall? Into or out of a building only through its door: the step between the door
## tile and the tile in front of it. Inside one building, and for a building without a
## door, any step is fine.
func door_step_ok(c: Vector2i, n: Vector2i) -> bool:
	var bc: int = grid.bld[grid.idx(c)]
	var bn: int = grid.bld[grid.idx(n)]
	if bc == bn:
		return true
	for b in [bc, bn]:
		if b < 0 or not doors.has(b):
			continue
		var door: Vector2i = doors[b][0]
		var front: Vector2i = door + DOOR_FACE_DIRS[int(doors[b][1])]
		if not ((c == door and n == front) or (n == door and c == front)):
			return false
	return true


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
		if not is_instance_valid(v) or not v.needs_rescue() or v.needs_ladder() or _rescue_taken(v, who):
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
## Road tile c is closed by a set-up ladder truck (ladder_job.closed_tiles).
func ladder_closed(c: Vector2i) -> bool:
	for t in transports:
		if is_instance_valid(t) and t.get("job") != null and t.job.closes(c):
			return true
	return false


func vehicle_on(c: Vector2i) -> bool:
	for n in units + ambulances + transports:
		if is_instance_valid(n) and not n.is_queued_for_deletion() and n.alive and n.drives() and n.covers(c):
			return true
	return false


func drop_tiles() -> Dictionary:
	var out := {}
	for i in grid.mat.size():
		var c := grid.cell_of(i)
		if is_drop_tile(c):
			out[c] = true
	return out


## Nothing is written over the map behind the menu. In a shift the names setting takes away the building
## names, and only those.
func apply_label_layer() -> void:
	if camera == null:
		return
	var mask := 0xFFFFF
	if demo or not bool(settings.get_value("labels")):
		mask &= ~D.NAME_LAYER
	if demo:
		mask &= ~D.LABEL_LAYER
	camera.cull_mask = mask


## A radio message: into the log and as a chip at the screen edge
## (radio_chips.gd). For the chip: `pic` is the icon of what it is about, `who` the unit that sends it,
## `at` the place (Vector2i tile or Vector3; without one it is the unit's), `urgent` a new alarm or
## someone in danger. A problem has `solved`, a func() -> bool: its chip stays until that is true (or `who` is
## gone) instead of going after a while. Whatever is left out, the chip goes without.
func callout(text: String, pic := "", who: Node3D = null, at: Variant = null, urgent := false, solved := Callable()) -> void:
	var stamp := clock_text()  # the in-game time, as on the clock at the top
	var shown := false
	if hud:
		shown = hud.add_callout("[%s] %s" % [stamp, text], {"text": text, "pic": pic, "who": who, "at": at, "urgent": urgent,
			"solved": solved})
	if audio and in_mission() and shown:
		audio.radio()
	if manual_step and verbose_callouts:
		print("  callout [%s] %s" % [stamp, text])


const WORSE_OVER := 1.5  # seconds without a stream making a fire worse until its message is over
var worse_at := {}       # agent -> mission_time it last made a fire worse

## Called by crews and engines.
## `soak`: the stream wets what it hits (a hose; not a crew's fire beater): water on burning grass of a
## grass fire (grid.lawn_set) knocks it down D.GRASS_WATER_MULT times as fast and leaves it wet, so it
## needs D.GRASS_WET more heat before it lights again (beaten-out grass, smothered, D.GRASS_BEATEN).
func spray(from: Vector3, target: Vector2i, agent: int, power: float, soak := true) -> void:
	if demo:
		power *= DEMO_SPRAY_MULT
	var wet_grass := soak and agent == D.Agent.WATER and grid.lawn_set.has(target)
	if wet_grass:
		power *= D.GRASS_WATER_MULT
	var r := grid.apply_agent(target, agent, power)
	if not r.hit:
		return
	if r.extinguished and grid.lawn_set.has(target):
		grid.exposure[grid.idx(target)] = -(D.GRASS_WET if wet_grass else D.GRASS_BEATEN)
	if r.extinguished:
		tiles_extinguished += 1
		out_at[target] = mission_time
		money += D.MONEY_EXTINGUISH
		visuals_dirty = true
	if (r.spread as Array).size() > 0:
		visuals_dirty = true
	if r.worse:
		var key := "%d" % agent
		worse_at[agent] = mission_time
		if mission_time >= float(warn_cooldown.get(key, -100.0)):
			warn_cooldown[key] = mission_time + 8.0
			var b := grid.bld[grid.idx(target)]
			var where := (tr("radio.where.building") % grid.building_names[b]) if b >= 0 else tr("radio.where.yard")
			var msg := tr("radio.agent_worse") % [tr(D.AGENT_NAMES[agent]), where]
			if (r.spread as Array).size() > 0:
				msg += tr("radio.agent_worse.splash")
			callout(msg, Icons.fire(grid.ftype[grid.idx(target)]), null, target, true,
				func() -> bool: return absf(mission_time - float(worse_at.get(agent, -100.0))) > WORSE_OVER)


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
## People count only the tile a vehicle holds (they pass its tail on the sidewalk);
## with `body`, the tiles its tail covers count too (another vehicle can't park there).
func vehicle_parked_at(c: Vector2i, own: Node = null, body := false) -> bool:
	var key := "%d|%f" % [Engine.get_process_frames(), mission_time]
	if key != _parked_key:
		_parked_key = key
		_parked.clear()
		_parked_body.clear()
		for v in units + transports + ambulances:
			if is_instance_valid(v) and not v.is_queued_for_deletion() and v.alive and v.drives() \
					and v.path.is_empty():
				if not _parked.has(v.cell):
					_parked[v.cell] = []
				_parked[v.cell].append(v)
				for t in v.body_tiles():
					if not _parked_body.has(t):
						_parked_body[t] = []
					_parked_body[t].append(v)
	var at: Dictionary = _parked_body if body else _parked
	if not at.has(c):
		return false
	for v in at[c]:
		if v != own:
			return true
	return false


func outlets_used(src) -> int:
	var n := 0
	for x in crews + units + transports:  # rescue crews have no supply line; a ladder truck's hose counts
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


## A supply's line is still physically there: hydrant/pond, a parked engine with a supply line of its own
## (once that is rolled up it feeds nobody), or a crew that is still set up (it may itself be waiting for water).
func supply_alive(src) -> bool:  # untyped: may be a freed node
	if src == null or not is_instance_valid(src) or src.is_queued_for_deletion():
		return false
	if src is WaterPointScript:
		return true
	if src is HoseCrewScript:
		return src.is_deployed()
	return src.alive and src.path.is_empty() and src.supply != null


## Nearest source a supply line from tile c can reach: {"src", "path"} or {}.
## Nearest is the shortest line in tiles, walked round buildings: a street in between or
## vehicles parked in the way don't count. Only the way the line then takes to that source
## (and the choice between equally near ones) goes by hose_cost.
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
	var near := grid.nearest_goals(c, goals, hose_passable, hose_reach(requester))
	if near.is_empty():
		return {}
	var path := hose_route(c, near, requester)
	if path.is_empty():
		return {}
	var out := {"src": goals[path[path.size() - 1]], "path": path}
	if for_engine:
		# An engine that drives its line back lays it along the road: that route in
		# "drive" (for that, see drive_supply), the crew's sidewalk route in "path".
		var drive := grid.road_path(c, near, hose_passable)
		if drive.is_empty():
			drive = grid.road_path(c, goals, hose_passable)  # no way to drive to the nearest: another one
		if not drive.is_empty() and drive.size() - 1 <= hose_reach(requester):
			out["drive"] = {"src": goals[drive[drive.size() - 1]], "path": drive}
	return out


## The way a supply line of `requester` runs from tile c to the nearest of `goals`; [] if the hose
## does not reach. Along the sidewalks where it reaches that way (cars don't drive over it there),
## round parked vehicles; else the shortest way.
func hose_route(c: Vector2i, goals: Dictionary, requester = null) -> Array[Vector2i]:
	for ok in [hose_walkable, hose_passable]:
		var path := grid.cheap_path(c, goals, ok, hose_cost)
		if path.is_empty() or path.size() - 1 > hose_reach(requester):
			path = grid.bfs_path(c, goals, ok)
		if not path.is_empty() and path.size() - 1 <= hose_reach(requester):
			return path
	return [] as Array[Vector2i]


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
				callout(tr("radio.water_lost") % n.display_name(), "pipe_dry", n, null, true,
					func() -> bool: return n.wet or not n.is_deployed())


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


## Another crew on foot than `who` stands on tile c or, with `coming`, is on its way to stand there.
func crew_on(c: Vector2i, who: Node, coming := true) -> bool:
	for n in units + crews:
		if n == who or not is_instance_valid(n) or n.is_queued_for_deletion() or not n.alive or n.drives() \
				or n.riding != null or n.at_home:
			continue
		if n.cell == c and n.path.is_empty():
			return true
		if coming and (n.get("dest") == c or (not n.path.is_empty() and n.path.back() == c)):
			return true
	return false


## Road tile c is where a tow truck has to get to: beside a crash with nothing left to do but tow it away.
## Crews on foot stay off it.
func tow_room(c: Vector2i) -> bool:
	return grid.is_street(c) and accidents.any(func(w) -> bool:
		return is_instance_valid(w) and w.st == w.St.TOWING and w.tiles.any(func(t: Vector2i) -> bool:
			return maxi(absi(t.x - c.x), absi(t.y - c.y)) <= D.TOW_ROOM))


## Not inside a building and not on a crash (wreck tiles, grid.blocked_set): only rescue
## crews go in there (mobile_unit.enters_scenes); extinguishing crews work from outside.
func outside_scene(c: Vector2i) -> bool:
	return grid.mat[grid.idx(c)] != D.Mat.BUILDING and not grid.blocked_set.has(c)


## An extinguishing crew may walk over tile c: outside_scene, or a closed tile open to people on foot.
func crew_may_cross(c: Vector2i) -> bool:
	return outside_scene(c) or grid.foot_set.has(c)


func can_deploy_crew(c: Vector2i, ignore: Node3D = null) -> bool:
	if not grid.in_bounds(c) or not outside_scene(c) or grid.is_burning(c):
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


# ---------------------------------------------------------------- crew training (bays and fleet: station_manager.gd)

## Crew walking speed (tiles/s), with training.
func walk_speed() -> float:
	return D.CREW_WALK_SPEED * career.mult("walk")


## Seconds to charge a freshly laid line (practice drills and Quick hook-up).
func charge_time() -> float:
	return D.HOSE_CHARGE_TIME / hose_speed_mult() / career.mult("hookup")


## Longest supply line in tiles (Longer hose; for unit u also its own extra hose, as on
## the Oldtimer engine).
func hose_reach(u: Node = null) -> int:
	var extra: int = u.hose_extra() if u != null and is_instance_valid(u) and u.has_method("hose_extra") else 0
	return D.HOSE_REACH + career.extra_hose() + extra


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
		# The shop shares the bottom-right corner with the unit's action panel: picking a
		# unit closes it so the unit's buttons show.
		if hud and hud.shop_panel and hud.shop_panel.visible:
			hud.bay_shop.toggle()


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
		u.trail.clear()  # inside the bay (station lot): holds no road
		u.position = cell_to_world(u.cell)
		if u.get("light_bar"):
			u.light_bar.active = false
		if u.kind == MobileUnitScript.Kind.TRANSPORT:
			u.st = CrewTransportScript.St.HOME
			var c = u.dropped
			if not u.loaded and c != null and is_instance_valid(c) and c.alive:
				if c.at_home:
					_board_at_home(c, u)
				elif c.riding == null:
					c.order_return()  # back without its crew: they walk home and get in there
		else:
			u._update_label()
		callout(tr("radio.back_in_bay") % [tr(D.VEHICLE_INFO[u.vtype if D.VEHICLE_INFO.has(u.vtype) else ("engine" if u.kind == MobileUnitScript.Kind.ENGINE else "carrier")].name), u.bay + 1], "st_ready", u)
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
	callout(tr("radio.back_at_station") % u.display_name(), "st_back", u)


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
## `claimed`: claimed_tiles(who), when the caller checks many tiles.
## `either_way`: see vehicle_claims.
func park_clear(c: Vector2i, who: Node = null, claimed: Variant = null, either_way := false) -> bool:
	if grid.blocked_set.has(c) or grid.spill_set.has(c):
		return false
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
	for f in floods:
		if f.task_at(c) != null:
			return false  # a crew has to stand there (a pump, the stopcock)
	# Not on another engine's supply line: its crew walks that line out and back.
	for u in units:
		if is_instance_valid(u) and u.kind == MobileUnitScript.Kind.ENGINE and u.supply != null \
				and u.cell != c and u.hose_path.has(c):
			return false
	# Room for its whole body between the vehicles that stand there or are on their way to park there.
	return who == null or not vehicle_claims(c, who, claimed, either_way)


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


## The tiles the body of vehicle `who` covers once it is parked on tile c: c and those its tail
## reaches. It lines up with the road there (mobile_unit.parks_along_road), so they lie straight
## behind c: down the lane, or off the lanes (a junction, a yard) the way the last step of its route
## goes.
func stand_tiles(who: Node, c: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = [c]
	if who == null or grid.lot_set.has(c) or grid.park_set.has(c):
		return out
	if who.path.is_empty() and who.cell == c:
		return who.body_tiles()
	var n: int = D.trail_tiles(who.body_length())
	var fwd := Vector2i.ZERO
	var step := Vector2i.ZERO  # the last step of its route, if that ends at c
	if not who.path.is_empty() and who.path.back() == c:
		step = c - (who.path[-2] if who.path.size() > 1 else who.cell)
	if grid.is_street(c) and not grid.is_junction(c):
		fwd = grid.lane_dir(c)
		if step == -fwd:
			fwd = step  # up the wrong lane
	elif step != Vector2i.ZERO:
		fwd = step
	elif c == who.cell:
		fwd = who.heading()
	if fwd == Vector2i.ZERO:
		return out  # no telling yet which way it will come: checked again on arrival (_moves_stop)
	out.append_array(_tail_from(c, fwd, n))
	return out


## The up to n tiles straight behind c, heading `fwd`, that a body standing there reaches over.
func _tail_from(c: Vector2i, fwd: Vector2i, n: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for k in n:
		var t: Vector2i = c - fwd * (k + 1)
		if not grid.in_bounds(t) or grid.lot_set.has(t) or grid.mat[grid.idx(t)] == D.Mat.BUILDING:
			break
		out.append(t)  # (the road can end or bend before the body does)
	return out


## Every tile (as keys) under a fire service vehicle or ambulance other than `who` that stands
## still or pulled over, or that one on its way will cover once parked (the end of its route, an engine's parking
## spot, a van's drop-off tile), and under city cars parked or pulled over. With `standing`, only
## those that stand there now or are taking the last step of their route.
func claimed_tiles(who: Node, standing := false) -> Dictionary:
	var out := {}
	for n in units + ambulances + transports:
		if n == who or not is_instance_valid(n) or n.is_queued_for_deletion() or not n.alive or not n.drives():
			continue
		if n.path.is_empty() or n.yielding:
			if grid.lot_set.has(n.cell):
				continue  # in its bay or a lot: off the street
			for t in n.body_tiles():
				out[t] = true
		if standing and n.path.size() != 1:
			continue
		var stops := {}
		if not n.path.is_empty():
			stops[n.path.back()] = true
		if n.get("returning") != true and n.get("at_home") != true and n.get("park") != null:
			stops[n.park] = true
		if n.get("drop") != null and n.get("st") == 0:  # crew van on its way to drop off (St.TO_DROP)
			stops[n.drop] = true
		for s: Vector2i in stops:
			if grid.in_bounds(s):
				for t in stand_tiles(n, s):
					out[t] = true
	if traffic:
		for car in traffic.cars:
			if car != who and not car.done and (car.st == car.St.PARKED or car.st == car.St.YIELDING):
				for t in car.body_tiles():
					out[t] = true
	return out


## `who` parked on tile c would stand on a tile another vehicle has (`claimed`, else
## claimed_tiles(who)). Two vehicles never park on top of each other.
## `either_way`: also when its body would lie on one coming the other way, up the wrong lane, or from
## any side onto a junction or off the road (as long as its route does not end at c there is no telling which way it will come).
func vehicle_claims(c: Vector2i, who: Node, claimed: Variant = null, either_way := false) -> bool:
	var taken: Dictionary = claimed if claimed != null else claimed_tiles(who)
	var body := stand_tiles(who, c)
	if either_way and c != who.cell and (who.path.is_empty() or who.path.back() != c) \
			and not grid.lot_set.has(c) and not grid.park_set.has(c):
		var ld: Vector2i = grid.lane_dir(c) if grid.is_street(c) else Vector2i.ZERO
		for d: Vector2i in (FireGrid.DIRS if ld == Vector2i.ZERO or grid.is_junction(c) else [-ld]):
			body.append_array(_tail_from(c, d, D.trail_tiles(who.body_length())))
	return body.any(func(t: Vector2i) -> bool: return taken.has(t))


## Parked on road tile c, some of `who` would stand on a junction, in the way of the traffic across it.
func blocks_junction(c: Vector2i, who: Node) -> bool:
	return stand_tiles(who, c).any(func(t: Vector2i) -> bool: return grid.is_junction(t))


## How many tiles further from its spot c a vehicle parks to keep a junction free. None at an incident:
## there the spot was picked for the reach of its ladder or hoses.
func junction_leeway(c: Vector2i) -> int:
	return 0 if incident_near(c) else D.PARK_JUNCTION_SEARCH


## Where a vehicle told to park at c actually parks: c if it is clear, else the
## nearest clear tile `ok` accepts (within a few tiles), else c. With `who`, tiles where its
## body would stand on another vehicle or on one's parking spot don't count as clear, and a
## spot that keeps the junction free is taken over a nearer one if it is close by
## (junction_leeway). One with room whichever way it comes is taken over a nearer one without
## (at most D.PARK_JUNCTION_SEARCH tiles further).
func park_spot(c: Vector2i, ok: Callable, who: Node = null) -> Vector2i:
	var claimed: Variant = claimed_tiles(who) if who != null else null
	var nearest := Vector2i(-1, -1)  # clear, but on a junction
	var tight := Vector2i(-1, -1)  # clear only if it comes down the lane
	var leeway := junction_leeway(c)
	if park_clear(c, who, claimed, true):
		if who == null or not blocks_junction(c, who):
			return c
		nearest = c
	elif park_clear(c, who, claimed):
		tight = c
	var seen := {c: true}
	var q: Array[Vector2i] = [c]
	var head := 0
	while head < q.size():
		var cur := q[head]
		head += 1
		for d in FireGrid.DIRS:
			var n: Vector2i = cur + d
			if seen.has(n) or not grid.in_bounds(n) or maxi(absi(n.x - c.x), absi(n.y - c.y)) > D.PARK_SEARCH:
				continue
			seen[n] = true
			if not ok.call(n):
				continue
			q.append(n)
			if nearest.x >= 0 and maxi(absi(n.x - nearest.x), absi(n.y - nearest.y)) > leeway:
				continue
			if tight.x >= 0 and maxi(absi(n.x - tight.x), absi(n.y - tight.y)) > D.PARK_JUNCTION_SEARCH:
				continue
			if not park_clear(n, who, claimed, true) or (nearest.x >= 0 and not grid.is_street(n)):
				if tight.x < 0 and nearest.x < 0 and park_clear(n, who, claimed):
					tight = n
				continue
			if who == null or not blocks_junction(n, who):
				return n
			if nearest.x < 0:
				nearest = n
	if nearest.x >= 0:
		return nearest
	return tight if tight.x >= 0 else c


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


# ---------------------------------------------------------------- toggles (camera and input: camera_input.gd)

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


## Advance the whole simulation by dt without rendering (test runner).
func step(dt: float) -> void:
	if state != State.PLAYING:
		return
	play_time += dt
	_tick_mission(dt)
	station_mgr.tick(dt)
	for n in crews + units + victims + ambulances + transports + cat_calls + fallen_trees + gas_leaks + floods:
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
	var elapsed := (now - _last_real_ms) / 1000.0
	var real_dt := minf(elapsed, 0.1)
	_last_real_ms = now
	if _slot_time_runs():
		saves.add_play_time(elapsed)
	if demo:
		demo_dir.tick(real_dt)
	else:
		view.update_keys(real_dt)
	var slow := manual_slow
	if state != State.PLAYING:
		Engine.time_scale = 1.0
	else:
		var scale := SLOW_SCALE if slow else (FAST_SCALE if fast_forward else 1.0)
		Engine.time_scale = 0.0 if paused else scale * speed_mult
		if paused and tutorial.playing_scene():
			Engine.time_scale = Tutorial.PAUSE_SCALE  # paused under a tutorial scene: its video plays on
	tutorial.tick(real_dt)
	if state == State.PLAYING:
		if not paused:
			play_time += real_dt
		_tick_mission(delta)
		station_mgr.tick(delta)
	view.update_hover()
	fire_vis.flicker_sparks()
	audio.update(delta)
	if fire_sound and grid:
		fire_sound.set_level(fire_vis.loudness() * audio.closeness() if state == State.PLAYING else 0.0)
	if visuals_dirty and grid:
		_refresh_tiles()
		visuals_dirty = false
	hud.refresh()


## Time counts as played in the save slot: a shift of that slot is on (paused or under a card
## too), and the game is on screen. Practice, tutorial, test map and menu city belong to no slot.
func _slot_time_runs() -> bool:
	if not in_mission() or practice or _app_paused:
		return false
	return DisplayServer.get_name() == "headless" \
		or DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_MINIMIZED  # (headless always says minimised)


func _tick_mission(delta: float) -> void:
	coach.practice_tick(delta)
	mission_time += delta
	if open_calls == 0 and all_clear():
		par_time += delta  # waiting for the next call: the player can't shorten that
	_tick_helicopter(delta)
	town.tick_power(delta)
	daylight.update(light_time())
	money += D.MONEY_TRICKLE * delta
	if earns_endless_stars():
		var got := career.endless_tick(play_time, victims_lost, buildings_lost)
		if not got.is_empty():
			hud.star_toast(int(got[0]), bool(got[1]))
	incident_dir.run_schedule()
	if storm != null:
		storm.advance(delta)
	if not tutorial.holding():  # a tutorial scene: fires, people and wrecks wait (the city moves on)
		sim_accum += delta
	while sim_accum >= SIM_TICK:
		sim_accum -= SIM_TICK
		var r := grid.tick()
		for b in r.destroyed:
			buildings_lost += 1
			callout(tr("radio.building_collapsed") % grid.building_names[b], "burnt", null, grid.building_tiles[b][0], true)
		for v in victims.duplicate():
			if is_instance_valid(v):
				v.on_sim_tick()
		town.update_power()
		if pedestrians:
			pedestrians.on_sim_tick()
		if traffic:
			traffic.on_sim_tick()
		for w in accidents.duplicate():
			w.on_sim_tick(SIM_TICK)
		for f in car_fires.duplicate():
			f.on_sim_tick(SIM_TICK)
		for f in bin_fires.duplicate():
			f.on_sim_tick(SIM_TICK)
		for f in grass_fires.duplicate():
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
				callout(tr("radio.hose_crew_overrun"), "lost", t, t.position, true)
		update_water()
		visuals_dirty = true
	_check_end()


## This shift earns its stars block by block (career.endless_tick).
func earns_endless_stars() -> bool:
	return endless and not demo and not practice


## Nothing is going on that keeps the shift from ending (alarms still to come aside).
func all_clear() -> bool:
	return grid.burning_count() == 0 and accidents.is_empty() and cat_calls.is_empty() \
		and bin_fires.is_empty() and fallen_trees.is_empty() and not grass_fires.any(func(f): return f.burning()) \
		and gas_leaks.is_empty() and floods.is_empty() and storm == null


func _check_end() -> void:
	if demo or test_map:  # neither has a result or fail limits
		return
	var limits := loss_limits()
	if victims_lost >= limits.x:
		_end_mission(false, "Too many victims lost.")
	elif buildings_lost >= limits.y:
		_end_mission(false, "Too many buildings destroyed.")
	elif not endless and schedule.is_empty() and all_clear():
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
	station_mgr.save_station()
	var best := _save_best(last_score)
	_earn_stars(victory)
	Engine.time_scale = 1.0
	callout(reason)
	if _fireworks_due(victory):
		# A perfect shift: fireworks over the station first, then the shift card.
		focus_camera(station.deco.fireworks_at())
		station.deco.fireworks_show()
		get_tree().create_timer(station.deco.FIREWORKS_TIME).timeout.connect(
			hud.show_end.bind(victory, reason, last_score, best, score_lines))
		return
	hud.show_end(victory, reason, last_score, best, score_lines)


## Fireworks (Decoration tree) go up after a won shift with every star.
func _fireworks_due(victory: bool) -> bool:
	return victory and not endless and not demo and deco_on("fireworks") and station != null \
		and station.deco != null and last_stars.size() >= D.STAR_GOALS.size()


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
	last_stars = CareerScript.shift_goals(victory, victims_lost, buildings_lost, mission_time, par_time)
	career.add(last_stars.size())


## The debug modal (F12) and the test map it opens: debug builds only (editor, debug
## exports), never in a release export. debug_build stands in for OS.is_debug_build() so
## tests can play a release build.
var debug_build := OS.is_debug_build()


func debug_available() -> bool:
	return debug_build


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
	var key := _best_key(easiest_difficulty, endless)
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
	apply_looks()
	station_mgr.load_station()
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
	# The tutorial's star and what it bought, if there was no save to put them in (career.gd unsaved).
	var first: Array = [career.lifetime, career.spent, career.nodes.duplicate()] if career.unsaved else [0, 0, []]
	if saves.slot_used(k):
		saves.delete_slot(k)
	use_slot(k)
	# A new career: nothing kept, no tree nodes but the tutorial's (an empty slot looks like a save from
	# before stars to load_slot, which hands those their old things for free).
	career.kept.clear()
	career.lifetime = first[0]
	career.spent = first[1]
	career.nodes = first[2]
	career.save()
	apply_looks()
	set_time_of_day(picks[0])
	set_difficulty(picks[1])
	set_endless(picks[2])
	set_district(picks[3])
	station_mgr.save_station()
	start_mission(difficulty, -1)


## Wipe slot k; if it was the active one, that slot starts over as a new station.
func delete_slot(k: int) -> void:
	saves.delete_slot(k)
	if k == saves.active:
		use_slot(k)


## Switch the game's text to locale `code` (Settings card). The HUD writes its text when it
## is built, so it is built again in the new language, with the Settings card open. A shift
## goes on, its signs and labels in the new language too.
func set_language(code: String) -> void:
	if code == str(settings.get_value("language")):
		return
	settings.set_value("language", code)
	_rebuild_hud.call_deferred()  # not from inside the pressed button, which goes with the old HUD


## Build the HUD again in the current language; `open_settings` shows the Settings card
## (where the language was picked).
func _rebuild_hud(open_settings := true) -> void:
	var old := hud
	var shift := in_mission()
	if shift:
		old.close_cards()  # hands back the pause Settings took
	remove_child(old)
	hud = HudScript.new()
	add_child(hud)
	hud.setup(self)
	if shift:
		hud.take_over(old)
		_relabel()
	elif not manual_step:
		hud.show_menu()
	old.queue_free()
	if open_settings:
		hud.settings_card.open()


## Endless runs keep their own best scores, apart from the standard missions.
## The key uses the difficulty's fixed save id ("best"), never its translated name.
func _best_key(diff: int, endless_mode: bool) -> String:
	return str(D.DIFFICULTY[diff].best) + (" Endless" if endless_mode else "")


## Write the words over units and wrecks again (fixed signs translate themselves).
func _relabel() -> void:
	for n in crews + units + victims + transports + accidents:
		if is_instance_valid(n) and n.has_method("_update_label"):
			n._update_label()


# ---------------------------------------------------------------- view

## The autopilot, as the menu city runs it (demo_director.gd); tests drive it directly.
func demo_think(dt: float) -> void:
	demo_dir.think(dt)


## Middle of the H on the hospital's roof pad.
func helipad() -> Vector3:
	return hospital_center + Vector3(D.HOSPITAL_PAD.x, D.HOSPITAL_TOP + 0.12, D.HOSPITAL_PAD.y)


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


## Is tile c without power right now?
func has_power(c: Vector2i) -> bool:
	return not town.power_out.has(c)


func _tile_top(i: int) -> float:
	var b := grid.bld[i]
	if b < 0:
		return 0.0
	if grid.fuel[i] <= 0.0:
		return RUBBLE_TOP
	return tile_tops[i]


## Fire visuals (fire_visuals.gd); these stay here for callers outside main.
func _refresh_tiles() -> void:
	fire_vis.refresh()


func fire_light_count() -> int:
	return fire_vis.light_count()


func _fire_variant(i: int) -> String:
	return fire_vis.variant_of(i)


func set_simple_fire(on: bool) -> void:
	fire_vis.set_simple(on)
