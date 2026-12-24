extends Control
## Skill tree page. Top: back button, title, the stars collected (lifetime, what the
## big bar counts) and the stars to spend (wallet). Below it, side by side: the next big
## bar unlock as a large card ("Next up", its picture and name, "n to go", a small bar
## from the mark before it), and the whole big bar with every mark's stars and name.
## Then the three trees (Incidents, Crew, Decoration) as cards side by side, ten picture
## nodes each in two rows of five joined by a snaking track that fills gold as far as
## they are owned. Node looks: owned = gold rim and a green tick; next to buy = green
## glow; later = grey with a padlock; not in the game yet = "Soon!". Its price in stars (or
## the stars still missing for it) sits on a pill at the bottom of the node, its name under it.
## Tapping a node shows its card at the bottom: picture, name, what it does, Unlock.
## A double tap (or double click) on a node that can be bought unlocks it like that button.
## Opened from the end card, from the main menu, from a locked tile on the Looks page (Back
## returns there) and from the menu sheet during a shift (the game pauses while it is open; decorations bought then go up on the
## station at once). "Pick" on the owned Uniforms / Station styles card opens the Looks
## page (looks.gd).

const D = preload("res://scripts/core/game_data.gd")
const Icons = preload("res://scripts/ui/icons.gd")
const BigBarScript = preload("res://scripts/ui/big_bar.gd")

const NODE := 72.0     # node button size
const NODE_PIC := 46   # picture sizes: on a node, on the tapped node's card, on the Next up card
const DETAIL_PIC := 92
const NEXT_PIC := 84
const CELL := 96.0     # node column width
const ROW := 128.0     # step between a tree's two rows of nodes
const LANE_TOP := 10.0  # room above the first row for the corner badges
const PER_ROW := 5
const OWNED_BG := Color(1.0, 0.92, 0.6)
const READY_BG := Color(0.82, 0.96, 0.78)
const LOCKED_BG := Color(0.23, 0.27, 0.4)
const GREEN := Color(0.18, 0.6, 0.23)
const MUTED := Color(0.6, 0.65, 0.78)
const TRACK := Color(0.16, 0.2, 0.34)
const CARD_BG := Color(0.09, 0.12, 0.25)
const NEXT_INK := Color(0.54, 0.32, 0.0)
const TAP_SLOP := 24.0  # a press that moves further than this is a drag, no part of a double tap
const UNLOCK_W := 340  # Unlock button width; its text shrinks to fit inside

