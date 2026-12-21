extends PanelContainer
## Help ("?" / F1): "Show me how", for players who may not read. A small stage where a
## hand acts out each lesson (tap the truck, tap the fire, ...) on a loop, the lessons
## as picture buttons (a tick once watched), "All keys" for keyboard players, and from
## the main menu "Try it": a practice shift that is never saved (practice_coach.gd start_practice).
##
## A lesson: name and caption (translation keys), icon, len (seconds, then it loops), actors (an icon with
## keyframes [t, x, y] or [t, x, y, scale] in stage pixels; scale 0 hides it), hand
## (fingertip keyframes [t, x, y]), taps (times the hand taps: a ring pops) and hose
## ([from, to, t0, t1]: a hose line growing from `from` to `to`).

const Icons = preload("res://scripts/ui/icons.gd")
const KeyMap = preload("res://scripts/ui/key_map.gd")

const STAGE := Vector2(600, 400)
const ACTOR := 64
const LESSONS := [
	{"name": "help.lesson.drive.name", "icon": "engine", "caption": "help.lesson.drive.caption", "len": 5.0,
		"actors": [
			{"icon": "engine", "keys": [[0, 120, 300], [2.4, 120, 300], [3.8, 390, 190]]},
			{"icon": "fire_normal", "keys": [[0, 470, 120]]}],
		"hand": [[0, 330, 380], [0.8, 120, 300], [1.3, 120, 300], [2.0, 470, 125], [2.6, 470, 125], [3.4, 330, 380]],
		"taps": [1.0, 2.2]},
	{"name": "help.lesson.water.name", "icon": "hydrant", "caption": "help.lesson.water.caption", "len": 6.0,
		"actors": [
			{"icon": "hydrant", "keys": [[0, 110, 300]]},
			{"icon": "engine", "keys": [[0, 330, 250]]},
			{"icon": "fire_normal", "keys": [[0, 470, 130, 1.0], [3.0, 470, 130, 1.0], [5.0, 470, 140, 0.3]]},
			{"icon": "water", "keys": [[0, 340, 240, 0], [2.2, 340, 240, 0], [2.25, 340, 240, 0.6], [2.9, 460, 150, 0.6], [2.95, 460, 150, 0]]},
			{"icon": "water", "keys": [[0, 340, 240, 0], [3.0, 340, 240, 0], [3.05, 340, 240, 0.6], [3.7, 460, 150, 0.6], [3.75, 460, 150, 0]]},
			{"icon": "water", "keys": [[0, 340, 240, 0], [3.8, 340, 240, 0], [3.85, 340, 240, 0.6], [4.5, 460, 150, 0.6], [4.55, 460, 150, 0]]}],
		"hand": [[0, 200, 390], [0.6, 115, 290], [1.8, 115, 290], [2.4, 200, 390]],
		"taps": [0.8],
		"hose": [[110, 300], [330, 250], 0.8, 2.0]},
	{"name": "help.lesson.rescue.name", "icon": "ambulance", "caption": "help.lesson.rescue.caption", "len": 7.0,
		"actors": [
			{"icon": "carrier", "keys": [[0, 110, 310], [2.4, 110, 310], [3.6, 390, 230]]},
			{"icon": "person", "keys": [[0, 460, 160, 1.0], [4.0, 460, 160, 1.0], [5.0, 510, 300, 1.0], [5.1, 510, 300, 0]]},
			{"icon": "ambulance", "keys": [[0, 520, 320], [5.4, 520, 320], [6.4, 720, 320]]}],
		"hand": [[0, 300, 390], [0.8, 110, 310], [1.3, 110, 310], [2.0, 460, 165], [2.6, 460, 165], [3.4, 300, 390]],
		"taps": [1.0, 2.2]},
	{"name": "help.lesson.crash.name", "icon": "crash", "caption": "help.lesson.crash.caption", "len": 7.4,
		"actors": [
			{"icon": "carrier", "keys": [[0, 100, 310], [2.4, 100, 310], [3.6, 320, 290]]},
			{"icon": "crash", "keys": [[0, 410, 240], [5.6, 410, 240], [6.8, 760, 240]]},
			{"icon": "tow_truck", "keys": [[0, 720, 240], [4.2, 720, 240], [5.2, 480, 240], [5.6, 480, 240], [6.8, 830, 240]]}],
		"hand": [[0, 300, 390], [0.8, 100, 310], [1.3, 100, 310], [2.0, 410, 245], [2.6, 410, 245], [3.4, 300, 390]],
		"taps": [1.0, 2.2]},
	{"name": "help.lesson.spray.name", "icon": "foam", "caption": "help.lesson.spray.caption", "len": 5.6,
		"actors": [
			{"icon": "fire_normal", "keys": [[0, 150, 120, 1.0], [1.4, 150, 120, 1.0], [2.0, 150, 130, 0.3]]},
			{"icon": "fire_oil", "keys": [[0, 300, 120, 1.0], [2.6, 300, 120, 1.0], [3.2, 300, 130, 0.3]]},
			{"icon": "fire_electric", "keys": [[0, 450, 120, 1.0], [3.8, 450, 120, 1.0], [4.4, 450, 130, 0.3]]},
			{"icon": "water", "keys": [[0, 150, 270, 0], [1.0, 150, 270, 0], [1.2, 150, 270, 1.0]]},
			{"icon": "foam", "keys": [[0, 300, 270, 0], [2.2, 300, 270, 0], [2.4, 300, 270, 1.0]]},
			{"icon": "co2", "keys": [[0, 450, 270, 0], [3.4, 450, 270, 0], [3.6, 450, 270, 1.0]]}],
		"hand": [[0, 300, 390], [0.8, 150, 275], [1.4, 150, 275], [2.0, 300, 275], [2.6, 300, 275], [3.2, 450, 275], [3.8, 450, 275], [4.6, 300, 390]],
		"taps": [1.0, 2.2, 3.4]},
]

