# Headless regression test for Story mode endings. Run:
#   godot --headless --path . -s res://tests/story_endings_test.gd --quit-after 3600
# Loads every roster fighter's story script via GameState.start_story() and steps
# StoryScreen from PROLOGUE through all fights (PRE_FIGHT -> POST_WIN) to EPILOGUE
# and back to the main menu, checking for errors and complete ending progression.
# Exit code 1 on failure.
extends SceneTree

const STORY_SCENE := "res://scenes/story_screen.tscn"
const MAIN_MENU_SCENE := "res://scenes/main_menu.tscn"
const SCRATCH_SAVE := "user://story_endings_test.cfg"
const MAX_LINE_STEPS := 64
const MAX_SCENE_FRAMES := 240

var fails := 0
var errors := ScriptErrorCounter.new()


class ScriptErrorCounter extends Logger:
	var mutex := Mutex.new()
	var script_count := 0
	var first_script := ""
	var engine_count := 0
	var first_engine := ""

	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		var text := "%s %s (%s:%d %s)" % [code, rationale, file, line, function]
		mutex.lock()
		if error_type == ERROR_TYPE_SCRIPT:
			script_count += 1
			if first_script == "":
				first_script = text.strip_edges()
		elif error_type == ERROR_TYPE_ERROR and not text.contains("material"):
			engine_count += 1
			if first_engine == "":
				first_engine = text.strip_edges()
		mutex.unlock()


func check(label: String, ok: bool, extra := "") -> void:
	print(("PASS  " if ok else "FAIL  ") + label + ("  [" + extra + "]" if extra != "" else ""))
	if not ok:
		fails += 1


func _open_scene(path: String) -> Node:
	var err := change_scene_to_file(path)
	if err != OK:
		return null
	for _i in MAX_SCENE_FRAMES:
		await process_frame
		if current_scene != null and current_scene.scene_file_path == path:
			await process_frame
			return current_scene
	return null


func _wait_for_scene(path: String) -> Node:
	for _i in MAX_SCENE_FRAMES:
		await process_frame
		if current_scene != null and current_scene.scene_file_path == path:
			await process_frame
			return current_scene
	return null


