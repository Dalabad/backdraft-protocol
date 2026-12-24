extends RefCounted
## The main menu's New game card for hud.gd: one card, three numbered sections from top
## to bottom, each saying what it belongs to: (1) the save slot the new fire station goes
## into, (2) the town, kept in that slot, (3) today's shift (time, mode, difficulty; Play
## uses them again), then Start. Nothing is saved until Start.
## Holds hud as `hud` (its panel, menu colours and widget helpers) and main as `game`.

const D = preload("res://scripts/core/game_data.gd")
const Districts = preload("res://scripts/core/districts.gd")
const Icons = preload("res://scripts/ui/icons.gd")
const MAP_PIC := 100  # side of a town's picture on its button
const DISTRICT_NOTES := {"elm": "district.elm.note", "maple": "district.maple.note", "random": "district.random.note"}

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
	var made: Array = hud.menu_card(tr("setup.title"), "fire_normal", 1040, 610)
	hud.setup_panel = made[0]
	setup_box = VBoxContainer.new()
	setup_box.add_theme_constant_override("separation", 12)
	(made[1] as VBoxContainer).add_child(setup_box)
	if not game.in_mission():  # a shift keeps its own (another language builds the HUD again)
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
	var s1 := _section(v, "1", tr("setup.slot.question"))
	_note(s1[0], tr("setup.slot.note"))
	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 12)
	(s1[1] as VBoxContainer).add_child(row1)
	for k in range(1, sv.SLOTS + 1):
		var info: Dictionary = sv.slot_info(k)
		var trucks := 0
		for kind in info.bays:
			if str(kind) != "":
				trucks += 1
		var made: Array = hud.pick_button(row1, k == new_slot, Icons.SLOT_COLORS[k - 1], Vector2(0, 84))
		var b: Button = made[0]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hud.icon_rect(made[1], "slot_%d" % k, 52)
		var tv := VBoxContainer.new()
		tv.add_theme_constant_override("separation", -4)
		tv.alignment = BoxContainer.ALIGNMENT_CENTER
		tv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		(made[1] as HBoxContainer).add_child(tv)
		var l1: Label = hud.label(tv, 19)
		var l2: Label = hud.label(tv, 15)
		if info.used:
			l1.text = tr("setup.slot.used") % [D.num(int(info.bank)), trucks]
			# Only the picked slot warns that starting overwrites it.
			if k == new_slot:
				l2.text = tr("setup.slot.overwrite_note")
				l2.add_theme_color_override("font_color", Color(0.63, 0.2, 0.12))
			else:
				l2.text = tr("setup.slot.used_note")
				l2.add_theme_color_override("font_color", hud.MENU_MUTED)
		else:
			l1.text = tr("setup.slot.empty")
			l2.text = tr("setup.slot.empty_note")
			l2.add_theme_color_override("font_color", hud.MENU_MUTED)
		b.pressed.connect(func():
			new_slot = k
			hud.confirm_key = ""
			fill())
	# 2 · the town
	var s2 := _section(v, "2", tr("setup.town.question"))
	_chip(s2[0], slot_col, tr("setup.town.kept_in_slot") % new_slot)
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 12)
	(s2[1] as VBoxContainer).add_child(row2)
	district_buttons.clear()
	for d in Districts.LIST:
		var id: String = d.id
		var made: Array = hud.pick_button(row2, id == game.district, hud.MENU_RED, Vector2(0, 112))
		var b: Button = made[0]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var lock: int = game.station_mgr.district_lock(id)
		b.disabled = lock > 0
		b.set_meta("lock", lock)
		var pic := TextureRect.new()
		if id == "random":
			_random_picture(pic, game.city_seed)
		else:
			pic.texture = Districts.preview(Districts.layout(id), 2)
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.custom_minimum_size = Vector2(MAP_PIC, MAP_PIC)
		(made[1] as HBoxContainer).add_child(pic)
		var tv := VBoxContainer.new()
		tv.add_theme_constant_override("separation", -4)
		tv.alignment = BoxContainer.ALIGNMENT_CENTER
		tv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		(made[1] as HBoxContainer).add_child(tv)
		hud.label(tv, 19).text = tr(d.name)
		var sub: Label = hud.label(tv, 15)
		sub.text = tr(DISTRICT_NOTES.get(id, ""))
		sub.add_theme_color_override("font_color", hud.MENU_MUTED)
		if lock > 0:
			# Locked: a padlock and the stars still to go on the big bar, the picture greyed out.
			pic.modulate = Color(1, 1, 1, 0.35)
			sub.text = ""
			var lr := HBoxContainer.new()
			lr.add_theme_constant_override("separation", 4)
			lr.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tv.add_child(lr)
			hud.icon_rect(lr, "lock", 26)
			var ln: Label = hud.label(lr, 18)
			ln.text = tr("trees.to_go") % lock
			hud.icon_rect(lr, "star", 24)
			b.pressed.connect(func(): pass)
			district_buttons[id] = b
			continue
		if id == "random":
			var dice: Button = hud.square_button(made[1], "dice", func():
				game.new_city_seed()
				game.set_district("random", false)
				fill())
			dice.tooltip_text = tr("district.random.note")
			dice.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		b.pressed.connect(func():
			game.set_district(id, false)
			fill())
		district_buttons[id] = b
	# 3 · today's shift, and Start
	var s3 := _section(v, "3", tr("setup.shift.title"))
	var row3 := HBoxContainer.new()
	row3.add_theme_constant_override("separation", 22)
	(s3[1] as VBoxContainer).add_child(row3)
	hud.icon_group(row3, tr("setup.shift.when"), hud.time_of_day_items(), game.time_of_day, func(k: int): game.set_time_of_day(k, false))
	hud.icon_group(row3, tr("setup.shift.until"), [["mission", tr("setup.shift.mission")], ["endless", tr("setup.shift.endless")]],
		1 if game.endless else 0, func(k: int): game.set_endless(k == 1, false))
	var diffs: Array = []
	for k in D.DIFFICULTY.size():
		diffs.append(["diff_%d" % mini(k + 1, 3), D.DIFFICULTY[k].name])
	var by_hand := _ladder_note(s3[0])
	by_hand.visible = game.difficulty > 0
	hud.icon_group(row3, tr("setup.shift.how_many_fires"), diffs, game.difficulty, func(k: int):
		game.set_difficulty(k, false)
		by_hand.visible = k > 0)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row3.add_child(gap)
	setup_start = Button.new()
	setup_start.custom_minimum_size = Vector2(250, 82)
	setup_start.focus_mode = Control.FOCUS_NONE
	setup_start.size_flags_vertical = Control.SIZE_SHRINK_END
	for st in ["normal", "hover", "pressed"]:
		var c: Color = hud.MENU_RED.lightened(0.1) if st == "hover" else hud.MENU_RED
		setup_start.add_theme_stylebox_override(st, hud.menu_box(c, 999, Color.WHITE, 4, hud.MENU_RED_DARK, 3 if st == "pressed" else 7))
	setup_start.pressed.connect(press_start)
	row3.add_child(setup_start)
	var sh := HBoxContainer.new()
	sh.alignment = BoxContainer.ALIGNMENT_CENTER
	sh.add_theme_constant_override("separation", 12)
	sh.mouse_filter = Control.MOUSE_FILTER_IGNORE
	setup_start.add_child(sh)
	sh.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var sic: TextureRect = hud.icon_rect(sh, "play", 36)
	sic.name = "StartIcon"
	var sv2 := VBoxContainer.new()
	sv2.alignment = BoxContainer.ALIGNMENT_CENTER
	sv2.add_theme_constant_override("separation", -8)
	sv2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sh.add_child(sv2)
	setup_start_title = hud.label(sv2, 30)
	setup_start_sub = hud.label(sv2, 15)
	for l in [setup_start_title, setup_start_sub]:
		l.add_theme_color_override("font_color", Color.WHITE)
	refresh_start()


