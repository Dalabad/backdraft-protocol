extends CanvasLayer
## All UI, built in code: top status bar, bay bar, info panel,
## radio callout log (doubles as subtitles), menu, help and end screens.

const D = preload("res://scripts/core/game_data.gd")

const FireIndicatorsScript = preload("res://scripts/ui/fire_indicators.gd")
const HelpSignalScript = preload("res://scripts/ui/help_signal.gd")
const Districts = preload("res://scripts/core/districts.gd")
const Icons = preload("res://scripts/ui/icons.gd")
const HelpCardScript = preload("res://scripts/ui/help_card.gd")
const JobBarScript = preload("res://scripts/ui/job_bar.gd")
const DebugModalScript = preload("res://scripts/ui/debug_modal.gd")
const ShiftDoneScript = preload("res://scripts/ui/shift_done.gd")
const UnlockCardScript = preload("res://scripts/ui/unlock_card.gd")
const SkillTreesScript = preload("res://scripts/ui/skill_trees.gd")
const LooksScript = preload("res://scripts/ui/looks.gd")
const VehiclePickerScript = preload("res://scripts/ui/vehicle_picker.gd")
const LadderDemoScript = preload("res://scripts/ui/ladder_demo.gd")
const SetupCardScript = preload("res://scripts/ui/setup_card.gd")
const SavesCardScript = preload("res://scripts/ui/saves_card.gd")
const SettingsCardScript = preload("res://scripts/ui/settings_card.gd")
const Settings = preload("res://scripts/core/settings.gd")
const RadioChipsScript = preload("res://scripts/ui/radio_chips.gd")
const PumpGameScript = preload("res://scripts/ui/pump_game.gd")
const StarBadgeScript = preload("res://scripts/ui/star_badge.gd")
const PlayControlsScript = preload("res://scripts/ui/play_controls.gd")
const BayShopScript = preload("res://scripts/ui/bay_shop.gd")
const FailCardScript = preload("res://scripts/ui/fail_card.gd")
const TutorialViewScript = preload("res://scripts/ui/tutorial_view.gd")
## The job bar's height (px at the 1600x900 base size): panels above it sit this high.
const BAR_H := 108.0  # job bar height (slim strip)
## Icon sizes (px): action buttons, bay cards, info box.
const ACTION_ICON := 40
const BAY_ICON := 48
const INFO_ICON := 36

var game: Node
## Stars: a row of them on the end cards; a toast when an endless block earns some.
var star_toast_panel: PanelContainer
var star_toast_row: HBoxContainer
var star_toast_label: Label
var _star_toast_ms := -100000
const STAR_TOAST_MS := 5000  # real time, at any game speed
## Debug (debug_modal.gd): the modal, the orange DEBUG tag (slot was changed with it) and
## a bug button for tablets once it was switched on by 7 taps on the Settings logo.
var debug_modal: Control
var debug_tag: PanelContainer
var debug_button: Button
var _logo_taps := 0
var _logo_tap_ms := 0
var fire_indicators: Control  # arrows to fires outside the view
var help_signal: Control      # who can help, at an incident the wrong unit was sent to
var root: Control
var top_bar: PanelContainer
var info_label: Label
var info_icon: TextureRect   # fire type of the tile under the cursor / last tap
var legend: HBoxContainer    # fire type -> agent, as pictures (details view)
var log_label: Label
var toolbar: PanelContainer       # the job bar along the bottom (job_bar.gd)
var job_bar: PanelContainer
var shop_panel: PanelContainer    # opens from the bar's Shop button: buy vehicles, build bays
var info_panel: PanelContainer
var log_panel: PanelContainer
var radio_chips: Control          # new radio messages as pictures at the left edge
var menu_panel: Control           # main menu over the running city (kids' "badge" look)
var menu_badge: Control           # bobs gently
var menu_pill: Button             # save panel: active save slot and its station (opens Saves)
var saves_panel: PanelContainer   # Saves: the three slots
var settings_panel: PanelContainer  # Settings: sound and picture
var saves_card := SavesCardScript.new(self)  # saves_card.gd: fills and runs the Saves card
var settings_card := SettingsCardScript.new(self)  # settings_card.gd: builds the Settings card
var menu_tutorial: Button         # starts the interview tutorial (tutorial.gd)
var menu_play: Button             # opens the Mission / Endless card for the active slot
var menu_save_buttons: Array[Button] = []  # the save panel's slot, Station, Looks and Skill trees
var nav_trees_button: Button      # Skill trees in the save panel
var menu_nav: Control             # New, Play and the save panel (slot, Station, Looks, Skill trees)
## Pictures of the active save slot in the Station card and Looks page headers; refresh_slot_badges keeps them on the active slot.
var slot_badges: Array[TextureRect] = []
var setup_panel: PanelContainer   # New: time of day, mode, difficulty
var setup_card := SetupCardScript.new(self)  # setup_card.gd: fills and runs the New game card
var station_panel: PanelContainer # Station: bays, buy / sell
var _station_open_sig := ""       # station as it was when the panel opened
const MENU_RED := Color(0.77, 0.12, 0.09)
const MENU_RED_DARK := Color(0.56, 0.07, 0.05)
const MENU_INK := Color(0.17, 0.1, 0.07)
const MENU_CREAM := Color(1.0, 0.97, 0.92)
const MENU_SHADE := Color(0.79, 0.73, 0.64)
## Main menu logo: helmet emblem, BACKDRAFT title in Lilita One, PROTOCOL ribbon.
const Logo = preload("res://scripts/ui/logo.gd")
const LOGO_HELMET := Logo.HELMET
const LOGO_FONT := Logo.FONT
## In-game HUD: navy panels with a gold rim, dark outlines, cream bubbles.
const HUD_NAVY := Color(0.11, 0.16, 0.33)
const HUD_NAVY_LIGHT := Color(0.2, 0.28, 0.52)
const HUD_GOLD := Color(1.0, 0.81, 0.23)
const HUD_INK := Color(0.1, 0.06, 0.12)
const HUD_DEEP := Color(0.04, 0.06, 0.14)
const HUD_CREAM := Color(1.0, 0.97, 0.93)
## Shift done card (shift_done.gd): goal tiles or endless blocks, stars, the big bar.
var end_panel: Control
## "NEW!" card when the big bar passes a mark (unlock_card.gd).
var unlock_card: Control
## Skill tree page (skill_trees.gd), from the main menu, the end card and the menu sheet.
var skill_trees: Control
## Looks page (looks.gd): uniform and station pickers, from the main menu and the skill tree page.
var looks: Control
## Vehicle picker (vehicle_picker.gd): buy for an empty bay, swap between shifts.
var picker: Control
var ladder_demo: Control  # test map: plays the selected ladder truck's animations (ladder_demo.gd)
## Mission failed card: dim screen, helmet badge, the two limits (fail_card.gd fills it).
var fail_panel: Control
var fail_card := FailCardScript.new(self)
var help_panel: PanelContainer   # Show me how (help_card.gd)
var guide_panel: PanelContainer   # practice shift: the step to do now
var guide_label: Label
var guide_dots: Array[Panel] = []
var guide_hand: TextureRect       # points at what to tap
var guide_tip := Vector2.ZERO     # where its fingertip rests: the spot to click
const HAND := 96.0                # its size, and where its fingertip is in the picture (as shares of that)
const HAND_TIP := Vector2(0.4, 0.1)
const HAND_BOB := 18.0            # how far it bobs away from its target
const HAND_DIP := 14.0            # how far its fingertip reaches into a button, at most
var tutorial_view: Control        # the tutorial's scenes and task card (tutorial_view.gd)
var controls: Control             # top left: the menu button and its sheet
var menu_button: Button           # yellow round button, opens hud_menu
var menu_trees_button: Button     # the Skill trees row in hud_menu
var hud_menu: PanelContainer      # radio log, info, help, sound, end shift; how to zoom and turn
var mute_button: Button
var pump_game: Control           # the horse carriage's pump bar (pump_game.gd)
var action_panel: PanelContainer  # bottom right: buttons for the selected unit
var play_controls := PlayControlsScript.new(self)  # play_controls.gd: top bar, menu sheet, unit buttons
var bay_shop := BayShopScript.new(self)  # bay_shop.gd: the shop in a shift, the Station card
## Buying needs a second tap within CONFIRM_MS (a stray tap never spends money).
var confirm_key := ""
var confirm_ms := 0
const CONFIRM_MS := 4000
## Longest a panel puts off a rebuild for a button held down (press_waits), so a press that never ends
## can't keep it out of date.
const PRESS_WAIT_MS := 3000
## Touch targets: no button smaller than this (px at the 1600x900 base size).
const TOUCH_MIN := 52.0
var end_shift_button: Button  # on the menu sheet in every shift
var callouts: Array[String] = []
var info_expanded: bool:         # I, or Settings: full details (unit hints, tile fuel, legend)
	get: return bool(game.settings.get_value("info"))
