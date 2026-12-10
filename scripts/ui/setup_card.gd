extends RefCounted
## The main menu's New game card for hud.gd: one card, three numbered sections from top
## to bottom, each saying what it belongs to: (1) the save slot the new fire station goes
## into, (2) the town, kept in that slot, (3) today's shift (time, mode, difficulty; Play
## uses them again), then Start. Nothing is saved until Start.
## Holds hud as `hud` (its panel, menu colours and widget helpers) and main as `game`.

const D = preload("res://scripts/core/game_data.gd")
const Districts = preload("res://scripts/core/districts.gd")
const Icons = preload("res://scripts/ui/icons.gd")
const DISTRICT_NOTES := {"elm": "The first town", "maple": "Same every time", "random": "New streets"}

var hud: CanvasLayer
var game: Node
var setup_box: VBoxContainer      # the card's sections
var district_buttons: Dictionary = {}  # district id -> its picture button
var new_slot := 1                 # the slot the new career goes into
var setup_start: Button           # Start (asks first when it replaces a save)
var setup_start_title: Label
var setup_start_sub: Label


## hud.setup(g) sets game before the card is built.
func _init(h: CanvasLayer) -> void:
	hud = h


func build() -> void:
	var made: Array = hud._menu_card("New game", "fire_normal", 1040, 610)
	hud.setup_panel = made[0]
	setup_box = VBoxContainer.new()
	setup_box.add_theme_constant_override("separation", 12)
	(made[1] as VBoxContainer).add_child(setup_box)
	game.restore_picks()
	fill()


