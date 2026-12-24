extends RefCounted
## Builds the town once per mission (ground, road paint, buildings, doors, station,
## hospital, street lamps, scenery) and runs the power cuts from electrical fires.
## State the rest of the game reads (block_meshes, tile_tops, street_lamps, ...) stays on main.

const D = preload("res://scripts/core/game_data.gd")
const Districts = preload("res://scripts/core/districts.gd")
const FireGrid = preload("res://scripts/core/fire_grid.gd")
const BuildingKit = preload("res://scripts/world/building_kit.gd")
const UnitKit = preload("res://scripts/world/unit_kit.gd")
const WaterPointScript = preload("res://scripts/world/water_point.gd")
const VegetationScript = preload("res://scripts/world/vegetation.gd")
const PedestriansScript = preload("res://scripts/world/pedestrians.gd")
const SiteMarkersScript = preload("res://scripts/world/site_markers.gd")
const TrafficScript = preload("res://scripts/world/traffic.gd")
const OutskirtsScript = preload("res://scripts/world/outskirts.gd")
const FireStationScript = preload("res://scripts/world/fire_station.gd")
const HoseLineScript = preload("res://scripts/fx/hose_line.gd")
const GroundLayerScript = preload("res://scripts/world/ground_layer.gd")
const SignalsScript = preload("res://scripts/world/signals.gd")
const RoadStyle = preload("res://scripts/world/road_style.gd")
const FarmPropsScript = preload("res://scripts/world/farm_props.gd")
const StreetPropsScript = preload("res://scripts/world/street_props.gd")
const PracticeYardScript = preload("res://scripts/world/practice_yard.gd")
const AmbientFxScript = preload("res://scripts/fx/ambient_fx.gd")
const CloudFxScript = preload("res://scripts/fx/cloud_fx.gd")
## Radius (metres) of a street corner's kerb: where a block meets a junction and round the outer
## side of a bend.
const KERB_ROUND := 1.5
## A turning circle's outer kerb: an oval round its ring this much wider than the ring's own
## box, so the cars on the ring's corner tiles keep clear of it.
const CIRCLE_KERB := 1.22
const StationDecoScript = preload("res://scripts/world/station_deco.gd")
const NoiseTex = preload("res://scripts/fx/noise_tex.gd")

const TILE := D.TILE_M
const LAMP_SPACING := 4
const STEP_TILES := 150  # tiles built per frame behind the loading screen

var game: Node  # main.gd
## Power cuts from electrical fires.
var power_out := {}         # Vector2i -> true: tile without power
## The farm: wall colour per kind of building (grid.farm_buildings), and storeys.
const FARM_COLORS := {"barn": Color(0.6, 0.15, 0.1), "stable": Color(0.52, 0.34, 0.19), "farmhouse": Color(0.94, 0.9, 0.8)}
const FARM_STOREYS := {"barn": 2, "stable": 1, "farmhouse": 2}
var farm := {}              # building id -> kind
var front_walks := {}       # yard tile -> bits of FireGrid.DIRS: where a path from a front door runs on it
var lamp_flicker := {}      # OmniLight3D -> seconds of flicker left
var outage_buildings := {}  # building id -> true while its electrical fire cuts the power


func _init(g: Node) -> void:
	game = g


