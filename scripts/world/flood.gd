extends Node3D
## Flooding (a "flood" alarm, Incidents node 9; see D.FLOOD_MAX_TILES and on). Water pours out of a source
## and spreads over the yards and roads around it:
## - PIPE: a burst pipe in a house: water runs out of its door; a kerb stopcock shuts it off;
## - HYDRANT: a hydrant knocked open on the street gushes a fountain; shut it at the hydrant. While broken
##   it feeds no supply line (water_point.gd `broken`);
## - DIP (storm call): the rain floods a dip in the street; nothing to shut, the rain feeds it;
## - CELLAR (storm call): rain water runs out of a flooded cellar through the house's door.
## The water's volume `vol` counts tiles: tile k of `order` (0 = the source, nearest first, roads a little
## sooner than yards) is wet while vol > k, full depth D.FLOOD_EDGE tiles in from the edge. Road tiles
## D.FLOOD_CLOSE_DEPTH deep or more close to traffic (grid.flood_set); station vehicles still drive through.
## The crews work a shared task list (site_tasks.gd): "shut" the water off (any crew, a troop carrier's too)
## and "pump_a" / "pump_b": set up a submersible pump in the water (an engine's hand-line crew only: the
## pumps are stored on the engines). A pump once set up runs on its own, through a hose to the nearest dry
## road, until the water is gone. While the source still runs the pumps only hold the water.
## Gone, the call pays (less the longer it took) and the pumps are packed up D.FLOOD_CLEAR_DELAY seconds
## later. advance(dt) runs it every step.

const D = preload("res://scripts/core/game_data.gd")
const UnitKit = preload("res://scripts/world/unit_kit.gd")
const Icons = preload("res://scripts/ui/icons.gd")
const SiteTasks = preload("res://scripts/world/site_tasks.gd")
const HoseLine = preload("res://scripts/fx/hose_line.gd")
const NoiseTex = preload("res://scripts/fx/noise_tex.gd")
const WaterShader = preload("res://shaders/flood_water.gdshader")

enum Kind { PIPE, HYDRANT, DIP, CELLAR }
enum St { FLOODING, CLEARED, DONE }

const KIND_NAMES := ["Burst pipe", "Broken hydrant", "Flooded street", "Flooded cellar"]
const VALVE_NUT_Y := 0.56     # the stopcock's nut on its post (make_units_kit.py WATER_NUT_Y)
const HYDRANT_NUT_Y := 0.66   # the nut on top of a hydrant (water_point.gd _build_hydrant)
const WATER_Y := 0.035        # the water sheet's height over the ground
const ROAD_COST := 1.0        # the spread order's step costs: water runs off to the street
const GROUND_COST := 1.35
const COST_JITTER := 0.3      # random extra per step, so no two floods have the same outline
const DRAIN_SEARCH := 10      # tiles a pump's hose may run to find dry road

var game: Node
var grid
var kind: int = Kind.PIPE
var source := Vector2i.ZERO       # where the water comes out (the door, the hydrant, the dip)
var b := -1                       # the house (PIPE, CELLAR), else -1
var hydrant: Node3D = null        # the broken hydrant (HYDRANT)
var order: Array[Vector2i] = []   # the tiles the water reaches, in the order it reaches them
var cap := 0.0                    # most tiles of water
var vol := 0.0                    # tiles of water now
var peak := 0.0                   # most tiles of water so far (the job bar's progress)
var shut := false                 # the source is shut off (storm floods: nothing to shut)
var tasks: SiteTasks
var st: int = St.FLOODING
var t := 0.0                      # seconds in the current state
var age := 0.0                    # seconds since the call came
var pay := 0
var closed := {}                  # road tiles this flood put in grid.flood_set

var water: MeshInstance3D
var _depth_img: Image
var _depth_tex: ImageTexture
var _box := Rect2i()              # the tiles the water texture covers
var _mat: ShaderMaterial
var _flow := 0.0                  # the rings out from the source, 0 to 1 (eases in and out)
var spout: CPUParticles3D
var valve: MeshInstance3D
var pumps := {}                   # task id -> {model, hose, out (outflow particles), drain (world end)}
var badge: Sprite3D
var _top := 1.0                   # the badge's height


