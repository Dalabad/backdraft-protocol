extends RefCounted
## Coarse tile grid. Each tile holds one fire state (intensity + type).
## Spread depends only on tile material and fire type (no wind).
## The map also marks water sources: hydrants on roads, ponds (2 x 2 tiles, only in the
## station park; see districts.station_park) and a lake, the fire station lot ('S') where
## every unit starts, and the hospital lot ('+') where the ambulances (EMS) start.

const D = preload("res://scripts/core/game_data.gd")

## '.' road, ',' yard, ';' garden (yard with flower beds), 'H' hydrant (road), 'W' pond (yard; 2 x 2 tiles at least),
## ':' a field of crops (yard).
## '&' woods (yard full of trees).
## ''' a footpath of dirt over a yard (people walk on it, vehicles do not drive there).
## '-' a field path: a street of dirt, no sidewalk, paint, lamps or signs (a turning circle at its
## end is part of it).
## '~' lake in a park (a big water source; nobody walks or drives across it),
## 'S' fire station: one bay per row, 4 tiles deep along X (a 7.5 u bay holds the longest
##     vehicle), bays open east onto the road; never burns. Elm Park has two rows.
## '#' fire station expansion lot: one more bay per row once built (until then a
##     fenced construction site nobody drives into).
## 'p' the station park (grass and trees, see districts.gd station_park); 'k' the paved path
##     round the station inside it.
## '=' the station's practice yard: concrete in front of the bays (between their doors
##     and the road). Vehicles cross it straight in and out and wait there to back in;
##     idle crews drill and wash vehicles on it. Never burns.
## '+' hospital: one ambulance bay per row, 3 tiles deep along X (an ambulance is 4.0 u
##     long and parks pulled forward like the station's vehicles), four rows: the bays
##     are on the long side, open east onto the road; never burns.
## Buildings: an uppercase letter (not G/H/S/W) is an apartment block; a lowercase
## letter or a digit is a single house. 'G' is a garage: one storey, part of the
## house it touches (burns and collapses with it).
## '>' '<' '^' '_': a one-way street east / west / north / south: a road one tile (one
## lane) wide between two junctions, with this mark on one of its tiles.
## '@' turning circle at the end of a dead-end street: road round an island '*' (grass,
##     no sidewalk). Traffic goes round it keeping right (island on the left) and drives
##     back out the way it came (see _setup_circles). Round the island where two roads
##     cross ('@' ring of 4 x 4 on the crossing and its corners, '*' 2 x 2 island on the
##     old crossing): a roundabout. Same flow; drivers coming in give way to traffic
##     already on the ring (signals.gd).
## '%' parking lot at the shops: a patch 3 tiles deep along a two-lane road (see
##     _setup_park_lots). The row at the road is the aisle, with the mouth (the way in
##     and out) in its middle; the back row, at the shop, holds the spots, and the
##     middle row is their aprons (a real-size car is 1.4 tiles long: nose in the spot,
##     tail on its apron). Cars turn in and out from the lane on the lot's side (keep
##     right). Never burns, except a car burning in its spot.
## Every road is two lanes wide; traffic keeps right (see _setup_lanes).
const MAP := [
	"..................................................",
	"....................H................H............",
	"..,,,,,,..,,,,,,..,,,,,,..ggG,ii..,LLLL,.,,mm,;;..",
	"..,AAA,,H.,BBBB,..,CCC,,..gg,;ii..,LLLL,H,,mm,;;..",
	"..,AAA,,..,BBBB,..,CCC,,..;;,;;;..,LLLL,_,,,,,,,..",
	"..,AAA,,.H,,,,,,..,CCC,,..jj,;kk..,;;;;,.,;;,nn,..",
	"..,,,,,,..,,,,,@@@@,,,,,..jjG,kk..,,,,,,.,;;Gnn,H.",
	"...............@**@.......................,,,,,,..",
	"...............@**@...........H..............>....",
	"..,,,,,,..,,,,,@@@@,,,,,..o,p,q,..,,,,,,,.ttG,uu..",
	"..,DDDD,..,EEE,,..,FFF,,..o,p,q@@@@,OOO,,.tt,,uu..",
	"..,DDDD,..,EEE,,H.,FFF,,..;;;;;@**@,OOO;,^,,,,,,H.",
	"..,,,,,,..,EEE,,..,FFF,,..,RRR,@@@@,OOO,,.vv,;xx..",
	"..,,,,,,..,,,,,,..,,,,,,..,RRR,,,,,,,,,,,Hvv,;xx..",
	"....H.............................................",
	"............................H.....................",
	"..,,,;rr..99,;;,..;;,,;;..44,55,..,MMMM,..,,,+++..",
	"..,,,;rr..99G;;,..;;,,;;..44,55,..,MMMM,..,,,+++..",
	"..,,,,,,H.,,,,,,..yy,,zz..;;;;;;..,%%%%,..;;,+++..",
	"..aa,;;,..,;;,,,..yy,Gzz..66,,77..,%%%%,..bb,+++..",
	"..aaG;;,..,;;,,,..,,,,,,..66,G77.H;%%%%,H.bbG,,,..",
	"....................H.............................",
	"..................................................",
	"..,,,,,,..ccG,dd..####==..,;;,,;..,QQQQ,,,,,,,,,..",
	"..,NNN,,..cc,;dd..####==..;~~~,,..,QQQQ@@@@TTT,,..",
	"..,NNN,,..;;,;;;..####==..,~~~~;..,,,,,@**@TTT,,..",
	"..,NNN,,..ee,,ff..SSSS==..,,~~~,..;;,ll@@@@TTT,,..",
	"..,,,,,,..ee,Gff..SSSS==..;,,;,,..;;Gll,..,,,,,,..",
	"..........H.......................H...............",
	"..................................................",
	"..oo,;pp..,,,,,,..ss,tt,..,VVVV,..ww,;xx..yy,,zz..",
	"..ooG;pp..,UUUU,..ss,ttG..,VVVV,..wwG;xx..yy,Gzz..",
	"..,,,,,,..,UUUU,..;;;;;;..,%%%%,..,,,,,,..;;,;;,..",
	"..;;,,,,..,,,,,,..uu,,vv..,%%%%,..,XXX,,..;;,,,,..",
	"..;;;;,,..qq,Grr..uuG,vv..,%%%%,..,XXX,,..,,,,,,H.",
	"....H.............................................",
	"......................H...........................",
	"..,,,,,,..11,22,..,ZZZZ,..55,;66..,,,,,,..aa,;bb..",
	"..,YYY,,..11G22,..,ZZZZ,..55G;66..,KKK,,..aaG;bb..",
	"..,YYY,,..;;,;;,..,%%%%,..;;,;;;..,KKK,,..,,,,,,..",
	"..,YYY,,..33,,44..,%%%%,H.77,88,..,KKK,,..cc,dd,..",
	"..,,,,,,..33,G44..,%%%%,..77,88G..,,,,,,..ccGdd,..",
	"..............................H...................",
	"....H.............................................",
	"..,,,,,,..ee,;ff..gg,hh,..,,,,,,..ii,;jj..hh,;ii..",
	"..,JJJJ,..eeG;ff..ggGhh,..,IIII,..iiG;jj..hhG;ii..",
	"..,JJJJ,..;;,,;;..,,,,,,..,IIII,..;;,;;,..;;,;;,..",
	"..,,,,,,..;;;,;;..,,,,,,..,,,,,,..,,,,,,..,,,,,,H.",
	"............H.............H.......................",
	"..................................................",
]
const DIRS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
## One-way marks in the map (road tiles): the stretch of road they sit on runs this way.
const ONE_WAY_MARKS := {">": Vector2i(1, 0), "<": Vector2i(-1, 0), "^": Vector2i(0, -1), "_": Vector2i(0, 1)}
## Road rows (columns) side by side for at least this many tiles make a road.
const MIN_LANE_RUN := 3
## The station's (and hospital's) garage doors face this way; walls on every other side.
const STATION_DOOR := Vector2i(1, 0)

var w := 0
var h := 0
## The layout this grid is built from (MAP, or a district from districts.gd); same size.
var map: Array = MAP
var mat := PackedInt32Array()
var bld := PackedInt32Array()        # building id, -1 if none
var fuel := PackedFloat32Array()
var intensity := PackedFloat32Array()
var ftype := PackedInt32Array()
var known := PackedByteArray()       # fire type revealed on this tile
var ever_burned := PackedByteArray()
var cooled := PackedByteArray()     # 1: a helpful stream hit the tile or a neighbour since the last tick (no growth)
var exposure := PackedFloat32Array()  # heat a tile has soaked up from burning neighbours; ignites at 1.0

