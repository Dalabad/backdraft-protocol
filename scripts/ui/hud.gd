extends CanvasLayer
## All UI, built in code: top status bar, bay bar, info panel,
## radio callout log (doubles as subtitles), menu, help and end screens.

const D = preload("res://scripts/core/game_data.gd")

const HELP_TEXT := """CONTROLS (TOUCH: every key also has a button on screen)
  Tap a vehicle or crew to select it, then tap where it should go (a tile, a victim, a fire,
  its bay to send it home). Tap another unit to select that one; tap the selected one again
  (or X) to let go. A crew tapping its parked van gets in. Drag one finger to pan,
  pinch to zoom, twist two fingers to turn the view.
  WASD / arrows   pan camera        Mouse wheel / + -   zoom
  Hold middle mouse + drag sideways   turn the camera to see other sides
  Arrows on the screen edge point to fires out of view: click one to jump there
  1-5 / bay cards   select the vehicle in that FIRE STATION bay
  Mouse: click works like a tap (select, then click where to go); right-click also sends
  I     show / hide the details panel (tile, unit hints)
  R   send the selected vehicle back to its bay (it backs in, ready to roll out again)
  C   switch the selected engine's agent: Water / Foam / CO2 (deck gun and attack crew)
  T   switch the selected troop carrier's crew between Rescue and Attack (hand line)
  Fire Engines have two crews: one lays the supply line, one attacks on a hand line
  Troop Carriers bring their crew to the kerb nearest the job: tap (right-click) a victim with the
  carrier (or the crew) selected; the crew carries them out on a stretcher, an ambulance does the rest
  Vehicles never leave their crews behind: moving or sending one home packs up first
  The city lives by the clock (top bar): busy streets at rush hour, quiet at night.
  Cars pull onto the kerb for vehicles with beacons on; people cross at the zebras
  CAR CRASHES (amber arrow): the wreck blocks the road. A rescue crew cuts each trapped
  person free (8s), then carries them out. Spilt fuel lights from fire or a passing car's
  spark: cover it with Foam. A leaking car catches fire on its own unless it is foamed.
  Once it is safe, tow trucks clear the road (+$150)
  The station grows: build bays and buy vehicles with what you earn (bay cards, or the
  station panel in the main menu). Money carries over from mission to mission.

WATER SUPPLY
  Crews and engines first go to a water source within 8 tiles of their spot,
  couple up, then lay the hose back to their spot. Only then can crews spray.
  Engines carry a 20s tank: they park and spray from it right away while a crew member
  walks to the source and lays the line back, then climbs aboard. Hooked up they spray
  without limit. Empty tank: the engine drives to the source itself to hook up or refill.
  Moving within hose reach of the same source? They drag the charged line along.
  Sources: red hydrants (2 lines), ponds (2), a hooked-up engine (3),
  or a tap on another crew's charged line (2). Moving a source cuts the crews behind it.
  Esc   deselect
  F     fast-forward x4 between alarms (drops back to 1x on a new alarm)
  Space slow-motion
  P     pause                         F1  toggle this help
  L     show / hide the radio log history (latest messages fade out on their own)
  M     sound on / off

READ THE FIRE BEFORE YOU COMMIT
  Clean flames            Normal (wood, paper) -> Water. Anything helps.
  Heavy black smoke       Oil / grease         -> Foam.  WATER SPREADS IT.
  Blue electric sparks    Electrical           -> CO2.   Water and foam make it worse.
Engines and crews spray the hottest fire in range that their agent knocks down, and
hold fire on types their agent would make worse: switch the agent to match the fire.
Only a limited number of fires burn at once: new alarms wait until you clear one.

Win: survive the outbreaks and put every fire out.
Lose: too many victims lost or buildings collapsed."""

const FireIndicatorsScript = preload("res://scripts/ui/fire_indicators.gd")
const Districts = preload("res://scripts/core/districts.gd")
const Icons = preload("res://scripts/ui/icons.gd")
const HelpCardScript = preload("res://scripts/ui/help_card.gd")
const JobBarScript = preload("res://scripts/ui/job_bar.gd")
const DebugModalScript = preload("res://scripts/ui/debug_modal.gd")
const ShiftDoneScript = preload("res://scripts/ui/shift_done.gd")
const UnlockCardScript = preload("res://scripts/ui/unlock_card.gd")
const SkillTreesScript = preload("res://scripts/ui/skill_trees.gd")
const LooksScript = preload("res://scripts/ui/looks.gd")
## The job bar's height (px at the 1600x900 base size): panels above it sit this high.
const BAR_H := 108.0  # job bar height (bar 5E, slim strip)
## Icon sizes (px): action buttons, bay cards, info box.
const ACTION_ICON := 40
const BAY_ICON := 48
const INFO_ICON := 36

var game: Node
## Stars: a row of them on the end cards; a toast when an endless block earns some.
var fail_star_row: HBoxContainer
var star_toast_panel: PanelContainer
var star_toast_row: HBoxContainer
var star_toast_label: Label
var _star_toast_ms := -100000
const STAR_TOAST_MS := 3500
## Debug (debug_modal.gd): the modal, the orange DEBUG tag (slot was changed with it) and
## a bug button for tablets once it was switched on by 7 taps on the Settings logo.
var debug_modal: Control
var debug_tag: PanelContainer
var debug_button: Button
var _logo_taps := 0
var _logo_tap_ms := 0
var fire_indicators: Control  # arrows to fires outside the view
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
var menu_panel: Control           # main menu over the running city (kids' "badge" look)
var menu_badge: Control           # bobs gently
var menu_pill: Button             # top right: active save slot and its station (opens Saves)
var saves_panel: PanelContainer   # Saves: the three slots
var settings_panel: PanelContainer  # Settings: sound and picture
var settings_sliders: Dictionary = {}  # setting key -> HSlider
var saves_row: HBoxContainer
var _saves_sig := ""
var menu_nav: Control             # the three big buttons
var setup_panel: PanelContainer   # New: time of day, mode, difficulty
var setup_box: VBoxContainer      # its choice rows
var district_buttons: Dictionary = {}  # district id -> its picture button
var new_slot := 1                 # New card: the slot the new career goes into
var setup_start: Button           # New card: Start (asks first when it replaces a save)
var station_panel: PanelContainer # Station: bays, buy / sell
var _station_open_sig := ""       # station as it was when the panel opened
const MENU_RED := Color(0.77, 0.12, 0.09)
const MENU_RED_DARK := Color(0.56, 0.07, 0.05)
const MENU_INK := Color(0.17, 0.1, 0.07)
const MENU_CREAM := Color(1.0, 0.97, 0.92)
const MENU_SHADE := Color(0.79, 0.73, 0.64)
## Main menu logo: helmet emblem, BACKDRAFT title in Lilita One, PROTOCOL ribbon.
const LOGO_HELMET := preload("res://assets/ui/logo_helmet.svg")
const TITLE_RIBBON := preload("res://assets/ui/title_ribbon.svg")
const LOGO_FONT := preload("res://assets/fonts/LilitaOne-Regular.ttf")
const MENU_LOGO_H := 330  # helmet + title + ribbon, px
## In-game HUD (A2): navy panels with a gold rim, dark outlines, cream bubbles.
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
## Skill tree page (skill_trees.gd), from the end card and the Station card.
var skill_trees: Control
## Looks page (looks.gd): uniform and station pickers, from the skill tree page.
var looks: Control
var station_trees_button: Button
## Mission failed card (fail A): dim screen, navy card with a helmet badge, the two
## limits as picture tiles, a small stats strip and big Again / Menu buttons.
var fail_panel: Control
var fail_tiles: HBoxContainer
var fail_stats: HBoxContainer
var fail_again: Button
var fail_menu: Button
var help_panel: PanelContainer   # Show me how (help_card.gd)
var guide_panel: PanelContainer   # practice shift: the step to do now
var guide_label: Label
var guide_dots: Array[Panel] = []
var guide_hand: TextureRect       # points at what to tap
var shop_box: VBoxContainer       # the shop's buttons
var _bay_sig := ""                # rebuild the shop only when something changed
var station_box: VBoxContainer    # station panel in the main menu
var _station_sig := ""
var ff_button: Button
var controls: Control             # top left: the menu button and its sheet
var menu_button: Button           # yellow round button, opens hud_menu
var hud_menu: PanelContainer      # radio log, info, help, sound, end shift; how to zoom and turn
var money_label: Label            # top bar chips
var clock_label: Label
var clock_icon: TextureRect
var saved_label: Label
var fires_label: Label
var alarm_label: Label            # red tag under the top bar
var pause_button: Button
var slow_button: Button
var mute_button: Button
var action_panel: PanelContainer  # bottom right: buttons for the selected unit
var action_title: Label
var agent_buttons: Array[Button] = []
var role_buttons: Array[Button] = []   # [rescue, attack]
var _action_sig := ""
## Buying needs a second tap within CONFIRM_MS (a stray tap never spends money).
var _confirm_key := ""
var _confirm_ms := 0
const CONFIRM_MS := 4000
## Touch targets: no button smaller than this (px at the 1600x900 base size).
const TOUCH_MIN := 52.0
var end_shift_button: Button  # endless mode only
var callouts: Array[String] = []
var info_expanded := false       # I: full details (unit hints, tile fuel, legend)
var callout_ms: Array[int] = []  # real time each callout arrived
var log_expanded := false        # L: show the full history instead of just the latest
const LOG_SHOW_SECS := 8.0       # a callout stays on screen this long (real time)
const LOG_FADE_SECS := 1.5       # then fades out over this long
const LOG_RECENT := 4            # at most this many lines while collapsed
const LOG_HISTORY := 10


func setup(g: Node) -> void:
	game = g
	root = Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(root, 0, 0, 1, 1, 0, 0, 0, 0)
	add_child(root)

	# Below every panel, so the HUD stays clickable over an arrow.
	fire_indicators = FireIndicatorsScript.new()
	root.add_child(fire_indicators)
	fire_indicators.setup(game)

	_build_top_bar()

	job_bar = JobBarScript.new()
	root.add_child(job_bar)
	job_bar.setup(self, game)
	_place(job_bar, 0, 1, 1, 1, 0, 0, 0, 0)
	job_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	toolbar = job_bar
	_build_shop()

	info_panel = _panel(root)
	_place(info_panel, 1, 0, 1, 0, -8, 54, -8, 54)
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
	info_label = _label(ih, 14)
	info_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_label.custom_minimum_size = Vector2(260, 0)
	info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Legend: flames -> water, black smoke -> foam, sparks -> CO2.
	legend = HBoxContainer.new()
	legend.mouse_filter = Control.MOUSE_FILTER_IGNORE
	legend.add_theme_constant_override("separation", 4)
	iv.add_child(legend)
	for f in 3:
		_icon_rect(legend, Icons.fire(f), INFO_ICON)
		_label(legend, 16).text = ">"
		_icon_rect(legend, Icons.agent(f), INFO_ICON)
		if f < 2:
			legend.add_child(VSeparator.new())
	legend.visible = false

	_build_hud_menu()
	_build_action_panel()

	# Radio messages: a cream speech bubble with a walkie-talkie, bottom left above the bar.
	log_panel = PanelContainer.new()
	var lsb := _menu_box(HUD_CREAM, 18, HUD_INK, 3, HUD_DEEP, 5)
	lsb.corner_radius_bottom_left = 4
	lsb.content_margin_left = 10
	lsb.content_margin_right = 16
	lsb.content_margin_top = 8
	lsb.content_margin_bottom = 8
	log_panel.add_theme_stylebox_override("panel", lsb)
	root.add_child(log_panel)
	# Anchored to the bottom-left above the toolbar, grows upward only as far as its text.
	_place(log_panel, 0, 1, 0, 1, 22, bar_top(), 560, bar_top())
	log_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	log_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE  # clicks go through to the map
	var lh := HBoxContainer.new()
	lh.add_theme_constant_override("separation", 10)
	lh.mouse_filter = Control.MOUSE_FILTER_IGNORE
	log_panel.add_child(lh)
	var radio := _icon_rect(lh, "radio", 40)
	radio.size_flags_vertical = Control.SIZE_SHRINK_END
	log_label = _label(lh, 17)
	log_label.add_theme_color_override("font_color", MENU_INK)
	log_label.custom_minimum_size = Vector2(460, 0)
	log_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	log_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	log_label.mouse_filter = Control.MOUSE_FILTER_IGNORE

	_build_menu()

	end_panel = ShiftDoneScript.new()
	root.add_child(end_panel)
	end_panel.setup(self, game)
	_build_fail()

	_build_guide()
	help_panel = HelpCardScript.new()
	root.add_child(help_panel)
	help_panel.setup(self, game)
	_place(help_panel, 0.5, 0.5, 0.5, 0.5, -570, -295, 570, 295)
	help_panel.visible = false
	_build_star_toast()
	skill_trees = SkillTreesScript.new()
	root.add_child(skill_trees)
	skill_trees.setup(self, game)
	looks = LooksScript.new()
	root.add_child(looks)
	looks.setup(self, game)
	unlock_card = UnlockCardScript.new()
	root.add_child(unlock_card)
	unlock_card.setup(self, game)
	_build_debug()
	show_menu()


