extends Control
## What the onboarding tutorial (tutorial.gd) shows: its interview scenes, full screen (no
## task: intro and outro) or picture-in-picture in the top-right corner over the game,
## and during a task a card under the top bar saying what to do (a picture, the keys and
## the mouse, for players who may not read). Every scene can be skipped (Esc or the skip
## button); a full-screen scene waits for Weiter at its end. During a task the picture-in-
## picture shrinks to a thumbnail with a replay button: it plays the last scene again, for
## the player only (the tutorial stays in its task and goes on once that is done).
##
## A scene plays res://assets/tutorial/<take>.ogv once it exists (tutorial_steps.gd
## video_path); until then a placeholder card shows the speaker and the line for the
## scene's length. The video runs in real time whatever the game's speed (slow motion,
## fast forward, a pause while the skill trees are open).
##
## During the camera tour a circle marks the middle of the screen and an arrow at the edge
## (or a ring on the spot) shows where the next stop is.

const AudioScript = preload("res://scripts/audio/audio.gd")
const FireIndicators = preload("res://scripts/ui/fire_indicators.gd")
const Icons = preload("res://scripts/ui/icons.gd")
const Steps = preload("res://scripts/core/tutorial_steps.gd")
const TutorialScript = preload("res://scripts/core/tutorial.gd")

const PIP_WIDTH := 0.225        # PiP width as a share of the screen's
const PIP_SMALL := 0.1          # ... of the thumbnail during a task
const PIP_SMALL_MIN := 150.0    # thumbnail width: at least this (px)
const PIP_PAD := 8.0            # frame around the picture
const PIP_MARGIN := 16.0
const TREES_TOP := 112.0        # PiP top edge over the skill trees: clear of their stars
const TASK_TOP := 96.0          # task card's top edge when the top bar is hidden
const INFO_RIGHT := -8.0        # the info panel's right edge (hud.gd)
const REPLAY_SIZE := 56.0
const BUTTON_PAD := 18.0        # room left and right of a button's picture and word
const TASK_LEFT := 100.0        # task card stays right of the menu button
const NAMES := {"jana": "Jana", "michael": "Michael", "lukas": "Lukas", "group": "Jana, Michael, Lukas"}
const COLOURS := {"jana": Color(0.77, 0.12, 0.09), "michael": Color(0.11, 0.16, 0.33),
	"lukas": Color(0.85, 0.6, 0.1), "group": Color(0.3, 0.2, 0.15)}
