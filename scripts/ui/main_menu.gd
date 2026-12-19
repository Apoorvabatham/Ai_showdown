extends Control

const CHARACTER_SELECT_SCENE := "res://scenes/character_select.tscn"
const OPTIONS_SCENE := "res://scenes/options.tscn"
const BEST_SCORES_SCENE := "res://scenes/best_scores.tscn"
const CREDITS_SCENE := "res://scenes/credits.tscn"
const ONLINE_SCENE := "res://scenes/online_menu.tscn"
const REPLAYS_SCENE := "res://scenes/replays.tscn"
const BACKGROUND := "res://assets/ui/menu_background.jpg" # tools/render_menu_background.gd

@onready var start_button: Button = %StartButton
@onready var arcade_button: Button = %ArcadeButton
@onready var story_button: Button = %StoryButton
@onready var quit_button: Button = %QuitButton
@onready var options_button: Button = %OptionsButton
@onready var versus_button: Button = %VersusButton
@onready var training_button: Button = %TrainingButton
@onready var best_scores_button: Button = %BestScoresButton
@onready var credits_button: Button = %CreditsButton


const LOGO := "res://assets/ui/logo.png" # the title, from tools/build_showdown_art.py
const LOGO_SIZE := Vector2(900, 121)
## The Online menu: off, since the internet lobby in online/servers.json is the original
## 3D Fighter's server (AI Showdown has no lobby of its own; LAN play still works if
## turned back on).
const SHOW_ONLINE := false
const DISCLAIMER := "Parody. Not affiliated with or endorsed by any real person or company."
const MODE_DESCRIPTIONS := {
	"StartButton": "Start a VS match against the AI before it automates your workday.",
	"QuickButton": "One round, random stage, random rival—ship to production immediately.",
	"ArcadeButton": "Climb the industry ladder until you face the boss nobody can unplug.",
	"StoryButton": "A fighter-specific campaign with rival beef and a surprisingly dramatic ending.",
	"VersusButton": "Settle an argument locally on one screen—no pitch deck required.",
	"TrainingButton": "Practice your big moves on a patient stand-in who never bills by the hour.",
	"DemoButton": "Let two CPUs settle it on screen while you grab an artisanal coffee.",
	"OnlineButton": "Challenge distant rivals over a network that definitely won't hallucinate.",
	"OptionsButton": "Tweak the sound, the visuals, and how merciful the AI feels today.",
	"BestScoresButton": "High scores you can brag about—until the next model beats them.",
	"ReplaysButton": "Rewatch your finest victories, or quietly bury the footage.",
	"CreditsButton": "The real humans and free assets behind this shameless parody.",
	"QuitButton": "Step away from the screen and go touch some non-virtual grass.",
}

var _mode_description: Label


## Swaps the text title for the logo, like the title screen's (the label stays as a
## fallback if the image is missing).
func _use_logo(title: Label) -> void:
	if not ResourceLoader.exists(LOGO):
		return
	var logo := TextureRect.new()
	logo.name = "Logo"
	logo.texture = load(LOGO)
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.custom_minimum_size = LOGO_SIZE
	title.add_sibling(logo)
	title.get_parent().move_child(logo, title.get_index())
	title.hide()


