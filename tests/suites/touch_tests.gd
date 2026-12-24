extends "res://tests/test_base.gd"
## Touch and on-screen buttons: taps, drags, icons, the fail card and the mobile bar.


## One finger down and up at screen point p (a tap), or dragged by `drag` pixels first.
func _touch(p: Vector2, drag := Vector2.ZERO) -> void:
	var down := InputEventScreenTouch.new()
	down.index = 0
	down.position = p
	down.pressed = true
	game._unhandled_input(down)
	var at := p
	if drag != Vector2.ZERO:
		for k in 6:
			var mv := InputEventScreenDrag.new()
			mv.index = 0
			mv.relative = drag / 6.0
			at += drag / 6.0
			mv.position = at
			game._unhandled_input(mv)
	var up := InputEventScreenTouch.new()
	up.index = 0
	up.position = at
	up.pressed = false
	game._unhandled_input(up)


## Right mouse button down and up at screen point p (a right-click), or dragged by `drag` pixels first.
func _right_mouse(p: Vector2, drag := Vector2.ZERO) -> void:
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_RIGHT
	down.pressed = true
	down.position = p
	game._unhandled_input(down)
	var at := p
	if drag != Vector2.ZERO:
		for k in 6:
			var mv := InputEventMouseMotion.new()
			mv.relative = drag / 6.0
			at += drag / 6.0
			mv.position = at
			game._unhandled_input(mv)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_RIGHT
	up.pressed = false
	up.position = at
	game._unhandled_input(up)


func _screen_of(p: Vector3) -> Vector2:
	return game.camera.unproject_position(p)


## Tablets: every action works by touch (taps, drags, on-screen buttons), no keys or right-click.
## Pictures for players who can't read: every choice has an icon.
func _icon_tests(eng: Node3D) -> void:
	var Icons = load("res://scripts/ui/icons.gd")
	var missing: Array[String] = []
	for n in Icons.AGENTS + Icons.ROLES + Icons.VEHICLES + Icons.VEHICLE_STATES + Icons.STATUS + Icons.FIRES:
		var t: Texture2D = Icons.tex(n, 32)
		if t == null or t.get_width() != 32:
			missing.append(n)
	check("every agent, role, vehicle and fire icon draws", missing.is_empty(), str(missing))
	var hud = game.hud
	var all_icons := true
	for b: Button in hud.play_controls.agent_buttons + hud.play_controls.role_buttons:
		all_icons = all_icons and b.icon != null
	check("agent and role buttons carry a picture", all_icons)
	hud.bay_shop.bay_sig = ""
	hud.refresh()
	var cards := 0
	var iconed := 0
	for b in hud.bay_shop.bar_buttons():
		if b is Button and not b.is_queued_for_deletion():
			cards += 1
			var pictured: bool = b.icon != null
			for ch in b.get_children():
				pictured = pictured or (ch is TextureRect and ch.texture != null)
			iconed += 1 if pictured else 0
	check("every bay card carries a vehicle picture", cards >= 2 and iconed == cards, "%d of %d" % [iconed, cards])
	check("engine shows its agent above it", eng.world_icon != null and eng.world_icon.visible
		and eng.world_icon_name == Icons.agent(eng.agent), eng.world_icon_name)
	var before: Texture2D = eng.world_icon.texture
	eng.set_agent((eng.agent + 1) % 3)
	check("switching the agent changes the engine's picture", eng.world_icon.texture != before
		and eng.world_icon_name == Icons.agent(eng.agent))
	eng.set_agent(D.Agent.WATER)


func _touch_tests() -> void:
	game.station_mgr.reset_station()
	_quiet_start()
	game.money = 9000.0
	var g: FireGrid = game.grid
	var hud = game.hud
	game.step(90.0)  # mission time and the in-game clock now differ
	game.callout("clock check")
	check("the radio log stamps lines with the in-game clock, not the time played",
		hud.callouts.back() == "[%s] clock check" % game.clock_text(), hud.callouts.back())
	var eng: Node3D = game.station_mgr.bay_vehicle(0)
	var car: Node3D = game.station_mgr.bay_vehicle(1)
	game.focus_camera(eng.position)
	game._set_selected(null)
	hud.shop_panel.visible = true  # the shop is open when the unit is picked (FIREGAME-134)
	_touch(_screen_of(eng.position))
	check("tap on an engine selects it", game.selected == eng, "selected %s" % game.selected)
	hud.refresh()
	check("picking a unit closes the shop", not hud.shop_panel.visible)
	check("action panel shows for the selection", hud.action_panel.visible)
	var ends: Control = hud.end_panel
	check("end card: the arrows between pages of blocks are finger-sized pictures", [ends.prev_button, ends.more_button].all(func(b):
		return b.icon != null and b.custom_minimum_size.x >= hud.TOUCH_MIN and b.custom_minimum_size.y >= hud.TOUCH_MIN))
	_icon_tests(eng)
	var dest := Vector2i(30, 21)  # a street near the station (as in the station tests)
	game.focus_camera(game.cell_to_world(dest))
	var before_cam: Vector3 = game.cam_target
	_touch(_screen_of(game.cell_to_world(dest)), Vector2(60, 30))
	check("a drag pans the view and gives no order", game.cam_target.distance_to(before_cam) > 0.5
		and eng.at_home and game.selected == eng, "cam moved %.2f" % game.cam_target.distance_to(before_cam))
	_touch(_screen_of(game.cell_to_world(dest)))
	check("with a unit selected, a tap on a tile sends it there", run_until(func(): return not eng.at_home, 15.0),
		"dest %s at_home %s" % [dest, eng.at_home])
	# Mouse: a left-click orders the selected unit too (same as a tap).
	var car2: Node3D = game.station_mgr.bay_vehicle(1)
	game._set_selected(car2)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = _screen_of(game.cell_to_world(dest + Vector2i(0, 2)))
	game._unhandled_input(click)
	check("a left-click on a tile sends the selected vehicle", run_until(func(): return not car2.at_home, 15.0))
	# A click on another vehicle selects it, wherever on its body; a click on one in its bay too.
	run_until(func(): return car2.path.is_empty() and car2.st == car2.St.PARKED, 60.0)
	game._set_selected(eng)
	game.focus_camera(car2.position)
	var tail: Vector3 = car2.model.global_transform * Vector3(0, 1.0, car2.walk_box().end.y - 0.5)
	_touch(_screen_of(tail))
	check("with a unit selected, a click on another vehicle's tail selects it", game.selected == car2, "selected %s" % game.selected)
	eng.order_return()
	run_until(func(): return eng.at_home, 90.0)
	game.focus_camera(eng.position)
	_touch(_screen_of(eng.position))
	check("... and so does a click on one in its bay", game.selected == eng and car2.st == car2.St.PARKED)
	var tab := InputEventKey.new()
	tab.physical_keycode = KEY_TAB
	tab.pressed = true
	game._unhandled_input(tab)
	check("Tab selects the next vehicle", game.selected == car2)
	game._unhandled_input(tab)
	check("... and goes round", game.selected == eng)
	tab.shift_pressed = true
	game._unhandled_input(tab)
	check("Shift+Tab goes back", game.selected == car2)
	# Mouse: holding the right button and dragging pans and gives no order; a right-click
	# without dragging still orders, on release.
	game.return_selected()  # the carrier sent above drives home first
	run_until(func(): return car2.at_home, 40.0)
	game._set_selected(car2)
	var spot := _screen_of(game.cell_to_world(dest + Vector2i(0, 2)))
	var cam_before: Vector3 = game.cam_target
	_right_mouse(spot, Vector2(80, 40))
	check("a right-drag pans the view", game.cam_target.distance_to(cam_before) > 0.5,
		"cam moved %.2f" % game.cam_target.distance_to(cam_before))
	game.step(1.0)
	check("a right-drag gives no order", car2.at_home and game.selected == car2)
	game.focus_camera(game.cell_to_world(dest))
	_right_mouse(_screen_of(game.cell_to_world(dest + Vector2i(0, 2))))
	check("a right-click without dragging sends the selected vehicle", run_until(func(): return not car2.at_home, 15.0))
	game._set_selected(eng)
	# Action bar: agents, pause, slow-mo, back to the station.
	hud.refresh()
	hud.play_controls.agent_buttons[D.Agent.FOAM].pressed.emit()
	check("action bar Foam button switches the engine's agent", eng.agent == D.Agent.FOAM)
	hud.play_controls.agent_buttons[D.Agent.CO2].pressed.emit()
	check("action bar CO2 button", eng.agent == D.Agent.CO2)
	hud.play_controls.pause_button.pressed.emit()
	check("Pause button pauses", game.paused)
	hud.play_controls.pause_button.pressed.emit()
	check("Pause button resumes", not game.paused)
	hud.play_controls.slow_button.pressed.emit()
	check("Slow-mo button", game.manual_slow)
	hud.play_controls.slow_button.pressed.emit()
	game._set_selected(eng)
	var zoom_before: float = game.cam_zoom
	game.view.zoom_by(1.5)
	check("pinch zooms in", game.cam_zoom < zoom_before)
	# Carrier: crew type by button.
	game._set_selected(car)
	hud.refresh()
	check("carrier: crew type buttons show", hud.play_controls.role_buttons[0].get_parent().visible)
	check("info box is short by default (I for details)", hud.info_text().count("\n") <= 3 and not hud.info_expanded)
	hud.play_controls.role_buttons[1].pressed.emit()
	check("Attack button switches the carrier crew to a hand line", game.station_mgr.carrier_role(car) == "attack")
	hud.refresh()
	hud.play_controls.agent_buttons[D.Agent.FOAM].pressed.emit()
	check("carrier attack crew takes the agent from the buttons", car.dropped.agent == D.Agent.FOAM)
	hud.play_controls.role_buttons[0].pressed.emit()
	check("Rescue button switches back", game.station_mgr.carrier_role(car) == "rescue")
	# Tap the selected unit again: let go.
	game.focus_camera(car.position)
	_touch(_screen_of(car.position))
	check("tap on the selected unit lets it go", game.selected == null, "selected %s" % game.selected)
	# Buying needs a second tap.
	hud.bay_shop.bay_sig = ""
	hud.refresh()
	var build_btn: Button = null
	for b in hud.bay_shop.bar_buttons():
		if b is Button and (b as Button).text.begins_with("Build bay"):
			build_btn = b
	check("bay bar offers a new bay", build_btn != null)
	if build_btn:
		build_btn.pressed.emit()
		check("first tap on Build only asks to confirm", not game.station_mgr.bay_building(2))
		hud.refresh()
		var again: Button = null
		for b in hud.bay_shop.bar_buttons():
			if b is Button and (b as Button).text.begins_with("Tap again"):
				again = b
		check("button now says tap again to confirm", again != null)
		if again:
			again.pressed.emit()
		check("second tap builds the bay", game.station_mgr.bay_building(2))
	# Touch-sized buttons everywhere.
	var small: Array[String] = []
	for b in hud.find_children("*", "Button", true, false):
		if (b as Button).custom_minimum_size.y < 48.0:
			small.append((b as Button).text.replace("\n", " "))
	check("every HUD button is at least 48 px tall", small.is_empty(), ", ".join(small))
	_pressed_text_tests()
	_top_bar_tests()
	_mobile_bar_tests()
	_fail_card_tests()
	_escape_tests()
	await _picker_symbol_tests()
	await _tree_double_tap_tests()
	_shop_button_tests()


