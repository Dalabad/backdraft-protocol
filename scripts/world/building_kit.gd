extends RefCounted
## Modular building kit made in Blender (tools/blender/make_building_kit.py -> assets/buildings/building_kit.glb).
## Each building tile gets ONE merged mesh assembled from kit modules: facade storeys on its
## exposed faces, a roof slab, parapets and sometimes a rooftop prop. Merging keeps one
## MeshInstance3D per tile, so the per-tile shader parameters (char_amount, heat) still work.
##
## Part ids are baked into UV2.x from the Blender material names; shaders/building.gdshader
## colours each part (wall, trim, glass, door, roof, metal, rubble, plinth).

const KIT_PATH := "res://assets/buildings/building_kit.glb"
const PARTS := ["wall", "trim", "glass", "door", "roof", "metal", "rubble", "plinth", "tiles",
	"boards", "beam", "hay", "shutter", "flowers", "dark_tiles"]
const PART_WALL := 0
const PART_TRIM := 1
const PART_METAL := 5
const PART_RUBBLE := 6  # near-black: also the inside of an open garage
const PART_TILES := 8  # pitched house roof (made here, not in the Blender kit)
const PART_BOARDS := 9
const PART_DARK_TILES := 14  # the roofs of barn and stable (made here too)
## Pitched house roofs: rise per metre across the ridge, and eave overhang.
const ROOF_PITCH := 0.5
const EAVE := 0.2
const PROPS := ["prop_ac", "prop_vents", "prop_skylight", "prop_tank"]
## Facade modules face +Z; rotation around Y for each outward direction.
const DIR_ROT := {Vector2i(0, 1): 0.0, Vector2i(1, 0): PI * 0.5, Vector2i(0, -1): PI, Vector2i(-1, 0): -PI * 0.5}

static var _modules := {}  # name -> Array of {v, n, i, part}
static var _cache := {}    # tile key -> ArrayMesh
static var farm := {}      # Vector2i -> "barn", "stable" or "farmhouse": tiles with the farm's own facades
static var barn_doors := {}  # Vector2i -> direction: a barn's second double door


static func _load() -> void:
	if not _modules.is_empty():
		return
	var scene: PackedScene = load(KIT_PATH)
	var root := scene.instantiate()
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (mi as MeshInstance3D).mesh
		var surfaces := []
		for s in mesh.get_surface_count():
			var arr := mesh.surface_get_arrays(s)
			var mat := mesh.surface_get_material(s)
			var part := PARTS.find(mat.resource_name if mat else "")
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var ind = arr[Mesh.ARRAY_INDEX]
			if ind == null or (ind as PackedInt32Array).is_empty():
				ind = PackedInt32Array(range(v.size()))
			surfaces.append({"v": v, "n": arr[Mesh.ARRAY_NORMAL], "i": ind, "part": maxi(part, 0)})
		_modules[String(mi.name)] = surfaces
	root.free()


static func has_module(name: String) -> bool:
	_load()
	return _modules.has(name)


## Deterministic per-tile hash (keeps the mission RNG untouched).
static func _h(c: Vector2i, salt: int) -> int:
	var x := (c.x * 73856093) ^ (c.y * 19349663) ^ (salt * 83492791)
	x = (x ^ (x >> 13)) * 1274126177
	return absi(x ^ (x >> 16))


