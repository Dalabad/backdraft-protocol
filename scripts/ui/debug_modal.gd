extends Control
## Debug modal (F12, or the bug button): change the active slot's career to try features
## without playing for hours. Sections top to bottom: Stars, Money, Big bar,
## Skill trees, Looks, Shift, Sky, Incidents, Test map, Career. Every change marks the
## slot as "debug" (career.debug_used): it keeps no best scores from then on.
## The game is paused while the modal is open.

const Icons = preload("res://scripts/ui/icons.gd")
const D = preload("res://scripts/core/game_data.gd")
const CloudFx = preload("res://scripts/fx/cloud_fx.gd")

var hud: Node
var game: Node
var stars_label: Label
var money_label: Label
var set_field: SpinBox
var shift_buttons: Array[Button] = []
var shift_note: Label
var test_map_button: Button
var incident_buttons := {}  # incident kind -> its button: starts one now (any shift, the test map too)
var test_map_leave: Button
var reset_button: Button
var reset_confirm: Button
var node_buttons := {}  # skill tree node id -> its toggle button
var style_buttons := {}  # station style id -> its button (pressed = the one picked)
var uniform_buttons := {}  # uniform id -> its button (pressed = the one worn)
var tod_buttons: Array[Button] = []  # time of day, in D.TIME_OF_DAY order (pressed = the current one)
var weather_buttons: Array[Button] = []  # Fair, Cloudy, Storm: off when the town has no clouds (tests)
var _was_paused := false

## The incidents the Incidents row starts: button text, icon, tooltip, and the callout when
## the town has no place for one right now.
const INCIDENTS := {
	"house_fire": {"name": "House fire", "icon": "house", "tip": "A building catches fire, one person trapped inside",
		"none": "no building left to set alight."},
	"crash": {"name": "Crash", "icon": "crash", "tip": "A car crash near a junction: one trapped, a fuel leak that lights",
		"none": "no road stretch near a junction is clear."},
	"car_fire": {"name": "Car fire", "icon": "car_fire", "tip": "A car parked in a shop's lot catches fire",
		"none": "no car is parked in a lot right now."},
	"cat": {"name": "Cat", "icon": "t_cat", "tip": "A cat gets stuck up a tree near a road",
		"none": "no tree near a road is clear of fire."},
	"bin": {"name": "Bin fire", "icon": "t_bin", "tip": "A wheelie bin burns at the kerb in front of a house",
		"none": "no house front by a street is clear of fire."},
	"fallen": {"name": "Fallen tree", "icon": "t_fallen", "tip": "A roadside tree falls across the street and closes it",
		"none": "no tree beside a street is clear of fire and traffic."},
	"grass": {"name": "Grass fire", "icon": "t_grass", "tip": "An open lawn catches fire and the flames spread fast over the grass",
		"none": "no open lawn is clear of fire."},
	"barn": {"name": "Barn fire", "icon": "t_hay", "tip": "The farm's barn or the hay beside it burns, fast",
		"none": "no farm here, or its barn has burnt."},
	"field": {"name": "Field fire", "icon": "t_field", "tip": "A field of ripe crops burns and the flames spread fast",
		"none": "no ripe field near a street is clear of fire."},
	"gas": {"name": "Gas leak", "icon": "t_gas", "tip": "A house smells of gas: people inside, the valve open, traffic on the road",
		"none": "no house by a straight road is clear of fire."},
	"flood": {"name": "Flooding", "icon": "t_flood", "tip": "A burst pipe in a house or a broken hydrant floods the street",
		"none": "no house or hydrant has room for the water."},
	"storm": {"name": "Storm", "icon": "t_storm", "tip": "A storm rolls in: rain slows the fires, lightning and wind start storm calls",
		"none": "a storm is on already."},
	"flareup": {"name": "Flare-up", "icon": "fire_normal", "tip": "A spot put out lately lights again (else a new fire)",
		"none": ""},
}


