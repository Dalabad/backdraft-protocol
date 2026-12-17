extends SceneTree
## Language layout check: the menu and its cards, the help card, the skill trees, an unlock
## card, the play HUD and the shift done card in one language, saved to the folder given
## after "--" (menu.png, setup.png, station.png, looks.png, ...). Uses a scratch save folder (user://_language_shot),
## never the player's saves. The player's language setting is not changed.
##   Godot --audio-driver Dummy --path . -s res://tools/language_shot.gd -- <out dir> [de|en] [W H]

const D = preload("res://scripts/core/game_data.gd")

var game
var out := ""
var n := 0
var step := 0
var steps: Array = []
var size := Vector2i(1600, 900)


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0]
	var lang: String = args[1] if args.size() > 1 else "de"
	if args.size() > 3:
		size = Vector2i(int(args[2]), int(args[3]))
	root.size = size
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	steps = [
		func():
			var tdir := "user://_language_shot"
			DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(tdir))
			game.saves.dir = tdir
			game.saves.active = 1
			game.career.load_slot()
			game.settings.values.language = lang
			game.settings.apply()
			game._rebuild_hud(false)
			root.size = size,  # the game sets the window size from its settings on start
		func(): _shot("menu"); game.hud.setup_card.open_setup(1),
		func(): _shot("setup"); game.hud.close_cards(); game.hud.saves_card.open(),
		func(): _shot("saves"); game.hud.close_cards(); game.hud.settings_card.open(),
		func(): _shot("settings"); game.hud.close_cards(); game.hud._open_station(),
		func(): _shot("station"); game.hud._open_looks(),
		func(): _shot("looks"); game.hud.looks.close(); game.hud.close_cards(); game.hud.toggle_help(),
		func(): _shot("help"); game.hud.close_cards(); game.hud.skill_trees.open(),
		func(): _shot("skills"); game.hud.skill_trees.close(); game.hud.unlock_card.show_marks([D.BAR_MARKS[0]]),
		func(): _shot("unlock"); game.hud.unlock_card.next(); game.hud.close_cards(); game.hud.picker.open_buy(2),
		func():
			_shot("picker")
			game.hud.picker.close()
			game.start_mission(1, 42)
			game.hud.show_game(),
		func(): _shot("play"); game._end_mission(true, "shot"),
		func(): pass,
		func(): pass,
		func(): _shot("shift_done"),
	]


func _shot(name: String) -> void:
	root.get_texture().get_image().save_png(out.path_join("%s_%dx%d.png" % [name, root.size.x, root.size.y]))


func _process(_d: float) -> bool:
	n += 1
	if n % 20 != 2:
		return false
	if step >= steps.size():
		return true
	steps[step].call()
	step += 1
	return false
