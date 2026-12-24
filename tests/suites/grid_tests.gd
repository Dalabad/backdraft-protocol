extends "res://tests/test_base.gd"
## Grid rules: fire spread, hazards, districts, one-way streets, dead ends, roundabouts.

const HydrantPlan = preload("res://scripts/core/hydrant_plan.gd")
const CityPlan = preload("res://scripts/core/city_plan.gd")
const VillagePlan = preload("res://scripts/core/village_plan.gd")


func _fresh(hazard: int) -> Array:
	var g := FireGrid.new()
	g.setup(7, 1.0)
	var b := _building_with(g, hazard)
	var c: Vector2i = g.building_tiles[b][4]
	g.ignite(c, -1, 0.5)
	return [g, c]


func _grid_tests() -> void:
	_district_tests()
	_hydrant_tests()
	_elm_park_tests()
	# Hydrants stand on the kerb: every one is on a road tile beside a yard or building
	# (never on a junction, where it would end up in the middle of the crossing).
	var gq := FireGrid.new()
	gq.setup(1, 1.0)
	var bad_h: Array[String] = []
	for wp_cell in gq.water_at.keys():
		if gq.water_at[wp_cell] != D.Src.HYDRANT:
			continue
		var kerb := false
		for d in FireGrid.DIRS:
			var n: Vector2i = wp_cell + d
			if gq.in_bounds(n) and gq.mat[gq.idx(n)] != D.Mat.ROAD:
				kerb = true
		if not kerb:
			bad_h.append(str(wp_cell))
	check("every hydrant stands on a kerb, none on a junction", bad_h.is_empty(), ", ".join(bad_h))
	var g := FireGrid.new()
	g.setup(7, 1.0)
	check("map is square", g.w == 50 and g.h == 50, "%dx%d" % [g.w, g.h])
	var n_blocks := 0
	for k in g.building_names.size():
		n_blocks += 0 if g.building_is_house[k] else 1
	check("map parsed", g.building_names.size() > 60 and n_blocks == 21, "%d buildings, %d blocks" % [g.building_names.size(), n_blocks])
	var n_houses := 0
	for k in g.building_names.size():
		n_houses += 1 if g.building_is_house[k] else 0
	check("map has 40-70 single houses besides the apartment blocks", n_houses >= 40 and n_houses <= 70 and n_houses < g.building_names.size(), "%d houses" % n_houses)
	var garage_ok := not g.garage_set.is_empty()
	for gc in g.garage_set:
		var gb: int = g.bld[g.idx(gc)]
		garage_ok = garage_ok and gb >= 0 and g.building_is_house[gb] and (g.building_tiles[gb] as Array).has(gc)
	check("garages belong to the house next to them", garage_ok, "%d garages" % g.garage_set.size())
	check("some houses have gardens", not g.garden_set.is_empty())
	check("map has a fire station: 2 bays and 3 plots to grow into", g.station_tiles.size() == 20 and g.station_bays.size() == 5
		and g.expansion_set.size() == 12 and g.closed_set.size() == 12)
	var deep := true
	for k in g.station_bays.size():
		var lot: Array[Vector2i] = g.bay_lot(k)
		deep = deep and lot.size() == 4 and g.bay_tiles(k).size() == 2 and g.station_bays[k] == lot[2]
	check("every bay is 4 tiles deep; vehicles park on the second tile from the door", deep)
	var st0: Vector2i = g.station_tiles[0]
	check("fire station lot never burns", not g.ignite(st0, D.Fire.OIL, 0.5, false, true, true))
	check("fire station lot is not an exit", not g.exit_set.has(g.station_tiles[g.station_tiles.size() - 1]))
	check("map has a four-bay hospital, 3 tiles deep", g.hospital_tiles.size() == 12 and g.hospital_bays.size() == 4)
	var h_deep := true
	for k in g.hospital_bays.size():
		var c: Vector2i = g.hospital_bays[k]
		h_deep = h_deep and g.hospital_set.has(c - g.STATION_DOOR) and g.hospital_set.has(c + g.STATION_DOOR) and not g.hospital_set.has(c + g.STATION_DOOR * 2) \
			and not g.hospital_set.has(c - g.STATION_DOOR * 2) and g.hospital_set.has(c - g.STATION_DOOR)
	check("hospital bays are 3 tiles deep; ambulances park on the middle tile", h_deep)
	check("hospital lot never burns", not g.ignite(g.hospital_tiles[0], D.Fire.OIL, 0.5, false, true, true))
	check("hospital is not a building", g.bld[g.idx(g.hospital_tiles[0])] < 0)
	# Vehicles use the garage doors (east), never the station walls.
	var through_walls := 0
	var any_tile := func(_t: Vector2i) -> bool: return true
	for bay in g.station_bays:
		var s0: Vector2i = g.bay_backs[0]  # NW tile of the station
		for target in [s0 + Vector2i(0, -1), s0 + Vector2i(-1, 0), s0 + Vector2i(-1, 1), s0 + Vector2i(1, -1)]:
			for p in [g.road_path(bay, {target: true}, any_tile), g.road_path(target, {bay: true}, any_tile), g.bfs_path(bay, {target: true}, any_tile)]:
				for k in range(1, p.size()):
					var a_in: bool = g.station_set.has(p[k - 1])
					var b_in: bool = g.station_set.has(p[k])
					if (a_in or b_in) and absi(p[k].x - p[k - 1].x) != 1:
						through_walls += 1  # a north/south step into, out of or inside the station
					elif a_in != b_in and (p[k] if a_in else p[k - 1]).x < (p[k - 1] if a_in else p[k]).x:
						through_walls += 1  # in or out through the back (west) wall
	check("units enter and leave the station only through the garage doors", through_walls == 0, "%d wall crossings" % through_walls)
	var h_walls := 0
	var h0: Vector2i = g.hospital_tiles[0]  # NW tile of the 4 x 2 hospital
	for bay in g.hospital_bays:
		for target in [h0 + Vector2i(0, -1), h0 + Vector2i(-1, 0), h0 + Vector2i(-1, 1), h0 + Vector2i(1, -1)]:
			for p in [g.road_path(bay, {target: true}, any_tile), g.road_path(target, {bay: true}, any_tile), g.bfs_path(bay, {target: true}, any_tile)]:
				for k in range(1, p.size()):
					var a_in: bool = g.hospital_set.has(p[k - 1])
					var b_in: bool = g.hospital_set.has(p[k])
					if (a_in or b_in) and absi(p[k].x - p[k - 1].x) != 1:
						h_walls += 1
					elif a_in != b_in and (p[k] if a_in else p[k - 1]).x < (p[k - 1] if a_in else p[k]).x:
						h_walls += 1
	check("ambulances enter and leave the hospital only through its bay doors", h_walls == 0, "%d wall crossings" % h_walls)
	check("exits exist", g.exits.size() > 10, "%d exits" % g.exits.size())
	var hz := {}
	for v in g.building_hazard:
		hz[v] = true
	check("all 3 fire types present", hz.size() == 3)

	var r := _fresh(D.Fire.OIL)
	g = r[0]
	var c: Vector2i = r[1]
	check("oil building burns as oil", g.ftype[g.idx(c)] == D.Fire.OIL)
	var before := g.burning_count()
	var worse := false
	for k in 10:
		worse = g.apply_agent(c, D.Agent.WATER, 0.2).worse or worse
	check("water on oil is worse", worse and g.intensity[g.idx(c)] > 0.5)
	check("water on oil spreads it", g.burning_count() > before, "%d -> %d" % [before, g.burning_count()])

	r = _fresh(D.Fire.OIL)
	g = r[0]
	c = r[1]
	var out := false
	for k in 60:
		out = g.apply_agent(c, D.Agent.FOAM, 0.2).extinguished or out
	check("foam extinguishes oil", out and not g.is_burning(c))

	r = _fresh(D.Fire.ELECTRIC)
	g = r[0]
	c = r[1]
	g.apply_agent(c, D.Agent.WATER, 0.2)
	check("water on electrical is worse", g.intensity[g.idx(c)] > 0.5)
	out = false
	for k in 60:
		out = g.apply_agent(c, D.Agent.CO2, 0.2).extinguished or out
	check("CO2 extinguishes electrical", out and not g.is_burning(c))

	r = _fresh(D.Fire.NORMAL)
	g = r[0]
	c = r[1]
	out = false
	for k in 60:
		out = g.apply_agent(c, D.Agent.WATER, 0.2).extinguished or out
	check("water extinguishes normal", out)

	r = _fresh(D.Fire.NORMAL)
	g = r[0]
	for k in 200:
		g.tick()
	var burnt := 0
	for f in g.fuel:
		if f <= 0.0:
			burnt += 1
	check("unchecked fire spreads", g.burning_count() + burnt > 3, "%d burning, %d burnt" % [g.burning_count(), burnt])

	r = _fresh(D.Fire.NORMAL)
	g = r[0]
	g.max_burning = 5
	var peak := 0
	for k in 300:
		g.tick()
		peak = maxi(peak, g.burning_count())
	check("burning-tile cap holds", peak <= 5, "peak %d of 5" % peak)

	# Pace: seconds until half of an untouched building is burning, per difficulty.
	for diff in 3:
		var secs: Array[String] = []
		var worst := 9999.0
		for seed_value in 5:
			var pg := FireGrid.new()
			pg.setup(100 + seed_value, D.DIFFICULTY[diff].spread)
			pg.max_burning = int(D.DIFFICULTY[diff].max_tiles)
			var pb := 0  # building A, 9 tiles
			pg.building_hazard[pb] = D.Fire.NORMAL  # pace of a normal fire (oil grows ~30% faster)
			var tiles: Array = pg.building_tiles[pb]
			pg.ignite(tiles[4], -1, 0.35, false, false, true)
			var ticks := 0
			while ticks < 2000:
				pg.tick()
				ticks += 1
				var n := 0
				for tc in tiles:
					if pg.is_burning(tc) or pg.fuel[pg.idx(tc)] <= 0.0:
						n += 1
				if n * 2 >= tiles.size():
					break
			var sec := ticks * 0.5
			worst = minf(worst, sec)
			secs.append("%.0f" % sec)
		# Design: an untouched fire reaches the next tiles after about 20-30s (Easy a bit slower).
		var lo: float = [28.0, 20.0, 18.0][diff]
		var hi: float = [40.0, 30.0, 28.0][diff]
		check("%s: fire spreads through a building in %.0f-%.0fs" % [D.DIFFICULTY[diff].name, lo, hi], worst >= lo and worst <= hi, "fastest %.0fs  [%s]" % [worst, ", ".join(secs)])

	var path := g.bfs_path(Vector2i(2, 3), g.exit_set, func(_n): return true)
	check("path to exit", path.size() > 1 and g.exit_set.has(path[path.size() - 1]))

	# Vehicles keep to the roads: (6,1) yard -> (6,5) yard via the road column x=6.
	var open_tile := func(t: Vector2i) -> bool: return g.mat[g.idx(t)] != D.Mat.BUILDING
	var drive := g.road_path(Vector2i(2, 7), {Vector2i(20, 0): true}, open_tile)
	var grass := 0
	for t in drive:
		if g.mat[g.idx(t)] == D.Mat.YARD:
			grass += 1
	check("road_path stays on roads", drive.size() > 1 and grass == 0, "%d yard tiles in %s" % [grass, drive])
	# Keep right: eastbound along the lower lane (row 8) of the two-lane road at rows 7-8.
	var east := g.road_path(Vector2i(3, 7), {Vector2i(22, 7): true}, open_tile)
	var upper := 0
	for t in east:
		if t.y == 7:
			upper += 1
	check("vehicles keep to the right-hand lane", east.size() > 1 and upper == 2, "%d tiles in the westbound lane: %s" % [upper, east])
	check("every road is two lanes wide", g.lane_h(Vector2i(5, 0)) == -1 and g.lane_h(Vector2i(5, 1)) == 1
		and g.lane_h(Vector2i(5, 7)) == -1 and g.lane_h(Vector2i(5, 8)) == 1
		and g.lane_v(Vector2i(8, 4)) == 1 and g.lane_v(Vector2i(9, 4)) == -1 and g.is_junction(Vector2i(8, 7))
		and g.lane_h(Vector2i(8, 4)) == 0 and g.lane_v(Vector2i(5, 7)) == 0)
	_test_one_way(g, open_tile)
	_test_dead_ends(g, open_tile)
	_test_roundabout(g, open_tile)
	var walk := g.bfs_path(Vector2i(2, 7), {Vector2i(20, 0): true}, open_tile)
	check("road_path reaches goal", drive.size() > 1 and drive[drive.size() - 1] == Vector2i(20, 0) and drive.size() >= walk.size())

	var kinds := {}
	for wp in g.water_points:
		kinds[wp.kind] = true
	# Ponds are 2 x 2 and only in the station park (districts.station_park): the plain map has none.
	check("map has hydrants and a lake, no small ponds", kinds.has(D.Src.HYDRANT) and not kinds.has(D.Src.POND) and kinds.has(D.Src.LAKE)
		and g.water_points.size() >= 4, "%d sources" % g.water_points.size())
	# The lake: several tiles of water in a park, never burns, nobody crosses it.
	var lake_ok := g.lake_set.size() >= 4
	for lc in g.lake_set:
		lake_ok = lake_ok and g.water_at.get(lc, -1) == D.Src.LAKE and g.fuel[g.idx(lc)] <= 0.0 \
			and not g.ignite(lc, D.Fire.NORMAL, 0.5, false, true, true)
	check("lake tiles are water sources that never burn", lake_ok, "%d lake tiles" % g.lake_set.size())
	var lk: Vector2i = g.lake_set.keys()[0]
	var lake_w := Vector2i(lk.x - 3, lk.y)
	var lake_e := Vector2i(lk.x + 4, lk.y)
	var crossed := false
	for p in [g.bfs_path(lake_w, {lake_e: true}, open_tile), g.road_path(lake_w, {lake_e: true}, open_tile)]:
		for pc in p:
			crossed = crossed or g.lake_set.has(pc)
	check("nobody walks or drives across the lake", not crossed)

	# Water on oil splashes at the same rate whether applied in small or big steps.
	var counts: Array[int] = []
	for step in [0.01, 0.1]:
		var sg := FireGrid.new()
		sg.setup(3, 1.0)
		var sc: Vector2i = sg.building_tiles[_building_with(sg, D.Fire.OIL)][4]
		var n := 0
		for k in int(20.0 / step):
			sg.ignite(sc, D.Fire.OIL, 0.5, false, true, true)
			sg.intensity[sg.idx(sc)] = 0.5
			var res := sg.apply_agent(sc, D.Agent.WATER, step)
			if (res.spread as Array).size() > 0:
				n += 1
				for d in FireGrid.DIRS:  # put the splash out so the next one can land
					var nb: Vector2i = sc + d
					sg.intensity[sg.idx(nb)] = 0.0
					sg.fuel[sg.idx(nb)] = 1.0
		counts.append(n)
	check("oil splash rate is step-size independent", absi(counts[0] - counts[1]) <= 14 and counts[0] > 10,
		"small steps %d, big steps %d splashes (expect ~32)" % [counts[0], counts[1]])


