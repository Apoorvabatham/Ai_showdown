# Headless settings regression test. Run:
#   godot_console --headless --path . -s res://tests/settings_test.gd
# Checks the option defaults, a save/reload round-trip and the first-launch graphics
# preset choice. Uses a scratch file and puts the player's real settings.cfg back
# byte for byte, also when a check fails. Exit code 1 on failure.
extends SceneTree

const TEST_PATH := "user://settings_test.cfg"
const CORRUPT_PATH := "user://settings_corrupt_test.cfg"

var fails := 0
var errors := ScriptErrorCounter.new()

## A script error aborts the rest of a test section without failing a check, so count
## them as failures too.
class ScriptErrorCounter extends Logger:
	var count := 0
	var first := ""
	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_SCRIPT:
			count += 1
			if first == "":
				first = "%s (%s:%d %s)" % [rationale, file, line, function]

func check(label: String, ok: bool, extra := "") -> void:
	print(("PASS  " if ok else "FAIL  ") + label + ("  [" + extra + "]" if extra != "" else ""))
	if not ok: fails += 1

## An instance of the settings script, not added to the tree: only its field
## initializers run, so it never touches a file unless the test asks it to.
func fresh_settings():
	return load("res://scripts/autoload/settings.gd").new()

func remove_file(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

## Puts a file back exactly as it was (or removes it if it did not exist).
func restore_file(path: String, had_file: bool, bytes: PackedByteArray) -> void:
	if had_file:
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_buffer(bytes)
		f.close()
	else:
		remove_file(path)

## An untouched settings script must start on the documented defaults.
func defaults_tests() -> void:
	var s = fresh_settings()
	check("Default: music volume is 0.7", is_equal_approx(s.music_volume, 0.7), str(s.music_volume))
	check("Default: effects volume is 0.9", is_equal_approx(s.sfx_volume, 0.9), str(s.sfx_volume))
	check("Default: announcer volume is 1.0", is_equal_approx(s.voice_volume, 1.0), str(s.voice_volume))
	check("Default: ambience volume is 1.0", is_equal_approx(s.ambience_volume, 1.0), str(s.ambience_volume))
	check("Default: action camera is Full", s.camera_mode == ActionCamera.Mode.FULL)
	check("Default: CPU difficulty is Easy", s.ai_difficulty == AIController.Difficulty.EASY)
	check("Default: fight intros are on", s.fight_intros)
	check("Default: how-to-play is unseen", not s.seen_how_to_play)
	check("Default: windowed display at 1080p", s.display_mode == s.DisplayMode.WINDOWED and s.window_size == 0
		and s.resolution == 2, "%d/%d/%d" % [s.display_mode, s.window_size, s.resolution])
	check("Default: High graphics with auto selection on", s.graphics == s.Graphics.HIGH and s.auto_graphics)
	check("Default: gamepads are not swapped", not s.swap_pads)
	check("Default: empty online name and address", s.player_name == "" and s.last_join_address == ""
		and s.server_url == "" and s.client_id == "")
	s.free()

## A distinct value for every setting the Options screen writes must come back intact.
func save_reload_tests() -> void:
	var s = fresh_settings()
	s.PATH = TEST_PATH
	remove_file(TEST_PATH)
	check("Save: the scratch file starts absent", not FileAccess.file_exists(TEST_PATH))

	s.music_volume = 0.35
	s.sfx_volume = 0.55
	s.voice_volume = 0.75
	s.ambience_volume = 0.15
	s.camera_mode = ActionCamera.Mode.SUBTLE
	s.ai_difficulty = AIController.Difficulty.HARD
	s.fight_intros = false
	s.seen_how_to_play = true
	s.display_mode = s.DisplayMode.BORDERLESS
	s.window_size = 2
	s.resolution = 3
	s.graphics = s.Graphics.MEDIUM
	s.auto_graphics = false
	s.swap_pads = true
	s.player_name = "Test Player"
	s.last_join_address = "ws://example.test"
	s.server_url = "wss://lobby.test"
	s.relay_only = true
	s.client_id = "test-client-id"
	s.save_settings()
	check("Save: settings are written to the scratch file", FileAccess.file_exists(TEST_PATH))

	# Wipe the in-memory values, then load them back from the file.
	s.music_volume = 1.0
	s.sfx_volume = 1.0
	s.voice_volume = 1.0
	s.ambience_volume = 1.0
	s.camera_mode = ActionCamera.Mode.FULL
	s.ai_difficulty = AIController.Difficulty.EASY
	s.fight_intros = true
	s.seen_how_to_play = false
	s.display_mode = s.DisplayMode.WINDOWED
	s.window_size = 0
	s.resolution = 2
	s.graphics = s.Graphics.HIGH
	s.auto_graphics = true
	s.swap_pads = false
	s.player_name = ""
	s.last_join_address = ""
	s.server_url = ""
	s.relay_only = false
	s.client_id = ""
	s.load_settings()

	check("Load: music volume", is_equal_approx(s.music_volume, 0.35), str(s.music_volume))
	check("Load: effects volume", is_equal_approx(s.sfx_volume, 0.55), str(s.sfx_volume))
	check("Load: announcer volume", is_equal_approx(s.voice_volume, 0.75), str(s.voice_volume))
	check("Load: ambience volume", is_equal_approx(s.ambience_volume, 0.15), str(s.ambience_volume))
	check("Load: action camera", s.camera_mode == ActionCamera.Mode.SUBTLE)
	check("Load: CPU difficulty", s.ai_difficulty == AIController.Difficulty.HARD)
	check("Load: fight intros", s.fight_intros == false)
	check("Load: how-to-play seen", s.seen_how_to_play == true)
	check("Load: display mode", s.display_mode == s.DisplayMode.BORDERLESS)
	check("Load: window size", s.window_size == 2)
	check("Load: resolution", s.resolution == 3)
	check("Load: graphics preset", s.graphics == s.Graphics.MEDIUM)
	check("Load: auto graphics", s.auto_graphics == false)
	check("Load: swapped gamepads", s.swap_pads == true)
	check("Load: online name", s.player_name == "Test Player")
	check("Load: last join address", s.last_join_address == "ws://example.test")
	check("Load: server URL", s.server_url == "wss://lobby.test")
	check("Load: relay only", s.relay_only == true)
	check("Load: client id", s.client_id == "test-client-id")

	remove_file(TEST_PATH)
	s.free()

## On first launch (no file) the graphics preset follows the GPU and is saved; a saved
## preset is never overridden on a later load.
func first_launch_tests() -> void:
	var s = fresh_settings()
	s.PATH = TEST_PATH
	var G = s.Graphics

	# The pure adapter -> preset mapping used for the first-launch choice.
	check("GPU preset: integrated GPU -> Medium", s.graphics_for_adapter("Intel(R) UHD Graphics 620", RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU) == G.MEDIUM)
	check("GPU preset: discrete GPU -> High", s.graphics_for_adapter("NVIDIA GeForce RTX 3060", RenderingDevice.DEVICE_TYPE_DISCRETE_GPU) == G.HIGH)
	check("GPU preset: CPU/software renderer -> Low", s.graphics_for_adapter("llvmpipe", RenderingDevice.DEVICE_TYPE_CPU) == G.LOW)
	check("GPU preset: integrated by name only -> Medium", s.graphics_for_adapter("Intel(R) Iris(R) Xe Graphics", RenderingDevice.DEVICE_TYPE_OTHER) == G.MEDIUM)
	check("GPU preset: dedicated by name only -> High", s.graphics_for_adapter("AMD Radeon RX 6700", RenderingDevice.DEVICE_TYPE_OTHER) == G.HIGH)
	check("GPU preset: unknown adapter -> Medium", s.graphics_for_adapter("", RenderingDevice.DEVICE_TYPE_OTHER) == G.MEDIUM)

	# First launch: no file, so the preset is chosen by the GPU and saved.
	remove_file(TEST_PATH)
	var expected = s._graphics_for_gpu()
	s.graphics = G.LOW if expected != G.LOW else G.HIGH
	s.load_settings()
	check("First launch: the preset follows the GPU", s.graphics == expected, "%d (expected %d)" % [s.graphics, expected])
	check("First launch: the chosen settings are saved", FileAccess.file_exists(TEST_PATH))

	# A later load keeps the saved preset instead of re-picking by GPU.
	s.graphics = G.MEDIUM
	s.save_settings()
	s.graphics = G.HIGH
	s.load_settings()
	check("First launch: a saved preset is not overridden", s.graphics == G.MEDIUM, str(s.graphics))

	remove_file(TEST_PATH)
	s.free()

## Corrupt or missing settings files must not crash; they must fall back to defaults.
func corrupt_file_tests() -> void:
	# 1. Corrupt settings file (invalid content)
	var s = fresh_settings()
	s.PATH = CORRUPT_PATH
	remove_file(CORRUPT_PATH)
	var f = FileAccess.open(CORRUPT_PATH, FileAccess.WRITE)
	f.store_string("this is not a valid config file\n[section]\nkey = value without quotes\ninvalid")
	f.close()
	
	s.load_settings()
	check("Corrupt file: falls back to default music volume", is_equal_approx(s.music_volume, 0.7), str(s.music_volume))
	check("Corrupt file: falls back to default graphics preset", s.graphics == s.Graphics.HIGH, str(s.graphics))
	check("Corrupt file: does not crash (no script errors)", errors.count == 0, "%d, first: %s" % [errors.count, errors.first])
	s.free()
	
	# 2. Empty settings file
	s = fresh_settings()
	s.PATH = CORRUPT_PATH
	remove_file(CORRUPT_PATH)
	f = FileAccess.open(CORRUPT_PATH, FileAccess.WRITE)
	f.close()
	
	s.load_settings()
	check("Empty file: falls back to default music volume", is_equal_approx(s.music_volume, 0.7), str(s.music_volume))
	check("Empty file: falls back to default graphics preset", s.graphics == s.Graphics.HIGH, str(s.graphics))
	s.free()
	
	# 3. Settings file path is a directory (edge case)
	s = fresh_settings()
	s.PATH = CORRUPT_PATH
	remove_file(CORRUPT_PATH)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CORRUPT_PATH))
	
	s.load_settings()
	check("Directory as file: falls back to default music volume", is_equal_approx(s.music_volume, 0.7), str(s.music_volume))
	check("Directory as file: falls back to default graphics preset", s.graphics == s.Graphics.HIGH, str(s.graphics))
	s.free()
	
	remove_file(CORRUPT_PATH)

