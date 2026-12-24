extends PanelContainer
## The slim bar along the bottom of a shift: who is where, in pictures.
##   At the station | one group per job (fire or crash) with everyone at it | Shop
## The Shop button is hidden once every bay is built and has its vehicle.
## The player's vehicles are small cream tiles with a gold bay number, a badge for what
## they are set to (top right) and a status badge (bottom right: ready, driving with the
## metres left, at work, coming back): tap one to select it. The city's ambulances and
## tow trucks show up at their job as dashed grey tiles with no number: you can see them,
## not steer them. Trucks driving home sit in a "Coming back" group, trucks out with no
## job near their goal in "On the road". Each group's thin bar shows the job's progress.
## The layout is rebuilt only when someone changes group (or the selection changes);
## distances and progress bars update in place. A rebuild waits while a button is held down, so a
## tap is never lost to it.

const D = preload("res://scripts/core/game_data.gd")
const Icons = preload("res://scripts/ui/icons.gd")
const FireIndicators = preload("res://scripts/ui/fire_indicators.gd")

## A vehicle belongs to a job when its goal (or itself) is within this many tiles of it.
const JOB_TILES := 7.0
const CARD := Vector2(84, 60)       # one of the player's vehicles
const CITY_CARD := Vector2(62, 46)  # a city vehicle
const ICON := 80                    # vehicle picture (square texture, the truck fills its middle)
const CREAM := Color(1.0, 0.97, 0.93)
const SLATE := Color(0.81, 0.84, 0.89)
const SLATE_EDGE := Color(0.42, 0.47, 0.59)
const GREEN := Color(0.18, 0.48, 0.17)
const RED := Color(0.77, 0.12, 0.09)
const SELECTED := Color(0.3, 1.0, 0.4)       # the selected vehicle: the green of its ring on the map
const SELECTED_FILL := Color(0.78, 1.0, 0.76)
const JOB_EDGE := Color(1, 1, 1, 0.0)        # job groups have no frame: only the selected tile has one that stands out
const ORANGE := Color(1.0, 0.54, 0.12)
const AIR_GREEN := Color(0.3, 0.85, 0.35)
## Phones and tablets: the bar's contents sit in the middle, this far (UI px)
## clear of each side on top of the safe area, so rounded corners and camera holes never
## cover a button. Desktop keeps the full-width layout.
const MOBILE_SIDE := 48.0
const PAD_X := 16.0
const PAD_BOTTOM := 6.0

## Force the phone/tablet layout on PC (tests; or run the game with `-- --mobile-ui`).
static var force_mobile := false
## Tests: a pretend safe area in UI pixels of the whole viewport (size 0 = ask the display).
static var fake_safe_area := Rect2()

var hud: Node
var game: Node
var row: HBoxContainer            # zones and job cards, in a horizontal scroll
var _hb: HBoxContainer            # scroll + shop button
var _scroll: ScrollContainer
var _sb: StyleBoxFlat
var _mobile := false              # the layout last applied
var extra_bottom := 0.0           # bottom safe-area inset the bar grew by (mobile)
var shop_button: Button
var _sig := ""                    # who is where, as last drawn ("" = rebuild at once)
var _due_ms := 0                  # since when a rebuild waits for a held button (0 = none does)
var _live: Array = []             # [vehicle's instance id, Callable], called every frame: distances, status badges, pictures
var _cards := {}                  # bay -> its vehicle's Button
var _bars: Array = []             # [ColorRect fill, Control track, job key, ColorRect air, TextureRect tick]
var _jobs: Array = []             # this frame's jobs: {key, pos, name, icon, crash, wreck, b}
var _peak := {}                   # fire job key -> most tiles seen burning (progress bar)


