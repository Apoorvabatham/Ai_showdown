extends Control
## Loading screen shown while a fight loads: the key-art wallpaper, the matchup and
## stage, a progress bar and a gameplay tip. The fight scene and its stage load on a
## background thread (ResourceLoader.load_threaded_request), then the stage is
## instantiated on a worker thread (GameState.preloaded_stage_node), so the fight scene
## only has to add it. Use GameState.go_to_fight().

const FIGHT_SCENE := "res://scenes/fight.tscn"
const WALLPAPER := "res://assets/ui/wallpaper.png"
const GOLD := Color(1.0, 0.82, 0.3)
## Shown at least this long so the screen doesn't just flash.
const MIN_SECONDS := 0.6
const TIPS := [
	"Hold back to block. Hold down-back to block lows; overheads must be blocked standing.",
	"Power button (O): your signature move, no warm-up required.",
	"Add forward, back or down to Power (O / LB) for your other specials.",
	"Fill the SUPER meter, then press Super (P) for a screen-changing super move.",
	"The SUPER meter fills when you hit AND when you get hit, so even a rough round charges Super (P / RT).",
	"Light Punch + Light Kick up close throws. Press it again as you're grabbed to break free.",
	"Sidestep (L / RB) to dodge fireballs and step around attacks.",
	"Donald's Trade War containers tumble along the floor: jump them or sidestep.",
	"Jensen's GPU Rain falls from above: keep moving, don't just block.",
	"Sundar's Search Result bars come from every side; a sidestep beats most of them.",
	"AGI changes at 60% and 25% health: in its last phase it copies your favourite special.",
	"Supers that connect cut to a scene: blocked or whiffed, they're just a big move.",
	"Sundar's super is called 404 Not Found. It still hits.",
	"Donald's Build the Wall is a barrier. It is exactly as subtle as it sounds.",
	"Every fighter's Power (O / LB) is a different signature move — same button, entirely different bad news.",
	"Super (P / RT) only fires on a full bar, so at 99% it's just a very confident button press.",
	"The SUPER meter carries over between rounds, so a full bar at the bell is a head start, not a souvenir.",
	"Blocking is not free: the heavier specials still chip health through your guard.",
	"Catch an opponent during their own attack and it's a counter: 25% more damage and a longer stun.",
	"Super armour absorbs one hit during startup, but a super punches straight through it.",
	"Dario's Rulebook Shield and Xi's Censorship both bounce fireballs back, and two ordinary shots simply cancel each other.",
	"Mira's Huling Hagupit lands eight hits; Ram's Scaling Law is the same move with a better pitch deck.",
	"The ring's ropes bounce you back, while every other stage splats you into a wall for extra damage.",
	"The Senate crowd bangs the gavel for supers and KOs; in Mensa, a KO starts the food fight.",
]

var _paths: Array[String] = []
var _bar: ProgressBar
var _percent: Label
var _shown := 0.0
var _elapsed := 0.0
var _done := false
var _stage_task := -1 # WorkerThreadPool task instantiating the stage
var _stage_node: Node


func _ready() -> void:
	_paths = [FIGHT_SCENE, GameState.stage_path]
	for path in _paths:
		ResourceLoader.load_threaded_request(path)
	_build()


