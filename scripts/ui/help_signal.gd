extends Control
## "This one can't help here": a card of pictures at the incident the player sent the wrong unit to
## (camera_input.gd, unit_help.gd). Left the vehicle that was sent, crossed out in red; an arrow; right the
## vehicle or vehicles that can help, each with a green tick. When the same vehicle can help in its other
## role, only the role is struck out on the left and the right shows the vehicle with the role it needs.
##
## Shown for SHOW_MS of real time, whatever the game speed (paused too), and replaced by the next order's
## answer. It goes early once its vehicle is no longer selected or has changed to the role it was missing.
## It keeps clear of the HUD panels and the incident arrows and lets every tap through.

const Icons = preload("res://scripts/ui/icons.gd")
const UnitHelp = preload("res://scripts/core/unit_help.gd")
const FireIndicators = preload("res://scripts/ui/fire_indicators.gd")

const SHOW_MS := 5000
const POP_MS := 180       # growing in
const FADE_MS := 400      # fading out at the end
const PIC := 84.0         # a vehicle's picture
const BADGE := 42.0       # its role or agent, at the lower right corner
const BADGE_OUT := 8.0    # the badge and the tick reach this far past the picture
const ARROW := 40.0
const PAD := 14.0
const GAP := 12.0
const TAIL := 26.0        # from the card to the incident
const MARGIN := 8.0       # kept to panels, arrows and the window's edge
const BG := Color(1.0, 0.97, 0.92)
const RED := Color(0.86, 0.1, 0.08)
const GREEN := Color(0.16, 0.62, 0.25)
const INK := Color(0.17, 0.11, 0.08)

var game: Node
var answer := {}          # unit_help.check's answer on show ({}: none)
var at := Vector3.ZERO    # the incident (world)
var card := Rect2()       # where the card was drawn last
var _since := 0
var _sent := {}           # the selected unit as the order left it (unit_help.describe)


func setup(g: Node) -> void:
	game = g
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


## Show answer `a` at world point `p`; one that says the unit helps takes the card down.
func answer_at(a: Dictionary, p: Vector3) -> void:
	if a.ok:
		clear()
		return
	answer = a
	at = p
	_sent = UnitHelp.describe(game, game.selected)
	_since = Time.get_ticks_msec()
	game.audio.play_at("pump_miss", p, -4.0)


func clear() -> void:
	answer = {}
	queue_redraw()  # _process stops asking for one now, and the last drawing would stay on screen


func showing() -> bool:
	return not answer.is_empty()


## Is the advice still open? Not once its vehicle is no longer selected, or has taken up the role the card
## asks for. Compared by vehicle, not by unit: a crew that boards or changes kit passes the selection on
## to its vehicle or its successor without the player doing anything.
func _still_wanted() -> bool:
	if not is_instance_valid(game.selected):
		return false
	var now := UnitHelp.describe(game, game.selected)
	if now.is_empty() or now.vehicle != _sent.get("vehicle"):
		return false
	return not answer.role or now.role == _sent.role


func _process(_delta: float) -> void:
	if answer.is_empty():
		return
	if Time.get_ticks_msec() - _since >= SHOW_MS or not game.in_mission() or not _still_wanted():
		clear()
	visible = not game.hud.full_card_open()
	queue_redraw()


func card_size() -> Vector2:
	var n: int = answer.helpers.size()
	return Vector2(PAD * 2.0 + PIC * (n + 1) + ARROW + GAP * (n + 1), PAD * 2.0 + PIC)


## Where the card of `box` size goes for an incident at screen point p: just above it, else the nearest
## place inside `bounds` that touches none of the `blocked` rects.
static func place(p: Vector2, box: Vector2, bounds: Rect2, blocked: Array[Rect2]) -> Rect2:
	var room := Rect2(bounds.position, (bounds.size - box).max(Vector2.ZERO))  # its top left corner stays in here
	var first := (p - Vector2(box.x * 0.5, box.y + TAIL)).clamp(room.position, room.end)
	for ring in 24:
		for k in (1 if ring == 0 else 16):
			var pos := (first + Vector2.from_angle(TAU * k / 16.0 - PI * 0.5) * ring * 30.0).clamp(room.position, room.end)
			var r := Rect2(pos, box)
			if not blocked.any(func(b: Rect2): return b.intersects(r.grow(MARGIN))):
				return r
	return Rect2(first, box)


