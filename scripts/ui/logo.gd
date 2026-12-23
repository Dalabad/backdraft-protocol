extends RefCounted
## The game's logo: helmet emblem, BACKDRAFT title in Lilita One, PROTOCOL ribbon. Shared by the
## loading screen and the main menu, so it stays in place while one fades into the other.

const HELMET := preload("res://assets/ui/logo_helmet.svg")
const RIBBON := preload("res://assets/ui/title_ribbon.svg")
const FONT := preload("res://assets/fonts/LilitaOne-Regular.ttf")
const TOP := 28.0     # px below the top edge
const HEIGHT := 330.0
const RED := Color(0.77, 0.12, 0.09)


## The logo as a child of the full-screen control `parent`, centred at its top edge.
static func build(parent: Control, height := HEIGHT, outline := RED) -> VBoxContainer:
	var top := VBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.alignment = BoxContainer.ALIGNMENT_BEGIN
	top.add_theme_constant_override("separation", -10)
	parent.add_child(top)
	top.anchor_left = 0.5
	top.anchor_right = 0.5
	top.offset_left = -400
	top.offset_right = 400
	top.offset_top = TOP
	top.offset_bottom = TOP + height
	var badge := TextureRect.new()
	badge.texture = HELMET
	badge.custom_minimum_size = Vector2(190, 190)
	badge.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	badge.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(badge)
	# Title: white BACKDRAFT with a red outline and a dark 3D edge, PROTOCOL on a red ribbon.
	var title := Label.new()
	title.text = "BACKDRAFT"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 76)
	title.add_theme_font_override("font", FONT)
	title.add_theme_color_override("font_color", Color(1.0, 0.98, 0.95))
	title.add_theme_color_override("font_outline_color", outline)
	title.add_theme_color_override("font_shadow_color", Color(0.29, 0.03, 0.02))
	title.add_theme_constant_override("outline_size", 16)
	title.add_theme_constant_override("shadow_outline_size", 18)
	title.add_theme_constant_override("shadow_offset_x", 0)
	title.add_theme_constant_override("shadow_offset_y", 8)
	top.add_child(title)
	var ribbon := TextureRect.new()
	ribbon.texture = RIBBON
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
	spaced.base_font = FONT
	spaced.spacing_glyph = 6
	sub.add_theme_font_override("font", spaced)
	sub.add_theme_font_size_override("font_size", 25)
	sub.add_theme_color_override("font_color", Color(1.0, 0.82, 0.25))
	ribbon.add_child(sub)
	sub.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sub.offset_bottom = -5
	return top


## The gentle bob of the logo at time `t` (s): its top edge, px. `amount` 0..1 eases it in.
static func bob(logo: Control, t: float, amount := 1.0) -> void:
	logo.offset_top = TOP + sin(t * 2.1) * 6.0 * amount
	logo.offset_bottom = logo.offset_top + HEIGHT
