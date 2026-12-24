extends RefCounted
## What the player has to do next in the tutorial's current task (tutorial.gd): step() names it and says
## what there is to click for it. The guide hand (hud.gd) points there and the mouse-only task's card
## (tutorial_view.gd) says it, both from the same step. Worked out from the game as it is now, so it goes
## back a step as well: another vehicle picked, or one called home while its fire still burns.
## Everything is looked up when asked: the job bar and the skill trees rebuild their buttons.

const D = preload("res://scripts/core/game_data.gd")

const SIDE := 0.5       # tiles beside a wreck's middle that a tap still takes for the wreck (camera_input.wreck_under)
const STREET_NEAR := 4  # tiles round a fire looked over for a street to send the engine to

var tut: RefCounted  # tutorial.gd
var game: Node


func _init(t: RefCounted) -> void:
	tut = t
	game = t.game


## The current step: {"name", "at"}. name: "pick" (a vehicle), "agent", "crew", "send", "home", "press" (a
## button), "work" (under way, nothing to click), "back" (going home); "" when the task needs no click. at:
## the button (Control) or the spot in the city (Vector3) to click, null when there is nothing to click.
func step() -> Dictionary:
	var hud: Node = game.hud
	var e: Node3D = tut.engine()
	var c: Node3D = tut.carrier()
	match tut.task:
		"edge_arrow":
			var fire = tut._fire_point(game.tutorial_fire)
			if fire != null and hud.fire_indicators.arrow_at(fire) != null:  # (in plain view there is no arrow to click)
				return _to("press", fire)
		"select_engine":
			if e != null:
				return _pick(e)
		"send_engine", "fire_out":  # any agent helps on a house fire
			if e != null:
				return _fight(e, game.tutorial_fire, e.agent)
		"foam":
			if e != null:
				return _fight(e, game.tutorial_fire, D.Agent.FOAM)
		"home":
			if e != null:
				return _home(e)
		"pause":
			return _to("press", hud.play_controls.pause_button)
		"slowmo":
			return _to("press", hud.play_controls.slow_button)
		"fast_forward":
			return _to("press", hud.play_controls.ff_button)
		"mouse_only":
			if e != null:
				if tut.fire_out(tut.state.fire):
					return _home(e)
				return _fight(e, tut.state.fire, D.Agent.WATER, false)  # the last fire may have left it on foam
		"rescue":
			var v = tut.state.get("victim")
			if c != null and v != null and is_instance_valid(v):
				return _bring_crew(c, _saving(c, v), func() -> Vector3: return _person(v))
		"role":
			if c != null:
				return _to("crew", hud.play_controls.role_buttons[1]) if _picked(c) else _pick(c)
		"crash":
			var w = tut.state.get("wreck")
			if w != null and is_instance_valid(w):
				return _crash(e, c, w)
		"bin":
			var f = tut.state.get("bin")
			if f != null and is_instance_valid(f) and f.burning():
				return _bin(e, c, f)
		"trees_open":
			return _open_trees()
		"tree_node":
			return _pick_node()
	return _to("", null)


func _to(name: String, at: Variant) -> Dictionary:
	return {"name": name, "at": at}


# ---------------------------------------------------------------- vehicles

## Vehicle v is selected and its buttons show (the shop takes their place while it is open).
func _picked(v: Node3D) -> bool:
	return game.selected == v and not game.hud.shop_panel.visible


func _pick(v: Node3D) -> Dictionary:
	return _to("pick", game.hud.job_bar.card(v.bay))


func _home(v: Node3D) -> Dictionary:
	if tut._going_home(v):
		return _to("back", null)
	return _to("home", game.hud.play_controls.home_button) if _picked(v) else _pick(v)


## Engine e puts out the fire on `tiles` with `agent`.
func _fight(e: Node3D, tiles: Array, agent: int, agent_first := true) -> Dictionary:
	return _use_engine(e, agent, tut.fire_out(tiles) or e.sent_to(tiles), func() -> Vector3: return _flames(e, tiles), agent_first)


