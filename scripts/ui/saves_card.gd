extends RefCounted
## The main menu's Saves card for hud.gd: one card per save slot, side by side (number
## badge, vehicles, money, best score, when last played); Play and Delete (tap twice) on
## a used slot, New on an empty one (opens the New game card for that slot). Play asks
## first which shift to run (mode card: Mission or Endless), every time a save is loaded;
## the main menu's Play opens the same card for the active slot.
## Holds hud as `hud` (its panel, menu colours, widget helpers and tap-twice confirm) and
## main as `game`.

const D = preload("res://scripts/core/game_data.gd")
const Icons = preload("res://scripts/ui/icons.gd")

var hud: CanvasLayer
var game: Node
var row: HBoxContainer     # the slot cards
var sig_seen := ""         # slots as last drawn: rebuild only when they change
var mode_panel: PanelContainer  # Play on a slot: Mission or Endless
var mode_buttons: Array[Button] = []  # [Mission, Endless]


## hud.setup(g) sets game before the card is built.
func _init(h: CanvasLayer) -> void:
	hud = h


## Saves: three slot cards side by side.
func build() -> void:
	var made: Array = hud.menu_card(tr("saves.title"), "saves", 980, 560)
	hud.saves_panel = made[0]
	row = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 18)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	(made[1] as VBoxContainer).add_child(row)
	_build_mode()


## The mode card: two big picture tiles, Mission and Endless; a tap starts the shift.
func _build_mode() -> void:
	var made: Array = hud.menu_card(tr("saves.mode_title"), "play", 720, 400)
	mode_panel = made[0]
	var r := HBoxContainer.new()
	r.alignment = BoxContainer.ALIGNMENT_CENTER
	r.add_theme_constant_override("separation", 24)
	r.size_flags_vertical = Control.SIZE_EXPAND_FILL
	(made[1] as VBoxContainer).add_child(r)
	mode_buttons.clear()
	for m in [["mission", "setup.shift.mission"], ["endless", "setup.shift.endless"]]:
		var b := Button.new()
		b.text = tr(m[1])
		b.icon = Icons.tex(m[0], 112)
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.custom_minimum_size = Vector2(300, 250)
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 22)
		var endless: bool = m[0] == "endless"
		b.pressed.connect(func(): pick_mode(endless))
		r.add_child(b)
		mode_buttons.append(b)


## Play on slot k (or the main menu's Play, the active slot): load it, then ask Mission or
## Endless (the slot's last pick framed).
func ask_mode(k: int) -> void:
	game.use_slot(k)
	hud.close_cards()
	for i in mode_buttons.size():
		var picked: bool = (i == 1) == game.endless
		var col: Color = hud.MENU_RED if picked else hud.MENU_LINE
		for st in ["normal", "hover", "pressed"]:
			var fill: Color = Color(1.0, 0.97, 0.92) if st == "hover" else Color.WHITE
			mode_buttons[i].add_theme_stylebox_override(st, hud.menu_box(fill, 20, col, 5 if picked else 2, hud.MENU_SHADE, 2 if st == "pressed" else 5))
	mode_panel.visible = true
	hud.card_shown(true)


## Mission or Endless picked: kept for the slot, and the shift starts.
func pick_mode(endless: bool) -> void:
	game.set_endless(endless)
	hud.close_cards()
	hud.play_quick()


func open() -> void:
	hud.close_cards()
	sig_seen = ""
	hud.saves_panel.visible = true
	hud.card_shown(true)
	refresh()


