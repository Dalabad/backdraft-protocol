extends RefCounted
## The in-game controls for hud.gd: the top bar (pause, money / clock / saved / fires
## chips, slow and fast, the red alarm tag), the menu sheet behind the yellow button
## (radio log, info, help, sound, End shift; the pinch / twist reminder) and the unit
## buttons bottom right (agent, crew type, to station, let go).
## Holds hud as `hud` (the panels it shows and hides, colours, widget helpers) and main
## as `game`. hud keeps the panel vars (top_bar, controls, menu_button, hud_menu,
## mute_button, end_shift_button, action_panel); the chips and buttons live here.

const D = preload("res://scripts/core/game_data.gd")
const Icons = preload("res://scripts/ui/icons.gd")

## The top bar's numbers keep the room of these, so it does not change its width while they count.
const MONEY_ROOM := "$999.999"
const CLOCK_ROOM := "00:00"
const COUNT_ROOM := "99"
const CHIP_FONT := 28

var hud: CanvasLayer
var game: Node
var money_label: Label            # top bar chips
var clock_label: Label
var clock_icon: TextureRect
var saved_label: Label
var fires_label: Label
var alarm_label: Label            # red tag under the top bar
var star_chip: PanelContainer     # endless, beside it: stars earned this shift ...
var star_label: Label
var star_bar: ProgressBar         # ... and how far the next one is
var pause_button: Button
var slow_button: Button
var ff_button: Button
var action_title: Label
var agent_buttons: Array[Button] = []
var role_buttons: Array[Button] = []   # [rescue, attack]
var home_button: Button                 # sends the selected unit back to the station
var mode_buttons: Array[Button] = []   # the ladder truck's [rescue, attack] mode (board Ladder 4: 60 px)
var water_icon: TextureRect             # ... and its water: pipe lit, or grey and dripping
var legs_button: Button                 # ... and on Normal and harder its Legs [G] and Board [B] steps
var board_button: Button
var action_sig := ""              # selection as last drawn: restyle only when it changes


## hud.setup(g) sets game before anything is built.
func _init(h: CanvasLayer) -> void:
	hud = h


## Top bar: pause, then a navy chip strip with a gold rim (money, clock,
## people saved, fires), then slow and fast; the shift's alarm count on a red tag below.
func build_top_bar() -> void:
	hud.top_bar = PanelContainer.new()
	hud.top_bar.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	hud.top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.root.add_child(hud.top_bar)
	hud.place(hud.top_bar, 0.5, 0, 0.5, 0, 0, 12, 0, 12)
	hud.top_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.top_bar.add_child(v)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(row)
	pause_button = round_button(row, "pause", 62, hud.MENU_RED, Callable(game, "toggle_pause"), tr("controls.pause"))
	var chips := PanelContainer.new()
	var csb: StyleBoxFlat = hud.menu_box(hud.HUD_NAVY, 20, hud.HUD_GOLD, 3, hud.HUD_DEEP, 6)
	csb.content_margin_left = 4
	csb.content_margin_right = 4
	csb.content_margin_top = 2
	csb.content_margin_bottom = 2
	chips.add_theme_stylebox_override("panel", csb)
	chips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(chips)
	var ch := HBoxContainer.new()
	ch.add_theme_constant_override("separation", 0)
	ch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chips.add_child(ch)
	money_label = _chip(ch, "coin", hud.HUD_GOLD, false)[1]
	var clk: Array = _chip(ch, "moon", Color.WHITE, false)
	clock_icon = clk[0]
	clock_label = clk[1]
	saved_label = _chip(ch, "person", Color(0.62, 0.94, 0.6), false)[1]
	fires_label = _chip(ch, "fire_normal", Color(1.0, 0.7, 0.35), true)[1]
	_set_number(money_label, "", MONEY_ROOM)
	_set_number(clock_label, "", CLOCK_ROOM)
	_set_number(saved_label, "", COUNT_ROOM)
	_set_number(fires_label, "", COUNT_ROOM)
	slow_button = round_button(row, "slow", 52, hud.HUD_NAVY_LIGHT, Callable(game, "toggle_slowmo"), tr("controls.slow"))
	ff_button = round_button(row, "fast", 52, hud.HUD_NAVY_LIGHT, Callable(game, "toggle_fast_forward"), tr("controls.fast"))
	var tag := PanelContainer.new()
	var tsb: StyleBoxFlat = hud.menu_box(hud.MENU_RED, 999, hud.HUD_INK, 3, Color(0.29, 0.03, 0.02), 4)
	tsb.content_margin_left = 18
	tsb.content_margin_right = 18
	tag.add_theme_stylebox_override("panel", tsb)
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var under := HBoxContainer.new()
	under.add_theme_constant_override("separation", 10)
	under.alignment = BoxContainer.ALIGNMENT_CENTER
	under.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(under)
	under.add_child(tag)
	alarm_label = hud.hud_label(tag, 19, hud.HUD_GOLD)
	_build_star_chip(under)


