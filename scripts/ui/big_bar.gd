extends Control
## The big bar: lifetime stars along a track, the unlock marks above
## it (picture in a circle: reached = cream with a green tick, the next one glows, later
## ones dark), their star numbers below. `shown` is the fill (animate it with fill_to);
## the part between `before` and `shown` is the newly earned stars, drawn brighter.
## Labelled version (skill tree page): under each mark its stars ("5 to go" on the next
## one) and its name, in two staggered rows so neighbouring names never overlap.

const D = preload("res://scripts/core/game_data.gd")
const Icons = preload("res://scripts/ui/icons.gd")
const FONT := preload("res://assets/fonts/LilitaOne-Regular.ttf")

const INK := Color(0.1, 0.06, 0.12)
const GOLD := Color(1.0, 0.81, 0.23)
const CREAM := Color(1.0, 0.97, 0.93)
const DARK := Color(0.23, 0.27, 0.4)
const TRACK := Color(0.04, 0.06, 0.14)
const OLD_FILL := Color(0.93, 0.66, 0.12)
const NEW_FILL := Color(1.0, 0.92, 0.55)
const TICK := Color(0.18, 0.6, 0.23)

var before := 0.0  # lifetime stars when the shift began
var shown := 0.0   # current fill, in stars
var labelled := false  # skill tree page: star count and name under every mark
var r := 28.0      # mark circle radius
const LABEL_W := 140.0  # width of one mark's name
const ROW_H := 58.0     # step between the two label rows
var _tween: Tween


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func setup(have: float, from: float, with_names := false) -> void:
	labelled = with_names
	r = 26.0 if with_names else 28.0
	before = minf(from, have)
	shown = have
	var below := 2.0 * ROW_H + 40.0 if with_names else 32.0
	custom_minimum_size = Vector2(custom_minimum_size.x, _track_top() + _bar_h() + below)
	queue_redraw()


## Animate the fill from `before` up to `have` after `delay` seconds.
func fill_to(have: float, delay := 0.0, secs := 1.0) -> Tween:
	if _tween:
		_tween.kill()
	shown = before
	queue_redraw()
	_tween = create_tween()
	_tween.tween_interval(delay)
	_tween.tween_method(_set_shown, before, have, secs).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	return _tween


func _set_shown(v: float) -> void:
	shown = v
	queue_redraw()


func max_stars() -> float:
	return float(D.BAR_MARKS.back().stars)


## x of `stars` on the track.
func x_of(stars: float) -> float:
	var pad := r + 4.0
	return pad + clampf(stars / max_stars(), 0.0, 1.0) * (size.x - 2.0 * pad)


func _track_top() -> float:
	return 2.0 * r + 10.0


func _bar_h() -> float:
	return 30.0 if labelled else 34.0


## State of each mark at the current fill: "reached", "next" or "locked".
func mark_state(k: int) -> String:
	var v := float(D.BAR_MARKS[k].stars)
	if v <= shown + 0.001:
		return "reached"
	if k == 0 or float(D.BAR_MARKS[k - 1].stars) <= shown + 0.001:
		return "next"
	return "locked"


func _process(_d: float) -> void:
	if visible:
		queue_redraw()  # the next mark's glow pulses