func fill() -> void:
	var v := setup_box
	for ch in v.get_children():
		v.remove_child(ch)
		ch.queue_free()
	var sv = game.saves
	var slot_col: Color = Icons.SLOT_COLORS[new_slot - 1]
	# 1 · the save slot
	var s1 := _section(v, "1", "Where is your fire station saved?")
	_note(s1[0], "Your station, trucks and money live in this slot")
	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 12)
	(s1[1] as VBoxContainer).add_child(row1)
	for k in range(1, sv.SLOTS + 1):
		var info: Dictionary = sv.slot_info(k)
		var trucks := 0
		for kind in info.bays:
			if str(kind) != "":
				trucks += 1
		var made: Array = hud._pick_button(row1, k == new_slot, Icons.SLOT_COLORS[k - 1], Vector2(0, 84))
		var b: Button = made[0]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hud._icon_rect(made[1], "slot_%d" % k, 52)
		var tv := VBoxContainer.new()
		tv.add_theme_constant_override("separation", -4)
		tv.alignment = BoxContainer.ALIGNMENT_CENTER
		tv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		(made[1] as HBoxContainer).add_child(tv)
		var l1: Label = hud._label(tv, 19)
		var l2: Label = hud._label(tv, 15)
		if info.used:
			l1.text = "$%s  ·  %d trucks" % [D.num(int(info.bank)), trucks]
			l2.text = "Used: starting here wipes it"
			l2.add_theme_color_override("font_color", Color(0.63, 0.2, 0.12))
		else:
			l1.text = "Empty"
			l2.text = "A brand-new station"
			l2.add_theme_color_override("font_color", hud.MENU_MUTED)
		b.pressed.connect(func():
			new_slot = k
			hud._confirm_key = ""
			fill())
	# 2 · the town
	var s2 := _section(v, "2", "Which town?")
	_chip(s2[0], slot_col, "Kept in slot %d" % new_slot)
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 12)
	(s2[1] as VBoxContainer).add_child(row2)
	district_buttons.clear()
	for d in Districts.LIST:
		var id: String = d.id
		var made: Array = hud._pick_button(row2, id == game.district, hud.MENU_RED, Vector2(0, 112))
		var b: Button = made[0]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var lock: int = game.station_mgr.district_lock(id)
		b.disabled = lock > 0
		b.set_meta("lock", lock)
		var pic := TextureRect.new()
		pic.texture = Districts.preview(Districts.layout(id, game.city_seed), 2)
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		(made[1] as HBoxContainer).add_child(pic)
		var tv := VBoxContainer.new()
		tv.add_theme_constant_override("separation", -4)
		tv.alignment = BoxContainer.ALIGNMENT_CENTER
		tv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		(made[1] as HBoxContainer).add_child(tv)
		hud._label(tv, 19).text = d.name
		var sub: Label = hud._label(tv, 15)
		sub.text = DISTRICT_NOTES.get(id, "")
		sub.add_theme_color_override("font_color", hud.MENU_MUTED)
		if lock > 0:
			# Locked: a padlock and the stars the big bar needs, the picture greyed out.
			pic.modulate = Color(1, 1, 1, 0.35)
			sub.text = ""
			var lr := HBoxContainer.new()
			lr.add_theme_constant_override("separation", 4)
			lr.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tv.add_child(lr)
			hud._icon_rect(lr, "lock", 26)
			hud._icon_rect(lr, "star", 24)
			var ln: Label = hud._label(lr, 18)
			ln.text = str(lock)
			b.pressed.connect(func(): pass)
			district_buttons[id] = b
			continue
		if id == "random":
			var dice: Button = hud._square_button(made[1], "dice", func():
				game.new_city_seed()
				game.set_district("random", false)
				fill())
			dice.tooltip_text = "New streets"
			dice.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		b.pressed.connect(func():
			game.set_district(id, false)
			fill())
		district_buttons[id] = b
	# 3 · today's shift, and Start
	var s3 := _section(v, "3", "Today's shift")
	_note(s3[0], "Play uses these again next time")
	var row3 := HBoxContainer.new()
	row3.add_theme_constant_override("separation", 22)
	(s3[1] as VBoxContainer).add_child(row3)
	var tods: Array = []
	for k in D.TIME_OF_DAY.size():
		tods.append([["sun", "sunset", "moon", "day_night"][mini(k, 3)], D.TIME_OF_DAY[k].name])
	_icon_group(row3, "When", tods, game.time_of_day, func(k: int): game.set_time_of_day(k, false))
	_icon_group(row3, "Until", [["mission", "Mission: a set number of alarms"], ["endless", "Endless: until too much burns"]],
		1 if game.endless else 0, func(k: int): game.set_endless(k == 1, false))
	var diffs: Array = []
	for k in D.DIFFICULTY.size():
		diffs.append(["diff_%d" % mini(k + 1, 3), D.DIFFICULTY[k].name])
	_icon_group(row3, "How many fires", diffs, game.difficulty, func(k: int): game.set_difficulty(k, false))
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row3.add_child(gap)
	setup_start = Button.new()
	setup_start.custom_minimum_size = Vector2(250, 82)
	setup_start.focus_mode = Control.FOCUS_NONE
	setup_start.size_flags_vertical = Control.SIZE_SHRINK_END
	for st in ["normal", "hover", "pressed"]:
		var c: Color = hud.MENU_RED.lightened(0.1) if st == "hover" else hud.MENU_RED
		setup_start.add_theme_stylebox_override(st, hud._menu_box(c, 999, Color.WHITE, 4, hud.MENU_RED_DARK, 3 if st == "pressed" else 7))
	setup_start.pressed.connect(press_start)
	row3.add_child(setup_start)
	var sh := HBoxContainer.new()
	sh.alignment = BoxContainer.ALIGNMENT_CENTER
	sh.add_theme_constant_override("separation", 12)
	sh.mouse_filter = Control.MOUSE_FILTER_IGNORE
	setup_start.add_child(sh)
	sh.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var sic: TextureRect = hud._icon_rect(sh, "play", 36)
	sic.name = "StartIcon"
	var sv2 := VBoxContainer.new()
	sv2.alignment = BoxContainer.ALIGNMENT_CENTER
	sv2.add_theme_constant_override("separation", -8)
	sv2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sh.add_child(sv2)
	setup_start_title = hud._label(sv2, 30)
	setup_start_sub = hud._label(sv2, 15)
	for l in [setup_start_title, setup_start_sub]:
		l.add_theme_color_override("font_color", Color.WHITE)
	refresh_start()


## A white rounded section: [header row, body]. Header: number dot and title.
func _section(parent: Control, num: String, title: String) -> Array:
	var box := PanelContainer.new()
	var sb: StyleBoxFlat = hud._menu_box(Color.WHITE, 18, Color.WHITE, 0, Color(0, 0, 0, 0), 0)
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 10
	sb.content_margin_bottom = 12
	box.add_theme_stylebox_override("panel", sb)
	parent.add_child(box)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	box.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	v.add_child(head)
	var dot := PanelContainer.new()
	dot.custom_minimum_size = Vector2(36, 36)
	dot.add_theme_stylebox_override("panel", hud._menu_box(hud.MENU_INK, 999, hud.MENU_INK, 0, Color(0, 0, 0, 0), 0))
	head.add_child(dot)
	var dl: Label = hud._label(dot, 20)
	dl.text = num
	dl.add_theme_color_override("font_color", Color.WHITE)
	dl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hud._label(head, 23).text = title
	return [head, v]


