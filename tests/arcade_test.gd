# Headless Arcade ladder test. Run:
#   godot --headless --path . -s res://tests/arcade_test.gd --quit-after 3600
# Runs the smallest real part of the Arcade ladder (first regular stage + final boss)
# for every roster fighter CPU vs CPU and checks each reaches its ending and credits
# back to the main menu without script or engine errors. Exit code 1 on failure.
extends SceneTree

const SPEED := 50.0
const TICKS_PER_FRAME := 240
const MAX_FIGHT_TICKS := 6 * (99 * 60 + 110 + 210)
const FIGHTER_TIMEOUT_MS := 120_000

const MAIN_MENU := "res://scenes/main_menu.tscn"
const CHARACTER_SELECT := "res://scenes/character_select.tscn"
const VS_SCREEN := "res://scenes/vs_screen.tscn"
const FIGHT := "res://scenes/fight.tscn"
const ARCADE_END := "res://scenes/arcade_end.tscn"

const SCRATCH_ARCADE := "user://arcade_test_arcade.cfg"
const SCRATCH_SETTINGS := "user://arcade_test_settings.cfg"
const ArcadeEndings := preload("res://scripts/arcade/arcade_endings.gd")


class ErrorLog extends Logger:
	var mutex := Mutex.new()
	var lines: Array[String] = []
	var ignored := 0

	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return
		var text := "%s %s (%s:%d %s)" % [code, rationale, file, line, function]
		mutex.lock()
		if error_type != ERROR_TYPE_SCRIPT and text.contains("material"):
			ignored += 1
		else:
			lines.append(("SCRIPT ERROR: " if error_type == ERROR_TYPE_SCRIPT else "ERROR: ") + text.strip_edges())
		mutex.unlock()

	func take() -> Array[String]:
		mutex.lock()
		var out := lines.duplicate()
		lines.clear()
		mutex.unlock()
		return out


var gs: Node
var settings: Node
var errors := ErrorLog.new()
var fails := 0
var _deadline := 0
var _reason := ""
var _last_fight := 0
var _p2_idle := false
var _seed := 100
var _frames_run := 0
var _time_scale := SPEED


func check(label: String, ok: bool, extra := "") -> void:
	print(("PASS  " if ok else "FAIL  ") + label + ("  [" + extra + "]" if extra != "" else ""))
	if not ok:
		fails += 1


func _initialize() -> void:
	OS.add_logger(errors)
	await _frame()
	gs = root.get_node("GameState")
	settings = root.get_node("Settings")

	var settings_path: String = settings.PATH
	var had_settings := FileAccess.file_exists(settings_path)
	var settings_bytes := FileAccess.get_file_as_bytes(settings_path) if had_settings else PackedByteArray()
	var arcade_path := ArcadeRun.save_path
	var recorder_was_enabled := ReplayRecorder.enabled

	settings.PATH = SCRATCH_SETTINGS
	settings.save_settings()
	ArcadeRun.save_path = SCRATCH_ARCADE
	ReplayRecorder.enabled = false
	_clear_scratch()

	var total_start := Time.get_ticks_msec()
	await _run_all()
	var total_seconds := (Time.get_ticks_msec() - total_start) / 1000.0

	Engine.time_scale = 1.0
	ReplayRecorder.enabled = recorder_was_enabled
	ArcadeRun.save_path = arcade_path
	_clear_scratch()
	settings.PATH = settings_path
	if had_settings:
		var file := FileAccess.open(settings_path, FileAccess.WRITE)
		file.store_buffer(settings_bytes)
		file.close()
	elif FileAccess.file_exists(settings_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(settings_path))

	change_scene_to_file(MAIN_MENU)
	for i in 4:
		await process_frame
	if current_scene:
		current_scene.free()

	print("\nARCADE TEST: finished in %.1fs (%d frames, %d ignored material error(s))" % [
		total_seconds, _frames_run, errors.ignored])
	print("\n%d failure(s)" % fails)
	quit(1 if fails else 0)


func _run_all() -> void:
	var roster: Array[CharacterData] = gs.roster.duplicate()
	check("roster is not empty", not roster.is_empty(), "%d fighter(s)" % roster.size())
	var final_boss: CharacterData = gs.find_character(gs.FINAL_BOSS)
	check("final boss '%s' exists" % gs.FINAL_BOSS, final_boss != null)
	if roster.is_empty() or final_boss == null:
		return

	for character: CharacterData in roster:
		await _run_fighter(character, roster.size(), final_boss)


