extends Control
## New radio messages as picture chips at the left edge, above the job bar (setting radio_log on NEW,
## or on PROBLEMS for those alone):
## who sent it (the unit's picture with its bay number) and what it is about. The newest is at the
## bottom. A tap opens the text beside the chip and moves the camera to the unit that sent it; a pin beside
## the text moves it to the place the message is about. Only
## the chips and the open text take taps; the map between them stays free.
##
## A chip goes after LIFE seconds, an urgent one (red rim and "!") after LIFE_URGENT; real time,
## standing still while the shift is paused. The same message from the same unit again counts up on
## its chip. A problem (main.callout's `solved`) stays until it is solved, then goes within SOLVED_HOLD of
## its arrival or at once. With no room for it, it waits unseen for a free place. Every message is in the log too (hud.callouts), so a chip pushed out is not lost.
## hud.add_callout feeds it with what main.callout was given.

const D = preload("res://scripts/core/game_data.gd")
const Icons = preload("res://scripts/ui/icons.gd")
const MobileUnitScript = preload("res://scripts/units/mobile_unit.gd")
const JobBar = preload("res://scripts/ui/job_bar.gd")

const MAX_CHIPS := 4
const LIFE := 10.0
const LIFE_URGENT := 25.0
const LIFE_OPEN := 20.0  # at least this long to read an opened one
const SOLVED_HOLD := 2.0  # a problem solved at once can still be read
const SOLVED_LOOK := 0.25  # between two looks whether it is solved
const FADE := 1.5        # of that, fading out
const LEFT := 18.0       # in line with the menu button
const HEIGHT := 62.0
const STEP := 74.0       # from one chip to the next
const WIDTH := 66.0      # one picture
const WIDTH_WHO := 116.0  # with the unit's picture
const OVER := 10.0       # the badges stick out of the chip by this much
const TEXT_WIDTH := 440.0
const PICTURE := 44
const FALLBACK := "radio"  # a message with no picture of its own

var hud: CanvasLayer
var game: Node
## Oldest first: {text, pic, who (icon or ""), bay, unit (WeakRef or null), at (Vector3 or null),
## urgent, solved (Callable, null for no problem or a solved one), problem (it came as one), age (seconds), look (until the next look at solved),
## left (seconds), count, button, badge}
var items: Array[Dictionary] = []
var opened = null            # the item whose text is showing, or null
var text_panel: PanelContainer
var text_label: Label
var pin_button: Button


func setup(h: CanvasLayer, g: Node) -> void:
	hud = h
	game = g
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	text_panel = PanelContainer.new()
	var sb: StyleBoxFlat = hud.menu_box(hud.HUD_CREAM, 18, hud.HUD_INK, 3, hud.HUD_DEEP, 5)
	sb.content_margin_left = 16
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	text_panel.add_theme_stylebox_override("panel", sb)
	text_panel.visible = false
	add_child(text_panel)
	var h2 := HBoxContainer.new()
	h2.add_theme_constant_override("separation", 12)
	h2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_panel.add_child(h2)
	text_label = hud.label(h2, 17)
	text_label.add_theme_color_override("font_color", hud.MENU_INK)
	text_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	text_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pin_button = Button.new()
	pin_button.icon = Icons.tex("pin", 40)
	pin_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pin_button.focus_mode = Control.FOCUS_NONE
	pin_button.custom_minimum_size = Vector2(60, 60)
	pin_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pin_button.tooltip_text = tr("radio_chip.show_place")
	for st in ["normal", "hover", "pressed"]:
		pin_button.add_theme_stylebox_override(st, hud.menu_box(Color.WHITE if st == "normal" else Color(1.0, 0.95, 0.85), 30,
			hud.HUD_INK, 3, hud.HUD_DEEP, 1 if st == "pressed" else 3))
	pin_button.pressed.connect(func() -> void:
		var p = place_of(opened) if opened != null else null
		if p != null:
			game.focus_camera(p))
	h2.add_child(pin_button)


