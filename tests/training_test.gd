# Headless training-mode regression test. Run:
#   godot_console --headless --path . -s res://tests/training_test.gd
# Drives the real fight scene in Training mode: dummy modes, guards, record/playback,
# frame data, resets, the menu options, pausing, and leaving/re-entering. Exit code 1
# on failure.
extends SceneTree

const FIGHT_SCENE := "res://scenes/fight.tscn"
const MAIN_MENU_SCENE := "res://scenes/main_menu.tscn"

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
var tm: TrainingMode
var dc: TrainingDummyController
var opts: Array = []
var checks: Array = []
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
	if not ok:
		fails += 1

func step(n := 1) -> void:
	for i in n: m._physics_process(1.0 / 60.0)

func hold(d: int, n: int) -> void:
	ctl.dir = d; step(n)

func press(button: int, d := 5) -> void:
	ctl.dir = d; ctl.buttons = button; step(1)

func dist() -> float:
	return Vector2(p2.position.x - p1.position.x, p2.position.z - p1.position.z).length()

func approach(target: float) -> void:
	ctl.dir = 6
	var guard := 0
	while dist() > target and guard < 300: step(); guard += 1
	ctl.dir = 5; step(1)

func state_name(f: Fighter) -> String: return Fighter.State.keys()[f.state]

func action_event(action_name: String, pressed := true) -> InputEventAction:
	var e := InputEventAction.new()
	e.action = action_name
	e.pressed = pressed
	return e

func send_action(action_name: String) -> void:
	tm._unhandled_input(action_event(action_name))

func wait_until(cond: Callable, limit: int) -> void:
	var g := 0
	while not cond.call() and g < limit: step(); g += 1

func goto_scene(path: String) -> void:
	change_scene_to_file(path)
	await process_frame; await process_frame

## Enters a fresh training fight and rebinds the test's scripted P1 controller.
func enter_training() -> void:
	var gs = root.get_node("GameState")
	gs.mode = gs.Mode.TRAINING
	gs.player_character = gs.roster[0]; gs.p2_character = gs.roster[2]
	change_scene_to_file(FIGHT_SCENE)
	await process_frame; await process_frame
	m = current_scene
	m.set_physics_process(false)
	p1 = m.fighters[0]; p2 = m.fighters[1]
	ctl.dir = 5; ctl.buttons = 0
	p1.controller = ctl
	tm = m.get_node("TrainingMode")
	tm._player_controller = ctl
	dc = p2.controller as TrainingDummyController
	opts = tm._menu.find_children("*", "OptionButton", true, false)
	checks = tm._menu.find_children("*", "CheckButton", true, false)

func reset() -> void:
	ctl.dir = 5; ctl.buttons = 0
	tm.reset_positions()
	step(2)

func dummy_option(i: int) -> void:
	opts[0].select(i)
	opts[0].item_selected.emit(i)

func guard_option(i: int) -> void:
	opts[1].select(i)
	opts[1].item_selected.emit(i)

func option_index(option: OptionButton, needle: String) -> int:
	for i in option.item_count:
		if option.get_item_text(i) == needle:
			return i
	return -1

# --- Tests ---------------------------------------------------------------------

func dummy_mode_tests() -> void:
	reset()
	check("Dummy: default Stand stays idle", dc.stance == TrainingDummyController.Stance.STAND and p2.state == Fighter.State.IDLE,
		state_name(p2))
	dummy_option(option_index(opts[0], "Crouch")); step(4)
	check("Dummy: Crouch menu entry crouches the dummy", dc.stance == TrainingDummyController.Stance.CROUCH and p2.crouching,
		"%s %s" % [dc.stance_name(), state_name(p2)])
	dummy_option(option_index(opts[0], "Jump")); step(4)
	var was_airborne := false
	for i in 30:
		step(1)
		if p2.state == Fighter.State.JUMP and p2.position.y > 0.05:
			was_airborne = true
			break
	check("Dummy: Jump menu entry makes the dummy jump", was_airborne, state_name(p2))
	dc.stance = TrainingDummyController.Stance.STAND
	reset()
	# Playback with no recording is neutral: the dummy must not pick stance dirs 8/2.
	dummy_option(option_index(opts[0], "Playback")); step(6)
	check("Dummy: empty Playback stands neutral", p2.state == Fighter.State.IDLE and not p2.crouching and p2.position.y <= 0.01,
		"%s %s" % [dc.stance_name(), state_name(p2)])
	reset()
	# CPU hands the dummy to the AI and it acts on its own.
	dummy_option(option_index(opts[0], "CPU"))
	var acted := false
	for i in 150:
		step(1)
		if p2.state in [Fighter.State.WALK_FWD, Fighter.State.WALK_BACK, Fighter.State.ATTACK, Fighter.State.DASH, Fighter.State.JUMP]:
			acted = true
			break
	check("Dummy: CPU mode lets the AI play the dummy", acted, state_name(p2))
	reset()
	dummy_option(option_index(opts[0], "Stand")); step(4)
	check("Dummy: switching back to Stand stops it", dc.stance == TrainingDummyController.Stance.STAND and p2.state == Fighter.State.IDLE,
		state_name(p2))


