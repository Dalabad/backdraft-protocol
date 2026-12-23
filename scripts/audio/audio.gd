extends Node
## Sound manager; the sounds themselves are in sounds.gd. A listener over the middle of
## the view, a pool of 3D players for one-shots (play_at), 2D players for UI chimes
## (play_ui), loops attached to units (set_loop: siren by vehicle age, diesel, spray, cutter, chainsaw,
## tow beeper), the traffic in view and the city ambience, day and night crossfaded by the clock.
## update() decides each unit's loops from its state; main.gd calls it every frame
## and from step(), so tests see the same decisions.
## Music (music.gd) on the Music bus follows the game: menu, quiet city, open calls, call
## completed, shift won.
## Once the shift's end card shows (shift_over), the game sounds go quiet: only the music plays.
## With game.fx_enabled off (tests) no players are made: the loop registry still
## runs, so active_loops() answers. Mute (M, or the control column) is saved.

const Sounds = preload("res://scripts/audio/sounds.gd")
const Music = preload("res://scripts/audio/music.gd")
const RAIN = preload("res://assets/audio/rain.ogg")  # recorded light rain, a seamless 40 s loop
const D = preload("res://scripts/core/game_data.gd")

const BUS := "Game"
const POOL := 16
const UI_POOL := 6
const RING_OUT := ["alarm_bell", "alarm_gong", "saved", "lost"]  # never started again over their own first notes
const RING_TIME := 1.5       # seconds of it
const RADIO_GAP_MS := 1500   # radio blips at most this often
const SPRAY := ["spray_water", "spray_foam", "spray_co2"]
const BIRD_GAP := Vector2(25.0, 70.0)  # seconds between birdsong phrases by day

const PASS_GAP := Vector2(12.0, 30.0)  # seconds between cars heard driving past
const PASS_NEAR := 9.0                 # u from the middle of the view
const STREET_FULL := 5.0               # this many cars in the middle of the view: the street at its loudest

const NEAR_HEIGHT := 12.0              # listen_height() zoomed all the way in
const STREET_FADE := 1.5               # the street fades faster than a placed sound: a near car beats many far ones

var game: Node
var enabled := false
var muted := false
var listener: AudioListener3D
var pool: Array[AudioStreamPlayer3D] = []
var ui_pool: Array[AudioStreamPlayer] = []
var amb: Array[AudioStreamPlayer] = []   # day, night
var played: Array[String] = []          # last sounds asked for (even when disabled), newest last
var _loops := {}                        # "id:name" -> {owner, name, player}
var _radio_ms := -100000
var _bird_left := 15.0
var _street: AudioStreamPlayer = null   # the traffic in view
var _street_level := 0.0
var _street_want := 0.0
var _street_check := 0.0                # seconds until the traffic is looked at again
var _pass_left := 5.0                   # seconds until a single car may be heard driving past
var shift_over := false        # the end card is up: game sounds silent, menu music only
var rain_level := 0.0           # 0..1: how hard it rains (storm.gd); the rain loop follows it
var _rain: AudioStreamPlayer = null
var music := Music.new()
var _music_ms := -1             # when the music last moved on, in real time


func setup(g: Node) -> void:
	game = g
	muted = _load_mute()
	add_child(music)
	music.setup(game.fx_enabled)
	if not game.fx_enabled:
		return
	enabled = true
	if AudioServer.get_bus_index(BUS) < 0:
		AudioServer.add_bus()
		var i := AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, BUS)
		AudioServer.set_bus_send(i, "Master")
		AudioServer.add_bus_effect(i, AudioEffectHardLimiter.new())  # many sounds at once never crackle
	_apply_mute()
	Sounds.load_all()
	listener = AudioListener3D.new()
	add_child(listener)
	listener.make_current()
	for i in POOL:
		var p := _player3d()
		add_child(p)
		pool.append(p)
	for i in UI_POOL:
		ui_pool.append(_player2d())
	for n in ["amb_day", "amb_night"]:
		amb.append(_bed(n))
	_street = _bed("street")
	if AudioServer.get_bus_index(Music.BUS) < 0:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, Music.BUS)
		AudioServer.set_bus_send(AudioServer.bus_count - 1, "Master")
	_apply_mute()