var building_names: Array[String] = []
var building_tiles: Array = []       # Array of Array[Vector2i]
var electric := true  # false: no electrical buildings (Incidents tree not that far yet)
var building_hazard: Array[int] = [] # fire type a building produces (hidden)
var building_scouted: Array[bool] = []
var building_destroyed: Array[bool] = []
var building_is_house: Array[bool] = []  # single house (else apartment block)

var garage_set := {}                 # Vector2i -> true: garage tile (one storey, part of a house)
var green_set := {}                  # Vector2i -> true: station park tile (more trees)
var path_set := {}                   # Vector2i -> true: paved path round the station (nothing grows, never burns)
var garden_set := {}                 # Vector2i -> true: garden yard tile (flower beds)
var track_set := {}                  # Vector2i -> true: street tile of a field path (dirt)
var wood_set := {}                   # Vector2i -> true: woods (a yard full of trees)
var dirt_set := {}                   # Vector2i -> true: footpath tile (dirt over a yard)
var field_set := {}                  # Vector2i -> true: field tile (crops, no trees or bushes)

var water_points: Array = []        # [{cell: Vector2i, kind: D.Src}]
var water_at := {}                   # Vector2i -> D.Src
var lake_set := {}                   # Vector2i -> true: lake tile (blocks walking and driving)

var station_tiles: Array[Vector2i] = []
var station_set := {}
var station_bays: Array[Vector2i] = []  # tile each bay's vehicle parks on (second from the door); in build order
var bay_backs: Array[Vector2i] = []  # back tile (west end) of each bay's lot, same order
var expansion_set := {}  # '#' tiles: station bays still to be built
var yard_set := {}  # '=' tiles: the station's practice yard in front of the bays
var closed_set := {}     # lot tiles of bays not built yet: nobody goes in
var hospital_tiles: Array[Vector2i] = []
var hospital_set := {}
var hospital_bays: Array[Vector2i] = []  # where each ambulance parks: second tile from the door (see _bay_park_tile)
var lot_set := {}  # station + yard + hospital tiles: never burn, entered only through the doors
## Parking lots at the shops ('%'): every lot tile, and each lot as {tiles, spots, aisle:
## Array[Vector2i], mouth: Vector2i, road: Vector2i (the lane tile in front of the mouth),
## out: Vector2i (mouth -> road)}. spot_front: spot tile -> its apron, the tile a vehicle
## drives into it from (and backs out onto); apron_of: apron -> its spot (only that
## spot's car uses it). park_lot_of: lot tile -> index in park_lots.
var park_set := {}
var park_lots: Array = []
var spot_front := {}
var apron_of := {}
var park_lot_of := {}
## Spot tiles with a car burning (or burnt out) on them: they burn although they are paving.
var car_fire_set := {}
## Yard tiles with a burning (or burnt) wheelie bin at their kerb (bin_fire.gd): the fire is the
## bin's, so it never spreads to or from the tile (the bin lights its house itself), and its
## flames stand at bin_spot[c] (world offset from the tile centre, its y the bin's top).
var bin_fire_set := {}
var bin_spot := {}
## Lawn tiles of a grass fire call (grass_fire.gd): fire spreads onto them fast (D.GRASS_SPREAD), past the
## max_burning cap, and, alight, they flare up and burn out fast (D.GRASS_GROWTH, D.GRASS_BURN). Value:
## the grass fire node.
var lawn_set := {}
## Car accidents (wreck.gd): wreck tiles nobody drives or walks through (only to), and
## fuel spills: road tiles that catch fire from any flame or spark next to them and burn
## as oil. Value: foam still needed to cover the spill (D.SPILL_FOAM when fresh).
var blocked_set := {}
## Fences between two tiles, [from, to] -> true both ways: nobody steps across (farm_props.gd).
var fences := {}
## The farm (farm_props.gd): tiles full of hay, tile -> true (D.HAY_GROWTH), and the barn's building id, -1 without.
var hay_set := {}
var barn := -1
## Closed tiles (also in blocked_set) that people on foot still cross: a fallen tree
## (fallen_tree.gd), a street coned off at a gas leak (gas_leak.gd). Vehicles keep out as of any closed tile.
var foot_set := {}
var spill_set := {}
## Flooding (flood.gd): road tiles under water deep enough to close them to traffic. Station vehicles
## still drive through. Value: the flood node.
var flood_set := {}
## Debug test map (test_map.gd): tiles whose fire never goes out or spreads. They keep
## burning with their type; an extinguishing agent knocks the intensity down to PIN_FLOOR
## at most, and it grows back every tick, so the effect of an agent can be watched.
var pinned := {}  # Vector2i -> true
const PIN_FLOOR := 0.05
## Tutorial (tutorial.gd): fires stay on the tiles they were lit on. They neither spread nor
## burn down, so each one waits for the player, and agents put them out as usual.
var contained := false

## Lanes per tile (see _setup_lanes): lane_x[i] the travel direction along X on tile i
## (+1 east, -1 west, 0 none), lane_y[i] along Z (+1 south, -1 north). Read them with
## lane_h(c) / lane_v(c).
var lane_x := PackedInt32Array()
var lane_y := PackedInt32Array()
## One-way streets (one lane wide): road tile -> the way its lane runs; and each street
## between its junctions as {tiles: Array[Vector2i], dir: Vector2i}.
var one_way := {}
var one_ways: Array = []
## Dead ends: turning-circle road tiles ('@'), their islands ('*'), and each circle as
## {tiles, island: Array[Vector2i], mouth: Array[Vector2i] (the street's last two tiles),
## dir: Vector2i (driving in)}. Circle tiles are in one_way too: one way round.
var circle_set := {}
var island_set := {}
var dead_end_set := {}  # the street tiles leading to a turning circle: no U-turns there (turn in the circle)
var circles: Array = []

var exits: Array[Vector2i] = []
var exit_set := {}
var rng := RandomNumberGenerator.new()
var spread_mult := 1.0
var rain := 0.0  # 0 dry .. 1 storm rain (storm.gd): slows spread, growth and embers (D.RAIN_*)
var max_burning := 9999  # hard cap on simultaneously burning tiles


## Real scale: a car is 4.6 m long, a garage tile 3.3 m, so every garage ('G') is two
## tiles deep, its door at the sidewalk. One with a yard tile between it and the road
## takes that tile in (and opens straight onto the road); one opening onto the road
## takes in the yard tile behind it. A garage with no room for either is left out (yard).
static func deepen_garages(rows: Array) -> Array:
	var out: Array = rows.duplicate()
	var hh := out.size()
	var ww := (out[0] as String).length()
	var at := func(x: int, y: int) -> String:
		return (out[y] as String)[x] if x >= 0 and y >= 0 and x < ww and y < hh else ""
	var is_road := func(s: String) -> bool:
		return s != "" and ".H<>^_@=".contains(s)
	var put := {}  # tile -> new character
	for y in hh:
		for x in ww:
			if at.call(x, y) != "G":
				continue
			var c := Vector2i(x, y)
			var grow := Vector2i(-1, -1)
			var on_road := false
			for d in DIRS:  # opens straight onto the road: the yard behind becomes its inside
				if is_road.call(at.call(x + d.x, y + d.y)):
					on_road = true
					var b: Vector2i = c - d
					if at.call(b.x, b.y) in [",", ";"]:
						grow = b
					break
			if not on_road:
				for d in DIRS:  # a yard tile with the road past it: the garage moves up to the sidewalk
					var f: Vector2i = c + d
					if at.call(f.x, f.y) == "," and is_road.call(at.call(f.x + d.x, f.y + d.y)):
						grow = f
						break
			if grow.x < 0 or put.has(grow):
				put[c] = ","
			else:
				put[grow] = "G"
	for p: Vector2i in put:
		var row: String = out[p.y]
		out[p.y] = row.substr(0, p.x) + put[p] + row.substr(p.x + 1)
	return out


