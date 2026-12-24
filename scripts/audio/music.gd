extends Node
## Music: recorded orchestral tracks (assets/audio/music, scores in tools/music) on the Music
## bus. The game's situation sets a mood; each mood has one or more tracks, picked at random
## whenever the mood begins:
##   MENU   behind the main menu
##   QUIET  between calls, and under the card of a failed shift
##   CALL   while any call is open: the same track loops until the last open call is done
##   DONE   once after the last open call, then on to QUIET
##   SHIFT  a won shift: a fanfare once, then a calm loop under the result card
## All tracks use the notes of D major / B minor, so any two can overlap in a crossfade.
## advance() runs on real seconds: pause and fast forward change neither tempo nor fades.
## With `active` off (tests) no players are made; moods, picks and fades still run.

enum Mood { NONE = -1, MENU, QUIET, CALL, DONE, SHIFT }

const BUS := "Music"
const DIR := "res://assets/audio/music/"
const TRACKS := {
	Mood.MENU: ["menu_first_light"],
	Mood.QUIET: ["quiet_coffee_in_the_yard", "quiet_lights_over_town"],
	Mood.CALL: ["call_rolling_out", "call_hoses_and_horsepower"],
	Mood.DONE: ["done_everyone_safe", "done_back_to_the_station"],
	Mood.SHIFT: ["shift_end_of_shift"],
}
## Seconds where a track's loop starts again, when that is not its beginning (printed by the
## track's script in tools/music; the part before it plays once).
const LOOP_FROM := {"shift_end_of_shift": 79.0478}
## Loudness per mood: under a shift over the murmur of the town, below sirens and alarms (measure it with
## tools/sound_levels.gd).
const LEVEL_DB := {Mood.MENU: -8.0, Mood.QUIET: -8.0, Mood.CALL: -12.0, Mood.DONE: -9.0, Mood.SHIFT: -8.0}
## Seconds a mood's track takes to come in (x) and the one before it to fade out (y).
const FADE := {Mood.MENU: Vector2(2, 3), Mood.QUIET: Vector2(5, 5), Mood.CALL: Vector2(0.5, 2),
	Mood.DONE: Vector2(4, 4), Mood.SHIFT: Vector2(0, 1.5)}
## Seconds the situation must last before the mood follows, so that a count that drops to
## zero for a moment does not switch the track.
const HOLD := {Mood.CALL: 0.5, Mood.DONE: 1.5}

var active := false
var mood: int = Mood.NONE
var track := ""            # the track of this mood
var fades := {}            # track -> 0..1, every track that can be heard
var _moods := {}           # track -> its mood
var _players := {}         # track -> AudioStreamPlayer
var _streams := {}         # track -> AudioStreamOggVorbis, once needed
var _requested := {}       # tracks loading in the background
var _rng := RandomNumberGenerator.new()
var _want: int = Mood.NONE
var _want_for := 0.0
var _left := 0.0           # DONE: seconds until QUIET takes over
var _shift_left := false   # the shift was left during a call: no DONE for it


func _init() -> void:
	_rng.randomize()
	for m in TRACKS:
		for t in TRACKS[m]:
			_moods[t] = m


func setup(with_sound: bool) -> void:
	active = with_sound
	if not active:
		return
	for t in _moods:
		if ResourceLoader.load_threaded_request(DIR + t + ".ogg") == OK:
			_requested[t] = true


## The mood that fits the game now.
func mood_of(game: Node) -> int:
	if game.loading != null and mood != Mood.NONE:
		return mood  # the city is being built: carry on until the shift or the menu stands
	if game.is_in_menu() or game.grid == null:
		return Mood.MENU
	if not game.is_playing():
		return Mood.SHIFT if game.won else Mood.QUIET
	return shift_mood(game.incident_dir.incidents() > 0 or not game.all_clear())


## The mood during a shift: `call_open` while anything still has to be dealt with.
func shift_mood(call_open: bool) -> int:
	if call_open:
		return Mood.CALL
	if (mood == Mood.CALL and not _shift_left) or (mood == Mood.DONE and _left > 0.0):
		return Mood.DONE
	return Mood.QUIET


## The shift was left or started again: a call that was still open has not been completed.
func leave_shift() -> void:
	_shift_left = true


func advance(dt: float, want: int) -> void:
	if want != _want:
		_want = want
		_want_for = 0.0
	else:
		_want_for += dt
	if mood == Mood.DONE:
		_left -= dt
	if _want != mood and (mood == Mood.NONE or _want_for >= float(HOLD.get(_want, 0.0))):
		_begin(_want)
	var fade: Vector2 = FADE[mood]
	for t in fades.keys():
		var on: bool = t == track
		var secs := fade.x if on else fade.y
		fades[t] = 1.0 if on and secs <= 0.0 else move_toward(fades[t], 1.0 if on else 0.0, dt / secs)
		if not on and fades[t] <= 0.0:
			fades.erase(t)
			if _players.has(t):
				_players[t].stop()
		elif _players.has(t):
			_players[t].volume_db = volume_of(t)


## A track's volume now. The sine keeps the loudness even while two tracks cross.
func volume_of(t: String) -> float:
	return float(LEVEL_DB[_moods[t]]) + linear_to_db(maxf(0.0001, sin(float(fades[t]) * PI / 2.0)))


func _begin(m: int) -> void:
	mood = m
	if m == Mood.CALL:
		_shift_left = false
	track = TRACKS[m][_rng.randi() % TRACKS[m].size()]
	var s := stream(track)
	if m == Mood.DONE:
		_left = s.get_length() - float(FADE[Mood.QUIET].x)
	if fades.has(track):  # still fading out from before: it swells up again where it is
		if _players.has(track):
			_left -= _players[track].get_playback_position()
		return
	fades[track] = 0.0
	if not active:
		return
	if not _players.has(track):
		var p := AudioStreamPlayer.new()
		p.bus = BUS
		p.stream = s
		add_child(p)
		_players[track] = p
	_players[track].volume_db = volume_of(track)
	_players[track].play()


func stream(t: String) -> AudioStreamOggVorbis:
	if not _streams.has(t):
		var path: String = DIR + t + ".ogg"
		var s: AudioStreamOggVorbis = ResourceLoader.load_threaded_get(path) if _requested.has(t) else load(path)
		s.loop = _moods[t] != Mood.DONE
		s.loop_offset = float(LOOP_FROM.get(t, 0.0))
		_streams[t] = s
	return _streams[t]
