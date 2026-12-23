extends Node
## Sound manager. All but the rain is synthesised (synth.gd). A listener over the middle of
## the view, a pool of 3D players for one-shots (play_at), a 2D player for UI chimes
## (play_ui), loops attached to units (set_loop: siren by vehicle age, diesel, spray, cutter, tow
## beeper) and the city ambience, day and night crossfaded by the clock.
## update() decides each unit's loops from its state; main.gd calls it every frame
## and from step(), so tests see the same decisions.
## Music (music.gd) on the Music bus: the calm song behind the menu and in a quiet city, the
## alarm song while an incident is on, handed over at a phrase line (_music_frame); soft
## behind the menu, softer under a shift (music_target_db). Songs are built on a worker
## thread at the first start and cached in user://.
## Once the shift's end card shows (shift_over), the game sounds go quiet and the music
## goes back to the menu's calm song at the menu's level.
## With game.fx_enabled off (tests) no players are made: the loop registry still
## runs, so active_loops() answers. Mute (M, or the control column) is saved.

const Synth = preload("res://scripts/audio/synth.gd")
const Music = preload("res://scripts/audio/music.gd")
const RAIN = preload("res://assets/audio/rain.ogg")  # recorded light rain, a seamless 40 s loop
const MUSIC_BUS := "Music"
const MUSIC_MENU_DB := -8.0     # background, under the menu (the Music slider sets the bus)
const MUSIC_SHIFT_DB := -20.0   # under the sirens and the city
const MUSIC_FADE_DB := 14.0     # dB per second
const MOOD_IN := 1.0            # seconds an incident must last before the alarm song comes
const MOOD_OUT := 6.0           # seconds of quiet before the calm song comes back
const MUSIC_CACHE := "user://music_%s_v3.res"  # song id; bump the version when music.gd changes
const D = preload("res://scripts/core/game_data.gd")

const BUS := "Game"
const POOL := 16
const RADIO_GAP_MS := 1500   # radio blips at most this often
const SPRAY := ["spray_water", "spray_foam", "spray_co2"]
const BIRD_GAP := Vector2(7.0, 22.0)  # seconds between birdsong phrases by day

var game: Node
var enabled := false
var muted := false
var listener: AudioListener3D
var pool: Array[AudioStreamPlayer3D] = []
var ui_player: AudioStreamPlayer
var amb: Array[AudioStreamPlayer] = []   # day, night
var played: Array[String] = []          # last sounds asked for (even when disabled), newest last
var _loops := {}                        # "id:name" -> {owner, name, player}
var _radio_ms := -100000
var _bird_left := 5.0
var shift_over := false        # the end card is up: game sounds silent, menu music only
var rain_level := 0.0           # 0..1: how hard it rains (storm.gd); the rain loop follows it
var _rain: AudioStreamPlayer = null
var players := {}               # song id -> AudioStreamPlayer (Music bus)
var song := ""                  # the song playing now
var _gain := {}                 # song id -> 0..1, its fade
var _level_db := -40.0          # follows music_target_db, fades in at start
var _want := ""                 # the mood asked for, held for _want_for seconds
var _want_for := 0.0
var _switch_left := -1.0        # seconds to the phrase line where `song` hands over
var _music_task := -1
var _built := {}                # songs rendered by the worker, not yet handed to players
var _music_lock := Mutex.new()


func setup(g: Node) -> void:
	game = g
	muted = _load_mute()
	if not game.fx_enabled:
		return
	enabled = true
	if AudioServer.get_bus_index(BUS) < 0:
		AudioServer.add_bus()
		var i := AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, BUS)
		AudioServer.set_bus_send(i, "Master")
	_apply_mute()
	listener = AudioListener3D.new()
	add_child(listener)
	listener.make_current()
	for i in POOL:
		var p := _player3d()
		add_child(p)
		pool.append(p)
	ui_player = AudioStreamPlayer.new()
	ui_player.bus = BUS
	add_child(ui_player)
	for n in ["amb_day", "amb_night"]:
		var a := AudioStreamPlayer.new()
		a.bus = BUS
		a.stream = Synth.make(n)
		a.volume_db = -80.0
		add_child(a)
		a.play()
		amb.append(a)
	if AudioServer.get_bus_index(MUSIC_BUS) < 0:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, MUSIC_BUS)
		AudioServer.set_bus_send(AudioServer.bus_count - 1, "Master")
	var missing: Array[String] = []
	for id in [Music.CALM_SONG, Music.ALARM_SONG]:
		var p := AudioStreamPlayer.new()
		p.bus = MUSIC_BUS
		p.volume_db = -80.0
		add_child(p)
		players[id] = p
		_gain[id] = 1.0
		var cache := MUSIC_CACHE % id
		var w: AudioStreamWAV = load(cache) as AudioStreamWAV if ResourceLoader.exists(cache) else null
		if w != null:
			p.stream = w
		else:
			missing.append(id)
	if not missing.is_empty():
		_music_task = WorkerThreadPool.add_task(_build_music.bind(missing), false, "music")
	_apply_mute()


