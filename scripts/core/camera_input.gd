extends RefCounted
## Camera and player input for main.gd: keys, mouse (right-drag pans), touch and pinch,
## picking the tile or unit under the pointer, giving orders by tap or right-click, and
## the hover marker. main.gd forwards its own input and camera calls here.

const D = preload("res://scripts/core/game_data.gd")
const FireGrid = preload("res://scripts/core/fire_grid.gd")
const HoseCrewScript = preload("res://scripts/units/hose_crew.gd")
const MobileUnitScript = preload("res://scripts/units/mobile_unit.gd")
const CrewTransportScript = preload("res://scripts/units/crew_transport.gd")
const RescueCrewScript = preload("res://scripts/units/rescue_crew.gd")
const AttackCrewScript = preload("res://scripts/units/attack_crew.gd")
const VictimScript = preload("res://scripts/units/victim.gd")
const FireStation = preload("res://scripts/world/fire_station.gd")
const UnitHelp = preload("res://scripts/core/unit_help.gd")
const SiteTasks = preload("res://scripts/world/site_tasks.gd")
const TILE := D.TILE_M

const TOUCH_DRAG_PX := 14.0     # a finger moving further than this pans instead of tapping
const FIRE_TAP_PX := 24.0       # a tap this near to flames means them, however small they are drawn
const BADGE_TAP_PX := 18.0      # the same for the badge of someone to save, when zoomed far out
const FIRE_TIE_PX := 4.0        # flames this alike in distance to the tap: the ones nearer to the camera
const SIGHT_STEP := 0.2         # metres between two looks along a line of sight (_surface_distance)
const CAM_TURN_STEP := PI / 6.0  # turn_camera(1.0) turns the view this much
const CAM_TURN_SPEED := 0.005  # radians per pixel dragged
const CAM_ZOOM_MIN := 12.0
const CAM_ZOOM_MAX := 80.0
const CAM_ZOOM_STEP := 3.0
## Zoom is metres visible per this many pixels of window height: a bigger window
## shows more of the map at the same scale (the HUD keeps its size too).
const CAM_BASE_HEIGHT := 900.0

var game: Node
var cam_orbiting := false  # middle mouse held: horizontal drag turns the camera
## Right mouse button: held and moved further than TOUCH_DRAG_PX it drags the map (like
## one finger); let go without dragging it gives the right-click order on release.
var _right_down := false
var _right_start := Vector2.ZERO
var _right_dragged := false
## Touch (tablets): finger index -> screen position. One finger taps or drags the
## view; two fingers pinch to zoom and drag to pan.
var touches := {}
var _touch_start := Vector2.ZERO
var _touch_dragged := false


func _init(g: Node) -> void:
	game = g


## Centre the view on a world position (fire indicator clicks).
func focus_camera(p: Vector3) -> void:
	game.cam_target = Vector3(p.x, 0.0, p.z)
	update_camera()


## The view a shift starts with: default zoom and turn (the menu city, or the player in the
## last shift, may have changed both), the station building in the middle of the free area.
func frame_station() -> void:
	game.cam_zoom = game.CAM_SIZE
	game.camera.rotation.y = deg_to_rad(game.CAM_YAW)
	apply_zoom()
	if game.station == null:
		return
	var mid := Vector3.ZERO
	var built := 0
	for k in game.station.bays.size():
		if game.station.is_built(k):
			mid += game.station.bay_center(k)
			built += 1
	if built > 0:
		focus_free_area(mid / built + Vector3.UP * FireStation.OFFICE_ROOF * 0.5)


## Move the view until world point `p`, at its height, lies in the middle of the area the
## top bar and the job bar leave free.
func focus_free_area(p: Vector3) -> void:
	var up: Vector3 = game.camera.basis.y
	var ahead := Vector3(up.x, 0.0, up.z)  # along the ground, up the screen
	var above_mid: float = (game.hud.bottom_cover() - game.hud.top_cover()) * 0.5 * game.cam_zoom / CAM_BASE_HEIGHT
	focus_camera(p + ahead.normalized() * (p.y * up.y - above_mid) / ahead.length())


func zoom(step_size: float) -> void:
	game.cam_zoom = clampf(game.cam_zoom + step_size, CAM_ZOOM_MIN, CAM_ZOOM_MAX)
	apply_zoom()


## Orthographic size follows the window height, so resizing shows more (or less) map.
## The camera backs off as the view grows, so the near edge of the view is never
## clipped, and the shadows reach across everything in view.
func apply_zoom() -> void:
	var h: float = game.get_viewport().get_visible_rect().size.y
	game.camera.size = game.cam_zoom * maxf(h, 1.0) / CAM_BASE_HEIGHT
	game.cam_distance = 60.0 + game.camera.size
	game.camera.far = game.cam_distance * 2.0 + 200.0
	if game.daylight:
		game.daylight.set_shadow_distance(game.cam_distance + game.camera.size)
	update_camera()


func update_keys(dt: float) -> void:
	var v := Vector2.ZERO
	if Input.is_action_pressed("cam_left"): v.x -= 1
	if Input.is_action_pressed("cam_right"): v.x += 1
	if Input.is_action_pressed("cam_up"): v.y -= 1
	if Input.is_action_pressed("cam_down"): v.y += 1
	if v == Vector2.ZERO:
		return
	var right: Vector3 = game.camera.global_basis.x
	var fwd: Vector3 = -game.camera.global_basis.z
	right.y = 0
	fwd.y = 0
	var move: Vector3 = (right.normalized() * v.x - fwd.normalized() * v.y) * game.camera.size * 0.8 * dt
	game.cam_target += move
	clamp_camera()
	update_camera()


func clamp_camera() -> void:
	game.cam_target.x = clampf(game.cam_target.x, 0, FireGrid.MAP[0].length() * TILE)
	game.cam_target.z = clampf(game.cam_target.z, 0, FireGrid.MAP.size() * TILE)


func update_camera() -> void:
	game.camera.position = game.cam_target + game.camera.basis.z * game.cam_distance


## Drag the map by `delta` screen pixels (the ground under the finger follows it).
func pan_screen(delta: Vector2) -> void:
	var mid: Vector2 = game.get_viewport().get_visible_rect().size * 0.5
	var a := ground_point(mid)
	var b := ground_point(mid + delta)
	if a.x < -900.0 or b.x < -900.0:
		return
	game.cam_target -= Vector3(b.x - a.x, 0.0, b.z - a.z)
	clamp_camera()
	update_camera()


