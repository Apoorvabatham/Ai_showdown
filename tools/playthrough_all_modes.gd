extends SceneTree
## End-to-end "play every mode" check for a release. Boots the game from the title screen
## and drives each mode through its real scenes (main menu, character select, stage
## select, VS screen, loading screen, fight, result menus, Arcade results, Story screens)
## back to the main menu, with the CPU playing both sides (or scripted input) at high
## speed: fights are stepped many simulation ticks per frame and menus run at
## Engine.time_scale = SPEED.
##
## Per mode it reports script/engine errors logged while it ran, stuck states (a timeout
## per mode, and fights that never reach their result menu) and missing scenes/resources:
##   MODE <name>: OK (<seconds>s)   or   MODE <name>: FAIL <reason>
##   PLAYTHROUGH: N/M modes OK
## Exit code 0 when every mode passed.
##
## Run headless (on the owner's laptop through godot-q):
##   godot-q.cmd --headless --path . -s res://tools/playthrough_all_modes.gd [-- story=<id>] [verbose]
## Player files are left alone: settings, Arcade best scores, Story progress and replays go
## to scratch files that are deleted afterwards (and the settings file is restored byte for
## byte as well).
##
## Results covered: Vs CPU is lost (P1 stands still), Quick Match is a time-out draw (both
## stand still for 5 rounds), Versus is won; Arcade goes through a Continue, Story through
## a Retry. Options, Best Scores, Replays (one saved by the fights above is played back)
## and Credits run after the modes. Controls rebinds a P1 key through the real UI (and
## restores it); Replay Manage keeps and deletes a replay with real key presses.

## Menus, timers and tweens run this much faster than real time.
const SPEED := 20.0
## Simulation ticks per rendered frame while a fight is being played out.
const TICKS_PER_FRAME := 240
## A match lasts at most 5 rounds of 99 s plus intros and round ends (a time-out draw
## goes the full distance); well past this the fight is stuck.
const MAX_FIGHT_TICKS := 6 * (99 * 60 + 110 + 210)
## Real-time limit per mode, in seconds.
const TIMEOUTS := {
	"Boot": 180, "Vs CPU": 300, "1v1 Quick Match": 240, "Arcade": 900, "Story": 1200,
	"Versus 2P": 300, "Training": 240, "Demo": 240, "Options": 120, "Controls": 120, "Best Scores": 120,
	"Replays": 240, "Replay Manage": 120, "Credits": 120,
}
## Arcade: regular fights played before the run skips ahead to the boss (then the ending).
const ARCADE_FIGHTS_BEFORE_BOSS := 2
const MAIN_MENU := "res://scenes/main_menu.tscn"
const TITLE := "res://scenes/title.tscn"
const CHARACTER_SELECT := "res://scenes/character_select.tscn"
const STAGE_SELECT := "res://scenes/stage_select.tscn"
const VS_SCREEN := "res://scenes/vs_screen.tscn"
const FIGHT := "res://scenes/fight.tscn"
const ARCADE_END := "res://scenes/arcade_end.tscn"
const STORY_SCREEN := "res://scenes/story_screen.tscn"
const SCENES := [TITLE, MAIN_MENU, CHARACTER_SELECT, STAGE_SELECT, VS_SCREEN, FIGHT, ARCADE_END, STORY_SCREEN,
	"res://scenes/loading_screen.tscn", "res://scenes/options.tscn", "res://scenes/best_scores.tscn",
	"res://scenes/credits.tscn", "res://scenes/replays.tscn", CONTROLS, "res://scenes/fighter/fighter.tscn"]
const SCRATCH_ARCADE := "user://playthrough_arcade.cfg"
const SCRATCH_STORY := "user://playthrough_story.cfg"
const SCRATCH_REPLAYS := "user://playthrough_replays/"
const SCRATCH_SETTINGS := "user://playthrough_settings.cfg"
const OPTIONS := "res://scenes/options.tscn"
const BEST_SCORES := "res://scenes/best_scores.tscn"
const REPLAYS := "res://scenes/replays.tscn"
const CREDITS := "res://scenes/credits.tscn"
const CONTROLS := "res://scenes/controls.tscn"
## The credit the game must keep (AGENTS.md).
const BASED_ON := "Based on 3D Fighter by Clint Christopher Canada"


## Collects errors logged while a mode runs (thread safe: loads log from worker threads).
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
		# The headless renderer can't build materials (same filter as tests/sim_test.gd).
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
var input_setup: Node
var errors := ErrorLog.new()
var _deadline := 0
var _reason := ""
## Instance id of the last fight scene played, so a reloaded fight is told from the old one.
var _last_fight := 0
## After the P1 CPU loses once in a ladder mode, P2 stops fighting back so the run ends.
var _p2_idle := false
var _seed := 100
## `-- verbose`: print each scene change.
var _verbose := "verbose" in OS.get_cmdline_user_args()
var _traced_scene: Node


