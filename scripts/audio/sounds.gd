extends RefCounted
## The sound effects: files in assets/audio/sfx, rendered by tools/sounds. stream(name) gives one to play;
## a sound with VARIANTS picks one of its takes each time. LOOPS loop without a seam, the rest play once.
## The files are equally loud; GAIN (dB) sets how loud each sound is in the game.

const DIR := "res://assets/audio/sfx/"
const LOOPS := ["siren", "siren_horn", "siren_bell", "hand_bell", "diesel", "rotor", "tow_beeper", "street", "fire",
	"spray_water", "spray_foam", "spray_co2", "cutter", "chainsaw", "amb_day", "amb_night", "gas_hiss", "gush", "flood_pump",
	"ladder", "fountain", "grill", "wind"]
const VARIANTS := {"bird": 3, "snort": 2, "nicker": 2, "whinny": 2, "hoof_paved": 6, "hoof_soft": 6, "meow_a": 3, "meow_b": 3,
	"burst": 3, "cough": 3, "help_call": 3, "bark": 3, "kids": 3}
const GAIN := {
	"siren": -5.0, "siren_horn": -5.0, "siren_bell": -5.0, "hand_bell": -5.0,
	"diesel": -7.4, "rotor": -9.0, "tow_beeper": 1.9, "door": -4.0, "street": -12.0, "car_pass": -3.0, "ladder": -11.0,
	"fire": -6.5, "spray_water": -1.0, "spray_foam": -4.0, "spray_co2": -2.0, "steam": -6.0, "hookup": -6.0,
	"cutter": 1.0, "chainsaw": 1.0, "crash": 1.0, "collapse": 0.0, "thunder": -3.0, "thunder_near": -5.0, "wind": -16.0,
	"gas_hiss": -11.0, "gas_boom": 3.0, "gush": -13.0, "flood_pump": -16.0, "rocket": -9.0, "burst": -3.0,
	"alarm_bell": 0.0, "alarm_gong": 0.0, "radio": 2.0, "saved": 1.0, "lost": 1.0, "pump_good": 0.0, "pump_miss": -2.0,
	"ui": 4.0, "star": 0.0, "unlock": 2.0,
	"amb_day": -8.0, "amb_night": -8.0, "bird": -2.0, "snort": -1.0, "nicker": -0.5, "whinny": 1.0, "meow_a": -2.0, "meow_b": -2.0,
	"hoof_paved": -4.0, "hoof_soft": 0.0, "bark": -7.0, "kids": -12.0, "cough": -10.0, "help_call": -5.0, "fountain": -15.0, "grill": -17.0,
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