## Pauses between its parts while the loading screen is up (main.start_step), else runs in one go.
func build() -> void:
	var grid: FireGrid = game.grid
	game.world = Node3D.new()
	game.add_child(game.world)
	game.block_meshes.clear()
	game.fire_fx.clear()
	game.fire_lights.clear()
	game.fire_fx_keys.clear()
	game.side_fx.clear()
	game.side_fx_keys.clear()
	game.fire_labels.clear()
	game.building_labels.clear()
	game.building_heights.clear()
	game.building_mats.clear()
	var palette := [Color(0.84, 0.76, 0.62), Color(0.7, 0.77, 0.84), Color(0.86, 0.64, 0.52),
		Color(0.74, 0.82, 0.7), Color(0.9, 0.86, 0.74), Color(0.78, 0.7, 0.82),
		Color(0.93, 0.92, 0.88), Color(0.8, 0.84, 0.88), Color(0.88, 0.8, 0.66)]
	palette.shuffle()
	for b in grid.building_names.size():
		var col: Color = palette[b % palette.size()]
		game.building_mats.append(col.lightened(game.rng.randf_range(-0.06, 0.06)))
	farm = grid.farm_buildings()
	BuildingKit.farm.clear()
	BuildingKit.barn_doors.clear()
	for b: int in farm:
		game.building_mats[b] = FARM_COLORS[farm[b]]
		for c: Vector2i in grid.building_tiles[b]:
			BuildingKit.farm[c] = farm[b]
		if farm[b] == "barn":  # a second door in the middle of the south side, which the first view shows
			var south: Array = grid.building_tiles[b].filter(func(c: Vector2i) -> bool: return not grid.building_tiles[b].has(c + Vector2i(0, 1)))
			BuildingKit.barn_doors[south[south.size() / 2]] = Vector2i(0, 1)
	_plan_building_heights()
	_make_world_materials()
	game.traffic_lights = SignalsScript.new()
	game.traffic_lights.plan(game)  # junction kinds decide the road paint
	game.road_style = RoadStyle.plan(game)
	var road_mat: ShaderMaterial = game.ground_mats[D.Mat.ROAD]
	road_mat.set_shader_parameter("style_map", game.road_style.map)
	game.ground = GroundLayerScript.new()
	game.world.add_child(game.ground)
	game.ground.build(grid.w, grid.h, TILE, PackedInt32Array(grid.mat), game.ground_mats)
	await game.start_step(0.5)
	_round_corners()
	for i in grid.mat.size():
		var c := grid.cell_of(i)
		var pos: Vector3 = game.cell_to_world(c)
		_paint_road(i, c)
		if i == grid.mat.size() - 1:
			_round_circles()  # (after the last tile's sidewalks are painted)
		var blk: MeshInstance3D = null
		var b := grid.bld[i]
		if b >= 0:
			blk = MeshInstance3D.new()  # mesh assigned in _build_building_meshes (needs doors)
			blk.material_override = game.building_mat
			blk.set_instance_shader_parameter("base_color", game.building_mats[b])
			blk.position = pos
			_behind_sidewalk(blk, c)
			game.world.add_child(blk)
		game.block_meshes.append(blk)
		game.fire_fx.append(null)
		var fl := OmniLight3D.new()
		fl.light_color = Color(1.0, 0.55, 0.22)
		fl.visible = false
		game.world.add_child(fl)
		game.fire_lights.append(fl)
		game.fire_fx_keys.append("")
		for k in 4:
			game.side_fx.append(null)
			game.side_fx_keys.append("")
		var l := Label3D.new()
		l.layers = D.LABEL_LAYER  # hidden in the menu city
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.no_depth_test = true
		l.pixel_size = 0.01
		l.font_size = 56
		l.outline_size = 14
		l.visible = false
		game.world.add_child(l)
		game.fire_labels.append(l)
		if game.loading and i % STEP_TILES == STEP_TILES - 1:
			await game.start_step(lerpf(0.5, 0.7, float(i) / grid.mat.size()))
	for b in grid.building_names.size():
		var center := Vector3.ZERO
		for c in grid.building_tiles[b]:
			center += game.cell_to_world(c)
		center /= float((grid.building_tiles[b] as Array).size())
		var l := Label3D.new()
		l.layers = D.NAME_LAYER  # hidden in the menu city
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.no_depth_test = true
		l.pixel_size = 0.012
		l.font_size = 64
		l.outline_size = 16
		l.position = center + Vector3(0, game.building_heights[b] + (1.6 if grid.building_is_house[b] else 2.6), 0)
		game.world.add_child(l)
		game.building_labels.append(l)
	var avoid := _place_doors()
	_clear_hospital_entrance(avoid)
	_lay_front_walks(avoid)
	_build_building_meshes()
	_build_station()
	await game.start_step(0.74)
	_build_hospital()
	_build_street_lamps()
	for wp_info in grid.water_points:
		var wp := WaterPointScript.new()
		game.world.add_child(wp)
		wp.setup(game, wp_info.cell, wp_info.kind)
		game.water_points.append(wp)
		avoid[wp_info.cell] = true
	var statue_at: Vector2i = StationDecoScript.statue_cell(game)
	if statue_at.x >= 0:
		avoid[statue_at] = true  # kept clear for the statue (Decoration tree), bought or not
	var bbq_at: Vector2i = StationDecoScript.bbq_cell(game)
	if bbq_at.x >= 0:
		avoid[bbq_at] = true  # and for the BBQ of a pitched-roof station (the style may change)
	for c: Vector2i in grid.field_set:  # ploughed earth under the crops
		var deco: Vector4 = game.ground.get_tile(grid.idx(c), "deco")
		deco.x = FIELD
		game.ground.set_tile(grid.idx(c), "deco", deco)
	game.farm_props = FarmPropsScript.new()
	game.world.add_child(game.farm_props)
	game.farm_props.setup(game, avoid)
	game.vegetation = VegetationScript.new()
	game.world.add_child(game.vegetation)
	game.vegetation.setup(game, avoid)
	await game.start_step(0.8)
	if game.test_map:  # the debug test map has traffic but no people about
		game.pedestrians = null
	else:
		game.pedestrians = PedestriansScript.new()
		game.world.add_child(game.pedestrians)
		game.pedestrians.setup(game)
	game.traffic = TrafficScript.new()
	game.world.add_child(game.traffic)
	game.traffic.setup(game)
	await game.start_step(0.85)
	game.world.add_child(game.traffic_lights)
	game.traffic_lights.setup(game)
	game.street_props = StreetPropsScript.new()
	game.world.add_child(game.street_props)
	game.street_props.setup(game, avoid)
	game.practice_yard = PracticeYardScript.new()
	game.world.add_child(game.practice_yard)
	game.practice_yard.setup(game)
	await game.start_step(0.9)
	if not game.manual_step:  # scenery only: tests skip it
		var outskirts := OutskirtsScript.new()
		game.world.add_child(outskirts)
		outskirts.setup(game)
		if game.fx_enabled:
			game.clouds = CloudFxScript.new()
			game.world.add_child(game.clouds)
			game.clouds.setup(game)
		if game.fx_enabled and not game.test_map:
			var ambient := AmbientFxScript.new()
			game.world.add_child(ambient)
			ambient.setup(game)
	game.site_markers = SiteMarkersScript.new()
	game.world.add_child(game.site_markers)
	game.site_markers.setup(game)
	await game.start_step(0.95)
	game.hover_mesh = MeshInstance3D.new()
	var hb := BoxMesh.new()
	hb.size = Vector3(TILE, 0.15, TILE)
	game.hover_mesh.mesh = hb
	game.world.add_child(game.hover_mesh)
	game.range_mesh = MeshInstance3D.new()
	var rc := CylinderMesh.new()
	rc.height = 0.05
	game.range_mesh.mesh = rc
	game.range_mesh.material_override = game.make_mat(Color(1, 1, 1), false, 0.12)
	game.world.add_child(game.range_mesh)
	game.hose_preview = HoseLineScript.new()
	game.world.add_child(game.hose_preview)
	game._refresh_tiles()


## The fire station: one module per built bay, construction sites on the rest.
func _build_station() -> void:
	var grid: FireGrid = game.grid
	if grid.station_tiles.is_empty():
		return
	game.station = FireStationScript.new()
	game.world.add_child(game.station)
	game.station.setup(game, game.station_mgr.fleet().size())
	var deco := StationDecoScript.new()
	game.world.add_child(deco)
	deco.setup(game, game.station)
	game.station.deco = deco


