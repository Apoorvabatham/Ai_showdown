# Supers headless regression test. Run:
#   godot --headless --path . -s res://tests/supers_test.gd [-- <part>/<parts>]
# Plays every Showdown fighter's super in the real fight scene, tick by tick: it must start,
# spend the meter, land damage and end with the fight running again. "-- 1/2" and "-- 2/2"
# split the roster so two runs can share the work. Exit code 1 on failure.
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
			await _super_test(gs, gs.roster[i], gs.roster[(i + 1) % gs.roster.size()])
	check("no script errors during the run", errors.count == 0, "%d, first: %s" % [errors.count, errors.first])
	print("\n%d failure(s)" % fails)
	paused = false
	if current_scene:
		current_scene.free()
	quit(1 if fails else 0)

func _super_test(gs: Node, fighter: CharacterData, opponent: CharacterData) -> void:
	gs.player_character = fighter
	gs.p2_character = opponent
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame
	await process_frame
	m = current_scene
	m.set_physics_process(false)
	p1 = m.fighters[0]; p2 = m.fighters[1]
	p1.controller = ctl
	m.start_match(); m.start_fight_immediately()
	p2.controller = m.dummy
	m.dummy.mode = DummyController.Mode.STAND
	ctl.dir = 5; step(2)
	# Point blank: Donald's super is a command grab with a short reach.
	p1.position.x = -0.5; p2.position.x = 0.5
	step(1)
	var hp := p2.health
	p1.add_meter(Fighter.MAX_METER)
	ctl.buttons = InputBuffer.SUPER
	step(1)
	check("%s: the Super button starts the super and spends the meter" % fighter.id,
		p1.current_move != null and p1.current_move.super_move and p1.meter == 0, "meter %d" % p1.meter)
	check("%s: the super freezes the fight" % fighter.id, m.freeze_ticks > 0, "freeze %d" % m.freeze_ticks)
	var ticks := 0
	while ticks < 900 and (m.freeze_ticks > 0 or p1.current_move != null): step(); ticks += 1
	check("%s: the super ends" % fighter.id, m.freeze_ticks == 0 and p1.current_move == null, "%d ticks" % ticks)
	step(120) # a command grab hands over to the throw, which does the damage
	check("%s: the fighter can act again" % fighter.id, p1.state == Fighter.State.IDLE,
		Fighter.State.keys()[p1.state])
	check("%s: the super does damage" % fighter.id, p2.health < hp, "%d -> %d" % [hp, p2.health])
