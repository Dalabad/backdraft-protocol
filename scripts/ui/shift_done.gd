extends Control
## Shift done card, shown when a shift is won or an
## endless shift is ended. Normal shift: four goal tiles whose stars pop in one by one
## (missed ones stay grey). Endless: one tile per 5-minute block with its stars, plus the
## unfinished block ("2 min short"); a long shift gets small tiles in two rows, and pages
## with arrow buttons when those are full. Then "+N", the lifetime total, and the big bar
## filling from where it was before the shift. Buttons: Next shift, Skill trees
## (with the wallet), Menu. A lost shift has its own card (fail_card.gd).

const D = preload("res://scripts/core/game_data.gd")
const Icons = preload("res://scripts/ui/icons.gd")
const BigBarScript = preload("res://scripts/ui/big_bar.gd")

const GOALS := {
	"heart": ["heart", "heart", "shift_done.goal.nobody_lost"],
	"house": ["house", "burnt", "shift_done.goal.no_house_lost"],
	"clock": ["clock", "clock", "shift_done.goal.fast"],
	"shift": ["station", "station", "shift_done.goal.shift_done"],
}  # goal -> [picture when met, picture when missed, words]
const POP_START := 0.35  # s before the first star pops in
const POP_GAP := 0.35    # s between stars
const POP_PITCH := [1.0, 1.125, 1.25, 1.5]  # each star sounds higher: D, E, F sharp, A
const TILE_W := 176.0
const TILE_H := 200.0
## Endless: up to BIG_TILES blocks on full tiles; more on small ones, PAGE_COLS x PAGE_ROWS a
## page (the two rows are as high as one full tile, so the card keeps its height).
const BIG_TILES := 4
const SMALL_W := 152.0
const SMALL_H := 94.0
const PAGE_COLS := 5
const PAGE_ROWS := 2
const PAGE_GAP := 12

var hud: Node
var game: Node
var title: Label
var tiles: GridContainer
var prev_button: Button  # endless: the page of blocks before ...
var more_button: Button  # ... and after the one shown
var page := 0
var _small := false      # tiles are built small (many blocks)
var plus_label: Label
var total_label: Label
var cap_label: Label   # endless: "at most 8 a shift" once the cap is reached
var legend: HBoxContainer  # endless: how its stars are earned
var score_label: Label
var bar: Control  # big_bar.gd
var next_button: Button
var trees_button: Button  # opens the skill trees; shows the wallet
var menu_button: Button
var _tween: Tween