func setup(h: Node, g: Node) -> void:
	hud = h
	game = g
	var sb: StyleBoxFlat = hud.menu_box(hud.HUD_NAVY, 30, hud.HUD_GOLD, 3, hud.HUD_DEEP, 0)
	sb.corner_radius_bottom_left = 0
	sb.corner_radius_bottom_right = 0
	sb.border_width_bottom = 0
	sb.content_margin_left = PAD_X
	sb.content_margin_right = PAD_X
	sb.content_margin_top = 4
	sb.content_margin_bottom = PAD_BOTTOM
	add_theme_stylebox_override("panel", sb)
	_sb = sb
	var hb := HBoxContainer.new()
	_hb = hb
	hb.add_theme_constant_override("separation", 16)
	add_child(hb)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(0, 94)
	hb.add_child(scroll)
	_scroll = scroll
	row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(row)
	# Shop: a round green button with a plus, like the menu's round buttons.
	shop_button = Button.new()
	shop_button.icon = Icons.tex("build", 34)
	shop_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	shop_button.focus_mode = Control.FOCUS_NONE
	shop_button.custom_minimum_size = Vector2(64, 64)
	shop_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	shop_button.tooltip_text = tr("shop.tooltip")
	var green := Color(0.2, 0.62, 0.24)
	for st in ["normal", "hover", "pressed"]:
		var c := green.lightened(0.1) if st == "hover" else (green.darkened(0.1) if st == "pressed" else green)
		var bsb: StyleBoxFlat = hud.menu_box(c, 32, hud.HUD_INK, 3, hud.HUD_DEEP, 2 if st == "pressed" else 4)
		bsb.set_content_margin_all(6)
		shop_button.add_theme_stylebox_override(st, bsb)
	shop_button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	shop_button.pressed.connect(hud.bay_shop.toggle)
	hb.add_child(shop_button)


func _ready() -> void:
	get_viewport().size_changed.connect(apply_layout)  # resize, phone turned round
	apply_layout()


## Every frame during a shift.
func refresh() -> void:
	_jobs = _find_jobs()
	var groups := _assign()
	var sig := _signature(groups)
	if sig == _sig:
		_due_ms = 0
	else:
		if _due_ms == 0:
			_due_ms = Time.get_ticks_msec()
		if _sig == "" or not hud.press_waits(self, _due_ms):
			_due_ms = 0
			_sig = sig
			_rebuild(groups)
	_update_shop_button()
	if _mobile != is_mobile():
		apply_layout()
	elif _mobile:
		_fit_scroll()
	for l in _live:
		if is_instance_id_valid(l[0]):  # its vehicle can be gone while the rebuild waits
			(l[1] as Callable).call()
	for b in _bars:
		var job = _job(b[2])
		if job != null:
			(b[0] as ColorRect).size.x = (b[1] as Control).size.x * _progress(job)
			# All work done: green covers the full bar while the gas thins out, with a tick beside it.
			var over := _waiting_only(job)
			(b[3] as ColorRect).size.x = (b[1] as Control).size.x * job.gas.aired() if over else 0.0
			(b[4] as TextureRect).visible = over


## The Shop button is there only while the shop has something to offer; the panel closes with it.
## Set only on a change: hiding and showing a button again cancels a press on it.
func _update_shop_button() -> void:
	var offers: bool = hud.bay_shop.has_offers()
	if shop_button.visible == offers:
		return
	shop_button.visible = offers
	if not offers and hud.shop_panel.visible:
		hud.bay_shop.toggle()


## Force a rebuild next frame (a new shift, the selection changed elsewhere).
func dirty() -> void:
	_sig = ""


## The tile of the vehicle in bay k, null if there is none. Ask again each time: a rebuild replaces it.
func card(k: int) -> Button:
	return _cards.get(k)


## Every button the bar holds (tests, and the HUD's touch checks).
func buttons() -> Array[Button]:
	var out: Array[Button] = []
	_collect(self, out)
	return out


func _collect(n: Node, out: Array[Button]) -> void:
	for c in n.get_children():
		if c is Button and not c.is_queued_for_deletion():
			out.append(c)
		_collect(c, out)


# ---------------------------------------------------------------- phone / tablet layout

static func is_mobile() -> bool:
	return force_mobile or OS.has_feature("mobile") or OS.has_feature("web_android") \
		or OS.has_feature("web_ios") or "--mobile-ui" in OS.get_cmdline_user_args()


