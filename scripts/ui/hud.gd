extends CanvasLayer
## All UI, built in code: top status bar, tool bar, info panel,
## radio callout log (doubles as subtitles), menu, help and end screens.

const D = preload("res://scripts/core/game_data.gd")

const HELP_TEXT := """CONTROLS
  WASD / arrows   pan camera        Mouse wheel / + -   zoom
  Hold middle mouse + drag sideways   turn the camera to see other sides
  Arrows on the screen edge point to fires out of view: click one to jump there
  R   send the selected unit back to the fire station (removed there, full refund)
  Crew vans: click to select, right-click to move them; right-click a van with a crew selected to load them
  1-3   deploy a Water / Foam / CO2 hose crew (left-click a road or yard tile)
  4     dispatch Fire Engine         5   dispatch Rescue Crew
  Left-click a crew or engine to select it, right-click a tile to move it
  Hose crews roll up, walk over and set up again: move them to the next fire
  Everything you buy rolls out of the FIRE STATION and heads to the spot you clicked:
  hose and rescue crews ride in a transport van that parks at the nearest kerb, then they walk
  Right-click a victim with a Crew selected to rescue them (crews only enter that building):
  they carry the victim out on a stretcher to the kerb, then an ambulance picks them up
  Fire Engines carry all three agents and always use the right one

WATER SUPPLY
  Crews and engines first go to a water source within 8 tiles of their spot,
  couple up, then lay the hose back to their spot. Only then can crews spray.
  Engines carry a 20s tank: they park and spray from it right away while a crew member
  walks to the source and lays the line back, then climbs aboard. Hooked up they spray
  without limit. Empty tank: the engine drives to the source itself to hook up or refill.
  Moving within hose reach of the same source? They drag the charged line along.
  Sources: red hydrants (2 lines), ponds (2), a hooked-up engine (3),
  or a tap on another crew's charged line (2). Moving a source cuts the crews behind it.
  V     dismiss hovered hose crew (50%)    Esc / right-click   cancel tool
  F     fast-forward x4 between alarms (drops back to 1x on a new alarm)
  Space slow-motion (also automatic while a build tool is active)
  P     pause                         F1  toggle this help
  L     show / hide the radio log history (latest messages fade out on their own)

READ THE FIRE BEFORE YOU COMMIT
  Clean flames            Normal (wood, paper) -> Water. Anything helps.
  Heavy black smoke       Oil / grease         -> Foam.  WATER SPREADS IT.
  Blue electric sparks    Electrical           -> CO2.   Water and foam make it worse.
Hose crews spray the hottest fire in range that their agent knocks down, and
hold fire on types their agent would make worse. Engines always match the fire.
Only a limited number of fires burn at once: new alarms wait until you clear one.

Win: survive the outbreaks and put every fire out.
Lose: too many victims lost or buildings collapsed."""

const FireIndicatorsScript = preload("res://scripts/ui/fire_indicators.gd")

var game: Node
var fire_indicators: Control  # arrows to fires outside the view
var root: Control
var top_label: Label
var info_label: Label
var log_label: Label
var toolbar: PanelContainer
var info_panel: PanelContainer
var log_panel: PanelContainer
var menu_panel: PanelContainer
var menu_best: Label
var end_panel: PanelContainer
var end_title: Label
var end_body: Label
var help_panel: PanelContainer
var tool_buttons := {}
var ff_button: Button
var end_shift_button: Button  # endless mode only
var callouts: Array[String] = []
var callout_ms: Array[int] = []  # real time each callout arrived
var log_expanded := false        # L: show the full history instead of just the latest
const LOG_SHOW_SECS := 8.0       # a callout stays on screen this long (real time)
const LOG_FADE_SECS := 1.5       # then fades out over this long
const LOG_RECENT := 4            # at most this many lines while collapsed
const LOG_HISTORY := 10


