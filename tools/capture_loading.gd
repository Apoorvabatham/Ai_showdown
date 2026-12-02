extends SceneTree
## Captures the loading screen (windowed) for a few matchups into docs/review/qa/.
##   godot-q --path . -s res://tools/capture_loading.gd

const OUT_DIR := "res://docs/review/qa/"
## [file, p1 id, p2 id, stage]
const SHOTS := [
	["loading_after", &"jensen", &"sundar", "res://scenes/stages/server_farm.tscn"],
	["loading_agi", &"algorithm", &"algorithm", "res://scenes/stages/senate.tscn"],
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var gs = root.get_node("GameState")
	for shot: Array in SHOTS:
		gs.mode = gs.Mode.VS_CPU
		gs.player_character = gs.find_character(shot[1])
		gs.p2_character = gs.find_character(shot[2])
		gs.stage_path = shot[3]
		gs.go_to_fight(self)
		for i in 6:
			await process_frame
		var image := root.get_texture().get_image()
		if image.get_size() != Vector2i(1920, 1080):
			image.resize(1920, 1080, Image.INTERPOLATE_LANCZOS)
		image.save_jpg(OUT_DIR + shot[0] + ".jpg", 0.88)
		print("saved ", shot[0])
		change_scene_to_file("res://scenes/main_menu.tscn")
		for i in 10:
			await process_frame
	quit()
