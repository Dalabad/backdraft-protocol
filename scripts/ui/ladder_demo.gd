extends PanelContainer
## Debug ladder demo (test map only): picture buttons that play the selected ladder truck's
## animations so they can be watched, and the same on keys. The truck has to stand outside its bay.
##   V  deploy / stow      B  boarding pose behind the truck / back up
##   N  reach out and turn 90 degrees, extended     J  one full 360 degree turn
## Shown only while the test map runs and a ladder truck is selected.

const D = preload("res://scripts/core/game_data.gd")
const Icons = preload("res://scripts/ui/icons.gd")

var hud: Node
var game: Node
var deploy_button: Button
var ground_button: Button
var reach_button: Button
var spin_button: Button
var status: Label


func setup(h: Node, g: Node) -> void:
	hud = h
	game = g
	var sb: StyleBoxFlat = hud.menu_box(hud.HUD_NAVY, 22, hud.HUD_GOLD, 3, hud.HUD_DEEP, 6)
	sb.set_content_margin_all(10)
	add_theme_stylebox_override("panel", sb)
	hud.place(self, 0, 0.5, 0, 0.5, 18, -150, 18, -150)
	grow_vertical = Control.GROW_DIRECTION_BOTH
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	v.add_child(head)
	hud.icon_rect(head, "ladder", 40)
	status = hud.hud_label(head, 18, Color.WHITE)
	deploy_button = _button(v, "build", "Deploy (V)", _toggle_deploy)
	ground_button = _button(v, "person", "Boarding (B)", _toggle_ground)
	reach_button = _button(v, "reach", "Reach out (N)", _reach)
	spin_button = _button(v, "retry", "Turn 360 (J)", _spin)
	visible = false


func _button(parent: Control, icon: String, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.icon = Icons.tex(icon, 32)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(190, hud.TOUCH_MIN)
	b.add_theme_font_size_override("font_size", 18)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


## The selected ladder truck (null if something else is).
func truck() -> Node3D:
	var s: Node3D = game.selected
	if s != null and is_instance_valid(s) and "ladder" in s and s.ladder != null:
		return s
	return null


func _process(_delta: float) -> void:
	var t := truck()
	visible = game.test_map and t != null and game.state == game.State.PLAYING
	if not visible:
		return
	var rig: Node3D = t.ladder
	var out: bool = not t.at_home
	var idle: bool = not rig.busy()
	var up: bool = rig.is_deployed()
	status.text = ["Folded", "Deploying", "Ready", "Folding"][rig.state] if out else "Drive out first"
	deploy_button.text = "Stow (V)" if up else "Deploy (V)"
	deploy_button.disabled = not out or not idle or (not up and not rig.is_stowed())
	ground_button.disabled = not (out and idle and up)
	ground_button.text = "Ladder up (B)" if _on_ground(rig) else "Boarding (B)"
	reach_button.disabled = not (out and idle and up)
	spin_button.disabled = not (out and idle and up)


func _on_ground(rig: Node3D) -> bool:
	return rig.flap > 0.5


func _toggle_deploy() -> void:
	var t := truck()
	if t == null or t.at_home:
		return
	if t.ladder.is_stowed():
		t.ladder.deploy()
	else:
		t.ladder.stow()


func _toggle_ground() -> void:
	var t := truck()
	if t == null:
		return
	if _on_ground(t.ladder):
		t.ladder.leave_ground()
	else:
		t.ladder.go_ground()


## Up and out to the fifth storey, turned to the truck's right.
func _reach() -> void:
	var t := truck()
	if t != null:
		t.ladder.move_to(90.0, 43.0, 1.0)


func _spin() -> void:
	var t := truck()
	if t != null:
		t.ladder.spin(1)


func _unhandled_key_input(event: InputEvent) -> void:
	if not visible or not event.is_pressed() or event.is_echo():
		return
	var k := (event as InputEventKey).physical_keycode
	var b: Button = {KEY_V: deploy_button, KEY_B: ground_button, KEY_N: reach_button, KEY_J: spin_button}.get(k)
	if b != null and not b.disabled:
		b.pressed.emit()
		get_viewport().set_input_as_handled()
