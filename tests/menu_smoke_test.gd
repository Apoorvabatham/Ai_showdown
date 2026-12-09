# Headless smoke test for every menu screen. Run:
#   godot --headless --path . -s res://tests/menu_smoke_test.gd --quit-after 3600
# Opens every menu screen headless, moves focus and goes back, checking for script
# and engine errors. Leaves player files (settings, arcade, story, replays) untouched.
# Exit code 1 on failure.
extends SceneTree

const TITLE_SCENE := "res://scenes/title.tscn"
const MAIN_MENU_SCENE := "res://scenes/main_menu.tscn"
const CHARACTER_SELECT_SCENE := "res://scenes/character_select.tscn"
const STAGE_SELECT_SCENE := "res://scenes/stage_select.tscn"
const OPTIONS_SCENE := "res://scenes/options.tscn"
const CONTROLS_SCENE := "res://scenes/controls.tscn"
const BEST_SCORES_SCENE := "res://scenes/best_scores.tscn"
const REPLAYS_SCENE := "res://scenes/replays.tscn"
const CREDITS_SCENE := "res://scenes/credits.tscn"
const STORY_SCENE := "res://scenes/story_screen.tscn"
const ARCADE_END_SCENE := "res://scenes/arcade_end.tscn"
const ONLINE_MENU_SCENE := "res://scenes/online_menu.tscn"
const SERVER_LOBBY_SCENE := "res://scenes/server_lobby.tscn"

const SCRATCH_SETTINGS := "user://menu_smoke_settings.cfg"
const SCRATCH_ARCADE := "user://menu_smoke_arcade.cfg"
const SCRATCH_STORY := "user://menu_smoke_story.cfg"
const SCRATCH_REPLAYS := "user://menu_smoke_replays/"
const WAIT_TIMEOUT_MS := 30000

var fails := 0
var errors := ErrorCounter.new()
var gs: Node


## Thread-safe error counter; ignores only the headless renderer's harmless material noise.
class ErrorCounter extends Logger:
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


func check(label: String, ok: bool, extra := "") -> void:
	print(("PASS  " if ok else "FAIL  ") + label + ("  [" + extra + "]" if extra != "" else ""))
	if not ok:
		fails += 1


func _initialize() -> void:
	OS.add_logger(errors)
	await process_frame
	gs = root.get_node("GameState")
	var settings := root.get_node("Settings")
	var input_setup := root.get_node("InputSetup")

	# Back up player files and input bindings so the smoke run leaves nothing behind.
	var real_settings_path: String = settings.PATH
	var had_settings := FileAccess.file_exists(real_settings_path)
	var settings_bytes := FileAccess.get_file_as_bytes(real_settings_path) if had_settings else PackedByteArray()
	var saved_bindings: Dictionary = input_setup.bindings.duplicate(true)
	var saved_swap: bool = settings.swap_pads

	var real_arcade_path := ArcadeRun.save_path
	var real_story_path := StoryRun.save_path
	var real_replay_dir := Replay.directory

	settings.PATH = SCRATCH_SETTINGS
	settings.save_settings()
	ArcadeRun.save_path = SCRATCH_ARCADE
	StoryRun.save_path = SCRATCH_STORY
	Replay.directory = SCRATCH_REPLAYS
	_clear_scratch()

	await _test_title_to_main_menu()
	await _test_main_menu_focus()
	await _test_character_and_stage_select()
	await _test_character_select_modes()
	await _test_options_and_controls()
	await _test_best_scores()
	await _test_replays()
	await _test_credits()
	await _test_story_screen()
	await _test_arcade_end()
	await _test_online_and_lobby()

	# Leave menus cleanly and restore all state/files before quitting.
	gs.arcade = null
	gs.story = null
	gs.mode = gs.Mode.VS_CPU
	change_scene_to_file(MAIN_MENU_SCENE)
	await _frames(3)

	_clear_scratch()
	ArcadeRun.save_path = real_arcade_path
	StoryRun.save_path = real_story_path
	Replay.directory = real_replay_dir
	input_setup.bindings = saved_bindings
	input_setup.apply(saved_swap)
	settings.PATH = real_settings_path
	if had_settings:
		var f := FileAccess.open(real_settings_path, FileAccess.WRITE)
		if f:
			f.store_buffer(settings_bytes)
			f.close()
	elif FileAccess.file_exists(real_settings_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(real_settings_path))

	var leftover := errors.take()
	check("no leftover errors on cleanup", leftover.is_empty(), ", ".join(leftover.slice(0, 3)))
	if errors.ignored > 0:
		print("(ignored %d headless material error(s))" % errors.ignored)
	print("\n%d failure(s)" % fails)
	quit(1 if fails else 0)


