extends RefCounted
## Autopilot: drives the station's vehicles like a sensible player. Used by the
## balance bot (tests) and by the city running behind the main menu (no growth there).
##   Autopilot.think(game)          once a second or so

const D = preload("res://scripts/core/game_data.gd")
const FireGrid = preload("res://scripts/core/fire_grid.gd")
const VictimScript = preload("res://scripts/units/victim.gd")
const MobileUnitScript = preload("res://scripts/units/mobile_unit.gd")
## _engine_spot looks for water at this many of the best parking spots (hydrant_plan.gd counts on it).
const WATER_TRIES := 12


## A simple sensible player with the station's own vehicles: each idle engine goes to
## the nearest fire site nobody covers, carriers bring their crew to trapped victims.
## It grows the station with what it earns (next bay, then an engine for it).
static func think(game: Node, grow := true) -> void:
	var g: FireGrid = game.grid
	var sites := {}
	for i in g.intensity.size():
		if g.intensity[i] > 0.0:
			var key: int = g.bld[i]
			if not sites.has(key):
				sites[key] = []
			(sites[key] as Array).append(g.cell_of(i))
	for c in g.spill_set:  # crash spills: a foam job (key -2)
		if not g.is_burning(c):
			if not sites.has(-2):
				sites[-2] = []
			(sites[-2] as Array).append(c)
	var engines: Array = game.units.filter(func(u): return is_instance_valid(u) and u.alive and u.kind == MobileUnitScript.Kind.ENGINE)
	var covered := {}
	for e in engines:
		if e.at_home or e.returning:
			continue
		var at: Vector2i = e.park if e.park.x >= 0 else e.cell
		for key in sites:
			for c in sites[key]:
				if Vector2(c - at).length() <= D.ENGINE_RANGE:
					covered[key] = int(covered.get(key, 0)) + 1
					break
	for e in engines:
		if e.returning or e.backing > 0:
			continue
		var at: Vector2i = e.park if e.park.x >= 0 else e.cell
		# On scene: match the agent to the fire in reach (like a player reading the smoke).
		var near: Vector2i = g.find_target(at, D.ENGINE_RANGE)
		if not e.at_home and near.x >= 0 and g.ftype[g.idx(near)] != e.agent and e.path.is_empty():
			e.set_agent(g.ftype[g.idx(near)])
		if not e.at_home and near.x < 0 and e.path.is_empty() and g.find_target(at, D.ENGINE_RANGE, D.Agent.FOAM).x >= 0:
			e.set_agent(D.Agent.FOAM)  # only a spill in reach
			near = g.find_target(at, D.ENGINE_RANGE, D.Agent.FOAM)
		var busy: bool = not e.at_home and near.x >= 0
		if busy or (not e.at_home and not e.path.is_empty()):
			continue
		var best_key = null
		var best_d := INF
		for key in sites:
			var need := 1 if (sites[key] as Array).size() <= 4 else 2
			if int(covered.get(key, 0)) >= need:
				continue
			var d := Vector2((sites[key] as Array)[0] - at).length()
			if d < best_d:
				best_d = d
				best_key = key
		if best_key == null:
			if not e.at_home and sites.is_empty() and game.accidents.is_empty():
				e.order_return()
			continue
		var spot := _engine_spot(game, sites[best_key])
		e.set_agent(D.Agent.FOAM if best_key == -2 else _site_agent(game, sites[best_key]))
		if spot.x >= 0 and e.order_move(spot):
			covered[best_key] = int(covered.get(best_key, 0)) + 1
	for v in game.victims:
		if v.kind != VictimScript.Kind.TRAPPED or not v.is_active():
			continue
		var high: bool = v.needs_ladder()  # up at a window: only a ladder truck goes for them
		var taken := false
		for u in game.units:
			if u.kind == MobileUnitScript.Kind.CREW and (u.target_victim == v or u.carrying == v):
				taken = true
		if taken:
			continue
		for u in game.units:
			if u.kind != MobileUnitScript.Kind.CREW or u.target_victim != null or u.carrying != null:
				continue
			if u.riding != null and (u.riding.ladder != null) != high:
				continue
			if u.riding != null and u.riding.st == u.riding.St.HOME:
				if u.riding.order_move(v.cell, v):
					u.target_victim = v
					break
			elif u.riding == null and u.boarding == null and not high and u.order_rescue(v):
				break
	# Grow the station: a bay when it can be afforded, then an engine for it.
	if not grow:
		return
	for k in game.station_mgr.bays_built():
		if game.station_vehicles[k] == "" and game.money >= D.VEHICLE_INFO["engine"].cost:
			game.station_mgr.buy_vehicle(k, "engine")
	var cost: int = game.station_mgr.next_bay_cost()
	if cost >= 0 and game.money >= cost + D.VEHICLE_INFO["engine"].cost:
		game.station_mgr.build_bay()


## The agent for most of a fire site's tiles.
static func _site_agent(game: Node, tiles: Array) -> int:
	var counts := [0, 0, 0]
	for c in tiles:
		counts[game.grid.ftype[game.grid.idx(c)]] += 1
	var best := 0
	for k in 3:
		if counts[k] > counts[best]:
			best = k
	return best


## Road or yard tile in deck-gun range of most of the site's tiles, near enough to hit
## them, preferring one with a water source in hose reach.
## Tiles in `avoid` are skipped (a second engine parks elsewhere).
static func _engine_spot(game: Node, tiles: Array, avoid: Array = []) -> Vector2i:
	var g: FireGrid = game.grid
	var cands: Array = []
	for i in g.mat.size():
		var c := g.cell_of(i)
		if g.mat[i] == D.Mat.BUILDING or game.fire_close(c) or g.lot_set.has(c) or g.lake_set.has(c) \
				or g.blocked_set.has(c) or g.spill_set.has(c) or not game.lot_ok(c):
			continue
		var cov := 0
		var near := 99.0
		for t in tiles:
			var d := Vector2(c - (t as Vector2i)).length()
			near = minf(near, d)
			if d <= D.ENGINE_RANGE - 1.0:
				cov += 1
		if cov == 0 or near < 1.5:
			continue
		var road := 2.0 if g.mat[i] == D.Mat.ROAD else 0.0
		if g.park_set.has(c):
			road = 2.25  # a free spot in a parking lot: off the road, where it blocks nobody
		elif g.is_street(c) and game.traffic and (game.traffic.kerb_car_near(c) != null or game.traffic.car_blocks(c)):
			road = 0.5  # a car stands there right now: a lot spot (or yard) beats squeezing in
		cands.append([cov * 10.0 - near + road, c])
	cands.sort_custom(func(a, b): return a[0] > b[0])
	for cand in cands.slice(0, WATER_TRIES):
		if not (cand[1] in avoid) and not game.find_supply(cand[1], null, true).is_empty():
			return cand[1]
	for cand in cands:
		if not (cand[1] in avoid):
			return cand[1]
	return Vector2i(-1, -1)
