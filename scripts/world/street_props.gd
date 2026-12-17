extends Node3D
## Things along the streets, built from simple shapes (scenery only: nobody uses them).
##   Props on the sidewalks, by road look (road_style.gd):
##     CITY    bus shelters with a bin (one every BUS_GAP tiles or so), benches with a bin.
##     SUBURB  letterboxes in front of houses, now and then a bench.
##     OLD     benches with a bin, flower tubs.
##   Shops: most apartment blocks downtown and in the old town (a few in the suburbs), and every
##   block with a parking lot at its door, open a shop on the ground floor
##   of the side with their door: shop windows, a striped awning and a round hanging sign
##   with a picture (bread = bakery, teddy = toys, cup = cafe, green cross = pharmacy).
##   People already walk in and out of that door. A shop goes dark once its building
##   has burnt down.
## Props keep PROP_SPACING tiles apart and away from street lamps, sign posts, hydrants, doors,
## driveways, zebras and junctions. The litter bins by the benches and bus shelters can catch
## fire (bin_fire.gd): each prop with one keeps it as "bin" and its road side as "dir".

const D = preload("res://scripts/core/game_data.gd")
const RoadStyle = preload("res://scripts/world/road_style.gd")

const PROP_SPACING := 4
const BUS_GAP := 12
const SIGN_CLEAR := 1.5  # tiles kept free round every sign post
const SHOP_CHANCE := 0.8        # downtown and old town
const SUBURB_SHOP_CHANCE := 0.3  # a corner shop now and then out in the suburbs
enum Shop { BAKERY, TOYS, CAFE, PHARMACY }
const AWNING := [Color(0.85, 0.2, 0.2), Color(0.2, 0.45, 0.9), Color(0.45, 0.28, 0.16), Color(0.15, 0.6, 0.3)]

var game: Node
var grid
var rng := RandomNumberGenerator.new()
var props: Array = []  # [{kind: String, tile: Vector2i, node: Node3D, dir: Vector2i, bin: Node3D or null}]
var shops: Array = []  # [{building: int, kind: Shop, door: Vector2i, node: Node3D}]
var _check_left := 0.0


func setup(g: Node, avoid: Dictionary) -> void:
	game = g
	grid = g.grid
	rng.seed = hash(int(g.city_seed)) ^ 0x5709
	_place_shops()
	_place_props(avoid)


func _process(delta: float) -> void:
	_check_left -= delta
	if _check_left > 0.0:
		return
	_check_left = 1.0
	update_burnt()


## Shops whose building burnt down (door tile has no fuel left) disappear.
func update_burnt() -> void:
	for s in shops:
		var gone: bool = grid.fuel[grid.idx(s.door)] <= 0.0
		(s.node as Node3D).visible = not gone


func _mat(c: Color) -> Material:
	return game.make_mat(c)


func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