# --- Individual menu screen checks ------------------------------------------------

func _test_title_to_main_menu() -> void:
	errors.take()
	change_scene_to_file(TITLE_SCENE)
	var title := await _wait_scene(TITLE_SCENE)
	check("Title: opens", title != null)
	var menu := await _wait_scene(MAIN_MENU_SCENE)
	check("Title: transitions to main menu", menu != null)
	_check_no_errors("Title")


func _test_main_menu_focus() -> void:
	errors.take()
	var menu := await _ensure_main_menu()
	if menu == null:
		check("Main Menu: ready", false)
		return
	var start_focus := _focus_owner()
	check("Main Menu: initial focus on StartButton", start_focus != null and start_focus.name == "StartButton")
	var desc: Label = menu.get("_mode_description")
	var first_desc := desc.text if desc else ""

	var visited := []
	if start_focus:
		visited.append(start_focus.name)
	for i in 15:
		await _tap("ui_down")
		var now := _focus_owner()
		if now and not visited.has(now.name):
			visited.append(now.name)
	check("Main Menu: ui_down moves focus across buttons", visited.size() >= 8, "%d buttons" % visited.size())
	check("Main Menu: mode description updates with focus", desc != null and desc.text != "" and desc.text != first_desc)

	for i in visited.size():
		await _tap("ui_up")
	var after_up := _focus_owner()
	check("Main Menu: ui_up returns focus", after_up != null and after_up != _find_button(menu, "QuitButton"))
	_check_no_errors("Main Menu")


func _test_character_and_stage_select() -> void:
	errors.take()
	var menu := await _ensure_main_menu()
	if menu == null:
		check("Character/Stage Select: main menu ready", false)
		return
	menu.start_button.pressed.emit()
	var cs := await _wait_scene(CHARACTER_SELECT_SCENE)
	check("Character Select: opens from Main Menu", cs != null)
	if cs == null:
		_check_no_errors("Character/Stage Select")
		return
	await _frames(3)
	var f0 := _focus_owner()
	var name_label: Label = cs.get("name_label")
	var first_name := name_label.text if name_label else ""
	check("Character Select: initial focus on roster tile", f0 != null and f0.get_parent() == cs.get("roster_box"))

	await _tap("ui_right")
	var f1 := _focus_owner()
	check("Character Select: ui_right moves focus", f1 != null and f1 != f0)
	await _tap("ui_down")
	var f2 := _focus_owner()
	check("Character Select: ui_down moves focus", f2 != null and f2 != f1)
	check("Character Select: fighter name updates on focus", name_label != null and name_label.text != "" and name_label.text != first_name,
		"%s -> %s" % [first_name, name_label.text if name_label else ""])
	await _tap("ui_left")
	await _tap("ui_up")

	# Confirm focused fighter to open Stage Select.
	await _tap("ui_accept")
	var ss := await _wait_scene(STAGE_SELECT_SCENE)
	check("Stage Select: opens after picking fighter", ss != null)
	if ss != null:
		await _frames(3)
		var cards: Array = ss.get("_cards")
		var s0 := _focus_owner()
		var stage_name: Label = ss.get("_name_label")
		var first_stage := stage_name.text if stage_name else ""
		check("Stage Select: initial focus on stage card", s0 != null and cards.has(s0))
		await _tap("ui_right")
		var s1 := _focus_owner()
		check("Stage Select: ui_right moves focus to next card", s1 != null and s1 != s0 and cards.has(s1))
		check("Stage Select: stage label updates on focus", stage_name != null and stage_name.text != "" and stage_name.text != first_stage)
		await _tap("ui_left")
		check("Stage Select: ui_left returns focus", _focus_owner() == s0)

		# Back from Stage Select -> Character Select -> Main Menu.
		await _tap("ui_cancel")
		var back_cs := await _wait_scene(CHARACTER_SELECT_SCENE)
		check("Stage Select: ui_cancel returns to Character Select", back_cs != null)

	await _tap("ui_cancel")
	var back_menu := await _wait_scene(MAIN_MENU_SCENE)
	check("Character Select: ui_cancel returns to Main Menu", back_menu != null)
	_check_no_errors("Character/Stage Select")


