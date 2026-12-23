extends RefCounted
## The Settings card for hud.gd, opened from the main menu and from a shift's menu sheet:
## for this device, the same in every save. A shift pauses and dims while it is open.
## Three columns (Sound, Screen, Helpers), each row with a name and one line saying what
## it does. The strip at the bottom is about the picks that belong to a save: the difficulty (also in
## a running shift), and a note that points to New game for the others.
## The language flags sit in the header, beside the close button.
## Seven taps on its logo switch debug on or off (hud.on_settings_logo).
## Holds hud as `hud` (its panel, menu colours and widget helpers) and main as `game`.

const D = preload("res://scripts/core/game_data.gd")
const Icons = preload("res://scripts/ui/icons.gd")

var hud: CanvasLayer
var game: Node
var layer: Control             # full screen, holds the dimmer and the card
var dim: ColorRect             # over the shift behind the card: takes its clicks
var sliders: Dictionary = {}   # setting key -> HSlider
var switches: Dictionary = {}  # setting key -> its switch Button
var log_tiles: Array[Button] = []  # one tile per Settings.RadioLog value, in order
var difficulty_tiles: Array[Button] = []  # one tile per D.DIFFICULTY entry, in order
var difficulty_box: Control    # ... with their name and note; hidden while there is nothing to pick for
var save_note: Control         # in its place then: where the picks of a save are made
var help_button: Button        # opens the help card in place of this one
var language_buttons: Array[Button] = []  # one flag tile per Settings.LANGUAGES entry, in order
var _was_paused := false       # the shift was paused before the card opened


## hud.setup(g) sets game before the card is built.
func _init(h: CanvasLayer) -> void:
	hud = h


func build() -> void:
	layer = Control.new()
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.theme = hud.menu_theme()
	hud.root.add_child(layer)
	hud.place(layer, 0, 0, 1, 1, 0, 0, 0, 0)
	dim = ColorRect.new()
	dim.color = Color(0.03, 0.05, 0.12, 0.6)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.visible = false
	layer.add_child(dim)
	hud.place(dim, 0, 0, 1, 1, 0, 0, 0, 0)
	var made: Array = hud.menu_card(tr("settings.title"), "gear", 1180, 710, layer)
	hud.settings_panel = made[0]
	var v: VBoxContainer = made[1]
	var head: HBoxContainer = v.get_child(0)
	var st = game.settings
	_language_row(head)
	# The logo: 7 taps switch the debug modal on or off (for exported games and tablets).
	var logo: TextureRect = head.get_child(0)
	logo.mouse_filter = Control.MOUSE_FILTER_STOP
	logo.gui_input.connect(hud.on_settings_logo)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 16)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(cols)
	# Sound
	var snd := _column(cols, "sound", tr("settings.sound.title"))
	for row in [["vol_all", tr("settings.sound.all.name"), tr("settings.sound.all.note")],
			["vol_fx", tr("settings.sound.fx.name"), tr("settings.sound.fx.note")],
			["vol_music", tr("settings.sound.music.name"), tr("settings.sound.music.note")]]:
		_text(snd, row[1], row[2])
		_slider(snd, "", row[0])
	# Screen
	var scr := _column(cols, "picture", tr("settings.screen.title"))
	_text(scr, tr("settings.screen.look.name"), tr("settings.screen.look.note"))
	var looks: Array = []
	for k in st.QUALITY.size():
		looks.append(["quality_%d" % k, [tr("settings.screen.look.fastest"), tr("settings.screen.look.fast"), tr("common.normal"), tr("settings.screen.look.pretty")][k], 15])
	_tile_row(scr, looks, int(st.get_value("quality")), func(k: int): st.set_value("quality", k))
	_text(scr, tr("settings.screen.button_size.name"), tr("settings.screen.button_size.note"))
	_tile_row(scr, [["", "Aa", 18], ["", "Aa", 26], ["", "Aa", 34]], int(st.get_value("ui_size")),
		func(k: int): st.set_value("ui_size", k))
	_switch_row(scr, "fullscreen", tr("settings.screen.fullscreen.name"), tr("settings.screen.fullscreen.note"))
	# Helpers
	var hlp := _column(cols, "hand", tr("settings.helpers.title"))
	_switch_row(hlp, "arrows", tr("settings.helpers.arrows.name"), tr("settings.helpers.arrows.note"))
	_switch_row(hlp, "labels", tr("settings.helpers.labels.name"), tr("settings.helpers.labels.note"))
	_text(hlp, tr("settings.helpers.radio_log.name"), tr("settings.helpers.radio_log.note"))
	log_tiles = _tile_row(hlp, [["log_hidden", tr("settings.helpers.radio_log.hidden"), 15],
			["log_menu", tr("settings.helpers.radio_log.menu"), 15],
			["log_new", tr("settings.helpers.radio_log.new"), 15],
			["log_problems", tr("settings.helpers.radio_log.problems"), 15]],
		int(st.get_value("radio_log")), _pick_log)
	_switch_row(hlp, "info", tr("settings.helpers.info.name"), tr("settings.helpers.info.note"))
	_switch_row(hlp, "read_aloud", tr("settings.helpers.read_aloud.name"), tr("settings.helpers.read_aloud.note"))
	help_button = Button.new()
	help_button.text = tr("settings.helpers.help")
	help_button.icon = Icons.tex("help", 32)
	help_button.focus_mode = Control.FOCUS_NONE
	help_button.custom_minimum_size = Vector2(0, hud.TOUCH_MIN)
	help_button.add_theme_font_size_override("font_size", 18)
	help_button.pressed.connect(func():
		hud.close_cards()
		hud.toggle_help())
	hlp.add_child(help_button)
	# The picks that belong to a save.
	var foot := PanelContainer.new()
	var fs: StyleBoxFlat = hud.menu_box(Color(0.92, 0.95, 1.0), 14, Color.WHITE, 0, Color(0, 0, 0, 0), 0)
	fs.content_margin_left = 14
	fs.content_margin_right = 14
	fs.content_margin_top = 6
	fs.content_margin_bottom = 6
	foot.add_theme_stylebox_override("panel", fs)
	v.add_child(foot)
	var strip := VBoxContainer.new()
	foot.add_child(strip)
	_difficulty_row(strip)
	var fh := HBoxContainer.new()
	save_note = fh
	fh.add_theme_constant_override("separation", 10)
	strip.add_child(fh)
	hud.icon_rect(fh, "help", 26)
	var fl: Label = hud.label(fh, 16)
	fl.text = tr("settings.note.per_save")
	fl.add_theme_color_override("font_color", Color(0.11, 0.31, 0.58))
	_refresh_difficulty()