## A button's words stay readable while it is held or picked: their colour stands out from
## the button's own box in those states.
func _pressed_text_tests() -> void:
	var hud = game.hud
	hud._refresh_menu()  # fills in the save panel's text
	hud.saves_card.pick_mode(game.endless)  # gives the mode tiles their look
	hud.confirm_key = "del1"
	hud.confirm_ms = Time.get_ticks_msec()
	var sure: Button = hud.saves_card._delete_button(1)  # "Sure?", as after a first tap
	hud.saves_card.row.add_child(sure)
	var bad: Array[String] = []
	var seen := 0
	for b: Button in hud.root.find_children("*", "Button", true, false):
		if b.text.strip_edges() == "" or b.is_queued_for_deletion():
			continue
		for st in ["pressed", "hover_pressed"]:
			if st == "hover_pressed" and not b.toggle_mode:
				continue
			var sb := b.get_theme_stylebox(st) as StyleBoxFlat
			if sb == null or sb.bg_color.a < 0.5:
				continue  # see-through: drawn on its dark panel
			seen += 1
			var a := b.get_theme_color("font_%s_color" % st).get_luminance()
			var c := sb.bg_color.get_luminance()
			if absf(a - c) < 0.25:
				bad.append("%s (%s)" % [b.text.replace("\n", " "), st])
	check("the words on a held or picked button stay readable (%d looks)" % seen, seen > 20 and bad.is_empty(), ", ".join(bad))
	sure.free()
	hud.confirm_key = ""
	hud.close_cards()


## Escape closes the topmost overlay, one per press, like its close or back button.
func _escape_tests() -> void:
	var hud = game.hud
	var esc := InputEventKey.new()
	esc.physical_keycode = KEY_ESCAPE
	esc.pressed = true
	hud.nav_trees_button.disabled = false
	hud.nav_trees_button.pressed.emit()
	check("the main menu's Skill trees button opens the skill trees", hud.skill_trees.visible)
	hud.looks.open()
	game._unhandled_input(esc)
	check("Esc closes the looks card first", not hud.looks.visible and hud.skill_trees.visible)
	game._unhandled_input(esc)
	check("Esc then closes the skill trees", not hud.skill_trees.visible and hud.menu_nav.is_visible_in_tree())
	hud.looks.open()
	hud.looks._tap("uniform", "")  # nothing by that id: treated as locked
	check("a locked look shows its skill tree node", hud.skill_trees.visible and not hud.looks.visible)
	game._unhandled_input(esc)
	check("Esc there goes back to the looks page", not hud.skill_trees.visible and hud.looks.visible)
	game._unhandled_input(esc)
	check("... and then to the main menu", not hud.looks.visible and not hud.skill_trees.visible)
	hud._open_station()
	game._unhandled_input(esc)
	check("Esc then closes the station card", not hud.station_panel.visible and hud.menu_panel.visible)
	hud.toggle_help()
	game._unhandled_input(esc)
	check("Esc closes the help card", not hud.help_panel.visible)
	game._unhandled_input(esc)
	check("Esc with nothing open leaves the menu", hud.menu_panel.visible)


## Vehicle picker: a tap on a symbol opens its explanation and leaves the card alone.
func _picker_symbol_tests() -> void:
	var pk = game.hud.picker
	pk.open_swap(0)
	await game.get_tree().process_frame
	await game.get_tree().process_frame
	var card: Button = pk.cards["engine_lf8"]
	var sym: Control = card.find_children("*", "CenterContainer", true, false)[0]
	_click(sym.get_global_rect().get_center())
	check("a tap on a card's symbol explains it", pk.bubble.visible and pk.bubble_of == sym and pk.bubble_text.text != "")
	await game.get_tree().process_frame  # its text wraps, then it finds its place
	check("... inside the screen", pk.get_global_rect().encloses(pk.bubble.get_global_rect()),
		"%s in %s" % [pk.bubble.get_global_rect(), pk.get_global_rect()])
	check("... and does not pick the card", pk.armed == "" and pk.visible)
	_click(card.get_global_rect().position + Vector2(card.size.x * 0.4, 30.0))
	check("a tap on the card itself picks it and closes the explanation", pk.armed == "engine_lf8" and not pk.bubble.visible)
	pk.close()


## Skill trees: a double click or double tap on a node that can be bought unlocks it, once.
func _tree_double_tap_tests() -> void:
	var c = game.career
	var kept := [c.lifetime, c.spent, c.nodes.duplicate(), c.ready_override]
	# A new HUD: the end card of an earlier shift may still be counting its stars, and would put
	# its "NEW!" card over the page.
	game._rebuild_hud(false)
	await game.get_tree().process_frame
	var page = game.hud.skill_trees
	var ids: Array = D.TREES[1].nodes.map(func(nd): return str(nd.id))
	c.ready_override = {}
	for id in ids + ["uniforms"]:
		c.ready_override[id] = true
	for way in [["mouse", _click], ["touch", _finger_tap]]:
		var what: String = way[0]
		var tap: Callable = way[1]
		var reset := func(stars: int, owned: Array) -> void:
			c.lifetime = stars
			c.spent = 0
			c.nodes.assign(owned)
			page.selected = ids[0]
			page.open()
			page.refresh()
			for i in 2:  # the rebuilt nodes find their places
				await game.get_tree().process_frame
		var at := func(id: String) -> Vector2: return page.buttons[id].get_global_rect().get_center()
		var cost: int = D.tree_node(ids[0]).cost
		await reset.call(50, [])
		page.selected = ids[3]
		var p: Vector2 = at.call(ids[0])
		tap.call(p)
		check("%s: one tap on a node only selects it" % what, page.selected == ids[0] and c.nodes.is_empty() and c.spent == 0,
			"%s %s" % [page.selected, c.nodes])
		await game.get_tree().process_frame
		await game.get_tree().process_frame
		tap.call(p)
		check("%s: the second tap unlocks it like the button, the next node is picked" % what,
			c.nodes == [ids[0]] and c.spent == cost and page.selected == ids[1], "%s spent %d" % [c.nodes, c.spent])
		for i in 3:
			await game.get_tree().process_frame
			tap.call(p)
		check("%s: more quick taps buy nothing else" % what, c.nodes == [ids[0]] and c.spent == cost, str(c.nodes))
		# Two nodes, both for sale: the first of two trees.
		await reset.call(50, [])
		var other: String = D.TREES[0].nodes[0].id
		c.ready_override[other] = true
		page.select(other)
		await game.get_tree().process_frame
		await game.get_tree().process_frame
		for id in [ids[0], other, ids[0]]:
			tap.call(at.call(id))
			await game.get_tree().process_frame
			await game.get_tree().process_frame
		check("%s: quick taps on two nodes are no double tap" % what, c.nodes.is_empty() and page.selected == ids[0], str(c.nodes))
		# Too slow: the first tap is out of time.
		await reset.call(50, [])
		tap.call(at.call(ids[0]))
		page._last_tap_ms -= int(D.DOUBLE_TAP_TIME * 1000.0) + 1
		await game.get_tree().process_frame
		await game.get_tree().process_frame
		tap.call(at.call(ids[0]))
		check("%s: two slow taps are no double tap" % what, c.nodes.is_empty() and page.selected == ids[0])
		# Drags: off the node, and along it.
		for drag in [Vector2(0, -60), Vector2(30, 0)]:
			await reset.call(50, [])
			p = at.call(ids[0])
			tap.call(p)
			await game.get_tree().process_frame
			await game.get_tree().process_frame
			tap.call(p, drag)
			await game.get_tree().process_frame
			await game.get_tree().process_frame
			tap.call(p)
			check("%s: a drag by %s is no part of a double tap" % [what, drag], c.nodes.is_empty(), str(c.nodes))
		# Refused: locked, too expensive, owned. Nothing spent, the card says why.
		for no in [["before", ids[1], 50, []], ["stars", ids[0], 0, []], ["owned", ids[0], 50, [ids[0]]],
				["owned", "uniforms", 50, ["uniforms"]], ["soon", ids[0], 50, []]]:
			await reset.call(no[2], no[3])
			c.ready_override[ids[0]] = no[0] != "soon"
			for i in 2:
				tap.call(at.call(no[1]))
				await game.get_tree().process_frame
				await game.get_tree().process_frame
			var why := tr("trees.why." + no[0])
			if no[0] == "stars":
				why = tr_n("trees.why.stars", "trees.why.stars", c.node_left(no[1])) % c.node_left(no[1])
			check("%s: a double tap on a node (%s, %s) buys nothing, its card says why" % [what, no[1], no[0]],
				c.nodes == no[3] and c.spent == 0 and page.selected == no[1] and page.visible and not game.hud.looks.visible
				and page.unlock_button.get_meta("block") == no[0] and page.detail_desc.text.ends_with(why),
				"%s spent %d, picked %s (%s)" % [c.nodes, c.spent, page.selected, page.unlock_button.get_meta("block")])
		c.ready_override[ids[0]] = true
	page.close()
	c.lifetime = kept[0]
	c.spent = kept[1]
	c.nodes.assign(kept[2])
	c.ready_override = kept[3]