var log_button: Button           # on the menu sheet: opens the log (away while it is hidden)
var log_expanded := false        # L: the log is open
const LOG_HISTORY := 10


## Pauses between its parts while the loading screen is up (main.start_step), else runs in one go.
func setup(g: Node) -> void:
	game = g
	setup_card.game = g
	saves_card.game = g
	settings_card.game = g
	play_controls.game = g
	bay_shop.game = g
	fail_card.game = g
	root = Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	place(root, 0, 0, 1, 1, 0, 0, 0, 0)
	add_child(root)

	fire_indicators = FireIndicatorsScript.new()
	root.add_child(fire_indicators)
	fire_indicators.setup(game)
	help_signal = HelpSignalScript.new()
	root.add_child(help_signal)
	help_signal.setup(game)

	play_controls.build_top_bar()
	await game.start_step(0.26)

	job_bar = JobBarScript.new()
	root.add_child(job_bar)
	job_bar.setup(self, game)
	place(job_bar, 0, 1, 1, 1, 0, 0, 0, 0)
	job_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	toolbar = job_bar
	bay_shop.build_shop()
	await game.start_step(0.27)

	info_panel = _panel(root)
	place(info_panel, 1, 0, 1, 0, -8, 54, -8, 54)
	info_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	info_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	(info_panel.get_theme_stylebox("panel") as StyleBoxFlat).bg_color.a = 0.6
	(info_panel.get_theme_stylebox("panel") as StyleBoxFlat).set_content_margin_all(6)
	var iv := VBoxContainer.new()
	iv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_panel.add_child(iv)
	var ih := HBoxContainer.new()
	ih.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ih.add_theme_constant_override("separation", 6)
	iv.add_child(ih)
	info_icon = TextureRect.new()
	info_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	info_icon.custom_minimum_size = Vector2(INFO_ICON, INFO_ICON)
	info_icon.visible = false
	ih.add_child(info_icon)
	info_label = label(ih, 14)
	info_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_label.custom_minimum_size = Vector2(260, 0)
	info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Legend: flames -> water, black smoke -> foam, sparks -> CO2.
	legend = HBoxContainer.new()
	legend.mouse_filter = Control.MOUSE_FILTER_IGNORE
	legend.add_theme_constant_override("separation", 4)
	iv.add_child(legend)
	for f in 3:
		icon_rect(legend, Icons.fire(f), INFO_ICON)
		label(legend, 16).text = ">"
		icon_rect(legend, Icons.agent(f), INFO_ICON)
		if f < 2:
			legend.add_child(VSeparator.new())
	legend.visible = false

	play_controls.build_menu_sheet()
	await game.start_step(0.29)
	play_controls.build_action_panel()
	await game.start_step(0.3)
	pump_game = PumpGameScript.new()
	root.add_child(pump_game)
	pump_game.setup(self, game)

	# New radio messages at the left edge; the log is drawn over them.
	radio_chips = RadioChipsScript.new()
	root.add_child(radio_chips)
	radio_chips.setup(self, game)

	# The radio log: a cream speech bubble with a walkie-talkie, bottom left above the bar.
	log_panel = PanelContainer.new()
	var lsb := menu_box(HUD_CREAM, 18, HUD_INK, 3, HUD_DEEP, 5)
	lsb.corner_radius_bottom_left = 4
	lsb.content_margin_left = 10
	lsb.content_margin_right = 16
	lsb.content_margin_top = 8
	lsb.content_margin_bottom = 8
	log_panel.add_theme_stylebox_override("panel", lsb)
	root.add_child(log_panel)
	# Anchored to the bottom-left above the toolbar, grows upward only as far as its text.
	place(log_panel, 0, 1, 0, 1, 22, bar_top(), 560, bar_top())
	log_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	log_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE  # clicks go through to the map
	var lh := HBoxContainer.new()
	lh.add_theme_constant_override("separation", 10)
	lh.mouse_filter = Control.MOUSE_FILTER_IGNORE
	log_panel.add_child(lh)
	var radio := icon_rect(lh, "radio", 40)
	radio.size_flags_vertical = Control.SIZE_SHRINK_END
	log_label = label(lh, 17)
	log_label.add_theme_color_override("font_color", MENU_INK)
	log_label.custom_minimum_size = Vector2(460, 0)
	log_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	log_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	log_label.mouse_filter = Control.MOUSE_FILTER_IGNORE

	await _build_menu()
	await game.start_step(0.36)

	end_panel = ShiftDoneScript.new()
	root.add_child(end_panel)
	end_panel.setup(self, game)
	fail_card.build()
	await game.start_step(0.38)

	_build_guide()
	help_panel = HelpCardScript.new()
	root.add_child(help_panel)
	help_panel.setup(self, game)
	await game.start_step(0.4)
	place(help_panel, 0.5, 0.5, 0.5, 0.5, -570, -295, 570, 295)
	help_panel.visible = false
	_build_star_toast()
	skill_trees = SkillTreesScript.new()
	root.add_child(skill_trees)
	skill_trees.setup(self, game)
	await game.start_step(0.41)
	looks = LooksScript.new()
	root.add_child(looks)
	looks.setup(self, game)
	picker = VehiclePickerScript.new()
	root.add_child(picker)
	picker.setup(self, game)
	ladder_demo = LadderDemoScript.new()
	root.add_child(ladder_demo)
	ladder_demo.setup(self, game)
	unlock_card = UnlockCardScript.new()
	root.add_child(unlock_card)
	unlock_card.setup(self, game)
	await game.start_step(0.42)
	_build_debug()
	await game.start_step(0.44)
	tutorial_view = TutorialViewScript.new()
	root.add_child(tutorial_view)
	tutorial_view.setup(self, game, game.tutorial)
	game.tutorial.view = tutorial_view
	# Above every panel; the arrows keep clear of blocking_rects and hide under full_card_open.
	root.move_child(settings_card.layer, -1)
	root.move_child(fire_indicators, -1)
	if game.in_mission():  # built again in another language during a shift, which goes on
		show_game()
	else:
		show_menu()
	Icons.prepare(LooksScript.page_icons() + SkillTreesScript.page_icons() + VehiclePickerScript.page_icons())