## Endless: a small navy pill with the stars earned this shift out of the most a shift can
## earn, and a bar that fills over the five minutes to the next one.
func _build_star_chip(parent: Control) -> void:
	star_chip = PanelContainer.new()
	var sb: StyleBoxFlat = hud.menu_box(hud.HUD_NAVY, 999, hud.HUD_GOLD, 3, hud.HUD_DEEP, 4)
	sb.content_margin_left = 10
	sb.content_margin_right = 14
	star_chip.add_theme_stylebox_override("panel", sb)
	star_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(star_chip)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	star_chip.add_child(h)
	hud.icon_rect(h, "star", 24)
	star_label = hud.hud_label(h, 19, Color.WHITE)
	star_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	star_bar = ProgressBar.new()
	star_bar.max_value = 1.0
	star_bar.step = 0.0
	star_bar.show_percentage = false
	star_bar.custom_minimum_size = Vector2(70, 12)
	star_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	star_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	star_bar.add_theme_stylebox_override("background", hud.menu_box(hud.HUD_DEEP, 6, hud.HUD_INK, 2, Color(0, 0, 0, 0), 0))
	star_bar.add_theme_stylebox_override("fill", hud.menu_box(hud.HUD_GOLD, 6, hud.HUD_INK, 2, Color(0, 0, 0, 0), 0))
	h.add_child(star_bar)
	star_chip.visible = false


func _refresh_star_chip() -> void:
	star_chip.visible = game.earns_endless_stars()
	if not star_chip.visible:
		return
	var c = game.career
	star_label.text = "%d / %d" % [c.shift_stars, D.ENDLESS_STAR_CAP]
	star_bar.visible = c.shift_stars < D.ENDLESS_STAR_CAP
	star_bar.value = c.block_progress(game.play_time)


## One chip of the top bar: a picture and a number, a thin gold line after it.
func _chip(parent: Control, icon: String, col: Color, last: bool) -> Array:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 12)
	m.add_theme_constant_override("margin_right", 14)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(m)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_child(h)
	var ic: TextureRect = hud.icon_rect(h, icon, 30)
	ic.custom_minimum_size = Vector2(30, 46)
	var l: Label = hud.hud_label(h, CHIP_FONT, col)
	if not last:
		var line := ColorRect.new()
		line.color = Color(hud.HUD_GOLD.r, hud.HUD_GOLD.g, hud.HUD_GOLD.b, 0.3)
		line.custom_minimum_size = Vector2(2, 0)
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		parent.add_child(line)
	return [ic, l]


## Show `text` in a top bar chip that keeps at least the room of `room`. The font's digits differ in width,
## so the room is measured with its widest digit in every place. A longer number widens the chip once.
func _set_number(l: Label, text: String, room := "") -> void:
	l.text = text
	if maxi(text.length(), room.length()) <= int(l.get_meta("room", 0)):
		return
	var longest := text if text.length() > room.length() else room
	l.set_meta("room", longest.length())
	l.custom_minimum_size.x = maxf(l.custom_minimum_size.x, _widest(longest))


## Width of `text` in the chips' font with every digit as wide as the widest one.
func _widest(text: String) -> float:
	var font: Font = hud.LOGO_FONT
	var best := 0.0
	for d in 10:
		var s := ""
		for ch in text:
			s += str(d) if ch.is_valid_int() else ch
		best = maxf(best, font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, CHIP_FONT).x)
	return ceilf(best)


