extends RefCounted
## Alarms and incidents for main.gd: runs the alarm schedule (endless mode keeps it
## topped up), starts outbreaks, car crashes, parked-car fires and flare-ups, and caps
## how many incidents and burning tiles the station can be asked to handle at once.
## Holds main as `game`; the incident lists (accidents, car_fires, cat_calls, bin_fires, fallen_trees,
## schedule) stay on main.

const D = preload("res://scripts/core/game_data.gd")
const FireGrid = preload("res://scripts/core/fire_grid.gd")
const MobileUnitScript = preload("res://scripts/units/mobile_unit.gd")
const VictimScript = preload("res://scripts/units/victim.gd")
const WreckScript = preload("res://scripts/world/wreck.gd")
const CarFireScript = preload("res://scripts/world/car_fire.gd")
const CatCallScript = preload("res://scripts/world/cat_call.gd")
const BinFireScript = preload("res://scripts/world/bin_fire.gd")
const GrassFireScript = preload("res://scripts/world/grass_fire.gd")
const FallenTreeScript = preload("res://scripts/world/fallen_tree.gd")
const GasLeakScript = preload("res://scripts/world/gas_leak.gd")
const FloodScript = preload("res://scripts/world/flood.gd")
const StormScript = preload("res://scripts/world/storm.gd")

var game: Node


func _init(g: Node) -> void:
	game = g


## Incidents going on now: fire sites plus car crashes plus car fires (until towed) plus cats up trees
## plus bin fires (until the burnt bin is gone) plus fallen trees (until the pieces are gone) plus gas
## leaks still leaking (one that went off is a fire site) plus floods until the water is gone plus a storm
## while it lasts.
func incidents() -> int:
	var grid: FireGrid = game.grid
	return grid.fire_sites() + game.accidents.size() + game.car_fires.size() + game.cat_calls.size() \
		+ game.bin_fires.size() + game.fallen_trees.size() \
		+ game.gas_leaks.filter(func(f): return f.st == f.St.LEAKING).size() \
		+ game.floods.filter(func(f): return f.open()).size() \
		+ (1 if game.storm != null else 0)


## Alarms the player still has to deal with before the shift is won: those to come plus the ones going on.
## Never 0 while something still keeps the shift open (main.all_clear).
func alarms_left() -> int:
	return game.schedule.size() + maxi(incidents(), 0 if game.all_clear() else 1)


## How many incidents may run at once: the difficulty's base, plus one for every
## `bays_per_site` bays past the first two (a bigger station takes on more; not on Easy),
## never above `max_sites_cap`. With `extra_site_vehicles` set (Normal) a second incident
## only comes while the station owns that many vehicles and `extra_site_ready` of them
## stand ready in their bay; otherwise it is one at a time. Easy: always 1. Normal: 1 or 2.
func incident_cap() -> int:
	var cfg: Dictionary = D.DIFFICULTY[game.difficulty]
	var per: int = int(cfg.bays_per_site)
	var cap: int = int(cfg.max_sites) + (maxi(0, game.station_mgr.bays_built() - 2) / per if per > 0 else 0)
	var top: int = int(cfg.get("max_sites_cap", 0))
	if top > 0:
		cap = mini(cap, top)
	var need: int = int(cfg.get("extra_site_vehicles", 0))
	if cap > 1 and need > 0 and (vehicles_owned() < need or vehicles_ready() < int(cfg.get("extra_site_ready", 0))):
		cap = 1
	return cap


## Bays with a vehicle bought for them.
func vehicles_owned() -> int:
	return game.station_mgr.bays_built() - game.station_vehicles.count("")


## Vehicles standing in their bay ready to go out (a carrier with its crew aboard).
func vehicles_ready() -> int:
	var n := 0
	for k in game.station_mgr.bays_built():
		var v: Node3D = game.station_mgr.bay_vehicle(k)
		if v and v.at_home and (v.kind != MobileUnitScript.Kind.TRANSPORT or v.loaded):
			n += 1
	return n


## The burning-tile cap grows with the station too (up to `max_tiles_cap`, if set).
func refresh_fire_cap() -> void:
	var grid: FireGrid = game.grid
	if grid == null:
		return
	var cfg: Dictionary = D.DIFFICULTY[game.difficulty]
	var tiles: int = int(cfg.max_tiles) + int(cfg.tiles_per_bay) * maxi(0, game.station_mgr.bays_built() - 2)
	var top: int = int(cfg.get("max_tiles_cap", 0))
	grid.max_burning = mini(tiles, top) if top > 0 else tiles


## A new incident ends fast forward (the tutorial calls this for the ones it brings itself).
func normal_speed() -> void:
	if game.fast_forward:
		game.fast_forward = false
		game.callout(tr("radio.normal_speed"), "play")


## Runs due alarms, but never more fire sites at once than the difficulty allows:
## a due alarm waits until a site is put out. Keeps the fire load affordable.
## Each call that ends gives the player D.CALL_PAUSE_MIN..MAX seconds before the next alarm;
## the first alarm of a shift waits D.FIRST_CALL_WAIT (main.start_mission).
func run_schedule() -> void:
	var grid: FireGrid = game.grid
	game.alarm_waiting = false
	var open := incidents()
	if open < game.open_calls:
		game.next_call_at = maxf(game.next_call_at, game.mission_time + game.pause_rng.randf_range(D.CALL_PAUSE_MIN, D.CALL_PAUSE_MAX))
	game.open_calls = open
	if game.schedule.is_empty() or game.mission_time < maxf(float(game.schedule[0].t), game.next_call_at):
		return
	var cfg: Dictionary = D.DIFFICULTY[game.difficulty]
	refresh_fire_cap()
	if incidents() >= incident_cap() or grid.burning_count() >= grid.max_burning:
		game.alarm_waiting = true
		return
	var ev: Dictionary = game.schedule.pop_front()
	normal_speed()
	game.alarms_run += 1
	game.audio.play_at(D.STATION_STYLES[game.station_style()].alarm, game.cell_to_world(grid.station_bays[0]), -2.0)
	if game.alarms_run == 1 and not game.demo:
		# Dispatch reports a fire here, so this comes with the first alarm and not with the shift's start.
		game.callout(tr("radio.mission_start")
			% (tr("radio.mission_start.electric") if game.incident_on("electric") else ""), "fire_normal")
	dispatch(ev)
	game.open_calls = incidents()
	extend_endless()
	if not game.schedule.is_empty():
		game.schedule[0].t = maxf(float(game.schedule[0].t), game.mission_time + D.MIN_EVENT_GAP)


