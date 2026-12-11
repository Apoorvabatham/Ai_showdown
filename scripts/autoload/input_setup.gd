extends Node
## Builds both players' input actions ("p1_*", "p2_*"). This is the single source of
## truth for fight controls (the p1 actions in project.godot are only editor defaults
## and are replaced here).
##
## Each player has a remappable binding per action: a keyboard key and a gamepad button
## (Options → Controls; saved by Settings). Defaults: P1 = WASD + U I J K L, P2 = arrows
## + numpad 4 5 / 1 2 / 6 (with a fallback on [ ] ; ' / for keyboards without a numpad,
## kept while P2's binding is the default). Gamepad: D-pad + left stick always move;
## buttons X Y A B RB by default, and the triggers can be bound too. Pad 1 → P1, pad 2 →
## P2, or the other way round when `swap_pads` is set.

signal joypads_changed

const ACTIONS := ["left", "right", "up", "down", "lp", "hp", "lk", "hk", "sidestep", "power", "super"]
## Actions whose gamepad button can be remapped (movement is always D-pad + left stick).
const PAD_ACTIONS := ["lp", "hp", "lk", "hk", "sidestep", "power", "super"]
const ACTION_NAMES := {
	"left": "Left", "right": "Right", "up": "Up / Jump", "down": "Down / Crouch",
	"lp": "Light Punch", "hp": "Heavy Punch", "lk": "Light Kick", "hk": "Heavy Kick", "sidestep": "Sidestep",
	"power": "Power Move", "super": "Super Move",
}
## Pseudo button codes for the analog triggers (bound as "pressed past half way").
const PAD_TRIGGER_LEFT := 100 + JOY_AXIS_TRIGGER_LEFT
const PAD_TRIGGER_RIGHT := 100 + JOY_AXIS_TRIGGER_RIGHT
## Buttons that can be bound (Start and Back stay reserved for pause / training menu).
const BINDABLE_PAD := [JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_X, JOY_BUTTON_Y,
	JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER, PAD_TRIGGER_LEFT, PAD_TRIGGER_RIGHT,
	JOY_BUTTON_LEFT_STICK, JOY_BUTTON_RIGHT_STICK]
## Keys that can't be bound (Esc pauses and cancels menus).
const RESERVED_KEYS := [KEY_ESCAPE]
const PAD_NAMES := {
	JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
	JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB",
	PAD_TRIGGER_LEFT: "LT", PAD_TRIGGER_RIGHT: "RT",
	JOY_BUTTON_LEFT_STICK: "L3", JOY_BUTTON_RIGHT_STICK: "R3",
}

const DEFAULT_KEYS := {
	"p1": {"left": KEY_A, "right": KEY_D, "up": KEY_W, "down": KEY_S,
		"lp": KEY_U, "hp": KEY_I, "lk": KEY_J, "hk": KEY_K, "sidestep": KEY_L,
		"power": KEY_O, "super": KEY_P},
	"p2": {"left": KEY_LEFT, "right": KEY_RIGHT, "up": KEY_UP, "down": KEY_DOWN,
		"lp": KEY_KP_4, "hp": KEY_KP_5, "lk": KEY_KP_1, "hk": KEY_KP_2, "sidestep": KEY_KP_6,
		"power": KEY_KP_7, "super": KEY_KP_8},
}
## P2's second keys for keyboards without a numpad (only while the binding is default).
const P2_FALLBACK_KEYS := {"lp": KEY_BRACKETLEFT, "hp": KEY_BRACKETRIGHT, "lk": KEY_SEMICOLON,
	"hk": KEY_APOSTROPHE, "sidestep": KEY_SLASH, "power": KEY_BACKSLASH, "super": KEY_EQUAL}
const DEFAULT_PAD := {"lp": JOY_BUTTON_X, "hp": JOY_BUTTON_Y, "lk": JOY_BUTTON_A, "hk": JOY_BUTTON_B,
	"sidestep": JOY_BUTTON_RIGHT_SHOULDER, "power": JOY_BUTTON_LEFT_SHOULDER, "super": PAD_TRIGGER_RIGHT}
const PAD_DIRECTIONS := {
	"left": [JOY_BUTTON_DPAD_LEFT, JOY_AXIS_LEFT_X, -1.0], "right": [JOY_BUTTON_DPAD_RIGHT, JOY_AXIS_LEFT_X, 1.0],
	"up": [JOY_BUTTON_DPAD_UP, JOY_AXIS_LEFT_Y, -1.0], "down": [JOY_BUTTON_DPAD_DOWN, JOY_AXIS_LEFT_Y, 1.0],
}
const DEADZONE := 0.3

## "p1"/"p2" -> action -> {key: keycode, pad: button code (PAD_ACTIONS only)}.
var bindings := {}
var _swap_pads := false


func _ready() -> void:
	bindings = default_bindings()
	_setup_ui_pad_actions()
	apply(false)
	Input.joy_connection_changed.connect(_on_joy_connection_changed)