## Task cards: picture, keys (shown as key caps; empty for mouse-only), what the mouse does
## (a picture), caption.
const TASKS := {
	"camera_tour": {"icon": "fires_out", "keys": ["W", "A", "S", "D"], "mouse": "hand", "text": "tutorial.task.camera_tour"},
	"zoom": {"icon": "info", "keys": ["+", "-"], "mouse": "hand", "text": "tutorial.task.zoom"},
	"turn": {"icon": "retry", "keys": [], "mouse": "hand", "text": "tutorial.task.turn"},
	"edge_arrow": {"icon": "next", "keys": [], "mouse": "hand", "text": "tutorial.task.edge_arrow"},
	"select_engine": {"icon": "engine", "keys": ["1"], "mouse": "hand", "text": "tutorial.task.select_engine"},
	"send_engine": {"icon": "fire_normal", "keys": [], "mouse": "hand", "text": "tutorial.task.send_engine"},
	"fire_out": {"icon": "water", "keys": [], "mouse": "", "text": "tutorial.task.fire_out"},
	"foam": {"icon": "foam", "keys": ["C"], "mouse": "hand", "text": "tutorial.task.foam"},
	"home": {"icon": "home", "keys": ["R"], "mouse": "hand", "text": "tutorial.task.home"},
	"pause": {"icon": "pause", "keys": ["P"], "mouse": "hand", "text": "tutorial.task.pause"},
	"slowmo": {"icon": "slow", "keys": ["␣"], "mouse": "hand", "text": "tutorial.task.slowmo"},
	"fast_forward": {"icon": "fast", "keys": ["F"], "mouse": "hand", "text": "tutorial.task.fast_forward"},
	"mouse_only": {"icon": "engine", "keys": [], "mouse": "hand", "text": "tutorial.task.mouse_only"},
	"rescue": {"icon": "carrier", "keys": ["2"], "mouse": "hand", "text": "tutorial.task.rescue"},
	"role": {"icon": "mode_attack", "keys": ["T"], "mouse": "hand", "text": "tutorial.task.role"},
	"crash": {"icon": "crash", "keys": [], "mouse": "hand", "text": "tutorial.task.crash"},
	"bin": {"icon": "t_bin", "keys": [], "mouse": "hand", "text": "tutorial.task.bin"},
	"trees_open": {"icon": "tree", "keys": [], "mouse": "hand", "text": "tutorial.task.trees_open"},
	"tree_node": {"icon": "star", "keys": [], "mouse": "hand", "text": "tutorial.task.tree_node"},
}
## The mouse-only task's card once it is the player's turn: one per step (tutorial_guide.gd), changing with the
## guide hand.
const MOUSE_STEPS := {
	"pick": {"icon": "engine", "keys": [], "mouse": "hand", "text": "tutorial.mouse_only.pick"},
	"send": {"icon": "fire_normal", "keys": [], "mouse": "hand", "text": "tutorial.mouse_only.send"},
	"agent": {"icon": "water", "keys": [], "mouse": "hand", "text": "tutorial.mouse_only.agent"},
	"work": {"icon": "st_spray", "keys": [], "mouse": "", "text": "tutorial.mouse_only.work"},
	"home": {"icon": "home", "keys": [], "mouse": "hand", "text": "tutorial.mouse_only.home"},
	"back": {"icon": "st_back", "keys": [], "mouse": "", "text": "tutorial.mouse_only.back"},
}

var hud: Node
var game: Node
var tut: RefCounted           # tutorial.gd

var full: Control             # full-screen scene: dark backdrop and the picture
var full_pic: Control
var pip: PanelContainer       # picture-in-picture frame
var pip_pic: Control
var pip_row: HBoxContainer   # the speaker's name under the picture
var replay_button: Button     # on the thumbnail: the last scene again
var pip_name: Label
var pip_icon: TextureRect
var skip_button: Button       # in the PiP, right of the speaker's name
var full_skip: Button         # over a full-screen scene, bottom right
var _skip_w := 0.0            # skip_button's width with its word
var next_button: Button       # Weiter, at the end of a full-screen scene
var task_card: PanelContainer
var task_icon: TextureRect
var task_keys: HBoxContainer
var task_mouse: TextureRect
var task_text: Label
var task_hint: Label
var _spec := {}               # what the task card shows now: an entry of TASKS or MOUSE_STEPS
var marks: Control            # camera tour: centre circle and edge arrow

var player: VideoStreamPlayer
var card: PanelContainer      # placeholder: speaker, line, time left
var card_name: Label
var card_line: Label
var card_bar: ProgressBar
var replaying := false        # the last scene plays again during a task
var _replay_end := 0          # ms: when a replayed placeholder is over
var _last: Dictionary = {}    # last scene played
var _info_top := 0.0          # the info panel's own place, top right (it moves below the PiP)
var _speaker := ""            # last scene's speaker (the PiP keeps them during the task)
var _video := false
var use_videos := true       # false: always the placeholder card, timed by the scene's secs (tests)


func setup(h: Node, g: Node, t: RefCounted) -> void:
	hud = h
	game = g
	tut = t
	theme = hud.menu_theme()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.place(self, 0, 0, 1, 1, 0, 0, 0, 0)
	marks = Control.new()
	marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(marks)
	hud.place(marks, 0, 0, 1, 1, 0, 0, 0, 0)
	marks.draw.connect(_draw_marks)
	_build_full()
	_build_pip()
	_build_player()
	_build_task_card()
	full_skip = _button(self, "next", "tutorial.skip", skip)
	next_button = _button(self, "check", "tutorial.next", func(): tut.end_scene())
	_info_top = hud.info_panel.offset_top
	visible = false