## One card per slot: number badge, vehicles, money, best score, when last played;
## Play and Delete (tap twice) on a used slot, New on an empty one.
func refresh() -> void:
	if hud.saves_panel == null or not hud.saves_panel.visible:
		return
	var sv = game.saves
	var sig := "%d|%s" % [sv.active, hud.confirm_sig()]
	for k in range(1, sv.SLOTS + 1):
		sig += "|" + str(sv.slot_info(k))
	if sig == sig_seen:
		return
	sig_seen = sig
	for ch in row.get_children():
		ch.queue_free()
	for k in range(1, sv.SLOTS + 1):
		var info: Dictionary = sv.slot_info(k)
		var on: bool = k == sv.active
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(290, 400)
		var cs: StyleBoxFlat = hud.menu_box(Color.WHITE, 20, Icons.SLOT_COLORS[k - 1] if on else Color(0.9, 0.84, 0.75), 5 if on else 2, hud.MENU_SHADE, 5)
		cs.set_content_margin_all(14)
		card.add_theme_stylebox_override("panel", cs)
		row.add_child(card)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 10)
		card.add_child(v)
		var badge: TextureRect = hud.icon_rect(v, "slot_%d" % k, 72)
		badge.custom_minimum_size = Vector2(72, 72)
		if not info.used:
			var nb := Button.new()
			nb.text = tr("saves.new")
			nb.icon = Icons.tex("build", 64)
			nb.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			nb.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
			nb.custom_minimum_size = Vector2(0, 200)
			nb.size_flags_vertical = Control.SIZE_EXPAND_FILL
			nb.add_theme_font_size_override("font_size", 24)
			nb.focus_mode = Control.FOCUS_NONE
			nb.pressed.connect(func(): hud.setup_card.open_setup(k))
			v.add_child(nb)
			continue
		var vr := HFlowContainer.new()
		vr.add_theme_constant_override("h_separation", 4)
		v.add_child(vr)
		for kind in info.bays:
			if str(kind) != "":
				hud.icon_rect(vr, str(kind), 40)
		hud.label(v, 24).text = "$%s" % D.num(int(info.bank))
		var best_row := HBoxContainer.new()
		best_row.add_theme_constant_override("separation", 6)
		v.add_child(best_row)
		hud.icon_rect(best_row, "trophy", 32)
		hud.label(best_row, 20).text = D.num(int(info.best))
		var when: Label = hud.label(v, 15)
		when.text = game.saves.when_text(int(info.last_played))
		when.add_theme_color_override("font_color", Color(0.45, 0.38, 0.32))
		var sp := Control.new()
		sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
		v.add_child(sp)
		var bh := HBoxContainer.new()
		bh.add_theme_constant_override("separation", 8)
		v.add_child(bh)
		var play := Button.new()
		play.text = tr("saves.play")
		play.icon = Icons.tex("play", 32)
		play.custom_minimum_size = Vector2(0, 64)
		play.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		play.focus_mode = Control.FOCUS_NONE
		play.add_theme_font_size_override("font_size", 24)
		play.add_theme_color_override("font_color", Color.WHITE)
		play.add_theme_color_override("font_hover_color", Color.WHITE)
		for st in ["normal", "hover", "pressed"]:
			play.add_theme_stylebox_override(st, hud.menu_box(hud.MENU_RED.lightened(0.1) if st == "hover" else hud.MENU_RED, 16, hud.MENU_RED, 0, hud.MENU_RED_DARK, 2 if st == "pressed" else 5))
		play.pressed.connect(func(): ask_mode(k))
		bh.add_child(play)
		var del := Button.new()
		del.icon = Icons.tex("trash", 32)
		del.custom_minimum_size = Vector2(64, 64)
		del.focus_mode = Control.FOCUS_NONE
		del.tooltip_text = tr("saves.delete")
		var key := "del%d" % k
		if hud.confirm_pending(key):
			del.text = tr("saves.sure")
			del.modulate = Color(1.0, 0.75, 0.4)
		del.pressed.connect(func():
			if hud.confirm_pending(key):
				hud.confirm_key = ""
				game.delete_slot(k)
				if k == game.saves.active:
					hud.restart_menu_city()
			else:
				hud.confirm_key = key
				hud.confirm_ms = Time.get_ticks_msec()
			sig_seen = ""
			refresh())
		bh.add_child(del)
