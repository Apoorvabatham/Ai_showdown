extends Control
## Character select: portrait roster, a 3D preview of the focused fighter performing a
## routine that matches their CPU personality (FighterShowcase), stats and moves.
## Vs CPU: pick with any device; the CPU opponent is random.
## Versus: P1 then P2 pick in turn, each with their own controls (up/down to move,
## Light Punch to confirm, Heavy Punch to go back), then the VS screen.
## Training: pick your fighter, then the training dummy, then straight into the fight.
## Arcade: pick your fighter; the ladder of opponents is generated (GameState.arcade).
## Online: each player picks on their own machine; once both have, the host picks the
## stage and the guest waits (Net autoload). Back un-picks, then leaves.
## Vs CPU, Versus and Training continue to the stage select.

const VS_SCENE := "res://scenes/vs_screen.tscn"
const STORY_SCENE := "res://scenes/story_screen.tscn"
const STAGE_SELECT_SCENE := "res://scenes/stage_select.tscn"
const FIGHT_SCENE := "res://scenes/fight.tscn"
const MAIN_MENU_SCENE := "res://scenes/main_menu.tscn"
const ONLINE_MENU_SCENE := "res://scenes/online_menu.tscn"
const HEALTH_SCALE := 1200.0 # max_health shown as a full bar
const PORTRAIT_INSET := 5 # px between a tile's edge and its portrait: the focused border is 5 px wide
## The "?" tile at the end of the grid: confirms to a random roster fighter (UI randomness,
## never the deterministic fight sim).
const RANDOM_LABEL := "Random"

@onready var roster_box: GridContainer = %Roster
@onready var viewport: SubViewport = %Viewport
@onready var name_label: Label = %NameLabel
@onready var archetype_label: Label = %ArchetypeLabel
@onready var description_label: Label = %DescriptionLabel
@onready var power_bar: ProgressBar = %PowerBar
@onready var speed_bar: ProgressBar = %SpeedBar
@onready var health_bar: ProgressBar = %HealthBar
@onready var signature_label: Label = %SignatureLabel
@onready var title_label: Label = $Margin/VBox/Title

const PLAYER_COLORS := [Color(0.35, 0.6, 1.0), Color(1.0, 0.4, 0.35)]

var _turntable: Node3D
var _models := {} # CharacterData -> FighterModel
var _alt_models := {} # CharacterData -> FighterModel (built lazily for mirror-match previews)
var _focused: CharacterData
var _focused_model: FighterModel
var _showcase: FighterShowcase
var _effects: Node3D # showcase effects, outside the turning turntable
# Versus mode state
var _versus := false
var _picking := 0 # 0 = P1 choosing, 1 = P2 choosing
var _cursor := 0
var _p1_pick := -1
var _styles: Array = [] # per button: [normal, focused]
var _badges: Array[Label] = [] # per button: visible P1/P2 marker
## Grid index of the "?" Random tile (one past the last roster fighter), or -1 if absent.
var _random_index := -1
# Training: true once the player's fighter is chosen and the dummy is being picked
var _picking_dummy := false
var _leaving := false
var _controls_grid: GridContainer