## A new message. `about` is what main.callout was given: pic (icon name), who (the unit), at (tile or
## world point; without one the unit's own place counts) and urgent; all of them may be missing.
func add(text: String, about := {}) -> void:
	var unit = about.get("who")
	var urgent: bool = about.get("urgent", false)
	var ref: WeakRef = weakref(unit) if unit != null and is_instance_valid(unit) else null
	var at = about.get("at")
	if at is Vector2i:
		at = game.cell_to_world(at)
	for it in items:
		if it.text == text and _unit(it) == (ref.get_ref() if ref else null):
			it.count += 1
			it.at = at
			it.left = maxf(it.left, _life(it))
			it.solved = _solved_of(about)
			it.problem = is_problem(about)
			it.badge.text = "x%d" % it.count
			it.badge.get_parent().visible = true
			items.erase(it)
			items.append(it)
			_layout()
			return
	var who := ["", -1] if ref == null else who_is(unit)
	var pic: String = about.get("pic", "")
	var item := {"text": text, "pic": pic if pic in Icons.NAMES else FALLBACK, "who": who[0], "bay": who[1],
		"unit": ref, "at": at, "urgent": urgent, "count": 1, "solved": _solved_of(about),
		"problem": is_problem(about), "age": 0.0, "look": 0.0}
	item["left"] = _life(item)
	items.append(item)
	_make_chip(item)
	if items.size() > MAX_CHIPS and _least(items).solved == null:
		_drop(_least(items))
	_layout()


## A chip with this text can be seen now.
func shows(text: String) -> bool:
	return is_visible_in_tree() and items.any(func(it): return it.text == text and it.button.visible)


## The unit's picture and bay number: a vehicle's own, for a crew on foot what it does with the number
## of the vehicle it came with. ["", -1] for anything else.
static func who_is(u: Node3D) -> Array:
	var kind = u.get("kind")
	var bay := int(u.get("bay")) if u.get("bay") != null else -1
	match kind:
		MobileUnitScript.Kind.ENGINE, MobileUnitScript.Kind.TRANSPORT:
			var other := "engine" if kind == MobileUnitScript.Kind.ENGINE else "carrier"
			return [u.vtype if D.VEHICLE_INFO.has(u.vtype) and u.vtype in Icons.NAMES else other, bay]
		MobileUnitScript.Kind.AMBULANCE:
			return ["ambulance", -1]
		MobileUnitScript.Kind.CREW, MobileUnitScript.Kind.HOSE_CREW, MobileUnitScript.Kind.ATTACK:
			for key in ["engine", "van"]:
				var v = u.get(key)
				if bay < 0 and v != null and is_instance_valid(v):
					bay = int(v.bay)
			return ["rescue" if kind == MobileUnitScript.Kind.CREW else "attack", bay]
	return ["", -1]


## Where the message is about, as a world point; null if nobody knows.
func place_of(it: Dictionary) -> Variant:
	if it.at != null:
		return it.at
	return _unit_place(it)


## Where the unit that sent it is now, a crew on board being where its vehicle is; null if it is gone or there is none.
func _unit_place(it: Dictionary) -> Variant:
	var u := _unit(it)
	if u != null and is_instance_valid(u.get("riding")):
		u = u.riding
	return u.global_position if u != null and u.is_inside_tree() else null


func _unit(it: Dictionary) -> Node3D:
	return it.unit.get_ref() if it.unit != null else null


## Whether a message with this `about` (see add) is a problem, which stays until it is solved.
func is_problem(about: Dictionary) -> bool:
	return _solved_of(about) != null


func _solved_of(about: Dictionary) -> Variant:
	var solved: Callable = about.get("solved", Callable())
	return solved if solved.is_valid() else null


## The problem of `it` is over, or its unit is gone.
func _is_solved(it: Dictionary) -> bool:
	return (it.unit != null and _unit(it) == null) or not it.solved.is_valid() or it.solved.call()


func _life(it: Dictionary) -> float:
	return LIFE_URGENT if it.urgent else LIFE


## The one that matters least of `list`: the oldest that is neither a problem, urgent nor open; then the oldest
## problem that is not urgent. With nothing but urgent ones around it, a new ordinary message is that one itself.
func _least(list: Array[Dictionary]) -> Dictionary:
	for problems in [false, true]:
		for it in list:
			if not it.urgent and not is_same(it, opened) and (it.solved != null) == problems:
				return it
	return list[1] if is_same(list[0], opened) else list[0]


func _drop(it: Dictionary) -> void:
	if is_same(it, opened):
		close_text()
	for k in items.size():
		if is_same(items[k], it):
			items.remove_at(k)
			break
	it.button.queue_free()
	it.button.visible = false


func clear() -> void:
	while not items.is_empty():
		_drop(items[0])