func _process(delta: float) -> void:
	if _done:
		return
	_elapsed += delta
	var total := 0.0
	var all_loaded := true
	if _stage_task >= 0:
		total = _paths.size() # both fetched (load_threaded_get ends a request's status)
	else:
		for path in _paths:
			var progress := []
			var status := ResourceLoader.load_threaded_get_status(path, progress)
			match status:
				ResourceLoader.THREAD_LOAD_LOADED:
					total += 1.0
				ResourceLoader.THREAD_LOAD_IN_PROGRESS:
					total += float(progress[0]) if not progress.is_empty() else 0.0
					all_loaded = false
				_:
					push_error("Loading failed: %s" % path)
					all_loaded = false
		if all_loaded:
			# Kept referenced (the stage stays cached for anything else that loads it), and
			# instantiated on a worker thread.
			var scene := ResourceLoader.load_threaded_get(GameState.stage_path) as PackedScene
			GameState.preloaded_stage = scene
			_stage_task = WorkerThreadPool.add_task(func() -> void: _stage_node = scene.instantiate())
	var instantiated := _stage_task >= 0 and WorkerThreadPool.is_task_completed(_stage_task)
	var target := (total + (1.0 if instantiated else 0.0)) / (_paths.size() + 1)
	_shown = move_toward(_shown, target, delta * 2.5) # smooth, never jumps backwards
	_bar.value = _shown
	_percent.text = "%d%%" % roundi(_shown * 100.0)
	if instantiated and _shown >= 0.999 and _elapsed >= MIN_SECONDS:
		_done = true
		WorkerThreadPool.wait_for_task_completion(_stage_task)
		_stage_task = -1
		GameState.preloaded_stage_node = _stage_node
		_stage_node = null
		var fight := ResourceLoader.load_threaded_get(FIGHT_SCENE) as PackedScene
		get_tree().change_scene_to_packed(fight)


## Leaving before the fight starts (quitting): a pool task never waited for crashes on exit.
func _exit_tree() -> void:
	if _stage_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_stage_task)
	if _stage_node:
		_stage_node.free()


func _build() -> void:
	var background := ColorRect.new()
	background.color = Color(0.03, 0.03, 0.05)
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	var art := TextureRect.new()
	art.texture = load(WALLPAPER)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.set_anchors_preset(Control.PRESET_FULL_RECT)
	art.modulate = Color(0.55, 0.55, 0.6) # the key art sits back; the matchup leads
	add_child(art)
	# Darken the lower part so the text reads.
	var shade := TextureRect.new()
	var gradient := Gradient.new()
	gradient.set_color(0, Color(0, 0, 0, 0.0))
	gradient.set_color(1, Color(0, 0, 0, 0.85))
	var shade_tex := GradientTexture2D.new()
	shade_tex.gradient = gradient
	shade_tex.fill_from = Vector2(0.5, 0.35)
	shade_tex.fill_to = Vector2(0.5, 1.0)
	shade.texture = shade_tex
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(shade)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	column.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	column.grow_vertical = Control.GROW_DIRECTION_BEGIN
	column.offset_left = 120
	column.offset_right = -120
	column.offset_bottom = -70
	add_child(column)
	GameState.ensure_selections()
	var matchup := "%s  VS  %s" % [GameState.player_character.display_name.to_upper(), GameState.p2_character.display_name.to_upper()]
	var stage_name: String = GameState.stage_name(GameState.stage_path)
	var headline := _label(matchup, 58, Color.WHITE)
	UiStyle.use_display_font([headline])
	column.add_child(headline)
	if stage_name != "":
		column.add_child(_label(stage_name.to_upper(), 30, Color(0.85, 0.87, 0.95)))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	column.add_child(row)
	_bar = ProgressBar.new()
	_bar.max_value = 1.0
	_bar.show_percentage = false
	_bar.custom_minimum_size = Vector2(0, 8)
	_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0, 0, 0, 0.6)
	back.bg_color = Color(1, 1, 1, 0.1)
	back.set_corner_radius_all(2)
	var fill := StyleBoxFlat.new()
	fill.bg_color = UiStyle.ACCENT
	fill.set_corner_radius_all(2)
	_bar.add_theme_stylebox_override("background", back)
	_bar.add_theme_stylebox_override("fill", fill)
	row.add_child(_bar)
	_percent = _label("0%", 30, Color.WHITE)
	_percent.custom_minimum_size = Vector2(90, 0)
	row.add_child(_percent)
	var tip := _label("TIP: " + TIPS.pick_random(), 26, Color(0.85, 0.87, 0.95))
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(tip)


func _label(text: String, size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_constant_override("outline_size", 8)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	return label