func _test_character_select_modes() -> void:
	errors.take()
	var menu := await _ensure_main_menu()
	if menu == null:
		return

	# Training: pick fighter -> SELECT TRAINING DUMMY -> ui_cancel -> SELECT YOUR FIGHTER -> ui_cancel -> Main Menu.
	menu.training_button.pressed.emit()
	var cs := await _wait_scene(CHARACTER_SELECT_SCENE)
	if cs != null:
		await _frames(3)
		await _tap("ui_accept")
		await _frames(2)
		check("Character Select (Training): enters dummy pick", bool(cs.get("_picking_dummy")))
		await _tap("ui_cancel")
		await _frames(2)
		check("Character Select (Training): ui_cancel steps back from dummy pick", not bool(cs.get("_picking_dummy")))
		await _tap("ui_cancel")
		check("Character Select (Training): second ui_cancel returns to Main Menu", await _wait_scene(MAIN_MENU_SCENE) != null)

	# Versus: P1 cursor moves -> P1 confirms -> P2 cursor moves -> P2 backs out -> P1 backs out -> Main Menu.
	menu = await _ensure_main_menu()
	if menu != null:
		menu.versus_button.pressed.emit()
		cs = await _wait_scene(CHARACTER_SELECT_SCENE)
		if cs != null:
			await _frames(3)
			var c0 := int(cs.get("_cursor"))
			await _tap("p1_right")
			check("Character Select (Versus): p1_right moves P1 cursor", int(cs.get("_cursor")) != c0)
			await _tap("p1_lp")
			check("Character Select (Versus): p1_lp advances to P2 pick", int(cs.get("_picking")) == 1)
			await _tap("p2_hp")
			check("Character Select (Versus): p2_hp backs out to P1 pick", int(cs.get("_picking")) == 0)
			await _tap("ui_cancel")
			check("Character Select (Versus): ui_cancel returns to Main Menu", await _wait_scene(MAIN_MENU_SCENE) != null)
	_check_no_errors("Character Select (Training/Versus)")


