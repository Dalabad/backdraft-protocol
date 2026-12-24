extends RefCounted
## The onboarding tutorial (FIREGAME-146): interview scenes (tutorial_view.gd plays them full
## screen or picture-in-picture) and, between them, small tasks the player does in a practice
## shift that is never saved. Runs tutorial_steps.gd STEPS in order; each task sets up what it
## needs (a fire, a person at a window, a crash ...) and checks every frame whether the player
## has done it. A key or the mouse both count. Holds `game` (main.gd).
##
## The task a scene explains is set up when that scene starts and counts from then: done
## while it is still being explained, the tutorial goes straight on past it. At the start of
## each chapter whatever the last one left burning goes out (and its people and wrecks go).
##
## While a scene plays, fires, people and wrecks wait (main.gd stops the fire simulation;
## vehicles and the city move on, flames still flicker), except in "live" scenes; through
## the camera chapter they wait during the tasks too, so the tour's incidents stay as they
## are. No alarms come: the tutorial brings every incident itself, one at a time (the camera
## tour's next stop appears once the last one is explained). Its fires never spread
## (fire_grid.gd contained).

const D = preload("res://scripts/core/game_data.gd")
const Steps = preload("res://scripts/core/tutorial_steps.gd")
const Guide = preload("res://scripts/core/tutorial_guide.gd")
const FireGrid = preload("res://scripts/core/fire_grid.gd")
const VictimScript = preload("res://scripts/units/victim.gd")

## Tasks that bring an incident with them (it ends fast forward, like an alarm).
const INCIDENT_TASKS := ["camera_tour", "edge_arrow", "foam", "mouse_only", "rescue", "crash", "bin"]
const PAUSE_SCALE := 0.001     # time scale for "paused" while a scene plays (0 would stop its video too)
## Incidents the tutorial brings whether or not the player has unlocked them (main.incident_on).
const INCIDENTS := ["fuel_leak", "bin"]
const REACH_FRACTION := 0.16   # camera tour: a stop counts as reached within this share of the screen of the centre
const FIRE_NEAR := Vector2(6.0, 12.0)   # tiles from the station gate for the tutorial's house fires
const BARE_DONE := 2.0         # seconds without an arrow to click that complete the edge arrow task
const TOUR := ["fire", "victim", "crash"]   # the camera tour's stops, in order
const ZOOM_DONE := 4.0         # cam_zoom change that completes the zoom task
const TURN_DONE := 0.35        # camera turn (radians) that completes the turn task

var game: Node
var active := false
var index := -1               # current entry in Steps.STEPS
var scene: Dictionary = {}    # the scene playing (empty during a task)
var scene_left := 0.0         # seconds left of a placeholder scene
var task := ""                # the task being done, or set up early by the scene explaining it
var state := {}               # the task's own state
var task_early := false       # `task` belongs to the next step (set up when its scene began)
var task_done := false        # ... and was done while the scene still played
var chapter := ""             # chapter of the last scene ("1" for 1.4)
var last_house := -1          # the building last set on fire (the next fire picks another)
var keys_used := false        # a key was pressed during the current task (the mouse-only task)
var arrow_clicked := false    # fire_indicators.gd: an edge arrow was clicked
var view: Control             # tutorial_view.gd (set by hud.gd)
var guide: Guide              # what to do next in the task, and where to click for it


func _init(g: Node) -> void:
	game = g
	guide = Guide.new(self)


## A fresh practice station on an Easy day in Elm Park, no alarms; then the first scene.
func start() -> void:
	game.practice = true
	game.bank = D.START_BANK
	game.station_vehicles.assign(D.START_VEHICLES)
	game.district = "elm"
	game.time_of_day = 0
	game.endless = false
	game.start_mission(0, -1)
	game.schedule.clear()
	game.grid.contained = true  # a fire waits for the player: it never spreads or burns a house down
	game.endless = true  # nothing scheduled must not count as "all clear": the shift only ends with the tutorial
	active = true
	index = -1
	chapter = ""
	last_house = -1
	task = ""
	task_early = false
	task_done = false
	_next()


func stop() -> void:
	if not active:
		return
	active = false
	scene = {}
	task = ""
	state = {}
	task_early = false
	task_done = false
	if view:
		view.refresh()