## Start alarm ev (a SCHEDULE entry). Locked incidents (Incidents tree) are swapped.
func dispatch(ev: Dictionary) -> void:
	if ev.kind == "outbreak":
		outbreak(int(ev.mobile), int(ev.trapped), true)
	elif ev.kind == "accident":
		if game.incident_on("fuel_leak"):
			accident(int(ev.trapped), bool(ev.get("fire", false)), "", true)
		else:
			outbreak(0, int(ev.trapped), true)  # crashes locked (Incidents tree): a house fire instead
	elif ev.kind == "car_fire":
		if not game.incident_on("car_fire"):
			outbreak(0, 0, true)  # car fires locked (Incidents tree): a house fire instead
		elif not car_fire():
			flareup()  # no car parked in a lot right now
	elif ev.kind == "cat":
		if not game.incident_on("cat") or not cat_call():
			flareup()  # no tree near a road clear of fire
	elif ev.kind == "bin":
		if not game.incident_on("bin") or not bin_fire():
			flareup()  # no house front clear of fire
	elif ev.kind == "fallen":
		if not game.incident_on("fallen") or not fallen_tree():
			flareup()  # no tree beside a street clear of fire and traffic
	elif ev.kind == "grass":
		if not game.incident_on("grass") or not grass_fire():
			flareup()  # no open lawn clear of fire
	elif ev.kind == "gas":
		if not game.incident_on("gas") or not gas_leak():
			flareup()  # no house by a straight road clear of fire
	elif ev.kind == "flood":
		if not game.incident_on("flood") or not flood():
			flareup()  # no house or hydrant with room for the water
	elif ev.kind == "storm":
		if not game.incident_on("storm") or not storm():
			flareup()  # a storm is on already
	else:
		flareup()


## A call of `kind` (D.PAR_TIMES) starts, with `trapped` people to free: its time goes onto the clock
## star's target (main.par_time), and the drive there if it is a long one (D.PAR_DRIVE).
func add_par(kind: String, trapped := 0, at := Vector2i(-1, -1)) -> void:
	var drive := maxi(0, game.station_distance(at) - D.PAR_DRIVE) / D.ENGINE_SPEED if at.x >= 0 else 0.0
	game.par_time += (float(D.PAR_TIMES[kind]) + float(D.PAR_TIMES.trapped) * trapped + drive) * float(D.DIFFICULTY[game.difficulty].par_scale)


## A building catches fire, `mobile` people inside walk out by themselves, `trapped` wait for
## a rescue crew. by_size: a bigger building holds more people (occupant_extra). False if every
## building is gone. Now and then it is the farm's barn (D.BARN_SHARE; `in_barn`: always).
func outbreak(mobile: int, trapped: int, by_size := false, in_barn := false) -> bool:
	var grid: FireGrid = game.grid
	var fresh: Array[int] = []       # never burned: the first choice
	var candidates: Array[int] = []  # not burning now
	var fallback: Array[int] = []
	for b in grid.building_names.size():
		if grid.building_destroyed[b]:
			continue
		fallback.append(b)
		var burning := false
		var burned := false
		for c in grid.building_tiles[b]:
			if grid.is_burning(c):
				burning = true
			if grid.ever_burned[grid.idx(c)] == 1:
				burned = true
		if not burning:
			candidates.append(b)
			if not burned:
				fresh.append(b)
	if not fresh.is_empty():
		candidates = fresh
	if candidates.is_empty():
		candidates = fallback
	if candidates.is_empty():
		return false
	var b := candidates[game.rng.randi_range(0, candidates.size() - 1)]
	if grid.barn >= 0 and candidates.has(grid.barn) and (in_barn or game.alarms_run > 1 and game.rng.randf() < D.BARN_SHARE):
		b = grid.barn
	elif in_barn:
		return false
	var tiles: Array = grid.building_tiles[b]
	var origin: Vector2i = tiles[game.rng.randi_range(0, tiles.size() - 1)]
	var stack: Vector2i = game.farm_props.stack if b == grid.barn else Vector2i(-1, -1)
	var hay: bool = stack.x >= 0 and grid.can_burn(stack, D.Fire.NORMAL) and game.rng.randf() < D.HAY_FIRST
	if hay:  # the stack beside the barn: nobody is in danger yet
		origin = stack
		mobile = 0
		trapped = 0
		by_size = false
	grid.ignite(origin, -1, 0.35, false, false, true)
	game.last_fire_b = b
	if by_size:
		var more := occupant_extra(b)
		var more_trapped := more / 2 if trapped > 0 else 0
		trapped += more_trapped
		mobile += more - more_trapped
	var extra := ""
	for k in mobile:
		game.spawn_victim(VictimScript.Kind.MOBILE, tiles[game.rng.randi_range(0, tiles.size() - 1)])
	if trapped > 0:
		# Trapped victims sit in the tile farthest from the fire's origin.
		var far: Vector2i = tiles[0]
		for c in tiles:
			if Vector2(c - origin).length() > Vector2(far - origin).length():
				far = c
		for k in trapped:
			_place_high(game.spawn_victim(VictimScript.Kind.TRAPPED, far))
		extra = tr("radio.outbreak.trapped") % trapped
	add_par("barn" if b == grid.barn else "outbreak", trapped, origin)
	var msg: String = tr("radio.outbreak") % [grid.building_names[b], extra]
	if b == grid.barn:
		msg = tr("radio.hay") if hay else tr("radio.barn") % extra
	game.callout(msg, "t_hay" if hay else "fire_normal", null, origin, true)
	game.visuals_dirty = true
	return true


## People living and working in building b beyond those an alarm names: one per
## D.OCCUPANT_AREA_STEP storey-tiles of floor above D.OCCUPANT_AREA_BASE, at most
## D.OCCUPANT_EXTRA_MAX. Garages hold nobody.
func occupant_extra(b: int) -> int:
	var grid: FireGrid = game.grid
	var area := 0
	for c in grid.building_tiles[b]:
		if not grid.garage_set.has(c):
			var i: int = grid.idx(c)
			area += game.tile_storeys[i] if i < game.tile_storeys.size() else 1
	return clampi((area - D.OCCUPANT_AREA_BASE) / D.OCCUPANT_AREA_STEP, 0, D.OCCUPANT_EXTRA_MAX)


## People trapped in a crash of `cars` cars when the alarm names `trapped`: at least one in
## each car, a passenger in each with D.CRASH_PASSENGER_CHANCE, at most D.CRASH_MAX_PER_CAR
## per car. A crash nobody is trapped in stays that way.
func crash_occupants(trapped: int, cars: int) -> int:
	if trapped <= 0:
		return 0
	var n := maxi(trapped, cars)
	for k in cars:
		if game.rng.randf() < D.CRASH_PASSENGER_CHANCE:
			n += 1
	return mini(n, cars * D.CRASH_MAX_PER_CAR)


