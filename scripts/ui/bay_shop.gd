extends RefCounted
## Buying for hud.gd: the shop during a shift (opens from the job bar's Shop button: buy
## a vehicle for an empty bay, build the next bay) and the Station card in the main menu
## (bays bought, sold and built at once, Start over). Every buy / build / sell takes a
## second tap (_confirm_button).
## Holds hud as `hud` (panels, colours, widget helpers, the confirm state) and main as
## `game`. hud keeps shop_panel and station_panel, which it shows, hides and measures; the button lists live here.

const D = preload("res://scripts/core/game_data.gd")
const Icons = preload("res://scripts/ui/icons.gd")
const BUY_GREEN := Color(0.2, 0.62, 0.24)  # the same green as the HUD's shop button

var hud: CanvasLayer
var game: Node
var shop_box: VBoxContainer       # the shop's buttons
var bay_sig := ""                 # rebuild the shop only when something changed ("" = at once)
var _due_ms := 0                  # since when a rebuild of the shop waits for a held button (0 = none does)
var station_box: VBoxContainer    # the Station card's rows
var station_sig := ""
var station_warning: PanelContainer  # the Station card's missing vehicle strip (fill_warning)


func _init(h: CanvasLayer) -> void:
	hud = h


## The shop (Shop button on the job bar): every empty bay offers the vehicles, a bay being
## built shows its time left, the next plot offers a new bay. Buying takes a second tap.
func build_shop() -> void:
	hud.shop_panel = PanelContainer.new()
	hud.shop_panel.theme = hud.menu_theme()
	var sb: StyleBoxFlat = hud.menu_box(hud.MENU_CREAM, 22, hud.HUD_INK, 3, hud.HUD_DEEP, 6)
	sb.set_content_margin_all(14)
	hud.shop_panel.add_theme_stylebox_override("panel", sb)
	hud.root.add_child(hud.shop_panel)
	hud.place(hud.shop_panel, 1, 1, 1, 1, -16, hud.bar_top(), -16, hud.bar_top())
	hud.shop_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	hud.shop_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	hud.shop_panel.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	v.add_child(head)
	hud.icon_rect(head, "build", 32).custom_minimum_size = Vector2(36, 36)
	var t: Label = hud.hud_label(head, 26, hud.MENU_RED)
	t.text = tr("shop.title")
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var close := Button.new()
	close.icon = Icons.tex("close", 24)
	close.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	close.expand_icon = false
	close.add_theme_constant_override("h_separation", 0)
	for st in ["normal", "hover", "pressed"]:
		var csb: StyleBoxFlat = hud.menu_box(Color(1.0, 0.93, 0.8) if st == "hover" else Color.WHITE, 14, Color(0.9, 0.84, 0.75), 2, hud.MENU_SHADE, 2 if st == "pressed" else 4)
		csb.set_content_margin_all(0)
		close.add_theme_stylebox_override(st, csb)
	close.custom_minimum_size = Vector2(hud.TOUCH_MIN, hud.TOUCH_MIN)
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(toggle)
	head.add_child(close)
	shop_box = VBoxContainer.new()
	shop_box.add_theme_constant_override("separation", 8)
	v.add_child(shop_box)
	hud.shop_panel.visible = false


func toggle() -> void:
	hud.shop_panel.visible = not hud.shop_panel.visible
	bay_sig = ""


## Every button on the bar and in the shop (tests, touch checks).
func bar_buttons() -> Array[Button]:
	var out: Array[Button] = hud.job_bar.buttons()
	for b in shop_box.get_children():
		if b is Button and not b.is_queued_for_deletion():
			out.append(b)
	return out


## Whether the shop has anything to show, by the same rules as refresh_shop(): an empty bay,
## a bay being built, or a next bay (also when it is too dear or still locked behind stars).
func has_offers() -> bool:
	var built: int = game.station_mgr.bays_built()
	for k in mini(built, D.MAX_BAYS):
		if game.station_vehicles[k] == "":
			return true
	return built < D.MAX_BAYS and (game.station_mgr.bay_building(built)
		or game.station_mgr.next_bay_cost() >= 0 or game.station_mgr.bay_lock(built) > 0)