## Engine e has to work with `agent` at the spot `at` gives; `sent`: it is there or on its way.
## agent_first: the agent is switched before it is sent, else once it is under way.
func _use_engine(e: Node3D, agent: int, sent: bool, at: Callable, agent_first := true) -> Dictionary:
	var wrong: bool = e.agent != agent
	if sent and not wrong:
		return _to("work", null)
	if not _picked(e):
		return _pick(e)
	if wrong and (sent or agent_first):
		return _to("agent", game.hud.play_controls.agent_buttons[agent])
	return _to("send", at.call())


## Carrier c has to bring its rescue crew to the spot `at` gives; `sent`: they are there or on their way.
func _bring_crew(c: Node3D, sent: bool, at: Callable) -> Dictionary:
	if sent:
		return _to("work", null)
	if not _picked(c):
		return _pick(c)
	if game.station_mgr.wanted_role(c) != "rescue":
		return _to("crew", game.hud.play_controls.role_buttons[0])
	return _to("send", at.call())


## Carrier c's crew, or null while it has none.
func _crew_of(c: Node3D) -> Node3D:
	var crew = c.dropped
	return crew if crew != null and is_instance_valid(crew) and crew.alive else null


## Carrier c's crew is going for person v, or will once they are back on board.
func _saving(c: Node3D, v: Node3D) -> bool:
	if c.at_home or c.returning:
		return false
	var crew := _crew_of(c)
	return c.pending_victim == v or (crew != null and not crew.returning \
		and (crew.get("target_victim") == v or crew.get("cutting") == v or crew.get("carrying") == v))


# ---------------------------------------------------------------- incidents

## The carrier's crew for the people in the wreck, then the engine's foam for the spilt fuel.
func _crash(e: Node3D, c: Node3D, w: Node3D) -> Dictionary:
	var at := func() -> Vector3: return _wreck(w)
	if c != null:
		for v in w.victims:
			if is_instance_valid(v) and v.is_active() and not _saving(c, v):
				return _bring_crew(c, false, at)
	if e != null and w.spills_left() > 0:
		var fuel: Array = w.spills.filter(func(t: Vector2i) -> bool: return game.grid.spill_set.has(t))
		return _use_engine(e, D.Agent.FOAM, e.sent_to(fuel), at)
	return _to("work", null)


## Either vehicle does for a bin: the one selected, else the carrier unless its crew is carrying someone or
## set to attack.
func _bin(e: Node3D, c: Node3D, f: Node3D) -> Dictionary:
	if (e != null and e.sent_to([f.tile])) or (c != null and _crew_at_bin(c, f)):
		return _to("work", null)
	var crew := _crew_of(c) if c != null else null
	var free: bool = crew != null and crew.get("carrying") == null and game.station_mgr.wanted_role(c) == "rescue"
	if e != null and (not free or game.selected == e):
		var agent: int = e.agent if game.grid.agent_helps(f.tile, e.agent) else D.Agent.WATER
		return _fight(e, [f.tile], agent)
	if not free:
		return _to("", null)
	return _bring_crew(c, false, func() -> Vector3: return _clear([f.centre() + Vector3(0.0, 0.5, 0.0), f.top(), f.centre()]))


## Carrier c's crew stands next to bin f or is heading there.
func _crew_at_bin(c: Node3D, f: Node3D) -> bool:
	var crew := _crew_of(c)
	if crew == null or c.at_home or c.returning or crew.returning or crew.get("ride_dest") == null:
		return false
	var to: Vector2i = crew.cell if crew.path.is_empty() else crew.goal
	if crew.riding != null or crew.boarding != null:
		to = crew.ride_dest
	return maxi(absi(to.x - f.tile.x), absi(to.y - f.tile.y)) <= 1