func _cyl(parent: Node3D, r: float, h: float, pos: Vector3, mat: Material, segs := 12) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = segs
	cm.rings = 0
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _sphere(parent: Node3D, r: float, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = 10
	sm.rings = 5
	mi.mesh = sm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


## The road look in front of tile t (the first road within 3 tiles along d), or -1.
func _look_toward(t: Vector2i, d: Vector2i) -> int:
	for k in range(1, 4):
		var r: Vector2i = t + d * k
		if grid.is_street(r):
			return game.road_style.style[grid.idx(r)]
	return -1


# --- shops ---------------------------------------------------------------------------

func _place_shops() -> void:
	var n := 0
	for b in grid.building_names.size():
		if grid.building_is_house[b] or not game.doors.has(b):
			continue
		var door: Vector2i = game.doors[b][0]
		var d: Vector2i = grid.DIRS[game.doors[b][1]]
		var look := _look_toward(door, d)
		var at_lot: bool = grid.park_set.has(door + d)  # opens onto a parking lot: always a shop
		if not at_lot and (look < 0 or rng.randf() > (SUBURB_SHOP_CHANCE if look == RoadStyle.Style.SUBURB else SHOP_CHANCE)):
			continue
		var kind: int = n % 4
		n += 1
		var node := Node3D.new()
		node.name = "Shop%d" % b
		add_child(node)
		# The facade tiles along the door's face: same row (or column), open on that side.
		for t: Vector2i in grid.building_tiles[b]:
			if grid.garage_set.has(t):
				continue
			if (d.x != 0 and t.x != door.x) or (d.y != 0 and t.y != door.y):
				continue
			var out: Vector2i = t + d
			if grid.in_bounds(out) and grid.bld[grid.idx(out)] == b:
				continue
			_storefront(node, t, d, kind, t == door)
		shops.append({"building": b, "kind": kind, "door": door, "node": node})


## One tile of shop front on tile t's face toward d: windows, awning, and on the door
## tile the hanging sign. Sized for the ground floor of the building kit (3 m storey,
## 1.8 u): shop windows over the wall's windows, the awning just under the first-floor
## band and above the door canopy, the sign between the awning and the first floor.
func _storefront(parent: Node3D, t: Vector2i, d: Vector2i, kind: int, is_door: bool) -> void:
	var inset := D.SIDEWALK_W if game.town.squeezed_sides(t).has(grid.DIRS.find(d)) else 0.0
	var f := Node3D.new()
	parent.add_child(f)
	var face: Vector3 = game.cell_to_world(t) + Vector3(d.x, 0, d.y) * (game.TILE * 0.5 - inset)
	# The wall's width: a side squeezed back for a sidewalk (a corner tile) cuts it short,
	# so the windows and awning end where the wall does.
	var right := Vector2i(d.y, -d.x)  # local +X
	var cut_r: float = game.town.wall_inset(t, right)
	var cut_l: float = game.town.wall_inset(t, -right)
	var w: float = game.TILE - cut_r - cut_l
	f.position = face + Vector3(right.x, 0, right.y) * (cut_l - cut_r) * 0.5
	f.rotation.y = atan2(float(d.x), float(d.y))  # local +Z points out of the wall
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.62, 0.8, 0.92)
	glass.emission = Color(1.0, 0.88, 0.6)
	glass.roughness = 0.15
	game.daylight.add_night_material(glass, 1.6)
	var frame: Material = _mat(Color(0.25, 0.25, 0.27))
	if is_door:  # either side of the door (door 0.8 wide, its side windows end at 0.85)
		var k: float = w / game.TILE  # the building kit's door narrows with the squeezed wall
		for side in [-1.0, 1.0]:
			_box(f, Vector3(0.36 * k, 1.2, 0.05), Vector3(side * 0.68 * k, 0.85, 0.03), glass)
			_box(f, Vector3(0.42 * k, 0.08, 0.06), Vector3(side * 0.68 * k, 0.21, 0.03), frame)
	else:
		_box(f, Vector3(w * 0.78, 1.2, 0.05), Vector3(0, 0.85, 0.03), glass)
		_box(f, Vector3(w * 0.82, 0.08, 0.06), Vector3(0, 0.21, 0.03), frame)
	# Striped awning, sloping down and out; its low edge stays above the door canopy.
	var awn := Node3D.new()
	f.add_child(awn)
	awn.position = Vector3(0, 1.72, 0.02)
	awn.rotation.x = deg_to_rad(25.0)
	var stripes := 6
	for k in stripes:
		var col: Color = AWNING[kind] if k % 2 == 0 else Color(0.96, 0.95, 0.9)
		_box(awn, Vector3(w / stripes, 0.03, 0.45), Vector3((k + 0.5) * w / stripes - w * 0.5, 0, 0.225), _mat(col))
	_box(awn, Vector3(w, 0.09, 0.02), Vector3(0, -0.045, 0.45), _mat(AWNING[kind]))  # valance
	if is_door:
		_hanging_sign(f, kind, 0.75 * w / game.TILE)


