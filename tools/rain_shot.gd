extends "res://tools/promo_shot.gd"
## Rain check (storm.gd): a storm over a burning block by day and at night, close up and far out, light
## rain, then the same view while the game is paused: later, after a pan and a zoom and back again, turned.
## Prints how many pixels differ between two paused pictures of one view (0: the rain hangs still).
##   Godot --audio-driver Dummy --path . -s res://tools/rain_shot.gd -- <out dir> [quality 0..3]

var at := Vector3.ZERO


func _run(_scene: String) -> void:
	save_dir = "user://_rain_shot"
	_setup()
	var args := OS.get_cmdline_user_args()
	game.settings.values.quality = int(args[1]) if args.size() > 1 else 2
	game.settings.apply()
	await _frames(3)
	root.size = Vector2i(1600, 900)
	await _stage(0)
	await _paused_shots()
	for z in [14.0, 30.0, 55.0, 80.0]:
		_look(at, z)
		await _rain_for(0.8)
		_save("day_zoom_%d" % z)
	_look(at, 30.0)
	for r in [0.1, 0.4]:
		await _rain_for(1.0, r)
		_save("day_rain_%d" % roundi(r * 100.0))
	await _stage(2)
	for z in [14.0, 30.0, 80.0]:
		_look(at, z)
		await _rain_for(0.8)
		_save("night_zoom_%d" % z)
	print("SHOT done")
	quit()


## A storm at time of day `tod` over a burning block with three engines at it.
func _stage(tod: int) -> void:
	_shift(tod, FLEET)
	var b := _building(6, 12.0, D.Fire.NORMAL)
	at = _centre(b)
	_burn(b, 0.8)
	_arrive(_send_engines(b), b, 0.8)
	game.manual_step = false  # the rain is only built for a running game
	game.incident_dir.storm()
	game.storm.skip_ramp()
	game.storm.next_call = 99999.0
	game.clouds.set_cover(1.0, 0.0)
	game.clouds.wet = 1.0
	_look(at, 30.0)
	await _rain_for(1.5)


## Run the game for `secs`, without lightning, the rain held at `rain`.
func _rain_for(secs := 1.0, rain := 1.0) -> void:
	var until := Time.get_ticks_msec() + int(secs * 1000.0)
	while Time.get_ticks_msec() < until:
		game.storm._next_flash = 99.0
		game.storm._flash = 0.0
		if rain < 1.0:
			game.storm.st = game.storm.St.COMING
			game.storm.t = D.STORM_RAMP * rain
		await process_frame


func _picture() -> Image:
	return root.get_texture().get_image()


## Pixels that differ clearly between two pictures, left and right of the block: the blue lights at it
## flash on while the game is paused.
func _diff(a: Image, b: Image) -> int:
	var n := 0
	for y in range(0, a.get_height(), 2):
		for x in range(0, a.get_width(), 2):
			if x > 420 and x < 1060:
				continue
			var p := a.get_pixel(x, y)
			var q := b.get_pixel(x, y)
			if absf(p.r - q.r) + absf(p.g - q.g) + absf(p.b - q.b) > 0.06:
				n += 1
	return n * 4


func _paused_shots() -> void:
	game.paused = true
	await _frames(4)
	var still := _picture()
	_save("paused_0")
	await _frames(40)
	print("RAIN paused, 40 frames later: %d pixels differ" % _diff(still, _picture()))
	_save("paused_0b_later")
	_look(at + Vector3(14, 0, 0), 30.0)
	await _frames(3)
	_save("paused_1_panned")
	_look(at, 30.0)
	await _frames(3)
	print("RAIN paused, panned and back: %d pixels differ" % _diff(still, _picture()))
	_look(at, 60.0)
	await _frames(3)
	_save("paused_2_zoomed_out")
	_look(at, 15.0)
	await _frames(3)
	_save("paused_3_zoomed_in")
	_look(at, 30.0)
	await _frames(3)
	print("RAIN paused, zoomed and back: %d pixels differ" % _diff(still, _picture()))
	_look(at, 30.0, 135.0)
	await _frames(3)
	_save("paused_4_turned")
	_look(at, 30.0)
	game.hud.visible = true
	game.hud.settings_card.open()
	await _frames(20)
	_save("paused_5_menu")
	game.hud.close_cards()
	game.hud.visible = false
	# Paused in the middle of a lightning flash.
	game.paused = false
	await _rain_for(0.3)
	game.storm.strike(at + Vector3(6, 5, 0))
	await _frames(3)
	game.paused = true
	await create_timer(1.0, true, false, true).timeout
	print("RAIN paused in a flash: flash %.2f, %d bolts" % [game.storm._flash, game.storm._bolts.size()])
	_save("paused_6_flash")
	game.paused = false
	await _rain_for(0.5)