func guard_tests() -> void:
	reset()
	tm.refill_health = false
	# None: hits land.
	guard_option(option_index(opts[1], "None")); step(2)
	approach(1.0)
	var hp := p2.health
	press(InputBuffer.LP); step(10)
	check("Guard None: jab hits", p2.health < hp, "hp %d -> %d" % [hp, p2.health])
	reset()
	# Block All: picks height.
	guard_option(option_index(opts[1], "Block All")); step(2)
	approach(1.0)
	hp = p2.health
	press(InputBuffer.LK, 2); step(10)
	check("Guard Block All: crouch-blocks a low", p2.health == hp and p2.state == Fighter.State.BLOCKSTUN and p2.crouching,
		"hp %d, %s" % [p2.health, state_name(p2)])
	step(40)
	hp = p2.health
	press(InputBuffer.LP); step(8)
	check("Guard Block All: stand-blocks a high", p2.health == hp and p2.state == Fighter.State.BLOCKSTUN and not p2.crouching,
		"hp %d, %s" % [p2.health, state_name(p2)])
	reset()
	# Block After First Hit: the first hit lands, the next one is blocked, and after the
	# guard memory runs out the dummy stops blocking again.
	guard_option(option_index(opts[1], "Block After First Hit")); step(2)
	approach(1.0)
	hp = p2.health
	press(InputBuffer.LP); step(10)
	check("Guard After First Hit: first hit lands", p2.health < hp, "hp %d -> %d" % [hp, p2.health])
	# Wait out the hitstun: a true combo cannot be blocked, the guard is for the next attack.
	wait_until(func() -> bool: return p2.is_actionable(), 90)
	approach(1.0)
	hp = p2.health
	press(InputBuffer.LP); step(8)
	check("Guard After First Hit: next hit is blocked", p2.health == hp and p2.state == Fighter.State.BLOCKSTUN,
		"hp %d, %s, guard %s ticks %d combo %d" % [p2.health, state_name(p2), dc.guard_name(), dc._guard_ticks, p2.combo_hits])
	step(TrainingDummyController.GUARD_MEMORY_TICKS + 30)
	approach(1.0)
	hp = p2.health
	press(InputBuffer.LP); step(10)
	check("Guard After First Hit: memory expires and the hit lands", p2.health < hp, "hp %d -> %d" % [hp, p2.health])
	guard_option(option_index(opts[1], "None"))
	tm.refill_health = true
	reset()