# ------------------------------------------------------------------ districts

## Maple Hill and the random maps: every kind the dice can throw is a town the game can be played in.
func _district_tests() -> void:
	check("same seed, same map", Districts.draw("villages", 42) == Districts.draw("villages", 42))
	check("other seed, other map", Districts.layout("random", 42) != Districts.layout("random", 43))
	var kinds := {}
	for sd in 300:
		var kind := Districts.kind_of(sd)
		kinds[kind] = int(kinds.get(kind, 0)) + 1
	check("the dice throw cities, villages and both about equally often", kinds.size() == 3 and kinds.values().min() > 70, "%s" % [kinds])
	Districts.prepare(77)
	var wait := Time.get_ticks_msec()
	while not Districts.ready(77) and Time.get_ticks_msec() - wait < 20000:
		OS.delay_msec(5)
	check("a random map is drawn in the background", Districts.ready(77) and Districts.layout("random", 77) == Districts.draw(Districts.kind_of(77), 77))
	var bad: Array[String] = _town_faults("Maple Hill", Districts.layout("maple"))
	for kind: String in Districts.KINDS:
		for sd in [1, 2, 3]:
			bad.append_array(_town_faults("%s %d" % [kind, sd], Districts.draw(kind, sd)))
	check("Maple Hill and nine random maps are playable", bad.is_empty(), ", ".join(bad.slice(0, 5)))
	var g := FireGrid.new()
	g.map = Districts.layout("maple")
	g.setup(1, 1.0)
	check("Maple Hill has woods, a lake and fields", g.wood_set.size() > 100 and g.lake_set.size() > 50 and g.field_set.size() > 100,
		"%d, %d, %d" % [g.wood_set.size(), g.lake_set.size(), g.field_set.size()])
	check("... villages apart from each other, one with the station, another with the hospital", VillagePlan.villages(g).size() >= 6
		and Vector2(g.station_tiles[0]).distance_to(Vector2(g.hospital_tiles[0])) > 20.0, "%s" % [VillagePlan.villages(g)])


