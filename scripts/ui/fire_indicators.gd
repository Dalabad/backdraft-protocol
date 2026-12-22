extends Control
## Arrows pointing at incidents out of view, or hidden behind the HUD panels.
## One arrow per fire site (burning tiles of one building, or a patch of burning yard)
## and per car crash: a round badge with a picture of the fire type (or the crash), a
## pointer toward it in the fire's colour, the building name and distance, a red "!"
## with the number of trapped victims, and a ring burst for a few seconds when the
## incident is new. Overlapping arrows are pushed apart. Tap one to centre the camera there.
##
## Drawn above the in-game panels and the tutorial, but placed clear of them, so an arrow
## neither hides behind a panel nor covers a button. Hidden under full-screen cards.

const D = preload("res://scripts/core/game_data.gd")
const Icons = preload("res://scripts/ui/icons.gd")

## Keep arrows clear of the HUD bars (top bar, toolbar at the bottom).
const INSET_TOP := 80.0
const INSET_BOTTOM := 126.0  # clear of the job bar (hud.BAR_H + margin)
const INSET_SIDE := 54.0
const INSET_LEFT := 100.0  # clear of the menu button top left
const ARROW_SIZE := 40.0
const HIT_RADIUS := 34.0   # tap area: a 68 px circle
const MIN_GAP := 2.0       # arrows at least this many ARROW_SIZEs apart
const BURST_MS := 3000     # ring burst on a new incident
## Burning tiles within this many tiles of a site's centre join that site.
const MERGE_TILES := 3.0

var game: Node
## {pos, type (-1 crash), name, screen, angle, dist, key, born (ms), victims}
var sites: Array = []
var _seen := {}       # site key -> ms it was first seen (cleared when it goes out)
var _grid_ref = null