func _exit_tree() -> void:
	if Input.joy_connection_changed.is_connected(_on_joy_connection_changed):
		Input.joy_connection_changed.disconnect(_on_joy_connection_changed)


func _on_joy_connection_changed(_device: int, _connected: bool) -> void:
	apply(_swap_pads)
	joypads_changed.emit()


## Ensures gamepad A / B trigger Godot's built-in ui_accept / ui_cancel actions so every
## menu can be confirmed and backed out with a gamepad alone (matching the UI hints).
func _setup_ui_pad_actions() -> void:
	_ensure_pad_action(&"ui_accept", JOY_BUTTON_A)
	_ensure_pad_action(&"ui_cancel", JOY_BUTTON_B)


func _ensure_pad_action(action: StringName, button_index: JoyButton) -> void:
	if not InputMap.has_action(action):
		return
	for ev in InputMap.action_get_events(action):
		if ev is InputEventJoypadButton and (ev as InputEventJoypadButton).button_index == button_index:
			return
	var pad := InputEventJoypadButton.new()
	pad.device = -1
	pad.button_index = button_index
	InputMap.action_add_event(action, pad)


func default_bindings() -> Dictionary:
	var out := {}
	for player: String in ["p1", "p2"]:
		out[player] = {}
		for action: String in ACTIONS:
			var binding := {key = DEFAULT_KEYS[player][action]}
			if action in PAD_ACTIONS:
				binding.pad = DEFAULT_PAD[action]
			out[player][action] = binding
	return out


## Rebinds one action. If another action already uses that key (either player) or
## gamepad button (same player), the two swap, so nothing is ever left unbound.
func set_binding(player: String, action: String, kind: String, code: int) -> void:
	if kind == "key" and (code <= 0 or code in RESERVED_KEYS):
		return
	if kind == "pad" and not (code in BINDABLE_PAD):
		return
	var mine: Dictionary = bindings[player][action]
	var old: int = mine[kind]
	var players: Array = ["p1", "p2"] if kind == "key" else [player]
	for p: String in players:
		for other: String in ACTIONS:
			if p == player and other == action:
				continue
			var theirs: Dictionary = bindings[p][other]
			if theirs.has(kind) and theirs[kind] == code:
				theirs[kind] = old
	mine[kind] = code
	apply(_swap_pads)


func reset_player(player: String) -> void:
	bindings[player] = default_bindings()[player]
	var other_player := "p2" if player == "p1" else "p1"
	_resolve_key_conflicts(other_player, player)
	apply(_swap_pads)


func key_name(code: int) -> String:
	var name := OS.get_keycode_string(code)
	return name.replace("Kp ", "Num ") if name != "" else "?"


func pad_name(code: int) -> String:
	return PAD_NAMES.get(code, "?")


## The gamepad index used by a player ("p1" -> 0, unless swapped).
func pad_device(player: String) -> int:
	var pad := 0 if player == "p1" else 1
	return 1 - pad if _swap_pads else pad


func save_bindings(cfg: ConfigFile) -> void:
	for player: String in bindings:
		for action: String in ACTIONS:
			var binding: Dictionary = bindings[player][action]
			cfg.set_value("controls", "%s_%s_key" % [player, action], binding.key)
			if binding.has("pad"):
				cfg.set_value("controls", "%s_%s_pad" % [player, action], binding.pad)


func load_bindings(cfg: ConfigFile) -> void:
	bindings = default_bindings()
	var explicit_keys := {}
	var explicit_pads := {}
	for player: String in ["p1", "p2"]:
		explicit_keys[player] = {}
		explicit_pads[player] = {}
		for action: String in ACTIONS:
			var binding: Dictionary = bindings[player][action]
			var key_entry := "%s_%s_key" % [player, action]
			if cfg.has_section_key("controls", key_entry):
				var key_val := _read_int(cfg.get_value("controls", key_entry))
				if key_val > 0 and not (key_val in RESERVED_KEYS):
					binding.key = key_val
					explicit_keys[player][action] = true
			if binding.has("pad"):
				var pad_entry := "%s_%s_pad" % [player, action]
				if cfg.has_section_key("controls", pad_entry):
					var pad_val := _read_int(cfg.get_value("controls", pad_entry))
					if pad_val in BINDABLE_PAD:
						binding.pad = pad_val
						explicit_pads[player][action] = true
	_dedupe_loaded_keys(explicit_keys)
	_dedupe_loaded_pads(explicit_pads)


static func _read_int(val: Variant) -> int:
	if val is int:
		return val
	if val is float:
		return int(val)
	if val is String and (val as String).is_valid_int():
		return int(val)
	return -1