var hud: Node
var game: Node
var wallet_label: Label
var collected_label: Label
var bar: Control
var trees_box: HBoxContainer
var buttons := {}  # node id -> Button
var selected := ""
# Next-up card.
var next_pic: TextureRect
var next_name: Label
var next_to_go: Label
var next_star: TextureRect
var next_bar: Control
var _next_from := 0  # stars of the mark before the next one
var _next_to := 0    # stars of the next mark (0: all reached)
# Tapped node's card.
var detail_pic: TextureRect
var detail_name: Label
var detail_desc: Label
var unlock_button: Button
var back_button: Button
## Owned nodes whose card button opens the Looks page instead of buying.
const PICK_NODES := ["uniforms", "paint"]
var _sig := ""
var _was_paused := false
# Double tap on a node. Kept here, not on the button: every selection rebuilds the buttons.
var _last_tap := ""        # node of the last tap that can still become a double tap
var _last_tap_ms := 0
var _press_from := Vector2.ZERO  # where on its node the current press began
var _press_second := false  # the current press follows a tap on the same node in time
var _press_moved := false
var _back_to_looks := false  # opened from the Looks page: closing goes back to it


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
	v.add_theme_constant_override("separation", 12)
	add_child(v)
	hud.place(v, 0, 0, 1, 1, 32, 18, -32, -20)
	# Top: back, title, stars collected, stars to spend.
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 22)
	v.add_child(top)
	var back := Button.new()
	back.icon = Icons.tex("back", 44)
	back.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	back.vertical_icon_alignment = VERTICAL_ALIGNMENT_CENTER
	back.expand_icon = false
	back.custom_minimum_size = Vector2(84, 84)
	back.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	back.focus_mode = Control.FOCUS_NONE
	back.tooltip_text = tr("trees.back")
	for st in ["normal", "hover", "pressed"]:
		back.add_theme_stylebox_override(st, hud.menu_box(hud.HUD_NAVY_LIGHT if st != "pressed" else hud.HUD_NAVY, 42, hud.HUD_INK, 3, hud.HUD_DEEP, 6))
	back.pressed.connect(close)
	top.add_child(back)
	back_button = back
	var t: Label = hud.hud_label(top, 46, hud.HUD_GOLD)
	t.text = tr("shift_done.skill_trees")
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(sp)
	var got := _chip(top)
	hud.icon_rect(got.get_child(0), "star", 34)
	collected_label = hud.hud_label(got.get_child(0), 28, hud.HUD_GOLD)
	collected_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var chip := _chip(top)
	hud.icon_rect(chip.get_child(0), "star", 40)
	wallet_label = hud.hud_label(chip.get_child(0), 34, hud.HUD_CREAM)
	wallet_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var spend: Label = hud.label(chip.get_child(0), 15)
	spend.text = tr("trees.to_spend")
	spend.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	spend.add_theme_color_override("font_color", Color(0.87, 0.9, 1.0))
	# The next unlock, then the whole big bar.
	var upper := HBoxContainer.new()
	upper.add_theme_constant_override("separation", 24)
	v.add_child(upper)
	_next_card(upper)
	var bp := PanelContainer.new()
	var bsb: StyleBoxFlat = hud.menu_box(hud.HUD_NAVY, 28, hud.HUD_INK, 3, hud.HUD_DEEP, 6)
	bsb.content_margin_left = 22
	bsb.content_margin_right = 22
	bsb.content_margin_top = 8
	bsb.content_margin_bottom = 4
	bp.add_theme_stylebox_override("panel", bsb)
	bp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	upper.add_child(bp)
	bar = BigBarScript.new()
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bp.add_child(bar)
	# The three trees.
	trees_box = HBoxContainer.new()
	trees_box.add_theme_constant_override("separation", 20)
	trees_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(trees_box)
	# The tapped node's card.
	var card := PanelContainer.new()
	var csb: StyleBoxFlat = hud.menu_box(Color(1.0, 0.97, 0.93, 0.97), 28, hud.HUD_INK, 3, hud.HUD_DEEP, 6)
	csb.content_margin_left = 24
	csb.content_margin_right = 24
	csb.content_margin_top = 8
	csb.content_margin_bottom = 8
	card.add_theme_stylebox_override("panel", csb)
	v.add_child(card)
	var ch := HBoxContainer.new()
	ch.add_theme_constant_override("separation", 24)
	card.add_child(ch)
	detail_pic = TextureRect.new()
	detail_pic.custom_minimum_size = Vector2(96, 96)
	detail_pic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	detail_pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ch.add_child(detail_pic)
	var dv := VBoxContainer.new()
	dv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dv.alignment = BoxContainer.ALIGNMENT_CENTER
	dv.add_theme_constant_override("separation", 0)
	ch.add_child(dv)
	detail_name = hud.hud_label(dv, 32, hud.MENU_RED)
	detail_desc = hud.label(dv, 19)
	detail_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Fixed size: the card never jumps with longer or shorter text (3 lines fit).
	detail_desc.max_lines_visible = 3
	detail_desc.custom_minimum_size.y = 72
	detail_desc.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	card.custom_minimum_size.y = 128
	unlock_button = hud.pill_button(ch, "star", "Unlock", Color(0.3, 0.7, 0.32), Color(0.1, 0.37, 0.14), UNLOCK_W, _unlock)
	unlock_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for st in ["disabled"]:
		unlock_button.add_theme_stylebox_override(st, hud.menu_box(Color(0.6, 0.62, 0.68), 999, hud.HUD_INK, 3, hud.HUD_DEEP, 3))
	# Disabled it still tells how many stars are missing, so its text and star stay readable.
	unlock_button.add_theme_color_override("font_disabled_color", hud.MENU_INK)
	unlock_button.add_theme_color_override("icon_disabled_color", Color.WHITE)