## A crash near a junction: one or two cars, `trapped` occupants to cut free, fuel on the
## road, and (fire) a leak that lights the wreck unless it is foamed in time. by_size: every
## car has someone in it, some a passenger too (crash_occupants). False if no stretch of road
## is fit for one.
func accident(trapped: int, fire: bool, msg := "", by_size := false) -> bool:
	var at := _accident_tiles()
	if at.is_empty():
		return false
	if by_size:
		trapped = crash_occupants(trapped, at.size())
	var w := WreckScript.new()
	game.world.add_child(w)
	game.audio.play_at("crash", game.cell_to_world(at[0]))
	w.setup(game, at, trapped, fire)
	game.accidents.append(w)
	add_par("accident", trapped)
	var what := tr("radio.crash.two_cars") if at.size() > 1 else tr("radio.crash.one_car")
	if msg.is_empty():
		msg = tr("radio.crash") % what
	if trapped > 0:
		msg += tr("radio.crash.trapped") % trapped
	msg += tr("radio.crash.fuel")
	game.callout(msg, "crash", null, w.centre(), true)
	game.visuals_dirty = true
	return true


## Road tiles for a crash: a stretch of lane near a junction, clear of the station and
## hospital, of fire and of other crashes. Sometimes two cars (two tiles along the lane).
func _accident_tiles() -> Array[Vector2i]:
	var grid: FireGrid = game.grid
	var out: Array[Vector2i] = []
	var cands: Array[Vector2i] = []
	for i in grid.mat.size():
		var c := grid.cell_of(i)
		if _crash_ok(c):
			cands.append(c)
	if cands.is_empty():
		return out
	var c: Vector2i = cands[game.rng.randi_range(0, cands.size() - 1)]
	out.append(c)
	if game.rng.randf() < 0.6:
		var lane: Vector2i = game.traffic.lane_dir(c) if game.traffic else Vector2i(1, 0)
		for n in [c + lane, c - lane]:
			if _crash_ok(n):
				out.append(n)
				break
	return out


func _crash_ok(c: Vector2i) -> bool:
	var grid: FireGrid = game.grid
	if not grid.is_street(c) or grid.crossing(c) != 0 or grid.blocked_set.has(c) or grid.water_at.has(c):
		return false
	if grid.is_junction(c) or grid.lane_dir(c) == Vector2i.ZERO:
		return false  # on a junction, or not a lane
	if grid.circle_set.has(c):
		return false  # a wreck would close the whole loop: no tow truck could get to it
	if c.x < 3 or c.y < 3 or c.x >= grid.w - 3 or c.y >= grid.h - 3:
		return false  # the edge road: no sidewalk outside it to lay the rescued on
	if game.vehicle_on(c) or (game.traffic and game.traffic.no_stop.has(c)):
		return false
	var near_junction := false
	for y in range(c.y - 3, c.y + 4):
		for x in range(c.x - 3, c.x + 4):
			var n := Vector2i(x, y)
			if not grid.in_bounds(n):
				continue
			if grid.lot_set.has(n) or grid.is_burning(n) or grid.blocked_set.has(n):
				return false
			if absi(n.x - c.x) + absi(n.y - c.y) <= 2 and grid.is_street(n) and grid.is_junction(n):
				near_junction = true
	return near_junction


## A car parked in a shop's lot catches fire (a small call: one engine with water).
## False if no car stands in a lot right now.
func car_fire() -> bool:
	if game.traffic == null:
		return false
	var cands: Array = game.traffic.fire_candidates()
	if cands.is_empty():
		return false
	var car: Node3D = cands[game.rng.randi_range(0, cands.size() - 1)]
	var f := CarFireScript.new()
	game.world.add_child(f)
	f.setup(game, car)
	game.car_fires.append(f)
	add_par("car_fire")
	game.callout(tr("radio.car_fire"), "car_fire", null, f.centre(), true)
	game.visuals_dirty = true
	return true


## Car fire f is out: put out by the crews (pays), or burnt out by itself.
func on_car_fire_out(f: Node3D) -> void:
	if f.put_out:
		game.money += D.MONEY_CAR_FIRE
		game.callout(tr("radio.car_fire.out") % D.num(D.MONEY_CAR_FIRE), "fires_out", null, f.centre())
	else:
		game.callout(tr("radio.car_fire.burnt_out"), "burnt", null, f.centre())
	game.visuals_dirty = true


## The tow truck took the burnt car away: its spot is free again.
func on_car_fire_cleared(f: Node3D) -> void:
	game.car_fires.erase(f)
	f.queue_free()
	game.visuals_dirty = true


## A cat gets stuck up a healthy tree beside a road, away from any fire (Incidents node 1).
## False if there is no such tree.
func cat_call() -> bool:
	var grid: FireGrid = game.grid
	var veg = game.vegetation
	if veg == null:
		return false
	var taken := {}
	for k in game.cat_calls:
		taken[k.tile] = true
	var cands: Array = []
	for c: Vector2i in veg.trees:
		var tree_node: Node3D = veg.trees[c]
		if int(veg.tree_state.get(c, 1)) != 0 or not tree_node.visible or taken.has(c) or grid.station_set.has(c):
			continue
		var road := _road_beside(c)
		if road.x < 0 or _fire_within(c, 3):
			continue
		cands.append([c, tree_node, road])
	if cands.is_empty():
		return false
	var pick: Array = cands[game.rng.randi_range(0, cands.size() - 1)]
	var k := CatCallScript.new()
	game.world.add_child(k)
	k.setup(game, pick[0], pick[1], pick[2])
	game.cat_calls.append(k)
	add_par("cat")
	game.callout(tr("radio.cat"), "t_cat", null, k.centre(), true)
	return true


## A bin catches fire on the sidewalk, away from any fire (Incidents node 2): a wheelie bin put out
## in front of a house, or the litter bin of a bench or bus shelter. `where` limits it to "house" or
## "street" ("" = either). False if there is no such spot.
func bin_fire(where := "") -> bool:
	var grid: FireGrid = game.grid
	var cands: Array = []  # [tile, road, behind, street bin or null]
	var prop_tiles := {}
	if game.street_props:
		for p in game.street_props.props:
			prop_tiles[p.tile] = true
	if where != "street":
		for y in grid.h:
			for x in grid.w:
				var c := Vector2i(x, y)
				if not _bin_tile_ok(c) or prop_tiles.has(c):
					continue
				if game.vegetation and game.vegetation.trees.has(c):
					continue  # a tree on the tile: its crown would sit in the flames
				var road := Vector2i(-1, -1)
				for d in FireGrid.DIRS:
					var n: Vector2i = c + d
					if road.x < 0 and grid.is_street(n) and not grid.is_junction(n) and not grid.water_at.has(n):
						road = n
				if road.x < 0:
					continue
				var house: Vector2i = c + (c - road)  # the bin stands between its street and the house's front wall
				if _house_at(house):
					cands.append([c, road, house, null])
	if where != "house" and game.street_props:
		for p in game.street_props.fire_bins():
			var c: Vector2i = p.tile
			var behind: Vector2i = c - p.dir
			if not _bin_tile_ok(c):
				continue
			if not _house_at(behind) and not grid.can_burn(behind, D.Fire.NORMAL):
				continue  # nothing behind it to spread to
			cands.append([c, c + p.dir, behind, p.bin])
	if cands.is_empty():
		return false
	var pick: Array = cands[game.rng.randi_range(0, cands.size() - 1)]
	var f := BinFireScript.new()
	game.world.add_child(f)
	f.setup(game, pick[0], pick[1], pick[2], pick[3])
	game.bin_fires.append(f)
	add_par("bin")
	game.callout(tr("radio.bin")
		% (tr("radio.bin.by_bus_stop") if pick[3] != null and pick[3].get_meta("prop", "") == "bus_stop" else
			(tr("radio.bin.by_bench") if pick[3] != null else tr("radio.bin.by_house"))), "t_bin", null, f.centre(), true)
	game.visuals_dirty = true
	return true


