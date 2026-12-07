extends PanelContainer
## The bar along the bottom of a shift (HUD A2, bar 5B): who is where, in pictures.
##   At the station | one card per job (fire or crash) with everyone at it | Shop
## The player's vehicles are raised cream cards with a gold bay number: tap one to select
## it. The city's ambulances and tow trucks show up at their job as flat grey cards with
## no number: you can see them, not steer them. Trucks driving home sit in a "Coming
## back" card, trucks out with no job near their goal in "On the road".
## The layout is rebuilt only when someone changes group (or the selection changes);
## distances and progress bars update in place, so a tap is never lost to a rebuild.

const D = preload("res://scripts/core/game_data.gd")
const Icons = preload("res://scripts/ui/icons.gd")
const FireIndicators = preload("res://scripts/ui/fire_indicators.gd")

## A vehicle belongs to a job when its goal (or itself) is within this many tiles of it.
const JOB_TILES := 7.0
const CARD := Vector2(112, 122)
const CITY_CARD := Vector2(96, 104)
const CREAM := Color(1.0, 0.97, 0.93)
const SLATE := Color(0.81, 0.84, 0.89)
const SLATE_EDGE := Color(0.42, 0.47, 0.59)
const GREEN := Color(0.18, 0.48, 0.17)
const RED := Color(0.77, 0.12, 0.09)
const ORANGE := Color(1.0, 0.54, 0.12)

var hud: Node
var game: Node
var row: HBoxContainer            # zones and job cards, in a horizontal scroll
var shop_button: Button
var _sig := ""
var _live: Array = []             # [Button, Callable -> String text, optional Callable -> String icon], updated every frame
var _bars: Array = []             # [ColorRect fill, Control track, job key]
var _jobs: Array = []             # this frame's jobs: {key, pos, name, icon, crash, wreck, b}
var _peak := {}                   # fire job key -> most tiles seen burning (progress bar)


func setup(h: Node, g: Node) -> void:
	hud = h
	game = g
	var sb: StyleBoxFlat = hud._menu_box(hud.HUD_NAVY, 30, hud.HUD_GOLD, 3, hud.HUD_DEEP, 0)
	sb.corner_radius_bottom_left = 0
	sb.corner_radius_bottom_right = 0
	sb.border_width_bottom = 0
	sb.content_margin_left = 20
	sb.content_margin_right = 20
	sb.content_margin_top = 12
	sb.content_margin_bottom = 10
	add_theme_stylebox_override("panel", sb)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 16)
	add_child(hb)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(0, 176)
	hb.add_child(scroll)
	row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(row)
	shop_button = Button.new()
	shop_button.text = "Shop"
	shop_button.icon = Icons.tex("build", 44)
	shop_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	shop_button.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	shop_button.focus_mode = Control.FOCUS_NONE
	shop_button.custom_minimum_size = Vector2(104, CARD.y)
	shop_button.size_flags_vertical = Control.SIZE_SHRINK_END
	shop_button.tooltip_text = "Shop: vehicles and bays"
	shop_button.add_theme_font_override("font", hud.LOGO_FONT)
	shop_button.add_theme_font_size_override("font_size", 20)
	for st in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		shop_button.add_theme_color_override(st, Color.WHITE)
	var green := Color(0.2, 0.62, 0.24)
	for st in ["normal", "hover", "pressed"]:
		var c := green.lightened(0.1) if st == "hover" else (green.darkened(0.1) if st == "pressed" else green)
		var bsb: StyleBoxFlat = hud._menu_box(c, 18, hud.HUD_INK, 3, hud.HUD_DEEP, 2 if st == "pressed" else 5)
		bsb.set_content_margin_all(10)
		shop_button.add_theme_stylebox_override(st, bsb)
	shop_button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	shop_button.pressed.connect(hud.toggle_shop)
	hb.add_child(shop_button)


## Every frame during a shift.
func refresh() -> void:
	_jobs = _find_jobs()
	var groups := _assign()
	var sig := _signature(groups)
	if sig != _sig:
		_sig = sig
		_rebuild(groups)
	for l in _live:
		var t: String = (l[1] as Callable).call()
		if l[0].text != t:
			l[0].text = t
		if l.size() > 2:
			var ic: Texture2D = Icons.tex((l[2] as Callable).call(), 64)
			if l[0].icon != ic:
				l[0].icon = ic
	for b in _bars:
		var job = _job(b[2])
		if job != null:
			(b[0] as ColorRect).size.x = (b[1] as Control).size.x * _progress(job)


