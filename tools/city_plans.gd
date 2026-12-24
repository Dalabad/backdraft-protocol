extends SceneTree
## Draws many uneven towns (city_plan.gd), checks each one and writes the good ones as JSON.
##   godot --headless --path . -s res://tools/city_plans.gd -- <out.json> <first seed> <count>

const D = preload("res://scripts/core/game_data.gd")
const FireGrid = preload("res://scripts/core/fire_grid.gd")
const Districts = preload("res://scripts/core/districts.gd")
const HydrantPlan = preload("res://scripts/core/hydrant_plan.gd")
const CityPlan = preload("res://scripts/core/city_plan.gd")


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var square: Array = Districts.layout("square")
	print("square town: ", stats(square))
	var park: Array = []
	for y in range(16, 35):  # its station park
		park.append((square[y] as String).substr(10, 14))
	var out: Array = []
	for s in range(int(args[1]), int(args[1]) + int(args[2])):
		var side: Vector2i = CityPlan.DIRS[s % 4]
		var plan := CityPlan.new()
		var t := Time.get_ticks_msec()
		var rows := plan.draw(s, side, park)
		var ms := Time.get_ticks_msec() - t
		if rows.is_empty():
			print(s, " no plan")
			continue
		t = Time.get_ticks_msec()
		var wet := HydrantPlan.complete(plain(rows))
		var full: Array = []
		for y in rows.size():
			var row := ""
			for x in (rows[y] as String).length():
				row += rows[y][x] if rows[y][x] == ":" and wet[y][x] == "," else wet[y][x]
			full.append(row)
		var st := stats(full)
		print(s, " farm ", side, " ", ms, "+", Time.get_ticks_msec() - t, " ms ", st)
		out.append({"seed": s, "farm": [side.x, side.y], "city": [plan.city.position.x, plan.city.position.y, plan.city.size.x, plan.city.size.y], "rows": full, "stats": st})
	var f := FileAccess.open(args[0], FileAccess.WRITE)
	f.store_string(JSON.stringify(out))
	f.close()
	quit()


static func plain(rows: Array) -> Array:
	return rows.map(func(r: String) -> String: return r.replace(":", ","))


static func stats(rows: Array) -> Dictionary:
	var g := FireGrid.new()
	g.map = plain(rows)
	g.setup(1, 1.0)
	var no_lane := 0
	var streets := 0
	for i in g.mat.size():
		var c := g.cell_of(i)
		if g.is_street(c) and not g.lot_set.has(c) and not g.park_set.has(c):
			streets += 1
			if g.lane_h(c) == 0 and g.lane_v(c) == 0:
				no_lane += 1
	var houses := 0
	var cut_off := 0
	for b in g.building_tiles.size():
		houses += int(g.building_is_house[b])
		var near := false
		for t: Vector2i in g.building_tiles[b]:
			for d in FireGrid.DIRS:
				for k in range(1, 5):
					near = near or (g.in_bounds(t + d * k) and g.is_street(t + d * k))
		cut_off += int(not near)
	var hyd := 0
	for wp in g.water_points:
		hyd += int(wp.kind == D.Src.HYDRANT)
	return {"size": [g.w, g.h], "tiles": g.w * g.h, "houses": houses, "blocks": g.building_tiles.size() - houses, "streets": streets,
		"no_lane": no_lane, "cut_off": cut_off, "bays": g.station_bays.size(), "ems": g.hospital_bays.size(), "lots": g.park_lots.size(),
		"exits": g.exits.size(), "hydrants": hyd, "bare": CityPlan.bare_streets(g).size(), "dry": HydrantPlan.dry_fires(g).size()}