func _run_fighter(character: CharacterData, roster_size: int, final_boss: CharacterData) -> void:
	_reason = ""
	_last_fight = 0
	_p2_idle = false
	_time_scale = SPEED
	errors.take()
	var start_ms := Time.get_ticks_msec()
	_deadline = start_ms + FIGHTER_TIMEOUT_MS

	var ok := await _play_arcade_for(character, roster_size, final_boss)
	var logged := errors.take()
	if ok and not logged.is_empty():
		ok = false
		_reason = "%d error(s) logged: %s" % [logged.size(), logged[0]]
	elif not ok and not logged.is_empty():
		_reason += " | first error: " + logged[0]

	var seconds := (Time.get_ticks_msec() - start_ms) / 1000.0
	check("Arcade ending reached for %s (%.1fs)" % [character.id, seconds], ok, _reason)
	if not ok:
		for line in logged.slice(0, 5):
			print("    ", line)
		await _recover()


func _play_arcade_for(character: CharacterData, roster_size: int, final_boss: CharacterData) -> bool:
	if current_scene == null or current_scene.scene_file_path != MAIN_MENU:
		change_scene_to_file(MAIN_MENU)
	var menu := await _wait_scene(MAIN_MENU, "main menu")
	if menu == null:
		return false
	await _frames(2)

	menu.arcade_button.pressed.emit()
	var select := await _wait_scene(CHARACTER_SELECT, "character select")
	if select == null:
		return false
	await _frames(2)
	select._select(character)

	var run: ArcadeRun = gs.arcade
	if run == null or run.player != character:
		return _fail("Arcade run did not start for %s" % character.id)
	var is_boss_pick := character == final_boss
	var expected_boss: CharacterData = character if is_boss_pick else final_boss
	var expected_stages := roster_size if is_boss_pick else roster_size - 1
	if run.stages.size() != expected_stages or not run.stages[-1].boss or run.stages[-1].character != expected_boss:
		return _fail("unexpected ladder for %s (stages %d, boss %s)" % [
			character.id, run.stages.size(), run.stages[-1].character.id])

	var fights := 0
	var continues := 0
	while true:
		var vs := await _wait_scene(VS_SCREEN, "VS screen")
		if vs == null:
			return false
		await _frames(2)
		await _tap_action("ui_accept")

		while true:
			var fight := await _fight_scene()
			if fight == null:
				return false
			if run.is_final():
				var f2: Fighter = fight.fighters[1]
				if f2.data != expected_boss or f2.meter != Fighter.MAX_METER \
						or fight.ai.difficulty != AIController.Difficulty.HARD or f2.alt != is_boss_pick:
					return _fail("boss fight setup mismatch for %s" % character.id)
			var winner := await _play_fight(fight, "idle" if _p2_idle else "keep")
			if winner < 0:
				return false
			fights += 1
			if winner != 0:
				_p2_idle = true
				continues += 1
				if fights > 8:
					return _fail("P1 CPU kept losing")
				if not _press_result(fight, "%RematchButton"):
					return false
				_last_fight = 0
				continue
			_p2_idle = false
			if run.cleared:
				if not _press_result(fight, "%RematchButton"):
					return false
				break
			if not run.is_final():
				run.stage = run.stages.size() - 1
			if not _press_result(fight, "%RematchButton"):
				return false
			break
		if run.cleared:
			break

	# Hold real time scale on arcade_end so AUTO_CREDITS_SECONDS does not trigger before inspection.
	_time_scale = 1.0
	var end := await _wait_scene(ARCADE_END, "Arcade ending screen")
	if end == null:
		return false
	await _frames(3)
	if not run.cleared:
		return _fail("Arcade run reached arcade_end without cleared=true")

	var expected_ending: Dictionary = ArcadeEndings.get_ending(character)
	var title_label := end.find_child("EndingTitle", true, false) as Label
	var text_label := end.find_child("EndingText", true, false) as Label
	var has_ending_ui := end.find_child("EndingPanel", true, false) != null \
		and end.find_child("VignetteViewport", true, false) != null \
		and title_label != null and title_label.text == String(expected_ending.get("title", "")) \
		and text_label != null and text_label.text == "\n".join(expected_ending.get("lines", PackedStringArray()))
	if not has_ending_ui:
		return _fail("ending UI/text mismatch on arcade_end for %s" % character.id)
	var ending_title := title_label.text

	var cont_btn := end.find_child("ContinueButton", true, false) as Button
	if cont_btn == null:
		return _fail("ContinueButton missing on arcade_end")
	cont_btn.pressed.emit()
	await _frames(2)
	if end.get("_credits") == null:
		return _fail("credits did not start on arcade_end")
	cont_btn.pressed.emit()

	_time_scale = SPEED
	if await _wait_scene(MAIN_MENU, "main menu after ending") == null:
		return false
	if gs.arcade != null:
		return _fail("GameState.arcade not cleared on return to main menu")
	_reason = "%d fight(s), %d continue(s), score %d, title '%s'" % [
		fights, continues, run.score, ending_title]
	return true