## The hospital model on its lot (ambulance bays open east), with a sign and
## lights in the bays at night.
func _build_hospital() -> void:
	var grid: FireGrid = game.grid
	if grid.hospital_tiles.is_empty():
		return
	var center := Vector3.ZERO
	for c in grid.hospital_tiles:
		center += game.cell_to_world(c)
	center /= float(grid.hospital_tiles.size())
	var hs := UnitKit.make("hospital", game.make_mat(Color(0.93, 0.93, 0.92)))
	hs.position = center
	game.world.add_child(hs)
	game.hospital_center = center
	game.hospital_parked.clear()
	for bay in grid.hospital_bays:
		# The bay's ambulance, parked nose out like the one that drives off (ambulance.gd).
		var parked := Node3D.new()
		parked.position = game.cell_to_world(bay) + Vector3(D.BAY_PULL_FORWARD, 0, 0)
		parked.basis = Basis.looking_at(Vector3(1, 0, 0), Vector3.UP)
		parked.add_child(UnitKit.make("ambulance", game.make_mat(Color(0.95, 0.95, 0.95))))
		game.world.add_child(parked)
		game.hospital_parked[bay] = parked
		var inside := OmniLight3D.new()
		inside.light_color = Color(0.85, 0.92, 1.0)
		inside.omni_range = 5.0
		inside.position = Vector3(center.x, D.BAY_DOOR_TOP - 0.4, game.cell_to_world(bay).z)
		game.world.add_child(inside)
		game.daylight.add_night_light(inside, 1.6)
	var l := Label3D.new()
	l.layers = D.NAME_LAYER  # hidden in the menu city
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.pixel_size = 0.012
	l.font_size = 56
	l.outline_size = 14
	l.text = "world.sign.hospital"  # Label3D translates it, also when the language changes
	l.modulate = Color(0.6, 0.8, 1.0)
	l.position = center + Vector3(0, D.HOSPITAL_TOP + 2.8, 0)
	game.world.add_child(l)


## Road tile c is a junction or touches one.
func _by_junction(c: Vector2i) -> bool:
	var grid: FireGrid = game.grid
	for d in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if grid.is_junction(c + d):
			return true
	return false


## Lamp posts on the kerb, spread along the roads (at least LAMP_SPACING tiles apart),
## the arm reaching over the road. They come on at dusk.
func _build_street_lamps() -> void:
	var grid: FireGrid = game.grid
	game.street_lamps.clear()
	game.lamp_roads.clear()
	power_out.clear()
	lamp_flicker.clear()
	outage_buildings.clear()
	var picked: Array[Vector2i] = []
	for i in grid.mat.size():
		var c := grid.cell_of(i)
		if grid.mat[i] != D.Mat.ROAD or grid.lot_set.has(c) or grid.park_set.has(c) or grid.water_at.has(c):
			continue
		if _by_junction(c):
			continue  # the corners belong to the signs
		if grid.track_set.has(c):
			continue  # no lamps on a field path
		# Kerb side: a yard or building next to it (prefer the side facing the camera's view).
		var kerb := Vector2i.ZERO
		for d in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0)]:
			var n: Vector2i = c + d
			if grid.in_bounds(n) and grid.mat[grid.idx(n)] != D.Mat.ROAD and not grid.island_set.has(n):
				kerb = d
				break
		if kerb == Vector2i.ZERO:
			continue
		var near := false
		for p in picked:
			if maxi(absi(p.x - c.x), absi(p.y - c.y)) < LAMP_SPACING:
				near = true
				break
		if near:
			continue
		picked.append(c)
		game.lamp_roads[c] = true
		var bulb := StandardMaterial3D.new()
		bulb.albedo_color = Color(1.0, 0.92, 0.7)
		bulb.emission = Color(1.0, 0.85, 0.55)
		var lamp := UnitKit.make("street_lamp", bulb)
		# Stand at the kerb edge; the arm (-Z) points back over the road.
		# On the sidewalk, just behind the kerb.
		lamp.position = game.cell_to_world(c) + Vector3(kerb.x, 0, kerb.y) * (TILE * 0.5 + 0.18)
		lamp.rotation.y = atan2(float(kerb.x), float(kerb.y))
		game.world.add_child(lamp)
		game.daylight.add_night_material(bulb, 4.0)
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.85, 0.6)
		l.omni_range = 5.5
		l.omni_attenuation = 1.2
		l.position = lamp.position - Vector3(kerb.x, 0, kerb.y) * 0.55 + Vector3(0, 2.0, 0)
		game.world.add_child(l)
		l.set_meta("cell", c)
		l.set_meta("power", 1.0)
		l.set_meta("power_target", 1.0)
		l.set_meta("bulb", bulb)
		game.daylight.add_night_light(l, 1.8)
		game.street_lamps.append(l)


## Electrical fires cut the power within POWER_OUTAGE_RADIUS tiles: street lamps
## there flicker and go dark, building windows go dark. When no electrical fire
## is left nearby, the power comes back (lamps flicker on again). Every sim tick.
func update_power() -> void:
	var grid: FireGrid = game.grid
	var out := {}
	var hit := {}
	var r := D.POWER_OUTAGE_RADIUS
	var ri := int(ceil(r))
	for i in grid.intensity.size():
		if grid.intensity[i] <= 0.0 or grid.ftype[i] != D.Fire.ELECTRIC:
			continue
		var c := grid.cell_of(i)
		if grid.bld[i] >= 0:
			hit[grid.bld[i]] = true
		for y in range(c.y - ri, c.y + ri + 1):
			for x in range(c.x - ri, c.x + ri + 1):
				var n := Vector2i(x, y)
				if grid.in_bounds(n) and Vector2(n - c).length() <= r:
					out[n] = true
	for b in hit:
		if not outage_buildings.has(b):
			game.callout(tr("radio.power_out") % grid.building_names[b], "fire_electric", null, grid.building_tiles[b][0])
	for b in outage_buildings:
		if not hit.has(b):
			game.callout(tr("radio.power_back") % grid.building_names[b], "st_ready", null, grid.building_tiles[b][0])
	outage_buildings = hit
	# Windows: only touch tiles whose state changed.
	for i in game.block_meshes.size():
		var blk: MeshInstance3D = game.block_meshes[i]
		if blk == null:
			continue
		var c := grid.cell_of(i)
		if out.has(c) != power_out.has(c):
			blk.set_instance_shader_parameter("power", 0.0 if out.has(c) else 1.0)
	power_out = out
	# Lamps: flicker into the new state.
	for l in game.street_lamps:
		var want := 0.0 if out.has(l.get_meta("cell")) else 1.0
		if want != float(l.get_meta("power_target")):
			l.set_meta("power_target", want)
			lamp_flicker[l] = D.POWER_FLICKER_TIME


## Lamp flicker while the power drops or returns (sim time, so tests see it too).
func tick_power(delta: float) -> void:
	for l in lamp_flicker.keys():
		var left: float = lamp_flicker[l] - delta
		var pw: float
		if left <= 0.0:
			lamp_flicker.erase(l)
			pw = l.get_meta("power_target")
		else:
			lamp_flicker[l] = left
			pw = 1.0 if randf() < 0.5 else 0.0
		l.set_meta("power", pw)
		(l.get_meta("bulb") as Material).set_meta("power", pw)