func _test_options_and_controls() -> void:
	errors.take()
	var menu := await _ensure_main_menu()
	if menu == null:
		return
	menu.options_button.pressed.emit()
	var opts := await _wait_scene(OPTIONS_SCENE)
	check("Options: opens from Main Menu", opts != null)
	if opts == null:
		_check_no_errors("Options/Controls")
		return
	await _frames(3)
	var f0 := _focus_owner()
	check("Options: initial focus on MusicSlider", f0 != null and f0.name == "MusicSlider")
	await _tap("ui_down")
	var f1 := _focus_owner()
	check("Options: ui_down moves focus", f1 != null and f1 != f0)
	await _tap("ui_up")
	check("Options: ui_up returns focus", _focus_owner() == f0)

	# Open Controls from Options.
	var controls_btn := opts.get_node_or_null("%ControlsButton") as Button
	check("Options: ControlsButton present", controls_btn != null)
	if controls_btn:
		controls_btn.pressed.emit()
		var ctrl := await _wait_scene(CONTROLS_SCENE)
		check("Controls: opens from Options", ctrl != null)
		if ctrl != null:
			await _frames(4)
			var c0 := _focus_owner()
			check("Controls: initial focus on binding button", c0 is Button and c0.has_meta(&"action"))
			await _tap("ui_down")
			var c1 := _focus_owner()
			check("Controls: ui_down moves focus", c1 != null and c1 != c0)
			await _tap("ui_right")
			var c2 := _focus_owner()
			check("Controls: ui_right moves focus", c2 != null and c2 != c1)
			await _tap("ui_left")
			await _tap("ui_up")

			# Switch player tab and verify focus moves cleanly.
			var tabs: Array = ctrl.get("_tabs")
			if tabs.size() >= 2:
				(tabs[1] as Button).pressed.emit()
				await _frames(3)
				check("Controls: switches to Player 2 tab", str(ctrl.get("_player")) == "p2" and _focus_owner() != null)
				(tabs[0] as Button).pressed.emit()
				await _frames(3)

			await _tap("ui_cancel")
			opts = await _wait_scene(OPTIONS_SCENE)
			check("Controls: ui_cancel returns to Options", opts != null)

	if opts != null:
		await _tap("ui_cancel")
	check("Options: ui_cancel returns to Main Menu", await _wait_scene(MAIN_MENU_SCENE) != null)
	_check_no_errors("Options/Controls")


func _test_best_scores() -> void:
	errors.take()
	var menu := await _ensure_main_menu()
	if menu == null:
		return
	menu.best_scores_button.pressed.emit()
	var screen := await _wait_scene(BEST_SCORES_SCENE)
	check("Best Scores: opens from Main Menu", screen != null)
	if screen != null:
		await _frames(3)
		var rows: Array = screen.get("_rows")
		check("Best Scores: lists every roster fighter", rows.size() == gs.roster.size(), "%d/%d" % [rows.size(), gs.roster.size()])
		var f0 := _focus_owner()
		check("Best Scores: initial focus on BackButton", f0 != null and f0.name == "BackButton")
		await _tap("ui_up")
		await _tap("ui_down")
		await _tap("ui_cancel")
		check("Best Scores: ui_cancel returns to Main Menu", await _wait_scene(MAIN_MENU_SCENE) != null)
	_check_no_errors("Best Scores")


func _test_replays() -> void:
	errors.take()
	# Seed two scratch replays so row focus and up/down navigation are exercised.
	for i in 2:
		var r := Replay.new()
		r.meta = {
			version = gs.game_version(), content = gs.content_hash(),
			date = 1700000000 + i * 60, mode = "vs_cpu", stage = gs.stage_path,
			p1 = String(gs.roster[0].id), p2 = String(gs.roster[1].id),
			p1_name = "P1", p2_name = "CPU",
			result = SpectatorFeed.Result.P1_WON, wins = [2, 0], kept = false,
		}
		r.p1 = PackedInt32Array([InputBuffer.NEUTRAL])
		r.p2 = PackedInt32Array([InputBuffer.NEUTRAL])
		r.save()

	var menu := await _ensure_main_menu()
	if menu == null:
		return
	var replays_btn := _find_button(menu, "ReplaysButton")
	check("Replays: ReplaysButton present on Main Menu", replays_btn != null)
	if replays_btn == null:
		_check_no_errors("Replays")
		return
	replays_btn.pressed.emit()
	var screen := await _wait_scene(REPLAYS_SCENE)
	check("Replays: opens from Main Menu", screen != null)
	if screen != null:
		await _frames(4)
		var rows: Array = screen.get("rows")
		check("Replays: lists seeded replays", rows.size() == 2, "%d rows" % rows.size())
		var f0 := _focus_owner()
		check("Replays: initial focus on first replay row", not rows.is_empty() and f0 == rows[0])
		await _tap("ui_down")
		var f1 := _focus_owner()
		check("Replays: ui_down moves focus to next row", rows.size() >= 2 and f1 == rows[1])
		await _tap("ui_down")
		var f2 := _focus_owner()
		check("Replays: ui_down reaches BackButton", f2 != null and f2.name == "BackButton")
		await _tap("ui_up")
		check("Replays: ui_up returns to replay list", rows.size() >= 2 and _focus_owner() == rows[1])
		await _tap("ui_cancel")
		check("Replays: ui_cancel returns to Main Menu", await _wait_scene(MAIN_MENU_SCENE) != null)
	_check_no_errors("Replays")