func _remove_scratch(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _press_continue(screen: Node) -> bool:
	var btn := screen.get("_continue_button") as Button
	if btn == null:
		return false
	btn.pressed.emit()
	return true


func _matches_dialogue_entry(gs: Node, screen: Node, entry: Dictionary) -> bool:
	var speaker: CharacterData = gs.find_character(StringName(str(entry.get("who", ""))))
	return speaker != null and screen.speaker_label.text == speaker.display_name.to_upper() \
		and screen.text_label.text == str(entry.get("line", ""))


func _run_fighter_story(gs: Node, character: CharacterData) -> void:
	var id := String(character.id)
	StoryRun.reset_progress(id)
	check("%s: starts uncleared" % id, not StoryRun.is_story_cleared(id) and StoryRun.get_progress(id) == 0)

	gs.start_story(character)
	var run: StoryRun = gs.story
	check("%s: GameState.start_story initializes StoryRun" % id,
		gs.is_story() and run != null and run.player == character and not run.story_data.is_empty())
	if run == null:
		return

	check("%s: story has intro, fights, rival, and ending" % id,
		not run.intro_lines.is_empty() and not run.fights.is_empty()
		and gs.find_character(StringName(run.rival_id)) != null and not run.ending_lines.is_empty(),
		"intro=%d fights=%d rival=%s ending=%d" % [run.intro_lines.size(), run.fights.size(), run.rival_id, run.ending_lines.size()])
	if run.fights.is_empty():
		return

	var screen := await _open_scene(STORY_SCENE)
	check("%s: story_screen opens in PROLOGUE" % id,
		screen != null and run.state == StoryRun.State.INTRO and screen.header_title.text == "PROLOGUE")
	if screen == null:
		return

	# Step through intro dialogue.
	var intro_seen: Array[String] = []
	var guard := 0
	while run.state == StoryRun.State.INTRO and guard < MAX_LINE_STEPS:
		intro_seen.append(screen.text_label.text)
		if not _press_continue(screen):
			check("%s: ContinueButton exists in PROLOGUE" % id, false)
			return
		guard += 1
	check("%s: all intro lines displayed and transition to PRE_FIGHT" % id,
		intro_seen == run.intro_lines and run.state == StoryRun.State.PRE_FIGHT
		and run.fight_index == 0 and run.dialogue_index == 0
		and screen.left_portrait.texture == character.portrait,
		"seen=%d/%d state=%d" % [intro_seen.size(), run.intro_lines.size(), run.state])

	# Step through every fight's pre-fight dialogue, simulated win, and post-win dialogue.
	var rival_seen := false
	for fight_idx in run.fights.size():
		if run.state != StoryRun.State.PRE_FIGHT or run.fight_index != fight_idx:
			check("%s: reached PRE_FIGHT for fight %d" % [id, fight_idx + 1], false,
				"state=%d fight_index=%d" % [run.state, run.fight_index])
			return

		var opp_id := run.current_opponent_id()
		var stage_path := run.current_stage_path()
		var opp_ok: bool = gs.p2_character != null and gs.p2_character.id == opp_id \
			and screen.left_portrait.texture == character.portrait \
			and screen.right_portrait.texture == gs.p2_character.portrait
		var stage_ok: bool = gs.stage_path == stage_path and ResourceLoader.exists(stage_path) and gs.stage_name(stage_path) != ""
		check("%s: fight %d resolves opponent '%s' and stage" % [id, fight_idx + 1, opp_id],
			opp_ok and stage_ok and screen.right_side.visible, stage_path)
		if run.is_rival_fight():
			rival_seen = true
			check("%s: fight %d marks rival battle" % [id, fight_idx + 1],
				screen.header_subtitle.text.begins_with("RIVAL BATTLE"), screen.header_subtitle.text)
		if run.is_final_fight():
			check("%s: fight %d marks final battle" % [id, fight_idx + 1],
				screen.header_subtitle.text.begins_with("FINAL BATTLE"), screen.header_subtitle.text)

		var before_lines: Array = run.current_dialogue_lines()
		var before_ok := not before_lines.is_empty()
		for line_idx in before_lines.size():
			if not _matches_dialogue_entry(gs, screen, before_lines[line_idx]):
				before_ok = false
			if line_idx + 1 < before_lines.size():
				if not _press_continue(screen):
					before_ok = false
					break
		# Do not advance past the final PRE_FIGHT line (that launches loading_screen/fight);
		# verify advance_dialogue() reports end-of-section, then transition to POST_WIN as FightManager does.
		if run.advance_dialogue():
			before_ok = false
		check("%s: fight %d pre-fight dialogue completes" % [id, fight_idx + 1], before_ok,
			"%d line(s)" % before_lines.size())

		run.state = StoryRun.State.POST_WIN
		run.dialogue_index = 0
		screen = await _open_scene(STORY_SCENE)
		if screen == null or screen.header_title.text != "VICTORY!":
			check("%s: fight %d POST_WIN screen opens" % [id, fight_idx + 1], false)
			return

		var after_lines: Array = run.current_dialogue_lines()
		var after_seen := 0
		var after_ok := not after_lines.is_empty()
		guard = 0
		while run.state == StoryRun.State.POST_WIN and guard < MAX_LINE_STEPS:
			if after_seen < after_lines.size() and not _matches_dialogue_entry(gs, screen, after_lines[after_seen]):
				after_ok = false
			after_seen += 1
			if not _press_continue(screen):
				after_ok = false
				break
			guard += 1
		check("%s: fight %d post-win dialogue completes" % [id, fight_idx + 1],
			after_ok and after_seen == after_lines.size(), "%d line(s)" % after_seen)

	check("%s: rival fight encountered" % id, rival_seen, run.rival_id)
	check("%s: reaches EPILOGUE and saves cleared state" % id,
		run.cleared and run.state == StoryRun.State.ENDING and run.dialogue_index == 0
		and StoryRun.is_story_cleared(id) and screen.header_title.text == "EPILOGUE"
		and not screen.right_side.visible)

	# Step through ending dialogue until StoryScreen returns to the main menu.
	var ending_seen: Array[String] = []
	guard = 0
	while not screen.get("_is_transitioning") and guard < MAX_LINE_STEPS:
		ending_seen.append(screen.text_label.text)
		if not _press_continue(screen):
			check("%s: ContinueButton exists in EPILOGUE" % id, false)
			return
		guard += 1

	var menu := await _wait_for_scene(MAIN_MENU_SCENE)
	check("%s: all ending lines shown and finishes to main menu" % id,
		ending_seen == run.ending_lines and menu != null and gs.story == null,
		"lines=%d/%d" % [ending_seen.size(), run.ending_lines.size()])


func _initialize() -> void:
	OS.add_logger(errors)
	await process_frame

	var gs := root.get_node_or_null("GameState")
	var prev_save := StoryRun.save_path
	StoryRun.save_path = SCRATCH_SAVE
	_remove_scratch(SCRATCH_SAVE)

	if gs == null:
		check("GameState autoload is present", false)
	else:
		check("roster is not empty", not gs.roster.is_empty(), "%d fighter(s)" % gs.roster.size())
		var story_files := Array(ResourceLoader.list_directory("res://data/story")).filter(
			func(f: String) -> bool: return f.ends_with(".json"))
		check("every story JSON corresponds to a roster fighter",
			story_files.size() == gs.roster.size(),
			"%d json / %d roster" % [story_files.size(), gs.roster.size()])

		for character: CharacterData in gs.roster:
			await _run_fighter_story(gs, character)

		gs.story = null
		gs.mode = gs.Mode.VS_CPU

	_remove_scratch(SCRATCH_SAVE)
	StoryRun.save_path = prev_save

	check("no script errors logged", errors.script_count == 0, errors.first_script)
	check("no engine errors logged", errors.engine_count == 0, errors.first_engine)

	print("\n%d failure(s)" % fails)
	quit(1 if fails else 0)