## Pinch: factor > 1 spreads the fingers (zoom in).
func zoom_by(factor: float) -> void:
	if factor <= 0.0:
		return
	game.cam_zoom = clampf(game.cam_zoom / factor, CAM_ZOOM_MIN, CAM_ZOOM_MAX)
	apply_zoom()


## Turn the view around its centre by `steps` CAM_TURN_STEPs (two-finger twist).
func turn_camera(steps: float) -> void:
	game.camera.rotation.y = wrapf(game.camera.rotation.y + steps * CAM_TURN_STEP, -PI, PI)
	update_camera()


func handle(event: InputEvent) -> void:
	if event.is_action_pressed("debug") and game.debug_available():
		game.hud.toggle_debug()
		return
	if game.hud.debug_open():  # the debug modal takes every key while it is open
		if event.is_action_pressed("cancel"):
			game.hud.toggle_debug()
		return
	if event.is_action_pressed("cancel") and game.hud.close_top_overlay():
		return
	if game.hud.settings_panel.visible and game.in_mission():  # Settings over a shift takes every other key
		cam_orbiting = false
		_right_down = false
		touches.clear()
		return
	if event.is_action_pressed("help"):
		game.hud.toggle_help()
	if not game.is_playing() or game.demo:
		cam_orbiting = false
		_right_down = false
		touches.clear()
		return
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		touch_input(event)
		return
	if event is InputEventMagnifyGesture:  # trackpad / touch pinch
		zoom_by((event as InputEventMagnifyGesture).factor)
		return
	if event is InputEventPanGesture:
		pan_screen((event as InputEventPanGesture).delta * 8.0)
		return
	if event is InputEventMouse and event.device == InputEvent.DEVICE_ID_EMULATION:
		return  # a mouse event made from a touch: the touch itself was handled
	# Hold the middle mouse button and drag sideways to turn around the view centre.
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_MIDDLE:
		cam_orbiting = event.pressed
		return
	if event is InputEventMouseMotion and cam_orbiting:
		game.camera.rotation.y = wrapf(game.camera.rotation.y - (event as InputEventMouseMotion).relative.x * CAM_TURN_SPEED, -PI, PI)
		update_camera()
		return
	# Right mouse button: drag pans the map, a click without dragging orders on release.
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT:
		var rb := event as InputEventMouseButton
		if rb.pressed:
			_right_down = true
			_right_start = rb.position
			_right_dragged = false
		elif _right_down:
			_right_down = false
			if not _right_dragged:
				right_click(rb.position)
		return
	if event is InputEventMouseMotion and _right_down:
		var mm := event as InputEventMouseMotion
		var delta := mm.relative
		if not _right_dragged and mm.position.distance_to(_right_start) > TOUCH_DRAG_PX:
			_right_dragged = true
			delta = mm.position - _right_start  # the ground catches up with the pointer
		if _right_dragged:
			pan_screen(delta)
		return
	if event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				zoom(-CAM_ZOOM_STEP)
			MOUSE_BUTTON_WHEEL_DOWN:
				zoom(CAM_ZOOM_STEP)
			MOUSE_BUTTON_LEFT:
				tap(mb.position)  # same as a tap: select, or order the selected unit
		return
	for k in D.BAY_KEYS:  # a bay with no vehicle (or no bay at all) ignores its key
		if event.is_action_pressed("bay_%d" % (k + 1)):
			game.station_mgr.select_bay(k)
	if event.is_action_pressed("next_vehicle"):
		game.station_mgr.select_next(-1 if (event as InputEventWithModifiers).shift_pressed else 1)
	if event.is_action_pressed("log"):
		game.hud.toggle_log()
	if event.is_action_pressed("mute"):
		game.toggle_mute()
	if event.is_action_pressed("info"):
		game.hud.toggle_info()
	if event.is_action_pressed("fast_forward"):
		game.toggle_fast_forward()
	elif event.is_action_pressed("slowmo"):
		game.toggle_slowmo()
	elif event.is_action_pressed("pause"):
		game.toggle_pause()
	elif event.is_action_pressed("cancel"):
		game._set_selected(null)
	elif event.is_action_pressed("agent"):
		game.station_mgr.cycle_agent()
	elif event.is_action_pressed("role"):
		game.station_mgr.toggle_role()
	elif event.is_action_pressed("return_unit"):
		game.return_selected()
	elif event.is_action_pressed("ladder_legs"):
		game.station_mgr.ladder_legs()
	elif event.is_action_pressed("ladder_board"):
		game.station_mgr.ladder_board()
	elif event.is_action_pressed("pump"):
		game.hud.pump_game.press()
	elif event.is_action_pressed("zoom_in"):
		zoom(-CAM_ZOOM_STEP)
	elif event.is_action_pressed("zoom_out"):
		zoom(CAM_ZOOM_STEP)


## The vehicle of ours out on the map whose body is drawn at screen point (null if none, or
## if a roof covers it there).
func vehicle_under(screen: Vector2) -> Node3D:
	var o: Vector3 = game.camera.project_ray_origin(screen)
	var n: Vector3 = game.camera.project_ray_normal(screen)
	var best: Node3D = null
	var best_d := _roof_distance(o, n)
	for v in game.units + game.transports:
		if not is_instance_valid(v) or v.is_queued_for_deletion() or not v.alive or not v.drives() \
				or v.at_home or not v.visible or v.model == null:
			continue
		var plan: Rect2 = v.walk_box()
		var body := AABB(Vector3(plan.position.x, 0.0, plan.position.y),
			Vector3(plan.size.x, D.vehicle_size(v.size_id())[2], plan.size.y))
		var to_body: Transform3D = v.model.global_transform.affine_inverse()
		var hit = body.intersects_ray(to_body * o, to_body.basis * n)
		if hit == null:
			continue
		var d: float = (v.model.global_transform * (hit as Vector3)).distance_to(o)
		if d < best_d:
			best_d = d
			best = v
	return best


## How far along the ray from o in direction n the first roof is (INF: none).
func _roof_distance(o: Vector3, n: Vector3) -> float:
	var grid: FireGrid = game.grid
	for hgt in game.pick_heights:  # highest first: the first one hit is the nearest
		var hit = Plane(Vector3.UP, hgt).intersects_ray(o, n)
		if hit == null:
			continue
		var c: Vector2i = game.world_to_cell(hit)
		if grid.in_bounds(c) and grid.bld[grid.idx(c)] >= 0 and absf(game._tile_top(grid.idx(c)) - hgt) < 0.01:
			return o.distance_to(hit)
	return INF


