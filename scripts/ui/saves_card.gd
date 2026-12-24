extends RefCounted
## The main menu's Saves card for hud.gd: one card per save slot, side by side (number
## badge, difficulty, vehicles, map, money, stars earned, time played, when last played); Play and Delete (tap twice)
## on a used slot, New on an empty one (opens the New game card for that slot). Play asks
## first which shift to run (mode card: time of day, Mission or Endless, then its own Play
## button), every time a save is loaded;
## the main menu's Play opens the same card for the active slot.
## Holds hud as `hud` (its panel, menu colours, widget helpers and tap-twice confirm) and
## main as `game`.

const D = preload("res://scripts/core/game_data.gd")
const Districts = preload("res://scripts/core/districts.gd")
const Icons = preload("res://scripts/ui/icons.gd")

var hud: CanvasLayer
var game: Node
var row: HBoxContainer     # the slot cards
var sig_seen := ""         # slots as last drawn: rebuild only when they change
var mode_panel: PanelContainer  # Play on a slot: time of day, Mission or Endless
var mode_buttons: Array[Button] = []  # [Mission, Endless], one pressed
var mode_ticks: Array[Panel] = []  # the green tick on the picked one
var mode_warning: PanelContainer  # a vehicle kind is missing (bay_shop.gd fill_warning)
var mode_play: Button      # starts the shift with the picks
var time_buttons: Array[Button] = []  # one per D.TIME_OF_DAY entry


## hud.setup(g) sets game before the card is built.
func _init(h: CanvasLayer) -> void:
	hud = h


## Saves: three slot cards side by side.
func build() -> void:
	var made: Array = hud.menu_card(tr("saves.title"), "saves", 980, 620)
	hud.saves_panel = made[0]
	row = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 18)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	(made[1] as VBoxContainer).add_child(row)
	_build_mode()


## The mode card: a row of time of day picks (as on the New card), then two big picture
## tiles, Mission and Endless, a warning if the station lacks a vehicle kind, and Play. Taps
## on the picks only select; Play saves them for the slot and starts the shift.
func _build_mode() -> void:
	var made: Array = hud.menu_card(tr("saves.mode_title"), "play", 720, 660)
	mode_panel = made[0]
	var tr_row := HBoxContainer.new()
	tr_row.alignment = BoxContainer.ALIGNMENT_CENTER
	(made[1] as VBoxContainer).add_child(tr_row)
	time_buttons = hud.icon_group(tr_row, tr("setup.shift.when"), hud.time_of_day_items(), game.time_of_day,
		func(k: int): game.set_time_of_day(k, false))
	var r := HBoxContainer.new()
	r.alignment = BoxContainer.ALIGNMENT_CENTER
	r.add_theme_constant_override("separation", 24)
	r.size_flags_vertical = Control.SIZE_EXPAND_FILL
	(made[1] as VBoxContainer).add_child(r)
	mode_buttons.clear()
	mode_ticks.clear()
	var group := ButtonGroup.new()
	for m in [["mission", "setup.shift.mission"], ["endless", "setup.shift.endless"]]:
		var b := Button.new()
		b.text = tr(m[1])
		b.icon = Icons.tex(m[0], 112)
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.custom_minimum_size = Vector2(310, 230)
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 22)
		var endless: bool = m[0] == "endless"
		b.toggle_mode = true
		b.button_group = group
		hud.dark_pressed_text(b)
		b.pressed.connect(func(): pick_mode(endless))
		r.add_child(b)
		mode_buttons.append(b)
		mode_ticks.append(_tick(b))
	mode_warning = hud.bay_shop.warning_strip(made[1])
	mode_play = hud.pill_button(made[1], "play", tr("menu.play"), hud.MENU_RED, hud.MENU_RED_DARK, 340, start)
	mode_play.size_flags_horizontal = Control.SIZE_SHRINK_CENTER


## A green tick in a tile's top right corner.
func _tick(b: Button) -> Panel:
	var dot := Panel.new()
	dot.add_theme_stylebox_override("panel", hud.menu_box(Color(0.18, 0.6, 0.23), 99, Color.WHITE, 3, Color(0, 0, 0, 0), 0))
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(dot)
	hud.place(dot, 1, 0, 1, 0, -58, 12, -12, 58)
	var pic: TextureRect = hud.icon_rect(dot, "check", 30)
	hud.place(pic, 0, 0, 1, 1, 0, 0, 0, 0)
	return dot


## Play on slot k (or the main menu's Play, the active slot): load it, then ask the time of
## day and Mission or Endless (the slot's last picks shown).
func ask_mode(k: int) -> void:
	game.use_slot(k)
	hud.close_cards()
	for i in time_buttons.size():
		time_buttons[i].set_pressed_no_signal(i == game.time_of_day)
	pick_mode(game.endless)
	hud.bay_shop.fill_warning(mode_warning, true)
	mode_panel.visible = true
	hud.card_shown(true)