## What is wrong with a town for playing in it.
func _town_faults(town: String, rows: Array) -> Array[String]:
	var bad: Array[String] = []
	var g := FireGrid.new()
	g.map = rows
	g.setup(1, 1.0)
	if g.w < 95 or g.h < 80 or rows.any(func(r: String) -> bool: return r.length() != g.w):
		bad.append("%s size %d x %d" % [town, g.w, g.h])
	if g.station_bays.size() != 5 or g.hospital_bays.size() != 4:
		bad.append("%s bays" % town)
	if g.farm_buildings().size() != 3 or g.field_set.is_empty() or g.wood_set.is_empty():
		bad.append("%s farm, fields or woods" % town)
	if not CityPlan.bare_streets(g).is_empty():
		bad.append("%s street without a building" % town)
	if not HydrantPlan.dry_fires(g).is_empty():
		bad.append("%s building without water" % town)
	if not g.building_is_house.has(false):
		bad.append("%s no flats" % town)
	for i in g.mat.size():
		var c := g.cell_of(i)
		if g.is_street(c) and g.lane_h(c) == 0 and g.lane_v(c) == 0:
			bad.append("%s no lane at %s" % [town, c])
			break
	# Everybody gets everywhere: every street tile is in reach of the station's bays.
	var seen := {g.bay_door(0) if g.has_method("bay_door") else g.station_bays[0]: true}
	var queue: Array = seen.keys()
	while not queue.is_empty():
		var c: Vector2i = queue.pop_back()
		for d in FireGrid.DIRS:
			var n: Vector2i = c + d
			if not seen.has(n) and (g.is_street(n) or g.lot_set.has(n)):
				seen[n] = true
				queue.append(n)
	for i in g.mat.size():
		if g.is_street(g.cell_of(i)) and not seen.has(g.cell_of(i)):
			bad.append("%s cut off at %s" % [town, g.cell_of(i)])
			break
	for c in g.water_at:
		if g.water_at[c] == D.Src.HYDRANT and g.is_junction(c):
			bad.append("%s hydrant in a junction %s" % [town, c])
	for b in g.building_names.size():
		if not (g.building_tiles[b] as Array).any(func(c: Vector2i) -> bool: return FireGrid.DIRS.any(func(d: Vector2i) -> bool:
				return g.in_bounds(c + d) and g.mat[g.idx(c + d)] != D.Mat.BUILDING and not g.lake_set.has(c + d) and not g.lot_set.has(c + d))):
			bad.append("%s building %s walled in" % [town, g.building_names[b]])
	return bad


