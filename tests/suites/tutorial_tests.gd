extends "res://tests/test_base.gd"
## The interview tutorial (tutorial.gd, tutorial_view.gd): it starts on a practice station
## with no alarms, plays its scenes (placeholders until the takes are rendered) full screen
## or picture-in-picture, holds the game while a scene plays, and moves on once the player
## has done each task, through to the end and back to the menu.


## Step the game and the tutorial together until cond holds or max_seconds pass.
func _tut_run(cond: Callable, max_seconds: float) -> bool:
	var t := 0.0
	while t < max_seconds:
		if cond.call():
			return true
		game.step(DT)
		game.tutorial.tick(DT)
		t += DT
	return cond.call()


func _at(id: String) -> bool:
	return game.tutorial.scene.get("scene", "") == id


func _tutorial_tests() -> void:
	var Steps = load("res://scripts/core/tutorial_steps.gd")
	var steps: Array = Steps.STEPS.filter(func(st): return st.has("scene")) + Steps.SUB_SCENES.values()
	var missing: Array = steps.filter(func(st): return not ResourceLoader.exists(Steps.video_path(st))).map(func(st): return st.scene)
	check("every scene's take is imported", missing.is_empty() and steps.size() == Steps.LINES.size(), str(missing))
	game.set_menu_state()
	var tut = game.tutorial
	var v = game.hud.tutorial_view
	game.hud.menu_panel.visible = true
	var hp = game.hud.help_panel
	check("the main menu offers the tutorial", game.hud.menu_tutorial.is_visible_in_tree())
	game.hud.menu_tutorial.pressed.emit()
	check("the tutorial starts on a practice station, no alarms", tut.active and game.practice and game.in_mission()
		and game.schedule.is_empty() and not hp.visible)
	check("the intro plays full screen (its video, else the placeholder card with its line)", _at("0") and v.visible
		and v.full.visible and not v.pip.visible and (v.player.visible if v._video else v.card_line.text.begins_with("Jana:")))
	check("the intro's take is imported and plays", v._video and v.playing_video())
	v._on_video_finished()
	# From here on the scenes run on their placeholder timing, so ticking moves them on.
	v.use_videos = false
	tut.tick(100.0)
	v._process(0.0)
	check("a full-screen scene waits for Weiter at its end", _at("0") and v.next_button.visible)
	v.next_button.pressed.emit()
	check("then a PiP scene plays and the game holds still", _at("1.1") and v.pip.visible and not v.full.visible
		and tut.holding() and v.skip_button.visible)
	var vp: Vector2 = game.get_viewport().get_visible_rect().size
	check("the PiP sits top right", v.pip.position.y < vp.y * 0.4 and v.pip.position.x + v.pip.size.x > vp.x - 40.0,
		str(v.pip.get_rect()))
	var big: Vector2 = v.pip.size
	check("... 22.5 % of the screen wide, in the corner", absf(big.x - vp.x * 0.225) < 2.0 and big.y < vp.y * 0.35
		and v.pip.position.y < 120.0, str(v.pip.get_rect()))
	check("... the skip button inside it", v.pip.is_ancestor_of(v.skip_button) and v.pip.get_combined_minimum_size().x <= big.x
		and not v.full_skip.visible, str(v.pip.get_combined_minimum_size()))
	check("... the info panel makes room below it", game.hud.info_panel.offset_top >= v.pip.get_rect().end.y)
	check("while the tour is explained only the house fire is there, no crash and nobody to save",
		tut.task == "camera_tour" and tut.state.stop.kind == "fire" and not tut.fire_out(tut.state.stop.tiles)
		and game.accidents.is_empty())
	check("the view starts on the station, the first stop is still to be found", not tut._reached(tut.state.stop.pos)
		and tut._reached(game.station.bay_center(0)))
	var window: Vector2i = root.size
	var tablet_reached: Array = []
	for size in [Vector2i(1024, 768), Vector2i(1280, 800)]:  # a taller view has a wider circle
		root.size = size
		game.view.frame_station()
		tut._remove_stop(tut.state.stop)
		tut.state.stop = tut._make_stop("fire")
		if tut.state.stop.is_empty() or tut._reached(tut.state.stop.pos):
			tablet_reached.append(root.get_visible_rect().size)
	root.size = window
	check("... on a tablet's 4:3 and 16:10 screen too", tablet_reached.is_empty(), str(tablet_reached))
	game.view.frame_station()
	tut._remove_stop(tut.state.stop)
	tut.state.stop = tut._make_stop("fire")
	var mt: float = game.mission_time
	for i in 100:
		game.step(DT)
	check("while the scene plays the fire waits", not tut.fire_out(tut.state.stop.tiles) and game.mission_time > mt)
	tut.tick(30.0)
	check("a PiP scene moves on by itself: the camera tour", tut.task == "camera_tour"
		and v.task_card.visible and tut.holding())
	_replay_tests(v, big)
	_arrow_place_tests(v)
	var stops: Array = []
	for k in 3:
		stops.append(tut.state.stop)
		check("tour stop %d is the %s, alone on the map" % [k + 1, tut.TOUR[k]], stops[k].kind == tut.TOUR[k]
			and game.accidents.size() == (1 if k == 2 else 0) and (k == 0) == (game.grid.burning_count() > 0))
		game.focus_camera(stops[k].pos)
		tut.tick(0.1)
		check("tour stop %d reached: its scene plays" % (k + 1), _at(["1.1a", "1.1b", "1.1c"][k]))
		v.skip_button.pressed.emit()
	check("after the tour its incidents are gone", game.victims.is_empty() and game.accidents.is_empty()
		and tut.fire_out(stops[0].tiles) and _at("1.2"),
		"victims %s accidents %d out %s scene %s" % [game.victims.map(func(x): return [x.cell, x == stops[1].node, x.is_queued_for_deletion()]), game.accidents.size(), tut.fire_out(stops[0].tiles), tut.scene.get("scene", tut.task)])
	tut.skip()
	game.view.zoom(5.0)
	tut.tick(0.1)
	check("zooming completes the zoom task", _at("1.3"))
	game.view.turn_camera(1.0)
	tut.tick(0.1)
	check("turning while it is still explained counts", _at("1.3") and tut.task_done)
	tut.skip()
	check("... and the tutorial goes straight on past the task", _at("1.4"))
	check("edge arrow: the house burns while Jana explains the arrows", tut.task == "edge_arrow"
		and not tut.fire_out(game.tutorial_fire) and not game.tutorial_fire.is_empty())
	tut.skip()
	tut.arrow_clicked = true
	tut.tick(0.1)
	check("clicking the arrow completes it", _at("1.5"))
	var arrow_fire: Array = game.tutorial_fire
	tut.skip()
	check("a new chapter: the last fire is out, a new house burns as Michael announces it", _at("2.1")
		and tut.fire_out(arrow_fire) and not game.tutorial_fire.is_empty() and not tut.fire_out(game.tutorial_fire),
		"%s old %s out %s new %s" % [tut.scene.get("scene", tut.task), arrow_fire, tut.fire_out(arrow_fire), game.tutorial_fire])
	tut.skip()
	check("select the engine", tut.task == "select_engine" and tut.target() != null)
	for i in 600:
		game.step(DT)
	check("left alone for a minute the fire neither spreads nor burns out", game.grid.burning_count() == 1
		and not tut.fire_out(game.tutorial_fire), "%d tiles" % game.grid.burning_count())
	var eng: Node3D = tut.engine()
	game._set_selected(eng)
	tut.tick(0.1)
	tut.skip()
	eng.order_move(game.tutorial_fire[0])
	tut.tick(0.1)
	check("sent out: a live scene plays while it drives", _at("2.3") and not tut.holding())
	tut.skip()
	check("the engine puts the fire out", _tut_run(func(): return _at("2.4"), 400.0), "task %s" % tut.task)
	tut.skip()
	tut.skip()
	check("foam task: a fat fire near the engine", tut.task == "foam")
	eng.set_agent(D.Agent.FOAM)
	if not game.tutorial_fire.is_empty():
		eng.order_move(game.tutorial_fire[0])
	check("foam puts out the fat fire", _tut_run(func(): return _at("3.2"), 400.0), "task %s" % tut.task)
	tut.skip()
	tut.skip()
	game._set_selected(eng)
	game.return_selected()
	tut.tick(0.1)
	check("sending it home completes the home task", _at("4.2"), "at %s %s home %s ret %s" % [tut.scene.get("scene", ""), tut.task, eng.at_home, eng.returning])
	tut.skip()
	tut.skip()
	game.toggle_pause()
	tut.tick(0.1)
	check("pause: done, and the game runs again", _at("5.2") and not game.paused)
	tut.skip()
	game.toggle_slowmo()
	tut.tick(0.1)
	check("slow motion: done", _at("5.3") and not game.manual_slow)
	tut.skip()
	game.toggle_fast_forward()
	tut.tick(0.1)
	check("fast forward: done", _at("6.1") and not game.fast_forward)
	tut.put_out(tut.state.fire)
	tut.index -= 1  # the scene that brings the next fire, once more
	game.fast_forward = true
	tut._next()
	check("a new incident of the tutorial ends fast forward", _at("6.1") and not game.fast_forward)
	tut.skip()
	check("mouse-only call: a house burns", tut.task == "mouse_only" and not tut.state.fire.is_empty())
	var key := InputEventKey.new()
	key.pressed = true
	key.physical_keycode = KEY_W
	tut.note_input(key)
	v._process(0.0)
	check("a key in the mouse-only task shows the hint", tut.keys_used and v.task_hint.visible)
	check("the engine drives there and puts it out", _tut_run(func():
		if tut.task != "mouse_only":
			return _at("6.2")
		if eng.at_home and not tut.fire_out(tut.state.fire):
			eng.order_move(tut.state.fire[0])
		if tut.fire_out(tut.state.fire) and not eng.returning and not eng.at_home:
			game._set_selected(eng)
			game.return_selected()
		return _at("6.2"), 600.0), "task %s" % tut.task)
	tut.skip()
	tut.skip()
	tut.skip()
	check("rescue task: a person waits in a house", tut.task == "rescue" and is_instance_valid(tut.state.victim))
	game.on_victim_saved(tut.state.victim, true)
	tut.tick(0.1)
	check("the person saved completes it", _at("7.3"))
	tut.skip()
	var van: Node3D = tut.carrier()
	game.station_mgr.set_carrier_role(van, "attack")
	tut.tick(0.1)
	check("switching the crew completes it; it is back on rescue for the crash", _at("7.4")
		and game.station_mgr.carrier_role(van) == "rescue")
	tut.skip()
	check("crash task: a wreck with fuel", tut.task == "crash" and is_instance_valid(tut.state.get("wreck")), "%s %s" % [tut.task, tut.state])
	tut.clear_wreck(tut.state.wreck)
	tut.tick(0.1)
	check("the wreck cleared completes it", _at("7.5"), "%s %s" % [tut.task, tut.scene.get("scene", "")])
	tut.skip()
	check("bin task: a bin burns", tut.task == "bin")
	if is_instance_valid(tut.state.get("bin")):
		game.bin_fires.erase(tut.state.bin)
		tut.state.bin.queue_free()
	tut.tick(0.1)
	check("the bin out completes it", _at("7.6"))
	tut.skip()
	tut.skip()
	check("the hand points at the menu button (the trees are in its menu)", tut.target() == game.hud.menu_button)
	game.hud.skill_trees.open()
	tut.tick(0.1)
	check("opening the skill trees completes it", _at("8.2"))
	tut.skip()
	var first: String = game.hud.skill_trees.selected
	for id in game.hud.skill_trees.buttons:
		if id != first:
			game.hud.skill_trees.select(id)
			break
	tut.tick(0.1)
	check("tapping a node: the trees stay open, the tutorial waits", tut.task == "tree_node" and game.hud.skill_trees.visible)
	game.hud.skill_trees.close()
	tut.tick(0.1)
	check("closing the trees goes on", _at("8.3"))
	tut.skip()
	check("the outro plays full screen", _at("9.1") and v.full.visible and v.full_skip.is_visible_in_tree())
	v.full_skip.pressed.emit()
	check("the end: back in the menu, the player's own station returns", not tut.active and not game.practice
		and not v.visible)
	await _hand_tests()