func refresh_shop() -> void:
	var sig := "%d|%d|%s" % [int(game.money) / 10, game.career.lifetime, hud.confirm_sig()]
	for k in D.MAX_BAYS:
		sig += "|" + game.station_mgr.bay_status(k)
	if sig == bay_sig:
		_due_ms = 0
		return
	if _due_ms == 0:
		_due_ms = Time.get_ticks_msec()
	if bay_sig != "" and hud.press_waits(hud.shop_panel, _due_ms):
		return
	_due_ms = 0
	bay_sig = sig
	for ch in shop_box.get_children():
		ch.queue_free()
	var built: int = game.station_mgr.bays_built()
	var offered := false
	for k in D.MAX_BAYS:
		if k < built:
			if game.station_vehicles[k] != "":
				continue
			var bb := _bay_button(tr("shop.bay_buy") % [k + 1, D.num(_cheapest_vehicle())], 300)
			hud.set_icon(bb, Icons.tex("engine", hud.BAY_ICON))
			bb.set_meta("bay", k)
			bb.pressed.connect(func():
				if game.station_vehicles[k] == "":  # filled while the button was held: nothing to buy
					hud.picker.open_buy(k))
			offered = true
		elif game.station_mgr.bay_building(k):
			var lb := _bay_button(tr("shop.bay_status") % [k + 1, game.station_mgr.bay_status(k)], 300)
			hud.set_icon(lb, Icons.tex("bay", hud.BAY_ICON))
			lb.disabled = true
		elif k == built:
			var cost: int = game.station_mgr.next_bay_cost()
			if cost < 0 and game.station_mgr.bay_lock(k) > 0:
				var left: int = game.station_mgr.bay_lock(k)
				var lkb := _bay_button(tr_n("shop.bay_locked", "shop.bay_locked", left) % [k + 1, left], 300)
				hud.set_icon(lkb, Icons.tex("lock", hud.BAY_ICON))
				lkb.disabled = true
				lkb.set_meta("lock", left)
			if cost >= 0:
				var nb := _bay_button(tr("shop.build_bay") % [k + 1, D.num(cost), int(D.BAY_BUILD_TIME)], 300)
				hud.set_icon(nb, Icons.tex("bay", hud.BAY_ICON))
				nb.disabled = game.money < cost
				_confirm_button(nb, "bay", func(): game.station_mgr.build_bay())
				offered = true
			break
	if not offered:
		var l: Label = hud.label(shop_box, 16)
		l.text = tr("shop.all_bays_full")


## The cheapest vehicle in the shop now (what an empty bay's button says "from").
func _cheapest_vehicle() -> int:
	var best := 1 << 30
	for t in D.VEHICLE_INFO:
		if game.station_mgr.vehicle_lock(t) == 0:
			best = mini(best, int(D.VEHICLE_INFO[t].cost))
	return best


func _bay_button(text: String, width: float) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(width, hud.TOUCH_MIN + 8)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_size_override("font_size", 16)
	shop_box.add_child(b)
	return b


## Main menu: the station between missions. Bays are built at once here.
func refresh_station() -> void:
	if not hud.station_panel.visible:
		return
	var sig := "%d|%d|%s|%s" % [game.bank, game.career.lifetime, ",".join(game.station_vehicles), hud.confirm_sig()]
	if sig == station_sig:
		return
	station_sig = sig
	for ch in station_box.get_children():
		ch.queue_free()
	fill_warning(station_warning)
	var bank: Label = hud.label(station_box, 22)
	bank.text = tr("station.bank") % D.num(game.bank)
	var built: int = game.station_mgr.bays_built()
	# One grid for all bays (picture, name, Swap, Sell or Buy), so the buttons line up whatever their texts.
	var rows := GridContainer.new()
	rows.columns = 4
	rows.add_theme_constant_override("h_separation", 6)
	rows.add_theme_constant_override("v_separation", 8)
	station_box.add_child(rows)
	for k in built:
		var kind: String = game.station_vehicles[k]
		var ic: TextureRect = hud.icon_rect(rows, kind if kind != "" else "bay", 40)
		ic.custom_minimum_size = Vector2(44, 44)
		var l: Label = hud.label(rows, 15)
		l.custom_minimum_size = Vector2(130, 0)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.text = tr("station.bay_row") % [k + 1, tr(D.VEHICLE_INFO[kind].name) if kind != "" else tr("station.bay_empty")]
		if kind == "":
			var gap := Control.new()  # nothing to swap
			gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
			rows.add_child(gap)
			var b := _station_button(rows, tr("station.buy"))
			hud.set_icon(b, Icons.tex("coin", 32))
			_color_button(b, BUY_GREEN)
			b.set_meta("bay", k)
			b.pressed.connect(func(): hud.picker.open_buy(k))
		else:
			var wb := _station_button(rows, tr("station.swap"))
			hud.set_icon(wb, Icons.tex("retry", 32))
			wb.set_meta("swap", k)
			wb.pressed.connect(func(): hud.picker.open_swap(k))
			var sb := _station_button(rows, tr("station.sell") % D.num(int(int(D.VEHICLE_INFO[kind].cost) * D.VEHICLE_RESALE)))
			_color_button(sb, hud.MENU_RED)
			_confirm_button(sb, "sell%d" % k, func(): game.station_mgr.sell_vehicle(k))
	var cost: int = game.station_mgr.next_bay_cost()
	if cost >= 0:
		var nb := _station_button(station_box, tr("station.build_bay") % [built + 1, D.num(cost)])
		hud.set_icon(nb, Icons.tex("bay", 32))
		nb.disabled = game.bank < cost
		_confirm_button(nb, "sbay", func(): game.station_mgr.build_bay())
	elif game.station_mgr.bay_lock(built) > 0:
		var left: int = game.station_mgr.bay_lock(built)
		var lkb := _station_button(station_box, tr_n("station.bay_locked", "station.bay_locked", left) % [built + 1, left])
		hud.set_icon(lkb, Icons.tex("lock", 32))
		lkb.disabled = true
		lkb.set_meta("lock", left)
	else:
		hud.label(station_box, 14).text = tr("station.all_bays_built") % D.MAX_BAYS
	var hint: Label = hud.label(station_box, 13)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.text = tr("station.hint") % int(D.BAY_BUILD_TIME)
	var rs := _station_button(station_box, tr("station.start_over"))
	_confirm_button(rs, "reset", func(): game.station_mgr.reset_station())