## A finger tap (or drag) at screen point p, sent as the system sends it: the engine makes the
## mouse events the buttons react to.
func _finger_tap(p: Vector2, drag := Vector2.ZERO) -> void:
	var xf: Transform2D = root.get_final_transform()
	var points := [p, p + drag, p + drag]
	for k in 3:
		var ev: InputEvent
		if k == 1:
			if drag == Vector2.ZERO:
				continue
			ev = InputEventScreenDrag.new()
			ev.relative = xf.basis_xform(drag)
		else:
			ev = InputEventScreenTouch.new()
			ev.pressed = k == 0
		ev.index = 0
		ev.position = xf * points[k]
		Input.parse_input_event(ev)
		Input.flush_buffered_events()


## Left click (or drag) at screen point p, through the viewport like real input.
func _click(p: Vector2, drag := Vector2.ZERO) -> void:
	for down in [true, false]:
		if not down and drag != Vector2.ZERO:
			p += drag
			var mv := InputEventMouseMotion.new()
			mv.button_mask = MOUSE_BUTTON_MASK_LEFT
			mv.position = p
			mv.global_position = p
			mv.relative = drag
			game.get_viewport().push_input(mv, true)
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = down
		ev.position = p
		ev.global_position = p
		game.get_viewport().push_input(ev, true)


## Press at screen point p, HELD_FRAMES frames with the game running, then release: a player's click or tap.
## `finger`: as a touch, sent like _finger_tap does. `meanwhile` runs while the button is held.
func _held_tap(p: Vector2, finger: bool, meanwhile := Callable()) -> void:
	const HELD_FRAMES := 5
	for down in [true, false]:
		if finger:
			var touch := InputEventScreenTouch.new()
			touch.index = 0
			touch.pressed = down
			touch.position = root.get_final_transform() * p
			Input.parse_input_event(touch)
			Input.flush_buffered_events()
		else:
			var click := InputEventMouseButton.new()
			click.button_index = MOUSE_BUTTON_LEFT
			click.pressed = down
			click.position = p
			click.global_position = p
			game.get_viewport().push_input(click, true)
		for i in HELD_FRAMES:
			if down and i == 2 and meanwhile.is_valid():
				meanwhile.call()
			game.hud.refresh()  # main.gd does this every frame
			await runner.process_frame


## Mission failed card: limits as picture tiles, big Again / Menu.
func _fail_card_tests() -> void:
	var hud = game.hud
	var cfg: Dictionary = D.DIFFICULTY[game.difficulty]
	game.victims_lost = int(cfg.max_victims_lost)
	game.buildings_lost = 0
	game._check_end()
	check("failed: the fail card shows, not the old end panel", hud.fail_panel.visible and not hud.end_panel.visible)
	var au = game.audio
	check("under the fail card the game sounds are off and a quiet track plays, no fanfare",
		au.shift_over and au.game_bus_muted() and au.music.mood_of(game) == au.Music.Mood.QUIET)
	game.won = true
	check("under the card of a won shift the fanfare plays", au.music.mood_of(game) == au.Music.Mood.SHIFT)
	game.won = false
	var tiles: Array = hud.fail_card.tiles.get_children()
	check("fail card: two limit tiles, people full, buildings not", tiles.size() == 2
		and tiles[0].get_meta("full") and not tiles[1].get_meta("full"))
	var pics := 0
	for t in tiles:
		pics += t.find_children("*", "TextureRect", true, false).size()
	check("fail card: one picture per allowed loss", pics == int(cfg.max_victims_lost) + int(cfg.max_buildings_lost), "%d" % pics)
	check("fail card: saved, fires out and score with icons", hud.fail_card.stats.get_child_count() == 3)
	check("fail card: Again and Menu are big picture buttons", hud.fail_card.again.icon != null and hud.fail_card.menu.icon != null
		and hud.fail_card.again.custom_minimum_size.y >= hud.TOUCH_MIN and hud.fail_card.menu.custom_minimum_size.y >= hud.TOUCH_MIN)
	hud.fail_card.again.pressed.emit()
	check("Again starts a new mission and hides the card", not hud.fail_panel.visible and game.state == game.State.PLAYING
		and game.victims_lost == 0)
	game.victims_lost = int(cfg.max_victims_lost)
	game._check_end()
	hud.fail_card.menu.pressed.emit()
	check("Menu goes to the main menu", not hud.fail_panel.visible and hud.menu_panel.visible)


## On phones/tablets the job bar's buttons sit in the middle, inside the safe area.
## The top bar keeps its width while its numbers count, and its round buttons their places (FIREGAME-202).
func _top_bar_tests() -> void:
	var hud = game.hud
	var pc = hud.play_controls
	hud.refresh()
	var row: Control = pc.pause_button.get_parent()
	var texts: Array = [pc.money_label.text, pc.clock_label.text, pc.saved_label.text, pc.fires_label.text]
	var width := func() -> float: return row.get_combined_minimum_size().x
	var first: float = width.call()
	var off: Array[String] = []
	var money0: float = game.money
	for m in [0, 7, 111, 999, 1111, 9999, 10000, 11111, 48888, 99999, 100000, 111111, 444444, 888888, 999999]:
		game.money = m
		pc.refresh_top()
		if not is_equal_approx(width.call(), first):
			off.append("%s %.1f" % [pc.money_label.text, width.call()])
	game.money = money0
	for c in ["00:00", "11:11", "10:07", "23:59", "04:44", "08:08"]:
		pc._set_number(pc.clock_label, c)
		if not is_equal_approx(width.call(), first):
			off.append("%s %.1f" % [c, width.call()])
	for n in [0, 1, 9, 10, 11, 44, 88, 99]:
		pc._set_number(pc.saved_label, str(n))
		pc._set_number(pc.fires_label, str(n))
		if not is_equal_approx(width.call(), first):
			off.append("%d %.1f" % [n, width.call()])
	check("the top bar keeps its width while money, clock, people and fires count", off.is_empty(),
		"%.1f; %s" % [first, off])
	# At 1280x720 the UI is laid out on 1600x900. The corner buttons need up to 200 px on each side.
	check("... and leaves room at the sides", first <= 1600.0 - 2.0 * 200.0, "%.1f" % first)
	pc._set_number(pc.money_label, "$1.111.111")
	var wide: float = width.call()
	pc._set_number(pc.money_label, "$8.888.888")
	check("... a longer sum widens it once", wide > first and is_equal_approx(width.call(), wide), "%.1f / %.1f" % [wide, width.call()])
	pc.money_label.remove_meta("room")
	pc.money_label.custom_minimum_size.x = 0.0
	pc._set_number(pc.money_label, texts[0], pc.MONEY_ROOM)
	pc.clock_label.text = texts[1]
	pc.saved_label.text = texts[2]
	pc.fires_label.text = texts[3]