## A vehicle or crew of ours at screen point (null if none).
func unit_under(screen: Vector2) -> Node3D:
	var v := vehicle_under(screen)
	if v != null:
		return v
	var c := pick_cell(screen)
	var gp := ground_point(screen)
	var pick: Node3D = game.unit_near(gp)
	if pick == null:
		pick = game.crew_near(gp)
	if pick == null:
		pick = game.crew_at(c)
	if pick == null:
		pick = game.van_near(gp)
	return pick


## The vehicle of the station bay at screen point (null if none).
func bay_vehicle_under(screen: Vector2) -> Node3D:
	var grid: FireGrid = game.grid
	var c := pick_cell(screen)
	if game.station and grid.in_bounds(c) and grid.station_set.has(c):
		var k: int = game.station.bay_at(c)
		if k >= 0:
			return game.station_mgr.bay_vehicle(k)
	return null


## Touch: one tap does what a left- or right-click does. Nothing selected: select what
## is under the finger. Something selected: tapping another unit selects it (a crew
## tapping a parked van gets in), tapping the selected unit again deselects it, and
## tapping anything else (a tile, a victim, a fire, its own bay) gives the order a
## right-click would give. A tap on a vehicle always means that vehicle, whatever incident
## is behind it, and another vehicle waiting in its bay is selected too.
func tap(screen: Vector2) -> void:
	var grid: FireGrid = game.grid
	if grid == null:
		return
	var sel: Node3D = game.selected if game.selected != null and is_instance_valid(game.selected) else null
	game.hover = order_cell(sel, screen)  # no hover on touch: the tapped tile fills the info panel
	var pick := vehicle_under(screen)
	if pick == null:
		if _send_to_incident(sel, screen):
			return
		pick = unit_under(screen)
	if sel != null and pick != null and (_behind_flames(pick.global_position, screen) \
			or (vehicle_under(screen) == null and beacon_under(screen, true) != null)):
		pick = null  # the tap is on the flames or on the badge of someone to save, not on who stands behind it
	if sel == null:
		game._set_selected(pick if pick != null else bay_vehicle_under(screen))
		return
	if pick == sel:
		game._set_selected(null)
		return
	if pick != null:
		var crew_on_foot: bool = sel is HoseCrewScript or sel.kind == MobileUnitScript.Kind.CREW
		if crew_on_foot and pick.kind == MobileUnitScript.Kind.TRANSPORT and pick.st == CrewTransportScript.St.PARKED:
			_order_board(sel, pick)
		elif sel.get("ladder") != null and sel.job.in_reach(pick):
			sel.job.pick_source(pick)  # ladder truck, then an engine in reach: it feeds the gun
		else:
			game._set_selected(pick)
		return
	var parked := bay_vehicle_under(screen)
	if parked != null and parked.at_home and parked.bay != sel.bay and not _behind_flames(parked.global_position, screen):
		game._set_selected(parked)
		return
	right_click(screen)


## Fingers on the map: one finger taps (on release, if it did not move) or drags the
## view; two fingers pinch to zoom, twist to turn and move together to pan.
func touch_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed:
			touches[t.index] = t.position
			if touches.size() == 1:
				_touch_start = t.position
				_touch_dragged = false
			else:
				_touch_dragged = true  # a second finger: no tap from this gesture
		else:
			var was_single := touches.size() == 1
			touches.erase(t.index)
			if was_single and not _touch_dragged:
				tap(t.position)
		return
	var d := event as InputEventScreenDrag
	if not touches.has(d.index):
		touches[d.index] = d.position
	if touches.size() >= 2:
		var keys := touches.keys()
		var other: Vector2 = touches[keys[0] if keys[0] != d.index else keys[1]]
		var before: Vector2 = touches[d.index]
		var d0 := before.distance_to(other)
		var d1 := d.position.distance_to(other)
		if d0 > 1.0 and d1 > 1.0:
			zoom_by(d1 / d0)
			# Twist: the view turns with the fingers.
			var da := wrapf((d.position - other).angle() - (before - other).angle(), -PI, PI)
			if absf(da) > 0.0005:
				turn_camera(da / CAM_TURN_STEP)
		pan_screen((d.position - before) * 0.5)  # the midpoint moves half as far
	else:
		if not _touch_dragged and d.position.distance_to(_touch_start) > TOUCH_DRAG_PX:
			_touch_dragged = true
		if _touch_dragged:
			pan_screen(d.relative)
	touches[d.index] = d.position


## Crew `sel` on foot is sent into the parked van v.
func _order_board(sel: Node3D, v: Node3D) -> void:
	if sel.order_board(v):
		game.callout(tr("radio.crew.walking_to_van") % sel.display_name(), "do_walk", sel)
	else:
		game.callout(tr("radio.van.cannot_take"), "let_go", sel)


func right_click(screen: Vector2) -> void:
	var grid: FireGrid = game.grid
	if game.selected == null or not is_instance_valid(game.selected):
		return
	if _send_to_incident(game.selected, screen):
		return
	var c := order_cell(game.selected, screen)
	if not grid.in_bounds(c):
		return
	# A rescue crew right-clicking a victim's own tile always goes for the victim,
	# even with a van next to them.
	if game.selected.kind == MobileUnitScript.Kind.CREW and game.victim_at(c) != null:
		_show_help(game.selected, screen)
		if game.selected.order_rescue(_reachable(game.victim_at(c))):
			game.callout(tr("radio.crew.to_victim"), "rescue", game.selected)
		return
	# A crew moved onto a parked van gets in.
	if game.selected is HoseCrewScript or game.selected.kind == MobileUnitScript.Kind.CREW:
		var v: Node3D = game.van_near(ground_point(screen))
		if v == null:
			for t in game.transports:
				if t.cell == c:
					v = t
		if v and v.st == CrewTransportScript.St.PARKED and not _behind_flames(v.global_position, screen):
			_order_board(game.selected, v)
			return
	if grid.hospital_set.has(c):
		game.callout(tr("radio.hospital_lot"), "hospital", game.selected, c)
		return
	_ladder_to_rescue(game.selected, c)
	_show_help(game.selected, screen)
	if grid.is_burning(c) and _fights_fire(game.selected) \
			and (game.selected.get("ladder") == null or game.victim_at(c) == null):
		if game.selected.order_move(c):
			game.callout(tr("radio.fire.on_it"), "fire_normal", game.selected, c)
		return
	if game.selected is HoseCrewScript:
		if game.selected.order_move(c):
			game.callout(tr("radio.crew.relocating") % tr(D.AGENT_NAMES[game.selected.agent]), "do_walk", game.selected)
		return
	if game.selected.kind == MobileUnitScript.Kind.TRANSPORT:
		var tv: Node3D = game.victim_near(c)
		if tv and van_rescue_crew(game.selected) != null:
			if game.selected.get("ladder") == null:
				tv = _reachable(tv)
			# Out at the kerb, they go straight for the victim (a crew out on foot gets back in first).
			if game.selected.order_move(tv.cell, tv):
				game.callout(tr("radio.carrier.to_victim"), "rescue", game.selected, tv.position)
			return
		game.selected.order_move(c)
		return
	var v: Node3D = game.victim_near(c) if game.selected.kind == MobileUnitScript.Kind.CREW else null
	if v:
		if game.selected.order_rescue(_reachable(v)):
			game.callout(tr("radio.crew.to_victim"), "rescue", game.selected)
	else:
		game.selected.order_move(c)