func _initialize() -> void:
	OS.add_logger(errors)
	await process_frame
	gs = root.get_node("GameState")
	settings = root.get_node("Settings")
	input_setup = root.get_node("InputSetup")
	var settings_path: String = settings.PATH
	var had_settings := FileAccess.file_exists(settings_path)
	var settings_bytes := FileAccess.get_file_as_bytes(settings_path) if had_settings else PackedByteArray()
	settings.PATH = SCRATCH_SETTINGS # Options saves go to a scratch copy
	settings.save_settings()
	var arcade_path := ArcadeRun.save_path
	var story_path := StoryRun.save_path
	var replay_dir := Replay.directory
	ArcadeRun.save_path = SCRATCH_ARCADE
	StoryRun.save_path = SCRATCH_STORY
	Replay.directory = SCRATCH_REPLAYS
	_clear_scratch()

	var all_ok := _check_resources()
	var modes := [
		["Boot", _boot],
		["Vs CPU", _vs_cpu],
		["1v1 Quick Match", _quick_match],
		["Arcade", _arcade],
		["Story", _story],
		["Versus 2P", _versus],
		["Training", _training],
		["Demo", _demo],
		["Options", _options],
		["Controls", _controls],
		["Best Scores", _best_scores],
		["Replays", _replays],
		["Replay Manage", _replay_manage],
		["Credits", _credits],
	]
	var passed := 0
	for entry: Array in modes:
		if await _run_mode(entry[0], entry[1]):
			passed += 1
	Engine.time_scale = 1.0
	print("PLAYTHROUGH: %d/%d modes OK" % [passed, modes.size()])
	if errors.ignored > 0:
		print("(ignored %d headless material error(s))" % errors.ignored)

	ArcadeRun.save_path = arcade_path
	StoryRun.save_path = story_path
	Replay.directory = replay_dir
	_clear_scratch()
	settings.PATH = settings_path
	if had_settings: # (belt and braces: nothing should have written the real file)
		var file := FileAccess.open(settings_path, FileAccess.WRITE)
		file.store_buffer(settings_bytes)
		file.close()
	elif FileAccess.file_exists(settings_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(settings_path))
	# Leave the fight scene's loads and threads a moment to finish before quitting.
	change_scene_to_file(MAIN_MENU)
	for i in 10:
		await process_frame
	quit(0 if all_ok and passed == modes.size() else 1)


func _run_mode(mode_name: String, body: Callable) -> bool:
	_reason = ""
	_p2_idle = false
	errors.take()
	var start := Time.get_ticks_msec()
	_deadline = start + int(TIMEOUTS.get(mode_name, 300)) * 1000
	var ok: bool = await body.call()
	if ok:
		ok = await _wait_scene(MAIN_MENU, "back at the main menu") != null
	var seconds := (Time.get_ticks_msec() - start) / 1000.0
	var logged := errors.take()
	if ok and not logged.is_empty():
		ok = false
		_reason = "%d error(s) logged, first: %s" % [logged.size(), logged[0]]
	elif not ok and not logged.is_empty():
		_reason += " | first error: " + logged[0]
	if ok:
		print("MODE %s: OK (%.1fs)" % [mode_name, seconds])
	else:
		print("MODE %s: FAIL %s (after %.1fs)" % [mode_name, _reason, seconds])
		for line in logged.slice(0, 5):
			print("    ", line)
		await _recover()
	return ok


## Puts the game back on the main menu after a failed mode, so the next one can run.
func _recover() -> void:
	paused = false
	Engine.time_scale = 1.0
	for action in ["p1_right", "p1_lp"]:
		Input.action_release(action)
	gs.mode = gs.Mode.VS_CPU
	gs.arcade = null
	gs.story = null
	change_scene_to_file(MAIN_MENU)
	_deadline = Time.get_ticks_msec() + 60000
	await _wait_scene(MAIN_MENU, "main menu after a failure")


# --- Modes -----------------------------------------------------------------------

func _boot() -> bool:
	change_scene_to_file(TITLE)
	return await _wait_scene(MAIN_MENU, "title screen to hand over to the main menu") != null


func _vs_cpu() -> bool:
	var menu = await _menu()
	if menu == null:
		return false
	menu.start_button.pressed.emit()
	if not await _pick_fighter(0):
		return false
	if not await _pick_stage():
		return false
	return await _single_match(gs.Mode.VS_CPU, false, "keep", 1) # P1 stands still and loses


func _quick_match() -> bool:
	var menu = await _menu()
	if menu == null:
		return false
	if not await _press(menu, "QuickButton"):
		return false
	if not await _pick_fighter(1): # Quick Match goes straight to the VS screen
		return false
	var fight = await _fight_scene() # (the stage is random)
	if fight == null:
		return false
	if gs.rounds_to_win() != 1:
		return _fail("Quick Match should be one round to win, is %d" % gs.rounds_to_win())
	return await _single_match(gs.Mode.QUICK, false, "idle", 2, fight) # both stand still: time-out draw