func _mobile_bar_tests() -> void:
	var hud = game.hud
	var bar = hud.job_bar
	var JB = bar.get_script()
	hud.refresh()
	_settle_bar(bar)
	var vp: Vector2 = bar.get_viewport_rect().size
	var desk: Rect2 = bar.content_rect()
	check("desktop: bar contents run the full width", desk.position.x <= 20.0 and desk.end.x >= vp.x - 20.0,
		"%s of %s" % [desk, vp])
	# A phone with a camera hole on the left (60 px) and a home strip at the bottom (30 px).
	var safe := Rect2(60, 0, vp.x - 60 - 10, vp.y - 30)
	JB.force_mobile = true
	JB.fake_safe_area = safe
	bar.apply_layout()
	hud.refresh()
	_settle_bar(bar)
	var r: Rect2 = bar.content_rect()
	var mid: float = r.get_center().x - vp.x / 2.0
	check("mobile: bar contents are centred", absf(mid) < 2.0, "off by %.1f, %s" % [mid, r])
	check("mobile: bar contents keep clear of the sides and inside the safe area",
		r.position.x >= safe.position.x + JB.MOBILE_SIDE - 1.0 and r.end.x <= safe.end.x - JB.MOBILE_SIDE + 1.0
		and r.end.y <= safe.end.y + 0.5, "%s safe %s" % [r, safe])
	var outside: Array[String] = []
	for b in bar.buttons():
		var br: Rect2 = b.get_global_rect()
		var view: Rect2 = bar._scroll.get_global_rect()
		if bar._scroll.is_ancestor_of(b):  # cards scrolled out of view are clipped
			br = br.intersection(view)
		if b.is_visible_in_tree() and br.has_area() and not safe.encloses(br):
			outside.append("%s" % br)
	check("mobile: every bar button is inside the safe area", outside.is_empty(), ", ".join(outside))
	var lift: float = hud.BAR_H + 14 + 30
	check("mobile: log and action panels move up with the bar",
		absf(hud.log_panel.offset_bottom + lift) < 0.5 and absf(hud.action_panel.offset_bottom + lift) < 0.5,
		"%.1f / %.1f, want %.1f" % [hud.log_panel.offset_bottom, hud.action_panel.offset_bottom, -lift])
	JB.force_mobile = false
	JB.fake_safe_area = Rect2()
	bar.apply_layout()
	hud.refresh()
	_settle_bar(bar)
	var back: Rect2 = bar.content_rect()
	check("desktop: panels back on the bar", absf(hud.log_panel.offset_bottom + hud.BAR_H + 14) < 0.5,
		"%.1f" % hud.log_panel.offset_bottom)
	check("desktop layout comes back", absf(back.position.x - desk.position.x) < 1.0
		and absf(back.size.x - desk.size.x) < 1.0, "%s vs %s" % [back, desk])


## The Shop button leaves the bar once every bay is built and has its vehicle (FIREGAME-276).
func _shop_button_tests() -> void:
	var sm = game.station_mgr
	var lifetime0: int = game.career.lifetime
	sm.reset_station()
	_quiet_start()
	game.money = 9000.0
	var hud = game.hud
	var bar = hud.job_bar
	var JB = bar.get_script()
	var btn: Button = bar.shop_button
	hud.refresh()
	check("shop button: there while a bay can be built", btn.visible)
	game.money = 0.0
	hud.refresh()
	check("... also when the money is short", btn.visible)
	game.career.lifetime = 0
	hud.refresh()
	check("... and when the next bay is locked behind stars", sm.bay_lock(2) > 0 and sm.next_bay_cost() < 0 and btn.visible)
	game.career.lifetime = 999
	game.money = 9000.0
	for k in [2, 3]:
		sm.build_bay()
		run_until(func(): return sm.bays_built() == k + 1, D.BAY_BUILD_TIME + 1.0)
		sm.buy_vehicle(k, "engine")
	sm.build_bay()
	hud.refresh()
	check("shop button: there while the last bay is being built", sm.bay_building(4) and sm.next_bay_cost() < 0 and btn.visible)
	run_until(func(): return sm.bays_built() == 5, D.BAY_BUILD_TIME + 1.0)
	hud.refresh()
	check("shop button: there while the last bay is empty", sm.bays_built() == D.MAX_BAYS and btn.visible)
	# Widths with more cards than fit, so the scroll area takes all the room there is.
	bar.row.custom_minimum_size.x = 5000.0
	var wide := {}
	for mobile: bool in [false, true]:
		JB.force_mobile = mobile
		bar.apply_layout()
		_settle_bar(bar)
		wide[mobile] = bar._scroll.size.x
	JB.force_mobile = false
	bar.apply_layout()
	# The last vehicle is bought through the open shop and its picker.
	var changes := [0]
	var count := func(): changes[0] += 1
	btn.visibility_changed.connect(count)
	btn.pressed.emit()
	hud.picker.open_buy(4)
	hud.refresh()
	check("shop and picker stay open until the vehicle is bought", hud.shop_panel.visible and hud.picker.visible and btn.visible)
	hud.picker._tap("engine")
	hud.refresh()
	check("... also after the first tap on a card", hud.picker.visible and hud.picker.armed == "engine" and hud.shop_panel.visible)
	hud.picker._tap("engine")
	hud.refresh()
	check("shop button: gone with every bay in use", game.station_vehicles.count("") == 0 and not btn.visible)
	check("... and the shop closes", not hud.shop_panel.visible and not hud.picker.visible and not game.paused)
	for i in 5:
		hud.refresh()
	check("... its visibility is set once, not every frame", changes[0] == 1, "%d changes" % changes[0])
	btn.visibility_changed.disconnect(count)
	var freed: float = btn.custom_minimum_size.x + bar._hb.get_theme_constant("separation")
	for mobile: bool in [false, true]:
		JB.force_mobile = mobile
		bar.apply_layout()
		hud.refresh()
		_settle_bar(bar)
		var name := "mobile" if mobile else "desktop"
		check("%s: the bar's scroll area takes the button's room" % name, absf(bar._scroll.size.x - wide[mobile] - freed) < 1.0,
			"%.1f, was %.1f, button %.1f" % [bar._scroll.size.x, wide[mobile], freed])
		check("%s: ... with no gap at its right end" % name,
			absf(bar._scroll.get_global_rect().end.x - bar.content_rect().end.x) < 1.0)
	bar.row.custom_minimum_size.x = 0.0
	game.station_vehicles[4] = ""
	hud.refresh()
	check("shop button: back at once when a bay is empty again", btn.visible)
	_settle_bar(bar)
	var r: Rect2 = bar.content_rect()
	check("mobile: ... and the bar is centred around it", absf(r.get_center().x - bar.get_viewport_rect().size.x / 2.0) < 2.0, "%s" % r)
	JB.force_mobile = false
	bar.apply_layout()
	game.station_vehicles.assign(["engine", "carrier", "engine", "engine", "engine", "engine", "engine"])
	check("shop button: not on the test map, whose full station has more bays", not hud.bay_shop.has_offers())
	game.career.lifetime = lifetime0
	sm.reset_station()
	_quiet_start()


## Containers lay out on the next frame; tests run inside one, so do it now: the bar grows
## upward to its new height (as GROW_DIRECTION_BEGIN would), then every container sorts.
func _settle_bar(bar: Control) -> void:
	bar.offset_top = -bar.get_combined_minimum_size().y
	bar.offset_bottom = 0
	bar.propagate_notification(Container.NOTIFICATION_SORT_CHILDREN)


# ------------------------------------------------------------------ tap on a fire (FIREGAME-200)

const LadderJob = preload("res://scripts/units/ladder_job.gd")


## Burning tile c, held at that heat: it neither spreads nor goes out.
func _burn(c: Vector2i, heat := 0.8, type := D.Fire.NORMAL) -> void:
	var g: FireGrid = game.grid
	g.ignite(c, type, heat, false, true, true)
	g.intensity[g.idx(c)] = heat
	g.pinned[c] = true


func _no_fires() -> void:
	game.grid.pinned.clear()
	game.grid.intensity.fill(0.0)


## The middle of each flame tile c shows to the camera, those hidden by a building left out: [world point, on a wall].
func _seen_flames(c: Vector2i) -> Array:
	var out := []
	var cam: Camera3D = game.camera
	var all: Array = game.fire_vis.flames_of(game.grid.idx(c), cam.global_basis.z)
	for k in all.size():
		var p: Vector3 = all[k][0] + Vector3(0.0, all[k][1] * 0.5, 0.0)
		if not _covered(p):
			out.append([p, k > 0])
	return out


## A building stands between the camera and world point p.
func _covered(p: Vector3) -> bool:
	var cam: Camera3D = game.camera
	var back := cam.global_basis.z
	for k in range(2, 90):
		var q := p + back * k * 0.2
		var c: Vector2i = game.world_to_cell(q)
		if game.grid.in_bounds(c) and game.grid.bld[game.grid.idx(c)] >= 0 and q.y < game._tile_top(game.grid.idx(c)):
			return true
	return false


func _look(c: Vector2i, turn: int) -> void:
	game.camera.rotation.y = wrapf(deg_to_rad(45.0 + 45.0 * turn), -PI, PI)
	game.focus_camera(game.cell_to_world(c))