## Unsafe border of the screen in UI pixels: {left, right, bottom}. The display's safe area
## (screen pixels) is compared with the window and scaled into the stretched UI.
func safe_insets() -> Dictionary:
	var ui := get_viewport_rect().size
	var safe := fake_safe_area
	var scale := Vector2.ONE
	var win := Rect2(Vector2.ZERO, ui)
	if safe.size == Vector2.ZERO:
		var wpos := DisplayServer.window_get_position()
		var wsize := DisplayServer.window_get_size()
		var ds := DisplayServer.get_display_safe_area()
		if wsize.x <= 0 or wsize.y <= 0 or ds.size == Vector2i.ZERO:
			return {"left": 0.0, "right": 0.0, "bottom": 0.0}
		win = Rect2(Vector2(wpos), Vector2(wsize))
		safe = Rect2(Vector2(ds.position), Vector2(ds.size))
		scale = ui / win.size
	return {"left": maxf(0.0, safe.position.x - win.position.x) * scale.x,
		"right": maxf(0.0, win.end.x - safe.end.x) * scale.x,
		"bottom": maxf(0.0, win.end.y - safe.end.y) * scale.y}


## The panels above the bar (log, actions, shop) move up by the same inset.
func _set_extra_bottom(v: float) -> void:
	if is_equal_approx(v, extra_bottom):
		return
	extra_bottom = v
	if hud != null and hud.has_method("bar_moved"):
		hud.bar_moved()


## Desktop: full width, the scroll fills it. Mobile: inset by the safe area plus MOBILE_SIDE,
## everything grouped in the middle (the scroll only as wide as its cards, up to the room left).
func apply_layout() -> void:
	if _sb == null:
		return
	_mobile = is_mobile()
	if not _mobile:
		_sb.content_margin_left = PAD_X
		_sb.content_margin_right = PAD_X
		_sb.content_margin_bottom = PAD_BOTTOM
		_hb.size_flags_horizontal = Control.SIZE_FILL
		_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_scroll.custom_minimum_size.x = 0
		_set_extra_bottom(0.0)
		return
	var ins := safe_insets()
	# Both sides the same, so the middle of the bar is the middle of the screen.
	var side := maxf(ins.left, ins.right) + MOBILE_SIDE
	_sb.content_margin_left = side
	_sb.content_margin_right = side
	_sb.content_margin_bottom = PAD_BOTTOM + ins.bottom
	_set_extra_bottom(ins.bottom)
	_hb.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_scroll.size_flags_horizontal = Control.SIZE_FILL
	_fit_scroll()


func _fit_scroll() -> void:
	var room := get_viewport_rect().size.x - _sb.content_margin_left - _sb.content_margin_right
	if shop_button.visible:
		room -= shop_button.custom_minimum_size.x + _hb.get_theme_constant("separation")
	var w := clampf(row.get_combined_minimum_size().x, 0.0, maxf(0.0, room))
	if not is_equal_approx(_scroll.custom_minimum_size.x, w):
		_scroll.custom_minimum_size.x = w


## The bar's buttons span this rect (global UI px): tests check it sits inside the safe area.
func content_rect() -> Rect2:
	return _hb.get_global_rect()


# ---------------------------------------------------------------- who is where

func _find_jobs() -> Array:
	var out: Array = []
	if game.grid == null:
		return out
	var peak := {}
	for gr in FireIndicators.group_fires(game):
		var key := FireIndicators.fire_key(game, gr)
		var name := (tr("job.building") % game.grid.building_names[gr.b]) if gr.b >= 0 else tr("job.yard_fire")
		var icon := Icons.fire(gr.type)
		if gr.car:
			name = tr("tree.car_fire.name")
			icon = "car_fire"
		elif gr.bin:
			name = tr("tree.bin.name")
			icon = "t_bin"
		elif gr.lawn != null:
			name = tr("tree.grass.name")
			icon = "t_grass"
		var farm: Array = FireIndicators.farm_site(game, gr)
		if not farm.is_empty():
			name = farm[0]
			icon = farm[1] if farm[1] != "" else icon
		peak[key] = maxi(int(_peak.get(key, 0)), int(gr.n))
		out.append({"key": key, "pos": gr.sum / gr.n, "name": name, "icon": icon,
			"crash": false, "n": gr.n, "b": gr.b})
	for w in game.accidents:
		if is_instance_valid(w):
			out.append({"key": "crash%d" % w.get_instance_id(), "pos": w.centre(), "name": tr("job.crash"),
				"icon": "crash", "crash": true, "wreck": w})
	for k in game.cat_calls:
		if is_instance_valid(k) and k.open():
			out.append({"key": "cat%d" % k.get_instance_id(), "pos": k.centre(), "name": tr("job.cat"),
				"icon": "t_cat", "crash": false, "cat": k})
	for f in game.fallen_trees:
		if is_instance_valid(f) and f.open():
			out.append({"key": "fallen%d" % f.get_instance_id(), "pos": f.centre(), "name": tr("tree.fallen.name"),
				"icon": "t_fallen", "crash": false, "fallen": f})
	for f in game.gas_leaks:
		if is_instance_valid(f) and (f.st == f.St.LEAKING or f.st == f.St.CLEARED):  # (after the bang it is a house fire)
			out.append({"key": "gas%d" % f.get_instance_id(), "pos": f.centre(), "name": tr("tree.gas.name"),
				"icon": "t_gas", "crash": false, "gas": f})
	for f in game.floods:
		if is_instance_valid(f) and f.open():
			out.append({"key": "flood%d" % f.get_instance_id(), "pos": f.centre(), "name": tr("tree.flood.name"),
				"icon": "t_flood", "crash": false, "flood": f})
	_peak = peak  # a fire that is out forgets its size
	return out