func _player2d() -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = BUS
	add_child(p)
	return p


## Loop `name` under everything, silent until _set_bed.
func _bed(name: String) -> AudioStreamPlayer:
	var p := _player2d()
	p.stream = Sounds.stream(name)
	p.volume_db = -80.0
	p.play()
	return p


func _set_bed(p: AudioStreamPlayer, name: String, level: float) -> void:
	p.volume_db = Sounds.gain(name) + linear_to_db(maxf(0.0005, level))


## `far`: heard from much further off (the helicopter).
func _player3d(far := false) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.bus = BUS
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	p.unit_size = 30.0 if far else 10.0
	p.max_distance = 200.0 if far else 80.0
	return p


# ---------------------------------------------------------------- one-shots

## One-shot `name` at world point pos.
func play_at(name: String, pos: Vector3, vol_db := 0.0, pitch := 1.0) -> void:
	_log(name)
	if not enabled:
		return
	var p: AudioStreamPlayer3D = null
	for q in pool:
		if not q.playing:
			p = q
			break
	if p == null:
		p = pool[0]
		pool.push_back(pool.pop_front())  # steal the oldest
	p.stream = Sounds.stream(name)
	p.global_position = pos
	p.volume_db = vol_db + Sounds.gain(name)
	p.pitch_scale = pitch
	p.play()


## A player on `owner` for many short overlapping sounds (hoofbeats): each play() picks a take of `name`,
## a little different every time. Null while sound is off.
func make_strikes(owner: Node3D, name: String) -> AudioStreamPlayer3D:
	if not enabled:
		return null
	var mix := AudioStreamRandomizer.new()
	mix.playback_mode = AudioStreamRandomizer.PLAYBACK_RANDOM_NO_REPEATS
	mix.random_pitch = 1.1
	mix.random_volume_offset_db = 2.5
	for s in Sounds.takes(name):
		mix.add_stream(-1, s)
	var p := _player3d()
	p.stream = mix
	p.max_polyphony = 10
	owner.add_child(p)
	return p


## Interface / radio sound, not placed in the world.
func play_ui(name: String, vol_db := -4.0) -> void:
	_log(name)
	if not enabled:
		return
	var p: AudioStreamPlayer = null
	for q in ui_pool:
		if not q.playing:
			p = q
		elif name in RING_OUT and q.stream in Sounds.takes(name) and q.get_playback_position() < RING_TIME:
			return
	if p == null:
		p = ui_pool[0]
		ui_pool.push_back(ui_pool.pop_front())  # steal the oldest
	p.stream = Sounds.stream(name)
	p.volume_db = vol_db + Sounds.gain(name)
	p.play()


## A radio blip for a callout, at most every RADIO_GAP_MS.
func radio() -> void:
	var now := Time.get_ticks_msec()
	if now - _radio_ms < RADIO_GAP_MS:
		return
	_radio_ms = now
	play_ui("radio", -10.0)


func _log(name: String) -> void:
	played.append(name)
	if played.size() > 40:
		played.pop_front()


# ---------------------------------------------------------------- loops

## Loop `name` on node `owner` on or off (pitch / volume follow while on).
func set_loop(owner: Node3D, name: String, on: bool, pitch := 1.0, vol_db := 0.0) -> void:
	var key := "%d:%s" % [owner.get_instance_id(), name]
	if not on:
		if _loops.has(key):
			var p = _loops[key].player
			if p != null and is_instance_valid(p):
				p.queue_free()
			_loops.erase(key)
		return
	if not _loops.has(key):
		var e := {"owner": owner, "name": name, "player": null}
		if enabled:
			var p := _player3d(name == "rotor")
			p.stream = Sounds.stream(name)
			owner.add_child(p)
			p.play(randf() * p.stream.get_length())  # two of a kind never run in step
			e.player = p
		_loops[key] = e
	var pl = _loops[key].player
	if pl != null and is_instance_valid(pl):
		pl.pitch_scale = pitch
		pl.volume_db = vol_db + Sounds.gain(name)