## A burning wall flame of building tile c the camera sees from some side: its screen point, or (-1, -1).
func _wall_flame(c: Vector2i) -> Vector2:
	for turn in 8:
		_look(c, turn)
		for f in _seen_flames(c):
			if f[1] and game.view.unit_under(_screen_of(f[0])) == null:
				return _screen_of(f[0])
	return Vector2(-1, -1)


func _fire_tap_tests() -> void:
	var yaw: float = game.camera.rotation.y
	_fire_pick_tests()
	_fire_order_tests()
	_fire_crew_tests()
	_fire_ladder_tests()
	_no_fires()
	game.camera.rotation.y = yaw
	game.view.update_camera()


func _fire_pick_tests() -> void:
	game.station_mgr.reset_station()
	_quiet_start()
	var g: FireGrid = game.grid
	var tried := {}  # "roof|wall, low|tall" -> [taps, hits]
	var wrong: Array[String] = []
	for b in g.building_tiles.size():
		for c in g.building_tiles[b]:
			_no_fires()
			_burn(c)
			for turn in 8:
				_look(c, turn)
				for f in _seen_flames(c):
					var key := "%s of %s buildings" % ["walls" if f[1] else "roofs", "tall" if game.tile_storeys[g.idx(c)] >= 3 else "low"]
					if not tried.has(key):
						tried[key] = [0, 0]
					tried[key][0] += 1
					var got: Vector2i = game.view.fire_under(_screen_of(f[0]))
					if got == c:
						tried[key][1] += 1
					elif wrong.size() < 5:
						wrong.append("%s turn %d got %s" % [c, turn, got])
	check("flames on roofs and walls of low and tall buildings were tapped", tried.size() == 4, str(tried))
	for key in tried:
		check("a tap on flames finds that fire: %s, 8 camera turns" % key, tried[key][0] > 0 and tried[key][0] == tried[key][1],
			"%d of %d, %s" % [tried[key][1], tried[key][0], wrong])
	# Next to each other, each fire is found by its own flames.
	var mixed := [0, 0]
	for b in g.building_tiles.size():
		_no_fires()
		for c in g.building_tiles[b]:
			_burn(c)
		for turn in [0, 2, 4, 6]:
			for c in g.building_tiles[b]:
				_look(c, turn)
				for f in _seen_flames(c):
					mixed[0] += 1
					var got: Vector2i = game.view.fire_under(_screen_of(f[0]))
					mixed[1] += 1 if g.in_bounds(got) and g.bld[g.idx(got)] == b and (got - c).length_squared() <= 2 else 0
	check("a whole building alight: a tap finds the tile there or the one touching it", mixed[0] > 0 and mixed[0] == mixed[1], str(mixed))
	# A fire hidden behind another building.
	var hidden := 0
	var stolen: Array[String] = []
	for i in g.bld.size():
		if g.mat[i] == D.Mat.ROAD or g.lake_set.has(g.cell_of(i)):
			continue
		var c := g.cell_of(i)
		_no_fires()
		_burn(c, 0.4)
		if not g.is_burning(c):
			continue
		for turn in 8:
			_look(c, turn)
			var fl: Array = game.fire_vis.flames_of(i, game.camera.global_basis.z)[0]
			var sp := _screen_of(fl[0] + Vector3(0.0, fl[1] * 0.5, 0.0))
			var front: Dictionary = game.view._surface(game.camera.project_ray_origin(sp), game.camera.project_ray_normal(sp))
			if front.bld < 0 or front.bld == g.bld[i] or not _covered(fl[0] + Vector3(0.0, fl[1], 0.0)) or not _covered(fl[0] + Vector3(0.0, fl[1] * 0.5, 0.0)):
				continue
			hidden += 1
			if game.view.fire_under(sp).x >= 0 or game.view.order_cell(null, sp) != game.view.pick_cell(sp):
				stolen.append("%s turn %d" % [c, turn])
	check("a fire hidden behind a building takes no tap from it (%d views)" % hidden, hidden > 0 and stolen.is_empty(), str(stolen.slice(0, 5)))
	# Open road beside a fire: its middle is still the road, unless flames are drawn over it.
	var roads := 0
	var lost: Array[String] = []
	for b in g.building_tiles.size():
		for c in g.building_tiles[b]:
			_no_fires()
			_burn(c)
			for turn in [0, 3, 6]:
				_look(c, turn)
				var side: float = (_screen_of(game.cam_target + game.camera.global_basis.x) - _screen_of(game.cam_target)).length()
				for y in range(c.y - 2, c.y + 3):
					for x in range(c.x - 2, c.x + 3):
						var r := Vector2i(x, y)
						if not g.in_bounds(r) or not g.is_street(r):
							continue
						var sp := _screen_of(game.cell_to_world(r))
						if game.view.pick_cell(sp) != r:
							continue
						var under := false
						for fl in game.fire_vis.flames_of(g.idx(c), game.camera.global_basis.z):
							var near := Geometry2D.get_closest_point_to_segment(sp, _screen_of(fl[0]), _screen_of(fl[0] + Vector3(0.0, fl[1], 0.0)))
							under = under or near.distance_to(sp) <= float(fl[2]) * side
						if under:
							continue
						roads += 1
						if game.view.order_cell(null, sp) != r:
							lost.append("%s fire %s turn %d" % [r, c, turn])
	check("a tap on open road beside a fire means the road (%d views)" % roads, roads > 0 and lost.is_empty(), str(lost.slice(0, 5)))


## A building of 4 tiles or more with two burning tiles: `hot` blazes, `weak` is the one the player taps.
func _two_fires(skip: int) -> Dictionary:
	var g: FireGrid = game.grid
	for b in g.building_tiles.size():
		var ts: Array = g.building_tiles[b]
		if ts.size() < 4 or g.building_hazard[b] != D.Fire.NORMAL:
			continue
		if skip > 0:
			skip -= 1
			continue
		_burn(ts[0], 1.0)
		_burn(ts[ts.size() - 1], 0.45)
		return {"hot": ts[0], "weak": ts[ts.size() - 1]}
	return {}


func _fire_order_tests() -> void:
	for how in ["tap", "right-click"]:
		var good := 0
		var n := 0
		var notes: Array[String] = []
		for skip in 5:
			game.station_mgr.reset_station()
			_quiet_start()
			var eng: Node3D = game.station_mgr.bay_vehicle(0)
			var two := _two_fires(skip)
			if two.is_empty():
				continue
			var sp := _wall_flame(two.weak)
			if sp.x < 0.0:
				continue
			n += 1
			game._set_selected(eng)
			if how == "tap":
				_touch(sp)
			else:
				_right_mouse(sp)
			var said: bool = game.hud.callouts.any(func(t): return t.ends_with(game.tr("radio.fire.on_it")))
			run_until(func(): return eng.target.x >= 0, 150.0)
			good += 1 if eng.target == two.weak and said and game.selected == eng else 0
			if eng.target != two.weak:
				notes.append("%s parked %s sprays %s said %s" % [two, eng.cell, eng.target, said])
		check("%s on wall flames: the engine drives there and sprays that fire first, not the hotter one" % how, n >= 3 and good == n,
			"%d of %d %s" % [good, n, notes])
	# Parked and at work, a tap on the other fire only moves the streams.
	game.station_mgr.reset_station()
	_quiet_start()
	var g: FireGrid = game.grid
	var e: Node3D = game.station_mgr.bay_vehicle(0)
	var f := _two_fires(0)
	e.order_move(f.hot)
	run_until(func(): return e.target == f.hot, 150.0)
	check("at work on the first fire", e.target == f.hot, "%s" % e.target)
	var at: Vector2i = e.cell
	var sp2 := _wall_flame(f.weak)
	game._set_selected(e)
	_touch(sp2)
	run_until(func(): return e.target == f.weak, 5.0)
	check("a tap on the other fire: the parked engine turns its gun there and stays", e.target == f.weak and e.cell == at
		and e.path.is_empty() and not e.is_packing(), "target %s" % e.target)
	g.pinned.erase(f.weak)
	g.intensity[g.idx(f.weak)] = 0.0
	# (the order is dropped at the next sim tick, which may come just after the gun has turned)
	run_until(func(): return e.target == f.hot and e.fire_first.x < 0, 5.0)
	check("once it is out, the engine goes on with the other fire", e.target == f.hot and e.fire_first.x < 0)
	# Plain road.
	var road := Vector2i(-1, -1)
	for i in g.mat.size():
		var c := g.cell_of(i)
		if g.is_street(c) and Vector2(c - f.hot).length() < 7.0 and game.park_clear(c, e) and c != e.cell:
			_look(c, 0)
			if game.view.order_cell(e, _screen_of(game.cell_to_world(c))) == c and game.view.unit_under(_screen_of(game.cell_to_world(c))) == null:
				road = c
	game._set_selected(e)
	_look(road, 0)
	_touch(_screen_of(game.cell_to_world(road)))
	run_until(func(): return e.cell == road and e.path.is_empty(), 90.0)
	check("a tap on empty road near a fire still moves the engine there", road.x >= 0 and e.cell == road and e.fire_first.x < 0,
		"road %s engine %s" % [road, e.cell])
	# Engines without a deck gun, the horse carriage too: their hand line takes the tapped fire first.
	for type in ["engine_lf8", "engine_lf16", "engine_horse"]:
		game.station_mgr.reset_station()
		_quiet_start()
		var o: Node3D = game.station_mgr.spawn_vehicle(type)
		var t := _two_fires(0)
		var sp := _wall_flame(t.weak)
		game._set_selected(o)
		_touch(sp)
		run_until(func(): return o.attack_crews().any(func(a): return a.target.x >= 0), 240.0)
		check("%s: a hand line sprays the tapped fire first" % type, o.attack_crews().any(func(a): return a.target == t.weak),
			"%s parked %s targets %s" % [t, o.cell, o.attack_crews().map(func(a): return a.target)])