## Mesh for an intact building tile.
##   exposed:   Array[Vector2i] directions with no tile of the same building
##   storeys:   whole floors (roof at storeys * floor_h)
##   door_dir:  direction of this tile's front door, or Vector2i.ZERO
##   opts:      "upper": {dir: storey} faces onto a lower part of the same building
##                        (a garage): facade from that storey up
##              "garage": dir of the garage door (one-storey garage tile, flat roof)
##              "roof":   pitched house roof {ridge_x, a0, a1, half, ends} (see _gable)
static func tile_mesh(c: Vector2i, exposed: Array, storeys: int, floor_h: float, door_dir: Vector2i, opts := {}) -> ArrayMesh:
	_load()
	var parts: Array = []  # [module name or surfaces, Transform3D]
	var key := "%s|%d|%s|%s|%s|" % [c, storeys, door_dir, opts, farm.get(c, "")]
	var top := storeys * floor_h
	var house: bool = opts.has("roof")
	var upper: Dictionary = opts.get("upper", {})
	var faces: Array = exposed.duplicate()
	for d in upper:
		if not faces.has(d):
			faces.append(d)
	for d in faces:
		var rot := Basis(Vector3.UP, DIR_ROT[d])
		if opts.has("garage"):
			parts.append([_garage_face(floor_h, d == opts.garage), Transform3D(rot, Vector3.ZERO)])
			parts.append(["parapet", Transform3D(rot, Vector3(0, top, 0))])
			continue
		for s in range(int(upper.get(d, 0)), storeys):
			parts.append([face_module(c, d, s, door_dir), Transform3D(rot, Vector3(0, s * floor_h, 0))])
		if not house:
			parts.append(["parapet", Transform3D(rot, Vector3(0, top, 0))])
	if house:
		var r: Dictionary = opts.roof
		var wooden: bool = farm.get(c, "farmhouse") != "farmhouse"
		parts.append([_gable(top, r.ridge_x, r.a0, r.a1, r.half, r.ends, wooden), Transform3D()])
		return _merged(key, parts)
	parts.append(["roof", Transform3D(Basis(), Vector3(0, top, 0))])
	if opts.has("garage"):
		return _merged(key, parts)
	# Rooftop clutter on some tiles, pushed into a corner so roof flames stay visible.
	var roll := _h(c, 5) % 100
	if roll < 45:
		var prop: String = PROPS[_h(c, 9) % PROPS.size()]
		if prop == "prop_tank" and storeys < 3:
			prop = "prop_ac"
		var off := Vector3(0.38 if _h(c, 13) % 2 == 0 else -0.38, top, 0.38 if _h(c, 17) % 2 == 0 else -0.38)
		parts.append([prop, Transform3D(Basis(Vector3.UP, PI * 0.5 * (_h(c, 21) % 4)), off)])
	for p in parts:
		key += "%s@%s;" % [p[0], p[1]]
	return _merged(key, parts)


## Facade module on face d of tile c at storey s. One style per face, kept for every storey so
## the window columns line up; the ground floor uses the style's _g variant, or the door.
static func face_module(c: Vector2i, d: Vector2i, s: int, door_dir: Vector2i) -> String:
	if farm.has(c):
		return _farm_module(c, d, s, door_dir)
	if s == 0 and d == door_dir:
		return "wall_door"
	var style := "wall_window_b" if _h(c, d.x * 3 + d.y * 7 + 11) % 3 == 0 else "wall_window_a"
	return style + ("_g" if s == 0 else "")


## The same for the farm's buildings.
static func _farm_module(c: Vector2i, d: Vector2i, s: int, door_dir: Vector2i) -> String:
	var roll := _h(c, d.x * 3 + d.y * 7 + 11 + s) % 3
	match farm[c]:
		"barn":
			if d == door_dir or barn_doors.get(c, Vector2i.ZERO) == d:
				return "wall_barn_door" if s == 0 else "wall_barn_loft"
			return "wall_barn_window" if roll == 0 else "wall_barn"
		"stable":
			return "wall_stable" if roll == 0 and d != door_dir else "wall_stable_box"
	if s == 0:
		return "wall_farm_door" if d == door_dir else "wall_farm_g"
	return "wall_farm"


## The window panes of facade module `name` (facing +Z, its storey's floor at y = 0): one
## AABB per window, from the module's glass, sorted along X. Panes split by glazing bars
## closer than WINDOW_GAP count as one window.
const WINDOW_GAP := 0.12
static var _windows := {}


