extends Control
## Vehicle picker (canvas boards Shop 1 / Shop 2): every vehicle type as a picture card
## (D.VEHICLE_INFO), fire engines in one row and troop carriers in the next (the ladder truck
## gets a third row once the big bar's "Ladder truck" mark is reached; before, the row is not
## there at all). A card shows
## the vehicle, its name and type tag, what it can do as round badges (D.vehicle_jobs), icons
## for what it has (tank pips, deck gun, speed, its special) and its price. Locked types (big bar) show a padlock and the stars still
## needed. Tap a card once to pick it (its price turns "Tap again"), again to buy it.
##   open_buy(k)   empty bay k: buy (a shift's purse during one, else the bank)
##   open_swap(k)  bay k between shifts: trade its vehicle in (half its price back)
## Every badge and icon explains itself in a bubble: while the mouse is over it, or after a tap
## until the next one. Such a tap never reaches the card.
## While open during a shift the game is paused.

const D = preload("res://scripts/core/game_data.gd")
const Icons = preload("res://scripts/ui/icons.gd")

const CARD := Vector2(206, 300)
## With the third row the cards are lower and the whole card shrinks to fit the screen.
const CARD_LOW := Vector2(206, 288)
const SHRINK_3_ROWS := 0.76
const PIC := 120       # vehicle picture; it has empty edges, so it takes less height than that
const PIC_LADDER := 96 # ... of the ladder truck: its raised ladder fills the picture to the top
const PIC_H := 78.0
const JOB_PIC := 34    # icon on a job badge
const JOBS_PER_ROW := 3
const JOB_AREA := Vector2(58, 46)   # tap area of a job badge
const STAT_AREA := Vector2(44, 46)  # tap area of a stat icon
const BUBBLE_W := 430.0
## Job id (D.KIND_JOBS) -> its picture. Fighting fire looks the same on every vehicle.
const JOB_ICONS := {"attack": "mode_attack", "attack_water": "mode_attack", "pump": "pump", "rescue": "rescue", "cat": "t_cat",
	"cut": "do_cut", "saw": "do_saw", "high_rescue": "mode_rescue", "high_attack": "mode_attack"}
const JOB_BG := Color(0.8, 0.9, 1.0)
const CREAM := Color(1.0, 0.97, 0.93)
const PICKED := Color(1.0, 0.92, 0.6)
const LOCKED := Color(0.23, 0.27, 0.4)
const GREEN := Color(0.18, 0.6, 0.23)
const GREY := Color(0.56, 0.59, 0.7)

var hud: Node
var game: Node
var bay := -1
var mode := "buy"  # "buy" or "swap"
var armed := ""    # the type tapped once (a second tap buys it)
var title: Label
var sub: Label
var rows := {}     # "engine" / "carrier" / "ladder" -> HBoxContainer of cards
var heads := {}    # the same -> the row's heading (icon and name)
var panel: PanelContainer
var card_size := CARD
var cards := {}    # type id -> Button
var _was_paused := false
var bubble: PanelContainer  # explains the symbol under the mouse or tapped last
var bubble_pic: TextureRect
var bubble_text: Label
var bubble_of: Control      # that symbol (null: no bubble)
var bubble_pinned := false  # opened by a tap: stays when the mouse leaves