# ---------------------------------------------------------------- main menu

## Main menu for players who may not read yet: a fire badge on top, three big round
## picture buttons (New, Play, Station) at the bottom, help and quit in the
## corners (no sound button: the menu is silent). The city keeps running behind it (main.start_demo).
func _build_menu() -> void:
	menu_panel = Control.new()
	menu_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu_panel.theme = _menu_theme()
	root.add_child(menu_panel)
	_place(menu_panel, 0, 0, 1, 1, 0, 0, 0, 0)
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
	_place(fade, 0, 0.5, 1, 1, 0, 0, 0, 0)

	# Badge and name.
	var top := VBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.alignment = BoxContainer.ALIGNMENT_BEGIN
	top.add_theme_constant_override("separation", -10)
	menu_panel.add_child(top)
	_place(top, 0.5, 0, 0.5, 0, -400, 28, 400, 28 + MENU_LOGO_H)
	menu_badge = top
	var badge := TextureRect.new()
	badge.texture = LOGO_HELMET
	badge.custom_minimum_size = Vector2(190, 190)
	badge.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	badge.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(badge)
	# Title: white BACKDRAFT with a red outline and a dark 3D edge, PROTOCOL on a red ribbon.
	var title := _label(top, 76)
	title.text = "BACKDRAFT"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", LOGO_FONT)
	title.add_theme_color_override("font_color", Color(1.0, 0.98, 0.95))
	title.add_theme_color_override("font_outline_color", MENU_RED)
	title.add_theme_color_override("font_shadow_color", Color(0.29, 0.03, 0.02))
	title.add_theme_constant_override("outline_size", 16)
	title.add_theme_constant_override("shadow_outline_size", 18)
	title.add_theme_constant_override("shadow_offset_x", 0)
	title.add_theme_constant_override("shadow_offset_y", 8)
	var ribbon := TextureRect.new()
	ribbon.texture = TITLE_RIBBON
	ribbon.custom_minimum_size = Vector2(240, 48)
	ribbon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	ribbon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ribbon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ribbon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(ribbon)
	var sub := Label.new()
	sub.text = "PROTOCOL"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var spaced := FontVariation.new()
	spaced.base_font = LOGO_FONT
	spaced.spacing_glyph = 6
	sub.add_theme_font_override("font", spaced)
	sub.add_theme_font_size_override("font_size", 25)
	sub.add_theme_color_override("font_color", Color(1.0, 0.82, 0.25))
	ribbon.add_child(sub)
	_place(sub, 0, 0, 1, 1, 0, 0, 0, -5)

	# The three big buttons.
	var nav := HBoxContainer.new()
	nav.alignment = BoxContainer.ALIGNMENT_CENTER
	nav.add_theme_constant_override("separation", 28)
	nav.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu_panel.add_child(nav)
	_place(nav, 0.5, 1, 0.5, 1, -400, -250, 400, -40)
	menu_nav = nav
	_round_button(nav, "new", "New", 112, Color(1.0, 0.54, 0.12), Color(0.72, 0.35, 0.03), _open_setup)
	_round_button(nav, "play", "Play", 150, MENU_RED, MENU_RED_DARK, play_quick)
	_round_button(nav, "station", "Station", 112, Color(0.18, 0.49, 0.88), Color(0.1, 0.31, 0.58), _open_station)

	# Top left: settings.
	var gear := _square_button(menu_panel, "gear", _open_settings)
	_place(gear, 0, 0, 0, 0, 40, 40, 108, 108)

	# Corners: help (left), quit (right).
	var help := _square_button(menu_panel, "help", toggle_help)
	_place(help, 0, 1, 0, 1, 40, -108, 108, -40)
	var quit := _square_button(menu_panel, "quit", func(): get_tree().quit())
	_place(quit, 1, 1, 1, 1, -108, -108, -40, -40)

	# Top right: the active save slot and its station; tap for the Saves card.
	menu_pill = Button.new()
	menu_pill.focus_mode = Control.FOCUS_NONE
	menu_pill.custom_minimum_size = Vector2(0, 60)
	menu_pill.add_theme_font_size_override("font_size", 18)
	for st in ["normal", "hover", "pressed"]:
		var pb := _menu_box(Color(1.0, 0.93, 0.8) if st == "hover" else Color.WHITE, 999, Color.WHITE, 0, MENU_SHADE, 2 if st == "pressed" else 4)
		pb.content_margin_left = 8
		pb.content_margin_right = 18
		menu_pill.add_theme_stylebox_override(st, pb)
	menu_pill.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	menu_pill.pressed.connect(_open_saves)
	menu_panel.add_child(menu_pill)
	_place(menu_pill, 1, 0, 1, 0, -40, 40, -40, 100)
	menu_pill.grow_horizontal = Control.GROW_DIRECTION_BEGIN

	_build_setup_panel()
	_build_station_panel()
	_build_saves_panel()
	_build_settings_panel()


## Theme for everything in the menu: rounded white buttons with dark text, a bold
## rounded font where the system has one.
func _menu_theme() -> Theme:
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
		var sb := _menu_box(bg, 16, MENU_RED if on else Color(0.9, 0.84, 0.75), 2,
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
	return th


## Rounded box with a hard drop shadow below it (a chunky, toy-like button or card).
func _menu_box(bg: Color, radius: int, border: Color, border_w: int, shade: Color, drop: int) -> StyleBoxFlat:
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
		b.add_theme_stylebox_override(st, _menu_box(c, d / 2, Color.WHITE, 6 if d > 130 else 5, shade, 3 if st == "pressed" else 8))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.pressed.connect(cb)
	v.add_child(b)
	var l := _label(v, 28 if d > 130 else 22)
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return b


## White rounded square with just a picture (corner buttons).
func _square_button(parent: Control, icon: String, cb: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(68, 68)
	b.focus_mode = Control.FOCUS_NONE
	b.icon = Icons.tex(icon, 36)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	for st in ["normal", "hover", "pressed"]:
		var c: Color = Color(1.0, 0.93, 0.8) if st == "hover" else Color.WHITE
		b.add_theme_stylebox_override(st, _menu_box(c, 20, Color.WHITE, 0, MENU_SHADE, 2 if st == "pressed" else 5))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


## Cream card in the middle of the screen with a title and a close button.
func _menu_card(title: String, icon: String, w: float, h: float) -> Array:
	var card := PanelContainer.new()
	var sb := _menu_box(MENU_CREAM, 24, MENU_RED, 4, MENU_RED_DARK, 8)
	sb.set_content_margin_all(20)
	card.add_theme_stylebox_override("panel", sb)
	menu_panel.add_child(card)
	_place(card, 0.5, 0.5, 0.5, 0.5, -w / 2, -h / 2, w / 2, h / 2)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	card.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	v.add_child(head)
	_icon_rect(head, icon, 48)
	var t := _label(head, 32)
	t.text = title
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var close := Button.new()
	close.icon = Icons.tex("close", 28)
	close.custom_minimum_size = Vector2(TOUCH_MIN, TOUCH_MIN)
	close.focus_mode = Control.FOCUS_NONE
	close.tooltip_text = "Close"
	close.pressed.connect(_close_cards)
	head.add_child(close)
	card.visible = false
	return [card, v]


## A row of picture choices (one pressed at a time).
func _choice_row(parent: Control, items: Array, selected: int, cb: Callable) -> void:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	parent.add_child(row)
	var group := ButtonGroup.new()
	for k in items.size():
		var b := Button.new()
		b.text = items[k][1]
		b.icon = Icons.tex(items[k][0], 40)
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = k == selected
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(118, 92)
		b.add_theme_font_size_override("font_size", 16)
		b.pressed.connect(cb.bind(k))
		row.add_child(b)


## New game: one card, three numbered sections from top to bottom, each saying what it
## belongs to: (1) the save slot the new fire station goes into, (2) the town, kept in
## that slot, (3) today's shift (time, mode, difficulty; Play uses them again), then Start.
## Nothing is saved until Start.
const MENU_MUTED := Color(0.42, 0.35, 0.28)
const MENU_LINE := Color(0.9, 0.85, 0.78)
const DISTRICT_NOTES := {"elm": "The first town", "maple": "Same every time", "random": "New streets"}
var setup_start_title: Label
var setup_start_sub: Label


func _build_setup_panel() -> void:
	var made := _menu_card("New game", "fire_normal", 1040, 610)
	setup_panel = made[0]
	setup_box = VBoxContainer.new()
	setup_box.add_theme_constant_override("separation", 12)
	(made[1] as VBoxContainer).add_child(setup_box)
	game.restore_picks()
	_fill_setup()


func _fill_setup() -> void:
	var v := setup_box
	for ch in v.get_children():
		v.remove_child(ch)
		ch.queue_free()
	var sv = game.saves
	var slot_col: Color = Icons.SLOT_COLORS[new_slot - 1]
	# 1 · the save slot
	var s1 := _setup_section(v, "1", "Where is your fire station saved?")
	_section_note(s1[0], "Your station, trucks and money live in this slot")
	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 12)
	(s1[1] as VBoxContainer).add_child(row1)
	for k in range(1, sv.SLOTS + 1):
		var info: Dictionary = sv.slot_info(k)
		var trucks := 0
		for kind in info.bays:
			if str(kind) != "":
				trucks += 1
		var made := _pick_button(row1, k == new_slot, Icons.SLOT_COLORS[k - 1], Vector2(0, 84))
		var b: Button = made[0]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_icon_rect(made[1], "slot_%d" % k, 52)
		var tv := VBoxContainer.new()
		tv.add_theme_constant_override("separation", -4)
		tv.alignment = BoxContainer.ALIGNMENT_CENTER
		tv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		(made[1] as HBoxContainer).add_child(tv)
		var l1 := _label(tv, 19)
		var l2 := _label(tv, 15)
		if info.used:
			l1.text = "$%s  ·  %d trucks" % [D.num(int(info.bank)), trucks]
			l2.text = "Used: starting here wipes it"
			l2.add_theme_color_override("font_color", Color(0.63, 0.2, 0.12))
		else:
			l1.text = "Empty"
			l2.text = "A brand-new station"
			l2.add_theme_color_override("font_color", MENU_MUTED)
		b.pressed.connect(func():
			new_slot = k
			_confirm_key = ""
			_fill_setup())
	# 2 · the town
	var s2 := _setup_section(v, "2", "Which town?")
	_section_chip(s2[0], slot_col, "Kept in slot %d" % new_slot)
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 12)
	(s2[1] as VBoxContainer).add_child(row2)
	district_buttons.clear()
	for d in Districts.LIST:
		var id: String = d.id
		var made := _pick_button(row2, id == game.district, MENU_RED, Vector2(0, 112))
		var b: Button = made[0]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var lock: int = game.station_mgr.district_lock(id)
		b.disabled = lock > 0
		b.set_meta("lock", lock)
		var pic := TextureRect.new()
		pic.texture = Districts.preview(Districts.layout(id, game.city_seed), 2)
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		(made[1] as HBoxContainer).add_child(pic)
		var tv := VBoxContainer.new()
		tv.add_theme_constant_override("separation", -4)
		tv.alignment = BoxContainer.ALIGNMENT_CENTER
		tv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		(made[1] as HBoxContainer).add_child(tv)
		_label(tv, 19).text = d.name
		var sub := _label(tv, 15)
		sub.text = DISTRICT_NOTES.get(id, "")
		sub.add_theme_color_override("font_color", MENU_MUTED)
		if lock > 0:
			# Locked: a padlock and the stars the big bar needs, the picture greyed out.
			pic.modulate = Color(1, 1, 1, 0.35)
			sub.text = ""
			var lr := HBoxContainer.new()
			lr.add_theme_constant_override("separation", 4)
			lr.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tv.add_child(lr)
			_icon_rect(lr, "lock", 26)
			_icon_rect(lr, "star", 24)
			var ln := _label(lr, 18)
			ln.text = str(lock)
			b.pressed.connect(func(): pass)
			district_buttons[id] = b
			continue
		if id == "random":
			var dice := _square_button(made[1], "dice", func():
				game.new_city_seed()
				game.set_district("random", false)
				_fill_setup())
			dice.tooltip_text = "New streets"
			dice.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		b.pressed.connect(func():
			game.set_district(id, false)
			_fill_setup())
		district_buttons[id] = b
	# 3 · today's shift, and Start
	var s3 := _setup_section(v, "3", "Today's shift")
	_section_note(s3[0], "Play uses these again next time")
	var row3 := HBoxContainer.new()
	row3.add_theme_constant_override("separation", 22)
	(s3[1] as VBoxContainer).add_child(row3)
	var tods: Array = []
	for k in D.TIME_OF_DAY.size():
		tods.append([["sun", "sunset", "moon", "day_night"][mini(k, 3)], D.TIME_OF_DAY[k].name])
	_icon_group(row3, "When", tods, game.time_of_day, func(k: int): game.set_time_of_day(k, false))
	_icon_group(row3, "Until", [["mission", "Mission: a set number of alarms"], ["endless", "Endless: until too much burns"]],
		1 if game.endless else 0, func(k: int): game.set_endless(k == 1, false))
	var diffs: Array = []
	for k in D.DIFFICULTY.size():
		diffs.append(["diff_%d" % mini(k + 1, 3), D.DIFFICULTY[k].name])
	_icon_group(row3, "How many fires", diffs, game.difficulty, func(k: int): game.set_difficulty(k, false))
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row3.add_child(gap)
	setup_start = Button.new()
	setup_start.custom_minimum_size = Vector2(250, 82)
	setup_start.focus_mode = Control.FOCUS_NONE
	setup_start.size_flags_vertical = Control.SIZE_SHRINK_END
	for st in ["normal", "hover", "pressed"]:
		var c: Color = MENU_RED.lightened(0.1) if st == "hover" else MENU_RED
		setup_start.add_theme_stylebox_override(st, _menu_box(c, 999, Color.WHITE, 4, MENU_RED_DARK, 3 if st == "pressed" else 7))
	setup_start.pressed.connect(_press_start)
	row3.add_child(setup_start)
	var sh := HBoxContainer.new()
	sh.alignment = BoxContainer.ALIGNMENT_CENTER
	sh.add_theme_constant_override("separation", 12)
	sh.mouse_filter = Control.MOUSE_FILTER_IGNORE
	setup_start.add_child(sh)
	sh.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var sic := _icon_rect(sh, "play", 36)
	sic.name = "StartIcon"
	var sv2 := VBoxContainer.new()
	sv2.alignment = BoxContainer.ALIGNMENT_CENTER
	sv2.add_theme_constant_override("separation", -8)
	sv2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sh.add_child(sv2)
	setup_start_title = _label(sv2, 30)
	setup_start_sub = _label(sv2, 15)
	for l in [setup_start_title, setup_start_sub]:
		l.add_theme_color_override("font_color", Color.WHITE)
	_refresh_setup_start()