func recording_tests() -> void:
	reset()
	var p1x := p1.position.x
	var p2x := p2.position.x
	send_action("training_record")
	check("Record: F6 starts recording and P1 goes neutral", tm.recording and tm._status.text.contains("RECORDING"),
		tm._status.text)
	hold(4, 20)
	check("Record: P1's inputs move the dummy, not P1",
		p2.position.x > p2x + 0.2 and absf(p1.position.x - p1x) < 0.01,
		"dummy dx %.2f p1 dx %.2f" % [p2.position.x - p2x, p1.position.x - p1x])
	check("Record: live input display follows the dummy",
		(tm.history[0][0] & 0xF) != InputBuffer.NEUTRAL, str(tm.history[0]))
	send_action("training_record")
	check("Record: F6 stops and saves the recording into playback",
		not tm.recording and dc.recording.size() == 20 and dc.stance == TrainingDummyController.Stance.PLAYBACK
		and p1.controller == ctl,
		"%d ticks, %s" % [dc.recording.size(), dc.stance_name()])
	check("Record: the Dummy menu follows the playback stance", opts[0].selected == int(dc.stance),
		"option %d, stance %d" % [opts[0].selected, dc.stance])
	# Playback loops and replays the recorded movement from the reset position.
	reset()
	p2x = p2.position.x
	hold(5, 19)
	check("Record: playback replays the recorded movement", p2.position.x > p2x + 0.2,
		"dx %.2f" % (p2.position.x - p2x))
	# F7 toggles playback on and off.
	var before := dc.stance
	send_action("training_playback")
	check("Record: F7 toggles playback off", before == TrainingDummyController.Stance.PLAYBACK
		and dc.stance == TrainingDummyController.Stance.STAND, dc.stance_name())
	check("Record: the Dummy menu follows the F7 toggle", opts[0].selected == int(dc.stance),
		"option %d, stance %d" % [opts[0].selected, dc.stance])
	send_action("training_playback")
	check("Record: F7 toggles playback back on", dc.stance == TrainingDummyController.Stance.PLAYBACK, dc.stance_name())
	# F7 with no recording at all does nothing.
	dc.recording = PackedInt32Array()
	dc.stance = TrainingDummyController.Stance.STAND
	send_action("training_playback")
	check("Record: F7 is a no-op with no recording", dc.stance == TrainingDummyController.Stance.STAND, dc.stance_name())
	reset()
	# Auto-stop at the cap.
	send_action("training_record")
	hold(5, TrainingDummyController.MAX_RECORDING_TICKS + 5)
	check("Record: auto-stops at the recording cap and plays back",
		not tm.recording and dc.recording.size() == TrainingDummyController.MAX_RECORDING_TICKS
		and dc.stance == TrainingDummyController.Stance.PLAYBACK and p1.controller == ctl,
		"%d ticks, %s" % [dc.recording.size(), dc.stance_name()])
	dc.recording = PackedInt32Array()
	dc.stance = TrainingDummyController.Stance.STAND
	reset()


func reset_tests() -> void:
	reset()
	# Backspace during recording: stops recording, restores P1, resets positions.
	send_action("training_record")
	hold(6, 12)
	p1.health = 3
	send_action("training_reset")
	check("Reset: Backspace stops recording and returns P1's controller",
		not tm.recording and p1.controller == ctl and p2.controller == dc and p2.position.x == m.stage.p2_spawn.global_position.x,
		"recording %s, p1 ctl ok %s, dummy x %.2f spawn %.2f" % [tm.recording, p1.controller == ctl, p2.position.x, m.stage.p2_spawn.global_position.x])
	step(1)
	check("Reset: Backspace restores health", p1.health == p1.data.max_health and p2.health == p2.data.max_health,
		"%d/%d" % [p1.health, p2.health])
	reset()
	# Pause-menu Restart during recording (FightManager's restart signal).
	send_action("training_record")
	hold(6, 12)
	m.hud.restart_pressed.emit()
	step(1)
	check("Reset: pause-menu Restart stops recording and returns control",
		not tm.recording and p1.controller == ctl and p2.controller == dc,
		"recording %s" % tm.recording)
	reset()
	# Menu's Reset Positions button works and closes/unpauses the menu.
	send_action("training_record")
	hold(6, 12)
	send_action("training_menu")
	var paused_when_open := paused
	# Press the Reset Positions button in the training menu.
	var reset_button := tm._reset_button
	reset_button.pressed.emit()
	step(1)
	check("Reset: menu Reset Positions while recording closes the menu, unpauses and returns control",
		paused_when_open and not paused and not tm.recording and p1.controller == ctl and not tm._menu.visible,
		"paused %s -> %s, recording %s, ctl %s, menu %s" % [paused_when_open, paused, tm.recording, p1.controller == ctl, tm._menu.visible])