func _job(key: String):
	for j in _jobs:
		if j.key == key:
			return j
	return null


## Nearest job to world point p within JOB_TILES, or null.
func _job_near(p: Vector3):
	var best = null
	var best_d: float = JOB_TILES * game.TILE
	for j in _jobs:
		var d := Vector2(p.x, p.z).distance_to(Vector2(j.pos.x, j.pos.z))
		if d <= best_d:
			best_d = d
			best = j
	return best


## Where a vehicle is heading: its job target, else its route's goal, else where it is.
func _dest(v: Node3D) -> Vector3:
	for f in ["target", "goal"]:
		if f in v:
			var c: Vector2i = v.get(f)
			if c.x >= 0 and game.grid.in_bounds(c):
				return game.cell_to_world(c)
	return v.position


## {home: [[bay, v]], jobs: {key: {mine: [[bay, v]], city: [[kind, node]]}}, back: [...], road: [...]}
func _assign() -> Dictionary:
	var out := {"home": [], "jobs": {}, "back": [], "road": []}
	for k in game.station_mgr.bays_built():
		var v: Node3D = game.station_mgr.bay_vehicle(k)
		if v == null:
			continue
		if v.at_home or v.backing > 0:
			out.home.append([k, v])
			continue
		if v.returning:
			out.back.append([k, v])
			continue
		var job = _job_near(_dest(v))
		if job == null:
			job = _job_near(v.position)
		if job == null:
			out.road.append([k, v])
		else:
			_slot(out, job.key).mine.append([k, v])
	for a in game.ambulances:
		if not is_instance_valid(a) or a.st == 2:  # RETURNING: done here
			continue
		var at: Vector3 = a.victim.position if a.victim != null and is_instance_valid(a.victim) else _dest(a)
		var job = _job_near(at)
		if job != null:
			_slot(out, job.key).city.append(["ambulance", a])
	if game.traffic != null:
		for c in game.traffic.cars:
			if is_instance_valid(c) and c.service and c.tow_wreck != null and is_instance_valid(c.tow_wreck):
				var key := "crash%d" % c.tow_wreck.get_instance_id()
				if _job(key) != null:
					_slot(out, key).city.append(["tow_truck", c])
	return out


func _slot(out: Dictionary, key: String) -> Dictionary:
	if not out.jobs.has(key):
		out.jobs[key] = {"mine": [], "city": []}
	return out.jobs[key]


func _signature(groups: Dictionary) -> String:
	var parts: Array[String] = []
	var sel: Node = game.selected if game.selected != null and is_instance_valid(game.selected) else null
	parts.append(str(sel.get_instance_id()) if sel else "-")
	for g in ["home", "back", "road"]:
		parts.append(g + ":" + _ids(groups[g]))
	for key in groups.jobs:
		parts.append(key + ":" + _ids(groups.jobs[key].mine) + "/" + _ids(groups.jobs[key].city))
	return "|".join(parts)


func _ids(list: Array) -> String:
	var s := ""
	for e in list:
		var v: Node = e[1]
		s += "%d.%s.%s," % [v.get_instance_id(), _badge_of(v) if e[0] is int else "", _loaded(v)]
	return s


# ---------------------------------------------------------------- building the bar

