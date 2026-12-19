extends Node
## Player options, persisted to user://settings.cfg and applied on load and change.

## The player's options file. A var, not a const, so the headless test suite can point
## it at a scratch file (user://settings_test.cfg) and never touch the real one.
var PATH := "user://settings.cfg"

var music_volume := 0.7
var sfx_volume := 0.9
var voice_volume := 1.0
## Stage background sound and crowd reactions (0 turns them off).
var ambience_volume := 1.0
var camera_mode: ActionCamera.Mode = ActionCamera.Mode.FULL
var ai_difficulty: AIController.Difficulty = AIController.Difficulty.EASY
## Pre-fight intros (FightIntro) before round 1 of an offline match.
var fight_intros := true
## The first-launch "How to play" card has been shown (it is never forced again).
var seen_how_to_play := false
## Display: a window, a borderless window covering the screen, or exclusive fullscreen
## (Windows can hand the screen to the game: slightly lower latency, slower Alt-Tab).
## Fullscreen always runs at the desktop resolution; Godot never changes display modes.
enum DisplayMode { WINDOWED, BORDERLESS, EXCLUSIVE }
const DISPLAY_NAMES := ["Windowed", "Borderless Fullscreen", "Exclusive Fullscreen"]
var display_mode: DisplayMode = DisplayMode.WINDOWED
## Window size when windowed (sizes that don't fit the screen are skipped in Options).
const WINDOW_SIZES: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(2560, 1440), Vector2i(3840, 2160)]
var window_size := 0
## 3D resolution: the fight is drawn at most this many lines tall and scaled up to the
## window; menus, HUD and text stay at full sharpness. 0 = the window's own resolution.
## A high-DPI screen at 3024×1898 draws about three times the pixels of 1080p.
const RESOLUTIONS: Array[int] = [720, 900, 1080, 1440, 2160, 0]
const RESOLUTION_NAMES := ["720p", "900p", "1080p", "1440p", "2160p", "Native"]
var resolution := 2
## Graphics preset (measured on an integrated GPU, 1280×720: render scale, MSAA and glow
## are the big costs; volumetric fog and reflection probes cost about nothing, and FSR
## upscaling cost more than it saved, so scaling is bilinear).
## High: everything. Medium: 85% of the resolution, 2× MSAA, half the ambient particles,
## one shadowed light. Low: 75% of the resolution, FXAA instead of MSAA, no glow, fog,
## probes, ambient particles or extra shadows. Purely visual: the simulation never reads it.
enum Graphics { LOW, MEDIUM, HIGH }
const GRAPHICS_NAMES := ["Low", "Medium", "High"]
var graphics: Graphics = Graphics.HIGH
## Laptop-friendly: on first launch the preset follows the GPU (integrated: Medium), and
## while this is on a fight that runs below AUTO_MIN_FPS steps the preset down one level.
## Choosing a preset in Options turns it off.
var auto_graphics := true
const AUTO_MIN_FPS := 42.0
const AUTO_SAMPLE_SECONDS := 5.0
const AUTO_WARMUP_SECONDS := 2.5
var _fps_time := 0.0
var _fps_frames := 0
var _fight_time := 0.0
## Give gamepad 1 to Player 2 (useful with a single pad in Versus).
var swap_pads := false
## Online: the name shown to opponents, and the last address joined.
var player_name := ""
var last_join_address := ""
## Internet lobby: the server's address (ws:// or wss://), whether to always play through
## its relay (the opponent never sees your IP address), and this installation's random id
## (the server uses it for bans and "same player again" hints, never shown to others).
var server_url := ""
var relay_only := false
var client_id := ""


func _ready() -> void:
	load_settings()
	apply()
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().root.size_changed.connect(func() -> void: apply_graphics(get_tree().root)) # the scale follows the window