## Leave the tutorial for the main menu (the player's own station comes back).
func finish() -> void:
	stop()
	game.endless = false
	game.hud.show_menu()


## The game holds still now (main.gd).
func holding() -> bool:
	if not active:
		return false
	if not scene.is_empty():
		return not scene.get("live", false)
	return task in ["camera_tour", "zoom", "turn", "edge_arrow"]


## A scene (or its replay) is on screen (main.gd: a pause then keeps its video going).
func playing_scene() -> bool:
	return active and (not scene.is_empty() or replaying())


## The player watches the last scene again during a task (tutorial_view.gd replay).
func replaying() -> bool:
	return view != null and view.replaying


## Every frame, in real seconds (main.gd _process).
func tick(real_dt: float) -> void:
	if not active:
		return
	if not game.in_mission():
		stop()
		return
	if game.hud.settings_panel.visible:
		return  # its pause is not the player doing the pause task
	if not scene.is_empty():
		if view == null or not view.playing_video():
			scene_left -= real_dt
			# A full-screen scene waits for Weiter (tutorial_view.gd); a PiP scene moves on.
			if scene_left <= 0.0 and scene.get("mode", Steps.PIP) != Steps.FULL:
				end_scene()
				return
		# The task being explained already counts (the tour's stops only once it has begun).
		if task_early and not task_done and task != "camera_tour":
			_check_task()
		return
	if task == "edge_arrow" and _no_arrow():
		state.bare = float(state.get("bare", 0.0)) + real_dt
	if task != "":
		_check_task()


## The fire has no arrow to click: it is already in plain view (zoomed far out, say), or arrows are switched off.
func _no_arrow() -> bool:
	var arrows: Control = game.hud.fire_indicators
	var at = _fire_point(state.fire)
	return arrows.visible and (at == null or arrows.arrow_at(at) == null)


## The scene is over (its video ended, its placeholder time ran out, or it was skipped).
func end_scene() -> void:
	if scene.is_empty():
		return
	var was_sub: bool = state.has("sub")
	scene = {}
	if was_sub:
		state.erase("sub")
		_tour_stop_done()
		if view:
			view.refresh()
		return
	_next()


## Esc and the skip button.
func skip() -> void:
	if not scene.is_empty():
		end_scene()


## Keys typed during a task (main.gd _unhandled_input); true when the tutorial used the event.
func note_input(event: InputEvent) -> bool:
	if not active or game.hud.settings_panel.visible:  # Esc closes Settings first
		return false
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_ESCAPE and not scene.is_empty():
			skip()
			return true
		if event.physical_keycode == KEY_ESCAPE and replaying():
			view.end_replay()
			return true
		if task != "":
			keys_used = true
	return false


func _next() -> void:
	index += 1
	scene = {}
	if index >= Steps.STEPS.size():
		finish()
		return
	var step: Dictionary = Steps.STEPS[index]
	if task_early and step.get("task", "") == task:
		# Set up while its scene played: done already, or carry on with it now.
		task_early = false
		keys_used = false
		if task_done:
			task_done = false
			_next()
			return
		if view:
			view.refresh()
		return
	task = ""
	state = {}
	task_early = false
	task_done = false
	keys_used = false
	if step.has("scene"):
		var ch := String(step.scene).get_slice(".", 0)
		if chapter != "" and ch != chapter:
			_clear_incidents()
		chapter = ch
		if step.get("setup", "") == "house_fire":
			game.incident_dir.normal_speed()
			game.tutorial_fire = _light_house(_house_out_of_view(), D.Fire.NORMAL)
		var after: Dictionary = Steps.STEPS[index + 1] if index + 1 < Steps.STEPS.size() else {}
		if after.has("task"):
			task = after.task
			task_early = true
			_setup_task(after)
		_play(step)
	else:
		task = step.task
		_setup_task(step)
	if view:
		view.refresh()


func _play(step: Dictionary) -> void:
	scene = step
	scene_left = float(step.secs)
	if view:
		view.play(step)


func _done() -> void:
	if not scene.is_empty() and task_early:
		task_done = true  # done while still being explained: skipped once the scene is over
		if view:
			view.refresh()
		return
	_next()


# ---------------------------------------------------------------- tasks