var hud: Node
var game: Node
var stage: Panel
var actors: Array[TextureRect] = []
var hand: TextureRect
var ring: Panel
var hose: Line2D
var caption: Label
var stage_box: VBoxContainer   # the stage and its caption
var body: HBoxContainer        # stage and lesson list
var keys_page: VBoxContainer   # All keys: the keyboard (key_map.gd) in place of the body
var key_map: Control
var key_icon: TextureRect      # the picked job's picture, name, keys and text
var key_icon_box: PanelContainer
var key_title: Label
var key_caps: HBoxContainer
var key_text: Label
var title: Label
var back_button: Button
const PAD_LEFT := 22  # left padding inside the lesson buttons

var lesson_buttons: Array[Button] = []
var keys_button: Button
var try_button: Button
var lesson := 0
var t := 0.0
var watched := {}  # lesson index -> true once played to the end


func setup(h: Node, g: Node) -> void:
	hud = h
	game = g
	theme = hud.menu_theme()
	var sb: StyleBoxFlat = hud.menu_box(hud.MENU_CREAM, 24, hud.MENU_RED, 4, hud.MENU_RED_DARK, 8)
	sb.set_content_margin_all(20)
	add_theme_stylebox_override("panel", sb)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	v.add_child(head)
	back_button = hud.square_button(head, "back", play.bind(0))
	back_button.custom_minimum_size = Vector2(hud.TOUCH_MIN, hud.TOUCH_MIN)
	back_button.tooltip_text = tr("trees.back")
	back_button.visible = false
	hud.icon_rect(head, "help", 44)
	title = hud.label(head, 32)
	title.text = tr("help.title")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var close := Button.new()
	close.icon = Icons.tex("close", 28)
	close.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	close.custom_minimum_size = Vector2(hud.TOUCH_MIN, hud.TOUCH_MIN)
	close.focus_mode = Control.FOCUS_NONE
	close.tooltip_text = tr("common.close")
	close.pressed.connect(hud.toggle_help)
	head.add_child(close)
	body = HBoxContainer.new()
	body.add_theme_constant_override("separation", 22)
	v.add_child(body)
	_build_stage(body)
	_build_lessons(body)
	_build_keys(v)


