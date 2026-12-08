extends Control
## Arcade results & per-fighter ending. A cleared run shows the fighter's 3D ending
## vignette and 4-line parody epilogue alongside "ARCADE CLEAR" and the run stats, then
## (on confirm or after a while) rolls the credits; a run given up shows "GAME OVER" and
## returns to the main menu. The score is saved as the character's best if it beats it.

const MAIN_MENU_SCENE := "res://scenes/main_menu.tscn"
const ArcadeEndings := preload("res://scripts/arcade/arcade_endings.gd")
const GOLD := UiStyle.ACCENT # (was gold: the accent of the modern theme)
const AUTO_CREDITS_SECONDS := 30.0
const VIGNETTE_SIZE := Vector2(820, 460)

var _run: ArcadeRun
var _results: Control
var _credits: CreditsRoll
var _credits_hint: Label
var _time := 0.0
var _record_label: Label
var _leaving := false


func _ready() -> void:
	Audio.music(&"menu")
	_run = GameState.arcade
	if _run == null: # scene run on its own (editor F6): show a sample cleared run
		GameState.ensure_selections()
		_run = ArcadeRun.create(GameState.player_character, GameState.roster, 1, 1, GameState.arcade_arenas(), GameState.boss_stage)
		_run.cleared = true
	var previous_best := ArcadeRun.best_score(_run.player)
	var record := _run.record_best()

	var background := ColorRect.new()
	background.color = Color(0.03, 0.03, 0.06)
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	UiStyle.add_backdrop(self, background)

	_results = HBoxContainer.new()
	_results.set_anchors_preset(Control.PRESET_FULL_RECT)
	(_results as HBoxContainer).alignment = BoxContainer.ALIGNMENT_CENTER
	_results.add_theme_constant_override("separation", 56 if _run.cleared else 80)
	add_child(_results)

	if _run.cleared:
		_results.add_child(_build_ending_panel(_run.player))
	else:
		var portrait := TextureRect.new()
		portrait.texture = _run.player.portrait
		portrait.custom_minimum_size = Vector2(560, 560)
		portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		portrait.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		portrait.modulate = Color(0.45, 0.45, 0.5)
		_results.add_child(portrait)

	var column := VBoxContainer.new()
	column.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	column.add_theme_constant_override("separation", 14)
	_results.add_child(column)
	var heading := _label("ARCADE CLEAR" if _run.cleared else "GAME OVER", 82 if _run.cleared else 96, Color.WHITE if _run.cleared else Color(1, 0.35, 0.3))
	UiStyle.use_display_font([heading])
	column.add_child(heading)
	column.add_child(_label(_run.player.display_name.to_upper(), 36, Color(0.75, 0.8, 0.9)))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 48)
	grid.add_theme_constant_override("v_separation", 8)
	column.add_child(grid)
	var stages_cleared := _run.stages.size() if _run.cleared else _run.stage
	for row in [
		["SCORE", "%07d" % _run.score],
		["STAGES", "%d / %d" % [stages_cleared, _run.stages.size()]],
		["TIME", _run.clear_time_text()],
		["CONTINUES", str(_run.continues)],
		["PERFECTS", str(_run.perfects)],
		["BEST", "%07d" % maxi(previous_best, _run.score)],
	]:
		grid.add_child(_label(row[0], 32, Color(0.7, 0.7, 0.75)))
		grid.add_child(_label(row[1], 32, Color.WHITE))
	if record:
		_record_label = _label("NEW RECORD!", 42, GOLD)
		column.add_child(_record_label)
	var hint_text := "Enter / A for credits   ·   Esc / B for menu" if _run.cleared else "Enter / A to continue"
	column.add_child(_label(hint_text, 22, Color(0.55, 0.58, 0.65)))
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 24)
	column.add_child(buttons)
	var cont := _button("Continue", 26)
	cont.name = "ContinueButton"
	cont.pressed.connect(_continue)
	buttons.add_child(cont)
	var back := _button("Main Menu", 26)
	back.name = "BackButton"
	back.pressed.connect(_finish)
	buttons.add_child(back)
	cont.grab_focus()

	Audio.voice("winner" if _run.cleared else "game_over")