## A tap on a special incident (a crash, a cat, a bin ...) with unit sel selected: the send_to_* function of
## that incident gives the order. False when the tap is on none of them.
func _send_to_incident(sel: Node3D, screen: Vector2) -> bool:
	if sel == null:
		return false
	# Before the order, which may change a carrier crew's role.
	var site := UnitHelp.site_at(game, self, screen, sel)
	var answer := UnitHelp.check(game, sel, site)
	if not (send_to_wreck(sel, screen) or send_to_cat(sel, screen) or send_to_bin(sel, screen) \
			or send_to_fallen(sel, screen) or send_to_grass(sel, screen) or send_to_gas(sel, screen) \
			or send_to_flood(sel, screen)):
		return false
	game.hud.help_signal.answer_at(answer, site.get("at", Vector3.ZERO))
	return true


## Unit sel is ordered to screen point `screen`: pictures there if it can't help with what is going on.
func _show_help(sel: Node3D, screen: Vector2) -> void:
	var site := UnitHelp.site_at(game, self, screen, sel)
	game.hud.help_signal.answer_at(UnitHelp.check(game, sel, site), site.get("at", Vector3.ZERO))


## Easy: a tap right on someone who needs saving puts the selected ladder truck in rescue mode (on Normal
## and harder the mode is the player's call).
func _ladder_to_rescue(sel: Node3D, c: Vector2i) -> void:
	if sel.get("ladder") == null or sel.job.manual() or sel.ladder.mode == sel.ladder.Mode.RESCUE:
		return
	var v: Node3D = game.victim_at(c)
	if v != null and v.needs_rescue():
		game.station_mgr._set_ladder_mode(sel, "rescue")


## The person the selected rescue crew (or its van) goes for when v is tapped: v, or where only the ladder
## truck reaches v, someone else in the same place whom the crew can bring out.
func _reachable(v: Node3D) -> Node3D:
	if not v.needs_ladder():
		return v
	var other: Node3D = game.next_victim_at(game.victim_scene(v), game.selected)
	return other if other != null else v


## An engine and a tap on a crashed car: it parks beside the wreck (fire_engine.order_move).
## A rescue crew (or a carrier bringing one) and a tap on a crashed car with someone
## still trapped: go for them. Checked before anything else, as the car stands up off
## the road (a tap on it can land a tile off) and other crews often stand next to it.
func send_to_wreck(sel: Node3D, screen: Vector2) -> bool:
	if sel == null:
		return false
	if sel.kind == MobileUnitScript.Kind.ENGINE:
		var ew := wreck_under(screen, false)
		if ew == null or unit_under(screen) != null:  # a unit at the wreck: the tap picks that one
			return false
		sel.order_move(ew.tiles[0])
		return true
	var crew_sel: bool = sel.kind == MobileUnitScript.Kind.CREW
	var van_sel: bool = sel.kind == MobileUnitScript.Kind.TRANSPORT and van_rescue_crew(sel) != null and sel.get("ladder") == null
	if not crew_sel and not van_sel:
		return false
	var w := wreck_under(screen)
	if w == null:
		return false
	# The trapped person nearest to whoever goes.
	var v: Node3D = null
	var best := INF
	for cand in w.victims:
		if is_instance_valid(cand) and cand.is_active():
			var d := Vector2(cand.cell - sel.cell).length()
			if d < best:
				best = d
				v = cand
	if v == null:
		return false
	if crew_sel:
		if sel.order_rescue(v):
			game.callout(tr("radio.crew.to_crash"), "crash", sel, w.centre())
		return true
	if sel.order_move(v.cell, v):
		game.callout(tr("radio.carrier.to_crash"), "crash", sel, w.centre())
	return true


## A tap on a cat up a tree (or its tree) with a unit selected. A troop carrier drives its crew there
## (an attack crew switches to rescue first), a rescue crew on foot walks there, and the ladder truck
## goes in rescue mode and fetches it with the basket. Engines and hose crews can't help: a callout
## says who can. False when the tap is not on a waiting cat.
func send_to_cat(sel: Node3D, screen: Vector2) -> bool:
	if sel == null:
		return false
	var k := cat_under(screen)
	if k == null:
		return false
	if sel.get("ladder") != null:
		if sel.ladder.mode != sel.ladder.Mode.RESCUE:
			game.station_mgr._set_ladder_mode(sel, "rescue")
		if sel.order_move(k.ladder_spot(), k.cat):  # parks on the cat's side of the tree
			game.callout(tr("radio.ladder.to_cat"), "t_cat", sel, k.centre())
		return true
	if sel.kind == MobileUnitScript.Kind.TRANSPORT:
		if game.station_mgr.carrier_role(sel) == "attack" and not game.station_mgr.set_carrier_role(sel, "rescue"):
			return true  # set_carrier_role said why not
		var rc := van_rescue_crew(sel)
		if rc == null:
			game.callout(tr("radio.carrier.no_crew_cat"), "st_nocrew", sel, k.centre())
			return true
		if not sel.loaded:
			if rc.order_move(k.tile):  # the crew is out on foot: it goes (by van if it is far)
				game.callout(tr("radio.crew.to_cat"), "t_cat", sel, k.centre())
			return true
		if sel.order_move(k.van_spot()):
			rc.ride_to(k.tile)  # parked clear of the tree, the crew walks over to it
			game.callout(tr("radio.carrier.to_cat"), "t_cat", sel, k.centre())
		return true
	if sel.kind == MobileUnitScript.Kind.CREW and not (sel is HoseCrewScript):
		if sel.order_move(k.tile):
			game.callout(tr("radio.crew.walking_to_cat"), "t_cat", sel, k.centre())
		return true
	game.callout(tr("radio.cat.needs_ladder"), "let_go", sel, k.centre())
	return true