func _ready() -> void:
	Audio.music(&"menu")
	Audio.voice("choose_your_character")
	UiStyle.add_backdrop(self, get_node_or_null("Background"))
	UiStyle.use_glass(get_node_or_null("Margin/VBox/Main/Info"), 30.0)
	var info := "Margin/VBox/Main/Info/VBox/"
	(get_node(info + "NameLabel") as Label).add_theme_color_override("font_color", Color.WHITE)
	(get_node(info + "SignatureTitle") as Label).add_theme_color_override("font_color", UiStyle.ACCENT)
	(get_node(info + "SignatureTitle") as Label).text = "CONTROLS"
	_controls_grid = GridContainer.new()
	_controls_grid.name = "ControlsGrid"
	_controls_grid.columns = 3
	_controls_grid.add_theme_constant_override("h_separation", 14)
	_controls_grid.add_theme_constant_override("v_separation", 4)
	signature_label.add_sibling(_controls_grid)
	signature_label.hide()
	for bar_name in ["PowerBar", "SpeedBar", "HealthBar"]:
		UiStyle.accent_bar(get_node_or_null(info + "Stats/" + bar_name) as ProgressBar)
	UiStyle.use_display_font([get_node_or_null("Margin/VBox/Title"), get_node_or_null("Margin/VBox/Main/Info/VBox/NameLabel")])
	_build_preview_stage()
	var cols := _columns()
	roster_box.columns = cols
	var rows := ceili(float(_tile_count()) / cols)
	if rows >= 6:
		roster_box.add_theme_constant_override("h_separation", 12)
		roster_box.add_theme_constant_override("v_separation", 12)
	for character in GameState.roster:
		roster_box.add_child(_make_portrait_button(character))
		var model := FighterModel.new()
		_turntable.add_child(model)
		model.build(character)
		model.visible = false
		_models[character] = model
	_random_index = roster_box.get_child_count()
	roster_box.add_child(_make_random_button())
	_versus = GameState.mode == GameState.Mode.VERSUS
	if roster_box.get_child_count() == 0:
		return
	var start := clampi(GameState.roster.find(GameState.player_character), 0, roster_box.get_child_count() - 1)
	if _versus:
		for button in roster_box.get_children():
			(button as Button).focus_mode = Control.FOCUS_NONE # no shared UI navigation
		_cursor = start
		_refresh_versus()
	else:
		_wire_grid_focus(cols)
		(roster_box.get_child(start) as Button).grab_focus()
	if GameState.is_online():
		_add_security_badge()
		Net.lobby_changed.connect(_refresh_online)
		_refresh_online()
	# Listen for gamepad connection changes to refresh versus mode hints.
	InputSetup.joypads_changed.connect(_on_joypads_changed)


func _exit_tree() -> void:
	if Net.lobby_changed.is_connected(_refresh_online):
		Net.lobby_changed.disconnect(_refresh_online)
	if InputSetup.joypads_changed.is_connected(_on_joypads_changed):
		InputSetup.joypads_changed.disconnect(_on_joypads_changed)


func _on_joypads_changed() -> void:
	if _versus:
		_refresh_versus()


func _process(delta: float) -> void:
	if _showcase:
		_showcase.process(delta)


func _unhandled_input(event: InputEvent) -> void:
	if _versus:
		_versus_input(event)
	elif GameState.is_online() and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		Audio.sfx(&"ui_back", -4.0)
		if Net.local_pick >= 0:
			Net.pick(-1) # change your mind
		else:
			Net.leave()
			get_tree().change_scene_to_file(Net.SERVER_LOBBY_SCENE if Net.is_server_open() else ONLINE_MENU_SCENE)
	elif event.is_action_pressed("ui_cancel"):
		if _picking_dummy:
			Audio.sfx(&"ui_back", -4.0)
			_picking_dummy = false
			title_label.text = "SELECT YOUR FIGHTER"
			_refresh_training_badges()
			if _focused:
				_show_details(_focused)
			get_viewport().set_input_as_handled()
		else:
			_back_to_menu()


func _back_to_menu() -> void:
	if _leaving:
		return
	_leaving = true
	Audio.sfx(&"ui_back", -4.0)
	get_tree().change_scene_to_file(MAIN_MENU_SCENE)