## Real scale: a house one tile wide is 3.3 m, and once it gives up a metre to the
## sidewalk barely more than a door. Every such house takes in the strip of yard along
## one long side (the side away from the road where it can), so it is two tiles wide.
## Terrace rows end up wall to wall, like real row houses. A house with no free yard
## strip on either side (the last of a tight row) becomes garden instead.
static func widen_narrow_houses(rows: Array) -> Array:
	var out: Array = rows.duplicate()
	var hh := out.size()
	var ww := (out[0] as String).length()
	var at := func(x: int, y: int) -> String:
		return (out[y] as String)[x] if x >= 0 and y >= 0 and x < ww and y < hh else ""
	var seen := {}
	for y0 in hh:
		for x0 in ww:
			var ch: String = at.call(x0, y0)
			if seen.has(Vector2i(x0, y0)) or ch in ".-',;:&HWS#G~+<>^_=@*%" or not (ch != ch.to_upper() or ch.is_valid_int()):
				continue
			# One house: the connected patch of its letter.
			var tiles: Array[Vector2i] = []
			var stack: Array[Vector2i] = [Vector2i(x0, y0)]
			seen[Vector2i(x0, y0)] = true
			while not stack.is_empty():
				var c: Vector2i = stack.pop_back()
				tiles.append(c)
				for d in DIRS:
					var n: Vector2i = c + d
					if not seen.has(n) and at.call(n.x, n.y) == ch:
						seen[n] = true
						stack.append(n)
			var lo := tiles[0]
			var hi := tiles[0]
			for c in tiles:
				lo = Vector2i(mini(lo.x, c.x), mini(lo.y, c.y))
				hi = Vector2i(maxi(hi.x, c.x), maxi(hi.y, c.y))
			var size := hi - lo + Vector2i.ONE
			if mini(size.x, size.y) >= 2 or tiles.size() != size.x * size.y:
				continue
			var across := Vector2i(1, 0) if size.x == 1 else Vector2i(0, 1)  # the narrow way
			var best: Array[Vector2i] = []
			var best_score := -1
			for side in [across, -across]:
				var strip: Array[Vector2i] = []
				var ok := true
				for c in tiles:
					var n: Vector2i = c + side
					if not at.call(n.x, n.y) in [",", ";"]:
						ok = false
						break
					for d in DIRS:  # never join up with another house of the same letter
						var m: Vector2i = n + d
						if at.call(m.x, m.y) == ch and not tiles.has(m):
							ok = false
					strip.append(n)
				if not ok:
					continue
				# Away from the road: the far side of the house is road (it faces the street).
				var back: Vector2i = tiles[0] - side
				var score := 1 + (2 if at.call(back.x, back.y) in [".", "H", "<", ">", "^", "_", "@"] else 0)
				if score > best_score:
					best_score = score
					best = strip
			var fill := ch
			if best.is_empty():
				best = tiles.duplicate()  # no room to grow: the plot is a garden, its garage too
				fill = ";"
				for c in tiles:
					for d in DIRS:
						if at.call(c.x + d.x, c.y + d.y) == "G" and not best.has(c + d):
							best.append(c + d)
			for n in best:
				var row: String = out[n.y]
				out[n.y] = row.substr(0, n.x) + fill + row.substr(n.x + 1)
				seen[n] = true
	return out


func setup(seed_value: int, spread_multiplier: float) -> void:
	rng.seed = seed_value
	spread_mult = spread_multiplier
	h = map.size()
	w = (map[0] as String).length()
	var n := w * h
	mat.resize(n)
	bld.resize(n)
	fuel.resize(n)
	intensity.resize(n)
	ftype.resize(n)
	known.resize(n)
	ever_burned.resize(n)
	exposure.resize(n)
	cooled.resize(n)
	cooled.fill(0)
	# Building ids: each connected patch of one letter is a building (so letters can be
	# reused across the map). Apartment blocks first (by letter, then reading order),
	# then houses in reading order.
	var comp_of := {}  # Vector2i -> component index
	var comps: Array = []  # [{ch, house}]
	for y0 in h:
		for x0 in w:
			var ch0: String = (map[y0] as String)[x0]
			if ch0 in ".-',;:&HWS#G~+<>^_=@*%pk" or comp_of.has(Vector2i(x0, y0)):
				continue
			var k0 := comps.size()
			comps.append({"ch": ch0, "house": ch0 != ch0.to_upper() or ch0.is_valid_int(), "order": k0})
			var stack: Array[Vector2i] = [Vector2i(x0, y0)]
			comp_of[Vector2i(x0, y0)] = k0
			while not stack.is_empty():
				var c: Vector2i = stack.pop_back()
				for d in DIRS:
					var nb: Vector2i = c + d
					if nb.x >= 0 and nb.y >= 0 and nb.x < w and nb.y < h and not comp_of.has(nb) \
							and (map[nb.y] as String)[nb.x] == ch0:
						comp_of[nb] = k0
						stack.append(nb)
	var order := comps.duplicate()
	order.sort_custom(func(p, q):
		if p.house != q.house:
			return q.house
		if not p.house and p.ch != q.ch:
			return p.ch < q.ch
		return p.order < q.order)
	var comp_to_id := {}
	var seen_letter := {}
	for cp in order:
		comp_to_id[cp.order] = building_names.size()
		var nm: String = cp.ch
		seen_letter[nm] = int(seen_letter.get(nm, 0)) + 1
		if seen_letter[nm] > 1:
			nm += str(seen_letter[nm])
		building_names.append(nm)
		building_tiles.append([])
		building_is_house.append(cp.house)
	for y in h:
		var row: String = map[y]
		assert(row.length() == w, "map row %d has wrong length" % y)
		for x in w:
			var i := y * w + x
			var ch := row[x]
			bld[i] = -1
			intensity[i] = 0.0
			ftype[i] = D.Fire.NORMAL
			known[i] = 0
			ever_burned[i] = 0
			if ch == "S" or ch == "#":
				# Station lot: drivable like a road, but nothing burns there.
				mat[i] = D.Mat.ROAD
				station_tiles.append(Vector2i(x, y))
				station_set[Vector2i(x, y)] = true
				lot_set[Vector2i(x, y)] = true
				if ch == "#":
					expansion_set[Vector2i(x, y)] = true
			elif ch == "=":
				mat[i] = D.Mat.ROAD
				yard_set[Vector2i(x, y)] = true
				lot_set[Vector2i(x, y)] = true
			elif ch == "+":
				# Hospital lot: same as the station, but only ambulances use it.
				mat[i] = D.Mat.ROAD
				hospital_tiles.append(Vector2i(x, y))
				hospital_set[Vector2i(x, y)] = true
				lot_set[Vector2i(x, y)] = true
			elif ch == "." or ch == "H" or ONE_WAY_MARKS.has(ch):
				mat[i] = D.Mat.ROAD
			elif ch == "-":
				mat[i] = D.Mat.ROAD
				track_set[Vector2i(x, y)] = true
			elif ch == "@":
				mat[i] = D.Mat.ROAD
				circle_set[Vector2i(x, y)] = true
			elif ch == "%":
				mat[i] = D.Mat.ROAD
				park_set[Vector2i(x, y)] = true
			elif ch == "*":
				mat[i] = D.Mat.YARD
				island_set[Vector2i(x, y)] = true
			elif ch == "," or ch == ":" or ch == "&" or ch == "W" or ch == ";" or ch == "~" or ch == "p" or ch == "k" or ch == "'":
				mat[i] = D.Mat.YARD
				if ch == ";":
					garden_set[Vector2i(x, y)] = true
				elif ch == ":":
					field_set[Vector2i(x, y)] = true
				elif ch == "&":
					wood_set[Vector2i(x, y)] = true
				elif ch == "'":
					dirt_set[Vector2i(x, y)] = true
				elif ch == "p":
					green_set[Vector2i(x, y)] = true
				elif ch == "k":
					path_set[Vector2i(x, y)] = true
			elif ch == "G":
				mat[i] = D.Mat.BUILDING  # joined to its house below, once every house is known
				garage_set[Vector2i(x, y)] = true
			else:
				mat[i] = D.Mat.BUILDING
				var b: int = comp_to_id[comp_of[Vector2i(x, y)]]
				bld[i] = b
				(building_tiles[b] as Array).append(Vector2i(x, y))
			fuel[i] = 0.0 if ch == "S" or ch == "#" or ch == "+" or ch == "=" or ch == "%" or ch == "k" or ch == "'" else D.START_FUEL[mat[i]]
			if ch == "H" or ch == "W" or ch == "~":
				var k: int = D.Src.HYDRANT if ch == "H" else (D.Src.POND if ch == "W" else D.Src.LAKE)
				water_points.append({"cell": Vector2i(x, y), "kind": k})
				water_at[Vector2i(x, y)] = k
				if k == D.Src.LAKE:
					lake_set[Vector2i(x, y)] = true
				if k != D.Src.HYDRANT:
					fuel[i] = 0.0  # water doesn't burn
			# People on foot leave the town over any open tile at the map's edge.
			if mat[i] != D.Mat.BUILDING and not lot_set.has(Vector2i(x, y)) and not water_at.has(Vector2i(x, y)) \
					and (x == 0 or y == 0 or x == w - 1 or y == h - 1):
				exits.append(Vector2i(x, y))
				exit_set[Vector2i(x, y)] = true
	var track: Array = track_set.keys()
	while not track.is_empty():  # the turning circle at the end of a field path
		var t: Vector2i = track.pop_back()
		for d in DIRS:
			if circle_set.has(t + d) and not track_set.has(t + d):
				track_set[t + d] = true
				track.append(t + d)
	# Garages belong to the house next to them; the back half of a two-tile garage
	# belongs to the house of its front half.
	var left: Array = garage_set.keys()
	while not left.is_empty():
		var rest: Array = []
		for c: Vector2i in left:
			var joined := false
			for d in DIRS:
				var nb: Vector2i = c + d
				if in_bounds(nb) and bld[idx(nb)] >= 0:
					bld[idx(c)] = bld[idx(nb)]
					(building_tiles[bld[idx(nb)]] as Array).append(c)
					joined = true
					break
			if not joined:
				rest.append(c)
		assert(rest.size() < left.size(), "garage at %s touches no house" % [rest])
		left = rest
	# Names: apartment blocks keep their letter, houses get street numbers 1, 2, 3...
	var house_no := 0
	for k in building_names.size():
		if building_is_house[k]:
			house_no += 1
			building_names[k] = str(house_no)
	# Bays in build order, numbered left to right in the default view (the camera looks
	# north-east, so screen right is north): the station's own (S) from south to north,
	# then the expansion rows (#) growing on north from there.
	var own: Array[Vector2i] = []
	var more: Array[Vector2i] = []
	for c in station_tiles:
		if not station_set.has(c - Vector2i(1, 0)):
			if expansion_set.has(c):
				more.append(c)
			else:
				own.append(c)
	own.sort_custom(func(a, b): return a.y > b.y)
	more.sort_custom(func(a, b): return a.y > b.y)
	bay_backs.assign(own + more)
	for back in bay_backs:
		station_bays.append(_bay_park_tile(back))
	for k in range(own.size(), station_bays.size()):
		close_bay(k)
	for c in hospital_tiles:
		if not hospital_set.has(c - Vector2i(1, 0)):
			hospital_bays.append(_bay_park_tile(c, hospital_set))
	_setup_lanes()
	_setup_park_lots()
	# Hazards: shuffled every mission so they can't be memorised.
	var pool: Array[int] = []
	for k in building_names.size():
		pool.append(k % (3 if electric else 2))  # Fire.NORMAL, OIL (, ELECTRIC)
	for k in range(pool.size() - 1, 0, -1):
		var j := rng.randi_range(0, k)
		var tmp := pool[k]
		pool[k] = pool[j]
		pool[j] = tmp
	for k in building_names.size():
		building_hazard.append(pool[k])
		building_scouted.append(false)
		building_destroyed.append(false)