func _test_credits() -> void:
	errors.take()
	var menu := await _ensure_main_menu()
	if menu == null:
		return
	menu.credits_button.pressed.emit()
	var screen := await _wait_scene(CREDITS_SCENE)
	check("Credits: opens from Main Menu", screen != null)
	if screen != null:
		await _frames(3)
		var scroll: ScrollContainer = screen.get("_scroll")
		check("Credits: scroll container built", scroll != null)
		await _tap("ui_down")
		await _tap("ui_down")
		var after_down := scroll.scroll_vertical if scroll else 0
		check("Credits: ui_down scrolls down", after_down > 0, str(after_down))
		await _tap("ui_up")
		check("Credits: ui_up scrolls back up", scroll != null and scroll.scroll_vertical < after_down)
		await _tap("ui_cancel")
		check("Credits: ui_cancel returns to Main Menu", await _wait_scene(MAIN_MENU_SCENE) != null)
	_check_no_errors("Credits")


func _test_story_screen() -> void:
	errors.take()
	var menu := await _ensure_main_menu()
	if menu == null:
		return
	menu.story_button.pressed.emit()
	var cs := await _wait_scene(CHARACTER_SELECT_SCENE)
	if cs == null:
		check("Story Screen: opens character select", false)
		_check_no_errors("Story Screen")
		return
	await _frames(3)
	await _tap("ui_accept")
	var screen := await _wait_scene(STORY_SCENE)
	check("Story Screen: opens after picking fighter", screen != null)
	if screen != null:
		await _frames(3)
		var f0 := _focus_owner()
		check("Story Screen: initial focus on ContinueButton", f0 != null and f0.name == "ContinueButton")
		var run: StoryRun = gs.story
		check("Story Screen: starts in INTRO", run != null and run.state == StoryRun.State.INTRO)
		await _tap("ui_cancel")
		await _frames(2)
		check("Story Screen: ui_cancel skips INTRO to PRE_FIGHT", run != null and run.state == StoryRun.State.PRE_FIGHT)
		# Finish via ENDING state so we return to Main Menu without launching a full fight.
		if run != null:
			run.state = StoryRun.State.ENDING
			run.dialogue_index = maxi(run.ending_lines.size() - 1, 0)
			screen.call("_update_display")
			await _tap("ui_accept")
		check("Story Screen: returns to Main Menu after ending", await _wait_scene(MAIN_MENU_SCENE) != null)
	_check_no_errors("Story Screen")


func _test_arcade_end() -> void:
	errors.take()
	await _ensure_main_menu()
	gs.ensure_selections()
	var run := ArcadeRun.create(gs.roster[0], gs.roster, 1, 1, gs.arcade_arenas(), gs.boss_stage)
	run.cleared = true
	gs.arcade = run
	change_scene_to_file(ARCADE_END_SCENE)
	var screen := await _wait_scene(ARCADE_END_SCENE)
	check("Arcade End: opens", screen != null)
	if screen != null:
		await _frames(4)
		var f0 := _focus_owner()
		check("Arcade End: initial focus on ContinueButton", f0 != null and f0.name == "ContinueButton")
		await _tap("ui_right")
		var f1 := _focus_owner()
		check("Arcade End: ui_right moves focus to BackButton", f1 != null and f1.name == "BackButton")
		await _tap("ui_left")
		check("Arcade End: ui_left returns focus to ContinueButton", _focus_owner() == f0)
		await _tap("ui_accept")
		await _frames(4)
		check("Arcade End: Continue starts CreditsRoll", screen.get("_credits") != null)
		await _tap("ui_cancel")
		check("Arcade End: ui_cancel returns to Main Menu", await _wait_scene(MAIN_MENU_SCENE) != null)
	_check_no_errors("Arcade End")