## A white rounded section: [header row, body]. Header: number dot and title.
func _setup_section(parent: Control, num: String, title: String) -> Array:
	var box := PanelContainer.new()
	var sb := _menu_box(Color.WHITE, 18, Color.WHITE, 0, Color(0, 0, 0, 0), 0)
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 10
	sb.content_margin_bottom = 12
	box.add_theme_stylebox_override("panel", sb)
	parent.add_child(box)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	box.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	v.add_child(head)
	var dot := PanelContainer.new()
	dot.custom_minimum_size = Vector2(36, 36)
	dot.add_theme_stylebox_override("panel", _menu_box(MENU_INK, 999, MENU_INK, 0, Color(0, 0, 0, 0), 0))
	head.add_child(dot)
	var dl := _label(dot, 20)
	dl.text = num
	dl.add_theme_color_override("font_color", Color.WHITE)
	dl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label(head, 23).text = title
	return [head, v]


func _section_note(head: Control, text: String) -> void:
	var l := _label(head, 16)
	l.text = text
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.add_theme_color_override("font_color", MENU_MUTED)


## A tinted pill on the right of a section header: a coloured dot and a short text.
func _section_chip(head: Control, col: Color, text: String) -> void:
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(gap)
	var chip := PanelContainer.new()
	var sb := _menu_box(col.lerp(Color.WHITE, 0.86), 999, col, 0, Color(0, 0, 0, 0), 0)
	sb.content_margin_left = 8
	sb.content_margin_right = 14
	chip.add_theme_stylebox_override("panel", sb)
	head.add_child(chip)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	chip.add_child(h)
	var dot := Panel.new()
	dot.custom_minimum_size = Vector2(18, 18)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dot.add_theme_stylebox_override("panel", _menu_box(col, 999, col, 0, Color(0, 0, 0, 0), 0))
	h.add_child(dot)
	var l := _label(h, 16)
	l.text = text
	l.add_theme_color_override("font_color", col.darkened(0.35))


## A big toggle tile with its own content row; picked: tinted and a thick border in `col`.
## Returns [button, content HBox].
func _pick_button(parent: Control, picked: bool, col: Color, min_size: Vector2) -> Array:
	var b := Button.new()
	b.toggle_mode = true
	b.button_pressed = picked
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = min_size
	var off := _menu_box(Color.WHITE, 16, MENU_LINE, 2, Color(0, 0, 0, 0), 0)
	var hov := _menu_box(Color(1.0, 0.97, 0.92), 16, MENU_LINE, 2, Color(0, 0, 0, 0), 0)
	var on := _menu_box(col.lerp(Color.WHITE, 0.88), 16, col, 5, Color(0, 0, 0, 0), 0)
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


## A small caption over a row of picture-only buttons, one pressed at a time (red).
func _icon_group(parent: Control, caption: String, items: Array, selected: int, cb: Callable) -> void:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	parent.add_child(v)
	var cap := _label(v, 15)
	cap.text = caption
	cap.add_theme_color_override("font_color", MENU_MUTED)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	v.add_child(row)
	var group := ButtonGroup.new()
	for k in items.size():
		var b := Button.new()
		b.icon = Icons.tex(items[k][0], 38)
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.tooltip_text = items[k][1]
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = k == selected
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(64, 64)
		b.add_theme_stylebox_override("normal", _menu_box(Color.WHITE, 14, MENU_LINE, 2, Color(0, 0, 0, 0), 0))
		b.add_theme_stylebox_override("hover", _menu_box(Color(1.0, 0.97, 0.92), 14, MENU_LINE, 2, Color(0, 0, 0, 0), 0))
		b.add_theme_stylebox_override("pressed", _menu_box(MENU_RED, 14, MENU_RED, 0, Color(0, 0, 0, 0), 0))
		b.add_theme_stylebox_override("hover_pressed", _menu_box(MENU_RED.lightened(0.1), 14, MENU_RED, 0, Color(0, 0, 0, 0), 0))
		b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		b.pressed.connect(cb.bind(k))
		row.add_child(b)


## Station: the bays, buying and selling between shifts.
func _build_station_panel() -> void:
	var made := _menu_card("Fire station", "station", 560, 640)
	station_panel = made[0]
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	(made[1] as VBoxContainer).add_child(sc)
	# Skill trees: a big button at the top, with the stars there are to spend.
	station_trees_button = _pill_button(made[1], "tree", "Skill trees", Color(0.93, 0.6, 0.12), Color(0.55, 0.32, 0.0), 0,
		func(): skill_trees.open())
	station_trees_button.add_theme_font_size_override("font_size", 30)
	station_trees_button.custom_minimum_size.y = 72
	(made[1] as VBoxContainer).move_child(station_trees_button, 1)
	station_box = VBoxContainer.new()
	station_box.add_theme_constant_override("separation", 8)
	station_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(station_box)


## Saves: three slot cards side by side.
func _build_saves_panel() -> void:
	var made := _menu_card("Saves", "saves", 980, 560)
	saves_panel = made[0]
	saves_row = HBoxContainer.new()
	saves_row.alignment = BoxContainer.ALIGNMENT_CENTER
	saves_row.add_theme_constant_override("separation", 18)
	saves_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	(made[1] as VBoxContainer).add_child(saves_row)


func _open_saves() -> void:
	_close_cards()
	_saves_sig = ""
	saves_panel.visible = true
	_card_shown(true)
	_refresh_saves()


