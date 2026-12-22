extends Control
## The All keys page of the help card: a keyboard with its number pad and a mouse, German
## (QWERTZ, ISO) when the game is in German, else US English (QWERTY, ANSI). Keys that do something are tinted in their group's colour; a tap
## picks that job (every key and mouse part sharing it lights up) and emits `picked`.
## Keys sit where their physical keycode is (main._setup_input binds physical keys): zoom is
## on the German + and - keys (US ] and /) and on the US = and - keys.

signal picked(act: String)

const U := 42.0    # one key unit, px
const GAP := 5.0   # space between keys
const MOUSE_W := 110.0
const MOUSE_H := 170.0
const MOUSE_GAP := 28.0  # between the keyboard and the mouse

## Job groups: their colour and name key.
const GROUPS := {
	"cam": {"color": Color(0.18, 0.49, 0.88), "name": "keys.group.camera"},
	"veh": {"color": Color(0.91, 0.54, 0.05), "name": "keys.group.vehicles"},
	"crew": {"color": Color(0.77, 0.12, 0.09), "name": "keys.group.crew"},
	"time": {"color": Color(0.18, 0.62, 0.32), "name": "keys.group.time"},
	"scr": {"color": Color(0.49, 0.27, 0.77), "name": "keys.group.screens"},
}
const GROUP_ORDER := ["cam", "veh", "crew", "time", "scr"]

## Each job: its group and its picture (Icons name).
const ACTS := {
	"pan": ["cam", "hand"], "zoom": ["cam", "map"], "wheel": ["cam", "map"],
	"esc": ["veh", "let_go"], "ret": ["veh", "home"], "next": ["veh", "next"], "click": ["veh", "hand"], "right": ["veh", "hand"],
	"bay1": ["veh", "bay"], "bay2": ["veh", "bay"], "bay3": ["veh", "bay"], "bay4": ["veh", "bay"], "bay5": ["veh", "bay"],
	"bay6": ["veh", "bay"], "bay7": ["veh", "bay"], "bay8": ["veh", "bay"], "bay9": ["veh", "bay"], "bay10": ["veh", "bay"],
	"agent": ["crew", "water"], "role": ["crew", "mode_rescue"], "legs": ["crew", "ladder_legs"], "board": ["crew", "ladder_board"],
	"pump": ["crew", "hand_pump"],
	"slow": ["time", "slow"], "fast": ["time", "fast"], "pause": ["time", "pause"],
	"help": ["scr", "help"], "info": ["scr", "info"], "log": ["scr", "radio"], "mute": ["scr", "sound"],
}

const INK := Color(0.17, 0.1, 0.07)
const IDLE_FILL := Color(0.94, 0.91, 0.85)
const IDLE_EDGE := Color(0.87, 0.82, 0.76)
const IDLE_INK := Color(0.7, 0.65, 0.58)

var keys: Array[Dictionary] = []   # {label, rect, act}
var mouse_parts: Array[Dictionary] = []  # {rect, act, radius}
var mouse_body := Rect2()
var selected := ""
var board_size := Vector2.ZERO  # the keyboard alone


func _init() -> void:
	_build()
	custom_minimum_size = Vector2(board_size.x + MOUSE_GAP + MOUSE_W, board_size.y)
	mouse_filter = Control.MOUSE_FILTER_STOP


static func group_color(act: String) -> Color:
	return GROUPS[ACTS[act][0]].color


## The labels of every key (or the name of the mouse part) for a job, in board order.
func labels_for(act: String) -> PackedStringArray:
	var out := PackedStringArray()
	for k in keys:
		if k.act == act and not out.has(k.label):
			out.append(k.label)
	if out.is_empty():
		for m in mouse_parts:
			if m.act == act:
				out.append(tr("keys.mouse." + act))
	return out


func select(act: String) -> void:
	if not ACTS.has(act):
		return
	selected = act
	queue_redraw()
	picked.emit(act)


func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb == null or not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	var act := act_at(mb.position)
	if act != "":
		select(act)
		accept_event()


## The job of the key or mouse part under `p` ("" for none).
func act_at(p: Vector2) -> String:
	for m in mouse_parts:  # the wheel sits over the buttons: checked first
		if m.rect.has_point(p):
			return m.act
	for k in keys:
		if k.rect.has_point(p):
			return k.act
	return ""