## The waiting cat call whose cat or tree is under screen point `screen`, or null.
func cat_under(screen: Vector2) -> Node3D:
	var best: Node3D = null
	var best_d := INF
	var side: Vector3 = game.camera.global_transform.basis.x
	for k in game.cat_calls:
		if not is_instance_valid(k) or not k.open():
			continue
		for p in [k.cat.global_position, k.centre(), k.trunk]:
			if game.camera.is_position_behind(p):
				continue
			var sp: Vector2 = game.camera.unproject_position(p)
			var r: float = (game.camera.unproject_position(p + side * TILE * 0.5) - sp).length()
			var d := sp.distance_to(screen)
			if d < r and d < best_d:
				best_d = d
				best = k
	return best


## A tap on a burning bin (or its tile) with a troop carrier or a rescue crew selected: the crew goes
## to stand beside it and puts it out with their fire extinguisher (a carrier drives them, parking
## clear of the bin). Anything else (an engine, a hose crew) is not handled here: the tap is an
## ordinary order on a burning tile. False when it is not handled.
func send_to_bin(sel: Node3D, screen: Vector2) -> bool:
	if sel == null or sel.get("ladder") != null:
		return false
	var f := bin_under(screen)
	if f == null:
		return false
	if sel.kind == MobileUnitScript.Kind.TRANSPORT:
		var rc := van_rescue_crew(sel)
		if rc == null or rc is HoseCrewScript:
			return false  # an attack crew fights it with its hose like any fire
		if not sel.loaded:
			if rc.order_move(f.stand_tile()):
				game.callout(tr("radio.crew.to_bin"), "t_bin", sel, f.centre())
			return true
		if sel.order_move(f.van_spot()):
			rc.ride_to(f.stand_tile())
			game.callout(tr("radio.carrier.to_bin"), "t_bin", sel, f.centre())
		return true
	if sel.kind == MobileUnitScript.Kind.CREW and not (sel is HoseCrewScript) and sel.get("carrying") == null:
		if sel.order_move(f.stand_tile()):
			game.callout(tr("radio.crew.to_bin"), "t_bin", sel, f.centre())
		return true
	return false


## A tap on a burning lawn (grass_fire.gd) with a troop carrier (rescue role) or a rescue crew selected:
## the crew goes to the edge of the flames and beats them out with fire beaters (a carrier drives them,
## parking on the nearest street). Anything else (an engine, a hose crew, an attack carrier) is not
## handled here: the tap is an ordinary order on a burning tile. False when it is not handled.
func send_to_grass(sel: Node3D, screen: Vector2) -> bool:
	if sel == null or sel.get("ladder") != null:
		return false
	var f := grass_under(screen)
	if f == null:
		return false
	if sel.kind == MobileUnitScript.Kind.TRANSPORT:
		var rc := van_rescue_crew(sel)
		if rc == null or rc is HoseCrewScript:
			return false  # an attack crew fights it with its hose like any fire
		var s: Vector2i = f.stand_tile(sel.cell)
		if s.x < 0:
			return false
		if not sel.loaded:
			if rc.order_move(s):
				rc.beating = f
				game.callout(tr("radio.crew.to_grass"), "t_grass", sel, f.centre())
			return true
		if sel.order_move(f.van_spot()):
			rc.ride_to(s)
			rc.beating = f
			game.callout(tr("radio.carrier.to_grass"), "t_grass", sel, f.centre())
		return true
	if sel is RescueCrewScript and sel.get("carrying") == null:
		var s2: Vector2i = f.stand_tile(sel.cell)
		if s2.x >= 0 and sel.order_move(s2):
			sel.beating = f
			game.callout(tr("radio.crew.to_grass"), "t_grass", sel, f.centre())
		return true
	return false


## The grass fire with a burning lawn tile under screen point `screen` (or next to it), or null.
func grass_under(screen: Vector2) -> Node3D:
	var c := pick_cell(screen)
	for f in game.grass_fires:
		if not is_instance_valid(f) or not f.burning():
			continue
		for t in f.burning_tiles():
			if maxi(absi(t.x - c.x), absi(t.y - c.y)) <= 1:
				return f
	return null


## The burning bin whose bin or tile is under screen point `screen`, or null.
func bin_under(screen: Vector2) -> Node3D:
	var c := pick_cell(screen)
	var side: Vector3 = game.camera.global_transform.basis.x
	for f in game.bin_fires:
		if not is_instance_valid(f) or not f.burning():
			continue
		if f.tile == c:
			return f
		var p: Vector3 = f.position + Vector3(0.0, 0.5, 0.0)
		if game.camera.is_position_behind(p):
			continue
		var sp: Vector2 = game.camera.unproject_position(p)
		if sp.distance_to(screen) < (game.camera.unproject_position(p + side * TILE * 0.4) - sp).length():
			return f
	return null


## A tap on a fallen tree across a road (or its closed road) with a unit selected. A troop carrier drives
## its crew there (an attack crew switches to rescue first) and they saw it up and carry it off; a rescue
## crew on foot walks there; the ladder truck parks beside it and lifts the cut pieces off with its
## sling. Engines and hose crews can't help: a callout says who can. False when the tap is not on a
## fallen tree that still closes its road.
func send_to_fallen(sel: Node3D, screen: Vector2) -> bool:
	if sel == null:
		return false
	var f := fallen_under(screen)
	if f == null:
		return false
	if sel.get("ladder") != null:
		if sel.order_move(f.tile):  # parks where its sling reaches the pieces (ladder_job.tree_park)
			sel.job.work_fallen = f
			game.callout(tr("radio.ladder.to_lift_tree") if f.st == f.St.CUT
				else tr("radio.ladder.to_fallen_tree"), "t_fallen", sel, f.centre())
		return true
	if sel.kind == MobileUnitScript.Kind.TRANSPORT:
		if game.station_mgr.carrier_role(sel) == "attack" and not game.station_mgr.set_carrier_role(sel, "rescue"):
			return true  # set_carrier_role said why not
		var rc := van_rescue_crew(sel)
		if rc == null:
			game.callout(tr("radio.carrier.no_crew_tree"), "st_nocrew", sel, f.centre())
			return true
		if not sel.loaded:
			if rc.order_move(f.tile):
				game.callout(tr("radio.crew.to_tree"), "t_fallen", sel, f.centre())
			return true
		if sel.order_move(f.van_spot()):
			rc.ride_to(f.tile)  # parked short of the tree, the crew walks over to it
			game.callout(tr("radio.carrier.to_tree"), "t_fallen", sel, f.centre())
		return true
	if sel is RescueCrewScript:
		if sel.order_move(f.tile):
			game.callout(tr("radio.crew.walking_to_tree"), "t_fallen", sel, f.centre())
		return true
	game.callout(tr("radio.tree.needs_saws"), "let_go", sel, f.centre())
	return true


