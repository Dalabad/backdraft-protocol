extends Control
## Skill tree page. Back button, "Skill trees", the wallet and a
## small big bar on top; three rows (Incidents, Crew, Decoration), ten picture nodes
## each, left to right along a track that fills gold as far as they are owned. Node
## looks: owned = gold rim and a green tick; next to buy = green glow; later = grey with
## a padlock; not in the game yet = "Soon!". Its price in stars sits under it.
## Tapping a node shows its card at the bottom: picture, name, what it does, Unlock.
## Opened from the end card, from the Station card in the menu and from the menu sheet
## during a shift (the game pauses while it is open; decorations bought then go up on the
## station at once). The Looks button (and
## "Pick" on the owned Uniforms / Station styles card) opens the Looks page (looks.gd).

const D = preload("res://scripts/core/game_data.gd")
const Icons = preload("res://scripts/ui/icons.gd")
const BigBarScript = preload("res://scripts/ui/big_bar.gd")

const NODE := 96.0     # node button size
const CELL := 133.0    # node column width
const OWNED_BG := Color(1.0, 0.92, 0.6)
const READY_BG := Color(0.82, 0.96, 0.78)
const LOCKED_BG := Color(0.23, 0.27, 0.4)
const GREEN := Color(0.18, 0.6, 0.23)

var hud: Node
var game: Node
var wallet_label: Label
var bar: Control
var rows_box: VBoxContainer
var buttons := {}  # node id -> Button
var selected := ""
var detail_pic: TextureRect
var detail_name: Label
var detail_desc: Label
var unlock_button: Button
var unlock_cost: Label
## Owned nodes whose card button opens the Looks page instead of buying.
const PICK_NODES := ["uniforms", "paint"]
var _sig := ""
var _was_paused := false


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
	v.add_theme_constant_override("separation", 10)
	add_child(v)
	hud.place(v, 0, 0, 1, 1, 32, 20, -32, -20)
	# Top: back, title, wallet, small big bar.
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
	var t: Label = hud.hud_label(top, 46, hud.HUD_GOLD)
	t.text = tr("shift_done.skill_trees")
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var chip := _chip(top)
	hud.icon_rect(chip.get_child(0), "star", 40)
	wallet_label = hud.hud_label(chip.get_child(0), 34, hud.HUD_CREAM)
	wallet_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(sp)
	bar = BigBarScript.new()
	bar.custom_minimum_size = Vector2(560, 0)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(bar)
	# The three trees.
	rows_box = VBoxContainer.new()
	rows_box.add_theme_constant_override("separation", 6)
	rows_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(rows_box)
	# The tapped node's card.
	var card := PanelContainer.new()
	var csb: StyleBoxFlat = hud.menu_box(Color(1.0, 0.97, 0.93, 0.97), 28, hud.HUD_INK, 3, hud.HUD_DEEP, 6)
	csb.content_margin_left = 24
	csb.content_margin_right = 24
	csb.content_margin_top = 12
	csb.content_margin_bottom = 12
	card.add_theme_stylebox_override("panel", csb)
	v.add_child(card)
	var ch := HBoxContainer.new()
	ch.add_theme_constant_override("separation", 24)
	card.add_child(ch)
	detail_pic = TextureRect.new()
	detail_pic.custom_minimum_size = Vector2(100, 100)
	detail_pic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	detail_pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ch.add_child(detail_pic)
	var dv := VBoxContainer.new()
	dv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dv.alignment = BoxContainer.ALIGNMENT_CENTER
	ch.add_child(dv)
	detail_name = hud.hud_label(dv, 34, hud.MENU_RED)
	detail_desc = hud.label(dv, 20)
	detail_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Fixed size: the card never jumps with longer or shorter text (3 lines fit).
	detail_desc.max_lines_visible = 3
	detail_desc.custom_minimum_size.y = 84
	detail_desc.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	card.custom_minimum_size.y = 160
	unlock_button = hud.pill_button(ch, "star", "Unlock", Color(0.3, 0.7, 0.32), Color(0.1, 0.37, 0.14), 290, _unlock)
	unlock_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for st in ["disabled"]:
		unlock_button.add_theme_stylebox_override(st, hud.menu_box(Color(0.6, 0.62, 0.68), 999, hud.HUD_INK, 3, hud.HUD_DEEP, 3))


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