func setup(g: Node) -> void:
	game = g
	mouse_filter = Control.MOUSE_FILTER_STOP  # only over arrows, see _has_point
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _process(_delta: float) -> void:
	sites.clear()
	visible = game == null or game.get("hud") == null or not game.hud.full_card_open()
	if game == null or game.grid == null or not game.in_mission() or game.camera == null \
			or not bool(game.settings.get_value("arrows")):
		queue_redraw()
		return
	var grid = game.grid
	if grid != _grid_ref:
		_grid_ref = grid
		_seen.clear()
	var groups: Array = group_fires(game)
	var rect := get_viewport_rect()
	var inner := Rect2(Vector2(INSET_LEFT, INSET_TOP),
		rect.size - Vector2(INSET_LEFT + INSET_SIDE, INSET_TOP + INSET_BOTTOM))
	if inner.size.x <= 0.0 or inner.size.y <= 0.0:
		queue_redraw()  # window too small (or headless): no room for arrows
		return
	var centre := inner.get_center()
	var cam: Camera3D = game.camera
	var blocked: Array[Rect2] = game.hud.blocking_rects() if game.get("hud") != null else []
	for w in game.accidents:  # crashes: amber, "Crash"
		groups.append({"sum": w.centre(), "n": 1, "heat": 0.0, "type": -1, "b": -1, "crash": true,
			"key": "crash%d" % w.get_instance_id()})
	for k in game.cat_calls:  # cats up trees: orange, the cat picture
		if is_instance_valid(k) and k.open():
			groups.append({"sum": k.centre(), "n": 1, "heat": 0.0, "type": -1, "b": -1, "cat": true,
				"key": "cat%d" % k.get_instance_id()})
	for f in game.fallen_trees:  # trees across a road: green, the fallen tree picture
		if is_instance_valid(f) and f.open():
			groups.append({"sum": f.centre(), "n": 1, "heat": 0.0, "type": -1, "b": -1, "fallen": true,
				"key": "fallen%d" % f.get_instance_id()})
	for f in game.gas_leaks:  # houses smelling of gas: yellow-green, the gas sign (a house fire after the bang)
		if is_instance_valid(f) and f.st == f.St.LEAKING:
			groups.append({"sum": f.centre(), "n": 1, "heat": 0.0, "type": -1, "b": f.b, "gas": true, "calm": f.airing(),
				"key": "gas%d" % f.get_instance_id()})
	for f in game.floods:  # floods: blue, the flooded house
		if is_instance_valid(f) and f.open():
			groups.append({"sum": f.centre(), "n": 1, "heat": 0.0, "type": -1, "b": -1, "flood": true,
				"key": "flood%d" % f.get_instance_id()})
	var now := Time.get_ticks_msec()
	var present := {}
	for gr in groups:
		var pos: Vector3 = gr.sum / gr.n
		var key: String = gr.get("key", "")
		if key == "":
			key = fire_key(game, gr)
		present[key] = true
		if not _seen.has(key):
			_seen[key] = now
		var sp := cam.unproject_position(pos + Vector3(0, 1.0, 0))
		var at: Vector2
		var dir: Vector2
		if inner.has_point(sp) and not cam.is_position_behind(pos):
			if not covered(sp, blocked, 0.0):
				continue  # in plain view: the flames speak for themselves
			at = uncover(sp, centre, blocked)  # behind a panel: point at it from just outside
			dir = sp - at
			if dir.length() < 1.0:
				dir = sp - centre
		else:
			dir = sp - centre
			if dir.length() < 0.001:
				dir = Vector2.UP
			# Where the line from the centre towards the fire leaves the inner rect.
			var half := inner.size * 0.5
			var t := minf(half.x / maxf(absf(dir.x), 0.001), half.y / maxf(absf(dir.y), 0.001))
			at = uncover(centre + dir * t, centre, blocked)
		var name := ""
		if gr.get("crash", false):
			name = tr("job.crash")
		elif gr.get("cat", false):
			name = tr("job.cat")
		elif gr.get("fallen", false):
			name = tr("tree.fallen.name")
		elif gr.get("gas", false):
			name = tr("tree.gas.name")
		elif gr.get("flood", false):
			name = tr("tree.flood.name")
		elif gr.get("car", false):
			name = tr("tree.car_fire.name")
		elif gr.get("bin", false):
			name = tr("tree.bin.name")
		elif gr.get("lawn") != null:
			name = tr("tree.grass.name")
		elif gr.b >= 0:
			name = tr("job.building") % grid.building_names[gr.b]
		var metres := Vector2(pos.x, pos.z).distance_to(Vector2(game.cam_target.x, game.cam_target.z))
		sites.append({"pos": pos, "type": gr.type, "name": name, "screen": at, "car": gr.get("car", false), "cat": gr.get("cat", false),
			"bin": gr.get("bin", false), "fallen": gr.get("fallen", false), "gas": gr.get("gas", false), "calm": gr.get("calm", false), "flood": gr.get("flood", false), "grass": gr.get("lawn") != null,
			"angle": dir.angle(), "dist": int(round(metres)), "key": key, "born": _seen[key],
			"victims": _trapped_at(gr, pos)})
	for k in _seen.keys():
		if not present.has(k):
			_seen.erase(k)  # out: if it lights again later, it is news again
	# Pushed apart, an arrow may land on a panel: move it off again, and make room there.
	for k in 4:
		spread(sites, inner, ARROW_SIZE * MIN_GAP)
		var moved := false
		for s in sites:
			if covered(s.screen, blocked, ARROW_SIZE * 0.9):
				s.screen = uncover(s.screen, centre, blocked)
				moved = true
		if not moved:
			break
	queue_redraw()


## Burning tiles as fire sites: one per building, or per patch of yard within MERGE_TILES.
## Each: {sum: Vector3, n: int, tiles: its burning tiles, heat: float, type: int (hottest tile's fire type), b: building or -1,
## car: a parked car burning in a lot (a site of its own, shown with the car fire picture),
## bin: a wheelie bin burning at the kerb (the same, with the bin picture),
## lawn: the grass fire call (grass_fire.gd) whose lawn this is, or null: all its burning lawn is one site}.
static func group_fires(game: Node) -> Array:
	var grid = game.grid
	var groups: Array = []
	for i in grid.intensity.size():
		if grid.intensity[i] <= 0.0:
			continue
		var c: Vector2i = grid.cell_of(i)
		var bin: bool = grid.bin_fire_set.has(c)
		var p: Vector3 = game.cell_to_world(c) + grid.bin_spot.get(c, Vector3.ZERO)
		var b: int = grid.bld[i]
		var car: bool = grid.car_fire_set.has(c)
		var lawn = grid.lawn_set.get(c)
		var grp = null
		for gr in groups:
			if gr.car != car or gr.bin != bin or gr.lawn != lawn:
				continue
			if lawn != null or (b >= 0 and gr.b == b) or (gr.sum / gr.n).distance_to(p) <= MERGE_TILES * game.TILE:
				grp = gr
				break
		if grp == null:
			grp = {"sum": Vector3.ZERO, "n": 0, "tiles": [], "heat": 0.0, "type": grid.ftype[i], "b": b, "car": car, "bin": bin,
				"lawn": lawn}
			groups.append(grp)
		grp.sum += p
		grp.n += 1
		grp.tiles.append(c)
		if grid.intensity[i] > grp.heat:
			grp.heat = grid.intensity[i]
			grp.type = grid.ftype[i]
		if grp.b < 0 and b >= 0:
			grp.b = b
	return groups