## Round in-game button: a picture on a coloured disc with a dark rim and a drop shadow.
## A gold rim marks it as on (ring).
func round_button(parent: Control, icon: String, d: int, col: Color, cb: Callable, tip := "") -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(d, d)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.focus_mode = Control.FOCUS_NONE
	b.icon = Icons.tex(icon, int(d * 0.52))
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.tooltip_text = tip if tip != "" else icon.capitalize()
	b.set_meta("col", col)
	_round_styles(b, false)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _round_styles(b: Button, on: bool) -> void:
	var col: Color = b.get_meta("col")
	var d := int(b.custom_minimum_size.x)
	for st in ["normal", "hover", "pressed", "hover_pressed"]:
		var c: Color = col.lightened(0.12) if st == "hover" else (col.darkened(0.1) if st.begins_with("pressed") or st == "hover_pressed" else col)
		b.add_theme_stylebox_override(st, hud.menu_box(c, d / 2, hud.HUD_GOLD if on else hud.HUD_INK, 5 if on else 3, hud.HUD_DEEP, 2 if st == "pressed" else 4))


## Gold rim on (pause, slow or fast is active); only restyles when it changes.
func ring(b: Button, on: bool) -> void:
	if b.get_meta("on", false) == on:
		return
	b.set_meta("on", on)
	_round_styles(b, on)


func refresh_top() -> void:
	_set_number(money_label, "$%s" % D.num(int(game.money)))
	_set_number(clock_label, game.clock_text())
	var hr: float = fmod(game.clock_hour(), 24.0)
	var sky := "moon" if hr < 6.5 or hr >= 20.5 else ("sunset" if hr >= 18.0 else "sun")
	if clock_icon.get_meta("sky", "") != sky:
		clock_icon.set_meta("sky", sky)
		clock_icon.texture = Icons.tex(sky, 30)
	_set_number(saved_label, str(game.victims_saved))
	_set_number(fires_label, str(game.grid.burning_count()))
	var alarms := (tr("top.alarms_endless") % game.alarms_run) if game.endless else (tr("top.alarms_left") % game.incident_dir.alarms_left())
	if game.alarm_waiting:
		alarms += tr("top.put_fire_out_first")
	alarm_label.text = alarms
	_refresh_star_chip()
	var paused: bool = game.paused
	if not pause_button.has_meta("paused") or pause_button.get_meta("paused") != paused:
		pause_button.set_meta("paused", paused)
		pause_button.icon = Icons.tex("play" if paused else "pause", 32)
	ring(pause_button, paused)
	ring(slow_button, game.manual_slow)
	ring(ff_button, game.fast_forward)


## Top left: one menu button. Its sheet holds what the old left column did (radio log,
## sound), the skill trees, Settings and End shift; zoom and turn are finger gestures (pinch, twist),
## shown as a reminder at the bottom of the sheet.
func build_menu_sheet() -> void:
	hud.controls = Control.new()
	hud.controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.root.add_child(hud.controls)
	hud.place(hud.controls, 0, 0, 0, 0, 0, 0, 0, 0)
	hud.menu_button = round_button(hud.controls, "menu", 66, hud.HUD_GOLD, _toggle_sheet, tr("controls.menu"))
	hud.menu_button.position = Vector2(18, 14)
	hud.star_badge(hud.menu_button, Vector2(4, 8))
	hud.hud_menu = PanelContainer.new()
	var sb: StyleBoxFlat = hud.menu_box(hud.HUD_NAVY, 22, hud.HUD_GOLD, 3, hud.HUD_DEEP, 6)
	sb.set_content_margin_all(12)
	hud.hud_menu.add_theme_stylebox_override("panel", sb)
	hud.hud_menu.custom_minimum_size = Vector2(270, 0)
	hud.hud_menu.position = Vector2(18, 96)
	hud.controls.add_child(hud.hud_menu)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	hud.hud_menu.add_child(v)
	hud.log_button = _sheet_row(v, "radio", tr("sheet.radio_log"), hud.toggle_log)
	hud.menu_trees_button = _sheet_row(v, "tree", tr("shift_done.skill_trees"), func(): hud.skill_trees.open())
	hud.star_badge(hud.menu_trees_button, Vector2(38, 26))
	_sheet_row(v, "gear", tr("settings.title"), hud.settings_card.open)
	hud.mute_button = _sheet_row(v, "sound", tr("sheet.sound"), Callable(game, "toggle_mute"))
	var line := ColorRect.new()
	line.color = Color(hud.HUD_GOLD.r, hud.HUD_GOLD.g, hud.HUD_GOLD.b, 0.4)
	line.custom_minimum_size = Vector2(0, 2)
	v.add_child(line)
	hud.end_shift_button = _sheet_row(v, "home", tr("sheet.end_shift"), Callable(game, "end_shift"), Color(0.77, 0.12, 0.09, 0.45))
	var hint := HBoxContainer.new()
	hint.add_theme_constant_override("separation", 10)
	v.add_child(hint)
	hud.icon_rect(hint, "hand", 40).custom_minimum_size = Vector2(44, 44)
	var hl: Label = hud.label(hint, 15)
	hl.add_theme_color_override("font_color", Color(0.85, 0.83, 0.78))
	hl.text = tr("sheet.gesture_hint")
	hud.hud_menu.visible = false