## A white rounded section: [header row, body]. Header: number dot and title.
func _section(parent: Control, num: String, title: String) -> Array:
	var box := PanelContainer.new()
	var sb: StyleBoxFlat = hud.menu_box(Color.WHITE, 18, Color.WHITE, 0, Color(0, 0, 0, 0), 0)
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
	dot.add_theme_stylebox_override("panel", hud.menu_box(hud.MENU_INK, 999, hud.MENU_INK, 0, Color(0, 0, 0, 0), 0))
	head.add_child(dot)
	var dl: Label = hud.label(dot, 20)
	dl.text = num
	dl.add_theme_color_override("font_color", Color.WHITE)
	dl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hud.label(head, 23).text = title
	return [head, v]


## Normal and Hard: the player sets the ladder truck up (legs, then crew), as pictures and a short text.
func _ladder_note(head: Control) -> Control:
	var row := HBoxContainer.new()
	row.name = "LadderNote"
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", 6)
	head.add_child(row)
	for icon in ["ladder_legs", "next", "ladder_board"]:
		hud.icon_rect(row, icon, 20 if icon == "next" else 34)
	var l: Label = hud.label(row, 16)
	l.text = tr("setup.shift.ladder_by_hand")
	l.add_theme_color_override("font_color", hud.MENU_MUTED)
	return row