func setup(h: Node, g: Node) -> void:
	hud = h
	game = g
	theme = hud.menu_theme()
	hud.place(self, 0, 0, 1, 1, 0, 0, 0, 0)
	visible = false
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.05, 0.12, 0.62)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP  # the town behind can't be tapped
	add_child(dim)
	hud.place(dim, 0, 0, 1, 1, 0, 0, 0, 0)
	var card := PanelContainer.new()
	var sb: StyleBoxFlat = hud.menu_box(hud.HUD_NAVY, 36, hud.HUD_GOLD, 4, hud.HUD_DEEP, 8)
	sb.content_margin_left = 50
	sb.content_margin_right = 50
	sb.content_margin_top = 72
	sb.content_margin_bottom = 34
	card.add_theme_stylebox_override("panel", sb)
	add_child(card)
	hud.place(card, 0.5, 0.5, 0.5, 0.5, -470, -360, 470, 360)
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card.grow_vertical = Control.GROW_DIRECTION_END  # the top stays under the helmet badge
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 18)
	card.add_child(v)
	title = hud.hud_label(v, 58, hud.HUD_GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# Endless: how the stars are earned, in pictures and short words.
	legend = HBoxContainer.new()
	legend.alignment = BoxContainer.ALIGNMENT_CENTER
	legend.add_theme_constant_override("separation", 8)
	v.add_child(legend)
	for part in [["clock", tr("shift_done.legend.minutes")], ["heart", tr("shift_done.legend.nobody_lost")]]:
		hud.icon_rect(legend, "star", 30)
		hud.icon_rect(legend, part[0], 30)
		var ll: Label = hud.label(legend, 20)
		ll.text = part[1] + ("     " if part[0] == "clock" else "")
		ll.add_theme_color_override("font_color", Color(0.87, 0.9, 1.0))
		ll.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var pager := _hrow(v, 14)
	prev_button = hud.play_controls.round_button(pager, "back", 64, hud.HUD_NAVY_LIGHT, func(): show_page(page - 1), tr("shift_done.earlier"))
	tiles = GridContainer.new()
	tiles.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pager.add_child(tiles)
	more_button = hud.play_controls.round_button(pager, "next", 64, hud.HUD_NAVY_LIGHT, func(): show_page(page + 1), tr("shift_done.later"))
	# "+3 ★ this shift    Total: 17 ★    🏆 26.804  Best 29.692"
	var sum := HBoxContainer.new()
	sum.alignment = BoxContainer.ALIGNMENT_CENTER
	sum.add_theme_constant_override("separation", 14)
	v.add_child(sum)
	var chip := PanelContainer.new()
	var csb: StyleBoxFlat = hud.menu_box(hud.HUD_DEEP, 999, hud.HUD_INK, 3, Color(0, 0, 0, 0), 0)
	csb.content_margin_left = 16
	csb.content_margin_right = 14
	csb.content_margin_top = 2
	csb.content_margin_bottom = 2
	chip.add_theme_stylebox_override("panel", csb)
	sum.add_child(chip)
	var ch := HBoxContainer.new()
	ch.add_theme_constant_override("separation", 6)
	chip.add_child(ch)
	plus_label = hud.hud_label(ch, 32, hud.HUD_GOLD)
	plus_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hud.icon_rect(ch, "star", 34)
	var this_shift: Label = hud.label(ch, 20)
	this_shift.text = tr("shift_done.this_shift")
	this_shift.add_theme_color_override("font_color", Color(0.87, 0.9, 1.0))
	this_shift.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cap_label = hud.label(sum, 16)
	cap_label.add_theme_color_override("font_color", Color(0.6, 0.65, 0.78))
	cap_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	total_label = hud.label(sum, 20)
	total_label.add_theme_color_override("font_color", Color(0.87, 0.9, 1.0))
	total_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hud.icon_rect(sum, "star", 26)
	hud.icon_rect(sum, "trophy", 26)
	score_label = hud.label(sum, 20)
	score_label.add_theme_color_override("font_color", Color(0.87, 0.9, 1.0))
	score_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bar = BigBarScript.new()
	bar.custom_minimum_size = Vector2(800, 0)
	bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(bar)
	var bh := HBoxContainer.new()
	bh.alignment = BoxContainer.ALIGNMENT_CENTER
	bh.add_theme_constant_override("separation", 18)
	v.add_child(bh)
	next_button = hud.pill_button(bh, "next", tr("shift_done.next_shift"), Color(0.3, 0.7, 0.32), Color(0.1, 0.37, 0.14), 300,
		func(): game.start_mission(game.difficulty, -1))
	trees_button = hud.pill_button(bh, "trophy", tr("shift_done.skill_trees"), Color(0.93, 0.6, 0.12), Color(0.55, 0.32, 0.0), 330,
		func(): hud.skill_trees.open())
	hud.star_badge(trees_button, Vector2(30, 6), false)
	menu_button = hud.pill_button(bh, "home", tr("controls.menu"), hud.HUD_NAVY_LIGHT, hud.HUD_DEEP, 220, hud.show_menu)
	# Helmet badge on the top edge, half over the rim (as on the fail card).
	var badge := Panel.new()
	badge.add_theme_stylebox_override("panel", hud.menu_box(hud.HUD_CREAM, 60, hud.HUD_GOLD, 5, hud.HUD_DEEP, 6))
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(badge)
	hud.place(badge, 0.5, 0.5, 0.5, 0.5, -60, -420, 60, -300)
	var helm := TextureRect.new()
	helm.texture = hud.LOGO_HELMET
	helm.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	helm.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	badge.add_child(helm)
	hud.place(helm, 0, 0, 1, 1, 16, 18, -16, -14)


## The skill trees button shows the stars left to spend (again after the skill trees page closes).
func refresh_wallet() -> void:
	trees_button.text = tr("shift_done.skill_trees_wallet") % D.num(game.career.wallet())


## Fill and show the card for the shift that just ended; stars pop in, then the bar fills.
func show_for(score: int, best: int) -> void:
	for c in tiles.get_children():
		tiles.remove_child(c)
		c.queue_free()
	var c = game.career
	var stars: Array[TextureRect] = []
	var earned := 0
	_small = false
	if game.endless:
		title.text = tr("shift_done.title.endless") % int(game.play_time / 60.0)
		earned = c.shift_stars
		stars = _endless_tiles(c)
		plus_label.text = "+%s" % D.num(earned)
	else:
		title.text = tr("shift_done.title.done")
		earned = game.last_stars.size()
		for g in D.STAR_GOALS:
			var s := _goal_tile(g, g in game.last_stars)
			if s:
				stars.append(s)
		plus_label.text = "+%s" % D.num(earned)
	_lay_out_tiles()
	legend.visible = game.endless
	cap_label.visible = game.endless and earned >= D.ENDLESS_STAR_CAP
	cap_label.text = tr("shift_done.star_cap") % D.ENDLESS_STAR_CAP
	total_label.text = tr("shift_done.total") % D.num(c.lifetime)
	score_label.text = tr("shift_done.score") % [D.num(score), D.num(best)]
	refresh_wallet()
	bar.setup(c.lifetime, c.lifetime_at_start)
	visible = true
	# Stars pop in one by one, then the new stars fill the bar.
	if _tween:
		_tween.kill()
		_tween = null
	if not stars.is_empty():
		_tween = create_tween()
	for k in stars.size():
		var s := stars[k]
		s.scale = Vector2.ZERO
		_tween.tween_property(s, "scale", Vector2.ONE, 0.3).set_delay(POP_START if k == 0 else POP_GAP - 0.3) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_tween.parallel().tween_callback(game.audio.play_ui.bind("star", -4.0, POP_PITCH[mini(k, POP_PITCH.size() - 1)])) \
			.set_delay(POP_START if k == 0 else POP_GAP - 0.3)
	var wait := POP_START + stars.size() * POP_GAP + 0.2
	var fill: Tween = bar.fill_to(c.lifetime, wait, 1.0)
	# Then a "NEW!" card for every mark the bar passed.
	var marks: Array = c.marks_between(c.lifetime_at_start, c.lifetime)
	if not marks.is_empty():
		fill.tween_interval(0.4)
		fill.tween_callback(hud.unlock_card.show_marks.bind(marks))


## Columns and spacing for the tiles just built, and the first page of them (it holds every
## star: the cap is reached within its blocks).
func _lay_out_tiles() -> void:
	var gap := PAGE_GAP if _small else 20
	tiles.columns = PAGE_COLS if _small else maxi(1, tiles.get_child_count())
	tiles.add_theme_constant_override("h_separation", gap)
	tiles.add_theme_constant_override("v_separation", gap)
	# With several pages the last, shorter one keeps the size, so the arrows stay put.
	var paged := pages() > 1
	tiles.custom_minimum_size = Vector2(PAGE_COLS * (SMALL_W + gap) - gap, PAGE_ROWS * (SMALL_H + gap) - gap) if paged else Vector2.ZERO
	show_page(0)


func pages() -> int:
	return ceili(tiles.get_child_count() / float(PAGE_COLS * PAGE_ROWS)) if _small else 1


## Show page k of the tiles; the arrows stay in place, dimmed at the first and last page.
func show_page(k: int) -> void:
	page = clampi(k, 0, pages() - 1)
	var size_of := PAGE_COLS * PAGE_ROWS
	for i in tiles.get_child_count():
		(tiles.get_child(i) as Control).visible = not _small or i / size_of == page
	for b: Button in [prev_button, more_button]:
		b.visible = pages() > 1
		b.modulate.a = 0.3 if page == (0 if b == prev_button else pages() - 1) else 1.0


## Jump every animation to its end (tests, or a tap to skip).
func finish() -> void:
	if _tween and _tween.is_valid():
		_tween.custom_step(60.0)
	if bar._tween and bar._tween.is_valid():
		bar._tween.custom_step(60.0)


func _gui_input(event: InputEvent) -> void:
	if (event is InputEventMouseButton or event is InputEventScreenTouch) and event.pressed:
		finish()


## A goal tile: star on top (gold when met; it pops in), goal picture and words, a
## green tick or red cross in the corner. Returns the star to pop in (null if missed).
func _goal_tile(goal: String, met: bool) -> TextureRect:
	var info: Array = GOALS[goal]
	var tile := _tile(met)
	tile.get_parent().set_meta("goal", goal)
	tile.get_parent().set_meta("met", met)
	var v: VBoxContainer = tile.get_child(0)
	var star := _star(v, met, 96)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(row)
	hud.icon_rect(row, info[0] if met else info[1], 34)
	var l: Label = hud.label(row, 17)
	l.text = tr(info[2])
	l.add_theme_color_override("font_color", hud.HUD_CREAM if met else Color(0.6, 0.65, 0.78))
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# Words longer than the tile (German) wrap onto two lines beside the picture.
	var room := TILE_W - 20.0 - 34.0 - 6.0
	if l.get_minimum_size().x > room:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = room
	if goal == "clock":
		# Time taken against the target, e.g. "4:12 / 6:00" (green under, red over). Seconds
		# round up, so a shift just over the target never reads as equal to it.
		var t := hud.label(v, 22) as Label
		t.text = "%s / %s" % [clock_text(ceilf(game.mission_time)), clock_text(game.par_time)]
		t.add_theme_color_override("font_color", Color(0.55, 0.9, 0.5) if met else Color(1.0, 0.5, 0.45))
		t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tile.get_parent().set_meta("time", t.text)
	_corner(tile, met)
	return star if met else null


## Minutes and seconds: 252 -> "4:12".
static func clock_text(secs: float) -> String:
	var t := int(secs)
	return "%d:%02d" % [t / 60, t % 60]


## Endless: every finished block and the unfinished one. Each block has
## two star places, each with its reason under it: clock (the 5 minutes) and heart
## (nobody lost); a missed heart star shows what was lost instead (red person or burnt
## house). The unfinished block fills a small bar: "2 / 5 min". Returns the gold stars
## to pop in.
func _endless_tiles(c) -> Array[TextureRect]:
	var out: Array[TextureRect] = []
	var block_min := int(D.ENDLESS_STAR_BLOCK / 60.0)
	var t: float = game.play_time
	var done_t: float = c.blocks.size() * D.ENDLESS_STAR_BLOCK
	var unfinished: bool = t > done_t + 1.0 and c.shift_stars < D.ENDLESS_STAR_CAP
	_small = c.blocks.size() + (1 if unfinished else 0) > BIG_TILES
	var star_px := 38 if _small else 60
	for k in c.blocks.size():
		var b: Array = c.blocks[k]
		var n: int = b[0]
		var clean: bool = b[1]
		var tile := _tile(n > 0)
		tile.get_parent().set_meta("block", k)
		tile.get_parent().set_meta("stars", n)
		var v: VBoxContainer = tile.get_child(0)
		_tile_title(v, "%d-%d min" % [k * block_min, (k + 1) * block_min], n > 0)
		var row := _hrow(v, 6)
		var why2 := "heart" if clean else ("lost" if int(b[2]) > 0 else "burnt")
		for j in 2:
			var slot := BoxContainer.new()
			slot.vertical = not _small  # small tile: the reason beside its star
			slot.add_theme_constant_override("separation", 2)
			slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.add_child(slot)
			var s := _star(slot, j < n, star_px)
			if j < n:
				out.append(s)
			var ic: TextureRect = hud.icon_rect(slot, "clock" if j == 0 else why2, 22 if _small else 28)
			ic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			if j >= n and j == 0:
				ic.modulate.a = 0.4  # (only when the cap was reached)
	# The unfinished block: how far it got towards its stars.
	if unfinished:
		var tile := _tile(false)
		tile.get_parent().set_meta("block", -1)
		var v: VBoxContainer = tile.get_child(0)
		var mins := int((t - done_t) / 60.0)
		_tile_title(v, "%d-%d min" % [c.blocks.size() * block_min, int(t / 60.0)], false)
		if not _small:
			var row := _hrow(v, 6)
			for j in 2:
				_star(row, false, star_px)
		var pb := ProgressBar.new()
		pb.min_value = 0.0
		pb.max_value = D.ENDLESS_STAR_BLOCK
		pb.value = t - done_t
		pb.show_percentage = false
		pb.custom_minimum_size = Vector2(130, 14)
		pb.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		pb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var bg: StyleBoxFlat = hud.menu_box(hud.HUD_DEEP, 7, hud.HUD_INK, 2, Color(0, 0, 0, 0), 0)
		var fg: StyleBoxFlat = hud.menu_box(Color(0.18, 0.49, 0.88), 7, hud.HUD_INK, 2, Color(0, 0, 0, 0), 0)
		pb.add_theme_stylebox_override("background", bg)
		pb.add_theme_stylebox_override("fill", fg)
		v.add_child(pb)
		var why := _hrow(v, 6)
		hud.icon_rect(why, "clock", 22 if _small else 26)
		var l: Label = hud.label(why, 18)
		l.text = "%d / %d min" % [mins, block_min]
		l.add_theme_color_override("font_color", Color(0.75, 0.8, 0.95))
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		tile.get_parent().set_meta("progress", l.text)
	return out


# ---------------------------------------------------------------- building blocks

## A tile in a plain holder (so a badge can sit over its corner); returns the tile.
func _tile(lit: bool) -> PanelContainer:
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(SMALL_W, SMALL_H) if _small else Vector2(TILE_W, TILE_H)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tiles.add_child(holder)
	var tile := PanelContainer.new()
	var sb: StyleBoxFlat = hud.menu_box(Color(1.0, 0.81, 0.23, 0.16) if lit else Color(1, 1, 1, 0.06), 24,
		hud.HUD_INK, 3, Color(0, 0, 0, 0), 0)
	sb.set_content_margin_all(5 if _small else 10)
	tile.add_theme_stylebox_override("panel", sb)
	tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(tile)
	hud.place(tile, 0, 0, 1, 1, 0, 0, 0, 0)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 3 if _small else 8)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.add_child(v)
	return tile