## The fallen tree still closing its road under screen point `screen` (its tile, a closed tile, or near
## its middle on screen), or null.
func fallen_under(screen: Vector2) -> Node3D:
	var c := pick_cell(screen)
	var side: Vector3 = game.camera.global_transform.basis.x
	for f in game.fallen_trees:
		if not is_instance_valid(f) or not f.open():
			continue
		if f.tile == c or f.blocked.has(c):
			return f
		var p: Vector3 = f.centre() + Vector3(0.0, 0.4, 0.0)
		if game.camera.is_position_behind(p):
			continue
		var sp: Vector2 = game.camera.unproject_position(p)
		if sp.distance_to(screen) < (game.camera.unproject_position(p + side * TILE * 0.6) - sp).length():
			return f
	return null


## A tap on a gas leak (gas_leak.gd) with a unit selected. While it leaks: a troop carrier parks well away
## from the house (an attack crew switches to rescue first) and its crew walks over to work the task list;
## a rescue crew walks to the door; engines and the ladder truck park GAS_PARK_MIN tiles or more away
## (their sparks set it off). A crew sent onto a task's tile (the valve, a cone row's end) takes that task,
## also after the bang. Anything else is an ordinary order (a burning house after the bang). False when it
## is not handled.
func send_to_gas(sel: Node3D, screen: Vector2) -> bool:
	if sel == null:
		return false
	var f := gas_under(screen)
	if f == null:
		return false
	var c := pick_cell(screen)
	var tk = f.task_at(c)
	var leaking: bool = f.st == f.St.LEAKING
	if not leaking and tk == null:
		return false
	if sel.get("ladder") != null or sel.kind == MobileUnitScript.Kind.ENGINE:
		if not leaking:
			return false
		var spot: Vector2i = f.park_spot(2 if sel.get("ladder") != null else 1)
		if spot.x >= 0 and sel.order_move(spot):
			game.callout(tr("radio.engine.gas_park_away"), "t_gas", sel, f.centre())
		return true
	var stand: Vector2i = tk.cell if tk != null else f.door_cell
	if sel.kind == MobileUnitScript.Kind.TRANSPORT:
		if game.station_mgr.carrier_role(sel) == "attack" and not game.station_mgr.set_carrier_role(sel, "rescue"):
			return true  # set_carrier_role said why not
		var rc := van_rescue_crew(sel)
		if rc == null:
			game.callout(tr("radio.carrier.no_crew_gas"), "st_nocrew", sel, f.centre())
			return true
		if not sel.loaded:
			if rc.order_move(stand) and tk != null:
				f.tasks.claim(tk, rc)
			game.callout(tr("radio.crew.to_gas"), "t_gas", sel, f.centre())
			return true
		var spot2: Vector2i = f.park_spot(1)
		if spot2.x >= 0 and sel.order_move(spot2):
			rc.ride_to(stand)  # parked well away, the crew walks over and takes on the tasks
			game.callout(tr("radio.carrier.to_gas"), "t_gas", sel, f.centre())
		return true
	if sel is RescueCrewScript or sel is AttackCrewScript:
		if tk == null and sel is AttackCrewScript:
			return false  # a hand line moves as usual; it takes tasks once it stands by near the house
		if tk != null and sel is AttackCrewScript:
			if f.tasks.can_do(sel, tk) and sel._path_to({stand: true}, true):
				f.tasks.claim(tk, sel)  # (with no fire to fight, past their hose reach)
			return true
		if sel.order_move(stand) and tk != null:
			f.tasks.claim(tk, sel)
		return true
	return false


## A tap on a flood (flood.gd) with a unit selected. An engine parks on dry road near the water: its
## hand-line crew sets up the pumps (only the engines carry them) and can shut the water off; it goes there
## without fetching water first. A troop carrier parks near and its crew walks over to shut the water off
## (an attack crew switches to rescue first); with nothing to shut off it says to send an engine. A crew
## sent onto a task's tile (the stopcock, the hydrant, a pump's place) takes that task. A ladder truck
## moves as usual. False when it is not handled.
func send_to_flood(sel: Node3D, screen: Vector2) -> bool:
	if sel == null:
		return false
	var f := flood_under(screen)
	if f == null:
		return false
	var c := pick_cell(screen)
	var tk = f.task_at(c)
	if sel.get("ladder") != null:
		return false
	if sel.kind == MobileUnitScript.Kind.ENGINE:
		var spot := Vector2i(-1, -1)
		for n in range(1, 13):  # the best spot no other vehicle stands on or heads for
			spot = f.park_spot(n)
			if spot.x < 0 or game.park_clear(spot, sel):
				break
		if spot.x >= 0 and sel.order_move(spot, Vector2i(-1, -1), f):
			game.callout(tr("radio.engine.to_flood"), "t_flood", sel, f.centre())
		return true
	var shut = f.tasks.get_task("shut")
	var job = tk if tk != null and not tk.engine_only else (shut if shut != null and shut.open() else null)
	if sel.kind == MobileUnitScript.Kind.TRANSPORT:
		if job == null:
			game.callout(tr("radio.flood.pumps_on_engines"), "let_go", sel, f.centre())
			return true
		if game.station_mgr.carrier_role(sel) == "attack" and not game.station_mgr.set_carrier_role(sel, "rescue"):
			return true  # set_carrier_role said why not
		var rc := van_rescue_crew(sel)
		if rc == null:
			game.callout(tr("radio.carrier.no_crew_flood"), "st_nocrew", sel, f.centre())
			return true
		if not sel.loaded:
			if rc.order_move(job.cell):
				f.tasks.claim(job, rc)
			game.callout(tr("radio.crew.to_shut_water"), "w_valve", sel, f.centre())
			return true
		var spot2: Vector2i = f.park_spot(1)
		if spot2.x >= 0 and sel.order_move(spot2):
			rc.ride_to(job.cell)  # parked, the crew walks over and takes on the task
			game.callout(tr("radio.carrier.to_flood"), "t_flood", sel, f.centre())
		return true
	if sel is RescueCrewScript:
		if tk != null and tk.engine_only:
			game.callout(tr("radio.flood.send_engine_crew"), "let_go", sel, f.centre())
			return true
		if job == null:
			return false
		if sel.order_move(job.cell):
			f.tasks.claim(job, sel)
		return true
	if sel is AttackCrewScript:
		if tk == null:
			return false  # a hand line moves as usual; it takes tasks once it stands by near the water
		if f.tasks.can_do(sel, tk) and sel._path_to({tk.cell: true}, true):
			f.tasks.claim(tk, sel)  # (with no fire to fight, past their hose reach)
		return true
	return false


