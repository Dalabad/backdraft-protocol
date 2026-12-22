extends Control
## Looks page: back, "Looks", then two panels of picture tiles:
## Uniform (D.UNIFORMS) and Station (D.STATION_STYLES). Tap a tile to pick it: green tick
## and a green glow = in use. A padlock = its skill tree node (Uniforms / Station styles)
## isn't bought yet: tapping it goes back to the skill trees with that node picked.
## The first tile of each (black + yellow, today's) is always open. A new uniform shows on
## the crews at once; a new station is built from the next shift on.
## Opened from the main menu, or from an owned Uniforms / Station styles node's card.

const D = preload("res://scripts/core/game_data.gd")
const Icons = preload("res://scripts/ui/icons.gd")

const TILE := Vector2(300, 250)
const PIC := 170  # picture size on a tile
const PICKED_BG := Color(1.0, 0.92, 0.6)
const OPEN_BG := Color(0.97, 0.91, 0.82)
const LOCKED_BG := Color(0.23, 0.27, 0.4)
const GREEN := Color(0.18, 0.6, 0.23)
## kind -> the skill tree node that opens its other looks.
const NODE_OF := {"uniform": "uniforms", "style": "paint"}

var hud: Node
var game: Node
var grids := {}  # kind -> GridContainer
var tiles := {}  # "kind/id" -> Button
var style_note: Label
var _sig := ""


func setup(h: Node, g: Node) -> void:
	hud = h
	game = g
	theme = hud.menu_theme()
	hud.place(self, 0, 0, 1, 1, 0, 0, 0, 0)
	visible = false
	var bg := ColorRect.new()
	bg.color = Color(0.07, 0.1, 0.21)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)
	hud.place(bg, 0, 0, 1, 1, 0, 0, 0, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 18)
	add_child(v)
	hud.place(v, 0, 0, 1, 1, 32, 20, -32, -20)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 22)
	v.add_child(top)
	var back := Button.new()
	back.icon = Icons.tex("back", 44)
	back.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	back.custom_minimum_size = Vector2(84, 84)
	back.focus_mode = Control.FOCUS_NONE
	back.tooltip_text = tr("trees.back")
	for st in ["normal", "hover", "pressed"]:
		back.add_theme_stylebox_override(st, hud.menu_box(hud.HUD_NAVY_LIGHT if st != "pressed" else hud.HUD_NAVY, 42, hud.HUD_INK, 3, hud.HUD_DEEP, 6))
	back.pressed.connect(close)
	top.add_child(back)
	var t: Label = hud.hud_label(top, 46, hud.HUD_GOLD)
	t.text = tr("looks.title")
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hud.save_chip(top)  # the picks belong to the active save only
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 40)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(row)
	_panel(row, "uniform", "t_uniform", tr("looks.uniform"))
	var sv := _panel(row, "style", "station", tr("looks.station"))
	style_note = hud.label(sv, 20)
	style_note.text = tr("looks.style_note")
	style_note.add_theme_color_override("font_color", hud.HUD_CREAM)
	style_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


## One panel: picture + title, then a 2 x 2 grid of tiles (filled in refresh).
func _panel(parent: Control, kind: String, icon: String, title: String) -> VBoxContainer:
	var p := PanelContainer.new()
	var sb: StyleBoxFlat = hud.menu_box(hud.HUD_NAVY, 32, hud.HUD_GOLD, 3, hud.HUD_DEEP, 8)
	sb.set_content_margin_all(26)
	p.add_theme_stylebox_override("panel", sb)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	parent.add_child(p)
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 18)
	p.add_child(pv)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	pv.add_child(head)
	hud.icon_rect(head, icon, 54)
	var hl: Label = hud.hud_label(head, 38, hud.HUD_GOLD)
	hl.text = title
	hl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 26)
	grid.add_theme_constant_override("v_separation", 22)
	pv.add_child(grid)
	grids[kind] = grid
	return pv