func setup(h: Node, g: Node) -> void:
	hud = h
	game = g
	theme = hud.menu_theme()
	hud.place(self, 0, 0, 1, 1, 0, 0, 0, 0)
	visible = false
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.05, 0.12, 0.6)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP  # nothing behind can be tapped
	add_child(dim)
	hud.place(dim, 0, 0, 1, 1, 0, 0, 0, 0)
	var card := PanelContainer.new()
	var sb: StyleBoxFlat = hud.menu_box(hud.HUD_NAVY, 26, hud.HUD_GOLD, 4, hud.HUD_DEEP, 8)
	sb.set_content_margin_all(22)
	card.add_theme_stylebox_override("panel", sb)
	add_child(card)
	hud.place(card, 0.5, 0.5, 0.5, 0.5, -520, -330, 520, 330)  # grows to fit its sections
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card.grow_vertical = Control.GROW_DIRECTION_BOTH
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	card.add_child(v)
	# Title row: bug, "Debug", note, close.
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	v.add_child(head)
	hud.icon_rect(head, "bug", 44)
	var t: Label = hud.hud_label(head, 34, hud.HUD_GOLD)
	t.text = "Debug"
	var note := _note(head, "F12 or Esc closes · changes this save only")
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	note.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var close := Button.new()
	close.icon = Icons.tex("close", 28)
	close.custom_minimum_size = Vector2(hud.TOUCH_MIN, hud.TOUCH_MIN)
	close.focus_mode = Control.FOCUS_NONE
	close.tooltip_text = "Close"
	close.pressed.connect(self.close)
	head.add_child(close)
	# Stars
	var sr := _section(v, "star", "Stars")
	stars_label = hud.hud_label(sr, 24, Color.WHITE)
	var br := _row(v)
	for n in [1, 5, 20]:
		_button(br, "+%d" % n, "star", func(): _act(func(): game.career.debug_add(n)))
	_button(br, "Wallet 0", "coin", func(): _act(game.career.debug_empty_wallet))
	set_field = SpinBox.new()
	set_field.min_value = 0
	set_field.max_value = 999
	set_field.custom_minimum_size = Vector2(110, hud.TOUCH_MIN)
	set_field.get_line_edit().add_theme_font_size_override("font_size", 20)
	br.add_child(set_field)
	_button(br, "Set total", "", func(): _act(func(): game.career.debug_set(int(set_field.value))))
	# Money: the shift's purse during one, else the bank.
	var mny := _section(br, "coin", "Money")  # on the stars row: the modal must fit the screen
	for n in [1000, 5000, 20000]:
		_button(mny, "+$%s" % D.num(n), "coin", func(): _act(func(): game.station_mgr.debug_add_money(n)))
	money_label = hud.hud_label(mny, 24, Color.WHITE)
	# Big bar: tap a mark to jump the lifetime stars to it (and see its unlock card).
	_section(v, "trophy", "Big bar")
	var mr := _row(v)
	mr.add_theme_constant_override("separation", 6)
	for m in D.BAR_MARKS:
		var mb := _button(mr, str(m.stars), str(m.icon), _jump.bind(m))
		mb.tooltip_text = tr(m.name)
		mb.set_meta("mark", m.id)
	var mr2 := mr  # (same row: the modal must fit the screen)
	_button(mr2, "All marks", "check", func(): _act(func(): game.career.debug_set(int(D.BAR_MARKS.back().stars))))
	_button(mr2, "Back to 0", "retry", func(): _act(func(): game.career.debug_set(0)))
	# Skill trees: tap a node to switch it on or off (free, in any order).
	var th := _section(v, "tree", "Skill trees")
	_button(th, "Reset all trees", "trash", func():
		for tr0 in D.TREES:
			game.career.debug_tree_reset(tr0.id)
		_act(func(): pass))
	for tree in D.TREES:
		var tree_row := _row(v)
		tree_row.add_theme_constant_override("separation", 4)
		var tl: Label = hud.hud_label(tree_row, 18, hud.HUD_CREAM)
		tl.text = tr(tree.name)
		tl.custom_minimum_size = Vector2(110, 0)
		tl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		for nd in tree.nodes:
			var nb := Button.new()
			nb.toggle_mode = true
			nb.icon = Icons.tex(str(nd.icon), 30)
			nb.custom_minimum_size = Vector2(hud.TOUCH_MIN, hud.TOUCH_MIN)
			nb.focus_mode = Control.FOCUS_NONE
			nb.tooltip_text = tr(nd.name)
			nb.pressed.connect(func(): _act(func(): game.career.debug_toggle(nd.id)))
			tree_row.add_child(nb)
			node_buttons[nd.id] = nb
		_button(tree_row, "All", "check", func(): _act(func(): game.career.debug_tree_all(tree.id)))
		_button(tree_row, "Reset", "retry", func(): _act(func(): game.career.debug_tree_reset(tree.id)))
	# Looks: any uniform or station style, locked or not (switches its node on too).
	var lk := _section(v, "looks", "Looks")
	for uid in D.UNIFORMS:
		var ub := _pick_button(lk, "u_" + uid, tr(D.UNIFORMS[uid].name), func(): _act(func(): game.career.debug_uniform(uid)))
		uniform_buttons[uid] = ub
	var stl: Label = hud.hud_label(lk, 18, hud.HUD_CREAM)
	stl.text = "  Station (next shift):"
	stl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	for sid in D.STATION_STYLES:
		style_buttons[sid] = _pick_button(lk, "s_" + sid, tr(D.STATION_STYLES[sid].name), func(): _act(func(): game.career.debug_style(sid)))
	# Shift
	var shr := _section(v, "mission", "Shift")  # buttons on the title row: the modal must fit the screen
	shift_buttons.append(_button(shr, "+5 min", "fast", func(): _act(_skip_block)))
	shift_buttons.append(_button(shr, "Win now", "trophy", func(): _act(_end.bind(true))))
	shift_buttons.append(_button(shr, "Fail now", "burnt", func(): _act(_end.bind(false))))
	shift_note = _note(shr, "")
	# Sky: time of day (as on the New card: day, sunset, night, day to night) and how
	# cloudy it is (cloud_fx.gd, eased over a few seconds). Neither is saved.
	var wr := _section(v, "day_night", "Sky")
	for k in D.TIME_OF_DAY.size():
		tod_buttons.append(_pick_button(wr, ["sun", "sunset", "moon", "day_night"][mini(k, 3)],
			tr(D.TIME_OF_DAY[k].name), _set_time_of_day.bind(k)))
	for w in [["Fair", "sun", CloudFx.FAIR_COVER], ["Cloudy", "cloud", 0.65], ["Storm clouds", "t_storm", 1.0]]:
		weather_buttons.append(_button(wr, str(w[0]), str(w[1]), _set_weather.bind(float(w[2]))))
	# Incidents: one of each kind starts now, in any shift and on the test map. The house
	# fire has a person trapped inside and the crash one trapped and a fuel leak that lights.
	var ir := _section(v, "tree_incidents", "Incidents")
	for kind in INCIDENTS:
		var info: Dictionary = INCIDENTS[kind]
		var ib := _button(ir, tr(info.name), str(info.icon), _spawn.bind(kind))
		ib.tooltip_text = str(info.tip)
		incident_buttons[kind] = ib
	# Test map: a fixed town with every vehicle in its bay and houses that burn for good
	# (test_map.gd). A practice shift: nothing of it is saved and no stars are earned.
	var tm := _section(v, "map", "Test map")
	test_map_button = _button(tm, "Test map", "map", _open_test_map)
	test_map_button.tooltip_text = "A station with every vehicle, and burning houses of each fire type"
	test_map_leave = _button(tm, "Back to menu", "home", _leave_test_map)
	_note(tm, "Practice: nothing is saved")
	# Career
	var cr := _section(v, "saves", "Career")
	reset_button = _button(cr, "Reset career", "trash", func(): reset_confirm.visible = true)
	reset_confirm = _button(cr, "Yes, reset stars", "retry", func():
		reset_confirm.visible = false
		_act(game.career.debug_reset))
	reset_confirm.visible = false
	_note(cr, "Station and money stay")