func setup(g: Node) -> void:
	game = g
	root = Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(root, 0, 0, 1, 1, 0, 0, 0, 0)
	add_child(root)

	# Below every panel, so the HUD stays clickable over an arrow.
	fire_indicators = FireIndicatorsScript.new()
	root.add_child(fire_indicators)
	fire_indicators.setup(game)

	var top := _panel(root)
	_place(top, 0, 0, 1, 0, 8, 6, -8, 44)
	top_label = _label(top, 20)

	toolbar = _panel(root)
	_place(toolbar, 0, 1, 1, 1, 8, -66, -8, -6)
	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 8)
	toolbar.add_child(hb)
	for t in D.TOOL_INFO:
		var info: Dictionary = D.TOOL_INFO[t]
		var b := Button.new()
		b.text = "[%s] %s  $%d" % [info.key, info.name, info.cost]
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(220, 44)
		b.pressed.connect(Callable(game, "select_tool").bind(t))
		hb.add_child(b)
		tool_buttons[t] = b
	ff_button = Button.new()
	ff_button.text = "[F] Fast-forward"
	ff_button.focus_mode = Control.FOCUS_NONE
	ff_button.custom_minimum_size = Vector2(200, 44)
	ff_button.pressed.connect(Callable(game, "toggle_fast_forward"))
	hb.add_child(ff_button)
	end_shift_button = Button.new()
	end_shift_button.text = "End shift"
	end_shift_button.focus_mode = Control.FOCUS_NONE
	end_shift_button.custom_minimum_size = Vector2(140, 44)
	end_shift_button.pressed.connect(Callable(game, "end_shift"))
	hb.add_child(end_shift_button)

	info_panel = _panel(root)
	_place(info_panel, 1, 0, 1, 0, -360, 54, -8, 54)
	info_label = _label(info_panel, 16)
	info_label.custom_minimum_size = Vector2(340, 0)
	info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	log_panel = _panel(root)
	# Anchored to the bottom-left above the toolbar, grows upward only as far as its text.
	_place(log_panel, 0, 1, 0, 1, 8, -76, 500, -76)
	log_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	log_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE  # clicks go through to the map
	var lsb := log_panel.get_theme_stylebox("panel") as StyleBoxFlat
	lsb.bg_color.a = 0.55
	lsb.set_content_margin_all(6)
	log_label = _label(log_panel, 14)
	log_label.custom_minimum_size = Vector2(480, 0)
	log_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	log_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	log_label.mouse_filter = Control.MOUSE_FILTER_IGNORE

	menu_panel = _panel(root)
	_place(menu_panel, 0.5, 0.5, 0.5, 0.5, -380, -330, 380, 330)
	var mv := VBoxContainer.new()
	mv.add_theme_constant_override("separation", 10)
	menu_panel.add_child(mv)
	var title := _label(mv, 44)
	title.text = "BACKDRAFT PROTOCOL"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var sub := _label(mv, 16)
	sub.text = "Different fires need different solutions. Read the fire, then commit.\nPick a time of day, then a difficulty to start the mission."
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# Time of day: one toggle button per option.
	var th := HBoxContainer.new()
	th.alignment = BoxContainer.ALIGNMENT_CENTER
	th.add_theme_constant_override("separation", 8)
	mv.add_child(th)
	var tl := _label(th, 16)
	tl.text = "Time of day:"
	var group := ButtonGroup.new()
	game.time_of_day = game.load_time_of_day()
	for k in D.TIME_OF_DAY.size():
		var tb := Button.new()
		tb.text = D.TIME_OF_DAY[k].name
		tb.toggle_mode = true
		tb.button_group = group
		tb.button_pressed = k == game.time_of_day
		tb.custom_minimum_size = Vector2(120, 36)
		tb.focus_mode = Control.FOCUS_NONE
		tb.pressed.connect(Callable(game, "set_time_of_day").bind(k))
		th.add_child(tb)
	# Mode: standard mission (fixed alarms, ends when all fires are out) or endless.
	var mh2 := HBoxContainer.new()
	mh2.alignment = BoxContainer.ALIGNMENT_CENTER
	mh2.add_theme_constant_override("separation", 8)
	mv.add_child(mh2)
	var ml := _label(mh2, 16)
	ml.text = "Mode:"
	var mgroup := ButtonGroup.new()
	game.endless = game.load_endless()
	for k in 2:
		var mb := Button.new()
		mb.text = ["Mission", "Endless"][k]
		mb.tooltip_text = ["A fixed run of alarms: put out the last fire to win.",
			"Alarms never stop and come faster: last as long as you can. End the shift any time."][k]
		mb.toggle_mode = true
		mb.button_group = mgroup
		mb.button_pressed = (k == 1) == game.endless
		mb.custom_minimum_size = Vector2(120, 36)
		mb.focus_mode = Control.FOCUS_NONE
		mb.pressed.connect(func():
			game.set_endless(k == 1)
			_refresh_menu_best())
		mh2.add_child(mb)
	var dh := HBoxContainer.new()
	dh.alignment = BoxContainer.ALIGNMENT_CENTER
	dh.add_theme_constant_override("separation", 12)
	mv.add_child(dh)
	for k in D.DIFFICULTY.size():
		var b := Button.new()
		b.text = "Start: %s" % D.DIFFICULTY[k].name
		b.custom_minimum_size = Vector2(170, 48)
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(Callable(game, "start_mission").bind(k, -1))
		dh.add_child(b)
	menu_best = _label(mv, 14)
	menu_best.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var mh := _label(mv, 14)
	mh.text = HELP_TEXT

	end_panel = _panel(root)
	_place(end_panel, 0.5, 0.5, 0.5, 0.5, -300, -230, 300, 230)
	var ev := VBoxContainer.new()
	ev.add_theme_constant_override("separation", 10)
	end_panel.add_child(ev)
	end_title = _label(ev, 36)
	end_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	end_body = _label(ev, 16)
	var eh := HBoxContainer.new()
	eh.alignment = BoxContainer.ALIGNMENT_CENTER
	eh.add_theme_constant_override("separation", 12)
	ev.add_child(eh)
	var retry := Button.new()
	retry.text = "Play again"
	retry.custom_minimum_size = Vector2(160, 44)
	retry.pressed.connect(func(): game.start_mission(game.difficulty, -1))
	eh.add_child(retry)
	var menu := Button.new()
	menu.text = "Main menu"
	menu.custom_minimum_size = Vector2(160, 44)
	menu.pressed.connect(show_menu)
	eh.add_child(menu)

	help_panel = _panel(root)
	_place(help_panel, 0.5, 0.5, 0.5, 0.5, -360, -240, 360, 240)
	var hl := _label(help_panel, 15)
	hl.text = HELP_TEXT
	help_panel.visible = false
	show_menu()