func setup(h: Node, g: Node) -> void:
	hud = h
	game = g
	theme = hud.menu_theme()
	hud.place(self, 0, 0, 1, 1, 0, 0, 0, 0)
	visible = false
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.05, 0.12, 0.6)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	hud.place(dim, 0, 0, 1, 1, 0, 0, 0, 0)
	var card := PanelContainer.new()
	var sb: StyleBoxFlat = hud.menu_box(hud.HUD_NAVY, 30, hud.HUD_GOLD, 3, hud.HUD_DEEP, 8)
	sb.content_margin_left = 24
	sb.content_margin_right = 24
	sb.content_margin_top = 18
	sb.content_margin_bottom = 22
	card.add_theme_stylebox_override("panel", sb)
	add_child(card)
	hud.place(card, 0.5, 0.5, 0.5, 0.5, -470, -420, 470, 420)
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel = card
	card.resized.connect(func(): card.pivot_offset = card.size * 0.5)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	card.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	v.add_child(head)
	var hv := VBoxContainer.new()
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hv.add_theme_constant_override("separation", 0)
	head.add_child(hv)
	title = hud.hud_label(hv, 34, hud.HUD_GOLD)
	sub = hud.label(hv, 16)
	sub.add_theme_color_override("font_color", Color(0.87, 0.9, 1.0))
	var close := Button.new()
	close.icon = Icons.tex("close", 30)
	close.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	close.custom_minimum_size = Vector2(60, 60)
	close.focus_mode = Control.FOCUS_NONE
	close.tooltip_text = tr("common.close")
	for st in ["normal", "hover", "pressed"]:
		close.add_theme_stylebox_override(st, hud.menu_box(CREAM if st != "hover" else CREAM.darkened(0.05), 30, hud.HUD_INK, 3, hud.HUD_DEEP, 2 if st == "pressed" else 5))
	close.pressed.connect(self.close)
	head.add_child(close)
	for kind in ["engine", "carrier", "ladder"]:
		var rh := HBoxContainer.new()
		rh.add_theme_constant_override("separation", 10)
		v.add_child(rh)
		heads[kind] = rh
		hud.icon_rect(rh, kind, 38)
		var rl: Label = hud.hud_label(rh, 24, CREAM)
		rl.text = {"engine": tr("picker.row.engines"), "carrier": tr("picker.row.carriers"), "ladder": tr("picker.row.ladders")}[kind]
		rl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 16)
		v.add_child(row)
		rows[kind] = row
	_build_bubble()


## The pictures of the cards as [name, size] pairs, to draw ahead (Icons.prepare).
static func page_icons() -> Array:
	var out := []
	for t in D.VEHICLE_INFO:
		out.append([t, _pic_size(t)])
	for j in JOB_ICONS:
		out.append([JOB_ICONS[j], JOB_PIC])
	return out


static func _pic_size(t: String) -> int:
	return PIC_LADDER if D.vehicle_kind(t) == "ladder" else PIC


func open_buy(k: int) -> void:
	_open(k, "buy")


func open_swap(k: int) -> void:
	_open(k, "swap")


func _open(k: int, m: String) -> void:
	bay = k
	mode = m
	armed = ""
	if not visible and game.in_mission():
		_was_paused = game.paused
		game.paused = true
	visible = true
	refresh()


func close() -> void:
	if visible and game.in_mission():
		game.paused = _was_paused
	visible = false
	armed = ""
	_hide_bubble()


## Money this pick is paid from: the shift's purse during one, else the bank.
func _cash() -> int:
	return int(game.money) if game.in_mission() else int(game.bank)


## What type t costs here (swap: less what the old one sells for).
func price(t: String) -> int:
	if mode == "swap":
		return game.station_mgr.swap_cost(bay, t)
	return int(D.VEHICLE_INFO[t].cost)


func refresh() -> void:
	_hide_bubble()
	var cur: String = game.station_vehicles[bay] if bay >= 0 and bay < game.station_vehicles.size() else ""
	if mode == "swap":
		title.text = tr("picker.swap_title") % [bay + 1, tr(D.VEHICLE_INFO[cur].name)] if cur != "" else tr("picker.bay") % (bay + 1)
		sub.text = tr("picker.swap_refund") % D.num(int(int(D.VEHICLE_INFO[cur].cost) * D.VEHICLE_RESALE)) if cur != "" else ""
	else:
		title.text = tr("picker.buy_title") % (bay + 1)
		sub.text = tr("picker.cash") % D.num(_cash())
	cards.clear()
	var three: bool = game.station_mgr.vehicle_lock("ladder") == 0  # the ladder row only exists once unlocked
	card_size = CARD_LOW if three else CARD
	panel.scale = Vector2.ONE * (SHRINK_3_ROWS if three else 1.0)
	heads["ladder"].visible = three
	rows["ladder"].visible = three
	for kind in rows:
		var row: HBoxContainer = rows[kind]
		for ch in row.get_children():
			row.remove_child(ch)
			ch.queue_free()
		if kind == "ladder" and not three:
			continue
		for t in D.VEHICLE_INFO:
			if D.vehicle_kind(t) == kind:
				_card(row, t, t == cur and mode == "swap")