## Yard tile c may hold a burning bin: plain sidewalk (no lot, water, other bin), not burnt, away
## from other incidents. The test map's houses burn for good, so there only c itself counts.
func _bin_tile_ok(c: Vector2i) -> bool:
	var grid: FireGrid = game.grid
	if not grid.in_bounds(c):
		return false
	var i := grid.idx(c)
	if grid.mat[i] != D.Mat.YARD or grid.lot_set.has(c) or grid.station_set.has(c) or grid.water_at.has(c) \
			or grid.lake_set.has(c) or grid.bin_fire_set.has(c) or grid.fuel[i] <= 0.0 or grid.pinned.has(c):
		return false
	return not grid.is_burning(c) and (game.test_map or not (_fire_within(c, 3) or game.incident_near(c)))


## A standing building (not the station or hospital) with something left to burn on tile c.
func _house_at(c: Vector2i) -> bool:
	var grid: FireGrid = game.grid
	if not grid.in_bounds(c) or grid.lot_set.has(c):
		return false
	var b: int = grid.bld[grid.idx(c)]
	return b >= 0 and not grid.building_destroyed[b] and grid.fuel[grid.idx(c)] > 0.0


## Bin fire f is out: put out by a crew (pays), or burnt out by itself.
func on_bin_fire_out(f: Node3D) -> void:
	if f.put_out:
		game.money += D.MONEY_BIN
		game.callout(tr("radio.bin.out") % D.num(D.MONEY_BIN), "fires_out", null, f.centre())
	else:
		game.callout(tr("radio.bin.burnt_out"), "burnt", null, f.centre())
	game.visuals_dirty = true


## Bin fire f burnt too long: it lights what is behind it (the house, or the grass).
func on_bin_fire_spread(f: Node3D) -> void:
	var grid: FireGrid = game.grid
	if grid.ignite(f.house, D.Fire.NORMAL, 0.25, false, false, true):
		var b := grid.bld[grid.idx(f.house)]
		if b >= 0:
			game.callout(tr("radio.bin.spread_building") % grid.building_names[b], "fire_normal", null, f.house, true)
		else:
			game.callout(tr("radio.bin.spread_grass"), "t_grass", null, f.house, true)
		game.visuals_dirty = true


## The burnt bin is gone: the call is over.
func on_bin_fire_cleared(f: Node3D) -> void:
	game.bin_fires.erase(f)
	f.queue_free()
	game.visuals_dirty = true


## An open lawn catches fire (Incidents node 4): a grass tile with grass all round it, away from fire and
## other incidents; its lawn is the grass around it (D.GRASS_LAWN_TILES within D.GRASS_LAWN_RADIUS).
## In a town with ripe crops it may be a field instead (field_fire).
## False if there is no such lawn. `near` (tests): start on the open lawn tile nearest it instead of a random one.
func grass_fire(msg := "", near := Vector2i(-1, -1)) -> bool:
	var grid: FireGrid = game.grid
	if game.test_map:
		for old in game.grass_fires.duplicate():
			if old.st == old.St.OUT:
				old.regrow()  # (the test map: its few lawns burn again and again)
		if game.vegetation:
			game.vegetation.refresh()
	if near.x < 0 and msg.is_empty() and not game.test_map and not grid.field_set.is_empty() \
			and game.rng.randf() < D.FIELD_SHARE and field_fire():
		return true
	var cands: Array[Vector2i] = []
	for y in range(1, grid.h - 1):
		for x in range(1, grid.w - 1):
			var c := Vector2i(x, y)
			if not _lawn_ok(c) or grid.is_burning(c) or grid.ever_burned[grid.idx(c)] == 1:
				continue
			var open := true
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					if open and not _lawn_ok(c + Vector2i(dx, dy)):
						open = false
			if open and (game.test_map or _street_within(c, D.GRASS_NEAR_STREET) and not (_fire_within(c, 4) or game.incident_near(c))):
				cands.append(c)
	if cands.is_empty():
		return false
	var start: Vector2i = cands[game.rng.randi_range(0, cands.size() - 1)]
	if near.x >= 0:
		for c in cands:
			if (c - near).length_squared() < (start - near).length_squared():
				start = c
	var lawn: Array[Vector2i] = [start]
	var seen := {start: true}
	var k := 0
	while k < lawn.size() and lawn.size() < D.GRASS_LAWN_TILES:
		for d in FireGrid.DIRS:
			var n: Vector2i = lawn[k] + d
			if seen.has(n) or maxi(absi(n.x - start.x), absi(n.y - start.y)) > D.GRASS_LAWN_RADIUS:
				continue
			seen[n] = true
			if _lawn_ok(n) and not grid.is_burning(n) and lawn.size() < D.GRASS_LAWN_TILES:
				lawn.append(n)
		k += 1
	var f := GrassFireScript.new()
	game.world.add_child(f)
	f.setup(game, start, lawn)
	game.grass_fires.append(f)
	add_par("grass", 0, start)
	game.callout(msg if not msg.is_empty() else tr("radio.grass"), "t_grass", null, f.centre(), true)
	game.visuals_dirty = true
	return true


## A field of ripe crops near a street catches fire on the half away from the barn, clear of other fires and
## calls (D.FIELD_TILES). False if there is none.
func field_fire() -> bool:
	var grid: FireGrid = game.grid
	var cands: Array[Vector2i] = []
	for c: Vector2i in grid.field_set:
		if _crop_ok(c) and _street_within(c, D.GRASS_NEAR_STREET) and not _fire_within(c, 4) and not game.incident_near(c):
			cands.append(c)
	if cands.is_empty():
		return false
	var start: Vector2i = cands[game.rng.randi_range(0, cands.size() - 1)]
	var tiles: Array[Vector2i] = [start]
	var seen := {start: true}
	var k := 0
	while k < tiles.size() and tiles.size() < D.FIELD_TILES:
		for d in FireGrid.DIRS:
			var n: Vector2i = tiles[k] + d
			if not seen.has(n) and _crop_ok(n) and maxi(absi(n.x - start.x), absi(n.y - start.y)) <= D.FIELD_RADIUS:
				seen[n] = true
				tiles.append(n)
		k += 1
	if grid.barn >= 0:
		var barn: Vector2i = grid.building_tiles[grid.barn][0]
		var far: Array[Vector2i] = tiles.filter(func(c: Vector2i) -> bool: return cands.has(c))
		far.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return (a - barn).length_squared() > (b - barn).length_squared())
		start = far[game.rng.randi_range(0, (far.size() - 1) / 2)]
	var f := GrassFireScript.new()
	f.field = true
	game.world.add_child(f)
	f.setup(game, start, tiles)
	game.grass_fires.append(f)
	add_par("field", 0, start)
	game.callout(tr("radio.field"), "t_field", null, f.centre(), true)
	game.visuals_dirty = true
	return true