func _initialize() -> void:
	OS.add_logger(errors)
	await process_frame
	var settings = root.get_node("Settings")
	var setup = root.get_node("InputSetup")
	# Backup the player's real file and bindings, so the run never changes them.
	var real_path: String = settings.PATH
	var had_settings := FileAccess.file_exists(real_path)
	var settings_bytes := FileAccess.get_file_as_bytes(real_path) if had_settings else PackedByteArray()
	var saved_bindings: Dictionary = setup.bindings.duplicate(true)
	var saved_swap: bool = settings.swap_pads

	defaults_tests()
	save_reload_tests()
	first_launch_tests()
	corrupt_file_tests()

	# Loading a settings file also loads its bindings: put the player's back.
	setup.bindings = saved_bindings
	setup.apply(saved_swap)
	restore_file(real_path, had_settings, settings_bytes)
	# Ensure corrupt test file is cleaned up.
	remove_file(CORRUPT_PATH)

	check("the player's settings file is left as it was",
		(not had_settings and not FileAccess.file_exists(real_path))
		or (had_settings and FileAccess.get_file_as_bytes(real_path) == settings_bytes))
	check("no script errors during the run", errors.count == 0, "%d, first: %s" % [errors.count, errors.first])
	print("\n%d failure(s)" % fails)
	quit(1 if fails else 0)
