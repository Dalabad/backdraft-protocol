extends RefCounted
## Coarse tile grid. Each tile holds one fire state (intensity + type).
## Spread depends only on tile material and fire type (no wind).
## The map also marks water sources: hydrants on roads, ponds in yards,
## the fire station lot ('S') where every unit starts, and the hospital lot ('+')
## where the ambulances (EMS) start.

const D = preload("res://scripts/core/game_data.gd")

## '.' road, ',' yard, ';' garden (yard with flower beds), 'H' hydrant (road), 'W' pond (yard),
## '~' lake in a park (a big water source; nobody walks or drives across it),
## 'S' fire station (2 x 2, bays open east onto the road; never burns).
## '#' fire station expansion lot: one more bay per row once built (until then a
##     fenced construction site nobody drives into).
## '+' hospital (2 x 2, ambulance bays open east onto the road; never burns).
## Buildings: an uppercase letter (not G/H/S/W) is an apartment block; a lowercase
## letter or a digit is a single house. 'G' is a garage: one storey, part of the
## house it touches (burns and collapses with it).
## Every road is two lanes wide; traffic keeps right (see lane_x / lane_y). Road rows
## and columns run the full width / height of the map (lanes need that).
const MAP := [
	"..................................................",
	"....................H................H............",
	"..,,,,,,..,,,,,,..,,,,,,..ggG,ii..,LLLL,..,mm,;;..",
	"..,AAA,,H.,BBBB,..,CCC,,..gg,;ii..,LLLL,.H,mm,;;..",
	"..,AAA,,..,BBBB,..,CCC,,..;;,;;;..,LLLL,..,,,,,,..",
	"..,AAA,,..,,,W,,..,CCC,,..jj,;kk..,;;;;,..;;,nn,..",
	"..,,,,,,..,,,,,,..,,,,,,..jjG,kk..,,,,,,..;;Gnn,H.",
	"..................................................",
	"..............................H...................",
	"..,,,,,,..,,,,,,..,,,,,,..o,p,q,..,,,,,,..ttG,uu..",
	"..,DDDD,..,EEE,,..,FFF,,..o,p,q,..,,~~;,..tt,,uu..",
	"..,DDDD,..,EEE,,H.,FFF,,..;;;;;;..,~~~~,..,,,,,,H.",
	"..,,,,,,..,EEE,,..,FFF,,..,RRR,,..,;~~,,..vv,;xx..",
	"..,,,,,,..,,,,,,..,,,,,,..,RRR,,..,,,,,,.Hvv,;xx..",
	"....H.............................................",
	"............................H.....................",
	"..,,,;rr..,,,,++..;;,,;;..44,55,..,MMMM,..99,;;,..",
	"..,,,;rr..,,,,++..;;,,;;..44,55,..,MMMM,..99G;;,..",
	"..,,,,,,H.;;,,;;..yy,,zz..;;;;;;..,MMMM,..,,,,,,..",
	"..aa,;;,..bb,,cc..yy,Gzz..66,,77..,,,,,,..,;;,,,..",
	"..aaG;;,..bbG,cc..,,,,,,..66,G77.H;;W;;;..,;;,,,..",
	"....................H.............................",
	"..................................................",
	"..,,,,,,..ccG,dd..,,,,##..hh,;ii..,QQQQ,..,,,,,,..",
	"..,NNN,,..cc,;dd..,PPP##..hhG;ii..,QQQQ,..,TTT,,..",
	"..,NNN,,..;;,;;;..,PPP##..,,,,,,..,,,,,,..,TTT,,..",
	"..,NNN,,..ee,,ff..;;,,SS..jj,,kk..;;,ll,..,TTT,,..",
	"..,,,,,,..ee,Gff..;W;,SS..jj,Gkk..;;Gll,..,,,,,,..",
	"..........H.......................H...............",
	"..................................................",
	"..oo,;pp..,,,,,,..ss,tt,..,,,,,,..ww,;xx..yy,,zz..",
	"..ooG;pp..,UUUU,..ss,ttG..,VVV,,..wwG;xx..yy,Gzz..",
	"..,,,,,,..,UUUU,..;;;;;;..,VVV,,..,,,,,,..;;,;;,..",
	"..;;,,,,..,,,,,,..uu,,vv..,VVV,,..,XXX,,..;;,,,,..",
	"..;;W;,,..qq,Grr..uuG,vv..,,,,,,..,XXX,,..,,,,,,H.",
	"..................................................",
	"......................H...........................",
	"..,,,,,,..11,22,..,,,,,,..55,;66..,,,,,,..aa,;bb..",
	"..,YYY,,..11G22,..,ZZZZ,..55G;66..,KKK,,..aaG;bb..",
	"..,YYY,,..;;,;;,..,ZZZZ,..;;,;;;..,KKK,,..,,,,,,..",
	"..,YYY,,..33,,44..,,W,,,..77,88,..,KKK,,..cc,dd,..",
	"..,,,,,,..33,G44..,,,,,,..77,88G..,,,,,,..ccGdd,..",
	"..............................H...................",
	"....H.............................................",
	"..,,,,,,..ee,;ff..gg,hh,..,,,,,,..ii,;jj..,,,,,,..",
	"..,JJJJ,..eeG;ff..ggGhh,..,IIII,..iiG;jj..,OOO,,..",
	"..,JJJJ,..;;,,;;..,,,,,,..,IIII,..;;,;;,..,OOO,,..",
	"..,,,,,,..;;W,;;..,,,,,,..,,,,,,..,,,,,,..,,,,,,H.",
	"..........................H.......................",
	"..................................................",
]
const DIRS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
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
var exposure := PackedFloat32Array()  # heat a tile has soaked up from burning neighbours; ignites at 1.0

