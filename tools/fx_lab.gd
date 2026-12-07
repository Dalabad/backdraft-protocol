extends SceneTree
## FX lab: renders the fire effects for tuning. Lights a normal, an oil and an
## electrical building at three heats, a yard fire and a burning crash, then saves
## screenshots to the folder given after "--": fx_day (overview), fx_close_0..5
## (normal, oil, electrical, crash, yard, house), fx_night, fx_night_close and
## fx_street_night (a crossroads with traffic lights, the station flag, life at night).
##   Godot --path . -s res://tools/fx_lab.gd -- <out dir>
const D = preload("res://scripts/core/game_data.gd")

var game
var out := ""
var n := 0
var focus := Vector3.ZERO
var spots: Array[Vector3] = []
var house := Vector3.ZERO


func _initialize() -> void:
	out = OS.get_cmdline_user_args()[0]
	root.size = Vector2i(1600, 900)
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)


func _light(tod: int) -> void:
	game.set_time_of_day(tod)
	game.manual_step = true
	game.start_mission(1, 5)
	game.schedule = [{"t": 99999.0, "kind": "flareup"}]
	var g = game.grid
	for i in g.intensity.size():
		g.intensity[i] = 0.0
	var heats := [0.3, 0.65, 1.0]
	var k := 0
	var pts: Array[Vector3] = []
	for hz in [D.Fire.NORMAL, D.Fire.OIL, D.Fire.ELECTRIC]:
		for b in g.building_names.size():
			if g.building_hazard[b] == hz and g.building_tiles[b].size() >= 4 and Vector2(g.building_tiles[b][0] - Vector2i(14, 12)).length() < 14:
				for t in g.building_tiles[b]:
					g.ignite(t, -1, heats[k % 3], true, false, true)
					g.fuel[g.idx(t)] = 50.0
				pts.append(game.cell_to_world(g.building_tiles[b][0]))
				k += 1
				break
	game._accident(0, true)
	var w = game.accidents[0]
	g.ignite(w.tiles[0], D.Fire.OIL, 0.8, true, true, true)
	g.fuel[g.idx(w.tiles[0])] = 50.0
	spots = pts.duplicate()
	spots.append(w.centre())
	# A pitched-roof house burning with oil (fire on a sloped roof).
	for b in g.building_names.size():
		var tl: Array = g.building_tiles[b]
		if tl.size() >= 2 and tl.size() <= 6 and Vector2(tl[0] - Vector2i(14, 12)).length() < 16:
			var tops := {}
			for t in tl:
				tops[snappedf(game.tile_tops[g.idx(t)], 0.1)] = true
			if tops.size() < 2:
				continue  # flat roof
			for t in tl:
				g.ignite(t, D.Fire.OIL, 0.8, true, true, true)
				g.fuel[g.idx(t)] = 50.0
			house = game.cell_to_world(tl[0])
			break
	# A yard fire (ground variant) near the first building.
	for r in range(1, 6):
		var yard := Vector2i(-1, -1)
		for dx in range(-r, r + 1):
			for dy in range(-r, r + 1):
				var c: Vector2i = game.world_to_cell(pts[0]) + Vector2i(dx, dy)
				if yard.x < 0 and g.in_bounds(c) and g.bld[g.idx(c)] < 0 and not g.is_street(c) and g.can_burn(c, D.Fire.OIL):
					yard = c
		if yard.x >= 0:
			g.ignite(yard, D.Fire.NORMAL, 0.9, true, true, true)
			g.fuel[g.idx(yard)] = 50.0
			spots.append(game.cell_to_world(yard))
			break
	spots.append(house)
	focus = Vector3.ZERO
	for p in pts:
		focus += p
	focus /= maxf(pts.size(), 1)
	game.visuals_dirty = true
	game._refresh_tiles()
	for i in 40:
		game.step(0.1)
	game.camera.size = 24.0
	game.focus_camera(focus)


func _process(_d: float) -> bool:
	n += 1
	if n == 2:
		_light(0)
	if n == 60:
		root.get_texture().get_image().save_png(out + "/fx_day.png")
	# Close-ups: normal, oil, electrical, burning crash, yard fire, pitched-roof house.
	for k in 6:
		if n == 62 + k * 40:
			game.camera.size = 10.0
			game.focus_camera(spots[mini(k, spots.size() - 1)])
		if n == 62 + k * 40 + 36:
			root.get_texture().get_image().save_png(out + "/fx_close_%d.png" % k)
	if n == 310:
		_light(2)
	if n == 370:
		root.get_texture().get_image().save_png(out + "/fx_night.png")
		game.camera.size = 10.0
		game.focus_camera(spots[1])
	if n == 406:
		root.get_texture().get_image().save_png(out + "/fx_night_close.png")
		game.camera.size = 14.0
		var j = game.traffic_lights.junctions[0] if not game.traffic_lights.junctions.is_empty() else null
		game.focus_camera(game.cell_to_world(Vector2i(j.centre.round())) if j else game.station.bay_center(0))
		game.manual_step = false
	if n == 470:
		root.get_texture().get_image().save_png(out + "/fx_street_night.png")
		quit()
	return false