func _rebuild(groups: Dictionary) -> void:
	_live.clear()
	_cards.clear()
	_bars.clear()
	for c in row.get_children():
		c.queue_free()
	# At the station.
	var home := _job_card("home", tr("job.at_station"), "", JOB_EDGE, 0.0)
	if groups.home.is_empty():
		var l: Label = hud.hud_label(home, 16, Color(0.67, 0.7, 0.8))
		l.text = tr("job.all_out")
		l.custom_minimum_size = Vector2(70, CARD.y)
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	for e in groups.home:
		_mine_card(home, e[0], e[1], null)
	_line()
	# One card per job, the player's trucks first, then the city's.
	for key in groups.jobs:
		var job = _job(key)
		var box := _job_card(job.icon, job.name, key, JOB_EDGE)
		for e in groups.jobs[key].mine:
			_mine_card(box, e[0], e[1], job)
		for e in groups.jobs[key].city:
			_city_card(box, e[0])
	if not groups.road.is_empty():
		var box := _job_card("mission", tr("job.on_the_road"), "", JOB_EDGE)
		for e in groups.road:
			_mine_card(box, e[0], e[1], null)
	if not groups.back.is_empty():
		var box := _job_card("home", tr("job.coming_back"), "", JOB_EDGE)
		for e in groups.back:
			_mine_card(box, e[0], e[1], null)


func _line() -> void:
	var line := ColorRect.new()
	line.color = Color(1.0, 0.81, 0.23, 0.35)
	line.custom_minimum_size = Vector2(3, 0)
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.custom_minimum_size.y = 64
	row.add_child(line)


## A group for one job (a lighter panel, no frame): a small picture and a thin progress bar on top, the
## vehicles below. The name is in the tooltip; the picture says what it is.
## fill: how much lighter than the bar the panel is (0: the station's group, no panel).
func _job_card(icon: String, title: String, key: String, edge: Color, fill_a := 0.12) -> HBoxContainer:
	var p := PanelContainer.new()
	var sb: StyleBoxFlat = hud.menu_box(Color(1, 1, 1, fill_a), 16, edge, 3, Color(0, 0, 0, 0), 0)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 3
	sb.content_margin_bottom = 7  # room for the status badges poking out below the tiles
	p.add_theme_stylebox_override("panel", sb)
	p.tooltip_text = title
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	p.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	head.custom_minimum_size = Vector2(0, 16)
	v.add_child(head)
	var pad := Control.new()  # clear of the first tile's bay number
	pad.custom_minimum_size = Vector2(14, 0)
	head.add_child(pad)
	hud.icon_rect(head, icon, 18).custom_minimum_size = Vector2(18, 16)
	if key != "":
		var track := Panel.new()
		track.custom_minimum_size = Vector2(60, 10)
		track.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		track.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		track.add_theme_stylebox_override("panel", hud.menu_box(hud.HUD_DEEP, 6, hud.HUD_INK, 2, Color(0, 0, 0, 0), 0))
		head.add_child(track)
		var fill := ColorRect.new()
		fill.color = ORANGE
		fill.position = Vector2(2, 2)
		fill.size = Vector2(0, 6)
		fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		track.add_child(fill)
		var air := ColorRect.new()
		air.color = AIR_GREEN
		air.position = fill.position
		air.size = fill.size
		air.mouse_filter = Control.MOUSE_FILTER_IGNORE
		track.add_child(air)
		var tick: TextureRect = hud.icon_rect(head, "st_ready", 18)
		tick.custom_minimum_size = Vector2(18, 16)
		tick.visible = false
		_bars.append([fill, track, key, air, tick])
	var cards := HBoxContainer.new()
	cards.add_theme_constant_override("separation", 14)
	v.add_child(cards)
	return cards


