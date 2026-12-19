## Renders the main menu's background, the Server Farm out of focus, to
## assets/ui/menu_background.jpg (a window opens for a moment):
##   godot --path . -s res://tools/render_menu_background.gd
extends SceneTree

const SIZE := Vector2i(1280, 720)


func _initialize() -> void:
	await process_frame
	var viewport := SubViewport.new()
	viewport.size = SIZE
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var stage := (load("res://scenes/stages/server_farm.tscn") as PackedScene).instantiate()
	viewport.add_child(stage)
	var camera := Camera3D.new()
	camera.fov = 48.0
	viewport.add_child(camera)
	camera.look_at_from_position(Vector3(0.6, 1.95, 3.6), Vector3(-0.5, 1.4, -6.5))
	camera.current = true
	for i in 40:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	image.convert(Image.FORMAT_RGB8)
	# Out of focus: shrinking with a wide filter and growing back smoothly.
	image.resize(SIZE.x / 7, SIZE.y / 7, Image.INTERPOLATE_LANCZOS)
	image.resize(SIZE.x, SIZE.y, Image.INTERPOLATE_CUBIC)
	image.adjust_bcs(0.6, 1.0, 1.0)
	image.save_jpg("res://assets/ui/menu_background.jpg", 0.88)
	quit()