## The "Next up" card: label, the mark's picture in a gold ring, its name, "n to go" and
## a small bar from the mark before it to this one.
func _next_card(parent: Control) -> void:
	var p := PanelContainer.new()
	var sb: StyleBoxFlat = hud.menu_box(Color(1.0, 0.95, 0.8), 28, hud.HUD_GOLD, 4, hud.HUD_DEEP, 6)
	sb.content_margin_left = 20
	sb.content_margin_right = 20
	sb.content_margin_top = 10
	sb.content_margin_bottom = 14
	p.add_theme_stylebox_override("panel", sb)
	p.custom_minimum_size.x = 430
	parent.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	p.add_child(v)
	var head: Label = hud.label(v, 17)
	head.text = tr("trees.next").to_upper()
	head.add_theme_color_override("font_color", NEXT_INK)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(row)
	var ring := PanelContainer.new()
	ring.add_theme_stylebox_override("panel", hud.menu_box(Color.WHITE, 60, hud.HUD_GOLD, 4, hud.HUD_INK, 0))
	ring.custom_minimum_size = Vector2(120, 120)
	ring.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(ring)
	next_pic = TextureRect.new()
	next_pic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	next_pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ring.add_child(next_pic)
	var nv := VBoxContainer.new()
	nv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nv.alignment = BoxContainer.ALIGNMENT_CENTER
	nv.add_theme_constant_override("separation", 4)
	row.add_child(nv)
	next_name = hud.hud_label(nv, 26, hud.MENU_RED)
	next_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	next_name.custom_minimum_size.x = 220
	var tg := HBoxContainer.new()
	tg.add_theme_constant_override("separation", 6)
	nv.add_child(tg)
	next_to_go = hud.hud_label(tg, 38, hud.MENU_INK)
	next_to_go.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	next_star = hud.icon_rect(tg, "star", 40)
	next_bar = Control.new()
	next_bar.custom_minimum_size.y = 30
	next_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	next_bar.draw.connect(_draw_next_bar)
	v.add_child(next_bar)


## The small bar on the Next up card: "30 / 35" over a fill from the mark before.
func _draw_next_bar() -> void:
	var w := next_bar.size.x
	var h := next_bar.size.y
	var box := StyleBoxFlat.new()
	box.set_corner_radius_all(int(h / 2))
	box.anti_aliasing = true
	box.bg_color = hud.HUD_INK
	next_bar.draw_style_box(box, Rect2(0, 0, w, h))
	var have: int = game.career.lifetime
	var frac := 1.0 if _next_to == 0 else clampf(float(have - _next_from) / float(_next_to - _next_from), 0.0, 1.0)
	if frac > 0.0:
		box.bg_color = hud.HUD_GOLD
		box.set_corner_radius_all(int(h / 2) - 3)
		next_bar.draw_style_box(box, Rect2(3, 3, maxf((w - 6) * frac, h - 6), h - 6))
	var txt := str(have) if _next_to == 0 else "%d / %d" % [have, _next_to]
	var font: Font = hud.LOGO_FONT
	var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 19).x
	var pos := Vector2((w - tw) * 0.5, h * 0.5 + 7)
	next_bar.draw_string(font, pos + Vector2(0, 2), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 19, hud.HUD_INK)
	next_bar.draw_string(font, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 19, Color.WHITE)


func _chip(parent: Control) -> PanelContainer:
	var chip := PanelContainer.new()
	var csb: StyleBoxFlat = hud.menu_box(hud.HUD_DEEP, 999, hud.HUD_INK, 3, Color(0, 0, 0, 0), 0)
	csb.content_margin_left = 12
	csb.content_margin_right = 18
	csb.content_margin_top = 2
	csb.content_margin_bottom = 2
	chip.add_theme_stylebox_override("panel", csb)
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	parent.add_child(chip)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	chip.add_child(h)
	return chip


## The larger pictures of this page as [name, size] pairs, to draw ahead (Icons.prepare):
## the nodes first, then those shown when a node or mark has its turn.
static func page_icons() -> Array:
	var out := []
	for t in D.TREES:
		out.append([str(t.icon), 40])
		for nd in t.nodes:
			out.append([str(nd.icon), NODE_PIC])
	for m in D.BAR_MARKS:
		out.append([str(m.icon), NEXT_PIC])
	for t in D.TREES:
		for nd in t.nodes:
			out.append([str(nd.icon), DETAIL_PIC])
	return out