## The few apartment blocks that are built tall: at most D.TALL_SHARE of the blocks big
## enough (D.TALL_MIN_TILES), at least one, no two closer than D.TALL_MIN_GAP tiles
## (centre to centre), so they stand alone round the town and never form a wall that
## hides the streets. Picked with a hash of the town seed, not game.rng, so the rest of
## the town stays as it was.
func _tall_buildings() -> Dictionary:
	var grid: FireGrid = game.grid
	var cands: Array = []
	var blocks := 0
	for b in grid.building_names.size():
		if grid.building_is_house[b]:
			continue
		blocks += 1
		var tiles: Array = grid.building_tiles[b]
		if tiles.size() >= D.TALL_MIN_TILES:
			var mid := Vector2.ZERO
			for c in tiles:
				mid += Vector2(c)
			cands.append({"b": b, "at": mid / tiles.size(), "key": BuildingKit._h(tiles[0], 41)})
	cands.sort_custom(func(x, y): return x.key < y.key)
	var want := maxi(1, int(round(blocks * D.TALL_SHARE)))
	var out := {}
	var picked: Array[Vector2] = []
	for cd in cands:
		if out.size() >= want:
			break
		var ok := true
		for p in picked:
			if maxf(absf(p.x - cd.at.x), absf(p.y - cd.at.y)) < D.TALL_MIN_GAP:
				ok = false
				break
		if ok:
			out[cd.b] = true
			picked.append(cd.at)
	return out


const VILLAGE_STOREYS := 2  # the most a building in a village has


## Storeys and roof shapes. Apartment blocks: 2-3 storeys (big ones 3), flat roofs; a few
## big blocks, scattered over the town (_tall_buildings), are tall: D.TALL_STOREYS, high
## enough to need the ladder truck. Houses: 1-2 storeys under a pitched roof, ridge along
## the longer side; garages: 1 storey. In a town of villages nothing is higher than VILLAGE_STOREYS.
func _plan_building_heights() -> void:
	var grid: FireGrid = game.grid
	var low: bool = not game.test_map and Districts.is_villages(game.district, game.city_seed)
	var tall := {} if low else _tall_buildings()
	game.tile_storeys = PackedInt32Array()
	game.tile_storeys.resize(grid.mat.size())
	game.tile_tops = PackedFloat32Array()
	game.tile_tops.resize(grid.mat.size())
	game.house_roofs.clear()
	game.house_tiles.clear()
	for b in grid.building_names.size():
		var tiles: Array = grid.building_tiles[b]
		var storeys: int
		if grid.building_is_house[b]:
			storeys = game.rng.randi_range(1, 2)
			storeys = FARM_STOREYS.get(farm.get(b, ""), storeys)
		elif tall.has(b):
			storeys = game.rng.randi_range(D.TALL_STOREYS[0], D.TALL_STOREYS[1])
		elif tiles.size() >= 12:
			storeys = 3
			game.rng.randi()  # keeps the random stream as it was, so the rest of the town comes out unchanged
		else:
			storeys = game.rng.randi_range(2, 3)
		if low:
			storeys = mini(storeys, VILLAGE_STOREYS)
		var top: float = game.FLOOR_HEIGHT * storeys
		var highest := top
		var body: Array[Vector2i] = []
		for c in tiles:
			if grid.garage_set.has(c):
				game.tile_storeys[grid.idx(c)] = 1
				game.tile_tops[grid.idx(c)] = game.FLOOR_HEIGHT
			else:
				game.tile_storeys[grid.idx(c)] = storeys
				game.tile_tops[grid.idx(c)] = top
				body.append(c)
		if grid.building_is_house[b]:
			var lo := body[0]
			var hi := body[0]
			for c in body:
				lo = Vector2i(mini(lo.x, c.x), mini(lo.y, c.y))
				hi = Vector2i(maxi(hi.x, c.x), maxi(hi.y, c.y))
			var size := hi - lo + Vector2i.ONE
			var ridge_x := size.x > size.y or (size.x == size.y and BuildingKit._h(lo, 31) % 2 == 0)
			var across := size.y if ridge_x else size.x
			var half := across * TILE * 0.5
			var mid := (Vector2(lo + hi) * 0.5)
			for c in body:
				var a := ((c.y - mid.y) if ridge_x else (c.x - mid.x)) * TILE
				game.house_roofs[c] = {"ridge_x": ridge_x, "a0": a - TILE * 0.5, "a1": a + TILE * 0.5, "half": half}
				game.house_tiles[c] = true
				game.tile_tops[grid.idx(c)] = BuildingKit.roof_height(top, half, a)
			highest = BuildingKit.roof_height(top, half, 0.0)
		game.building_heights.append(highest)
	var seen := {}
	game.pick_heights.clear()
	for i in grid.mat.size():
		if grid.bld[i] >= 0 and not seen.has(game.tile_tops[i]):
			seen[game.tile_tops[i]] = true
			game.pick_heights.append(game.tile_tops[i])
	game.pick_heights.append(game.RUBBLE_TOP)  # rubble
	game.pick_heights.sort()
	game.pick_heights.reverse()