## Force a rebuild next frame (a new shift, the selection changed elsewhere).
func dirty() -> void:
	_sig = ""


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


# ---------------------------------------------------------------- who is where

func _find_jobs() -> Array:
	var out: Array = []
	if game.grid == null:
		return out
	var peak := {}
	for gr in FireIndicators.group_fires(game):
		var key := FireIndicators.fire_key(game, gr)
		var name := ("Bldg %s" % game.grid.building_names[gr.b]) if gr.b >= 0 else "Yard fire"
		peak[key] = maxi(int(_peak.get(key, 0)), int(gr.n))
		out.append({"key": key, "pos": gr.sum / gr.n, "name": name, "icon": Icons.fire(gr.type),
			"crash": false, "n": gr.n, "b": gr.b})
	for w in game.accidents:
		if is_instance_valid(w):
			out.append({"key": "crash%d" % w.get_instance_id(), "pos": w.centre(), "name": "Crash",
				"icon": "crash", "crash": true, "wreck": w})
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
	for k in game.bays_built():
		var v: Node3D = game.bay_vehicle(k)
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
	_bars.clear()
	for c in row.get_children():
		c.queue_free()
	# At the station.
	var home := _zone(row, "home", "At the station", Color(0.62, 0.94, 0.6))
	if groups.home.is_empty():
		var l: Label = hud._hud_label(home, 18, Color(0.67, 0.7, 0.8))
		l.text = "all out"
		l.custom_minimum_size = Vector2(90, CARD.y)
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	for e in groups.home:
		_mine_card(home, e[0], e[1], null)
	_line()
	# One card per job, the player's trucks first, then the city's.
	for key in groups.jobs:
		var job = _job(key)
		var box := _job_card(job.icon, job.name, key, hud.HUD_GOLD)
		for e in groups.jobs[key].mine:
			_mine_card(box, e[0], e[1], job)
		for e in groups.jobs[key].city:
			_city_card(box, e[0])
	if not groups.road.is_empty():
		var box := _job_card("mission", "On the road", "", Color(0.67, 0.7, 0.8))
		for e in groups.road:
			_mine_card(box, e[0], e[1], null)
	if not groups.back.is_empty():
		var box := _job_card("home", "Coming back", "", Color(0.56, 0.84, 1.0))
		for e in groups.back:
			_mine_card(box, e[0], e[1], null)


func _zone(parent: Control, icon: String, title: String, col: Color) -> HBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	parent.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	v.add_child(head)
	hud._icon_rect(head, icon, 24).custom_minimum_size = Vector2(26, 26)
	hud._hud_label(head, 18, col).text = title
	var cards := HBoxContainer.new()
	cards.add_theme_constant_override("separation", 12)
	cards.alignment = BoxContainer.ALIGNMENT_BEGIN
	v.add_child(cards)
	return cards


func _line() -> void:
	var line := ColorRect.new()
	line.color = Color(1.0, 0.81, 0.23, 0.35)
	line.custom_minimum_size = Vector2(3, 0)
	row.add_child(line)


## A gold-edged card for one job: picture, name, progress bar; the vehicles below.
func _job_card(icon: String, title: String, key: String, edge: Color) -> HBoxContainer:
	var p := PanelContainer.new()
	var sb: StyleBoxFlat = hud._menu_box(Color(1, 1, 1, 0.07), 20, edge, 3, Color(0, 0, 0, 0), 0)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 6
	sb.content_margin_bottom = 8
	p.add_theme_stylebox_override("panel", sb)
	row.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	p.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	v.add_child(head)
	hud._icon_rect(head, icon, 26).custom_minimum_size = Vector2(28, 28)
	hud._hud_label(head, 19, Color.WHITE).text = title
	if key != "":
		var track := Panel.new()
		track.custom_minimum_size = Vector2(70, 12)
		track.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		track.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		track.add_theme_stylebox_override("panel", hud._menu_box(hud.HUD_DEEP, 6, hud.HUD_INK, 2, Color(0, 0, 0, 0), 0))
		head.add_child(track)
		var fill := ColorRect.new()
		fill.color = ORANGE
		fill.position = Vector2(2, 2)
		fill.size = Vector2(0, 8)
		fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		track.add_child(fill)
		_bars.append([fill, track, key])
	var cards := HBoxContainer.new()
	cards.add_theme_constant_override("separation", 10)
	v.add_child(cards)
	return cards