## Stable key of a fire site (as group_fires gives it), the same while it burns.
static func fire_key(game: Node, gr: Dictionary) -> String:
	var pos: Vector3 = gr.sum / gr.n
	if gr.get("car", false):
		return "car%d,%d" % [roundi(pos.x / game.TILE), roundi(pos.z / game.TILE)]
	if gr.get("bin", false):
		return "bin%d,%d" % [floori(pos.x / game.TILE), floori(pos.z / game.TILE)]
	if gr.get("lawn") != null:
		return "grass%d" % (gr.lawn as Object).get_instance_id()
	return ("b%d" % gr.b) if gr.b >= 0 else "y%d,%d" % [roundi(pos.x / (game.TILE * 4.0)), roundi(pos.z / (game.TILE * 4.0))]


## Screen point p lies under one of the rects (grown by `margin`).
static func covered(p: Vector2, rects: Array[Rect2], margin: float) -> bool:
	for r in rects:
		if r.grow(margin).has_point(p):
			return true
	return false


## Step from p toward `centre` until a whole arrow there clears the HUD panels.
static func uncover(p: Vector2, centre: Vector2, blocked: Array[Rect2]) -> Vector2:
	var step := (centre - p).normalized() * 8.0
	for i in 120:
		if not covered(p, blocked, ARROW_SIZE * 0.9):
			return p
		p += step
	return p


## Push arrows apart until each pair is at least `gap` px apart, keeping them in `bounds`.
static func spread(list: Array, bounds: Rect2, gap: float) -> void:
	for it in 12:
		var moved := false
		for a in list.size():
			for b in range(a + 1, list.size()):
				var pa: Vector2 = list[a].screen
				var pb: Vector2 = list[b].screen
				var d := pb - pa
				var len := d.length()
				if len >= gap:
					continue
				var dir := d / len if len > 0.01 else Vector2.from_angle(float(a + b))
				var push := (gap - len) * 0.5 + 0.5
				list[a].screen = (pa - dir * push).clamp(bounds.position, bounds.end)
				list[b].screen = (pb + dir * push).clamp(bounds.position, bounds.end)
				moved = true
		if not moved:
			return


## Trapped victims still waiting at this site (in the building, or pinned in the crash), and a gas leak's
## residents still waiting inside (victim.stay_in).
func _trapped_at(gr: Dictionary, pos: Vector3) -> int:
	var n := 0
	var grid = game.grid
	for v in game.victims:
		if not is_instance_valid(v) or v.st != 0 or (v.kind != 1 and not v.stay_in):  # ALIVE, TRAPPED or waiting
			continue
		if gr.b >= 0:
			if grid.in_bounds(v.cell) and grid.bld[grid.idx(v.cell)] == gr.b:
				n += 1
		elif (v.position as Vector3).distance_to(pos) <= MERGE_TILES * game.TILE:
			n += 1
	return n