## During a task the video is a thumbnail; its replay button plays the last scene again
## without touching the task or the running order.
func _replay_tests(v: Control, big: Vector2) -> void:
	var tut = game.tutorial
	v._layout()
	check("the scene over, the video shrinks to a thumbnail", v.pip.visible and v.pip.size.x < big.x * 0.6
		and v.pip.size.y < big.y * 0.6 and not v.skip_button.visible, str(v.pip.size))
	var rb: Button = v.replay_button
	var min_size: Vector2 = rb.get_combined_minimum_size()
	check("... with a replay button: a picture, big enough to tap", rb.is_visible_in_tree() and rb.icon != null
		and minf(min_size.x, min_size.y) >= 48.0, str(min_size))
	var index: int = tut.index
	var stop: Dictionary = tut.state.stop
	var target: Vector3 = game.cam_target
	game.focus_camera(stop.pos + Vector3(60.0, 0.0, 0.0))  # the stop is not reached yet
	rb.pressed.emit()
	check("replay: the same scene, full size, can be skipped", v.replaying and v._last.scene == "1.1"
		and is_equal_approx(v.pip.size.x, big.x) and v.skip_button.visible and not rb.visible)
	tut.tick(0.1)
	check("... the tutorial stays in its task", tut.index == index and tut.task == "camera_tour"
		and tut.scene.is_empty() and is_same(tut.state.stop, stop) and tut.tour_target() != null)
	v._replay_end = 0
	v._process(0.0)
	check("... over: a thumbnail again, the same task", not v.replaying and rb.visible
		and tut.index == index and tut.task == "camera_tour")
	rb.pressed.emit()
	var esc := InputEventKey.new()
	esc.pressed = true
	esc.physical_keycode = KEY_ESCAPE
	check("Esc ends a replay, not the task", tut.note_input(esc) and not v.replaying and tut.index == index)
	v.use_videos = true
	rb.pressed.emit()
	check("replay plays the take", v.replaying and v._video and v.playing_video())
	v._on_video_finished()
	check("... its end leaves the task alone", not v.replaying and tut.index == index and tut.task == "camera_tour")
	rb.pressed.emit()
	v.skip_button.pressed.emit()
	check("a skipped take falls silent", not v.replaying and v.player.paused and tut.index == index)
	v.use_videos = false
	game.focus_camera(target)