## Lanes per tile. A road is two tiles wide: two road rows (columns) side by side for at
## least MIN_LANE_RUN tiles make a stretch of road along X (Z); a tile on both is a
## junction. Keep right: westbound on the upper row, eastbound on the lower; southbound
## on the left column, northbound on the right. One-way streets are one lane wide (see
## _setup_one_ways).
func _setup_lanes() -> void:
	lane_x.resize(w * h)
	lane_y.resize(w * h)
	lane_x.fill(0)
	lane_y.fill(0)
	var claimed := PackedByteArray()
	claimed.resize(w * h)
	for y in h - 1:
		var x := 0
		while x < w:
			var x1 := x
			while x1 < w and claimed[y * w + x1] == 0 and _lane_ok(Vector2i(x1, y)) and _lane_ok(Vector2i(x1, y + 1)):
				x1 += 1
			if x1 - x >= MIN_LANE_RUN:
				for k in range(x, x1):
					lane_x[y * w + k] = -1
					lane_x[(y + 1) * w + k] = 1
					claimed[y * w + k] = 1
					claimed[(y + 1) * w + k] = 1
			x = maxi(x1, x + 1)
	claimed.fill(0)
	for x in w - 1:
		var y := 0
		while y < h:
			var y1 := y
			while y1 < h and claimed[y1 * w + x] == 0 and _lane_ok(Vector2i(x, y1)) and _lane_ok(Vector2i(x + 1, y1)):
				y1 += 1
			if y1 - y >= MIN_LANE_RUN:
				for k in range(y, y1):
					lane_y[k * w + x] = 1
					lane_y[k * w + x + 1] = -1
					claimed[k * w + x] = 1
					claimed[k * w + x + 1] = 1
			y = maxi(y1, y + 1)
	_setup_one_ways()
	_setup_circles()


## A street tile that can be part of a two-lane road (turning circles have their own flow).
func _lane_ok(c: Vector2i) -> bool:
	return is_street(c) and not circle_set.has(c)


## Turning circles: each patch of '@' tiles round its island. Keep right: the island is on
## the driver's left, so along the top edge traffic runs west, down the left edge south,
## along the bottom east and up the right edge north (a corner takes the way out of it).
## Every tile is one-way (round only), so cars, and fire service vehicles without
## beacons, drive all the way round to turn.
func _setup_circles() -> void:
	circles.clear()
	var seen := {}
	for c0 in circle_set:
		if seen.has(c0):
			continue
		var tiles: Array[Vector2i] = []
		var q: Array[Vector2i] = [c0]
		seen[c0] = true
		var lo: Vector2i = c0
		var hi: Vector2i = c0
		while not q.is_empty():
			var t: Vector2i = q.pop_back()
			tiles.append(t)
			lo = Vector2i(mini(lo.x, t.x), mini(lo.y, t.y))
			hi = Vector2i(maxi(hi.x, t.x), maxi(hi.y, t.y))
			for d in DIRS:
				var n: Vector2i = t + d
				if circle_set.has(n) and not seen.has(n):
					seen[n] = true
					q.append(n)
		var island: Array[Vector2i] = []
		for y in range(lo.y, hi.y + 1):
			for x in range(lo.x, hi.x + 1):
				if island_set.has(Vector2i(x, y)):
					island.append(Vector2i(x, y))
		for t in tiles:
			var d := Vector2i.ZERO
			if t.y == lo.y:
				d = Vector2i(0, 1) if t.x == lo.x else Vector2i(-1, 0)
			elif t.x == lo.x:
				d = Vector2i(1, 0) if t.y == hi.y else Vector2i(0, 1)
			elif t.y == hi.y:
				d = Vector2i(0, -1) if t.x == hi.x else Vector2i(1, 0)
			else:
				d = Vector2i(-1, 0) if t.y == lo.y else Vector2i(0, -1)
			one_way[t] = d
			if d.x != 0:
				lane_x[idx(t)] = d.x
			else:
				lane_y[idx(t)] = d.y
		# The street leading in: the road tiles touching the circle from outside.
		var mouth: Array[Vector2i] = []
		var into := Vector2i.ZERO
		var ways := {}
		for t in tiles:
			for d in DIRS:
				var n: Vector2i = t - d
				if is_street(n) and not circle_set.has(n):
					mouth.append(n)
					into = d
					ways[d] = true
		# Streets from more than one side: a roundabout, nothing is a dead end.
		var roundabout := ways.size() > 1
		if roundabout:
			into = Vector2i.ZERO
		else:
			for m in mouth:  # back along the street to its junction
				var t: Vector2i = m
				while is_street(t) and not circle_set.has(t) and not is_junction(t):
					dead_end_set[t] = true
					t -= into
		circles.append({"tiles": tiles, "island": island, "mouth": mouth, "dir": into, "roundabout": roundabout})


## Parking lots: each patch of '%' tiles, a full rectangle 3 deep from a two-lane road
## along its whole front. The mouth is the middle of the front row, where the lane in
## front runs with the lot on its right (cars turn in and out keeping right). A patch
## that doesn't fit (no such road, or a one-way street in front) turns to grass.
func _setup_park_lots() -> void:
	park_lots.clear()
	spot_front.clear()
	apron_of.clear()
	park_lot_of.clear()
	var seen := {}
	var keys := park_set.keys()
	keys.sort_custom(func(a, b): return a.y < b.y or (a.y == b.y and a.x < b.x))
	for c0: Vector2i in keys:
		if seen.has(c0):
			continue
		var tiles: Array[Vector2i] = []
		var q: Array[Vector2i] = [c0]
		seen[c0] = true
		var lo := c0
		var hi := c0
		while not q.is_empty():
			var t: Vector2i = q.pop_back()
			tiles.append(t)
			lo = Vector2i(mini(lo.x, t.x), mini(lo.y, t.y))
			hi = Vector2i(maxi(hi.x, t.x), maxi(hi.y, t.y))
			for d in DIRS:
				var n: Vector2i = t + d
				if park_set.has(n) and not seen.has(n):
					seen[n] = true
					q.append(n)
		var lot := _fit_lot(tiles, lo, hi)
		if lot.is_empty():
			for t in tiles:  # no road to open onto: plain grass
				park_set.erase(t)
				mat[idx(t)] = D.Mat.YARD
				fuel[idx(t)] = D.START_FUEL[D.Mat.YARD]
			continue
		var k := park_lots.size()
		park_lots.append(lot)
		for t in tiles:
			park_lot_of[t] = k
		for s: Vector2i in lot.spots:
			spot_front[s] = s + lot.out
			apron_of[s + lot.out] = s