## Where a flood from `src` goes: the first `n` tiles the water reaches (nearest first, roads sooner), or
## [] if fewer than n tiles are free for it.
static func spread_order(g: Node, src: Vector2i, n: int) -> Array[Vector2i]:
	var gr = g.grid
	var dist := {src: 0.0}
	var done := {}
	var out: Array[Vector2i] = []
	var open: Array[Vector2i] = [src]
	while not open.is_empty() and out.size() < n:
		var best := 0
		for k in range(1, open.size()):
			if float(dist[open[k]]) < float(dist[open[best]]):
				best = k
		var c: Vector2i = open[best]
		open.remove_at(best)
		if done.has(c):
			continue
		done[c] = true
		out.append(c)
		for d in gr.DIRS:
			var m: Vector2i = c + d
			if done.has(m) or not floodable(g, m):
				continue
			var step: float = (ROAD_COST if gr.is_street(m) else GROUND_COST) + g.rng.randf() * COST_JITTER
			var nd: float = float(dist[c]) + step
			if not dist.has(m) or nd < float(dist[m]):
				dist[m] = nd
				open.append(m)
	if out.size() < n:
		return []
	return out


## Water may lie on tile c: a yard or a road, not a building, pond, lake, parking lot, the station, the
## edge road, a closed tile or a fire.
static func floodable(g: Node, c: Vector2i) -> bool:
	var gr = g.grid
	if not gr.in_bounds(c) or gr.bld[gr.idx(c)] >= 0 or gr.is_burning(c):
		return false
	if gr.lake_set.has(c) or gr.lot_set.has(c) or gr.station_set.has(c) or gr.blocked_set.has(c) \
			or gr.flood_set.has(c) or gr.circle_set.has(c):
		return false
	if gr.water_at.has(c) and not gr.is_street(c):
		return false  # a pond in a yard (a hydrant's road tile is fine)
	return c.x >= 3 and c.y >= 3 and c.x < gr.w - 3 and c.y < gr.h - 3


## Plain ground beside house tiles `tiles` where the water comes out: next to the house, nearest a street.
## (-1, -1) if there is none.
static func door_of(g: Node, tiles: Array) -> Vector2i:
	var gr = g.grid
	var best := Vector2i(-1, -1)
	var best_d := 1 << 20
	for c: Vector2i in tiles:
		for d in gr.DIRS:
			var n: Vector2i = c + d
			if not floodable(g, n) or gr.is_street(n):
				continue
			var sd := _street_dist(g, n, 3)
			if sd < best_d:
				best_d = sd
				best = n
	return best if best_d <= 3 else Vector2i(-1, -1)


## Steps from tile c to the nearest street tile (straight lines), up to `most`; most + 1 if none.
static func _street_dist(g: Node, c: Vector2i, most: int) -> int:
	var gr = g.grid
	for r in range(0, most + 1):
		for d in gr.DIRS:
			var n: Vector2i = c + d * r
			if gr.in_bounds(n) and gr.is_street(n):
				return r
	return most + 1


## A kerb tile for the stopcock near the door: plain ground next to a street, not the door itself.
static func kerb_near(g: Node, door: Vector2i) -> Vector2i:
	var gr = g.grid
	var best := Vector2i(-1, -1)
	var best_d := INF
	for y in range(door.y - 3, door.y + 4):
		for x in range(door.x - 3, door.x + 4):
			var c := Vector2i(x, y)
			if c == door or not floodable(g, c) or gr.is_street(c) or _street_dist(g, c, 1) != 1:
				continue
			var dd := Vector2(c - door).length()
			if dd < best_d:
				best_d = dd
				best = c
	return best