## Every town has water in hose reach of all its buildings, and no hydrant more than that took
## (hydrant_plan.gd).
func _elm_park_tests() -> void:
	var g := FireGrid.new()
	g.map = Districts.layout("elm")
	g.setup(1, 1.0)
	var widths := {}
	for row: String in g.map:
		widths[row.length()] = true
	check("Elm Park: every row is as long as the others", widths.size() == 1, "%s" % [widths.keys()])
	check("Elm Park: every building has water in hose reach", HydrantPlan.dry_fires(g).is_empty(), "%s" % [HydrantPlan.dry_fires(g)])
	var bare: Array = CityPlan.bare_streets(g).map(func(part: Array) -> Vector2i: return part[0])
	check("Elm Park: every street has a building of its own, a shop counts where its parking lot opens", bare.is_empty(), "%s" % [bare])
	check("Elm Park: five vehicle bays and four ambulance bays", g.station_bays.size() == 5 and g.hospital_bays.size() == 4,
		"%d, %d" % [g.station_bays.size(), g.hospital_bays.size()])
	check("Elm Park has fields, and nothing is built on them", g.field_set.size() > 100
		and not g.field_set.keys().any(func(c: Vector2i) -> bool: return g.bld[g.idx(c)] >= 0 or g.is_street(c)), "%d" % g.field_set.size())
	var first: Vector2i = g.track_set.keys()[0]
	check("Elm Park: a field path with a turning circle leads to the farm, streets that vehicles drive on, without sidewalks",
		g.track_set.size() > 14 and g.track_set.keys().all(func(c: Vector2i) -> bool: return g.is_street(c))
		and g.track_set.keys().any(func(c: Vector2i) -> bool: return g.circle_set.has(c))
		and g.lane_dir(first) != Vector2i.ZERO and g.walk_sides(first + Vector2i(-1, 1)).is_empty(), "%d tiles" % g.track_set.size())
	var farm: Dictionary = g.farm_buildings()
	check("Elm Park: the farm is a barn, a stable and a farmhouse", farm.size() == 3 and farm.values().has("barn")
		and farm.values().has("stable") and farm.values().has("farmhouse"), "%s" % [farm])
	var barn: Array = g.building_tiles[farm.find_key("barn")]
	check("... a footpath leads from the farmyard to the south side of the barn, no vehicle drives on it",
		g.dirt_set.keys().any(func(c: Vector2i) -> bool: return barn.has(c + Vector2i(0, -1)))
		and g.dirt_set.keys().any(func(c: Vector2i) -> bool: return g.circle_set.has(c + Vector2i(-1, 0)))
		and not g.dirt_set.keys().any(func(c: Vector2i) -> bool: return g.is_street(c)), "%d tiles" % g.dirt_set.size())
	var kit = preload("res://scripts/world/building_kit.gd")
	check("... with facades of their own in the building kit", ["wall_barn", "wall_barn_window", "wall_barn_door", "wall_barn_loft",
		"wall_stable", "wall_stable_box", "wall_farm", "wall_farm_g", "wall_farm_door"].all(func(m: String) -> bool: return kit.has_module(m)))
	# The check itself: one house off the west dead end leaves that street bare.
	var rows: Array = Array(g.map).map(func(row: String) -> String: return row)
	for y in range(45, 51):
		var row: String = rows[y]
		rows[y] = row.substr(0, 11) + row.substr(11, 10).replace("t", ",").replace("x", ",") + row.substr(21)
	var g2 := FireGrid.new()
	g2.map = rows
	g2.setup(1, 1.0)
	check("... a dead end without its houses counts as bare", CityPlan.bare_streets(g2).size() == 1, "%d" % CityPlan.bare_streets(g2).size())