# ---------------------------------------------------------------- where to click in the city

## The tile a click on world point p sends the selected unit to, (-1, -1) if it picks a unit standing there.
func _click_cell(p: Vector3) -> Vector2i:
	var at: Vector2 = game.camera.unproject_position(p)
	return Vector2i(-1, -1) if game.view.unit_under(at) != null else game.view.order_cell(game.selected, at)


## The first of `spots` (world) where a click picks no unit of ours, else the first.
func _clear(spots: Array) -> Vector3:
	for p: Vector3 in spots:
		if game.view.unit_under(game.camera.unproject_position(p)) == null:
			return p
	return spots[0]


## Where a click sends engine e to the fire on `tiles`: its flames, or a street next to them while a
## building hides them or one of our units stands in front.
func _flames(e: Node3D, tiles: Array) -> Vector3:
	var grid: RefCounted = game.grid
	var burning: Array = tiles.filter(func(t: Vector2i) -> bool: return grid.is_burning(t))
	for t: Vector2i in burning:
		for fl: Array in game.fire_vis.flames_of(grid.idx(t), game.camera.global_basis.z):
			var p: Vector3 = fl[0] + Vector3(0.0, float(fl[1]) * 0.5, 0.0)
			if _click_cell(p) in burning:
				return p
	for t: Vector2i in burning:
		var streets: Array[Vector2i] = []
		for y in range(t.y - STREET_NEAR, t.y + STREET_NEAR + 1):
			for x in range(t.x - STREET_NEAR, t.x + STREET_NEAR + 1):
				var n := Vector2i(x, y)
				if grid.is_street(n) and not grid.blocked_set.has(n) and e._reaches_from(n, t):
					streets.append(n)
		streets.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return (a - t).length_squared() < (b - t).length_squared())
		for n in streets:
			if _click_cell(game.cell_to_world(n)) == n:
				return game.cell_to_world(n)
	return game.cell_to_world(tiles[0])


## The badge of person v (over the roof of the house they are in), or where they stand while it is hidden.
func _person(v: Node3D) -> Vector3:
	return v.badge.global_position if v.badge != null and v.badge.visible else v.global_position


## Wreck w: its middle, or a spot on one of its cars beside the crew at work there.
func _wreck(w: Node3D) -> Vector3:
	var spots: Array = [w.centre()]
	var side: Vector3 = game.camera.global_basis.x * SIDE * game.TILE
	for t: Vector2i in w.tiles:
		if game.grid.blocked_set.has(t):
			var p: Vector3 = game.cell_to_world(t) + Vector3(0.0, 0.6, 0.0)
			spots.append_array([p, p - side, p + side])
	return _clear(spots)


# ---------------------------------------------------------------- skill trees

## The skill trees are in the menu behind the round button top left.
func _open_trees() -> Dictionary:
	var hud: Node = game.hud
	return _to("press", hud.menu_trees_button if hud.hud_menu.visible else hud.menu_button)


## A picture in the trees, Unlock while it can be bought (one is enough: what is spent stays spent), then the
## page's back button: the task ends once it is closed.
func _pick_node() -> Dictionary:
	var trees: Control = game.hud.skill_trees
	if not trees.visible:
		return _open_trees()
	if tut.state.picked or trees.selected != tut.state.base:
		var buys: bool = game.career.nodes.size() == tut.state.owned and game.career.unlock_block(trees.selected) == ""
		return _to("press", trees.unlock_button if buys else trees.back_button)
	var best := ""
	for t in D.TREES:
		for nd in t.nodes:
			var id: String = nd.id
			if id == tut.state.base or not trees.buttons.has(id):
				continue
			var block: String = game.career.unlock_block(id)
			if block == "":
				return _to("press", trees.buttons[id])
			if best == "" or (block == "stars" and game.career.unlock_block(best) != "stars"):  # next in line, else any
				best = id
	return _to("press", trees.buttons.get(best))