func _build_stage(parent: Control) -> void:
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 10)
	parent.add_child(left)
	stage_box = VBoxContainer.new()
	stage_box.add_theme_constant_override("separation", 10)
	left.add_child(stage_box)
	stage = Panel.new()
	stage.custom_minimum_size = STAGE
	stage.clip_contents = true
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_theme_stylebox_override("panel", hud.menu_box(Color(0.62, 0.8, 0.5), 18, Color.WHITE, 4, Color(0.9, 0.85, 0.78), 4))
	stage_box.add_child(stage)
	# A road across the middle, with its lines.
	var road := ColorRect.new()
	road.color = Color(0.42, 0.42, 0.46)
	road.position = Vector2(0, 200)
	road.size = Vector2(STAGE.x, 80)
	road.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(road)
	for k in 8:
		var dash := ColorRect.new()
		dash.color = Color(0.95, 0.95, 0.95)
		dash.position = Vector2(20 + k * 80, 238)
		dash.size = Vector2(40, 4)
		dash.mouse_filter = Control.MOUSE_FILTER_IGNORE
		stage.add_child(dash)
	hose = Line2D.new()
	hose.width = 7.0
	hose.default_color = Color(0.94, 0.77, 0.1)
	hose.begin_cap_mode = Line2D.LINE_CAP_ROUND
	hose.end_cap_mode = Line2D.LINE_CAP_ROUND
	stage.add_child(hose)
	ring = Panel.new()
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rs := StyleBoxFlat.new()
	rs.bg_color = Color(1, 1, 1, 0)
	rs.border_color = Color.WHITE
	rs.set_border_width_all(6)
	rs.set_corner_radius_all(999)
	ring.add_theme_stylebox_override("panel", rs)
	ring.size = Vector2(60, 60)
	ring.pivot_offset = Vector2(30, 30)
	stage.add_child(ring)
	hand = TextureRect.new()
	hand.texture = Icons.tex("hand", 72)
	hand.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(hand)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	stage_box.add_child(row)
	var again: Button = hud.square_button(row, "play", func(): t = 0.0)
	again.tooltip_text = tr("help.play_again")
	caption = hud.label(row, 24)
	caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	caption.custom_minimum_size = Vector2(500, 0)


func _build_lessons(parent: Control) -> void:
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 8)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(right)
	for k in LESSONS.size():
		var b := Button.new()
		b.text = "  " + tr(LESSONS[k].name)
		b.icon = Icons.tex(LESSONS[k].icon, 40)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(0, 62)
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 19)
		b.pressed.connect(play.bind(k))
		right.add_child(b)
		_pad_left(b)
		lesson_buttons.append(b)
	keys_button = Button.new()
	keys_button.text = tr("help.all_keys")
	keys_button.icon = Icons.tex("keys", 40)
	keys_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	keys_button.custom_minimum_size = Vector2(0, 62)
	keys_button.focus_mode = Control.FOCUS_NONE
	keys_button.add_theme_font_size_override("font_size", 19)
	keys_button.pressed.connect(show_keys)
	right.add_child(keys_button)
	_pad_left(keys_button)
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(gap)
	try_button = Button.new()
	try_button.custom_minimum_size = Vector2(0, 72)
	try_button.focus_mode = Control.FOCUS_NONE
	# Icon and text side by side, centred together (a Button keeps its icon at the edge).
	var try_row := HBoxContainer.new()
	try_row.alignment = BoxContainer.ALIGNMENT_CENTER
	try_row.add_theme_constant_override("separation", 12)
	try_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	try_row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	try_button.add_child(try_row)
	var try_icon: TextureRect = hud.icon_rect(try_row, "play", 32)
	try_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var try_label: Label = hud.label(try_row, 22)
	try_label.text = tr("help.practice").strip_edges()
	try_label.add_theme_color_override("font_color", Color.WHITE)
	try_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var blue := Color(0.18, 0.49, 0.88)
	for st in ["normal", "hover", "pressed"]:
		try_button.add_theme_stylebox_override(st, hud.menu_box(blue.lightened(0.1) if st == "hover" else blue, 999, Color.WHITE, 4, Color(0.1, 0.31, 0.58), 3 if st == "pressed" else 6))
	try_button.pressed.connect(func():
		hud.toggle_help()
		game.coach.start_practice())
	right.add_child(try_button)