## The layout of the lot on `tiles` (bounding box lo..hi), or {} if it fits no road.
func _fit_lot(tiles: Array[Vector2i], lo: Vector2i, hi: Vector2i) -> Dictionary:
	var size := hi - lo + Vector2i.ONE
	if tiles.size() != size.x * size.y:
		return {}
	for d in DIRS:
		var depth: int = size.y if d.y != 0 else size.x
		if depth != 3:
			continue
		# The row (or column) along the road, in order.
		var along := Vector2i(absi(d.y), absi(d.x))
		var t := Vector2i(lo.x, lo.y)
		if d.x > 0:
			t.x = hi.x
		if d.y > 0:
			t.y = hi.y
		var front: Array[Vector2i] = []
		while t.x <= hi.x and t.y <= hi.y:
			front.append(t)
			t += along
		if front.size() < 3 or not front.all(func(f): return is_street(f + d)):
			continue
		# The mouth: the middle of the front first, then outwards.
		var order: Array[int] = []
		var mid := front.size() / 2
		for k in front.size() * 2:
			var j: int = mid + ((k + 1) / 2) * (1 if k % 2 == 1 else -1)
			if j >= 0 and j < front.size() and not order.has(j):
				order.append(j)
		for j in order:
			var m: Vector2i = front[j]
			var r: Vector2i = m + d
			var ld := lane_dir(r)
			if is_junction(r) or one_way.has(r) or circle_set.has(r) or ld == Vector2i.ZERO \
					or Vector2i(-ld.y, ld.x) != -d:
				continue
			var aisle: Array[Vector2i] = []
			var spots: Array[Vector2i] = []
			for f in front:
				aisle.append(f)
				spots.append(f - d * 2)
			return {"tiles": tiles, "spots": spots, "aisle": aisle, "mouth": m, "road": r, "out": d}
	return {}


## May a vehicle drive straight from c to n as far as parking lots go? A lot is entered
## and left only through its mouth (from and to the lane in front of it), a spot only
## from its own apron, and an apron only from the aisle tile in front of it or its spot
## (nobody cuts across the parked cars).
func park_step_ok(c: Vector2i, n: Vector2i) -> bool:
	var cp := park_set.has(c)
	var np := park_set.has(n)
	if not cp and not np:
		return true
	if cp and np:
		if spot_front.has(n):
			return spot_front[n] == c
		if spot_front.has(c):
			return spot_front[c] == n
		var out: Vector2i = park_lots[park_lot_of[c]].out
		if apron_of.has(n):
			return c == n + out
		if apron_of.has(c):
			return n == c + out
		return true  # along the aisle (the mouth is part of it)
	var p: Vector2i = c if cp else n
	var o: Vector2i = n if cp else c
	var lot: Dictionary = park_lots[park_lot_of[p]]
	return p == lot.mouth and o == lot.road


## The parking lot at tile c (its park_lots entry), or {}.
func lot_at(c: Vector2i) -> Dictionary:
	return park_lots[park_lot_of[c]] if park_lot_of.has(c) else {}