func engine() -> Node3D:
	return game.station_mgr.bay_vehicle(0)


func carrier() -> Node3D:
	return game.station_mgr.bay_vehicle(1)


func _setup_task(step: Dictionary) -> void:
	if task in INCIDENT_TASKS:
		game.incident_dir.normal_speed()
	match task:
		"camera_tour":
			state.scenes = step.get("scenes", [])
			state.k = -1
			_next_stop()
		"zoom":
			state.base = game.cam_zoom
		"turn":
			state.base = game.camera.rotation.y
		"edge_arrow":
			arrow_clicked = false
			state.fire = _light_house(_house_out_of_view(), D.Fire.NORMAL)
		"fire_out":
			pass
		"foam":
			var e := engine()
			var near: Vector2i = game.world_to_cell(e.global_position) if e else game.station_gate()
			game.tutorial_fire = _light_house(_house_near(near, 1.0, 6.0), D.Fire.OIL)
		"mouse_only":
			state.fire = _light_house(_house_near(game.station_gate(), FIRE_NEAR.x, FIRE_NEAR.y), D.Fire.NORMAL)
		"rescue":
			var b := _house_near(game.station_gate(), FIRE_NEAR.x, FIRE_NEAR.y)
			if b >= 0:
				var tiles: Array = game.grid.building_tiles[b]
				state.victim = game.spawn_victim(VictimScript.Kind.TRAPPED, tiles[0])
		"role":
			pass
		"crash":
			if game.incident_dir.accident(1, true):
				state.wreck = game.accidents.back()
		"bin":
			if game.incident_dir.bin_fire():
				state.bin = game.bin_fires.back()
		"trees_open":
			game.career.add_first_star()
		"tree_node":
			state.base = game.hud.skill_trees.selected
			state.picked = false
			state.owned = game.career.nodes.size()
	if task == "edge_arrow":
		game.tutorial_fire = state.fire


func _check_task() -> void:
	match task:
		"camera_tour":
			_check_tour()
		"zoom":
			if absf(game.cam_zoom - float(state.base)) >= ZOOM_DONE:
				_done()
		"turn":
			if absf(wrapf(game.camera.rotation.y - float(state.base), -PI, PI)) >= TURN_DONE:
				_done()
		"edge_arrow":
			if arrow_clicked or float(state.get("bare", 0.0)) >= BARE_DONE:
				_done()
		"select_engine":
			if game.selected != null and game.selected == engine():
				_done()
		"send_engine":
			var e := engine()
			if e != null and not e.at_home:
				_done()
		"fire_out":
			if fire_out(game.tutorial_fire):
				_done()
		"foam":
			var e := engine()
			if e != null and e.agent == D.Agent.FOAM and fire_out(game.tutorial_fire):
				_done()
		"home":
			if _going_home(engine()):
				_done()
		"pause":
			if game.paused:
				game.paused = false
				_done()
		"slowmo":
			if game.manual_slow:
				game.manual_slow = false
				_done()
		"fast_forward":
			if game.fast_forward:
				game.fast_forward = false
				_done()
		"mouse_only":
			# Sent home, its crews pack up first: the task (and its card) waits until it drives off.
			var e := engine()
			if fire_out(state.fire) and e != null and (e.returning or e.at_home):
				_done()
		"rescue":
			var v = state.get("victim")
			if _gone(v) or v.is_out() or v.st == VictimScript.St.SAVED:
				_done()
		"role":
			var c := carrier()
			if c != null and game.station_mgr.wanted_role(c) == "attack":  # (a busy crew switches once it is free)
				# The crash that follows needs the rescue crew again: switch back on board.
				game.station_mgr.request_role(c, "rescue")
				_done()
		"crash":
			var w = state.get("wreck")
			if _gone(w) or (w.trapped_left() == 0 and w.spills_left() == 0):
				_done()
		"bin":
			var f = state.get("bin")
			if _gone(f) or not f.burning():
				_done()
		"trees_open":
			if game.hud.skill_trees.visible:
				_done()
		"tree_node":
			# A picture tapped, then the trees closed (Esc or the close button).
			var st: Control = game.hud.skill_trees
			if st.selected != state.base:
				state.picked = true
			if state.picked and not st.visible:
				_done()


