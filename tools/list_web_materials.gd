## Lists every kind of material the browser build draws, for WebLook.warm_up():
##   godot --path . --rendering-method gl_compatibility -s res://tools/list_web_materials.gd -- --web-skin
## Plays each fighter's super and victory scene on the browser build's stages (about two
## minutes, in a window) and writes data/web_materials.json. Run it after adding materials.
## A folder after "shots=" also saves pictures of every super.
extends SceneTree

const OUT := "res://data/web_materials.json"


func _initialize() -> void:
	await process_frame
	var shots := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("shots="):
			shots = arg.trim_prefix("shots=")
	var gs = root.get_node("GameState")
	var settings = root.get_node("Settings")
	settings.seen_how_to_play = true
	settings.fight_intros = false
	settings.graphics = settings.Graphics.LOW
	for screen in ["main_menu", "character_select"]:
		change_scene_to_file("res://scenes/%s.tscn" % screen)
		await create_timer(1.0).timeout
	for i in gs.roster.size():
		gs.mode = gs.Mode.VS_CPU
		gs.player_character = gs.roster[i]
		gs.p2_character = gs.roster[(i + 3) % gs.roster.size()]
		gs.stage_path = "res://scenes/stages/%s.tscn" % ["server_farm", "senate"][i % 2]
		change_scene_to_file("res://scenes/fight.tscn")
		await process_frame
		await process_frame
		var fight = current_scene
		fight.start_fight_immediately()
		fight._waiting_for_screen = false
		fight.fighters[1].controller = fight.dummy
		for k in 10:
			await process_frame
		fight.fighters[0].position.x = -0.5
		fight.fighters[1].position.x = 0.5
		fight.fighters[0].add_meter(Fighter.MAX_METER)
		fight.round_wins[0] = 1
		Input.action_press("p1_super")
		await create_timer(0.1).timeout
		Input.action_release("p1_super")
		var start := Time.get_ticks_msec()
		for n in 4:
			while Time.get_ticks_msec() - start < [2000, 3800, 5400, 7200][n]:
				await process_frame
			if shots != "":
				var image := root.get_texture().get_image()
				image.resize(426, 240)
				image.save_jpg("%s/%02d_%d.jpg" % [shots, i, n])
		# The K.O. and the victory scene.
		fight.fighters[1].health = 1
		for n in 4:
			Input.action_press("p1_hp")
			await create_timer(0.1).timeout
			Input.action_release("p1_hp")
			await create_timer(0.3).timeout
		for child in fight.get_children():
			if child is VictoryScenePlayer:
				fight.phase = fight.Phase.MATCH_OVER
				child._on_match_won(fight.fighters[0])
		await create_timer(5.0).timeout
		print("%s: %d kinds of material" % [gs.player_character.id, WebLook.seen.size()])
	var list := WebLook.seen.keys()
	list.sort()
	FileAccess.open(OUT, FileAccess.WRITE).store_string(JSON.stringify({"materials": list}, "\t") + "\n")
	quit()