func _hydrant_tests() -> void:
	var dry := func(rows: Array) -> int:
		var g := FireGrid.new()
		g.map = rows
		g.setup(1, 1.0)
		return HydrantPlan.dry_fires(g).size()
	var bad: Array[String] = []
	var needless: Array[String] = []
	var short := 0  # towns that lack water without the added hydrants
	for r in [["square", 0], ["elm", 0], ["maple", 0], ["random", 1], ["random", 3], ["random", 8]]:
		var rows := Districts.layout(r[0], r[1])
		var before: Array = Districts.station_park(FireGrid.deepen_garages(FireGrid.widen_narrow_houses(FireGrid.MAP)))
		if r[0] == "elm":  # (its hydrants were set by hand)
			before = rows
		elif r[0] != "square":
			before = rows.map(func(row: String) -> String: return row.replace("H", "."))
		short += int(dry.call(before) > 0)
		if dry.call(rows) > 0:
			bad.append("%s %d" % r)
		for y in rows.size():
			for x in (rows[y] as String).length():
				if rows[y][x] == before[y][x]:
					continue
				var without := rows.duplicate()
				without[y] = (rows[y] as String).substr(0, x) + "." + (rows[y] as String).substr(x + 1)
				if rows[y][x] != "H" or before[y][x] != "." or dry.call(without) == 0:
					needless.append("%s %d %s" % [r[0], r[1], Vector2i(x, y)])
	check("every building in every town has water in hose reach", bad.is_empty() and short > 0,
		"%d towns were short; still dry: %s" % [short, ", ".join(bad)])
	check("... with no hydrant added that is not needed", needless.is_empty(), ", ".join(needless))