## The difficulty of the active save: name and note on the left, a flame tile per level on the right.
func _difficulty_row(parent: Control) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	parent.add_child(h)
	difficulty_box = h
	var text := _text(h, tr("settings.difficulty.name"), tr("settings.difficulty.note"))
	text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var levels: Array = []
	for k in D.DIFFICULTY.size():
		levels.append(["diff_%d" % mini(k + 1, 3), tr(D.DIFFICULTY[k].name), 15])
	difficulty_tiles = _tile_row(h, levels, game.picked_difficulty(), game.change_difficulty)
	for b in difficulty_tiles:
		b.custom_minimum_size.x = 130


## The picker shows the save's difficulty as it is now, or makes room for the note where none can be picked
## (main.can_change_difficulty).
func _refresh_difficulty() -> void:
	difficulty_box.visible = game.can_change_difficulty()
	save_note.visible = not difficulty_box.visible
	difficulty_tiles[game.picked_difficulty()].button_pressed = true


func _column(parent: Control, icon: String, title: String) -> VBoxContainer:
	var box := PanelContainer.new()
	var sb: StyleBoxFlat = hud.menu_box(Color.WHITE, 18, Color.WHITE, 0, Color(0, 0, 0, 0), 0)
	sb.set_content_margin_all(16)
	box.add_theme_stylebox_override("panel", sb)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(box)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	box.add_child(v)
	_head(v, icon, title)
	return v


## A setting's name and one line on what it does.
func _text(parent: Control, title: String, note: String) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", -6)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(v)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 4)
	v.add_child(gap)
	hud.label(v, 18).text = title
	var n: Label = hud.label(v, 14)
	n.text = note
	n.add_theme_color_override("font_color", hud.MENU_MUTED)
	return v


## Another way to show the radio messages; a log left open closes.
func _pick_log(k: int) -> void:
	game.settings.set_value("radio_log", k)
	hud.close_log()


## A row of equal tiles (picture and/or text), one picked at a time. Returns the tiles.
func _tile_row(parent: Control, items: Array, selected: int, cb: Callable) -> Array[Button]:
	var out: Array[Button] = []
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	var group := ButtonGroup.new()
	for k in items.size():
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = k == selected
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, 68)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.text = items[k][1]
		b.add_theme_font_size_override("font_size", items[k][2])
		if items[k][0] != "":
			b.icon = Icons.tex(items[k][0], 34)
			b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
			b.custom_minimum_size = Vector2(0, 80)
		_tile_look(b)
		b.pressed.connect(cb.bind(k))
		row.add_child(b)
		out.append(b)
	return out


## White tile, red frame while picked (_tile_row and the language flags).
func _tile_look(b: Button) -> void:
	b.add_theme_stylebox_override("normal", hud.menu_box(Color.WHITE, 14, hud.MENU_LINE, 2, Color(0, 0, 0, 0), 0))
	b.add_theme_stylebox_override("hover", hud.menu_box(Color(1.0, 0.97, 0.92), 14, hud.MENU_LINE, 2, Color(0, 0, 0, 0), 0))
	var on: StyleBoxFlat = hud.menu_box(hud.MENU_RED.lerp(Color.WHITE, 0.88), 14, hud.MENU_RED, 4, Color(0, 0, 0, 0), 0)
	b.add_theme_stylebox_override("pressed", on)
	b.add_theme_stylebox_override("hover_pressed", on)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	hud.dark_pressed_text(b)