## The last display mode and window size applied, so apply() (called on every option
## change) only touches the window when they change and never undoes a manual resize.
var _applied_display := Vector2i(-1, -1)


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		InputSetup.bindings = InputSetup.default_bindings()
		if OS.has_feature("web"):
			resolution = 0 # 720p: WebGL on a laptop needs the headroom
		graphics = _graphics_for_gpu() # first launch: pick by GPU and save, so it is never picked again
		save_settings()
		return
	music_volume = cfg.get_value("audio", "music", music_volume)
	sfx_volume = cfg.get_value("audio", "sfx", sfx_volume)
	voice_volume = cfg.get_value("audio", "voice", voice_volume)
	ambience_volume = cfg.get_value("audio", "ambience", ambience_volume)
	camera_mode = cfg.get_value("game", "camera_mode", camera_mode)
	ai_difficulty = cfg.get_value("game", "ai_difficulty", ai_difficulty)
	fight_intros = cfg.get_value("game", "fight_intros", fight_intros)
	seen_how_to_play = cfg.get_value("game", "seen_how_to_play", seen_how_to_play)
	# Settings from before the display choice had only a fullscreen switch.
	var legacy_mode := DisplayMode.BORDERLESS if cfg.get_value("video", "fullscreen", false) else DisplayMode.WINDOWED
	display_mode = clampi(cfg.get_value("video", "display_mode", legacy_mode), DisplayMode.WINDOWED, DisplayMode.EXCLUSIVE) as DisplayMode
	window_size = clampi(cfg.get_value("video", "window_size", window_size), 0, WINDOW_SIZES.size() - 1)
	resolution = clampi(cfg.get_value("video", "resolution", resolution), 0, RESOLUTIONS.size() - 1)
	graphics = clampi(cfg.get_value("video", "graphics", _graphics_for_gpu()), Graphics.LOW, Graphics.HIGH) as Graphics
	auto_graphics = cfg.get_value("video", "auto_graphics", auto_graphics)
	swap_pads = cfg.get_value("input", "swap_pads", swap_pads)
	player_name = cfg.get_value("online", "player_name", player_name)
	last_join_address = cfg.get_value("online", "last_join_address", last_join_address)
	server_url = cfg.get_value("online", "server_url", server_url)
	relay_only = cfg.get_value("online", "relay_only", relay_only)
	client_id = cfg.get_value("online", "client_id", client_id)
	InputSetup.load_bindings(cfg)


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("audio", "music", music_volume)
	cfg.set_value("audio", "sfx", sfx_volume)
	cfg.set_value("audio", "voice", voice_volume)
	cfg.set_value("audio", "ambience", ambience_volume)
	cfg.set_value("game", "camera_mode", camera_mode)
	cfg.set_value("game", "ai_difficulty", ai_difficulty)
	cfg.set_value("game", "fight_intros", fight_intros)
	cfg.set_value("game", "seen_how_to_play", seen_how_to_play)
	cfg.set_value("video", "display_mode", display_mode)
	cfg.set_value("video", "window_size", window_size)
	cfg.set_value("video", "resolution", resolution)
	cfg.set_value("video", "graphics", graphics)
	cfg.set_value("video", "auto_graphics", auto_graphics)
	cfg.set_value("input", "swap_pads", swap_pads)
	cfg.set_value("online", "player_name", player_name)
	cfg.set_value("online", "last_join_address", last_join_address)
	cfg.set_value("online", "server_url", server_url)
	cfg.set_value("online", "relay_only", relay_only)
	cfg.set_value("online", "client_id", client_id)
	InputSetup.save_bindings(cfg)
	cfg.save(PATH)


## The online name: the saved one, else the computer's user name.
func online_name() -> String:
	if player_name.strip_edges() != "":
		return player_name.strip_edges().left(24)
	var user := OS.get_environment("USERNAME") if OS.has_environment("USERNAME") else OS.get_environment("USER")
	return user.left(24) if user != "" else "Player"


## This installation's lobby id (a random UUID, made and saved on first use).
func get_client_id() -> String:
	if client_id == "":
		client_id = new_uuid()
		save_settings()
	return client_id


## A random (version 4) UUID.
static func new_uuid() -> String:
	var b := Crypto.new().generate_random_bytes(16)
	b[6] = (b[6] & 0x0F) | 0x40
	b[8] = (b[8] & 0x3F) | 0x80
	var h := b.hex_encode()
	return "%s-%s-%s-%s-%s" % [h.substr(0, 8), h.substr(8, 4), h.substr(12, 4), h.substr(16, 4), h.substr(20, 12)]


