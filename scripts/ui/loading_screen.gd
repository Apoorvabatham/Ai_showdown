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
	"Hold Back to block. Hold Down-Back to block low attacks; stand to block overhead hits.",
	"Power button (O): your signature move, no warm-up required.",
	"Add Forward, Back or Down to Power (O / LB) for more Power moves.",
	"Fill the SUPER meter, then press Super (P / RT) for a screen-changing Super move.",
	"The SUPER meter fills when you hit AND when you get hit, so even a rough round charges Super (P / RT).",
	"Light Punch + Light Kick up close throws. Press it again as you're grabbed to break free.",
	"Sidestep (L / RB) to dodge fireballs and step around attacks.",
	"Donald's Trade War containers tumble along the floor: jump them or sidestep.",
	"Jensen's GPU Rain falls from above: keep moving, don't just block.",
	"Sundar's Search Result bars come from every side; a sidestep beats most of them.",
	"AGI changes at 60% and 25% health: in its last phase it copies your favourite Power move.",
	"Supers that connect cut to a scene: if they miss or get blocked, they're just a big hit.",
	"Sundar's Super is called 404 Not Found. It still hits.",
	"Donald's Build the Wall is a barrier. It is exactly as subtle as it sounds.",
	"Every fighter's Power (O / LB) is a different signature move — same button, entirely different bad news.",
	"Super (P / RT) only fires on a full bar, so at 99% it's just a very confident button press.",
	"The SUPER meter carries over between rounds, so a full bar at the bell is a head start, not a souvenir.",
	"Dario's Rulebook Shield and Xi's Censorship both bounce fireballs straight back at the sender.",
	"Knock someone out in the Mensa and the students start a food fight.",
	"No combos to memorise: land punches and kicks, then finish with a Power move or a Super.",
	"Heavy Punch and Heavy Kick are slower but hit harder than their light versions.",
	"Crouch-block low attacks; stand-block overhead hits like Search Result and Executive Order.",
	"You can remap every key and gamepad button under Options, then Controls.",
	"The pause menu lists every move for your fighter, inputs included.",
	"Every fighter has up to four Power moves—try neutral, Forward, Back and Down with Power (O / LB).",
	"A blocked or missed Super is just a normal hit, so don't burn a full bar on nothing.",
	"If the round timer runs out, the fighter with more health left wins it.",
	"Standard matches are best of three rounds; Quick Match is a single round.",
	"Sidestep (L / RB) dodges most projectiles, but leaves you open if your rival expects it.",
	"Jump over low ground shockwaves instead of trying to block them.",
	"Special grabs like You're Fired beat blocking: jump or sidestep away.",
	"Grabbed? Press throw right back, quickly, to break it.",
	"One gamepad in Versus? Options has a switch: Gamepad 1 is Player 2.",
	"Ram Altman's Add More Compute stance is just buying a bigger GPU mid-fight.",
	"The tesla man's Rocket Dash goes up. The landing, as ever, is the tricky part.",
	"Dario Amoday's Refusal Stance refuses your attacks on principle.",