func _station_button(parent: Control, text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, hud.TOUCH_MIN)
	parent.add_child(b)
	return b


## Fills a station button with `col` and white text: buying is green, selling red.
func _color_button(b: Button, col: Color) -> void:
	for st in ["normal", "hover", "pressed", "hover_pressed"]:
		var c: Color = col.lightened(0.1) if st == "hover" else (col.darkened(0.1) if st.ends_with("pressed") else col)
		var sb: StyleBoxFlat = hud.menu_box(c, 16, col.darkened(0.25), 2, col.darkened(0.45), 2 if st == "pressed" else 4)
		sb.set_content_margin_all(8)
		b.add_theme_stylebox_override(st, sb)
	for f in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(f, Color.WHITE)


## Station: the bays, buying and selling between shifts.
func build_station() -> void:
	var made: Array = hud.menu_card(tr("station.title"), "station", 560, 640)
	hud.station_panel = made[0]
	# Header: the bays belong to the active save only (chip before the close button).
	var head: HBoxContainer = (made[1] as VBoxContainer).get_child(0)
	head.move_child(hud.save_chip(head), head.get_child_count() - 2)
	station_warning = warning_strip(made[1])
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	(made[1] as VBoxContainer).add_child(sc)
	station_box = VBoxContainer.new()
	station_box.add_theme_constant_override("separation", 8)
	station_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(station_box)


## An empty strip for fill_warning.
func warning_strip(parent: Control) -> PanelContainer:
	var strip := PanelContainer.new()
	var sb: StyleBoxFlat = hud.menu_box(Color(1.0, 0.93, 0.7), 16, Icons.MENU_ORANGE, 3, Color.TRANSPARENT, 0)
	sb.set_content_margin_all(10)
	strip.add_theme_stylebox_override("panel", sb)
	strip.visible = false
	parent.add_child(strip)
	return strip


## Shows in `strip` which vehicle kinds the station lacks (station_manager.gd missing_kinds): a warning sign,
## a picture of each and a sentence, with a button to the Station card if `to_station`. Hidden if none is
## missing. It only informs: a shift can be started all the same.
func fill_warning(strip: PanelContainer, to_station := false) -> void:
	for ch in strip.get_children():
		strip.remove_child(ch)
		ch.queue_free()
	var missing: Array[String] = game.station_mgr.missing_kinds()
	strip.visible = not missing.is_empty()
	if missing.is_empty():
		return
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	strip.add_child(row)
	hud.icon_rect(row, "warning", 48)
	for kind in missing:
		hud.icon_rect(row, kind, 56)
	var l: Label = hud.label(row, 17)
	l.text = tr("station.missing_both" if missing.size() > 1 else
		("station.missing_engine" if missing[0] == "engine" else "station.missing_carrier"))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if to_station:
		var b := _station_button(row, tr("menu.station"))
		hud.set_icon(b, Icons.tex("station", 36))
		_color_button(b, Color(0.18, 0.49, 0.88))  # as the main menu's Station button
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		b.pressed.connect(hud._open_station)


## A buy / build / sell button that needs a second tap: the first turns it into
## "Tap to confirm" for a few seconds.
func _confirm_button(b: Button, key: String, action: Callable) -> void:
	if hud.confirm_pending(key):
		b.text = tr("shop.tap_again") + b.text.get_slice("\n", 0)
		b.modulate = Color(1.0, 0.85, 0.4)
	b.button_down.connect(func():
		if hud.confirm_pending(key):  # a second tap begun in time counts, however late it is released
			hud.confirm_ms = Time.get_ticks_msec())
	b.pressed.connect(func():
		if hud.confirm_pending(key):
			hud.confirm_key = ""
			action.call()
		else:
			hud.confirm_key = key
			hud.confirm_ms = Time.get_ticks_msec()
		bay_sig = ""
		station_sig = "")