func _build_full() -> void:
	full = ColorRect.new()
	(full as ColorRect).color = Color(0.02, 0.03, 0.06)
	full.mouse_filter = Control.MOUSE_FILTER_STOP  # the game behind takes no clicks
	add_child(full)
	hud.place(full, 0, 0, 1, 1, 0, 0, 0, 0)
	full_pic = Control.new()
	full_pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	full.add_child(full_pic)
	hud.place(full_pic, 0, 0, 1, 1, 0, 0, 0, 0)


func _build_pip() -> void:
	pip = PanelContainer.new()
	pip.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb: StyleBoxFlat = hud.menu_box(hud.MENU_CREAM, 18, hud.MENU_RED, 4, hud.MENU_RED_DARK, 6)
	sb.set_content_margin_all(PIP_PAD)
	pip.add_theme_stylebox_override("panel", sb)
	add_child(pip)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pip.add_child(v)
	pip_pic = Control.new()
	pip_pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pip_pic.clip_contents = true
	pip_pic.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(pip_pic)
	pip_row = HBoxContainer.new()
	pip_row.add_theme_constant_override("separation", 8)
	pip_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(pip_row)
	pip_icon = hud.icon_rect(pip_row, "person", 28)
	pip_name = hud.label(pip_row, 20)
	pip_name.add_theme_color_override("font_color", hud.MENU_INK)
	pip_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	skip_button = _button(pip_row, "next", "tutorial.skip", skip)
	skip_button.tooltip_text = tr("tutorial.skip")
	replay_button = Button.new()
	replay_button.icon = Icons.tex("retry", 34)
	replay_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	replay_button.tooltip_text = tr("tutorial.replay")
	replay_button.focus_mode = Control.FOCUS_NONE
	replay_button.custom_minimum_size = Vector2(REPLAY_SIZE, REPLAY_SIZE)
	replay_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	replay_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for st in ["normal", "hover", "pressed"]:
		var c: Color = hud.MENU_RED.lightened(0.12) if st == "hover" else hud.MENU_RED
		replay_button.add_theme_stylebox_override(st, hud.menu_box(c, 999, Color.WHITE, 3, hud.MENU_RED_DARK, 1 if st == "pressed" else 3))
	replay_button.pressed.connect(replay)
	pip.add_child(replay_button)


func _build_player() -> void:
	player = VideoStreamPlayer.new()
	player.expand = true
	player.mouse_filter = Control.MOUSE_FILTER_IGNORE
	player.bus = AudioScript.BUS  # the takes' voice follows the game's mute like every other sound
	player.finished.connect(_on_video_finished)
	card = PanelContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 10)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(v)
	card_name = hud.label(v, 30)
	card_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	card_name.add_theme_color_override("font_color", Color.WHITE)
	card_line = hud.label(v, 18)
	card_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	card_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	card_line.add_theme_color_override("font_color", Color(1, 1, 1, 0.92))
	card_line.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card_bar = ProgressBar.new()
	card_bar.show_percentage = false
	card_bar.custom_minimum_size = Vector2(0, 8)
	card_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(card_bar)


func _build_task_card() -> void:
	task_card = PanelContainer.new()
	task_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb: StyleBoxFlat = hud.menu_box(hud.MENU_CREAM, 999, hud.MENU_RED, 4, hud.MENU_RED_DARK, 5)
	sb.content_margin_left = 18
	sb.content_margin_right = 26
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	task_card.add_theme_stylebox_override("panel", sb)
	add_child(task_card)
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	task_card.add_child(v)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(h)
	task_icon = hud.icon_rect(h, "engine", 48)
	task_text = hud.label(h, 22)
	task_text.add_theme_color_override("font_color", hud.MENU_INK)
	task_keys = HBoxContainer.new()
	task_keys.add_theme_constant_override("separation", 4)
	task_keys.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(task_keys)
	task_mouse = hud.icon_rect(h, "hand", 40)
	task_hint = hud.label(v, 16)
	task_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	task_hint.add_theme_color_override("font_color", hud.MENU_RED)
	task_hint.text = tr("tutorial.mouse_only_hint")