## One door per building, on the outside face whose yard tile is closest to a road
## (never on a garage). Garages get their door on the face nearest a road.
## Returns the tiles in front of doors and garage doors (kept free of trees).
func _place_doors() -> Dictionary:
	var grid: FireGrid = game.grid
	game.doors.clear()
	game.garage_doors.clear()
	var avoid := {}
	var garage_dist := {}  # garage tile -> road distance from its door
	var face_of := {Vector2i(1, 0): 0, Vector2i(-1, 0): 1, Vector2i(0, 1): 2, Vector2i(0, -1): 3}
	# Distance of every tile to the nearest road (steps, ignoring obstacles).
	var road_dist := PackedInt32Array()
	road_dist.resize(grid.mat.size())
	road_dist.fill(-1)
	var queue: Array[Vector2i] = []
	for i in grid.mat.size():
		if grid.mat[i] == D.Mat.ROAD:
			road_dist[i] = 0
			queue.append(grid.cell_of(i))
	var head := 0
	while head < queue.size():
		var c := queue[head]
		head += 1
		for d in FireGrid.DIRS:
			var n: Vector2i = c + d
			if grid.in_bounds(n) and road_dist[grid.idx(n)] < 0:
				road_dist[grid.idx(n)] = road_dist[grid.idx(c)] + 1
				queue.append(n)
	for b in grid.building_names.size():
		var best_d := 9999
		var best: Array = []
		for c in grid.building_tiles[b]:
			var garage: bool = grid.garage_set.has(c)
			var g_best := 9999
			for d in FireGrid.DIRS:
				var n: Vector2i = c + d
				if not grid.in_bounds(n) or grid.mat[grid.idx(n)] == D.Mat.BUILDING:
					continue
				var dist := road_dist[grid.idx(n)]
				if grid.park_set.has(n) and not garage:
					dist = -1  # a shop opens onto its parking lot
				if garage:
					if dist < g_best:
						g_best = dist
						game.garage_doors[c] = d
				elif dist < best_d:
					best_d = dist
					best = [c, face_of[d], n]
			if garage and game.garage_doors.has(c):
				garage_dist[c] = g_best
		if best.is_empty():
			continue
		game.doors[b] = [best[0], best[1]]
		avoid[best[2]] = true
	# A two-tile garage has one door: on the half nearer the road (the back half is the
	# inside, where the car stands).
	for c: Vector2i in garage_dist.keys():
		for d in FireGrid.DIRS:
			var n: Vector2i = c + d
			if garage_dist.has(n) and grid.bld[grid.idx(n)] == grid.bld[grid.idx(c)] \
					and (garage_dist[n] < garage_dist[c] or (garage_dist[n] == garage_dist[c] and n < c)):
				game.garage_doors.erase(c)
				break
	for c: Vector2i in game.garage_doors:
		avoid[c + game.garage_doors[c]] = true
	for c: Vector2i in BuildingKit.barn_doors:
		avoid[c + BuildingKit.barn_doors[c]] = true
	return avoid


## Assemble each building tile from the Blender kit: facades on exposed faces, roof, parapets.
func _build_building_meshes() -> void:
	var grid: FireGrid = game.grid
	game.block_intact.clear()
	game.block_rubble = PackedByteArray()
	game.block_rubble.resize(grid.mat.size())
	for i in grid.mat.size():
		var blk: MeshInstance3D = game.block_meshes[i]
		game.block_intact.append(kit_mesh(i) if blk else null)
		if blk:
			blk.mesh = game.block_intact[i]


## Intact mesh for building tile i. A face is exposed if the neighbour is not part of the
## same building, or has burnt out (so the wall behind a collapsed tile is closed).
func kit_mesh(i: int) -> Mesh:
	var grid: FireGrid = game.grid
	var dir_of_face := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var b := grid.bld[i]
	var c := grid.cell_of(i)
	var storeys: int = game.tile_storeys[i]
	var exposed: Array = []
	var upper := {}  # faces onto a lower intact part of the same building (a garage)
	for d in FireGrid.DIRS:
		var n: Vector2i = c + d
		if not grid.in_bounds(n) or grid.bld[grid.idx(n)] != b or grid.fuel[grid.idx(n)] <= 0.0:
			exposed.append(d)
		elif game.tile_storeys[grid.idx(n)] < storeys:
			upper[d] = game.tile_storeys[grid.idx(n)]
	var door_dir := Vector2i.ZERO
	if game.doors.has(b) and game.doors[b][0] == c:
		door_dir = dir_of_face[game.doors[b][1]]
	var opts := {}
	if not upper.is_empty():
		opts.upper = upper
	if grid.garage_set.has(c):
		opts.garage = game.garage_doors.get(c, Vector2i.ZERO)
	elif game.house_roofs.has(c):
		# Gable ends where the house stops along the ridge (or a tile there has collapsed).
		var roof: Dictionary = game.house_roofs[c].duplicate()
		var along := Vector2i(1, 0) if roof.ridge_x else Vector2i(0, 1)
		roof.ends = []
		for d in [along, -along]:
			var n: Vector2i = c + d
			if not game.house_tiles.has(n) or grid.fuel[grid.idx(n)] <= 0.0:
				roof.ends.append(d)
		opts.roof = roof
	return BuildingKit.tile_mesh(c, exposed, storeys, game.FLOOR_HEIGHT, door_dir, opts)


## A building tile just collapsed: close the walls of its intact neighbours.
func on_tile_collapsed(i: int) -> void:
	var grid: FireGrid = game.grid
	var c := grid.cell_of(i)
	game.audio.play_at("collapse", game.cell_to_world(c))
	for d in FireGrid.DIRS:
		var n: Vector2i = c + d
		if not grid.in_bounds(n):
			continue
		var j := grid.idx(n)
		if game.block_meshes[j] != null and grid.bld[j] == grid.bld[i] and grid.fuel[j] > 0.0:
			game.block_intact[j] = kit_mesh(j)
			(game.block_meshes[j] as MeshInstance3D).mesh = game.block_intact[j]


## A building tile that fronts a road gives up the outer metre to the sidewalk:
## squeeze its mesh back from those edges (the back edge stays put).
func _behind_sidewalk(blk: Node3D, c: Vector2i) -> void:
	var grid: FireGrid = game.grid
	var sc := Vector3.ONE
	var off := Vector3.ZERO
	var k := D.SIDEWALK_W / TILE  # share of the tile given up per side
	for i in squeezed_sides(c):
		var d: Vector2i = FireGrid.DIRS[i]
		if d.x != 0:
			sc.x -= k
			off.x -= d.x * D.SIDEWALK_W * 0.5
		else:
			sc.z -= k
			off.z -= d.y * D.SIDEWALK_W * 0.5
	blk.scale = sc
	blk.position += off


## How far the wall of building tile c on its side toward d stands back from the tile
## edge: SIDEWALK_W where that side is squeezed for a sidewalk (see _behind_sidewalk), else 0.
func wall_inset(c: Vector2i, d: Vector2i) -> float:
	return D.SIDEWALK_W if squeezed_sides(c).has(FireGrid.DIRS.find(d)) else 0.0