func _versus_input(event: InputEvent) -> void:
	if _leaving:
		return
	var prefix := "p%d_" % (_picking + 1)
	var count := roster_box.get_child_count()
	if count <= 0:
		return
	if event.is_action_pressed(prefix + "up"):
		_move_cursor(-roster_box.columns, count)
	elif event.is_action_pressed(prefix + "down"):
		_move_cursor(roster_box.columns, count)
	elif roster_box.columns > 1 and event.is_action_pressed(prefix + "left"):
		_move_cursor(-1, count)
	elif roster_box.columns > 1 and event.is_action_pressed(prefix + "right"):
		_move_cursor(1, count)
	elif event.is_action_pressed(prefix + "lp"):
		_confirm_versus(_cursor)
	elif event.is_action_pressed(prefix + "hp") or event.is_action_pressed("ui_cancel"):
		if _picking == 1:
			_picking = 0 # P2 backs out: P1 chooses again
			_cursor = clampi(_p1_pick, 0, count - 1)
			_p1_pick = -1
			Audio.sfx(&"ui_back", -4.0)
			_refresh_versus()
			get_viewport().set_input_as_handled()
		else:
			_back_to_menu()


## Explicit grid focus neighbors so focus_entered scale tweens never skew geometric lookup.
func _wire_grid_focus(cols: int) -> void:
	var count := roster_box.get_child_count()
	for i in count:
		var tile := roster_box.get_child(i) as Control
		var row := i / cols
		var row_start := row * cols
		var row_end := mini(row_start + cols - 1, count - 1)
		var col := i % cols
		if cols > 1:
			tile.focus_neighbor_left = roster_box.get_child(i - 1 if col > 0 else row_end).get_path()
			tile.focus_neighbor_right = roster_box.get_child(i + 1 if i < row_end else row_start).get_path()
		var bottom := i + cols if i + cols < count else col
		var top := i - cols
		if top < 0:
			top = col
			while top + cols < count:
				top += cols
		tile.focus_neighbor_top = roster_box.get_child(top).get_path()
		tile.focus_neighbor_bottom = roster_box.get_child(bottom).get_path()


## Tiles in the grid: the roster plus the Random tile.
func _tile_count() -> int:
	return maxi(GameState.roster.size(), 1) + 1


## Portraits per row: one column up to five tiles, then two.
func _columns() -> int:
	# Three across past eight tiles: two columns made 11 tiles tiny (names unreadable).
	return 1 if _tile_count() <= 5 else 2 if _tile_count() <= 8 else 3


func _move_cursor(step: int, count: int) -> void:
	if count <= 0:
		return
	_cursor = wrapi(_cursor + step, 0, count)
	Audio.sfx(&"ui_focus", -6.0)
	_refresh_versus()


func _confirm_versus(index: int) -> void:
	if _leaving:
		return
	# The "?" tile resolves to a concrete roster fighter before it is locked in.
	if index == _random_index:
		var picked := _random_roster_fighter()
		if picked == null:
			return
		index = GameState.roster.find(picked)
	if index < 0 or index >= GameState.roster.size():
		return
	Audio.sfx(&"ui_accept", -4.0)
	if _picking == 0:
		_p1_pick = index
		_picking = 1
		_cursor = index # P2 starts on the same fighter; mirror matches are allowed
		_refresh_versus()
		return
	_leaving = true
	GameState.player_character = GameState.roster[clampi(_p1_pick, 0, GameState.roster.size() - 1)]
	GameState.p2_character = GameState.roster[index]
	get_tree().change_scene_to_file(STAGE_SELECT_SCENE)