## Road looks (road_style.gd): Elm Park mixes downtown, suburb and an old-town quarter;
## the old town keeps clear of the station and hospital and runs along whole streets;
## lane arrows point into a junction and never lie on cobbles.
## One-way streets: both lanes run the marked way; cars and fire service vehicles
## without beacons go round the block, with beacons they may take the short way in.
func _test_one_way(g, open_tile: Callable) -> void:
	check("the square town has three one-way streets", g.one_ways.size() == 3, "%d" % g.one_ways.size())
	var same := true
	for ow in g.one_ways:
		for t: Vector2i in ow.tiles:
			if g.lane_dir(t) != ow.dir or g.is_junction(t):
				same = false
	check("a one-way street's lane runs its way", same)
	check("the one-way street down column 40 is one lane wide and runs south", g.one_way.get(Vector2i(40, 4)) == Vector2i(0, 1)
		and not g.is_street(Vector2i(41, 4)) and not g.is_street(Vector2i(39, 4)))
	check("its ends are junctions with the roads it meets", g.is_junction(Vector2i(40, 1)) and g.is_junction(Vector2i(40, 7))
		and g.lane_v(Vector2i(40, 0)) == 1 and g.lane_v(Vector2i(41, 1)) == 0)
	var from := Vector2i(40, 8)
	var to := {Vector2i(40, 2): true}
	var obey: Array[Vector2i] = g.road_path(from, to, open_tile, true)
	var wrong := 0
	for i in range(1, obey.size()):
		if g.against_one_way(obey[i - 1], obey[i]):
			wrong += 1
	check("without beacons: never the wrong way down a one-way street", obey.size() > 1 and wrong == 0, "%s" % [obey])
	var rush: Array[Vector2i] = g.road_path(from, to, open_tile, false)
	check("with beacons: straight up the one-way street, much shorter", rush.size() > 1 and rush.size() + 6 < obey.size() and rush.has(Vector2i(40, 5)), "%d vs %d" % [rush.size(), obey.size()])