## Tile c is a crop a field fire may burn.
func _crop_ok(c: Vector2i) -> bool:
	var grid: FireGrid = game.grid
	return grid.field_set.has(c) and grid.can_burn(c, D.Fire.NORMAL) and grid.ever_burned[grid.idx(c)] == 0 \
		and not grid.lawn_set.has(c) and game.vegetation != null and game.vegetation.ripe(c)


## A street runs within `r` tiles of c, so vehicles get close to it.
func _street_within(c: Vector2i, r: int) -> bool:
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if game.grid.is_street(c + Vector2i(dx, dy)):
				return true
	return false


## Tile c is grass a grass fire may burn: plain yard with fuel (no lot, station, water, field, bin, other lawn).
func _lawn_ok(c: Vector2i) -> bool:
	var grid: FireGrid = game.grid
	if not grid.in_bounds(c):
		return false
	var i := grid.idx(c)
	return grid.mat[i] == D.Mat.YARD and grid.bld[i] < 0 and grid.fuel[i] > 0.0 and not grid.lot_set.has(c) \
		and not grid.station_set.has(c) and not grid.water_at.has(c) and not grid.lake_set.has(c) \
		and not grid.field_set.has(c) and not grid.bin_fire_set.has(c) and not grid.lawn_set.has(c) and not grid.pinned.has(c) \
		and not grid.park_set.has(c)


## Grass fire f no longer burns on its lawn: the call is over.
func on_grass_out(f: Node3D) -> void:
	var pay: int = D.MONEY_FIELD if f.field else D.MONEY_GRASS
	game.money += pay
	game.callout(tr("radio.field.out" if f.field else "radio.grass.out") % D.num(pay), "fires_out", null, f.centre())
	game.visuals_dirty = true


## The burnt grass of grass fire f has grown back.
func on_grass_regrown(f: Node3D) -> void:
	game.grass_fires.erase(f)
	f.queue_free()
	game.visuals_dirty = true


## A healthy tree right beside a street snaps and falls across it (Incidents node 3), away from fire,
## other incidents and traffic. False if there is no such tree. `near` (tests): the tree nearest it
## instead of a random one.
func fallen_tree(msg := "", near := Vector2i(-1, -1)) -> bool:
	var grid: FireGrid = game.grid
	var veg = game.vegetation
	if veg == null:
		return false
	var taken := {}
	for k in game.cat_calls:
		taken[k.tile] = true  # never the tree a cat sits in
	var cands: Array = []  # [tile, tree, road, closed tiles]
	for c: Vector2i in veg.trees:
		var tree_node: MeshInstance3D = veg.trees[c]
		if int(veg.tree_state.get(c, 1)) != 0 or not tree_node.visible or taken.has(c) or grid.station_set.has(c) \
				or grid.lot_set.has(c):
			continue
		if not game.test_map and (_fire_within(c, 3) or game.incident_near(c)):
			continue  # (the test map's houses burn for good: there only the tree's own road counts)
		for d in FireGrid.DIRS:
			var road: Vector2i = c + d
			if not grid.in_bounds(road) or not grid.is_street(road) or grid.is_junction(road):
				continue
			var lane: Vector2i = grid.lane_dir(road)
			if lane.x * d.x + lane.y * d.y != 0:
				continue  # the road runs away from the tree: it would fall along it
			var closed := _fall_tiles(c, tree_node, Vector2(d))
			if not closed.is_empty() and _tree_crash_tile(closed).x >= 0:  # room for the crash if it is left
				cands.append([c, tree_node, road, closed])
			break
	if cands.is_empty():
		return false
	var pick: Array = cands[game.rng.randi_range(0, cands.size() - 1)]
	if near.x >= 0:
		for cand in cands:
			if (cand[0] - near).length_squared() < (pick[0] - near).length_squared():
				pick = cand
	var c: Vector2i = pick[0]
	var f := FallenTreeScript.new()
	game.world.add_child(f)
	var tree_node: MeshInstance3D = veg.fell(c)
	f.setup(game, c, tree_node, pick[2], pick[3])
	game.fallen_trees.append(f)
	add_par("fallen")
	game.callout(msg if not msg.is_empty() else tr("radio.fallen_tree"), "t_fallen", null, f.centre(), true)
	game.visuals_dirty = true
	return true


## The road tiles tree tr on tile c would close, falling in direction d: every street tile under its length.
## Empty when any of them may not be closed: a junction, a crossing, the turning circle, a lot, the edge
## road, a hydrant, already closed, or a vehicle on it.
func _fall_tiles(c: Vector2i, tr: MeshInstance3D, d: Vector2) -> Array[Vector2i]:
	var grid: FireGrid = game.grid
	var out: Array[Vector2i] = []
	var h := 3.6
	if tr.mesh:
		h = tr.mesh.get_aabb().end.y * tr.scale.y
	var foot := Vector3(tr.global_position.x, 0.0, tr.global_position.z)
	var dir := Vector3(d.x, 0.0, d.y)
	var s := 0.0
	while s <= h:
		var n: Vector2i = game.world_to_cell(foot + dir * s)
		s += 0.25
		if not grid.in_bounds(n) or not grid.is_street(n) or out.has(n):
			continue
		if grid.is_junction(n) or grid.crossing(n) != 0 or grid.circle_set.has(n) or grid.lot_set.has(n) \
				or grid.blocked_set.has(n) or grid.water_at.has(n) or grid.station_set.has(n):
			return [] as Array[Vector2i]
		if n.x < 3 or n.y < 3 or n.x >= grid.w - 3 or n.y >= grid.h - 3:
			return [] as Array[Vector2i]  # the edge road: tow trucks and traffic come in over it
		if game.vehicle_on(n) or (game.traffic and game.traffic.no_stop.has(n)):
			return [] as Array[Vector2i]
		out.append(n)
	return out


## Fallen tree f was left too long: a car in traffic is sent to drive into it (Car crash node bought).
## The car, or null if there is none now (try again later).
func send_car_into_tree(f: Node3D) -> Node3D:
	if not game.incident_on("fuel_leak") or game.traffic == null:
		return null
	var c := _tree_crash_tile(f.blocked, true)
	if c.x < 0:
		return null
	return game.traffic.send_into_tree(f, c)