func open(from_looks := false) -> void:
	_back_to_looks = from_looks
	if not visible and game.in_mission():
		_was_paused = game.paused
		game.paused = true
	_sig = ""
	_last_tap = ""
	visible = true
	if selected == "":
		selected = _first_open()
	refresh()


func close() -> void:
	if visible and game.in_mission():
		game.paused = _was_paused
	visible = false
	if hud.end_panel != null and hud.end_panel.visible:
		hud.end_panel.refresh_wallet()  # stars spent here leave the end card's count
	if _back_to_looks:
		_back_to_looks = false
		hud.looks.open()


## The first node that isn't owned (the one to look at first).
func _first_open() -> String:
	for t in D.TREES:
		for nd in t.nodes:
			if not game.career.has(nd.id):
				return nd.id
	return D.TREES[0].nodes[0].id


func select(id: String) -> void:
	selected = id
	_sig = ""
	refresh()


## Follows a press on node id. Every new press uses up the tap before it, so a drag or a tap
## on another node in between ends a double tap.
func _node_input(ev: InputEvent, id: String) -> void:
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT and ev.pressed:
		_press_from = ev.position
		_press_moved = false
		_press_second = id == _last_tap and Time.get_ticks_msec() - _last_tap_ms <= int(D.DOUBLE_TAP_TIME * 1000.0)
		_last_tap = ""
	elif ev is InputEventMouseMotion and ev.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_press_moved = _press_moved or ev.position.distance_to(_press_from) > TAP_SLOP


## A tap selects the node; the second of a double tap buys it if it can be bought. Timed here
## instead of read from the event's double_click: not every touch screen reports double taps.
func _tap_node(id: String) -> void:
	var second := _press_second and not _press_moved
	_press_second = false
	select(id)  # a node that can't be bought: its card says why
	if second:
		if game.career.unlock_block(id) == "":
			_unlock()
	elif not _press_moved:
		_last_tap = id
		_last_tap_ms = Time.get_ticks_msec()


func refresh() -> void:
	var c = game.career
	var sig := "%d|%d|%s|%s" % [c.lifetime, c.spent, ",".join(c.nodes), selected]
	if sig == _sig:
		return
	_sig = sig
	wallet_label.text = D.num(c.wallet())
	collected_label.text = tr("trees.collected") % c.lifetime
	bar.setup(c.lifetime, c.lifetime, true)
	_fill_next()
	for r in trees_box.get_children():
		trees_box.remove_child(r)
		r.queue_free()
	buttons.clear()
	for t in D.TREES:
		_tree_card(t)
	_fill_detail()


func _process(_d: float) -> void:
	if visible:
		refresh()


## The Next up card for the first mark not reached; "Everything unlocked!" past the last.
func _fill_next() -> void:
	var c = game.career
	var m: Dictionary = c.next_mark()
	_next_from = 0
	_next_to = 0
	if m.is_empty():
		next_pic.texture = Icons.tex("star", 84)
		next_name.text = tr("trees.all_done")
		next_to_go.text = ""
		next_star.visible = false
	else:
		for b in D.BAR_MARKS:
			if int(b.stars) < int(m.stars):
				_next_from = int(b.stars)
		_next_to = int(m.stars)
		next_pic.texture = Icons.tex(str(m.icon), NEXT_PIC)
		next_name.text = tr(str(m.name))
		next_to_go.text = tr("trees.to_go") % (_next_to - c.lifetime)
		next_star.visible = true
	next_bar.queue_redraw()


