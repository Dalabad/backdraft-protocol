extends SceneTree
## Shop check (P11): the vehicle picker for buying (picker_buy.png, new engines still
## locked) and swapping (picker_swap.png, unlocked, one card picked), and with every model
## unlocked (picker_carriers.png: the troop carrier row), saved to the folder
## given after "--". Uses a scratch save folder (user://_shop_shot), never the player's saves.
##   Godot --audio-driver Dummy --path . -s res://tools/shop_shot.gd -- <out dir>

var game
var out := ""
var n := 0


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
		var tdir := "user://_shop_shot"
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(tdir))
		game.saves.dir = tdir
		game.saves.active = 1
		game.career.load_slot()
		game.career.lifetime = 4
		game.bank = 900
		game.station_vehicles.assign(["engine", "carrier", ""])
		game.hud.picker.open_buy(2)
	if n == 20:
		_shot("picker_buy")
		game.hud.picker.close()
		game.career.lifetime = 12
		game.hud.picker.open_swap(0)
		game.hud.picker._tap("engine_lf16")
	if n == 35:
		_shot("picker_swap")
		game.hud.picker.close()
		game.hud.show_menu()
		game.hud._open_station()
	if n == 50:
		_shot("station_card")
		game.hud.close_cards()
		game.career.lifetime = 40
		game.hud.picker.open_buy(2)
	if n == 70:
		_shot("picker_carriers")
		return true
	return false
