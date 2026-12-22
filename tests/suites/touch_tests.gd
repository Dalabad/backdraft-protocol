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
	_mobile_bar_tests()
	_fail_card_tests()
	_escape_tests()
	await _picker_symbol_tests()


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


## Left click at screen point p, through the viewport like real input.
func _click(p: Vector2) -> void:
	for down in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = down
		ev.position = p
		ev.global_position = p
		game.get_viewport().push_input(ev, true)


## Mission failed card: limits as picture tiles, big Again / Menu.
func _fail_card_tests() -> void:
	var hud = game.hud
	var cfg: Dictionary = D.DIFFICULTY[game.difficulty]
	game.victims_lost = int(cfg.max_victims_lost)
	game.buildings_lost = 0
	game._check_end()
	check("failed: the fail card shows, not the old end panel", hud.fail_panel.visible and not hud.end_panel.visible)
	var au = game.audio
	check("under the end card the game sounds are off and the music plays at the menu's level",
		au.shift_over and au.game_bus_muted() and au.music_target_db() == au.MUSIC_MENU_DB and au.music_mood() == au.Music.CALM_SONG)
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


## Containers lay out on the next frame; tests run inside one, so do it now: the bar grows
## upward to its new height (as GROW_DIRECTION_BEGIN would), then every container sorts.
func _settle_bar(bar: Control) -> void:
	bar.offset_top = -bar.get_combined_minimum_size().y
	bar.offset_bottom = 0
	bar.propagate_notification(Container.NOTIFICATION_SORT_CHILDREN)