## A round sign on an arm out of the wall above the door, `x` along the wall from the
## door's middle, a picture on both sides.
func _hanging_sign(f: Node3D, kind: int, x: float) -> void:
	var dark: Material = _mat(Color(0.2, 0.2, 0.22))
	_box(f, Vector3(0.03, 0.03, 0.6), Vector3(x, 2.22, 0.3), dark)  # arm
	var board := Node3D.new()
	f.add_child(board)
	board.position = Vector3(x, 1.98, 0.5)
	board.rotation.y = PI * 0.5  # the disc faces along the street
	var disc := _cyl(board, 0.23, 0.03, Vector3.ZERO, _mat(Color(0.97, 0.96, 0.92)), 16)
	disc.rotation.x = PI * 0.5
	var rim := _cyl(board, 0.255, 0.02, Vector3.ZERO, _mat(AWNING[kind]), 16)
	rim.rotation.x = PI * 0.5
	for side in [-1.0, 1.0]:
		var pic := Node3D.new()
		board.add_child(pic)
		pic.position = Vector3(0, 0, side * 0.025)
		pic.scale = Vector3(1.35, 1.35, 0.45)
		_picture(pic, kind)


func _picture(p: Node3D, kind: int) -> void:
	match kind:
		Shop.BAKERY:
			var loaf := _sphere(p, 0.09, Vector3(0, -0.01, 0), _mat(Color(0.78, 0.5, 0.2)))
			loaf.scale = Vector3(1.3, 0.75, 1)
			for x in [-0.04, 0.0, 0.04]:
				_box(p, Vector3(0.015, 0.06, 0.2), Vector3(x, 0.03, 0), _mat(Color(0.55, 0.32, 0.1)), Vector3(0, 0, 0.5))
		Shop.TOYS:
			var fur: Material = _mat(Color(0.72, 0.46, 0.22))
			_sphere(p, 0.08, Vector3(0, -0.02, 0), fur)
			_sphere(p, 0.035, Vector3(-0.065, 0.06, 0), fur)
			_sphere(p, 0.035, Vector3(0.065, 0.06, 0), fur)
			_sphere(p, 0.022, Vector3(0, -0.03, 0.05), _mat(Color(0.3, 0.18, 0.08)))
		Shop.CAFE:
			var cup: Material = _mat(Color(0.42, 0.26, 0.14))
			_cyl(p, 0.065, 0.11, Vector3(-0.015, -0.01, 0), cup)
			_box(p, Vector3(0.05, 0.06, 0.03), Vector3(0.07, 0.0, 0), cup)
			_box(p, Vector3(0.18, 0.02, 0.1), Vector3(0, -0.075, 0), cup)
		Shop.PHARMACY:
			var green: Material = _mat(Color(0.1, 0.62, 0.28))
			_box(p, Vector3(0.06, 0.2, 0.08), Vector3.ZERO, green)
			_box(p, Vector3(0.2, 0.06, 0.08), Vector3.ZERO, green)


# --- sidewalk props ------------------------------------------------------------------