func apply() -> void:
	Audio.set_bus_volume("Music", music_volume)
	Audio.set_bus_volume("SFX", sfx_volume)
	Audio.set_bus_volume("Voice", voice_volume)
	Audio.set_bus_volume("Ambience", ambience_volume)
	InputSetup.apply(swap_pads)
	apply_display()
	apply_graphics(get_tree().root)


func apply_display() -> void:
	if DisplayServer.get_name() == "headless" or _applied_display == Vector2i(display_mode, window_size):
		return
	_applied_display = Vector2i(display_mode, window_size)
	var mode: DisplayServer.WindowMode = [DisplayServer.WINDOW_MODE_WINDOWED, DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN][display_mode]
	DisplayServer.window_set_mode(mode)
	if display_mode == DisplayMode.WINDOWED:
		var size := fitting_window_size(window_size)
		var screen := DisplayServer.window_get_current_screen()
		var area := DisplayServer.screen_get_usable_rect(screen)
		DisplayServer.window_set_size(size)
		DisplayServer.window_set_position(area.position + (area.size - size) / 2)


## The chosen window size, or the largest one that fits the screen's usable area.
func fitting_window_size(index: int) -> Vector2i:
	var area := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen()).size
	for i in range(index, -1, -1):
		if WINDOW_SIZES[i].x <= area.x and WINDOW_SIZES[i].y <= area.y:
			return WINDOW_SIZES[i]
	return WINDOW_SIZES[0]


## The 3D render scale for a viewport this tall: the resolution cap times the preset's.
func render_scale(height: int) -> float:
	var cap := 1.0
	if RESOLUTIONS[resolution] > 0 and height > RESOLUTIONS[resolution]:
		cap = float(RESOLUTIONS[resolution]) / height
	return maxf(cap * [0.75, 0.85, 1.0][graphics], 0.25)


## First-launch preset: High on a dedicated GPU, Medium on integrated (laptop) graphics,
## Low on a software or unknown renderer.
func _graphics_for_gpu() -> Graphics:
	if DisplayServer.get_name() == "headless":
		return Graphics.HIGH
	if OS.has_feature("web"):
		return Graphics.LOW # browsers hide the GPU's type
	return graphics_for_adapter(RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_type())


## The preset for a GPU (pure, so it is testable): software renderers Low, integrated
## and shared-memory GPUs Medium, dedicated GPUs High. The adapter type wins; the name
## decides when the driver reports "other".
static func graphics_for_adapter(adapter_name: String, adapter_type: int) -> Graphics:
	var n := adapter_name.to_lower()
	for soft in ["llvmpipe", "swiftshader", "softpipe", "software", "basic render", "warp"]:
		if n.contains(soft):
			return Graphics.LOW
	match adapter_type:
		RenderingDevice.DEVICE_TYPE_CPU:
			return Graphics.LOW
		RenderingDevice.DEVICE_TYPE_DISCRETE_GPU:
			return Graphics.HIGH
		RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU, RenderingDevice.DEVICE_TYPE_VIRTUAL_GPU:
			return Graphics.MEDIUM
	# Unknown type: go by the name.
	for igpu in ["uhd", "iris", "intel(r) hd", "radeon(tm) graphics", "radeon graphics", "vega", "adreno", "mali"]:
		if n.contains(igpu):
			return Graphics.MEDIUM
	for dgpu in ["geforce", "rtx", "gtx", "quadro", "radeon rx", "radeon pro", "arc a"]:
		if n.contains(dgpu):
			return Graphics.HIGH
	return Graphics.MEDIUM