## Title, hint, cursor highlight and P1's locked pick for the player currently choosing.
func _refresh_versus() -> void:
	var count := roster_box.get_child_count()
	if count <= 0:
		return
	_cursor = clampi(_cursor, 0, count - 1)
	var player := _picking + 1
	($Margin/VBox/Title as Label).text = "PLAYER %d  -  SELECT YOUR FIGHTER" % player
	($Margin/VBox/Hint as Label).text = "PLAYER %d:  %s  ·  Light Punch to select  ·  Heavy Punch to go back" % [
		player, ("WASD or stick" if player == 1 else "Arrows or stick") if roster_box.columns > 1
			else ("W / S or stick" if player == 1 else "Up / Down arrows or stick")]
	for i in count:
		var button := roster_box.get_child(i) as Button
		var is_cursor := (i == _cursor)
		var is_p1 := (_picking == 1 and i == _p1_pick)
		var style: StyleBoxFlat = (_styles[i][1] if (is_cursor or is_p1) else _styles[i][0]).duplicate()
		if is_cursor:
			style.border_color = PLAYER_COLORS[_picking]
			style.shadow_color = Color(PLAYER_COLORS[_picking], 0.55)
		elif is_p1:
			style.border_color = PLAYER_COLORS[0]
			style.shadow_color = Color(PLAYER_COLORS[0], 0.45)
		button.add_theme_stylebox_override("normal", style)
		button.add_theme_stylebox_override("hover", style)
		var badge := _badges[i]
		if is_p1 and is_cursor:
			_set_badge(badge, "P1 · P2 ALT", PLAYER_COLORS[1])
		elif is_p1:
			_set_badge(badge, "P1", PLAYER_COLORS[0])
		elif is_cursor:
			_set_badge(badge, "P1" if _picking == 0 else "P2", PLAYER_COLORS[_picking])
		else:
			badge.visible = false
	if _cursor == _random_index or _cursor >= GameState.roster.size():
		_show_random_details()
	else:
		_show_details(GameState.roster[_cursor])


func _build_preview_stage() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.5, 0.55, 0.7)
	env.ambient_light_energy = 0.45
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.glow_enabled = true
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	viewport.add_child(world_env)

	var key := SpotLight3D.new()
	key.light_energy = 18.0
	key.spot_range = 10.0
	key.spot_angle = 30.0
	key.shadow_enabled = true
	viewport.add_child(key)
	key.look_at_from_position(Vector3(1.2, 4.5, -2.5), Vector3(0, 0.9, 0))
	var rim := DirectionalLight3D.new()
	rim.light_energy = 1.8
	rim.light_color = Color(0.5, 0.65, 1.0)
	viewport.add_child(rim)
	rim.look_at_from_position(Vector3(-1.0, 2.0, 2.0), Vector3(0, 1.0, 0))

	var floor_mesh := CylinderMesh.new()
	floor_mesh.top_radius = 1.1
	floor_mesh.bottom_radius = 1.1
	floor_mesh.height = 0.06
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color(0.1, 0.1, 0.13)
	floor_mat.metallic = 0.5
	floor_mat.roughness = 0.3
	floor_mesh.material = floor_mat
	var floor_disc := MeshInstance3D.new()
	floor_disc.mesh = floor_mesh
	floor_disc.position.y = -0.03
	viewport.add_child(floor_disc)

	_turntable = Node3D.new()
	viewport.add_child(_turntable)
	_effects = Node3D.new()
	viewport.add_child(_effects)

	var camera := Camera3D.new()
	camera.fov = 32.0
	viewport.add_child(camera)
	camera.look_at_from_position(Vector3(0, 1.25, -4.8), Vector3(0, 0.95, 0))
	camera.current = true