## The player's vehicle: raised cream card, gold bay number, agent / crew badge.
func _mine_card(parent: Control, k: int, v: Node3D, job) -> void:
	var b := Button.new()
	var kind: String = game.station_vehicles[k]
	b.icon = Icons.tex(_card_icon(kind, v), 64)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = CARD
	b.size_flags_vertical = Control.SIZE_SHRINK_END
	b.tooltip_text = "%s (key %d)" % [D.VEHICLE_INFO[kind].name, k + 1]
	b.add_theme_font_size_override("font_size", 15)
	var sel: bool = v == game.selected
	for st in ["normal", "hover", "pressed"]:
		var c := CREAM.darkened(0.05) if st == "hover" else CREAM
		var sb: StyleBoxFlat = hud._menu_box(c, 18, hud.HUD_GOLD if sel else hud.HUD_INK, 5 if sel else 3, hud.HUD_DEEP, 2 if st == "pressed" else 5)
		sb.content_margin_top = 8
		sb.content_margin_bottom = 6
		b.add_theme_stylebox_override(st, sb)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var status := func() -> String: return _status(v, job)
	b.text = status.call()
	var col := _status_color(v, job)
	for st in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(st, col)
	b.pressed.connect(Callable(game, "select_bay").bind(k))
	parent.add_child(b)
	_live.append([b, status, func() -> String: return _card_icon(kind, v)])
	# Gold bay number, top left, sticking out of the card.
	var num := PanelContainer.new()
	num.add_theme_stylebox_override("panel", hud._menu_box(hud.HUD_GOLD, 16, hud.HUD_INK, 3, Color(0, 0, 0, 0), 0))
	num.position = Vector2(-9, -11)
	num.custom_minimum_size = Vector2(32, 32)
	num.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(num)
	var nl: Label = hud._hud_label(num, 18, hud.HUD_INK)
	nl.text = str(k + 1)
	nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# What it is set to: the engine's agent, the carrier crew's job.
	var badge := TextureRect.new()
	badge.texture = Icons.tex(_badge_of(v), 28)
	badge.position = Vector2(CARD.x - 34, 4)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(badge)


## The engine's picture loses its hose reel while a crew is off the truck.
func _card_icon(kind: String, v: Node3D) -> String:
	if kind == "engine" and is_instance_valid(v) and v.has_method("crews_out") and v.crews_out():
		return "engine_out"
	return kind


## A city vehicle at the job: flat slate card, no number, a badge for who sent it.
func _city_card(parent: Control, kind: String) -> void:
	var p := PanelContainer.new()
	p.custom_minimum_size = CITY_CARD
	p.size_flags_vertical = Control.SIZE_SHRINK_END
	p.tooltip_text = "The city's %s: not yours to steer" % ("ambulance" if kind == "ambulance" else "tow truck")
	p.add_theme_stylebox_override("panel", hud._menu_box(SLATE, 16, SLATE_EDGE, 3, Color(0, 0, 0, 0), 0))
	parent.add_child(p)
	var ic: TextureRect = hud._icon_rect(p, kind, 60)
	ic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	var who := TextureRect.new()
	who.texture = Icons.tex("hospital" if kind == "ambulance" else "wrench", 28)
	who.position = Vector2(-8, -10)
	who.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(who)


func _badge_of(v: Node3D) -> String:
	return hud._setting_icon(v)


func _loaded(v: Node3D) -> String:
	return str(v.loaded) if "loaded" in v else ""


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


func _status_color(v: Node3D, job) -> Color:
	if v.at_home or v.backing > 0:
		return GREEN
	if job != null:
		return RED
	return Color(0.17, 0.1, 0.07)


## 0 = just started, 1 = done. Fires: how much of the most that burned is out.
## Crashes: people cut free and wrecks towed.
func _progress(job: Dictionary) -> float:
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