## The pictures of this page as [name, size] pairs, to draw ahead (Icons.prepare).
static func page_icons() -> Array:
	var out := []
	for id in D.UNIFORMS:
		out.append(["u_" + str(id), PIC])
	for id in D.STATION_STYLES:
		out.append(["s_" + str(id), PIC])
	return out


func open() -> void:
	_sig = ""
	visible = true
	hud.refresh_slot_badges()
	refresh()


func close() -> void:
	visible = false


func _process(_d: float) -> void:
	if visible:
		refresh()


func refresh() -> void:
	var c = game.career
	var sig := "%s|%s|%s" % [c.uniform_worn(), c.style_built(), ",".join(c.nodes)]
	if sig == _sig:
		return
	_sig = sig
	tiles.clear()
	for kind in grids:
		var grid: GridContainer = grids[kind]
		for ch in grid.get_children():
			grid.remove_child(ch)
			ch.queue_free()
		var table: Dictionary = D.UNIFORMS if kind == "uniform" else D.STATION_STYLES
		for id in table:
			_tile(grid, kind, str(id), tr(table[id].name))


func _tile(grid: GridContainer, kind: String, id: String, name: String) -> void:
	var c = game.career
	var open: bool = c.can_pick(kind, id)
	var picked: bool = id == (c.uniform_worn() if kind == "uniform" else c.style_built())
	var b := Button.new()
	b.custom_minimum_size = TILE
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = name
	b.set_meta("state", "picked" if picked else ("open" if open else "locked"))
	var bgc: Color = PICKED_BG if picked else (OPEN_BG if open else LOCKED_BG)
	for st in ["normal", "hover", "pressed"]:
		var sb: StyleBoxFlat = hud.menu_box(bgc.lightened(0.06) if st == "hover" else bgc, 26,
			GREEN if picked else hud.HUD_INK, 6 if picked else 3, hud.HUD_DEEP, 2 if st == "pressed" else 6)
		b.add_theme_stylebox_override(st, sb)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.pressed.connect(_tap.bind(kind, id))
	grid.add_child(b)
	var tv := VBoxContainer.new()
	tv.alignment = BoxContainer.ALIGNMENT_CENTER
	tv.add_theme_constant_override("separation", 4)
	tv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(tv)
	tv.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var pic := TextureRect.new()
	pic.texture = Icons.tex(("u_" if kind == "uniform" else "s_") + id, PIC)
	pic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	pic.custom_minimum_size = Vector2(0, 176)
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not open:
		pic.modulate = Color(1, 1, 1, 0.4)
	tv.add_child(pic)
	var nl: Label = hud.hud_label(tv, 24, Color(0.16, 0.1, 0.07) if open else Color(0.6, 0.65, 0.78))
	nl.text = name
	nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# Corner badge: tick (in use) or padlock (locked).
	if picked or not open:
		var dot := Panel.new()
		dot.add_theme_stylebox_override("panel", hud.menu_box(GREEN if picked else Color(0.55, 0.59, 0.7), 99, hud.HUD_INK, 3, Color(0, 0, 0, 0), 0))
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(dot)
		dot.position = Vector2(TILE.x - 52, 10)
		dot.size = Vector2(42, 42)
		var bi := TextureRect.new()
		bi.texture = Icons.tex("check" if picked else "lock", 30)
		bi.mouse_filter = Control.MOUSE_FILTER_IGNORE
		dot.add_child(bi)
		bi.position = Vector2(6, 6)
	tiles[kind + "/" + id] = b


## Pick it; a locked one shows its skill tree node instead.
func _tap(kind: String, id: String) -> void:
	var c = game.career
	if c.pick(kind, id):
		if kind == "uniform":
			game.apply_looks()
		refresh()
		return
	close()
	if not hud.skill_trees.visible:  # open already: this page was opened from there
		hud.skill_trees.open(true)
	hud.skill_trees.select(NODE_OF[kind])