var building_names: Array[String] = []
var building_tiles: Array = []       # Array of Array[Vector2i]
var building_hazard: Array[int] = [] # fire type a building produces (hidden)
var building_scouted: Array[bool] = []
var building_destroyed: Array[bool] = []
var building_is_house: Array[bool] = []  # single house (else apartment block)

var garage_set := {}                 # Vector2i -> true: garage tile (one storey, part of a house)
var garden_set := {}                 # Vector2i -> true: garden yard tile (flower beds)

var water_points: Array = []        # [{cell: Vector2i, kind: D.Src}]
var water_at := {}                   # Vector2i -> D.Src
var lake_set := {}                   # Vector2i -> true: lake tile (blocks walking and driving)

var station_tiles: Array[Vector2i] = []
var station_set := {}
var station_bays: Array[Vector2i] = []  # back tile of each bay (west end), where vehicles park; in build order
var expansion_set := {}  # '#' tiles: station bays still to be built
var closed_set := {}     # lot tiles of bays not built yet: nobody goes in
var hospital_tiles: Array[Vector2i] = []
var hospital_set := {}
var hospital_bays: Array[Vector2i] = []  # ambulance bays (west end), where ambulances park
var lot_set := {}  # station + hospital tiles: never burn, entered only through the doors
## Car accidents (wreck.gd): wreck tiles nobody drives or walks through (only to), and
## fuel spills: road tiles that catch fire from any flame or spark next to them and burn
## as oil. Value: foam still needed to cover the spill (D.SPILL_FOAM when fresh).
var blocked_set := {}
var spill_set := {}

## Lanes: two-lane roads, keep right. lane_x[y]: travel direction along row y
## (+1 east, -1 west, 0 not a lane row); lane_y[x]: along column x (+1 south, -1 north).
var lane_x := PackedInt32Array()
var lane_y := PackedInt32Array()

