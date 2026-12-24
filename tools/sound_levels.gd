extends SceneTree
## Records how loud the game is: plays the test map with every volume slider at 100 % and saves what the
## music, the game sounds and the sirens send to the speakers as files (<scene>_music.wav, _game, _siren).
## tools/sounds/levels.py compares them. Nothing is written to the player's saves.
##   Godot --headless --audio-driver Dummy --path . -s res://tools/sound_levels.gd -- <out dir> <scene> [seconds]
## Scenes: see _scene().
const MainScript = preload("res://scripts/core/main.gd")
const Autopilot = preload("res://scripts/core/autopilot.gd")
const FloodScript = preload("res://scripts/world/flood.gd")

const SETTLE := 6.0  # seconds before the recording: fades and beds have come up

var game: Node
var think := false  # the autopilot sends the engines to the fires
var _think_left := 0.0


func _initialize() -> void:
	game = MainScript.new()
	root.add_child(game)
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var scene: String = args[1]
	var secs := float(args[2]) if args.size() > 2 else 20.0
	root.size = Vector2i(1600, 900)
	for k in ["vol_all", "vol_siren", "vol_fx", "vol_music"]:
		game.settings.values[k] = 1.0
	game.audio.muted = false
	game.tmap.start()
	game.settings.apply()
	game.audio.set_shift_over(false)
	await _scene(scene)
	await _seconds(SETTLE)
	var recorders := {}
	for bus in ["Music", "Game", "Siren", "Ui"]:
		var i := AudioServer.get_bus_index(bus)
		if i >= 0:
			var r := AudioEffectRecord.new()
			AudioServer.add_bus_effect(i, r)
			r.set_recording_active(true)
			recorders[bus] = r
	var heard := {}
	for k in int(secs / 0.25):
		await _seconds(0.25)
		for n in game.audio.active_loops() + game.audio.played:
			heard[n] = int(heard.get(n, 0)) + 1
	for bus in recorders:
		recorders[bus].set_recording_active(false)
		var wav: AudioStreamWAV = recorders[bus].get_recording()
		if wav != null:
			wav.save_to_wav(args[0].path_join("%s_%s.wav" % [scene, str(bus).to_lower()]))
	print("LEVELS %s zoom %.0f track %s heard %s" % [scene, game.cam_zoom, game.audio.music.track, heard.keys()])
	quit()


func _seconds(s: float) -> void:
	var until := Time.get_ticks_msec() + int(s * 1000.0)
	while Time.get_ticks_msec() < until:
		await process_frame
		_think_left -= 1.0 / 60.0
		if think and _think_left <= 0.0:
			_think_left = 1.0
			Autopilot.think(game, false)


func _look(at: Vector3, zoom: float) -> void:
	game.cam_zoom = zoom
	game.view.apply_zoom()
	game.focus_camera(at)


func _scene(scene: String) -> void:
	var dir = game.incident_dir
	var house: Vector3 = game.cell_to_world(game.grid.building_tiles[game.tmap._houses()[0]][0])
	match scene:
		"start":  # as the test map opens
			pass
		"near":  # close to a burning house, nobody there
			_look(house, 14.0)
		"far":  # the whole map
			_look(house, 60.0)
		"drive":  # the engines leave for the fires
			think = true
			_look(game.station.bay_center(3), 24.0)
		"drive_far":  # ... seen from high up
			think = true
			_look(game.station.bay_center(3), 60.0)
		"fight":  # the engines at work
			think = true
			_look(house, 20.0)
			await _seconds(14.0)
		"flood":
			dir._start_flood(FloodScript.Kind.HYDRANT)
			for id in ["pump_a", "pump_b"]:
				game.floods.back().tasks.get_task(id).done = true
			_look(game.floods.back().centre(), 18.0)
		"gas":
			dir.gas_leak()
			_look(game.gas_leaks.back().centre(), 18.0)
		"storm":
			dir.storm()
			game.storm.skip_ramp()
