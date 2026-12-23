extends AudioStreamPlayer
## The sound of the fires: a recorded blaze on a loop. Louder the more fire is burning near the
## middle of the view and the closer the view is (main.gd calls set_level each frame).

const Sounds = preload("res://scripts/audio/sounds.gd")
const VOLUME := -8.0  # dB at full level
const FADE := 1.0     # seconds to most of the way to a new level

var level := 0.0      # wanted loudness 0..1
var _level := 0.0     # smoothed


func _ready() -> void:
	stream = Sounds.stream("fire")
	volume_db = -80.0
	play()
	stream_paused = true


func set_level(v: float) -> void:
	level = clampf(v, 0.0, 1.0)


func _process(delta: float) -> void:
	_level = lerpf(_level, level, 1.0 - exp(-delta / FADE))
	stream_paused = level <= 0.0 and _level < 0.002
	if not stream_paused:
		volume_db = VOLUME + Sounds.gain("fire") + linear_to_db(maxf(0.0005, _level))