func _button(parent: Control, icon: String, key: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = tr(key)
	b.icon = Icons.tex(icon, 28)
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, hud.TOUCH_MIN)
	b.add_theme_font_size_override("font_size", 20)
	for st in ["normal", "hover", "pressed"]:
		var c: Color = Color(1.0, 0.93, 0.8) if st == "hover" else Color.WHITE
		var sb: StyleBoxFlat = hud.menu_box(c, 999, hud.MENU_RED, 3, hud.MENU_SHADE, 2 if st == "pressed" else 4)
		sb.content_margin_left = BUTTON_PAD
		sb.content_margin_right = BUTTON_PAD
		b.add_theme_stylebox_override(st, sb)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	hud.dark_pressed_text(b)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


# ---------------------------------------------------------------- scenes

## Start scene `step`: its video if the file exists, else the placeholder card.
## `again`: a replay during a task (see replay).
func play(step: Dictionary, again := false) -> void:
	_last = step
	replaying = again
	_replay_end = Time.get_ticks_msec() + int(float(step.secs) * 1000.0)
	_speaker = step.who
	var holder: Control = full_pic if step.get("mode", Steps.PIP) == Steps.FULL else pip_pic
	_put_in(holder)
	var path := Steps.video_path(step)
	_video = use_videos and ResourceLoader.exists(path)
	player.visible = _video
	player.paused = false
	card.visible = not _video
	if _video:
		player.stream = load(path)
		player.play()
	else:
		player.stop()
		var sb := StyleBoxFlat.new()
		sb.bg_color = COLOURS.get(step.who, Color.DIM_GRAY)
		sb.set_corner_radius_all(10)
		sb.set_content_margin_all(18)
		card.add_theme_stylebox_override("panel", sb)
		card_name.text = "%s  ·  Szene %s" % [NAMES.get(step.who, step.who), step.scene]
		card_line.text = Steps.LINES.get(step.scene, "")
		card_bar.max_value = float(step.secs)
	refresh()


## The replay button: the last scene once more. The tutorial knows nothing of it, so the
## task goes on meanwhile; the next scene replaces the replay.
func replay() -> void:
	if tut.scene.is_empty() and not _last.is_empty():
		play(_last, true)


## Carry on from the view this one replaces (the HUD was built again in another language):
## the same scene from its start, or the last one's thumbnail during a task.
func take_over(old: Control) -> void:
	if not tut.active or old._last.is_empty():
		return
	use_videos = old.use_videos
	var again: bool = tut.scene.is_empty()
	play(old._last, again)
	if again and not old.replaying:
		end_replay()


func end_replay() -> void:
	replaying = false
	refresh()


## The skip button and Esc: ends the replay, or the tutorial's scene.
func skip() -> void:
	if replaying:
		end_replay()
	else:
		tut.skip()


func playing_video() -> bool:
	return _video and player.is_playing()


func _on_video_finished() -> void:
	_video = false
	if replaying:
		end_replay()
		return
	tut.scene_left = 0.0
	if tut.scene.get("mode", Steps.PIP) != Steps.FULL:
		tut.end_scene()


func _put_in(holder: Control) -> void:
	for n: Control in [player, card]:
		if n.get_parent() != holder:
			if n.get_parent():
				n.get_parent().remove_child(n)
			holder.add_child(n)
		hud.place(n, 0, 0, 1, 1, 0, 0, 0, 0)