func meter_and_refill_tests() -> void:
	reset()
	# Default: infinite meter fills both fighters every tick.
	check("Meter: infinite meter is on by default and fills both",
		tm.infinite_meter and p1.meter == Fighter.MAX_METER and p2.meter == Fighter.MAX_METER,
		"%d/%d" % [p1.meter, p2.meter])
	# Turn it off with the menu's Infinite Meter toggle.
	checks[1].button_pressed = false
	step(1)
	p1.add_meter(-Fighter.MAX_METER); p2.add_meter(-Fighter.MAX_METER)
	step(3)
	check("Meter: turning Infinite Meter off stops the refill",
		not tm.infinite_meter and p1.meter == 0 and p2.meter == 0, "%d/%d" % [p1.meter, p2.meter])
	# With it off, a hit builds meter.
	approach(1.0)
	press(InputBuffer.LP); step(10)
	check("Meter: with infinite meter off, hits build meter", p1.meter > 0, "p1 meter %d" % p1.meter)
	checks[1].button_pressed = true
	step(2)
	check("Meter: turning Infinite Meter back on refills", p1.meter == Fighter.MAX_METER and p2.meter == Fighter.MAX_METER,
		"%d/%d" % [p1.meter, p2.meter])
	reset()
	# Health refill toggle.
	checks[0].button_pressed = false
	step(2)
	approach(1.0)
	var hp := p2.health
	press(InputBuffer.LP); step(10)
	step(TrainingMode.REFILL_DELAY_TICKS + 60)
	check("Refill: turning Health Refill off keeps the damage", not tm.refill_health and p1.health == p1.data.max_health
		and p2.health < hp, "p2 hp %d (from %d)" % [p2.health, hp])
	checks[0].button_pressed = true
	step(TrainingMode.REFILL_DELAY_TICKS + 20)
	check("Refill: turning Health Refill back on heals the dummy", p2.health == p2.data.max_health, "hp %d" % p2.health)


func playback_attack_tests() -> void:
	reset()
	dc.stance = TrainingDummyController.Stance.STAND
	dc.guard = TrainingDummyController.Guard.NONE
	tm.refill_health = false
	approach(1.0)
	send_action("training_record")
	press(InputBuffer.LP)
	step(30)
	send_action("training_record")
	check("Record: playback saved the recorded attack",
		not tm.recording and dc.recording.size() >= 4 and dc.stance == TrainingDummyController.Stance.PLAYBACK,
		"%d ticks, %s" % [dc.recording.size(), dc.stance_name()])
	reset()
	var hp1 := p1.health
	var hp2 := p2.health
	approach(1.0)
	step(80)
	check("Record: playback of a recorded attack hits P1 and not the dummy",
		p1.health < hp1 and p2.health == hp2,
		"p1 %d -> %d, p2 %d -> %d" % [hp1, p1.health, hp2, p2.health])
	dc.recording = PackedInt32Array()
	dc.stance = TrainingDummyController.Stance.STAND
	tm.refill_health = true
	reset()


func pause_tests() -> void:
	reset()
	# Tab opens the training menu and pauses the tree.
	send_action("training_menu")
	check("Pause: Tab opens the training menu and pauses", tm._menu.visible and paused)
	# Tab closes it and unpauses.
	send_action("training_menu")
	check("Pause: Tab closes the training menu and unpauses", not tm._menu.visible and not paused)
	# Esc closes the training menu and must not open the HUD pause menu.
	send_action("training_menu")
	send_action("ui_cancel")
	check("Pause: Esc closes the training menu without opening the HUD pause menu",
		not tm._menu.visible and not paused and not m.hud.pause_menu.visible,
		"menu %s paused %s hud %s" % [tm._menu.visible, paused, m.hud.pause_menu.visible])
	# The pause action (gamepad Start) also closes the training menu.
	send_action("training_menu")
	send_action("pause")
	check("Pause: Start closes the training menu", not tm._menu.visible and not paused)
	# With the HUD pause menu up, Tab must not also open the training menu.
	m._unhandled_input(action_event("pause"))
	check("Pause: Esc opens the HUD pause menu", paused and m.hud.pause_menu.visible)
	send_action("training_menu")
	check("Pause: Tab while the HUD pause menu is open does nothing", not tm._menu.visible and paused)
	m.hud._unhandled_input(action_event("ui_cancel"))
	check("Pause: Esc closes the HUD pause menu again", not paused and not m.hud.pause_menu.visible and not tm._menu.visible)