## The windows on face d of building tile c at storey s, in world space: [{centre, size, face}],
## size = (width, height) of the glass. Empty when that face shows no windows there.
func windows_at(c: Vector2i, d: Vector2i, s: int) -> Array:
	var grid: FireGrid = game.grid
	var i := grid.idx(c)
	var blk = game.block_meshes[i]
	if blk == null:
		return []
	var b := grid.bld[i]
	var dir_of_face := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var door_dir := Vector2i.ZERO
	if game.doors.has(b) and game.doors[b][0] == c:
		door_dir = dir_of_face[game.doors[b][1]]
	var xf: Transform3D = (blk as Node3D).global_transform \
		* Transform3D(Basis(Vector3.UP, BuildingKit.DIR_ROT[d]), Vector3(0, s * game.FLOOR_HEIGHT, 0))
	var out := []
	for w: AABB in BuildingKit.module_windows(BuildingKit.face_module(c, d, s, door_dir)):
		var front := Vector3(w.get_center().x, w.get_center().y, w.end.z)  # the outermost glass
		var wc := xf * front
		var x_end := xf * (front + Vector3(w.size.x * 0.5, 0, 0))
		out.append({"centre": wc, "size": Vector2(wc.distance_to(x_end) * 2.0, w.size.y * xf.basis.y.length()),
			"face": Vector3(d.x, 0, d.y)})
	return out


## A random point on the floor inside building tile c, at least `margin` metres in from
## its walls (the sidewalk strip of a squeezed side is outside the building).
func indoor_spot(c: Vector2i, margin := 0.3) -> Vector3:
	var lo := Vector2(-TILE * 0.5, -TILE * 0.5)
	var hi := Vector2(TILE * 0.5, TILE * 0.5)
	for i in squeezed_sides(c):
		var d: Vector2i = FireGrid.DIRS[i]
		if d.x > 0:
			hi.x -= D.SIDEWALK_W
		elif d.x < 0:
			lo.x += D.SIDEWALK_W
		elif d.y > 0:
			hi.y -= D.SIDEWALK_W
		else:
			lo.y += D.SIDEWALK_W
	var at := Vector2.ZERO
	for k in 2:
		var a := lo[k] + margin
		var b := hi[k] - margin
		at[k] = randf_range(a, b) if a < b else (lo[k] + hi[k]) * 0.5
	return game.cell_to_world(c) + Vector3(at.x, 0.0, at.y)


## Sides of building tile c squeezed back for a sidewalk: those that front a road, and
## any outer side lined up with one that does (along the same edge of the building), so
## a wall stays straight where only part of it fronts the road.
func squeezed_sides(c: Vector2i) -> Array[int]:
	var grid: FireGrid = game.grid
	var out: Array[int] = grid.walk_sides(c)
	var b: int = grid.bld[grid.idx(c)]
	var outside := func(t: Vector2i, d: Vector2i) -> bool:
		var n: Vector2i = t + d
		return not grid.in_bounds(n) or grid.bld[grid.idx(n)] != b
	for k in FireGrid.DIRS.size():
		var d: Vector2i = FireGrid.DIRS[k]
		if out.has(k) or b < 0 or not outside.call(c, d):
			continue
		for s in [Vector2i(d.y, d.x), Vector2i(-d.y, -d.x)]:  # along the edge, both ways
			var t: Vector2i = c + s
			var hit := false
			while grid.in_bounds(t) and grid.bld[grid.idx(t)] == b and outside.call(t, d):
				if grid.walk_sides(t).has(k):
					hit = true
					break
				t += s
			if hit:
				out.append(k)
				break
	return out


## The path round the station is as wide as a sidewalk and runs along the station's lot
## and yard, meeting the street's sidewalk where it reaches a road: walk_edges for path
## tile c. At an inside bend (no lot beside it, only across the corner) just that corner.
func _path_edges(c: Vector2i) -> Vector4:
	var grid: FireGrid = game.grid
	var by_lot := func(t: Vector2i) -> bool:
		return grid.lot_set.has(t) or grid.station_set.has(t) or grid.yard_set.has(t)
	var we := Vector4.ZERO
	for k in FireGrid.DIRS.size():
		var n: Vector2i = c + FireGrid.DIRS[k]
		if by_lot.call(n) or grid.is_street(n):
			we[k] = 1.0
	if we != Vector4.ZERO:
		return we
	for kx in [0, 1]:
		for ky in [2, 3]:
			if by_lot.call(c + FireGrid.DIRS[kx] + FireGrid.DIRS[ky]):
				we[kx] = 2.0
				we[ky] = 2.0
				return we
	return Vector4.ONE


## Rounded kerbs (ground.gdshader): at every point where four tiles meet and the kerb turns a
## corner, each of the four tiles gets that corner's code (ground "corners", one channel per
## tile corner: +X+Z, -X+Z, +X-Z, -X-Z). The whole part is 1..4 when the street is the one tile
## of the four (the outer side of a bend: the sidewalk rounds the road's corner) and 5..8 when
## it takes three (a block's corner at a junction: the road rounds into it); minus 1 or 5 it is that odd tile's quadrant from the point, in the same order.
## The fraction times 4 is the kerb's radius in metres. Round turning circles the ovals of
## _round_circles take over.
func _round_corners() -> void:
	var grid: FireGrid = game.grid
	# The four tiles round a point, by quadrant: +X+Z, -X+Z, +X-Z, -X-Z.
	var quad: Array[Vector2i] = [Vector2i(0, 0), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(-1, -1)]
	var points := {}  # corner point -> its code (radius added below)
	for y in grid.h + 1:
		for x in grid.w + 1:
			var at := Vector2i(x, y)
			var odd := -1
			var streets := 0
			for q in 4:
				if grid.is_street(at + quad[q]):
					streets += 1
			if streets != 1 and streets != 3:
				continue
			for q in 4:
				if grid.is_street(at + quad[q]) == (streets == 1):
					odd = q
			var o: Vector2i = at + quad[odd]
			var by_ring := false
			for q in 4:
				by_ring = by_ring or grid.circle_set.has(at + quad[q])
			if by_ring:
				continue
			var code := 0.0
			if streets == 1:
				# The two tiles beside the street's corner must have its sidewalks, and the one
				# across the corner be no paved ground (a lot's driveway) for the sidewalk to round onto.
				var across: Vector2i = at + quad[odd ^ 3]
				var ok := not grid.in_bounds(across) or grid.mat[grid.idx(across)] != D.Mat.ROAD
				for nq in [odd ^ 1, odd ^ 2]:
					var n: Vector2i = at + quad[nq]
					if not grid.in_bounds(n) or not grid.walk_sides(n).has(FireGrid.DIRS.find(o - n)):
						ok = false
				if not ok:
					continue
				code = 1 + odd
			else:
				var sides := grid.walk_sides(o)
				if not (sides.has(FireGrid.DIRS.find(at + quad[odd ^ 1] - o)) and sides.has(FireGrid.DIRS.find(at + quad[odd ^ 2] - o))):
					continue
				code = 5 + odd
			points[at] = code
	# Two rounded corners a tile apart (a street that jogs aside): half a tile each, so their
	# curves meet instead of overlapping.
	var codes := {}
	for at: Vector2i in points:
		var r := KERB_ROUND
		for d in FireGrid.DIRS:
			if points.has(at + d):
				r = minf(r, TILE * 0.5)
		for q in 4:
			var t: Vector2i = at + quad[q]
			if grid.in_bounds(t):
				var v: Vector4 = codes.get(t, Vector4.ZERO)
				v[3 - q] = points[at] + r * 0.25  # the point is the tile's opposite corner
				codes[t] = v
	for t: Vector2i in codes:
		game.ground.set_tile(grid.idx(t), "corners", codes[t])