## Car `car` from traffic has driven up to fallen tree f: it becomes a crash (one trapped) on its tile,
## nosed into the tree, in its own model and colour. False if its tile is no place for one now.
func crash_at_tree(f: Node3D, car: Node3D) -> bool:
	var grid: FireGrid = game.grid
	var c: Vector2i = car.cell
	var lane: Vector2i = grid.lane_dir(c)
	if lane == Vector2i.ZERO or not f.blocked.has(c + lane) or grid.blocked_set.has(c) or grid.is_junction(c) \
			or game.vehicle_on(c):
		return false
	var w := WreckScript.new()
	game.world.add_child(w)
	game.audio.play_at("crash", game.cell_to_world(c))
	var at: Array[Vector2i] = [c]
	w.setup(game, at, 1, false, {"model": car.model_name, "mat": car.body_mat})  # (clears the car off the tile)
	if not w.models.is_empty():  # the car stands nosed into the tree
		var m: Node3D = w.models[0]
		var yaw: float = atan2(-float(lane.x), -float(lane.y)) + game.rng.randf_range(-0.25, 0.25)
		m.global_transform = Transform3D(Basis(Vector3.UP, yaw), game.cell_to_world(c) + Vector3(lane.x, 0.0, lane.y) * 0.35)
	game.accidents.append(w)
	f.crashed = true
	game.callout(tr("radio.fallen_tree.car_crash"), "crash", null, c, true)
	game.visuals_dirty = true
	return true


## The lane tile a car comes from before running into closed tiles `closed`: just before one of them
## along its lane, a plain road tile (no junction, turning circle, hydrant, closed tile; with
## `free_now`, no vehicle of the station on it). (-1, -1) if there is none.
func _tree_crash_tile(closed: Array[Vector2i], free_now := false) -> Vector2i:
	var grid: FireGrid = game.grid
	for b in closed:
		var lane: Vector2i = grid.lane_dir(b)
		if lane == Vector2i.ZERO:
			continue
		var c: Vector2i = b - lane
		if not grid.in_bounds(c) or not grid.is_street(c) or grid.is_junction(c) or grid.blocked_set.has(c) \
				or closed.has(c) or grid.circle_set.has(c) or grid.water_at.has(c) or grid.lane_dir(c) != lane:
			continue
		if free_now and game.vehicle_on(c):
			continue
		return c
	return Vector2i(-1, -1)


## Fallen tree f is off the road: it is open again (pays).
func on_fallen_cleared(f: Node3D) -> void:
	game.money += D.MONEY_FALLEN
	game.callout(tr("radio.fallen_tree.cleared") % D.num(D.MONEY_FALLEN), "st_ready", null, f.centre())
	game.visuals_dirty = true


## The pieces of fallen tree f are gone: the call is over.
func on_fallen_done(f: Node3D) -> void:
	if game.test_map and game.vegetation:
		game.vegetation.replant(f.tile)  # (the test map: the same tree can fall again)
	game.fallen_trees.erase(f)
	f.queue_free()
	game.visuals_dirty = true


## A house smells of gas (Incidents node 5): a 1-3 storey building clear of fire and other calls, with a
## straight road in front to close and a kerb tile for the valve (gas_leak.gd plan). Its residents wait
## inside. False if there is no such house.
func gas_leak() -> bool:
	var grid: FireGrid = game.grid
	var taken := {}
	for f in game.gas_leaks:
		taken[f.b] = true
	var cands: Array = []  # [building, plan]
	for b in grid.building_names.size():
		if grid.building_destroyed[b] or taken.has(b):
			continue
		var tiles: Array = grid.building_tiles[b]
		if tiles.is_empty() or tiles.any(func(c): return grid.is_burning(c) or game.tile_storeys[grid.idx(c)] >= D.LADDER_STOREYS):
			continue
		if tiles.any(func(c): return grid.station_set.has(c) or grid.lot_set.has(c)):
			continue
		if not game.test_map and (_fire_within(tiles[0], 3) or game.incident_near(tiles[0])):
			continue
		var where: Dictionary = GasLeakScript.plan(game, b)
		if not where.is_empty():
			cands.append([b, where])
	if cands.is_empty():
		return false
	var pick: Array = cands[game.rng.randi_range(0, cands.size() - 1)]
	var b: int = pick[0]
	var tiles: Array = grid.building_tiles[b]
	var people: Array = []
	for k in game.rng.randi_range(D.GAS_RESIDENTS_MIN, D.GAS_RESIDENTS_MAX):
		people.append(game.spawn_victim(VictimScript.Kind.MOBILE, tiles[game.rng.randi_range(0, tiles.size() - 1)]))
	var f := GasLeakScript.new()
	game.world.add_child(f)
	f.setup(game, b, pick[1], people)
	game.gas_leaks.append(f)
	add_par("gas")
	game.callout(tr("radio.gas")
		% [grid.building_names[b], people.size()], "t_gas", null, f.centre(), true)
	game.visuals_dirty = true
	return true


## Gas leak f is safe: everyone out, valve shut, the gas gone (pays).
func on_gas_cleared(f: Node3D) -> void:
	game.money += D.MONEY_GAS
	game.audio.play_at("saved", f.centre(), -4.0)
	game.callout(tr("radio.gas.safe") % D.num(D.MONEY_GAS), "st_ready", null, f.centre())
	game.visuals_dirty = true


## What a crew standing by on tile c shows (mobile_unit.status) when the call it stands at needs nobody any
## more: a green tick, and the way home once driving off can no longer set the gas off. [] elsewhere.
func done_status(c: Vector2i, badge: String) -> Array:
	for f in game.gas_leaks:
		if not is_instance_valid(f) or not f.near(c) or not (f.airing() or f.st == f.St.CLEARED):
			continue
		var green := Color(0.6, 1.0, 0.6)
		if f.level >= D.GAS_SPARK_FROM:
			return ["st_ready", "status.site_done", badge, green]
		return ["home", "status.may_go_home", "st_ready", green]
	return []


## Gas leak f is over (made safe and the cones gone, or the fire after the bang is out).
func on_gas_done(f: Node3D) -> void:
	game.gas_leaks.erase(f)
	f.queue_free()
	game.visuals_dirty = true


## Flooding (Incidents node 9, flood.gd): a burst pipe in a house or a broken hydrant on the street, the
## other one when the first has no place. False if neither fits anywhere.
func flood() -> bool:
	var kinds := [FloodScript.Kind.PIPE, FloodScript.Kind.HYDRANT]
	if game.rng.randf() < 0.5:
		kinds.reverse()
	for k in kinds:
		if _start_flood(k):
			return true
	return false


## A storm flood (a storm call): the rain floods a street dip or a house's cellar, the other one when the
## first has no place. False if neither fits.
func storm_flood(msg := "") -> bool:
	var kinds := [FloodScript.Kind.DIP, FloodScript.Kind.CELLAR]
	if game.rng.randf() < 0.5:
		kinds.reverse()
	for k in kinds:
		if _start_flood(k, msg):
			return true
	return false


