extends RefCounted
## Icons drawn in code (no asset files), for players who can't read the labels yet:
## agents, fire types, vehicles, crew roles and a few actions. Each icon is a list of
## shapes (signed distance functions in 0..1 icon space, y down), rasterised with
## anti-aliasing and a dark outline into an ImageTexture once per size, then cached.
##   Icons.tex("water", 40)        -> Texture2D
##   Icons.badge("engine", "foam")  -> vehicle icon with a small agent / role badge
##   Icons.prepare([["water", 40]]) -> draws icons ahead on a worker thread, so a page full of
##                                     large ones opens at once

const D = preload("res://scripts/core/game_data.gd")

const AGENTS := ["water", "foam", "co2"]
const FIRES := ["fire_normal", "fire_oil", "fire_electric"]
const VEHICLES := ["engine", "carrier", "ambulance", "tow_truck"]
## The other fire engines (D.VEHICLE_INFO types), drawn like "engine".
const ENGINE_TYPES := ["engine_gtlf", "engine_lf8", "engine_lf16", "engine_horse"]
## The other troop carriers (D.VEHICLE_INFO types), drawn like "carrier".
const CARRIER_TYPES := ["carrier_4x4", "carrier_mzf", "carrier_mtf"]
## Shop card stats: deck gun on / off, huge tank, two hand-line crews.
const SHOP := ["deck_gun", "no_deck_gun", "big_tank", "two_crews", "reach", "no_tank", "hand_pump"]
## The engine with its hose crew off the truck: reel gone, empty bracket.
const VEHICLE_STATES := ["engine_out"]
const ROLES := ["rescue", "attack"]
const ACTIONS := ["home", "let_go", "build", "crash", "car_fire"]
## Main menu: buttons, the fire badge, times of day, modes and difficulty.
const MENU := ["badge", "play", "new", "station", "help", "sound", "muted", "quit", "close",
	"sun", "sunset", "moon", "day_night", "mission", "endless", "diff_1", "diff_2", "diff_3",
	"saves", "trophy", "trash", "dice", "gear", "note", "window", "fullscreen",
	"quality_0", "quality_1", "quality_2", "quality_3", "size_1", "size_2", "size_3", "picture", "knob", "hand", "hydrant", "person", "keys", "slot_1", "slot_2", "slot_3",
	"pause", "slow", "fast", "coin", "radio", "log_hidden", "log_menu", "log_new", "log_problems", "pin", "info", "menu", "hospital", "wrench", "bay",
	"retry", "lost", "saved", "house", "burnt", "fires_out", "star", "star_empty", "bug",
	"heart", "clock", "hourglass", "next", "tree", "map", "ladder", "mode_rescue", "mode_attack", "pipe", "pipe_dry", "ladder_legs", "ladder_board", "check", "cross", "lock", "warning",
	"t_cat", "t_bin", "t_fallen", "t_grass", "t_field", "t_hay", "t_gas", "cone", "valve", "t_flood", "w_valve", "pump", "t_storm", "cloud", "t_hose", "t_pump", "t_flag", "t_paint", "t_flower", "t_dog", "t_uniform", "t_bbq", "t_hydrant", "t_statue", "t_lights", "t_fireworks", "back", "tree_incidents", "tree_crew", "tree_decoration",
	"flag_de", "flag_en", "looks", "u_black", "u_beige", "u_red", "u_navy", "s_today", "s_old_brick", "s_village", "s_modern"]
const MENU_ORANGE := Color(1.0, 0.54, 0.12)
## Save slot colours (badges, card borders): red, blue, green.
const SLOT_COLORS := [Color(0.85, 0.15, 0.1), Color(0.18, 0.49, 0.88), Color(0.2, 0.65, 0.3)]
## Job bar status badges: ready, no crew aboard, driving, coming back, spraying, at the rescue.
const STATUS := ["st_ready", "st_nocrew", "st_drive", "st_back", "st_spray", "st_rescue"]
## What a crew on foot is doing (its status picture, mobile_unit.crew_status): walking to a job, carrying
## a stretcher, cutting someone free, sawing.
const CREW_DOING := ["do_walk", "do_carry", "do_cut", "do_saw"]
const NAMES := AGENTS + FIRES + VEHICLES + ENGINE_TYPES + CARRIER_TYPES + SHOP + VEHICLE_STATES + STATUS + ROLES + ACTIONS \
	+ CREW_DOING + MENU

const OUTLINE := Color(0.06, 0.06, 0.08)
const OUTLINE_W := 0.035  # outline width, icon units

static var _cache := {}  # "name@size" -> Texture2D
static var _drawn := {}  # "name@size" -> Image drawn ahead by prepare(), not a texture yet
static var _lock := Mutex.new()  # guards _drawn
static var _task := -1  # prepare()'s worker task (-1: none)
static var _stop := false  # tells that task to end early


static func agent(a: int) -> String:
	return AGENTS[clampi(a, 0, 2)]


static func fire(f: int) -> String:
	return FIRES[clampi(f, 0, 2)]


## The icon `name` at `size` px square (null for an unknown name).
static func tex(name: String, size := 64) -> Texture2D:
	var key := "%s@%d" % [name, size]
	if _cache.has(key):
		return _cache[key]
	_lock.lock()
	var img: Image = _drawn.get(key)
	_drawn.erase(key)
	_lock.unlock()
	if img == null:
		var shapes := _shapes(name)
		if shapes.is_empty():
			return null
		img = _render(shapes, size)
	var t := ImageTexture.create_from_image(img)
	_cache[key] = t
	return t


## The icon `name` as an image of its own, to be drawn into another picture (null for an unknown name).
static func image(name: String, size: int) -> Image:
	var shapes := _shapes(name)
	return null if shapes.is_empty() else _render(shapes, size)


## Draw the icons `wanted` ([name, size] pairs) in the background, in order. tex() draws one
## itself if it is asked for before its turn.
static func prepare(wanted: Array) -> void:
	finish_prepare(true)
	var todo := wanted.filter(func(w: Array) -> bool: return not _cache.has("%s@%d" % w))
	if not todo.is_empty():
		_stop = false
		_task = WorkerThreadPool.add_task(_draw_ahead.bind(todo), false, "icons")


## Wait for prepare()'s task; `cancel`: drop the icons it has not drawn yet.
static func finish_prepare(cancel := false) -> void:
	if _task < 0:
		return
	_stop = cancel
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1


## Worker thread: images only, the textures are made in tex().
static func _draw_ahead(todo: Array) -> void:
	for w: Array in todo:
		if _stop:
			return
		var shapes := _shapes(w[0])
		if shapes.is_empty():
			continue
		var img := _render(shapes, w[1])
		_lock.lock()
		_drawn["%s@%d" % w] = img
		_lock.unlock()


## Vehicle icon with a small round badge (agent or role) in the bottom-right corner.
static func badge(base: String, small: String, size := 48) -> Texture2D:
	var key := "%s+%s@%d" % [base, small, size]
	if _cache.has(key):
		return _cache[key]
	var img := _render(_shapes(base), size)
	var bs := int(size * 0.5)
	var bg := _render([["circle", Vector2(0.5, 0.5), 0.5, Color(0.12, 0.13, 0.16)]], bs)
	var at := Vector2i(size - bs, size - bs)
	img.blend_rect(bg, Rect2i(Vector2i.ZERO, bg.get_size()), at)
	var sm := _render(_shapes(small), bs - 4)
	img.blend_rect(sm, Rect2i(Vector2i.ZERO, sm.get_size()), at + Vector2i(2, 2))
	var t := ImageTexture.create_from_image(img)
	_cache[key] = t
	return t


# ---------------------------------------------------------------- raster

## The shapes, drawn over each other in order on one dark outline round them all. Each
## shape only visits the pixels it can reach (its box plus the outline), topmost first, so
## a pixel is finished as soon as something opaque covers it.
static func _render(shapes: Array, size: int) -> Image:
	var px := 1.0 / size
	var rgb := PackedVector3Array()  # premultiplied
	rgb.resize(size * size)
	var left := PackedFloat32Array()  # how much of the pixel is still uncovered
	left.resize(size * size)
	left.fill(1.0)
	var near := PackedFloat32Array()  # distance to the nearest shape
	near.resize(size * size)
	near.fill(9.0)
	for k in range(shapes.size() - 1, -1, -1):
		var s: Array = shapes[k]
		var c: Color = s[s.size() - 1]
		var ink := Vector3(c.r, c.g, c.b)
		var box := _bounds(s).grow(OUTLINE_W + px)
		var x0 := maxi(0, floori(box.position.x * size))
		var x1 := mini(size, ceili(box.end.x * size))
		for y in range(maxi(0, floori(box.position.y * size)), mini(size, ceili(box.end.y * size))):
			for i in range(y * size + x0, y * size + x1):
				if left[i] <= 0.0:
					continue
				var d := _sdf(s, Vector2((i - y * size + 0.5) * px, (y + 0.5) * px))
				if d < near[i]:
					near[i] = d
				var la := clampf(0.5 - d / px, 0.0, 1.0) * c.a
				if la > 0.0:
					rgb[i] += ink * (la * left[i])
					left[i] *= 1.0 - la
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var line := Vector3(OUTLINE.r, OUTLINE.g, OUTLINE.b)
	for i in size * size:
		var oc := 0.0 if left[i] <= 0.0 else clampf(0.5 - (near[i] - OUTLINE_W) / px, 0.0, 1.0)
		var a := 1.0 - left[i] * (1.0 - oc)
		if a > 0.0:
			var v := (rgb[i] + line * (oc * left[i])) / a
			img.set_pixel(i % size, i / size, Color(v.x, v.y, v.z, a))
	return img


## The box (icon space) that holds all of shape s, without its outline.
static func _bounds(s: Array) -> Rect2:
	var r := 0.0
	var box := Rect2(0, 0, 1, 1)
	match s[0]:
		"circle":
			box = Rect2(s[1], Vector2.ZERO)
			r = s[2]
		"ring":
			box = Rect2(s[1], Vector2.ZERO)
			r = s[2] + s[3]
		"box":
			box = Rect2(s[1] - s[2], s[2] * 2.0)
		"seg":
			box = Rect2(s[1], Vector2.ZERO).expand(s[2])
			r = s[3]
		"poly":
			box = Rect2(s[1][0], Vector2.ZERO)
			for p: Vector2 in s[1]:
				box = box.expand(p)
	return box.grow(r)


static func _sdf(s: Array, p: Vector2) -> float:
	match s[0]:
		"circle":
			return p.distance_to(s[1]) - s[2]
		"ring":
			return absf(p.distance_to(s[1]) - s[2]) - s[3]
		"box":
			var q: Vector2 = (p - s[1]).abs() - s[2] + Vector2(s[3], s[3])
			return q.max(Vector2.ZERO).length() + minf(maxf(q.x, q.y), 0.0) - s[3]
		"seg":
			var a: Vector2 = s[1]
			var ba: Vector2 = s[2] - a
			var h := clampf((p - a).dot(ba) / ba.dot(ba), 0.0, 1.0)
			return (p - a - ba * h).length() - s[3]
		"poly":
			return _poly(s[1], p)
	return 9.0


## Signed distance to a closed polygon (negative inside), any winding, convex or not.
static func _poly(v: PackedVector2Array, p: Vector2) -> float:
	var d := (p - v[0]).length_squared()
	var sgn := 1.0
	var j := v.size() - 1
	for i in v.size():
		var e := v[j] - v[i]
		var w := p - v[i]
		var b := w - e * clampf(w.dot(e) / e.dot(e), 0.0, 1.0)
		d = minf(d, b.length_squared())
		var c1 := p.y >= v[i].y
		var c2 := p.y < v[j].y
		var c3 := e.x * w.y > e.y * w.x
		if (c1 and c2 and c3) or (not c1 and not c2 and not c3):
			sgn = -sgn
		j = i
	return sgn * sqrt(d)


# ---------------------------------------------------------------- shapes

static func _v(x: float, y: float) -> Vector2:
	return Vector2(x, y)