func setup(g: Node, k: int, src: Vector2i, tiles: Array[Vector2i], house := -1, valve_at := Vector2i(-1, -1), hyd: Node3D = null) -> void:
	game = g
	grid = g.grid
	kind = k
	source = src
	order = tiles
	b = house
	hydrant = hyd
	cap = float(order.size())
	vol = D.FLOOD_STORM_START_VOL if storm_fed() else D.FLOOD_START_VOL
	peak = vol
	shut = storm_fed()
	if hydrant:
		hydrant.broken = true
	tasks = SiteTasks.new(game)
	if not shut:
		tasks.add("shut", "w_valve", valve_at, game.train_time(D.FLOOD_SHUT_TIME, "hookup"))
	var pump_cells := _pump_cells(valve_at)
	var setup_time: float = game.train_time(D.FLOOD_PUMP_SETUP, "turnout")
	for n in pump_cells.size():
		tasks.add("pump_a" if n == 0 else "pump_b", "pump", pump_cells[n], setup_time, false, true)
	_top = 1.4
	if b >= 0:
		for c in grid.building_tiles[b]:
			_top = maxf(_top, game._tile_top(grid.idx(c)) + 0.75)
	_make_water()
	_make_spout()
	if not shut and kind == Kind.PIPE:
		_make_valve(valve_at)
	_shut_work()
	_make_pumps()
	badge = Sprite3D.new()
	badge.layers = D.LABEL_LAYER
	badge.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	badge.no_depth_test = true
	badge.render_priority = 10
	badge.pixel_size = 0.009
	badge.texture = Icons.tex("t_flood", 64)
	add_child(badge)
	tasks.make_icons(self, centre() + Vector3(0.0, _top + 0.75, 0.0))
	_apply_depth()
	_place_badge()


## A storm flood: the rain feeds it, there is nothing to shut off.
func storm_fed() -> bool:
	return kind == Kind.DIP or kind == Kind.CELLAR