func _build_ending_panel(character: CharacterData) -> Control:
	var left := VBoxContainer.new()
	left.name = "EndingPanel"
	left.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	left.add_theme_constant_override("separation", 16)

	var frame := PanelContainer.new()
	frame.name = "VignetteFrame"
	UiStyle.use_glass(frame, 6.0)
	left.add_child(frame)

	var container := SubViewportContainer.new()
	container.name = "VignetteContainer"
	container.custom_minimum_size = VIGNETTE_SIZE
	container.stretch = true
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(container)

	var viewport := SubViewport.new()
	viewport.name = "VignetteViewport"
	viewport.own_world_3d = true
	viewport.transparent_bg = false
	viewport.handle_input_locally = false
	container.add_child(viewport)
	Settings.apply_graphics(viewport)
	viewport.size_changed.connect(func() -> void: Settings.apply_graphics(viewport))
	viewport.add_child(ArcadeEndings.create_vignette(character, Settings.graphics == Settings.Graphics.LOW))

	var ending := ArcadeEndings.get_ending(character)
	var card := PanelContainer.new()
	card.name = "EpilogueCard"
	card.custom_minimum_size.x = VIGNETTE_SIZE.x + 12.0
	UiStyle.use_glass(card, 22.0)
	left.add_child(card)

	var text_box := VBoxContainer.new()
	text_box.add_theme_constant_override("separation", 10)
	card.add_child(text_box)

	var title := _label(String(ending.get("title", "ARCADE ENDING")), 28, GOLD)
	title.name = "EndingTitle"
	UiStyle.use_display_font([title])
	text_box.add_child(title)

	var body := _label("\n".join(ending.get("lines", PackedStringArray())), 22, Color(0.94, 0.95, 0.98))
	body.name = "EndingText"
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size.x = VIGNETTE_SIZE.x - 36.0
	body.add_theme_constant_override("line_spacing", 6)
	body.add_theme_constant_override("outline_size", 4)
	text_box.add_child(body)
	return left


func _process(delta: float) -> void:
	_time += delta
	if _record_label:
		_record_label.modulate.a = 0.78 + 0.22 * sin(_time * 5.0)
	if _run.cleared and _credits == null and _time >= AUTO_CREDITS_SECONDS:
		_start_credits()


func _unhandled_input(event: InputEvent) -> void:
	if _leaving:
		return
	if event.is_action_pressed("ui_accept"):
		var focused := get_viewport().gui_get_focus_owner()
		if focused == null or not focused.is_visible_in_tree():
			get_viewport().set_input_as_handled()
			_continue()
	elif event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		Audio.sfx(&"ui_back", -4.0)
		_finish()


func _continue() -> void:
	if _run.cleared and _credits == null:
		_start_credits()
	else:
		_finish()


func _start_credits() -> void:
	if _leaving or _credits != null:
		return
	_results.visible = false
	var focused := get_viewport().gui_get_focus_owner()
	if focused and _results.is_ancestor_of(focused):
		focused.release_focus()
	_credits = CreditsRoll.new()
	add_child(_credits)
	_credits.start()
	_credits_hint = _label("Enter / Esc to return", 20, Color(0.55, 0.58, 0.65))
	_credits_hint.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_credits_hint.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_credits_hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_credits_hint.offset_right = -36
	_credits_hint.offset_bottom = -28
	add_child(_credits_hint)


func _finish() -> void:
	if _leaving:
		return
	_leaving = true
	GameState.arcade = null
	get_tree().change_scene_to_file(MAIN_MENU_SCENE)


func _label(text: String, size: int, color: Color, centered := false) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_constant_override("outline_size", 8)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	if centered:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return label


func _button(text: String, size: int) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(240, 56)
	button.add_theme_font_size_override("font_size", size)
	return button