## Drop every chip that is no problem (setting radio_log on PROBLEMS). One just solved may fade out.
func keep_problems() -> void:
	for it in items.duplicate():
		if not it.problem:
			_drop(it)


## Carry on from the chips of the HUD this one replaces (another language in a shift).
func take_over(old: Control) -> void:
	for it: Dictionary in old.items:
		var item := it.duplicate()
		items.append(item)
		_make_chip(item)
		if is_same(it, old.opened):
			open_text(item)


## Tap on a chip: its text beside it, the camera to its unit; the same chip again closes the text.
func toggle(it: Dictionary) -> void:
	if is_same(it, opened):
		close_text()
	else:
		open_text(it)
		var p = _unit_place(it)
		if p != null:
			game.focus_camera(p)
	_layout()


func open_text(it: Dictionary) -> void:
	var before = opened
	opened = it
	if before != null:
		_style(before)
	it.left = maxf(it.left, LIFE_OPEN)
	text_label.text = it.text
	text_panel.visible = true
	_style(it)


func close_text() -> void:
	var before = opened
	opened = null
	text_panel.visible = false
	if before != null:
		_style(before)


## Screen rects of the chips and the open text (hud.blocking_rects).
func rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	if not is_visible_in_tree():
		return out
	for it in items:
		if it.button.visible:
			out.append(it.button.get_global_rect().grow(OVER))
	if text_panel.visible:
		out.append(text_panel.get_global_rect())
	return out


func _process(delta: float) -> void:
	var speed := Engine.time_scale
	advance(delta / speed if speed > 0.0 else 0.0)


## `dt` real seconds later.
func advance(dt: float) -> void:
	visible = hud.toolbar.visible and not hud.log_expanded and not hud.full_card_open()
	if visible and not game.paused:
		for it in items.duplicate():
			if it.solved != null:
				it.age += dt
				it.look -= dt
				if it.look > 0.0 or it.age < SOLVED_HOLD:
					continue
				it.look = SOLVED_LOOK
				if not _is_solved(it):
					continue
				it.solved = null
				it.left = FADE if is_same(it, opened) else 0.0
			it.left -= dt
			if it.left <= 0.0:
				_drop(it)
			else:
				it.button.modulate.a = minf(1.0, it.left / FADE)
	text_panel.modulate.a = minf(1.0, opened.left / FADE) if opened != null and opened.solved == null else 1.0
	if visible:
		_layout()


# ---------------------------------------------------------------- where they stand

## Stacks the chips upward from the job bar, in the lowest stretch of the edge no panel covers. Too
## little room for all of them: the ones that matter most stay.
func _layout() -> void:
	if items.is_empty():
		return
	var x := LEFT + (float(hud.job_bar.safe_insets().left) if JobBar.is_mobile() else 0.0)
	var blocked: Array[Rect2] = hud.panel_rects()
	var span := _free_span(x, blocked)
	var room := clampi(int((span.y - span.x + STEP - HEIGHT) / STEP), 0, MAX_CHIPS)
	var shown: Array[Dictionary] = items.duplicate()
	while shown.size() > maxi(room, 0):
		var least := _least(shown) if shown.size() > 1 else shown[0]
		for k in shown.size():
			if is_same(shown[k], least):
				shown.remove_at(k)
				break
	# Hiding a button, even within one frame, loses a press on it: `visible` is only set to what it will be.
	for it in items:
		it.button.visible = shown.any(func(other: Dictionary) -> bool: return is_same(other, it))
	for k in shown.size():
		var b: Button = shown[k].button
		b.position = Vector2(x, span.y - HEIGHT - (shown.size() - 1 - k) * STEP)
		b.size = b.custom_minimum_size
	if opened != null:
		text_panel.visible = opened.button.visible
		if text_panel.visible:
			_place_text(blocked, span)


## Top and bottom (y) of the stretch of the left edge the chips may use: the lowest one with room for
## all of them, or else the longest.
func _free_span(x: float, blocked: Array[Rect2]) -> Vector2:
	var need := items.size() * STEP - (STEP - HEIGHT)
	var bottom: float = size.y + hud.bar_top()
	var top: float = hud.top_cover() + OVER
	var best := Vector2(bottom, bottom)
	var col := blocked.filter(func(r: Rect2) -> bool: return r.position.x < x + WIDTH_WHO + OVER and r.end.x > x)
	col.sort_custom(func(a: Rect2, b: Rect2) -> bool: return a.end.y > b.end.y)
	for r: Rect2 in col + [Rect2(0, top - 1.0, 1, 1)]:
		var from := maxf(r.end.y + OVER, top)
		if bottom - from > best.y - best.x:
			best = Vector2(from, bottom)
		if best.y - best.x >= need:
			break
		bottom = minf(bottom, r.position.y - OVER)
	return best