## Up to D.FLOOD_PUMPS tiles for the pumps: in the deep water nearest the source (the last to dry), not
## the source itself nor the stopcock's tile. (Engines never park on them: see park_spot.)
func _pump_cells(valve_at: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for c in order:
		if out.size() >= D.FLOOD_PUMPS:
			break
		if c != source and c != valve_at and not grid.water_at.has(c):
			out.append(c)
	return out


## The middle of the flood's full area, on the ground (job bar, edge arrows, the task icons).
func centre() -> Vector3:
	var s := Vector3.ZERO
	var n := mini(order.size(), maxi(1, int(ceil(cap * 0.5))))
	for k in n:
		s += game.cell_to_world(order[k])
	s /= float(n)
	return Vector3(s.x, 0.0, s.z)


## The call still needs the crews (job bar, tap target).
func open() -> bool:
	return st == St.FLOODING


## 0 = just called, 1 = done (the job bar): the tasks done and the water pumped away.
func progress() -> float:
	if not open():
		return 1.0
	var drained := 1.0 - vol / maxf(peak, 0.001)
	return clampf(tasks.progress() * 0.4 + drained * 0.6, 0.0, 1.0)


## How deep tile k of the order is, 0 to 1.
func depth_at(k: int) -> float:
	return clampf((vol - float(k)) / D.FLOOD_EDGE, 0.0, 1.0)


## Tile c is under water now.
func wet(c: Vector2i) -> bool:
	var k := order.find(c)
	return k >= 0 and vol > float(k)


## Tile c belongs to the call (a tap on it): wet water, the source, the flooded house, the stopcock or a
## pump's tile.
func covers(c: Vector2i) -> bool:
	if c == source or wet(c) or (b >= 0 and grid.bld[grid.idx(c)] == b):
		return true
	for tk: SiteTasks.Task in tasks.tasks:
		if tk.cell == c:
			return true
	return false


## Tile c is within the call's work area: D.FLOOD_SITE_NEAR tiles of the water's full area.
func near(c: Vector2i) -> bool:
	for k in order.size():
		var o: Vector2i = order[k]
		if maxi(absi(c.x - o.x), absi(c.y - o.y)) <= D.FLOOD_SITE_NEAR:
			return true
	return false


## Tiles (Chebyshev) from c to the nearest tile of the full area.
func dist_to_water(c: Vector2i) -> int:
	var best := 1 << 20
	for o in order:
		best = mini(best, maxi(absi(c.x - o.x), absi(c.y - o.y)))
	return best


## The n-th best road tile (from 1) for an engine: a plain lane tile within D.FLOOD_PARK_MAX tiles of the
## pumps' tiles (never on a task's tile: the crew must reach it), dry ones first, nearest the pumps;
## (-1, -1) if there is none.
func park_spot(n: int) -> Vector2i:
	var aims: Array[Vector2i] = []
	var work := {}
	for tk: SiteTasks.Task in tasks.tasks:
		work[tk.cell] = true
		if tk.open():
			aims.append(tk.cell)
	if aims.is_empty():
		aims.append(source)
	var found: Array = []
	var mid: Vector2i = aims[0]
	var r := D.FLOOD_PARK_MAX + 3
	for y in range(mid.y - r, mid.y + r + 1):
		for x in range(mid.x - r, mid.x + r + 1):
			var c := Vector2i(x, y)
			if not grid.in_bounds(c) or not grid.is_street(c) or grid.is_junction(c) or grid.crossing(c) != 0:
				continue
			if grid.blocked_set.has(c) or grid.water_at.has(c) or grid.station_set.has(c) or grid.lot_set.has(c) \
					or work.has(c):
				continue
			var walk := 1 << 20
			for a in aims:
				walk = mini(walk, absi(c.x - a.x) + absi(c.y - a.y))
			if walk > D.FLOOD_PARK_MAX + 2:
				continue
			found.append([walk * 2 + (3 if wet(c) else 0), c])
	if found.is_empty():
		return Vector2i(-1, -1)
	found.sort_custom(func(p, q): return p[0] < q[0])
	return found[mini(n, found.size()) - 1][1]


## The open task whose tile is c, or null (a crew sent there takes it).
func task_at(c: Vector2i) -> SiteTasks.Task:
	for tk: SiteTasks.Task in tasks.tasks:
		if tk.open() and tk.cell == c:
			return tk
	return null


## The pumps set up and running.
func pumps_running() -> int:
	var n := 0
	for tk: SiteTasks.Task in tasks.tasks:
		if tk.engine_only and tk.done:
			n += 1
	return n


## Water still pours in: the source is open, or (storm floods) it still rains.
func inflow() -> float:
	if storm_fed():
		return D.FLOOD_RAIN_INFLOW * float(grid.rain)
	return 0.0 if shut else D.FLOOD_INFLOW


func _process(delta: float) -> void:
	if not game.manual_step and game.is_playing():
		advance(delta)


## One step of the call. Called per frame, or directly by the test runner (main.step).
func advance(dt: float) -> void:
	t += dt
	match st:
		St.FLOODING:
			age += dt
			for tk in tasks.step(dt, near):
				_task_done(tk)
			_water_step(dt)
		St.CLEARED:
			if t >= D.FLOOD_CLEAR_DELAY:
				_finish()
	_looks(dt)
	_place_badge()


## The water rises with the source open; the pumps take it away (only holding it while the source runs).
func _water_step(dt: float) -> void:
	var pumped: float = pumps_running() * D.FLOOD_PUMP_RATE * game.career.mult("pump")
	var inn := inflow()
	var dv := inn - pumped
	if not storm_fed() and not shut:
		dv = maxf(dv, 0.0)  # the pumps only hold the water while it still pours in
	vol = clampf(vol + dv * dt, 0.0, cap)
	peak = maxf(peak, vol)
	_apply_depth()
	if vol <= 0.0 and inn <= 0.0:
		_clear()


func _task_done(tk: SiteTasks.Task) -> void:
	if tk.id == "shut":
		shut = true
		if hydrant and is_instance_valid(hydrant):
			hydrant.broken = false
		game.callout("Water shut off. Now pump the water away." if pumps_running() < D.FLOOD_PUMPS
			else "Water shut off: the pumps are winning now.")
		game.audio.play_at("hookup", game.cell_to_world(tk.cell))
	else:
		if pumps_running() == 1:
			game.callout("Pump running." + ("" if shut else " The water still pours in: shut it off or the pump only holds it."))
		game.audio.play_at("hookup", game.cell_to_world(tk.cell))


## Depths into the water texture and the road tiles closed to traffic.
func _apply_depth() -> void:
	for k in order.size():
		var c: Vector2i = order[k]
		var dpt := depth_at(k)
		if _depth_img:
			_depth_img.set_pixel(c.x - _box.position.x, c.y - _box.position.y, Color(dpt, 0, 0))
		if not grid.is_street(c):
			continue
		var close := dpt >= D.FLOOD_CLOSE_DEPTH
		if close and not closed.has(c):
			closed[c] = true
			grid.flood_set[c] = self
		elif not close and closed.has(c):
			closed.erase(c)
			grid.flood_set.erase(c)
	if _depth_tex:
		_depth_tex.update(_depth_img)


## The water is gone: the call pays; the pumps go a few seconds later.
func _clear() -> void:
	st = St.CLEARED
	t = 0.0
	vol = 0.0
	_apply_depth()
	tasks.show_icons(false)
	pay = maxi(D.MONEY_FLOOD_MIN, D.MONEY_FLOOD - int(D.FLOOD_PAY_DROP * maxf(0.0, age - D.FLOOD_PAY_GRACE)))
	game.incident_dir.on_flood_cleared(self)


func _finish() -> void:
	st = St.DONE
	for c in closed:
		grid.flood_set.erase(c)
	closed.clear()
	if hydrant and is_instance_valid(hydrant):
		hydrant.broken = false
	tasks.pack_props()
	game.incident_dir.on_flood_done(self)


func _exit_tree() -> void:
	if grid:
		for c in closed:
			if grid.flood_set.get(c) == self:
				grid.flood_set.erase(c)


# ---------------------------------------------------------------- looks

## The water sheet over the flood's full area, its depth from a small texture (one texel per tile).
func _make_water() -> void:
	var lo := Vector2i(1 << 20, 1 << 20)
	var hi := Vector2i(-(1 << 20), -(1 << 20))
	for c in order:
		lo = Vector2i(mini(lo.x, c.x), mini(lo.y, c.y))
		hi = Vector2i(maxi(hi.x, c.x), maxi(hi.y, c.y))
	_box = Rect2i(lo - Vector2i.ONE, hi - lo + Vector2i(3, 3))  # a dry tile all round: the edge fades out
	_depth_img = Image.create(_box.size.x, _box.size.y, false, Image.FORMAT_RF)
	_depth_img.fill(Color(0, 0, 0))
	_depth_tex = ImageTexture.create_from_image(_depth_img)
	var tile: float = game.TILE
	var corner: Vector3 = game.cell_to_world(_box.position) - Vector3(tile, 0.0, tile) * 0.5
	var size := Vector2(_box.size) * tile
	_mat = ShaderMaterial.new()
	_mat.shader = WaterShader
	_mat.set_shader_parameter("depth_tex", _depth_tex)
	_mat.set_shader_parameter("noise_texture", NoiseTex.get_tex(41, 6.0))
	_mat.set_shader_parameter("origin", Vector2(corner.x, corner.z))
	_mat.set_shader_parameter("extent", size)
	var src: Vector3 = game.cell_to_world(source)
	_mat.set_shader_parameter("source_pos", Vector2(src.x, src.z))
	var pm := PlaneMesh.new()
	pm.size = size
	pm.subdivide_width = 0
	pm.subdivide_depth = 0
	water = MeshInstance3D.new()
	water.mesh = pm
	water.material_override = _mat
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water)
	water.global_position = Vector3(corner.x + size.x * 0.5, WATER_Y, corner.z + size.y * 0.5)