var exits: Array[Vector2i] = []
var exit_set := {}
var rng := RandomNumberGenerator.new()
var spread_mult := 1.0
var max_burning := 9999  # hard cap on simultaneously burning tiles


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
	# Building ids: each connected patch of one letter is a building (so letters can be
	# reused across the map). Apartment blocks first (by letter, then reading order),
	# then houses in reading order.
	var comp_of := {}  # Vector2i -> component index
	var comps: Array = []  # [{ch, house}]
	for y0 in h:
		for x0 in w:
			var ch0: String = (map[y0] as String)[x0]
			if ch0 in ".,;HWS#G~+" or comp_of.has(Vector2i(x0, y0)):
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
			elif ch == "+":
				# Hospital lot: same as the station, but only ambulances use it.
				mat[i] = D.Mat.ROAD
				hospital_tiles.append(Vector2i(x, y))
				hospital_set[Vector2i(x, y)] = true
				lot_set[Vector2i(x, y)] = true
			elif ch == "." or ch == "H":
				mat[i] = D.Mat.ROAD
			elif ch == "," or ch == "W" or ch == ";" or ch == "~":
				mat[i] = D.Mat.YARD
				if ch == ";":
					garden_set[Vector2i(x, y)] = true
			elif ch == "G":
				mat[i] = D.Mat.BUILDING  # joined to its house below, once every house is known
				garage_set[Vector2i(x, y)] = true
			else:
				mat[i] = D.Mat.BUILDING
				var b: int = comp_to_id[comp_of[Vector2i(x, y)]]
				bld[i] = b
				(building_tiles[b] as Array).append(Vector2i(x, y))
			fuel[i] = 0.0 if ch == "S" or ch == "#" or ch == "+" else D.START_FUEL[mat[i]]
			if ch == "H" or ch == "W" or ch == "~":
				var k: int = D.Src.HYDRANT if ch == "H" else (D.Src.POND if ch == "W" else D.Src.LAKE)
				water_points.append({"cell": Vector2i(x, y), "kind": k})
				water_at[Vector2i(x, y)] = k
				if k == D.Src.LAKE:
					lake_set[Vector2i(x, y)] = true
				if k != D.Src.HYDRANT:
					fuel[i] = 0.0  # water doesn't burn
			if mat[i] == D.Mat.ROAD and not lot_set.has(Vector2i(x, y)) and (x == 0 or y == 0 or x == w - 1 or y == h - 1):
				exits.append(Vector2i(x, y))
				exit_set[Vector2i(x, y)] = true
	# Garages belong to the house next to them.
	for c in garage_set:
		for d in DIRS:
			var nb: Vector2i = c + d
			if in_bounds(nb) and bld[idx(nb)] >= 0 and not garage_set.has(nb):
				bld[idx(c)] = bld[idx(nb)]
				(building_tiles[bld[idx(nb)]] as Array).append(c)
				break
		assert(bld[idx(c)] >= 0, "garage at %s touches no house" % c)
	# Names: apartment blocks keep their letter, houses get street numbers 1, 2, 3...
	var house_no := 0
	for k in building_names.size():
		if building_is_house[k]:
			house_no += 1
			building_names[k] = str(house_no)
	# Bays in build order: the station's own (S) from north to south, then the
	# expansion rows (#) growing north from it.
	var own: Array[Vector2i] = []
	var more: Array[Vector2i] = []
	for c in station_tiles:
		if not station_set.has(c - Vector2i(1, 0)):
			if expansion_set.has(c):
				more.append(c)
			else:
				own.append(c)
	own.sort_custom(func(a, b): return a.y < b.y)
	more.sort_custom(func(a, b): return a.y > b.y)
	station_bays.assign(own + more)
	for k in range(own.size(), station_bays.size()):
		close_bay(k)
	for c in hospital_tiles:
		if not hospital_set.has(c - Vector2i(1, 0)):
			hospital_bays.append(c)
	_setup_lanes()
	# Hazards: shuffled every mission so they can't be memorised.
	var pool: Array[int] = []
	for k in building_names.size():
		pool.append(k % 3)
	for k in range(pool.size() - 1, 0, -1):
		var j := rng.randi_range(0, k)
		var tmp := pool[k]
		pool[k] = pool[j]
		pool[j] = tmp
	for k in building_names.size():
		building_hazard.append(pool[k])
		building_scouted.append(false)
		building_destroyed.append(false)


## A row (column) made entirely of road is a lane; two side by side are one road.
## Keep right: eastbound on the lower row, westbound on the upper; southbound on
## the left column, northbound on the right.
func _setup_lanes() -> void:
	lane_x.resize(h)
	lane_y.resize(w)
	lane_x.fill(0)
	lane_y.fill(0)
	var full_row := func(y: int) -> bool:
		for x in w:
			if mat[y * w + x] != D.Mat.ROAD:
				return false
		return true
	var full_col := func(x: int) -> bool:
		for y in h:
			if mat[y * w + x] != D.Mat.ROAD:
				return false
		return true
	var y := 0
	while y < h - 1:
		if full_row.call(y) and full_row.call(y + 1):
			lane_x[y] = -1
			lane_x[y + 1] = 1
			y += 2
		else:
			y += 1
	var x := 0
	while x < w - 1:
		if full_col.call(x) and full_col.call(x + 1):
			lane_y[x] = 1
			lane_y[x + 1] = -1
			x += 2
		else:
			x += 1


