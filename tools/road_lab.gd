extends SceneTree
## Road lab: a daytime close-up of one junction of each kind (signals.gd: lights, give
## way, stop, quiet), saved as road_<kind>.png, then one street of each road look
## (road_style.gd) as look_<style>.png, to the folder given after "--".
##   Godot --path . -s res://tools/road_lab.gd -- <out dir>
const NAMES := ["lights", "giveway", "stop", "quiet"]
const LOOKS := ["city", "suburb", "old"]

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
		for st in 3:
			var best := Vector2i(-1, -1)
			for t in game.road_style.arrows if st < 2 else []:
				if game.road_style.style[game.grid.idx(t)] == st:
					best = t
					break
			if best.x < 0:
				for i in game.grid.mat.size():
					var c: Vector2i = game.grid.cell_of(i)
					if game.grid.is_street(c) and game.road_style.style[i] == st and tl.kind_at(c) < 0 \
							and c.x > 3 and c.y > 3 and c.x < game.grid.w - 4 and c.y < game.grid.h - 4:
						best = c
						break
			picks.append({"centre": Vector2(best), "kind": 4 + st})
		for i in 30:
			game.step(0.1)
	for k in picks.size():
		var at := 10 + k * 40
		if n == at:
			game.camera.size = 9.0
			game.focus_camera(game.cell_to_world(Vector2i(picks[k].centre.round())))
		if n == at + 36:
			var kd: int = picks[k].kind
			var nm: String = ("road_" + NAMES[kd]) if kd < 4 else ("look_" + LOOKS[kd - 4])
			root.get_texture().get_image().save_png(out + "/%s.png" % nm)
	if n == 10 + picks.size() * 40 + 2 and n > 12:
		quit()
	return false