func history_and_frame_tests() -> void:
	reset()
	dc.stance = TrainingDummyController.Stance.STAND
	dc.guard = TrainingDummyController.Guard.NONE
	# History: same input accrues hold ticks, changed inputs add entries.
	hold(6, 4)
	check("History: held direction is one entry with hold count",
		tm.history[0][0] == InputBuffer.pack(6, 0) and tm.history[0][1] >= 4, str(tm.history[0]))
	press(InputBuffer.LP)
	check("History: a new input adds a newer entry",
		(tm.history[0][0] >> InputBuffer.BUTTON_SHIFT) & InputBuffer.LP != 0, str(tm.history[0]))
	var text: String = tm.format_history()
	check("History: plain labels and arrow", text.contains("→") and text.contains("L Punch"), text)
	# Cap at HISTORY_SIZE.
	for i in 30:
		hold(6 if i % 2 == 0 else 4, 1)
	check("History: keeps at most HISTORY_SIZE entries", tm.history.size() == TrainingMode.HISTORY_SIZE, str(tm.history.size()))
	check("History: display caps at HISTORY_DISPLAY_LINES",
		tm.format_history().split("\n").size() <= TrainingMode.HISTORY_DISPLAY_LINES + 1, tm.format_history())

	reset()
	# Frame data on hit.
	tm.show_frame_data = true
	tm._refresh()
	check("Frame data: panel visible when enabled", tm._frame_label.get_parent().visible)
	tm.refill_health = false
	approach(1.0)
	tm.last_frame_data = {}
	var move := p1._move_for_input("LP")
	var hp := p2.health
	press(InputBuffer.LP)
	wait_until(func() -> bool: return not tm.last_frame_data.is_empty(), 120)
	var d: Dictionary = tm.last_frame_data
	check("Frame data: jab on hit matches the move data",
		d.get("name") == move.name and d.get("startup") == move.startup + 1 and d.get("active") == move.active
		and d.get("recovery") == move.recovery and d.get("damage") == move.damage
		and d.get("result") == Fighter.HitResult.HIT and str(d.get("advantage", "")).begins_with("+"),
		str(d))
	check("Frame data: label shows the measured move", tm._frame_label.text.contains("Startup") and tm._frame_label.text.contains(move.name.to_upper()),
		tm._frame_label.text)
	# On block: result is BLOCKED.
	reset()
	dc.guard = TrainingDummyController.Guard.ALL
	tm.last_frame_data = {}
	approach(1.0)
	press(InputBuffer.LP)
	wait_until(func() -> bool: return not tm.last_frame_data.is_empty(), 120)
	d = tm.last_frame_data
	check("Frame data: blocked jab reports BLOCKED", d.get("result") == Fighter.HitResult.BLOCKED, str(d))
	dc.guard = TrainingDummyController.Guard.NONE
	# Knocked down: sweep reports KD.
	reset()
	tm.last_frame_data = {}
	approach(1.0)
	press(InputBuffer.HK, 2)
	wait_until(func() -> bool: return not tm.last_frame_data.is_empty(), 200)
	d = tm.last_frame_data
	check("Frame data: knockdown move reports KD", d.get("advantage") == "KD" and p2.state == Fighter.State.KNOCKDOWN,
		"%s, %s" % [str(d), state_name(p2)])
	# Combo counter: jab canceled into straight (as in the fight sim tests).
	reset()
	tm.last_frame_data = {}
	approach(1.0)
	press(InputBuffer.LP); step(5)
	press(InputBuffer.HP); step(20)
	wait_until(func() -> bool: return p2.combo_hits == 0, 60)
	check("Combo: a cancel combo shows a 2-hit combo",
		tm._last_combo.begins_with("2 hits") and tm._frame_label.text.contains("Last combo"),
		"'%s' hp %d %s combo %d" % [tm._last_combo, p2.health, state_name(p2), p2.combo_hits])
	tm.refill_health = true
	reset()


func menu_option_tests() -> void:
	reset()
	# Frame data advanced toggle (menu check 3) and Input History toggle (check 4).
	checks[2].button_pressed = true
	check("Menu: Frame data toggle shows the frame panel", tm.show_frame_data and tm._frame_label.get_parent().visible)
	checks[2].button_pressed = false
	check("Menu: Frame data toggle off hides the panel", not tm.show_frame_data and not tm._frame_label.get_parent().visible)
	checks[3].button_pressed = false
	check("Menu: Input History off hides the history", not tm.show_input_history and not tm._history_label.get_parent().visible)
	checks[3].button_pressed = true
	# Attack Zones toggle (menu check 5) sets debug draw on both fighters.
	checks[4].button_pressed = true
	check("Menu: Attack Zones toggles debug draw on both fighters", tm.show_hitboxes and p1.debug_draw and p2.debug_draw)
	checks[4].button_pressed = false
	check("Menu: Attack Zones off clears debug draw", not tm.show_hitboxes and not p1.debug_draw and not p2.debug_draw)
	reset()


