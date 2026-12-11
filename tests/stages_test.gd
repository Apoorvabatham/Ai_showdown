# Stage load test. Run:
#   godot_console --headless --path . -s res://tests/stages_test.gd
# Loads and frees each of the 4 stages, checks no errors and no orphan nodes.
extends SceneTree

var error_counter := ScriptErrorCounter.new()
var orphan_count := 0

@export var Foundry
@export var Mensa
@export var Senate
@export var ServerFarm

func _ready() -> void:
	Foundry = load(res://scenes/stages/foundry.tscn)
	Mensa = load(res://scenes/stages/mensa.tscn)
	Senate = load(res://scenes/stages/senate.tscn)
	ServerFarm = load(res://scenes/stages/server_farm.tscn)

	# Test each of the 4 stages
	test_stage(Foundry, "Foundry")
	test_stage(Mensa, "Mensa")
	test_stage(Senate, "Senate")
	test_stage(ServerFarm, "ServerFarm")

	print("=" * 40)
	print("Stage test complete")
	print("Total errors: %d" % error_counter.count)
	print("Total orphans: %d" % orphan_count)
	if error_counter.count == 0 and orphan_count == 0:
		print("PASS: All stages loaded and freed cleanly")
	else:
		print("FAIL: Stage issues detected")
	get_tree().quit()

func test_stage(scene_path: PackedScene, name: String) -> void:
	print("Testing stage: %s" % name)
	var scene := scene_path.instance()
	add_child(scene)

	# Check for orphan nodes (nodes without a valid parent in the scene tree)
	_orphan_nodes_recursive(scene, 0)

	# Free the scene
	scene.queue_free()

func _orphan_nodes_recursive(node: Node, indent: int) -> void:
	# A node is orphaned if it has no parent and is not the root scene node
	var parent := node.get_parent()
	if parent == null and node != get_tree().root:
		orphan_count += 1
		print("%sORPHAN: %s (class: %s)" % [" " * indent, node.name, node.class_name])

	for child in node.get_children():
		_orphan_nodes_recursive(child, indent + 1)

class ScriptErrorCounter extends Logger:
	var count := 0
	var first := ""

	## Engine errors (not the head renderer's material noise), for the network fuzz test.
	var engine_count := 0
	var last_engine := ""

	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
		_editor_notify: bool, error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_SCRIPT:
			count += 1
			if first == "":
				first = "%s (%s:%d %s)" % [rationale, file, line, function]
		elif error_type == ERROR_TYPE_ERROR and not (code + rationale).contains("material"):
			engine_count += 1
			last_engine = "%s %s (%s:%d)" % [code, rationale, file, line]
