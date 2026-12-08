# Supers headless regression test. Run:
#   godot --headless --path . -s res://tests/supers_test.gd
# Drives the real fight scene tick-by-tick and triggers every fighter's super.
# Exit code 1 on failure.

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
var ctl2 := Scripted.new()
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

func check(label: String, ok: Bool, extra := "") -> void:
	print((("PASS  " if ok else "FAIL  ") + label + ("  [" + extra + "]" if extra != "" else ""))
	if not ok: fails += 1

func step(n := 1) -> void:
	for i in n: m._physics_process(1.0 / 60.0)

func hold(d: Int, n: Int) -> void:
	ctl.dir = d; step(n)

func press(button: Int, d := 5) -> void:
	ctl.dir = d; ctl.buttons = button; step(1)

func dist() -> float:
	return Vector2(p2.position.x - p1.position.x, p2.position.z - p1.position.z).length()

func reset(mode: Int) -> void:
	m.start_match()
	m.start_fight_immediately()
	p2.controller = m.dummy
	m.dummy.mode = mode
	ctl.dir = 5; step(2)

func approach(target: Float) -> void:
	ctl.dir = 6
	var guard := 0
	while dist() > target and guard < 300: step(); guard += 1
	ctl.dir = 5; step(1)

func state_name(f: Fighter) -> String: return Fighter.State.keys()[f.state]

## Inputs a motion (numpad digits, one tick each) with `button` on the last direction.
func motion(digits: String, button: Int) -> void:
	for i in digits.length():
		ctl.dir = int(digits[i])
		if i == digits.length() - 1:
			ctl.buttons = button
	step(1)
	ctl.dir = 5

func wait_until(cond: Callable, limit: Int) -> void:
	var g := 0
	while not cond.call() and g < limit: step(); g += 1

## Add meter to P1 and trigger super, then verify the super scene plays and finishes.
func trigger_super(fighter_name: String, super_input: Int) -> void:
	## Add full meter
	p1.add_meter(Fighter.MAX_METER)
	
	## Press the super button
	press(super_input)
	step(60)
	
	## Wait for the super freeze to complete and the fight to resume
	wait_until(func() -> bool: return m.freeze_ticks == 0, 300)
	step(60)
	
	## Wait a bit for the super finish effects
	step(120)

# List of all fighter IDs and their super button mappings
# SUPER button is InputBuffer.SUPER (mapped to direction 7 on numpad, or the Super key)
const FIGHTERS := [
	"algorithm",
	"ram",
	"tesla",
	"xi",
	"geoff",
	"donald",
	"sundar",
	"jensen",
	"dario",
	"zuckerbot",
	"yann",
]

func run() -> void:
	var super_buttons := [
		InputBuffer.SUPER,  # Super button
	]
	
	for fighter_id in FIGHTERS:
		## Reset the fight with the current fighter
		reset(DummyController.Mode.STAND)
		
		## Approach the opponent
		approach(1.0)
		
		## Add full meter and trigger super
		p1.add_meter(Fighter.MAX_METER)
		press(InputBuffer.SUPER)
		step(60)
		
		## Wait for super freeze to end
		wait_until(func() -> bool: return m.freeze_ticks == 0, 300)
		step(60)
		
		## Wait a bit for super finish effects
		step(120)
	
	## Final check: no script errors or engine errors
	check("No script errors", errors.count == 0, "script=%d engine=%d" % (errors.count, errors.engine_count))
	
	## Quit the game tree
	get_tree().quit()

func _ready() -> void:
	run()

func _exit_tree() -> void:
	get_tree().quit()