## One card per slot: number badge, vehicles, money, best score, when last played;
## Play and Delete (tap twice) on a used slot, New on an empty one.
func _refresh_saves() -> void:
	if saves_panel == null or not saves_panel.visible:
		return
	var sv = game.saves
	var sig := "%d|%s" % [sv.active, _confirm_sig()]
	for k in range(1, sv.SLOTS + 1):
		sig += "|" + str(sv.slot_info(k))
	if sig == _saves_sig:
		return
	_saves_sig = sig
	for ch in saves_row.get_children():
		ch.queue_free()
	for k in range(1, sv.SLOTS + 1):
		var info: Dictionary = sv.slot_info(k)
		var on: bool = k == sv.active
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(290, 400)
		var cs := _menu_box(Color.WHITE, 20, Icons.SLOT_COLORS[k - 1] if on else Color(0.9, 0.84, 0.75), 5 if on else 2, MENU_SHADE, 5)
		cs.set_content_margin_all(14)
		card.add_theme_stylebox_override("panel", cs)
		saves_row.add_child(card)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 10)
		card.add_child(v)
		var badge := _icon_rect(v, "slot_%d" % k, 72)
		badge.custom_minimum_size = Vector2(72, 72)
		if not info.used:
			var nb := Button.new()
			nb.text = "New"
			nb.icon = Icons.tex("build", 64)
			nb.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			nb.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
			nb.custom_minimum_size = Vector2(0, 200)
			nb.size_flags_vertical = Control.SIZE_EXPAND_FILL
			nb.add_theme_font_size_override("font_size", 24)
			nb.focus_mode = Control.FOCUS_NONE
			nb.pressed.connect(func(): _open_setup(k))
			v.add_child(nb)
			continue
		var vr := HFlowContainer.new()
		vr.add_theme_constant_override("h_separation", 4)
		v.add_child(vr)
		for kind in info.bays:
			if str(kind) != "":
				_icon_rect(vr, str(kind), 40)
		_label(v, 24).text = "$%s" % D.num(int(info.bank))
		var tr := HBoxContainer.new()
		tr.add_theme_constant_override("separation", 6)
		v.add_child(tr)
		_icon_rect(tr, "trophy", 32)
		_label(tr, 20).text = D.num(int(info.best))
		var when := _label(v, 15)
		when.text = game.saves.when_text(int(info.last_played))
		when.add_theme_color_override("font_color", Color(0.45, 0.38, 0.32))
		var sp := Control.new()
		sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
		v.add_child(sp)
		var bh := HBoxContainer.new()
		bh.add_theme_constant_override("separation", 8)
		v.add_child(bh)
		var play := Button.new()
		play.text = " Play"
		play.icon = Icons.tex("play", 32)
		play.custom_minimum_size = Vector2(0, 64)
		play.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		play.focus_mode = Control.FOCUS_NONE
		play.add_theme_font_size_override("font_size", 24)
		play.add_theme_color_override("font_color", Color.WHITE)
		play.add_theme_color_override("font_hover_color", Color.WHITE)
		for st in ["normal", "hover", "pressed"]:
			play.add_theme_stylebox_override(st, _menu_box(MENU_RED.lightened(0.1) if st == "hover" else MENU_RED, 16, MENU_RED, 0, MENU_RED_DARK, 2 if st == "pressed" else 5))
		play.pressed.connect(func():
			game.use_slot(k)
			play_quick())
		bh.add_child(play)
		var del := Button.new()
		del.icon = Icons.tex("trash", 32)
		del.custom_minimum_size = Vector2(64, 64)
		del.focus_mode = Control.FOCUS_NONE
		del.tooltip_text = "Delete"
		var key := "del%d" % k
		if _confirm_pending(key):
			del.text = "Sure?"
			del.modulate = Color(1.0, 0.75, 0.4)
		del.pressed.connect(func():
			if _confirm_pending(key):
				_confirm_key = ""
				game.delete_slot(k)
				if k == game.saves.active:
					_restart_menu_city()
			else:
				_confirm_key = key
				_confirm_ms = Time.get_ticks_msec()
			_saves_sig = ""
			_refresh_saves())
		bh.add_child(del)


## Settings: for this device, the same in every save. Three columns (Sound, Screen,
## Helpers), each row with a name and one line saying what it does; a note at the
## bottom points to New game for the picks that belong to a save.
var settings_switches: Dictionary = {}  # setting key -> its switch Button


func _build_settings_panel() -> void:
	var made := _menu_card("Settings", "gear", 1180, 600)
	settings_panel = made[0]
	var v: VBoxContainer = made[1]
	var head: HBoxContainer = v.get_child(0)
	var note := _label(head, 16)
	note.text = "For this device, the same in all three saves"
	note.add_theme_color_override("font_color", MENU_MUTED)
	head.move_child(note, 2)
	var st = game.settings
	# The logo: 7 taps switch the debug modal on or off (for exported games and tablets).
	var logo: TextureRect = head.get_child(0)
	logo.mouse_filter = Control.MOUSE_FILTER_STOP
	logo.gui_input.connect(_on_settings_logo)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 16)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(cols)
	# Sound
	var snd := _settings_column(cols, "sound", "Sound")
	for row in [["vol_all", "Everything", "How loud the whole game is"],
			["vol_fx", "Trucks and fire", "Sirens, engines, water, crackling"],
			["vol_music", "Music", "Soft in the menu, softer in a shift"]]:
		_setting_text(snd, row[1], row[2])
		_volume_slider(snd, "", row[0])
	# Screen
	var scr := _settings_column(cols, "picture", "Screen")
	_setting_text(scr, "Look", "Prettier needs a faster computer")
	var looks: Array = []
	for k in st.QUALITY.size():
		looks.append(["quality_%d" % k, ["Fastest", "Fast", "Normal", "Pretty"][k], 15])
	_tile_row(scr, looks, int(st.get_value("quality")), func(k: int): st.set_value("quality", k))
	_setting_text(scr, "Button size", "Bigger is easier on a tablet")
	_tile_row(scr, [["", "Aa", 18], ["", "Aa", 26], ["", "Aa", 34]], int(st.get_value("ui_size")),
		func(k: int): st.set_value("ui_size", k))
	_switch_row(scr, "fullscreen", "Full screen", "Hide the window edges")
	# Helpers
	var hlp := _settings_column(cols, "hand", "Helpers")
	_switch_row(hlp, "arrows", "Arrows to fires", "Point to fires off screen")
	_switch_row(hlp, "labels", "Names on the map", "Numbers over houses and trucks")
	_switch_row(hlp, "read_aloud", "Read out loud", "Say the radio messages")
	# Where the other picks live.
	var foot := PanelContainer.new()
	var fs := _menu_box(Color(0.92, 0.95, 1.0), 14, Color.WHITE, 0, Color(0, 0, 0, 0), 0)
	fs.content_margin_left = 14
	fs.content_margin_right = 14
	fs.content_margin_top = 6
	fs.content_margin_bottom = 6
	foot.add_theme_stylebox_override("panel", fs)
	v.add_child(foot)
	var fh := HBoxContainer.new()
	fh.add_theme_constant_override("separation", 10)
	foot.add_child(fh)
	_icon_rect(fh, "help", 26)
	var fl := _label(fh, 16)
	fl.text = "Town, day or night and how hard are picked on New game: they belong to one save."
	fl.add_theme_color_override("font_color", Color(0.11, 0.31, 0.58))


func _settings_column(parent: Control, icon: String, title: String) -> VBoxContainer:
	var box := PanelContainer.new()
	var sb := _menu_box(Color.WHITE, 18, Color.WHITE, 0, Color(0, 0, 0, 0), 0)
	sb.set_content_margin_all(16)
	box.add_theme_stylebox_override("panel", sb)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(box)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	box.add_child(v)
	_section_head(v, icon, title)
	return v


## A setting's name and one line on what it does.
func _setting_text(parent: Control, title: String, note: String) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", -6)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(v)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 4)
	v.add_child(gap)
	_label(v, 18).text = title
	var n := _label(v, 14)
	n.text = note
	n.add_theme_color_override("font_color", MENU_MUTED)
	return v


## A row of equal tiles (picture and/or text), one picked at a time.
func _tile_row(parent: Control, items: Array, selected: int, cb: Callable) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	var group := ButtonGroup.new()
	for k in items.size():
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = k == selected
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, 68)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.text = items[k][1]
		b.add_theme_font_size_override("font_size", items[k][2])
		if items[k][0] != "":
			b.icon = Icons.tex(items[k][0], 34)
			b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
			b.custom_minimum_size = Vector2(0, 80)
		b.add_theme_stylebox_override("normal", _menu_box(Color.WHITE, 14, MENU_LINE, 2, Color(0, 0, 0, 0), 0))
		b.add_theme_stylebox_override("hover", _menu_box(Color(1.0, 0.97, 0.92), 14, MENU_LINE, 2, Color(0, 0, 0, 0), 0))
		var on := _menu_box(MENU_RED.lerp(Color.WHITE, 0.88), 14, MENU_RED, 4, Color(0, 0, 0, 0), 0)
		b.add_theme_stylebox_override("pressed", on)
		b.add_theme_stylebox_override("hover_pressed", on)
		b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		for c in ["font_pressed_color", "font_hover_pressed_color"]:
			b.add_theme_color_override(c, MENU_INK)
		b.pressed.connect(cb.bind(k))
		row.add_child(b)


## Name, what it does, and an on/off switch on the right.
func _switch_row(parent: Control, key: String, title: String, note: String) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	parent.add_child(h)
	_setting_text(h, title, note)
	var sw := Button.new()
	sw.toggle_mode = true
	sw.focus_mode = Control.FOCUS_NONE
	sw.custom_minimum_size = Vector2(88, 52)
	sw.size_flags_vertical = Control.SIZE_SHRINK_END
	sw.tooltip_text = title
	sw.add_theme_stylebox_override("normal", _menu_box(Color(0.88, 0.83, 0.75), 999, Color.WHITE, 0, Color(0, 0, 0, 0), 0))
	sw.add_theme_stylebox_override("hover", _menu_box(Color(0.85, 0.8, 0.72), 999, Color.WHITE, 0, Color(0, 0, 0, 0), 0))
	var green := _menu_box(Color(0.18, 0.64, 0.29), 999, Color.WHITE, 0, Color(0, 0, 0, 0), 0)
	sw.add_theme_stylebox_override("pressed", green)
	sw.add_theme_stylebox_override("hover_pressed", green)
	sw.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var knob := Panel.new()
	knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	knob.add_theme_stylebox_override("panel", _menu_box(Color.WHITE, 999, Color.WHITE, 0, Color(0, 0, 0, 0.2), 2))
	sw.add_child(knob)
	var place := func(on: bool):
		knob.position = Vector2(42 if on else 6, 6)
		knob.size = Vector2(40, 40)
	sw.toggled.connect(func(on: bool):
		place.call(on)
		game.settings.set_value(key, on))
	sw.button_pressed = bool(game.settings.get_value(key))
	place.call(sw.button_pressed)
	h.add_child(sw)
	settings_switches[key] = sw


func _section_head(parent: Control, icon: String, text: String) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	parent.add_child(h)
	_icon_rect(h, icon, 36)
	_label(h, 22).text = text


## A big touch slider (0..1) with a picture of what it sets.
func _volume_slider(parent: Control, icon: String, key: String) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	parent.add_child(h)
	if icon != "":
		var ic := _icon_rect(h, icon, 48)
		ic.custom_minimum_size = Vector2(56, 56)
	var sl := HSlider.new()
	sl.min_value = 0.0
	sl.max_value = 1.0
	sl.step = 0.05
	sl.value = float(game.settings.get_value(key))
	sl.focus_mode = Control.FOCUS_NONE
	sl.custom_minimum_size = Vector2(0, 56)
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sl.add_theme_icon_override("grabber", Icons.tex("knob", 44))
	sl.add_theme_icon_override("grabber_highlight", Icons.tex("knob", 48))
	var track := _menu_box(Color(0.88, 0.82, 0.74), 999, Color.WHITE, 0, Color(0, 0, 0, 0), 0)
	track.content_margin_top = 8
	track.content_margin_bottom = 8
	sl.add_theme_stylebox_override("slider", track)
	var fill := _menu_box(MENU_RED, 999, Color.WHITE, 0, Color(0, 0, 0, 0), 0)
	fill.content_margin_top = 8
	fill.content_margin_bottom = 8
	sl.add_theme_stylebox_override("grabber_area", fill)
	sl.add_theme_stylebox_override("grabber_area_highlight", fill)
	sl.value_changed.connect(func(v: float): game.settings.set_value(key, v))
	h.add_child(sl)
	settings_sliders[key] = sl


func _open_settings() -> void:
	_close_cards()
	settings_panel.visible = true
	_card_shown(true)


## The menu city shows the active slot's station.
func _restart_menu_city() -> void:
	if game.demo:
		game.start_demo()