## All keys: the group colours on top, the keyboard and mouse, and under them what the
## picked key does.
func _build_keys(parent: Control) -> void:
	keys_page = VBoxContainer.new()
	keys_page.add_theme_constant_override("separation", 12)
	keys_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	keys_page.visible = false
	parent.add_child(keys_page)
	var legend := HBoxContainer.new()
	legend.alignment = BoxContainer.ALIGNMENT_CENTER
	legend.add_theme_constant_override("separation", 26)
	keys_page.add_child(legend)
	for g: String in KeyMap.GROUP_ORDER:
		var item := HBoxContainer.new()
		item.add_theme_constant_override("separation", 8)
		legend.add_child(item)
		var dot := Panel.new()
		dot.custom_minimum_size = Vector2(22, 22)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var col: Color = KeyMap.GROUPS[g].color
		dot.add_theme_stylebox_override("panel", hud.menu_box(col.lerp(Color.WHITE, 0.78), 6, col, 2, col.darkened(0.3), 3))
		item.add_child(dot)
		var l: Label = hud.label(item, 18)
		l.text = tr(KeyMap.GROUPS[g].name)
	key_map = KeyMap.new()
	key_map.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	key_map.picked.connect(_on_key_picked)
	keys_page.add_child(key_map)
	var strip := PanelContainer.new()
	var ssb: StyleBoxFlat = hud.menu_box(Color.WHITE, 20, Color.WHITE, 0, Color(0.89, 0.84, 0.77), 4)
	ssb.content_margin_left = 22
	ssb.content_margin_right = 22
	ssb.content_margin_top = 12
	ssb.content_margin_bottom = 12
	strip.add_theme_stylebox_override("panel", ssb)
	strip.size_flags_vertical = Control.SIZE_EXPAND_FILL
	keys_page.add_child(strip)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	strip.add_child(row)
	key_icon_box = PanelContainer.new()
	key_icon_box.custom_minimum_size = Vector2(76, 76)
	key_icon_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(key_icon_box)
	key_icon = hud.icon_rect(key_icon_box, "help", 52)
	var col_v := VBoxContainer.new()
	col_v.add_theme_constant_override("separation", 4)
	col_v.alignment = BoxContainer.ALIGNMENT_CENTER
	col_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(col_v)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	col_v.add_child(top)
	key_title = hud.label(top, 26)
	key_caps = HBoxContainer.new()
	key_caps.add_theme_constant_override("separation", 6)
	key_caps.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(key_caps)
	key_text = hud.label(col_v, 19)
	key_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	key_text.add_theme_color_override("font_color", Color(0.29, 0.23, 0.18))
	_show_no_key()


## Before any key is picked: the prompt alone.
func _show_no_key() -> void:
	key_icon_box.visible = false
	key_title.text = tr("keys.prompt")
	for c in key_caps.get_children():
		c.queue_free()
	key_text.text = ""


func _on_key_picked(act: String) -> void:
	var col: Color = KeyMap.group_color(act)
	key_icon_box.visible = true
	key_icon_box.add_theme_stylebox_override("panel", hud.menu_box(col.lerp(Color.WHITE, 0.78), 18, col, 0, col, 0))
	key_icon.texture = Icons.tex(KeyMap.ACTS[act][1], 52)
	var n := act.trim_prefix("bay").to_int() if act.begins_with("bay") else 0
	if n > 0:
		key_title.text = tr("keys.bay.title") % n
		key_text.text = tr("keys.bay.text") % n + ("" if n <= 5 else " " + tr("keys.bay.more"))
	else:
		key_title.text = tr("keys.%s.title" % act)
		key_text.text = tr("keys.%s.text" % act)
	for c in key_caps.get_children():
		c.queue_free()
	for label in key_map.labels_for(act):
		var cap := Label.new()
		cap.text = label
		cap.add_theme_font_size_override("font_size", 18)
		cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cap.custom_minimum_size = Vector2(40, 0)
		var sb: StyleBoxFlat = hud.menu_box(col.lerp(Color.WHITE, 0.78), 10, col, 2, col.darkened(0.3), 4)
		sb.content_margin_left = 10
		sb.content_margin_right = 10
		sb.content_margin_top = 2
		sb.content_margin_bottom = 2
		cap.add_theme_stylebox_override("normal", sb)
		key_caps.add_child(cap)


## Wider left padding than the menu theme gives, so icons sit clear of the rounded edge.
func _pad_left(b: Button) -> void:
	for st in ["normal", "hover", "pressed", "disabled"]:
		var sb: StyleBox = b.get_theme_stylebox(st).duplicate()
		sb.content_margin_left = PAD_LEFT
		b.add_theme_stylebox_override(st, sb)


## Opened from the menu (Try it shown) or during a shift (no Try it).
func open(from_menu: bool) -> void:
	try_button.visible = from_menu
	play(0)


