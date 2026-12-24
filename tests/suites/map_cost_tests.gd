extends "res://tests/test_base.gd"
## What runs all the time must not cost more on a big map: burning tiles come from a list and only
## changed tiles are redrawn. Checks that both show the same as looking at every tile, and their cost.

const BIG_FACTOR := 2.5  # Maple Hill has five times the tiles of the square town


func _map_cost_tests() -> void:
	game.endless = false
	var small := _costs("square")
	var big := _costs("maple")
	for what: String in small:
		# (0.05 ms: below that the clock, not the map, decides)
		check("%s costs about the same on a big map" % what, big[what] <= maxf(small[what] * BIG_FACTOR, 0.05),
			"%.3f ms in the square town, %.3f ms in Maple Hill" % [small[what], big[what]])
	_same_as_whole_map("elm")
	game.district = "square"


## Milliseconds per call with three fires burning, the fastest of several rounds.
func _costs(town: String) -> Dictionary:
	game.district = town
	game.start_mission(1, 5)
	game.schedule = [{"t": 99999.0, "kind": "flareup"}]
	for k in 3:
		game.incident_dir.outbreak(0, 0)
	game._refresh_tiles()
	var calls := {"finding the burning tiles": game.grid.burning_tiles, "counting the fire sites": game.grid.fire_sites,
		"the tile redraw": game._refresh_tiles}
	var out := {}
	for what: String in calls:
		out[what] = INF
		for r in 8:
			var t0 := Time.get_ticks_usec()
			for k in 10:
				(calls[what] as Callable).call()
			out[what] = minf(out[what], (Time.get_ticks_usec() - t0) / 10000.0)
	return out


## The bot plays; every few seconds the list and the picture are compared with a look at every tile.
func _same_as_whole_map(town: String) -> void:
	game.district = town
	game.start_mission(2, 5)
	var g = game.grid
	var list_ok := true
	var look_ok := true
	var most := 0
	for s in 240:
		if s % 40 == 0:
			game.incident_dir.outbreak(0, 0)
		if s == 100:  # a tile changed directly, as the tutorial does
			for i: int in g.burning_tiles().slice(0, 1):
				g.intensity[i] = 0.0
		if s % 2 == 0:
			Autopilot.think(game, false)
		for k in 10:
			game.step(0.1)
		var all := PackedInt32Array()
		for i in g.intensity.size():
			if g.intensity[i] > 0.0:
				all.append(i)
		list_ok = list_ok and g.burning_tiles() == all and g.burning_count() == all.size()
		most = maxi(most, all.size())
		game._refresh_tiles()
		if s % 10 == 9:
			var shown := _picture()
			game.fire_vis._shown_world = 0  # as in a new world: every tile
			game._refresh_tiles()
			look_ok = look_ok and shown == _picture()
	check("the list of burning tiles is always what burns on the map", list_ok and most > 3, "up to %d tiles" % most)
	check("redrawing the changed tiles shows the same as redrawing all", look_ok)


func _picture() -> Array:
	var v = game.vegetation
	var plants := []
	for c in v.trees:
		plants.append([v.trees[c].visible, v.tree_state[c]])
	for c in v.bushes:
		plants.append([v.bushes[c].map(func(b): return b.visible), v.bush_state[c]])
	var lamps: Array = game.fire_lights.map(func(l): return l.visible)
	var names: Array = game.building_labels.map(func(l): return [l.text, l.modulate])
	return [game.ground._img["dyn"].get_data(), plants, v.tuft_burnt.keys().filter(func(c): return v.tuft_burnt[c]),
		lamps, names, game.fire_fx_keys.duplicate(), game.side_fx_keys.duplicate(), game.block_rubble.duplicate()]