func _test_online_and_lobby() -> void:
	errors.take()
	await _ensure_main_menu()
	change_scene_to_file(ONLINE_MENU_SCENE)
	var online := await _wait_scene(ONLINE_MENU_SCENE)
	check("Online Menu: opens", online != null)
	if online != null:
		await _frames(3)
		var host_btn: Button = online.get("_host_button")
		var lobby_btn: Button = online.get("_lobby_button")
		check("Online Menu: initial focus on Host Game", _focus_owner() == host_btn)
		await _tap("ui_right")
		check("Online Menu: ui_right moves focus to Internet Lobby", _focus_owner() == lobby_btn)
		await _tap("ui_down")
		check("Online Menu: ui_down moves focus down", _focus_owner() != lobby_btn and _focus_owner() != null)
		await _tap("ui_up")

		if lobby_btn:
			lobby_btn.pressed.emit()
			var lobby := await _wait_scene(SERVER_LOBBY_SCENE)
			check("Server Lobby: opens from Online Menu", lobby != null)
			if lobby != null:
				await _frames(3)
				var connect_btn: Button = lobby.get("_connect_button")
				check("Server Lobby: initial focus on Connect", _focus_owner() == connect_btn)
				await _tap("ui_down")
				var l1 := _focus_owner()
				check("Server Lobby: ui_down moves focus", l1 != null and l1 != connect_btn)
				await _tap("ui_up")
				await _tap("ui_cancel")
				check("Server Lobby: ui_cancel returns to Online Menu", await _wait_scene(ONLINE_MENU_SCENE) != null)

		await _tap("ui_cancel")
		check("Online Menu: ui_cancel returns to Main Menu", await _wait_scene(MAIN_MENU_SCENE) != null)
	_check_no_errors("Online/Server Lobby")


# --- Helpers ----------------------------------------------------------------------

func _ensure_main_menu() -> Node:
	if current_scene and current_scene.scene_file_path == MAIN_MENU_SCENE and current_scene.is_node_ready():
		await _frames(2)
		return current_scene
	change_scene_to_file(MAIN_MENU_SCENE)
	var menu := await _wait_scene(MAIN_MENU_SCENE)
	if menu:
		await _frames(2)
	return menu


func _wait_scene(path: String) -> Node:
	var deadline := Time.get_ticks_msec() + WAIT_TIMEOUT_MS
	while Time.get_ticks_msec() < deadline:
		var scene := current_scene
		if scene and scene.scene_file_path == path and scene.is_node_ready():
			return scene
		await process_frame
	return null


func _focus_owner() -> Control:
	return root.gui_get_focus_owner()


func _find_button(parent: Node, button_name: String) -> Button:
	return parent.find_child(button_name, true, false) as Button


func _tap(action: String) -> void:
	for pressed in [true, false]:
		var event := InputEventAction.new()
		event.action = action
		event.pressed = pressed
		Input.parse_input_event(event)
		await process_frame


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _check_no_errors(section: String) -> void:
	var logged := errors.take()
	check("%s: no script or engine errors" % section, logged.is_empty(),
		"%d error(s), first: %s" % [logged.size(), logged[0]] if not logged.is_empty() else "")


func _clear_scratch() -> void:
	for path in [SCRATCH_SETTINGS, SCRATCH_ARCADE, SCRATCH_STORY]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var dir := DirAccess.open(SCRATCH_REPLAYS)
	if dir:
		for file in dir.get_files():
			dir.remove(file)
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SCRATCH_REPLAYS))