func _make_portrait_button(character: CharacterData) -> Button:
	var button := Button.new()
	# Portraits shrink so the whole roster fits the column (240 px for three fighters);
	# past five fighters they go two to a row.
	var count := _tile_count()
	var cols := _columns()
	var rows := ceili(float(count) / cols)
	var gap := 12.0 if rows >= 6 else 18.0
	var side := clampf((780.0 - gap * (rows - 1)) / rows, 110.0, 170.0 if cols >= 3 else 240.0)
	button.custom_minimum_size = Vector2(side, side)
	button.clip_contents = true
	# The portrait fills the tile inside the border, with the name over its lower edge. (As
	# the button's icon it shared the width with the name, so a longer name shrank the face
	# and pushed it into a corner.)
	var portrait := TextureRect.new()
	portrait.texture = character.portrait
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, PORTRAIT_INSET)
	button.add_child(portrait)
	var shade := Gradient.new()
	# Set whole: a new Gradient already ends in white, which add_point would keep.
	shade.offsets = PackedFloat32Array([0.0, 0.4, 1.0])
	shade.colors = PackedColorArray([Color(0, 0, 0, 0), Color(0, 0, 0, 0.72), Color(0, 0, 0, 0.92)])
	var shade_texture := GradientTexture2D.new()
	shade_texture.gradient = shade
	shade_texture.fill_from = Vector2(0, 0)
	shade_texture.fill_to = Vector2(0, 1)
	var band := TextureRect.new()
	band.texture = shade_texture
	band.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	band.stretch_mode = TextureRect.STRETCH_SCALE
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE, Control.PRESET_MODE_MINSIZE, PORTRAIT_INSET)
	band.offset_top = -maxi(34, int(side * 0.5)) # tall enough to cover a shirt print behind the name
	button.add_child(band)
	var label := Label.new()
	label.text = character.display_name
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# One size for every tile: the longest name sets it, so the names match even when one
	# ("Mark Zuckerbot") has to shrink to fit.
	var font_sz := clampi(int(side * 0.17), 16, 26)
	var font := label.get_theme_default_font()
	# Measure against the space left after the 8 px outline on both sides: without it the
	# longest name ("Geoff Hintoff") fitted on paper but got cut to "Geoff Hinto...".
	var max_width := side - PORTRAIT_INSET * 2 - 6 - 2 * 8
	for character_data: CharacterData in GameState.roster:
		while font_sz > 12 and font.get_string_size(character_data.display_name, HORIZONTAL_ALIGNMENT_LEFT, -1, font_sz).x > max_width:
			font_sz -= 1
	label.add_theme_font_size_override("font_size", font_sz)
	label.add_theme_constant_override("outline_size", 8)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE, Control.PRESET_MODE_MINSIZE, PORTRAIT_INSET)
	label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	button.add_child(label)

	var normal := StyleBoxFlat.new()
	normal.bg_color = character.placeholder_color.darkened(0.7)
	normal.set_corner_radius_all(10)
	normal.set_border_width_all(3)
	normal.border_color = character.placeholder_color.darkened(0.3)
	var focused := UiStyle.tile_focus(normal)
	focused.bg_color = character.placeholder_color.darkened(0.4)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", focused)
	button.add_theme_stylebox_override("pressed", focused)
	button.add_theme_stylebox_override("focus", focused)
	_styles.append([normal, focused])

	button.pivot_offset = Vector2(side * 0.5, side * 0.5)
	button.focus_entered.connect(func() -> void:
		_show_details(character)
		if button.has_meta(&"scale_tween"):
			var prev = button.get_meta(&"scale_tween")
			if is_instance_valid(prev) and prev.is_running():
				prev.kill()
		var tw := button.create_tween()
		button.set_meta(&"scale_tween", tw)
		tw.tween_property(button, "scale", Vector2(1.04, 1.04), 0.1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT))
	button.focus_exited.connect(func() -> void:
		if button.has_meta(&"scale_tween"):
			var prev = button.get_meta(&"scale_tween")
			if is_instance_valid(prev) and prev.is_running():
				prev.kill()
		var tw := button.create_tween()
		button.set_meta(&"scale_tween", tw)
		tw.tween_property(button, "scale", Vector2.ONE, 0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN))
	button.mouse_entered.connect(func() -> void:
		if not _versus:
			button.grab_focus())
	button.pressed.connect(func() -> void:
		if _versus:
			_confirm_versus(GameState.roster.find(character))
		else:
			_select(character))
	_add_tile_badge(button, side)
	return button


