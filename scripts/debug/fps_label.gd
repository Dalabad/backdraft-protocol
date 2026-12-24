extends CanvasLayer
## The current frame rate in the top right corner. Only added in debug builds (see main.gd).

const REFRESH_S := 0.25

var _label := Label.new()
var _wait := 0.0


func _ready() -> void:
	layer = 128  # above the loading screen (120)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_label.add_theme_font_size_override("font_size", 16)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 5)
	add_child(_label)
	_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 4)
	_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN


func _process(_delta: float) -> void:
	# Real time: slow motion and fast forward change delta.
	var now := Time.get_ticks_msec() / 1000.0
	if now < _wait:
		return
	_wait = now + REFRESH_S
	_label.text = "%d FPS" % Engine.get_frames_per_second()