func _arcade() -> bool:
	var menu = await _menu()
	if menu == null:
		return false
	menu.arcade_button.pressed.emit()
	if not await _pick_fighter(2):
		return false
	var run: ArcadeRun = gs.arcade
	if run == null:
		return _fail("no Arcade run after picking a fighter")
	var fights := 0
	var won := 0
	while true:
		var fight = await _fight_scene()
		if fight == null:
			return false
		# The first fight is thrown (P1 stands still) to go through "Continue".
		var winner := await _play_fight(fight, fights > 0, "idle" if _p2_idle else "keep")
		if winner < 0:
			return false
		fights += 1
		if fights == 1 and winner != 1:
			return _fail("Arcade: the thrown first fight was not lost")
		if winner != 0:
			_p2_idle = fights > 1 # a real loss: P2 stops fighting back
			if fights > 12:
				return _fail("Arcade: P1 keeps losing")
			# "Continue": the same stage again, in the same scene.
			_press_result(fight, "%RematchButton")
			_last_fight = 0 # the fight scene stays; play it again
			continue
		if run.cleared:
			_press_result(fight, "%RematchButton") # "See Ending"
			break
		won += 1
		if won >= ARCADE_FIGHTS_BEFORE_BOSS and not run.is_final():
			run.stage = run.stages.size() - 1 # skip ahead to the boss, then the ending
		_press_result(fight, "%RematchButton") # "Next Stage": VS screen, then the next fight
		if await _wait_scene(VS_SCREEN, "Arcade VS screen") == null:
			return false
	print("    ARCADE: %s, %d fight(s), stage %d/%d, score %d, continues %d" % [run.player.id, fights, run.stage + 1, run.stages.size(), run.score, run.continues])
	var end = await _wait_scene(ARCADE_END, "Arcade results screen")
	if end == null:
		return false
	# At least the thrown fight's continue (the P1 CPU can lose a real fight too).
	if not run.cleared or run.continues < 1:
		return _fail("Arcade results: cleared %s, %d continue(s) (expected at least 1)" % [run.cleared, run.continues])
	await _frames(5)
	if not await _press(end, "ContinueButton"): # rolls the credits
		return false
	await _frames(20)
	if end.get("_credits") == null:
		return _fail("Arcade: credits did not start")
	return await _press(end, "ContinueButton") # back to the main menu


func _story() -> bool:
	var menu = await _menu()
	if menu == null:
		return false
	if menu.story_button == null:
		return _fail("no Story button on the main menu")
	menu.story_button.pressed.emit()
	var pick := 3
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("story="):
			pick = gs.roster.find(gs.find_character(StringName(arg.get_slice("=", 1))))
	if not await _pick_fighter(pick):
		return false
	var run: StoryRun = gs.story
	if run == null or run.fights.is_empty():
		return _fail("no Story run, or no fights in data/story/%s.json" % (gs.player_character.id if gs.player_character else "?"))
	var fights_won := 0
	var losses := 0
	while true:
		# Story screens: advance the dialogue until a fight loads or the story ends.
		var screen = await _wait_scene(STORY_SCREEN, "story screen")
		if screen == null:
			return false
		var lines := 0
		while current_scene == screen and not screen.get("_is_transitioning"):
			if not await _press(screen, "ContinueButton"):
				return false
			lines += 1
			if lines > 400:
				return _fail("story dialogue never ends (state %d)" % run.state)
			await _frame()
		if run.cleared and run.state == StoryRun.State.ENDING:
			break # the epilogue finished: on to the main menu
		while true:
			var fight = await _fight_scene()
			if fight == null:
				return false
			if gs.p2_character == null or fight.fighters[1].data.id != run.current_opponent_id():
				return _fail("story fight %d: opponent '%s' not in the roster" % [run.fight_index + 1, run.current_opponent_id()])
			# The first fight is thrown (P1 stands still) to go through "Retry".
			var winner := await _play_fight(fight, fights_won + losses > 0, "idle" if _p2_idle else "keep")
			if winner < 0:
				return false
			if winner == 0:
				fights_won += 1
				_press_result(fight, "%RematchButton") # "Continue": post-win dialogue
				break
			losses += 1
			if losses > 1:
				_p2_idle = true
			if losses > 10:
				return _fail("Story: P1 keeps losing")
			_press_result(fight, "%RematchButton") # "Retry", in the same scene
			_last_fight = 0
	print("    STORY: %s, %d/%d fights won, %d loss(es), ending reached" % [run.player.id, fights_won, run.fights.size(), losses])
	if fights_won != run.fights.size():
		return _fail("story ended after %d of %d fights" % [fights_won, run.fights.size()])
	return true


func _versus() -> bool:
	var menu = await _menu()
	if menu == null:
		return false
	menu.versus_button.pressed.emit()
	var select = await _wait_scene(CHARACTER_SELECT, "character select")
	if select == null:
		return false
	await _frames(3)
	# P1 and P2 confirm in turn with their own Light Punch (real input events), P2 after
	# moving one tile right.
	await _tap("p1_lp")
	await _tap("p2_right")
	await _tap("p2_lp")
	if not await _pick_stage():
		return false
	if gs.mode != gs.Mode.VERSUS:
		return _fail("mode changed from Versus")
	return await _single_match(gs.Mode.VERSUS, true, "ai")