## Start a flood of kind k (FloodScript.Kind) somewhere it fits: clear of fire and other calls, with room
## for its water. False if there is no such place.
func _start_flood(k: int, msg := "") -> bool:
	var grid: FireGrid = game.grid
	var n: int = D.FLOOD_MAX_TILES
	if k == FloodScript.Kind.DIP:
		n = D.FLOOD_DIP_TILES
	elif k == FloodScript.Kind.CELLAR:
		n = D.FLOOD_CELLAR_TILES
	var cands: Array = []  # [source, house, stopcock, hydrant]
	match k:
		FloodScript.Kind.PIPE, FloodScript.Kind.CELLAR:
			for b in grid.building_names.size():
				var tiles: Array = grid.building_tiles[b]
				if grid.building_destroyed[b] or tiles.is_empty():
					continue
				if tiles.any(func(c): return grid.is_burning(c) or grid.station_set.has(c) or grid.lot_set.has(c)):
					continue
				var door: Vector2i = FloodScript.door_of(game, tiles)
				if door.x < 0 or not _flood_clear(door):
					continue
				var kerb := Vector2i(-1, -1)
				if k == FloodScript.Kind.PIPE:
					kerb = FloodScript.kerb_near(game, door)
					if kerb.x < 0:
						continue
				cands.append([door, b, kerb, null])
		FloodScript.Kind.HYDRANT:
			for wp in game.water_points:
				if wp.kind != D.Src.HYDRANT or wp.broken or game.outlets_used(wp) > 0 or not _flood_clear(wp.cell):
					continue
				cands.append([wp.cell, -1, wp.cell, wp])
		FloodScript.Kind.DIP:
			for y in grid.h:
				for x in grid.w:
					var c := Vector2i(x, y)
					if not grid.is_street(c) or grid.is_junction(c) or grid.crossing(c) != 0 or grid.water_at.has(c) \
							or not FloodScript.floodable(game, c) or (game.traffic and game.traffic.no_stop.has(c)):
						continue
					if game.rng.randf() < 0.85 or not _flood_clear(c):
						continue  # (a sample of the streets is plenty)
					cands.append([c, -1, Vector2i(-1, -1), null])
	cands.shuffle()
	for cand in cands:
		var order: Array[Vector2i] = FloodScript.spread_order(game, cand[0], n)
		if order.is_empty():
			continue
		var f := FloodScript.new()
		game.world.add_child(f)
		f.setup(game, k, cand[0], order, cand[1], cand[2], cand[3])
		game.floods.append(f)
		add_par("flood")
		if msg == "":
			match k:
				FloodScript.Kind.PIPE:
					msg = tr("radio.flood.pipe") \
						% grid.building_names[cand[1]]
				FloodScript.Kind.HYDRANT:
					msg = tr("radio.flood.hydrant")
				FloodScript.Kind.DIP:
					msg = tr("radio.flood.street")
				FloodScript.Kind.CELLAR:
					msg = tr("radio.flood.cellar") \
						% grid.building_names[cand[1]]
		game.callout(msg, "t_flood", null, f.centre(), true)
		game.visuals_dirty = true
		return true
	return false


## Tile c is free for a flood: no fire within 3 tiles and no other call near (any spot on the test map).
func _flood_clear(c: Vector2i) -> bool:
	if game.test_map:
		return true
	if _fire_within(c, 3) or game.incident_near(c):
		return false
	return not game.floods.any(func(f): return f.near(c))


## Flood f's water is gone (pays).
func on_flood_cleared(f: Node3D) -> void:
	game.money += f.pay
	game.callout(tr("radio.flood.done") % D.num(f.pay), "st_ready", null, f.centre())
	game.visuals_dirty = true


## Flood f is over (the pumps packed up).
func on_flood_done(f: Node3D) -> void:
	game.floods.erase(f)
	f.queue_free()
	game.visuals_dirty = true


## A storm front rolls in (Incidents node 10, storm.gd): rain, lightning and storm calls for a while.
## False if a storm is on already.
func storm() -> bool:
	if game.storm != null:
		return false
	var s := StormScript.new()
	game.world.add_child(s)
	s.setup(game)
	game.storm = s
	game.par_time += D.STORM_RAMP + D.STORM_TIME + D.STORM_CLEAR
	game.callout(tr("radio.storm"), "t_storm", null, null, true)
	game.visuals_dirty = true
	return true


## The storm s has passed and the sky is clear again.
func on_storm_over(s: Node3D) -> void:
	if game.storm == s:
		game.storm = null
	s.queue_free()
	game.callout(tr("radio.storm.passed"), "st_ready")


## Lightning strikes a roof (a storm call): one tile of a standing building catches fire, a small fire
## (D.STORM_BOLT_HEAT), past the burning-tile cap. Tall buildings are hit first: the tallest of a few
## picked at random. Away from fire and other calls (the test map: any building not burning).
## The building's index, or -1 if none fits.
func lightning_roof() -> int:
	var grid: FireGrid = game.grid
	var cands: Array[int] = []
	for b in grid.building_names.size():
		var tiles: Array = grid.building_tiles[b]
		if grid.building_destroyed[b] or tiles.is_empty():
			continue
		if tiles.any(func(c): return grid.is_burning(c) or grid.station_set.has(c) or grid.lot_set.has(c) \
				or not grid.can_burn(c, D.Fire.NORMAL)):
			continue
		if not game.test_map and (_fire_within(tiles[0], 3) or game.incident_near(tiles[0])):
			continue
		cands.append(b)
	if cands.is_empty():
		return -1
	var b := cands[game.rng.randi_range(0, cands.size() - 1)]
	for k in 2:  # the tallest of three
		var o := cands[game.rng.randi_range(0, cands.size() - 1)]
		if _storeys(o) > _storeys(b):
			b = o
	var tiles: Array = grid.building_tiles[b]
	var hit: Vector2i = tiles[0]
	for c in tiles:  # the highest part of the roof
		if game.tile_storeys[grid.idx(c)] > game.tile_storeys[grid.idx(hit)]:
			hit = c
	if not grid.ignite(hit, -1, D.STORM_BOLT_HEAT, false, false, true):
		return -1
	add_par("roof")
	game.callout(tr("radio.storm.lightning") % grid.building_names[b], "fire_normal", null, hit, true)
	game.visuals_dirty = true
	return b


## The most storeys of building b.
func _storeys(b: int) -> int:
	var grid: FireGrid = game.grid
	var n := 0
	for c in grid.building_tiles[b]:
		n = maxi(n, game.tile_storeys[grid.idx(c)])
	return n


## The nearest road tile (not a junction) within 2 tiles of c, or (-1, -1).
func _road_beside(c: Vector2i) -> Vector2i:
	var grid: FireGrid = game.grid
	var best := Vector2i(-1, -1)
	var best_d := INF
	for y in range(c.y - 2, c.y + 3):
		for x in range(c.x - 2, c.x + 3):
			var n := Vector2i(x, y)
			if not grid.in_bounds(n) or not grid.is_street(n) or grid.is_junction(n) or grid.station_set.has(n):
				continue
			var d := Vector2(n - c).length()
			if d < best_d:
				best_d = d
				best = n
	return best