## Select Mission or Endless (saved only by start).
func pick_mode(endless: bool) -> void:
	game.set_endless(endless, false)
	for i in mode_buttons.size():
		var picked: bool = (i == 1) == endless
		mode_buttons[i].set_pressed_no_signal(picked)
		# The picked tile looks picked in every state: a toggle button that is held down
		# is drawn as if it were already switched over.
		for st in ["normal", "hover", "pressed", "hover_pressed"]:
			var fill: Color = Color(1.0, 0.97, 0.92) if st == "hover" else Color.WHITE
			if picked:
				fill = hud.MENU_RED.lerp(Color.WHITE, 0.88)
			var sb: StyleBoxFlat = hud.menu_box(fill, 20, hud.MENU_RED if picked else hud.MENU_LINE, 5 if picked else 2,
				hud.MENU_SHADE, 5 if st in ["normal", "hover"] and not picked else 2)
			sb.set_content_margin_all(16)
			mode_buttons[i].add_theme_stylebox_override(st, sb)
		mode_ticks[i].visible = picked


## Play: keep the picks for the slot and start the shift.
func start() -> void:
	game.set_time_of_day(game.time_of_day)
	game.set_endless(game.endless)
	hud.close_cards()
	hud.play_quick()


func open() -> void:
	hud.close_cards()
	sig_seen = ""
	hud.saves_panel.visible = true
	hud.card_shown(true)
	refresh()


## One card per slot: number badge, difficulty, vehicles, map, money, stars earned, time played, when last played;
## Play and Delete (tap twice) on a used slot, New on an empty one.
func refresh() -> void:
	if hud.saves_panel == null or not hud.saves_panel.visible:
		return
	var sv = game.saves
	var sig := "%d|%s" % [sv.active, hud.confirm_sig()]
	for k in range(1, sv.SLOTS + 1):
		var info: Dictionary = sv.slot_info(k)
		info.play_time = sv.play_text(info.play_time)  # as shown: seconds alone rebuild nothing
		sig += "|" + str(info)
	if sig == sig_seen:
		return
	sig_seen = sig
	for ch in row.get_children():
		ch.queue_free()
	for k in range(1, sv.SLOTS + 1):
		_slot_card(k, sv.slot_info(k), k == sv.active)


## One slot card: a header band in the slot's colour with its number badge and, on a used
## slot, its difficulty (the New game card's flames and the name), then either
## the New tile (empty slot) or the slot's vehicles, a stats box and Play / Delete.
func _slot_card(k: int, info: Dictionary, on: bool) -> void:
	var col: Color = Icons.SLOT_COLORS[k - 1]
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(290, 400)
	var cs: StyleBoxFlat = hud.menu_box(Color.WHITE, 20, col if on else Color(0.9, 0.84, 0.75), 5 if on else 2, hud.MENU_SHADE, 5)
	card.add_theme_stylebox_override("panel", cs)
	row.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	card.add_child(v)
	# Header band: the slot's colour, faint (bolder on the active slot), round on top only.
	var head := PanelContainer.new()
	var hs := StyleBoxFlat.new()
	hs.bg_color = col.lerp(Color.WHITE, 0.72 if on else 0.86)
	hs.corner_radius_top_left = 15
	hs.corner_radius_top_right = 15
	hs.set_content_margin_all(10)
	hs.anti_aliasing = true
	head.add_theme_stylebox_override("panel", hs)
	v.add_child(head)
	# The difficulty shares the band with the badge: the body has no height left for a row.
	var hr := HBoxContainer.new()
	hr.alignment = BoxContainer.ALIGNMENT_CENTER
	hr.add_theme_constant_override("separation", 10)
	head.add_child(hr)
	var badge: TextureRect = hud.icon_rect(hr, "slot_%d" % k, 72)
	badge.custom_minimum_size = Vector2(72, 72)
	if info.used:
		var gap := Control.new()
		gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hr.add_child(gap)
		hud.icon_rect(hr, "diff_%d" % mini(int(info.difficulty) + 1, 3), 56)
		var dl: Label = hud.label(hr, 22)
		dl.text = tr(D.DIFFICULTY[info.difficulty].name)
		dl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var body := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		body.add_theme_constant_override("margin_" + side, 14)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(body)
	if not info.used:
		body.add_child(_new_tile(k, col))
		return
	var bv := VBoxContainer.new()
	bv.add_theme_constant_override("separation", 12)
	body.add_child(bv)
	var vr := HFlowContainer.new()
	vr.alignment = FlowContainer.ALIGNMENT_CENTER
	vr.add_theme_constant_override("h_separation", 4)
	vr.add_theme_constant_override("v_separation", 4)
	bv.add_child(vr)
	# At this size a full station (D.MAX_BAYS) fits in one row: a second one has no height left.
	for kind in info.bays:
		if str(kind) != "":
			hud.icon_rect(vr, str(kind), 46)
	# Stats box: the map it plays on, money, stars earned, time played, when last played, each with its picture.
	var stats := PanelContainer.new()
	var ss: StyleBoxFlat = hud.menu_box(Color(1.0, 0.96, 0.9), 14, Color(0.93, 0.87, 0.78), 2, Color.TRANSPARENT, 0)
	ss.set_content_margin_all(10)
	stats.add_theme_stylebox_override("panel", ss)
	bv.add_child(stats)
	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 6)
	stats.add_child(sv)
	var town: Dictionary = Districts.info(game.slot_district(k))
	_stat(sv, town.icon, tr(town.name), 20)
	_stat(sv, "coin", "$%s" % D.num(int(info.bank)), 24)
	_stat(sv, "star", D.num(int(info.stars)), 22)
	_stat(sv, "hourglass", game.saves.play_text(info.play_time), 17)
	_stat(sv, "clock", game.saves.when_text(int(info.last_played)), 17).add_theme_color_override("font_color", Color(0.45, 0.38, 0.32))
	var sp := Control.new()
	sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bv.add_child(sp)
	var bh := HBoxContainer.new()
	bh.add_theme_constant_override("separation", 8)
	bv.add_child(bh)
	var play := Button.new()
	play.text = tr("saves.play")
	play.icon = Icons.tex("play", 32)
	play.custom_minimum_size = Vector2(0, 64)
	play.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	play.focus_mode = Control.FOCUS_NONE
	play.add_theme_font_size_override("font_size", 24)
	play.add_theme_color_override("font_color", Color.WHITE)
	play.add_theme_color_override("font_hover_color", Color.WHITE)
	play.add_theme_color_override("font_pressed_color", Color.WHITE)
	for st in ["normal", "hover", "pressed"]:
		play.add_theme_stylebox_override(st, hud.menu_box(hud.MENU_RED.lightened(0.1) if st == "hover" else hud.MENU_RED, 16, hud.MENU_RED, 0, hud.MENU_RED_DARK, 2 if st == "pressed" else 5))
	play.pressed.connect(func(): ask_mode(k))
	bh.add_child(play)
	bh.add_child(_delete_button(k))