func _training() -> bool:
	var menu = await _menu()
	if menu == null:
		return false
	menu.training_button.pressed.emit()
	var select = await _wait_scene(CHARACTER_SELECT, "character select")
	if select == null:
		return false
	await _frames(3)
	select._select(gs.roster[4]) # your fighter...
	select._select(gs.roster[5]) # ...then the dummy
	if not await _pick_stage(): # training goes from the stage select straight to the fight
		return false
	var fight = await _fight_scene()
	if fight == null:
		return false
	var training := fight.get_node_or_null("TrainingMode") as TrainingMode
	if training == null:
		return _fail("no TrainingMode node in the training fight")
	fight.set_physics_process(false)
	var p1: Fighter = fight.fighters[0]
	var dummy: Fighter = fight.fighters[1]
	# Walk forward, then reset positions (Backspace).
	Input.action_press("p1_right")
	await _steps(fight, 90)
	Input.action_release("p1_right")
	var spawn: Vector3 = fight.stage.p1_spawn.global_position
	if _flat_distance(p1.position, spawn) < 0.05:
		return _fail("training: P1 did not move with scripted input")
	await _tap("training_reset")
	if _flat_distance(p1.position, spawn) > 0.05:
		return _fail("training reset left P1 %.2f m from the spawn" % _flat_distance(p1.position, spawn))
	# Record the dummy (F6): P1's controls drive it, then F6 again plays it back.
	await _tap("training_record")
	if not training.recording:
		return _fail("training: F6 did not start recording")
	Input.action_press("p1_lp")
	await _steps(fight, 6)
	Input.action_release("p1_lp")
	await _steps(fight, 54)
	await _tap("training_record")
	var dummy_controller := training.dummy_controller
	if training.recording or dummy_controller.recording.is_empty():
		return _fail("training: recording did not stop or is empty")
	if dummy_controller.stance != TrainingDummyController.Stance.PLAYBACK:
		return _fail("training: recording did not switch the dummy to playback")
	if dummy.controller != dummy_controller:
		return _fail("training: dummy did not get its controller back after recording")
	var hits := [0]
	fight.hit_landed.connect(func(attacker: Fighter, _d, _m, _r) -> void:
		if attacker == dummy:
			hits[0] += 1)
	# P1 stands next to the dummy so the recorded punch connects.
	await _tap("training_reset")
	p1.position = dummy.position - (dummy.position - p1.position).normalized() * 0.9
	await _steps(fight, 240)
	await _tap("training_playback") # F7: playback off
	if dummy_controller.stance == TrainingDummyController.Stance.PLAYBACK:
		return _fail("training: F7 did not stop playback")
	await _steps(fight, 60)
	print("    training: recorded %d ticks, playback hits %d" % [dummy_controller.recording.size(), hits[0]])
	fight.hud.show_pause()
	paused = true
	await _frames(2)
	return await _press(fight.hud, "%PauseMenuButton")


func _demo() -> bool:
	var menu = await _menu()
	if menu == null:
		return false
	if not await _press(menu, "DemoButton"):
		return false
	var fight = await _fight_scene()
	if fight == null:
		return false
	if fight.get_node_or_null("DemoMode") == null:
		return _fail("no DemoMode node in the demo fight")
	if not (fight.fighters[0].controller is AIController and fight.fighters[1].controller is AIController):
		return _fail("demo fighters are not both CPU")
	fight.set_physics_process(false)
	await _steps(fight, 3600) # a minute of CPU vs CPU: no K.O., no timer
	if fight.phase != fight.Phase.FIGHT:
		return _fail("demo left the FIGHT phase (phase %d)" % fight.phase)
	for fighter: Fighter in fight.fighters:
		if fighter.health <= 0:
			return _fail("demo fighter knocked out")
	# Any key ends the demo.
	var key := InputEventKey.new()
	key.keycode = KEY_SPACE
	key.physical_keycode = KEY_SPACE
	key.pressed = true
	Input.parse_input_event(key)
	await _frame()
	key = key.duplicate()
	key.pressed = false
	Input.parse_input_event(key)
	return true


func _options() -> bool:
	var menu = await _menu()
	if menu == null:
		return false
	menu.options_button.pressed.emit()
	var options = await _wait_scene(OPTIONS, "Options")
	if options == null:
		return false
	await _frames(3)
	var option: OptionButton = options.difficulty_option
	var before: int = settings.ai_difficulty
	if option.selected != before:
		return _fail("Options shows difficulty %d, the setting is %d" % [option.selected, before])
	var changed := (before + 1) % option.item_count
	_choose_option(option, changed) # as the player picking it
	if settings.ai_difficulty != changed:
		return _fail("picking difficulty %d in Options left the setting at %d" % [changed, settings.ai_difficulty])
	var saved := ConfigFile.new()
	if saved.load(settings.PATH) != OK or int(saved.get_value("game", "ai_difficulty", -1)) != changed:
		return _fail("difficulty %d was not saved to the settings file" % changed)
	if not await _press(options, "%BackButton"):
		return false
	# Reopen: the screen shows the saved value. Then put it back.
	menu = await _menu()
	if menu == null:
		return false
	menu.options_button.pressed.emit()
	options = await _wait_scene(OPTIONS, "Options again")
	if options == null:
		return false
	await _frames(3)
	option = options.difficulty_option
	if option.selected != changed:
		return _fail("reopened Options shows difficulty %d, expected %d" % [option.selected, changed])
	_choose_option(option, before)
	saved.load(settings.PATH)
	if settings.ai_difficulty != before or int(saved.get_value("game", "ai_difficulty", -1)) != before:
		return _fail("restoring the difficulty did not persist")
	print("    options: AI difficulty %d -> %d -> %d, saved and shown again" % [before, changed, before])
	return await _press(options, "%BackButton")