## New card, for a new career in slot `slot` (default: the first free one, else the active).
func _open_setup(slot := 0) -> void:
	_close_cards()
	if slot <= 0:
		slot = game.saves.active
		for k in range(game.saves.SLOTS, 0, -1):
			if not game.saves.slot_used(k):
				slot = k
	new_slot = slot
	_confirm_key = ""
	game.new_city_seed()  # a fresh random city each time
	game.restore_picks()
	_fill_setup()
	setup_panel.visible = true
	_card_shown(true)


## Start: straight away into a free slot; a used one is replaced only on a second tap.
func _press_start() -> void:
	var key := "replace%d" % new_slot
	if game.saves.slot_used(new_slot) and not _confirm_pending(key):
		_confirm_key = key
		_confirm_ms = Time.get_ticks_msec()
		_refresh_setup_start()
		return
	_confirm_key = ""
	game.new_game(new_slot)


func _refresh_setup_start() -> void:
	if setup_start == null or setup_start_title == null:
		return
	var ic := setup_start.find_child("StartIcon", true, false) as TextureRect
	if _confirm_pending("replace%d" % new_slot):
		setup_start_title.text = "Replace?"
		setup_start_sub.text = "slot %d starts over" % new_slot
		if ic:
			ic.texture = Icons.tex("trash", 36)
	else:
		setup_start_title.text = "Start"
		setup_start_sub.text = "in slot %d" % new_slot
		if ic:
			ic.texture = Icons.tex("play", 36)


func _open_station() -> void:
	_close_cards()
	_station_sig = ""
	_station_open_sig = "%d|%s" % [game.bank, ",".join(game.station_vehicles)]
	station_panel.visible = true
	_card_shown(true)
	_refresh_station_panel()


## Close the cards; if the station changed, the city behind the menu restarts with it.
func _close_cards() -> void:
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
	if settings_panel:
		settings_panel.visible = false
	help_panel.visible = false
	_card_shown(false)


## While a card is open the badge and the big buttons step aside.
func _card_shown(v: bool) -> void:
	if menu_badge:
		menu_badge.visible = not v
		menu_nav.visible = not v


## Play: straight into a shift with the last settings.
func play_quick() -> void:
	game.start_mission(game.load_difficulty(), -1)


## Badge bob and the station summary.
func _refresh_menu() -> void:
	var t := Time.get_ticks_msec() / 1000.0
	menu_badge.offset_top = 28 + sin(t * 2.1) * 6.0
	menu_badge.offset_bottom = menu_badge.offset_top + MENU_LOGO_H
	menu_pill.icon = Icons.tex("slot_%d" % game.saves.active, 44)
	menu_pill.text = "  $%s  ·  %d bays" % [D.num(game.bank), game.station_mgr.bays_built()]
	_refresh_saves()


## Bottom offset for panels that sit on top of the job bar (higher when the bar grew by
## a mobile safe-area inset).
func bar_top() -> float:
	return -BAR_H - 14 - (job_bar.extra_bottom if job_bar != null else 0.0)


## The job bar changed height: move the panels resting on it.
func bar_moved() -> void:
	for p in [log_panel, action_panel, shop_panel]:
		if p != null:
			p.offset_top = bar_top()
			p.offset_bottom = bar_top()


func _place(c: Control, al: float, at: float, ar: float, ab: float, ol: float, ot: float, orr: float, ob: float) -> void:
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


func _icon_rect(parent: Control, name: String, size: int) -> TextureRect:
	var t := TextureRect.new()
	t.texture = Icons.tex(name, size)
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	parent.add_child(t)
	return t


## Picture on a button: above the text (`top`) or left of it.
func _set_icon(b: Button, tex: Texture2D, top := false) -> void:
	b.icon = tex
	b.expand_icon = false
	if top:
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP


func _label(parent: Control, size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	parent.add_child(l)
	return l


func _set_game_ui(v: bool) -> void:
	toolbar.visible = v
	shop_panel.visible = false
	job_bar.dirty()
	info_panel.visible = v
	log_panel.visible = v
	controls.visible = v
	top_bar.visible = v
	hud_menu.visible = false
	action_panel.visible = false
	_action_sig = ""


## Top bar (A2 look): pause, then a navy chip strip with a gold rim (money, clock,
## people saved, fires), then slow and fast; the shift's alarm count on a red tag below.
func _build_top_bar() -> void:
	top_bar = PanelContainer.new()
	top_bar.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(top_bar)
	_place(top_bar, 0.5, 0, 0.5, 0, 0, 12, 0, 12)
	top_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_bar.add_child(v)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(row)
	pause_button = _hud_round(row, "pause", 62, MENU_RED, Callable(game, "toggle_pause"), "Pause [P]")
	var chips := PanelContainer.new()
	var csb := _menu_box(HUD_NAVY, 20, HUD_GOLD, 3, HUD_DEEP, 6)
	csb.content_margin_left = 4
	csb.content_margin_right = 4
	csb.content_margin_top = 2
	csb.content_margin_bottom = 2
	chips.add_theme_stylebox_override("panel", csb)
	chips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(chips)
	var ch := HBoxContainer.new()
	ch.add_theme_constant_override("separation", 0)
	ch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chips.add_child(ch)
	money_label = _hud_chip(ch, "coin", HUD_GOLD, false)[1]
	var clk: Array = _hud_chip(ch, "moon", Color.WHITE, false)
	clock_icon = clk[0]
	clock_label = clk[1]
	saved_label = _hud_chip(ch, "person", Color(0.62, 0.94, 0.6), false)[1]
	fires_label = _hud_chip(ch, "fire_normal", Color(1.0, 0.7, 0.35), true)[1]
	slow_button = _hud_round(row, "slow", 52, HUD_NAVY_LIGHT, Callable(game, "toggle_slowmo"), "Slow [Space]")
	ff_button = _hud_round(row, "fast", 52, HUD_NAVY_LIGHT, Callable(game, "toggle_fast_forward"), "Fast [F]")
	var tag := PanelContainer.new()
	var tsb := _menu_box(MENU_RED, 999, HUD_INK, 3, Color(0.29, 0.03, 0.02), 4)
	tsb.content_margin_left = 18
	tsb.content_margin_right = 18
	tag.add_theme_stylebox_override("panel", tsb)
	tag.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(tag)
	alarm_label = _hud_label(tag, 19, HUD_GOLD)


## One chip of the top bar: a picture and a number, a thin gold line after it.
func _hud_chip(parent: Control, icon: String, col: Color, last: bool) -> Array:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 12)
	m.add_theme_constant_override("margin_right", 14)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(m)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_child(h)
	var ic := _icon_rect(h, icon, 30)
	ic.custom_minimum_size = Vector2(30, 46)
	var l := _hud_label(h, 28, col)
	l.custom_minimum_size.x = 24
	if not last:
		var line := ColorRect.new()
		line.color = Color(HUD_GOLD.r, HUD_GOLD.g, HUD_GOLD.b, 0.3)
		line.custom_minimum_size = Vector2(2, 0)
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		parent.add_child(line)
	return [ic, l]


## A label in the title font (Lilita One).
func _hud_label(parent: Control, size: int, col: Color) -> Label:
	var l := _label(parent, size)
	l.add_theme_font_override("font", LOGO_FONT)
	l.add_theme_color_override("font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Round in-game button: a picture on a coloured disc with a dark rim and a drop shadow.
## A gold rim marks it as on (_hud_ring).
func _hud_round(parent: Control, icon: String, d: int, col: Color, cb: Callable, tip := "") -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(d, d)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.focus_mode = Control.FOCUS_NONE
	b.icon = Icons.tex(icon, int(d * 0.52))
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.tooltip_text = tip if tip != "" else icon.capitalize()
	b.set_meta("col", col)
	_hud_round_styles(b, false)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _hud_round_styles(b: Button, on: bool) -> void:
	var col: Color = b.get_meta("col")
	var d := int(b.custom_minimum_size.x)
	for st in ["normal", "hover", "pressed", "hover_pressed"]:
		var c: Color = col.lightened(0.12) if st == "hover" else (col.darkened(0.1) if st.begins_with("pressed") or st == "hover_pressed" else col)
		b.add_theme_stylebox_override(st, _menu_box(c, d / 2, HUD_GOLD if on else HUD_INK, 5 if on else 3, HUD_DEEP, 2 if st == "pressed" else 4))


## Gold rim on (pause, slow or fast is active); only restyles when it changes.
func _hud_ring(b: Button, on: bool) -> void:
	if b.get_meta("on", false) == on:
		return
	b.set_meta("on", on)
	_hud_round_styles(b, on)


func _refresh_top() -> void:
	money_label.text = "$%s" % D.num(int(game.money))
	clock_label.text = game.clock_text()
	var hr: float = fmod(game.clock_hour(), 24.0)
	var sky := "moon" if hr < 6.5 or hr >= 20.5 else ("sunset" if hr >= 18.0 else "sun")
	if clock_icon.get_meta("sky", "") != sky:
		clock_icon.set_meta("sky", sky)
		clock_icon.texture = Icons.tex(sky, 30)
	saved_label.text = str(game.victims_saved)
	fires_label.text = str(game.grid.burning_count())
	var alarms := ("ENDLESS  ·  ALARM %d" % game.alarms_run) if game.endless else ("ALARMS LEFT  %d" % game.schedule.size())
	if game.alarm_waiting:
		alarms += "  ·  PUT A FIRE OUT FIRST"
	alarm_label.text = alarms
	var paused: bool = game.paused
	if not pause_button.has_meta("paused") or pause_button.get_meta("paused") != paused:
		pause_button.set_meta("paused", paused)
		pause_button.icon = Icons.tex("play" if paused else "pause", 32)
	_hud_ring(pause_button, paused)
	_hud_ring(slow_button, game.manual_slow)
	_hud_ring(ff_button, game.fast_forward)


## Top left: one menu button. Its sheet holds what the old left column did (radio log,
## info, help, sound) plus End shift; zoom and turn are finger gestures (pinch, twist),
## shown as a reminder at the bottom of the sheet.
func _build_hud_menu() -> void:
	controls = Control.new()
	controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(controls)
	_place(controls, 0, 0, 0, 0, 0, 0, 0, 0)
	menu_button = _hud_round(controls, "menu", 66, HUD_GOLD, _toggle_hud_menu, "Menu")
	menu_button.position = Vector2(18, 14)
	hud_menu = PanelContainer.new()
	var sb := _menu_box(HUD_NAVY, 22, HUD_GOLD, 3, HUD_DEEP, 6)
	sb.set_content_margin_all(12)
	hud_menu.add_theme_stylebox_override("panel", sb)
	hud_menu.custom_minimum_size = Vector2(270, 0)
	hud_menu.position = Vector2(18, 96)
	controls.add_child(hud_menu)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	hud_menu.add_child(v)
	_hud_menu_row(v, "radio", "Radio log", toggle_log)
	_hud_menu_row(v, "info", "Info", toggle_info)
	_hud_menu_row(v, "help", "Help", toggle_help)
	mute_button = _hud_menu_row(v, "sound", "Sound", Callable(game, "toggle_mute"))
	var line := ColorRect.new()
	line.color = Color(HUD_GOLD.r, HUD_GOLD.g, HUD_GOLD.b, 0.4)
	line.custom_minimum_size = Vector2(0, 2)
	v.add_child(line)
	end_shift_button = _hud_menu_row(v, "home", "End shift", Callable(game, "end_shift"), Color(0.77, 0.12, 0.09, 0.45))
	var hint := HBoxContainer.new()
	hint.add_theme_constant_override("separation", 10)
	v.add_child(hint)
	_icon_rect(hint, "hand", 40).custom_minimum_size = Vector2(44, 44)
	var hl := _label(hint, 15)
	hl.add_theme_color_override("font_color", Color(0.85, 0.83, 0.78))
	hl.text = "Pinch: zoom\nTwist two fingers: turn"
	hud_menu.visible = false


func _hud_menu_row(parent: Control, icon: String, text: String, cb: Callable, bg := Color(1, 1, 1, 0.08)) -> Button:
	var b := Button.new()
	b.text = text
	b.icon = Icons.tex(icon, 36)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, TOUCH_MIN)
	b.add_theme_font_size_override("font_size", 20)
	b.add_theme_constant_override("h_separation", 12)
	for st in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(st, Color.WHITE)
	for st in ["normal", "hover", "pressed"]:
		var c: Color = bg if st == "normal" else Color(bg.r, bg.g, bg.b, bg.a + 0.12)
		var rsb := _menu_box(c, 14, c, 0, Color(0, 0, 0, 0), 0)
		rsb.set_content_margin_all(6)
		b.add_theme_stylebox_override(st, rsb)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.pressed.connect(func():
		hud_menu.visible = false
		cb.call())
	parent.add_child(b)
	return b


