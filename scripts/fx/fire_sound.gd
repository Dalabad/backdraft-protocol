extends AudioStreamPlayer
## The sound of the fires, made on the fly (no audio files): a low roar of filtered
## noise with random crackles and pops. Louder the more fire is burning near the
## middle of the view (main.gd calls set_level each frame).

const RATE := 22050.0

var level := 0.0      # wanted loudness 0..1
var _level := 0.0     # smoothed
var _gen: AudioStreamGeneratorPlayback
var _lp := 0.0        # roar low-pass state
var _lp2 := 0.0
var _pop := 0.0       # current crackle amplitude
var _pop_lp := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	var s := AudioStreamGenerator.new()
	s.mix_rate = RATE
	s.buffer_length = 0.15
	stream = s
	volume_db = -8.0
	bus = "Master"
	play()
	_gen = get_stream_playback() as AudioStreamGeneratorPlayback


func set_level(v: float) -> void:
	level = clampf(v, 0.0, 1.0)


func _process(_delta: float) -> void:
	if _gen == null:
		return
	var n := _gen.get_frames_available()
	for k in n:
		_level += (level - _level) * 0.00005
		var white := _rng.randf() * 2.0 - 1.0
		_lp += (white - _lp) * 0.02          # roar: deep rumble
		_lp2 += (_lp - _lp2) * 0.05
		if _rng.randf() < 0.0009 * _level:   # crackle: a sharp snap, then a ring-down
			_pop = _rng.randf_range(0.3, 1.0)
		_pop *= 0.985
		_pop_lp += ((_rng.randf() * 2.0 - 1.0) * _pop - _pop_lp) * 0.6
		var v := (_lp2 * 2.2 + _pop_lp * 0.8) * _level
		_gen.push_frame(Vector2(v, v))
