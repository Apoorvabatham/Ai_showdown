extends SceneTree
## A/B toggle probe for one stage: for each feature a fresh CPU vs CPU fight is started, the
## feature is switched off and fps plus GPU / CPU frame time are measured. Reloading the
## fight per row keeps every row in the same fight phase. Cosmetic tooling only (windowed,
## needs a GPU; run when the machine is otherwise idle for stable numbers).
##   godot-q.cmd --path . -s res://tools/perf_ab.gd -- stage=server_farm graphics=medium seconds=3 [only=a,b]

var gs
var seconds := 3.0
var preset := 1
var stage_name := "server_farm"
var only: PackedStringArray = []
var shots_dir := "" # shots=<abs dir>: also save a JPG of every row

const ROWS := ["baseline", "fog off", "ssr off", "glow off", "sky->color", "shadows off", "reflprobe off",
	"omni/spot off", "dirlights off", "particles off", "labels off", "hide Retheme", "hide Geometry",
	"hide Lights", "fighters hidden", "baseline"]


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("seconds="):
			seconds = float(arg.get_slice("=", 1))
		if arg.begins_with("graphics="):
			preset = ["low", "medium", "high"].find(arg.get_slice("=", 1).to_lower())
		if arg.begins_with("stage="):
			stage_name = arg.get_slice("=", 1)
		if arg.begins_with("shots="):
			shots_dir = arg.get_slice("=", 1)
		if arg.begins_with("only="):
			only = arg.get_slice("=", 1).split(",")
	await process_frame
	var settings: Node = root.get_node("Settings")
	settings.graphics = clampi(preset, 0, 2)
	settings.auto_graphics = false
	settings.display_mode = settings.DisplayMode.WINDOWED
	settings.window_size = settings.WINDOW_SIZES.find(Vector2i(1280, 720))
	settings.fight_intros = false
	settings.seen_how_to_play = true
	settings.apply_display()
	for i in 10:
		await process_frame
	settings.apply_graphics(root)
	gs = root.get_node("GameState")
	ReplayRecorder.enabled = false
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	for row: String in (Array(only) if only.size() > 0 else ROWS): # only= is an ordered list, repeats allowed
		await _row(row)
	quit()


func _row(label: String) -> void:
	gs.mode = gs.Mode.VS_CPU
	gs.player_character = gs.find_character(&"jensen")
	gs.p2_character = gs.find_character(&"sundar")
	gs.stage_path = "res://scenes/stages/%s.tscn" % stage_name
	change_scene_to_file("res://scenes/fight.tscn")
	for k in 8:
		await process_frame
	var fight = current_scene
	var ai := AIController.new(AIController.Difficulty.HARD, 11)
	ai.attach(fight.fighters[0])
	fight.fighters[0].controller = ai
	fight.start_fight_immediately()
	for k in 90:
		await process_frame
	var stage: Node = _find_stage(fight)
	var we: WorldEnvironment = _first(stage, "WorldEnvironment")
	var env: Environment = we.environment if we else null
	match label:
		"legacy": # undo the MEDIUM shadow / SSR trims, to A/B them against the current baseline
			env.ssr_max_steps = 16
			for l in stage.find_children("*", "DirectionalLight3D", true, false):
				l.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
				l.directional_shadow_max_distance = 30.0
		"ssr rough off": RenderingServer.environment_set_ssr_roughness_quality(RenderingServer.ENV_SSR_ROUGHNESS_QUALITY_DISABLED)
		"spots off": _vis(stage, SpotLight3D)
		"omni off": _vis(stage, OmniLight3D)
		"ssr 4 steps": env.ssr_max_steps = 4
		"fog off": env.volumetric_fog_enabled = false
		"ssr off": env.ssr_enabled = false
		"glow off": env.glow_enabled = false
		"sky->color": env.background_mode = Environment.BG_COLOR
		"shadows off": _shadows(stage)
		"reflprobe off": _vis(stage, ReflectionProbe)
		"omni/spot off":
			_vis(stage, OmniLight3D)
			_vis(stage, SpotLight3D)
		"dirlights off": _vis(stage, DirectionalLight3D)
		"particles off": _vis(stage, GPUParticles3D)
		"labels off": _vis(stage, Label3D)
		"fighters hidden":
			for f in fight.fighters:
				f.visible = false
		_:
			if label.begins_with("hide "):
				var n := stage.get_node_or_null(label.substr(5))
				if n:
					n.visible = false
	for k in 30:
		await process_frame
	if shots_dir != "":
		DirAccess.make_dir_recursive_absolute(shots_dir)
		root.get_texture().get_image().save_jpg("%s/%s.jpg" % [shots_dir, label.replace(" ", "_").replace(">", "")], 0.92)
	var elapsed := 0.0
	var frames := 0
	var draws := 0
	var prims := 0
	var gpu := 0.0
	var cpu := 0.0
	var last := Time.get_ticks_usec()
	var rid := root.get_viewport_rid()
	while elapsed < seconds:
		await process_frame
		var now := Time.get_ticks_usec()
		elapsed += (now - last) / 1e6
		last = now
		frames += 1
		draws += int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
		prims += int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(rid)
		cpu += RenderingServer.viewport_get_measured_render_time_cpu(rid)
	var f := maxi(frames, 1)
	print("AB %-18s %6.1f fps  gpu %5.1f ms  rcpu %5.1f ms  draws %5d  prims %8d" % [
		label, frames / elapsed, gpu / f, cpu / f, draws / f, prims / f])


func _find_stage(n: Node) -> Node:
	for ch in n.get_children():
		if ch.has_method("depth_limit"):
			return ch
	return n


func _first(n: Node, cls: String) -> Node:
	if n.is_class(cls):
		return n
	for ch in n.get_children():
		var r := _first(ch, cls)
		if r:
			return r
	return null


func _vis(n: Node, cls: Variant) -> void:
	if is_instance_of(n, cls):
		n.visible = false
	for ch in n.get_children():
		_vis(ch, cls)


func _shadows(n: Node) -> void:
	if n is Light3D:
		n.shadow_enabled = false
	for ch in n.get_children():
		_shadows(ch)