func _note(head: Control, text: String) -> void:
	var l: Label = hud._label(head, 16)
	l.text = text
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.add_theme_color_override("font_color", hud.MENU_MUTED)


## A tinted pill on the right of a section header: a coloured dot and a short text.
func _chip(head: Control, col: Color, text: String) -> void:
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(gap)
	var chip := PanelContainer.new()
	var sb: StyleBoxFlat = hud._menu_box(col.lerp(Color.WHITE, 0.86), 999, col, 0, Color(0, 0, 0, 0), 0)
	sb.content_margin_left = 8
	sb.content_margin_right = 14
	chip.add_theme_stylebox_override("panel", sb)
	head.add_child(chip)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	chip.add_child(h)
	var dot := Panel.new()
	dot.custom_minimum_size = Vector2(18, 18)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dot.add_theme_stylebox_override("panel", hud._menu_box(col, 999, col, 0, Color(0, 0, 0, 0), 0))
	h.add_child(dot)
	var l: Label = hud._label(h, 16)
	l.text = text
	l.add_theme_color_override("font_color", col.darkened(0.35))


## A small caption over a row of picture-only buttons, one pressed at a time (red).
func _icon_group(parent: Control, caption: String, items: Array, selected: int, cb: Callable) -> void:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	parent.add_child(v)
	var cap: Label = hud._label(v, 15)
	cap.text = caption
	cap.add_theme_color_override("font_color", hud.MENU_MUTED)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	v.add_child(row)
	var group := ButtonGroup.new()
	for k in items.size():
		var b := Button.new()
		b.icon = Icons.tex(items[k][0], 38)
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.tooltip_text = items[k][1]
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = k == selected
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(64, 64)
		b.add_theme_stylebox_override("normal", hud._menu_box(Color.WHITE, 14, hud.MENU_LINE, 2, Color(0, 0, 0, 0), 0))
		b.add_theme_stylebox_override("hover", hud._menu_box(Color(1.0, 0.97, 0.92), 14, hud.MENU_LINE, 2, Color(0, 0, 0, 0), 0))
		b.add_theme_stylebox_override("pressed", hud._menu_box(hud.MENU_RED, 14, hud.MENU_RED, 0, Color(0, 0, 0, 0), 0))
		b.add_theme_stylebox_override("hover_pressed", hud._menu_box(hud.MENU_RED.lightened(0.1), 14, hud.MENU_RED, 0, Color(0, 0, 0, 0), 0))
		b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		b.pressed.connect(cb.bind(k))
		row.add_child(b)


## New card, for a new career in slot `slot` (default: the first free one, else the active).
func open_setup(slot := 0) -> void:
	hud._close_cards()
	if slot <= 0:
		slot = game.saves.active
		for k in range(game.saves.SLOTS, 0, -1):
			if not game.saves.slot_used(k):
				slot = k
	new_slot = slot
	hud._confirm_key = ""
	game.new_city_seed()  # a fresh random city each time
	game.restore_picks()
	fill()
	hud.setup_panel.visible = true
	hud._card_shown(true)


## Start: straight away into a free slot; a used one is replaced only on a second tap.
func press_start() -> void:
	var key := "replace%d" % new_slot
	if game.saves.slot_used(new_slot) and not hud._confirm_pending(key):
		hud._confirm_key = key
		hud._confirm_ms = Time.get_ticks_msec()
		refresh_start()
		return
	hud._confirm_key = ""
	game.new_game(new_slot)


func refresh_start() -> void:
	if setup_start == null or setup_start_title == null:
		return
	var ic := setup_start.find_child("StartIcon", true, false) as TextureRect
	if hud._confirm_pending("replace%d" % new_slot):
		setup_start_title.text = "Replace?"
		setup_start_sub.text = "slot %d starts over" % new_slot
		if ic:
			ic.texture = Icons.tex("trash", 36)
	else:
		setup_start_title.text = "Start"
		setup_start_sub.text = "in slot %d" % new_slot
		if ic:
			ic.texture = Icons.tex("play", 36)