## Stepping into road tile n in direction `dir` goes against its lane.
func wrong_lane(n: Vector2i, dir: Vector2i) -> bool:
	if dir.x != 0:
		return lane_x[n.y] != 0 and lane_x[n.y] != dir.x
	return lane_y[n.x] != 0 and lane_y[n.x] != dir.y


## Stepping sideways from lane tile c into the other lane of the same road, between
## junctions (a U-turn across the centre line).
func crosses_centre(c: Vector2i, n: Vector2i) -> bool:
	if not is_street(c) or not is_street(n):
		return false
	if (lane_x[c.y] != 0 and lane_y[c.x] != 0) or (lane_x[n.y] != 0 and lane_y[n.x] != 0):
		return false
	if n.x != c.x:
		return lane_y[c.x] != 0 and lane_y[n.x] != 0 and lane_y[c.x] != lane_y[n.x]
	return lane_x[c.y] != 0 and lane_x[n.y] != 0 and lane_x[c.y] != lane_x[n.y]


## May a unit move straight from tile c to neighbouring tile n? Into and out of the
## fire station (or hospital) only through the garage doors, and each bay is its
## own lane (no driving through the wall between the bays).
func step_ok(c: Vector2i, n: Vector2i) -> bool:
	if closed_set.has(n):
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