\t"Light Punch is fastest; Light Kick reaches farthest - know your range",
\t"Power (O/LB) skips warm-up: press and hit instantly",
\t"Super (P/RT) needs full meter - don't waste on empty bar",
\t"Hit landing fills Super meter - every connection charges",
\t"Crouch blocks low, stand blocks overhead - positioning wins rounds",
\t"Heavy Kick wallsplats - keeps opponent grounded and vulnerable",
\t"Power neutral is fighter-specific - same button, different effect",
\t"Super screen flash on connect - visual punch, meter still burns",
\t"Meter carries over between rounds - full bar at bell is head start",
\t"Light Punch + Light Kick up close = throw tech for escape",",
	"Mark Zuckerbot's Metaverse Trap is a VR world nobody asked to visit.",
	"Jensen Wong's The More You Buy is a rush with no buyer's remorse.",
	"Yann LeCant's World Model Quake predicts the floor moving before it does.",
	"Geoff Hintoff's armour turns your light punches into a polite suggestion.",
	"Sundar Pickai's Ten Blue Links are all sponsored, all on page one.",
	"Donald Tarrif's Build the Wall stops fireballs, not the round timer.",
	"Xi Winping's Great Firewall pushes you to the corner, then charges rent.",
	"AGI's last phase copies your favourite Power move. Pick a good one.",
	"In the Server Farm the racks blink along with every big hit.",
	"A knockout in the Mensa starts a food fight—don't expect a refund on your tray.",
	"The Senate Hearing Room calls Order! Order! whenever someone gets decked.",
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

	GameState.ensure_selections()
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 22)
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 90
	root.offset_right = -90
	root.offset_top = 50
	root.offset_bottom = -40
	add_child(root)

	# The VS card: fighter, big VS, fighter. The portraits sit on tinted panels so the
	# dark ones (AGI) still read.
	var card := HBoxContainer.new()
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.add_theme_constant_override("separation", 30)
	root.add_child(card)
	card.add_child(_fighter_card(GameState.player_character, Color(0.14, 0.34, 0.62)))
	var vs := _label("VS", 150, GOLD)
	vs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	vs.add_theme_constant_override("outline_size", 16)
	UiStyle.use_display_font([vs])
	card.add_child(vs)
	card.add_child(_fighter_card(GameState.p2_character, Color(0.62, 0.16, 0.2)))

	# Stage: thumbnail and name, with the progress bar beside it.
	var info := HBoxContainer.new()
	info.add_theme_constant_override("separation", 24)
	root.add_child(info)
	var stage_name: String = GameState.stage_name(GameState.stage_path)
	for stage: Dictionary in GameState.stages:
		if stage.path == GameState.stage_path and ResourceLoader.exists(stage.thumb):
			var thumb := TextureRect.new()
			thumb.texture = load(stage.thumb)
			thumb.custom_minimum_size = Vector2(200, 112)
			thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			info.add_child(thumb)
	var stage_box := VBoxContainer.new()
	stage_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage_box.alignment = BoxContainer.ALIGNMENT_CENTER
	stage_box.add_theme_constant_override("separation", 12)
	info.add_child(stage_box)
	if stage_name != "":
		stage_box.add_child(_label("STAGE: " + stage_name.to_upper(), 30, Color(0.85, 0.87, 0.95)))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	stage_box.add_child(row)
	_bar = ProgressBar.new()
	_bar.max_value = 1.0
	_bar.show_percentage = false
	_bar.custom_minimum_size = Vector2(0, 8)
	_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var back := StyleBoxFlat.new()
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

	# Tip on a backing strip, below the portraits.
	var strip := PanelContainer.new()
	var strip_style := StyleBoxFlat.new()
	strip_style.bg_color = Color(0, 0, 0, 0.7)
	strip_style.set_content_margin_all(14)
	strip_style.set_corner_radius_all(6)
	strip.add_theme_stylebox_override("panel", strip_style)
	root.add_child(strip)
	var tip := _label("TIP: " + TIPS.pick_random(), 26, Color(0.9, 0.92, 1.0))
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	strip.add_child(tip)


## One side of the VS card: the portrait on a tinted panel, the name in big type below.
func _fighter_card(character, tint: Color) -> Control:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 10)
	var panel := PanelContainer.new()
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var style := StyleBoxFlat.new()
	style.bg_color = tint
	style.set_border_width_all(4)
	style.border_color = tint.lightened(0.45)
	style.set_corner_radius_all(10)
	panel.add_theme_stylebox_override("panel", style)
	box.add_child(panel)
	var portrait := TextureRect.new()
	portrait.texture = character.portrait
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	panel.add_child(portrait)
	var name_label := _label(character.display_name.to_upper(), 60, Color.WHITE)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UiStyle.use_display_font([name_label])
	box.add_child(name_label)
	return box


func _label(text: String, size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_constant_override("outline_size", 8)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	return label
