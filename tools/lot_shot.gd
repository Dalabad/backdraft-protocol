extends SceneTree
## Parking lot look check (R6): a daytime close-up of a shop's parking lot with cars in it
## (lot.png), then the same lot with a car on fire (lot_fire.png) and a fire engine parked
## in a spot putting it out (lot_engine.png), saved to the folder given after "--".
##   Godot --audio-driver Dummy --path . -s res://tools/lot_shot.gd -- <out dir>

var game
var out := ""
var n := 0
var lot: Dictionary
var eng: Node3D


func _initialize() -> void:
	out = OS.get_cmdline_user_args()[0]
	root.size = Vector2i(1600, 900)
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)


func _process(_d: float) -> bool:
	n += 1
	if n == 2:
		game.set_time_of_day(0)
		game.manual_step = false  # build the scenery too
		game.start_mission(1, 5)
		game.manual_step = true
		game.schedule = [{"t": 99999.0, "kind": "flareup"}]
		for i in game.grid.intensity.size():
			game.grid.intensity[i] = 0.0
		for i in 20:
			game.step(0.1)
		lot = game.grid.park_lots[0]
		game.camera.size = 7.0
		game.focus_camera(game.cell_to_world(lot.mouth - lot.out))
	if n == 40:
		root.get_texture().get_image().save_png(out + "/lot.png")
		for c in game.traffic.fire_candidates():  # a car in this lot catches fire
			if c.lot_k == 0:
				var cf = game.CarFireScript.new()
				game.world.add_child(cf)
				cf.setup(game, c)
				game.car_fires.append(cf)
				break
		for i in 40:
			game.step(0.1)
		game._refresh_tiles()  # (manual stepping: the flames are drawn here)
		if not game.car_fires.is_empty():
			game.focus_camera((game.cell_to_world(game.car_fires[0].tile) + game.cell_to_world(lot.mouth - lot.out)) * 0.5)
	if n == 60:
		root.get_texture().get_image().save_png(out + "/lot_fire.png")
		eng = game.bay_vehicle(0)
		var f = game.car_fires[0] if not game.car_fires.is_empty() else null
		if f:
			# An engine in the free spot nearest the burning car.
			var best: Vector2i = lot.spots[0]
			var bd := INF
			for sp in lot.spots:
				if sp != f.tile and not game.traffic.spot_taken(sp):
					var dd: float = Vector2(sp - f.tile).length()
					if dd >= 1.5 and dd < bd:
						bd = dd
						best = sp
			eng.cell = best
			eng.position = game.cell_to_world(best)
			eng.at_home = false
			eng._face(eng.position + Vector3((best - game.grid.spot_front[best]).x, 0, (best - game.grid.spot_front[best]).y))
			eng.snap_model()
			eng.light_bar.active = true
		for i in 15:
			game.step(0.1)
		game._refresh_tiles()
	if n == 100:
		root.get_texture().get_image().save_png(out + "/lot_engine.png")
		quit()
	return false