func _card(row: HBoxContainer, t: String, in_bay: bool) -> void:
	var info: Dictionary = D.VEHICLE_INFO[t]
	var lock: int = game.station_mgr.vehicle_lock(t)
	var cost := price(t)
	var can: bool = lock == 0 and not in_bay and cost <= _cash()
	var b := Button.new()
	b.custom_minimum_size = card_size
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = "%s (%s)" % [tr(info.name), info.tag]
	b.set_meta("state", "in_bay" if in_bay else ("locked" if lock > 0 else ("ok" if can else "money")))
	var bg: Color = LOCKED if lock > 0 else (PICKED if in_bay or armed == t else CREAM)
	for st in ["normal", "hover", "pressed", "disabled"]:
		var sbx: StyleBoxFlat = hud.menu_box(bg.lightened(0.05) if st == "hover" else bg, 22,
			hud.HUD_GOLD if in_bay or armed == t else hud.HUD_INK, 5 if in_bay or armed == t else 3, hud.HUD_DEEP, 2 if st == "pressed" else 6)
		b.add_theme_stylebox_override(st, sbx)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.pressed.connect(_tap.bind(t))
	row.add_child(b)
	cards[t] = b
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_BEGIN
	v.add_theme_constant_override("separation", 2)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(v)
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 10
	v.offset_right = -10
	v.offset_top = 6
	v.offset_bottom = -10
	var pic := TextureRect.new()
	pic.texture = Icons.tex(t, _pic_size(t))
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	pic.custom_minimum_size = Vector2(0, PIC_H)
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if lock > 0:
		pic.modulate = Color(1, 1, 1, 0.4)
	v.add_child(pic)
	var nl: Label = hud.hud_label(v, 22, Color(0.16, 0.1, 0.07) if lock == 0 else Color(0.6, 0.65, 0.78))
	nl.text = tr(info.short)
	nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var tg: Label = hud.label(v, 13)
	tg.text = str(info.tag)
	tg.add_theme_color_override("font_color", Color(0.35, 0.29, 0.23) if lock == 0 else Color(0.6, 0.65, 0.78))
	tg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var last := _jobs(v, t, lock > 0)
	if lock == 0:  # a carrier has a speed at most: it fits beside the badges
		_stats(last if D.vehicle_kind(t) == "carrier" else _symbol_row(v), t)
	var sp := Control.new()
	sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(sp)
	_price_pill(v, t, lock, cost, in_bay, can)
	if mode == "swap" and not in_bay and lock == 0:
		var nt: Label = hud.label(v, 11)
		var cur: String = game.station_vehicles[bay]
		nt.text = tr("picker.swap_price_note") % [D.num(int(info.cost)), D.num(int(int(D.VEHICLE_INFO[cur].cost) * D.VEHICLE_RESALE))]
		nt.add_theme_color_override("font_color", Color(0.35, 0.29, 0.23))
		nt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


## What type t can do, as round badges, JOBS_PER_ROW to a row (dimmed while the type is locked).
## Returns the last row.
func _jobs(parent: Control, t: String, locked: bool) -> HBoxContainer:
	var row: HBoxContainer
	var jobs: Array = D.vehicle_jobs(t)
	for k in jobs.size():
		if k % JOBS_PER_ROW == 0:
			row = _symbol_row(parent)
			if locked:
				row.modulate = Color(1, 1, 1, 0.5)
		var s := _symbol(row, JOB_AREA, "picker.job." + str(jobs[k]), JOB_ICONS[jobs[k]])
		s.set_meta("job", jobs[k])
		var disc := PanelContainer.new()
		var sb: StyleBoxFlat = hud.menu_box(JOB_BG, 22, hud.HUD_INK, 2, Color(0, 0, 0, 0), 0)
		sb.set_content_margin_all(4)
		disc.add_theme_stylebox_override("panel", sb)
		disc.mouse_filter = Control.MOUSE_FILTER_IGNORE
		s.add_child(disc)
		hud.icon_rect(disc, JOB_ICONS[jobs[k]], JOB_PIC)
	return row