func refresh() -> void:
	visible = tut.active
	if not visible:
		player.stop()
		replaying = false
		_place_info(_info_top)
		return
	var sc: Dictionary = tut.scene
	var is_full: bool = not sc.is_empty() and sc.get("mode", Steps.PIP) == Steps.FULL
	full.visible = is_full
	# The PiP stays up through the task as a thumbnail of the last scene, until the next one.
	var on: bool = not sc.is_empty() or replaying
	if not on and _video:
		player.paused = true  # skipped: its picture stays, its voice stops
		_video = false
	pip.visible = not is_full and _speaker != ""
	pip_name.text = NAMES.get(_speaker, "")
	pip_row.visible = on
	replay_button.visible = not on
	skip_button.visible = on and not is_full
	full_skip.visible = is_full
	next_button.visible = false
	_spec = _card_spec()
	# The card shows from the scene that explains the task on (the task counts from then).
	task_card.visible = not _spec.is_empty() and not is_full and not tut.state.has("sub")
	if task_card.visible:
		_fill_task_card()
		task_hint.visible = false
	_layout()


## What the task card has to show now.
func _card_spec() -> Dictionary:
	var spec: Dictionary = TASKS.get(tut.task, {})
	if tut.task == "mouse_only" and tut.scene.is_empty():
		return MOUSE_STEPS.get(tut.guide.step().name, spec)
	return spec


func _fill_task_card() -> void:
	task_icon.texture = Icons.tex(_spec.icon, 48)
	task_text.text = tr(_spec.text)
	for c in task_keys.get_children():
		c.queue_free()
	for k in _spec["keys"]:
		_key_cap(k)
	task_mouse.visible = _spec.mouse != ""


func _key_cap(text: String) -> void:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb: StyleBoxFlat = hud.menu_box(Color.WHITE, 8, hud.MENU_INK, 2, hud.MENU_SHADE, 3)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	p.add_theme_stylebox_override("panel", sb)
	task_keys.add_child(p)
	var l: Label = hud.label(p, 20)
	l.text = text
	l.add_theme_color_override("font_color", hud.MENU_INK)


## The PiP in the top-right corner, 16:9 (under the top bar where that reaches into the
## corner), the info panel below it; the task card under the
## top bar, left of the PiP's full size, so it stays put when the PiP shrinks.
func _layout() -> void:
	var vp := get_viewport_rect().size
	var right := vp.x - PIP_MARGIN
	var full_w := vp.x * PIP_WIDTH
	var w := full_w if pip_row.visible else maxf(vp.x * PIP_SMALL, PIP_SMALL_MIN)
	var h := (w - PIP_PAD * 2.0) * 9.0 / 16.0 + PIP_PAD * 2.0
	if pip_row.visible:
		_fit_skip(w - PIP_PAD * 2.0)
		h += pip_row.get_combined_minimum_size().y + 6.0
	var top := PIP_MARGIN
	var card_top := TASK_TOP
	if hud.top_bar != null and hud.top_bar.visible:
		var bar: Rect2 = hud.top_bar.get_global_rect()
		card_top = maxf(card_top, bar.end.y + PIP_MARGIN)
		if bar.end.x + PIP_MARGIN > right - full_w:
			top = bar.end.y + PIP_MARGIN
	if hud.skill_trees.visible:
		top = maxf(top, TREES_TOP)
	pip.position = Vector2(right - w, top)
	pip.size = Vector2(w, h)
	for b: Button in [full_skip, next_button]:
		b.reset_size()
		b.position = vp - b.size - Vector2(24, 24)
	task_card.reset_size()
	var last_x := right - full_w - PIP_MARGIN - task_card.size.x
	task_card.position = Vector2(maxf(minf((vp.x - task_card.size.x) * 0.5, last_x), TASK_LEFT), card_top)
	if not pip.visible:
		_place_info(_info_top)
		return
	var below := top + h + 12.0
	var acts: Control = hud.action_panel
	if acts.visible and below + hud.info_panel.size.y > acts.get_global_rect().position.y:
		_place_info(card_top + task_card.size.y + 12.0, -full_w - PIP_MARGIN * 2.0)  # too tall to fit between: beside the PiP
	else:
		_place_info(below)