func _toggle_hud_menu() -> void:
	hud_menu.visible = not hud_menu.visible


## Bottom right, above the job bar: what the selected unit can do, as round picture
## buttons (agent, crew type, back to the station, let go), the same as keys C, T, R, Esc.
## The one that is on wears a gold rim.
func _build_action_panel() -> void:
	action_panel = PanelContainer.new()
	var sb := _menu_box(HUD_NAVY, 24, HUD_GOLD, 3, HUD_DEEP, 6)
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 10
	sb.content_margin_bottom = 12
	action_panel.add_theme_stylebox_override("panel", sb)
	root.add_child(action_panel)
	_place(action_panel, 1, 1, 1, 1, -16, bar_top(), -16, bar_top())
	action_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	action_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	action_panel.add_child(v)
	action_title = _hud_label(v, 22, Color.WHITE)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	v.add_child(h)
	var agents := HBoxContainer.new()
	agents.add_theme_constant_override("separation", 10)
	h.add_child(agents)
	var agent_bg := [Color(0.6, 0.83, 1.0), Color(0.82, 0.95, 0.76), Color(0.9, 0.92, 0.96)]
	for a in D.AGENT_NAMES.size():
		var b := _hud_round(agents, Icons.agent(a), 64, agent_bg[a], Callable(game.station_mgr, "set_selected_agent").bind(a), D.AGENT_NAMES[a])
		agent_buttons.append(b)
	var roles := HBoxContainer.new()
	roles.add_theme_constant_override("separation", 10)
	h.add_child(roles)
	for r in ["rescue", "attack"]:
		var b := _hud_round(roles, r, 64, Color(1.0, 0.93, 0.8), Callable(game.station_mgr, "set_selected_role").bind(r), r.capitalize() + " [T]")
		role_buttons.append(b)
	var line := ColorRect.new()
	line.color = Color(HUD_GOLD.r, HUD_GOLD.g, HUD_GOLD.b, 0.4)
	line.custom_minimum_size = Vector2(2, 0)
	h.add_child(line)
	_hud_round(h, "home", 60, MENU_RED, Callable(game, "return_selected"), "To station [R]")
	_hud_round(h, "let_go", 52, HUD_NAVY_LIGHT, Callable(game, "deselect"), "Let go [Esc]")
	action_panel.visible = false


## Show the action panel for the current selection (restyled only when it changes).
func _refresh_actions() -> void:
	var act: Dictionary = game.station_mgr.selection_actions()
	var sel = game.selected if game.selected and is_instance_valid(game.selected) else null
	var sig := "%s|%d|%s|%d|%s" % [act.kind, act.agent, act.role, sel.get_instance_id() if sel else 0, shop_panel.visible]
	if sig == _action_sig:
		return
	_action_sig = sig
	action_panel.visible = sel != null and not shop_panel.visible  # the shop opens in the same corner
	if sel == null:
		return
	action_title.text = sel.display_name().get_slice(" (", 0)
	# A carrier's rescue crew carries no hose: agents only for its attack crew.
	var show_agents: bool = act.kind == "engine" or (act.kind == "carrier" and act.role == "attack")
	agent_buttons[0].get_parent().visible = show_agents
	for a in agent_buttons.size():
		_hud_ring(agent_buttons[a], a == int(act.agent))
		agent_buttons[a].tooltip_text = D.AGENT_NAMES[a] + (" [C]" if a == game.next_agent(int(act.agent)) and int(act.agent) >= 0 else "")
	agent_buttons[D.Agent.CO2].visible = game.incident_on("electric")  # CO2 comes with electrical fires
	role_buttons[0].get_parent().visible = act.kind == "carrier"
	_hud_ring(role_buttons[0], act.role == "rescue")
	_hud_ring(role_buttons[1], act.role == "attack")


## A buy / build / sell button that needs a second tap: the first turns it into
## "Tap to confirm" for a few seconds.
func _confirm_button(b: Button, key: String, action: Callable) -> void:
	if _confirm_pending(key):
		b.text = "Tap again to confirm\n" + b.text.get_slice("\n", 0)
		b.modulate = Color(1.0, 0.85, 0.4)
	b.pressed.connect(func():
		if _confirm_pending(key):
			_confirm_key = ""
			action.call()
		else:
			_confirm_key = key
			_confirm_ms = Time.get_ticks_msec()
		_bay_sig = ""
		_station_sig = "")


func _confirm_pending(key: String) -> bool:
	return _confirm_key == key and Time.get_ticks_msec() - _confirm_ms < CONFIRM_MS


func _confirm_sig() -> String:
	return _confirm_key if _confirm_key != "" and Time.get_ticks_msec() - _confirm_ms < CONFIRM_MS else ""


func show_menu() -> void:
	game.enter_menu()
	unlock_card.visible = false
	skill_trees.visible = false
	looks.visible = false
	menu_panel.visible = true
	end_panel.visible = false
	fail_panel.visible = false
	top_bar.visible = false
	_close_cards()
	_set_game_ui(false)


func show_game() -> void:
	_close_cards()
	unlock_card.visible = false
	skill_trees.visible = false
	looks.visible = false
	menu_panel.visible = false
	end_panel.visible = false
	fail_panel.visible = false
	top_bar.visible = true
	_set_game_ui(true)
	end_shift_button.visible = game.endless


func show_end(victory: bool, reason: String, score: int, best: int, lines: Array[String]) -> void:
	star_toast_panel.visible = false
	toolbar.visible = false
	shop_panel.visible = false
	if not victory:
		show_fail(score)
		return
	end_panel.show_for(score, best)


## Mission failed card (fail A). Built once, filled by show_fail.
func _build_fail() -> void:
	fail_panel = Control.new()
	fail_panel.theme = _menu_theme()
	root.add_child(fail_panel)
	_place(fail_panel, 0, 0, 1, 1, 0, 0, 0, 0)
	fail_panel.visible = false
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.05, 0.12, 0.62)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP  # the town behind can't be tapped
	fail_panel.add_child(dim)
	_place(dim, 0, 0, 1, 1, 0, 0, 0, 0)
	var card := PanelContainer.new()
	var sb := _menu_box(HUD_NAVY, 36, HUD_GOLD, 4, HUD_DEEP, 8)
	sb.content_margin_left = 48
	sb.content_margin_right = 48
	sb.content_margin_top = 76
	sb.content_margin_bottom = 40
	card.add_theme_stylebox_override("panel", sb)
	fail_panel.add_child(card)
	_place(card, 0.5, 0.5, 0.5, 0.5, -390, -300, 390, 270)
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card.grow_vertical = Control.GROW_DIRECTION_END  # the top stays under the helmet badge
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 22)
	card.add_child(v)
	var title := _hud_label(v, 64, HUD_GOLD)
	title.text = "Oh no!"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var sub := _label(v, 22)
	sub.text = "The fire won this time. Let's try again!"
	sub.add_theme_color_override("font_color", Color(0.85, 0.88, 1.0))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fail_star_row = _star_row(v)
	fail_tiles = HBoxContainer.new()
	fail_tiles.alignment = BoxContainer.ALIGNMENT_CENTER
	fail_tiles.add_theme_constant_override("separation", 28)
	v.add_child(fail_tiles)
	fail_stats = HBoxContainer.new()
	fail_stats.alignment = BoxContainer.ALIGNMENT_CENTER
	fail_stats.add_theme_constant_override("separation", 36)
	v.add_child(fail_stats)
	var bh := HBoxContainer.new()
	bh.alignment = BoxContainer.ALIGNMENT_CENTER
	bh.add_theme_constant_override("separation", 24)
	v.add_child(bh)
	fail_again = _pill_button(bh, "retry", "Again", Color(0.3, 0.7, 0.32), Color(0.1, 0.37, 0.14), 300,
		func(): game.start_mission(game.difficulty, -1))
	fail_menu = _pill_button(bh, "house", "Menu", HUD_NAVY_LIGHT, HUD_DEEP, 220, show_menu)
	# Helmet badge on the top edge, half over the rim.
	var badge := Panel.new()
	badge.add_theme_stylebox_override("panel", _menu_box(HUD_CREAM, 60, HUD_GOLD, 5, HUD_DEEP, 6))
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fail_panel.add_child(badge)
	_place(badge, 0.5, 0.5, 0.5, 0.5, -60, -360, 60, -240)
	var helm := TextureRect.new()
	helm.texture = LOGO_HELMET
	helm.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	helm.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	badge.add_child(helm)
	_place(helm, 0, 0, 1, 1, 16, 18, -16, -14)


## Wide chunky button: a picture and a word on a coloured pill with a hard shadow.
func _pill_button(parent: Control, icon: String, text: String, col: Color, shade: Color, w: int, cb: Callable) -> Button:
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
		var bsb := _menu_box(c, 999, HUD_INK, 3, shade, 3 if st == "pressed" else 7)
		bsb.content_margin_left = 22
		bsb.content_margin_right = 34
		b.add_theme_stylebox_override(st, bsb)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


## Fills and shows the mission failed card: people lost and buildings lost against the
## difficulty's limits (the one that ran out glows red with a "!"), then saved, fires
## out and the score.
func show_fail(score: int) -> void:
	var cfg: Dictionary = D.DIFFICULTY[game.difficulty]
	for c in fail_tiles.get_children() + fail_stats.get_children():
		c.queue_free()
		c.get_parent().remove_child(c)
	_fail_tile(game.victims_lost, int(cfg.max_victims_lost), "lost", "person")
	_fail_tile(game.buildings_lost, int(cfg.max_buildings_lost), "burnt", "house")
	for st in [["saved", game.victims_saved], ["fires_out", game.tiles_extinguished], ["trophy", score]]:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 8)
		h.set_meta("icon", st[0])
		fail_stats.add_child(h)
		var ic := TextureRect.new()
		ic.texture = Icons.tex(st[0], 38)
		h.add_child(ic)
		var l := _hud_label(h, 30, Color.WHITE)
		l.text = D.num(int(st[1]))
	_fill_stars(fail_star_row)
	fail_panel.visible = true
	# Stars from a lost shift can pass a mark too: its card comes after a moment.
	var marks: Array = game.career.marks_between(game.career.lifetime_at_start, game.career.lifetime)
	if not marks.is_empty():
		var tw := fail_panel.create_tween()
		tw.tween_interval(1.2)
		tw.tween_callback(unlock_card.show_marks.bind(marks))