## One tree: a card with its coloured header (picture, name, owned count), then its ten
## nodes in two rows of five on a snaking track.
func _tree_card(t: Dictionary) -> void:
	var c = game.career
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", hud.menu_box(CARD_BG, 26, hud.HUD_INK, 3, hud.HUD_DEEP, 6))
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	trees_box.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	card.add_child(v)
	var head := PanelContainer.new()
	var hsb: StyleBoxFlat = hud.menu_box(t.color, 23, hud.HUD_INK, 0, Color(0, 0, 0, 0), 0)
	hsb.corner_radius_bottom_left = 0
	hsb.corner_radius_bottom_right = 0
	hsb.border_width_bottom = 3
	hsb.content_margin_left = 16
	hsb.content_margin_right = 14
	hsb.content_margin_top = 4
	hsb.content_margin_bottom = 4
	head.add_theme_stylebox_override("panel", hsb)
	v.add_child(head)
	var hh := HBoxContainer.new()
	hh.add_theme_constant_override("separation", 10)
	head.add_child(hh)
	hud.icon_rect(hh, str(t.icon), 40)
	var hn: Label = hud.hud_label(hh, 26, hud.HUD_CREAM)
	hn.text = tr(t.name)
	hn.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var cnt := PanelContainer.new()
	var csb: StyleBoxFlat = hud.menu_box(Color(0, 0, 0, 0.3), 999, hud.HUD_INK, 0, Color(0, 0, 0, 0), 0)
	csb.content_margin_left = 12
	csb.content_margin_right = 12
	cnt.add_theme_stylebox_override("panel", csb)
	cnt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hh.add_child(cnt)
	var hc: Label = hud.hud_label(cnt, 20, hud.HUD_CREAM)
	hc.text = "%d / %d" % [c.tree_count(t.id), t.nodes.size()]
	# The lane: a fixed-size area, centred in the card.
	var cc := CenterContainer.new()
	cc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(cc)
	var lane := Control.new()
	lane.custom_minimum_size = Vector2(CELL * PER_ROW, LANE_TOP + ROW + NODE + 14 + 36)
	lane.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cc.add_child(lane)
	var run := 0
	while run < t.nodes.size() and c.has(t.nodes[run].id):
		run += 1
	lane.draw.connect(_draw_track.bind(lane, t.nodes.size(), run))
	for k in t.nodes.size():
		_node(lane, t.nodes[k], k)


## Centre of node k in its lane: the first row left to right, the second right to left.
func _node_center(k: int) -> Vector2:
	var row := k / PER_ROW
	var col := k % PER_ROW
	if row % 2 == 1:
		col = PER_ROW - 1 - col
	return Vector2(CELL * (col + 0.5), LANE_TOP + NODE * 0.5 + ROW * row)


## The track through a tree's nodes as one polyline (straight rows, round turns), and the
## distance along it of every node.
func _track_path(n: int) -> Array:
	var pts := PackedVector2Array()
	var at := []
	var turn := 18.0  # corner radius of the turn
	var out := CELL * 0.5 - 18.0  # how far past the last node centre the turn swings
	for k in n:
		var p := _node_center(k)
		if not pts.is_empty() and k % PER_ROW == 0:
			# Turn from the end of the row above down into this row.
			var q: Vector2 = pts[pts.size() - 1]
			var side := 1.0 if (k / PER_ROW) % 2 == 1 else -1.0
			var x := q.x + side * out
			for i in 9:
				var a := -PI / 2 + PI / 2 * i / 8.0
				pts.append(Vector2(x - side * turn + side * turn * cos(a), q.y + turn + turn * sin(a)))
			for i in 9:
				var a := PI / 2 * i / 8.0
				pts.append(Vector2(x - side * turn + side * turn * cos(a), p.y - turn + turn * sin(a)))
		at.append(pts.size())
		pts.append(p)
	var dist := [0.0]
	for i in range(1, pts.size()):
		dist.append(dist[i - 1] + pts[i].distance_to(pts[i - 1]))
	var node_d := []
	for i in at:
		node_d.append(dist[i])
	return [pts, dist, node_d]


## Grey track behind the nodes, gold as far as owned in a row from the start (half way on
## to the next node).
func _draw_track(lane: Control, n: int, run: int) -> void:
	var path := _track_path(n)
	var pts: PackedVector2Array = path[0]
	var dist: Array = path[1]
	var node_d: Array = path[2]
	lane.draw_polyline(pts, hud.HUD_INK, 14.0, true)
	lane.draw_polyline(pts, TRACK, 8.0, true)
	if run <= 0:
		return
	var cut: float = node_d[run - 1] if run >= n else (node_d[run - 1] + node_d[run]) * 0.5
	var gold := PackedVector2Array([pts[0]])
	for i in range(1, pts.size()):
		if dist[i] <= cut:
			gold.append(pts[i])
		else:
			var f: float = (cut - dist[i - 1]) / maxf(dist[i] - dist[i - 1], 0.001)
			gold.append(pts[i - 1].lerp(pts[i], f))
			break
	if gold.size() > 1:
		lane.draw_polyline(gold, hud.HUD_GOLD, 8.0, true)


