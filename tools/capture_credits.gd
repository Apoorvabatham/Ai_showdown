extends SceneTree
## Windowed 1920x1080 screenshot of the Credits screen: godot-q --path . -s res://tools/capture_credits.gd -- <out.jpg> [scrolled]
func _initialize() -> void:
	await process_frame
	var settings: Node = root.get_node("Settings")
	settings.display_mode = settings.DisplayMode.WINDOWED
	settings.window_size = settings.WINDOW_SIZES.find(Vector2i(1920, 1080))
	settings.apply_display()
	for i in 10:
		await process_frame
	var args := OS.get_cmdline_user_args()
	change_scene_to_file("res://scenes/credits.tscn")
	for i in 20:
		await process_frame
	if "scrolled" in args:
		var scroll: ScrollContainer = current_scene.get_node("Scroll") if current_scene.has_node("Scroll") else current_scene.find_child("Scroll", true, false)
		for i in 240:
			await process_frame
	await create_timer(0.5).timeout
	var img := root.get_texture().get_image()
	img.save_jpg(ProjectSettings.globalize_path(args[0]), 0.9)
	quit()