func _draw() -> void:
	var top := _track_top()
	var h := _bar_h()
	# Track, old fill, new fill.
	var x0 := x_of(0.0) - r * 0.5
	var x1 := x_of(max_stars()) + r * 0.5
	var rad := h * 0.5
	_round_rect(Rect2(x0, top, x1 - x0, h), rad, INK)
	_round_rect(Rect2(x0 + 3, top + 3, x1 - x0 - 6, h - 6), rad - 3, TRACK)
	var fb := x_of(before)
	var fs := x_of(shown)
	if shown > 0.0:
		_round_rect(Rect2(x0 + 3, top + 3, maxf(fs - x0 - 3, h - 6), h - 6), rad - 3, NEW_FILL)
	if before > 0.0:
		_round_rect(Rect2(x0 + 3, top + 3, maxf(fb - x0 - 3, h - 6), h - 6), rad - 3, OLD_FILL)
	# Marks.
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 250.0)
	for k in D.BAR_MARKS.size():
		var m: Dictionary = D.BAR_MARKS[k]
		var c := Vector2(x_of(float(m.stars)), r + 2.0)
		var st := mark_state(k)
		draw_line(Vector2(c.x, c.y + r), Vector2(c.x, top), INK, 3.0)
		if st == "next":
			draw_circle(c, r + 5.0 + pulse * 3.0, Color(GOLD, 0.35 + 0.3 * pulse))
		draw_circle(c, r, INK)
		draw_circle(c, r - 3.0, CREAM if st != "locked" else DARK)
		if st == "reached":
			draw_arc(c, r - 5.0, 0, TAU, 32, GOLD, 3.0)
		var isz := int(r * 1.3)
		var tex: Texture2D = Icons.tex(str(m.icon), isz)
		draw_texture(tex, c - Vector2(isz, isz) * 0.5, Color(1, 1, 1, 1.0 if st != "locked" else 0.35))
		if st == "reached":
			var b := c + Vector2(r * 0.72, r * 0.72)
			draw_circle(b, 11.0, INK)
			draw_circle(b, 9.0, TICK)
			var s := 4.0
			draw_polyline(PackedVector2Array([b + Vector2(-s, 0), b + Vector2(-s * 0.3, s * 0.8), b + Vector2(s, -s * 0.8)]), Color.WHITE, 2.0)
		if labelled:
			_draw_label(k, c.x, top + h, st)
		else:
			var col := GOLD if st == "next" else (CREAM if st == "reached" else Color(0.6, 0.65, 0.78))
			var txt := str(m.stars)
			var fsz := 20
			var w := FONT.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x
			draw_string(FONT, Vector2(c.x - w * 0.5, top + h + 24.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, col)
	# The star riding the end of the fill.
	var ssz := int(h * 1.35)
	draw_texture(Icons.tex("star", ssz), Vector2(clampf(fs, x0 + 4, x1 - 4) - ssz * 0.5, top + h * 0.5 - ssz * 0.5))


## Under mark k (centre x, bar bottom y): its stars, or "n to go" on the next one, and its
## name; odd marks one row lower, joined to the bar by a thin line.
func _draw_label(k: int, x: float, y: float, st: String) -> void:
	var m: Dictionary = D.BAR_MARKS[k]
	var row := k % 2
	var ly := y + 8.0 + row * ROW_H
	if row == 1:
		draw_line(Vector2(x, y + 2.0), Vector2(x, ly + 2.0), Color(0.35, 0.38, 0.5), 2.0)
	var col := GOLD if st == "next" else (CREAM if st == "reached" else Color(0.6, 0.65, 0.78))
	var left := clampf(x - LABEL_W * 0.5, 0.0, size.x - LABEL_W)
	var txt := tr("trees.to_go") % (int(m.stars) - int(shown)) if st == "next" else str(m.stars)
	var fsz := 19
	var ssz := 18
	var w := FONT.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x
	var sx := left + (LABEL_W - w - ssz - 2.0) * 0.5
	draw_string(FONT, Vector2(sx, ly + 18.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, col)
	draw_texture(Icons.tex("star", ssz), Vector2(sx + w + 2.0, ly + 2.0))
	var body := get_theme_font("font", "Label")
	draw_multiline_string(body, Vector2(left, ly + 36.0), tr(str(m.name)), HORIZONTAL_ALIGNMENT_CENTER, LABEL_W, 14, 2, col)


func _round_rect(rect: Rect2, radius: float, col: Color) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(int(maxf(0.0, radius)))
	sb.anti_aliasing = true
	draw_style_box(sb, rect)