## The open text right of its chip, moved up if a panel is in the way there.
func _place_text(blocked: Array[Rect2], span: Vector2) -> void:
	var b: Button = opened.button
	pin_button.visible = place_of(opened) != null
	var x := 0.0  # right of the widest chip: moved up, the text would cover it
	for it in items:
		if it.button.visible:
			x = maxf(x, it.button.position.x + it.button.size.x + OVER + 6.0)
	var w := minf(TEXT_WIDTH, size.x - x - LEFT)
	var text_w := w - 32.0 - (72.0 if pin_button.visible else 0.0)
	# A label wraps only once its container has laid it out: its height is measured here.
	var font := text_label.get_theme_font("font")
	var px := text_label.get_theme_font_size("font_size")
	var tall := font.get_multiline_string_size(text_label.text, HORIZONTAL_ALIGNMENT_LEFT, text_w, px).y
	tall += roundf(tall / font.get_height(px)) * text_label.get_theme_constant("line_spacing")
	text_label.custom_minimum_size = Vector2(text_w, tall)
	text_panel.size = Vector2(w, 0)
	var h := maxf(text_panel.get_combined_minimum_size().y, HEIGHT)
	text_panel.size = Vector2(w, h)
	var at := Vector2(x, minf(b.position.y, size.y + hud.bar_top() - h))
	text_panel.position = at
	while at.y > span.x and blocked.any(func(r: Rect2) -> bool: return r.intersects(Rect2(at, Vector2(w, h)))):
		at.y -= 8.0
		text_panel.position = at


# ---------------------------------------------------------------- a chip

func _make_chip(it: Dictionary) -> void:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(WIDTH if it.who == "" else WIDTH_WHO, HEIGHT)
	b.pressed.connect(func() -> void: toggle(it))
	add_child(b)
	it["button"] = b
	var x := (b.custom_minimum_size.x - PICTURE * (1 if it.who == "" else 2) - (0.0 if it.who == "" else 6.0)) * 0.5
	for name: String in ([it.pic] if it.who == "" else [it.who, it.pic]):
		var pic := TextureRect.new()
		pic.texture = Icons.tex(name, PICTURE)
		pic.position = Vector2(x, (HEIGHT - PICTURE) * 0.5)
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(pic)
		x += PICTURE + 6.0
	if it.bay >= 0:
		_badge(b, D.bay_key(it.bay), hud.HUD_GOLD, hud.HUD_INK, Vector2(-OVER, -OVER))
	if it.urgent:
		_badge(b, "!", hud.MENU_RED, Color.WHITE, Vector2(b.custom_minimum_size.x - 26.0 + OVER, -OVER))
	it["badge"] = _badge(b, "x%d" % it.count, hud.HUD_NAVY, Color.WHITE,
		Vector2(b.custom_minimum_size.x - 32.0 + OVER, HEIGHT - 24.0 + OVER * 0.5))
	it.badge.get_parent().visible = it.count > 1
	_style(it)


func _badge(parent: Control, text: String, fill: Color, ink: Color, at: Vector2) -> Label:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", hud.menu_box(fill, 13, hud.HUD_INK, 2, Color(0, 0, 0, 0), 0))
	p.custom_minimum_size = Vector2(26, 26)
	p.position = at
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(p)
	var l: Label = hud.hud_label(p, 15, ink)
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


## Cream tile; a red rim for an urgent one, a gold one while its text is open.
func _style(it: Dictionary) -> void:
	var rim: Color = hud.HUD_GOLD if is_same(it, opened) else (hud.MENU_RED if it.urgent else hud.HUD_INK)
	var fill: Color = hud.HUD_CREAM.lerp(hud.MENU_RED, 0.12) if it.urgent else hud.HUD_CREAM
	for st in ["normal", "hover", "pressed"]:
		var c := fill.darkened(0.05) if st == "hover" else fill
		it.button.add_theme_stylebox_override(st, hud.menu_box(c, 18, rim, 3 if rim == hud.HUD_INK else 5, hud.HUD_DEEP,
			1 if st == "pressed" else 4))
	it.button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
