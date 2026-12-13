extends RefCounted
## The debug test map (debug modal, "Test map"): a small fixed town for trying the
## vehicles and extinguishing agents without a shift going on around them.
##   - A fire station with one bay per player vehicle type (D.VEHICLE_INFO), each with
##     its vehicle parked inside, up to D.BAY_KEYS (ten) bays, each selectable with its
##     key (1-9, 0). The bays are the station's own rows, so the map is not bound by
##     D.MAX_BAYS, which limits what a player can buy.
##   - A road past the station, branching east to a turning circle: the fewest roads
##     that lead to the houses.
##   - Three houses, each three yard tiles from the road, one per fire type. A house
##     burns with its type for good: the fire never spreads and never goes out
##     (fire_grid.gd `pinned`), only an agent knocks it down for a moment.
##   - No traffic, pedestrians or ambient effects, no alarms, no victims, no fail
##     limits. It runs as a practice shift: the player's save slot is never written,
##     no stars are earned and the player's own station comes back in the menu.
## Holds main as `game`; main keeps the flag (`test_map`).

const D = preload("res://scripts/core/game_data.gd")
const FireGrid = preload("res://scripts/core/fire_grid.gd")

const WIDTH := 36
const SEED := 1
## Station top row, the road columns in front of it (left column), and the two-tile
## houses: tiles from the road they stand away, their letter on the map.
const STATION_TOP := 4
const ROAD_X := 8
const HOUSE_GAP := 3
const FIRE_TYPES := [D.Fire.NORMAL, D.Fire.OIL, D.Fire.ELECTRIC]

var game: Node


func _init(g: Node) -> void:
	game = g


## The vehicle types that fill the bays, one per type, in shop order.
static func vehicle_types() -> Array[String]:
	var out: Array[String] = []
	for t in D.VEHICLE_INFO:
		out.append(str(t))
	return out


## Row of the road branching east (its top row).
static func road_row() -> int:
	return STATION_TOP + vehicle_types().size() + 2


## The map in fire_grid.gd's MAP format. Fixed: the same every time.
static func layout() -> Array:
	var bays := vehicle_types().size()
	var hy := road_row()
	var height := hy + 10
	var rows: Array = []
	for y in height:
		rows.append(",".repeat(WIDTH).split(""))
	var put := func(x: int, y: int, ch: String) -> void:
		rows[y][x] = ch
	var fill := func(x0: int, y0: int, x1: int, y1: int, ch: String) -> void:
		for y in range(y0, y1 + 1):
			for x in range(x0, x1 + 1):
				rows[y][x] = ch
	# Station: one 4-tile-deep bay per row, then its two-tile practice yard.
	fill.call(2, STATION_TOP, 5, STATION_TOP + bays - 1, "S")
	fill.call(6, STATION_TOP, 7, STATION_TOP + bays - 1, "=")
	# The road past the station, the branch east and a turning circle at its end.
	fill.call(ROAD_X, 2, ROAD_X + 1, hy + 4, ".")
	fill.call(ROAD_X + 2, hy, 23, hy + 1, ".")
	fill.call(24, hy - 1, 27, hy + 2, "@")
	fill.call(25, hy, 26, hy + 1, "*")
	# Hydrants on the kerb along the branch.
	put.call(14, hy, "H")
	put.call(20, hy + 1, "H")
	# Houses, HOUSE_GAP yard tiles from the road: north and south of the branch, and past the circle.
	fill.call(15, hy - HOUSE_GAP - 2, 16, hy - HOUSE_GAP - 1, "a")
	fill.call(15, hy + 2 + HOUSE_GAP, 16, hy + 3 + HOUSE_GAP, "b")
	fill.call(28 + HOUSE_GAP, hy, 29 + HOUSE_GAP, hy + 1, "c")
	var out: Array = []
	for r in rows:
		out.append("".join(r))
	return out


## Start the test map: a practice shift in the fixed town, every vehicle in its bay.
func start() -> void:
	game.practice = true
	game.test_map = true
	game.bank = D.START_BANK
	game.station_vehicles.assign(vehicle_types())
	game.district = "elm"
	game.time_of_day = 0
	game.endless = false
	game.start_mission(0, SEED)
	_light_fires()
	game.schedule.clear()  # no alarms
	game.callout("Test map: every house burns for good. Try the agents; End shift leaves.")


## Every house burns with its own type, pinned: it neither spreads nor goes out.
func _light_fires() -> void:
	var grid: FireGrid = game.grid
	grid.electric = true
	var houses := _houses()
	for k in houses.size():
		var type: int = FIRE_TYPES[k % FIRE_TYPES.size()]
		var b: int = houses[k]
		grid.building_hazard[b] = type
		for c: Vector2i in grid.building_tiles[b]:
			grid.ignite(c, type, 0.8, true, true, true)
			grid.pinned[c] = true
	game.visuals_dirty = true


## The houses' building ids, in fire type order (see FIRE_TYPES).
func _houses() -> Array[int]:
	var grid: FireGrid = game.grid
	var hy := road_row()
	var spots: Array[Vector2i] = [
		Vector2i(15, hy - HOUSE_GAP - 2), Vector2i(15, hy + 2 + HOUSE_GAP), Vector2i(28 + HOUSE_GAP, hy)]
	var out: Array[int] = []
	for c in spots:
		out.append(grid.bld[grid.idx(c)])
	return out


## The fire type each house burns with: building id -> D.Fire (tests).
func house_types() -> Dictionary:
	var out := {}
	var houses := _houses()
	for k in houses.size():
		out[houses[k]] = FIRE_TYPES[k % FIRE_TYPES.size()]
	return out