func _play_fight(fight: Node, p2_mode: String) -> int:
	fight.set_physics_process(false)
	var fighters: Array = fight.fighters
	_seed += 1
	var p1_ai := AIController.new(AIController.Difficulty.HARD, _seed)
	p1_ai.attach(fighters[0])
	fighters[0].controller = p1_ai
	if p2_mode == "ai":
		fighters[1].controller = fight.ai
	elif p2_mode == "idle":
		fighters[1].controller = FighterController.new()

	var result_panel: Control = fight.hud.result_panel
	var ticks := 0
	while not result_panel.visible:
		for i in TICKS_PER_FRAME:
			fight.step()
			ticks += 1
			if result_panel.visible:
				break
		if ticks > MAX_FIGHT_TICKS:
			_fail("fight stuck after %d ticks (phase %d, round %d)" % [ticks, fight.phase, fight.round_number])
			return -1
		if _expired():
			_fail("timeout during fight (phase %d, round %d)" % [fight.phase, fight.round_number])
			return -1
		await _frame()
		if not is_instance_valid(fight) or current_scene != fight:
			_fail("left fight before result")
			return -1
	if fight.phase != fight.Phase.MATCH_OVER:
		_fail("result panel shown outside MATCH_OVER")
		return -1
	await _frames(2)
	return 2 if fight.match_winner == null else fighters.find(fight.match_winner)


func _fight_scene() -> Node:
	while true:
		var scene := current_scene
		if scene and scene.scene_file_path == FIGHT and scene.get_instance_id() != _last_fight and scene.is_node_ready():
			_last_fight = scene.get_instance_id()
			await _frame()
			return scene
		if _expired():
			_fail("timeout waiting for fight scene (at %s)" % _scene_name())
			return null
		await _frame()
	return null


func _wait_scene(path: String, what: String) -> Node:
	while true:
		var scene := current_scene
		if scene and scene.scene_file_path == path and scene.is_node_ready():
			return scene
		if _expired():
			_fail("timeout waiting for %s (at %s)" % [what, _scene_name()])
			return null
		await _frame()
	return null


func _press_result(fight: Node, button_path: String) -> bool:
	var btn := fight.hud.get_node_or_null(button_path) as Button
	if btn == null or not btn.is_visible_in_tree():
		return _fail("result button %s missing or hidden" % button_path)
	btn.pressed.emit()
	return true


func _tap_action(action: String) -> void:
	for pressed in [true, false]:
		var event := InputEventAction.new()
		event.action = action
		event.pressed = pressed
		Input.parse_input_event(event)
		await _frame()


func _recover() -> void:
	paused = false
	_time_scale = SPEED
	Engine.time_scale = 1.0
	gs.mode = gs.Mode.VS_CPU
	gs.arcade = null
	change_scene_to_file(MAIN_MENU)
	_deadline = Time.get_ticks_msec() + 30_000
	await _wait_scene(MAIN_MENU, "main menu recovery")


func _frame() -> void:
	Engine.time_scale = _time_scale
	await process_frame
	_frames_run += 1


func _frames(n: int) -> void:
	for i in n:
		await _frame()


func _expired() -> bool:
	return Time.get_ticks_msec() > _deadline


func _fail(reason: String) -> bool:
	if _reason == "":
		_reason = reason
	return false


func _scene_name() -> String:
	return current_scene.scene_file_path.get_file() if current_scene else "no scene"


func _clear_scratch() -> void:
	for path in [SCRATCH_ARCADE, SCRATCH_SETTINGS]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
