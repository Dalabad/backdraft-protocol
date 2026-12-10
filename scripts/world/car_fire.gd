extends Node3D
## A car fire (a small call): a car parked in a shop's parking lot catches fire. Flames
## and smoke come out of the car itself (fire_fx "car": its tile is blocked), the car
## goes soot black, and the call shows on the job bar and the edge arrows with the car
## fire picture. It burns as a normal fire: an engine's water puts it out (it never
## spreads to the cars beside it, but a spot at the shop can light the shop). While it
## burns nobody drives in or out of the lot. Once it is out a tow truck comes for the
## burnt car (traffic.send_tow, from the aisle in front of the spot) and the spot is free.
## Duck-typed like wreck.gd for the tow truck: tile_of, tow_goals, hook, hook_free.

const D = preload("res://scripts/core/game_data.gd")

enum St { BURNING, OUT, TOWING, DONE }

var game: Node
var grid
var car: Node3D         # the burning car (traffic.gd), until the tow truck has it
var tile := Vector2i.ZERO
var lot_k := -1
var st: int = St.BURNING
var put_out := false    # out with fuel left: the crews saved what they could
var _charred := false
var _out_for := 0.0
var _tow_wait := 0.0


func setup(g: Node, c: Node3D) -> void:
	game = g
	grid = g.grid
	car = c
	tile = c.cell
	lot_k = c.lot_k
	car.burning = true
	grid.car_fire_set[tile] = true
	grid.blocked_set[tile] = true
	var i: int = grid.idx(tile)
	grid.fuel[i] = D.CAR_FIRE_FUEL
	grid.ignite(tile, D.Fire.NORMAL, 0.3, true, true, true)
	if game.traffic:
		game.traffic.lot_closed[lot_k] = self


func burning() -> bool:
	return grid.is_burning(tile)


func centre() -> Vector3:
	return game.cell_to_world(tile)


## Every sim tick (main.gd).
func on_sim_tick(dt: float) -> void:
	if not _charred and grid.ever_burned[grid.idx(tile)] == 1 and is_instance_valid(car):
		_charred = true
		var soot: Material = game.make_mat(Color(0.09, 0.08, 0.08))
		(car.model as MeshInstance3D).material_override = soot
	match st:
		St.BURNING:
			if not burning():
				st = St.OUT
				put_out = grid.fuel[grid.idx(tile)] > 0.0
				game.incident_dir.on_car_fire_out(self)
		St.OUT:
			_out_for += dt
			if _out_for >= D.CAR_FIRE_TOW_DELAY:
				st = St.TOWING
				if game.traffic:
					game.traffic.send_tow(self, 0)
		St.TOWING:
			_tow_wait += dt
			if _tow_wait > D.TOW_GIVE_UP:  # no tow got through: the council clears it
				if is_instance_valid(car):
					_drop_car()
				hook_free(0)


## Tile of the burnt car (where its tow truck has to get to).
func tile_of(_k: int) -> Vector2i:
	return tile


## The tow truck stops on the aisle in front of the spot and backs up to the car.
func tow_goals(_k: int) -> Dictionary:
	return {grid.spot_front[tile]: true}


## Tow truck `tow` has the burnt car: it hangs off the boom behind the truck.
func hook(_k: int, tow: Node3D) -> void:
	if not is_instance_valid(car):
		hook_free(0)
		return
	var m: Node3D = car.model
	car.remove_child(m)
	tow.add_child(m)
	m.position = Vector3(0, 0.12, 1.95)
	m.rotation = Vector3(0.22, 0.0, 0.0)
	_drop_car()
	hook_free(0)


## The car is off the traffic list and gone (its model may hang off a tow truck).
func _drop_car() -> void:
	if game.traffic:
		game.traffic.cars.erase(car)
	car.queue_free()
	car = null


func hook_free(_k: int) -> void:
	if st == St.DONE:
		return
	st = St.DONE
	grid.blocked_set.erase(tile)
	grid.car_fire_set.erase(tile)
	grid.fuel[grid.idx(tile)] = 0.0
	if game.traffic and game.traffic.lot_closed.get(lot_k) == self:
		game.traffic.lot_closed.erase(lot_k)
	game.incident_dir.on_car_fire_cleared(self)