func _fire_crew_tests() -> void:
	game.station_mgr.reset_station()
	_quiet_start()
	var g: FireGrid = game.grid
	var car: Node3D = game.station_mgr.bay_vehicle(1)
	var f := _two_fires(0)
	# A rescue carrier: a picture of who can help, at the flames tapped.
	var sp := _wall_flame(f.weak)
	game._set_selected(car)
	game.view.right_click(sp)
	var sig = game.hud.help_signal
	check("a rescue carrier sent to flames: the card shows who can help, at that fire", sig.showing()
		and game.world_to_cell(sig.at) == f.weak, "%s at %s" % [sig.answer, game.world_to_cell(sig.at)])
	# Someone inside: a carrier still goes for them.
	var v: Node3D = game.spawn_victim(VictimScript.Kind.TRAPPED, f.weak)
	check("a tap on the building with someone inside is for them", game.view.order_cell(car, _screen_of(
		game.cell_to_world(f.weak) + Vector3(0.0, game._tile_top(g.idx(f.weak)), 0.0))) == f.weak and game.victim_near(f.weak) == v)
	# Attack role: the crew sets up in range of the tapped fire.
	game.station_mgr.reset_station()
	_quiet_start()
	g = game.grid
	car = game.station_mgr.bay_vehicle(1)
	game.station_mgr.set_carrier_role(car, "attack")
	f = _two_fires(0)
	sp = _wall_flame(f.weak)
	game._set_selected(car)
	_touch(sp)
	var crew: Node3D = car.dropped
	run_until(func(): return crew.target.x >= 0, 300.0)
	check("a carrier's hose crew takes the tapped fire first", crew.target == f.weak, "%s crew %s target %s" % [f, crew.cell, crew.target])
	sp = _wall_flame(f.hot)
	game._set_selected(crew)
	_touch(sp)
	run_until(func(): return crew.target == f.hot, 120.0)
	check("on foot, a tap on another fire sends the hose crew to that one", crew.target == f.hot, "crew %s target %s" % [crew.cell, crew.target])
	# An engine's hand line, picked by itself.
	game.station_mgr.reset_station()
	_quiet_start()
	var e: Node3D = game.station_mgr.bay_vehicle(0)
	f = _two_fires(0)
	e.order_move(f.hot)
	run_until(func(): return e.attack.target.x >= 0, 200.0)
	sp = _wall_flame(f.weak)
	game._set_selected(e.attack)
	var other: Vector2i = f.weak
	_touch(sp)
	var taken: bool = e.attack.fire_first == other
	run_until(func(): return e.attack.target == other, 60.0)
	check("an engine's hand line goes for the tapped fire, or says its hose is too short", e.attack.target == other
		or (not taken or game.hud.callouts.any(func(t): return t.ends_with(game.tr("radio.attack_crew.hose_reach") % e.attack._hose_tiles()))),
		"target %s first %s" % [e.attack.target, e.attack.fire_first])


func _fire_ladder_tests() -> void:
	for diff in [0, 1]:
		game.station_mgr.reset_station()
		_quiet_start()
		game.difficulty = diff
		var van: Node3D = game.station_mgr.spawn_vehicle("ladder")
		var job: Node3D = van.job
		var rig: Node3D = van.ladder
		rig.set_mode(rig.Mode.ATTACK)
		var f := _two_fires(0)
		game._set_selected(van)
		_touch(_wall_flame(f.weak))
		run_until(func(): return van.is_parked() and van.path.is_empty(), 200.0)
		var who := "Easy" if diff == 0 else "Normal"
		check("ladder truck, %s, attack mode: a tap on flames sends it to that building" % who, van.is_parked()
			and job.work_bld == game.grid.bld[game.grid.idx(f.weak)], "bld %d" % job.work_bld)
		if diff == 0:
			run_until(func(): return job.aim_cell.x >= 0, 200.0)
			check("... and once set up it turns to the tapped fire first", job.aim_cell == f.weak or not job.can_reach(f.weak),
				"aim %s reach %s" % [job.aim_cell, job.can_reach(f.weak)])
			continue
		run_until(func(): return false, 10.0)
		check("... where the player sets it up by hand", not job.legs_down() and job.aim_cell.x < 0)
		job.toggle_legs()
		run_until(func(): return rig.is_deployed() and not rig.busy(), 120.0)
		job.board_crew()
		run_until(func(): return job.job == LadderJob.Job.WORK and job.crew_aboard() and not rig.busy(), 120.0)
		var fire: Vector2i = f.weak if job.can_reach(f.weak) else f.hot
		_touch(_wall_flame(fire))
		check("... and set up, a tap on flames in reach aims the ladder at them", job.aim_cell == fire or not job.can_reach(fire),
			"aim %s fire %s reach %s job %d" % [job.aim_cell, fire, job.can_reach(fire), job.job])
	game.difficulty = 1


# ------------------------------------------------------------------ radio chips (FIREGAME-225)