func _controls() -> bool:
	var menu = await _menu()
	if menu == null:
		return false
	menu.options_button.pressed.emit()
	var options = await _wait_scene(OPTIONS, "Options")
	if options == null:
		return false
	await _frames(3)
	if not await _press(options, "ControlsButton"):
		return false
	var screen = await _wait_scene(CONTROLS, "Controls")
	if screen == null:
		return false
	await _frames(3)
	const ACTION := "lp"
	const NEW_KEY := KEY_Y # unused by P1's defaults
	var default_key: int = input_setup.default_bindings().p1[ACTION].key
	if input_setup.bindings.p1[ACTION].key != default_key:
		return _fail("P1 %s starts bound to %d, not the default" % [ACTION, input_setup.bindings.p1[ACTION].key])
	# Rebind as a player: select the binding, wait out the capture grace, press the key.
	if not await _rebind_key(screen, ACTION, NEW_KEY):
		return false
	if input_setup.bindings.p1[ACTION].key != NEW_KEY:
		return _fail("rebinding P1 %s left the binding at %d" % [ACTION, input_setup.bindings.p1[ACTION].key])
	if not _action_has_key("p1_" + ACTION, NEW_KEY) or _action_has_key("p1_" + ACTION, default_key):
		return _fail("InputMap p1_%s does not use the new key only" % ACTION)
	var saved := ConfigFile.new()
	if saved.load(settings.PATH) != OK or int(saved.get_value("controls", "p1_%s_key" % ACTION, -1)) != NEW_KEY:
		return _fail("the new P1 %s key was not saved to the settings file" % ACTION)
	if not _has_button_text(screen, input_setup.key_name(NEW_KEY)):
		return _fail("Controls does not show the new key %s" % input_setup.key_name(NEW_KEY))
	# Back out and reopen: the screen shows the saved binding.
	if not await _press_text(screen, "Back"):
		return false
	options = await _wait_scene(OPTIONS, "Options after Controls")
	if options == null:
		return false
	await _frames(3)
	if not await _press(options, "ControlsButton"):
		return false
	screen = await _wait_scene(CONTROLS, "Controls again")
	if screen == null:
		return false
	await _frames(3)
	if not _has_button_text(screen, input_setup.key_name(NEW_KEY)):
		return _fail("reopened Controls does not show the saved key")
	# Restore the default through the real "Reset to Defaults" button.
	var reset: Button
	for node in screen.find_children("*", "Button", true, false):
		if (node as Button).text == "Reset to Defaults":
			reset = node
	if reset == null:
		return _fail("no 'Reset to Defaults' button on Controls")
	reset.pressed.emit()
	await _frames(3)
	if input_setup.bindings.p1[ACTION].key != default_key or not _action_has_key("p1_" + ACTION, default_key) \
			or _action_has_key("p1_" + ACTION, NEW_KEY):
		return _fail("Reset to Defaults did not restore P1 %s in the bindings / InputMap" % ACTION)
	saved = ConfigFile.new()
	if saved.load(settings.PATH) != OK or int(saved.get_value("controls", "p1_%s_key" % ACTION, -1)) != default_key:
		return _fail("the default P1 %s key was not saved to the settings file" % ACTION)
	print("    controls: P1 %s %s -> %s -> %s (InputMap and settings file followed)" % [ACTION,
		input_setup.key_name(default_key), input_setup.key_name(NEW_KEY), input_setup.key_name(default_key)])
	# Back out (the Back button, then Options' own).
	if not await _press_text(screen, "Back"):
		return false
	options = await _wait_scene(OPTIONS, "Options after resetting")
	if options == null:
		return false
	await _frames(3)
	return await _press(options, "%BackButton")