func _sheet_row(parent: Control, icon: String, text: String, cb: Callable, bg := Color(1, 1, 1, 0.08)) -> Button:
	var b := Button.new()
	b.text = text
	b.icon = Icons.tex(icon, 36)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, hud.TOUCH_MIN)
	b.add_theme_font_size_override("font_size", 20)
	b.add_theme_constant_override("h_separation", 12)
	for st in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(st, Color.WHITE)
	for st in ["normal", "hover", "pressed"]:
		var c: Color = bg if st == "normal" else Color(bg.r, bg.g, bg.b, bg.a + 0.12)
		var rsb: StyleBoxFlat = hud.menu_box(c, 14, c, 0, Color(0, 0, 0, 0), 0)
		rsb.set_content_margin_all(6)
		b.add_theme_stylebox_override(st, rsb)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.pressed.connect(func():
		hud.hud_menu.visible = false
		cb.call())
	parent.add_child(b)
	return b


func _toggle_sheet() -> void:
	hud.hud_menu.visible = not hud.hud_menu.visible


## Bottom right, above the job bar: what the selected unit can do, as round picture
## buttons (agent, crew type, back to the station, let go), the same as keys C, T, R, Esc.
## The one that is on wears a gold rim.
func build_action_panel() -> void:
	hud.action_panel = PanelContainer.new()
	var sb: StyleBoxFlat = hud.menu_box(hud.HUD_NAVY, 24, hud.HUD_GOLD, 3, hud.HUD_DEEP, 6)
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 10
	sb.content_margin_bottom = 12
	hud.action_panel.add_theme_stylebox_override("panel", sb)
	hud.root.add_child(hud.action_panel)
	hud.place(hud.action_panel, 1, 1, 1, 1, -16, hud.bar_top(), -16, hud.bar_top())
	hud.action_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	hud.action_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	hud.action_panel.add_child(v)
	action_title = hud.hud_label(v, 22, Color.WHITE)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	v.add_child(h)
	var agents := HBoxContainer.new()
	agents.add_theme_constant_override("separation", 10)
	h.add_child(agents)
	var agent_bg := [Color(0.6, 0.83, 1.0), Color(0.82, 0.95, 0.76), Color(0.9, 0.92, 0.96)]
	for a in D.AGENT_NAMES.size():
		var b := round_button(agents, Icons.agent(a), 64, agent_bg[a], Callable(game.station_mgr, "set_selected_agent").bind(a), tr(D.AGENT_NAMES[a]))
		agent_buttons.append(b)
	var roles := HBoxContainer.new()
	roles.add_theme_constant_override("separation", 10)
	h.add_child(roles)
	for r in ["rescue", "attack"]:
		var b := round_button(roles, r, 64, Color(1.0, 0.93, 0.8), Callable(game.station_mgr, "set_selected_role").bind(r), tr("role." + r) + " [T]")
		role_buttons.append(b)
	var modes := HBoxContainer.new()
	modes.add_theme_constant_override("separation", 10)
	h.add_child(modes)
	legs_button = round_button(modes, "ladder_legs", 60, Color(1.0, 0.93, 0.8), Callable(game.station_mgr, "ladder_legs"), tr("controls.legs"))
	board_button = round_button(modes, "ladder_board", 60, Color(1.0, 0.93, 0.8), Callable(game.station_mgr, "ladder_board"), tr("controls.board"))
	for r in ["rescue", "attack"]:
		var mb := round_button(modes, "mode_" + r, 60, Color(1.0, 0.93, 0.8), Callable(game.station_mgr, "set_selected_role").bind(r), tr("role." + r) + " [T]")
		mode_buttons.append(mb)
	water_icon = TextureRect.new()
	water_icon.custom_minimum_size = Vector2(52, 52)
	water_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	water_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	water_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	water_icon.tooltip_text = tr("controls.ladder_water")
	modes.add_child(water_icon)
	var line := ColorRect.new()
	line.color = Color(hud.HUD_GOLD.r, hud.HUD_GOLD.g, hud.HUD_GOLD.b, 0.4)
	line.custom_minimum_size = Vector2(2, 0)
	h.add_child(line)
	home_button = round_button(h, "home", 60, hud.MENU_RED, Callable(game, "return_selected"), tr("controls.to_station"))
	round_button(h, "let_go", 52, hud.HUD_NAVY_LIGHT, Callable(game, "deselect"), tr("controls.let_go"))
	hud.action_panel.visible = false