## New radio messages as picture chips at the left edge (radio_chips.gd), with radio_log on NEW.
func _radio_chip_tests() -> void:
	var Icons = load("res://scripts/ui/icons.gd")
	var Chips = load("res://scripts/ui/radio_chips.gd")
	var st = game.settings
	var old: int = st.get_value("radio_log")
	game.station_mgr.reset_station()
	_quiet_start()
	game.hud.show_game()
	st.set_value("radio_log", st.RadioLog.NEW)
	var hud = game.hud
	var chips = hud.radio_chips
	hud.clear_callouts()
	game.paused = false
	var eng: Node3D = game.station_mgr.bay_vehicle(0)
	var car: Node3D = game.station_mgr.bay_vehicle(1)

	game.callout("tank empty", "pipe_dry", eng)
	var it: Dictionary = chips.items[0]
	check("chips: a unit's message shows its picture, bay number and what it is about", it.who == "engine" and it.bay == 0
		and it.pic == "pipe_dry" and it.button.visible and it.button.custom_minimum_size.y >= hud.TOUCH_MIN)
	check("... a crew on foot goes by its job and its vehicle's number", Chips.who_is(car.dropped) == ["rescue", 1], str(Chips.who_is(car.dropped)))
	var log_n: int = hud.callouts.size()
	game.callout("tank empty", "pipe_dry", eng)
	check("... the same message again counts up on its chip, the log keeps both", chips.items.size() == 1 and it.count == 2
		and it.badge.text == "x2" and hud.callouts.size() == log_n + 1)
	game.callout("tank empty", "pipe_dry", car)
	check("... from another unit it is a chip of its own", chips.items.size() == 2)
	game.callout("no picture for this")
	var plain: Dictionary = chips.items.back()
	check("... without a picture it gets the radio, without a place no pin", plain.pic == "radio" and plain.who == "" and chips.place_of(plain) == null)
	plain.button.pressed.emit()
	check("... a tap opens the text, with no pin button", chips.text_panel.visible and chips.text_label.text == "no picture for this"
		and not chips.pin_button.visible)
	it.button.pressed.emit()
	check("... a tap on another one opens that one, with a pin", chips.text_label.text == "tank empty" and chips.pin_button.visible)
	game.focus_camera(eng.global_position + Vector3(20, 0, 20))
	var far: float = Vector2(game.cam_target.x - eng.global_position.x, game.cam_target.z - eng.global_position.z).length()
	chips.pin_button.pressed.emit()
	var near: float = Vector2(game.cam_target.x - eng.global_position.x, game.cam_target.z - eng.global_position.z).length()
	check("... the pin moves the camera there", near < 1.0 and far > 5.0, "%.1f to %.1f" % [far, near])
	game.focus_camera(eng.global_position + Vector3(20, 0, 20))
	var away: Vector3 = game.cam_target
	it.button.pressed.emit()
	check("... the same chip again closes it, the camera stays", not chips.text_panel.visible and chips.opened == null
		and game.cam_target == away)
	it.button.pressed.emit()
	near = Vector2(game.cam_target.x - eng.global_position.x, game.cam_target.z - eng.global_position.z).length()
	check("... opening a vehicle's chip moves the camera to it", chips.text_panel.visible and near < 1.0, "%.1f away" % near)
	game.focus_camera(away)
	plain.button.pressed.emit()
	check("... a chip without a vehicle leaves the camera alone", chips.text_panel.visible and game.cam_target == away)
	plain.button.pressed.emit()

	# Real clicks and taps, with frames between press and release: the chips are laid out in each of them.
	var ground := func(v: Vector3) -> Vector2: return Vector2(v.x, v.z)
	var crew: Node3D = car.dropped
	for finger in [false, true]:
		var how := "tap" if finger else "click"
		for mode in [st.RadioLog.NEW, st.RadioLog.PROBLEMS]:
			for halted in [false, true]:
				hud.clear_callouts()
				st.set_value("radio_log", mode)
				eng._hold_agent = -1
				eng._hold_said = -100.0
				eng._say_holding(eng.cell)
				game.paused = halted
				await runner.process_frame
				var what := "%s on the wrong-agent chip%s%s" % [how, ", problems only" if mode == st.RadioLog.PROBLEMS else "",
					", paused" if halted else ""]
				var made: bool = chips.items.size() == 1 and chips.items[0].unit.get_ref() == eng and chips.items[0].problem
				check("chips: the engine's wrong agent makes a chip (%s)" % how, made, str(chips.items.size()))
				if not made:
					continue
				var mid: Vector2 = chips.items[0].button.get_global_rect().get_center()
				var off: Vector3 = eng.global_position + Vector3(20, 0, 20)
				game.focus_camera(off)
				await _held_tap(mid, finger)
				check("... a %s opens the text and moves the camera to the engine" % what, chips.text_panel.visible
					and ground.call(game.cam_target).distance_to(ground.call(eng.global_position)) < 1.0, str(game.cam_target))
				game.focus_camera(off)
				var kept: Vector3 = game.cam_target
				if chips.text_panel.visible:
					await _held_tap(chips.pin_button.get_global_rect().get_center(), finger)
				check("... the pin takes a %s too" % how,
					ground.call(game.cam_target).distance_to(ground.call(eng.global_position)) < 1.0, str(game.cam_target))
				game.focus_camera(off)
				await _held_tap(mid, finger)
				check("... a second %s closes the text, the camera stays" % what, not chips.text_panel.visible and chips.opened == null
					and game.cam_target == kept)
				game.paused = false
		st.set_value("radio_log", st.RadioLog.NEW)
		hud.clear_callouts()
		game.callout("crew message", "let_go", crew)
		await runner.process_frame
		var chip_at: Vector2 = chips.items[0].button.get_global_rect().get_center()
		var were := [crew.riding, crew.position]
		crew.position = car.position + Vector3(12, 0, 0)
		for aboard in [false, true]:
			crew.riding = car if aboard else null
			var there: Vector3 = car.global_position if aboard else crew.global_position
			chips.close_text()
			game.focus_camera(there + Vector3(20, 0, 20))
			await _held_tap(chip_at, finger)
			check("... a %s on a crew's chip moves the camera to %s" % [how, "the vehicle they ride in" if aboard else "the crew on foot"],
				chips.text_panel.visible and ground.call(game.cam_target).distance_to(ground.call(there)) < 1.0, str(game.cam_target))
		crew.riding = were[0]
		crew.position = were[1]

	# A problem stays until it is solved, then goes; one solved at once can still be read.
	hud.clear_callouts()
	var state := {"ok": false}
	var is_ok := func() -> bool: return state.ok
	game.callout("dry", "pipe_dry", eng, null, false, is_ok)
	chips.advance(Chips.LIFE_URGENT * 4.0)
	check("chips: a problem stays until it is solved", chips.items.size() == 1 and chips.items[0].button.modulate.a == 1.0)
	for k in 6:
		game.callout("news %d" % k, "st_ready", eng)
	check("... news does not push it out", chips.items.size() == Chips.MAX_CHIPS and chips.items[0].text == "dry")
	for k in Chips.MAX_CHIPS:
		game.callout("alarm %d" % k, "fire_normal", null, Vector2i(3, 3), true)
	check("... four alarms take its place for a while", not chips.items.filter(func(i): return i.text == "dry")[0].button.visible)
	chips.advance(Chips.LIFE_URGENT + 0.1)
	check("... then it shows again", chips.items.size() == 1 and chips.items[0].button.visible)
	state.ok = true
	chips.advance(Chips.SOLVED_LOOK)
	check("... and is gone once solved", chips.items.is_empty())
	game.callout("dry", "pipe_dry", eng, null, false, is_ok)
	chips.advance(Chips.SOLVED_HOLD - 0.5)
	check("... solved at once, it shows for a moment", chips.items.size() == 1)
	chips.advance(1.0)
	check("... and goes", chips.items.is_empty())

	# Problems only: neither news nor alarms, and those on screen go; the log still has them.
	hud.clear_callouts()
	state.ok = false
	game.callout("news", "st_ready", eng)
	game.callout("dry", "pipe_dry", eng, null, false, is_ok)
	st.set_value("radio_log", st.RadioLog.PROBLEMS)
	hud.refresh()
	check("chips: with problems only, the news on screen goes", chips.items.map(func(i): return i.text) == ["dry"])
	game.callout("more news", "st_ready", eng)
	game.callout("alarm", "fire_normal", null, Vector2i(3, 3), true)
	game.callout("dry too", "pipe_dry", car, null, false, is_ok)
	hud.refresh()
	check("... only problems come in, the log has everything", chips.items.map(func(i): return i.text) == ["dry", "dry too"]
		and hud.callouts.size() == 5, str(hud.callouts))
	state.ok = true
	chips.advance(Chips.SOLVED_HOLD + 0.1)
	check("... and they go once solved", chips.items.is_empty())
	st.set_value("radio_log", st.RadioLog.NEW)

	# How long they stay, and how many there are.
	hud.clear_callouts()
	game.callout("ordinary", "st_ready", eng)
	game.callout("alarm", "fire_normal", null, Vector2i(3, 3), true)
	game.paused = true
	chips.advance(60.0)
	check("... they wait while the shift is paused", chips.items.size() == 2)
	game.paused = false
	chips.advance(Chips.LIFE + 0.1)
	check("... an urgent one stays longer", chips.items.map(func(i): return i.text) == ["alarm"])
	chips.advance(Chips.LIFE_URGENT)
	check("... and goes too", chips.items.is_empty() and chips.rects().is_empty())
	game.callout("alarm", "fire_normal", null, Vector2i(3, 3), true)
	for k in 9:
		game.callout("message %d" % k + (" with a text so long that it takes more than two lines to say all of it to the player" if k == 8 else ""),
			"st_ready", eng)
	check("... never more than %d, the alarm among them and the newest last" % Chips.MAX_CHIPS, chips.items.size() == Chips.MAX_CHIPS
		and chips.items[0].text == "alarm" and chips.items.back().text.begins_with("message 8"), str(chips.items.map(func(i): return i.text)))

	# Clear of every panel, in each screen shape, and the map between them stays free.
	var win: Window = game.get_window()
	var size_were: Vector2i = win.size
	var bad: Array[String] = []
	var seen := {}
	game._set_selected(eng)
	for shape in [Vector2i(1600, 900), Vector2i(1440, 900), Vector2i(1200, 900), Vector2i(2400, 1080)]:
		win.size = shape
		for sheet in [false, true]:
			hud.hud_menu.visible = sheet
			hud.refresh()
			for i in 3:
				await runner.process_frame
			chips.open_text(chips.items.back())
			for i in 2:
				await runner.process_frame
			var vp: Rect2 = Rect2(Vector2.ZERO, chips.size)
			seen[vp.size] = true
			var at := "%s sheet %s" % [shape, sheet]
			var n: int = chips.items.filter(func(i): return i.button.visible).size()
			if n < 2 or not chips.text_panel.visible:
				bad.append("%s: %d chips, text %s" % [at, n, chips.text_panel.visible])
			var own: Array[Rect2] = []
			for i in chips.items:
				if i.button.visible:
					own.append(i.button.get_global_rect())
			own.append(chips.text_panel.get_global_rect())
			var l: Label = chips.text_label
			if l.get_line_count() * l.get_line_height() > l.size.y + 1.0 or l.get_line_count() < 2:
				bad.append("%s: %d lines in %s" % [at, l.get_line_count(), l.size])
			for k in own.size() - 1:
				if own[k].intersects(own.back()):
					bad.append("%s: the text covers a chip" % at)
			for r in own:
				if not vp.encloses(r):
					bad.append("%s: %s off screen" % [at, r])
				for p in hud.panel_rects():
					if p.intersects(r):
						bad.append("%s: %s under %s" % [at, r, p])
	check("... clear of every panel in 16:9, 16:10, 4:3 and 20:9 (%d screens)" % seen.size(), bad.is_empty() and seen.size() >= 3,
		"; ".join(bad.slice(0, 6)))
	win.size = size_were
	hud.hud_menu.visible = false
	check("... only the chips and the open text take taps", chips.mouse_filter == Control.MOUSE_FILTER_IGNORE)
	check("... arrows and other marks keep clear of them", chips.rects().all(func(r): return hud.blocking_rects().has(r)) and chips.rects().size() >= 2)

	# Another language in the middle of the shift, an open chip included.
	var text: String = chips.opened.text
	game.set_language("de")
	for i in 2:
		await runner.process_frame
	hud = game.hud
	hud.close_cards()
	chips = hud.radio_chips
	check("... a language switch keeps the chips and the open one", chips.items.size() == Chips.MAX_CHIPS and chips.opened != null
		and chips.opened.text == text and chips.items[0].urgent and chips.pin_button.tooltip_text == "Zeig mir, wo", str(chips.items.size()))
	game.set_language("en")
	for i in 2:
		await runner.process_frame
	hud = game.hud
	hud.close_cards()

	# What the game itself sends along: every picture a script names is there, an alarm knows its place.
	var none: Array = []
	var named := RegEx.create_from_string("(?m)callout\\(.*\\)?, \"([a-z0-9_]+)\"(, |\\)$)")
	var used := {}
	for dir in ["core", "units", "world", "ui"]:
		for f in DirAccess.get_files_at("res://scripts/" + dir):
			if f.ends_with(".gd"):
				for m in named.search_all(FileAccess.get_file_as_string("res://scripts/%s/%s" % [dir, f]).replace("\r", "")):
					used[m.get_string(1)] = true
	for n in used:
		if not n in Icons.NAMES:
			none.append(n)
	check("... every picture the callouts name exists (%d)" % used.size(), none.is_empty(), str(none))
	hud.clear_callouts()
	game.incident_dir.outbreak(0, 0)
	var alarm: Dictionary = hud.radio_chips.items.back()
	check("... a new fire is an urgent chip with its place", alarm.urgent and alarm.pic == "fire_normal" and hud.radio_chips.place_of(alarm) != null)
	st.set_value("radio_log", st.RadioLog.MENU)
	hud.refresh()
	game.callout("not shown")
	check("... in the menu only: no chips", hud.radio_chips.items.is_empty())
	st.set_value("radio_log", old)
	game._set_selected(null)