static func module_windows(name: String) -> Array[AABB]:
	_load()
	if _windows.has(name):
		return _windows[name]
	var panes: Array[AABB] = []
	for s in _modules.get(name, []):
		if s.part != PARTS.find("glass"):
			continue
		var v: PackedVector3Array = s.v
		var ind: PackedInt32Array = s.i
		for t in range(0, ind.size(), 3):
			var box := AABB(v[ind[t]], Vector3.ZERO).expand(v[ind[t + 1]]).expand(v[ind[t + 2]])
			panes.append(box)
	# Merge overlapping or nearly touching panes into whole windows.
	var merged := true
	while merged:
		merged = false
		for a in panes.size():
			for b in range(a + 1, panes.size()):
				if panes[a].grow(WINDOW_GAP * 0.5).intersects(panes[b].grow(WINDOW_GAP * 0.5)):
					panes[a] = panes[a].merge(panes[b])
					panes.remove_at(b)
					merged = true
					break
			if merged:
				break
	panes.sort_custom(func(p: AABB, q: AABB) -> bool: return p.get_center().x < q.get_center().x)
	_windows[name] = panes
	return panes


## Height of a pitched roof at distance a (m) across from the ridge.
static func roof_height(top: float, half: float, a: float) -> float:
	return top + ROOF_PITCH * (half - absf(a))


## Pitched (gable) roof piece of one house tile, in tile-local coordinates.
##   ridge_x: the ridge runs along X (else along Z)
##   a0, a1:  the tile's extent across the ridge, measured from the ridge (m)
##   half:    half the house's width across the ridge (the eaves sit at +-half)
##   ends:    faces along the ridge axis that end the house: gable wall + overhang there
##   wooden:  a barn or stable: board gable, dark roof
static func _gable(top: float, ridge_x: bool, a0: float, a1: float, half: float, ends: Array, wooden := false) -> Array:
	var tiles := _surface(PART_DARK_TILES if wooden else PART_TILES)
	var wall := _surface(PART_BOARDS if wooden else PART_WALL)
	var trim := _surface(PART_TRIM)
	var ac := (a0 + a1) * 0.5
	var along := Vector2i(1, 0) if ridge_x else Vector2i(0, 1)
	var u0 := -1.0 - (EAVE if ends.has(-along) else 0.0)
	var u1 := 1.0 + (EAVE if ends.has(along) else 0.0)
	var pt := func(u: float, a: float, y: float) -> Vector3:
		return Vector3(u, y, a - ac) if ridge_x else Vector3(a - ac, y, u)
	var e0 := a0 - (EAVE if absf(a0 + half) < 0.01 else 0.0)
	var e1 := a1 + (EAVE if absf(a1 - half) < 0.01 else 0.0)
	var cuts: Array[float] = [e0]
	if a0 < -0.01 and a1 > 0.01:
		cuts.append(0.0)
	cuts.append(e1)
	for k in cuts.size() - 1:
		var s0: float = cuts[k]
		var s1: float = cuts[k + 1]
		var y0 := roof_height(top, half, s0)
		var y1 := roof_height(top, half, s1)
		_poly(tiles, [pt.call(u0, s0, y0), pt.call(u1, s0, y0), pt.call(u1, s1, y1), pt.call(u0, s1, y1)])
		# Fascia board under the roof edge, so the roof reads as a slab, not a sheet.
		for u in [u0, u1]:
			if absf(u) < 1.01:
				continue  # inner seam: the next tile's roof carries on
			_poly(trim, [pt.call(u, s0, y0 - 0.08), pt.call(u, s1, y1 - 0.08), pt.call(u, s1, y1), pt.call(u, s0, y0)])
	for s in [e0, e1]:
		var y := roof_height(top, half, s)
		if absf(absf(s) - half - EAVE) < 0.01:
			_poly(trim, [pt.call(u0, s, y - 0.08), pt.call(u1, s, y - 0.08), pt.call(u1, s, y), pt.call(u0, s, y)])
	# Gable walls: the triangle between the top storey and the roof at each end.
	for d in ends:
		var u := 1.0 if d == along else -1.0
		var pts := [pt.call(u, a0, top), pt.call(u, a1, top), pt.call(u, a1, roof_height(top, half, a1))]
		if a0 < -0.01 and a1 > 0.01:
			pts.append(pt.call(u, 0.0, roof_height(top, half, 0.0)))
		pts.append(pt.call(u, a0, roof_height(top, half, a0)))
		_poly(wall, pts)
	return [tiles, wall, trim]


