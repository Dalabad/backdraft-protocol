extends RefCounted
## The mission failed card for hud.gd: dim screen, navy card with a helmet
## badge, the two limits as picture tiles, a small stats strip and big Again / Menu
## buttons. Built once by build(), filled by show().
## Holds hud as `hud` (colours, widget helpers, the star row) and main as `game`. hud
## keeps fail_panel, which it shows and hides.

const D = preload("res://scripts/core/game_data.gd")
const Icons = preload("res://scripts/ui/icons.gd")

var hud: CanvasLayer
var game: Node
var star_row: HBoxContainer
var tiles: HBoxContainer
var stats: HBoxContainer
var again: Button
var menu: Button


func _init(h: CanvasLayer) -> void:
	hud = h


## Mission failed card. Built once, filled by show.
func build() -> void:
	hud.fail_panel = Control.new()
	hud.fail_panel.theme = hud._menu_theme()
	hud.root.add_child(hud.fail_panel)
	hud._place(hud.fail_panel, 0, 0, 1, 1, 0, 0, 0, 0)
	hud.fail_panel.visible = false
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.05, 0.12, 0.62)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP  # the town behind can't be tapped
	hud.fail_panel.add_child(dim)
	hud._place(dim, 0, 0, 1, 1, 0, 0, 0, 0)
	var card := PanelContainer.new()
	var sb: StyleBoxFlat = hud._menu_box(hud.HUD_NAVY, 36, hud.HUD_GOLD, 4, hud.HUD_DEEP, 8)
	sb.content_margin_left = 48
	sb.content_margin_right = 48
	sb.content_margin_top = 76
	sb.content_margin_bottom = 40
	card.add_theme_stylebox_override("panel", sb)
	hud.fail_panel.add_child(card)
	hud._place(card, 0.5, 0.5, 0.5, 0.5, -390, -300, 390, 270)
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card.grow_vertical = Control.GROW_DIRECTION_END  # the top stays under the helmet badge
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 22)
	card.add_child(v)
	var title: Label = hud._hud_label(v, 64, hud.HUD_GOLD)
	title.text = "Oh no!"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var sub: Label = hud._label(v, 22)
	sub.text = "The fire won this time. Let's try again!"
	sub.add_theme_color_override("font_color", Color(0.85, 0.88, 1.0))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	star_row = hud._star_row(v)
	tiles = HBoxContainer.new()
	tiles.alignment = BoxContainer.ALIGNMENT_CENTER
	tiles.add_theme_constant_override("separation", 28)
	v.add_child(tiles)
	stats = HBoxContainer.new()
	stats.alignment = BoxContainer.ALIGNMENT_CENTER
	stats.add_theme_constant_override("separation", 36)
	v.add_child(stats)
	var bh := HBoxContainer.new()
	bh.alignment = BoxContainer.ALIGNMENT_CENTER
	bh.add_theme_constant_override("separation", 24)
	v.add_child(bh)
	again = hud._pill_button(bh, "retry", "Again", Color(0.3, 0.7, 0.32), Color(0.1, 0.37, 0.14), 300,
		func(): game.start_mission(game.difficulty, -1))
	menu = hud._pill_button(bh, "house", "Menu", hud.HUD_NAVY_LIGHT, hud.HUD_DEEP, 220, hud.show_menu)
	# Helmet badge on the top edge, half over the rim.
	var badge := Panel.new()
	badge.add_theme_stylebox_override("panel", hud._menu_box(hud.HUD_CREAM, 60, hud.HUD_GOLD, 5, hud.HUD_DEEP, 6))
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.fail_panel.add_child(badge)
	hud._place(badge, 0.5, 0.5, 0.5, 0.5, -60, -360, 60, -240)
	var helm := TextureRect.new()
	helm.texture = hud.LOGO_HELMET
	helm.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	helm.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	badge.add_child(helm)
	hud._place(helm, 0, 0, 1, 1, 16, 18, -16, -14)


## Fills and shows the mission failed card: people lost and buildings lost against the
## difficulty's limits (the one that ran out glows red with a "!"), then saved, fires
## out and the score.
func show(score: int) -> void:
	var cfg: Dictionary = D.DIFFICULTY[game.difficulty]
	for c in tiles.get_children() + stats.get_children():
		c.queue_free()
		c.get_parent().remove_child(c)
	_tile(game.victims_lost, int(cfg.max_victims_lost), "lost", "person")
	_tile(game.buildings_lost, int(cfg.max_buildings_lost), "burnt", "house")
	for st in [["saved", game.victims_saved], ["fires_out", game.tiles_extinguished], ["trophy", score]]:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 8)
		h.set_meta("icon", st[0])
		stats.add_child(h)
		var ic := TextureRect.new()
		ic.texture = Icons.tex(st[0], 38)
		h.add_child(ic)
		var l: Label = hud._hud_label(h, 30, Color.WHITE)
		l.text = D.num(int(st[1]))
	hud._fill_stars(star_row)
	hud.fail_panel.visible = true
	# Stars from a lost shift can pass a mark too: its card comes after a moment.
	var marks: Array = game.career.marks_between(game.career.lifetime_at_start, game.career.lifetime)
	if not marks.is_empty():
		var tw: Tween = hud.fail_panel.create_tween()
		tw.tween_interval(1.2)
		tw.tween_callback(hud.unlock_card.show_marks.bind(marks))


## One limit tile: `limit` pictures, the first `lost` of them in the lost look, the rest
## faded; "lost / limit" under them. Full: red rim and a "!" in the corner.
func _tile(lost: int, limit: int, icon: String, spare: String) -> void:
	var full := lost >= limit
	# A plain Control holds the tile, so the "!" can sit over its corner.
	var holder := Control.new()
	holder.set_meta("full", full)
	tiles.add_child(holder)
	var tile := PanelContainer.new()
	var sb: StyleBoxFlat = hud._menu_box(Color(1.0, 0.35, 0.29, 0.18) if full else Color(1, 1, 1, 0.08), 22,
		Color(1.0, 0.35, 0.29) if full else hud.HUD_INK, 4 if full else 3, hud.HUD_DEEP, 0)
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
	var l: Label = hud._hud_label(v, 34, Color(1.0, 0.55, 0.5) if full else Color.WHITE)
	l.text = "%d / %d" % [mini(lost, limit), limit]
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var ms := tile.get_combined_minimum_size()
	holder.custom_minimum_size = ms
	hud._place(tile, 0, 0, 1, 1, 0, 0, 0, 0)
	if full:
		var bang := Label.new()
		bang.text = "!"
		bang.add_theme_font_override("font", hud.LOGO_FONT)
		bang.add_theme_font_size_override("font_size", 28)
		bang.add_theme_color_override("font_color", Color.WHITE)
		bang.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		bang.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		bang.add_theme_stylebox_override("normal", hud._menu_box(Color(1.0, 0.23, 0.19), 20, hud.HUD_INK, 3, hud.HUD_DEEP, 0))
		holder.add_child(bang)
		hud._place(bang, 1, 0, 1, 0, -26, -16, 14, 24)