func _build() -> void:
	var k := func(label: String, x: float, y: float, w := 1.0, h := 1.0, act := "") -> void:
		keys.append({"label": label, "act": act,
			"rect": Rect2(x * U, y * U, w * U - GAP, h * U - GAP)})
	# Function row.
	k.call("Esc", 0, 0, 1, 1, "esc")
	var x := 2.0
	for i in range(1, 13):
		k.call("F%d" % i, x, 0, 1, 1, "help" if i == 1 else "")
		x += 1.0
		if i == 4 or i == 8:
			x += 0.5
	var top := 1.25
	var german := TranslationServer.get_locale().begins_with("de")
	# Number row: 1-9 and 0 pick bays 1-10.
	k.call("^" if german else "`", 0, top)
	for i in 10:
		var n := (i + 1) % 10
		k.call(str(n), 1 + i, top, 1, 1, "bay%d" % (10 if n == 0 else n))
	if german:
		k.call("ß", 11, top)
		k.call("´", 12, top)
	else:
		k.call("-", 11, top, 1, 1, "zoom")
		k.call("+", 12, top, 1, 1, "zoom")  # the = key, + on shift
	k.call("⌫", 13, top, 2)
	# Letter rows.
	var jobs := {"W": "pan", "A": "pan", "S": "pan", "D": "pan", "R": "ret", "T": "role", "I": "info", "P": "pause",
		"F": "fast", "G": "legs", "L": "log", "C": "agent", "B": "board", "E": "pump", "M": "mute"}
	if german:
		jobs["+"] = "zoom"
		jobs["-"] = "zoom"
	var y := top + 1
	k.call("⇥", 0, y, 1.5, 1, "next")
	var row2: Array = ["Q", "W", "E", "R", "T", "Z", "U", "I", "O", "P", "Ü", "+"] if german \
		else ["Q", "W", "E", "R", "T", "Y", "U", "I", "O", "P", "[", "]"]
	for i in row2.size():
		k.call(row2[i], 1.5 + i, y, 1, 1, jobs.get(row2[i], ""))
	if german:
		k.call("↵", 13.75, y, 1.25, 2)
	else:
		k.call("\\", 13.5, y, 1.5)
	y += 1
	k.call("⇪", 0, y, 1.75)
	var row3: Array = ["A", "S", "D", "F", "G", "H", "J", "K", "L", "Ö", "Ä", "#"] if german \
		else ["A", "S", "D", "F", "G", "H", "J", "K", "L", ";", "'"]
	for i in row3.size():
		k.call(row3[i], 1.75 + i, y, 1, 1, jobs.get(row3[i], ""))
	if not german:
		k.call("↵", 12.75, y, 2.25)
	y += 1
	var left_shift := 1.25 if german else 2.25
	k.call("⇧", 0, y, left_shift)
	var row4: Array = ["<", "Y", "X", "C", "V", "B", "N", "M", ",", ".", "-"] if german \
		else ["Z", "X", "C", "V", "B", "N", "M", ",", ".", "/"]
	for i in row4.size():
		k.call(row4[i], left_shift + i, y, 1, 1, jobs.get(row4[i], ""))
	k.call("⇧", 12.25, y, 2.75)
	y += 1
	x = 0.0
	var ctrl := "Strg" if german else "Ctrl"
	for spec: Array in [[ctrl, 1.25], ["❖", 1.25], ["Alt", 1.25], [tr("keys.space"), 6.25], ["AltGr" if german else "Alt", 1.25], ["❖", 1.25], ["☰", 1.25], [ctrl, 1.25]]:
		k.call(spec[0], x, y, spec[1], 1, "slow" if spec[1] > 6.0 else "")
		x += spec[1]
	# Navigation block and arrows (arrows pan like WASD).
	var ax := 15.25
	var nav_top: Array = ["Einfg", "Pos1", "Bild↑"] if german else ["Ins", "Home", "PgUp"]
	var nav_bottom: Array = ["Entf", "Ende", "Bild↓"] if german else ["Del", "End", "PgDn"]
	for i in 3:
		k.call(nav_top[i], ax + i, top)
		k.call(nav_bottom[i], ax + i, top + 1)
	k.call("↑", ax + 1, top + 3, 1, 1, "pan")
	k.call("←", ax, top + 4, 1, 1, "pan")
	k.call("↓", ax + 1, top + 4, 1, 1, "pan")
	k.call("→", ax + 2, top + 4, 1, 1, "pan")
	# Number pad: digits pick bays, + and - zoom.
	var nx := ax + 3.25
	k.call("Num", nx, top)
	k.call("/", nx + 1, top)
	k.call("*", nx + 2, top)
	k.call("-", nx + 3, top, 1, 1, "zoom")
	for r in 3:
		for i in 3:
			var n := (2 - r) * 3 + i + 1
			k.call(str(n), nx + i, top + 1 + r, 1, 1, "bay%d" % n)
	k.call("+", nx + 3, top + 1, 1, 2, "zoom")
	k.call("↵", nx + 3, top + 3, 1, 2)
	k.call("0", nx, top + 4, 2, 1, "bay10")
	k.call("," if german else ".", nx + 2, top + 4)
	board_size = Vector2((nx + 4) * U - GAP, (top + 5) * U - GAP)
	# The mouse, beside the keyboard and centred on it.
	var mx := board_size.x + MOUSE_GAP
	var my := (board_size.y - MOUSE_H) * 0.5
	mouse_body = Rect2(mx, my, MOUSE_W, MOUSE_H)
	var bw := (MOUSE_W - 14.0) * 0.5
	mouse_parts.append({"act": "wheel", "rect": Rect2(mx + MOUSE_W * 0.5 - 10, my + 18, 20, 40)})
	mouse_parts.append({"act": "click", "rect": Rect2(mx + 5, my + 5, bw, 66)})
	mouse_parts.append({"act": "right", "rect": Rect2(mx + MOUSE_W - 5 - bw, my + 5, bw, 66)})


