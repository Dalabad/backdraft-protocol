extends Node3D
## Grass fire (a "grass" alarm, Incidents node 4; see D.GRASS_LAWN_TILES and on): an open lawn catches
## fire. Its lawn tiles go into grid.lawn_set, where the fire spreads and burns out fast, so a ring of
## flames moves outward over the grass and leaves it black behind; past the lawn it burns as any fire.
## A troop carrier's rescue crew beats the flames out with fire beaters (rescue_crew.gd, standing next
## to a burning lawn tile, best on grass that is already burnt), engines and the ladder truck fight it
## as any fire. Once no lawn tile burns the call is over (incident_director.on_grass_out pays) and the
## lawn is an ordinary yard again; GRASS_REGROW_TIME seconds later the burnt grass is green again.
## A field fire is the same on a field of ripe crops (`field`, D.FIELD_SHARE): it spreads faster and stays black.
## on_sim_tick(dt) runs it every sim tick (main.gd).

const D = preload("res://scripts/core/game_data.gd")

enum St { BURNING, OUT, DONE }

var game: Node
var grid
var tile := Vector2i.ZERO        # where it started
var lawn: Array[Vector2i] = []   # its lawn tiles
var field := false               # crops, not grass (set before setup)
var st: int = St.BURNING
var _out_for := 0.0


func setup(g: Node, start: Vector2i, tiles: Array[Vector2i]) -> void:
	game = g
	grid = g.grid
	tile = start
	lawn = tiles
	position = game.cell_to_world(start)
	for c in lawn:
		grid.lawn_set[c] = self
	grid.ignite(start, D.Fire.NORMAL, 0.4, true, true, true)


## A lawn tile of this call is burning.
func burning() -> bool:
	if st != St.BURNING:
		return false
	for c in lawn:
		if grid.is_burning(c):
			return true
	return false


## Its burning lawn tiles.
func burning_tiles() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for c in lawn:
		if grid.is_burning(c):
			out.append(c)
	return out


## Where the call shows on the job bar and the edge arrows: the middle of its flames.
func centre() -> Vector3:
	var b := burning_tiles()
	if b.is_empty():
		return position
	var sum := Vector3.ZERO
	for c in b:
		sum += game.cell_to_world(c)
	return sum / b.size()


## A burning lawn tile a crew on tile `at` can reach with its beaters (next to it, corners too) and
## that a beater puts out (not burning oil), the front first (the most grass left); (-1, -1) if none.
func beat_target(at: Vector2i) -> Vector2i:
	var t := beat_targets(at)
	return t[0] if not t.is_empty() else Vector2i(-1, -1)


## Every such tile, the front first.
func beat_targets(at: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var c := at + Vector2i(dx, dy)
			if c == at or not grid.lawn_set.has(c) or grid.lawn_set[c] != self or not grid.is_burning(c):
				continue
			if grid.agent_helps(c, D.Agent.WATER):
				out.append(c)
	out.sort_custom(func(a: Vector2i, b: Vector2i): return grid.fuel[grid.idx(a)] > grid.fuel[grid.idx(b)])
	return out


## The tile from which a crew on tile `from` best beats the flames: next to a burning lawn tile, not
## burning itself and cool enough to stand on; burnt-out grass first (it cannot light again), then the
## nearest. (-1, -1) if there is none.
func stand_tile(from: Vector2i) -> Vector2i:
	var all := stand_tiles(from)
	return all[0] if not all.is_empty() else Vector2i(-1, -1)


## Every such tile, best first (a crew walks to the first it can reach: one inside the ring may be cut off).
func stand_tiles(from: Vector2i) -> Array[Vector2i]:
	var score := {}
	for b in burning_tiles():
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var c := b + Vector2i(dx, dy)
				if score.has(c) or not _can_stand(c):
					continue
				var d: float = Vector2(c - from).length()
				if grid.fuel[grid.idx(c)] > 0.0:
					d += 3.0  # unburnt grass: the fire may come to it
				score[c] = d
	var out: Array[Vector2i] = []
	out.assign(score.keys())
	out.sort_custom(func(a: Vector2i, b: Vector2i): return score[a] < score[b])
	return out


func _can_stand(c: Vector2i) -> bool:
	if not grid.in_bounds(c) or grid.is_burning(c) or grid.heat(c) >= D.CREW_MAX_HEAT:
		return false
	var i: int = grid.idx(c)
	return grid.mat[i] == D.Mat.YARD and not grid.lake_set.has(c) and not grid.water_at.has(c) \
		and not grid.station_set.has(c) and not grid.lot_set.has(c)


## Where a troop carrier parks: the street tile nearest the flames (not a junction), beside the lawn if one is.
func van_spot() -> Vector2i:
	var at: Vector2i = game.world_to_cell(centre())
	var best := tile
	var best_d := INF
	for c in lawn:
		for d in grid.DIRS:
			var n: Vector2i = c + d
			if not grid.is_street(n) or grid.is_junction(n) or grid.blocked_set.has(n):
				continue
			var dd: float = Vector2(n - at).length()
			if dd < best_d:
				best_d = dd
				best = n
	if best_d < INF:
		return best
	for i in grid.mat.size():
		var n: Vector2i = grid.cell_of(i)
		if grid.is_street(n) and not grid.is_junction(n) and not grid.blocked_set.has(n) and Vector2(n - at).length() < best_d:
			best_d = Vector2(n - at).length()
			best = n
	return best


## Every sim tick (main.gd).
func on_sim_tick(dt: float) -> void:
	match st:
		St.BURNING:
			if not burning():
				st = St.OUT
				_release()
				game.incident_dir.on_grass_out(self)
		St.OUT:
			_out_for += dt
			if _out_for >= D.GRASS_REGROW_TIME and not field:
				regrow()


## The burnt grass is green again: the call is gone.
func regrow() -> void:
	if st == St.DONE:
		return
	if st == St.BURNING:
		_release()
	st = St.DONE
	for c in lawn:
		if grid.ever_burned[grid.idx(c)] == 1 and not grid.lawn_set.has(c):
			grid.regrow(c)
	game.incident_dir.on_grass_regrown(self)


## Its lawn is an ordinary yard again (a later fire there burns at the usual pace).
func _release() -> void:
	for c in lawn:
		if grid.lawn_set.get(c) == self:
			grid.lawn_set.erase(c)