## The button the selected ladder truck waits for (ladder_job.next_step) swells and shrinks until pressed.
func pulse_next_step() -> void:
	var sel = game.selected if game.selected and is_instance_valid(game.selected) else null
	var need: String = sel.job.next_step() if sel != null and sel.get("ladder") != null else ""
	for b: Button in [legs_button, board_button]:
		var on := need == ("ladder_legs" if b == legs_button else "ladder_board")
		b.pivot_offset = b.size * 0.5
		b.scale = Vector2.ONE * (1.08 + 0.1 * sin(Time.get_ticks_msec() * 0.006) if on else 1.0)


## Show the action panel for the current selection (restyled only when it changes).
func refresh_actions() -> void:
	var act: Dictionary = game.station_mgr.selection_actions()
	var sel = game.selected if game.selected and is_instance_valid(game.selected) else null
	var sig := "%s|%d|%s|%d|%s|%s|%s%s%s%s%s" % [act.kind, act.agent, act.role, sel.get_instance_id() if sel else 0, hud.shop_panel.visible,
		act.get("water", ""), act.get("manual", false), act.get("legs", false), act.get("crew", false), act.get("can_board", false),
		act.get("gun", false)]
	if sig == action_sig:
		return
	action_sig = sig
	hud.action_panel.visible = sel != null and not hud.shop_panel.visible  # the shop opens in the same corner
	if sel == null:
		return
	action_title.text = sel.display_name().get_slice(" (", 0)
	# A carrier's rescue crew carries no hose: agents only for its attack crew (and the ladder's gun, while it is in use).
	var show_agents: bool = act.kind == "engine" or (act.kind in ["carrier", "ladder"] and act.role == "attack") or act.get("gun", false)
	agent_buttons[0].get_parent().visible = show_agents
	for a in agent_buttons.size():
		ring(agent_buttons[a], a == int(act.agent))
		agent_buttons[a].tooltip_text = tr(D.AGENT_NAMES[a]) + (" [C]" if a == game.next_agent(int(act.agent)) and int(act.agent) >= 0 else "")
	agent_buttons[D.Agent.CO2].visible = game.incident_on("electric")  # CO2 comes with electrical fires
	role_buttons[0].get_parent().visible = act.kind == "carrier"
	mode_buttons[0].get_parent().visible = act.kind == "ladder"
	ring(mode_buttons[0], act.role == "rescue")
	ring(mode_buttons[1], act.role == "attack")
	water_icon.texture = Icons.tex("pipe" if act.get("water", "") == "wet" else "pipe_dry", 52)
	# Easy sets up by itself: Legs and Board show once they are down / aboard, to pack up.
	legs_button.visible = act.get("manual", false) or act.get("legs", false)
	board_button.visible = act.get("manual", false) or act.get("crew", false)
	ring(legs_button, act.get("legs", false))
	ring(board_button, act.get("crew", false))
	# Board waits for the legs: dimmed (still tappable, the callout says why) until they are down.
	board_button.modulate.a = 1.0 if act.get("can_board", false) or act.get("crew", false) else 0.45
	ring(role_buttons[0], act.role == "rescue")
	ring(role_buttons[1], act.role == "attack")
