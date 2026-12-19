# Moves headless regression test. Run:
#   godot --headless --path . -s res://tests/moves_test.gd [-- <part>/<parts>]
# Performs every standing, crouching and special move of every Showdown fighter with its real
# input in the real fight scene: the move must start, and the fighter must be able to act again.
# (Supers: supers_test.gd.) "-- 1/2" and "-- 2/2" split the roster. Exit code 1 on failure.
extends SceneTree

class Scripted extends FighterController:
	var dir := 5
	var buttons := 0
	func read(_f: Fighter) -> int:
		var p := InputBuffer.pack(dir, buttons)
		buttons = 0
		return p

var m
var p1: Fighter
var p2: Fighter
var ctl := Scripted.new()
var fails := 0
var errors := ScriptErrorCounter.new()

## A script error aborts the rest of a test section without failing a check, so count
## them as failures too.
class ScriptErrorCounter extends Logger:
	var count := 0
	var first := ""
	## Engine errors (not the headless renderer's material noise), for the network fuzz test.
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

func check(label: String, ok: bool, extra := "") -> void:
	print(("PASS  " if ok else "FAIL  ") + label + ("  [" + extra + "]" if extra != "" else ""))
	if not ok: fails += 1

func step(n := 1) -> void:
	for i in n: m._physics_process(1.0 / 60.0)

func _initialize() -> void:
	OS.add_logger(errors)
	await process_frame
	var part := 0
	var parts := 1
	for arg in OS.get_cmdline_user_args():
		if arg.contains("/"):
			part = int(arg.get_slice("/", 0)) - 1
			parts = int(arg.get_slice("/", 1))
	if parts < 1 or part < 0 or part >= parts:
		print("bad part, use e.g. 1/2\n\n1 failure(s)")
		quit(1)
		return
	var gs = root.get_node("GameState")
	gs.load_roster()
	gs.stages = gs.STAGES
	check("the roster has fighters", not gs.roster.is_empty())
	for i in gs.roster.size():
		if i % parts == part:
			await _moves_test(gs, gs.roster[i], gs.roster[(i + 1) % gs.roster.size()])
	check("no script errors during the run", errors.count == 0, "%d, first: %s" % [errors.count, errors.first])
	print("\n%d failure(s)" % fails)
	paused = false
	if current_scene:
		current_scene.free()
	quit(1 if fails else 0)

func _moves_test(gs: Node, fighter: CharacterData, opponent: CharacterData) -> void:
	gs.player_character = fighter
	gs.p2_character = opponent
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame
	await process_frame
	m = current_scene
	m.set_physics_process(false)
	p1 = m.fighters[0]; p2 = m.fighters[1]
	p1.controller = ctl
	var never_started: Array[String] = []
	var stuck: Array[String] = []
	var tried := 0
	for move: MoveData in fighter.moves:
		# Air moves need a jump; "~" moves are follow-ups the engine picks itself.
		if move.super_move or move.input.begins_with("j.") or move.input.begins_with("~"):
			continue
		tried += 1
		m.start_match(); m.start_fight_immediately()
		p2.controller = m.dummy
		m.dummy.mode = DummyController.Mode.STAND
		p1.position.x = -1.5; p2.position.x = 1.5
		ctl.dir = 5; step(12)
		if not _perform(move):
			never_started.append("%s (%s)" % [move.name, move.input])
			continue
		var ticks := 0
		ctl.dir = 5
		while ticks < 600 and p1.state != Fighter.State.IDLE: step(); ticks += 1
		if p1.state != Fighter.State.IDLE:
			stuck.append("%s (%s): %s" % [move.name, move.input, Fighter.State.keys()[p1.state]])
	check("%s: all %d moves start from their input" % [fighter.id, tried], tried > 0 and never_started.is_empty(), ", ".join(never_started))
	check("%s: can act again after every move" % fighter.id, stuck.is_empty(), ", ".join(stuck))

## Inputs the move ("236P", "2HK", "LP"): one tick per direction, the button on the last one.
func _perform(move: MoveData) -> bool:
	var digits := ""
	while digits.length() < move.input.length() and move.input[digits.length()].is_valid_int():
		digits += move.input[digits.length()]
	var button: int = {"LP": InputBuffer.LP, "HP": InputBuffer.HP, "LK": InputBuffer.LK, "HK": InputBuffer.HK,
		"P": InputBuffer.HP, "K": InputBuffer.HK}[move.input.substr(digits.length())]
	if digits == "":
		digits = "5"
	for i in digits.length():
		ctl.dir = int(digits[i])
		if i == digits.length() - 1:
			ctl.buttons = button
		step(1)
	for i in 8:
		if p1.current_move == move:
			return true
		step(1)
	return false