## Names of the loops playing now (one entry per unit and loop).
func active_loops() -> Array[String]:
	var out: Array[String] = []
	for key in _loops.keys():
		var e: Dictionary = _loops[key]
		if not is_instance_valid(e.owner) or (e.owner as Node).is_queued_for_deletion():
			_loops.erase(key)
			continue
		out.append(e.name)
	return out


## Every loop off (end of a mission).
func stop_all() -> void:
	music.leave_shift()
	rain_level = 0.0
	for key in _loops.keys():
		var p = _loops[key].player
		if p != null and is_instance_valid(p):
			p.queue_free()
	_loops.clear()


## Decide each unit's loops from what it is doing.
func update(_dt: float) -> void:
	if game.grid == null or not game.is_playing():
		return
	var M = preload("res://scripts/units/mobile_unit.gd")
	for u in game.units + game.transports + game.ambulances:
		if not is_instance_valid(u) or u.is_queued_for_deletion():
			continue
		var moving: bool = u.alive and u.riding == null and (not u.path.is_empty() or u.backing > 0)
		var lb = u.get("light_bar")
		# Never a siren in the city behind the main menu (its sound is muted too: _apply_mute).
		var siren: bool = moving and lb != null and lb.active and not game.demo
		var siren_name := D.vehicle_siren(str(u.get("vtype")) if u.get("vtype") != null else "")
		for sn in D.ERA_SIREN.values():  # the vehicle's own siren, by its age
			set_loop(u, sn, siren and sn == siren_name, 1.0, -6.0)
		var horses: bool = u.has_method("turns_heads")
		set_loop(u, "diesel", moving and not horses, 0.85 + 0.25 * minf(1.0, u._move_speed() / 3.0), -10.0)
		_spray_loops(u)
	for c in game.crews:
		if not is_instance_valid(c) or c.is_queued_for_deletion():
			continue
		_spray_loops(c)
		set_loop(c, "cutter", c.get("cutting") != null and is_instance_valid(c.cutting), 1.0, -8.0)
	for f in game.fallen_trees:
		if f.sawyer != null and is_instance_valid(f.sawyer):
			set_loop(f.sawyer, "chainsaw", f.saw.visible, 1.0, -8.0)
	if game.traffic:
		for car in game.traffic.cars:
			if car.service:
				set_loop(car, "tow_beeper", car.st == car.St.WORKING, 1.0, -12.0)


func _spray_loops(u: Node3D) -> void:
	var sf = u.get("spray_fx")
	var on: bool = sf != null and is_instance_valid(sf) and float(sf._linger) > 0.0
	var a := int(u.get("agent")) if u.get("agent") != null else 0
	for k in 3:
		set_loop(u, SPRAY[k], on and k == a, 1.0, -8.0)


# ---------------------------------------------------------------- frame

## How high above the ground the listener is: the further zoomed out, the higher and so the quieter the world.
func listen_height() -> float:
	return 6.0 + game.cam_zoom * 0.5


## 1 zoomed all the way in, less the further out: for sounds of the world that have no place in it
## (the street, the fires). They fade with the zoom as the placed ones do.
func closeness() -> float:
	return clampf(NEAR_HEIGHT / listen_height(), 0.0, 1.0)