## The player's vehicle: a small cream tile with the truck's picture, a gold bay number
## (top left), what it is set to (top right) and a status badge with the metres left
## while driving (bottom right).
func _mine_card(parent: Control, k: int, v: Node3D, job) -> void:
	var b := Button.new()
	var kind: String = game.station_vehicles[k]
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = CARD
	b.size_flags_vertical = Control.SIZE_SHRINK_END
	b.tooltip_text = tr("job.vehicle_key") % [tr(D.VEHICLE_INFO[kind].name), k + 1]
	var sel: bool = v == game.selected
	for st in ["normal", "hover", "pressed"]:
		var c := SELECTED_FILL if sel else CREAM
		var tile: StyleBoxFlat = hud.menu_box(c.darkened(0.05) if st == "hover" else c, 14, SELECTED if sel else hud.HUD_INK,
			6 if sel else 3, hud.HUD_DEEP, 1 if st == "pressed" else 3)
		if sel:
			tile.set_expand_margin_all(4)  # the thick frame lies outside the picture
		b.add_theme_stylebox_override(st, tile)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var id := v.get_instance_id()
	b.pressed.connect(func():
		var now: Node3D = game.station_mgr.bay_vehicle(k)
		if now != null and now.get_instance_id() == id:  # lost or replaced while the tile was held: nothing to select
			game.station_mgr.select_bay(k))
	parent.add_child(b)
	_cards[k] = b
	var pic := TextureRect.new()
	pic.texture = Icons.tex(_card_icon(kind, v), ICON)
	pic.position = (CARD - Vector2(ICON, ICON)) * 0.5
	pic.size = Vector2(ICON, ICON)
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(pic)
	# Gold bay number, top left, sticking out of the tile.
	var num := PanelContainer.new()
	num.add_theme_stylebox_override("panel", hud.menu_box(hud.HUD_GOLD, 12, hud.HUD_INK, 2, Color(0, 0, 0, 0), 0))
	num.position = Vector2(-8, -9)
	num.custom_minimum_size = Vector2(24, 24)
	num.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(num)
	var nl: Label = hud.hud_label(num, 14, hud.HUD_INK)
	nl.text = D.bay_key(k)
	nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# What it is set to: the engine's agent, the carrier crew's job.
	var badge := TextureRect.new()
	badge.texture = Icons.tex(_badge_of(v), 20)
	badge.position = Vector2(CARD.x - 16, -8)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(badge)
	# Status: a round badge, plus the metres left while driving to the job.
	var pill := HBoxContainer.new()
	pill.add_theme_constant_override("separation", 2)
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(pill)
	var st_icon := TextureRect.new()
	st_icon.custom_minimum_size = Vector2(24, 24)
	st_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_child(st_icon)
	var tag := PanelContainer.new()  # metres left, on a small dark pill
	var tsb: StyleBoxFlat = hud.menu_box(hud.HUD_INK, 8, hud.HUD_INK, 0, Color(0, 0, 0, 0), 0)
	tsb.content_margin_left = 5
	tsb.content_margin_right = 5
	tag.add_theme_stylebox_override("panel", tsb)
	tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_child(tag)
	pill.move_child(tag, 0)
	var metres: Label = hud.hud_label(tag, 12, Color.WHITE)
	var update := func() -> void:
		var t := _status(v, job)
		var dist := t.ends_with(" m")
		var st_name := _status_icon(v, job, t)
		var tex: Texture2D = Icons.tex(st_name, 24)
		if st_icon.texture != tex:
			st_icon.texture = tex
		metres.text = t if dist else ""
		tag.visible = dist
		pill.size = pill.get_combined_minimum_size()
		pill.position = Vector2(CARD.x - 16 - (pill.size.x - 24), CARD.y - 16)
		var ptex: Texture2D = Icons.tex(_card_icon(kind, v), ICON)
		if pic.texture != ptex:
			pic.texture = ptex
		b.tooltip_text = tr("job.vehicle_key_status") % [tr(D.VEHICLE_INFO[kind].name), k + 1, t if dist else tr("job.status." + t.replace(" ", "_"))]
	update.call()
	_live.append([id, update])


## Status badge for vehicle v: ready / no crew at the station, driving, coming
## back, at work (an engine sprays, a carrier's crew rescues or attacks).
func _status_icon(v: Node3D, job, text: String) -> String:
	if v.at_home or v.backing > 0:
		return "st_nocrew" if text == "no crew" else "st_ready"
	if v.returning:
		return "st_back"
	if text == "on the job":
		if job != null and _waiting_only(job):
			return "st_ready"
		return "st_spray" if not ("dropped" in v) or game.station_mgr.carrier_role(v) == "attack" else "st_rescue"
	return "st_drive"


