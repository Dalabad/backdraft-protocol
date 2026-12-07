extends SceneTree
## Road lab: a daytime close-up of one junction of each kind (signals.gd: lights, give
## way, stop, quiet), saved as road_<kind>.png, then one street of each road look
## (road_style.gd) as look_<style>.png, then a shop and each street prop (street_props.gd)
## as prop_<kind>.png, to the folder given after "--".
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
		game.manual_step = false  # build the scenery too (ambient fx: the station's flag)
		game.start_mission(1, 5)
		game.manual_step = true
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
		var bay0: Vector2i = game.grid.station_bays[0]
		var tower: Vector3 = game.station.bay_center(0) + Vector3(-1.45, 0, -0.45)
		picks.append({"centre": Vector2(bay0), "kind": 7, "name": "flag", "zoom": 6.0,
			"world": tower + Vector3(-1.0, 0, -1.0), "zoom2": 7.0})
		var yard: Array = game.grid.bay_yard(0)
		if not yard.is_empty():
			# The ladder drill at a few moments of its round (walked out ~5 s in).
			for sec in [7.0, 9.0, 11.5, 14.0]:
				picks.append({"centre": Vector2(yard[0]) + Vector2(0.5, -0.5), "kind": 7, "name": "ladder%d" % int(sec), "ex": 3, "secs": sec})
			for ex in 5:
				picks.append({"centre": Vector2(yard[0]) + Vector2(0.5, -0.5), "kind": 7, "name": "drill%d" % ex, "ex": ex})
		var sp = game.street_props
		# Shops with the door on a side the camera sees (south or east faces).
		var shown := 0
		for sh in sp.shops:
			var dd: Vector2i = game.grid.DIRS[game.doors[sh.building][1]]
			if (dd == Vector2i(0, 1) or dd == Vector2i(1, 0)) and shown < 2:
				picks.append({"centre": Vector2(sh.door + dd), "kind": 7, "name": "shop%d" % shown})
				shown += 1
		var seen := {}
		for pr in sp.props:
			if not seen.has(pr.kind):
				seen[pr.kind] = true
				picks.append({"centre": Vector2(pr.tile), "kind": 7, "name": pr.kind})
		for i in 30:
			game.step(0.1)
	for k in picks.size():
		var at := 10 + k * 40
		if n == at:
			game.camera.size = 9.0 if picks[k].kind < 7 else (6.5 if picks[k].has("ex") else float(picks[k].get("zoom", 5.0)))
			if picks[k].has("ex"):
				# One exercise on bay 0's yard, the meter part full (the star half gold).
				var py = game.practice_yard
				for b in py.drills.keys():
					py._stop(b)
				py.start_drill(0, picks[k].ex)
				py.drill = 0.6
				for i in (60 if picks[k].ex != 3 else int(picks[k].get("secs", 6.0) * 10)):
					game.step(0.1)
			if picks[k].has("world"):
				game.focus_camera(picks[k].world)
			else:
				game.focus_camera(game.cell_to_world(Vector2i(picks[k].centre.round())))
		if n == at + 36:
			var kd: int = picks[k].kind
			var nm: String = ("road_" + NAMES[kd]) if kd < 4 else (("look_" + LOOKS[kd - 4]) if kd < 7 else "prop_" + picks[k].name)
			root.get_texture().get_image().save_png(out + "/%s.png" % nm)
	if n == 10 + picks.size() * 40 + 2 and n > 12:
		quit()
	return false
