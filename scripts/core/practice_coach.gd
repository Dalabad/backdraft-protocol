extends RefCounted
## The practice shift for main.gd (Help, Try it): a fresh station on an Easy day in Elm
## Park with a guided first fire; moves the guide on step by step and gives the player's
## own station back afterwards. Holds main as `game`; the guide state hud.gd reads
## (practice, practice_step, practice_fire, practice_engine) stays on main.

const D = preload("res://scripts/core/game_data.gd")
const FireGrid = preload("res://scripts/core/fire_grid.gd")

var game: Node
var _done_left := 0.0  # seconds the "Well done" banner stays up


func _init(g: Node) -> void:
	game = g


func start_practice() -> void:
	game.practice = true
	game.bank = D.START_BANK
	game.station_vehicles.assign(D.START_VEHICLES)
	game.district = "elm"
	game.time_of_day = 0
	game.endless = false
	game.start_mission(0, -1)
	practice_opening()


## A small fire in a house 6 to 12 tiles from the station; the first alarm waits.
func practice_opening() -> void:
	var grid: FireGrid = game.grid
	game.callout("Dispatch: Practice! A small fire near the station.")
	for ev in game.schedule:
		ev.t = float(ev.t) + 30.0  # and the guide keeps pushing them back while it runs
	var st: Vector2i = game.station_gate()
	var best := -1
	var best_score := INF
	for b in grid.building_names.size():
		if not grid.building_is_house[b]:
			continue
		var tl: Array = grid.building_tiles[b]
		var d := Vector2((tl[0] as Vector2i) - st).length()
		var score := absf(d - 9.0) + (0.0 if grid.building_hazard[b] == D.Fire.NORMAL else 20.0)
		if d >= 6.0 and score < best_score:
			best_score = score
			best = b
	game.practice_engine = game.station_mgr.bay_vehicle(0)
	if best < 0 or game.practice_engine == null:
		game.practice_step = 0
		return
	grid.building_hazard[best] = D.Fire.NORMAL  # water works on it
	var tiles: Array = grid.building_tiles[best]
	game.practice_fire = [tiles[0]]
	grid.ignite(tiles[0], D.Fire.NORMAL, 0.4, true, true, true)
	game.alarms_run += 1
	set_practice_step(1)
	game.focus_camera((game.cell_to_world(st) + game.cell_to_world(tiles[0])) * 0.5)


func set_practice_step(k: int) -> void:
	game.practice_step = k
	if k > 0:
		game.settings.speak(game.PRACTICE_STEPS[k])
	if game.hud:
		game.hud.refresh_guide()


## Moves the guide on as the player does each step; other alarms wait meanwhile.
func practice_tick(dt: float) -> void:
	if not game.practice or game.practice_step == 0:
		return
	for ev in game.schedule:
		ev.t = float(ev.t) + dt
	var eng: Node3D = game.practice_engine
	if eng == null or not is_instance_valid(eng):
		set_practice_step(0)
		return
	match game.practice_step:
		1:
			if game.selected == eng:
				set_practice_step(2)
		2:
			if not eng.at_home:
				set_practice_step(3)
			elif game.selected != eng:
				set_practice_step(1)
		3:
			if eng.wet or eng.tank < eng.tank_max() - 0.3:
				set_practice_step(4)
	if game.practice_step in [2, 3, 4] and practice_fire_out():
		_done_left = 6.0
		set_practice_step(5)
	elif game.practice_step == 5:
		_done_left -= dt
		if _done_left <= 0.0:
			set_practice_step(0)


func practice_fire_out() -> bool:
	var grid: FireGrid = game.grid
	for c in game.practice_fire:
		if grid.intensity[grid.idx(c)] > 0.0:
			return false
	return true


## Where the guide's hand points (world), or null: the engine, then the fire.
func practice_target() -> Variant:
	if not game.practice or game.practice_engine == null or not is_instance_valid(game.practice_engine):
		return null
	match game.practice_step:
		1:
			return game.practice_engine.global_position
		2:
			return game.cell_to_world(game.practice_fire[0])
	return null


func end_practice() -> void:
	game.practice_step = 0
	game.practice_fire.clear()
	game.practice_engine = null
	if game.hud:
		game.hud.refresh_guide()
	if not game.practice:
		return
	game.practice = false
	game.test_map = false  # (the debug test map runs as a practice shift)
	game.station_mgr.load_station()
	game.restore_picks()