static func _pts(a: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(0, a.size(), 2):
		out.append(Vector2(a[i], a[i + 1]))
	return out


## A band of width w (icon units) along a diagonal of the flag_en field (0.08..0.92 x 0.22..0.78),
## kept inside the field: top-left to bottom-right, or bottom-left to top-right when `rising`.
static func _diag_band(w: float, rising: bool) -> PackedVector2Array:
	var h := w * 0.67
	var pts := [0.08, 0.22, 0.08 + w, 0.22, 0.92, 0.78 - h, 0.92, 0.78, 0.92 - w, 0.78, 0.08, 0.22 + h]
	if rising:
		for i in range(1, pts.size(), 2):
			pts[i] = 1.0 - pts[i]
	return _pts(pts)


## A flame: a drop with an inner yellow core. c = centre of the round bottom, r = its radius.
static func _flame(c: Vector2, r: float, outer: Color, inner: Color) -> Array:
	var tip := c + Vector2(0, -r * 2.3)
	var ci := c + Vector2(0, r * 0.25)
	var ri := r * 0.55
	return [
		["poly", PackedVector2Array([tip, c + Vector2(-r * 0.97, -r * 0.2), c + Vector2(r * 0.97, -r * 0.2)]), outer],
		["poly", PackedVector2Array([c + Vector2(r * 0.25, -r * 1.6), c + Vector2(r * 0.95, -r * 1.0), c + Vector2(r * 0.6, -r * 0.4)]), outer],
		["circle", c, r, outer],
		["poly", PackedVector2Array([ci + Vector2(0, -ri * 2.4), ci + Vector2(-ri * 0.97, -ri * 0.2), ci + Vector2(ri * 0.97, -ri * 0.2)]), inner],
		["circle", ci, ri, inner],
	]


static func _polyline(a: Array, w: float, c: Color) -> Array:
	var out := []
	for i in range(0, a.size() - 2, 2):
		out.append(["seg", _v(a[i], a[i + 1]), _v(a[i + 2], a[i + 3]), w, c])
	return out


static func _wheels(xs: Array, y: float, r: float) -> Array:
	var out := []
	for x in xs:
		out.append(["circle", _v(x, y), r, Color(0.1, 0.1, 0.11)])
		out.append(["circle", _v(x, y), r * 0.42, Color(0.72, 0.73, 0.76)])
	return out


# ---------------------------------------------------------------- looks

## Scale shape sh (in place) about the icon's middle by k, then move it by d (icon units).
static func _shrink(sh: Array, k: Vector2, d: Vector2) -> void:
	var c := Vector2(0.5, 0.5)
	match sh[0]:
		"circle", "ring":
			sh[1] = c + (sh[1] - c) * k + d
			sh[2] = sh[2] * k.x
			if sh[0] == "ring":
				sh[3] = sh[3] * k.x
		"box":
			sh[1] = c + (sh[1] - c) * k + d
			sh[2] = sh[2] * k
			sh[3] = sh[3] * k.x
		"seg":
			sh[1] = c + (sh[1] - c) * k + d
			sh[2] = c + (sh[2] - c) * k + d
			sh[3] = sh[3] * k.x
		"poly":
			var v: PackedVector2Array = sh[1]
			for i in v.size():
				v[i] = c + (v[i] - c) * k + d
			sh[1] = v


## A firefighter in uniform id (D.UNIFORMS): jacket and trousers, reflective bands, helmet.
static func _uniform(id: String) -> Array:
	var u: Dictionary = D.UNIFORMS.get(id, D.UNIFORMS.black)
	var suit: Color = u.suit
	var band: Color = u.stripe
	var helmet: Color = u.helmet
	var skin := Color(0.95, 0.79, 0.63)
	var out := []
	for sx in [-1.0, 1.0]:
		out.append(["box", _v(0.5 + sx * 0.085, 0.8), _v(0.065, 0.15), 0.02, suit])  # leg
		out.append(["box", _v(0.5 + sx * 0.085, 0.935), _v(0.075, 0.03), 0.02, Color(0.12, 0.12, 0.14)])  # boot
		out.append(["seg", _v(0.5 + sx * 0.19, 0.38), _v(0.5 + sx * 0.27, 0.64), 0.055, suit])  # arm
		out.append(["circle", _v(0.5 + sx * 0.275, 0.68), 0.045, Color(0.12, 0.12, 0.14)])  # glove
	out.append(["box", _v(0.5, 0.5), _v(0.2, 0.2), 0.06, suit])  # jacket
	out.append(["box", _v(0.5, 0.56), _v(0.2, 0.022), 0.0, band])
	out.append(["box", _v(0.5, 0.63), _v(0.2, 0.022), 0.0, band])
	for sx in [-1.0, 1.0]:
		out.append(["box", _v(0.5 + sx * 0.085, 0.86), _v(0.065, 0.02), 0.0, band])
	out.append(["seg", _v(0.5, 0.33), _v(0.5, 0.7), 0.008, Color(0.08, 0.08, 0.1)])  # zip
	out.append(["circle", _v(0.5, 0.21), 0.085, skin])
	out.append(["circle", _v(0.5, 0.15), 0.095, helmet])
	out.append(["box", _v(0.5, 0.135), _v(0.1, 0.06), 0.0, helmet])
	out.append(["box", _v(0.5, 0.195), _v(0.14, 0.02), 0.01, helmet])  # brim
	return out


## Front view of station style id (D.STATION_STYLES): two bays and its tower or bell.
static func _station(id: String) -> Array:
	var ink := Color(0.1, 0.06, 0.12)
	match id:
		"old_brick":
			var brick := Color(0.6, 0.2, 0.13)
			var door := Color(0.45, 0.27, 0.14)
			return [
				["poly", _pts([0.06, 0.42, 0.18, 0.28, 0.7, 0.28, 0.8, 0.42]), Color(0.36, 0.38, 0.44)],  # slate roof
				["box", _v(0.43, 0.67), _v(0.37, 0.26), 0.0, brick],
				["box", _v(0.43, 0.48), _v(0.37, 0.02), 0.0, Color(0.85, 0.8, 0.7)],  # stone band
				["box", _v(0.26, 0.8), _v(0.12, 0.13), 0.0, door],
				["circle", _v(0.26, 0.67), 0.12, door],
				["box", _v(0.6, 0.8), _v(0.12, 0.13), 0.0, door],
				["circle", _v(0.6, 0.67), 0.12, door],
				["seg", _v(0.26, 0.58), _v(0.26, 0.93), 0.008, ink],
				["seg", _v(0.6, 0.58), _v(0.6, 0.93), 0.008, ink],
				["box", _v(0.86, 0.6), _v(0.08, 0.33), 0.0, brick],  # clock tower
				["poly", _pts([0.77, 0.27, 0.86, 0.04, 0.95, 0.27]), Color(0.36, 0.38, 0.44)],
				["circle", _v(0.86, 0.38), 0.05, Color(0.97, 0.95, 0.88)],
				["seg", _v(0.86, 0.38), _v(0.86, 0.35), 0.008, ink],
			]
		"village":
			var wood := Color(0.79, 0.54, 0.29)
			var barn := Color(0.82, 0.13, 0.09)
			var wh := Color(0.97, 0.95, 0.9)
			var out := [
				["poly", _pts([0.04, 0.5, 0.5, 0.12, 0.96, 0.5]), Color(0.7, 0.19, 0.12)],  # steep roof
				["box", _v(0.5, 0.7), _v(0.42, 0.23), 0.0, wood],
				["box", _v(0.5, 0.16), _v(0.05, 0.06), 0.0, wood],  # bell house
				["poly", _pts([0.42, 0.11, 0.5, 0.04, 0.58, 0.11]), Color(0.7, 0.19, 0.12)],
				["circle", _v(0.5, 0.18), 0.025, Color(0.95, 0.75, 0.2)],
				["box", _v(0.5, 0.38), _v(0.05, 0.05), 0.0, Color(0.4, 0.25, 0.12)],  # hayloft
			]
			for x in [0.29, 0.71]:
				out.append(["box", _v(x, 0.77), _v(0.15, 0.16), 0.0, barn])
				out.append(["seg", _v(x - 0.13, 0.63), _v(x + 0.13, 0.91), 0.012, wh])
				out.append(["seg", _v(x + 0.13, 0.63), _v(x - 0.13, 0.91), 0.012, wh])
				out.append(["seg", _v(x, 0.62), _v(x, 0.93), 0.008, ink])
			return out
		"modern":
			var panel := Color(0.86, 0.88, 0.91)
			var glass := Color(0.55, 0.76, 0.93)
			var out := [
				["box", _v(0.42, 0.64), _v(0.36, 0.3), 0.0, panel],
				["box", _v(0.42, 0.35), _v(0.38, 0.035), 0.0, Color(0.85, 0.12, 0.09)],  # red roof edge
				["box", _v(0.42, 0.47), _v(0.33, 0.06), 0.0, glass],  # office glass band
				["box", _v(0.88, 0.56), _v(0.06, 0.38), 0.0, Color(0.23, 0.26, 0.32)],  # slim tower
				["box", _v(0.88, 0.3), _v(0.06, 0.02), 0.0, Color(0.85, 0.12, 0.09)],
				["box", _v(0.88, 0.4), _v(0.06, 0.02), 0.0, Color(0.85, 0.12, 0.09)],
				["circle", _v(0.88, 0.15), 0.035, Color(1.0, 0.85, 0.3)],
			]
			for x in [0.25, 0.59]:
				out.append(["box", _v(x, 0.77), _v(0.14, 0.16), 0.0, glass])
				for y in [0.69, 0.77, 0.85]:
					out.append(["box", _v(x, y), _v(0.14, 0.006), 0.0, Color(0.85, 0.9, 0.95)])
			return out
	# Today's: light walls, red band, two roller doors, the hose tower.
	var out := [
		["box", _v(0.42, 0.64), _v(0.36, 0.3), 0.0, Color(0.95, 0.93, 0.88)],
		["box", _v(0.42, 0.4), _v(0.37, 0.06), 0.0, Color(0.85, 0.12, 0.09)],
		["box", _v(0.88, 0.54), _v(0.08, 0.4), 0.0, Color(0.85, 0.12, 0.09)],  # hose tower
		["box", _v(0.88, 0.25), _v(0.04, 0.04), 0.0, Color(0.62, 0.82, 0.96)],
		["circle", _v(0.88, 0.1), 0.035, Color(0.3, 0.5, 1.0)],
	]
	for x in [0.25, 0.59]:
		out.append(["box", _v(x, 0.77), _v(0.14, 0.16), 0.0, Color(0.72, 0.74, 0.78)])
		for y in [0.67, 0.73, 0.79, 0.85]:
			out.append(["box", _v(x, y), _v(0.14, 0.005), 0.0, Color(0.5, 0.52, 0.56)])
	return out


# ---------------------------------------------------------------- vehicles
# Side views drawn on an 80 x 44 grid,
# centred in the square icon with room for the outline: x -> (x + 2) / 84, y -> (y + 20) / 84.

const _INK := Color(0.1, 0.06, 0.12)
const _K := 84.0  # grid units across the icon
const _LINE := 1.1  # inner line half-width, grid units


static func _g(x: float, y: float) -> Vector2:
	return Vector2((x + 2.0) / _K, (y + 20.0) / _K)


## Rounded rect from the grid's x, y, w, h, with an ink frame under it.
static func _rect(x: float, y: float, w: float, h: float, c: Color, framed := true) -> Array:
	var ctr := _g(x + w / 2.0, y + h / 2.0)
	var half := Vector2(w, h) / (2.0 * _K)
	var out: Array = []
	if framed:
		out.append(["box", ctr, half + Vector2.ONE * _LINE / _K, 2.6 / _K, _INK])
	out.append(["box", ctr, half, 1.5 / _K, c])
	return out


## Polygon from grid points; `edge` draws an ink line round it.
static func _gpoly(a: Array, c: Color, edge := false) -> Array:
	var pts := PackedVector2Array()
	for i in range(0, a.size(), 2):
		pts.append(_g(a[i], a[i + 1]))
	var out: Array = [["poly", pts, c]]
	if edge:
		for i in pts.size():
			out.append(["seg", pts[i], pts[(i + 1) % pts.size()], _LINE / _K, _INK])
	return out


static func _gseg(x1: float, y1: float, x2: float, y2: float, half_w: float, c: Color) -> Array:
	return ["seg", _g(x1, y1), _g(x2, y2), half_w / _K, c]


static func _gwheels(xs: Array) -> Array:
	var out: Array = []
	for x in xs:
		out.append(["circle", _g(x, 35), 5.0 / _K, Color(0.16, 0.16, 0.19)])
		out.append(["circle", _g(x, 35), 1.8 / _K, Color(0.6, 0.63, 0.67)])
	return out


static func _vehicle(name: String) -> Array:
	var glass := Color(0.75, 0.9, 1.0)
	var beacon_r := Color(1.0, 0.23, 0.19)
	var beacon_b := Color(0.29, 0.66, 1.0)
	var cream := Color(0.91, 0.88, 0.82)
	var out: Array = []
	match name:
		"engine", "engine_out":
			# Long and low: ladder on the roof, lockers on the side, beacons over the cab.
			var red := Color(0.88, 0.15, 0.11)
			out += [_gseg(14, 10, 16, 14, _LINE, _INK), _gseg(52, 10, 50, 14, _LINE, _INK)]
			out += _gpoly([14, 14, 56, 14, 56, 34, 14, 34], red)
			out += _gpoly([56, 12, 66, 12, 69.5, 13, 72, 16, 77, 25, 77, 34, 56, 34], Color(0.77, 0.12, 0.09))
			out.append(_gseg(56, 12, 56, 34, _LINE, _INK))
			out += _gpoly([60, 15, 66, 15, 68, 15.6, 69, 17, 73, 24, 60, 24], glass, true)
			out += _rect(18, 18, 15, 10, Color(1.0, 0.42, 0.33))
			out += _rect(36, 18, 16, 10, Color(1.0, 0.42, 0.33))
			out += _rect(10, 5, 50, 6, cream)
			for x in [16, 22, 28, 34, 40, 46, 52]:
				out.append(_gseg(x, 5.5, x, 10.5, 0.65, _INK))
			out += _rect(60, 8, 5, 4, beacon_r) + _rect(65, 8, 5, 4, beacon_b)
			out.append(_gseg(14, 31, 77, 31, 0.9, Color(1, 1, 1)))
			out += _gwheels([22, 34, 66])
			if name == "engine":  # blue hose reel on the back
				out.append(["circle", _g(9.5, 23), 8.0 / _K, Color(0.12, 0.17, 0.35)])
				out.append(["ring", _g(9.5, 23), 5.2 / _K, 1.2 / _K, beacon_b])
				out.append(["circle", _g(9.5, 23), 1.9 / _K, cream])
			else:  # crew out with the hose: only the empty bracket
				for w in [[2.2, _INK], [1.0, Color(0.6, 0.63, 0.67)]]:
					out += [_gseg(14, 17, 8, 17, w[0], w[1]), _gseg(8, 17, 8, 29, w[0], w[1]), _gseg(8, 29, 14, 29, w[0], w[1])]
		"engine_gtlf":
			# Big city: tall crew cab, two big shutter lockers, three axles, wide light bar.
			var red := Color(0.88, 0.15, 0.11)
			out += _gpoly([4, 6, 57, 6, 57, 34, 4, 34], red)
			out += _gpoly([57, 2, 75, 2, 77, 4, 78, 30, 78, 34, 57, 34], Color(0.77, 0.12, 0.09))
			out.append(_gseg(57, 2, 57, 34, _LINE, _INK))
			out += _rect(60, 5, 7, 9, glass) + _rect(69, 5, 7, 10, glass)
			out += _rect(7, 9, 22, 18, Color(0.8, 0.83, 0.88)) + _rect(31, 9, 23, 18, Color(0.8, 0.83, 0.88))
			for x in [10, 13, 16, 19, 22, 25, 34, 37, 40, 43, 46, 49, 52]:
				out.append(_gseg(x, 9.5, x, 26.5, 0.4, Color(0.55, 0.58, 0.65)))
			out += _rect(61, -1.5, 14, 3, beacon_b)
			out.append(_gseg(4, 31, 78, 31, 0.9, Color(1, 1, 1)))
			out += _gwheels([14, 26, 68])
		"engine_lf8":
			# 1990s: crew cab with a flat front, roller shutters, orange box along the whole roof, two blue domes.
			var red := Color(0.88, 0.15, 0.11)
			var yellow := Color(1.0, 0.81, 0.23)
			out += _rect(6, 4, 46, 4, Color(1.0, 0.54, 0.12))
			out += _gpoly([4, 9, 52, 9, 52, 34, 4, 34], red)
			out += _gpoly([52, 6, 75, 6, 77, 8, 78, 31, 78, 34, 52, 34], Color(0.77, 0.12, 0.09))
			out.append(_gseg(52, 6, 52, 34, _LINE, _INK))
			out += _rect(7, 12, 20, 15, Color(0.8, 0.83, 0.88)) + _rect(29, 12, 20, 15, Color(0.8, 0.83, 0.88))
			out.append(_gseg(7, 18, 49, 18, 1.0, yellow))
			out += _rect(55, 9, 6, 8, glass) + _rect(63, 9, 6, 8, glass) + _rect(71, 9, 6, 9, glass)
			out += _rect(55, 3, 4, 3, beacon_b) + _rect(72, 3, 4, 3, beacon_b)
			out.append(_gseg(52, 21, 78, 21, 1.0, yellow))
			out.append(_gseg(4, 31, 78, 31, 0.9, Color(1, 1, 1)))
			out += _gwheels([16, 66])
		"engine_lf16":
			# Oldtimer: closed body, round-nose bonnet, wooden ladder on the roof, one blue dome.
			var red := Color(0.85, 0.14, 0.1)
			out += _rect(8, 7, 38, 3, Color(0.79, 0.64, 0.42))
			for x in [12, 17, 22, 27, 32, 37, 42]:
				out.append(_gseg(x, 7.5, x, 9.5, 0.5, Color(0.54, 0.42, 0.23)))
			out += _gpoly([4, 13, 6, 11, 48, 11, 48, 34, 4, 34], red)
			out += _gpoly([48, 8, 58, 8, 60, 10, 60, 20, 70, 20, 75, 22, 77, 26, 77, 34, 48, 34], red)
			out.append(_gseg(48, 11, 48, 34, _LINE, _INK))
			out += _rect(50, 11, 8, 7, glass)
			out.append(["circle", _g(53, 5), 2.2 / _K, beacon_b])
			out.append(_gseg(4, 22, 77, 22, 0.8, Color(0.91, 0.78, 0.44)))
			out.append(["circle", _g(76, 27), 1.6 / _K, Color(1.0, 0.95, 0.7)])
			out += _gwheels([16, 66])
		"engine_horse":
			# Horse carriage: a brown horse in front, a red carriage with spoked wheels, a brass dome and a bell.
			var coat := Color(0.5, 0.28, 0.14)
			var dark := Color(0.2, 0.12, 0.08)
			var brass := Color(0.95, 0.72, 0.25)
			out.append(_gseg(36, 24, 56, 22, 0.9, dark))
			for leg in [[52, 24, 49, 35], [55, 24, 57, 35], [66, 24, 64, 35], [68, 24, 73, 33]]:
				out.append(_gseg(leg[0], leg[1], leg[2], leg[3], 1.5, coat))
			out.append(_gseg(50, 17, 45, 26, 1.4, dark))
			out.append(_gseg(53, 19, 67, 19, 5.2, coat))
			out.append(_gseg(68, 17, 73, 6, 3.0, coat))
			out.append(_gseg(73, 5, 79, 9, 2.4, coat))
			out.append(_gseg(66, 13, 70, 3, 1.3, dark))
			out += _gpoly([4, 14, 28, 14, 28, 24, 4, 24], Color(0.88, 0.15, 0.11))
			out += _gpoly([28, 8, 38, 8, 40, 24, 28, 24], Color(0.77, 0.12, 0.09))
			out.append(_gseg(5, 21, 38, 21, 0.8, brass))
			out.append(["circle", _g(15, 11), 4.6 / _K, brass])
			out.append(_gseg(6, 5, 25, 9, 1.0, cream))
			for w in [[11, 27, 7.5], [33, 28, 6.0]]:
				out.append(["ring", _g(w[0], w[1]), float(w[2]) / _K, 1.1 / _K, dark])
				for k in 4:
					var v := Vector2.from_angle(k * PI / 4.0) * float(w[2])
					out.append(_gseg(w[0] - v.x, w[1] - v.y, w[0] + v.x, w[1] + v.y, 0.55, brass))
				out.append(["circle", _g(w[0], w[1]), 1.6 / _K, dark])
		"ladder":
			# Ladder truck (DLK): long red body with grey lockers, crew cab, tandem axle, the ladder raised
			# from the turntable at the back with the basket on its tip, blue light bar over the cab.
			var red := Color(0.88, 0.15, 0.11)
			var yellow := Color(1.0, 0.81, 0.23)
			var rail := Color(0.91, 0.88, 0.82)
			for lw in [[2.6, _INK], [1.5, rail]]:
				out += [_gseg(17, 9, 61, -11, lw[0], lw[1])]
			for k in 6:
				var rx := 23.0 + k * 6.6
				var ry := 6.0 - k * 3.0
				out.append(_gseg(rx - 1.5, ry - 0.5, rx + 1.5, ry + 2.5, 0.55, _INK))
			out += _rect(60, -17, 9, 7, red)
			out += _rect(60, -13, 9, 2, yellow)
			out += [_gseg(61, -17, 61, -21, 0.6, _INK), _gseg(68, -17, 68, -21, 0.6, _INK), _gseg(61, -20.5, 68, -20.5, 0.7, rail)]
			out += _gpoly([4, 14, 56, 14, 56, 34, 4, 34], red)
			out += _gpoly([56, 11, 66, 11, 69, 12, 72, 15, 77, 25, 78, 34, 56, 34], Color(0.77, 0.12, 0.09))
			out.append(_gseg(56, 11, 56, 34, _LINE, _INK))
			out += _gpoly([59, 14, 66, 14, 68, 15, 72, 22, 59, 22], glass, true)
			for x in [7, 19, 31, 43]:
				out += _rect(x, 18, 10, 11, Color(0.8, 0.83, 0.88))
			out += _rect(9, 10, 14, 4, Color(0.2, 0.2, 0.25))
			out += _rect(60, 8, 11, 3, beacon_b)
			out.append(_gseg(4, 31, 78, 31, 0.9, yellow))
			out += _gwheels([14, 26, 68])
		"carrier":
			# Tall red crew truck: rescue board on the roof, yellow helmets of the driver and crew.
			var yellow := Color(1.0, 0.81, 0.23)
			out += _rect(12, 3, 30, 4, Color(1.0, 0.69, 0.0))
			out += _gpoly([5, 7, 58, 7, 62, 8, 65, 9.6, 67, 12, 76, 23, 76, 34, 5, 34], Color(0.88, 0.15, 0.11))
			out += _gpoly([5, 7, 58, 7, 61.5, 8, 64, 10, 5, 10], Color(1.0, 0.97, 0.93))
			out.append(_gseg(5, 10, 64, 10, _LINE, _INK))
			out += _gpoly([60, 12, 63, 12.6, 65, 15, 71, 22, 60, 22], glass, true)
			for x in [9, 22, 35]:
				out += _rect(x, 12, 10, 9, glass)
			out += _rect(48, 12, 9, 9, glass)
			for x in [40, 52.5]:  # the driver (first window) and one of the two crew, like the 3D truck
				out.append(["circle", _g(x, 18), 3.3 / _K, _INK])
				out.append(["circle", _g(x, 18), 2.8 / _K, yellow])
			out += _rect(53, 2, 6, 4.5, beacon_r) + _rect(59, 2, 6, 4.5, beacon_b)
			out += _rect(70, 30, 8, 4, cream)
			out.append(_gseg(5, 25.5, 76, 25.5, 1.3, yellow))
			out.append(_gseg(5, 29, 70, 29, 0.8, Color(1, 1, 1)))
			out += [_gseg(6, 13, 9, 10, 0.9, yellow), _gseg(6, 18, 9, 15, 0.9, yellow)]
			out += _gwheels([17, 63])
		"carrier_4x4":
			# Off-road: raised body on big tyres, roof rack with the board, snorkel, winch bumper.
			var red := Color(0.88, 0.15, 0.11)
			var yellow := Color(1.0, 0.81, 0.23)
			out += _rect(10, 1, 40, 3, Color(1.0, 0.69, 0.0))
			out += _rect(8, 4, 44, 2, Color(0.4, 0.42, 0.48))
			out += _gpoly([5, 6, 52, 6, 52, 8, 56, 8, 58, 9, 61, 13, 74, 23, 74, 31, 5, 31], red)
			out += _gpoly([60, 11, 62, 12, 71, 22, 60, 22], glass, true)
			for x in [8, 20, 32]:
				out += _rect(x, 11, 10, 9, glass)
			out += _rect(44, 11, 7, 9, glass)
			for x in [47.5]:
				out.append(["circle", _g(x, 17), 3.0 / _K, _INK])
				out.append(["circle", _g(x, 17), 2.5 / _K, yellow])
			out += _rect(54, 3, 4, 4, beacon_r) + _rect(58, 3, 4, 4, beacon_b)
			out.append(_gseg(5, 25, 74, 25, 1.2, yellow))
			out += _rect(72, 27, 8, 4, Color(0.25, 0.27, 0.32))
			out.append(_gseg(76, 3, 76, 24, 1.1, Color(0.25, 0.27, 0.32)))
			for x in [18, 62]:  # big tyres
				out.append(["circle", _g(x, 33), 7.2 / _K, Color(0.16, 0.16, 0.19)])
				out.append(["circle", _g(x, 33), 2.6 / _K, Color(0.6, 0.63, 0.67)])
		"carrier_mzf":
			# Pickup: double cab and a covered back with two shutter lockers, blue lights on the cab roof.
			var red := Color(0.88, 0.15, 0.11)
			var yellow := Color(1.0, 0.81, 0.23)
			out += _gpoly([5, 10, 44, 10, 56, 10, 62, 20, 78, 21, 78, 34, 5, 34], red)
			out += _rect(5, 8, 36, 3, Color(1, 1, 1))
			for x in [8, 25]:
				out += _rect(x, 13, 15, 14, Color(0.8, 0.83, 0.88))
				for y in [17, 21, 25]:
					out.append(_gseg(x + 1, y, x + 14, y, 0.4, Color(0.55, 0.58, 0.65)))
			out += _gpoly([46, 12, 52, 12, 58, 19, 46, 19], glass, true)
			out.append(["circle", _g(48.5, 16.5), 2.7 / _K, _INK])
			out.append(["circle", _g(48.5, 16.5), 2.3 / _K, yellow])
			out += _rect(45, 5, 5, 4.5, beacon_r) + _rect(50, 5, 5, 4.5, beacon_b)
			out.append(_gseg(5, 29, 78, 29, 1.2, yellow))
			out += _rect(74, 28, 5, 4, cream)
			out += _gwheels([17, 63])
		"carrier_mtf":
			# Oldtimer bus: white top over a red body, rounded roof, round headlamp, one blue dome.
			var red := Color(0.88, 0.15, 0.11)
			var yellow := Color(1.0, 0.81, 0.23)
			out += _gpoly([5, 21, 5, 10, 8, 7, 58, 7, 63, 10, 66, 14, 66, 21], Color(1.0, 0.97, 0.93))
			out += _gpoly([5, 21, 66, 21, 66, 18, 74, 22, 77, 26, 77, 34, 5, 34], red)
			out.append(_gseg(5, 21, 66, 21, _LINE, _INK))
			for x in [8, 18, 28, 38, 48]:
				out += _rect(x, 11, 8, 7, glass)
			out += _rect(57, 10.5, 6, 7.5, glass)
			out.append(["circle", _g(47, 14.5), 2.6 / _K, _INK])
			out.append(["circle", _g(47, 14.5), 2.2 / _K, yellow])
			out.append(["circle", _g(60.5, 4.5), 3.2 / _K, beacon_b])
			out.append(_gseg(5, 27, 77, 27, 0.9, Color(1, 1, 1)))
			out.append(["circle", _g(72, 26), 3.0 / _K, Color(1.0, 0.95, 0.7)])
			out += _rect(70, 30, 9, 3.5, cream)
			out += _gwheels([18, 58])
		"ambulance":
			# The city's: white box with a red band and cross, beacons on top.
			var red := Color(0.88, 0.15, 0.11)
			out += _gpoly([5, 8, 52, 8, 52, 34, 5, 34], Color(1, 1, 1))
			out += _gpoly([52, 14, 64, 14, 67.5, 15, 70, 18, 77, 26, 77, 34, 52, 34], Color(0.95, 0.95, 0.95))
			out.append(_gseg(52, 14, 52, 34, _LINE, _INK))
			out += _gpoly([56, 17, 64, 17, 66, 17.6, 67, 19, 71, 25, 56, 25], glass, true)
			out.append(["box", _g(41, 26), Vector2(36, 2) / _K, 0.0, red])
			out.append(["box", _g(28, 17), Vector2(2, 5) / _K, 0.0, red])
			out.append(["box", _g(28, 17), Vector2(5, 2) / _K, 0.0, red])
			out += _rect(40, 3, 6, 5, beacon_r) + _rect(46, 3, 6, 5, beacon_b)
			out += _gwheels([17, 64])
		"tow_truck":
			# The city's: yellow cab, flat bed and a crane boom with a hook.
			var amber := Color(1.0, 0.69, 0.0)
			out += _rect(4, 24, 46, 8, Color(0.35, 0.35, 0.4))
			out += _gpoly([14, 24, 30, 6, 36, 8, 22, 24], amber, true)
			out += _gpoly([50, 12, 64, 12, 67.5, 13, 70, 16, 77, 25, 77, 34, 50, 34], Color(1.0, 0.81, 0.23))
			out.append(_gseg(50, 12, 50, 34, _LINE, _INK))
			out += _gpoly([54, 15, 64, 15, 66, 15.6, 67, 17, 71, 24, 54, 24], glass, true)
			out += _rect(56, 8, 9, 4, amber)
			out.append(_gseg(32, 7, 32, 16, 0.8, _INK))
			var hook := [32, 16, 29.5, 16.8, 29, 20, 31, 21.5, 33, 20]
			for i in range(0, hook.size() - 2, 2):
				out.append(_gseg(hook[i], hook[i + 1], hook[i + 2], hook[i + 3], 1.0, _INK))
			out += _gwheels([16, 64])
	return out


static func _shapes(name: String) -> Array:
	var white := Color(0.96, 0.96, 0.96)
	var glass := Color(0.62, 0.82, 0.96)
	var red := Color(0.85, 0.1, 0.08)
	if name.begins_with("u_"):
		return _uniform(name.trim_prefix("u_"))
	if name.begins_with("s_"):
		return _station(name.trim_prefix("s_"))
	match name:
		"flag_de":  # language picker: black, red, gold stripes
			return [
				["box", _v(0.5, 0.31), _v(0.42, 0.095), 0.0, Color(0.1, 0.1, 0.1)],
				["box", _v(0.5, 0.5), _v(0.42, 0.095), 0.0, Color(0.87, 0.0, 0.0)],
				["box", _v(0.5, 0.69), _v(0.42, 0.095), 0.0, Color(1.0, 0.81, 0.0)],
			]
		"flag_en":  # language picker: the Union Jack
			var navy := Color(0.0, 0.14, 0.49)
			var cross := Color(0.78, 0.06, 0.18)
			return [
				["box", _v(0.5, 0.5), _v(0.42, 0.28), 0.0, navy],
				["poly", _diag_band(0.1, false), white], ["poly", _diag_band(0.1, true), white],
				["poly", _diag_band(0.035, false), cross], ["poly", _diag_band(0.035, true), cross],
				["box", _v(0.5, 0.5), _v(0.42, 0.075), 0.0, white], ["box", _v(0.5, 0.5), _v(0.085, 0.28), 0.0, white],
				["box", _v(0.5, 0.5), _v(0.42, 0.045), 0.0, cross], ["box", _v(0.5, 0.5), _v(0.05, 0.28), 0.0, cross],
			]
		"looks":  # a firefighter beside a little station (Looks page)
			var out := _station("today")
			for sh in out:
				_shrink(sh, Vector2(0.66, 0.66), Vector2(0.15, 0.12))
			var fig := _uniform("black")
			for sh in fig:
				_shrink(sh, Vector2(0.6, 0.6), Vector2(-0.25, 0.15))
			return out + fig
		"water":
			var blue: Color = D.AGENT_COLORS[0]
			return [
				["poly", _pts([0.5, 0.06, 0.25, 0.56, 0.75, 0.56]), blue],
				["circle", _v(0.5, 0.64), 0.25, blue],
				["seg", _v(0.37, 0.58), _v(0.4, 0.74), 0.04, Color(1, 1, 1, 0.85)],
			]
		"foam":
			var cream := Color(0.97, 0.97, 0.9)
			var rim := Color(0.55, 0.72, 0.9)
			return [
				["circle", _v(0.32, 0.64), 0.21, cream], ["ring", _v(0.32, 0.64), 0.17, 0.014, rim],
				["circle", _v(0.68, 0.62), 0.22, cream], ["ring", _v(0.68, 0.62), 0.18, 0.014, rim],
				["circle", _v(0.5, 0.32), 0.21, cream], ["ring", _v(0.5, 0.32), 0.17, 0.014, rim],
				["circle", _v(0.26, 0.57), 0.05, Color(1, 1, 1)],
				["circle", _v(0.44, 0.25), 0.05, Color(1, 1, 1)],
				["circle", _v(0.62, 0.55), 0.05, Color(1, 1, 1)],
			]
		"co2":
			var body: Color = D.AGENT_COLORS[2]
			var ice := Color(0.85, 0.96, 1.0)
			var out := [
				["seg", _v(0.56, 0.22), _v(0.74, 0.15), 0.035, Color(0.15, 0.15, 0.17)],
				["poly", _pts([0.7, 0.12, 0.86, 0.07, 0.88, 0.25]), Color(0.15, 0.15, 0.17)],
				["box", _v(0.46, 0.6), _v(0.19, 0.32), 0.08, body],
				["box", _v(0.46, 0.24), _v(0.08, 0.05), 0.02, Color(0.25, 0.25, 0.28)],
			]
			for k in 3:
				var d := Vector2.from_angle(k * PI / 3.0) * 0.12
				out.append(["seg", _v(0.46, 0.62) - d, _v(0.46, 0.62) + d, 0.025, ice])
			return out
		"fire_normal":
			return _flame(_v(0.5, 0.66), 0.27, Color(1.0, 0.45, 0.08), Color(1.0, 0.88, 0.25))
		"fire_oil":
			var smoke := Color(0.2, 0.2, 0.22)
			return [
				["circle", _v(0.3, 0.27), 0.16, smoke], ["circle", _v(0.52, 0.18), 0.17, smoke],
				["circle", _v(0.72, 0.28), 0.15, smoke], ["box", _v(0.5, 0.33), _v(0.3, 0.08), 0.06, smoke],
			] + _flame(_v(0.5, 0.74), 0.2, Color(1.0, 0.45, 0.08), Color(1.0, 0.88, 0.25))
		"fire_electric":
			var spark := Color(0.45, 0.85, 1.0)
			return [
				["poly", _pts([0.6, 0.04, 0.24, 0.56, 0.47, 0.56, 0.36, 0.96, 0.78, 0.4, 0.55, 0.4, 0.7, 0.04]), Color(1.0, 0.9, 0.2)],
				["circle", _v(0.2, 0.28), 0.05, spark], ["circle", _v(0.84, 0.7), 0.05, spark],
				["circle", _v(0.86, 0.16), 0.035, spark], ["circle", _v(0.18, 0.78), 0.035, spark],
			]
		"engine", "engine_out", "carrier", "ambulance", "tow_truck", "engine_gtlf", "engine_lf8", "engine_lf16", "engine_horse", \
		"carrier_4x4", "carrier_mzf", "carrier_mtf", "ladder":
			return _vehicle(name)
		"deck_gun", "no_deck_gun":  # a deck gun on its base, spraying (off: grey, crossed out)
			var on := name == "deck_gun"
			var out := [
				["box", _v(0.36, 0.78), _v(0.24, 0.1), 0.03, Color(0.75, 0.77, 0.8)],
				["seg", _v(0.36, 0.68), _v(0.74, 0.32), 0.07, Color(0.88, 0.15, 0.11) if on else Color(0.55, 0.57, 0.62)],
			]
			if on:
				out += [["circle", _v(0.86, 0.2), 0.05, Color(0.3, 0.6, 1.0)], ["circle", _v(0.94, 0.32), 0.035, Color(0.3, 0.6, 1.0)]]
			else:
				out.append(["seg", _v(0.14, 0.14), _v(0.86, 0.86), 0.05, Color(0.85, 0.15, 0.1)])
			return out
		"big_tank":  # a big blue water tank with a drop on it
			return [
				["box", _v(0.5, 0.6), _v(0.42, 0.28), 0.1, Color(0.2, 0.5, 0.95)],
				["box", _v(0.5, 0.42), _v(0.34, 0.03), 0.0, Color(0.7, 0.85, 1.0)],
				["box", _v(0.5, 0.24), _v(0.08, 0.08), 0.02, Color(0.75, 0.77, 0.8)],
			] + _flame(_v(0.5, 0.7), 0.09, Color(1, 1, 1), Color(1, 1, 1))
		"hand_pump":  # a pump beam with a handle at each end over a red tub, a drop under it
			return [
				["box", _v(0.5, 0.74), _v(0.26, 0.16), 0.05, Color(0.88, 0.15, 0.11)],
				["seg", _v(0.5, 0.58), _v(0.5, 0.36), 0.045, Color(0.95, 0.72, 0.25)],
				["seg", _v(0.12, 0.46), _v(0.88, 0.24), 0.05, Color(0.55, 0.57, 0.62)],
				["circle", _v(0.12, 0.46), 0.075, Color(0.79, 0.54, 0.29)],
				["circle", _v(0.88, 0.24), 0.075, Color(0.79, 0.54, 0.29)],
			] + _flame(_v(0.5, 0.78), 0.09, Color(0.5, 0.8, 1.0), Color(0.8, 0.93, 1.0))
		"two_crews":  # two firefighters side by side
			var out := []
			for sh in _uniform("black"):
				var a: Array = sh.duplicate(true)
				_shrink(a, Vector2(0.62, 0.62), Vector2(-0.19, 0.12))
				out.append(a)
			for sh in _uniform("black"):
				var a: Array = sh.duplicate(true)
				_shrink(a, Vector2(0.62, 0.62), Vector2(0.19, 0.12))
				out.append(a)
			return out
		"reach":  # the ladder truck's reach: five rising bars, one per storey
			var out := []
			for k in 5:
				var hgt := 0.16 + 0.15 * k
				var c := Color(1.0, 0.8, 0.14).lerp(Color(1.0, 0.45, 0.1), k / 4.0)
				out.append(["box", _v(0.14 + 0.18 * k, 0.86 - hgt / 2.0), _v(0.065, hgt / 2.0), 0.02, c])
			return out
		"mode_rescue":  # ladder truck rescue mode: a firefighter in the red basket
			var rail := Color(0.82, 0.84, 0.88)
			var out: Array = [
				["circle", _v(0.5, 0.2), 0.11, Color(1.0, 0.84, 0.66)],
				["box", _v(0.5, 0.15), _v(0.13, 0.05), 0.04, Color(1.0, 0.8, 0.14)],  # helmet
				["box", _v(0.5, 0.44), _v(0.14, 0.15), 0.06, Color(0.16, 0.2, 0.36)],
			]
			for x in [0.2, 0.35, 0.5, 0.65, 0.8]:
				out.append(["seg", _v(x, 0.42), _v(x, 0.62), 0.025, rail])
			out.append(["seg", _v(0.16, 0.42), _v(0.84, 0.42), 0.03, rail])
			out.append(["box", _v(0.5, 0.72), _v(0.36, 0.11), 0.03, Color(0.85, 0.15, 0.1)])
			out.append(["box", _v(0.5, 0.71), _v(0.36, 0.025), 0.0, Color(1.0, 0.8, 0.14)])
			out.append(["box", _v(0.5, 0.86), _v(0.3, 0.04), 0.02, Color(0.15, 0.15, 0.18)])
			return out
		"mode_attack":  # ladder truck attack mode: a flame between two water drops
			var blue: Color = D.AGENT_COLORS[0]
			var out: Array = _flame(_v(0.5, 0.66), 0.2, Color(0.95, 0.35, 0.08), Color(1.0, 0.8, 0.2))
			for x in [0.17, 0.83]:
				out.append(["poly", _pts([x, 0.3, x - 0.1, 0.52, x + 0.1, 0.52]), blue])
				out.append(["circle", _v(x, 0.56), 0.1, blue])
			return out
		"ladder_legs":  # ladder truck legs (Normal+): the red truck with two jack legs down on yellow pads
			var body_red := Color(0.88, 0.15, 0.11)
			var leg_steel := Color(0.75, 0.77, 0.8)
			var pad_yellow := Color(1.0, 0.8, 0.14)
			var out: Array = [
				["box", _v(0.46, 0.4), _v(0.34, 0.13), 0.04, body_red],
				["box", _v(0.85, 0.44), _v(0.08, 0.09), 0.03, body_red],  # cab
				["box", _v(0.86, 0.39), _v(0.04, 0.035), 0.01, Color(0.75, 0.88, 1.0)],
				["box", _v(0.46, 0.25), _v(0.32, 0.03), 0.01, Color(0.93, 0.9, 0.84)],  # ladder on the roof
				["circle", _v(0.3, 0.56), 0.07, Color(0.15, 0.15, 0.18)],
				["circle", _v(0.78, 0.56), 0.07, Color(0.15, 0.15, 0.18)],
			]
			for leg in [[0.18, 0.06], [0.7, 0.9]]:
				out.append(["seg", _v(leg[0], 0.5), _v(leg[1], 0.8), 0.05, leg_steel])
				out.append(["box", _v(leg[1], 0.84), _v(0.08, 0.035), 0.01, pad_yellow])
			out.append(["seg", _v(0.46, 0.62), _v(0.46, 0.9), 0.05, pad_yellow])  # arrow: legs go down
			out.append(["poly", _pts([0.36, 0.8, 0.56, 0.8, 0.46, 0.96]), pad_yellow])
			return out
		"ladder_board":  # ladder truck crew boards (Normal+): a firefighter, an arrow up into the red basket
			var basket_rail := Color(0.82, 0.84, 0.88)
			var arrow_yellow := Color(1.0, 0.8, 0.14)
			var out: Array = [
				["circle", _v(0.25, 0.5), 0.09, Color(1.0, 0.84, 0.66)],
				["box", _v(0.25, 0.45), _v(0.11, 0.04), 0.03, arrow_yellow],  # helmet
				["box", _v(0.25, 0.73), _v(0.12, 0.15), 0.05, Color(0.16, 0.2, 0.36)],
			]
			for x in [0.56, 0.7, 0.84]:
				out.append(["seg", _v(x, 0.14), _v(x, 0.3), 0.025, basket_rail])
			out.append(["seg", _v(0.52, 0.14), _v(0.88, 0.14), 0.03, basket_rail])
			out.append(["box", _v(0.7, 0.34), _v(0.2, 0.08), 0.03, Color(0.85, 0.15, 0.1)])
			out.append(["seg", _v(0.4, 0.66), _v(0.6, 0.5), 0.05, arrow_yellow])
			out.append(["poly", _pts([0.52, 0.42, 0.7, 0.44, 0.62, 0.6]), arrow_yellow])
			return out
		"pipe", "pipe_dry":  # the ladder truck's water: a pipe with a drop, lit blue or grey and dripping
			var on: bool = name == "pipe"
			var body: Color = D.AGENT_COLORS[0] if on else Color(0.6, 0.62, 0.67)
			var out: Array = [
				["box", _v(0.5, 0.62), _v(0.36, 0.09), 0.03, body],
				["box", _v(0.14, 0.62), _v(0.05, 0.15), 0.02, Color(0.82, 0.84, 0.88)],
				["box", _v(0.86, 0.62), _v(0.05, 0.15), 0.02, Color(0.82, 0.84, 0.88)],
			]
			if on:
				out.append(["poly", _pts([0.5, 0.1, 0.38, 0.34, 0.62, 0.34]), body])
				out.append(["circle", _v(0.5, 0.38), 0.12, body])
				for x in [0.34, 0.5, 0.66]:
					out.append(["seg", _v(x - 0.04, 0.58), _v(x + 0.04, 0.62), 0.02, Color(1, 1, 1, 0.9)])
					out.append(["seg", _v(x - 0.04, 0.66), _v(x + 0.04, 0.62), 0.02, Color(1, 1, 1, 0.9)])
			else:
				out.append(["circle", _v(0.5, 0.88), 0.06, Color(0.25, 0.55, 0.95)])
				out.append(["seg", _v(0.2, 0.22), _v(0.8, 0.42), 0.04, Color(0.85, 0.15, 0.1)])
			return out
		"no_tank":  # no onboard water: a grey tank, crossed out
			return [
				["box", _v(0.5, 0.58), _v(0.4, 0.26), 0.1, Color(0.55, 0.57, 0.62)],
				["box", _v(0.5, 0.4), _v(0.32, 0.03), 0.0, Color(0.78, 0.8, 0.84)],
				["seg", _v(0.14, 0.14), _v(0.86, 0.86), 0.05, Color(0.85, 0.15, 0.1)],
			]
		"st_ready", "st_nocrew", "st_drive", "st_back", "st_spray", "st_rescue":
			var disc: Color = {"st_ready": Color(0.22, 0.7, 0.29), "st_nocrew": Color(0.5, 0.53, 0.6),
				"st_drive": Color(0.88, 0.48, 0.07), "st_back": Color(0.18, 0.49, 0.88),
				"st_spray": Color(0.12, 0.44, 0.82), "st_rescue": red}[name]
			var out: Array = [["circle", _v(0.5, 0.5), 0.42, disc]]
			match name:
				"st_ready":  # tick
					out += _polyline([0.3, 0.52, 0.44, 0.66, 0.71, 0.36], 0.065, white)
				"st_nocrew":  # empty seat: a person outline, crossed out
					out += [["ring", _v(0.5, 0.36), 0.1, 0.035, white], ["seg", _v(0.33, 0.7), _v(0.67, 0.7), 0.05, white],
						["seg", _v(0.28, 0.76), _v(0.72, 0.26), 0.05, Color(1, 0.75, 0.7)]]
				"st_drive":  # arrow ahead
					out += [["seg", _v(0.28, 0.5), _v(0.68, 0.5), 0.06, white]] + _polyline([0.52, 0.32, 0.7, 0.5, 0.52, 0.68], 0.06, white)
				"st_back":  # arrow home (back)
					out += [["seg", _v(0.32, 0.5), _v(0.72, 0.5), 0.06, white]] + _polyline([0.48, 0.32, 0.3, 0.5, 0.48, 0.68], 0.06, white)
				"st_spray":  # water drop
					out += [["poly", _pts([0.5, 0.2, 0.33, 0.52, 0.67, 0.52]), Color(0.75, 0.9, 1.0)],
						["circle", _v(0.5, 0.57), 0.17, Color(0.75, 0.9, 1.0)]]
				"st_rescue":  # white cross
					out += [["box", _v(0.5, 0.5), _v(0.07, 0.22), 0.0, white], ["box", _v(0.5, 0.5), _v(0.22, 0.07), 0.0, white]]
			return out
		"rescue":
			return [
				["seg", _v(0.2, 0.68), _v(0.2, 0.84), 0.022, Color(0.55, 0.56, 0.6)],
				["seg", _v(0.8, 0.68), _v(0.8, 0.84), 0.022, Color(0.55, 0.56, 0.6)],
				["box", _v(0.5, 0.67), _v(0.42, 0.035), 0.01, white],
				["circle", _v(0.2, 0.52), 0.09, Color(0.9, 0.7, 0.55)],
				["seg", _v(0.34, 0.56), _v(0.82, 0.56), 0.08, Color(0.3, 0.5, 0.9)],
				["circle", _v(0.64, 0.24), 0.19, white],
				["box", _v(0.64, 0.24), _v(0.13, 0.045), 0.0, red],
				["box", _v(0.64, 0.24), _v(0.045, 0.13), 0.0, red],
			]
		"do_walk":  # a firefighter striding ahead, with speed lines behind
			var navy := Color(0.16, 0.2, 0.36)
			return [
				["seg", _v(0.08, 0.38), _v(0.24, 0.38), 0.025, white],
				["seg", _v(0.04, 0.52), _v(0.22, 0.52), 0.025, white],
				["seg", _v(0.1, 0.66), _v(0.24, 0.66), 0.025, white],
				["seg", _v(0.5, 0.58), _v(0.32, 0.88), 0.06, Color(0.12, 0.12, 0.16)],
				["seg", _v(0.5, 0.58), _v(0.7, 0.86), 0.06, Color(0.12, 0.12, 0.16)],
				["seg", _v(0.54, 0.34), _v(0.36, 0.52), 0.045, navy],
				["seg", _v(0.54, 0.34), _v(0.74, 0.5), 0.045, navy],
				["seg", _v(0.54, 0.32), _v(0.5, 0.58), 0.1, navy],
				["box", _v(0.52, 0.5), _v(0.11, 0.02), 0.0, Color(1.0, 0.85, 0.2)],
				["circle", _v(0.56, 0.17), 0.1, Color(1.0, 0.84, 0.66)],
				["box", _v(0.56, 0.1), _v(0.12, 0.045), 0.03, red],
			]
		"do_carry":  # two rescuers carrying a person on a stretcher
			var navy := Color(0.16, 0.2, 0.36)
			var skin := Color(1.0, 0.84, 0.66)
			var out: Array = []
			for x in [0.12, 0.88]:
				out += [
					["seg", _v(x, 0.62), _v(x - 0.06, 0.9), 0.045, Color(0.12, 0.12, 0.16)],
					["seg", _v(x, 0.62), _v(x + 0.06, 0.9), 0.045, Color(0.12, 0.12, 0.16)],
					["seg", _v(x, 0.34), _v(x, 0.62), 0.07, navy],
					["seg", _v(x, 0.38), _v(x + (0.1 if x < 0.5 else -0.1), 0.54), 0.035, navy],
					["circle", _v(x, 0.2), 0.08, skin],
					["box", _v(x, 0.14), _v(0.09, 0.035), 0.025, red],
				]
			out += [
				["seg", _v(0.18, 0.56), _v(0.82, 0.56), 0.03, Color(0.55, 0.56, 0.6)],
				["box", _v(0.5, 0.52), _v(0.3, 0.035), 0.01, white],
				["circle", _v(0.3, 0.42), 0.07, skin],
				["box", _v(0.56, 0.44), _v(0.2, 0.06), 0.04, Color(0.3, 0.5, 0.9)],
				["box", _v(0.58, 0.44), _v(0.05, 0.015), 0.0, white],
				["box", _v(0.58, 0.44), _v(0.015, 0.045), 0.0, white],
			]
			return out
		"do_cut":  # the rescue cutter: two open steel jaws on a yellow hydraulic tool
			var steel := Color(0.75, 0.77, 0.8)
			return [
				["poly", _pts([0.47, 0.47, 0.1, 0.32, 0.12, 0.24, 0.54, 0.43]), steel],
				["poly", _pts([0.47, 0.47, 0.32, 0.1, 0.24, 0.12, 0.43, 0.54]), steel],
				["seg", _v(0.5, 0.5), _v(0.78, 0.78), 0.1, Color(1.0, 0.78, 0.1)],
				["seg", _v(0.74, 0.74), _v(0.9, 0.9), 0.08, Color(0.12, 0.12, 0.14)],
				["circle", _v(0.48, 0.48), 0.08, Color(0.3, 0.3, 0.34)],
				["circle", _v(0.48, 0.48), 0.03, white],
			]
		"do_saw":  # an orange chainsaw, its bar raised to the top right, sawdust flying off the tip
			var steel := Color(0.75, 0.77, 0.8)
			var dust := Color(0.86, 0.7, 0.47)
			return [
				["seg", _v(0.42, 0.5), _v(0.8, 0.2), 0.075, steel],
				["seg", _v(0.46, 0.47), _v(0.78, 0.22), 0.02, Color(0.4, 0.4, 0.44)],
				["seg", _v(0.12, 0.5), _v(0.34, 0.34), 0.035, Color(0.12, 0.12, 0.14)],
				["box", _v(0.3, 0.6), _v(0.2, 0.14), 0.05, Color(1.0, 0.45, 0.05)],
				["box", _v(0.3, 0.56), _v(0.1, 0.03), 0.0, white],
				["seg", _v(0.08, 0.64), _v(0.12, 0.8), 0.035, Color(0.12, 0.12, 0.14)],
				["circle", _v(0.9, 0.12), 0.035, dust],
				["circle", _v(0.94, 0.26), 0.03, dust],
				["circle", _v(0.8, 0.06), 0.025, dust],
			]
		"attack":
			var spray: Color = D.AGENT_COLORS[0]
			return [
				["poly", _pts([0.58, 0.4, 0.74, 0.1, 0.9, 0.25, 0.62, 0.44]), spray],
				["circle", _v(0.86, 0.43), 0.035, spray], ["circle", _v(0.58, 0.13), 0.035, spray],
				["seg", _v(0.12, 0.88), _v(0.36, 0.64), 0.065, Color(0.7, 0.12, 0.08)],
				["seg", _v(0.36, 0.64), _v(0.53, 0.47), 0.075, Color(0.75, 0.76, 0.8)],
				["seg", _v(0.53, 0.47), _v(0.6, 0.4), 0.05, Color(0.25, 0.25, 0.28)],
			]
		"badge":
			# Fire service cross: red with a gold rim, a gold disc and a flame in the middle.
			var star: Array = []
			for k in 4:
				var a := k * PI / 2.0 - PI / 2.0
				var d := Vector2(cos(a), sin(a))
				var n := Vector2(-d.y, d.x)
				star.append(["poly", PackedVector2Array([_v(0.5, 0.5) + n * 0.13, _v(0.5, 0.5) + d * 0.47 + n * 0.25,
					_v(0.5, 0.5) + d * 0.38, _v(0.5, 0.5) + d * 0.47 - n * 0.25, _v(0.5, 0.5) - n * 0.13]), Color(1.0, 0.82, 0.25)])
			var inner: Array = []
			for k in 4:
				var a := k * PI / 2.0 - PI / 2.0
				var d := Vector2(cos(a), sin(a))
				var n := Vector2(-d.y, d.x)
				inner.append(["poly", PackedVector2Array([_v(0.5, 0.5) + n * 0.1, _v(0.5, 0.5) + d * 0.43 + n * 0.21,
					_v(0.5, 0.5) + d * 0.35, _v(0.5, 0.5) + d * 0.43 - n * 0.21, _v(0.5, 0.5) - n * 0.1]), red])
			return star + inner + [["circle", _v(0.5, 0.5), 0.2, Color(1.0, 0.82, 0.25)]] \
				+ _flame(_v(0.5, 0.58), 0.085, red, Color(1.0, 0.55, 0.1))
		"pause":
			return [["box", _v(0.35, 0.5), _v(0.09, 0.3), 0.04, white], ["box", _v(0.65, 0.5), _v(0.09, 0.3), 0.04, white]]
		"slow":  # a turtle
			var shell := Color(0.35, 0.72, 0.3)
			var skin := Color(0.62, 0.86, 0.45)
			var dome := [0.12, 0.66]
			for k in 9:
				var a := PI + k * PI / 8.0
				dome += [0.44 + cos(a) * 0.32, 0.66 + sin(a) * 0.36]
			return [
				["circle", _v(0.84, 0.56), 0.1, skin],
				["box", _v(0.26, 0.72), _v(0.06, 0.08), 0.03, skin],
				["box", _v(0.62, 0.72), _v(0.06, 0.08), 0.03, skin],
				["poly", _pts(dome), shell],
				["seg", _v(0.3, 0.48), _v(0.58, 0.48), 0.025, Color(0.2, 0.46, 0.18)],
				["seg", _v(0.44, 0.34), _v(0.44, 0.64), 0.025, Color(0.2, 0.46, 0.18)],
			]
		"fast":
			return [["poly", _pts([0.14, 0.22, 0.5, 0.5, 0.14, 0.78]), white], ["poly", _pts([0.5, 0.22, 0.86, 0.5, 0.5, 0.78]), white]]
		"coin":
			var brown := Color(0.55, 0.32, 0.0)
			return [["circle", _v(0.5, 0.5), 0.43, Color(1.0, 0.81, 0.23)], ["ring", _v(0.5, 0.5), 0.31, 0.03, Color(0.85, 0.54, 0.04)],
				["seg", _v(0.5, 0.22), _v(0.5, 0.78), 0.03, brown]] \
				+ _polyline([0.63, 0.36, 0.5, 0.3, 0.37, 0.36, 0.39, 0.46, 0.61, 0.54, 0.63, 0.64, 0.5, 0.7, 0.37, 0.64], 0.045, brown)
		"radio":
			var ink := Color(0.1, 0.06, 0.12)
			return [
				["seg", _v(0.62, 0.32), _v(0.62, 0.06), 0.045, ink],
				["box", _v(0.5, 0.6), _v(0.24, 0.34), 0.08, Color(1.0, 0.81, 0.23)],
				["box", _v(0.5, 0.46), _v(0.15, 0.08), 0.02, Color(0.12, 0.17, 0.35)],
				["seg", _v(0.39, 0.46), _v(0.61, 0.46), 0.02, Color(0.5, 0.88, 0.48)],
				["seg", _v(0.38, 0.66), _v(0.62, 0.66), 0.025, ink],
				["seg", _v(0.38, 0.76), _v(0.62, 0.76), 0.025, ink],
			]
		"pin":  # a place on the map
			return [["poly", _pts([0.24, 0.5, 0.76, 0.5, 0.5, 0.94]), Color(0.9, 0.15, 0.12)],
				["circle", _v(0.5, 0.36), 0.28, Color(0.9, 0.15, 0.12)], ["circle", _v(0.5, 0.36), 0.11, white]]
		"log_hidden":  # the radio crossed out
			return _shapes("radio") + [["seg", _v(0.16, 0.16), _v(0.84, 0.88), 0.09, white],
				["seg", _v(0.16, 0.16), _v(0.84, 0.88), 0.055, Color(0.9, 0.15, 0.12)]]
		"log_menu":  # the round menu button of a shift, with the radio beside it
			var ink := Color(0.1, 0.06, 0.12)
			return [["circle", _v(0.32, 0.5), 0.29, Color(1.0, 0.76, 0.1)],
				["seg", _v(0.2, 0.39), _v(0.44, 0.39), 0.035, ink], ["seg", _v(0.2, 0.5), _v(0.44, 0.5), 0.035, ink],
				["seg", _v(0.2, 0.61), _v(0.44, 0.61), 0.035, ink],
				["seg", _v(0.88, 0.36), _v(0.88, 0.14), 0.03, ink],
				["box", _v(0.8, 0.6), _v(0.14, 0.25), 0.05, Color(1.0, 0.81, 0.23)],
				["box", _v(0.8, 0.5), _v(0.08, 0.06), 0.01, Color(0.12, 0.17, 0.35)]]
		"log_new":  # the radio with a speech bubble
			var ink := Color(0.1, 0.06, 0.12)
			return [["seg", _v(0.32, 0.4), _v(0.32, 0.18), 0.035, ink],
				["box", _v(0.23, 0.65), _v(0.16, 0.27), 0.05, Color(1.0, 0.81, 0.23)],
				["box", _v(0.23, 0.54), _v(0.09, 0.06), 0.01, Color(0.12, 0.17, 0.35)],
				["box", _v(0.68, 0.34), _v(0.26, 0.22), 0.08, white],
				["poly", _pts([0.5, 0.5, 0.68, 0.5, 0.46, 0.68]), white],
				["seg", _v(0.54, 0.27), _v(0.82, 0.27), 0.03, ink], ["seg", _v(0.54, 0.41), _v(0.72, 0.41), 0.03, ink]]
		"log_problems":  # the radio with the red "!" of a problem
			var ink := Color(0.1, 0.06, 0.12)
			return [["seg", _v(0.32, 0.4), _v(0.32, 0.18), 0.035, ink],
				["box", _v(0.23, 0.65), _v(0.16, 0.27), 0.05, Color(1.0, 0.81, 0.23)],
				["box", _v(0.23, 0.54), _v(0.09, 0.06), 0.01, Color(0.12, 0.17, 0.35)],
				["circle", _v(0.68, 0.38), 0.28, Color(0.9, 0.15, 0.12)],
				["seg", _v(0.68, 0.23), _v(0.68, 0.41), 0.045, white], ["circle", _v(0.68, 0.54), 0.05, white]]
		"info":
			return [["circle", _v(0.5, 0.5), 0.42, Color(0.18, 0.49, 0.88)], ["circle", _v(0.5, 0.3), 0.065, white],
				["seg", _v(0.5, 0.46), _v(0.5, 0.72), 0.06, white]]
		"menu":
			var ink2 := Color(0.1, 0.06, 0.12)
			return [["seg", _v(0.24, 0.3), _v(0.76, 0.3), 0.06, ink2], ["seg", _v(0.24, 0.5), _v(0.76, 0.5), 0.06, ink2],
				["seg", _v(0.24, 0.7), _v(0.76, 0.7), 0.06, ink2]]
		"hospital":
			return [["box", _v(0.5, 0.5), _v(0.4, 0.4), 0.1, white], ["box", _v(0.5, 0.5), _v(0.08, 0.26), 0.0, red],
				["box", _v(0.5, 0.5), _v(0.26, 0.08), 0.0, red]]
		"wrench":
			var steel := Color(1.0, 0.81, 0.23)
			return [["seg", _v(0.24, 0.78), _v(0.58, 0.44), 0.08, steel], ["ring", _v(0.66, 0.34), 0.15, 0.07, steel]]
		"bay":  # one station bay: red wall, dark open doorway, roof band and a number plate
			var brick := Color(0.8, 0.16, 0.11)
			return [
				["box", _v(0.5, 0.58), _v(0.42, 0.34), 0.03, brick],
				["box", _v(0.5, 0.22), _v(0.46, 0.08), 0.03, Color(0.56, 0.08, 0.05)],
				["box", _v(0.5, 0.68), _v(0.27, 0.24), 0.02, Color(0.12, 0.16, 0.3)],
				["box", _v(0.5, 0.36), _v(0.1, 0.06), 0.02, Color(1.0, 0.81, 0.23)],
				["box", _v(0.5, 0.9), _v(0.46, 0.03), 0.0, Color(0.62, 0.6, 0.56)],
			]
		"play":
			return [["poly", _pts([0.3, 0.16, 0.86, 0.5, 0.3, 0.84]), white]]
		"new":
			return _flame(_v(0.5, 0.64), 0.22, white, Color(1.0, 0.82, 0.25))
		"station":
			return [
				["box", _v(0.5, 0.62), _v(0.4, 0.3), 0.03, white],
				["box", _v(0.5, 0.26), _v(0.44, 0.08), 0.03, Color(0.95, 0.82, 0.3)],
				["box", _v(0.3, 0.7), _v(0.14, 0.22), 0.02, Color(0.25, 0.45, 0.8)],
				["box", _v(0.7, 0.7), _v(0.14, 0.22), 0.02, Color(0.25, 0.45, 0.8)],
				["box", _v(0.3, 0.62), _v(0.14, 0.012), 0.0, white],
				["box", _v(0.7, 0.62), _v(0.14, 0.012), 0.0, white],
				["box", _v(0.3, 0.76), _v(0.14, 0.012), 0.0, white],
				["box", _v(0.7, 0.76), _v(0.14, 0.012), 0.0, white],
			]
		"help":
			var ink := Color(0.17, 0.11, 0.08)
			return [
				["circle", _v(0.5, 0.84), 0.075, ink],
			] + _polyline([0.3, 0.36, 0.36, 0.2, 0.5, 0.14, 0.64, 0.2, 0.7, 0.33, 0.62, 0.46, 0.5, 0.53, 0.5, 0.66], 0.065, ink)
		"sound", "muted":
			var ink := Color(0.17, 0.11, 0.08)
			var out := [["poly", _pts([0.1, 0.38, 0.28, 0.38, 0.5, 0.18, 0.5, 0.82, 0.28, 0.62, 0.1, 0.62]), ink]]
			if name == "sound":
				out.append(["seg", _v(0.64, 0.36), _v(0.64, 0.64), 0.05, ink])
				out.append(["seg", _v(0.8, 0.24), _v(0.8, 0.76), 0.05, ink])
			else:
				out.append(["seg", _v(0.62, 0.34), _v(0.9, 0.66), 0.06, Color(0.85, 0.15, 0.1)])
				out.append(["seg", _v(0.9, 0.34), _v(0.62, 0.66), 0.06, Color(0.85, 0.15, 0.1)])
			return out
		"quit":
			var ink := Color(0.17, 0.11, 0.08)
			return [
				["box", _v(0.32, 0.5), _v(0.2, 0.36), 0.03, Color(0.85, 0.55, 0.3)],
				["circle", _v(0.42, 0.52), 0.035, ink],
				["seg", _v(0.56, 0.5), _v(0.9, 0.5), 0.055, ink],
				["seg", _v(0.9, 0.5), _v(0.76, 0.36), 0.055, ink],
				["seg", _v(0.9, 0.5), _v(0.76, 0.64), 0.055, ink],
			]
		"close":
			return [
				["seg", _v(0.24, 0.24), _v(0.76, 0.76), 0.08, Color(0.17, 0.11, 0.08)],
				["seg", _v(0.76, 0.24), _v(0.24, 0.76), 0.08, Color(0.17, 0.11, 0.08)],
			]
		"sun":
			var sun := Color(1.0, 0.78, 0.15)
			var rays: Array = []
			for k in 8:
				var d := Vector2.from_angle(k * PI / 4.0)
				rays.append(["seg", _v(0.5, 0.5) + d * 0.3, _v(0.5, 0.5) + d * 0.42, 0.04, sun])
			return rays + [["circle", _v(0.5, 0.5), 0.22, sun]]
		"sunset":
			return [
				["box", _v(0.5, 0.86), _v(0.46, 0.12), 0.02, Color(0.55, 0.3, 0.55)],
				["circle", _v(0.5, 0.66), 0.27, Color(1.0, 0.5, 0.15)],
				["box", _v(0.5, 0.86), _v(0.44, 0.1), 0.0, Color(0.55, 0.3, 0.55)],
				["seg", _v(0.5, 0.1), _v(0.5, 0.26), 0.04, Color(1.0, 0.6, 0.2)],
				["seg", _v(0.18, 0.24), _v(0.27, 0.34), 0.04, Color(1.0, 0.6, 0.2)],
				["seg", _v(0.82, 0.24), _v(0.73, 0.34), 0.04, Color(1.0, 0.6, 0.2)],
			]
		"moon":
			return [
				["circle", _v(0.5, 0.5), 0.34, Color(0.95, 0.92, 0.7)],
				["circle", _v(0.4, 0.4), 0.07, Color(0.82, 0.78, 0.55)],
				["circle", _v(0.62, 0.6), 0.09, Color(0.82, 0.78, 0.55)],
				["circle", _v(0.38, 0.66), 0.045, Color(0.82, 0.78, 0.55)],
			]
		"day_night":
			return [
				["circle", _v(0.34, 0.36), 0.2, Color(1.0, 0.78, 0.15)],
				["seg", _v(0.2, 0.86), _v(0.8, 0.14), 0.03, Color(0.17, 0.11, 0.08)],
				["circle", _v(0.68, 0.68), 0.2, Color(0.95, 0.92, 0.7)],
				["circle", _v(0.62, 0.62), 0.045, Color(0.82, 0.78, 0.55)],
			]
		"mission":
			return [
				["seg", _v(0.26, 0.1), _v(0.26, 0.92), 0.04, Color(0.35, 0.3, 0.28)],
				["poly", _pts([0.29, 0.12, 0.86, 0.28, 0.29, 0.46]), Color(0.2, 0.7, 0.3)],
			]
		"endless":
			return [
				["ring", _v(0.3, 0.5), 0.16, 0.055, Color(0.9, 0.3, 0.15)],
				["ring", _v(0.7, 0.5), 0.16, 0.055, Color(0.9, 0.3, 0.15)],
			]
		"diff_1":
			return _flame(_v(0.5, 0.68), 0.2, Color(1.0, 0.6, 0.1), Color(1.0, 0.85, 0.3))
		"diff_2":
			return _flame(_v(0.3, 0.68), 0.15, Color(1.0, 0.45, 0.1), Color(1.0, 0.85, 0.3)) \
				+ _flame(_v(0.7, 0.68), 0.15, Color(1.0, 0.45, 0.1), Color(1.0, 0.85, 0.3))
		"diff_3":
			return _flame(_v(0.2, 0.72), 0.12, red, Color(1.0, 0.7, 0.2)) \
				+ _flame(_v(0.8, 0.72), 0.12, red, Color(1.0, 0.7, 0.2)) \
				+ _flame(_v(0.5, 0.66), 0.15, red, Color(1.0, 0.7, 0.2))
		"saves":
			return [
				["box", _v(0.34, 0.36), _v(0.22, 0.22), 0.05, SLOT_COLORS[0]],
				["box", _v(0.5, 0.5), _v(0.22, 0.22), 0.05, SLOT_COLORS[1]],
				["box", _v(0.66, 0.64), _v(0.22, 0.22), 0.05, SLOT_COLORS[2]],
			]
		"dice":
			var pip := Color(0.17, 0.11, 0.08)
			var out: Array = [["box", _v(0.5, 0.5), _v(0.36, 0.36), 0.1, white]]
			for p in [[0.32, 0.32], [0.68, 0.32], [0.5, 0.5], [0.32, 0.68], [0.68, 0.68]]:
				out.append(["circle", _v(p[0], p[1]), 0.07, pip])
			return out
		"gear":
			var grey := Color(0.45, 0.5, 0.58)
			var out: Array = []
			for k in 8:
				var a := TAU * k / 8.0
				out.append(["circle", _v(0.5 + cos(a) * 0.33, 0.5 + sin(a) * 0.33), 0.09, grey])
			out.append(["circle", _v(0.5, 0.5), 0.32, grey])
			out.append(["circle", _v(0.5, 0.5), 0.12, white])
			return out
		"note":
			var ink := Color(0.17, 0.11, 0.08)
			return [
				["circle", _v(0.34, 0.74), 0.12, ink],
				["circle", _v(0.74, 0.64), 0.12, ink],
				["seg", _v(0.44, 0.74), _v(0.44, 0.22), 0.05, ink],
				["seg", _v(0.84, 0.64), _v(0.84, 0.14), 0.05, ink],
				["poly", _pts([0.41, 0.2, 0.87, 0.1, 0.87, 0.24, 0.41, 0.34]), ink],
			]
		"window", "fullscreen", "picture":
			var ink := Color(0.17, 0.11, 0.08)
			var sky := Color(0.45, 0.72, 0.95)
			if name == "window":
				return [
					["box", _v(0.5, 0.48), _v(0.36, 0.28), 0.04, ink],
					["box", _v(0.5, 0.52), _v(0.32, 0.22), 0.02, sky],
					["box", _v(0.5, 0.86), _v(0.16, 0.04), 0.02, ink],
				]
			if name == "picture":
				return [
					["box", _v(0.5, 0.5), _v(0.4, 0.32), 0.04, ink],
					["box", _v(0.5, 0.5), _v(0.36, 0.28), 0.02, sky],
					["circle", _v(0.68, 0.36), 0.07, Color(1.0, 0.8, 0.2)],
					["poly", _pts([0.14, 0.78, 0.4, 0.44, 0.62, 0.78]), Color(0.3, 0.6, 0.3)],
				]
			var out: Array = [["box", _v(0.5, 0.5), _v(0.44, 0.36), 0.03, sky]]
			for c in [[0.14, 0.22, 1, 1], [0.86, 0.22, -1, 1], [0.14, 0.78, 1, -1], [0.86, 0.78, -1, -1]]:
				out.append(["seg", _v(c[0], c[1]), _v(c[0] + c[2] * 0.16, c[1]), 0.045, ink])
				out.append(["seg", _v(c[0], c[1]), _v(c[0], c[1] + c[3] * 0.16), 0.045, ink])
			return out
		"quality_0":  # no stars: one plain flame cone, as the fires look at this level
			return [
				["poly", _pts([0.22, 0.84, 0.5, 0.12, 0.78, 0.84]), MENU_ORANGE],
				["poly", _pts([0.38, 0.84, 0.5, 0.46, 0.62, 0.84]), Color(1.0, 0.85, 0.3)],
			]
		"quality_1", "quality_2", "quality_3":
			var n := int(name.right(1))
			var gold := Color(1.0, 0.78, 0.15)
			var out: Array = []
			var big: float = [0.3, 0.22, 0.17][n - 1]  # 1, 2 or 3 stars, as big as fit
			for k in n:
				var cx := 0.5 + (k - (n - 1) / 2.0) * big * 1.9
				var cy := 0.54 if n != 3 or k == 1 else 0.6
				if n == 3 and k == 1:
					cy = 0.4
				var pts: Array = []
				for j in 10:
					var a := -PI / 2 + TAU * j / 10.0
					var r := big if j % 2 == 0 else big * 0.45
					pts.append(cx + cos(a) * r)
					pts.append(cy + sin(a) * r)
				out.append(["poly", _pts(pts), gold])
			return out
		"size_1", "size_2", "size_3":
			var n := int(name.right(1))
			var r: float = [0.18, 0.27, 0.38][n - 1]
			return [
				["box", _v(0.5, 0.5), _v(r, r), r * 0.3, MENU_ORANGE],
				["box", _v(0.5, 0.5), _v(r * 0.55, r * 0.12), 0.0, white],
			]
		"knob":
			return [
				["circle", _v(0.5, 0.5), 0.46, white],
				["circle", _v(0.5, 0.5), 0.34, Color(0.85, 0.15, 0.1)],
			]
		"hand":
			var ink := Color(0.17, 0.11, 0.08)
			return [
				["box", _v(0.52, 0.66), _v(0.24, 0.22), 0.1, Color(1.0, 0.88, 0.76)],
				["box", _v(0.4, 0.34), _v(0.07, 0.24), 0.07, Color(1.0, 0.88, 0.76)],
				["box", _v(0.55, 0.46), _v(0.06, 0.12), 0.06, Color(1.0, 0.88, 0.76)],
				["box", _v(0.68, 0.48), _v(0.06, 0.1), 0.06, Color(1.0, 0.88, 0.76)],
				["seg", _v(0.4, 0.14), _v(0.4, 0.56), 0.02, Color(0.85, 0.7, 0.55)],
				["circle", _v(0.4, 0.13), 0.05, Color(0.98, 0.95, 0.9)],
			]
		"hydrant":
			var r := Color(0.85, 0.15, 0.1)
			return [
				["box", _v(0.5, 0.58), _v(0.16, 0.3), 0.05, r],
				["box", _v(0.5, 0.26), _v(0.22, 0.06), 0.04, r],
				["circle", _v(0.5, 0.18), 0.1, r],
				["box", _v(0.3, 0.5), _v(0.07, 0.07), 0.02, Color(0.6, 0.1, 0.06)],
				["box", _v(0.7, 0.5), _v(0.07, 0.07), 0.02, Color(0.6, 0.1, 0.06)],
				["box", _v(0.5, 0.9), _v(0.24, 0.04), 0.02, Color(0.6, 0.1, 0.06)],
			]
		"person":
			return [
				["circle", _v(0.5, 0.2), 0.13, Color(1.0, 0.84, 0.66)],
				["box", _v(0.5, 0.52), _v(0.17, 0.2), 0.08, Color(0.25, 0.55, 0.9)],
				["box", _v(0.42, 0.84), _v(0.06, 0.14), 0.04, Color(0.25, 0.25, 0.35)],
				["box", _v(0.58, 0.84), _v(0.06, 0.14), 0.04, Color(0.25, 0.25, 0.35)],
			]
		"keys":
			var ink := Color(0.17, 0.11, 0.08)
			var out: Array = [["box", _v(0.5, 0.52), _v(0.44, 0.28), 0.05, Color(0.85, 0.85, 0.88)]]
			for y in [0.38, 0.52]:
				for x in [0.2, 0.35, 0.5, 0.65, 0.8]:
					out.append(["box", _v(x, y), _v(0.055, 0.045), 0.015, white])
			out.append(["box", _v(0.5, 0.67), _v(0.24, 0.045), 0.015, white])
			return out
		"retry":  # a round arrow: three quarters of a circle and a head
			var arc: Array = []
			for k in 13:
				var a := deg_to_rad(-60.0 + k * 22.5)  # from top right round to the top
				arc.append(0.5 + cos(a) * 0.3)
				arc.append(0.52 + sin(a) * 0.3)
			return _polyline(arc, 0.07, white) + [
				["poly", _pts([0.5, 0.06, 0.78, 0.2, 0.52, 0.38]), white]]
		"lost", "saved":  # a person, red when lost, green when saved
			var c := Color(1.0, 0.48, 0.43) if name == "lost" else Color(0.5, 0.88, 0.48)
			return [
				["circle", _v(0.5, 0.3), 0.17, c],
				["poly", _pts([0.16, 0.88, 0.2, 0.62, 0.34, 0.54, 0.66, 0.54, 0.8, 0.62, 0.84, 0.88]), c],
			]
		"house", "burnt":  # a house; burnt: dark, broken roof and a small flame
			if name == "house":
				return [
					["poly", _pts([0.12, 0.46, 0.5, 0.12, 0.88, 0.46, 0.88, 0.88, 0.12, 0.88]), Color(0.91, 0.88, 0.82)],
					["box", _v(0.5, 0.74), _v(0.1, 0.14), 0.01, Color(0.56, 0.07, 0.05)],
				]
			return [
				["poly", _pts([0.12, 0.46, 0.32, 0.28, 0.4, 0.38, 0.5, 0.12, 0.88, 0.46, 0.88, 0.88, 0.12, 0.88]), Color(0.29, 0.27, 0.31)],
				["seg", _v(0.3, 0.88), _v(0.38, 0.64), 0.025, Color(0.1, 0.06, 0.12)],
				["seg", _v(0.38, 0.64), _v(0.54, 0.56), 0.025, Color(0.1, 0.06, 0.12)],
				["poly", _pts([0.7, 0.1, 0.84, 0.32, 0.8, 0.44, 0.6, 0.44, 0.56, 0.32]), MENU_ORANGE],
				["circle", _v(0.7, 0.37), 0.06, Color(1.0, 0.88, 0.4)],
			]
		"fires_out":  # blue disc with a pale drop: a fire put out
			return [
				["circle", _v(0.5, 0.5), 0.42, Color(0.12, 0.44, 0.82)],
				["poly", _pts([0.5, 0.2, 0.68, 0.52, 0.66, 0.66, 0.5, 0.76, 0.34, 0.66, 0.32, 0.52]), Color(0.75, 0.9, 1.0)],
			]
		"star", "star_empty":  # five points; empty: a pale grey star (a goal not met yet)
			var c := Color(1.0, 0.81, 0.23) if name == "star" else Color(0.55, 0.58, 0.68)
			return [["poly", _pts([0.5, 0.08, 0.618, 0.378, 0.937, 0.398, 0.69, 0.602, 0.77, 0.912, 0.5, 0.74, 0.23, 0.912, 0.31, 0.602, 0.063, 0.398, 0.382, 0.378]), c]]
		"heart":  # shift star: nobody lost
			var heart_red := Color(0.93, 0.2, 0.25)
			return [
				["circle", _v(0.33, 0.38), 0.2, heart_red],
				["circle", _v(0.67, 0.38), 0.2, heart_red],
				["poly", _pts([0.15, 0.47, 0.5, 0.88, 0.85, 0.47, 0.5, 0.36]), heart_red],
				["circle", _v(0.3, 0.33), 0.06, Color(1.0, 0.65, 0.68)],
			]
		"clock":  # shift star: fast; endless: 5 minutes on shift
			var clock_ink := Color(0.1, 0.06, 0.12)
			return [
				["circle", _v(0.5, 0.52), 0.4, Color(0.18, 0.49, 0.88)],
				["circle", _v(0.5, 0.52), 0.31, Color(1.0, 0.97, 0.93)],
				["seg", _v(0.5, 0.52), _v(0.5, 0.3), 0.035, clock_ink],
				["seg", _v(0.5, 0.52), _v(0.66, 0.6), 0.035, clock_ink],
				["circle", _v(0.5, 0.52), 0.045, clock_ink],
				["box", _v(0.5, 0.08), _v(0.09, 0.05), 0.02, Color(0.18, 0.49, 0.88)],
			]
		"hourglass":  # time played in a save slot
			var wood := Color(0.72, 0.4, 0.16)
			var sand := Color(1.0, 0.76, 0.2)
			return [
				["poly", _pts([0.24, 0.14, 0.76, 0.14, 0.74, 0.32, 0.55, 0.5, 0.74, 0.68, 0.76, 0.86, 0.24, 0.86, 0.26, 0.68, 0.45, 0.5, 0.26, 0.32]), Color(0.86, 0.95, 1.0)],
				["poly", _pts([0.33, 0.31, 0.67, 0.31, 0.5, 0.47]), sand],
				["seg", _v(0.5, 0.46), _v(0.5, 0.7), 0.02, sand],
				["poly", _pts([0.5, 0.62, 0.69, 0.8, 0.31, 0.8]), sand],
				["box", _v(0.5, 0.12), _v(0.34, 0.055), 0.03, wood],
				["box", _v(0.5, 0.88), _v(0.34, 0.055), 0.03, wood],
			]
		"lock":  # a padlock: needs more stars on the big bar
			return [
				["ring", _v(0.5, 0.38), 0.2, 0.06, Color(0.62, 0.66, 0.74)],
				["box", _v(0.5, 0.64), _v(0.3, 0.24), 0.06, Color(1.0, 0.78, 0.15)],
				["circle", _v(0.5, 0.6), 0.06, Color(0.1, 0.06, 0.12)],
				["box", _v(0.5, 0.7), _v(0.025, 0.08), 0.0, Color(0.1, 0.06, 0.12)],
			]
		"warning":  # a yellow warning triangle with a "!"
			var ink := Color(0.1, 0.06, 0.12)
			return [
				["poly", _pts([0.5, 0.08, 0.94, 0.86, 0.06, 0.86]), Color(1.0, 0.81, 0.23)],
				["seg", _v(0.5, 0.36), _v(0.5, 0.58), 0.05, ink],
				["circle", _v(0.5, 0.74), 0.055, ink],
			]
		# ---- skill tree nodes (t_*)
		"t_cat":  # an orange cat in a green tree
			var catc := Color(1.0, 0.6, 0.2)
			return [
				["box", _v(0.5, 0.82), _v(0.07, 0.16), 0.02, Color(0.55, 0.35, 0.2)],
				["circle", _v(0.5, 0.42), 0.36, Color(0.3, 0.7, 0.32)],
				["circle", _v(0.5, 0.5), 0.16, catc],
				["poly", _pts([0.37, 0.42, 0.4, 0.26, 0.47, 0.38]), catc],
				["poly", _pts([0.63, 0.42, 0.6, 0.26, 0.53, 0.38]), catc],
				["circle", _v(0.44, 0.48), 0.025, Color(0.1, 0.06, 0.12)],
				["circle", _v(0.56, 0.48), 0.025, Color(0.1, 0.06, 0.12)],
			]
		"t_bin":  # a wheelie bin with a flame
			return _flame(Vector2(0.5, 0.3), 0.1, Color(1.0, 0.45, 0.1), Color(1.0, 0.85, 0.3)) + [
				["box", _v(0.5, 0.66), _v(0.24, 0.26), 0.04, Color(0.25, 0.55, 0.3)],
				["box", _v(0.5, 0.4), _v(0.28, 0.05), 0.02, Color(0.2, 0.45, 0.25)],
				["circle", _v(0.32, 0.92), 0.06, Color(0.16, 0.16, 0.19)],
				["circle", _v(0.68, 0.92), 0.06, Color(0.16, 0.16, 0.19)],
			]
		"t_fallen":  # a tree lying across a grey road
			return [
				["box", _v(0.5, 0.7), _v(0.48, 0.18), 0.02, Color(0.45, 0.47, 0.52)],
				["box", _v(0.5, 0.7), _v(0.4, 0.015), 0.0, Color(1, 1, 1)],
				["seg", _v(0.12, 0.62), _v(0.62, 0.72), 0.06, Color(0.55, 0.35, 0.2)],
				["circle", _v(0.72, 0.62), 0.2, Color(0.3, 0.7, 0.32)],
				["circle", _v(0.84, 0.76), 0.13, Color(0.26, 0.62, 0.28)],
			]
		"t_grass":  # grass blades with flames
			var blade := Color(0.4, 0.75, 0.3)
			return [
				["poly", _pts([0.1, 0.9, 0.2, 0.5, 0.3, 0.9]), blade],
				["poly", _pts([0.62, 0.9, 0.74, 0.46, 0.86, 0.9]), blade],
				["box", _v(0.5, 0.9), _v(0.44, 0.05), 0.02, Color(0.35, 0.65, 0.28)],
			] + _flame(Vector2(0.48, 0.66), 0.17, Color(1.0, 0.45, 0.1), Color(1.0, 0.85, 0.3))
		"t_field":  # ears of corn with flames
			var corn := Color(0.98, 0.78, 0.25)
			var ears: Array = []
			for x: float in [0.17, 0.83]:
				ears.append(["seg", _v(x, 0.94), _v(x, 0.4), 0.035, Color(0.75, 0.58, 0.2)])
				ears.append(["circle", _v(x, 0.12), 0.06, corn])
				for k in 3:
					ears.append(["circle", _v(x - 0.07, 0.22 + k * 0.13), 0.065, corn])
					ears.append(["circle", _v(x + 0.07, 0.22 + k * 0.13), 0.065, corn])
			return ears + _flame(Vector2(0.5, 0.68), 0.18, Color(1.0, 0.45, 0.1), Color(1.0, 0.85, 0.3))
		"t_hay":  # a round bale of hay with a flame
			return _flame(Vector2(0.5, 0.26), 0.13, Color(1.0, 0.45, 0.1), Color(1.0, 0.85, 0.3)) + [
				["circle", _v(0.5, 0.64), 0.31, Color(0.95, 0.76, 0.3)],
				["circle", _v(0.5, 0.64), 0.23, Color(0.75, 0.55, 0.18)],
				["circle", _v(0.5, 0.64), 0.17, Color(0.95, 0.76, 0.3)],
				["circle", _v(0.5, 0.64), 0.09, Color(0.75, 0.55, 0.18)],
			]
		"t_gas":  # a yellow warning sign with a gas cloud
			return [
				["poly", _pts([0.5, 0.08, 0.94, 0.86, 0.06, 0.86]), Color(1.0, 0.81, 0.23)],
				["circle", _v(0.42, 0.62), 0.12, Color(0.6, 0.85, 0.55)],
				["circle", _v(0.58, 0.6), 0.14, Color(0.6, 0.85, 0.55)],
				["circle", _v(0.5, 0.5), 0.11, Color(0.6, 0.85, 0.55)],
			]
		"cone":  # an orange traffic cone with white bands on a black foot
			return [
				["box", _v(0.5, 0.88), _v(0.36, 0.05), 0.02, Color(0.12, 0.12, 0.14)],
				["poly", _pts([0.44, 0.1, 0.56, 0.1, 0.76, 0.84, 0.24, 0.84]), Color(1.0, 0.45, 0.05)],
				["poly", _pts([0.39, 0.32, 0.61, 0.32, 0.65, 0.46, 0.35, 0.46]), Color(1, 1, 1)],
				["poly", _pts([0.32, 0.58, 0.68, 0.58, 0.72, 0.7, 0.28, 0.7]), Color(1, 1, 1)],
			]
		"valve":  # a red handwheel on a yellow gas post
			var wheel := Color(0.88, 0.12, 0.08)
			return [
				["box", _v(0.5, 0.72), _v(0.16, 0.22), 0.03, Color(1.0, 0.78, 0.08)],
				["box", _v(0.5, 0.92), _v(0.26, 0.04), 0.02, Color(0.6, 0.6, 0.6)],
				["seg", _v(0.5, 0.5), _v(0.5, 0.36), 0.04, Color(0.4, 0.4, 0.42)],
				["circle", _v(0.5, 0.3), 0.24, wheel],
				["circle", _v(0.5, 0.3), 0.16, Color(0.12, 0.12, 0.14)],
				["seg", _v(0.34, 0.3), _v(0.66, 0.3), 0.05, wheel],
				["seg", _v(0.5, 0.14), _v(0.5, 0.46), 0.05, wheel],
				["circle", _v(0.5, 0.3), 0.06, wheel],
			]
		"t_flood":  # a house standing in blue water with wave crests
			var sea := Color(0.25, 0.56, 0.96)
			var crest := Color(0.75, 0.9, 1.0)
			return [
				["box", _v(0.5, 0.52), _v(0.25, 0.2), 0.02, Color(0.96, 0.9, 0.78)],
				["poly", _pts([0.14, 0.38, 0.5, 0.08, 0.86, 0.38]), Color(0.86, 0.2, 0.12)],
				["box", _v(0.5, 0.6), _v(0.07, 0.12), 0.01, Color(0.45, 0.28, 0.16)],
				["poly", _pts([0.04, 0.66, 0.16, 0.6, 0.28, 0.66, 0.4, 0.6, 0.52, 0.66, 0.64, 0.6, 0.76, 0.66, 0.88, 0.6,
					0.96, 0.66, 0.96, 0.94, 0.04, 0.94]), sea],
				["seg", _v(0.1, 0.76), _v(0.22, 0.72), 0.03, crest],
				["seg", _v(0.22, 0.72), _v(0.34, 0.76), 0.03, crest],
				["seg", _v(0.58, 0.8), _v(0.7, 0.76), 0.03, crest],
				["seg", _v(0.7, 0.76), _v(0.82, 0.8), 0.03, crest],
			]
		"w_valve":  # a wrench on the nut of a blue water post
			var steel2 := Color(0.75, 0.77, 0.8)
			return [
				["box", _v(0.42, 0.68), _v(0.16, 0.26), 0.03, Color(0.15, 0.42, 0.9)],
				["box", _v(0.42, 0.93), _v(0.26, 0.04), 0.02, Color(0.6, 0.6, 0.6)],
				["circle", _v(0.42, 0.7), 0.07, Color(1, 1, 1)],
				["box", _v(0.42, 0.36), _v(0.18, 0.04), 0.01, Color(0.6, 0.6, 0.6)],
				["box", _v(0.42, 0.28), _v(0.06, 0.05), 0.01, Color(0.12, 0.12, 0.14)],
				["circle", _v(0.42, 0.24), 0.11, steel2],
				["circle", _v(0.42, 0.24), 0.05, Color(0.12, 0.12, 0.14)],
				["seg", _v(0.5, 0.2), _v(0.88, 0.06), 0.045, steel2],
				["seg", _v(0.78, 0.1), _v(0.9, 0.055), 0.06, Color(0.12, 0.12, 0.14)],
			]
		"pump":  # a red pump drum with its carrying frame, a hose and water pouring out
			var steel := Color(0.75, 0.77, 0.8)
			return [
				["seg", _v(0.24, 0.36), _v(0.24, 0.16), 0.04, steel],
				["seg", _v(0.52, 0.36), _v(0.52, 0.16), 0.04, steel],
				["seg", _v(0.22, 0.16), _v(0.54, 0.16), 0.05, steel],
				["box", _v(0.38, 0.6), _v(0.16, 0.25), 0.05, Color(0.85, 0.14, 0.1)],
				["box", _v(0.38, 0.88), _v(0.2, 0.05), 0.02, Color(0.12, 0.12, 0.14)],
				["box", _v(0.38, 0.62), _v(0.16, 0.04), 0.0, Color(1, 1, 1)],
				["seg", _v(0.54, 0.42), _v(0.84, 0.42), 0.06, Color(0.95, 0.78, 0.25)],
				["seg", _v(0.84, 0.42), _v(0.84, 0.58), 0.06, Color(0.95, 0.78, 0.25)],
				["circle", _v(0.84, 0.7), 0.06, Color(0.3, 0.62, 1.0)],
				["circle", _v(0.8, 0.84), 0.05, Color(0.3, 0.62, 1.0)],
				["circle", _v(0.9, 0.86), 0.04, Color(0.3, 0.62, 1.0)],
			]
		"cloud":  # a white cloud
			return [
				["circle", _v(0.34, 0.52), 0.18, Color(0.93, 0.95, 1.0)],
				["circle", _v(0.6, 0.44), 0.24, Color(0.93, 0.95, 1.0)],
				["box", _v(0.5, 0.64), _v(0.36, 0.1), 0.08, Color(0.93, 0.95, 1.0)],
			]
		"t_storm":  # a dark cloud with a lightning bolt
			return [
				["circle", _v(0.34, 0.38), 0.18, Color(0.4, 0.43, 0.55)],
				["circle", _v(0.6, 0.32), 0.22, Color(0.4, 0.43, 0.55)],
				["box", _v(0.5, 0.48), _v(0.34, 0.1), 0.08, Color(0.4, 0.43, 0.55)],
				["poly", _pts([0.52, 0.52, 0.36, 0.76, 0.5, 0.76, 0.42, 0.96, 0.66, 0.68, 0.52, 0.68, 0.6, 0.52]), Color(1.0, 0.85, 0.25)],
			]
		"t_hose":  # a rolled hose with a long line and a nozzle
			return [
				["circle", _v(0.32, 0.5), 0.24, Color(0.12, 0.17, 0.35)],
				["ring", _v(0.32, 0.5), 0.16, 0.04, Color(0.29, 0.66, 1.0)],
				["seg", _v(0.32, 0.74), _v(0.86, 0.74), 0.05, Color(0.29, 0.66, 1.0)],
				["box", _v(0.88, 0.74), _v(0.07, 0.07), 0.02, Color(0.75, 0.77, 0.8)],
			]
		"t_pump":  # a gauge with the needle far right
			return [
				["circle", _v(0.5, 0.55), 0.4, Color(0.75, 0.77, 0.8)],
				["circle", _v(0.5, 0.55), 0.32, Color(1.0, 0.97, 0.93)],
				["seg", _v(0.5, 0.55), _v(0.74, 0.38), 0.04, Color(0.85, 0.16, 0.11)],
				["circle", _v(0.5, 0.55), 0.06, Color(0.1, 0.06, 0.12)],
			]
		"t_flag":  # a red flag on a pole
			return [
				["seg", _v(0.26, 0.1), _v(0.26, 0.92), 0.035, Color(0.75, 0.77, 0.8)],
				["poly", _pts([0.28, 0.12, 0.86, 0.22, 0.7, 0.34, 0.86, 0.46, 0.28, 0.48]), Color(0.88, 0.15, 0.11)],
			]
		"t_paint":  # a paint bucket and brush
			return [
				["box", _v(0.42, 0.64), _v(0.24, 0.24), 0.04, Color(0.75, 0.77, 0.8)],
				["box", _v(0.42, 0.44), _v(0.24, 0.05), 0.02, Color(0.18, 0.49, 0.88)],
				["seg", _v(0.62, 0.48), _v(0.86, 0.12), 0.04, Color(0.55, 0.35, 0.2)],
				["box", _v(0.6, 0.52), _v(0.06, 0.06), 0.02, Color(0.18, 0.49, 0.88)],
			]
		"t_flower":  # a flower box with three flowers
			return [
				["box", _v(0.5, 0.78), _v(0.4, 0.13), 0.03, Color(0.55, 0.35, 0.2)],
				["seg", _v(0.3, 0.66), _v(0.3, 0.44), 0.025, Color(0.3, 0.7, 0.32)],
				["seg", _v(0.5, 0.66), _v(0.5, 0.36), 0.025, Color(0.3, 0.7, 0.32)],
				["seg", _v(0.7, 0.66), _v(0.7, 0.44), 0.025, Color(0.3, 0.7, 0.32)],
				["circle", _v(0.3, 0.38), 0.1, Color(0.95, 0.35, 0.5)],
				["circle", _v(0.5, 0.28), 0.1, Color(1.0, 0.81, 0.23)],
				["circle", _v(0.7, 0.38), 0.1, Color(0.6, 0.4, 0.9)],
			]
		"t_dog":  # a border collie's head: black, thin white blaze, white chin and ruff, tongue out
			var coat := Color(0.07, 0.07, 0.09)
			var wh := Color(1, 1, 1)
			return [
				["circle", _v(0.5, 0.86), 0.3, wh],
				["poly", _pts([0.17, 0.46, 0.2, 0.14, 0.42, 0.3]), coat],
				["poly", _pts([0.83, 0.46, 0.8, 0.14, 0.58, 0.3]), coat],
				["poly", _pts([0.2, 0.15, 0.1, 0.24, 0.26, 0.24]), coat],
				["poly", _pts([0.8, 0.15, 0.9, 0.24, 0.74, 0.24]), coat],
				["circle", _v(0.5, 0.5), 0.31, coat],
				["poly", _pts([0.49, 0.2, 0.53, 0.2, 0.47, 0.64, 0.44, 0.64]), wh],
				["circle", _v(0.5, 0.65), 0.12, coat],
				["circle", _v(0.5, 0.77), 0.08, wh],
				["circle", _v(0.37, 0.45), 0.045, Color(0.55, 0.27, 0.1)],
				["circle", _v(0.63, 0.45), 0.045, Color(0.55, 0.27, 0.1)],
				["circle", _v(0.47, 0.62), 0.055, coat],
				["box", _v(0.55, 0.81), _v(0.045, 0.07), 0.04, Color(0.93, 0.52, 0.62)],
			]
		"t_uniform":  # a black jacket with yellow stripes
			var ystr := Color(1.0, 0.82, 0.23)
			return [
				["poly", _pts([0.3, 0.14, 0.7, 0.14, 0.92, 0.36, 0.82, 0.48, 0.76, 0.42, 0.76, 0.9, 0.24, 0.9, 0.24, 0.42, 0.18, 0.48, 0.08, 0.36]), Color(0.16, 0.16, 0.2)],
				["box", _v(0.5, 0.62), _v(0.26, 0.03), 0.0, ystr],
				["box", _v(0.5, 0.78), _v(0.26, 0.03), 0.0, ystr],
				["seg", _v(0.5, 0.16), _v(0.5, 0.9), 0.015, Color(0.5, 0.5, 0.55)],
			]
		"t_bbq":  # a round grill with smoke
			return [
				["circle", _v(0.5, 0.46), 0.3, Color(0.16, 0.16, 0.2)],
				["box", _v(0.5, 0.3), _v(0.32, 0.14), 0.0, Color(0, 0, 0, 0)],
				["seg", _v(0.32, 0.7), _v(0.24, 0.94), 0.03, Color(0.16, 0.16, 0.2)],
				["seg", _v(0.68, 0.7), _v(0.76, 0.94), 0.03, Color(0.16, 0.16, 0.2)],
				["box", _v(0.5, 0.44), _v(0.3, 0.025), 0.0, Color(0.75, 0.77, 0.8)],
				["circle", _v(0.42, 0.38), 0.07, Color(0.75, 0.35, 0.2)],
				["circle", _v(0.6, 0.38), 0.07, Color(0.75, 0.35, 0.2)],
				["circle", _v(0.5, 0.12), 0.06, Color(0.85, 0.87, 0.9)],
			]
		"t_hydrant":  # a red hydrant spraying blue water arcs
			var hred := Color(0.85, 0.16, 0.11)
			var water := Color(0.29, 0.66, 1.0)
			return [
				["seg", _v(0.62, 0.5), _v(0.78, 0.34), 0.03, water],
				["seg", _v(0.78, 0.34), _v(0.9, 0.42), 0.03, water],
				["seg", _v(0.38, 0.5), _v(0.22, 0.34), 0.03, water],
				["seg", _v(0.22, 0.34), _v(0.1, 0.42), 0.03, water],
				["circle", _v(0.5, 0.36), 0.14, hred],
				["box", _v(0.5, 0.62), _v(0.14, 0.26), 0.03, hred],
				["box", _v(0.5, 0.5), _v(0.24, 0.05), 0.02, hred],
				["box", _v(0.5, 0.9), _v(0.22, 0.04), 0.02, Color(0.55, 0.12, 0.08)],
				["circle", _v(0.5, 0.22), 0.05, Color(0.75, 0.77, 0.8)],
			]
		"t_statue":  # a grey firefighter statue with a hose on a plinth
			var sstone := Color(0.7, 0.72, 0.76)
			var sdark := Color(0.5, 0.52, 0.56)
			return [
				["box", _v(0.5, 0.86), _v(0.3, 0.08), 0.02, sdark],
				["box", _v(0.5, 0.56), _v(0.12, 0.22), 0.04, sstone],
				["circle", _v(0.5, 0.24), 0.09, sstone],
				["poly", _pts([0.36, 0.2, 0.64, 0.2, 0.6, 0.13, 0.4, 0.13]), Color(1.0, 0.82, 0.23)],
				["seg", _v(0.56, 0.44), _v(0.86, 0.3), 0.04, sdark],
				["seg", _v(0.86, 0.3), _v(0.94, 0.26), 0.025, Color(0.29, 0.66, 1.0)],
			]
		"t_lights":  # a string of coloured bulbs
			return [
				["seg", _v(0.06, 0.3), _v(0.5, 0.46), 0.015, Color(0.3, 0.32, 0.36)],
				["seg", _v(0.5, 0.46), _v(0.94, 0.3), 0.015, Color(0.3, 0.32, 0.36)],
				["circle", _v(0.2, 0.48), 0.09, Color(0.95, 0.3, 0.25)],
				["circle", _v(0.4, 0.58), 0.09, Color(1.0, 0.81, 0.23)],
				["circle", _v(0.6, 0.58), 0.09, Color(0.3, 0.75, 0.35)],
				["circle", _v(0.8, 0.48), 0.09, Color(0.29, 0.66, 1.0)],
			]
		"t_fireworks":  # a gold burst over a rocket trail
			return [["seg", _v(0.620, 0.420), _v(0.820, 0.420), 0.03, Color(1.0, 0.81, 0.23)],
				["seg", _v(0.585, 0.505), _v(0.726, 0.646), 0.03, Color(1.0, 0.81, 0.23)],
				["seg", _v(0.500, 0.540), _v(0.500, 0.740), 0.03, Color(1.0, 0.81, 0.23)],
				["seg", _v(0.415, 0.505), _v(0.274, 0.646), 0.03, Color(1.0, 0.81, 0.23)],
				["seg", _v(0.380, 0.420), _v(0.180, 0.420), 0.03, Color(1.0, 0.81, 0.23)],
				["seg", _v(0.415, 0.335), _v(0.274, 0.194), 0.03, Color(1.0, 0.81, 0.23)],
				["seg", _v(0.500, 0.300), _v(0.500, 0.100), 0.03, Color(1.0, 0.81, 0.23)],
				["seg", _v(0.585, 0.335), _v(0.726, 0.194), 0.03, Color(1.0, 0.81, 0.23)],
				["circle", _v(0.5, 0.42), 0.07, Color(0.95, 0.3, 0.25)],
				["seg", _v(0.5, 0.94), _v(0.5, 0.78), 0.025, Color(1.0, 0.6, 0.2)],
			]
		"check":  # white tick (goal met, unlocked)
			return [["seg", _v(0.2, 0.52), _v(0.42, 0.74), 0.09, Color(1, 1, 1)], ["seg", _v(0.42, 0.74), _v(0.82, 0.28), 0.09, Color(1, 1, 1)]]
		"cross":  # white cross (goal missed)
			return [["seg", _v(0.26, 0.26), _v(0.74, 0.74), 0.09, Color(1, 1, 1)], ["seg", _v(0.74, 0.26), _v(0.26, 0.74), 0.09, Color(1, 1, 1)]]
		"tree_incidents":  # skill tree header: a ringing alarm bell
			var bell := Color(1.0, 0.81, 0.23)
			var ring := Color(1, 1, 1)
			return [
				["poly", _pts([0.5, 0.14, 0.7, 0.26, 0.74, 0.62, 0.84, 0.72, 0.16, 0.72, 0.26, 0.62, 0.3, 0.26]), bell],
				["circle", _v(0.5, 0.8), 0.08, bell],
				["circle", _v(0.5, 0.12), 0.05, bell],
				["seg", _v(0.1, 0.26), _v(0.16, 0.4), 0.035, ring],
				["seg", _v(0.04, 0.46), _v(0.12, 0.5), 0.035, ring],
				["seg", _v(0.9, 0.26), _v(0.84, 0.4), 0.035, ring],
				["seg", _v(0.96, 0.46), _v(0.88, 0.5), 0.035, ring],
			]
		"tree_crew":  # skill tree header: a black and yellow firefighter helmet
			var shell := Color(0.16, 0.16, 0.2)
			var ystripe := Color(1.0, 0.82, 0.23)
			return [
				["box", _v(0.5, 0.7), _v(0.44, 0.07), 0.05, shell],
				["poly", _pts([0.18, 0.66, 0.22, 0.4, 0.34, 0.24, 0.5, 0.18, 0.66, 0.24, 0.78, 0.4, 0.82, 0.66]), shell],
				["seg", _v(0.5, 0.2), _v(0.5, 0.64), 0.04, ystripe],
				["box", _v(0.5, 0.58), _v(0.3, 0.03), 0.0, ystripe],
				["poly", _pts([0.5, 0.34, 0.6, 0.42, 0.56, 0.54, 0.44, 0.54, 0.4, 0.42]), ystripe],
			]
		"tree_decoration":  # skill tree header: a little station with bunting and a sparkle
			return [
				["box", _v(0.5, 0.66), _v(0.32, 0.24), 0.02, Color(1.0, 0.97, 0.93)],
				["poly", _pts([0.5, 0.18, 0.1, 0.44, 0.9, 0.44]), Color(0.88, 0.15, 0.11)],
				["box", _v(0.5, 0.74), _v(0.12, 0.16), 0.01, Color(0.85, 0.16, 0.11)],
				["poly", _pts([0.22, 0.48, 0.3, 0.48, 0.26, 0.56]), Color(1.0, 0.81, 0.23)],
				["poly", _pts([0.38, 0.5, 0.46, 0.5, 0.42, 0.58]), Color(0.29, 0.66, 1.0)],
				["poly", _pts([0.54, 0.5, 0.62, 0.5, 0.58, 0.58]), Color(0.3, 0.75, 0.35)],
				["poly", _pts([0.7, 0.48, 0.78, 0.48, 0.74, 0.56]), Color(0.95, 0.35, 0.5)],
				["poly", _pts([0.82, 0.04, 0.85, 0.13, 0.94, 0.16, 0.85, 0.19, 0.82, 0.28, 0.79, 0.19, 0.7, 0.16, 0.79, 0.13]), Color(1.0, 0.92, 0.4)],
			]
		"back":  # back: a white arrow to the left
			return [["box", _v(0.62, 0.5), _v(0.26, 0.1), 0.03, Color(1, 1, 1)], ["poly", _pts([0.48, 0.2, 0.1, 0.5, 0.48, 0.8]), Color(1, 1, 1)]]
		"next":  # next shift: a white arrow
			var arrow_w := Color(1, 1, 1)
			return [["box", _v(0.38, 0.5), _v(0.26, 0.1), 0.03, arrow_w], ["poly", _pts([0.52, 0.2, 0.9, 0.5, 0.52, 0.8]), arrow_w]]
		"tree":  # skill trees: a tree whose crown carries three gold dots (nodes)
			var leaf := Color(0.3, 0.7, 0.32)
			var node_gold := Color(1.0, 0.81, 0.23)
			return [
				["box", _v(0.5, 0.78), _v(0.07, 0.16), 0.02, Color(0.55, 0.35, 0.2)],
				["circle", _v(0.32, 0.5), 0.2, leaf],
				["circle", _v(0.68, 0.5), 0.2, leaf],
				["circle", _v(0.5, 0.32), 0.24, leaf],
				["circle", _v(0.5, 0.26), 0.07, node_gold],
				["circle", _v(0.3, 0.52), 0.07, node_gold],
				["circle", _v(0.7, 0.52), 0.07, node_gold],
			]
		"map":  # a district: a folded town map with a pin
			return [
				["poly", _pts([0.08, 0.24, 0.36, 0.14, 0.36, 0.78, 0.08, 0.88]), Color(0.62, 0.84, 0.55)],
				["poly", _pts([0.36, 0.14, 0.64, 0.24, 0.64, 0.88, 0.36, 0.78]), Color(0.91, 0.88, 0.82)],
				["poly", _pts([0.64, 0.24, 0.92, 0.14, 0.92, 0.78, 0.64, 0.88]), Color(0.62, 0.84, 0.55)],
				["seg", _v(0.1, 0.56), _v(0.9, 0.46), 0.03, Color(0.55, 0.57, 0.6)],
				["circle", _v(0.5, 0.36), 0.12, Color(0.88, 0.15, 0.11)],
				["poly", _pts([0.4, 0.42, 0.5, 0.6, 0.6, 0.42]), Color(0.88, 0.15, 0.11)],
				["circle", _v(0.5, 0.36), 0.045, Color(1, 1, 1)],
			]
		"bug":  # a ladybird: the debug button
			var ink := Color(0.1, 0.06, 0.12)
			return [
				["seg", _v(0.2, 0.42), _v(0.08, 0.34), 0.03, ink],
				["seg", _v(0.8, 0.42), _v(0.92, 0.34), 0.03, ink],
				["seg", _v(0.18, 0.62), _v(0.06, 0.64), 0.03, ink],
				["seg", _v(0.82, 0.62), _v(0.94, 0.64), 0.03, ink],
				["circle", _v(0.5, 0.24), 0.14, ink],
				["circle", _v(0.5, 0.58), 0.33, Color(0.95, 0.27, 0.2)],
				["seg", _v(0.5, 0.3), _v(0.5, 0.9), 0.025, ink],
				["circle", _v(0.36, 0.5), 0.06, ink],
				["circle", _v(0.64, 0.5), 0.06, ink],
				["circle", _v(0.38, 0.72), 0.05, ink],
				["circle", _v(0.62, 0.72), 0.05, ink],
			]
		"trophy":
			var gold := Color(1.0, 0.78, 0.15)
			return [
				["ring", _v(0.22, 0.34), 0.1, 0.035, gold],
				["ring", _v(0.78, 0.34), 0.1, 0.035, gold],
				["poly", _pts([0.26, 0.16, 0.74, 0.16, 0.68, 0.48, 0.5, 0.6, 0.32, 0.48]), gold],
				["box", _v(0.5, 0.68), _v(0.05, 0.1), 0.0, gold],
				["box", _v(0.5, 0.82), _v(0.2, 0.06), 0.02, Color(0.55, 0.35, 0.2)],
			]
		"trash":
			var ink := Color(0.17, 0.11, 0.08)
			return [
				["box", _v(0.5, 0.6), _v(0.24, 0.3), 0.04, Color(0.7, 0.72, 0.76)],
				["box", _v(0.5, 0.24), _v(0.32, 0.05), 0.02, Color(0.55, 0.57, 0.6)],
				["box", _v(0.5, 0.16), _v(0.1, 0.04), 0.02, Color(0.55, 0.57, 0.6)],
				["seg", _v(0.4, 0.42), _v(0.4, 0.78), 0.025, ink],
				["seg", _v(0.6, 0.42), _v(0.6, 0.78), 0.025, ink],
			]
		"slot_1", "slot_2", "slot_3":
			var n := int(name.right(1))
			var digit: Array = [
				[0.42, 0.34, 0.54, 0.26, 0.54, 0.74],
				[0.36, 0.36, 0.43, 0.27, 0.58, 0.27, 0.65, 0.36, 0.64, 0.45, 0.36, 0.73, 0.66, 0.73],
				[0.36, 0.29, 0.64, 0.29, 0.5, 0.46, 0.6, 0.5, 0.66, 0.6, 0.6, 0.71, 0.5, 0.74, 0.36, 0.7],
			][n - 1]
			return [["circle", _v(0.5, 0.5), 0.46, SLOT_COLORS[n - 1]]] + _polyline(digit, 0.06, white)
		"home":
			return [
				["box", _v(0.5, 0.66), _v(0.34, 0.26), 0.02, Color(0.75, 0.2, 0.15)],
				["poly", _pts([0.5, 0.1, 0.06, 0.44, 0.94, 0.44]), Color(0.3, 0.3, 0.34)],
				["box", _v(0.5, 0.74), _v(0.2, 0.18), 0.01, Color(0.85, 0.86, 0.88)],
				["box", _v(0.5, 0.66), _v(0.2, 0.012), 0.0, Color(0.55, 0.56, 0.6)],
				["box", _v(0.5, 0.78), _v(0.2, 0.012), 0.0, Color(0.55, 0.56, 0.6)],
			]
		"let_go":
			return [
				["seg", _v(0.22, 0.22), _v(0.78, 0.78), 0.08, Color(0.95, 0.3, 0.25)],
				["seg", _v(0.78, 0.22), _v(0.22, 0.78), 0.08, Color(0.95, 0.3, 0.25)],
			]
		"build":
			return [
				["seg", _v(0.5, 0.16), _v(0.5, 0.84), 0.09, Color(0.35, 0.85, 0.4)],
				["seg", _v(0.16, 0.5), _v(0.84, 0.5), 0.09, Color(0.35, 0.85, 0.4)],
			]
		"car_fire":
			# A parked car with flames out of its roof (a car fire call).
			var car := Color(0.2, 0.45, 0.85)
			return [
				["poly", _pts([0.08, 0.84, 0.08, 0.66, 0.2, 0.6, 0.32, 0.46, 0.68, 0.46, 0.8, 0.6, 0.92, 0.66,
					0.92, 0.84]), car],
				["poly", _pts([0.36, 0.6, 0.4, 0.51, 0.49, 0.51, 0.49, 0.6]), Color(0.75, 0.88, 1.0)],
				["poly", _pts([0.53, 0.6, 0.53, 0.51, 0.63, 0.51, 0.68, 0.6]), Color(0.75, 0.88, 1.0)],
			] + _flame(Vector2(0.5, 0.37), 0.13, Color(1.0, 0.4, 0.08), Color(1.0, 0.85, 0.2)) \
				+ _wheels([0.27, 0.73], 0.86, 0.085)
		"crash":
			var body := Color(0.55, 0.6, 0.7)
			return [
				["poly", _pts([0.08, 0.72, 0.12, 0.5, 0.3, 0.42, 0.5, 0.44, 0.56, 0.58, 0.58, 0.72]), body],
				["poly", _pts([0.94, 0.72, 0.9, 0.5, 0.74, 0.4, 0.6, 0.5, 0.58, 0.72]), Color(0.9, 0.3, 0.2)],
				["poly", _pts([0.5, 0.06, 0.56, 0.24, 0.72, 0.18, 0.62, 0.32, 0.76, 0.4, 0.56, 0.38, 0.5, 0.5,
					0.44, 0.38, 0.26, 0.38, 0.4, 0.3, 0.3, 0.16, 0.45, 0.24]), Color(1.0, 0.75, 0.1)],
			] + _wheels([0.24, 0.8], 0.76, 0.08)
	return []