## Icons for what type t has: tank pips (one per 10 s), deck gun, speed (only when
## faster or slower than today's), its special.
func _stats(h: HBoxContainer, t: String) -> void:
	var info: Dictionary = D.VEHICLE_INFO[t]
	var kind := D.vehicle_kind(t)
	if kind == "ladder":  # reach in storeys, no tank
		_stat_box(h, "reach", 34)
		_stat_box(h, "no_tank", 30)
	elif kind == "engine":
		var tank := float(info.tank)
		var tv := _stat_box(h, "water", 30, "tank" if tank > 0.0 else "no_tank")
		var pips := HBoxContainer.new()
		pips.add_theme_constant_override("separation", 2)
		pips.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tv.add_child(pips)
		for k in 4:
			var p := Panel.new()
			p.custom_minimum_size = Vector2(10, 14)
			p.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var on: bool = k < int(ceil(tank / 10.0))
			p.add_theme_stylebox_override("panel", hud.menu_box(Color(0.18, 0.55, 1.0) if on else Color(0.85, 0.8, 0.72), 2, hud.HUD_INK, 1, Color(0, 0, 0, 0), 0))
			pips.add_child(p)
		if tank <= 0.0:
			tv.modulate = Color(1, 1, 1, 0.45)
		_stat_box(h, "deck_gun" if bool(info.deck_gun) else "no_deck_gun", 34)
	var spd := float(info.get("speed", 1.0))
	if not is_equal_approx(spd, 1.0):  # normal speed: nothing to show
		_stat_box(h, "fast" if spd > 1.0 else "slow", 30)
	if str(info.get("special", "")) != "":
		_stat_box(h, str(info.special), 34)


## One stat icon. `stat`: what it says, if that is not the icon's own name.
func _stat_box(parent: Control, icon: String, size: int, stat := "") -> VBoxContainer:
	var b := VBoxContainer.new()
	b.alignment = BoxContainer.ALIGNMENT_CENTER
	b.add_theme_constant_override("separation", 1)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_symbol(parent, STAT_AREA, "picker.stat." + (stat if stat != "" else icon), "no_tank" if stat == "no_tank" else icon).add_child(b)
	hud.icon_rect(b, icon, size)
	return b


func _symbol_row(parent: Control) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 2)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(h)
	return h


## The area of one symbol on a card. It keeps the mouse and taps to itself, so the card under it
## is not picked, and shows text `key` with picture `icon` in the bubble.
func _symbol(parent: Control, area: Vector2, key: String, icon: String) -> CenterContainer:
	var s := CenterContainer.new()
	s.custom_minimum_size = area
	s.mouse_filter = Control.MOUSE_FILTER_STOP
	s.set_meta("explains", key)
	s.mouse_entered.connect(_show_bubble.bind(s, icon, false))
	s.mouse_exited.connect(func():
		if bubble_of == s and not bubble_pinned:
			_hide_bubble())
	s.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			if bubble_of == s and bubble_pinned:
				_hide_bubble()
			else:
				_show_bubble(s, icon, true))
	parent.add_child(s)
	return s


# ---------------------------------------------------------------- the explaining bubble

func _build_bubble() -> void:
	bubble = PanelContainer.new()
	var sb: StyleBoxFlat = hud.menu_box(hud.HUD_NAVY_LIGHT, 18, hud.HUD_GOLD, 3, hud.HUD_DEEP, 5)
	sb.set_content_margin_all(12)
	bubble.add_theme_stylebox_override("panel", sb)
	bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bubble.visible = false
	add_child(bubble)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bubble.add_child(h)
	bubble_pic = hud.icon_rect(h, "info", 56)
	bubble_text = hud.label(h, 20)
	bubble_text.add_theme_color_override("font_color", hud.HUD_CREAM)
	bubble_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bubble_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bubble_text.custom_minimum_size.x = BUBBLE_W - 56 - 12 - 24
	bubble_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bubble.minimum_size_changed.connect(_place_bubble)