## Edge arrows lie above every panel but keep clear of them, and hide under full-screen cards.
func _arrow_place_tests(v: Control) -> void:
	var hud = game.hud
	var ind = hud.fire_indicators
	check("arrows are drawn above the panels and the tutorial", ind.get_index() == hud.root.get_child_count() - 1)
	v._layout()
	var pip: Rect2 = v.pip.get_global_rect()
	var stop: Vector3 = game.tutorial.state.stop.pos
	var cam: Camera3D = game.camera
	var target: Vector3 = game.cam_target
	# Move the view until the burning house lies behind the video.
	for k in 12:
		var miss: Vector2 = pip.get_center() - cam.unproject_position(stop + Vector3(0, 1, 0))
		var at: Vector2 = cam.get_viewport().get_visible_rect().size * 0.5
		var plane := Plane(Vector3.UP, 0.0)
		var a = plane.intersects_ray(cam.project_ray_origin(at), cam.project_ray_normal(at))
		var b = plane.intersects_ray(cam.project_ray_origin(at - miss), cam.project_ray_normal(at - miss))
		if a == null or b == null or miss.length() < 4.0:
			break
		game.cam_target += b - a
		game.view.update_camera()
	ind._process(0.0)
	var blocked: Array = hud.blocking_rects()
	check("the video counts as a panel", blocked.has(pip))
	check("a fire behind the video gets an arrow", ind.sites.size() == 1, "%s, fire at %s" % [pip, cam.unproject_position(stop)])
	var clear := true
	for s in ind.sites:
		for r: Rect2 in blocked:
			clear = clear and not r.grow(ind.HIT_RADIUS).has_point(s.screen)
	check("... clear of every panel, so it can be tapped and covers no button", clear and ind.visible
		and ind.sites.size() == 1 and ind._has_point(ind.sites[0].screen), str(ind.sites.map(func(s): return s.screen)))
	hud.skill_trees.visible = true
	ind._process(0.0)
	check("no arrows over the skill trees", not ind.visible)
	hud.skill_trees.visible = false
	hud.help_panel.visible = true
	ind._process(0.0)
	check("... nor over the help card", not ind.visible)
	hud.help_panel.visible = false
	ind._process(0.0)
	check("... back once it is closed", ind.visible)
	game.cam_target = target
	game.view.update_camera()