## Job `job` needs no more work, only time (a gas leak airing out) or is just made safe.
func _waiting_only(job: Dictionary) -> bool:
	var f = job.get("gas")
	return f != null and is_instance_valid(f) and (f.airing() or f.st == f.St.CLEARED)


## The engine's picture loses its hose reel while a crew is off the truck (today's
## engine; the other types keep their own picture).
func _card_icon(kind: String, v: Node3D) -> String:
	if kind == "engine" and is_instance_valid(v) and v.has_method("crews_out") and v.crews_out():
		return "engine_out"
	return kind


## A city vehicle at the job: flat slate card, no number, a badge for who sent it.
func _city_card(parent: Control, kind: String) -> void:
	var p := Panel.new()
	p.custom_minimum_size = CITY_CARD
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.tooltip_text = tr("job.city_ambulance") if kind == "ambulance" else tr("job.city_tow_truck")
	var sb := StyleBoxFlat.new()  # flat slate, no number: not a button
	sb.bg_color = SLATE
	sb.set_corner_radius_all(12)
	sb.border_color = SLATE_EDGE
	sb.set_border_width_all(3)
	p.add_theme_stylebox_override("panel", sb)
	parent.add_child(p)
	var ic := TextureRect.new()
	ic.texture = Icons.tex(kind, 58)
	ic.position = (CITY_CARD - Vector2(58, 58)) * 0.5
	ic.size = Vector2(58, 58)
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(ic)
	var who := TextureRect.new()
	who.texture = Icons.tex("hospital" if kind == "ambulance" else "wrench", 20)
	who.position = Vector2(-8, -9)
	who.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(who)


## Badge for a bay card: the engine's agent, or the carrier crew's role (attack: its agent).
func _badge_of(v: Node3D) -> String:
	if v.get("ladder") != null:
		return "mode_attack" if v.ladder.mode == v.ladder.Mode.ATTACK else "mode_rescue"
	if not ("dropped" in v):
		return Icons.agent(v.agent)  # engine
	var c = v.dropped
	if c != null and is_instance_valid(c) and game.station_mgr.carrier_role(v) == "attack":
		return Icons.agent(c.agent)
	return "rescue"


func _loaded(v: Node3D) -> String:
	return str(v.loaded) if "loaded" in v else ""


## Internal status token for vehicle v ("no crew", "ready", "coming back", "driving", "on the
## job") or its distance ("120 m"); shown through the job.status.* translations.
func _status(v: Node3D, job) -> String:
	if v.at_home or v.backing > 0:
		if "loaded" in v and not v.loaded:
			return "no crew"
		return "ready"
	if v.returning:
		return "coming back"
	if job == null:
		return "driving"
	var p: Vector3 = job.pos
	var metres := int(round(Vector2(v.position.x, v.position.z).distance_to(Vector2(p.x, p.z))))
	if not v.path.is_empty() and metres > 4.0 * game.TILE:
		return "%d m" % metres
	return "on the job"


## 0 = just started, 1 = done. Fires: how much of the most that burned is out.
## Crashes: people cut free and wrecks towed. Cats: the ladder job's progress. Fallen trees: sawn, then
## carried off the road. Gas leaks: the share of their task list done. Floods: tasks done and water gone.
func _progress(job: Dictionary) -> float:
	if job.has("cat"):
		return job.cat.progress() if is_instance_valid(job.cat) else 1.0
	if job.has("fallen"):
		return job.fallen.progress() if is_instance_valid(job.fallen) else 1.0
	if job.has("gas"):
		return job.gas.progress() if is_instance_valid(job.gas) else 1.0
	if job.has("flood"):
		return job.flood.progress() if is_instance_valid(job.flood) else 1.0
	if job.crash:
		var w = job.wreck
		if not is_instance_valid(w):
			return 1.0
		var people: int = w.victims.size()
		var freed := 1.0 if people == 0 else 1.0 - float(w.trapped_left()) / people
		var cars: int = w.models.size()
		var left := 0
		for m in w.models:
			left += 1 if m != null else 0
		var towed := 1.0 if cars == 0 else 1.0 - float(left) / cars
		return clampf(freed * 0.6 + towed * 0.4, 0.0, 1.0)
	var peak: int = maxi(1, int(_peak.get(job.key, 1)))
	return clampf(1.0 - float(job.n) / peak, 0.0, 1.0)
