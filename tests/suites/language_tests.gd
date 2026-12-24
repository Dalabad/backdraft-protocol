extends "res://tests/test_base.gd"
## Languages (locale/<code>.po): both files hold the same keys and placeholders, every key
## the scripts ask for exists, a fresh install starts in German, the Settings flags switch
## the language, and the menu cards still fit their frames in every language.

const Settings = preload("res://scripts/core/settings.gd")
const KEY_RE := "\"([a-z0-9_]+(?:\\.[a-z0-9_]+)+)\""
## Keys the scripts build at run time ("role." + r, "job.status." + token).
const DYNAMIC_KEYS := ["role.rescue", "role.attack", "job.status.no_crew", "job.status.ready",
	"job.status.coming_back", "job.status.driving", "job.status.on_the_job"]


func _language_tests() -> void:
	var tables := {}
	for lang in Settings.LANGUAGES:
		var t: Translation = load("res://locale/%s.po" % lang.code)
		check("locale/%s.po loads as the %s translation" % [lang.code, lang.code], t != null and t.locale == lang.code)
		tables[lang.code] = t
	var en: Translation = tables["en"]
	var de: Translation = tables["de"]
	var en_keys := Array(en.get_message_list())
	var de_keys := Array(de.get_message_list())
	en_keys.sort()
	de_keys.sort()
	check("every key has both languages", en_keys == de_keys and en_keys.size() > 600,
		"%d en / %d de keys" % [en_keys.size(), de_keys.size()])
	var empty: Array = []
	var bad_args: Array = []
	for k in en_keys:
		var e := String(en.get_message(k))
		var d := String(de.get_message(k))
		if e.strip_edges() == "" or d.strip_edges() == "":
			empty.append(k)
		if _placeholders(e) != _placeholders(d):
			bad_args.append(k)
	check("no key is empty in either language", empty.is_empty(), str(empty))
	check("both languages use the same placeholders in the same order", bad_args.is_empty(), str(bad_args))

	# Every key a script names is in the files (a missing one would show its key on screen).
	var groups := {}
	for k in en_keys:
		groups[String(k).get_slice(".", 0)] = true
	var re := RegEx.create_from_string(KEY_RE)
	var missing: Array = []
	var used := 0
	for path in _scripts("res://scripts"):
		var src := FileAccess.get_file_as_string(path)
		for m in re.search_all(src):
			var k := m.get_string(1)
			if groups.has(k.get_slice(".", 0)):
				used += 1
				if not en_keys.has(k):
					missing.append("%s: %s" % [path.get_file(), k])
	for k in DYNAMIC_KEYS:
		if not en_keys.has(k):
			missing.append(k)
	check("every key the scripts use is translated (%d uses)" % used, missing.is_empty(), str(missing))

	# A fresh install starts in German; the pick is saved for the next start.
	var sv = game.saves
	var old_dir: String = sv.dir
	var tdir := "user://_test_language"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(tdir))
	for f in DirAccess.get_files_at(tdir):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tdir.path_join(f)))
	sv.dir = tdir
	var st := Settings.new()
	st.setup(game)
	check("a fresh install starts in German", st.get_value("language") == "de" and TranslationServer.get_locale() == "de"
		and game.tr("menu.play") == "Spielen", "%s / %s" % [st.get_value("language"), TranslationServer.get_locale()])
	st.set_value("language", "en")
	var again := Settings.new()
	again.setup(game)
	check("the picked language is saved", again.get_value("language") == "en" and TranslationServer.get_locale() == "en")
	sv.dir = old_dir

	# The Settings card: one flag tile per language, touch size, the current one picked.
	var hud = game.hud
	var flags: Array = hud.settings_card.language_buttons
	var flags_ok := flags.size() == Settings.LANGUAGES.size()
	for k in flags.size():
		var b: Button = flags[k]
		flags_ok = flags_ok and b.icon != null and b.custom_minimum_size.y >= hud.TOUCH_MIN \
			and b.button_pressed == (Settings.LANGUAGES[k].code == "en")
	check("Settings has a flag tile per language, touch size, English picked", flags_ok)

	# Full slots make the Saves card its largest: every bay filled, a long time played.
	sv.dir = "user://_test_playtime_language"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(sv.dir))
	for k in range(1, sv.SLOTS + 1):
		var full := ConfigFile.new()
		full.set_value("station", "bank", 1234567)
		full.set_value("station", "bays", ["engine", "carrier", "engine_gtlf", "ambulance", "carrier_4x4"])
		full.set_value("settings", "difficulty", k - 1)
		full.set_value("meta", "last_played", 1000000000)
		full.set_value("meta", "play_time", 1234 * 3600 + 59 * 60)
		full.save(sv.slot_path(k))
	# Switching rebuilds the HUD in the new language; the cards fit in every language.
	for lang in Settings.LANGUAGES:
		game.settings.values.language = lang.code
		game.settings.apply()
		game._rebuild_hud(false)
		hud = game.hud
		hud.show_menu()  # after a suite that ends in a shift the menu is hidden, and hidden cards are not laid out
		var words: Array = []
		for l in hud.menu_nav.find_children("*", "Label", true, false):
			words.append((l as Label).text)
		check("%s: the menu is built in that language" % lang.name,
			words.has(String(tables[lang.code].get_message("menu.play"))), str(words))
		hud.setup_card.open_setup()
		_fits(lang.name + ": New game card", hud.setup_panel)
		hud.saves_card.open()
		for i in 2:  # the vehicles wrap into a second row once the containers are laid out
			await runner.process_frame
		_fits(lang.name + ": Saves card", hud.saves_panel)
		var wide: Array = []  # a wider word would push the slots apart without failing the frame
		var named := 0
		for card: Control in hud.saves_card.row.get_children():
			if not card.is_queued_for_deletion():
				wide.append(card.get_combined_minimum_size().x)
				for l: Label in card.find_children("*", "Label", true, false):
					named += int(l.text == String(tables[lang.code].get_message(D.DIFFICULTY[wide.size() - 1].name)))
		check(lang.name + ": every slot names its difficulty and stays 290 wide", named == 3 and wide == [290.0, 290.0, 290.0],
			"%d %s" % [named, wide])
		hud.saves_card.ask_mode(game.saves.active)
		_fits(lang.name + ": Mission or Endless card", hud.saves_card.mode_panel)
		game.station_vehicles.assign(["", ""])  # both kinds missing: the longest warning
		hud.bay_shop.fill_warning(hud.saves_card.mode_warning, true)
		for i in 3:  # the text wraps once the containers are laid out
			await runner.process_frame
		_fits(lang.name + ": ... with the missing vehicle warning", hud.saves_card.mode_panel)
		hud._open_station()
		for i in 3:
			await runner.process_frame
		var with_warning: Vector2 = hud.station_panel.get_combined_minimum_size()
		hud.bay_shop.station_warning.visible = false
		check(lang.name + ": the warning makes the Station card no wider, and it fits its height",
			with_warning.x <= hud.station_panel.get_combined_minimum_size().x and with_warning.y <= 640.0, str(with_warning))
		# The buttons of the bays line up: prices of different lengths, an empty bay, a sale to confirm.
		game.station_vehicles.assign(["engine_horse", "ladder", ""])
		for confirm in ["", "sell1"]:
			hud.confirm_key = confirm
			hud.confirm_ms = Time.get_ticks_msec()
			hud.bay_shop.station_sig = ""
			hud.bay_shop.refresh_station()
			for i in 3:
				await runner.process_frame
			var swaps := {}
			var lasts := {}
			var count := 0
			for b: Button in hud.bay_shop.station_box.find_children("*", "Button", true, false):
				if b.get_parent() is GridContainer and not b.get_parent().is_queued_for_deletion():
					count += 1
					(swaps if b.has_meta("swap") else lasts)[Vector2(b.global_position.x, b.size.x)] = true
			check("%s: the Station card's buttons line up%s" % [lang.name, " while a sale waits for its second tap" if confirm else ""],
				count == 5 and swaps.size() == 1 and lasts.size() == 1, "%d %s %s" % [count, swaps.keys(), lasts.keys()])
		hud.confirm_key = ""
		hud.settings_card.open()
		_fits(lang.name + ": Settings card", hud.settings_panel)
		hud.close_cards()
	for f in DirAccess.get_files_at(sv.dir):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(sv.dir.path_join(f)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(sv.dir))
	sv.dir = old_dir
	game.settings.values.language = "en"
	game.settings.apply()
	game._rebuild_hud(false)
	check("back in English for the other suites", TranslationServer.get_locale() == "en"
		and game.hud.settings_card.language_buttons[1].button_pressed)


## The card's content needs no more room than the frame it was given, give or take a
## pixel of rounding (German runs longer).
func _fits(what: String, card: Control) -> void:
	var frame := Vector2(card.offset_right - card.offset_left, card.offset_bottom - card.offset_top)
	var need := card.get_combined_minimum_size()
	check(what + " fits its frame", need.x <= frame.x + 2.0 and need.y <= frame.y + 2.0, "%s in %s" % [need, frame])


## The %-placeholders of a text, in order ("%s", "%d", "%02d"; "%%" is a plain percent sign).
static func _placeholders(text: String) -> Array:
	var out: Array = []
	var re := RegEx.create_from_string("%[-0-9.]*[sdfx%]")
	for m in re.search_all(text):
		if m.get_string() != "%%":
			out.append(m.get_string())
	return out


static func _scripts(dir: String) -> Array:
	var out: Array = []
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		out += _scripts(dir.path_join(d))
	return out