## The water pouring in: out of the door (PIPE, CELLAR) or a fountain out of the hydrant (HYDRANT).
func _make_spout() -> void:
	if kind == Kind.DIP:
		return
	spout = CPUParticles3D.new()
	var at: Vector3 = game.cell_to_world(source)
	var grad := Gradient.new()
	grad.set_color(0, Color(0.72, 0.85, 1.0, 0.85))
	grad.set_color(1, Color(0.45, 0.62, 0.85, 0.0))
	spout.color_ramp = grad
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.radial_segments = 6
	sm.rings = 3
	spout.mesh = sm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	spout.material_override = m
	spout.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if kind == Kind.HYDRANT:
		spout.amount = 160
		spout.lifetime = 1.2
		spout.direction = Vector3.UP
		spout.spread = 7.0
		spout.gravity = Vector3(0.0, -9.0, 0.0)
		spout.initial_velocity_min = 4.6
		spout.initial_velocity_max = 5.6
		spout.scale_amount_min = 0.035
		spout.scale_amount_max = 0.08
		add_child(spout)
		var top: Vector3 = hydrant.global_position + hydrant.kerb_offset if hydrant else at
		spout.global_position = Vector3(top.x, 0.62, top.z)
		return
	# Out of the door: low arcs from the house wall onto the yard.
	var out := Vector3.FORWARD
	if b >= 0:
		for c in grid.building_tiles[b]:
			if absi(c.x - source.x) + absi(c.y - source.y) == 1:
				out = Vector3(source.x - c.x, 0.0, source.y - c.y)
				break
	spout.amount = 50
	spout.lifetime = 0.7
	spout.direction = (out + Vector3(0.0, 0.5, 0.0)).normalized()
	spout.spread = 28.0
	spout.gravity = Vector3(0.0, -6.0, 0.0)
	spout.initial_velocity_min = 1.2
	spout.initial_velocity_max = 2.0
	spout.scale_amount_min = 0.05
	spout.scale_amount_max = 0.12
	spout.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	var across := out.cross(Vector3.UP).abs()
	spout.emission_box_extents = across * 0.3 + Vector3(0.02, 0.05, 0.02)
	add_child(spout)
	var p: Vector3 = at - out * game.TILE * 0.45
	spout.global_position = Vector3(p.x, 0.35, p.z)


