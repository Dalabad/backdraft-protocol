extends SceneTree
## Encodes one rendered tutorial take (PNG frames) and its voice line into an Ogg Theora
## video with Godot's Movie Maker (FIREGAME-146). Godot writes the file with the same
## libtheora it plays it back with (the libtheora encoder of the Windows ffmpeg build gave
## corrupt blocks).
##
## Run with a fixed frame rate and the take's size, e.g.:
##   godot --audio-driver Dummy --path . --fixed-fps 24 --resolution 640x360 \
##       --write-movie E:/out/1_2.ogv -s res://tools/interview_test/encode_take.gd \
##       -- E:/tmp_interview/takes/1.2 E:/tts-test/elevenlabs/scene_1.2_jana.mp3
## Frames are <dir>/f_0001.png, f_0002.png, ...; the voice is an MP3 (optional).

var frames: Array[String] = []
var view: TextureRect
var index := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var dir := args[0]
	var names := Array(DirAccess.get_files_at(dir)).filter(func(f): return f.begins_with("f_") and f.ends_with(".png"))
	names.sort()
	for f: String in names:
		frames.append(dir.path_join(f))
	view = TextureRect.new()
	view.set_anchors_preset(Control.PRESET_FULL_RECT)
	view.stretch_mode = TextureRect.STRETCH_SCALE
	root.add_child(view)
	if args.size() > 1:
		var voice := AudioStreamPlayer.new()
		voice.stream = AudioStreamMP3.load_from_file(args[1])
		root.add_child(voice)
		voice.call_deferred("play")
	_show(0)


func _show(i: int) -> void:
	view.texture = ImageTexture.create_from_image(Image.load_from_file(frames[i]))


func _process(_delta: float) -> bool:
	index += 1
	if index >= frames.size():
		return true
	_show(index)
	return false
