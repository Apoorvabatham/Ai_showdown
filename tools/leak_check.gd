extends SceneTree
## Leak check: plays several CPU vs CPU fights in a row headless (through the loading
## screen, like the game) and goes back to the main menu after each, then compares object,
## node, orphan-node and static-memory counts between the fights. The first fights warm the
## caches (stages, fighter looks, shaders); from then on the counts must stay flat.
##
##   godot-q.cmd --headless --path . -s res://tools/leak_check.gd [-- fights=10] [verbose]
##
## Prints one line per fight and "LEAK CHECK: OK" or "LEAK CHECK: FAIL <reason>"; exit code
## 0 when OK. The same stage and fighters are used for every fight so that nothing new is
## loaded after the warm-up.

const FIGHT := "res://scenes/fight.tscn"
const MAIN_MENU := "res://scenes/main_menu.tscn"
const TICKS_PER_FRAME := 240
const MAX_FIGHT_TICKS := 6 * (99 * 60 + 110 + 210)
## Fights played before the baseline is taken (memory levels off around the sixth).
const WARMUP := 6
## Allowed growth from the baseline to the last fight (objects come and go with pooled
## effects and audio players; a leak grows with every fight).
const MAX_OBJECT_GROWTH := 200
const MAX_NODE_GROWTH := 20
const MAX_STATIC_GROWTH_MB := 8.0

var gs: Node


func _initialize() -> void:
	await process_frame
	gs = root.get_node("GameState")
	var fights := 10
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("fights="):
			fights = maxi(WARMUP + 2, int(arg.get_slice("=", 1)))
	var verbose := "verbose" in OS.get_cmdline_user_args()
	Engine.time_scale = 20.0
	change_scene_to_file(MAIN_MENU)
	await _frames(10)
	var samples: Array[Dictionary] = []
	for i in fights:
		gs.mode = gs.Mode.VS_CPU
		gs.arcade = null
		gs.story = null
		gs.player_character = gs.roster[i % 2]
		gs.p2_character = gs.roster[(i % 2) + 1]
		gs.stage_path = (gs.stages[0] as Dictionary).path
		gs.match_seed = 1000 + i
		gs.go_to_fight(self)
		var fight := await _fight_scene()
		if fight == null:
			_finish(false, "fight %d never loaded" % (i + 1))
			return
		var winner := await _play(fight, i)
		if winner < 0:
			_finish(false, "fight %d stuck" % (i + 1))
			return
		change_scene_to_file(MAIN_MENU)
		await _frames(30)
		var sample := _sample()
		samples.append(sample)
		print("fight %2d: winner %d  objects %d  nodes %d  orphans %d  resources %d  static %.1f MB" % [i + 1, winner,
			sample.objects, sample.nodes, sample.orphans, sample.resources, sample.static_mb])
	if verbose:
		Node.print_orphan_nodes()
	var base: Dictionary = samples[WARMUP - 1]
	var last: Dictionary = samples[-1]
	var problems: Array[String] = []
	if last.orphans > 0:
		problems.append("%d orphan node(s) after the last fight" % last.orphans)
	if last.nodes - base.nodes > MAX_NODE_GROWTH:
		problems.append("nodes grew %d -> %d" % [base.nodes, last.nodes])
	if last.objects - base.objects > MAX_OBJECT_GROWTH:
		problems.append("objects grew %d -> %d" % [base.objects, last.objects])
	if last.static_mb - base.static_mb > MAX_STATIC_GROWTH_MB:
		problems.append("static memory grew %.1f -> %.1f MB" % [base.static_mb, last.static_mb])
	_finish(problems.is_empty(), "; ".join(problems))


func _finish(ok: bool, reason: String) -> void:
	Engine.time_scale = 1.0
	print("LEAK CHECK: OK" if ok else "LEAK CHECK: FAIL " + reason)
	change_scene_to_file(MAIN_MENU)
	for i in 10:
		await process_frame
	quit(0 if ok else 1)


func _sample() -> Dictionary:
	return {
		objects = int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		nodes = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		orphans = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
		resources = int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
		static_mb = Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
	}


func _fight_scene() -> Node:
	var deadline := Time.get_ticks_msec() + 120000
	while Time.get_ticks_msec() < deadline:
		var scene := current_scene
		if scene and scene.scene_file_path == FIGHT and scene.is_node_ready():
			await process_frame
			return scene
		await process_frame
	return null


## Both fighters on the CPU, many ticks per frame. Returns the winner (2: draw), -1 if stuck.
func _play(fight: Node, index: int) -> int:
	fight.set_physics_process(false)
	var fighters: Array = fight.fighters
	var cpu := AIController.new(AIController.Difficulty.HARD, 500 + index)
	cpu.attach(fighters[0])
	fighters[0].controller = cpu
	fighters[1].controller = fight.ai
	var result_panel: Control = fight.hud.result_panel
	var ticks := 0
	while not result_panel.visible:
		for i in TICKS_PER_FRAME:
			fight.step()
			ticks += 1
			if result_panel.visible:
				break
		if ticks > MAX_FIGHT_TICKS:
			return -1
		await process_frame
	var wins: Array = fight.round_wins
	return 0 if wins[0] > wins[1] else (1 if wins[1] > wins[0] else 2)


func _frames(count: int) -> void:
	for i in count:
		await process_frame