## Language picker in the card's header, before the close button: one tile per language
## showing only its flag (players may not read yet); the current one is picked.
## Picking another one rebuilds the menu in that language (main.set_language).
func _language_row(head: HBoxContainer) -> void:
	var st = game.settings
	var group := ButtonGroup.new()
	language_buttons.clear()
	for lang in st.LANGUAGES:
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = lang.code == str(st.get_value("language"))
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, hud.TOUCH_MIN)
		b.icon = Icons.tex(lang.icon, 40)
		b.tooltip_text = lang.name
		b.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED  # a language's own name stays as it is
		_tile_look(b)
		b.pressed.connect(func(): game.set_language(lang.code))
		head.add_child(b)
		head.move_child(b, head.get_child_count() - 2)
		language_buttons.append(b)


## Name, what it does, and an on/off switch on the right.
func _switch_row(parent: Control, key: String, title: String, note: String) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	parent.add_child(h)
	_text(h, title, note)
	var sw := Button.new()
	sw.toggle_mode = true
	sw.focus_mode = Control.FOCUS_NONE
	sw.custom_minimum_size = Vector2(88, 52)
	sw.size_flags_vertical = Control.SIZE_SHRINK_END
	sw.tooltip_text = title
	sw.add_theme_stylebox_override("normal", hud.menu_box(Color(0.88, 0.83, 0.75), 999, Color.WHITE, 0, Color(0, 0, 0, 0), 0))
	sw.add_theme_stylebox_override("hover", hud.menu_box(Color(0.85, 0.8, 0.72), 999, Color.WHITE, 0, Color(0, 0, 0, 0), 0))
	var green: StyleBoxFlat = hud.menu_box(Color(0.18, 0.64, 0.29), 999, Color.WHITE, 0, Color(0, 0, 0, 0), 0)
	sw.add_theme_stylebox_override("pressed", green)
	sw.add_theme_stylebox_override("hover_pressed", green)
	sw.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var knob := Panel.new()
	knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	knob.add_theme_stylebox_override("panel", hud.menu_box(Color.WHITE, 999, Color.WHITE, 0, Color(0, 0, 0, 0.2), 2))
	sw.add_child(knob)
	var place := func(on: bool):
		knob.position = Vector2(42 if on else 6, 6)
		knob.size = Vector2(40, 40)
	sw.toggled.connect(func(on: bool):
		place.call(on)
		game.settings.set_value(key, on))
	sw.button_pressed = bool(game.settings.get_value(key))
	place.call(sw.button_pressed)
	h.add_child(sw)
	switches[key] = sw


func _head(parent: Control, icon: String, text: String) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	parent.add_child(h)
	hud.icon_rect(h, icon, 36)
	hud.label(h, 22).text = text


## A big touch slider (0..1) with a picture of what it sets.
func _slider(parent: Control, icon: String, key: String) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	parent.add_child(h)
	if icon != "":
		var ic: TextureRect = hud.icon_rect(h, icon, 48)
		ic.custom_minimum_size = Vector2(56, 56)
	var sl := HSlider.new()
	sl.min_value = 0.0
	sl.max_value = 1.0
	sl.step = 0.05
	sl.value = float(game.settings.get_value(key))
	sl.focus_mode = Control.FOCUS_NONE
	sl.custom_minimum_size = Vector2(0, 56)
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sl.add_theme_icon_override("grabber", Icons.tex("knob", 44))
	sl.add_theme_icon_override("grabber_highlight", Icons.tex("knob", 48))
	var track: StyleBoxFlat = hud.menu_box(Color(0.88, 0.82, 0.74), 999, Color.WHITE, 0, Color(0, 0, 0, 0), 0)
	track.content_margin_top = 8
	track.content_margin_bottom = 8
	sl.add_theme_stylebox_override("slider", track)
	var fill: StyleBoxFlat = hud.menu_box(hud.MENU_RED, 999, Color.WHITE, 0, Color(0, 0, 0, 0), 0)
	fill.content_margin_top = 8
	fill.content_margin_bottom = 8
	sl.add_theme_stylebox_override("grabber_area", fill)
	sl.add_theme_stylebox_override("grabber_area_highlight", fill)
	sl.value_changed.connect(func(v: float): game.settings.set_value(key, v))
	h.add_child(sl)
	sliders[key] = sl


func open() -> void:
	hud.close_cards()
	if game.in_mission():
		_was_paused = game.paused
		game.paused = true
		dim.visible = true
	for key in switches:  # a key (I) may have changed one since
		switches[key].button_pressed = bool(game.settings.get_value(key))
	_refresh_difficulty()
	hud.settings_panel.visible = true
	hud.card_shown(true)


## Hide the card (hud.close_cards); the shift goes on as it was before.
func close() -> void:
	if hud.settings_panel.visible and dim.visible and game.in_mission():
		game.paused = _was_paused
	dim.visible = false
	hud.settings_panel.visible = false