## Lot tiles of station bay k, back to front (west to east).
func bay_tiles(k: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var c: Vector2i = station_bays[k]
	while station_set.has(c):
		out.append(c)
		c += STATION_DOOR
	return out


## Road tile in front of bay k's door, where vehicles line up to back in.
func bay_apron(k: int) -> Vector2i:
	var t := bay_tiles(k)
	return t[t.size() - 1] + STATION_DOOR


func close_bay(k: int) -> void:
	for c in bay_tiles(k):
		closed_set[c] = true


func open_bay(k: int) -> void:
	for c in bay_tiles(k):
		closed_set.erase(c)


# ---------------------------------------------------------------- sidewalks

## Road tile (lots excluded: the station and hospital aprons count as their own).
func is_street(c: Vector2i) -> bool:
	return in_bounds(c) and mat[idx(c)] == D.Mat.ROAD and not lot_set.has(c)


## Sidewalk sides of tile c: DIRS indices of the roads it fronts. Every yard or
## building tile next to a road gets a 1 m paved strip along that edge (lots don't:
## their aprons are driveways). Lakes don't either.
func walk_sides(c: Vector2i) -> Array[int]:
	var out: Array[int] = []
	if not in_bounds(c) or is_street(c) or mat[idx(c)] == D.Mat.ROAD or lot_set.has(c) or lake_set.has(c):
		return out
	for k in DIRS.size():
		if is_street(c + DIRS[k]):
			out.append(k)
	return out


## Zebra crossing on road tile c: 1 on a road running along X, 2 along Z, 0 none.
## Crossings sit on the road tiles that lead into a junction.
func crossing(c: Vector2i) -> int:
	if not is_street(c):
		return 0
	var lx: int = lane_x[c.y]
	var ly: int = lane_y[c.x]
	if lx != 0 and ly != 0:
		return 0  # the junction itself
	if lx != 0:
		for d in [Vector2i(1, 0), Vector2i(-1, 0)]:
			var n: Vector2i = c + d
			if in_bounds(n) and lane_y[n.x] != 0:
				return 1
	elif ly != 0:
		for d in [Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + d
			if in_bounds(n) and lane_x[n.y] != 0:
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


func burning_count() -> int:
	var n := 0
	for v in intensity:
		if v > 0.0:
			n += 1
	return n


## Number of separate fire sites: burning buildings, plus loose fire outside buildings.
func fire_sites() -> int:
	var seen := {}
	var outside := false
	for i in intensity.size():
		if intensity[i] > 0.0:
			if bld[i] >= 0:
				seen[bld[i]] = true
			else:
				outside = true
	return seen.size() + (1 if outside else 0)


func can_burn(c: Vector2i, type: int) -> bool:
	if not in_bounds(c):
		return false
	var i := idx(c)
	if intensity[i] > 0.0 or fuel[i] <= 0.0:
		return false
	if mat[i] == D.Mat.ROAD:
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
	if m == D.Mat.ROAD:
		f = D.OIL_ROAD_SPREAD
	return f * D.TYPE_SPREAD[type]


## One simulation step. Returns what changed so the view can react.
func tick() -> Dictionary:
	var ignited: Array[Vector2i] = []
	var burnt: Array[Vector2i] = []
	var destroyed: Array[int] = []
	var burning: Array[int] = []
	for i in intensity.size():
		if intensity[i] > 0.0:
			burning.append(i)
	for i in burning:
		if intensity[i] <= 0.0:
			continue
		var c := cell_of(i)
		var t := ftype[i]
		intensity[i] = minf(1.0, intensity[i] + D.GROWTH * D.TYPE_GROWTH[t])
		fuel[i] -= D.BURN_RATE * intensity[i]
		if fuel[i] <= 0.0:
			fuel[i] = 0.0
			intensity[i] = 0.0
			spill_set.erase(c)  # burnt off
			burnt.append(c)
			continue
		# Spread is a steady heat build-up, not a dice roll, so its pace is predictable.
		for d in DIRS:
			var n: Vector2i = c + d
			var heat_in := D.SPREAD_BASE * intensity[i] * spread_factor(n, t) * spread_mult
			if heat_in <= 0.0:
				continue
			var j := idx(n)
			exposure[j] += heat_in * rng.randf_range(0.7, 1.3)
			if exposure[j] >= 1.0:
				exposure[j] = 0.0
				if ignite(n, t, 0.2, known[i] == 1):
					ignited.append(n)
		if mat[i] == D.Mat.BUILDING and intensity[i] > 0.85 and rng.randf() < D.EMBER_CHANCE * spread_mult:
			var e := c + Vector2i(rng.randi_range(-2, 2), rng.randi_range(-2, 2))
			if ignite(e, t, 0.15, false):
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
	intensity[i] = clampf(intensity[i] + eff * amount, 0.0, 1.0)
	if eff > 0.0:
		res.worse = true
		if agent == D.Agent.WATER and t == D.Fire.OIL and rng.randf() < D.WATER_OIL_SPLASH_PER_POWER * amount:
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
func find_target(center: Vector2i, radius: float, agent := -1) -> Vector2i:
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
			if spill:
				score = -1.0 + 0.001 / (1.0 + dist)  # after any fire, nearest spill first
			if score > best_score:
				best_score = score
				best = n
	return best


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


func bfs_path(from: Vector2i, goals: Dictionary, passable: Callable) -> Array[Vector2i]:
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
			if not in_bounds(n) or prev.has(n) or not step_ok(c, n):
				continue
			if goals.has(n):
				prev[n] = c
				var cur := n
				while cur != from:
					path.push_front(cur)
					cur = prev[cur]
				path.push_front(from)
				return path
			if lake_set.has(n) or blocked_set.has(n) or not passable.call(n):
				continue
			prev[n] = c
			q.append(n)
	return path


## Cheapest driving route (Dijkstra, bucket queue). Same contract as bfs_path,
## but a yard tile costs D.YARD_DRIVE_COST and a road tile 1, so vehicles keep
## to the roads and only cross grass when there is no reasonable road route.
## On the road they keep right: a step against the lane costs D.WRONG_LANE_COST more.
func road_path(from: Vector2i, goals: Dictionary, passable: Callable) -> Array[Vector2i]:
	var path: Array[Vector2i] = []
	if goals.has(from):
		path.append(from)
		return path
	var dist := {from: 0}
	var prev := {from: from}
	var buckets: Array = [[from]]
	var d := 0
	while d < buckets.size():
		var bucket: Array = buckets[d]
		var k := 0
		while k < bucket.size():
			var c: Vector2i = bucket[k]
			k += 1
			if dist[c] != d:
				continue  # stale entry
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
				var nd := d + (1 if mat[idx(n)] == D.Mat.ROAD else D.YARD_DRIVE_COST)
				if mat[idx(n)] == D.Mat.ROAD and (wrong_lane(n, dir) or crosses_centre(c, n)):
					nd += D.WRONG_LANE_COST
				if dist.has(n) and dist[n] <= nd:
					continue
				dist[n] = nd
				prev[n] = c
				while buckets.size() <= nd:
					buckets.append([])
				buckets[nd].append(n)
		d += 1
	return path
