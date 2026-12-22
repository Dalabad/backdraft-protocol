extends PanelContainer
## A small red badge on the corner of a button that leads to the skill trees: a star, with the
## number of stars to spend beside it. Shown only while a node can be bought right now
## (career.can_unlock_any). It keeps itself up to date, paused or not.

const D = preload("res://scripts/core/game_data.gd")

const STAR := 22  # px of the star picture

var game: Node
var count: Label = null  # null on buttons that show the number themselves


## Put a badge on button b, its middle `inset` px in from the top right corner.
func setup(hud: Node, g: Node, b: Button, inset := Vector2.ZERO, with_count := true) -> void:
	game = g
	mouse_filter = Control.MOUSE_FILTER_IGNORE  # taps go to the button
	var sb: StyleBoxFlat = hud.menu_box(hud.MENU_RED, 99, Color.WHITE, 3, hud.HUD_DEEP, 2)
	sb.content_margin_left = 7
	sb.content_margin_right = 9 if with_count else 7
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	add_theme_stylebox_override("panel", sb)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 3)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(h)
	hud.icon_rect(h, "star", STAR)
	if with_count:
		count = hud.hud_label(h, 20, Color.WHITE)
		count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	b.add_child(self)
	hud.place(self, 1, 0, 1, 0, -inset.x, inset.y, -inset.x, inset.y)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	refresh()


func refresh() -> void:
	visible = not (get_parent() as Button).disabled and game.career.can_unlock_any()
	if visible and count:
		count.text = D.num(game.career.wallet())


func _process(_d: float) -> void:
	refresh()
