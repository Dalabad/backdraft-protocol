extends Control
## The horse carriage's pump bar (scripts/units/hand_pump.gd), bottom centre above the job bar. A marker
## runs from side to side; pressing while it is in a green area at either end pumps harder. Tapping the
## bar, the round button or its key (shown on it, except on phones and tablets) all press. The blue strip under the bar is the pressure.
## Shown while a carriage pumps: the selected one, else the first that does. No words: the picture, the
## colours and the flash after a press say it all.

const D = preload("res://scripts/core/game_data.gd")
const Icons = preload("res://scripts/ui/icons.gd")
const HandPump = preload("res://scripts/units/hand_pump.gd")
const JobBar = preload("res://scripts/ui/job_bar.gd")

const BAR := Vector2(420, 54)
const BUTTON := 96
const CAP := 38.0            # least width and height of the key cap on the button
const LINGER := 1.0          # s it stays after the pump stops (the stream moves from tile to tile)
const FLASH := 0.35
const GREEN := Color(0.2, 0.72, 0.27)
const RED := Color(0.85, 0.15, 0.1)
const BLUE := Color(0.25, 0.62, 1.0)

var hud: Node
var game: Node
var carriage: Node3D = null
var bar: Control
var button: Button
var key_cap: PanelContainer  # the key that presses, on the button's upper left edge
var _left := 0.0
var _flash := 0.0
var _flash_good := false


func setup(h: Node, g: Node) -> void:
	hud = h
	game = g
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var w := BAR.x + 16.0 + BUTTON
	hud.place(self, 0.5, 1, 0.5, 1, -w * 0.5, 0, w * 0.5, 0)
	bar = Control.new()
	bar.custom_minimum_size = BAR
	bar.size = BAR
	bar.position = Vector2(0, (BUTTON - BAR.y) * 0.5)
	bar.mouse_filter = Control.MOUSE_FILTER_STOP
	bar.tooltip_text = tr("pump.tooltip")
	bar.draw.connect(_draw_bar)
	bar.gui_input.connect(_bar_input)
	add_child(bar)
	button = hud.play_controls.round_button(self, "hand_pump", BUTTON, Color(0.6, 0.83, 1.0), func(): pass, tr("pump.tooltip"))
	button.position = Vector2(BAR.x + 16.0, 0)
	button.size = Vector2(BUTTON, BUTTON)
	button.button_down.connect(press)  # on the way down: the timing counts
	_build_key_cap()
	visible = false


func _build_key_cap() -> void:
	key_cap = PanelContainer.new()
	key_cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	key_cap.custom_minimum_size = Vector2(CAP, CAP)
	key_cap.position = Vector2(-6, -6)
	var sb: StyleBoxFlat = hud.menu_box(Color.WHITE, 8, hud.MENU_INK, 2, hud.MENU_SHADE, 3)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	key_cap.add_theme_stylebox_override("panel", sb)
	button.add_child(key_cap)
	var l: Label = hud.label(key_cap, 24)
	l.text = _key_name()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_color_override("font_color", hud.MENU_INK)


## The first key bound to the pump (main._setup_input).
func _key_name() -> String:
	for ev in InputMap.action_get_events("pump"):
		if ev is InputEventKey:
			return OS.get_keycode_string(ev.physical_keycode if ev.physical_keycode != KEY_NONE else ev.keycode)
	return ""


func _bar_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		press()
		bar.accept_event()


## The carriage whose pump the player works now (null: none).
func _find() -> Node3D:
	var sel = game.selected
	if sel != null and is_instance_valid(sel):
		if sel.kind == sel.Kind.ATTACK and sel._engine_ok():
			sel = sel.engine
		if sel.has_method("pump_stroke") and sel.pumping():
			return sel
	for u in game.units:
		if is_instance_valid(u) and u.has_method("pump_stroke") and u.pumping():
			return u
	return null


func press() -> void:
	if not visible or carriage == null or not is_instance_valid(carriage):
		return
	var r: int = carriage.pump_stroke()
	if r != HandPump.Stroke.NONE:
		_flash = FLASH
		_flash_good = r == HandPump.Stroke.GOOD


func refresh(delta: float) -> void:
	var c: Node3D = _find() if game.in_mission() else null
	if c != null:
		carriage = c
		_left = LINGER
	else:
		_left -= delta
		if _left <= 0.0 or not game.in_mission() or not is_instance_valid(carriage):
			carriage = null
	visible = carriage != null and not hud.shop_panel.visible
	if not visible:
		return
	key_cap.visible = not JobBar.is_mobile()
	_flash = maxf(0.0, _flash - delta)
	offset_top = hud.bar_top() - BUTTON - 10.0
	offset_bottom = hud.bar_top() - 10.0
	if hud.action_panel.visible:  # clear of the unit buttons on a narrow screen
		offset_top -= hud.action_panel.size.y if _overlaps() else 0.0
		offset_bottom = offset_top + BUTTON
	bar.queue_redraw()


func _overlaps() -> bool:
	return size.x * 0.5 + get_parent_control().size.x * 0.5 > hud.action_panel.position.x


func _draw_bar() -> void:
	if carriage == null or not is_instance_valid(carriage):
		return
	var pump: RefCounted = carriage.pump
	var edge: Color = hud.HUD_GOLD
	if _flash > 0.0:
		edge = GREEN.lightened(0.3) if _flash_good else RED
	bar.draw_style_box(hud.menu_box(hud.HUD_NAVY, 18, edge, 4, hud.HUD_DEEP, 5), Rect2(Vector2.ZERO, BAR))
	var x0 := 14.0
	var w := BAR.x - 2.0 * x0
	var y := 10.0
	var h := 24.0
	bar.draw_style_box(hud.menu_box(Color(1, 1, 1, 0.14), 8, Color(0, 0, 0, 0), 0, Color(0, 0, 0, 0), 0), Rect2(x0, y, w, h))
	var zone := w * (1.0 - HandPump.ZONE) * 0.5
	for k in 2:
		var on: bool = pump.in_zone() and (pump.marker > 0.0) == (k == 1)
		var zr := Rect2(x0 if k == 0 else x0 + w - zone, y, zone, h)
		bar.draw_style_box(hud.menu_box(GREEN.lightened(0.3) if on else GREEN, 8, Color(0, 0, 0, 0), 0, Color(0, 0, 0, 0), 0), zr)
	var mx: float = x0 + w * (float(pump.marker) * 0.5 + 0.5)
	bar.draw_style_box(hud.menu_box(Color.WHITE, 5, hud.HUD_INK, 2, Color(0, 0, 0, 0), 0), Rect2(mx - 6.0, y - 4.0, 12.0, h + 8.0))
	bar.draw_rect(Rect2(x0, 41.0, w, 5.0), Color(1, 1, 1, 0.14))
	bar.draw_rect(Rect2(x0, 41.0, w * float(pump.pressure), 5.0), BLUE)