## Dead ends: a street ends in a turning circle round a grass island; traffic goes
## round it keeping right and drives back out.
func _test_dead_ends(g, open_tile: Callable) -> void:
	var dead_ends: Array = g.circles.filter(func(ci): return not ci.roundabout)
	check("the square town has two dead ends with a turning circle", dead_ends.size() == 2, "%d" % dead_ends.size())
	var shape_ok := true
	var flow_ok := true
	for ci in dead_ends:
		shape_ok = shape_ok and (ci.tiles as Array).size() == 10 and (ci.island as Array).size() == 2 and (ci.mouth as Array).size() == 2
		for t: Vector2i in ci.tiles:
			var n: Vector2i = t + (g.one_way[t] as Vector2i)
			flow_ok = flow_ok and g.circle_set.has(n)
		for t: Vector2i in ci.island:
			shape_ok = shape_ok and g.walk_sides(t).is_empty() and not g.is_street(t)
	check("turning circles: ten road tiles round a two-tile island without sidewalk, two-lane mouth", shape_ok)
	check("the way round leads from circle tile to circle tile", flow_ok)
	check("column 32 is cut below the circle", not g.is_street(Vector2i(32, 13)) and not g.is_street(Vector2i(33, 13)))
	var round_trip: Array[Vector2i] = g.road_path(Vector2i(32, 9), {Vector2i(33, 9): true}, open_tile, true)
	check("turning: all the way round the island, keeping right", round_trip.size() == 12 and round_trip.has(Vector2i(31, 11))
		and round_trip.has(Vector2i(34, 11)) and round_trip.find(Vector2i(31, 11)) < round_trip.find(Vector2i(34, 11)), "%s" % [round_trip])
	var on_road := func(c: Vector2i) -> bool: return g.is_street(c)
	var through: Array[Vector2i] = g.road_path(Vector2i(32, 9), {Vector2i(32, 14): true}, on_road, true)
	check("no way through a dead end: back out and round the block", through.size() > 12, "%d" % through.size())