func _note(head: Control, text: String) -> void:
	var l: Label = hud.label(head, 16)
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
	var sb: StyleBoxFlat = hud.menu_box(col.lerp(Color.WHITE, 0.86), 999, col, 0, Color(0, 0, 0, 0), 0)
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
	dot.add_theme_stylebox_override("panel", hud.menu_box(col, 999, col, 0, Color(0, 0, 0, 0), 0))
	h.add_child(dot)
	var l: Label = hud.label(h, 16)
	l.text = text
	l.add_theme_color_override("font_color", col.darkened(0.35))


## The picture of the random map: it takes a second to draw, so it comes in when it is ready.
func _random_picture(pic: TextureRect, seed_value: int) -> void:
	Districts.prepare(seed_value)
	while not Districts.ready(seed_value):
		await game.get_tree().process_frame
		if not is_instance_valid(pic):
			return  # (the dice were thrown again)
	pic.texture = Districts.preview(Districts.layout("random", seed_value), 2)


## New card, for a new career in slot `slot` (default: the first free one, else the active).
func open_setup(slot := 0) -> void:
	hud.close_cards()
	if slot <= 0:
		slot = game.saves.active
		for k in range(game.saves.SLOTS, 0, -1):
			if not game.saves.slot_used(k):
				slot = k
	new_slot = slot
	hud.confirm_key = ""
	game.new_city_seed()  # a fresh random city each time
	game.restore_picks()
	game.set_difficulty(0, false)  # a new career starts on Easy, whatever the active save is on
	game.set_time_of_day(3, false)  # ... and with Day to night
	fill()
	hud.setup_panel.visible = true
	hud.card_shown(true)


## Start: straight away into a free slot; a used one is replaced only on a second tap.
func press_start() -> void:
	var key := "replace%d" % new_slot
	if game.saves.slot_used(new_slot) and not hud.confirm_pending(key):
		hud.confirm_key = key
		hud.confirm_ms = Time.get_ticks_msec()
		refresh_start()
		return
	hud.confirm_key = ""
	game.new_game(new_slot)


func refresh_start() -> void:
	if setup_start == null or setup_start_title == null:
		return
	var ic := setup_start.find_child("StartIcon", true, false) as TextureRect
	if hud.confirm_pending("replace%d" % new_slot):
		setup_start_title.text = tr("setup.start.replace")
		setup_start_sub.text = tr("setup.start.replace_note") % new_slot
		if ic:
			ic.texture = Icons.tex("trash", 36)
	else:
		setup_start_title.text = tr("setup.start.start")
		setup_start_sub.text = tr("setup.start.in_slot") % new_slot
		if ic:
			ic.texture = Icons.tex("play", 36)