## The "?" tile at the end of the grid. Same tile style as a portrait, with a big "?" and
## the label "Random"; confirming it picks a random roster fighter (UI RNG, not the sim).
func _make_random_button() -> Button:
	var button := Button.new()
	var count := _tile_count()
	var cols := _columns()
	var rows := ceili(float(count) / cols)
	var gap := 12.0 if rows >= 6 else 18.0
	var side := clampf((780.0 - gap * (rows - 1)) / rows, 110.0, 170.0 if cols >= 3 else 240.0)
	button.custom_minimum_size = Vector2(side, side)
	button.clip_contents = true
	var mark := Label.new()
	mark.text = "?"
	mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mark.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	mark.add_theme_font_size_override("font_size", clampi(int(side * 0.5), 48, 110))
	mark.add_theme_color_override("font_color", Color(1.0, 0.82, 0.3))
	mark.add_theme_constant_override("outline_size", 10)
	mark.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mark.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, PORTRAIT_INSET)
	button.add_child(mark)
	var label := Label.new()
	label.text = RANDOM_LABEL
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var font_sz := clampi(int(side * 0.17), 16, 26)
	label.add_theme_font_size_override("font_size", font_sz)
	label.add_theme_constant_override("outline_size", 8)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE, Control.PRESET_MODE_MINSIZE, PORTRAIT_INSET)
	label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	button.add_child(label)

	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.12, 0.12, 0.16)
	normal.set_corner_radius_all(10)
	normal.set_border_width_all(3)
	normal.border_color = Color(0.3, 0.3, 0.38)
	var focused := UiStyle.tile_focus(normal)
	focused.bg_color = Color(0.16, 0.16, 0.22)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", focused)
	button.add_theme_stylebox_override("pressed", focused)
	button.add_theme_stylebox_override("focus", focused)
	_styles.append([normal, focused])

	button.pivot_offset = Vector2(side * 0.5, side * 0.5)
	button.focus_entered.connect(func() -> void:
		_show_random_details()
		if button.has_meta(&"scale_tween"):
			var prev = button.get_meta(&"scale_tween")
			if is_instance_valid(prev) and prev.is_running():
				prev.kill()
		var tw := button.create_tween()
		button.set_meta(&"scale_tween", tw)
		tw.tween_property(button, "scale", Vector2(1.04, 1.04), 0.1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT))
	button.focus_exited.connect(func() -> void:
		if button.has_meta(&"scale_tween"):
			var prev = button.get_meta(&"scale_tween")
			if is_instance_valid(prev) and prev.is_running():
				prev.kill()
		var tw := button.create_tween()
		button.set_meta(&"scale_tween", tw)
		tw.tween_property(button, "scale", Vector2.ONE, 0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN))
	button.mouse_entered.connect(func() -> void:
		if not _versus:
			button.grab_focus())
	button.pressed.connect(func() -> void:
		if _versus:
			_confirm_versus(_random_index)
		else:
			_select_random())
	_add_tile_badge(button, side)
	return button


## Adds a top-left player marker badge (P1 / P2 / P1 · P2 ALT) over a roster tile.
func _add_tile_badge(button: Button, side: float) -> void:
	var badge := Label.new()
	badge.visible = false
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_theme_font_size_override("font_size", clampi(int(side * 0.12), 16, 20))
	badge.add_theme_color_override("font_color", Color.WHITE)
	badge.add_theme_constant_override("outline_size", 5)
	badge.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	var bg := StyleBoxFlat.new()
	bg.set_corner_radius_all(6)
	bg.content_margin_left = 7
	bg.content_margin_right = 7
	bg.content_margin_top = 2
	bg.content_margin_bottom = 2
	badge.add_theme_stylebox_override("normal", bg)
	badge.position = Vector2(PORTRAIT_INSET + 4, PORTRAIT_INSET + 4)
	button.add_child(badge)
	_badges.append(badge)


func _set_badge(badge: Label, text: String, color: Color) -> void:
	badge.text = text
	var bg := (badge.get_theme_stylebox("normal") as StyleBoxFlat).duplicate() as StyleBoxFlat
	bg.bg_color = Color(color.darkened(0.25), 0.92)
	badge.add_theme_stylebox_override("normal", bg)
	badge.visible = true


