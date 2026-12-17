extends RefCounted
## Save files: one global file (sound, which slot is active) and three slots, each a whole
## career: the station (bank, bays), best scores, the last picked settings and a few stats.
##   <dir>/save.cfg     [settings] mute ...   [slots] active
##   <dir>/slot_N.cfg   [station] bank, bays   [best] ...   [settings] difficulty,
##                      time_of_day, endless   [meta] last_played, shifts
## A save from before slots (station and best scores in save.cfg) moves into slot 1.
## Test runs (game.manual_step) never write unless they point `dir` somewhere else.

const SLOTS := 3
const DEFAULT_DIR := "user://"
## Per-slot sections that used to live in save.cfg.
const SLOT_SECTIONS := ["station", "best"]
const SLOT_SETTINGS := ["difficulty", "time_of_day", "endless"]

var dir := DEFAULT_DIR
var game: Node
var active := 1


func setup(g: Node) -> void:
	game = g
	migrate()
	var cfg := _load(global_path())
	active = clampi(int(cfg.get_value("slots", "active", 1)), 1, SLOTS)


func writable() -> bool:
	return game == null or not game.manual_step or dir != DEFAULT_DIR


func global_path() -> String:
	return dir.path_join("save.cfg")


func slot_path(k: int) -> String:
	return dir.path_join("slot_%d.cfg" % k)


func _load(path: String) -> ConfigFile:
	var cfg := ConfigFile.new()
	cfg.load(path)
	return cfg


# ---------------------------------------------------------------- values

func get_global(section: String, key: String, default: Variant) -> Variant:
	return _load(global_path()).get_value(section, key, default)


func set_global(section: String, key: String, value: Variant) -> void:
	if not writable():
		return
	var cfg := _load(global_path())
	cfg.set_value(section, key, value)
	cfg.save(global_path())


## A value from the active slot.
func get_value(section: String, key: String, default: Variant) -> Variant:
	return _load(slot_path(active)).get_value(section, key, default)


## Store values in the active slot: {"section/key": value, ...}. Marks it played now.
func set_values(values: Dictionary) -> void:
	if not writable():
		return
	var cfg := _load(slot_path(active))
	for k: String in values:
		cfg.set_value(k.get_slice("/", 0), k.get_slice("/", 1), values[k])
	cfg.set_value("meta", "last_played", int(Time.get_unix_time_from_system()))
	cfg.save(slot_path(active))


## A value from slot k (any slot, not just the active one).
func get_slot_value(k: int, section: String, key: String, default: Variant) -> Variant:
	return _load(slot_path(k)).get_value(section, key, default)


func set_value(section: String, key: String, value: Variant) -> void:
	set_values({"%s/%s" % [section, key]: value})


# ---------------------------------------------------------------- slots

func slot_used(k: int) -> bool:
	return FileAccess.file_exists(slot_path(k))


## What the Saves screen shows for slot k: {used, bank, bays (Array of kinds),
## stars (lifetime stars earned, as career.load_slot reads them: a slot from before stars
## counts one per shift played), last_played (unix, 0 = never), shifts}.
func slot_info(k: int) -> Dictionary:
	var cfg := _load(slot_path(k))
	var shifts := int(cfg.get_value("meta", "shifts", 0))
	return {
		"used": slot_used(k),
		"bank": int(cfg.get_value("station", "bank", 0)),
		"bays": Array(cfg.get_value("station", "bays", [])),
		"stars": maxi(0, int(cfg.get_value("career", "lifetime", shifts))),
		"last_played": int(cfg.get_value("meta", "last_played", 0)),
		"shifts": shifts,
	}


func set_active(k: int) -> void:
	active = clampi(k, 1, SLOTS)
	set_global("slots", "active", active)


func delete_slot(k: int) -> void:
	if not writable():
		return
	if slot_used(k):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(slot_path(k)))


## One more shift finished in the active slot.
func count_shift() -> void:
	set_value("meta", "shifts", int(get_value("meta", "shifts", 0)) + 1)


## Older saves kept the station and best scores in save.cfg: move them into slot 1.
func migrate() -> void:
	if not writable():
		return
	for k in range(1, SLOTS + 1):
		if slot_used(k):
			return
	var g := _load(global_path())
	if not g.has_section("station") and not g.has_section("best"):
		return
	g.save(dir.path_join("save_pre_slots.cfg"))  # untouched copy, just in case
	var s := ConfigFile.new()
	for sec in SLOT_SECTIONS:
		if g.has_section(sec):
			for key in g.get_section_keys(sec):
				s.set_value(sec, key, g.get_value(sec, key))
			g.erase_section(sec)
	for key in SLOT_SETTINGS:
		if g.has_section_key("settings", key):
			s.set_value("settings", key, g.get_value("settings", key))
			g.erase_section_key("settings", key)
	s.set_value("meta", "last_played", int(Time.get_unix_time_from_system()))
	s.save(slot_path(1))
	g.set_value("slots", "active", 1)
	g.save(global_path())


## "Today", "Yesterday" or the date, for a slot card.
static func when_text(unix: int) -> String:
	if unix <= 0:
		return ""
	var bias := int(Time.get_time_zone_from_system().get("bias", 0)) * 60  # local time
	unix += bias
	var now := int(Time.get_unix_time_from_system()) + bias
	var day := func(t: int) -> String: return Time.get_date_string_from_unix_time(t)
	if day.call(unix) == day.call(now):
		return TranslationServer.translate("saves.when.today")
	if day.call(unix) == day.call(now - 86400):
		return TranslationServer.translate("saves.when.yesterday")
	var d := Time.get_date_dict_from_unix_time(unix)
	return "%d.%d.%d" % [d.day, d.month, d.year]
