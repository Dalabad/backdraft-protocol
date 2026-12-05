extends Control
## Arrows on the screen edge pointing at fires outside the current view.
## One arrow per fire site (burning tiles of one building, or a patch of burning
## yard), coloured by fire type, with the building name and distance. Click an
## arrow to centre the camera on that fire. Car crashes get an amber arrow too.

const D = preload("res://scripts/core/game_data.gd")

## Keep arrows clear of the HUD bars (top bar, toolbar at the bottom).
const INSET_TOP := 72.0
const INSET_BOTTOM := 96.0
const INSET_SIDE := 46.0
const INSET_LEFT := 136.0  # clear of the control button column on the left
const ARROW_SIZE := 28.0
const HIT_RADIUS := 30.0
## Burning tiles within this many tiles of a site's centre join that site.
const MERGE_TILES := 3.0

var game: Node
var sites: Array = []  # {pos: Vector3, type: int, name: String, screen: Vector2, angle: float}


func setup(g: Node) -> void:
	game = g
	mouse_filter = Control.MOUSE_FILTER_STOP  # only over arrows, see _has_point
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _process(_delta: float) -> void:
	sites.clear()
	if game == null or game.grid == null or not game.is_playing() or game.camera == null:
		queue_redraw()
		return
	var grid = game.grid
	var groups: Array = []  # {sum: Vector3, n: int, heat: float, type: int, b: int}
	for i in grid.intensity.size():
		if grid.intensity[i] <= 0.0:
			continue
		var p: Vector3 = game.cell_to_world(grid.cell_of(i))
		var b: int = grid.bld[i]
		var grp = null
		for gr in groups:
			if (b >= 0 and gr.b == b) or (gr.sum / gr.n).distance_to(p) <= MERGE_TILES * game.TILE:
				grp = gr
				break
		if grp == null:
			grp = {"sum": Vector3.ZERO, "n": 0, "heat": 0.0, "type": grid.ftype[i], "b": b}
			groups.append(grp)
		grp.sum += p
		grp.n += 1
		if grid.intensity[i] > grp.heat:
			grp.heat = grid.intensity[i]
			grp.type = grid.ftype[i]
		if grp.b < 0 and b >= 0:
			grp.b = b
	var rect := get_viewport_rect()
	var inner := Rect2(Vector2(INSET_LEFT, INSET_TOP),
		rect.size - Vector2(INSET_LEFT + INSET_SIDE, INSET_TOP + INSET_BOTTOM))
	if inner.size.x <= 0.0 or inner.size.y <= 0.0:
		queue_redraw()  # window too small (or headless): no room for arrows
		return
	var centre := inner.get_center()
	var cam: Camera3D = game.camera
	for w in game.accidents:  # crashes: amber, "Crash"
		groups.append({"sum": w.centre(), "n": 1, "heat": 0.0, "type": -1, "b": -1, "crash": true})
	for gr in groups:
		var pos: Vector3 = gr.sum / gr.n
		var sp := cam.unproject_position(pos + Vector3(0, 1.0, 0))
		if inner.has_point(sp) and not cam.is_position_behind(pos):
			continue  # on screen: the flames speak for themselves
		var dir := (sp - centre)
		if dir.length() < 0.001:
			dir = Vector2.UP
		# Where the line from the centre towards the fire leaves the inner rect.
		var half := inner.size * 0.5
		var t := minf(half.x / maxf(absf(dir.x), 0.001), half.y / maxf(absf(dir.y), 0.001))
		var at := centre + dir * t
		var name := ""
		if gr.get("crash", false):
			name = "Crash"
		elif gr.b >= 0:
			name = "Bldg %s" % grid.building_names[gr.b]
		var metres := Vector2(pos.x, pos.z).distance_to(Vector2(game.cam_target.x, game.cam_target.z))
		sites.append({"pos": pos, "type": gr.type, "name": name, "screen": at,
			"angle": dir.angle(), "dist": int(round(metres))})
	queue_redraw()


func _draw() -> void:
	var font := get_theme_default_font()
	var pulse := 0.75 + 0.25 * sin(Time.get_ticks_msec() * 0.008)
	for s in sites:
		var col: Color = D.ACCIDENT_COLOR if s.type < 0 else D.FIRE_COLORS[s.type]
		var at: Vector2 = s.screen
		var fwd := Vector2.from_angle(s.angle)
		var side := fwd.orthogonal()
		var tip := at + fwd * ARROW_SIZE * 0.6
		var pts := PackedVector2Array([tip, at - fwd * ARROW_SIZE * 0.5 + side * ARROW_SIZE * 0.55,
			at - fwd * ARROW_SIZE * 0.2, at - fwd * ARROW_SIZE * 0.5 - side * ARROW_SIZE * 0.55])
		draw_circle(at, ARROW_SIZE * 0.95, Color(0.05, 0.05, 0.07, 0.6))
		draw_colored_polygon(pts, Color(col.r, col.g, col.b, pulse))
		draw_polyline(pts + PackedVector2Array([tip]), Color(0, 0, 0, 0.8), 2.0)
		var text: String = "%s  %dm" % [s.name, s.dist] if s.name != "" else "%dm" % s.dist
		var tsize := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17)
		# Label on the inward side of the arrow, so it never runs off screen.
		var lp := at - fwd * (ARROW_SIZE + 6.0) - Vector2(tsize.x * 0.5, -5.0)
		lp.x = clampf(lp.x, 4.0, get_viewport_rect().size.x - tsize.x - 4.0)
		draw_string_outline(font, lp, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, 5, Color(0, 0, 0, 0.9))
		draw_string(font, lp, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(1, 0.95, 0.85))


## Only arrows take the mouse; clicks elsewhere go through to the game.
func _has_point(point: Vector2) -> bool:
	return _site_at(point) != null


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var s = _site_at(event.position)
		if s != null:
			game.focus_camera(s.pos)
			accept_event()


func _site_at(point: Vector2):
	for s in sites:
		if (s.screen as Vector2).distance_to(point) <= HIT_RADIUS:
			return s
	return null