func guard_random_tests() -> void:
	reset()
	dc.stance = TrainingDummyController.Stance.STAND
	tm.refill_health = false
	guard_option(option_index(opts[1], "Random")); step(2)
	var blocked := 0
	var hit := 0
	for i in 12:
		approach(1.0)
		tm.last_frame_data = {}
		press(InputBuffer.LP)
		wait_until(func() -> bool: return not tm.last_frame_data.is_empty(), 120)
		if tm.last_frame_data.get("result") == Fighter.HitResult.BLOCKED:
			blocked += 1
		elif tm.last_frame_data.get("result") == Fighter.HitResult.HIT:
			hit += 1
		wait_until(func() -> bool: return p1.is_actionable() and p2.is_actionable(), 90)
	check("Guard Random: blocks some attacks and lets some through", blocked > 0 and hit > 0,
		"%d blocked, %d hit" % [blocked, hit])
	guard_option(option_index(opts[1], "None"))
	tm.refill_health = true
	reset()


func menu_button_tests() -> void:
	reset()
	dc.stance = TrainingDummyController.Stance.STAND
	var buttons := tm._menu.find_children("*", "Button", true, false).filter(
		func(b: Node) -> bool: return not (b is OptionButton) and b is Button and (b as Button).text in ["Close", "Record Dummy (F6)"])
	check("Menu: Close and Record buttons exist", buttons.size() == 2, str(buttons.map(func(b: Button) -> String: return b.text)))
	# Close button unpauses and hides the menu.
	send_action("training_menu")
	var close_button: Button = buttons.filter(func(b: Button) -> bool: return b.text == "Close")[0]
	close_button.pressed.emit()
	check("Menu: Close button hides the menu and unpauses", not tm._menu.visible and not paused)
	# Record button starts recording and unpauses.
	send_action("training_menu")
	var record_button: Button = buttons.filter(func(b: Button) -> bool: return b.text.begins_with("Record Dummy"))[0]
	record_button.pressed.emit()
	check("Menu: Record button starts recording and unpauses", tm.recording and not paused and not tm._menu.visible,
		"recording %s paused %s" % [tm.recording, paused])
	# Pressing Record again from the menu stops recording instead of restarting it.
	hold(6, 6)
	send_action("training_menu")
	record_button.pressed.emit()
	check("Menu: Record button stops an active recording", not tm.recording and not paused and not tm._menu.visible
		and dc.stance == TrainingDummyController.Stance.PLAYBACK,
		"recording %s stance %s" % [tm.recording, dc.stance_name()])
	dc.recording = PackedInt32Array()
	dc.stance = TrainingDummyController.Stance.STAND
	reset()


func dispatch_action(action_name: String) -> void:
	for down in [true, false]:
		Input.parse_input_event(action_event(action_name, down))
		await process_frame
		await process_frame

func dispatch_key(code: int) -> void:
	for down in [true, false]:
		var key := InputEventKey.new()
		key.physical_keycode = code
		key.keycode = code
		key.pressed = down
		Input.parse_input_event(key)
		await process_frame
		await process_frame

func real_input_tests() -> void:
	reset()
	await dispatch_action("training_menu")
	check("Input: real Tab event opens the training menu and pauses", tm._menu.visible and paused,
		"menu %s paused %s" % [tm._menu.visible, paused])
	await dispatch_action("ui_cancel")
	check("Input: real Esc closes the training menu without opening HUD pause",
		not tm._menu.visible and not paused and not m.hud.pause_menu.visible,
		"menu %s paused %s hud %s" % [tm._menu.visible, paused, m.hud.pause_menu.visible])
	await dispatch_action("pause")
	check("Input: real Pause opens the HUD pause menu", paused and m.hud.pause_menu.visible and not tm._menu.visible)
	await dispatch_action("training_menu")
	check("Input: real Tab is ignored while the HUD pause menu is open", not tm._menu.visible and paused)
	await dispatch_action("ui_cancel")
	check("Input: real Esc closes the HUD pause menu", not paused and not m.hud.pause_menu.visible)
	# F5 (debug-build restart) must behave like the other resets during training.
	if OS.is_debug_build():
		reset()
		send_action("training_record")
		hold(6, 12)
		await dispatch_key(KEY_F5)
		check("Reset: real F5 during recording stops recording and returns control",
			not tm.recording and p1.controller == ctl and p2.controller == dc,
			"recording %s" % tm.recording)
		reset()
		# F5 while the training menu is open must not leave the menu stuck visible unpaused.
		send_action("training_menu")
		await dispatch_key(KEY_F5)
		check("Reset: real F5 with the training menu open resets and closes the menu",
			not tm._menu.visible and not paused and p1.controller == ctl,
			"menu %s paused %s ctl %s" % [tm._menu.visible, paused, p1.controller == ctl])
		reset()