func _node(lane: Control, nd: Dictionary, k: int) -> void:
	var c = game.career
	var id: String = nd.id
	var block: String = c.unlock_block(id)
	var owned := block == "owned"
	var ready := block == "" or block == "stars"
	var ctr := _node_center(k)
	var x := ctr.x - NODE * 0.5
	var y := ctr.y - NODE * 0.5
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.icon = Icons.tex(str(nd.icon), NODE_PIC)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.tooltip_text = tr(nd.name)
	b.set_meta("node", id)
	b.set_meta("state", block)
	var bgc: Color = OWNED_BG if owned else (READY_BG if ready else LOCKED_BG)
	var rim: Color = hud.HUD_GOLD if owned else (GREEN if ready else hud.HUD_INK)
	var sel: bool = id == selected
	for st in ["normal", "hover", "pressed"]:
		var sb: StyleBoxFlat = hud.menu_box(bgc.lightened(0.08) if st == "hover" else bgc, int(NODE / 2), Color.WHITE if sel else rim,
			5 if sel or ready or owned else 3, hud.HUD_DEEP, 2 if st == "pressed" else 5)
		b.add_theme_stylebox_override(st, sb)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	if not owned and not ready:
		b.modulate = Color(1, 1, 1, 0.75)
	b.gui_input.connect(_node_input.bind(id))
	b.pressed.connect(_tap_node.bind(id))
	lane.add_child(b)
	b.custom_minimum_size = Vector2(NODE, NODE)
	b.position = Vector2(x, y)
	b.size = Vector2(NODE, NODE)
	buttons[id] = b
	# Corner badge: tick (owned), padlock (later) or nothing (ready).
	if owned or block == "before" or block == "soon":
		var dot := Panel.new()
		dot.add_theme_stylebox_override("panel", hud.menu_box(GREEN if owned else Color(0.35, 0.38, 0.5), 99, hud.HUD_INK, 2, Color(0, 0, 0, 0), 0))
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lane.add_child(dot)
		dot.position = Vector2(x + NODE - 24, y - 8)
		dot.size = Vector2(30, 30)
		var bi := TextureRect.new()
		bi.texture = Icons.tex("check" if owned else "lock", 22)
		bi.mouse_filter = Control.MOUSE_FILTER_IGNORE
		dot.add_child(bi)
		bi.position = Vector2(4, 4)
	# Price pill on the bottom edge of the node (or "Soon!").
	if not owned:
		var pill := PanelContainer.new()
		var psb: StyleBoxFlat = hud.menu_box(hud.HUD_GOLD if ready else Color(0.35, 0.38, 0.5), 999, hud.HUD_INK, 3, Color(0, 0, 0, 0), 0)
		psb.content_margin_left = 4
		psb.content_margin_right = 8
		pill.add_theme_stylebox_override("panel", psb)
		pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lane.add_child(pill)
		var pr := HBoxContainer.new()
		pr.add_theme_constant_override("separation", 1)
		pr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pill.add_child(pr)
		if block == "soon":
			var sl: Label = hud.hud_label(pr, 16, hud.HUD_CREAM)
			sl.text = tr("trees.soon")
		else:
			# The price behind a gold star, or "n to go" before a grey one: stars still missing.
			var left: int = c.node_left(id)
			if left == 0:
				hud.icon_rect(pr, "star", 18)
			var cl: Label = hud.hud_label(pr, 18, hud.MENU_INK if ready else hud.HUD_CREAM)
			cl.text = str(D.TREE_COSTS[k]) if left == 0 else tr("trees.to_go") % left
			pill.set_meta("price", cl.text)
			if left > 0:
				hud.icon_rect(pr, "star_empty", 18)
				psb.content_margin_left = 8
				psb.content_margin_right = 4
		var pw := pill.get_combined_minimum_size()
		pill.position = Vector2(ctr.x - pw.x * 0.5, y + NODE - pw.y * 0.5 + 2)
	# Its name under it.
	var nl: Label = hud.label(lane, 14)
	nl.text = tr(nd.name)
	nl.add_theme_font_size_override("font_size", _fit_words(nl, CELL - 8, 14))
	nl.add_theme_color_override("font_color", hud.HUD_CREAM if owned or ready else MUTED)
	nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nl.max_lines_visible = 2
	nl.add_theme_constant_override("line_spacing", -4)
	nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	nl.position = Vector2(ctr.x - CELL * 0.5, y + NODE + 14)
	nl.size = Vector2(CELL, 34)