## One limit tile: `limit` pictures, the first `lost` of them in the lost look, the rest
## faded; "lost / limit" under them. Full: red rim and a "!" in the corner.
func _fail_tile(lost: int, limit: int, icon: String, spare: String) -> void:
	var full := lost >= limit
	# A plain Control holds the tile, so the "!" can sit over its corner.
	var holder := Control.new()
	holder.set_meta("full", full)
	fail_tiles.add_child(holder)
	var tile := PanelContainer.new()
	var sb := _menu_box(Color(1.0, 0.35, 0.29, 0.18) if full else Color(1, 1, 1, 0.08), 22,
		Color(1.0, 0.35, 0.29) if full else HUD_INK, 4 if full else 3, HUD_DEEP, 0)
	sb.set_content_margin_all(16)
	tile.add_theme_stylebox_override("panel", sb)
	holder.add_child(tile)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	tile.add_child(v)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 4)
	v.add_child(row)
	var sz := 52 if limit <= 3 else 40
	for k in limit:
		var ic := TextureRect.new()
		ic.texture = Icons.tex(icon if k < lost else spare, sz)
		if k >= lost:
			ic.modulate = Color(1, 1, 1, 0.35)
		row.add_child(ic)
	var l := _hud_label(v, 34, Color(1.0, 0.55, 0.5) if full else Color.WHITE)
	l.text = "%d / %d" % [mini(lost, limit), limit]
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var ms := tile.get_combined_minimum_size()
	holder.custom_minimum_size = ms
	_place(tile, 0, 0, 1, 1, 0, 0, 0, 0)
	if full:
		var bang := Label.new()
		bang.text = "!"
		bang.add_theme_font_override("font", LOGO_FONT)
		bang.add_theme_font_size_override("font_size", 28)
		bang.add_theme_color_override("font_color", Color.WHITE)
		bang.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		bang.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		bang.add_theme_stylebox_override("normal", _menu_box(Color(1.0, 0.23, 0.19), 20, HUD_INK, 3, HUD_DEEP, 0))
		holder.add_child(bang)
		_place(bang, 1, 0, 1, 0, -26, -16, 14, 24)


## Screen rects the HUD covers during play (top bar, bay bar, menu, log, action
## panel): a fire behind one of these counts as out of view and gets an arrow.
func blocking_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	for p: Control in [top_bar, toolbar, shop_panel, menu_button, hud_menu, log_panel, action_panel]:
		if p != null and p.is_visible_in_tree():
			out.append(p.get_global_rect())
	return out


## Practice guide: a cream banner under the top bar (four step dots and what to do)
## and a big hand that bobs over the thing to tap.
func _build_guide() -> void:
	guide_panel = PanelContainer.new()
	guide_panel.theme = _menu_theme()
	guide_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := _menu_box(MENU_CREAM, 999, MENU_RED, 4, MENU_RED_DARK, 5)
	sb.content_margin_left = 18
	sb.content_margin_right = 26
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	guide_panel.add_theme_stylebox_override("panel", sb)
	root.add_child(guide_panel)
	_place(guide_panel, 0.5, 0, 0.5, 0, -360, 64, 360, 130)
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
	guide_label = _label(h, 24)
	guide_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	guide_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	guide_panel.visible = false
	guide_hand = TextureRect.new()
	guide_hand.texture = Icons.tex("hand", 96)
	guide_hand.mouse_filter = Control.MOUSE_FILTER_IGNORE
	guide_hand.visible = false
	root.add_child(guide_hand)


func refresh_guide() -> void:
	if guide_panel == null:
		return
	var k: int = game.practice_step
	guide_panel.visible = k > 0
	if k <= 0:
		guide_hand.visible = false
		return
	guide_label.text = game.PRACTICE_STEPS[k]
	for i in guide_dots.size():
		var c: Color = Color(0.18, 0.64, 0.29) if i + 1 < k or k == 5 else (MENU_RED if i + 1 == k else Color(0.88, 0.83, 0.75))
		guide_dots[i].add_theme_stylebox_override("panel", _menu_box(c, 999, c, 0, Color(0, 0, 0, 0), 0))


## The hand over its target, bobbing; at the screen edge when the target is out of view.
func _update_guide() -> void:
	if guide_hand == null:
		return
	var target = game.coach.practice_target() if game.practice_step > 0 else null
	guide_hand.visible = target != null and game.camera != null and not help_panel.visible
	if not guide_hand.visible:
		return
	var p: Vector2 = game.camera.unproject_position(target)
	var vp := root.size
	p.x = clampf(p.x, 40.0, vp.x - 80.0)
	p.y = clampf(p.y, 150.0, vp.y - 120.0)
	var bob := absf(sin(Time.get_ticks_msec() / 1000.0 * 4.0)) * 18.0
	guide_hand.position = p - Vector2(96 * 0.4, 96 * 0.1) + Vector2(0, bob)


func toggle_help() -> void:
	var show := not help_panel.visible
	if menu_panel.visible:
		_close_cards()
		_card_shown(show)
	help_panel.visible = show
	if show:
		help_panel.open(menu_panel.visible)


func clear_callouts() -> void:
	callouts.clear()
	callout_ms.clear()
	log_label.text = ""


func add_callout(text: String) -> void:
	callouts.append(text)
	callout_ms.append(Time.get_ticks_msec())
	while callouts.size() > LOG_HISTORY:
		callouts.pop_front()
		callout_ms.pop_front()
	_refresh_log()


func toggle_info() -> void:
	info_expanded = not info_expanded
	info_label.custom_minimum_size.x = 340 if info_expanded else 260


func toggle_log() -> void:
	log_expanded = not log_expanded
	_refresh_log()


## Collapsed: only the latest few callouts, each fading out after a few seconds;
## the panel disappears when there is nothing new. Expanded (L): full history.
func _refresh_log() -> void:
	if not toolbar.visible:
		return
	var lines: Array[String] = []
	var newest_age := 9999.0
	var now := Time.get_ticks_msec()
	for k in callouts.size():
		var age := (now - callout_ms[k]) / 1000.0
		if log_expanded or age < LOG_SHOW_SECS + LOG_FADE_SECS:
			lines.append(callouts[k])
			newest_age = minf(newest_age, age)
	if not log_expanded:
		lines = lines.slice(maxi(0, lines.size() - LOG_RECENT))
	if lines.is_empty():
		log_panel.visible = false
		return
	log_panel.visible = true
	var txt := "\n".join(lines)
	if log_expanded:
		txt += "\n(L to hide history)"
	if log_label.text != txt:
		log_label.text = txt
		log_panel.offset_top = log_panel.offset_bottom  # shrink back; grows upward to fit the text
	var fade := 1.0
	if not log_expanded:
		fade = clampf(1.0 - (newest_age - LOG_SHOW_SECS) / LOG_FADE_SECS, 0.0, 1.0)
	log_panel.modulate.a = fade


func refresh() -> void:
	_update_guide()
	_refresh_debug_bits()
	if star_toast_panel.visible and Time.get_ticks_msec() - _star_toast_ms > STAR_TOAST_MS:
		star_toast_panel.visible = false
	if game.grid == null or game.is_in_menu():
		_refresh_menu()
		_refresh_station_panel()
		return
	_refresh_top()
	job_bar.refresh()
	_refresh_shop()
	_refresh_actions()
	var m: bool = game.audio.muted
	var mt := "Muted" if m else "Sound"
	if mute_button.text != mt:
		mute_button.text = mt
		mute_button.icon = Icons.tex("muted" if m else "sound", 36)
	_refresh_log()
	info_label.text = _info_text()
	legend.visible = info_expanded
	var c: Vector2i = game.hover
	var burning: bool = game.grid.in_bounds(c) and game.grid.intensity[game.grid.idx(c)] > 0.0
	info_icon.visible = burning
	if burning:
		info_icon.texture = Icons.tex(Icons.fire(game.grid.ftype[game.grid.idx(c)]), INFO_ICON)


## Compact by default: one line for the tile under the cursor / last tap (fire, victim,
## water). I (or the Info button) shows everything: unit hints, fuel, the agent legend.
func _info_text() -> String:
	if not info_expanded:
		return _info_short()
	var lines: Array[String] = []
	var g = game.grid
	if game.selected and is_instance_valid(game.selected):
		lines.append("SELECTED: %s" % game.selected.display_name())
		lines.append("  " + game.selected.order_hint())
	var c: Vector2i = game.hover
	if g.in_bounds(c):
		var i: int = g.idx(c)
		var b: int = g.bld[i]
		var mname: String = ["Road", "Yard", "Building"][g.mat[i]]
		lines.append("")
		lines.append("Tile %d,%d  %s%s" % [c.x, c.y, mname, (" " + g.building_names[b]) if b >= 0 else ""])
		if b >= 0 and g.building_destroyed[b]:
			lines.append("  COLLAPSED")
		lines.append("  Fuel: %d%%" % int(g.fuel[i] / maxf(0.01, D.START_FUEL[g.mat[i]]) * 100.0))
		if g.intensity[i] > 0.0:
			lines.append("  FIRE %d%%  (sparks = electrical, black smoke = oil)" % int(g.intensity[i] * 100.0))
		var tw = game.crew_at(c)
		if tw:
			lines.append("  %s" % tw.display_name())
		var v = game.victim_near(c)
		if v:
			var vtxt: String = "TRAPPED - select a Rescue Crew, then tap (right-click) this building" if v.kind == 1 \
				else ("CUT OFF - send a Rescue Crew" if v.cut_off else "walking to exit")
			lines.append("  Victim%s: %s" % ["" if v.cell == c else " inside", vtxt])
		for wp in game.water_points:
			if wp.cell == c:
				lines.append("  %s: %d of %d lines free" % [wp.display_name(), wp.max_outlets() - game.outlets_used(wp), wp.max_outlets()])
	if game.preview_supply != "":
		lines.insert(0, game.preview_supply)
	lines.append("")
	lines.append("Flames: Water | Black smoke: Foam | Sparks: CO2")
	lines.append("(I: hide details)")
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
		var what: String = ("Bldg " + g.building_names[b]) if b >= 0 else ["Road", "Yard", "Building"][g.mat[i]]
		if b >= 0 and g.building_destroyed[b]:
			what += " (collapsed)"
		if g.intensity[i] > 0.0:
			what += "  FIRE %d%% %s" % [int(g.intensity[i] * 100.0), ["normal", "OIL", "ELECTRICAL"][g.ftype[i]]]
		parts.append(what)
		var v = game.victim_near(c)
		if v:
			parts.append("Victim: " + ("trapped" if v.kind == 1 else ("cut off" if v.cut_off else "walking out")))
		for wp in game.water_points:
			if wp.cell == c:
				parts.append("%s %d/%d free" % [wp.display_name(), wp.max_outlets() - game.outlets_used(wp), wp.max_outlets()])
	if parts.is_empty():
		return "I: details"
	return "\n".join(parts)


# ---------------------------------------------------------------- station

