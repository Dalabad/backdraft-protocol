extends RefCounted
## The sound effects: files in assets/audio/sfx, rendered by tools/sounds. stream(name) gives one to play;
## a sound with VARIANTS picks one of its takes each time. LOOPS loop without a seam, the rest play once.
## The files are equally loud; GAIN (dB) sets how loud each sound is in the game.

const DIR := "res://assets/audio/sfx/"
const LOOPS := ["siren", "siren_horn", "siren_bell", "hand_bell", "diesel", "rotor", "tow_beeper", "street", "fire",
	"spray_water", "spray_foam", "spray_co2", "cutter", "chainsaw", "amb_day", "amb_night"]
const VARIANTS := {"bird": 3, "snort": 2, "nicker": 2, "whinny": 2, "hoof_paved": 6, "hoof_soft": 6, "meow_a": 3, "meow_b": 3}
const GAIN := {
	"siren": 5.3, "siren_horn": 3.1, "siren_bell": 4.9, "hand_bell": 2.2,
	"diesel": -7.4, "rotor": -9.0, "tow_beeper": 1.9, "door": -4.0, "street": -11.0, "car_pass": 2.0,
	"fire": -2.6, "spray_water": 0.5, "spray_foam": -4.0, "spray_co2": -0.8, "steam": -4.0, "hookup": 3.0,
	"cutter": 3.3, "chainsaw": 3.0, "crash": 3.8, "collapse": 2.0, "thunder": 0.0, "thunder_near": 3.0,
	"alarm_bell": 1.2, "alarm_gong": 1.2, "radio": 4.8, "saved": 5.0, "lost": 5.0, "pump_good": 4.0, "pump_miss": 2.2, "ui": 7.4,
	"amb_day": -8.0, "amb_night": -8.0, "bird": -2.0, "snort": -1.0, "nicker": -0.5, "whinny": 5.0, "meow_a": 2.0, "meow_b": 2.0,
	"hoof_paved": 3.7, "hoof_soft": 4.1,
}

static var _takes := {}  # name -> its loaded streams


## Every take of a sound, loaded once.
static func takes(name: String) -> Array:
	if not _takes.has(name):
		var all := []
		var files := [name]
		if VARIANTS.has(name):
			files = range(1, VARIANTS[name] + 1).map(func(i): return "%s_%d" % [name, i])
		for f in files:
			var s := load(DIR + f + ".ogg") as AudioStreamOggVorbis
			s.loop = name in LOOPS
			all.append(s)
		_takes[name] = all
	return _takes[name]


static func stream(name: String) -> AudioStream:
	return takes(name).pick_random()


static func gain(name: String) -> float:
	return GAIN[name]


## Load everything now, so that no sound has to be read from disk in the middle of a shift.
static func load_all() -> void:
	for n in GAIN:
		takes(n)