## Panels and incident arrows the card keeps clear of.
func _blocked() -> Array[Rect2]:
	var out: Array[Rect2] = game.hud.blocking_rects()
	for s in game.hud.fire_indicators.sites:
		out.append(Rect2(s.screen, Vector2.ZERO).grow(FireIndicators.ARROW_SIZE * 1.2))
	return out


func _draw() -> void:
	if answer.is_empty() or game.camera == null:
		return
	var age := Time.get_ticks_msec() - _since
	var bounds := get_viewport_rect().grow(-MARGIN)
	var p: Vector2 = game.camera.unproject_position(at)
	card = place(p, card_size(), bounds, _blocked())
	modulate.a = clampf(float(SHOW_MS - age) / FADE_MS, 0.0, 1.0)
	var pop := clampf(float(age) / POP_MS, 0.0, 1.0)
	var mid := card.get_center()
	draw_set_transform(mid * (1.0 - pop), 0.0, Vector2.ONE * maxf(pop, 0.01))
	_draw_tail(p)
	var sb := StyleBoxFlat.new()
	sb.bg_color = BG
	sb.set_corner_radius_all(22)
	sb.set_border_width_all(5)
	sb.border_color = RED
	draw_style_box(sb, card)
	var x := card.position.x + PAD
	var y := card.position.y + PAD
	_draw_vehicle(Rect2(x, y, PIC, PIC), answer.sent, false)
	x += PIC + GAP
	var my := y + PIC * 0.5
	draw_line(Vector2(x, my), Vector2(x + ARROW * 0.6, my), INK, 9.0)
	draw_colored_polygon(PackedVector2Array([Vector2(x + ARROW * 0.5, my - 17.0), Vector2(x + ARROW, my),
		Vector2(x + ARROW * 0.5, my + 17.0)]), INK)
	x += ARROW + GAP
	for h in answer.helpers:
		_draw_vehicle(Rect2(x, y, PIC, PIC), h, true)
		x += PIC + GAP


## A pointer from the card to the incident at screen point p (none where the card lies over it).
func _draw_tail(p: Vector2) -> void:
	var from := card.get_center()
	var to := p.clamp(get_viewport_rect().position, get_viewport_rect().end)
	if card.grow(4.0).has_point(to):
		return
	var side := (to - from).normalized().orthogonal() * 15.0
	draw_colored_polygon(PackedVector2Array([from + side, to, from - side]), RED)


func _draw_vehicle(r: Rect2, who: Dictionary, can: bool) -> void:
	draw_texture_rect(Icons.tex(who.type, int(PIC)), r, false)
	var b := Rect2(r.end - Vector2.ONE * (BADGE - BADGE_OUT), Vector2.ONE * BADGE)
	var role_only: bool = answer.role and not can
	if who.badge != "" and (can or role_only):
		draw_circle(b.get_center(), BADGE * 0.5 + 3.0, GREEN if can else (RED if role_only else INK))
		draw_circle(b.get_center(), BADGE * 0.5, Color.WHITE)
		var pic := b.grow(-3.0)
		draw_texture_rect(Icons.tex(who.badge, int(pic.size.x)), pic, false)
	if can:
		var c := Vector2(r.end.x, r.position.y) + Vector2(-8.0, 8.0)
		draw_circle(c, 15.0, Color.WHITE)
		draw_circle(c, 13.0, GREEN)
		draw_polyline(PackedVector2Array([c + Vector2(-6, 0), c + Vector2(-2, 5), c + Vector2(7, -5)]), Color.WHITE, 4.0)
	else:
		if role_only:  # a single bar, so the small picture under it can still be told
			var d := Vector2.ONE * BADGE * 0.36
			draw_line(b.get_center() - d, b.get_center() + d, RED, 5.0, true)
		else:
			_draw_cross(r.grow(-8.0))


func _draw_cross(r: Rect2) -> void:
	for line: Array in [[Color.WHITE, 10.0], [RED, 7.0]]:
		draw_line(r.position, r.end, line[0], line[1], true)
		draw_line(Vector2(r.end.x, r.position.y), Vector2(r.position.x, r.end.y), line[0], line[1], true)
