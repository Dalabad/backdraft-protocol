extends RefCounted
## The debug test map (debug modal, "Test map"): a small fixed town for trying the
## vehicles and extinguishing agents without a shift going on around them.
##   - A fire station with one bay per player vehicle type (D.VEHICLE_INFO), each with
##     its vehicle parked inside, up to D.BAY_KEYS (ten) bays, each selectable with its
##     key (1-9, 0). The bays are the station's own rows, so the map is not bound by
##     D.MAX_BAYS, which limits what a player can buy.
##   - A loop of two-lane roads round the station's block: the road past the bays,
##     a road along the top, one down the east side and the branch back west in front
##     of the near houses. The road past the bays runs on south over the map edge, where
##     tow trucks come in.
##   - Three houses, each three yard tiles from the road, one per fire type. A house
##     burns with its type for good: the fire never spreads and never goes out
##     (fire_grid.gd `pinned`), only an agent knocks it down for a moment.
##   - A hospital beside the road south of the loop: its ambulances fetch the people
##     the rescue crews carry out.
##   - A shop with a parking lot on the top road, and a house south of the branch: the
##     buildings the debug modal's incident buttons set alight.
##   - Traffic on the roads (parked cars in the lot, tow trucks for crashes and burnt
##     cars), but no pedestrians or ambient effects, no alarms, no victims, no fail
##     limits. It runs as a practice shift: the player's save slot is never written,
##     no stars are earned and the player's own station comes back in the menu.
## Holds main as `game`; main keeps the flag (`test_map`).

const D = preload("res://scripts/core/game_data.gd")
const FireGrid = preload("res://scripts/core/fire_grid.gd")

const WIDTH := 36
const SEED := 1
## Station top row, the road columns in front of it (left column), the top road's rows
## (top row) and the east road's columns (left column), and the two-tile houses: tiles
## from the road they stand away, their letter on the map.
const STATION_TOP := 4
const ROAD_X := 8
const TOP_Y := 1
const EAST_X := 26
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
	# The loop: the road past the station (on south over the map edge), the top road,
	# the east road and the branch back west in front of the near houses.
	fill.call(ROAD_X, TOP_Y, ROAD_X + 1, height - 1, ".")
	fill.call(ROAD_X + 2, TOP_Y, EAST_X + 1, TOP_Y + 1, ".")
	fill.call(EAST_X, TOP_Y + 2, EAST_X + 1, hy + 1, ".")
	fill.call(ROAD_X + 2, hy, EAST_X - 1, hy + 1, ".")
	# Hydrants on the kerb along the branch.
	put.call(14, hy, "H")
	put.call(20, hy + 1, "H")
	# Water on the far side of the loop from the station: hydrants on the top road and
	# the east road, a pond in the yard north of the east house and a lake to its south.
	put.call(24, TOP_Y, "H")
	put.call(EAST_X + 1, STATION_TOP + 1, "H")
	put.call(EAST_X, hy - 3, "H")
	put.call(EAST_X + 5, hy - 3, "W")
	fill.call(EAST_X + 3, hy + 5, EAST_X + 5, hy + 6, "~")
	# Houses, HOUSE_GAP yard tiles from the road: north and south of the branch, and east of the loop.
	fill.call(15, hy - HOUSE_GAP - 2, 16, hy - HOUSE_GAP - 1, "a")
	fill.call(15, hy + 2 + HOUSE_GAP, 16, hy + 3 + HOUSE_GAP, "b")
	fill.call(EAST_X + 2 + HOUSE_GAP, hy, EAST_X + 3 + HOUSE_GAP, hy + 1, "c")
	# The shop and its parking lot (aisle at the top road), and a house south of the branch.
	fill.call(18, TOP_Y + 2, 21, TOP_Y + 4, "%")
	fill.call(18, TOP_Y + 5, 21, TOP_Y + 6, "M")
	fill.call(21, hy + 3, 22, hy + 4, "d")
	# The hospital: four ambulance bays opening east onto the road past the station.
	fill.call(ROAD_X - 3, hy + 3, ROAD_X - 1, hy + 6, "+")
	var out: Array = []
	for r in rows:
		out.append("".join(r))
	return out


## Start the test map: a practice shift in the fixed town, every vehicle in its bay.
## Debug builds only (main.debug_available).
func start() -> void:
	if not game.debug_available():
		return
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
	game.callout("Test map: three houses burn for good. Try the agents; the debug modal starts incidents; End shift leaves.")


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
		Vector2i(15, hy - HOUSE_GAP - 2), Vector2i(15, hy + 2 + HOUSE_GAP), Vector2i(EAST_X + 2 + HOUSE_GAP, hy)]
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