func _make_valve(at: Vector2i) -> void:
	var accent: Material = game.make_mat(Color(0.15, 0.42, 0.9))
	valve = UnitKit.make("water_valve", accent)
	add_child(valve)
	var p: Vector3 = game.cell_to_world(at)
	valve.global_position = Vector3(p.x, 0.0, p.z)
	var face: Vector3 = game.cell_to_world(source) - p  # the sign faces the house's door
	valve.basis = Basis.looking_at(_nearest_axis(Vector3(face.x, 0.0, face.z)))


## The shut-off's work look (site_tasks.gd): a crew member faces the valve's nut and turns it with a valve
## wrench, from the road side of a hydrant or the door side of the stopcock.
func _shut_work() -> void:
	var tk: SiteTasks.Task = tasks.get_task("shut")
	if tk == null:
		return
	tk.work_anim = "wrench"
	tk.tool = "wrench"
	if hydrant:
		var kerb: Vector3 = hydrant.kerb_offset
		tk.work_at = hydrant.global_position + kerb + Vector3(0.0, HYDRANT_NUT_Y, 0.0)
		tk.work_from = -Vector3(kerb.x, 0.0, kerb.z).normalized() if kerb.length() > 0.01 else Vector3.FORWARD
	elif valve:
		tk.work_at = valve.global_position + Vector3(0.0, VALVE_NUT_Y, 0.0)
		tk.work_from = -valve.global_basis.z  # (the side its sign faces: the house's door)


static func _nearest_axis(v: Vector3) -> Vector3:
	if v.length() < 0.001:
		return Vector3.FORWARD
	return Vector3(signf(v.x), 0.0, 0.0) if absf(v.x) >= absf(v.z) else Vector3(0.0, 0.0, signf(v.z))