func _exit_tree() -> void:
	Icons.finish_prepare(true)


# ---------------------------------------------------------------- main menu

## Main menu for players who may not read yet: a fire badge on top, big round
## picture buttons (Tutorial, New, Play, Station, Looks, Skill trees) at the bottom, help and quit in the
## corners (no sound button: the menu is silent). The city keeps running behind it (main.start_demo).
func _build_menu() -> void:
	menu_panel = Control.new()
	menu_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu_panel.theme = menu_theme()
	root.add_child(menu_panel)
	place(menu_panel, 0, 0, 1, 1, 0, 0, 0, 0)
	# Warm haze at the bottom so the buttons stand out from the streets.
	var fade := TextureRect.new()
	var gt := GradientTexture2D.new()
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(0, 1)
	var gr := Gradient.new()
	gr.offsets = PackedFloat32Array([0.0, 1.0])
	gr.colors = PackedColorArray([Color(1.0, 0.97, 0.9, 0.0), Color(1.0, 0.95, 0.86, 0.85)])
	gt.gradient = gr
	fade.texture = gt
	fade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	fade.stretch_mode = TextureRect.STRETCH_SCALE
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu_panel.add_child(fade)
	place(fade, 0, 0.5, 1, 1, 0, 0, 0, 0)

	# Badge and name.
	menu_badge = Logo.build(menu_panel)

	# The three big buttons.
	var nav := HBoxContainer.new()
	nav.alignment = BoxContainer.ALIGNMENT_CENTER
	nav.add_theme_constant_override("separation", 28)
	nav.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu_panel.add_child(nav)
	place(nav, 0.5, 1, 0.5, 1, -540, -290, 540, -40)
	menu_nav = nav
	menu_tutorial = _round_button(nav, "person", tr("menu.tutorial"), 112, Color(0.2, 0.66, 0.32), Color(0.1, 0.42, 0.18), game.tutorial.start)
	_round_button(nav, "new", tr("menu.new"), 112, Color(1.0, 0.54, 0.12), Color(0.72, 0.35, 0.03), setup_card.open_setup)
	menu_play = _round_button(nav, "play", tr("menu.play"), 150, MENU_RED, MENU_RED_DARK, func(): saves_card.ask_mode(game.saves.active))
	# The active save in one white panel: its slot (tap for the Saves card) on top, and
	# under it Station, Looks and Skill trees, which change that save only.
	var save_box := PanelContainer.new()
	var box_sb := menu_box(Color(1, 1, 1, 0.88), 28, Color.WHITE, 0, MENU_SHADE, 6)
	box_sb.set_content_margin_all(12)
	save_box.add_theme_stylebox_override("panel", box_sb)
	save_box.size_flags_vertical = Control.SIZE_SHRINK_END
	nav.add_child(save_box)
	var save_v := VBoxContainer.new()
	save_v.add_theme_constant_override("separation", 10)
	save_box.add_child(save_v)
	menu_pill = Button.new()
	menu_pill.focus_mode = Control.FOCUS_NONE
	menu_pill.custom_minimum_size = Vector2(0, 56)
	menu_pill.add_theme_font_size_override("font_size", 18)
	for st in ["normal", "hover", "pressed"]:
		var pb := menu_box(Color(1.0, 0.93, 0.8) if st == "hover" else Color.WHITE, 999, Color(0.9, 0.84, 0.75), 2, MENU_SHADE, 2 if st == "pressed" else 4)
		pb.content_margin_left = 8
		pb.content_margin_right = 18
		menu_pill.add_theme_stylebox_override(st, pb)
	menu_pill.add_theme_stylebox_override("disabled", menu_box(MENU_OFF.lightened(0.5), 999, MENU_OFF, 2, Color(0, 0, 0, 0), 0))
	menu_pill.add_theme_color_override("icon_disabled_color", MENU_OFF_ICON)
	menu_pill.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	dark_pressed_text(menu_pill)
	menu_pill.pressed.connect(saves_card.open)
	save_v.add_child(menu_pill)
	var save_row := HBoxContainer.new()
	save_row.alignment = BoxContainer.ALIGNMENT_CENTER
	save_row.add_theme_constant_override("separation", 20)
	save_v.add_child(save_row)
	var station_button := _round_button(save_row, "station", tr("menu.station"), 104, Color(0.18, 0.49, 0.88), Color(0.1, 0.31, 0.58), _open_station)
	var looks_button := _round_button(save_row, "looks", tr("looks.title"), 104, Color(0.49, 0.25, 0.77), Color(0.27, 0.1, 0.47), _open_looks)
	nav_trees_button = _round_button(save_row, "tree", tr("shift_done.skill_trees"), 104, Color(0.97, 0.72, 0.14), Color(0.66, 0.42, 0.02), func(): skill_trees.open())
	star_badge(nav_trees_button, Vector2(14, 12))
	menu_save_buttons = [menu_pill, station_button, looks_button, nav_trees_button]

	# Top left: settings.
	var gear := square_button(menu_panel, "gear", settings_card.open)
	place(gear, 0, 0, 0, 0, 40, 40, 108, 108)

	# Corners: help (left), quit (right).
	var help := square_button(menu_panel, "help", toggle_help)
	place(help, 0, 1, 0, 1, 40, -108, 108, -40)
	var quit := square_button(menu_panel, "quit", func(): get_tree().quit())
	place(quit, 1, 1, 1, 1, -108, -108, -40, -40)

	await game.start_step(0.32)
	setup_card.build()
	bay_shop.build_station()
	await game.start_step(0.34)
	saves_card.build()
	settings_card.build()