## Roundabout: the crossing at (16, 7) is a ring of 12 road tiles round a 2 x 2
## island; traffic goes round anticlockwise (keeping right) and leaves by any arm.
func _test_roundabout(g, open_tile: Callable) -> void:
	var rs: Array = g.circles.filter(func(ci): return ci.roundabout)
	check("the square town has a roundabout", rs.size() == 1, "%d" % rs.size())
	if rs.is_empty():
		return
	var ra: Dictionary = rs[0]
	var flow_ok := true
	for t: Vector2i in ra.tiles:
		flow_ok = flow_ok and g.circle_set.has(t + (g.one_way[t] as Vector2i))
	check("roundabout: 12 ring tiles round a 2 x 2 island, the way round stays on the ring",
		(ra.tiles as Array).size() == 12 and (ra.island as Array).size() == 4 and flow_ok)
	check("roundabout: anticlockwise (top row west, left side south)",
		g.one_way[Vector2i(16, 6)] == Vector2i(-1, 0) and g.one_way[Vector2i(15, 7)] == Vector2i(0, 1)
		and g.one_way[Vector2i(17, 9)] == Vector2i(1, 0) and g.one_way[Vector2i(18, 8)] == Vector2i(0, -1))
	check("roundabout: its streets are no dead ends", not g.dead_end_set.has(Vector2i(16, 5)) and not g.dead_end_set.has(Vector2i(19, 8)))
	# From the north arm (southbound lane, column 16).
	var right_turn: Array[Vector2i] = g.road_path(Vector2i(16, 3), {Vector2i(12, 7): true}, open_tile, true)
	check("right turn (north to west): a quarter round", right_turn.has(Vector2i(15, 6)) and right_turn.has(Vector2i(15, 7))
		and not right_turn.has(Vector2i(16, 9)), "%s" % [right_turn])
	var left_turn: Array[Vector2i] = g.road_path(Vector2i(16, 3), {Vector2i(22, 8): true}, open_tile, true)
	var on_island := false
	var wrong := 0
	for i in range(1, left_turn.size()):
		on_island = on_island or g.island_set.has(left_turn[i])
		if g.against_one_way(left_turn[i - 1], left_turn[i]):
			wrong += 1
	check("left turn (north to east): three quarters round, never over the island or against the flow",
		left_turn.has(Vector2i(15, 8)) and left_turn.has(Vector2i(17, 9)) and left_turn.has(Vector2i(18, 8))
		and not on_island and wrong == 0, "%s" % [left_turn])
	check("out of the ring by the right lane (east arm: eastbound row 8)", left_turn.has(Vector2i(19, 8)) and not left_turn.has(Vector2i(19, 7)))
	var rush: Array[Vector2i] = g.road_path(Vector2i(16, 3), {Vector2i(22, 8): true}, open_tile, false)
	var rush_island := false
	for t in rush:
		rush_island = rush_island or g.island_set.has(t)
	check("with beacons: never across the island either", rush.size() > 1 and not rush_island, "%s" % [rush])