func _replay_manage() -> bool:
	var menu = await _menu()
	if menu == null:
		return false
	if not await _press(menu, "ReplaysButton"):
		return false
	var screen = await _wait_scene(REPLAYS, "Replays")
	if screen == null:
		return false
	await _frames(3)
	var before: int = screen.replays.size()
	if before < 1:
		return _fail("no replay to manage")
	var target: Replay = screen.replays[0]
	var path := target.path
	if not path.begins_with(SCRATCH_REPLAYS):
		return _fail("replay is not in the scratch folder: " + path)
	var was_kept := target.kept()
	# Keep / unkeep (K) persists in the file.
	(screen.rows[0] as Button).grab_focus()
	await _frames(2)
	await _tap_key(KEY_K)
	var reloaded := Replay.load_file(path)
	if reloaded == null or reloaded.kept() == was_kept:
		return _fail("pressing K did not toggle 'kept' in the replay file")
	if screen.replays.size() != before or screen.replays[0].kept() != reloaded.kept():
		return _fail("the list does not show the toggled keep state")
	var kept_now: bool = reloaded.kept()
	(screen.rows[0] as Button).grab_focus()
	await _frames(2)
	await _tap_key(KEY_K)
	reloaded = Replay.load_file(path)
	if reloaded == null or reloaded.kept() != was_kept:
		return _fail("pressing K again did not restore 'kept' in the replay file")
	# Delete (Delete, twice): the first press only arms it.
	(screen.rows[0] as Button).grab_focus()
	await _frames(2)
	await _tap_key(KEY_DELETE)
	if screen.replays.size() != before or not FileAccess.file_exists(path):
		return _fail("the first Delete press already deleted the replay")
	await _tap_key(KEY_DELETE)
	await _frames(3)
	if FileAccess.file_exists(path):
		return _fail("replay file still on disk after confirming delete")
	for replay: Replay in screen.replays:
		if replay.path == path:
			return _fail("deleted replay is still listed")
	if screen.replays.size() != before - 1 or screen.rows.size() != before - 1 or Replay.list().size() != before - 1:
		return _fail("after delete the list has %d / %d rows, expected %d" % [screen.replays.size(), screen.rows.size(), before - 1])
	print("    replay manage: keep %s -> %s -> %s (saved in the file), delete needed 2 presses, %d -> %d replays" % [
		was_kept, kept_now, was_kept, before, before - 1])
	return await _press(screen, "BackButton")


func _best_scores() -> bool:
	var menu = await _menu()
	if menu == null:
		return false
	menu.best_scores_button.pressed.emit()
	var screen = await _wait_scene(BEST_SCORES, "Best Scores")
	if screen == null:
		return false
	await _frames(3)
	var rows: Array = screen.get("_rows")
	if rows.size() != gs.roster.size():
		return _fail("Best Scores lists %d rows for %d fighters" % [rows.size(), gs.roster.size()])
	# The Arcade run above set a best score: it must be listed.
	var scored := 0
	for character: CharacterData in gs.roster:
		var best := ArcadeRun.best_score(character)
		if best > 0:
			scored += 1
			if not _has_text(screen, "%07d" % best):
				return _fail("%s's best score %d is not listed" % [character.id, best])
	if scored == 0:
		return _fail("no best score recorded (the Arcade run should have set one)")
	print("    best scores: %d rows, %d with a score" % [rows.size(), scored])
	return await _press(screen, "BackButton")


func _replays() -> bool:
	var menu = await _menu()
	if menu == null:
		return false
	if not await _press(menu, "ReplaysButton"):
		return false
	var screen = await _wait_scene(REPLAYS, "Replays")
	if screen == null:
		return false
	await _frames(3)
	var replays: Array = screen.replays
	if replays.is_empty():
		return _fail("no replays listed (the matches above should have saved some)")
	var rows: Array = screen.rows
	if rows.size() != replays.size():
		return _fail("Replays: %d rows for %d replays" % [rows.size(), replays.size()])
	var replay: Replay = replays[0]
	(rows[0] as Button).pressed.emit() # watch the first one
	var fight = await _fight_scene()
	if fight == null:
		return false
	if gs.mode != gs.Mode.REPLAY:
		return _fail("watching a replay: mode is %s" % gs.Mode.keys()[gs.mode])
	var player := fight.get_node_or_null("ReplayMatch") as ReplayMatch
	if player == null:
		return _fail("no ReplayMatch in the replay fight")
	# Plays at its own pace (physics ticks, sped up by SPEED): a few seconds of it.
	var target := mini(300, player.end_tick())
	while player.frame < target and not player.diverged:
		if _expired():
			return _fail("replay stuck at tick %d of %d" % [player.frame, target])
		await _frame()
	if player.diverged:
		return _fail("replay went out of sync at tick %d" % player.frame)
	print("    replays: %d listed, watched a %s replay (%d ticks): %d played, %d checksum(s) matched" % [replays.size(),
		replay.meta.get("mode", "?"), player.end_tick(), player.frame, player.checks_passed])
	if not await _press(fight.hud, "%PauseSelectButton"): # "Replays"
		return false
	screen = await _wait_scene(REPLAYS, "Replays after watching")
	if screen == null:
		return false
	await _frames(3)
	return await _press(screen, "BackButton")


func _credits() -> bool:
	var menu = await _menu()
	if menu == null:
		return false
	menu.credits_button.pressed.emit()
	var screen = await _wait_scene(CREDITS, "Credits")
	if screen == null:
		return false
	await _frames(3)
	if not _has_text(screen, BASED_ON):
		return _fail("Credits screen lacks '%s'" % BASED_ON)
	print("    credits: '%s' shown" % BASED_ON)
	return await _press(screen, "BackButton")


# --- Shared steps ------------------------------------------------------------------

