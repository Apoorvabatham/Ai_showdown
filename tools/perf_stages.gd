extends SceneTree
## Per-stage performance check: a CPU vs CPU fight on every GameState.STAGES entry for
## ~15 s at HIGH graphics, 1280x720 windowed. Prints average FPS, 1%-low FPS, draw calls,
## primitives and node count per stage, then a summary. Cosmetic tooling only.
##
## Run windowed (needs a GPU renderer, not --headless):
##   godot-q.cmd --path . -s res://tools/perf_stages.gd [-- seconds=15 graphics=high|medium|low]

var gs
var seconds := 15.0
var preset := 2 # Settings.Graphics: 0 LOW, 1 MEDIUM, 2 HIGH (graphics=low|medium|high)


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("seconds="):
			seconds = float(arg.get_slice("=", 1))
		if arg.begins_with("graphics="):
			preset = ["low", "medium", "high"].find(arg.get_slice("=", 1).to_lower())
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

	var rows: Array = []
	var pairs := [[&"jensen", &"sundar"], [&"dario", &"ram"], [&"donald", &"xi"], [&"tesla", &"zuckerbot"]]
	var i := 0
	for stage: Dictionary in gs.STAGES:
		var pair: Array = pairs[i % pairs.size()]
		i += 1
		rows.append(await _measure(stage, pair[0], pair[1]))
	print("")
	print("PERF SUMMARY (stage | avg fps | 1%% low fps | draw calls | primitives | nodes)")
	for r: Dictionary in rows:
		print("%-22s avg %6.1f  low1%% %6.1f  draws %5d  prims %8d  nodes %6d" % [
			r.name, r.avg, r.low, r.draws, r.prims, r.nodes])
	quit()


func _measure(stage: Dictionary, p1: StringName, p2: StringName) -> Dictionary:
	gs.mode = gs.Mode.VS_CPU
	gs.player_character = gs.find_character(p1)
	gs.p2_character = gs.find_character(p2)
	gs.stage_path = stage.path
	change_scene_to_file("res://scenes/fight.tscn")
	for k in 8:
		await process_frame
	var fight = current_scene
	var p1_ai := AIController.new(AIController.Difficulty.HARD, 11)
	p1_ai.attach(fight.fighters[0])
	fight.fighters[0].controller = p1_ai
	fight.start_fight_immediately()
	for k in 120: # warm-up: shader compiles, first-frame hitches
		await process_frame
	var times: Array = []
	var draws := 0
	var prims := 0
	var elapsed := 0.0
	var last := Time.get_ticks_usec()
	var samples := 0
	while elapsed < seconds:
		await process_frame
		var now := Time.get_ticks_usec()
		var dt := (now - last) / 1e6
		last = now
		elapsed += dt
		times.append(dt)
		draws += int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
		prims += int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
		samples += 1
	var nodes := _count(current_scene)
	times.sort()
	var avg_dt := 0.0
	for t: float in times:
		avg_dt += t
	avg_dt /= times.size()
	var worst := maxi(1, int(ceil(times.size() * 0.01)))
	var worst_avg := 0.0
	for k in worst:
		worst_avg += times[times.size() - 1 - k]
	worst_avg /= worst
	var row := {name = stage.name, avg = 1.0 / avg_dt, low = 1.0 / worst_avg,
		draws = draws / maxi(samples, 1), prims = prims / maxi(samples, 1), nodes = nodes}
	print("PERF %s: avg %.1f fps, 1%% low %.1f fps, draws %d, prims %d, nodes %d" % [
		row.name, row.avg, row.low, row.draws, row.prims, row.nodes])
	return row


func _count(n: Node) -> int:
	var c := 1
	for ch in n.get_children():
		c += _count(ch)
	return c
