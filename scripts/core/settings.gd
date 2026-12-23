extends RefCounted
## Player settings, shared by every save slot (kept in the global save.cfg [settings]):
##   vol_all, vol_fx, vol_music   0..1 (Master, Game and Music buses)
##   fullscreen                   bool (PC; ignored in test runs)
##   quality                      0 ultra low, 1 low, 2 medium, 3 high (anti-aliasing,
##                                shadows, glow; ultra low also swaps the fire effects
##                                for plain glowing cones: no particles, no fire lights;
##                                medium and high make the modern station's glass see-through)
##   quality_levels               how many levels there were when quality was saved
##                                (a save from before ultra low counted 3: shifted up)
##   ui_size                      0 small, 1 normal, 2 big (scales every 2D control)
##   arrows                       arrows at the screen edge to fires out of view
##   labels                       names over buildings, vehicles and people
##   radio_log                    a RadioLog value: how much of the radio messages a shift shows
##                                (older saves hold a bool: see radio_log_from)
##   info                         the info box shows full details (key I): unit hints, fuel, legend
##   read_aloud                   radio messages spoken by the system voice
##   language                     locale code from LANGUAGES (German on a fresh install);
##                                the text itself lives in locale/<code>.po
## apply() pushes them all to the engine; each setter saves and applies its own.

const UnitKit = preload("res://scripts/world/unit_kit.gd")
const MUSIC_BUS := "Music"  # the tune (scripts/audio/music.gd), full in the menu, soft in shifts
const QUALITY := [
	{"name": "Ultra low", "msaa": Viewport.MSAA_DISABLED, "scale": 0.67, "shadows": false, "glow": false, "atlas": 1024,
		"simple_fire": true},
	{"name": "Low", "msaa": Viewport.MSAA_DISABLED, "scale": 0.75, "shadows": false, "glow": false, "atlas": 2048},
	{"name": "Medium", "msaa": Viewport.MSAA_2X, "scale": 1.0, "shadows": true, "glow": true, "atlas": 4096, "clear_glass": true},
	{"name": "High", "msaa": Viewport.MSAA_4X, "scale": 1.0, "shadows": true, "glow": true, "atlas": 8192, "clear_glass": true},
]
const UI_SIZES := [{"name": "Small", "f": 0.85}, {"name": "Normal", "f": 1.0}, {"name": "Big", "f": 1.1}]
## Languages offered in the Settings card, in picker order: locale code, flag icon and the
## language's own name (never translated, so a player finds their language in any locale).
const LANGUAGES := [
	{"code": "de", "icon": "flag_de", "name": "DE"},
	{"code": "en", "icon": "flag_en", "name": "EN"},
]
const DEFAULTS := {"vol_all": 1.0, "vol_fx": 1.0, "vol_music": 0.8, "fullscreen": false, "quality": 2, "ui_size": 1,
	"arrows": true, "labels": true, "radio_log": RadioLog.PROBLEMS, "info": false, "read_aloud": false, "language": "de"}

## radio_log. HIDDEN: nothing at all, no menu row and no key. MENU: only while the player has the
## log open (menu row or key L). NEW: also every new message as a
## picture chip at the left edge for a while (radio_chips.gd). PROBLEMS: chips only for problems, which
## stay until they are solved. The numbers are saved: new ways go at the end.
enum RadioLog {HIDDEN, MENU, NEW, PROBLEMS}

var game: Node
var values := DEFAULTS.duplicate()