func _fire_within(c: Vector2i, r: int) -> bool:
	var grid: FireGrid = game.grid
	for y in range(c.y - r, c.y + r + 1):
		for x in range(c.x - r, c.x + r + 1):
			if grid.in_bounds(Vector2i(x, y)) and grid.intensity[grid.idx(Vector2i(x, y))] > 0.0:
				return true
	return false


## The cat of call k is down with the child: fetched by a crew or the ladder truck (pays), or by itself.
func on_cat_down(k: Node3D) -> void:
	if k.paid:
		game.money += D.MONEY_CAT
		game.callout(tr("radio.cat.rescued") % D.num(D.MONEY_CAT), "st_ready", null, k.centre())


## The child has walked off with the cat: the call is over.
func on_cat_call_done(k: Node3D) -> void:
	game.cat_calls.erase(k)
	k.queue_free()


## The tow trucks took the last car of crash w away: the road is open.
func on_accident_cleared(w: Node3D) -> void:
	game.accidents.erase(w)
	game.accidents_cleared += 1
	game.money += D.MONEY_ACCIDENT_CLEARED
	game.callout(tr("radio.crash.cleared") % D.num(D.MONEY_ACCIDENT_CLEARED), "st_ready", null, w.centre())
	w.queue_free()
	game.visuals_dirty = true


func flareup() -> void:
	var grid: FireGrid = game.grid
	var cand: Array[Vector2i] = []
	for t: Vector2i in game.out_at.keys():
		var i := grid.idx(t)
		var ob := grid.bld[i]
		if game.mission_time - float(game.out_at[t]) > D.FLAREUP_WINDOW or (ob >= 0 and grid.building_destroyed[ob]):
			game.out_at.erase(t)
		elif grid.intensity[i] <= 0.0 and grid.fuel[i] > 0.2 and (ob < 0 or ob != game.last_fire_b):
			cand.append(t)  # never the house of the last fire alarm again
	if cand.is_empty():
		outbreak(0, 0)  # nothing put out lately (but that house): a new fire somewhere else
		return
	var c: Vector2i = cand[game.rng.randi_range(0, cand.size() - 1)]
	game.out_at.erase(c)
	grid.ignite(c, grid.ftype[grid.idx(c)], 0.4, false, false, true)
	add_par("flareup", 0, c)
	var b := grid.bld[grid.idx(c)]
	if b >= 0:
		game.last_fire_b = b
	var where := (tr("radio.where.building") % grid.building_names[b]) if b >= 0 else tr("radio.where.tile") % c
	game.callout(tr("radio.flare_up") % where, "fire_normal", null, c, true)
	game.visuals_dirty = true


## Endless mode: keep at least two alarms queued, each a little sooner and
## (outbreaks) with a few more people inside than the last.
func extend_endless() -> void:
	if not (game.endless or game.demo):
		return
	while game.schedule.size() < 2:
		game.endless_wave += 1
		var last_t: float = float(game.schedule.back().t) if not game.schedule.is_empty() else game.mission_time
		var gap := maxf(D.ENDLESS_MIN_GAP, D.ENDLESS_START_GAP - game.endless_wave * D.ENDLESS_GAP_STEP)
		var ev := {"t": last_t + gap, "gap": gap}  # gap: as planned (t may be pushed later)
		if game.endless_wave % D.ENDLESS_FLAREUP_EVERY == 0:
			ev.kind = "flareup"
		elif game.endless_wave % D.ENDLESS_ACCIDENT_EVERY == 0 and game.incident_on("fuel_leak"):
			ev.kind = "accident"
			ev.trapped = mini(3, 1 + game.endless_wave / 8)
			ev.fire = game.endless_wave % 2 == 0
		elif game.endless_wave % D.ENDLESS_CAR_FIRE_EVERY == 0 and game.incident_on("car_fire"):
			ev.kind = "car_fire"
		elif game.endless_wave % D.ENDLESS_CAT_EVERY == 0 and game.incident_on("cat"):
			ev.kind = "cat"
		elif game.endless_wave % D.ENDLESS_BIN_EVERY == 0 and game.incident_on("bin"):
			ev.kind = "bin"
		elif game.endless_wave % D.ENDLESS_FALLEN_EVERY == 0 and game.incident_on("fallen") and not game.demo:
			# (not behind the menu: the autopilot doesn't clear trees, the road would stay shut)
			ev.kind = "fallen"
		elif game.endless_wave % D.ENDLESS_GRASS_EVERY == 0 and game.incident_on("grass"):
			ev.kind = "grass"
		elif game.endless_wave % D.ENDLESS_GAS_EVERY == 0 and game.incident_on("gas") and not game.demo:
			# (not behind the menu: the autopilot doesn't shut valves, the house would burn on and on)
			ev.kind = "gas"
		elif game.endless_wave % D.ENDLESS_FLOOD_EVERY == 0 and game.incident_on("flood") and not game.demo:
			# (not behind the menu: the autopilot doesn't shut valves or set pumps, the water would stay)
			ev.kind = "flood"
		elif game.endless_wave % D.ENDLESS_STORM_EVERY == 0 and game.incident_on("storm"):
			ev.kind = "storm"
		else:
			ev.kind = "outbreak"
			ev.mobile = mini(D.ENDLESS_MAX_MOBILE, game.rng.randi_range(0, 1) + game.endless_wave / 6)
			ev.trapped = mini(D.ENDLESS_MAX_TRAPPED, (game.endless_wave % 2) + game.endless_wave / 10)
		game.schedule.append(ev)

## High rescue (PLAN.md P12 c): in a building of D.LADDER_STOREYS storeys or more, a trapped person
## waits at a window on an upper floor (HIGH_SHARE of them) when the station has a ladder truck;
## without one they stay inside, within reach of the rescue crews.
const HIGH_SHARE := 0.7


func _place_high(v: Node3D) -> void:
	if v == null or not _has_ladder_truck() or game.rng.randf() >= HIGH_SHARE:
		return
	var i: int = game.grid.idx(v.cell)
	var storeys: int = game.tile_storeys[i] if i < game.tile_storeys.size() else 1
	if storeys < D.LADDER_STOREYS:
		return
	var face := _outside_face(v.cell)
	if face == Vector3.ZERO:
		return
	v.set_high(game.rng.randi_range(D.LADDER_STOREYS, storeys), face)


func _has_ladder_truck() -> bool:
	for t in game.station_vehicles:
		if D.vehicle_kind(t) == "ladder":
			return true
	return false


## Outward direction of one of tile c's outside walls (a road side first), or ZERO if it has none.
func _outside_face(c: Vector2i) -> Vector3:
	var g = game.grid
	var b: int = g.bld[g.idx(c)]
	var other := Vector3.ZERO
	for d in g.DIRS:
		var n: Vector2i = c + d
		if not g.in_bounds(n) or g.bld[g.idx(n)] == b:
			continue
		if g.mat[g.idx(n)] == D.Mat.ROAD:
			return Vector3(d.x, 0, d.y)
		if other == Vector3.ZERO:
			other = Vector3(d.x, 0, d.y)
	return other