## Each pump task's pump (shown once set up, as the task's prop) and its hose to the nearest dry road.
func _make_pumps() -> void:
	var accent: Material = game.make_mat(Color(0.85, 0.14, 0.1))
	for tk: SiteTasks.Task in tasks.tasks:
		if not tk.engine_only:
			continue
		var pump := UnitKit.make("water_pump", accent)
		add_child(pump)
		var at: Vector3 = game.cell_to_world(tk.cell)
		var jitter := Vector3(game.rng.randf_range(-0.25, 0.25), 0.0, game.rng.randf_range(-0.25, 0.25))
		pump.global_position = Vector3(at.x, 0.0, at.z) + jitter
		pump.visible = false
		tk.props.append(pump)
		var route := _drain_route(tk.cell)
		var pts := PackedVector3Array()
		for k in range(1, route.size()):
			var w: Vector3 = game.cell_to_world(route[k])
			pts.append(Vector3(w.x, 0.0, w.z))
		if not pts.is_empty():
			var away := _nearest_axis(pts[0] - pump.global_position)
			pump.basis = Basis.looking_at(away)  # (the coupling on the model's +Z, here turned toward the hose)
			pump.rotate_y(PI)
			var coupling: Vector3 = pump.global_basis.z  # the hose goes on under the outlet coupling
			pts.insert(0, pump.global_position + Vector3(coupling.x, 0.0, coupling.z).normalized() * 0.2)
		else:
			pts.append(pump.global_position)
		var drain: Vector3 = pts[pts.size() - 1]
		var hose := HoseLine.new()
		add_child(hose)
		var out := _outflow()
		add_child(out)
		out.global_position = drain + Vector3(0.0, 0.08, 0.0)
		pumps[tk.id] = {"model": pump, "hose": hose, "out": out, "pts": pts}


## Tiles from c to the nearest road tile outside the flood's full area (where a pump's hose ends at a
## drain), c first; just [c] if there is none near.
func _drain_route(c: Vector2i) -> Array[Vector2i]:
	var full := {}
	for o in order:
		full[o] = true
	var from := {c: c}
	var frontier: Array[Vector2i] = [c]
	while not frontier.is_empty():
		var x: Vector2i = frontier.pop_front()
		if x != c and grid.is_street(x) and not full.has(x):
			var route: Array[Vector2i] = [x]
			while route[0] != c:
				route.push_front(from[route[0]])
			return route
		if maxi(absi(x.x - c.x), absi(x.y - c.y)) >= DRAIN_SEARCH:
			continue
		for d in grid.DIRS:
			var n: Vector2i = x + d
			if grid.in_bounds(n) and not from.has(n) and grid.bld[grid.idx(n)] < 0 and not grid.lake_set.has(n):
				from[n] = x
				frontier.append(n)
	return [c]


## Water gushing out of a pump hose's end into the drain.
func _outflow() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = 24
	p.lifetime = 0.45
	p.direction = Vector3.UP
	p.spread = 40.0
	p.gravity = Vector3(0.0, -6.0, 0.0)
	p.initial_velocity_min = 0.8
	p.initial_velocity_max = 1.3
	p.scale_amount_min = 0.04
	p.scale_amount_max = 0.09
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.radial_segments = 6
	sm.rings = 3
	p.mesh = sm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(0.72, 0.68, 0.58)
	p.material_override = m
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.emitting = false
	return p


## The spout runs while water pours in; the pumps shake and their hoses run while they pump.
func _looks(dt: float) -> void:
	var pouring := st == St.FLOODING and inflow() > 0.0
	if spout:
		spout.emitting = pouring
	_flow = move_toward(_flow, 1.0 if pouring and not storm_fed() else 0.0, dt)
	if _mat:
		_mat.set_shader_parameter("flow", _flow)
	for id in pumps:
		var p: Dictionary = pumps[id]
		var tk: SiteTasks.Task = tasks.get_task(id)
		var on: bool = st == St.FLOODING and tk.done
		var hose: Node = p.hose
		if on or (tk.done and st == St.CLEARED):
			hose.set_line(p.pts, 1.0, on)
		else:
			hose.clear_line()
		(p.out as CPUParticles3D).emitting = on and vol > 0.0
		var model: Node3D = p.model
		if on and is_instance_valid(model) and model.visible:
			model.rotation.z = sin(Time.get_ticks_msec() * 0.06) * 0.015


func _place_badge() -> void:
	if badge == null:
		return
	badge.visible = st == St.FLOODING
	var bob := 0.08 * sin(Time.get_ticks_msec() / 1000.0 * 2.0)
	badge.global_position = centre() + Vector3(0.0, _top + 1.35 + bob, 0.0)