# ------------------------------------------------------------------ rebuilds under the finger (FIREGAME-275)

## The shop's button for which `pick` is true, laid out and ready for a tap; null if there is none.
func _shop_button(pick: Callable) -> Button:
	for i in 3:
		game.hud.refresh()
		await runner.process_frame
	for b in game.hud.bay_shop.shop_box.get_children():
		if b is Button and not b.is_queued_for_deletion() and pick.call(b):
			return b
	return null


## Vehicle k's tile on the job bar, laid out and ready for a tap.
func _bar_tile(k: int) -> Button:
	for i in 3:
		game.hud.refresh()
		await runner.process_frame
	for b in game.hud.job_bar.buttons():
		if b != game.hud.job_bar.shop_button and b.get_child(1).get_child(0).text == D.bay_key(k):
			return b
	return null


## Shop and job bar: what they show changes between press and release, and the tap still counts.
func _rebuild_tap_tests() -> void:
	var hud = game.hud
	var shop = hud.bay_shop
	var bar = hud.job_bar
	var mgr = game.station_mgr
	var is_buy := func(b: Button) -> bool: return b.has_meta("bay")
	var is_build := func(b: Button) -> bool: return not b.has_meta("bay") and not b.disabled
	var more_money := func() -> void: game.money += 10.0
	for finger in [false, true]:
		var how := "tap" if finger else "click"
		mgr.reset_station()
		game.station_vehicles.append("")  # bay 3 is empty, bay 4 can be built
		_quiet_start()
		hud.show_game()
		game.paused = false
		game.money = 9000.0
		game._set_selected(null)
		hud.confirm_key = ""
		shop.toggle()

		var b: Button = await _shop_button(is_buy)
		await _held_tap(b.get_global_rect().get_center(), finger, more_money)
		check("shop: a %s on an empty bay counts while the money changes" % how, hud.picker.visible and hud.picker.bay == 2)
		hud.picker.close()
		b = await _shop_button(is_build)
		await _held_tap(b.get_global_rect().get_center(), finger, more_money)
		check("... the first %s on Build asks to confirm" % how, hud.confirm_pending("bay") and not mgr.bay_building(3))
		b = await _shop_button(is_build)
		hud.confirm_ms = Time.get_ticks_msec() - hud.CONFIRM_MS + 60
		await _held_tap(b.get_global_rect().get_center(), finger, func():
			game.money += 10.0
			OS.delay_msec(80))
		check("... the second %s builds, begun just before the time to confirm is over" % how, mgr.bay_building(3))
		if not mgr.bay_building(3):
			mgr.build_bay()
		b = await _shop_button(is_buy)
		await _held_tap(b.get_global_rect().get_center(), finger, func(): game.station.bays[3].build_left -= 1.0)
		check("... a %s on an empty bay counts while the next bay's countdown ticks" % how, hud.picker.visible and hud.picker.bay == 2)
		hud.picker.close()
		b = await _shop_button(is_buy)
		await _held_tap(b.get_global_rect().get_center(), finger, func(): mgr.buy_vehicle(2, "engine"))
		check("... a %s on a bay filled meanwhile does nothing" % how, not hud.picker.visible and mgr.bay_vehicle(2) != null)
		check("... and the shop is up to date after it", (await _shop_button(is_buy)) == null)
		shop.toggle()

		var eng: Node3D = mgr.bay_vehicle(0)
		var car: Node3D = mgr.bay_vehicle(1)
		b = await _bar_tile(0)
		await _held_tap(b.get_global_rect().get_center(), finger, func(): mgr.bay_vehicle(2).agent = D.Agent.FOAM)
		check("job bar: a %s on a vehicle counts while another one's badge changes" % how, game.selected == eng)
		b = await _bar_tile(1)
		await _held_tap(b.get_global_rect().get_center(), finger, func():
			eng.at_home = false
			eng.returning = true)
		check("... and while another one changes group", game.selected == car)
		eng.at_home = true
		eng.returning = false
		game._set_selected(car)
		b = await _bar_tile(0)
		await _held_tap(b.get_global_rect().get_center(), finger, func(): game._set_selected(null))
		check("... and while the selection changes", game.selected == eng)
		game._set_selected(null)
		var other: Node3D = mgr.bay_vehicle(2)
		b = await _bar_tile(0)
		await _held_tap(b.get_global_rect().get_center(), finger, func():
			game.units.erase(other)
			other.queue_free())
		check("... and while another one is lost", game.selected == eng and (await _bar_tile(2)) == null)
		game._set_selected(null)
		b = await _bar_tile(1)
		await _held_tap(b.get_global_rect().get_center(), finger, func():
			car.bay = 0
			eng.bay = 1)
		check("... a %s on a tile whose bay holds another vehicle now selects nothing" % how, game.selected == null)
		car.bay = 1
		eng.bay = 0

	var eng: Node3D = mgr.bay_vehicle(0)
	# A finger dragged from between two groups scrolls the bar; one dragged off a tile selects nothing.
	var margin: float = bar._sb.content_margin_left
	var touch_were: bool = Input.emulate_touch_from_mouse
	Input.emulate_touch_from_mouse = true  # headless has no touch screen, and only those scroll by dragging
	bar._sb.content_margin_left = bar.size.x - 260.0
	eng.at_home = false
	eng.returning = true  # a group of its own
	var parked: Button = await _bar_tile(1)
	_finger_tap(parked.get_global_rect().get_center(), Vector2(-60, 0))
	await runner.process_frame
	check("job bar: a finger dragged off a tile selects nothing", game.selected == null)
	bar._scroll.scroll_horizontal = 0
	await runner.process_frame
	var groups: Array = bar.row.get_children().filter(func(n): return n is PanelContainer)
	var gap: Rect2 = groups[0].get_global_rect()
	_finger_tap(Vector2(gap.end.x + bar.row.get_theme_constant("separation") * 0.5, gap.get_center().y), Vector2(-60, 0))
	await runner.process_frame
	check("... one dragged from between the groups scrolls the bar", bar._scroll.scroll_horizontal > 0,
		"scrolled %d" % bar._scroll.scroll_horizontal)
	eng.at_home = true
	eng.returning = false
	bar._sb.content_margin_left = margin
	bar._scroll.scroll_horizontal = 0
	Input.emulate_touch_from_mouse = touch_were

	# A press that never ends properly holds the rebuild up for a moment only.
	for ending in ["cancelled", "hidden", "never released"]:
		var tile: Button = await _bar_tile(0)
		var ev := InputEventScreenTouch.new()
		ev.index = 0
		ev.position = root.get_final_transform() * tile.get_global_rect().get_center()
		ev.pressed = true
		Input.parse_input_event(ev)
		Input.flush_buffered_events()
		eng.agent = D.Agent.FOAM if eng.agent != D.Agent.FOAM else D.Agent.WATER
		hud.refresh()
		await runner.process_frame
		check("job bar: a held tile stays (%s)" % ending, is_instance_valid(tile) and tile.is_pressed())
		var up: InputEventScreenTouch = ev.duplicate()
		up.pressed = false
		if ending == "cancelled":
			up.canceled = true
			Input.parse_input_event(up)
			Input.flush_buffered_events()
		elif ending == "hidden":
			bar.visible = false
			bar.visible = true
		else:
			bar._due_ms -= hud.PRESS_WAIT_MS
		hud.refresh()
		await runner.process_frame
		check("... and the bar is rebuilt once the press is %s" % ending, not is_instance_valid(tile))
		if ending != "cancelled":
			Input.parse_input_event(up)
			Input.flush_buffered_events()
		check("... which selects nothing", game.selected == null)
	mgr.reset_station()