## The shop (Shop button on the job bar): every empty bay offers the vehicles, a bay being
## built shows its time left, the next plot offers a new bay. Buying takes a second tap.
func _build_shop() -> void:
	shop_panel = PanelContainer.new()
	shop_panel.theme = _menu_theme()
	var sb := _menu_box(MENU_CREAM, 22, HUD_INK, 3, HUD_DEEP, 6)
	sb.set_content_margin_all(14)
	shop_panel.add_theme_stylebox_override("panel", sb)
	root.add_child(shop_panel)
	_place(shop_panel, 1, 1, 1, 1, -16, bar_top(), -16, bar_top())
	shop_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	shop_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	shop_panel.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	v.add_child(head)
	_icon_rect(head, "build", 32).custom_minimum_size = Vector2(36, 36)
	var t := _hud_label(head, 26, MENU_RED)
	t.text = "Shop"
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var close := Button.new()
	close.icon = Icons.tex("close", 24)
	close.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	close.expand_icon = false
	close.add_theme_constant_override("h_separation", 0)
	for st in ["normal", "hover", "pressed"]:
		var csb := _menu_box(Color(1.0, 0.93, 0.8) if st == "hover" else Color.WHITE, 14, Color(0.9, 0.84, 0.75), 2, MENU_SHADE, 2 if st == "pressed" else 4)
		csb.set_content_margin_all(0)
		close.add_theme_stylebox_override(st, csb)
	close.custom_minimum_size = Vector2(TOUCH_MIN, TOUCH_MIN)
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(toggle_shop)
	head.add_child(close)
	shop_box = VBoxContainer.new()
	shop_box.add_theme_constant_override("separation", 8)
	v.add_child(shop_box)
	shop_panel.visible = false


func toggle_shop() -> void:
	shop_panel.visible = not shop_panel.visible
	_bay_sig = ""


## Every button on the bar and in the shop (tests, touch checks).
func bar_buttons() -> Array[Button]:
	var out: Array[Button] = job_bar.buttons()
	for b in shop_box.get_children():
		if b is Button and not b.is_queued_for_deletion():
			out.append(b)
	return out


func _refresh_shop() -> void:
	var sig := "%d|%d|%s" % [int(game.money) / 10, game.career.lifetime, _confirm_sig()]
	for k in D.MAX_BAYS:
		sig += "|" + game.station_mgr.bay_status(k)
	if sig == _bay_sig:
		return
	_bay_sig = sig
	for ch in shop_box.get_children():
		ch.queue_free()
	var built: int = game.station_mgr.bays_built()
	var offered := false
	for k in D.MAX_BAYS:
		if k < built:
			if game.station_vehicles[k] != "":
				continue
			for vk in D.VEHICLE_INFO:
				var info: Dictionary = D.VEHICLE_INFO[vk]
				var bb := _bay_button("Bay %d: buy %s\n$%s" % [k + 1, info.name, D.num(int(info.cost))], 300)
				_set_icon(bb, Icons.tex(vk, BAY_ICON))
				bb.disabled = game.money < int(info.cost)
				_confirm_button(bb, "buy%d%s" % [k, vk], func(): game.station_mgr.buy_vehicle(k, vk))
				offered = true
		elif game.station_mgr.bay_building(k):
			var lb := _bay_button("Bay %d\n%s" % [k + 1, game.station_mgr.bay_status(k)], 300)
			_set_icon(lb, Icons.tex("bay", BAY_ICON))
			lb.disabled = true
		elif k == built:
			var cost: int = game.station_mgr.next_bay_cost()
			if cost < 0 and game.station_mgr.bay_lock(k) > 0:
				var lkb := _bay_button("Bay %d\n%d stars needed" % [k + 1, game.station_mgr.bay_lock(k)], 300)
				_set_icon(lkb, Icons.tex("lock", BAY_ICON))
				lkb.disabled = true
				lkb.set_meta("lock", game.station_mgr.bay_lock(k))
			if cost >= 0:
				var nb := _bay_button("Build bay %d\n$%s (%ds)" % [k + 1, D.num(cost), int(D.BAY_BUILD_TIME)], 300)
				_set_icon(nb, Icons.tex("bay", BAY_ICON))
				nb.disabled = game.money < cost
				_confirm_button(nb, "bay", func(): game.station_mgr.build_bay())
				offered = true
			break
	if not offered:
		var l := _label(shop_box, 16)
		l.text = "Every bay has a vehicle."


## Badge for a bay card: the engine's agent, or the carrier crew's role (attack: its agent).
func _setting_icon(v: Node3D) -> String:
	if not ("dropped" in v):
		return Icons.agent(v.agent)  # engine
	var c = v.dropped
	if c != null and is_instance_valid(c) and game.station_mgr.carrier_role(v) == "attack":
		return Icons.agent(c.agent)
	return "rescue"


func _bay_button(text: String, width: float) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(width, TOUCH_MIN + 8)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_size_override("font_size", 16)
	shop_box.add_child(b)
	return b


## Main menu: the station between missions. Bays are built at once here.
func _refresh_station_panel() -> void:
	if not station_panel.visible:
		return
	var sig := "%d|%d|%s|%s" % [game.bank, game.career.lifetime, ",".join(game.station_vehicles), _confirm_sig()]
	if sig == _station_sig:
		return
	_station_sig = sig
	for ch in station_box.get_children():
		ch.queue_free()
	var bank := _label(station_box, 22)
	bank.text = "Bank: $%s" % D.num(game.bank)
	var built: int = game.station_mgr.bays_built()
	for k in built:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		station_box.add_child(row)
		var kind: String = game.station_vehicles[k]
		var ic := _icon_rect(row, kind if kind != "" else "bay", 40)
		ic.custom_minimum_size = Vector2(44, 44)
		var l := _label(row, 15)
		l.custom_minimum_size = Vector2(130, 0)
		l.text = "Bay %d: %s" % [k + 1, D.VEHICLE_INFO[kind].name if kind != "" else "empty"]
		if kind == "":
			for vk in D.VEHICLE_INFO:
				var info: Dictionary = D.VEHICLE_INFO[vk]
				var b := _station_button(row, "%s $%s" % [info.name, D.num(int(info.cost))])
				_set_icon(b, Icons.tex(vk, 32))
				b.disabled = game.bank < int(info.cost)
				_confirm_button(b, "sbuy%d%s" % [k, vk], func(): game.station_mgr.buy_vehicle(k, vk))
		else:
			var sb := _station_button(row, "Sell +$%s" % D.num(int(int(D.VEHICLE_INFO[kind].cost) * D.VEHICLE_RESALE)))
			_confirm_button(sb, "sell%d" % k, func(): game.station_mgr.sell_vehicle(k))
	var cost: int = game.station_mgr.next_bay_cost()
	if cost >= 0:
		var nb := _station_button(station_box, "Build bay %d  $%s" % [built + 1, D.num(cost)])
		_set_icon(nb, Icons.tex("bay", 32))
		nb.disabled = game.bank < cost
		_confirm_button(nb, "sbay", func(): game.station_mgr.build_bay())
	elif game.station_mgr.bay_lock(built) > 0:
		var lkb := _station_button(station_box, "Bay %d: %d stars needed" % [built + 1, game.station_mgr.bay_lock(built)])
		_set_icon(lkb, Icons.tex("lock", 32))
		lkb.disabled = true
		lkb.set_meta("lock", game.station_mgr.bay_lock(built))
	else:
		_label(station_box, 14).text = "All %d bays built." % D.MAX_BAYS
	var hint := _label(station_box, 13)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.text = "Every vehicle lives in its own bay. Earn money on missions (put out fires, rescue victims) to grow the station. During a mission, bays take %ds to build." % int(D.BAY_BUILD_TIME)
	var rs := _station_button(station_box, "Start over (new station)")
	_confirm_button(rs, "reset", func(): game.station_mgr.reset_station())


func _station_button(parent: Control, text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, TOUCH_MIN)
	parent.add_child(b)
	return b


# ---------------------------------------------------------------- stars

## A row for the stars a shift earned (filled by _fill_stars), centred.
func _star_row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(row)
	return row


## Normal shift: the four goals, each its picture on a gold star when met, a grey star
## when not. Endless: one gold star per star earned. Nothing in practice.
func _fill_stars(row: HBoxContainer) -> void:
	for c in row.get_children():
		row.remove_child(c)
		c.queue_free()
	row.visible = not game.practice
	if game.practice:
		return
	if game.endless:
		for k in game.last_stars.size():
			_icon_rect(row, "star", 56)
		if game.last_stars.is_empty():
			_icon_rect(row, "star_empty", 56)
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
		_icon_rect(v, "star" if got else "star_empty", 56)
		var ic := _icon_rect(v, goal_icon[g], 34)
		ic.modulate.a = 1.0 if got else 0.4


func _build_star_toast() -> void:
	star_toast_panel = PanelContainer.new()
	var sb := _menu_box(HUD_NAVY, 22, HUD_GOLD, 3, HUD_DEEP, 5)
	sb.content_margin_left = 16
	sb.content_margin_right = 20
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	star_toast_panel.add_theme_stylebox_override("panel", sb)
	star_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(star_toast_panel)
	_place(star_toast_panel, 0.5, 0, 0.5, 0, 0, 70, 0, 70)
	star_toast_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	star_toast_panel.add_child(h)
	star_toast_row = HBoxContainer.new()
	star_toast_row.add_theme_constant_override("separation", 2)
	star_toast_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(star_toast_row)
	star_toast_label = _hud_label(h, 26, Color.WHITE)
	star_toast_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	star_toast_panel.visible = false


## Endless: an on-screen "+2 · clean 5 minutes!" with that many stars (and a heart when
## nobody and no house was lost in the block).
func star_toast(n: int, clean: bool) -> void:
	for c in star_toast_row.get_children():
		star_toast_row.remove_child(c)
		c.queue_free()
	for k in n:
		_icon_rect(star_toast_row, "star", 40)
	if clean:
		_icon_rect(star_toast_row, "heart", 34)
	star_toast_label.text = "+%d%s" % [n, " · clean 5 minutes!" if clean else ""]
	star_toast_panel.visible = true
	_star_toast_ms = Time.get_ticks_msec()


# ---------------------------------------------------------------- debug

func _build_debug() -> void:
	debug_modal = DebugModalScript.new()
	root.add_child(debug_modal)
	debug_modal.setup(self, game)
	# Orange DEBUG tag, bottom right corner: this slot was changed with the debug modal.
	debug_tag = PanelContainer.new()
	var sb := _menu_box(Color(1.0, 0.54, 0.12), 10, HUD_INK, 2, HUD_DEEP, 0)
	sb.content_margin_left = 8
	sb.content_margin_right = 10
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	debug_tag.add_theme_stylebox_override("panel", sb)
	debug_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(debug_tag)
	_place(debug_tag, 1, 1, 1, 1, -8, -6, -8, -6)
	debug_tag.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	debug_tag.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 4)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	debug_tag.add_child(h)
	_icon_rect(h, "bug", 20)
	var l := _hud_label(h, 16, Color.WHITE)
	l.text = "DEBUG"
	debug_tag.visible = false
	# Bug button (right edge, middle) once debug was switched on by the logo taps.
	debug_button = _square_button(root, "bug", toggle_debug)
	_place(debug_button, 1, 0.5, 1, 0.5, -76, -34, -8, 34)
	debug_button.tooltip_text = "Debug (F12)"
	debug_button.visible = false
	# The modal over everything else.
	root.move_child(debug_modal, root.get_child_count() - 1)


func _refresh_debug_bits() -> void:
	if station_trees_button and station_panel.visible:
		var st_txt := "Skill trees   %s ★" % D.num(game.career.wallet())
		if station_trees_button.text != st_txt:
			station_trees_button.text = st_txt
	debug_tag.visible = game.career.debug_used
	debug_button.visible = bool(game.saves.get_global("debug", "on", false))
	if debug_modal.visible:
		debug_modal.refresh()


func debug_open() -> bool:
	return debug_modal != null and debug_modal.visible


func toggle_debug() -> void:
	if debug_modal.visible:
		debug_modal.close()
	elif game.debug_available():
		debug_modal.open()


## Settings logo: 7 taps in a row (at most 1.5 s apart) switch debug on or off.
func _on_settings_logo(event: InputEvent) -> void:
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