func _place_props(avoid: Dictionary) -> void:
	var hydrants := {}
	for wp in grid.water_points:
		hydrants[wp.cell] = true
	var shop_doors := {}
	for s in shops:
		shop_doors[s.door] = true
	var cands: Array = []
	for i in grid.mat.size():
		var t: Vector2i = grid.cell_of(i)
		if grid.lot_set.has(t) or grid.lake_set.has(t) or grid.is_street(t) or avoid.has(t) or grid.mat[i] != D.Mat.YARD:
			continue
		for k in grid.walk_sides(t):
			var d: Vector2i = grid.DIRS[k]
			var r: Vector2i = t + d
			if not grid.is_street(r) or game.lamp_roads.has(r) or hydrants.has(r) or grid.crossing(r) != 0:
				continue
			if game.traffic_lights.group_at.has(r) or game.traffic_lights.entry_at.has(r):
				continue
			if _near_lot(r) or grid.walk_sides(t).size() > 1:
				continue  # never at a corner or in front of the station / hospital
			cands.append([t, d, r])
	for k in range(cands.size() - 1, 0, -1):
		var j := rng.randi_range(0, k)
		var tmp = cands[k]
		cands[k] = cands[j]
		cands[j] = tmp
	var signs: Array[Vector3] = []  # junction and one-way sign posts (signals.gd)
	for n in game.traffic_lights.get_children():
		if n.has_meta("sign"):
			signs.append((n as Node3D).global_position)
	var taken: Array[Vector2i] = []
	var buses: Array[Vector2i] = []
	var old_n := 0
	for cd in cands:
		var t: Vector2i = cd[0]
		var d: Vector2i = cd[1]
		var r: Vector2i = cd[2]
		var near := false
		for p in taken:
			if maxi(absi(p.x - t.x), absi(p.y - t.y)) < PROP_SPACING:
				near = true
				break
		for lr in game.lamp_roads:
			if maxi(absi(lr.x - r.x), absi(lr.y - r.y)) < 2:
				near = true
				break
		var spot: Vector3 = game.cell_to_world(t)
		for sp in signs:
			if Vector2(sp.x - spot.x, sp.z - spot.z).length() < SIGN_CLEAR * game.TILE:
				near = true
				break
		if near:
			continue
		var look: int = game.road_style.style[grid.idx(r)]
		var kind := ""
		match look:
			RoadStyle.Style.CITY:
				var bus_ok := true
				for b in buses:
					if maxi(absi(b.x - t.x), absi(b.y - t.y)) < BUS_GAP:
						bus_ok = false
						break
				kind = "bus_stop" if bus_ok else ("bench" if rng.randf() < 0.7 else "")
			RoadStyle.Style.SUBURB:
				var house := _house_behind(t, d)
				var roll := rng.randf()
				kind = "letterbox" if house and roll < 0.55 else ("bench" if roll > 0.82 else "")
			RoadStyle.Style.OLD:
				kind = "planter" if old_n % 2 == 0 else "bench"  # alternate: the quarter is small
				old_n += 1
		if kind == "":
			continue
		var node := Node3D.new()
		node.name = kind
		add_child(node)
		# On the inner half of the sidewalk strip, facing the road (local +Z = toward d).
		node.position = game.cell_to_world(t) + Vector3(d.x, 0, d.y) * (game.TILE * 0.5 - D.SIDEWALK_W + 0.28)
		node.rotation.y = atan2(float(d.x), float(d.y))
		var bin: Node3D = null
		match kind:
			"bus_stop":
				_bus_stop(node)
				bin = _bin(node, Vector3(-0.92, 0, 0.12))  # beside the shelter, the sign at the other end
				buses.append(t)
			"bench":
				_bench(node)
				bin = _bin(node, Vector3(0.62, 0, 0.05))
			"letterbox":
				_letterbox(node)
			"planter":
				_planter(node)
		if bin != null:
			bin.set_meta("prop", kind)  # what it stands by (bin_fire.gd's callout)
		taken.append(t)
		props.append({"kind": kind, "tile": t, "node": node, "dir": d, "bin": bin})


func _near_lot(r: Vector2i) -> bool:
	for d in grid.DIRS:
		if grid.lot_set.has(r + d):
			return true
	return game.traffic.no_stop.has(r) if game.traffic else false


## A house stands on the block behind sidewalk tile t (up to 4 tiles back, one to each side).
func _house_behind(t: Vector2i, d: Vector2i) -> bool:
	var side := Vector2i(d.y, d.x)
	for k in range(1, 5):
		for s in [-1, 0, 1]:
			var c: Vector2i = t - d * k + side * s
			if grid.in_bounds(c):
				var b: int = grid.bld[grid.idx(c)]
				if b >= 0 and grid.building_is_house[b]:
					return true
	return false


func _bench(n: Node3D) -> void:
	var wood: Material = _mat(Color(0.55, 0.35, 0.18))
	var iron: Material = _mat(Color(0.18, 0.18, 0.2))
	_box(n, Vector3(0.7, 0.04, 0.22), Vector3(0, 0.22, 0), wood)
	_box(n, Vector3(0.7, 0.16, 0.035), Vector3(0, 0.36, -0.1), wood, Vector3(-0.15, 0, 0))
	for x in [-0.3, 0.3]:
		_box(n, Vector3(0.04, 0.22, 0.2), Vector3(x, 0.11, 0), iron)