## Worker thread: render the songs not cached yet, one after the other (calm song first).
func _build_music(ids: Array[String]) -> void:
	for id in ids:
		var w: AudioStreamWAV = Music.render(id)
		ResourceSaver.save(w, MUSIC_CACHE % id)
		_music_lock.lock()
		_built[id] = w
		_music_lock.unlock()


func _exit_tree() -> void:
	if _music_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_music_task)
		_music_task = -1


## How loud the music should be now: background level in the menu city, quieter under a shift.
func music_target_db() -> float:
	return MUSIC_MENU_DB if game.demo or shift_over else MUSIC_SHIFT_DB


## Which song fits: the calm one behind the menu and in a quiet city, the alarm one while
## an incident is on.
static func mood_for(demo: bool, playing: bool, incidents: int) -> String:
	return Music.ALARM_SONG if not demo and playing and incidents > 0 else Music.CALM_SONG


func music_mood() -> String:
	return mood_for(game.demo, game.is_playing(), game.incident_dir.incidents() if game.grid else 0)


## Seconds from now to the next `bars`-bar phrase line of the song playing (at least a bar
## away, so its last bar can fade out).
func _to_phrase_end(id: String, bars: int) -> float:
	var bar := Music.bar_secs(id)
	var phrase := bar * bars
	var left := phrase - fmod(players[id].get_playback_position(), phrase)
	return left + phrase if left < bar else left


## The music never cuts off: a new mood has to hold a moment (MOOD_IN / MOOD_OUT), then the
## playing song finishes its phrase, fading over its last bar, and the next one starts at
## its own beginning. If the mood turns back before that, the song carries on.
func _music_frame(delta: float) -> void:
	if players.is_empty():
		return
	if _music_task >= 0 and WorkerThreadPool.is_task_completed(_music_task):
		WorkerThreadPool.wait_for_task_completion(_music_task)
		_music_task = -1
	_music_lock.lock()
	for id in _built:
		players[id].stream = _built[id]
	_built.clear()
	_music_lock.unlock()
	var mood := music_mood()
	if mood != _want:
		_want = mood
		_want_for = 0.0
	else:
		_want_for += delta
	if song == "":
		if players[mood].stream != null:
			_start_song(mood)
	elif _want != song:
		if _switch_left < 0.0 and players[_want].stream != null and _want_for >= (MOOD_IN if _want == Music.ALARM_SONG else MOOD_OUT):
			_switch_left = _to_phrase_end(song, 2 if _want == Music.ALARM_SONG else 4)
	else:
		_switch_left = -1.0
	if _switch_left >= 0.0:
		_switch_left -= delta
		_gain[song] = clampf(_switch_left / Music.bar_secs(song), 0.0, 1.0)
		if _switch_left <= 0.0:
			_switch_left = -1.0
			players[song].stop()
			_start_song(_want)
	elif song != "":
		_gain[song] = move_toward(_gain[song], 1.0, delta)
	_level_db = move_toward(_level_db, music_target_db(), MUSIC_FADE_DB * delta)
	for id in players:
		players[id].volume_db = _level_db + linear_to_db(maxf(0.0001, _gain[id]))


func _start_song(id: String) -> void:
	song = id
	_gain[id] = 1.0
	players[id].play(0.0)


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
	p.stream = Synth.make(name)
	p.global_position = pos
	p.volume_db = vol_db
	p.pitch_scale = pitch
	p.play()


## A player on `owner` for many short overlapping sounds (hoofbeats): each play() picks one of `names`,
## a little different every time. Null while sound is off.
func make_strikes(owner: Node3D, names: Array) -> AudioStreamPlayer3D:
	if not enabled:
		return null
	var mix := AudioStreamRandomizer.new()
	mix.playback_mode = AudioStreamRandomizer.PLAYBACK_RANDOM_NO_REPEATS
	mix.random_pitch = 1.1
	mix.random_volume_offset_db = 2.5
	for n in names:
		mix.add_stream(-1, Synth.make(n))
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
	ui_player.stream = Synth.make(name)
	ui_player.volume_db = vol_db
	ui_player.play()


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
			p.stream = Synth.make(name)
			owner.add_child(p)
			p.play()
			e.player = p
		_loops[key] = e
	var pl = _loops[key].player
	if pl != null and is_instance_valid(pl):
		pl.pitch_scale = pitch
		pl.volume_db = vol_db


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

func _process(_delta: float) -> void:
	if not enabled or game == null:
		return
	_music_frame(_delta)
	if game.camera and game.camera.is_inside_tree():
		var h: float = 6.0 + game.camera.size * 0.5
		listener.global_transform = Transform3D(game.camera.global_basis, game.cam_target + Vector3(0, h, 0))
	var night: float = game.daylight.night if game.daylight else 0.0
	var level := 0.35 if game.is_playing() else 0.12
	if amb.size() == 2:
		amb[0].volume_db = linear_to_db(maxf(0.0005, (1.0 - night) * level))
		amb[1].volume_db = linear_to_db(maxf(0.0005, night * level))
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
			play_at(["bird_a", "bird_b", "bird_c"][randi() % 3], at, -14.0, randf_range(0.9, 1.15))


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
	var m := AudioServer.get_bus_index(MUSIC_BUS)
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