## The flood still open under screen point `screen` (its water, the source, a task's tile), or null.
func flood_under(screen: Vector2) -> Node3D:
	var c := pick_cell(screen)
	for f in game.floods:
		if is_instance_valid(f) and f.open() and f.covers(c):
			return f
	return null


## The gas leak still open under screen point `screen` (a house tile, the valve, the door or the closed
## road), or null.
func gas_under(screen: Vector2) -> Node3D:
	var c := pick_cell(screen)
	for f in game.gas_leaks:
		if is_instance_valid(f) and f.open() and f.covers(c):
			return f
	return null


## Transport van's rescue crew: on board, or out on foot (a carrier's own crew), else null.
func van_rescue_crew(van: Node3D) -> Node3D:
	var c = van.crew if van.loaded else van.dropped
	if c != null and is_instance_valid(c) and c.alive and c.kind == MobileUnitScript.Kind.CREW:
		return c
	return null


## The crash (with `trapped`: only one with someone still trapped) under screen point `screen`,
## or null. Each wreck tile counts at the road and at the car's height, about a tile across on screen.
func wreck_under(screen: Vector2, trapped := true) -> Node3D:
	var best: Node3D = null
	var best_d := INF
	var side: Vector3 = game.camera.global_transform.basis.x
	for w in game.accidents:
		if not is_instance_valid(w) or (trapped and w.trapped_left() == 0):
			continue
		for t in w.tiles:
			if not game.grid.blocked_set.has(t):
				continue  # this car is towed away
			for h in [0.0, 0.6]:
				var p: Vector3 = game.cell_to_world(t) + Vector3(0, h, 0)
				if game.camera.is_position_behind(p):
					continue
				var sp: Vector2 = game.camera.unproject_position(p)
				var r: float = (game.camera.unproject_position(p + side * TILE * 0.75) - sp).length()
				var d := sp.distance_to(screen)
				if d < r and d < best_d:
					best_d = d
					best = w
	return best


## Unit sel puts out fires with a stream: engines and their hand lines, hose crews, a troop carrier in its
## attack role and the ladder truck in attack mode.
func _fights_fire(sel: Node3D) -> bool:
	if sel == null:
		return false
	if sel.get("ladder") != null:
		return sel.ladder.mode == sel.ladder.Mode.ATTACK
	if sel.kind == MobileUnitScript.Kind.TRANSPORT:
		return game.station_mgr.carrier_role(sel) == "attack"
	return sel is HoseCrewScript or sel.kind == MobileUnitScript.Kind.ENGINE or sel.kind == MobileUnitScript.Kind.ATTACK


## The tile an order to unit sel at screen point `screen` is meant for: the burning tile whose flames are
## drawn there, else the tile under the pointer. Someone to save there comes first for those who rescue.
func order_cell(sel: Node3D, screen: Vector2) -> Vector2i:
	var c := pick_cell(screen)
	if game.grid == null:
		return c
	if sel != null and is_instance_valid(sel) and game.grid.in_bounds(c):
		var v: Node3D = null
		if sel.get("ladder") != null:
			v = game.victim_at(c)
		elif not _fights_fire(sel):
			v = game.victim_near(c)
		if v != null:
			return c
	var f := fire_under(screen)
	return f if f.x >= 0 else c


## The person whose rescue beacon is drawn at screen point `screen` (null if none): the badge, or with
## `badge_only` off also the column of light under it. The beacon stands high over the roof and is drawn over
## everything, so the line of sight through it meets the ground or a roof well behind the person it marks.
func beacon_under(screen: Vector2, badge_only := false) -> Node3D:
	var side: Vector3 = game.camera.global_transform.basis.x
	var best: Node3D = null
	var best_d := INF
	for v in game.victims:
		if not is_instance_valid(v) or not v.is_active() or v.badge == null or not v.badge.visible:
			continue
		var top: Vector3 = v.badge.global_position
		if game.camera.is_position_behind(top):
			continue
		var at: Vector2 = game.camera.unproject_position(top)
		var metre: float = (game.camera.unproject_position(top + side) - at).length()
		var d := at.distance_to(screen)
		var hit: bool = d <= maxf(metre * VictimScript.BADGE_SIZE * 0.5, BADGE_TAP_PX)
		if not hit and not badge_only:
			var foot: Vector2 = game.camera.unproject_position(v.marker.global_position)
			d = Geometry2D.get_closest_point_to_segment(screen, at, foot).distance_to(screen)
			hit = d <= metre * VictimScript.BEAM_RADIUS
		if hit and d < best_d:
			best_d = d
			best = v
	return best


## The open task (site_tasks.gd: a gas valve, a pump, cones) whose picture over its call is at screen point
## `screen`, or null. The place itself can lie hidden behind a house.
func task_under(screen: Vector2) -> SiteTasks.Task:
	var side: Vector3 = game.camera.global_transform.basis.x
	var best: SiteTasks.Task = null
	var best_d := INF
	for f in game.gas_leaks + game.floods:
		if not is_instance_valid(f) or not f.open() or f.tasks == null or f.tasks.icon_spots().is_empty():
			continue
		for tk: SiteTasks.Task in f.tasks.tasks:
			var at: Vector3 = tk.sprite.global_position
			if not tk.open() or game.camera.is_position_behind(at):
				continue
			var sp: Vector2 = game.camera.unproject_position(at)
			var d := sp.distance_to(screen)
			if d <= (game.camera.unproject_position(at + side * SiteTasks.ICON_GAP * 0.5) - sp).length() and d < best_d:
				best_d = d
				best = tk
	return best