## Theme for everything in the menu: rounded white buttons with dark text, a bold
## rounded font where the system has one.
func menu_theme() -> Theme:
	var th := Theme.new()
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Arial Rounded MT Bold", "Nunito", "Segoe UI Black", "Segoe UI", "Roboto", "Arial"])
	f.font_weight = 800
	th.default_font = f
	th.set_color("font_color", "Label", MENU_INK)
	for st in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var on: bool = st == "pressed" or st == "hover_pressed"
		var bg: Color = MENU_RED if on else (Color(1.0, 0.93, 0.8) if st == "hover" else Color.WHITE)
		if st == "disabled":
			bg = Color(0.92, 0.9, 0.87)
		var sb := menu_box(bg, 16, MENU_RED if on else Color(0.9, 0.84, 0.75), 2,
			MENU_RED_DARK if on else MENU_SHADE, 2 if on else 4)
		sb.set_content_margin_all(8)
		th.set_stylebox(st, "Button", sb)
	th.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	th.set_color("font_color", "Button", MENU_INK)
	th.set_color("font_hover_color", "Button", MENU_INK)
	th.set_color("font_pressed_color", "Button", Color.WHITE)
	th.set_color("font_hover_pressed_color", "Button", Color.WHITE)
	th.set_color("font_disabled_color", "Button", Color(0.6, 0.56, 0.52))
	th.set_font_size("font_size", "Button", 18)
	# Tooltips: dark text on a solid cream box (the engine's default box is dark and see-through).
	var tip := menu_box(MENU_CREAM, 10, MENU_INK, 2, Color(0, 0, 0, 0), 0)
	tip.content_margin_left = 12
	tip.content_margin_right = 12
	tip.content_margin_top = 6
	tip.content_margin_bottom = 6
	th.set_stylebox("panel", "TooltipPanel", tip)
	th.set_color("font_color", "TooltipLabel", MENU_INK)
	th.set_color("font_shadow_color", "TooltipLabel", Color(0, 0, 0, 0))
	th.set_font_size("font_size", "TooltipLabel", 18)
	return th