func _resolve_key_conflicts(mutable_player: String, fixed_player: String) -> void:
	var used := {}
	for action: String in ACTIONS:
		used[bindings[fixed_player][action].key] = true
	var conflicts: Array[String] = []
	for action: String in ACTIONS:
		var k: int = bindings[mutable_player][action].key
		if used.has(k):
			conflicts.append(action)
		else:
			used[k] = true
	for action: String in conflicts:
		_assign_free_key(mutable_player, action, used, [mutable_player, fixed_player])


func _dedupe_loaded_keys(explicit_keys: Dictionary) -> void:
	var used := {}
	var conflicts: Array[Array] = []
	for pass_explicit in [true, false]:
		for player: String in ["p1", "p2"]:
			for action: String in ACTIONS:
				if bool(explicit_keys[player].has(action)) != pass_explicit:
					continue
				var k: int = bindings[player][action].key
				if used.has(k):
					conflicts.append([player, action])
				else:
					used[k] = true
	for pair: Array in conflicts:
		var player: String = pair[0]
		var other: String = "p2" if player == "p1" else "p1"
		_assign_free_key(player, pair[1], used, [player, other])


func _assign_free_key(player: String, action: String, used: Dictionary, search_players: Array) -> void:
	var fallback: int = DEFAULT_KEYS[player][action]
	if not used.has(fallback):
		bindings[player][action].key = fallback
		used[fallback] = true
		return
	for candidate_player: String in search_players:
		for a: String in ACTIONS:
			var c: int = DEFAULT_KEYS[candidate_player][a]
			if not used.has(c):
				bindings[player][action].key = c
				used[c] = true
				return


func _dedupe_loaded_pads(explicit_pads: Dictionary) -> void:
	for player: String in ["p1", "p2"]:
		var used := {}
		var conflicts: Array[String] = []
		for pass_explicit in [true, false]:
			for action: String in PAD_ACTIONS:
				if bool(explicit_pads[player].has(action)) != pass_explicit:
					continue
				var code: int = bindings[player][action].pad
				if used.has(code):
					conflicts.append(action)
				else:
					used[code] = true
		for action: String in conflicts:
			var fallback: int = DEFAULT_PAD[action]
			if not used.has(fallback):
				bindings[player][action].pad = fallback
				used[fallback] = true
				continue
			for code: int in BINDABLE_PAD:
				if not used.has(code):
					bindings[player][action].pad = code
					used[code] = true
					break


## Rebuilds every p1_/p2_ action from the bindings. `swap_pads` gives gamepad 1 to P2
## and gamepad 2 to P1.
func apply(swap_pads: bool) -> void:
	_swap_pads = swap_pads
	if bindings.is_empty():
		bindings = default_bindings()
	var bound_keys := {}
	for p: String in ["p1", "p2"]:
		for a: String in ACTIONS:
			bound_keys[bindings[p][a].key] = true
	for player: String in ["p1", "p2"]:
		var pad := pad_device(player)
		for action: String in ACTIONS:
			var name := "%s_%s" % [player, action]
			if InputMap.has_action(name):
				InputMap.action_erase_events(name)
			else:
				InputMap.add_action(name)
			InputMap.action_set_deadzone(name, DEADZONE)
			var binding: Dictionary = bindings[player][action]
			_add_key(name, binding.key)
			if player == "p2" and P2_FALLBACK_KEYS.has(action) and binding.key == DEFAULT_KEYS.p2[action]:
				var fallback: int = P2_FALLBACK_KEYS[action]
				if not bound_keys.has(fallback):
					_add_key(name, fallback)
			if PAD_DIRECTIONS.has(action):
				_add_pad_button(name, pad, PAD_DIRECTIONS[action][0])
				var stick := InputEventJoypadMotion.new()
				stick.device = pad
				stick.axis = PAD_DIRECTIONS[action][1]
				stick.axis_value = PAD_DIRECTIONS[action][2]
				InputMap.action_add_event(name, stick)
			else:
				_add_pad_button(name, pad, binding.pad)


func _add_key(action: String, code: int) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	InputMap.action_add_event(action, ev)


func _add_pad_button(action: String, device: int, code: int) -> void:
	if code >= 100: # a trigger, as an analog axis
		var trigger := InputEventJoypadMotion.new()
		trigger.device = device
		trigger.axis = code - 100
		trigger.axis_value = 1.0
		InputMap.action_add_event(action, trigger)
	else:
		var button := InputEventJoypadButton.new()
		button.device = device
		button.button_index = code
		InputMap.action_add_event(action, button)


## Human-readable controls for menus and the move list.
func describe(player: String) -> String:
	var b: Dictionary = bindings[player]
	return "%s%s%s%s move · %s/%s punch · %s/%s kick · %s power · %s super · %s sidestep" % [
		key_name(b.up.key), key_name(b.left.key), key_name(b.down.key), key_name(b.right.key),
		key_name(b.lp.key), key_name(b.hp.key), key_name(b.lk.key), key_name(b.hk.key),
		key_name(b.power.key), key_name(b.super.key), key_name(b.sidestep.key)]