# ------------------------------------------------------------------ the guide hand

const HAND_PRESSES := 16  # a task the hand can't get done in this many presses is stuck


## A frame of the game as the player sees it: the HUD up to date and laid out, the hand on its target.
func _hand_frame() -> void:
	game.hud.refresh()
	await runner.process_frame
	game.hud.tutorial_view._process(0.0)
	game.hud.refresh()


## Left click at screen point p, through the viewport like real input.
func _click(p: Vector2) -> void:
	for down in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = down
		ev.position = p
		ev.global_position = p
		game.get_viewport().push_input(ev, true)


## The hand shows with its fingertip on button b.
func _hand_on(b: Control) -> bool:
	return game.hud.guide_hand.visible and b != null and b.is_visible_in_tree() \
		and b.get_global_rect().has_point(game.hud.guide_tip)


## The hand shows with its fingertip where a click sends the selected unit to one of `tiles`, or on the
## edge arrow that brings the view there.
func _hand_at(tiles: Array, pos: Vector3) -> bool:
	var hud = game.hud
	var arrow = hud.fire_indicators.arrow_at(pos)
	if arrow != null:
		return hud.guide_hand.visible and hud.fire_indicators._has_point(hud.guide_tip)
	return hud.guide_hand.visible and game.view.order_cell(game.selected, hud.guide_tip) in tiles