func open() -> void:
	_was_paused = game.paused
	game.paused = true
	reset_confirm.visible = false
	set_field.value = game.career.lifetime
	visible = true
	refresh()


func close() -> void:
	visible = false
	game.paused = _was_paused


## Labels and which buttons work right now (the HUD calls this every frame while open).
func refresh() -> void:
	var c = game.career
	stars_label.text = "%s total · %s to spend" % [D.num(c.lifetime), D.num(c.wallet())]
	money_label.text = "$%s %s" % [D.num(game.station_mgr._cash()), "this shift" if game.in_mission() else "in the bank"]
	for id in node_buttons:
		(node_buttons[id] as Button).set_pressed_no_signal(c.has(id))
	for sid in style_buttons:
		(style_buttons[sid] as Button).set_pressed_no_signal(c.style_built() == sid)
	for uid in uniform_buttons:
		(uniform_buttons[uid] as Button).set_pressed_no_signal(c.uniform_worn() == uid)
	var in_shift: bool = game.state == game.State.PLAYING and not game.demo and not game.practice
	for b in shift_buttons:
		b.disabled = not in_shift
	for kind in incident_buttons:
		(incident_buttons[kind] as Button).disabled = game.state != game.State.PLAYING or game.demo
	shift_buttons[0].tooltip_text = "Endless: earns the next 5-minute stars"
	shift_note.text = "" if in_shift else "Only during a shift"
	for b in weather_buttons:
		b.disabled = not is_instance_valid(game.clouds)
	for k in tod_buttons.size():
		tod_buttons[k].set_pressed_no_signal(game.time_of_day == k)
	test_map_button.visible = not game.test_map
	test_map_leave.visible = game.test_map


