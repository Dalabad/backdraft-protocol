extends Control
## Unlock card: shown when the big bar passes a mark. A red
## "NEW!" ribbon, the unlock's name and big picture next to what it is for (a picture
## too), one line of words, then chips: the star mark and where to get it (shop price,
## New game) or "Soon!" for things not in the game yet. "Great!" shows the next one.

const D = preload("res://scripts/core/game_data.gd")
const Icons = preload("res://scripts/ui/icons.gd")

var hud: Node
var game: Node
var queue: Array = []  # marks (D.BAR_MARKS entries) still to show
var mark: Dictionary = {}  # the one on screen
var title: Label
var pic: TextureRect
var use_pic: TextureRect
var words: Label
var chips: HBoxContainer
var great: Button
var rays: Control
var _spin := 0.0


func setup(h: Node, g: Node) -> void:
	hud = h
	game = g
	theme = hud.menu_theme()
	hud.place(self, 0, 0, 1, 1, 0, 0, 0, 0)
	visible = false
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.05, 0.12, 0.7)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	hud.place(dim, 0, 0, 1, 1, 0, 0, 0, 0)
	rays = Control.new()
	rays.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rays.draw.connect(_draw_rays)
	add_child(rays)
	hud.place(rays, 0, 0, 1, 1, 0, 0, 0, 0)
	var card := PanelContainer.new()
	var sb: StyleBoxFlat = hud.menu_box(hud.HUD_NAVY, 36, hud.HUD_GOLD, 4, hud.HUD_DEEP, 8)
	sb.content_margin_left = 50
	sb.content_margin_right = 50
	sb.content_margin_top = 64
	sb.content_margin_bottom = 36
	card.add_theme_stylebox_override("panel", sb)
	add_child(card)
	hud.place(card, 0.5, 0.5, 0.5, 0.5, -500, -330, 500, 330)
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card.grow_vertical = Control.GROW_DIRECTION_END
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 18)
	card.add_child(v)
	title = hud.hud_label(v, 56, hud.HUD_GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var pr := HBoxContainer.new()
	pr.alignment = BoxContainer.ALIGNMENT_CENTER
	pr.add_theme_constant_override("separation", 40)
	v.add_child(pr)
	pic = TextureRect.new()
	pic.custom_minimum_size = Vector2(220, 220)
	pic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pr.add_child(pic)
	# "is for": an arrow to a smaller picture of what it is for.
	var arrow: TextureRect = hud.icon_rect(pr, "next", 56)
	arrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	use_pic = TextureRect.new()
	use_pic.custom_minimum_size = Vector2(130, 130)
	use_pic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	use_pic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	use_pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pr.add_child(use_pic)
	words = hud.label(v, 24)
	words.add_theme_color_override("font_color", hud.HUD_CREAM)
	words.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	chips = HBoxContainer.new()
	chips.alignment = BoxContainer.ALIGNMENT_CENTER
	chips.add_theme_constant_override("separation", 16)
	v.add_child(chips)
	var bh := HBoxContainer.new()
	bh.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(bh)
	great = hud.pill_button(bh, "check", tr("unlock.great"), Color(0.3, 0.7, 0.32), Color(0.1, 0.37, 0.14), 320, next)
	# The red NEW! ribbon over the top rim, a little tilted.
	var ribbon := PanelContainer.new()
	var rsb: StyleBoxFlat = hud.menu_box(Color(0.85, 0.16, 0.11), 20, hud.HUD_INK, 4, hud.HUD_DEEP, 6)
	rsb.content_margin_left = 34
	rsb.content_margin_right = 34
	ribbon.add_theme_stylebox_override("panel", rsb)
	ribbon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(ribbon)
	hud.place(ribbon, 0.5, 0.5, 0.5, 0.5, -120, -376, 120, -292)
	ribbon.rotation_degrees = -4.0
	ribbon.pivot_offset = Vector2(120, 42)
	var rl: Label = hud.hud_label(ribbon, 52, hud.HUD_CREAM)
	rl.text = tr("unlock.new")
	rl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER


## Show these marks one after another (each "Great!" shows the next).
func show_marks(marks: Array) -> void:
	queue = marks.duplicate()
	next()


## The next waiting unlock, or close when there is none.
func next() -> void:
	if queue.is_empty():
		visible = false
		mark = {}
		return
	mark = queue.pop_front()
	title.text = tr(mark.name)
	pic.texture = Icons.tex(str(mark.icon), 220)
	use_pic.texture = Icons.tex(str(mark.get("use", "check")), 130)
	words.text = tr(mark.get("for", "")) if mark.has("for") else ""
	for c in chips.get_children():
		chips.remove_child(c)
		c.queue_free()
	_chip("star", tr("unlock.stars") % D.num(int(mark.stars)))
	if mark.get("soon", false):
		_chip("clock", tr("trees.soon"))
	elif mark.get("where", "") == "bay":
		_chip("coin", tr("unlock.in_shop_price") % D.num(int(D.BAY_COSTS[int(mark.bay)])))
	elif mark.get("where", "") == "vehicles":
		_chip("coin", tr("unlock.in_shop"))
	elif mark.get("where", "") == "district":
		_chip("new", tr("unlock.on_new_game"))
	visible = true
	game.audio.play_ui("unlock")


func _chip(icon: String, text: String) -> void:
	var chip := PanelContainer.new()
	var csb: StyleBoxFlat = hud.menu_box(hud.HUD_DEEP, 999, hud.HUD_INK, 3, Color(0, 0, 0, 0), 0)
	csb.content_margin_left = 12
	csb.content_margin_right = 18
	csb.content_margin_top = 4
	csb.content_margin_bottom = 4
	chip.add_theme_stylebox_override("panel", csb)
	chip.set_meta("text", text)
	chips.add_child(chip)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	chip.add_child(h)
	hud.icon_rect(h, icon, 34)
	var l: Label = hud.hud_label(h, 26, hud.HUD_CREAM)
	l.text = text
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER


func _process(delta: float) -> void:
	if visible:
		_spin += delta * 0.15
		rays.queue_redraw()


## Slowly turning gold rays behind the card.
func _draw_rays() -> void:
	var c := rays.size * 0.5
	var r := rays.size.length()
	for k in 16:
		var a := _spin + k * TAU / 16.0
		rays.draw_colored_polygon(PackedVector2Array([c, c + Vector2.from_angle(a) * r,
			c + Vector2.from_angle(a + 0.13) * r]), Color(1.0, 0.81, 0.23, 0.13))
