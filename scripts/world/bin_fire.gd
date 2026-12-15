extends Node3D
## Bin fire (a "bin" alarm, Incidents node 2; see D.BIN_FIRE_FUEL and on): a wheelie bin on the
## sidewalk in front of a house burns out of its open top (fire_fx "bin" at grid.bin_spot). It burns
## as a normal fire on its yard tile, but never spreads by itself (grid.bin_fire_set): left burning
## for BIN_SPREAD_TIME seconds it lights the house behind it, which then burns as any house fire.
## An engine's water puts it out, and so does a rescue crew's fire extinguisher (rescue_crew.gd).
## Once it is out the bin is soot black; BIN_CLEAR_DELAY seconds later it is gone and the call ends.
## on_sim_tick(dt) runs it every sim tick (main.gd).

const D = preload("res://scripts/core/game_data.gd")
const DecoKit = preload("res://scripts/world/deco_kit.gd")

enum St { BURNING, OUT, DONE }

## How far the bin stands in from the tile's road edge (world units): on the sidewalk strip.
const KERB_IN := 0.45

var game: Node
var grid
var tile := Vector2i.ZERO   # the yard tile the bin stands on
var road := Vector2i.ZERO   # the road tile in front of it (where crews stand to fight it)
var house := Vector2i.ZERO  # the building tile behind it, which it lights if left
var bin: MeshInstance3D
var st: int = St.BURNING
var burn_time := 0.0        # seconds it has been burning
var spread := false         # it has lit the house
var put_out := false        # out with fuel left: a crew put it out
var _out_for := 0.0


func setup(g: Node, c: Vector2i, road_c: Vector2i, house_c: Vector2i) -> void:
	game = g
	grid = g.grid
	tile = c
	road = road_c
	house = house_c
	var out := Vector3(road_c.x - c.x, 0.0, road_c.y - c.y)
	var spot: Vector3 = out * (game.TILE * 0.5 - KERB_IN)
	position = game.cell_to_world(c) + spot
	bin = DecoKit.make("wheelie_bin")
	bin.scale = Vector3.ONE * D.BIN_SCALE
	add_child(bin)
	basis = Basis.looking_at(out)  # its front (-Z) to the road, lid and wheels to the house
	grid.bin_fire_set[c] = true
	grid.bin_spot[c] = spot
	var i: int = grid.idx(c)
	grid.fuel[i] = D.BIN_FIRE_FUEL
	grid.ignite(c, D.Fire.NORMAL, 0.3, true, true, true)


func burning() -> bool:
	return grid.is_burning(tile)


## Where the call shows on the job bar and the edge arrows.
func centre() -> Vector3:
	return position


## Where a crew stands to fight it: the yard tile beside it along the sidewalk (in reach of the
## extinguisher, off the road), or the road tile in front if neither side is free.
func stand_tile() -> Vector2i:
	var side := Vector2i(house.y - tile.y, tile.x - house.x)
	for n: Vector2i in [tile + side, tile - side]:
		if grid.in_bounds(n) and grid.mat[grid.idx(n)] == D.Mat.YARD and not grid.lot_set.has(n) \
				and not grid.water_at.has(n) and not grid.lake_set.has(n) and not grid.is_burning(n):
			return n
	return road


## Where a troop carrier parks: on the street on the bin's other side from the crew's stand tile,
## so it hides neither the bin nor the crew at work (failing that, on the crew's side).
func van_spot() -> Vector2i:
	var s := stand_tile()
	if s == road:
		return road
	var along: Vector2i = s - tile
	for n: Vector2i in [road - along * 2, road - along, road + along * 2]:
		if grid.is_street(n) and not grid.is_junction(n):
			return n
	return road


## Every sim tick (main.gd).
func on_sim_tick(dt: float) -> void:
	match st:
		St.BURNING:
			if not burning():
				st = St.OUT
				put_out = grid.fuel[grid.idx(tile)] > 0.0
				bin.material_override = game.make_mat(Color(0.09, 0.08, 0.08))  # soot black
				game.incident_dir.on_bin_fire_out(self)
				return
			burn_time += dt
			if not spread and burn_time >= D.BIN_SPREAD_TIME:
				spread = true
				game.incident_dir.on_bin_fire_spread(self)
		St.OUT:
			_out_for += dt
			if _out_for >= D.BIN_CLEAR_DELAY:
				clear()


## The burnt bin is gone: its tile is a plain yard again (what fuel is left burns as grass).
func clear() -> void:
	if st == St.DONE:
		return
	st = St.DONE
	grid.bin_fire_set.erase(tile)
	grid.bin_spot.erase(tile)
	var i: int = grid.idx(tile)
	grid.fuel[i] = minf(grid.fuel[i], D.START_FUEL[D.Mat.YARD])
	game.incident_dir.on_bin_fire_cleared(self)