func leaving_tests() -> void:
	# Leave while the training menu is open: must not leave the next scene paused and
	# must not leak the training-only input actions.
	send_action("training_menu")
	var was_paused := paused
	await goto_scene(MAIN_MENU_SCENE)
	check("Leave: leaving training with the menu open unpauses the tree", was_paused and not paused,
		"was %s now %s" % [was_paused, paused])
	var leaked: Array = []
	for action_name in ["training_menu", "training_reset", "training_record", "training_playback"]:
		if InputMap.has_action(action_name):
			leaked.append(action_name)
	check("Leave: training-only input actions are removed", leaked.is_empty(), str(leaked))

	# Re-enter training: actions are back, nothing duplicated, menus unpaused, fresh state.
	await enter_training()
	var missing: Array = []
	for action_name in ["training_menu", "training_reset", "training_record", "training_playback"]:
		if not InputMap.has_action(action_name):
			missing.append(action_name)
	check("Re-enter: training input actions exist again", missing.is_empty() and InputMap.action_get_events("training_menu").size() == 2,
		"missing %s" % str(missing))
	check("Re-enter: fresh TrainingMode is unpaused with defaults",
		not paused and not tm._menu.visible and tm.show_frame_data == false and tm.refill_health
		and tm.infinite_meter and tm.history.all(func(e: Array) -> bool: return e[0] == InputBuffer.pack(InputBuffer.NEUTRAL, 0)),
		"paused %s menu %s frame %s refill %s inf %s history %s" % [paused, tm._menu.visible, tm.show_frame_data,
			tm.refill_health, tm.infinite_meter, str(tm.history)])
	send_action("training_menu")
	check("Re-enter: Tab opens the training menu again", tm._menu.visible and paused)
	send_action("training_menu")
	check("Re-enter: Tab closes it again", not tm._menu.visible and not paused)
	# Input still works after re-entry: the dummy takes a hit.
	reset()
	approach(1.0)
	var hp := p2.health
	press(InputBuffer.LP); step(10)
	check("Re-enter: training still simulates a hit", p2.health < hp, "hp %d -> %d" % [hp, p2.health])

	# Leave via the HUD pause menu (unpaused path) also clears the actions.
	m._unhandled_input(action_event("pause"))
	m.hud.main_menu_pressed.emit()
	await process_frame; await process_frame
	check("Leave: HUD pause menu path leaves the tree unpaused and clears actions",
		not paused and not InputMap.has_action("training_menu") and current_scene.scene_file_path == MAIN_MENU_SCENE)


func _initialize() -> void:
	OS.add_logger(errors)
	await process_frame
	var gs = root.get_node("GameState")
	gs.use_engine_content()

	await enter_training()
	check("Training: dummy controller, fight starts without intro",
		dc != null and m.phase == m.Phase.FIGHT and not p1.input_locked)

	dummy_mode_tests()
	guard_tests()
	recording_tests()
	playback_attack_tests()
	reset_tests()
	meter_and_refill_tests()
	pause_tests()
	history_and_frame_tests()
	menu_option_tests()
	guard_random_tests()
	menu_button_tests()
	await real_input_tests()
	await leaving_tests()

	gs.mode = gs.Mode.VS_CPU
	check("no script errors during the run", errors.count == 0, "%d, first: %s" % [errors.count, errors.first])
	print("\n%d failure(s)" % fails)
	paused = false
	if current_scene:
		current_scene.free()
	quit(1 if fails else 0)