## Selects item `index` the way a click does (OptionButton.select() alone emits nothing).
func _choose_option(option: OptionButton, index: int) -> void:
	option.select(index)
	option.item_selected.emit(index)


## True if a Label under `node` contains `text`.
func _has_text(node: Node, text: String) -> bool:
	for label in node.find_children("*", "Label", true, false):
		if (label as Label).text.contains(text):
			return true
	return false


## The main menu, once it is up.
func _menu() -> Node:
	var menu = await _wait_scene(MAIN_MENU, "main menu")
	if menu:
		await _frames(3)
	return menu


## Picks roster[index] on the character select (Vs CPU, Quick, Arcade, Story).
func _pick_fighter(index: int) -> bool:
	var select = await _wait_scene(CHARACTER_SELECT, "character select")
	if select == null:
		return false
	await _frames(3)
	if gs.roster.is_empty():
		return _fail("empty roster")
	select._select(gs.roster[clampi(index, 0, gs.roster.size() - 1)])
	return true


## Random stage on the stage select.
func _pick_stage() -> bool:
	var stage_select = await _wait_scene(STAGE_SELECT, "stage select")
	if stage_select == null:
		return false
	await _frames(3)
	stage_select.choose("")
	return true


## One match through VS screen, loading screen and fight to the result menu, then "Main
## Menu" from it. `expect`: the winner's index, 2 for a draw, -1 for either.
func _single_match(mode: int, p1_ai: bool, p2: String, expect := -1, fight: Node = null) -> bool:
	if fight == null:
		fight = await _fight_scene()
	if fight == null:
		return false
	if gs.mode != mode:
		return _fail("mode is %s in the fight" % gs.Mode.keys()[gs.mode])
	var winner := await _play_fight(fight, p1_ai, p2)
	if winner < 0:
		return false
	var outcome: String = ("draw (%d rounds)" % fight.round_number) if winner == 2 else ("P%d won (%d-%d)" % [winner + 1, fight.round_wins[0], fight.round_wins[1]])
	print("    %s: %s" % [gs.Mode.keys()[mode], outcome])
	if expect >= 0 and winner != expect:
		return _fail("expected %s, got %s" % ["a draw" if expect == 2 else "P%d to win" % (expect + 1), outcome])
	if winner == 2 and fight.hud.center_label.text != "DRAW GAME":
		return _fail("draw result without DRAW GAME (shows '%s')" % fight.hud.center_label.text)
	for button in ["%RematchButton", "%ResultSelectButton", "%ResultMenuButton"]:
		var node := fight.hud.get_node_or_null(button) as Button
		if node == null or not node.is_visible_in_tree():
			return _fail("result menu: %s missing or hidden after a %s" % [button, outcome])
	return _press_result(fight, "%ResultMenuButton")


## Waits for a new fight scene (through the VS and loading screens).
func _fight_scene() -> Node:
	while true:
		var scene := current_scene
		if scene and scene.scene_file_path == FIGHT and scene.get_instance_id() != _last_fight and scene.is_node_ready():
			_last_fight = scene.get_instance_id()
			await _frame()
			return scene
		if _expired():
			_fail("timeout waiting for the fight to load (at %s)" % _scene_name())
			return null
		await _frame()
	return null


## Plays the fight out to its result menu, P1 on the CPU when `p1_ai` (else standing still); P2 "keep" (its own
## controller), "ai" (a CPU) or "idle" (stands still). Returns the winner's index, 2 for
## a draw, -1 on failure.
func _play_fight(fight: Node, p1_ai: bool, p2: String) -> int:
	fight.set_physics_process(false)
	var fighters: Array = fight.fighters
	if not p1_ai:
		fighters[0].controller = FighterController.new() # stands still
	else:
		_seed += 1
		var cpu := AIController.new(AIController.Difficulty.HARD, _seed)
		cpu.attach(fighters[0])
		fighters[0].controller = cpu
	if p2 == "ai":
		fighters[1].controller = fight.ai # (attached to P2 by the fight)
	elif p2 == "idle":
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
			_fail("fight stuck: no result after %d ticks (phase %d, round %d)" % [ticks, fight.phase, fight.round_number])
			return -1
		if _expired():
			_fail("timeout during the fight (phase %d, round %d)" % [fight.phase, fight.round_number])
			return -1
		await _frame()
		if not is_instance_valid(fight) or current_scene != fight:
			_fail("left the fight before its result (now at %s)" % _scene_name())
			return -1
	if fight.phase != fight.Phase.MATCH_OVER:
		_fail("result menu shown outside MATCH_OVER")
		return -1
	await _frames(2)
	return 2 if fight.match_winner == null else fighters.find(fight.match_winner)


## Presses a button of the fight's result menu, if it is shown.
func _press_result(fight: Node, button: String) -> bool:
	var node := fight.hud.get_node_or_null(button) as Button
	if node == null or not node.is_visible_in_tree():
		return _fail("result button %s missing or hidden" % button)
	node.pressed.emit()
	return true


