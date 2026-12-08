extends SceneTree
## Screenshot of the mission failed card. Run (not headless):
## godot --audio-driver Dummy -s res://tools/fail_shot.gd -- <out_dir>
const MainScript = preload("res://scripts/core/main.gd")
var game: Node
func _initialize() -> void:
	game = MainScript.new()
	root.add_child(game)
	_run.call_deferred()
func _run() -> void:
	root.size = Vector2i(1600, 900)
	game.start_mission(1, 42)
	game.hud.show_game()
	game.manual_step = true
	for i in 100:
		game.step(0.1)
	game.victims_saved = 4
	game.tiles_extinguished = 12
	game.buildings_lost = 1
	game.victims_lost = 3
	game._check_end()
	for i in 10:
		await process_frame
	root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0].path_join("fail.png"))
	quit()
