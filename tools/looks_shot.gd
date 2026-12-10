extends SceneTree
## Looks check (P9): the Looks page (looks.png), the skill tree page on the owned
## Uniforms node (trees.png), the debug modal (debug.png) and a close-up of crews in each
## uniform (crew_<id>.png), saved to the folder given after "--". Uses a scratch save
## folder (user://_looks_shot), never the player's saves.
##   Godot --audio-driver Dummy --path . -s res://tools/looks_shot.gd -- <out dir>

const UK = preload("res://scripts/world/unit_kit.gd")
const D = preload("res://scripts/core/game_data.gd")

var game
var out := ""
var n := 0
var crews: Array = []
var uids: Array = []


func _initialize() -> void:
	out = OS.get_cmdline_user_args()[0]
	root.size = Vector2i(1600, 900)
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)


func _shot(name: String) -> void:
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))


func _process(_d: float) -> bool:
	n += 1
	if n == 2:
		var tdir := "user://_looks_shot"
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(tdir))
		game.saves.dir = tdir
		game.saves.active = 1
		var c = game.career
		c.load_slot()
		c.lifetime = 30
		c.nodes = ["flag", "paint", "flowers", "dog", "uniforms"]
		c.uniform = "red"
		c.style = "village"
		game.apply_looks()
		game.hud.skill_trees.open()
		game.hud.looks.open()
	if n == 20:
		_shot("looks")
		game.hud.looks.close()
		game.hud.skill_trees.select("uniforms")
	if n == 35:
		_shot("trees")
		game.hud.skill_trees.close()
		game.hud.debug_modal.open()
	if n == 50:
		_shot("debug")
		game.hud.debug_modal.close()
		game.hud.show_game()
		game.set_time_of_day(0)
		game.manual_step = false
		game.start_mission(1, 5)
		game.manual_step = true
		game.schedule = [{"t": 99999.0, "kind": "flareup"}]
		for i in game.grid.intensity.size():
			game.grid.intensity[i] = 0.0
		for i in 10:
			game.step(0.1)
		# Crews on the station apron: hose crew, hand line, ladder hand.
		var at: Vector3 = game.station.global_position + Vector3(6.0, 0, 0)
		var k := 0
		for model in ["hose_crew", "attack_crew", "ladder_hand", "rescue_crew"]:
			var cr = UK.make_rigged(model, game.make_mat(D.AGENT_COLORS[0]))
			game.world.add_child(cr)
			cr.position = at + Vector3(0, 0, -2.4 + k * 1.6)
			cr.rotation.y = PI * 0.75
			crews.append(cr)
			k += 1
		game.camera.size = 6.0
		game.focus_camera(at)
		uids = D.UNIFORMS.keys()
	if n >= 70 and (n - 70) % 12 == 0:
		var i := (n - 70) / 12
		if i > 0:
			_shot("crew_" + str(uids[i - 1]))
		if i >= uids.size():
			quit()
			return false
		UK.set_uniform(str(uids[i]))
	return false
