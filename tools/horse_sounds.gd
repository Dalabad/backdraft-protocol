extends SceneTree
## Listening check for the horse carriage: writes its sounds as WAV files to the folder given after "--"
## (a Windows path): a drive (walk, gallop on paving, gallop on grass) with the hoofbeats timed by
## horse_team.gd as in the game, and each call of the horses.
##   Godot --headless --audio-driver Dummy --path . -s res://tools/horse_sounds.gd -- <out dir>

const Synth = preload("res://scripts/audio/synth.gd")
const HorseTeam = preload("res://scripts/units/horse_team.gd")
const RUN := [[2.5, 1.0, true], [5.0, 4.2, true], [5.0, 4.2, false]]  # [seconds, u/s, paved]


func _initialize() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	for n in ["snort_a", "snort_b", "nicker", "whinny"]:
		Synth.make(n).save_to_wav(out.path_join(n + ".wav"))
	var mix := PackedFloat32Array()
	mix.resize(int(Synth.RATE * 13.0))
	var team := HorseTeam.new()
	var now := [0.0, true]
	team.hoof_down.connect(func() -> void:
		var names: Array = Synth.HOOF_PAVED if now[1] else Synth.HOOF_SOFT
		_mix_in(mix, Synth.make(names.pick_random()), now[0], -1.0 if now[1] else -7.0))
	for part in RUN:
		now[1] = part[2]
		for i in int(part[0] * 200.0):
			now[0] += 0.005
			team.step(0.005, part[1], 0.0, false)
	team.free()
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = Synth.RATE
	var bytes := PackedByteArray()
	bytes.resize(mix.size() * 2)
	for i in mix.size():
		bytes.encode_s16(i * 2, int(clampf(mix[i], -1.0, 1.0) * 32000.0))
	w.data = bytes
	w.save_to_wav(out.path_join("drive.wav"))
	print("SOUNDS done")
	quit()


## One strike at `at` seconds, its pitch and loudness a little off like audio.gd make_strikes.
func _mix_in(mix: PackedFloat32Array, w: AudioStreamWAV, at: float, vol_db: float) -> void:
	var pitch := randf_range(0.92, 1.1)
	var amp := db_to_linear(vol_db + randf_range(-2.5, 2.5)) / 32768.0
	var n := w.data.size() / 2
	for i in int(n / pitch):
		var k := int(at * Synth.RATE) + i
		if k < mix.size():
			mix[k] += w.data.decode_s16(mini(int(i * pitch), n - 1) * 2) * amp