## Tiles to drive through a lot, after `from`: from its road tile into spot `to` (mouth,
## along the aisle, over the apron into the spot), or from spot `from` out to the road tile `to`.
func lot_route(lot: Dictionary, from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	var inward: bool = from == lot.road
	var spot: Vector2i = to if inward else from
	var apron: Vector2i = spot_front[spot]
	var a: Vector2i = apron + lot.out  # the aisle tile in front of the apron
	var t: Vector2i = lot.mouth
	var walk: Array[Vector2i] = [t]
	var step := Vector2i(signi(a.x - t.x), signi(a.y - t.y))
	while t != a:
		t += step
		walk.append(t)
	walk.append(apron)
	if inward:
		walk.append(spot)
		return walk
	walk.reverse()
	walk.append(lot.road)
	return walk


## The ring tile whose traffic drives on into ring tile t (one tile back round the circle).
func ring_upstream(t: Vector2i) -> Vector2i:
	for d in DIRS:
		var u: Vector2i = t - d
		if circle_set.has(u) and one_way.get(u, Vector2i.ZERO) == d:
			return u
	return Vector2i(-1, -1)


## One-way streets: a road one tile (one lane) wide between two junctions, with a
## one-way mark on it. Its lane runs the mark's way, and on through the road it meets at
## each end (those tiles become its junctions).
func _setup_one_ways() -> void:
	one_way.clear()
	one_ways.clear()
	for i in w * h:
		var c := cell_of(i)
		if one_way.has(c) or not ONE_WAY_MARKS.has((map[c.y] as String)[c.x]):
			continue
		var d: Vector2i = ONE_WAY_MARKS[(map[c.y] as String)[c.x]]
		var tiles: Array[Vector2i] = [c]
		var ends: Array[Vector2i] = []
		for s in [-1, 1]:
			var t: Vector2i = c + d * s
			while is_street(t) and lane_x[idx(t)] == 0 and lane_y[idx(t)] == 0:
				tiles.append(t)
				t += d * s
			ends.append(t)
		for k in 2:  # on into the crossing road at each end
			var t: Vector2i = ends[k]
			var step: Vector2i = d * (-1 if k == 0 else 1)
			while is_street(t) and (lane_y[idx(t)] if d.x != 0 else lane_x[idx(t)]) != 0 \
					and (lane_x[idx(t)] if d.x != 0 else lane_y[idx(t)]) == 0:
				if d.x != 0:
					lane_x[idx(t)] = d.x
				else:
					lane_y[idx(t)] = d.y
				t += step
		for t in tiles:
			one_way[t] = d
			if d.x != 0:
				lane_x[idx(t)] = d.x
			else:
				lane_y[idx(t)] = d.y
		one_ways.append({"tiles": tiles, "dir": d})


## Lane directions on tile c: along X (+1 east, -1 west, 0 none) and along Z.
func lane_h(c: Vector2i) -> int:
	return lane_x[idx(c)] if in_bounds(c) else 0


func lane_v(c: Vector2i) -> int:
	return lane_y[idx(c)] if in_bounds(c) else 0


## Where two roads cross (a lane both ways).
func is_junction(c: Vector2i) -> bool:
	return in_bounds(c) and lane_x[idx(c)] != 0 and lane_y[idx(c)] != 0


## The way the lane on road tile c runs (a junction: along X).
func lane_dir(c: Vector2i) -> Vector2i:
	if lane_h(c) != 0:
		return Vector2i(lane_h(c), 0)
	return Vector2i(0, lane_v(c))


## Stepping into road tile n in direction `dir` goes against its lane.
func wrong_lane(n: Vector2i, dir: Vector2i) -> bool:
	if dir.x != 0:
		return lane_h(n) != 0 and lane_h(n) != dir.x
	return lane_v(n) != 0 and lane_v(n) != dir.y


## Driving from c to n goes the wrong way down a one-way street (or out of its wrong end).
func against_one_way(c: Vector2i, n: Vector2i) -> bool:
	var d := n - c
	return (one_way.has(n) and d == -(one_way[n] as Vector2i)) or (one_way.has(c) and d == -(one_way[c] as Vector2i))


## Stepping sideways from lane tile c into the other lane of the same road, between
## junctions (a U-turn across the centre line).
func crosses_centre(c: Vector2i, n: Vector2i) -> bool:
	if not is_street(c) or not is_street(n) or is_junction(c) or is_junction(n):
		return false
	if n.x != c.x:
		return lane_v(c) != 0 and lane_v(n) != 0 and lane_v(c) != lane_v(n)
	return lane_h(c) != 0 and lane_h(n) != 0 and lane_h(c) != lane_h(n)


## May a unit move straight from tile c to neighbouring tile n? Into and out of the
## fire station (or hospital) only through the garage doors, and each bay is its
## own lane (no driving through the wall between the bays).
func step_ok(c: Vector2i, n: Vector2i) -> bool:
	if closed_set.has(n) or (not fences.is_empty() and fences.has([c, n])):
		return false
	var cs := lot_set.has(c)
	var ns := lot_set.has(n)
	if cs and ns:
		var d := n - c
		return d == STATION_DOOR or d == -STATION_DOOR
	if cs:
		return n - c == STATION_DOOR
	if ns:
		return c - n == STATION_DOOR
	return true


## Tile c is closed to someone passing through: any closed tile to a vehicle, all but those in foot_set to
## people on foot.
func closed_to(c: Vector2i, on_foot: bool) -> bool:
	return blocked_set.has(c) and not (on_foot and foot_set.has(c))


## Where a vehicle parks in the bay whose lot starts at back tile `back`: the second
## tile from the door (the back tile on a lot only 1-2 tiles deep). Its body sits
## D.BAY_PULL_FORWARD ahead of that tile's centre, nose just behind the door.
func _bay_park_tile(back: Vector2i, lot: Dictionary = station_set) -> Vector2i:
	var c := back
	while lot.has(c + STATION_DOOR * 2):
		c += STATION_DOOR
	return c


## Every lot tile of station bay k, back to front (west to east).
func bay_lot(k: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var c: Vector2i = bay_backs[k]
	while station_set.has(c):
		out.append(c)
		c += STATION_DOOR
	return out


## Tiles of station bay k a vehicle drives over, from its parking tile to the door
## (the lot behind the parking tile is under the vehicle's tail).
func bay_tiles(k: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var c: Vector2i = station_bays[k]
	while station_set.has(c):
		out.append(c)
		c += STATION_DOOR
	return out


## Tile in front of bay k's door, where vehicles line up to back in: the practice
## yard tile at the door (or the road, where the station has no yard).
func bay_apron(k: int) -> Vector2i:
	var t := bay_tiles(k)
	return t[t.size() - 1] + STATION_DOOR


## The road tile in front of bay k's yard (the apron itself where the station has no yard).
func bay_mouth(k: int) -> Vector2i:
	var c := bay_apron(k)
	while yard_set.has(c):
		c += STATION_DOOR
	return c


## The tile across the road from bay k's mouth (the opposite lane): a vehicle coming home
## turns into it, so it stands nose away from the station with its tail to the door,
## then backs straight in. (-1, -1) where there is no road there.
func bay_turn(k: int) -> Vector2i:
	var m := bay_mouth(k)
	var t := m + STATION_DOOR
	return t if in_bounds(t) and is_street(m) and is_street(t) else Vector2i(-1, -1)


## Practice-yard tiles in front of bay k, door to road (empty without a yard).
func bay_yard(k: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var c := bay_apron(k)
	while yard_set.has(c):
		out.append(c)
		c += STATION_DOOR
	return out


func close_bay(k: int) -> void:
	for c in bay_lot(k):
		closed_set[c] = true


func open_bay(k: int) -> void:
	for c in bay_lot(k):
		closed_set.erase(c)


# ---------------------------------------------------------------- sidewalks

## The farm's buildings: {building id: "barn" (the biggest), "stable" or "farmhouse" (the smallest)}:
## the houses that stand round the end of a field path.
const FARM_REACH := 3  # tiles from the path


func farm_buildings() -> Dictionary:
	var found := {}
	for c: Vector2i in track_set:
		if not circle_set.has(c):
			continue
		for y in range(-FARM_REACH, FARM_REACH + 1):
			for x in range(-FARM_REACH, FARM_REACH + 1):
				var n := c + Vector2i(x, y)
				if in_bounds(n) and bld[idx(n)] >= 0 and building_is_house[bld[idx(n)]]:
					found[bld[idx(n)]] = true
	var by_size: Array = found.keys()
	by_size.sort_custom(func(a: int, b: int) -> bool: return building_tiles[a].size() > building_tiles[b].size())
	var out := {}
	for k in by_size.size():
		out[by_size[k]] = "barn" if k == 0 else ("farmhouse" if k == by_size.size() - 1 else "stable")
	return out


## The middle of the town (in tiles): the average of its street tiles, or the middle of the map
## where the town fills it (the two then lie within MID_SLACK).
const MID_SLACK := 3.0


func middle() -> Vector2:
	var sum := Vector2.ZERO
	var n := 0
	for i in mat.size():
		if is_street(cell_of(i)):
			sum += Vector2(cell_of(i))
			n += 1
	var mid := Vector2(w - 1, h - 1) * 0.5
	return mid if n == 0 or mid.distance_to(sum / n) < MID_SLACK else sum / n


## Road tile (lots excluded: the station and hospital aprons count as their own).
func is_street(c: Vector2i) -> bool:
	return in_bounds(c) and mat[idx(c)] == D.Mat.ROAD and not lot_set.has(c) and not park_set.has(c)


## Sidewalk sides of tile c: DIRS indices of the roads it fronts. Every yard or
## building tile next to a road gets a 1 m paved strip along that edge (lots don't:
## their aprons are driveways). Lakes and turning-circle islands don't either.
func walk_sides(c: Vector2i) -> Array[int]:
	var out: Array[int] = []
	if not in_bounds(c) or is_street(c) or mat[idx(c)] == D.Mat.ROAD or lot_set.has(c) or lake_set.has(c) \
			or island_set.has(c):
		return out
	for k in DIRS.size():
		if is_street(c + DIRS[k]) and not track_set.has(c + DIRS[k]):
			out.append(k)
	return out


## Zebra crossing on road tile c: 1 on a road running along X, 2 along Z, 0 none.
## Crossings sit on the road tiles that lead into a junction.
func crossing(c: Vector2i) -> int:
	if not is_street(c) or is_junction(c):
		return 0
	if lane_h(c) != 0:
		for d in [Vector2i(1, 0), Vector2i(-1, 0)]:
			if is_junction(c + d):
				return 1
	elif lane_v(c) != 0:
		for d in [Vector2i(0, 1), Vector2i(0, -1)]:
			if is_junction(c + d):
				return 2
	return 0


func idx(c: Vector2i) -> int:
	return c.y * w + c.x


func cell_of(i: int) -> Vector2i:
	return Vector2i(i % w, i / w)


func in_bounds(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < w and c.y < h


func heat(c: Vector2i) -> float:
	return intensity[idx(c)] if in_bounds(c) else 0.0


func is_burning(c: Vector2i) -> bool:
	return in_bounds(c) and intensity[idx(c)] > 0.0


## Ids of the buildings with at least one burning tile (id -> true).
func burning_buildings() -> Dictionary:
	var out := {}
	for i in intensity.size():
		if intensity[i] > 0.0 and bld[i] >= 0:
			out[bld[i]] = true
	return out


var _burning := PackedInt32Array()  # burning_tiles() as last asked, plus what lit since


## The indices of all burning tiles, in rising order. Costs next to nothing on a map of any size: the tiles
## known to burn are checked again, and only if their number is not that of all burning tiles
## (a counting run inside the engine) is the whole map searched.
func burning_tiles() -> PackedInt32Array:
	var live := PackedInt32Array()
	for i in _burning:
		if i < intensity.size() and intensity[i] > 0.0:
			live.append(i)
	if live.size() != burning_count():
		live.clear()
		for i in intensity.size():
			if intensity[i] > 0.0:
				live.append(i)
	_burning = live
	return live.duplicate()  # a copy: tiles may light while the caller walks the list


func burning_count() -> int:
	return intensity.size() - intensity.count(0.0)


## Number of separate fire sites: burning buildings, plus loose fire outside buildings.
## (A burning parked car or bin is a call of its own: main.gd counts those.)
func fire_sites() -> int:
	var seen := {}
	var outside := false
	for i in burning_tiles():
		if bld[i] >= 0:
			seen[bld[i]] = true
		elif not car_fire_set.has(cell_of(i)) and not bin_fire_set.has(cell_of(i)):
			outside = true
	return seen.size() + (1 if outside else 0)


func can_burn(c: Vector2i, type: int) -> bool:
	if not in_bounds(c):
		return false
	var i := idx(c)
	if intensity[i] > 0.0 or fuel[i] <= 0.0:
		return false
	if mat[i] == D.Mat.ROAD:
		if park_set.has(c):
			return car_fire_set.has(c)  # paving: only a car on it burns
		return type == D.Fire.OIL or spill_set.has(c)
	return true


## Ignite a tile. Building tiles burn with their own hidden hazard type unless
## force_type is set (burning oil splashed onto something).
func ignite(c: Vector2i, type: int, start: float, source_known := false, force_type := false, ignore_cap := false) -> bool:
	var probe := type if type >= 0 else D.Fire.NORMAL
	if not can_burn(c, probe):
		return false
	if not ignore_cap and burning_count() >= max_burning:
		return false
	var i := idx(c)
	var t := probe
	var b := bld[i]
	if b >= 0 and not force_type:
		t = building_hazard[b]
	if spill_set.has(c):
		t = D.Fire.OIL  # spilt fuel burns as oil whatever lit it
	ftype[i] = t
	intensity[i] = clampf(start, 0.05, 1.0)
	if not _burning.has(i):
		_burning.append(i)
		_burning.sort()
	ever_burned[i] = 1
	known[i] = 1  # fire type is read from the visuals (sparks / black smoke)
	return true


func spread_factor(n: Vector2i, type: int) -> float:
	if not can_burn(n, type):
		return 0.0
	var m := mat[idx(n)]
	var f: float = D.FLAMMABILITY[m]
	if spill_set.has(n):
		return D.SPILL_SPREAD
	if car_fire_set.has(n) or bin_fire_set.has(n):
		return 0.0  # a parked car or a bin lights only by itself (a new call), never from next door
	if m == D.Mat.ROAD:
		f = D.OIL_ROAD_SPREAD
	elif lawn_set.has(n):
		f = D.FIELD_SPREAD if field_set.has(n) else D.GRASS_SPREAD
	elif hay_set.has(n):
		f = f * D.HAY_SPREAD if m == D.Mat.BUILDING else D.HAY_BALE_SPREAD
	return f * D.TYPE_SPREAD[type]


## Burnt grass tile c grows back: full fuel, no scorch, nothing left of the fire.
func regrow(c: Vector2i) -> void:
	var i := idx(c)
	if mat[i] != D.Mat.YARD or intensity[i] > 0.0:
		return
	fuel[i] = D.START_FUEL[D.Mat.YARD]
	ever_burned[i] = 0
	exposure[i] = 0.0


## One simulation step. Returns what changed so the view can react.
func tick() -> Dictionary:
	var ignited: Array[Vector2i] = []
	var burnt: Array[Vector2i] = []
	var destroyed: Array[int] = []
	var burning := burning_tiles()
	var wet_growth := lerpf(1.0, D.RAIN_GROWTH, rain)
	var wet_spread := lerpf(1.0, D.RAIN_SPREAD, rain)
	var wet_ember := lerpf(1.0, D.RAIN_EMBER, rain)
	for i in burning:
		if intensity[i] <= 0.0:
			continue
		var c := cell_of(i)
		var t := ftype[i]
		var lawn := lawn_set.has(c)
		var hay := hay_set.has(c)
		if cooled[i] == 0:
			intensity[i] = minf(1.0, intensity[i] + D.GROWTH * D.TYPE_GROWTH[t] * (D.GRASS_GROWTH if lawn else (D.HAY_GROWTH if hay else 1.0)) * wet_growth)
		if pinned.has(c):
			continue  # never burns down and never spreads
		if contained:
			continue
		fuel[i] -= D.BURN_RATE * intensity[i] * (D.GRASS_BURN if lawn else 1.0)
		if fuel[i] <= 0.0:
			fuel[i] = 0.0
			intensity[i] = 0.0
			spill_set.erase(c)  # burnt off
			burnt.append(c)
			continue
		if bin_fire_set.has(c):
			continue  # a burning bin lights its house itself (bin_fire.gd), nothing else
		var give := D.HAY_BALE_HEAT if hay and mat[i] == D.Mat.YARD else 1.0
		# Spread is a steady heat build-up, not a dice roll, so its pace is predictable.
		for d in DIRS:
			var n: Vector2i = c + d
			var heat_in: float = give * D.SPREAD_BASE * intensity[i] * spread_factor(n, t) * spread_mult * wet_spread
			if heat_in <= 0.0:
				continue
			var j := idx(n)
			exposure[j] += heat_in * rng.randf_range(0.7, 1.3)
			if exposure[j] >= 1.0:
				exposure[j] = 0.0
				# (a lawn is small and burns out fast: its grass is not held to the cap)
				if ignite(n, t, 0.2, known[i] == 1, false, lawn_set.has(n)):
					ignited.append(n)
		if mat[i] == D.Mat.BUILDING and intensity[i] > 0.85 and rng.randf() < D.EMBER_CHANCE * (D.HAY_EMBER if hay else 1.0) * spread_mult * wet_ember:
			var e := c + Vector2i(rng.randi_range(-2, 2), rng.randi_range(-2, 2))
			for k in D.HAY_EMBER_TRIES if hay else 0:  # burning hay flies: to the next building if one is near
				if in_bounds(e) and bld[idx(e)] >= 0 and bld[idx(e)] != bld[i]:
					break
				e = c + Vector2i(rng.randi_range(-2, 2), rng.randi_range(-2, 2))
			# (the barn alone fills the cap: its ember may still light a building that isn't burning yet)
			var next_house: bool = hay and in_bounds(e) and bld[idx(e)] >= 0 and bld[idx(e)] != bld[i] \
				and not (building_tiles[bld[idx(e)]] as Array).any(is_burning)
			if ignite(e, t, 0.15, false, false, next_house):
				ignited.append(e)
	for j in exposure.size():
		exposure[j] *= D.EXPOSURE_DECAY
	for b in building_names.size():
		if building_destroyed[b]:
			continue
		var gone := 0
		var tiles: Array = building_tiles[b]
		for c in tiles:
			if fuel[idx(c)] <= 0.0:
				gone += 1
		if gone * 2 >= tiles.size():
			building_destroyed[b] = true
			destroyed.append(b)
	cooled.fill(0)  # streams mark it again until the next tick
	return {"ignited": ignited, "burnt": burnt, "destroyed": destroyed}


## Hit a tile with an extinguishing agent. The wrong agent makes it worse.
func apply_agent(c: Vector2i, agent: int, amount: float) -> Dictionary:
	var res := {"hit": false, "extinguished": false, "worse": false, "spread": [] as Array[Vector2i],
		"spill_cleared": false}
	if not is_burning(c):
		if agent == D.Agent.FOAM and spill_set.has(c):  # blanket the spill before it lights
			res.hit = true
			spill_set[c] = float(spill_set[c]) - amount
			if float(spill_set[c]) <= 0.0:
				spill_set.erase(c)
				res.spill_cleared = true
		return res
	var i := idx(c)
	res.hit = true
	var t := ftype[i]
	var eff: float = D.EFFECT[agent][t]
	if eff < 0.0 and _structure_fire(c):
		cooled[i] = 1
		for d in DIRS:
			var n: Vector2i = c + d
			if in_bounds(n):
				cooled[idx(n)] = 1
		amount *= 1.0 / ((D.ENGINE_FLOW + D.HANDLINE_FLOW) * D.KNOCKDOWN_TILE_TIME)
		if _last_tile(c):
			amount *= D.KNOCKDOWN_TILE_TIME / D.LAST_TILE_TIME
	intensity[i] = clampf(intensity[i] + eff * amount, 0.0, 1.0)
	if pinned.has(c):
		intensity[i] = maxf(intensity[i], PIN_FLOOR)  # knocked back, never out
	if eff > 0.0:
		res.worse = true
		if not pinned.has(c) and not contained and agent == D.Agent.WATER and t == D.Fire.OIL and rng.randf() < D.WATER_OIL_SPLASH_PER_POWER * amount:
			var dirs := DIRS.duplicate()
			dirs.shuffle()
			for d in dirs:
				var n: Vector2i = c + d
				if ignite(n, D.Fire.OIL, 0.4, known[i] == 1, true):
					(res.spread as Array).append(n)
					break
	if intensity[i] <= 0.001:
		intensity[i] = 0.0
		res.extinguished = true
		if agent == D.Agent.FOAM and spill_set.has(c):
			spill_set.erase(c)  # foam knocked it down and covers what is left
			res.spill_cleared = true
	return res


## A fire on a building or yard tile (D.KNOCKDOWN_TILE_TIME pace), not a car, bin or grass fire.
func _structure_fire(c: Vector2i) -> bool:
	return not car_fire_set.has(c) and not bin_fire_set.has(c) and not lawn_set.has(c)


## True if no other building or yard tile burns within D.LAST_TILE_RADIUS tiles of c.
func _last_tile(c: Vector2i) -> bool:
	var r := D.LAST_TILE_RADIUS
	for y in range(c.y - r, c.y + r + 1):
		for x in range(c.x - r, c.x + r + 1):
			var n := Vector2i(x, y)
			if n != c and in_bounds(n) and intensity[idx(n)] > 0.0 and _structure_fire(n):
				return false
	return true


## True if this agent knocks down the fire on tile c (false if it would make it worse).
## An unlit fuel spill only takes foam.
func agent_helps(c: Vector2i, agent: int) -> bool:
	if not is_burning(c) and spill_set.has(c):
		return agent == D.Agent.FOAM
	return D.EFFECT[agent][ftype[idx(c)]] < 0.0


## Something to spray at on tile c: a fire, or a fuel spill (for foam).
func is_target(c: Vector2i) -> bool:
	return is_burning(c) or spill_set.has(c)


## Hottest burning tile within radius (tie-break: closest).
## With agent >= 0, only fires that agent knocks down (never ones it makes worse).
## `first`: the fire the player picked; it goes before any other while it burns within radius.
func find_target(center: Vector2i, radius: float, agent := -1, first := Vector2i(-1, -1)) -> Vector2i:
	if in_bounds(first) and is_burning(first) and Vector2(first - center).length() <= radius \
			and (agent < 0 or agent_helps(first, agent)):
		return first
	var best := Vector2i(-1, -1)
	var best_score := -1.0
	var r := int(ceil(radius))
	for y in range(center.y - r, center.y + r + 1):
		for x in range(center.x - r, center.x + r + 1):
			var n := Vector2i(x, y)
			if not in_bounds(n):
				continue
			var v := intensity[idx(n)]
			var spill := false
			if v <= 0.0:
				if agent == D.Agent.FOAM and spill_set.has(n):
					spill = true  # unlit spill: foam it once no fire needs the foam more
				else:
					continue
			elif agent >= 0 and D.EFFECT[agent][ftype[idx(n)]] >= 0.0:
				continue
			var dist := Vector2(n - center).length()
			if dist > radius:
				continue
			var score := v * 10.0 - dist
			if lawn_set.has(n):
				# Burning grass: the front first (the most grass left), not the black middle burning out.
				score = 10.0 * fuel[idx(n)] / D.START_FUEL[D.Mat.YARD] - dist
			if spill:
				score = -1.0 + 0.001 / (1.0 + dist)  # after any fire, nearest spill first
			if score > best_score:
				best_score = score
				best = n
	return best


## Something to put out within radius, whatever agent it takes: a fire (see find_target), else spilt fuel.
func find_any_target(center: Vector2i, radius: float, first := Vector2i(-1, -1)) -> Vector2i:
	var fire := find_target(center, radius, -1, first)
	return fire if fire.x >= 0 else find_target(center, radius, D.Agent.FOAM)


## The goals fewest tiles away from `from` (several when equally near), counted along bfs_path's
## ways and at most `reach` tiles; {} if there is none. One search for all goals.
func nearest_goals(from: Vector2i, goals: Dictionary, passable: Callable, reach: int) -> Dictionary:
	var near := {}
	if goals.has(from):
		near[from] = goals[from]
		return near
	var seen := {from: true}
	var ring: Array[Vector2i] = [from]
	for k in reach:
		var next: Array[Vector2i] = []
		for c in ring:
			for d in DIRS:
				var n: Vector2i = c + d
				if not in_bounds(n) or seen.has(n) or not step_ok(c, n):
					continue
				if goals.has(n):
					near[n] = goals[n]
				elif lake_set.has(n) or closed_to(n, true) or not passable.call(n):
					continue
				seen[n] = true
				next.append(n)
		if not near.is_empty():
			return near
		ring = next
	return near


## Breadth-first path. Returns [from, ..., goal] or [] when unreachable.
## Goal tiles are always enterable; other tiles must pass `passable`.
## Cheapest path from `from` to any goal tile, where stepping onto tile n costs cost.call(n)
## (a small positive int). Same rules as bfs_path otherwise. Empty if there is none.
func cheap_path(from: Vector2i, goals: Dictionary, passable: Callable, cost: Callable) -> Array[Vector2i]:
	var path: Array[Vector2i] = []
	if goals.has(from):
		path.append(from)
		return path
	var best := {from: 0}
	var prev := {from: from}
	var buckets: Array = [[from]]  # buckets[d] = tiles reached at total cost d
	var d := 0
	while d < buckets.size():
		var bucket: Array = buckets[d]
		var i := 0
		while i < bucket.size():
			var c: Vector2i = bucket[i]
			i += 1
			if best[c] != d:
				continue  # reached more cheaply since
			if goals.has(c):
				var cur := c
				while cur != from:
					path.push_front(cur)
					cur = prev[cur]
				path.push_front(from)
				return path
			for dir in DIRS:
				var n: Vector2i = c + dir
				if not in_bounds(n) or not step_ok(c, n):
					continue
				if not goals.has(n) and (lake_set.has(n) or blocked_set.has(n) or not passable.call(n)):
					continue
				var nd: int = d + maxi(1, int(cost.call(n)))
				if best.has(n) and best[n] <= nd:
					continue
				best[n] = nd
				prev[n] = c
				while buckets.size() <= nd:
					buckets.append([])
				buckets[nd].append(n)
		d += 1
	return path


## Shortest walk from `from` to any tile in `goals` over tiles `passable` accepts. `edge`
## (optional, (c, n) -> bool) may forbid single steps, e.g. through a wall instead of a door.
## on_foot false: for a vehicle, which may not cross the closed tiles in foot_set.
func bfs_path(from: Vector2i, goals: Dictionary, passable: Callable, edge := Callable(), on_foot := true) -> Array[Vector2i]:
	var path: Array[Vector2i] = []
	if goals.has(from):
		path.append(from)
		return path
	var prev := {from: from}
	var q: Array[Vector2i] = [from]
	var head := 0
	while head < q.size():
		var c := q[head]
		head += 1
		for d in DIRS:
			var n: Vector2i = c + d
			if not in_bounds(n) or prev.has(n) or not step_ok(c, n) or (edge.is_valid() and not edge.call(c, n)):
				continue
			if goals.has(n):
				prev[n] = c
				var cur := n
				while cur != from:
					path.push_front(cur)
					cur = prev[cur]
				path.push_front(from)
				return path
			if lake_set.has(n) or closed_to(n, on_foot) or not passable.call(n):
				continue
			prev[n] = c
			q.append(n)
	return path


## Cheapest driving route (Dijkstra, bucket queue). Same contract as bfs_path,
## but a yard tile costs D.YARD_DRIVE_COST and a road tile 1, so vehicles keep
## to the roads and only cross grass when there is no reasonable road route.
## On the road they keep right: a step against the lane costs D.WRONG_LANE_COST more.
## With obey_one_way (ambient cars, fire service vehicles without beacons) a one-way
## street is never driven the wrong way, and nobody U-turns on a dead-end street: they
## turn round its circle. With keep_lanes (ambient cars) nobody drives up the wrong
## lane or steps sideways across the centre line between junctions either: a car
## never stands across the road turning in the middle of a block (it turns round at
## a junction, or round the block), and turning back at a junction costs
## D.U_TURN_COST, so it drives round the block unless that is much longer. For this the
## search state is the tile plus the last two step directions.
## With `passing` (e.g. a way past a vehicle standing in the road) the length counts and the lane hardly
## does (D.PASS_TILE_COST), and the oncoming lane of a dead-end street is open for it too.
func road_path(from: Vector2i, goals: Dictionary, passable: Callable, obey_one_way := false, keep_lanes := false, passing := false) -> Array[Vector2i]:
	var path: Array[Vector2i] = []
	if goals.has(from):
		path.append(from)
		return path
	# State key: tile index * HEADS + the last two step directions (DIRS index, NO_DIR
	# when there is none yet). Without keep_lanes the directions are not tracked.
	const NO_DIR := 4
	const HEADS := 25
	var tile_cost: int = D.PASS_TILE_COST if passing else 1
	var lane_cost: int = 1 if passing else D.WRONG_LANE_COST
	var start: int = idx(from) * HEADS + NO_DIR * 5 + NO_DIR
	var dist := {start: 0}
	var prev := {start: start}
	var buckets: Array = [[start]]
	var d := 0
	while d < buckets.size():
		var bucket: Array = buckets[d]
		var k := 0
		while k < bucket.size():
			var s: int = bucket[k]
			k += 1
			if dist[s] != d:
				continue  # stale entry
			var c: Vector2i = cell_of(s / HEADS)
			if goals.has(c):
				var cur := s
				while cur != start:
					path.push_front(cell_of(cur / HEADS))
					cur = prev[cur]
				path.push_front(from)
				return path
			var d0: int = (s % HEADS) / 5  # the step before the last
			var d1: int = s % 5            # the last step
			for di in DIRS.size():
				var dir: Vector2i = DIRS[di]
				var n: Vector2i = c + dir
				if not in_bounds(n) or not step_ok(c, n) or not park_step_ok(c, n):
					continue
				if obey_one_way and (against_one_way(c, n) or (dead_end_set.has(c) and not passing and (crosses_centre(c, n) or wrong_lane(n, dir)))):
					continue
				if obey_one_way and (circle_set.has(c) or circle_set.has(n)) and wrong_lane(n, dir):
					continue  # into and out of a circle by the right lane only
				if keep_lanes and mat[idx(n)] == D.Mat.ROAD and (wrong_lane(n, dir) or crosses_centre(c, n)):
					continue
				if island_set.has(n):
					continue  # nobody drives over a circle's island
				if not goals.has(n) and (lake_set.has(n) or blocked_set.has(n) or not passable.call(n)):
					continue
				var nd := d + tile_cost * (1 if mat[idx(n)] == D.Mat.ROAD else D.YARD_DRIVE_COST)
				if mat[idx(n)] == D.Mat.ROAD and against_one_way(c, n):
					nd += 1 if passing else D.ONE_WAY_RUSH_COST  # beacons on: the short way, against the arrows
				elif mat[idx(n)] == D.Mat.ROAD and (wrong_lane(n, dir) or crosses_centre(c, n)):
					nd += lane_cost
				var ns: int = idx(n) * HEADS
				if keep_lanes:
					# Back the way it came after one step across (a U-turn at a junction).
					if d0 != NO_DIR and d1 != NO_DIR and dir == -DIRS[d0] and d1 != d0 and DIRS[d1] != dir \
							and mat[idx(n)] == D.Mat.ROAD:
						nd += D.U_TURN_COST
					ns += d1 * 5 + di
				else:
					ns += NO_DIR * 5 + NO_DIR
				if dist.has(ns) and dist[ns] <= nd:
					continue
				dist[ns] = nd
				prev[ns] = s
				while buckets.size() <= nd:
					buckets.append([])
				buckets[nd].append(ns)
		d += 1
	return path