## Font size for label l (at most `size`) at which its longest word fits `width`, so a
## long German word shrinks instead of breaking in the middle.
func _fit_words(l: Label, width: float, size: int) -> int:
	var font := l.get_theme_font("font")
	var sz := size
	for word in l.text.replace("-", "- ").split(" ", false):  # lines also break after a hyphen
		while sz > 10 and font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x > width:
			sz -= 1
	return sz


## The bottom card: the tapped node's picture, name, what it does and its Unlock button.
func _fill_detail() -> void:
	var info := D.tree_node(selected)
	if info.is_empty():
		return
	var nd: Dictionary = info.node
	detail_pic.texture = Icons.tex(str(nd.icon), DETAIL_PIC)
	detail_name.text = tr(nd.name)
	var block: String = game.career.unlock_block(selected)
	var left: int = game.career.node_left(selected) if block == "stars" or block == "before" else 0
	var why := {"owned": tr("trees.why.owned"), "soon": tr("trees.why.soon"), "before": tr("trees.why.before"),
		"stars": tr_n("trees.why.stars", "trees.why.stars", left) % left if left > 0 else ""}
	detail_desc.text = tr(nd.desc) + ("" if block == "" else "\n" + str(why[block]))
	var pick: bool = block == "owned" and selected in PICK_NODES
	unlock_button.disabled = block != "" and not pick
	# Owned: hidden but still taking its place, so the text keeps the same width
	# (Uniforms and Station styles: "Pick", it opens the Looks page).
	var hide: bool = block == "owned" and not pick
	unlock_button.modulate.a = 0.0 if hide else 1.0
	unlock_button.mouse_filter = Control.MOUSE_FILTER_IGNORE if hide else Control.MOUSE_FILTER_STOP
	if pick:
		unlock_button.text = tr("trees.pick")
	elif left > 0:
		unlock_button.text = tr("trees.to_go") % left
	else:
		unlock_button.text = tr("trees.unlock") % int(info.cost)
	unlock_button.icon = Icons.tex("looks" if pick else ("star_empty" if left > 0 else "star"), 52)
	# Longer words ("Freischalten  2") shrink to fit the pill: picture, gap and margins
	# take the rest of its width.
	var font: Font = hud.LOGO_FONT
	var room := UNLOCK_W - 52 - 14 - 22 - 34 - 8
	var fs := 38
	while fs > 22 and font.get_string_size(unlock_button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > room:
		fs -= 1
	unlock_button.add_theme_font_size_override("font_size", fs)
	unlock_button.set_meta("block", block)


func _unlock() -> void:
	if selected in PICK_NODES and game.career.has(selected):
		hud.looks.open()
		return
	if game.career.unlock(selected):
		game.audio.play_ui("unlock")
		if game.in_mission() and game.station != null and game.station.deco != null:
			game.station.deco.build_bought(selected)
		selected = _next_after(selected)
		_sig = ""
		refresh()


## After buying id: the next node in the same tree, so tapping Unlock again buys that
## one (the button stays under the finger). At the end of a tree: the first node that
## can be bought anywhere, else the first one not owned.
func _next_after(id: String) -> String:
	var info := D.tree_node(id)
	var nodes: Array = info.tree.nodes
	if info.k + 1 < nodes.size():
		return str(nodes[info.k + 1].id)
	for t in D.TREES:
		for nd in t.nodes:
			if game.career.unlock_block(nd.id) == "":
				return str(nd.id)
	return _first_open()