## Garage door opening in a +Z garage face: half width, and height as a share of the storey.
const GARAGE_DOOR_W := 0.72
const GARAGE_DOOR_H := 0.8


## One storey of garage wall facing +Z; with_door: a dark opening for the roll-up door
## (the door itself is a separate node that rolls up, scripts/world/garage_door.gd).
static func _garage_face(floor_h: float, with_door: bool) -> Array:
	var wall := _surface(PART_WALL)
	var dark := _surface(PART_RUBBLE)
	var trim := _surface(PART_TRIM)
	_poly(wall, [Vector3(-1, 0, 1), Vector3(1, 0, 1), Vector3(1, floor_h, 1), Vector3(-1, floor_h, 1)])
	if with_door:
		var w := GARAGE_DOOR_W
		var top := floor_h * GARAGE_DOOR_H
		_poly(dark, [Vector3(-w, 0, 1.01), Vector3(w, 0, 1.01), Vector3(w, top, 1.01), Vector3(-w, top, 1.01)])
		_poly(trim, [Vector3(-w - 0.06, top, 1.02), Vector3(w + 0.06, top, 1.02), Vector3(w + 0.06, top + 0.07, 1.02), Vector3(-w - 0.06, top + 0.07, 1.02)])
	return [wall, dark, trim]


static func _surface(part: int) -> Dictionary:
	return {"v": PackedVector3Array(), "n": PackedVector3Array(), "i": PackedInt32Array(), "part": part}


## Convex polygon, both sides (so winding never matters), with flat normals.
static func _poly(surf: Dictionary, pts: Array) -> void:
	# Normal from all corners (Newell): a gable piece can start with two corners on the same
	# spot (eave height == wall top), and the first three alone would give a zero normal (unlit).
	var nrm := Vector3.ZERO
	for j in pts.size():
		var a: Vector3 = pts[j]
		var b: Vector3 = pts[(j + 1) % pts.size()]
		nrm += Vector3((a.y - b.y) * (a.z + b.z), (a.z - b.z) * (a.x + b.x), (a.x - b.x) * (a.y + b.y))
	nrm = nrm.normalized()
	var v: PackedVector3Array = surf.v
	var n: PackedVector3Array = surf.n
	var ind: PackedInt32Array = surf.i
	var base := v.size()
	var k := pts.size()
	for side in 2:
		for p in pts:
			v.append(p)
			n.append(-nrm if side == 0 else nrm)
	for t in range(1, k - 1):
		ind.append_array([base, base + t, base + t + 1])
		ind.append_array([base + k, base + k + t + 1, base + k + t])
	surf.v = v
	surf.n = n
	surf.i = ind


static func rubble_mesh() -> ArrayMesh:
	_load()
	return _merged("rubble", [["rubble", Transform3D()]])


static func _merged(key: String, parts: Array) -> ArrayMesh:
	if _cache.has(key):
		return _cache[key]
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uv2 := PackedVector2Array()
	var idx := PackedInt32Array()
	for p in parts:
		var xf: Transform3D = p[1]
		var nxf := Transform3D(xf.basis, Vector3.ZERO)
		var surfs: Array = p[0] if p[0] is Array else _modules.get(p[0], [])
		for s in surfs:
			var base := verts.size()
			var sv: PackedVector3Array = s.v
			verts.append_array(xf * sv)
			norms.append_array(nxf * (s.n as PackedVector3Array))
			var id := Vector2(float(s.part), 0.0)
			var ids := PackedVector2Array()
			ids.resize(sv.size())
			ids.fill(id)
			uv2.append_array(ids)
			for k in (s.i as PackedInt32Array):
				idx.append(base + k)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_TEX_UV2] = uv2
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_cache[key] = mesh
	return mesh
