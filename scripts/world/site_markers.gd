extends Node3D
## Badges over the incidents that carry none of their own (cats, fallen trees, gas leaks and floods do):
##  - a crash, a car fire and a bin fire always wear one: their flames or wrecks are small on the map;
##  - a building, yard or grass fire only while the camera cannot see its flames for the buildings in
##    front: in plain view the flames speak for themselves.
## One badge per site, as the edge arrows and the job bar group them (fire_indicators.group_fires), with
## the same picture as there. None in the menu city. Where a badge itself is out of view (it floats metres
## over its site), an edge arrow stands in for it (fire_indicators._badge_lost).
##
## The view is orthographic, so what hides a site depends on the camera's heading, never on pan or zoom.
## Each site is tested with at most SAMPLES sight lines, CHECK_MS apart; a line only crosses the few
## tiles it takes to climb over the highest roof.

const D = preload("res://scripts/core/game_data.gd")
const Icons = preload("res://scripts/ui/icons.gd")
const SiteTasks = preload("res://scripts/world/site_tasks.gd")
const FireIndicators = preload("res://scripts/ui/fire_indicators.gd")
const FireStation = preload("res://scripts/world/fire_station.gd")

const CHECK_MS := 250      # real milliseconds between two looks at the sites
const SAMPLES := 6         # burning tiles of a site tested for being in view
const FLAME_MID := 0.6     # metres from a flame's foot to the point that has to be in view
const FIRE_LIFT := 2.8     # metres from a flame's foot up to the middle of the badge
const CRASH_LIFT := 3.9    # the same from the road, clear of the crash's own text
const CLEAR_ACROSS := 1.3  # screen-plane metres between two badge middles, side by side
const CLEAR_ABOVE := 1.4   # and one above the other (site_tasks.BADGE_CLEAR)
const EASE := 8.0          # per second: how fast a badge glides to its new place
const BOB := 0.08          # metres the badge floats up and down

## A bin with a flame as large as the disc allows: the "t_bin" icon is too small and dark on it.
const BIN_ART := """<g stroke="#1a1020" stroke-width="3.5" stroke-linejoin="round" stroke-linecap="round">
<path d="M66 20 Q86 36 80 58 H48 Q40 46 52 34 Q54 42 60 42 Q58 30 66 20 Z" fill="#ff7a1a"/>
<path d="M44 62 H84 L79 100 H49 Z" fill="#3fae55"/><rect x="38" y="54" width="52" height="10" rx="3" fill="#2f8f45"/></g>
<path d="M66 36 Q74 44 71 53 H58 Q56 47 62 44 Q66 42 66 36 Z" fill="#ffd94a"/>
<path d="M57 70 L59 92 M71 70 L69 92" stroke="#2f8f45" stroke-width="4" stroke-linecap="round"/>
"""
const ART := {"t_bin": BIN_ART}  # badge pictures drawn here instead of from the icon

var game: Node
var badges := {}           # site key -> Sprite3D
var _goal := {}            # site key -> where the badge belongs (world)
var _at := {}              # site key -> where it is now, without the bob
var _next_check := 0
var _last_ms := 0


func setup(g: Node) -> void:
	game = g


## Timed by the real clock: the camera can turn while the game is paused.
func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if now >= _next_check:
		_next_check = now + CHECK_MS
		refresh()
	var pull := 1.0 - exp(-EASE * minf((now - _last_ms) / 1000.0, 0.1))
	_last_ms = now
	var bob := Vector3(0.0, BOB * sin(now * 0.0039), 0.0)
	for key in badges:
		_at[key] = (_at[key] as Vector3).lerp(_goal[key], pull)
		(badges[key] as Sprite3D).global_position = _at[key] + bob


## Work out which sites wear a badge now, and where.
func refresh() -> void:
	var want: Array = _sites()
	var keep := {}
	var taken := _taken() if not want.is_empty() else []
	for s in want:
		keep[s.key] = true
		var at := _clear_of(s.at, taken)
		taken.append(at)
		_goal[s.key] = at
		if not badges.has(s.key):
			var b := SiteTasks.call_badge(s.icon, ART.get(s.icon, ""))
			b.set_meta("icon", s.icon)
			add_child(b)
			b.global_position = at
			badges[s.key] = b
			_at[s.key] = at
		elif badges[s.key].get_meta("icon") != s.icon:  # another fire type burns hottest now
			badges[s.key].texture = SiteTasks.badge_texture(s.icon, ART.get(s.icon, ""))
			badges[s.key].set_meta("icon", s.icon)
	for key in badges.keys():
		if not keep.has(key):
			badges[key].queue_free()
			badges.erase(key)
			_goal.erase(key)
			_at.erase(key)


