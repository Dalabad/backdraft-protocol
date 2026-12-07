extends SceneTree
## Road lab: a daytime close-up of one junction of each kind (signals.gd: lights, give
## way, stop, quiet), saved as road_<kind>.png to the folder given after "--".
##   Godot --path . -s res://tools/road_lab.gd -- <out dir>
const NAMES := ["lights", "giveway", "stop", "quiet"]

var game
var out := ""
var n := 0
var picks: Array = []


func _initialize() -> void:
	out = OS.get_cmdline_user_args()[0]
	root.size = Vector2i(1600, 900)
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)


func _process(_d: float) -> bool:
	n += 1
	if n == 2:
		game.set_time_of_day(0)
		game.manual_step = true
		game.start_mission(1, 5)
		game.schedule = [{"t": 99999.0, "kind": "flareup"}]
		var tl = game.traffic_lights
		for k in 4:
			for j in tl.groups:
				if j.kind == k and (j.tiles as Array).size() >= 4 and (j.entries as Array).size() >= 4:
					picks.append(j)
					break
		for i in 30:
			game.step(0.1)
	for k in picks.size():
		var at := 10 + k * 40
		if n == at:
			game.camera.size = 9.0
			game.focus_camera(game.cell_to_world(Vector2i(picks[k].centre.round())))
		if n == at + 36:
			root.get_texture().get_image().save_png(out + "/road_%s.png" % NAMES[picks[k].kind])
	if n == 10 + picks.size() * 40 + 2 and n > 12:
		quit()
	return false
