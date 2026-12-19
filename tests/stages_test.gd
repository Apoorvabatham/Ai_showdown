# Headless stage load test. Run:
#   C:\Users\batha\.local\bin\godot-q.cmd --headless --path . -s res://tests/stages_test.gd --quit-after 3600
# Loads every stage in GameState.STAGES plus the boss stage, runs 120 frames on
# each, checks what FightManager reads from a stage (name, bounds, depth limit,
# edge style, P1Spawn/P2Spawn spawn markers), frees it and counts script errors.
# Prints "N failure(s)" and exits 1 on failure.
extends SceneTree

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

func _initialize() -> void:
	OS.add_logger(errors)
	await process_frame
	# Touch the Settings autoload node before any stage scene loads: Stage._ready
	# calls Settings.apply_graphics_to_stage, and bare autoload names resolve from
	# the tree (fight_manager.gd relies on the same once settings_test touches it).
	root.get_node("Settings")
	var gs = root.get_node("GameState")
	var paths := []
	for st: Dictionary in gs.STAGES:
		paths.append(st.path)
	if not paths.has(gs.boss_stage):
		paths.append(gs.boss_stage)
	for path: String in paths:
		_test_stage(path)
	check("no script errors during the run", errors.count == 0, "%d, first: %s" % [errors.count, errors.first])
	print("\n%d failure(s)" % fails)
	quit(1 if fails else 0)

func _test_stage(path: String) -> void:
	var label := path.get_file().get_basename()
	var scene := load(path) as PackedScene
	check("%s: scene loads" % label, scene != null)
	if scene == null:
		return
	var node := scene.instantiate()
	if node == null:
		check("%s: scene instantiates" % label, false)
		return
	root.add_child(node)
	await process_frame # _ready runs; onready spawn markers resolve
	check("%s: root node is a Stage" % label, node.is_class("Stage"))
	if not node.is_class("Stage"):
		node.free()
		return
	check("%s: has a name" % label, node.name != "")
	var bounds: float = node.get("bounds_half_extent")
	check("%s: bounds_half_extent > 0" % label, bounds > 0.0, str(bounds))
	var depth: float = node.call("depth_limit")
	check("%s: depth_limit() > 0" % label, depth > 0.0, str(depth))
	var es: int = node.get("edge_style")
	check("%s: edge_style is WALL or ROPES" % label,
		es == Fighter.EdgeStyle.WALL or es == Fighter.EdgeStyle.ROPES, str(es))
	check("%s: P1Spawn marker" % label, node.has_node("P1Spawn"))
	check("%s: P2Spawn marker" % label, node.has_node("P2Spawn"))
	for i in 120:
		await process_frame # run 120 frames with the stage in the tree
	node.free()