## The sites that wear a badge: [{key, icon, at}], `at` before it makes room for other badges.
func _sites() -> Array:
	var out: Array = []
	if game.grid == null or game.camera == null or not game.in_mission():
		return out
	var crashes: Array = game.accidents.filter(func(w): return is_instance_valid(w) and w.st == w.St.ACTIVE)
	for w in crashes:
		out.append({"key": "crash%d" % w.get_instance_id(), "icon": "crash",
			"at": w.centre() + Vector3(0.0, CRASH_LIFT, 0.0)})
	for gr in FireIndicators.group_fires(game):
		var icon: String = Icons.fire(gr.type)
		if gr.car:
			icon = "car_fire"
		elif gr.bin:
			icon = "t_bin"
		else:
			if gr.b < 0 and crashes.any(func(w): return _burns_at(w, gr.tiles)):
				continue  # the burning wreck or its fuel: the crash's badge stands there
			if not _hidden(gr.tiles):
				continue
			if gr.lawn != null:
				icon = "t_grass"
			var farm: Array = FireIndicators.farm_site(game, gr)
			if not farm.is_empty() and farm[1] != "":
				icon = farm[1]
		var at: Vector3 = gr.sum / gr.n
		at.y = 0.0
		for c in gr.tiles:
			at.y = maxf(at.y, _flame_foot(c).y)
		out.append({"key": FireIndicators.fire_key(game, gr), "icon": icon, "at": at + Vector3(0.0, FIRE_LIFT, 0.0)})
	return out


## One of `tiles` belongs to crash w.
func _burns_at(w: Node3D, tiles: Array) -> bool:
	return tiles.any(func(c): return w.tiles.has(c) or w.spills.has(c))


## Buildings hide the site, one of the edge arrows' groups. Someone inside a building or a house smelling of
## gas (b >= 0 without a fire) is never in view.
func hides(gr: Dictionary) -> bool:
	if gr.has("tiles"):
		return _hidden(gr.tiles)
	return gr.b >= 0 or behind_building(gr.sum / gr.n + Vector3(0.0, FLAME_MID, 0.0))


## No flame of the site is in view (SAMPLES of its tiles tested, spread evenly over them).
func _hidden(tiles: Array) -> bool:
	var n := mini(tiles.size(), SAMPLES)
	for k in n:
		if not behind_building(_flame_foot(tiles[k * tiles.size() / n]) + Vector3(0.0, FLAME_MID, 0.0)):
			return false
	return true


## Where the flames of tile c stand (world): on the roof, the ground or the burning bin.
func _flame_foot(c: Vector2i) -> Vector3:
	return game.cell_to_world(c) + Vector3(0.0, game._tile_top(game.grid.idx(c)), 0.0) \
		+ game.grid.bin_spot.get(c, Vector3.ZERO)


## A building stands between world point p and the camera. Walks the sight line tile by tile until it is
## over every roof. It climbs toward the camera, so on each tile it is lowest where it comes in: below the
## roof there, the wall or the roof is in the way.
func behind_building(p: Vector3) -> bool:
	var dir: Vector3 = game.camera.global_transform.basis.z
	var flat := Vector2(dir.x, dir.z)
	if flat.length() < 0.001:
		return false
	var top: float = maxf(game.pick_heights[0] if not game.pick_heights.is_empty() else 0.0, D.HOSPITAL_TOP)
	var c: Vector2i = game.world_to_cell(p)
	var step := Vector2i(int(signf(flat.x)), int(signf(flat.y)))
	var tile: float = game.TILE
	# Distance along the line to the next tile edge in x and z, and from one edge to the one after it.
	var next := Vector2(INF, INF)
	var gap := Vector2(INF, INF)
	if step.x != 0:
		gap.x = tile / absf(dir.x)
		next.x = ((c.x + (1 if step.x > 0 else 0)) * tile - p.x) / dir.x
	if step.y != 0:
		gap.y = tile / absf(dir.z)
		next.y = ((c.y + (1 if step.y > 0 else 0)) * tile - p.z) / dir.z
	while true:
		var t: float
		if next.x < next.y:
			t = next.x
			next.x += gap.x
			c.x += step.x
		else:
			t = next.y
			next.y += gap.y
			c.y += step.y
		var y := p.y + dir.y * t
		if y >= top or not game.grid.in_bounds(c):
			return false
		if y < _roof(c):
			return true
	return false


## Height of what is built on tile c (0: nothing).
func _roof(c: Vector2i) -> float:
	var grid = game.grid
	if grid.bld[grid.idx(c)] >= 0:
		return game._tile_top(grid.idx(c))
	if grid.hospital_set.has(c):
		return D.HOSPITAL_TOP
	if grid.station_set.has(c) and game.station != null and game.station.is_built(game.station.bay_at(c)):
		return FireStation.BAY_ROOF
	return 0.0


## Where other badges, task pictures and building names stand now (world).
func _taken() -> Array:
	var out: Array = []
	for v in game.victims:
		if is_instance_valid(v) and v.badge != null and v.badge.visible:
			out.append(v.badge.global_position)
	for f in game.cat_calls + game.fallen_trees + game.gas_leaks + game.floods:
		if not is_instance_valid(f):
			continue
		if f.badge != null and f.badge.visible:
			out.append(f.badge.global_position)
		if f.get("tasks") != null:
			out.append_array(f.tasks.icon_spots())
	for l in game.building_labels:
		out.append(l.global_position)
	return out


## `at` raised until its badge covers none at `taken`, as the camera sees them.
func _clear_of(at: Vector3, taken: Array) -> Vector3:
	var right: Vector3 = game.camera.global_transform.basis.x
	var up: Vector3 = game.camera.global_transform.basis.y
	var near: Array = taken.filter(func(p): return absf(right.dot(p - at)) < CLEAR_ACROSS)
	near.sort_custom(func(a, b): return up.dot(a) < up.dot(b))
	for p in near:  # lowest first: raised over one, the badge can only meet those above it
		var over: float = up.dot(at - p)
		if absf(over) < CLEAR_ABOVE:
			at.y += (CLEAR_ABOVE - over) / up.y
	return at