## The whole hand is on the screen at both ends of its bobbing.
func _hand_fits() -> bool:
	var hud = game.hud
	var down: bool = hud.guide_hand.flip_v
	var x: float = hud.guide_tip.x - (1.0 - hud.HAND_TIP.x if hud.guide_hand.flip_h else hud.HAND_TIP.x) * hud.HAND
	var y: float = hud.guide_tip.y - ((1.0 - hud.HAND_TIP.y) * hud.HAND + hud.HAND_BOB if down else hud.HAND_TIP.y * hud.HAND)
	var room := Rect2(x, y, hud.HAND, hud.HAND + hud.HAND_BOB)
	return Rect2(Vector2.ZERO, hud.root.size).grow(1.0).encloses(room)


## Does the current task by clicking nothing but the spot the hand points at. The steps clicked in order
## (each once in a row, "?" where the hand did not fit the screen); ends with "stuck" if the task does not get done.
func _follow(max_seconds := 600.0) -> Array:
	var tut = game.tutorial
	var index: int = tut.index
	var out: Array = []
	var presses := 0
	var t := 0.0
	while tut.index == index and t < max_seconds and presses < HAND_PRESSES:
		await _hand_frame()
		if game.hud.guide_hand.visible:
			var name: String = tut.guide.step().name + ("" if _hand_fits() else "?")
			if out.is_empty() or out.back() != name:
				out.append(name)
			presses += 1
			_click(game.hud.guide_tip)
			tut.tick(0.0)
			for i in 3:
				game.step(DT)
			t += DT * 3.0
		else:
			for i in 10:
				if tut.index == index:
					game.step(DT)
					tut.tick(DT)
			t += DT * 10.0
	if tut.index == index:
		out.append("stuck")
	return out


## Skips scenes until task `task` waits for the player.
func _to_task(task: String) -> void:
	var tut = game.tutorial
	while tut.active and not (tut.task == task and tut.scene.is_empty()):
		if tut.scene.is_empty():
			tut._next()
		else:
			tut.skip()


func _hand_tests() -> void:
	pass