func setup(g: Node) -> void:
	game = g
	for k in DEFAULTS:
		values[k] = game.saves.get_global("settings", k, DEFAULTS[k])
	var saved_q := int(game.saves.get_global("settings", "quality", -1))
	if saved_q >= 0 and int(game.saves.get_global("settings", "quality_levels", 3)) < QUALITY.size():
		values.quality = saved_q + 1  # saved before ultra low came in below Low
	values.quality = clampi(int(values.quality), 0, QUALITY.size() - 1)
	values.ui_size = clampi(int(values.ui_size), 0, UI_SIZES.size() - 1)
	values.radio_log = radio_log_from(values.radio_log)
	if language_index(str(values.language)) < 0:
		values.language = DEFAULTS.language
	if AudioServer.get_bus_index(MUSIC_BUS) < 0:
		AudioServer.add_bus()
		var i := AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, MUSIC_BUS)
		AudioServer.set_bus_send(i, "Master")
	apply()


func get_value(key: String) -> Variant:
	return values[key]


## Store and apply one setting (saved for every slot; never from a test run).
func set_value(key: String, v: Variant) -> void:
	values[key] = v
	game.saves.set_global("settings", key, v)
	if key == "quality":
		game.saves.set_global("settings", "quality_levels", QUALITY.size())
	apply()


## The RadioLog for a saved value. It used to be a bool, "new messages pop up": on is NEW, off
## (the log opened by hand only) is MENU.
static func radio_log_from(saved: Variant) -> int:
	if saved is bool:
		return RadioLog.NEW if saved else RadioLog.MENU
	return clampi(int(saved), RadioLog.HIDDEN, RadioLog.PROBLEMS)


## Index of locale `code` in LANGUAGES, -1 if it is not offered.
static func language_index(code: String) -> int:
	for k in LANGUAGES.size():
		if LANGUAGES[k].code == code:
			return k
	return -1


func apply() -> void:
	if TranslationServer.get_locale() != str(values.language):
		TranslationServer.set_locale(str(values.language))
	_volume("Master", float(values.vol_all))
	_volume("Game", float(values.vol_fx))
	_volume(MUSIC_BUS, float(values.vol_music))
	var q: Dictionary = QUALITY[int(values.quality)]
	var vp: Viewport = game.get_viewport()
	if vp:
		vp.msaa_3d = q.msaa
		vp.scaling_3d_scale = q.scale
	RenderingServer.directional_shadow_atlas_set_size(int(q.atlas), true)
	if game.daylight and game.daylight.sun:
		game.daylight.sun.shadow_enabled = q.shadows
		game.daylight.moon.shadow_enabled = q.shadows
		game.daylight.env.glow_enabled = q.glow
	UnitKit.set_clear_glass(bool(q.get("clear_glass", false)))
	if game.has_method("set_simple_fire"):
		game.set_simple_fire(bool(q.get("simple_fire", false)))
	if game.has_method("apply_label_layer"):
		game.apply_label_layer()
	if not bool(values.read_aloud) and DisplayServer.tts_is_speaking():
		DisplayServer.tts_stop()
	var win := game.get_window()
	if win:
		win.content_scale_factor = float(UI_SIZES[int(values.ui_size)].f)
	if not game.manual_step and DisplayServer.get_name() != "headless":
		var full := bool(values.fullscreen)
		var mode := DisplayServer.window_get_mode()
		var is_full := mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
		if full != is_full:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if full else DisplayServer.WINDOW_MODE_WINDOWED)


static func _volume(bus: String, v: float) -> void:
	var i := AudioServer.get_bus_index(bus)
	if i < 0:
		return
	AudioServer.set_bus_volume_db(i, linear_to_db(maxf(v, 0.0001)))  # 0 is -80 dB: silent


## Speak a radio message (Read out loud) in the picked language. The sender prefix
## ("Dispatch:", "Radio:") is left out.
func speak(text: String) -> void:
	if not bool(values.read_aloud) or game.manual_step or DisplayServer.get_name() == "headless":
		return
	var voices := DisplayServer.tts_get_voices_for_language(str(values.language))
	if voices.is_empty():
		return
	var t := text
	var colon := t.find(": ")
	if colon >= 0 and colon < 16:
		t = t.substr(colon + 2)
	DisplayServer.tts_speak(t, voices[0], int(float(values.vol_all) * 100.0))