## Watches the frame rate during fights (auto_graphics): a fight that stays under
## AUTO_MIN_FPS steps the preset down one level, live, and remembers it.
func _process(delta: float) -> void:
	if not auto_graphics or graphics == Graphics.LOW or get_tree().paused or DisplayServer.get_name() == "headless":
		return
	var scene := get_tree().current_scene
	if scene == null or scene.scene_file_path != "res://scenes/fight.tscn":
		_fight_time = 0.0
		_fps_time = 0.0
		_fps_frames = 0
		return
	_fight_time += delta
	if _fight_time < AUTO_WARMUP_SECONDS: # loading hitches don't count
		return
	_fps_time += delta
	_fps_frames += 1
	if _fps_time < AUTO_SAMPLE_SECONDS:
		return
	var fps := _fps_frames / _fps_time
	_fps_time = 0.0
	_fps_frames = 0
	if fps >= AUTO_MIN_FPS:
		return
	graphics = (graphics - 1) as Graphics
	print("Graphics: %.0f fps, stepping down to %s" % [fps, GRAPHICS_NAMES[graphics]])
	apply_graphics(get_tree().root)
	var stage = scene.get("stage")
	if stage is Node:
		apply_graphics_to_stage(stage)
	save_settings()


## The preset's viewport side: anti-aliasing and render scale (resolution × preset).
func apply_graphics(viewport: Viewport) -> void:
	viewport.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][graphics]
	if RenderingServer.get_current_rendering_method() != "gl_compatibility": # it has no FXAA
		viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if graphics == Graphics.LOW else Viewport.SCREEN_SPACE_AA_DISABLED
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	var pixels: Vector2i = (viewport as Window).size if viewport is Window else (viewport as SubViewport).size # real pixels, not the stretched design size
	viewport.scaling_3d_scale = render_scale(pixels.y)


## The preset's stage side, called by every Stage when it enters the tree. The
## environment is copied first: it's shared with the cached scene, and a later stage
## loaded at a higher setting must get the original back.
func apply_graphics_to_stage(stage: Node) -> void:
	if graphics == Graphics.HIGH:
		return
	var low := graphics == Graphics.LOW
	for node in stage.find_children("*", "WorldEnvironment", true, false):
		var world := node as WorldEnvironment
		if world.environment and low:
			world.environment = world.environment.duplicate()
			world.environment.volumetric_fog_enabled = false
			world.environment.glow_enabled = false
	if low and WebSkin.wanted():
		# The Compatibility renderer has no bounced light or reflections: lift the shadows.
		for node in stage.find_children("*", "WorldEnvironment", true, false):
			var lit := (node as WorldEnvironment).environment
			if lit:
				lit.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
				lit.ambient_light_color = Color(0.82, 0.87, 1.0)
				lit.ambient_light_energy = 0.55
	# Screen-space reflections cost about 4 to 8 ms of GPU time on integrated graphics (a
	# fixed per-pixel cost, not the step count); the reflection probe still gives the floor
	# its reflections, only the live fighter mirror image is lost. High keeps them.
	for node in stage.find_children("*", "WorldEnvironment", true, false):
		var wenv := node as WorldEnvironment
		if wenv.environment and wenv.environment.ssr_enabled:
			wenv.environment = wenv.environment.duplicate()
			wenv.environment.ssr_enabled = false
	# Browsers: every shadowed light draws the scene again and adds shaders that take
	# seconds to compile, so the web build has none.
	var web := OS.has_feature("web")
	var first_shadow := true # the key light (each builder adds it first) keeps its shadow
	for node in stage.find_children("*", "Light3D", true, false):
		var light := node as Light3D
		if light.shadow_enabled:
			if first_shadow and not web:
				first_shadow = false
			else:
				light.shadow_enabled = false
		# Each cascade of a sun / moon shadow redraws the whole scene (about 2/3 of Server
		# Farm's draw calls with 4 splits): one map over the fight area looks the same.
		if light is DirectionalLight3D and light.shadow_enabled:
			var sun := light as DirectionalLight3D
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
			sun.directional_shadow_max_distance = minf(sun.directional_shadow_max_distance, 11.0)
	for node in stage.find_children("*", "GPUParticles3D", true, false):
		var particles := node as GPUParticles3D
		if low:
			particles.emitting = false
			particles.visible = false
		else:
			particles.amount_ratio = 0.5
	if low:
		for node in stage.find_children("*", "ReflectionProbe", true, false):
			(node as ReflectionProbe).visible = false