## Start incident `kind` (an INCIDENTS key) now; the modal closes to show it. A callout
## says why if the town has no place for it right now.
func _spawn(kind: String) -> void:
	close()
	var dir = game.incident_dir
	var ok := true
	match kind:
		"house_fire":
			ok = dir.outbreak(0, 1)
		"crash":
			ok = dir.accident(1, true)
		"car_fire":
			ok = dir.car_fire()
		"cat":
			ok = dir.cat_call()
		"bin":
			ok = dir.bin_fire()
		"fallen":
			ok = dir.fallen_tree()
		"grass":
			ok = dir.grass_fire()
		"barn":
			ok = dir.outbreak(1, 1, false, true)
		"field":
			ok = dir.field_fire()
		"gas":
			ok = dir.gas_leak()
		"flood":
			ok = dir.flood()
		"storm":
			ok = dir.storm()
			if ok:
				game.storm.skip_ramp()  # (no 12 s wait for the rain: the storm is on at once)
		"flareup":
			dir.flareup()
	if not ok:
		game.callout("Debug: %s" % INCIDENTS[kind].none)


## Run a change; the slot is now a debug slot.
func _act(fn: Callable) -> void:
	game.career.debug_used = true
	fn.call()
	game.career.save()
	game.apply_looks()
	refresh()


## Change the time of day for this shift only: the New card's pick stays as saved.
func _set_time_of_day(k: int) -> void:
	game.set_time_of_day(k, false)
	refresh()


## Ease the sky to a new cloud cover. Scenery only: the career is not touched.
func _set_weather(cover: float) -> void:
	if is_instance_valid(game.clouds):
		game.clouds.set_cover(cover)


## Jump the shift to the end of the current 5-minute block of playing time (endless earns
## its stars on the next tick).
func _skip_block() -> void:
	var block := D.ENDLESS_STAR_BLOCK
	var to: float = (floorf(game.play_time / block) + 1.0) * block
	game.mission_time += to - game.play_time
	game.play_time = to


## Lifetime stars to mark m, then its unlock card (the modal closes to show it).
func _jump(m: Dictionary) -> void:
	_act(func(): game.career.debug_set(int(m.stars)))
	close()
	hud.unlock_card.show_marks([m])


## End the shift now, won or lost: the end card shows the stars it earned.
func _end(victory: bool) -> void:
	close()
	game.paused = false
	game._end_mission(victory, "Debug: shift %s." % ("won" if victory else "lost"))


## Leave whatever is going on for the test map.
func _open_test_map() -> void:
	close()
	game.tmap.start()


## Back to the menu from the test map (the same as End shift there).
func _leave_test_map() -> void:
	close()
	game.end_shift()


# ---------------------------------------------------------------- building blocks

## A square toggle button with a picture (a look to pick).
func _pick_button(parent: Control, icon: String, tip: String, cb: Callable) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.icon = Icons.tex(icon, 36)
	b.custom_minimum_size = Vector2(hud.TOUCH_MIN, hud.TOUCH_MIN)
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = tip
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _section(parent: Control, icon: String, title: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	parent.add_child(h)
	hud.icon_rect(h, icon, 32)
	var l: Label = hud.hud_label(h, 24, hud.HUD_GOLD)
	l.text = title
	return h


func _row(parent: Control) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	parent.add_child(h)
	return h


func _button(parent: Control, text: String, icon: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	if icon != "":
		b.icon = Icons.tex(icon, 28)
	b.custom_minimum_size = Vector2(0, hud.TOUCH_MIN)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _note(parent: Control, text: String) -> Label:
	var l: Label = hud.label(parent, 16)
	l.text = text
	l.add_theme_color_override("font_color", Color(0.75, 0.8, 0.95))
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l