## The used slot played last, 0 if every slot is empty.
func _last_played() -> int:
	var best := 0
	var best_at := -1
	for k in range(1, game.saves.SLOTS + 1):
		var info: Dictionary = game.saves.slot_info(k)
		if info.used and int(info.last_played) > best_at:
			best_at = int(info.last_played)
			best = k
	return best


## One stats row: picture and value; returns the value label.
func _stat(parent: Control, icon: String, text: String, size: int) -> Label:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 8)
	parent.add_child(r)
	var t: TextureRect = hud.icon_rect(r, icon, 32)
	t.custom_minimum_size = Vector2(32, 32)
	var l: Label = hud.label(r, size)
	l.text = text
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return l


## An empty slot's New tile: fills the card body in a faint slot colour, the plus above
## the word; opens the New game card for this slot.
func _new_tile(k: int, col: Color) -> Button:
	var nb := Button.new()
	nb.text = tr("saves.new")
	nb.icon = Icons.tex("build", 88)
	nb.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nb.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	nb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	nb.custom_minimum_size = Vector2(0, 200)
	nb.add_theme_font_size_override("font_size", 26)
	nb.add_theme_constant_override("h_separation", 10)
	var ink: Color = col.darkened(0.25)
	for c in ["font_color", "font_hover_color", "font_pressed_color"]:
		nb.add_theme_color_override(c, ink)
	for st in ["normal", "hover", "pressed"]:
		var sb: StyleBoxFlat = hud.menu_box(col.lerp(Color.WHITE, 0.8 if st == "hover" else 0.88), 16, col.lerp(Color.WHITE, 0.45), 3, Color.TRANSPARENT, 0)
		sb.content_margin_top = 50
		sb.content_margin_bottom = 70
		nb.add_theme_stylebox_override(st, sb)
	nb.focus_mode = Control.FOCUS_NONE
	nb.pressed.connect(func(): hud.setup_card.open_setup(k))
	return nb


## Delete (tap twice): the bin centred on a white button; the first tap turns it orange
## with "Sure?".
func _delete_button(k: int) -> Button:
	var del := Button.new()
	del.icon = Icons.tex("trash", 32)
	del.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	del.custom_minimum_size = Vector2(64, 64)
	del.focus_mode = Control.FOCUS_NONE
	del.tooltip_text = tr("saves.delete")
	var key := "del%d" % k
	var sure: bool = hud.confirm_pending(key)
	if sure:
		del.text = tr("saves.sure")
		del.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	var fill: Color = Color(1.0, 0.75, 0.4) if sure else Color.WHITE
	for st in ["normal", "hover", "pressed"]:
		var sb: StyleBoxFlat = hud.menu_box(fill.darkened(0.04) if st == "hover" else fill, 16, Color(0.9, 0.84, 0.75), 2, hud.MENU_SHADE, 2 if st == "pressed" else 5)
		sb.set_content_margin_all(12)
		del.add_theme_stylebox_override(st, sb)
	hud.dark_pressed_text(del)
	del.pressed.connect(func():
		if hud.confirm_pending(key):
			hud.confirm_key = ""
			game.delete_slot(k)
			if k == game.saves.active:
				var other := _last_played()
				if other > 0:
					game.use_slot(other)  # Play stays on a save as long as there is one
				hud.restart_menu_city()
		else:
			hud.confirm_key = key
			hud.confirm_ms = Time.get_ticks_msec()
		sig_seen = ""
		refresh())
	return del