func _draw() -> void:
	var font := get_theme_default_font()
	var now := Time.get_ticks_msec()
	var pulse := 0.55 + 0.45 * sin(now * 0.008)
	var r := ARROW_SIZE * 0.7
	for s in sites:
		var cat: bool = s.get("cat", false)
		var fallen: bool = s.get("fallen", false)
		var gas: bool = s.get("gas", false)
		var flood: bool = s.get("flood", false)
		var crash: bool = s.type < 0 and not cat and not fallen and not gas and not flood
		var col: Color = D.CAT_COLOR if cat else (D.FALLEN_COLOR if fallen else (D.GAS_COLOR if gas else (D.FLOOD_COLOR if flood
			else (D.ACCIDENT_COLOR if crash else (D.GRASS_COLOR if s.get("grass", false) else D.FIRE_COLORS[s.type])))))
		var beat := pulse
		if s.get("calm", false):  # only waiting is left there: steady and green, no alarm
			col = Color(0.3, 0.8, 0.35)
			beat = 1.0
		var at: Vector2 = s.screen
		var fwd := Vector2.from_angle(s.angle)
		var side := fwd.orthogonal()
		# New incident: rings burst outward for BURST_MS.
		var age := float(now - int(s.born)) / BURST_MS
		if age < 1.0:
			for k in 2:
				var f := fmod(age * 3.0 + k * 0.5, 1.0)
				draw_arc(at, r + f * ARROW_SIZE * 1.4, 0.0, TAU, 40, Color(col.r, col.g, col.b, (1.0 - f) * (1.0 - age)), 4.0)
		# Pointer toward the incident, outside the badge.
		var pts := PackedVector2Array([at + fwd * ARROW_SIZE * 1.2, at + fwd * r * 0.7 + side * ARROW_SIZE * 0.5,
			at + fwd * r * 0.7 - side * ARROW_SIZE * 0.5])
		draw_colored_polygon(pts, Color(col.r, col.g, col.b, 0.5 + 0.5 * beat))
		draw_polyline(pts + PackedVector2Array([pts[0]]), Color(1, 1, 1, 0.95), 2.5)
		# Badge: the fire type (or crash) as a picture, rim pulsing in its colour.
		draw_circle(at, r, Color(0.05, 0.05, 0.07, 0.8))
		draw_arc(at, r, 0.0, TAU, 32, Color(col.r, col.g, col.b, beat), 4.0)
		draw_arc(at, r + 2.5, 0.0, TAU, 32, Color(1, 1, 1, 0.9), 2.0)
		var icon_name: String = "t_cat" if cat else ("t_fallen" if fallen else "t_gas" if gas else "t_flood" if flood else ("crash" if crash else ("car_fire" if s.get("car", false) else ("t_bin" if s.get("bin", false) else ("t_grass" if s.get("grass", false) else Icons.fire(s.type))))))
		var icon := Icons.tex(icon_name, int(ARROW_SIZE))
		if icon:
			draw_texture_rect(icon, Rect2(at - Vector2.ONE * ARROW_SIZE * 0.45, Vector2.ONE * ARROW_SIZE * 0.9), false)
		if s.get("calm", false):
			draw_texture_rect(Icons.tex("st_ready", 28), Rect2(at + Vector2.ONE * (r * 0.7 - 14.0), Vector2.ONE * 28.0), false)
		# Trapped victims: red "!" with how many.
		if int(s.victims) > 0:
			var bp := at + Vector2(r * 0.85, -r * 0.85)
			var txt := "!" if int(s.victims) == 1 else "!%d" % int(s.victims)
			var bw := maxf(24.0, font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x + 10.0)
			var br := Rect2(bp - Vector2(bw * 0.5, 12.0), Vector2(bw, 24.0))
			draw_rect(br, Color(0.85, 0.08, 0.06))
			draw_rect(br, Color(1, 1, 1), false, 2.0)
			draw_string(font, bp + Vector2(-bw * 0.5 + 5.0, 6.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(1, 1, 1))
		var text: String = "%s  %dm" % [s.name, s.dist] if s.name != "" else "%dm" % s.dist
		var tsize := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17)
		# Label on the inward side of the arrow, so it never runs off screen.
		var lp := at - fwd * (ARROW_SIZE + 10.0) - Vector2(tsize.x * 0.5, -5.0)
		lp.x = clampf(lp.x, 4.0, get_viewport_rect().size.x - tsize.x - 4.0)
		draw_string_outline(font, lp, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, 5, Color(0, 0, 0, 0.9))
		draw_string(font, lp, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(1, 0.95, 0.85))


## Only arrows take the mouse; clicks elsewhere go through to the game.
func _has_point(point: Vector2) -> bool:
	return _site_at(point) != null


func _gui_input(event: InputEvent) -> void:
	var tap: bool = (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT) \
		or (event is InputEventScreenTouch and event.pressed)
	if tap:
		var s = _site_at(event.position)
		if s != null:
			game.focus_camera(s.pos)
			game.tutorial.arrow_clicked = true
			accept_event()


func _site_at(point: Vector2):
	for s in sites:
		if (s.screen as Vector2).distance_to(point) <= HIT_RADIUS:
			return s
	return null