## Rounded box with a hard drop shadow below it (a chunky, toy-like button or card).
func menu_box(bg: Color, radius: int, border: Color, border_w: int, shade: Color, drop: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.set_border_width_all(border_w)
	sb.border_color = border
	sb.shadow_color = shade
	sb.shadow_size = 1 if drop > 0 else 0
	sb.shadow_offset = Vector2(0, drop)
	sb.anti_aliasing = true
	return sb


## Keep a button's words dark while it is held or picked. menu_theme() turns them white for
## its red pressed look, so every button with a light pressed box of its own needs this.
func dark_pressed_text(b: Button) -> void:
	for c in ["font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(c, MENU_INK)


## Big round picture button with its word underneath.
func _round_button(parent: Control, icon: String, text: String, d: int, col: Color, shade: Color, cb: Callable) -> Button:
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_END
	v.add_theme_constant_override("separation", 8)
	parent.add_child(v)
	var b := Button.new()
	b.custom_minimum_size = Vector2(d, d)
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.focus_mode = Control.FOCUS_NONE
	b.icon = Icons.tex(icon, int(d * 0.5))
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	for st in ["normal", "hover", "pressed"]:
		var c: Color = col.lightened(0.12) if st == "hover" else (col.darkened(0.1) if st == "pressed" else col)
		b.add_theme_stylebox_override(st, menu_box(c, d / 2, Color.WHITE, 6 if d > 130 else 5, shade, 3 if st == "pressed" else 8))
	b.add_theme_stylebox_override("disabled", menu_box(MENU_OFF, d / 2, Color.WHITE, 6 if d > 130 else 5, MENU_SHADE, 3))
	b.add_theme_color_override("icon_disabled_color", MENU_OFF_ICON)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.pressed.connect(cb)
	v.add_child(b)
	var l := label(v, 28 if d > 130 else 22)
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return b


## Picture of the active save slot (registered in slot_badges).
func slot_badge(parent: Control, size: int) -> TextureRect:
	var t := icon_rect(parent, "slot_%d" % game.saves.active, size)
	t.set_meta("size", size)
	slot_badges.append(t)
	return t


## White chip: the active slot's picture and "This save only" (Station and Looks headers).
func save_chip(parent: Control) -> PanelContainer:
	var chip := PanelContainer.new()
	var sb := menu_box(Color.WHITE, 999, Color.WHITE, 0, MENU_SHADE, 3)
	sb.content_margin_left = 6
	sb.content_margin_right = 14
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	chip.add_theme_stylebox_override("panel", sb)
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(chip)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_child(h)
	slot_badge(h, 36)
	var l := label(h, 18)
	l.text = tr("menu.this_save")
	l.add_theme_color_override("font_color", MENU_INK)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return chip


## Show the active slot on every slot badge.
func refresh_slot_badges() -> void:
	for t in slot_badges:
		t.texture = Icons.tex("slot_%d" % game.saves.active, int(t.get_meta("size")))


## White rounded square with just a picture (corner buttons).
func square_button(parent: Control, icon: String, cb: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(68, 68)
	b.focus_mode = Control.FOCUS_NONE
	b.icon = Icons.tex(icon, 36)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	for st in ["normal", "hover", "pressed"]:
		var c: Color = Color(1.0, 0.93, 0.8) if st == "hover" else Color.WHITE
		b.add_theme_stylebox_override(st, menu_box(c, 20, Color.WHITE, 0, MENU_SHADE, 2 if st == "pressed" else 5))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


## Cream card in the middle of the screen with a title and a close button.
func menu_card(title: String, icon: String, w: float, h: float, parent: Control = menu_panel) -> Array:
	var card := PanelContainer.new()
	var sb := menu_box(MENU_CREAM, 24, MENU_RED, 4, MENU_RED_DARK, 8)
	sb.set_content_margin_all(20)
	card.add_theme_stylebox_override("panel", sb)
	parent.add_child(card)
	place(card, 0.5, 0.5, 0.5, 0.5, -w / 2, -h / 2, w / 2, h / 2)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	card.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	v.add_child(head)
	icon_rect(head, icon, 48)
	var t := label(head, 32)
	t.text = title
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var close := Button.new()
	close.icon = Icons.tex("close", 28)
	close.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	close.custom_minimum_size = Vector2(TOUCH_MIN, TOUCH_MIN)
	close.focus_mode = Control.FOCUS_NONE
	close.tooltip_text = tr("common.close")
	close.pressed.connect(close_cards)
	head.add_child(close)
	card.visible = false
	return [card, v]


## New game card: setup_card.gd. Saves card: saves_card.gd. Settings card: settings_card.gd.
const MENU_MUTED := Color(0.42, 0.35, 0.28)
const MENU_LINE := Color(0.9, 0.85, 0.78)
## Buttons with nothing to act on (no save yet): their fill, and the tint of their picture.
const MENU_OFF := Color(0.68, 0.68, 0.7)
const MENU_OFF_ICON := Color(1, 1, 1, 0.45)


## A big toggle tile with its own content row; picked: tinted and a thick border in `col`.
## Returns [button, content HBox].
func pick_button(parent: Control, picked: bool, col: Color, min_size: Vector2) -> Array:
	var b := Button.new()
	b.toggle_mode = true
	b.button_pressed = picked
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = min_size
	var off := menu_box(Color.WHITE, 16, MENU_LINE, 2, Color(0, 0, 0, 0), 0)
	var hov := menu_box(Color(1.0, 0.97, 0.92), 16, MENU_LINE, 2, Color(0, 0, 0, 0), 0)
	var on := menu_box(col.lerp(Color.WHITE, 0.88), 16, col, 5, Color(0, 0, 0, 0), 0)
	for st in ["normal", "hover", "pressed", "hover_pressed"]:
		var sb: StyleBoxFlat = on if picked else (hov if st == "hover" else off)
		b.add_theme_stylebox_override(st, sb)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	parent.add_child(b)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(h)
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 12
	h.offset_right = -12
	return [b, h]


## The menu city shows the active slot's station.
func restart_menu_city() -> void:
	if game.demo:
		game.start_demo()


func _open_looks() -> void:
	close_cards()
	looks.open()


func _open_station() -> void:
	close_cards()
	bay_shop.station_sig = ""
	_station_open_sig = "%d|%s" % [game.bank, ",".join(game.station_vehicles)]
	station_panel.visible = true
	card_shown(true)
	bay_shop.refresh_station()


## Close the cards; if the station changed, the city behind the menu restarts with it.
func close_cards() -> void:
	if station_panel and station_panel.visible and game.demo \
			and _station_open_sig != "%d|%s" % [game.bank, ",".join(game.station_vehicles)]:
		game.start_demo()
	if setup_panel:
		if setup_panel.visible:
			game.restore_picks()  # closed without Start: nothing chosen there is kept
		setup_panel.visible = false
	if station_panel:
		station_panel.visible = false
	if saves_panel:
		saves_panel.visible = false
	if saves_card.mode_panel:
		if saves_card.mode_panel.visible:
			game.restore_picks()  # closed without Play, the same
		saves_card.mode_panel.visible = false
	if settings_panel:
		settings_card.close()
	help_panel.visible = false
	card_shown(false)


## Escape: close the topmost open overlay, the same as its close or back button.
## Returns false when none was open.
func close_top_overlay() -> bool:
	if unlock_card.visible:
		unlock_card.next()
	elif picker.visible:
		picker.close()
	elif looks.visible:
		looks.close()
	elif skill_trees.visible:
		skill_trees.close()
	elif help_panel.visible:
		toggle_help()
	elif (station_panel and station_panel.visible) or (setup_panel and setup_panel.visible) \
			or (saves_panel and saves_panel.visible) or (settings_panel and settings_panel.visible) \
			or (saves_card.mode_panel and saves_card.mode_panel.visible):
		close_cards()
	elif shop_panel.visible:
		bay_shop.toggle()
	else:
		return false
	return true


## While a card is open the badge and the big buttons step aside.
func card_shown(v: bool) -> void:
	if menu_badge:
		menu_badge.visible = not v
		menu_nav.visible = not v


## Start a shift with the active slot's settings (after the Mission / Endless card).
func play_quick() -> void:
	game.start_mission(game.load_difficulty(), -1)


## Badge bob and the station summary.
func _refresh_menu() -> void:
	var t := Time.get_ticks_msec() / 1000.0
	Logo.bob(menu_badge, t)
	menu_pill.icon = Icons.tex("slot_%d" % game.saves.active, 44)
	menu_pill.text = tr("menu.station_pill") % [D.num(game.bank), game.station_mgr.bays_built()]
	refresh_slot_badges()
	saves_card.refresh()
	# No save in the active slot: nothing to play, build or dress up yet.
	var has_save: bool = game.saves.slot_used(game.saves.active)
	menu_play.disabled = not has_save
	for b in menu_save_buttons:
		b.disabled = not has_save


## Bottom offset for panels that sit on top of the job bar (higher when the bar grew by
## a mobile safe-area inset).
func bar_top() -> float:
	return -BAR_H - 14 - (job_bar.extra_bottom if job_bar != null else 0.0)


## Pixels the top bar covers at the top of the screen (from its contents, so it is right
## before the first layout too).
func top_cover() -> float:
	return top_bar.offset_top + top_bar.get_combined_minimum_size().y


## Pixels the job bar covers at the bottom of the screen.
func bottom_cover() -> float:
	return BAR_H + job_bar.extra_bottom


## The job bar changed height: move the panels resting on it.
func bar_moved() -> void:
	for p in [log_panel, action_panel, shop_panel]:
		if p != null:
			p.offset_top = bar_top()
			p.offset_bottom = bar_top()


func place(c: Control, al: float, at: float, ar: float, ab: float, ol: float, ot: float, orr: float, ob: float) -> void:
	c.anchor_left = al
	c.anchor_top = at
	c.anchor_right = ar
	c.anchor_bottom = ab
	c.offset_left = ol
	c.offset_top = ot
	c.offset_right = orr
	c.offset_bottom = ob


func _panel(parent: Control) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.06, 0.09, 0.85)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(10)
	p.add_theme_stylebox_override("panel", sb)
	parent.add_child(p)
	return p


func icon_rect(parent: Control, name: String, size: int) -> TextureRect:
	var t := TextureRect.new()
	t.texture = Icons.tex(name, size)
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	parent.add_child(t)
	return t


## Picture on a button: above the text (`top`) or left of it.
func set_icon(b: Button, tex: Texture2D, top := false) -> void:
	b.icon = tex
	b.expand_icon = false
	if top:
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP


func label(parent: Control, size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	parent.add_child(l)
	return l


## icon_group items for the time of day picks: one [icon, name key] per D.TIME_OF_DAY entry.
func time_of_day_items() -> Array:
	var items: Array = []
	for k in D.TIME_OF_DAY.size():
		items.append([["sun", "sunset", "moon", "day_night"][mini(k, 3)], D.TIME_OF_DAY[k].name])
	return items


## A small caption over a row of picture-only buttons, one pressed at a time (red);
## `items` holds [icon, tooltip key] pairs, `cb` gets the index tapped. Returns the buttons.
func icon_group(parent: Control, caption: String, items: Array, selected: int, cb: Callable) -> Array[Button]:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	parent.add_child(v)
	var cap: Label = label(v, 15)
	cap.text = caption
	cap.add_theme_color_override("font_color", MENU_MUTED)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	v.add_child(row)
	var group := ButtonGroup.new()
	var out: Array[Button] = []
	for k in items.size():
		var b := Button.new()
		b.icon = Icons.tex(items[k][0], 38)
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.tooltip_text = tr(items[k][1])
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = k == selected
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(64, 64)
		b.add_theme_stylebox_override("normal", menu_box(Color.WHITE, 14, MENU_LINE, 2, Color(0, 0, 0, 0), 0))
		b.add_theme_stylebox_override("hover", menu_box(Color(1.0, 0.97, 0.92), 14, MENU_LINE, 2, Color(0, 0, 0, 0), 0))
		b.add_theme_stylebox_override("pressed", menu_box(MENU_RED, 14, MENU_RED, 0, Color(0, 0, 0, 0), 0))
		b.add_theme_stylebox_override("hover_pressed", menu_box(MENU_RED.lightened(0.1), 14, MENU_RED, 0, Color(0, 0, 0, 0), 0))
		b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		b.pressed.connect(cb.bind(k))
		row.add_child(b)
		out.append(b)
	return out


func _set_game_ui(v: bool) -> void:
	toolbar.visible = v
	shop_panel.visible = false
	job_bar.dirty()
	info_panel.visible = v
	log_panel.visible = false  # _refresh_log shows it once there is something to read
	controls.visible = v
	top_bar.visible = v
	hud_menu.visible = false
	action_panel.visible = false
	play_controls.action_sig = ""


## Top bar, menu sheet and unit buttons: play_controls.gd.


## A label in the title font (Lilita One).
func hud_label(parent: Control, size: int, col: Color) -> Label:
	var l := label(parent, size)
	l.add_theme_font_override("font", LOGO_FONT)
	l.add_theme_color_override("font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Whether `panel`, due for a rebuild since `due_ms`, waits with it: one of its buttons is held down, and
## a button freed or moved before the release loses the click.
func press_waits(panel: Control, due_ms: int) -> bool:
	return Time.get_ticks_msec() - due_ms < PRESS_WAIT_MS \
		and panel.find_children("*", "BaseButton", true, false).any(func(b): return b.is_pressed())


func confirm_pending(key: String) -> bool:
	return confirm_key == key and Time.get_ticks_msec() - confirm_ms < CONFIRM_MS


func confirm_sig() -> String:
	return confirm_key if confirm_key != "" and Time.get_ticks_msec() - confirm_ms < CONFIRM_MS else ""


func show_menu() -> void:
	game.enter_menu()
	unlock_card.visible = false
	skill_trees.visible = false
	looks.visible = false
	picker.visible = false
	menu_panel.visible = true
	end_panel.visible = false
	fail_panel.visible = false
	top_bar.visible = false
	close_cards()
	_set_game_ui(false)


func show_game() -> void:
	close_cards()
	unlock_card.visible = false
	skill_trees.visible = false
	looks.visible = false
	picker.visible = false
	menu_panel.visible = false
	end_panel.visible = false
	fail_panel.visible = false
	top_bar.visible = true
	_set_game_ui(true)


func show_end(victory: bool, reason: String, score: int, best: int, lines: Array[String]) -> void:
	game.audio.set_shift_over(true)  # game sounds off under the card; only the music plays
	star_toast_panel.visible = false
	toolbar.visible = false
	shop_panel.visible = false
	if not victory:
		fail_card.show(score)
		return
	end_panel.show_for(score, best)


## Wide chunky button: a picture and a word on a coloured pill with a hard shadow.
func pill_button(parent: Control, icon: String, text: String, col: Color, shade: Color, w: int, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.icon = Icons.tex(icon, 52)
	b.custom_minimum_size = Vector2(w, 92)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", LOGO_FONT)
	b.add_theme_font_size_override("font_size", 38)
	for c in ["font_color", "font_hover_color", "font_pressed_color"]:
		b.add_theme_color_override(c, Color.WHITE)
	b.add_theme_constant_override("h_separation", 14)
	for st in ["normal", "hover", "pressed"]:
		var c: Color = col.lightened(0.1) if st == "hover" else (col.darkened(0.1) if st == "pressed" else col)
		var bsb := menu_box(c, 999, HUD_INK, 3, shade, 3 if st == "pressed" else 7)
		bsb.content_margin_left = 22
		bsb.content_margin_right = 34
		b.add_theme_stylebox_override(st, bsb)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


## Screen rects the HUD covers during play (top bar, bay bar, menu, log, action
## panel, the tutorial's video and task card ...): a fire behind one of these counts as
## out of view and gets an arrow, and the arrows keep clear of them.
func blocking_rects() -> Array[Rect2]:
	return panel_rects() + radio_chips.rects()


## The same without the radio chips, which find their own place clear of these.
func panel_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	for p: Control in [top_bar, toolbar, shop_panel, menu_button, hud_menu, log_panel, action_panel,
			info_panel, pump_game, guide_panel, ladder_demo, debug_button]:
		if p != null and p.is_visible_in_tree():
			out.append(p.get_global_rect())
	if tutorial_view != null:
		out.append_array(tutorial_view.rects())
	return out


## A card or page over the whole game is open (menu, end cards, help, skill trees, a
## full-screen tutorial scene ...).
func full_card_open() -> bool:
	for p: Control in [menu_panel, settings_panel, end_panel, fail_panel, help_panel, skill_trees, looks, picker, unlock_card,
			debug_modal, tutorial_view.full if tutorial_view != null else null]:
		if p != null and p.is_visible_in_tree():
			return true
	return false


## Practice guide: a cream banner under the top bar (four step dots and what to do)
## and a big hand that bobs over the thing to tap.
func _build_guide() -> void:
	guide_panel = PanelContainer.new()
	guide_panel.theme = menu_theme()
	guide_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := menu_box(MENU_CREAM, 999, MENU_RED, 4, MENU_RED_DARK, 5)
	sb.content_margin_left = 18
	sb.content_margin_right = 26
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	guide_panel.add_theme_stylebox_override("panel", sb)
	root.add_child(guide_panel)
	place(guide_panel, 0.5, 0, 0.5, 0, -360, 64, 360, 130)
	guide_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	guide_panel.add_child(h)
	for k in 4:
		var d := Panel.new()
		d.custom_minimum_size = Vector2(18, 18)
		d.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		d.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(d)
		guide_dots.append(d)
	guide_label = label(h, 24)
	guide_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	guide_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	guide_panel.visible = false
	guide_hand = TextureRect.new()
	guide_hand.texture = Icons.tex("hand", int(HAND))
	guide_hand.mouse_filter = Control.MOUSE_FILTER_IGNORE
	guide_hand.visible = false
	guide_hand.z_index = 1  # over every panel, the skill trees and the edge arrows
	root.add_child(guide_hand)


func refresh_guide() -> void:
	if guide_panel == null:
		return
	var k: int = game.practice_step
	guide_panel.visible = k > 0
	if k <= 0:
		guide_hand.visible = false
		return
	guide_label.text = tr(game.PRACTICE_STEPS[k])
	for i in guide_dots.size():
		var c: Color = Color(0.18, 0.64, 0.29) if i + 1 < k or k == 5 else (MENU_RED if i + 1 == k else Color(0.88, 0.83, 0.75))
		guide_dots[i].add_theme_stylebox_override("panel", menu_box(c, 999, c, 0, Color(0, 0, 0, 0), 0))


## The hand on its target, bobbing: a button (Control) or a spot in the city (Vector3). Under a card or page
## over the whole game it is hidden, unless its target is in the skill trees.
func _update_guide() -> void:
	if guide_hand == null:
		return
	var target = game.tutorial.target() if game.tutorial.active else (game.coach.practice_target() if game.practice_step > 0 else null)
	var button: Control = target if target is Control else null
	var card := full_card_open()
	guide_hand.visible = target != null and game.camera != null and not help_panel.visible and not settings_panel.visible \
		and (button == null or button.is_visible_in_tree()) \
		and (not card or (button != null and skill_trees.is_ancestor_of(button)))
	if not guide_hand.visible:
		return
	_place_hand(button.get_global_rect() if button != null else _city_spot(target),
		root.size.y if card else toolbar.get_global_rect().position.y)


## Where the hand points for world point `at`: on it, or out of view or under a panel on its edge arrow (a tap
## there brings the view to it), without one at the screen edge.
func _city_spot(at: Vector3) -> Rect2:
	var arrow = fire_indicators.arrow_at(at)
	if arrow != null:
		return Rect2(arrow, Vector2.ZERO).grow(FireIndicatorsScript.ARROW_SIZE * 0.7)
	var p: Vector2 = game.camera.unproject_position(at)
	if not Rect2(Vector2.ZERO, Vector2(root.size.x, toolbar.get_global_rect().position.y)).has_point(p):
		p = p.clamp(Vector2(40.0, 150.0), root.size - Vector2(80.0, 120.0))
	return Rect2(p, Vector2.ZERO)


## The hand under `spot` with its fingertip just inside the lower edge, so what is on a button stays in view.
## Without room above `floor_y`, or with the selected vehicle's buttons there, it points down from above instead;
## near the right edge it is mirrored.
func _place_hand(spot: Rect2, floor_y: float) -> void:
	var dip := minf(HAND_DIP, spot.size.y * 0.25)
	var under := Rect2(spot.get_center().x - HAND * HAND_TIP.x, spot.end.y - dip, HAND, HAND + HAND_BOB)
	var buttons := action_panel.get_global_rect()
	var down := under.end.y > floor_y or (action_panel.visible and not full_card_open() \
		and under.intersects(buttons) and not buttons.encloses(spot))
	guide_tip = Vector2(spot.get_center().x, spot.position.y + dip if down else spot.end.y - dip)
	guide_hand.flip_v = down
	guide_hand.flip_h = guide_tip.x + HAND * (1.0 - HAND_TIP.x) > root.size.x
	var in_hand := Vector2(1.0 - HAND_TIP.x if guide_hand.flip_h else HAND_TIP.x, 1.0 - HAND_TIP.y if down else HAND_TIP.y)
	var bob := absf(sin(Time.get_ticks_msec() / 1000.0 * 4.0)) * HAND_BOB
	guide_hand.position = guide_tip - in_hand * HAND + Vector2(0.0, -bob if down else bob)


func toggle_help() -> void:
	var show := not help_panel.visible
	if menu_panel.visible:
		close_cards()
		card_shown(show)
	help_panel.visible = show
	if show:
		help_panel.open(menu_panel.visible)


## Carry on from the HUD this one replaces during a shift (main._rebuild_hud): the radio
## log, the practice guide and the tutorial's scene.
func take_over(old: CanvasLayer) -> void:
	callouts.assign(old.callouts)
	radio_chips.take_over(old.radio_chips)
	log_expanded = old.log_expanded
	refresh_guide()
	tutorial_view.take_over(old.tutorial_view)


func clear_callouts() -> void:
	callouts.clear()
	radio_chips.clear()
	log_label.text = ""


## `text` with its clock time goes into the log. `about`: the bare text and what main.callout knows
## about it, for its chip (radio_chips.add). True if the player can see it now: as a chip or in the open log.
func add_callout(text: String, about := {}) -> bool:
	callouts.append(text)
	while callouts.size() > LOG_HISTORY:
		callouts.pop_front()
	var mode := int(game.settings.get_value("radio_log"))
	if mode == Settings.RadioLog.NEW or (mode == Settings.RadioLog.PROBLEMS and radio_chips.is_problem(about)):
		radio_chips.add(about.get("text", text), about)
	_refresh_log()
	return log_panel.is_visible_in_tree() or radio_chips.shows(about.get("text", text))


func toggle_info() -> void:
	game.settings.set_value("info", not info_expanded)


## Key L and the menu sheet's row. Does nothing with the log hidden in Settings.
func toggle_log() -> void:
	log_expanded = not log_expanded
	_refresh_log()


func close_log() -> void:
	log_expanded = false
	_refresh_log()


## The log: every callout of the shift, while the player has it open. The radio_log setting
## (Settings.RadioLog): hidden closes it and takes its row off the menu sheet; chips at the edge
## are there with new messages on, or with problems on for those alone.
func _refresh_log() -> void:
	if not toolbar.visible:
		return
	var mode := int(game.settings.get_value("radio_log"))
	var hidden := mode == Settings.RadioLog.HIDDEN
	if hidden:
		log_expanded = false
	if mode == Settings.RadioLog.PROBLEMS:
		radio_chips.keep_problems()
	elif mode != Settings.RadioLog.NEW:
		radio_chips.clear()
	if log_button.visible == hidden:
		log_button.visible = not hidden
		hud_menu.reset_size()  # the sheet closes the gap
	log_panel.visible = log_expanded and not callouts.is_empty()
	if not log_panel.visible:
		return
	var txt := "\n".join(callouts) + tr("log.hide_history")
	if log_label.text != txt:
		log_label.text = txt
		log_panel.offset_top = log_panel.offset_bottom  # shrink back; grows upward to fit the text


func refresh() -> void:
	_update_guide()
	refresh_debug_bits()
	if star_toast_panel.visible and Time.get_ticks_msec() - _star_toast_ms > STAR_TOAST_MS:
		star_toast_panel.visible = false
	if game.grid == null or game.is_in_menu():
		_refresh_menu()
		bay_shop.refresh_station()
		return
	play_controls.refresh_top()
	job_bar.refresh()
	bay_shop.refresh_shop()
	play_controls.refresh_actions()
	play_controls.pulse_next_step()
	pump_game.refresh(get_process_delta_time())
	var m: bool = game.audio.muted
	var mt := tr("sheet.muted") if m else tr("sheet.sound")
	if mute_button.text != mt:
		mute_button.text = mt
		mute_button.icon = Icons.tex("muted" if m else "sound", 36)
	_refresh_log()
	info_label.text = info_text()
	info_label.custom_minimum_size.x = 340 if info_expanded else 260
	legend.visible = info_expanded
	var c: Vector2i = game.hover
	var burning: bool = game.grid.in_bounds(c) and game.grid.intensity[game.grid.idx(c)] > 0.0
	info_icon.visible = burning
	if burning:
		info_icon.texture = Icons.tex(Icons.fire(game.grid.ftype[game.grid.idx(c)]), INFO_ICON)


## Compact by default: one line for the tile under the cursor / last tap (fire, victim,
## water). I (or Info in Settings) shows everything: unit hints, fuel, the agent legend.
func info_text() -> String:
	if not info_expanded:
		return _info_short()
	var lines: Array[String] = []
	var g = game.grid
	if game.selected and is_instance_valid(game.selected):
		lines.append(tr("info.selected") % game.selected.display_name())
		lines.append("  " + game.selected.order_hint())
	var c: Vector2i = game.hover
	if g.in_bounds(c):
		var i: int = g.idx(c)
		var b: int = g.bld[i]
		var mname: String = [tr("info.material.road"), tr("info.material.yard"), tr("info.material.building")][g.mat[i]]
		lines.append("")
		lines.append(tr("info.tile") % [c.x, c.y, mname, (" " + g.building_names[b]) if b >= 0 else ""])
		if b >= 0 and g.building_destroyed[b]:
			lines.append(tr("info.collapsed"))
		lines.append(tr("info.fuel") % int(g.fuel[i] / maxf(0.01, D.START_FUEL[g.mat[i]]) * 100.0))
		if g.intensity[i] > 0.0:
			lines.append(tr("info.fire_long") % int(g.intensity[i] * 100.0))
		var tw = game.crew_at(c)
		if tw:
			lines.append("  %s" % tw.display_name())
		var v = game.victim_near(c)
		if v:
			var vtxt: String = tr("info.victim.trapped_long") if v.kind == 1 \
				else (tr("info.victim.cut_off_long") if v.cut_off else tr("info.victim.walking_to_exit"))
			lines.append(tr("info.victim.line") % ["" if v.cell == c else tr("info.victim.inside"), vtxt])
		for wp in game.water_points:
			if wp.cell == c:
				lines.append(tr("info.water.lines_free") % [wp.display_name(), wp.max_outlets() - game.outlets_used(wp), wp.max_outlets()])
	if game.preview_supply != "":
		lines.insert(0, game.preview_supply)
	lines.append("")
	lines.append(tr("info.legend"))
	lines.append(tr("info.hide_details"))
	return "\n".join(lines)


func _info_short() -> String:
	var g = game.grid
	var c: Vector2i = game.hover
	var parts: Array[String] = []
	if game.preview_supply != "":
		parts.append(game.preview_supply)
	if g.in_bounds(c):
		var i: int = g.idx(c)
		var b: int = g.bld[i]
		var what: String = (tr("info.building_short") + g.building_names[b]) if b >= 0 else [tr("info.material.road"), tr("info.material.yard"), tr("info.material.building")][g.mat[i]]
		if b >= 0 and g.building_destroyed[b]:
			what += tr("info.collapsed_short")
		if g.intensity[i] > 0.0:
			what += tr("info.fire_short") % [int(g.intensity[i] * 100.0), [tr("info.fire_tag.normal"), tr("info.fire_tag.oil"), tr("info.fire_tag.electrical")][g.ftype[i]]]
		parts.append(what)
		var v = game.victim_near(c)
		if v:
			parts.append(tr("info.victim.short") + (tr("info.victim.trapped") if v.kind == 1 else (tr("info.victim.cut_off") if v.cut_off else tr("info.victim.walking_out"))))
		for wp in game.water_points:
			if wp.cell == c:
				parts.append(tr("info.water.free_short") % [wp.display_name(), wp.max_outlets() - game.outlets_used(wp), wp.max_outlets()])
	if parts.is_empty():
		return tr("info.details")
	return "\n".join(parts)


# ---------------------------------------------------------------- stars

## A badge on a button that leads to the skill trees (star_badge.gd).
func star_badge(b: Button, inset: Vector2, with_count := true) -> void:
	StarBadgeScript.new().setup(self, game, b, inset, with_count)


## A row for the stars a shift earned (filled by fill_stars), centred.
func star_row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(row)
	return row


## Normal shift: the four goals, each its picture on a gold star when met, a grey star
## when not. Endless: one gold star per star earned. Nothing in practice.
func fill_stars(row: HBoxContainer) -> void:
	for c in row.get_children():
		row.remove_child(c)
		c.queue_free()
	row.visible = not game.practice
	if game.practice:
		return
	if game.endless:
		for k in game.last_stars.size():
			icon_rect(row, "star", 56)
		if game.last_stars.is_empty():
			icon_rect(row, "star_empty", 56)
		return
	var goal_icon := {"heart": "heart", "house": "house", "clock": "clock", "shift": "station"}
	for g in D.STAR_GOALS:
		var got: bool = g in game.last_stars
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 2)
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.set_meta("goal", g)
		v.set_meta("got", got)
		row.add_child(v)
		icon_rect(v, "star" if got else "star_empty", 56)
		var ic := icon_rect(v, goal_icon[g], 34)
		ic.modulate.a = 1.0 if got else 0.4


func _build_star_toast() -> void:
	star_toast_panel = PanelContainer.new()
	var sb := menu_box(HUD_NAVY, 22, HUD_GOLD, 3, HUD_DEEP, 5)
	sb.content_margin_left = 16
	sb.content_margin_right = 20
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	star_toast_panel.add_theme_stylebox_override("panel", sb)
	star_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(star_toast_panel)
	place(star_toast_panel, 0.5, 0, 0.5, 0, 0, 122, 0, 122)  # below the alarm tag and the star pill
	star_toast_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	star_toast_panel.add_child(h)
	star_toast_row = HBoxContainer.new()
	star_toast_row.add_theme_constant_override("separation", 2)
	star_toast_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(star_toast_row)
	star_toast_label = hud_label(h, 26, Color.WHITE)
	star_toast_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	star_toast_panel.visible = false


## Endless: an on-screen "+2 · clean 5 minutes!" with that many stars (and a heart when
## nobody and no house was lost in the block).
func star_toast(n: int, clean: bool) -> void:
	for c in star_toast_row.get_children():
		star_toast_row.remove_child(c)
		c.queue_free()
	for k in n:
		icon_rect(star_toast_row, "star", 40)
	if clean:
		icon_rect(star_toast_row, "heart", 34)
	star_toast_label.text = "+%d%s" % [n, tr("stars.clean_toast") if clean else ""]
	star_toast_panel.visible = true
	game.audio.play_ui("star")
	_star_toast_ms = Time.get_ticks_msec()


# ---------------------------------------------------------------- debug

func _build_debug() -> void:
	debug_modal = DebugModalScript.new()
	root.add_child(debug_modal)
	debug_modal.setup(self, game)
	# Orange DEBUG tag, bottom right corner: this slot was changed with the debug modal.
	debug_tag = PanelContainer.new()
	var sb := menu_box(Color(1.0, 0.54, 0.12), 10, HUD_INK, 2, HUD_DEEP, 0)
	sb.content_margin_left = 8
	sb.content_margin_right = 10
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	debug_tag.add_theme_stylebox_override("panel", sb)
	debug_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(debug_tag)
	place(debug_tag, 1, 1, 1, 1, -8, -6, -8, -6)
	debug_tag.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	debug_tag.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 4)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	debug_tag.add_child(h)
	icon_rect(h, "bug", 20)
	var l := hud_label(h, 16, Color.WHITE)
	l.text = "DEBUG"
	debug_tag.visible = false
	# Bug button (right edge, middle) once debug was switched on by the logo taps.
	debug_button = square_button(root, "bug", toggle_debug)
	place(debug_button, 1, 0.5, 1, 0.5, -76, -34, -8, 34)
	debug_button.tooltip_text = "Debug (F12)"
	debug_button.visible = false
	# The modal over everything else.
	root.move_child(debug_modal, root.get_child_count() - 1)


func refresh_debug_bits() -> void:
	debug_tag.visible = game.career.debug_used
	debug_button.visible = game.debug_available() and bool(game.saves.get_global("debug", "on", false))
	if debug_modal.visible:
		debug_modal.refresh()


func debug_open() -> bool:
	return debug_modal != null and debug_modal.visible


func toggle_debug() -> void:
	if debug_modal.visible:
		debug_modal.close()
	elif game.debug_available():
		debug_modal.open()


## Settings logo: 7 taps in a row (at most 1.5 s apart) show or hide the debug bug button
## (touch screens have no F12). Release builds have no debug: the taps do nothing.
func on_settings_logo(event: InputEvent) -> void:
	if not game.debug_available():
		return
	var tap: bool = (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT) \
		or (event is InputEventScreenTouch and event.pressed)
	if not tap or (event is InputEventMouse and event.device == InputEvent.DEVICE_ID_EMULATION):
		return  # (a mouse click made from a touch: the touch itself counted)
	var now := Time.get_ticks_msec()
	_logo_taps = _logo_taps + 1 if now - _logo_tap_ms < 1500 else 1
	_logo_tap_ms = now
	if _logo_taps >= 7:
		_logo_taps = 0
		game.saves.set_global("debug", "on", not bool(game.saves.get_global("debug", "on", false)))