## A litter bin standing at `at` (the prop's space): its own node, so a bin fire can find it.
func _bin(n: Node3D, at: Vector3) -> Node3D:
	var b := Node3D.new()
	b.name = "Bin"
	b.position = at
	n.add_child(b)
	_cyl(b, 0.1, 0.34, Vector3(0, 0.17, 0), _mat(Color(0.16, 0.38, 0.22)))
	_cyl(b, 0.108, 0.03, Vector3(0, 0.35, 0), _mat(Color(0.12, 0.13, 0.13)))
	return b


## Litter bins that can catch fire now: [{tile, dir (toward the road), bin}] of the props
## with a bin that is not burning already.
func fire_bins() -> Array:
	var out: Array = []
	for p in props:
		if p.bin != null and not grid.bin_fire_set.has(p.tile):
			out.append(p)
	return out


func _bus_stop(n: Node3D) -> void:
	var post: Material = _mat(Color(0.3, 0.32, 0.36))
	var roof: Material = _mat(Color(0.22, 0.4, 0.62))
	var glass: Material = game.make_mat(Color(0.7, 0.85, 0.95), false, 0.45)
	_box(n, Vector3(1.4, 0.05, 0.5), Vector3(0, 1.02, 0.02), roof)
	_box(n, Vector3(1.36, 0.78, 0.025), Vector3(0, 0.55, -0.2), glass)
	for x in [-0.66, 0.66]:
		_box(n, Vector3(0.045, 1.02, 0.045), Vector3(x, 0.51, -0.2), post)
		_box(n, Vector3(0.025, 0.7, 0.4), Vector3(x, 0.55, 0.0), glass)
	_box(n, Vector3(0.9, 0.04, 0.18), Vector3(0, 0.24, -0.1), _mat(Color(0.55, 0.35, 0.18)))
	# The bus sign: a pole at the kerb end with a blue square and a white bus on it.
	_box(n, Vector3(0.04, 1.3, 0.04), Vector3(0.85, 0.65, 0.3), post)
	var plate := _box(n, Vector3(0.26, 0.26, 0.03), Vector3(0.85, 1.32, 0.3), _mat(Color(0.12, 0.35, 0.8)), Vector3(0, PI * 0.5, 0))
	plate.name = "BusSign"
	var white: Material = _mat(Color(0.97, 0.97, 0.97))
	for s in [-1.0, 1.0]:
		_box(n, Vector3(0.02, 0.09, 0.16), Vector3(0.85 + s * 0.017, 1.33, 0.3), white)
		_box(n, Vector3(0.02, 0.03, 0.03), Vector3(0.85 + s * 0.017, 1.27, 0.25), white)
		_box(n, Vector3(0.02, 0.03, 0.03), Vector3(0.85 + s * 0.017, 1.27, 0.35), white)


func _letterbox(n: Node3D) -> void:
	_box(n, Vector3(0.05, 0.42, 0.05), Vector3(0, 0.21, 0), _mat(Color(0.35, 0.25, 0.15)))
	var colors := [Color(0.85, 0.2, 0.15), Color(0.2, 0.4, 0.75), Color(0.9, 0.75, 0.2), Color(0.3, 0.3, 0.32)]
	_box(n, Vector3(0.16, 0.13, 0.24), Vector3(0, 0.48, 0), _mat(colors[rng.randi() % colors.size()]))
	_box(n, Vector3(0.012, 0.08, 0.05), Vector3(0.09, 0.53, -0.06), _mat(Color(0.85, 0.15, 0.1)))  # the flag


func _planter(n: Node3D) -> void:
	_cyl(n, 0.2, 0.26, Vector3(0, 0.13, 0), _mat(Color(0.55, 0.38, 0.25)), 10)
	var leaf: Material = _mat(Color(0.25, 0.5, 0.22))
	_sphere(n, 0.17, Vector3(0, 0.33, 0), leaf)
	var petals := [Color(0.95, 0.3, 0.45), Color(0.98, 0.85, 0.2), Color(0.95, 0.95, 0.95)]
	for k in 5:
		var a := k * TAU / 5.0
		_sphere(n, 0.04, Vector3(cos(a) * 0.12, 0.42, sin(a) * 0.12), _mat(petals[k % 3]))