func _place(c: Control, al: float, at: float, ar: float, ab: float, ol: float, ot: float, orr: float, ob: float) -> void:
	c.anchor_left = al
	c.anchor_top = at
	c.anchor_right = ar
	c.anchor_bottom = ab
	c.offset_left = ol
	c.offset_top = ot
	c.offset_right = orr
	c.offset_bottom = ob


func _panel(parent: Control) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.06, 0.09, 0.85)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(10)
	p.add_theme_stylebox_override("panel", sb)
	parent.add_child(p)
	return p


func _label(parent: Control, size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	parent.add_child(l)
	return l


func _set_game_ui(v: bool) -> void:
	toolbar.visible = v
	info_panel.visible = v
	log_panel.visible = v


func show_menu() -> void:
	game.set_menu_state()
	menu_panel.visible = true
	end_panel.visible = false
	help_panel.visible = false
	_set_game_ui(false)
	_refresh_menu_best()


## Best scores for the mode picked in the menu.
func _refresh_menu_best() -> void:
	var parts: Array[String] = []
	for k in D.DIFFICULTY.size():
		parts.append("%s best: %d" % [D.DIFFICULTY[k].name, game.best_score(k, game.endless)])
	menu_best.text = ("Endless  " if game.endless else "") + "   ".join(parts)


func show_game() -> void:
	menu_panel.visible = false
	end_panel.visible = false
	_set_game_ui(true)
	end_shift_button.visible = game.endless


func show_end(victory: bool, reason: String, score: int, best: int, lines: Array[String]) -> void:
	end_panel.visible = true
	toolbar.visible = false
	if game.endless:
		end_title.text = "SHIFT OVER" if victory else "SHIFT LOST"
	else:
		end_title.text = "BLOCK SECURED" if victory else "MISSION FAILED"
	end_title.modulate = Color(0.4, 1, 0.5) if victory else Color(1, 0.4, 0.3)
	end_body.text = "%s\n\n%s\n\nSCORE: %d     Best (%s): %d" % [
		reason, "\n".join(lines), score, game._best_key(game.difficulty, game.endless), best]


func toggle_help() -> void:
	if menu_panel.visible:
		return
	help_panel.visible = not help_panel.visible


func clear_callouts() -> void:
	callouts.clear()
	callout_ms.clear()
	log_label.text = ""


func add_callout(text: String) -> void:
	callouts.append(text)
	callout_ms.append(Time.get_ticks_msec())
	while callouts.size() > LOG_HISTORY:
		callouts.pop_front()
		callout_ms.pop_front()
	_refresh_log()


func toggle_log() -> void:
	log_expanded = not log_expanded
	_refresh_log()


## Collapsed: only the latest few callouts, each fading out after a few seconds;
## the panel disappears when there is nothing new. Expanded (L): full history.
func _refresh_log() -> void:
	if not toolbar.visible:
		return
	var lines: Array[String] = []
	var newest_age := 9999.0
	var now := Time.get_ticks_msec()
	for k in callouts.size():
		var age := (now - callout_ms[k]) / 1000.0
		if log_expanded or age < LOG_SHOW_SECS + LOG_FADE_SECS:
			lines.append(callouts[k])
			newest_age = minf(newest_age, age)
	if not log_expanded:
		lines = lines.slice(maxi(0, lines.size() - LOG_RECENT))
	if lines.is_empty():
		log_panel.visible = false
		return
	log_panel.visible = true
	var txt := "\n".join(lines)
	if log_expanded:
		txt += "\n(L to hide history)"
	if log_label.text != txt:
		log_label.text = txt
		log_panel.offset_top = log_panel.offset_bottom  # shrink back; grows upward to fit the text
	var fade := 1.0
	if not log_expanded:
		fade = clampf(1.0 - (newest_age - LOG_SHOW_SECS) / LOG_FADE_SECS, 0.0, 1.0)
	log_panel.modulate.a = fade


func refresh() -> void:
	if game.grid == null or game.is_in_menu():
		top_label.text = "BACKDRAFT PROTOCOL"
		return
	var cfg: Dictionary = D.DIFFICULTY[game.difficulty]
	var speed := "PAUSED" if game.paused else ("SLOW-MO" if (game.manual_slow or game.tool != D.Tool.NONE) else ("FAST x4" if game.fast_forward else "1x"))
	var t := int(game.mission_time)
	var alarms := ("ENDLESS: alarm %d" % game.alarms_run) if game.endless else ("Alarms left %d" % game.schedule.size())
	top_label.text = "$%d   |   %02d:%02d   |   Saved %d   |   Lost %d/%d   |   Buildings lost %d/%d   |   Fires %d   |   %s%s   |   %s   |   F1 help" % [
		int(game.money), t / 60, t % 60, game.victims_saved, game.victims_lost, cfg.max_victims_lost,
		game.buildings_lost, cfg.max_buildings_lost, game.grid.burning_count(), alarms, " (holding: clear a fire)" if game.alarm_waiting else "", speed]
	for k in tool_buttons:
		var b: Button = tool_buttons[k]
		b.disabled = game.money < game.tool_cost(k)
		b.modulate = Color(0.5, 1.0, 0.6) if game.tool == k else Color(1, 1, 1)
	ff_button.modulate = Color(0.5, 1.0, 0.6) if game.fast_forward else Color(1, 1, 1)
	_refresh_log()
	info_label.text = _info_text()


func _info_text() -> String:
	var lines: Array[String] = []
	var g = game.grid
	if game.tool != D.Tool.NONE:
		lines.append("TOOL: %s (right-click / Esc to cancel)" % D.TOOL_INFO[game.tool].name)
	if game.selected and is_instance_valid(game.selected):
		lines.append("SELECTED: %s" % game.selected.display_name())
		lines.append("  " + game.selected.order_hint())
	var c: Vector2i = game.hover
	if g.in_bounds(c):
		var i: int = g.idx(c)
		var b: int = g.bld[i]
		var mname: String = ["Road", "Yard", "Building"][g.mat[i]]
		lines.append("")
		lines.append("Tile %d,%d  %s%s" % [c.x, c.y, mname, (" " + g.building_names[b]) if b >= 0 else ""])
		if b >= 0 and g.building_destroyed[b]:
			lines.append("  COLLAPSED")
		lines.append("  Fuel: %d%%" % int(g.fuel[i] / maxf(0.01, D.START_FUEL[g.mat[i]]) * 100.0))
		if g.intensity[i] > 0.0:
			lines.append("  FIRE %d%%  (sparks = electrical, black smoke = oil)" % int(g.intensity[i] * 100.0))
		var tw = game.tower_at(c)
		if tw:
			lines.append("  %s (V to dismiss)" % tw.display_name())
		var v = game.victim_near(c)
		if v:
			var vtxt: String = "TRAPPED - select a Rescue Crew, right-click this building" if v.kind == 1 \
				else ("CUT OFF - send a Rescue Crew" if v.cut_off else "walking to exit")
			lines.append("  Victim%s: %s" % ["" if v.cell == c else " inside", vtxt])
		for wp in game.water_points:
			if wp.cell == c:
				lines.append("  %s: %d of %d lines free" % [wp.display_name(), wp.max_outlets() - game.outlets_used(wp), wp.max_outlets()])
	if game.preview_supply != "":
		lines.insert(1 if game.tool != D.Tool.NONE else 0, game.preview_supply)
	lines.append("")
	lines.append("Flames: Water | Black smoke: Foam | Sparks: CO2")
	return "\n".join(lines)