## n has left the map (or never came).
func _gone(n: Variant) -> bool:
	return n == null or not is_instance_valid(n) or (n as Node).is_queued_for_deletion()


## The engine is on its way home, home, or packing up to go home.
func _going_home(e: Node3D) -> bool:
	return e != null and (e.returning or e.at_home or e.pending == e.order_return)


## Where the guide hand points: a button (Control) or a spot in the city (Vector3); null while a scene
## plays or there is nothing to click. (Finding the camera tour's stops is the task: the edge arrow on the
## view shows the way.)
func target() -> Variant:
	if not active or task == "" or not scene.is_empty():
		return null
	return guide.step().at


## The camera tour's next stop (world), for the view's edge arrow; null when none.
func tour_target() -> Variant:
	if task != "camera_tour" or not scene.is_empty():
		return null
	var stop: Dictionary = state.get("stop", {})
	return stop.get("pos")


# ---------------------------------------------------------------- camera tour

## The next stop of the tour appears (state.k: its place in TOUR); one that finds no place
## on the map is left out. state.stop is empty once the tour is over.
func _next_stop() -> void:
	state.stop = {}
	while state.stop.is_empty() and state.k + 1 < TOUR.size():
		state.k += 1
		state.stop = _make_stop(TOUR[state.k])


## Sets up a stop: a house fire, a person at a window or a crash. {} if there is no place for it.
func _make_stop(kind: String) -> Dictionary:
	var gate: Vector2i = game.station_gate()
	match kind:
		"fire":
			# The view already looks at the station: a house the player still has to move to, if there is one.
			var in_reach: Array = range(game.grid.building_names.size()).filter(func(k: int) -> bool:
				return _reached(_fire_point(game.grid.building_tiles[k])))
			var b := _house_near(gate, 5.0, 9.0, in_reach)
			if b < 0:
				b = _house_near(gate, 9.0, 13.0, in_reach)
			var tiles := _light_house(b if b >= 0 else _house_near(gate, 5.0, 9.0), D.Fire.NORMAL)
			if not tiles.is_empty():
				return {"kind": kind, "tiles": tiles, "pos": _fire_point(tiles)}
		"victim":
			var b := _house_near(gate, 9.0, 14.0, [last_house])
			if b >= 0:
				var v: Node3D = game.spawn_victim(VictimScript.Kind.TRAPPED, game.grid.building_tiles[b][0])
				return {"kind": kind, "node": v, "pos": v.global_position}
		"crash":
			if game.incident_dir.accident(1, false):
				var w: Node3D = game.accidents.back()
				return {"kind": kind, "node": w, "pos": w.centre()}
	return {}


## World point `at` lies in the circle round the middle of the screen where a stop counts as reached.
func _reached(at: Vector3) -> bool:
	var p: Vector2 = game.camera.unproject_position(at)
	var vp: Vector2 = game.get_viewport().get_visible_rect().size
	return p.distance_to(vp * 0.5) <= REACH_FRACTION * minf(vp.x, vp.y) * 2.0


func _check_tour() -> void:
	var stop: Dictionary = state.stop
	if stop.is_empty():
		_done()
		return
	if _reached(stop.pos):
		var scenes: Array = state.scenes
		var k: int = state.k
		if k < scenes.size() and Steps.SUB_SCENES.has(scenes[k]):
			state.sub = true
			_play(Steps.SUB_SCENES[scenes[k]])
			if view:
				view.refresh()
		else:
			_tour_stop_done()


## The stop's scene is over: its incident goes, and only now the next one appears.
func _tour_stop_done() -> void:
	if not state.stop.is_empty():
		_remove_stop(state.stop)
	_next_stop()
	if state.stop.is_empty():
		_done()


func _remove_stop(s: Dictionary) -> void:
	match s.kind:
		"fire":
			var b: int = game.grid.bld[game.grid.idx(s.tiles[0])] if not s.tiles.is_empty() else -1
			if b >= 0:
				put_out(game.grid.building_tiles[b])
				_clear_victims(b)
		"victim":
			var v = s.node
			if is_instance_valid(v):
				game.victims.erase(v)
				v.queue_free()
		"crash":
			clear_wreck(s.node)
	game.visuals_dirty = true