## The skip button keeps its word while the PiP's row (room px wide) has space for it beside
## the name, else (small window) only its picture.
func _fit_skip(room: float) -> void:
	if _skip_w == 0.0:
		_skip_w = skip_button.get_combined_minimum_size().x
	var rest := pip_icon.get_combined_minimum_size().x + pip_name.get_combined_minimum_size().x \
		+ pip_row.get_theme_constant("separation") * 2.0
	var word := tr("tutorial.skip") if rest + _skip_w <= room else ""
	if skip_button.text != word:
		skip_button.text = word


## Moves the info panel: its top edge, and its right edge from the screen's.
func _place_info(y: float, right := INFO_RIGHT) -> void:
	hud.info_panel.offset_top = y
	hud.info_panel.offset_bottom = y
	hud.info_panel.offset_left = right
	hud.info_panel.offset_right = right


## Screen rects the tutorial covers while the game shows behind it (hud.gd blocking_rects).
func rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	for c: Control in [pip, task_card]:
		if c.is_visible_in_tree():
			out.append(c.get_global_rect())
	return out


func _process(_d: float) -> void:
	if not visible:
		return
	if _video and Engine.time_scale > 0.0:
		player.speed_scale = 1.0 / Engine.time_scale  # real time in slow motion, fast forward and pause
	var sc: Dictionary = tut.scene
	if replaying and not _video:
		var left := (_replay_end - Time.get_ticks_msec()) / 1000.0
		card_bar.value = float(_last.secs) - left
		if left <= 0.0:
			end_replay()
	elif not sc.is_empty() and not _video:
		card_bar.value = float(sc.secs) - tut.scene_left
	var waiting: bool = full.visible and not sc.is_empty() and tut.scene_left <= 0.0 and not _video
	if waiting != next_button.visible:
		next_button.visible = waiting
		full_skip.visible = full.visible and not waiting
		_layout()
	if task_card.visible:
		var spec := _card_spec()
		if spec != _spec:  # the player is a step further, or back
			_spec = spec
			_fill_task_card()
			_layout()
		task_hint.visible = tut.task == "mouse_only" and tut.keys_used
	if pip.visible:
		_layout()
	marks.queue_redraw()


# ---------------------------------------------------------------- camera tour marks

func _draw_marks() -> void:
	var target = tut.tour_target()
	if target == null or game.camera == null or hud.full_card_open():
		return
	var vp := get_viewport_rect().size
	var mid := vp * 0.5
	var r: float = TutorialScript.REACH_FRACTION * minf(vp.x, vp.y) * 2.0
	marks.draw_arc(mid, r, 0.0, TAU, 64, Color(1, 1, 1, 0.5), 4.0, true)
	var p: Vector2 = game.camera.unproject_position(target)
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 1000.0 * 5.0)
	var blocked: Array[Rect2] = hud.blocking_rects()
	var inside := Rect2(Vector2(60, 140), vp - Vector2(120, 140 + hud.BAR_H + 40)).has_point(p) \
		and not FireIndicators.covered(p, blocked, 0.0)
	if inside:
		marks.draw_arc(p, 40.0 + 12.0 * pulse, 0.0, TAU, 48, hud.HUD_GOLD, 6.0, true)
		return
	var dir := (p - mid).normalized()
	var edge := mid + dir * minf((vp.x * 0.5 - 70.0) / maxf(absf(dir.x), 0.001), (vp.y * 0.5 - 110.0) / maxf(absf(dir.y), 0.001))
	edge = FireIndicators.uncover(edge, mid, blocked)
	var side := Vector2(-dir.y, dir.x)
	var tip := edge + dir * (8.0 * pulse)
	marks.draw_colored_polygon(PackedVector2Array([tip + dir * 30.0, tip - dir * 14.0 + side * 24.0, tip - dir * 14.0 - side * 24.0]), hud.HUD_GOLD)