## Turning circles (ground.gdshader): one oval kerb round each ring, wider than the ring's box
## by CIRCLE_KERB, which the shader joins smoothly to the streets leading in. Every ring tile and
## every tile round it but the streets and the island gets the oval (ground "circle": its centre
## from the tile's centre, and its two radii, in metres; the streets leading in get it with the
## second radius negative). Round it every tile takes the kerb from the same shape: the streets
## (ground "street": 1 on every street tile but the ring's) joined to the oval. The island's tiles
## get its own oval (the size of the island, both radii negative): a lawn inside the kerb ring
## (signals.gd), road outside it.
func _round_circles() -> void:
	var grid: FireGrid = game.grid
	for ci in grid.circles:
		var tiles: Array = ci.tiles
		var lo: Vector2i = tiles[0]
		var hi: Vector2i = tiles[0]
		for t: Vector2i in tiles:
			lo = Vector2i(mini(lo.x, t.x), mini(lo.y, t.y))
			hi = Vector2i(maxi(hi.x, t.x), maxi(hi.y, t.y))
		var mid: Vector3 = (game.cell_to_world(lo) + game.cell_to_world(hi)) * 0.5
		var radii := Vector2(hi - lo + Vector2i.ONE) * TILE * 0.5 * CIRCLE_KERB
		for y in range(lo.y - 1, hi.y + 2):
			for x in range(lo.x - 1, hi.x + 2):
				var t := Vector2i(x, y)
				if not grid.in_bounds(t):
					continue
				var i := grid.idx(t)
				var off: Vector3 = mid - game.cell_to_world(t)
				if grid.is_street(t) and not grid.circle_set.has(t):
					game.ground.set_tile(i, "circle", Vector4(off.x, off.z, radii.x, -radii.y))
					continue
				if grid.island_set.has(t):
					var half := Vector2(hi - lo - Vector2i.ONE) * TILE * 0.5  # the island: the ring's box less a tile all round
					game.ground.set_tile(i, "circle", Vector4(off.x, off.z, -half.x, -half.y))
					continue
				game.ground.set_tile(i, "circle", Vector4(off.x, off.z, radii.x, radii.y))
	for i in grid.mat.size():
		var c := grid.cell_of(i)
		if grid.is_street(c) and not grid.circle_set.has(c) or grid.dirt_set.has(c):  # (a footpath joins the field path)
			game.ground.set_tile(i, "street", 1.0)


## Tile c shows a field path or a footpath: a tile of it, or grass beside one that has no sidewalk.
func _on_track(c: Vector2i) -> bool:
	var grid: FireGrid = game.grid
	if grid.track_set.has(c) or grid.dirt_set.has(c):
		return true
	if grid.track_set.is_empty() or grid.is_street(c) or grid.bld[grid.idx(c)] >= 0 or not grid.walk_sides(c).is_empty():
		return false
	for y in range(-1, 2):
		for x in range(-1, 2):
			if grid.track_set.has(c + Vector2i(x, y)) or grid.dirt_set.has(c + Vector2i(x, y)):
				return true
	return false


## Road markings for tile c (drawn by ground.gdshader): a dashed centre line
## between the two lanes, solid edge lines along the kerb, and zebra crossings
## on the road tiles that lead into a junction. Junctions stay plain.
func _paint_road(i: int, c: Vector2i) -> void:
	var grid: FireGrid = game.grid
	if _on_track(c):
		game.ground.set_tile(i, "deco", Vector4(0, 0, 0, 4.0))
		return
	var sides := grid.walk_sides(c)
	if not sides.is_empty():
		var we := Vector4.ZERO
		for k in sides:
			we[k] = 1.0
		game.ground.set_tile(i, "walk_edges", we)
	if grid.path_set.has(c):
		game.ground.set_tile(i, "walk_edges", _path_edges(c))
		return
	if grid.yard_set.has(c):
		# The station's practice yard: concrete, with a keep-clear band where it meets the road,
		# and the sidewalk running on across its mouth.
		var at_road: bool = grid.is_street(c + grid.STATION_DOOR)
		if at_road:
			var we := Vector4.ZERO
			we[FireGrid.DIRS.find(grid.STATION_DOOR)] = 1.0
			game.ground.set_tile(i, "walk_edges", we)
		game.ground.set_tile(i, "deco", Vector4(0, 0, 0, 2.0 if at_road else 1.0))
		return
	if grid.park_set.has(c):
		_paint_park(i, c)
		return
	if grid.mat[grid.idx(c)] != D.Mat.ROAD or grid.lot_set.has(c):
		return
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var edges := [0.0, 0.0, 0.0, 0.0]
	var lx: int = grid.lane_h(c)
	var ly: int = grid.lane_v(c)
	var junction := lx != 0 and ly != 0
	var zebra := float(grid.crossing(c)) if game.traffic_lights.zebra_at.has(c) else 0.0
	if zebra == 0.0 and not junction and not grid.circle_set.has(c):
		# The line between the two lanes: on the edge toward the other lane of the road
		# (a one-way street has one lane: both its edges are kerbs, painted below).
		if lx != 0:
			edges[2 if grid.lane_h(c + Vector2i(0, 1)) != 0 else 3] = 1.0
		elif ly != 0:
			edges[0 if grid.lane_v(c + Vector2i(1, 0)) != 0 else 1] = 1.0
	for k in 4:
		var n: Vector2i = c + dirs[k]
		if grid.in_bounds(n) and (grid.mat[grid.idx(n)] != D.Mat.ROAD
				or (grid.park_set.has(n) and grid.lot_at(n).mouth != n)):
			edges[k] = 2.0  # the kerb (a parking lot's edge too, but for its mouth)
	game.ground.set_tile(i, "road_edges", Vector4(edges[0], edges[1], edges[2], edges[3]))
	game.ground.set_tile(i, "zebra", zebra)
	if game.traffic_lights.stop_edges.has(c):
		game.ground.set_tile(i, "stop_edges", game.traffic_lights.stop_edges[c])
	var arrow: Vector2i = game.road_style.arrows.get(c, Vector2i.ZERO)
	game.ground.set_tile(i, "deco", Vector4(game.road_style.style[grid.idx(c)], arrow.x, arrow.y, 0.0))