func open() -> void:
	if not visible and game.in_mission():
		_was_paused = game.paused
		game.paused = true
	_sig = ""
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


func refresh() -> void:
	var c = game.career
	var sig := "%d|%d|%s|%s" % [c.lifetime, c.spent, ",".join(c.nodes), selected]
	if sig == _sig:
		return
	_sig = sig
	wallet_label.text = D.num(c.wallet())
	bar.setup(c.lifetime, c.lifetime, true)
	for r in rows_box.get_children():
		rows_box.remove_child(r)
		r.queue_free()
	buttons.clear()
	for t in D.TREES:
		_tree_row(t)
	_fill_detail()


func _process(_d: float) -> void:
	if visible:
		refresh()


## One tree: its coloured header tile, then the track and its ten nodes.
func _tree_row(t: Dictionary) -> void:
	var c = game.career
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows_box.add_child(row)
	var head := PanelContainer.new()
	head.add_theme_stylebox_override("panel", hud.menu_box(t.color, 24, hud.HUD_INK, 3, hud.HUD_DEEP, 6))
	head.custom_minimum_size = Vector2(190, 124)
	head.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(head)
	var hv := VBoxContainer.new()
	hv.alignment = BoxContainer.ALIGNMENT_CENTER
	hv.add_theme_constant_override("separation", 0)
	head.add_child(hv)
	var hi: TextureRect = hud.icon_rect(hv, str(t.icon), 50)
	hi.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var hn: Label = hud.hud_label(hv, 26, hud.HUD_CREAM)
	hn.text = tr(t.name)
	hn.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var hc: Label = hud.label(hv, 15)
	hc.text = "%d / %d" % [c.tree_count(t.id), t.nodes.size()]
	hc.add_theme_color_override("font_color", hud.HUD_CREAM)
	hc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# Track behind the nodes: grey, gold as far as owned in a row from the start.
	var lane := Control.new()
	lane.custom_minimum_size = Vector2(CELL * t.nodes.size(), 150)
	lane.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(lane)
	var run := 0
	while run < t.nodes.size() and c.has(t.nodes[run].id):
		run += 1
	var track := Panel.new()
	track.add_theme_stylebox_override("panel", hud.menu_box(Color(0.16, 0.2, 0.34), 4, hud.HUD_INK, 2, Color(0, 0, 0, 0), 0))
	track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lane.add_child(track)
	track.position = Vector2(CELL * 0.5, 4 + NODE * 0.5 - 5)
	track.size = Vector2(CELL * (t.nodes.size() - 1), 10)
	if run > 0:
		var fill := Panel.new()
		fill.add_theme_stylebox_override("panel", hud.menu_box(hud.HUD_GOLD, 4, hud.HUD_INK, 2, Color(0, 0, 0, 0), 0))
		fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lane.add_child(fill)
		fill.position = track.position
		fill.size = Vector2(CELL * minf(run - 0.5, t.nodes.size() - 1), 10)
	for k in t.nodes.size():
		_node(lane, t.nodes[k], k)