## Presses a button found by (unique) name under `parent`.
func _press(parent: Node, button_name: String) -> bool:
	var node: Node = parent.get_node_or_null(button_name) if button_name.begins_with("%") else parent.find_child(button_name, true, false)
	if not node is BaseButton:
		return _fail("button %s not found in %s" % [button_name, parent.name])
	(node as BaseButton).pressed.emit()
	await _frame()
	return true


## Presses the Button under `parent` that shows `text` (screens built in code have no names).
func _press_text(parent: Node, text: String) -> bool:
	for button in parent.find_children("*", "Button", true, false):
		if (button as Button).text == text:
			(button as Button).pressed.emit()
			await _frame()
			return true
	return _fail("button '%s' not found in %s" % [text, parent.name])


## True if a Button under `node` shows `text`.
func _has_button_text(node: Node, text: String) -> bool:
	for button in node.find_children("*", "Button", true, false):
		if (button as Button).text == text:
			return true
	return false


## Presses the binding button of `action` (keyboard column) on the Controls screen and
## then the key, as real input (after the capture's grace period).
func _rebind_key(screen: Node, action: String, keycode: int) -> bool:
	var button: Button
	for node in screen.find_children("*", "Button", true, false):
		if node.get_meta(&"action", "") == action and node.get_meta(&"kind", "") == "key":
			button = node
	if button == null:
		return _fail("no keyboard binding button for %s on Controls" % action)
	button.pressed.emit()
	if button.text != "...":
		return _fail("selecting the %s binding did not start a capture" % action)
	var start := Time.get_ticks_msec()
	while Time.get_ticks_msec() - start < 300:
		await _frame()
	await _tap_key(keycode)
	await _frames(3)
	return true


func _action_has_key(action: String, keycode: int) -> bool:
	for event in InputMap.action_get_events(action):
		if event is InputEventKey and (event as InputEventKey).physical_keycode == keycode:
			return true
	return false


## Press and release of a keyboard key, as real input events.
func _tap_key(keycode: int) -> void:
	for pressed in [true, false]:
		var key := InputEventKey.new()
		key.keycode = keycode
		key.physical_keycode = keycode
		key.pressed = pressed
		Input.parse_input_event(key)
		await _frame()


## Press and release of an input action, as real input events.
func _tap(action: String) -> void:
	for pressed in [true, false]:
		var event := InputEventAction.new()
		event.action = action
		event.pressed = pressed
		Input.parse_input_event(event)
		await _frame()


func _steps(fight: Node, ticks: int) -> void:
	var done := 0
	while done < ticks:
		for i in mini(TICKS_PER_FRAME, ticks - done):
			fight.step()
			done += 1
		await _frame()
		if _expired() or not is_instance_valid(fight):
			return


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


func _frame() -> void:
	Engine.time_scale = SPEED # (the fight's _go_to resets it)
	await process_frame
	if _verbose and current_scene != _traced_scene:
		_traced_scene = current_scene
		print("    > ", _scene_name())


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


func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


# --- Resources -----------------------------------------------------------------------

## Every scene the modes go through, every stage, and each fighter's story file (with its
## opponents and stages) must exist. Prints RESOURCES: OK or the missing ones.
func _check_resources() -> bool:
	var missing: Array[String] = []
	for path: String in SCENES:
		if not ResourceLoader.exists(path):
			missing.append(path)
	for stage: Dictionary in gs.stages:
		for key in ["path", "thumb"]:
			if not ResourceLoader.exists(stage[key]):
				missing.append(stage[key])
	if not ResourceLoader.exists(gs.boss_stage):
		missing.append(gs.boss_stage)
	if gs.find_character(gs.FINAL_BOSS) == null:
		missing.append("Arcade final boss '%s'" % gs.FINAL_BOSS)
	const STAGE_NAMES := ["mensa", "server_farm", "senate", "foundry"]
	for character: CharacterData in gs.roster:
		if character.portrait == null:
			missing.append("%s portrait" % character.id)
		var data := StoryRun.load_story_data(character.id)
		if data.is_empty():
			missing.append("data/story/%s.json" % character.id)
			continue
		var fights: Array = data.get("fights", [])
		if fights.is_empty():
			missing.append("fights in data/story/%s.json" % character.id)
		for f in fights:
			if gs.find_character(StringName(str(f.get("opponent", "")))) == null:
				missing.append("story %s: opponent '%s'" % [character.id, f.get("opponent", "")])
			if not str(f.get("stage", "")).to_lower() in STAGE_NAMES:
				missing.append("story %s: stage '%s'" % [character.id, f.get("stage", "")])
	print("RESOURCES: " + ("OK (%d fighters, %d stages)" % [gs.roster.size(), gs.stages.size()] if missing.is_empty() else "FAIL missing " + ", ".join(missing)))
	return missing.is_empty()


func _clear_scratch() -> void:
	for path in [SCRATCH_ARCADE, SCRATCH_STORY, SCRATCH_SETTINGS]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var dir := DirAccess.open(SCRATCH_REPLAYS)
	if dir:
		for file in dir.get_files():
			dir.remove(file)
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SCRATCH_REPLAYS))