func _show_bubble(s: Control, icon: String, pin: bool) -> void:
	bubble_of = s
	bubble_pinned = pin
	bubble_pic.texture = Icons.tex(icon, 56)
	bubble_text.text = tr(str(s.get_meta("explains")))
	bubble.visible = true
	_place_bubble()


## Centred above its symbol, clear of the finger, and inside the screen (below it at the top edge).
func _place_bubble() -> void:
	if bubble_of == null:
		return
	bubble.size = Vector2.ZERO  # shrink to the text
	var at := bubble_of.get_global_rect()
	var y := at.position.y - bubble.size.y - 8.0
	bubble.position = Vector2(clampf(at.get_center().x - bubble.size.x * 0.5, 8.0, maxf(8.0, size.x - bubble.size.x - 8.0)),
		y if y >= 8.0 else at.end.y + 8.0)


func _hide_bubble() -> void:
	bubble_of = null
	bubble_pinned = false
	bubble.visible = false


## A tap anywhere else closes a bubble that a tap opened (the tap still does its own work).
func _input(ev: InputEvent) -> void:
	if bubble_pinned and ev is InputEventMouseButton and ev.pressed and not bubble_of.get_global_rect().has_point(ev.position):
		_hide_bubble()


func _price_pill(parent: Control, t: String, lock: int, cost: int, in_bay: bool, can: bool) -> void:
	var pill := PanelContainer.new()
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var col: Color = GREEN if can else GREY
	if lock > 0:
		col = Color(0, 0, 0, 0.35)
	var psb: StyleBoxFlat = hud.menu_box(col, 999, hud.HUD_INK, 3, hud.HUD_DEEP if lock == 0 else Color(0, 0, 0, 0), 4 if lock == 0 else 0)
	psb.content_margin_left = 14
	psb.content_margin_right = 16
	psb.content_margin_top = 2
	psb.content_margin_bottom = 2
	pill.add_theme_stylebox_override("panel", psb)
	parent.add_child(pill)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_child(h)
	var txt := ""
	if lock > 0:
		hud.icon_rect(h, "star", 26)
		txt = str(lock)
	elif in_bay:
		hud.icon_rect(h, "check", 24)
		txt = tr("picker.in_bay")
	else:
		hud.icon_rect(h, "coin", 26)
		if armed == t:
			txt = tr("picker.tap_again")
		elif mode == "swap":
			txt = (tr("picker.swap_cost") % D.num(cost)) if cost >= 0 else (tr("picker.swap_gain") % D.num(-cost))
		else:
			txt = "$%s" % D.num(cost)
	var l: Label = hud.hud_label(h, 22 if mode == "buy" or armed == t or in_bay else 19, hud.HUD_GOLD if lock > 0 else Color.WHITE)
	l.text = txt
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if lock > 0:
		hud.icon_rect(h, "lock", 24)


## First tap picks a card, the second buys (or swaps) it. A locked or too dear one
## only says why.
func _tap(t: String) -> void:
	var st := str(cards[t].get_meta("state")) if cards.has(t) else ""
	if st == "locked":
		game.callout(tr("radio.shop.vehicle_locked") % [tr(D.VEHICLE_INFO[t].name), game.station_mgr.vehicle_lock(t)])
		return
	if st == "money":
		game.callout(tr("radio.shop.no_money_for") % tr(D.VEHICLE_INFO[t].name))
		return
	if st != "ok":
		return
	if armed != t:
		armed = t
		refresh()
		return
	var ok: bool = game.station_mgr.swap_vehicle(bay, t) if mode == "swap" else game.station_mgr.buy_vehicle(bay, t)
	close()
	if ok:
		hud.bay_shop.bay_sig = ""
		hud.bay_shop.station_sig = ""