func _ready() -> void:
	_add_wallpaper()
	var backdrop := UiStyle.backdrop()
	add_child(backdrop)
	move_child(backdrop, 1) # above the plain background, under the fighter showcase
	_use_logo($Center/VBox/Title as Label)
	start_button.pressed.connect(_start.bind(GameState.Mode.VS_CPU))
	var quick_button := start_button.duplicate(0) as Button # 0: without Vs CPU's signal connections
	quick_button.name = "QuickButton"
	quick_button.unique_name_in_owner = false
	quick_button.text = "1v1 Quick Match"
	start_button.add_sibling(quick_button)
	quick_button.pressed.connect(_start.bind(GameState.Mode.QUICK))
	arcade_button.pressed.connect(_start.bind(GameState.Mode.ARCADE))
	if story_button:
		story_button.pressed.connect(_start.bind(GameState.Mode.STORY))
	versus_button.pressed.connect(_start.bind(GameState.Mode.VERSUS))
	training_button.pressed.connect(_start.bind(GameState.Mode.TRAINING))
	# Demo: two CPU fighters on a random stage until a button is pressed.
	var demo_button := training_button.duplicate(0) as Button
	demo_button.name = "DemoButton"
	demo_button.unique_name_in_owner = false
	demo_button.text = "Demo"
	training_button.add_sibling(demo_button)
	demo_button.pressed.connect(func() -> void: GameState.start_demo(get_tree()))
	# Online sits under Versus; built from it so it shares the menu's look.
	if SHOW_ONLINE:
		var online_button := versus_button.duplicate(0) as Button # 0: without Versus's signal connections
		online_button.name = "OnlineButton"
		online_button.unique_name_in_owner = false
		online_button.text = "Online"
		versus_button.add_sibling(online_button)
		online_button.pressed.connect(func() -> void: get_tree().change_scene_to_file(ONLINE_SCENE))
	_add_disclaimer()
	if Net.peer:
		Net.leave() # back at the main menu: any online session is over
	if Net.lobby:
		Net.disconnect_server()
	quit_button.pressed.connect(_on_quit_pressed)
	quit_button.visible = not OS.has_feature("web") # a browser tab has nothing to quit to
	options_button.pressed.connect(func() -> void: get_tree().change_scene_to_file(OPTIONS_SCENE))
	best_scores_button.pressed.connect(func() -> void: get_tree().change_scene_to_file(BEST_SCORES_SCENE))
	# Replays sit under Best Scores; built from it so they share the menu's look.
	var replays_button := best_scores_button.duplicate(0) as Button
	replays_button.name = "ReplaysButton"
	replays_button.unique_name_in_owner = false
	replays_button.text = "Replays"
	best_scores_button.add_sibling(replays_button)
	replays_button.pressed.connect(func() -> void: get_tree().change_scene_to_file(REPLAYS_SCENE))
	credits_button.pressed.connect(func() -> void: get_tree().change_scene_to_file(CREDITS_SCENE))
	_fit_buttons()
	_add_mode_description()
	_add_key_hint()
	start_button.grab_focus()
	_set_mode_description(start_button.name)
	Audio.music(&"menu")
	# Listen for gamepad connection changes to refresh key hints.
	InputSetup.joypads_changed.connect(_on_joypads_changed)
	# `AIShowdown.exe -- --smoke-test` jumps straight into a fight (packaging checks).
	if "--smoke-test" in OS.get_cmdline_user_args():
		if _online_smoke_test():
			return
		if "--determinism" in OS.get_cmdline_user_args():
			(func() -> void:
				DeterminismCheck.run(get_tree())
				get_tree().quit()).call_deferred()
			return
		if "--versus" in OS.get_cmdline_user_args():
			GameState.mode = GameState.Mode.VERSUS
		elif "--training" in OS.get_cmdline_user_args():
			GameState.mode = GameState.Mode.TRAINING
		elif "--demo" in OS.get_cmdline_user_args():
			GameState.start_demo.call_deferred(get_tree())
			return
		elif "--arcade" in OS.get_cmdline_user_args():
			GameState.mode = GameState.Mode.ARCADE
			GameState.ensure_selections()
			GameState.start_arcade(GameState.player_character)
		get_tree().change_scene_to_file.call_deferred("res://scenes/fight.tscn")


func _exit_tree() -> void:
	if InputSetup.joypads_changed.is_connected(_on_joypads_changed):
		InputSetup.joypads_changed.disconnect(_on_joypads_changed)


func _on_joypads_changed() -> void:
	# Refresh key hints which show gamepad buttons.
	var hint := get_node_or_null("KeyHint") as Label
	if hint:
		hint.text = "↑ ↓  choose     Enter / A  select     Esc / B  back"


## `-- --smoke-test --online-host` / `--online-join=IP[:port]`: two processes connect, pick,
## fight with random inputs and print a checksum each (they must match).
## `--server=ws://HOST:PORT/v1/ws` with `--server-host` / `--server-join` / `--server-watch`:
## the same through the internet lobby server, plus a spectator replaying the match.
func _online_smoke_test() -> bool:
	var server_url := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--server="):
			server_url = arg.get_slice("=", 1) if arg.get_slice_count("=") == 2 else arg.substr(9)
	for arg in OS.get_cmdline_user_args():
		if server_url != "" and arg in ["--server-host", "--server-join", "--server-watch"]:
			var role := arg.trim_prefix("--server-")
			var err := Net.start_server_smoke(server_url, role)
			print("SMOKE TEST: lobby server %s as %s (%s)" % [server_url, role, error_string(err)])
			if err != OK:
				get_tree().quit(1)
			return true
		if arg == "--online-host" or arg.begins_with("--online-join="):
			Net.smoke = true
			var err := Net.host() if arg == "--online-host" else Net.join(arg.get_slice("=", 1))
			print("SMOKE TEST: online %s (%s)" % ["hosting" if arg == "--online-host" else "joining", error_string(err)])
			if err != OK:
				get_tree().quit(1)
			return true
	return false