## A new chapter starts clean: every fire goes out, the people and wrecks the last one
## brought leave the map.
func _clear_incidents() -> void:
	var grid: FireGrid = game.grid
	for i in grid.intensity.size():
		grid.intensity[i] = 0.0
		grid.exposure[i] = 0.0
	for v in game.victims.duplicate():
		if is_instance_valid(v):
			game.victims.erase(v)
			v.queue_free()
	for w in game.accidents.duplicate():
		clear_wreck(w)
	game.tutorial_fire = []
	game.visuals_dirty = true


## Takes a wreck off the map with its people and fuel pools; the road opens again.
func clear_wreck(w: Node3D) -> void:
	if w == null or not is_instance_valid(w):
		return
	for v in w.victims:
		if is_instance_valid(v):
			game.victims.erase(v)
			v.queue_free()
	for c in w.spills:
		game.grid.spill_set.erase(c)
	for t in w.tiles:
		game.grid.blocked_set.erase(t)
	game.accidents.erase(w)
	w.queue_free()
	game.visuals_dirty = true


# ---------------------------------------------------------------- incidents

## Sets building b on fire (type `type`), returns its tiles ([] when b < 0).
func _light_house(b: int, type: int) -> Array:
	if b < 0:
		return []
	var grid: FireGrid = game.grid
	grid.building_hazard[b] = type
	last_house = b
	for c in grid.building_tiles[b]:
		if grid.ignite(c, type, 0.4, true, true, true):
			game.visuals_dirty = true
			return [c]
	return []


## Takes away the people a tour fire put at the windows of its building.
func _clear_victims(b: int) -> void:
	var cells: Array = game.grid.building_tiles[b]
	for v in game.victims.duplicate():
		if is_instance_valid(v) and v.cell in cells:
			game.victims.erase(v)
			v.queue_free()


func put_out(tiles: Array) -> void:
	var grid: FireGrid = game.grid
	for c in tiles:
		grid.intensity[grid.idx(c)] = 0.0
	game.visuals_dirty = true


func fire_out(tiles: Array) -> bool:
	var grid: FireGrid = game.grid
	for c in tiles:
		if grid.intensity[grid.idx(c)] > 0.0:
			return false
	return true


func _fire_point(tiles: Array) -> Variant:
	return game.cell_to_world(tiles[0]) if not tiles.is_empty() else null


## A whole house (not an apartment block, not burnt) whose first tile lies between lo and
## hi tiles from `from`, nearest the middle of that range; -1 if none.
func _house_near(from: Vector2i, lo: float, hi: float, skip: Array = []) -> int:
	var grid: FireGrid = game.grid
	var best := -1
	var best_score := INF
	for b in grid.building_names.size():
		if not grid.building_is_house[b] or grid.building_destroyed[b] or b in skip:
			continue
		var tl: Array = grid.building_tiles[b]
		if grid.intensity[grid.idx(tl[0])] > 0.0:
			continue
		var d := Vector2((tl[0] as Vector2i) - from).length()
		if d < lo or d > hi:
			continue
		var score := absf(d - (lo + hi) * 0.5)
		if score < best_score:
			best_score = score
			best = b
	return best


## A house near the station that lies outside the current view (else the one furthest
## from the view's centre), so an edge arrow points to its fire.
func _house_out_of_view() -> int:
	var grid: FireGrid = game.grid
	var gate: Vector2i = game.station_gate()
	var vp: Vector2 = game.get_viewport().get_visible_rect().size
	var best := -1
	var best_score := -INF
	for b in grid.building_names.size():
		if not grid.building_is_house[b] or grid.building_destroyed[b] or b == last_house:
			continue
		var tl: Array = grid.building_tiles[b]
		var d := Vector2((tl[0] as Vector2i) - gate).length()
		if d < FIRE_NEAR.x or d > FIRE_NEAR.y + 4.0 or grid.intensity[grid.idx(tl[0])] > 0.0:
			continue
		var p: Vector2 = game.camera.unproject_position(game.cell_to_world(tl[0]))
		var off: float = p.distance_to(vp * 0.5)
		var outside := p.x < 0.0 or p.y < 0.0 or p.x > vp.x or p.y > vp.y
		var score := off + (10000.0 if outside else 0.0) - d * 10.0
		if score > best_score:
			best_score = score
			best = b
	return best