## Parking lot tile c (deco w = 3: plain asphalt): white lines between the bays (a spot
## and its apron), an edge line round the lot (open at the mouth and toward the aisle).
func _paint_park(i: int, c: Vector2i) -> void:
	var grid: FireGrid = game.grid
	var lot: Dictionary = grid.lot_at(c)
	var edges := Vector4.ZERO
	for k in 4:
		var n: Vector2i = c + FireGrid.DIRS[k]
		if grid.park_set.has(n):
			var mine: Vector2i = c if grid.spot_front.has(c) else grid.apron_of.get(c, Vector2i(-1, -1))
			var theirs: Vector2i = n if grid.spot_front.has(n) else grid.apron_of.get(n, Vector2i(-1, -1))
			if mine.x >= 0 and theirs.x >= 0 and mine != theirs:
				edges[k] = 3.0  # between two bays (spot and apron), all along
		elif not (c == lot.mouth and n == lot.road):
			edges[k] = 2.0
	game.ground.set_tile(i, "road_edges", edges)
	game.ground.set_tile(i, "deco", Vector4(0, 0, 0, 3.0))


func _make_world_materials() -> void:
	if game.building_mat:
		return
	var noise: Texture2D = NoiseTex.get_tex(1, 6.0)
	var gsh: Shader = load("res://shaders/ground.gdshader")
	game.ground_mats.clear()
	for k in 3:  # Mat.ROAD, Mat.YARD, Mat.BUILDING (lot)
		var m := ShaderMaterial.new()
		m.shader = gsh
		m.set_shader_parameter("kind", [0, 1, 2][k])
		m.set_shader_parameter("noise_texture", noise)
		m.set_shader_parameter("tile_size", TILE)
		m.set_shader_parameter("sidewalk_w", D.SIDEWALK_W)
		game.ground_mats.append(m)
	game.building_mat = ShaderMaterial.new()
	game.building_mat.shader = load("res://shaders/building.gdshader")
	game.building_mat.set_shader_parameter("floor_height", game.FLOOR_HEIGHT)
	game.building_mat.set_shader_parameter("tile_size", TILE)
	game.daylight.add_night_shader(game.building_mat)  # more windows lit, and brighter, at night


## Every front door that opens onto a yard gets a path over it, the shortest way to a sidewalk, a parking
## lot or a path: slabs, at the farm dirt. No trees, bushes or grass tufts on it.
func _lay_front_walks(avoid: Dictionary) -> void:
	var grid: FireGrid = game.grid
	front_walks.clear()
	for b: int in game.doors:
		var door: Vector2i = game.doors[b][0]
		var out: Vector2i = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)][game.doors[b][1]]
		if not _walkable_yard(door + out):
			continue
		var came := {door + out: door}
		var queue: Array[Vector2i] = [door + out]
		var last := Vector2i(-1, -1)
		var on := Vector2i.ZERO  # the way it leaves the last tile
		var head := 0
		while head < queue.size() and last.x < 0:
			var c := queue[head]
			head += 1
			var dirs: Array = [c - came[c]] + FireGrid.DIRS.filter(func(d: Vector2i) -> bool: return d != c - came[c])  # straight on first
			for d: Vector2i in dirs:
				if _leads_on(c + d):
					last = c
					on = d
					break
			if last.x >= 0:
				break
			for d: Vector2i in dirs:
				if not came.has(c + d) and _walkable_yard(c + d):
					came[c + d] = c
					queue.append(c + d)
		if last.x < 0:
			continue  # shut in: nowhere to go
		var c := last
		while c != door:
			var bits: int = 1 << FireGrid.DIRS.find(on) | 1 << FireGrid.DIRS.find(came[c] - c)
			front_walks[c] = int(front_walks.get(c, 0)) | bits
			avoid[c] = true
			game.bare_tiles[c] = true
			var i := grid.idx(c)
			var deco: Vector4 = game.ground.get_tile(i, "deco")
			deco.x = (WALK_DIRT if farm.has(b) else WALK_SLABS) + front_walks[c]
			game.ground.set_tile(i, "deco", deco)
			on = c - came[c]
			c = came[c]


## ground.gdshader, deco x on a yard tile: a path from a front door, plus its front_walks bits.
const WALK_SLABS := 10
const WALK_DIRT := 30
## The same: a field.
const FIELD := 50


## A path may be laid over tile c.
func _walkable_yard(c: Vector2i) -> bool:
	var grid: FireGrid = game.grid
	return grid.in_bounds(c) and grid.mat[grid.idx(c)] == D.Mat.YARD and not grid.water_at.has(c) and not grid.island_set.has(c) \
		and not grid.path_set.has(c) and not grid.dirt_set.has(c)


## Tile c is where people get to on foot: a street, a parking lot or a path.
func _leads_on(c: Vector2i) -> bool:
	var grid: FireGrid = game.grid
	return grid.is_street(c) or grid.park_set.has(c) or grid.path_set.has(c) or grid.dirt_set.has(c)


## The hospital's side entrance (on the south wall, see make_units_kit.py hospital()): no trees,
## bushes or props on the tiles in front of it.
func _clear_hospital_entrance(avoid: Dictionary) -> void:
	var grid: FireGrid = game.grid
	var last := -1
	game.bare_tiles.clear()
	for c in grid.hospital_tiles:
		last = maxi(last, c.y)
	for c in grid.hospital_tiles:
		if c.y == last:
			for k in 2:
				avoid[Vector2i(c.x, c.y + 1 + k)] = true
				game.bare_tiles[Vector2i(c.x, c.y + 1 + k)] = true