func _tile_title(v: Control, text: String, lit: bool) -> void:
	var l: Label = hud.hud_label(v, 20 if _small else 26, hud.HUD_CREAM if lit else Color(0.6, 0.65, 0.78))
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _hrow(v: Control, sep: int) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", sep)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(row)
	return row


## A star picture that can grow from its middle (scale tween). It sits in a plain
## holder: a container would reset its scale whenever it lays out.
func _star(parent: Control, gold: bool, px: int) -> TextureRect:
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(px, px)
	holder.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(holder)
	var s := TextureRect.new()
	s.texture = Icons.tex("star" if gold else "star_empty", px)
	s.size = Vector2(px, px)
	s.pivot_offset = Vector2(px, px) * 0.5
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not gold:
		s.modulate.a = 0.55
	holder.add_child(s)
	return s


## Green tick (met) or red cross (missed) in the tile's top right corner.
func _corner(tile: Control, met: bool) -> void:
	var dot := Panel.new()
	dot.add_theme_stylebox_override("panel", hud.menu_box(Color(0.18, 0.6, 0.23) if met else Color(0.77, 0.12, 0.09),
		99, hud.HUD_INK, 3, Color(0, 0, 0, 0), 0))
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.get_parent().add_child(dot)
	hud.place(dot, 1, 0, 1, 0, -46, 12, -12, 46)
	var ic := TextureRect.new()
	ic.texture = Icons.tex("check" if met else "cross", 20)
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	dot.add_child(ic)
	hud.place(ic, 0, 0, 1, 1, 0, 0, 0, 0)
