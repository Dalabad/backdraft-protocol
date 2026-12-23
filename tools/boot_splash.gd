extends SceneTree
## Makes the engine's splash picture, assets/ui/boot_splash.png: the first frame of the loading screen
## (scripts/ui/loading_screen.gd). Run it again after changing how that screen starts:
##   godot --audio-driver Dummy --path . -s res://tools/boot_splash.gd
## 21:9, shown at the window's full height (boot_splash/stretch_mode): a 16:9 window cuts off the sides and
## shows exactly what the screen itself does.

const SIZE := Vector2i(2520, 1080)


func _initialize() -> void:
	var vp := SubViewport.new()
	vp.size = SIZE
	vp.size_2d_override = Vector2i(2100, 900)  # the project's 900 px high canvas
	vp.size_2d_override_stretch = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var screen: Node = load("res://scenes/loading.tscn").instantiate()
	screen.still = true
	vp.add_child(screen)
	for i in 20:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	print("boot_splash.png: ", error_string(img.save_png("res://assets/ui/boot_splash.png")))
	quit()