func _refresh_training_badges() -> void:
	var p1_idx := GameState.roster.find(GameState.player_character) if _picking_dummy else -1
	for i in _badges.size():
		if i == p1_idx:
			_set_badge(_badges[i], "P1", PLAYER_COLORS[0])
		else:
			_badges[i].visible = false


## A random roster fighter for the "?" tile. Bosses (AGI, archetype "Boss") are left out
## when any other fighter is available, so Random never lands on the locked final boss.
func _random_roster_fighter() -> CharacterData:
	var pool: Array = GameState.roster.filter(func(c: CharacterData) -> bool: return c.archetype != "Boss")
	if pool.is_empty():
		pool = GameState.roster
	return (pool as Array).pick_random()


func _select_random() -> void:
	var picked := _random_roster_fighter()
	if picked == null:
		return
	Audio.sfx(&"ui_accept", -4.0)
	_select(picked)


## Info panel for the "?" tile: no fighter shown, just "???" and a hint.
func _show_random_details() -> void:
	_hide_focused_model()
	_focused = null
	_showcase = null
	name_label.text = "???"
	archetype_label.text = "RANDOM"
	description_label.text = "A mystery fighter. Confirm to pick one of the roster at random."
	power_bar.value = 0.0
	speed_bar.value = 0.0
	health_bar.value = 0.0
	signature_label.text = ""
	_clear_controls_grid()


func _hide_focused_model() -> void:
	if _focused_model:
		_focused_model.visible = false
		_focused_model = null


func _is_mirror_preview(character: CharacterData) -> bool:
	if character == null:
		return false
	if _versus:
		return _picking == 1 and _p1_pick >= 0 and _p1_pick < GameState.roster.size() and GameState.roster[_p1_pick] == character
	if GameState.mode == GameState.Mode.TRAINING:
		return _picking_dummy and GameState.player_character == character
	if GameState.is_online() and not Net.is_host():
		return Net.remote_pick >= 0 and Net.remote_pick < GameState.roster.size() and GameState.roster[Net.remote_pick] == character
	return false


func _preview_model(character: CharacterData, alt: bool) -> FighterModel:
	if not alt:
		return _models[character] as FighterModel
	if not _alt_models.has(character):
		var alt_model := FighterModel.new()
		_turntable.add_child(alt_model)
		alt_model.build(character, true)
		alt_model.visible = false
		_alt_models[character] = alt_model
	return _alt_models[character] as FighterModel


func _show_details(character: CharacterData) -> void:
	_hide_focused_model()
	_focused = character
	var mirror := _is_mirror_preview(character)
	var model := _preview_model(character, mirror)
	_focused_model = model
	model.visible = true
	_showcase = FighterShowcase.new(model, character, _turntable, _effects)

	name_label.text = character.display_name.to_upper()
	archetype_label.text = "%s  ·  %s" % [character.archetype, "P2 ALT COLOUR" if _versus else "ALT COLOUR"] if mirror else character.archetype
	var style: Dictionary = character.lookup(AIController.SHOWDOWN_PERSONALITIES,
		character.lookup(AIController.PERSONALITIES, AIController.DEFAULT_PERSONALITY))
	description_label.text = "%s
As CPU: %s, %s." % [character.description, style.name, style.blurb]
	power_bar.value = character.power_rating
	speed_bar.value = character.speed_rating
	health_bar.value = character.max_health / HEALTH_SCALE
	var lines := PackedStringArray()
	_clear_controls_grid()
	# Plain buttons only: what to press and what it does (P1's keys).
	for row: Array in EasySpecials.simple_rows(character, FightHud._p1_key_names()):
		if row[2] != "" or row[0] in ["Punch", "Kick"]:
			lines.append(("%s   %s   %s" % row).strip_edges(false, true))
			_add_control_row(row)
	signature_label.text = "\n".join(lines)