func _node(lane: Control, nd: Dictionary, k: int) -> void:
	var c = game.career
	var id: String = nd.id
	var block: String = c.unlock_block(id)
	var owned := block == "owned"
	var ready := block == "" or block == "stars"
	var x := CELL * k + (CELL - NODE) * 0.5
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.icon = Icons.tex(str(nd.icon), 58)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.tooltip_text = tr(nd.name)
	b.set_meta("node", id)
	b.set_meta("state", block)
	var bgc: Color = OWNED_BG if owned else (READY_BG if ready else LOCKED_BG)
	var rim: Color = hud.HUD_GOLD if owned else (GREEN if ready else hud.HUD_INK)
	var sel: bool = id == selected
	for st in ["normal", "hover", "pressed"]:
		var sb: StyleBoxFlat = hud.menu_box(bgc.lightened(0.08) if st == "hover" else bgc, int(NODE / 2), Color.WHITE if sel else rim,
			6 if sel or ready or owned else 3, hud.HUD_DEEP, 2 if st == "pressed" else 5)
		b.add_theme_stylebox_override(st, sb)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	if not owned and not ready:
		b.modulate = Color(1, 1, 1, 0.75)
	b.pressed.connect(select.bind(id))
	lane.add_child(b)
	b.custom_minimum_size = Vector2(NODE, NODE)
	b.position = Vector2(x, 4)
	b.size = Vector2(NODE, NODE)
	buttons[id] = b
	# Corner badge: tick (owned), padlock (later) or nothing (ready).
	if owned or block == "before" or block == "soon":
		var bi := TextureRect.new()
		bi.texture = Icons.tex("check" if owned else "lock", 26)
		bi.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var dot := Panel.new()
		dot.add_theme_stylebox_override("panel", hud.menu_box(GREEN if owned else Color(0.35, 0.38, 0.5), 99, hud.HUD_INK, 2, Color(0, 0, 0, 0), 0))
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lane.add_child(dot)
		dot.position = Vector2(x + NODE - 30, 0)
		dot.size = Vector2(34, 34)
		dot.add_child(bi)
		bi.position = Vector2(4, 4)
	# Under it: price (or "Soon!"), then its name.
	var under := VBoxContainer.new()
	under.add_theme_constant_override("separation", -2)
	under.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lane.add_child(under)
	under.position = Vector2(CELL * k, NODE + 8)
	under.size = Vector2(CELL, 40)
	if not owned:
		var pr := HBoxContainer.new()
		pr.alignment = BoxContainer.ALIGNMENT_CENTER
		pr.add_theme_constant_override("separation", 2)
		pr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		under.add_child(pr)
		if block == "soon":
			var sl: Label = hud.hud_label(pr, 18, Color(0.6, 0.65, 0.78))
			sl.text = tr("trees.soon")
		else:
			hud.icon_rect(pr, "star", 20)
			var cl: Label = hud.hud_label(pr, 20, hud.HUD_GOLD if ready else Color(0.6, 0.65, 0.78))
			cl.text = str(D.TREE_COSTS[k])
	var nl: Label = hud.label(under, 14)
	nl.text = tr(nd.name)
	nl.add_theme_color_override("font_color", hud.HUD_CREAM if owned or ready else Color(0.6, 0.65, 0.78))
	nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


## The bottom card: the tapped node's picture, name, what it does and its Unlock button.
func _fill_detail() -> void:
	var info := D.tree_node(selected)
	if info.is_empty():
		return
	var nd: Dictionary = info.node
	detail_pic.texture = Icons.tex(str(nd.icon), 92)
	detail_name.text = tr(nd.name)
	var block: String = game.career.unlock_block(selected)
	var why := {"owned": tr("trees.why.owned"), "soon": tr("trees.why.soon"), "before": tr("trees.why.before"),
		"stars": tr("trees.why.stars")}
	detail_desc.text = tr(nd.desc) + ("" if block == "" else "\n" + str(why[block]))
	var pick: bool = block == "owned" and selected in PICK_NODES
	unlock_button.disabled = block != "" and not pick
	# Owned: hidden but still taking its place, so the text keeps the same width
	# (Uniforms and Station styles: "Pick", it opens the Looks page).
	var hide: bool = block == "owned" and not pick
	unlock_button.modulate.a = 0.0 if hide else 1.0
	unlock_button.mouse_filter = Control.MOUSE_FILTER_IGNORE if hide else Control.MOUSE_FILTER_STOP
	unlock_button.text = tr("trees.pick") if pick else tr("trees.unlock") % int(info.cost)
	unlock_button.icon = Icons.tex("looks" if pick else "star", 52)
	unlock_button.set_meta("block", block)


func _unlock() -> void:
	if selected in PICK_NODES and game.career.has(selected):
		hud.looks.open()
		return
	if game.career.unlock(selected):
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