func _process(_delta: float) -> void:
	if not enabled or game == null:
		return
	var now := Time.get_ticks_msec()
	if _music_ms >= 0:
		music.advance(minf((now - _music_ms) / 1000.0, 1.0), music.mood_of(game))
	_music_ms = now
	if game.camera and game.camera.is_inside_tree():
		listener.global_transform = Transform3D(game.camera.global_basis, game.cam_target + Vector3(0, listen_height(), 0))
	var night: float = game.daylight.night if game.daylight else 0.0
	var level := 0.35 if game.is_playing() else 0.12
	if amb.size() == 2:
		_set_bed(amb[0], "amb_day", (1.0 - night) * level)
		_set_bed(amb[1], "amb_night", night * level)
	_traffic_sound(_delta)
	if rain_level > 0.0 and _rain == null:
		_rain = AudioStreamPlayer.new()
		_rain.bus = BUS
		_rain.stream = RAIN
		add_child(_rain)
		_rain.play()
	if _rain != null:
		_rain.volume_db = linear_to_db(maxf(0.0005, rain_level * 0.45))
	# Now and then a bird sings somewhere near the middle of the view (by day only).
	_bird_left -= _delta
	if _bird_left <= 0.0:
		_bird_left = randf_range(BIRD_GAP.x, BIRD_GAP.y)
		if night < 0.4 and game.is_playing():
			var at: Vector3 = game.cam_target + Vector3(randf_range(-15, 15), 4.0, randf_range(-15, 15))
			play_at("bird", at, -14.0, randf_range(0.95, 1.05))


## The street bed follows the cars on the move near the middle of the view; now and then the nearest
## one is heard driving past.
func _traffic_sound(dt: float) -> void:
	_pass_left -= dt
	_street_check -= dt
	if _street_check <= 0.0:
		_street_check = 0.25
		_street_want = 0.0
		if game.is_playing() and game.traffic and game.camera:
			var near := traffic_near()
			_street_want = near.level
			if _pass_left <= 0.0 and near.car != null:
				_pass_left = randf_range(PASS_GAP.x, PASS_GAP.y)
				play_at("car_pass", near.car.global_position, -4.0, randf_range(0.92, 1.08))
	_street_level = move_toward(_street_level, _street_want, dt * 0.5)
	_set_bed(_street, "street", _street_level * pow(closeness(), STREET_FADE))


## The moving cars around the middle of the view: {level: 0..1, car: the nearest within PASS_NEAR or null}.
func traffic_near() -> Dictionary:
	var mid: Vector3 = game.cam_target
	var reach: float = 14.0 + game.camera.size * 0.5
	var sum := 0.0
	var best: Node3D = null
	var best_d := PASS_NEAR
	for car in game.traffic.cars:
		if car.service or not car.moving():
			continue
		var d := Vector2(car.global_position.x - mid.x, car.global_position.z - mid.z).length()
		sum += clampf(1.0 - d / reach, 0.0, 1.0)
		if d < best_d:
			best_d = d
			best = car
	return {"level": clampf(sum / STREET_FULL, 0.0, 1.0), "car": best}


# ---------------------------------------------------------------- mute

func toggle_mute() -> void:
	muted = not muted
	game.saves.set_global("settings", "mute", muted)  # never saved from a test run
	_apply_mute()


## Game sounds: silent behind the main menu and under the shift's end card (only the tune
## plays there), else the player's mute. The tune follows the player's mute alone.
func _apply_mute() -> void:
	var i := AudioServer.get_bus_index(BUS)
	if i >= 0:
		AudioServer.set_bus_mute(i, game_bus_muted())
	var m := AudioServer.get_bus_index(Music.BUS)
	if m >= 0:
		AudioServer.set_bus_mute(m, muted)


## Whether the Game bus (every sound but the music) is silent now.
func game_bus_muted() -> bool:
	return muted or game.demo or shift_over


## The shift's end card came up (true) or a new shift or the menu began (false).
func set_shift_over(v: bool) -> void:
	shift_over = v
	_apply_mute()


func _load_mute() -> bool:
	return bool(game.saves.get_global("settings", "mute", false))