func _clear_controls_grid() -> void:
	if _controls_grid == null:
		return
	for child in _controls_grid.get_children():
		_controls_grid.remove_child(child)
		child.queue_free()


func _add_control_row(row: Array) -> void:
	if _controls_grid == null:
		return
	for col in 3:
		var cell := Label.new()
		cell.text = str(row[col])
		cell.add_theme_font_size_override("font_size", 20)
		if col == 0:
			cell.add_theme_color_override("font_color", UiStyle.ACCENT)
		elif col == 1:
			cell.add_theme_color_override("font_color", Color(0.86, 0.9, 0.96))
		else:
			cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			cell.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_controls_grid.add_child(cell)


## Online: the connection's security code, top right. Both players should see the same
## number; if they don't, someone is intercepting the connection.
func _add_security_badge() -> void:
	var badge := Label.new()
	badge.text = "SECURITY CODE  %s\nShould match your opponent's screen" % Net.security_code()
	badge.add_theme_font_size_override("font_size", 20)
	badge.add_theme_color_override("font_color", Color(1.0, 0.82, 0.3))
	badge.add_theme_constant_override("outline_size", 6)
	badge.add_theme_color_override("font_outline_color", Color.BLACK)
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	badge.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	badge.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	badge.offset_top = 18
	badge.offset_right = -24
	add_child(badge)


## Online: titles for where the lobby stands; the host moves on once both have picked.
func _refresh_online() -> void:
	var hint := $Margin/VBox/Hint as Label
	var opponent := Net.opponent_name()
	var their_status := "choosing..." if Net.remote_pick < 0 else "ready"
	hint.text = "Online vs %s  ·  Opponent: %s  ·  Enter / A to select  ·  Esc to %s" % [
		opponent, their_status, "change your pick" if Net.local_pick >= 0 else "leave"]
	if Net.local_pick < 0:
		title_label.text = "SELECT YOUR FIGHTER"
	elif not Net.both_picked():
		title_label.text = "WAITING FOR %s..." % opponent.to_upper()
	elif Net.is_host():
		get_tree().change_scene_to_file(STAGE_SELECT_SCENE)
	else:
		title_label.text = "%s IS CHOOSING THE STAGE..." % opponent.to_upper()
	if _focused and not Net.is_host() and (_focused_model == null or _focused_model._look_alt != _is_mirror_preview(_focused)):
		_show_details(_focused)


func _select(character: CharacterData) -> void:
	if _leaving or character == null:
		return
	if GameState.is_online():
		Audio.sfx(&"ui_accept", -4.0)
		Net.pick(GameState.roster.find(character))
		return
	if GameState.mode == GameState.Mode.TRAINING:
		if not _picking_dummy:
			GameState.player_character = character
			_picking_dummy = true
			title_label.text = "SELECT TRAINING DUMMY"
			_refresh_training_badges()
			if _focused:
				_show_details(_focused)
			return
		_leaving = true
		GameState.p2_character = character
		get_tree().change_scene_to_file(STAGE_SELECT_SCENE)
		return
	if GameState.mode == GameState.Mode.ARCADE:
		_leaving = true
		GameState.start_arcade(character)
		get_tree().change_scene_to_file(VS_SCENE)
		return
	if GameState.mode == GameState.Mode.STORY:
		_leaving = true
		GameState.start_story(character)
		get_tree().change_scene_to_file(STORY_SCENE)
		return
	_leaving = true
	GameState.player_character = character
	GameState.p2_character = GameState.pick_random_cpu()
	if GameState.mode == GameState.Mode.QUICK: # 1v1 quick match: random stage, straight in
		GameState.stage_path = (GameState.stages.pick_random() as Dictionary).path
		get_tree().change_scene_to_file(VS_SCENE)
		return
	get_tree().change_scene_to_file(STAGE_SELECT_SCENE)