## Behind the menu: a blurred view of the Server Farm, fighters in
## close-up running their routines (MenuShowcase), and a dark band down the left so the
## buttons stay readable. Smoke tests leave straight away, so they skip it.
func _add_wallpaper() -> void:
	var layer := 1
	if ResourceLoader.exists(BACKGROUND):
		var view := TextureRect.new()
		view.name = "StageBackground"
		view.texture = load(BACKGROUND)
		view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		view.set_anchors_preset(Control.PRESET_FULL_RECT)
		view.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(view)
		move_child(view, layer)
		layer += 1
	var back: Control
	if "--smoke-test" in OS.get_cmdline_user_args():
		back = Control.new()
	else:
		back = MenuShowcase.new()
		back.name = "Showcase"
		(back as MenuShowcase).fixed_side = -1.0 # fighters stand right of the menu
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(back)
	move_child(back, layer)
	layer += 1
	var shade := TextureRect.new()
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.32, 0.55, 1.0])
	var clear := Color(0.012, 0.014, 0.02, 0.0)
	var dark := Color(0.012, 0.014, 0.02, 0.88)
	gradient.colors = PackedColorArray([dark, dark.lerp(clear, 0.35), clear, clear])
	var tex := GradientTexture2D.new()
	tex.gradient = gradient
	tex.width = 256
	tex.height = 1
	shade.texture = tex
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	move_child(shade, layer)


## Modern layout: the logo and a left-aligned menu column on the left third, the
## fighter showcase on the right.
func _fit_buttons() -> void:
	var center := $Center as Control
	center.anchor_left = 0.0
	center.anchor_right = 0.0
	center.offset_left = 110.0
	center.offset_right = 110.0 + 700.0
	var box := $Center/VBox as VBoxContainer
	box.add_theme_constant_override("separation", 6)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	var logo := box.get_node_or_null("Logo") as TextureRect
	if logo:
		logo.custom_minimum_size = Vector2(540, 73)
		logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT
		logo.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	# Three tiers: the ways to play (largest), other modes, then the extras (compact,
	# after a gap) so "where do I start" is obvious at a glance.
	const PRIMARY := ["StartButton", "QuickButton", "ArcadeButton", "StoryButton"]
	const EXTRAS := ["OptionsButton", "BestScoresButton", "ReplaysButton", "CreditsButton", "QuitButton"]
	var gap_added := false
	for child in box.get_children():
		if child is Button:
			var button := child as Button
			button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			if child.name in PRIMARY:
				button.custom_minimum_size = Vector2(460, 58)
				button.add_theme_font_size_override("font_size", 27)
			elif child.name in EXTRAS:
				if not gap_added:
					gap_added = true
					var gap := Control.new()
					gap.custom_minimum_size = Vector2(0, 14)
					box.add_child(gap)
					box.move_child(gap, child.get_index())
				button.custom_minimum_size = Vector2(340, 40)
				button.add_theme_font_size_override("font_size", 19)
			else:
				button.custom_minimum_size = Vector2(460, 48)
				button.add_theme_font_size_override("font_size", 22)


## One-line mode description below the menu buttons, updated on focus or hover.
func _add_mode_description() -> void:
	var box := $Center/VBox as VBoxContainer
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 10)
	box.add_child(gap)
	_mode_description = Label.new()
	_mode_description.name = "ModeDescription"
	_mode_description.custom_minimum_size = Vector2(680, 30)
	_mode_description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mode_description.add_theme_font_size_override("font_size", 20)
	_mode_description.add_theme_color_override("font_color", Color(0.75, 0.87, 0.96, 0.95))
	_mode_description.add_theme_constant_override("outline_size", 6)
	_mode_description.add_theme_color_override("font_outline_color", Color.BLACK)
	_mode_description.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_mode_description)
	for child in box.get_children():
		if child is Button and MODE_DESCRIPTIONS.has(child.name):
			var button := child as Button
			button.focus_entered.connect(_set_mode_description.bind(button.name))
			button.mouse_entered.connect(_set_mode_description.bind(button.name))


func _set_mode_description(button_name: String) -> void:
	if _mode_description and MODE_DESCRIPTIONS.has(button_name):
		_mode_description.text = MODE_DESCRIPTIONS[button_name]


## Key hints, bottom left under the menu.
func _add_key_hint() -> void:
	var hint := Label.new()
	hint.name = "KeyHint"
	hint.text = "↑ ↓  choose     Enter / A  select     Esc / B  back"
	hint.add_theme_font_size_override("font_size", 19)
	hint.add_theme_color_override("font_color", Color(0.82, 0.86, 0.92, 0.95))
	hint.add_theme_constant_override("outline_size", 6)
	hint.add_theme_color_override("font_outline_color", Color.BLACK)
	hint.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	hint.offset_left = 110
	hint.offset_top = -74
	hint.offset_bottom = -50
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hint)


## The parody disclaimer along the bottom of the screen.
func _add_disclaimer() -> void:
	var label := Label.new()
	label.name = "Disclaimer"
	label.text = DISCLAIMER
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 18)
	label.add_theme_color_override("font_color", Color(0.85, 0.85, 0.9, 0.85))
	label.add_theme_constant_override("outline_size", 6)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	label.offset_top = -34
	label.offset_bottom = -8
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(label)


func _start(mode: GameState.Mode) -> void:
	GameState.mode = mode
	get_tree().change_scene_to_file(CHARACTER_SELECT_SCENE)


func _on_quit_pressed() -> void:
	get_tree().quit()