## The burning tile whose flames are drawn at (or within a finger's width of) screen point `screen`;
## (-1, -1) if there is none. pick_cell can't tell: it looks for roofs and the ground, and the line of
## sight through flames at a window or above a roof meets the ground behind them.
func fire_under(screen: Vector2) -> Vector2i:
	var grid: FireGrid = game.grid
	var cam: Camera3D = game.camera
	var none := Vector2i(-1, -1)
	if grid == null:
		return none
	var side := cam.global_basis.x
	var ppm := (cam.unproject_position(game.cam_target + side) - cam.unproject_position(game.cam_target)).length()  # pixels per metre
	var n: Vector3 = cam.project_ray_normal(screen)
	var tap_o: Vector3 = cam.project_ray_origin(screen)
	var front := {}  # what the tap itself lands on, looked up once a flame is near enough
	var ground := pick_cell(screen)
	var open: bool = grid.in_bounds(ground) and grid.bld[grid.idx(ground)] < 0 and not grid.is_burning(ground)
	var to_ground := cam.unproject_position(game.cell_to_world(ground)).distance_to(screen)
	var best := none
	var best_px := INF
	var best_depth := INF
	for i in grid.intensity.size():
		if grid.intensity[i] <= 0.0:
			continue
		var c := grid.cell_of(i)
		for fl in game.fire_vis.flames_of(i, cam.global_basis.z):
			var foot: Vector3 = fl[0]
			var a := cam.unproject_position(foot)
			var tip := foot + Vector3(0.0, fl[1], 0.0)
			var b := cam.unproject_position(tip)
			var near := Geometry2D.get_closest_point_to_segment(screen, a, b)
			var px := near.distance_to(screen)
			if px > float(fl[2]) * ppm:
				# Beside the flames: they still count, unless the tap is closer to the middle of an open tile.
				if px > FIRE_TAP_PX or (open and to_ground < px):
					continue
			var at := foot.lerp(tip, near.distance_to(a) / maxf(b.distance_to(a), 0.001))
			var depth := (at - tap_o).dot(n)
			if px > best_px + FIRE_TIE_PX or (px > best_px - FIRE_TIE_PX and depth >= best_depth):
				continue
			if front.is_empty():
				front = _surface(tap_o, n)
			if front.bld >= 0 and front.bld != grid.bld[i] and front.dist < depth - 0.3:
				continue  # the tap is on a building that stands in front of this fire
			var o: Vector3 = cam.project_ray_origin(near)
			if _surface(o, n).dist < (at - o).dot(n) - 0.3:
				continue  # hidden from view
			best = c
			best_px = px
			best_depth = depth
	return best


## The first building the line from o in direction n meets, walls included: {dist: how far along it (INF:
## none), bld: the building (-1: none)}.
func _surface(o: Vector3, n: Vector3) -> Dictionary:
	var grid: FireGrid = game.grid
	var out := {"dist": INF, "bld": -1}
	if n.y >= -0.01 or game.pick_heights.is_empty():
		return out
	var t: float = (game.pick_heights[0] - o.y) / n.y
	var end: float = -o.y / n.y
	while t < end:
		var p := o + n * t
		var c: Vector2i = game.world_to_cell(p)
		if grid.in_bounds(c):
			var i := grid.idx(c)
			if grid.bld[i] >= 0 and p.y <= game._tile_top(i):
				return {"dist": t, "bld": grid.bld[i]}
		t += SIGHT_STEP
	return out


## Flames are drawn at screen point `screen` and what stands at world point p is hidden behind the building
## there: a tap on the flames doesn't mean it.
func _behind_flames(p: Vector3, screen: Vector2) -> bool:
	if fire_under(screen).x < 0:
		return false
	var o: Vector3 = game.camera.project_ray_origin(screen)
	var n: Vector3 = game.camera.project_ray_normal(screen)
	return _surface(o, n).dist < (p - o).dot(n) - TILE * 0.5


func ground_point(screen: Vector2) -> Vector3:
	var o: Vector3 = game.camera.project_ray_origin(screen)
	var n: Vector3 = game.camera.project_ray_normal(screen)
	var hit = Plane(Vector3.UP, 0.0).intersects_ray(o, n)
	return hit if hit != null else Vector3(-999, 0, -999)


## Picks the tile under the mouse, checking building roofs before the ground. What is drawn over everything
## comes first: a tap on a rescue beacon's badge means the person, one on a task's picture the place of that
## task, and one on a beacon's beam the person again (the beam is wide enough to cover a picture behind it).
func pick_cell(screen: Vector2) -> Vector2i:
	var grid: FireGrid = game.grid
	if grid == null:
		return Vector2i(-1, -1)
	var calling := beacon_under(screen, true)
	if calling != null:
		return calling.cell
	var tk := task_under(screen)
	if tk != null:
		return tk.cell
	calling = beacon_under(screen)
	if calling != null:
		return calling.cell
	var o: Vector3 = game.camera.project_ray_origin(screen)
	var n: Vector3 = game.camera.project_ray_normal(screen)
	for hgt in game.pick_heights:
		var hit = Plane(Vector3.UP, hgt).intersects_ray(o, n)
		if hit == null:
			continue
		var c: Vector2i = game.world_to_cell(hit)
		if grid.in_bounds(c):
			var i := grid.idx(c)
			if grid.bld[i] >= 0 and absf(game._tile_top(i) - hgt) < 0.01:
				return c
	return game.world_to_cell(ground_point(screen))


func update_hover() -> void:
	var grid: FireGrid = game.grid
	if game.world == null or grid == null:
		return
	game.hover = order_cell(game.selected if is_instance_valid(game.selected) else null, game.get_viewport().get_mouse_position())
	var valid := grid.in_bounds(game.hover)
	game.hover_mesh.visible = valid and game.in_mission()
	game.range_mesh.visible = false
	game.preview_supply = ""
	game.hose_preview.clear_line()
	if not valid:
		return
	var i := grid.idx(game.hover)
	game.hover_mesh.position = game.cell_to_world(game.hover) + Vector3(0, game._tile_top(i) + 0.08, 0)
	var ok := true
	# With an engine selected: where it would park, and its deck-gun reach.
	if game.selected and is_instance_valid(game.selected) and game.selected.kind == MobileUnitScript.Kind.ENGINE:
		var parks: bool = grid.mat[i] != D.Mat.BUILDING and not grid.is_burning(game.hover) and not grid.lot_set.has(game.hover)
		ok = parks or grid.is_burning(game.hover)  # a fire is a target, not a parking spot
		var ecyl := game.range_mesh.mesh as CylinderMesh
		ecyl.top_radius = (D.ENGINE_RANGE + 0.5) * TILE
		ecyl.bottom_radius = ecyl.top_radius
		game.range_mesh.position = game.cell_to_world(game.hover) + Vector3(0, 0.05, 0)
		game.range_mesh.visible = parks
	game.hover_mesh.material_override = game.make_mat(Color(0.3, 1.0, 0.4) if ok else Color(1.0, 0.25, 0.2), true, 0.35)