func _box(fill: Color, edge: Color, shade: Color, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.set_corner_radius_all(radius)
	sb.set_border_width_all(2)
	sb.border_color = edge
	sb.shadow_color = shade
	sb.shadow_offset = Vector2(0, 4)
	sb.shadow_size = 1
	return sb


func _draw() -> void:
	var font := get_theme_default_font()
	for k in keys:
		var r: Rect2 = k.rect
		r.size.y -= 4  # room for the key's shade
		var on: bool = k.act != ""
		var col: Color = group_color(k.act) if on else IDLE_EDGE
		var picked_key: bool = on and k.act == selected
		if picked_key:
			draw_style_box(_box(col, col, col.darkened(0.35), 12), r.grow(4))
		var fill: Color = col if picked_key else (col.lerp(Color.WHITE, 0.78) if on else IDLE_FILL)
		draw_style_box(_box(fill, Color.WHITE if picked_key else col, col.darkened(0.3) if on else IDLE_EDGE.darkened(0.1), 10), r)
		var label: String = k.label
		var fs := 17 if label.length() <= 2 else (13 if label.length() <= 3 else (11 if label.length() <= 5 else 15))
		var ink: Color = Color.WHITE if picked_key else (INK if on else IDLE_INK)
		var base := r.position.y + (r.size.y + font.get_ascent(fs) - font.get_descent(fs)) * 0.5
		draw_string(font, Vector2(r.position.x, base), label, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, fs, ink)
	# Mouse: body, then buttons and wheel tinted like keys.
	var body := StyleBoxFlat.new()
	body.bg_color = Color.WHITE
	body.border_color = INK
	body.set_border_width_all(4)
	body.corner_radius_top_left = 52
	body.corner_radius_top_right = 52
	body.corner_radius_bottom_left = 50
	body.corner_radius_bottom_right = 50
	draw_style_box(body, mouse_body)
	for i in range(mouse_parts.size() - 1, -1, -1):  # the wheel last, over the buttons
		var m: Dictionary = mouse_parts[i]
		var col := group_color(m.act)
		var on: bool = m.act == selected
		var sb := StyleBoxFlat.new()
		sb.bg_color = col if on else col.lerp(Color.WHITE, 0.78)
		sb.border_color = INK if m.act == "wheel" else col
		sb.set_border_width_all(3)
		if m.act == "wheel":
			sb.set_corner_radius_all(10)
		elif m.act == "click":
			sb.corner_radius_top_left = 44
			sb.corner_radius_top_right = 4
			sb.corner_radius_bottom_left = 8
			sb.corner_radius_bottom_right = 4
		else:
			sb.corner_radius_top_left = 4
			sb.corner_radius_top_right = 44
			sb.corner_radius_bottom_left = 4
			sb.corner_radius_bottom_right = 8
		draw_style_box(sb, m.rect)