func play(k: int) -> void:
	lesson = clampi(k, 0, LESSONS.size() - 1)
	t = 0.0
	stage_box.visible = true
	body.visible = true
	keys_page.visible = false
	back_button.visible = false
	title.text = tr("help.title")
	for a in actors:
		a.queue_free()
	actors.clear()
	for spec: Dictionary in LESSONS[lesson].actors:
		var r := TextureRect.new()
		r.texture = Icons.tex(spec.icon, ACTOR)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		r.pivot_offset = Vector2(ACTOR, ACTOR) * 0.5
		stage.add_child(r)
		stage.move_child(r, hose.get_index())  # under the hose, ring and hand
		actors.append(r)
	caption.text = tr(LESSONS[lesson].caption)
	_pose()
	_refresh_buttons()


## All keys fills the card; the back button returns to the lessons.
func show_keys() -> void:
	stage_box.visible = false
	body.visible = false
	keys_page.visible = true
	back_button.visible = true
	title.text = tr("help.all_keys").strip_edges()


func _refresh_buttons() -> void:
	for k in lesson_buttons.size():
		var b := lesson_buttons[k]
		var on := stage_box.visible and k == lesson
		var sb: StyleBox = hud.menu_box(
			Color(1.0, 0.95, 0.93) if on else (Color(0.87, 0.94, 0.88) if watched.has(k) else Color.WHITE),
			16, hud.MENU_RED if on else Color.WHITE, 4 if on else 0, Color(0, 0, 0, 0), 0)
		sb.content_margin_left = PAD_LEFT
		b.add_theme_stylebox_override("normal", sb)
		var mark := ""
		if watched.has(k) and not on:
			mark = "   ✓"
		b.text = "  " + tr(LESSONS[k].name) + mark
	var ksb: StyleBox = hud.menu_box(Color.WHITE, 16, Color.WHITE, 0, Color(0, 0, 0, 0), 0)
	ksb.content_margin_left = PAD_LEFT
	keys_button.add_theme_stylebox_override("normal", ksb)


func _process(delta: float) -> void:
	if not visible or not stage_box.visible:
		return
	t += delta
	var length: float = LESSONS[lesson].len
	if t >= length:
		t = fmod(t, length)
		if not watched.has(lesson):
			watched[lesson] = true
			_refresh_buttons()
	_pose()


## Everything where it is at time t.
func _pose() -> void:
	var L: Dictionary = LESSONS[lesson]
	for k in actors.size():
		var at: Vector3 = _at(L.actors[k].keys, t)
		actors[k].position = Vector2(at.x, at.y) - Vector2(ACTOR, ACTOR) * 0.5
		actors[k].scale = Vector2.ONE * at.z
		actors[k].visible = at.z > 0.01
	var hk: Array = L.hand
	hand.visible = not hk.is_empty()
	if hand.visible:
		var hp: Vector3 = _at(hk, t)
		hand.position = Vector2(hp.x, hp.y) - Vector2(72 * 0.4, 72 * 0.1)  # fingertip on the point
	ring.visible = false
	for tap in L.taps:
		var dt: float = t - float(tap)
		if dt >= 0.0 and dt < 0.4:
			var hp2: Vector3 = _at(hk, float(tap))
			ring.visible = true
			ring.position = Vector2(hp2.x, hp2.y) - Vector2(30, 30)
			ring.scale = Vector2.ONE * lerpf(0.3, 1.5, dt / 0.4)
			ring.modulate.a = 1.0 - dt / 0.4
	hose.clear_points()
	if L.has("hose"):
		var hz: Array = L.hose
		var k2 := clampf(inverse_lerp(float(hz[2]), float(hz[3]), t), 0.0, 1.0)
		if k2 > 0.0:
			var a := Vector2(hz[0][0], hz[0][1])
			var b := Vector2(hz[1][0], hz[1][1])
			hose.add_point(a)
			hose.add_point(a.lerp(b, k2))


## Position (x, y) and scale (z) from keyframes [t, x, y(, scale)], eased between keys.
static func _at(keys: Array, time: float) -> Vector3:
	var first: Array = keys[0]
	if time <= float(first[0]) or keys.size() == 1:
		return _key(first)
	for i in range(1, keys.size()):
		var b: Array = keys[i]
		if time < float(b[0]):
			var a: Array = keys[i - 1]
			var k := smoothstep(0.0, 1.0, (time - float(a[0])) / maxf(float(b[0]) - float(a[0]), 0.001))
			return _key(a).lerp(_key(b), k)
	return _key(keys[keys.size() - 1])


static func _key(k: Array) -> Vector3:
	return Vector3(float(k[1]), float(k[2]), float(k[3]) if k.size() > 3 else 1.0)
